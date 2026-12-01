// Mai Valley · 核心玩法模拟引擎 (gameplay.js)
// 连接 WorldInterface / BrainScheduler (agent-brain.js)、世界目录 (world-data.js / sprites-furniture.js / sprites-items.js)
// 与存档/现实时钟/离线补算 (save-system.js)。
// 注意：为兼容 valley/tools/bundle_single_html.py 单文件 IIFE 打包，所有导出仅使用 `export const` / `export function`，
// 模块私有辅助符号统一以 `gp` 为前缀，零命名冲突。

import { FURNITURE_CATALOG, FURNITURE_LIST, WALL_FLOOR_THEMES, resolveWallFloorThemeId } from './sprites-furniture.js';
import { ITEMS_CATALOG, CROP_DEFS, CROP_LIST, RECIPES_CATALOG, getCropDef, canCraftRecipe } from './sprites-items.js';
import {
  TRAITS_DEFS,
  HOUSE_TYPES,
  RESIDENT_HOUSE_TYPE_IDS,
  RESIDENT_PRESETS,
  RESIDENT_PRESET_LIST,
  ISLAND_LOTS,
  RESIDENT_LOT_IDS,
  getHouseIndoorLayout,
  recommendHouseForTraits,
  pickDistinctColorScheme
} from './world-data.js';
import {
  getGameClock,
  setTimeSpeed,
  advanceGameTime,
  jumpToTimePreset,
  generateDailyShopItems,
  createDefaultSaveState,
  saveGameState,
  loadGameState,
  clearSaveState,
  exportSaveJson,
  importSaveJson,
  computeOfflineCatchUp
} from './save-system.js';
import {
  WorldInterface,
  LineCache,
  RuleBrain,
  BrainScheduler,
  RELATION_LEVELS,
  getRelationTierIndex,
  relationLevelFromScore
} from './agent-brain.js';

// ============================================================================
// 1. 导出常量：开局预设、专注上限、天气与 12+12 互动清单
// ============================================================================

export const FOCUS_DAILY_STAR_CAP = 8;

export const GAMEPLAY_PRESETS = {
  FRESH_NEW_ISLAND: 'fresh_new_island',
  PLAYABLE_SLICE_P55: 'playable_slice_p55',
  FULL_COZY_ISLAND: 'full_cozy_island'
};

export const WEATHER_TYPES = ['sunny', 'cloudy', 'light_rain', 'rain', 'breezy', 'rainbow', 'meteor_shower'];

// 看护者 -> 居民 12 种互动定义（对齐 02-初版需求清单.md 3.5 节）
export const CARETAKER_INTERACTIONS = [
  { id: 'poke',               name: '戳一戳 / 摸摸头', quietInFocus: true,  desc: '轻轻摸头或戳一下，即时表情和轻跳' },
  { id: 'chat',               name: '聊聊天',         quietInFocus: false, desc: '按性格、时段、天气与记忆聊几句' },
  { id: 'feed',               name: '投喂茶点',       quietInFocus: true,  desc: '投喂茶饮、点心或果子，有个人口味偏好' },
  { id: 'gift',               name: '送小礼物',       quietInFocus: true,  desc: '提升亲密度，礼物摆上礼物架并记入回忆' },
  { id: 'toggleTakeover',     name: '接管 / 放手',     quietInFocus: false, desc: '切换手动操作与自主生活' },
  { id: 'startFocusTogether', name: '一起专注',       quietInFocus: true,  desc: '她坐到小书桌安静陪你计时攒星星' },
  { id: 'suggestActivity',    name: '建议今天做什么', quietInFocus: true,  desc: '给日程加权重，她可能采纳也可能俏皮婉拒' },
  { id: 'tuckInOrWake',       name: '哄睡 / 叫醒',     quietInFocus: true,  desc: '温柔哄她入睡或轻轻叫醒' },
  { id: 'changeOutfit',       name: '换装造型',       quietInFocus: true,  desc: '更换纸娃娃捏人或预设装扮' },
  { id: 'takePhoto',          name: '拍纪念照',       quietInFocus: true,  desc: '定格此刻存入照片墙' },
  { id: 'readDiary',          name: '读夜晚日记',     quietInFocus: true,  desc: '翻看她每晚灯下写下的手账' },
  { id: 'decorateTogether',   name: '布置她的小屋',   quietInFocus: true,  desc: '摆放家具并听她给出性格点评' }
];

// 居民 <-> 居民 4 级关系互动定义（覆盖 02 第 3.5 节全部 12+ 种互动）
export const RESIDENT_INTERACTIONS = [
  // 认识 (tier 0)
  { id: 'greet',                 name: '打招呼',         minTier: 0, relationName: '认识',  scoreGain: 5, spot: 'courtyard',   eventType: 'met' },
  { id: 'hop_pass',              name: '擦肩轻跳',       minTier: 0, relationName: '认识',  scoreGain: 4, spot: 'courtyard',   eventType: 'met' },
  { id: 'bubble_chat',           name: '气泡表情闲聊',   minTier: 0, relationName: '认识',  scoreGain: 5, spot: 'courtyard',   eventType: 'met' },
  // 熟悉 (tier 1)
  { id: 'sit_together',          name: '并排坐',         minTier: 1, relationName: '熟悉',  scoreGain: 6, spot: 'bench',       eventType: 'sat_together' },
  { id: 'drink_tea',             name: '一起喝茶',       minTier: 1, relationName: '熟悉',  scoreGain: 6, spot: 'main_house',  eventType: 'sat_together' },
  { id: 'stroll_together',       name: '结伴散步',       minTier: 1, relationName: '熟悉',  scoreGain: 6, spot: 'harbor_dock', eventType: 'met' },
  { id: 'share_snacks',          name: '分享零食',       minTier: 1, relationName: '熟悉',  scoreGain: 7, spot: 'campfire',    eventType: 'sat_together' },
  // 好朋友 (tier 2)
  { id: 'visit_cottage',         name: '串门去小屋',     minTier: 2, relationName: '好朋友', scoreGain: 7, spot: 'cottage',    eventType: 'visited' },
  { id: 'exchange_gift',         name: '互送签名礼物',   minTier: 2, relationName: '好朋友', scoreGain: 8, spot: 'courtyard',  eventType: 'gift_exchanged' },
  { id: 'water_garden_together', name: '一起浇花干活',   minTier: 2, relationName: '好朋友', scoreGain: 7, spot: 'garden',     eventType: 'met' },
  // 挚友 (tier 3)
  { id: 'stargaze_or_rainbow',   name: '一起看星星/彩虹', minTier: 3, relationName: '挚友',  scoreGain: 8, spot: 'observatory', eventType: 'sat_together' },
  { id: 'playful_bicker_makeup', name: '小拌嘴后和好',   minTier: 3, relationName: '挚友',  scoreGain: 7, spot: 'campfire',   eventType: 'met' },
  { id: 'bedtime_goodnight',     name: '睡前道晚安',     minTier: 3, relationName: '挚友',  scoreGain: 6, spot: 'cottage',    eventType: 'visited' }
];

// ============================================================================
// 2. 内部辅助函数（全量 `gp` 前缀，零外部依赖）
// ============================================================================

let gpUidSeq = 1;

function gpUid(prefix) {
  gpUidSeq += 1;
  return `${prefix || 'gp'}_${Date.now().toString(36)}_${gpUidSeq}`;
}

function gpClamp(v, min, max) {
  const n = Number(v);
  if (!Number.isFinite(n)) return min;
  return n < min ? min : (n > max ? max : n);
}

function gpClone(obj) {
  return JSON.parse(JSON.stringify(obj));
}

function gpHash(str) {
  let h = 2166136261 >>> 0;
  const s = String(str || '');
  for (let i = 0; i < s.length; i++) {
    h ^= s.charCodeAt(i);
    h = Math.imul(h, 16777619) >>> 0;
  }
  return h >>> 0;
}

function gpPairKey(idA, idB) {
  return [String(idA), String(idB)].sort().join('::');
}

function gpBuildNameLookup() {
  const map = {};
  for (const [id, f] of Object.entries(FURNITURE_CATALOG)) map[id] = f.name;
  for (const [id, it] of Object.entries(ITEMS_CATALOG)) map[id] = it.name;
  for (const [id, th] of Object.entries(WALL_FLOOR_THEMES)) map[id] = th.name;
  for (const [id, r] of Object.entries(RESIDENT_PRESETS)) map[id] = r.shortLabel || r.name;
  return map;
}

function gpSeasonFromMonth(month) {
  if (month >= 3 && month <= 5) return 'spring';
  if (month >= 6 && month <= 8) return 'summer';
  if (month >= 9 && month <= 11) return 'autumn';
  return 'winter';
}

function gpDayNumberFromCreated(createdAt, currentTs) {
  const diff = Math.max(0, Number(currentTs || Date.now()) - Number(createdAt || Date.now()));
  return Math.floor(diff / 86400000) + 1;
}

function gpAddInventory(invMap, itemId, qty = 1) {
  if (!invMap || !itemId || qty <= 0) return;
  invMap[itemId] = (Number(invMap[itemId]) || 0) + qty;
}

function gpConsumeInventory(invMap, itemId, qty = 1) {
  if (!invMap || !itemId || qty <= 0) return false;
  const have = Number(invMap[itemId]) || 0;
  if (have < qty) return false;
  const next = have - qty;
  if (next <= 0) delete invMap[itemId];
  else invMap[itemId] = next;
  return true;
}

function gpInventoryToList(invMap) {
  const out = [];
  if (!invMap || typeof invMap !== 'object') return out;
  for (const [id, qty] of Object.entries(invMap)) {
    const n = Math.min(4, Math.max(0, Math.floor(Number(qty) || 0)));
    for (let i = 0; i < n; i++) out.push(id);
  }
  return out;
}

function gpEnsureFurnitureUid(list) {
  if (!Array.isArray(list)) return [];
  return list.map((f, idx) => {
    const copy = gpClone(f);
    if (!copy.uid) copy.uid = `f_${copy.itemId || 'item'}_${idx}_${gpUidSeq++}`;
    if (!copy.state || typeof copy.state !== 'object') copy.state = {};
    return copy;
  });
}

function gpMakeDefaultSchedule(resident) {
  const t1 = (resident.traits && resident.traits[0]) || '热心';
  const def = TRAITS_DEFS[t1] || TRAITS_DEFS['热心'];
  const favFurn = (def.preferredFurniture && def.preferredFurniture[0]) || 'chair_wood';
  return [
    { from: '07:00', to: '09:30', activity: 'morning_cozy', target: favFurn },
    { from: '09:30', to: '12:00', activity: 'browse_shop_or_garden', target: 'shop_stall' },
    { from: '12:00', to: '14:30', activity: 'tea_and_rest', target: 'main_house' },
    { from: '14:30', to: '17:30', activity: 'social_courtyard', target: 'campfire_stone' },
    { from: '17:30', to: '20:00', activity: 'evening_hobby', target: favFurn },
    { from: '20:00', to: '22:30', activity: 'write_diary_and_rest', target: 'bed_patchwork' }
  ];
}

