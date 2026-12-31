extends RefCounted
class_name IsleHome
## Complete ACNH Player Home Progression & Real 3D Room Layout Authority (_v=2):
##   - Stage 0 (Canvas Tent) -> Relocation Fee (5,000 Miles or 49,800 Bells)
##   - Stages 1..7 (House Loans: 98k -> 198k -> 348k -> 548k -> 758k -> 1,248k -> 2,498k Bells)
##   - 6 Enterable 3D Rooms: main, back, left, right, upstairs, basement (0.5m cell placement via IsleRoomLayout!)
##   - Storage Ladder: 80 -> 120 -> 240 -> 320 -> 400 -> 800 -> 1,600 -> 2,400 -> 3,200 -> 4,000 -> 5,000!
##   - Atomic storage/pocket <-> 3D room ops preserving full variant & meta (zero duplication or loss!).

const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleRoomLayoutScript = preload("res://scripts/isle/world/isle_room_layout.gd")
const IsleInteriorSpecsScript = preload("res://scripts/isle/world/isle_interior_specs.gd")
const IsleFoodEcologyScript = preload("res://scripts/isle/activities/isle_food_ecology.gd")
const IsleHabitatsScript = preload("res://scripts/isle/activities/isle_habitats.gd")
const IsleHouseBlueprintScript = preload("res://scripts/isle/facilities/isle_house_blueprint.gd")
const IsleHouseRenovationScript = preload("res://scripts/isle/facilities/isle_house_renovation.gd")
static func _rsb() -> Script: return load("res://scripts/room_shell_builder.gd") as Script
static func _commerce() -> Script: return load("res://scripts/isle/facilities/isle_player_commerce.gd") as Script

const FRIDGE_CAPACITY: int = 40
const TENT_CHEST_STORAGE_CAPACITY: int = 40

const HOUSE_STAGES: Array[Dictionary] = [
	{"stage": 0, "name": "露营帐篷", "loan": 0, "storage": 0, "rooms": ["main"]},
	{"stage": 1, "name": "温馨初建小屋", "loan": 98000, "storage": 80, "rooms": ["main"]},
	{"stage": 2, "name": "宽敞主厅小屋", "loan": 198000, "storage": 120, "rooms": ["main"]},
	{"stage": 3, "name": "二居室住宅（+后室）", "loan": 348000, "storage": 240, "rooms": ["main", "back"]},
	{"stage": 4, "name": "三居室住宅（+左室）", "loan": 548000, "storage": 320, "rooms": ["main", "back", "left"]},
	{"stage": 5, "name": "四居室住宅（+右室）", "loan": 758000, "storage": 400, "rooms": ["main", "back", "left", "right"]},
	{"stage": 6, "name": "双层海岛洋房（+二楼）", "loan": 1248000, "storage": 800, "rooms": ["main", "back", "left", "right", "upstairs"]},
	{"stage": 7, "name": "满级海岛豪宅（+地下室）", "loan": 2498000, "storage": 1600, "rooms": ["main", "back", "left", "right", "upstairs", "basement"]},
]

const STORAGE_UPGRADES: Array[Dictionary] = [
	{"tier": 1, "cost": 500000, "capacity": 2400},
	{"tier": 2, "cost": 700000, "capacity": 3200},
	{"tier": 3, "cost": 900000, "capacity": 4000},
	{"tier": 4, "cost": 1200000, "capacity": 5000},
]

const ROOM_NAMES_ZH := {
	"main": "主厅",
	"back": "后室",
	"left": "左室",
	"right": "右室",
	"upstairs": "二楼",
	"upstairs_left": "二楼左室",
	"upstairs_right": "二楼右室",
	"basement": "地下室",
}

const VALID_ROOF_COLORS: Array[String] = [
	"terracotta", "moss_green", "slate_blue", "berry_red", "honey_ochre", "lavender",
]

var stage: int = 0 # 0 = Tent, 1..7 = House stages
var loan_balance: int = 0
var storage_upgrade_tier: int = 0 # 0..4 (legacy post-Stage-7 storage expansions up to 5000!)
var independent_storage_capacity: int = 0 # Independent paid personal storage expansion (works at any house stage & regardless of loan!)
var pending_upgrade_stage: int = -1 # Scheduled next-day construction!
var roof_color: String = "terracotta"
var siding_style: String = "cream_wood"
var door_style: String = "arched_oak"
var renovation: IsleHouseRenovationScript = IsleHouseRenovationScript.new()

# Runtime only. This also covers whole-array replacements by dynamic callers.
var storage_revision := 0
var storage_items: Array[Dictionary] = []:
	set(value):
		storage_items = value
		storage_revision += 1
var fridge_items: Array[Dictionary] = [] # [{id, qty, durability, variant, meta}] chilled food & fresh ingredients
var migration_overflow: Array[Dictionary] = [] # Evacuated v1 room items when tent or storage is full (zero loss!)
var rooms: Dictionary = {} # room_id -> {theme, floor_pattern, wallpaper, flooring, items: Array[{uid, id, x2, z2, rot, variant, meta}]}
var _furn_seq: int = 0
var _db_ref: IsleContentDBScript = null
var _import_errors: Array[String] = []
var _runtime_occupied_uids: Dictionary = {} # Pure runtime (0 save impact): room_id -> {uid: true}
## Runtime-only binding synced by IsleHomesStore (never serialized into home dict so v9 schema stays 100% compatible).
var bound_home_id: String = "home_clover"
var bound_placement_id: String = ""


func find_own_placement_key(tile_map: IsleTileMapScript) -> String:
	## Resolves THIS IsleHome's own placement key on tile_map strictly by bound_placement_id
	## or explicit p.home_id == bound_home_id; legacy unlabelled fallback applies ONLY to home_clover.
	if tile_map == null:
		return ""
	var pid := bound_placement_id.strip_edges()
	if not pid.is_empty() and tile_map.placements.has(pid):
		var pv: Variant = tile_map.placements[pid]
		if pv is Dictionary and String((pv as Dictionary).get("kind", "")) in ["player_tent", "player_house"]:
			return pid
	var hid := bound_home_id.strip_edges()
	if not hid.is_empty():
		for pk in tile_map.placements.keys():
			var pv2: Variant = tile_map.placements[pk]
			if not (pv2 is Dictionary):
				continue
			var p2 := pv2 as Dictionary
			if String(p2.get("kind", "")) in ["player_tent", "player_house"] and String(p2.get("home_id", "")).strip_edges() == hid:
				return String(pk)
	if (hid.is_empty() or hid == "home_clover") and pid.is_empty():
		for pk3 in tile_map.placements.keys():
			var pv3: Variant = tile_map.placements[pk3]
			if not (pv3 is Dictionary):
				continue
			var p3 := pv3 as Dictionary
			if String(p3.get("kind", "")) in ["player_tent", "player_house"]:
				var p3_hid := String(p3.get("home_id", "")).strip_edges()
				if p3_hid.is_empty() or p3_hid == "home_clover":
					return String(pk3)
	return ""


func _init() -> void:
	reset_fresh(0)


func bind_content_db(db: IsleContentDBScript) -> void:
	if db != null:
		_db_ref = db


func reset_fresh(_seed: int = 0) -> void:
	stage = 0
	loan_balance = 0
	storage_upgrade_tier = 0
	independent_storage_capacity = 0
	pending_upgrade_stage = -1
	roof_color = "terracotta"
	siding_style = "cream_wood"
	door_style = "arched_oak"
	edit_storage().clear()
	fridge_items.clear()
	migration_overflow.clear()
	_furn_seq = 0
	_import_errors.clear()
	_runtime_occupied_uids.clear()
	rooms = {
		"main": _default_room_dict("main"),
	}
	if renovation == null:
		renovation = IsleHouseRenovationScript.new()
	renovation.reset_fresh(0, roof_color)


func _default_room_dict(room_id: String) -> Dictionary:
	return {
		"theme": String(IsleInteriorSpecsScript.DEFAULT_THEME_BY_ROOM.get(room_id, "oak_warm")),
		"floor_pattern": -1,
		"wallpaper": "warm_plaster",
		"flooring": "oak_plank",
		"ceiling_light_on": true,
		"window_curtains": {},
		"lamp_states": {},
		"hearth_states": {},
		"items": [],
	}


func set_ceiling_light_on(room_id: String, is_on: bool) -> void:
	if not rooms.has(room_id):
		return
	var rd := rooms[room_id] as Dictionary
	rd["ceiling_light_on"] = is_on
	rooms[room_id] = rd


func is_ceiling_light_on(room_id: String) -> bool:
	if not rooms.has(room_id):
		return true
	var rd := rooms[room_id] as Dictionary
	return bool(rd.get("ceiling_light_on", true))


func set_window_curtain(room_id: String, win_idx: int, closed: bool) -> void:
	if not rooms.has(room_id) or win_idx < 0:
		return
	var rd := rooms[room_id] as Dictionary
	var wc: Dictionary = (rd.get("window_curtains", {}) as Dictionary).duplicate(true)
	wc[str(win_idx)] = closed
	rd["window_curtains"] = wc
	rooms[room_id] = rd


func is_window_curtain_closed(room_id: String, win_idx: int) -> bool:
	if not rooms.has(room_id) or win_idx < 0:
		return false
	var rd := rooms[room_id] as Dictionary
	var wc: Variant = rd.get("window_curtains", {})
	if wc is Dictionary:
		return bool((wc as Dictionary).get(str(win_idx), false))
	return false


func set_lamp_state(room_id: String, uid: String, is_on: bool) -> void:
	if not rooms.has(room_id) or uid.is_empty():
		return
	var rd := rooms[room_id] as Dictionary
	var ls: Dictionary = (rd.get("lamp_states", {}) as Dictionary).duplicate(true)
	ls[uid] = is_on
	rd["lamp_states"] = ls
	rooms[room_id] = rd


func get_lamp_state(room_id: String, uid: String, default_on: bool = true) -> bool:
	if not rooms.has(room_id) or uid.is_empty():
		return default_on
	var rd := rooms[room_id] as Dictionary
	var ls: Variant = rd.get("lamp_states", {})
	if ls is Dictionary and (ls as Dictionary).has(uid):
		return bool((ls as Dictionary)[uid])
	return default_on


func set_hearth_state(room_id: String, uid: String, is_lit: bool) -> void:
	if not rooms.has(room_id) or uid.is_empty():
		return
	var rd := rooms[room_id] as Dictionary
	var hs: Dictionary = (rd.get("hearth_states", {}) as Dictionary).duplicate(true)
	hs[uid] = is_lit
	rd["hearth_states"] = hs
	rooms[room_id] = rd


func get_hearth_state(room_id: String, uid: String, default_lit: bool = true) -> bool:
	if not rooms.has(room_id) or uid.is_empty():
		return default_lit
	var rd := rooms[room_id] as Dictionary
	var hs: Variant = rd.get("hearth_states", {})
	if hs is Dictionary and (hs as Dictionary).has(uid):
		return bool((hs as Dictionary)[uid])
	return default_lit


