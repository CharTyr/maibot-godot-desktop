extends Node3D
class_name MeadowFloraScatter
## Mai Valley v3 (r31) · 多元生态群系、3D 墙根/崖缘草尖散布器 (旋转建筑与 L/T 副翼 OBB 避让 + 单面无重叠三角草叶) 与居民踏草拨开/阻尼回弹追踪器

const BIOME_PRESETS: Array[Dictionary] = [
	{
		"id": "meadow_summer",
		"label": "MaiValley",
		"bg": "#588243",
		"grass_lit": "#92B858",
		"grass_mid": "#6E9849",
		"grass_base": "#588243",
		"grass_shade": "#456B3C",
		"grass_deep": "#315133",
		"flower_a": "#EDD464",
		"flower_b": "#F4F0DE",
		"flower_c": "#E48DB2",
		"grass_density": 0.52,
		"flower_density": 0.19,
		"enable_3d_tufts": true,
		"path_earth": "#B19C7E",
		"path_stone": "#A39E92",
		"path_brick": "#C17E64"
	},
	{
		"id": "autumn_ochre",
		"label": "金秋暖坡",
		"bg": "#A67E3E",
		"grass_lit": "#E9CC78",
		"grass_mid": "#C79D4D",
		"grass_base": "#A67E3E",
		"grass_shade": "#815F37",
		"grass_deep": "#5B432F",
		"flower_a": "#FAF4E2",
		"flower_b": "#E5816E",
		"flower_c": "#F6DC8C",
		"grass_density": 0.50,
		"flower_density": 0.16,
		"enable_3d_tufts": true,
		"path_earth": "#B19C7E",
		"path_stone": "#A39E92",
		"path_brick": "#C17E64"
	},
	{
		"id": "misty_coast",
		"label": "晨雾溪岸",
		"bg": "#528379",
		"grass_lit": "#96C4B3",
		"grass_mid": "#6EA395",
		"grass_base": "#528379",
		"grass_shade": "#3D6764",
		"grass_deep": "#2B4B4E",
		"flower_a": "#FAF4E6",
		"flower_b": "#DCD3EA",
		"flower_c": "#F2D05D",
		"grass_density": 0.50,
		"flower_density": 0.17,
		"enable_3d_tufts": true,
		"path_earth": "#A79985",
		"path_stone": "#9BA4A4",
		"path_brick": "#B57B68"
	},
	{
		"id": "arid_sandstone",
		"label": "烈阳砂岩",
		"bg": "#B8925E",
		"grass_lit": "#DFBE8B",
		"grass_mid": "#CCA671",
		"grass_base": "#B8925E",
		"grass_shade": "#9B7649",
		"grass_deep": "#7A5B39",
		"flower_a": "#DFBE8B",
		"flower_b": "#CCA671",
		"flower_c": "#B8925E",
		"grass_density": 0.0,
		"flower_density": 0.0,
		"enable_3d_tufts": false,
		"path_earth": "#A67E4E",
		"path_stone": "#C5B8A2",
		"path_brick": "#BC6C4D"
	}
]

const MAX_ACTOR_CONTACTS: int = 16
const MAX_WAKE_NODES: int = 12
const WAKE_DURATION_S: float = 1.48
const WAKE_DROP_DIST_M: float = 0.25
const TELEPORT_STEP_M: float = 0.85

var multimesh_inst: MultiMeshInstance3D
var tuft_mat: ShaderMaterial
var ground_mat: ShaderMaterial
var current_biome_id: String = "meadow_summer"
var grass_3d_enabled: bool = true

var _actor_track: Dictionary = {}
var _wake_nodes: Array[Dictionary] = []
var _packed_contacts: PackedVector4Array = PackedVector4Array()
var last_active_contact_count: int = 0
var last_live_actor_count: int = 0
var last_wake_node_count: int = 0


static func get_biome_by_id(b_id: String) -> Dictionary:
	for b in BIOME_PRESETS:
		if String(b["id"]) == b_id:
			return b
	return BIOME_PRESETS[0]


static func next_biome_id(cur_id: String) -> String:
	for i in range(BIOME_PRESETS.size()):
		if String(BIOME_PRESETS[i]["id"]) == cur_id:
			return String(BIOME_PRESETS[(i + 1) % BIOME_PRESETS.size()]["id"])
	return String(BIOME_PRESETS[0]["id"])


