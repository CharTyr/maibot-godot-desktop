import type { TabletopWorldSnapshot } from "./tabletop_engine";
import { isValidGridPos } from "./harbor_map_bounds";
import { FP_ID_RE, MAX_BLOB_BYTES, SHA256_HEX_RE, normalizeHarborZone, type HarborZone } from "./protocol";

export type Tier = "default" | "assist" | "full";
export type Point = { cx: number; cz: number };
type Size = { w: number; d: number };
export type Frame = Record<string, unknown>;

export interface HomeFootprint {
  zone: string;
  uid: string;
  x: number;
  z: number;
  w: number;
  h: number;
  bw?: number;
  bh?: number;
  rot?: number;
  rotDeg?: number;
}

export interface HomeView {
  rooms: Record<string, Size>;
  blockedTiles: string;
  weatherSeed: number;
  offset: number;
  world: TabletopWorldSnapshot;
  units: Record<string, { zone: string; id: string; price_g: number }>;
  protectedIds: string[];
  surfaces: { zone: string; uid: string; parent: string; locked: boolean }[];
  footprints?: HomeFootprint[];
  doors: Record<string, Point>;
  tables: { zone: string; furn_uid: string; manifest_hash: string }[];
  bulletin: boolean;
  notes: { note_id: string; author_fp: string }[];
}

const NON_FURN_OUTDOOR_KINDS = new Set([
  "tree", "fruit_tree", "cedar_tree", "palm_tree", "stump",
  "flower", "crop", "weed", "rock", "shell", "ground_item", "buried_item", "money_spot",
]);

export function record(v: unknown): v is Frame {
  return v !== null && typeof v === "object" && !Array.isArray(v);
}

export function token(v: unknown): v is string {
  return typeof v === "string" && /^[A-Za-z0-9_.:-]{1,96}$/.test(v);
}

function requireValid(test: unknown): asserts test {
  if (!test) throw new Error("invalid_snapshot");
}

function readBands(index: Frame, count: number, read: (hash: unknown) => Frame): Frame[] {
  requireValid(Array.isArray(index.parts) && index.parts.length >= count && index.parts.length <= 360);
  const bands = Array.from({ length: count }, (): string[] => []);
  for (const hash of index.parts) {
    const part = read(hash);
    requireValid(typeof part.band === "number" && Number.isInteger(part.band));
    const band = bands[part.band];
    requireValid(band && part.seq === band.length && typeof part.data === "string" && part.data.length > 0);
    band.push(atob(part.data));
  }
  return bands.map(parts => {
    const bytes = Uint8Array.from(parts.join(""), c => c.charCodeAt(0));
    const data: unknown = JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(bytes));
    requireValid(record(data));
    return data;
  });
}

function terrainMask(data: Frame): string[] {
  const mask: string[] = [];
  for (const field of ["ground", "height", "path", "chamfer"]) {
    const runs = data[field];
    requireValid(Array.isArray(runs) && runs.length <= 21504);
    let n = 0;
    for (let i = 0; i < runs.length; i += 2) {
      const value = runs[i], len = runs[i + 1];
      requireValid(Number.isInteger(value) && value >= 0 && value < 256 && Number.isInteger(len)
        && len > 0 && n + len <= 10752);
      n += len;
      if (field === "ground") {
        const blocked = [0, 4, 5, 6].includes(value) ? "1" : "0";
        while (mask.length < n) mask.push(blocked);
      }
    }
    requireValid(n === 10752);
  }
  return mask;
}

function readShop(view: HomeView, cabin: unknown): void {
  requireValid(record(cabin) && record(cabin.rooms) && record(cabin.prices) && record(cabin.stock));
  for (const key of ["furniture", "tools", "garden", "crops"]) {
    const items: unknown = cabin.rooms[key];
    if (!Array.isArray(items)) continue;
    for (const id of items) {
      requireValid(token(id));
      const unit = cabin.stock[id], price = cabin.prices[id];
      if (unit === undefined) continue;
      requireValid(token(unit) && !Object.hasOwn(view.units, unit) && typeof price === "number" && Number.isSafeInteger(price));
      view.units[unit] = { zone: key === "furniture" ? "cabin:left" : "cabin:right", id, price_g: price };
    }
  }
}

