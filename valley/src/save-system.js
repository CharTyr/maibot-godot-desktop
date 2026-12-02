// Mai Valley · 现实时钟与调试跳时、localStorage 存档、JSON 导入导出与离线补算系统
// 遵循 01 / 02 设计原则：动森慢节奏、不惩罚不扣星、作物永不枯萎、离岛期间生成有温度的性格化小事件。
// 注意：兼容 valley/tools/bundle_single_html.py 单文件 IIFE 打包，所有内部符号均以 `ss` 为前缀。

import { FURNITURE_CATALOG, FURNITURE_LIST, WALL_FLOOR_THEMES } from './sprites-furniture.js';
import { ITEMS_CATALOG, CROP_DEFS, CROP_LIST, getCropDef } from './sprites-items.js';
import {
  GRID_CONTAINER_SPECS,
  createGridContainer,
  addGridItem,
  reconcileAllGrids,
  syncLegacyMapsFromGrids
} from './grid-inventory.js';
import { TRAITS_DEFS, HOUSE_TYPES, RESIDENT_PRESETS, ISLAND_LOTS, STARTER_OUTDOOR_FURNITURE, getHouseIndoorLayout } from './world-data.js';

export const SAVE_STORAGE_KEY = 'mai_valley_save_v1';
export const SAVE_SCHEMA_VERSION = 1;

// =========================================================================
// 1. 内部工具函数（全部 `ss` 前缀，零外部依赖）
// =========================================================================
function ssClamp(val, min, max) {
  const n = Number(val);
  if (!Number.isFinite(n)) return min;
  return n < min ? min : (n > max ? max : n);
}

function ssHashStr(str) {
  let h = 2166136261 >>> 0;
  const s = String(str || '');
  for (let i = 0; i < s.length; i++) {
    h ^= s.charCodeAt(i);
    h = Math.imul(h, 16777619) >>> 0;
  }
  return h >>> 0;
}

function ssSeededRng(seedNum) {
  let s = (seedNum >>> 0) || 1337;
  return function next() {
    s = (Math.imul(s, 1664525) + 1013904223) >>> 0;
    return s / 4294967296;
  };
}

function ssPad2(n) {
  return String(Math.floor(Math.abs(n))).padStart(2, '0');
}

function ssDateKeyFromDate(d) {
  return d.getFullYear() + '-' + ssPad2(d.getMonth() + 1) + '-' + ssPad2(d.getDate());
}

function ssCloneJson(obj) {
  return JSON.parse(JSON.stringify(obj));
}

function ssResolveStorage(customStorage) {
  if (customStorage && typeof customStorage.getItem === 'function' && typeof customStorage.setItem === 'function') {
    return customStorage;
  }
  if (typeof localStorage !== 'undefined') {
    return localStorage;
  }
  return null;
}

function ssComputeDuskNightMix(fracH) {
  let duskMix = 0.0;
  let nightMix = 0.0;
  if (fracH >= 5.0 && fracH < 7.5) {
    const t = (fracH - 5.0) / 2.5;
    nightMix = Math.max(0, 1.0 - t * 1.5);
    duskMix = Math.sin(t * Math.PI) * 0.65;
  } else if (fracH >= 7.5 && fracH < 16.5) {
    duskMix = 0.0;
    nightMix = 0.0;
  } else if (fracH >= 16.5 && fracH < 19.25) {
    const t = (fracH - 16.5) / 2.75;
    duskMix = Math.sin(t * Math.PI);
    nightMix = Math.max(0, (t - 0.55) / 0.45);
  } else {
    duskMix = 0.0;
    nightMix = 1.0;
  }
  return {
    duskMix: Number(duskMix.toFixed(3)),
    nightMix: Number(nightMix.toFixed(3))
  };
}

function ssClassifyPeriod(fracH) {
  if (fracH >= 5.0 && fracH < 7.5)   return { period: 'dawn',      label: '清晨' };
  if (fracH >= 7.5 && fracH < 11.5)  return { period: 'morning',   label: '上午' };
  if (fracH >= 11.5 && fracH < 14.0) return { period: 'noon',      label: '中午' };
  if (fracH >= 14.0 && fracH < 17.0) return { period: 'afternoon', label: '午后' };
  if (fracH >= 17.0 && fracH < 19.25) return { period: 'dusk',     label: '黄昏' };
  if (fracH >= 19.25 && fracH < 22.0) return { period: 'evening',  label: '傍晚' };
  return { period: 'night', label: '夜晚' };
}

// =========================================================================
// 2. 现实时钟 + 调试快进 / 时段跳转
// =========================================================================
const ssClock = {
  realAnchorMs: Date.now(),
  virtualAnchorMs: Date.now(),
  speed: 1,
  isDebug: false
};

