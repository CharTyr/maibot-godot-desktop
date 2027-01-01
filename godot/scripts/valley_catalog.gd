extends RefCounted
class_name ValleyCatalog
## Mai Valley v3 (r20) · 零硬编码资产目录注册表 + 室内精雕拼花地板材质 + 无灯天光漫射 GI 场 + 4 阶无黑边 Bayer X-Ray GPU 材质缓存池

var palette_tex: Texture2D
var toon_shader: Shader
var toon_opaque_shader: Shader
var indoor_floor_shader: Shader
static var _block_id_regex: RegEx = null
var indoor_floor_mat: ShaderMaterial = null
var _floor_zone_img: Image = null
var _floor_zone_tex: ImageTexture = null
var _floor_themes_uploaded: bool = false
var outline_post_mat: ShaderMaterial = null
var ramp_rows: Dictionary = {}
var ramp_row_to_name: Dictionary = {}
var ramp_base_colors: Dictionary = {}
var paintable_ramps: Array[String] = []
var prefab_mgr = null
var categories: Array = []
var blocks: Dictionary = {}
var _builtin_block_ids: Dictionary = {}
var _glb_scene_cache: Dictionary = {}
var _palette_mesh_cache: Dictionary = {}
var _palette_mesh_raw_blobs: Dictionary = {}
var _cas_mesh_cache: Dictionary = {}
var _guest_cas_hashes: Dictionary = {}
var _bp_rev_counter: int = 1
var _guest_override_backups: Dictionary = {}
var _guest_added_ids: Array[String] = []
var _rsb_script = null


func get_cached_glb_scene(block_id: String) -> PackedScene:
	if _glb_scene_cache.has(block_id):
		return _glb_scene_cache[block_id]
	var path: String = "res://assets/blocks/%s.gltf" % block_id
	if not ResourceLoader.exists(path):
		path = "res://assets/blocks/%s.glb" % block_id
	if not ResourceLoader.exists(path):
		return null
	var ps: PackedScene = load(path)
	if ps != null:
		_glb_scene_cache[block_id] = ps
	return ps

var _mat_pool: Dictionary = {}
var _mat_entries: Array[Dictionary] = []
var _mat_to_info: Dictionary = {}
var _mat_base_remaps: Dictionary = {}
var _lighting_state_initialized: bool = false
var _cur_is_indoor: bool = false
var _cur_time_preset: int = 0
var _cur_dusk_w: float = 0.0
var _cur_night_w: float = 0.0
var _cur_weather_id: String = "clear_pollen"
var _cur_biome_id: String = "meadow_summer"
var _cur_ghost_state: String = "valid"
var _indoor_light_override_active: bool = false
var _indoor_has_open_window: bool = true
var _indoor_ceiling_light_on: bool = true

# r20 · 室内无灯态天光漫射 GI 与 4 格窗棂投射场全局缓存
var _indoor_gi_active: bool = false
var _indoor_room_extent: Vector3 = Vector3(9.3, 5.85, 5.7)
var _indoor_door_x: float = 0.0
var _indoor_sun_ray: Vector3 = Vector3(-0.38, 0.68, -0.62)
var _indoor_sun_elev: float = -2.0
var _indoor_rig_has_open_window: bool = true
var _indoor_has_front_exit: bool = true
var _cur_indoor_sun_vis: float = -1.0
var _indoor_win_count: int = 0
var _indoor_win_pos_rot: Array[Vector4] = []
var _indoor_win_size: Array[Vector4] = []

# r20 · X-Ray Cutaway 全局材质同步状态
var _xray_active: bool = false
var _xray_focus_world: Vector3 = Vector3.ZERO
var _xray_cam_fwd: Vector3 = Vector3(0.0, -0.47, -0.88)
var _xray_radius_m: float = 2.05
var _xray_floor_y: float = 0.0
var _xray_front_cutaway: bool = false
var _xray_front_z: float = 999.0


func load_all() -> void:
	palette_tex = load("res://assets/palette/mai_valley_ramps_8x64.png")
	toon_shader = load("res://shaders/toon_palette.gdshader")
	toon_opaque_shader = load("res://shaders/toon_palette_opaque.gdshader")
	indoor_floor_shader = load("res://shaders/indoor_floor.gdshader")

	var pal_txt: String = FileAccess.get_file_as_string("res://assets/palette/palette_lookup.json")
	var pal_parsed: Variant = JSON.parse_string(pal_txt)
	if pal_parsed is Dictionary:
		var pal_dict: Dictionary = pal_parsed
		var r_dict: Dictionary = pal_dict.get("ramps", {})
		ramp_base_colors.clear()
		paintable_ramps.clear()
		var row_pairs: Array = []
		for r_name in r_dict.keys():
			var r_info: Dictionary = r_dict[r_name]
			var rn: String = String(r_name)
			var r_idx: int = int(r_info.get("row", 2))
			ramp_rows[rn] = r_idx
			ramp_row_to_name[r_idx] = rn
			var cols_a: Array = r_info.get("colors", ["#D9CAB4", "#EFE4CE", "#D9CAB4"])
			if cols_a.size() >= 3:
				ramp_base_colors[rn] = Color(String(cols_a[1]))
			if not (rn in ["outline", "window_day", "window_night"]):
				row_pairs.append([r_idx, rn])
		row_pairs.sort_custom(func(a: Array, b: Array) -> bool: return int(a[0]) < int(b[0]))
		for pair in row_pairs:
			paintable_ramps.append(String(pair[1]))

	var cat_txt: String = FileAccess.get_file_as_string("res://assets/catalog/block_catalog.json")
	var cat_parsed: Variant = JSON.parse_string(cat_txt)
	if cat_parsed is Dictionary:
		var cat_dict: Dictionary = cat_parsed
		categories = cat_dict.get("categories", [])
		blocks = cat_dict.get("blocks", {})
		for b_k in blocks.keys():
			var bv: Variant = blocks[b_k]
			if bv is Dictionary:
				var bd: Dictionary = bv
				if String(bd.get("source", "")) == "ugc_procedural" and int(bd.get("_bp_rev", 0)) <= 0:
					_bp_rev_counter += 1
					bd["_bp_rev"] = _bp_rev_counter
	_ensure_wall_mount_category()

	_load_all_ugc_blueprints()


func _ensure_wall_mount_category() -> void:
	var has_wall_cat: bool = false
	var door_idx: int = -1
	for i in range(categories.size()):
		if categories[i] is Dictionary:
			var cid: String = String((categories[i] as Dictionary).get("id", ""))
			if cid == "wall_mount":
				has_wall_cat = true
				break
			if cid == "door_window_roof":
				door_idx = i
	if not has_wall_cat:
		var wall_cat: Dictionary = {"id": "wall_mount", "label": "墙挂窗饰"}
		if door_idx >= 0:
			categories.insert(door_idx + 1, wall_cat)
		else:
			categories.append(wall_cat)


func bind_outline_post_material(p_mat: ShaderMaterial) -> void:
	outline_post_mat = p_mat
	_sync_outline_post_xray()


func _sync_outline_post_xray() -> void:
	if outline_post_mat == null:
		return
	outline_post_mat.set_shader_parameter("xray_active", _xray_active)
	outline_post_mat.set_shader_parameter("xray_focus_world", _xray_focus_world)
	outline_post_mat.set_shader_parameter("xray_cam_fwd", _xray_cam_fwd)
	outline_post_mat.set_shader_parameter("xray_radius_m", _xray_radius_m)
	outline_post_mat.set_shader_parameter("xray_floor_y", _xray_floor_y)
	outline_post_mat.set_shader_parameter("xray_front_cutaway", _xray_front_cutaway)
	outline_post_mat.set_shader_parameter("xray_front_z", _xray_front_z)


func _get_rsb():
	if _rsb_script == null:
		_rsb_script = load("res://scripts/room_shell_builder.gd")
	return _rsb_script