function checkPatterns(refs: unknown, read: (hash: unknown) => Frame): void {
  requireValid(record(refs));
  const hashes = Object.values(refs);
  requireValid(hashes.length <= 256);
  const seen = new Set<string>();
  for (const hash of new Set(hashes)) {
    const blob = read(hash);
    const group = Object.hasOwn(blob, "patterns") ? blob.patterns : [blob];
    requireValid(Array.isArray(group) && group.length > 0 && group.length <= hashes.length);
    for (const art of group) {
      requireValid(record(art) && typeof art.id === "string" && Object.hasOwn(refs, art.id)
        && refs[art.id] === hash && !seen.has(art.id));
      requireValid((art.kind === "s16" || art.kind === "p32") && typeof art.px === "string"
        && art.px.length === (art.kind === "s16" ? 256 : 1024) && !/[^0-9a-f]/i.test(art.px));
      seen.add(art.id);
    }
  }
  requireValid(seen.size === hashes.length);
}

export function inspectSnapshot(hash: string, load: (hash: string) => string | null): HomeView {
  // The public PUT handler verifies SHA-256 before inserting immutable bytes.
  const encoder = new TextEncoder();
  function read(key: unknown, max = MAX_BLOB_BYTES): Frame {
    requireValid(typeof key === "string" && SHA256_HEX_RE.test(key));
    const body = load(key);
    requireValid(body && encoder.encode(body).length <= max);
    const parsed: unknown = JSON.parse(body);
    requireValid(record(parsed));
    return parsed;
  }
  const root = read(hash, 2047);
  requireValid(root.v === 1 && record(root.home_rooms) && record(root.home_rooms.main)
    && typeof root.cafe_shop === "boolean");
  const rooms: Record<string, Size> = {
    "cabin:main": { w: 16, d: 18 }, "cabin:upstairs": { w: 14, d: 10 },
    "cabin:left": { w: 26, d: 20 }, "cabin:clothes": { w: 26, d: 20 }, "cabin:right": { w: 26, d: 20 },
  };
  if (root.cafe_shop) rooms.cafe_shop = { w: 26, d: 20 };
  for (const [key, size] of Object.entries(root.home_rooms)) {
    const zone = normalizeHarborZone("home:" + key);
    requireValid(zone && record(size) && typeof size.w === "number" && size.w >= 8 && size.w <= 24
      && typeof size.d === "number" && size.d >= 6.5 && size.d <= 17);
    rooms[zone] = { w: size.w, d: size.d };
  }
  const doors: Record<string, Point> = {};
  if (record(root.doors)) {
    for (const key of ["home", "cabin", "cafe_shop"]) {
      const door = root.doors[key];
      if (door === undefined) continue;
      requireValid(record(door) && typeof door.cx === "number" && typeof door.cz === "number"
        && isValidGridPos(door.cx, door.cz));
      doors[key] = { cx: door.cx, cz: door.cz };
    }
  }
  const view: HomeView = {
    rooms, doors, tables: [], surfaces: [], footprints: [], bulletin: false, notes: [], units: {}, blockedTiles: "", protectedIds: [],
    offset: 0, weatherSeed: 0, world: { weather: "clear", time_phase: "day", wind: 0, tide: "mid" },
  };
  let mask: string[] = [];
  let remaining = 1024;
  for (const role of ["terrain_chunk", "outdoor_world_chunk", "interiors_and_shop_chunk", "assets"]) {
    const index = read(root[role]);
    requireValid(Array.isArray(index.parts));
    remaining -= index.parts.length;
    requireValid(remaining >= 0);
    const bands = readBands(index, role === "outdoor_world_chunk" ? 6 : 1, read);
    const data = bands[0]!;
    if (role === "terrain_chunk") mask = terrainMask(data);
    if (role === "outdoor_world_chunk") {
      for (const band of bands) for (const [id, p] of Object.entries(band)) {
        requireValid(record(p) && id === p.id && typeof p.cx === "number" && typeof p.cz === "number"
          && Number.isInteger(p.cx) && Number.isInteger(p.cz) && isValidGridPos(p.cx, p.cz));
        const w = p.w ?? 1, h = p.h ?? 1;
        requireValid(typeof w === "number" && typeof h === "number" && Number.isInteger(w) && Number.isInteger(h)
          && w > 0 && w <= 24 && h > 0 && h <= 24);
        for (let z = p.cz; z < Math.min(96, p.cz + h); z++) {
          for (let x = p.cx; x < Math.min(112, p.cx + w); x++) mask[z * 112 + x] = "1";
        }
        const locked = record(p.meta) && !!(p.meta.locked || p.meta.protected || p.meta.keepsake);
        const parent = record(p.meta) && token(p.meta.host_pid) ? p.meta.host_pid : "";
        const kind = typeof p.kind === "string" ? p.kind : "";
        if (locked) view.protectedIds.push(id);
        if (locked || parent) view.surfaces.push({ zone: "outdoors", uid: id, parent, locked });
        if (locked || parent || !NON_FURN_OUTDOOR_KINDS.has(kind)) {
          const rotDeg = typeof p.rot === "number" && Number.isFinite(p.rot) ? (((Math.round(p.rot) % 360) + 360) % 360) : 0;
          const rotQ = (((Math.round(rotDeg / 90) % 4) + 4) % 4);
          const bw = typeof p.bw === "number" && Number.isInteger(p.bw) && p.bw > 0 && p.bw <= 24 ? p.bw : undefined;
          const bh = typeof p.bh === "number" && Number.isInteger(p.bh) && p.bh > 0 && p.bh <= 24 ? p.bh : undefined;
          view.footprints!.push({
            zone: "outdoors", uid: id, x: p.cx, z: p.cz, w, h, rot: rotQ, rotDeg,
            ...(bw !== undefined && bh !== undefined ? { bw, bh } : {}),
          });
        }
        if (p.item_id === "furn_bulletin_board" || p.def_id === "furn_bulletin_board") view.bulletin = true;
      }
      view.blockedTiles = mask.join("");
    }
    if (role === "assets") {
      checkPatterns(data.patterns, read);
      if (record(data.boxes)) for (const box of Object.values(data.boxes)) {
        requireValid(record(box));
        if (box.license === "play_only") {
          requireValid(!["source_manifest_hash", "sketch_bundle_hashes", "layout_bundle_hashes", "source", "lineage", "private_rules", "editor_notes", "author_draft"]
            .some(field => Object.hasOwn(box, field)));
        }
      }
      if (record(data.blueprints)) {
        const hashes = Object.values(data.blueprints);
        requireValid(hashes.length <= 256);
        for (const value of hashes) read(value, 8192);
      }
      if (record(data.people)) for (const card of Object.values(data.people)) {
        if (record(card) && card.appearance_hash) read(card.appearance_hash);
      }
    }
    if (role !== "interiors_and_shop_chunk") continue;
    if (record(data.home) && record(data.home.rooms)) {
      for (const [id, room] of Object.entries(data.home.rooms)) {
        if (!record(room) || !Array.isArray(room.items)) continue;
        for (const item of room.items) {
          if (!record(item) || !token(item.uid)) continue;
          const locked = record(item.meta) && !!(item.meta.locked || item.meta.protected || item.meta.keepsake);
          const parent = token(item.host_uid) ? item.host_uid
            : (record(item.meta) && token(item.meta.host_uid) ? item.meta.host_uid : "");
          if (locked || parent) view.surfaces.push({zone: "home:" + id, uid: item.uid, parent, locked});
          if (typeof item.x2 === "number" && Number.isInteger(item.x2)
            && typeof item.z2 === "number" && Number.isInteger(item.z2)) {
            const iw = typeof item.w === "number" && Number.isInteger(item.w) && item.w > 0 && item.w <= 24 ? item.w : 1;
            const ih = typeof item.h === "number" && Number.isInteger(item.h) && item.h > 0 && item.h <= 24 ? item.h : 1;
            const bw = typeof item.bw === "number" && Number.isInteger(item.bw) && item.bw > 0 && item.bw <= 24 ? item.bw : undefined;
            const bh = typeof item.bh === "number" && Number.isInteger(item.bh) && item.bh > 0 && item.bh <= 24 ? item.bh : undefined;
            const rotDeg = typeof item.rot === "number" && Number.isFinite(item.rot) ? (((Math.round(item.rot) % 360) + 360) % 360) : 0;
            const rotQ = (((Math.round(rotDeg / 90) % 4) + 4) % 4);
            view.footprints!.push({
              zone: "home:" + id, uid: item.uid, x: item.x2, z: item.z2, w: iw, h: ih, rot: rotQ, rotDeg,
              ...(bw !== undefined && bh !== undefined ? { bw, bh } : {}),
            });
          }
        }
      }
    }
    readShop(view, data.cabin);
    if (typeof data.weather_seed === "number" && Number.isInteger(data.weather_seed)) view.weatherSeed = data.weather_seed;
    if (typeof data.timezone_offset_sec === "number" && Math.abs(data.timezone_offset_sec) <= 86400) {
      view.offset = data.timezone_offset_sec;
    }
    if (record(data.table_world)) {
      const w = data.table_world;
      if (token(w.weather)) view.world.weather = w.weather;
      if (token(w.time_phase)) view.world.time_phase = w.time_phase;
      if (token(w.tide)) view.world.tide = w.tide;
      if (typeof w.wind === "number" && Number.isFinite(w.wind)) view.world.wind = w.wind;
    }
    if (index.tables !== undefined) {
      requireValid(Array.isArray(index.tables));
      for (const t of index.tables) {
        requireValid(record(t) && typeof t.zone === "string" && (t.zone === "outdoors" || Object.hasOwn(rooms, t.zone))
          && token(t.furn_uid) && typeof t.manifest_hash === "string" && SHA256_HEX_RE.test(t.manifest_hash));
        view.tables.push({ zone: t.zone, furn_uid: t.furn_uid, manifest_hash: t.manifest_hash });
      }
    }
    if (index.notes !== undefined) {
      requireValid(Array.isArray(index.notes) && index.notes.length <= 32);
      for (const n of index.notes) {
        requireValid(record(n) && token(n.note_id) && typeof n.author_fp === "string" && FP_ID_RE.test(n.author_fp));
        view.notes.push({ note_id: n.note_id, author_fp: n.author_fp });
      }
    }
  }
  requireValid(encoder.encode(JSON.stringify(view)).length <= 1024 * 1024);
  return view;
}

export function canEnter(view: HomeView, tier: Tier, zone: HarborZone): boolean {
  if (zone === "outdoors") return true;
  return !!view.rooms[zone] && (tier !== "default" || !(zone.startsWith("home:") || zone === "cabin:upstairs"));
}

export function homePosition(view: HomeView, zone: HarborZone, x: number, z: number): boolean {
  if (zone === "outdoors") return isValidGridPos(x, z);
  const size = view.rooms[zone];
  return !!size && Math.abs(x) <= size.w / 2 && Math.abs(z) <= size.d / 2;
}

export function homeSeat(zone: HarborZone, seat: string): boolean {
  if (!seat) return true;
  if (seat.length > 48 || seat.startsWith("stage:")) return false;
  return zone === "outdoors" ? !/^(?:cafe|cafe_shop|home|cabin):/.test(seat)
    : seat.startsWith(zone + ":") && seat.length > zone.length + 1;
}
