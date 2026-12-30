extends SceneTree
## Downtown Harbor / NYE Plaza 200 Chain-Detonating Firework Carts Benchmark (>= 120 FPS / < 8.33 ms).
## Constructs MaiValley's real downtown Harbor plaza:
##   - IsleHarborGen 112x96 Harbor Bay map (with Phase 6 NYE Plaza & Photo Stage coordinates)
##   - IsleTerrainChunks 3x3 active terrain chunks around plaza (real meshes + physics colliders)
##   - OutdoorBuildingBuilder downtown landmarks (harbor_cafe, harbor_clock_tower, harbor_port_arch, harbor_hill_pavilion)
##   - IsleWorldProps mounted & ticking in active NYE celebration state
##   - 12 active ValleyResidentActor voxel rigs positioned across the plaza / photo stage
##   - 200 chain-detonating NYE Celebration Firework Carts (跨年连环爆裂礼炮车) simulating:
##       1. Physics bounce / knockback + ground restitution + plaza bounds containment
##       2. Multi-spark voxel burst particles (up to 2,400 concurrent 3D voxel sparks)
##       3. Shockwave neighbor chain-detonation queries (radial 4.6m chain wave)
##       4. Dynamic light intensity pulses
##       5. Prioritized spatial audio trigger requests with burst coalescing
##
## Usage:
##   GODOT_BIN=/tmp/mv-runtime/godot $GODOT_BIN --headless --path godot --script tools/isle_plaza_200_firework_carts_bench.gd
##   Optional user args after `--`:
##     --mode=optimized|baseline  (default: optimized; baseline runs naive unbatched Dictionary/Node3D/O(N^2) path for A/B comparison)
##     --frames=600               (measured frames after warmup, default: 600)
##     --warmup=60                (warmup frames, default: 60)

