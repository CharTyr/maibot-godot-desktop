#!/usr/bin/env node
/**
 * Mai Valley · Hermes Agent Optional Local WebSocket <-> HTTP MCP Bridge (05-Agent接入.md §7.B)
 *
 * 零第三方依赖（仅使用 Node.js 内置模块）：
 *  - 本地 WebSocket 服务 (ws://127.0.0.1:<port>/ws?residentId=<id>)：
 *      供 Mai Valley 网页端连接，实时推送场景快照 (world_snapshot) 与事件 (world_event)，
 *      并接收经校验的动作指令 (execute_action) 返回执行结果 (action_result)。
 *  - HTTP MCP JSON-RPC 2.0 服务 (POST http://127.0.0.1:<port>/mcp) & 可选 --stdio 模式：
 *      暴露 5 个只读感知查询工具 + 11 个白名单行动工具（共 16 个 MCP 工具），
 *      内置专注静默降级、说词字数与每分钟频控、家具 affords 校验、商店货架校验、关系门槛校验。
 *
 * 用法：
 *   node valley/tools/hermes_mcp_bridge.mjs --port 8765
 *   node valley/tools/hermes_mcp_bridge.mjs --stdio
 *   node valley/tools/hermes_mcp_bridge.mjs --self-test
 */

import http from 'node:http';
import net from 'node:net';
import crypto from 'node:crypto';
import readline from 'node:readline';

const BRIDGE_VERSION = '1.0.0';
const MCP_PROTOCOL_VERSION = '2024-11-05';
const WS_MAGIC_GUID = '258EAFA5-E914-47DA-95CA-C5AB0DC85B11';

const VALID_EMOTES = ['开心', '害羞', '困', '生气', '爱心', '问号', '音符'];
const EMOTE_ALIASES = {
  happy: '开心', joy: '开心', smile: '开心', 开心: '开心',
  shy: '害羞', blush: '害羞', 害羞: '害羞',
  sleepy: '困', tired: '困', 困: '困',
  angry: '生气', pout: '生气', 生气: '生气',
  heart: '爱心', love: '爱心', 爱心: '爱心',
  question: '问号', curious: '问号', 问号: '问号',
  music: '音符', note: '音符', 音符: '音符'
};
const RELATION_ORDER = ['认识', '熟悉', '好朋友', '挚友'];
const KNOWN_LOCATIONS = new Set([
  'home', 'main_house', 'shop', 'shop_stall', 'dock', 'harbor',
  'observatory', 'campfire', 'mailbox', 'garden', 'courtyard', 'meadow', 'outdoor', 'indoor'
]);

// ============================================================================
// 1. 16 个标准 MCP 工具定义（5 查询类 + 11 白名单行动类，严格对齐 05-Agent接入.md）
// ============================================================================