function ssCurrentVirtualMs(nowMs) {
  const realNow = Number.isFinite(nowMs) ? nowMs : Date.now();
  if (!ssClock.isDebug && ssClock.speed === 1) {
    return realNow;
  }
  const realDelta = realNow - ssClock.realAnchorMs;
  return Math.round(ssClock.virtualAnchorMs + realDelta * ssClock.speed);
}

export function getGameClock(nowMs) {
  const ts = ssCurrentVirtualMs(nowMs);
  const d = new Date(ts);
  const hour = d.getHours();
  const minute = d.getMinutes();
  const second = d.getSeconds();
  const fracHour = hour + minute / 60 + second / 3600;
  const { period, label } = ssClassifyPeriod(fracHour);
  const { duskMix, nightMix } = ssComputeDuskNightMix(fracHour);

  return {
    timestamp: ts,
    date: d,
    year: d.getFullYear(),
    month: d.getMonth() + 1,
    day: d.getDate(),
    dateKey: ssDateKeyFromDate(d),
    hour,
    minute,
    second,
    fracHour: Number(fracHour.toFixed(4)),
    period,
    periodLabel: label,
    duskMix,
    nightMix,
    timeSpeed: ssClock.speed,
    isDebugTime: ssClock.isDebug || ssClock.speed !== 1,
    formattedTime: ssPad2(hour) + ':' + ssPad2(minute)
  };
}

export function setTimeSpeed(multiplier, nowMs) {
  const realNow = Number.isFinite(nowMs) ? nowMs : Date.now();
  const curVirt = ssCurrentVirtualMs(realNow);
  const spd = ssClamp(multiplier, 0, 1440);
  ssClock.realAnchorMs = realNow;
  ssClock.virtualAnchorMs = curVirt;
  ssClock.speed = spd;
  if (spd !== 1) ssClock.isDebug = true;
  return getGameClock(realNow);
}

export function advanceGameTime(deltaMs, nowMs) {
  const realNow = Number.isFinite(nowMs) ? nowMs : Date.now();
  const curVirt = ssCurrentVirtualMs(realNow);
  ssClock.realAnchorMs = realNow;
  ssClock.virtualAnchorMs = curVirt + (Number(deltaMs) || 0);
  ssClock.isDebug = true;
  return getGameClock(realNow);
}

export function jumpToTimePreset(preset, nowMs) {
  const realNow = Number.isFinite(nowMs) ? nowMs : Date.now();
  if (preset === 'realtime' || preset === 'reset' || preset === null) {
    ssClock.realAnchorMs = realNow;
    ssClock.virtualAnchorMs = realNow;
    ssClock.speed = 1;
    ssClock.isDebug = false;
    return getGameClock(realNow);
  }

  const curVirt = ssCurrentVirtualMs(realNow);
  const target = new Date(curVirt);

  if (typeof preset === 'number' && Number.isFinite(preset)) {
    const h = Math.floor(ssClamp(preset, 0, 23.99));
    const m = Math.round((ssClamp(preset, 0, 23.99) - h) * 60);
    target.setHours(h, m, 0, 0);
  } else if (typeof preset === 'object' && preset) {
    if (Number.isFinite(preset.timestamp)) {
      target.setTime(preset.timestamp);
    } else {
      const addMs =
        (Number(preset.addDays || 0) * 86400000) +
        (Number(preset.addHours || 0) * 3600000) +
        (Number(preset.addMinutes || 0) * 60000);
      target.setTime(curVirt + addMs);
      if (Number.isFinite(preset.hour)) {
        target.setHours(Math.floor(preset.hour), Math.floor(preset.minute || 0), 0, 0);
      }
    }
  } else {
    const key = String(preset).toLowerCase();
    if (key === 'next_day') {
      target.setDate(target.getDate() + 1);
      target.setHours(8, 30, 0, 0);
    } else {
      const presets = {
        dawn:      [6, 15],
        morning:   [9, 30],
        noon:      [13, 0],
        afternoon: [15, 30],
        dusk:      [17, 45],
        evening:   [20, 0],
        night:     [22, 30]
      };
      const hm = presets[key] || [10, 0];
      target.setHours(hm[0], hm[1], 0, 0);
    }
  }

  ssClock.realAnchorMs = realNow;
  ssClock.virtualAnchorMs = target.getTime();
  ssClock.isDebug = true;
  return getGameClock(realNow);
}

export function getClockState() {
  return {
    realAnchorMs: ssClock.realAnchorMs,
    virtualAnchorMs: ssClock.virtualAnchorMs,
    speed: ssClock.speed,
    isDebug: ssClock.isDebug
  };
}

