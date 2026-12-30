import { FP_ID_RE, HOME_CAP, jsonResponse, type ParsedRoomMeta, type WsAttachment } from "./protocol";
import { isBannedDropItemId } from "./harbor_map_bounds";
import { homePosition, record, token, type HomeView, type Tier, type Frame } from "./home_snapshot";

type HomeData = {
  host_fp: string;
  snapshot_manifest_hash: string;
  view: HomeView;
  guest_tiers: Record<string, Tier>;
  blocked: string[];
  kicked: string[];
  npc: Frame | null;
  expires: number;
  closed: boolean;
};

const OUTDOOR = new Set(["water", "toggle", "bulletin_post", "bulletin_delete"]);
const ASSIST = new Set(["shake_tree", "harvest", "chop_wood", "hit_rock"]);
const DECOR = new Set(["place", "move", "rotate", "stow"]);
const REQUIRED_PROPS = new Map<string, string[]>([
  ["water", ["watering_can_flimsy", "watering_can", "watering_can_golden"]],
  ["hit_rock", ["shovel_flimsy", "shovel", "shovel_golden"]],
  ["chop_wood", ["camp_axe_flimsy", "camp_axe_stone", "camp_axe_iron", "camp_axe_golden"]],
]);

function allowed(op: string, zone: string, tier: Tier): boolean {
  if (DECOR.has(op)) return tier === "full" && (zone === "outdoors" || zone.startsWith("home:"));
  if (zone !== "outdoors") return false;
  return OUTDOOR.has(op) || (tier !== "default" && ASSIST.has(op)) || (tier === "full" && op === "move_flower");
}

function cleanArgs(op: string, raw: Frame, att: WsAttachment, data: HomeData, now: number): Frame | null {
  if (raw.zone !== undefined && raw.zone !== att.zn) return null;
  if (op === "bulletin_post" || op === "bulletin_delete") {
    if (!data.view.bulletin) return null;
    if (op === "bulletin_delete") {
      const note = data.view.notes.find(n => n.note_id === raw.note_id);
      if (!note || (att.fp !== data.host_fp && att.fp !== note.author_fp)) return null;
      return { note_id: note.note_id };
    }
    const text = typeof raw.text === "string" ? raw.text.replace(/[\p{Cc}\p{Cf}]/gu, "").trim() : "";
    if (!text || Array.from(text).length > 120) return null;
    return { text, note: { note_id: crypto.randomUUID(), author_fp: att.fp, author_name: att.nm,
      author_home: att.hm, utc_ms: now, text } };
  }
  const normPid = typeof raw.pid === "string" ? raw.pid : (Number.isSafeInteger(raw.pid) ? String(raw.pid) : "");
  if (att.zn === "outdoors" && normPid && data.view.protectedIds.includes(normPid)) return null;
  const args: Frame = {};
  if (raw.cx !== undefined || raw.cz !== undefined) {
    if (typeof raw.cx !== "number" || typeof raw.cz !== "number"
      || !homePosition(data.view, att.zn, raw.cx, raw.cz)) return null;
    args.cx = raw.cx;
    args.cz = raw.cz;
  }
  for (const key of ["pid", "item_id"]) {
    if (raw[key] === undefined || (key === "pid" && raw[key] === "" && op === "place")) continue;
    if (!token(raw[key]) && !(key === "pid" && Number.isSafeInteger(raw.pid))) return null;
    args[key] = raw[key];
  }
  if (raw.rot !== undefined) {
    if (![0, 1, 2, 3].includes(Number(raw.rot)) || typeof raw.rot !== "number") return null;
    args.rot = raw.rot;
  }
  for (const dimKey of ["w", "h"] as const) {
    if (raw[dimKey] !== undefined) {
      if (typeof raw[dimKey] !== "number" || !Number.isInteger(raw[dimKey]) || raw[dimKey] < 1 || raw[dimKey] > 24) return null;
      args[dimKey] = raw[dimKey];
    }
  }
  return args;
}