function gpHydrateResident(raw, idx) {
  const preset = (raw && RESIDENT_PRESETS[raw.id]) || null;
  const lotId = raw.houseLotId || RESIDENT_LOT_IDS[idx] || 'resident_lot_1';
  const lot = ISLAND_LOTS[lotId] || ISLAND_LOTS.resident_lot_1;
  const traits = Array.isArray(raw.traits) && raw.traits.length > 0
    ? raw.traits.slice(0, 2)
    : (preset ? preset.traits.slice() : ['热心', '浪漫']);
  const houseType = HOUSE_TYPES[raw.houseType] ? raw.houseType : (preset ? preset.defaultHouseType : recommendHouseForTraits(traits));
  const hType = HOUSE_TYPES[houseType] || HOUSE_TYPES.wood_cottage;
  const colorSchemeId = raw.colorSchemeId || raw.colorScheme || (preset ? preset.defaultColorScheme : hType.colorSchemes[0]);
  const indoor = getHouseIndoorLayout(houseType, 1);

  const room = raw.room && typeof raw.room === 'object' ? gpClone(raw.room) : {
    wallpaper: indoor.defaultWallpaper,
    floor: indoor.defaultFloor,
    furniture: gpClone(indoor.starterFurniture)
  };
  room.furniture = gpEnsureFurnitureUid(room.furniture);

  const rawDiaryA = Array.isArray(raw.diary) ? raw.diary : [];
  const rawDiaryB = Array.isArray(raw.diaries) ? raw.diaries : [];
  const diaries = gpClone(rawDiaryA.length >= rawDiaryB.length ? rawDiaryA : rawDiaryB);
  const intimacy = Math.round(gpClamp(raw.intimacy ?? raw.affinity ?? 20, 0, 100));

  const res = {
    id: String(raw.id || `res_${idx + 1}`),
    name: String(raw.name || (preset ? preset.name : `小居民${idx + 1}`)),
    shortLabel: String(raw.shortLabel || raw.name || (preset ? preset.shortLabel : `小居民${idx + 1}`)),
    traits,
    houseLotId: lotId,
    houseType,
    colorScheme: colorSchemeId,
    colorSchemeId,
    mood: Math.round(gpClamp(raw.mood ?? 82, 0, 100)),
    energy: Math.round(gpClamp(raw.energy ?? 86, 0, 100)),
    affinity: intimacy,
    intimacy,
    stars: Math.max(0, Math.round(Number(raw.stars ?? 3))),
    inventory: raw.inventory && !Array.isArray(raw.inventory) ? gpClone(raw.inventory) : {},
    bag: Array.isArray(raw.bag) ? gpClone(raw.bag) : [],
    memories: Array.isArray(raw.memories) ? gpClone(raw.memories) : [],
    diary: diaries,
    diaries,
    lineCache: Array.isArray(raw.lineCache) ? gpClone(raw.lineCache) : [],
    schedule: Array.isArray(raw.schedule) && raw.schedule.length > 0 ? gpClone(raw.schedule) : [],
    currentActivity: String(raw.currentActivity || 'strolling'),
    location: raw.location && typeof raw.location === 'object'
      ? gpClone(raw.location)
      : { scene: 'outdoor', house: null, x: lot.wx, y: lot.wy + 18 },
    pose: String(raw.pose || 'front'),
    sleeping: Boolean(raw.sleeping),
    holding: raw.holding || null,
    outfitRecipe: raw.outfitRecipe || raw.customAppearance || null,
    customAppearance: raw.outfitRecipe || raw.customAppearance || null,
    playerSuggestion: raw.playerSuggestion ? gpClone(raw.playerSuggestion) : null,
    giftShelf: Array.isArray(raw.giftShelf) ? gpClone(raw.giftShelf) : [],
    arrivalState: raw.arrivalState || 'settled',
    room
  };
  if (res.schedule.length === 0) res.schedule = gpMakeDefaultSchedule(res);
  return res;
}

function gpComputeFocusStars(elapsedMinutes, quickDemo) {
  if (quickDemo) return 1;
  if (elapsedMinutes < 3) return 0;
  if (elapsedMinutes < 25) return 1;
  if (elapsedMinutes < 45) return 2;
  return 3;
}

// ============================================================================
// 3. 预设岛屿状态构造器（新岛初遇 / P5.5 双人切片 / 满员四姐妹）
// ============================================================================

export function createPresetIslandState(presetName, options = {}) {
  const nowMs = Number.isFinite(options.nowMs) ? options.nowMs : Date.now();
  const clock = getGameClock(nowMs);

  if (presetName === GAMEPLAY_PRESETS.FRESH_NEW_ISLAND) {
    const firstId = options.firstResidentId || 'marina';
    const base = createDefaultSaveState({
      nowMs,
      islandName: options.islandName || '晴日麦谷岛',
      starterResidents: [firstId]
    });
    // 首次进入流程：空星星罐、一栋简朴木屋、行李箱里装着第一把椅子
    base.starJar.stars = 0;
    base.starJar.earnedToday = 0;
    base.residents[0].stars = 0;
    base.residents[0].houseType = options.houseType || 'wood_cottage';
    base.residents[0].colorScheme = 'wood_cottage_terracotta';
    base.residents[0].room.furniture = [
      { itemId: 'fireplace_brick', x: 0, y: -52, state: { lit: true } },
      { itemId: 'bed_patchwork', x: 96, y: -24 },
      { itemId: 'desk_study', x: -94, y: 24 },
      { itemId: 'star_jar', x: -102, y: -44, state: { stars: 0 } }
    ];
    base.residents[0].bag = ['flower_daisy', 'fruit_apple'];
    base.residents[0].arrivalState = 'dock_walking';
    base.residents[0].location = {
      scene: 'outdoor',
      house: null,
      x: ISLAND_LOTS.harbor_dock.arrivalSpawnWx,
      y: ISLAND_LOTS.harbor_dock.arrivalSpawnWy
    };
    base.furnitureStorage = { chair_wood: 1 };
    base.onboarding = { completed: false, step: 1 };
    return base;
  }

  if (presetName === GAMEPLAY_PRESETS.FULL_COZY_ISLAND) {
    const base = createDefaultSaveState({
      nowMs,
      islandName: options.islandName || '晴日麦谷岛',
      starterResidents: ['marina', 'asya', 'clover', 'whale']
    });
    const lv2 = getHouseIndoorLayout('main_house', 2);
    base.mainHouse.level = 2;
    base.mainHouse.furniture = gpClone(lv2.starterFurniture);
    base.starJar.stars = 10;
    base.residents.forEach((r, idx) => {
      r.stars = 4 + (idx % 2);
      r.mood = 86;
      r.energy = 88;
      r.intimacy = 42;
      r.affinity = 42;
    });
    base.relationships = {
      [gpPairKey('marina', 'asya')]: { score: 62, level: '好朋友', lastMetAt: nowMs, history: ['并排喝过洋甘菊茶'] },
      [gpPairKey('asya', 'clover')]: { score: 38, level: '熟悉', lastMetAt: nowMs, history: ['一起浇过草莓菜园'] },
      [gpPairKey('clover', 'whale')]: { score: 30, level: '熟悉', lastMetAt: nowMs, history: ['在篝火边聊过天'] },
      [gpPairKey('marina', 'whale')]: { score: 56, level: '好朋友', lastMetAt: nowMs, history: ['在窗边安静读过书'] }
    };
    base.onboarding = { completed: true, step: 8 };
    base.furnitureStorage = { lamp_banker: 1, lantern_paper: 1, vase_flowers: 1 };
    return base;
  }

  // 默认：P5.5 双人可玩切片（marina 石砌书屋 + asya 暖阳木屋 + ~16 件精选家具）
  const base = createDefaultSaveState({
    nowMs,
    islandName: options.islandName || '晴日麦谷岛',
    starterResidents: ['marina', 'asya']
  });
  base.starJar.stars = 6;
  base.residents[0].houseType = 'stone_library';
  base.residents[0].colorScheme = 'stone_library_lavender';
  base.residents[0].stars = 5;
  base.residents[0].room.furniture = [
    { itemId: 'rug_woven', x: -8, y: 20 },
    { itemId: 'bookshelf_tall', x: 0, y: -50 },
    { itemId: 'desk_study', x: -96, y: 34 },
    { itemId: 'chair_wood', x: -64, y: 36 },
    { itemId: 'hourglass_wood', x: -102, y: 22, state: { progress: 0 } },
    { itemId: 'star_jar', x: -80, y: 22, state: { stars: 5 } }
  ];
  base.residents[1].houseType = 'wood_cottage';
  base.residents[1].colorScheme = 'wood_cottage_terracotta';
  base.residents[1].stars = 4;
  base.residents[1].room.furniture = [
    { itemId: 'fireplace_brick', x: 0, y: -52, state: { lit: true } },
    { itemId: 'bed_patchwork', x: 96, y: -24 },
    { itemId: 'kettle_copper', x: -86, y: -46, state: { kettleState: 'steaming' } },
    { itemId: 'armchair_plush', x: -46, y: 18 },
    { itemId: 'table_round', x: -6, y: 20 },
    { itemId: 'snack_stand', x: 42, y: 20 }
  ];
  // 主屋精选 4 件 + 户外 4 件 -> 室内外共 16+ 件
  base.mainHouse.furniture = [
    { itemId: 'fireplace_brick', x: 0, y: -50, state: { lit: true } },
    { itemId: 'desk_study', x: -94, y: 24 },
    { itemId: 'chair_wood', x: -64, y: 26 },
    { itemId: 'kettle_copper', x: 88, y: -44, state: { kettleState: 'steaming' } },
    { itemId: 'star_jar', x: -96, y: 14, state: { stars: 6 } }
  ];
  base.relationships = {
    [gpPairKey('marina', 'asya')]: { score: 28, level: '熟悉', lastMetAt: nowMs, history: ['刚成为邻居，一起烤过火'] }
  };
  base.furnitureStorage = { lamp_banker: 1, cushion_floor: 1, plant_potted: 1 };
  base.onboarding = { completed: true, step: 8 };
  return base;
}

// ============================================================================
// 4. 核心引擎工厂：createGameplayEngine(hooks)
// ============================================================================