export const MCP_TOOLS = [
  // --- 5 Query Tools ---
  {
    name: 'look_around',
    description: '感知麦麦谷当前场景快照（时间、天气、自身状态、附近家具与可用行为 affords、附近居民、专注状态与近期摘要）。',
    inputSchema: {
      type: 'object',
      properties: {
        resident_id: { type: 'string', description: '可选居民 ID，省略时使用默认已连接居民' }
      }
    }
  },
  {
    name: 'get_inventory',
    description: '查看居民自己的星星数量、手持物品、背包物品与收到的纪念礼物。',
    inputSchema: {
      type: 'object',
      properties: {
        resident_id: { type: 'string', description: '可选居民 ID' }
      }
    }
  },
  {
    name: 'get_shop',
    description: '查看今日岛上小摊货架商品、价格与当前可用星星数（星星由居民自己决定怎么花）。',
    inputSchema: {
      type: 'object',
      properties: {
        resident_id: { type: 'string', description: '可选居民 ID' }
      }
    }
  },
  {
    name: 'get_relationships',
    description: '查看居民与其他伙伴的关系等级（认识/熟悉/好朋友/挚友）与互动状态。',
    inputSchema: {
      type: 'object',
      properties: {
        resident_id: { type: 'string', description: '可选居民 ID' }
      }
    }
  },
  {
    name: 'get_today_log',
    description: '获取今天岛上发生的事件摘要与日志列表（用于写夜晚日记或回忆回调）。',
    inputSchema: {
      type: 'object',
      properties: {
        resident_id: { type: 'string', description: '可选居民 ID' },
        limit: { type: 'integer', minimum: 1, maximum: 50, description: '返回最近条数，默认 20' }
      }
    }
  },

  // --- 11 Whitelisted Action Tools ---
  {
    name: 'say',
    description: '在头顶显示温暖简短的对话气泡（≤60 字，每分钟最多 2 次；专注期间非直接回应会自动降级为安静表情）。',
    inputSchema: {
      type: 'object',
      required: ['text'],
      properties: {
        text: { type: 'string', maxLength: 60, description: '对话内容（≤60 字）' },
        emote: { type: 'string', enum: VALID_EMOTES, description: '可选附带表情气泡' },
        direct_reply: { type: 'boolean', description: '是否在回复用户主动发起的聊天' },
        resident_id: { type: 'string' }
      }
    }
  },
  {
    name: 'emote',
    description: '在头顶弹出可爱像素表情气泡（开心/害羞/困/生气/爱心/问号/音符）。',
    inputSchema: {
      type: 'object',
      required: ['type'],
      properties: {
        type: { type: 'string', enum: VALID_EMOTES, description: '表情类型' },
        resident_id: { type: 'string' }
      }
    }
  },
  {
    name: 'go_to',
    description: '让本地寻路控制器走到指定家具 ID、附近居民 ID 或岛上地点。',
    inputSchema: {
      type: 'object',
      required: ['target'],
      properties: {
        target: { type: 'string', description: '家具 ID、居民 ID 或地点名（home/shop/dock/observatory/campfire/garden 等）' },
        resident_id: { type: 'string' }
      }
    }
  },
  {
    name: 'use',
    description: '使用附近空闲家具执行其 affords 允许的行为（如 sit、read、brew_tea、nap）。',
    inputSchema: {
      type: 'object',
      required: ['furniture_id', 'action'],
      properties: {
        furniture_id: { type: 'string', description: '附近家具 ID' },
        action: { type: 'string', description: '必须属于该家具 affords 列表中的行为' },
        resident_id: { type: 'string' }
      }
    }
  },
  {
    name: 'buy',
    description: '用居民自己的星星在今日岛上小摊买下一件心仪商品（必须在 shop_today 中且星星足够）。',
    inputSchema: {
      type: 'object',
      required: ['item_id'],
      properties: {
        item_id: { type: 'string', description: '今日货架商品 ID' },
        resident_id: { type: 'string' }
      }
    }
  },
  {
    name: 'gift',
    description: '将背包中的物品作为礼物送给附近的另一位居民。',
    inputSchema: {
      type: 'object',
      required: ['item_id', 'to'],
      properties: {
        item_id: { type: 'string', description: '背包中拥有的物品 ID' },
        to: { type: 'string', description: '附近目标居民 ID' },
        resident_id: { type: 'string' }
      }
    }
  },
  {
    name: 'visit',
    description: '去另一位居民的小屋串门（需达到「好朋友」及以上关系等级）。',
    inputSchema: {
      type: 'object',
      required: ['resident_id'],
      properties: {
        resident_id: { type: 'string', description: '要拜访的目标居民 ID' },
        self_id: { type: 'string', description: '发起串门的自身居民 ID（可选）' }
      }
    }
  },
  {
    name: 'set_plan',
    description: '设定今天的自主生活日程时间块（通常在早晨规划时调用）。',
    inputSchema: {
      type: 'object',
      required: ['blocks'],
      properties: {
        blocks: {
          type: 'array',
          minItems: 1,
          maxItems: 12,
          items: {
            type: 'object',
            required: ['from', 'to', 'activity'],
            properties: {
              from: { type: 'string', description: '起始时间 HH:MM' },
              to: { type: 'string', description: '结束时间 HH:MM' },
              activity: { type: 'string', description: '活动名称' },
              target: { type: 'string', description: '可选目标地点或家具' }
            }
          }
        },
        resident_id: { type: 'string' }
      }
    }
  },
  {
    name: 'write_diary',
    description: '写下今晚的岛上小日记（≤300 字）与心情标签，存入居民手账本。',
    inputSchema: {
      type: 'object',
      required: ['text', 'mood'],
      properties: {
        text: { type: 'string', maxLength: 300, description: '日记正文（≤300 字）' },
        mood: { type: 'string', description: '心情词（如 温暖、惬意、小期待）' },
        resident_id: { type: 'string' }
      }
    }
  },
  {
    name: 'remember_line',
    description: '缓存一句个性化口头禅或对某物/天气的评价，供离线 RuleBrain 日常复用以节省 token。',
    inputSchema: {
      type: 'object',
      required: ['key', 'text'],
      properties: {
        key: { type: 'string', description: '记忆键（如 weather:light_rain 或 item:teacup_blue）' },
        text: { type: 'string', maxLength: 80, description: '要记住的台词（≤80 字）' },
        resident_id: { type: 'string' }
      }
    }
  },
  {
    name: 'ignore',
    description: '安静沉浸在当前小事中，本次不作额外发言或打断。',
    inputSchema: {
      type: 'object',
      properties: {
        reason: { type: 'string', description: '可选内心小理由' },
        resident_id: { type: 'string' }
      }
    }
  }
];

const QUERY_TOOL_NAMES = new Set(['look_around', 'get_inventory', 'get_shop', 'get_relationships', 'get_today_log']);
const ACTION_TOOL_NAMES = new Set(['say', 'emote', 'go_to', 'use', 'buy', 'gift', 'visit', 'set_plan', 'write_diary', 'remember_line', 'ignore']);

// ============================================================================
// 2. 零依赖 RFC 6455 WebSocket 编解码（同时支持服务端与自测客户端）
// ============================================================================

function encodeWsFrame(payloadBuf, opcode = 0x1, maskClient = false) {
  const payload = Buffer.isBuffer(payloadBuf) ? payloadBuf : Buffer.from(String(payloadBuf), 'utf8');
  const len = payload.length;
  const header = [];
  header.push(0x80 | (opcode & 0x0f)); // FIN = 1
  const maskBit = maskClient ? 0x80 : 0x00;

  if (len < 126) {
    header.push(maskBit | len);
  } else if (len < 65536) {
    header.push(maskBit | 126, (len >> 8) & 0xff, len & 0xff);
  } else {
    header.push(
      maskBit | 127,
      0, 0, 0, 0,
      (len >>> 24) & 0xff, (len >>> 16) & 0xff, (len >>> 8) & 0xff, len & 0xff
    );
  }

  const hBuf = Buffer.from(header);
  if (!maskClient) {
    return Buffer.concat([hBuf, payload]);
  }
  const maskKey = crypto.randomBytes(4);
  const masked = Buffer.allocUnsafe(len);
  for (let i = 0; i < len; i++) {
    masked[i] = payload[i] ^ maskKey[i & 3];
  }
  return Buffer.concat([hBuf, maskKey, masked]);
}

