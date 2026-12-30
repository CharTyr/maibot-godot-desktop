extends Node3D
class_name IsleTerrainChunks
## 42-acre (7x6, 16x16 tiles each) chunked HD-2D terrain mesh + collider builder for IsleTileMap.
## Reuses MaiValley's exact meadow_grass, toon_palette, and acnh_water shaders.
## Runtime streaming prepares 16×16 acres in slices before publishing their meshes and physics together.

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleRngScript = preload("res://scripts/isle/core/isle_rng.gd")

const CHAMFER_CUT: float = 0.78
const WATER_CORNER_CUT: float = 0.72
const LIP_OVERHANG: float = 0.10
const LIP_THICK: float = 0.18
const WATER_DROP: float = 0.22
const RIVERBED_DROP: float = 0.54
const LOW_TIDE_POOL_THRESHOLD: float = -0.55
const MAX_LOW_TIDE_ROCK_POOLS: int = 2

var tile_map: IsleTileMapScript
var catalog: ValleyCatalog
var mat_ground: ShaderMaterial
var mat_cliff: ShaderMaterial
var mat_water: ShaderMaterial
var mat_mist: ShaderMaterial
var grid_data_tex: ImageTexture = null
var water_depth_tex: ImageTexture = null
var water_bank_mask_tex: ImageTexture = null

var current_season_id: String = "summer"
var current_snow_cover: float = 0.0
var current_rainbow_mix: float = 0.0
var current_tide_level: float = 0.0
var current_moon_glow_mix: float = 0.0

var _chunks: Dictionary = {} # Vector2i(ax, az) -> Dictionary {root, grass_mi, cliff_mi, water_mi, land_body, water_body, cliff_body}
var _horizon_skirt_root: Node3D = null
var _horizon_water_mi: MeshInstance3D = null
var _horizon_ground_mi: MeshInstance3D = null
var _horizon_cliff_mi: MeshInstance3D = null
var _active_center_acre: Vector2i = Vector2i(-99, -99)
var _active_radius: int = 1
var last_acre_rebuild_ms: float = 0.0
var _grid_data_img: Image = null
var _grid_data_bytes: PackedByteArray = PackedByteArray()
var grid_texture_uploads := 0
var water_depth_rebuilds := 0
var last_grid_patch_pixels := 0
# 0 表示陆地，水面保存真实层高 + 1。着色器会把海面和一层河道压到同一高度。
var _water_depth_levels := PackedByteArray()
var _water_depth_img: Image = null
var _water_depth_dist: PackedFloat32Array = PackedFloat32Array()
var _water_depth_bytes: PackedByteArray = PackedByteArray()
var _water_bank_mask_img: Image = null
var _water_bank_mask_bytes: PackedByteArray = PackedByteArray()
var _water_cell_solid_tmp: PackedByteArray = PackedByteArray()
var _water_cell_beach_tmp: PackedByteArray = PackedByteArray()
var _acre_has_grass: bool = false
var _acre_has_cliff: bool = false
var _acre_has_water: bool = false
var _acre_has_mist: bool = false

const WATER_RIPPLE_SLOTS: int = 4
const WATER_RIPPLE_DURATION_S: float = 1.15
var _water_ripples: Array[Dictionary] = []
var _water_ripple_write_idx: int = 0
var _water_ripples_active_last: int = 0

const PREGEN_DEFAULT_LOOKAHEAD_M: float = 15.0
const PREGEN_IDLE_DEADZONE_M: float = 0.15
const PREGEN_TELEPORT_JUMP_M: float = 24.0
const PREGEN_MAX_BUILDS_HARD_CAP: int = 1
const PREGEN_HEAVY_CHUNK_GUARD_MS: float = 22.0
const STREAM_BUDGET_US := 2200

# Only resources are held between slices. A cancelled job owns no nodes or live physics.
class AcreBuild:
	var key: Vector2i
	var map_id: int
	var epoch: int
	var revision: int
	var season: int
	var next_cell := 0
	var surfaces: Array[SurfaceTool] = [SurfaceTool.new(), SurfaceTool.new(), SurfaceTool.new(), SurfaceTool.new()]
	var used := [false, false, false, false]
	var meshes: Array[ArrayMesh] = []
	var prepare_us := 0
	var commit_us := 0
	var started_us := Time.get_ticks_usec()

	func _init(acre: Vector2i, map: IsleTileMapScript, season_code: int) -> void:
		key = acre
		map_id = map.get_instance_id()
		epoch = map.reset_epoch
		revision = map.terrain_revision
		season = season_code
		for surface in surfaces:
			surface.begin(Mesh.PRIMITIVE_TRIANGLES)

	func matches(acre: Vector2i, map: IsleTileMapScript, season_code: int) -> bool:
		return key == acre and map_id == map.get_instance_id() and epoch == map.reset_epoch and revision == map.terrain_revision and season == season_code


var _stream_build: AcreBuild
var _window_missing: Array[Vector2i] = []
var _window_requested_us := 0
var _window_required := Rect2i()
var _yield_outer := false
var _max_slice_us := 0
var _last_slice_us := 0
var _cancelled_builds := 0
var _last_prepare_us := 0
var _last_commit_us := 0

const _PREGEN_NOOP_NO_MAP: Dictionary = {"built": 0, "skipped_reason": "no_map", "acre": Vector2i(-1, -1), "ms": 0.0}
const _PREGEN_NOOP_IDLE: Dictionary = {"built": 0, "skipped_reason": "idle", "acre": Vector2i(-1, -1), "ms": 0.0}
const _PREGEN_NOOP_BUDGET: Dictionary = {"built": 0, "skipped_reason": "budget_zero", "acre": Vector2i(-1, -1), "ms": 0.0}
const _PREGEN_NOOP_TELEPORT: Dictionary = {"built": 0, "skipped_reason": "teleport_reset", "acre": Vector2i(-1, -1), "ms": 0.0}
const _PREGEN_NOOP_COMPLETE: Dictionary = {"built": 0, "skipped_reason": "complete", "acre": Vector2i(-1, -1), "ms": 0.0}
const _PREGEN_NOOP_GUARD: Dictionary = {"built": 0, "skipped_reason": "frame_guard_cooldown", "acre": Vector2i(-1, -1), "ms": 0.0}

var _clean_chunk_count: int = 0
var _dirty_chunk_count: int = 0
var _pregen_has_last_pos: bool = false
var _pregen_last_cur_pos: Vector3 = Vector3.ZERO
var _pregen_last_dir_xz: Vector2 = Vector2.ZERO
var _pregen_last_look_acre: Vector2i = Vector2i(-99, -99)
var _pregen_map_id: int = 0
var _pregen_map_epoch: int = -1
var _pregen_cooldown_frames: int = 0
var _pregen_complete_valid: bool = false
var _pregen_complete_cur_acre: Vector2i = Vector2i(-99, -99)
var _pregen_complete_look_acre: Vector2i = Vector2i(-99, -99)
var _pregen_complete_radius: int = -1
var _pregen_complete_season_code: int = -1
var _pregen_complete_terrain_rev: int = -1
var pregen_total_builds: int = 0
var pregen_total_build_ms: float = 0.0
var pregen_last_build_ms: float = 0.0
var pregen_max_build_ms: float = 0.0
var pregen_last_built_acre: Vector2i = Vector2i(-1, -1)
var pregen_teleport_resets: int = 0
var pregen_guard_skips: int = 0
var pregen_heavy_chunk_guard_ms: float = PREGEN_HEAVY_CHUNK_GUARD_MS


func setup(p_tile_map: IsleTileMapScript, p_catalog: ValleyCatalog, p_mat_ground: ShaderMaterial) -> void:
	tile_map = p_tile_map
	catalog = p_catalog
	mat_ground = p_mat_ground
	reset_predictive_pregen(true)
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
	mat_water.set_shader_parameter("tide_level", 0.0)
	mat_water.set_shader_parameter("moon_glow_mix", 0.0)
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


func _compute_grid_cell_bytes(cx: int, cz: int, g_arr: PackedByteArray, h_arr: PackedByteArray, p_arr: PackedByteArray, br_cells: Dictionary, ramp_by_idx: Dictionary) -> Vector4i:
	var w := IsleTileMapScript.WIDTH
	var h := IsleTileMapScript.HEIGHT
	var ci := cz * w + cx
	var raw_h := h_arr[ci]
	var lv := clampi(maxi(1, raw_h), 1, 4)
	var g := g_arr[ci]
	var pk := p_arr[ci]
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
	var wat_b := 255 if (g == 0 or g == 4 or g == 5 or g == 6) else 0
	var has_rb := ramp_by_idx.has(ci) or br_cells.has(ci)
	var flag_b := 0
	if has_rb:
		flag_b = 255
	else:
		var has_higher := (
			(cz > 0 and h_arr[ci - w] > lv)
			or (cz + 1 < h and h_arr[ci + w] > lv)
			or (cx > 0 and h_arr[ci - 1] > lv)
			or (cx + 1 < w and h_arr[ci + 1] > lv)
		)
		if has_higher:
			flag_b = 128
	return Vector4i(surf * 28, wat_b, lv * 50, flag_b)


func sync_grid_data_texture() -> void:
	if tile_map == null:
		return
	if _prepare_grid_texture():
		_sync_water_depth_texture()
	_bind_grid_textures()


var _horizon_skirt_sig: String = ""

func _prepare_grid_region(x0: int, z0: int, x1: int, z1: int) -> bool:
	var w := IsleTileMapScript.WIDTH
	var h := IsleTileMapScript.HEIGHT
	var byte_n := w * h * 4
	var full_init := _grid_data_bytes.size() != byte_n or water_depth_tex == null or _water_depth_levels.size() != w * h
	if full_init:
		_grid_data_bytes.resize(byte_n)
		x0 = 0; z0 = 0; x1 = w; z1 = h
	if not tile_map.ramps.is_empty() and tile_map._ramp_by_idx.size() != tile_map.ramps.size():
		tile_map._rebuild_ramp_index()
	var g_arr := tile_map.ground_arr
	var h_arr := tile_map.height_arr
	var p_arr := tile_map.path_arr
	var br_cells := tile_map._bridge_cells
	var ramp_by_idx := tile_map._ramp_by_idx
	var has_rbs := (not br_cells.is_empty()) or (not ramp_by_idx.is_empty())
	var out_b := _grid_data_bytes
	var w_levels := _water_depth_levels
	var water_changed := full_init
	var h_m1 := h - 1
	var w_m1 := w - 1
	for cz in range(z0, z1):
		var row_off := cz * w
		var has_up := cz > 0
		var has_dn := cz < h_m1
		for cx in range(x0, x1):
			var ci := row_off + cx
			var raw_h := h_arr[ci]
			var lv := 1 if raw_h < 1 else (4 if raw_h > 4 else raw_h)
			var g := g_arr[ci]
			var pk := p_arr[ci]
			var surf := 0
			if pk != 0:
				# PathKind: 1=DIRT->2, 2=DARK_DIRT->4, 3=SAND->5, 4=STONE->1, 5=BRICK->3, 6=WOOD->6, 7=TERRACOTTA->7, 8=CUSTOM->8
				if pk == 1: surf = 2
				elif pk == 2: surf = 4
				elif pk == 3: surf = 5
				elif pk == 4: surf = 1
				elif pk == 5: surf = 3
				elif pk == 6: surf = 6
				elif pk == 7: surf = 7
				elif pk == 8: surf = 8
			elif g != 3: # Ground.GRASS -> 0
				if g == 1: surf = 5       # BEACH
				elif g == 7: surf = 3     # PLAZA
				elif g == 2: surf = 1     # ROCK_SHORE
				elif g == 8: surf = 6     # AIRPORT_DOCK
			var wat_b := 255 if (g == 0 or g == 4 or g == 5 or g == 6) else 0
			var flag_b := 0
			if has_rbs and (ramp_by_idx.has(ci) or br_cells.has(ci)):
				flag_b = 255
			elif (
				(has_up and h_arr[ci - w] > lv)
				or (has_dn and h_arr[ci + w] > lv)
				or (cx > 0 and h_arr[ci - 1] > lv)
				or (cx < w_m1 and h_arr[ci + 1] > lv)
			):
				flag_b = 128
			if not water_changed and w_levels[ci] != (raw_h + 1 if wat_b > 0 else 0):
				water_changed = true
			var bi := ci * 4
			out_b[bi] = surf * 28
			out_b[bi + 1] = wat_b
			out_b[bi + 2] = lv * 50
			out_b[bi + 3] = flag_b
	_grid_data_bytes = out_b
	var img := Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, out_b)
	_grid_data_img = img
	if grid_data_tex == null or grid_data_tex.get_width() != w or grid_data_tex.get_height() != h:
		grid_data_tex = ImageTexture.create_from_image(img)
	else:
		grid_data_tex.update(img)
	grid_texture_uploads += 1
	return water_changed


func _prepare_grid_texture() -> bool:
	return _prepare_grid_region(0, 0, IsleTileMapScript.WIDTH, IsleTileMapScript.HEIGHT)


func patch_grid_rect(dirty_rect: Rect2i) -> void:
	## Incremental dirty-rect grid texture update (~30-50x faster on single-cell/acre terraform edits).
	if tile_map == null:
		return
	var expanded := dirty_rect.grow(1)
	var x0 := clampi(expanded.position.x, 0, IsleTileMapScript.WIDTH)
	var z0 := clampi(expanded.position.y, 0, IsleTileMapScript.HEIGHT)
	var x1 := clampi(expanded.end.x, x0, IsleTileMapScript.WIDTH)
	var z1 := clampi(expanded.end.y, z0, IsleTileMapScript.HEIGHT)
	if x1 <= x0 or z1 <= z0:
		return
	if _prepare_grid_region(x0, z0, x1, z1):
		_sync_water_depth_texture()
	else:
		_sync_water_bank_mask_texture()
	_bind_grid_textures()


func _bind_grid_textures() -> void:
	var w := IsleTileMapScript.WIDTH
	var h := IsleTileMapScript.HEIGHT
	var is_lake_map := tile_map.is_lake()
	var is_bay_map := tile_map.is_harbor_bay()
	if mat_water != null:
		mat_water.set_shader_parameter("land_cells", grid_data_tex)
		mat_water.set_shader_parameter("water_depth_tex", water_depth_tex)
		mat_water.set_shader_parameter("has_water_depth_tex", water_depth_tex != null)
		mat_water.set_shader_parameter("water_bank_mask_tex", water_bank_mask_tex)
		mat_water.set_shader_parameter("has_water_bank_mask_tex", water_bank_mask_tex != null)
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
		mat_ground.set_shader_parameter("lake_forest_tint", 1.0 if is_lake_map else (0.42 if is_bay_map else 0.0))
	_pregen_complete_valid = false
	var sk_sig := "%d|%d|%d|%d|%s|%d" % [
		tile_map.get_instance_id(),
		tile_map.reset_epoch,
		1 if is_lake_map else 0,
		1 if is_bay_map else 0,
		current_season_id,
		1 if (current_snow_cover >= 0.45 or current_season_id == "winter") else 0,
	]
	if sk_sig != _horizon_skirt_sig or _horizon_skirt_root == null or not is_instance_valid(_horizon_skirt_root):
		_horizon_skirt_sig = sk_sig
		rebuild_horizon_skirt()


func _sync_water_depth_texture() -> void:
	## Computes true multi-tile Euclidean/Chamfer shore-distance SDF (0..10 tiles = 0..20m) + waterfall plunge-pool basins into a 112x96 R8 texture.
	if tile_map == null:
		return
	var w := IsleTileMapScript.WIDTH
	var h := IsleTileMapScript.HEIGHT
	var n := w * h
	if _water_depth_dist.size() != n:
		_water_depth_dist.resize(n)
	if _water_depth_bytes.size() != n:
		_water_depth_bytes.resize(n)
	var g_arr := tile_map.ground_arr
	var h_arr := tile_map.height_arr
	var dist := _water_depth_dist
	water_depth_rebuilds += 1
	_water_depth_levels.resize(n)
	for ci in range(n):
		var g := g_arr[ci]
		var wet := g == 0 or g == 4 or g == 5 or g == 6
		_water_depth_levels[ci] = h_arr[ci] + 1 if wet else 0
		dist[ci] = 16.0 if wet else 0.0
	# Pass 1: top-left -> bottom-right Chamfer (1.0, 1.414)
	for cz in range(h):
		var row := cz * w
		var up_row := (cz - 1) * w
		for cx in range(w):
			var d := dist[row + cx]
			if d <= 0.001:
				continue
			if cx > 0:
				var dl := dist[row + cx - 1] + 1.0
				if dl < d: d = dl
			if cz > 0:
				var du := dist[up_row + cx] + 1.0
				if du < d: d = du
				if cx > 0:
					var dul := dist[up_row + cx - 1] + 1.4142
					if dul < d: d = dul
				if cx + 1 < w:
					var dur := dist[up_row + cx + 1] + 1.4142
					if dur < d: d = dur
			dist[row + cx] = d
	# Pass 2: bottom-right -> top-left Chamfer (1.0, 1.414)
	for cz in range(h - 1, -1, -1):
		var row := cz * w
		var dn_row := (cz + 1) * w
		for cx in range(w - 1, -1, -1):
			var d := dist[row + cx]
			if d <= 0.001:
				continue
			if cx + 1 < w:
				var dr := dist[row + cx + 1] + 1.0
				if dr < d: d = dr
			if cz + 1 < h:
				var dd := dist[dn_row + cx] + 1.0
				if dd < d: d = dd
				if cx + 1 < w:
					var ddr := dist[dn_row + cx + 1] + 1.4142
					if ddr < d: d = ddr
				if cx > 0:
					var ddl := dist[dn_row + cx - 1] + 1.4142
					if ddl < d: d = ddl
			dist[row + cx] = d
	# Deepen natural waterfall plunge pools & cliff-side coves slightly so cascades drop into rich deep basins
	var bytes := _water_depth_bytes
	for cz in range(h):
		var row := cz * w
		for cx in range(w):
			var ci := row + cx
			var d := dist[ci]
			if d > 0.001:
				var lv := h_arr[ci]
				var is_plunge := false
				if cz > 0:
					var gi_n := g_arr[ci - w]
					if (gi_n == 0 or gi_n == 4 or gi_n == 5 or gi_n == 6) and h_arr[ci - w] > lv:
						is_plunge = true
				if not is_plunge and cz + 1 < h:
					var gi_s := g_arr[ci + w]
					if (gi_s == 0 or gi_s == 4 or gi_s == 5 or gi_s == 6) and h_arr[ci + w] > lv:
						is_plunge = true
				if not is_plunge and cx > 0:
					var gi_w := g_arr[ci - 1]
					if (gi_w == 0 or gi_w == 4 or gi_w == 5 or gi_w == 6) and h_arr[ci - 1] > lv:
						is_plunge = true
				if not is_plunge and cx + 1 < w:
					var gi_e := g_arr[ci + 1]
					if (gi_e == 0 or gi_e == 4 or gi_e == 5 or gi_e == 6) and h_arr[ci + 1] > lv:
						is_plunge = true
				if is_plunge:
					d += 2.2
			bytes[ci] = clampi(int(roundf(clampf(d / 10.0, 0.0, 1.0) * 255.0)), 0, 255)
	_water_depth_dist = dist
	_water_depth_bytes = bytes
	var d_img := Image.create_from_data(w, h, false, Image.FORMAT_R8, bytes)
	_water_depth_img = d_img
	if water_depth_tex == null or water_depth_tex.get_width() != w or water_depth_tex.get_height() != h:
		water_depth_tex = ImageTexture.create_from_image(d_img)
	else:
		water_depth_tex.update(d_img)
	_sync_water_bank_mask_texture()
	if mat_water != null:
		mat_water.set_shader_parameter("water_depth_tex", water_depth_tex)
		mat_water.set_shader_parameter("has_water_depth_tex", true)
		mat_water.set_shader_parameter("water_bank_mask_tex", water_bank_mask_tex)
		mat_water.set_shader_parameter("has_water_bank_mask_tex", water_bank_mask_tex != null)


