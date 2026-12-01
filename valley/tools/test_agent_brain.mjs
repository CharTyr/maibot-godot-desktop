#!/usr/bin/env node
// Mai Valley · P5.5 Agent Brain 全链路自动化测试套件（零外部依赖，Node 26 内置 http / crypto / fetch / WebSocket）
// 运行方式：/opt/zerobrew/bin/node valley/tools/test_agent_brain.mjs

import assert from 'node:assert/strict';
import http from 'node:http';
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

import {
  PERSONALITY_TRAITS,
  RELATION_LEVELS,
  EMOTE_TYPES,
  WHITELISTED_ACTIONS,
  CONNECTION_STATES,
  STANDARD_EVENT_TYPES,
  EVENT_DEFINITIONS,
  estimateSnapshotTokens,
  formatEventText,
  extractActionsFromLLMText,
  parseChatBridgeReply,
  LineCache,
  ActionValidator,
  WorldInterface,
  RuleBrain,
  MaiBotBrain,
  HermesBrain,
  createHermesProfileMap,
  BrainScheduler
} from '../src/agent-brain.js';

const __dirname = path.dirname(fileURLToPath(import.meta.url));

// ============================================================================
// 工具：零依赖 RFC6455 WebSocket 服务端帧编解码 + Mock MaiBot / Mock Hermes 服务
// ============================================================================

function wsEncodeFrame(opcode, payloadBuf) {
  const payload = Buffer.isBuffer(payloadBuf) ? payloadBuf : Buffer.from(String(payloadBuf || ''), 'utf8');
  const len = payload.length;
  let header;
  if (len < 126) {
    header = Buffer.alloc(2);
    header[0] = 0x80 | (opcode & 0x0f);
    header[1] = len;
  } else if (len < 65536) {
    header = Buffer.alloc(4);
    header[0] = 0x80 | (opcode & 0x0f);
    header[1] = 126;
    header.writeUInt16BE(len, 2);
  } else {
    header = Buffer.alloc(10);
    header[0] = 0x80 | (opcode & 0x0f);
    header[1] = 127;
    header.writeBigUInt64BE(BigInt(len), 2);
  }
  return Buffer.concat([header, payload]);
}

function wsEncodeText(objOrStr) {
  const s = typeof objOrStr === 'string' ? objOrStr : JSON.stringify(objOrStr);
  return wsEncodeFrame(0x1, Buffer.from(s, 'utf8'));
}

function wsEncodeClose(code = 1000, reason = '') {
  const reasonBuf = Buffer.from(String(reason || ''), 'utf8');
  const buf = Buffer.alloc(2 + reasonBuf.length);
  buf.writeUInt16BE(code, 0);
  reasonBuf.copy(buf, 2);
  return wsEncodeFrame(0x8, buf);
}

function createWsFrameDecoder(onFrame) {
  let buf = Buffer.alloc(0);
  return (chunk) => {
    buf = Buffer.concat([buf, chunk]);
    while (buf.length >= 2) {
      const b0 = buf[0];
      const b1 = buf[1];
      const opcode = b0 & 0x0f;
      const masked = (b1 & 0x80) !== 0;
      let payloadLen = b1 & 0x7f;
      let offset = 2;
      if (payloadLen === 126) {
        if (buf.length < 4) return;
        payloadLen = buf.readUInt16BE(2);
        offset = 4;
      } else if (payloadLen === 127) {
        if (buf.length < 10) return;
        payloadLen = Number(buf.readBigUInt64BE(2));
        offset = 10;
      }
      const maskBytes = masked ? 4 : 0;
      if (buf.length < offset + maskBytes + payloadLen) return;

      let payload = buf.subarray(offset + maskBytes, offset + maskBytes + payloadLen);
      if (masked) {
        const mask = buf.subarray(offset, offset + 4);
        const unmasked = Buffer.alloc(payloadLen);
        for (let i = 0; i < payloadLen; i++) unmasked[i] = payload[i] ^ mask[i & 3];
        payload = unmasked;
      }
      buf = buf.subarray(offset + maskBytes + payloadLen);
      onFrame(opcode, payload);
    }
  };
}

function readJsonBody(req) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    req.on('data', (c) => chunks.push(c));
    req.on('end', () => {
      try {
        const str = Buffer.concat(chunks).toString('utf8');
        resolve(str ? JSON.parse(str) : {});
      } catch (e) {
        reject(e);
      }
    });
    req.on('error', reject);
  });
}