function attachWsFrameParser(socket, handlers) {
  let recvBuf = Buffer.alloc(0);

  socket.on('data', (chunk) => {
    recvBuf = Buffer.concat([recvBuf, chunk]);
    while (recvBuf.length >= 2) {
      const b0 = recvBuf[0];
      const b1 = recvBuf[1];
      const opcode = b0 & 0x0f;
      const masked = (b1 & 0x80) !== 0;
      let payloadLen = b1 & 0x7f;
      let offset = 2;

      if (payloadLen === 126) {
        if (recvBuf.length < 4) return;
        payloadLen = recvBuf.readUInt16BE(2);
        offset = 4;
      } else if (payloadLen === 127) {
        if (recvBuf.length < 10) return;
        const hi = recvBuf.readUInt32BE(2);
        const lo = recvBuf.readUInt32BE(6);
        payloadLen = hi * 4294967296 + lo;
        offset = 10;
      }

      const maskLen = masked ? 4 : 0;
      if (recvBuf.length < offset + maskLen + payloadLen) return;

      let payload = recvBuf.subarray(offset + maskLen, offset + maskLen + payloadLen);
      if (masked) {
        const maskKey = recvBuf.subarray(offset, offset + 4);
        const unmasked = Buffer.allocUnsafe(payloadLen);
        for (let i = 0; i < payloadLen; i++) {
          unmasked[i] = payload[i] ^ maskKey[i & 3];
        }
        payload = unmasked;
      }

      recvBuf = recvBuf.subarray(offset + maskLen + payloadLen);

      if (opcode === 0x8) {
        try { socket.write(encodeWsFrame(Buffer.alloc(0), 0x8, false)); } catch {}
        socket.end();
        if (handlers.onClose) handlers.onClose();
        return;
      }
      if (opcode === 0x9) {
        try { socket.write(encodeWsFrame(payload, 0xA, false)); } catch {}
        continue;
      }
      if (opcode === 0xA) continue; // pong
      if (opcode === 0x1 && handlers.onText) {
        handlers.onText(payload.toString('utf8'));
      }
    }
  });

  socket.on('close', () => {
    if (handlers.onClose) handlers.onClose();
  });
  socket.on('error', () => {
    if (handlers.onClose) handlers.onClose();
  });
}

// ============================================================================
// 3. 行动白名单校验器（与 agent-brain.js / 05-Agent接入.md 第 4 节严格一致）
// ============================================================================

function normalizeEmote(raw) {
  if (typeof raw !== 'string') return null;
  const t = raw.trim();
  return EMOTE_ALIASES[t] || EMOTE_ALIASES[t.toLowerCase()] || null;
}

function relationRank(rel) {
  const idx = RELATION_ORDER.indexOf(String(rel || '').trim());
  return idx >= 0 ? idx : 0;
}

function normalizeShopEntry(entry) {
  if (typeof entry === 'string') return { id: entry, price: 1 };
  if (entry && typeof entry === 'object') {
    return {
      id: String(entry.id || entry.item_id || ''),
      name: entry.name || entry.id,
      price: Number.isFinite(entry.price) ? entry.price : (Number.isFinite(entry.stars) ? entry.stars : 1)
    };
  }
  return { id: '', price: 1 };
}

function validateAndNormalizeAction(toolName, args, ctx) {
  const snapshot = ctx.snapshot || {};
  const self = snapshot.self || {};
  const player = snapshot.player || {};
  const focusActive = Boolean(player.focus_session && player.focus_session.active);
  const nowMs = Date.now();

  if (toolName === 'say') {
    const rawText = String(args.text ?? '').replace(/\s+/g, ' ').trim();
    if (!rawText) return { ok: false, error: 'say.text 不能为空' };
    const text = rawText.length > 60 ? rawText.slice(0, 59) + '…' : rawText;
    const emote = args.emote ? normalizeEmote(args.emote) : null;

    // 专注期间非直接对话自动降级为安静表情
    if (focusActive && !args.direct_reply) {
      return {
        ok: true,
        downgraded: true,
        note: '用户正在专注陪伴中，已自动将 say 降级为安静表情气泡',
        action: { type: 'emote', emote: emote || '爱心', originalText: text }
      };
    }

    // say 限流：每分钟最多 2 次
    ctx.sayTimestamps = (ctx.sayTimestamps || []).filter((ts) => nowMs - ts < 60_000);
    if (ctx.sayTimestamps.length >= 2) {
      return { ok: false, error: 'say 触发每分钟最多 2 次限流，请改用安静 emote 或稍后再说' };
    }
    ctx.sayTimestamps.push(nowMs);
    return {
      ok: true,
      action: { type: 'say', text, ...(emote ? { emote } : {}) }
    };
  }

  if (toolName === 'emote') {
    const em = normalizeEmote(args.type);
    if (!em) return { ok: false, error: `无效表情 type，需为：${VALID_EMOTES.join('/')}` };
    return { ok: true, action: { type: 'emote', emote: em } };
  }

  if (toolName === 'go_to') {
    const target = String(args.target ?? '').trim();
    if (!target) return { ok: false, error: 'go_to.target 不能为空' };
    const furnIds = new Set((snapshot.nearby_furniture || []).map((f) => f.id));
    const resIds = new Set((snapshot.nearby_residents || []).map((r) => r.id));
    if (!KNOWN_LOCATIONS.has(target) && !furnIds.has(target) && !resIds.has(target)) {
      return { ok: false, error: `未知目标 "${target}"，不在附近家具/居民或已知地点中` };
    }
    return { ok: true, action: { type: 'go_to', target } };
  }

  if (toolName === 'use') {
    const fid = String(args.furniture_id ?? '').trim();
    const act = String(args.action ?? '').trim();
    const furn = (snapshot.nearby_furniture || []).find((f) => f.id === fid);
    if (!furn) return { ok: false, error: `附近找不到家具 "${fid}"` };
    if (furn.state === 'occupied' || furn.state === 'busy') {
      return { ok: false, error: `家具 "${fid}" 当前已被占用` };
    }
    const affords = Array.isArray(furn.affords) ? furn.affords : [];
    if (!affords.includes(act)) {
      return { ok: false, error: `家具 "${fid}" 不支持行为 "${act}"（允许：${affords.join(', ')}）` };
    }
    return { ok: true, action: { type: 'use', furniture_id: fid, action: act } };
  }

  if (toolName === 'buy') {
    const itemId = String(args.item_id ?? '').trim();
    const shop = (snapshot.shop_today || []).map(normalizeShopEntry);
    const entry = shop.find((s) => s.id === itemId);
    if (!entry) return { ok: false, error: `商品 "${itemId}" 不在今日货架 shop_today 中` };
    const stars = Number(self.stars ?? 0);
    if (stars < entry.price) {
      return { ok: false, error: `星星不足：需要 ${entry.price} 颗，当前仅有 ${stars} 颗` };
    }
    return { ok: true, action: { type: 'buy', item_id: itemId, price: entry.price } };
  }

  if (toolName === 'gift') {
    const itemId = String(args.item_id ?? '').trim();
    const to = String(args.to ?? '').trim();
    const inv = Array.isArray(self.inventory) ? self.inventory : [];
    if (!inv.includes(itemId)) return { ok: false, error: `背包中没有物品 "${itemId}"` };
    const targetRes = (snapshot.nearby_residents || []).find((r) => r.id === to);
    if (!targetRes) return { ok: false, error: `目标居民 "${to}" 不在附近` };
    return { ok: true, action: { type: 'gift', item_id: itemId, to } };
  }

  if (toolName === 'visit') {
    const targetId = String(args.resident_id ?? '').trim();
    const allRels = ctx.relationships || snapshot.nearby_residents || [];
    const targetRes = allRels.find((r) => r.id === targetId);
    if (!targetRes) return { ok: false, error: `找不到居民 "${targetId}"` };
    if (relationRank(targetRes.relation) < 2) {
      return { ok: false, error: `与 ${targetRes.name || targetId} 当前关系为「${targetRes.relation || '认识'}」，需达到「好朋友」以上才能串门` };
    }
    return { ok: true, action: { type: 'visit', resident_id: targetId } };
  }

  if (toolName === 'set_plan') {
    if (!Array.isArray(args.blocks) || args.blocks.length === 0) {
      return { ok: false, error: 'set_plan.blocks 需为非空日程数组' };
    }
    const cleanBlocks = args.blocks.slice(0, 12).map((b) => ({
      from: String(b.from || '08:00').slice(0, 5),
      to: String(b.to || '09:00').slice(0, 5),
      activity: String(b.activity || '散步').slice(0, 24),
      ...(b.target ? { target: String(b.target).slice(0, 32) } : {})
    }));
    return { ok: true, action: { type: 'set_plan', blocks: cleanBlocks } };
  }

  if (toolName === 'write_diary') {
    const raw = String(args.text ?? '').trim();
    if (!raw) return { ok: false, error: 'write_diary.text 不能为空' };
    const text = raw.length > 300 ? raw.slice(0, 299) + '…' : raw;
    const mood = String(args.mood || '平静').trim().slice(0, 16);
    return { ok: true, action: { type: 'write_diary', text, mood } };
  }

  if (toolName === 'remember_line') {
    const key = String(args.key ?? '').trim().slice(0, 64);
    const text = String(args.text ?? '').trim().slice(0, 80);
    if (!key || !text) return { ok: false, error: 'remember_line 需要非空的 key 与 text' };
    return { ok: true, action: { type: 'remember_line', key, text } };
  }

  if (toolName === 'ignore') {
    return { ok: true, action: { type: 'ignore', reason: String(args.reason || '').slice(0, 60) } };
  }

  return { ok: false, error: `未知或禁止的动作: ${toolName}` };
}