func _sync_water_bank_mask_texture() -> void:
	## Packs 8-neighbor solid (R), beach (G), and center flags (B) into a 112x96 RGBA8 texture (43 KB)
	## so acnh_water.gdshader collapses bank_distance() (21-27 -> 1 fetch) and is_drop_near_bank() (5 -> 1 fetch)
	## with 100% bit-exact Forward+ <-> gl_compatibility visual parity.
	if tile_map == null:
		return
	var w := IsleTileMapScript.WIDTH
	var h := IsleTileMapScript.HEIGHT
	var n := w * h
	if _water_bank_mask_bytes.size() != n * 4:
		_water_bank_mask_bytes.resize(n * 4)
	if _water_cell_solid_tmp.size() != n:
		_water_cell_solid_tmp.resize(n)
	if _water_cell_beach_tmp.size() != n:
		_water_cell_beach_tmp.resize(n)
	var g_arr := tile_map.ground_arr
	var p_arr := tile_map.path_arr
	var sol := _water_cell_solid_tmp
	var bch := _water_cell_beach_tmp
	# Match grid_data_tex exact rules: solid = !(SEA|RIVER|POND|WATERFALL), beach = solid && (path==SAND || (path==NONE && g==BEACH))
	for ci in range(n):
		var g: int = g_arr[ci]
		var is_wat := (g == 0 or g == 4 or g == 5 or g == 6)
		if is_wat:
			sol[ci] = 0
			bch[ci] = 0
		else:
			sol[ci] = 1
			var pk: int = p_arr[ci]
			bch[ci] = 1 if (pk == 3 or (pk == 0 and g == 1)) else 0
	var out := _water_bank_mask_bytes
	var w_m1 := w - 1
	var h_m1 := h - 1
	for cz in range(h):
		var zm := cz - 1 if cz > 0 else 0
		var zp := cz + 1 if cz < h_m1 else h_m1
		var r_cur := cz * w
		var r_up := zm * w
		var r_dn := zp * w
		var in_n := cz > 0
		var in_s := cz < h_m1
		for cx in range(w):
			var xm := cx - 1 if cx > 0 else 0
			var xp := cx + 1 if cx < w_m1 else w_m1
			var in_w := cx > 0
			var in_e := cx < w_m1
			var ci := r_cur + cx
			# Bits: 0=W, 1=E, 2=N, 3=S, 4=NW, 5=NE, 6=SW, 7=SE
			# solid_bank_ext clamps at edges; is_beach_cell_ext returns false outside [0, extent)
			var sm: int = (
				(sol[r_cur + xm])
				| (sol[r_cur + xp] << 1)
				| (sol[r_up + cx] << 2)
				| (sol[r_dn + cx] << 3)
				| (sol[r_up + xm] << 4)
				| (sol[r_up + xp] << 5)
				| (sol[r_dn + xm] << 6)
				| (sol[r_dn + xp] << 7)
			)
			var bm: int = (
				((bch[r_cur + xm] if in_w else 0))
				| ((bch[r_cur + xp] if in_e else 0) << 1)
				| ((bch[r_up + cx] if in_n else 0) << 2)
				| ((bch[r_dn + cx] if in_s else 0) << 3)
				| ((bch[r_up + xm] if (in_w and in_n) else 0) << 4)
				| ((bch[r_up + xp] if (in_e and in_n) else 0) << 5)
				| ((bch[r_dn + xm] if (in_w and in_s) else 0) << 6)
				| ((bch[r_dn + xp] if (in_e and in_s) else 0) << 7)
			)
			var cf: int = sol[ci] | (bch[ci] << 1) | ((1 if (sol[ci] == 0 and sm == 0) else 0) << 2)
			var bi := ci * 4
			out[bi] = sm
			out[bi + 1] = bm
			out[bi + 2] = cf
			out[bi + 3] = 255
	_water_bank_mask_bytes = out
	var m_img := Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, out)
	_water_bank_mask_img = m_img
	if water_bank_mask_tex == null or water_bank_mask_tex.get_width() != w or water_bank_mask_tex.get_height() != h:
		water_bank_mask_tex = ImageTexture.create_from_image(m_img)
	else:
		water_bank_mask_tex.update(m_img)


func prepare_checkin_window(candidate: IsleTileMapScript, center: Vector2i, radius: int) -> IsleTerrainChunks:
	# Keep the new bodies out of the physics world and the live shader uniforms untouched.
	var stage := IsleTerrainChunks.new()
	stage.tile_map = candidate
	stage.catalog = catalog
	stage.current_season_id = current_season_id
	stage.current_snow_cover = current_snow_cover
	stage.mat_ground = mat_ground
	stage.mat_mist = mat_mist
	stage.mat_cliff = mat_cliff
	stage.set_active_window(center, radius, true, true)
	stage._window_required = Rect2i(Vector2i.ZERO, Vector2i(IsleTileMapScript.ACRES_X, IsleTileMapScript.ACRES_Z))
	return stage


func step_checkin_window(stage: IsleTerrainChunks) -> bool:
	if stage.grid_data_tex == null:
		stage._prepare_grid_texture()
	elif stage.water_depth_tex == null:
		# The water pass updates its material. Defer sharing the live material until it ends.
		stage._sync_water_depth_texture()
		stage.mat_water = mat_water
	elif stage.has_pending_window():
		stage.step_camera_stream(3200)
	else:
		return false
	return true


func publish_checkin_window(stage: IsleTerrainChunks) -> void:
	# The live map object remains bound to the session, player and nav. Move the fully
	# built meshes, colliders and textures together and bind them to its new epoch.
	assert(not stage.has_pending_window() and not stage.is_inside_tree())
	tile_map.import_state(stage.tile_map.export_state())
	clear_all_chunks()
	_active_center_acre = stage._active_center_acre
	_active_radius = stage._active_radius
	_chunks = stage._chunks
	stage._chunks = {}
	for chunk: Dictionary in _chunks.values():
		var node: Node3D = chunk.root
		stage.remove_child(node)
		add_child(node)
		chunk.map_id = tile_map.get_instance_id()
		chunk.map_epoch = tile_map.reset_epoch
	_sync_pregen_map_binding(tile_map.get_instance_id(), tile_map.reset_epoch)
	_grid_data_bytes = stage._grid_data_bytes
	_grid_data_img = stage._grid_data_img
	grid_data_tex = stage.grid_data_tex
	_water_depth_levels = stage._water_depth_levels
	_water_depth_bytes = stage._water_depth_bytes
	_water_depth_dist = stage._water_depth_dist
	_water_depth_img = stage._water_depth_img
	water_depth_tex = stage.water_depth_tex
	_water_bank_mask_bytes = stage._water_bank_mask_bytes
	_water_bank_mask_img = stage._water_bank_mask_img
	water_bank_mask_tex = stage.water_bank_mask_tex
	_bind_grid_textures()


func patch_grid_data_halo(cx: int, cz: int, radius: int = 2) -> void:
	patch_grid_data_cells([Vector2i(cx, cz)], radius)


func patch_grid_data_cells(cells: Array, radius: int = 2) -> void:
	if tile_map == null or cells.is_empty():
		return
	var w := IsleTileMapScript.WIDTH
	var h := IsleTileMapScript.HEIGHT
	if _grid_data_img == null or grid_data_tex == null or _grid_data_bytes.size() != w * h * 4 or _grid_data_img.get_width() != w or _grid_data_img.get_height() != h:
		sync_grid_data_texture()
		return
	if not tile_map.ramps.is_empty() and tile_map._ramp_by_idx.size() != tile_map.ramps.size():
		tile_map._rebuild_ramp_index()
	var g_arr := tile_map.ground_arr
	var h_arr := tile_map.height_arr
	var p_arr := tile_map.path_arr
	var br_cells := tile_map._bridge_cells
	var ramp_by_idx := tile_map._ramp_by_idx
	var indices := {}
	for cell: Vector2i in cells:
		var x0 := maxi(0, cell.x - radius)
		var x1 := mini(w, cell.x + radius + 1)
		for z in range(maxi(0, cell.y - radius), mini(h, cell.y + radius + 1)):
			for x in range(x0, x1):
				indices[z * w + x] = true
	last_grid_patch_pixels = indices.size()
	var grid_changed := false
	var water_changed := false
	for ci: int in indices:
		var bi := ci * 4
		var rgba := _compute_grid_cell_bytes(ci % w, ci / w, g_arr, h_arr, p_arr, br_cells, ramp_by_idx)
		if _water_depth_levels[ci] != (h_arr[ci] + 1 if rgba.y > 0 else 0):
			water_changed = true
		if _grid_data_bytes[bi] == rgba.x and _grid_data_bytes[bi + 1] == rgba.y and _grid_data_bytes[bi + 2] == rgba.z and _grid_data_bytes[bi + 3] == rgba.w:
			continue
		grid_changed = true
		_grid_data_bytes[bi] = rgba.x
		_grid_data_bytes[bi + 1] = rgba.y
		_grid_data_bytes[bi + 2] = rgba.z
		_grid_data_bytes[bi + 3] = rgba.w
	if grid_changed:
		_grid_data_img.set_data(w, h, false, Image.FORMAT_RGBA8, _grid_data_bytes)
		grid_data_tex.update(_grid_data_img)
		grid_texture_uploads += 1
		if not water_changed:
			_sync_water_bank_mask_texture()
	_pregen_complete_valid = false
	if water_changed:
		_sync_water_depth_texture()


func patch_terraform_colliders(cell: Vector2i) -> void:
	# 地形拾取和移动发生在同一帧，当前行的物理形状需先于整区网格生效。
	var acre := IsleTileMapScript.cell_to_acre(cell.x, cell.y)
	if not _chunks.has(acre):
		ensure_route_ground([tile_map.cell_center_world(cell.x, cell.y)])
		return
	var chunk: Dictionary = _chunks[acre]
	var zc := IsleTileMapScript.cell_center_xz(cell.x, cell.y).y
	for body: StaticBody3D in [chunk.land_body, chunk.water_body, chunk.cliff_body]:
		for shape: CollisionShape3D in body.get_children():
			if shape.position.z == zc:
				shape.free()
	var x0 := acre.x * IsleTileMapScript.ACRE_SIZE
	_build_row_colliders(chunk.land_body, chunk.water_body, chunk.cliff_body, x0, x0 + IsleTileMapScript.ACRE_SIZE, cell.y)


func apply_time_of_day(
	time_shade_bias: float,
	night_tint: Color,
	rain_amt: float = 0.0,
	night_dim: float = 0.0,
	rainbow_amt: float = 0.0,
	tide_level: float = 0.0,
	moon_glow_mix: float = 0.0
) -> void:
	var is_lake_now := tile_map != null and tile_map.is_lake()
	var is_bay_now := tile_map != null and tile_map.is_harbor_bay()
	var eff_rainbow := clampf(rainbow_amt, 0.0, 1.0)
	var eff_tide := 0.0 if is_lake_now else clampf(tide_level, -1.0, 1.0)
	var eff_moon := clampf(moon_glow_mix, 0.0, 1.0)
	current_rainbow_mix = eff_rainbow
	current_tide_level = eff_tide
	current_moon_glow_mix = eff_moon
	if mat_water != null:
		mat_water.set_shader_parameter("time_shade_bias", time_shade_bias)
		mat_water.set_shader_parameter("night_tint", night_tint)
		mat_water.set_shader_parameter("rain_amount", clampf(rain_amt, 0.0, 1.0))
		mat_water.set_shader_parameter("rainbow_mix", eff_rainbow)
		mat_water.set_shader_parameter("tide_level", eff_tide)
		mat_water.set_shader_parameter("moon_glow_mix", eff_moon)
		mat_water.set_shader_parameter("autumn_pond", current_season_id == "autumn")
		mat_water.set_shader_parameter("lake_mode", is_lake_now)
		mat_water.set_shader_parameter("lake_lily_enabled", is_lake_now and current_season_id != "winter")
	if mat_ground != null:
		mat_ground.set_shader_parameter("lake_forest_tint", 1.0 if is_lake_now else (0.42 if is_bay_now else 0.0))
	if mat_mist != null:
		var eff_dim := clampf(maxf(night_dim, (time_shade_bias - 0.45) * 1.6), 0.0, 1.0)
		mat_mist.set_shader_parameter("night_dim", eff_dim)


func apply_weather_environment(weather_sample: Dictionary) -> void:
	## Convenience G8 bridge pushing rainbow_mix, tide_level, moon_glow_mix & meteor_mix from IsleWeather.sample_at().
	if weather_sample.is_empty():
		return
	var is_lake_now := tile_map != null and tile_map.is_lake()
	var eff_rainbow := clampf(float(weather_sample.get("rainbow_mix", current_rainbow_mix)), 0.0, 1.0)
	var eff_tide := 0.0 if is_lake_now else clampf(float(weather_sample.get("tide_level", current_tide_level)), -1.0, 1.0)
	var eff_moon := clampf(float(weather_sample.get("moon_glow_mix", current_moon_glow_mix)), 0.0, 1.0)
	current_rainbow_mix = eff_rainbow
	current_tide_level = eff_tide
	current_moon_glow_mix = eff_moon
	if mat_water != null:
		mat_water.set_shader_parameter("rainbow_mix", eff_rainbow)
		mat_water.set_shader_parameter("tide_level", eff_tide)
		mat_water.set_shader_parameter("moon_glow_mix", eff_moon)
		if weather_sample.has("meteor_mix"):
			mat_water.set_shader_parameter("meteor_mix", clampf(float(weather_sample.get("meteor_mix", 0.0)), 0.0, 1.0))


static func _is_adjacent_to_sea(p_tile_map: IsleTileMapScript, cx: int, cz: int) -> bool:
	for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var nx := cx + d.x
		var nz := cz + d.y
		if p_tile_map.in_bounds(nx, nz) and p_tile_map.get_ground(nx, nz) == IsleTileMapScript.Ground.SEA:
			return true
	return false


static func find_low_tide_rock_pool_cells(
	p_tile_map: IsleTileMapScript,
	tide_level: float,
	world_seed: int = 101,
	day_key: int = 0
) -> Array[Vector2i]:
	## Returns up to 2 deterministic ephemeral low-tide intertidal rock-pool cells on Ocean maps (0 on Lakes or non-low tide).
	var out: Array[Vector2i] = []
	if p_tile_map == null or p_tile_map.is_lake() or tide_level > LOW_TIDE_POOL_THRESHOLD:
		return out
	var rock_cands: Array[Vector2i] = []
	var beach_cands: Array[Vector2i] = []
	for cz in range(4, IsleTileMapScript.HEIGHT - 4):
		for cx in range(4, IsleTileMapScript.WIDTH - 4):
			var g := p_tile_map.get_ground(cx, cz)
			if g != IsleTileMapScript.Ground.ROCK_SHORE and g != IsleTileMapScript.Ground.BEACH:
				continue
			if p_tile_map.is_boundary_ridge(cx, cz) or p_tile_map.is_bridge_cell(cx, cz) or p_tile_map.is_gatehouse_cell(cx, cz):
				continue
			if not p_tile_map.get_ramp_at(cx, cz).is_empty() or not p_tile_map.get_any_placement_at(cx, cz).is_empty():
				continue
			if not _is_adjacent_to_sea(p_tile_map, cx, cz):
				continue
			if g == IsleTileMapScript.Ground.ROCK_SHORE:
				rock_cands.append(Vector2i(cx, cz))
			else:
				beach_cands.append(Vector2i(cx, cz))
	var rng := IsleRngScript.for_stream(world_seed, "low_tide_pools", day_key)
	rng.shuffle(rock_cands)
	rng.shuffle(beach_cands)
	var ordered: Array[Vector2i] = []
	ordered.append_array(rock_cands)
	ordered.append_array(beach_cands)
	for cand in ordered:
		if out.size() >= MAX_LOW_TIDE_ROCK_POOLS:
			break
		var too_close := false
		for prev in out:
			if Vector2(float(cand.x - prev.x), float(cand.y - prev.y)).length() < 8.0:
				too_close = true
				break
		if not too_close:
			out.append(cand)
	if out.size() < MAX_LOW_TIDE_ROCK_POOLS:
		for cand in ordered:
			if out.size() >= MAX_LOW_TIDE_ROCK_POOLS:
				break
			if not out.has(cand):
				out.append(cand)
	return out


func get_low_tide_rock_pool_cells(
	tide_level: float = -999.0,
	world_seed: int = 101,
	day_key: int = 0
) -> Array[Vector2i]:
	## Instance helper returning up to 2 ephemeral low-tide intertidal rock-pool cells (defaults to current_tide_level).
	var use_tide := current_tide_level if tide_level < -10.0 else tide_level
	return find_low_tide_rock_pool_cells(tile_map, use_tide, world_seed, day_key)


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


func _mesh_season_code() -> int:
	if current_snow_cover >= 0.45 or current_season_id == "winter":
		return 2
	if current_season_id == "autumn":
		return 1
	return 0


func _mesh_season_bucket() -> String:
	var sc := _mesh_season_code()
	if sc == 2:
		return "winter"
	if sc == 1:
		return "autumn"
	return "green"


