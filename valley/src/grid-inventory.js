// Mai Valley · 塔科夫 / 华容道风格多尺寸网格背包引擎 (grid-inventory.js)
// 支持全部 46 件物品 + 44 件家具的不同物理格数占用 (1x1 ~ 3x3)、90° 旋转、华容道交换挤让、自动整包与容器规则。
// 注意：为兼容 valley/tools/bundle_single_html.py 单文件 IIFE 打包，仅使用 `export const` / `export function`，
// 所有模块私有符号统一以 `gi` 为前缀，零命名冲突。

import { FURNITURE_CATALOG } from './sprites-furniture.js';
import { ITEMS_CATALOG } from './sprites-items.js';

// ============================================================================
// 1. 容器规格与全量 90 件物品/家具物理尺寸表（46 物品 + 44 家具）
// ============================================================================

export const GRID_CONTAINER_SPECS = {
  pocket: {
    kind: 'pocket',
    cols: 6,
    rows: 4,
    label: '随身口袋',
    allowFurniture: true,
    maxFurnitureW: 2,
    maxFurnitureH: 2
  },
  satchel: {
    kind: 'satchel',
    cols: 4,
    rows: 3,
    label: '出门小包',
    allowFurniture: false,
    maxFurnitureW: 0,
    maxFurnitureH: 0
  },
  storage: {
    kind: 'storage',
    cols: 10,
    rows: 7,
    label: '岛屿木箱',
    allowFurniture: true,
    maxFurnitureW: 99,
    maxFurnitureH: 99
  }
};

export const ITEM_GRID_SIZES = {
  // --- 46 ITEMS ---
  // 1x1 (Tiny Pocketables: 24 items)
  flower_daisy:          { w: 1, h: 1, kind: 'item' },
  flower_clover:         { w: 1, h: 1, kind: 'item' },
  flower_chamomile_wild: { w: 1, h: 1, kind: 'item' },
  crop_chamomile:        { w: 1, h: 1, kind: 'item' },
  crop_mint:             { w: 1, h: 1, kind: 'item' },
  fruit_apple:           { w: 1, h: 1, kind: 'item' },
  fruit_berry:           { w: 1, h: 1, kind: 'item' },
  fruit_peach:           { w: 1, h: 1, kind: 'item' },
  fruit_citrus:          { w: 1, h: 1, kind: 'item' },
  crop_strawberry:       { w: 1, h: 1, kind: 'item' },
  crop_tomato:           { w: 1, h: 1, kind: 'item' },
  mat_stone:             { w: 1, h: 1, kind: 'item' },
  gift_star_brooch:      { w: 1, h: 1, kind: 'item' },
  gift_glass_marbles:    { w: 1, h: 1, kind: 'item' },
  gift_pocket_watch:     { w: 1, h: 1, kind: 'item' },
  gift_ocarina:          { w: 1, h: 1, kind: 'item' },
  keepsake_bestie_badge: { w: 1, h: 1, kind: 'item' },
  gift_blue_teacup:      { w: 1, h: 1, kind: 'item' },
  tea_mint:              { w: 1, h: 1, kind: 'item' },
  tea_chamomile:         { w: 1, h: 1, kind: 'item' },
  tea_berry:             { w: 1, h: 1, kind: 'item' },
  tea_peach:             { w: 1, h: 1, kind: 'item' },
  tea_citrus:            { w: 1, h: 1, kind: 'item' },
  snack_carrot_muffin:   { w: 1, h: 1, kind: 'item' },

  // 1x2 (Tall / Slender — Rotatable to 2x1: 9 items)
  flower_lavender:       { w: 1, h: 2, kind: 'item' },
  flower_sunflower:      { w: 1, h: 2, kind: 'item' },
  flower_tulip:          { w: 1, h: 2, kind: 'item' },
  flower_bluebell:       { w: 1, h: 2, kind: 'item' },
  flower_rose:           { w: 1, h: 2, kind: 'item' },
  crop_carrot:           { w: 1, h: 2, kind: 'item' },
  gift_shell_chime:      { w: 1, h: 2, kind: 'item' },
  gift_feather_bookmark: { w: 1, h: 2, kind: 'item' },
  keepsake_polaroid:     { w: 1, h: 2, kind: 'item' },

  // 2x1 (Wide / Horizontal — Rotatable to 1x2: 7 items)
  mat_wood:              { w: 2, h: 1, kind: 'item' },
  mat_twig:              { w: 2, h: 1, kind: 'item' },
  gift_knit_scarf:       { w: 2, h: 1, kind: 'item' },
  gift_kaleidoscope:     { w: 2, h: 1, kind: 'item' },
  letter_arrival:        { w: 2, h: 1, kind: 'item' },
  snack_apple_cookie:    { w: 2, h: 1, kind: 'item' },
  snack_tomato_tart:     { w: 2, h: 1, kind: 'item' },

  // 2x2 (Chunky / Substantial: 6 items)
  crop_pumpkin:          { w: 2, h: 2, kind: 'item' },
  snack_strawberry_cake: { w: 2, h: 2, kind: 'item' },
  snack_pumpkin_pie:     { w: 2, h: 2, kind: 'item' },
  gift_wool_warmer:      { w: 2, h: 2, kind: 'item' },
  gift_whale_carving:    { w: 2, h: 2, kind: 'item' },
  gift_clover_press:     { w: 2, h: 2, kind: 'item' },

  // --- 44 FURNITURE ---
  // 1x2 (Tall Compact Furniture: 12 pieces)
  lamp_banker:           { w: 1, h: 2, kind: 'furniture' },
  lantern_paper:         { w: 1, h: 2, kind: 'furniture' },
  candlestick_brass:     { w: 1, h: 2, kind: 'furniture' },
  hourglass_wood:        { w: 1, h: 2, kind: 'furniture' },
  candle_timer:          { w: 1, h: 2, kind: 'furniture' },
  wind_chime:            { w: 1, h: 2, kind: 'furniture' },
  plant_potted:          { w: 1, h: 2, kind: 'furniture' },
  vase_flowers:          { w: 1, h: 2, kind: 'furniture' },
  globe_vintage:         { w: 1, h: 2, kind: 'furniture' },
  trophy_little:         { w: 1, h: 2, kind: 'furniture' },
  mailbox_home:          { w: 1, h: 2, kind: 'furniture' },
  star_jar:              { w: 1, h: 2, kind: 'furniture' },

  // 2x1 (Low Wide Furniture: 5 pieces)
  cushion_floor:         { w: 2, h: 1, kind: 'furniture' },
  cat_bed:               { w: 2, h: 1, kind: 'furniture' },
  radio_retro:           { w: 2, h: 1, kind: 'furniture' },
  chest_treasure:        { w: 2, h: 1, kind: 'furniture' },
  painting_valley:       { w: 2, h: 1, kind: 'furniture' },

  // 2x2 (Medium Furniture: 11 pieces)
  chair_wood:            { w: 2, h: 2, kind: 'furniture' },
  armchair_plush:        { w: 2, h: 2, kind: 'furniture' },
  beanbag_lazy:          { w: 2, h: 2, kind: 'furniture' },
  table_round:           { w: 2, h: 2, kind: 'furniture' },
  clock_tomato:          { w: 2, h: 2, kind: 'furniture' },
  music_box:             { w: 2, h: 2, kind: 'furniture' },
  kettle_copper:         { w: 2, h: 2, kind: 'furniture' },
  snack_stand:           { w: 2, h: 2, kind: 'furniture' },
  fruit_basket:          { w: 2, h: 2, kind: 'furniture' },
  fishbowl_glass:        { w: 2, h: 2, kind: 'furniture' },
  gift_shelf:            { w: 2, h: 2, kind: 'furniture' },

  // 1x3 & 3x1 (Long Slender Furniture: 2 pieces)
  mirror_standing:       { w: 1, h: 3, kind: 'furniture' },
  hammock_cloth:         { w: 3, h: 1, kind: 'furniture' },

  // 2x3 (Tall Bulky Furniture: 4 pieces)
  bed_patchwork:         { w: 2, h: 3, kind: 'furniture' },
  bookshelf_tall:        { w: 2, h: 3, kind: 'furniture' },
  wardrobe_oak:          { w: 2, h: 3, kind: 'furniture' },
  flower_stand:          { w: 2, h: 3, kind: 'furniture' },

  // 3x2 (Wide Bulky Furniture: 7 pieces)
  table_tea:             { w: 3, h: 2, kind: 'furniture' },
  desk_study:            { w: 3, h: 2, kind: 'furniture' },
  bench_garden:          { w: 3, h: 2, kind: 'furniture' },
  picnic_mat:            { w: 3, h: 2, kind: 'furniture' },
  rug_woven:             { w: 3, h: 2, kind: 'furniture' },
  photo_wall:            { w: 3, h: 2, kind: 'furniture' },
  campfire_stone:        { w: 3, h: 2, kind: 'furniture' },

  // 3x3 (Monumental Furniture: 3 pieces)
  fireplace_brick:       { w: 3, h: 3, kind: 'furniture' },
  tent_indoor:           { w: 3, h: 3, kind: 'furniture' },
  swing_wood:            { w: 3, h: 3, kind: 'furniture' }
};

