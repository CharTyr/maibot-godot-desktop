import {
  type DropItemPayload,
  FP_ID_RE,
  type HarborZone,
  MAX_TABLE_BUNDLE_HASHES,
  SHA256_HEX_RE,
  type TabletopBoxRef,
  normalizeTabletopLicense,
} from "./protocol";

export const GRID_MIN_X = 0;
export const GRID_MAX_X = 111;
export const GRID_MIN_Z = 0;
export const GRID_MAX_Z = 95;

// 1:1 aligned with Godot IsleHarborGen.SPAWN_CELL = Vector2i(56, 73)
export const DEFAULT_HARBOR_SPAWN = { cx: 56, cz: 73 } as const;

export const EARSHOT_RADIUS_TILES = 14.0;
export const EARSHOT_RADIUS_SQ = EARSHOT_RADIUS_TILES * EARSHOT_RADIUS_TILES; // 196.0

// Phase 5 "潮音咖啡馆" indoor zone (26.0m x 20.0m centered at (0, 0), padded validation bounds)
export const CAFE_MIN_X = -14.5;
export const CAFE_MAX_X = 14.5;
export const CAFE_MIN_Z = -11.5;
export const CAFE_MAX_Z = 11.5;
export const DEFAULT_CAFE_SPAWN = { cx: 0.0, cz: 8.6 } as const;
export const CAFE_DOOR_OUTDOOR_POS = { cx: 56.0, cz: 55.2 } as const;
export const CAFE_EARSHOT_RADIUS_M = 7.2;
export const CAFE_EARSHOT_RADIUS_SQ = CAFE_EARSHOT_RADIUS_M * CAFE_EARSHOT_RADIUS_M; // 51.84

export const MAX_DROP_INTERACT_DIST_TILES = 5.0;
export const MAX_DROP_INTERACT_DIST_SQ =
  MAX_DROP_INTERACT_DIST_TILES * MAX_DROP_INTERACT_DIST_TILES; // 25.0

// Supports large furnishings such as camp_cot (5x2)
export const MAX_FURN_FOOTPRINT_DIM = 6;
export const DROP_ITEM_ID_RE = /^[a-z0-9_:-]{1,64}$/;
export const DROP_CATEGORY_RE = /^[a-z0-9_-]{1,32}$/;
export const MAX_DROP_ITEM_QTY = 99;
// Phase 6 New Year group photo stage: left/right wings (w|e) x 3 tiers (0..2) x 8 slots (0..7) = 48 seats
export const STAGE_SEAT_UID_RE = /^stage:[we]:[0-2]:[0-7]$/;

export interface HarborNoPlaceZone {
  readonly name: string;
  readonly min_x: number;
  readonly max_x: number;
  readonly min_z: number;
  readonly max_z: number;
  readonly reason: string;
}

/**
 * Harbor no-place zones (inclusive tile bounds on the 112x96 Harbor map),
 * 1:1 aligned with Godot IsleHarborGen.NO_PLACE_RECTS + ramp & outer ridge margins.
 */
