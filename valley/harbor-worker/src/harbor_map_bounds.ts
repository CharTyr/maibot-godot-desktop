import type { DropItemPayload } from "./protocol";

export const GRID_MIN_X = 0;
export const GRID_MAX_X = 111;
export const GRID_MIN_Z = 0;
export const GRID_MAX_Z = 95;

export const DEFAULT_HARBOR_SPAWN = { cx: 56, cz: 70 } as const;

export const EARSHOT_RADIUS_TILES = 14.0;
export const EARSHOT_RADIUS_SQ = EARSHOT_RADIUS_TILES * EARSHOT_RADIUS_TILES; // 196.0

export const MAX_DROP_INTERACT_DIST_TILES = 5.0;
export const MAX_DROP_INTERACT_DIST_SQ =
  MAX_DROP_INTERACT_DIST_TILES * MAX_DROP_INTERACT_DIST_TILES; // 25.0

export const MAX_FURN_FOOTPRINT_DIM = 4;
export const DROP_ITEM_ID_RE = /^[a-z0-9_:-]{1,64}$/;
export const DROP_CATEGORY_RE = /^[a-z0-9_-]{1,32}$/;
export const MAX_DROP_ITEM_QTY = 99;

export interface HarborNoPlaceZone {
  readonly name: string;
  readonly min_x: number;
  readonly max_x: number;
  readonly min_z: number;
  readonly max_z: number;
  readonly reason: string;
}

/**
 * Harbor no-place zones (inclusive tile bounds on the 112x96 Harbor map).
 * Protects twin pier berths, disembark concourse, main plaza arterial roads,
 * and coastal/mountain edges from door-blocking or out-of-bounds placement.
 */
export const HARBOR_NO_PLACE_ZONES: readonly HarborNoPlaceZone[] = [
  {
    name: "west_pier_berth",
    min_x: 44,
    max_x: 52,
    min_z: 78,
    max_z: 95,
    reason: "pier_berth",
  },
  {
    name: "east_pier_berth",
    min_x: 59,
    max_x: 67,
    min_z: 78,
    max_z: 95,
    reason: "pier_berth",
  },
  {
    name: "pier_concourse",
    min_x: 42,
    max_x: 69,
    min_z: 74,
    max_z: 81,
    reason: "pier_concourse",
  },
  {
    name: "main_plaza_arterial_ns",
    min_x: 53,
    max_x: 58,
    min_z: 46,
    max_z: 77,
    reason: "main_road",
  },
  {
    name: "main_plaza_arterial_ew",
    min_x: 34,
    max_x: 77,
    min_z: 58,
    max_z: 63,
    reason: "main_road",
  },
  {
    name: "south_sea_margin",
    min_x: 0,
    max_x: 111,
    min_z: 88,
    max_z: 95,
    reason: "coast_margin",
  },
  {
    name: "north_cliff_margin",
    min_x: 0,
    max_x: 111,
    min_z: 0,
    max_z: 5,
    reason: "cliff_margin",
  },
  {
    name: "west_border_margin",
    min_x: 0,
    max_x: 5,
    min_z: 0,
    max_z: 95,
    reason: "edge_margin",
  },
  {
    name: "east_border_margin",
    min_x: 106,
    max_x: 111,
    min_z: 0,
    max_z: 95,
    reason: "edge_margin",
  },
];

export function isValidGridPos(cx: number, cz: number): boolean {
  return (
    Number.isFinite(cx) &&
    Number.isFinite(cz) &&
    cx >= GRID_MIN_X &&
    cx <= GRID_MAX_X &&
    cz >= GRID_MIN_Z &&
    cz <= GRID_MAX_Z
  );
}

export function isValidFishCastPos(wx: number, wz: number): boolean {
  return (
    Number.isFinite(wx) &&
    Number.isFinite(wz) &&
    wx >= GRID_MIN_X - 20 &&
    wx <= GRID_MAX_X + 20 &&
    wz >= GRID_MIN_Z - 20 &&
    wz <= GRID_MAX_Z + 20
  );
}

