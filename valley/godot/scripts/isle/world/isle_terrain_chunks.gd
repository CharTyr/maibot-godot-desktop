extends Node3D
class_name IsleTerrainChunks
## 42-acre (7x6, 16x16 tiles each) chunked HD-2D terrain mesh + collider builder for IsleTileMap.
## Reuses MaiValley's exact meadow_grass, toon_palette, and acnh_water shaders.
## Supports O(16x16) per-acre rebuild (< 50 ms) and 3x3 active streaming window around the player.

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")

const CHAMFER_CUT: float = 0.78
const WATER_CORNER_CUT: float = 0.72
const LIP_OVERHANG: float = 0.10
const LIP_THICK: float = 0.18
const WATER_DROP: float = 0.22
const RIVERBED_DROP: float = 0.54

var tile_map: IsleTileMapScript
var catalog: ValleyCatalog
var mat_ground: ShaderMaterial
var mat_cliff: ShaderMaterial
var mat_water: ShaderMaterial
var mat_mist: ShaderMaterial
var grid_data_tex: ImageTexture = null

var current_season_id: String = "summer"
var current_snow_cover: float = 0.0

var _chunks: Dictionary = {} # Vector2i(ax, az) -> Dictionary {root, grass_mi, cliff_mi, water_mi, land_body, water_body, cliff_body}
var _horizon_skirt_root: Node3D = null
var _active_center_acre: Vector2i = Vector2i(-99, -99)
var _active_radius: int = 1
var last_acre_rebuild_ms: float = 0.0
var _grid_data_img: Image = null

const WATER_RIPPLE_SLOTS: int = 4
const WATER_RIPPLE_DURATION_S: float = 1.15
var _water_ripples: Array[Dictionary] = []
var _water_ripple_write_idx: int = 0
var _water_ripples_active_last: int = 0


func setup(p_tile_map: IsleTileMapScript, p_catalog: ValleyCatalog, p_mat_ground: ShaderMaterial) -> void:
	tile_map = p_tile_map
	catalog = p_catalog
	mat_ground = p_mat_ground
	mat_cliff = catalog.get_surface_material("palette", "warm", {}, false) if catalog != null else null
	mat_water = ShaderMaterial.new()
	mat_water.shader = load("res://shaders/acnh_water.gdshader")
	mat_water.set_shader_parameter("chamfer_banks", true)
	mat_water.set_shader_parameter("chamfer_cut_m", CHAMFER_CUT)
	mat_water.set_shader_parameter("fillet_cut_m", WATER_CORNER_CUT)
	mat_water.set_shader_parameter("player_ripple_count", 0)
	mat_water.set_shader_parameter("crown_count", 0)
	mat_water.set_shader_parameter("lane_count", 0)
	mat_water.set_shader_parameter("rainbow_mix", 0.0)
	mat_mist = ShaderMaterial.new()
	mat_mist.shader = load("res://shaders/cliff_waterfall_mist.gdshader")
	if mat_ground != null:
		mat_ground.set_shader_parameter("grid_mode", true)
		mat_ground.set_shader_parameter("grid_surf_step", 28.0)
		mat_ground.set_shader_parameter("use_chamfer_vcol", true)
		mat_ground.set_shader_parameter("show_build_grid", false)
		mat_ground.set_shader_parameter("season_id", 1)
		mat_ground.set_shader_parameter("snow_cover", 0.0)
	sync_grid_data_texture()


func _compute_grid_cell_color(cx: int, cz: int) -> Color:
	var lv := clampi(maxi(1, tile_map.get_height(cx, cz)), 1, 4)
	var g := tile_map.get_ground(cx, cz)
	var pk := tile_map.get_path(cx, cz)
	var surf := 0
	if pk == IsleTileMapScript.PathKind.CUSTOM:
		surf = 8
	elif pk == IsleTileMapScript.PathKind.TERRACOTTA:
		surf = 7
	elif pk == IsleTileMapScript.PathKind.WOOD or g == IsleTileMapScript.Ground.AIRPORT_DOCK:
		surf = 6
	elif pk == IsleTileMapScript.PathKind.SAND or g == IsleTileMapScript.Ground.BEACH:
		surf = 5
	elif pk == IsleTileMapScript.PathKind.DARK_DIRT:
		surf = 4
	elif pk == IsleTileMapScript.PathKind.BRICK or g == IsleTileMapScript.Ground.PLAZA:
		surf = 3
	elif pk == IsleTileMapScript.PathKind.DIRT:
		surf = 2
	elif pk == IsleTileMapScript.PathKind.STONE or g == IsleTileMapScript.Ground.ROCK_SHORE:
		surf = 1
	var wat := 1 if tile_map.is_water_cell(cx, cz) else 0
	var has_ramp := not tile_map.get_ramp_at(cx, cz).is_empty()
	var has_higher_nb := (
		tile_map.get_height(cx, cz - 1) > lv
		or tile_map.get_height(cx, cz + 1) > lv
		or tile_map.get_height(cx - 1, cz) > lv
		or tile_map.get_height(cx + 1, cz) > lv
	)
	var flag_f := 1.0 if has_ramp else (0.5 if has_higher_nb else 0.0)
	return Color(float(surf * 28) / 255.0, float(wat), float(lv * 50) / 255.0, flag_f)


func sync_grid_data_texture() -> void:
	if tile_map == null:
		return
	var w := IsleTileMapScript.WIDTH
	var h := IsleTileMapScript.HEIGHT
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for cz in range(h):
		for cx in range(w):
			img.set_pixel(cx, cz, _compute_grid_cell_color(cx, cz))
	_grid_data_img = img
	if grid_data_tex == null or grid_data_tex.get_width() != w or grid_data_tex.get_height() != h:
		grid_data_tex = ImageTexture.create_from_image(img)
	else:
		grid_data_tex.update(img)
	var is_lake_map := tile_map.is_lake()
	if mat_water != null:
		mat_water.set_shader_parameter("land_cells", grid_data_tex)
		mat_water.set_shader_parameter("land_origin", Vector2(IsleTileMapScript.ORIGIN_X, IsleTileMapScript.ORIGIN_Z))
		mat_water.set_shader_parameter("land_step", IsleTileMapScript.TILE_SIZE_M)
		mat_water.set_shader_parameter("lake_mode", is_lake_map)
		mat_water.set_shader_parameter("lake_lily_enabled", is_lake_map and current_season_id != "winter")
	if mat_ground != null:
		mat_ground.set_shader_parameter("grid_mode", true)
		mat_ground.set_shader_parameter("grid_surf_step", 28.0)
		mat_ground.set_shader_parameter("use_chamfer_vcol", true)
		mat_ground.set_shader_parameter("grid_data_tex", grid_data_tex)
		mat_ground.set_shader_parameter("grid_origin", Vector2(IsleTileMapScript.ORIGIN_X, IsleTileMapScript.ORIGIN_Z))
		mat_ground.set_shader_parameter("grid_dims", Vector2(float(w), float(h)))
		mat_ground.set_shader_parameter("grid_cell_size", IsleTileMapScript.TILE_SIZE_M)
		mat_ground.set_shader_parameter("lake_forest_tint", 1.0 if is_lake_map else 0.0)
	rebuild_horizon_skirt()


func patch_grid_data_halo(cx: int, cz: int, radius: int = 2) -> void:
	if tile_map == null:
		return
	var w := IsleTileMapScript.WIDTH
	var h := IsleTileMapScript.HEIGHT
	if _grid_data_img == null or grid_data_tex == null or _grid_data_img.get_width() != w or _grid_data_img.get_height() != h:
		sync_grid_data_texture()
		return
	var x0 := maxi(0, cx - radius)
	var x1 := mini(w - 1, cx + radius)
	var z0 := maxi(0, cz - radius)
	var z1 := mini(h - 1, cz + radius)
	for zz in range(z0, z1 + 1):
		for xx in range(x0, x1 + 1):
			_grid_data_img.set_pixel(xx, zz, _compute_grid_cell_color(xx, zz))
	grid_data_tex.update(_grid_data_img)


func apply_time_of_day(
	time_shade_bias: float,
	night_tint: Color,
	rain_amt: float = 0.0,
	night_dim: float = 0.0,
	rainbow_amt: float = 0.0
) -> void:
	var is_lake_now := tile_map != null and tile_map.is_lake()
	if mat_water != null:
		mat_water.set_shader_parameter("time_shade_bias", time_shade_bias)
		mat_water.set_shader_parameter("night_tint", night_tint)
		mat_water.set_shader_parameter("rain_amount", clampf(rain_amt, 0.0, 1.0))
		mat_water.set_shader_parameter("rainbow_mix", clampf(rainbow_amt, 0.0, 1.0))
		mat_water.set_shader_parameter("autumn_pond", current_season_id == "autumn")
		mat_water.set_shader_parameter("lake_mode", is_lake_now)
		mat_water.set_shader_parameter("lake_lily_enabled", is_lake_now and current_season_id != "winter")
	if mat_ground != null:
		mat_ground.set_shader_parameter("lake_forest_tint", 1.0 if is_lake_now else 0.0)
	if mat_mist != null:
		var eff_dim := clampf(maxf(night_dim, (time_shade_bias - 0.45) * 1.6), 0.0, 1.0)
		mat_mist.set_shader_parameter("night_dim", eff_dim)


func push_water_ripple(world_xz: Vector2, max_radius: float = 1.45) -> void:
	## 4-slot ring buffer driving acnh_water.gdshader concentric interactive ripples (fishing bobber, stone toss, diving).
	var slot_data := {
		"xz": world_xz,
		"age": 0.0,
		"dur": WATER_RIPPLE_DURATION_S,
		"max_r": maxf(0.45, max_radius),
	}
	if _water_ripples.size() < WATER_RIPPLE_SLOTS:
		_water_ripples.append(slot_data)
	else:
		var placed := false
		for i in range(_water_ripples.size()):
			if float(_water_ripples[i].get("age", 99.0)) >= float(_water_ripples[i].get("dur", WATER_RIPPLE_DURATION_S)):
				_water_ripples[i] = slot_data
				placed = true
				break
		if not placed:
			_water_ripples[_water_ripple_write_idx % WATER_RIPPLE_SLOTS] = slot_data
			_water_ripple_write_idx = (_water_ripple_write_idx + 1) % WATER_RIPPLE_SLOTS
	_upload_water_ripples()


func tick_water_fx(delta: float) -> void:
	if _water_ripples.is_empty():
		if _water_ripples_active_last > 0:
			_upload_water_ripples()
		return
	var keep: Array[Dictionary] = []
	for rip in _water_ripples:
		var next_age := float(rip.get("age", 0.0)) + maxf(0.0, delta)
		var dur := maxf(0.15, float(rip.get("dur", WATER_RIPPLE_DURATION_S)))
		if next_age < dur:
			rip["age"] = next_age
			keep.append(rip)
	_water_ripples = keep
	_upload_water_ripples()


func _upload_water_ripples() -> void:
	if mat_water == null:
		return
	var packed := PackedVector4Array()
	packed.resize(WATER_RIPPLE_SLOTS)
	var active_cnt := mini(_water_ripples.size(), WATER_RIPPLE_SLOTS)
	for i in range(WATER_RIPPLE_SLOTS):
		if i < active_cnt:
			var r := _water_ripples[i]
			var xz: Vector2 = r.get("xz", Vector2.ZERO) as Vector2
			var prog := clampf(float(r.get("age", 0.0)) / maxf(0.15, float(r.get("dur", WATER_RIPPLE_DURATION_S))), 0.0, 1.0)
			var max_r := float(r.get("max_r", 1.45))
			packed[i] = Vector4(xz.x, xz.y, prog, max_r)
		else:
			packed[i] = Vector4(0.0, 0.0, 1.0, 0.5)
	mat_water.set_shader_parameter("player_ripple_count", active_cnt)
	mat_water.set_shader_parameter("player_ripples", packed)
	_water_ripples_active_last = active_cnt


func sync_water_anchors(crowns: Array, fish_lanes: Array) -> void:
	## Uploads up to 8 riverside tree canopy reflection anchors & up to 4 swimming fish silhouette lanes to acnh_water.gdshader.
	if mat_water == null:
		return
	var c_arr := PackedVector4Array()
	for cv in crowns:
		if c_arr.size() >= 8:
			break
		if cv is Vector4:
			c_arr.append(cv as Vector4)
	var c_cnt := c_arr.size()
	c_arr.resize(8)
	for ci in range(c_cnt, 8):
		c_arr[ci] = Vector4.ZERO

	var l_arr := PackedVector4Array()
	for lv in fish_lanes:
		if l_arr.size() >= 4:
			break
		if lv is Vector4:
			l_arr.append(lv as Vector4)
	var l_cnt := l_arr.size()
	l_arr.resize(4)
	for li in range(l_cnt, 4):
		l_arr[li] = Vector4.ZERO

	mat_water.set_shader_parameter("crown_count", c_cnt)
	mat_water.set_shader_parameter("crowns", c_arr)
	mat_water.set_shader_parameter("lane_count", l_cnt)
	mat_water.set_shader_parameter("fish_lanes", l_arr)