export function restoreClockState(savedClock) {
  if (!savedClock || typeof savedClock !== 'object') return getGameClock();
  ssClock.realAnchorMs = Number.isFinite(savedClock.realAnchorMs) ? savedClock.realAnchorMs : Date.now();
  ssClock.virtualAnchorMs = Number.isFinite(savedClock.virtualAnchorMs) ? savedClock.virtualAnchorMs : Date.now();
  ssClock.speed = ssClamp(savedClock.speed !== undefined ? savedClock.speed : 1, 0, 1440);
  ssClock.isDebug = Boolean(savedClock.isDebug);
  return getGameClock();
}

// =========================================================================
// 3. 每日小摊刷新（固定 6 件货：家具 3 + 种子 1 + 礼物 1 + 墙纸/地板 1）
// =========================================================================
export function generateDailyShopItems(dateKey, opts) {
  const key = String(dateKey || ssDateKeyFromDate(new Date()));
  const rng = ssSeededRng(ssHashStr('mai_shop_' + key));
  const ownedSet = new Set((opts && Array.isArray(opts.ownedFurniture)) ? opts.ownedFurniture : []);

  const buyableFurn = FURNITURE_LIST.filter((f) => f.starCost > 0);
  const unownedFurn = buyableFurn.filter((f) => !ownedSet.has(f.id));
  const furnPool = (unownedFurn.length >= 3 ? unownedFurn : buyableFurn).slice();

  function pickUnique(pool, count) {
    const arr = pool.slice();
    const out = [];
    while (out.length < count && arr.length > 0) {
      const idx = Math.floor(rng() * arr.length);
      out.push(arr.splice(idx, 1)[0]);
    }
    return out;
  }

  const chosenFurn = pickUnique(furnPool, 3).map((f, i) => ({
    slot: i,
    kind: 'furniture',
    itemId: f.id,
    name: f.name,
    starCost: f.starCost,
    favTraits: f.favTraits.slice(),
    sold: false,
    boughtBy: null
  }));

  const cropChoice = pickUnique(CROP_LIST, 1)[0];
  const seedSlot = {
    slot: 3,
    kind: 'seed',
    itemId: cropChoice.itemId,
    cropId: cropChoice.id,
    name: cropChoice.seedName,
    starCost: cropChoice.seedCost,
    favTraits: cropChoice.favTraits.slice(),
    sold: false,
    boughtBy: null
  };

  const giftPool = Object.values(ITEMS_CATALOG).filter((it) => it.category === 'gift');
  const giftChoice = pickUnique(giftPool, 1)[0];
  const giftSlot = {
    slot: 4,
    kind: 'gift',
    itemId: giftChoice.id,
    name: giftChoice.name,
    starCost: giftChoice.starValue,
    favTraits: giftChoice.favTraits.slice(),
    sold: false,
    boughtBy: null
  };

  const themePool = Object.values(WALL_FLOOR_THEMES);
  const themeChoice = pickUnique(themePool, 1)[0];
  const themeSlot = {
    slot: 5,
    kind: themeChoice.kind, // 'wallpaper' | 'floor'
    itemId: themeChoice.id,
    name: themeChoice.name,
    starCost: themeChoice.starCost,
    favTraits: themeChoice.favTraits.slice(),
    sold: false,
    boughtBy: null
  };

  return [...chosenFurn, seedSlot, giftSlot, themeSlot];
}

// =========================================================================
// 4. 默认存档工厂、localStorage 读写、JSON 导入导出
// =========================================================================
function ssMakeResidentSave(presetId, lotId) {
  const preset = RESIDENT_PRESETS[presetId] || RESIDENT_PRESETS.marina;
  const hType = HOUSE_TYPES[preset.defaultHouseType] || HOUSE_TYPES.wood_cottage;
  const indoor = getHouseIndoorLayout(hType.id, 1);
  const schemeThemes = (hType.colorSchemeThemes && hType.colorSchemeThemes[preset.defaultColorScheme]) || {};
  const pocketGrid = createGridContainer(
    'pocket:' + preset.id,
    GRID_CONTAINER_SPECS.pocket.cols,
    GRID_CONTAINER_SPECS.pocket.rows
  );
  const satchelGrid = createGridContainer(
    'satchel:' + preset.id,
    GRID_CONTAINER_SPECS.satchel.cols,
    GRID_CONTAINER_SPECS.satchel.rows
  );
  const bag = {};
  (preset.starterBag || []).forEach((id) => {
    bag[id] = (bag[id] || 0) + 1;
    addGridItem(pocketGrid, id, 1, { kind: 'item' });
  });

  return {
    id: preset.id,
    name: preset.name,
    shortLabel: preset.shortLabel,
    traits: preset.traits.slice(),
    mood: 82,
    energy: 88,
    affinity: 20,
    stars: 3,
    houseLotId: lotId,
    houseType: hType.id,
    colorScheme: preset.defaultColorScheme,
    room: {
      wallpaper: schemeThemes.wallpaper || indoor.defaultWallpaper,
      floor: schemeThemes.floor || indoor.defaultFloor,
      furniture: indoor.starterFurniture.map((f) => ssCloneJson(f))
    },
    inventory: bag,
    bag: [],
    pocketGrid,
    satchelGrid,
    diary: [],
    memories: [],
    lineCache: [],
    customAppearance: null
  };
}

