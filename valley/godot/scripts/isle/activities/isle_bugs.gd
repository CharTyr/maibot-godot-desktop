extends RefCounted
class_name IsleBugs
## Complete ACNH Multi-Habitat Procedural 3D Bug Spawning, Sneaking & Net-Catching Engine.
## Spawns seasonal/hourly/weather-filtered 3D bugs across flying, flowers, trees, stumps, rocks,
## water_surface, and ground habitats; supports sneaking approach & net catch with zero durability loss on whiff!

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleToolRingScript = preload("res://scripts/isle/player/isle_tool_ring.gd")
const IsleCritterpediaScript = preload("res://scripts/isle/meta/isle_critterpedia.gd")
const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")
const IsleRngScript = preload("res://scripts/isle/core/isle_rng.gd")

const MAX_ACTIVE_BUGS: int = 8

var active_bugs: Dictionary = {} # uid -> {uid, bug_id, habitat, cell: Vector2i, world_pos: Vector3, phase: float, flight_center: Vector3}
var _spawn_seq: int = 0


func reset_runtime() -> void:
	active_bugs.clear()


static func get_eligible_bugs(db: IsleContentDBScript, habitat: String, hemisphere: String, month: int, hour: int, is_raining: bool) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if db == null:
		return out
	for b in db.bugs:
		var bd := b as Dictionary
		if not habitat.is_empty() and String(bd.get("habitat", "")) != habitat:
			continue
		if IsleContentDBScript.is_critter_active(bd, hemisphere, month, hour, is_raining):
			out.append(bd)
	return out