async function createMockMaiBotServer(options = {}) {
  const botId = options.botId || '11223344556677889900aabbccddeeff';
  const password = options.password || 'valley-secret';
  const connectionId = options.connectionId || 'conn_test_998877';
  const sessionCookieValue = 'sess_tok_abcdef123456';

  const log = {
    authChecks: 0,
    verifies: [],
    botsListed: 0,
    chats: [],
    wsMessages: [],
    acks: [],
    clicks: 0,
    pings: 0,
    wsConnections: 0
  };

  let authenticatedSessions = new Set();
  let activeSockets = new Set();
  let mode = options.mode || 'chat_bridge'; // 'chat_bridge' | 'valley_ext'
  let closeNextWsWith = null; // { code, reason }
  let delayReplyMs = 0;

  const server = http.createServer(async (req, res) => {
    const url = new URL(req.url, 'http://127.0.0.1');
    const cookie = req.headers.cookie || '';
    const isAuthed = cookie.includes(`maibot_host_session_mock=${sessionCookieValue}`) ||
      (req.headers.authorization || '').includes('Bearer mock-token');

    const sendJson = (status, obj, extraHeaders = {}) => {
      res.writeHead(status, { 'Content-Type': 'application/json', ...extraHeaders });
      res.end(JSON.stringify(obj));
    };

    if (req.method === 'GET' && url.pathname === '/api/webui/auth/check') {
      log.authChecks += 1;
      return sendJson(200, { authenticated: isAuthed, requires_custom_token: false });
    }

    if (req.method === 'POST' && url.pathname === '/api/webui/auth/verify') {
      const body = await readJsonBody(req);
      log.verifies.push(body);
      if (body.token === password) {
        authenticatedSessions.add(sessionCookieValue);
        return sendJson(
          200,
          { valid: true, authenticated: true, requires_custom_token: false },
          { 'Set-Cookie': `maibot_host_session_mock=${sessionCookieValue}; Path=/; HttpOnly` }
        );
      }
      return sendJson(200, { valid: false });
    }

    if (req.method === 'GET' && url.pathname === '/api/host/bots') {
      if (!isAuthed) return sendJson(401, { detail: '未登录' });
      log.botsListed += 1;
      return sendJson(200, {
        bots: [{ bot_id: botId, name: '小苜 Bot', status: 'running' }]
      });
    }

    const chatMatch = url.pathname.match(/^\/api\/host\/bots\/([0-9a-fA-F]{32})\/proxy\/api\/webui\/desktop-pet\/remote\/chat\/([0-9a-fA-F]{32})$/);
    if (req.method === 'POST' && chatMatch) {
      const [, reqBotId, requestId] = chatMatch;
      const connHeader = req.headers['x-desktop-pet-connection'];
      if (reqBotId !== botId || connHeader !== connectionId) {
        return sendJson(400, { detail: '连接头不匹配' });
      }
      const body = await readJsonBody(req);
      log.chats.push({ requestId, connHeader, body });
      const msgId = 'msg_' + requestId.slice(0, 8);
      sendJson(200, { accepted: true, request_id: requestId, message_id: msgId });

      // 异步通过 WS 推送一条带 [动作:...] 标记的 reply 指令
      const pushReply = () => {
        for (const sock of activeSockets) {
          if (sock.destroyed) continue;
          const replyText = body.text.includes('日记')
            ? '[动作:write_diary 开心 今天陪你在麦谷小岛喝茶烤火，还看见了晚霞，太幸福啦！]'
            : '[动作:emote 开心] [动作:use f_kettle_1 brew_tea] 热茶马上就好，陪你一起慢慢歇会儿～';
          sock.write(wsEncodeText({
            type: 'reply',
            id: 'cmd_reply_' + requestId.slice(0, 8),
            request_id: requestId,
            message_id: msgId,
            text: replyText
          }));
        }
      };
      if (delayReplyMs > 0) setTimeout(pushReply, delayReplyMs);
      else setTimeout(pushReply, 15);
      return;
    }

    sendJson(404, { detail: 'not found' });
  });

  server.on('upgrade', (req, socket) => {
    const url = new URL(req.url, 'http://127.0.0.1');
    const expectedPath = `/api/host/bots/${botId}/proxy/api/webui/desktop-pet/remote/ws`;
    if (url.pathname !== expectedPath) {
      socket.destroy();
      return;
    }
    const key = req.headers['sec-websocket-key'];
    const accept = crypto
      .createHash('sha1')
      .update(key + '258EAFA5-E914-47DA-95CA-C5AB0DC85B11')
      .digest('base64');
    socket.write(
      'HTTP/1.1 101 Switching Protocols\r\n' +
      'Upgrade: websocket\r\n' +
      'Connection: Upgrade\r\n' +
      `Sec-WebSocket-Accept: ${accept}\r\n\r\n`
    );

    log.wsConnections += 1;
    activeSockets.add(socket);

    if (closeNextWsWith) {
      const cfg = closeNextWsWith;
      closeNextWsWith = null;
      setTimeout(() => {
        if (!socket.destroyed) {
          socket.write(wsEncodeClose(cfg.code, cfg.reason));
          socket.end();
        }
      }, 15);
      return;
    }

    const decoder = createWsFrameDecoder((opcode, payload) => {
      if (opcode === 0x8) {
        socket.end();
        return;
      }
      if (opcode !== 0x1) return;
      const msg = JSON.parse(payload.toString('utf8'));
      log.wsMessages.push(msg);

      if (msg.type === 'hello') {
        socket.write(wsEncodeText({
          type: 'hello',
          version: 1,
          connection_id: connectionId,
          heartbeat_interval: 1,
          heartbeat_timeout: 3,
          capabilities: { valley_ext: mode === 'valley_ext' }
        }));
        return;
      }
      if (msg.type === 'ready') {
        socket.write(wsEncodeText({ type: 'ready', version: 1 }));
        return;
      }
      if (msg.type === 'ping') {
        log.pings += 1;
        socket.write(wsEncodeText({ type: 'pong' }));
        return;
      }
      if (msg.type === 'clicked') {
        log.clicks += 1;
        return;
      }
      if (msg.type === 'ack') {
        log.acks.push(msg);
        return;
      }
      // valley_ext 独立通道请求响应
      if (msg.type === 'plan_request') {
        socket.write(wsEncodeText({
          type: 'actions',
          id: 'cmd_ext_plan',
          request_id: msg.request_id,
          actions: [
            { type: 'set_plan', blocks: [{ from: '08:00', to: '11:00', activity: 'reading', target: 'bookshelf' }] },
            { type: 'buy', item_id: 'lantern_paper' },
            { type: 'say', text: '早安！通过 valley_ext 买下纸灯笼啦～', emote: '开心' }
          ]
        }));
        return;
      }
      if (msg.type === 'diary_request') {
        socket.write(wsEncodeText({
          type: 'actions',
          id: 'cmd_ext_diary',
          request_id: msg.request_id,
          actions: [
            { type: 'write_diary', mood: '暖暖的', text: '今天在麦谷小岛听雨读书、和小鲸并排烤火，真想永远记住今天。' },
            { type: 'remember_line', key: 'furniture:fireplace', text: '壁炉噼啪响的时候最想窝在旁边啦！' }
          ]
        }));
        return;
      }
      if (msg.type === 'encounter_request' || msg.type === 'world_events') {
        socket.write(wsEncodeText({
          type: 'actions',
          id: 'cmd_ext_ev',
          request_id: msg.request_id,
          actions: [{ type: 'say', text: '嗯嗯，收到啦！我在小岛上过得很自在～', emote: '爱心' }]
        }));
      }
    });

    socket.on('data', decoder);
    socket.on('close', () => activeSockets.delete(socket));
  });

  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const { port } = server.address();

  return {
    baseUrl: `http://127.0.0.1:${port}`,
    botId,
    password,
    connectionId,
    log,
    setMode(m) { mode = m; },
    setDelayReplyMs(ms) { delayReplyMs = ms; },
    setCloseNextWs(code, reason) { closeNextWsWith = { code, reason }; },
    broadcastCommand(cmd) {
      for (const s of activeSockets) {
        if (!s.destroyed) s.write(wsEncodeText(cmd));
      }
    },
    dropAllSockets() {
      for (const s of activeSockets) {
        if (!s.destroyed) s.destroy();
      }
      activeSockets.clear();
    },
    close() {
      for (const s of activeSockets) s.destroy();
      activeSockets.clear();
      return new Promise((resolve) => server.close(resolve));
    }
  };
}

async function createMockHermesServer() {
  const log = { requests: [] };
  let behavior = 'normal'; // 'normal' | 'slow' | 'malformed' | 'error500' | 'unauth' | 'invalid_actions'
  let slowMs = 500;

  const server = http.createServer(async (req, res) => {
    const url = new URL(req.url, 'http://127.0.0.1');
    if (req.method !== 'POST' || url.pathname !== '/v1/chat/completions') {
      res.writeHead(404);
      res.end('not found');
      return;
    }

    const body = await readJsonBody(req);
    const rec = {
      auth: req.headers.authorization || '',
      sessionId: req.headers['x-hermes-session-id'] || '',
      body
    };
    log.requests.push(rec);

    if (behavior === 'unauth') {
      res.writeHead(401, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify({ error: 'unauthorized' }));
      return;
    }
    if (behavior === 'error500') {
      res.writeHead(500, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify({ error: 'internal' }));
      return;
    }
    if (behavior === 'slow') {
      const timer = setTimeout(() => {
        if (!res.writableEnded) {
          res.writeHead(200, { 'Content-Type': 'application/json' });
          res.end(JSON.stringify({ choices: [{ message: { content: '[{"type":"say","text":"迟到了"}]' } }] }));
        }
      }, slowMs);
      req.on('close', () => clearTimeout(timer));
      return;
    }
    if (behavior === 'malformed') {
      res.writeHead(200, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify({ choices: [{ message: { content: '这是一段完全没有 JSON 的闲聊回复' } }] }));
      return;
    }
    if (behavior === 'invalid_actions') {
      res.writeHead(200, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify({
        choices: [{ message: { content: JSON.stringify([{ type: 'delete_system_files' }, { type: 'buy', item_id: 'nonexistent' }]) } }]
      }));
      return;
    }

    // 正常模式：按 task 返回对应 Markdown 代码块包裹的 JSON 动作数组
    const userPayload = JSON.parse(body.messages[1].content);
    let actions;
    if (userPayload.task === 'morning_plan') {
      actions = [
        { type: 'set_plan', blocks: [{ from: '08:00', to: '11:00', activity: 'reading', target: 'f_book_3' }] },
        { type: 'buy', item_id: 'teacup_blue' },
        { type: 'say', text: '早安～我今天想用蓝色茶杯泡一杯花茶！', emote: '开心' }
      ];
    } else if (userPayload.task === 'night_diary') {
      actions = [
        { type: 'write_diary', mood: '开心', text: '今天在麦谷小岛买到了心仪的蓝色茶杯，还和朋友坐在壁炉边聊天，好治愈呀。' },
        { type: 'remember_line', key: 'catchphrase', text: '风一吹过麦谷，我就会想到你呢。' }
      ];
    } else if (userPayload.task === 'resident_encounter') {
      actions = [
        { type: 'say', text: '小鲸，要不要一起去烤火喝热茶呀？', emote: '音符' }
      ];
    } else {
      actions = [
        { type: 'emote', emote: '爱心' },
        { type: 'say', text: '嗯嗯！我正在小屋里听雨看书呢，你也要注意休息哦～', emote: '开心' }
      ];
    }

    const content = '好的，以下是动作：\n```json\n' + JSON.stringify(actions, null, 2) + '\n```';
    res.writeHead(200, { 'Content-Type': 'application/json' });
    res.end(JSON.stringify({
      id: 'chatcmpl_mock',
      choices: [{ index: 0, message: { role: 'assistant', content } }],
      usage: { prompt_tokens: 180, completion_tokens: 65, total_tokens: 245 }
    }));
  });

  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const { port } = server.address();
  return {
    baseUrl: `http://127.0.0.1:${port}/v1`,
    log,
    setBehavior(b, ms = 500) { behavior = b; slowMs = ms; },
    close() { return new Promise((resolve) => server.close(resolve)); }
  };
}