export function createDefaultSaveState(opts) {
  const options = opts || {};
  const clock = getGameClock(options.nowMs);
  const starterIds = Array.isArray(options.starterResidents) && options.starterResidents.length > 0
    ? options.starterResidents
    : ['marina'];
  const lotIds = ['resident_lot_1', 'resident_lot_2', 'resident_lot_3', 'resident_lot_4'];
  const residents = starterIds.slice(0, 4).map((rid, idx) => ssMakeResidentSave(rid, lotIds[idx]));

  const mainIndoor = getHouseIndoorLayout('main_house', 1);
  const plots = (ISLAND_LOTS.garden_patch.plots || []).map((p, idx) => ({
    id: p.id,
    tx: p.tx,
    ty: p.ty,
    cropId: idx === 0 ? 'strawberry' : (idx === 1 ? 'mint' : null),
    plantedAt: idx < 2 ? clock.timestamp : null,
    stage: idx < 2 ? 1 : 0,
    progressHours: idx < 2 ? 1.2 : 0,
    watered: idx < 2
  }));

  const storageGrid = createGridContainer(
    'storage:island',
    GRID_CONTAINER_SPECS.storage.cols,
    GRID_CONTAINER_SPECS.storage.rows
  );

  const defaultState = {
    schemaVersion: SAVE_SCHEMA_VERSION,
    islandName: String(options.islandName || '晴日麦谷岛'),
    createdAt: clock.timestamp,
    lastSavedAt: clock.timestamp,
    mainHouse: {
      level: 1,
      colorScheme: 'main_house_classic',
      wallpaper: mainIndoor.defaultWallpaper,
      floor: mainIndoor.defaultFloor,
      furniture: mainIndoor.starterFurniture.map((f) => ssCloneJson(f))
    },
    starJar: {
      stars: 3,
      earnedToday: 0,
      dailyCap: 8,
      lastEarnDate: clock.dateKey
    },
    residents,
    islandInventory: {},
    furnitureStorage: {},
    storageGrid,
    relationships: {},
    gardenPlots: plots,
    outdoorFurniture: STARTER_OUTDOOR_FURNITURE.map((f) => ssCloneJson(f)),
    shop: {
      dateKey: clock.dateKey,
      items: generateDailyShopItems(clock.dateKey)
    },
    mailbox: {
      unread: true,
      letters: [
        {
          id: 'welcome_letter_1',
          itemId: 'letter_arrival',
          from: '麦谷岛邮差',
          title: '欢迎来到晴日麦谷岛！',
          body: '今天微风很暖，小摊已经摆好了新货，篝火也点着啦。陪伴居民专注、喝茶、串门，岛屿会一点点热闹起来。',
          receivedAt: clock.timestamp,
          read: false
        }
      ]
    },
    photoWall: [],
    focusStats: {
      totalMinutes: 0,
      sessionsCompleted: 0,
      streakDays: 0
    },
    onboarding: {
      completed: false,
      step: 0
    },
    settings: {
      hd2dQuality: 2,
      audioEnabled: true,
      timeSpeed: 1
    }
  };
  syncLegacyMapsFromGrids(defaultState);
  return defaultState;
}