function requestKey(msg: Frame): string | null {
  const shop = msg.t === "shop_buy_req" || msg.t === "shop_buy_ack" ||
    (msg.t === "home_receipt_ack" && msg.tx_id !== undefined);
  const id = shop ? msg.tx_id : msg.req_id;
  return token(id) ? (shop ? "buy:" : "op:") + id : null;
}

type Decision = { reply: Frame } | { forward: Frame };

// Only the authenticated host commits to the island save. A sent but unanswered
// command is *not* a failed transaction: reconciliation must consult that save.
export class HomeRoom {
  private constructor(private readonly storage: DurableObjectStorage, readonly data: HomeData) {}

  static load(storage: DurableObjectStorage): HomeRoom | null {
    const rows = storage.sql.exec("SELECT key, value FROM room_meta WHERE key != 'room_id'").toArray();
    if (!rows.some(r => r.key === "room_kind" && r.value === "homestead")) return null;
    const data = Object.fromEntries(rows.filter(r => r.key !== "room_kind")
      .map(r => [r.key, JSON.parse(String(r.value))])) as HomeData;
    return new HomeRoom(storage, data);
  }

  static create(storage: DurableObjectStorage, host_fp: string, snapshot_manifest_hash: string,
    view: HomeView, now: number): HomeRoom {
    const room = new HomeRoom(storage, { host_fp, snapshot_manifest_hash, view, guest_tiers: {},
      blocked: [], kicked: [], npc: null, closed: false, expires: now + 50000 });
    storage.sql.exec(`
      CREATE TABLE IF NOT EXISTS home_requests (
        fp TEXT NOT NULL, id TEXT NOT NULL, unit TEXT, request TEXT NOT NULL,
        reply TEXT, delivered INTEGER NOT NULL DEFAULT 0, PRIMARY KEY (fp,id)
      );
      CREATE UNIQUE INDEX IF NOT EXISTS home_unit ON home_requests(unit) WHERE unit IS NOT NULL;
      CREATE TABLE IF NOT EXISTS home_drops (fp TEXT, id TEXT, returned INTEGER DEFAULT 0, PRIMARY KEY (fp,id));
    `);
    storage.sql.exec("INSERT INTO room_meta VALUES ('room_kind','homestead')");
    room.save(...Object.keys(room.data) as (keyof HomeData)[]);
    return room;
  }

  save(...keys: (keyof HomeData)[]): void {
    for (const key of keys) {
      this.storage.sql.exec("INSERT OR REPLACE INTO room_meta VALUES (?,?)", key, JSON.stringify(this.data[key]));
    }
  }

  tier(fp: string): Tier {
    return fp === this.data.host_fp ? "full" : this.data.guest_tiers[fp] ?? "default";
  }

  denied(fp: string): boolean {
    return this.data.kicked.includes(fp) || this.data.blocked.includes(fp);
  }

  match(meta: ParsedRoomMeta, count: number, active_count: number): Response {
    return jsonResponse({ ok: true, ...meta, host_fp: this.data.host_fp,
      snapshot_manifest_hash: this.data.snapshot_manifest_hash, cap: HOME_CAP, soft_cap: HOME_CAP,
      count, active_count, ws_path: "/ws/" + meta.room_id });
  }

  receipts(fp: string): Frame[] {
    return this.storage.sql.exec(
      "SELECT reply FROM home_requests WHERE fp=? AND delivered=0 AND reply IS NOT NULL ORDER BY rowid", fp,
    ).toArray().map(row => JSON.parse(String(row.reply)));
  }

  pendingIds(fp: string): string[] {
    return this.storage.sql.exec("SELECT id FROM home_requests WHERE fp=? AND reply IS NULL", fp)
      .toArray().map(row => String(row.id).split(":").slice(1).join(":"));
  }

