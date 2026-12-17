extends RefCounted
class_name IsleFishing
## Complete ACNH Multi-Habitat Seasonal Fishing Activity Engine.
## Handles river / clifftop / river_mouth / pond / pier / sea habitat detection,
## shadow spawning (sizes 1..7), Fish Bait instant spawn, cast -> nibble (1..4) -> bite (!) -> reel,
## forgiving 1.15s bite window, exact length/variant roll, and zero durability loss on missed casts!

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleToolRingScript = preload("res://scripts/isle/player/isle_tool_ring.gd")
const IsleCritterpediaScript = preload("res://scripts/isle/meta/isle_critterpedia.gd")
const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")
const IsleRngScript = preload("res://scripts/isle/core/isle_rng.gd")

const BITE_WINDOW_SEC: float = 1.15
const MAX_ACTIVE_SHADOWS: int = 8

## Runtime active fishing state
var active_shadows: Dictionary = {} # uid -> {uid, fish_id, habitat, cell: Vector2i, shadow: int, world_pos: Vector3}
var cast_state: String = "idle" # idle, waiting, nibbling, biting
var cast_bobber_cell: Vector2i = Vector2i(-1, -1)
var cast_bobber_pos: Vector3 = Vector3.ZERO
var hooked_shadow_uid: String = ""
var state_timer: float = 0.0
var nibbles_remaining: int = 0
var _spawn_seq: int = 0


func reset_runtime() -> void:
	active_shadows.clear()
	cancel_cast()


func cancel_cast() -> void:
	cast_state = "idle"
	hooked_shadow_uid = ""
	state_timer = 0.0
	nibbles_remaining = 0


static func detect_water_habitat(tile_map: IsleTileMapScript, cell: Vector2i) -> String:
	if tile_map == null or not tile_map.in_bounds(cell.x, cell.y):
		return ""
	var g := tile_map.get_ground(cell.x, cell.y)
	if g == IsleTileMapScript.Ground.SEA:
		# Check proximity to pier landmark
		var pier_v: Variant = tile_map.landmarks.get("pier_tile", null)
		if pier_v is Array and (pier_v as Array).size() >= 2:
			var pc := Vector2i(int((pier_v as Array)[0]), int((pier_v as Array)[1]))
			if Vector2(float(cell.x - pc.x), float(cell.y - pc.y)).length() <= 5.5:
				return "pier"
		return "sea"
	if g == IsleTileMapScript.Ground.POND:
		return "pond"
	if g == IsleTileMapScript.Ground.RIVER:
		if tile_map.get_height(cell.x, cell.y) >= 2:
			return "clifftop"
		# Check if adjacent to ocean -> river_mouth!
		for dz in range(-2, 3):
			for dx in range(-2, 3):
				if tile_map.in_bounds(cell.x + dx, cell.y + dz) and tile_map.get_ground(cell.x + dx, cell.y + dz) == IsleTileMapScript.Ground.SEA:
					return "river_mouth"
		return "river"
	return ""


static func get_eligible_fish(db: IsleContentDBScript, habitat: String, hemisphere: String, month: int, hour: int, is_raining: bool) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if db == null or habitat.is_empty():
		return out
	for f in db.fish:
		var fd := f as Dictionary
		var fhab := String(fd.get("habitat", ""))
		var hab_ok := (fhab == habitat) or (habitat == "pier" and fhab == "sea") or (habitat == "clifftop" and fhab == "river")
		if not hab_ok:
			continue
		if IsleContentDBScript.is_critter_active(fd, hemisphere, month, hour, is_raining):
			out.append(fd)
	# Guaranteed fallback if narrow window yielded empty
	if out.is_empty():
		for f in db.fish:
			var fd := f as Dictionary
			if String(fd.get("habitat", "")) == ("sea" if habitat == "pier" else ("river" if habitat in ["clifftop", "river_mouth"] else habitat)):
				out.append(fd)
	return out


func refresh_nearby_shadows(
	player_cell: Vector2i,
	tile_map: IsleTileMapScript,
	db: IsleContentDBScript,
	hemisphere: String,
	month: int,
	hour: int,
	is_raining: bool,
	world_seed: int
) -> void:
	if tile_map == null or db == null:
		return
	# Despawn far shadows (> 22 tiles from player)
	var drop_uids: Array[String] = []
	for uid in active_shadows.keys():
		if uid == hooked_shadow_uid:
			continue
		var sd := active_shadows[uid] as Dictionary
		var sc: Vector2i = sd["cell"] as Vector2i
		if Vector2(float(sc.x - player_cell.x), float(sc.y - player_cell.y)).length() > 22.0:
			drop_uids.append(String(uid))
	for d in drop_uids:
		active_shadows.erase(d)

	if active_shadows.size() >= MAX_ACTIVE_SHADOWS:
		return

	var rng := IsleRngScript.for_stream(world_seed, "fish_spawn", _spawn_seq + month * 100 + hour)
	for _attempt in range(36):
		if active_shadows.size() >= MAX_ACTIVE_SHADOWS:
			break
		var cx := clampi(player_cell.x + rng.randi_range(-14, 14), 2, IsleTileMapScript.WIDTH - 3)
		var cz := clampi(player_cell.y + rng.randi_range(-14, 14), 2, IsleTileMapScript.HEIGHT - 3)
		var hab := detect_water_habitat(tile_map, Vector2i(cx, cz))
		if hab.is_empty():
			continue
		if _has_shadow_near(Vector2i(cx, cz), 3.0):
			continue
		spawn_shadow_at(Vector2i(cx, cz), tile_map, db, hemisphere, month, hour, is_raining, world_seed)


