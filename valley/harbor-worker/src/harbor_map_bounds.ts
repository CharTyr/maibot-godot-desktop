import type { DropItemPayload } from "./protocol";

export const GRID_MIN_X = 0;
export const GRID_MAX_X = 111;
export const GRID_MIN_Z = 0;
export const GRID_MAX_Z = 95;

export const DEFAULT_HARBOR_SPAWN = { cx: 56, cz: 70 } as const;

export const EARSHOT_RADIUS_TILES = 14.0;
export const EARSHOT_RADIUS_SQ = EARSHOT_RADIUS_TILES * EARSHOT_RADIUS_TILES; // 196.0

export const MAX_FURN_FOOTPRINT_DIM = 4;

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
]);

export function isBannedDropItemId(itemId: string): boolean {
  if (typeof itemId !== "string") {
    return true;
  }
  const norm = itemId.trim().toLowerCase();
  if (norm.length === 0 || norm.length > 64) {
    return true;
  }
  if (BANNED_DROP_EXACT_IDS.has(norm)) {
    return true;
  }
  if (norm.startsWith("bell_") || norm.startsWith("bells_")) {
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
  if (typeof item.category === "string" && BANNED_DROP_CATEGORIES.has(item.category.trim().toLowerCase())) {
    return true;
  }
  return false;
}