func get_storage_capacity() -> int:
	if stage <= 0:
		return TENT_CHEST_STORAGE_CAPACITY
	var base := int(HOUSE_STAGES[clampi(stage, 0, 7)]["storage"])
	if storage_upgrade_tier > 0 and storage_upgrade_tier <= STORAGE_UPGRADES.size():
		base = int(STORAGE_UPGRADES[storage_upgrade_tier - 1]["capacity"])
	return maxi(base, independent_storage_capacity)


# Request the writable array only when mutating it or one of its entries.
# Array and nested Dictionary writes bypass the property setter.
func edit_storage() -> Array[Dictionary]:
	storage_revision += 1
	return storage_items


func get_storage_used_count() -> int:
	return storage_items.size()


func calc_storage_slots_needed(iid: String, qty: int, variant: String, meta: Dictionary, db: IsleContentDBScript) -> int:
	if qty <= 0:
		return 0
	var lim := db.get_stack_limit(iid) if db != null else 1
	if lim <= 1:
		return qty
	var norm_meta := IslePocketsScript.normalize_item_meta(iid, meta)
	for st in storage_items:
		var st_m_raw: Dictionary = st.get("meta", {}) as Dictionary if (st.get("meta") is Dictionary) else {}
		var st_m := IslePocketsScript.normalize_item_meta(iid, st_m_raw)
		if String(st.get("id", "")) == iid and String(st.get("variant", "")) == variant \
			and IslePocketsScript.harbor_gift_metas_stack_compatible(st_m, norm_meta) \
			and IsleFoodEcologyScript.can_merge_fresh_meta(iid, st_m, norm_meta, db):
			return 0
	return 1


func can_store_item(iid: String, qty: int, variant: String, meta: Dictionary, db: IsleContentDBScript) -> bool:
	var cap := get_storage_capacity()
	if cap <= 0:
		return false
	return get_storage_used_count() + calc_storage_slots_needed(iid, qty, variant, meta, db) <= cap


func get_effective_blueprint_readonly() -> Dictionary:
	if renovation == null:
		return IsleHouseBlueprintScript.default_blueprint_for_stage(stage, roof_color)
	return renovation.get_effective_blueprint_readonly(stage, roof_color)


func get_effective_blueprint() -> Dictionary:
	if renovation == null:
		return IsleHouseBlueprintScript.default_blueprint_for_stage(stage, roof_color)
	return renovation.get_effective_blueprint(stage, roof_color)


func get_effective_exterior_height_m() -> float:
	return IsleHouseBlueprintScript.compute_exterior_height_m(get_effective_blueprint_readonly())


func get_unlocked_rooms() -> Array[String]:
	var bp := get_effective_blueprint_readonly()
	var bp_rooms: Dictionary = bp.get("rooms", {}) as Dictionary
	var out: Array[String] = []
	for rid in IsleHouseBlueprintScript.ROOM_SLOTS:
		if bp_rooms.has(rid):
			out.append(rid)
	if out.is_empty():
		out.append("main")
	return out


func get_room_connections() -> Array[Dictionary]:
	var bp := get_effective_blueprint_readonly()
	var out: Array[Dictionary] = []
	for cv in (bp.get("connections", []) as Array):
		if cv is Dictionary:
			out.append((cv as Dictionary).duplicate(true))
	return out


func find_room_path(from_room: String, to_room: String) -> Array[String]:
	## BFS shortest path between any two unlocked rooms (supports non-main hubs like upstairs -> upstairs_left!).
	var unlocked := get_unlocked_rooms()
	if not unlocked.has(from_room) or not unlocked.has(to_room):
		return []
	if from_room == to_room:
		return [from_room]
	var adj: Dictionary = {}
	for r in unlocked:
		adj[r] = []
	for c in get_room_connections():
		var a := String(c.get("a", ""))
		var b := String(c.get("b", ""))
		if adj.has(a) and adj.has(b):
			(adj[a] as Array).append(b)
			(adj[b] as Array).append(a)
	var parent: Dictionary = {from_room: ""}
	var q: Array[String] = [from_room]
	var head := 0
	while head < q.size():
		var u := q[head]
		head += 1
		if u == to_room:
			break
		for v_s in (adj[u] as Array):
			var v := String(v_s)
			if not parent.has(v):
				parent[v] = u
				q.append(v)
	if not parent.has(to_room):
		return []
	var rev: Array[String] = []
	var cur := to_room
	while not cur.is_empty():
		rev.append(cur)
		cur = String(parent.get(cur, ""))
	rev.reverse()
	return rev


func get_room_spec(room_id: String, party_walls: Dictionary = {}) -> Dictionary:
	var unlocked: Array[String] = get_unlocked_rooms()
	var rid := room_id if unlocked.has(room_id) else "main"
	var bp := get_effective_blueprint()
	var site_s := IsleInteriorSpecsScript.canonical_home_site_id(bound_home_id)
	return IsleInteriorSpecsScript.site_room_spec(site_s, rid, {
		"home_stage": stage,
		"blueprint": bp,
		"rooms": rooms,
		"unlocked_rooms": unlocked,
		"party_wall_left": bool(party_walls.get("left", false)),
		"party_wall_right": bool(party_walls.get("right", false)),
		"title_zh": "我的露营帐篷" if bool(bp.get("is_tent", stage <= 0)) else ("我的家 · " + String(ROOM_NAMES_ZH.get(rid, rid))),
	})


func get_room_mask_info(room_id: String) -> Dictionary:
	return IsleInteriorSpecsScript.build_mask_info(get_room_spec(room_id))


func pay_relocation_fee(onboarding: IsleOnboardingScript, wallet: IsleWalletScript, use_miles: bool, nook_miles: IsleNookMilesScript = null) -> Dictionary:
	if onboarding == null or wallet == null:
		return {"ok": false, "reason": "missing_dep"}
	if onboarding.relocation_paid or stage >= 1:
		return {"ok": false, "reason": "already_paid"}
	if use_miles:
		var cost_m := onboarding.relocation_debt_miles
		if not wallet.spend_miles(cost_m):
			return {"ok": false, "reason": "insufficient_miles"}
	else:
		var cost_b := onboarding.relocation_debt_bells
		if not wallet.spend_any(cost_b):
			return {"ok": false, "reason": "insufficient_bells"}
	onboarding.relocation_paid = true
	onboarding.relocation_debt_miles = 0
	onboarding.relocation_debt_bells = 0
	if nook_miles != null:
		nook_miles.record_stat("relocation_paid", 1)
	return {"ok": true, "relocation_paid": true}


func request_house_upgrade(onboarding: IsleOnboardingScript, immediate: bool = false, tile_map: IsleTileMapScript = null, nook_miles: IsleNookMilesScript = null) -> Dictionary:
	var is_hero_h := bound_home_id.strip_edges().is_empty() or bound_home_id == "home_clover"
	if is_hero_h and onboarding != null and onboarding.tent_pending:
		return {"ok": false, "reason": "home_site_missing"}
	if onboarding == null or (is_hero_h and not onboarding.relocation_paid):
		return {"ok": false, "reason": "relocation_unpaid"}
	if renovation != null and (renovation.has_active_project() or renovation.blueprint_rev > 0):
		return {"ok": false, "reason": "renovation_managed_house"}
	if loan_balance > 0:
		return {"ok": false, "reason": "loan_unpaid", "remaining": loan_balance}
	if stage >= 7:
		return {"ok": false, "reason": "max_house_stage"}
	if pending_upgrade_stage > stage:
		return {"ok": false, "reason": "upgrade_already_pending"}
	var next_st := stage + 1
	pending_upgrade_stage = next_st
	if immediate:
		return complete_pending_upgrade(tile_map, nook_miles)
	return {"ok": true, "scheduled_stage": next_st, "next_loan": int(HOUSE_STAGES[next_st]["loan"])}


func _resolve_layout_db(db_ref: IsleContentDBScript = null) -> IsleContentDBScript:
	if db_ref != null:
		_db_ref = db_ref
		return db_ref
	if _db_ref != null:
		return _db_ref
	# Fallback only for standalone legacy migrations when no kernel ContentDB was bound (never pinned statically).
	var tmp := IsleContentDBScript.new()
	tmp.load_all()
	return tmp


func _reanchor_room_wall_items(rid: String, out_items: Array, db_ref: IsleContentDBScript = null, room_d: Dictionary = {}) -> Array:
	if out_items.is_empty():
		return out_items
	var spec := get_room_spec(rid)
	var mask_info := IsleInteriorSpecsScript.build_mask_info(spec)
	var use_db := _resolve_layout_db(db_ref)
	var fixed: Array = []
	for it_v in out_items:
		var it := (it_v as Dictionary).duplicate(true)
		var iid := String(it.get("id", ""))
		if IsleRoomLayoutScript.get_item_place_layer(iid, use_db) == "wall":
			var re := IsleRoomLayoutScript.reanchor_detached_wall_item(it, fixed, mask_info, spec, use_db)
			if bool(re.get("ok", false)):
				it["x2"] = int(re["x2"])
				it["z2"] = int(re["z2"])
			else:
				var evac_meta: Dictionary = _packed_meta(room_d, it)
				var evac := {
					"id": iid,
					"qty": 1,
					"durability": int(it.get("durability", 0)),
					"variant": String(it.get("variant", "")),
					"meta": evac_meta,
				}
				if stage >= 1 and get_storage_used_count() < get_storage_capacity():
					edit_storage().append(evac)
				else:
					migration_overflow.append(evac)
				continue
		fixed.append(it)
	return fixed


func complete_pending_upgrade(tile_map: IsleTileMapScript = null, nook_miles: IsleNookMilesScript = null, db_ref: IsleContentDBScript = null) -> Dictionary:
	if pending_upgrade_stage <= stage or pending_upgrade_stage > 7:
		return {"ok": false, "reason": "no_pending_upgrade"}
	if db_ref != null:
		_db_ref = db_ref
	stage = pending_upgrade_stage
	pending_upgrade_stage = -1
	loan_balance = int(HOUSE_STAGES[stage]["loan"])
	if renovation != null:
		renovation.sync_from_legacy_stage(stage, roof_color)
	for rid in get_unlocked_rooms():
		if not rooms.has(rid):
			rooms[rid] = _default_room_dict(rid)
	# Re-anchor any wall decor onto the newly expanded main room walls (e.g. Tent -> S1 or S1 -> S2)!
	if rooms.has("main"):
		var main_d := rooms["main"] as Dictionary
		var main_items: Array = main_d.get("items", []) as Array
		if not main_items.is_empty():
			main_d["items"] = _reanchor_room_wall_items("main", main_items, db_ref, main_d)
			rooms["main"] = main_d
	if tile_map != null:
		var own_pk := find_own_placement_key(tile_map)
		if not own_pk.is_empty() and tile_map.placements.has(own_pk):
			var p := (tile_map.placements[own_pk] as Dictionary).duplicate(true)
			p["kind"] = "player_house"
			p["house_stage"] = stage
			p["roof_color"] = roof_color
			if not bound_home_id.is_empty() and (bound_home_id != "home_clover" or p.has("home_id")):
				p["home_id"] = bound_home_id
			if renovation != null:
				p["blueprint_rev"] = renovation.blueprint_rev
				p["blueprint"] = get_effective_blueprint()
			tile_map.placements[own_pk] = p
	if nook_miles != null:
		nook_miles.record_stat("homestead_projects_built", 1)
	return {"ok": true, "stage": stage, "loan_balance": loan_balance, "storage_capacity": get_storage_capacity()}