// ============================================================================
// 2. 内部辅助函数（全量 `gi` 前缀）
// ============================================================================

let giUidCounter = 1;

function giNextUid(itemId) {
  giUidCounter += 1;
  return 'gi_' + String(itemId || 'obj') + '_' + giUidCounter.toString(36);
}

function giClampInt(v, min, max) {
  const n = Math.floor(Number(v));
  if (!Number.isFinite(n)) return min;
  return n < min ? min : (n > max ? max : n);
}

function giResolveContainerKind(gridOrId) {
  const idStr = typeof gridOrId === 'string'
    ? gridOrId
    : (gridOrId && (gridOrId.containerKind || gridOrId.id)) || 'storage';
  if (idStr.startsWith('satchel')) return 'satchel';
  if (idStr.startsWith('pocket')) return 'pocket';
  return 'storage';
}

function giEffectiveSize(entry) {
  const baseW = Math.max(1, Math.floor(Number(entry.baseW) || 1));
  const baseH = Math.max(1, Math.floor(Number(entry.baseH) || 1));
  const rot = Boolean(entry.rotated) && baseW !== baseH;
  return {
    w: rot ? baseH : baseW,
    h: rot ? baseW : baseH,
    baseW,
    baseH,
    rotated: rot
  };
}

function giRectsOverlap(ax, ay, aw, ah, bx, by, bw, bh) {
  return !(ax + aw <= bx || bx + bw <= ax || ay + ah <= by || by + bh <= ay);
}

function giToIgnoreSet(ignoreUids) {
  if (!ignoreUids) return null;
  if (ignoreUids instanceof Set) return ignoreUids;
  if (Array.isArray(ignoreUids)) return new Set(ignoreUids);
  return new Set([String(ignoreUids)]);
}

function giCloneGrid(grid) {
  if (!grid || typeof grid !== 'object') return null;
  return {
    id: String(grid.id || 'storage:island'),
    cols: Math.max(1, Math.floor(Number(grid.cols) || 6)),
    rows: Math.max(1, Math.floor(Number(grid.rows) || 4)),
    items: Array.isArray(grid.items)
      ? grid.items.map((it) => ({
          uid: String(it.uid || giNextUid(it.itemId)),
          itemId: String(it.itemId),
          kind: it.kind === 'furniture' ? 'furniture' : 'item',
          gx: Math.floor(Number(it.gx) || 0),
          gy: Math.floor(Number(it.gy) || 0),
          baseW: Math.max(1, Math.floor(Number(it.baseW) || 1)),
          baseH: Math.max(1, Math.floor(Number(it.baseH) || 1)),
          rotated: Boolean(it.rotated),
          qty: Math.max(1, Math.floor(Number(it.qty) || 1))
        }))
      : []
  };
}