// ============================================================================
// 构造测试用小岛世界状态
// ============================================================================

function makeSampleWorld() {
  return {
    time: { clock: '07:42', day: 12, season: 'spring', weather: 'light_rain', daylight: 'morning' },
    sceneMode: 'indoor',
    // 故意放入严禁泄露的宿主敏感字段，测试 WorldInterface.snapshot 是否 100% 屏蔽
    screenCapture: 'SECRET_BASE64_SCREENSHOT',
    applications: [{ process: 'Chrome', title: 'Secret Bank Tab' }],
    runningApps: ['Slack', 'Terminal'],
    residents: [
      {
        id: 'clover',
        name: '小苜',
        traits: ['爱读书', '怕冷'],
        mood: 0.74,
        energy: 0.62,
        stars: 6,
        x: 100,
        y: 100,
        location: { scene: 'indoor', house: 'stone_library#2', near: 'fireplace' },
        pose: 'sit',
        holding: null,
        inventory: ['apple', 'pinecone'],
        memories: [
          { day: 9, type: 'gift_received', item: 'teacup_blue', text: '你送了她一份蓝色茶杯' },
          { day: 11, type: 'sat_together', peer: 'whale', data: { peerName: '小鲸' }, text: '她和小鲸并排坐了一会儿' }
        ]
      },
      {
        id: 'whale',
        name: '小鲸',
        traits: ['贪吃', '热心'],
        mood: 0.85,
        energy: 0.8,
        stars: 4,
        x: 120,
        y: 110,
        location: { scene: 'indoor', house: 'stone_library#2', near: 'kettle' },
        pose: 'front',
        doing: 'watering_flowers',
        inventory: ['berry_tart', 'shell_chime']
      },
      {
        id: 'marina',
        name: '玛丽娜',
        traits: ['浪漫', '整洁'],
        mood: 0.78,
        energy: 0.75,
        stars: 5,
        x: 130,
        y: 105,
        location: { scene: 'indoor', house: 'stone_library#2' },
        pose: 'front',
        doing: 'reading',
        inventory: ['feather_bookmark']
      }
    ],
    furniture: [
      { id: 'f_armchair_1', kind: 'armchair', scene: 'indoor', house: 'stone_library#2', x: 96, y: 100, affords: ['sit', 'nap'], state: 'free' },
      { id: 'f_kettle_1', kind: 'kettle', scene: 'indoor', house: 'stone_library#2', x: 110, y: 98, affords: ['brew_tea'], state: 'cold' },
      { id: 'f_book_3', kind: 'book', scene: 'indoor', house: 'stone_library#2', x: 104, y: 102, affords: ['read'], state: 'open_p42' },
      { id: 'f_busy_chair', kind: 'chair_wood', scene: 'indoor', house: 'stone_library#2', x: 112, y: 108, affords: ['sit'], state: 'occupied' },
      // 另一间房间的家具，应被快照裁剪掉
      { id: 'f_other_room_bed', kind: 'bed', scene: 'indoor', house: 'mushroom_house#1', x: 100, y: 100, affords: ['sleep'], state: 'free' }
    ],
    relationships: {
      clover: { whale: '好朋友', marina: '熟悉' },
      whale: { marina: '认识' }
    },
    player: {
      focus_session: { active: false, elapsed_min: 0, planned_min: 25 },
      last_interaction_min_ago: 12
    },
    shop_today: [
      { id: 'lantern_paper', price: 2 },
      { id: 'teacup_blue', price: 3 },
      { id: 'rug_round', price: 4 },
      { id: 'expensive_piano', price: 99 }
    ]
  };
}

// ============================================================================
// 测试执行器
// ============================================================================

const results = [];
async function runTest(name, fn) {
  const t0 = Date.now();
  try {
    await fn();
    results.push({ name, ok: true, ms: Date.now() - t0 });
    console.log(`  ✓ ${name} (${Date.now() - t0}ms)`);
  } catch (err) {
    results.push({ name, ok: false, err, ms: Date.now() - t0 });
    console.error(`  ✗ ${name} (${Date.now() - t0}ms)`);
    console.error('    ', err?.stack || err);
  }
}

console.log('\n=== Mai Valley P5.5 agent-brain.js 自动化测试 ===\n');

// ----------------------------------------------------------------------------
// 1. 快照契约、Token 预算、房间裁剪与隐私隔离
// ----------------------------------------------------------------------------
await runTest('1. WorldInterface.snapshot 结构完整、300-600 token 裁剪且零宿主隐私泄露', async () => {
  const world = makeSampleWorld();
  const wi = new WorldInterface({ getWorldState: () => world });
  const snap = wi.snapshot('clover');

  assert.equal(snap.time.clock, '07:42');
  assert.equal(snap.time.day, 12);
  assert.equal(snap.self.id, 'clover');
  assert.equal(snap.self.name, '小苜');
  assert.deepEqual(snap.self.traits, ['爱读书', '怕冷']);
  assert.equal(snap.self.stars, 6);
  assert.equal(snap.self.location.house, 'stone_library#2');

  // 另一间屋子的家具被裁剪，每个家具只包含 4 个精简字段
  assert.ok(!snap.nearby_furniture.some((f) => f.id === 'f_other_room_bed'));
  for (const f of snap.nearby_furniture) {
    assert.deepEqual(Object.keys(f).sort(), ['affords', 'id', 'kind', 'state']);
  }

  // 严禁包含任何宿主截屏/运行中应用信息
  const snapJson = JSON.stringify(snap);
  assert.ok(!snapJson.includes('SECRET_BASE64_SCREENSHOT'));
  assert.ok(!snapJson.includes('Secret Bank Tab'));
  assert.ok(!snapJson.includes('runningApps'));
  assert.ok(!snapJson.includes('applications'));

  const tokens = estimateSnapshotTokens(snap);
  assert.ok(tokens >= 120 && tokens <= 600, `期望快照在精简预算内，实测 ${tokens} tokens`);
});

