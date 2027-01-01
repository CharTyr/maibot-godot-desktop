extends Node3D
## A small pool of procedural 3D sculpted ambient fauna (butterflies, skimmers, songbirds — ZERO BoxMesh)
## plus night fireflies. Their positions never enter navigation or saves.
const Bug3D = preload("res://scripts/isle/world/isle_critter_bug_3d.gd")

var butterflies := []
var skimmers := []
var birds := []
var sparks := []
var petals := PackedVector3Array()
var crowns := PackedVector3Array()
var pools := PackedVector3Array()
var lights := PackedVector3Array()
var glow := QuadMesh.new()
var terrain_grid: Variant = null
var _ground_sample_mode: int = 0 # 0=none, 1=terrain_grid, 2=isle_tile_map
var building_boxes: Array[Dictionary] = []
var catalog: ValleyCatalog = null
@export var cam_pitch_deg: float = -28.5
@export var cam_yaw_deg: float = 0.0

const MIN_BIRD_ROOF_CLEAR_M := 0.92
const MIN_PATROL_GROUND_CLEAR_M := 0.26
const MIN_PATROL_BLDG_CLEAR_M := 0.36
const SONGBIRD_IDS: PackedStringArray = [
	"ambient_songbird_robin",
	"ambient_songbird_bluebird",
	"ambient_songbird_sparrow",
]
const LAKE_SONGBIRD_IDS: PackedStringArray = [
	"ambient_songbird_robin",
	"ambient_songbird_sparrow",
	"ambient_songbird_robin",
]
const ISLAND_SONGBIRD_IDS: PackedStringArray = [
	"ambient_songbird_bluebird",
	"ambient_songbird_robin",
	"ambient_songbird_bluebird",
]
var _is_lake_biome: bool = false
var _active_bfly_cap: int = 2
var _active_skim_cap: int = 1
var _active_bird_cap: int = 2
var _active_spark_cap: int = 18
var _bird_flush_rem: Dictionary = {} # bird_idx -> remaining seconds in flushed flight
var _bird_flush_dir: Dictionary = {} # bird_idx -> Vector2 escape horizontal direction
var _last_anim_t: float = -1.0


func _ready() -> void:
	glow.size = Vector2.ONE
	var shader := ShaderMaterial.new()
	shader.shader = preload("res://shaders/firefly.gdshader")
	shader.render_priority = 6 # after the screen-reading ink pass, still depth tested
	glow.material = shader


func set_catalog(p_cat: ValleyCatalog) -> void:
	catalog = p_cat


func set_camera_angles(pitch_deg: float, yaw_deg: float) -> void:
	cam_pitch_deg = pitch_deg
	cam_yaw_deg = yaw_deg


func _resolve_camera_angles() -> Vector2:
	if is_inside_tree() and get_viewport() != null:
		var cam := get_viewport().get_camera_3d()
		if cam != null:
			var rot := cam.global_rotation_degrees
			return Vector2(rot.x, rot.y)
	return Vector2(cam_pitch_deg, cam_yaw_deg)


func set_environment_obstacles(p_grid: Variant, p_bldg_boxes: Array[Dictionary]) -> void:
	terrain_grid = p_grid
	_ground_sample_mode = 0
	if terrain_grid != null:
		if terrain_grid.has_method("get_surface_height_at"):
			_ground_sample_mode = 1
		elif terrain_grid.has_method("world_surface_y"):
			_ground_sample_mode = 2
	building_boxes = p_bldg_boxes


func has_perch_clearance(pt: Vector3, min_clear_m: float = 0.90) -> bool:
	for bx in building_boxes:
		var top_y: float = float(bx.get("top_y", 0.0))
		var min_y: float = float(bx.get("min_y", 0.0))
		if top_y >= pt.y - 0.25 and pt.y >= min_y - 0.40:
			var ctr: Vector2 = bx["center"]
			var axis: Vector2 = bx["axis"]
			var z_axis: Vector2 = Vector2(-axis.y, axis.x)
			var hw: float = float(bx["hw"])
			var hd: float = float(bx["hd"])
			var rel: Vector2 = Vector2(pt.x, pt.z) - ctr
			var dx: float = maxf(absf(axis.dot(rel)) - hw, 0.0)
			var dz: float = maxf(absf(z_axis.dot(rel)) - hd, 0.0)
			if Vector2(dx, dz).length() < min_clear_m:
				return false
	return true