func _ensure_floor_theme_palette_uploaded() -> void:
	if indoor_floor_mat == null or _floor_themes_uploaded:
		return
	var t_pats: Array[int] = []
	var t_pri: Array[Vector3] = []
	var t_sec: Array[Vector3] = []
	var t_brd: Array[Vector3] = []
	var t_inl: Array[Vector3] = []
	var t_grv: Array[Vector3] = []
	var rsb_sc: Variant = _get_rsb()
	var r_themes: Array = rsb_sc.ROOM_THEMES
	# Upload raw sRGB floats: indoor_floor.gdshader linearizes theme_*[tidx] via mv_srgb_lit()
	# on Forward+ (and keeps sRGB on Compatibility), matching : source_color on wood_* without double-linearization.
	for i in range(8):
		var th_d: Dictionary = r_themes[mini(i, r_themes.size() - 1)]
		t_pats.append(int(th_d.get("floor_pattern", 0)))
		var c_p: Color = Color(String(th_d.get("wood_primary", "#C99862")))
		var c_s: Color = Color(String(th_d.get("wood_secondary", "#B98653")))
		var c_b: Color = Color(String(th_d.get("wood_border", "#694C42")))
		var c_i: Color = Color(String(th_d.get("wood_inlay", "#E6C490")))
		var c_g: Color = Color(String(th_d.get("wood_groove", "#7D513B")))
		t_pri.append(Vector3(c_p.r, c_p.g, c_p.b))
		t_sec.append(Vector3(c_s.r, c_s.g, c_s.b))
		t_brd.append(Vector3(c_b.r, c_b.g, c_b.b))
		t_inl.append(Vector3(c_i.r, c_i.g, c_i.b))
		t_grv.append(Vector3(c_g.r, c_g.g, c_g.b))
	indoor_floor_mat.set_shader_parameter("theme_patterns", t_pats)
	indoor_floor_mat.set_shader_parameter("theme_primary", t_pri)
	indoor_floor_mat.set_shader_parameter("theme_secondary", t_sec)
	indoor_floor_mat.set_shader_parameter("theme_border", t_brd)
	indoor_floor_mat.set_shader_parameter("theme_inlay", t_inl)
	indoor_floor_mat.set_shader_parameter("theme_groove", t_grv)
	_floor_themes_uploaded = true


func update_indoor_floor_zones_texture(hx: float, hz: float, floor_zones: Array, wing: Rect2 = Rect2()) -> void:
	if indoor_floor_mat == null:
		return
	_ensure_floor_theme_palette_uploaded()
	if floor_zones.is_empty():
		indoor_floor_mat.set_shader_parameter("zone_map_active", false)
		return
	var safe_hx: float = maxf(hx, 0.25)
	var safe_hz: float = maxf(hz, 0.25)
	var room_w: float = safe_hx * 2.0
	# 0.25m 栅格 R8 索引贴图 (例如 16m×10.5m 仅 64×42 字节 = 2.6 KB，更新耗时 < 0.08ms!)
	var w_px: int = maxi(4, int(roundf(room_w / 0.25)))
	# One atlas covers both the main floor and the extension, anchored at the back wall.
	var depth: float = maxf(safe_hz * 2.0 + maxf(wing.size.y, 0.0), 0.25)
	var h_px: int = maxi(4, int(roundf(depth / 0.25)))
	var buf: PackedByteArray = PackedByteArray()
	buf.resize(w_px * h_px)
	buf.fill(0)
	var rsb_sc: Variant = _get_rsb()
	for zv in floor_zones:
		if not (zv is Dictionary):
			continue
		var zd: Dictionary = zv
		var tid_b: int = int(rsb_sc.call("get_theme_index_1based", String(zd.get("theme", "terracotta_bakery"))))
		var ix0: int = clampi(int(roundf((float(zd.get("min_x", -2.0)) + safe_hx) / room_w * w_px)), 0, w_px)
		var ix1: int = clampi(int(roundf((float(zd.get("max_x", 2.0)) + safe_hx) / room_w * w_px)), 0, w_px)
		var iz0: int = clampi(int(roundf((float(zd.get("min_z", -2.0)) + safe_hz) / depth * h_px)), 0, h_px)
		var iz1: int = clampi(int(roundf((float(zd.get("max_z", 2.0)) + safe_hz) / depth * h_px)), 0, h_px)
		for iz in range(iz0, iz1):
			var row_off: int = iz * w_px
			for ix in range(ix0, ix1):
				buf[row_off + ix] = tid_b
	if _floor_zone_img == null or _floor_zone_img.get_width() != w_px or _floor_zone_img.get_height() != h_px:
		_floor_zone_img = Image.create_from_data(w_px, h_px, false, Image.FORMAT_R8, buf)
		_floor_zone_tex = ImageTexture.create_from_image(_floor_zone_img)
		indoor_floor_mat.set_shader_parameter("zone_map_tex", _floor_zone_tex)
	else:
		_floor_zone_img.set_data(w_px, h_px, false, Image.FORMAT_R8, buf)
		_floor_zone_tex.update(_floor_zone_img)
	indoor_floor_mat.set_shader_parameter("zone_map_active", true)


func get_indoor_floor_material(th: Dictionary, hx: float, hz: float, door_x: float, floor_zones: Array = [], wing: Rect2 = Rect2()) -> ShaderMaterial:
	if indoor_floor_mat == null:
		indoor_floor_mat = ShaderMaterial.new()
		indoor_floor_mat.shader = indoor_floor_shader
		_floor_themes_uploaded = false
	indoor_floor_mat.set_shader_parameter("floor_pattern", int(th.get("floor_pattern", 0)))
	indoor_floor_mat.set_shader_parameter("wood_primary", Color(String(th.get("wood_primary", "#C99862"))))
	indoor_floor_mat.set_shader_parameter("wood_secondary", Color(String(th.get("wood_secondary", "#B98653"))))
	indoor_floor_mat.set_shader_parameter("wood_border", Color(String(th.get("wood_border", "#694C42"))))
	indoor_floor_mat.set_shader_parameter("wood_inlay", Color(String(th.get("wood_inlay", "#E6C490"))))
	indoor_floor_mat.set_shader_parameter("wood_groove", Color(String(th.get("wood_groove", "#7D513B"))))
	indoor_floor_mat.set_shader_parameter("room_half_xz", Vector2(hx, hz))
	indoor_floor_mat.set_shader_parameter("door_x", door_x)
	indoor_floor_mat.set_shader_parameter("front_wing_rect", Vector4(wing.position.x, wing.end.x, wing.position.y, wing.end.y))
	update_indoor_floor_zones_texture(hx, hz, floor_zones, wing)

	_apply_indoor_floor_lighting_params()
	_apply_indoor_daylight_to_floor_mat()
	return indoor_floor_mat


func set_indoor_floor_brush_hover(active: bool, rect_center_half: Vector4 = Vector4.ZERO) -> void:
	if indoor_floor_mat == null:
		return
	indoor_floor_mat.set_shader_parameter("brush_hover_active", active)
	indoor_floor_mat.set_shader_parameter("brush_hover_rect", rect_center_half)


func set_indoor_room_lighting_state(active: bool, has_open_window: bool = true, ceiling_light_on: bool = true) -> void:
	if _indoor_light_override_active == active and _indoor_has_open_window == has_open_window and _indoor_ceiling_light_on == ceiling_light_on:
		return
	_indoor_light_override_active = active
	_indoor_has_open_window = has_open_window
	_indoor_ceiling_light_on = ceiling_light_on
	_cur_indoor_sun_vis = _eval_indoor_sun_vis() if _indoor_gi_active else -1.0
	_apply_indoor_floor_lighting_params()
	for info in _mat_entries:
		var mat: ShaderMaterial = info["mat"] as ShaderMaterial
		_apply_continuous_lighting_to_mat(
			mat,
			String(info["slot_kind"]),
			String(info["glass_mode"]),
			_cur_dusk_w,
			_cur_night_w,
			_cur_is_indoor,
			_cur_weather_id
		)
		if _indoor_gi_active and not bool(info["is_ghost"]):
			mat.set_shader_parameter("indoor_sun_vis", _cur_indoor_sun_vis)


func _eval_indoor_sun_vis() -> float:
	if not _cur_is_indoor or not _indoor_gi_active:
		return 0.0
	if _indoor_win_count <= 0:
		return 0.0
	if _indoor_light_override_active and not _indoor_has_open_window:
		return 0.0
	if not _indoor_rig_has_open_window and not _indoor_has_front_exit:
		return 0.0
	# Smoothly suppress indoor window sun patches at night even when ceiling lights are on.
	var night_fade: float = 1.0 - smoothstep(0.28, 0.72, _cur_night_w)
	var elev_fade: float = 1.0
	if _indoor_sun_elev > -1.5:
		elev_fade = smoothstep(0.02, 0.22, _indoor_sun_elev)
	var weather_fade: float = 1.0
	if _cur_weather_id == "summer_rain":
		weather_fade = 0.16
	elif _cur_weather_id == "soft_snow":
		weather_fade = 0.35
	return clampf(night_fade * elev_fade * weather_fade, 0.0, 1.0)