func apply_season_state(season_id: String, snow_cover: float) -> void:
	var clean_s := season_id.strip_edges().to_lower()
	if clean_s.is_empty():
		clean_s = "summer"
	var clamped_snow := clampf(snow_cover, 0.0, 1.0)
	var need_rebake := (clean_s != current_season_id) or (absf(clamped_snow - current_snow_cover) >= 0.35)
	current_season_id = clean_s
	current_snow_cover = clamped_snow
	if mat_water != null:
		mat_water.set_shader_parameter("autumn_pond", current_season_id == "autumn")
	if need_rebake:
		for ak in _chunks.keys():
			var a := ak as Vector2i
			if bool((_chunks[a] as Dictionary).get("visible", false)):
				rebuild_acre(a.x, a.y)
		rebuild_horizon_skirt()


func _neighbor_height_for_mesh(nx: int, nz: int, self_lv: int) -> int:
	if tile_map == null:
		return self_lv
	if not tile_map.in_bounds(nx, nz):
		return self_lv
	return tile_map.get_height(nx, nz)


func _neighbor_is_water_for_mesh(nx: int, nz: int) -> bool:
	if tile_map == null:
		return false
	var ccx := clampi(nx, 0, IsleTileMapScript.WIDTH - 1)
	var ccz := clampi(nz, 0, IsleTileMapScript.HEIGHT - 1)
	return tile_map.is_water_cell(ccx, ccz)


func rebuild_horizon_skirt() -> void:
	## Builds a seamless 120m outer ocean / deep-lake / alpine mountain skirt surrounding the 112x96
	## playable tile grid so NO skybox void, NO abrupt rectangular cliff drop-off, and NO seabed slab
	## bar is ever visible at any camera pan, zoom, or ±18° oblique peek!
	if _horizon_skirt_root != null and is_instance_valid(_horizon_skirt_root):
		_horizon_skirt_root.queue_free()
		_horizon_skirt_root = null
	if tile_map == null:
		return
	_horizon_skirt_root = Node3D.new()
	_horizon_skirt_root.name = "HorizonSkirt"
	add_child(_horizon_skirt_root)

	var is_winter := (current_snow_cover >= 0.45 or current_season_id == "winter")
	var uv_lip := _ramp_uv("wall_cream" if is_winter else ("fabric_ochre" if current_season_id == "autumn" else "foliage_meadow"))
	var uv_earth := _ramp_uv("stone_slate" if is_winter else "wood_cedar")
	var uv_earth_deep := _ramp_uv("iron_dark" if is_winter else "wood_dark")
	var uv_stone_b := _ramp_uv("stone_warm")
	var uv_stone_a := _ramp_uv("stone_field")

	var cs := IsleTileMapScript.TILE_SIZE_M
	var map_x0 := IsleTileMapScript.ORIGIN_X
	var map_x1 := map_x0 + float(IsleTileMapScript.WIDTH) * cs
	var map_z0 := IsleTileMapScript.ORIGIN_Z
	var map_z1 := map_z0 + float(IsleTileMapScript.HEIGHT) * cs
	var ext := 124.0
	var wy0 := IsleTileMapScript.tier_y(0) - WATER_DROP
	var by0 := IsleTileMapScript.tier_y(0) - RIVERBED_DROP

	var st_water := SurfaceTool.new()
	st_water.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_grass := SurfaceTool.new()
	st_grass.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_cliff := SurfaceTool.new()
	st_cliff.begin(Mesh.PRIMITIVE_TRIANGLES)

	var emit_water_rect := func(xa: float, xb: float, za: float, zb: float) -> void:
		if xb <= xa + 0.01 or zb <= za + 0.01:
			return
		var col_w := Color(0.0, 0.25, 0.0, 1.0)
		st_water.set_color(col_w)
		st_water.set_normal(Vector3.UP)
		st_water.set_uv(Vector2(0, 0)); st_water.add_vertex(Vector3(xa, wy0, za))
		st_water.set_uv(Vector2(1, 0)); st_water.add_vertex(Vector3(xb, wy0, za))
		st_water.set_uv(Vector2(1, 1)); st_water.add_vertex(Vector3(xb, wy0, zb))
		st_water.set_uv(Vector2(0, 0)); st_water.add_vertex(Vector3(xa, wy0, za))
		st_water.set_uv(Vector2(1, 1)); st_water.add_vertex(Vector3(xb, wy0, zb))
		st_water.set_uv(Vector2(0, 1)); st_water.add_vertex(Vector3(xa, wy0, zb))
		_q(st_cliff, Vector3(xa, by0, za), Vector3(xb, by0, za), Vector3(xb, by0, zb), Vector3(xa, by0, zb), Vector3.UP, uv_stone_b)

	var has_north_ridge := tile_map.is_lake() and not tile_map.is_water_cell(IsleTileMapScript.WIDTH / 2, 0)
	if has_north_ridge:
		# Find exact west & east shore rows where the border transitions from mountain ridge into southern lake
		var wz_row := IsleTileMapScript.HEIGHT - 12
		for cz in range(40, IsleTileMapScript.HEIGHT):
			if tile_map.is_water_cell(0, cz):
				wz_row = cz
				break
		var ez_row := IsleTileMapScript.HEIGHT - 12
		for cz in range(40, IsleTileMapScript.HEIGHT):
			if tile_map.is_water_cell(IsleTileMapScript.WIDTH - 1, cz):
				ez_row = cz
				break
		var z_w_water := map_z0 + float(wz_row) * cs
		var z_e_water := map_z0 + float(ez_row) * cs

		# Seamless deep southern & flank lake water apron
		emit_water_rect.call(map_x0 - ext, map_x1 + ext, map_z1, map_z1 + ext)
		emit_water_rect.call(map_x0 - ext, map_x0, z_w_water, map_z1)
		emit_water_rect.call(map_x1, map_x1 + ext, z_e_water, map_z1)

		# Seamless L3 alpine mountain skirts matching border elevation (ZERO void drop-off!)
		var y3 := IsleTileMapScript.tier_y(3)
		var g_col := Color(1.0, 1.0, 1.0, 1.0)
		var rock_col := _tile_surface_color(IsleTileMapScript.Ground.ROCK_SHORE, IsleTileMapScript.PathKind.NONE)
		_emit_grass_quad(st_grass, map_x0 - ext, map_x1 + ext, map_z0 - ext, map_z0, y3, g_col)

		# Match each outer row on W (cx=0) and E (cx=WIDTH-1) from cz=0 down to the lake shore so L3/L2/L1/ROCK_SHORE weld 100% seamlessly!
		for cz_w in range(0, wz_row):
			var r_za := map_z0 + float(cz_w) * cs
			var r_zb := r_za + cs
			var r_lv := tile_map.get_height(0, cz_w)
			var r_y := IsleTileMapScript.tier_y(r_lv)
			var r_col := rock_col if tile_map.get_ground(0, cz_w) == IsleTileMapScript.Ground.ROCK_SHORE else g_col
			_emit_grass_quad(st_grass, map_x0 - ext, map_x0, r_za, r_zb, r_y, r_col)
			var next_lv := tile_map.get_height(0, cz_w + 1)
			if next_lv < r_lv:
				var ny_w := IsleTileMapScript.tier_y(next_lv) if not tile_map.is_water_cell(0, cz_w + 1) else by0
				_emit_cliff_span(st_cliff, Vector3(map_x0, 0.0, r_zb), Vector3(map_x0 - 46.0, 0.0, r_zb), r_y, ny_w, Vector3(0, 0, 1), uv_lip, uv_earth, uv_earth_deep)
			elif tile_map.is_water_cell(0, cz_w + 1):
				_emit_bank_span(st_cliff, Vector3(map_x0, 0.0, r_zb), Vector3(map_x0 - 46.0, 0.0, r_zb), r_y, by0, Vector3(0, 0, 1), uv_stone_a)

		for cz_e in range(0, ez_row):
			var e_za := map_z0 + float(cz_e) * cs
			var e_zb := e_za + cs
			var e_lv := tile_map.get_height(IsleTileMapScript.WIDTH - 1, cz_e)
			var e_y := IsleTileMapScript.tier_y(e_lv)
			var e_col := rock_col if tile_map.get_ground(IsleTileMapScript.WIDTH - 1, cz_e) == IsleTileMapScript.Ground.ROCK_SHORE else g_col
			_emit_grass_quad(st_grass, map_x1, map_x1 + ext, e_za, e_zb, e_y, e_col)
			var next_lv_e := tile_map.get_height(IsleTileMapScript.WIDTH - 1, cz_e + 1)
			if next_lv_e < e_lv:
				var ny_e := IsleTileMapScript.tier_y(next_lv_e) if not tile_map.is_water_cell(IsleTileMapScript.WIDTH - 1, cz_e + 1) else by0
				_emit_cliff_span(st_cliff, Vector3(map_x1 + 46.0, 0.0, e_zb), Vector3(map_x1, 0.0, e_zb), e_y, ny_e, Vector3(0, 0, 1), uv_lip, uv_earth, uv_earth_deep)
			elif tile_map.is_water_cell(IsleTileMapScript.WIDTH - 1, cz_e + 1):
				_emit_bank_span(st_cliff, Vector3(map_x1 + 46.0, 0.0, e_zb), Vector3(map_x1, 0.0, e_zb), e_y, by0, Vector3(0, 0, 1), uv_stone_a)

		# Gently stepped L4 distant mountain backdrop hills beyond N/W/E borders for layered alpine depth!
		var y4 := y3 + IsleTileMapScript.LAYER_HEIGHT_M
		_emit_grass_quad(st_grass, map_x0 - ext, map_x1 + ext, map_z0 - ext, map_z0 - 14.0, y4, g_col)
		_emit_cliff_span(st_cliff, Vector3(map_x1 + 44.0, 0.0, map_z0 - 14.0), Vector3(map_x0 - 44.0, 0.0, map_z0 - 14.0), y4, y3, Vector3(0, 0, 1), uv_lip, uv_earth, uv_earth_deep)

		# Distant far-shore pine ridge islets across the wide southern lake (z = map_z1 + 26..48)
		var far_islets: Array[Array] = [
			[-76.0, map_z1 + 28.0, 26.0, 11.0, 1.35],
			[-18.0, map_z1 + 36.0, 22.0, 9.0, 1.05],
			[44.0, map_z1 + 32.0, 30.0, 12.0, 1.50],
			[98.0, map_z1 + 26.0, 24.0, 10.0, 1.25],
		]
		for isl_spec in far_islets:
			var icx: float = float(isl_spec[0])
			var icz: float = float(isl_spec[1])
			var irx: float = float(isl_spec[2])
			var irz: float = float(isl_spec[3])
			var ih: float = float(isl_spec[4])
			_emit_grass_quad(st_grass, icx - irx, icx + irx, icz - irz, icz + irz, ih, g_col)
			_emit_cliff_span(st_cliff, Vector3(icx - irx, 0.0, icz - irz), Vector3(icx + irx, 0.0, icz - irz), ih, by0, Vector3(0, 0, -1), uv_lip, uv_stone_a, uv_earth_deep)
			_emit_cliff_span(st_cliff, Vector3(icx + irx, 0.0, icz + irz), Vector3(icx - irx, 0.0, icz + irz), ih, by0, Vector3(0, 0, 1), uv_lip, uv_stone_a, uv_earth_deep)
			_emit_cliff_span(st_cliff, Vector3(icx - irx, 0.0, icz + irz), Vector3(icx - irx, 0.0, icz - irz), ih, by0, Vector3(-1, 0, 0), uv_lip, uv_stone_a, uv_earth_deep)
			_emit_cliff_span(st_cliff, Vector3(icx + irx, 0.0, icz - irz), Vector3(icx + irx, 0.0, icz + irz), ih, by0, Vector3(1, 0, 0), uv_lip, uv_stone_a, uv_earth_deep)
	else:
		# Ocean Island & Mystery Tour Islets: seamless infinite water on all 4 sides!
		emit_water_rect.call(map_x0 - ext, map_x1 + ext, map_z0 - ext, map_z0)
		emit_water_rect.call(map_x0 - ext, map_x1 + ext, map_z1, map_z1 + ext)
		emit_water_rect.call(map_x0 - ext, map_x0, map_z0, map_z1)
		emit_water_rect.call(map_x1, map_x1 + ext, map_z0, map_z1)

		# Distant scenic reef sea-stack islets far out on the horizon (26..44m outside playable ocean!)
		var g_col_i := Color(1.0, 1.0, 1.0, 1.0)
		var sea_stacks: Array[Array] = [
			[map_x0 - 28.0, -44.0, 9.0, 7.0, 1.05],
			[map_x0 - 34.0, 38.0, 11.0, 8.0, 1.25],
			[map_x1 + 30.0, -32.0, 10.0, 7.5, 1.15],
			[map_x1 + 26.0, 52.0, 8.5, 6.5, 0.95],
			[-48.0, map_z0 - 26.0, 14.0, 8.0, 1.35],
			[56.0, map_z0 - 30.0, 12.0, 7.5, 1.20],
			[-62.0, map_z1 + 30.0, 12.0, 7.0, 1.10],
			[68.0, map_z1 + 32.0, 13.0, 7.5, 1.15],
		]
		for stk in sea_stacks:
			var sx: float = float(stk[0])
			var sz: float = float(stk[1])
			var srx: float = float(stk[2])
			var srz: float = float(stk[3])
			var sh: float = float(stk[4])
			_emit_grass_quad(st_grass, sx - srx, sx + srx, sz - srz, sz + srz, sh, g_col_i)
			_emit_cliff_span(st_cliff, Vector3(sx - srx, 0.0, sz - srz), Vector3(sx + srx, 0.0, sz - srz), sh, by0, Vector3(0, 0, -1), uv_lip, uv_stone_a, uv_earth_deep)
			_emit_cliff_span(st_cliff, Vector3(sx + srx, 0.0, sz + srz), Vector3(sx - srx, 0.0, sz + srz), sh, by0, Vector3(0, 0, 1), uv_lip, uv_stone_a, uv_earth_deep)
			_emit_cliff_span(st_cliff, Vector3(sx - srx, 0.0, sz + srz), Vector3(sx - srx, 0.0, sz - srz), sh, by0, Vector3(-1, 0, 0), uv_lip, uv_stone_a, uv_earth_deep)
			_emit_cliff_span(st_cliff, Vector3(sx + srx, 0.0, sz - srz), Vector3(sx + srx, 0.0, sz + srz), sh, by0, Vector3(1, 0, 0), uv_lip, uv_stone_a, uv_earth_deep)

	var w_mi := MeshInstance3D.new()
	w_mi.name = "HorizonWater"
	w_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	w_mi.material_override = mat_water
	w_mi.mesh = st_water.commit()
	_horizon_skirt_root.add_child(w_mi)

	var g_mi := MeshInstance3D.new()
	g_mi.name = "HorizonGround"
	g_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	g_mi.material_override = mat_ground
	g_mi.mesh = st_grass.commit()
	_horizon_skirt_root.add_child(g_mi)

	var c_mi := MeshInstance3D.new()
	c_mi.name = "HorizonCliffs"
	c_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	c_mi.material_override = mat_cliff
	c_mi.mesh = st_cliff.commit()
	_horizon_skirt_root.add_child(c_mi)