func spawn_shadow_at(
	cell: Vector2i,
	tile_map: IsleTileMapScript,
	db: IsleContentDBScript,
	hemisphere: String,
	month: int,
	hour: int,
	is_raining: bool,
	world_seed: int
) -> Dictionary:
	var hab := detect_water_habitat(tile_map, cell)
	if hab.is_empty():
		return {}
	var pool := get_eligible_fish(db, hab, hemisphere, month, hour, is_raining)
	if pool.is_empty():
		return {}
	_spawn_seq += 1
	var rng := IsleRngScript.for_stream(world_seed, "fish_pick", _spawn_seq * 31 + cell.x * 7 + cell.y)
	# Weight rarer high-price fish slightly lower than common fish
	var total_w := 0.0
	var weights: Array[float] = []
	for fd in pool:
		var price := maxf(100.0, float(fd.get("price", 200)))
		var w := clampf(1800.0 / price, 0.18, 6.0)
		weights.append(w)
		total_w += w
	var r := rng.randf() * total_w
	var chosen: Dictionary = pool[0]
	var acc := 0.0
	for i in range(pool.size()):
		acc += weights[i]
		if r <= acc:
			chosen = pool[i]
			break
	var uid := "fsh_%d" % _spawn_seq
	var wp := tile_map.cell_center_world(cell.x, cell.y)
	wp.y = tile_map.world_surface_y(wp.x, wp.z) + 0.06
	var rec := {
		"uid": uid,
		"fish_id": String(chosen["id"]),
		"habitat": hab,
		"cell": cell,
		"shadow": int(chosen.get("shadow", 2)),
		"world_pos": wp,
		"facing": rng.randf() * TAU,
	}
	active_shadows[uid] = rec
	return rec


func scatter_bait(
	player_cell: Vector2i,
	facing_dir: Vector2i,
	tile_map: IsleTileMapScript,
	pockets: IslePocketsScript,
	db: IsleContentDBScript,
	hemisphere: String,
	month: int,
	hour: int,
	is_raining: bool,
	world_seed: int
) -> Dictionary:
	if pockets.count_item("fish_bait") < 1:
		return {"ok": false, "reason": "no_bait"}
	var target_water := find_water_cell_ahead(player_cell, facing_dir, tile_map)
	if target_water.x < 0:
		return {"ok": false, "reason": "no_water_ahead"}
	pockets.consume_items({"fish_bait": 1})
	var sh := spawn_shadow_at(target_water, tile_map, db, hemisphere, month, hour, is_raining, world_seed)
	return {"ok": not sh.is_empty(), "shadow": sh, "cell": target_water}


func find_water_cell_ahead(player_cell: Vector2i, facing_dir: Vector2i, tile_map: IsleTileMapScript) -> Vector2i:
	var dir := Vector2i(clampi(facing_dir.x, -1, 1), clampi(facing_dir.y, -1, 1))
	if dir != Vector2i.ZERO:
		for dist: int in [1, 2, 3]:
			var c: Vector2i = player_cell + dir * dist
			if not detect_water_habitat(tile_map, c).is_empty():
				return c
	# Fallback check 8 surrounding cells
	for off: Vector2i in [Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 2), Vector2i(0, -2), Vector2i(2, 0), Vector2i(-2, 0)]:
		var c: Vector2i = player_cell + off
		if not detect_water_habitat(tile_map, c).is_empty():
			return c
	return Vector2i(-1, -1)