  recoveryReceipts(fp: string, probes: unknown): Frame[] {
    const replies = this.receipts(fp);
    if (!Array.isArray(probes)) return replies;
    const sql = this.storage.sql;
    for (const probe of probes.slice(0, 32)) {
      if (!record(probe)) continue;
      const key = requestKey({...probe, t: "home_receipt_ack"});
      if (!key) continue;
      const row = sql.exec("SELECT reply,delivered FROM home_requests WHERE fp=? AND id=?", fp, key).toArray()[0];
      if (row) {
        if (row.reply && row.delivered) replies.push(JSON.parse(String(row.reply)));
        continue;
      }
      // Seal an explicitly missing ID before refunding, including against a late retry.
      const reply = {guest_fp: fp, ok: false, code: "never_received",
        ...(key.startsWith("buy:") ? {t: "shop_buy_ack", tx_id: probe.tx_id} : {t: "home_op_ack", req_id: probe.req_id})};
      sql.exec("INSERT INTO home_requests(fp,id,request,reply,delivered) VALUES (?,?,?,?,1)",
        fp, key, "{}", JSON.stringify(reply));
      replies.push(reply);
    }
    return replies;
  }

  finalized(): boolean {
    return this.data.closed && !this.storage.sql.exec("SELECT 1 FROM home_requests WHERE reply IS NULL LIMIT 1").toArray().length;
  }

  soldUnits(): string[] {
    // A root prepared before settlement may arrive after its sold-out patch.
    return this.storage.sql.exec("SELECT unit FROM home_requests WHERE unit IS NOT NULL AND reply IS NOT NULL")
      .toArray().map(row => String(row.unit)).filter(id => Object.hasOwn(this.data.view.units, id));
  }

  pending(): Frame[] {
    return this.storage.sql.exec("SELECT request FROM home_requests WHERE reply IS NULL ORDER BY rowid")
      .toArray().map(row => ({ ...JSON.parse(String(row.request)), recovery: true }));
  }

  delivered(fp: string, msg: Frame): void {
    const key = requestKey(msg);
    if (key) this.storage.sql.exec("UPDATE home_requests SET delivered=1 WHERE fp=? AND id=? AND reply IS NOT NULL", fp, key);
  }

  request(att: WsAttachment, msg: Frame, now: number, hostOnline: boolean, occupied: boolean): Decision {
    const sql = this.storage.sql;
    const key = requestKey(msg);
    if (!key) return { reply: { t: "error", code: "invalid_request_id" } };
    const shop = msg.t === "shop_buy_req";
    const id = shop ? { tx_id: msg.tx_id } : { req_id: msg.req_id };
    const old = sql.exec("SELECT request,reply FROM home_requests WHERE fp=? AND id=?", att.fp, key).toArray()[0];
    if (old) {
      if (old.reply) return { reply: JSON.parse(String(old.reply)) };
      const previous = JSON.parse(String(old.request));
      // Retries ask the same host for its durable decision, never re-execute.
      if (hostOnline && now - previous.sent_ms >= 2000) return { forward: { ...previous, recovery: true } };
      return { reply: { t: "home_pending", ...id } };
    }
    const tier = this.tier(att.fp);
    const command: Frame = { t: msg.t, sent_ms: now, ...id, guest_fp: att.fp, guest_name: att.nm, guest_home: att.hm,
      tier, zone: att.zn, cx: att.cx, cz: att.cz, held_tool: att.tl_id };
    const fail = (code: string) => ({ reply: {
      t: shop ? "shop_buy_ack" : "home_op_ack", ...id, guest_fp: att.fp, ok: false, code,
    } });
    if (Number(sql.exec("SELECT COUNT(*) AS n FROM home_requests WHERE fp=? AND delivered=0", att.fp)
      .toArray()[0]?.n) >= 32) return { reply: { t: "error", code: "receipt_inbox_full", ...id } };
    let error = "";
    let unit: string | null = null;
    if (!hostOnline) error = "host_offline";
    else if (msg.zone !== att.zn) error = "wrong_zone";
    else if (occupied) error = "occupied";
    else if (shop) {
      if (att.fp === this.data.host_fp || !["cabin:left", "cabin:right"].includes(att.zn)) error = "wrong_zone";
      else if (!token(msg.unit_id) || typeof msg.price_g !== "number" || !Number.isSafeInteger(msg.price_g)
        || msg.price_g <= 0) error = "invalid_purchase";
      else if (this.data.view.units[msg.unit_id]?.zone !== att.zn ||
        this.data.view.units[msg.unit_id]?.price_g !== msg.price_g) error = "stock_changed";
      else if (sql.exec("SELECT 1 FROM home_requests WHERE unit=?", msg.unit_id).toArray().length) error = "unit_unavailable";
      else {
        unit = msg.unit_id;
        command.item_id = this.data.view.units[unit]!.id;
        command.unit_id = unit;
        command.price_g = msg.price_g;
      }
    } else if (typeof msg.op !== "string" || !allowed(msg.op, att.zn, tier)) error = "forbidden";
    else if (REQUIRED_PROPS.get(msg.op)?.includes(att.tl_id) === false) error = "need_tool";
    else {
      const args = record(msg.args) && cleanArgs(msg.op, msg.args, att, this.data, now);
      if (!args) error = "invalid_args";
      else Object.assign(command, { op: msg.op, args });
    }
    const rejection = error ? fail(error) : null;
    sql.exec("INSERT INTO home_requests(fp,id,unit,request,reply) VALUES (?,?,?,?,?)",
      att.fp, key, unit, JSON.stringify(command), rejection ? JSON.stringify(rejection.reply) : null);
    return rejection ?? { forward: command };
  }