export function getFootprintTiles(
  gx: number,
  gz: number,
  fp_w: number,
  fp_d: number,
  rot: number,
): Array<{ gx: number; gz: number }> {
  const normRot = ((rot % 4) + 4) % 4;
  const effW = normRot % 2 === 1 ? fp_d : fp_w;
  const effD = normRot % 2 === 1 ? fp_w : fp_d;
  const tiles: Array<{ gx: number; gz: number }> = [];
  for (let dz = 0; dz < effD; dz++) {
    for (let dx = 0; dx < effW; dx++) {
      tiles.push({ gx: gx + dx, gz: gz + dz });
    }
  }
  return tiles;
}

export function findBlockingNoPlaceZone(
  gx: number,
  gz: number,
  zones: readonly HarborNoPlaceZone[] = HARBOR_NO_PLACE_ZONES,
): HarborNoPlaceZone | null {
  for (const zone of zones) {
    if (gx >= zone.min_x && gx <= zone.max_x && gz >= zone.min_z && gz <= zone.max_z) {
      return zone;
    }
  }
  return null;
}

export type PlacementBoundsCheck =
  | { ok: true; tiles: Array<{ gx: number; gz: number }> }
  | { ok: false; code: "out_of_bounds" | "no_place_zone"; zone?: string };

export function checkFurniturePlacementBounds(
  gx: number,
  gz: number,
  fp_w: number,
  fp_d: number,
  rot: number,
  zones: readonly HarborNoPlaceZone[] = HARBOR_NO_PLACE_ZONES,
): PlacementBoundsCheck {
  if (
    !Number.isInteger(gx) ||
    !Number.isInteger(gz) ||
    !Number.isInteger(fp_w) ||
    !Number.isInteger(fp_d) ||
    !Number.isInteger(rot) ||
    fp_w < 1 ||
    fp_w > MAX_FURN_FOOTPRINT_DIM ||
    fp_d < 1 ||
    fp_d > MAX_FURN_FOOTPRINT_DIM
  ) {
    return { ok: false, code: "out_of_bounds" };
  }

  const tiles = getFootprintTiles(gx, gz, fp_w, fp_d, rot);
  for (const tile of tiles) {
    if (!isValidGridPos(tile.gx, tile.gz)) {
      return { ok: false, code: "out_of_bounds" };
    }
    const blocked = findBlockingNoPlaceZone(tile.gx, tile.gz, zones);
    if (blocked) {
      return { ok: false, code: "no_place_zone", zone: blocked.name };
    }
  }
  return { ok: true, tiles };
}

export const BANNED_DROP_EXACT_IDS: ReadonlySet<string> = new Set([
  "bell_bag",
  "bells_bag",
  "bell_voucher",
  "coins_voucher",
  "nook_miles_ticket",
  "harbor_pass",
  "camp_tent_kit",
  "partner_cabin_kit",
]);

export const BANNED_DROP_CATEGORIES: ReadonlySet<string> = new Set([
  "bell_bag",
  "bells_bag",
  "currency",
  "voucher",
  "pass",
  "ticket",
  "kit",
]);

const FORBIDDEN_META_KEYS = new Set([
  "sell_price",
  "bells_value",
  "sell_price_override",
  "harbor_gift",
  "__proto__",
  "constructor",
  "prototype",
]);

function isForbiddenMetaKey(key: string): boolean {
  const lower = key.toLowerCase();
  return FORBIDDEN_META_KEYS.has(lower) || lower.startsWith("gift_from_");
}