func pay_loan(amount: int, wallet: IsleWalletScript, from_abd: bool = true, nook_miles: IsleNookMilesScript = null) -> Dictionary:
	if wallet == null or amount <= 0:
		return {"ok": false, "reason": "invalid_amount"}
	if loan_balance <= 0:
		return {"ok": false, "reason": "no_loan"}
	var pay := mini(amount, loan_balance)
	if from_abd:
		if wallet.abd_bells < pay:
			return {"ok": false, "reason": "insufficient_abd"}
		wallet.abd_bells -= pay
	else:
		if not wallet.spend_pocket_bells(pay):
			return {"ok": false, "reason": "insufficient_pocket"}
	loan_balance -= pay
	var paid_off := (loan_balance == 0)
	if paid_off and nook_miles != null:
		nook_miles.record_stat("loans_paid", 1)
	return {"ok": true, "paid": pay, "remaining": loan_balance, "paid_off": paid_off}


func pay_loan_any(amount: int, wallet: IsleWalletScript, nook_miles: IsleNookMilesScript = null) -> Dictionary:
	## Atomically deducts a loan payment across Pocket Bells + ABD savings without partial rollback.
	if wallet == null or amount <= 0:
		return {"ok": false, "reason": "invalid_amount"}
	if loan_balance <= 0:
		return {"ok": false, "reason": "no_loan"}
	var pay := mini(amount, loan_balance)
	var avail := wallet.pocket_bells + wallet.abd_bells
	if avail < pay:
		return {"ok": false, "reason": "insufficient_bells", "needed": pay, "available": avail}
	var from_pocket := mini(wallet.pocket_bells, pay)
	var from_abd := pay - from_pocket
	if not wallet.spend_any(pay):
		return {"ok": false, "reason": "insufficient_bells", "needed": pay, "available": avail}
	loan_balance -= pay
	var paid_off := (loan_balance == 0)
	if paid_off and nook_miles != null:
		nook_miles.record_stat("loans_paid", 1)
	return {
		"ok": true,
		"paid": pay,
		"from_pocket": from_pocket,
		"from_abd": from_abd,
		"remaining": loan_balance,
		"paid_off": paid_off,
	}


func buy_storage_upgrade(wallet: IsleWalletScript) -> Dictionary:
	if stage < 7 or loan_balance > 0:
		return {"ok": false, "reason": "need_paid_max_house"}
	if storage_upgrade_tier >= STORAGE_UPGRADES.size():
		return {"ok": false, "reason": "max_storage"}
	var upg := STORAGE_UPGRADES[storage_upgrade_tier]
	var cost := int(upg["cost"])
	if not wallet.spend_any(cost):
		return {"ok": false, "reason": "insufficient_bells"}
	storage_upgrade_tier += 1
	return {"ok": true, "tier": storage_upgrade_tier, "capacity": get_storage_capacity(), "cost": cost}


func buy_independent_storage_upgrade(wallet: IsleWalletScript) -> Dictionary:
	## Independent paid personal storage expansion: works for ANY house (stage >= 1),
	## decoupled from room count, footprint, and unpaid construction loan!
	if wallet == null:
		return {"ok": false, "reason": "missing_dep"}
	if stage <= 0:
		return {"ok": false, "reason": "need_house_for_storage"}
	var cur_cap := get_storage_capacity()
	var next_tier := IsleHouseBlueprintScript.get_next_storage_tier(cur_cap)
	if next_tier.is_empty():
		return {"ok": false, "reason": "max_storage"}
	var cost := int(next_tier["cost"])
	if not wallet.spend_any(cost):
		return {"ok": false, "reason": "insufficient_bells", "cost": cost}
	var new_cap := int(next_tier["capacity"])
	independent_storage_capacity = maxi(independent_storage_capacity, new_cap)
	return {"ok": true, "capacity": get_storage_capacity(), "cost": cost, "label": String(next_tier.get("label", ""))}


static func _tag_meta_with_depositor(meta: Dictionary, depositor_cid: String) -> Dictionary:
	var out := meta.duplicate(true)
	var clean_cid := depositor_cid.strip_edges().to_lower()
	if IslePocketsScript.is_valid_depositor_cid(clean_cid):
		out["deposited_by"] = clean_cid
	return out


func deliver_workbench_item(pockets: IslePocketsScript, db: IsleContentDBScript, iid: String, qty: int, meta: Dictionary, variant: String = "", depositor_cid: String = "") -> String:
	var pocket_meta := IslePocketsScript.strip_depositor_meta(meta)
	if pockets.can_add(iid, qty, variant, pocket_meta) and pockets.add_item(iid, qty, -1, variant, pocket_meta).ok:
		return "pockets"
	var store_meta := _tag_meta_with_depositor(meta, depositor_cid)
	if can_store_item(iid, qty, variant, store_meta, db):
		_append_or_merge_storage(iid, qty, -1, variant, store_meta, db)
		return "storage"
	migration_overflow.append({"id": iid, "qty": qty, "variant": variant, "meta": store_meta.duplicate(true), "durability": -1})
	return "overflow"


func deliver_cooked_item(pockets: IslePocketsScript, db: IsleContentDBScript, iid: String, qty: int, variant: String, meta: Dictionary, depositor_cid: String = "") -> String:
	var pocket_meta := IslePocketsScript.strip_depositor_meta(meta)
	if pockets.can_add(iid, qty, variant, pocket_meta) and pockets.add_item(iid, qty, -1, variant, pocket_meta).ok:
		return "pockets"
	var store_meta := _tag_meta_with_depositor(meta, depositor_cid)
	if is_fridge_eligible_item(iid, db) and get_fridge_used_count() + calc_fridge_slots_needed(iid, qty, variant, store_meta, db) <= FRIDGE_CAPACITY:
		_append_or_merge_fridge(iid, qty, -1, variant, store_meta, db)
		return "fridge"
	if can_store_item(iid, qty, variant, store_meta, db):
		_append_or_merge_storage(iid, qty, -1, variant, store_meta, db)
		return "storage"
	migration_overflow.append({"id": iid, "qty": qty, "variant": variant, "meta": store_meta.duplicate(true), "durability": -1})
	return "overflow"


func _append_or_merge_storage(iid: String, qty: int, durability: int, variant: String, meta: Dictionary, db: IsleContentDBScript) -> void:
	storage_revision += 1
	var norm_meta := IslePocketsScript.normalize_item_meta(iid, meta)
	var lim := db.get_stack_limit(iid) if db != null else 1
	if lim > 1:
		for i in range(storage_items.size()):
			var st := storage_items[i]
			var st_m_raw: Dictionary = st.get("meta", {}) as Dictionary if (st.get("meta") is Dictionary) else {}
			var st_m := IslePocketsScript.normalize_item_meta(iid, st_m_raw)
			if String(st.get("id", "")) == iid and String(st.get("variant", "")) == variant \
				and IslePocketsScript.harbor_gift_metas_stack_compatible(st_m, norm_meta) \
				and IsleFoodEcologyScript.can_merge_fresh_meta(iid, st_m, norm_meta, db):
				st["meta"] = IsleFoodEcologyScript.merge_fresh_meta(iid, st_m, int(st.get("qty", 1)), norm_meta, qty, db)
				st["qty"] = int(st.get("qty", 1)) + qty
				storage_items[i] = st
				return
		storage_items.append({
			"id": iid,
			"qty": qty,
			"durability": durability,
			"variant": variant,
			"meta": norm_meta,
		})
		return
	for _k in range(maxi(1, qty)):
		storage_items.append({
			"id": iid,
			"qty": 1,
			"durability": durability,
			"variant": variant,
			"meta": norm_meta.duplicate(true),
		})


func get_fridge_used_count() -> int:
	return fridge_items.size()


func calc_fridge_slots_needed(iid: String, qty: int, variant: String, meta: Dictionary, db: IsleContentDBScript) -> int:
	if qty <= 0:
		return 0
	var lim := maxi(1, db.get_stack_limit(iid) if db != null else 1)
	var rem := qty
	var norm_meta := IslePocketsScript.normalize_item_meta(iid, meta)
	if lim > 1:
		for ft in fridge_items:
			if rem <= 0:
				break
			var ft_m_raw: Dictionary = ft.get("meta", {}) as Dictionary if (ft.get("meta") is Dictionary) else {}
			var ft_m := IslePocketsScript.normalize_item_meta(iid, ft_m_raw)
			if String(ft.get("id", "")) == iid and String(ft.get("variant", "")) == variant \
				and IslePocketsScript.harbor_gift_metas_stack_compatible(ft_m, norm_meta) \
				and IsleFoodEcologyScript.can_merge_fresh_meta(iid, ft_m, norm_meta, db):
				var room := maxi(0, lim - int(ft.get("qty", 1)))
				rem = maxi(0, rem - room)
	if rem <= 0:
		return 0
	return int(ceil(float(rem) / float(lim)))


func has_placed_fridge(db: IsleContentDBScript, tile_map: IsleTileMapScript = null) -> bool:
	if db == null:
		return false
	for rd_v in rooms.values():
		if not (rd_v is Dictionary):
			continue
		var r_items: Array = (rd_v as Dictionary).get("items", []) as Array
		for it_v in r_items:
			if it_v is Dictionary:
				var iid := String((it_v as Dictionary).get("id", ""))
				if db.item_has_tag(iid, "fridge"):
					return true
	if tile_map != null:
		for pv in tile_map.placements.values():
			if pv is Dictionary and String((pv as Dictionary).get("kind", "")) == "furniture":
				var piid := String((pv as Dictionary).get("item_id", (pv as Dictionary).get("def_id", "")))
				if db.item_has_tag(piid, "fridge"):
					return true
	return false


static func is_fridge_eligible_item(iid: String, db: IsleContentDBScript) -> bool:
	if iid.is_empty() or db == null:
		return false
	if iid == "spoiled_food":
		return true
	if IsleFoodEcologyScript.is_perishable(iid, db):
		return true
	if db.get_edible_stamina(iid) > 0:
		return true
	return db.item_has_tag(iid, "food_prep") or db.item_has_tag(iid, "fresh_raw") or db.item_has_tag(iid, "dish")