  settle(msg: Frame): { reply: Frame; patch?: Frame } | null {
    const fp = msg.guest_fp;
    const key = requestKey(msg);
    if (typeof fp !== "string" || !FP_ID_RE.test(fp) || !key || typeof msg.ok !== "boolean") return null;
    const sql = this.storage.sql;
    const row = sql.exec("SELECT request,unit FROM home_requests WHERE fp=? AND id=? AND reply IS NULL", fp, key).toArray()[0];
    if (!row) return null;
    const req: Frame = JSON.parse(String(row.request));
    const reply: Frame = { t: msg.t, guest_fp: fp, ok: msg.ok };
    if (!msg.ok) reply.code = token(msg.code) ? msg.code : "rejected";
    let patch = msg.ok && record(msg.patch) ? msg.patch : undefined;
    if (req.t === "shop_buy_req") {
      Object.assign(reply, { tx_id: req.tx_id, unit_id: req.unit_id, price_g: req.price_g });
      if (msg.ok) {
        if (!record(msg.item) || msg.item.id !== req.item_id || msg.item.qty !== 1 || isBannedDropItemId(String(req.item_id))) return null;
        reply.item = { id: req.item_id, qty: 1, ...(token(msg.item.variant) ? { variant: msg.item.variant } : {}) };
        patch = { ...patch, unit_id: req.unit_id, sold_out: true };
      }
    } else {
      Object.assign(reply, { req_id: req.req_id, op: req.op });
      if (msg.ok && Array.isArray(msg.items)) {
        if (msg.items.length > 6 || msg.items.some(item => !record(item) || !token(item.id)
          || isBannedDropItemId(String(item.id))
          || !Number.isInteger(item.qty) || Number(item.qty) < 1 || Number(item.qty) > 4)) return null;
        reply.items = msg.items.map(item => ({ id: item.id, qty: item.qty }));
      }
    }
    if (new TextEncoder().encode(JSON.stringify(reply)).length > 8192) return null;
    this.storage.transactionSync(() => {
      sql.exec("UPDATE home_requests SET reply=?,unit=? WHERE fp=? AND id=?",
        JSON.stringify(reply), msg.ok ? row.unit : null, fp, key);
      if (msg.ok && (req.op === "bulletin_post" || req.op === "bulletin_delete")) {
        const args = req.args as Frame;
        const view = this.data.view;
        if (req.op === "bulletin_post") {
          const note = args.note as { note_id: string; author_fp: string };
          view.notes.push({ note_id: note.note_id, author_fp: fp });
          view.notes = view.notes.slice(-32);
          patch = { ...patch, note: { ...note, game_date_label: record(patch?.note) ? patch.note.game_date_label : "" } };
        } else {
          view.notes = view.notes.filter(n => n.note_id !== args.note_id);
          patch = { ...patch, note_id: args.note_id };
        }
        this.save("view");
      }
    });
    return { reply, patch };
  }
}