func _eval_indoor_lighting_tint_bias(dusk_w: float, night_w: float) -> Dictionary:
	if not _indoor_light_override_active:
		var def_tint: Color = Color(1.0, 1.0, 1.0).lerp(Color(1.04, 0.89, 0.80), dusk_w).lerp(Color(0.70, 0.74, 0.90), night_w)
		var def_bias: float = lerpf(lerpf(0.0, 0.34, dusk_w), 0.74, night_w)
		return {"tint": def_tint, "bias": def_bias}
	# Windowless room (or all curtains drawn): strictly 0% external sun/dusk/night influence!
	if not _indoor_has_open_window:
		if _indoor_ceiling_light_on:
			return {"tint": Color(1.0, 0.97, 0.92), "bias": 0.14}
		return {"tint": Color(0.55, 0.59, 0.72), "bias": 0.88}
	# Room with open window(s): outdoor sunlight enters naturally; ceiling main light boosts/dims interior!
	if _indoor_ceiling_light_on:
		var t_on: Color = Color(1.0, 1.0, 1.0).lerp(Color(1.04, 0.90, 0.82), dusk_w).lerp(Color(0.86, 0.84, 0.86), night_w)
		var b_on: float = lerpf(lerpf(0.0, 0.26, dusk_w), 0.34, night_w)
		return {"tint": t_on, "bias": b_on}
	var t_off: Color = Color(0.84, 0.87, 0.93).lerp(Color(0.82, 0.72, 0.72), dusk_w).lerp(Color(0.50, 0.56, 0.72), night_w)
	var b_off: float = lerpf(lerpf(0.30, 0.56, dusk_w), 0.90, night_w)
	return {"tint": t_off, "bias": b_off}


func _apply_indoor_floor_lighting_params() -> void:
	if indoor_floor_mat == null:
		return
	var lb := _eval_indoor_lighting_tint_bias(_cur_dusk_w, _cur_night_w)
	indoor_floor_mat.set_shader_parameter("time_of_day_shade_bias", float(lb["bias"]))
	indoor_floor_mat.set_shader_parameter("night_tint", lb["tint"] as Color)
	indoor_floor_mat.set_shader_parameter("indoor_sun_vis", _cur_indoor_sun_vis)


func _apply_indoor_daylight_to_toon_mat(mat: ShaderMaterial, is_ghost: bool) -> void:
	var use_gi: bool = _indoor_gi_active and (not is_ghost)
	mat.set_shader_parameter("indoor_gi_active", use_gi)
	mat.set_shader_parameter("indoor_sun_vis", _cur_indoor_sun_vis if use_gi else -1.0)
	if use_gi:
		mat.set_shader_parameter("indoor_room_extent", _indoor_room_extent)
		mat.set_shader_parameter("indoor_door_x", _indoor_door_x)
		mat.set_shader_parameter("indoor_sun_ray", _indoor_sun_ray)
		mat.set_shader_parameter("indoor_win_count", _indoor_win_count)
		mat.set_shader_parameter("indoor_win_pos_rot", _indoor_win_pos_rot)
		mat.set_shader_parameter("indoor_win_size", _indoor_win_size)


func _apply_indoor_daylight_to_floor_mat() -> void:
	if indoor_floor_mat == null:
		return
	# The floor mesh owns room_half_xz and door_x. Daylight may still describe the previous room.
	indoor_floor_mat.set_shader_parameter("indoor_sun_ray", _indoor_sun_ray)
	indoor_floor_mat.set_shader_parameter("indoor_sun_vis", _cur_indoor_sun_vis)
	indoor_floor_mat.set_shader_parameter("indoor_win_count", _indoor_win_count)
	indoor_floor_mat.set_shader_parameter("indoor_win_pos_rot", _indoor_win_pos_rot)
	indoor_floor_mat.set_shader_parameter("indoor_win_size", _indoor_win_size)


func clear_indoor_daylight_field() -> void:
	_indoor_gi_active = false
	_indoor_win_count = 0
	_indoor_sun_elev = -2.0
	_indoor_rig_has_open_window = true
	_indoor_has_front_exit = true
	_cur_indoor_sun_vis = -1.0
	for info in _mat_entries:
		var mat_e: ShaderMaterial = info.get("mat", null) as ShaderMaterial
		if mat_e != null:
			mat_e.set_shader_parameter("indoor_gi_active", false)
			mat_e.set_shader_parameter("indoor_sun_vis", -1.0)
	_apply_indoor_daylight_to_floor_mat()


func update_indoor_daylight_field(
	active: bool,
	room_extent: Vector3,
	door_x: float,
	sun_ray: Vector3,
	win_pos_rot: Array[Vector4],
	win_size: Array[Vector4],
	real_sun_elev: float = -2.0,
	has_real_open_window: bool = true,
	has_front_exit_flag: bool = true
) -> void:
	_indoor_gi_active = active
	_indoor_room_extent = room_extent
	_indoor_door_x = door_x
	_indoor_sun_ray = sun_ray.normalized() if sun_ray.length_squared() > 0.001 else Vector3(-0.38, 0.68, -0.62)
	_indoor_sun_elev = real_sun_elev
	_indoor_rig_has_open_window = has_real_open_window
	_indoor_has_front_exit = has_front_exit_flag
	const MAX_INDOOR_WINDOWS: int = 16
	_indoor_win_count = mini(win_pos_rot.size(), MAX_INDOOR_WINDOWS)

	var padded_pos: Array[Vector4] = []
	var padded_sz: Array[Vector4] = []
	for i in range(MAX_INDOOR_WINDOWS):
		padded_pos.append(win_pos_rot[i] if i < win_pos_rot.size() else Vector4.ZERO)
		padded_sz.append(win_size[i] if i < win_size.size() else Vector4.ZERO)
	_indoor_win_pos_rot = padded_pos
	_indoor_win_size = padded_sz
	_cur_indoor_sun_vis = _eval_indoor_sun_vis() if _indoor_gi_active else -1.0

	_apply_indoor_daylight_to_floor_mat()
	for info in _mat_entries:
		var mat: ShaderMaterial = info["mat"]
		_apply_indoor_daylight_to_toon_mat(mat, bool(info["is_ghost"]))


func _load_all_ugc_blueprints() -> void:
	var has_ugc_cat: bool = false
	for cd in categories:
		if cd is Dictionary and String((cd as Dictionary).get("id", "")) == "ugc_procedural":
			has_ugc_cat = true
			break
	if not has_ugc_cat:
		categories.append({"id": "ugc_procedural", "label": "UGC"})

	_ingest_ugc_blueprint_file("res://assets/ugc_blueprints/builtin_ugc_blueprints.json")
	_builtin_block_ids.clear()
	for b_k in blocks.keys():
		_builtin_block_ids[String(b_k)] = true

	var u_dir: DirAccess = DirAccess.open("user://ugc_blueprints")
	if u_dir != null:
		u_dir.list_dir_begin()
		var fn: String = u_dir.get_next()
		while not fn.is_empty():
			if not u_dir.current_is_dir() and fn.ends_with(".json"):
				_ingest_ugc_blueprint_file("user://ugc_blueprints/" + fn)
			fn = u_dir.get_next()
		u_dir.list_dir_end()
	_load_user_palette_meshes()


func _ingest_ugc_blueprint_file(path: String) -> void:
	if not FileAccess.file_exists(path):
		return
	var txt: String = FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(txt)
	if not (parsed is Dictionary):
		return
	var d: Dictionary = parsed
	if d.has("blueprints") and d["blueprints"] is Array:
		for bp_v in d["blueprints"]:
			if bp_v is Dictionary:
				register_ugc_blueprint(bp_v as Dictionary, false, true)
	elif d.has("id"):
		register_ugc_blueprint(d, false, true)


static func sanitize_block_id(raw_id: String) -> String:
	var s: String = raw_id.strip_edges()
	if s.is_empty() or s.length() > 64 or "/" in s or "\\" in s or ".." in s:
		return ""
	if _block_id_regex == null:
		_block_id_regex = RegEx.new()
		_block_id_regex.compile("^[a-z0-9_]+$")
	if _block_id_regex.search(s) == null:
		return ""
	return s


