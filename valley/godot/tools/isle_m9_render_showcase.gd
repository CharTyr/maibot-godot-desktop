extends SceneTree
## MaiValley Archive Heritage Polish — Live macOS Metal Forward+ 20-Shot Showcase & 180-Frame Reel!
## Must run with:
##   --volatile-world --isle-skip-onboarding --no-resident-gateway --out-dir=<dir> --frames-dir=<dir>
## Captures 20 unobstructed multi-resolution PNGs (1320x828, 800x500, 540x360) plus 180 sequential
## 1320x828 frames (3 x 60f live segments) for m9_heritage_reel.mp4 with zero pure-black pixels.

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleWeatherScript = preload("res://scripts/isle/world/isle_weather.gd")
const IsleClockScript = preload("res://scripts/isle/world/isle_clock.gd")
const IsleCameraModeScript = preload("res://scripts/isle/ui/isle_camera_mode.gd")

var _out_dir: String = ""
var _frames_dir: String = ""
var _created_user_photos: Array[String] = []
var _shots_saved: int = 0
var _frames_saved: int = 0


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out-dir="):
			_out_dir = a.substr("--out-dir=".length())
		elif a.begins_with("--frames-dir="):
			_frames_dir = a.substr("--frames-dir=".length())
	if _out_dir.is_empty():
		_out_dir = "/tmp/m9_heritage_showcase"
	if _frames_dir.is_empty():
		_frames_dir = _out_dir.path_join("frames")
	DirAccess.make_dir_recursive_absolute(_out_dir)
	DirAccess.make_dir_recursive_absolute(_frames_dir)
	call_deferred("_run")


func _wait_frames(n: int) -> void:
	for _i in range(n):
		await process_frame


func _set_res(w: int, h: int) -> void:
	root.content_scale_size = Vector2i(w, h)
	root.size = Vector2i(w, h)
	await _wait_frames(5)


func _save_shot(fname: String) -> String:
	if _out_dir.is_empty():
		return ""
	await _wait_frames(2)
	var img := root.get_texture().get_image()
	if img != null:
		var full_p := _out_dir.path_join(fname)
		img.save_png(full_p)
		_shots_saved += 1
		print("SHOT:%s %dx%d" % [fname, img.get_width(), img.get_height()])
		return full_p
	return ""


func _record_frames_at(start_idx: int, count: int, step_fn: Callable = Callable()) -> void:
	if _frames_dir.is_empty():
		return
	for i in range(count):
		if step_fn.is_valid():
			step_fn.call(i, count)
		await process_frame
		var img := root.get_texture().get_image()
		if img != null:
			img.save_png(_frames_dir.path_join("frame_%04d.png" % (start_idx + i)))
			_frames_saved += 1


func _unix_local(y: int, m: int, d: int, hh: int, mm: int, ss: int, tz_off: int) -> int:
	var yy := y - (1 if m <= 2 else 0)
	var era := int(floor(float(yy) / 400.0))
	var yoe := yy - era * 400
	var mp := m + (-3 if m > 2 else 9)
	var doy := int((153 * mp + 2) / 5) + d - 1
	var doe := yoe * 365 + int(yoe / 4) - int(yoe / 100) + doy
	var days := era * 146097 + doe - 719468
	return days * 86400 + hh * 3600 + mm * 60 + ss - tz_off


func _set_scene_time(
	game: Node,
	k: Node,
	y: int,
	m: int,
	d: int,
	hh: int,
	mm: int = 0,
	ss: int = 0,
	solar_h: float = -1.0
) -> void:
	var tz_o: int = int(k.clock.timezone_offset_sec)
	var utc := _unix_local(y, m, d, hh, mm, ss, tz_o)
	k.clock.initialize_fresh("north", utc)
	k.clock.high_water_day_key = k.clock.get_current_day_key()
	k.clock.high_water_utc_sec = k.clock.sim_now_utc_override
	k.clock.clock_rollback_event_id = 0
	var eff_h := solar_h if solar_h >= 0.0 else (float(hh) + float(mm) / 60.0)
	if game.has_method("set_solar_hour"):
		game.call("set_solar_hour", eff_h)
	k._apply_season_visuals()
	k._sync_isle_atmosphere(true)
	k._sync_main_island_npcs()
	k._sync_almanac_context()
	k.ui_root.hud.queue_redraw()


func _find_summer_day_matching(k: Node, want_rain: bool, want_visitor: bool = false) -> Dictionary:
	var seed_v: int = int(k.session.world_seed)
	var tz_o: int = int(k.clock.timezone_offset_sec)
	var fallback := {"year": 2026, "month": 6, "day": 15}
	for m in [6, 7, 8]:
		for d in range(1, 29):
			var utc := _unix_local(2026, m, d, 12, 0, 0, tz_o)
			var tmp_clk := IsleClockScript.new()
			tmp_clk.timezone_offset_sec = tz_o
			tmp_clk.initialize_fresh("north", utc)
			var dk: int = tmp_clk.get_current_day_key()
			var rain_flag: bool = IsleWeatherScript.is_precipitating(seed_v, dk, "north")
			if rain_flag != want_rain:
				continue
			if want_visitor and k.visitors != null:
				var vis: Array = k.visitors.get_visitors_today(dk, dk, 12) as Array
				if vis.is_empty():
					continue
			return {"year": 2026, "month": m, "day": d, "dk": dk}
	return fallback


func _locate_or_build_bridge(k: Node) -> Dictionary:
	var tm: IsleTileMapScript = k.tile_map
	if not tm.bridges.is_empty():
		var best_b: Dictionary = {}
		var best_dist := -1.0
		for bk in tm.bridges.keys():
			var bd := tm.bridges[bk] as Dictionary
			var bpos := tm.cell_center_world(int(bd.get("cx", 50)), int(bd.get("cz", 50)))
			var d0 := Vector2(bpos.x, bpos.z).length()
			if d0 > best_dist:
				best_dist = d0
				best_b = bd
		if not best_b.is_empty():
			return best_b
	# Scan for a crisp east-west river crossing on L1 well away from world (0,0)
	for cz in range(44, 72):
		for cx in range(20, 92):
			if tm.get_height(cx, cz) != 1 or tm.get_ground(cx, cz) != IsleTileMapScript.Ground.RIVER:
				continue
			if tm.get_ground(cx - 1, cz) != IsleTileMapScript.Ground.GRASS or tm.get_ground(cx - 1, cz + 1) != IsleTileMapScript.Ground.GRASS:
				continue
			var span := 0
			while span < 5 and tm.in_bounds(cx + span, cz) and tm.get_ground(cx + span, cz) == IsleTileMapScript.Ground.RIVER and tm.get_ground(cx + span, cz + 1) == IsleTileMapScript.Ground.RIVER:
				span += 1
			if span >= 2 and span <= 4 and tm.in_bounds(cx + span, cz) and tm.get_ground(cx + span, cz) == IsleTileMapScript.Ground.GRASS and tm.get_ground(cx + span, cz + 1) == IsleTileMapScript.Ground.GRASS:
				tm.add_bridge("m9_wood_bridge", cx, cz, "east", span, "wood_bridge")
				if k.tile_nav != null:
					k.tile_nav.rebuild_all()
				k.world_props.sync_bridges()
				return tm.bridges["m9_wood_bridge"] as Dictionary
	return {}


func _find_flat_grass_rect(tm: IsleTileMapScript, center: Vector2i, w: int, h: int, min_rad: int = 2, max_rad: int = 16) -> Vector2i:
	for rad in range(min_rad, max_rad + 1):
		for dz in range(-rad, rad + 1):
			for dx in range(-rad, rad + 1):
				if absi(dx) != rad and absi(dz) != rad:
					continue
				var x0 := center.x + dx
				var z0 := center.y + dz
				var ok := true
				for oy in range(-1, h + 1):
					for ox in range(-1, w + 1):
						var tx := x0 + ox
						var tz := z0 + oy
						if not tm.in_bounds(tx, tz):
							ok = false
							break
						if tm.get_height(tx, tz) != 1 or tm.get_ground(tx, tz) != IsleTileMapScript.Ground.GRASS:
							ok = false
							break
						if tm.is_bridge_cell(tx, tz) or not tm.get_ramp_at(tx, tz).is_empty():
							ok = false
							break
						if ox >= 0 and ox < w and oy >= 0 and oy < h and not tm.get_any_placement_at(tx, tz).is_empty():
							ok = false
							break
					if not ok:
						break
				if ok:
					return Vector2i(x0, z0)
	return Vector2i(-1, -1)