// ============================================================================
// 3. 元数据、容器准入与空间碰撞查询
// ============================================================================

export function getGridItemMeta(itemId, kindHint) {
  const id = String(itemId || '');
  const entry = ITEM_GRID_SIZES[id];
  const furnDef = FURNITURE_CATALOG[id] || null;
  const itemDef = ITEMS_CATALOG[id] || null;

  let kind = kindHint || (entry ? entry.kind : (furnDef && !itemDef ? 'furniture' : 'item'));
  if (kind !== 'furniture' && kind !== 'item') {
    kind = furnDef && !itemDef ? 'furniture' : 'item';
  }

  let baseW = entry ? entry.w : 1;
  let baseH = entry ? entry.h : 1;
  if (!entry && furnDef) {
    const fw = (furnDef.footprint && furnDef.footprint.w) || 24;
    const fh = (furnDef.footprint && furnDef.footprint.h) || 14;
    baseW = fw >= 34 ? 3 : (fw >= 20 ? 2 : 1);
    baseH = fh >= 22 ? 3 : (fh >= 14 ? 2 : 1);
  }

  const category = kind === 'furniture'
    ? (furnDef ? furnDef.category : 'decor')
    : (itemDef ? itemDef.category : 'foraged');

  // Tarkov stacking rule:
  // Anything with w*h >= 2, furniture, or food/gift/keepsake has maxStack = 1.
  // Only tiny 1x1 raw foraged or crop items stack up to 3.
  const isTinyRaw = kind === 'item' && baseW === 1 && baseH === 1 && (category === 'foraged' || category === 'crop');
  const maxStack = isTinyRaw ? 3 : 1;

  return {
    id,
    kind,
    baseW,
    baseH,
    maxStack,
    category,
    name: (kind === 'furniture' ? furnDef?.name : itemDef?.name) || id,
    rotatable: baseW !== baseH
  };
}

export function getGridFootprint(idOrEntry, rotated) {
  const isObj = Boolean(idOrEntry && typeof idOrEntry === 'object');
  const id = isObj ? idOrEntry.itemId : idOrEntry;
  const kindHint = isObj ? idOrEntry.kind : undefined;
  const meta = getGridItemMeta(id, kindHint);
  const rotFlag = rotated !== undefined ? Boolean(rotated) : Boolean(isObj && idOrEntry.rotated);
  const rot = rotFlag && meta.baseW !== meta.baseH;
  return {
    w: rot ? meta.baseH : meta.baseW,
    h: rot ? meta.baseW : meta.baseH,
    baseW: meta.baseW,
    baseH: meta.baseH,
    rotated: rot,
    kind: meta.kind,
    maxStack: meta.maxStack
  };
}

export function createGridContainer(id, cols, rows, items = []) {
  const kind = giResolveContainerKind(id);
  const spec = GRID_CONTAINER_SPECS[kind] || GRID_CONTAINER_SPECS.storage;
  return {
    id: String(id || 'storage:island'),
    cols: Math.max(1, Math.floor(Number(cols) || spec.cols)),
    rows: Math.max(1, Math.floor(Number(rows) || spec.rows)),
    items: Array.isArray(items) ? items.slice() : []
  };
}

export function canContainerAcceptItem(gridOrKind, itemId, kindOverride) {
  const containerKind = giResolveContainerKind(gridOrKind);
  const spec = GRID_CONTAINER_SPECS[containerKind] || GRID_CONTAINER_SPECS.storage;
  const meta = getGridItemMeta(itemId, kindOverride);

  if (meta.kind === 'furniture') {
    if (!spec.allowFurniture) {
      return {
        ok: false,
        code: 'SATCHEL_ITEMS_ONLY',
        reason: '出门小包只能装茶点、花朵和小礼物哦～'
      };
    }
    if (meta.baseW > spec.maxFurnitureW || meta.baseH > spec.maxFurnitureH) {
      return {
        ok: false,
        code: 'TOO_LARGE_FOR_POCKET',
        reason: `${meta.name}（${meta.baseW}×${meta.baseH}）太大啦，需要放进岛屿木箱`
      };
    }
  }
  return { ok: true, code: null, reason: null, meta };
}

export function canPlaceInGrid(grid, w, h, gx, gy, ignoreUids = []) {
  if (!grid || typeof grid !== 'object') {
    return { ok: false, outOfBounds: true, overlaps: [] };
  }
  const cols = Math.max(1, Math.floor(Number(grid.cols) || 1));
  const rows = Math.max(1, Math.floor(Number(grid.rows) || 1));
  const ww = Math.max(1, Math.floor(Number(w) || 1));
  const hh = Math.max(1, Math.floor(Number(h) || 1));
  const x = Math.floor(Number(gx));
  const y = Math.floor(Number(gy));

  if (!Number.isFinite(x) || !Number.isFinite(y) || x < 0 || y < 0 || x + ww > cols || y + hh > rows) {
    return { ok: false, outOfBounds: true, overlaps: [] };
  }

  const ignore = giToIgnoreSet(ignoreUids);
  const overlaps = [];
  const items = Array.isArray(grid.items) ? grid.items : [];
  for (let i = 0; i < items.length; i++) {
    const it = items[i];
    if (!it || (ignore && ignore.has(it.uid))) continue;
    const sz = giEffectiveSize(it);
    if (giRectsOverlap(x, y, ww, hh, it.gx, it.gy, sz.w, sz.h)) {
      overlaps.push(it.uid);
    }
  }
  return { ok: overlaps.length === 0, outOfBounds: false, overlaps };
}