func apply_season_state(season_id: String, snow_cover: float) -> void:
	var clean_s := season_id.strip_edges().to_lower()
	if clean_s.is_empty():
		clean_s = "summer"
	var clamped_snow := clampf(snow_cover, 0.0, 1.0)
	var prev_code := _mesh_season_code()
	current_season_id = clean_s
	current_snow_cover = clamped_snow
	var next_code := _mesh_season_code()
	var is_lake_now := tile_map != null and tile_map.is_lake()
	if mat_water != null:
		mat_water.set_shader_parameter("autumn_pond", current_season_id == "autumn")
		mat_water.set_shader_parameter("lake_lily_enabled", is_lake_now and current_season_id != "winter")
	if next_code != prev_code:
		_cancel_stream_build()
		_pregen_complete_valid = false
		for ak in _chunks.keys():
			var a := ak as Vector2i
			if bool((_chunks[a] as Dictionary).get("visible", false)):
				rebuild_acre(a.x, a.y)
			else:
				_invalidate_chunk_visuals(a)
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
	## playable tile grid, reusing one persistent HorizonSkirt node & child MeshInstance3Ds in place
	## (ZERO same-frame name collisions or double-rendering!).
	if tile_map == null:
		if _horizon_skirt_root != null and is_instance_valid(_horizon_skirt_root):
			_horizon_skirt_root.visible = false
		return
	if _horizon_skirt_root == null or not is_instance_valid(_horizon_skirt_root):
		_horizon_skirt_root = Node3D.new()
		_horizon_skirt_root.name = "HorizonSkirt"
		add_child(_horizon_skirt_root)
		_horizon_water_mi = MeshInstance3D.new()
		_horizon_water_mi.name = "HorizonWater"
		_horizon_water_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_horizon_skirt_root.add_child(_horizon_water_mi)
		_horizon_ground_mi = MeshInstance3D.new()
		_horizon_ground_mi.name = "HorizonGround"
		_horizon_ground_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_horizon_skirt_root.add_child(_horizon_ground_mi)
		_horizon_cliff_mi = MeshInstance3D.new()
		_horizon_cliff_mi.name = "HorizonCliffs"
		_horizon_cliff_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_horizon_skirt_root.add_child(_horizon_cliff_mi)
	_horizon_skirt_root.visible = true
	move_child(_horizon_skirt_root, get_child_count() - 1)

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
	var is_harbor_bay := tile_map.is_harbor_bay()
	if is_harbor_bay:
		# Harbor Bay ("bay" archetype):
		#   - North & West: alpine pine mountain backdrop welding seamlessly to cz=0 & cx=0 border elevations
		#   - South & East: open tidal ocean bay water apron + distant scenic eastern sea-stacks
		var wz_bay := IsleTileMapScript.HEIGHT - 16
		for cz_b in range(32, IsleTileMapScript.HEIGHT):
			if tile_map.is_water_cell(0, cz_b):
				wz_bay = cz_b
				break
		var nx_bay := IsleTileMapScript.WIDTH - 16
		for cx_b in range(32, IsleTileMapScript.WIDTH):
			if tile_map.is_water_cell(cx_b, 0):
				nx_bay = cx_b
				break
		var z_w_bay := map_z0 + float(wz_bay) * cs
		var x_n_bay := map_x0 + float(nx_bay) * cs

		# Seamless tidal ocean bay apron wrapping South & East (plus SW and NE open bay flanks)
		emit_water_rect.call(map_x0 - ext, map_x1 + ext, map_z1, map_z1 + ext)
		emit_water_rect.call(map_x0 - ext, map_x0, z_w_bay, map_z1)
		emit_water_rect.call(map_x1, map_x1 + ext, map_z0 - ext, map_z1)
		emit_water_rect.call(x_n_bay, map_x1, map_z0 - ext, map_z0)

		var y3_b := IsleTileMapScript.tier_y(3)
		var y4_b := y3_b + IsleTileMapScript.LAYER_HEIGHT_M
		var g_col_b := Color(1.0, 1.0, 1.0, 1.0)
		var rock_col_b := _tile_surface_color(IsleTileMapScript.Ground.ROCK_SHORE, IsleTileMapScript.PathKind.NONE)
		var uv_summit_b := _ramp_uv("wall_cream" if is_winter else "stone_warm")

		# NW corner solid alpine massif
		_emit_grass_quad(st_grass, map_x0 - ext, map_x0, map_z0 - ext, map_z0, y3_b, g_col_b)

		# Weld every North border column (cx = 0 .. nx_bay-1) smoothly north into the alpine backdrop
		for cx_n in range(0, nx_bay):
			var n_xa := map_x0 + float(cx_n) * cs
			var n_xb := n_xa + cs
			var n_lv := tile_map.get_height(cx_n, 0)
			var n_y := IsleTileMapScript.tier_y(n_lv)
			var n_col := rock_col_b if tile_map.get_ground(cx_n, 0) == IsleTileMapScript.Ground.ROCK_SHORE else g_col_b
			_emit_grass_quad(st_grass, n_xa, n_xb, map_z0 - ext, map_z0, n_y, n_col)
			var nxt_lv_n := tile_map.get_height(cx_n + 1, 0) if cx_n + 1 < IsleTileMapScript.WIDTH else 0
			if nxt_lv_n < n_lv:
				var ny_ne := IsleTileMapScript.tier_y(nxt_lv_n) if (cx_n + 1 < IsleTileMapScript.WIDTH and not tile_map.is_water_cell(cx_n + 1, 0)) else by0
				_emit_cliff_span(st_cliff, Vector3(n_xb, 0.0, map_z0 - 52.0), Vector3(n_xb, 0.0, map_z0), n_y, ny_ne, Vector3(1, 0, 0), uv_lip, uv_earth, uv_earth_deep)
			elif cx_n + 1 < IsleTileMapScript.WIDTH and tile_map.is_water_cell(cx_n + 1, 0):
				_emit_bank_span(st_cliff, Vector3(n_xb, 0.0, map_z0 - 52.0), Vector3(n_xb, 0.0, map_z0), n_y, by0, Vector3(1, 0, 0), uv_stone_a)

		# Weld every West border row (cz = 0 .. wz_bay-1) smoothly west into the alpine backdrop
		for cz_w in range(0, wz_bay):
			var r_za := map_z0 + float(cz_w) * cs
			var r_zb := r_za + cs
			var r_lv := tile_map.get_height(0, cz_w)
			var r_y := IsleTileMapScript.tier_y(r_lv)
			var r_col := rock_col_b if tile_map.get_ground(0, cz_w) == IsleTileMapScript.Ground.ROCK_SHORE else g_col_b
			_emit_grass_quad(st_grass, map_x0 - ext, map_x0, r_za, r_zb, r_y, r_col)
			var next_lv := tile_map.get_height(0, cz_w + 1) if cz_w + 1 < IsleTileMapScript.HEIGHT else 0
			if next_lv < r_lv:
				var ny_w := IsleTileMapScript.tier_y(next_lv) if (cz_w + 1 < IsleTileMapScript.HEIGHT and not tile_map.is_water_cell(0, cz_w + 1)) else by0
				_emit_cliff_span(st_cliff, Vector3(map_x0, 0.0, r_zb), Vector3(map_x0 - 52.0, 0.0, r_zb), r_y, ny_w, Vector3(0, 0, 1), uv_lip, uv_earth, uv_earth_deep)
			elif cz_w + 1 < IsleTileMapScript.HEIGHT and tile_map.is_water_cell(0, cz_w + 1):
				_emit_bank_span(st_cliff, Vector3(map_x0, 0.0, r_zb), Vector3(map_x0 - 52.0, 0.0, r_zb), r_y, by0, Vector3(0, 0, 1), uv_stone_a)

		# Organic L4 northern alpine step beyond N ridge (stopping cleanly west of eastern sea headland!)
		var n_step_end_x := minf(x_n_bay - 14.0, map_x1 - 24.0)
		if n_step_end_x > map_x0 - 30.0:
			_emit_grass_quad(st_grass, map_x0 - ext, n_step_end_x, map_z0 - ext, map_z0 - 15.0, y4_b, g_col_b)
			var bx_s := map_x0 - 44.0
			while bx_s < n_step_end_x:
				var bx_s1 := minf(bx_s + 14.0, n_step_end_x)
				var b_jog := float(posmod(int(absf(bx_s * 11.0)), 3)) * 1.35
				var z_lip_b := map_z0 - 15.0 + b_jog
				if b_jog > 0.1:
					_emit_grass_quad(st_grass, bx_s, bx_s1, map_z0 - 15.0, z_lip_b, y4_b, g_col_b)
				_emit_cliff_span(st_cliff, Vector3(bx_s1, 0.0, z_lip_b), Vector3(bx_s, 0.0, z_lip_b), y4_b, y3_b, Vector3(0, 0, 1), uv_lip, uv_earth, uv_earth_deep)
				bx_s = bx_s1
			_emit_cliff_span(st_cliff, Vector3(n_step_end_x, 0.0, map_z0 - ext * 0.5), Vector3(n_step_end_x, 0.0, map_z0 - 15.0), y4_b, y3_b, Vector3(1, 0, 0), uv_lip, uv_earth, uv_earth_deep)

		# Sculpted alpine peaks framing ONLY North & West (leaving East & South open ocean bay!)
		var emit_bay_peak := func(pcx: float, pcz: float, base_rx: float, base_rz: float, base_y: float, total_h: float, tiers: int) -> void:
			var prev_y := base_y
			for ti in range(tiers):
				var frac0 := float(ti) / float(tiers)
				var frac1 := float(ti + 1) / float(tiers)
				var shrink := lerpf(1.0, 0.30, pow(frac0, 0.85))
				var rx_t := maxf(4.0, base_rx * shrink)
				var rz_t := maxf(4.0, base_rz * shrink)
				var top_y := base_y + total_h * frac1
				var is_summit := (ti >= tiers - 1)
				var tier_lip := uv_summit_b if (is_summit or (is_winter and ti >= tiers - 2)) else uv_lip
				var tier_wall := uv_stone_a if (ti >= 1) else uv_earth
				var tier_top_col := rock_col_b if (is_summit and not is_winter) else g_col_b
				_emit_grass_quad(st_grass, pcx - rx_t, pcx + rx_t, pcz - rz_t, pcz + rz_t, top_y, tier_top_col)
				_emit_cliff_span(st_cliff, Vector3(pcx - rx_t, 0.0, pcz - rz_t), Vector3(pcx + rx_t, 0.0, pcz - rz_t), top_y, prev_y, Vector3(0, 0, -1), tier_lip, tier_wall, uv_earth_deep, uv_stone_b, Vector2(-1.0, -1.0), true, true)
				_emit_cliff_span(st_cliff, Vector3(pcx + rx_t, 0.0, pcz + rz_t), Vector3(pcx - rx_t, 0.0, pcz + rz_t), top_y, prev_y, Vector3(0, 0, 1), tier_lip, tier_wall, uv_earth_deep, uv_stone_b, Vector2(-1.0, -1.0), true, true)
				_emit_cliff_span(st_cliff, Vector3(pcx - rx_t, 0.0, pcz + rz_t), Vector3(pcx - rx_t, 0.0, pcz - rz_t), top_y, prev_y, Vector3(-1, 0, 0), tier_lip, tier_wall, uv_earth_deep, uv_stone_b, Vector2(-1.0, -1.0), true, true)
				_emit_cliff_span(st_cliff, Vector3(pcx + rx_t, 0.0, pcz - rz_t), Vector3(pcx + rx_t, 0.0, pcz + rz_t), top_y, prev_y, Vector3(1, 0, 0), tier_lip, tier_wall, uv_earth_deep, uv_stone_b, Vector2(-1.0, -1.0), true, true)
				prev_y = top_y

		# West alpine mountain sierra behind the western pine rows
		emit_bay_peak.call(map_x0 - 38.0, -56.0, 16.0, 18.0, y3_b, 22.0, 4)
		emit_bay_peak.call(map_x0 - 35.0, -20.0, 15.0, 17.0, y3_b, 26.0, 5)
		emit_bay_peak.call(map_x0 - 40.0,  16.0, 17.0, 18.0, y3_b, 24.0, 4)
		emit_bay_peak.call(map_x0 - 36.0,  42.0, 14.0, 14.0, y3_b, 17.0, 4)
		# North alpine mountain range behind the northern pine forest (tapering down toward East bay)
		emit_bay_peak.call(-76.0, map_z0 - 34.0, 24.0, 14.0, y4_b, 22.0, 5)
		emit_bay_peak.call(-20.0, map_z0 - 36.0, 26.0, 14.0, y4_b, 25.0, 5)
		emit_bay_peak.call( 34.0, map_z0 - 34.0, 22.0, 13.0, y4_b, 18.0, 4)

		# Distant picturesque sea-stacks far out in the East ocean bay (South stays 100% open!)
		var bay_stacks: Array[Array] = [
			[map_x1 + 32.0, -28.0, 10.5, 8.0, 1.25],
			[map_x1 + 28.0,  34.0,  9.5, 7.2, 1.10],
		]
		for bstk in bay_stacks:
			var sx_b := float(bstk[0])
			var sz_b := float(bstk[1])
			var srx_b := float(bstk[2])
			var srz_b := float(bstk[3])
			var sh_b := float(bstk[4])
			_emit_grass_quad(st_grass, sx_b - srx_b, sx_b + srx_b, sz_b - srz_b, sz_b + srz_b, sh_b, g_col_b)
			_emit_cliff_span(st_cliff, Vector3(sx_b - srx_b, 0.0, sz_b - srz_b), Vector3(sx_b + srx_b, 0.0, sz_b - srz_b), sh_b, by0, Vector3(0, 0, -1), uv_lip, uv_stone_a, uv_earth_deep)
			_emit_cliff_span(st_cliff, Vector3(sx_b + srx_b, 0.0, sz_b + srz_b), Vector3(sx_b - srx_b, 0.0, sz_b + srz_b), sh_b, by0, Vector3(0, 0, 1), uv_lip, uv_stone_a, uv_earth_deep)
			_emit_cliff_span(st_cliff, Vector3(sx_b - srx_b, 0.0, sz_b + srz_b), Vector3(sx_b - srx_b, 0.0, sz_b - srz_b), sh_b, by0, Vector3(-1, 0, 0), uv_lip, uv_stone_a, uv_earth_deep)
			_emit_cliff_span(st_cliff, Vector3(sx_b + srx_b, 0.0, sz_b - srz_b), Vector3(sx_b + srx_b, 0.0, sz_b + srz_b), sh_b, by0, Vector3(1, 0, 0), uv_lip, uv_stone_a, uv_earth_deep)
	elif has_north_ridge:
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

		# Gently stepped L4 distant mountain backdrop hills beyond N border (staggered organically so zero ruler-straight cliff line!)
		var y4 := y3 + IsleTileMapScript.LAYER_HEIGHT_M
		_emit_grass_quad(st_grass, map_x0 - ext, map_x1 + ext, map_z0 - ext, map_z0 - 14.0, y4, g_col)
		var n_seg_x := map_x0 - 44.0
		while n_seg_x < map_x1 + 44.0:
			var n_seg_x1 := minf(n_seg_x + 14.0, map_x1 + 44.0)
			var n_jog := float(posmod(int(absf(n_seg_x * 13.0)), 3)) * 1.4
			var z_lip := map_z0 - 14.0 + n_jog
			if n_jog > 0.1:
				_emit_grass_quad(st_grass, n_seg_x, n_seg_x1, map_z0 - 14.0, z_lip, y4, g_col)
			_emit_cliff_span(st_cliff, Vector3(n_seg_x1, 0.0, z_lip), Vector3(n_seg_x, 0.0, z_lip), y4, y3, Vector3(0, 0, 1), uv_lip, uv_earth, uv_earth_deep)
			n_seg_x = n_seg_x1

		# Sculpted towering voxel-terrace alpine mountain massifs encircling W / N / E ridges & SW / SE fjord headlands!
		# Placed cleanly BEHIND the 3 outer horizon pine columns (18m+ outside map bounds) using staggered foothill spurs so zero straight wall or buried trees!
		var uv_summit_cap := _ramp_uv("wall_cream" if is_winter else "stone_warm")
		var emit_alpine_peak := func(pcx: float, pcz: float, base_rx: float, base_rz: float, base_y: float, total_h: float, tiers: int) -> void:
			var prev_y := base_y
			for ti in range(tiers):
				var frac0 := float(ti) / float(tiers)
				var frac1 := float(ti + 1) / float(tiers)
				var shrink := lerpf(1.0, 0.30, pow(frac0, 0.85))
				var rx_t := maxf(4.0, base_rx * shrink)
				var rz_t := maxf(4.0, base_rz * shrink)
				var top_y := base_y + total_h * frac1
				var is_summit := (ti >= tiers - 1)
				var tier_lip := uv_summit_cap if (is_summit or (is_winter and ti >= tiers - 2)) else uv_lip
				var tier_wall := uv_stone_a if (ti >= 1) else uv_earth
				var tier_top_col := rock_col if (is_summit and not is_winter) else g_col
				_emit_grass_quad(st_grass, pcx - rx_t, pcx + rx_t, pcz - rz_t, pcz + rz_t, top_y, tier_top_col)
				_emit_cliff_span(st_cliff, Vector3(pcx - rx_t, 0.0, pcz - rz_t), Vector3(pcx + rx_t, 0.0, pcz - rz_t), top_y, prev_y, Vector3(0, 0, -1), tier_lip, tier_wall, uv_earth_deep, uv_stone_b, Vector2(-1.0, -1.0), true, true)
				_emit_cliff_span(st_cliff, Vector3(pcx + rx_t, 0.0, pcz + rz_t), Vector3(pcx - rx_t, 0.0, pcz + rz_t), top_y, prev_y, Vector3(0, 0, 1), tier_lip, tier_wall, uv_earth_deep, uv_stone_b, Vector2(-1.0, -1.0), true, true)
				_emit_cliff_span(st_cliff, Vector3(pcx - rx_t, 0.0, pcz + rz_t), Vector3(pcx - rx_t, 0.0, pcz - rz_t), top_y, prev_y, Vector3(-1, 0, 0), tier_lip, tier_wall, uv_earth_deep, uv_stone_b, Vector2(-1.0, -1.0), true, true)
				_emit_cliff_span(st_cliff, Vector3(pcx + rx_t, 0.0, pcz - rz_t), Vector3(pcx + rx_t, 0.0, pcz + rz_t), top_y, prev_y, Vector3(1, 0, 0), tier_lip, tier_wall, uv_earth_deep, uv_stone_b, Vector2(-1.0, -1.0), true, true)
				prev_y = top_y

		# West towering sierra (staggered behind outer pine columns at map_x0 - 20..-36m so all 3 outer pine rows stand unobstructed!)
		emit_alpine_peak.call(map_x0 - 38.0, -48.0, 16.0, 18.0, y3, 21.0, 4)
		emit_alpine_peak.call(map_x0 - 34.0, -16.0, 14.0, 16.0, y3, 25.0, 5)
		emit_alpine_peak.call(map_x0 - 40.0,  14.0, 18.0, 20.0, y3, 30.0, 5)
		emit_alpine_peak.call(map_x0 - 35.0,  46.0, 14.0, 16.0, y3, 24.0, 4)
		emit_alpine_peak.call(map_x0 - 37.0,  74.0, 15.0, 16.0, y3, 20.0, 4)
		# East towering sierra (staggered behind outer pine columns at map_x1 + 20..+36m!)
		emit_alpine_peak.call(map_x1 + 38.0, -50.0, 16.0, 18.0, y3, 22.0, 4)
		emit_alpine_peak.call(map_x1 + 34.0, -18.0, 14.0, 16.0, y3, 26.0, 5)
		emit_alpine_peak.call(map_x1 + 40.0,  12.0, 18.0, 20.0, y3, 31.0, 5)
		emit_alpine_peak.call(map_x1 + 35.0,  44.0, 14.0, 16.0, y3, 25.0, 4)
		emit_alpine_peak.call(map_x1 + 37.0,  72.0, 15.0, 16.0, y3, 21.0, 4)
		# North layered alpine summits rising prominently behind the northern pine forest (map_z0 - 22..-42m)
		emit_alpine_peak.call(-74.0, map_z0 - 34.0, 22.0, 13.0, y4, 19.0, 4)
		emit_alpine_peak.call(-14.0, map_z0 - 36.0, 26.0, 14.0, y4, 25.0, 5)
		emit_alpine_peak.call( 48.0, map_z0 - 35.0, 24.0, 13.0, y4, 22.0, 4)
		emit_alpine_peak.call( 96.0, map_z0 - 32.0, 20.0, 12.0, y4, 17.0, 4)

		# South horizon stays open deep lake water so the north-looking orthographic camera never
		# clips through foreground islets or fjord peaks along the bottom of the viewport.
	else:
		# Ocean Island & Mystery Tour Islets: seamless infinite water on all 4 sides!
		emit_water_rect.call(map_x0 - ext, map_x1 + ext, map_z0 - ext, map_z0)
		emit_water_rect.call(map_x0 - ext, map_x1 + ext, map_z1, map_z1 + ext)
		emit_water_rect.call(map_x0 - ext, map_x0, map_z0, map_z1)
		emit_water_rect.call(map_x1, map_x1 + ext, map_z0, map_z1)

		# Distant scenic reef sea-stack islets along W/E/N horizons (south stays open ocean for camera clearance!)
		var g_col_i := Color(1.0, 1.0, 1.0, 1.0)
		var sea_stacks: Array[Array] = [
			[map_x0 - 28.0, -44.0, 9.0, 7.0, 1.05],
			[map_x0 - 34.0, 38.0, 11.0, 8.0, 1.25],
			[map_x1 + 30.0, -32.0, 10.0, 7.5, 1.15],
			[map_x1 + 26.0, 52.0, 8.5, 6.5, 0.95],
			[-48.0, map_z0 - 26.0, 14.0, 8.0, 1.35],
			[56.0, map_z0 - 30.0, 12.0, 7.5, 1.20],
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

	st_water.index()
	_horizon_water_mi.material_override = mat_water
	_horizon_water_mi.mesh = st_water.commit()

	st_grass.index()
	_horizon_ground_mi.material_override = mat_ground
	_horizon_ground_mi.mesh = st_grass.commit()

	st_cliff.index()
	_horizon_cliff_mi.material_override = mat_cliff
	_horizon_cliff_mi.mesh = st_cliff.commit()


var _capture_restore_chunks: Array[Dictionary] = []
var _capture_requests: Dictionary = {} # Ticket -> pending acres of the resident camera.


func _on_capture_frame_post_draw() -> void:
	for chunk in _capture_restore_chunks:
		var rn: Node3D = chunk.get("root", null) as Node3D
		if rn != null and is_instance_valid(rn) and not bool(chunk.get("visible", false)):
			rn.visible = false
	_capture_restore_chunks.clear()


func _exit_tree() -> void:
	_capture_requests.clear()
	_cancel_stream_build()
	if RenderingServer.frame_post_draw.is_connected(_on_capture_frame_post_draw):
		RenderingServer.frame_post_draw.disconnect(_on_capture_frame_post_draw)
	_capture_restore_chunks.clear()


func stash_active_chunks_for_map() -> Dictionary:
	## Detaches currently mounted acre chunks & GPU textures without freeing them so temporary excursions
	## (e.g., Public Harbor trips) can restore main-island terrain in <1ms instead of rebuilding 25 acres.
	if tile_map == null or _chunks.is_empty():
		return {}
	_capture_requests.clear()
	_window_missing.clear()
	_capture_restore_chunks.clear()
	_cancel_stream_build()
	var saved_chunks := _chunks.duplicate()
	for ak in saved_chunks.keys():
		var cd: Dictionary = saved_chunks[ak] as Dictionary
		var r: Node3D = cd.get("root", null) as Node3D
		if r != null and is_instance_valid(r) and r.get_parent() == self:
			remove_child(r)
	_chunks.clear()
	var stash := {
		"map_id": tile_map.get_instance_id(),
		"map_epoch": tile_map.reset_epoch,
		"terrain_rev": tile_map.terrain_revision,
		"season_id": current_season_id,
		"snow_cover": current_snow_cover,
		"active_center_acre": _active_center_acre,
		"active_radius": _active_radius,
		"clean_chunk_count": _clean_chunk_count,
		"dirty_chunk_count": _dirty_chunk_count,
		"chunks": saved_chunks,
		"grid_data_bytes": _grid_data_bytes.duplicate(),
		"grid_data_img": _grid_data_img,
		"grid_data_tex": grid_data_tex,
		"water_depth_levels": _water_depth_levels.duplicate(),
		"water_depth_bytes": _water_depth_bytes.duplicate(),
		"water_depth_dist": _water_depth_dist.duplicate(),
		"water_depth_img": _water_depth_img,
		"water_depth_tex": water_depth_tex,
		"water_bank_mask_bytes": _water_bank_mask_bytes.duplicate(),
		"water_bank_mask_img": _water_bank_mask_img,
		"water_bank_mask_tex": water_bank_mask_tex,
	}
	_clean_chunk_count = 0
	_dirty_chunk_count = 0
	_active_center_acre = Vector2i(-99, -99)
	# Allocate fresh GPU textures for the incoming map so stashed textures stay untouched.
	grid_data_tex = null
	_grid_data_img = null
	_grid_data_bytes = PackedByteArray()
	water_depth_tex = null
	_water_depth_img = null
	_water_depth_levels = PackedByteArray()
	_water_depth_bytes = PackedByteArray()
	water_bank_mask_tex = null
	_water_bank_mask_img = null
	_water_bank_mask_bytes = PackedByteArray()
	reset_predictive_pregen()
	return stash


func restore_stashed_chunks_for_map(stash: Dictionary) -> bool:
	if stash.is_empty() or tile_map == null:
		return false
	if int(stash.get("map_id", 0)) != tile_map.get_instance_id() \
		or int(stash.get("map_epoch", -1)) != tile_map.reset_epoch \
		or int(stash.get("terrain_rev", -1)) != tile_map.terrain_revision \
		or String(stash.get("season_id", "")) != current_season_id \
		or not is_equal_approx(float(stash.get("snow_cover", -99.0)), current_snow_cover):
		free_stashed_chunks(stash)
		return false
	var saved_chunks: Dictionary = stash.get("chunks", {}) as Dictionary
	if saved_chunks.is_empty():
		return false
	clear_all_chunks()
	for ak in saved_chunks.keys():
		var cd: Dictionary = saved_chunks[ak] as Dictionary
		var r: Node3D = cd.get("root", null) as Node3D
		if r == null or not is_instance_valid(r):
			free_stashed_chunks(stash)
			return false
	_chunks = saved_chunks
	for ak in _chunks.keys():
		var cd: Dictionary = _chunks[ak] as Dictionary
		var r: Node3D = cd.get("root", null) as Node3D
		if r.get_parent() == null:
			add_child(r)
		r.visible = true
	_active_center_acre = stash.get("active_center_acre", Vector2i(-99, -99)) as Vector2i
	_active_radius = int(stash.get("active_radius", 1))
	_clean_chunk_count = int(stash.get("clean_chunk_count", _chunks.size()))
	_dirty_chunk_count = int(stash.get("dirty_chunk_count", 0))
	_grid_data_bytes = stash.get("grid_data_bytes", PackedByteArray()) as PackedByteArray
	_grid_data_img = stash.get("grid_data_img", null) as Image
	grid_data_tex = stash.get("grid_data_tex", null) as ImageTexture
	_water_depth_levels = stash.get("water_depth_levels", PackedByteArray()) as PackedByteArray
	_water_depth_bytes = stash.get("water_depth_bytes", PackedByteArray()) as PackedByteArray
	_water_depth_dist = stash.get("water_depth_dist", PackedFloat32Array()) as PackedFloat32Array
	_water_depth_img = stash.get("water_depth_img", null) as Image
	water_depth_tex = stash.get("water_depth_tex", null) as ImageTexture
	_water_bank_mask_bytes = stash.get("water_bank_mask_bytes", PackedByteArray()) as PackedByteArray
	_water_bank_mask_img = stash.get("water_bank_mask_img", null) as Image
	water_bank_mask_tex = stash.get("water_bank_mask_tex", null) as ImageTexture
	_sync_pregen_map_binding(tile_map.get_instance_id(), tile_map.reset_epoch)
	_bind_grid_textures()
	stash.clear()
	return true


static func free_stashed_chunks(stash: Dictionary) -> void:
	if stash.is_empty():
		return
	var saved_chunks: Dictionary = stash.get("chunks", {}) as Dictionary
	for ak in saved_chunks.keys():
		var cd: Dictionary = saved_chunks[ak] as Dictionary
		var r: Node3D = cd.get("root", null) as Node3D
		if r != null and is_instance_valid(r):
			r.queue_free()
	stash.clear()


func clear_all_chunks() -> void:
	_capture_requests.clear()
	_window_missing.clear()
	_capture_restore_chunks.clear()
	for ak in _chunks.keys():
		var cd: Dictionary = _chunks[ak] as Dictionary
		var r: Node3D = cd.get("root", null) as Node3D
		if r != null and is_instance_valid(r):
			r.queue_free()
	_chunks.clear()
	_clean_chunk_count = 0
	_dirty_chunk_count = 0
	_active_center_acre = Vector2i(-99, -99)
	reset_predictive_pregen()


func _current_season_sig() -> String:
	return _mesh_season_bucket()


func _invalidate_chunk_visuals(key: Vector2i) -> void:
	## Clears stale visual meshes on a cached chunk while preserving physics colliders for off-screen walking.
	if not _chunks.has(key):
		return
	var cd: Dictionary = _chunks[key] as Dictionary
	var g_mi: MeshInstance3D = cd.get("grass_mi", null) as MeshInstance3D
	if g_mi != null and is_instance_valid(g_mi):
		g_mi.mesh = null
	var c_mi: MeshInstance3D = cd.get("cliff_mi", null) as MeshInstance3D
	if c_mi != null and is_instance_valid(c_mi):
		c_mi.mesh = null
	var w_mi: MeshInstance3D = cd.get("water_mi", null) as MeshInstance3D
	if w_mi != null and is_instance_valid(w_mi):
		w_mi.mesh = null
	var m_mi: MeshInstance3D = cd.get("mist_mi", null) as MeshInstance3D
	if m_mi != null and is_instance_valid(m_mi):
		m_mi.mesh = null
	cd["season_sig"] = ""
	cd["season_code"] = -1
	cd["terrain_rev"] = -1
	if bool(cd.get("clean", false)):
		cd["clean"] = false
		_clean_chunk_count = maxi(0, _clean_chunk_count - 1)
	if not bool(cd.get("dirty", false)):
		cd["dirty"] = true
		_dirty_chunk_count += 1
	_pregen_complete_valid = false


func _is_chunk_ready(key: Vector2i, cur_s_code: int, cur_map_id: int, cur_map_epoch: int) -> bool:
	if not _chunks.has(key):
		return false
	var cd: Dictionary = _chunks[key] as Dictionary
	if bool(cd.get("dirty", false)):
		return false
	if int(cd.get("season_code", -1)) != cur_s_code:
		return false
	if int(cd.get("map_id", 0)) != cur_map_id or int(cd.get("map_epoch", -1)) != cur_map_epoch:
		return false
	return true


func is_chunk_ready(acre: Vector2i) -> bool:
	if tile_map == null:
		return false
	return _is_chunk_ready(acre, _mesh_season_code(), tile_map.get_instance_id(), tile_map.reset_epoch)


func _sync_pregen_map_binding(cur_map_id: int, cur_map_epoch: int) -> void:
	_capture_requests.clear()
	_window_missing.clear()
	_cancel_stream_build()
	_pregen_map_id = cur_map_id
	_pregen_map_epoch = cur_map_epoch
	_pregen_has_last_pos = false
	_pregen_last_cur_pos = Vector3.ZERO
	_pregen_last_dir_xz = Vector2.ZERO
	_pregen_last_look_acre = Vector2i(-99, -99)
	_pregen_cooldown_frames = 0
	_pregen_complete_valid = false
	_clean_chunk_count = 0
	_dirty_chunk_count = 0
	var cur_s_code := _mesh_season_code()
	for ak in _chunks.keys():
		var key := ak as Vector2i
		var cd: Dictionary = _chunks[key] as Dictionary
		if _is_chunk_ready(key, cur_s_code, cur_map_id, cur_map_epoch):
			cd["clean"] = true
			cd["dirty"] = false
			_clean_chunk_count += 1
		else:
			cd["clean"] = false
			cd["dirty"] = true
			_dirty_chunk_count += 1


func rebind_unchanged_map_epoch() -> void:
	## Rebinds clean cached chunks to tile_map.reset_epoch when the caller verified
	## terrain arrays, ramps, bridges, and biome are byte-identical across re-generation.
	if tile_map == null:
		return
	var cur_map_id := tile_map.get_instance_id()
	var cur_map_epoch := tile_map.reset_epoch
	for ak in _chunks.keys():
		var cd: Dictionary = _chunks[ak] as Dictionary
		if int(cd.get("map_id", 0)) == cur_map_id and not bool(cd.get("dirty", false)):
			cd["map_epoch"] = cur_map_epoch
			cd["terrain_rev"] = tile_map.terrain_revision
	_sync_pregen_map_binding(cur_map_id, cur_map_epoch)


func reset_predictive_pregen(reset_telemetry: bool = false) -> void:
	_cancel_stream_build()
	_pregen_has_last_pos = false
	_pregen_last_cur_pos = Vector3.ZERO
	_pregen_last_dir_xz = Vector2.ZERO
	_pregen_last_look_acre = Vector2i(-99, -99)
	_pregen_cooldown_frames = 0
	_pregen_complete_valid = false
	_pregen_complete_cur_acre = Vector2i(-99, -99)
	_pregen_complete_look_acre = Vector2i(-99, -99)
	_pregen_complete_radius = -1
	_pregen_complete_season_code = -1
	_pregen_complete_terrain_rev = -1
	_pregen_map_id = tile_map.get_instance_id() if tile_map != null else 0
	_pregen_map_epoch = tile_map.reset_epoch if tile_map != null else -1
	if reset_telemetry:
		_max_slice_us = 0
		_last_slice_us = 0
		_cancelled_builds = 0
		_last_prepare_us = 0
		_last_commit_us = 0
		pregen_total_builds = 0
		pregen_total_build_ms = 0.0
		pregen_last_build_ms = 0.0
		pregen_max_build_ms = 0.0
		pregen_last_built_acre = Vector2i(-1, -1)
		pregen_teleport_resets = 0
		pregen_guard_skips = 0


func invalidate_acre(ax: int, az: int, rebuild_if_visible: bool = true) -> void:
	if ax < 0 or ax >= IsleTileMapScript.ACRES_X or az < 0 or az >= IsleTileMapScript.ACRES_Z:
		return
	_pregen_complete_valid = false
	var key := Vector2i(ax, az)
	if _stream_build != null and _stream_build.key == key:
		_cancel_stream_build()
	if not _chunks.has(key):
		return
	var cd: Dictionary = _chunks[key] as Dictionary
	if rebuild_if_visible and bool(cd.get("visible", false)):
		rebuild_acre(ax, az)
	else:
		_invalidate_chunk_visuals(key)


func invalidate_acres(acres: Array, rebuild_if_visible: bool = true) -> void:
	_pregen_complete_valid = false
	for ac_v in acres:
		if ac_v is Vector2i:
			var ac := ac_v as Vector2i
			invalidate_acre(ac.x, ac.y, rebuild_if_visible)


func invalidate_hidden_chunks() -> void:
	_pregen_complete_valid = false
	for ak in _chunks.keys():
		var a := ak as Vector2i
		if not bool((_chunks[a] as Dictionary).get("visible", false)):
			_invalidate_chunk_visuals(a)


func is_predictive_pregen_in_cooldown() -> bool:
	return _pregen_cooldown_frames > 0


func get_predictive_lookahead_state() -> Dictionary:
	return {
		"has_last_pos": _pregen_has_last_pos,
		"last_dir_xz": _pregen_last_dir_xz,
		"last_look_acre": _pregen_last_look_acre,
		"lookahead_m": PREGEN_DEFAULT_LOOKAHEAD_M,
		"in_cooldown": _pregen_cooldown_frames > 0,
		"cooldown_frames": _pregen_cooldown_frames,
	}


func get_pregen_stats() -> Dictionary:
	return {
		"capture_requests": _capture_requests.size(),
		"window_missing": _window_missing.size(),
		"window_age_us": Time.get_ticks_usec() - _window_requested_us if not _window_missing.is_empty() else 0,
		"pending_acre": _stream_build.key if _stream_build != null else Vector2i(-1, -1),
		"pending_age_us": Time.get_ticks_usec() - _stream_build.started_us if _stream_build != null else 0,
		"max_slice_us": _max_slice_us,
		"last_slice_us": _last_slice_us,
		"last_prepare_us": _last_prepare_us,
		"last_commit_us": _last_commit_us,
		"cancelled_builds": _cancelled_builds,
		"total_builds": pregen_total_builds,
		"total_build_ms": pregen_total_build_ms,
		"last_build_ms": pregen_last_build_ms,
		"max_build_ms": pregen_max_build_ms,
		"last_built_acre": pregen_last_built_acre,
		"last_look_acre": _pregen_last_look_acre,
		"last_dir_xz": _pregen_last_dir_xz,
		"teleport_resets": pregen_teleport_resets,
		"guard_skips": pregen_guard_skips,
		"cooldown_frames": _pregen_cooldown_frames,
		"clean_chunks": _clean_chunk_count,
		"dirty_chunks": _dirty_chunk_count,
		"cached_chunks": _chunks.size(),
		"active_chunks": get_active_acre_count(),
	}


func step_predictive_pregen(
	cur_world_pos: Vector3,
	desired_world_pos: Vector3,
	window_radius: int,
	lookahead_m: float = PREGEN_DEFAULT_LOOKAHEAD_M,
	max_builds_per_frame: int = 1,
	budget_us: int = STREAM_BUDGET_US
) -> Dictionary:
	## Progressively prebuilds at most 1 missing/stale terrain chunk per frame along the live camera heading.
	## Preserves O(1) zero-allocation fast returns when stationary (< 0.15m) or when the predicted window is ready.
	if tile_map == null:
		return _PREGEN_NOOP_NO_MAP
	var cur_map_id := tile_map.get_instance_id()
	var cur_map_epoch := tile_map.reset_epoch
	if _pregen_map_id != cur_map_id or _pregen_map_epoch != cur_map_epoch:
		_sync_pregen_map_binding(cur_map_id, cur_map_epoch)

	if not _window_missing.is_empty():
		return _PREGEN_NOOP_BUDGET
	# 1. Teleport / snap jump guard (> 24m single-frame jump hands off to set_active_window sync fallback)
	if _pregen_has_last_pos:
		var jdx := cur_world_pos.x - _pregen_last_cur_pos.x
		var jdz := cur_world_pos.z - _pregen_last_cur_pos.z
		if jdx * jdx + jdz * jdz > PREGEN_TELEPORT_JUMP_M * PREGEN_TELEPORT_JUMP_M:
			_pregen_complete_valid = false
			_pregen_cooldown_frames = 0
			_pregen_last_dir_xz = Vector2.ZERO
			_pregen_last_look_acre = Vector2i(-99, -99)
			_pregen_last_cur_pos = cur_world_pos
			pregen_teleport_resets += 1
			_cancel_stream_build()
			return _PREGEN_NOOP_TELEPORT
	_pregen_last_cur_pos = cur_world_pos
	_pregen_has_last_pos = true

	# 2. Stationary O(1) zero-allocation fast path
	var dx := desired_world_pos.x - cur_world_pos.x
	var dz := desired_world_pos.z - cur_world_pos.z
	var dist_sq := dx * dx + dz * dz
	if dist_sq < PREGEN_IDLE_DEADZONE_M * PREGEN_IDLE_DEADZONE_M:
		_cancel_stream_build()
		return _PREGEN_NOOP_IDLE

	# 3. Strict per-frame build budget (<= 1) & complex-acre frame-time guard
	var budget := clampi(max_builds_per_frame, 0, PREGEN_MAX_BUILDS_HARD_CAP)
	if budget <= 0 or budget_us <= 0:
		return _PREGEN_NOOP_BUDGET
	if _pregen_cooldown_frames > 0:
		_pregen_cooldown_frames -= 1
		pregen_guard_skips += 1
		return _PREGEN_NOOP_GUARD

	# 4. O(1) full-map readiness fast path (all 42 acres built & clean for current map/season)
	var cur_s_code := _mesh_season_code()
	var cur_t_rev := tile_map.terrain_revision
	if _dirty_chunk_count == 0 and _clean_chunk_count >= IsleTileMapScript.ACRES_X * IsleTileMapScript.ACRES_Z:
		return _PREGEN_NOOP_COMPLETE

	# 5. Live heading & 15m lookahead (stateless: zero stale queue on sharp turns or reversals!)
	var inv_len := 1.0 / sqrt(dist_sq)
	var dir_x := dx * inv_len
	var dir_z := dz * inv_len
	_pregen_last_dir_xz = Vector2(dir_x, dir_z)
	var eff_look := maxf(0.0, lookahead_m)
	var look_x := cur_world_pos.x + dir_x * eff_look
	var look_z := cur_world_pos.z + dir_z * eff_look
	var eff_rad := maxi(1, window_radius)

	var cur_cell := IsleTileMapScript.world_to_cell(cur_world_pos.x, cur_world_pos.z)
	var cur_acre := IsleTileMapScript.cell_to_acre(cur_cell.x, cur_cell.y)
	var look_cell := IsleTileMapScript.world_to_cell(look_x, look_z)
	var look_acre := IsleTileMapScript.cell_to_acre(look_cell.x, look_cell.y)
	_pregen_last_look_acre = look_acre

	# 6. O(1) window-complete fast path (zero allocations when nothing is missing in current+lookahead window)
	if (
		_pregen_complete_valid
		and _pregen_complete_cur_acre == cur_acre
		and _pregen_complete_look_acre == look_acre
		and _pregen_complete_radius == eff_rad
		and _pregen_complete_season_code == cur_s_code
		and _pregen_complete_terrain_rev == cur_t_rev
	):
		_cancel_stream_build()
		return _PREGEN_NOOP_COMPLETE

	# 7. Allocation-free scalar candidate pick:
	#    Tier 0: missing/stale acres in lookahead window (closest to lookahead point first)
	#    Tier 1: missing/stale acres only in current zoom-radius window (closest to lookahead point first)
	var min_ax := maxi(0, mini(cur_acre.x, look_acre.x) - eff_rad)
	var max_ax := mini(IsleTileMapScript.ACRES_X - 1, maxi(cur_acre.x, look_acre.x) + eff_rad)
	var min_az := maxi(0, mini(cur_acre.y, look_acre.y) - eff_rad)
	var max_az := mini(IsleTileMapScript.ACRES_Z - 1, maxi(cur_acre.y, look_acre.y) + eff_rad)

	var best_ax := -1
	var best_az := -1
	var best_tier := 2
	var best_dist_sq := INF
	var acre_m := float(IsleTileMapScript.ACRE_SIZE) * IsleTileMapScript.TILE_SIZE_M

	for az in range(min_az, max_az + 1):
		var in_look_z := absi(az - look_acre.y) <= eff_rad
		var in_cur_z := absi(az - cur_acre.y) <= eff_rad
		if not in_look_z and not in_cur_z:
			continue
		var acre_cz := IsleTileMapScript.ORIGIN_Z + (float(az) + 0.5) * acre_m
		var dcz := acre_cz - look_z
		var dcz_sq := dcz * dcz
		for ax in range(min_ax, max_ax + 1):
			var in_look := in_look_z and (absi(ax - look_acre.x) <= eff_rad)
			var in_cur := in_cur_z and (absi(ax - cur_acre.x) <= eff_rad)
			if not in_look and not in_cur:
				continue
			var tier := 0 if in_look else 1
			if tier > best_tier:
				continue
			var key := Vector2i(ax, az)
			if _is_chunk_ready(key, cur_s_code, cur_map_id, cur_map_epoch):
				continue
			var acre_cx := IsleTileMapScript.ORIGIN_X + (float(ax) + 0.5) * acre_m
			var dcx := acre_cx - look_x
			var cand_d_sq := dcx * dcx + dcz_sq
			if tier < best_tier or cand_d_sq < best_dist_sq:
				best_tier = tier
				best_dist_sq = cand_d_sq
				best_ax = ax
				best_az = az

	if best_ax < 0:
		_cancel_stream_build()
		_pregen_complete_valid = true
		_pregen_complete_cur_acre = cur_acre
		_pregen_complete_look_acre = look_acre
		_pregen_complete_radius = eff_rad
		_pregen_complete_season_code = cur_s_code
		_pregen_complete_terrain_rev = cur_t_rev
		return _PREGEN_NOOP_COMPLETE

	var built_acre := Vector2i(best_ax, best_az)
	var done := _step_stream_build(built_acre, budget_us)
	if pregen_heavy_chunk_guard_ms > 0.0 and _last_slice_us > pregen_heavy_chunk_guard_ms * 1000.0:
		_pregen_cooldown_frames = 1
	if not done:
		return {"built": 0, "skipped_reason": "slicing", "acre": built_acre, "look_acre": look_acre, "tier": best_tier}
	var ms := last_acre_rebuild_ms
	pregen_total_builds += 1
	pregen_total_build_ms += ms
	pregen_last_build_ms = ms
	pregen_max_build_ms = maxf(pregen_max_build_ms, ms)
	pregen_last_built_acre = built_acre
	return {
		"built": 1,
		"skipped_reason": "",
		"acre": built_acre,
		"look_acre": look_acre,
		"ms": ms,
		"tier": best_tier,
	}


func set_active_window(center_acre: Vector2i, radius: int = 1, force: bool = false, stream: bool = false) -> int:
	var clamped_c := Vector2i(
		clampi(center_acre.x, 0, IsleTileMapScript.ACRES_X - 1),
		clampi(center_acre.y, 0, IsleTileMapScript.ACRES_Z - 1)
	)
	var cur_s_code := _mesh_season_code()
	var cur_map_id := tile_map.get_instance_id() if tile_map != null else 0
	var cur_map_epoch := tile_map.reset_epoch if tile_map != null else -1
	if tile_map != null and (_pregen_map_id != cur_map_id or _pregen_map_epoch != cur_map_epoch):
		_sync_pregen_map_binding(cur_map_id, cur_map_epoch)
	if not force and clamped_c == _active_center_acre and radius == _active_radius and not _chunks.is_empty():
		if (_dirty_chunk_count == 0 and _window_missing.is_empty()) or (stream and not _window_missing.is_empty()):
			return 0
	_active_center_acre = clamped_c
	_active_radius = maxi(1, radius)
	_window_missing.clear()
	_window_requested_us = Time.get_ticks_usec()
	_window_required = Rect2i()
	var built_count := 0
	for az in range(maxi(0, clamped_c.y - _active_radius), mini(IsleTileMapScript.ACRES_Z, clamped_c.y + _active_radius + 1)):
		for ax in range(maxi(0, clamped_c.x - _active_radius), mini(IsleTileMapScript.ACRES_X, clamped_c.x + _active_radius + 1)):
			var key := Vector2i(ax, az)
			if not _is_chunk_ready(key, cur_s_code, cur_map_id, cur_map_epoch):
				if stream:
					_window_missing.append(key)
					continue
				rebuild_acre(ax, az)
				built_count += 1
			if _chunks.has(key):
				_show_window_chunk(key)
	if _stream_build != null and not _window_missing.has(_stream_build.key):
		_cancel_stream_build()
	if _window_missing.is_empty():
		_hide_outside_window()
	return built_count


func _show_window_chunk(key: Vector2i) -> void:
	var cd: Dictionary = _chunks[key]
	cd.root.visible = true
	cd.visible = true


func _hide_outside_window() -> void:
	for key: Vector2i in _chunks:
		var delta := (key - _active_center_acre).abs()
		if maxi(delta.x, delta.y) > _active_radius:
			var cd: Dictionary = _chunks[key]
			cd.visible = false
			if not _capture_restore_chunks.has(cd):
				cd.root.visible = false


func has_pending_window() -> bool:
	return not _window_missing.is_empty()


func camera_ground_ready(focus: Vector3, half_span: Vector2, snap: bool = false) -> bool:
	# Hold the last complete camera transform if a newly exposed acre is still being prepared.
	var lo := IsleTileMapScript.world_to_cell(focus.x - half_span.x, focus.z - half_span.y)
	var hi := IsleTileMapScript.world_to_cell(focus.x + half_span.x, focus.z + half_span.y)
	var low := IsleTileMapScript.cell_to_acre(lo.x, lo.y)
	var high := IsleTileMapScript.cell_to_acre(hi.x, hi.y)
	_window_required = Rect2i(low, high - low + Vector2i.ONE)
	for i in range(_window_missing.size() - 1, -1, -1):
		var key := _window_missing[i]
		if not _window_required.has_point(key):
			continue
		if not snap:
			return false
		# Explicit snaps must update projection and hit testing before the caller returns.
		if not is_chunk_ready(key):
			rebuild_acre(key.x, key.y)
		_show_window_chunk(key)
		_window_missing.remove_at(i)
	if _window_missing.is_empty():
		_hide_outside_window()
	return true


func has_pending_capture() -> bool:
	return not _capture_requests.is_empty()


func cancel_capture(ticket: String) -> void:
	if _stream_build != null and _capture_requests.has(ticket) and _capture_requests[ticket].has(_stream_build.key):
		_cancel_stream_build()
	_capture_requests.erase(ticket)


func _step_capture_stream(budget_us: int) -> bool:
	for ticket: String in _capture_requests.keys():
		var missing: Array[Vector2i] = _capture_requests[ticket]
		while not missing.is_empty() and is_chunk_ready(missing.front()):
			missing.pop_front()
		if missing.is_empty():
			_capture_requests.erase(ticket)
			continue
		_step_stream_build(missing.front(), budget_us)
		return true
	return false


func step_camera_stream(budget_us: int = STREAM_BUDGET_US, capture_only: bool = false) -> bool:
	if (_window_missing.is_empty() and _capture_requests.is_empty()) or budget_us <= 0:
		return false
	if tile_map == null or _pregen_map_id != tile_map.get_instance_id() or _pregen_map_epoch != tile_map.reset_epoch:
		_cancel_stream_build()
		_window_missing.clear()
		_capture_requests.clear()
		return false
	if capture_only or _window_missing.is_empty():
		return _step_capture_stream(budget_us)
	var next := _window_missing[0]
	var best := INF
	for key in _window_missing:
		var score := key.distance_squared_to(_active_center_acre)
		if _window_required.has_point(key):
			score -= IsleTileMapScript.ACRES_X * IsleTileMapScript.ACRES_Z
		if score < best:
			best = score
			next = key
	# Give props time on alternate frames while only the outer buffer is missing.
	if best >= 0:
		if not _capture_requests.is_empty() and _step_capture_stream(budget_us):
			return true
		_yield_outer = not _yield_outer
		if _yield_outer:
			return false
	if is_chunk_ready(next) or _step_stream_build(next, budget_us):
		_show_window_chunk(next)
		_window_missing.erase(next)
		if _window_missing.is_empty():
			_hide_outside_window()
	return true


func ensure_route_ground(waypoints: Array[Vector3]) -> void:
	# Physics remains active off camera. Long walks must not stop at the last visible acre.
	if tile_map == null:
		return
	for point in waypoints:
		var cell := IsleTileMapScript.world_to_cell(point.x, point.z)
		var acre := IsleTileMapScript.cell_to_acre(cell.x, cell.y)
		if not _chunks.has(acre) and tile_map.in_bounds(cell.x, cell.y):
			var cd := _get_or_create_chunk(acre)
			_replace_colliders(acre, cd)
			cd.root.visible = false
			cd.visible = false
			_invalidate_chunk_visuals(acre)


func show_capture_ground(focus: Vector3, ticket: String) -> bool:
	# Recheck the resident's current footprint on each poll. Reveal the complete set for one draw.
	if tile_map == null:
		return false
	var cur_s_code := _mesh_season_code()
	var cur_map_id := tile_map.get_instance_id()
	var cur_map_epoch := tile_map.reset_epoch
	if _pregen_map_id != cur_map_id or _pregen_map_epoch != cur_map_epoch:
		_sync_pregen_map_binding(cur_map_id, cur_map_epoch)
	var first := IsleTileMapScript.world_to_cell(focus.x - 18, focus.z - 18)
	var last := IsleTileMapScript.world_to_cell(focus.x + 18, focus.z + 18)
	var missing: Array[Vector2i] = []
	var ready: Array[Dictionary] = []
	var low := IsleTileMapScript.cell_to_acre(maxi(0, first.x), maxi(0, first.y))
	var high := IsleTileMapScript.cell_to_acre(mini(last.x, IsleTileMapScript.WIDTH - 1), mini(last.y, IsleTileMapScript.HEIGHT - 1))
	for z in range(low.y, high.y + 1):
		for x in range(low.x, high.x + 1):
			var acre := Vector2i(x, z)
			if not _is_chunk_ready(acre, cur_s_code, cur_map_id, cur_map_epoch):
				missing.append(acre)
			else:
				ready.append(_chunks[acre])
	if not missing.is_empty():
		_capture_requests[ticket] = missing
		return false
	_capture_requests.erase(ticket)
	for chunk in ready:
		chunk.root.visible = true
		if not _capture_restore_chunks.has(chunk):
			_capture_restore_chunks.append(chunk)
	if not RenderingServer.frame_post_draw.is_connected(_on_capture_frame_post_draw):
		RenderingServer.frame_post_draw.connect(_on_capture_frame_post_draw, CONNECT_ONE_SHOT)
	return true


func get_active_acre_count() -> int:
	var cnt := 0
	for ak in _chunks.keys():
		if bool((_chunks[ak] as Dictionary).get("visible", false)):
			cnt += 1
	return cnt


func _cancel_stream_build() -> void:
	if _stream_build != null:
		_cancelled_builds += 1
		_stream_build = null


func has_stream_build() -> bool:
	return _stream_build != null


func _step_stream_build(key: Vector2i, budget_us: int) -> bool:
	var start := Time.get_ticks_usec()
	var season := _mesh_season_code()
	if _stream_build != null and not _stream_build.matches(key, tile_map, season):
		_cancel_stream_build()
	if _stream_build == null:
		_stream_build = AcreBuild.new(key, tile_map, season)
	var done := _advance_build(_stream_build, start + budget_us)
	_last_slice_us = Time.get_ticks_usec() - start
	_max_slice_us = maxi(_max_slice_us, _last_slice_us)
	if done:
		_last_prepare_us = _stream_build.prepare_us
		_last_commit_us = _stream_build.commit_us
		_stream_build = null
	return done


func rebuild_acre(ax: int, az: int) -> float:
	if tile_map == null or ax < 0 or ax >= IsleTileMapScript.ACRES_X or az < 0 or az >= IsleTileMapScript.ACRES_Z:
		return 0.0
	var cur_map_id := tile_map.get_instance_id()
	var cur_map_epoch := tile_map.reset_epoch
	if _pregen_map_id != cur_map_id or _pregen_map_epoch != cur_map_epoch:
		_sync_pregen_map_binding(cur_map_id, cur_map_epoch)
	var key := Vector2i(ax, az)
	if _stream_build != null and _stream_build.key == key:
		_cancel_stream_build()
	var build := AcreBuild.new(key, tile_map, _mesh_season_code())
	_advance_build(build, 0)
	return last_acre_rebuild_ms


func _get_or_create_chunk(key: Vector2i) -> Dictionary:
	var ax := key.x
	var az := key.y
	var cd: Dictionary = _chunks.get(key, {}) as Dictionary
	if cd.is_empty():
		var r := Node3D.new()
		r.name = "Acre_%d_%d" % [ax, az]
		add_child(r)
		if _horizon_skirt_root != null and is_instance_valid(_horizon_skirt_root):
			move_child(_horizon_skirt_root, get_child_count() - 1)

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
			"dirty": false, "clean": false, "season_sig": "", "season_code": -1,
			"map_id": 0, "map_epoch": -1, "terrain_rev": -1,
		}
		_chunks[key] = cd
	return cd


