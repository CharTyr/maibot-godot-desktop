extends RefCounted
class_name IsleVisitors
## Weekly Rotating Visitors (绒砂 / 纺纱 / 蝉鸣 / 浪花 / 鸥鸣) + Night Starlight Scholar (星语) (Opus M5 §3).
## Strict economic & anti-cheat invariants:
##   - 1.5x bug/fish buyer payout = `floor(quote_single_unit_sell * 3 / 2)` (NEVER counts in shop.lifetime_volume_bells!).
##   - 3-specimen commission = 1 per visit, queued in mail ledger for `due_dk = gate_dk + 1`.
##   - Rug merchant S/M/L (1000/1500/2000 -> +1/+2/+3 tickets, cap 999); 5 tickets -> mysterious wallpaper/flooring.
##   - Shipwrecked Captain 鸥鸣 buries 5 `comm_part` tagged with `visit_id`; next 05:00 converts un-dug parts to `rusty_part`!
##   - Turning in 5 matching `comm_part` queues nautical souvenir for next-day mail!
##   - All multi-day rollovers spawn visitors/bury parts ONLY for `dk == cur_dk` (never 30x buried parts!).

const IsleClockScript = preload("res://scripts/isle/world/isle_clock.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleVisitorSchedulerScript = preload("res://scripts/isle/facilities/isle_visitor_scheduler.gd")
const IsleShopScript = preload("res://scripts/isle/facilities/isle_shop.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleMailboxScript = preload("res://scripts/isle/meta/isle_mailbox.gd")
const IsleDiyScript = preload("res://scripts/isle/activities/isle_diy.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleRngScript = preload("res://scripts/isle/core/isle_rng.gd")

const MAX_RUG_TICKETS: int = 999
const GULL_PARTS_NEEDED: int = 5
const MAX_LEDGER_ENTRIES: int = 32
const GULL_SOUVENIR_IDS: Array[String] = [
	"furn_nautical_compass", "furn_harbor_lighthouse", "furn_ship_bottle",
]

var plan_week_id: int = -1
var plan: Dictionary = {} # {week_id, plaza:{wd:vid}, plaza_weekdays:{vid:wd}, plaza_list:[], beach_weekday:int, star_night_dk:int}
var prev_plaza: Array[String] = []
var prev_plaza_weekdays: Dictionary = {}
var prev_beach: bool = false
var prev_beach_weekday: int = -1

var active_plaza: Dictionary = {} # {visit_id, vid, dk, commissioned:bool}
var active_beach: Dictionary = {} # {visit_id, vid, dk}
var ever_visited: Dictionary = {} # vid -> true
var rug_tickets: int = 0
var rug_redeem_count: int = 0
var ledger: Array[Dictionary] = [] # [{due_dk, sender, subject, body, item_id, qty, ref}]
var gull: Dictionary = {"visit_id": "", "buried": [], "returned": false, "done": false}
var star_gift_dk: int = -1
var _import_errors: Array[String] = []


func reset_fresh() -> void:
	plan_week_id = -1
	plan.clear()
	prev_plaza.clear()
	prev_plaza_weekdays.clear()
	prev_beach = false
	prev_beach_weekday = -1
	active_plaza.clear()
	active_beach.clear()
	ever_visited.clear()
	rug_tickets = 0
	rug_redeem_count = 0
	ledger.clear()
	gull = {"visit_id": "", "buried": [], "returned": false, "done": false}
	star_gift_dk = -1
	_import_errors.clear()


func _is_plaza_visitor_active(vid: String, cur_dk: int, hw_dk: int, clock_rolled_back: bool) -> bool:
	if clock_rolled_back or cur_dk < hw_dk or active_plaza.is_empty():
		return false
	return int(active_plaza.get("dk", -1)) == cur_dk and String(active_plaza.get("vid", "")) == vid


func _is_beach_visitor_active(cur_dk: int, hw_dk: int, clock_rolled_back: bool) -> bool:
	if clock_rolled_back or cur_dk < hw_dk or active_beach.is_empty():
		return false
	return int(active_beach.get("dk", -1)) == cur_dk and String(active_beach.get("vid", "")) == IsleVisitorSchedulerScript.BEACH_VISITOR_ID


static func _is_valid_model_id(iid: String) -> bool:
	if not iid.begins_with("model_") or iid.length() <= 6 or iid.length() > 80:
		return false
	for i in range(iid.length()):
		var c := iid.unicode_at(i)
		var ok := (c >= 97 and c <= 122) or (c >= 48 and c <= 57) or c == 95
		if not ok:
			return false
	return true


static func _is_allowed_ledger_entry(entry: Dictionary) -> bool:
	var due_v: Variant = entry.get("due_dk", null)
	if not _is_strict_int_val(due_v) or int(due_v) < 0:
		return false
	var qty_v: Variant = entry.get("qty", null)
	if not _is_strict_int_val(qty_v) or int(qty_v) != 1:
		return false
	var ref_v: Variant = entry.get("ref", "")
	if not (ref_v is String):
		return false
	var ref_s := String(ref_v)
	var iid_v: Variant = entry.get("item_id", "")
	if not (iid_v is String):
		return false
	var iid := String(iid_v)
	if ref_s.begins_with("gull:") and ref_s.length() > 5:
		return GULL_SOUVENIR_IDS.has(iid)
	if ref_s.begins_with("comm:") and ref_s.length() > 5:
		return _is_valid_model_id(iid)
	return false


static func _is_strict_int_val(v: Variant) -> bool:
	if v is int:
		return true
	if v is float:
		var fv := float(v)
		return (not is_nan(fv)) and (not is_inf(fv)) and absf(fv) <= 9007199254740991.0 and fv == floor(fv)
	return false


func close_visit(dk: int, tile_map: IsleTileMapScript) -> Dictionary:
	## Ends previous day's visit; converts any un-dug communicator parts from an earlier day into `rusty_part`!
	var rusty_converted := 0
	var beach_expired := active_beach.is_empty() or int(active_beach.get("dk", -1)) < dk
	if beach_expired and not String(gull.get("visit_id", "")).is_empty():
		if tile_map != null and not tile_map.write_fence:
			var buried_v: Variant = gull.get("buried", [])
			var buried_arr: Array = (buried_v as Array).duplicate() if (buried_v is Array) else []
			for pid_v in buried_arr:
				var pid := String(pid_v)
				if tile_map.placements.has(pid):
					var pd := (tile_map.placements[pid] as Dictionary).duplicate(true)
					if String(pd.get("kind", "")) == "comm_part":
						pd["kind"] = "ground_item"
						pd["item_id"] = "rusty_part"
						pd["qty"] = 1
						pd.erase("visit_id")
						tile_map.update_placement(pid, pd)
						rusty_converted += 1
		gull = {"visit_id": "", "buried": [], "returned": false, "done": false}
	if int(active_plaza.get("dk", -1)) < dk:
		active_plaza.clear()
	if int(active_beach.get("dk", -1)) < dk:
		active_beach.clear()
	return {"rusty_converted": rusty_converted}


func ensure_week_plan(week_id: int, world_seed: int, fangsha_eligible: bool, hemisphere: String = "north") -> bool:
	## Strictly monotonic forward `week_id` (Opus §3.2). Long absences catch up at most 2 weeks!
	if week_id <= plan_week_id:
		return false
	if plan_week_id >= 0 and (week_id - plan_week_id) > 7:
		# Absence spanning >=2 weeks: prior week had no observed visitors -> empty prev set
		prev_plaza.clear()
		prev_plaza_weekdays.clear()
		prev_beach = false
		prev_beach_weekday = -1
	elif not plan.is_empty():
		prev_plaza.clear()
		for pv in (plan.get("plaza_list", []) as Array):
			prev_plaza.append(String(pv))
		prev_plaza_weekdays = (plan.get("plaza_weekdays", {}) as Dictionary).duplicate(true)
		prev_beach_weekday = int(plan.get("beach_weekday", -1))
		prev_beach = prev_beach_weekday >= 0
	plan_week_id = week_id
	plan = IsleVisitorSchedulerScript.build_week_plan(
		world_seed, week_id, prev_plaza, prev_plaza_weekdays, prev_beach, prev_beach_weekday, fangsha_eligible, hemisphere
	)
	return true


func flush_ledger(dk: int, mailbox: IsleMailboxScript) -> int:
	if mailbox == null or ledger.is_empty():
		return 0
	var remaining: Array[Dictionary] = []
	var sent := 0
	for entry in ledger:
		if not _is_allowed_ledger_entry(entry):
			continue
		if int(entry.get("due_dk", 0)) <= dk:
			var iid := String(entry.get("item_id", ""))
			var att := {"item_id": iid, "qty": 1}
			mailbox.deliver_letter(
				String(entry.get("sender", "海岛访客")),
				String(entry.get("subject", "来自远方的包裹")),
				String(entry.get("body", "谢谢你的热情款待，请收下这份小小心意！")),
				dk,
				att
			)
			sent += 1
		else:
			remaining.append(entry)
	ledger = remaining
	return sent


func open_visit(cur_dk: int, hw_dk: int, tile_map: IsleTileMapScript, world_seed: int, clock_rolled_back: bool = false) -> Dictionary:
	## Called ONLY for `dk == cur_dk` AND non-rolled-back clock (never spawns visitors on rolled-back clock or skipped days!).
	if clock_rolled_back or cur_dk < hw_dk or plan.is_empty():
		active_plaza.clear()
		active_beach.clear()
		return {"opened": []}
	var wd := cur_dk - IsleClockScript.get_week_id_for_day_key(cur_dk) # 0=Sun..6=Sat
	var opened: Array[String] = []
	var pmap: Dictionary = plan.get("plaza", {}) as Dictionary
	if pmap.has(str(wd)):
		var pvid := String(pmap[str(wd)])
		var p_visit_id := "%s:%d" % [pvid, cur_dk]
		if String(active_plaza.get("visit_id", "")) != p_visit_id:
			active_plaza = {"visit_id": p_visit_id, "vid": pvid, "dk": cur_dk, "commissioned": false}
		ever_visited[pvid] = true
		opened.append(pvid)
	else:
		active_plaza.clear()

	if int(plan.get("beach_weekday", -1)) == wd:
		var b_visit_id := "%s:%d" % [IsleVisitorSchedulerScript.BEACH_VISITOR_ID, cur_dk]
		if String(active_beach.get("visit_id", "")) != b_visit_id:
			active_beach = {"visit_id": b_visit_id, "vid": IsleVisitorSchedulerScript.BEACH_VISITOR_ID, "dk": cur_dk}
			var buried := _bury_gull_parts(b_visit_id, tile_map, world_seed, cur_dk)
			gull = {"visit_id": b_visit_id, "buried": buried, "returned": false, "done": false}
		ever_visited[IsleVisitorSchedulerScript.BEACH_VISITOR_ID] = true
		opened.append(IsleVisitorSchedulerScript.BEACH_VISITOR_ID)
	else:
		active_beach.clear()
	return {"opened": opened}


func is_star_visitor_present(cur_dk: int, hw_dk: int, hour: int, clock_rolled_back: bool = false) -> bool:
	## Starlight scholar `visitor_xingyu` appears ONLY on scheduled meteor night after 19:00 (or 00:00-04:59 same game day)!
	if clock_rolled_back or cur_dk < hw_dk or plan.is_empty():
		return false
	if int(plan.get("star_night_dk", -1)) != cur_dk:
		return false
	var h := posmod(hour, 24)
	return h >= 19 or h < 5


func get_visitors_today(cur_dk: int, hw_dk: int, hour: int, clock_rolled_back: bool = false) -> Array[String]:
	## Safe read-only list for UI & Gateway `base["isle"]["visitors_today"]` (always empty when rolled back!).
	var out: Array[String] = []
	if clock_rolled_back or cur_dk < hw_dk:
		return out
	if not active_plaza.is_empty() and int(active_plaza.get("dk", -1)) == cur_dk:
		out.append(String(active_plaza.get("vid", "")))
	if not active_beach.is_empty() and int(active_beach.get("dk", -1)) == cur_dk:
		out.append(String(active_beach.get("vid", "")))
	if is_star_visitor_present(cur_dk, hw_dk, hour, clock_rolled_back):
		out.append(IsleVisitorSchedulerScript.STAR_VISITOR_ID)
	return out


func _bury_gull_parts(visit_id: String, tile_map: IsleTileMapScript, world_seed: int, dk: int) -> Array[String]:
	var placed_ids: Array[String] = []
	if tile_map == null or tile_map.write_fence:
		return placed_ids
	var beach_cells: Array[Vector2i] = []
	var lake_mode := tile_map.is_lake()
	if not lake_mode:
		for cz in range(10, IsleTileMapScript.HEIGHT - 6):
			for cx in range(8, IsleTileMapScript.WIDTH - 8):
				if tile_map.get_ground(cx, cz) == IsleTileMapScript.Ground.BEACH and tile_map.get_any_placement_at(cx, cz).is_empty():
					beach_cells.append(Vector2i(cx, cz))
	if beach_cells.size() < GULL_PARTS_NEEDED:
		# Safe Lake District (and eroded beach) fallback: walkable ROCK_SHORE cells!
		for cz in range(10, IsleTileMapScript.HEIGHT - 6):
			for cx in range(8, IsleTileMapScript.WIDTH - 8):
				if tile_map.get_ground(cx, cz) == IsleTileMapScript.Ground.ROCK_SHORE and tile_map.get_walkable_land(cx, cz) and tile_map.get_any_placement_at(cx, cz).is_empty():
					var rc := Vector2i(cx, cz)
					if not beach_cells.has(rc):
						beach_cells.append(rc)
	if lake_mode and beach_cells.size() < GULL_PARTS_NEEDED:
		# Secondary fallback on Lake District: tier-1 lakeside GRASS bordering water
		for cz in range(12, IsleTileMapScript.HEIGHT - 8):
			for cx in range(10, IsleTileMapScript.WIDTH - 10):
				if tile_map.get_ground(cx, cz) == IsleTileMapScript.Ground.GRASS and tile_map.get_height(cx, cz) == 1 and tile_map.get_any_placement_at(cx, cz).is_empty():
					if tile_map.is_water_cell(cx + 1, cz) or tile_map.is_water_cell(cx - 1, cz) or tile_map.is_water_cell(cx, cz + 1) or tile_map.is_water_cell(cx, cz - 1):
						var gc := Vector2i(cx, cz)
						if not beach_cells.has(gc):
							beach_cells.append(gc)
	var rng := IsleRngScript.for_stream(world_seed, "gull_parts", dk)
	rng.shuffle(beach_cells)
	for c: Vector2i in beach_cells:
		if placed_ids.size() >= GULL_PARTS_NEEDED:
			break
		var pid := "comm_part_%d_%d_%d" % [dk, c.x, c.y]
		if tile_map.add_placement({
			"id": pid,
			"kind": "comm_part",
			"item_id": "communicator_part",
			"visit_id": visit_id,
			"cx": c.x,
			"cz": c.y,
			"w": 1,
			"h": 1,
			"blocking": false,
		}):
			placed_ids.append(pid)
	return placed_ids


func dig_gull_part(pid: String, cur_dk: int, hw_dk: int, tile_map: IsleTileMapScript, pockets: IslePocketsScript, clock_rolled_back: bool = false) -> Dictionary:
	if clock_rolled_back or cur_dk < hw_dk:
		return {"ok": false, "reason": "clock_rolled_back"}
	if not _is_beach_visitor_active(cur_dk, hw_dk, clock_rolled_back):
		return {"ok": false, "reason": "visitor_not_present"}
	if tile_map == null or pockets == null:
		return {"ok": false, "reason": "missing_dep"}
	if tile_map.write_fence:
		return {"ok": false, "reason": "map_write_fenced"}
	if not tile_map.placements.has(pid):
		return {"ok": false, "reason": "not_found"}
	var pd := tile_map.placements[pid] as Dictionary
	if String(pd.get("kind", "")) != "comm_part":
		return {"ok": false, "reason": "not_comm_part"}
	var vid_tag := String(pd.get("visit_id", ""))
	var active_vid := String(active_beach.get("visit_id", ""))
	if vid_tag.is_empty() or vid_tag != active_vid:
		return {"ok": false, "reason": "stale_comm_part"}
	var part_meta := {"visit_id": vid_tag}
	if not pockets.can_add("communicator_part", 1, "", part_meta):
		return {"ok": false, "reason": "pocket_full"}
	var add_r := pockets.add_item("communicator_part", 1, -1, "", part_meta)
	if not bool(add_r.get("ok", false)):
		return add_r
	tile_map.remove_placement(pid)
	var b_arr: Array = gull.get("buried", []) as Array
	b_arr.erase(pid)
	gull["buried"] = b_arr
	return {"ok": true, "visit_id": vid_tag}


func count_valid_gull_parts(pockets: IslePocketsScript) -> int:
	if pockets == null:
		return 0
	var active_vid := String(gull.get("visit_id", ""))
	if active_vid.is_empty():
		return 0
	var total := 0
	for sd in pockets.slots:
		if String(sd.get("id", "")) == "communicator_part":
			var md: Dictionary = sd.get("meta", {}) as Dictionary
			if String(md.get("visit_id", "")) == active_vid:
				total += maxi(1, int(sd.get("qty", 1)))
	return total


func turn_in_gull_parts(cur_dk: int, hw_dk: int, world_seed: int, pockets: IslePocketsScript, db: IsleContentDBScript, clock_rolled_back: bool = false) -> Dictionary:
	if clock_rolled_back or cur_dk < hw_dk:
		return {"ok": false, "reason": "clock_rolled_back"}
	if not _is_beach_visitor_active(cur_dk, hw_dk, clock_rolled_back):
		return {"ok": false, "reason": "visitor_not_present"}
	if bool(gull.get("done", false)):
		return {"ok": false, "reason": "already_completed"}
	if ledger.size() >= MAX_LEDGER_ENTRIES:
		return {"ok": false, "reason": "ledger_full"}
	var active_vid := String(gull.get("visit_id", ""))
	if active_vid.is_empty() or active_vid != String(active_beach.get("visit_id", "")):
		return {"ok": false, "reason": "visitor_not_present"}
	if count_valid_gull_parts(pockets) < GULL_PARTS_NEEDED:
		return {"ok": false, "reason": "need_5_parts"}
	# Consume exactly 5 parts matching active_vid
	var rem := GULL_PARTS_NEEDED
	for i in range(pockets.slots.size()):
		if rem <= 0:
			break
		var sd: Dictionary = pockets.get_slot(i)
		if String(sd.get("id", "")) == "communicator_part":
			var md: Dictionary = sd.get("meta", {}) as Dictionary
			if String(md.get("visit_id", "")) == active_vid:
				var take := mini(rem, maxi(1, int(sd.get("qty", 1))))
				pockets.remove_slot(i, take)
				rem -= take
	gull["returned"] = true
	gull["done"] = true
	var raw_pool: Array = db.visitors_data.get("gull_souvenirs", GULL_SOUVENIR_IDS) as Array if db != null else GULL_SOUVENIR_IDS
	var souv_pool: Array[String] = []
	for sv in raw_pool:
		var sid := String(sv)
		if GULL_SOUVENIR_IDS.has(sid):
			souv_pool.append(sid)
	if souv_pool.is_empty():
		souv_pool = GULL_SOUVENIR_IDS.duplicate()
	var rng := IsleRngScript.for_stream(world_seed, "gull_souvenir", maxi(cur_dk, hw_dk))
	var souv := souv_pool[rng.randi_range(0, souv_pool.size() - 1)]
	ledger.append({
		"due_dk": maxi(cur_dk, hw_dk) + 1,
		"sender": "鸥鸣船长",
		"subject": "航海纪念谢礼寄达！",
		"body": "多亏你帮我找齐通讯器零件，船队已经顺利接上我啦！送上珍藏的航海纪念摆件，愿微风常伴！",
		"item_id": souv,
		"qty": 1,
		"ref": "gull:%s" % active_vid,
	})
	return {"ok": true, "souvenir_id": souv, "due_dk": maxi(cur_dk, hw_dk) + 1}


static func quote_premium_unit(sd: Dictionary, db: IsleContentDBScript, native_fruit: String, required_cat: String) -> int:
	## Pure integer 1.5x visitor buyer formula: `floor(quote_single_unit_sell * 3 / 2)` (Opus §3.4).
	if sd.is_empty() or db == null:
		return 0
	var iid := String(sd.get("id", ""))
	if db.get_item_category(iid) != required_cat:
		return 0
	var base_u := IsleShopScript.quote_single_unit_sell(sd, db, native_fruit)
	if base_u <= 0:
		return 0
	return int((base_u * 3) / 2)


func sell_critters_premium(
	visitor_id: String,
	slot_indices: Array,
	cur_dk: int,
	hw_dk: int,
	pockets: IslePocketsScript,
	wallet: IsleWalletScript,
	db: IsleContentDBScript,
	native_fruit: String,
	clock_rolled_back: bool = false
) -> Dictionary:
	## Sells bugs (visitor_chanming) or fish (visitor_langhua) at 1.5x floor. Strictly NEVER increments shop.lifetime_volume_bells!
	if clock_rolled_back or cur_dk < hw_dk:
		return {"ok": false, "reason": "clock_rolled_back"}
	if not _is_plaza_visitor_active(visitor_id, cur_dk, hw_dk, clock_rolled_back):
		return {"ok": false, "reason": "visitor_not_present"}
	var req_cat := "bug" if visitor_id == "visitor_chanming" else ("fish" if visitor_id == "visitor_langhua" else "")
	if req_cat.is_empty() or pockets == null or wallet == null or db == null:
		return {"ok": false, "reason": "invalid_visitor"}
	var seen: Dictionary = {}
	var valid_slots: Array[int] = []
	var total := 0
	for sv in slot_indices:
		var idx := int(sv)
		if seen.has(idx):
			continue
		seen[idx] = true
		var sd := pockets.get_slot(idx)
		var u := quote_premium_unit(sd, db, native_fruit, req_cat)
		if u > 0:
			valid_slots.append(idx)
			total += u * maxi(1, int(sd.get("qty", 1)))
	if valid_slots.is_empty():
		return {"ok": false, "reason": "nothing_eligible"}
	if not wallet.can_credit_bells(total):
		return {"ok": false, "reason": "wallet_and_abd_full"}
	for idx in valid_slots:
		var sd := pockets.get_slot(idx)
		pockets.remove_slot(idx, maxi(1, int(sd.get("qty", 1))))
	var cr := wallet.credit_bells(total, true)
	return {"ok": true, "payout": total, "sold_slots": valid_slots.size(), "to_pocket": int(cr.get("to_pocket", 0)), "to_abd": int(cr.get("to_abd", 0))}


func commission_specimen(
	visitor_id: String,
	critter_id: String,
	cur_dk: int,
	hw_dk: int,
	pockets: IslePocketsScript,
	db: IsleContentDBScript,
	clock_rolled_back: bool = false
) -> Dictionary:
	## 1 specimen commission per visit (3 identical bugs or fish -> next-day mailbox 3D trophy model!).
	if clock_rolled_back or cur_dk < hw_dk:
		return {"ok": false, "reason": "clock_rolled_back"}
	if not _is_plaza_visitor_active(visitor_id, cur_dk, hw_dk, clock_rolled_back):
		return {"ok": false, "reason": "visitor_not_present"}
	if bool(active_plaza.get("commissioned", false)):
		return {"ok": false, "reason": "already_commissioned_this_visit"}
	if ledger.size() >= MAX_LEDGER_ENTRIES:
		return {"ok": false, "reason": "ledger_full"}
	var req_cat := "bug" if visitor_id == "visitor_chanming" else ("fish" if visitor_id == "visitor_langhua" else "")
	if req_cat.is_empty() or pockets == null or db == null:
		return {"ok": false, "reason": "invalid_visitor"}
	if db.get_item_category(critter_id) != req_cat:
		return {"ok": false, "reason": "wrong_critter_category"}
	var model_id := "model_%s" % critter_id
	if not db.has_item(model_id) or not _is_valid_model_id(model_id):
		return {"ok": false, "reason": "model_unavailable"}
	var excluded_gifts: Dictionary = {}
	for i in range(pockets.slots.size()):
		var sd_i := pockets.peek_slot(i)
		if sd_i.is_empty():
			continue
		if IslePocketsScript.is_harbor_gift_slot(sd_i):
			excluded_gifts[i] = true
		else:
			var md_i: Variant = sd_i.get("meta", {})
			if md_i is Dictionary and not String((md_i as Dictionary).get("gift_from", "")).is_empty():
				excluded_gifts[i] = true
	if pockets.count_item(critter_id, excluded_gifts) < 3:
		return {"ok": false, "reason": "need_three_specimens"}
	var cons_r := pockets.consume_items({critter_id: 3}, excluded_gifts, true)
	if not bool(cons_r.get("ok", false)):
		return {"ok": false, "reason": "consume_failed"}
	active_plaza["commissioned"] = true
	var gate_dk := maxi(cur_dk, hw_dk)
	var sender_nm := "蝉鸣" if visitor_id == "visitor_chanming" else "浪花"
	ledger.append({
		"due_dk": gate_dk + 1,
		"sender": sender_nm,
		"subject": "「%s」完工寄达！" % db.get_item_name(model_id),
		"body": "倾注心血雕塑而成的精致标本模型做好啦！摆在桌上或窗台一定特别帅气！",
		"item_id": model_id,
		"qty": 1,
		"ref": "comm:%s:%s" % [String(active_plaza.get("visit_id", "")), critter_id],
	})
	return {"ok": true, "model_id": model_id, "due_dk": gate_dk + 1}


func buy_rug(size_key: String, cur_dk: int, hw_dk: int, world_seed: int, pockets: IslePocketsScript, wallet: IsleWalletScript, db: IsleContentDBScript, clock_rolled_back: bool = false) -> Dictionary:
	## 绒砂 (`visitor_rongsha`) S/M/L rug purchase: 1000/1500/2000 Bells -> +1/+2/+3 tickets (cap 999).
	if clock_rolled_back or cur_dk < hw_dk:
		return {"ok": false, "reason": "clock_rolled_back"}
	if not _is_plaza_visitor_active("visitor_rongsha", cur_dk, hw_dk, clock_rolled_back):
		return {"ok": false, "reason": "visitor_not_present"}
	if pockets == null or wallet == null or db == null:
		return {"ok": false, "reason": "missing_dep"}
	var rugs_cfg: Dictionary = db.visitors_data.get("rugs", {}) as Dictionary
	var k := size_key.to_upper()
	if not rugs_cfg.has(k):
		return {"ok": false, "reason": "invalid_size"}
	var cfg := rugs_cfg[k] as Dictionary
	var price := int(cfg.get("price", 1000))
	var tix := int(cfg.get("tickets", 1))
	var pool: Array = cfg.get("pool", []) as Array
	if pool.is_empty():
		return {"ok": false, "reason": "empty_pool"}
	var rng := IsleRngScript.for_stream(world_seed, "rug_stock_%s" % k, maxi(cur_dk, hw_dk))
	var rug_id := String(pool[rng.randi_range(0, pool.size() - 1)])
	if wallet.pocket_bells < price:
		return {"ok": false, "reason": "insufficient_bells"}
	if not pockets.can_add(rug_id, 1):
		return {"ok": false, "reason": "pocket_full"}
	if not wallet.spend_pocket_bells(price):
		return {"ok": false, "reason": "payment_failed"}
	var add_r := pockets.add_item(rug_id, 1)
	if not bool(add_r.get("ok", false)):
		wallet.add_pocket_bells(price, false)
		return add_r
	rug_tickets = mini(MAX_RUG_TICKETS, rug_tickets + tix)
	return {"ok": true, "item_id": rug_id, "price": price, "tickets_earned": tix, "rug_tickets": rug_tickets}


func redeem_rug_tickets(cur_dk: int, hw_dk: int, world_seed: int, pockets: IslePocketsScript, db: IsleContentDBScript, clock_rolled_back: bool = false) -> Dictionary:
	if clock_rolled_back or cur_dk < hw_dk:
		return {"ok": false, "reason": "clock_rolled_back"}
	if not _is_plaza_visitor_active("visitor_rongsha", cur_dk, hw_dk, clock_rolled_back):
		return {"ok": false, "reason": "visitor_not_present"}
	if rug_tickets < 5:
		return {"ok": false, "reason": "need_5_tickets"}
	if pockets == null or db == null:
		return {"ok": false, "reason": "missing_dep"}
	var pool: Array = db.visitors_data.get("mystery_wall_floor", []) as Array
	if pool.is_empty():
		return {"ok": false, "reason": "empty_pool"}
	var rng := IsleRngScript.for_stream(world_seed, "rug_redeem_%d" % rug_redeem_count, maxi(cur_dk, hw_dk) * 17 + rug_tickets)
	var item_id := String(pool[rng.randi_range(0, pool.size() - 1)])
	if not pockets.can_add(item_id, 1):
		return {"ok": false, "reason": "pocket_full"}
	var add_r := pockets.add_item(item_id, 1)
	if not bool(add_r.get("ok", false)):
		return add_r
	rug_tickets -= 5
	rug_redeem_count += 1
	return {"ok": true, "item_id": item_id, "rug_tickets": rug_tickets}


func claim_star_diy(cur_dk: int, hw_dk: int, hour: int, world_seed: int, diy: IsleDiyScript, pockets: IslePocketsScript, db: IsleContentDBScript, clock_rolled_back: bool = false) -> Dictionary:
	## Starlight scholar `visitor_xingyu` gifts 1 unlearned Starlight DIY (or 5 `star_fragment` if all learned) per starry visit!
	if not is_star_visitor_present(cur_dk, hw_dk, hour, clock_rolled_back):
		return {"ok": false, "reason": "visitor_not_present"}
	var gate_dk := maxi(cur_dk, hw_dk)
	if star_gift_dk >= gate_dk:
		return {"ok": false, "reason": "already_claimed_tonight"}
	if diy == null or pockets == null or db == null:
		return {"ok": false, "reason": "missing_dep"}
	ever_visited[IsleVisitorSchedulerScript.STAR_VISITOR_ID] = true
	var unlearned: Array[String] = []
	for rv in (db.visitors_data.get("starlight_diys", []) as Array):
		var rid := String(rv)
		if not diy.is_learned(rid):
			unlearned.append(rid)
	if not unlearned.is_empty():
		# First visit always prioritizes Star Wand if unlearned!
		var chosen := "diy_star_wand" if unlearned.has("diy_star_wand") else unlearned[IsleRngScript.for_stream(world_seed, "star_diy", gate_dk).randi_range(0, unlearned.size() - 1)]
		var lr := diy.learn_recipe(chosen)
		if not bool(lr.get("ok", false)) and not diy.is_learned(chosen):
			return lr
		star_gift_dk = gate_dk
		return {"ok": true, "reward_kind": "diy", "recipe_id": chosen}
	if not pockets.can_add("star_fragment", 5):
		return {"ok": false, "reason": "pocket_full"}
	var add_r := pockets.add_item("star_fragment", 5)
	if not bool(add_r.get("ok", false)):
		return add_r
	star_gift_dk = gate_dk
	return {"ok": true, "reward_kind": "shards", "item_id": "star_fragment", "qty": 5}


func validate_state() -> Array[String]:
	var errs: Array[String] = _import_errors.duplicate()
	if rug_tickets < 0 or rug_tickets > MAX_RUG_TICKETS:
		errs.append("bad_rug_tickets")
	if rug_redeem_count < 0:
		errs.append("negative_rug_redeem_count")
	if ledger.size() > MAX_LEDGER_ENTRIES:
		errs.append("ledger_exceeds_max")
	for entry in ledger:
		if not _is_allowed_ledger_entry(entry):
			errs.append("invalid_ledger_entry")
			break
	return errs


func to_dict() -> Dictionary:
	var led_out: Array = []
	for e in ledger:
		led_out.append(e.duplicate(true))
	return {
		"plan_week_id": plan_week_id,
		"plan": plan.duplicate(true),
		"prev_plaza": prev_plaza.duplicate(),
		"prev_plaza_weekdays": prev_plaza_weekdays.duplicate(true),
		"prev_beach": prev_beach,
		"prev_beach_weekday": prev_beach_weekday,
		"active_plaza": active_plaza.duplicate(true),
		"active_beach": active_beach.duplicate(true),
		"ever_visited": ever_visited.duplicate(true),
		"rug_tickets": rug_tickets,
		"rug_redeem_count": rug_redeem_count,
		"ledger": led_out,
		"gull": gull.duplicate(true),
		"star_gift_dk": star_gift_dk,
	}


func _read_strict_int(d: Dictionary, key: String, default_val: int, err_tag: String) -> int:
	if not d.has(key):
		return default_val
	var raw: Variant = d[key]
	if _is_strict_int_val(raw):
		return int(raw)
	_import_errors.append(err_tag)
	return default_val


func from_dict(d: Dictionary) -> void:
	reset_fresh()
	if d.is_empty():
		return
	plan_week_id = _read_strict_int(d, "plan_week_id", -1, "invalid_plan_week_id")
	if d.has("plan"):
		var pl_v: Variant = d.get("plan")
		if pl_v is Dictionary:
			plan = (pl_v as Dictionary).duplicate(true)
		else:
			_import_errors.append("invalid_plan_type")
	if d.has("prev_plaza"):
		var pp_v: Variant = d.get("prev_plaza")
		if pp_v is Array:
			for v in (pp_v as Array):
				prev_plaza.append(String(v))
		else:
			_import_errors.append("invalid_prev_plaza_type")
	if d.has("prev_plaza_weekdays"):
		var ppw_v: Variant = d.get("prev_plaza_weekdays")
		if ppw_v is Dictionary:
			prev_plaza_weekdays = (ppw_v as Dictionary).duplicate(true)
		else:
			_import_errors.append("invalid_prev_plaza_weekdays_type")
	prev_beach = bool(d.get("prev_beach", false))
	prev_beach_weekday = _read_strict_int(d, "prev_beach_weekday", -1, "invalid_prev_beach_weekday")
	if d.has("active_plaza"):
		var ap_v: Variant = d.get("active_plaza")
		if ap_v is Dictionary:
			active_plaza = (ap_v as Dictionary).duplicate(true)
		else:
			_import_errors.append("invalid_active_plaza_type")
	if d.has("active_beach"):
		var ab_v: Variant = d.get("active_beach")
		if ab_v is Dictionary:
			active_beach = (ab_v as Dictionary).duplicate(true)
		else:
			_import_errors.append("invalid_active_beach_type")
	if d.has("ever_visited"):
		var ev_v: Variant = d.get("ever_visited")
		if ev_v is Dictionary:
			for ek in (ev_v as Dictionary).keys():
				if bool((ev_v as Dictionary)[ek]):
					ever_visited[String(ek)] = true
		else:
			_import_errors.append("invalid_ever_visited_type")
	var raw_tix := _read_strict_int(d, "rug_tickets", 0, "invalid_rug_tickets_type")
	if raw_tix < 0 or raw_tix > MAX_RUG_TICKETS:
		_import_errors.append("bad_rug_tickets")
	rug_tickets = clampi(raw_tix, 0, MAX_RUG_TICKETS)
	var raw_rc := _read_strict_int(d, "rug_redeem_count", 0, "invalid_rug_redeem_count")
	if raw_rc < 0:
		_import_errors.append("negative_rug_redeem_count")
	rug_redeem_count = maxi(0, raw_rc)
	if d.has("ledger"):
		var ld_v: Variant = d.get("ledger")
		if ld_v is Array:
			var ld_arr := ld_v as Array
			if ld_arr.size() > MAX_LEDGER_ENTRIES:
				_import_errors.append("ledger_exceeds_max")
			for lv in ld_arr:
				if lv is Dictionary:
					var ldict := (lv as Dictionary).duplicate(true)
					if not _is_allowed_ledger_entry(ldict):
						_import_errors.append("invalid_ledger_entry")
					ledger.append(ldict)
				else:
					_import_errors.append("invalid_ledger_entry_type")
		else:
			_import_errors.append("invalid_ledger_type")
	if d.has("gull"):
		var g_v: Variant = d.get("gull")
		if g_v is Dictionary:
			gull = (g_v as Dictionary).duplicate(true)
		else:
			_import_errors.append("invalid_gull_type")
	star_gift_dk = _read_strict_int(d, "star_gift_dk", -1, "invalid_star_gift_dk")