func register_ugc_blueprint(bp: Dictionary, persist_to_user: bool = false, defer_hydrate: bool = false) -> String:
	var bid: String = sanitize_block_id(String(bp.get("id", "")))
	if bid.is_empty():
		return ""
	var entry: Dictionary = bp.duplicate(true)
	entry["id"] = bid
	_bp_rev_counter += 1
	entry["_bp_rev"] = _bp_rev_counter
	entry["source"] = "ugc_procedural"
	entry["category"] = String(bp.get("category", "ugc_procedural"))
	entry["mount"] = String(bp.get("mount", "ground"))
	entry["rotatable"] = bool(bp.get("rotatable", entry["mount"] != "wall"))
	entry["glass_mode"] = String(bp.get("glass_mode", "warm"))
	entry["is_wall_host"] = bool(bp.get("is_wall_host", false))
	entry["is_surface_host"] = bool(bp.get("is_surface_host", false))
	entry["is_flat_floor"] = bool(bp.get("is_flat_floor", false))
	entry["brushable"] = bool(bp.get("brushable", false))
	entry["hidden_in_drawer"] = bool(bp.get("hidden_in_drawer", false))
	if not entry.has("variants"):
		entry["variants"] = {"default": {}}

	# entry was already deep-duplicated from bp above; normalize alias keys without duplicating arrays twice.
	if not (entry.get("declarative_sockets") is Array) and (entry.get("sockets") is Array):
		entry["declarative_sockets"] = entry["sockets"]
	if not (entry.get("declarative_lights") is Array) and (entry.get("lights") is Array):
		entry["declarative_lights"] = entry["lights"]
	if not (entry.get("declarative_surface_planes") is Array) and (entry.get("surface_planes") is Array):
		entry["declarative_surface_planes"] = entry["surface_planes"]

	if defer_hydrate and not persist_to_user:
		entry["_ugc_needs_hydrate"] = true
	else:
		_hydrate_ugc_entry(entry)
	blocks[bid] = entry

	if persist_to_user:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://ugc_blueprints"))
		var save_p: String = "user://ugc_blueprints/%s.json" % bid
		var f: FileAccess = FileAccess.open(save_p, FileAccess.WRITE)
		if f != null:
			f.store_string(JSON.stringify(bp, "  ", false) + "\n")
			f.close()
	return bid


func is_builtin_block(block_id: String) -> bool:
	return _builtin_block_ids.has(block_id)


func _backup_guest_override(bid: String) -> void:
	if _guest_override_backups.has(bid) or _guest_added_ids.has(bid):
		return
	var had_mesh: bool = _palette_mesh_cache.has(bid)
	var had_blob: bool = _palette_mesh_raw_blobs.has(bid)
	_guest_override_backups[bid] = {
		"block": (blocks[bid] as Dictionary).duplicate(true),
		"has_mesh": had_mesh,
		"mesh": _palette_mesh_cache.get(bid, null) if had_mesh else null,
		"has_raw_blob": had_blob,
		"raw_blob": (_palette_mesh_raw_blobs[bid] as PackedByteArray).duplicate() if had_blob else PackedByteArray(),
	}


func register_guest_blueprint(bp: Dictionary) -> String:
	var bid: String = sanitize_block_id(String(bp.get("id", "")))
	if bid.is_empty():
		return ""
	if _builtin_block_ids.has(bid):
		push_warning("Blocked guest attempt to override built-in block_id: " + bid)
		return ""
	if blocks.has(bid):
		_backup_guest_override(bid)
	else:
		if not _guest_added_ids.has(bid):
			_guest_added_ids.append(bid)
	return register_ugc_blueprint(bp, false)


func _load_user_palette_meshes() -> void:
	var pm_dir: DirAccess = DirAccess.open("user://ugc_palette_meshes")
	if pm_dir == null:
		return
	pm_dir.list_dir_begin()
	var fn: String = pm_dir.get_next()
	while not fn.is_empty():
		if not pm_dir.current_is_dir() and fn.ends_with(".mvpm"):
			var bid: String = fn.get_basename()
			if not _builtin_block_ids.has(bid):
				var mvpm_p: String = "user://ugc_palette_meshes/" + fn
				var meta_p: String = "user://ugc_palette_meshes/" + bid + ".json"
				var meta_d: Dictionary = {}
				if FileAccess.file_exists(meta_p):
					var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(meta_p))
					if parsed is Dictionary:
						meta_d = parsed as Dictionary
				var raw_b: PackedByteArray = FileAccess.get_file_as_bytes(mvpm_p)
				if not raw_b.is_empty():
					register_palette_mesh_from_bytes(bid, raw_b, meta_d, false, false)
		fn = pm_dir.get_next()
	pm_dir.list_dir_end()


func register_palette_mesh_from_decoded(
	block_id: String,
	decoded: Dictionary,
	raw_mvpm: PackedByteArray,
	meta_overrides: Dictionary = {},
	is_guest: bool = true,
	persist_to_user: bool = false
) -> String:
	var bid: String = sanitize_block_id(block_id)
	if bid.is_empty() or not bool(decoded.get("ok", false)):
		return ""
	if _builtin_block_ids.has(bid):
		if is_guest:
			push_warning("Blocked guest attempt to override built-in block_id with palette_mesh: " + bid)
		return ""

	if is_guest:
		if blocks.has(bid):
			_backup_guest_override(bid)
		else:
			if not _guest_added_ids.has(bid):
				_guest_added_ids.append(bid)

	var cas_hash: String = String(meta_overrides.get("cas_hash", ""))
	if cas_hash.is_empty() and not raw_mvpm.is_empty():
		cas_hash = (load("res://scripts/valley_cas_store.gd")).compute_palette_mesh_cas_hash(raw_mvpm)

	var arr_mesh: ArrayMesh = null
	if not cas_hash.is_empty() and _cas_mesh_cache.has(cas_hash):
		arr_mesh = _cas_mesh_cache[cas_hash]
	else:
		arr_mesh = (load("res://scripts/valley_palette_mesh.gd")).commit_array_mesh(decoded)
		if arr_mesh != null and not cas_hash.is_empty():
			_cas_mesh_cache[cas_hash] = arr_mesh
	if arr_mesh == null:
		return ""
	if is_guest and not cas_hash.is_empty():
		_guest_cas_hashes[cas_hash] = true

	_palette_mesh_cache[bid] = arr_mesh
	if not raw_mvpm.is_empty():
		_palette_mesh_raw_blobs[bid] = raw_mvpm

	var mount_m: String = String(meta_overrides.get("mount", decoded.get("mount", "ground")))
	if not (mount_m in ["ground", "surface", "wall"]):
		mount_m = "ground"
	var gm_s: String = String(meta_overrides.get("glass_mode", decoded.get("glass_mode", "warm")))
	if not (gm_s in ["warm", "greenhouse", "sky"]):
		gm_s = "warm"

	var entry: Dictionary = {
		"id": bid,
		"origin_id": String(meta_overrides.get("origin_id", bid)),
		"cas_hash": cas_hash,
		"label": String(meta_overrides.get("label", bid)),
		"category": String(meta_overrides.get("category", "wall_mount" if mount_m == "wall" else "ugc_procedural")),
		"source": "palette_mesh",
		"mount": mount_m,
		"glass_mode": gm_s,
		"is_surface_host": bool(meta_overrides.get("is_surface_host", decoded.get("is_surface_host", false))),
		"is_wall_host": bool(meta_overrides.get("is_wall_host", decoded.get("is_wall_host", false))),
		"is_flat_floor": bool(meta_overrides.get("is_flat_floor", decoded.get("is_flat_floor", false))),
		"hidden_in_drawer": bool(meta_overrides.get("hidden_in_drawer", is_guest)),
		"tri_count": int(decoded.get("tri_count", 0)),
		"aabb": decoded["aabb"],
		"used_ramps": decoded.get("used_ramps", []),
		"collider_boxes": decoded.get("collider_boxes", []),
		"surface_planes": meta_overrides.get("surface_planes", decoded.get("surface_planes", [])),
		"sockets": meta_overrides.get("sockets", []),
		"lights": meta_overrides.get("lights", []),
		"variants": meta_overrides.get("variants", {"default": {}})
	}
	blocks[bid] = entry

	if persist_to_user and not is_guest and not raw_mvpm.is_empty():
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://ugc_palette_meshes"))
		var f_bin: FileAccess = FileAccess.open("user://ugc_palette_meshes/%s.mvpm" % bid, FileAccess.WRITE)
		if f_bin != null:
			f_bin.store_buffer(raw_mvpm)
			f_bin.close()
		var meta_save: Dictionary = {
			"origin_id": entry["origin_id"],
			"label": entry["label"],
			"category": entry["category"],
			"mount": entry["mount"],
			"glass_mode": entry["glass_mode"],
			"is_surface_host": entry["is_surface_host"],
			"is_wall_host": entry["is_wall_host"],
			"is_flat_floor": entry["is_flat_floor"],
			"hidden_in_drawer": entry["hidden_in_drawer"],
			"surface_planes": entry["surface_planes"],
			"sockets": entry["sockets"],
			"lights": entry["lights"],
			"variants": entry["variants"]
		}
		var f_meta: FileAccess = FileAccess.open("user://ugc_palette_meshes/%s.json" % bid, FileAccess.WRITE)
		if f_meta != null:
			f_meta.store_string(JSON.stringify(meta_save, "  ", false) + "\n")
			f_meta.close()

	return bid