export function findFirstFitInGrid(grid, baseW, baseH, allowRotate = true, ignoreUids = []) {
  if (!grid || typeof grid !== 'object') return null;
  const cols = Math.max(1, Math.floor(Number(grid.cols) || 1));
  const rows = Math.max(1, Math.floor(Number(grid.rows) || 1));
  const bw = Math.max(1, Math.floor(Number(baseW) || 1));
  const bh = Math.max(1, Math.floor(Number(baseH) || 1));

  const orientations = [{ w: bw, h: bh, rotated: false }];
  if (allowRotate && bw !== bh) {
    orientations.push({ w: bh, h: bw, rotated: true });
  }

  for (let oi = 0; oi < orientations.length; oi++) {
    const o = orientations[oi];
    if (o.w > cols || o.h > rows) continue;
    for (let gy = 0; gy <= rows - o.h; gy++) {
      for (let gx = 0; gx <= cols - o.w; gx++) {
        const res = canPlaceInGrid(grid, o.w, o.h, gx, gy, ignoreUids);
        if (res.ok) {
          return { gx, gy, rotated: o.rotated };
        }
      }
    }
  }
  return null;
}

// ============================================================================
// 4. 核心空间增删、华容道交换移动、旋转与一键自动整包
// ============================================================================

export function addGridItem(grid, itemId, qty = 1, opts = {}) {
  const amount = Math.max(0, Math.floor(Number(qty) || 0));
  if (!grid || !itemId || amount <= 0) {
    return { ok: false, added: 0, remaining: amount, placedUids: [], full: false };
  }
  if (!Array.isArray(grid.items)) grid.items = [];

  const allowCheck = canContainerAcceptItem(grid, itemId, opts.kind);
  if (!allowCheck.ok) {
    return {
      ok: false,
      added: 0,
      remaining: amount,
      placedUids: [],
      full: false,
      code: allowCheck.code,
      reason: allowCheck.reason
    };
  }

  const meta = allowCheck.meta;
  let remaining = amount;
  let added = 0;
  const placedUids = [];

  // 1) Top up existing stackable 1x1 raw entries first (unless explicit position requested)
  const hasExplicitPos = Number.isFinite(Number(opts.gx)) && Number.isFinite(Number(opts.gy));
  if (meta.maxStack > 1 && !hasExplicitPos) {
    for (let i = 0; i < grid.items.length && remaining > 0; i++) {
      const it = grid.items[i];
      if (it.itemId === meta.id && it.kind === meta.kind && it.qty < meta.maxStack) {
        const take = Math.min(remaining, meta.maxStack - it.qty);
        it.qty += take;
        remaining -= take;
        added += take;
        placedUids.push(it.uid);
      }
    }
  }

  // 2) Place new grid entries
  while (remaining > 0) {
    const pieceQty = Math.min(remaining, meta.maxStack);
    let fit = null;
    if (hasExplicitPos && placedUids.length === 0) {
      const reqRot = Boolean(opts.rotated) && meta.baseW !== meta.baseH;
      const rw = reqRot ? meta.baseH : meta.baseW;
      const rh = reqRot ? meta.baseW : meta.baseH;
      const check = canPlaceInGrid(grid, rw, rh, opts.gx, opts.gy);
      if (check.ok) {
        fit = { gx: Math.floor(Number(opts.gx)), gy: Math.floor(Number(opts.gy)), rotated: reqRot };
      }
    }
    if (!fit) {
      fit = findFirstFitInGrid(grid, meta.baseW, meta.baseH, opts.allowRotate !== false);
    }
    if (!fit) break;

    const uid = giNextUid(meta.id);
    grid.items.push({
      uid,
      itemId: meta.id,
      kind: meta.kind,
      gx: fit.gx,
      gy: fit.gy,
      baseW: meta.baseW,
      baseH: meta.baseH,
      rotated: Boolean(fit.rotated),
      qty: pieceQty
    });
    placedUids.push(uid);
    added += pieceQty;
    remaining -= pieceQty;
  }

  return {
    ok: added > 0,
    added,
    remaining,
    placedUids,
    full: remaining > 0
  };
}

export function consumeGridItem(grid, itemId, qty = 1, opts = {}) {
  const need = Math.max(0, Math.floor(Number(qty) || 0));
  if (!grid || !Array.isArray(grid.items) || !itemId || need <= 0) {
    return { ok: false, consumed: 0, removedUids: [] };
  }
  const kindFilter = opts.kind || null;
  const uidFilter = opts.uid || null;

  let totalHave = 0;
  for (let i = 0; i < grid.items.length; i++) {
    const it = grid.items[i];
    if (it.itemId !== itemId) continue;
    if (kindFilter && it.kind !== kindFilter) continue;
    if (uidFilter && it.uid !== uidFilter) continue;
    totalHave += Math.max(1, Math.floor(Number(it.qty) || 1));
  }
  if (totalHave < need) {
    return { ok: false, consumed: 0, removedUids: [] };
  }

  // Consume from smallest/latest stacks first so tidy full stacks remain intact
  const candidates = grid.items
    .filter((it) => it.itemId === itemId && (!kindFilter || it.kind === kindFilter) && (!uidFilter || it.uid === uidFilter))
    .sort((a, b) => a.qty - b.qty);

  let left = need;
  const removedUids = [];
  for (let i = 0; i < candidates.length && left > 0; i++) {
    const it = candidates[i];
    const take = Math.min(left, it.qty);
    it.qty -= take;
    left -= take;
    if (it.qty <= 0) {
      removedUids.push(it.uid);
    }
  }
  if (removedUids.length > 0) {
    const rmSet = new Set(removedUids);
    grid.items = grid.items.filter((it) => !rmSet.has(it.uid));
  }
  return { ok: true, consumed: need, removedUids };
}

