// Mai Valley · 世界接口、Brain 调度器、灵魂 RuleBrain、MaiBot & Hermes 适配器
// 设计原则：游戏是身体，Agent 是灵魂。走路、碰撞、动画永远由本地负责；Agent 只表达意图，经校验后执行。
// 注意：为兼容 valley/tools/bundle_single_html.py 的单文件打包正则，所有导出统一使用 `export const` / `export function`，
// 模块内部辅助符号统一以 `ab` 为前缀避免 IIFE 命名冲突。

// ============================================================================
// 1. 常量与领域元数据（性格 / 关系 / 表情 / 28 类事件 / 11 类白名单动作 / 5 连接态）
// ============================================================================

export const PERSONALITY_TRAITS = [
  '爱读书',
  '贪吃',
  '好动',
  '怕冷',
  '浪漫',
  '整洁',
  '迷糊',
  '热心'
];

export const RELATION_LEVELS = [
  { name: '认识', tier: 0, minScore: 0, activities: ['打招呼', '擦肩轻跳', '气泡表情闲聊'] },
  { name: '熟悉', tier: 1, minScore: 25, activities: ['并排坐', '一起喝茶', '结伴散步', '分享零食'] },
  { name: '好朋友', tier: 2, minScore: 55, activities: ['串门', '互送礼物', '一起浇花'] },
  { name: '挚友', tier: 3, minScore: 85, activities: ['一起看星星或彩虹', '小拌嘴后和好', '睡前道晚安'] }
];

export const EMOTE_TYPES = ['开心', '害羞', '困', '生气', '爱心', '问号', '音符'];

const abEmoteAliasMap = {
  happy: '开心', joy: '开心', smile: '开心', delight: '开心', 开心: '开心', 高兴: '开心',
  shy: '害羞', blush: '害羞', embarrassed: '害羞', 害羞: '害羞', 脸红: '害羞',
  sleepy: '困', tired: '困', drowsy: '困', yawn: '困', 困: '困', 犯困: '困',
  angry: '生气', pout: '生气', annoyed: '生气', 生气: '生气', 鼓腮: '生气',
  heart: '爱心', love: '爱心', warm: '爱心', adore: '爱心', 爱心: '爱心', 喜欢: '爱心',
  question: '问号', confused: '问号', curious: '问号', wonder: '问号', 问号: '问号', 疑惑: '问号',
  music: '音符', note: '音符', hum: '音符', sing: '音符', 音符: '音符', 哼歌: '音符'
};

export const WHITELISTED_ACTIONS = [
  'say',
  'emote',
  'go_to',
  'use',
  'buy',
  'gift',
  'visit',
  'set_plan',
  'write_diary',
  'remember_line',
  'ignore'
];

export const CONNECTION_STATES = {
  CONNECTING: 'connecting',
  READY: 'ready',
  RECONNECTING: 'reconnecting',
  LOGIN_REQUIRED: 'login_required',
  REJECTED: 'rejected'
};

export const CONNECTION_STATE_LABELS = {
  connecting: '连接中',
  ready: '已连接',
  reconnecting: '重连中',
  login_required: '需要登录',
  rejected: '被拒绝',
  rule: '本地规则'
};

// 覆盖 05-Agent接入.md 第 3 节全部 28 种标准事件类型
export const EVENT_DEFINITIONS = {
  // 用户互动 (8) -> P0 立即触发
  poked:           { category: 'interaction', defaultLevel: 'P0', important: false },
  chat:            { category: 'interaction', defaultLevel: 'P0', important: false },
  gift_received:   { category: 'interaction', defaultLevel: 'P0', important: false },
  fed:             { category: 'interaction', defaultLevel: 'P0', important: false },
  outfit_changed:  { category: 'interaction', defaultLevel: 'P0', important: false },
  suggestion:      { category: 'interaction', defaultLevel: 'P0', important: false },
  bag_packed:      { category: 'interaction', defaultLevel: 'P0', important: false },
  photo_taken:     { category: 'interaction', defaultLevel: 'P0', important: false },

  // 社交 (5) -> P1 汇总
  met:             { category: 'social', defaultLevel: 'P1', important: false },
  sat_together:    { category: 'social', defaultLevel: 'P1', important: false },
  gift_exchanged:  { category: 'social', defaultLevel: 'P1', important: false },
  visited:         { category: 'social', defaultLevel: 'P1', important: false },
  relation_up:     { category: 'social', defaultLevel: 'P1', important: false },

  // 环境 (5) -> P1 汇总（rainbow / meteor_shower 为重要事件）
  weather_changed: { category: 'environment', defaultLevel: 'P1', important: false },
  rainbow:         { category: 'environment', defaultLevel: 'P1', important: true },
  meteor_shower:   { category: 'environment', defaultLevel: 'P1', important: true },
  sunrise:         { category: 'environment', defaultLevel: 'P1', important: false },
  sunset:          { category: 'environment', defaultLevel: 'P1', important: false },

  // 经济 (3) -> P1 汇总
  stars_earned:    { category: 'economy', defaultLevel: 'P1', important: false },
  shop_restocked:  { category: 'economy', defaultLevel: 'P1', important: false },
  purchased:       { category: 'economy', defaultLevel: 'P1', important: false },

  // 生活 (4) -> P1 / P2
  woke_up:         { category: 'life', defaultLevel: 'P1', important: false },
  went_to_bed:     { category: 'life', defaultLevel: 'P1', important: false },
  used_furniture:  { category: 'life', defaultLevel: 'P2', important: false }, // 特殊使用可显式标记 P1
  moved_in:        { category: 'life', defaultLevel: 'P1', important: true },

  // 专注 (3) -> P1 汇总
  focus_started:   { category: 'focus', defaultLevel: 'P1', important: false },
  focus_break:     { category: 'focus', defaultLevel: 'P1', important: false },
  focus_ended:     { category: 'focus', defaultLevel: 'P1', important: false }
};

export const STANDARD_EVENT_TYPES = Object.keys(EVENT_DEFINITIONS);

// 常见物品/家具中文名映射（用于生成自然中文事件摘要与回忆台词；世界数据传入时可自动扩展）
const abDefaultNameMap = {
  // 家具
  chair_wood: '木椅', armchair: '绒扶手椅', cushion: '软坐垫', bench: '长椅', swing: '秋千', hammock: '吊床',
  bed: '小床', tent: '小帐篷', beanbag: '懒人沙发',
  round_table: '圆桌', coffee_table: '茶几', desk: '小书桌', picnic_mat: '野餐垫',
  bookshelf: '书架', wardrobe: '衣柜', treasure_chest: '小宝箱',
  lamp_banker: '台灯', lantern_paper: '纸灯笼', candlestick_brass: '蜡烛台', fireplace: '壁炉', fireplace_brick: '砖壁炉',
  hourglass_wood: '沙漏', clock_tomato: '番茄闹钟', candle_timer: '蜡烛钟', star_jar: '星星罐',
  radio_retro: '复古收音机', music_box: '八音盒', wind_chime: '风铃',
  kettle: '铜水壶', kettle_copper: '铜水壶', snack_stand: '点心架', fruit_basket: '果篮',
  plant_potted: '小盆栽', vase_flowers: '花瓶', rug_round: '圆地毯', rug_woven: '编织地毯',
  painting_valley: '风景挂画', mirror_standing: '立镜', fishbowl_glass: '小鱼缸', cat_bed: '小窝垫', globe_vintage: '复古地球仪',
  photo_wall: '照片墙', gift_shelf: '礼物架', trophy_little: '小奖杯',
  campfire: '篝火', campfire_stone: '石头篝火', mailbox_home: '小邮筒', flower_stand: '花架', book: '摊开的书',
  // 物品与礼物
  apple: '红苹果', pinecone: '松果', strawberry: '草莓', chamomile: '洋甘菊', mint: '薄荷', berry_tart: '莓果挞',
  honey_tea: '蜂蜜红茶', chamomile_tea: '洋甘菊茶', biscuit: '黄油小饼干',
  teacup_blue: '蓝色茶杯', shell_chime: '贝壳风铃', feather_bookmark: '羽毛书签',
  hand_warmer: '羊毛暖手宝', star_brooch: '星星胸针', glass_marbles: '彩色玻璃珠',
  scarf_knit: '手织围巾', whale_carving: '木雕小鲸', clover_press: '四叶草标本',
  pocket_watch: '怀表挂坠', kaleidoscope: '迷你万花筒', painted_ocarina: '彩绘陶笛'
};

const abWeatherCnMap = {
  sunny: '晴朗', clear: '晴天', cloudy: '多云', overcast: '阴天',
  light_rain: '小雨', rain: '下雨', drizzle: '毛毛雨', breezy: '微风',
  windy: '大风', snow: '飘雪', rainbow: '彩虹天', meteor_shower: '流星夜'
};

const abDaylightCnMap = {
  dawn: '清晨', morning: '上午', noon: '中午', afternoon: '午后', dusk: '黄昏', evening: '傍晚', night: '夜晚'
};

const abKnownLocations = new Set([
  'home', 'main_house', 'shop', 'shop_stall', 'dock', 'harbor',
  'observatory', 'campfire', 'mailbox', 'garden', 'courtyard', 'meadow', 'outdoor', 'indoor'
]);

const abTiredBudgetLine = '今天有点累啦，想早点歇会儿～';

// ============================================================================
// 2. 内部轻量工具函数（全量 `ab` 前缀，零外部依赖）
// ============================================================================

function abClamp(v, min, max) {
  const n = Number(v);
  if (!Number.isFinite(n)) return min;
  return n < min ? min : (n > max ? max : n);
}

function abRound2(v) {
  return Math.round(abClamp(v, 0, 1) * 100) / 100;
}

function abTrimText(text, maxLen) {
  const s = String(text ?? '').replace(/\s+/g, ' ').trim();
  if (s.length <= maxLen) return { text: s, truncated: false };
  return { text: s.slice(0, Math.max(1, maxLen - 1)) + '…', truncated: true };
}

function abHash(str) {
  let h = 2166136261 >>> 0;
  const s = String(str ?? '');
  for (let i = 0; i < s.length; i++) {
    h ^= s.charCodeAt(i);
    h = Math.imul(h, 16777619) >>> 0;
  }
  return h >>> 0;
}

function abPick(arr, seed) {
  if (!Array.isArray(arr) || arr.length === 0) return null;
  const idx = (typeof seed === 'number' ? Math.abs(Math.floor(seed)) : abHash(String(seed ?? ''))) % arr.length;
  return arr[idx];
}

function abUuid32() {
  if (typeof globalThis.crypto !== 'undefined' && typeof globalThis.crypto.getRandomValues === 'function') {
    const buf = new Uint8Array(16);
    globalThis.crypto.getRandomValues(buf);
    buf[6] = (buf[6] & 0x0f) | 0x40;
    buf[8] = (buf[8] & 0x3f) | 0x80;
    let out = '';
    for (let i = 0; i < 16; i++) out += buf[i].toString(16).padStart(2, '0');
    return out;
  }
  let out = '';
  for (let i = 0; i < 32; i++) out += Math.floor(Math.random() * 16).toString(16);
  return out;
}

function abIsUuid32(str) {
  return typeof str === 'string' && /^[0-9a-fA-F]{32}$/.test(str);
}

function abNormalizeEmote(raw) {
  if (typeof raw !== 'string') return null;
  const trimmed = raw.trim();
  if (!trimmed) return null;
  if (EMOTE_TYPES.includes(trimmed)) return trimmed;
  const lower = trimmed.toLowerCase();
  return abEmoteAliasMap[lower] || abEmoteAliasMap[trimmed] || null;
}

function abLabelFor(id, nameLookup) {
  if (!id) return '';
  if (typeof id === 'object') return id.name || id.label || abLabelFor(id.id || id.kind, nameLookup);
  if (nameLookup && typeof nameLookup[id] === 'string') return nameLookup[id];
  if (abDefaultNameMap[id]) return abDefaultNameMap[id];
  const stripped = String(id).replace(/^f_/, '').replace(/_\d+$/, '');
  return abDefaultNameMap[stripped] || String(id);
}

export function getRelationTierIndex(levelOrScore) {
  if (typeof levelOrScore === 'number') {
    for (let i = RELATION_LEVELS.length - 1; i >= 0; i--) {
      if (levelOrScore >= RELATION_LEVELS[i].minScore) return i;
    }
    return 0;
  }
  const s = String(levelOrScore || '').trim();
  const idx = RELATION_LEVELS.findIndex((r) => r.name === s);
  return idx >= 0 ? idx : 0;
}

export function relationLevelFromScore(score) {
  return RELATION_LEVELS[getRelationTierIndex(Number(score) || 0)].name;
}

export function estimateSnapshotTokens(snapshot) {
  const json = typeof snapshot === 'string' ? snapshot : JSON.stringify(snapshot || {});
  let cjk = 0;
  let other = 0;
  for (let i = 0; i < json.length; i++) {
    const code = json.charCodeAt(i);
    if (code >= 0x4e00 && code <= 0x9fff) cjk++;
    else other++;
  }
  // 粗略估算：中文约 1.15 token/字，英文与 JSON 符号约 0.27 token/字符
  return Math.ceil(cjk * 1.15 + other * 0.27);
}

export function formatEventText(event, nameLookup) {
  if (event && typeof event.text === 'string' && event.text.trim().length > 0) {
    return event.text.trim();
  }
  const type = event?.type || 'unknown';
  const d = event?.data || {};
  const item = abLabelFor(d.item || d.item_id || d.itemId || d.gift, nameLookup);
  const furn = abLabelFor(d.furniture || d.furniture_id || d.kind, nameLookup);
  const peer = d.peerName || d.partnerName || d.withName || d.residentName || abLabelFor(d.with || d.peer || d.to || d.from, nameLookup) || '朋友';
  const weatherCn = abWeatherCnMap[d.weather] || d.weather || '变化';

  switch (type) {
    case 'poked':           return d.kind === 'pat' ? '你轻轻摸了摸她的头' : '你轻轻戳了戳她';
    case 'chat':            return d.text ? `你对她说：「${abTrimText(d.text, 48).text}」` : '你主动找她聊天';
    case 'gift_received':   return `你送了她${item ? '一份' + item : '一件小礼物'}`;
    case 'fed':             return `你投喂了她${item || '一份小点心'}`;
    case 'outfit_changed':  return `你帮她换上了${d.outfitName || '一身新装扮'}`;
    case 'suggestion':      return d.text ? `你建议她今天${abTrimText(d.text, 36).text}` : `你建议她去看看${item || d.activity || '小摊'}`;
    case 'bag_packed':      return `你帮她收拾好了小包${item ? '，放进了' + item : ''}`;
    case 'photo_taken':     return `你给她拍了一张纪念照${d.location ? '（在' + d.location + '）' : ''}`;

    case 'met':             return `她在岛上遇见了${peer}`;
    case 'sat_together':    return `她和${peer}并排坐了一会儿`;
    case 'gift_exchanged':  return `她和${peer}互送了礼物${item ? '（' + item + '）' : ''}`;
    case 'visited':         return `她去${peer}的小屋串了门`;
    case 'relation_up':     return `她和${peer}的关系升级成了「${d.level || '更亲近'}」`;

    case 'weather_changed': return `岛上的天气变成了${weatherCn}`;
    case 'rainbow':         return '雨后天空挂起了一道彩虹';
    case 'meteor_shower':   return '今晚观星台方向划过了流星雨';
    case 'sunrise':         return '清晨的第一缕阳光照进了小岛';
    case 'sunset':          return '海平面的天空染上了橘子色的晚霞';

    case 'stars_earned':    return `星星罐里新落进了 ${d.amount || 1} 颗星星`;
    case 'shop_restocked':  return `岛上小摊今天上新了 ${Array.isArray(d.items) ? d.items.length : 6} 件货`;
    case 'purchased':       return `她用星星在小摊买下了${item || '一件心仪小物'}`;

    case 'woke_up':         return '她睡醒伸了个懒腰，开启了新的一天';
    case 'went_to_bed':     return '她钻进被窝准备睡觉了';
    case 'used_furniture':  return `她使用了${furn || '家具'}${d.action ? '（' + d.action + '）' : ''}`;
    case 'moved_in':        return `${d.residentName || peer}提着行李箱搬进了小岛`;

    case 'focus_started':   return `你开始了 ${d.planned_min || 25} 分钟专注，她安静地坐到小书桌陪你`;
    case 'focus_break':     return '水壶冒出热气，到了中场休息伸懒腰的时间';
    case 'focus_ended':     return `专注陪伴结束（共 ${d.elapsed_min || d.planned_min || 25} 分钟），罐子攒到了星星`;
    default:                return `发生了小插曲（${type}）`;
  }
}

// ============================================================================
// 3. LineCache：台词与评价缓存（支持存档序列化，供 RuleBrain 优先复用）
// ============================================================================

export const LineCache = class LineCache {
  constructor(options = {}) {
    this.maxVariantsPerKey = options.maxVariantsPerKey || 5;
    this.maxKeysPerResident = options.maxKeysPerResident || 80;
    this.now = options.now || (() => Date.now());
    this._store = new Map(); // residentId -> Map<key, Array<entry>>
  }

  _ensureResident(residentId) {
    const id = String(residentId || 'default');
    if (!this._store.has(id)) this._store.set(id, new Map());
    return this._store.get(id);
  }

  remember(residentId, key, text, meta = {}) {
    const k = String(key || '').trim();
    const trimmed = abTrimText(text, 80).text;
    if (!k || !trimmed) return null;

    const rMap = this._ensureResident(residentId);
    if (!rMap.has(k)) {
      if (rMap.size >= this.maxKeysPerResident) {
        const oldestKey = rMap.keys().next().value;
        if (oldestKey !== undefined) rMap.delete(oldestKey);
      }
      rMap.set(k, []);
    }

    const list = rMap.get(k);
    const ts = this.now();
    const existing = list.find((e) => e.text === trimmed);
    if (existing) {
      existing.updatedAt = ts;
      if (meta.source) existing.source = meta.source;
      return existing;
    }

    const entry = {
      key: k,
      text: trimmed,
      source: meta.source || 'agent',
      createdAt: ts,
      updatedAt: ts,
      lastUsedAt: 0,
      useCount: 0
    };
    list.push(entry);
    while (list.length > this.maxVariantsPerKey) list.shift();
    return entry;
  }

  recall(residentId, key, opts = {}) {
    const rMap = this._store.get(String(residentId || 'default'));
    if (!rMap) return null;
    const list = rMap.get(String(key || '').trim());
    if (!list || list.length === 0) return null;

    // 优先挑选最少使用、最久未用的那一句，避免复读机感
    const sorted = list.slice().sort((a, b) => {
      if (a.lastUsedAt !== b.lastUsedAt) return a.lastUsedAt - b.lastUsedAt;
      return a.useCount - b.useCount;
    });
    const chosen = sorted[0];
    if (opts.markUsed !== false) {
      chosen.useCount += 1;
      chosen.lastUsedAt = this.now();
    }
    return chosen.text;
  }

  recallMatching(residentId, candidateKeys, opts = {}) {
    if (!Array.isArray(candidateKeys)) return null;
    for (const key of candidateKeys) {
      const hit = this.recall(residentId, key, opts);
      if (hit) return { key, text: hit };
    }
    return null;
  }

  list(residentId) {
    const rMap = this._store.get(String(residentId || 'default'));
    if (!rMap) return [];
    const out = [];
    for (const [key, list] of rMap.entries()) {
      for (const item of list) out.push({ ...item, key });
    }
    return out;
  }

  stats() {
    const out = {};
    for (const [rid, rMap] of this._store.entries()) {
      let entries = 0;
      for (const list of rMap.values()) entries += list.length;
      out[rid] = { keys: rMap.size, entries };
    }
    return out;
  }

  clear(residentId) {
    if (residentId) this._store.delete(String(residentId));
    else this._store.clear();
  }

  toJSON() {
    const data = {};
    for (const [rid, rMap] of this._store.entries()) {
      data[rid] = {};
      for (const [key, list] of rMap.entries()) {
        data[rid][key] = list.map((e) => ({
          text: e.text,
          source: e.source,
          createdAt: e.createdAt,
          updatedAt: e.updatedAt,
          lastUsedAt: e.lastUsedAt,
          useCount: e.useCount
        }));
      }
    }
    return { version: 1, residents: data };
  }

  fromJSON(payload) {
    this._store.clear();
    if (!payload || typeof payload !== 'object') return this;
    const residents = payload.residents || payload;
    if (typeof residents !== 'object') return this;
    for (const [rid, keyObj] of Object.entries(residents)) {
      if (!keyObj || typeof keyObj !== 'object') continue;
      const rMap = this._ensureResident(rid);
      for (const [key, list] of Object.entries(keyObj)) {
        if (!Array.isArray(list)) continue;
        rMap.set(key, list.filter((e) => e && typeof e.text === 'string').slice(-this.maxVariantsPerKey).map((e) => ({
          key,
          text: abTrimText(e.text, 80).text,
          source: e.source || 'agent',
          createdAt: Number(e.createdAt) || 0,
          updatedAt: Number(e.updatedAt) || 0,
          lastUsedAt: Number(e.lastUsedAt) || 0,
          useCount: Number(e.useCount) || 0
        })));
      }
    }
    return this;
  }
};