function sanitizeMetaValue(value: unknown, depth: number): unknown {
  if (value === null || typeof value === "boolean") {
    return value;
  }
  if (typeof value === "number") {
    return Number.isFinite(value) ? value : undefined;
  }
  if (typeof value === "string") {
    return value.replace(/[\x00-\x1f\x7f]/g, "").slice(0, 128);
  }
  if (depth >= 3) {
    return undefined;
  }
  if (Array.isArray(value)) {
    const out: unknown[] = [];
    const cap = Math.min(value.length, 16);
    for (let i = 0; i < cap; i++) {
      const cleaned = sanitizeMetaValue(value[i], depth + 1);
      if (cleaned !== undefined) {
        out.push(cleaned);
      }
    }
    return out;
  }
  if (typeof value === "object") {
    const out: Record<string, unknown> = {};
    let count = 0;
    for (const [k, v] of Object.entries(value as Record<string, unknown>)) {
      if (count >= 24) {
        break;
      }
      if (k.length === 0 || k.length > 48 || /[\x00-\x1f\x7f]/.test(k) || isForbiddenMetaKey(k)) {
        continue;
      }
      const cleaned = sanitizeMetaValue(v, depth + 1);
      if (cleaned !== undefined) {
        out[k] = cleaned;
        count++;
      }
    }
    return out;
  }
  return undefined;
}

export function sanitizeDropMeta(rawMeta: unknown): Record<string, unknown> {
  if (!rawMeta || typeof rawMeta !== "object" || Array.isArray(rawMeta)) {
    return {};
  }
  const cleaned = sanitizeMetaValue(rawMeta, 0);
  if (cleaned && typeof cleaned === "object" && !Array.isArray(cleaned)) {
    return cleaned as Record<string, unknown>;
  }
  return {};
}

/**
 * Checks whether a raw item ID is invalid or banned.
 * Never strips control characters or whitespace before validating syntax,
 * preventing smuggling such as "\x00bells_bag".
 */
export function isBannedDropItemId(itemId: string): boolean {
  if (typeof itemId !== "string") {
    return true;
  }
  const lower = itemId.toLowerCase();
  if (!DROP_ITEM_ID_RE.test(lower)) {
    return true;
  }
  if (BANNED_DROP_EXACT_IDS.has(lower)) {
    return true;
  }
  if (lower.startsWith("bell_") || lower.startsWith("bells_")) {
    return true;
  }
  return false;
}

export function isBannedDropItem(item: DropItemPayload): boolean {
  if (!item || typeof item !== "object" || Array.isArray(item)) {
    return true;
  }
  if (isBannedDropItemId(item.id)) {
    return true;
  }
  if (typeof item.category === "string") {
    const lowerCat = item.category.toLowerCase();
    if (!DROP_CATEGORY_RE.test(lowerCat) || BANNED_DROP_CATEGORIES.has(lowerCat)) {
      return true;
    }
  }
  return false;
}

export type SanitizeDropItemResult =
  | { ok: true; item: DropItemPayload }
  | {
      ok: false;
      code:
        | "invalid_item"
        | "banned_drop_item"
        | "invalid_item_qty"
        | "invalid_bp_hash"
        | "invalid_item_meta";
      item_id?: string;
    };

const SHA256_LOWER_RE = /^[0-9a-f]{64}$/;

/**
 * Strictly validates and constructs a whitelisted DropItemPayload.
 * Drops any attacker-forged top-level fields (sell_price, bells_value, sell_price_override, etc.)
 * and strips forbidden keys from meta.
 */