func clear_all_chunks() -> void:
	for ak in _chunks.keys():
		var cd: Dictionary = _chunks[ak] as Dictionary
		var r: Node3D = cd.get("root", null) as Node3D
		if r != null and is_instance_valid(r):
			r.queue_free()
	_chunks.clear()
	_active_center_acre = Vector2i(-99, -99)


func set_active_window(center_acre: Vector2i, radius: int = 1, force: bool = false) -> int:
	var clamped_c := Vector2i(
		clampi(center_acre.x, 0, IsleTileMapScript.ACRES_X - 1),
		clampi(center_acre.y, 0, IsleTileMapScript.ACRES_Z - 1)
	)
	if not force and clamped_c == _active_center_acre and radius == _active_radius and not _chunks.is_empty():
		return 0
	_active_center_acre = clamped_c
	_active_radius = maxi(1, radius)

	var wanted: Dictionary = {}
	var built_count := 0
	for az in range(maxi(0, clamped_c.y - _active_radius), mini(IsleTileMapScript.ACRES_Z, clamped_c.y + _active_radius + 1)):
		for ax in range(maxi(0, clamped_c.x - _active_radius), mini(IsleTileMapScript.ACRES_X, clamped_c.x + _active_radius + 1)):
			var key := Vector2i(ax, az)
			wanted[key] = true
			if not _chunks.has(key):
				rebuild_acre(ax, az)
				built_count += 1
			else:
				var cd: Dictionary = _chunks[key] as Dictionary
				var rn: Node3D = cd["root"] as Node3D
				rn.visible = true
				cd["visible"] = true

	for ak in _chunks.keys():
		if not wanted.has(ak):
			var cd: Dictionary = _chunks[ak] as Dictionary
			var rn: Node3D = cd["root"] as Node3D
			if rn != null and is_instance_valid(rn):
				rn.visible = false
			cd["visible"] = false
	return built_count


func ensure_route_ground(waypoints: Array[Vector3]) -> void:
	# Physics remains active off camera. Long walks must not stop at the last visible acre.
	for point in waypoints:
		var cell := IsleTileMapScript.world_to_cell(point.x, point.z)
		var acre := IsleTileMapScript.cell_to_acre(cell.x, cell.y)
		if not _chunks.has(acre) and tile_map.in_bounds(cell.x, cell.y):
			rebuild_acre(acre.x, acre.y)
			_chunks[acre].root.visible = false
			_chunks[acre].visible = false


func show_capture_ground(focus: Vector3) -> void:
	# Physics on the route can be ready while the player's camera streams a different acre.
	# Borrow only the tiles visible around the second camera, without moving the main window.
	var first := IsleTileMapScript.world_to_cell(focus.x - 18, focus.z - 18)
	var last := IsleTileMapScript.world_to_cell(focus.x + 18, focus.z + 18)
	var restored := []
	var low := IsleTileMapScript.cell_to_acre(maxi(0, first.x), maxi(0, first.y))
	var high := IsleTileMapScript.cell_to_acre(mini(last.x, IsleTileMapScript.WIDTH - 1), mini(last.y, IsleTileMapScript.HEIGHT - 1))
	for z in range(low.y, high.y + 1):
		for x in range(low.x, high.x + 1):
			var acre := Vector2i(x, z)
			if not _chunks.has(acre):
				rebuild_acre(x, z)
			var chunk: Dictionary = _chunks[acre]
			if not chunk.root.visible:
				chunk.root.visible = true
				restored.append(chunk)
	if not restored.is_empty():
		RenderingServer.frame_post_draw.connect(func():
			for chunk in restored:
				if is_instance_valid(chunk.root) and not chunk.visible:
					chunk.root.visible = false
		, CONNECT_ONE_SHOT)


func get_active_acre_count() -> int:
	var cnt := 0
	for ak in _chunks.keys():
		if bool((_chunks[ak] as Dictionary).get("visible", false)):
			cnt += 1
	return cnt


