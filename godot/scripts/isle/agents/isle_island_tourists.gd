extends RefCounted
class_name IsleIslandTourists
## Off-Island Dock Tourists pure-runtime controller (Phase 5D).
##
## Invariants:
##   - Zero save footprint (`IsleSave v9 == 34` persistent modules untouched).
##   - Arrives by boat/ferry at the main island dock (`1..3` per batch, `10..20 min` interval,
##     `15..30 min` stay, normal `1..4` on island, hard peak `<= 8`).
##   - STRICT RESIDENTIAL PRIVACY: tourists NEVER target, approach, enter, or buy from ANY
##     occupied residential building (`!homes.is_home_vacant` or `is_residential == true` or
##     `partner_cabin` or tents). If a resident moves into a building while a tourist is inside
##     or en route, the tourist immediately exits/reroutes outdoors.
##   - Zero resource/storage interference: never harvests island flora/crops/trees/rocks, never
##     accesses `IsleHomesteadStorage`, and strictly uses symbol-only pixel bubbles (`0` prose).
##   -Indoor three-state safety: never touches lazy `k.interior_stage` getter; reads only
##     `k._has_live_interior_stage()` / `k._interior_stage`.

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleHomesStoreScript = preload("res://scripts/isle/core/isle_homes_store.gd")
const IsleHomeScript = preload("res://scripts/isle/facilities/isle_home.gd")
const IsleIndoorWorldScript = preload("res://scripts/isle/core/isle_indoor_world.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const IsleVenueSemanticsScript = preload("res://scripts/isle/facilities/isle_venue_semantics.gd")
const IslePlayerCommerceScript = preload("res://scripts/isle/facilities/isle_player_commerce.gd")
const IsleRoomLayoutScript = preload("res://scripts/isle/world/isle_room_layout.gd")
const VoxelBridge = preload("res://scripts/voxel_character/voxel_recipe_bridge.gd")
const Maker = preload("res://scripts/valley_character_maker.gd")
const Rng = preload("res://scripts/isle/core/isle_rng.gd")

const MIN_BATCH_SIZE: int = 1
const MAX_BATCH_SIZE: int = 3
const ARRIVAL_INTERVAL_MIN_S: float = 600.0
const ARRIVAL_INTERVAL_MAX_S: float = 1200.0
const FIRST_ARRIVAL_ACTIVE_MIN_S: float = 75.0
const FIRST_ARRIVAL_ACTIVE_MAX_S: float = 135.0
const FIRST_ARRIVAL_CALM_MIN_S: float = 210.0
const FIRST_ARRIVAL_CALM_MAX_S: float = 330.0
const STAY_DURATION_MIN_S: float = 900.0
const STAY_DURATION_MAX_S: float = 1800.0
const NORMAL_STEADY_CAP: int = 4
const HARD_PEAK_CAP: int = 8

const BUDGET_MIN_G: int = 1400
const BUDGET_MAX_G: int = 4800
const WALK_SPEED_MPS: float = 3.15
const DEPART_TIMEOUT_S: float = 48.0
const TARGET_REVISIT_COOLDOWN_S: float = 140.0

const STATE_IDLE_OUTDOORS := "idle_outdoors"
const STATE_WALKING_SCENIC := "walking_scenic"
const STATE_ADMIRING := "admiring"
const STATE_WALKING_STALL := "walking_stall"
const STATE_AT_STALL := "at_stall"
const STATE_DINING_OUTDOORS := "dining_outdoors"
const STATE_WALKING_VENUE := "walking_venue"
const STATE_INSIDE_VENUE := "inside_venue"
const STATE_DEPARTING_DOCK := "departing_dock"

const TOURIST_GARMENT_TOPS: Array[String] = [
	"tee_stripe", "top_sailor", "top_puff_blouse", "vest_shirt",
	"hoodie_casual", "coat_school", "top_cropped_jacket", "dress_sundress",
]
const TOURIST_GARMENT_HATS: Array[String] = [
	"", "hat_straw", "hat_bucket", "beret_clover", "cap_casual", "",
]
const TOURIST_EMOTES_BROWSE: Array[String] = ["idea", "music"]
const TOURIST_EMOTES_HAPPY: Array[String] = ["sparkle", "heart", "happy"]

var _tourists: Dictionary = {} # tourist_id -> Dictionary
var _tourist_order: Array[String] = []
var _spawn_seq: int = 0
var _sim_clock_s: float = 0.0
var _next_arrival_in_s: float = -1.0
var _decision_accum_s: float = 0.0
var _tourists_root: Node3D = null
var _indoor_cameos_holder: Node3D = null
var _indoor_cameo_actors: Dictionary = {} # tourist_id -> ValleyResidentActor
var _indoor_cameo_room_sig: String = ""

# Runtime observability counters (for tests & diagnostics)
var total_arrived_count: int = 0
var total_departed_count: int = 0
var total_purchases_count: int = 0
var total_revenue_bells: int = 0
var residential_entry_violations: int = 0


func reset_runtime(k: Node = null) -> void:
	clear_all_tourists(k)
	_spawn_seq = 0
	_sim_clock_s = 0.0
	_next_arrival_in_s = -1.0
	_decision_accum_s = 0.0
	total_arrived_count = 0
	total_departed_count = 0
	total_purchases_count = 0
	total_revenue_bells = 0
	residential_entry_violations = 0


func clear_all_tourists(k: Node = null) -> void:
	var tids: Array[String] = _tourist_order.duplicate()
	for tid in tids:
		_despawn_tourist(k, tid, false)
	_tourists.clear()
	_tourist_order.clear()
	_clear_indoor_cameos()
	if _tourists_root != null and is_instance_valid(_tourists_root):
		if _tourists_root.get_parent() != null:
			_tourists_root.get_parent().remove_child(_tourists_root)
		_tourists_root.free()
	_tourists_root = null


func get_active_count() -> int:
	return _tourist_order.size()


func get_active_tourist_ids() -> Array[String]:
	return _tourist_order.duplicate()


func get_tourist_snapshot(tourist_id: String) -> Dictionary:
	var key := tourist_id.strip_edges()
	if not _tourists.has(key):
		return {}
	var t := _tourists[key] as Dictionary
	var act: ValleyResidentActor = t.get("actor", null) as ValleyResidentActor
	var wp: Vector3 = act.current_anchor_pos if (act != null and is_instance_valid(act)) else (t.get("last_pos", Vector3.ZERO) as Vector3)
	return {
		"tourist_id": key,
		"state": String(t.get("state", "")),
		"budget": int(t.get("budget", 0)),
		"initial_budget": int(t.get("initial_budget", 0)),
		"purchases_made": int(t.get("purchases_made", 0)),
		"max_purchases": int(t.get("max_purchases", 0)),
		"last_purchased_item_id": String(t.get("last_purchased_item_id", "")),
		"last_payee_cid": String(t.get("last_payee_cid", "")),
		"venue_home_id": String(t.get("venue_home_id", "")),
		"venue_room_id": String(t.get("venue_room_id", "")),
		"target_pid": String(t.get("target_pid", "")),
		"occupied_indoor_seat_uid": String(t.get("indoor_seat_uid", "")),
		"stay_remaining_s": float(t.get("stay_remaining_s", 0.0)),
		"world_pos": wp,
		"outdoor_visible": act != null and is_instance_valid(act) and act.visible,
		"visited_venues": (t.get("visited_venues", []) as Array).duplicate(),
	}


# =============================================================================
# Hard Residential Privacy & Island Eligibility Gates
# =============================================================================
static func is_island_ready_for_tourists(k: Node) -> bool:
	if k == null or k.get("session") == null or k.get("tile_map") == null or k.get("onboarding") == null:
		return false
	if String(k.onboarding.phase) != IsleOnboardingScript.PHASE_ACTIVE:
		return false
	if bool(k.session.read_only) or bool(k.session.commit_unknown_locked) or bool(k.tile_map.write_fence):
		return false
	if bool(k.session.is_ephemeral_scene):
		return false
	if bool(k.session.hosting_home):
		return false
	if k.has_method("is_away_from_main_island") and bool(k.call("is_away_from_main_island")):
		return false
	if k.has_method("is_visiting_home") and bool(k.call("is_visiting_home")):
		return false
	return true


static func is_venue_open_to_tourists(k: Node, home_id: String) -> bool:
	## HARD INVARIANT: Tourists strictly bypass ALL residential homes (`!is_home_vacant`),
	## partner_cabin, tents (`stage < 1`), and buildings under construction.
	if k == null or k.get("homes") == null or k.get("residents") == null or k.get("db") == null or k.get("tile_map") == null:
		return false
	var clean_hid := home_id.strip_edges()
	if clean_hid.is_empty() or clean_hid == IsleHomesStoreScript.PARTNER_CABIN_ID:
		return false
	var hs: IsleHomesStoreScript = k.homes as IsleHomesStoreScript
	if hs == null or not hs.has_home(clean_hid):
		return false
	var entry: Dictionary = hs.get_home_entry(clean_hid)
	if String(entry.get("kind", "")) != "player_home":
		return false
	var pid := String(entry.get("placement_id", "")).strip_edges()
	if pid.is_empty() or not (k.tile_map.placements as Dictionary).has(pid):
		return false
	var home_obj: IsleHomeScript = hs.get_home(clean_hid)
	if home_obj == null or int(home_obj.stage) < 1:
		return false
	if home_obj.renovation != null and home_obj.renovation.is_under_construction():
		return false
	# Triple residential guard: 0 residents bound to this home_id!
	if not hs.is_home_vacant(clean_hid, k.residents):
		return false
	if k.has_method("get_home_residents") and not (k.call("get_home_residents", clean_hid) as Array).is_empty():
		return false
	var sem: Dictionary = IsleVenueSemanticsScript.inspect_home(home_obj, k.db, k.residents, clean_hid, k.tile_map)
	if bool(sem.get("is_residential", true)):
		return false
	var caps: Array = sem.get("capabilities", []) as Array
	return not caps.is_empty()


static func list_open_tourist_venues(k: Node) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if k == null or k.get("homes") == null:
		return out
	var hs: IsleHomesStoreScript = k.homes as IsleHomesStoreScript
	for hid in hs.list_player_home_ids():
		if not is_venue_open_to_tourists(k, hid):
			continue
		var home_obj: IsleHomeScript = hs.get_home(hid)
		var sem: Dictionary = IsleVenueSemanticsScript.inspect_home(home_obj, k.db, k.residents, hid, k.tile_map)
		var comm: Dictionary = IslePlayerCommerceScript.collect_venue_listings(hid, hs, k.tile_map, k.db, k.get("ugc_registry"))
		var door_c: Vector2i = hs.get_home_door_cell(hid, k.tile_map)
		if door_c.x < 0 or not k.tile_map.in_bounds(door_c.x, door_c.y):
			continue
		out.append({
			"home_id": hid,
			"door_cell": door_c,
			"capabilities": sem.get("capabilities", []) as Array,
			"seat_count": int(sem.get("seat_count", 0)),
			"available_listings": int(comm.get("available_count", 0)),
			"listings": comm.get("listings", []) as Array,
		})
	return out


static func _compute_dynamic_steady_cap(k: Node) -> int:
	var venues := list_open_tourist_venues(k)
	var out_comm: Dictionary = IslePlayerCommerceScript.collect_outdoor_listings(k.tile_map, k.homes, k.db, k.get("ugc_registry"))
	var out_avail := int(out_comm.get("available_count", 0))
	var stalls_n := (out_comm.get("stalls", []) as Array).size()
	var score := venues.size() * 2 + stalls_n + (1 if out_avail > 0 else 0)
	if score >= 6:
		return mini(HARD_PEAK_CAP, 7)
	if score >= 3:
		return 5
	if score >= 1:
		return NORMAL_STEADY_CAP
	return 2


# =============================================================================
# Dock Arrival, Voxel Appearance & Spawn / Despawn Lifecycle
# =============================================================================
func _ensure_tourists_root(k: Node) -> Node3D:
	if _tourists_root != null and is_instance_valid(_tourists_root):
		return _tourists_root
	var parent_n: Node = k.get("_outdoor_root") as Node
	if parent_n == null or not is_instance_valid(parent_n):
		parent_n = k.get("_world_root") as Node
	if parent_n == null or not is_instance_valid(parent_n):
		parent_n = k
	_tourists_root = Node3D.new()
	_tourists_root.name = "IslandTouristsRoot"
	parent_n.add_child(_tourists_root)
	return _tourists_root


func _find_dock_spawn_cells(k: Node, want_count: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if k == null or k.get("tile_map") == null or k.get("tile_nav") == null:
		return out
	var tm: IsleTileMapScript = k.tile_map
	var at: Vector2i = tm.get_airport_tile()
	for rad in range(0, 8):
		for dz in range(-rad, rad + 1):
			for dx in range(-rad, rad + 1):
				if absi(dx) != rad and absi(dz) != rad:
					continue
				var cx := at.x + dx
				var cz := at.y + dz
				if not tm.in_bounds(cx, cz):
					continue
				if not k.tile_nav.is_walkable(cx, cz):
					continue
				var cc := Vector2i(cx, cz)
				if not out.has(cc):
					out.append(cc)
					if out.size() >= maxi(1, want_count):
						return out
	if out.is_empty() and tm.in_bounds(at.x, at.y):
		out.append(at)
	return out


func _build_tourist_character_record(k: Node, tid: String, seq_i: int) -> Dictionary:
	var preset_ids := IsleOnboardingScript.PARTNER_PRESET_IDS
	var pid_choice := String(preset_ids[posmod(seq_i * 3 + 1, preset_ids.size())])
	var base_rec: Dictionary = IsleOnboardingScript.get_partner_preset_recipe(pid_choice).duplicate(true)
	var top_gid := TOURIST_GARMENT_TOPS[posmod(seq_i * 5 + 2, TOURIST_GARMENT_TOPS.size())]
	var hat_gid := TOURIST_GARMENT_HATS[posmod(seq_i * 2 + 1, TOURIST_GARMENT_HATS.size())]
	if not (base_rec.get("_voxel_sync") is Dictionary):
		base_rec["_voxel_sync"] = {}
	var vsync := base_rec["_voxel_sync"] as Dictionary
	vsync["outfit"] = top_gid
	vsync["hat"] = hat_gid
	vsync["outfit_dye"] = posmod(seq_i * 3, 6)
	base_rec["_voxel_sync"] = vsync
	var cat: ValleyCatalog = k.world_props.catalog if (k.get("world_props") != null) else null
	var reg: ValleyCharacterRegistry = ValleyCharacterRegistry.get_shared(cat)
	var clean_rec: Dictionary = Maker.read_recipe(base_rec)
	if clean_rec.is_empty():
		clean_rec = base_rec
	var baked: Dictionary = {}
	if reg != null and reg.has_method("build_custom_character_record"):
		baked = reg.call("build_custom_character_record", tid, "旅人", clean_rec) as Dictionary
	if baked.is_empty() and reg != null:
		baked = reg.get_character_record("marina", true).duplicate(true)
	baked["id"] = tid
	baked["name"] = "旅人"
	return baked


func _set_actor_outdoor_active(t: Dictionary, active: bool) -> void:
	var act: ValleyResidentActor = t.get("actor", null) as ValleyResidentActor
	if act == null or not is_instance_valid(act):
		return
	act.visible = active
	if act.pick_body != null and is_instance_valid(act.pick_body):
		if not active:
			if int(t.get("saved_pick_layer", -1)) < 0:
				t["saved_pick_layer"] = int(act.pick_body.collision_layer)
			act.pick_body.collision_layer = 0
		else:
			var prev_l := int(t.get("saved_pick_layer", 1))
			if prev_l > 0:
				act.pick_body.collision_layer = prev_l


func spawn_arrival_batch_now(k: Node, forced_count: int = -1, initial_budget: int = -1) -> Array[String]:
	var spawned: Array[String] = []
	if not is_island_ready_for_tourists(k):
		return spawned
	var room_left := HARD_PEAK_CAP - _tourist_order.size()
	if room_left <= 0:
		return spawned
	var day_key: int = k.clock.get_current_day_key() if k.get("clock") != null else 0
	var rng := Rng.for_stream(int(k.session.world_seed), "tourist_batch", day_key * 1000 + _spawn_seq + 1)
	var batch_n := forced_count if forced_count > 0 else rng.randi_range(MIN_BATCH_SIZE, MAX_BATCH_SIZE)
	batch_n = clampi(batch_n, 1, mini(MAX_BATCH_SIZE if forced_count <= 0 else HARD_PEAK_CAP, room_left))
	var spawn_cells := _find_dock_spawn_cells(k, batch_n)
	if spawn_cells.is_empty():
		return spawned

	var holder := _ensure_tourists_root(k)
	var pitch_d: float = float(k.game.get("cam_pitch_deg")) if (k.get("game") != null) else -28.5
	var yaw_d: float = float(k.game.get("cam_yaw_deg")) if (k.get("game") != null) else 0.0

	for i in range(batch_n):
		_spawn_seq += 1
		var tid := "tourist_%02d" % _spawn_seq
		var sc: Vector2i = spawn_cells[i % spawn_cells.size()]
		var wp: Vector3 = k.tile_map.cell_center_world(sc.x, sc.y)
		var rec := _build_tourist_character_record(k, tid, _spawn_seq)
		var act := ValleyResidentActor.new()
		act.name = "IsleTourist_" + tid
		act.char_id = tid
		act.symbol_only_reactions = true
		act.set_meta("is_island_tourist", true)
		holder.add_child(act)
		act.setup_resident_from_record(rec, wp, {}, pitch_d, yaw_d, false)
		act.set_occlusion_hint(true)

		var t_rng := Rng.for_stream(int(k.session.world_seed), "tourist_" + tid, _spawn_seq)
		var bgt := initial_budget if initial_budget >= 0 else (t_rng.randi_range(BUDGET_MIN_G / 100, BUDGET_MAX_G / 100) * 100)
		var stay_s := t_rng.randf_range(STAY_DURATION_MIN_S, STAY_DURATION_MAX_S)
		var max_buy := t_rng.randi_range(1, 3)

		var entry := {
			"tourist_id": tid,
			"seq": _spawn_seq,
			"actor": act,
			"char_rec": rec,
			"state": STATE_IDLE_OUTDOORS,
			"state_timer_s": 0.4 + float(i) * 0.45,
			"stay_remaining_s": stay_s,
			"depart_elapsed_s": 0.0,
			"budget": bgt,
			"initial_budget": bgt,
			"purchases_made": 0,
			"max_purchases": max_buy,
			"last_purchased_item_id": "",
			"last_payee_cid": "",
			"target_pid": "",
			"target_cell": Vector2i(-1, -1),
			"stall_repath_tried": false,
			"outdoor_seat_sock": "",
			"venue_home_id": "",
			"venue_room_id": "",
			"indoor_phase": "",
			"indoor_seat_uid": "",
			"indoor_seat_slot": -1,
			"indoor_occ_key": "",
			"indoor_seat_info": {},
			"visited_cooldowns": {}, # key -> remaining_s
			"visited_venues": [] as Array[String],
			"saved_pick_layer": -1,
			"last_pos": wp,
		}
		_tourists[tid] = entry
		_tourist_order.append(tid)
		spawned.append(tid)
		total_arrived_count += 1
		if act.visible:
			act.show_pixel_bubble("music", "", 2.4)
	return spawned


func _release_tourist_outdoor_seat(k: Node, t: Dictionary) -> void:
	var sock_uid := String(t.get("outdoor_seat_sock", ""))
	var tid := String(t.get("tourist_id", ""))
	t["outdoor_seat_sock"] = ""
	if sock_uid.is_empty() or tid.is_empty() or k == null or k.get("autonomy") == null:
		return
	if String(k.autonomy._occupied_seats.get(sock_uid, "")) == tid:
		k.autonomy._occupied_seats.erase(sock_uid)


func _release_tourist_indoor_seat(k: Node, t: Dictionary) -> void:
	var tid := String(t.get("tourist_id", ""))
	var hid := String(t.get("venue_home_id", ""))
	var rid := String(t.get("venue_room_id", "main"))
	if rid.is_empty():
		rid = "main"
	var suid := String(t.get("indoor_seat_uid", ""))
	var occ_key := String(t.get("indoor_occ_key", ""))
	var slot_i := int(t.get("indoor_seat_slot", -1))
	if occ_key.is_empty() and not hid.is_empty() and not suid.is_empty() and slot_i >= 0:
		occ_key = IsleIndoorWorldScript.occupancy_key(hid, rid, suid, slot_i)
	t["indoor_seat_uid"] = ""
	t["indoor_seat_slot"] = -1
	t["indoor_occ_key"] = ""
	t["indoor_seat_info"] = {}
	if k == null:
		return
	var iw: Variant = k.get("indoor_world")
	if iw != null and not occ_key.is_empty():
		if String(iw._occupancy.get(occ_key, "")) == tid:
			iw._occupancy.erase(occ_key)
	if suid.is_empty() or hid.is_empty() or k.get("homes") == null:
		return
	if iw == null or not bool(iw.is_furniture_occupied(hid, rid, suid)):
		var home_obj: IsleHomeScript = k.homes.get_home(hid)
		if home_obj != null:
			home_obj.set_runtime_occupied_uid(rid, suid, false)


func _exit_venue_to_porch(k: Node, t: Dictionary) -> void:
	_release_tourist_indoor_seat(k, t)
	var hid := String(t.get("venue_home_id", ""))
	var tid := String(t.get("tourist_id", ""))
	t["venue_home_id"] = ""
	t["venue_room_id"] = ""
	t["indoor_phase"] = ""
	_remove_one_indoor_cameo(tid)
	var act: ValleyResidentActor = t.get("actor", null) as ValleyResidentActor
	if act != null and is_instance_valid(act):
		if k != null and k.get("homes") != null and k.get("tile_map") != null and not hid.is_empty():
			var dc: Vector2i = k.homes.get_home_door_cell(hid, k.tile_map)
			if dc.x >= 0 and k.tile_map.in_bounds(dc.x, dc.y):
				var dw: Vector3 = k.tile_map.cell_center_world(dc.x, dc.y)
				act.current_anchor_pos = dw
				act.position = dw
				t["last_pos"] = dw
		_set_actor_outdoor_active(t, true)


func _despawn_tourist(k: Node, tid: String, count_departed: bool = true) -> void:
	if not _tourists.has(tid):
		return
	var t := _tourists[tid] as Dictionary
	_release_tourist_outdoor_seat(k, t)
	_release_tourist_indoor_seat(k, t)
	_remove_one_indoor_cameo(tid)
	var act: ValleyResidentActor = t.get("actor", null) as ValleyResidentActor
	if act != null and is_instance_valid(act):
		if act.is_seated_or_seating():
			act.stand_up_to(act.last_stand_pos, true)
		if act.get_parent() != null:
			act.get_parent().remove_child(act)
		act.free()
	_tourists.erase(tid)
	_tourist_order.erase(tid)
	if count_departed:
		total_departed_count += 1


# =============================================================================
# Main Simulation Tick & Behavioral Decision Loop
# =============================================================================
func _schedule_next_arrival(k: Node, first_boot: bool) -> void:
	var seed_v: int = int(k.session.world_seed) if (k != null and k.get("session") != null) else 2026
	var rng := Rng.for_stream(seed_v, "tourist_sched", int(_sim_clock_s * 10.0) + total_arrived_count + 1)
	if first_boot:
		var has_active_spots := not list_open_tourist_venues(k).is_empty()
		if not has_active_spots and k != null and k.get("tile_map") != null:
			var out_c: Dictionary = IslePlayerCommerceScript.collect_outdoor_listings(k.tile_map, k.homes, k.db, k.get("ugc_registry"))
			has_active_spots = int(out_c.get("available_count", 0)) > 0 or not (out_c.get("stalls", []) as Array).is_empty()
		if has_active_spots:
			_next_arrival_in_s = rng.randf_range(FIRST_ARRIVAL_ACTIVE_MIN_S, FIRST_ARRIVAL_ACTIVE_MAX_S)
		else:
			_next_arrival_in_s = rng.randf_range(FIRST_ARRIVAL_CALM_MIN_S, FIRST_ARRIVAL_CALM_MAX_S)
	else:
		_next_arrival_in_s = rng.randf_range(ARRIVAL_INTERVAL_MIN_S, ARRIVAL_INTERVAL_MAX_S)


func tick(k: Node, delta: float) -> void:
	if delta <= 0.0:
		return
	if not is_island_ready_for_tourists(k):
		if not _tourist_order.is_empty():
			clear_all_tourists(k)
		return

	_sim_clock_s += delta
	if _next_arrival_in_s < 0.0:
		_schedule_next_arrival(k, true)
	else:
		_next_arrival_in_s -= delta
		if _next_arrival_in_s <= 0.0:
			var steady_cap := _compute_dynamic_steady_cap(k)
			if _tourist_order.size() < mini(HARD_PEAK_CAP, steady_cap):
				spawn_arrival_batch_now(k)
			_schedule_next_arrival(k, false)

	var tids := _tourist_order.duplicate()
	for tid in tids:
		if not _tourists.has(tid):
			continue
		_step_tourist(k, tid, delta)

	_sync_indoor_cameos(k)


func _decrement_cooldowns(cds: Dictionary, delta: float) -> void:
	var dead: Array[String] = []
	for ck in cds.keys():
		var rem := float(cds[ck]) - delta
		if rem <= 0.0:
			dead.append(String(ck))
		else:
			cds[ck] = rem
	for dk in dead:
		cds.erase(dk)


func _is_actor_walking(act: ValleyResidentActor) -> bool:
	return act != null and is_instance_valid(act) and act.state == ValleyResidentActor.State.WALKING and not act.active_nav_waypoints.is_empty()


func _command_tourist_path_to_cell(k: Node, t: Dictionary, goal_cell: Vector2i) -> bool:
	var act: ValleyResidentActor = t.get("actor", null) as ValleyResidentActor
	if act == null or not is_instance_valid(act) or k.get("tile_nav") == null or k.get("tile_map") == null:
		return false
	if not k.tile_map.in_bounds(goal_cell.x, goal_cell.y) or not k.tile_nav.is_walkable(goal_cell.x, goal_cell.y):
		return false
	if act.is_seated_or_seating():
		act.stand_up_to(act.last_stand_pos, true)
		_release_tourist_outdoor_seat(k, t)
	var from_w: Vector3 = act.current_anchor_pos
	var goal_w: Vector3 = k.tile_map.cell_center_world(goal_cell.x, goal_cell.y)
	if from_w.distance_to(goal_w) <= 0.65:
		return true
	var pr: Dictionary = k.tile_nav.find_path_world(from_w, goal_w, false, true) as Dictionary
	if not bool(pr.get("ok", false)):
		return false
	var raw_wps: Array = pr.get("waypoints", []) as Array
	var wps: Array[Vector3] = []
	for wv in raw_wps:
		if wv is Vector3:
			wps.append(wv as Vector3)
	if wps.is_empty():
		wps.append(goal_w)
	act.follow_nav_waypoints(wps, WALK_SPEED_MPS, false, {})
	return true


func _find_walkable_adjacent_cell(k: Node, center_cell: Vector2i, from_pos: Vector3) -> Vector2i:
	var best_ortho := Vector2i(-1, -1)
	var best_ortho_d := INF
	var best := Vector2i(-1, -1)
	var best_d := INF
	for rad in [1, 2]:
		for dz in range(-rad, rad + 1):
			for dx in range(-rad, rad + 1):
				if absi(dx) != rad and absi(dz) != rad:
					continue
				var cx := center_cell.x + dx
				var cz := center_cell.y + dz
				if not k.tile_map.in_bounds(cx, cz) or not k.tile_nav.is_walkable(cx, cz):
					continue
				var wp: Vector3 = k.tile_map.cell_center_world(cx, cz)
				var d2 := Vector2(wp.x - from_pos.x, wp.z - from_pos.z).length_squared()
				if rad == 1 and (dx == 0 or dz == 0):
					if d2 < best_ortho_d:
						best_ortho_d = d2
						best_ortho = Vector2i(cx, cz)
				if d2 < best_d:
					best_d = d2
					best = Vector2i(cx, cz)
		if rad == 1 and best_ortho.x >= 0:
			return best_ortho
		if best.x >= 0:
			return best
	return best


func _step_tourist(k: Node, tid: String, delta: float) -> void:
	var t := _tourists[tid] as Dictionary
	var act: ValleyResidentActor = t.get("actor", null) as ValleyResidentActor
	if act == null or not is_instance_valid(act):
		_despawn_tourist(k, tid, false)
		return
	if act.visible:
		t["last_pos"] = act.current_anchor_pos

	t["stay_remaining_s"] = float(t.get("stay_remaining_s", 0.0)) - delta
	var cds := t.get("visited_cooldowns", {}) as Dictionary
	_decrement_cooldowns(cds, delta)

	var st := String(t.get("state", STATE_IDLE_OUTDOORS))

	# Immediate residential eviction guard: if a venue is no longer vacant/open, leave at once!
	if st in [STATE_WALKING_VENUE, STATE_INSIDE_VENUE]:
		var vhid := String(t.get("venue_home_id", ""))
		if not is_venue_open_to_tourists(k, vhid):
			if st == STATE_INSIDE_VENUE:
				_exit_venue_to_porch(k, t)
			else:
				act.cancel_navigation("venue_closed")
				t["venue_home_id"] = ""
			t["state"] = STATE_IDLE_OUTDOORS
			t["state_timer_s"] = 0.5
			return

	# Transition to dock departure when stay expires (once out of indoor venue)
	if st != STATE_DEPARTING_DOCK and st != STATE_INSIDE_VENUE and float(t["stay_remaining_s"]) <= 0.0:
		_begin_departure_to_dock(k, t)
		return

	match st:
		STATE_IDLE_OUTDOORS, STATE_ADMIRING:
			var rem_i := float(t.get("state_timer_s", 0.0)) - delta
			t["state_timer_s"] = rem_i
			if rem_i <= 0.0:
				_choose_next_tourist_goal(k, t)

		STATE_WALKING_SCENIC:
			if not _is_actor_walking(act):
				t["state"] = STATE_ADMIRING
				t["state_timer_s"] = 4.5 + float(posmod(int(t["seq"]), 4))
				if act.visible:
					act.show_pixel_bubble("music", "", 2.4)

		STATE_WALKING_STALL:
			var lpid := String(t.get("target_pid", ""))
			if lpid.is_empty() or not (k.tile_map.placements as Dictionary).has(lpid):
				act.cancel_navigation("stall_missing")
				t["target_pid"] = ""
				t["stall_repath_tried"] = false
				t["state"] = STATE_IDLE_OUTDOORS
				t["state_timer_s"] = 0.8
				return
			var tc := t.get("target_cell", Vector2i(-1, -1)) as Vector2i
			var goal_w: Vector3 = k.tile_map.cell_center_world(tc.x, tc.y) if tc.x >= 0 else act.current_anchor_pos
			var dist_goal := act.current_anchor_pos.distance_to(goal_w)
			var is_walking_now := _is_actor_walking(act)
			if (not is_walking_now and dist_goal <= 1.65) or dist_goal <= 0.55:
				act.cancel_navigation("arrived_stall")
				t["stall_repath_tried"] = false
				var pd := (k.tile_map.placements as Dictionary)[lpid] as Dictionary
				var look_w: Vector3 = k.tile_map.cell_center_world(int(pd.get("cx", tc.x)), int(pd.get("cz", tc.y)))
				act.face_towards_world_pos(look_w, 3.0)
				if act.visible:
					act.show_pixel_bubble("idea", "", 2.2)
				t["state"] = STATE_AT_STALL
				t["state_timer_s"] = 2.0
			elif not is_walking_now:
				if not bool(t.get("stall_repath_tried", false)):
					t["stall_repath_tried"] = true
					var pd_r := (k.tile_map.placements as Dictionary)[lpid] as Dictionary
					var base_c := Vector2i(int(pd_r.get("cx", tc.x)), int(pd_r.get("cz", tc.y)))
					var pd_meta: Dictionary = pd_r.get("meta", {}) as Dictionary if (pd_r.get("meta") is Dictionary) else {}
					var hpid_r := String(pd_meta.get("host_pid", ""))
					if not hpid_r.is_empty() and (k.tile_map.placements as Dictionary).has(hpid_r):
						var hpd_r := (k.tile_map.placements as Dictionary)[hpid_r] as Dictionary
						base_c = Vector2i(int(hpd_r.get("cx", base_c.x)), int(hpd_r.get("cz", base_c.y)))
					var retry_c := _find_walkable_adjacent_cell(k, base_c, act.current_anchor_pos)
					if retry_c.x >= 0 and _command_tourist_path_to_cell(k, t, retry_c):
						t["target_cell"] = retry_c
						return
				cds["out:" + lpid] = 35.0
				t["target_pid"] = ""
				t["stall_repath_tried"] = false
				t["state"] = STATE_IDLE_OUTDOORS
				t["state_timer_s"] = 1.0

		STATE_AT_STALL:
			var rem_s := float(t.get("state_timer_s", 0.0)) - delta
			t["state_timer_s"] = rem_s
			if rem_s <= 0.0:
				_complete_outdoor_stall_visit(k, t)

		STATE_DINING_OUTDOORS:
			var rem_d := float(t.get("state_timer_s", 0.0)) - delta
			t["state_timer_s"] = rem_d
			if rem_d <= 0.0:
				if act.is_seated_or_seating():
					act.stand_up_to(act.last_stand_pos, false)
				_release_tourist_outdoor_seat(k, t)
				if act.visible:
					act.show_pixel_bubble("heart", "", 2.4)
				t["state"] = STATE_IDLE_OUTDOORS
				t["state_timer_s"] = 1.6

		STATE_WALKING_VENUE:
			var vhid2 := String(t.get("venue_home_id", ""))
			var dc2: Vector2i = k.homes.get_home_door_cell(vhid2, k.tile_map)
			var dw2: Vector3 = k.tile_map.cell_center_world(dc2.x, dc2.y) if dc2.x >= 0 else act.current_anchor_pos
			if not _is_actor_walking(act):
				if dc2.x >= 0 and act.current_anchor_pos.distance_to(dw2) <= 2.35:
					_enter_open_venue(k, t, vhid2)
				else:
					cds["venue:" + vhid2] = 60.0
					t["venue_home_id"] = ""
					t["state"] = STATE_IDLE_OUTDOORS
					t["state_timer_s"] = 1.2

		STATE_INSIDE_VENUE:
			_step_inside_venue(k, t, delta)

		STATE_DEPARTING_DOCK:
			t["depart_elapsed_s"] = float(t.get("depart_elapsed_s", 0.0)) + delta
			var dock_c: Vector2i = k.tile_map.get_airport_tile()
			var dock_w: Vector3 = k.tile_map.cell_center_world(dock_c.x, dock_c.y)
			var dist_dock := Vector2(act.current_anchor_pos.x - dock_w.x, act.current_anchor_pos.z - dock_w.z).length()
			if dist_dock <= 2.65 or float(t["depart_elapsed_s"]) >= DEPART_TIMEOUT_S or not _is_actor_walking(act):
				if dist_dock > 2.65 and float(t["depart_elapsed_s"]) < 8.0:
					# Retry pathing once to nearest walkable dock cell before departing
					var dcells := _find_dock_spawn_cells(k, 1)
					if not dcells.is_empty() and _command_tourist_path_to_cell(k, t, dcells[0]):
						return
				_despawn_tourist(k, tid, true)


func _choose_next_tourist_goal(k: Node, t: Dictionary) -> void:
	var tid := String(t["tourist_id"])
	var act: ValleyResidentActor = t["actor"] as ValleyResidentActor
	var bgt := int(t.get("budget", 0))
	var can_shop := bgt > 0 and int(t.get("purchases_made", 0)) < int(t.get("max_purchases", 2))
	var cds := t.get("visited_cooldowns", {}) as Dictionary
	var rng := Rng.for_stream(int(k.session.world_seed), "tgoal_" + tid, int(_sim_clock_s * 4.0) + int(t["purchases_made"]))

	# Collect candidate outdoor stall listings & open vacant indoor venues
	var outdoor_cands: Array[Dictionary] = []
	if can_shop:
		var out_info: Dictionary = IslePlayerCommerceScript.collect_outdoor_listings(k.tile_map, k.homes, k.db, k.get("ugc_registry"))
		for lv in (out_info.get("listings", []) as Array):
			var ld := lv as Dictionary
			if bool(ld.get("sold_out", false)) or int(ld.get("price", 999999)) > bgt:
				continue
			var lpid := String(ld.get("pid", ""))
			if cds.has("out:" + lpid):
				continue
			outdoor_cands.append(ld)

	var venue_cands: Array[Dictionary] = []
	for vd in list_open_tourist_venues(k):
		var vhid := String(vd["home_id"])
		if cds.has("venue:" + vhid):
			continue
		venue_cands.append(vd)

	# Prioritize venues/stalls with actual purchasable goods when tourist still has shopping budget
	var try_outdoor_first := (not outdoor_cands.is_empty()) and (venue_cands.is_empty() or rng.randf() < 0.52)
	if try_outdoor_first:
		if _try_dispatch_outdoor_stall(k, t, outdoor_cands, rng):
			return
	if not venue_cands.is_empty():
		if _try_dispatch_open_venue(k, t, venue_cands, can_shop, bgt, rng):
			return
	if not try_outdoor_first and not outdoor_cands.is_empty():
		if _try_dispatch_outdoor_stall(k, t, outdoor_cands, rng):
			return

	# Fallback: scenic plaza / waterfront / path stroll (never entering any building!)
	_dispatch_scenic_stroll(k, t, act, rng)


func _try_dispatch_outdoor_stall(k: Node, t: Dictionary, cands: Array[Dictionary], rng: Rng.StreamHandle) -> bool:
	var act: ValleyResidentActor = t["actor"] as ValleyResidentActor
	var start_idx := rng.randi_range(0, cands.size() - 1)
	for off in range(cands.size()):
		var ld := cands[(start_idx + off) % cands.size()]
		var lpid := String(ld.get("pid", ""))
		var base_c := Vector2i(int(ld.get("cx", -1)), int(ld.get("cz", -1)))
		var hpid := String(ld.get("host_pid", ""))
		if not hpid.is_empty() and (k.tile_map.placements as Dictionary).has(hpid):
			var hp := (k.tile_map.placements as Dictionary)[hpid] as Dictionary
			base_c = Vector2i(int(hp.get("cx", base_c.x)), int(hp.get("cz", base_c.y)))
		var stand_c := _find_walkable_adjacent_cell(k, base_c, act.current_anchor_pos)
		if stand_c.x < 0:
			continue
		if _command_tourist_path_to_cell(k, t, stand_c):
			t["target_pid"] = lpid
			t["target_cell"] = stand_c
			t["stall_repath_tried"] = false
			t["state"] = STATE_WALKING_STALL
			return true
	return false


func _try_dispatch_open_venue(k: Node, t: Dictionary, venues: Array[Dictionary], can_shop: bool, budget: int, rng: Rng.StreamHandle) -> bool:
	# Sort so venues with affordable available listings come first
	var scored: Array[Dictionary] = []
	for vd in venues:
		var vhid := String(vd["home_id"])
		if not is_venue_open_to_tourists(k, vhid):
			continue
		var aff_n := 0
		if can_shop:
			for lv in (vd.get("listings", []) as Array):
				var ld := lv as Dictionary
				if not bool(ld.get("sold_out", false)) and int(ld.get("price", 999999)) <= budget:
					aff_n += 1
		scored.append({"vd": vd, "aff": aff_n, "jitter": rng.randf()})
	scored.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var a_shop := 1 if int(a["aff"]) > 0 else 0
		var b_shop := 1 if int(b["aff"]) > 0 else 0
		if a_shop != b_shop:
			return a_shop > b_shop
		return float(a["jitter"]) < float(b["jitter"])
	)
	for sc in scored:
		var vd := sc["vd"] as Dictionary
		var vhid := String(vd["home_id"])
		var door_c := vd["door_cell"] as Vector2i
		if _command_tourist_path_to_cell(k, t, door_c):
			t["venue_home_id"] = vhid
			t["target_cell"] = door_c
			t["state"] = STATE_WALKING_VENUE
			return true
	return false


func _dispatch_scenic_stroll(k: Node, t: Dictionary, act: ValleyResidentActor, rng: Rng.StreamHandle) -> void:
	var cur_c := IsleTileMapScript.world_to_cell(act.current_anchor_pos.x, act.current_anchor_pos.z)
	var po: Vector2i = k.tile_map.get_plaza_origin()
	var anchors: Array[Vector2i] = [
		po + Vector2i(3, 5),
		po + Vector2i(1, 3),
		po + Vector2i(5, 3),
		cur_c + Vector2i(rng.randi_range(-7, 7), rng.randi_range(-6, 6)),
		cur_c + Vector2i(rng.randi_range(-5, 5), rng.randi_range(-5, 5)),
	]
	var start_a := rng.randi_range(0, anchors.size() - 1)
	for i in range(anchors.size()):
		var cand := anchors[(start_a + i) % anchors.size()]
		if not k.tile_map.in_bounds(cand.x, cand.y):
			continue
		var adj := cand if k.tile_nav.is_walkable(cand.x, cand.y) else _find_walkable_adjacent_cell(k, cand, act.current_anchor_pos)
		if adj.x >= 0 and adj != cur_c and _command_tourist_path_to_cell(k, t, adj):
			t["target_cell"] = adj
			t["state"] = STATE_WALKING_SCENIC
			return
	t["state"] = STATE_ADMIRING
	t["state_timer_s"] = 4.0


func _complete_outdoor_stall_visit(k: Node, t: Dictionary) -> void:
	var tid := String(t["tourist_id"])
	var act: ValleyResidentActor = t["actor"] as ValleyResidentActor
	var lpid := String(t.get("target_pid", ""))
	var cds := t.get("visited_cooldowns", {}) as Dictionary
	cds["out:" + lpid] = TARGET_REVISIT_COOLDOWN_S
	t["target_pid"] = ""

	var bgt := int(t.get("budget", 0))
	if not lpid.is_empty() and bgt > 0 and int(t.get("purchases_made", 0)) < int(t.get("max_purchases", 2)):
		if not (k.tile_map.placements as Dictionary).has(lpid):
			t["state"] = STATE_IDLE_OUTDOORS
			t["state_timer_s"] = 1.2
			return
		var prev_p: Dictionary = (k.tile_map.placements as Dictionary).get(lpid, {}) as Dictionary
		var act_xz := Vector2(act.current_anchor_pos.x, act.current_anchor_pos.z)
		var item_xz := IslePlayerCommerceScript._placement_world_center_xz(k.tile_map, prev_p)
		var min_dist_m := act_xz.distance_to(item_xz)
		var prev_meta: Dictionary = prev_p.get("meta", {}) as Dictionary if (prev_p.get("meta") is Dictionary) else {}
		var hpid_chk := String(prev_meta.get("host_pid", ""))
		if not hpid_chk.is_empty() and (k.tile_map.placements as Dictionary).has(hpid_chk):
			var hpd_chk := (k.tile_map.placements as Dictionary)[hpid_chk] as Dictionary
			min_dist_m = minf(min_dist_m, act_xz.distance_to(IslePlayerCommerceScript._placement_world_center_xz(k.tile_map, hpd_chk)))
		if min_dist_m > 3.0:
			t["state"] = STATE_IDLE_OUTDOORS
			t["state_timer_s"] = 1.2
			return
		var buy_r: Dictionary = IslePlayerCommerceScript.purchase_listing({
			"session": k.session,
			"scope": "outdoor",
			"pid": lpid,
			"homes_store": k.homes,
			"tile_map": k.tile_map,
			"residents_store": k.residents,
			"db": k.db,
			"ugc_registry": k.get("ugc_registry"),
			"buyer_kind": "tourist",
			"tourist_id": tid,
			"tourist_budget": bgt,
		})
		if bool(buy_r.get("ok", false)):
			var paid := int(buy_r.get("price", 0))
			t["budget"] = int(buy_r.get("tourist_budget_remaining", maxi(0, bgt - paid)))
			t["purchases_made"] = int(t.get("purchases_made", 0)) + 1
			t["last_purchased_item_id"] = String(buy_r.get("item_id", ""))
			t["last_payee_cid"] = String(buy_r.get("payee_cid", ""))
			total_purchases_count += 1
			total_revenue_bells += paid
			if k.get("world_props") != null and not prev_p.is_empty():
				var ac := IsleTileMapScript.cell_to_acre(int(prev_p.get("cx", 0)), int(prev_p.get("cz", 0)))
				k.world_props.sync_active_props(ac, 1, true)
			if k.get("ui_root") != null:
				k.ui_root.refresh_all_views()
			if act.visible:
				act.show_pixel_bubble("sparkle", "", 2.6)
			if bool(buy_r.get("is_edible", false)):
				if _try_sit_outdoor_for_dining(k, t, act):
					return
				t["state"] = STATE_DINING_OUTDOORS
				t["state_timer_s"] = 6.0
				return

	t["state"] = STATE_IDLE_OUTDOORS
	t["state_timer_s"] = 1.8


func _try_sit_outdoor_for_dining(k: Node, t: Dictionary, act: ValleyResidentActor) -> bool:
	if k.get("autonomy") == null or k.get("world_props") == null:
		return false
	var tid := String(t["tourist_id"])
	var cands: Array[Dictionary] = k.autonomy._collect_outdoor_seat_candidates(
		tid, act.current_anchor_pos, k.tile_map, k.tile_nav, k.db, k.world_props, 8.5
	)
	if cands.is_empty():
		return false
	for cand in cands:
		var seat_d := cand.get("seat", {}) as Dictionary
		if seat_d.is_empty() or not seat_d.has("anchor_pos"):
			continue
		var seat_pid := String(cand.get("pid", ""))
		var sock_uid := String(seat_d.get("socket_uid", cand.get("socket_uid", "%s:0" % seat_pid)))
		if sock_uid.is_empty():
			continue
		if k.autonomy.is_socket_occupied(sock_uid, tid):
			continue
		_release_tourist_outdoor_seat(k, t)
		k.autonomy._occupied_seats[sock_uid] = tid
		t["outdoor_seat_sock"] = sock_uid
		act.sit_at_socket(seat_d, false)
		if act.visible:
			act.show_pixel_bubble("coffee", "", 3.0)
		t["state"] = STATE_DINING_OUTDOORS
		t["state_timer_s"] = 11.0
		return true
	return false


func _enter_open_venue(k: Node, t: Dictionary, home_id: String) -> void:
	# Final atomic residential gate right at the threshold!
	if not is_venue_open_to_tourists(k, home_id):
		residential_entry_violations += 1
		t["venue_home_id"] = ""
		t["state"] = STATE_IDLE_OUTDOORS
		t["state_timer_s"] = 1.0
		return
	var cds := t.get("visited_cooldowns", {}) as Dictionary
	cds["venue:" + home_id] = TARGET_REVISIT_COOLDOWN_S
	var vis_arr: Array = t.get("visited_venues", []) as Array
	if not vis_arr.has(home_id):
		vis_arr.append(home_id)
	t["venue_home_id"] = home_id
	t["venue_room_id"] = "main"
	t["indoor_phase"] = "browse"
	t["state"] = STATE_INSIDE_VENUE
	t["state_timer_s"] = 2.6
	_set_actor_outdoor_active(t, false)


func _claim_free_venue_seat(k: Node, tid: String, home_id: String, room_id: String) -> Dictionary:
	var home_obj: IsleHomeScript = k.homes.get_home(home_id)
	if home_obj == null or not home_obj.rooms.has(room_id) or k.db == null:
		return {}
	var items: Array = (home_obj.rooms[room_id] as Dictionary).get("items", []) as Array
	var iw: Variant = k.get("indoor_world")
	for it_v in items:
		if not (it_v is Dictionary):
			continue
		var it := it_v as Dictionary
		var iid := String(it.get("id", ""))
		if not (k.db.item_has_tag(iid, "seat") or k.db.item_has_tag(iid, "chair")):
			continue
		var uid := String(it.get("uid", ""))
		if uid.is_empty():
			continue
		if iw != null:
			var res: Dictionary = iw.resolve_free_seat_in_home(k, tid, home_id, room_id, it, Vector3.ZERO, -1, false)
			if not bool(res.get("ok", false)):
				continue
			var seat_info: Dictionary = res.get("seat", {}) as Dictionary
			var slot := maxi(0, int(seat_info.get("slot", 0)))
			var occ_key := IsleIndoorWorldScript.occupancy_key(home_id, room_id, uid, slot)
			if iw._occupancy.has(occ_key):
				continue
			iw._occupancy[occ_key] = tid
			home_obj.set_runtime_occupied_uid(room_id, uid, true)
			return {
				"uid": uid,
				"slot": slot,
				"occ_key": occ_key,
				"seat_info": seat_info,
			}
		else:
			if home_obj.is_room_item_occupied(room_id, it):
				continue
			home_obj.set_runtime_occupied_uid(room_id, uid, true)
			return {
				"uid": uid,
				"slot": 0,
				"occ_key": IsleIndoorWorldScript.occupancy_key(home_id, room_id, uid, 0),
				"seat_info": {},
			}
	return {}


func _step_inside_venue(k: Node, t: Dictionary, delta: float) -> void:
	var rem := float(t.get("state_timer_s", 0.0)) - delta
	t["state_timer_s"] = rem
	if rem > 0.0:
		return
	var tid := String(t["tourist_id"])
	var hid := String(t.get("venue_home_id", ""))
	var phase := String(t.get("indoor_phase", "browse"))

	if phase == "browse":
		var bgt := int(t.get("budget", 0))
		var bought_edible := false
		if bgt > 0 and int(t.get("purchases_made", 0)) < int(t.get("max_purchases", 2)):
			var comm: Dictionary = IslePlayerCommerceScript.collect_venue_listings(hid, k.homes, k.tile_map, k.db, k.get("ugc_registry"))
			var affordable: Array[Dictionary] = []
			for lv in (comm.get("listings", []) as Array):
				var ld := lv as Dictionary
				if not bool(ld.get("sold_out", false)) and int(ld.get("price", 999999)) <= bgt:
					affordable.append(ld)
			# Prefer edible dishes inside dining venues!
			affordable.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
				var ae := 1 if bool(a.get("is_edible", false)) else 0
				var be := 1 if bool(b.get("is_edible", false)) else 0
				if ae != be:
					return ae > be
				return int(a.get("price", 0)) < int(b.get("price", 0))
			)
			if not affordable.is_empty():
				var pick_l := affordable[0]
				var buy_r: Dictionary = IslePlayerCommerceScript.purchase_listing({
					"session": k.session,
					"scope": "indoor",
					"home_id": hid,
					"room_id": String(pick_l.get("room_id", "main")),
					"uid": String(pick_l.get("uid", "")),
					"homes_store": k.homes,
					"tile_map": k.tile_map,
					"residents_store": k.residents,
					"db": k.db,
					"ugc_registry": k.get("ugc_registry"),
					"buyer_kind": "tourist",
					"tourist_id": tid,
					"tourist_budget": bgt,
				})
				if bool(buy_r.get("ok", false)):
					var paid := int(buy_r.get("price", 0))
					t["budget"] = int(buy_r.get("tourist_budget_remaining", maxi(0, bgt - paid)))
					t["purchases_made"] = int(t.get("purchases_made", 0)) + 1
					t["last_purchased_item_id"] = String(buy_r.get("item_id", ""))
					t["last_payee_cid"] = String(buy_r.get("payee_cid", ""))
					bought_edible = bool(buy_r.get("is_edible", false))
					total_purchases_count += 1
					total_revenue_bells += paid
					_reconcile_live_stage_if_viewing(k, hid, String(pick_l.get("room_id", "main")))
					if k.get("ui_root") != null:
						k.ui_root.refresh_all_views()

		# Sit at a free indoor seat to dine / read / enjoy the venue if available
		_release_tourist_indoor_seat(k, t)
		var claim := _claim_free_venue_seat(k, tid, hid, "main")
		if not claim.is_empty():
			t["indoor_seat_uid"] = String(claim["uid"])
			t["indoor_seat_slot"] = int(claim["slot"])
			t["indoor_occ_key"] = String(claim["occ_key"])
			t["indoor_seat_info"] = (claim["seat_info"] as Dictionary).duplicate(true)
			t["indoor_phase"] = "linger"
			t["state_timer_s"] = 12.0 if bought_edible else 8.0
			return
		elif bought_edible:
			t["indoor_phase"] = "linger"
			t["state_timer_s"] = 7.0
			return

	# Done visiting venue: step back out the SOUTH front door
	_exit_venue_to_porch(k, t)
	var act: ValleyResidentActor = t.get("actor", null) as ValleyResidentActor
	if act != null and is_instance_valid(act) and act.visible:
		act.show_pixel_bubble("heart", "", 2.6)
	if float(t.get("stay_remaining_s", 0.0)) <= 0.0:
		_begin_departure_to_dock(k, t)
	else:
		t["state"] = STATE_IDLE_OUTDOORS
		t["state_timer_s"] = 2.0