export function createGameplayEngine(hooks = {}) {
  const nowFn = typeof hooks.now === 'function' ? hooks.now : () => Date.now();
  const nameLookup = gpBuildNameLookup();
  const listeners = new Set();

  // 运行期引擎状态
  let state = null;
  let controlMode = 'hands_off'; // 'takeover' | 'hands_off'
  let activeResidentId = null;
  let weather = 'sunny';
  let lastInteractionAtMs = nowFn();
  let focusSession = {
    active: false,
    residentId: null,
    startedAtRealMs: 0,
    plannedMinutes: 25,
    plannedDurationMs: 25 * 60000,
    elapsedMs: 0,
    progress: 0,
    onBreak: false,
    breakTriggered: false,
    timerFurnitureKind: 'hourglass_wood',
    ambiencePreset: 'campfire',
    focusModeMixTarget: 0
  };
  const forageCooldowns = new Map(); // spotId -> readyAtMs
  let simAccumSec = 0;

  // 内部世界接口 + 大脑调度器
  const lineCache = hooks.lineCache || new LineCache({ now: nowFn });
  let worldInterface = null;
  let brainScheduler = null;

  function gpNotify(eventName, payload) {
    if (typeof hooks.onEvent === 'function') {
      try { hooks.onEvent(eventName, payload); } catch (_) {}
    }
    const namedHook = hooks['on' + eventName.charAt(0).toUpperCase() + eventName.slice(1)];
    if (typeof namedHook === 'function') {
      try { namedHook(payload); } catch (_) {}
    }
    for (const fn of listeners) {
      try { fn(eventName, payload); } catch (_) {}
    }
  }

  function gpFindResident(residentId) {
    if (!state || !Array.isArray(state.residents)) return null;
    if (!residentId) return state.residents.find((r) => r.id === activeResidentId) || state.residents[0] || null;
    return state.residents.find((r) => r.id === residentId) || null;
  }

  function gpGetSpaceRecord(spaceId) {
    if (!state) return null;
    if (spaceId === 'main_house') {
      const lv = state.mainHouse.level || 1;
      const hDef = HOUSE_TYPES.main_house.levels[lv] || HOUSE_TYPES.main_house.levels[1];
      return {
        spaceId: 'main_house',
        kind: 'indoor',
        houseType: 'main_house',
        level: lv,
        ownerId: null,
        maxFurniture: hDef.maxFurniture || 16,
        layout: hDef.indoor,
        furniture: state.mainHouse.furniture,
        roomRef: state.mainHouse
      };
    }
    if (spaceId === 'outdoor' || spaceId === 'island') {
      return {
        spaceId: 'outdoor',
        kind: 'outdoor',
        houseType: null,
        level: 1,
        ownerId: null,
        maxFurniture: 48,
        layout: null,
        furniture: state.outdoorFurniture,
        roomRef: null
      };
    }
    const cleanId = String(spaceId || '').replace(/^cottage:/, '');
    const res = state.residents.find((r) => r.id === cleanId || r.houseLotId === cleanId);
    if (!res) return null;
    const layout = getHouseIndoorLayout(res.houseType, 1);
    return {
      spaceId: res.id,
      kind: 'indoor',
      houseType: res.houseType,
      level: 1,
      ownerId: res.id,
      maxFurniture: 20,
      layout,
      furniture: res.room.furniture,
      roomRef: res.room
    };
  }

  function gpSyncStarJarVisuals() {
    if (!state) return;
    const totalStars = state.starJar.stars;
    const syncList = (list, count) => {
      if (!Array.isArray(list)) return;
      for (const f of list) {
        if (f && f.itemId === 'star_jar') {
          if (!f.state) f.state = {};
          f.state.stars = count;
        }
      }
    };
    syncList(state.mainHouse.furniture, totalStars);
    syncList(state.outdoorFurniture, totalStars);
    for (const r of state.residents) {
      syncList(r.room.furniture, r.stars);
    }
  }

  function gpSyncTimerFurniture(progress, lit) {
    if (!state) return;
    const kinds = new Set(['hourglass_wood', 'candle_timer', 'clock_tomato']);
    const applyTo = (list) => {
      if (!Array.isArray(list)) return;
      for (const f of list) {
        if (f && kinds.has(f.itemId)) {
          if (!f.state) f.state = {};
          f.state.progress = Number(gpClamp(progress, 0, 1).toFixed(3));
          if (f.itemId === 'candle_timer') f.state.lit = Boolean(lit);
        }
      }
    };
    applyTo(state.mainHouse.furniture);
    for (const r of state.residents) applyTo(r.room.furniture);
  }

  function gpSyncKettleState(kettleState) {
    if (!state) return;
    const applyTo = (list) => {
      if (!Array.isArray(list)) return;
      for (const f of list) {
        if (f && f.itemId === 'kettle_copper') {
          if (!f.state) f.state = {};
          f.state.kettleState = kettleState;
        }
      }
    };
    applyTo(state.mainHouse.furniture);
    for (const r of state.residents) applyTo(r.room.furniture);
  }

  function gpSyncDisplayFurniture(resident) {
    if (!state) return;
    const photoCount = state.photoWall.length;
    const syncPhotos = (list) => {
      for (const f of list || []) {
        if (f.itemId === 'photo_wall') {
          if (!f.state) f.state = {};
          f.state.photos = photoCount;
        }
      }
    };
    syncPhotos(state.mainHouse.furniture);
    for (const r of state.residents) {
      syncPhotos(r.room.furniture);
      const gCount = r.giftShelf.length;
      for (const f of r.room.furniture || []) {
        if (f.itemId === 'gift_shelf') {
          if (!f.state) f.state = {};
          f.state.gifts = gCount;
        }
      }
    }
    if (resident) {
      for (const f of state.mainHouse.furniture || []) {
        if (f.itemId === 'gift_shelf') {
          if (!f.state) f.state = {};
          f.state.gifts = state.residents.reduce((acc, r) => acc + r.giftShelf.length, 0);
        }
      }
    }
  }

  function gpGetRelationRecord(idA, idB) {
    const key = gpPairKey(idA, idB);
    if (!state.relationships[key]) {
      state.relationships[key] = { score: 10, level: '认识', lastMetAt: 0, history: [] };
    }
    return state.relationships[key];
  }

  function gpAdjustRelation(idA, idB, delta, note) {
    const rec = gpGetRelationRecord(idA, idB);
    const prevLevel = rec.level || relationLevelFromScore(rec.score);
    rec.score = Math.round(gpClamp((Number(rec.score) || 0) + delta, 0, 100));
    rec.level = relationLevelFromScore(rec.score);
    rec.lastMetAt = nowFn();
    if (note) {
      if (!Array.isArray(rec.history)) rec.history = [];
      rec.history.push(note);
      if (rec.history.length > 20) rec.history.shift();
    }
    const leveledUp = getRelationTierIndex(rec.level) > getRelationTierIndex(prevLevel);
    if (leveledUp) {
      const rA = gpFindResident(idA);
      const rB = gpFindResident(idB);
      if (rec.level === '挚友') {
        if (rA) gpAddInventory(rA.inventory, 'keepsake_bestie_badge', 1);
        if (rB) gpAddInventory(rB.inventory, 'keepsake_bestie_badge', 1);
      }
      worldInterface.pushEvent({
        type: 'relation_up',
        actor: idA,
        target: idB,
        data: { with: idB, peerName: rB?.shortLabel || idB, level: rec.level }
      });
      gpNotify('relationUp', { residentAId: idA, residentBId: idB, prevLevel, level: rec.level, score: rec.score });
    }
    return { ...rec, leveledUp, prevLevel };
  }

  // 把引擎规范存档态投影为 WorldInterface 所需的 0..1 快照世界状态
  function gpBuildAgentWorldState() {
    const clock = getGameClock(nowFn());
    const day = gpDayNumberFromCreated(state.createdAt, clock.timestamp);
    const relMap = {};
    for (const [k, rec] of Object.entries(state.relationships || {})) {
      relMap[k] = rec.level || relationLevelFromScore(rec.score || 0);
    }

    // 扁平化室内外家具供 WorldInterface 按房间/半径自动裁剪
    const flatFurniture = [];
    const pushFurnList = (list, scene, house) => {
      for (const f of list || []) {
        const def = FURNITURE_CATALOG[f.itemId];
        flatFurniture.push({
          id: f.uid || f.itemId,
          kind: f.itemId,
          scene,
          house,
          x: f.x,
          y: f.y,
          affords: def ? def.affords : ['use'],
          state: f.state?.occupiedBy ? 'occupied' : (f.state?.kettleState || (f.state?.lit ? 'lit' : 'free'))
        });
      }
    };
    pushFurnList(state.outdoorFurniture, 'outdoor', null);
    pushFurnList(state.mainHouse.furniture, 'indoor', 'main_house');
    for (const r of state.residents) {
      pushFurnList(r.room.furniture, 'indoor', r.id);
    }

    const shopUnsold = (state.shop?.items || [])
      .filter((it) => !it.sold)
      .map((it) => ({
        id: it.itemId,
        price: it.starCost,
        name: it.name,
        category: it.kind,
        isGift: it.kind === 'gift',
        preferredTraits: it.favTraits || []
      }));

    const itemPrices = {};
    for (const it of shopUnsold) itemPrices[it.id] = it.price;

    return {
      time: {
        clock: clock.formattedTime,
        day,
        season: gpSeasonFromMonth(clock.month),
        weather,
        daylight: clock.period
      },
      sceneMode: 'outdoor',
      residents: state.residents.map((r) => ({
        id: r.id,
        name: r.shortLabel || r.name,
        traits: r.traits,
        mood: gpClamp(r.mood / 100, 0, 1),
        energy: gpClamp(r.energy / 100, 0, 1),
        stars: r.stars,
        x: r.location.x,
        y: r.location.y,
        location: { scene: r.location.scene, house: r.location.house, near: r.currentActivity },
        pose: r.pose,
        holding: r.holding,
        doing: r.currentActivity,
        inventory: [...r.bag, ...gpInventoryToList(r.inventory)],
        memories: r.memories,
        playerSuggestion: r.playerSuggestion
      })),
      furniture: flatFurniture,
      relationships: relMap,
      player: {
        focus_session: {
          active: focusSession.active,
          elapsed_min: Math.floor(focusSession.elapsedMs / 60000),
          planned_min: focusSession.plannedMinutes
        },
        last_interaction_min_ago: Math.max(0, Math.floor((nowFn() - lastInteractionAtMs) / 60000))
      },
      shop_today: shopUnsold,
      itemPrices
    };
  }

  // WorldInterface 执行校验后动作时的世界副作用钩子
  const brainWorldHooks = {
    say: (rid, act) => {
      gpNotify('residentSay', { residentId: rid, text: act.text, emote: act.emote || '开心' });
      return { spoken: act.text };
    },
    emote: (rid, act) => {
      gpNotify('residentEmote', { residentId: rid, emote: act.emote, quiet: Boolean(act.quiet) });
      return { emote: act.emote };
    },
    go_to: (rid, act) => {
      const r = gpFindResident(rid);
      if (r) {
        r.currentActivity = `going_to:${act.target}`;
        if (ISLAND_LOTS[act.target]) {
          r.location = { scene: 'outdoor', house: null, x: ISLAND_LOTS[act.target].wx, y: ISLAND_LOTS[act.target].wy };
        }
      }
      return { target: act.target };
    },
    use: (rid, act) => {
      const r = gpFindResident(rid);
      if (r) {
        r.currentActivity = `${act.action}:${act.furniture_id}`;
        if (act.action === 'sit' || act.action === 'read' || act.action === 'nap') r.pose = 'sit';
        r.mood = Math.round(gpClamp(r.mood + 2, 0, 100));
      }
      return { used: act.furniture_id, action: act.action };
    },
    buy: (rid, act) => {
      return gpExecuteResidentPurchase(rid, act.item_id, { fromBrainAction: true });
    },
    gift: (rid, act) => {
      const sender = gpFindResident(rid);
      const receiver = gpFindResident(act.to);
      if (sender && receiver && gpConsumeInventory(sender.inventory, act.item_id, 1)) {
        const entry = {
          itemId: act.item_id,
          from: sender.id,
          fromName: sender.shortLabel || sender.name,
          message: `来自 ${state.islandName} 的 ${sender.shortLabel || sender.name}`,
          receivedAt: nowFn()
        };
        receiver.giftShelf.push(entry);
        gpAddInventory(receiver.inventory, act.item_id, 1);
        gpSyncDisplayFurniture(receiver);
        gpAdjustRelation(sender.id, receiver.id, 6, `${entry.fromName}送了${nameLookup[act.item_id] || act.item_id}`);
        return entry;
      }
      return null;
    },
    visit: (rid, act) => {
      const visitor = gpFindResident(rid);
      const host = gpFindResident(act.resident_id);
      if (visitor && host) {
        visitor.location = { scene: 'indoor', house: host.id, x: 0, y: 40 };
        visitor.currentActivity = `visiting:${host.id}`;
        gpAdjustRelation(visitor.id, host.id, 5, `${visitor.shortLabel}去${host.shortLabel}小屋串门`);
      }
      return { visited: act.resident_id };
    },
    set_plan: (rid, act) => {
      const r = gpFindResident(rid);
      if (r && Array.isArray(act.blocks)) r.schedule = gpClone(act.blocks);
      return { blocks: act.blocks.length };
    },
    write_diary: (rid, act) => {
      const r = gpFindResident(rid);
      if (r) {
        const clock = getGameClock(nowFn());
        const entry = {
          id: gpUid('diary'),
          dateKey: clock.dateKey,
          day: gpDayNumberFromCreated(state.createdAt, clock.timestamp),
          mood: act.mood || '平静',
          text: act.text,
          createdAt: clock.timestamp,
          read: false
        };
        r.diaries.push(entry);
        if (r.diaries.length > 60) r.diaries.shift();
        gpNotify('diaryWritten', { residentId: rid, entry });
        return entry;
      }
      return null;
    }
  };

  worldInterface = new WorldInterface({
    getWorldState: () => gpBuildAgentWorldState(),
    lineCache,
    nameLookup,
    now: nowFn
  });
  const ruleBrain = new RuleBrain({ lineCache, worldInterface, nameLookup, now: nowFn });
  brainScheduler = new BrainScheduler({
    worldInterface,
    lineCache,
    ruleBrain,
    worldHooks: brainWorldHooks,
    dailyBudget: hooks.dailyBudget ?? 18,
    timeoutMs: hooks.timeoutMs ?? 20000,
    now: nowFn
  });

  function gpHydrateState(rawState) {
    const base = gpClone(rawState);
    base.mainHouse.furniture = gpEnsureFurnitureUid(base.mainHouse.furniture);
    base.outdoorFurniture = gpEnsureFurnitureUid(base.outdoorFurniture);
    base.residents = (base.residents || []).slice(0, 4).map((r, i) => gpHydrateResident(r, i));
    if (!base.furnitureStorage || typeof base.furnitureStorage !== 'object') base.furnitureStorage = {};
    if (!base.islandInventory || typeof base.islandInventory !== 'object') base.islandInventory = {};
    if (!base.unlockedThemes || typeof base.unlockedThemes !== 'object') {
      base.unlockedThemes = {};
      for (const k of Object.keys(WALL_FLOOR_THEMES)) base.unlockedThemes[k] = true;
    }
    if (!Array.isArray(base.photoWall)) base.photoWall = [];
    if (!base.mailbox) base.mailbox = { unread: false, letters: [] };
    if (!base.relationships) base.relationships = {};
    state = base;
    activeResidentId = state.residents[0]?.id || null;
    gpSyncStarJarVisuals();
    gpSyncDisplayFurniture();

    // 恢复已保存的 LineCache
    if (state.agentBrainState) {
      brainScheduler.importState(state.agentBrainState);
    }
    return state;
  }

  // 初始状态加载
  const initialPreset = hooks.preset || GAMEPLAY_PRESETS.PLAYABLE_SLICE_P55;
  gpHydrateState(hooks.initialState || createPresetIslandState(initialPreset, { nowMs: nowFn() }));

  // ==========================================================================
  // 子系统 1：预设切换 / 看护者控制模式 / 新居民入住与邮筒预告
  // ==========================================================================

  function applyPreset(presetName, options = {}) {
    const fresh = createPresetIslandState(presetName, { ...options, nowMs: options.nowMs ?? nowFn() });
    focusSession.active = false;
    focusSession.focusModeMixTarget = 0;
    controlMode = presetName === GAMEPLAY_PRESETS.FRESH_NEW_ISLAND ? 'takeover' : 'hands_off';
    gpHydrateState(fresh);
    gpNotify('presetApplied', { presetName, residents: state.residents.map((r) => r.id) });
    return getState();
  }

  function setControlMode(mode, residentId) {
    const next = mode === 'takeover' ? 'takeover' : 'hands_off';
    controlMode = next;
    if (residentId && gpFindResident(residentId)) activeResidentId = residentId;
    gpNotify('controlModeChanged', { controlMode, activeResidentId });
    return { controlMode, activeResidentId };
  }

  function selectResident(residentId) {
    const r = gpFindResident(residentId);
    if (!r) return null;
    activeResidentId = r.id;
    gpNotify('residentSelected', { residentId: r.id });
    return r;
  }

  function scheduleNextResidentLetter() {
    if (state.residents.length >= 4) {
      return { ok: false, reason: 'island_full', message: '小岛上已经住满 4 位小伙伴啦～' };
    }
    const existingIds = new Set(state.residents.map((r) => r.id));
    const nextPreset = RESIDENT_PRESET_LIST.find((p) => !existingIds.has(p.id));
    if (!nextPreset) return { ok: false, reason: 'no_remaining_preset' };

    const letterId = `arrival_notice_${nextPreset.id}`;
    if (state.mailbox.letters.some((l) => l.id === letterId)) {
      return { ok: true, alreadySent: true, presetId: nextPreset.id };
    }
    const letter = {
      id: letterId,
      itemId: 'letter_arrival',
      kind: 'arrival_notice',
      candidatePresetId: nextPreset.id,
      from: nextPreset.shortLabel || nextPreset.name,
      title: `来自${nextPreset.shortLabel || nextPreset.name}的入住预告信`,
      body: nextPreset.arrivalLetter,
      receivedAt: nowFn(),
      read: false
    };
    state.mailbox.letters.unshift(letter);
    state.mailbox.unread = true;
    for (const f of state.outdoorFurniture) {
      if (f.itemId === 'mailbox_home') {
        if (!f.state) f.state = {};
        f.state.flagUp = true;
      }
    }
    gpNotify('mailboxLetterArrived', { letter });
    return { ok: true, letter };
  }

  function welcomeNewResident(config = {}) {
    if (state.residents.length >= 4) {
      return { ok: false, code: 'MAX_RESIDENTS', message: '初版小岛最多同住 4 位居民哦。' };
    }
    const existingIds = new Set(state.residents.map((r) => r.id));
    const preset = config.presetId
      ? RESIDENT_PRESETS[config.presetId]
      : RESIDENT_PRESET_LIST.find((p) => !existingIds.has(p.id));

    const id = String(config.id || (preset && !existingIds.has(preset.id) ? preset.id : `resident_${state.residents.length + 1}`));
    if (existingIds.has(id)) {
      return { ok: false, code: 'DUPLICATE_RESIDENT_ID', message: `居民 ${id} 已经住在岛上啦。` };
    }

    const usedLots = new Set(state.residents.map((r) => r.houseLotId));
    const lotId = RESIDENT_LOT_IDS.find((l) => !usedLots.has(l)) || RESIDENT_LOT_IDS[state.residents.length];
    const traits = Array.isArray(config.traits) && config.traits.length >= 1
      ? config.traits.slice(0, 2)
      : (preset ? preset.traits.slice() : ['热心', '浪漫']);
    const houseType = HOUSE_TYPES[config.houseType]
      ? config.houseType
      : (preset ? preset.defaultHouseType : recommendHouseForTraits(traits));
    const usedSchemes = state.residents.filter((r) => r.houseType === houseType).map((r) => r.colorSchemeId);
    const colorSchemeId = config.colorSchemeId || pickDistinctColorScheme(houseType, usedSchemes);
    const indoor = getHouseIndoorLayout(houseType, 1);
    const hType = HOUSE_TYPES[houseType] || HOUSE_TYPES.wood_cottage;
    const theme = hType.colorSchemeThemes?.[colorSchemeId] || {};

    const starterBagMap = {};
    (preset?.starterBag || ['flower_daisy', 'fruit_apple']).forEach((it) => gpAddInventory(starterBagMap, it, 1));

    const newRes = gpHydrateResident({
      id,
      name: config.name || (preset ? preset.name : `新居民${state.residents.length + 1}`),
      shortLabel: config.shortLabel || config.name || (preset ? preset.shortLabel : `新居民`),
      traits,
      houseLotId: lotId,
      houseType,
      colorSchemeId,
      mood: 88,
      energy: 90,
      intimacy: 20,
      stars: 3,
      inventory: starterBagMap,
      bag: ['flower_clover'],
      outfitRecipe: config.outfitRecipe || null,
      arrivalState: 'dock_walking',
      location: {
        scene: 'outdoor',
        house: null,
        x: ISLAND_LOTS.harbor_dock.arrivalSpawnWx,
        y: ISLAND_LOTS.harbor_dock.arrivalSpawnWy
      },
      room: {
        wallpaper: theme.wallpaper || indoor.defaultWallpaper,
        floor: theme.floor || indoor.defaultFloor,
        furniture: gpClone(indoor.starterFurniture)
      }
    }, state.residents.length);

    state.residents.push(newRes);
    gpSyncStarJarVisuals();
    worldInterface.pushEvent({
      type: 'moved_in',
      actor: newRes.id,
      target: 'all',
      data: { residentId: newRes.id, residentName: newRes.shortLabel }
    });
    gpNotify('residentArrived', { resident: newRes, dock: ISLAND_LOTS.harbor_dock });
    return { ok: true, resident: newRes };
  }

  // ==========================================================================
  // 子系统 2：专注陪伴模式（真实现实时钟时间戳、零惩罚、8 颗每日上限）
  // ==========================================================================

  function startFocusSession(opts = {}) {
    const res = gpFindResident(opts.residentId);
    if (!res) return { ok: false, error: '没有可陪伴的居民' };
    const startMs = Number.isFinite(opts.nowMs) ? opts.nowMs : nowFn();
    const plannedMinutes = Math.max(1, Math.min(180, Number(opts.plannedMinutes ?? 25)));
    const timerFurnitureKind = ['hourglass_wood', 'candle_timer', 'clock_tomato'].includes(opts.timerFurnitureKind)
      ? opts.timerFurnitureKind
      : 'hourglass_wood';

    // 将陪伴居民移动至书桌位置
    const desk = res.room.furniture.find((f) => f.itemId === 'desk_study')
      || state.mainHouse.furniture.find((f) => f.itemId === 'desk_study');
    const targetHouse = res.room.furniture.some((f) => f.itemId === 'desk_study') ? res.id : 'main_house';
    res.location = {
      scene: 'indoor',
      house: targetHouse,
      x: desk ? desk.x : -94,
      y: desk ? desk.y + 8 : 26
    };
    res.pose = 'sit';
    res.sleeping = false;
    res.currentActivity = 'focus_companion';

    focusSession = {
      active: true,
      residentId: res.id,
      startedAtRealMs: startMs,
      plannedMinutes,
      plannedDurationMs: plannedMinutes * 60000,
      elapsedMs: 0,
      progress: 0,
      onBreak: false,
      breakTriggered: false,
      timerFurnitureKind,
      ambiencePreset: opts.ambiencePreset || 'campfire',
      focusModeMixTarget: 1.0
    };

    gpSyncTimerFurniture(0, true);
    gpSyncKettleState('brewing');
    worldInterface.pushEvent({
      type: 'focus_started',
      actor: 'player',
      target: res.id,
      data: { planned_min: plannedMinutes, timer: timerFurnitureKind }
    });
    gpNotify('focusStarted', { ...focusSession });
    return { ok: true, session: { ...focusSession } };
  }

  function triggerFocusBreak() {
    if (!focusSession.active) return { ok: false, error: '当前没有进行中的专注会话' };
    focusSession.onBreak = true;
    focusSession.breakTriggered = true;
    const res = gpFindResident(focusSession.residentId);
    if (res) {
      res.currentActivity = 'focus_break_stretch';
      res.pose = 'front';
    }
    gpSyncKettleState('steaming');
    worldInterface.pushEvent({
      type: 'focus_break',
      actor: 'world',
      target: focusSession.residentId,
      data: { elapsed_min: Math.round(focusSession.elapsedMs / 60000) }
    });
    const payload = {
      residentId: focusSession.residentId,
      kettleState: 'steaming',
      message: `${res?.shortLabel || '她'}伸了个软绵绵的懒腰，铜水壶冒出热气提示该歇会儿啦～`
    };
    gpNotify('focusBreak', payload);
    return { ok: true, ...payload };
  }

  function completeFocusSession(opts = {}) {
    if (!focusSession.active) return { ok: false, error: '当前没有进行中的专注会话' };
    const endMs = Number.isFinite(opts.nowMs) ? opts.nowMs : nowFn();
    const elapsedMs = Math.max(focusSession.elapsedMs, Math.max(0, endMs - focusSession.startedAtRealMs));
    const elapsedMin = Math.round(elapsedMs / 60000);
    const res = gpFindResident(focusSession.residentId);

    const clock = getGameClock(endMs);
    if (state.starJar.lastEarnDate !== clock.dateKey) {
      state.starJar.earnedToday = 0;
      state.starJar.lastEarnDate = clock.dateKey;
    }

    const rawStars = gpComputeFocusStars(opts.quickDemo ? 3 : elapsedMin, Boolean(opts.quickDemo));
    const dailyCap = state.starJar.dailyCap || FOCUS_DAILY_STAR_CAP;
    const remainingCap = Math.max(0, dailyCap - state.starJar.earnedToday);
    const starsEarned = Math.min(rawStars, remainingCap);

    state.starJar.stars += starsEarned;
    state.starJar.earnedToday += starsEarned;
    if (res) {
      res.stars += starsEarned;
      res.mood = Math.round(gpClamp(res.mood + (starsEarned > 0 ? 8 : 3), 0, 100));
      res.intimacy = Math.round(gpClamp(res.intimacy + (starsEarned > 0 ? 4 : 1), 0, 100));
      res.affinity = res.intimacy;
      res.currentActivity = 'focus_finished';
      res.pose = 'front';
    }
    state.focusStats.totalMinutes += Math.max(opts.quickDemo ? 3 : 0, elapsedMin);
    if (!opts.stoppedEarly || starsEarned > 0) state.focusStats.sessionsCompleted += 1;

    const finishedSnapshot = {
      residentId: focusSession.residentId,
      elapsedMin,
      plannedMinutes: focusSession.plannedMinutes,
      starsEarned,
      cappedToday: state.starJar.earnedToday >= dailyCap,
      dailyEarned: state.starJar.earnedToday,
      dailyCap,
      residentStars: res ? res.stars : 0,
      starJarTotal: state.starJar.stars,
      stoppedEarly: Boolean(opts.stoppedEarly)
    };

    focusSession.active = false;
    focusSession.onBreak = false;
    focusSession.progress = opts.stoppedEarly ? focusSession.progress : 1;
    focusSession.focusModeMixTarget = 0;

    gpSyncTimerFurniture(focusSession.progress, false);
    gpSyncKettleState('cold');
    gpSyncStarJarVisuals();

    worldInterface.pushEvent({
      type: 'focus_ended',
      actor: 'player',
      target: finishedSnapshot.residentId,
      data: { elapsed_min: elapsedMin, planned_min: finishedSnapshot.plannedMinutes, stars: starsEarned }
    });
    if (starsEarned > 0) {
      worldInterface.pushEvent({
        type: 'stars_earned',
        actor: 'world',
        target: finishedSnapshot.residentId,
        data: { amount: starsEarned }
      });
    }
    gpNotify('focusCompleted', finishedSnapshot);
    return { ok: true, ...finishedSnapshot };
  }

  function tickFocusSession(nowMs) {
    if (!focusSession.active) return { active: false, progress: focusSession.progress, focusModeMixTarget: 0 };
    const realNow = Number.isFinite(nowMs) ? nowMs : nowFn();
    const elapsedMs = Math.max(0, realNow - focusSession.startedAtRealMs);
    const progress = gpClamp(elapsedMs / Math.max(1000, focusSession.plannedDurationMs), 0, 1);
    focusSession.elapsedMs = elapsedMs;
    focusSession.progress = progress;
    gpSyncTimerFurniture(progress, true);

    if (progress >= 0.5 && !focusSession.breakTriggered && focusSession.plannedMinutes >= 15) {
      triggerFocusBreak();
    }
    if (progress >= 1.0) {
      const done = completeFocusSession({ nowMs: realNow });
      return { active: false, completed: true, result: done, progress: 1, focusModeMixTarget: 0 };
    }

    return {
      active: true,
      residentId: focusSession.residentId,
      progress,
      elapsedMin: Math.floor(elapsedMs / 60000),
      plannedMinutes: focusSession.plannedMinutes,
      onBreak: focusSession.onBreak,
      timerFurnitureKind: focusSession.timerFurnitureKind,
      focusModeMixTarget: focusSession.focusModeMixTarget
    };
  }

  // ==========================================================================
  // 子系统 3：岛上小摊（她自己花星星！玩家只能提建议 & 收拾小包）
  // ==========================================================================

  function ensureDailyShopFresh(nowMs) {
    const clock = getGameClock(nowMs ?? nowFn());
    if (!state.shop || state.shop.dateKey !== clock.dateKey) {
      const owned = [];
      (state.mainHouse.furniture || []).forEach((f) => owned.push(f.itemId));
      state.residents.forEach((r) => (r.room.furniture || []).forEach((f) => owned.push(f.itemId)));
      state.shop = {
        dateKey: clock.dateKey,
        items: generateDailyShopItems(clock.dateKey, { ownedFurniture: owned })
      };
      if (state.starJar.lastEarnDate !== clock.dateKey) {
        state.starJar.earnedToday = 0;
        state.starJar.lastEarnDate = clock.dateKey;
      }
      worldInterface.pushEvent({
        type: 'shop_restocked',
        actor: 'shop',
        target: 'all',
        data: { dateKey: clock.dateKey, items: state.shop.items.map((x) => x.itemId) }
      });
    }
    return state.shop;
  }

  // 严格保护「花钱的是她」设计支柱：拒绝玩家直接代买
  function playerAttemptDirectBuy(itemId) {
    return {
      ok: false,
      code: 'RESIDENT_ONLY_PURCHASE',
      itemId,
      message: '星星罐里的星星由她自己按喜好来花哦，你可以贴心愿签建议她去看看～'
    };
  }

  async function suggestShopItem(residentId, itemId, note) {
    const res = gpFindResident(residentId);
    if (!res) return { ok: false, error: '找不到该居民' };
    ensureDailyShopFresh();
    const slot = state.shop.items.find((it) => it.itemId === itemId);
    const label = slot?.name || nameLookup[itemId] || itemId;
    const text = note || `去小摊看看「${label}」吧`;
    res.playerSuggestion = { itemId, item_id: itemId, text, setAt: nowFn() };
    if (slot) slot.suggestedFor = res.id;
    lastInteractionAtMs = nowFn();

    const brainRes = await brainScheduler.triggerUserInteraction(res.id, {
      type: 'suggestion',
      actor: 'player',
      data: { item: itemId, item_id: itemId, text }
    });
    gpNotify('shopSuggested', { residentId: res.id, itemId, text });
    return { ok: true, suggestion: res.playerSuggestion, brainResult: brainRes };
  }

  async function packResidentBag(residentId, itemIds = []) {
    const res = gpFindResident(residentId);
    if (!res) return { ok: false, error: '找不到该居民' };
    const packed = [];
    for (const itemId of (Array.isArray(itemIds) ? itemIds : [itemIds])) {
      if (!itemId) continue;
      if (gpConsumeInventory(state.islandInventory, itemId, 1) || gpConsumeInventory(res.inventory, itemId, 1)) {
        res.bag.push(itemId);
        packed.push(itemId);
      } else if (ITEMS_CATALOG[itemId]) {
        // 若直接传入已拥有物品名但尚未消费，仅允许已持有的物品；测试也可先放入 inventory
        continue;
      }
    }
    if (packed.length === 0) {
      return { ok: false, code: 'NO_AVAILABLE_ITEMS', message: '背包里还没有可以装进出门小包的物品。' };
    }
    res.mood = Math.round(gpClamp(res.mood + 5, 0, 100));
    lastInteractionAtMs = nowFn();
    const brainRes = await brainScheduler.triggerUserInteraction(res.id, {
      type: 'bag_packed',
      actor: 'player',
      data: { item: packed[0], items: packed }
    });
    gpNotify('bagPacked', { residentId: res.id, packed, bag: res.bag.slice() });
    return { ok: true, packed, bag: res.bag.slice(), brainResult: brainRes };
  }

  function gpExecuteResidentPurchase(residentId, itemId, opts = {}) {
    const res = gpFindResident(residentId);
    if (!res) return { ok: false, error: '找不到居民' };
    ensureDailyShopFresh();
    const slot = state.shop.items.find((it) => it.itemId === itemId && !it.sold);
    if (!slot) return { ok: false, code: 'ITEM_NOT_IN_SHOP', error: '今日货架没有该待售商品' };
    if (res.stars < slot.starCost) return { ok: false, code: 'INSUFFICIENT_STARS', error: '星星不足' };

    res.stars -= slot.starCost;
    state.starJar.stars = Math.max(0, state.starJar.stars - slot.starCost);
    slot.sold = true;
    slot.boughtBy = res.id;

    let placement = null;
    if (slot.kind === 'furniture') {
      if (opts.autoPlace) {
        placement = placeFurniture(res.id, slot.itemId, null, null, { skipCritique: true });
      } else {
        gpAddInventory(state.furnitureStorage, slot.itemId, 1);
      }
    } else if (slot.kind === 'wallpaper' || slot.kind === 'floor') {
      state.unlockedThemes[slot.itemId] = true;
    } else {
      gpAddInventory(res.inventory, slot.itemId, 1);
    }

    res.mood = Math.round(gpClamp(res.mood + 8, 0, 100));
    res.memories.push({
      day: gpDayNumberFromCreated(state.createdAt, nowFn()),
      type: 'purchased',
      item: slot.itemId,
      text: `在小摊用星星买下了${slot.name}`
    });
    if (res.memories.length > 30) res.memories.shift();
    if (res.playerSuggestion?.itemId === slot.itemId) res.playerSuggestion = null;

    gpSyncStarJarVisuals();
    worldInterface.pushEvent({
      type: 'purchased',
      actor: res.id,
      target: res.id,
      data: { item: slot.itemId, item_id: slot.itemId, price: slot.starCost, asGiftFor: opts.asGiftFor || null }
    });
    gpNotify('residentPurchased', { residentId: res.id, slot, placement, asGiftFor: opts.asGiftFor || null });
    return { ok: true, slot, placement, remainingStars: res.stars };
  }

  function residentBrowseShop(residentId, opts = {}) {
    const res = gpFindResident(residentId);
    if (!res) return { ok: false, error: '找不到该居民' };
    ensureDailyShopFresh();
    const unsold = state.shop.items.filter((it) => !it.sold);
    if (unsold.length === 0) {
      return { ok: true, bought: false, reason: '今日小摊已经卖空啦', line: '小摊今天好热闹，货物都被大家挑光啦～' };
    }

    res.location = { scene: 'outdoor', house: null, x: ISLAND_LOTS.shop_stall.wx, y: ISLAND_LOTS.shop_stall.wy + 12 };
    res.currentActivity = 'browsing_shop';

    const worldSnap = worldInterface.snapshot(res.id);
    const shopCandidates = unsold.map((it) => ({
      id: it.itemId,
      price: it.starCost,
      name: it.name,
      category: it.kind,
      isGift: it.kind === 'gift',
      preferredTraits: it.favTraits || []
    }));

    const decision = ruleBrain.decideShopPurchase(
      {
        ...res,
        inventory: [...res.bag, ...gpInventoryToList(res.inventory)],
        ownedFurniture: res.room.furniture.map((f) => f.itemId)
      },
      shopCandidates,
      gpBuildAgentWorldState(),
      { snapshot: worldSnap, suggestion: res.playerSuggestion }
    );

    if (!decision.shouldBuy || !decision.itemId) {
      return { ok: true, bought: false, decision, line: decision.line };
    }

    const purchase = gpExecuteResidentPurchase(res.id, decision.itemId, {
      autoPlace: Boolean(opts.autoPlace),
      asGiftFor: decision.asGiftFor
    });
    if (!purchase.ok) {
      return { ok: false, bought: false, decision, error: purchase.error };
    }

    gpNotify('residentSay', { residentId: res.id, text: decision.line, emote: '开心' });
    return {
      ok: true,
      bought: true,
      itemId: decision.itemId,
      itemName: purchase.slot.name,
      price: purchase.slot.starCost,
      influencedBySuggestion: decision.influencedBySuggestion,
      asGiftFor: decision.asGiftFor,
      line: decision.line,
      remainingStars: purchase.remainingStars,
      placement: purchase.placement
    };
  }

  // ==========================================================================
  // 子系统 4：室内外家具摆放、墙纸地板主题、主屋升级、舒适度与女儿评价
  // ==========================================================================

  function computeSpaceComfort(spaceId) {
    const sp = gpGetSpaceRecord(spaceId);
    if (!sp) return { score: 0, itemCount: 0, favoriteMatches: 0 };
    const owner = sp.ownerId ? gpFindResident(sp.ownerId) : null;
    const ownerTraits = owner ? owner.traits : [];

    let score = 20;
    let favoriteMatches = 0;
    let hasLight = false;
    let hasSeat = false;
    const seenKinds = new Set();

    for (const pf of sp.furniture) {
      const def = FURNITURE_CATALOG[pf.itemId];
      if (!def) continue;
      const isUnique = !seenKinds.has(pf.itemId);
      seenKinds.add(pf.itemId);
      score += isUnique ? Math.round((def.moodBonus + def.energyBonus) * 0.55) : 2;
      if (def.lightSource) hasLight = true;
      if (def.isSeatFurniture) hasSeat = true;
      if (ownerTraits.some((t) => (def.favTraits || []).includes(t))) {
        favoriteMatches += 1;
        score += 5;
      }
    }
    if (hasLight) score += 6;
    if (hasSeat) score += 6;
    return {
      spaceId: sp.spaceId,
      score: Math.round(gpClamp(score, 0, 100)),
      itemCount: sp.furniture.length,
      uniqueKinds: seenKinds.size,
      favoriteMatches
    };
  }

  function computePublicLiveliness() {
    const main = gpGetSpaceRecord('main_house');
    const out = gpGetSpaceRecord('outdoor');
    const all = [...(main?.furniture || []), ...(out?.furniture || [])];
    let seats = 0;
    let socialScore = 15 + ((state.mainHouse.level || 1) - 1) * 14;
    for (const pf of all) {
      const def = FURNITURE_CATALOG[pf.itemId];
      if (!def) continue;
      seats += def.seats || 0;
      if (['seating', 'tea', 'sound', 'display', 'outdoor'].includes(def.category)) {
        socialScore += 5;
      }
    }
    return {
      score: Math.round(gpClamp(socialScore, 0, 100)),
      totalSeats: seats,
      mainHouseLevel: state.mainHouse.level || 1
    };
  }

  function gpFindAutoSpot(sp, def) {
    if (!sp.layout) {
      const offset = sp.furniture.length * 26;
      return { x: ISLAND_LOTS.central_campfire.wx - 60 + (offset % 140), y: ISLAND_LOTS.central_campfire.wy + 28 };
    }
    const b = sp.layout.bounds;
    const step = 26;
    for (let gy = b.minY + 26; gy <= b.maxY - 22; gy += step) {
      for (let gx = b.minX + 24; gx <= b.maxX - 24; gx += step) {
        const occupied = sp.furniture.some((f) => Math.hypot(f.x - gx, f.y - gy) < 22);
        if (!occupied) return { x: Math.round(gx), y: Math.round(gy) };
      }
    }
    return { x: 0, y: 12 };
  }

  function placeFurniture(spaceId, furnitureKind, gx, gy, opts = {}) {
    const sp = gpGetSpaceRecord(spaceId);
    if (!sp) return { ok: false, error: `未知空间: ${spaceId}` };
    const def = FURNITURE_CATALOG[furnitureKind];
    if (!def) return { ok: false, error: `未知家具: ${furnitureKind}` };

    if (sp.kind === 'indoor' && def.placement === 'outdoor') {
      return { ok: false, code: 'OUTDOOR_ONLY', error: `${def.name}只能摆放在户外庭院哦` };
    }
    if (sp.kind === 'outdoor' && def.placement === 'indoor') {
      return { ok: false, code: 'INDOOR_ONLY', error: `${def.name}更适合摆放在室内小屋哦` };
    }
    if (sp.furniture.length >= sp.maxFurniture) {
      return { ok: false, code: 'SPACE_FULL', error: `这里最多摆放 ${sp.maxFurniture} 件家具啦` };
    }

    if (opts.consumeFromStorage && !gpConsumeInventory(state.furnitureStorage, furnitureKind, 1)) {
      return { ok: false, code: 'NOT_IN_STORAGE', error: `仓库里没有 ${def.name}` };
    }

    let x = gx;
    let y = gy;
    if (!Number.isFinite(Number(x)) || !Number.isFinite(Number(y))) {
      const auto = gpFindAutoSpot(sp, def);
      x = auto.x;
      y = auto.y;
    } else if (sp.layout && sp.layout.bounds) {
      const b = sp.layout.bounds;
      x = Math.round(gpClamp(x, b.minX + 12, b.maxX - 12));
      y = Math.round(gpClamp(y, b.minY + 14, b.maxY - 12));
    }

    const entry = {
      uid: gpUid('f'),
      itemId: furnitureKind,
      x: Math.round(Number(x)),
      y: Math.round(Number(y)),
      state: gpClone(opts.state || {})
    };
    sp.furniture.push(entry);
    gpSyncStarJarVisuals();
    gpSyncDisplayFurniture();

    const comfort = computeSpaceComfort(spaceId);
    const liveliness = computePublicLiveliness();

    // 房间主人（或主屋当前居民）走过来给出性格点评！
    let critique = null;
    const reactor = sp.ownerId ? gpFindResident(sp.ownerId) : gpFindResident(activeResidentId);
    if (reactor && !opts.skipCritique) {
      critique = brainScheduler.evaluateFurniture(reactor.id, {
        id: entry.uid,
        kind: furnitureKind,
        name: def.name,
        favTraits: def.favTraits || []
      });
      reactor.mood = Math.round(gpClamp(reactor.mood + (critique.affinity === 'love' ? 6 : 3), 0, 100));
      if (sp.kind === 'indoor') {
        reactor.location = { scene: 'indoor', house: sp.spaceId, x: entry.x, y: entry.y + 12 };
      }
      gpNotify('residentSay', { residentId: reactor.id, text: critique.text, emote: critique.emote });
    }

    gpNotify('furniturePlaced', { spaceId: sp.spaceId, furniture: entry, comfort, liveliness, critique });
    return { ok: true, furniture: entry, comfort, liveliness, critique };
  }

  function moveFurniture(spaceId, uidOrIndex, gx, gy) {
    const sp = gpGetSpaceRecord(spaceId);
    if (!sp) return { ok: false, error: `未知空间: ${spaceId}` };
    const idx = typeof uidOrIndex === 'number'
      ? uidOrIndex
      : sp.furniture.findIndex((f) => f.uid === uidOrIndex);
    if (idx < 0 || idx >= sp.furniture.length) return { ok: false, error: '找不到要移动的家具' };

    const target = sp.furniture[idx];
    if (sp.layout && sp.layout.bounds) {
      const b = sp.layout.bounds;
      target.x = Math.round(gpClamp(gx, b.minX + 12, b.maxX - 12));
      target.y = Math.round(gpClamp(gy, b.minY + 14, b.maxY - 12));
    } else {
      target.x = Math.round(Number(gx));
      target.y = Math.round(Number(gy));
    }
    gpNotify('furnitureMoved', { spaceId: sp.spaceId, furniture: target });
    return { ok: true, furniture: target };
  }

  function removeFurniture(spaceId, uidOrIndex) {
    const sp = gpGetSpaceRecord(spaceId);
    if (!sp) return { ok: false, error: `未知空间: ${spaceId}` };
    const idx = typeof uidOrIndex === 'number'
      ? uidOrIndex
      : sp.furniture.findIndex((f) => f.uid === uidOrIndex);
    if (idx < 0 || idx >= sp.furniture.length) return { ok: false, error: '找不到要收起的家具' };

    const [removed] = sp.furniture.splice(idx, 1);
    gpAddInventory(state.furnitureStorage, removed.itemId, 1);
    const comfort = computeSpaceComfort(spaceId);
    gpNotify('furnitureRemoved', { spaceId: sp.spaceId, removed, comfort });
    return { ok: true, removed, comfort };
  }

  function setRoomTheme(spaceId, wallpaperId, floorId) {
    const sp = gpGetSpaceRecord(spaceId);
    if (!sp || !sp.roomRef) return { ok: false, error: '只能为室内空间更换墙纸与地板' };
    if (wallpaperId) {
      const resolvedW = resolveWallFloorThemeId(wallpaperId);
      const wDef = WALL_FLOOR_THEMES[resolvedW];
      if (!wDef || wDef.kind !== 'wallpaper') return { ok: false, error: `无效墙纸主题: ${wallpaperId}` };
      sp.roomRef.wallpaper = resolvedW;
    }
    if (floorId) {
      const resolvedF = resolveWallFloorThemeId(floorId);
      const fDef = WALL_FLOOR_THEMES[resolvedF];
      if (!fDef || fDef.kind !== 'floor') return { ok: false, error: `无效地板主题: ${floorId}` };
      sp.roomRef.floor = resolvedF;
    }
    gpNotify('roomThemeChanged', { spaceId: sp.spaceId, wallpaper: sp.roomRef.wallpaper, floor: sp.roomRef.floor });
    return { ok: true, wallpaper: sp.roomRef.wallpaper, floor: sp.roomRef.floor };
  }

  function upgradeMainHouse(opts = {}) {
    const cur = state.mainHouse.level || 1;
    if (cur >= 3) return { ok: false, code: 'MAX_LEVEL', message: '主屋已经升级到满级 Lv.3 啦！' };
    const nextLv = cur + 1;
    const nextDef = HOUSE_TYPES.main_house.levels[nextLv];
    const cost = opts.free ? 0 : (nextDef.upgradeCost || 18);
    if (!opts.free && state.starJar.stars < cost) {
      return {
        ok: false,
        code: 'INSUFFICIENT_STARS',
        need: cost,
        have: state.starJar.stars,
        message: `主屋升级到 Lv.${nextLv} 需要岛屿累计星星罐达到 ${cost} 颗（当前 ${state.starJar.stars} 颗）`
      };
    }
    state.mainHouse.level = nextLv;
    const liveliness = computePublicLiveliness();
    gpNotify('mainHouseUpgraded', { level: nextLv, name: nextDef.name, maxFurniture: nextDef.maxFurniture, liveliness });
    return { ok: true, level: nextLv, name: nextDef.name, maxFurniture: nextDef.maxFurniture, liveliness };
  }

  // ==========================================================================
  // 子系统 5：星露谷手感采集、6 格菜园种植浇水收获、10 道茶点手作与换星
  // ==========================================================================

  function shakeTree(treeId, treeType = 'apple', residentId) {
    const nowMs = nowFn();
    const key = `tree:${treeId || 'default'}`;
    const readyAt = forageCooldowns.get(key) || 0;
    if (nowMs < readyAt) {
      return { ok: false, code: 'COOLDOWN', remainingSec: Math.ceil((readyAt - nowMs) / 1000) };
    }
    forageCooldowns.set(key, nowMs + 90_000);

    const pools = {
      apple: ['fruit_apple', 'fruit_peach', 'fruit_berry', 'fruit_citrus'],
      pine:  ['mat_twig', 'mat_wood'],
      tree:  ['fruit_berry', 'mat_twig', 'mat_wood']
    };
    const pool = pools[treeType] || pools.apple;
    const pickedId = pool[gpHash(`${key}:${nowMs}`) % pool.length];
    const res = gpFindResident(residentId);
    if (res) {
      gpAddInventory(res.inventory, pickedId, 1);
      res.mood = Math.round(gpClamp(res.mood + 2, 0, 100));
    } else {
      gpAddInventory(state.islandInventory, pickedId, 1);
    }

    const item = ITEMS_CATALOG[pickedId];
    gpNotify('foraged', { kind: 'tree', treeId, itemId: pickedId, itemName: item?.name || pickedId, residentId: res?.id });
    return { ok: true, itemId: pickedId, itemName: item?.name || pickedId, qty: 1 };
  }

  function pickWildflower(spotId, residentId) {
    const nowMs = nowFn();
    const key = `flower:${spotId || 'meadow'}`;
    const readyAt = forageCooldowns.get(key) || 0;
    if (nowMs < readyAt) {
      return { ok: false, code: 'COOLDOWN', remainingSec: Math.ceil((readyAt - nowMs) / 1000) };
    }
    forageCooldowns.set(key, nowMs + 60_000);

    const flowers = Object.values(ITEMS_CATALOG).filter((it) => it.subCategory === 'flower');
    const picked = flowers[gpHash(`${key}:${nowMs}`) % flowers.length];
    const res = gpFindResident(residentId);
    if (res) {
      gpAddInventory(res.inventory, picked.id, 1);
      res.mood = Math.round(gpClamp(res.mood + 2, 0, 100));
    } else {
      gpAddInventory(state.islandInventory, picked.id, 1);
    }
    gpNotify('foraged', { kind: 'flower', spotId, itemId: picked.id, itemName: picked.name, residentId: res?.id });
    return { ok: true, itemId: picked.id, itemName: picked.name, qty: 1 };
  }

  function gatherMaterial(kind, residentId) {
    const mats = ['mat_stone', 'mat_wood', 'mat_twig'];
    const pickedId = mats.includes(kind) ? kind : mats[gpHash(`mat:${nowFn()}`) % mats.length];
    const res = gpFindResident(residentId);
    if (res) gpAddInventory(res.inventory, pickedId, 1);
    else gpAddInventory(state.islandInventory, pickedId, 1);
    const item = ITEMS_CATALOG[pickedId];
    gpNotify('foraged', { kind: 'material', itemId: pickedId, itemName: item?.name || pickedId, residentId: res?.id });
    return { ok: true, itemId: pickedId, itemName: item?.name || pickedId, qty: 1 };
  }

  function plantCrop(plotId, cropId, residentId) {
    const plot = (state.gardenPlots || []).find((p) => p.id === plotId);
    if (!plot) return { ok: false, error: `找不到菜园地块: ${plotId}` };
    if (plot.cropId) return { ok: false, code: 'PLOT_OCCUPIED', error: '这块菜地已经种着作物啦' };
    const cDef = getCropDef(cropId);
    if (!cDef) return { ok: false, error: `未知作物: ${cropId}` };

    plot.cropId = cDef.id;
    plot.plantedAt = nowFn();
    plot.stage = 0;
    plot.progressHours = 0;
    plot.watered = false;
    gpNotify('gardenUpdated', { action: 'plant', plot: gpClone(plot), residentId });
    return { ok: true, plot: gpClone(plot), cropName: cDef.name };
  }

  function waterCrop(plotId, residentId) {
    const plot = (state.gardenPlots || []).find((p) => p.id === plotId);
    if (!plot) return { ok: false, error: `找不到菜园地块: ${plotId}` };
    if (!plot.cropId) return { ok: false, code: 'PLOT_EMPTY', error: '这块地还没播种哦' };
    const cDef = getCropDef(plot.cropId);
    plot.watered = true;
    // 每次浇水带来一丝立刻可见的生机推进
    if (cDef && plot.stage < 3) {
      plot.progressHours = Number(Math.min(cDef.growHours, (Number(plot.progressHours) || 0) + 0.35).toFixed(2));
      const frac = plot.progressHours / Math.max(0.5, cDef.growHours);
      plot.stage = Math.max(plot.stage, frac >= 1 ? 3 : (frac >= 0.62 ? 2 : (frac >= 0.25 ? 1 : 0)));
    }
    gpNotify('gardenUpdated', { action: 'water', plot: gpClone(plot), residentId });
    return { ok: true, plot: gpClone(plot) };
  }

  function tickGarden(elapsedHours) {
    const hrs = Math.max(0, Number(elapsedHours) || 0);
    if (hrs <= 0) return [];
    const ripe = [];
    for (const plot of state.gardenPlots || []) {
      if (!plot || !plot.cropId || plot.stage >= 3) continue;
      const cDef = getCropDef(plot.cropId);
      if (!cDef) continue;
      const mul = plot.watered ? 1.25 : 1.0;
      plot.progressHours = Number(Math.min(cDef.growHours, (Number(plot.progressHours) || 0) + hrs * mul).toFixed(2));
      const frac = plot.progressHours / Math.max(0.5, cDef.growHours);
      plot.stage = Math.max(plot.stage, frac >= 1 ? 3 : (frac >= 0.62 ? 2 : (frac >= 0.25 ? 1 : 0)));
      if (plot.stage === 3) ripe.push({ plotId: plot.id, cropId: cDef.id, name: cDef.name });
    }
    return ripe;
  }

  function harvestCrop(plotId, residentId) {
    const plot = (state.gardenPlots || []).find((p) => p.id === plotId);
    if (!plot) return { ok: false, error: `找不到菜园地块: ${plotId}` };
    if (!plot.cropId) return { ok: false, code: 'PLOT_EMPTY', error: '这块地还没有作物' };
    if (plot.stage < 3) return { ok: false, code: 'NOT_RIPE', error: '作物还在慢慢长大，再等等它吧～' };
    const cDef = getCropDef(plot.cropId);
    const yieldQty = cDef.harvestYield || 2;
    const res = gpFindResident(residentId);
    if (res) {
      gpAddInventory(res.inventory, cDef.itemId, yieldQty);
      res.mood = Math.round(gpClamp(res.mood + 5, 0, 100));
    } else {
      gpAddInventory(state.islandInventory, cDef.itemId, yieldQty);
    }
    plot.cropId = null;
    plot.plantedAt = null;
    plot.stage = 0;
    plot.progressHours = 0;
    plot.watered = false;
    gpNotify('gardenUpdated', { action: 'harvest', plotId, itemId: cDef.itemId, qty: yieldQty, residentId: res?.id });
    return { ok: true, itemId: cDef.itemId, itemName: cDef.name, qty: yieldQty };
  }

  function gpBuildCombinedInventory(res) {
    const combined = {};
    for (const [k, v] of Object.entries(state.islandInventory || {})) combined[k] = (combined[k] || 0) + v;
    if (res) {
      for (const [k, v] of Object.entries(res.inventory || {})) combined[k] = (combined[k] || 0) + v;
    }
    return combined;
  }

  function craftRecipe(recipeId, residentId) {
    const rec = RECIPES_CATALOG.find((r) => r.id === recipeId || r.outputId === recipeId);
    if (!rec) return { ok: false, error: `未知茶点配方: ${recipeId}` };
    const res = gpFindResident(residentId);
    const combined = gpBuildCombinedInventory(res);
    if (!canCraftRecipe(rec.id, combined)) {
      return { ok: false, code: 'MISSING_INGREDIENTS', error: `制作「${rec.name}」的食材还不够哦`, ingredients: rec.ingredients };
    }

    for (const ing of rec.ingredients) {
      let need = ing.qty;
      if (res && res.inventory[ing.itemId]) {
        const take = Math.min(need, res.inventory[ing.itemId]);
        gpConsumeInventory(res.inventory, ing.itemId, take);
        need -= take;
      }
      if (need > 0) gpConsumeInventory(state.islandInventory, ing.itemId, need);
    }

    if (res) {
      gpAddInventory(res.inventory, rec.outputId, 1);
      res.mood = Math.round(gpClamp(res.mood + 6, 0, 100));
    } else {
      gpAddInventory(state.islandInventory, rec.outputId, 1);
    }

    gpSyncKettleState('steaming');
    worldInterface.pushEvent({
      type: 'used_furniture',
      level: 'P1',
      actor: res?.id || 'player',
      target: res?.id || activeResidentId,
      data: { furniture: 'kettle_copper', action: 'brew_tea', item: rec.outputId, special: true },
      text: `${res?.shortLabel || '大家'}在茶水台亲手做好了${rec.name}`
    });
    gpNotify('crafted', { recipe: rec, outputId: rec.outputId, residentId: res?.id });
    return { ok: true, recipeId: rec.id, outputId: rec.outputId, name: rec.name };
  }

  function exchangeTreatForStars(itemId, residentId) {
    const it = ITEMS_CATALOG[itemId];
    if (!it) return { ok: false, error: `未知物品: ${itemId}` };
    const res = gpFindResident(residentId);
    const consumed = (res && gpConsumeInventory(res.inventory, itemId, 1)) || gpConsumeInventory(state.islandInventory, itemId, 1);
    if (!consumed) return { ok: false, code: 'ITEM_NOT_OWNED', error: `背包里没有${it.name}` };

    const clock = getGameClock(nowFn());
    if (state.starJar.lastEarnDate !== clock.dateKey) {
      state.starJar.earnedToday = 0;
      state.starJar.lastEarnDate = clock.dateKey;
    }
    const dailyCap = state.starJar.dailyCap || FOCUS_DAILY_STAR_CAP;
    const rawStars = Math.max(1, Math.min(2, Math.floor((it.starValue || 2) / 2)));
    const starsEarned = Math.min(rawStars, Math.max(0, dailyCap - state.starJar.earnedToday));

    state.starJar.stars += starsEarned;
    state.starJar.earnedToday += starsEarned;
    if (res) res.stars += starsEarned;
    gpSyncStarJarVisuals();
    if (starsEarned > 0) {
      worldInterface.pushEvent({
        type: 'stars_earned',
        actor: res?.id || 'player',
        target: res?.id || activeResidentId,
        data: { amount: starsEarned, source: itemId }
      });
    }
    return { ok: true, itemId, itemName: it.name, starsEarned, residentStars: res?.stars ?? 0, dailyEarned: state.starJar.earnedToday };
  }

  // ==========================================================================
  // 子系统 6：12 种看护者->居民互动 + 12+ 种居民<->居民 4 级关系互动 + 天气/日记
  // ==========================================================================

  async function interactCaretaker(residentId, interactionId, payload = {}) {
    const res = gpFindResident(residentId);
    if (!res) return { ok: false, error: '找不到该居民' };
    lastInteractionAtMs = nowFn();

    switch (interactionId) {
      case 'poke': {
        res.mood = Math.round(gpClamp(res.mood + 4, 0, 100));
        res.intimacy = Math.round(gpClamp(res.intimacy + 2, 0, 100));
        res.affinity = res.intimacy;
        const brainRes = await brainScheduler.triggerUserInteraction(res.id, {
          type: 'poked',
          actor: 'player',
          data: { kind: payload.kind || 'pat' }
        });
        return { ok: true, interaction: 'poke', residentId: res.id, brainResult: brainRes };
      }

      case 'chat': {
        const text = String(payload.text || '今天过得开心吗？').trim();
        res.mood = Math.round(gpClamp(res.mood + 3, 0, 100));
        res.intimacy = Math.round(gpClamp(res.intimacy + 2, 0, 100));
        res.affinity = res.intimacy;
        const brainRes = await brainScheduler.triggerUserInteraction(res.id, {
          type: 'chat',
          actor: 'player',
          data: { text }
        });
        return { ok: true, interaction: 'chat', residentId: res.id, userText: text, brainResult: brainRes };
      }

      case 'feed': {
        const itemId = payload.itemId || payload.item;
        const item = ITEMS_CATALOG[itemId];
        if (!item) return { ok: false, error: `未知食物: ${itemId}` };
        const consumed = gpConsumeInventory(res.inventory, itemId, 1) || gpConsumeInventory(state.islandInventory, itemId, 1);
        if (!consumed && !payload.free) return { ok: false, code: 'ITEM_NOT_OWNED', error: `背包里没有${item.name}` };
        const isFav = (item.favTraits || []).some((t) => res.traits.includes(t));
        const moodGain = (item.moodBoost || 6) + (isFav ? 5 : 0);
        const energyGain = (item.energyBoost || 6) + (isFav ? 3 : 0);
        res.mood = Math.round(gpClamp(res.mood + moodGain, 0, 100));
        res.energy = Math.round(gpClamp(res.energy + energyGain, 0, 100));
        res.intimacy = Math.round(gpClamp(res.intimacy + (isFav ? 5 : 3), 0, 100));
        res.affinity = res.intimacy;
        const brainRes = await brainScheduler.triggerUserInteraction(res.id, {
          type: 'fed',
          actor: 'player',
          data: { item: itemId, isFav }
        });
        return { ok: true, interaction: 'feed', itemId, isFav, moodGain, energyGain, brainResult: brainRes };
      }

      case 'gift': {
        const itemId = payload.itemId || payload.item;
        const item = ITEMS_CATALOG[itemId];
        if (!item) return { ok: false, error: `未知礼物: ${itemId}` };
        const consumed = gpConsumeInventory(state.islandInventory, itemId, 1) || gpConsumeInventory(res.inventory, itemId, 1);
        if (!consumed && !payload.free) return { ok: false, code: 'ITEM_NOT_OWNED', error: `背包里没有${item.name}` };
        const isFav = (item.favTraits || []).some((t) => res.traits.includes(t));
        res.intimacy = Math.round(gpClamp(res.intimacy + (isFav ? 10 : 6), 0, 100));
        res.affinity = res.intimacy;
        res.mood = Math.round(gpClamp(res.mood + (isFav ? 10 : 6), 0, 100));

        const keepsake = {
          id: gpUid('gift'),
          itemId,
          name: item.name,
          from: 'player',
          fromName: '看护者',
          message: payload.note || `来自看护者的${item.name}`,
          receivedAt: nowFn()
        };
        res.giftShelf.push(keepsake);
        res.memories.push({
          day: gpDayNumberFromCreated(state.createdAt, nowFn()),
          type: 'gift_received',
          item: itemId,
          text: `你送了她一份${item.name}`
        });
        gpSyncDisplayFurniture(res);
        const brainRes = await brainScheduler.triggerUserInteraction(res.id, {
          type: 'gift_received',
          actor: 'player',
          data: { item: itemId, isFav }
        });
        return { ok: true, interaction: 'gift', keepsake, isFav, brainResult: brainRes };
      }

      case 'toggleTakeover': {
        const nextMode = (controlMode === 'takeover' && activeResidentId === res.id) ? 'hands_off' : 'takeover';
        return { ok: true, interaction: 'toggleTakeover', ...setControlMode(nextMode, res.id) };
      }

      case 'startFocusTogether': {
        return { ok: true, interaction: 'startFocusTogether', ...startFocusSession({ ...payload, residentId: res.id }) };
      }

      case 'suggestActivity': {
        const suggestion = typeof payload === 'string'
          ? { text: payload }
          : { activity: payload.activity, target: payload.target, itemId: payload.itemId, text: payload.text || payload.activity || '去逛逛' };
        res.playerSuggestion = { ...suggestion, setAt: nowFn() };
        // 性格软概率决定是否采纳（体现「她不一定照做」的养女儿惊喜感）
        const t1 = res.traits[0] || '热心';
        const adoptProb = (t1 === '热心' || t1 === '整洁') ? 0.8 : ((t1 === '好动' || t1 === '迷糊') ? 0.55 : 0.7);
        const accepted = payload.forceAccept !== undefined
          ? Boolean(payload.forceAccept)
          : ((gpHash(`${res.id}:${suggestion.text}:${nowFn()}`) % 100) / 100) < adoptProb;
        if (accepted && suggestion.activity) {
          res.currentActivity = suggestion.activity;
        }
        const brainRes = await brainScheduler.triggerUserInteraction(res.id, {
          type: 'suggestion',
          actor: 'player',
          data: { ...suggestion, accepted }
        });
        return { ok: true, interaction: 'suggestActivity', accepted, suggestion, brainResult: brainRes };
      }

      case 'tuckInOrWake': {
        res.sleeping = !res.sleeping;
        res.pose = res.sleeping ? 'sleep' : 'front';
        res.currentActivity = res.sleeping ? 'sleeping' : 'awake';
        if (res.sleeping) {
          res.location = { scene: 'indoor', house: res.id, x: 86, y: -20 };
          res.energy = Math.round(gpClamp(res.energy + 12, 0, 100));
        }
        worldInterface.pushEvent({
          type: res.sleeping ? 'went_to_bed' : 'woke_up',
          actor: 'player',
          target: res.id,
          data: {}
        });
        return { ok: true, interaction: 'tuckInOrWake', sleeping: res.sleeping, pose: res.pose };
      }

      case 'changeOutfit': {
        res.outfitRecipe = payload.outfitRecipe || payload.recipe || { style: payload.outfitName || 'custom' };
        res.customAppearance = res.outfitRecipe;
        res.mood = Math.round(gpClamp(res.mood + 5, 0, 100));
        const brainRes = await brainScheduler.triggerUserInteraction(res.id, {
          type: 'outfit_changed',
          actor: 'player',
          data: { outfitName: payload.outfitName || '新装扮' }
        });
        return { ok: true, interaction: 'changeOutfit', outfitRecipe: res.outfitRecipe, brainResult: brainRes };
      }

      case 'takePhoto': {
        const clock = getGameClock(nowFn());
        const photo = {
          id: gpUid('photo'),
          residentIds: payload.residentIds || [res.id],
          primaryResidentId: res.id,
          residentName: res.shortLabel || res.name,
          location: res.location.scene === 'indoor' ? (res.location.house || '小屋') : '晴日草坪',
          weather,
          daylight: clock.period,
          caption: payload.caption || `${res.shortLabel || res.name}在麦谷的温暖瞬间`,
          dataUrl: payload.dataUrl || null,
          takenAt: clock.timestamp
        };
        state.photoWall.unshift(photo);
        if (state.photoWall.length > 48) state.photoWall.pop();
        gpAddInventory(res.inventory, 'keepsake_polaroid', 1);
        gpSyncDisplayFurniture(res);
        const brainRes = await brainScheduler.triggerUserInteraction(res.id, {
          type: 'photo_taken',
          actor: 'player',
          data: { location: photo.location, photoId: photo.id }
        });
        gpNotify('photoTaken', { photo });
        return { ok: true, interaction: 'takePhoto', photo, brainResult: brainRes };
      }

      case 'readDiary': {
        for (const d of res.diaries) d.read = true;
        return { ok: true, interaction: 'readDiary', residentId: res.id, diaries: res.diaries.slice().reverse() };
      }

      case 'decorateTogether': {
        const placed = placeFurniture(res.id, payload.furnitureKind || payload.itemId, payload.gx, payload.gy, payload);
        return { ...placed, interaction: 'decorateTogether' };
      }

      default:
        return { ok: false, error: `未知互动类型: ${interactionId}` };
    }
  }

  // 居民 <-> 居民 4 级关系互动
  async function triggerResidentInteraction(residentAId, residentBId, preferredInteractionId = null, opts = {}) {
    const rA = gpFindResident(residentAId);
    const rB = gpFindResident(residentBId);
    if (!rA || !rB || rA.id === rB.id) return { ok: false, error: '需要两位不同的居民' };

    const rel = gpGetRelationRecord(rA.id, rB.id);
    const curTier = getRelationTierIndex(rel.level || rel.score);
    const unlocked = RESIDENT_INTERACTIONS.filter((x) => x.minTier <= curTier);

    let chosen = null;
    if (preferredInteractionId) {
      const targetDef = RESIDENT_INTERACTIONS.find((x) => x.id === preferredInteractionId);
      if (!targetDef) return { ok: false, error: `未知居民互动: ${preferredInteractionId}` };
      if (targetDef.minTier > curTier && !opts.ignoreTierLock) {
        return {
          ok: false,
          code: 'RELATION_TOO_LOW',
          required: targetDef.relationName,
          current: rel.level,
          error: `「${targetDef.name}」需要达到「${targetDef.relationName}」关系才能解锁（当前：${rel.level}）`
        };
      }
      chosen = targetDef;
    } else {
      const highTierPool = unlocked.filter((x) => x.minTier === curTier);
      const pool = highTierPool.length > 0 ? highTierPool : unlocked;
      chosen = pool[gpHash(`${rA.id}:${rB.id}:${nowFn()}`) % pool.length];
    }

    // 触发对应情境动作副作用
    let sideEffect = {};
    if (chosen.id === 'visit_cottage' || chosen.id === 'bedtime_goodnight') {
      rA.location = { scene: 'indoor', house: rB.id, x: 0, y: 38 };
      rA.currentActivity = `${chosen.id}:${rB.id}`;
    } else if (chosen.id === 'sit_together') {
      rA.pose = 'sit';
      rB.pose = 'sit';
      rA.currentActivity = 'sit_together';
      rB.currentActivity = 'sit_together';
    } else if (chosen.id === 'exchange_gift') {
      const spareGift = Object.keys(rA.inventory).find((id) => ITEMS_CATALOG[id]?.category === 'gift')
        || Object.keys(rA.inventory)[0]
        || 'flower_clover';
      gpConsumeInventory(rA.inventory, spareGift, 1);
      const giftItem = {
        id: gpUid('rgift'),
        itemId: spareGift,
        name: nameLookup[spareGift] || spareGift,
        from: rA.id,
        fromName: rA.shortLabel || rA.name,
        message: `来自 ${state.islandName} 的 ${rA.shortLabel || rA.name}`,
        receivedAt: nowFn()
      };
      rB.giftShelf.push(giftItem);
      gpAddInventory(rB.inventory, spareGift, 1);
      gpSyncDisplayFurniture(rB);
      sideEffect.giftExchanged = giftItem;
    } else if (chosen.id === 'water_garden_together') {
      const dryPlot = (state.gardenPlots || []).find((p) => p.cropId && !p.watered);
      if (dryPlot) {
        waterCrop(dryPlot.id, rA.id);
        sideEffect.wateredPlotId = dryPlot.id;
      }
    } else if (chosen.id === 'stargaze_or_rainbow') {
      rA.location = { scene: 'outdoor', house: null, x: ISLAND_LOTS.observatory.wx - 10, y: ISLAND_LOTS.observatory.wy };
      rB.location = { scene: 'outdoor', house: null, x: ISLAND_LOTS.observatory.wx + 12, y: ISLAND_LOTS.observatory.wy };
    }

    const encRes = await brainScheduler.triggerEncounter(rA.id, rB.id, { force: opts.force });
    const nextRel = gpAdjustRelation(rA.id, rB.id, chosen.scoreGain, `${rA.shortLabel}和${rB.shortLabel}${chosen.name}`);

    rA.mood = Math.round(gpClamp(rA.mood + 5, 0, 100));
    rB.mood = Math.round(gpClamp(rB.mood + 5, 0, 100));

    worldInterface.pushEvent({
      type: chosen.eventType,
      actor: rA.id,
      target: rB.id,
      data: {
        with: rB.id,
        peerName: rB.shortLabel || rB.name,
        interaction: chosen.id,
        item: sideEffect.giftExchanged?.itemId
      },
      text: `${rA.shortLabel}和${rB.shortLabel}一起${chosen.name}`
    });

    gpNotify('residentEncounter', {
      residentAId: rA.id,
      residentBId: rB.id,
      interaction: chosen,
      relation: nextRel,
      sideEffect,
      brainResult: encRes
    });

    return {
      ok: true,
      interaction: chosen,
      relation: nextRel,
      lines: encRes.encounter?.lines || [],
      sideEffect,
      brainResult: encRes
    };
  }

  // ==========================================================================
  // 天气/特殊天象、早安规划、夜晚日记、主循环推进与存档/离线补算
  // ==========================================================================

  async function triggerWeatherChange(nextWeather) {
    weather = WEATHER_TYPES.includes(nextWeather) ? nextWeather : 'sunny';
    const evType = weather === 'rainbow' ? 'rainbow' : (weather === 'meteor_shower' ? 'meteor_shower' : 'weather_changed');
    const res = await brainScheduler.onWorldEvent({
      type: evType,
      actor: 'world',
      target: 'all',
      data: { weather }
    });
    gpNotify('weatherChanged', { weather, result: res });
    return { ok: true, weather, result: res };
  }

  async function triggerMorningRoutine(residentId, opts = {}) {
    ensureDailyShopFresh();
    const targets = residentId ? [gpFindResident(residentId)].filter(Boolean) : state.residents;
    const reports = [];
    for (const r of targets) {
      r.sleeping = false;
      r.pose = 'front';
      const rep = await brainScheduler.triggerMorningPlan(r.id, { ...opts, suggestion: r.playerSuggestion });
      reports.push(rep);
    }
    return { ok: true, reports };
  }

  async function triggerNightDiary(residentId, opts = {}) {
    const targets = residentId ? [gpFindResident(residentId)].filter(Boolean) : state.residents;
    const reports = [];
    for (const r of targets) {
      const rep = await brainScheduler.triggerNightDiary(r.id, opts);
      reports.push(rep);
    }
    // 首夜写完日记且岛上未满员时，寄出下一位新邻居的入住预告信
    let arrivalLetter = null;
    if (state.residents.length < 4 && !opts.skipArrivalLetter) {
      const letterRes = scheduleNextResidentLetter();
      if (letterRes.ok && letterRes.letter) arrivalLetter = letterRes.letter;
    }
    return { ok: true, reports, arrivalLetter };
  }

  function stepSimulation(dtSec = 1, nowMs) {
    const realNow = Number.isFinite(nowMs) ? nowMs : nowFn();
    const dt = gpClamp(dtSec, 0, 60);
    simAccumSec += dt;

    // 1) 推进真实时钟专注会话
    let focusTick = null;
    if (focusSession.active) {
      focusTick = tickFocusSession(realNow);
    }

    // 2) 推进菜园温和生长（按虚拟时钟倍速折算）
    const clock = getGameClock(realNow);
    const virtualHours = (dt * (clock.timeSpeed || 1)) / 3600;
    const ripeCrops = tickGarden(virtualHours);

    // 3) 跨日检测
    ensureDailyShopFresh(realNow);

    // 4) 自主居民温和日程巡检与小屋舒适度恢复（每 ~5 秒平滑结算一次）
    if (simAccumSec >= 5) {
      const stepFactor = simAccumSec / 60;
      simAccumSec = 0;
      for (const r of state.residents) {
        if (controlMode === 'takeover' && r.id === activeResidentId) continue;
        if (focusSession.active && r.id === focusSession.residentId) continue;

        const comfort = computeSpaceComfort(r.id).score;
        const moodRec = (0.2 + comfort / 160) * stepFactor;
        const energyRec = (r.sleeping ? 2.5 : (0.15 + comfort / 220)) * stepFactor;
        r.mood = Math.round(gpClamp(r.mood + moodRec, 30, 100));
        r.energy = Math.round(gpClamp(r.energy + energyRec, 25, 100));

        // 按日程钟点切换当前活动标签
        if (!r.sleeping && Array.isArray(r.schedule) && r.schedule.length > 0) {
          const curHHMM = clock.formattedTime;
          const activeBlock = r.schedule.find((b) => b.from <= curHHMM && curHHMM < b.to) || r.schedule[0];
          if (activeBlock) r.currentActivity = activeBlock.activity;
        }
      }
    }

    return { clock, weather, focusTick, ripeCrops };
  }

  function save(customStorage) {
    state.agentBrainState = brainScheduler.exportState();
    state.lastSavedAt = nowFn();
    return saveGameState(state, customStorage);
  }

  function load(customStorage, opts = {}) {
    const res = loadGameState(customStorage);
    if (!res.ok) return res;
    let offlineCatchUp = null;
    if (!res.isNew && opts.applyOfflineCatchUp !== false && res.state.lastSavedAt) {
      const nowMs = Number.isFinite(opts.nowMs) ? opts.nowMs : nowFn();
      if (nowMs - res.state.lastSavedAt >= 60_000) {
        offlineCatchUp = computeOfflineCatchUp(res.state.lastSavedAt, nowMs, res.state);
        gpHydrateState(offlineCatchUp.nextState);
        gpNotify('offlineCatchUp', offlineCatchUp);
        return { ...res, state: getState(), offlineCatchUp };
      }
    }
    gpHydrateState(res.state);
    return { ...res, state: getState(), offlineCatchUp };
  }

  function exportJson(pretty) {
    state.agentBrainState = brainScheduler.exportState();
    return exportSaveJson(state, pretty);
  }

  function importJson(jsonStr) {
    const res = importSaveJson(jsonStr);
    if (!res.ok) return res;
    gpHydrateState(res.state);
    return { ...res, state: getState() };
  }

  function getState() {
    return state;
  }

  function getHudSnapshot() {
    const clock = getGameClock(nowFn());
    return {
      islandName: state.islandName,
      clock,
      weather,
      controlMode,
      activeResidentId,
      starJar: { ...state.starJar },
      focusSession: { ...focusSession },
      mainHouse: {
        level: state.mainHouse.level,
        wallpaper: state.mainHouse.wallpaper,
        floor: state.mainHouse.floor,
        furnitureCount: state.mainHouse.furniture.length,
        liveliness: computePublicLiveliness()
      },
      residents: state.residents.map((r) => ({
        id: r.id,
        name: r.name,
        shortLabel: r.shortLabel,
        traits: r.traits.slice(),
        mood: r.mood,
        energy: r.energy,
        intimacy: r.intimacy,
        stars: r.stars,
        houseType: r.houseType,
        colorSchemeId: r.colorSchemeId,
        currentActivity: r.currentActivity,
        sleeping: r.sleeping,
        comfort: computeSpaceComfort(r.id).score,
        unreadDiaries: r.diaries.filter((d) => !d.read).length,
        brainStatus: brainScheduler.getConnectionStatus(r.id)
      })),
      shop: gpClone(ensureDailyShopFresh()),
      mailboxUnread: Boolean(state.mailbox.unread),
      photoCount: state.photoWall.length
    };
  }

  function subscribe(listener) {
    if (typeof listener === 'function') listeners.add(listener);
    return () => listeners.delete(listener);
  }

  return {
    // 核心子模块引用（供 main.js / ui-hud.js 直接挂载与调试面板读取）
    worldInterface,
    brainScheduler,
    lineCache,
    ruleBrain,

    // 状态与预设
    getState,
    getHudSnapshot,
    applyPreset,
    subscribe,

    // 看护者模式 & 居民管理
    setControlMode,
    selectResident,
    scheduleNextResidentLetter,
    welcomeNewResident,

    // 专注陪伴
    startFocusSession,
    tickFocusSession,
    triggerFocusBreak,
    completeFocusSession,
    getFocusSession: () => ({ ...focusSession }),

    // 小摊 & 自主花星
    ensureDailyShopFresh,
    playerAttemptDirectBuy,
    suggestShopItem,
    packResidentBag,
    residentBrowseShop,

    // 室内外装修与评价
    placeFurniture,
    moveFurniture,
    removeFurniture,
    setRoomTheme,
    upgradeMainHouse,
    computeSpaceComfort,
    computePublicLiveliness,

    // 采集、菜园与茶点手作
    shakeTree,
    pickWildflower,
    gatherMaterial,
    plantCrop,
    waterCrop,
    tickGarden,
    harvestCrop,
    craftRecipe,
    exchangeTreatForStars,

    // 12+12 互动、天象与作息
    interactCaretaker,
    triggerResidentInteraction,
    triggerWeatherChange,
    triggerMorningRoutine,
    triggerNightDiary,
    stepSimulation,

    // 时钟、存档与离线补算
    getClock: () => getGameClock(nowFn()),
    setTimeSpeed: (mul) => setTimeSpeed(mul, nowFn()),
    advanceGameTime: (ms) => advanceGameTime(ms, nowFn()),
    jumpToTimePreset: (preset) => jumpToTimePreset(preset, nowFn()),
    save,
    load,
    clearSave: clearSaveState,
    exportJson,
    importJson,
    computeOfflineCatchUp: (prevTs, nowTs) => computeOfflineCatchUp(prevTs, nowTs ?? nowFn(), state)
  };
}