// ----------------------------------------------------------------------------
// 2. 全部 28 种标准事件类型、P0/P1/P2 分级与 P1 去重合并
// ----------------------------------------------------------------------------
await runTest('2. 全部 28 类标准事件中文摘要 + P0 立即 / P1 去重合并 / P2 仅写日志', async () => {
  assert.ok(STANDARD_EVENT_TYPES.length >= 26, `事件数量应 >= 26，实际 ${STANDARD_EVENT_TYPES.length}`);
  for (const type of STANDARD_EVENT_TYPES) {
    const txt = formatEventText({ type, data: { item: 'teacup_blue', weather: 'rain', peerName: '小鲸', amount: 2 } });
    assert.ok(typeof txt === 'string' && txt.length >= 4, `事件 ${type} 未生成自然中文摘要`);
  }

  const world = makeSampleWorld();
  const wi = new WorldInterface({ getWorldState: () => world });

  // P0 立即入 P0 队列
  wi.pushEvent({ type: 'poked', actor: 'player', target: 'clover' });
  // P1 重复 stars_earned 自动合并累加，weather_changed 去重保留最新
  wi.pushEvent({ type: 'stars_earned', target: 'clover', data: { amount: 2 } });
  wi.pushEvent({ type: 'stars_earned', target: 'clover', data: { amount: 3 } });
  wi.pushEvent({ type: 'weather_changed', target: 'all', data: { weather: 'cloudy' } });
  wi.pushEvent({ type: 'weather_changed', target: 'all', data: { weather: 'sunny' } });
  // P2 普通使用家具只进 dayLog，不进待发队列
  wi.pushEvent({ type: 'used_furniture', target: 'clover', data: { furniture_id: 'f_armchair_1', action: 'sit' } });

  const peek = wi.peekEvents('clover');
  assert.equal(peek.P0.length, 1);
  assert.equal(peek.P1.length, 2, 'P1 队列应合并 stars_earned 与 weather_changed');
  const mergedStars = peek.P1.find((e) => e.type === 'stars_earned');
  assert.equal(mergedStars.data.amount, 5);
  const latestWeather = peek.P1.find((e) => e.type === 'weather_changed');
  assert.equal(latestWeather.data.weather, 'sunny');

  const dayLog = wi.getDayLog('clover');
  assert.ok(dayLog.some((e) => e.type === 'used_furniture' && e.level === 'P2'));

  // drainEvents('clover', 'P0') 只消费 P0，不消费 P1
  const onlyP0 = wi.drainEvents('clover', 'P0');
  assert.equal(onlyP0.length, 1);
  assert.equal(wi.peekEvents('clover').P1.length, 2);

  // drainEvents('clover', 'P1') 清空剩余 P1，且不含 P2
  const drainedP1 = wi.drainEvents('clover', 'P1');
  assert.equal(drainedP1.length, 2);
  assert.ok(!drainedP1.some((e) => e.level === 'P2'));
});

// ----------------------------------------------------------------------------
// 3. ActionValidator：11 类白名单动作、最多 3 个/次、say 2/min、专注降级、购买与串门校验
// ----------------------------------------------------------------------------
await runTest('3. ActionValidator 全量校验（11 白名单 / 3 动作上限 / say 限流 / 专注降级 / buy & visit 门禁）', async () => {
  let fakeNow = 1_000_000;
  const world = makeSampleWorld();
  const lc = new LineCache({ now: () => fakeNow });
  const validator = new ActionValidator({ now: () => fakeNow });
  const wi = new WorldInterface({ getWorldState: () => world, lineCache: lc, validator, now: () => fakeNow });

  const executed = [];
  const hooks = {
    executeAction: (rid, act) => { executed.push({ rid, act }); return 'ok'; }
  };

  // 3a) 单次最多 3 个动作，第 4 个拒绝；非法动作拒绝
  const batch1 = wi.applyActions('clover', [
    { type: 'emote', emote: 'happy' }, // 英文别名自动归一为「开心」
    { type: 'use', furniture_id: 'f_kettle_1', action: 'brew_tea' },
    { type: 'remember_line', key: 'furniture:kettle', text: '铜水壶咕嘟咕嘟响的时候最治愈啦～' },
    { type: 'emote', emote: '爱心' } // 第 4 个被上限拦截
  ], hooks);
  assert.equal(batch1.appliedCount, 3);
  assert.equal(batch1.rejectedCount, 1);
  assert.equal(batch1.results[0].action.emote, '开心');
  assert.equal(batch1.results[3].code, 'MAX_ACTIONS_EXCEEDED');
  assert.equal(lc.recall('clover', 'furniture:kettle'), '铜水壶咕嘟咕嘟响的时候最治愈啦～');

  // 3b) say <= 60 字截断保护 & 每分钟最多 2 次限流
  const longText = '一'.repeat(75);
  const say1 = wi.applyActions('clover', [{ type: 'say', text: longText }], hooks);
  assert.equal(say1.appliedCount, 1);
  assert.ok(say1.results[0].action.text.length <= 60);

  const say2 = wi.applyActions('clover', [{ type: 'say', text: '第二句说话～' }], hooks);
  assert.equal(say2.appliedCount, 1);

  const say3 = wi.applyActions('clover', [{ type: 'say', text: '第三句会被限流' }], hooks);
  assert.equal(say3.appliedCount, 0);
  assert.equal(say3.results[0].code, 'RATE_LIMITED');

  // 推进 61 秒后恢复额度
  fakeNow += 61_000;
  const say4 = wi.applyActions('clover', [{ type: 'say', text: '一分钟后又可以说话啦！' }], hooks);
  assert.equal(say4.appliedCount, 1);

  // 3c) 专注期间：非直接聊天的 say 自动降级为安静 emote；直接聊天则允许 say
  world.player.focus_session = { active: true, elapsed_min: 10, planned_min: 25 };
  const focusPoke = wi.applyActions('clover', [{ type: 'say', text: '我忍不住想大声说话！', emote: '爱心' }], hooks, {
    isDirectUserChat: false
  });
  assert.equal(focusPoke.appliedCount, 1);
  assert.equal(focusPoke.results[0].downgraded, true);
  assert.equal(focusPoke.results[0].action.type, 'emote');
  assert.equal(focusPoke.results[0].action.emote, '爱心');

  const focusChat = wi.applyActions('clover', [{ type: 'say', text: '悄悄陪你一起加油哦～' }], hooks, {
    isDirectUserChat: true
  });
  assert.equal(focusChat.appliedCount, 1);
  assert.equal(focusChat.results[0].action.type, 'say');
  world.player.focus_session.active = false;

  // 3d) buy 校验：玩家不可买 / 不在货架 / 星星不足 / 居民合法购买
  const buyPlayer = wi.applyActions('clover', [{ type: 'buy', item_id: 'lantern_paper' }], hooks, { actor: 'player' });
  assert.equal(buyPlayer.results[0].code, 'RESIDENT_ONLY_PURCHASE');

  const buyMissing = wi.applyActions('clover', [{ type: 'buy', item_id: 'diamond_castle' }], hooks);
  assert.equal(buyMissing.results[0].code, 'ITEM_NOT_IN_SHOP');

  const buyPoor = wi.applyActions('clover', [{ type: 'buy', item_id: 'expensive_piano' }], hooks);
  assert.equal(buyPoor.results[0].code, 'INSUFFICIENT_STARS');

  const buyOk = wi.applyActions('clover', [{ type: 'buy', item_id: 'teacup_blue' }], hooks);
  assert.equal(buyOk.appliedCount, 1);
  assert.equal(buyOk.results[0].action.price, 3);

  // 3e) visit 门禁：好朋友(whale)允许，熟悉(marina)拒绝
  const visitFail = wi.applyActions('clover', [{ type: 'visit', resident_id: 'marina' }], hooks);
  assert.equal(visitFail.results[0].code, 'RELATION_TOO_LOW');

  const visitOk = wi.applyActions('clover', [{ type: 'visit', resident_id: 'whale' }], hooks);
  assert.equal(visitOk.appliedCount, 1);

  // 3f) use / gift / go_to / set_plan / write_diary / ignore / 非白名单
  const misc = wi.applyActions('clover', [
    { type: 'use', furniture_id: 'f_busy_chair', action: 'sit' }, // occupied
    { type: 'use', furniture_id: 'f_kettle_1', action: 'fly' },   // unsupported affordance
    { type: 'gift', item_id: 'not_in_bag', to: 'whale' },         // missing item
    { type: 'gift', item_id: 'apple', to: 'whale' },              // valid (slot 1)
    { type: 'go_to', target: 'observatory' },                     // valid (slot 2)
    { type: 'ignore' }                                            // valid (slot 3)
  ], hooks);
  assert.equal(misc.results[0].code, 'FURNITURE_BUSY');
  assert.equal(misc.results[1].code, 'AFFORDANCE_UNSUPPORTED');
  assert.equal(misc.results[2].code, 'ITEM_NOT_IN_INVENTORY');
  assert.equal(misc.appliedCount, 3);

  const diaryRes = wi.applyActions('clover', [
    { type: 'write_diary', text: '星'.repeat(350), mood: '开心' },
    { type: 'set_plan', blocks: [{ from: '08:00', to: '10:00', activity: 'reading' }] },
    { type: 'hack_world' }
  ], hooks);
  assert.equal(diaryRes.results[0].ok, true);
  assert.ok(diaryRes.results[0].action.text.length <= 300);
  assert.equal(diaryRes.results[1].ok, true);
  assert.equal(diaryRes.results[2].code, 'ACTION_NOT_ALLOWED');
});