// ============================================================================
// 4. ActionValidator：11 类白名单动作校验、专注静默降级、每分钟说话限流
// ============================================================================

function abNormalizeRawAction(raw) {
  if (!raw || typeof raw !== 'object') return null;
  // 兼容 { type: 'say', text: '...' } 与 { action: 'emote', type: '开心' } 两种常见 LLM 输出形态
  let kind = null;
  let emoteParam = raw.emote ?? raw.emoteType ?? raw.value;
  if (typeof raw.action === 'string' && WHITELISTED_ACTIONS.includes(raw.action)) {
    kind = raw.action;
    if (kind === 'emote' && typeof raw.type === 'string' && !emoteParam) {
      emoteParam = raw.type;
    }
  } else if (typeof raw.type === 'string') {
    kind = raw.type;
    if (kind === 'emote' && !emoteParam) {
      emoteParam = raw.emote ?? raw.kind ?? raw.mood ?? raw.name;
    }
  }
  return {
    ...raw,
    _kind: kind ? String(kind).trim() : '',
    _emoteParam: emoteParam
  };
}

export const ActionValidator = class ActionValidator {
  constructor(options = {}) {
    this.maxActionsPerCall = options.maxActionsPerCall || 3;
    this.sayMaxChars = options.sayMaxChars || 60;
    this.diaryMaxChars = options.diaryMaxChars || 300;
    this.sayMaxPerMinute = options.sayMaxPerMinute || 2;
    this.sayWindowMs = options.sayWindowMs || 60000;
    this.now = options.now || (() => Date.now());
    this.strictLength = Boolean(options.strictLength);
    this._sayTimestamps = new Map(); // residentId -> number[]
  }

  _getRecentSayCount(residentId, nowMs) {
    const id = String(residentId || 'default');
    const list = (this._sayTimestamps.get(id) || []).filter((ts) => nowMs - ts < this.sayWindowMs);
    this._sayTimestamps.set(id, list);
    return list.length;
  }

  _recordSay(residentId, nowMs) {
    const id = String(residentId || 'default');
    const list = (this._sayTimestamps.get(id) || []).filter((ts) => nowMs - ts < this.sayWindowMs);
    list.push(nowMs);
    this._sayTimestamps.set(id, list);
  }

  resetRateLimit(residentId) {
    if (residentId) this._sayTimestamps.delete(String(residentId));
    else this._sayTimestamps.clear();
  }

  validateBatch(residentId, rawActions, snapshot, ctx = {}) {
    const actions = Array.isArray(rawActions) ? rawActions : [];
    const results = [];
    const accepted = [];
    let processedValidSlots = 0;

    for (let i = 0; i < actions.length; i++) {
      const raw = actions[i];
      if (processedValidSlots >= this.maxActionsPerCall) {
        results.push({
          index: i,
          raw,
          ok: false,
          code: 'MAX_ACTIONS_EXCEEDED',
          error: `单次调用最多执行 ${this.maxActionsPerCall} 个动作，已忽略多余动作`
        });
        continue;
      }

      const single = this.validateOne(residentId, raw, snapshot, ctx);
      results.push({ index: i, raw, ...single });
      if (single.ok) {
        processedValidSlots += 1;
        accepted.push(single.action);
      }
    }

    return {
      ok: accepted.length > 0 || actions.length === 0,
      accepted,
      results,
      acceptedCount: accepted.length,
      rejectedCount: results.length - accepted.length
    };
  }

  validateOne(residentId, raw, snapshot, ctx = {}) {
    const norm = abNormalizeRawAction(raw);
    if (!norm || !norm._kind) {
      return { ok: false, code: 'INVALID_ACTION_OBJECT', error: '动作格式无效，缺少 type' };
    }

    const kind = norm._kind;
    if (!WHITELISTED_ACTIONS.includes(kind)) {
      return { ok: false, code: 'ACTION_NOT_ALLOWED', error: `不允许的动作类型: ${kind}` };
    }

    const snap = snapshot || {};
    const self = snap.self || {};
    const focusActive = Boolean(snap.player?.focus_session?.active);
    const isDirectUserChat = Boolean(
      ctx.isDirectUserChat ||
      ctx.triggerEvent?.type === 'chat' ||
      ctx.trigger === 'chat'
    );
    const nowMs = this.now();

    switch (kind) {
      case 'say': {
        const rawText = typeof norm.text === 'string' ? norm.text.trim() : '';
        if (!rawText) {
          return { ok: false, code: 'INVALID_PARAMS', error: 'say 动作缺少有效 text' };
        }
        const emote = abNormalizeEmote(norm.emote) || undefined;

        // 专注静默规则：专注期间非用户主动聊天时，say 自动降级为安静表情 emote！
        if (focusActive && !isDirectUserChat) {
          return {
            ok: true,
            downgraded: true,
            originalType: 'say',
            warning: '专注陪伴期间已将对话自动降级为安静表情',
            action: {
              type: 'emote',
              emote: emote || '开心',
              quiet: true,
              downgradedFrom: 'say'
            }
          };
        }

        if (this.strictLength && rawText.length > this.sayMaxChars) {
          return { ok: false, code: 'TEXT_TOO_LONG', error: `say 文本超过 ${this.sayMaxChars} 字上限` };
        }

        if (this._getRecentSayCount(residentId, nowMs) >= this.sayMaxPerMinute) {
          return {
            ok: false,
            code: 'RATE_LIMITED',
            error: `say 触发频率受限（每分钟最多 ${this.sayMaxPerMinute} 次）`
          };
        }

        const { text, truncated } = abTrimText(rawText, this.sayMaxChars);
        this._recordSay(residentId, nowMs);
        return {
          ok: true,
          warning: truncated ? `say 已截断至 ${this.sayMaxChars} 字以内` : undefined,
          action: emote ? { type: 'say', text, emote } : { type: 'say', text }
        };
      }

      case 'emote': {
        const emote = abNormalizeEmote(norm._emoteParam ?? norm.emote);
        if (!emote) {
          return {
            ok: false,
            code: 'INVALID_EMOTE',
            error: `无效表情，允许列表：${EMOTE_TYPES.join('/')}`
          };
        }
        return { ok: true, action: { type: 'emote', emote } };
      }

      case 'go_to': {
        const target = typeof norm.target === 'string' ? norm.target.trim() : '';
        if (!target) {
          return { ok: false, code: 'INVALID_PARAMS', error: 'go_to 缺少 target' };
        }
        const canReachFn = ctx.worldHooks?.canReach;
        if (typeof canReachFn === 'function') {
          if (!canReachFn(residentId, target, snap)) {
            return { ok: false, code: 'TARGET_UNREACHABLE', error: `目标不可达或不存在: ${target}` };
          }
        } else {
          const furnMatch = (snap.nearby_furniture || []).some((f) => f.id === target || f.kind === target);
          const resMatch = (snap.nearby_residents || []).some((r) => r.id === target || r.name === target);
          const locMatch = abKnownLocations.has(target) ||
            (Array.isArray(ctx.reachableTargets) && ctx.reachableTargets.includes(target)) ||
            (snap.self?.location?.house && target === snap.self.location.house);
          if (!furnMatch && !resMatch && !locMatch) {
            return { ok: false, code: 'TARGET_UNREACHABLE', error: `未找到可达目标: ${target}` };
          }
        }
        return { ok: true, action: { type: 'go_to', target } };
      }

      case 'use': {
        const furnitureId = String(norm.furniture_id ?? norm.furnitureId ?? '').trim();
        const useAction = String(norm.action === 'use' ? (norm.use_action ?? norm.affordance ?? '') : (norm.action ?? norm.use_action ?? norm.affordance ?? '')).trim();
        if (!furnitureId || !useAction) {
          return { ok: false, code: 'INVALID_PARAMS', error: 'use 缺少 furniture_id 或 action' };
        }
        const furniture = (snap.nearby_furniture || []).find((f) => f.id === furnitureId);
        if (!furniture) {
          return { ok: false, code: 'FURNITURE_NOT_FOUND', error: `附近找不到家具: ${furnitureId}` };
        }
        const affords = Array.isArray(furniture.affords) ? furniture.affords : [];
        if (!affords.includes(useAction)) {
          return {
            ok: false,
            code: 'AFFORDANCE_UNSUPPORTED',
            error: `家具 ${furnitureId} 不支持动作 ${useAction}（支持：${affords.join(', ')}）`
          };
        }
        const stateStr = String(furniture.state || 'free').toLowerCase();
        if (stateStr === 'occupied' || stateStr === 'in_use' || stateStr === 'busy') {
          return { ok: false, code: 'FURNITURE_BUSY', error: `家具 ${furnitureId} 正被占用` };
        }
        return { ok: true, action: { type: 'use', furniture_id: furnitureId, action: useAction } };
      }

      case 'buy': {
        // 铁律：只有居民自己能花星星，玩家只能提建议
        if (ctx.actor === 'player' || norm.by === 'player' || norm.buyer === 'player') {
          return {
            ok: false,
            code: 'RESIDENT_ONLY_PURCHASE',
            error: '星星罐里的星星只能由居民自己花，玩家只能提建议哦'
          };
        }
        const itemId = String(norm.item_id ?? norm.itemId ?? '').trim();
        if (!itemId) {
          return { ok: false, code: 'INVALID_PARAMS', error: 'buy 缺少 item_id' };
        }
        const shopRaw = Array.isArray(ctx.shopCatalog) ? ctx.shopCatalog : (snap.shop_today || []);
        let foundEntry = null;
        for (const entry of shopRaw) {
          if (typeof entry === 'string' && entry === itemId) {
            foundEntry = { id: entry, price: (ctx.itemPrices && ctx.itemPrices[entry]) ?? 2 };
            break;
          }
          if (entry && typeof entry === 'object' && (entry.id === itemId || entry.item_id === itemId)) {
            foundEntry = { id: itemId, price: Number(entry.price ?? entry.cost ?? 2) };
            break;
          }
        }
        if (!foundEntry) {
          return { ok: false, code: 'ITEM_NOT_IN_SHOP', error: `今日小摊没有货品: ${itemId}` };
        }
        const stars = Number(self.stars ?? 0);
        if (stars < foundEntry.price) {
          return {
            ok: false,
            code: 'INSUFFICIENT_STARS',
            error: `星星不足（需要 ${foundEntry.price} 颗，当前 ${stars} 颗）`
          };
        }
        return { ok: true, action: { type: 'buy', item_id: itemId, price: foundEntry.price } };
      }

      case 'gift': {
        const itemId = String(norm.item_id ?? norm.itemId ?? '').trim();
        const to = String(norm.to ?? norm.resident_id ?? norm.target ?? '').trim();
        if (!itemId || !to) {
          return { ok: false, code: 'INVALID_PARAMS', error: 'gift 缺少 item_id 或 to' };
        }
        if (to === residentId) {
          return { ok: false, code: 'INVALID_RECIPIENT', error: '不能给自己送礼物' };
        }
        const inv = Array.isArray(self.inventory) ? self.inventory : [];
        const hasItem = inv.some((entry) => (typeof entry === 'string' ? entry === itemId : entry?.id === itemId));
        if (!hasItem) {
          return { ok: false, code: 'ITEM_NOT_IN_INVENTORY', error: `背包里没有物品: ${itemId}` };
        }
        const peer = (snap.nearby_residents || []).find((r) => r.id === to || r.name === to);
        if (!peer) {
          return { ok: false, code: 'RECIPIENT_NOT_NEARBY', error: `收礼居民不在附近: ${to}` };
        }
        return { ok: true, action: { type: 'gift', item_id: itemId, to: peer.id } };
      }

      case 'visit': {
        const targetId = String(norm.resident_id ?? norm.residentId ?? norm.target ?? '').trim();
        if (!targetId || targetId === residentId) {
          return { ok: false, code: 'INVALID_PARAMS', error: 'visit 缺少有效的 resident_id' };
        }
        let relation = null;
        if (typeof ctx.getRelation === 'function') {
          relation = ctx.getRelation(residentId, targetId);
        } else {
          const near = (snap.nearby_residents || []).find((r) => r.id === targetId);
          relation = near ? near.relation : (ctx.relations?.[targetId] ?? null);
        }
        const tier = getRelationTierIndex(relation);
        if (relation === null || tier < 2) {
          return {
            ok: false,
            code: 'RELATION_TOO_LOW',
            error: `串门需要达到「好朋友」及以上关系（当前：${relation || '认识'}）`
          };
        }
        return { ok: true, action: { type: 'visit', resident_id: targetId } };
      }

      case 'set_plan': {
        const blocks = Array.isArray(norm.blocks) ? norm.blocks : [];
        if (blocks.length === 0) {
          return { ok: false, code: 'INVALID_PARAMS', error: 'set_plan 至少需要 1 个日程段' };
        }
        const cleanBlocks = [];
        for (const b of blocks.slice(0, 12)) {
          if (!b || typeof b !== 'object') continue;
          const from = String(b.from ?? '').trim();
          const to = String(b.to ?? '').trim();
          const activity = String(b.activity ?? '').trim();
          if (!from || !to || !activity) continue;
          const item = { from, to, activity };
          if (b.target) item.target = String(b.target);
          cleanBlocks.push(item);
        }
        if (cleanBlocks.length === 0) {
          return { ok: false, code: 'INVALID_PARAMS', error: 'set_plan 中的 blocks 格式均无效' };
        }
        return { ok: true, action: { type: 'set_plan', blocks: cleanBlocks } };
      }

      case 'write_diary': {
        const rawText = typeof norm.text === 'string' ? norm.text.trim() : '';
        if (!rawText) {
          return { ok: false, code: 'INVALID_PARAMS', error: 'write_diary 缺少日记内容 text' };
        }
        if (this.strictLength && rawText.length > this.diaryMaxChars) {
          return { ok: false, code: 'TEXT_TOO_LONG', error: `日记内容超过 ${this.diaryMaxChars} 字上限` };
        }
        const { text, truncated } = abTrimText(rawText, this.diaryMaxChars);
        const mood = typeof norm.mood === 'string' && norm.mood.trim()
          ? norm.mood.trim().slice(0, 20)
          : (typeof norm.mood === 'number' ? (norm.mood >= 0.7 ? '开心' : norm.mood >= 0.45 ? '平静' : '有点困') : '平静');
        return {
          ok: true,
          warning: truncated ? `日记已截断至 ${this.diaryMaxChars} 字以内` : undefined,
          action: { type: 'write_diary', text, mood }
        };
      }

      case 'remember_line': {
        const key = String(norm.key ?? '').trim();
        const rawText = typeof norm.text === 'string' ? norm.text.trim() : '';
        if (!key || !rawText) {
          return { ok: false, code: 'INVALID_PARAMS', error: 'remember_line 缺少 key 或 text' };
        }
        const { text } = abTrimText(rawText, 80);
        return { ok: true, action: { type: 'remember_line', key, text } };
      }

      case 'ignore': {
        return { ok: true, action: { type: 'ignore' } };
      }

      default:
        return { ok: false, code: 'ACTION_NOT_ALLOWED', error: `未知动作: ${kind}` };
    }
  }
};

// ============================================================================
// 5. WorldInterface：场景快照裁剪、事件分级去重、行动校验与分发执行
// ============================================================================