func _replace_colliders(key: Vector2i, cd: Dictionary) -> void:
	var x_start := key.x * IsleTileMapScript.ACRE_SIZE
	var z_start := key.y * IsleTileMapScript.ACRE_SIZE
	var lb_n: StaticBody3D = cd["land_body"] as StaticBody3D
	var wb_n: StaticBody3D = cd["water_body"] as StaticBody3D
	var cb_n: StaticBody3D = cd["cliff_body"] as StaticBody3D
	for b in [lb_n, wb_n, cb_n]:
		for ch in b.get_children():
			ch.free()
	for cz in range(z_start, z_start + IsleTileMapScript.ACRE_SIZE):
		_build_row_colliders(lb_n, wb_n, cb_n, x_start, x_start + IsleTileMapScript.ACRE_SIZE, cz)


func _advance_build(build: AcreBuild, deadline_us: int) -> bool:
	var start := Time.get_ticks_usec()
	if build.next_cell < IsleTileMapScript.ACRE_SIZE * IsleTileMapScript.ACRE_SIZE:
		_acre_has_grass = build.used[0]
		_acre_has_cliff = build.used[1]
		_acre_has_water = build.used[2]
		_acre_has_mist = build.used[3]
		_prepare_geometry(build, deadline_us)
		build.used = [_acre_has_grass, _acre_has_cliff, _acre_has_water, _acre_has_mist]
		var now := Time.get_ticks_usec()
		build.prepare_us += now - start
		if deadline_us > 0 and now >= deadline_us:
			return false
		start = now
	# SurfaceTool.index/commit and scene publication are indivisible. Check between surfaces.
	while build.meshes.size() < build.surfaces.size():
		var i := build.meshes.size()
		var surface := build.surfaces[i]
		var mesh: ArrayMesh
		if build.used[i]:
			surface.index()
			mesh = surface.commit()
		build.meshes.append(mesh)
		if deadline_us > 0 and Time.get_ticks_usec() >= deadline_us:
			build.commit_us += Time.get_ticks_usec() - start
			return false
	_publish_build(build)
	build.commit_us += Time.get_ticks_usec() - start
	last_acre_rebuild_ms = float(build.prepare_us + build.commit_us) / 1000.0
	return true