func rebuild_acre(ax: int, az: int) -> float:
	if tile_map == null or ax < 0 or ax >= IsleTileMapScript.ACRES_X or az < 0 or az >= IsleTileMapScript.ACRES_Z:
		return 0.0
	var t0_us := Time.get_ticks_usec()
	var key := Vector2i(ax, az)
	var cd: Dictionary = _chunks.get(key, {}) as Dictionary
	if cd.is_empty():
		var r := Node3D.new()
		r.name = "Acre_%d_%d" % [ax, az]
		add_child(r)

		var g_mi := MeshInstance3D.new()
		g_mi.name = "Grass"
		g_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		g_mi.material_override = mat_ground
		r.add_child(g_mi)

		var c_mi := MeshInstance3D.new()
		c_mi.name = "Cliffs"
		c_mi.material_override = mat_cliff
		r.add_child(c_mi)

		var w_mi := MeshInstance3D.new()
		w_mi.name = "Water"
		w_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		w_mi.material_override = mat_water
		r.add_child(w_mi)

		var m_mi := MeshInstance3D.new()
		m_mi.name = "WaterfallMist"
		m_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m_mi.material_override = mat_mist
		r.add_child(m_mi)

		var lb := StaticBody3D.new()
		lb.name = "LandBody"
		lb.collision_layer = 4 | 64
		lb.collision_mask = 0
		lb.set_meta("is_terrain_grid", true)
		lb.set_meta("is_water_cell", false)
		r.add_child(lb)

		var wb := StaticBody3D.new()
		wb.name = "WaterBody"
		wb.collision_layer = 1 | 64
		wb.collision_mask = 0
		wb.set_meta("is_terrain_grid", true)
		wb.set_meta("is_water_cell", true)
		r.add_child(wb)

		var cb := StaticBody3D.new()
		cb.name = "CliffBody"
		cb.collision_layer = 1
		cb.collision_mask = 0
		cb.set_meta("is_cliff_wall", true)
		r.add_child(cb)

		var init_vis := true
		if _active_center_acre.x >= 0:
			init_vis = (absi(ax - _active_center_acre.x) <= _active_radius and absi(az - _active_center_acre.y) <= _active_radius)
		r.visible = init_vis
		cd = {
			"root": r, "grass_mi": g_mi, "cliff_mi": c_mi, "water_mi": w_mi, "mist_mi": m_mi,
			"land_body": lb, "water_body": wb, "cliff_body": cb, "visible": init_vis,
		}
		_chunks[key] = cd

	var st_grass := SurfaceTool.new()
	st_grass.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_cliff := SurfaceTool.new()
	st_cliff.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_water := SurfaceTool.new()
	st_water.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_mist := SurfaceTool.new()
	st_mist.begin(Mesh.PRIMITIVE_TRIANGLES)

	var lb_n: StaticBody3D = cd["land_body"] as StaticBody3D
	var wb_n: StaticBody3D = cd["water_body"] as StaticBody3D
	var cb_n: StaticBody3D = cd["cliff_body"] as StaticBody3D
	for b in [lb_n, wb_n, cb_n]:
		for ch in b.get_children():
			ch.free()

	var is_winter := (current_snow_cover >= 0.45 or current_season_id == "winter")
	var uv_lip := _ramp_uv("wall_cream" if is_winter else ("fabric_ochre" if current_season_id == "autumn" else "foliage_meadow"))
	var uv_earth := _ramp_uv("stone_slate" if is_winter else "wood_cedar")
	var uv_bank := _ramp_uv("stone_slate" if is_winter else ("stone_field" if tile_map.is_lake() else "wood_cedar"))
	var uv_earth_deep := _ramp_uv("iron_dark" if is_winter else "wood_dark")
	var uv_stone_a := _ramp_uv("stone_field")
	var uv_stone_b := _ramp_uv("stone_warm")
	var uv_wood := _ramp_uv("wood_oak")

	var x_start := ax * IsleTileMapScript.ACRE_SIZE
	var z_start := az * IsleTileMapScript.ACRE_SIZE
	var x_end := mini(IsleTileMapScript.WIDTH, x_start + IsleTileMapScript.ACRE_SIZE)
	var z_end := mini(IsleTileMapScript.HEIGHT, z_start + IsleTileMapScript.ACRE_SIZE)
	var cs := IsleTileMapScript.TILE_SIZE_M

	for cz in range(z_start, z_end):
		# Row-run merged colliders per acre for fast physics & low shape count
		_build_row_colliders(lb_n, wb_n, cb_n, x_start, x_end, cz)
		for cx in range(x_start, x_end):
			var x0 := IsleTileMapScript.ORIGIN_X + float(cx) * cs
			var x1 := x0 + cs
			var z0 := IsleTileMapScript.ORIGIN_Z + float(cz) * cs
			var z1 := z0 + cs
			var lv := tile_map.get_height(cx, cz)
			var y_top := IsleTileMapScript.tier_y(lv)
			var g := tile_map.get_ground(cx, cz)
			var ramp := tile_map.get_ramp_at(cx, cz)

			if not ramp.is_empty():
				var r_dir := String(ramp.get("dir", "north"))
				var r_sty := String(ramp.get("style", "stone_staircase"))
				var is_ns_r := (r_dir == "north" or r_dir == "south")
				var nb_l := tile_map.get_ramp_at(cx - 1, cz) if is_ns_r else tile_map.get_ramp_at(cx, cz - 1)
				var nb_r := tile_map.get_ramp_at(cx + 1, cz) if is_ns_r else tile_map.get_ramp_at(cx, cz + 1)
				var skip_l := (not nb_l.is_empty() and String(nb_l.get("dir", "")) == r_dir and String(nb_l.get("style", "")) == r_sty)
				var skip_r := (not nb_r.is_empty() and String(nb_r.get("dir", "")) == r_dir and String(nb_r.get("style", "")) == r_sty)
				_emit_ramp(st_cliff, x0, x1, z0, z1, y_top, IsleTileMapScript.LAYER_HEIGHT_M, r_dir, r_sty, is_winter, uv_lip, uv_earth, uv_stone_a, uv_stone_b, not skip_l, not skip_r)
				continue

			if tile_map.is_water_cell(cx, cz):
				_emit_water_cell(st_grass, st_cliff, st_water, st_mist, cx, cz, lv, g, x0, x1, z0, z1, y_top, uv_bank, uv_earth_deep, uv_stone_a, uv_stone_b)
				continue

			var surf_col := _tile_surface_color(g, tile_map.get_path(cx, cz))
			if _is_coastal_sand_cell(cx, cz):
				var w00 := _corner_sea_weight(cx, cz)
				var w10 := _corner_sea_weight(cx + 1, cz)
				var w01 := _corner_sea_weight(cx, cz + 1)
				var w11 := _corner_sea_weight(cx + 1, cz + 1)
				if w00 > 0.001 or w10 > 0.001 or w01 > 0.001 or w11 > 0.001:
					_emit_sloped_beach_foreshore(st_grass, x0, x1, z0, z1, y_top, w00, w10, w01, w11, surf_col)
					continue

			var drop_n := _neighbor_height_for_mesh(cx, cz - 1, lv) < lv
			var drop_s := _neighbor_height_for_mesh(cx, cz + 1, lv) < lv
			var drop_w := _neighbor_height_for_mesh(cx - 1, cz, lv) < lv
			var drop_e := _neighbor_height_for_mesh(cx + 1, cz, lv) < lv

			# Natural ACNH 45-degree outer corner chamfers: ONLY auto-chamfer when raw_c == 255!
			# Explicit player square corners (raw_c == 0) or manual masks (1..15) are strictly preserved!
			var raw_c := tile_map.get_chamfer(cx, cz)
			var cmask := tile_map.get_effective_chamfer_mask(cx, cz)
			var w_n := _neighbor_is_water_for_mesh(cx, cz - 1)
			var w_s := _neighbor_is_water_for_mesh(cx, cz + 1)
			var w_w := _neighbor_is_water_for_mesh(cx - 1, cz)
			var w_e := _neighbor_is_water_for_mesh(cx + 1, cz)
			if raw_c == 255 and not tile_map.is_bridge_cell(cx, cz) and g != IsleTileMapScript.Ground.PLAZA and g != IsleTileMapScript.Ground.AIRPORT_DOCK:
				if (drop_n or w_n) and (drop_w or w_w): cmask |= 1
				if (drop_n or w_n) and (drop_e or w_e): cmask |= 2
				if (drop_s or w_s) and (drop_e or w_e): cmask |= 4
				if (drop_s or w_s) and (drop_w or w_w): cmask |= 8

			var c_nw := CHAMFER_CUT if (cmask & 1) != 0 else 0.0
			var c_ne := CHAMFER_CUT if (cmask & 2) != 0 else 0.0
			var c_se := CHAMFER_CUT if (cmask & 4) != 0 else 0.0
			var c_sw := CHAMFER_CUT if (cmask & 8) != 0 else 0.0

			var encoded_col := Color(surf_col.r, surf_col.g, float(cmask) / 15.0, surf_col.a)
			_emit_chamfered_grass_poly(st_grass, x0, x1, z0, z1, y_top, c_nw, c_ne, c_se, c_sw, encoded_col)
			if drop_n:
				_emit_cliff_crest_grass_skirt(st_grass, Vector3(x0 + c_nw, 0, z0), Vector3(x1 - c_ne, 0, z0), y_top, Vector3(0, 0, -1), encoded_col)
			if drop_s:
				_emit_cliff_crest_grass_skirt(st_grass, Vector3(x1 - c_se, 0, z1), Vector3(x0 + c_sw, 0, z1), y_top, Vector3(0, 0, 1), encoded_col)
			if drop_w:
				_emit_cliff_crest_grass_skirt(st_grass, Vector3(x0, 0, z1 - c_sw), Vector3(x0, 0, z0 + c_nw), y_top, Vector3(-1, 0, 0), encoded_col)
			if drop_e:
				_emit_cliff_crest_grass_skirt(st_grass, Vector3(x1, 0, z0 + c_ne), Vector3(x1, 0, z1 - c_se), y_top, Vector3(1, 0, 0), encoded_col)

			# Fill chamfered corner under-triangles cleanly (water surface if corner borders water, else lower grass)
			if c_nw > 0.0:
				_emit_corner_under_fill(st_grass, st_cliff, st_water, cx, cz, cx - 1, cz - 1, cx, cz - 1, cx - 1, cz,
					Vector3(x0, 0, z0), Vector3(x0 + c_nw, 0, z0), Vector3(x0, 0, z0 + c_nw), y_top, uv_lip, uv_earth, uv_earth_deep, uv_stone_b, uv_bank)
			if c_ne > 0.0:
				_emit_corner_under_fill(st_grass, st_cliff, st_water, cx, cz, cx + 1, cz - 1, cx, cz - 1, cx + 1, cz,
					Vector3(x1, 0, z0), Vector3(x1, 0, z0 + c_ne), Vector3(x1 - c_ne, 0, z0), y_top, uv_lip, uv_earth, uv_earth_deep, uv_stone_b, uv_bank)
			if c_se > 0.0:
				_emit_corner_under_fill(st_grass, st_cliff, st_water, cx, cz, cx + 1, cz + 1, cx, cz + 1, cx + 1, cz,
					Vector3(x1, 0, z1), Vector3(x1 - c_se, 0, z1), Vector3(x1, 0, z1 - c_se), y_top, uv_lip, uv_earth, uv_earth_deep, uv_stone_b, uv_bank)
			if c_sw > 0.0:
				_emit_corner_under_fill(st_grass, st_cliff, st_water, cx, cz, cx - 1, cz + 1, cx, cz + 1, cx - 1, cz,
					Vector3(x0, 0, z1), Vector3(x0, 0, z1 - c_sw), Vector3(x0 + c_sw, 0, z1), y_top, uv_lip, uv_earth, uv_earth_deep, uv_stone_b, uv_bank)

			# Straight cliff walls trimmed cleanly by corner chamfers
			if drop_n:
				var ny := IsleTileMapScript.tier_y(tile_map.get_height(cx, cz - 1))
				_emit_cliff_span(st_cliff, Vector3(x0 + c_nw, 0, z0), Vector3(x1 - c_ne, 0, z0), y_top, ny, Vector3(0, 0, -1), uv_lip, uv_earth, uv_earth_deep)
			if drop_s:
				var sy := IsleTileMapScript.tier_y(tile_map.get_height(cx, cz + 1))
				_emit_cliff_span(st_cliff, Vector3(x1 - c_se, 0, z1), Vector3(x0 + c_sw, 0, z1), y_top, sy, Vector3(0, 0, 1), uv_lip, uv_earth, uv_earth_deep)
			if drop_w:
				var wy := IsleTileMapScript.tier_y(tile_map.get_height(cx - 1, cz))
				_emit_cliff_span(st_cliff, Vector3(x0, 0, z1 - c_sw), Vector3(x0, 0, z0 + c_nw), y_top, wy, Vector3(-1, 0, 0), uv_lip, uv_earth, uv_earth_deep)
			if drop_e:
				var ey := IsleTileMapScript.tier_y(tile_map.get_height(cx + 1, cz))
				_emit_cliff_span(st_cliff, Vector3(x1, 0, z0 + c_ne), Vector3(x1, 0, z1 - c_se), y_top, ey, Vector3(1, 0, 0), uv_lip, uv_earth, uv_earth_deep)

	(cd["grass_mi"] as MeshInstance3D).mesh = st_grass.commit()
	(cd["cliff_mi"] as MeshInstance3D).mesh = st_cliff.commit()
	(cd["water_mi"] as MeshInstance3D).mesh = st_water.commit()
	var m_mi_c: MeshInstance3D = cd.get("mist_mi", null) as MeshInstance3D
	if m_mi_c != null:
		m_mi_c.mesh = st_mist.commit()

	last_acre_rebuild_ms = float(Time.get_ticks_usec() - t0_us) / 1000.0
	return last_acre_rebuild_ms


func _build_row_colliders(lb: StaticBody3D, wb: StaticBody3D, cb: StaticBody3D, x0_i: int, x1_i: int, cz: int) -> void:
	var cs := IsleTileMapScript.TILE_SIZE_M
	var zc := IsleTileMapScript.ORIGIN_Z + (float(cz) + 0.5) * cs
	var cx := x0_i
	while cx < x1_i:
		var is_w := tile_map.is_water_cell(cx, cz) and not tile_map.is_bridge_cell(cx, cz)
		var lv := tile_map.get_height(cx, cz)
		var ramp := tile_map.get_ramp_at(cx, cz)
		if not ramp.is_empty():
			# Individual sloped box for ramp
			var sh := CollisionShape3D.new()
			var bx := BoxShape3D.new()
			bx.size = Vector3(cs, 0.30, cs * 1.15)
			sh.shape = bx
			var xc := IsleTileMapScript.ORIGIN_X + (float(cx) + 0.5) * cs
			var mid_y := IsleTileMapScript.tier_y(lv) + IsleTileMapScript.LAYER_HEIGHT_M * 0.5 - 0.14
			sh.position = Vector3(xc, mid_y, zc)
			var slope_rad := atan2(IsleTileMapScript.LAYER_HEIGHT_M, cs)
			match String(ramp.get("dir", "north")):
				"north": sh.rotation = Vector3(slope_rad, 0.0, 0.0)
				"south": sh.rotation = Vector3(-slope_rad, 0.0, 0.0)
				"east": sh.rotation = Vector3(0.0, 0.0, slope_rad)
				"west": sh.rotation = Vector3(0.0, 0.0, -slope_rad)
			lb.add_child(sh)
			cx += 1
			continue

		var run_end := cx + 1
		while run_end < x1_i:
			if not tile_map.get_ramp_at(run_end, cz).is_empty():
				break
			var rw := tile_map.is_water_cell(run_end, cz) and not tile_map.is_bridge_cell(run_end, cz)
			if rw != is_w or tile_map.get_height(run_end, cz) != lv:
				break
			run_end += 1

		var run_w := float(run_end - cx) * cs
		var run_xc := IsleTileMapScript.ORIGIN_X + (float(cx) + float(run_end - cx) * 0.5) * cs
		var top_y := (IsleTileMapScript.tier_y(lv) - WATER_DROP) if is_w else IsleTileMapScript.tier_y(lv)
		var thickness := 0.32
		var sh2 := CollisionShape3D.new()
		var bx2 := BoxShape3D.new()
		bx2.size = Vector3(run_w, thickness, cs)
		sh2.shape = bx2
		sh2.position = Vector3(run_xc, top_y - thickness * 0.5, zc)
		if is_w:
			wb.add_child(sh2)
		else:
			lb.add_child(sh2)
			if lv >= 2:
				var csh := CollisionShape3D.new()
				var cbx := BoxShape3D.new()
				cbx.size = Vector3(run_w, IsleTileMapScript.LAYER_HEIGHT_M, cs)
				csh.shape = cbx
				csh.position = Vector3(run_xc, top_y - IsleTileMapScript.LAYER_HEIGHT_M * 0.5 - 0.04, zc)
				cb.add_child(csh)
		cx = run_end


func _ramp_uv(name_s: String) -> Vector2:
	if catalog != null:
		return catalog.get_ramp_uv(name_s)
	return Vector2(0.5, 0.5)