func _append_or_merge_fridge(iid: String, qty: int, durability: int, variant: String, meta: Dictionary, db: IsleContentDBScript) -> void:
	var lim := db.get_stack_limit(iid) if db != null else 1
	var rem := qty
	var cur_meta := IslePocketsScript.normalize_item_meta(iid, meta)
	if lim > 1:
		for i in range(fridge_items.size()):
			if rem <= 0:
				break
			var ft := fridge_items[i]
			var ft_m_raw: Dictionary = ft.get("meta", {}) as Dictionary if (ft.get("meta") is Dictionary) else {}
			var ft_m := IslePocketsScript.normalize_item_meta(iid, ft_m_raw)
			if String(ft.get("id", "")) == iid and String(ft.get("variant", "")) == variant \
				and IslePocketsScript.harbor_gift_metas_stack_compatible(ft_m, cur_meta) \
				and IsleFoodEcologyScript.can_merge_fresh_meta(iid, ft_m, cur_meta, db):
				var cur_q := int(ft.get("qty", 1))
				var room := maxi(0, lim - cur_q)
				var add_n := mini(rem, room)
				if add_n > 0:
					var sp_f := IsleFoodEcologyScript.pop_fifo_fresh_meta(iid, cur_meta, rem, add_n, db)
					ft["meta"] = IsleFoodEcologyScript.merge_fresh_meta(iid, ft_m, cur_q, sp_f["taken_meta"] as Dictionary, add_n, db)
					cur_meta = (sp_f["remain_meta"] as Dictionary).duplicate(true)
					ft["qty"] = cur_q + add_n
					fridge_items[i] = ft
					rem -= add_n
	while rem > 0:
		var chunk := mini(rem, lim)
		var sp_e := IsleFoodEcologyScript.pop_fifo_fresh_meta(iid, cur_meta, rem, chunk, db)
		cur_meta = (sp_e["remain_meta"] as Dictionary).duplicate(true)
		fridge_items.append({
			"id": iid,
			"qty": chunk,
			"durability": durability,
			"variant": variant,
			"meta": (sp_e["taken_meta"] as Dictionary).duplicate(true),
		})
		rem -= chunk


func deposit_to_fridge(slot_idx: int, pockets: IslePocketsScript, db: IsleContentDBScript, depositor_cid: String = "") -> Dictionary:
	if pockets == null or db == null:
		return {"ok": false, "reason": "missing_dep"}
	var sd := pockets.get_slot(slot_idx)
	if sd.is_empty():
		return {"ok": false, "reason": "empty_slot"}
	var iid := String(sd.get("id", ""))
	if not is_fridge_eligible_item(iid, db):
		return {"ok": false, "reason": "not_food_for_fridge"}
	var qty := maxi(1, int(sd.get("qty", 1)))
	var variant := String(sd.get("variant", ""))
	var meta: Dictionary = sd.get("meta", {}) as Dictionary if (sd.get("meta") is Dictionary) else {}
	meta = _tag_meta_with_depositor(meta, depositor_cid)
	if IsleFoodEcologyScript.is_perishable(iid, db, meta, variant) and not meta.has("fresh_u"):
		meta = IsleFoodEcologyScript.make_fresh_meta(iid, qty, db, meta)
	if get_fridge_used_count() + calc_fridge_slots_needed(iid, qty, variant, meta, db) > FRIDGE_CAPACITY:
		return {"ok": false, "reason": "fridge_full"}
	pockets.remove_slot(slot_idx, qty)
	_append_or_merge_fridge(iid, qty, int(sd.get("durability", 0)), variant, meta, db)
	return {"ok": true, "item_id": iid, "qty": qty, "deposited_by": String(meta.get("deposited_by", ""))}


func withdraw_from_fridge(fridge_idx: int, qty: int, pockets: IslePocketsScript, db: IsleContentDBScript) -> Dictionary:
	if pockets == null or fridge_idx < 0 or fridge_idx >= fridge_items.size() or qty <= 0:
		return {"ok": false, "reason": "invalid_index"}
	var ft := fridge_items[fridge_idx]
	var iid := String(ft.get("id", ""))
	var have := int(ft.get("qty", 1))
	var take := mini(qty, have)
	var lim := db.get_stack_limit(iid) if db != null else 1
	take = mini(take, lim)
	var variant := String(ft.get("variant", ""))
	var f_meta: Dictionary = ft.get("meta", {}) as Dictionary if (ft.get("meta") is Dictionary) else {}
	var sp := IsleFoodEcologyScript.pop_fifo_fresh_meta(iid, f_meta, have, take, db)
	var taken_m: Dictionary = IslePocketsScript.strip_depositor_meta(sp["taken_meta"] as Dictionary)
	if not pockets.can_add(iid, take, variant, taken_m):
		return {"ok": false, "reason": "pocket_full"}
	pockets.add_item(iid, take, int(ft.get("durability", -1)), variant, taken_m)
	if have == take:
		fridge_items.remove_at(fridge_idx)
	else:
		ft["qty"] = have - take
		ft["meta"] = (sp["remain_meta"] as Dictionary).duplicate(true)
		fridge_items[fridge_idx] = ft
	return {"ok": true, "item_id": iid, "qty": take}


static func _is_key_item(iid: String, db: IsleContentDBScript) -> bool:
	## Decouples progression/quest key items from 0G "no_sell"/"keepsake" furniture so keepsakes stay storable & placeable.
	if db == null or iid.is_empty():
		return false
	if db.item_has_tag(iid, "key_item"):
		return true
	if db.item_has_tag(iid, "keepsake") or db.item_has_tag(iid, "no_sell") or db.item_has_tag(iid, "ugc"):
		return false
	if db.item_has_tag(iid, "onboarding") or db.item_has_tag(iid, "quest") or db.item_has_tag(iid, "kit") \
		or db.item_has_tag(iid, "tent_kit") or db.item_has_tag(iid, "cabin_kit") \
		or db.item_has_tag(iid, "terminal") or db.item_has_tag(iid, "bulletin") or db.item_has_tag(iid, "flagpole") \
		or db.item_has_tag(iid, "nmt") or (db.item_has_tag(iid, "tree") and db.item_has_tag(iid, "plantable")):
		return true
	return false


func deposit_from_pocket(slot_idx: int, pockets: IslePocketsScript, db: IsleContentDBScript, depositor_cid: String = "") -> Dictionary:
	if db != null:
		_db_ref = db
	if pockets == null:
		return {"ok": false, "reason": "missing_dep"}
	if get_storage_capacity() <= 0:
		return {"ok": false, "reason": "need_house_for_storage"}
	var sd := pockets.get_slot(slot_idx)
	if sd.is_empty():
		return {"ok": false, "reason": "empty_slot"}
	var iid := String(sd.get("id", ""))
	if db != null and _is_key_item(iid, db):
		return {"ok": false, "reason": "cannot_store_key_item"}
	var qty := maxi(1, int(sd.get("qty", 1)))
	var variant := String(sd.get("variant", ""))
	var meta: Dictionary = sd.get("meta", {}) as Dictionary if (sd.get("meta") is Dictionary) else {}
	meta = _tag_meta_with_depositor(meta, depositor_cid)
	if not can_store_item(iid, qty, variant, meta, db):
		return {"ok": false, "reason": "storage_full"}
	pockets.remove_slot(slot_idx, qty)
	_append_or_merge_storage(iid, qty, int(sd.get("durability", 0)), variant, meta, db)
	return {"ok": true, "item_id": iid, "qty": qty, "deposited_by": String(meta.get("deposited_by", ""))}


func withdraw_to_pocket(storage_idx: int, qty: int, pockets: IslePocketsScript, db: IsleContentDBScript) -> Dictionary:
	if db != null:
		_db_ref = db
	if pockets == null:
		return {"ok": false, "reason": "missing_dep"}
	if storage_idx < 0 or storage_idx >= storage_items.size() or qty <= 0:
		return {"ok": false, "reason": "invalid_index"}
	var st := storage_items[storage_idx]
	var iid := String(st.get("id", ""))
	var have := maxi(1, int(st.get("qty", 1)))
	var take := mini(qty, have)
	var lim := db.get_stack_limit(iid) if db != null else 1
	take = mini(take, lim)
	var variant := String(st.get("variant", ""))
	var st_meta: Dictionary = st.get("meta", {}) as Dictionary if (st.get("meta") is Dictionary) else {}
	var sp := IsleFoodEcologyScript.pop_fifo_fresh_meta(iid, st_meta, have, take, db)
	var taken_m: Dictionary = IslePocketsScript.strip_depositor_meta(sp["taken_meta"] as Dictionary)
	if not pockets.can_add(iid, take, variant, taken_m):
		return {"ok": false, "reason": "pocket_full"}
	pockets.add_item(iid, take, int(st.get("durability", -1)), variant, taken_m)
	storage_revision += 1
	if have == take:
		storage_items.remove_at(storage_idx)
	else:
		st["qty"] = have - take
		st["meta"] = (sp["remain_meta"] as Dictionary).duplicate(true)
		storage_items[storage_idx] = st
	return {"ok": true, "item_id": iid, "qty": take}


# A placed fixture has a room UID. Carry its non-default switches with the
# stored item until the next placement assigns a new UID.
const SWITCHES := {"lamp_states": "lamp_on", "hearth_states": "hearth_lit"}


static func _packed_meta(room: Dictionary, item: Dictionary) -> Dictionary:
	var raw_meta: Variant = item.get("meta", {})
	var meta: Dictionary = (raw_meta as Dictionary).duplicate(true) if (raw_meta is Dictionary) else {}
	# Strip commerce listing & stall tags when returning placed items to pockets/storage (parity with IslePlayerCommerce.strip_sale_meta_for_pocket).
	meta.erase("sale")
	meta.erase("stall")
	meta.erase("for_sale")
	meta.erase("sale_price")
	var uid := String(item.get("uid", ""))
	if not uid.is_empty():
		for key in SWITCHES:
			if not room.get(key, {}).get(uid, true):
				meta[SWITCHES[key]] = false
	return meta


static func surface_indices(items: Array, index: int, db: IsleContentDBScript) -> Array[int]:
	var indices: Array[int] = []
	var host: Dictionary = items[index]
	if not IsleRoomLayoutScript.item_is_table_host(host.id, db):
		return indices
	var bounds := Rect2i(Vector2i(host.x2, host.z2), IsleRoomLayoutScript.get_item_footprint(host.id, db, host.get("rot", 0)))
	for j in items.size():
		var item: Dictionary = items[j]
		if j == index or IsleRoomLayoutScript.get_item_place_layer(item.id, db) != "surface":
			continue
		var size := IsleRoomLayoutScript.get_item_footprint(item.id, db, item.get("rot", 0))
		if bounds.intersects(Rect2i(Vector2i(item.x2, item.z2), size)):
			indices.append(j)
	return indices


func set_runtime_occupied_uid(room_id: String, uid: String, occupied: bool) -> void:
	## Pure runtime seat/dining occupancy registration (never persisted to save).
	if room_id.is_empty() or uid.is_empty():
		return
	var rmap: Dictionary = (_runtime_occupied_uids.get(room_id, {}) as Dictionary)
	if occupied:
		rmap[uid] = true
		_runtime_occupied_uids[room_id] = rmap
	else:
		rmap.erase(uid)
		if rmap.is_empty():
			_runtime_occupied_uids.erase(room_id)
		else:
			_runtime_occupied_uids[room_id] = rmap