const IsleHarborGenScript = preload("res://scripts/isle/world/isle_harbor_gen.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleTerrainChunksScript = preload("res://scripts/isle/world/isle_terrain_chunks.gd")
const IsleWorldPropsScript = preload("res://scripts/isle/world/isle_world_props.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const ValleyCatalogScript = preload("res://scripts/valley_catalog.gd")
const ValleyResidentActorScript = preload("res://scripts/valley_resident_actor.gd")
const OutdoorBuildingBuilderScript = preload("res://scripts/outdoor_building_builder.gd")

const CART_COUNT: int = 200
const SPARKS_PER_BURST: int = 12
const MAX_SPARKS: int = CART_COUNT * SPARKS_PER_BURST
const SHOCKWAVE_RADIUS: float = 4.6
const SHOCKWAVE_RADIUS_SQ: float = SHOCKWAVE_RADIUS * SHOCKWAVE_RADIUS
const GRAVITY: float = -14.8
const PLAZA_HALF_X: float = 18.0
const PLAZA_HALF_Z: float = 16.0
const LIGHT_POOL_SIZE: int = 6
const AUDIO_BUDGET_PER_FRAME: int = 8
const AUDIO_RING_SIZE: int = 64
const GRID_CELL_M: float = 5.0
const GRID_DIM_X: int = 10
const GRID_DIM_Z: int = 10
const GRID_MIN_X: float = -25.0
const GRID_MIN_Z: float = -25.0
const TARGET_MS: float = 8.33

const BURST_PALETTE: Array[Color] = [
	Color(1.0, 0.42, 0.36, 1.0),
	Color(1.0, 0.84, 0.34, 1.0),
	Color(0.45, 0.90, 1.0, 1.0),
	Color(0.96, 0.56, 0.94, 1.0),
	Color(0.56, 1.0, 0.64, 1.0),
]

var _mode: String = "optimized"
var _measured_frames: int = 600
var _warmup_frames: int = 60

var _stage: Node3D = null
var _plaza_center: Vector3 = Vector3.ZERO
var _tile_map: IsleTileMapScript = null
var _catalog: ValleyCatalog = null
var _db: IsleContentDBScript = null
var _chunks: IsleTerrainChunksScript = null
var _world_props: IsleWorldPropsScript = null
var _residents: Array[ValleyResidentActorScript] = []

# Optimized SoA simulation buffers (zero per-frame heap allocations)
var _cart_pos: PackedVector3Array = PackedVector3Array()
var _cart_vel: PackedVector3Array = PackedVector3Array()
var _cart_fuse: PackedFloat32Array = PackedFloat32Array()
var _cart_cooldown: PackedFloat32Array = PackedFloat32Array()
var _cart_recoil: PackedFloat32Array = PackedFloat32Array()
var _cart_color_idx: PackedInt32Array = PackedInt32Array()
var _cart_detonations: PackedInt32Array = PackedInt32Array()
var _cart_bounces: PackedInt32Array = PackedInt32Array()
var _cart_mm: MultiMeshInstance3D = null
var _cart_mm_data: MultiMesh = null

var _spark_life: PackedFloat32Array = PackedFloat32Array()
var _spark_expire_at: PackedFloat32Array = PackedFloat32Array()
var _spark_active_count: int = 0
var _spark_write_cursor: int = 0
var _spark_mm: MultiMeshInstance3D = null
var _spark_mm_data: MultiMesh = null
var _spark_shader_mat: ShaderMaterial = null
var _sim_time: float = 0.0

# Flat O(N) spatial hash grid (linked-list head/next in PackedInt32Array)
var _grid_head: PackedInt32Array = PackedInt32Array()
var _grid_next: PackedInt32Array = PackedInt32Array()
var _chain_queue: PackedInt32Array = PackedInt32Array()
var _chain_queue_count: int = 0

# Pooled dynamic light pulse slots
var _light_nodes: Array[OmniLight3D] = []
var _light_pos: PackedVector3Array = PackedVector3Array()
var _light_energy: PackedFloat32Array = PackedFloat32Array()
var _light_color: PackedColorArray = PackedColorArray()
var _light_cursor: int = 0

# Fixed ring buffer for prioritized spatial audio trigger requests
var _audio_pos: PackedVector3Array = PackedVector3Array()
var _audio_prio: PackedInt32Array = PackedInt32Array()
var _audio_gain: PackedFloat32Array = PackedFloat32Array()
var _audio_pitch: PackedFloat32Array = PackedFloat32Array()
var _audio_head: int = 0
var _audio_emitted: int = 0
var _audio_coalesced: int = 0

# Baseline naive containers (used ONLY in --mode=baseline)
var _naive_carts: Array[Dictionary] = []
var _naive_sparks: Array[Dictionary] = []
var _naive_lights: Array[Dictionary] = []
var _naive_audio_reqs: Array[Dictionary] = []
var _naive_spark_mesh: BoxMesh = null
var _naive_spark_mat: StandardMaterial3D = null
var _naive_root: Node3D = null

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _total_detonations: int = 0
var _peak_sparks: int = 0
var _total_bounces: int = 0
var _total_neighbor_hits: int = 0
var _listener_pos: Vector3 = Vector3.ZERO
var _tick_count: int = 0


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		OS.low_processor_usage_mode = false
		OS.low_processor_usage_mode_sleep_usec = 0
	for raw_a in OS.get_cmdline_user_args():
		var a := String(raw_a).strip_edges()
		if a.begins_with("--mode="):
			_mode = a.substr("--mode=".length()).to_lower()
		elif a.begins_with("--frames="):
			_measured_frames = maxi(60, int(a.substr("--frames=".length())))
		elif a.begins_with("--warmup="):
			_warmup_frames = maxi(10, int(a.substr("--warmup=".length())))
	call_deferred("_run_bench")


func _percentile(sorted_vals: PackedFloat64Array, p: float) -> float:
	if sorted_vals.is_empty():
		return 0.0
	var idx := clampi(int(roundf((float(sorted_vals.size() - 1)) * p)), 0, sorted_vals.size() - 1)
	return sorted_vals[idx]


func _build_downtown_plaza() -> void:
	_stage = Node3D.new()
	_stage.name = "Plaza200CartsBenchStage"
	root.add_child(_stage)

	var cam := Camera3D.new()
	cam.name = "BenchCam"
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 17.375
	_stage.add_child(cam)

	_db = IsleContentDBScript.new()
	_db.load_all()
	_catalog = ValleyCatalogScript.new()

	var hdata: Dictionary = IsleHarborGenScript.generate_harbor_map(_db)
	_tile_map = hdata["tile_map"] as IsleTileMapScript
	var po: Vector2i = hdata["plaza_origin"] as Vector2i
	var psize: Vector2i = IsleHarborGenScript.PLAZA_SIZE
	var cx_mid := float(po.x) + float(psize.x) * 0.5
	var cz_mid := float(po.y) + float(psize.y) * 0.5
	var wx := IsleTileMapScript.ORIGIN_X + cx_mid * IsleTileMapScript.TILE_SIZE_M
	var wz := IsleTileMapScript.ORIGIN_Z + cz_mid * IsleTileMapScript.TILE_SIZE_M
	var wy := _tile_map.world_surface_y(wx, wz)
	_plaza_center = Vector3(wx, wy, wz)
	_listener_pos = _plaza_center + Vector3(0.0, 1.5, 4.0)

	cam.position = _plaza_center + Vector3(0.0, 15.0, 22.0)
	cam.look_at(_plaza_center, Vector3.UP)

	# Real terrain chunks (3x3 active window around downtown plaza)
	var mat_ground := ShaderMaterial.new()
	if ResourceLoader.exists("res://shaders/meadow_grass.gdshader"):
		mat_ground.shader = load("res://shaders/meadow_grass.gdshader") as Shader
	_chunks = IsleTerrainChunksScript.new()
	_chunks.name = "PlazaTerrainChunks"
	_stage.add_child(_chunks)
	_chunks.setup(_tile_map, _catalog, mat_ground)
	var center_acre := Vector2i(
		clampi(int(floor(cx_mid / float(IsleTileMapScript.ACRE_SIZE))), 0, IsleTileMapScript.ACRES_X - 1),
		clampi(int(floor(cz_mid / float(IsleTileMapScript.ACRE_SIZE))), 0, IsleTileMapScript.ACRES_Z - 1)
	)
	_chunks.set_active_window(center_acre, 1, true, false)

	# Real downtown landmark buildings via OutdoorBuildingBuilder
	var landmarks_root := Node3D.new()
	landmarks_root.name = "DowntownLandmarks"
	_stage.add_child(landmarks_root)
	var bldg_specs: Array[Dictionary] = [
		{
			"id": "bench_harbor_cafe",
			"style": "harbor_cafe",
			"width": 7.6,
			"depth": 5.4,
			"stories": 2,
			"roof_type": "gable",
			"offset": Vector3(-11.0, 0.0, -10.5),
		},
		{
			"id": "bench_clock_tower",
			"style": "harbor_clock_tower",
			"width": 3.4,
			"depth": 3.4,
			"stories": 3,
			"roof_type": "pyramid",
			"offset": Vector3(8.5, 0.0, -11.0),
		},
		{
			"id": "bench_port_arch",
			"style": "harbor_port_arch",
			"width": 6.4,
			"depth": 2.4,
			"stories": 1,
			"roof_type": "flat",
			"offset": Vector3(0.0, 0.0, 12.0),
		},
		{
			"id": "bench_market_stall",
			"style": "shop_general",
			"width": 4.8,
			"depth": 3.6,
			"stories": 1,
			"roof_type": "gable",
			"offset": Vector3(-12.5, 0.0, 4.5),
		},
	]
	for bspec in bldg_specs:
		var off: Vector3 = bspec["offset"] as Vector3
		var bn: Node3D = OutdoorBuildingBuilderScript.build_building_node(bspec, _catalog)
		if bn != null:
			bn.position = _plaza_center + off
			landmarks_root.add_child(bn)

	# Real IsleWorldProps mounted & ticking in NYE celebration state
	_world_props = IsleWorldPropsScript.new()
	_world_props.name = "PlazaWorldProps"
	_stage.add_child(_world_props)
	_world_props.setup(_tile_map, _catalog, _db, "winter", false)
	_world_props.sync_harbor_clock_tower({"hour": 0, "minute": 0, "second": 1, "year": 2027}, true, "2027", true)

	# 12 active ValleyResidentActor voxel rigs across the Phase 6 NYE photo stage / plaza
	var char_ids: Array[String] = ["marina", "maple", "claire", "rowan", "jun", "nina"]
	for i in range(12):
		var actor := ValleyResidentActorScript.new()
		actor.name = "PlazaResident_%02d" % i
		_stage.add_child(actor)
		var ring_ang := TAU * float(i) / 12.0
		var ring_r := 5.5 + float(i % 2) * 2.2
		var apos := _plaza_center + Vector3(cos(ring_ang) * ring_r, 0.0, sin(ring_ang) * ring_r - 2.0)
		var cid := char_ids[i % char_ids.size()]
		actor.setup_resident("res://assets/characters/%s_front.png" % cid, apos, {}, -28.5, 0.0)
		if i % 3 == 0:
			actor.look_at_curiosity(_plaza_center + Vector3(0.0, 2.5, 0.0), 30.0, true)
		_residents.append(actor)


func _init_optimized_carts() -> void:
	_rng.seed = 20270101
	_cart_pos.resize(CART_COUNT)
	_cart_vel.resize(CART_COUNT)
	_cart_fuse.resize(CART_COUNT)
	_cart_cooldown.resize(CART_COUNT)
	_cart_recoil.resize(CART_COUNT)
	_cart_color_idx.resize(CART_COUNT)
	_cart_detonations.resize(CART_COUNT)
	_cart_bounces.resize(CART_COUNT)
	_grid_head.resize(GRID_DIM_X * GRID_DIM_Z)
	_grid_next.resize(CART_COUNT)
	_chain_queue.resize(CART_COUNT)

	for i in range(CART_COUNT):
		var gx := i % 20
		var gz := i / 20
		var lx := -14.25 + float(gx) * 1.50 + _rng.randf_range(-0.22, 0.22)
		var lz := -10.50 + float(gz) * 2.10 + _rng.randf_range(-0.22, 0.22)
		_cart_pos[i] = Vector3(lx, 0.35 + _rng.randf_range(0.0, 0.6), lz)
		_cart_vel[i] = Vector3(_rng.randf_range(-0.6, 0.6), _rng.randf_range(0.5, 2.2), _rng.randf_range(-0.6, 0.6))
		_cart_fuse[i] = _rng.randf_range(0.05, 1.35)
		_cart_cooldown[i] = 0.0
		_cart_recoil[i] = 0.0
		_cart_color_idx[i] = i % BURST_PALETTE.size()
		_cart_detonations[i] = 0
		_cart_bounces[i] = 0

	# Batched MultiMesh for all 200 firework carts (1 draw call!)
	var cart_box := BoxMesh.new()
	cart_box.size = Vector3(0.72, 0.62, 0.94)
	var cart_mat := StandardMaterial3D.new()
	cart_mat.vertex_color_use_as_albedo = true
	cart_mat.roughness = 0.72
	cart_box.material = cart_mat

	_cart_mm_data = MultiMesh.new()
	_cart_mm_data.transform_format = MultiMesh.TRANSFORM_3D
	_cart_mm_data.use_colors = true
	_cart_mm_data.mesh = cart_box
	_cart_mm_data.instance_count = CART_COUNT
	for i in range(CART_COUNT):
		_cart_mm_data.set_instance_color(i, BURST_PALETTE[_cart_color_idx[i]])
	_cart_mm = MultiMeshInstance3D.new()
	_cart_mm.name = "FireworkCartsMultiMesh"
	_cart_mm.position = _plaza_center
	_cart_mm.multimesh = _cart_mm_data
	_cart_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_stage.add_child(_cart_mm)

	# Batched GPU-simulated MultiMesh for up to 2,400 concurrent 3D voxel sparks (1 draw call, O(bursts) CPU!)
	_spark_life.resize(MAX_SPARKS)
	_spark_expire_at.resize(MAX_SPARKS)
	for s in range(MAX_SPARKS):
		_spark_life[s] = 0.0
		_spark_expire_at[s] = -1.0
	_spark_active_count = 0
	_spark_write_cursor = 0
	_sim_time = 0.0

	var spark_shader := Shader.new()
	spark_shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled;
uniform float sim_time = 0.0;
uniform float gravity = -10.064;
varying vec3 v_col;
varying float v_fade;
void vertex() {
	float birth = INSTANCE_CUSTOM.w;
	float age = max(0.0, sim_time - birth);
	float max_life = max(0.05, length(COLOR.rgb) > 0.0 ? COLOR.a : 0.8);
	float u = clamp(1.0 - age / max_life, 0.0, 1.0);
	float sc = (u > 0.0) ? (0.25 + u * 1.05) : 0.0;
	vec3 vel = INSTANCE_CUSTOM.xyz;
	vec3 off = vel * age + vec3(0.0, 0.5 * gravity * age * age, 0.0);
	VERTEX = VERTEX * sc + off;
	v_col = COLOR.rgb;
	v_fade = u;
}
void fragment() {
	if (v_fade <= 0.001) { discard; }
	ALBEDO = v_col * v_fade;
}
"""
	_spark_shader_mat = ShaderMaterial.new()
	_spark_shader_mat.shader = spark_shader
	var spark_box := BoxMesh.new()
	spark_box.size = Vector3(0.18, 0.18, 0.18)
	spark_box.material = _spark_shader_mat

	_spark_mm_data = MultiMesh.new()
	_spark_mm_data.transform_format = MultiMesh.TRANSFORM_3D
	_spark_mm_data.use_colors = true
	_spark_mm_data.use_custom_data = true
	_spark_mm_data.mesh = spark_box
	_spark_mm_data.instance_count = MAX_SPARKS
	_spark_mm_data.visible_instance_count = MAX_SPARKS
	for s in range(MAX_SPARKS):
		_spark_mm_data.set_instance_custom_data(s, Color(0.0, 0.0, 0.0, -999.0))
	_spark_mm = MultiMeshInstance3D.new()
	_spark_mm.name = "FireworkSparksMultiMesh"
	_spark_mm.position = _plaza_center
	_spark_mm.multimesh = _spark_mm_data
	_spark_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_stage.add_child(_spark_mm)

	# 6-slot pooled dynamic OmniLight3D pulse cluster
	_light_pos.resize(LIGHT_POOL_SIZE)
	_light_energy.resize(LIGHT_POOL_SIZE)
	_light_color.resize(LIGHT_POOL_SIZE)
	for li in range(LIGHT_POOL_SIZE):
		var light := OmniLight3D.new()
		light.name = "FwLightPool_%d" % li
		light.omni_range = 7.5
		light.light_energy = 0.0
		light.visible = false
		_stage.add_child(light)
		_light_nodes.append(light)
		_light_energy[li] = 0.0

	# Preallocated spatial audio ring buffer
	_audio_pos.resize(AUDIO_RING_SIZE)
	_audio_prio.resize(AUDIO_RING_SIZE)
	_audio_gain.resize(AUDIO_RING_SIZE)
	_audio_pitch.resize(AUDIO_RING_SIZE)
	_audio_head = 0
	_audio_emitted = 0
	_audio_coalesced = 0


func _init_baseline_carts() -> void:
	_rng.seed = 20270101
	_naive_root = Node3D.new()
	_naive_root.name = "NaiveBaselineRoot"
	_naive_root.position = _plaza_center
	_stage.add_child(_naive_root)
	_naive_spark_mesh = BoxMesh.new()
	_naive_spark_mesh.size = Vector3(0.18, 0.18, 0.18)
	_naive_spark_mat = StandardMaterial3D.new()
	_naive_spark_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_naive_spark_mat.albedo_color = Color(1.0, 0.78, 0.35, 1.0)
	var cart_mesh := BoxMesh.new()
	cart_mesh.size = Vector3(0.72, 0.62, 0.94)
	for i in range(CART_COUNT):
		var gx := i % 20
		var gz := i / 20
		var p := Vector3(-14.25 + float(gx) * 1.50 + _rng.randf_range(-0.22, 0.22), 0.35 + _rng.randf_range(0.0, 0.6), -10.50 + float(gz) * 2.10 + _rng.randf_range(-0.22, 0.22))
		var mi := MeshInstance3D.new()
		mi.mesh = cart_mesh
		mi.position = p
		_naive_root.add_child(mi)
		_naive_carts.append({
			"node": mi,
			"pos": p,
			"vel": Vector3(_rng.randf_range(-0.6, 0.6), _rng.randf_range(0.5, 2.2), _rng.randf_range(-0.6, 0.6)),
			"fuse": _rng.randf_range(0.05, 1.35),
			"cooldown": 0.0,
			"recoil": 0.0,
			"color": BURST_PALETTE[i % BURST_PALETTE.size()],
			"detonations": 0,
		})


func _emit_spark_burst_opt(origin: Vector3, col: Color) -> void:
	var birth := _sim_time
	var base_orig := Vector3(origin.x, origin.y + 0.45, origin.z)
	var xf := Transform3D(Basis.IDENTITY, base_orig)
	for s in range(SPARKS_PER_BURST):
		var slot := _spark_write_cursor
		_spark_write_cursor = (slot + 1) % MAX_SPARKS
		var ang := (TAU * float(s) / float(SPARKS_PER_BURST)) + _rng.randf_range(-0.18, 0.18)
		var spd := _rng.randf_range(3.2, 7.8)
		var vy := _rng.randf_range(4.2, 9.6)
		var ml := _rng.randf_range(0.55, 1.05)
		if _spark_expire_at[slot] <= birth:
			_spark_active_count += 1
		_spark_life[slot] = ml
		_spark_expire_at[slot] = birth + ml
		_spark_mm_data.set_instance_transform(slot, xf)
		_spark_mm_data.set_instance_custom_data(slot, Color(cos(ang) * spd, vy, sin(ang) * spd, birth))
		_spark_mm_data.set_instance_color(slot, Color(col.r, col.g, col.b, ml))


func _queue_audio_opt(local_pos: Vector3, prio: int, gain_db: float, pitch: float) -> void:
	var idx := _audio_head
	_audio_head = (_audio_head + 1) & (AUDIO_RING_SIZE - 1)
	_audio_pos[idx] = local_pos
	_audio_prio[idx] = prio
	_audio_gain[idx] = gain_db
	_audio_pitch[idx] = pitch


func _step_optimized(dt: float) -> void:
	_tick_count += 1
	_sim_time += dt
	var audio_budget_left := AUDIO_BUDGET_PER_FRAME

	# 1. Clear & populate flat O(N) spatial hash grid
	for gi in range(_grid_head.size()):
		_grid_head[gi] = -1
	for i in range(CART_COUNT):
		var p := _cart_pos[i]
		var cx := clampi(int((p.x - GRID_MIN_X) / GRID_CELL_M), 0, GRID_DIM_X - 1)
		var cz := clampi(int((p.z - GRID_MIN_Z) / GRID_CELL_M), 0, GRID_DIM_Z - 1)
		var cell := cz * GRID_DIM_X + cx
		_grid_next[i] = _grid_head[cell]
		_grid_head[cell] = i

	# 2. Physics bounce/knockback, fuse ticking, and collect detonations
	_chain_queue_count = 0
	for i in range(CART_COUNT):
		var p := _cart_pos[i]
		var v := _cart_vel[i]
		v.y += GRAVITY * dt
		p += v * dt
		if p.y < 0.31:
			p.y = 0.31
			if v.y < -1.1:
				v.y = -v.y * 0.52
				v.x *= 0.86
				v.z *= 0.86
				_cart_bounces[i] += 1
				_total_bounces += 1
			else:
				v.y = 0.0
				v.x *= 0.92
				v.z *= 0.92
		if p.x < -PLAZA_HALF_X:
			p.x = -PLAZA_HALF_X
			v.x = absf(v.x) * 0.65
		elif p.x > PLAZA_HALF_X:
			p.x = PLAZA_HALF_X
			v.x = -absf(v.x) * 0.65
		if p.z < -PLAZA_HALF_Z:
			p.z = -PLAZA_HALF_Z
			v.z = absf(v.z) * 0.65
		elif p.z > PLAZA_HALF_Z:
			p.z = PLAZA_HALF_Z
			v.z = -absf(v.z) * 0.65
		_cart_pos[i] = p
		_cart_vel[i] = v

		var rec := _cart_recoil[i]
		if rec > 0.0:
			_cart_recoil[i] = maxf(0.0, rec - dt * 3.8)
		var cd := _cart_cooldown[i]
		if cd > 0.0:
			_cart_cooldown[i] = maxf(0.0, cd - dt)
		var f := _cart_fuse[i] - dt
		if f <= 0.0:
			_chain_queue[_chain_queue_count] = i
			_chain_queue_count += 1
			_cart_fuse[i] = 1.05 + _rng.randf() * 0.75
			_cart_cooldown[i] = 0.48
		else:
			_cart_fuse[i] = f

	# 3. Resolve detonations + O(1)-neighborhood spatial hash chain-detonation queries
	for qi in range(_chain_queue_count):
		var src := _chain_queue[qi]
		var sp := _cart_pos[src]
		var col := BURST_PALETTE[_cart_color_idx[src]]
		_cart_detonations[src] += 1
		_total_detonations += 1
		_cart_recoil[src] = 1.0
		var sv := _cart_vel[src]
		sv.y += 5.4
		_cart_vel[src] = sv
		_emit_spark_burst_opt(sp, col)

		# Dynamic light pulse into fixed 6-slot pool
		var lslot := _light_cursor
		_light_cursor = (_light_cursor + 1) % LIGHT_POOL_SIZE
		_light_pos[lslot] = sp + Vector3(0.0, 1.1, 0.0)
		_light_energy[lslot] = 3.2
		_light_color[lslot] = col

		# Coalesced spatial audio request (priority 4 crowd firework burst, capped per frame)
		if audio_budget_left > 0:
			audio_budget_left -= 1
			var dist := sp.distance_to(_listener_pos - _plaza_center)
			var gain := clampf(-dist * 0.45, -24.0, -2.0)
			_queue_audio_opt(sp, 4, gain, _rng.randf_range(0.88, 1.16))
			_audio_emitted += 1
		else:
			_audio_coalesced += 1

		# 3x3 spatial hash cell query for shockwave knockback & neighbor chain detonation
		var gcx := clampi(int((sp.x - GRID_MIN_X) / GRID_CELL_M), 0, GRID_DIM_X - 1)
		var gcz := clampi(int((sp.z - GRID_MIN_Z) / GRID_CELL_M), 0, GRID_DIM_Z - 1)
		var x0 := maxi(0, gcx - 1)
		var x1 := mini(GRID_DIM_X - 1, gcx + 1)
		var z0 := maxi(0, gcz - 1)
		var z1 := mini(GRID_DIM_Z - 1, gcz + 1)
		for cz in range(z0, z1 + 1):
			var row := cz * GRID_DIM_X
			for cx in range(x0, x1 + 1):
				var nb := _grid_head[row + cx]
				while nb != -1:
					if nb != src:
						var dx := _cart_pos[nb].x - sp.x
						var dz := _cart_pos[nb].z - sp.z
						var d2 := dx * dx + dz * dz
						if d2 < SHOCKWAVE_RADIUS_SQ and d2 > 0.0001:
							_total_neighbor_hits += 1
							var inv_d := 1.0 / sqrt(d2)
							var falloff := 1.0 - (d2 / SHOCKWAVE_RADIUS_SQ)
							var nv := _cart_vel[nb]
							nv.x += dx * inv_d * falloff * 3.8
							nv.z += dz * inv_d * falloff * 3.8
							nv.y += falloff * 2.1
							_cart_vel[nb] = nv
							if _cart_cooldown[nb] <= 0.0 and _cart_fuse[nb] > 0.22:
								_cart_fuse[nb] = 0.08 + falloff * 0.14
					nb = _grid_next[nb]

	# 4. Update batched MultiMesh cart transforms in-place (zero allocations, zero full-buffer copy)
	var xform := Transform3D.IDENTITY
	for i in range(CART_COUNT):
		var rec := _cart_recoil[i]
		var sx := 1.0 + rec * 0.24
		xform.basis.x.x = sx
		xform.basis.y.y = 1.0 - rec * 0.20
		xform.basis.z.z = sx
		xform.origin = _cart_pos[i]
		_cart_mm_data.set_instance_transform(i, xform)

	# 5. GPU-instanced ballistic spark update = ONE shader uniform upload per frame (zero per-spark CPU loop!)
	_spark_shader_mat.set_shader_parameter("sim_time", _sim_time)
	var live_approx := mini(MAX_SPARKS, _spark_active_count)
	if live_approx > _peak_sparks:
		_peak_sparks = live_approx

	# 6. Decay pooled OmniLight3D slots
	for li in range(LIGHT_POOL_SIZE):
		var e := _light_energy[li]
		if e > 0.01:
			e = maxf(0.0, e - dt * 9.5)
			_light_energy[li] = e
			var ln := _light_nodes[li]
			ln.position = _plaza_center + _light_pos[li]
			ln.light_color = _light_color[li]
			ln.light_energy = e
			ln.visible = e > 0.02
		elif _light_nodes[li].visible:
			_light_nodes[li].visible = false


func _step_baseline(dt: float) -> void:
	_tick_count += 1
	var detonating: Array[int] = []
	for i in range(_naive_carts.size()):
		var c: Dictionary = _naive_carts[i]
		var p: Vector3 = c["pos"]
		var v: Vector3 = c["vel"]
		v.y += GRAVITY * dt
		p += v * dt
		if p.y < 0.31:
			p.y = 0.31
			if v.y < -1.1:
				v.y = -v.y * 0.52
				_total_bounces += 1
			else:
				v.y = 0.0
		p.x = clampf(p.x, -PLAZA_HALF_X, PLAZA_HALF_X)
		p.z = clampf(p.z, -PLAZA_HALF_Z, PLAZA_HALF_Z)
		c["pos"] = p
		c["vel"] = v
		(c["node"] as Node3D).position = p
		c["cooldown"] = maxf(0.0, float(c["cooldown"]) - dt)
		c["fuse"] = float(c["fuse"]) - dt
		if float(c["fuse"]) <= 0.0:
			detonating.append(i)
			c["fuse"] = 1.05 + _rng.randf() * 0.75
			c["cooldown"] = 0.48

	# Naive O(N^2) neighbor scan + unbatched MeshInstance3D sparks + unpooled OmniLight3D + uncoalesced audio
	for src in detonating:
		var sc: Dictionary = _naive_carts[src]
		var sp: Vector3 = sc["pos"]
		sc["detonations"] = int(sc["detonations"]) + 1
		_total_detonations += 1
		sc["vel"] = (sc["vel"] as Vector3) + Vector3(0.0, 5.4, 0.0)
		for s in range(SPARKS_PER_BURST):
			var smi := MeshInstance3D.new()
			smi.mesh = _naive_spark_mesh
			smi.material_override = _naive_spark_mat
			smi.position = sp + Vector3(0.0, 0.45, 0.0)
			_naive_root.add_child(smi)
			var ang := TAU * float(s) / float(SPARKS_PER_BURST)
			_naive_sparks.append({
				"node": smi,
				"pos": smi.position,
				"vel": Vector3(cos(ang) * 5.0, 6.5, sin(ang) * 5.0),
				"life": _rng.randf_range(0.55, 1.05),
			})
		var lt := OmniLight3D.new()
		lt.position = sp + Vector3(0.0, 1.1, 0.0)
		lt.light_energy = 3.2
		_naive_root.add_child(lt)
		_naive_lights.append({"node": lt, "energy": 3.2})
		_naive_audio_reqs.append({"pos": sp, "prio": 4, "gain": -6.0, "pitch": _rng.randf_range(0.88, 1.16)})
		_audio_emitted += 1
		for nb in range(_naive_carts.size()):
			if nb == src:
				continue
			var nc: Dictionary = _naive_carts[nb]
			var d := (nc["pos"] as Vector3).distance_to(sp)
			if d < SHOCKWAVE_RADIUS and d > 0.01:
				_total_neighbor_hits += 1
				var dir := ((nc["pos"] as Vector3) - sp) / d
				nc["vel"] = (nc["vel"] as Vector3) + dir * 2.5 + Vector3(0.0, 1.2, 0.0)
				if float(nc["cooldown"]) <= 0.0 and float(nc["fuse"]) > 0.22:
					nc["fuse"] = 0.12

	for si in range(_naive_sparks.size() - 1, -1, -1):
		var sd: Dictionary = _naive_sparks[si]
		var nl := float(sd["life"]) - dt
		if nl <= 0.0:
			(sd["node"] as Node3D).queue_free()
			_naive_sparks.remove_at(si)
		else:
			sd["life"] = nl
			var nv: Vector3 = sd["vel"]
			nv.y += GRAVITY * 0.68 * dt
			var np: Vector3 = (sd["pos"] as Vector3) + nv * dt
			sd["vel"] = nv
			sd["pos"] = np
			(sd["node"] as Node3D).position = np
	if _naive_sparks.size() > _peak_sparks:
		_peak_sparks = _naive_sparks.size()

	for li in range(_naive_lights.size() - 1, -1, -1):
		var ld: Dictionary = _naive_lights[li]
		var ne := float(ld["energy"]) - dt * 9.5
		if ne <= 0.02:
			(ld["node"] as Node3D).queue_free()
			_naive_lights.remove_at(li)
		else:
			ld["energy"] = ne
			(ld["node"] as OmniLight3D).light_energy = ne
	if _naive_audio_reqs.size() > 64:
		_naive_audio_reqs.clear()


func _run_bench() -> void:
	print("=== MaiValley Downtown Plaza 200 Exploding Firework Carts Benchmark (mode=%s) ===" % _mode)
	_build_downtown_plaza()
	if _mode == "baseline":
		_init_baseline_carts()
	else:
		_init_optimized_carts()

	# Let scene settle for 2 frames before warmup
	await process_frame
	await process_frame

	var dt := 1.0 / 120.0
	for _w in range(_warmup_frames):
		if _mode == "baseline":
			_step_baseline(dt)
		else:
			_step_optimized(dt)
		await process_frame

	# Snapshot metrics AFTER warmup
	var mem_before := int(Performance.get_monitor(Performance.MEMORY_STATIC))
	var obj_before := int(Performance.get_monitor(Performance.OBJECT_COUNT))
	var frame_ms_samples := PackedFloat64Array()
	frame_ms_samples.resize(_measured_frames)
	var sim_ms_samples := PackedFloat64Array()
	sim_ms_samples.resize(_measured_frames)
	var prev_tick := Time.get_ticks_usec()
	for fi in range(_measured_frames):
		var t_sim_0 := Time.get_ticks_usec()
		if _mode == "baseline":
			_step_baseline(dt)
		else:
			_step_optimized(dt)
		var sim_ms := float(Time.get_ticks_usec() - t_sim_0) / 1000.0
		sim_ms_samples[fi] = sim_ms
		await process_frame
		var now_tick := Time.get_ticks_usec()
		frame_ms_samples[fi] = float(now_tick - prev_tick) / 1000.0
		prev_tick = now_tick

	var mem_after := int(Performance.get_monitor(Performance.MEMORY_STATIC))
	var obj_after := int(Performance.get_monitor(Performance.OBJECT_COUNT))
	var draw_calls := int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	var primitives := int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))

	var sum_ms := 0.0
	var sum_sim_ms := 0.0
	for fi in range(_measured_frames):
		sum_ms += frame_ms_samples[fi]
		sum_sim_ms += sim_ms_samples[fi]
	var mean_ms := sum_ms / float(_measured_frames)
	var mean_sim_ms := sum_sim_ms / float(_measured_frames)
	frame_ms_samples.sort()
	sim_ms_samples.sort()
	var p50_ms := _percentile(frame_ms_samples, 0.50)
	var p95_ms := _percentile(frame_ms_samples, 0.95)
	var p99_ms := _percentile(frame_ms_samples, 0.99)
	var sim_p95_ms := _percentile(sim_ms_samples, 0.95)
	var fps_mean := 1000.0 / maxf(mean_ms, 0.001)
	var fps_p95 := 1000.0 / maxf(p95_ms, 0.001)
	var mem_delta_kb := float(mem_after - mem_before) / 1024.0
	var obj_delta := obj_after - obj_before
	var batch_count := (2 if _mode == "optimized" else (CART_COUNT + _peak_sparks))

	print(JSON.stringify({
		"mode": _mode,
		"carts": CART_COUNT,
		"residents": _residents.size(),
		"measured_frames": _measured_frames,
		"mean_frame_ms": snappedf(mean_ms, 0.001),
		"p50_frame_ms": snappedf(p50_ms, 0.001),
		"p95_frame_ms": snappedf(p95_ms, 0.001),
		"p99_frame_ms": snappedf(p99_ms, 0.001),
		"mean_sim_ms": snappedf(mean_sim_ms, 0.001),
		"p95_sim_ms": snappedf(sim_p95_ms, 0.001),
		"fps_mean": snappedf(fps_mean, 0.1),
		"fps_p95": snappedf(fps_p95, 0.1),
		"mem_delta_kb": snappedf(mem_delta_kb, 0.1),
		"obj_delta": obj_delta,
		"detonations": _total_detonations,
		"bounces": _total_bounces,
		"neighbor_hits": _total_neighbor_hits,
		"peak_sparks": _peak_sparks,
		"audio_emitted": _audio_emitted,
		"audio_coalesced": _audio_coalesced,
		"fx_batches_est": batch_count,
		"render_draw_calls": draw_calls,
		"render_primitives": primitives,
	}))

	var ok := true
	var fails: Array[String] = []
	if _total_detonations < CART_COUNT:
		ok = false
		fails.append("detonations=%d < %d" % [_total_detonations, CART_COUNT])
	if _peak_sparks < 600:
		ok = false
		fails.append("peak_sparks=%d < 600" % _peak_sparks)
	if _mode == "optimized":
		if mean_ms >= TARGET_MS:
			ok = false
			fails.append("mean_frame_ms=%.3f >= %.2f (<120 FPS)" % [mean_ms, TARGET_MS])
		if p95_ms >= TARGET_MS:
			ok = false
			fails.append("p95_frame_ms=%.3f >= %.2f (<120 FPS)" % [p95_ms, TARGET_MS])
		if obj_delta > 64:
			ok = false
			fails.append("obj_delta=%d > 64" % obj_delta)

	# Clean up stage before exit
	if _stage != null and is_instance_valid(_stage):
		_stage.queue_free()
	await process_frame

	if not ok:
		printerr("ISLE_PLAZA_200_CARTS_BENCH_FAIL mode=%s fails=%s" % [_mode, ", ".join(fails)])
		quit(1)
		return
	print("ISLE_PLAZA_200_CARTS_BENCH_PASS mode=%s mean_ms=%.3f p95_ms=%.3f p99_ms=%.3f fps_mean=%.1f obj_delta=%d peak_sparks=%d detonations=%d" % [
		_mode, mean_ms, p95_ms, p99_ms, fps_mean, obj_delta, _peak_sparks, _total_detonations
	])
	quit(0)