func setup(p_ground_mat: ShaderMaterial) -> void:
	ground_mat = p_ground_mat
	tuft_mat = ShaderMaterial.new()
	tuft_mat.shader = load("res://shaders/grass_blade_3d.gdshader")
	_packed_contacts.resize(MAX_ACTOR_CONTACTS)

	multimesh_inst = MultiMeshInstance3D.new()
	multimesh_inst.name = "GrassTuftsMultiMesh"
	multimesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	multimesh_inst.material_override = tuft_mat

	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = _build_3d_tuft_mesh()
	multimesh_inst.multimesh = mm
	add_child(multimesh_inst)

	apply_biome_palette("meadow_summer")
	clear_resident_contacts()


func apply_biome_palette(biome_id: String) -> Color:
	current_biome_id = biome_id
	var bp: Dictionary = get_biome_by_id(biome_id)
	var c_lit: Color = Color(String(bp["grass_lit"]))
	var c_mid: Color = Color(String(bp["grass_mid"]))
	var c_base: Color = Color(String(bp["grass_base"]))
	var c_shade: Color = Color(String(bp["grass_shade"]))
	var c_deep: Color = Color(String(bp["grass_deep"]))
	var fa: Color = Color(String(bp["flower_a"]))
	var fb: Color = Color(String(bp["flower_b"]))
	var fc: Color = Color(String(bp["flower_c"]))

	if ground_mat != null:
		ground_mat.set_shader_parameter("grass_lit", c_lit)
		ground_mat.set_shader_parameter("grass_mid", c_mid)
		ground_mat.set_shader_parameter("grass_base", c_base)
		ground_mat.set_shader_parameter("grass_shade", c_shade)
		ground_mat.set_shader_parameter("grass_deep", c_deep)
		ground_mat.set_shader_parameter("flower_yellow", fa)
		ground_mat.set_shader_parameter("flower_cream", fb)
		ground_mat.set_shader_parameter("flower_pink", fc)
		ground_mat.set_shader_parameter("grass_density", float(bp.get("grass_density", 0.52)))
		ground_mat.set_shader_parameter("flower_density", float(bp.get("flower_density", 0.19)))
		ground_mat.set_shader_parameter("path_earth", Color(String(bp.get("path_earth", "#B19C7E"))))
		ground_mat.set_shader_parameter("path_stone", Color(String(bp.get("path_stone", "#A39E92"))))
		ground_mat.set_shader_parameter("path_brick", Color(String(bp.get("path_brick", "#C17E64"))))

	if tuft_mat != null:
		tuft_mat.set_shader_parameter("grass_lit", c_lit)
		tuft_mat.set_shader_parameter("grass_mid", c_mid)
		tuft_mat.set_shader_parameter("grass_base", c_base)
		tuft_mat.set_shader_parameter("grass_shade", c_shade)
		tuft_mat.set_shader_parameter("flower_a", fa)
		tuft_mat.set_shader_parameter("flower_b", fb)
		tuft_mat.set_shader_parameter("flower_c", fc)

	return Color(String(bp["bg"]))


func apply_time_of_day(time_shade_bias: float, night_tint: Color, wind_boost: float = 1.0) -> void:
	if tuft_mat != null:
		tuft_mat.set_shader_parameter("time_shade_bias", time_shade_bias)
		tuft_mat.set_shader_parameter("night_tint", night_tint)
		tuft_mat.set_shader_parameter("wind_boost", wind_boost)


func set_precipitation(precip: float) -> void:
	var p_clamped: float = clampf(precip, 0.0, 1.0)
	if ground_mat != null:
		ground_mat.set_shader_parameter("precip_amount", p_clamped)
	if tuft_mat != null:
		tuft_mat.set_shader_parameter("precip_amount", p_clamped)


func update_mouse_breeze(world_xz: Vector2) -> void:
	if ground_mat != null:
		ground_mat.set_shader_parameter("mouse_world_xz", world_xz)
	if tuft_mat != null:
		tuft_mat.set_shader_parameter("mouse_world_xz", world_xz)


func clear_resident_contacts() -> void:
	_actor_track.clear()
	_wake_nodes.clear()
	last_active_contact_count = 0
	last_live_actor_count = 0
	last_wake_node_count = 0
	if _packed_contacts.size() != MAX_ACTOR_CONTACTS:
		_packed_contacts.resize(MAX_ACTOR_CONTACTS)
	for i in range(MAX_ACTOR_CONTACTS):
		_packed_contacts[i] = Vector4.ZERO
	_push_contact_uniforms(0)