export function sanitizeDropItemPayload(raw: unknown): SanitizeDropItemResult {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) {
    return { ok: false, code: "invalid_item" };
  }
  const rec = raw as Record<string, unknown>;
  if (typeof rec.id !== "string") {
    return { ok: false, code: "invalid_item" };
  }

  // Strictly match BEFORE lowercasing/banned check — never strip control chars!
  const rawLowerId = rec.id.toLowerCase();
  if (!DROP_ITEM_ID_RE.test(rawLowerId)) {
    return { ok: false, code: "invalid_item" };
  }
  if (isBannedDropItemId(rawLowerId)) {
    return { ok: false, code: "banned_drop_item", item_id: rawLowerId };
  }

  let qty = 1;
  if (rec.qty !== undefined) {
    if (
      typeof rec.qty !== "number" ||
      !Number.isInteger(rec.qty) ||
      rec.qty < 1 ||
      rec.qty > MAX_DROP_ITEM_QTY
    ) {
      return { ok: false, code: "invalid_item_qty" };
    }
    qty = rec.qty;
  }

  let category: string | undefined;
  if (rec.category !== undefined && rec.category !== "") {
    if (typeof rec.category !== "string") {
      return { ok: false, code: "invalid_item" };
    }
    const lowerCat = rec.category.toLowerCase();
    if (!DROP_CATEGORY_RE.test(lowerCat)) {
      return { ok: false, code: "invalid_item" };
    }
    if (BANNED_DROP_CATEGORIES.has(lowerCat)) {
      return { ok: false, code: "banned_drop_item", item_id: rawLowerId };
    }
    category = lowerCat;
  }

  let bpHash: string | undefined;
  if (rec.bp_hash !== undefined && rec.bp_hash !== "") {
    if (typeof rec.bp_hash !== "string" || !SHA256_LOWER_RE.test(rec.bp_hash)) {
      return { ok: false, code: "invalid_bp_hash" };
    }
    bpHash = rec.bp_hash;
  }

  let name: string | undefined;
  if (rec.name !== undefined && rec.name !== "") {
    if (typeof rec.name !== "string") {
      return { ok: false, code: "invalid_item" };
    }
    const cleanName = rec.name.replace(/[\x00-\x1f\x7f]/g, " ").trim().slice(0, 48);
    if (cleanName.length > 0) {
      name = cleanName;
    }
  }

  let variant: string | undefined;
  if (rec.variant !== undefined && rec.variant !== "") {
    if (typeof rec.variant !== "string") {
      return { ok: false, code: "invalid_item" };
    }
    const cleanVar = rec.variant.replace(/[\x00-\x1f\x7f]/g, "").trim().slice(0, 32);
    if (cleanVar.length > 0) {
      variant = cleanVar;
    }
  }

  let meta: Record<string, unknown> | undefined;
  if (rec.meta !== undefined) {
    if (!rec.meta || typeof rec.meta !== "object" || Array.isArray(rec.meta)) {
      return { ok: false, code: "invalid_item_meta" };
    }
    const cleanedMeta = sanitizeDropMeta(rec.meta);
    if (Object.keys(cleanedMeta).length > 0) {
      meta = cleanedMeta;
    }
  }

  const sanitized: DropItemPayload = {
    id: rawLowerId,
    qty,
    ...(name !== undefined ? { name } : {}),
    ...(category !== undefined ? { category } : {}),
    ...(bpHash !== undefined ? { bp_hash: bpHash } : {}),
    ...(variant !== undefined ? { variant } : {}),
    ...(meta !== undefined ? { meta } : {}),
  };

  return { ok: true, item: sanitized };
}

export function isWithinDropInteractDistance(
  ax: number,
  az: number,
  bx: number,
  bz: number,
): boolean {
  const dx = ax - bx;
  const dz = az - bz;
  return dx * dx + dz * dz <= MAX_DROP_INTERACT_DIST_SQ + 1e-6;
}

export function checkDropTileAllowed(
  gx: number,
  gz: number,
  zones: readonly HarborNoPlaceZone[] = HARBOR_NO_PLACE_ZONES,
): { ok: true } | { ok: false; code: "invalid_coords" | "no_place_zone"; zone?: string } {
  if (!isValidGridPos(gx, gz)) {
    return { ok: false, code: "invalid_coords" };
  }
  const blocked = findBlockingNoPlaceZone(Math.floor(gx), Math.floor(gz), zones);
  if (blocked) {
    return { ok: false, code: "no_place_zone", zone: blocked.name };
  }
  return { ok: true };
}