func _prepare_geometry(build: AcreBuild, deadline_us: int) -> void:
	var st_grass := build.surfaces[0]
	var st_cliff := build.surfaces[1]
	var st_water := build.surfaces[2]
	var st_mist := build.surfaces[3]
	var ax := build.key.x
	var az := build.key.y
	var is_winter := (current_snow_cover >= 0.45 or current_season_id == "winter")
	var uv_lip := _ramp_uv("wall_cream" if is_winter else ("fabric_ochre" if current_season_id == "autumn" else "foliage_meadow"))
	var uv_moss := _ramp_uv("wall_sky" if is_winter else ("wood_oak" if current_season_id == "autumn" else ("foliage_pine" if tile_map.is_lake() else "roof_moss_green")))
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

	@warning_ignore("integer_division")
	var first_row := z_start + build.next_cell / IsleTileMapScript.ACRE_SIZE
	var first_col := x_start + build.next_cell % IsleTileMapScript.ACRE_SIZE
	for cz in range(first_row, z_end):
		for cx in range(first_col if cz == first_row else x_start, x_end):
			if deadline_us > 0 and Time.get_ticks_usec() >= deadline_us:
				return
			build.next_cell += 1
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
				var g00 := _corner_l1_grass_weight(cx, cz)
				var g10 := _corner_l1_grass_weight(cx + 1, cz)
				var g01 := _corner_l1_grass_weight(cx, cz + 1)
				var g11 := _corner_l1_grass_weight(cx + 1, cz + 1)
				if w00 > 0.001 or w10 > 0.001 or w01 > 0.001 or w11 > 0.001 or g00 > 0.001 or g10 > 0.001 or g01 > 0.001 or g11 > 0.001:
					_emit_sloped_beach_foreshore(st_grass, x0, x1, z0, z1, y_top, w00, w10, w01, w11, Color(surf_col.r, surf_col.g, 0.0, surf_col.a), g00, g10, g01, g11)
					# Single non-overlapping swash underlay water quad for wet coastal sand cells (eliminates 3x coplanar Z-fighting!)
					if w00 > 0.5 or w10 > 0.5 or w01 > 0.5 or w11 > 0.5:
						var wy_sw := y_top - WATER_DROP
						_acre_has_water = true
						st_water.set_color(Color(0.0, 0.25, 0.0, 1.0))
						st_water.set_normal(Vector3.UP)
						st_water.set_uv(Vector2(0, 0)); st_water.add_vertex(Vector3(x0, wy_sw, z0))
						st_water.set_uv(Vector2(1, 0)); st_water.add_vertex(Vector3(x1, wy_sw, z0))
						st_water.set_uv(Vector2(1, 1)); st_water.add_vertex(Vector3(x1, wy_sw, z1))
						st_water.set_uv(Vector2(0, 0)); st_water.add_vertex(Vector3(x0, wy_sw, z0))
						st_water.set_uv(Vector2(1, 1)); st_water.add_vertex(Vector3(x1, wy_sw, z1))
						st_water.set_uv(Vector2(0, 1)); st_water.add_vertex(Vector3(x0, wy_sw, z1))
					continue

			var is_arch := _is_architectural_cell(cx, cz)
			var is_struct_arch := _is_structural_architectural_cell(cx, cz)
			var is_beach_tile := (g == IsleTileMapScript.Ground.BEACH or tile_map.get_path(cx, cz) == IsleTileMapScript.PathKind.SAND)
			var soft_bch_n := (not is_struct_arch and not is_beach_tile and _is_soft_beach_seam(cx, cz - 1, lv))
			var soft_bch_s := (not is_struct_arch and not is_beach_tile and _is_soft_beach_seam(cx, cz + 1, lv))
			var soft_bch_w := (not is_struct_arch and not is_beach_tile and _is_soft_beach_seam(cx - 1, cz, lv))
			var soft_bch_e := (not is_struct_arch and not is_beach_tile and _is_soft_beach_seam(cx + 1, cz, lv))

			# Soft beach seams weld watertight directly to the adjacent sloped L0 BEACH cell (no vertical cliff drop!)
			var drop_n := _neighbor_height_for_mesh(cx, cz - 1, lv) < lv and not soft_bch_n
			var drop_s := _neighbor_height_for_mesh(cx, cz + 1, lv) < lv and not soft_bch_s
			var drop_w := _neighbor_height_for_mesh(cx - 1, cz, lv) < lv and not soft_bch_w
			var drop_e := _neighbor_height_for_mesh(cx + 1, cz, lv) < lv and not soft_bch_e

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
			var eff_lip_uv := uv_stone_b if is_beach_tile else uv_lip
			_emit_chamfered_grass_poly(st_grass, x0, x1, z0, z1, y_top, c_nw, c_ne, c_se, c_sw, encoded_col)

			# Determine organic contour endpoint pins so curved corners & architectural tiles weld 100% watertight!
			var pin_n0 := drop_n and ((c_nw > 0.0) or _is_architectural_cell(cx - 1, cz) or _neighbor_height_for_mesh(cx - 1, cz, lv) < lv or _neighbor_height_for_mesh(cx - 1, cz - 1, lv) >= lv)
			var pin_n1 := drop_n and ((c_ne > 0.0) or _is_architectural_cell(cx + 1, cz) or _neighbor_height_for_mesh(cx + 1, cz, lv) < lv or _neighbor_height_for_mesh(cx + 1, cz - 1, lv) >= lv)
			var pin_s0 := drop_s and ((c_se > 0.0) or _is_architectural_cell(cx + 1, cz) or _neighbor_height_for_mesh(cx + 1, cz, lv) < lv or _neighbor_height_for_mesh(cx + 1, cz + 1, lv) >= lv)
			var pin_s1 := drop_s and ((c_sw > 0.0) or _is_architectural_cell(cx - 1, cz) or _neighbor_height_for_mesh(cx - 1, cz, lv) < lv or _neighbor_height_for_mesh(cx - 1, cz + 1, lv) >= lv)
			var pin_w0 := drop_w and ((c_sw > 0.0) or _is_architectural_cell(cx, cz + 1) or _neighbor_height_for_mesh(cx, cz + 1, lv) < lv or _neighbor_height_for_mesh(cx - 1, cz + 1, lv) >= lv)
			var pin_w1 := drop_w and ((c_nw > 0.0) or _is_architectural_cell(cx, cz - 1) or _neighbor_height_for_mesh(cx, cz - 1, lv) < lv or _neighbor_height_for_mesh(cx - 1, cz - 1, lv) >= lv)
			var pin_e0 := drop_e and ((c_ne > 0.0) or _is_architectural_cell(cx, cz - 1) or _neighbor_height_for_mesh(cx, cz - 1, lv) < lv or _neighbor_height_for_mesh(cx + 1, cz - 1, lv) >= lv)
			var pin_e1 := drop_e and ((c_se > 0.0) or _is_architectural_cell(cx, cz + 1) or _neighbor_height_for_mesh(cx, cz + 1, lv) < lv or _neighbor_height_for_mesh(cx + 1, cz + 1, lv) >= lv)

			# Classify gentle L1->L0 coastal transitions (meadow/path-to-beach / rock-shore berm & low lakeside banks) vs tall cliffs!
			var berm_n := drop_n and not is_struct_arch and not is_beach_tile and _is_gentle_coastal_step(cx, cz - 1, lv)
			var berm_s := drop_s and not is_struct_arch and not is_beach_tile and _is_gentle_coastal_step(cx, cz + 1, lv)
			var berm_w := drop_w and not is_struct_arch and not is_beach_tile and _is_gentle_coastal_step(cx - 1, cz, lv)
			var berm_e := drop_e and not is_struct_arch and not is_beach_tile and _is_gentle_coastal_step(cx + 1, cz, lv)

			var low_wat_n := drop_n and not is_arch and lv == 1 and tile_map.is_water_cell(cx, cz - 1)
			var low_wat_s := drop_s and not is_arch and lv == 1 and tile_map.is_water_cell(cx, cz + 1)
			var low_wat_w := drop_w and not is_arch and lv == 1 and tile_map.is_water_cell(cx - 1, cz)
			var low_wat_e := drop_e and not is_arch and lv == 1 and tile_map.is_water_cell(cx + 1, cz)

			if drop_n:
				if berm_n:
					var ny_b := IsleTileMapScript.tier_y(tile_map.get_height(cx, cz - 1))
					_emit_coastal_berm_skirt(st_grass, Vector3(x0 + c_nw, 0, z0), Vector3(x1 - c_ne, 0, z0), y_top, ny_b, Vector3(0, 0, -1), encoded_col, pin_n0, pin_n1)
				elif low_wat_n:
					if not is_beach_tile:
						_emit_water_bank_grass_skirt(st_grass, Vector3(x0 + c_nw, 0, z0), Vector3(x1 - c_ne, 0, z0), y_top, Vector3(0, 0, -1), encoded_col, pin_n0, pin_n1)
				elif not is_beach_tile:
					_emit_cliff_crest_grass_skirt(st_grass, Vector3(x0 + c_nw, 0, z0), Vector3(x1 - c_ne, 0, z0), y_top, Vector3(0, 0, -1), encoded_col, pin_n0 or is_arch, pin_n1 or is_arch)
			if drop_s:
				if berm_s:
					var sy_b := IsleTileMapScript.tier_y(tile_map.get_height(cx, cz + 1))
					_emit_coastal_berm_skirt(st_grass, Vector3(x1 - c_se, 0, z1), Vector3(x0 + c_sw, 0, z1), y_top, sy_b, Vector3(0, 0, 1), encoded_col, pin_s0, pin_s1)
				elif low_wat_s:
					if not is_beach_tile:
						_emit_water_bank_grass_skirt(st_grass, Vector3(x1 - c_se, 0, z1), Vector3(x0 + c_sw, 0, z1), y_top, Vector3(0, 0, 1), encoded_col, pin_s0, pin_s1)
				elif not is_beach_tile:
					_emit_cliff_crest_grass_skirt(st_grass, Vector3(x1 - c_se, 0, z1), Vector3(x0 + c_sw, 0, z1), y_top, Vector3(0, 0, 1), encoded_col, pin_s0 or is_arch, pin_s1 or is_arch)
			if drop_w:
				if berm_w:
					var wy_b := IsleTileMapScript.tier_y(tile_map.get_height(cx - 1, cz))
					_emit_coastal_berm_skirt(st_grass, Vector3(x0, 0, z1 - c_sw), Vector3(x0, 0, z0 + c_nw), y_top, wy_b, Vector3(-1, 0, 0), encoded_col, pin_w0, pin_w1)
				elif low_wat_w:
					if not is_beach_tile:
						_emit_water_bank_grass_skirt(st_grass, Vector3(x0, 0, z1 - c_sw), Vector3(x0, 0, z0 + c_nw), y_top, Vector3(-1, 0, 0), encoded_col, pin_w0, pin_w1)
				elif not is_beach_tile:
					_emit_cliff_crest_grass_skirt(st_grass, Vector3(x0, 0, z1 - c_sw), Vector3(x0, 0, z0 + c_nw), y_top, Vector3(-1, 0, 0), encoded_col, pin_w0 or is_arch, pin_w1 or is_arch)
			if drop_e:
				if berm_e:
					var ey_b := IsleTileMapScript.tier_y(tile_map.get_height(cx + 1, cz))
					_emit_coastal_berm_skirt(st_grass, Vector3(x1, 0, z0 + c_ne), Vector3(x1, 0, z1 - c_se), y_top, ey_b, Vector3(1, 0, 0), encoded_col, pin_e0, pin_e1)
				elif low_wat_e:
					if not is_beach_tile:
						_emit_water_bank_grass_skirt(st_grass, Vector3(x1, 0, z0 + c_ne), Vector3(x1, 0, z1 - c_se), y_top, Vector3(1, 0, 0), encoded_col, pin_e0, pin_e1)
				elif not is_beach_tile:
					_emit_cliff_crest_grass_skirt(st_grass, Vector3(x1, 0, z0 + c_ne), Vector3(x1, 0, z1 - c_se), y_top, Vector3(1, 0, 0), encoded_col, pin_e0 or is_arch, pin_e1 or is_arch)

			# Scalloped natural water-bank grass skirts along straight same-level water edges (skips architectural, beach & rock-shore tiles!)
			if not is_arch and not is_beach_tile and g != IsleTileMapScript.Ground.ROCK_SHORE:
				var bank_n := w_n and not drop_n and tile_map.get_height(cx, cz - 1) == lv
				var bank_s := w_s and not drop_s and tile_map.get_height(cx, cz + 1) == lv
				var bank_w := w_w and not drop_w and tile_map.get_height(cx - 1, cz) == lv
				var bank_e := w_e and not drop_e and tile_map.get_height(cx + 1, cz) == lv
				if bank_n:
					var bp_l := (c_nw > 0.0) or _is_water_bank_endpoint_pinned(cx, cz, cx - 1, cz, cx - 1, cz - 1, lv)
					var bp_r := (c_ne > 0.0) or _is_water_bank_endpoint_pinned(cx, cz, cx + 1, cz, cx + 1, cz - 1, lv)
					_emit_water_bank_grass_skirt(st_grass, Vector3(x0 + c_nw, 0, z0), Vector3(x1 - c_ne, 0, z0), y_top, Vector3(0, 0, -1), encoded_col, bp_l, bp_r)
				if bank_s:
					var bp_l := (c_se > 0.0) or _is_water_bank_endpoint_pinned(cx, cz, cx + 1, cz, cx + 1, cz + 1, lv)
					var bp_r := (c_sw > 0.0) or _is_water_bank_endpoint_pinned(cx, cz, cx - 1, cz, cx - 1, cz + 1, lv)
					_emit_water_bank_grass_skirt(st_grass, Vector3(x1 - c_se, 0, z1), Vector3(x0 + c_sw, 0, z1), y_top, Vector3(0, 0, 1), encoded_col, bp_l, bp_r)
				if bank_w:
					var bp_l := (c_sw > 0.0) or _is_water_bank_endpoint_pinned(cx, cz, cx, cz + 1, cx - 1, cz + 1, lv)
					var bp_r := (c_nw > 0.0) or _is_water_bank_endpoint_pinned(cx, cz, cx, cz - 1, cx - 1, cz - 1, lv)
					_emit_water_bank_grass_skirt(st_grass, Vector3(x0, 0, z1 - c_sw), Vector3(x0, 0, z0 + c_nw), y_top, Vector3(-1, 0, 0), encoded_col, bp_l, bp_r)
				if bank_e:
					var bp_l := (c_ne > 0.0) or _is_water_bank_endpoint_pinned(cx, cz, cx, cz - 1, cx + 1, cz - 1, lv)
					var bp_r := (c_se > 0.0) or _is_water_bank_endpoint_pinned(cx, cz, cx, cz + 1, cx + 1, cz + 1, lv)
					_emit_water_bank_grass_skirt(st_grass, Vector3(x1, 0, z0 + c_ne), Vector3(x1, 0, z1 - c_se), y_top, Vector3(1, 0, 0), encoded_col, bp_l, bp_r)

			# Fill curved corner under-wedges cleanly (water surface if corner borders water, else lower grass)
			if c_nw > 0.0:
				_emit_corner_under_fill(st_grass, st_cliff, st_water, cx, cz, cx - 1, cz - 1, cx, cz - 1, cx - 1, cz,
					Vector3(x0, 0, z0), Vector3(x0 + c_nw, 0, z0), Vector3(x0, 0, z0 + c_nw), y_top, eff_lip_uv, uv_earth, uv_earth_deep, uv_stone_b, uv_bank, uv_stone_a, uv_moss)
			if c_ne > 0.0:
				_emit_corner_under_fill(st_grass, st_cliff, st_water, cx, cz, cx + 1, cz - 1, cx, cz - 1, cx + 1, cz,
					Vector3(x1, 0, z0), Vector3(x1, 0, z0 + c_ne), Vector3(x1 - c_ne, 0, z0), y_top, eff_lip_uv, uv_earth, uv_earth_deep, uv_stone_b, uv_bank, uv_stone_a, uv_moss)
			if c_se > 0.0:
				_emit_corner_under_fill(st_grass, st_cliff, st_water, cx, cz, cx + 1, cz + 1, cx, cz + 1, cx + 1, cz,
					Vector3(x1, 0, z1), Vector3(x1 - c_se, 0, z1), Vector3(x1, 0, z1 - c_se), y_top, eff_lip_uv, uv_earth, uv_earth_deep, uv_stone_b, uv_bank, uv_stone_a, uv_moss)
			if c_sw > 0.0:
				_emit_corner_under_fill(st_grass, st_cliff, st_water, cx, cz, cx - 1, cz + 1, cx, cz + 1, cx - 1, cz,
					Vector3(x0, 0, z1), Vector3(x0, 0, z1 - c_sw), Vector3(x0 + c_sw, 0, z1), y_top, eff_lip_uv, uv_earth, uv_earth_deep, uv_stone_b, uv_bank, uv_stone_a, uv_moss)

			# Seal pier/dock deck edges overhanging sloped coastal beach sand (zero gap as beach slopes smoothly under pier into surf!)
			if g == IsleTileMapScript.Ground.AIRPORT_DOCK and lv == 0:
				var by_dock := y_top - RIVERBED_DROP
				if _is_coastal_sand_cell(cx, cz - 1) and (_corner_sea_weight(cx, cz) > 0.001 or _corner_sea_weight(cx + 1, cz) > 0.001):
					_emit_bank_span(st_cliff, Vector3(x0, 0, z0), Vector3(x1, 0, z0), y_top, by_dock, Vector3(0, 0, -1), uv_wood, uv_stone_b, true, true, false)
				if _is_coastal_sand_cell(cx, cz + 1) and (_corner_sea_weight(cx, cz + 1) > 0.001 or _corner_sea_weight(cx + 1, cz + 1) > 0.001):
					_emit_bank_span(st_cliff, Vector3(x1, 0, z1), Vector3(x0, 0, z1), y_top, by_dock, Vector3(0, 0, 1), uv_wood, uv_stone_b, true, true, false)
				if _is_coastal_sand_cell(cx - 1, cz) and (_corner_sea_weight(cx, cz) > 0.001 or _corner_sea_weight(cx, cz + 1) > 0.001):
					_emit_bank_span(st_cliff, Vector3(x0, 0, z1), Vector3(x0, 0, z0), y_top, by_dock, Vector3(-1, 0, 0), uv_wood, uv_stone_b, true, true, false)
				if _is_coastal_sand_cell(cx + 1, cz) and (_corner_sea_weight(cx + 1, cz) > 0.001 or _corner_sea_weight(cx + 1, cz + 1) > 0.001):
					_emit_bank_span(st_cliff, Vector3(x1, 0, z0), Vector3(x1, 0, z1), y_top, by_dock, Vector3(1, 0, 0), uv_wood, uv_stone_b, true, true, false)

			# Battered multi-strata sculpted cliff walls (skip gentle coastal berms; route L1->L0 water to natural banks!)
			if drop_n and not berm_n:
				var ny := IsleTileMapScript.tier_y(tile_map.get_height(cx, cz - 1))
				if low_wat_n:
					_emit_bank_span(st_cliff, Vector3(x0 + c_nw, 0, z0), Vector3(x1 - c_ne, 0, z0), y_top, ny - RIVERBED_DROP, Vector3(0, 0, -1), uv_stone_b if is_beach_tile else uv_bank, uv_stone_a, pin_n0, pin_n1, not is_beach_tile)
				else:
					_emit_cliff_span(st_cliff, Vector3(x0 + c_nw, 0, z0), Vector3(x1 - c_ne, 0, z0), y_top, ny, Vector3(0, 0, -1), eff_lip_uv, uv_earth, uv_earth_deep, uv_stone_a, uv_moss, pin_n0 or is_arch, pin_n1 or is_arch)
			if drop_s and not berm_s:
				var sy := IsleTileMapScript.tier_y(tile_map.get_height(cx, cz + 1))
				if low_wat_s:
					_emit_bank_span(st_cliff, Vector3(x1 - c_se, 0, z1), Vector3(x0 + c_sw, 0, z1), y_top, sy - RIVERBED_DROP, Vector3(0, 0, 1), uv_stone_b if is_beach_tile else uv_bank, uv_stone_a, pin_s0, pin_s1, not is_beach_tile)
				else:
					_emit_cliff_span(st_cliff, Vector3(x1 - c_se, 0, z1), Vector3(x0 + c_sw, 0, z1), y_top, sy, Vector3(0, 0, 1), eff_lip_uv, uv_earth, uv_earth_deep, uv_stone_a, uv_moss, pin_s0 or is_arch, pin_s1 or is_arch)
			if drop_w and not berm_w:
				var wy := IsleTileMapScript.tier_y(tile_map.get_height(cx - 1, cz))
				if low_wat_w:
					_emit_bank_span(st_cliff, Vector3(x0, 0, z1 - c_sw), Vector3(x0, 0, z0 + c_nw), y_top, wy - RIVERBED_DROP, Vector3(-1, 0, 0), uv_stone_b if is_beach_tile else uv_bank, uv_stone_a, pin_w0, pin_w1, not is_beach_tile)
				else:
					_emit_cliff_span(st_cliff, Vector3(x0, 0, z1 - c_sw), Vector3(x0, 0, z0 + c_nw), y_top, wy, Vector3(-1, 0, 0), eff_lip_uv, uv_earth, uv_earth_deep, uv_stone_a, uv_moss, pin_w0 or is_arch, pin_w1 or is_arch)
			if drop_e and not berm_e:
				var ey := IsleTileMapScript.tier_y(tile_map.get_height(cx + 1, cz))
				if low_wat_e:
					_emit_bank_span(st_cliff, Vector3(x1, 0, z0 + c_ne), Vector3(x1, 0, z1 - c_se), y_top, ey - RIVERBED_DROP, Vector3(1, 0, 0), uv_stone_b if is_beach_tile else uv_bank, uv_stone_a, pin_e0, pin_e1, not is_beach_tile)
				else:
					_emit_cliff_span(st_cliff, Vector3(x1, 0, z0 + c_ne), Vector3(x1, 0, z1 - c_se), y_top, ey, Vector3(1, 0, 0), eff_lip_uv, uv_earth, uv_earth_deep, uv_stone_a, uv_moss, pin_e0 or is_arch, pin_e1 or is_arch)