func _push_clear_of_buildings(p: Vector3, margin_m: float, taller_only: bool = false) -> Vector3:
	var out := p
	for bx in building_boxes:
		var top_y: float = float(bx.get("top_y", 0.0))
		var min_y: float = float(bx.get("min_y", 0.0))
		if taller_only:
			if top_y < out.y - 0.25 or out.y < min_y - 0.40:
				continue
		else:
			if out.y > top_y + 0.30 or out.y < min_y - 0.25:
				continue
		var ctr: Vector2 = bx["center"]
		var axis: Vector2 = bx["axis"]
		var z_axis: Vector2 = Vector2(-axis.y, axis.x)
		var hw: float = float(bx["hw"]) + margin_m
		var hd: float = float(bx["hd"]) + margin_m
		var rel: Vector2 = Vector2(out.x, out.z) - ctr
		var lx: float = axis.dot(rel)
		var lz: float = z_axis.dot(rel)
		if absf(lx) < hw and absf(lz) < hd:
			var pen_x: float = hw - absf(lx)
			var pen_z: float = hd - absf(lz)
			if pen_x <= pen_z:
				lx = hw if lx >= 0.0 else -hw
			else:
				lz = hd if lz >= 0.0 else -hd
			var pushed_xz: Vector2 = ctr + axis * lx + z_axis * lz
			out.x = pushed_xz.x
			out.z = pushed_xz.y
	return out


func _sample_ground_y(wx: float, wz: float, fallback_y: float) -> float:
	if _ground_sample_mode == 1 and terrain_grid != null:
		if bool(terrain_grid.get("is_active")):
			return float(terrain_grid.call("get_surface_height_at", wx, wz))
	elif _ground_sample_mode == 2 and terrain_grid != null:
		return float(terrain_grid.call("world_surface_y", wx, wz))
	return fallback_y


func _keep_patrol_waypoint_clear(anchor: Vector3, offset: Vector3) -> Vector3:
	var p := anchor + offset
	if _ground_sample_mode != 0 and terrain_grid != null:
		var has_h: bool = (_ground_sample_mode == 2) or bool(terrain_grid.get("is_active"))
		if has_h:
			var anchor_gy := _sample_ground_y(anchor.x, anchor.z, anchor.y)
			var gy := _sample_ground_y(p.x, p.z, anchor.y)
			if gy > anchor_gy + 0.30 and p.y < gy + MIN_PATROL_GROUND_CLEAR_M:
				var mirrored := anchor + Vector3(-offset.x, offset.y, -offset.z)
				var m_gy := _sample_ground_y(mirrored.x, mirrored.z, anchor.y)
				if m_gy <= anchor_gy + 0.30 or mirrored.y >= m_gy + MIN_PATROL_GROUND_CLEAR_M:
					p = mirrored
				else:
					p = anchor + Vector3(offset.x * 0.20, offset.y, offset.z * 0.20)
	p = _push_clear_of_buildings(p, MIN_PATROL_BLDG_CLEAR_M, false)
	if _ground_sample_mode == 2 and terrain_grid != null and terrain_grid.has_method("resolve_creature_world_pos"):
		p = terrain_grid.call("resolve_creature_world_pos", p, MIN_PATROL_BLDG_CLEAR_M, true, false) as Vector3
	var final_gy := _sample_ground_y(p.x, p.z, anchor.y)
	if p.y < final_gy + MIN_PATROL_GROUND_CLEAR_M:
		p.y = final_gy + MIN_PATROL_GROUND_CLEAR_M
	return p


func _animal(type: String, i: int) -> Array:
	var root := Node3D.new()
	root.name = type + str(i)
	add_child(root)
	var item_id := "bug_ambient_butterfly_%d" % (i % 3)
	if type == "Bird":
		var b_ids: PackedStringArray = LAKE_SONGBIRD_IDS if _is_lake_biome else ISLAND_SONGBIRD_IDS
		item_id = b_ids[i % b_ids.size()]
	elif type == "Skimmer":
		item_id = "bug_ambient_skimmer_%d" % (i % 2)
	var m3d := Bug3D.build_songbird_node(item_id, catalog, false) if type == "Bird" else Bug3D.build_bug_node(item_id, {}, catalog, false)
	for ch in m3d.find_children("*", "MeshInstance3D", true, false):
		(ch as MeshInstance3D).visibility_range_end = 95.0
	root.add_child(m3d)
	return [root, m3d]