func _tile_surface_color(g: int, path_k: int) -> Color:
	if g == IsleTileMapScript.Ground.BEACH:
		return Color(0.95, 0.88, 0.68, 1.0)
	if g == IsleTileMapScript.Ground.ROCK_SHORE:
		return Color(0.60, 0.60, 0.62, 1.0)
	if g == IsleTileMapScript.Ground.PLAZA:
		return Color(0.84, 0.62, 0.49, 1.0)
	if g == IsleTileMapScript.Ground.AIRPORT_DOCK:
		return Color(0.76, 0.59, 0.44, 1.0)
	match path_k:
		IsleTileMapScript.PathKind.DIRT: return Color(0.82, 0.72, 0.55, 1.0)
		IsleTileMapScript.PathKind.DARK_DIRT: return Color(0.64, 0.52, 0.39, 1.0)
		IsleTileMapScript.PathKind.SAND: return Color(0.94, 0.87, 0.68, 1.0)
		IsleTileMapScript.PathKind.STONE: return Color(0.76, 0.76, 0.74, 1.0)
		IsleTileMapScript.PathKind.BRICK: return Color(0.78, 0.49, 0.42, 1.0)
		IsleTileMapScript.PathKind.TERRACOTTA: return Color(0.88, 0.66, 0.47, 1.0)
		IsleTileMapScript.PathKind.WOOD: return Color(0.74, 0.57, 0.41, 1.0)
	return Color(1.0, 1.0, 1.0, 1.0)


func _emit_chamfered_grass_poly(st: SurfaceTool, x0: float, x1: float, z0: float, z1: float, y: float, c_nw: float, c_ne: float, c_se: float, c_sw: float, col: Color) -> void:
	if c_nw <= 0.0 and c_ne <= 0.0 and c_se <= 0.0 and c_sw <= 0.0:
		_emit_grass_quad(st, x0, x1, z0, z1, y, col)
		return
	var pts: Array[Vector3] = [
		Vector3(x0 + c_nw, y, z0),
		Vector3(x1 - c_ne, y, z0),
		Vector3(x1, y, z0 + c_ne),
		Vector3(x1, y, z1 - c_se),
		Vector3(x1 - c_se, y, z1),
		Vector3(x0 + c_sw, y, z1),
		Vector3(x0, y, z1 - c_sw),
		Vector3(x0, y, z0 + c_nw),
	]
	var center := Vector3((x0 + x1) * 0.5, y, (z0 + z1) * 0.5)
	st.set_color(col)
	st.set_normal(Vector3.UP)
	for i in range(pts.size()):
		var a := pts[i]
		var b := pts[(i + 1) % pts.size()]
		if a.distance_squared_to(b) > 0.0001:
			st.set_uv(Vector2(center.x, center.z)); st.add_vertex(center)
			st.set_uv(Vector2(a.x, a.z)); st.add_vertex(a)
			st.set_uv(Vector2(b.x, b.z)); st.add_vertex(b)


func _emit_corner_under_fill(st_grass: SurfaceTool, st_cliff: SurfaceTool, st_water: SurfaceTool, cx: int, cz: int, _dx: int, _dz: int, na_x: int, na_z: int, nb_x: int, nb_z: int, p_corner: Vector3, p_a: Vector3, p_b: Vector3, y_top: float, uv_lip: Vector2, uv_earth: Vector2, uv_deep: Vector2, uv_bed: Vector2, uv_bank: Vector2 = Vector2(-1.0, -1.0)) -> void:
	var lv := tile_map.get_height(cx, cz)
	var is_wat := tile_map.is_water_cell(na_x, na_z) or tile_map.is_water_cell(nb_x, nb_z)
	var low_lv := mini(tile_map.get_height(na_x, na_z), tile_map.get_height(nb_x, nb_z))
	var out_n := Vector3(p_corner.x - (p_a.x + p_b.x) * 0.5, 0.0, p_corner.z - (p_a.z + p_b.z) * 0.5).normalized()
	if is_wat:
		var wy := IsleTileMapScript.tier_y(mini(lv, low_lv)) - WATER_DROP
		var by := IsleTileMapScript.tier_y(mini(lv, low_lv)) - RIVERBED_DROP
		# Water surface triangle filling beveled peninsula corner
		st_water.set_color(Color(0.0, 0.65, 0.0, 1.0))
		st_water.set_normal(Vector3.UP)
		st_water.set_uv(Vector2(0, 0)); st_water.add_vertex(Vector3(p_corner.x, wy, p_corner.z))
		st_water.set_uv(Vector2(1, 0)); st_water.add_vertex(Vector3(p_a.x, wy, p_a.z))
		st_water.set_uv(Vector2(0, 1)); st_water.add_vertex(Vector3(p_b.x, wy, p_b.z))
		# Diagonal bank wall: flush earthen/stone rim for same-level water, full cliff wall only when higher tier drops into water
		if low_lv < lv:
			_emit_cliff_span(st_cliff, p_a, p_b, y_top, by, out_n, uv_lip, uv_earth, uv_deep)
		else:
			_emit_bank_span(st_cliff, p_a, p_b, y_top, by, out_n, uv_bank if uv_bank.x >= 0.0 else uv_earth)
		# Bed triangle
		st_cliff.set_color(Color.WHITE)
		st_cliff.set_normal(Vector3.UP)
		st_cliff.set_uv(uv_bed); st_cliff.add_vertex(Vector3(p_corner.x, by, p_corner.z))
		st_cliff.set_uv(uv_bed); st_cliff.add_vertex(Vector3(p_a.x, by, p_a.z))
		st_cliff.set_uv(uv_bed); st_cliff.add_vertex(Vector3(p_b.x, by, p_b.z))
	elif low_lv < lv:
		var ly := IsleTileMapScript.tier_y(low_lv)
		var lcol := _tile_surface_color(tile_map.get_ground(na_x, na_z), tile_map.get_path(na_x, na_z))
		st_grass.set_color(lcol)
		st_grass.set_normal(Vector3.UP)
		st_grass.set_uv(Vector2(p_corner.x, p_corner.z)); st_grass.add_vertex(Vector3(p_corner.x, ly, p_corner.z))
		st_grass.set_uv(Vector2(p_a.x, p_a.z)); st_grass.add_vertex(Vector3(p_a.x, ly, p_a.z))
		st_grass.set_uv(Vector2(p_b.x, p_b.z)); st_grass.add_vertex(Vector3(p_b.x, ly, p_b.z))
		_emit_cliff_span(st_cliff, p_a, p_b, y_top, ly, out_n, uv_lip, uv_earth, uv_deep)


func _is_coastal_sand_cell(cx: int, cz: int) -> bool:
	if not tile_map.in_bounds(cx, cz):
		return false
	if tile_map.get_height(cx, cz) != 0:
		return false
	if tile_map.get_ground(cx, cz) != IsleTileMapScript.Ground.BEACH:
		return false
	if not tile_map.get_ramp_at(cx, cz).is_empty() or tile_map.is_bridge_cell(cx, cz):
		return false
	return true


func _corner_sea_weight(gx: int, gz: int) -> float:
	var sea_cnt := 0
	for dz in [-1, 0]:
		for dx in [-1, 0]:
			var tx: int = gx + int(dx)
			var tz: int = gz + int(dz)
			if not tile_map.in_bounds(tx, tz):
				sea_cnt += 1
				continue
			if tile_map.get_height(tx, tz) >= 1:
				return 0.0
			var tg := tile_map.get_ground(tx, tz)
			if tg == IsleTileMapScript.Ground.PLAZA:
				return 0.0
			if not tile_map.get_ramp_at(tx, tz).is_empty() or tile_map.is_bridge_cell(tx, tz):
				return 0.0
			if tile_map.is_water_cell(tx, tz):
				sea_cnt += 1
	if sea_cnt > 0:
		return 0.54 + 0.46 * (float(sea_cnt) / 4.0)
	for dz2 in range(-2, 2):
		for dx2 in range(-2, 2):
			var tx2: int = gx + int(dx2)
			var tz2: int = gz + int(dz2)
			if not tile_map.in_bounds(tx2, tz2) or (tile_map.get_height(tx2, tz2) == 0 and tile_map.is_water_cell(tx2, tz2)):
				return 0.18
	return 0.0


func _beach_foreshore_y(wx: float, wz: float, y_top: float, sea_w: float) -> float:
	if sea_w <= 0.001:
		return y_top
	var wave := sin(wx * 0.46 + wz * 0.34) * 0.088 + sin(wx * 1.16 - wz * 0.86 + 1.7) * 0.048
	var drop := pow(clampf(sea_w / 0.77, 0.0, 1.55), 1.36) * 0.242
	return y_top - drop + wave * clampf(sea_w * 1.65, 0.0, 1.0)


func _emit_sloped_beach_foreshore(st: SurfaceTool, x0: float, x1: float, z0: float, z1: float, y_top: float, w00: float, w10: float, w01: float, w11: float, col: Color) -> void:
	const SUB: int = 4
	st.set_color(col)
	for iz in range(SUB):
		var v0 := float(iz) / float(SUB)
		var v1 := float(iz + 1) / float(SUB)
		var za := lerpf(z0, z1, v0)
		var zb := lerpf(z0, z1, v1)
		for ix in range(SUB):
			var u0 := float(ix) / float(SUB)
			var u1 := float(ix + 1) / float(SUB)
			var xa := lerpf(x0, x1, u0)
			var xb := lerpf(x0, x1, u1)
			var sw00 := lerpf(lerpf(w00, w10, u0), lerpf(w01, w11, u0), v0)
			var sw10 := lerpf(lerpf(w00, w10, u1), lerpf(w01, w11, u1), v0)
			var sw11 := lerpf(lerpf(w00, w10, u1), lerpf(w01, w11, u1), v1)
			var sw01 := lerpf(lerpf(w00, w10, u0), lerpf(w01, w11, u0), v1)
			var p00 := Vector3(xa, _beach_foreshore_y(xa, za, y_top, sw00), za)
			var p10 := Vector3(xb, _beach_foreshore_y(xb, za, y_top, sw10), za)
			var p11 := Vector3(xb, _beach_foreshore_y(xb, zb, y_top, sw11), zb)
			var p01 := Vector3(xa, _beach_foreshore_y(xa, zb, y_top, sw01), zb)
			var n_a := (p11 - p00).cross(p10 - p00).normalized()
			if n_a.y < 0.0:
				n_a = -n_a
			if n_a.length_squared() < 0.1:
				n_a = Vector3.UP
			st.set_normal(n_a)
			st.set_uv(Vector2(p00.x, p00.z)); st.add_vertex(p00)
			st.set_uv(Vector2(p10.x, p10.z)); st.add_vertex(p10)
			st.set_uv(Vector2(p11.x, p11.z)); st.add_vertex(p11)
			st.set_uv(Vector2(p00.x, p00.z)); st.add_vertex(p00)
			st.set_uv(Vector2(p11.x, p11.z)); st.add_vertex(p11)
			st.set_uv(Vector2(p01.x, p01.z)); st.add_vertex(p01)


func _emit_submerged_sand_skirt(st_grass: SurfaceTool, pa: Vector3, pb: Vector3, into_water_dir: Vector3, y_top: float, by: float, wa: float, wb: float) -> void:
	const SUB: int = 4
	var beach_col := _tile_surface_color(IsleTileMapScript.Ground.BEACH, IsleTileMapScript.PathKind.NONE)
	st_grass.set_color(beach_col)
	var reach := 1.35
	for i in range(SUB):
		var t0 := float(i) / float(SUB)
		var t1 := float(i + 1) / float(SUB)
		var ea := pa.lerp(pb, t0)
		var eb := pa.lerp(pb, t1)
		var sw_a := lerpf(wa, wb, t0)
		var sw_b := lerpf(wa, wb, t1)
		var top_a := Vector3(ea.x, _beach_foreshore_y(ea.x, ea.z, y_top, sw_a), ea.z)
		var top_b := Vector3(eb.x, _beach_foreshore_y(eb.x, eb.z, y_top, sw_b), eb.z)
		var bot_a := Vector3(ea.x + into_water_dir.x * reach, by + 0.01, ea.z + into_water_dir.z * reach)
		var bot_b := Vector3(eb.x + into_water_dir.x * reach, by + 0.01, eb.z + into_water_dir.z * reach)
		var nrm := (Vector3.UP * 0.88 + into_water_dir * 0.25).normalized()
		st_grass.set_normal(nrm)
		# Winding checked for both directions: emit double-sided or check cross product so UP-facing!
		var tri_n := (top_b - top_a).cross(bot_b - top_a)
		if tri_n.y >= 0.0:
			st_grass.set_uv(Vector2(top_a.x, top_a.z)); st_grass.add_vertex(top_a)
			st_grass.set_uv(Vector2(top_b.x, top_b.z)); st_grass.add_vertex(top_b)
			st_grass.set_uv(Vector2(bot_b.x, bot_b.z)); st_grass.add_vertex(bot_b)
			st_grass.set_uv(Vector2(top_a.x, top_a.z)); st_grass.add_vertex(top_a)
			st_grass.set_uv(Vector2(bot_b.x, bot_b.z)); st_grass.add_vertex(bot_b)
			st_grass.set_uv(Vector2(bot_a.x, bot_a.z)); st_grass.add_vertex(bot_a)
		else:
			st_grass.set_uv(Vector2(top_a.x, top_a.z)); st_grass.add_vertex(top_a)
			st_grass.set_uv(Vector2(bot_b.x, bot_b.z)); st_grass.add_vertex(bot_b)
			st_grass.set_uv(Vector2(top_b.x, top_b.z)); st_grass.add_vertex(top_b)
			st_grass.set_uv(Vector2(top_a.x, top_a.z)); st_grass.add_vertex(top_a)
			st_grass.set_uv(Vector2(bot_a.x, bot_a.z)); st_grass.add_vertex(bot_a)
			st_grass.set_uv(Vector2(bot_b.x, bot_b.z)); st_grass.add_vertex(bot_b)