func _find_riverside_fishing_pair(tm: IsleTileMapScript, near_cell: Vector2i, avoid_z: int = -999) -> Dictionary:
	## Returns {stand: Vector2i, water: Vector2i, facing: Vector2i} where stand is flat grass facing open river!
	var dirs: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	for rad in range(1, 20):
		for dz in range(-rad, rad + 1):
			for dx in range(-rad, rad + 1):
				if absi(dx) != rad and absi(dz) != rad:
					continue
				var sc := near_cell + Vector2i(dx, dz)
				if avoid_z > -500 and absi(sc.y - avoid_z) < 2:
					continue
				if not tm.in_bounds(sc.x, sc.y):
					continue
				if tm.get_height(sc.x, sc.y) != 1 or tm.get_ground(sc.x, sc.y) != IsleTileMapScript.Ground.GRASS:
					continue
				if tm.is_bridge_cell(sc.x, sc.y) or not tm.get_any_placement_at(sc.x, sc.y).is_empty():
					continue
				for d in dirs:
					var w1 := sc + d
					var w2 := sc + d * 2
					if tm.in_bounds(w1.x, w1.y) and tm.in_bounds(w2.x, w2.y):
						if tm.get_ground(w1.x, w1.y) == IsleTileMapScript.Ground.RIVER and tm.get_ground(w2.x, w2.y) == IsleTileMapScript.Ground.RIVER:
							if not tm.is_bridge_cell(w1.x, w1.y) and not tm.is_bridge_cell(w2.x, w2.y):
								if avoid_z <= -500 or (absi(w1.y - avoid_z) >= 2 and absi(w2.y - avoid_z) >= 2):
									return {"stand": sc, "water": w2, "facing": d}
	return {}


func _seed_riverside_trees_and_flowers(k: Node, center_cell: Vector2i) -> void:
	var tm: IsleTileMapScript = k.tile_map
	var tree_placed := 0
	var flower_placed := 0
	for dz in range(-7, 8):
		for dx in range(-9, 10):
			var c := center_cell + Vector2i(dx, dz)
			if not tm.in_bounds(c.x, c.y):
				continue
			if tm.get_height(c.x, c.y) != 1 or tm.get_ground(c.x, c.y) != IsleTileMapScript.Ground.GRASS:
				continue
			if tm.is_bridge_cell(c.x, c.y) or not tm.get_any_placement_at(c.x, c.y).is_empty():
				continue
			var adj_river := false
			var river_offs: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(2, 0), Vector2i(-2, 0), Vector2i(0, 2), Vector2i(0, -2)]
			for off in river_offs:
				var nc: Vector2i = c + off
				if tm.in_bounds(nc.x, nc.y) and tm.get_ground(nc.x, nc.y) == IsleTileMapScript.Ground.RIVER:
					adj_river = true
					break
			if not adj_river:
				continue
			if tree_placed < 5 and ((c.x + c.y) % 4 == 0) and absi(dx) >= 3:
				tm.add_placement({
					"id": "m9_rtree_%d_%d" % [c.x, c.y],
					"kind": "hardwood_tree",
					"cx": c.x,
					"cz": c.y,
					"w": 1,
					"h": 1,
					"blocking": true,
				})
				tree_placed += 1
			elif flower_placed < 22 and ((c.x * 3 + c.y * 5) % 2 == 0):
				var fcols := ["red", "yellow", "white", "pink", "orange", "blue"]
				tm.add_placement({
					"id": "m9_rflw_%d_%d" % [c.x, c.y],
					"kind": "flower",
					"species": "cosmos" if (flower_placed % 2 == 0) else "tulip",
					"color": fcols[flower_placed % fcols.size()],
					"stage": 3,
					"cx": c.x,
					"cz": c.y,
					"w": 1,
					"h": 1,
					"blocking": false,
				})
				flower_placed += 1


func _position_villager(k: Node, vid: String, cell: Vector2i, facing: Vector2 = Vector2(0.0, 1.0)) -> ValleyResidentActor:
	var act: ValleyResidentActor = k.world_props.get_npc_actor(vid)
	if act == null or not is_instance_valid(act):
		return null
	var wp: Vector3 = k.tile_map.cell_center_world(cell.x, cell.y) as Vector3
	act.current_anchor_pos = wp
	act.position = wp
	if act.has_method("apply_driven_motion"):
		act.apply_driven_motion(wp, facing.normalized(), 0.0, 0.0)
	if k.autonomy != null and k.autonomy.plans.has(vid):
		var p := k.autonomy.plans[vid] as Dictionary
		p["mode"] = "idle"
		p["wait_s"] = 120.0
		p["waypoints"] = []
		k.autonomy.plans[vid] = p
	return act


func _ensure_autonomy_plan(k: Node, vid: String, cell: Vector2i) -> void:
	if k.autonomy == null:
		return
	if not k.autonomy.plans.has(vid):
		k.autonomy.plans[vid] = {
			"mode": "idle",
			"wait_s": 120.0,
			"waypoints": [],
			"target_cell": cell,
			"weather_prop": "",
			"activity": {"id": "stroll_plaza", "label": "正在广场悠闲漫步", "short": "广场漫步", "bubble": "music"},
		}
	else:
		var p := k.autonomy.plans[vid] as Dictionary
		p["mode"] = "idle"
		p["wait_s"] = 120.0
		p["waypoints"] = []
		k.autonomy.plans[vid] = p


func _filter_nearest_vec3(raw: Variant, focus_xz: Vector2, max_dist_m: float, max_count: int) -> PackedVector3Array:
	var pts: Array[Vector3] = []
	if raw is PackedVector3Array:
		for v in (raw as PackedVector3Array):
			pts.append(v)
	elif raw is Array:
		for item in (raw as Array):
			if item is Vector3:
				pts.append(item as Vector3)
	var scored: Array[Dictionary] = []
	var max_d2 := max_dist_m * max_dist_m
	for p in pts:
		var d2 := Vector2(p.x - focus_xz.x, p.z - focus_xz.y).length_squared()
		scored.append({"p": p, "d2": d2})
	scored.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["d2"]) < float(b["d2"]))
	var out := PackedVector3Array()
	for entry in scored:
		if out.size() >= max_count:
			break
		if float(entry["d2"]) <= max_d2 or out.size() < mini(4, scored.size()):
			out.append(entry["p"] as Vector3)
	return out


func _focus_local_fauna_anchors(game: Node, k: Node, focus_world: Vector3, max_radius_m: float = 12.5) -> void:
	## Keeps real production fauna/firefly anchors from collect_fauna_and_water_anchors(), sorted nearest to camera focus
	## so ValleyFauna's 18 fireflies, 3 butterflies, 2 skimmers, and 3 songbirds patrol right inside the staged riverside frame.
	if k.world_props == null or game == null:
		return
	var fc: Vector2i = k.tile_map.world_to_cell(focus_world.x, focus_world.z) as Vector2i
	var acre: Vector2i = IsleTileMapScript.cell_to_acre(fc.x, fc.y)
	var anchors: Dictionary = k.world_props.call("collect_fauna_and_water_anchors", acre, 1) as Dictionary
	if k.terrain_chunks != null and k.terrain_chunks.has_method("sync_water_anchors"):
		k.terrain_chunks.call("sync_water_anchors", anchors.get("crowns", []) as Array, anchors.get("fish_lanes", []) as Array)
	var nat: Variant = game.get("nature")
	if nat == null or not nat.has_method("sync_isle_spatial_anchors"):
		return
	var fxz := Vector2(focus_world.x, focus_world.z)
	var local_anchors := anchors.duplicate(false)
	local_anchors["blossoms"] = _filter_nearest_vec3(anchors.get("blossoms", PackedVector3Array()), fxz, max_radius_m, 14)
	local_anchors["bank"] = _filter_nearest_vec3(anchors.get("bank", PackedVector3Array()), fxz, max_radius_m, 14)
	local_anchors["perches"] = _filter_nearest_vec3(anchors.get("perches", PackedVector3Array()), fxz, max_radius_m + 3.0, 5)
	local_anchors["water"] = _filter_nearest_vec3(anchors.get("water", PackedVector3Array()), fxz, max_radius_m, 10)
	nat.call("sync_isle_spatial_anchors", local_anchors)