func clear_runtime_occupied_uids(room_id: String = "") -> void:
	if room_id.is_empty():
		_runtime_occupied_uids.clear()
	else:
		_runtime_occupied_uids.erase(room_id)


func room_item_group_indices(r_items: Array, idx: int, db: IsleContentDBScript) -> Array[int]:
	## Whole surface-hosting group (walks upward to carrying table root if idx sits atop one,
	## then collects root + all stacked surface children).
	if idx < 0 or idx >= r_items.size():
		return []
	var root := idx
	if db != null:
		for hi in range(r_items.size()):
			if hi == idx:
				continue
			if surface_indices(r_items, hi, db).has(idx):
				root = hi
				break
	var out: Array[int] = [root]
	if db != null:
		for cj in surface_indices(r_items, root, db):
			if not out.has(cj):
				out.append(cj)
	return out


func is_room_item_group_occupied(room_id: String, r_items: Array, idx: int, db: IsleContentDBScript, op: Dictionary = {}) -> bool:
	for gi in room_item_group_indices(r_items, idx, db):
		if is_room_item_occupied(room_id, r_items[gi] as Dictionary, op):
			return true
	return false


func is_room_rect_occupied(
	room_id: String,
	r_items: Array,
	iid: String,
	x2: int,
	z2: int,
	rot: int,
	db: IsleContentDBScript,
	ignore_uid: String = "",
	op: Dictionary = {}
) -> bool:
	if db == null or iid.is_empty():
		return false
	var cand_layer := IsleRoomLayoutScript.get_item_place_layer(iid, db)
	if cand_layer in ["rug", "wall"]:
		return false
	var cand_rect := Rect2i(Vector2i(x2, z2), IsleRoomLayoutScript.get_item_footprint(iid, db, rot))
	for j in range(r_items.size()):
		var ex := r_items[j] as Dictionary
		var ex_uid := String(ex.get("uid", ""))
		if not ignore_uid.is_empty() and ex_uid == ignore_uid:
			continue
		var ex_iid := String(ex.get("id", ""))
		if IsleRoomLayoutScript.get_item_place_layer(ex_iid, db) in ["rug", "wall"]:
			continue
		var ex_rect := Rect2i(Vector2i(int(ex.get("x2", 0)), int(ex.get("z2", 0))), IsleRoomLayoutScript.get_item_footprint(ex_iid, db, int(ex.get("rot", 0))))
		if cand_rect.intersects(ex_rect) and is_room_item_group_occupied(room_id, r_items, j, db, op):
			return true
	return false


func is_room_item_occupied(room_id: String, item: Dictionary, op: Dictionary = {}) -> bool:
	## G1 occupied lock: true if seat/furniture is actively occupied or dish has served_portions > 0.
	if item.is_empty():
		return false
	var uid := String(item.get("uid", ""))
	if not uid.is_empty():
		var rmap_v: Variant = _runtime_occupied_uids.get(room_id, null)
		if rmap_v is Dictionary and bool((rmap_v as Dictionary).get(uid, false)):
			return true
		if not op.is_empty():
			if String(op.get("occupied_seat_uid", "")) == uid:
				return true
			var occ_v: Variant = op.get("occupied_uids", null)
			if occ_v is Array and (occ_v as Array).has(uid):
				return true
			if occ_v is Dictionary and bool((occ_v as Dictionary).get(uid, false)):
				return true
	var meta_v: Variant = item.get("meta", null)
	if meta_v is Dictionary:
		var md := meta_v as Dictionary
		if int(md.get("served_portions", 0)) > 0:
			return true
		if bool(md.get("occupied", false)) or bool(md.get("dining_active", false)):
			return true
		if not String(md.get("occupied_by", "")).strip_edges().is_empty():
			return true
	return false


func find_room_item(room_id: String, uid: String) -> Dictionary:
	if not rooms.has(room_id) or uid.is_empty():
		return {}
	var rd := rooms[room_id] as Dictionary
	var r_items: Array = rd.get("items", []) as Array
	var idx := _find_room_item_index(r_items, uid)
	if idx < 0:
		return {}
	return (r_items[idx] as Dictionary).duplicate(true)


func update_room_item_meta(room_id: String, uid: String, new_meta: Dictionary) -> bool:
	if not rooms.has(room_id) or uid.is_empty():
		return false
	var rd := rooms[room_id] as Dictionary
	var r_items: Array = rd.get("items", []) as Array
	var idx := _find_room_item_index(r_items, uid)
	if idx < 0:
		return false
	var cur := (r_items[idx] as Dictionary).duplicate(true)
	cur["meta"] = new_meta.duplicate(true)
	r_items[idx] = cur
	rd["items"] = r_items
	rooms[room_id] = rd
	return true


func count_total_placed_furniture() -> int:
	var n := 0
	for rv in rooms.values():
		if rv is Dictionary:
			n += ((rv as Dictionary).get("items", []) as Array).size()
	return n


func count_placed_bed_and_light(db: IsleContentDBScript = null) -> int:
	var has_bed := false
	var has_light := false
	for rv in rooms.values():
		if not (rv is Dictionary):
			continue
		var it_v: Variant = (rv as Dictionary).get("items", [])
		if not (it_v is Array):
			continue
		for item_v in it_v as Array:
			if not (item_v is Dictionary):
				continue
			var iid := String((item_v as Dictionary).get("id", ""))
			if iid == "camp_cot" or (db != null and db.item_has_tag(iid, "bed")) or iid.find("bed") >= 0:
				has_bed = true
			if iid == "camp_lantern" or (db != null and db.item_has_tag(iid, "light")) or iid.find("lamp") >= 0 or iid.find("lantern") >= 0:
				has_light = true
			if has_bed and has_light:
				return 2
	return (1 if has_bed else 0) + (1 if has_light else 0)


static func is_explicitly_user_locked(entry: Dictionary) -> bool:
	## Explicit user lock only — never blocks displaying gifted/keepsake furniture (`gift_from`) indoors!
	if entry.is_empty():
		return false
	if bool(entry.get("locked", false)):
		return true
	var md: Variant = entry.get("meta", null)
	return (md is Dictionary) and bool((md as Dictionary).get("locked", false))