func _cliff_contour_offset(wx: float, wz: float) -> float:
	var w := 0.5 + 0.34 * sin(wx * 0.62 + wz * 0.54) + 0.16 * sin(wx * 1.65 - wz * 1.28 + 1.3)
	return 0.04 + 0.36 * clampf(w, 0.0, 1.0)


func _emit_cliff_crest_grass_skirt(st_grass: SurfaceTool, pa: Vector3, pb: Vector3, y_top: float, out_n: Vector3, col: Color) -> void:
	## Extends meadow_grass.gdshader itself out onto the scalloped organic cliff contour so there is ZERO straight grid seam!
	var span := Vector2(pb.x - pa.x, pb.z - pa.z).length()
	if span < 0.05:
		return
	var fwd := Vector3(out_n.x, 0.0, out_n.z).normalized()
	var segs := maxi(1, mini(4, int(ceil(span / 0.52))))
	st_grass.set_color(col)
	st_grass.set_normal(Vector3.UP)
	for si in range(segs):
		var t0 := float(si) / float(segs)
		var t1 := float(si + 1) / float(segs)
		var a := pa.lerp(pb, t0)
		var b := pa.lerp(pb, t1)
		var o0 := _cliff_contour_offset(a.x, a.z) + LIP_OVERHANG * 0.42
		var o1 := _cliff_contour_offset(b.x, b.z) + LIP_OVERHANG * 0.42
		var ia := Vector3(a.x - fwd.x * 0.03, y_top + 0.002, a.z - fwd.z * 0.03)
		var ib := Vector3(b.x - fwd.x * 0.03, y_top + 0.002, b.z - fwd.z * 0.03)
		var oa := Vector3(a.x + fwd.x * o0, y_top + 0.002, a.z + fwd.z * o0)
		var ob := Vector3(b.x + fwd.x * o1, y_top + 0.002, b.z + fwd.z * o1)
		var tri_n := (ib - ia).cross(ob - ia)
		if tri_n.y >= 0.0:
			st_grass.set_uv(Vector2(ia.x, ia.z)); st_grass.add_vertex(ia)
			st_grass.set_uv(Vector2(ib.x, ib.z)); st_grass.add_vertex(ib)
			st_grass.set_uv(Vector2(ob.x, ob.z)); st_grass.add_vertex(ob)
			st_grass.set_uv(Vector2(ia.x, ia.z)); st_grass.add_vertex(ia)
			st_grass.set_uv(Vector2(ob.x, ob.z)); st_grass.add_vertex(ob)
			st_grass.set_uv(Vector2(oa.x, oa.z)); st_grass.add_vertex(oa)
		else:
			st_grass.set_uv(Vector2(ia.x, ia.z)); st_grass.add_vertex(ia)
			st_grass.set_uv(Vector2(ob.x, ob.z)); st_grass.add_vertex(ob)
			st_grass.set_uv(Vector2(ib.x, ib.z)); st_grass.add_vertex(ib)
			st_grass.set_uv(Vector2(ia.x, ia.z)); st_grass.add_vertex(ia)
			st_grass.set_uv(Vector2(oa.x, oa.z)); st_grass.add_vertex(oa)
			st_grass.set_uv(Vector2(ob.x, ob.z)); st_grass.add_vertex(ob)


func _emit_bank_span(st: SurfaceTool, pa: Vector3, pb: Vector3, y_top: float, y_bot: float, out_n: Vector3, uv_earth: Vector2) -> void:
	var span := Vector2(pb.x - pa.x, pb.z - pa.z).length()
	if span < 0.04:
		return
	var top_y := y_top - 0.015
	var h := maxf(0.12, top_y - y_bot)
	var fwd := Vector3(out_n.x, 0.0, out_n.z).normalized()
	var segs := maxi(1, mini(3, int(ceil(span / 0.70))))
	for si in range(segs):
		var a := pa.lerp(pb, float(si) / float(segs))
		var b := pa.lerp(pb, float(si + 1) / float(segs))
		var seg_len := Vector2(b.x - a.x, b.z - a.z).length()
		var mid := (a + b) * 0.5
		var off := (sin(mid.x * 1.15 + mid.z * 0.95) * 0.045)
		_emit_oriented_box(st, Vector3(mid.x, y_bot + h * 0.5, mid.z) + fwd * (-0.03 + off), fwd, Vector3(seg_len + 0.04, h, 0.12), uv_earth)


func _emit_cliff_span(st: SurfaceTool, pa: Vector3, pb: Vector3, y_top: float, y_bot: float, out_n: Vector3, uv_lip: Vector2, uv_earth: Vector2, uv_deep: Vector2) -> void:
	var span := Vector2(pb.x - pa.x, pb.z - pa.z).length()
	if span < 0.05:
		return
	var h := maxf(0.18, y_top - y_bot)
	var fwd := Vector3(out_n.x, 0.0, out_n.z).normalized()
	var uv_wall := uv_earth if h < 1.8 else uv_deep
	var segs := maxi(1, mini(4, int(ceil(span / 0.52))))
	for si in range(segs):
		var t0 := float(si) / float(segs)
		var t1 := float(si + 1) / float(segs)
		var a := pa.lerp(pb, t0)
		var b := pa.lerp(pb, t1)
		var o0 := _cliff_contour_offset(a.x, a.z)
		var o1 := _cliff_contour_offset(b.x, b.z)
		var om := (o0 + o1) * 0.5
		var seg_vec := Vector3(b.x - a.x, 0.0, b.z - a.z) + fwd * (o1 - o0)
		var seg_len := seg_vec.length()
		if seg_len < 0.02:
			continue
		var seg_fwd := seg_vec.normalized().cross(Vector3.UP).normalized()
		if seg_fwd.dot(fwd) < 0.0:
			seg_fwd = -seg_fwd
		var mid := (a + b) * 0.5
		var wall_d := 0.16 + om
		_emit_oriented_box(st, Vector3(mid.x, y_bot + h * 0.5, mid.z) + fwd * (om * 0.5 - 0.06), seg_fwd, Vector3(seg_len + 0.05, h, wall_d), uv_wall)
		var lip_d := 0.22 + LIP_OVERHANG + om
		var lip_h := LIP_THICK * (0.94 + 0.12 * sin(mid.x * 1.4 + mid.z * 1.1))
		_emit_oriented_box(st, Vector3(mid.x, y_top - lip_h * 0.52 - 0.008, mid.z) + fwd * ((om + LIP_OVERHANG * 0.45) * 0.5 - 0.05), seg_fwd, Vector3(seg_len + 0.07, lip_h, lip_d), uv_lip)


func _emit_oriented_box(st: SurfaceTool, center: Vector3, fwd_ax: Vector3, sz: Vector3, uv: Vector2) -> void:
	# Strictly right-handed basis (right_ax = UP x fwd_ax) so all faces have CW front winding!
	var f_n := Vector3(fwd_ax.x, 0.0, fwd_ax.z).normalized()
	var r_n := Vector3.UP.cross(f_n).normalized()
	var rx := r_n * (sz.x * 0.5)
	var uy := Vector3.UP * (sz.y * 0.5)
	var fz := f_n * (sz.z * 0.5)
	var v000 := center - rx - uy - fz; var v100 := center + rx - uy - fz
	var v110 := center + rx + uy - fz; var v010 := center - rx + uy - fz
	var v001 := center - rx - uy + fz; var v101 := center + rx - uy + fz
	var v111 := center + rx + uy + fz; var v011 := center - rx + uy + fz
	_q(st, v010, v110, v111, v011, Vector3.UP, uv)
	_q(st, v011, v111, v101, v001, f_n, uv)
	_q(st, v110, v010, v000, v100, -f_n, uv)
	_q(st, v111, v110, v100, v101, r_n, uv)
	_q(st, v010, v011, v001, v000, -r_n, uv)


func _emit_grass_quad(st: SurfaceTool, x0: float, x1: float, z0: float, z1: float, y: float, col: Color) -> void:
	st.set_color(col)
	st.set_normal(Vector3.UP)
	st.set_uv(Vector2(x0, z0))
	st.add_vertex(Vector3(x0, y, z0))
	st.set_uv(Vector2(x1, z0))
	st.add_vertex(Vector3(x1, y, z0))
	st.set_uv(Vector2(x1, z1))
	st.add_vertex(Vector3(x1, y, z1))

	st.set_uv(Vector2(x0, z0))
	st.add_vertex(Vector3(x0, y, z0))
	st.set_uv(Vector2(x1, z1))
	st.add_vertex(Vector3(x1, y, z1))
	st.set_uv(Vector2(x0, z1))
	st.add_vertex(Vector3(x0, y, z1))