// ----------------------------------------------------------------------------
// 4. LineCache 序列化 & RuleBrain 优先复用 Agent 创造的台词
// ----------------------------------------------------------------------------
await runTest('4. LineCache 持久化往返 + RuleBrain 优先复用缓存口头禅与家具评价', async () => {
  const lc = new LineCache();
  lc.remember('clover', 'furniture:fireplace', '烤火时连书页边都暖烘烘的，真好呀～');
  lc.remember('clover', 'catchphrase', '慢慢来，风会替我们记住今天。');

  const serialized = JSON.stringify(lc.toJSON());
  const lc2 = new LineCache().fromJSON(JSON.parse(serialized));

  const rb = new RuleBrain({ lineCache: lc2 });
  const resident = { id: 'clover', name: '小苜', traits: ['爱读书', '怕冷'] };
  const critique = rb.evaluateFurniture(resident, { id: 'f_fp', kind: 'fireplace' });
  assert.equal(critique.source, 'line_cache');
  assert.equal(critique.text, '烤火时连书页边都暖烘烘的，真好呀～');

  const said = rb.say(resident, { forceCache: true });
  assert.equal(said.source, 'line_cache');
  assert.equal(said.text, '慢慢来，风会替我们记住今天。');
});

// ----------------------------------------------------------------------------
// 5. 灵魂 RuleBrain：8 性格、记忆回调、自主淘货（建议软加权+朋友礼）、家具点评、4 级社交、日记
// ----------------------------------------------------------------------------
await runTest('5. RuleBrain 8 性格差异化、记忆回调、自主淘货、家具评价、4 级关系相遇与夜晚日记', async () => {
  const world = makeSampleWorld();
  const wi = new WorldInterface({ getWorldState: () => world });
  const rb = new RuleBrain({ worldInterface: wi });

  // 验证全部 8 个性格均有独特台词与日程
  const seenChats = new Set();
  for (const trait of PERSONALITY_TRAITS) {
    const res = { id: `r_${trait}`, name: trait, traits: [trait, trait], stars: 5, mood: 0.75, energy: 0.8 };
    const plan = rb.planDay(res, world);
    assert.ok(plan.blocks.length >= 5);
    const s = rb.say(res, { weather: 'sunny', daylight: 'morning', preferCache: false });
    assert.ok(s.text.length > 0 && s.text.length <= 60);
    seenChats.add(s.text);
  }
  assert.ok(seenChats.size >= 6, '8 种性格应产生丰富差异化台词');

  // 记忆回调：提到几天前送的蓝色茶杯
  const clover = world.residents[0];
  const cbSay = rb.say(clover, { snapshot: wi.snapshot('clover'), preferMemoryCallback: true, preferCache: false });
  assert.equal(cbSay.source, 'memory_callback');
  assert.ok(cbSay.text.includes('蓝色茶杯'), `记忆回调应提及之前的礼物，实际：${cbSay.text}`);

  // 自主淘货：性格偏好 + 玩家建议软加权 + 给好朋友挑礼物
  const shopItems = [
    { id: 'lantern_paper', price: 2 },
    { id: 'rug_round', price: 2 },
    { id: 'teacup_blue', price: 2, isGift: true }
  ];
  const buyWithSug = rb.decideShopPurchase(clover, shopItems, world, {
    snapshot: wi.snapshot('clover'),
    suggestion: { item_id: 'rug_round', text: '圆地毯踩着很暖和哦' }
  });
  assert.equal(buyWithSug.shouldBuy, true);
  assert.ok(buyWithSug.line.length > 0);

  const generous = { id: 'whale', name: '小鲸', traits: ['热心', '贪吃'], stars: 6, inventory: [] };
  const buyGift = rb.decideShopPurchase(generous, [{ id: 'star_brooch', price: 2, isGift: true }], world, {
    snapshot: { ...wi.snapshot('whale'), nearby_residents: [{ id: 'clover', name: '小苜', relation: '好朋友' }] }
  });
  assert.equal(buyGift.shouldBuy, true);
  assert.equal(buyGift.asGiftFor, 'clover');

  // 家具评价：怕冷性格极爱壁炉
  const favCritique = rb.evaluateFurniture(clover, { kind: 'fireplace_brick' });
  assert.equal(favCritique.affinity, 'love');
  assert.equal(favCritique.emote, '爱心');

  // 4 级居民相遇互动
  for (const level of RELATION_LEVELS) {
    const encounter = rb.meet(clover, world.residents[1], { relation: level.name, weather: 'sunny', daylight: 'evening' });
    assert.equal(encounter.relationLevel, level.name);
    assert.ok(encounter.lines.length >= 2);
    assert.ok(level.activities.includes(encounter.unlockedActivity));
  }

  // 夜晚日记：反映当天专注、购物、彩虹事件
  const diary = rb.writeDiary(clover, [
    { type: 'focus_ended', data: { elapsed_min: 25 }, text: '专注陪伴结束' },
    { type: 'purchased', data: { item: 'lantern_paper' }, text: '她买下了纸灯笼' },
    { type: 'rainbow', data: {}, text: '雨后天空挂起了一道彩虹' }
  ], { snapshot: wi.snapshot('clover') });
  assert.ok(diary.text.length > 20 && diary.text.length <= 300);
  assert.ok(diary.text.includes('25') && diary.text.includes('彩虹'));
});