func register_palette_mesh_from_bytes(
	block_id: String,
	raw_mvpm: PackedByteArray,
	meta_overrides: Dictionary = {},
	is_guest: bool = true,
	persist_to_user: bool = false
) -> String:
	var decoded: Dictionary = (load("res://scripts/valley_palette_mesh.gd")).decode_surface_arrays(raw_mvpm, ramp_row_to_name)
	if not bool(decoded.get("ok", false)):
		return ""
	return register_palette_mesh_from_decoded(block_id, decoded, raw_mvpm, meta_overrides, is_guest, persist_to_user)


func get_palette_array_mesh(block_id: String) -> ArrayMesh:
	return _palette_mesh_cache.get(block_id, null)


func export_block_mvpm_bytes(block_id: String) -> PackedByteArray:
	if _palette_mesh_raw_blobs.has(block_id):
		return _palette_mesh_raw_blobs[block_id]
	var b_meta: Dictionary = get_block(block_id)
	var mvpm_p: String = String(b_meta.get("mvpm_path", ""))
	if not mvpm_p.is_empty() and FileAccess.file_exists(mvpm_p):
		return FileAccess.get_file_as_bytes(mvpm_p)
	var ps: PackedScene = get_cached_glb_scene(block_id)
	if ps != null:
		var inst: Node = ps.instantiate()
		var mesh_entries: Array = []
		_collect_mesh_instances_recursive(inst, Transform3D.IDENTITY, mesh_entries, true)
		var enc: PackedByteArray = (load("res://scripts/valley_palette_mesh.gd")).encode_from_mesh_instances(mesh_entries, b_meta) if not mesh_entries.is_empty() else PackedByteArray()
		inst.free()
		return enc
	return PackedByteArray()


static func _collect_mesh_instances_recursive(n: Node, parent_xf: Transform3D, out_list: Array, is_root: bool = true) -> void:
	if n is Node3D and not (n as Node3D).visible:
		return
	var cur_xf: Transform3D = parent_xf
	if not is_root and n is Node3D:
		cur_xf = parent_xf * (n as Node3D).transform
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
		out_list.append({"mesh": (n as MeshInstance3D).mesh, "transform": cur_xf})
	for c in n.get_children():
		_collect_mesh_instances_recursive(c, cur_xf, out_list, false)


func _prune_unreferenced_cas_mesh_cache(guest_only: bool = false) -> void:
	if _cas_mesh_cache.is_empty():
		if guest_only:
			_guest_cas_hashes.clear()
		return
	var referenced: Dictionary = {}
	for b_k in blocks.keys():
		var bv: Variant = blocks[b_k]
		if bv is Dictionary:
			var ch: String = String((bv as Dictionary).get("cas_hash", ""))
			if not ch.is_empty():
				referenced[ch] = true
	var candidates: Array = _guest_cas_hashes.keys() if guest_only else _cas_mesh_cache.keys()
	for h_v in candidates:
		var h: String = String(h_v)
		if not referenced.has(h):
			_cas_mesh_cache.erase(h)
			_guest_cas_hashes.erase(h)
	if guest_only:
		_guest_cas_hashes.clear()


func clear_guest_assets() -> void:
	for bid in _guest_added_ids:
		blocks.erase(bid)
		_palette_mesh_cache.erase(bid)
		_palette_mesh_raw_blobs.erase(bid)
	for bid in _guest_override_backups.keys():
		var bak_v: Variant = _guest_override_backups[bid]
		if bak_v is Dictionary and (bak_v as Dictionary).has("block"):
			var bak: Dictionary = bak_v
			blocks[bid] = bak["block"]
			if bool(bak.get("has_mesh", false)) and bak.get("mesh", null) != null:
				_palette_mesh_cache[bid] = bak["mesh"]
			else:
				_palette_mesh_cache.erase(bid)
			if bool(bak.get("has_raw_blob", false)):
				_palette_mesh_raw_blobs[bid] = bak["raw_blob"]
			else:
				_palette_mesh_raw_blobs.erase(bid)
		else:
			blocks[bid] = bak_v
			_palette_mesh_cache.erase(bid)
			_palette_mesh_raw_blobs.erase(bid)
	_guest_added_ids.clear()
	_guest_override_backups.clear()
	_prune_unreferenced_cas_mesh_cache(true)


func clear_guest_blueprints() -> void:
	clear_guest_assets()


func is_palette_mesh(block_id: String) -> bool:
	if not blocks.has(block_id):
		return false
	var b: Dictionary = blocks[block_id]
	return String(b.get("source", "")) == "palette_mesh"


func is_ugc_procedural(block_id: String) -> bool:
	if not blocks.has(block_id):
		return false
	var b: Dictionary = blocks[block_id]
	return String(b.get("source", "")) == "ugc_procedural"


func save_custom_ugc_variant_as_blueprint(base_id: String, ugc_seed: int, ugc_params: Dictionary) -> String:
	if not is_ugc_procedural(base_id):
		return ""
	var base_bp: Dictionary = (blocks[base_id] as Dictionary).duplicate(true)
	var custom_idx: int = 1
	while blocks.has("%s_u%d" % [base_id, custom_idx]):
		custom_idx += 1
	var new_id: String = "%s_u%d" % [base_id, custom_idx]
	base_bp["origin_id"] = String(base_bp.get("origin_id", base_id))
	base_bp["id"] = new_id
	base_bp["label"] = "%s#%d" % [String(base_bp.get("label", base_id)).replace("UGC·", "自制·"), custom_idx]
	base_bp["default_seed"] = ugc_seed
	var merged_p: Dictionary = (base_bp.get("params", {}) as Dictionary).duplicate(true)
	for k in ugc_params.keys():
		merged_p[k] = ugc_params[k]
	base_bp["params"] = merged_p
	base_bp.erase("aabb")
	base_bp.erase("used_ramps")
	return register_ugc_blueprint(base_bp, true)


func has_block(block_id: String) -> bool:
	return blocks.has(block_id)


func _hydrate_ugc_entry(entry: Dictionary) -> void:
	if not bool(entry.get("_ugc_needs_hydrate", false)) and entry.has("aabb"):
		return
	entry.erase("_ugc_needs_hydrate")
	var def_seed: int = int(entry.get("default_seed", 101))
	var ugc_sc = load("res://scripts/ugc_procedural_asset_builder.gd")
	var pkg: Dictionary = ugc_sc.call("build_ugc_package", self, entry, def_seed, {}) as Dictionary
	entry["aabb"] = pkg["aabb"]
	entry["sockets"] = pkg["sockets"]
	entry["lights"] = pkg["lights"]
	entry["surface_planes"] = pkg.get("surface_planes", [])
	entry["used_ramps"] = pkg["used_ramps"]


func get_block(block_id: String) -> Dictionary:
	if blocks.has(block_id):
		var b: Dictionary = blocks[block_id]
		if bool(b.get("_ugc_needs_hydrate", false)):
			_hydrate_ugc_entry(b)
		return b
	return {}


func get_mount_mode(block_id: String) -> String:
	if not blocks.has(block_id):
		return "ground"
	return String((blocks[block_id] as Dictionary).get("mount", "ground"))


func is_wall_mounted(block_id: String) -> bool:
	return get_mount_mode(block_id) == "wall"


func is_rotatable_block(block_id: String) -> bool:
	if is_wall_mounted(block_id):
		return false
	if not blocks.has(block_id):
		return true
	var b: Dictionary = blocks[block_id]
	return bool(b.get("rotatable", true))


func get_block_size_vec(block_id: String) -> Vector3:
	var b: Dictionary = get_block(block_id)
	var aabb_d: Dictionary = b.get("aabb", {})
	var mn: Array = aabb_d.get("min", [-0.45, 0.0, -0.45])
	var mx: Array = aabb_d.get("max", [0.45, 0.9, 0.45])
	return Vector3(
		maxf(float(mx[0]) - float(mn[0]), 0.08),
		maxf(float(mx[1]) - float(mn[1]), 0.06),
		maxf(float(mx[2]) - float(mn[2]), 0.08)
	)