function giFindNearestFreeSpot(grid, baseW, baseH, prefGx, prefGy, prefRot, ignoreUids, blockedRect) {
  const cols = Math.max(1, Math.floor(Number(grid.cols) || 1));
  const rows = Math.max(1, Math.floor(Number(grid.rows) || 1));
  const orients = [{ w: prefRot ? baseH : baseW, h: prefRot ? baseW : baseH, rotated: Boolean(prefRot) }];
  if (baseW !== baseH) {
    orients.push({ w: prefRot ? baseW : baseH, h: prefRot ? baseH : baseW, rotated: !prefRot });
  }

  let best = null;
  let bestDist = Infinity;

  for (let oi = 0; oi < orients.length; oi++) {
    const o = orients[oi];
    if (o.w > cols || o.h > rows) continue;
    for (let gy = 0; gy <= rows - o.h; gy++) {
      for (let gx = 0; gx <= cols - o.w; gx++) {
        if (blockedRect && giRectsOverlap(gx, gy, o.w, o.h, blockedRect.gx, blockedRect.gy, blockedRect.w, blockedRect.h)) {
          continue;
        }
        const chk = canPlaceInGrid(grid, o.w, o.h, gx, gy, ignoreUids);
        if (!chk.ok) continue;
        const dist = Math.abs(gx - prefGx) + Math.abs(gy - prefGy) + (oi === 1 ? 0.35 : 0);
        if (dist < bestDist) {
          bestDist = dist;
          best = { gx, gy, rotated: o.rotated };
        }
      }
    }
  }
  return best;
}

export function moveGridItem(params) {
  const { fromGrid, toGrid, uid, toGx, toGy, rotated } = params || {};
  if (!fromGrid || !toGrid || !Array.isArray(fromGrid.items) || !Array.isArray(toGrid.items)) {
    return { ok: false, code: 'INVALID_GRID', reason: '无效的网格容器' };
  }
  const idxA = fromGrid.items.findIndex((it) => it.uid === uid);
  if (idxA < 0) {
    return { ok: false, code: 'ITEM_NOT_FOUND', reason: '找不到要移动的物品' };
  }

  const itemA = fromGrid.items[idxA];
  const acceptA = canContainerAcceptItem(toGrid, itemA.itemId, itemA.kind);
  if (!acceptA.ok) {
    return { ok: false, code: acceptA.code, reason: acceptA.reason };
  }

  const sameGrid = fromGrid === toGrid;
  const nextRot = rotated !== undefined
    ? (Boolean(rotated) && itemA.baseW !== itemA.baseH)
    : (Boolean(itemA.rotated) && itemA.baseW !== itemA.baseH);
  const wA = nextRot ? itemA.baseH : itemA.baseW;
  const hA = nextRot ? itemA.baseW : itemA.baseH;
  const gxA = Math.floor(Number(toGx));
  const gyA = Math.floor(Number(toGy));

  const check = canPlaceInGrid(toGrid, wA, hA, gxA, gyA, sameGrid ? [itemA.uid] : []);
  if (check.outOfBounds) {
    return { ok: false, code: 'OUT_OF_BOUNDS', outOfBounds: true, overlaps: [], reason: '超出格子边界了' };
  }

  // Case 1: Direct unobstructed placement
  if (check.ok) {
    if (!sameGrid) {
      fromGrid.items.splice(idxA, 1);
      toGrid.items.push(itemA);
    }
    itemA.gx = gxA;
    itemA.gy = gyA;
    itemA.rotated = nextRot;
    return { ok: true, moved: itemA, swapped: null, stacked: false };
  }

  // Case 2: Overlap with exactly ONE item B -> try Stack Merge OR Klotski ("华容道") Swap / Nudge!
  if (check.overlaps.length === 1) {
    const uidB = check.overlaps[0];
    const idxB = toGrid.items.findIndex((it) => it.uid === uidB);
    const itemB = idxB >= 0 ? toGrid.items[idxB] : null;
    if (itemB) {
      const metaA = getGridItemMeta(itemA.itemId, itemA.kind);
      // 2a) Same stackable 1x1 item merge
      if (itemB.itemId === itemA.itemId && itemB.kind === itemA.kind && metaA.maxStack > 1 && itemB.qty < metaA.maxStack) {
        const canTake = Math.min(itemA.qty, metaA.maxStack - itemB.qty);
        itemB.qty += canTake;
        itemA.qty -= canTake;
        if (itemA.qty <= 0) {
          fromGrid.items.splice(idxA, 1);
        }
        return {
          ok: true,
          stacked: true,
          mergedQty: canTake,
          moved: itemA.qty > 0 ? itemA : itemB,
          swapped: null
        };
      }

      // 2b) Klotski Swap: place B into A's vacated slot in fromGrid (if fromGrid accepts B!)
      const acceptBInFrom = canContainerAcceptItem(fromGrid, itemB.itemId, itemB.kind);
      const blockedInTo = { gx: gxA, gy: gyA, w: wA, h: hA };

      if (acceptBInFrom.ok) {
        const bOrients = [
          { w: itemB.rotated ? itemB.baseH : itemB.baseW, h: itemB.rotated ? itemB.baseW : itemB.baseH, rotated: Boolean(itemB.rotated) }
        ];
        if (itemB.baseW !== itemB.baseH) {
          bOrients.push({ w: itemB.rotated ? itemB.baseW : itemB.baseH, h: itemB.rotated ? itemB.baseH : itemB.baseW, rotated: !itemB.rotated });
        }
        for (let oi = 0; oi < bOrients.length; oi++) {
          const bo = bOrients[oi];
          if (sameGrid && giRectsOverlap(itemA.gx, itemA.gy, bo.w, bo.h, gxA, gyA, wA, hA)) continue;
          const bCheck = canPlaceInGrid(fromGrid, bo.w, bo.h, itemA.gx, itemA.gy, sameGrid ? [itemA.uid, itemB.uid] : [itemA.uid]);
          if (bCheck.ok) {
            const oldAx = itemA.gx;
            const oldAy = itemA.gy;
            if (!sameGrid) {
              fromGrid.items.splice(idxA, 1);
              const curIdxB = toGrid.items.findIndex((x) => x.uid === itemB.uid);
              toGrid.items.splice(curIdxB, 1);
              toGrid.items.push(itemA);
              fromGrid.items.push(itemB);
            }
            itemA.gx = gxA;
            itemA.gy = gyA;
            itemA.rotated = nextRot;
            itemB.gx = oldAx;
            itemB.gy = oldAy;
            itemB.rotated = bo.rotated;
            return {
              ok: true,
              moved: itemA,
              stacked: false,
              swapped: { uid: itemB.uid, itemId: itemB.itemId, gridId: fromGrid.id, gx: itemB.gx, gy: itemB.gy, rotated: itemB.rotated, mode: 'swap' }
            };
          }
        }
      }

      // 2c) Klotski Adjacent Nudge: slide B smoothly to the closest free adjacent cells inside toGrid!
      const ignoreInTo = sameGrid ? [itemA.uid, itemB.uid] : [itemB.uid];
      const nudgeSpot = giFindNearestFreeSpot(toGrid, itemB.baseW, itemB.baseH, itemB.gx, itemB.gy, itemB.rotated, ignoreInTo, blockedInTo);
      if (nudgeSpot) {
        if (!sameGrid) {
          fromGrid.items.splice(idxA, 1);
          toGrid.items.push(itemA);
        }
        itemA.gx = gxA;
        itemA.gy = gyA;
        itemA.rotated = nextRot;
        itemB.gx = nudgeSpot.gx;
        itemB.gy = nudgeSpot.gy;
        itemB.rotated = nudgeSpot.rotated;
        return {
          ok: true,
          moved: itemA,
          stacked: false,
          swapped: { uid: itemB.uid, itemId: itemB.itemId, gridId: toGrid.id, gx: itemB.gx, gy: itemB.gy, rotated: itemB.rotated, mode: 'nudge' }
        };
      }

      // 2d) Cross-container fallback: if fromGrid accepts B anywhere else free, swap cleanly across containers
      if (!sameGrid && acceptBInFrom.ok) {
        const crossFit = findFirstFitInGrid(fromGrid, itemB.baseW, itemB.baseH, true, [itemA.uid]);
        if (crossFit) {
          fromGrid.items.splice(idxA, 1);
          const curIdxB = toGrid.items.findIndex((x) => x.uid === itemB.uid);
          toGrid.items.splice(curIdxB, 1);
          toGrid.items.push(itemA);
          fromGrid.items.push(itemB);
          itemA.gx = gxA;
          itemA.gy = gyA;
          itemA.rotated = nextRot;
          itemB.gx = crossFit.gx;
          itemB.gy = crossFit.gy;
          itemB.rotated = crossFit.rotated;
          return {
            ok: true,
            moved: itemA,
            stacked: false,
            swapped: { uid: itemB.uid, itemId: itemB.itemId, gridId: fromGrid.id, gx: itemB.gx, gy: itemB.gy, rotated: itemB.rotated, mode: 'cross_swap' }
          };
        }
      }
    }
  }

  return {
    ok: false,
    code: 'COLLISION',
    outOfBounds: false,
    overlaps: check.overlaps,
    reason: '目标位置被多件物品挡住了，先腾出格子再摆吧'
  };
}