func _pool(group: Array, count: int, type: String) -> void:
	while group.size() < count:
		group.append(_animal(type, group.size()))
	for parts in group:
		parts[0].visible = false


func populate(flowers: PackedVector3Array, trees: PackedVector3Array, reeds: PackedVector3Array, river: PackedVector3Array, is_lake: bool = false) -> void:
	if is_lake != _is_lake_biome:
		_is_lake_biome = is_lake
		# Rebuild birds when switching between lake woodland & sunny island biome so species match!
		for parts in birds:
			if parts.size() > 0 and is_instance_valid(parts[0]):
				(parts[0] as Node).queue_free()
		birds.clear()
	petals = PackedVector3Array()
	var has_tile_obs: bool = (_ground_sample_mode == 2 and terrain_grid != null and terrain_grid.has_method("is_creature_obstacle_world"))
	for fl_pt in flowers:
		if not has_tile_obs or not bool(terrain_grid.call("is_creature_obstacle_world", fl_pt, 0.32)):
			petals.append(fl_pt)
	var safe_crowns := PackedVector3Array()
	for pt in trees:
		if has_perch_clearance(pt, 0.90):
			if not has_tile_obs or not bool(terrain_grid.call("is_creature_obstacle_world", pt + Vector3(0.0, 0.35, 0.0), 0.35)):
				safe_crowns.append(pt)
	crowns = safe_crowns
	pools = PackedVector3Array()
	var has_water_obs: bool = (_ground_sample_mode == 2 and terrain_grid != null and terrain_grid.has_method("is_water_obstacle_world"))
	for rv_pt in river:
		if not has_water_obs or not bool(terrain_grid.call("is_water_obstacle_world", rv_pt.x, rv_pt.z, 0.45)):
			pools.append(rv_pt)
	lights = PackedVector3Array()
	for rd_pt in reeds:
		if not has_tile_obs or not bool(terrain_grid.call("is_creature_obstacle_world", rd_pt + Vector3(0.0, 0.6, 0.0), 0.32)):
			lights.append(rd_pt)
	lights.append_array(petals)
	# Restrained ACNH-style decorative ambient wildlife caps tuned by biome:
	# Lake favors waterside skimmers, woodland songbirds & evening reed fireflies;
	# Island favors sunny flower butterflies & coastal bluebirds/robins!
	var bfly_cap := 1 if is_lake else 2
	var skim_cap := 2 if is_lake else 1
	var bird_cap := 3 if is_lake else 2
	var spark_cap := 26 if is_lake else 18
	_active_bfly_cap = bfly_cap
	_active_skim_cap = skim_cap
	_active_bird_cap = bird_cap
	_active_spark_cap = spark_cap
	_bird_flush_rem.clear()
	_bird_flush_dir.clear()
	_pool(butterflies, mini(bfly_cap, petals.size()), "Butterfly")
	_pool(skimmers, mini(skim_cap, pools.size()), "Skimmer")
	_pool(birds, mini(bird_cap, crowns.size()), "Bird")
	while sparks.size() < mini(spark_cap, lights.size() * 2):
		var point := MeshInstance3D.new()
		point.mesh = glow
		point.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(point)
		sparks.append(point)
	for point in sparks:
		point.visible = false