export const HARBOR_NO_PLACE_ZONES: readonly HarborNoPlaceZone[] = [
  {
    name: "pier_berths",
    min_x: 48,
    max_x: 64,
    min_z: 74,
    max_z: 82,
    reason: "pier_berth",
  },
  {
    name: "arrival_promenade",
    min_x: 53,
    max_x: 59,
    min_z: 65,
    max_z: 74,
    reason: "pier_concourse",
  },
  {
    name: "plaza_ns_artery",
    min_x: 54,
    max_x: 58,
    min_z: 56,
    max_z: 64,
    reason: "main_road",
  },
  {
    name: "plaza_ew_artery",
    min_x: 51,
    max_x: 61,
    min_z: 59,
    max_z: 62,
    reason: "main_road",
  },
  {
    name: "arterial_west",
    min_x: 37,
    max_x: 50,
    min_z: 59,
    max_z: 62,
    reason: "main_road",
  },
  {
    name: "arterial_east",
    min_x: 62,
    max_x: 72,
    min_z: 59,
    max_z: 62,
    reason: "main_road",
  },
  {
    name: "arterial_nw_bridge",
    min_x: 45,
    max_x: 49,
    min_z: 40,
    max_z: 57,
    reason: "bridge_artery",
  },
  {
    name: "arterial_ne_bridge",
    min_x: 63,
    max_x: 68,
    min_z: 38,
    max_z: 57,
    reason: "bridge_artery",
  },
  {
    name: "ne_stone_ramp",
    min_x: 66,
    max_x: 68,
    min_z: 37,
    max_z: 40,
    reason: "ramp",
  },
  {
    name: "north_ridge_margin",
    min_x: 0,
    max_x: 111,
    min_z: 0,
    max_z: 6,
    reason: "cliff_margin",
  },
  {
    name: "west_ridge_margin",
    min_x: 0,
    max_x: 6,
    min_z: 0,
    max_z: 95,
    reason: "edge_margin",
  },
  // Phase 5 architectural footprints (1:1 aligned with Godot IsleHarborGen.NO_PLACE_RECTS)
  {
    name: "harbor_cafe_plaza",
    min_x: 51,
    max_x: 61,
    min_z: 48,
    max_z: 55,
    reason: "building",
  },
  {
    name: "harbor_port_arch",
    min_x: 51,
    max_x: 61,
    min_z: 67,
    max_z: 71,
    reason: "building",
  },
  {
    name: "harbor_hill_pavilion",
    min_x: 68,
    max_x: 73,
    min_z: 28,
    max_z: 33,
    reason: "building",
  },
  {
    name: "harbor_grand_lighthouse",
    min_x: 75,
    max_x: 78,
    min_z: 55,
    max_z: 58,
    reason: "building",
  },
  // Phase 6 New Year group photo stage (1:1 aligned with Godot IsleHarborGen.NO_PLACE_RECTS)
  {
    name: "harbor_photo_stage",
    min_x: 50,
    max_x: 62,
    min_z: 55,
    max_z: 58,
    reason: "photo_stage",
  },
];

/**
 * Deterministic eastern tidal coastline X coordinate, matching IsleHarborGen._east_coast_x(cz).
 */
export function harborEastCoastX(cz: number): number {
  if (cz <= 8) {
    const t = Math.max(0, Math.min(1, cz / 8.0));
    return Math.round(86 + (84 - 86) * t);
  }
  const headland = Math.exp(-Math.pow((cz - 58.0) / 7.5, 2)) * 3.8;
  const seCove = -Math.exp(-Math.pow((cz - 69.0) / 5.5, 2)) * 2.4;
  const neBay = -Math.exp(-Math.pow((cz - 22.0) / 8.0, 2)) * 2.5;
  const wave = Math.sin(cz * 0.14 + 0.5) * 1.4;
  return Math.max(76, Math.min(87, Math.round(81.5 + headland + seCove + neBay + wave)));
}

/**
 * Deterministic southern tidal coastline Z coordinate, matching IsleHarborGen._south_coast_z(cx).
 */
export function harborSouthCoastZ(cx: number): number {
  if (cx <= 8) {
    const t = Math.max(0, Math.min(1, cx / 8.0));
    return Math.round(76 + (75 - 76) * t);
  }
  const rawZ =
    74.5 +
    Math.sin(cx * 0.13 + 0.8) * 1.3 -
    Math.exp(-Math.pow((cx - 38.0) / 9.0, 2)) * 1.2 +
    Math.exp(-Math.pow((cx - 73.0) / 7.5, 2)) * 1.2;
  const pierBlend = Math.exp(-Math.pow((cx - 56.0) / 7.5, 2));
  const lerped = rawZ + (75.0 - rawZ) * (pierBlend * 0.92);
  return Math.max(71, Math.min(77, Math.round(lerped)));
}

/**
 * Returns true when (gx, gz) lies on the east/south ocean bay water surface.
 */
export function isHarborOceanTile(gx: number, gz: number): boolean {
  const ex = harborEastCoastX(gz);
  const sz = harborSouthCoastZ(gx);
  const seDx = Math.max(0, gx - (ex - 7));
  const seDz = Math.max(0, gz - (sz - 7));
  return (
    gx >= ex ||
    gz >= sz ||
    (seDx * seDx + seDz * seDz > 62.0 && gx > ex - 7 && gz > sz - 7)
  );
}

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