export function rotateGridItem(grid, uid) {
  if (!grid || !Array.isArray(grid.items)) {
    return { ok: false, code: 'INVALID_GRID', reason: '无效的网格容器' };
  }
  const item = grid.items.find((it) => it.uid === uid);
  if (!item) {
    return { ok: false, code: 'ITEM_NOT_FOUND', reason: '找不到要旋转的物品' };
  }
  if (item.baseW === item.baseH) {
    return { ok: true, unchanged: true, nudged: false, item };
  }

  const nextRot = !item.rotated;
  const nw = nextRot ? item.baseH : item.baseW;
  const nh = nextRot ? item.baseW : item.baseH;
  const cols = Math.max(1, Number(grid.cols) || 6);
  const rows = Math.max(1, Number(grid.rows) || 4);

  if (nw <= cols && nh <= rows) {
    const candidates = [];
    for (let cy = 0; cy <= rows - nh; cy++) {
      for (let cx = 0; cx <= cols - nw; cx++) {
        const dist = Math.abs(cx - item.gx) + Math.abs(cy - item.gy);
        candidates.push({ cx, cy, dist });
      }
    }
    candidates.sort((a, b) => a.dist - b.dist || a.cy - b.cy || a.cx - b.cx);
    for (let i = 0; i < candidates.length; i++) {
      const { cx, cy, dist } = candidates[i];
      const chk = canPlaceInGrid(grid, nw, nh, cx, cy, [item.uid]);
      if (chk.ok) {
        item.gx = cx;
        item.gy = cy;
        item.rotated = nextRot;
        return { ok: true, unchanged: false, nudged: dist > 0, item };
      }
    }
  }

  return {
    ok: false,
    code: 'CANNOT_ROTATE',
    reason: '周围空位不够 90° 旋转，先稍微挪一下再试吧'
  };
}