func apply_interior_op(
	op: Dictionary,
	pockets: IslePocketsScript,
	db: IsleContentDBScript,
	player_cell2: Vector2i = Vector2i(99999, 99999),
	tile_map: IsleTileMapScript = null,
	nook_miles: IsleNookMilesScript = null
) -> Dictionary:
	## Unified atomic 3D room mutation engine (place / move / stow / set_theme / set_floor_pattern / set_roof_color).
	## Validates every spatial invariant through IsleRoomLayout.can_place BEFORE mutating storage/pockets!
	if db != null:
		_db_ref = db
	var kind := String(op.get("kind", "")).strip_edges().to_lower()
	var room_id := String(op.get("room_id", "main"))

	if kind == "set_roof_color":
		if stage <= 0:
			return {"ok": false, "reason": "need_house_for_cosmetic"}
		if renovation != null and renovation.is_under_construction():
			return {"ok": false, "reason": "project_under_construction"}
		var col := String(op.get("roof_color", "")).strip_edges().to_lower()
		if not VALID_ROOF_COLORS.has(col):
			return {"ok": false, "reason": "invalid_roof_color"}
		roof_color = col
		if renovation != null and not renovation.current_blueprint.is_empty():
			var ext_d: Dictionary = (renovation.current_blueprint.get("exterior", {}) as Dictionary).duplicate(true)
			ext_d["roof_color"] = roof_color
			renovation.current_blueprint["exterior"] = ext_d
			if renovation.blueprint_rev > 0:
				renovation.blueprint_rev += 1
			renovation.invalidate_cache()
		if tile_map != null:
			if renovation != null:
				renovation.sync_tile_map_house_meta(tile_map, stage, roof_color, self)
			else:
				var own_pk_rc := find_own_placement_key(tile_map)
				if not own_pk_rc.is_empty() and tile_map.placements.has(own_pk_rc):
					var p := (tile_map.placements[own_pk_rc] as Dictionary).duplicate(true)
					if String(p.get("kind", "")) == "player_house":
						p["roof_color"] = roof_color
						tile_map.placements[own_pk_rc] = p
		return {"ok": true, "roof_color": roof_color}

	if not get_unlocked_rooms().has(room_id):
		return {"ok": false, "reason": "room_locked"}
	if not rooms.has(room_id):
		rooms[room_id] = _default_room_dict(room_id)
	var room_d := rooms[room_id] as Dictionary
	var r_items: Array = room_d.get("items", []) as Array

	if kind == "set_theme":
		if stage <= 0:
			return {"ok": false, "reason": "tent_fixed_shell"}
		var th_id := String(op.get("theme", ""))
		if not _rsb().has_theme_id(th_id):
			return {"ok": false, "reason": "invalid_theme"}
		room_d["theme"] = th_id
		rooms[room_id] = room_d
		if renovation != null and renovation.current_blueprint.get("rooms") is Dictionary:
			var bp_rooms := renovation.current_blueprint["rooms"] as Dictionary
			if bp_rooms.has(room_id) and bp_rooms[room_id] is Dictionary:
				var rbp := (bp_rooms[room_id] as Dictionary).duplicate(true)
				rbp["theme"] = th_id
				bp_rooms[room_id] = rbp
				renovation.invalidate_cache()
		return {"ok": true, "room_id": room_id, "theme": th_id}

	if kind == "set_floor_pattern":
		if stage <= 0:
			return {"ok": false, "reason": "tent_fixed_shell"}
		var pat := int(op.get("floor_pattern", -1))
		if pat < -1 or pat >= IsleInteriorSpecsScript.FLOOR_LAYING_KEYS.size():
			return {"ok": false, "reason": "invalid_floor_pattern"}
		room_d["floor_pattern"] = pat
		rooms[room_id] = room_d
		if renovation != null and renovation.current_blueprint.get("rooms") is Dictionary:
			var bp_rooms := renovation.current_blueprint["rooms"] as Dictionary
			if bp_rooms.has(room_id) and bp_rooms[room_id] is Dictionary:
				var rbp := (bp_rooms[room_id] as Dictionary).duplicate(true)
				rbp["floor_pattern"] = pat
				bp_rooms[room_id] = rbp
				renovation.invalidate_cache()
		return {"ok": true, "room_id": room_id, "floor_pattern": pat}

	var mask_info := get_room_mask_info(room_id)

	if kind == "place":
		var src := String(op.get("source", "pocket")) # "storage" | "pocket"
		var sidx := int(op.get("source_idx", -1))
		var x2 := int(op.get("x2", 0))
		var z2 := int(op.get("z2", 0))
		var rot := posmod(int(op.get("rot", 0)), 360)
		var entry: Dictionary = {}
		if src == "storage":
			if sidx < 0 or sidx >= storage_items.size():
				return {"ok": false, "reason": "invalid_storage_index"}
			entry = storage_items[sidx]
		elif src == "pocket":
			if pockets == null:
				return {"ok": false, "reason": "missing_pockets"}
			entry = pockets.get_slot(sidx)
			if entry.is_empty():
				return {"ok": false, "reason": "empty_slot"}
		else:
			return {"ok": false, "reason": "invalid_source"}

		var iid := String(entry.get("id", ""))
		if not _is_decoratable_item(iid, db):
			return {"ok": false, "reason": "not_decoratable"}

		var is_serving_dish := (op.get("meta_patch") is Dictionary and (op.get("meta_patch") as Dictionary).has("served_portions"))
		if not is_serving_dish and is_room_rect_occupied(room_id, r_items, iid, x2, z2, rot, db, "", op):
			return {"ok": false, "reason": "occupied", "label": "桌面或物件正在使用中，无法摆放"}

		var check := IsleRoomLayoutScript.can_place(r_items, mask_info, iid, x2, z2, rot, db, "", player_cell2)
		if not bool(check.get("ok", false)):
			return check

		var var_s := String(entry.get("variant", ""))
		var raw_meta: Dictionary = entry.get("meta", {}) as Dictionary if (entry.get("meta") is Dictionary) else {}
		var meta_d: Dictionary = raw_meta.duplicate(true)
		var dur := int(entry.get("durability", 0))
		# Deduct 1 from source AFTER full validation, splitting FIFO freshness for stacked items/dishes!
		if src == "storage":
			storage_revision += 1
			var have := maxi(1, int(entry.get("qty", 1)))
			var sp_s := IsleFoodEcologyScript.pop_fifo_fresh_meta(iid, raw_meta, have, 1, db)
			meta_d = (sp_s["taken_meta"] as Dictionary).duplicate(true)
			if have <= 1:
				storage_items.remove_at(sidx)
			else:
				entry["qty"] = have - 1
				entry["meta"] = (sp_s["remain_meta"] as Dictionary).duplicate(true)
				storage_items[sidx] = entry
		else:
			var have_p := maxi(1, int(entry.get("qty", 1)))
			var rm_res: Dictionary = pockets.remove_slot(sidx, 1)
			if not bool(rm_res.get("ok", false)):
				return {"ok": false, "reason": String(rm_res.get("reason", "remove_failed"))}
			var rm_d: Variant = rm_res.get("removed", {})
			var rm_meta: Dictionary = ((rm_d as Dictionary).get("meta", {}) as Dictionary).duplicate(true) if (rm_d is Dictionary and (rm_d as Dictionary).get("meta") is Dictionary) else raw_meta.duplicate(true)
			if have_p > 1:
				meta_d = rm_meta
			else:
				var sp_p := IsleFoodEcologyScript.pop_fifo_fresh_meta(iid, rm_meta, 1, 1, db)
				meta_d = (sp_p["taken_meta"] as Dictionary).duplicate(true)

		var patch_v: Variant = op.get("meta_patch", null)
		if patch_v is Dictionary:
			for pk_m in (patch_v as Dictionary).keys():
				meta_d[pk_m] = (patch_v as Dictionary)[pk_m]

		if IsleHabitatsScript.is_enclosure_item(iid, db) or meta_d.has("habitat_kind"):
			meta_d = IsleHabitatsScript.init_habitat_meta(iid, meta_d, db)

		_furn_seq += 1
		var rec := {
			"uid": "rf_%04d" % _furn_seq,
			"id": iid,
			"x2": x2,
			"z2": z2,
			"rot": rot,
			"variant": var_s,
			"durability": dur,
			"meta": meta_d,
		}
		for key in SWITCHES:
			var field: String = SWITCHES[key]
			if meta_d.get(field) == false:
				if not room_d.has(key):
					room_d[key] = {}
				room_d[key][rec.uid] = false
			meta_d.erase(field)
		r_items.append(rec)
		room_d["items"] = r_items
		rooms[room_id] = room_d
		if nook_miles != null:
			var total_decor := count_total_placed_furniture()
			if tile_map != null:
				for pv_o in tile_map.placements.values():
					if pv_o is Dictionary and String((pv_o as Dictionary).get("kind", "")) in ["furniture", "fence"]:
						total_decor += 1
			nook_miles.set_stat_max("decor_placed_peak", total_decor)
			var bed_lamp_n := count_placed_bed_and_light(db)
			if bed_lamp_n > 0:
				nook_miles.set_stat_max("home_bed_lamp_placed", bed_lamp_n)
		return {"ok": true, "placed": rec, "layer": check.get("layer", "floor"), "host_uid": check.get("host_uid", "")}

	if kind == "move":
		var uid := String(op.get("uid", ""))
		var idx := _find_room_item_index(r_items, uid)
		if idx < 0:
			return {"ok": false, "reason": "not_found"}
		var cur := r_items[idx] as Dictionary
		var iid := String(cur.get("id", ""))
		if is_room_item_group_occupied(room_id, r_items, idx, db, op):
			return {"ok": false, "reason": "occupied", "label": "使用中无法移动"}
		var old_x2 := int(cur.get("x2", 0))
		var old_z2 := int(cur.get("z2", 0))
		var old_rot := posmod(int(cur.get("rot", 0)), 360)
		var nx2 := int(op.get("x2", old_x2))
		var nz2 := int(op.get("z2", old_z2))
		var nrot := posmod(int(op.get("rot", old_rot)), 360)
		if is_room_rect_occupied(room_id, r_items, iid, nx2, nz2, nrot, db, uid, op):
			return {"ok": false, "reason": "occupied", "label": "目标位置有正在使用中的物件"}
		var check := IsleRoomLayoutScript.can_place(r_items, mask_info, iid, nx2, nz2, nrot, db, uid, player_cell2)
		if not bool(check.get("ok", false)):
			return check

		# If moving a table host, carry all stacked surface items atop its old footprint atomically!
		var carried_plan: Array[Dictionary] = []
		if IsleRoomLayoutScript.item_is_table_host(iid, db):
			var old_fp := IsleRoomLayoutScript.get_item_footprint(iid, db, old_rot)
			var new_fp := IsleRoomLayoutScript.get_item_footprint(iid, db, nrot)
			var delta_rot := posmod(nrot - old_rot, 360)
			var dx := nx2 - old_x2
			var dz := nz2 - old_z2
			var carried_indices := surface_indices(r_items, idx, db)
			var carried_uid_set := {}
			for j in carried_indices:
				carried_uid_set[r_items[j].uid] = true

			if not carried_indices.is_empty():
				var sim_items: Array = []
				for j in range(r_items.size()):
					if j == idx:
						var moved_tbl := cur.duplicate(true)
						moved_tbl["x2"] = nx2
						moved_tbl["z2"] = nz2
						moved_tbl["rot"] = nrot
						sim_items.append(moved_tbl)
					elif not carried_uid_set.has(String((r_items[j] as Dictionary).get("uid", ""))):
						sim_items.append(r_items[j])
				var old_cx := float(old_x2) + float(old_fp.x) * 0.5
				var old_cz := float(old_z2) + float(old_fp.y) * 0.5
				var new_cx := float(nx2) + float(new_fp.x) * 0.5
				var new_cz := float(nz2) + float(new_fp.y) * 0.5
				for cj in carried_indices:
					var sj := r_items[cj] as Dictionary
					var siid := String(sj.get("id", ""))
					var suid := String(sj.get("uid", ""))
					var sx2 := int(sj.get("x2", 0))
					var sz2 := int(sj.get("z2", 0))
					var srot := posmod(int(sj.get("rot", 0)), 360)
					var snrot := posmod(srot + delta_rot, 360)
					var sfp_old := IsleRoomLayoutScript.get_item_footprint(siid, db, srot)
					var sfp_new := IsleRoomLayoutScript.get_item_footprint(siid, db, snrot)
					var snx2 := sx2 + dx
					var snz2 := sz2 + dz
					if delta_rot != 0:
						var rx := (float(sx2) + float(sfp_old.x) * 0.5) - old_cx
						var rz := (float(sz2) + float(sfp_old.y) * 0.5) - old_cz
						var rad := deg_to_rad(float(delta_rot))
						var cs := cos(rad)
						var sn := sin(rad)
						var rrx := rx * cs + rz * sn
						var rrz := -rx * sn + rz * cs
						snx2 = clampi(int(roundf(new_cx + rrx - float(sfp_new.x) * 0.5)), nx2, nx2 + maxi(0, new_fp.x - sfp_new.x))
						snz2 = clampi(int(roundf(new_cz + rrz - float(sfp_new.y) * 0.5)), nz2, nz2 + maxi(0, new_fp.y - sfp_new.y))
					var s_chk := IsleRoomLayoutScript.can_place(sim_items, mask_info, siid, snx2, snz2, snrot, db, suid, player_cell2)
					if not bool(s_chk.get("ok", false)):
						return s_chk
					var sim_s := sj.duplicate(true)
					sim_s["x2"] = snx2
					sim_s["z2"] = snz2
					sim_s["rot"] = snrot
					sim_items.append(sim_s)
					carried_plan.append({"idx": cj, "uid": suid, "x2": snx2, "z2": snz2, "rot": snrot})

		cur["x2"] = nx2
		cur["z2"] = nz2
		cur["rot"] = nrot
		r_items[idx] = cur
		var carried_uids: Array[String] = []
		for cp in carried_plan:
			var cj := int(cp["idx"])
			var sj := r_items[cj] as Dictionary
			sj["x2"] = int(cp["x2"])
			sj["z2"] = int(cp["z2"])
			sj["rot"] = int(cp["rot"])
			r_items[cj] = sj
			carried_uids.append(String(cp["uid"]))
		room_d["items"] = r_items
		rooms[room_id] = room_d
		if tile_map != null:
			var comm_mv := load("res://scripts/isle/facilities/isle_player_commerce.gd") as Script
			var eff_hid_mv := bound_home_id.strip_edges() if not bound_home_id.strip_edges().is_empty() else "home_clover"
			if comm_mv != null:
				comm_mv.call(
					"relocate_pins_for_indoor_host",
					tile_map,
					eff_hid_mv,
					room_id,
					uid,
					iid,
					old_x2,
					old_z2,
					old_rot,
					nx2,
					nz2,
					nrot,
					mask_info,
					db
				)
		return {"ok": true, "moved": cur, "rot": nrot, "carried_uids": carried_uids}

	if kind == "stow":
		var uid := String(op.get("uid", ""))
		var idx := _find_room_item_index(r_items, uid)
		if idx < 0:
			return {"ok": false, "reason": "not_found"}
		var cur := r_items[idx] as Dictionary
		var iid := String(cur.get("id", ""))
		var var_s := String(cur.get("variant", ""))
		var meta_d := _packed_meta(room_d, cur)
		var dur := int(cur.get("durability", 0))
		var prefer_pocket := bool(op.get("prefer_pocket", false))

		# Check stacked surface items on a table host: pre-validate occupancy (whole group!), habitat contents, & capacity BEFORE mutating!
		if is_room_item_group_occupied(room_id, r_items, idx, db, op):
			return {"ok": false, "reason": "occupied", "label": "使用中无法收起"}
		var stacked_indices := surface_indices(r_items, idx, db)
		var all_indices: Array[int] = [idx]
		for sj_idx in stacked_indices:
			all_indices.append(sj_idx)
		for chk_idx in all_indices:
			var it_chk := r_items[chk_idx] as Dictionary
			if is_room_item_occupied(room_id, it_chk, op):
				return {"ok": false, "reason": "occupied", "label": "使用中无法收起"}
			var chk_meta_v: Variant = it_chk.get("meta", {})
			var chk_meta: Dictionary = (chk_meta_v as Dictionary) if (chk_meta_v is Dictionary) else {}
			if IsleHabitatsScript.is_habitat_non_empty(chk_meta):
				return {"ok": false, "reason": "habitat_not_empty", "label": "请先取出生态缸里的生物"}

		var prefer_pocket_eff := prefer_pocket or (stage <= 0)
		var has_storage_cap := get_storage_capacity() > 0
		var storage_free := maxi(0, get_storage_capacity() - get_storage_used_count()) if has_storage_cap else 0
		var pocket_free := 0
		if pockets != null:
			for pi in range(pockets.slots.size()):
				if (pockets.slots[pi] as Dictionary).is_empty():
					pocket_free += 1

		var plan_entries: Array[Dictionary] = []
		var sim_st_free := storage_free
		var sim_pk_free := pocket_free
		for a_idx in all_indices:
			var it_a := r_items[a_idx] as Dictionary
			var aiid := String(it_a.get("id", ""))
			var avar := String(it_a.get("variant", ""))
			var ameta := _packed_meta(room_d, it_a)
			var adur := int(it_a.get("durability", 0))
			var st_slots := calc_storage_slots_needed(aiid, 1, avar, ameta, db) if has_storage_cap else 999999
			var can_st := has_storage_cap and (st_slots <= sim_st_free)
			var can_pk := pockets != null and ((sim_pk_free >= 1) or (all_indices.size() == 1 and pockets.can_add(aiid, 1, avar, ameta)))
			var chosen := ""
			if not prefer_pocket_eff:
				if can_st:
					chosen = "storage"
					sim_st_free -= st_slots
				elif can_pk:
					chosen = "pocket"
					if sim_pk_free > 0:
						sim_pk_free -= 1
			else:
				if can_pk:
					chosen = "pocket"
					if sim_pk_free > 0:
						sim_pk_free -= 1
				elif can_st:
					chosen = "storage"
					sim_st_free -= st_slots
			if chosen.is_empty():
				if stacked_indices.size() > 0:
					return {"ok": false, "reason": "table_has_surface_items", "label": "请先收起桌面摆件"}
				return {"ok": false, "reason": "storage_and_pocket_full"}
			plan_entries.append({
				"idx": a_idx, "uid": String(it_a.get("uid", "")), "id": aiid,
				"variant": avar, "meta": ameta, "dur": adur, "dest": chosen,
				"x2": int(it_a.get("x2", 0)), "z2": int(it_a.get("z2", 0)), "rot": int(it_a.get("rot", 0)),
			})

		var dest := String(plan_entries[0]["dest"])
		var stowed_surface: Array[Dictionary] = []
		var remove_indices: Array[int] = []
		for pe_i in range(plan_entries.size()):
			var pe := plan_entries[pe_i]
			var pe_dest := String(pe["dest"])
			if pe_dest == "storage":
				_append_or_merge_storage(String(pe["id"]), 1, int(pe["dur"]), String(pe["variant"]), pe["meta"] as Dictionary, db)
			else:
				pockets.add_item(String(pe["id"]), 1, int(pe["dur"]) if int(pe["dur"]) > 0 else -1, String(pe["variant"]), pe["meta"] as Dictionary)
			remove_indices.append(int(pe["idx"]))
			if pe_i > 0:
				stowed_surface.append({
					"uid": String(pe["uid"]),
					"id": String(pe["id"]),
					"x2": int(pe["x2"]),
					"z2": int(pe["z2"]),
					"rot": int(pe["rot"]),
					"variant": String(pe["variant"]),
					"dest": pe_dest,
				})
		remove_indices.sort()
		for ri in range(remove_indices.size() - 1, -1, -1):
			var removed: Dictionary = r_items[remove_indices[ri]]
			for key in SWITCHES:
				room_d.get(key, {}).erase(removed.uid)
			r_items.remove_at(remove_indices[ri])
		room_d["items"] = r_items
		rooms[room_id] = room_d
		if tile_map != null:
			var comm_st := load("res://scripts/isle/facilities/isle_player_commerce.gd") as Script
			var eff_hid_st := bound_home_id.strip_edges() if not bound_home_id.strip_edges().is_empty() else "home_clover"
			if comm_st != null:
				for pe_c in plan_entries:
					comm_st.call("clear_pins_for_indoor_item_or_host", tile_map, eff_hid_st, room_id, pe_c, db)
		return {"ok": true, "item_id": iid, "dest": dest, "variant": var_s, "stowed_surface": stowed_surface}

	return {"ok": false, "reason": "unknown_interior_op"}