func refresh_nearby_bugs(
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
	var drop_uids: Array[String] = []
	for uid in active_bugs.keys():
		var bd := active_bugs[uid] as Dictionary
		var bc: Vector2i = bd["cell"] as Vector2i
		if Vector2(float(bc.x - player_cell.x), float(bc.y - player_cell.y)).length() > 22.0:
			drop_uids.append(String(uid))
	for d in drop_uids:
		active_bugs.erase(d)

	if active_bugs.size() >= MAX_ACTIVE_BUGS:
		return

	var rng := IsleRngScript.for_stream(world_seed, "bug_spawn", _spawn_seq + month * 100 + hour)
	var all_active := get_eligible_bugs(db, "", hemisphere, month, hour, is_raining)
	if all_active.is_empty():
		return

	for _a in range(30):
		if active_bugs.size() >= MAX_ACTIVE_BUGS:
			break
		var pick := all_active[rng.randi_range(0, all_active.size() - 1)]
		var hab := String(pick.get("habitat", "flying"))
		var spot := _find_habitat_cell(player_cell, hab, tile_map, rng)
		if spot.x < 0:
			continue
		if _has_bug_near(spot, 3.0):
			continue
		spawn_bug_at(String(pick["id"]), spot, tile_map, db, rng.randf() * TAU)


func spawn_bug_at(bug_id: String, cell: Vector2i, tile_map: IsleTileMapScript, db: IsleContentDBScript, phase: float = 0.0) -> Dictionary:
	var bdef := db.get_bug(bug_id) if db != null else {}
	if bdef.is_empty() or tile_map == null:
		return {}
	_spawn_seq += 1
	var uid := "bug_%d" % _spawn_seq
	var hab := String(bdef.get("habitat", "flying"))
	var wp := tile_map.cell_center_world(cell.x, cell.y)
	wp.y = tile_map.world_surface_y(wp.x, wp.z)
	if hab == "flying" or hab == "water_surface":
		wp.y += 1.05
	elif hab == "trees":
		wp.y += 1.25
		wp.z += 0.45
	elif hab == "flowers" or hab == "stumps" or hab == "rocks":
		wp.y += 0.45
	else:
		wp.y += 0.10
	var rec := {
		"uid": uid,
		"bug_id": bug_id,
		"habitat": hab,
		"cell": cell,
		"world_pos": wp,
		"flight_center": wp,
		"phase": phase,
	}
	active_bugs[uid] = rec
	return rec


func tick_bugs(time_sec: float) -> void:
	for uid in active_bugs.keys():
		var rec := active_bugs[uid] as Dictionary
		var hab := String(rec.get("habitat", "flying"))
		var fc: Vector3 = rec["flight_center"] as Vector3
		var ph := float(rec.get("phase", 0.0))
		if hab == "flying" or hab == "water_surface":
			var wp := fc + Vector3(cos(time_sec * 1.2 + ph) * 1.15, sin(time_sec * 3.2 + ph) * 0.22, sin(time_sec * 0.95 + ph) * 0.95)
			rec["world_pos"] = wp
			active_bugs[uid] = rec


func swing_net(
	player_world_pos: Vector3,
	facing_xz: Vector2,
	pockets: IslePocketsScript,
	db: IsleContentDBScript,
	critterpedia: IsleCritterpediaScript,
	nook_miles: IsleNookMilesScript,
	date_str: String,
	world_seed: int
) -> Dictionary:
	var eq := IsleToolRingScript.get_equipped_tool_info(pockets, db)
	if String(eq.get("tool_kind", "")) != "net":
		return {"ok": false, "reason": "need_net"}

	var best_uid := ""
	var best_d := 2.95
	var fdir := facing_xz.normalized() if facing_xz.length() > 0.05 else Vector2(0.0, 1.0)
	for uid in active_bugs.keys():
		var rec := active_bugs[uid] as Dictionary
		var wp: Vector3 = rec["world_pos"] as Vector3
		var dv := Vector2(wp.x - player_world_pos.x, wp.z - player_world_pos.z)
		var d := dv.length()
		if d > best_d:
			continue
		if d > 0.7 and dv.normalized().dot(fdir) < -0.25:
			continue
		best_d = d
		best_uid = String(uid)

	if best_uid.is_empty():
		# Whiffed net swing: scares any bug within 3.6m, costs 0 durability!
		var scared: Array[String] = []
		for uid in active_bugs.keys():
			var wp: Vector3 = (active_bugs[uid] as Dictionary)["world_pos"] as Vector3
			if Vector2(wp.x - player_world_pos.x, wp.z - player_world_pos.z).length() < 3.6:
				scared.append(String(uid))
		for su in scared:
			active_bugs.erase(su)
		return {"ok": false, "reason": "missed", "scared_count": scared.size()}

	var caught: Dictionary = active_bugs[best_uid] as Dictionary
	active_bugs.erase(best_uid)
	var bid := String(caught.get("bug_id", "bug_common_butterfly"))
	var bdef := db.get_bug(bid)
	var rng := IsleRngScript.for_stream(world_seed, "bug_catch_%s" % bid, _spawn_seq * 17 + 3)
	var cm_val := snappedf(rng.randf_range(3.5, 14.5), 0.1)
	var vr := rng.randf()
	var variant := "classic"
	if vr > 0.93:
		variant = "midnight_gleam"
	elif vr > 0.84:
		variant = "sakura_tint"
	elif vr > 0.72:
		variant = "amber_sheen"

	var kept := false
	if pockets.can_add(bid, 1, variant, {"cm": cm_val}):
		pockets.add_item(bid, 1, -1, variant, {"cm": cm_val})
		kept = true
	var log_res := critterpedia.record_catch(bid, "bug", cm_val, date_str, variant, nook_miles) if critterpedia != null else {}
	var dur := IsleToolRingScript.consume_equipped_durability(pockets, db, nook_miles)
	return {
		"ok": true,
		"bug_id": bid,
		"name": String(bdef.get("name", bid)),
		"cm": cm_val,
		"variant": variant,
		"kept_in_pocket": kept,
		"is_new": bool(log_res.get("is_new", false)),
		"tool_broke": bool(dur.get("broke", false)),
	}


func _find_habitat_cell(player_cell: Vector2i, hab: String, tile_map: IsleTileMapScript, rng: Variant) -> Vector2i:
	if hab in ["flowers", "trees", "stumps", "rocks"]:
		var candidates: Array[Vector2i] = []
		for pv in tile_map.placements.values():
			var p := pv as Dictionary
			var pk := String(p.get("kind", ""))
			var ok_k := (hab == "flowers" and pk == "flower") \
				or (hab == "stumps" and pk == "stump") \
				or (hab == "rocks" and pk == "rock") \
				or (hab == "trees" and pk in ["tree", "fruit_tree", "hardwood_tree", "cedar_tree"])
			if not ok_k:
				continue
			var cc := Vector2i(int(p.get("cx", 0)), int(p.get("cz", 0)))
			var dist := Vector2(float(cc.x - player_cell.x), float(cc.y - player_cell.y)).length()
			if dist >= 3.0 and dist <= 16.0:
				candidates.append(cc)
		if not candidates.is_empty():
			return candidates[rng.randi_range(0, candidates.size() - 1)]
		return Vector2i(-1, -1)

	for _i in range(20):
		var cx := clampi(player_cell.x + rng.randi_range(-13, 13), 8, IsleTileMapScript.WIDTH - 9)
		var cz := clampi(player_cell.y + rng.randi_range(-13, 13), 8, IsleTileMapScript.HEIGHT - 9)
		if Vector2(float(cx - player_cell.x), float(cz - player_cell.y)).length() < 3.0:
			continue
		var g := tile_map.get_ground(cx, cz)
		if hab == "water_surface":
			if g == IsleTileMapScript.Ground.RIVER or g == IsleTileMapScript.Ground.POND:
				return Vector2i(cx, cz)
		else:
			if g == IsleTileMapScript.Ground.GRASS or g == IsleTileMapScript.Ground.BEACH:
				return Vector2i(cx, cz)
	return Vector2i(-1, -1)


func _has_bug_near(cell: Vector2i, min_dist: float) -> bool:
	for bv in active_bugs.values():
		var bc: Vector2i = (bv as Dictionary)["cell"] as Vector2i
		if Vector2(float(bc.x - cell.x), float(bc.y - cell.y)).length() < min_dist:
			return true
	return false