func _emit_water_cell(st_grass: SurfaceTool, st_cliff: SurfaceTool, st_water: SurfaceTool, st_mist: SurfaceTool, cx: int, cz: int, lv: int, g: int, x0: float, x1: float, z0: float, z1: float, y_top: float, uv_earth: Vector2, uv_earth_deep: Vector2, uv_stone_a: Vector2, uv_bed: Vector2) -> void:
	var wy := y_top - WATER_DROP
	var by := y_top - RIVERBED_DROP
	# Flush seabed/riverbed top quad (avoids outer box side-wall concrete bar along map borders!)
	_q(st_cliff, Vector3(x0, by, z0), Vector3(x1, by, z0), Vector3(x1, by, z1), Vector3(x0, by, z1), Vector3.UP, uv_bed)

	# Soft 45-degree grassy inner fillets where 2 orthogonal neighbors are same-level non-beach dry land
	var sand_n := _is_coastal_sand_cell(cx, cz - 1)
	var sand_e := _is_coastal_sand_cell(cx + 1, cz)
	var sand_s := _is_coastal_sand_cell(cx, cz + 1)
	var sand_w := _is_coastal_sand_cell(cx - 1, cz)
	var dry_n := (not sand_n and tile_map.get_height(cx, cz - 1) == lv and not tile_map.is_water_cell(cx, cz - 1) and tile_map.get_ramp_at(cx, cz - 1).is_empty())
	var dry_e := (not sand_e and tile_map.get_height(cx + 1, cz) == lv and not tile_map.is_water_cell(cx + 1, cz) and tile_map.get_ramp_at(cx + 1, cz).is_empty())
	var dry_s := (not sand_s and tile_map.get_height(cx, cz + 1) == lv and not tile_map.is_water_cell(cx, cz + 1) and tile_map.get_ramp_at(cx, cz + 1).is_empty())
	var dry_w := (not sand_w and tile_map.get_height(cx - 1, cz) == lv and not tile_map.is_water_cell(cx - 1, cz) and tile_map.get_ramp_at(cx - 1, cz).is_empty())
	var cut_nw := WATER_CORNER_CUT if (dry_n and dry_w) else 0.0
	var cut_ne := WATER_CORNER_CUT if (dry_n and dry_e) else 0.0
	var cut_se := WATER_CORNER_CUT if (dry_s and dry_e) else 0.0
	var cut_sw := WATER_CORNER_CUT if (dry_s and dry_w) else 0.0
	var fillet_col := Color(1.0, 1.0, 1.0, 1.0)
	if cut_nw > 0.0:
		st_grass.set_color(fillet_col); st_grass.set_normal(Vector3.UP)
		st_grass.set_uv(Vector2(x0, z0)); st_grass.add_vertex(Vector3(x0, y_top, z0))
		st_grass.set_uv(Vector2(x0 + cut_nw, z0)); st_grass.add_vertex(Vector3(x0 + cut_nw, y_top, z0))
		st_grass.set_uv(Vector2(x0, z0 + cut_nw)); st_grass.add_vertex(Vector3(x0, y_top, z0 + cut_nw))
		_emit_bank_span(st_cliff, Vector3(x0, 0, z0 + cut_nw), Vector3(x0 + cut_nw, 0, z0), y_top, by, Vector3(0.7071, 0, 0.7071), uv_earth)
	if cut_ne > 0.0:
		st_grass.set_color(fillet_col); st_grass.set_normal(Vector3.UP)
		st_grass.set_uv(Vector2(x1, z0)); st_grass.add_vertex(Vector3(x1, y_top, z0))
		st_grass.set_uv(Vector2(x1, z0 + cut_ne)); st_grass.add_vertex(Vector3(x1, y_top, z0 + cut_ne))
		st_grass.set_uv(Vector2(x1 - cut_ne, z0)); st_grass.add_vertex(Vector3(x1 - cut_ne, y_top, z0))
		_emit_bank_span(st_cliff, Vector3(x1 - cut_ne, 0, z0), Vector3(x1, 0, z0 + cut_ne), y_top, by, Vector3(-0.7071, 0, 0.7071), uv_earth)
	if cut_se > 0.0:
		st_grass.set_color(fillet_col); st_grass.set_normal(Vector3.UP)
		st_grass.set_uv(Vector2(x1, z1)); st_grass.add_vertex(Vector3(x1, y_top, z1))
		st_grass.set_uv(Vector2(x1 - cut_se, z1)); st_grass.add_vertex(Vector3(x1 - cut_se, y_top, z1))
		st_grass.set_uv(Vector2(x1, z1 - cut_se)); st_grass.add_vertex(Vector3(x1, y_top, z1 - cut_se))
		_emit_bank_span(st_cliff, Vector3(x1, 0, z1 - cut_se), Vector3(x1 - cut_se, 0, z1), y_top, by, Vector3(-0.7071, 0, -0.7071), uv_earth)
	if cut_sw > 0.0:
		st_grass.set_color(fillet_col); st_grass.set_normal(Vector3.UP)
		st_grass.set_uv(Vector2(x0, z1)); st_grass.add_vertex(Vector3(x0, y_top, z1))
		st_grass.set_uv(Vector2(x0, z1 - cut_sw)); st_grass.add_vertex(Vector3(x0, y_top, z1 - cut_sw))
		st_grass.set_uv(Vector2(x0 + cut_sw, z1)); st_grass.add_vertex(Vector3(x0 + cut_sw, y_top, z1))
		_emit_bank_span(st_cliff, Vector3(x0 + cut_sw, 0, z1), Vector3(x0, 0, z1 - cut_sw), y_top, by, Vector3(0.7071, 0, -0.7071), uv_earth)

	# Submerged sloped sandy foreshore skirts (welded seamlessly to sloped BEACH tiles — ZERO vertical walls!)
	if sand_n:
		_emit_submerged_sand_skirt(st_grass, Vector3(x0, 0, z0), Vector3(x1, 0, z0), Vector3(0, 0, 1), y_top, by, _corner_sea_weight(cx, cz), _corner_sea_weight(cx + 1, cz))
	if sand_s:
		_emit_submerged_sand_skirt(st_grass, Vector3(x1, 0, z1), Vector3(x0, 0, z1), Vector3(0, 0, -1), y_top, by, _corner_sea_weight(cx + 1, cz + 1), _corner_sea_weight(cx, cz + 1))
	if sand_w:
		_emit_submerged_sand_skirt(st_grass, Vector3(x0, 0, z1), Vector3(x0, 0, z0), Vector3(1, 0, 0), y_top, by, _corner_sea_weight(cx, cz + 1), _corner_sea_weight(cx, cz))
	if sand_e:
		_emit_submerged_sand_skirt(st_grass, Vector3(x1, 0, z0), Vector3(x1, 0, z1), Vector3(-1, 0, 0), y_top, by, _corner_sea_weight(cx + 1, cz), _corner_sea_weight(cx + 1, cz + 1))

	# Water surface quad (extends 1.05m inward across sloped sandy beaches so surf waves lap naturally up the curved wet sand!)
	var shore_f := 0.25 if g == IsleTileMapScript.Ground.SEA else 0.55
	var col_w := Color(0.0, shore_f, 0.0, 1.0)
	var wx0 := x0 - (1.42 if sand_w else 0.0)
	var wx1 := x1 + (1.42 if sand_e else 0.0)
	var wz0 := z0 - (1.42 if sand_n else 0.0)
	var wz1 := z1 + (1.42 if sand_s else 0.0)
	if sand_n and sand_w and _is_coastal_sand_cell(cx - 1, cz - 1):
		pass
	st_water.set_color(col_w)
	st_water.set_normal(Vector3.UP)
	st_water.set_uv(Vector2(0, 0)); st_water.add_vertex(Vector3(wx0, wy, wz0))
	st_water.set_uv(Vector2(1, 0)); st_water.add_vertex(Vector3(wx1, wy, wz0))
	st_water.set_uv(Vector2(1, 1)); st_water.add_vertex(Vector3(wx1, wy, wz1))
	st_water.set_uv(Vector2(0, 0)); st_water.add_vertex(Vector3(wx0, wy, wz0))
	st_water.set_uv(Vector2(1, 1)); st_water.add_vertex(Vector3(wx1, wy, wz1))
	st_water.set_uv(Vector2(0, 1)); st_water.add_vertex(Vector3(wx0, wy, wz1))

	# M7 4-Direction Sculpted Waterfall Curtain + Plunge Foam Apron + Dual-Crossed Mist Quads!
	for nb in [[0, 1, Vector3(0, 0, 1)], [1, 0, Vector3(1, 0, 0)], [-1, 0, Vector3(-1, 0, 0)], [0, -1, Vector3(0, 0, -1)]]:
		var ndx := int(nb[0])
		var ndz := int(nb[1])
		var nlv := tile_map.get_height(cx + ndx, cz + ndz)
		if nlv < lv:
			var ny := IsleTileMapScript.tier_y(nlv) - WATER_DROP
			var nrm: Vector3 = nb[2] as Vector3
			var right_ax := Vector3.UP.cross(nrm).normalized()
			var rx_i := int(round(right_ax.x))
			var rz_i := int(round(right_ax.z))
			var join_l := (tile_map.is_water_cell(cx - rx_i, cz - rz_i) and tile_map.get_height(cx - rx_i, cz - rz_i) == lv and tile_map.get_height(cx - rx_i + ndx, cz - rz_i + ndz) < lv)
			var join_r := (tile_map.is_water_cell(cx + rx_i, cz + rz_i) and tile_map.get_height(cx + rx_i, cz + rz_i) == lv and tile_map.get_height(cx + rx_i + ndx, cz + rz_i + ndz) < lv)
			_emit_waterfall_curtain(st_water, st_mist, Vector3((x0 + x1) * 0.5, 0.0, (z0 + z1) * 0.5), nrm, right_ax, (x1 - x0) * 0.5, wy, ny, join_l, join_r)
	# Cohesive earthen bank rim along straight dry edges, seamlessly trimmed by both inner fillets and adjacent land chamfers!
	if dry_n:
		var trim_l := maxf(cut_nw, CHAMFER_CUT if (not dry_w and tile_map.is_water_cell(cx - 1, cz - 1)) else 0.0)
		var trim_r := maxf(cut_ne, CHAMFER_CUT if (not dry_e and tile_map.is_water_cell(cx + 1, cz - 1)) else 0.0)
		_emit_bank_span(st_cliff, Vector3(x0 + trim_l, 0, z0), Vector3(x1 - trim_r, 0, z0), y_top, by, Vector3(0, 0, 1), uv_earth)
	if dry_s:
		var trim_l := maxf(cut_sw, CHAMFER_CUT if (not dry_w and tile_map.is_water_cell(cx - 1, cz + 1)) else 0.0)
		var trim_r := maxf(cut_se, CHAMFER_CUT if (not dry_e and tile_map.is_water_cell(cx + 1, cz + 1)) else 0.0)
		_emit_bank_span(st_cliff, Vector3(x1 - trim_r, 0, z1), Vector3(x0 + trim_l, 0, z1), y_top, by, Vector3(0, 0, -1), uv_earth)
	if dry_w:
		var trim_t := maxf(cut_nw, CHAMFER_CUT if (not dry_n and tile_map.is_water_cell(cx - 1, cz - 1)) else 0.0)
		var trim_b := maxf(cut_sw, CHAMFER_CUT if (not dry_s and tile_map.is_water_cell(cx - 1, cz + 1)) else 0.0)
		_emit_bank_span(st_cliff, Vector3(x0, 0, z1 - trim_b), Vector3(x0, 0, z0 + trim_t), y_top, by, Vector3(1, 0, 0), uv_earth)
	if dry_e:
		var trim_t := maxf(cut_ne, CHAMFER_CUT if (not dry_n and tile_map.is_water_cell(cx + 1, cz - 1)) else 0.0)
		var trim_b := maxf(cut_se, CHAMFER_CUT if (not dry_s and tile_map.is_water_cell(cx + 1, cz + 1)) else 0.0)
		_emit_bank_span(st_cliff, Vector3(x1, 0, z0 + trim_t), Vector3(x1, 0, z1 - trim_b), y_top, by, Vector3(-1, 0, 0), uv_earth)


func _emit_waterfall_curtain(
	st_water: SurfaceTool,
	st_mist: SurfaceTool,
	cell_mid: Vector3,
	nrm: Vector3,
	right_ax: Vector3,
	half_s: float,
	wy: float,
	ny: float,
	join_l: bool,
	join_r: bool
) -> void:
	## Carbon §1.2A: 3-segment curved waterfall lip clearing 0.10m cliff overhang + plunge foam apron + dual-crossed mist quads!
	var edge_c := cell_mid + nrm * half_s
	var span_l := half_s - (0.0 if join_l else 0.08)
	var span_r := half_s - (0.0 if join_r else 0.08)
	var join_code := (0.5 if join_l else 0.0) + (0.25 if join_r else 0.0)
	var wf_col := Color(1.0, 0.85, join_code, 1.0)
	var drop_h := maxf(0.35, wy - ny)
	var prof: Array[Vector3] = [
		Vector3(0.00, wy, 0.00),
		Vector3(0.09, wy - minf(0.08, drop_h * 0.14), 0.10),
		Vector3(0.15, wy - minf(0.26, drop_h * 0.30), 0.22),
		Vector3(0.16, ny - 0.02, 1.00),
	]
	st_water.set_color(wf_col)
	for si in range(prof.size() - 1):
		var a_p := prof[si]
		var b_p := prof[si + 1]
		var seg_n := (nrm + Vector3.UP * (0.35 if si == 0 else 0.0)).normalized()
		st_water.set_normal(seg_n)
		var tl := edge_c - right_ax * span_l + nrm * a_p.x + Vector3(0.0, a_p.y, 0.0)
		var tr := edge_c + right_ax * span_r + nrm * a_p.x + Vector3(0.0, a_p.y, 0.0)
		var br := edge_c + right_ax * span_r + nrm * b_p.x + Vector3(0.0, b_p.y, 0.0)
		var bl := edge_c - right_ax * span_l + nrm * b_p.x + Vector3(0.0, b_p.y, 0.0)
		st_water.set_uv(Vector2(0.0, a_p.z)); st_water.add_vertex(tl)
		st_water.set_uv(Vector2(1.0, a_p.z)); st_water.add_vertex(tr)
		st_water.set_uv(Vector2(1.0, b_p.z)); st_water.add_vertex(br)
		st_water.set_uv(Vector2(0.0, a_p.z)); st_water.add_vertex(tl)
		st_water.set_uv(Vector2(1.0, b_p.z)); st_water.add_vertex(br)
		st_water.set_uv(Vector2(0.0, b_p.z)); st_water.add_vertex(bl)

	# Plunge Pool Foam Apron (COLOR.r = 0.75 -> Voronoi bubble walls on plunge surface)
	var apron_y := ny + 0.016
	var al0 := edge_c - right_ax * span_l + nrm * 0.08 + Vector3(0.0, apron_y, 0.0)
	var ar0 := edge_c + right_ax * span_r + nrm * 0.08 + Vector3(0.0, apron_y, 0.0)
	var ar1 := edge_c + right_ax * span_r + nrm * 0.76 + Vector3(0.0, apron_y, 0.0)
	var al1 := edge_c - right_ax * span_l + nrm * 0.76 + Vector3(0.0, apron_y, 0.0)
	st_water.set_color(Color(0.75, 0.95, join_code, 1.0))
	st_water.set_normal(Vector3.UP)
	st_water.set_uv(Vector2(0.0, 0.78)); st_water.add_vertex(al0)
	st_water.set_uv(Vector2(1.0, 0.78)); st_water.add_vertex(ar0)
	st_water.set_uv(Vector2(1.0, 1.00)); st_water.add_vertex(ar1)
	st_water.set_uv(Vector2(0.0, 0.78)); st_water.add_vertex(al0)
	st_water.set_uv(Vector2(1.0, 1.00)); st_water.add_vertex(ar1)
	st_water.set_uv(Vector2(0.0, 1.00)); st_water.add_vertex(al1)

	# Dual-crossed rising pixel mist quads at waterfall base
	var mist_c := edge_c + nrm * 0.28 + Vector3(0.0, ny + 0.32, 0.0)
	var mw := (span_l + span_r) * 0.5
	var mh := 0.34
	st_mist.set_color(Color.WHITE)
	for pass_i in range(2):
		var tilt := -0.31 if pass_i == 0 else -0.59
		var yaw := 0.14 if pass_i == 0 else -0.14
		var q_r := (right_ax * cos(yaw) + nrm * sin(yaw)).normalized()
		var q_u := (Vector3.UP * cos(tilt) - nrm * sin(tilt)).normalized()
		var q_n := q_r.cross(q_u).normalized()
		var mtl := mist_c - q_r * mw + q_u * mh
		var mtr := mist_c + q_r * mw + q_u * mh
		var mbr := mist_c + q_r * mw - q_u * mh
		var mbl := mist_c - q_r * mw - q_u * mh
		st_mist.set_normal(q_n)
		st_mist.set_uv(Vector2(0.0, 0.0)); st_mist.add_vertex(mtl)
		st_mist.set_uv(Vector2(1.0, 0.0)); st_mist.add_vertex(mtr)
		st_mist.set_uv(Vector2(1.0, 1.0)); st_mist.add_vertex(mbr)
		st_mist.set_uv(Vector2(0.0, 0.0)); st_mist.add_vertex(mtl)
		st_mist.set_uv(Vector2(1.0, 1.0)); st_mist.add_vertex(mbr)
		st_mist.set_uv(Vector2(0.0, 1.0)); st_mist.add_vertex(mbl)