var _last_pushed_contact_sig: int = -999999

func _push_contact_uniforms(active_count: int) -> void:
	var sig: int = active_count * 1000003
	for ci in range(active_count):
		var v: Vector4 = _packed_contacts[ci]
		sig = (sig * 16777619) ^ int(round(v.x * 200.0)) ^ (int(round(v.y * 200.0)) << 10) ^ (int(round(v.z * 200.0)) << 20) ^ (int(round(v.w * 200.0)) << 5)
	if sig == _last_pushed_contact_sig:
		return
	_last_pushed_contact_sig = sig
	if ground_mat != null:
		ground_mat.set_shader_parameter("actor_contact_count", active_count)
		ground_mat.set_shader_parameter("actor_contacts", _packed_contacts)
	if tuft_mat != null:
		tuft_mat.set_shader_parameter("actor_contact_count", active_count)
		tuft_mat.set_shader_parameter("actor_contacts", _packed_contacts)


func update_resident_contacts(actors: Array, delta: float, is_outdoor: bool) -> void:
	if not is_outdoor or current_biome_id == "arid_sandstone":
		if last_active_contact_count > 0 or not _actor_track.is_empty() or not _wake_nodes.is_empty():
			clear_resident_contacts()
		return

	var dt: float = maxf(delta, 0.0)
	for wi in range(_wake_nodes.size() - 1, -1, -1):
		var new_age: float = float(_wake_nodes[wi]["age"]) + dt
		if new_age >= WAKE_DURATION_S:
			_wake_nodes.remove_at(wi)
		else:
			_wake_nodes[wi]["age"] = new_age

	var seen_iids: Dictionary = {}
	var live_contacts: Array[Vector4] = []

	for act_v in actors:
		if not is_instance_valid(act_v) or not (act_v is ValleyResidentActor):
			continue
		var act: ValleyResidentActor = act_v as ValleyResidentActor
		if not act.visible:
			continue
		var iid: int = act.get_instance_id()
		if act.state == ValleyResidentActor.State.HOPPING_TO_SEAT or act.state == ValleyResidentActor.State.HOPPING_TO_STAND:
			_actor_track.erase(iid)
			continue

		var foot_pos: Vector3 = act.position
		var live_amp: float = 0.84
		if act.state == ValleyResidentActor.State.WALKING:
			live_amp = 1.0
		elif act.state == ValleyResidentActor.State.SITTING:
			foot_pos = Vector3(act.position.x, act.last_stand_pos.y, lerpf(act.position.z, act.last_stand_pos.z, 0.52))
			live_amp = 0.42

		seen_iids[iid] = true
		if not _actor_track.has(iid):
			_actor_track[iid] = {
				"prev_pos": foot_pos,
				"last_wake_pos": foot_pos
			}
		else:
			var tr: Dictionary = _actor_track[iid]
			var prev_p: Vector3 = tr["prev_pos"]
			var step_d: float = foot_pos.distance_to(prev_p)
			# 单帧大跨度跳变判定为瞬移或重置：直接吸附锚点，绝不在起终点之间拉出压草拖痕!
			if step_d > TELEPORT_STEP_M or absf(foot_pos.y - prev_p.y) > 0.55:
				tr["prev_pos"] = foot_pos
				tr["last_wake_pos"] = foot_pos
			else:
				tr["prev_pos"] = foot_pos
				var last_w: Vector3 = tr["last_wake_pos"]
				if foot_pos.distance_to(last_w) >= WAKE_DROP_DIST_M:
					_wake_nodes.append({"pos": last_w, "age": 0.0})
					while _wake_nodes.size() > MAX_WAKE_NODES:
						_wake_nodes.pop_front()
					tr["last_wake_pos"] = foot_pos

		if live_contacts.size() < 8:
			live_contacts.append(Vector4(foot_pos.x, foot_pos.y, foot_pos.z, live_amp))

	for old_iid in _actor_track.keys():
		if not seen_iids.has(old_iid):
			_actor_track.erase(old_iid)

	if _packed_contacts.size() != MAX_ACTOR_CONTACTS:
		_packed_contacts.resize(MAX_ACTOR_CONTACTS)

	var used: int = 0
	for lc in live_contacts:
		if used >= MAX_ACTOR_CONTACTS:
			break
		_packed_contacts[used] = lc
		used += 1
	last_live_actor_count = used

	var added_wakes: int = 0
	for wi in range(_wake_nodes.size() - 1, -1, -1):
		if used >= MAX_ACTOR_CONTACTS:
			break
		var wn: Dictionary = _wake_nodes[wi]
		var u: float = clampf(float(wn["age"]) / WAKE_DURATION_S, 0.0, 1.0)
		var env: float = (1.0 - u) * (1.0 - u)
		var spring: float = cos(u * 4.35)
		var amp: float = 0.82 * env * spring
		if absf(amp) <= 0.012:
			continue
		var wp: Vector3 = wn["pos"]
		_packed_contacts[used] = Vector4(wp.x, wp.y, wp.z, amp)
		used += 1
		added_wakes += 1
	last_wake_node_count = added_wakes

	for i in range(used, MAX_ACTOR_CONTACTS):
		_packed_contacts[i] = Vector4.ZERO

	last_active_contact_count = used
	_push_contact_uniforms(used)