export const WorldInterface = class WorldInterface {
  constructor(options = {}) {
    this.getWorldState = typeof options.getWorldState === 'function'
      ? options.getWorldState
      : () => (options.worldState || {});
    this.lineCache = options.lineCache || new LineCache({ now: options.now });
    this.validator = options.validator || new ActionValidator({ now: options.now });
    this.now = options.now || (() => Date.now());
    this.nearbyRadius = options.nearbyRadius || 192; // 约 8 格（24px/格）
    this.maxNearbyFurniture = options.maxNearbyFurniture || 10;
    this.maxNearbyResidents = options.maxNearbyResidents || 6;
    this.nameLookup = options.nameLookup || {};

    this._queues = new Map();       // residentId -> { P0: [], P1: [] }
    this._dayLogs = new Map();      // residentId -> Event[]
    this._yesterdayP1 = new Map();  // residentId -> Event[]
    this._memories = new Map();     // residentId -> Array<{ day, type, text, item?, peer? }>
    this._eventListeners = new Set();
    this._currentDay = null;
  }

  _ensureState(residentId) {
    const id = String(residentId || 'default');
    if (!this._queues.has(id)) this._queues.set(id, { P0: [], P1: [] });
    if (!this._dayLogs.has(id)) this._dayLogs.set(id, []);
    if (!this._yesterdayP1.has(id)) this._yesterdayP1.set(id, []);
    if (!this._memories.has(id)) this._memories.set(id, []);
    return {
      queues: this._queues.get(id),
      dayLog: this._dayLogs.get(id),
      yesterdayP1: this._yesterdayP1.get(id),
      memories: this._memories.get(id)
    };
  }

  _getAllResidentIds(world) {
    const ids = new Set();
    const residents = world?.residents;
    if (Array.isArray(residents)) {
      for (const r of residents) if (r?.id) ids.add(r.id);
    } else if (residents && typeof residents === 'object') {
      for (const id of Object.keys(residents)) ids.add(id);
    }
    if (ids.size === 0) {
      for (const id of this._queues.keys()) ids.add(id);
    }
    return Array.from(ids);
  }

  _findResident(world, residentId) {
    const residents = world?.residents;
    if (Array.isArray(residents)) return residents.find((r) => r && r.id === residentId) || null;
    if (residents && typeof residents === 'object') return residents[residentId] || null;
    return null;
  }

  _formatTimeTag(world) {
    const t = world?.time || {};
    const day = t.day ?? 1;
    const clock = t.clock || '08:00';
    return `day${day} ${clock}`;
  }

  onEventPushed(listener) {
    if (typeof listener === 'function') this._eventListeners.add(listener);
    return () => this._eventListeners.delete(listener);
  }

  rollDay(newDay) {
    for (const [rid, dayLog] of this._dayLogs.entries()) {
      const p1Only = dayLog.filter((e) => e.level === 'P1' || e.level === 'P0').slice(-12);
      this._yesterdayP1.set(rid, p1Only);
      this._dayLogs.set(rid, []);
    }
    this._currentDay = newDay;
  }

  // 生成符合 05-Agent接入.md 第 2 节、约 300-600 token 的精简快照；严禁泄露宿主截屏/运行中应用
  snapshot(residentId, opts = {}) {
    const world = this.getWorldState() || {};
    const res = this._findResident(world, residentId) || { id: residentId, name: residentId };
    const idKey = String(residentId || 'default');
    const st = {
      queues: this._queues.get(idKey) || { P0: [], P1: [] },
      yesterdayP1: this._yesterdayP1.get(idKey) || [],
      memories: this._memories.get(idKey) || []
    };

    const rawTime = world.time || {};
    const time = {
      clock: String(rawTime.clock || '08:00'),
      day: Number(rawTime.day ?? 1),
      season: String(rawTime.season || 'spring'),
      weather: String(rawTime.weather || 'sunny'),
      daylight: String(rawTime.daylight || 'morning')
    };

    const resLoc = res.location || { scene: world.sceneMode || 'outdoor', house: null, near: null };
    const scene = resLoc.scene || 'outdoor';
    const house = resLoc.house ?? null;

    // 附近家具裁剪：同房间（室内）或半径 N 格内（室外），仅暴露 id / kind / affords / state
    const allFurniture = Array.isArray(world.furniture) ? world.furniture : [];
    const nearbyFurniture = [];
    for (const f of allFurniture) {
      if (!f || !f.id) continue;
      if (f.scene && f.scene !== scene) continue;
      if (scene === 'indoor' && house && f.house && f.house !== house) continue;
      let dist = 0;
      if (typeof res.x === 'number' && typeof res.y === 'number' && typeof f.x === 'number' && typeof f.y === 'number') {
        dist = Math.hypot(f.x - res.x, f.y - res.y);
        if (scene === 'outdoor' && dist > this.nearbyRadius) continue;
      }
      nearbyFurniture.push({
        _dist: dist,
        id: String(f.id),
        kind: String(f.kind || f.type || 'furniture'),
        affords: Array.isArray(f.affords) ? f.affords.slice(0, 6).map(String) : [],
        state: String(f.state || 'free')
      });
    }
    nearbyFurniture.sort((a, b) => a._dist - b._dist);
    const prunedFurniture = nearbyFurniture.slice(0, opts.maxFurniture || this.maxNearbyFurniture)
      .map(({ id, kind, affords, state }) => ({ id, kind, affords, state }));

    // 附近居民裁剪
    const allResidents = Array.isArray(world.residents)
      ? world.residents
      : (world.residents && typeof world.residents === 'object' ? Object.values(world.residents) : []);
    const nearbyResidents = [];
    for (const peer of allResidents) {
      if (!peer || !peer.id || peer.id === residentId) continue;
      const pLoc = peer.location || { scene: 'outdoor', house: null };
      let distanceTag = 'near';
      if (pLoc.scene !== scene || (scene === 'indoor' && pLoc.house !== house)) {
        distanceTag = pLoc.scene === 'outdoor' ? 'outside' : 'other_house';
        if (opts.strictSameScene) continue;
      } else if (typeof res.x === 'number' && typeof peer.x === 'number') {
        const dist = Math.hypot((peer.x || 0) - (res.x || 0), (peer.y || 0) - (res.y || 0));
        if (dist > this.nearbyRadius * 1.5) continue;
        distanceTag = dist < 48 ? 'right_beside' : 'near';
      }
      const rawRel = this._resolveRelation(world, residentId, peer.id);
      const relationName = typeof rawRel === 'number' ? relationLevelFromScore(rawRel) : (rawRel || '认识');
      nearbyResidents.push({
        id: String(peer.id),
        name: String(peer.name || peer.id),
        relation: relationName,
        doing: String(peer.doing || peer.activity || 'idle'),
        distance: distanceTag
      });
    }

    const rawFocus = world.player?.focus_session || world.focusSession || {};
    const focusSession = {
      active: Boolean(rawFocus.active),
      elapsed_min: Number(rawFocus.elapsed_min ?? rawFocus.elapsedMin ?? 0),
      planned_min: Number(rawFocus.planned_min ?? rawFocus.plannedMin ?? 25)
    };

    const shopRaw = Array.isArray(world.shop_today) ? world.shop_today
      : (Array.isArray(world.shopToday) ? world.shopToday : []);
    const shopToday = shopRaw.slice(0, 6).map((item) => (typeof item === 'string' ? item : String(item?.id || '')));

    const inventory = Array.isArray(res.inventory)
      ? res.inventory.slice(0, 8).map((item) => (typeof item === 'string' ? item : String(item?.id || '')))
      : [];

    const recentSummary = this._buildRecentEventsSummary(residentId, world, res, st);

    // 严格只输出游戏内白名单字段，绝不包含截屏或宿主进程信息
    const snap = {
      time,
      self: {
        id: String(res.id || residentId),
        name: String(res.name || residentId),
        traits: Array.isArray(res.traits) ? res.traits.slice(0, 2).map(String) : [],
        mood: abRound2(res.mood ?? 0.7),
        energy: abRound2(res.energy ?? 0.7),
        stars: Math.max(0, Math.floor(Number(res.stars ?? 0))),
        location: {
          scene: String(scene),
          house: house ? String(house) : null,
          near: resLoc.near ? String(resLoc.near) : (prunedFurniture[0]?.kind || null)
        },
        pose: String(res.pose || 'front'),
        holding: res.holding ? String(res.holding) : null,
        inventory
      },
      nearby_furniture: prunedFurniture,
      nearby_residents: nearbyResidents.slice(0, this.maxNearbyResidents),
      player: {
        focus_session: focusSession,
        last_interaction_min_ago: Math.max(0, Math.floor(Number(world.player?.last_interaction_min_ago ?? 0)))
      },
      shop_today: shopToday,
      recent_events_summary: recentSummary
    };

    // Token 预算保护：确保精简快照不超过 ~600 token
    while (estimateSnapshotTokens(snap) > 600 && snap.nearby_furniture.length > 4) {
      snap.nearby_furniture.pop();
    }
    if (estimateSnapshotTokens(snap) > 600 && snap.recent_events_summary.length > 80) {
      snap.recent_events_summary = abTrimText(snap.recent_events_summary, 80).text;
    }

    return snap;
  }

  _resolveRelation(world, idA, idB) {
    const rels = world?.relationships || world?.relations;
    if (!rels) return '认识';
    if (rels[idA]?.[idB] !== undefined) return rels[idA][idB];
    if (rels[idB]?.[idA] !== undefined) return rels[idB][idA];
    const key1 = `${idA}:${idB}`;
    const key2 = `${idB}:${idA}`;
    if (rels[key1] !== undefined) return rels[key1];
    if (rels[key2] !== undefined) return rels[key2];
    const sorted = [idA, idB].sort().join('::');
    if (rels[sorted] !== undefined) return rels[sorted];
    return '认识';
  }

  _buildRecentEventsSummary(residentId, world, res, st) {
    const parts = [];
    const weather = world.time?.weather;
    if (weather && weather !== 'sunny') {
      parts.push(`现在岛上${abWeatherCnMap[weather] || weather}`);
    }
    const recentP1 = st.queues.P1.slice(-3);
    for (const ev of recentP1) {
      if (ev.text) parts.push(ev.text);
    }
    const mems = (Array.isArray(res.memories) && res.memories.length > 0 ? res.memories : st.memories).slice(-2);
    for (const m of mems) {
      if (m?.text && !parts.includes(m.text)) parts.push(m.text);
    }
    if (parts.length === 0 && st.yesterdayP1.length > 0) {
      parts.push(`昨天：${st.yesterdayP1[st.yesterdayP1.length - 1].text}`);
    }
    if (parts.length === 0) {
      parts.push('岛上微风轻拂，今天一切都很平静。');
    }
    return abTrimText(parts.join('；'), 130).text;
  }

  pushEvent(rawEvent) {
    if (!rawEvent || typeof rawEvent !== 'object') return null;
    const world = this.getWorldState() || {};
    const type = String(rawEvent.type || 'unknown');
    const def = EVENT_DEFINITIONS[type] || { category: 'misc', defaultLevel: 'P2', important: false };

    let level = rawEvent.level;
    if (!level) {
      if (type === 'used_furniture' && rawEvent.data?.special) level = 'P1';
      else level = def.defaultLevel;
    }

    const event = {
      t: rawEvent.t || this._formatTimeTag(world),
      ts: rawEvent.ts || this.now(),
      type,
      level,
      actor: rawEvent.actor || 'world',
      target: rawEvent.target ?? null,
      data: rawEvent.data && typeof rawEvent.data === 'object' ? { ...rawEvent.data } : {},
      text: formatEventText(rawEvent, this.nameLookup)
    };

    const recipients = new Set();
    if (event.target === 'all' || !event.target || def.category === 'environment' || type === 'shop_restocked' || type === 'moved_in' || def.category === 'focus') {
      for (const id of this._getAllResidentIds(world)) recipients.add(id);
      if (event.target && event.target !== 'all') recipients.add(event.target);
    } else {
      recipients.add(event.target);
      // 双向社交事件同时写入发起方居民日志与队列
      if (def.category === 'social' && event.actor && event.actor !== 'player' && event.actor !== 'world') {
        recipients.add(event.actor);
      }
    }

    const day = Number(world.time?.day ?? this._currentDay ?? 1);
    for (const rid of recipients) {
      const st = this._ensureState(rid);
      st.dayLog.push(event);
      if (st.dayLog.length > 200) st.dayLog.shift();

      if (level === 'P0') {
        st.queues.P0.push(event);
        if (type === 'gift_received' || type === 'suggestion') {
          st.memories.push({ day, type, text: event.text, item: event.data.item || event.data.item_id, data: event.data });
          if (st.memories.length > 24) st.memories.shift();
        }
      } else if (level === 'P1') {
        this._mergeIntoP1Queue(st.queues.P1, event);
        if (type === 'sat_together' || type === 'gift_exchanged' || type === 'relation_up' || type === 'purchased') {
          st.memories.push({ day, type, text: event.text, item: event.data.item || event.data.item_id, peer: event.data.with || event.data.peer, data: event.data });
          if (st.memories.length > 24) st.memories.shift();
        }
      }
      // P2 仅写本地 dayLog，永不进入待发给 Agent 的队列
    }

    for (const fn of this._eventListeners) {
      try { fn(event, Array.from(recipients)); } catch (_) { /* 监听异常不阻塞主模拟 */ }
    }
    return event;
  }

  _mergeIntoP1Queue(queue, event) {
    // 对同类高频 P1 事件执行去重与合并
    if (event.type === 'stars_earned') {
      const prev = queue.find((e) => e.type === 'stars_earned');
      if (prev) {
        const total = Number(prev.data.amount || 1) + Number(event.data.amount || 1);
        prev.data.amount = total;
        prev.t = event.t;
        prev.ts = event.ts;
        prev.text = `星星罐里累计新落进了 ${total} 颗星星`;
        return;
      }
    }
    if (event.type === 'weather_changed' || event.type === 'shop_restocked') {
      const idx = queue.findIndex((e) => e.type === event.type);
      if (idx >= 0) {
        queue.splice(idx, 1, event);
        return;
      }
    }
    if (event.type === 'used_furniture') {
      const furnId = event.data.furniture_id || event.data.furniture;
      const prev = queue.find((e) => e.type === 'used_furniture' && (e.data.furniture_id || e.data.furniture) === furnId);
      if (prev) {
        prev.data.count = Number(prev.data.count || 1) + 1;
        prev.t = event.t;
        prev.ts = event.ts;
        return;
      }
    }
    // 完全相同 type + text 去重
    const dupIdx = queue.findIndex((e) => e.type === event.type && e.text === event.text);
    if (dupIdx >= 0) {
      queue.splice(dupIdx, 1, event);
      return;
    }
    queue.push(event);
    if (queue.length > 24) queue.shift();
  }

  peekEvents(residentId) {
    const q = this._queues.get(String(residentId || 'default'));
    return {
      P0: q ? q.P0.slice() : [],
      P1: q ? q.P1.slice() : []
    };
  }

  drainEvents(residentId, maxLevel = 'P1') {
    const q = this._queues.get(String(residentId || 'default'));
    if (!q) return [];
    const out = [];
    if (q.P0.length > 0) {
      out.push(...q.P0.splice(0, q.P0.length));
    }
    if (maxLevel !== 'P0' && q.P1.length > 0) {
      out.push(...q.P1.splice(0, q.P1.length));
    }
    out.sort((a, b) => (a.ts || 0) - (b.ts || 0));
    return out;
  }

  getDayLog(residentId) {
    const log = this._dayLogs.get(String(residentId || 'default'));
    return log ? log.slice() : [];
  }

  getYesterdaySummary(residentId) {
    const y = this._yesterdayP1.get(String(residentId || 'default'));
    return y ? y.slice() : [];
  }

  getMemories(residentId) {
    const m = this._memories.get(String(residentId || 'default'));
    return m ? m.slice() : [];
  }

  applyActions(residentId, rawActions, worldHooks = {}, ctx = {}) {
    const world = this.getWorldState() || {};
    const snapshot = ctx.snapshot || this.snapshot(residentId);
    const valCtx = {
      ...ctx,
      worldHooks,
      shopCatalog: ctx.shopCatalog || world.shop_today || world.shopToday || snapshot.shop_today,
      itemPrices: ctx.itemPrices || world.itemPrices || {},
      getRelation: (a, b) => this._resolveRelation(world, a, b)
    };

    const validation = this.validator.validateBatch(residentId, rawActions, snapshot, valCtx);
    const finalResults = [];
    let appliedCount = 0;

    for (const r of validation.results) {
      if (!r.ok) {
        finalResults.push({ ...r, applied: false });
        continue;
      }

      const act = r.action;
      let hookResult = null;
      try {
        if (act.type === 'remember_line') {
          hookResult = this.lineCache.remember(residentId, act.key, act.text, {
            source: ctx.source || 'agent'
          });
        }
        const handler = typeof worldHooks[act.type] === 'function'
          ? worldHooks[act.type]
          : (typeof worldHooks.executeAction === 'function' ? worldHooks.executeAction : null);
        if (handler) {
          const hr = handler(residentId, act, snapshot);
          if (hr !== undefined) hookResult = hr;
        }
        appliedCount += 1;
        finalResults.push({ ...r, applied: true, hookResult });
      } catch (err) {
        finalResults.push({
          ...r,
          ok: false,
          applied: false,
          code: 'HOOK_EXECUTION_ERROR',
          error: err?.message || String(err)
        });
      }
    }

    return {
      residentId,
      results: finalResults,
      appliedCount,
      rejectedCount: finalResults.length - appliedCount,
      errors: finalResults.filter((x) => !x.ok).map((x) => ({ index: x.index, code: x.code, error: x.error }))
    };
  }
};

// ============================================================================
// 6. 灵魂 RuleBrain：8 性格档案、记忆回调、自主淘货、家具点评、4 级社交、夜晚日记
// ============================================================================

const abTraitProfiles = {
  爱读书: {
    prefFurniture: ['bookshelf', 'desk', 'armchair', 'lamp_banker', 'book', 'fireplace', 'fireplace_brick'],
    prefItems: ['feather_bookmark', 'lantern_paper', 'lamp_banker', 'teacup_blue', 'chamomile_tea', 'clover_press', 'bookshelf'],
    morningAct: 'reading',
    afternoonAct: 'reading_corner',
    eveningAct: 'lamp_reading',
    chatLines: [
      '刚刚读到一段很有意思的描写，窗外的风刚好翻过那一页。',
      '安静待着的时候，连纸页摩挲的声音都像小曲子呢。',
      '如果把岛上每天的云也夹进书里当书签，应该会鼓鼓的吧。',
      '我把刚才看到的好句子记在心里啦，等晚上写进日记给你看。'
    ],
    pokeLines: [
      '哎呀，书签差点滑出来啦——不过你来了我就先合上书。',
      '嗯？是在叫我休息一下眼睛吗？好乖好乖，我看看你。'
    ],
    diarySignoff: '书页合上时还有一点点温热，真希望明天也有这样的好光景。',
    critiqueHigh: '摆在这里刚好能借到光线，以后我大概会天天赖在这儿看书！',
    critiqueMid: '挺素雅的，旁边再放一本翻开的闲书就更像我的小天地了。'
  },
  贪吃: {
    prefFurniture: ['kettle', 'kettle_copper', 'snack_stand', 'fruit_basket', 'round_table', 'campfire', 'campfire_stone', 'picnic_mat'],
    prefItems: ['berry_tart', 'biscuit', 'honey_tea', 'apple', 'strawberry', 'snack_stand', 'fruit_basket', 'kettle_copper', 'teacup_blue'],
    morningAct: 'brew_tea',
    afternoonAct: 'snack_time',
    eveningAct: 'hearth_tea',
    chatLines: [
      '闻到了吗？我总觉得风里有一点点烤苹果派的香味耶。',
      '泡茶要等水壶咕嘟咕嘟响第三声，那时候倒出来最香啦！',
      '我偷偷留了一块最脆的小饼干，本来想自己吃，还是分你一半吧。',
      '肚子发出小小的咕噜声了……这不是饿，这是下午茶闹钟响了！'
    ],
    pokeLines: [
      '唔——我嘴角没有沾饼干碎吧？才、才没有偷吃呢！',
      '嘿嘿，你一戳我我就想泡一壶甜甜的果茶给你喝。'
    ],
    diarySignoff: '睡前还在回味今天那口热茶的香气，明天也要吃得暖暖的。',
    critiqueHigh: '哇！这个太棒了！摆上热茶和小点心，简直是幸福本福！',
    critiqueMid: '看着挺顺眼的，要是旁边能顺手放一盘烤松果就完美啦。'
  },
  好动: {
    prefFurniture: ['swing', 'hammock', 'campfire', 'campfire_stone', 'flower_stand', 'bench', 'picnic_mat'],
    prefItems: ['shell_chime', 'wind_chime', 'swing', 'painted_ocarina', 'apple', 'clover_press'],
    morningAct: 'morning_stroll',
    afternoonAct: 'explore_island',
    eveningAct: 'campfire_stretch',
    chatLines: [
      '今天的草坪软绵绵的，跑起来鞋底像踩着云朵一样！',
      '刚才去树下晃了晃，差点被一颗圆滚滚的果子砸到帽子，哈哈！',
      '别老坐着啦，等休息的时候陪我到码头那边吹吹海风嘛！',
      '我刚刚数了，绕岛走一圈刚好能碰到三只蝴蝶和一阵舒服的风。'
    ],
    pokeLines: [
      '嘿！偷袭成功——下次轮到我悄悄从草丛跳出来吓你一跳！',
      '精神满满！随时准备出发去探险或者陪你伸个大懒腰！'
    ],
    diarySignoff: '今天跑了好多路，小腿有点酸酸的，不过一沾枕头肯定秒睡！',
    critiqueHigh: '好耶！这个摆在这儿超有活力，我立刻就想上去试一试！',
    critiqueMid: '摆得不错呀，记得给我留条可以小跑转圈的过道哦！'
  },
  怕冷: {
    prefFurniture: ['fireplace', 'fireplace_brick', 'campfire', 'campfire_stone', 'rug_round', 'rug_woven', 'kettle', 'kettle_copper', 'bed', 'armchair'],
    prefItems: ['hand_warmer', 'scarf_knit', 'rug_round', 'rug_woven', 'fireplace_brick', 'lantern_paper', 'honey_tea', 'candlestick_brass'],
    morningAct: 'warm_hearth',
    afternoonAct: 'sunbathe',
    eveningAct: 'fireplace_cozy',
    chatLines: [
      '有点凉丝丝的……还是待在火光和热茶旁边最安心呀。',
      '把手捂在暖暖的杯壁上，整颗心都会跟着慢下来呢。',
      '要是起风了记得多添一件衣裳哦，我替你把壁炉烧得旺旺的。',
      '太阳照在绒毯上的那一小块地方，摸起来像刚晒好的小云朵。'
    ],
    pokeLines: [
      '呀，你的手暖呼呼的！再让我多靠一会儿嘛～',
      '缩成一团的时候被你发现啦，今天真的有一点点小凉风。'
    ],
    diarySignoff: '把被角掖得严严实实的，听着炉火轻轻噼啪响，好暖和。',
    critiqueHigh: '唔哇，光是看着就觉得整个屋子都暖起来了，我好喜欢！',
    critiqueMid: '挺温馨的呢，要是有毛茸茸的小毯子搭在旁边就更暖啦。'
  },
  浪漫: {
    prefFurniture: ['lantern_paper', 'wind_chime', 'music_box', 'vase_flowers', 'candlestick_brass', 'painting_valley', 'swing'],
    prefItems: ['lantern_paper', 'star_brooch', 'kaleidoscope', 'music_box', 'wind_chime', 'vase_flowers', 'shell_chime', 'pocket_watch'],
    morningAct: 'flower_watch',
    afternoonAct: 'cloud_gaze',
    eveningAct: 'stargaze',
    chatLines: [
      '你看云的边缘泛着一点金光，像谁不小心把蜜糖洒在天上了。',
      '风铃响一下，我就悄悄替你许一个很轻很轻的好运愿望。',
      '今晚要是能看见流星，我想把最亮的那一颗留给你先许愿。',
      '把今天捡到的花瓣夹起来吧，等过很多天再翻开，风还会记得。'
    ],
    pokeLines: [
      '哇，刚在发呆想星星的事，一抬头正好撞进你的目光里。',
      '像微风轻轻碰响风铃一样——你每次找我我都觉得心里亮亮的。'
    ],
    diarySignoff: '夜色温柔得像一张蓝丝绒，愿小岛和你在梦里都被星光照着。',
    critiqueHigh: '太有氛围感啦……等黄昏光落下来的时候，这里一定会像画一样美！',
    critiqueMid: '嗯，有种静谧的小故事感，慢慢住久了肯定会更有温度的。'
  },
  整洁: {
    prefFurniture: ['wardrobe', 'bookshelf', 'mirror_standing', 'plant_potted', 'photo_wall', 'rug_woven', 'desk'],
    prefItems: ['vase_flowers', 'plant_potted', 'mirror_standing', 'teacup_blue', 'rug_woven', 'photo_wall', 'clover_press'],
    morningAct: 'tidy_room',
    afternoonAct: 'water_plants',
    eveningAct: 'organize_shelf',
    chatLines: [
      '我刚把桌角擦得亮晶晶的，茶杯柄也全都朝向同一个方向啦。',
      '东西摆得齐齐整整的时候，连风吹进屋子都好像更轻快了。',
      '帮小盆栽拂掉了叶子上的浮尘，它看起来精神多了呢。',
      '要是你忙累了，我把小书桌收拾得干干净净等你回来哦。'
    ],
    pokeLines: [
      '诶嘿，别把我的刘海揉乱啦——好吧，只准轻轻揉两下。',
      '刚理好小架子你就来巡查啦？快夸夸我摆得整不整齐！'
    ],
    diarySignoff: '把明天要穿的小外套叠好放在椅背上，心里踏实极了。',
    critiqueHigh: '位置对得刚刚好！线条利落又耐看，强迫症一本满足～',
    critiqueMid: '放这儿挺端正的，我顺手把边角稍微理齐了一点点。'
  },
  迷糊: {
    prefFurniture: ['beanbag', 'hammock', 'cat_bed', 'cushion', 'clock_tomato', 'fishbowl_glass'],
    prefItems: ['glass_marbles', 'kaleidoscope', 'whale_carving', 'beanbag', 'cat_bed', 'clock_tomato', 'strawberry'],
    morningAct: 'slow_wakeup',
    afternoonAct: 'daydream',
    eveningAct: 'count_stars',
    chatLines: [
      '咦……我刚才拿在手里的松果去哪了？啊，原来好好揣在口袋里呢！',
      '数到第七朵云的时候突然忘记前面数到几了，干脆从头再看一遍吧～',
      '刚刚和小鱼缸里的小鱼大眼瞪小眼，好像是我先眨眼输掉了。',
      '唔，其实发呆也是一种很认真的活动哦，我在给脑袋充柔光！'
    ],
    pokeLines: [
      '诶？！我在！没有打瞌睡——只是闭着眼睛练习看星星！',
      '嘿嘿，被你戳回神啦，刚才差点跟着风飘走一小段呢。'
    ],
    diarySignoff: '本来还想记一件事来着……想不起来说明今天没什么烦恼，真好！',
    critiqueHigh: '软乎乎的！感觉一坐上去就会不小心陷入发呆模式，超喜欢～',
    critiqueMid: '唔，越看越觉得它呆萌呆萌的，跟我们小屋莫名很搭耶。'
  },
  热心: {
    prefFurniture: ['mailbox_home', 'gift_shelf', 'photo_wall', 'kettle_copper', 'bench', 'campfire_stone', 'round_table'],
    prefItems: ['teacup_blue', 'whale_carving', 'star_brooch', 'scarf_knit', 'gift_shelf', 'kettle_copper', 'honey_tea'],
    morningAct: 'check_mailbox',
    afternoonAct: 'visit_or_tea',
    eveningAct: 'prepare_gifts',
    chatLines: [
      '我多泡了一杯热茶温着，不管是你还是路过的朋友都能喝到！',
      '刚才去邮筒边张望了一下，总期待着会收到谁寄来的好消息。',
      '你有好好喝水吗？忙完这一阵一定要过来让我照看一下呀。',
      '小摊上看到可爱的小玩意，总忍不住想：这个送给朋友她一定会笑吧。'
    ],
    pokeLines: [
      '怎么啦？是不是需要一点加油打气？给你满满一颗元气星！',
      '嘿嘿，随时都在哦！有什么想让我帮忙惦记的小事尽管说～'
    ],
    diarySignoff: '想到岛上的大家今天都平平安安的，我就觉得特别满足。',
    critiqueHigh: '太好啦！这样朋友们来串门的时候就能舒舒服服一起玩了！',
    critiqueMid: '摆在屋里真有家的味道，下次大家聚在一起肯定用得上。'
  }
};