// ============================================================================
// 4. Bridge 核心状态与 HTTP + WebSocket 服务器
// ============================================================================

export function createHermesMcpBridge(options = {}) {
  const host = options.host || '127.0.0.1';
  const port = options.port !== undefined ? Number(options.port) : 8765;
  const actionTimeoutMs = options.actionTimeoutMs || 8000;

  // residentId -> { socket, snapshot, todayLog, relationships, sayTimestamps, lastSeen }
  const residents = new Map();
  const pendingCalls = new Map(); // callId -> { resolve, timer }
  let defaultResidentId = null;

  function ensureResidentState(residentId) {
    const id = String(residentId || defaultResidentId || 'default').trim();
    let st = residents.get(id);
    if (!st) {
      st = {
        id,
        socket: null,
        snapshot: null,
        todayLog: [],
        relationships: [],
        sayTimestamps: [],
        lastSeen: Date.now()
      };
      residents.set(id, st);
    }
    if (!defaultResidentId) defaultResidentId = id;
    return st;
  }

  function resolveResident(args) {
    const reqId = (args && (args.self_id || (args.resident_id && !args._targetIsResident ? args.resident_id : null))) || null;
    if (reqId && residents.has(reqId)) return residents.get(reqId);
    if (defaultResidentId && residents.has(defaultResidentId)) return residents.get(defaultResidentId);
    const first = residents.values().next().value;
    return first || ensureResidentState(reqId || 'default');
  }

  function sendWsJson(socket, obj) {
    if (!socket || socket.destroyed) return false;
    try {
      socket.write(encodeWsFrame(JSON.stringify(obj), 0x1, false));
      return true;
    } catch {
      return false;
    }
  }

  function dispatchToBrowser(st, msg) {
    if (!st.socket || st.socket.destroyed) {
      return Promise.resolve({ delivered: false, mode: 'cached_offline' });
    }
    const callId = crypto.randomBytes(8).toString('hex');
    return new Promise((resolve) => {
      const timer = setTimeout(() => {
        pendingCalls.delete(callId);
        resolve({ delivered: false, timeout: true, error: '浏览器端响应超时' });
      }, actionTimeoutMs);
      pendingCalls.set(callId, { resolve, timer });
      sendWsJson(st.socket, { ...msg, callId, residentId: st.id });
    });
  }

  async function handleToolCall(name, rawArgs) {
    const args = (rawArgs && typeof rawArgs === 'object') ? rawArgs : {};

    if (!QUERY_TOOL_NAMES.has(name) && !ACTION_TOOL_NAMES.has(name)) {
      return {
        isError: true,
        payload: { ok: false, error: `工具 "${name}" 不在 Mai Valley 白名单中（网页版不支持宿主机截屏或系统应用读取）。` }
      };
    }

    const st = resolveResident(name === 'visit' ? { self_id: args.self_id } : args);

    if (QUERY_TOOL_NAMES.has(name)) {
      // 如果浏览器在线，尝试请求一次最新快照（短超时兜底使用缓存）
      if (st.socket && !st.socket.destroyed && !st.snapshot) {
        await dispatchToBrowser(st, { type: 'request_snapshot' });
      }
      const snap = st.snapshot || {
        time: { clock: '09:00', day: 1, season: 'spring', weather: 'sunny', daylight: 'morning' },
        self: { id: st.id, name: st.id, traits: [], mood: 0.75, energy: 0.8, stars: 0, inventory: [] },
        nearby_furniture: [],
        nearby_residents: [],
        player: { focus_session: { active: false }, last_interaction_min_ago: 0 },
        shop_today: [],
        recent_events_summary: '岛上此刻风和日丽。'
      };

      if (name === 'look_around') {
        return {
          isError: false,
          payload: {
            connected: Boolean(st.socket && !st.socket.destroyed),
            time: snap.time,
            self: snap.self,
            nearby_furniture: snap.nearby_furniture || [],
            nearby_residents: snap.nearby_residents || [],
            player: snap.player || { focus_session: { active: false } },
            recent_events_summary: snap.recent_events_summary || ''
          }
        };
      }
      if (name === 'get_inventory') {
        return {
          isError: false,
          payload: {
            resident_id: snap.self?.id || st.id,
            stars: Number(snap.self?.stars ?? 0),
            holding: snap.self?.holding ?? null,
            inventory: snap.self?.inventory || [],
            gifts_received: snap.self?.gifts_received || []
          }
        };
      }
      if (name === 'get_shop') {
        return {
          isError: false,
          payload: {
            stars: Number(snap.self?.stars ?? 0),
            shop_today: (snap.shop_today || []).map(normalizeShopEntry),
            note: '星星由居民按自己的口味决定购买，看护者只能提建议。'
          }
        };
      }
      if (name === 'get_relationships') {
        const list = (st.relationships && st.relationships.length)
          ? st.relationships
          : (snap.nearby_residents || []);
        return {
          isError: false,
          payload: {
            resident_id: snap.self?.id || st.id,
            relationships: list
          }
        };
      }
      if (name === 'get_today_log') {
        const limit = Math.max(1, Math.min(50, Number(args.limit) || 20));
        return {
          isError: false,
          payload: {
            resident_id: snap.self?.id || st.id,
            recent_events_summary: snap.recent_events_summary || '',
            events: st.todayLog.slice(-limit)
          }
        };
      }
    }

    // 行动工具：先经白名单与业务规则校验
    const check = validateAndNormalizeAction(name, args, st);
    if (!check.ok) {
      return {
        isError: true,
        payload: { ok: false, tool: name, error: check.error }
      };
    }

    const wsAck = await dispatchToBrowser(st, {
      type: 'execute_action',
      action: check.action
    });

    return {
      isError: Boolean(wsAck.error),
      payload: {
        ok: !wsAck.error,
        tool: name,
        action: check.action,
        downgraded: Boolean(check.downgraded),
        ...(check.note ? { note: check.note } : {}),
        bridge_delivery: wsAck
      }
    };
  }

  async function handleJsonRpc(msg) {
    const id = msg && Object.prototype.hasOwnProperty.call(msg, 'id') ? msg.id : null;
    const method = msg && msg.method;

    if (!method) {
      return { jsonrpc: '2.0', id, error: { code: -32600, message: 'Invalid Request' } };
    }
    if (method === 'notifications/initialized') {
      return null; // notification requires no body
    }
    if (method === 'ping') {
      return { jsonrpc: '2.0', id, result: {} };
    }
    if (method === 'initialize') {
      return {
        jsonrpc: '2.0',
        id,
        result: {
          protocolVersion: MCP_PROTOCOL_VERSION,
          capabilities: { tools: { listChanged: false } },
          serverInfo: { name: 'mai-valley-hermes-mcp-bridge', version: BRIDGE_VERSION }
        }
      };
    }
    if (method === 'tools/list') {
      return {
        jsonrpc: '2.0',
        id,
        result: { tools: MCP_TOOLS }
      };
    }
    if (method === 'tools/call') {
      const params = msg.params || {};
      const toolName = String(params.name || '');
      if (!QUERY_TOOL_NAMES.has(toolName) && !ACTION_TOOL_NAMES.has(toolName)) {
        return {
          jsonrpc: '2.0',
          id,
          error: { code: -32602, message: `Unknown or disallowed tool: ${toolName}` }
        };
      }
      const res = await handleToolCall(toolName, params.arguments || {});
      return {
        jsonrpc: '2.0',
        id,
        result: {
          content: [{ type: 'text', text: JSON.stringify(res.payload, null, 2) }],
          structuredContent: res.payload,
          isError: res.isError
        }
      };
    }

    return { jsonrpc: '2.0', id, error: { code: -32601, message: `Method not found: ${method}` } };
  }

  function handleWsMessage(st, text) {
    let msg;
    try {
      msg = JSON.parse(text);
    } catch {
      return;
    }
    st.lastSeen = Date.now();

    if (msg.type === 'hello' || msg.type === 'world_snapshot') {
      if (msg.snapshot && typeof msg.snapshot === 'object') {
        st.snapshot = msg.snapshot;
        if (Array.isArray(msg.relationships)) st.relationships = msg.relationships;
        else if (Array.isArray(msg.snapshot.nearby_residents)) st.relationships = msg.snapshot.nearby_residents;
        if (Array.isArray(msg.todayLog)) st.todayLog = msg.todayLog.slice(-50);
      }
      if (msg.callId && pendingCalls.has(msg.callId)) {
        const pending = pendingCalls.get(msg.callId);
        clearTimeout(pending.timer);
        pendingCalls.delete(msg.callId);
        pending.resolve({ delivered: true, snapshotUpdated: true });
      }
    } else if (msg.type === 'world_event' && msg.event) {
      st.todayLog.push(msg.event);
      if (st.todayLog.length > 80) st.todayLog.shift();
    } else if (msg.type === 'action_result' && msg.callId && pendingCalls.has(msg.callId)) {
      const pending = pendingCalls.get(msg.callId);
      clearTimeout(pending.timer);
      pendingCalls.delete(msg.callId);
      pending.resolve({
        delivered: true,
        ok: Boolean(msg.ok),
        result: msg.result ?? null,
        ...(msg.error ? { error: msg.error } : {})
      });
    }
  }

  const server = http.createServer((req, res) => {
    const reqUrl = new URL(req.url || '/', `http://${req.headers.host || '127.0.0.1'}`);
    res.setHeader('Access-Control-Allow-Origin', '*');
    res.setHeader('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
    res.setHeader('Access-Control-Allow-Headers', 'Content-Type, Authorization, Mcp-Session-Id');

    if (req.method === 'OPTIONS') {
      res.writeHead(204);
      res.end();
      return;
    }

    if (req.method === 'GET' && reqUrl.pathname === '/health') {
      const list = [];
      for (const [id, st] of residents.entries()) {
        list.push({
          residentId: id,
          connected: Boolean(st.socket && !st.socket.destroyed),
          hasSnapshot: Boolean(st.snapshot),
          todayLogCount: st.todayLog.length
        });
      }
      res.writeHead(200, { 'Content-Type': 'application/json; charset=utf-8' });
      res.end(JSON.stringify({ ok: true, bridge: 'mai-valley-hermes-mcp-bridge', version: BRIDGE_VERSION, tools: MCP_TOOLS.length, residents: list }));
      return;
    }

    if (req.method === 'POST' && reqUrl.pathname === '/mcp') {
      let body = '';
      req.on('data', (chunk) => { body += chunk; });
      req.on('end', async () => {
        try {
          const parsed = JSON.parse(body || '{}');
          const reply = await handleJsonRpc(parsed);
          if (reply === null) {
            res.writeHead(202);
            res.end();
            return;
          }
          res.writeHead(200, { 'Content-Type': 'application/json; charset=utf-8' });
          res.end(JSON.stringify(reply));
        } catch (err) {
          res.writeHead(400, { 'Content-Type': 'application/json; charset=utf-8' });
          res.end(JSON.stringify({ jsonrpc: '2.0', id: null, error: { code: -32700, message: `Parse error: ${err.message}` } }));
        }
      });
      return;
    }

    res.writeHead(404, { 'Content-Type': 'application/json; charset=utf-8' });
    res.end(JSON.stringify({ error: 'Not Found', endpoints: ['/mcp', '/ws', '/health'] }));
  });

  server.on('upgrade', (req, socket) => {
    const reqUrl = new URL(req.url || '/ws', `http://${req.headers.host || '127.0.0.1'}`);
    if (reqUrl.pathname !== '/ws') {
      socket.write('HTTP/1.1 404 Not Found\r\n\r\n');
      socket.destroy();
      return;
    }
    const key = req.headers['sec-websocket-key'];
    if (!key) {
      socket.write('HTTP/1.1 400 Bad Request\r\n\r\n');
      socket.destroy();
      return;
    }
    const accept = crypto.createHash('sha1').update(String(key) + WS_MAGIC_GUID).digest('base64');
    socket.write(
      'HTTP/1.1 101 Switching Protocols\r\n' +
      'Upgrade: websocket\r\n' +
      'Connection: Upgrade\r\n' +
      `Sec-WebSocket-Accept: ${accept}\r\n\r\n`
    );

    const residentId = reqUrl.searchParams.get('residentId') || 'clover';
    const st = ensureResidentState(residentId);
    st.socket = socket;
    defaultResidentId = residentId;

    sendWsJson(socket, {
      type: 'bridge_ready',
      bridgeVersion: BRIDGE_VERSION,
      residentId,
      toolsCount: MCP_TOOLS.length
    });

    attachWsFrameParser(socket, {
      onText: (txt) => handleWsMessage(st, txt),
      onClose: () => {
        if (st.socket === socket) st.socket = null;
      }
    });
  });

  return {
    server,
    handleJsonRpc,
    start() {
      return new Promise((resolve) => {
        server.listen(port, host, () => {
          const addr = server.address();
          resolve({ host: addr.address, port: addr.port });
        });
      });
    },
    stop() {
      for (const st of residents.values()) {
        if (st.socket && !st.socket.destroyed) st.socket.destroy();
      }
      for (const pending of pendingCalls.values()) {
        clearTimeout(pending.timer);
      }
      pendingCalls.clear();
      if (typeof server.closeAllConnections === 'function') {
        server.closeAllConnections();
      }
      return new Promise((resolve) => server.close(() => resolve()));
    }
  };
}

// ============================================================================
// 5. 内置端到端自测 (--self-test)：真实 HTTP MCP + 真实 RFC 6455 WebSocket 往返校验
// ============================================================================

function connectRawWsClient(host, port, pathWithQuery) {
  return new Promise((resolve, reject) => {
    const key = crypto.randomBytes(16).toString('base64');
    const socket = net.createConnection({ host, port }, () => {
      socket.write(
        `GET ${pathWithQuery} HTTP/1.1\r\n` +
        `Host: ${host}:${port}\r\n` +
        'Upgrade: websocket\r\n' +
        'Connection: Upgrade\r\n' +
        `Sec-WebSocket-Key: ${key}\r\n` +
        'Sec-WebSocket-Version: 13\r\n\r\n'
      );
    });

    let handshakeDone = false;
    let headerBuf = Buffer.alloc(0);
    const listeners = [];
    const earlyQueue = [];

    const onInitialData = (chunk) => {
      headerBuf = Buffer.concat([headerBuf, chunk]);
      const idx = headerBuf.indexOf('\r\n\r\n');
      if (idx === -1) return;
      const head = headerBuf.subarray(0, idx).toString('utf8');
      const rest = headerBuf.subarray(idx + 4);
      socket.off('data', onInitialData);
      if (!head.startsWith('HTTP/1.1 101')) {
        reject(new Error('WS upgrade failed: ' + head.split('\r\n')[0]));
        return;
      }
      handshakeDone = true;
      attachWsFrameParser(socket, {
        onText: (txt) => {
          if (listeners.length === 0) {
            earlyQueue.push(txt);
          } else {
            for (const fn of listeners) fn(txt);
          }
        }
      });
      if (rest.length > 0) socket.emit('data', rest);
      resolve({
        socket,
        sendJson(obj) {
          socket.write(encodeWsFrame(JSON.stringify(obj), 0x1, true));
        },
        onMessage(fn) {
          listeners.push(fn);
          while (earlyQueue.length > 0) {
            fn(earlyQueue.shift());
          }
        },
        close() {
          try { socket.write(encodeWsFrame(Buffer.alloc(0), 0x8, true)); } catch {}
          socket.destroy();
        }
      });
    };

    socket.on('data', onInitialData);
    socket.on('error', (err) => { if (!handshakeDone) reject(err); });
  });
}

async function postMcp(port, body) {
  const res = await fetch(`http://127.0.0.1:${port}/mcp`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(body)
  });
  return { status: res.status, json: await res.json() };
}