func animate(t: float, night: float, rain: float, wind: float, hide_insects: bool = false, player_pos: Vector3 = Vector3.INF, player_running: bool = false) -> void:
	var dt := clampf(t - _last_anim_t, 0.0, 0.25) if _last_anim_t >= 0.0 else 0.016
	_last_anim_t = t
	var has_p := player_pos.is_finite()
	var day := night < 0.47 and rain < 0.14 and wind < 0.85
	var insect_day := day and (not hide_insects)
	var cam_ang := _resolve_camera_angles()
	var c_pitch := cam_ang.x
	var c_yaw := cam_ang.y
	for i in butterflies.size():
		var parts: Array = butterflies[i]
		if not insect_day or i >= _active_bfly_cap or i >= petals.size():
			parts[0].visible = false
			continue
		var a := t * (0.86 + 0.083 * i) + i * 4.21
		var bloom := petals[int(float(i) * petals.size() / mini(petals.size(), 3))]
		var float_up := smoothstep(-0.42, 0.55, sin(a * 0.56))
		var r := 0.06 + float_up * 0.86
		var dodge_y := 0.0
		if has_p and Vector2(bloom.x - player_pos.x, bloom.z - player_pos.z).length() < (3.2 if player_running else 2.0):
			float_up = maxf(float_up, 0.85)
			dodge_y = 0.72
		var off_b := Vector3(r * sin(a) + float_up * 0.22 * cos(a * 2.1), 0.12 + dodge_y + float_up * (0.68 + 0.22 * sin(a * 3.45)), r * cos(a) * 0.68)
		var p := _keep_patrol_waypoint_clear(bloom, off_b)
		var prev_p: Vector3 = parts[0].position
		parts[0].visible = true
		parts[0].position = p
		var mv := Vector2(p.x - prev_p.x, p.z - prev_p.z)
		var h_yaw := atan2(mv.x, mv.y) if mv.length_squared() > 0.00001 else a
		Bug3D.animate_bug_3d(parts[1] as Node3D, t, float(i) * 1.37, h_yaw, float_up > 0.12)
	for i in skimmers.size():
		var parts: Array = skimmers[i]
		if not insect_day or i >= _active_skim_cap or i >= pools.size():
			parts[0].visible = false
			continue
		# Authentic dragonfly stop-hover-and-dart cadence over river/lake surface!
		var cyc := t * (0.58 + i * 0.14) + i * 1.7
		var step_i: float = floorf(cyc)
		var frac := fposmod(cyc, 1.0)
		# Crisp 0.32s dart followed by 0.68s crisp hover!
		var dart_u := smoothstep(0.0, 0.34, frac)
		var ang0: float = step_i * 2.15 + float(i) * 2.3
		var ang1: float = (step_i + 1.0) * 2.15 + float(i) * 2.3
		var glide := lerpf(ang0, ang1, dart_u)
		var pool_anchor := pools[int(pools.size() * (0.36 + 0.44 * i))]
		var off_sk := Vector3(1.12 * sin(glide), 0.54 + 0.09 * sin(t * 7.5 + float(i)), 0.92 * cos(glide))
		var p := _keep_patrol_waypoint_clear(pool_anchor, off_sk)
		var prev_p: Vector3 = parts[0].position
		parts[0].visible = true
		parts[0].position = p
		var mv := Vector2(p.x - prev_p.x, p.z - prev_p.z)
		var h_yaw := atan2(mv.x, mv.y) if mv.length_squared() > 0.00001 else glide
		Bug3D.animate_bug_3d(parts[1] as Node3D, t, float(i) * 2.13, h_yaw, true)
	for i in birds.size():
		var parts: Array = birds[i]
		if get_meta("birdwatch",false) or not day or i >= _active_bird_cap or i >= crowns.size():
			parts[0].visible = false
			continue
		var perch_p := crowns[mini(crowns.size() - 1, int(crowns.size() * (0.28 + 0.31 * i)))]
		var rem_f := maxf(0.0, float(_bird_flush_rem.get(i, 0.0)) - dt)
		if rem_f > 0.0:
			_bird_flush_rem[i] = rem_f
		else:
			_bird_flush_rem.erase(i)
		# Player-aware startled bird flushing: approaching or running past a perched bird sends it soaring skyward!
		if rem_f <= 0.0 and has_p:
			var cur_bp: Vector3 = parts[0].position if parts[0].visible else perch_p
			var to_b := Vector2(cur_bp.x - player_pos.x, cur_bp.z - player_pos.z)
			var flush_r := 6.2 if player_running else 3.5
			if to_b.length() < flush_r:
				rem_f = 4.6
				_bird_flush_rem[i] = rem_f
				_bird_flush_dir[i] = to_b.normalized() if to_b.length_squared() > 0.01 else Vector2(1.0, 0.3).normalized()
		parts[0].visible = true
		if rem_f > 0.0:
			# Flushed escape arc: rapid startled climb away -> wide high circle -> gentle glide back to perch!
			var u_f := clampf(1.0 - (rem_f / 4.6), 0.0, 1.0)
			var fdir: Vector2 = _bird_flush_dir.get(i, Vector2(1.0, 0.0)) as Vector2
			var fperp := Vector2(-fdir.y, fdir.x)
			var out_d := sin(u_f * PI) * 4.4
			var arc_s := sin(u_f * TAU) * 1.8
			var alt_f := sin(u_f * PI) * 3.4
			var p_fl := perch_p + Vector3(fdir.x * out_d + fperp.x * arc_s, alt_f, fdir.y * out_d + fperp.y * arc_s)
			p_fl = _push_clear_of_buildings(p_fl, MIN_BIRD_ROOF_CLEAR_M, true)
			if _ground_sample_mode == 2 and terrain_grid != null and terrain_grid.has_method("resolve_creature_world_pos"):
				p_fl = terrain_grid.call("resolve_creature_world_pos", p_fl, MIN_PATROL_BLDG_CLEAR_M, true, false) as Vector3
			var gy_fl := _sample_ground_y(p_fl.x, p_fl.z, perch_p.y)
			if p_fl.y < gy_fl + 0.45:
				p_fl.y = gy_fl + 0.45
			var prev_p: Vector3 = parts[0].position
			parts[0].position = p_fl
			var mv := Vector2(p_fl.x - prev_p.x, p_fl.z - prev_p.z)
			var h_yaw := atan2(mv.x, mv.y) if mv.length_squared() > 0.00001 else atan2(fdir.x, fdir.y)
			Bug3D.animate_bug_3d(parts[1] as Node3D, t * 1.35, float(i) * 0.71, h_yaw, true)
			continue
		var a := fposmod(t * 0.073 + 0.29 * i, 1.0)
		var p := perch_p
		var u := clampf((a - 0.46) / 0.54, 0.0, 1.0)
		if u > 0.0:
			var turn := u * TAU
			p += Vector3(sin(turn) * 2.18, sin(PI * u) * 1.15, 1.87 * (1.0 - cos(turn)))
			p = _push_clear_of_buildings(p, MIN_BIRD_ROOF_CLEAR_M, true)
			if _ground_sample_mode == 2 and terrain_grid != null and terrain_grid.has_method("resolve_creature_world_pos"):
				p = terrain_grid.call("resolve_creature_world_pos", p, MIN_PATROL_BLDG_CLEAR_M, true, false) as Vector3
			var gy_b := _sample_ground_y(p.x, p.z, perch_p.y)
			if p.y < gy_b + 0.35:
				p.y = gy_b + 0.35
			var prev_p: Vector3 = parts[0].position
			parts[0].position = p
			var mv := Vector2(p.x - prev_p.x, p.z - prev_p.z)
			var h_yaw := atan2(mv.x, mv.y) if mv.length_squared() > 0.00001 else turn
			Bug3D.animate_bug_3d(parts[1] as Node3D, t, float(i) * 0.71, h_yaw, true)
		else:
			p = _push_clear_of_buildings(p, MIN_BIRD_ROOF_CLEAR_M, true)
			if _ground_sample_mode == 2 and terrain_grid != null and terrain_grid.has_method("resolve_creature_world_pos"):
				p = terrain_grid.call("resolve_creature_world_pos", p + Vector3(0.0, 0.30, 0.0), MIN_PATROL_BLDG_CLEAR_M, true, false) as Vector3
				p.y -= 0.30
			var hop := 0.17 * maxf(0.0, sin(t * 9.0)) * smoothstep(0.63, 0.95, sin(t * 2.4))
			p.y += hop
			parts[0].position = p
			Bug3D.animate_bug_3d(parts[1] as Node3D, t, float(i) * 0.71, 0.35 + sin(t * 1.1 + float(i)) * 0.45, false)
	for i in sparks.size():
		var point: MeshInstance3D = sparks[i]
		if hide_insects or i >= _active_spark_cap or night < 0.10 or rain > 0.24 or i >= lights.size() * 2:
			point.visible = false
			continue
		var a := t * (0.64 + 0.06 * (i % 6)) + 2.4 * i
		var blink := smoothstep(-0.81, 0.60, sin(a * 2.3)) * night
		if blink <= 0.12:
			point.visible = false
			continue
		point.visible = true
		var spark_anchor := lights[i % lights.size()]
		var off_sp := Vector3(1.12 * sin(a), 0.79 + 0.42 * cos(a * 1.38), 0.87 * cos(a * 0.73))
		point.position = _keep_patrol_waypoint_clear(spark_anchor, off_sp)
		point.scale = Vector3.ONE * (0.18 + 0.74 * blink)
		point.rotation_degrees = Vector3(c_pitch, c_yaw, 0.0)