export function isValidCafePos(x: number, z: number): boolean {
  return (
    Number.isFinite(x) &&
    Number.isFinite(z) &&
    x >= CAFE_MIN_X &&
    x <= CAFE_MAX_X &&
    z >= CAFE_MIN_Z &&
    z <= CAFE_MAX_Z
  );
}

export function isValidZonePos(zone: HarborZone, x: number, z: number): boolean {
  return zone === "cafe" ? isValidCafePos(x, z) : isValidGridPos(x, z);
}

export function isValidSeatForZone(zone: HarborZone, seatUid: string): boolean {
  if (seatUid === "") {
    return true;
  }
  if (seatUid.length > 48) {
    return false;
  }
  if (zone === "cafe") {
    return seatUid.startsWith("cafe:") && seatUid.length > "cafe:".length;
  }
  if (seatUid.startsWith("cafe:")) {
    return false;
  }
  if (seatUid.startsWith("stage:")) {
    return STAGE_SEAT_UID_RE.test(seatUid);
  }
  return true;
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

const OCEAN_BAY_ZONE: HarborNoPlaceZone = {
  name: "ocean_bay",
  min_x: 0,
  max_x: 111,
  min_z: 0,
  max_z: 95,
  reason: "ocean_bay",
};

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
  if (isHarborOceanTile(gx, gz)) {
    return OCEAN_BAY_ZONE;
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
  "tailor_kit",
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

export const TABLETOP_BOX_ID_RE = /^[A-Za-z0-9_.:-]{1,64}$/;

export type SanitizeTabletopBoxRefResult =
  | { ok: true; value: TabletopBoxRef }
  | { ok: false; code: "invalid_tabletop_box_ref" };

function parseHashArrayStrict(raw: unknown): string[] | null {
  if (raw === undefined) {
    return [];
  }
  if (!Array.isArray(raw) || raw.length > MAX_TABLE_BUNDLE_HASHES) {
    return null;
  }
  const out: string[] = [];
  for (const item of raw) {
    if (typeof item !== "string" || !SHA256_HEX_RE.test(item)) {
      return null;
    }
    out.push(item);
  }
  return out;
}

/**
 * Strictly validates and reconstructs a whitelisted tabletop_box_ref payload
 * for Harbor gift drops, blocking oversized/invalid hashes, forged prices, and bad licenses.
 */
export function sanitizeTabletopBoxRef(raw: unknown): SanitizeTabletopBoxRefResult {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) {
    return { ok: false, code: "invalid_tabletop_box_ref" };
  }
  const rec = raw as Record<string, unknown>;

  if (typeof rec.box_id !== "string" || !TABLETOP_BOX_ID_RE.test(rec.box_id)) {
    return { ok: false, code: "invalid_tabletop_box_ref" };
  }
  if (typeof rec.box_version_hash !== "string" || !SHA256_HEX_RE.test(rec.box_version_hash)) {
    return { ok: false, code: "invalid_tabletop_box_ref" };
  }
  if (typeof rec.manifest_hash !== "string" || !SHA256_HEX_RE.test(rec.manifest_hash)) {
    return { ok: false, code: "invalid_tabletop_box_ref" };
  }

  const sketchHashes = parseHashArrayStrict(rec.sketch_bundle_hashes);
  const layoutHashes = parseHashArrayStrict(rec.layout_bundle_hashes);
  if (!sketchHashes || !layoutHashes) {
    return { ok: false, code: "invalid_tabletop_box_ref" };
  }

  if (typeof rec.title !== "string") {
    return { ok: false, code: "invalid_tabletop_box_ref" };
  }
  const title = rec.title.replace(/[\x00-\x1f\x7f]/g, " ").trim().slice(0, 48);
  if (title.length === 0) {
    return { ok: false, code: "invalid_tabletop_box_ref" };
  }

  const license = normalizeTabletopLicense(rec.license);
  if (!license) {
    return { ok: false, code: "invalid_tabletop_box_ref" };
  }

  if (typeof rec.original_author_fp !== "string" || !FP_ID_RE.test(rec.original_author_fp)) {
    return { ok: false, code: "invalid_tabletop_box_ref" };
  }

  if (typeof rec.original_author_name !== "string") {
    return { ok: false, code: "invalid_tabletop_box_ref" };
  }
  const authorName = rec.original_author_name.replace(/[\x00-\x1f\x7f]/g, " ").trim().slice(0, 32);
  if (authorName.length === 0) {
    return { ok: false, code: "invalid_tabletop_box_ref" };
  }

  let appearanceBpHash = "";
  if (rec.appearance_bp_hash !== undefined && rec.appearance_bp_hash !== "") {
    if (typeof rec.appearance_bp_hash !== "string" || !SHA256_HEX_RE.test(rec.appearance_bp_hash)) {
      return { ok: false, code: "invalid_tabletop_box_ref" };
    }
    appearanceBpHash = rec.appearance_bp_hash;
  }

  let sourceManifestHash: string | undefined;
  if (rec.source_manifest_hash !== undefined && rec.source_manifest_hash !== "") {
    if (
      typeof rec.source_manifest_hash !== "string" ||
      !SHA256_HEX_RE.test(rec.source_manifest_hash)
    ) {
      return { ok: false, code: "invalid_tabletop_box_ref" };
    }
    sourceManifestHash = rec.source_manifest_hash;
  }

  return {
    ok: true,
    value: {
      box_id: rec.box_id,
      box_version_hash: rec.box_version_hash,
      manifest_hash: rec.manifest_hash,
      ...(sourceManifestHash !== undefined ? { source_manifest_hash: sourceManifestHash } : {}),
      sketch_bundle_hashes: sketchHashes,
      layout_bundle_hashes: layoutHashes,
      title,
      license,
      original_author_fp: rec.original_author_fp,
      original_author_name: authorName,
      appearance_bp_hash: appearanceBpHash,
    },
  };
}

export function sanitizeDropMeta(rawMeta: unknown): Record<string, unknown> {
  if (!rawMeta || typeof rawMeta !== "object" || Array.isArray(rawMeta)) {
    return {};
  }
  const src = rawMeta as Record<string, unknown>;
  const out: Record<string, unknown> = {};
  let count = 0;

  for (const [k, v] of Object.entries(src)) {
    if (count >= 24) {
      break;
    }
    if (k.length === 0 || k.length > 48 || /[\x00-\x1f\x7f]/.test(k) || isForbiddenMetaKey(k)) {
      continue;
    }
    if (k === "tabletop_box_ref") {
      const boxRef = sanitizeTabletopBoxRef(v);
      if (boxRef.ok) {
        out.tabletop_box_ref = boxRef.value;
        count++;
      }
      continue;
    }
    const cleaned = sanitizeMetaValue(v, 1);
    if (cleaned !== undefined) {
      out[k] = cleaned;
      count++;
    }
  }
  return out;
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
    const rawMetaObj = rec.meta as Record<string, unknown>;
    if (
      Object.prototype.hasOwnProperty.call(rawMetaObj, "tabletop_box_ref") &&
      rawMetaObj.tabletop_box_ref !== undefined
    ) {
      const boxRef = sanitizeTabletopBoxRef(rawMetaObj.tabletop_box_ref);
      if (!boxRef.ok) {
        return { ok: false, code: "invalid_item_meta" };
      }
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

export function roundHarborCoord(v: number): number {
  return Math.round(v * 100) / 100 || 0;
}

export function checkDropTileAllowed(
  gx: number,
  gz: number,
  zones: readonly HarborNoPlaceZone[] = HARBOR_NO_PLACE_ZONES,
): { ok: true } | { ok: false; code: "invalid_coords" | "no_place_zone"; zone?: string } {
  if (!isValidGridPos(gx, gz)) {
    return { ok: false, code: "invalid_coords" };
  }
  const rGx = roundHarborCoord(gx);
  const rGz = roundHarborCoord(gz);
  if (!isValidGridPos(rGx, rGz)) {
    return { ok: false, code: "invalid_coords" };
  }
  const blocked = findBlockingNoPlaceZone(Math.floor(rGx), Math.floor(rGz), zones);
  if (blocked) {
    return { ok: false, code: "no_place_zone", zone: blocked.name };
  }
  return { ok: true };
}