function abGetPrimaryTraits(resident) {
  const list = Array.isArray(resident?.traits) ? resident.traits.filter((t) => abTraitProfiles[t]) : [];
  if (list.length === 0) return ['热心', '浪漫'];
  if (list.length === 1) return [list[0], list[0]];
  return [list[0], list[1]];
}

function abGetResidentMemories(resident, worldInterface, ctx) {
  const fromRes = Array.isArray(resident?.memories) ? resident.memories : [];
  const fromWi = worldInterface ? worldInterface.getMemories(resident?.id) : [];
  const fromCtx = Array.isArray(ctx?.memories) ? ctx.memories : [];
  return [...fromRes, ...fromWi, ...fromCtx];
}

export const RuleBrain = class RuleBrain {
  constructor(options = {}) {
    this.lineCache = options.lineCache || null;
    this.worldInterface = options.worldInterface || null;
    this.nameLookup = options.nameLookup || {};
    this.now = options.now || (() => Date.now());
    this._tickCounter = 0;
  }

  _seed(resident, salt) {
    this._tickCounter += 1;
    return abHash(`${resident?.id || 'r'}:${salt || ''}:${this._tickCounter}`);
  }

  // 记忆回调提取器：从过去的礼物、玩家建议、背包里的物品、昨天的朋友互动里挑一条有温度的回调句
  _buildMemoryCallback(resident, snapshot, ctx = {}) {
    const memories = abGetResidentMemories(resident, this.worldInterface, ctx);
    const currentDay = Number(snapshot?.time?.day ?? ctx.day ?? 1);
    const inv = snapshot?.self?.inventory || resident?.inventory || [];

    // 1) 几天前收到的礼物回调
    const giftMem = memories.slice().reverse().find((m) => m && m.type === 'gift_received');
    if (giftMem) {
      const itemLabel = abLabelFor(giftMem.item || giftMem.data?.item || giftMem.data?.item_id, this.nameLookup);
      const daysAgo = Math.max(0, currentDay - Number(giftMem.day ?? currentDay));
      if (itemLabel) {
        if (daysAgo >= 2) return `前几天你送我的${itemLabel}，我现在还是每天都会看一眼呢。`;
        if (daysAgo === 1) return `昨天你送我的${itemLabel}摆在手边，看着心情就会变好～`;
        return `你送我的${itemLabel}我好好收着啦，越看越喜欢！`;
      }
    }

    // 2) 背包里的物品回调（比如你帮她装进小包的苹果）
    if (inv.length > 0) {
      const carry = abLabelFor(inv[0], this.nameLookup);
      if (carry) {
        return `小包里还留着那份${carry}呢，一会儿挑个舒服的地方慢慢享用。`;
      }
    }

    // 3) 玩家之前的建议回调（体现"她会记在心上，但保留自己主意"的养女儿感）
    const sugMem = memories.slice().reverse().find((m) => m && m.type === 'suggestion');
    if (sugMem) {
      const sugText = sugMem.data?.text || abLabelFor(sugMem.data?.item || sugMem.data?.activity, this.nameLookup);
      if (sugText) {
        return `我记着你之前提的「${abTrimText(sugText, 16).text}」哦，等我逛完这圈就去瞧瞧！`;
      }
    }

    // 4) 昨天和谁一起坐/喝茶的社交回调
    const socMem = memories.slice().reverse().find((m) => m && (m.type === 'sat_together' || m.type === 'gift_exchanged' || m.type === 'visited'));
    if (socMem) {
      const peerName = socMem.data?.peerName || abLabelFor(socMem.peer || socMem.data?.with, this.nameLookup);
      if (peerName) {
        return `想到之前和${peerName}一起待着的时候，连空气都变得慢悠悠的。`;
      }
    }

    return null;
  }

  // 1. 早上规划：结合双性格、天气、玩家建议与今日货架生成结构化日程 + 可选自主购入 + 早安语
  planDay(resident, worldState, ctx = {}) {
    const [t1, t2] = abGetPrimaryTraits(resident);
    const p1 = abTraitProfiles[t1];
    const p2 = abTraitProfiles[t2];
    const snap = ctx.snapshot || (this.worldInterface ? this.worldInterface.snapshot(resident.id) : null);
    const weather = worldState?.time?.weather || snap?.time?.weather || 'sunny';
    const isRainy = weather === 'rain' || weather === 'light_rain' || weather === 'snow';
    const suggestion = ctx.suggestion || resident?.playerSuggestion || null;

    const blocks = [
      { from: '07:30', to: '09:30', activity: isRainy && t1 === '怕冷' ? 'warm_hearth' : p1.morningAct, target: p1.prefFurniture[0] },
      { from: '09:30', to: '12:00', activity: isRainy ? 'indoor_cozy' : 'shop_and_stroll', target: isRainy ? 'home' : 'shop' },
      { from: '12:00', to: '14:30', activity: t2 === '贪吃' ? 'brew_tea' : p2.afternoonAct, target: p2.prefFurniture[0] },
      { from: '14:30', to: '17:30', activity: isRainy ? 'reading_or_tea' : 'social_courtyard', target: isRainy ? 'main_house' : 'campfire' },
      { from: '17:30', to: '20:00', activity: p1.eveningAct, target: p1.prefFurniture[1] || 'home' },
      { from: '20:00', to: '22:00', activity: 'write_diary_and_rest', target: 'desk' }
    ];

    // 玩家的建议给日程加软权重（她可能会采纳，但也保留自主感）
    let adoptedSuggestion = false;
    if (suggestion && (suggestion.activity || suggestion.target || suggestion.text)) {
      const adoptChance = t1 === '热心' || t1 === '整洁' ? 0.78 : (t1 === '好动' || t1 === '迷糊' ? 0.55 : 0.68);
      const roll = ((abHash(`${resident.id}:${snap?.time?.day || 1}:sug`) % 100) / 100);
      if (roll < adoptChance) {
        adoptedSuggestion = true;
        blocks[2] = {
          from: '12:00',
          to: '14:30',
          activity: suggestion.activity || 'player_suggested_activity',
          target: suggestion.target || 'courtyard'
        };
      }
    }

    const actions = [{ type: 'set_plan', blocks }];

    // 检查是否自主去小摊买一件喜欢的
    const shopItems = worldState?.shop_today || worldState?.shopToday || snap?.shop_today || [];
    const shopDecision = this.decideShopPurchase(resident, shopItems, worldState, { ...ctx, snapshot: snap, suggestion });
    if (shopDecision.shouldBuy && shopDecision.itemId) {
      actions.push({ type: 'buy', item_id: shopDecision.itemId });
    }

    // 早安台词（优先复用 LineCache 的 morning 缓存，否则结合天气/记忆/建议）
    const cachedMorning = this.lineCache?.recall(resident.id, 'morning');
    let morningText = cachedMorning;
    if (!morningText) {
      const weatherNote = isRainy
        ? (t1 === '怕冷' ? '外面下着雨凉丝丝的，今天想守在炉火边。' : '听着雨声醒来真舒服呀。')
        : '早安！今天的阳光闻起来像刚晒过的棉被～';
      if (adoptedSuggestion) {
        morningText = `早安！你提的建议我记进今天计划啦，${abTrimText(weatherNote, 28).text}`;
      } else if (shopDecision.shouldBuy) {
        const boughtName = abLabelFor(shopDecision.itemId, this.nameLookup);
        morningText = `早安～我一早逛小摊相中了${boughtName}，忍不住揣星星带回家啦！`;
      } else {
        morningText = weatherNote;
      }
    }
    actions.push({ type: 'say', text: abTrimText(morningText, 60).text, emote: isRainy && t1 === '怕冷' ? '困' : '开心' });

    return {
      blocks,
      adoptedSuggestion,
      shopDecision,
      actions
    };
  }

  // 2. 通用台词生成：优先 LineCache -> 记忆回调 -> 性格/天气/时段/心情池
  say(resident, context = {}) {
    const [t1, t2] = abGetPrimaryTraits(resident);
    const p1 = abTraitProfiles[t1];
    const p2 = abTraitProfiles[t2];
    const snap = context.snapshot || null;
    const seed = this._seed(resident, context.topic || context.event?.type || 'say');

    // 优先尝试 LineCache（让 Agent 创造的口头禅在日常被自然复用）
    if (this.lineCache && context.preferCache !== false) {
      const keys = [];
      if (context.cacheKey) keys.push(context.cacheKey);
      if (context.furniture?.id) keys.push(`furniture:${context.furniture.id}`);
      if (context.furniture?.kind) keys.push(`furniture:${context.furniture.kind}`);
      if (context.topic) keys.push(`topic:${context.topic}`);
      keys.push('catchphrase');
      const hit = this.lineCache.recallMatching(resident.id, keys);
      if (hit && (context.forceCache || (seed % 3 !== 0))) {
        return { text: abTrimText(hit.text, 60).text, emote: '开心', source: 'line_cache', cacheKey: hit.key };
      }
    }

    // 记忆回调（约 35% 概率或显式要求时触发，带来温暖惊喜感）
    const callback = this._buildMemoryCallback(resident, snap, context);
    if (callback && (context.preferMemoryCallback || (seed % 3 === 1))) {
      return { text: abTrimText(callback, 60).text, emote: '爱心', source: 'memory_callback' };
    }

    // 结合天气/时段/心情的细化句子
    const weather = context.weather || snap?.time?.weather || 'sunny';
    const daylight = context.daylight || snap?.time?.daylight || 'morning';
    const mood = Number(resident?.mood ?? snap?.self?.mood ?? 0.7);
    const energy = Number(resident?.energy ?? snap?.self?.energy ?? 0.7);

    if (energy < 0.28 || daylight === 'night') {
      const sleepy = t1 === '迷糊'
        ? '眼皮在轻轻打架了……数完三颗星星我就乖乖去睡。'
        : (t1 === '浪漫' ? '晚安前的风好温柔，今晚的星星也在替我们守夜呢。' : '有点犯困啦，等写完今天的小日记就钻被窝～');
      return { text: sleepy, emote: '困', source: 'trait_pool' };
    }
    if ((weather === 'rain' || weather === 'light_rain') && (seed % 2 === 0)) {
      const rainLine = t1 === '怕冷'
        ? '雨点敲窗户的时候，窝在暖炉旁边捧一杯热茶最幸福了。'
        : (t1 === '爱读书' ? '下雨天和翻书声简直是绝配，你也可以靠过来歇歇呀。' : '小雨把草坪洗得绿油油的，空气里有泥土清香呢。');
      return { text: rainLine, emote: t1 === '怕冷' ? '害羞' : '音符', source: 'trait_pool' };
    }
    if (mood < 0.35) {
      return { text: '稍微有一点点提不起劲……不过看到你在这儿，心里就软下来啦。', emote: '害羞', source: 'trait_pool' };
    }

    const pool = [...p1.chatLines, ...p2.chatLines];
    const picked = abPick(pool, seed) || '今天的小岛也很安逸呢。';
    const emote = t1 === '浪漫' || t1 === '好动' ? '音符' : '开心';
    return { text: abTrimText(picked, 60).text, emote, source: 'trait_pool' };
  }

  // 3. 事件响应（P0 用户互动 & 重要事件）
  onEvent(resident, event, snapshot, ctx = {}) {
    const [t1, t2] = abGetPrimaryTraits(resident);
    const p1 = abTraitProfiles[t1];
    const type = event?.type || 'chat';
    const d = event?.data || {};
    const seed = this._seed(resident, type);
    const focusActive = Boolean(snapshot?.player?.focus_session?.active);

    // 专注模式下非聊天互动：保持安静陪伴，只用表情回应
    if (focusActive && type !== 'chat') {
      const quietEmote = type === 'poked' ? '害羞' : (type === 'gift_received' || type === 'fed' ? '爱心' : '开心');
      return {
        emote: quietEmote,
        line: null,
        moodDelta: 0.04,
        actions: [{ type: 'emote', emote: quietEmote }]
      };
    }

    switch (type) {
      case 'poked': {
        const text = abPick(p1.pokeLines, seed) || '嘿嘿，我在这儿呢～';
        const emote = t1 === '迷糊' ? '问号' : (t1 === '怕冷' ? '害羞' : '开心');
        return { emote, line: text, moodDelta: 0.06, actions: [{ type: 'emote', emote }, { type: 'say', text, emote }] };
      }

      case 'chat': {
        const userMsg = String(d.text || '').trim();
        let reply = null;
        let emote = '开心';
        if (/累|辛苦|困|烦|难过/.test(userMsg)) {
          reply = t1 === '贪吃'
            ? '辛苦啦！快歇一会儿，我给你留了热乎乎的茶和小点心！'
            : '辛苦你啦，不用勉强自己，来小岛上吹会儿风发发呆吧～';
          emote = '爱心';
        } else if (/吃|饿|茶|点心/.test(userMsg)) {
          reply = t1 === '贪吃'
            ? '说到吃的我就来精神了！水壶刚好热着，一起喝点甜的吧！'
            : '嗯嗯，去泡一壶花茶配点心听起来好惬意呀。';
          emote = '音符';
        } else if (/书|看什么|学/.test(userMsg)) {
          reply = t1 === '爱读书'
            ? '刚翻到关于小岛星象的一章，读完借你看看我画的批注～'
            : '偶尔安静翻两页书也挺好的，只要别让我看睡着就行嘿嘿。';
          emote = '开心';
        } else {
          const said = this.say(resident, { snapshot, event, topic: 'chat', preferMemoryCallback: userMsg.length > 0 && seed % 2 === 0 });
          reply = said.text;
          emote = said.emote;
        }
        return { emote, line: reply, moodDelta: 0.05, actions: [{ type: 'say', text: abTrimText(reply, 60).text, emote }] };
      }

      case 'gift_received': {
        const itemId = d.item || d.item_id || d.itemId;
        const itemLabel = abLabelFor(itemId, this.nameLookup) || '小礼物';
        const isFav = p1.prefItems.includes(itemId) || abTraitProfiles[t2].prefItems.includes(itemId);
        const text = isFav
          ? `哇！是我一直很喜欢的${itemLabel}！你怎么这么懂我呀，我要摆在最显眼的地方！`
          : `谢谢你送的${itemLabel}～每次收到你的礼物，小屋都变得更像家了！`;
        const emote = '爱心';
        const actions = [
          { type: 'emote', emote },
          { type: 'say', text: abTrimText(text, 60).text, emote }
        ];
        if (itemId) {
          actions.push({ type: 'remember_line', key: `gift:${itemId}`, text: `你送我的${itemLabel}现在还好好摆着呢。` });
        }
        return { emote, line: text, moodDelta: isFav ? 0.14 : 0.09, actions };
      }

      case 'fed': {
        const foodLabel = abLabelFor(d.item || d.item_id, this.nameLookup) || '小点心';
        const text = t1 === '贪吃'
          ? `啊呜——这个${foodLabel}也太好吃了吧！幸福得我都想原地转一圈！`
          : `谢谢投喂${foodLabel}～吃饱喝足感觉精力又满回来啦！`;
        return { emote: '开心', line: text, moodDelta: 0.1, actions: [{ type: 'emote', emote: '开心' }, { type: 'say', text: abTrimText(text, 60).text, emote: '开心' }] };
      }

      case 'outfit_changed': {
        const text = t1 === '整洁'
          ? '这套搭配好利落！我转一圈给你看看，领口都平平整整的呢～'
          : (t1 === '浪漫' ? '换上新衣裳感觉连今天的风都变温柔了，谢谢你帮我挑！' : '哇，新打扮好可爱！我照镜子都忍不住多看两眼啦～');
        return { emote: '害羞', line: text, moodDelta: 0.08, actions: [{ type: 'emote', emote: '害羞' }, { type: 'say', text, emote: '害羞' }] };
      }

      case 'suggestion': {
        const sug = d.text || abLabelFor(d.item || d.activity, this.nameLookup) || '去逛逛';
        const text = t1 === '热心'
          ? `好呀，我把「${abTrimText(sug, 14).text}」记在小本本上啦，一会儿就去看看！`
          : `唔，「${abTrimText(sug, 14).text}」听起来不错耶——不过让我按心情决定先后顺序哦～`;
        return { emote: '问号', line: text, moodDelta: 0.04, actions: [{ type: 'say', text: abTrimText(text, 60).text, emote: '开心' }] };
      }

      case 'bag_packed': {
        const itemLabel = abLabelFor(d.item || d.item_id, this.nameLookup);
        const text = itemLabel
          ? `小包鼓鼓囊囊的！还特意给我装了${itemLabel}，出门心里踏实极啦～`
          : '哇，你帮我把小包理得井井有条！背上它随时可以去逛小岛啦！';
        return { emote: '开心', line: text, moodDelta: 0.06, actions: [{ type: 'say', text, emote: '开心' }] };
      }

      case 'photo_taken': {
        const text = t1 === '迷糊'
          ? '诶，已经拍好啦？我刚才没有刚好眨眼吧！快挂上照片墙看看～'
          : '茄子——把今天的阳光和笑脸都收进照片墙里啦！';
        return { emote: '害羞', line: text, moodDelta: 0.07, actions: [{ type: 'emote', emote: '害羞' }, { type: 'say', text, emote: '开心' }] };
      }

      case 'rainbow': {
        const rainbowByTrait = {
          '浪漫': '快看天空！雨后真的架起一道彩虹了，像给小岛系上的丝带！',
          '爱读书': '雨后光的折射把天空染成七色，刚好和我上次读的绘本一模一样。',
          '贪吃': '哇——这道彩虹看起来好像一层层的水果千层蛋糕呀！',
          '好动': '是彩虹！快跑去草坪中间仰头看，感觉伸手就能摸到云朵啦！',
          '怕冷': '雨停了还出了大彩虹，阳光晒在肩膀上终于暖烘烘的啦～',
          '整洁': '大雨把小岛洗得亮晶晶的，连天边那道彩虹都格外清透呢。',
          '迷糊': '咦？刚刚是不是下过雨？抬头一看竟然挂着这么大一道彩虹！',
          '热心': '快叫上大家一起出来看彩虹呀，这种好运一定要和伙伴分享！'
        };
        const text = rainbowByTrait[t1] || '哇——是彩虹！好幸运呀，今天一定会有好事发生！';
        return { emote: '音符', line: text, moodDelta: 0.12, actions: [{ type: 'emote', emote: '音符' }, { type: 'say', text, emote: '音符' }] };
      }

      case 'meteor_shower': {
        const meteorByTrait = {
          '浪漫': '流星雨！快闭眼许愿——我的愿望里也有你的一份哦。',
          '爱读书': '星图上写的流星群真的来了，我要把划过的轨迹记进日记里！',
          '贪吃': '好多亮晶晶的流星！许愿明天小摊上能摆出热乎乎的苹果派～',
          '好动': '嗖地划过去一颗！又来一颗！去观星台能数得更清楚吧！',
          '怕冷': '夜风有点凉，不过裹着小毯子一起看流星雨超级温暖呢。',
          '整洁': '深蓝夜空被银色流星划得整整齐齐，今晚的星海真安静呀。',
          '迷糊': '哇哇快许愿——诶等等，刚才那颗掉太快了我还没想好愿望！',
          '热心': '今晚流星雨好盛大！我泡好热茶带去观星台，大家一起看吧！'
        };
        const text = meteorByTrait[t1] || '天上好多流星划过去了！一起去观星台多看一会儿吧！';
        return { emote: '爱心', line: text, moodDelta: 0.15, actions: [{ type: 'emote', emote: '爱心' }, { type: 'say', text, emote: '爱心' }] };
      }

      case 'moved_in': {
        const newcomer = d.residentName || '新邻居';
        const text = t1 === '热心'
          ? `欢迎${newcomer}入住小岛！我这就去烧壶热茶迎接新朋友～`
          : `岛上又热闹一点啦，不知道${newcomer}喜欢什么口味的茶呢？`;
        return { emote: '开心', line: text, moodDelta: 0.1, actions: [{ type: 'say', text: abTrimText(text, 60).text, emote: '开心' }] };
      }

      default: {
        const said = this.say(resident, { snapshot, event });
        return { emote: said.emote, line: said.text, moodDelta: 0.03, actions: [{ type: 'say', text: said.text, emote: said.emote }] };
      }
    }
  }

  // 4. 自主小摊选购：遵循性格品味 + 玩家建议软加权 + 给好朋友挑礼物
  decideShopPurchase(resident, shopItems, worldState, ctx = {}) {
    const [t1, t2] = abGetPrimaryTraits(resident);
    const p1 = abTraitProfiles[t1];
    const p2 = abTraitProfiles[t2];
    const stars = Number(resident?.stars ?? ctx.snapshot?.self?.stars ?? 0);
    const invKeys = Array.isArray(resident?.inventory)
      ? resident.inventory
      : (resident?.inventory && typeof resident.inventory === 'object' ? Object.keys(resident.inventory) : []);
    const owned = new Set([
      ...invKeys,
      ...(resident?.ownedFurniture || [])
    ].map((x) => (typeof x === 'string' ? x : x?.id)));

    const items = (Array.isArray(shopItems) ? shopItems : []).map((raw) => {
      if (typeof raw === 'string') {
        const price = worldState?.itemPrices?.[raw] ?? ctx.itemPrices?.[raw] ?? 2;
        return { id: raw, price, name: abLabelFor(raw, this.nameLookup), tags: [] };
      }
      return {
        id: String(raw.id || raw.item_id || ''),
        price: Number(raw.price ?? raw.cost ?? 2),
        name: raw.name || abLabelFor(raw.id || raw.item_id, this.nameLookup),
        tags: Array.isArray(raw.tags) ? raw.tags : [],
        preferredTraits: Array.isArray(raw.preferredTraits) ? raw.preferredTraits : [],
        isGift: Boolean(raw.isGift || raw.category === 'gift' || raw.category === 'trinket')
      };
    }).filter((it) => it.id && stars >= it.price);

    if (items.length === 0) {
      return {
        shouldBuy: false,
        itemId: null,
        reason: '星星还不够买今日货架上的东西',
        line: '今天先攒着星星吧，等星星罐再满一点再来淘宝贝～',
        influencedBySuggestion: false,
        asGiftFor: null
      };
    }

    const suggestion = ctx.suggestion || resident?.playerSuggestion || null;
    const suggestedId = suggestion?.item_id || suggestion?.itemId || suggestion?.item || null;
    const suggestedText = String(suggestion?.text || '');

    // 检查是否有好朋友/挚友（热心/浪漫性格常会顺手挑小礼物送朋友）
    const closeFriends = (ctx.snapshot?.nearby_residents || []).filter((r) => getRelationTierIndex(r.relation) >= 2);
    const giftFriend = closeFriends[0] || null;

    let best = null;
    for (const item of items) {
      let score = 0.25;
      const reasons = [];
      let influencedBySuggestion = false;
      let asGiftFor = null;

      if (p1.prefItems.includes(item.id) || p1.prefFurniture.includes(item.id) || item.preferredTraits.includes(t1)) {
        score += 0.55;
        reasons.push(`非常合她「${t1}」的口味`);
      }
      if (p2.prefItems.includes(item.id) || p2.prefFurniture.includes(item.id) || item.preferredTraits.includes(t2)) {
        score += 0.38;
        reasons.push(`呼应她「${t2}」的偏好`);
      }
      if (owned.has(item.id)) {
        score -= 0.4;
      } else {
        score += 0.12;
      }

      // 玩家建议只提供软加权 (+0.35)，绝不强行覆盖她的自主偏好
      if (suggestedId === item.id || (suggestedText && item.name && suggestedText.includes(item.name))) {
        score += 0.35;
        influencedBySuggestion = true;
        reasons.push('记着你刚才的推荐');
      }

      // 为好朋友挑选礼物的惊喜动机
      if (giftFriend && (item.isGift || ['teacup_blue', 'whale_carving', 'star_brooch', 'feather_bookmark', 'shell_chime', 'scarf_knit'].includes(item.id))) {
        const friendBonus = (t1 === '热心' || t2 === '热心') ? 0.42 : 0.22;
        score += friendBonus;
        asGiftFor = giftFriend.id;
        reasons.push(`想送给好朋友${giftFriend.name}`);
      }

      // 轻微确定性趣味扰动，带来"意料之外又在情理之中"的惊喜
      score += ((abHash(`${resident.id}:${item.id}:${worldState?.time?.day || 1}`) % 17) / 100);

      if (!best || score > best.score) {
        best = { item, score, reasons, influencedBySuggestion, asGiftFor };
      }
    }

    if (!best || best.score < 0.42) {
      return {
        shouldBuy: false,
        itemId: null,
        reason: '今天货架上没有特别心动的东西',
        line: '在小摊前转了两圈，还是想把星星留给下一次更心动的小物～',
        influencedBySuggestion: false,
        asGiftFor: null
      };
    }

    let line;
    if (best.asGiftFor && giftFriend) {
      line = `在小摊看到${best.item.name}，一眼就觉得超适合${giftFriend.name}，偷偷用星星买下来啦！`;
    } else if (best.influencedBySuggestion) {
      line = `听你提过以后我也越看越顺眼，就把${best.item.name}用星星带回家啦！`;
    } else {
      line = `逛小摊时一眼相中了${best.item.name}，自己花星星抱回来啦，你看看喜不喜欢～`;
    }

    return {
      shouldBuy: true,
      itemId: best.item.id,
      price: best.item.price,
      score: Number(best.score.toFixed(2)),
      reason: best.reasons.join('，') || '合眼缘',
      line: abTrimText(line, 60).text,
      influencedBySuggestion: best.influencedBySuggestion,
      asGiftFor: best.asGiftFor
    };
  }

  // 5. 家具布置评价：优先复用 LineCache，否则按双性格喜好点评
  evaluateFurniture(resident, furniture, ctx = {}) {
    const [t1, t2] = abGetPrimaryTraits(resident);
    const p1 = abTraitProfiles[t1];
    const p2 = abTraitProfiles[t2];
    const kind = typeof furniture === 'string' ? furniture : (furniture?.kind || furniture?.id || 'furniture');
    const fid = typeof furniture === 'object' ? furniture?.id : null;
    const label = (typeof furniture === 'object' && furniture?.name) || abLabelFor(kind, this.nameLookup);

    if (this.lineCache) {
      const hit = this.lineCache.recallMatching(resident.id, [
        fid ? `furniture:${fid}` : null,
        `furniture:${kind}`
      ].filter(Boolean));
      if (hit) {
        return { score: 0.9, affinity: 'cached', emote: '开心', text: abTrimText(hit.text, 60).text, source: 'line_cache' };
      }
    }

    const furnFavTraits = (typeof furniture === 'object' && Array.isArray(furniture?.favTraits)) ? furniture.favTraits : [];
    const match1 = furnFavTraits.includes(t1) || p1.prefFurniture.includes(kind) || p1.prefItems.includes(kind);
    const match2 = furnFavTraits.includes(t2) || p2.prefFurniture.includes(kind) || p2.prefItems.includes(kind);

    if (match1) {
      return {
        score: 0.95,
        affinity: 'love',
        emote: '爱心',
        text: abTrimText(`哇，是${label}！${p1.critiqueHigh}`, 60).text,
        source: 'trait_rule'
      };
    }
    if (match2) {
      return {
        score: 0.82,
        affinity: 'like',
        emote: '开心',
        text: abTrimText(`${label}摆在这里真舒服～${p2.critiqueHigh}`, 60).text,
        source: 'trait_rule'
      };
    }
    return {
      score: 0.62,
      affinity: 'warm_neutral',
      emote: '开心',
      text: abTrimText(`新添了${label}呀，${p1.critiqueMid}`, 60).text,
      source: 'trait_rule'
    };
  }

  // 6. 居民 ↔ 居民 4 级关系相遇互动（认识 -> 熟悉 -> 好朋友 -> 挚友）
  meet(residentA, residentB, ctx = {}) {
    const nameA = residentA?.name || residentA?.id || '小居民A';
    const nameB = residentB?.name || residentB?.id || '小居民B';
    const [tA] = abGetPrimaryTraits(residentA);
    const [tB] = abGetPrimaryTraits(residentB);
    const tier = getRelationTierIndex(ctx.relation ?? ctx.relationScore ?? '认识');
    const levelDef = RELATION_LEVELS[tier];
    const seed = this._seed(residentA, `meet:${residentB?.id}:${tier}`);
    const activity = abPick(levelDef.activities, seed) || levelDef.activities[0];
    const weather = ctx.weather || ctx.snapshot?.time?.weather || 'sunny';
    const daylight = ctx.daylight || ctx.snapshot?.time?.daylight || 'afternoon';

    let lines = [];
    let giftExchanged = null;
    let relationDelta = 4;

    if (tier === 0) {
      // 认识：打招呼、擦肩轻跳、气泡表情闲聊
      lines = [
        { speaker: residentA.id, name: nameA, emote: '开心', text: `${nameB}你好呀！今天岛上的风好舒服呢。` },
        { speaker: residentB.id, name: nameB, emote: '害羞', text: `呀，${nameA}！刚巧在这儿碰见你，下次一起喝杯茶吧～` }
      ];
      relationDelta = 5;
    } else if (tier === 1) {
      // 熟悉：并排坐、一起喝茶、结伴散步、分享零食
      const treat = tA === '贪吃' || tB === '贪吃' ? '刚烤好的小饼干' : '温热的洋甘菊茶';
      lines = [
        { speaker: residentA.id, name: nameA, emote: '音符', text: `${nameB}，要不要一起${activity}？我正好带了${treat}！` },
        { speaker: residentB.id, name: nameB, emote: '开心', text: `太巧啦，我正想找人聊会儿天呢，和你待在一起最放松了～` },
        { speaker: residentA.id, name: nameA, emote: '开心', text: `嘿嘿，那我们慢慢坐，不着急走。` }
      ];
      relationDelta = 6;
    } else if (tier === 2) {
      // 好朋友：串门、互送礼物、一起浇花
      const spareItem = (residentA?.inventory || []).find((x) => typeof x === 'string' && x.length > 0) || null;
      if (activity === '互送礼物' && spareItem) {
        const giftLabel = abLabelFor(spareItem, this.nameLookup);
        giftExchanged = { from: residentA.id, to: residentB.id, item_id: spareItem };
        lines = [
          { speaker: residentA.id, name: nameA, emote: '爱心', text: `${nameB}，这个${giftLabel}我一看到就想到你，送给你！` },
          { speaker: residentB.id, name: nameB, emote: '开心', text: `哇真的吗！太贴心了吧，我要好好摆在我的礼物架上～` }
        ];
      } else {
        lines = [
          { speaker: residentA.id, name: nameA, emote: '开心', text: `${nameB}！今天来${activity === '串门' ? '你小屋坐坐' : activity}好不好？` },
          { speaker: residentB.id, name: nameB, emote: '爱心', text: `欢迎欢迎！门一直为你留着缝呢，快进来暖和一下～` },
          { speaker: residentA.id, name: nameA, emote: '音符', text: `每次来你这儿都觉得像拆小盲盒一样开心！` }
        ];
      }
      relationDelta = 7;
    } else {
      // 挚友：一起看星星或彩虹、小拌嘴后和好、睡前道晚安
      if (activity === '小拌嘴后和好') {
        lines = [
          { speaker: residentA.id, name: nameA, emote: '生气', text: `哼，刚才明明说好留一块莓果挞给我的，你差点忘啦！` },
          { speaker: residentB.id, name: nameB, emote: '害羞', text: `对不起嘛～我早就藏了更大的一块在盘子后面，分你一大半！` },
          { speaker: residentA.id, name: nameA, emote: '爱心', text: `……那原谅你啦！果然还是你最懂我，嘿嘿。` }
        ];
      } else {
        const skyObj = weather === 'rainbow' ? '彩虹' : (daylight === 'night' ? '星星' : '天边的云');
        lines = [
          { speaker: residentA.id, name: nameA, emote: '爱心', text: `${nameB}，靠过来一点，我们一起看今晚的${skyObj}吧。` },
          { speaker: residentB.id, name: nameB, emote: '音符', text: `嗯，有你在身边的时候，什么话都不用说也觉得特别安心。` },
          { speaker: residentA.id, name: nameA, emote: '开心', text: `明天也要一起在小岛上慢慢长大哦，晚安～` }
        ];
      }
      relationDelta = 8;
    }

    const actions = [
      { type: 'say', text: abTrimText(lines[0].text, 60).text, emote: lines[0].emote }
    ];
    if (giftExchanged) {
      actions.push({ type: 'gift', item_id: giftExchanged.item_id, to: residentB.id });
    } else if (tier >= 2 && activity === '串门') {
      actions.push({ type: 'visit', resident_id: residentB.id });
    }

    return {
      relationLevel: levelDef.name,
      tier,
      unlockedActivity: activity,
      lines,
      giftExchanged,
      relationDelta,
      actions
    };
  }

  // 7. 夜晚日记：汇总当天 P1 + 部分 P2 日志与记忆回调，写出 ≤ 300 字的温暖手账
  writeDiary(resident, dayLog = [], ctx = {}) {
    const [t1, t2] = abGetPrimaryTraits(resident);
    const p1 = abTraitProfiles[t1];
    const logs = Array.isArray(dayLog) ? dayLog : [];
    const snap = ctx.snapshot || null;
    const day = Number(snap?.time?.day ?? ctx.day ?? 1);
    const weather = snap?.time?.weather || logs.find((e) => e.type === 'weather_changed')?.data?.weather || 'sunny';
    const weatherCn = abWeatherCnMap[weather] || weather;

    const pieces = [`第 ${day} 天 · ${weatherCn}。`];

    const findEv = (type) => logs.find((e) => e && e.type === type);
    const focusEv = findEv('focus_ended');
    const boughtEv = findEv('purchased');
    const giftEv = findEv('gift_received');
    const fedEv = findEv('fed');
    const rainbowEv = findEv('rainbow');
    const meteorEv = findEv('meteor_shower');
    const relEv = findEv('relation_up');
    const socialEv = findEv('sat_together') || findEv('visited') || findEv('met') || findEv('gift_exchanged');
    const furnEv = logs.find((e) => e && e.type === 'used_furniture');

    if (focusEv) {
      const mins = focusEv.data?.elapsed_min || focusEv.data?.planned_min || 25;
      pieces.push(`今天安静地坐在小书桌陪你专注了 ${mins} 分钟，看着星星落进罐子里好有成就感。`);
    }
    if (boughtEv) {
      const itemLabel = abLabelFor(boughtEv.data?.item || boughtEv.data?.item_id, this.nameLookup) || '一件心仪小物';
      pieces.push(`逛小摊时凭直觉买下了${itemLabel}，摆在小屋里越看越开心。`);
    }
    if (giftEv) {
      const itemLabel = abLabelFor(giftEv.data?.item || giftEv.data?.item_id, this.nameLookup) || '一份礼物';
      pieces.push(`收到了你送的${itemLabel}，被惦记着的感觉暖洋洋的。`);
    } else if (fedEv) {
      const foodLabel = abLabelFor(fedEv.data?.item || fedEv.data?.item_id, this.nameLookup) || '点心';
      pieces.push(`吃到了你投喂的${foodLabel}，嘴角一直忍不住翘起来。`);
    }
    if (rainbowEv) pieces.push('雨后竟然看见了一整道彩虹，赶紧把这份好运记下来！');
    if (meteorEv) pieces.push('夜空飘过好多流星，偷偷替小岛和你都许了愿。');
    if (relEv) {
      pieces.push(`${relEv.text}，岛上的牵绊又多了一点点。`);
    } else if (socialEv) {
      pieces.push(`${socialEv.text}，和朋友待着的时间总是过得特别快。`);
    }
    if (pieces.length <= 2 && furnEv) {
      pieces.push(`慢悠悠地${furnEv.text.replace(/^她/, '')}，平凡的一天也很可爱。`);
    }
    if (pieces.length <= 1) {
      const cb = this._buildMemoryCallback(resident, snap, ctx);
      pieces.push(cb || '今天没有发生什么大事，只是晒着太阳、听着风声，也觉得非常幸福。');
    }

    pieces.push(p1.diarySignoff);
    const diaryText = abTrimText(pieces.join(''), 300).text;
    const moodNum = Number(resident?.mood ?? snap?.self?.mood ?? 0.72);
    const moodLabel = moodNum >= 0.78 ? '开心' : (moodNum >= 0.55 ? '暖暖的' : (moodNum >= 0.35 ? '平静' : '有点困'));

    const actions = [{ type: 'write_diary', text: diaryText, mood: moodLabel }];
    const rememberedLines = [];
    if (boughtEv) {
      const itemId = boughtEv.data?.item || boughtEv.data?.item_id;
      const itemLabel = abLabelFor(itemId, this.nameLookup);
      if (itemId && itemLabel) {
        const memLine = {
          type: 'remember_line',
          key: `furniture:${itemId}`,
          text: `这件${itemLabel}是我第 ${day} 天自己挑回来的宝贝呢。`
        };
        actions.push(memLine);
        rememberedLines.push(memLine);
      }
    } else if (t2 && !this.lineCache?.recall(resident.id, 'catchphrase', { markUsed: false })) {
      const catchLine = {
        type: 'remember_line',
        key: 'catchphrase',
        text: abPick(abTraitProfiles[t2].chatLines, this._seed(resident, 'diary_catch'))
      };
      if (catchLine.text) {
        actions.push(catchLine);
        rememberedLines.push(catchLine);
      }
    }

    return {
      text: diaryText,
      mood: moodLabel,
      rememberedLines,
      actions
    };
  }
};