export function autoSortGrid(grid) {
  if (!grid || !Array.isArray(grid.items)) {
    return { ok: false, grid: null, count: 0 };
  }

  // 1) Compact stackable 1x1 items first
  const merged = [];
  for (let i = 0; i < grid.items.length; i++) {
    const src = grid.items[i];
    const meta = getGridItemMeta(src.itemId, src.kind);
    let rem = Math.max(1, Math.floor(Number(src.qty) || 1));
    if (meta.maxStack > 1) {
      for (let j = 0; j < merged.length && rem > 0; j++) {
        if (merged[j].itemId === src.itemId && merged[j].kind === src.kind && merged[j].qty < meta.maxStack) {
          const take = Math.min(rem, meta.maxStack - merged[j].qty);
          merged[j].qty += take;
          rem -= take;
        }
      }
    }
    while (rem > 0) {
      const piece = Math.min(rem, meta.maxStack);
      merged.push({
        uid: rem === src.qty ? src.uid : giNextUid(src.itemId),
        itemId: src.itemId,
        kind: meta.kind,
        gx: 0,
        gy: 0,
        baseW: meta.baseW,
        baseH: meta.baseH,
        rotated: false,
        qty: piece,
        _cat: meta.category
      });
      rem -= piece;
    }
  }

  // 2) Sort by area descending -> longest edge descending -> furniture first -> category -> itemId
  const tryPack = (comparator) => {
    const ordered = merged.slice().sort(comparator);
    const temp = { id: grid.id, cols: grid.cols, rows: grid.rows, items: [] };
    for (let i = 0; i < ordered.length; i++) {
      const it = ordered[i];
      const fit = findFirstFitInGrid(temp, it.baseW, it.baseH, true);
      if (!fit) return null;
      temp.items.push({
        uid: it.uid,
        itemId: it.itemId,
        kind: it.kind,
        gx: fit.gx,
        gy: fit.gy,
        baseW: it.baseW,
        baseH: it.baseH,
        rotated: Boolean(fit.rotated),
        qty: it.qty
      });
    }
    return temp.items;
  };

  const packed =
    tryPack((a, b) =>
      (b.baseW * b.baseH - a.baseW * a.baseH) ||
      (Math.max(b.baseW, b.baseH) - Math.max(a.baseW, a.baseH)) ||
      (a.kind === b.kind ? 0 : (a.kind === 'furniture' ? -1 : 1)) ||
      String(a._cat).localeCompare(String(b._cat)) ||
      String(a.itemId).localeCompare(String(b.itemId))
    ) ||
    tryPack((a, b) =>
      (Math.max(b.baseW, b.baseH) - Math.max(a.baseW, a.baseH)) ||
      (b.baseW * b.baseH - a.baseW * a.baseH) ||
      String(a.itemId).localeCompare(String(b.itemId))
    );

  if (packed) {
    grid.items = packed;
    return { ok: true, grid, count: grid.items.length };
  }
  return { ok: false, grid, count: grid.items.length, reason: '当前空间太满，无法重排' };
}

// ============================================================================
// 5. 容器校验与新旧背包数据结构双向同步 (reconcileAllGrids / syncLegacyMapsFromGrids)
// ============================================================================

export function gridToCountMap(grid, kindFilter = null) {
  const map = {};
  if (!grid || !Array.isArray(grid.items)) return map;
  for (let i = 0; i < grid.items.length; i++) {
    const it = grid.items[i];
    if (!it || !it.itemId) continue;
    if (kindFilter && it.kind !== kindFilter) continue;
    map[it.itemId] = (map[it.itemId] || 0) + Math.max(1, Math.floor(Number(it.qty) || 1));
  }
  return map;
}

export function gridToFlatList(grid, kindFilter = 'item') {
  const list = [];
  if (!grid || !Array.isArray(grid.items)) return list;
  for (let i = 0; i < grid.items.length; i++) {
    const it = grid.items[i];
    if (!it || !it.itemId) continue;
    if (kindFilter && it.kind !== kindFilter) continue;
    const q = Math.max(1, Math.floor(Number(it.qty) || 1));
    for (let k = 0; k < q; k++) list.push(it.itemId);
  }
  return list;
}

export function sanitizeGridContainer(rawGrid, fallbackId, cols, rows) {
  const kind = giResolveContainerKind(fallbackId || (rawGrid && rawGrid.id));
  const spec = GRID_CONTAINER_SPECS[kind] || GRID_CONTAINER_SPECS.storage;
  const clean = createGridContainer(
    (rawGrid && rawGrid.id) || fallbackId || 'storage:island',
    (rawGrid && rawGrid.cols) || cols || spec.cols,
    (rawGrid && rawGrid.rows) || rows || spec.rows,
    []
  );
  const rawItems = (rawGrid && Array.isArray(rawGrid.items)) ? rawGrid.items : [];
  const seenUids = new Set();

  for (let i = 0; i < rawItems.length; i++) {
    const r = rawItems[i];
    if (!r || !r.itemId) continue;
    const accept = canContainerAcceptItem(clean, r.itemId, r.kind);
    if (!accept.ok) continue;
    const meta = accept.meta;
    const rot = Boolean(r.rotated) && meta.baseW !== meta.baseH;
    const w = rot ? meta.baseH : meta.baseW;
    const h = rot ? meta.baseW : meta.baseH;
    const qty = giClampInt(r.qty ?? 1, 1, meta.maxStack);
    const gx = Math.floor(Number(r.gx));
    const gy = Math.floor(Number(r.gy));

    let uid = r.uid && !seenUids.has(String(r.uid)) ? String(r.uid) : giNextUid(meta.id);
    const chk = canPlaceInGrid(clean, w, h, gx, gy);
    if (chk.ok) {
      seenUids.add(uid);
      clean.items.push({
        uid,
        itemId: meta.id,
        kind: meta.kind,
        gx,
        gy,
        baseW: meta.baseW,
        baseH: meta.baseH,
        rotated: rot,
        qty
      });
    } else {
      const fit = findFirstFitInGrid(clean, meta.baseW, meta.baseH, true);
      if (fit) {
        seenUids.add(uid);
        clean.items.push({
          uid,
          itemId: meta.id,
          kind: meta.kind,
          gx: fit.gx,
          gy: fit.gy,
          baseW: meta.baseW,
          baseH: meta.baseH,
          rotated: fit.rotated,
          qty
        });
      }
    }
  }
  return clean;
}