func _is_decoratable_item(iid: String, db: IsleContentDBScript) -> bool:
	if iid.is_empty():
		return false
	if db == null or not db.has_item(iid):
		return false
	if _is_key_item(iid, db):
		return false
	var cat := db.get_item_category(iid)
	return not db.get_item(iid).has("infra_kind") and cat in ["furniture", "fish", "bug", "sea", "flower"]


func _find_room_item_index(r_items: Array, uid: String) -> int:
	for i in range(r_items.size()):
		if String((r_items[i] as Dictionary).get("uid", "")) == uid:
			return i
	return -1


# Backwards-compatible convenience wrappers delegating to unified apply_interior_op
func place_furniture_in_room(room_id: String, slot_idx: int, gx: int, gz: int, pockets: IslePocketsScript, db: IsleContentDBScript, nook_miles: IsleNookMilesScript = null) -> Dictionary:
	var x2 := (gx - 4) * 2
	var z2 := (gz - 4) * 2
	return apply_interior_op({"kind": "place", "room_id": room_id, "source": "pocket", "source_idx": slot_idx, "x2": x2, "z2": z2, "rot": 0}, pockets, db, Vector2i(99999, 99999), null, nook_miles)


func rotate_room_furniture(room_id: String, furn_uid: String, db: IsleContentDBScript = null, tile_map: IsleTileMapScript = null) -> Dictionary:
	if not rooms.has(room_id):
		return {"ok": false, "reason": "room_locked"}
	var room_d := rooms[room_id] as Dictionary
	var r_items: Array = room_d.get("items", []) as Array
	var idx := _find_room_item_index(r_items, furn_uid)
	if idx < 0:
		return {"ok": false, "reason": "not_found"}
	var cur := r_items[idx] as Dictionary
	var next_rot := posmod(int(cur.get("rot", 0)) + 90, 360)
	return apply_interior_op({"kind": "move", "room_id": room_id, "uid": furn_uid, "x2": int(cur.get("x2", 0)), "z2": int(cur.get("z2", 0)), "rot": next_rot}, null, db, Vector2i(99999, 99999), tile_map)


func stow_room_furniture(room_id: String, furn_uid: String, pockets: IslePocketsScript, db: IsleContentDBScript = null) -> Dictionary:
	return apply_interior_op({"kind": "stow", "room_id": room_id, "uid": furn_uid}, pockets, db)


func to_dict() -> Dictionary:
	return {
		"_v": 2,
		"stage": stage,
		"loan_balance": loan_balance,
		"storage_upgrade_tier": storage_upgrade_tier,
		"independent_storage_capacity": independent_storage_capacity,
		"pending_upgrade_stage": pending_upgrade_stage,
		"roof_color": roof_color,
		"siding_style": siding_style,
		"door_style": door_style,
		"furn_seq": _furn_seq,
		"storage_items": storage_items.duplicate(true),
		"fridge_items": fridge_items.duplicate(true),
		"migration_overflow": migration_overflow.duplicate(true),
		"rooms": rooms.duplicate(true),
		"renovation": renovation.to_dict() if renovation != null else {},
	}


func _read_strict_int(d: Dictionary, key: String, default_val: int, err_tag: String) -> int:
	if not d.has(key):
		return default_val
	var v: Variant = d[key]
	if v is int:
		return int(v)
	if v is float:
		var fv := float(v)
		if is_nan(fv) or is_inf(fv) or absf(fv) > 9007199254740991.0 or fv != floor(fv):
			_import_errors.append(err_tag)
			return default_val
		return int(fv)
	_import_errors.append(err_tag)
	return default_val