// ============================================================================
// 7. 公共文本解析工具：Hermes JSON 动作提取 + MaiBot chat_bridge [动作:...] 解析
// ============================================================================

export function extractActionsFromLLMText(rawText) {
  const text = String(rawText ?? '').trim();
  if (!text) return { ok: false, actions: [], rawText: text, parseError: 'empty_response' };

  const normalizeParsed = (parsed) => {
    if (Array.isArray(parsed)) return parsed.filter((x) => x && typeof x === 'object');
    if (parsed && typeof parsed === 'object') {
      if (Array.isArray(parsed.actions)) return parsed.actions.filter((x) => x && typeof x === 'object');
      if (typeof parsed.type === 'string' || typeof parsed.action === 'string') return [parsed];
    }
    return null;
  };

  const tryParse = (candidate) => {
    try {
      const cleaned = candidate.replace(/,\s*([}\]])/g, '$1');
      const parsed = JSON.parse(cleaned);
      return normalizeParsed(parsed);
    } catch (_) {
      return null;
    }
  };

  // 1) 直接解析全文
  let actions = tryParse(text);
  if (actions) return { ok: true, actions, rawText: text };

  // 2) 解析 Markdown 代码块 ```json ... ``` 或 ``` ... ```
  const fenceRegex = /```(?:json)?\s*([\s\S]*?)```/gi;
  let match;
  while ((match = fenceRegex.exec(text)) !== null) {
    actions = tryParse(match[1].trim());
    if (actions) return { ok: true, actions, rawText: text };
  }

  // 3) 括号平衡扫描：提取正文中首个完整 JSON 数组或对象
  for (let start = 0; start < text.length; start++) {
    const ch = text[start];
    if (ch !== '[' && ch !== '{') continue;
    const closeCh = ch === '[' ? ']' : '}';
    let depth = 0;
    let inStr = false;
    let esc = false;
    for (let i = start; i < text.length; i++) {
      const c = text[i];
      if (inStr) {
        if (esc) esc = false;
        else if (c === '\\') esc = true;
        else if (c === '"') inStr = false;
      } else {
        if (c === '"') inStr = true;
        else if (c === ch) depth += 1;
        else if (c === closeCh) {
          depth -= 1;
          if (depth === 0) {
            actions = tryParse(text.slice(start, i + 1));
            if (actions) return { ok: true, actions, rawText: text };
            break;
          }
        }
      }
    }
  }

  return { ok: false, actions: [], rawText: text, parseError: 'json_extract_failed' };
}