func is_tall_xray_occluder_block(block_id: String) -> bool:
	if not blocks.has(block_id):
		return false
	var b: Dictionary = get_block(block_id)
	if bool(b.get("is_flat_floor", false)):
		return false
	if String(b.get("mount", "ground")) == "wall" and not block_id.begins_with("roof_"):
		return false
	var sz: Vector3 = get_block_size_vec(block_id)
	return sz.y >= 2.22


func is_compact_multi_surface_prop(block_id: String) -> bool:
	var b: Dictionary = get_block(block_id)
	var mount_m: String = String(b.get("mount", "ground"))
	if mount_m == "surface":
		return true
	if mount_m == "wall" or bool(b.get("is_surface_host", false)) or bool(b.get("is_wall_host", false)) or bool(b.get("is_flat_floor", false)):
		return false
	if block_id.begins_with("tree_") or block_id.begins_with("roof_") or block_id.begins_with("door_") or block_id.begins_with("wall_"):
		return false
	var sz: Vector3 = get_block_size_vec(block_id)
	return maxf(sz.x, sz.z) <= 1.18 and sz.y <= 1.48


func get_ramp_row(ramp_name: String) -> int:
	if ramp_rows.has(ramp_name):
		return int(ramp_rows[ramp_name])
	return 2


func get_ramp_uv(ramp_name: String, step_col: int = 2) -> Vector2:
	var row: int = get_ramp_row(ramp_name)
	return Vector2((float(step_col) + 0.5) / 8.0, (float(row) + 0.5) / 64.0)


func get_variant_names(block_id: String) -> Array[String]:
	var out: Array[String] = []
	var b: Dictionary = get_block(block_id)
	var vars_dict: Dictionary = b.get("variants", {"default": {}})
	if vars_dict.has("default"):
		out.append("default")
	for k in vars_dict.keys():
		var ks: String = String(k)
		if ks != "default":
			out.append(ks)
	if out.is_empty():
		out.append("default")
	return out


func resolve_variant_remap(block_id: String, variant_name: String) -> Dictionary:
	var b: Dictionary = get_block(block_id)
	var vars_dict: Dictionary = b.get("variants", {})
	if vars_dict.has(variant_name):
		var vm: Dictionary = vars_dict[variant_name]
		return vm
	return {}


func _build_remap_vectors(remap_dict: Dictionary) -> Array[Vector4]:
	var src_arr: Array[float] = [-1.0, -1.0, -1.0, -1.0]
	var dst_arr: Array[float] = [-1.0, -1.0, -1.0, -1.0]
	var idx: int = 0
	for src_name in remap_dict.keys():
		if idx >= 4:
			break
		var dst_name: String = String(remap_dict[src_name])
		src_arr[idx] = float(get_ramp_row(String(src_name)))
		dst_arr[idx] = float(get_ramp_row(dst_name))
		idx += 1
	return [
		Vector4(src_arr[0], src_arr[1], src_arr[2], src_arr[3]),
		Vector4(dst_arr[0], dst_arr[1], dst_arr[2], dst_arr[3])
	]


func _apply_effective_remap(mat: ShaderMaterial, slot_kind: String, base_remap: Dictionary, is_indoor: bool, biome_id: String) -> void:
	var eff: Dictionary = base_remap.duplicate()
	if slot_kind == "foliage" and not is_indoor:
		if biome_id == "autumn_ochre" and not eff.has("foliage_meadow"):
			eff["foliage_meadow"] = "fabric_ochre"
		elif biome_id == "misty_coast" and not eff.has("foliage_meadow"):
			eff["foliage_meadow"] = "roof_moss_green"
	var vecs: Array[Vector4] = _build_remap_vectors(eff)
	mat.set_shader_parameter("remap_src", vecs[0])
	mat.set_shader_parameter("remap_dst", vecs[1])


static func _ghost_params_for_state(state_kind: String) -> Array:
	match state_kind:
		"overlap":
			return [Color(1.00, 0.58, 0.36), 0.38]
		"kitbash":
			return [Color(1.00, 0.87, 0.46), 0.30]
		"grab":
			return [Color(0.58, 0.90, 1.00), 0.28]
		_:
			return [Color(0.72, 0.96, 0.82), 0.24]


func set_ghost_feedback_state(state_kind: String) -> void:
	if _cur_ghost_state == state_kind:
		return
	_cur_ghost_state = state_kind
	var gp: Array = _ghost_params_for_state(state_kind)
	for info in _mat_entries:
		if bool(info["is_ghost"]):
			var mat: ShaderMaterial = info["mat"]
			mat.set_shader_parameter("ghost_tint", gp[0])
			mat.set_shader_parameter("ghost_mix", float(gp[1]))


func _resolve_target_toon_shader(uses_dither: bool, allow_xray: bool) -> Shader:
	if uses_dither or ((_xray_active or _xray_front_cutaway) and allow_xray) or toon_opaque_shader == null:
		return toon_shader
	return toon_opaque_shader


func _apply_xray_to_mat(mat: ShaderMaterial, slot_kind: String, is_ghost: bool, uses_dither: bool = false) -> void:
	var allow_xray: bool = (not is_ghost) and (slot_kind != "shadow_gobo")
	var wanted_sh: Shader = _resolve_target_toon_shader(uses_dither or is_ghost, allow_xray)
	if mat.shader != wanted_sh and wanted_sh != null:
		mat.shader = wanted_sh
	if not (_xray_active or _xray_front_cutaway) and wanted_sh == toon_opaque_shader:
		return
	mat.set_shader_parameter("xray_active", _xray_active and allow_xray)
	mat.set_shader_parameter("xray_focus_world", _xray_focus_world)
	mat.set_shader_parameter("xray_cam_fwd", _xray_cam_fwd)
	mat.set_shader_parameter("xray_radius_m", _xray_radius_m)
	mat.set_shader_parameter("xray_floor_y", _xray_floor_y)
	mat.set_shader_parameter("xray_front_cutaway", _xray_front_cutaway and allow_xray)
	mat.set_shader_parameter("xray_front_z", _xray_front_z)


func update_xray_cutaway(
	active: bool,
	focus_world: Vector3 = Vector3.ZERO,
	cam_fwd: Vector3 = Vector3(0.0, -0.47, -0.88),
	radius_m: float = 2.05,
	floor_y: float = 0.0,
	front_cutaway: bool = false,
	front_z: float = 999.0
) -> void:
	var norm_fwd: Vector3 = cam_fwd.normalized() if cam_fwd.length_squared() > 0.0001 else Vector3(0.0, -0.47, -0.88)
	var clamped_r: float = clampf(radius_m, 0.85, 7.5)
	var prev_any: bool = _xray_active or _xray_front_cutaway
	var new_any: bool = active or front_cutaway
	if not prev_any and not new_any:
		return
	var chg_active: bool = (_xray_active != active)
	var chg_front: bool = (_xray_front_cutaway != front_cutaway)
	var chg_focus: bool = _xray_focus_world.distance_squared_to(focus_world) >= 0.0001
	var chg_fwd: bool = _xray_cam_fwd.distance_squared_to(norm_fwd) >= 0.0001
	var chg_r: bool = not is_equal_approx(_xray_radius_m, clamped_r)
	var chg_fy: bool = not is_equal_approx(_xray_floor_y, floor_y)
	var chg_fz: bool = not is_equal_approx(_xray_front_z, front_z)
	if not (chg_active or chg_front or chg_focus or chg_fwd or chg_r or chg_fy or chg_fz):
		return

	_xray_active = active
	_xray_focus_world = focus_world
	_xray_cam_fwd = norm_fwd
	_xray_radius_m = clamped_r
	_xray_floor_y = floor_y
	_xray_front_cutaway = front_cutaway
	_xray_front_z = front_z

	_sync_outline_post_xray()

	var shader_edge: bool = (prev_any != new_any)
	var rising_edge: bool = (not prev_any) and new_any
	for info in _mat_entries:
		if not bool(info["allow_xray"]):
			continue
		var mat: ShaderMaterial = info["mat"]
		var uses_dither: bool = bool(info["uses_dither"])
		if shader_edge:
			var wanted_sh: Shader = _resolve_target_toon_shader(uses_dither, true)
			if mat.shader != wanted_sh and wanted_sh != null:
				mat.shader = wanted_sh
		if not new_any and mat.shader == toon_opaque_shader:
			continue
		if rising_edge:
			mat.set_shader_parameter("xray_active", _xray_active)
			mat.set_shader_parameter("xray_focus_world", _xray_focus_world)
			mat.set_shader_parameter("xray_cam_fwd", _xray_cam_fwd)
			mat.set_shader_parameter("xray_radius_m", _xray_radius_m)
			mat.set_shader_parameter("xray_floor_y", _xray_floor_y)
			mat.set_shader_parameter("xray_front_cutaway", _xray_front_cutaway)
			mat.set_shader_parameter("xray_front_z", _xray_front_z)
		else:
			if chg_active:
				mat.set_shader_parameter("xray_active", _xray_active)
			if chg_focus:
				mat.set_shader_parameter("xray_focus_world", _xray_focus_world)
			if chg_fwd:
				mat.set_shader_parameter("xray_cam_fwd", _xray_cam_fwd)
			if chg_r:
				mat.set_shader_parameter("xray_radius_m", _xray_radius_m)
			if chg_fy:
				mat.set_shader_parameter("xray_floor_y", _xray_floor_y)
			if chg_front:
				mat.set_shader_parameter("xray_front_cutaway", _xray_front_cutaway)
			if chg_fz:
				mat.set_shader_parameter("xray_front_z", _xray_front_z)