async function runSelfTest() {
  const assert = (cond, msg) => {
    if (!cond) throw new Error(`SELF-TEST FAILED: ${msg}`);
  };

  const bridge = createHermesMcpBridge({ host: '127.0.0.1', port: 0, actionTimeoutMs: 2500 });
  const { port } = await bridge.start();
  let wsClient = null;
  const receivedActions = [];

  try {
    // 1. Connect mock browser WebSocket client for resident "clover"
    wsClient = await connectRawWsClient('127.0.0.1', port, '/ws?residentId=clover');
    const readyPromise = new Promise((resolve) => {
      wsClient.onMessage((txt) => {
        const msg = JSON.parse(txt);
        if (msg.type === 'bridge_ready') resolve(msg);
        if (msg.type === 'execute_action') {
          receivedActions.push(msg.action);
          wsClient.sendJson({
            type: 'action_result',
            callId: msg.callId,
            ok: true,
            result: { executed: msg.action.type }
          });
        }
      });
    });
    const readyMsg = await readyPromise;
    assert(readyMsg.toolsCount === 16, 'bridge_ready toolsCount === 16');

    // Push realistic Mai Valley snapshot & events
    wsClient.sendJson({
      type: 'world_snapshot',
      snapshot: {
        time: { clock: '08:15', day: 5, season: 'spring', weather: 'light_rain', daylight: 'morning' },
        self: {
          id: 'clover', name: '四叶草伙伴', traits: ['爱读书', '怕冷'],
          mood: 0.82, energy: 0.74, stars: 5,
          location: { scene: 'indoor', house: 'wood_cottage#1', near: 'fireplace' },
          pose: 'sit', holding: null, inventory: ['apple', 'teacup_blue']
        },
        nearby_furniture: [
          { id: 'f_kettle_1', kind: 'kettle_copper', affords: ['brew_tea'], state: 'cold' },
          { id: 'f_armchair_1', kind: 'armchair_plush', affords: ['sit', 'nap'], state: 'free' }
        ],
        nearby_residents: [
          { id: 'whale', name: '小蓝鲸', relation: '好朋友', doing: 'watering_flowers', distance: 'near' },
          { id: 'marina', name: 'Marina', relation: '认识', doing: 'reading', distance: 'outside' }
        ],
        player: { focus_session: { active: true, elapsed_min: 12, planned_min: 25 }, last_interaction_min_ago: 15 },
        shop_today: [
          { id: 'lantern_paper', name: '纸灯笼', price: 3 },
          { id: 'rug_woven', name: '编织地毯', price: 4 }
        ],
        recent_events_summary: '早上下起小雨；包里装着看护者送的蓝色茶杯。'
      }
    });
    wsClient.sendJson({
      type: 'world_event',
      event: { t: 'day5 08:00', type: 'weather_changed', level: 'P1', text: '清晨下起细雨' }
    });
    await new Promise((r) => setTimeout(r, 60));

    // 2. Check /health
    const health = await (await fetch(`http://127.0.0.1:${port}/health`)).json();
    assert(health.ok && health.tools === 16 && health.residents[0].connected, '/health check');

    // 3. MCP initialize & tools/list
    const initRes = await postMcp(port, { jsonrpc: '2.0', id: 1, method: 'initialize', params: {} });
    assert(initRes.json.result.protocolVersion === MCP_PROTOCOL_VERSION, 'MCP initialize');
    const listRes = await postMcp(port, { jsonrpc: '2.0', id: 2, method: 'tools/list' });
    assert(listRes.json.result.tools.length === 16, 'tools/list count === 16');

    // 4. Verify all 5 query tools
    const look = (await postMcp(port, { jsonrpc: '2.0', id: 3, method: 'tools/call', params: { name: 'look_around', arguments: {} } })).json.result.structuredContent;
    assert(look.self.id === 'clover' && look.player.focus_session.active === true, 'look_around');

    const inv = (await postMcp(port, { jsonrpc: '2.0', id: 4, method: 'tools/call', params: { name: 'get_inventory', arguments: {} } })).json.result.structuredContent;
    assert(inv.stars === 5 && inv.inventory.includes('teacup_blue'), 'get_inventory');

    const shop = (await postMcp(port, { jsonrpc: '2.0', id: 5, method: 'tools/call', params: { name: 'get_shop', arguments: {} } })).json.result.structuredContent;
    assert(shop.shop_today.length === 2 && shop.shop_today[0].id === 'lantern_paper', 'get_shop');

    const rels = (await postMcp(port, { jsonrpc: '2.0', id: 6, method: 'tools/call', params: { name: 'get_relationships', arguments: {} } })).json.result.structuredContent;
    assert(rels.relationships.length === 2, 'get_relationships');

    const log = (await postMcp(port, { jsonrpc: '2.0', id: 7, method: 'tools/call', params: { name: 'get_today_log', arguments: {} } })).json.result.structuredContent;
    assert(log.events.length === 1 && log.events[0].type === 'weather_changed', 'get_today_log');

    // 5. Verify focus-mode say auto-downgrade to quiet emote
    const focusSay = (await postMcp(port, {
      jsonrpc: '2.0', id: 8, method: 'tools/call',
      params: { name: 'say', arguments: { text: '陪你一起安静学习呀～', emote: '爱心' } }
    })).json.result;
    assert(!focusSay.isError && focusSay.structuredContent.downgraded === true && focusSay.structuredContent.action.type === 'emote', 'focus say auto-downgraded');

    // 6. Verify valid & invalid `use`
    const useOk = (await postMcp(port, {
      jsonrpc: '2.0', id: 9, method: 'tools/call',
      params: { name: 'use', arguments: { furniture_id: 'f_kettle_1', action: 'brew_tea' } }
    })).json.result;
    assert(!useOk.isError && useOk.structuredContent.bridge_delivery.ok === true, 'use valid affordance');

    const useBad = (await postMcp(port, {
      jsonrpc: '2.0', id: 10, method: 'tools/call',
      params: { name: 'use', arguments: { furniture_id: 'f_kettle_1', action: 'fly_to_moon' } }
    })).json.result;
    assert(useBad.isError === true, 'use rejects non-affordance');

    // 7. Verify `buy` valid & not-in-shop rejection
    const buyOk = (await postMcp(port, {
      jsonrpc: '2.0', id: 11, method: 'tools/call',
      params: { name: 'buy', arguments: { item_id: 'lantern_paper' } }
    })).json.result;
    assert(!buyOk.isError && buyOk.structuredContent.action.price === 3, 'buy valid shop item');

    const buyBad = (await postMcp(port, {
      jsonrpc: '2.0', id: 12, method: 'tools/call',
      params: { name: 'buy', arguments: { item_id: 'diamond_castle' } }
    })).json.result;
    assert(buyBad.isError === true, 'buy rejects unlisted item');

    // 8. Verify `visit` relationship gate (whale=好朋友 OK, marina=认识 REJECT)
    const visitOk = (await postMcp(port, {
      jsonrpc: '2.0', id: 13, method: 'tools/call',
      params: { name: 'visit', arguments: { resident_id: 'whale' } }
    })).json.result;
    assert(!visitOk.isError, 'visit 好朋友 passes');

    const visitBad = (await postMcp(port, {
      jsonrpc: '2.0', id: 14, method: 'tools/call',
      params: { name: 'visit', arguments: { resident_id: 'marina' } }
    })).json.result;
    assert(visitBad.isError === true, 'visit 认识 rejected');

    // 9. Verify remaining actions: emote, go_to, gift, set_plan, write_diary, remember_line, ignore
    const extraCalls = [
      { name: 'emote', arguments: { type: '音符' } },
      { name: 'go_to', arguments: { target: 'observatory' } },
      { name: 'gift', arguments: { item_id: 'apple', to: 'whale' } },
      { name: 'set_plan', arguments: { blocks: [{ from: '09:00', to: '11:00', activity: '看书', target: 'f_armchair_1' }] } },
      { name: 'write_diary', arguments: { text: '今天下了温柔的小雨，泡了一壶热茶陪你看书。', mood: '温暖' } },
      { name: 'remember_line', arguments: { key: 'weather:light_rain', text: '雨声配茶香最治愈啦～' } },
      { name: 'ignore', arguments: { reason: '正在专心看绘本' } }
    ];
    for (let i = 0; i < extraCalls.length; i++) {
      const r = (await postMcp(port, { jsonrpc: '2.0', id: 20 + i, method: 'tools/call', params: extraCalls[i] })).json.result;
      assert(!r.isError && r.structuredContent.bridge_delivery.ok === true, `action ${extraCalls[i].name}`);
    }

    // 10. Reject forbidden desktop-pet host tool (`capture_screen`)
    const forbidden = await postMcp(port, {
      jsonrpc: '2.0', id: 99, method: 'tools/call',
      params: { name: 'capture_screen', arguments: {} }
    });
    assert(Boolean(forbidden.json.error), 'capture_screen rejected');

    assert(receivedActions.length === 11, `expected 11 delivered WS actions, got ${receivedActions.length}`);
    console.log(JSON.stringify({
      ok: true,
      bridgeVersion: BRIDGE_VERSION,
      toolsCount: MCP_TOOLS.length,
      deliveredWsActions: receivedActions.length,
      checksPassed: 10
    }));
  } finally {
    if (wsClient) wsClient.close();
    await bridge.stop();
  }
}