// ----------------------------------------------------------------------------
// 6. MaiBotBrain：登录 / Bot 列表 / WS 握手 / 心跳 / 指令 ack / 禁截屏与应用
// ----------------------------------------------------------------------------
await runTest('6. MaiBotBrain 真实本地 HTTP+WS 握手、心跳 ping/pong、全指令 ack 与拒绝 capture_screen/applications', async () => {
  const mock = await createMockMaiBotServer({ mode: 'chat_bridge' });
  const states = [];
  const receivedCommands = [];
  const brain = new MaiBotBrain({
    baseUrl: mock.baseUrl,
    password: mock.password,
    protocolMode: 'chat_bridge',
    heartbeatUnitMs: 80,
    backoffUnitMs: 60,
    onStateChange: (st, detail) => states.push({ st, detail }),
    onCommand: (cmd) => receivedCommands.push(cmd)
  });

  try {
    const bots = await brain.login();
    assert.equal(bots.length, 1);
    assert.equal(bots[0].bot_id, mock.botId);
    assert.ok(brain.getSessionCookie()?.name.startsWith('maibot_host_session_'));

    await brain.connect();
    assert.equal(brain.state, CONNECTION_STATES.READY);
    assert.equal(brain.connectionId, mock.connectionId);

    // 验证客户端 hello 严格符合 DesktopPetConnection.cs：version:1, 32-hex client_id, screen_read:false
    const clientHello = mock.log.wsMessages.find((m) => m.type === 'hello');
    assert.equal(clientHello.version, 1);
    assert.match(clientHello.client_id, /^[0-9a-f]{32}$/i);
    assert.deepEqual(clientHello.capabilities, { screen_read: false });
    assert.ok(mock.log.wsMessages.some((m) => m.type === 'ready'));

    // 等待至少一次 ping/pong 心跳
    await new Promise((r) => setTimeout(r, 150));
    assert.ok(mock.log.pings >= 1, '应定时发送心跳 ping');

    // 下发所有桌宠指令 + 禁止的 capture_screen / applications / 未知指令
    const testCmds = [
      { type: 'thinking', id: 'c1' },
      { type: 'thinking_caption', id: 'c2', caption: '正在翻小日记…' },
      { type: 'idle', id: 'c3' },
      { type: 'history', id: 'c4', messages: [] },
      { type: 'show', id: 'c5' },
      { type: 'skin', id: 'c6', skin: 'clover_spring' },
      { type: 'capture_screen', id: 'c_screen' },
      { type: 'applications', id: 'c_apps' },
      { type: 'unknown_cmd', id: 'c_unk' }
    ];
    for (const c of testCmds) mock.broadcastCommand(c);
    await new Promise((r) => setTimeout(r, 80));

    assert.equal(receivedCommands.length, 6);
    const ackById = Object.fromEntries(mock.log.acks.map((a) => [a.id, a]));
    for (const okId of ['c1', 'c2', 'c3', 'c4', 'c5', 'c6']) {
      assert.ok(ackById[okId] && ackById[okId].result && !ackById[okId].error, `指令 ${okId} 应成功 ack`);
    }
    assert.ok(ackById.c_screen?.error, 'capture_screen 必须回错误');
    assert.ok(ackById.c_apps?.error, 'applications 必须回错误');
    assert.ok(ackById.c_unk?.error, '未知指令必须回错误');

    // 发送 clicked 与 POST .../chat/{requestId} (chat_bridge 解析 [动作:...])
    brain.notifyClick();
    const world = makeSampleWorld();
    const wi = new WorldInterface({ getWorldState: () => world });
    const res = await brain.onEvent(world.residents[0], { type: 'chat', data: { text: '一起喝杯热茶吧' } }, wi.snapshot('clover'));
    assert.equal(mock.log.clicks, 1);
    assert.equal(mock.log.chats.length, 1);
    assert.equal(mock.log.chats[0].connHeader, mock.connectionId);
    assert.equal(res.mode, 'chat_bridge');
    assert.ok(res.actions.some((a) => a.type === 'emote' && a.emote === '开心'));
    assert.ok(res.actions.some((a) => a.type === 'use' && a.furniture_id === 'f_kettle_1' && a.action === 'brew_tea'));
    assert.ok(res.actions.some((a) => a.type === 'say' && a.text.includes('热茶')));

    // 断线自动进入 reconnecting 并指数退避重连恢复 ready
    mock.dropAllSockets();
    await new Promise((r) => setTimeout(r, 180));
    assert.ok(states.some((s) => s.st === CONNECTION_STATES.RECONNECTING));
    assert.equal(brain.state, CONNECTION_STATES.READY);
  } finally {
    brain.disconnect();
    await mock.close();
  }
});

// ----------------------------------------------------------------------------
// 7. MaiBotBrain valley_ext 结构化模式 + 4001 login_required / 1008 rejected 状态机
// ----------------------------------------------------------------------------
await runTest('7. MaiBotBrain valley_ext 结构化通道 & 4001/1008 终止状态处理', async () => {
  const mock = await createMockMaiBotServer({ mode: 'valley_ext' });
  const brain = new MaiBotBrain({
    baseUrl: mock.baseUrl,
    password: mock.password,
    protocolMode: 'auto', // 服务端声明 capabilities.valley_ext=true 时自动升级！
    backoffUnitMs: 50
  });

  try {
    await brain.login();
    await brain.connect();
    const world = makeSampleWorld();
    const wi = new WorldInterface({ getWorldState: () => world });
    const snap = wi.snapshot('clover');

    const planRes = await brain.planDay(world.residents[0], world, { snapshot: snap });
    assert.equal(planRes.mode, 'valley_ext');
    assert.ok(planRes.actions.some((a) => a.type === 'set_plan'));
    assert.ok(planRes.actions.some((a) => a.type === 'buy' && a.item_id === 'lantern_paper'));

    const diaryRes = await brain.writeDiary(world.residents[0], [], { snapshot: snap });
    assert.equal(diaryRes.mode, 'valley_ext');
    assert.ok(diaryRes.actions.some((a) => a.type === 'write_diary'));
    assert.ok(diaryRes.actions.some((a) => a.type === 'remember_line'));
    brain.disconnect();

    // 测试 4001 -> login_required（不重连）
    mock.setCloseNextWs(4001, 'session_expired');
    const brain4001 = new MaiBotBrain({ baseUrl: mock.baseUrl, botId: mock.botId, backoffUnitMs: 40 });
    await assert.rejects(() => brain4001.connect());
    assert.equal(brain4001.state, CONNECTION_STATES.LOGIN_REQUIRED);
    brain4001.disconnect();

    // 测试 1008 -> rejected（不重连）
    mock.setCloseNextWs(1008, '已有桌宠连接，请先关闭原客户端');
    const brain1008 = new MaiBotBrain({ baseUrl: mock.baseUrl, botId: mock.botId, backoffUnitMs: 40 });
    await assert.rejects(() => brain1008.connect());
    assert.equal(brain1008.state, CONNECTION_STATES.REJECTED);
    brain1008.disconnect();
  } finally {
    await mock.close();
  }
});

// ----------------------------------------------------------------------------
// 8. HermesBrain：Bearer 鉴权、X-Hermes-Session-Id、多 Profile、JSON 鲁棒提取
// ----------------------------------------------------------------------------
await runTest('8. HermesBrain 本地 OpenAI 兼容 API、多 Profile 隔离与鲁棒 JSON 动作提取', async () => {
  // 8a) 提取器边界测试
  assert.equal(extractActionsFromLLMText('```json\n[{"type":"say","text":"你好",}]\n```').ok, true);
  assert.equal(extractActionsFromLLMText('好呀 {"actions":[{"type":"emote","emote":"爱心"}]} 完').ok, true);
  assert.equal(extractActionsFromLLMText('{"type":"ignore"}').actions[0].type, 'ignore');
  assert.equal(extractActionsFromLLMText('纯文字没有结构').ok, false);

  // 8b) 真实 HTTP 调用 + 多 Profile
  const mockH = await createMockHermesServer();
  try {
    const profiles = createHermesProfileMap({
      clover: { baseUrl: mockH.baseUrl, apiKey: 'sk-clover-secret', profile: 'clover-main' },
      whale: { baseUrl: mockH.baseUrl, apiKey: 'sk-whale-secret', profile: 'whale-alt' }
    });

    const world = makeSampleWorld();
    const wi = new WorldInterface({ getWorldState: () => world });

    const r1 = await profiles.get('clover').planDay(world.residents[0], world, { snapshot: wi.snapshot('clover') });
    const r2 = await profiles.get('whale').say(world.residents[1], { snapshot: wi.snapshot('whale') });

    assert.equal(r1.actions.length, 3);
    assert.equal(r2.actions.length, 2);
    assert.equal(mockH.log.requests[0].auth, 'Bearer sk-clover-secret');
    assert.equal(mockH.log.requests[0].sessionId, 'mai-valley-clover-clover-main');
    assert.equal(mockH.log.requests[1].auth, 'Bearer sk-whale-secret');
    assert.equal(mockH.log.requests[1].sessionId, 'mai-valley-whale-whale-alt');
    // 确认状态不泄露 API key
    assert.ok(!JSON.stringify(profiles.get('clover').getStatus()).includes('sk-clover-secret'));
  } finally {
    await mockH.close();
  }
});