func get_xray_state() -> Dictionary:
	return {
		"xray_active": _xray_active,
		"xray_focus_world": [snappedf(_xray_focus_world.x, 0.01), snappedf(_xray_focus_world.y, 0.01), snappedf(_xray_focus_world.z, 0.01)],
		"xray_radius_m": snappedf(_xray_radius_m, 0.01),
		"xray_floor_y": snappedf(_xray_floor_y, 0.01),
		"xray_front_cutaway": _xray_front_cutaway,
		"xray_front_z": snappedf(_xray_front_z, 0.01)
	}


func get_surface_material(slot_kind: String, glass_mode: String, remap_dict: Dictionary, is_ghost: bool = false) -> ShaderMaterial:
	var sig_parts: Array[String] = [slot_kind, glass_mode, "ghost" if is_ghost else "solid"]
	var sorted_keys: Array = remap_dict.keys()
	sorted_keys.sort()
	for k in sorted_keys:
		sig_parts.append("%s>%s" % [String(k), String(remap_dict[k])])
	var cache_key: String = "|".join(sig_parts)

	if _mat_pool.has(cache_key):
		var cached: ShaderMaterial = _mat_pool[cache_key]
		return cached

	var uses_dither: bool = is_ghost or (slot_kind == "glass" and glass_mode in ["greenhouse", "sky"])
	var allow_xr: bool = (not is_ghost) and (slot_kind != "shadow_gobo")
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = _resolve_target_toon_shader(uses_dither, allow_xr)
	mat.set_shader_parameter("palette_tex", palette_tex)
	mat.set_shader_parameter("pixel_dither_strength", 1.0)
	if is_ghost:
		var gp: Array = _ghost_params_for_state(_cur_ghost_state)
		mat.set_shader_parameter("ghost_tint", gp[0])
		mat.set_shader_parameter("ghost_mix", float(gp[1]))
		mat.set_shader_parameter("alpha_dither", 0.55)
	else:
		mat.set_shader_parameter("ghost_mix", 0.0)
		if uses_dither:
			mat.set_shader_parameter("alpha_dither", 0.78)
		else:
			mat.set_shader_parameter("alpha_dither", 1.0)

	var base_copy: Dictionary = remap_dict.duplicate()
	_mat_base_remaps[cache_key] = base_copy
	_apply_effective_remap(mat, slot_kind, base_copy, _cur_is_indoor, _cur_biome_id)
	_apply_continuous_lighting_to_mat(mat, slot_kind, glass_mode, _cur_dusk_w, _cur_night_w, _cur_is_indoor, _cur_weather_id)
	_apply_xray_to_mat(mat, slot_kind, is_ghost, uses_dither)
	_apply_indoor_daylight_to_toon_mat(mat, is_ghost)
	_mat_pool[cache_key] = mat
	var info: Dictionary = {
		"key": cache_key,
		"mat": mat,
		"slot_kind": slot_kind,
		"glass_mode": glass_mode,
		"is_ghost": is_ghost,
		"uses_dither": uses_dither,
		"allow_xray": allow_xr,
		"is_tree_variant": false,
		"biome_id": "",
	}
	_mat_entries.append(info)
	_mat_to_info[mat.get_instance_id()] = info
	return mat


func get_tree_variant_material(base_mat: ShaderMaterial, bounce_col: Color, recede: float = 0.0) -> ShaderMaterial:
	if base_mat == null:
		return null
	var q_rec: float = snappedf(clampf(recede, 0.0, 1.0), 0.05)
	if bounce_col.a <= 0.001 and q_rec <= 0.001:
		return base_mat
	var base_info: Dictionary = _mat_to_info.get(base_mat.get_instance_id(), {})
	if base_info.is_empty():
		return base_mat
	var base_key := String(base_info["key"])
	var cache_key := "%s|tb=%s|tr=%.2f" % [base_key, bounce_col.to_html(true), q_rec]
	if _mat_pool.has(cache_key):
		var existing_mat: ShaderMaterial = _mat_pool[cache_key] as ShaderMaterial
		var ex_info: Dictionary = _mat_to_info.get(existing_mat.get_instance_id(), {})
		if not ex_info.is_empty():
			ex_info["biome_id"] = _cur_biome_id
		return existing_mat
	var mat := base_mat.duplicate(false) as ShaderMaterial
	mat.set_shader_parameter("ground_bounce", Vector4(bounce_col.r, bounce_col.g, bounce_col.b, bounce_col.a))
	mat.set_shader_parameter("border_recede", q_rec)
	var base_remap: Dictionary = _mat_base_remaps.get(base_key, {}).duplicate()
	_mat_base_remaps[cache_key] = base_remap
	_mat_pool[cache_key] = mat
	var info: Dictionary = {
		"key": cache_key,
		"mat": mat,
		"slot_kind": String(base_info["slot_kind"]),
		"glass_mode": String(base_info["glass_mode"]),
		"is_ghost": bool(base_info["is_ghost"]),
		"uses_dither": bool(base_info["uses_dither"]),
		"allow_xray": bool(base_info["allow_xray"]),
		"is_tree_variant": true,
		"biome_id": _cur_biome_id,
	}
	_mat_entries.append(info)
	_mat_to_info[mat.get_instance_id()] = info
	return mat


func prune_unused_materials(only_tree_variants: bool = false, stale_biome_only: bool = false) -> int:
	# Exact refcount without hidden expression temporaries:
	# _mat_pool[k] (1) + info["mat"] (1) + local m_obj (1) == 3 when unreferenced externally;
	# any live MeshInstance3D, ArrayMesh, or caller reference brings refcount >= 4.
	var removed: int = 0
	var kept: Array[Dictionary] = []
	for info in _mat_entries:
		var is_tv: bool = bool(info.get("is_tree_variant", false))
		var eligible: bool = (not only_tree_variants) or is_tv
		if eligible and stale_biome_only and String(info.get("biome_id", "")) == _cur_biome_id:
			eligible = false
		var m_obj: ShaderMaterial = info.get("mat", null) as ShaderMaterial
		if eligible and m_obj != null and m_obj.get_reference_count() <= 3:
			var k: String = String(info["key"])
			var mid: int = m_obj.get_instance_id()
			m_obj = null
			_mat_pool.erase(k)
			_mat_base_remaps.erase(k)
			_mat_to_info.erase(mid)
			removed += 1
		else:
			m_obj = null
			kept.append(info)
	if removed > 0:
		_mat_entries = kept
	return removed


func apply_lighting_state(time_preset: int, is_indoor: bool, weather_id: String = "clear_pollen", biome_id: String = "meadow_summer") -> void:
	_cur_time_preset = time_preset
	var dw: float = 1.0 if time_preset == 1 else 0.0
	var nw: float = 1.0 if time_preset == 2 else 0.0
	apply_continuous_lighting_state(dw, nw, is_indoor, weather_id, biome_id)