func from_dict(d: Dictionary, db_ref: IsleContentDBScript = null) -> void:
	reset_fresh(0)
	if db_ref != null:
		_db_ref = db_ref
	stage = _read_strict_int(d, "stage", 0, "invalid_home_stage_type")
	loan_balance = _read_strict_int(d, "loan_balance", 0, "invalid_loan_balance_type")
	storage_upgrade_tier = _read_strict_int(d, "storage_upgrade_tier", 0, "invalid_storage_upgrade_tier_type")
	independent_storage_capacity = _read_strict_int(d, "independent_storage_capacity", 0, "invalid_independent_storage_capacity_type")
	pending_upgrade_stage = _read_strict_int(d, "pending_upgrade_stage", -1, "invalid_pending_upgrade_stage_type")
	if d.has("roof_color") and not (d["roof_color"] is String):
		_import_errors.append("invalid_roof_color_type")
	else:
		roof_color = String(d.get("roof_color", "terracotta"))
	siding_style = String(d.get("siding_style", "cream_wood")) if (not d.has("siding_style") or d["siding_style"] is String) else "cream_wood"
	door_style = String(d.get("door_style", "arched_oak")) if (not d.has("door_style") or d["door_style"] is String) else "arched_oak"
	var raw_fseq := _read_strict_int(d, "furn_seq", 0, "invalid_furn_seq_type")
	if raw_fseq < 0:
		_import_errors.append("negative_furn_seq")
	_furn_seq = maxi(0, raw_fseq)
	var ren_in: Variant = d.get("renovation", {})
	if ren_in is Dictionary:
		if not (ren_in as Dictionary).is_empty():
			renovation.from_dict(ren_in as Dictionary, stage, roof_color)
		else:
			renovation.reset_fresh(stage, roof_color)
	else:
		_import_errors.append("invalid_renovation_type")
		renovation.reset_fresh(stage, roof_color)

	storage_items.clear()
	var st_in: Variant = d.get("storage_items", [])
	if st_in is Array:
		for sv in (st_in as Array):
			if sv is Dictionary:
				var sv_id := String((sv as Dictionary).get("id", ""))
				if sv_id in ["tool_slingshot", "tool_golden_slingshot", "tool_ladder"]:
					continue
				storage_items.append((sv as Dictionary).duplicate(true))
			else:
				_import_errors.append("invalid_storage_item_entry")
	elif d.has("storage_items"):
		_import_errors.append("invalid_storage_items_type")

	fridge_items.clear()
	var fr_in: Variant = d.get("fridge_items", [])
	if fr_in is Array:
		for fv in (fr_in as Array):
			if fv is Dictionary:
				fridge_items.append((fv as Dictionary).duplicate(true))
			else:
				_import_errors.append("invalid_fridge_item_entry")
	elif d.has("fridge_items"):
		_import_errors.append("invalid_fridge_items_type")

	migration_overflow.clear()
	var mo_in: Variant = d.get("migration_overflow", [])
	if mo_in is Array:
		for mv in (mo_in as Array):
			if mv is Dictionary:
				var mv_id := String((mv as Dictionary).get("id", ""))
				if mv_id.is_empty() or mv_id in ["tool_slingshot", "tool_golden_slingshot", "tool_ladder"]:
					continue
				migration_overflow.append((mv as Dictionary).duplicate(true))
			else:
				_import_errors.append("invalid_migration_overflow_entry")
	elif d.has("migration_overflow"):
		_import_errors.append("invalid_migration_overflow_type")

	var rraw_v: Variant = d.get("rooms", {})
	var ver := _read_strict_int(d, "_v", 1, "invalid_home_version_type")
	var has_renovation_data := d.has("renovation") and (d.get("renovation") is Dictionary) and not (d.get("renovation") as Dictionary).is_empty()
	var bp_migrated := renovation != null and renovation.last_import_migrated_blueprint
	if d.has("rooms") and not (rraw_v is Dictionary):
		_import_errors.append("invalid_rooms_type")
	elif rraw_v is Dictionary and not (rraw_v as Dictionary).is_empty():
		var rraw := rraw_v as Dictionary
		rooms = {}
		var mig_db: IsleContentDBScript = null
		for rid_k in rraw.keys():
			var rid := String(rid_k)
			if not (rraw[rid_k] is Dictionary):
				_import_errors.append("invalid_room_dict:" + rid)
				continue
			var rd_in := rraw[rid_k] as Dictionary
			var rd_out := _default_room_dict(rid)
			var th_in := String(rd_in.get("theme", rd_out["theme"]))
			if th_in != String(rd_out["theme"]) and _rsb().has_theme_id(th_in):
				rd_out["theme"] = th_in
			var raw_fp := _read_strict_int(rd_in, "floor_pattern", -1, "invalid_floor_pattern_type:" + rid)
			if raw_fp < -1 or raw_fp >= IsleInteriorSpecsScript.FLOOR_LAYING_KEYS.size():
				_import_errors.append("invalid_floor_pattern_range:" + rid)
			rd_out["floor_pattern"] = clampi(raw_fp, -1, IsleInteriorSpecsScript.FLOOR_LAYING_KEYS.size() - 1)
			rd_out["wallpaper"] = String(rd_in.get("wallpaper", "warm_plaster"))
			rd_out["flooring"] = String(rd_in.get("flooring", "oak_plank"))
			rd_out["ceiling_light_on"] = bool(rd_in.get("ceiling_light_on", true))
			var wc_in: Variant = rd_in.get("window_curtains", {})
			var wc_out: Dictionary = {}
			if wc_in is Dictionary:
				for wk in (wc_in as Dictionary).keys():
					wc_out[String(wk)] = bool((wc_in as Dictionary)[wk])
			elif rd_in.has("window_curtains"):
				_import_errors.append("invalid_window_curtains_type:" + rid)
			rd_out["window_curtains"] = wc_out
			var ls_in: Variant = rd_in.get("lamp_states", {})
			var ls_out: Dictionary = {}
			if ls_in is Dictionary:
				for lk in (ls_in as Dictionary).keys():
					ls_out[String(lk)] = bool((ls_in as Dictionary)[lk])
			elif rd_in.has("lamp_states"):
				_import_errors.append("invalid_lamp_states_type:" + rid)
			rd_out["lamp_states"] = ls_out
			var hs_in: Variant = rd_in.get("hearth_states", {})
			var hs_out: Dictionary = {}
			if hs_in is Dictionary:
				for hk in (hs_in as Dictionary).keys():
					hs_out[String(hk)] = bool((hs_in as Dictionary)[hk])
			elif rd_in.has("hearth_states"):
				_import_errors.append("invalid_hearth_states_type:" + rid)
			rd_out["hearth_states"] = hs_out
			var out_items: Array = []
			var in_items_v: Variant = rd_in.get("items", [])
			if not (in_items_v is Array):
				if rd_in.has("items"):
					_import_errors.append("invalid_room_items_type:" + rid)
				in_items_v = []
			var in_items := in_items_v as Array
			var had_legacy_grid := false
			for it_chk in in_items:
				if it_chk is Dictionary and (not (it_chk as Dictionary).has("x2") or not (it_chk as Dictionary).has("z2")):
					had_legacy_grid = true
					break
			var needs_mig := (ver < 2) or had_legacy_grid or bp_migrated or (not has_renovation_data)
			var mask_info: Dictionary = IsleInteriorSpecsScript.build_mask_info(get_room_spec(rid)) if (ver < 2 or had_legacy_grid) else {}
			if needs_mig and not in_items.is_empty() and mig_db == null:
				mig_db = _resolve_layout_db(db_ref)
			for it_v in in_items:
				if not (it_v is Dictionary):
					_import_errors.append("invalid_room_item_entry")
					continue
				var it := (it_v as Dictionary).duplicate(true)
				if not it.has("x2") or not it.has("z2"):
					var gx := int(it.get("gx", 4))
					var gz := int(it.get("gz", 4))
					var pref_x2 := (gx - 4) * 2
					var pref_z2 := (gz - 4) * 2
					var rot_m := posmod(int(it.get("rot", 0)), 360)
					if not mask_info.is_empty():
						var sp := IsleRoomLayoutScript.find_spiral_free_spot(out_items, mask_info, String(it.get("id", "")), pref_x2, pref_z2, rot_m, mig_db)
						if not bool(sp.get("ok", false)):
							var sp_rot := IsleRoomLayoutScript.find_spiral_free_spot(out_items, mask_info, String(it.get("id", "")), pref_x2, pref_z2, (rot_m + 90) % 360, mig_db)
							if bool(sp_rot.get("ok", false)):
								sp = sp_rot
								it["rot"] = (rot_m + 90) % 360
							else:
								# Never drop items AND never overflow storage capacity: store if space remains, else migration_overflow!
								var evac := {
									"id": String(it.get("id", "")),
									"qty": 1,
									"durability": int(it.get("durability", 0)),
									"variant": String(it.get("variant", "")),
									"meta": _packed_meta(rd_out, it),
								}
								if stage >= 1 and get_storage_used_count() < get_storage_capacity():
									edit_storage().append(evac)
								else:
									migration_overflow.append(evac)
								continue
						pref_x2 = int(sp["x2"])
						pref_z2 = int(sp["z2"])
					it["x2"] = pref_x2
					it["z2"] = pref_z2
					it.erase("gx")
					it.erase("gz")
				if not it.has("meta") or not (it["meta"] is Dictionary):
					it["meta"] = {}
				if not it.has("variant"):
					it["variant"] = ""
				out_items.append(it)
			if needs_mig and not out_items.is_empty():
				out_items = _reanchor_room_wall_items(rid, out_items, mig_db, rd_out)
			# Older saves can retain switch entries for furniture already put away.
			var present := {}
			for item in out_items:
				present[item.get("uid", "")] = true
			for key in SWITCHES:
				for uid in rd_out[key].keys():
					if not present.has(uid):
						rd_out[key].erase(uid)
			rd_out["items"] = out_items
			rooms[rid] = rd_out
	for rid in get_unlocked_rooms():
		if not rooms.has(rid):
			rooms[rid] = _default_room_dict(rid)


func validate_state() -> Array[String]:
	var errs: Array[String] = []
	for ie in _import_errors:
		errs.append(ie)
	if stage < 0 or stage > 7:
		errs.append("invalid_home_stage")
	if loan_balance < 0:
		errs.append("negative_loan_balance")
	if not VALID_ROOF_COLORS.has(roof_color):
		errs.append("invalid_roof_color")
	if storage_upgrade_tier < 0 or storage_upgrade_tier > STORAGE_UPGRADES.size():
		errs.append("invalid_storage_upgrade_tier")
	if storage_upgrade_tier > 0 and stage < 7:
		errs.append("storage_upgrade_requires_max_stage")
	if independent_storage_capacity < 0 or independent_storage_capacity > 5000:
		errs.append("invalid_independent_storage_capacity")
	if independent_storage_capacity > 0 and stage <= 0:
		errs.append("independent_storage_requires_house")
	if renovation != null:
		for re in renovation.validate_state():
			errs.append(re)
	if pending_upgrade_stage != -1 and (pending_upgrade_stage != stage + 1 or pending_upgrade_stage > 7):
		errs.append("invalid_pending_upgrade_stage")
	for sv in storage_items:
		if String(sv.get("id", "")).is_empty() or int(sv.get("qty", 0)) < 1:
			errs.append("invalid_storage_item")
			break
	if get_storage_used_count() > get_storage_capacity():
		errs.append("storage_exceeds_capacity")
	for fv in fridge_items:
		if String(fv.get("id", "")).is_empty() or int(fv.get("qty", 0)) < 1:
			errs.append("invalid_fridge_item")
			break
	if get_fridge_used_count() > FRIDGE_CAPACITY:
		errs.append("fridge_exceeds_capacity")
	for mv in migration_overflow:
		if String(mv.get("id", "")).is_empty() or int(mv.get("qty", 0)) < 1:
			errs.append("invalid_migration_overflow_item")
			break
	for rid in get_unlocked_rooms():
		if not rooms.has(rid):
			errs.append("missing_unlocked_room:" + rid)
	for rid_k in rooms.keys():
		var rd := rooms[rid_k] as Dictionary
		var r_items: Array = rd.get("items", []) as Array
		var seen_uids: Dictionary = {}
		for it_v in r_items:
			if not (it_v is Dictionary):
				errs.append("invalid_room_item_entry")
				continue
			var it := it_v as Dictionary
			var uid := String(it.get("uid", ""))
			if uid.is_empty() or seen_uids.has(uid) or String(it.get("id", "")).is_empty():
				errs.append("invalid_room_item_uid_or_id")
			seen_uids[uid] = true
			if not (int(it.get("rot", 0)) in IsleRoomLayoutScript.VALID_ROTS):
				errs.append("invalid_room_item_rot")
			var it_meta_v: Variant = it.get("meta", null)
			if it_meta_v is Dictionary and (it_meta_v as Dictionary).has("sale"):
				var sale_err := String(_commerce().call("validate_sale_meta", (it_meta_v as Dictionary)["sale"]))
				if not sale_err.is_empty():
					errs.append("invalid_room_item_sale:" + sale_err)
	return errs