function ssSanitizeSaveState(raw) {
  const warnings = [];
  if (!raw || typeof raw !== 'object') {
    return { ok: false, state: null, warnings, error: '存档数据为空或不是有效对象。' };
  }
  const base = createDefaultSaveState();
  const s = Object.assign({}, base, ssCloneJson(raw));

  s.schemaVersion = SAVE_SCHEMA_VERSION;
  s.islandName = String(s.islandName || base.islandName).slice(0, 32);
  s.createdAt = Number.isFinite(Number(s.createdAt)) ? Number(s.createdAt) : base.createdAt;
  s.lastSavedAt = Number.isFinite(Number(s.lastSavedAt)) ? Number(s.lastSavedAt) : Date.now();

  if (!s.mainHouse || typeof s.mainHouse !== 'object') {
    s.mainHouse = base.mainHouse;
    warnings.push('已补全默认主屋配置');
  } else {
    s.mainHouse.level = Math.round(ssClamp(s.mainHouse.level || 1, 1, 3));
    if (!Array.isArray(s.mainHouse.furniture)) s.mainHouse.furniture = base.mainHouse.furniture;
  }

  if (!s.starJar || typeof s.starJar !== 'object') {
    s.starJar = base.starJar;
  } else {
    s.starJar.stars = Math.max(0, Math.round(Number(s.starJar.stars) || 0));
    s.starJar.earnedToday = Math.max(0, Math.round(Number(s.starJar.earnedToday) || 0));
    s.starJar.dailyCap = Math.max(1, Math.round(Number(s.starJar.dailyCap) || 8));
  }

  if (!Array.isArray(s.residents) || s.residents.length === 0) {
    s.residents = base.residents;
    warnings.push('居民列表为空，已恢复默认居民');
  } else {
    s.residents = s.residents.slice(0, 4).map((r, idx) => {
      const def = ssMakeResidentSave(r && RESIDENT_PRESETS[r.id] ? r.id : 'marina', 'resident_lot_' + (idx + 1));
      const merged = Object.assign({}, def, r || {});
      merged.mood = Math.round(ssClamp(merged.mood, 0, 100));
      merged.energy = Math.round(ssClamp(merged.energy, 0, 100));
      merged.affinity = Math.round(ssClamp(merged.affinity, 0, 100));
      merged.stars = Math.max(0, Math.round(Number(merged.stars) || 0));
      if (!Array.isArray(merged.traits) || merged.traits.length === 0) {
        merged.traits = def.traits;
      } else {
        merged.traits = merged.traits.filter((t) => Boolean(TRAITS_DEFS[t])).slice(0, 2);
        if (merged.traits.length === 0) merged.traits = def.traits;
      }
      if (!HOUSE_TYPES[merged.houseType]) merged.houseType = def.houseType;
      if (!merged.room || typeof merged.room !== 'object') merged.room = def.room;
      if (!Array.isArray(merged.room.furniture)) merged.room.furniture = def.room.furniture;

      const rawHasPocket = Boolean(r && r.pocketGrid && Array.isArray(r.pocketGrid.items));
      const rawHasSatchel = Boolean(r && r.satchelGrid && Array.isArray(r.satchelGrid.items));
      const rawHasInv = Boolean(r && r.inventory && typeof r.inventory === 'object' && !Array.isArray(r.inventory));
      const rawHasBag = Boolean(r && Array.isArray(r.bag));

      if (!rawHasPocket) {
        merged.pocketGrid = createGridContainer(
          'pocket:' + merged.id,
          GRID_CONTAINER_SPECS.pocket.cols,
          GRID_CONTAINER_SPECS.pocket.rows
        );
        if (!rawHasInv) merged.inventory = {};
      } else if (!rawHasInv) {
        merged.inventory = undefined;
      }

      if (!rawHasSatchel) {
        merged.satchelGrid = createGridContainer(
          'satchel:' + merged.id,
          GRID_CONTAINER_SPECS.satchel.cols,
          GRID_CONTAINER_SPECS.satchel.rows
        );
        if (!rawHasBag) merged.bag = [];
      } else if (!rawHasBag) {
        merged.bag = undefined;
      }

      if (!Array.isArray(merged.diary)) merged.diary = [];
      if (!Array.isArray(merged.memories)) merged.memories = [];
      if (!Array.isArray(merged.lineCache)) merged.lineCache = [];
      return merged;
    });
  }

  const rawHasStorage = Boolean(raw.storageGrid && Array.isArray(raw.storageGrid.items));
  const rawHasIslandInv = Boolean(raw.islandInventory && typeof raw.islandInventory === 'object' && !Array.isArray(raw.islandInventory));
  const rawHasFurnStore = Boolean(raw.furnitureStorage && typeof raw.furnitureStorage === 'object' && !Array.isArray(raw.furnitureStorage));
  if (!rawHasStorage) {
    s.storageGrid = createGridContainer(
      'storage:island',
      GRID_CONTAINER_SPECS.storage.cols,
      GRID_CONTAINER_SPECS.storage.rows
    );
    s.islandInventory = rawHasIslandInv ? ssCloneJson(raw.islandInventory) : {};
    s.furnitureStorage = rawHasFurnStore ? ssCloneJson(raw.furnitureStorage) : {};
  } else {
    if (!rawHasIslandInv) s.islandInventory = undefined;
    if (!rawHasFurnStore) s.furnitureStorage = undefined;
  }

  if (!Array.isArray(s.gardenPlots)) s.gardenPlots = base.gardenPlots;
  if (!Array.isArray(s.outdoorFurniture)) s.outdoorFurniture = base.outdoorFurniture;
  if (!s.shop || !Array.isArray(s.shop.items) || s.shop.items.length === 0) {
    s.shop = base.shop;
  }
  if (!s.relationships || typeof s.relationships !== 'object') s.relationships = {};
  if (!s.mailbox || typeof s.mailbox !== 'object') s.mailbox = base.mailbox;
  if (!Array.isArray(s.photoWall)) s.photoWall = [];

  reconcileAllGrids(s);
  return { ok: true, state: s, warnings, error: null };
}

