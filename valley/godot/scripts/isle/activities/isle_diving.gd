extends RefCounted
class_name IsleDiving
## Deep-Sea Creature Diving Engine & Floating Sea Otter `otter_langzhe` (Opus M5 §2 & Carbon §1.5/2.3).
## - 32 authentic ACNH deep-sea species (`sea_*`) + rare `natural_pearl` (NEVER written to Critterpedia!).
## - 5 shadow sizes (1..5) x 4 speed tiers (0..3) with authentic ACNH fast-shadow creep-dive feel:
##   initiating a dive directly above a speed-3 shadow within 0.9m NEVER triggers flee!
## - Server-derived deterministic species from `spawn_id = "%d:%d:%d" % [gate_dk, hour, serial]` (`serial < 64`).
## - Anti-replay persisted `caught` list (max 256 per day, reset on day rollover).
## - Daily first `sea_scallop` summons offshore sea otter `otter_langzhe` (1 trade per `gate_dk`).

const IsleSeaFieldScript = preload("res://scripts/isle/world/isle_sea_field.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleCritterpediaScript = preload("res://scripts/isle/meta/isle_critterpedia.gd")
const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")
const IsleDiyScript = preload("res://scripts/isle/activities/isle_diy.gd")
const IsleRngScript = preload("res://scripts/isle/core/isle_rng.gd")

const MAX_ACTIVE_SHADOWS: int = 5
const MIN_SEA_SPACING_CELLS: float = 4.5
const MAX_CAUGHT_PER_DAY: int = 256
const MAX_SERIAL_PER_HOUR: int = 64
const PEARL_CHANCE_PCT: int = 8 # 8% spawn chance for a rare Natural Pearl!

# Persisted state (Opus §1.3)
var day_key: int = -1
var caught: Array[String] = [] # spawn_ids caught today (capped at 256)
var otter_spawn_dk: int = -1
var otter_traded_dk: int = -1

# Pure runtime state (NEVER persisted)
var active_spawns: Dictionary = {} # spawn_id -> {spawn_id, is_pearl, sea_id, shadow, speed, bubble, cell, world_pos, vel_xz, phase}
var otter_active_pos: Vector3 = Vector3.ZERO
var otter_visible: bool = false
var _next_serial: int = 0
var _last_spawn_hour_key: String = ""


func reset_fresh() -> void:
	day_key = -1
	caught.clear()
	otter_spawn_dk = -1
	otter_traded_dk = -1
	reset_runtime()


func reset_runtime() -> void:
	active_spawns.clear()
	otter_visible = false
	otter_active_pos = Vector3.ZERO
	_next_serial = 0
	_last_spawn_hour_key = ""


func export_runtime_ephemeral() -> Dictionary:
	return {
		"active_spawns": active_spawns.duplicate(true),
		"otter_active_pos": otter_active_pos,
		"otter_visible": otter_visible,
		"next_serial": _next_serial,
		"last_spawn_hour_key": _last_spawn_hour_key,
	}


func import_runtime_ephemeral(snap: Dictionary) -> void:
	if snap.is_empty():
		return
	active_spawns = (snap.get("active_spawns", {}) as Dictionary).duplicate(true)
	otter_active_pos = snap.get("otter_active_pos", Vector3.ZERO) as Vector3
	otter_visible = bool(snap.get("otter_visible", false))
	_next_serial = int(snap.get("next_serial", 0))
	_last_spawn_hour_key = String(snap.get("last_spawn_hour_key", ""))


func has_pending_otter(cur_dk: int, hw_dk: int) -> bool:
	if cur_dk < hw_dk:
		return false
	var gate_dk := maxi(cur_dk, hw_dk)
	return otter_spawn_dk == gate_dk and otter_traded_dk < gate_dk


func restore_otter_if_pending(cur_dk: int, hw_dk: int, sea_field: IsleSeaFieldScript, anchor_pos: Vector3 = Vector3.ZERO) -> bool:
	## Re-materializes untraded same-day sea otter `otter_langzhe` cleanly after save reload or rollback!
	if not has_pending_otter(cur_dk, hw_dk):
		otter_visible = false
		return false
	if otter_visible and (sea_field == null or sea_field.is_swimmable_world(otter_active_pos.x, otter_active_pos.z)):
		return true
	if sea_field != null and sea_field.tile_map != null:
		if anchor_pos.length_squared() > 0.01:
			for off_o in [Vector3(-2.6, 0.0, 0.4), Vector3(2.6, 0.0, 0.4), Vector3(0.0, 0.0, 2.6), Vector3(0.0, 0.0, -2.6), Vector3(-2.2, 0.0, 1.8), Vector3(2.2, 0.0, 1.8)]:
				var cand_o: Vector3 = anchor_pos + off_o
				if sea_field.is_swimmable_world(cand_o.x, cand_o.z):
					otter_active_pos = Vector3(cand_o.x, IsleTileMapScript.WATER_SURFACE_Y, cand_o.z)
					otter_visible = true
					return true
		var sea_keys: Array = sea_field._sea_to_exit.keys()
		if not sea_keys.is_empty():
			var sc: Vector2i = sea_keys[0] as Vector2i
			var sw := sea_field.tile_map.cell_center_world(sc.x, sc.y)
			otter_active_pos = Vector3(sw.x, IsleTileMapScript.WATER_SURFACE_Y, sw.z)
			otter_visible = true
			return true
	otter_visible = false
	return false


func on_day(dk: int) -> void:
	if dk > day_key:
		day_key = dk
		caught.clear()
		reset_runtime()


static func get_eligible_sea_creatures(db: IsleContentDBScript, hemisphere: String, month: int, hour: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if db == null:
		return out
	for sc_v in db.sea_creatures:
		if sc_v is Dictionary:
			var scd := sc_v as Dictionary
			if IsleContentDBScript.is_critter_active(scd, hemisphere, month, hour, false):
				out.append(scd)
	if out.is_empty():
		# Fallback to year-round species so sea is never empty
		for sc_v2 in db.sea_creatures:
			if sc_v2 is Dictionary:
				out.append(sc_v2 as Dictionary)
	return out


static func derive_spawn_spec(world_seed: int, gate_dk: int, hour: int, serial: int, db: IsleContentDBScript, hemisphere: String, month: int) -> Dictionary:
	## Pure server-side deterministic species/pearl derivation from `spawn_id` (Opus §2 anti-cheat).
	var rng := IsleRngScript.for_stream(world_seed, "sea_spawn", gate_dk, "%d:%d" % [hour, serial])
	if rng.randi_range(0, 99) < PEARL_CHANCE_PCT:
		return {
			"is_pearl": true,
			"item_id": "natural_pearl",
			"name": "天然珍珠",
			"shadow": 1,
			"speed": 0,
			"bubble": "glint",
			"cm": 1.6,
			"quip": "捞到了天然珍珠！！深海里最温润耀眼的珍宝！",
		}
	var pool := get_eligible_sea_creatures(db, hemisphere, month, hour)
	if pool.is_empty():
		return {}
	# Weight by inverse price so common species appear more often than 15,000-Bell Gigas Giant Clam
	var weights: Array[int] = []
	var total_w := 0
	for scd in pool:
		var p := int(scd.get("price", 1000))
		var w := 12 if p <= 1000 else (8 if p <= 2500 else (4 if p <= 6000 else 2))
		weights.append(w)
		total_w += w
	var roll := rng.randi_range(0, maxi(0, total_w - 1))
	var chosen := pool[0]
	var acc := 0
	for i in range(pool.size()):
		acc += weights[i]
		if roll < acc:
			chosen = pool[i]
			break
	var cm_min := float(chosen.get("cm_min", 10.0))
	var cm_max := float(chosen.get("cm_max", 20.0))
	var cm := snappedf(rng.randf_range(cm_min, cm_max), 0.1)
	return {
		"is_pearl": false,
		"item_id": String(chosen.get("id", "sea_starfish")),
		"name": String(chosen.get("name", "海星")),
		"shadow": int(chosen.get("shadow", 2)),
		"speed": int(chosen.get("speed", 1)),
		"bubble": String(chosen.get("bubble", "pulse")),
		"cm": cm,
		"quip": String(chosen.get("quip", "捞到了深海生物！")),
	}


static func parse_spawn_id(spawn_id: String) -> Dictionary:
	var parts := spawn_id.split(":")
	if parts.size() != 3:
		return {"ok": false}
	if not parts[0].is_valid_int() or not parts[1].is_valid_int() or not parts[2].is_valid_int():
		return {"ok": false}
	var dk := int(parts[0])
	var hr := int(parts[1])
	var ser := int(parts[2])
	if hr < 0 or hr > 23 or ser < 0 or ser >= MAX_SERIAL_PER_HOUR:
		return {"ok": false}
	return {"ok": true, "dk": dk, "hour": hr, "serial": ser}


static func caught_key(canon_id: String, scope_prefix: String = "") -> String:
	var clean_scope := scope_prefix.strip_edges()
	if clean_scope.is_empty():
		return canon_id
	return "%s:%s" % [clean_scope, canon_id]


func refresh_nearby_spawns(
	player_cell: Vector2i,
	sea_field: IsleSeaFieldScript,
	db: IsleContentDBScript,
	world_seed: int,
	gate_dk: int,
	hemisphere: String,
	month: int,
	hour: int,
	keep_cell: Vector2i = Vector2i(-1, -1),
	caught_scope: String = "",
	extra_keep_cells: Array = []
) -> void:
	if sea_field == null or sea_field.tile_map == null or db == null:
		return
	var hr_key := "%d:%d" % [gate_dk, hour]
	if hr_key != _last_spawn_hour_key:
		_last_spawn_hour_key = hr_key
		_next_serial = 0
	# Prune spawns far away (>18 cells from player, camera, AND any swimming residents) or from another hour/day
	var prefix := "%s:" % hr_key
	for sid in active_spawns.keys():
		var sd := active_spawns[sid] as Dictionary
		var sc: Vector2i = sd.get("cell", Vector2i(-99, -99)) as Vector2i
		var far_p := Vector2(sc - player_cell).length() > 18.0
		var far_c := (keep_cell.x < 0) or (Vector2(sc - keep_cell).length() > 18.0)
		var far_e := true
		for ek_v in extra_keep_cells:
			if ek_v is Vector2i and Vector2(sc - (ek_v as Vector2i)).length() <= 18.0:
				far_e = false
				break
		if not String(sid).begins_with(prefix) or caught.has(caught_key(String(sid), caught_scope)) or (far_p and far_c and far_e):
			active_spawns.erase(sid)
	if sea_field._sea_to_exit.is_empty():
		return
	var evict_far_sid := ""
	if active_spawns.size() >= MAX_ACTIVE_SHADOWS:
		var near_player := 0
		var peer_anchors: Array[Vector2i] = []
		if keep_cell.x >= 0 and Vector2(keep_cell - player_cell).length() > 15.0:
			peer_anchors.append(keep_cell)
		for ek_v in extra_keep_cells:
			if ek_v is Vector2i:
				var ec: Vector2i = ek_v as Vector2i
				if Vector2(ec - player_cell).length() > 15.0 and not peer_anchors.has(ec):
					peer_anchors.append(ec)
		var peer_counts: Array[int] = []
		peer_counts.resize(peer_anchors.size())
		peer_counts.fill(0)
		for sid in active_spawns.keys():
			var sd := active_spawns[sid] as Dictionary
			var sc: Vector2i = sd.get("cell", Vector2i(-99, -99)) as Vector2i
			if Vector2(sc - player_cell).length() <= 15.0:
				near_player += 1
			for pi in range(peer_anchors.size()):
				if Vector2(sc - peer_anchors[pi]).length() <= 15.0:
					peer_counts[pi] += 1
		if near_player > 0:
			return
		var best_support := -1
		var best_dp := -1.0
		for sid in active_spawns.keys():
			var sd := active_spawns[sid] as Dictionary
			var sc: Vector2i = sd.get("cell", Vector2i(-99, -99)) as Vector2i
			var dp := Vector2(sc - player_cell).length()
			if dp <= 18.0:
				continue
			var min_peer := 999
			for pi in range(peer_anchors.size()):
				if Vector2(sc - peer_anchors[pi]).length() <= 15.0:
					min_peer = mini(min_peer, peer_counts[pi])
			if min_peer > best_support or (min_peer == best_support and dp > best_dp):
				best_support = min_peer
				best_dp = dp
				evict_far_sid = String(sid)
		if evict_far_sid.is_empty():
			return
	var candidates: Array[Vector2i] = []
	for dz in range(-12, 13):
		for dx in range(-12, 13):
			var c := Vector2i(player_cell.x + dx, player_cell.y + dz)
			var d2 := dx * dx + dz * dz
			if d2 >= 7 and d2 <= 144 and sea_field.is_swimmable(c.x, c.y):
				candidates.append(c)
	if candidates.is_empty():
		return
	if not evict_far_sid.is_empty():
		active_spawns.erase(evict_far_sid)
	var rng := IsleRngScript.for_stream(world_seed, "sea_place", gate_dk, "%d_%d_%d" % [hour, _next_serial, active_spawns.size()])
	rng.shuffle(candidates)
	var ci := 0
	var added := 0
	var max_add := 3 if active_spawns.is_empty() else 1
	while active_spawns.size() < MAX_ACTIVE_SHADOWS and added < max_add and ci < candidates.size():
		var cell := candidates[ci]
		ci += 1
		var too_close := false
		for ex_v in active_spawns.values():
			var ec: Vector2i = (ex_v as Dictionary).get("cell", Vector2i(-99, -99)) as Vector2i
			if Vector2(cell - ec).length() < MIN_SEA_SPACING_CELLS:
				too_close = true
				break
		if too_close:
			continue
		# Circularly reuse unclaimed serial numbers so walking/pruning NEVER exhausts the 64/hour pool!
		var ser := -1
		var sid := ""
		for probe in range(MAX_SERIAL_PER_HOUR):
			var cand_ser := (_next_serial + probe) % MAX_SERIAL_PER_HOUR
			var cand_sid := "%d:%d:%d" % [gate_dk, hour, cand_ser]
			if not caught.has(caught_key(cand_sid, caught_scope)) and not active_spawns.has(cand_sid):
				ser = cand_ser
				sid = cand_sid
				_next_serial = (cand_ser + 1) % MAX_SERIAL_PER_HOUR
				break
		if ser < 0:
			break
		var spec := derive_spawn_spec(world_seed, gate_dk, hour, ser, db, hemisphere, month)
		if spec.is_empty():
			continue
		var wp := sea_field.tile_map.cell_center_world(cell.x, cell.y)
		wp.y = IsleTileMapScript.WATER_SURFACE_Y
		active_spawns[sid] = {
			"spawn_id": sid,
			"is_pearl": bool(spec["is_pearl"]),
			"item_id": String(spec["item_id"]),
			"shadow": int(spec["shadow"]),
			"speed": int(spec["speed"]),
			"bubble": String(spec["bubble"]),
			"cell": cell,
			"world_pos": wp,
			"vel_xz": Vector2.ZERO,
			"phase": rng.randf_range(0.0, TAU),
		}
		added += 1


static func _classify_sea_gait(item_id: String, spd_tier: int) -> String:
	if spd_tier <= 0:
		return "sessile"
	if item_id == "sea_moon_jellyfish":
		return "float_drift"
	if item_id in [
		"sea_octopus", "sea_umbrella_octopus", "sea_firefly_squid", "sea_vampire_squid",
		"sea_scallop", "sea_gigantic_clam", "sea_giant_isopod", "sea_chambered_nautilus",
	]:
		return "jet_burst"
	return "scuttle_zig"


static func _pick_swimmable_dir(base_dir: Vector2, wp: Vector3, step_m: float, sea_field: IsleSeaFieldScript) -> Vector2:
	if base_dir.length_squared() < 0.001:
		return Vector2.ZERO
	var d0 := base_dir.normalized()
	for deg_off in [0.0, 35.0, -35.0, 72.0, -72.0, 108.0, -108.0, 145.0, -145.0]:
		var cand := d0.rotated(deg_to_rad(float(deg_off)))
		if sea_field.is_swimmable_world(wp.x + cand.x * step_m, wp.z + cand.y * step_m):
			return cand
	return Vector2.ZERO


func tick_shadows(delta: float, player_pos: Vector3, player_fast: bool, player_diving: bool, sea_field: IsleSeaFieldScript) -> void:
	tick_shadows_multi(delta, [{"pos": player_pos, "fast": player_fast, "diving": player_diving}], sea_field)


func tick_shadows_multi(delta: float, swimmers: Array, sea_field: IsleSeaFieldScript) -> void:
	## Authentic ACNH shadow ethology & flee radii per Opus §2 table across ALL swimming residents:
	##   speed 0: sessile (never flees)
	##   speed 1: flees at 1.5m when fast, never when slow
	##   speed 2: flees at 3.0m fast / 1.5m slow
	##   speed 3: flees at 4.5m fast / 2.5m slow — EXCEPT when swimmer dives directly overhead (<=0.92m) so ACNH creep-dive works!
	## Species-distinct locomotion: jet_burst (octopus/squid/scallop/clam), scuttle_zig (crabs/shrimp/lobster), float_drift (jellyfish)
	## plus smooth tangent boundary steering so fleeing shadows skirt the ocean fence instead of pinning against shore!
	if sea_field == null:
		return
	for sid in active_spawns.keys():
		var sd := active_spawns[sid] as Dictionary
		var ph := float(sd.get("phase", 0.0)) + delta
		sd["phase"] = ph
		var spd_tier := int(sd.get("speed", 0))
		if spd_tier <= 0:
			continue
		var wp: Vector3 = sd["world_pos"] as Vector3
		var best_dist := 999999.0
		var best_away := Vector2.ZERO
		var best_fast := false
		var best_diving := false
		for sw_v in swimmers:
			if not (sw_v is Dictionary):
				continue
			var sw_d := sw_v as Dictionary
			var sw_pos: Vector3 = sw_d.get("pos", Vector3.ZERO) as Vector3
			var aw := Vector2(wp.x - sw_pos.x, wp.z - sw_pos.z)
			var dd := aw.length()
			if dd < best_dist:
				best_dist = dd
				best_away = aw
				best_fast = bool(sw_d.get("fast", false))
				best_diving = bool(sw_d.get("diving", false))
		var away := best_away
		var dist := best_dist
		var flee_r := 0.0
		if not swimmers.is_empty():
			match spd_tier:
				1: flee_r = 1.5 if best_fast else 0.0
				2: flee_r = 3.0 if best_fast else 1.5
				3: flee_r = 4.5 if best_fast else 2.5
		# ACNH fast-shadow creep-dive rule: diving overhead within 0.92m suppresses sudden flee!
		var suppress_flee := (not swimmers.is_empty()) and best_diving and dist <= 0.92
		var iid := String(sd.get("item_id", ""))
		var gait := String(sd.get("gait", ""))
		if gait.is_empty():
			gait = _classify_sea_gait(iid, spd_tier)
			sd["gait"] = gait

		var move_spd := 0.0
		var dir := Vector2.ZERO
		if suppress_flee:
			move_spd = 0.0
		elif flee_r > 0.0 and dist < flee_r and dist > 0.05:
			var base_spd: float = [0.0, 1.15, 2.05, 3.15][clampi(spd_tier, 0, 3)]
			if gait == "jet_burst":
				# Rhythmic octopus/clam/scallop propulsion surges!
				base_spd *= 0.72 + 0.52 * maxf(0.0, sin(ph * 5.2))
			move_spd = base_spd
			dir = _pick_swimmable_dir(away.normalized(), wp, maxf(0.35, move_spd * delta * 2.0), sea_field)
			if dir.length_squared() > 0.01:
				sd["cruise_dir"] = dir
		else:
			# Peaceful habitat locomotion by species gait!
			var cdir: Vector2 = sd.get("cruise_dir", Vector2(cos(ph), sin(ph))) as Vector2
			if cdir.length_squared() < 0.01:
				cdir = Vector2(cos(ph), sin(ph))
			if gait == "float_drift":
				var pulse := maxf(0.0, sin(ph * 2.4))
				move_spd = (0.12 + 0.24 * pulse) * float(spd_tier)
				dir = _pick_swimmable_dir(cdir.rotated(sin(ph * 0.7) * 0.45 * delta), wp, 0.45, sea_field)
			elif gait == "jet_burst":
				# Discrete underwater propulsion strokes: 1.3s slow glide -> 0.55s crisp burst!
				var cyc := fposmod(ph * 0.54, 1.0)
				if cyc < 0.30:
					move_spd = (0.56 * float(spd_tier)) * sin((cyc / 0.30) * PI)
					dir = _pick_swimmable_dir(cdir, wp, 0.55, sea_field)
				else:
					move_spd = 0.08 * float(spd_tier)
					if cyc > 0.92:
						var turn_a := 1.15 if (int(floor(ph)) % 2 == 0) else -1.15
						cdir = cdir.rotated(turn_a * delta * 3.0).normalized()
					dir = _pick_swimmable_dir(cdir, wp, 0.40, sea_field)
			else:
				# scuttle_zig (crabs, lobsters, shrimps): crisp sideways dart -> brief pause -> sharp angle change!
				var cyc := fposmod(ph * 0.52, 1.0)
				if cyc < 0.55:
					move_spd = 0.34 * float(spd_tier)
					dir = _pick_swimmable_dir(cdir, wp, 0.50, sea_field)
				else:
					move_spd = 0.0
					if cyc > 0.90:
						var zig := 1.35 if (int(floor(ph * 2.0)) % 2 == 0) else -1.35
						cdir = cdir.rotated(zig * delta * 4.0).normalized()
			if dir.length_squared() > 0.01:
				sd["cruise_dir"] = dir
			else:
				sd["cruise_dir"] = (-cdir).rotated(0.6).normalized()

		if move_spd > 0.001 and dir.length_squared() > 0.01:
			var nx := wp.x + dir.x * move_spd * delta
			var nz := wp.z + dir.y * move_spd * delta
			if sea_field.is_swimmable_world(nx, nz):
				wp.x = nx
				wp.z = nz
				sd["world_pos"] = wp
				sd["cell"] = IsleTileMapScript.world_to_cell(nx, nz)
				sd["vel_xz"] = dir * move_spd
			else:
				sd["vel_xz"] = Vector2.ZERO
		else:
			sd["vel_xz"] = Vector2.ZERO


func find_catchable_spawn(player_pos: Vector3, max_radius_m: float = 1.35) -> String:
	var best_id := ""
	var best_d := max_radius_m
	for sid in active_spawns.keys():
		var sd := active_spawns[sid] as Dictionary
		var wp: Vector3 = sd["world_pos"] as Vector3
		var d := Vector2(wp.x - player_pos.x, wp.z - player_pos.z).length()
		if d <= best_d:
			best_d = d
			best_id = String(sid)
	return best_id


func resolve_dive_catch(
	spawn_id: String,
	is_diving_now: bool,
	cur_dk: int,
	hw_dk: int,
	world_seed: int,
	hemisphere: String,
	month: int,
	pockets: IslePocketsScript,
	db: IsleContentDBScript,
	critterpedia: IsleCritterpediaScript,
	nook_miles: IsleNookMilesScript,
	date_str: String,
	player_pos: Vector3 = Vector3.ZERO,
	sea_field: IsleSeaFieldScript = null,
	cur_hour: int = -1,
	personal_cur_dk: int = -1,
	personal_hw_dk: int = -1,
	caught_scope: String = ""
) -> Dictionary:
	## Server-authoritative dive catch op (Opus §2 + Astra M5 v1 hardened):
	## - Separates ecological spawn day (`spawn_dk`) from guest's persistent personal settlement day (`personal_dk`).
	## - Requires `is_diving_now`, non-rolled-back clocks, valid canonical `spawn_id`, active live spawn in `active_spawns`,
	##   current hour match, proximity <= 1.65m, not already in `caught`, and exact-metadata pocket room!
	## - Re-derives species deterministically from canonical `spawn_id` (client cannot spoof species!).
	## - Natural Pearl uses `{}` metadata (stacks cleanly!) and is NEVER written to Critterpedia;
	##   daily first `sea_scallop` summons sea otter `otter_langzhe`.
	if not is_diving_now:
		return {"ok": false, "reason": "not_diving"}
	if cur_dk < hw_dk:
		return {"ok": false, "reason": "clock_rolled_back"}
	var p_cur_dk := personal_cur_dk if personal_cur_dk >= 0 else cur_dk
	var p_hw_dk := personal_hw_dk if personal_hw_dk >= 0 else hw_dk
	if p_cur_dk < p_hw_dk:
		return {"ok": false, "reason": "clock_rolled_back"}
	var parsed := parse_spawn_id(spawn_id)
	if not bool(parsed.get("ok", false)):
		return {"ok": false, "reason": "invalid_spawn_id"}
	var spawn_dk := maxi(cur_dk, hw_dk)
	var personal_dk := maxi(p_cur_dk, p_hw_dk)
	var sp_dk := int(parsed["dk"])
	var sp_hr := int(parsed["hour"])
	var sp_ser := int(parsed["serial"])
	if sp_dk != spawn_dk:
		return {"ok": false, "reason": "stale_spawn_day"}
	if cur_hour >= 0 and sp_hr != cur_hour:
		return {"ok": false, "reason": "stale_spawn_hour"}
	if day_key < personal_dk:
		day_key = personal_dk
		caught.clear()
	var canon_id := "%d:%d:%d" % [sp_dk, sp_hr, sp_ser]
	var caught_id := caught_key(canon_id, caught_scope)
	if caught.has(caught_id) or caught.size() >= MAX_CAUGHT_PER_DAY:
		return {"ok": false, "reason": "already_caught"}
	if not active_spawns.has(canon_id):
		return {"ok": false, "reason": "spawn_not_active"}
	var sp_live := active_spawns[canon_id] as Dictionary
	var sp_wp: Vector3 = sp_live.get("world_pos", Vector3.ZERO) as Vector3
	if Vector2(sp_wp.x - player_pos.x, sp_wp.z - player_pos.z).length() > 1.65:
		return {"ok": false, "reason": "too_far"}
	if pockets == null or db == null:
		return {"ok": false, "reason": "missing_dep"}

	var spec := derive_spawn_spec(world_seed, spawn_dk, sp_hr, sp_ser, db, hemisphere, month)
	if spec.is_empty():
		return {"ok": false, "reason": "no_species"}
	var iid := String(spec["item_id"])
	var is_pearl := bool(spec["is_pearl"])
	var item_meta: Dictionary = {} if is_pearl else {"cm": float(spec["cm"])}
	if not pockets.can_add(iid, 1, "", item_meta):
		return {"ok": false, "reason": "pocket_full"}
	var add_res := pockets.add_item(iid, 1, -1, "", item_meta)
	if not bool(add_res.get("ok", false)):
		return add_res

	if day_key < personal_dk:
		day_key = personal_dk
	caught.append(caught_id)
	active_spawns.erase(canon_id)

	var is_new := false
	if not is_pearl and critterpedia != null:
		var rec := critterpedia.record_catch(iid, "sea", float(spec["cm"]), date_str, "classic", nook_miles)
		is_new = bool(rec.get("is_new", false))
	elif nook_miles != null and not is_pearl:
		nook_miles.record_stat("sea_caught", 1)

	# Daily first Scallop summons offshore sea otter `otter_langzhe` strictly in open swimmable water!
	var summoned_otter := false
	if iid == "sea_scallop" and otter_spawn_dk < personal_dk and otter_traded_dk < personal_dk:
		otter_spawn_dk = personal_dk
		otter_visible = false
		restore_otter_if_pending(p_cur_dk, p_hw_dk, sea_field, player_pos)
		summoned_otter = true

	return {
		"ok": true,
		"spawn_id": canon_id,
		"caught_key": caught_id,
		"item_id": iid,
		"name": String(spec["name"]),
		"is_pearl": is_pearl,
		"is_new": is_new,
		"cm": float(spec["cm"]),
		"quip": String(spec["quip"]),
		"summoned_otter": summoned_otter,
	}


func trade_scallop_with_otter(
	cur_dk: int,
	hw_dk: int,
	world_seed: int,
	pockets: IslePocketsScript,
	diy: IsleDiyScript,
	db: IsleContentDBScript
) -> Dictionary:
	## Floating sea otter `otter_langzhe` trade: 1x per `gate_dk` after catching a Scallop!
	## Prefers unlearned Mermaid DIY recipe, else awards a `natural_pearl`.
	if cur_dk < hw_dk:
		return {"ok": false, "reason": "clock_rolled_back"}
	var gate_dk := maxi(cur_dk, hw_dk)
	if otter_spawn_dk != gate_dk:
		return {"ok": false, "reason": "otter_not_present"}
	if otter_traded_dk >= gate_dk:
		return {"ok": false, "reason": "already_traded_today"}
	if pockets == null or db == null:
		return {"ok": false, "reason": "missing_dep"}
	if pockets.count_item("sea_scallop") < 1:
		return {"ok": false, "reason": "need_scallop"}

	var unlearned: Array[String] = []
	var m_diys: Array = db.visitors_data.get("mermaid_diys", []) as Array
	for rv in m_diys:
		var rid := String(rv)
		if diy != null and not diy.is_learned(rid):
			unlearned.append(rid)
	var rng := IsleRngScript.for_stream(world_seed, "otter_trade", gate_dk)
	var give_diy := ""
	if not unlearned.is_empty() and rng.randi_range(0, 99) < 75:
		give_diy = unlearned[rng.randi_range(0, unlearned.size() - 1)]

	# Check pocket capacity BEFORE consuming scallop if rewarding natural_pearl!
	if give_diy.is_empty():
		if not pockets.can_replace_items({"sea_scallop": 1}, [{"id": "natural_pearl", "qty": 1}]):
			return {"ok": false, "reason": "pocket_full"}
		var cr_p := pockets.consume_items({"sea_scallop": 1})
		if not bool(cr_p.get("ok", false)):
			return {"ok": false, "reason": "consume_failed"}
		var add_p := pockets.add_item("natural_pearl", 1, -1, "", {})
		if not bool(add_p.get("ok", false)):
			pockets.add_item("sea_scallop", 1)
			return add_p
		otter_traded_dk = gate_dk
		otter_visible = false
		return {"ok": true, "reward_kind": "pearl", "item_id": "natural_pearl"}
	else:
		var lr := diy.learn_recipe(give_diy)
		if not bool(lr.get("ok", false)):
			return lr
		var cr_d := pockets.consume_items({"sea_scallop": 1})
		if not bool(cr_d.get("ok", false)):
			return {"ok": false, "reason": "consume_failed"}
		otter_traded_dk = gate_dk
		otter_visible = false
		return {"ok": true, "reward_kind": "diy", "recipe_id": give_diy}


func validate_state() -> Array[String]:
	var errs: Array[String] = []
	if caught.size() > MAX_CAUGHT_PER_DAY:
		errs.append("caught_cap_exceeded")
	return errs


func to_dict() -> Dictionary:
	return {
		"day_key": day_key,
		"caught": caught.duplicate(),
		"otter": {
			"spawn_dk": otter_spawn_dk,
			"traded_dk": otter_traded_dk,
		},
	}


func from_dict(d: Dictionary) -> void:
	reset_fresh()
	if d.is_empty():
		return
	day_key = int(d.get("day_key", -1))
	var c_v: Variant = d.get("caught", [])
	if c_v is Array:
		for sv in (c_v as Array):
			var s := String(sv)
			if not s.is_empty() and not caught.has(s) and caught.size() < MAX_CAUGHT_PER_DAY:
				caught.append(s)
	var o_v: Variant = d.get("otter", {})
	if o_v is Dictionary:
		otter_spawn_dk = int((o_v as Dictionary).get("spawn_dk", -1))
		otter_traded_dk = int((o_v as Dictionary).get("traded_dk", -1))