// MaiBot chat_bridge 临时方案解析器：从回复文本里提取 [动作:...] 标记与自然对话正文
export function parseChatBridgeReply(rawText, options = {}) {
  const input = String(rawText ?? '');
  const actions = [];
  const tagRegex = /\[动作[:：]\s*([^\]]+)\]/g;
  let m;

  while ((m = tagRegex.exec(input)) !== null) {
    const body = m[1].trim();
    if (!body) continue;

    // 情况 A：[动作:{"type":"buy","item_id":"teacup_blue"}]
    if (body.startsWith('{')) {
      try {
        const obj = JSON.parse(body);
        if (obj && typeof obj === 'object') {
          actions.push(obj);
          continue;
        }
      } catch (_) { /* 继续尝试空格分词解析 */ }
    }

    const parts = body.split(/\s+/);
    const cmd = (parts[0] || '').toLowerCase();
    const rest = parts.slice(1);

    if (cmd === 'emote' || cmd === '表情') {
      const em = abNormalizeEmote(rest[0]);
      if (em) actions.push({ type: 'emote', emote: em });
    } else if (cmd === 'go_to' || cmd === 'goto' || cmd === '前往' || cmd === '去') {
      if (rest[0]) actions.push({ type: 'go_to', target: rest[0] });
    } else if (cmd === 'use' || cmd === '使用') {
      if (rest[0] && rest[1]) actions.push({ type: 'use', furniture_id: rest[0], action: rest[1] });
    } else if (cmd === 'buy' || cmd === '购买' || cmd === '买') {
      if (rest[0]) actions.push({ type: 'buy', item_id: rest[0] });
    } else if (cmd === 'gift' || cmd === '送礼') {
      if (rest[0] && rest[1]) actions.push({ type: 'gift', item_id: rest[0], to: rest[1] });
    } else if (cmd === 'visit' || cmd === '串门') {
      if (rest[0]) actions.push({ type: 'visit', resident_id: rest[0] });
    } else if (cmd === 'remember_line' || cmd === '记住台词') {
      if (rest[0] && rest.length >= 2) {
        actions.push({ type: 'remember_line', key: rest[0], text: rest.slice(1).join(' ') });
      }
    } else if (cmd === 'ignore' || cmd === '忽略' || cmd === '安静') {
      actions.push({ type: 'ignore' });
    } else if (cmd === 'write_diary' || cmd === '写日记') {
      const mood = rest[0] || '平静';
      const diaryBody = rest.slice(1).join(' ');
      if (diaryBody) actions.push({ type: 'write_diary', mood, text: diaryBody });
    }
  }

  const cleanText = input.replace(tagRegex, '').replace(/\s+/g, ' ').trim();
  const hasIgnore = actions.some((a) => a.type === 'ignore');
  const hasDiary = actions.some((a) => a.type === 'write_diary');

  if (cleanText && !hasIgnore) {
    if (options.task === 'diary' && !hasDiary) {
      actions.unshift({ type: 'write_diary', text: abTrimText(cleanText, 300).text, mood: options.defaultMood || '平静' });
    } else if (options.task !== 'diary') {
      actions.push({ type: 'say', text: abTrimText(cleanText, 60).text });
    }
  }

  return { actions, cleanText, rawText: input };
}

// ============================================================================
// 8. MaiBotBrain：严格对齐 MaiBotHostClient.cs & DesktopPetConnection.cs 协议
// ============================================================================

function abNormalizeHttpBaseUrl(address) {
  const raw = String(address || '').trim();
  let url;
  try {
    url = new URL(raw);
  } catch (_) {
    throw new Error('请输入有效的 WebUI 地址，例如 http://127.0.0.1:8001');
  }
  if ((url.protocol !== 'http:' && url.protocol !== 'https:') || !url.host || url.username || url.password || url.search || url.hash) {
    throw new Error('请输入有效的 WebUI 地址，例如 http://127.0.0.1:8001');
  }
  return url.href.replace(/\/+$/, '') + '/';
}

function abBuildWsUrl(baseUrl, relPath) {
  const httpUrl = new URL(relPath, baseUrl);
  httpUrl.protocol = httpUrl.protocol === 'https:' ? 'wss:' : 'ws:';
  return httpUrl.href;
}