func _reconcile_live_stage_if_viewing(k: Node, home_id: String, room_id: String) -> void:
	# Strictly read `_has_live_interior_stage()` / `_interior_stage` (never lazy getter!).
	if k == null or not k.has_method("_has_live_interior_stage") or not bool(k.call("_has_live_interior_stage")):
		return
	var stg: Node = k.get("_interior_stage") as Node
	if stg == null or not is_instance_valid(stg) or not bool(stg.get("is_active")):
		return
	var cur_site := String(stg.get("site_id"))
	if IsleIndoorWorldScript.home_id_from_site_id(cur_site) == home_id and String(stg.get("room_id")) == room_id:
		if stg.has_method("reconcile"):
			stg.call("reconcile", false)


func force_depart_tourist(k: Node, tourist_id: String) -> bool:
	if not _tourists.has(tourist_id):
		return false
	var t := _tourists[tourist_id] as Dictionary
	t["stay_remaining_s"] = 0.0
	if String(t.get("state", "")) == STATE_INSIDE_VENUE:
		_exit_venue_to_porch(k, t)
	_begin_departure_to_dock(k, t)
	return true


func _begin_departure_to_dock(k: Node, t: Dictionary) -> void:
	var act: ValleyResidentActor = t.get("actor", null) as ValleyResidentActor
	if act != null and is_instance_valid(act) and act.is_seated_or_seating():
		act.stand_up_to(act.last_stand_pos, true)
	_release_tourist_outdoor_seat(k, t)
	t["state"] = STATE_DEPARTING_DOCK
	t["depart_elapsed_s"] = 0.0
	var dcells := _find_dock_spawn_cells(k, 1)
	if not dcells.is_empty():
		_command_tourist_path_to_cell(k, t, dcells[0])