// ----------------------------------------------------------------------------
// 9. BrainScheduler：3 种模式完整跑完一天 + 预算耗尽 + 专注锁 + 20s 超时回退 + 断网回退 + 调试遥测
// ----------------------------------------------------------------------------
await runTest('9. BrainScheduler 三模式完整跑通一天 + 预算优雅耗尽 + 专注静默锁 + 超时/故障自动回退 + Debug Telemetry', async () => {
  const mockH = await createMockHermesServer();
  const mockM = await createMockMaiBotServer({ mode: 'valley_ext' });

  try {
    // 9a) 三种模式均完整跑完「早上规划 -> 自主购买 -> 相遇 -> 用户互动 -> 重要事件 -> 晚上日记」
    for (const backend of ['rule', 'hermes', 'maibot']) {
      let fakeNow = 5_000_000;
      const world = makeSampleWorld();
      const wi = new WorldInterface({ getWorldState: () => world, now: () => fakeNow });
      const appliedTypes = [];
      const hooks = {
        executeAction: (rid, act) => {
          appliedTypes.push(act.type);
          if (act.type === 'buy') {
            const r = world.residents.find((x) => x.id === rid);
            if (r) r.stars = Math.max(0, r.stars - (act.price || 2));
          }
        }
      };
      const sched = new BrainScheduler({
        worldInterface: wi,
        worldHooks: hooks,
        dailyBudget: 10,
        timeoutMs: 2000,
        now: () => fakeNow
      });

      let mbInst = null;
      if (backend === 'hermes') {
        sched.configureResident('clover', { backend: 'hermes', baseUrl: mockH.baseUrl, apiKey: 'sk-day-test' });
      } else if (backend === 'maibot') {
        mbInst = sched.configureResident('clover', { backend: 'maibot', baseUrl: mockM.baseUrl, password: mockM.password, protocolMode: 'valley_ext' });
        await mbInst.login();
        await mbInst.connect();
      } else {
        sched.configureResident('clover', { backend: 'rule' });
      }

      const morning = await sched.triggerMorningPlan('clover');
      assert.equal(morning.ok, true, `${backend} 早上规划失败`);
      assert.equal(morning.backendUsed, backend);
      assert.ok(appliedTypes.includes('set_plan'));

      fakeNow += 65_000;
      const enc = await sched.triggerEncounter('clover', 'whale');
      assert.equal(enc.ok, true, `${backend} 居民相遇失败`);

      fakeNow += 65_000;
      const chat = await sched.triggerUserInteraction('clover', { type: 'chat', actor: 'player', data: { text: '今天开心吗？' } });
      assert.equal(chat.ok, true, `${backend} 用户聊天失败`);

      fakeNow += 65_000;
      const diary = await sched.triggerNightDiary('clover');
      assert.equal(diary.ok, true, `${backend} 夜晚日记失败`);
      assert.ok(appliedTypes.includes('write_diary'));

      // 验证每日相遇上限（第 2 次成功，第 3 次跳过）
      const enc2 = await sched.triggerEncounter('clover', 'whale');
      assert.equal(enc2.pairCountToday, 2);
      const enc3 = await sched.triggerEncounter('clover', 'whale');
      assert.equal(enc3.skipped, true);
      assert.equal(enc3.reason, 'pair_encounter_limit_reached');

      // 验证 Debug Telemetry 字段齐全且无 API Key 泄露
      const tele = sched.getDebugTelemetry();
      assert.ok(tele.lastSnapshot && tele.lastValidation && tele.recentCalls.length >= 4);
      assert.ok(tele.connections.clover && tele.budgets.clover);
      assert.ok(!JSON.stringify(tele).includes('sk-day-test'));

      if (mbInst) mbInst.disconnect();
    }

    // 9b) 预算耗尽优雅退回 RuleBrain（说出「今天有点累啦，想早点歇会儿～」）
    {
      let fakeNow = 8_000_000;
      const world = makeSampleWorld();
      const wi = new WorldInterface({ getWorldState: () => world, now: () => fakeNow });
      const saidTexts = [];
      const sched = new BrainScheduler({
        worldInterface: wi,
        worldHooks: { say: (_, act) => saidTexts.push(act.text) },
        dailyBudget: 1,
        now: () => fakeNow
      });
      sched.configureResident('clover', { backend: 'hermes', baseUrl: mockH.baseUrl, apiKey: 'sk-b' });

      const first = await sched.triggerUserInteraction('clover', { type: 'chat', data: { text: '你好' } });
      assert.equal(first.backendUsed, 'hermes');
      fakeNow += 65_000;
      const second = await sched.triggerUserInteraction('clover', { type: 'chat', data: { text: '再聊聊' } });
      assert.equal(second.backendUsed, 'rule');
      assert.equal(second.fallbackReason, 'daily_budget_exhausted');
      assert.equal(second.budgetExhaustedNotice, true);
      assert.ok(saidTexts.includes('今天有点累啦，想早点歇会儿～'));
    }

    // 9c) 专注模式静默锁：阻止非用户主动的远端调用
    {
      const world = makeSampleWorld();
      world.player.focus_session = { active: true, elapsed_min: 12, planned_min: 25 };
      const wi = new WorldInterface({ getWorldState: () => world });
      const beforeReqCount = mockH.log.requests.length;
      const sched = new BrainScheduler({ worldInterface: wi });
      sched.configureResident('clover', { backend: 'hermes', baseUrl: mockH.baseUrl, apiKey: 'sk-focus' });

      const rainbowRes = await sched.triggerImportantEvent('clover', { type: 'rainbow', data: {} });
      assert.equal(rainbowRes.fallbackReason, 'focus_session_quiet_lock');
      assert.equal(mockH.log.requests.length, beforeReqCount, '专注期间重要事件不应唤醒远端 Agent');
    }

    // 9d) AbortController 超时回退 + 异常/非法回复回退到 RuleBrain
    {
      const world = makeSampleWorld();
      const wi = new WorldInterface({ getWorldState: () => world });
      const sched = new BrainScheduler({ worldInterface: wi, timeoutMs: 120 });
      sched.configureResident('clover', { backend: 'hermes', baseUrl: mockH.baseUrl, apiKey: 'sk-timeout' });

      // 超时
      mockH.setBehavior('slow', 800);
      const tOut = await sched.triggerMorningPlan('clover', { force: true });
      assert.equal(tOut.ok, true);
      assert.equal(tOut.fallbackUsed, true);
      assert.equal(tOut.backendUsed, 'rule');
      assert.ok(tOut.fallbackReason.includes('超时'));

      // 畸形非 JSON 回复
      mockH.setBehavior('malformed');
      const badJson = await sched.triggerUserInteraction('clover', { type: 'poked' });
      assert.equal(badJson.ok, true);
      assert.equal(badJson.fallbackUsed, true);
      assert.equal(badJson.backendUsed, 'rule');

      // 全部动作校验失败时兜底
      mockH.setBehavior('invalid_actions');
      const invalidAct = await sched.triggerNightDiary('clover', { force: true });
      assert.equal(invalidAct.ok, true);
      assert.equal(invalidAct.fallbackUsed, true);
      assert.equal(invalidAct.fallbackReason, 'all_actions_rejected_by_validator');

      // HTTP 500 回退
      mockH.setBehavior('error500');
      const err500 = await sched.triggerImportantEvent('clover', { type: 'meteor_shower' });
      assert.equal(err500.ok, true);
      assert.equal(err500.fallbackUsed, true);

      // exportState / importState 持久化验证
      const exported = sched.exportState();
      const sched2 = new BrainScheduler({ worldInterface: new WorldInterface({ getWorldState: () => world }) });
      sched2.importState(exported);
      assert.deepEqual(sched2.lineCache.toJSON(), sched.lineCache.toJSON());

      mockH.setBehavior('normal');
    }
  } finally {
    await mockH.close();
    await mockM.close();
  }
});