func _save_clean_album_snap(k: Node, album_dir: String, unix_ts: int, usec: int, crop_indoor: bool = false) -> void:
	## Captures a HUD-free postcard image (auto-cropping indoor void margins via IsleCameraMode when indoor!)
	var prev_vis: bool = bool(k.ui_root.hud.visible)
	k.ui_root.hud.visible = false
	await _wait_frames(2)
	var img := root.get_texture().get_image()
	k.ui_root.hud.visible = prev_vis
	if img != null and not img.is_empty():
		var out_img: Image = IsleCameraModeScript.auto_crop_non_void_room_image(img, 660, 414) if crop_indoor else img
		if out_img == null:
			out_img = img
		out_img.save_png(album_dir.path_join("photo_%d_%06d.png" % [unix_ts, usec]))


func _copy_png_to_album(src_path: String, album_dir: String, unix_ts: int, usec: int, crop_indoor: bool = false) -> void:
	if src_path.is_empty() or not FileAccess.file_exists(src_path):
		return
	var dst := album_dir.path_join("photo_%d_%06d.png" % [unix_ts, usec])
	if crop_indoor:
		var im := Image.new()
		if im.load(src_path) == OK and not im.is_empty():
			var cropped: Image = IsleCameraModeScript.auto_crop_non_void_room_image(im, 660, 414)
			if cropped != null:
				cropped.save_png(dst)
				return
	var bytes := FileAccess.get_file_as_bytes(src_path)
	if bytes.is_empty():
		return
	var fa := FileAccess.open(dst, FileAccess.WRITE)
	if fa != null:
		fa.store_buffer(bytes)
		fa.close()


func _cleanup_user_photos() -> void:
	for pp in _created_user_photos:
		if not pp.is_empty() and FileAccess.file_exists(pp):
			DirAccess.remove_absolute(pp)
	_created_user_photos.clear()