func cast_rod(
	player_cell: Vector2i,
	facing_dir: Vector2i,
	tile_map: IsleTileMapScript,
	pockets: IslePocketsScript,
	db: IsleContentDBScript,
	hemisphere: String,
	month: int,
	hour: int,
	is_raining: bool,
	world_seed: int
) -> Dictionary:
	var eq := IsleToolRingScript.get_equipped_tool_info(pockets, db)
	if String(eq.get("tool_kind", "")) != "rod":
		return {"ok": false, "reason": "need_rod"}
	var wcell := find_water_cell_ahead(player_cell, facing_dir, tile_map)
	if wcell.x < 0:
		return {"ok": false, "reason": "no_water_ahead"}

	cast_bobber_cell = wcell
	cast_bobber_pos = tile_map.cell_center_world(wcell.x, wcell.y)
	cast_bobber_pos.y = tile_map.world_surface_y(cast_bobber_pos.x, cast_bobber_pos.z) + 0.08

	# Find nearest existing shadow within 3.2 tiles, or spawn one cleanly so fishing feels responsive!
	var best_uid := ""
	var best_d := 3.2
	for uid in active_shadows.keys():
		var sc: Vector2i = (active_shadows[uid] as Dictionary)["cell"] as Vector2i
		var d := Vector2(float(sc.x - wcell.x), float(sc.y - wcell.y)).length()
		if d < best_d:
			best_d = d
			best_uid = String(uid)
	if best_uid.is_empty():
		var fresh := spawn_shadow_at(wcell, tile_map, db, hemisphere, month, hour, is_raining, world_seed)
		best_uid = String(fresh.get("uid", ""))
	if best_uid.is_empty():
		cast_state = "idle"
		return {"ok": false, "reason": "no_fish_here"}

	hooked_shadow_uid = best_uid
	var rng := IsleRngScript.for_stream(world_seed, "fish_nibble", _spawn_seq)
	nibbles_remaining = rng.randi_range(1, 3)
	cast_state = "waiting"
	state_timer = 0.75
	return {"ok": true, "bobber_cell": wcell, "shadow_uid": best_uid, "nibbles": nibbles_remaining}


func tick_cast(delta: float) -> Dictionary:
	## Advances cast state machine: waiting -> nibbling (1..3 dips) -> biting (! 1.15s) -> escaped.
	if cast_state == "idle":
		return {"event": "none"}
	state_timer -= delta
	if state_timer > 0.0:
		return {"event": "none"}
	if cast_state == "waiting":
		if nibbles_remaining > 0:
			nibbles_remaining -= 1
			cast_state = "nibbling"
			state_timer = 0.65
			return {"event": "nibble"}
		cast_state = "biting"
		state_timer = BITE_WINDOW_SEC
		return {"event": "bite"}
	if cast_state == "nibbling":
		cast_state = "waiting"
		state_timer = 0.55
		return {"event": "none"}
	if cast_state == "biting":
		# Fish got away! Zero durability penalty!
		var escaped_uid := hooked_shadow_uid
		active_shadows.erase(escaped_uid)
		cancel_cast()
		return {"event": "escaped"}
	return {"event": "none"}


func reel_in(
	pockets: IslePocketsScript,
	db: IsleContentDBScript,
	critterpedia: IsleCritterpediaScript,
	nook_miles: IsleNookMilesScript,
	date_str: String,
	world_seed: int
) -> Dictionary:
	if cast_state == "idle":
		return {"ok": false, "reason": "not_cast"}
	if cast_state != "biting":
		# Early pull scares the fish, costs 0 durability (authentic ACNH!)
		active_shadows.erase(hooked_shadow_uid)
		cancel_cast()
		return {"ok": false, "reason": "pulled_too_early", "escaped": true}

	var sh: Dictionary = active_shadows.get(hooked_shadow_uid, {}) as Dictionary
	active_shadows.erase(hooked_shadow_uid)
	cancel_cast()
	if sh.is_empty():
		return {"ok": false, "reason": "no_fish"}

	var fid := String(sh.get("fish_id", "fish_crucian_carp"))
	var fdef := db.get_fish(fid)
	var rng := IsleRngScript.for_stream(world_seed, "fish_catch_%s" % fid, _spawn_seq * 19 + 7)
	var cm_min := float(fdef.get("cm_min", 15.0))
	var cm_max := float(fdef.get("cm_max", 35.0))
	var cm_val := snappedf(rng.randf_range(cm_min, cm_max), 0.1)
	var vr := rng.randf()
	var variant := "classic"
	if vr > 0.94:
		variant = "midnight_gleam"
	elif vr > 0.85:
		variant = "sakura_tint"
	elif vr > 0.72:
		variant = "amber_sheen"

	var kept_in_pocket := false
	if pockets.can_add(fid, 1, variant, {"cm": cm_val}):
		pockets.add_item(fid, 1, -1, variant, {"cm": cm_val})
		kept_in_pocket = true

	var log_res := critterpedia.record_catch(fid, "fish", cm_val, date_str, variant, nook_miles) if critterpedia != null else {}
	var dur := IsleToolRingScript.consume_equipped_durability(pockets, db, nook_miles)
	return {
		"ok": true,
		"fish_id": fid,
		"name": String(fdef.get("name", fid)),
		"cm": cm_val,
		"variant": variant,
		"kept_in_pocket": kept_in_pocket,
		"is_new": bool(log_res.get("is_new", false)),
		"is_record": bool(log_res.get("is_record", false)),
		"tool_broke": bool(dur.get("broke", false)),
	}


func _has_shadow_near(cell: Vector2i, min_dist: float) -> bool:
	for sv in active_shadows.values():
		var sc: Vector2i = (sv as Dictionary)["cell"] as Vector2i
		if Vector2(float(sc.x - cell.x), float(sc.y - cell.y)).length() < min_dist:
			return true
	return false