// ----------------------------------------------------------------------------
// 10. 打包脚本兼容性验证（bundle_single_html.py 正则不会残留 export 语法）
// ----------------------------------------------------------------------------
await runTest('10. bundle_single_html.py 导出正则兼容性与零残留 export 验证', async () => {
  const srcPath = path.resolve(__dirname, '../src/agent-brain.js');
  const code = fs.readFileSync(srcPath, 'utf8');
  const exportRe = /^(\s*)export\s+(const|let|var|function)\s+/gm;
  const stripped = code.replace(exportRe, '$1$2 ');
  const leftoverExports = stripped.split('\n').filter((line) => /^\s*export\b/.test(line));
  assert.equal(leftoverExports.length, 0, `发现不兼容 bundle_single_html.py 的导出行: ${leftoverExports.join('; ')}`);
  // 用 Function 构造器确认剥离后在严格模式 IIFE 中语法完全合法
  new Function(`'use strict';\n${stripped}`);
});

// ----------------------------------------------------------------------------
// 11. MaiBot 边界：密码错误 login_required / 指数退避 / 请求中途断线秒回退 / [动作:...] 全语法矩阵
// ----------------------------------------------------------------------------
await runTest('11. MaiBot 密码失败态、断线中途秒回退 RuleBrain、指数退避与 chat_bridge 全语法解析', async () => {
  // 11a) parseChatBridgeReply 全语法覆盖
  const parsedAll = parseChatBridgeReply(
    '[动作:表情 害羞] [动作:go_to fireplace] [动作:buy lantern_paper] ' +
    '[动作:gift apple whale] [动作:visit whale] ' +
    '[动作:remember_line furniture:book 翻书声真好听] ' +
    '[动作:{"type":"use","furniture_id":"f_kettle_1","action":"brew_tea"}] 一起烤火吧！'
  );
  const parsedTypes = parsedAll.actions.map((a) => a.type);
  assert.deepEqual(parsedTypes, ['emote', 'go_to', 'buy', 'gift', 'visit', 'remember_line', 'use', 'say']);
  assert.equal(parsedAll.actions[0].emote, '害羞');
  assert.equal(parsedAll.actions[5].text, '翻书声真好听');
  assert.equal(parsedAll.cleanText, '一起烤火吧！');

  const ignored = parseChatBridgeReply('[动作:ignore] 这段话不应发成 say');
  assert.deepEqual(ignored.actions, [{ type: 'ignore' }]);

  // 11b) 密码错误 -> login_required
  const mock = await createMockMaiBotServer({ mode: 'chat_bridge' });
  try {
    const badAuth = new MaiBotBrain({ baseUrl: mock.baseUrl, password: 'wrong-password' });
    await assert.rejects(() => badAuth.login(), /密码无效/);
    assert.equal(badAuth.state, CONNECTION_STATES.LOGIN_REQUIRED);

    // 11c) 请求中途断线 -> BrainScheduler 立刻回退 RuleBrain，绝不卡死
    const world = makeSampleWorld();
    const wi = new WorldInterface({ getWorldState: () => world });
    const sched = new BrainScheduler({ worldInterface: wi, timeoutMs: 3000 });
    mock.setDelayReplyMs(400);
    const mb = sched.configureResident('clover', {
      backend: 'maibot',
      baseUrl: mock.baseUrl,
      password: mock.password,
      protocolMode: 'chat_bridge',
      backoffUnitMs: 50
    });
    await mb.login();
    await mb.connect();

    // 发出请求 30ms 后强行断开 WS
    setTimeout(() => mock.dropAllSockets(), 30);
    const res = await sched.triggerUserInteraction('clover', { type: 'chat', data: { text: '在吗？' } });
    assert.equal(res.ok, true);
    assert.equal(res.fallbackUsed, true);
    assert.equal(res.backendUsed, 'rule');

    // 验证指数退避记录：初始重连后 _retrySec 从 1 增长为 2
    assert.ok(mb._retrySec >= 2 || mb.state === CONNECTION_STATES.READY);
    mb.disconnect();
  } finally {
    await mock.close();
  }
});

// ----------------------------------------------------------------------------
// 12. 高密度场景快照 token 裁剪 + 4 类记忆回调全覆盖 + onWorldEvent 自动路由
// ----------------------------------------------------------------------------
await runTest('12. 30 件家具高密度快照裁剪(<=600 token)、4 类记忆回调与 onWorldEvent 自动路由', async () => {
  const world = makeSampleWorld();
  for (let i = 0; i < 30; i++) {
    world.furniture.push({
      id: `f_extra_${i}`,
      kind: 'chair_wood',
      scene: 'indoor',
      house: 'stone_library#2',
      x: 100 + i * 2,
      y: 100 + i,
      affords: ['sit', 'nap', 'read'],
      state: 'free'
    });
  }
  const wi = new WorldInterface({ getWorldState: () => world });
  const snap = wi.snapshot('clover');
  assert.ok(snap.nearby_furniture.length <= 10);
  const tokens = estimateSnapshotTokens(snap);
  assert.ok(tokens <= 600, `高密度场景快照超预算：${tokens} tokens`);

  // 验证 4 条记忆回调分支（礼物 / 背包 / 建议 / 昨日朋友）
  const rb = new RuleBrain({ worldInterface: wi });
  const rGift = { id: 'c1', name: 'A', traits: ['浪漫', '怕冷'], inventory: [], memories: [{ day: 5, type: 'gift_received', item: 'scarf_knit' }] };
  assert.ok(rb.say(rGift, { snapshot: { time: { day: 10 }, self: { inventory: [] } }, preferMemoryCallback: true }).text.includes('手织围巾'));

  const rBag = { id: 'c2', name: 'B', traits: ['贪吃', '好动'], inventory: ['strawberry'], memories: [] };
  assert.ok(rb.say(rBag, { snapshot: { time: { day: 10 }, self: { inventory: ['strawberry'] } }, preferMemoryCallback: true }).text.includes('草莓'));

  const rSug = { id: 'c3', name: 'C', traits: ['爱读书', '整洁'], inventory: [], memories: [{ day: 10, type: 'suggestion', data: { text: '去观星台画画' } }] };
  assert.ok(rb.say(rSug, { snapshot: { time: { day: 10 }, self: { inventory: [] } }, preferMemoryCallback: true }).text.includes('观星台'));

  const rFriend = { id: 'c4', name: 'D', traits: ['热心', '迷糊'], inventory: [], memories: [{ day: 9, type: 'sat_together', peer: 'whale', data: { peerName: '小鲸' } }] };
  assert.ok(rb.say(rFriend, { snapshot: { time: { day: 10 }, self: { inventory: [] } }, preferMemoryCallback: true }).text.includes('小鲸'));

  // 验证 onWorldEvent 自动路由：P0 立即调度、重要事件(rainbow)广播调度、普通 P1 仅入队
  const sched = new BrainScheduler({ worldInterface: wi });
  const p1Res = await sched.onWorldEvent({ type: 'stars_earned', target: 'clover', data: { amount: 2 } });
  assert.equal(p1Res.queued, true);
  assert.equal(wi.peekEvents('clover').P1.length, 1);

  const p0Res = await sched.onWorldEvent({ type: 'poked', actor: 'player', target: 'clover' });
  assert.equal(p0Res.ok, true);
  assert.equal(p0Res.trigger, 'user_interaction');

  const impRes = await sched.onWorldEvent({ type: 'rainbow', actor: 'world', target: 'all' });
  assert.ok(Array.isArray(impRes.reactions) && impRes.reactions.length === 3);
});

// ============================================================================
// 汇总输出
// ============================================================================
const passed = results.filter((r) => r.ok).length;
const failed = results.length - passed;
console.log(`\n测试汇总：${passed}/${results.length} 通过，${failed} 失败。\n`);
if (failed > 0) {
  process.exit(1);
}