export const MaiBotBrain = class MaiBotBrain {
  constructor(config = {}) {
    this.baseUrl = config.baseUrl ? abNormalizeHttpBaseUrl(config.baseUrl) : null;
    this.password = config.password || '';
    this.token = config.token || '';
    this.botId = config.botId || '';
    this.clientId = config.clientId && abIsUuid32(config.clientId) ? config.clientId : abUuid32();
    // 'auto' | 'valley_ext' | 'chat_bridge'
    this.protocolMode = config.protocolMode || 'auto';
    this.handshakeTimeoutMs = config.handshakeTimeoutMs || 15000;
    this.requestTimeoutMs = config.requestTimeoutMs || 18000;
    // 1..30s 指数退避，测试时可通过 backoffUnitMs 缩短单位毫秒数
    this.backoffUnitMs = config.backoffUnitMs || 1000;
    this.heartbeatUnitMs = config.heartbeatUnitMs || 1000;
    this.waitForPreviousSession = Boolean(config.waitForPreviousSession);
    this.fetchImpl = config.fetch || (typeof globalThis.fetch === 'function' ? globalThis.fetch.bind(globalThis) : null);
    this.WebSocketImpl = config.WebSocket || (typeof globalThis.WebSocket === 'function' ? globalThis.WebSocket : null);

    // 回调钩子：游戏主循环可监听状态切换、桌宠指令与推送动作
    this.onStateChange = typeof config.onStateChange === 'function' ? config.onStateChange : null;
    this.onCommand = typeof config.onCommand === 'function' ? config.onCommand : null;
    this.onActions = typeof config.onActions === 'function' ? config.onActions : null;

    this.state = CONNECTION_STATES.CONNECTING;
    this.stateDetail = '尚未连接';
    this.connectionId = null;
    this.heartbeatInterval = 15;
    this.heartbeatTimeout = 45;
    this.lastRawReply = null;

    this._cookies = new Map(); // Node 环境下维护 maibot_host_session_* cookie
    this._socket = null;
    this._connected = false;
    this._stopped = true;
    this._retrySec = 1;
    this._connectStartedAt = 0;
    this._lastPongAt = 0;
    this._heartbeatTimer = null;
    this._reconnectTimer = null;
    this._handshakeTimer = null;
    this._stage = 'idle'; // 'idle' | 'await_hello' | 'await_ready' | 'session'
    this._pendingReplyResolvers = []; // { requestId?, kind, resolve, reject, timer }
    this._readyWaiters = [];
  }

  _setState(state, detail) {
    this.state = state;
    this.stateDetail = detail || CONNECTION_STATE_LABELS[state] || state;
    if (this.onStateChange) {
      try { this.onStateChange(this.state, this.stateDetail); } catch (_) {}
    }
  }

  getStatus() {
    return {
      backend: 'maibot',
      state: this.state,
      label: CONNECTION_STATE_LABELS[this.state] || this.state,
      detail: this.stateDetail,
      connectionId: this.connectionId,
      botId: this.botId,
      protocolMode: this.protocolMode
    };
  }

  _getRemoteBasePath() {
    if (!abIsUuid32(this.botId)) {
      throw new Error('Bot ID 必须是 32 位无连字符 UUID');
    }
    if (!abIsUuid32(this.clientId)) {
      throw new Error('桌宠客户端 ID 必须是 32 位无连字符 UUID');
    }
    return `api/host/bots/${this.botId}/proxy/api/webui/desktop-pet/remote`;
  }

  _captureSetCookies(response) {
    if (!response?.headers) return;
    let rawCookies = [];
    if (typeof response.headers.getSetCookie === 'function') {
      rawCookies = response.headers.getSetCookie();
    } else {
      const single = response.headers.get('set-cookie');
      if (single) rawCookies = [single];
    }
    for (const line of rawCookies) {
      const firstPart = String(line).split(';')[0];
      const eq = firstPart.indexOf('=');
      if (eq > 0) {
        const name = firstPart.slice(0, eq).trim();
        const val = firstPart.slice(eq + 1).trim();
        if (name) this._cookies.set(name, val);
      }
    }
  }

  getSessionCookie() {
    for (const [name, value] of this._cookies.entries()) {
      if (name.startsWith('maibot_host_session_')) return { name, value };
    }
    return null;
  }

  restoreSessionCookie(cookie) {
    if (!cookie || typeof cookie.name !== 'string' || !cookie.name.startsWith('maibot_host_session_') || !cookie.value) {
      return false;
    }
    this._cookies.set(cookie.name, String(cookie.value));
    return true;
  }

  _buildCookieHeader() {
    if (this._cookies.size === 0) return null;
    const pairs = [];
    for (const [k, v] of this._cookies.entries()) pairs.push(`${k}=${v}`);
    return pairs.join('; ');
  }

  async _httpRequest(method, relPath, payload, connectionId, signal) {
    if (!this.baseUrl) throw new Error('未配置 MaiBot WebUI 地址');
    if (!this.fetchImpl) throw new Error('当前环境缺少 fetch API');

    const url = new URL(relPath, this.baseUrl).href;
    const headers = {};
    if (payload !== null && payload !== undefined) {
      headers['Content-Type'] = 'application/json';
    }
    if (connectionId) {
      headers['X-Desktop-Pet-Connection'] = connectionId;
    }
    if (this.token) {
      headers['Authorization'] = `Bearer ${this.token}`;
    }
    const cookieHeader = this._buildCookieHeader();
    if (cookieHeader) {
      headers['Cookie'] = cookieHeader;
    }

    const resp = await this.fetchImpl(url, {
      method,
      headers,
      credentials: 'include',
      body: payload !== null && payload !== undefined ? JSON.stringify(payload) : undefined,
      signal
    });

    this._captureSetCookies(resp);

    if (resp.status === 401) {
      this._setState(CONNECTION_STATES.LOGIN_REQUIRED, 'WebUI 会话已过期，请重新登录');
      const err = new Error('WebUI 会话已过期，请重新登录');
      err.code = 'UNAUTHORIZED';
      throw err;
    }

    if (!resp.ok) {
      let detail = `MaiBot 返回 HTTP ${resp.status}`;
      try {
        const ct = resp.headers?.get('content-type') || '';
        if (ct.includes('application/json')) {
          const errObj = await resp.json();
          if (errObj && typeof errObj.detail === 'string' && errObj.detail.length > 0) {
            detail = errObj.detail;
          }
        }
      } catch (_) {}
      const err = new Error(detail);
      err.status = resp.status;
      throw err;
    }

    const data = await resp.json();
    if (!data || typeof data !== 'object' || Array.isArray(data)) {
      throw new Error('MaiBot 返回了无效的响应');
    }
    return data;
  }

  // 对齐 MaiBotHostClient.LoginAsync：auth/check -> auth/verify -> api/host/bots
  async login(password = this.password, signal) {
    let check = await this._httpRequest('GET', 'api/webui/auth/check', null, null, signal);
    if (check.authenticated !== true) {
      const pwd = String(password || '').trim();
      if (!pwd) {
        this._setState(CONNECTION_STATES.LOGIN_REQUIRED, '请输入 MaiBot WebUI 密码');
        throw new Error('请输入 MaiBot WebUI 密码');
      }
      check = await this._httpRequest('POST', 'api/webui/auth/verify', { token: pwd }, null, signal);
      if (check.valid !== true) {
        this._setState(CONNECTION_STATES.LOGIN_REQUIRED, 'WebUI 密码无效');
        throw new Error('WebUI 密码无效');
      }
      if (typeof check.token === 'string' && check.token) {
        this.token = check.token;
      }
    }
    if (check.requires_custom_token === true) {
      this._setState(CONNECTION_STATES.LOGIN_REQUIRED, '请先在 MaiBot WebUI 完成首次设置');
      throw new Error('请先在 MaiBot WebUI 完成首次设置');
    }

    const botsRes = await this._httpRequest('GET', 'api/host/bots', null, null, signal);
    const rows = Array.isArray(botsRes.bots) ? botsRes.bots : [];
    const bots = [];
    for (const row of rows) {
      const id = String(row?.bot_id || '');
      if (!abIsUuid32(id)) {
        throw new Error('宿主返回了无效的 Bot ID');
      }
      bots.push({
        id,
        bot_id: id,
        name: String(row?.name || ''),
        status: String(row?.status || '')
      });
    }
    if (!this.botId && bots.length > 0) {
      this.botId = bots[0].id;
    }
    return bots;
  }

  async listBots(signal) {
    const botsRes = await this._httpRequest('GET', 'api/host/bots', null, null, signal);
    const rows = Array.isArray(botsRes.bots) ? botsRes.bots : [];
    return rows.map((row) => {
      const id = String(row?.bot_id || '');
      if (!abIsUuid32(id)) throw new Error('宿主返回了无效的 Bot ID');
      return { id, bot_id: id, name: String(row?.name || ''), status: String(row?.status || '') };
    });
  }

  connect() {
    if (!this.baseUrl) throw new Error('未配置 MaiBot WebUI 地址');
    if (!this.WebSocketImpl) throw new Error('当前环境缺少 WebSocket API');
    this._getRemoteBasePath(); // 提前校验 botId 和 clientId

    this._stopped = false;
    this._retrySec = 1;
    this._connectStartedAt = Date.now();
    this._openSocket();
    return this.waitUntilReady(this.handshakeTimeoutMs);
  }

  waitUntilReady(timeoutMs = this.handshakeTimeoutMs) {
    if (this.state === CONNECTION_STATES.READY && this._connected) {
      return Promise.resolve(this.getStatus());
    }
    if (this.state === CONNECTION_STATES.LOGIN_REQUIRED || this.state === CONNECTION_STATES.REJECTED) {
      return Promise.reject(new Error(this.stateDetail));
    }
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => {
        this._readyWaiters = this._readyWaiters.filter((w) => w.resolve !== resolve);
        reject(new Error('等待 MaiBot 握手超时'));
      }, timeoutMs);
      this._readyWaiters.push({ resolve, reject, timer });
    });
  }

  _flushReadyWaiters(err) {
    const waiters = this._readyWaiters.splice(0, this._readyWaiters.length);
    for (const w of waiters) {
      clearTimeout(w.timer);
      if (err) w.reject(err);
      else w.resolve(this.getStatus());
    }
  }

  _clearTimers() {
    if (this._heartbeatTimer) { clearInterval(this._heartbeatTimer); this._heartbeatTimer = null; }
    if (this._reconnectTimer) { clearTimeout(this._reconnectTimer); this._reconnectTimer = null; }
    if (this._handshakeTimer) { clearTimeout(this._handshakeTimer); this._handshakeTimer = null; }
  }

  disconnect() {
    this._stopped = true;
    this._connected = false;
    this._stage = 'idle';
    this.connectionId = null;
    this._clearTimers();
    this._rejectAllPending(new Error('MaiBot 连接已手动关闭'));
    this._flushReadyWaiters(new Error('MaiBot 连接已手动关闭'));
    if (this._socket) {
      const ws = this._socket;
      this._socket = null;
      try { ws.close(1000, 'client_disconnect'); } catch (_) {}
    }
  }

  _openSocket() {
    if (this._stopped) return;
    this._clearTimers();
    this._connected = false;
    this.connectionId = null;
    this._stage = 'await_hello';
    this._setState(CONNECTION_STATES.CONNECTING, '正在连接 MaiBot');

    const wsUrl = abBuildWsUrl(this.baseUrl, `${this._getRemoteBasePath()}/ws`);
    const cookieHeader = this._buildCookieHeader();
    let ws;
    if (cookieHeader && typeof globalThis.window === 'undefined') {
      try {
        ws = new this.WebSocketImpl(wsUrl, { headers: { Cookie: cookieHeader } });
      } catch (_) {
        ws = new this.WebSocketImpl(wsUrl);
      }
    } else {
      ws = new this.WebSocketImpl(wsUrl);
    }
    this._socket = ws;

    this._handshakeTimer = setTimeout(() => {
      if (this._stage !== 'session' && this._socket === ws) {
        try { ws.close(4000, 'handshake_timeout'); } catch (_) {}
        this._handleDisconnect('连接超时', true);
      }
    }, this.handshakeTimeoutMs);

    ws.onopen = () => {
      if (this._socket !== ws) return;
      // 严格匹配 DesktopPetConnection.cs: version: 1, client_id: 32-hex, capabilities: { screen_read: false }
      this._sendWs({
        type: 'hello',
        version: 1,
        client_id: this.clientId,
        capabilities: { screen_read: false }
      });
    };

    ws.onmessage = (ev) => {
      if (this._socket !== ws) return;
      this._handleWsMessage(typeof ev.data === 'string' ? ev.data : String(ev.data || ''));
    };

    ws.onerror = () => {
      // onclose 会紧随触发，这里仅确保不抛出未捕获错误
    };

    ws.onclose = (ev) => {
      if (this._socket !== ws) return;
      this._socket = null;
      this._connected = false;
      this._clearTimers();
      if (this._stopped) return;

      const code = Number(ev?.code || 1006);
      const reason = String(ev?.reason || '');
      if (code === 4001) {
        this._setState(CONNECTION_STATES.LOGIN_REQUIRED, 'WebUI 会话已过期，请重新登录');
        this._stopped = true;
        this._rejectAllPending(new Error(this.stateDetail));
        this._flushReadyWaiters(new Error(this.stateDetail));
        return;
      }
      if (code === 1008) {
        const msg = reason || 'MaiBot 拒绝了桌宠连接';
        const allowWait = this.waitForPreviousSession &&
          msg === '已有桌宠连接，请先关闭原客户端' &&
          (Date.now() - this._connectStartedAt) < 8000;
        if (!allowWait) {
          this._setState(CONNECTION_STATES.REJECTED, msg);
          this._stopped = true;
          this._rejectAllPending(new Error(msg));
          this._flushReadyWaiters(new Error(msg));
          return;
        }
      }
      this._handleDisconnect(reason || '连接已关闭', true);
    };
  }

  _handleDisconnect(reason, shouldReconnect) {
    this._connected = false;
    this.connectionId = null;
    this._stage = 'idle';
    this._clearTimers();
    this._rejectAllPending(new Error(reason));

    if (!shouldReconnect || this._stopped) return;
    const waitSec = this._retrySec;
    this._setState(CONNECTION_STATES.RECONNECTING, `${reason} · ${waitSec} 秒后重连`);
    this._retrySec = Math.min(30, this._retrySec * 2);
    this._reconnectTimer = setTimeout(() => {
      if (!this._stopped) this._openSocket();
    }, waitSec * this.backoffUnitMs);
  }

  _rejectProtocol(message) {
    const msg = message || 'MaiBot 远端桌宠协议错误';
    this._stopped = true;
    this._connected = false;
    this._clearTimers();
    if (this._socket) {
      const ws = this._socket;
      this._socket = null;
      try { ws.close(1002, 'protocol_error'); } catch (_) {}
    }
    this._setState(CONNECTION_STATES.REJECTED, msg);
    this._rejectAllPending(new Error(msg));
    this._flushReadyWaiters(new Error(msg));
  }

  _sendWs(payload) {
    if (!this._socket || this._socket.readyState !== 1) {
      throw new Error('桌宠 WebSocket 尚未就绪');
    }
    this._socket.send(JSON.stringify(payload));
  }

  _handleWsMessage(raw) {
    let msg;
    try {
      msg = JSON.parse(raw);
    } catch (_) {
      this._rejectProtocol('MaiBot 返回了无效的桌宠消息');
      return;
    }
    if (!msg || typeof msg !== 'object' || Array.isArray(msg)) {
      this._rejectProtocol('MaiBot 返回了无效的桌宠消息');
      return;
    }
    if (msg.type === 'error') {
      this._rejectProtocol(String(msg.error || 'MaiBot 返回协议错误'));
      return;
    }

    // 握手阶段 1：期待服务端 hello
    if (this._stage === 'await_hello') {
      if (msg.type !== 'hello' || Number(msg.version) !== 1) {
        this._rejectProtocol('MaiBot 远端桌宠协议版本不兼容');
        return;
      }
      const connId = String(msg.connection_id || '');
      const interval = Math.floor(Number(msg.heartbeat_interval || 0));
      const timeout = Math.floor(Number(msg.heartbeat_timeout || 0));
      if (connId.length === 0 || connId.length > 128 || interval < 1 || interval > 60 || timeout < interval * 2 || timeout > 300) {
        this._rejectProtocol('MaiBot 返回了无效的连接参数');
        return;
      }
      this.connectionId = connId;
      this.heartbeatInterval = interval;
      this.heartbeatTimeout = timeout;
      this._serverSupportsValleyExt = Boolean(msg.capabilities?.valley_ext);
      this._stage = 'await_ready';
      this._sendWs({ type: 'ready' });
      return;
    }

    // 握手阶段 2：期待服务端 ready
    if (this._stage === 'await_ready') {
      if (msg.type !== 'ready' || Number(msg.version) !== 1) {
        this._rejectProtocol('MaiBot 远端桌宠协议版本不兼容');
        return;
      }
      if (this._handshakeTimer) { clearTimeout(this._handshakeTimer); this._handshakeTimer = null; }
      this._stage = 'session';
      this._connected = true;
      this._retrySec = 1;
      this.waitForPreviousSession = false;
      this._lastPongAt = Date.now();
      this._setState(CONNECTION_STATES.READY, '已连接');
      this._startHeartbeat();
      this._flushReadyWaiters(null);
      return;
    }

    // 正常运行期：pong 与指令分发
    if (msg.type === 'pong') {
      this._lastPongAt = Date.now();
      return;
    }

    const type = String(msg.type || '');
    const id = String(msg.id || '');
    if (!type || id.length === 0 || id.length > 128) {
      this._rejectProtocol('收到不完整的桌宠指令');
      return;
    }

    this._dispatchInboundCommand(msg);
  }

  _startHeartbeat() {
    if (this._heartbeatTimer) clearInterval(this._heartbeatTimer);
    const intervalMs = this.heartbeatInterval * this.heartbeatUnitMs;
    const timeoutMs = this.heartbeatTimeout * this.heartbeatUnitMs;
    this._heartbeatTimer = setInterval(() => {
      if (!this._connected || !this._socket) return;
      if (Date.now() - this._lastPongAt >= timeoutMs) {
        const ws = this._socket;
        this._socket = null;
        try { ws.close(4000, 'heartbeat_timeout'); } catch (_) {}
        this._handleDisconnect('MaiBot 心跳超时', true);
        return;
      }
      try { this._sendWs({ type: 'ping' }); } catch (_) {}
    }, intervalMs);
  }

  _dispatchInboundCommand(cmd) {
    const id = cmd.id;
    const type = cmd.type;
    let ackResult = {};
    let ackError = null;

    switch (type) {
      case 'thinking':
      case 'thinking_caption':
      case 'idle':
      case 'history':
      case 'show':
      case 'skin':
        if (this.onCommand) {
          try { this.onCommand(cmd); } catch (_) {}
        }
        break;

      case 'reply':
      case 'notice': {
        const text = String(cmd.text ?? cmd.content ?? '');
        this.lastRawReply = text;
        if (this.onCommand) {
          try { this.onCommand(cmd); } catch (_) {}
        }
        const resolved = this._resolvePending('reply', cmd.request_id, { type, text, cmd });
        if (!resolved && this.onActions) {
          const parsed = parseChatBridgeReply(text);
          if (parsed.actions.length > 0) {
            try { this.onActions(parsed.actions, { source: 'maibot_push', raw: text }); } catch (_) {}
          }
        }
        break;
      }

      case 'actions': {
        // valley_ext 协议扩展：直接下发结构化动作数组
        const actions = Array.isArray(cmd.actions) ? cmd.actions : [];
        this.lastRawReply = JSON.stringify(cmd);
        const resolved = this._resolvePending('actions', cmd.request_id, { actions, cmd });
        if (!resolved && this.onActions) {
          try { this.onActions(actions, { source: 'maibot_valley_ext', raw: cmd }); } catch (_) {}
        }
        ackResult = { accepted: true, count: actions.length };
        break;
      }

      case 'capture_screen':
        ackError = '网页版不支持截屏（capture_screen）';
        break;

      case 'applications':
        ackError = '网页版不支持读取运行中应用（applications）';
        break;

      default:
        ackError = `不支持的桌宠指令: ${type}`;
        break;
    }

    try {
      if (ackError !== null) {
        this._sendWs({ type: 'ack', id, error: ackError });
      } else {
        this._sendWs({ type: 'ack', id, result: ackResult });
      }
    } catch (_) {}
  }

  _waitForPending(kind, requestId, timeoutMs, signal) {
    return new Promise((resolve, reject) => {
      const cleanup = () => {
        clearTimeout(entry.timer);
        if (signal && entry.onAbort) signal.removeEventListener('abort', entry.onAbort);
        const idx = this._pendingReplyResolvers.indexOf(entry);
        if (idx >= 0) this._pendingReplyResolvers.splice(idx, 1);
      };
      const entry = {
        kind,
        requestId,
        resolve: (val) => { cleanup(); resolve(val); },
        reject: (err) => { cleanup(); reject(err); },
        timer: null,
        onAbort: null
      };
      entry.timer = setTimeout(() => entry.reject(new Error(`等待 MaiBot ${kind} 超时`)), timeoutMs);
      if (signal) {
        if (signal.aborted) {
          entry.reject(new Error('请求已中止'));
          return;
        }
        entry.onAbort = () => entry.reject(new Error('请求已超时中止'));
        signal.addEventListener('abort', entry.onAbort, { once: true });
      }
      this._pendingReplyResolvers.push(entry);
    });
  }

  _resolvePending(kind, requestId, value) {
    let idx = -1;
    if (requestId) {
      idx = this._pendingReplyResolvers.findIndex((p) => p.kind === kind && p.requestId === requestId);
    }
    if (idx < 0) {
      idx = this._pendingReplyResolvers.findIndex((p) => p.kind === kind);
    }
    if (idx < 0) return false;
    const entry = this._pendingReplyResolvers[idx];
    entry.resolve(value);
    return true;
  }

  _rejectAllPending(err) {
    const list = this._pendingReplyResolvers.splice(0, this._pendingReplyResolvers.length);
    for (const p of list) p.reject(err);
  }

  // 对齐 DesktopPetConnection.cs 的基础桌宠上行方法
  notifyClick() {
    if (!this._connected) throw new Error('桌宠连接尚未就绪');
    this._sendWs({ type: 'clicked' });
  }

  requestHistory(cursors = {}) {
    if (!this._connected) throw new Error('桌宠连接尚未就绪');
    const requestId = abUuid32();
    this._sendWs({ type: 'history', request_id: requestId, cursors });
    return requestId;
  }

  async sendChat(text, signal) {
    if (!this._connected || !this.connectionId) {
      throw new Error('桌宠连接尚未就绪');
    }
    const clean = String(text || '').trim();
    if (clean.length === 0 || clean.length > 10000) {
      throw new Error('请输入 1 至 10000 字的消息');
    }
    const requestId = abUuid32();
    const res = await this._httpRequest(
      'POST',
      `${this._getRemoteBasePath()}/chat/${requestId}`,
      { text: clean, images: [] },
      this.connectionId,
      signal
    );
    const messageId = String(res.message_id || '');
    if (res.accepted !== true || !messageId || res.request_id !== requestId) {
      throw new Error('MaiBot 未确认这条消息');
    }
    return { requestId, messageId };
  }

  // valley_ext 独立世界通道消息
  sendWorldSnapshot(snapshot) {
    if (!this._connected) throw new Error('桌宠连接尚未就绪');
    const requestId = abUuid32();
    this._sendWs({ type: 'world_snapshot', request_id: requestId, snapshot });
    return requestId;
  }

  sendWorldEvents(events) {
    if (!this._connected) throw new Error('桌宠连接尚未就绪');
    const requestId = abUuid32();
    this._sendWs({ type: 'world_events', request_id: requestId, events });
    return requestId;
  }

  async _invokeValleyExt(msgType, payload, signal) {
    if (!this._connected) throw new Error('MaiBot 尚未连接');
    const requestId = abUuid32();
    const waitPromise = this._waitForPending('actions', requestId, this.requestTimeoutMs, signal);
    this._sendWs({ type: msgType, request_id: requestId, ...payload });
    const res = await waitPromise;
    return { actions: res.actions, rawReply: this.lastRawReply, mode: 'valley_ext' };
  }

  async _invokeChatBridge(task, snapshot, events, extraText, signal) {
    if (!this._connected) throw new Error('MaiBot 尚未连接');
    const eventLines = (events || []).map((e) => e.text).filter(Boolean).join('；');
    const prefix = `[MaiValley|${task}|${snapshot?.time?.clock || ''}|心情:${Math.round((snapshot?.self?.mood ?? 0.7) * 100)}%]`;
    const parts = [prefix];
    if (snapshot?.player?.focus_session?.active && task !== 'chat') {
      parts.push('（用户正在专注，请保持安静并用 [动作:emote 开心] 回应）');
    }
    if (eventLines) parts.push(`近期见闻：${eventLines}`);
    if (extraText) parts.push(extraText);
    const prompt = parts.join('\n');

    const waitPromise = this._waitForPending('reply', null, this.requestTimeoutMs, signal);
    await this.sendChat(prompt, signal);
    const reply = await waitPromise;
    const parsed = parseChatBridgeReply(reply.text, { task });
    return { actions: parsed.actions, rawReply: reply.text, mode: 'chat_bridge' };
  }

  async requestActions(task, { snapshot, events = [], extraText = '', peer = null, dayLog = null, signal } = {}) {
    if (!this._connected) throw new Error('MaiBot 尚未连接');

    const useValleyExt = this.protocolMode === 'valley_ext' ||
      (this.protocolMode === 'auto' && this._serverSupportsValleyExt);

    if (useValleyExt) {
      if (task === 'plan') {
        return this._invokeValleyExt('plan_request', { snapshot, events, shop_today: snapshot?.shop_today || [] }, signal);
      }
      if (task === 'diary') {
        return this._invokeValleyExt('diary_request', { snapshot, day_log: dayLog || events }, signal);
      }
      if (task === 'encounter') {
        return this._invokeValleyExt('encounter_request', { snapshot, peer, location: snapshot?.self?.location }, signal);
      }
      this.sendWorldSnapshot(snapshot);
      return this._invokeValleyExt('world_events', { snapshot, events }, signal);
    }

    if (events.some((e) => e.type === 'poked')) {
      try { this.notifyClick(); } catch (_) {}
    }
    return this._invokeChatBridge(task, snapshot, events, extraText, signal);
  }

  // 统一 Brain 接口适配
  async planDay(resident, worldState, ctx = {}) {
    return this.requestActions('plan', {
      snapshot: ctx.snapshot,
      events: ctx.events || [],
      extraText: '请规划今天的日程，如想买今日小摊物品可加 [动作:buy 物品id]，并用一句话道早安。',
      signal: ctx.signal
    });
  }

  async onEvent(resident, event, snapshot, ctx = {}) {
    if (event?.type === 'poked' && this._connected) {
      try { this.notifyClick(); } catch (_) {}
    }
    const events = Array.isArray(ctx.events) ? ctx.events : (event ? [event] : []);
    const extra = event?.type === 'chat' ? String(event.data?.text || '') : (event?.text || '');
    return this.requestActions(event?.type === 'chat' ? 'chat' : 'event', {
      snapshot,
      events,
      extraText: extra,
      signal: ctx.signal
    });
  }

  async say(resident, ctx = {}) {
    return this.requestActions('say', {
      snapshot: ctx.snapshot,
      events: ctx.events || [],
      extraText: ctx.prompt || '请用一句话和看护者打个招呼（不超过60字）。',
      signal: ctx.signal
    });
  }

  async meet(residentA, residentB, ctx = {}) {
    return this.requestActions('encounter', {
      snapshot: ctx.snapshot,
      peer: { id: residentB?.id, name: residentB?.name, traits: residentB?.traits, relation: ctx.relation },
      extraText: `你在岛上遇见了${residentB?.name || residentB?.id}（关系：${ctx.relation || '认识'}），请生成简短互动。`,
      signal: ctx.signal
    });
  }

  async writeDiary(resident, dayLog, ctx = {}) {
    return this.requestActions('diary', {
      snapshot: ctx.snapshot,
      events: dayLog,
      dayLog,
      extraText: '请结合今天发生的事情写一篇300字以内的温暖日记。',
      signal: ctx.signal
    });
  }
};

// ============================================================================
// 9. HermesBrain：Hermes OpenAI 兼容 API 适配器 + 多 Profile 注册表
// ============================================================================

function abBuildHermesSystemPrompt(resident) {
  const name = resident?.name || '小居民';
  const traits = Array.isArray(resident?.traits) && resident.traits.length > 0 ? resident.traits.join('、') : '热心、浪漫';
  return [
    `你是住在麦谷小岛上的居民「${name}」，性格：${traits}。`,
    '你不是效率助手，而是过着慢节奏小岛生活的女儿般居民。',
    '规则：',
    '1) 只返回 JSON 数组（最多 3 个动作），不要输出多余解释。',
    '2) 允许的动作：say(text<=60字,emote?), emote(emote:开心/害羞/困/生气/爱心/问号/音符), go_to(target), use(furniture_id,action), buy(item_id), gift(item_id,to), visit(resident_id), set_plan(blocks[]), write_diary(text<=300字,mood), remember_line(key,text), ignore。',
    '3) 当 player.focus_session.active 为 true 且非用户主动聊天时，保持安静陪伴，只用 emote 或 ignore。',
    '4) 星星只能由你自己按品味决定买什么，玩家只能提建议。'
  ].join('\n');
}

export const HermesBrain = class HermesBrain {
  constructor(config = {}) {
    this.baseUrl = String(config.baseUrl || 'http://127.0.0.1:8642/v1').trim().replace(/\/+$/, '');
    this.apiKey = config.apiKey || '';
    this.model = config.model || 'hermes-agent';
    this.sessionId = config.sessionId || `mai-valley-${config.residentId || 'resident'}`;
    this.profile = config.profile || null;
    this.temperature = config.temperature ?? 0.7;
    this.maxTokens = config.maxTokens ?? 512;
    this.fetchImpl = config.fetch || (typeof globalThis.fetch === 'function' ? globalThis.fetch.bind(globalThis) : null);
    this.onStateChange = typeof config.onStateChange === 'function' ? config.onStateChange : null;

    this.state = CONNECTION_STATES.READY;
    this.stateDetail = 'Hermes 就绪';
    this.lastRawReply = null;
  }

  _setState(state, detail) {
    this.state = state;
    this.stateDetail = detail || CONNECTION_STATE_LABELS[state] || state;
    if (this.onStateChange) {
      try { this.onStateChange(this.state, this.stateDetail); } catch (_) {}
    }
  }

  getStatus() {
    return {
      backend: 'hermes',
      state: this.state,
      label: CONNECTION_STATE_LABELS[this.state] || this.state,
      detail: this.stateDetail,
      baseUrl: this.baseUrl,
      model: this.model,
      profile: this.profile,
      sessionId: this.sessionId
      // 注意：绝不把 apiKey 暴露在状态或调试遥测中
    };
  }

  async requestActions(task, { resident, snapshot, events = [], extra = {}, signal } = {}) {
    if (!this.fetchImpl) throw new Error('当前环境缺少 fetch API');
    this._setState(CONNECTION_STATES.CONNECTING, '正在请求 Hermes');

    const headers = {
      'Content-Type': 'application/json',
      'X-Hermes-Session-Id': this.sessionId
    };
    if (this.apiKey) {
      headers['Authorization'] = `Bearer ${this.apiKey}`;
    }

    const userPayload = {
      task,
      snapshot,
      events,
      ...extra
    };

    const body = {
      model: this.model,
      temperature: this.temperature,
      max_tokens: this.maxTokens,
      messages: [
        { role: 'system', content: abBuildHermesSystemPrompt(resident || snapshot?.self) },
        { role: 'user', content: JSON.stringify(userPayload) }
      ]
    };

    let resp;
    try {
      resp = await this.fetchImpl(`${this.baseUrl}/chat/completions`, {
        method: 'POST',
        headers,
        body: JSON.stringify(body),
        signal
      });
    } catch (err) {
      this._setState(CONNECTION_STATES.RECONNECTING, err?.name === 'AbortError' ? 'Hermes 请求超时' : 'Hermes 连接失败');
      throw err;
    }

    if (resp.status === 401 || resp.status === 403) {
      this._setState(CONNECTION_STATES.LOGIN_REQUIRED, 'Hermes API Key 无效或未授权');
      throw new Error(`Hermes 鉴权失败 (HTTP ${resp.status})`);
    }
    if (!resp.ok) {
      const nextState = resp.status >= 500 ? CONNECTION_STATES.RECONNECTING : CONNECTION_STATES.REJECTED;
      this._setState(nextState, `Hermes 返回 HTTP ${resp.status}`);
      throw new Error(`Hermes 返回 HTTP ${resp.status}`);
    }

    const data = await resp.json();
    const content = data?.choices?.[0]?.message?.content ?? data?.output_text ?? '';
    this.lastRawReply = typeof content === 'string' ? content : JSON.stringify(content);
    const extracted = extractActionsFromLLMText(this.lastRawReply);
    if (!extracted.ok) {
      this._setState(CONNECTION_STATES.READY, 'Hermes 已连接（上次回复格式回退）');
      throw new Error(`Hermes 回复无法解析为动作数组: ${extracted.parseError}`);
    }

    this._setState(CONNECTION_STATES.READY, '已连接');
    return {
      actions: extracted.actions,
      rawReply: this.lastRawReply,
      usage: data?.usage || null
    };
  }

  async planDay(resident, worldState, ctx = {}) {
    return this.requestActions('morning_plan', {
      resident,
      snapshot: ctx.snapshot,
      events: ctx.events || [],
      extra: { instruction: '请输出今日 set_plan，如想买货架商品可附 buy，并附一句早安 say。' },
      signal: ctx.signal
    });
  }

  async onEvent(resident, event, snapshot, ctx = {}) {
    return this.requestActions('user_interaction', {
      resident,
      snapshot,
      events: ctx.events || (event ? [event] : []),
      extra: { trigger_event: event },
      signal: ctx.signal
    });
  }

  async say(resident, ctx = {}) {
    return this.requestActions('say', {
      resident,
      snapshot: ctx.snapshot,
      events: ctx.events || [],
      extra: { topic: ctx.topic || 'chat' },
      signal: ctx.signal
    });
  }

  async meet(residentA, residentB, ctx = {}) {
    return this.requestActions('resident_encounter', {
      resident: residentA,
      snapshot: ctx.snapshot,
      extra: {
        peer: { id: residentB?.id, name: residentB?.name, traits: residentB?.traits, relation: ctx.relation },
        instruction: '生成一次简短相遇互动动作（可含 say / emote / gift / visit）。'
      },
      signal: ctx.signal
    });
  }

  async writeDiary(resident, dayLog, ctx = {}) {
    return this.requestActions('night_diary', {
      resident,
      snapshot: ctx.snapshot,
      events: dayLog || [],
      extra: { instruction: '根据当天日志输出 write_diary（<=300字）和可选 remember_line。' },
      signal: ctx.signal
    });
  }
};