func _publish_build(build: AcreBuild) -> void:
	var cd := _get_or_create_chunk(build.key)
	_replace_colliders(build.key, cd)
	(cd["grass_mi"] as MeshInstance3D).mesh = build.meshes[0]
	(cd["cliff_mi"] as MeshInstance3D).mesh = build.meshes[1]
	(cd["water_mi"] as MeshInstance3D).mesh = build.meshes[2]
	(cd["mist_mi"] as MeshInstance3D).mesh = build.meshes[3]
	cd["season_sig"] = _current_season_sig()
	cd["season_code"] = build.season
	cd["map_id"] = build.map_id
	cd["map_epoch"] = build.epoch
	cd["terrain_rev"] = build.revision
	if bool(cd.get("dirty", false)):
		cd["dirty"] = false
		_dirty_chunk_count = maxi(0, _dirty_chunk_count - 1)
	if not bool(cd.get("clean", false)):
		cd["clean"] = true
		_clean_chunk_count += 1
	_pregen_complete_valid = false


func _build_row_colliders(lb: StaticBody3D, wb: StaticBody3D, cb: StaticBody3D, x0_i: int, x1_i: int, cz: int) -> void:
	var cs := IsleTileMapScript.TILE_SIZE_M
	var zc := IsleTileMapScript.ORIGIN_Z + (float(cz) + 0.5) * cs
	var ramp_hyp := sqrt(cs * cs + IsleTileMapScript.LAYER_HEIGHT_M * IsleTileMapScript.LAYER_HEIGHT_M)
	var cx := x0_i
	while cx < x1_i:
		var is_w := tile_map.is_water_cell(cx, cz) and not tile_map.is_bridge_cell(cx, cz)
		var lv := tile_map.get_height(cx, cz)
		var ramp := tile_map.get_ramp_at(cx, cz)
		if not ramp.is_empty():
			# Individual sloped box for ramp: orient exact hypotenuse along the ramp's travel axis (no E/W axis swap!)
			var sh := CollisionShape3D.new()
			var bx := BoxShape3D.new()
			var r_dir := String(ramp.get("dir", "north"))
			var is_ew := (r_dir == "east" or r_dir == "west")
			bx.size = Vector3(ramp_hyp, 0.30, cs) if is_ew else Vector3(cs, 0.30, ramp_hyp)
			sh.shape = bx
			var xc := IsleTileMapScript.ORIGIN_X + (float(cx) + 0.5) * cs
			var mid_y := IsleTileMapScript.tier_y(lv) + IsleTileMapScript.LAYER_HEIGHT_M * 0.5 - 0.14
			sh.position = Vector3(xc, mid_y, zc)
			var slope_rad := atan2(IsleTileMapScript.LAYER_HEIGHT_M, cs)
			match r_dir:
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
				var cliff_h := float(lv - 1) * IsleTileMapScript.LAYER_HEIGHT_M
				var csh := CollisionShape3D.new()
				var cbx := BoxShape3D.new()
				cbx.size = Vector3(run_w, cliff_h, cs)
				csh.shape = cbx
				csh.position = Vector3(run_xc, top_y - cliff_h * 0.5 - 0.04, zc)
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


func _is_structural_architectural_cell(cx: int, cz: int) -> bool:
	if tile_map == null or not tile_map.in_bounds(cx, cz):
		return false
	if tile_map.is_bridge_cell(cx, cz) or not tile_map.get_ramp_at(cx, cz).is_empty():
		return true
	var g := tile_map.get_ground(cx, cz)
	return g == IsleTileMapScript.Ground.PLAZA or g == IsleTileMapScript.Ground.AIRPORT_DOCK


func _is_architectural_cell(cx: int, cz: int) -> bool:
	if _is_structural_architectural_cell(cx, cz):
		return true
	if tile_map == null or not tile_map.in_bounds(cx, cz):
		return false
	var pk := tile_map.get_path(cx, cz)
	return pk == IsleTileMapScript.PathKind.BRICK or pk == IsleTileMapScript.PathKind.WOOD or pk == IsleTileMapScript.PathKind.TERRACOTTA


func _is_soft_beach_seam(nx: int, nz: int, lv: int) -> bool:
	## True for L1 meadow/path -> L0 sandy beach seam (welds watertight via continuous sloped beach vertices with zero hard edge!).
	if lv != 1 or not tile_map.in_bounds(nx, nz):
		return false
	return _is_coastal_sand_cell(nx, nz) and not _is_structural_architectural_cell(nx, nz)


func _is_gentle_coastal_step(nx: int, nz: int, lv: int) -> bool:
	## True for the gentle 0.18m L1 meadow/path -> L0 mossy rock-shore transition (uses soft sloped berm, never a vertical cliff wall!).
	if lv != 1 or not tile_map.in_bounds(nx, nz):
		return false
	if tile_map.get_height(nx, nz) != 0:
		return false
	if _is_structural_architectural_cell(nx, nz):
		return false
	var ng := tile_map.get_ground(nx, nz)
	return ng == IsleTileMapScript.Ground.BEACH or ng == IsleTileMapScript.Ground.ROCK_SHORE


func _is_water_bank_endpoint_pinned(cx: int, cz: int, side_x: int, side_z: int, diag_x: int, diag_z: int, lv: int) -> bool:
	## Pins contour offset smoothly to 0 where a straight water bank meets a corner, bridge, dock, ramp, or sloped beach!
	if not tile_map.in_bounds(side_x, side_z) or not tile_map.in_bounds(diag_x, diag_z):
		return true
	if _is_architectural_cell(side_x, side_z) or _is_coastal_sand_cell(side_x, side_z):
		return true
	if tile_map.is_water_cell(side_x, side_z) or tile_map.get_height(side_x, side_z) != lv:
		return true
	if not tile_map.is_water_cell(diag_x, diag_z):
		return true
	if tile_map.is_bridge_cell(diag_x, diag_z) or tile_map.is_bridge_cell(cx, cz):
		return true
	return false


func _bezier_corner_arc(p_a: Vector3, p_b: Vector3, p_corner: Vector3, bow_toward_corner: float, y: float) -> Array[Vector3]:
	## Returns 3 points (2 crisp faceted voxel-bevel segments) softening 90-degree corners while preserving tactile block feel!
	var mid_ab := (p_a + p_b) * 0.5
	var bevel_mid := mid_ab.lerp(p_corner, bow_toward_corner * 0.42)
	return [
		Vector3(p_a.x, y, p_a.z),
		Vector3(bevel_mid.x, y, bevel_mid.z),
		Vector3(p_b.x, y, p_b.z),
	]