func _run() -> void:
	var main_scn := load("res://scenes/main.tscn") as PackedScene
	var game := main_scn.instantiate()
	root.add_child(game)
	await _wait_frames(18)

	var k: Node = game.get("isle_kernel")
	if k == null or not bool(k.session.volatile_mode):
		push_error("ABORT: Must run in --volatile-world mode with valid IsleKernel!")
		quit(2)
		return

	# Track any Polaroid photos saved to user://isles/photos so we remove our volatile captures cleanly at exit
	k.ui_root.camera_mode.photo_saved.connect(func(pp: String) -> void:
		if not pp.is_empty() and not _created_user_photos.has(pp):
			_created_user_photos.append(pp)
	)

	# Isolate automated showcase capture from stray desktop mouse/keyboard events
	root.gui_disable_input = true
	k.set_process_input(false)
	k.set_process_unhandled_input(false)
	await _set_res(1320, 828)

	var cat: ValleyCatalog = game.get("catalog") as ValleyCatalog
	var po: Vector2i = k.tile_map.get_plaza_origin()
	var pcw: Vector3 = k.tile_map.cell_center_world(po.x + 3, po.y + 3)

	# Seed generous Bells, Miles, Onboarding identity, unlocked Phone apps, and upgraded Town Hall / Wardrobe
	k.wallet.add_pocket_bells(24800, false)
	k.wallet.add_miles(6400)
	k.onboarding.player_name = "麦麦"
	k.onboarding.island_name = "MaiValley"
	k.onboarding.birth_month = 5
	k.onboarding.birth_day = 18
	k.onboarding.phone_unlocked = true
	for app_id in ["camera", "nook_miles", "critterpedia", "diy", "designs", "map", "passport", "neighbors", "designer", "shopping", "journal", "album", "settings", "rescue"]:
		if not k.onboarding.unlocked_apps.has(app_id):
			k.onboarding.unlocked_apps.append(app_id)
	k.nook_miles.equipped_prefix = "迎风听浪的"
	k.nook_miles.equipped_suffix = "岛屿收藏家"

	# Ensure closet is bootstrapped and unlock starter garments + all 4 seasonal festival hats
	if not k.closet.bootstrapped:
		k.closet.bootstrap_from_recipe(k._get_player_base_recipe())
	for gid in ["dress_whale", "coat_check", "coat_school", "coat_post", "base_daily", "skirt_pleated", "pants_short", "pants_long", "beret_clover", "band_lace", "glasses_round", "pin_daisy", "pin_bow", "pin_leaf", "pin_star", "hat_bopper_star", "hat_bopper_heart", "hat_nye_silk_top", "hat_lion_dance_hood"]:
		k.closet.grant_garment(gid, 0)
		k.closet.grant_garment(gid, 4)
		k.closet.grant_garment(gid, 6)
		k.closet.grant_garment(gid, 7)

	# Find deterministic rainy summer day & clear summer day (with visitor for Morning Almanac!)
	var clear_vis_day := _find_summer_day_matching(k, false, true)
	var rain_day := _find_summer_day_matching(k, true, false)
	print("M9_DATES clear_vis=%d-%02d-%02d rain=%d-%02d-%02d" % [
		int(clear_vis_day["year"]), int(clear_vis_day["month"]), int(clear_vis_day["day"]),
		int(rain_day["year"]), int(rain_day["month"]), int(rain_day["day"]),
	])

	# Locate or build a real .glb wooden bridge over the river, plus riverside cottage + lush trees/flowers!
	var bridge_info := _locate_or_build_bridge(k)
	var b_cx: int = int(bridge_info.get("cx", po.x - 10))
	var b_cz: int = int(bridge_info.get("cz", po.y - 4))
	var b_dir: String = String(bridge_info.get("dir", "east"))
	var b_span: int = int(bridge_info.get("span", 3))
	var b_is_ew := (b_dir == "east" or b_dir == "west")
	var b_mid_cell := Vector2i(b_cx + (b_span / 2 if b_is_ew else 0), b_cz + (0 if b_is_ew else b_span / 2))
	var b_mid_world: Vector3 = k.tile_map.cell_center_world(b_mid_cell.x, b_mid_cell.y) as Vector3
	print("M9_BRIDGE id=%s cell=(%d,%d) dir=%s span=%d world=(%.1f,%.1f)" % [
		String(bridge_info.get("id", "none")), b_cx, b_cz, b_dir, b_span, b_mid_world.x, b_mid_world.z
	])

	# Place upgraded Stage 3 player house right near the riverside/bridge so chimney smoke & river share one scenic frame!
	k.home.stage = 3
	if not k.home.rooms.has("back"):
		k.home.rooms["back"] = k.home._default_room_dict("back")
	var cottage_cell := _find_flat_grass_rect(k.tile_map, b_mid_cell + Vector2i(-3, -6), 4, 4, 1, 14)
	if cottage_cell.x >= 0:
		# Remove any old player_tent/player_house placement so our upgraded stage-3 cottage sits riverside
		var old_pids: Array[String] = []
		for pk in k.tile_map.placements.keys():
			var pd := k.tile_map.placements[pk] as Dictionary
			if String(pd.get("kind", "")) in ["player_tent", "player_house"]:
				old_pids.append(String(pk))
		for opk in old_pids:
			k.tile_map.remove_placement(opk)
		k.tile_map.add_placement({
			"id": "m9_riverside_cottage",
			"kind": "player_house",
			"stage": 3,
			"roof_color": "terracotta",
			"cx": cottage_cell.x,
			"cz": cottage_cell.y,
			"w": 4,
			"h": 4,
			"blocking": true,
		})
		k.onboarding.player_tent_cell = cottage_cell
	_seed_riverside_trees_and_flowers(k, b_mid_cell)
	if k.tile_nav != null:
		k.tile_nav.rebuild_all()
	k.world_props.sync_bridges()

	# Prepare curated Stage 3 Cottage Interior furniture (BOTH back windows 100% unobstructed for sunbeams & curtains!)
	k.home.rooms["main"]["theme"] = "oak_warm"
	k.home.rooms["main"]["window_curtains"] = {"0": false, "1": false}
	k.home.rooms["main"]["items"] = [
		{"uid": "m9_rug", "id": "furn_rug_woven", "x2": -3, "z2": -2, "rot": 0, "variant": "terracotta_trim", "meta": {}},
		{"uid": "m9_bed", "id": "furn_mermaid_bed", "x2": -13, "z2": -8, "rot": 0, "variant": "default", "meta": {}},
		{"uid": "m9_vanity", "id": "furn_mermaid_vanity", "x2": -13, "z2": -1, "rot": 90, "variant": "default", "meta": {}},
		{"uid": "m9_mlamp", "id": "furn_mermaid_lamp", "x2": -12, "z2": -1, "rot": 0, "variant": "default", "meta": {}},
		{"uid": "m9_ward", "id": "furn_wardrobe", "x2": -2, "z2": -10, "rot": 0, "variant": "default", "meta": {}},
		{"uid": "m9_clock", "id": "furn_wall_clock", "x2": 3, "z2": -10, "rot": 0, "variant": "default", "meta": {}},
		{"uid": "m9_hearth", "id": "furn_harvest_hearth", "x2": 11, "z2": 2, "rot": 270, "variant": "default", "meta": {}},
		{"uid": "m9_table", "id": "furn_wood_table", "x2": -2, "z2": -2, "rot": 0, "variant": "default", "meta": {}},
		{"uid": "m9_soup", "id": "dish_carrot_potage", "x2": -2, "z2": -1, "rot": 0, "variant": "default", "meta": {}},
		{"uid": "m9_stew", "id": "furn_harvest_casserole", "x2": 0, "z2": -1, "rot": 0, "variant": "default", "meta": {}},
		{"uid": "m9_dlamp", "id": "furn_desk_lamp", "x2": 1, "z2": -2, "rot": 0, "variant": "default", "meta": {}},
		{"uid": "m9_chair1", "id": "furn_harvest_chair", "x2": -4, "z2": -1, "rot": 90, "variant": "default", "meta": {}},
		{"uid": "m9_chair2", "id": "furn_harvest_chair", "x2": 3, "z2": -1, "rot": 270, "variant": "default", "meta": {}},
		{"uid": "m9_sofa", "id": "furn_plush_sofa", "x2": 5, "z2": 3, "rot": 180, "variant": "cream", "meta": {}},
	]

	# Dedicated clean HUD-free album directory populated with authentic postcard snapshots!
	var album_dir := _out_dir.path_join("_album_photos")
	DirAccess.make_dir_recursive_absolute(album_dir)
	var album_base_ts := _unix_local(2026, 6, 15, 16, 30, 0, int(k.clock.timezone_offset_sec))

	# =========================================================================
	# SHOT 01 (1320x828): Warm Cream Sea-Ticket Boarding Pass (IsleOnboardingUi)
	# =========================================================================
	_set_scene_time(game, k, int(clear_vis_day["year"]), int(clear_vis_day["month"]), int(clear_vis_day["day"]), 11, 0, 0, 11.0)
	k.ui_root.close_all_modals()
	k.ui_root.onboarding_ui.open_checkin()
	k.ui_root.onboarding_ui.chosen_name = "麦麦"
	k.ui_root.onboarding_ui.chosen_birth_month = 5
	k.ui_root.onboarding_ui.chosen_birth_day = 18
	if k.ui_root.onboarding_ui._name_edit != null:
		k.ui_root.onboarding_ui._name_edit.text = "麦麦"
	k.ui_root.onboarding_ui.step = 0
	k.ui_root.onboarding_ui._sync_controls()
	k.ui_root.onboarding_ui.queue_redraw()
	await _wait_frames(10)
	var onb_audit: Dictionary = k.ui_root.onboarding_ui.get_layout_audit()
	print("AUDIT_01_ONBOARDING overflow=%d overlaps=%d" % [int(onb_audit.get("overflow", -1)), int(onb_audit.get("internal_overlaps", -1))])
	await _save_shot("01_boarding_pass_checkin_1320.png")
	k.ui_root.onboarding_ui.close_ui()
	await _wait_frames(4)

	# =========================================================================
	# SHOT 02 (1320x828): Restored 5-Tab ValleyCharacterStudio (角色自定义)
	# =========================================================================
	k.ui_root.close_all_modals()
	k._on_studio_open_requested("tailor")
	await _wait_frames(12)
	await _save_shot("02_character_studio_turntable_1320.png")
	k.ui_root.close_character_studio()
	await _wait_frames(4)

	# =========================================================================
	# SHOT 03 (1320x828): Clover on Sunny Plaza in Wardrobe Outfit + M8 Festival Hat
	#                     with Dressed Fairy-Light Bulletin Board in Background
	# =========================================================================
	k.closet.equip_garment("outfit", "dress_whale", 4)
	k.closet.equip_garment("hat", "hat_lion_dance_hood", 0)
	k.closet.equip_garment("bottom", "skirt_pleated", 4)
	k._refresh_player_closet_appearance()

	_set_scene_time(game, k, int(clear_vis_day["year"]), int(clear_vis_day["month"]), int(clear_vis_day["day"]), 14, 30, 0, 14.5)
	k.world_props.rebuild_landmarks(k.onboarding, k.town_hall, k.villagers)
	k._sync_main_island_npcs()
	# Place Clover cleanly in front-south of the dressed fairy-light bulletin board (100% clear of Steward Mai!)
	var plaza_center: Vector3 = k.tile_map.cell_center_world(po.x + 3, po.y + 1) as Vector3
	var board_world: Vector3 = plaza_center + Vector3(-3.40, 0.0, 0.72)
	var clover_plaza_pos: Vector3 = board_world + Vector3(-0.15, 0.0, 2.35)
	clover_plaza_pos.y = float(k.tile_map.world_surface_y(clover_plaza_pos.x, clover_plaza_pos.z))
	k.player_actor.current_anchor_pos = clover_plaza_pos
	k.player_actor.position = clover_plaza_pos
	k.player_actor.apply_driven_motion(clover_plaza_pos, Vector2(0.0, 1.0), 0.0, 0.0)
	k.world_props.sync_active_props(IsleTileMapScript.cell_to_acre(po.x + 2, po.y + 3), 1, true)
	k.camera_rig.snap_immediate(board_world + Vector3(1.15, 0.0, 1.45))
	k.camera_rig.set_zoom_target(0.76, true)
	k.camera_rig.set_peek_yaw_immediate(6.0)
	k.ui_root.hud.clear_toast()
	await _wait_frames(12)
	await _save_shot("03_live_outfit_festival_hat_plaza_1320.png")
	await _save_clean_album_snap(k, album_dir, album_base_ts - 1800, 100100, false)
	k.camera_rig.set_zoom_target(1.0, true)
	k.camera_rig.set_peek_yaw_immediate(0.0)

	# =========================================================================
	# SHOT 04 (1320x828): Upgraded IslePassportModal w/ Live Clothed/Hatted Portrait
	# =========================================================================
	k.ui_root.open_passport()
	await _wait_frames(14)
	var pass_audit: Dictionary = k.ui_root.passport_modal.get_layout_audit()
	print("AUDIT_04_PASSPORT overflow=%d overlaps=%d" % [int(pass_audit.get("overflow", -1)), int(pass_audit.get("internal_overlaps", -1))])
	await _save_shot("04_passport_live_portrait_cards_1320.png")
	k.ui_root.close_all_modals()
	await _wait_frames(4)

	# =========================================================================
	# SHOT 05 (1320x828): Upgraded IsleNookPhone w/ Live Portrait & 14-App Grid
	# =========================================================================
	k.ui_root.toggle_phone()
	k.ui_root.nook_phone.finish_open_animation_immediately()
	await _wait_frames(8)
	await _save_shot("05_nook_phone_14apps_portrait_1320.png")
	k.ui_root.close_all_modals()
	await _wait_frames(4)

	# =========================================================================
	# SHOT 06 (1320x828): Upgraded Stage 3 Cottage — Curtains OPEN, Sunbeams & Steaming Dish
	# SHOT 07 (1320x828): Same Cottage — Curtains CLOSED, Warm Lamps & Grand Hearth Glowing
	# REEL SEGMENT 2 (Frames 60..119): Cottage Curtain Open -> Close + Steaming Feast Pan
	# =========================================================================
	_set_scene_time(game, k, int(clear_vis_day["year"]), int(clear_vis_day["month"]), int(clear_vis_day["day"]), 10, 15, 0, 10.25)
	k.home.rooms["main"]["window_curtains"] = {"0": false, "1": false}
	k.enter_player_home("main")
	await _wait_frames(6)
	# Stand Clover nicely near front-left so wide bed, vanity, woven rug, dining table w/ steaming dishes & windows are unobstructed
	var in_pos := Vector3(-3.2, 0.0, 2.35)
	k.player_actor.current_anchor_pos = in_pos
	k.player_actor.position = in_pos
	k.player_actor.apply_driven_motion(in_pos, Vector2(0.25, 0.96).normalized(), 0.0, 0.0)
	k.camera_rig.snap_immediate(Vector3(0.0, 0.0, 0.15))
	k.camera_rig.set_peek_yaw_immediate(0.0)
	k.ui_root.hud.clear_toast()
	await _wait_frames(14)
	await _save_shot("06_indoor_sunbeams_curtains_open_1320.png")
	await _save_clean_album_snap(k, album_dir, album_base_ts - 3600, 100200, true)

	# Record Reel Segment 2 (Frames 60..119): Morning sunbeams -> close curtains + cozy warm lamps!
	k.ui_root.hud.visible = false
	await _record_frames_at(60, 60, func(i: int, tot: int) -> void:
		var u := float(i) / float(maxi(1, tot - 1))
		k.camera_rig.set_peek_yaw_immediate(lerpf(-9.0, 10.0, u))
		if i == 26:
			k._on_toggle_window_curtain(0)
			k._on_toggle_window_curtain(1)
			k.ui_root.hud.clear_toast()
		if i >= 28:
			var eu := clampf(float(i - 28) / 22.0, 0.0, 1.0)
			var h_now := lerpf(10.25, 19.6, eu)
			if game.has_method("apply_visual_render_hour"):
				game.call("apply_visual_render_hour", h_now)
			k.interior_stage.tick_lighting(h_now)
	)
	k.ui_root.hud.visible = true
	k.camera_rig.set_peek_yaw_immediate(0.0)
	# Settle warm evening lighting with BOTH curtains drawn shut for crisp Shot 07
	if game.has_method("apply_visual_render_hour"):
		game.call("apply_visual_render_hour", 19.8)
	k.interior_stage.tick_lighting(19.8)
	k.ui_root.hud.clear_toast()
	await _wait_frames(14)
	await _save_shot("07_indoor_curtains_closed_warm_lamps_1320.png")
	await _save_clean_album_snap(k, album_dir, album_base_ts - 5400, 100300, true)

	# Exit cottage cleanly back to outdoor island
	k.exit_interior()
	await _wait_frames(8)

	# =========================================================================
	# SHOT 08 (1320x828): IsleOutdoorDecorUi Active Outdoors w/ 3D Ghost & Floating Capsule
	# =========================================================================
	_set_scene_time(game, k, int(clear_vis_day["year"]), int(clear_vis_day["month"]), int(clear_vis_day["day"]), 13, 30, 0, 13.5)
	var yard_cell := _find_flat_grass_rect(k.tile_map, po + Vector2i(-4, 7), 3, 3, 1, 14)
	if yard_cell.x < 0:
		yard_cell = po + Vector2i(-3, 7)
	var decor_stand := yard_cell + Vector2i(-1, 3)
	k.teleport_player_to_cell(decor_stand)
	k.player_actor.apply_driven_motion(k.player_actor.current_anchor_pos, Vector2(0.0, -1.0), 0.0, 0.0)
	k.camera_rig.snap_immediate(k.tile_map.cell_center_world(yard_cell.x + 1, yard_cell.y + 1))
	k.camera_rig.set_zoom_target(0.84, true)
	k.camera_rig.set_peek_yaw_immediate(0.0)
	var decor_slot := -1
	k.pockets.add_item("furn_plush_sofa", 1, -1, "cream")
	for si in range(k.pockets.slots.size()):
		var sd_p: Dictionary = k.pockets.get_slot(si) as Dictionary
		if String(sd_p.get("id", "")) == "furn_plush_sofa":
			decor_slot = si
			break
	if decor_slot < 0:
		decor_slot = 0
	k.ui_root.open_outdoor_decor_place(decor_slot, "furn_plush_sofa", "cream")
	# Snap candidate cell right onto clean open grass in front of Clover so mint footprint is guaranteed!
	k.ui_root.outdoor_decor_ui._cand_cell = yard_cell
	k.ui_root.outdoor_decor_ui._revalidate()
	k.ui_root.outdoor_decor_ui._sync_ghost_transform()
	k.ui_root.outdoor_decor_ui.queue_redraw()
	await _wait_frames(10)
	await _save_shot("08_outdoor_3d_decor_ghost_1320.png")
	k.ui_root.outdoor_decor_ui.close_mode()
	k.camera_rig.set_zoom_target(1.0, true)
	await _wait_frames(4)

	# =========================================================================
	# SHOT 09 (1320x828): Rainy Daytime Island (summer_rain, Camera Offset Away From (0,0)),
	#                     Villagers Holding Umbrellas, Wet Ground/Water Ripples & .glb Bridge
	# =========================================================================
	_set_scene_time(game, k, int(rain_day["year"]), int(rain_day["month"]), int(rain_day["day"]), 14, 0, 0, 14.0)
	var rain_stand := Vector2i(b_cx - 3 if b_is_ew else b_cx - 1, b_cz + 2 if b_is_ew else b_cz - 2)
	k.teleport_player_to_cell(rain_stand)
	k.world_props.sync_active_props(IsleTileMapScript.cell_to_acre(b_mid_cell.x, b_mid_cell.y), 1, true)
	k.world_props.sync_bridges()
	k._refresh_fauna_and_water_anchors(IsleTileMapScript.cell_to_acre(b_mid_cell.x, b_mid_cell.y))

	var uchi_rain_cell := Vector2i(b_cx + (b_span + 1 if b_is_ew else 2), b_cz + (0 if b_is_ew else 1))
	var jock_rain_cell := Vector2i(b_cx - (1 if b_is_ew else -2), b_cz + (2 if b_is_ew else -1))
	_ensure_autonomy_plan(k, "starter_uchi", uchi_rain_cell)
	_ensure_autonomy_plan(k, "starter_jock", jock_rain_cell)
	_position_villager(k, "starter_uchi", uchi_rain_cell, Vector2(-0.6, 0.8))
	_position_villager(k, "starter_jock", jock_rain_cell, Vector2(0.5, 0.85))
	k._apply_season_visuals()
	k._sync_isle_atmosphere(true)
	k.autonomy.sync_weather_and_time_props(true, 14.0, cat, k.world_props, k.villagers)

	# Pan camera squarely onto bridge & villagers (explicitly away from (0,0)!)
	k.camera_rig.snap_immediate(b_mid_world + Vector3(0.0, 0.0, 0.4))
	k.camera_rig.set_zoom_target(0.88, true)
	k.camera_rig.set_peek_yaw_immediate(-8.0)
	print("M9_RAIN_FOCUS world=(%.2f, %.2f) rain=%s" % [k.camera_rig.locked_target_pos.x, k.camera_rig.locked_target_pos.z, str(k.is_currently_raining())])
	k.ui_root.hud.clear_toast()
	# Let summer_rain particles stream around offset focus & push water rain ripples
	for rf in range(22):
		if rf == 4 or rf == 14:
			k.terrain_chunks.push_water_ripple(Vector2(b_mid_world.x, b_mid_world.z + 2.4), 1.35)
			k.terrain_chunks.push_water_ripple(Vector2(b_mid_world.x + 1.6, b_mid_world.z - 2.0), 1.15)
		await process_frame
	await _save_shot("09_rainy_island_umbrellas_ripples_1320.png")
	await _save_clean_album_snap(k, album_dir, album_base_ts - 7200, 100400, false)
	k.camera_rig.set_zoom_target(1.0, true)
	k.camera_rig.set_peek_yaw_immediate(0.0)

	# =========================================================================
	# SHOT 10 (1320x828): Starry Night (20:45) — Fireflies, Villager Hand Lanterns,
	#                     "wish:soup" & "wish:star" Daydream Clouds & Cottage Chimney Smoke
	# REEL SEGMENT 3 (Frames 120..179): Starry Night Fireflies + Lanterns -> Camera Pose & Polaroid Snap
	# =========================================================================
	_set_scene_time(game, k, int(clear_vis_day["year"]), int(clear_vis_day["month"]), int(clear_vis_day["day"]), 20, 45, 0, 20.75)
	var night_anchor_cell := cottage_cell + Vector2i(2, 5) if cottage_cell.x >= 0 else b_mid_cell
	var night_world: Vector3 = k.tile_map.cell_center_world(night_anchor_cell.x, night_anchor_cell.y) as Vector3
	var clover_night_cell := night_anchor_cell + Vector2i(0, 1)
	k.teleport_player_to_cell(clover_night_cell)
	k.player_actor.apply_driven_motion(k.player_actor.current_anchor_pos, Vector2(0.0, 1.0), 0.0, 0.0)
	k.world_props.sync_active_props(IsleTileMapScript.cell_to_acre(night_anchor_cell.x, night_anchor_cell.y), 1, true)
	k._refresh_fauna_and_water_anchors(IsleTileMapScript.cell_to_acre(night_anchor_cell.x, night_anchor_cell.y))

	# Position villagers visibly in front of the cottage & riverbank with warm hand lanterns + daydream wish clouds
	var uchi_night_cell := night_anchor_cell + Vector2i(-2, 1)
	var jock_night_cell := night_anchor_cell + Vector2i(2, 1)
	_ensure_autonomy_plan(k, "starter_uchi", uchi_night_cell)
	_ensure_autonomy_plan(k, "starter_jock", jock_night_cell)
	var uchi_act := _position_villager(k, "starter_uchi", uchi_night_cell, Vector2(0.25, 0.96))
	var jock_act := _position_villager(k, "starter_jock", jock_night_cell, Vector2(-0.25, 0.96))
	k._apply_season_visuals()
	k._sync_isle_atmosphere(true)
	k.autonomy.sync_weather_and_time_props(false, 20.75, cat, k.world_props, k.villagers)
	if uchi_act != null:
		uchi_act.show_pixel_bubble("wish:soup", "", 12.0)
	if jock_act != null:
		jock_act.show_pixel_bubble("wish:star", "", 12.0)

	# Frame BOTH full cottage roof chimney smoke (generous headroom above chimney!) AND riverside fireflies + lantern villagers!
	var night_cam_focus: Vector3 = night_world + Vector3(0.4, 0.0, -4.4)
	_focus_local_fauna_anchors(game, k, night_world + Vector3(1.5, 0.0, -1.8), 11.5)
	k.camera_rig.snap_immediate(night_cam_focus)
	k.camera_rig.set_zoom_target(1.12, true)
	k.camera_rig.set_peek_yaw_immediate(0.0)
	k.ui_root.hud.clear_toast()
	# Wait until night fireflies hit peak glowing phase so multiple firefly.gdshader orbs shine clearly!
	var bright_sparks := 0
	for _nf in range(42):
		await process_frame
		bright_sparks = 0
		var nat_n: Variant = game.get("nature")
		if nat_n != null and nat_n.get("fauna") != null:
			var sp_arr: Variant = nat_n.get("fauna").get("sparks")
			if sp_arr is Array:
				for sp_v in (sp_arr as Array):
					var sp_m := sp_v as MeshInstance3D
					if sp_m != null and sp_m.visible and sp_m.scale.x >= 0.45:
						bright_sparks += 1
		if _nf >= 18 and bright_sparks >= 8:
			break
	var has_smoke := k.world_props.find_child("ChimneySmokeWisps", true, false) != null
	print("M9_NIGHT_FAUNA bright_sparks=%d chimney_smoke=%s" % [bright_sparks, str(has_smoke)])
	await _save_shot("10_night_fireflies_lanterns_chimney_smoke_1320.png")
	await _save_clean_album_snap(k, album_dir, album_base_ts - 9000, 100500, false)

	# Record Reel Segment 3 (Frames 120..179): Night fireflies + strolling lantern villagers -> Camera pose & developing Polaroid!
	var uchi_base_p: Vector3 = uchi_act.current_anchor_pos if uchi_act != null else (night_world + Vector3(-3.5, 0.0, 1.5))
	var jock_base_p: Vector3 = jock_act.current_anchor_pos if jock_act != null else (night_world + Vector3(3.5, 0.0, 1.5))
	k.ui_root.hud.visible = false
	await _record_frames_at(120, 60, func(i: int, tot: int) -> void:
		var u := float(i) / float(maxi(1, tot - 1))
		if i < 24:
			var t_w := float(i) / 24.0
			k.camera_rig.set_peek_yaw_immediate(lerpf(-6.0, 8.0, t_w))
			if uchi_act != null:
				var up: Vector3 = uchi_base_p + Vector3(t_w * 0.9, 0.0, sin(t_w * PI) * 0.25)
				up.y = float(k.tile_map.world_surface_y(up.x, up.z))
				uchi_act.apply_driven_motion(up, Vector2(0.85, 0.45).normalized(), 1.1, float(i) * 0.22)
			if jock_act != null:
				var jp: Vector3 = jock_base_p + Vector3(-t_w * 0.9, 0.0, sin(t_w * PI) * 0.20)
				jp.y = float(k.tile_map.world_surface_y(jp.x, jp.z))
				jock_act.apply_driven_motion(jp, Vector2(-0.85, 0.45).normalized(), 1.1, float(i) * 0.22)
		elif i == 24:
			k.ui_root.open_camera_mode()
			k.camera_rig.set_peek_yaw_immediate(10.0)
		elif i == 28:
			k.ui_root.camera_mode.trigger_pose()
		elif i == 34:
			k.ui_root.camera_mode.trigger_shutter()
		elif i > 36:
			k.camera_rig.set_peek_yaw_immediate(lerpf(10.0, 12.0, (u - 0.6) / 0.4))
	)
	if k.ui_root.camera_mode.is_open:
		k.ui_root.camera_mode.close_mode()
	k.ui_root.hud.visible = true
	if uchi_act != null:
		uchi_act.clear_pixel_bubble()
	if jock_act != null:
		jock_act.clear_pixel_bubble()
	k.player_actor.clear_pixel_bubble()
	k.camera_rig.set_zoom_target(1.0, true)
	k.camera_rig.set_peek_yaw_immediate(0.0)

	# =========================================================================
	# SHOT 11 (1320x828): Golden Afternoon Riverside (16:00) — Clover Casting Rod w/ Active
	#                     player_ripples Ring, 2D Pixel Songbirds/Butterflies & Canopy Reflections
	# REEL SEGMENT 1 (Frames 0..59): Sunny -> Golden Dusk Riverside Bridge Walk + Ripples + Fauna + Chimney Smoke
	# =========================================================================
	_set_scene_time(game, k, int(clear_vis_day["year"]), int(clear_vis_day["month"]), int(clear_vis_day["day"]), 16, 0, 0, 16.0)
	# Move villagers gently aside west of the cottage so riverside fishing & water ripples are 100% unobstructed!
	if cottage_cell.x >= 0:
		_position_villager(k, "starter_uchi", cottage_cell + Vector2i(-2, 4), Vector2(0.4, 0.9))
		_position_villager(k, "starter_jock", cottage_cell + Vector2i(-3, 5), Vector2(0.5, 0.85))
	var fish_pair := _find_riverside_fishing_pair(k.tile_map, b_mid_cell + Vector2i(-2, 3), b_cz)
	if fish_pair.is_empty():
		fish_pair = _find_riverside_fishing_pair(k.tile_map, b_mid_cell)
	var fish_stand: Vector2i = fish_pair.get("stand", Vector2i(b_cx - 1, b_cz - 1)) as Vector2i
	var fish_water: Vector2i = fish_pair.get("water", b_mid_cell) as Vector2i
	var fish_dir: Vector2i = fish_pair.get("facing", Vector2i(0, 1)) as Vector2i

	# Ensure Clover holds a fishing rod in pockets and equips it!
	var rod_slot: int = int(k._find_tool_slot_by_kind("rod"))
	if rod_slot < 0:
		k.pockets.add_item("tool_rod", 1)
		rod_slot = int(k._find_tool_slot_by_kind("rod"))
	if rod_slot >= 0:
		k.pockets.equip_slot(rod_slot)
	k._sync_player_handheld_prop()

	k.teleport_player_to_cell(fish_stand)
	var fdir_v2 := Vector2(float(fish_dir.x), float(fish_dir.y)).normalized()
	k.player_actor.apply_driven_motion(k.player_actor.current_anchor_pos, fdir_v2, 0.0, 0.0)
	k.world_props.sync_active_props(IsleTileMapScript.cell_to_acre(fish_stand.x, fish_stand.y), 1, true)
	k._refresh_fauna_and_water_anchors(IsleTileMapScript.cell_to_acre(fish_stand.x, fish_stand.y))
	k._apply_season_visuals()
	k._sync_isle_atmosphere(true)

	# Spawn a nearby fish shadow and cast the rod cleanly into the river!
	k.fishing.spawn_shadow_at(fish_water, k.tile_map, k.db, "north", int(clear_vis_day["month"]), 16, false, k.session.world_seed, k.player_actor.current_anchor_pos)
	var cast_res: Dictionary = k.fishing.cast_rod(fish_stand, fish_dir, k.tile_map, k.pockets, k.db, "north", int(clear_vis_day["month"]), 16, false, k.session.world_seed, fish_water)
	print("M9_FISHING_CAST ok=%s state=%s" % [str(cast_res.get("ok", false)), String(k.fishing.cast_state)])
	var bob_p: Vector3 = k.fishing.cast_bobber_pos if String(k.fishing.cast_state) != "idle" else k.tile_map.cell_center_world(fish_water.x, fish_water.y)
	var fish_cam_focus: Vector3 = k.player_actor.current_anchor_pos.lerp(bob_p, 0.45) + Vector3(0.45, 0.0, -0.75)
	_focus_local_fauna_anchors(game, k, fish_cam_focus, 11.0)
	k.camera_rig.snap_immediate(fish_cam_focus)
	k.camera_rig.set_zoom_target(0.94, true)
	k.camera_rig.set_peek_yaw_immediate(0.0)
	k.ui_root.hud.clear_toast()
	# Push concentric player_ripples rings right at the bobber and let them expand crisply while 2D fauna flutter in frame!
	k.terrain_chunks.push_water_ripple(Vector2(bob_p.x, bob_p.z), 1.55)
	await _wait_frames(7)
	k.terrain_chunks.push_water_ripple(Vector2(bob_p.x, bob_p.z), 1.15)
	await _wait_frames(7)
	var vis_birds := 0
	var vis_butterflies := 0
	var vis_skimmers := 0
	var nat_d: Variant = game.get("nature")
	if nat_d != null and nat_d.get("fauna") != null:
		var fn_d: Variant = nat_d.get("fauna")
		for b_arr in (fn_d.get("birds") as Array):
			if (b_arr[0] as Node3D).visible:
				vis_birds += 1
		for bf_arr in (fn_d.get("butterflies") as Array):
			if (bf_arr[0] as Node3D).visible:
				vis_butterflies += 1
		for sk_arr in (fn_d.get("skimmers") as Array):
			if (sk_arr[0] as Node3D).visible:
				vis_skimmers += 1
	print("M9_DAY_FAUNA birds=%d butterflies=%d skimmers=%d" % [vis_birds, vis_butterflies, vis_skimmers])
	await _save_shot("11_water_ripples_2d_fauna_birds_1320.png")
	await _save_clean_album_snap(k, album_dir, album_base_ts - 10800, 100600, false)
	k.fishing.cancel_cast()
	k.pockets.unequip()
	k._sync_player_handheld_prop()

	# Record Reel Segment 1 (Frames 0..59): Sunny -> Golden Dusk Riverside Bridge Walk + Bobber Ripples + Fauna + Chimney Smoke!
	var b_start_cell := Vector2i(b_cx - 1 if b_is_ew else b_cx, b_cz if b_is_ew else b_cz - 1)
	var b_end_cell := Vector2i(b_cx + b_span if b_is_ew else b_cx, b_cz if b_is_ew else b_cz + b_span)
	var b_start_w: Vector3 = k.tile_map.cell_center_world(b_start_cell.x, b_start_cell.y) as Vector3
	var b_end_w: Vector3 = k.tile_map.cell_center_world(b_end_cell.x, b_end_cell.y) as Vector3
	var b_walk_dir: Vector2 = Vector2(b_end_w.x - b_start_w.x, b_end_w.z - b_start_w.z).normalized()
	var ripple_w: Vector3 = b_mid_world + Vector3(0.0 if b_is_ew else 2.6, 0.0, 2.8 if b_is_ew else 0.0)
	_set_scene_time(game, k, int(clear_vis_day["year"]), int(clear_vis_day["month"]), int(clear_vis_day["day"]), 14, 30, 0, 14.5)
	_focus_local_fauna_anchors(game, k, b_mid_world + Vector3(-1.0, 0.0, -1.5), 11.5)
	k.camera_rig.snap_immediate(b_mid_world + Vector3(-1.4, 0.0, -3.8))
	k.camera_rig.set_zoom_target(1.10, true)
	k.ui_root.hud.visible = false
	await _record_frames_at(0, 60, func(i: int, tot: int) -> void:
		var u := float(i) / float(maxi(1, tot - 1))
		var cp: Vector3 = b_start_w.lerp(b_end_w, u)
		cp.y = float(k.tile_map.world_surface_y(cp.x, cp.z))
		k.player_actor.current_anchor_pos = cp
		k.player_actor.position = cp
		k.player_actor.apply_driven_motion(cp, b_walk_dir, 2.2, float(i) * 0.28)
		var h_seg1 := lerpf(14.5, 17.3, u)
		if game.has_method("set_solar_hour"):
			game.call("set_solar_hour", h_seg1)
		k.camera_rig.set_peek_yaw_immediate(lerpf(-8.0, 10.0, u))
		if i % 14 == 0:
			k.terrain_chunks.push_water_ripple(Vector2(ripple_w.x, ripple_w.z), 1.45)
	)
	k.ui_root.hud.visible = true
	k.camera_rig.set_zoom_target(1.0, true)
	k.camera_rig.set_peek_yaw_immediate(0.0)

	# =========================================================================
	# SHOT 12 (1320x828): IsleMailboxModal Tab 1 (每日晨报) Morning Almanac
	# =========================================================================
	_set_scene_time(game, k, int(clear_vis_day["year"]), int(clear_vis_day["month"]), int(clear_vis_day["day"]), 10, 30, 0, 10.5)
	# Ensure featured shop item thumbnail is baked, an authentic island visitor is active today, and mailbox has an unread gift!
	var alm_dk: int = k.clock.get_current_day_key()
	if k.visitors != null:
		k.visitors.active_plaza = {"dk": alm_dk, "vid": "visitor_rongsha"}
	if k.mailbox != null and k.mailbox.unread_count() == 0:
		k.mailbox.letters.insert(0, {
			"id": "m9_almanac_gift",
			"sender": "居民服务处",
			"title": "夏日暖心问候信",
			"body": "岛上晴空万里，海风与萤火正等待着你的脚步。",
			"read": false,
			"claimed": false,
			"attachment": {"bells": 1000},
		})
	if k.shop != null and k.shop.daily_limited.is_empty():
		k.shop.daily_limited.assign([
			{"id": "furn_plush_sofa", "price": 4300, "sold": false},
			{"id": "furn_desk_lamp", "price": 1680, "sold": false},
		])
		if k.shop.hot_item_id.is_empty():
			k.shop.hot_item_id = "furn_brick_oven"
	var feat_shop_id := "camp_lantern"
	if k.shop != null and not k.shop.daily_limited.is_empty():
		feat_shop_id = String((k.shop.daily_limited[0] as Dictionary).get("id", "camp_lantern"))
	if k.thumb_baker != null:
		k.thumb_baker.queue_bake_item(feat_shop_id)
		await _wait_frames(10)
	k._sync_almanac_context()
	k.ui_root.open_almanac()
	await _wait_frames(14)
	await _save_shot("12_morning_almanac_newspaper_1320.png")
	k.ui_root.close_all_modals()
	await _wait_frames(4)

	# =========================================================================
	# SHOT 13 (1320x828): Upgraded IsleCritterpediaModal — Species Silhouettes & Caught Koi
	# =========================================================================
	k.critterpedia.record_catch("fish_koi", "fish", 64.8, "2026-06-15", "classic", k.nook_miles)
	k.critterpedia.record_catch("fish_koi", "fish", 68.2, "2026-06-15", "amber_sheen", k.nook_miles)
	k.critterpedia.record_catch("fish_koi", "fish", 71.5, "2026-06-15", "midnight_gleam", k.nook_miles)
	k.critterpedia.record_catch("fish_koi", "fish", 74.0, "2026-06-15", "sakura_tint", k.nook_miles)
	k.critterpedia.record_catch("fish_goldfish", "fish", 16.5, "2026-06-15", "classic", k.nook_miles)
	k.critterpedia.record_catch("fish_red_snapper", "fish", 49.0, "2026-06-15", "classic", k.nook_miles)
	k.critterpedia.record_catch("fish_sweetfish", "fish", 24.2, "2026-06-15", "classic", k.nook_miles)
	k.critterpedia.mark_donated("fish_goldfish", "fish")
	k.critterpedia.record_catch("bug_monarch_butterfly", "bug", 10.2, "2026-06-15", "classic", k.nook_miles)

	k.ui_root.open_critterpedia("fish")
	k.ui_root.critterpedia_modal._selected_id = "fish_koi"
	k.ui_root.critterpedia_modal.queue_redraw()
	await _wait_frames(16)
	await _save_shot("13_critterpedia_living_silhouettes_1320.png")
	k.ui_root.close_all_modals()
	await _wait_frames(4)

	# =========================================================================
	# SHOT 14 (1320x828): IsleCameraMode — Oblique Peek + Golden Dusk Preview (昏),
	#                     NPCs Posing w/ Sparkle Bubbles & Stage 8 Tilted Polaroid Developing!
	# =========================================================================
	_set_scene_time(game, k, int(clear_vis_day["year"]), int(clear_vis_day["month"]), int(clear_vis_day["day"]), 13, 0, 0, 13.0)
	k.teleport_player_to_cell(Vector2i(po.x + 3, po.y + 4))
	var cam_uchi := _position_villager(k, "starter_uchi", Vector2i(po.x + 1, po.y + 4), Vector2(0.2, 0.98))
	var cam_jock := _position_villager(k, "starter_jock", Vector2i(po.x + 5, po.y + 4), Vector2(-0.2, 0.98))
	k.camera_rig.snap_immediate(pcw + Vector3(0.0, 0.0, 1.4))
	k.camera_rig.set_zoom_target(0.82, true)
	k.ui_root.open_camera_mode()
	k.camera_rig.set_peek_yaw_immediate(14.0)
	# Cycle lighting preview to Golden Dusk (`昏`, slot 3 -> preset_idx 2)
	k.ui_root.camera_mode.cycle_lighting_preview()
	k.ui_root.camera_mode.cycle_lighting_preview()
	k.ui_root.camera_mode.cycle_lighting_preview()
	await _wait_frames(8)
	# Trigger real Pose -> NPCs & Clover face camera, hop, and pop happy/sparkle bubbles!
	k.ui_root.camera_mode.trigger_pose()
	await _wait_frames(4)
	# Trigger real Shutter -> saves real photo & starts Stage 8 developing tilted Polaroid in bottom-left!
	k.ui_root.camera_mode.trigger_shutter()
	await _wait_frames(16)
	# Keep sparkle & happy bubbles crisp during developing Polaroid moment
	if cam_uchi != null:
		cam_uchi.show_pixel_bubble("sparkle", "", 3.0)
	if cam_jock != null:
		cam_jock.show_pixel_bubble("sparkle", "", 3.0)
	k.player_actor.show_pixel_bubble("happy", "", 3.0)
	# Ensure Polaroid is squarely mid-develop with flash completely cleared
	k.ui_root.camera_mode._flash_alpha = 0.0
	k.ui_root.camera_mode._polaroid_elapsed = 0.86
	k.ui_root.camera_mode.queue_redraw()
	await _wait_frames(4)
	var cam_audit: Dictionary = k.ui_root.camera_mode.get_layout_audit()
	print("AUDIT_14_CAMERA overflow=%d overlaps=%d polaroid=%s" % [
		int(cam_audit.get("overflow", -1)), int(cam_audit.get("internal_overlaps", -1)), str(k.ui_root.camera_mode._polaroid_visible)
	])
	await _save_shot("14_camera_studio_polaroid_developing_1320.png")
	k.ui_root.camera_mode.close_mode()
	if cam_uchi != null:
		cam_uchi.clear_pixel_bubble()
	if cam_jock != null:
		cam_jock.clear_pixel_bubble()
	k.player_actor.clear_pixel_bubble()
	k.camera_rig.set_zoom_target(1.0, true)
	k.camera_rig.set_peek_yaw_immediate(0.0)
	await _wait_frames(6)

	# =========================================================================
	# SHOT 15 (1320x828): IslePhotoAlbumModal Natural Corkboard w/ Tilted Polaroids & Pagination
	# SHOT 16 (1320x828): IslePhotoAlbumModal Full-Frame Lightbox w/ Circular Postal Date Stamp
	# =========================================================================
	# Add the real Shot 14 camera snap (newest) + HUD-free bridge crossing reel frame so corkboard has 8 vibrant HUD-free postcards across 2 pages!
	if not _created_user_photos.is_empty():
		_copy_png_to_album(_created_user_photos[_created_user_photos.size() - 1], album_dir, album_base_ts, 100800, false)
	_copy_png_to_album(_frames_dir.path_join("frame_0030.png"), album_dir, album_base_ts - 900, 100700, false)
	k.ui_root.photo_album_modal.photos_dir_override = album_dir
	k.ui_root.open_photo_album()
	await _wait_frames(14)
	var alb_audit: Dictionary = k.ui_root.photo_album_modal.get_layout_audit()
	print("AUDIT_15_ALBUM overflow=%d overlaps=%d cards=%d total=%d" % [
		int(alb_audit.get("overflow", -1)), int(alb_audit.get("internal_overlaps", -1)),
		int(alb_audit.get("card_count", 0)), int(alb_audit.get("photo_count", 0))
	])
	await _save_shot("15_photo_album_corkboard_1320.png")

	# Open Full-Frame Polaroid Lightbox (index 0) showing circular postal date stamp!
	k.ui_root.photo_album_modal._selected_idx = 0
	k.ui_root.photo_album_modal.queue_redraw()
	await _wait_frames(6)
	var lb_audit: Dictionary = k.ui_root.photo_album_modal.get_layout_audit()
	print("AUDIT_16_LIGHTBOX overflow=%d overlaps=%d lightbox=%s" % [
		int(lb_audit.get("overflow", -1)), int(lb_audit.get("internal_overlaps", -1)), str(lb_audit.get("lightbox", false))
	])
	await _save_shot("16_photo_album_lightbox_stamp_1320.png")
	k.ui_root.close_all_modals()
	await _wait_frames(4)

	# =========================================================================
	# SHOT 17 (1320x828): IsleSettingsModal Millennium Handheld Console
	# =========================================================================
	if k.resident_gateway != null and k.resident_gateway.has_method("issue_credential"):
		k.resident_gateway.call("issue_credential", "starter_jock")
		k.resident_gateway.call("issue_credential", "starter_uchi")
	k.ui_root.open_settings()
	await _wait_frames(14)
	var set_audit: Dictionary = k.ui_root.settings_modal.get_layout_audit()
	print("AUDIT_17_SETTINGS overflow=%d ok=%s" % [int(set_audit.get("overflow_count", -1)), str(set_audit.get("ok", false))])
	await _save_shot("17_settings_gateway_console_1320.png")
	k.ui_root.close_all_modals()
	await _wait_frames(4)

	# =========================================================================
	# SHOT 18 (800x500): IsleTailorModal Wardrobe Mode w/ "摘下" Pill, "角色自定义" & Pagination
	# =========================================================================
	await _set_res(800, 500)
	k.open_home_wardrobe()
	k.ui_root.tailor_modal._tab_id = "hat"
	k.ui_root.tailor_modal._page = 0
	k.ui_root.tailor_modal._compute_layout()
	k.ui_root.tailor_modal.queue_redraw()
	await _wait_frames(14)
	var tail_audit: Dictionary = k.ui_root.tailor_modal.get_layout_audit()
	print("AUDIT_18_TAILOR_800 overflow=%d overlaps=%d cards=%d" % [
		int(tail_audit.get("overflow", -1)), int(tail_audit.get("internal_overlaps", -1)), int(tail_audit.get("card_count", 0))
	])
	await _save_shot("18_tailor_wardrobe_unequip_800.png")
	k.ui_root.close_all_modals()
	await _wait_frames(4)

	# =========================================================================
	# SHOT 19 (540x360): IsleMailboxModal 每日晨报 at Compact 540x360
	# =========================================================================
	await _set_res(540, 360)
	k.ui_root.open_almanac()
	await _wait_frames(14)
	await _save_shot("19_compact_almanac_540.png")
	k.ui_root.close_all_modals()
	await _wait_frames(4)

	# =========================================================================
	# SHOT 20 (540x360): IsleSettingsModal at Compact 540x360
	# =========================================================================
	k.ui_root.open_settings()
	await _wait_frames(14)
	var set540_audit: Dictionary = k.ui_root.settings_modal.get_layout_audit()
	print("AUDIT_20_SETTINGS_540 overflow=%d ok=%s" % [int(set540_audit.get("overflow_count", -1)), str(set540_audit.get("ok", false))])
	await _save_shot("20_compact_settings_540.png")
	k.ui_root.close_all_modals()
	await _wait_frames(4)

	_cleanup_user_photos()
	print("M9_SHOWCASE_COMPLETE shots=%d frames=%d out_dir=%s frames_dir=%s" % [_shots_saved, _frames_saved, _out_dir, _frames_dir])
	quit(0)