export function saveGameState(stateObj, customStorage) {
  const storage = ssResolveStorage(customStorage);
  const checked = ssSanitizeSaveState(stateObj);
  if (!checked.ok) {
    return { ok: false, error: checked.error };
  }
  const toSave = checked.state;
  toSave.lastSavedAt = getGameClock().timestamp;
  const payload = JSON.stringify(toSave);
  if (!storage) {
    return { ok: false, error: '当前运行环境不可用 localStorage。', serialized: payload };
  }
  try {
    storage.setItem(SAVE_STORAGE_KEY, payload);
    return { ok: true, key: SAVE_STORAGE_KEY, bytes: payload.length, savedAt: toSave.lastSavedAt };
  } catch (err) {
    return { ok: false, error: String(err && err.message ? err.message : err) };
  }
}

export function loadGameState(customStorage) {
  const storage = ssResolveStorage(customStorage);
  if (!storage) {
    return { ok: true, state: createDefaultSaveState(), isNew: true, migrated: false, error: null };
  }
  try {
    const rawStr = storage.getItem(SAVE_STORAGE_KEY);
    if (!rawStr) {
      return { ok: true, state: createDefaultSaveState(), isNew: true, migrated: false, error: null };
    }
    const parsed = JSON.parse(rawStr);
    const dataObj = (parsed && parsed.format === 'mai_valley_island_snapshot_v1' && parsed.data)
      ? parsed.data
      : parsed;
    const prevVer = Number(dataObj && dataObj.schemaVersion) || 0;
    const checked = ssSanitizeSaveState(dataObj);
    if (!checked.ok) {
      return { ok: false, state: createDefaultSaveState(), isNew: true, migrated: false, error: checked.error };
    }
    return {
      ok: true,
      state: checked.state,
      isNew: false,
      migrated: prevVer < SAVE_SCHEMA_VERSION,
      warnings: checked.warnings,
      error: null
    };
  } catch (err) {
    return {
      ok: false,
      state: createDefaultSaveState(),
      isNew: true,
      migrated: false,
      error: '读取存档失败：' + String(err && err.message ? err.message : err)
    };
  }
}

export function clearSaveState(customStorage) {
  const storage = ssResolveStorage(customStorage);
  if (!storage || typeof storage.removeItem !== 'function') return false;
  try {
    storage.removeItem(SAVE_STORAGE_KEY);
    return true;
  } catch (_e) {
    return false;
  }
}

export function exportSaveJson(stateObj, pretty) {
  const checked = ssSanitizeSaveState(stateObj);
  const data = checked.ok ? checked.state : createDefaultSaveState();
  const dataStr = JSON.stringify(data);
  const envelope = {
    format: 'mai_valley_island_snapshot_v1',
    schemaVersion: SAVE_SCHEMA_VERSION,
    exportedAt: new Date(getGameClock().timestamp).toISOString(),
    checksum: ssHashStr(dataStr).toString(16).padStart(8, '0'),
    data
  };
  return JSON.stringify(envelope, null, pretty === false ? 0 : 2);
}

export function importSaveJson(jsonStr) {
  if (typeof jsonStr !== 'string' || !jsonStr.trim()) {
    return { ok: false, state: null, warnings: [], error: '导入内容为空。' };
  }
  let parsed;
  try {
    parsed = JSON.parse(jsonStr);
  } catch (err) {
    return { ok: false, state: null, warnings: [], error: 'JSON 格式解析失败：' + String(err.message || err) };
  }

  let dataObj = parsed;
  const warnings = [];
  if (parsed && parsed.format === 'mai_valley_island_snapshot_v1' && parsed.data) {
    dataObj = parsed.data;
    if (parsed.checksum) {
      const calc = ssHashStr(JSON.stringify(parsed.data)).toString(16).padStart(8, '0');
      if (calc !== parsed.checksum) {
        warnings.push('存档校验码与内容略有出入（可能手动编辑过 JSON），已尝试安全校验并导入。');
      }
    }
  }

  const checked = ssSanitizeSaveState(dataObj);
  if (!checked.ok) {
    return { ok: false, state: null, warnings, error: checked.error };
  }
  return {
    ok: true,
    state: checked.state,
    warnings: warnings.concat(checked.warnings || []),
    error: null
  };
}