function giReconcileMapIntoGrid(grid, legacyMap, kindFilter, overflowGrid) {
  const curCounts = gridToCountMap(grid, kindFilter);
  const target = (legacyMap && typeof legacyMap === 'object') ? legacyMap : {};
  const allIds = new Set([...Object.keys(curCounts), ...Object.keys(target)]);

  for (const id of allIds) {
    const have = curCounts[id] || 0;
    const want = Math.max(0, Math.floor(Number(target[id]) || 0));
    if (want > have) {
      const diff = want - have;
      const res = addGridItem(grid, id, diff, { kind: kindFilter });
      if (res.remaining > 0 && overflowGrid && overflowGrid !== grid) {
        addGridItem(overflowGrid, id, res.remaining, { kind: kindFilter });
      }
    } else if (want < have) {
      consumeGridItem(grid, id, have - want, { kind: kindFilter });
    }
  }
}

function giArrayToCountMap(arr) {
  const m = {};
  if (!Array.isArray(arr)) return m;
  for (let i = 0; i < arr.length; i++) {
    const id = arr[i];
    if (id) m[id] = (m[id] || 0) + 1;
  }
  return m;
}

export function syncLegacyMapsFromGrids(state) {
  if (!state || typeof state !== 'object') return state;
  if (!state.storageGrid) {
    state.storageGrid = createGridContainer('storage:island', GRID_CONTAINER_SPECS.storage.cols, GRID_CONTAINER_SPECS.storage.rows);
  }
  state.islandInventory = gridToCountMap(state.storageGrid, 'item');
  state.furnitureStorage = gridToCountMap(state.storageGrid, 'furniture');

  const residents = Array.isArray(state.residents) ? state.residents : [];
  for (let i = 0; i < residents.length; i++) {
    const r = residents[i];
    if (!r) continue;
    if (!r.pocketGrid) {
      r.pocketGrid = createGridContainer('pocket:' + r.id, GRID_CONTAINER_SPECS.pocket.cols, GRID_CONTAINER_SPECS.pocket.rows);
    }
    if (!r.satchelGrid) {
      r.satchelGrid = createGridContainer('satchel:' + r.id, GRID_CONTAINER_SPECS.satchel.cols, GRID_CONTAINER_SPECS.satchel.rows);
    }
    r.inventory = gridToCountMap(r.pocketGrid, 'item');
    r.bag = gridToFlatList(r.satchelGrid, 'item');
  }
  return state;
}

export function reconcileAllGrids(state) {
  if (!state || typeof state !== 'object') return state;

  // 1) Ensure & sanitize shared 10x7 island cedar chest (storageGrid)
  const hadStorage = Boolean(state.storageGrid && Array.isArray(state.storageGrid.items));
  state.storageGrid = sanitizeGridContainer(
    state.storageGrid,
    'storage:island',
    GRID_CONTAINER_SPECS.storage.cols,
    GRID_CONTAINER_SPECS.storage.rows
  );
  const hasIslandInv = Boolean(state.islandInventory && typeof state.islandInventory === 'object' && !Array.isArray(state.islandInventory));
  const hasFurnStore = Boolean(state.furnitureStorage && typeof state.furnitureStorage === 'object' && !Array.isArray(state.furnitureStorage));

  if (hasIslandInv) {
    giReconcileMapIntoGrid(state.storageGrid, state.islandInventory, 'item', null);
  } else {
    state.islandInventory = gridToCountMap(state.storageGrid, 'item');
  }
  if (hasFurnStore) {
    giReconcileMapIntoGrid(state.storageGrid, state.furnitureStorage, 'furniture', null);
  } else {
    state.furnitureStorage = gridToCountMap(state.storageGrid, 'furniture');
  }

  // 2) Ensure & sanitize each resident's 6x4 pocketGrid & 4x3 satchelGrid
  const residents = Array.isArray(state.residents) ? state.residents : [];
  for (let i = 0; i < residents.length; i++) {
    const r = residents[i];
    if (!r) continue;
    r.pocketGrid = sanitizeGridContainer(
      r.pocketGrid,
      'pocket:' + r.id,
      GRID_CONTAINER_SPECS.pocket.cols,
      GRID_CONTAINER_SPECS.pocket.rows
    );
    r.satchelGrid = sanitizeGridContainer(
      r.satchelGrid,
      'satchel:' + r.id,
      GRID_CONTAINER_SPECS.satchel.cols,
      GRID_CONTAINER_SPECS.satchel.rows
    );
    const hasResInv = Boolean(r.inventory && typeof r.inventory === 'object' && !Array.isArray(r.inventory));
    const hasResBag = Array.isArray(r.bag);

    // Reconcile direct edits to r.inventory & r.bag into their grids (overflowing full pocket to storageGrid!)
    if (hasResInv) {
      giReconcileMapIntoGrid(r.pocketGrid, r.inventory, 'item', state.storageGrid);
    } else {
      r.inventory = gridToCountMap(r.pocketGrid, 'item');
    }
    if (hasResBag) {
      giReconcileMapIntoGrid(r.satchelGrid, giArrayToCountMap(r.bag), 'item', r.pocketGrid);
    } else {
      r.bag = gridToFlatList(r.satchelGrid, 'item');
    }
  }

  // 3) Mirror authoritative grid state back onto legacy maps so both views stay 100% identical!
  syncLegacyMapsFromGrids(state);
  return state;
}

export function cloneGridContainer(grid) {
  return giCloneGrid(grid);
}