func _emit_chamfered_grass_poly(st: SurfaceTool, x0: float, x1: float, z0: float, z1: float, y: float, c_nw: float, c_ne: float, c_se: float, c_sw: float, col: Color) -> void:
	if c_nw <= 0.0 and c_ne <= 0.0 and c_se <= 0.0 and c_sw <= 0.0:
		_emit_grass_quad(st, x0, x1, z0, z1, y, col)
		return
	var pts: Array[Vector3] = []
	if c_nw > 0.0:
		var arc_nw := _bezier_corner_arc(Vector3(x0, y, z0 + c_nw), Vector3(x0 + c_nw, y, z0), Vector3(x0, y, z0), 0.54, y)
		for pt in arc_nw:
			pts.append(pt)
	else:
		pts.append(Vector3(x0, y, z0))
	if c_ne > 0.0:
		var arc_ne := _bezier_corner_arc(Vector3(x1 - c_ne, y, z0), Vector3(x1, y, z0 + c_ne), Vector3(x1, y, z0), 0.54, y)
		for pt in arc_ne:
			pts.append(pt)
	else:
		pts.append(Vector3(x1, y, z0))
	if c_se > 0.0:
		var arc_se := _bezier_corner_arc(Vector3(x1, y, z1 - c_se), Vector3(x1 - c_se, y, z1), Vector3(x1, y, z1), 0.54, y)
		for pt in arc_se:
			pts.append(pt)
	else:
		pts.append(Vector3(x1, y, z1))
	if c_sw > 0.0:
		var arc_sw := _bezier_corner_arc(Vector3(x0 + c_sw, y, z1), Vector3(x0, y, z1 - c_sw), Vector3(x0, y, z1), 0.54, y)
		for pt in arc_sw:
			pts.append(pt)
	else:
		pts.append(Vector3(x0, y, z1))

	var center := Vector3((x0 + x1) * 0.5, y, (z0 + z1) * 0.5)
	_acre_has_grass = true
	st.set_color(col)
	st.set_normal(Vector3.UP)
	for i in range(pts.size()):
		var a := pts[i]
		var b := pts[(i + 1) % pts.size()]
		if a.distance_squared_to(b) > 0.0001:
			st.set_uv(Vector2(center.x, center.z)); st.add_vertex(center)
			st.set_uv(Vector2(a.x, a.z)); st.add_vertex(a)
			st.set_uv(Vector2(b.x, b.z)); st.add_vertex(b)


func _emit_corner_under_fill(st_grass: SurfaceTool, st_cliff: SurfaceTool, st_water: SurfaceTool, cx: int, cz: int, _dx: int, _dz: int, na_x: int, na_z: int, nb_x: int, nb_z: int, p_corner: Vector3, p_a: Vector3, p_b: Vector3, y_top: float, uv_lip: Vector2, uv_earth: Vector2, uv_deep: Vector2, uv_bed: Vector2, uv_bank: Vector2 = Vector2(-1.0, -1.0), uv_stone: Vector2 = Vector2(-1.0, -1.0), uv_moss: Vector2 = Vector2(-1.0, -1.0)) -> void:
	var lv := tile_map.get_height(cx, cz)
	var is_wat := tile_map.is_water_cell(na_x, na_z) or tile_map.is_water_cell(nb_x, nb_z)
	var low_lv := mini(tile_map.get_height(na_x, na_z), tile_map.get_height(nb_x, nb_z))
	var arc := _bezier_corner_arc(p_a, p_b, p_corner, 0.54, 0.0)
	if is_wat:
		_acre_has_water = true
		_acre_has_cliff = true
		var wy := IsleTileMapScript.tier_y(mini(lv, low_lv)) - WATER_DROP
		var by := IsleTileMapScript.tier_y(mini(lv, low_lv)) - RIVERBED_DROP
		st_water.set_color(Color(0.0, 0.65, 0.0, 1.0))
		st_water.set_normal(Vector3.UP)
		st_cliff.set_color(Color.WHITE)
		for si in range(arc.size() - 1):
			var sa := arc[si]
			var sb := arc[si + 1]
			var seg_out := Vector3(p_corner.x - (sa.x + sb.x) * 0.5, 0.0, p_corner.z - (sa.z + sb.z) * 0.5).normalized()
			# Ensure UP-facing winding for water & seabed corner fan triangles
			var w0 := Vector3(p_corner.x, wy, p_corner.z)
			var w1 := Vector3(sa.x, wy, sa.z)
			var w2 := Vector3(sb.x, wy, sb.z)
			if (w2 - w0).cross(w1 - w0).y < 0.0:
				var tmp := w1; w1 = w2; w2 = tmp
			st_water.set_uv(Vector2(0, 0)); st_water.add_vertex(w0)
			st_water.set_uv(Vector2(1, 0)); st_water.add_vertex(w1)
			st_water.set_uv(Vector2(0, 1)); st_water.add_vertex(w2)
			var b0 := Vector3(p_corner.x, by, p_corner.z)
			var b1 := Vector3(w1.x, by, w1.z)
			var b2 := Vector3(w2.x, by, w2.z)
			st_cliff.set_normal(Vector3.UP)
			st_cliff.set_uv(uv_bed); st_cliff.add_vertex(b0)
			st_cliff.set_uv(uv_bed); st_cliff.add_vertex(b1)
			st_cliff.set_uv(uv_bed); st_cliff.add_vertex(b2)
			if low_lv < lv:
				if lv == 1:
					_emit_bank_span(st_cliff, sa, sb, y_top, by, seg_out, uv_bank if uv_bank.x >= 0.0 else uv_earth, uv_stone, true, true, true)
				else:
					_emit_cliff_span(st_cliff, sa, sb, y_top, by, seg_out, uv_lip, uv_earth, uv_deep, uv_stone, uv_moss, true, true)
			else:
				_emit_bank_span(st_cliff, sa, sb, y_top, by, seg_out, uv_bank if uv_bank.x >= 0.0 else uv_earth, uv_stone, true, true)
	elif low_lv < lv:
		_acre_has_grass = true
		var ly := IsleTileMapScript.tier_y(low_lv)
		var lcol_raw := _tile_surface_color(tile_map.get_ground(na_x, na_z), tile_map.get_path(na_x, na_z))
		var lcol := Color(lcol_raw.r, lcol_raw.g, 0.0, lcol_raw.a)
		var is_gentle := (_is_gentle_coastal_step(na_x, na_z, lv) or _is_gentle_coastal_step(nb_x, nb_z, lv))
		st_grass.set_color(lcol)
		st_grass.set_normal(Vector3.UP)
		for si in range(arc.size() - 1):
			var sa := arc[si]
			var sb := arc[si + 1]
			var seg_out := Vector3(p_corner.x - (sa.x + sb.x) * 0.5, 0.0, p_corner.z - (sa.z + sb.z) * 0.5).normalized()
			var g0 := Vector3(p_corner.x, ly, p_corner.z)
			var g1 := Vector3(sa.x, ly, sa.z)
			var g2 := Vector3(sb.x, ly, sb.z)
			if (g2 - g0).cross(g1 - g0).y < 0.0:
				var tmp := g1; g1 = g2; g2 = tmp
			st_grass.set_uv(Vector2(g0.x, g0.z)); st_grass.add_vertex(g0)
			st_grass.set_uv(Vector2(g1.x, g1.z)); st_grass.add_vertex(g1)
			st_grass.set_uv(Vector2(g2.x, g2.z)); st_grass.add_vertex(g2)
			if is_gentle:
				_emit_coastal_berm_skirt(st_grass, sa, sb, y_top, ly, seg_out, lcol, true, true)
			else:
				_emit_cliff_span(st_cliff, sa, sb, y_top, ly, seg_out, uv_lip, uv_earth, uv_deep, uv_stone, uv_moss, true, true)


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
	var touches_dock := false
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
			if tg == IsleTileMapScript.Ground.AIRPORT_DOCK:
				touches_dock = true
			if not tile_map.get_ramp_at(tx, tz).is_empty() or tile_map.is_bridge_cell(tx, tz):
				return 0.0
			if tile_map.is_water_cell(tx, tz):
				sea_cnt += 1
	if sea_cnt > 0:
		# Every sea-bordering vertex (including concave coves & dock-to-sea junctions) dips reliably below wy=-0.40
		# so the ocean surf contour is 100% driven by crisp pixel-aligned shader swash with zero depth-clip masks!
		return 0.82 + 0.05 * float(sea_cnt)
	if touches_dock:
		return 0.0
	for dz2 in range(-2, 2):
		for dx2 in range(-2, 2):
			var tx2: int = gx + int(dx2)
			var tz2: int = gz + int(dz2)
			if not tile_map.in_bounds(tx2, tz2) or (tile_map.get_height(tx2, tz2) == 0 and tile_map.is_water_cell(tx2, tz2)):
				return 0.14
	return 0.0


func _beach_foreshore_y(wx: float, wz: float, y_top: float, sea_w: float) -> float:
	if sea_w <= 0.001:
		return y_top
	# Smooth calm foreshore slope: drops monotonically from dry L0 beach (-0.18) under wy=-0.40 without bumping above water!
	var wave := sin(wx * 0.44 + wz * 0.32) * 0.014 + sin(wx * 1.08 - wz * 0.82 + 1.5) * 0.007
	var drop := pow(clampf(sea_w / 0.77, 0.0, 1.55), 1.36) * 0.248
	return y_top - drop + wave * clampf(sea_w * 1.10, 0.0, 1.0)


func _corner_l1_grass_weight(gx: int, gz: int) -> float:
	## Returns 1.0 if grid vertex (gx, gz) touches a non-architectural L1 dry meadow cell (welds L0 BEACH watertight up to y=0.0!).
	var has_l1_dry := false
	var has_l0_beach := false
	for dz in [-1, 0]:
		for dx in [-1, 0]:
			var tx: int = gx + int(dx)
			var tz: int = gz + int(dz)
			if not tile_map.in_bounds(tx, tz):
				continue
			if _is_structural_architectural_cell(tx, tz):
				return 0.0
			var h := tile_map.get_height(tx, tz)
			if h >= 2:
				return 0.0
			if h == 1 and not tile_map.is_water_cell(tx, tz):
				var tg := tile_map.get_ground(tx, tz)
				if tg != IsleTileMapScript.Ground.BEACH:
					has_l1_dry = true
			elif _is_coastal_sand_cell(tx, tz):
				has_l0_beach = true
	return 1.0 if (has_l1_dry and has_l0_beach) else 0.0


func _emit_sloped_beach_foreshore(st: SurfaceTool, x0: float, x1: float, z0: float, z1: float, y_top: float, w00: float, w10: float, w01: float, w11: float, col: Color, g00: float = 0.0, g10: float = 0.0, g01: float = 0.0, g11: float = 0.0) -> void:
	const SUB: int = 4
	_acre_has_grass = true
	var y_l1 := IsleTileMapScript.tier_y(1)
	var has_grass_weld := (g00 > 0.001 or g10 > 0.001 or g01 > 0.001 or g11 > 0.001)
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
			var y00 := _beach_foreshore_y(xa, za, y_top, sw00)
			var y10 := _beach_foreshore_y(xb, za, y_top, sw10)
			var y11 := _beach_foreshore_y(xb, zb, y_top, sw11)
			var y01 := _beach_foreshore_y(xa, zb, y_top, sw01)
			if has_grass_weld:
				var gw00 := clampf(lerpf(lerpf(g00, g10, u0), lerpf(g01, g11, u0), v0), 0.0, 1.0)
				var gw10 := clampf(lerpf(lerpf(g00, g10, u1), lerpf(g01, g11, u1), v0), 0.0, 1.0)
				var gw11 := clampf(lerpf(lerpf(g00, g10, u1), lerpf(g01, g11, u1), v1), 0.0, 1.0)
				var gw01 := clampf(lerpf(lerpf(g00, g10, u0), lerpf(g01, g11, u0), v1), 0.0, 1.0)
				# Ultra-gentle full-tile cubic ease (~5 deg grade): watertight y=0.00 at grass edge, zero Sobel depth-line even facing north!
				var e00 := smoothstep(0.0, 1.0, gw00)
				var e10 := smoothstep(0.0, 1.0, gw10)
				var e11 := smoothstep(0.0, 1.0, gw11)
				var e01 := smoothstep(0.0, 1.0, gw01)
				y00 = lerpf(y00, y_l1, e00)
				y10 = lerpf(y10, y_l1, e10)
				y11 = lerpf(y11, y_l1, e11)
				y01 = lerpf(y01, y_l1, e01)
			var p00 := Vector3(xa, y00, za)
			var p10 := Vector3(xb, y10, za)
			var p11 := Vector3(xb, y11, zb)
			var p01 := Vector3(xa, y01, zb)
			st.set_normal(Vector3.UP)
			st.set_uv(Vector2(p00.x, p00.z)); st.add_vertex(p00)
			st.set_uv(Vector2(p10.x, p10.z)); st.add_vertex(p10)
			st.set_uv(Vector2(p11.x, p11.z)); st.add_vertex(p11)
			st.set_uv(Vector2(p00.x, p00.z)); st.add_vertex(p00)
			st.set_uv(Vector2(p11.x, p11.z)); st.add_vertex(p11)
			st.set_uv(Vector2(p01.x, p01.z)); st.add_vertex(p01)


func _emit_submerged_sand_skirt(st_grass: SurfaceTool, pa: Vector3, pb: Vector3, into_water_dir: Vector3, y_top: float, by: float, wa: float, wb: float) -> void:
	const SUB: int = 4
	_acre_has_grass = true
	var beach_col := _tile_surface_color(IsleTileMapScript.Ground.BEACH, IsleTileMapScript.PathKind.NONE)
	st_grass.set_color(Color(beach_col.r, beach_col.g, 0.0, beach_col.a))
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
		# Godot CW front-facing UP check: (v2 - v0).cross(v1 - v0).y >= 0
		var tri_n := (bot_b - top_a).cross(top_b - top_a)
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
	# Restrained chunky voxel-terrace cliff relief (0.00..0.14m = 0..2px), keeping solid sculpted block massing!
	var macro := sin(wx * 0.30 + wz * 0.25) * 0.32 + cos(wx * 0.18 - wz * 0.32 + 0.9) * 0.22
	var detail := sin(wx * 0.85 + wz * 0.70 + 1.4) * 0.16
	var w := clampf(0.50 + macro + detail, 0.0, 1.0)
	return 0.14 * w


func _shore_contour_offset(wx: float, wz: float) -> float:
	# Restrained crisp voxel water-bank relief (0.00..0.11m = 0..1.7px), preserving chunky terraced shorelines!
	var macro := sin(wx * 0.34 - wz * 0.28 + 0.5) * 0.30 + cos(wx * 0.22 + wz * 0.38 + 1.7) * 0.22
	var detail := sin(wx * 0.96 + wz * 0.82 + 0.8) * 0.16
	var w := clampf(0.50 + macro + detail, 0.0, 1.0)
	return 0.11 * w


func _taper_weight(t: float, pin_a: bool, pin_b: bool) -> float:
	# Smooth cubic Hermite ease so concave cliff corners & water bank junctions bend gracefully with zero sharp V-pinch!
	var w := 1.0
	if pin_a:
		var u := clampf(t * 1.45, 0.0, 1.0)
		w = minf(w, u * u * (3.0 - 2.0 * u))
	if pin_b:
		var u := clampf((1.0 - t) * 1.45, 0.0, 1.0)
		w = minf(w, u * u * (3.0 - 2.0 * u))
	return w


func _emit_coastal_berm_skirt(st_grass: SurfaceTool, pa: Vector3, pb: Vector3, y_top: float, y_bot: float, out_n: Vector3, col: Color, pin_a: bool = false, pin_b: bool = false) -> void:
	## Soft gently sloped meadow-to-beach / meadow-to-rock-shore embankment (0.18m drop over sweeping organic dune slope, zero harsh cliff bar!).
	var span := Vector2(pb.x - pa.x, pb.z - pa.z).length()
	if span < 0.04:
		return
	var fwd := Vector3(out_n.x, 0.0, out_n.z).normalized()
	var segs := maxi(1, mini(4, int(ceil(span / 0.50))))
	st_grass.set_color(col)
	st_grass.set_normal(Vector3.UP)
	for si in range(segs):
		var t0 := float(si) / float(segs)
		var t1 := float(si + 1) / float(segs)
		var a := pa.lerp(pb, t0)
		var b := pa.lerp(pb, t1)
		var r0 := 0.40 + _shore_contour_offset(a.x, a.z) * (0.45 + 0.85 * _taper_weight(t0, pin_a, pin_b))
		var r1 := 0.40 + _shore_contour_offset(b.x, b.z) * (0.45 + 0.85 * _taper_weight(t1, pin_a, pin_b))
		var ia := Vector3(a.x - fwd.x * 0.03, y_top + 0.002, a.z - fwd.z * 0.03)
		var ib := Vector3(b.x - fwd.x * 0.03, y_top + 0.002, b.z - fwd.z * 0.03)
		var oa := Vector3(a.x + fwd.x * r0, y_bot - 0.075, a.z + fwd.z * r0)
		var ob := Vector3(b.x + fwd.x * r1, y_bot - 0.075, b.z + fwd.z * r1)
		# Godot CW front-facing UP check: (v2 - v0).cross(v1 - v0).y >= 0
		var tri_n := (ob - ia).cross(ib - ia)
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


func _emit_cliff_crest_grass_skirt(st_grass: SurfaceTool, pa: Vector3, pb: Vector3, y_top: float, out_n: Vector3, col: Color, pin_a: bool = false, pin_b: bool = false) -> void:
	## Extends meadow_grass.gdshader organically onto the scalloped cliff crest with a soft rolled rim!
	var span := Vector2(pb.x - pa.x, pb.z - pa.z).length()
	if span < 0.05:
		return
	var fwd := Vector3(out_n.x, 0.0, out_n.z).normalized()
	var segs := maxi(1, mini(2, int(ceil(span / 1.0))))
	st_grass.set_color(col)
	for si in range(segs):
		var t0 := float(si) / float(segs)
		var t1 := float(si + 1) / float(segs)
		var a := pa.lerp(pb, t0)
		var b := pa.lerp(pb, t1)
		var tw0 := _taper_weight(t0, pin_a, pin_b)
		var tw1 := _taper_weight(t1, pin_a, pin_b)
		var o0 := _cliff_contour_offset(a.x, a.z) * tw0 + LIP_OVERHANG * lerpf(0.28, 0.52, tw0)
		var o1 := _cliff_contour_offset(b.x, b.z) * tw1 + LIP_OVERHANG * lerpf(0.28, 0.52, tw1)
		var ia := Vector3(a.x - fwd.x * 0.04, y_top + 0.002, a.z - fwd.z * 0.04)
		var ib := Vector3(b.x - fwd.x * 0.04, y_top + 0.002, b.z - fwd.z * 0.04)
		var oa := Vector3(a.x + fwd.x * o0, y_top - 0.010, a.z + fwd.z * o0)
		var ob := Vector3(b.x + fwd.x * o1, y_top - 0.010, b.z + fwd.z * o1)
		# Keep Vector3.UP normal & CW front-facing winding so upper plateau meadow flows seamlessly onto the wavy crest!
		st_grass.set_normal(Vector3.UP)
		var tri_n := (ob - ia).cross(ib - ia)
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


func _emit_water_bank_grass_skirt(st_grass: SurfaceTool, pa: Vector3, pb: Vector3, y_top: float, out_n: Vector3, col: Color, pin_a: bool = false, pin_b: bool = false) -> void:
	## Extends meadow grass organically onto curved wavy water banks (rolls gently down -0.04m toward water!).
	var span := Vector2(pb.x - pa.x, pb.z - pa.z).length()
	if span < 0.05:
		return
	var fwd := Vector3(out_n.x, 0.0, out_n.z).normalized()
	var segs := maxi(1, mini(2, int(ceil(span / 1.0))))
	st_grass.set_color(col)
	for si in range(segs):
		var t0 := float(si) / float(segs)
		var t1 := float(si + 1) / float(segs)
		var a := pa.lerp(pb, t0)
		var b := pa.lerp(pb, t1)
		var o0 := _shore_contour_offset(a.x, a.z) * _taper_weight(t0, pin_a, pin_b)
		var o1 := _shore_contour_offset(b.x, b.z) * _taper_weight(t1, pin_a, pin_b)
		var ia := Vector3(a.x - fwd.x * 0.03, y_top + 0.002, a.z - fwd.z * 0.03)
		var ib := Vector3(b.x - fwd.x * 0.03, y_top + 0.002, b.z - fwd.z * 0.03)
		var oa := Vector3(a.x + fwd.x * o0, y_top - 0.028, a.z + fwd.z * o0)
		var ob := Vector3(b.x + fwd.x * o1, y_top - 0.028, b.z + fwd.z * o1)
		st_grass.set_normal(Vector3.UP)
		var tri_n := (ob - ia).cross(ib - ia)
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


func _emit_outward_quad(st: SurfaceTool, tl: Vector3, tr: Vector3, br: Vector3, bl: Vector3, want_n: Vector3, uv: Vector2) -> void:
	var geo_n := (br - tl).cross(tr - tl)
	if geo_n.length_squared() < 1e-10:
		return
	var nrm := want_n.normalized()
	if geo_n.dot(nrm) >= 0.0:
		_q(st, tl, tr, br, bl, nrm, uv)
	else:
		_q(st, tr, tl, bl, br, nrm, uv)