# =============================================================================
# Optional Live On-Stage Indoor Tourist Cameos (Zero Lazy Stage Allocation!)
# =============================================================================
func _remove_one_indoor_cameo(tid: String) -> void:
	if not _indoor_cameo_actors.has(tid):
		return
	var n: Node = _indoor_cameo_actors[tid] as Node
	_indoor_cameo_actors.erase(tid)
	if n != null and is_instance_valid(n):
		if n.get_parent() != null:
			n.get_parent().remove_child(n)
		n.free()


func _clear_indoor_cameos() -> void:
	var ks := _indoor_cameo_actors.keys()
	for k_v in ks:
		_remove_one_indoor_cameo(String(k_v))
	_indoor_cameo_actors.clear()
	if _indoor_cameos_holder != null and is_instance_valid(_indoor_cameos_holder):
		if _indoor_cameos_holder.get_parent() != null:
			_indoor_cameos_holder.get_parent().remove_child(_indoor_cameos_holder)
		_indoor_cameos_holder.free()
	_indoor_cameos_holder = null
	_indoor_cameo_room_sig = ""


func _sync_indoor_cameos(k: Node) -> void:
	if k == null or not k.has_method("_has_live_interior_stage") or not bool(k.call("_has_live_interior_stage")):
		if not _indoor_cameo_actors.is_empty() or _indoor_cameos_holder != null:
			_clear_indoor_cameos()
		return
	var stg: Node = k.get("_interior_stage") as Node
	if stg == null or not is_instance_valid(stg) or not bool(stg.get("is_active")):
		if not _indoor_cameo_actors.is_empty() or _indoor_cameos_holder != null:
			_clear_indoor_cameos()
		return
	var site_s := String(stg.get("site_id"))
	if not IsleIndoorWorldScript.is_player_home_site(site_s):
		if not _indoor_cameo_actors.is_empty() or _indoor_cameos_holder != null:
			_clear_indoor_cameos()
		return
	var active_hid := IsleIndoorWorldScript.home_id_from_site_id(site_s)
	var active_rid := String(stg.get("room_id"))
	var sig := "%s|%s" % [active_hid, active_rid]
	if sig != _indoor_cameo_room_sig:
		_clear_indoor_cameos()
		_indoor_cameo_room_sig = sig

	var wanted: Array[String] = []
	for tid in _tourist_order:
		var t := _tourists[tid] as Dictionary
		if String(t.get("state", "")) == STATE_INSIDE_VENUE and String(t.get("venue_home_id", "")) == active_hid and String(t.get("venue_room_id", "main")) == active_rid:
			wanted.append(tid)

	for existing_k in _indoor_cameo_actors.keys().duplicate():
		var ek := String(existing_k)
		if not wanted.has(ek):
			_remove_one_indoor_cameo(ek)

	if wanted.is_empty():
		return
	if _indoor_cameos_holder == null or not is_instance_valid(_indoor_cameos_holder) or _indoor_cameos_holder.get_parent() != stg:
		_indoor_cameos_holder = Node3D.new()
		_indoor_cameos_holder.name = "InteriorTourists"
		stg.add_child(_indoor_cameos_holder)

	var pitch_d: float = float(k.game.get("cam_pitch_deg")) if (k.get("game") != null) else -28.5
	var yaw_d: float = float(k.game.get("cam_yaw_deg")) if (k.get("game") != null) else 0.0
	for idx in range(wanted.size()):
		var tid_w := wanted[idx]
		var t_w := _tourists[tid_w] as Dictionary
		var c_act: ValleyResidentActor = null
		var is_new_cameo := false
		if _indoor_cameo_actors.has(tid_w) and is_instance_valid(_indoor_cameo_actors[tid_w]):
			c_act = _indoor_cameo_actors[tid_w] as ValleyResidentActor
		else:
			is_new_cameo = true
			c_act = ValleyResidentActor.new()
			c_act.name = "IndoorTourist_" + tid_w
			c_act.char_id = tid_w
			c_act.symbol_only_reactions = true
			_indoor_cameos_holder.add_child(c_act)
			var stand_x := clampf(-1.6 + float(idx) * 1.35, -3.2, 3.2)
			var stand_p := Vector3(stand_x, 0.0, 2.2)
			var suid := String(t_w.get("indoor_seat_uid", ""))
			if not suid.is_empty() and stg.has_method("get_furniture_entry"):
				var fent: Dictionary = stg.call("get_furniture_entry", suid) as Dictionary
				if fent.has("world_pos") and fent["world_pos"] is Vector3:
					stand_p = (fent["world_pos"] as Vector3) + Vector3(0.0, 0.0, 0.85)
			stand_p.y = 0.0
			c_act.setup_resident_from_record(t_w["char_rec"] as Dictionary, stand_p, {}, pitch_d, yaw_d, false)
			c_act.begin_driven_control()
			c_act.apply_driven_motion(stand_p, Vector2(0.0, -1.0), 0.0, 0.0)
			_indoor_cameo_actors[tid_w] = c_act

		var phase_w := String(t_w.get("indoor_phase", ""))
		var seat_info_w: Dictionary = t_w.get("indoor_seat_info", {}) as Dictionary if (t_w.get("indoor_seat_info") is Dictionary) else {}
		if phase_w == "linger" and seat_info_w.has("anchor_pos"):
			if not c_act.is_seated_or_seating():
				c_act.end_driven_control()
				c_act.sit_at_socket(seat_info_w, true)
				c_act.show_pixel_bubble("coffee" if not String(t_w.get("last_purchased_item_id", "")).is_empty() else "sparkle", "", 3.0)
		else:
			if c_act.is_seated_or_seating():
				c_act.stand_up_to(c_act.last_stand_pos, true)
				c_act.begin_driven_control()
			if is_new_cameo:
				c_act.show_pixel_bubble("sparkle" if phase_w == "linger" else "idea", "", 2.4)