// =========================================================================
// 5. 离线补算（computeOfflineCatchUp）
// 生成有温度、结合性格的「你不在的时候」小事件、菜园生长（永不枯萎）与小摊每日刷新
// =========================================================================
export function computeOfflineCatchUp(prevTs, nowTs, stateObj) {
  const prev = Number.isFinite(Number(prevTs)) ? Number(prevTs) : Date.now();
  const now = Number.isFinite(Number(nowTs)) ? Number(nowTs) : Date.now();
  const rawElapsedMs = Math.max(0, now - prev);
  // Cap simulation at 7 days (168h) so returning after long breaks stays cozy and never overwhelming
  const cappedMs = Math.min(rawElapsedMs, 7 * 86400000);
  const elapsedMinutes = Math.round(cappedMs / 60000);
  const elapsedHours = Number((cappedMs / 3600000).toFixed(2));

  const prevDate = new Date(prev);
  const nowDate = new Date(now);
  const prevDateKey = ssDateKeyFromDate(prevDate);
  const nowDateKey = ssDateKeyFromDate(nowDate);
  const daysPassed = Math.max(0, Math.floor((
    new Date(nowDate.getFullYear(), nowDate.getMonth(), nowDate.getDate()).getTime() -
    new Date(prevDate.getFullYear(), prevDate.getMonth(), prevDate.getDate()).getTime()
  ) / 86400000));

  const checked = ssSanitizeSaveState(stateObj || createDefaultSaveState());
  const nextState = checked.state;
  const rng = ssSeededRng(ssHashStr(prevDateKey + '_' + nowDateKey + '_' + elapsedMinutes));

  const events = [];
  const cropsGrown = [];
  const ripeCrops = [];
  const foundItems = [];
  let shopRestocked = false;
  let newShopItems = null;

  // 1) 菜园作物离线生长（只生长不枯萎！）
  if (elapsedHours >= 0.1 && Array.isArray(nextState.gardenPlots)) {
    for (let i = 0; i < nextState.gardenPlots.length; i++) {
      const plot = nextState.gardenPlots[i];
      if (!plot || !plot.cropId) continue;
      const cDef = getCropDef(plot.cropId);
      if (!cDef) continue;
      const oldStage = Math.max(0, Math.min(3, Math.floor(Number(plot.stage) || 0)));
      if (oldStage >= 3) {
        ripeCrops.push({ plotId: plot.id, cropId: cDef.id, name: cDef.name });
        continue;
      }
      const waterMul = plot.watered ? 1.2 : 1.0;
      const newHours = (Number(plot.progressHours) || 0) + elapsedHours * waterMul;
      const frac = Math.min(1, newHours / Math.max(0.5, cDef.growHours));
      const newStage = frac >= 1 ? 3 : (frac >= 0.62 ? 2 : (frac >= 0.25 ? 1 : 0));
      plot.progressHours = Number(Math.min(cDef.growHours, newHours).toFixed(2));
      plot.stage = Math.max(oldStage, newStage);
      if (elapsedHours >= 3) plot.watered = false; // soil dries gently after long away

      if (plot.stage > oldStage) {
        cropsGrown.push({ plotId: plot.id, cropId: cDef.id, name: cDef.name, fromStage: oldStage, toStage: plot.stage });
        if (plot.stage === 3) {
          ripeCrops.push({ plotId: plot.id, cropId: cDef.id, name: cDef.name });
        }
      }
    }
  }

  if (ripeCrops.length > 0 && elapsedMinutes >= 15) {
    const names = ripeCrops.map((c) => c.name).slice(0, 3).join('、');
    events.push({
      kind: 'garden',
      residentId: null,
      text: `小菜园里的${names}已经饱满成熟啦，散发着甜甜的香气，正等你去收获呢！`
    });
  }

  // 2) 跨日刷新：岛上小摊每日 6 件新货 + 星星罐每日上限重置（绝不扣已有星星！）
  if (prevDateKey !== nowDateKey || (nextState.shop && nextState.shop.dateKey !== nowDateKey)) {
    const owned = [];
    (nextState.mainHouse.furniture || []).forEach((f) => owned.push(f.itemId));
    (nextState.residents || []).forEach((r) => (r.room.furniture || []).forEach((f) => owned.push(f.itemId)));
    newShopItems = generateDailyShopItems(nowDateKey, { ownedFurniture: owned });
    nextState.shop = {
      dateKey: nowDateKey,
      items: newShopItems
    };
    nextState.starJar.earnedToday = 0;
    nextState.starJar.lastEarnDate = nowDateKey;
    shopRestocked = true;
    events.push({
      kind: 'shop',
      residentId: null,
      text: `岛上小摊今天换上了 6 件崭新好物（有${newShopItems[0].name}和${newShopItems[4].name}等），大家正好奇地凑过去看。`
    });
  }

  // 3) 温和精力/心情恢复 + 性格化「你不在的时候」暖心小事件
  const foragePool = Object.values(ITEMS_CATALOG).filter((it) => it.category === 'foraged');
  if (elapsedMinutes >= 10) {
    const maxResidentEvents = elapsedHours >= 6 ? 4 : (elapsedHours >= 1.5 ? 2 : 1);
    const residents = nextState.residents || [];

    for (let i = 0; i < residents.length; i++) {
      const r = residents[i];
      // Gentle non-punishing rest recovery
      const furnCount = (r.room && Array.isArray(r.room.furniture)) ? r.room.furniture.length : 0;
      const restGain = Math.min(28, Math.round(elapsedHours * 6));
      const cozyGain = Math.min(12, Math.round(elapsedHours * (1.5 + furnCount * 0.15)));
      r.energy = Math.round(ssClamp((r.energy || 70) + restGain, 45, 100));
      r.mood = Math.round(ssClamp((r.mood || 75) + cozyGain, 55, 100));

      if (events.length < maxResidentEvents + 2) {
        const traitKey = r.traits[Math.floor(rng() * r.traits.length)] || '热心';
        const traitDef = TRAITS_DEFS[traitKey] || TRAITS_DEFS['热心'];
        const tpls = traitDef.offlineEventTemplates || ['{name}在岛上悠闲地晒了会儿太阳。'];
        const tpl = tpls[Math.floor(rng() * tpls.length)];
        const text = tpl.replace(/\{name\}/g, r.shortLabel || r.name);
        events.push({
          kind: 'resident_life',
          residentId: r.id,
          trait: traitKey,
          text
        });
        if (elapsedHours >= 2) {
          r.diary.push({
            dateKey: nowDateKey,
            mood: '温暖',
            text: '你离开的这段时间里：' + text,
            createdAt: now
          });
          if (r.diary.length > 30) r.diary.splice(0, r.diary.length - 30);
        }
      }

      // Small cozy foraged gift discovered while away (>= 45 min)
      if (elapsedMinutes >= 45 && foragePool.length > 0 && rng() < 0.65) {
        const picked = foragePool[Math.floor(rng() * foragePool.length)];
        r.inventory[picked.id] = (r.inventory[picked.id] || 0) + 1;
        foundItems.push({ residentId: r.id, residentName: r.shortLabel || r.name, itemId: picked.id, itemName: picked.name });
      }
    }

    // Pairwise social mini-event when 2+ residents live on the island & away >= 30 min
    if (residents.length >= 2 && elapsedMinutes >= 30) {
      const a = residents[0];
      const b = residents[Math.min(residents.length - 1, 1 + Math.floor(rng() * (residents.length - 1)))];
      const relKey = [a.id, b.id].sort().join('::');
      const rel = nextState.relationships[relKey] || { score: 15, level: '认识', lastMetAt: now, history: [] };
      rel.score = Math.min(100, (Number(rel.score) || 0) + Math.min(8, Math.max(2, Math.round(elapsedHours * 1.5))));
      rel.level = rel.score >= 85 ? '挚友' : (rel.score >= 55 ? '好朋友' : (rel.score >= 25 ? '熟悉' : '认识'));
      rel.lastMetAt = now;
      nextState.relationships[relKey] = rel;

      const socialLines = [
        `${a.shortLabel || a.name}和${b.shortLabel || b.name}并排坐在花园长椅上喝了杯花茶，聊得特别开心。`,
        `${a.shortLabel || a.name}去${b.shortLabel || b.name}的小屋串了门，一起分享了刚烤好的小点心。`,
        `${a.shortLabel || a.name}和${b.shortLabel || b.name}结伴去码头吹风看云，关系又更亲近了一点。`
      ];
      events.push({
        kind: 'social',
        residentIds: [a.id, b.id],
        text: socialLines[Math.floor(rng() * socialLines.length)]
      });
    }
  }

  if (foundItems.length > 0) {
    const f0 = foundItems[0];
    events.push({
      kind: 'forage',
      residentId: f0.residentId,
      itemId: f0.itemId,
      text: `${f0.residentName}散步时顺手拾到一份${f0.itemName}，小心放进了小包里想给你看。`
    });
  }

  nextState.lastSavedAt = now;
  reconcileAllGrids(nextState);

  let summaryText = '你刚离开一小会儿，岛上一切安好，大家正等你回来呢。';
  if (elapsedMinutes >= 10) {
    const spanLabel = daysPassed >= 1
      ? `${daysPassed} 天`
      : (elapsedHours >= 1 ? `${Math.round(elapsedHours)} 小时` : `${elapsedMinutes} 分钟`);
    summaryText = `在你离开的 ${spanLabel} 里，麦谷岛悄悄发生了 ${events.length} 件暖心小事：`;
  }

  return {
    elapsedMs: rawElapsedMs,
    elapsedMinutes,
    elapsedHours,
    daysPassed,
    events,
    cropsGrown,
    ripeCrops,
    shopRestocked,
    newShopItems,
    foundItems,
    summaryText,
    nextState
  };
}