func _emit_cliff_face(st: SurfaceTool, mid_xz: Vector3, span: float, y_top: float, y_bot: float, nrm: Vector3, uv_lip: Vector2, uv_earth: Vector2, uv_deep: Vector2) -> void:
	var h := maxf(0.18, y_top - y_bot)
	var is_z := absf(nrm.z) > 0.5
	var sz_wall := Vector3(span, h, 0.14) if is_z else Vector3(0.14, h, span)
	var c_wall := Vector3(mid_xz.x, y_bot + h * 0.5, mid_xz.z) - nrm * 0.06
	_emit_box(st, c_wall, sz_wall, uv_earth if h < 1.8 else uv_deep)
	# Overhanging grass/snow lip
	var sz_lip := Vector3(span + 0.06, LIP_THICK, 0.18 + LIP_OVERHANG) if is_z else Vector3(0.18 + LIP_OVERHANG, LIP_THICK, span + 0.06)
	var c_lip := Vector3(mid_xz.x, y_top - LIP_THICK * 0.45, mid_xz.z) + nrm * (LIP_OVERHANG * 0.4)
	_emit_box(st, c_lip, sz_lip, uv_lip)


func _emit_ramp(st: SurfaceTool, x0: float, x1: float, z0: float, z1: float, y_base: float, rise: float, dir: String, style: String, is_winter: bool, uv_lip: Vector2, uv_earth: Vector2, uv_stone_a: Vector2, uv_stone_b: Vector2, emit_side_a: bool = true, emit_side_b: bool = true) -> void:
	## Carbon's 4 Palette-Material 3D Inclines w/ -0.14m cheek walls preventing oblique-camera side gaps!
	var uv_oak := _ramp_uv("wood_oak")
	var uv_cedar := _ramp_uv("wood_cedar")
	var uv_dark := _ramp_uv("wood_dark")
	var uv_brick := _ramp_uv("terracotta_pot")
	var uv_slate := _ramp_uv("stone_slate")
	var uv_iron := _ramp_uv("iron_dark")
	var uv_ochre := _ramp_uv("fabric_ochre")
	var uv_snow := _ramp_uv("wall_cream")
	var w := x1 - x0
	var d := z1 - z0
	var is_ns := (dir == "north" or dir == "south")
	var steps := 10 if style == "natural_ramp" else 8
	var y_sub := y_base - 0.14

	for i in range(steps):
		var frac := float(i + 1) / float(steps)
		var y_step_top := y_base + rise * frac
		var sh := y_step_top - y_sub
		var cx_s := (x0 + x1) * 0.5
		var cz_s := (z0 + z1) * 0.5
		var sx := w
		var sz := d / float(steps)
		match dir:
			"north":
				cz_s = z1 - (float(i) + 0.5) * sz
			"south":
				cz_s = z0 + (float(i) + 0.5) * sz
			"east":
				sx = w / float(steps)
				sz = d
				cx_s = x0 + (float(i) + 0.5) * sx
			"west":
				sx = w / float(steps)
				sz = d
				cx_s = x1 - (float(i) + 0.5) * sx

		var uv_body := uv_stone_a if (i % 2 == 0) else uv_stone_b
		var uv_tread := uv_stone_b if (i % 2 == 0) else uv_stone_a
		var uv_cheek := uv_stone_a
		if style == "natural_ramp":
			uv_body = uv_earth
			uv_tread = uv_snow if is_winter else uv_ochre
			uv_cheek = uv_lip
		elif style == "log_staircase":
			uv_body = uv_cedar
			uv_tread = uv_oak
			uv_cheek = uv_dark
		elif style == "brick_staircase":
			uv_body = uv_brick
			uv_tread = uv_stone_b
			uv_cheek = uv_brick

		_emit_box(st, Vector3(cx_s, y_sub + sh * 0.5, cz_s), Vector3(sx, sh, sz), uv_body)
		# Crisp 0.05m tread lip (overhangs slightly forward for unmistakable pixel-art step silhouette!)
		_emit_box(st, Vector3(cx_s, y_step_top - 0.025, cz_s), Vector3(sx * 0.86 if is_ns else sx, 0.05, sz if is_ns else sz * 0.86), uv_tread)

		# Side cheek walls / shoulders anchored down to y_base - 0.14m (outer edges only for wide 2-tile stairs!)
		var cheek_h := sh + (0.14 if style != "natural_ramp" else 0.06)
		var cheek_y := y_sub + cheek_h * 0.5
		var cheek_t := 0.22
		if is_ns:
			if emit_side_a:
				_emit_box(st, Vector3(x0 + cheek_t * 0.5, cheek_y, cz_s), Vector3(cheek_t, cheek_h, sz + 0.02), uv_cheek)
			if emit_side_b:
				_emit_box(st, Vector3(x1 - cheek_t * 0.5, cheek_y, cz_s), Vector3(cheek_t, cheek_h, sz + 0.02), uv_cheek)
			if style == "stone_staircase":
				if emit_side_a:
					_emit_box(st, Vector3(x0 + cheek_t * 0.5, y_sub + cheek_h + 0.03, cz_s), Vector3(cheek_t + 0.04, 0.06, sz + 0.02), uv_slate)
				if emit_side_b:
					_emit_box(st, Vector3(x1 - cheek_t * 0.5, y_sub + cheek_h + 0.03, cz_s), Vector3(cheek_t + 0.04, 0.06, sz + 0.02), uv_slate)
			elif style == "brick_staircase":
				if emit_side_a:
					_emit_box(st, Vector3(x0 + cheek_t * 0.5, y_sub + cheek_h + 0.03, cz_s), Vector3(cheek_t + 0.04, 0.06, sz + 0.02), uv_stone_b)
				if emit_side_b:
					_emit_box(st, Vector3(x1 - cheek_t * 0.5, y_sub + cheek_h + 0.03, cz_s), Vector3(cheek_t + 0.04, 0.06, sz + 0.02), uv_stone_b)
				if i % 3 == 0:
					if emit_side_a:
						_emit_box(st, Vector3(x0 + cheek_t * 0.5, y_sub + cheek_h + 0.28, cz_s), Vector3(0.06, 0.44, 0.06), uv_iron)
					if emit_side_b:
						_emit_box(st, Vector3(x1 - cheek_t * 0.5, y_sub + cheek_h + 0.28, cz_s), Vector3(0.06, 0.44, 0.06), uv_iron)
			elif style == "log_staircase" and i % 2 == 0:
				if emit_side_a:
					_emit_box(st, Vector3(x0 + cheek_t * 0.5, y_sub + cheek_h + 0.14, cz_s), Vector3(0.16, 0.28, 0.16), uv_dark)
				if emit_side_b:
					_emit_box(st, Vector3(x1 - cheek_t * 0.5, y_sub + cheek_h + 0.14, cz_s), Vector3(0.16, 0.28, 0.16), uv_dark)
		else:
			if emit_side_a:
				_emit_box(st, Vector3(cx_s, cheek_y, z0 + cheek_t * 0.5), Vector3(sx + 0.02, cheek_h, cheek_t), uv_cheek)
			if emit_side_b:
				_emit_box(st, Vector3(cx_s, cheek_y, z1 - cheek_t * 0.5), Vector3(sx + 0.02, cheek_h, cheek_t), uv_cheek)
			if style == "stone_staircase":
				if emit_side_a:
					_emit_box(st, Vector3(cx_s, y_sub + cheek_h + 0.03, z0 + cheek_t * 0.5), Vector3(sx + 0.02, 0.06, cheek_t + 0.04), uv_slate)
				if emit_side_b:
					_emit_box(st, Vector3(cx_s, y_sub + cheek_h + 0.03, z1 - cheek_t * 0.5), Vector3(sx + 0.02, 0.06, cheek_t + 0.04), uv_slate)
			elif style == "brick_staircase":
				if emit_side_a:
					_emit_box(st, Vector3(cx_s, y_sub + cheek_h + 0.03, z0 + cheek_t * 0.5), Vector3(sx + 0.02, 0.06, cheek_t + 0.04), uv_stone_b)
				if emit_side_b:
					_emit_box(st, Vector3(cx_s, y_sub + cheek_h + 0.03, z1 - cheek_t * 0.5), Vector3(sx + 0.02, 0.06, cheek_t + 0.04), uv_stone_b)
				if i % 3 == 0:
					if emit_side_a:
						_emit_box(st, Vector3(cx_s, y_sub + cheek_h + 0.28, z0 + cheek_t * 0.5), Vector3(0.06, 0.44, 0.06), uv_iron)
					if emit_side_b:
						_emit_box(st, Vector3(cx_s, y_sub + cheek_h + 0.28, z1 - cheek_t * 0.5), Vector3(0.06, 0.44, 0.06), uv_iron)
			elif style == "log_staircase" and i % 2 == 0:
				if emit_side_a:
					_emit_box(st, Vector3(cx_s, y_sub + cheek_h + 0.14, z0 + cheek_t * 0.5), Vector3(0.16, 0.28, 0.16), uv_dark)
				if emit_side_b:
					_emit_box(st, Vector3(cx_s, y_sub + cheek_h + 0.14, z1 - cheek_t * 0.5), Vector3(0.16, 0.28, 0.16), uv_dark)


func _emit_box(st: SurfaceTool, center: Vector3, sz: Vector3, uv: Vector2) -> void:
	var hx := sz.x * 0.5
	var hy := sz.y * 0.5
	var hz := sz.z * 0.5
	var v000 := center + Vector3(-hx, -hy, -hz)
	var v100 := center + Vector3(hx, -hy, -hz)
	var v110 := center + Vector3(hx, hy, -hz)
	var v010 := center + Vector3(-hx, hy, -hz)
	var v001 := center + Vector3(-hx, -hy, hz)
	var v101 := center + Vector3(hx, -hy, hz)
	var v111 := center + Vector3(hx, hy, hz)
	var v011 := center + Vector3(-hx, hy, hz)
	_q(st, v010, v110, v111, v011, Vector3.UP, uv)
	_q(st, v011, v111, v101, v001, Vector3(0, 0, 1), uv)
	_q(st, v110, v010, v000, v100, Vector3(0, 0, -1), uv)
	_q(st, v111, v110, v100, v101, Vector3(1, 0, 0), uv)
	_q(st, v010, v011, v001, v000, Vector3(-1, 0, 0), uv)


func _q(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3, uv: Vector2) -> void:
	st.set_color(Color.WHITE)
	st.set_normal(n)
	st.set_uv(uv)
	st.add_vertex(a); st.add_vertex(b); st.add_vertex(c)
	st.add_vertex(a); st.add_vertex(c); st.add_vertex(d)