// ============================================================================
// 6. CLI 入口 (--port / --host / --stdio / --self-test)
// ============================================================================

async function main() {
  const argv = process.argv.slice(2);
  if (argv.includes('--self-test')) {
    await runSelfTest();
    return;
  }

  let host = '127.0.0.1';
  let port = 8765;
  const useStdio = argv.includes('--stdio');

  for (let i = 0; i < argv.length; i++) {
    if (argv[i] === '--host' && argv[i + 1]) host = argv[++i];
    if (argv[i] === '--port' && argv[i + 1]) port = Number(argv[++i]) || 8765;
  }

  const bridge = createHermesMcpBridge({ host, port });
  const bound = await bridge.start();

  if (useStdio) {
    // Stdio JSON-RPC 2.0 通道（同时保留 WebSocket 供网页连接）
    const rl = readline.createInterface({ input: process.stdin, crlfDelay: Infinity });
    rl.on('line', async (line) => {
      const trimmed = line.trim();
      if (!trimmed) return;
      try {
        const msg = JSON.parse(trimmed);
        const reply = await bridge.handleJsonRpc(msg);
        if (reply !== null) process.stdout.write(JSON.stringify(reply) + '\n');
      } catch (err) {
        process.stdout.write(JSON.stringify({ jsonrpc: '2.0', id: null, error: { code: -32700, message: err.message } }) + '\n');
      }
    });
    process.stderr.write(`[MaiValley MCP Bridge] stdio MCP active | Browser WS: ws://${bound.host}:${bound.port}/ws\n`);
  } else {
    console.log(`[MaiValley MCP Bridge v${BRIDGE_VERSION}] Ready!`);
    console.log(`  - HTTP MCP endpoint : http://${bound.host}:${bound.port}/mcp`);
    console.log(`  - Browser WebSocket : ws://${bound.host}:${bound.port}/ws?residentId=clover`);
    console.log(`  - Health check      : http://${bound.host}:${bound.port}/health`);
    console.log('  - Hermes config.yaml snippet:');
    console.log(`      mcp_servers:\n        mai_valley:\n          url: "http://${bound.host}:${bound.port}/mcp"`);
  }
}

const isDirectRun = process.argv[1] && import.meta.url.endsWith(process.argv[1].replace(/\\/g, '/'));
if (isDirectRun) {
  main().catch((err) => {
    console.error(err);
    process.exit(1);
  });
}