func apply_continuous_lighting_state(dusk_w: float, night_w: float, is_indoor: bool, weather_id: String = "clear_pollen", biome_id: String = "meadow_summer") -> void:
	var new_dw: float = clampf(dusk_w, 0.0, 1.0)
	var new_nw: float = clampf(night_w, 0.0, 1.0)
	var gi_needs_clear: bool = (not is_indoor) and _indoor_gi_active
	if _lighting_state_initialized and (not gi_needs_clear) and absf(_cur_dusk_w - new_dw) < 0.0005 and absf(_cur_night_w - new_nw) < 0.0005 and _cur_is_indoor == is_indoor and _cur_weather_id == weather_id and _cur_biome_id == biome_id:
		return
	var prev_biome: String = _cur_biome_id
	var prev_indoor: bool = _cur_is_indoor
	_lighting_state_initialized = true
	_cur_dusk_w = new_dw
	_cur_night_w = new_nw
	_cur_is_indoor = is_indoor
	_cur_weather_id = weather_id
	_cur_biome_id = biome_id
	if gi_needs_clear:
		_indoor_gi_active = false
		_cur_indoor_sun_vis = -1.0
	elif _indoor_gi_active:
		_cur_indoor_sun_vis = _eval_indoor_sun_vis()
	if _cur_night_w >= 0.55:
		_cur_time_preset = 2
	elif _cur_dusk_w >= 0.45:
		_cur_time_preset = 1
	else:
		_cur_time_preset = 0

	if prev_biome != biome_id:
		prune_unused_materials(true, true)

	_apply_indoor_floor_lighting_params()

	var biome_or_indoor_changed: bool = (prev_biome != biome_id) or (prev_indoor != is_indoor)
	for info in _mat_entries:
		var slot_kind: String = info["slot_kind"]
		var glass_mode: String = info["glass_mode"]
		var is_ghost: bool = bool(info["is_ghost"])
		var mat: ShaderMaterial = info["mat"]
		if slot_kind == "foliage" and biome_or_indoor_changed:
			var base_remap: Dictionary = _mat_base_remaps.get(String(info["key"]), {})
			_apply_effective_remap(mat, slot_kind, base_remap, is_indoor, biome_id)
		_apply_continuous_lighting_to_mat(mat, slot_kind, glass_mode, _cur_dusk_w, _cur_night_w, is_indoor, weather_id)
		if gi_needs_clear:
			mat.set_shader_parameter("indoor_gi_active", false)
			mat.set_shader_parameter("indoor_sun_vis", -1.0)
		elif _indoor_gi_active and not is_ghost:
			mat.set_shader_parameter("indoor_sun_vis", _cur_indoor_sun_vis)


func _apply_continuous_lighting_to_mat(mat: ShaderMaterial, slot_kind: String, glass_mode: String, dusk_w: float, night_w: float, is_indoor: bool, weather_id: String) -> void:
	var is_rainy_out: bool = (not is_indoor) and (weather_id == "summer_rain")
	mat.set_shader_parameter("shadow_floor", 0.56 if is_indoor else 0.35)

	if slot_kind == "foliage":
		# Materials are pooled across scenes. Restore wind on the way back out.
		mat.set_shader_parameter("wind_sway", not is_indoor and not OS.has_feature("android"))
		if is_indoor:
			mat.set_shader_parameter("wind_amp", 0.0)
		elif is_rainy_out:
			mat.set_shader_parameter("wind_speed", 2.45)
			mat.set_shader_parameter("wind_amp", 0.058)
		elif (not is_indoor) and weather_id == "falling_leaves":
			mat.set_shader_parameter("wind_speed", 1.95)
			mat.set_shader_parameter("wind_amp", 0.045)
		else:
			mat.set_shader_parameter("wind_speed", 1.60)
			mat.set_shader_parameter("wind_amp", 0.035)

	var day_tint: Color = Color(0.86, 0.92, 0.99) if is_rainy_out else Color(1.0, 1.0, 1.0)
	var dusk_tint: Color = Color(1.04, 0.89, 0.80)
	var night_c: Color = Color(0.70, 0.74, 0.90) if is_indoor else Color(0.58, 0.66, 0.88)

	var day_bias: float = 0.28 if is_rainy_out else 0.0
	var dusk_bias: float = 0.34 if is_indoor else 0.40
	var night_bias: float = 0.74 if is_indoor else 1.05

	var cur_tint: Color = day_tint.lerp(dusk_tint, dusk_w).lerp(night_c, night_w)
	var cur_bias: float = lerpf(lerpf(day_bias, dusk_bias, dusk_w), night_bias, night_w)
	if is_indoor and _indoor_light_override_active:
		var lb_m := _eval_indoor_lighting_tint_bias(dusk_w, night_w)
		cur_tint = lb_m["tint"] as Color
		cur_bias = float(lb_m["bias"])
	var cur_emissive: float = 0.0

	if slot_kind == "glass":
		if glass_mode == "greenhouse":
			var gh_day_e: float = 0.14 if is_rainy_out else 0.05
			cur_emissive = lerpf(lerpf(gh_day_e, 0.20, dusk_w), 0.24, night_w)
			cur_bias = lerpf(lerpf(day_bias, 0.40, dusk_w), 0.85, night_w)
		elif glass_mode == "sky":
			var sky_dusk: Color = Color(1.05, 0.82, 0.72)
			var sky_night: Color = Color(0.52, 0.64, 0.92)
			cur_tint = Color(1.0, 1.0, 1.0).lerp(sky_dusk, dusk_w).lerp(sky_night, night_w)
			cur_bias = lerpf(lerpf(-0.25, 0.25, dusk_w), 1.10, night_w)
			cur_emissive = lerpf(lerpf(0.42, 0.28, dusk_w), 0.12, night_w)
		else:
			var warm_day_e: float = 0.98 if is_rainy_out else (0.24 if is_indoor else 0.16)
			var warm_dusk_e: float = 0.85 if is_indoor else 1.45
			var warm_night_e: float = 0.82 if is_indoor else 1.38
			var warm_day_t: Color = Color(1.0, 0.96, 0.88) if is_rainy_out else Color(1.0, 1.0, 1.0)
			cur_tint = warm_day_t.lerp(Color(1.0, 0.95, 0.88), dusk_w).lerp(Color(1.0, 0.96, 0.90), night_w)
			cur_bias = lerpf(lerpf(0.08 if is_rainy_out else 0.0, 0.15, dusk_w), 0.15, night_w)
			cur_emissive = lerpf(lerpf(warm_day_e, warm_dusk_e, dusk_w), warm_night_e, night_w)

	mat.set_shader_parameter("time_of_day_shade_bias", cur_bias)
	mat.set_shader_parameter("night_tint", cur_tint)
	mat.set_shader_parameter("emissive_strength", cur_emissive)


func resolve_effective_remap(block_id: String, variant_name: String, custom_remap: Dictionary = {}) -> Dictionary:
	var merged: Dictionary = resolve_variant_remap(block_id, variant_name).duplicate()
	for src_k in custom_remap.keys():
		var sk: String = String(src_k)
		var dk: String = String(custom_remap[src_k])
		if ramp_rows.has(sk) and ramp_rows.has(dk):
			if sk == dk:
				merged.erase(sk)
			else:
				merged[sk] = dk
	return merged


func get_paintable_source_ramps(block_id: String) -> Array[String]:
	var out: Array[String] = []
	var b: Dictionary = get_block(block_id)
	var used: Array = b.get("used_ramps", [])
	for r_v in used:
		var rn: String = String(r_v)
		if not (rn in ["outline", "window_day", "window_night"]) and ramp_rows.has(rn):
			out.append(rn)
			if out.size() >= 4:
				break
	return out


func ingest_agent_or_clipboard_json(raw_txt: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(raw_txt)
	if not (parsed is Dictionary):
		return {"ok": false, "msg": "JSON 解析失败：请确认格式合法"}
	var d: Dictionary = parsed
	if d.has("blocks") and (d.get("blocks") is Array) and not d.has("scene_id"):
		if prefab_mgr == null:
			return {"ok": false, "msg": "复合印章模块已退役"}
		if not d.has("id"):
			d["id"] = "prefab_agent_%d" % (Time.get_ticks_msec() % 10000)
		var pid: String = prefab_mgr.register_prefab(d, true)
		return {"ok": not pid.is_empty(), "kind": "prefab", "id": pid, "msg": "已热加载复合印章 -> " + pid}
	elif d.has("archetype") or d.has("primitives"):
		if not d.has("id"):
			d["id"] = "ugc_agent_%d" % (Time.get_ticks_msec() % 10000)
		var bid: String = register_ugc_blueprint(d, true)
		return {"ok": not bid.is_empty(), "kind": "block", "id": bid, "msg": "已零重启热加载新资产 -> " + bid}
	return {"ok": false, "msg": "未识别的 UGC JSON：需包含 primitives/archetype 或 prefab blocks"}


func prune_unused_glb_cache() -> void:
	_glb_scene_cache.clear()
	_palette_mesh_raw_blobs.clear()
	_prune_unreferenced_cas_mesh_cache(false)
	prune_unused_materials(true, false)