func _emit_bank_span(st: SurfaceTool, pa: Vector3, pb: Vector3, y_top: float, y_bot: float, out_n: Vector3, uv_earth: Vector2, uv_stone: Vector2 = Vector2(-1.0, -1.0), pin_a: bool = false, pin_b: bool = false, is_natural: bool = true) -> void:
	## Sloped battered organic earthen/pebble water bank seamlessly aligned with _emit_water_bank_grass_skirt!
	var span := Vector2(pb.x - pa.x, pb.z - pa.z).length()
	if span < 0.04:
		return
	var top_y := y_top - (0.036 if is_natural else 0.015)
	var bot_y := y_bot - 0.02
	var fwd := Vector3(out_n.x, 0.0, out_n.z).normalized()
	var segs := maxi(1, mini(2, int(ceil(span / 1.0))))

	for si in range(segs):
		var t0 := float(si) / float(segs)
		var t1 := float(si + 1) / float(segs)
		var a := pa.lerp(pb, t0)
		var b := pa.lerp(pb, t1)
		var o0 := (_shore_contour_offset(a.x, a.z) * _taper_weight(t0, pin_a, pin_b)) if is_natural else 0.0
		var o1 := (_shore_contour_offset(b.x, b.z) * _taper_weight(t1, pin_a, pin_b)) if is_natural else 0.0
		var seg_vec := Vector3(b.x - a.x, 0.0, b.z - a.z) + fwd * (o1 - o0)
		var seg_n := seg_vec.normalized().cross(Vector3.UP).normalized()
		if seg_n.dot(fwd) < 0.0:
			seg_n = -seg_n
		var slope_n := (seg_n * 0.94 + Vector3.UP * 0.30).normalized()

		# Crisp sturdy earthen/stone voxel bank face (light +0.08m grounded toe flare)
		var tl := Vector3(a.x + fwd.x * (o0 - 0.01), top_y, a.z + fwd.z * (o0 - 0.01))
		var tr := Vector3(b.x + fwd.x * (o1 - 0.01), top_y, b.z + fwd.z * (o1 - 0.01))
		var bl := Vector3(a.x + fwd.x * (o0 + 0.08), bot_y, a.z + fwd.z * (o0 + 0.08))
		var br := Vector3(b.x + fwd.x * (o1 + 0.08), bot_y, b.z + fwd.z * (o1 + 0.08))
		_emit_outward_quad(st, tl, tr, br, bl, slope_n, uv_earth)
		# Back-cap top tuck so oblique camera never glimpses behind the bank lip
		var tl_in := Vector3(a.x - fwd.x * 0.06, top_y, a.z - fwd.z * 0.06)
		var tr_in := Vector3(b.x - fwd.x * 0.06, top_y, b.z - fwd.z * 0.06)
		_emit_outward_quad(st, tl_in, tr_in, tr, tl, Vector3.UP, uv_earth)


func _emit_cliff_span(st: SurfaceTool, pa: Vector3, pb: Vector3, y_top: float, y_bot: float, out_n: Vector3, uv_lip: Vector2, uv_earth: Vector2, uv_deep: Vector2, uv_stone: Vector2 = Vector2(-1.0, -1.0), uv_moss: Vector2 = Vector2(-1.0, -1.0), pin_a: bool = false, pin_b: bool = false) -> void:
	## Sculpted battered multi-strata natural cliff wall:
	##   1. Wavy scalloped overhanging turf/snow lip (undulating thickness 0.16..0.33m, zero flat 2px ribbon!)
	##   2. Gently battered upper earth/clay strata sloping outward to catch directional sunlight
	##   3. Flared lower deep-earth / rock-strata talus footing merging softly into lower meadow grass
	##   4. Deterministic embedded cliff boulders & mossy talus cushions breaking up monotone walls!
	var span := Vector2(pb.x - pa.x, pb.z - pa.z).length()
	if span < 0.05:
		return
	var h := maxf(0.18, y_top - y_bot)
	var fwd := Vector3(out_n.x, 0.0, out_n.z).normalized()
	var uv_wall := uv_earth if h < 2.2 else uv_deep
	var segs := maxi(1, mini(2, int(ceil(span / 1.0))))

	for si in range(segs):
		var t0 := float(si) / float(segs)
		var t1 := float(si + 1) / float(segs)
		var a := pa.lerp(pb, t0)
		var b := pa.lerp(pb, t1)
		var tw0 := _taper_weight(t0, pin_a, pin_b)
		var tw1 := _taper_weight(t1, pin_a, pin_b)
		var o0 := _cliff_contour_offset(a.x, a.z) * tw0
		var o1 := _cliff_contour_offset(b.x, b.z) * tw1
		var seg_vec := Vector3(b.x - a.x, 0.0, b.z - a.z) + fwd * (o1 - o0)
		var seg_len := seg_vec.length()
		if seg_len < 0.02:
			continue
		var seg_n := seg_vec.normalized().cross(Vector3.UP).normalized()
		if seg_n.dot(fwd) < 0.0:
			seg_n = -seg_n

		# Crisp chunky voxel turf/snow overhang cap (subtle +-0.025m relief, keeping solid terraced silhouette!)
		var max_lh := minf(0.22, h * 0.30)
		var min_lh := minf(0.13, max_lh * 0.72)
		var lh0 := clampf(LIP_THICK * (0.94 + 0.14 * sin(a.x * 0.85 + a.z * 0.72)), min_lh, max_lh)
		var lh1 := clampf(LIP_THICK * (0.94 + 0.14 * sin(b.x * 0.85 + b.z * 0.72)), min_lh, max_lh)
		var y_l0 := y_top - lh0
		var y_l1 := y_top - lh1
		var y_m0 := lerpf(y_bot, y_l0, 0.36)
		var y_m1 := lerpf(y_bot, y_l1, 0.36)
		var y_b := y_bot - 0.04

		# 1. Chunky sculpted overhanging turf/snow lip (tucked -0.020m cleanly under cliff_crest_grass_skirt!)
		var ov0 := LIP_OVERHANG * lerpf(0.28, 0.52, tw0)
		var ov1 := LIP_OVERHANG * lerpf(0.28, 0.52, tw1)
		var lip_top_a := Vector3(a.x + fwd.x * (o0 + ov0), y_top - 0.020, a.z + fwd.z * (o0 + ov0))
		var lip_top_b := Vector3(b.x + fwd.x * (o1 + ov1), y_top - 0.020, b.z + fwd.z * (o1 + ov1))
		var lip_bot_a := Vector3(a.x + fwd.x * (o0 + ov0 * 0.32), y_l0, a.z + fwd.z * (o0 + ov0 * 0.32))
		var lip_bot_b := Vector3(b.x + fwd.x * (o1 + ov1 * 0.32), y_l1, b.z + fwd.z * (o1 + ov1 * 0.32))
		var lip_in_a := Vector3(a.x - fwd.x * 0.04, y_top - 0.022, a.z - fwd.z * 0.04)
		var lip_in_b := Vector3(b.x - fwd.x * 0.04, y_top - 0.022, b.z - fwd.z * 0.04)
		_emit_outward_quad(st, lip_in_a, lip_in_b, lip_top_b, lip_top_a, Vector3.UP, uv_lip)
		_emit_outward_quad(st, lip_top_a, lip_top_b, lip_bot_b, lip_bot_a, (seg_n * 0.92 - Vector3.UP * 0.32).normalized(), uv_lip)

		# 2. Sturdy upright-voxel upper earth/clay face (clean slight batter +0.05m for grounded block silhouette!)
		var bat0 := lerpf(0.35, 1.0, tw0)
		var bat1 := lerpf(0.35, 1.0, tw1)
		var up_a := Vector3(a.x + fwd.x * (o0 - 0.012), y_l0 + 0.015, a.z + fwd.z * (o0 - 0.012))
		var up_b := Vector3(b.x + fwd.x * (o1 - 0.012), y_l1 + 0.015, b.z + fwd.z * (o1 - 0.012))
		var mid_a := Vector3(a.x + fwd.x * (o0 + 0.05 * bat0), y_m0, a.z + fwd.z * (o0 + 0.05 * bat0))
		var mid_b := Vector3(b.x + fwd.x * (o1 + 0.05 * bat1), y_m1, b.z + fwd.z * (o1 + 0.05 * bat1))
		_emit_outward_quad(st, lip_bot_a, lip_bot_b, up_b, up_a, Vector3.DOWN, uv_deep)
		_emit_outward_quad(st, up_a, up_b, mid_b, mid_a, (seg_n * 0.97 + Vector3.UP * 0.22).normalized(), uv_wall)

		# 3. Grounded chunky lower deep-earth base band (restrained +0.11m toe flare!)
		var foot_a := Vector3(a.x + fwd.x * (o0 + 0.11 * bat0), y_b, a.z + fwd.z * (o0 + 0.11 * bat0))
		var foot_b := Vector3(b.x + fwd.x * (o1 + 0.11 * bat1), y_b, b.z + fwd.z * (o1 + 0.11 * bat1))
		_emit_outward_quad(st, mid_a, mid_b, foot_b, foot_a, (seg_n * 0.88 + Vector3.UP * 0.46).normalized(), uv_deep)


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
	_acre_has_grass = true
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
	var emit_curved_fillet := func(p_c: Vector3, p_a: Vector3, p_b: Vector3) -> void:
		_acre_has_grass = true
		var arc := _bezier_corner_arc(p_a, p_b, p_c, 0.58, y_top)
		st_grass.set_color(fillet_col)
		st_grass.set_normal(Vector3.UP)
		for fi in range(arc.size() - 1):
			var f0 := Vector3(p_c.x, y_top, p_c.z)
			var f1 := arc[fi]
			var f2 := arc[fi + 1]
			if (f2 - f0).cross(f1 - f0).y < 0.0:
				var tmp := f1; f1 = f2; f2 = tmp
			st_grass.set_uv(Vector2(f0.x, f0.z)); st_grass.add_vertex(f0)
			st_grass.set_uv(Vector2(f1.x, f1.z)); st_grass.add_vertex(f1)
			st_grass.set_uv(Vector2(f2.x, f2.z)); st_grass.add_vertex(f2)
			var seg_out := Vector3((arc[fi].x + arc[fi + 1].x) * 0.5 - p_c.x, 0.0, (arc[fi].z + arc[fi + 1].z) * 0.5 - p_c.z).normalized()
			_emit_bank_span(st_cliff, Vector3(arc[fi].x, 0.0, arc[fi].z), Vector3(arc[fi + 1].x, 0.0, arc[fi + 1].z), y_top, by, seg_out, uv_earth, uv_stone_a, true, true, true)

	if cut_nw > 0.0:
		emit_curved_fillet.call(Vector3(x0, 0, z0), Vector3(x0, 0, z0 + cut_nw), Vector3(x0 + cut_nw, 0, z0))
	if cut_ne > 0.0:
		emit_curved_fillet.call(Vector3(x1, 0, z0), Vector3(x1 - cut_ne, 0, z0), Vector3(x1, 0, z0 + cut_ne))
	if cut_se > 0.0:
		emit_curved_fillet.call(Vector3(x1, 0, z1), Vector3(x1, 0, z1 - cut_se), Vector3(x1 - cut_se, 0, z1))
	if cut_sw > 0.0:
		emit_curved_fillet.call(Vector3(x0, 0, z1), Vector3(x0 + cut_sw, 0, z1), Vector3(x0, 0, z1 - cut_sw))

	# Submerged sloped sandy foreshore skirts (welded seamlessly to sloped BEACH tiles — ZERO vertical walls!)
	if sand_n:
		_emit_submerged_sand_skirt(st_grass, Vector3(x0, 0, z0), Vector3(x1, 0, z0), Vector3(0, 0, 1), y_top, by, _corner_sea_weight(cx, cz), _corner_sea_weight(cx + 1, cz))
	if sand_s:
		_emit_submerged_sand_skirt(st_grass, Vector3(x1, 0, z1), Vector3(x0, 0, z1), Vector3(0, 0, -1), y_top, by, _corner_sea_weight(cx + 1, cz + 1), _corner_sea_weight(cx, cz + 1))
	if sand_w:
		_emit_submerged_sand_skirt(st_grass, Vector3(x0, 0, z1), Vector3(x0, 0, z0), Vector3(1, 0, 0), y_top, by, _corner_sea_weight(cx, cz + 1), _corner_sea_weight(cx, cz))
	if sand_e:
		_emit_submerged_sand_skirt(st_grass, Vector3(x1, 0, z0), Vector3(x1, 0, z1), Vector3(-1, 0, 0), y_top, by, _corner_sea_weight(cx + 1, cz), _corner_sea_weight(cx + 1, cz + 1))

	# Water surface quad (exact tile footprint; coastal sand swash underlay is emitted once per wet beach cell to prevent 3x Z-fighting!)
	var shore_f := 0.25 if g == IsleTileMapScript.Ground.SEA else 0.55
	var col_w := Color(0.0, shore_f, 0.0, 1.0)
	_acre_has_water = true
	st_water.set_color(col_w)
	st_water.set_normal(Vector3.UP)
	st_water.set_uv(Vector2(0, 0)); st_water.add_vertex(Vector3(x0, wy, z0))
	st_water.set_uv(Vector2(1, 0)); st_water.add_vertex(Vector3(x1, wy, z0))
	st_water.set_uv(Vector2(1, 1)); st_water.add_vertex(Vector3(x1, wy, z1))
	st_water.set_uv(Vector2(0, 0)); st_water.add_vertex(Vector3(x0, wy, z0))
	st_water.set_uv(Vector2(1, 1)); st_water.add_vertex(Vector3(x1, wy, z1))
	st_water.set_uv(Vector2(0, 1)); st_water.add_vertex(Vector3(x0, wy, z1))

	# M7 4-Direction Sculpted Waterfall Curtain + Plunge Foam Apron + Dual-Crossed Mist Quads!
	# Use _neighbor_height_for_mesh (avoiding OOB drops) & require lv >= 2 or water neighbor (avoiding dry L0 beach waterfalls!)
	for nb in [[0, 1, Vector3(0, 0, 1)], [1, 0, Vector3(1, 0, 0)], [-1, 0, Vector3(-1, 0, 0)], [0, -1, Vector3(0, 0, -1)]]:
		var ndx := int(nb[0])
		var ndz := int(nb[1])
		var nbx := cx + ndx
		var nbz := cz + ndz
		var nlv := _neighbor_height_for_mesh(nbx, nbz, lv)
		if nlv < lv and (lv >= 2 or tile_map.is_water_cell(nbx, nbz)):
			var ny := IsleTileMapScript.tier_y(nlv) - WATER_DROP
			var nrm: Vector3 = nb[2] as Vector3
			var right_ax := Vector3.UP.cross(nrm).normalized()
			var rx_i := int(round(right_ax.x))
			var rz_i := int(round(right_ax.z))
			var join_l := (tile_map.is_water_cell(cx - rx_i, cz - rz_i) and tile_map.get_height(cx - rx_i, cz - rz_i) == lv and _neighbor_height_for_mesh(cx - rx_i + ndx, cz - rz_i + ndz, lv) < lv)
			var join_r := (tile_map.is_water_cell(cx + rx_i, cz + rz_i) and tile_map.get_height(cx + rx_i, cz + rz_i) == lv and _neighbor_height_for_mesh(cx + rx_i + ndx, cz + rz_i + ndz, lv) < lv)
			_emit_waterfall_curtain(st_water, st_mist, Vector3((x0 + x1) * 0.5, 0.0, (z0 + z1) * 0.5), nrm, right_ax, (x1 - x0) * 0.5, wy, ny, join_l, join_r)
	# Cohesive sloped earthen/pebble bank rim (NEVER trim CHAMFER_CUT off square architectural docks/piers!)
	if dry_n:
		var arch_n := _is_architectural_cell(cx, cz - 1)
		var trim_l := maxf(cut_nw, CHAMFER_CUT if (not arch_n and not dry_w and tile_map.is_water_cell(cx - 1, cz - 1)) else 0.0)
		var trim_r := maxf(cut_ne, CHAMFER_CUT if (not arch_n and not dry_e and tile_map.is_water_cell(cx + 1, cz - 1)) else 0.0)
		var ng_n := tile_map.get_ground(cx, cz - 1)
		var nat_n := not arch_n and ng_n != IsleTileMapScript.Ground.BEACH and ng_n != IsleTileMapScript.Ground.ROCK_SHORE
		var pn_l := (trim_l > 0.0) or _is_water_bank_endpoint_pinned(cx, cz - 1, cx - 1, cz - 1, cx - 1, cz, lv)
		var pn_r := (trim_r > 0.0) or _is_water_bank_endpoint_pinned(cx, cz - 1, cx + 1, cz - 1, cx + 1, cz, lv)
		_emit_bank_span(st_cliff, Vector3(x0 + trim_l, 0, z0), Vector3(x1 - trim_r, 0, z0), y_top, by, Vector3(0, 0, 1), uv_earth, uv_stone_a, pn_l, pn_r, nat_n)
	if dry_s:
		var arch_s := _is_architectural_cell(cx, cz + 1)
		var trim_l := maxf(cut_sw, CHAMFER_CUT if (not arch_s and not dry_w and tile_map.is_water_cell(cx - 1, cz + 1)) else 0.0)
		var trim_r := maxf(cut_se, CHAMFER_CUT if (not arch_s and not dry_e and tile_map.is_water_cell(cx + 1, cz + 1)) else 0.0)
		var ng_s := tile_map.get_ground(cx, cz + 1)
		var nat_s := not arch_s and ng_s != IsleTileMapScript.Ground.BEACH and ng_s != IsleTileMapScript.Ground.ROCK_SHORE
		var ps_l := (trim_r > 0.0) or _is_water_bank_endpoint_pinned(cx, cz + 1, cx + 1, cz + 1, cx + 1, cz, lv)
		var ps_r := (trim_l > 0.0) or _is_water_bank_endpoint_pinned(cx, cz + 1, cx - 1, cz + 1, cx - 1, cz, lv)
		_emit_bank_span(st_cliff, Vector3(x1 - trim_r, 0, z1), Vector3(x0 + trim_l, 0, z1), y_top, by, Vector3(0, 0, -1), uv_earth, uv_stone_a, ps_l, ps_r, nat_s)
	if dry_w:
		var arch_w := _is_architectural_cell(cx - 1, cz)
		var trim_t := maxf(cut_nw, CHAMFER_CUT if (not arch_w and not dry_n and tile_map.is_water_cell(cx - 1, cz - 1)) else 0.0)
		var trim_b := maxf(cut_sw, CHAMFER_CUT if (not arch_w and not dry_s and tile_map.is_water_cell(cx - 1, cz + 1)) else 0.0)
		var ng_w := tile_map.get_ground(cx - 1, cz)
		var nat_w := not arch_w and ng_w != IsleTileMapScript.Ground.BEACH and ng_w != IsleTileMapScript.Ground.ROCK_SHORE
		var pw_l := (trim_b > 0.0) or _is_water_bank_endpoint_pinned(cx - 1, cz, cx - 1, cz + 1, cx, cz + 1, lv)
		var pw_r := (trim_t > 0.0) or _is_water_bank_endpoint_pinned(cx - 1, cz, cx - 1, cz - 1, cx, cz - 1, lv)
		_emit_bank_span(st_cliff, Vector3(x0, 0, z1 - trim_b), Vector3(x0, 0, z0 + trim_t), y_top, by, Vector3(1, 0, 0), uv_earth, uv_stone_a, pw_l, pw_r, nat_w)
	if dry_e:
		var arch_e := _is_architectural_cell(cx + 1, cz)
		var trim_t := maxf(cut_ne, CHAMFER_CUT if (not arch_e and not dry_n and tile_map.is_water_cell(cx + 1, cz - 1)) else 0.0)
		var trim_b := maxf(cut_se, CHAMFER_CUT if (not arch_e and not dry_s and tile_map.is_water_cell(cx + 1, cz + 1)) else 0.0)
		var ng_e := tile_map.get_ground(cx + 1, cz)
		var nat_e := not arch_e and ng_e != IsleTileMapScript.Ground.BEACH and ng_e != IsleTileMapScript.Ground.ROCK_SHORE
		var pe_l := (trim_t > 0.0) or _is_water_bank_endpoint_pinned(cx + 1, cz, cx + 1, cz - 1, cx, cz - 1, lv)
		var pe_r := (trim_b > 0.0) or _is_water_bank_endpoint_pinned(cx + 1, cz, cx + 1, cz + 1, cx, cz + 1, lv)
		_emit_bank_span(st_cliff, Vector3(x1, 0, z0 + trim_t), Vector3(x1, 0, z1 - trim_b), y_top, by, Vector3(-1, 0, 0), uv_earth, uv_stone_a, pe_l, pe_r, nat_e)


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
	_acre_has_water = true
	_acre_has_mist = true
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
	if style == "natural_dirt_ramp":
		style = "natural_ramp"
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
	_acre_has_cliff = true
	st.set_color(Color.WHITE)
	st.set_normal(n)
	st.set_uv(uv)
	st.add_vertex(a); st.add_vertex(b); st.add_vertex(c)
	st.add_vertex(a); st.add_vertex(c); st.add_vertex(d)