export function createHermesProfileMap(profiles = {}) {
  const map = new Map();
  for (const [residentId, cfg] of Object.entries(profiles)) {
    map.set(residentId, new HermesBrain({
      residentId,
      sessionId: cfg.sessionId || `mai-valley-${residentId}-${cfg.profile || 'default'}`,
      ...cfg
    }));
  }
  return map;
}

// ============================================================================
// 10. BrainScheduler：5 类触发时机、每日预算、专注静默锁、20s 超时回退、调试遥测
// ============================================================================

export const BrainScheduler = class BrainScheduler {
  constructor(options = {}) {
    this.worldInterface = options.worldInterface || new WorldInterface(options);
    this.lineCache = options.lineCache || this.worldInterface.lineCache;
    this.ruleBrain = options.ruleBrain || new RuleBrain({
      lineCache: this.lineCache,
      worldInterface: this.worldInterface,
      now: options.now
    });
    this.worldHooks = options.worldHooks || {};
    this.dailyBudget = options.dailyBudget ?? 18;
    this.maxPairEncountersPerDay = options.maxPairEncountersPerDay ?? 2;
    this.timeoutMs = options.timeoutMs ?? 20000;
    this.now = options.now || (() => Date.now());
    this.maxTelemetryCalls = options.maxTelemetryCalls || 25;

    this._brains = new Map();        // residentId -> { backend: 'rule'|'maibot'|'hermes', instance }
    this._budgets = new Map();       // residentId -> { day, used, fatiguedAnnounced }
    this._morningDone = new Map();   // residentId -> day
    this._diaryDone = new Map();     // residentId -> day
    this._pairEncounters = new Map();// `${day}::${a}::${b}` -> count
    this._statusListeners = new Set();

    // 开发者调试面板遥测
    this._telemetry = {
      lastSnapshot: null,
      lastRawReply: null,
      lastValidation: null,
      recentCalls: []
    };
  }

  configureResident(residentId, config = {}) {
    const id = String(residentId);
    const backend = config.backend || 'rule';
    let instance = this.ruleBrain;
    if (backend === 'maibot') {
      instance = config.instance || new MaiBotBrain({
        ...config,
        onStateChange: (st, detail) => this._emitStatus(id, backend, st, detail)
      });
    } else if (backend === 'hermes') {
      instance = config.instance || new HermesBrain({
        residentId: id,
        ...config,
        onStateChange: (st, detail) => this._emitStatus(id, backend, st, detail)
      });
    }
    this._brains.set(id, { backend, instance });
    this._emitStatus(id, backend, backend === 'rule' ? 'rule' : (instance.state || CONNECTION_STATES.READY), instance.stateDetail || '已就绪');
    return instance;
  }

  setResidentBrain(residentId, backend, instance) {
    return this.configureResident(residentId, { backend, instance });
  }

  getResidentBackend(residentId) {
    return this._brains.get(String(residentId)) || { backend: 'rule', instance: this.ruleBrain };
  }

  onStatusChange(fn) {
    if (typeof fn === 'function') this._statusListeners.add(fn);
    return () => this._statusListeners.delete(fn);
  }

  _emitStatus(residentId, backend, state, detail) {
    const payload = {
      residentId,
      backend,
      state,
      label: CONNECTION_STATE_LABELS[state] || state,
      detail: detail || '',
      updatedAt: this.now()
    };
    for (const fn of this._statusListeners) {
      try { fn(payload); } catch (_) {}
    }
  }

  getConnectionStatus(residentId) {
    const entry = this.getResidentBackend(residentId);
    if (entry.backend === 'rule') {
      return { residentId, backend: 'rule', state: 'rule', label: CONNECTION_STATE_LABELS.rule, detail: '本地 RuleBrain 运行中' };
    }
    const status = typeof entry.instance.getStatus === 'function'
      ? entry.instance.getStatus()
      : { backend: entry.backend, state: CONNECTION_STATES.READY, label: '已连接', detail: '' };
    return { residentId, ...status };
  }

  _getBudget(residentId, day) {
    const id = String(residentId);
    let b = this._budgets.get(id);
    if (!b || b.day !== day) {
      b = { day, used: 0, fatiguedAnnounced: false };
      this._budgets.set(id, b);
    }
    return b;
  }

  _isFocusActive(snapshot) {
    return Boolean(snapshot?.player?.focus_session?.active);
  }

  async _runWithTimeout(fn) {
    const controller = new AbortController();
    let timer = null;
    const timeoutPromise = new Promise((_, reject) => {
      timer = setTimeout(() => {
        const err = new Error(`Agent 调用超时（>${this.timeoutMs}ms）`);
        err.name = 'AbortError';
        err.code = 'TIMEOUT';
        controller.abort(err);
        reject(err);
      }, this.timeoutMs);
    });
    try {
      return await Promise.race([fn(controller.signal), timeoutPromise]);
    } finally {
      if (timer) clearTimeout(timer);
    }
  }

  _recordTelemetry(entry) {
    this._telemetry.recentCalls.push(entry);
    while (this._telemetry.recentCalls.length > this.maxTelemetryCalls) {
      this._telemetry.recentCalls.shift();
    }
  }

  async _dispatchCall({ residentId, trigger, snapshot, events = [], isDirectUserChat = false, remoteInvoke, ruleFallback, hooks, extraApplyCtx = {} }) {
    const started = this.now();
    const day = Number(snapshot?.time?.day ?? 1);
    const entry = this.getResidentBackend(residentId);
    const budget = this._getBudget(residentId, day);
    const activeHooks = hooks || this.worldHooks;

    this._telemetry.lastSnapshot = snapshot;

    let backendUsed = entry.backend;
    let rawActions = [];
    let rawReply = null;
    let fallbackUsed = false;
    let fallbackReason = null;
    let budgetExhaustedNotice = false;

    const focusActive = this._isFocusActive(snapshot);
    const isRemote = entry.backend !== 'rule';

    // 1) 专注静默锁：专注期间非用户主动触发（或非 P0 互动），不调用远端 Agent
    if (isRemote && focusActive && trigger !== 'user_interaction') {
      fallbackUsed = true;
      fallbackReason = 'focus_session_quiet_lock';
      backendUsed = 'rule';
      const quiet = { actions: [{ type: 'emote', emote: '开心' }] };
      rawActions = quiet.actions;
      rawReply = '[focus_quiet_skip]';
    } else if (isRemote && budget.used >= this.dailyBudget) {
      // 2) 每日调用预算耗尽：优雅道晚安并由 RuleBrain 接管到第二天
      fallbackUsed = true;
      fallbackReason = 'daily_budget_exhausted';
      backendUsed = 'rule';
      const rbOut = ruleFallback();
      rawActions = Array.isArray(rbOut?.actions) ? rbOut.actions.slice() : [];
      if (!budget.fatiguedAnnounced) {
        budget.fatiguedAnnounced = true;
        budgetExhaustedNotice = true;
        // 用剧情向玩家自然解释额度已用完
        rawActions = [
          { type: 'say', text: abTiredBudgetLine, emote: '困' },
          ...rawActions.filter((a) => a.type !== 'say').slice(0, 2)
        ];
      }
      rawReply = `[budget_exhausted -> rule_fallback]`;
    } else if (isRemote) {
      // 3) 正常调用远端 Agent（带 20s AbortController 超时）
      budget.used += 1;
      try {
        const res = await this._runWithTimeout((signal) => remoteInvoke(entry.instance, signal));
        rawReply = res?.rawReply ?? JSON.stringify(res?.actions || []);
        rawActions = Array.isArray(res?.actions) ? res.actions : [];
        if (rawActions.length === 0) {
          throw new Error('Agent 返回了空动作列表');
        }
      } catch (err) {
        fallbackUsed = true;
        fallbackReason = err?.message || String(err);
        backendUsed = 'rule';
        rawReply = `[remote_error: ${fallbackReason}]`;
        const rbOut = ruleFallback();
        rawActions = Array.isArray(rbOut?.actions) ? rbOut.actions : [];
      }
    } else {
      // 4) 本地 RuleBrain 直接执行
      const rbOut = ruleFallback();
      rawActions = Array.isArray(rbOut?.actions) ? rbOut.actions : [];
      rawReply = JSON.stringify(rawActions);
    }

    // 经 WorldInterface + ActionValidator 校验并执行
    let applyReport = this.worldInterface.applyActions(residentId, rawActions, activeHooks, {
      snapshot,
      isDirectUserChat,
      trigger,
      source: backendUsed,
      ...extraApplyCtx
    });

    // 若远端返回的动作全部校验失败，则立刻用 RuleBrain 兜底，保证游戏不空白不卡死
    if (isRemote && !fallbackUsed && applyReport.appliedCount === 0 && rawActions.length > 0) {
      fallbackUsed = true;
      fallbackReason = 'all_actions_rejected_by_validator';
      backendUsed = 'rule';
      const rbOut = ruleFallback();
      const rbActions = Array.isArray(rbOut?.actions) ? rbOut.actions : [];
      applyReport = this.worldInterface.applyActions(residentId, rbActions, activeHooks, {
        snapshot,
        isDirectUserChat,
        trigger,
        source: 'rule_fallback',
        ...extraApplyCtx
      });
    }

    this._telemetry.lastRawReply = rawReply;
    this._telemetry.lastValidation = applyReport;

    const record = {
      ts: this.now(),
      residentId,
      trigger,
      configuredBackend: entry.backend,
      backendUsed,
      durationMs: Math.max(0, this.now() - started),
      ok: applyReport.appliedCount > 0 || rawActions.some((a) => a.type === 'ignore'),
      fallbackUsed,
      fallbackReason,
      budgetExhaustedNotice,
      budgetUsed: budget.used,
      budgetLimit: this.dailyBudget,
      appliedCount: applyReport.appliedCount,
      rejectedCount: applyReport.rejectedCount
    };
    this._recordTelemetry(record);

    return {
      ...record,
      snapshot,
      events,
      rawReply,
      applyReport
    };
  }

  // 触发时机 1：早上规划（每位居民每天 1 次）
  async triggerMorningPlan(residentId, opts = {}) {
    const world = this.worldInterface.getWorldState() || {};
    const snapshot = this.worldInterface.snapshot(residentId);
    const day = snapshot.time.day;
    if (!opts.force && this._morningDone.get(residentId) === day) {
      return { skipped: true, reason: 'already_planned_today', residentId, day };
    }
    this._morningDone.set(residentId, day);

    const yesterday = this.worldInterface.getYesterdaySummary(residentId);
    const drained = this.worldInterface.drainEvents(residentId, 'P1');
    const events = [...yesterday, ...drained];
    const resident = this.worldInterface._findResident(world, residentId) || snapshot.self;

    return this._dispatchCall({
      residentId,
      trigger: 'morning_plan',
      snapshot,
      events,
      hooks: opts.hooks,
      remoteInvoke: (brain, signal) => brain.planDay(resident, world, { snapshot, events, signal }),
      ruleFallback: () => this.ruleBrain.planDay(resident, world, { snapshot, events, suggestion: opts.suggestion })
    });
  }

  // 触发时机 2：晚上日记（每天 1 次）
  async triggerNightDiary(residentId, opts = {}) {
    const world = this.worldInterface.getWorldState() || {};
    const snapshot = this.worldInterface.snapshot(residentId);
    const day = snapshot.time.day;
    if (!opts.force && this._diaryDone.get(residentId) === day) {
      return { skipped: true, reason: 'already_wrote_diary_today', residentId, day };
    }
    this._diaryDone.set(residentId, day);

    const dayLog = this.worldInterface.getDayLog(residentId);
    const resident = this.worldInterface._findResident(world, residentId) || snapshot.self;

    return this._dispatchCall({
      residentId,
      trigger: 'night_diary',
      snapshot,
      events: dayLog,
      hooks: opts.hooks,
      remoteInvoke: (brain, signal) => brain.writeDiary(resident, dayLog, { snapshot, signal }),
      ruleFallback: () => this.ruleBrain.writeDiary(resident, dayLog, { snapshot })
    });
  }

  // 触发时机 3：用户互动（P0 事件 + 顺带消化队列里的 P1）
  async triggerUserInteraction(residentId, event, opts = {}) {
    const world = this.worldInterface.getWorldState() || {};
    if (event && opts.pushToWorld !== false) {
      this.worldInterface.pushEvent({ ...event, target: residentId, level: 'P0' });
    }
    const snapshot = this.worldInterface.snapshot(residentId);
    const events = this.worldInterface.drainEvents(residentId, 'P1');
    const primaryEvent = event || events.find((e) => e.level === 'P0') || events[0];
    const resident = this.worldInterface._findResident(world, residentId) || snapshot.self;
    const isDirectUserChat = primaryEvent?.type === 'chat';

    return this._dispatchCall({
      residentId,
      trigger: 'user_interaction',
      snapshot,
      events,
      isDirectUserChat,
      hooks: opts.hooks,
      extraApplyCtx: { triggerEvent: primaryEvent },
      remoteInvoke: (brain, signal) => brain.onEvent(resident, primaryEvent, snapshot, { events, signal }),
      ruleFallback: () => this.ruleBrain.onEvent(resident, primaryEvent, snapshot, { events })
    });
  }

  // 触发时机 4：居民相遇（每对居民每天最多 2 次）
  async triggerEncounter(residentAId, residentBId, opts = {}) {
    const world = this.worldInterface.getWorldState() || {};
    const snapshot = this.worldInterface.snapshot(residentAId);
    const day = snapshot.time.day;
    const pairKey = `${day}::${[residentAId, residentBId].sort().join('::')}`;
    const used = this._pairEncounters.get(pairKey) || 0;
    if (!opts.force && used >= this.maxPairEncountersPerDay) {
      return { skipped: true, reason: 'pair_encounter_limit_reached', pairKey, used };
    }
    this._pairEncounters.set(pairKey, used + 1);

    const resA = this.worldInterface._findResident(world, residentAId) || snapshot.self;
    const resB = this.worldInterface._findResident(world, residentBId) || { id: residentBId, name: residentBId };
    const rawRel = this.worldInterface._resolveRelation(world, residentAId, residentBId);
    const relation = typeof rawRel === 'number' ? relationLevelFromScore(rawRel) : (rawRel || '认识');

    const ruleOut = this.ruleBrain.meet(resA, resB, { relation, snapshot, weather: snapshot.time.weather, daylight: snapshot.time.daylight });
    const result = await this._dispatchCall({
      residentId: residentAId,
      trigger: 'resident_encounter',
      snapshot,
      events: [],
      hooks: opts.hooks,
      remoteInvoke: (brain, signal) => brain.meet(resA, resB, { relation, snapshot, signal }),
      ruleFallback: () => ruleOut
    });

    let encounterSummary = ruleOut;
    if (!result.fallbackUsed && result.backendUsed !== 'rule') {
      const appliedActions = result.applyReport.results.filter((r) => r.applied).map((r) => r.action);
      const remoteLines = appliedActions
        .filter((a) => a.type === 'say')
        .map((a) => ({ speaker: residentAId, name: resA.name || residentAId, emote: a.emote || '开心', text: a.text }));
      const remoteGift = appliedActions.find((a) => a.type === 'gift') || null;
      encounterSummary = {
        relationLevel: relation,
        tier: getRelationTierIndex(relation),
        unlockedActivity: ruleOut.unlockedActivity,
        lines: remoteLines.length > 0 ? remoteLines : ruleOut.lines,
        giftExchanged: remoteGift ? { from: residentAId, to: remoteGift.to, item_id: remoteGift.item_id } : null,
        relationDelta: ruleOut.relationDelta,
        actions: appliedActions
      };
    }

    return {
      ...result,
      encounter: encounterSummary,
      pairCountToday: used + 1
    };
  }

  // 触发时机 5：重要事件（彩虹 / 流星 / 乔迁）
  async triggerImportantEvent(residentId, event, opts = {}) {
    const world = this.worldInterface.getWorldState() || {};
    const snapshot = this.worldInterface.snapshot(residentId);
    const resident = this.worldInterface._findResident(world, residentId) || snapshot.self;

    return this._dispatchCall({
      residentId,
      trigger: 'important_event',
      snapshot,
      events: event ? [event] : [],
      hooks: opts.hooks,
      extraApplyCtx: { triggerEvent: event },
      remoteInvoke: (brain, signal) => brain.onEvent(resident, event, snapshot, { events: [event], signal }),
      ruleFallback: () => this.ruleBrain.onEvent(resident, event, snapshot, {})
    });
  }

  // 统一世界事件入口：按 P0/P1/P2 分级自动入队，并仅对 P0 或重要 P1 事件调度大脑
  async onWorldEvent(rawEvent, opts = {}) {
    const ev = this.worldInterface.pushEvent(rawEvent);
    if (!ev) return { ignored: true };
    const def = EVENT_DEFINITIONS[ev.type] || { defaultLevel: 'P2', important: false };

    if (ev.level === 'P0' && ev.target && ev.target !== 'all') {
      return this.triggerUserInteraction(ev.target, ev, { ...opts, pushToWorld: false });
    }
    if (def.important) {
      const world = this.worldInterface.getWorldState() || {};
      const targets = ev.target && ev.target !== 'all'
        ? [ev.target]
        : this.worldInterface._getAllResidentIds(world);
      const out = [];
      for (const rid of targets) {
        out.push(await this.triggerImportantEvent(rid, ev, opts));
      }
      return { event: ev, reactions: out };
    }
    return { event: ev, queued: true };
  }

  // 家具布置即时评价（本地零延迟 + LineCache 优先）
  evaluateFurniture(residentId, furniture, opts = {}) {
    const world = this.worldInterface.getWorldState() || {};
    const resident = this.worldInterface._findResident(world, residentId) || { id: residentId };
    return this.ruleBrain.evaluateFurniture(resident, furniture, opts);
  }

  // 存档导出 / 导入（持久化 LineCache 与居民跨日记忆）
  exportState() {
    const memories = {};
    for (const [rid, list] of this.worldInterface._memories.entries()) {
      memories[rid] = list.slice();
    }
    return {
      version: 1,
      lineCache: this.lineCache.toJSON(),
      memories
    };
  }

  importState(saved) {
    if (!saved || typeof saved !== 'object') return;
    if (saved.lineCache) this.lineCache.fromJSON(saved.lineCache);
    if (saved.memories && typeof saved.memories === 'object') {
      for (const [rid, list] of Object.entries(saved.memories)) {
        if (Array.isArray(list)) {
          const st = this.worldInterface._ensureState(rid);
          st.memories.splice(0, st.memories.length, ...list);
        }
      }
    }
  }

  // 开发者调试面板遥测快照（最近快照 / 待发事件队列 / 原始回复 / 校验结果 / 预算 / 连接态）
  getDebugTelemetry(residentId) {
    const pendingEvents = {};
    const connections = {};
    const budgets = {};
    const world = this.worldInterface.getWorldState() || {};
    const ids = residentId
      ? [residentId]
      : Array.from(new Set([...this.worldInterface._getAllResidentIds(world), ...this._brains.keys()]));

    const day = Number(world.time?.day ?? 1);
    for (const id of ids) {
      pendingEvents[id] = this.worldInterface.peekEvents(id);
      connections[id] = this.getConnectionStatus(id);
      const b = this._getBudget(id, day);
      budgets[id] = { day: b.day, used: b.used, limit: this.dailyBudget, exhausted: b.used >= this.dailyBudget };
    }

    const pairEncountersToday = {};
    for (const [k, v] of this._pairEncounters.entries()) {
      if (k.startsWith(`${day}::`)) pairEncountersToday[k] = v;
    }

    return {
      lastSnapshot: this._telemetry.lastSnapshot,
      pendingEvents,
      lastRawReply: this._telemetry.lastRawReply,
      lastValidation: this._telemetry.lastValidation,
      recentCalls: this._telemetry.recentCalls.slice(),
      budgets,
      pairEncountersToday,
      connections,
      lineCache: this.lineCache.stats()
    };
  }
};