static func _build_outdoor_building_obbs(outdoor_buildings: Array[Dictionary]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for b_spec in outdoor_buildings:
		var bp_pos: Array = b_spec.get("pos", [0.0, 0.0, 0.0])
		var bx: float = float(bp_pos[0])
		var bz: float = float(bp_pos[2])
		var rot_rad: float = deg_to_rad(float(b_spec.get("rot_y", 0.0)))
		var cos_r: float = cos(rot_rad)
		var sin_r: float = sin(rot_rad)

		var width_x: float = clampf(float(b_spec.get("width_m", 4.0)), 2.0, 18.0)
		var depth_z: float = clampf(float(b_spec.get("depth_m", 3.0)), 2.0, 16.0)
		var boxes: Array[Rect2] = []
		boxes.append(Rect2(-width_x * 0.5 - 0.18, -depth_z * 0.5 - 0.18, width_x + 0.36, depth_z + 0.36))

		var pass_arch: bool = bool(b_spec.get("pass_through_arch", false)) and width_x >= 3.4
		var rec_porch: bool = bool(b_spec.get("recessed_porch", false)) and (not pass_arch) and width_x >= 3.2 and depth_z >= 2.6
		if rec_porch:
			var porch_w: float = clampf(float(b_spec.get("porch_width_m", width_x * 0.42)), 1.45, width_x - 1.25)
			boxes.append(Rect2(-porch_w * 0.5 - 0.12, depth_z * 0.5 - 0.05, porch_w + 0.24, 0.62))

		var wing_info: Dictionary = OutdoorBuildingBuilder.compute_wing_layout(b_spec)
		if bool(wing_info.get("active", false)):
			var w_cx: float = float(wing_info["cx"])
			var w_cz: float = float(wing_info["cz"])
			var w_w: float = float(wing_info["width_m"]) + 0.36
			var w_d: float = float(wing_info["depth_m"]) + 0.36
			boxes.append(Rect2(w_cx - w_w * 0.5, w_cz - w_d * 0.5, w_w, w_d))

		if bool(b_spec.get("has_exterior_stair", false)):
			var floors: int = clampi(int(b_spec.get("floors", 1)), 1, 2)
			var floor_h: float = clampf(float(b_spec.get("floor_height_m", 3.35)), 2.4, 4.8)
			var plinth_h: float = clampf(float(b_spec.get("plinth_height_m", 0.68)), 0.16, 1.4)
			var roof_type: String = String(b_spec.get("roof_type", "gable"))
			var cur_y: float = plinth_h + float(floors) * floor_h
			var target_y: float = (cur_y + 0.06) if (roof_type == "flat_parapet" and floors == 1) else (plinth_h + floor_h * 0.88)
			var stair_w: float = clampf(float(b_spec.get("stair_width_m", 0.94)), 0.94, 2.60)
			var stair_on_left: bool = (String(wing_info.get("mode", "none")) == "right_l") or (String(b_spec.get("stair_side", "")) == "left")
			var side_s: float = -1.0 if stair_on_left else 1.0
			var st_cx: float = side_s * (width_x * 0.5 + stair_w * 0.5 + 0.04)
			var land_d: float = 1.24
			var land_cz: float = -depth_z * 0.5 + land_d * 0.5 + 0.18
			var z_min: float = land_cz - land_d * 0.5 - 0.16
			var z_max: float = land_cz + land_d * 0.5 + maxf(2.35, target_y / 1.22) + 0.18
			boxes.append(Rect2(st_cx - stair_w * 0.5 - 0.16, z_min, stair_w + 0.32, z_max - z_min))

		var edge_boxes: Array[Rect2] = []
		for r_local in boxes:
			edge_boxes.append(r_local.grow(0.85))

		out.append({
			"bx": bx,
			"bz": bz,
			"cos_r": cos_r,
			"sin_r": sin_r,
			"clear_boxes": boxes,
			"edge_boxes": edge_boxes
		})
	return out


func rebuild_scatter(
	outdoor_buildings: Array[Dictionary],
	spawned_records: Array[Dictionary],
	catalog: ValleyCatalog,
	terrain_grid: ValleyTerrainGrid = null
) -> void:
	if multimesh_inst == null or multimesh_inst.multimesh == null:
		return
	var bp: Dictionary = get_biome_by_id(current_biome_id)
	if (not grass_3d_enabled) or (not bool(bp.get("enable_3d_tufts", true))):
		multimesh_inst.multimesh.instance_count = 0
		return

	var building_obbs: Array[Dictionary] = _build_outdoor_building_obbs(outdoor_buildings)
	var clear_rects: Array[Rect2] = []
	var edge_boost_rects: Array[Rect2] = []

	var clearing_ids: Array[String] = [
		"street_cobble_plaza_3m", "stone_path_slab_2m", "terrain_pond_water_4m",
		"terrain_dirt_path_2m", "greenhouse_base_3m", "wood_bridge_3m",
		"stone_curb_4m", "stone_steps_2m"
	]
	for rec in spawned_records:
		var d: Dictionary = rec["data"]
		var bid: String = String(d.get("id", ""))
		if bid in clearing_ids or bid == "fence_wood_2m" or bid == "terrain_cliff_rock_3m":
			var b_meta: Dictionary = catalog.get_block(bid)
			var sz_a: Array = b_meta.get("aabb", {}).get("size", [2.0, 1.0, 2.0])
			var p_a: Array = d.get("pos", [0.0, 0.0, 0.0])
			var rot_rad: float = deg_to_rad(float(d.get("rot_y", 0.0)))
			var c_abs: float = absf(cos(rot_rad))
			var s_abs: float = absf(sin(rot_rad))
			var rw: float = float(sz_a[0]) * c_abs + float(sz_a[2]) * s_abs
			var rd: float = float(sz_a[0]) * s_abs + float(sz_a[2]) * c_abs
			var r_blk: Rect2 = Rect2(float(p_a[0]) - rw * 0.5, float(p_a[2]) - rd * 0.5, rw, rd)
			if bid in clearing_ids:
				clear_rects.append(r_blk.grow(0.08))
			edge_boost_rects.append(r_blk.grow(0.68))

	var use_grid: bool = (terrain_grid != null and terrain_grid.is_active)
	var transforms: Array[Transform3D] = []
	var customs: Array[Color] = []

	var gx_start: float = (terrain_grid.origin_x + 1.2) if use_grid else -13.2
	var gx_end: float = (terrain_grid.origin_x + float(terrain_grid.cols) * terrain_grid.cell_size_m - 1.2) if use_grid else 12.6
	var gz_start: float = (terrain_grid.origin_z + 1.2) if use_grid else -8.6
	var gz_end: float = (terrain_grid.origin_z + float(terrain_grid.rows) * terrain_grid.cell_size_m - 1.2) if use_grid else 7.8

	var gx: float = gx_start
	while gx <= gx_end:
		var gz: float = gz_start
		while gz <= gz_end:
			var h1: float = _hash2(gx * 1.73, gz * 2.19)
			var h2: float = _hash2(gx * 3.11 + 7.1, gz * 1.37 - 4.3)
			var wx: float = gx + (h1 - 0.5) * 0.56
			var wz: float = gz + (h2 - 0.5) * 0.56
			var pt: Vector2 = Vector2(wx, wz)

			var wy: float = 0.0
			var blocked: bool = false
			var near_edge: bool = false

			if use_grid:
				var gs: Dictionary = terrain_grid.sample_grass_placement(wx, wz)
				if not bool(gs["valid"]):
					blocked = true
				else:
					wy = float(gs["y"])
					near_edge = bool(gs["near_edge"])
			else:
				wy = 1.32 if wz < -4.05 else 0.0
				blocked = (wz >= -4.05 and wz <= -3.15)
				if not blocked and wy < 0.5:
					var stream_x: float = 8.25 + sin(wz * 0.34 - 0.7) * 0.95
					if absf(wx - stream_x) < 1.38:
						blocked = true
					var main_px: float = 1.15 + sin(wz * 0.52) * 0.42
					if wz > 1.45 and wz < 8.4 and absf(wx - main_px) < 0.92:
						blocked = true
					var branch_z: float = 2.25 + sin(wx * 0.45) * 0.28
					if wx > 1.1 and wx < 10.6 and absf(wz - branch_z) < 0.68:
						blocked = true

			if not blocked:
				for obb in building_obbs:
					var dx: float = wx - float(obb["bx"])
					var dz: float = wz - float(obb["bz"])
					var cos_r: float = float(obb["cos_r"])
					var sin_r: float = float(obb["sin_r"])
					var lpt: Vector2 = Vector2(dx * cos_r - dz * sin_r, dx * sin_r + dz * cos_r)
					var c_boxes: Array = obb["clear_boxes"]
					for cb_v in c_boxes:
						var cb: Rect2 = cb_v
						if cb.has_point(lpt):
							blocked = true
							break
					if blocked:
						break
					if not near_edge:
						var e_boxes: Array = obb["edge_boxes"]
						for eb_v in e_boxes:
							var eb: Rect2 = eb_v
							if eb.has_point(lpt):
								near_edge = true
								break

			if not blocked:
				for cr in clear_rects:
					if cr.has_point(pt):
						blocked = true
						break

			if not blocked:
				if not near_edge:
					for er in edge_boost_rects:
						if er.has_point(pt):
							near_edge = true
							break
				if not use_grid and not near_edge:
					var stream_x2: float = 8.25 + sin(wz * 0.34 - 0.7) * 0.95
					if wy < 0.5 and absf(absf(wx - stream_x2) - 1.65) < 0.42:
						near_edge = true

				var keep_prob: float = 0.64 if near_edge else 0.06
				var h_keep: float = _hash2(wx * 5.17, wz * 4.83)
				if h_keep < keep_prob:
					var sc_y: float = lerpf(0.58, 0.88, h1) if near_edge else lerpf(0.46, 0.68, h1)
					var sc_xz: float = lerpf(0.68, 0.94, h2)
					var yaw: float = h_keep * TAU
					var b_rot: Basis = Basis(Vector3.UP, yaw).scaled(Vector3(sc_xz, sc_y, sc_xz))
					transforms.append(Transform3D(b_rot, Vector3(wx, wy, wz)))
					var flw_roll: float = _hash2(wx * 9.3, wz * 7.7)
					var flw_kind: float = 0.0
					if near_edge and flw_roll > 0.90:
						flw_kind = 1.0 if flw_roll < 0.94 else (2.0 if flw_roll < 0.97 else 3.0)
					customs.append(Color(h1, h2, flw_kind, 1.0))

			gz += 0.94
		gx += 0.94

	var mm: MultiMesh = multimesh_inst.multimesh
	mm.instance_count = transforms.size()
	for i in range(transforms.size()):
		mm.set_instance_transform(i, transforms[i])
		mm.set_instance_custom_data(i, customs[i])


static func _build_3d_tuft_mesh() -> ArrayMesh:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var blades: Array = [
		[Vector3(-0.07, 0.0, 0.02), Vector3(-0.11, 0.30, 0.04), 0.055],
		[Vector3(0.01, 0.0, -0.03), Vector3(0.03, 0.36, -0.04), 0.060],
		[Vector3(0.08, 0.0, 0.03), Vector3(0.13, 0.27, 0.05), 0.050]
	]
	for b in blades:
		var root_p: Vector3 = b[0]
		var tip_p: Vector3 = b[1]
		var hw: float = float(b[2]) * 0.5
		var p_bl: Vector3 = root_p + Vector3(-hw, 0.0, 0.0)
		var p_br: Vector3 = root_p + Vector3(hw, 0.0, 0.0)
		var up_n: Vector3 = Vector3.UP
		# Single-sided triangle per blade; grass_blade_3d.gdshader uses cull_disabled
		st.set_normal(up_n); st.set_uv(Vector2(0.0, 1.0)); st.add_vertex(p_bl)
		st.set_normal(up_n); st.set_uv(Vector2(1.0, 1.0)); st.add_vertex(p_br)
		st.set_normal(up_n); st.set_uv(Vector2(0.5, 0.0)); st.add_vertex(tip_p)
	st.index()
	return st.commit()


static func _hash2(x: float, y: float) -> float:
	var s: float = sin(x * 12.9898 + y * 78.233) * 43758.5453
	return s - floorf(s)
