extends Node3D
class_name ValleySceneLoader
## Mai Valley v3 (r20) · 室内外全参数化纯数据场景内核 + 动态 MultiMesh 硬件批渲染池 + 跨玩家家园 100% 兼容沙箱挂载器
## 核心职责 (r20 100x 性能与兼容重构):
##   1. 动态 MultiMesh 硬件实例化批渲染器 (ValleyMultiMeshBatcher):
##      按 (MeshRID + 多表面 ShaderMaterial RID 签名 + 投影模式) 自动将数百上千件静态/UGC 家具聚合成极少数 GPU MultiMeshInstance3D 批次，
##      完整保留玻璃发光、树叶随风摆动、39x5 自由涂装变体、2x2 Bayer X-Ray 镂空透视与实心投影；拖拽/脉冲弹跳时 O(1) 单槽检出与归还!
##   2. O(1) _records_by_uid 哈希索引 + .glb PackedScene / 程序化 ArrayMesh 共享缓存 + 批量加载静默聚合 (零冗余信号风暴)。
##   3. 智能零能量光源休眠 (visible=false 彻底释放 Forward+ 光照簇) + 28 盏活跃点光源视点优先预算控制。
##   4. 跨玩家串门 100% 兼容热挂载 (load_home_bundle) + 局部脏矩形增量寻路信号 (nav_region_dirty)。

signal structure_changed
signal nav_region_dirty(dirty_rect_xz: Rect2, affects_outdoor_flora: bool)
signal residents_roster_changed

const BubbleLayout = preload("res://scripts/bubble_layout.gd")
const Curtains = preload("res://scripts/valley_curtains.gd")
const MAX_ACTIVE_CLUSTER_LIGHTS: int = 28
const HIDDEN_MM_XF: Transform3D = Transform3D(
	Basis(Vector3(0.0001, 0.0, 0.0), Vector3(0.0, 0.0001, 0.0), Vector3(0.0, 0.0, 0.0001)),
	Vector3(0.0, -9999.0, 0.0)
)
const FLORA_CLEARING_IDS: Array[String] = [
	"street_cobble_plaza_3m", "stone_path_slab_2m", "terrain_pond_water_4m",
	"terrain_dirt_path_2m", "greenhouse_base_3m", "wood_bridge_3m",
	"stone_curb_4m", "stone_steps_2m", "fence_wood_2m", "terrain_cliff_rock_3m"
]
const BUILTIN_GLB_SURFACE_TOP_Y: Dictionary = {
	"in_kitchen_counter": 1.57,
	"in_dining_table_round": 1.35,
	"in_writing_desk": 1.35,
	"in_coffee_table_set": 0.91,
	"in_potting_bench": 1.23,
	"in_vanity_mirror_desk": 1.20,
	"prop_tea_table": 1.16,
	"outdoor_cafe_bistro_set": 1.17
}
const WALKABLE_SURFACE_HOST_IDS: Array[String] = [
	"wood_bridge_3m",
	"stone_steps_2m",
	"terrace_ledge_4m",
	"terrain_cliff_rock_3m",
	"terrain_mound_grass_4m",
	"ugc_tactical_crate_stack",
	"ugc_shipping_container"
]

var catalog: ValleyCatalog
var capability_bus: ValleyCapabilityBus
var outdoor_biome: String = "meadow_summer"
var transient_weather_base := ""
var scene_weather: String = "clear_pollen"
var last_time_preset: int = 0
var visual_preview_active: bool = false
var last_dusk_w: float = 0.0
var last_night_w: float = 0.0
var last_sun_dir_to_light: Vector3 = Vector3(0.34, 0.79, 0.51).normalized()
var last_weather_id: String = "clear_pollen"
var light_budget_focus_pos: Vector3 = Vector3.ZERO
var has_terrain_grid: bool = false
var terrain_grid_spec: Dictionary = {}
var current_scene_path: String = ""
var raw_scene_header: Dictionary = {}
var hud_bubble_delegate: bool = false
var is_indoor_scene: bool = false
var room_spec: Dictionary = {}
var outdoor_buildings: Array[Dictionary] = []
var selected_bldg_id: String = ""
var show_bldg_selection_ring: bool = false

var room_shell_node: Node3D = null
var indoor_window_rig: Node3D = null
var window_shaft_mat: ShaderMaterial = null
var dust_puff_mat: StandardMaterial3D = null
var dust_quad_mesh: QuadMesh = null

var buildings_root: Node3D
var bldg_nodes: Dictionary = {}
var blocks_root: Node3D
var multimesh_batches_root: Node3D
var residents_root: Node3D
var lights_root: Node3D
var tactile_fx_root: Node3D
var chemistry: UgcContextChemistry
var character_registry: ValleyCharacterRegistry

var spawned_records: Array[Dictionary] = []
var _records_by_uid: Dictionary = {}
var _surface_children: Dictionary = {}  # host uid -> child uid set
var night_point_lights: Array[Dictionary] = []
var always_point_lights: Array[Dictionary] = []
var day_window_lights: Array[OmniLight3D] = []
var resident_actors: Array[ValleyResidentActor] = []
var resident_mats: Array[ShaderMaterial] = []

# --- r20 · MultiMesh 硬件批渲染与性能遥测状态 ---
var batching_enabled: bool = true
var _is_bulk_loading: bool = false
var _mm_dirty_frames: int = 0
var _chemistry_dirty: bool = false
var _mm_batch_nodes: Array[MultiMeshInstance3D] = []
var _mm_styled_mesh_cache: Dictionary = {}
var _mm_batched_mesh_instances: int = 0
var _mm_total_candidate_meshes: int = 0
var _mm_standalone_meshes: int = 0
var _mm_last_rebuild_ms: float = 0.0
var _last_scene_load_ms: float = 0.0
var _active_visible_omni_lights: int = 0
var _sleeping_omni_lights: int = 0
var _last_guest_visit_report: Dictionary = {}

const GUEST_HYDRATION_BUDGET_MS: float = 2.0
var _guest_hydration_jobs: Array[Dictionary] = []
var _pending_cas_aliases: Dictionary = {}
var _hydrated_swap_count: int = 0
var _last_hydration_step_ms: float = 0.0


# Lay out the whole group once, after actors have moved and the camera has settled.
func _layout_bubbles() -> void:
	if not is_inside_tree():
		return
	var speakers: Array[ValleyResidentActor] = []
	for actor in resident_actors:
		if is_instance_valid(actor) and actor.bubble_mi.visible:
			speakers.append(actor)
	if not speakers.is_empty():
		var camera := get_viewport().get_camera_3d()
		if camera != null:
			BubbleLayout.place(speakers, camera)


func _on_bubble_changed(_id: String, _emote: String, _text: String, _active: bool) -> void:
	# Synchronous editor / RPC previews can query positions before the next draw.
	_layout_bubbles()


func setup(p_catalog: ValleyCatalog) -> void:
	RenderingServer.frame_pre_draw.connect(_layout_bubbles)
	catalog = p_catalog
	character_registry = ValleyCharacterRegistry.get_shared(catalog)
	buildings_root = Node3D.new()
	buildings_root.name = "ParametricBuildingsRoot"
	add_child(buildings_root)

	blocks_root = Node3D.new()
	blocks_root.name = "BlocksRoot"
	add_child(blocks_root)

	multimesh_batches_root = Node3D.new()
	multimesh_batches_root.name = "MultiMeshHardwareBatchesRoot"
	add_child(multimesh_batches_root)

	residents_root = Node3D.new()
	residents_root.name = "ResidentsScaleAnchors"
	add_child(residents_root)

	lights_root = Node3D.new()
	lights_root.name = "LightsRoot"
	add_child(lights_root)

	tactile_fx_root = Node3D.new()
	tactile_fx_root.name = "TactileSettleFxRoot"
	add_child(tactile_fx_root)

	window_shaft_mat = ShaderMaterial.new()
	window_shaft_mat.shader = load("res://shaders/window_light_shaft.gdshader")
	window_shaft_mat.render_priority = 4

	dust_puff_mat = StandardMaterial3D.new()
	dust_puff_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dust_puff_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dust_puff_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	dust_puff_mat.albedo_color = Color(0.96, 0.93, 0.85, 0.86)
	dust_puff_mat.render_priority = 5

	dust_quad_mesh = QuadMesh.new()
	dust_quad_mesh.size = Vector2(0.085, 0.085)

	capability_bus = ValleyCapabilityBus.new()
	capability_bus.name = "CapabilityEventBusRoot"
	capability_bus.setup(catalog)
	add_child(capability_bus)

	chemistry = UgcContextChemistry.new()
	chemistry.name = "ChemistryEasterEggsRoot"
	add_child(chemistry)
	structure_changed.connect(_schedule_chemistry_rebuild)


func _schedule_chemistry_rebuild() -> void:
	_chemistry_dirty = true


func _process(_delta: float) -> void:
	if not _guest_hydration_jobs.is_empty() and not _is_bulk_loading:
		pump_guest_hydrations(GUEST_HYDRATION_BUDGET_MS)
	if _mm_dirty_frames > 0:
		_mm_dirty_frames -= 1
		if _mm_dirty_frames == 0:
			rebuild_multimesh_batches()
	if _chemistry_dirty and not _is_bulk_loading:
		_chemistry_dirty = false
		if chemistry != null:
			chemistry.rebuild_for_scene(self, catalog, false)


func _cancel_and_drain_hydration_tasks() -> void:
	for job in _guest_hydration_jobs:
		var tid: int = int(job.get("task_id", -1))
		if tid >= 0:
			WorkerThreadPool.wait_for_task_completion(tid)
	_guest_hydration_jobs.clear()
	_pending_cas_aliases.clear()


func clear_scene() -> void:
	_cancel_and_drain_hydration_tasks()
	_mm_dirty_frames = 0
	_chemistry_dirty = false
	clear_multimesh_batches(false)
	indoor_window_rig = null
	if room_shell_node != null:
		room_shell_node.queue_free()
		room_shell_node = null
	for c in buildings_root.get_children():
		c.queue_free()
	bldg_nodes.clear()
	outdoor_buildings.clear()
	selected_bldg_id = ""
	has_terrain_grid = false
	terrain_grid_spec = {}
	for c in blocks_root.get_children():
		c.queue_free()
	for c in residents_root.get_children():
		c.queue_free()
	for c in lights_root.get_children():
		c.queue_free()
	for c in tactile_fx_root.get_children():
		c.queue_free()
	if capability_bus != null:
		capability_bus.clear_scene_state()
	if chemistry != null:
		chemistry.clear_all()
	spawned_records.clear()
	_records_by_uid.clear()
	_surface_children.clear()
	night_point_lights.clear()
	always_point_lights.clear()
	day_window_lights.clear()
	resident_actors.clear()
	resident_mats.clear()
	_active_visible_omni_lights = 0
	_sleeping_omni_lights = 0


func load_scene_from_path(scene_path: String, cam_pitch_deg: float, cam_yaw_deg: float) -> Dictionary:
	var txt: String = FileAccess.get_file_as_string(scene_path)
	var parsed: Variant = JSON.parse_string(txt)
	if not (parsed is Dictionary):
		push_error("Failed to parse scene JSON: " + scene_path)
		return {}
	return load_scene_from_dict(parsed as Dictionary, scene_path, cam_pitch_deg, cam_yaw_deg)


func load_home_bundle(
	payload: Dictionary,
	virtual_scene_path: String,
	cam_pitch_deg: float,
	cam_yaw_deg: float,
	persist_custom_bps: bool = false,
	progressive_hydration: bool = false
) -> Dictionary:
	var t0: int = Time.get_ticks_usec()
	_cancel_and_drain_hydration_tasks()
	_hydrated_swap_count = 0
	var prep: Dictionary = ValleyHomePackage.prepare_and_sanitize_guest_bundle(
		payload,
		catalog,
		capability_bus,
		persist_custom_bps,
		character_registry,
		progressive_hydration
	)
	if not bool(prep.get("ok", false)):
		return prep
	var scene_d: Dictionary = prep["scene_dict"]
	load_scene_from_dict(scene_d, virtual_scene_path, cam_pitch_deg, cam_yaw_deg)

	_pending_cas_aliases = (prep.get("pending_cas_aliases", {}) as Dictionary).duplicate(true)
	var def_jobs: Array = prep.get("deferred_hydrations", [])
	for jv in def_jobs:
		if jv is Dictionary:
			_enqueue_hydration_job(jv as Dictionary)

	var total_ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
	_last_guest_visit_report = {
		"ok": true,
		"schema": prep.get("schema", ValleyHomePackage.SCHEMA_ID_V1),
		"scene_path": current_scene_path,
		"spawned_blocks": spawned_records.size(),
		"input_blocks": (scene_d.get("blocks", []) as Array).size(),
		"zero_dropped": spawned_records.size() == (scene_d.get("blocks", []) as Array).size(),
		"registered_blueprints": prep["registered_blueprints"],
		"registered_palette_meshes": prep.get("registered_palette_meshes", []),
		"synthesized_proxies": prep["synthesized_proxies"],
		"queued_hydrations": _guest_hydration_jobs.size(),
		"pending_cas_count": _pending_cas_aliases.size(),
		"registered_residents": prep.get("registered_residents", []),
		"synthesized_resident_proxies": prep.get("synthesized_resident_proxies", []),
		"sanitized_fixes": int(prep["sanitized_fixes"]),
		"blocked_builtin_overrides": int(prep.get("blocked_builtin_overrides", 0)),
		"cas_hits": int(prep.get("cas_hits", 0)),
		"cas_misses": int(prep.get("cas_misses", 0)),
		"budget_downgraded_meshes": int(prep.get("budget_downgraded_meshes", 0)),
		"budget_clamped_variants": int(prep.get("budget_clamped_variants", 0)),
		"budget_downgraded_lights": int(prep.get("budget_downgraded_lights", 0)),
		"active_links": capability_bus.asset_links.size() if capability_bus != null else 0,
		"load_and_batch_ms": snappedf(total_ms, 0.01),
		"perf_metrics": get_perf_metrics()
	}
	return _last_guest_visit_report


func _enqueue_hydration_job(job_in: Dictionary) -> void:
	var job: Dictionary = job_in.duplicate(false)
	job["task_id"] = -1
	if String(job.get("kind", "")) == "palette_mesh" and catalog != null:
		var mvpm_b: PackedByteArray = (job.get("mvpm_bytes", PackedByteArray()) as PackedByteArray).duplicate()
		var r_map: Dictionary = catalog.ramp_row_to_name.duplicate()
		var task_box: Dictionary = {"mvpm_bytes": mvpm_b, "ramp_map": r_map, "result": {}}
		var tid: int = WorkerThreadPool.add_task(
			func() -> void:
				task_box["result"] = ValleyPaletteMesh.decode_surface_arrays(task_box["mvpm_bytes"], task_box["ramp_map"])
		)
		job["task_id"] = tid
		job["task_box"] = task_box
	_guest_hydration_jobs.append(job)


func pump_guest_hydrations(budget_ms: float = GUEST_HYDRATION_BUDGET_MS, wait_for_workers: bool = false) -> Dictionary:
	if _guest_hydration_jobs.is_empty() or catalog == null:
		return {"completed": 0, "remaining": _guest_hydration_jobs.size(), "elapsed_ms": 0.0}
	var t0: int = Time.get_ticks_usec()
	var completed: int = 0
	var idx: int = 0
	while idx < _guest_hydration_jobs.size():
		var elapsed_ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
		if completed > 0 and elapsed_ms >= budget_ms:
			break
		var job: Dictionary = _guest_hydration_jobs[idx]
		var kind_s: String = String(job.get("kind", ""))
		var alias: String = String(job.get("alias", ""))
		var persist_b: bool = bool(job.get("persist", false))

		if kind_s == "palette_mesh":
			var tid: int = int(job.get("task_id", -1))
			if tid >= 0:
				if not wait_for_workers and not WorkerThreadPool.is_task_completed(tid):
					idx += 1
					continue
				WorkerThreadPool.wait_for_task_completion(tid)
			var task_box: Dictionary = job.get("task_box", {})
			var decoded: Dictionary = task_box.get("result", {})
			var mvpm_bytes: PackedByteArray = job.get("mvpm_bytes", PackedByteArray())
			var meta_ov: Dictionary = job.get("meta", {})
			if bool(decoded.get("ok", false)) and int(decoded.get("tri_count", 0)) <= ValleyHomePackage.MAX_TRIS_PER_CUSTOM_MESH:
				var reg_pm: String = catalog.register_palette_mesh_from_decoded(alias, decoded, mvpm_bytes, meta_ov, not persist_b, persist_b)
				if not reg_pm.is_empty():
					_swap_hydrated_block_records(alias)
			_guest_hydration_jobs.remove_at(idx)
			completed += 1
		elif kind_s == "ugc_blueprint":
			var bp_d: Dictionary = job.get("blueprint", {})
			var reg_bp: String = catalog.register_ugc_blueprint(bp_d, true) if persist_b else catalog.register_guest_blueprint(bp_d)
			if not reg_bp.is_empty():
				_swap_hydrated_block_records(alias)
			_guest_hydration_jobs.remove_at(idx)
			completed += 1
		else:
			_guest_hydration_jobs.remove_at(idx)

	var total_step_ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
	_last_hydration_step_ms = total_step_ms
	if completed > 0:
		_mm_dirty_frames = maxi(_mm_dirty_frames, 2)
		_schedule_chemistry_rebuild()
	return {
		"completed": completed,
		"remaining": _guest_hydration_jobs.size(),
		"swapped_instances": _hydrated_swap_count,
		"elapsed_ms": snappedf(total_step_ms, 0.01)
	}


func _swap_hydrated_block_records(alias: String) -> int:
	## 原位替换已占位记录的视觉网格与碰撞形状，100% 保持 Node3D 实例指针、落座锚点与桌面茶杯 surface_binding 不断裂!
	if catalog == null or not catalog.has_block(alias):
		return 0
	var b_meta: Dictionary = catalog.get_block(alias)
	var is_ugc: bool = catalog.is_ugc_procedural(alias)
	var is_pal_mesh: bool = catalog.is_palette_mesh(alias)
	var swapped: int = 0

	for rec in spawned_records:
		var d: Dictionary = rec.get("data", {})
		if String(d.get("id", "")) != alias:
			continue
		var inst: Node3D = rec.get("node", null)
		if not is_instance_valid(inst):
			continue

		checkout_record_from_batch(rec)
		rec["_mm_slots"] = []
		rec["_mm_checked_out"] = false

		var curtains_node: Node = rec.get("curtains", null)
		var to_remove: Array[Node] = []
		for ch in inst.get_children():
			if ch == curtains_node or String(ch.name).begins_with("CatalogBody"):
				continue
			to_remove.append(ch)
		for old_n in to_remove:
			inst.remove_child(old_n)
			old_n.free()

		var variant_name: String = String(d.get("variant", "default"))
		var custom_remap: Dictionary = d.get("custom_remap", {}) if d.get("custom_remap", null) is Dictionary else {}
		var remap_dict: Dictionary = catalog.resolve_effective_remap(alias, variant_name, custom_remap)
		var glass_mode: String = String(b_meta.get("glass_mode", "warm"))
		var eff_meta: Dictionary = b_meta

		if is_ugc:
			var ugc_seed: int = int(d.get("ugc_seed", int(b_meta.get("default_seed", 101))))
			var ugc_params: Dictionary = d.get("ugc_params", {}) if d.get("ugc_params", null) is Dictionary else {}
			var ugc_pkg: Dictionary = UgcProceduralAssetBuilder.instantiate_ugc_node(catalog, b_meta, ugc_seed, ugc_params, remap_dict, false)
			var tmp_root: Node3D = ugc_pkg["node"]
			var tmp_children: Array[Node] = []
			for c_u in tmp_root.get_children():
				tmp_children.append(c_u)
			for c_u2 in tmp_children:
				tmp_root.remove_child(c_u2)
				inst.add_child(c_u2)
			tmp_root.free()
			eff_meta = b_meta.duplicate(false)
			eff_meta["aabb"] = ugc_pkg["aabb"]
			eff_meta["collider_boxes"] = ugc_pkg.get("collider_boxes", [])
			eff_meta["surface_planes"] = ugc_pkg.get("surface_planes", [])
			rec["dynamic_sockets"] = ugc_pkg["sockets"]
		elif is_pal_mesh:
			var pm_mesh: ArrayMesh = catalog.get_palette_array_mesh(alias)
			if pm_mesh != null:
				var mi_pm: MeshInstance3D = MeshInstance3D.new()
				mi_pm.name = "PaletteMeshVisual"
				mi_pm.mesh = pm_mesh
				inst.add_child(mi_pm)
				bind_block_materials_with_catalog(catalog, mi_pm, glass_mode, remap_dict, false, bool(rec.get("_lamp_off", false)))
			rec["dynamic_sockets"] = b_meta.get("sockets", [])

		if bool(rec.get("_lamp_off", false)):
			bind_block_materials_with_catalog(catalog, inst, glass_mode, remap_dict, false, true)

		for old_sb in _iter_catalog_bodies(inst):
			inst.remove_child(old_sb)
			old_sb.free()
		var col_info: Dictionary = _attach_catalog_collider(inst, alias, eff_meta, String(d.get("portal_to", "")))
		rec["_placement_boxes"] = col_info.boxes
		col_info.erase("boxes")
		rec["collider_summary"] = col_info
		rec["aabb"] = eff_meta.get("aabb", {})
		rec["surface_planes"] = eff_meta.get("surface_planes", [])
		refresh_functional_collider_for_record(rec)
		_refresh_record_mesh_entries(rec)
		_sync_surface_children(rec, false)
		swapped += 1
		_hydrated_swap_count += 1

	return swapped


func notify_cas_blobs_arrived(cas_hashes: Array, defer_hydration: bool = true) -> Dictionary:
	## 当在线串门通过 cas.put_blobs 补齐缺失指纹包后，自动将场上的礼盒代理与旅人斗篷角色热升级为真实资产!
	if catalog == null:
		return {"enqueued_assets": 0, "upgraded_residents": 0}
	var cas: ValleyCasStore = ValleyCasStore.get_shared()
	var enqueued_assets: int = 0
	var upgraded_residents: int = 0

	for hv in cas_hashes:
		var norm_h: String = String(hv).strip_edges().to_lower()
		if not _pending_cas_aliases.has(norm_h):
			continue
		var info: Dictionary = _pending_cas_aliases[norm_h]
		var alias: String = String(info.get("alias", ""))
		var meta_d: Dictionary = info.get("meta", {}) if info.get("meta", null) is Dictionary else {}
		var unpacked: Dictionary = cas.get_unpacked(norm_h, true)
		if not bool(unpacked.get("ok", false)):
			continue

		var kind_u: String = String(unpacked.get("kind", info.get("kind", "")))
		if kind_u == "ugc_blueprint":
			var bp_raw: Dictionary = (unpacked.get("blueprint", {}) as Dictionary).duplicate(true)
			bp_raw["id"] = alias
			bp_raw["origin_id"] = String(meta_d.get("origin_id", alias))
			bp_raw["cas_hash"] = norm_h
			bp_raw["hidden_in_drawer"] = true
			var clean_bp: Dictionary = ValleyHomePackage._sanitize_blueprint_dict(bp_raw, catalog)
			_enqueue_hydration_job({"alias": alias, "cas_hash": norm_h, "kind": "ugc_blueprint", "blueprint": clean_bp, "meta": meta_d, "persist": false})
			_pending_cas_aliases.erase(norm_h)
			enqueued_assets += 1
		elif kind_u == "palette_mesh":
			var mvpm_b: PackedByteArray = unpacked.get("mvpm_bytes", PackedByteArray())
			var meta_ov: Dictionary = meta_d.duplicate(true)
			meta_ov["cas_hash"] = norm_h
			_enqueue_hydration_job({"alias": alias, "cas_hash": norm_h, "kind": "palette_mesh", "mvpm_bytes": mvpm_b, "meta": meta_ov, "persist": false})
			_pending_cas_aliases.erase(norm_h)
			enqueued_assets += 1
		elif kind_u == "character_v2" and character_registry != null:
			var c_pay: Dictionary = unpacked.get("character", {})
			var sp_c: Dictionary = (c_pay.get("spec", {}) as Dictionary).duplicate(true) if c_pay.get("spec", null) is Dictionary else {}
			sp_c["id"] = alias
			var tex_c: Dictionary = c_pay.get("textures_b64", {}) if c_pay.get("textures_b64", null) is Dictionary else {}
			var reg_res: Dictionary = character_registry.register_custom_from_b64_payload(sp_c, tex_c, false, true, true)
			if bool(reg_res.get("ok", false)):
				var new_rec: Dictionary = character_registry.get_character_record(alias, false)
				for act in resident_actors:
					if is_instance_valid(act) and act.char_id == alias:
						act.apply_character_record(new_rec, true)
				_pending_cas_aliases.erase(norm_h)
				upgraded_residents += 1

	if not defer_hydration and enqueued_assets > 0:
		pump_guest_hydrations(1000.0, true)

	return {
		"enqueued_assets": enqueued_assets,
		"upgraded_residents": upgraded_residents,
		"remaining_pending_cas": _pending_cas_aliases.size()
	}


func load_scene_from_dict(data: Dictionary, scene_path_tag: String, cam_pitch_deg: float, cam_yaw_deg: float) -> Dictionary:
	var t0_usec: int = Time.get_ticks_usec()
	_is_bulk_loading = true
	if not scene_path_tag.begins_with("guest://"):
		if capability_bus != null:
			capability_bus.clear_guest_overrides()
		if catalog != null:
			catalog.clear_guest_blueprints()
		if character_registry != null:
			character_registry.clear_guest_characters()
	clear_scene()
	current_scene_path = scene_path_tag
	raw_scene_header = data.duplicate(true)
	raw_scene_header.erase("blocks")
	raw_scene_header.erase("buildings")
	raw_scene_header.erase("terrain_grid")
	raw_scene_header.erase("asset_links")

	is_indoor_scene = (String(data.get("type", "outdoor")) == "indoor")
	outdoor_biome = String(data.get("biome", "meadow_summer"))
	scene_weather = String(data.get("weather", "clear_pollen"))
	var tg_v: Variant = data.get("terrain_grid", {})
	if tg_v is Dictionary and not (tg_v as Dictionary).is_empty():
		has_terrain_grid = true
		terrain_grid_spec = (tg_v as Dictionary).duplicate(true)
	room_spec = data.get("room_spec", {}).duplicate(true)
	if is_indoor_scene and not room_spec.is_empty():
		_rebuild_parametric_room_shell()

	var bldgs_arr: Array = data.get("buildings", [])
	for bv in bldgs_arr:
		if bv is Dictionary:
			var b_dict: Dictionary = (bv as Dictionary).duplicate(true)
			outdoor_buildings.append(b_dict)
	if not outdoor_buildings.is_empty():
		selected_bldg_id = String(outdoor_buildings[0].get("id", ""))
		_rebuild_all_outdoor_buildings()

	if capability_bus != null:
		capability_bus.load_links_from_array(data.get("asset_links", []))

	var blocks_arr: Array = data.get("blocks", [])
	for entry_v in blocks_arr:
		if entry_v is Dictionary:
			spawn_block_from_entry(entry_v as Dictionary, false)
	# Blocks can arrive in any order, including after a procedural rebuild.
	for item in spawned_records:
		var link: Dictionary = item.data.get("surface_binding", {})
		if not link.is_empty():
			var host := find_record_by_uid(str(link.get("host_uid", "")))
			if not _can_bind(host, str(item.data.inst_uid)) or _bound_plane(host, link).is_empty():
				_set_surface_binding(item, {})
	for host_uid in _surface_children.keys():
		var host := find_record_by_uid(host_uid)
		if not host.is_empty() and not host.data.has("surface_binding"):
			_sync_surface_children(host, false)

	if is_indoor_scene:
		rebuild_indoor_window_lighting_rig(last_sun_dir_to_light)
	elif catalog != null:
		catalog.clear_indoor_daylight_field()

	var refs: Array = data.get("residents_ref", [])
	for ref_v in refs:
		if ref_v is Dictionary:
			var ref: Dictionary = ref_v
			var rp: Array = ref.get("pos", [0.0, 0.0, 0.0])
			_spawn_resident_from_ref(
				ref,
				Vector3(float(rp[0]), float(rp[1]), float(rp[2])),
				cam_pitch_deg,
				cam_yaw_deg
			)

	_is_bulk_loading = false

	if capability_bus != null:
		for act in resident_actors:
			if is_instance_valid(act) and act.is_seated_or_seating() and act.occupied_seat_node != null:
				capability_bus.notify_seat_occupancy(self, act.occupied_seat_node, true, act.char_id)
		capability_bus.sync_all_scene_effectors(self)

	_enforce_light_visibility_and_cluster_budget()
	rebuild_multimesh_batches()
	if chemistry != null:
		_chemistry_dirty = false
		chemistry.rebuild_for_scene(self, catalog, false)

	_last_scene_load_ms = float(Time.get_ticks_usec() - t0_usec) / 1000.0
	emit_signal("structure_changed")
	return data


## Both RPC and autonomous jobs must reach a real approach point and the same live target.
func can_reach_interaction(from: Vector3, rec: Dictionary, approach: Vector3) -> bool:
	var inst: Node3D = rec.get("node")
	if not is_instance_valid(inst) or not inst.is_inside_tree() or from.distance_to(approach) > 0.55:
		return false
	var bounds: Dictionary = rec.get("aabb", {})
	var lo: Array = bounds.get("min", [-0.5, 0.0, -0.5])
	var hi: Array = bounds.get("max", [0.5, 1.2, 0.5])
	var local := inst.to_local(from)
	var near := Vector3(clampf(local.x, lo[0], hi[0]), clampf(local.y + 1.1, lo[1], hi[1]), clampf(local.z, lo[2], hi[2]))
	var hand := from + Vector3.UP * 1.1
	if hand.distance_to(inst.to_global(near)) > 2.65:
		return false
	var target := inst.to_global(Vector3((lo[0] + hi[0]) * 0.5, near.y, (lo[2] + hi[2]) * 0.5))
	var ray := PhysicsRayQueryParameters3D.create(hand, target, ValleyPhysicsContract.LAYER_WORLD_SOLID)
	ray.hit_from_inside = true
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	var body: Node = hit.get("collider")
	return hit.is_empty() or body == inst or (body != null and inst.is_ancestor_of(body))


func find_record_by_uid(inst_uid: String) -> Dictionary:
	if inst_uid.is_empty():
		return {}
	return _records_by_uid.get(inst_uid, {})


# =============================================================================
# r20 · 动态 MultiMesh 硬件实例化批渲染器 (ValleyMultiMeshBatcher)
# =============================================================================
static func _collect_mesh_entries_recursive(cur: Node, root_inv: Transform3D, out_list: Array) -> void:
	if cur is MeshInstance3D:
		var mi: MeshInstance3D = cur as MeshInstance3D
		if mi.mesh != null and mi.mesh.get_surface_count() > 0:
			var local_xf: Transform3D = root_inv * mi.global_transform if (mi.is_inside_tree()) else mi.transform
			out_list.append({"mi": mi, "local_xf": local_xf})
	for c in cur.get_children():
		_collect_mesh_entries_recursive(c, root_inv, out_list)


static func _refresh_record_mesh_entries(rec: Dictionary) -> void:
	var inst: Node3D = rec.get("node", null)
	var entries: Array = []
	if is_instance_valid(inst):
		var root_inv: Transform3D = inst.global_transform.affine_inverse() if inst.is_inside_tree() else inst.transform.affine_inverse()
		_collect_mesh_entries_recursive(inst, root_inv, entries)
		# Batch rebuilds reset mesh visibility. The flame is controlled per hearth.
		if rec.has("hearth_flame"):
			entries = entries.filter(func(entry): return entry.mi != rec.hearth_flame)
	rec["_mesh_entries"] = entries


func set_multimesh_batching_enabled(enabled_flag: bool) -> void:
	if batching_enabled == enabled_flag:
		return
	batching_enabled = enabled_flag
	if batching_enabled:
		rebuild_multimesh_batches()
	else:
		clear_multimesh_batches(true)


func clear_multimesh_batches(restore_individual_visibility: bool = true) -> void:
	for mm_node in _mm_batch_nodes:
		if is_instance_valid(mm_node):
			mm_node.queue_free()
	_mm_batch_nodes.clear()
	_mm_batched_mesh_instances = 0
	if restore_individual_visibility:
		_mm_standalone_meshes = 0
		for rec in spawned_records:
			rec["_mm_slots"] = []
			rec["_mm_checked_out"] = false
			var entries: Array = rec.get("_mesh_entries", [])
			for ev in entries:
				var mi: MeshInstance3D = (ev as Dictionary).get("mi", null)
				if is_instance_valid(mi):
					mi.visible = true
					_mm_standalone_meshes += 1


func checkout_node_from_batch(inst: Node3D) -> void:
	if is_instance_valid(inst) and inst.has_meta("record_ref"):
		checkout_record_from_batch(inst.get_meta("record_ref") as Dictionary)


func checkout_record_from_batch(rec: Dictionary) -> void:
	if rec.is_empty():
		return
	var slots: Array = rec.get("_mm_slots", [])
	if slots.is_empty() or bool(rec.get("_mm_checked_out", false)):
		rec["_mm_checked_out"] = true
		for ev in rec.get("_mesh_entries", []):
			var mi0: MeshInstance3D = (ev as Dictionary).get("mi", null)
			if is_instance_valid(mi0):
				mi0.visible = true
		return
	for sv in slots:
		var sd: Dictionary = sv
		var mm: MultiMesh = sd.get("mm", null)
		var slot_idx: int = int(sd.get("slot", -1))
		var mi: MeshInstance3D = sd.get("mi", null)
		if mm != null and slot_idx >= 0 and slot_idx < mm.instance_count:
			mm.set_instance_transform(slot_idx, HIDDEN_MM_XF)
		if is_instance_valid(mi):
			mi.visible = true
	rec["_mm_checked_out"] = true


func checkin_record_to_batch(rec: Dictionary) -> void:
	if rec.is_empty() or not batching_enabled or bool(rec.get("_is_grabbed", false)):
		return
	var d: Dictionary = rec.get("data", {})
	if bool(d.get("mirror_x", false)):
		# 负缩放镜像实例保持独立 MeshInstance3D，交由 Godot 原生自动反转背面剔除绕序
		rec["_mm_slots"] = []
		rec["_mm_checked_out"] = false
		return
	var slots: Array = rec.get("_mm_slots", [])
	if slots.is_empty():
		rec["_mm_checked_out"] = false
		_mm_dirty_frames = maxi(_mm_dirty_frames, 2)
		return
	var inst: Node3D = rec.get("node", null)
	if not is_instance_valid(inst):
		return
	var root_xf: Transform3D = inst.global_transform if inst.is_inside_tree() else inst.transform
	for sv in slots:
		var sd: Dictionary = sv
		var mm: MultiMesh = sd.get("mm", null)
		var slot_idx: int = int(sd.get("slot", -1))
		var mi: MeshInstance3D = sd.get("mi", null)
		var local_xf: Transform3D = sd.get("local_xf", Transform3D.IDENTITY)
		if mm != null and slot_idx >= 0 and slot_idx < mm.instance_count:
			mm.set_instance_transform(slot_idx, root_xf * local_xf)
			if is_instance_valid(mi):
				mi.visible = false
	rec["_mm_checked_out"] = false


func _get_or_build_styled_batch_mesh(batch_key: String, src_mesh: Mesh, mats: Array[Material]) -> Mesh:
	if _mm_styled_mesh_cache.has(batch_key):
		return _mm_styled_mesh_cache[batch_key]
	var styled: ArrayMesh = ArrayMesh.new()
	var sc: int = src_mesh.get_surface_count()
	for s_idx in range(sc):
		var p_type: Mesh.PrimitiveType = Mesh.PRIMITIVE_TRIANGLES
		if src_mesh is ArrayMesh:
			p_type = (src_mesh as ArrayMesh).surface_get_primitive_type(s_idx)
		styled.add_surface_from_arrays(p_type, src_mesh.surface_get_arrays(s_idx))
		if s_idx < mats.size() and mats[s_idx] != null:
			styled.surface_set_material(s_idx, mats[s_idx])
	if _mm_styled_mesh_cache.size() >= 384:
		_mm_styled_mesh_cache.clear()
	_mm_styled_mesh_cache[batch_key] = styled
	return styled


func rebuild_multimesh_batches() -> void:
	var t0: int = Time.get_ticks_usec()
	_mm_dirty_frames = 0
	for mm_old in _mm_batch_nodes:
		if is_instance_valid(mm_old):
			mm_old.queue_free()
	_mm_batch_nodes.clear()
	_mm_batched_mesh_instances = 0
	_mm_total_candidate_meshes = 0
	_mm_standalone_meshes = 0

	if not batching_enabled or multimesh_batches_root == null:
		for rec0 in spawned_records:
			rec0["_mm_slots"] = []
			rec0["_mm_checked_out"] = false
			for ev0 in rec0.get("_mesh_entries", []):
				var mi0: MeshInstance3D = (ev0 as Dictionary).get("mi", null)
				if is_instance_valid(mi0):
					mi0.visible = true
					_mm_total_candidate_meshes += 1
					_mm_standalone_meshes += 1
		_mm_last_rebuild_ms = float(Time.get_ticks_usec() - t0) / 1000.0
		return

	var groups: Dictionary = {}
	for rec in spawned_records:
		rec["_mm_slots"] = []
		var inst: Node3D = rec.get("node", null)
		if not is_instance_valid(inst):
			continue
		var entries: Array = rec.get("_mesh_entries", [])
		if entries.is_empty():
			_refresh_record_mesh_entries(rec)
			entries = rec.get("_mesh_entries", [])

		var is_mirrored: bool = bool((rec.get("data", {}) as Dictionary).get("mirror_x", false)) or inst.scale.x < 0.0
		var is_checked_out: bool = bool(rec.get("_mm_checked_out", false))
		var root_xf: Transform3D = inst.global_transform if inst.is_inside_tree() else inst.transform

		for ev in entries:
			var ed: Dictionary = ev
			var mi: MeshInstance3D = ed.get("mi", null)
			if not is_instance_valid(mi) or mi.mesh == null:
				continue
			_mm_total_candidate_meshes += 1
			if is_mirrored or is_checked_out:
				mi.visible = true
				_mm_standalone_meshes += 1
				continue

			var src_mesh: Mesh = mi.mesh
			var sc: int = src_mesh.get_surface_count()
			if sc <= 0:
				continue
			var mats: Array[Material] = []
			var key_parts: PackedStringArray = PackedStringArray()
			key_parts.append(str(src_mesh.get_rid().get_id()))
			key_parts.append(str(int(mi.cast_shadow)))
			for s_idx in range(sc):
				var m_use: Material = mi.get_surface_override_material(s_idx)
				if m_use == null:
					m_use = src_mesh.surface_get_material(s_idx)
				mats.append(m_use)
				key_parts.append(str(m_use.get_rid().get_id()) if m_use != null else "0")
			var b_key: String = "|".join(key_parts)

			if not groups.has(b_key):
				groups[b_key] = {
					"src_mesh": src_mesh,
					"mats": mats,
					"cast_shadow": mi.cast_shadow,
					"items": []
				}
			(groups[b_key]["items"] as Array).append({
				"rec": rec,
				"mi": mi,
				"local_xf": ed.get("local_xf", Transform3D.IDENTITY),
				"world_xf": root_xf * (ed.get("local_xf", Transform3D.IDENTITY) as Transform3D)
			})

	for b_key_v in groups.keys():
		var b_key_s: String = String(b_key_v)
		var grp: Dictionary = groups[b_key_s]
		var items: Array = grp["items"]
		if items.size() < 2:
			# 单实例无需额外包裹 MultiMesh，保持独立可见以省去多余 RID
			for it_single in items:
				var mi_s: MeshInstance3D = (it_single as Dictionary)["mi"]
				mi_s.visible = true
				_mm_standalone_meshes += 1
			continue

		var src_mesh: Mesh = grp["src_mesh"]
		var mats: Array[Material] = grp["mats"]
		var mm: MultiMesh = MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		if src_mesh.get_surface_count() == 1:
			mm.mesh = src_mesh
		else:
			mm.mesh = _get_or_build_styled_batch_mesh(b_key_s, src_mesh, mats)
		mm.instance_count = items.size()

		var mm_inst: MultiMeshInstance3D = MultiMeshInstance3D.new()
		mm_inst.multimesh = mm
		mm_inst.cast_shadow = grp["cast_shadow"]
		if src_mesh.get_surface_count() == 1 and not mats.is_empty() and mats[0] != null:
			mm_inst.material_override = mats[0]
		multimesh_batches_root.add_child(mm_inst)
		_mm_batch_nodes.append(mm_inst)

		for idx in range(items.size()):
			var it: Dictionary = items[idx]
			mm.set_instance_transform(idx, it["world_xf"] as Transform3D)
			var mi_b: MeshInstance3D = it["mi"]
			mi_b.visible = false
			var r_ref: Dictionary = it["rec"]
			(r_ref["_mm_slots"] as Array).append({
				"mm": mm,
				"slot": idx,
				"mi": mi_b,
				"local_xf": it["local_xf"]
			})
			_mm_batched_mesh_instances += 1

	_mm_last_rebuild_ms = float(Time.get_ticks_usec() - t0) / 1000.0


func get_perf_metrics() -> Dictionary:
	var unbatched_surface_draws: int = 0
	for rec in spawned_records:
		for ev in rec.get("_mesh_entries", []):
			var mi: MeshInstance3D = (ev as Dictionary).get("mi", null)
			if is_instance_valid(mi) and mi.mesh != null:
				unbatched_surface_draws += mi.mesh.get_surface_count()

	var batched_surface_draws: int = 0
	for mm_n in _mm_batch_nodes:
		if is_instance_valid(mm_n) and mm_n.multimesh != null and mm_n.multimesh.mesh != null:
			batched_surface_draws += mm_n.multimesh.mesh.get_surface_count()
	for rec2 in spawned_records:
		for ev2 in rec2.get("_mesh_entries", []):
			var mi2: MeshInstance3D = (ev2 as Dictionary).get("mi", null)
			if is_instance_valid(mi2) and mi2.visible and mi2.mesh != null:
				batched_surface_draws += mi2.mesh.get_surface_count()

	var draw_reduction_x: float = (
		float(unbatched_surface_draws) / float(maxi(batched_surface_draws, 1))
		if unbatched_surface_draws > 0 else 1.0
	)
	return {
		"batching_enabled": batching_enabled,
		"spawned_blocks": spawned_records.size(),
		"total_block_mesh_instances": _mm_total_candidate_meshes,
		"batched_mesh_instances": _mm_batched_mesh_instances,
		"standalone_mesh_instances": _mm_standalone_meshes,
		"multimesh_batch_nodes": _mm_batch_nodes.size(),
		"unbatched_block_surface_draws": unbatched_surface_draws,
		"effective_block_surface_draws": batched_surface_draws,
		"block_draw_call_reduction_x": snappedf(draw_reduction_x, 0.1),
		"last_multimesh_rebuild_ms": snappedf(_mm_last_rebuild_ms, 0.01),
		"last_scene_load_ms": snappedf(_last_scene_load_ms, 0.01),
		"active_visible_omni_lights": _active_visible_omni_lights,
		"sleeping_omni_lights": _sleeping_omni_lights,
		"ugc_pkg_cache": UgcProceduralAssetBuilder.get_cache_stats(),
		"glb_scene_cache_entries": catalog._glb_scene_cache.size() if catalog != null else 0,
		"palette_mesh_cache_entries": catalog._palette_mesh_cache.size() if catalog != null else 0,
		"material_pool_entries": catalog._mat_pool.size() if catalog != null else 0,
		"pending_guest_hydrations": _guest_hydration_jobs.size(),
		"hydrated_swap_count": _hydrated_swap_count,
		"last_hydration_step_ms": snappedf(_last_hydration_step_ms, 0.01)
	}


func _compute_record_nav_rect(rec: Dictionary, pos_override: Vector3 = Vector3(99999.0, 0.0, 0.0)) -> Rect2:
	var xf := logical_transform(rec)
	if pos_override.x < 90000.0:
		xf.origin = pos_override
	var rect := Rect2(Vector2(xf.origin.x, xf.origin.z), Vector2.ZERO)
	for part in rec.get("_placement_boxes", []):
		var size: Vector3 = part.size
		var bounds: AABB = xf * part.transform * AABB(-0.5 * size, size)
		rect = rect.expand(Vector2(bounds.position.x, bounds.position.z))
		rect = rect.expand(Vector2(bounds.end.x, bounds.end.z))
	return rect.grow(0.05)


func _block_affects_outdoor_flora(block_id: String) -> bool:
	return (not is_indoor_scene) and (block_id in FLORA_CLEARING_IDS)


static func _iter_catalog_bodies(inst: Node3D) -> Array[StaticBody3D]:
	var out: Array[StaticBody3D] = []
	if not is_instance_valid(inst):
		return out
	for ch in inst.get_children():
		if ch is StaticBody3D and String(ch.name).begins_with("CatalogBody"):
			out.append(ch as StaticBody3D)
	return out


func bind_portal_target_on_node(door_node: Node3D, target_scene_path: String) -> void:
	if not is_instance_valid(door_node) or not door_node.has_meta("record_ref"):
		return
	var rec: Dictionary = door_node.get_meta("record_ref")
	var d: Dictionary = rec["data"]
	d["portal_to"] = target_scene_path
	for sb in _iter_catalog_bodies(door_node):
		if target_scene_path.is_empty():
			sb.collision_layer = sb.collision_layer & (~16)
			if sb.has_meta("portal_to"):
				sb.remove_meta("portal_to")
		else:
			sb.collision_layer = sb.collision_layer | 16
			sb.set_meta("portal_to", target_scene_path)


func refresh_functional_collider_for_record(rec: Dictionary) -> void:
	var inst: Node3D = rec.get("node", null)
	if not is_instance_valid(inst):
		return
	var bodies: Array[StaticBody3D] = _iter_catalog_bodies(inst)
	if bodies.is_empty():
		return
	var d: Dictionary = rec.get("data", {})
	var uid: String = String(d.get("inst_uid", ""))
	var bid_low: String = String(d.get("id", "")).to_lower()
	var cap: Dictionary = rec.get("capabilities", {})
	var tags: Array = cap.get("tags", [])
	var actions: Array = cap.get("actions", [])
	var is_gameplay_target: bool = (
		"tree_" in bid_low
		or "bush" in bid_low
		or "reeds" in bid_low
		or "market_stall" in bid_low
		or "shop_stall" in bid_low
		or "garden_bed" in bid_low
		or "flowerpot" in bid_low
		or "potted_herb" in bid_low
		or "campfire" in bid_low
		or "cook_counter" in bid_low
		or "stove" in bid_low
	)
	var has_active_affordance: bool = (
		is_gameplay_target
		or d.has("custom_capabilities")
		or tags.has("musical")
		or tags.has("lighting")
		or tags.has("thermal")
		or tags.has("workstation")
		or not actions.is_empty()
	)
	for sb in bodies:
		sb.set_meta("inst_uid", uid)
		if has_active_affordance and not tags.has("portal"):
			sb.collision_layer = sb.collision_layer | 256
		else:
			sb.collision_layer = sb.collision_layer & (~256)


func _rebuild_parametric_room_shell() -> void:
	indoor_window_rig = null
	if room_shell_node != null:
		room_shell_node.queue_free()
		room_shell_node = null
	if is_indoor_scene and not room_spec.is_empty():
		room_shell_node = RoomShellBuilder.build_room_node(room_spec, catalog)
		add_child(room_shell_node)
		if not _is_bulk_loading:
			rebuild_indoor_window_lighting_rig(last_sun_dir_to_light)


func sync_curtains(rec: Dictionary, animate: bool) -> void:
	var closed := not bool(rec.capabilities.state.get("open", true))
	if rec.curtains.closed == closed:
		return
	rec.curtains.set_closed(closed, animate)
	for entry in rec.day_win_light_entries:
		entry.light.set_meta("curtain_closed", closed)
		if closed:
			entry.light.set_meta("desired_energy", 0.0)
			entry.light.light_energy = 0.0
			entry.light.visible = false
	if not _is_bulk_loading and is_indoor_scene:
		rebuild_indoor_window_lighting_rig()
		apply_continuous_lights(last_dusk_w, last_night_w, last_weather_id, last_sun_dir_to_light, visual_preview_active)


func rebuild_indoor_window_lighting_rig(dir_to_sun: Vector3 = Vector3.ZERO) -> void:
	if dir_to_sun.length_squared() > 0.01:
		last_sun_dir_to_light = dir_to_sun.normalized()
	if not is_indoor_scene or room_shell_node == null or not is_instance_valid(room_shell_node) or room_spec.is_empty():
		return
	if indoor_window_rig != null and is_instance_valid(indoor_window_rig):
		indoor_window_rig.queue_free()
		indoor_window_rig = null

	var win_list: Array = []
	for rec in spawned_records:
		var inst: Node3D = rec.get("node", null)
		if not is_instance_valid(inst):
			continue
		var d: Dictionary = rec.get("data", {})
		var bid: String = String(d.get("id", ""))
		if RoomShellBuilder.is_indoor_window_block(bid) or rec.has("curtains"):
			var ap_w: float = 2.42 if ("curtains" in bid or "bay" in bid) else 2.02
			var ap_h: float = 2.08
			if catalog != null and catalog.has_block(bid):
				var bsz: Vector3 = catalog.get_block_size_vec(bid)
				ap_w = clampf(bsz.x * 0.92, 1.10, 4.40)
				ap_h = clampf(bsz.y * 0.86, 1.15, 3.10)
			if d.get("ugc_params", null) is Dictionary and (d["ugc_params"] as Dictionary).has("width_m"):
				ap_w = clampf(float((d["ugc_params"] as Dictionary)["width_m"]) * 0.92, 1.10, 4.40)
			win_list.append({
				"id": bid,
				"closed": rec.has("curtains") and rec.curtains.closed,
				"pos": inst.position,
				"rot_y": float(d.get("rot_y", 0.0)),
				"aperture_w": ap_w,
				"aperture_h": ap_h
			})

	indoor_window_rig = RoomShellBuilder.build_indoor_window_lighting_rig(
		room_spec,
		win_list,
		last_sun_dir_to_light,
		catalog,
		window_shaft_mat
	)
	room_shell_node.add_child(indoor_window_rig)


func _room_spec_diff_is_floor_zones_only(old_s: Dictionary, new_s: Dictionary) -> bool:
	if old_s.is_empty() or new_s.is_empty():
		return false
	var a: Dictionary = old_s.duplicate(true)
	var b: Dictionary = new_s.duplicate(true)
	a.erase("floor_zones")
	b.erase("floor_zones")
	return JSON.stringify(a) == JSON.stringify(b)


func contains_floor_point(point: Vector3) -> bool:
	if not is_indoor_scene or room_spec.is_empty():
		return true
	if RoomShellBuilder.stair_rect(room_spec).has_point(Vector2(point.x, point.z)):
		return false
	var hx := float(room_spec.get("width_m", 16.0)) * 0.5
	var hz := float(room_spec.get("depth_m", 10.5)) * 0.5
	if absf(point.x) <= hx and absf(point.z) <= hz:
		return true
	return RoomShellBuilder.front_wing(room_spec).has_point(Vector2(point.x, point.z))


func update_room_spec(new_spec: Dictionary) -> void:
	var floor_only: bool = is_indoor_scene and is_instance_valid(room_shell_node) and _room_spec_diff_is_floor_zones_only(room_spec, new_spec)
	room_spec = new_spec.duplicate(true)
	raw_scene_header["room_spec"] = room_spec.duplicate(true)
	if floor_only and catalog != null:
		# B3: 纯地板分区刷绘快路径——仅刷新 0.25m R8 索引贴图，0 房壳重建、0 窗光重建、0 寻路失活!
		var width_x: float = clampf(float(room_spec.get("width_m", 16.0)), 6.0, 32.0)
		var depth_z: float = clampf(float(room_spec.get("depth_m", 10.5)), 5.0, 24.0)
		var fz: Array[Dictionary] = RoomShellBuilder.normalize_floor_zones(room_spec)
		catalog.update_indoor_floor_zones_texture(width_x * 0.5, depth_z * 0.5, fz, RoomShellBuilder.front_wing(room_spec))
		return
	_rebuild_parametric_room_shell()
	emit_signal("structure_changed")


func _rebuild_all_outdoor_buildings() -> void:
	for c in buildings_root.get_children():
		c.queue_free()
	bldg_nodes.clear()
	for b_spec in outdoor_buildings:
		var bid: String = String(b_spec.get("id", ""))
		var is_sel: bool = show_bldg_selection_ring and (bid == selected_bldg_id)
		var b_node: Node3D = OutdoorBuildingBuilder.build_building_node(b_spec, catalog, is_sel)
		buildings_root.add_child(b_node)
		bldg_nodes[bid] = b_node


func set_building_highlight_visible(vis: bool) -> void:
	if show_bldg_selection_ring == vis:
		return
	show_bldg_selection_ring = vis
	if not is_indoor_scene and not outdoor_buildings.is_empty():
		_rebuild_all_outdoor_buildings()


func get_selected_outdoor_building() -> Dictionary:
	for b_spec in outdoor_buildings:
		if String(b_spec.get("id", "")) == selected_bldg_id:
			return b_spec
	if not outdoor_buildings.is_empty():
		selected_bldg_id = String(outdoor_buildings[0].get("id", ""))
		return outdoor_buildings[0]
	return {}


func select_outdoor_building(bldg_id: String) -> void:
	if bldg_id.is_empty() or bldg_id == selected_bldg_id:
		return
	selected_bldg_id = bldg_id
	if not is_indoor_scene:
		_rebuild_all_outdoor_buildings()


func cycle_selected_outdoor_building() -> Dictionary:
	if outdoor_buildings.is_empty():
		return {}
	var cur_i: int = 0
	for i in range(outdoor_buildings.size()):
		if String(outdoor_buildings[i].get("id", "")) == selected_bldg_id:
			cur_i = i
			break
	var next_i: int = (cur_i + 1) % outdoor_buildings.size()
	selected_bldg_id = String(outdoor_buildings[next_i].get("id", ""))
	_rebuild_all_outdoor_buildings()
	return outdoor_buildings[next_i]


func create_new_outdoor_building(world_pos: Vector3) -> Dictionary:
	var new_id: String = "bldg_custom_%d" % (outdoor_buildings.size() + 1)
	var new_spec: Dictionary = {
		"id": new_id,
		"pos": [snappedf(world_pos.x, 0.25), snappedf(world_pos.y, 0.25), snappedf(world_pos.z, 0.25)],
		"rot_y": 0.0,
		"width_m": 4.2,
		"depth_m": 3.2,
		"floors": 1,
		"floor_height_m": 3.35,
		"plinth_height_m": 0.65,
		"roof_type": "gable",
		"roof_height_m": 1.85,
		"theme": "timber_cream",
		"jetty_2f": true
	}
	return add_outdoor_building_from_spec(new_spec, true)


func add_outdoor_building_from_spec(b_spec: Dictionary, play_tween: bool = false) -> Dictionary:
	var copy_s: Dictionary = b_spec.duplicate(true)
	var bid: String = String(copy_s.get("id", "bldg_custom_%d" % (outdoor_buildings.size() + 1)))
	copy_s["id"] = bid
	for i in range(outdoor_buildings.size()):
		if String(outdoor_buildings[i].get("id", "")) == bid:
			outdoor_buildings[i] = copy_s
			selected_bldg_id = bid
			_rebuild_all_outdoor_buildings()
			emit_signal("structure_changed")
			return copy_s
	outdoor_buildings.append(copy_s)
	selected_bldg_id = bid
	_rebuild_all_outdoor_buildings()
	if play_tween and bldg_nodes.has(bid):
		var n: Node3D = bldg_nodes[bid]
		play_tactile_settle_fx(n, Vector3.ONE, n.position)
	emit_signal("structure_changed")
	return copy_s


func update_selected_outdoor_building(mutated_spec: Dictionary) -> void:
	var target_id: String = String(mutated_spec.get("id", selected_bldg_id))
	for i in range(outdoor_buildings.size()):
		if String(outdoor_buildings[i].get("id", "")) == target_id:
			var old_spec: Dictionary = outdoor_buildings[i]
			var old_bp: Array = old_spec.get("pos", [0.0, 0.0, 0.0])
			var new_bp: Array = mutated_spec.get("pos", old_bp)
			var old_pos: Vector3 = Vector3(float(old_bp[0]), float(old_bp[1]), float(old_bp[2]))
			var new_pos: Vector3 = Vector3(float(new_bp[0]), float(new_bp[1]), float(new_bp[2]))
			var old_rot_y: float = float(old_spec.get("rot_y", 0.0))
			var new_rot_y: float = float(mutated_spec.get("rot_y", old_rot_y))
			var drot_y: float = new_rot_y - old_rot_y

			var old_w: float = float(old_spec.get("width_m", 4.0))
			var old_d: float = float(old_spec.get("depth_m", 3.0))
			var new_w: float = float(mutated_spec.get("width_m", old_w))
			var new_d: float = float(mutated_spec.get("depth_m", old_d))
			var dw_half: float = (new_w - old_w) * 0.5
			var dd_half: float = (new_d - old_d) * 0.5
			var old_plinth: float = float(old_spec.get("plinth_height_m", 0.65))
			var new_plinth: float = float(mutated_spec.get("plinth_height_m", old_plinth))
			var d_plinth: float = new_plinth - old_plinth

			outdoor_buildings[i] = mutated_spec.duplicate(true)
			selected_bldg_id = target_id
			_rebuild_all_outdoor_buildings()

			var geom_changed: bool = (
				old_pos.distance_squared_to(new_pos) > 1e-6
				or absf(drot_y) > 0.01
				or absf(dw_half) > 0.001
				or absf(dd_half) > 0.001
				or absf(d_plinth) > 0.001
			)
			if geom_changed:
				var old_bldg_xf: Transform3D = Transform3D(Basis(Vector3.UP, deg_to_rad(old_rot_y)), old_pos)
				var old_bldg_inv: Transform3D = old_bldg_xf.affine_inverse()
				var new_bldg_xf: Transform3D = Transform3D(Basis(Vector3.UP, deg_to_rad(new_rot_y)), new_pos)
				var moved_any: bool = false
				for rec in spawned_records:
					var d: Dictionary = rec["data"]
					if d.has("surface_binding"):
						continue
					if String(d.get("attached_bldg", "")) == target_id:
						var face: String = String(d.get("attached_face", ""))
						var n_inst: Node3D = rec["node"]
						if is_instance_valid(n_inst):
							checkout_record_from_batch(rec)
							var local_p: Vector3 = old_bldg_inv * n_inst.position
							if face == "front":
								local_p.z += dd_half
							elif face == "back":
								local_p.z -= dd_half
							elif face == "right":
								local_p.x += dw_half
							elif face == "left":
								local_p.x -= dw_half
							if absf(d_plinth) > 0.001 and local_p.y > 0.10:
								local_p.y += d_plinth
							var next_world_p: Vector3 = new_bldg_xf * local_p
							var next_rot_y: float = fposmod(float(d.get("rot_y", 0.0)) + drot_y, 360.0)
							if next_rot_y > 180.0:
								next_rot_y -= 360.0
							var mirror_x: bool = bool(d.get("mirror_x", false))
							n_inst.position = next_world_p
							n_inst.basis = Basis(Vector3.UP, deg_to_rad(next_rot_y)) * Basis.from_scale(Vector3(-1.0 if mirror_x else 1.0, 1.0, 1.0))
							for sb in _iter_catalog_bodies(n_inst):
								sb.force_update_transform()
							d["pos"] = [snappedf(next_world_p.x, 0.001), snappedf(next_world_p.y, 0.001), snappedf(next_world_p.z, 0.001)]
							d["rot_y"] = snappedf(next_rot_y, 0.1)
							_sync_record_lights_world_pos(rec)
							_sync_surface_children(rec, false)
							for act in resident_actors:
								if is_instance_valid(act) and act.is_seated_or_seating() and act.occupied_seat_node == n_inst:
									_seat_by_id(n_inst, act.occupied_socket_uid, act)
							moved_any = true
				if moved_any:
					rebuild_multimesh_batches()
			emit_signal("structure_changed")
			return


# Animate visual children only. Never change the coordinate system used by
# collision bodies, light offsets, navigation or interaction sockets.
static func _settle_visuals(scale_factor: Vector3, originals: Dictionary) -> void:
	var squash := Transform3D(Basis.from_scale(scale_factor), Vector3.ZERO)
	for node in originals:
		if is_instance_valid(node):
			node.transform = squash * originals[node]


static func _stop_settle(inst: Node3D) -> void:
	if not inst.has_meta("settle_tween"):
		return
	var tw: Tween = inst.get_meta("settle_tween")
	if tw != null and tw.is_valid():
		tw.kill()
	_settle_visuals(Vector3.ONE, inst.get_meta("settle_visuals", {}))
	inst.remove_meta("settle_tween")
	inst.remove_meta("settle_visuals")


func play_visual_pulse_only(inst: Node3D, checkin_after_tween: bool = true) -> void:
	if not is_instance_valid(inst) or not inst.is_inside_tree():
		return
	_stop_settle(inst)
	if inst.has_meta("record_ref"):
		checkout_node_from_batch(inst)
	var originals := {}
	for child in inst.get_children():
		if child is Node3D and not (child is CollisionObject3D or child is Light3D):
			if child is MeshInstance3D or not child.find_children("*", "MeshInstance3D", true, false).is_empty():
				originals[child] = child.transform
	var start := Vector3(1.07, 0.92, 1.07)
	_settle_visuals(start, originals)
	var tw := inst.create_tween()
	inst.set_meta("settle_tween", tw)
	inst.set_meta("settle_visuals", originals)
	tw.tween_method(_settle_visuals.bind(originals), start, Vector3.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	var inst_wr: WeakRef = weakref(inst)
	tw.tween_callback(func() -> void:
		var n_cb: Node3D = inst_wr.get_ref() as Node3D
		if n_cb != null and is_instance_valid(n_cb):
			_settle_visuals(Vector3.ONE, originals)
			n_cb.remove_meta("settle_tween")
			n_cb.remove_meta("settle_visuals")
			if checkin_after_tween and n_cb.has_meta("record_ref"):
				checkin_record_to_batch(n_cb.get_meta("record_ref") as Dictionary)
	)


func play_tactile_settle_fx(inst: Node3D, _base_scale: Vector3, contact_pos: Vector3, checkin_after_tween: bool = false) -> void:
	if is_instance_valid(inst) and inst.is_inside_tree():
		_stop_settle(inst)
		if inst.has_meta("record_ref"):
			checkout_node_from_batch(inst)
		var originals := {}
		for child in inst.get_children():
			if child is Node3D and not (child is CollisionObject3D or child is Light3D):
				if child is MeshInstance3D or not child.find_children("*", "MeshInstance3D", true, false).is_empty():
					originals[child] = child.transform
		var start := Vector3(1.09, 0.85, 1.09)
		var peak := Vector3(0.97, 1.04, 0.97)
		_settle_visuals(start, originals)
		var tw := inst.create_tween()
		inst.set_meta("settle_tween", tw)
		inst.set_meta("settle_visuals", originals)
		tw.tween_method(_settle_visuals.bind(originals), start, peak, 0.065).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_method(_settle_visuals.bind(originals), peak, Vector3.ONE, 0.075).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		var inst_wr: WeakRef = weakref(inst)
		tw.tween_callback(func() -> void:
			var n_cb: Node3D = inst_wr.get_ref() as Node3D
			if n_cb != null and is_instance_valid(n_cb):
				_settle_visuals(Vector3.ONE, originals)
				n_cb.remove_meta("settle_tween")
				n_cb.remove_meta("settle_visuals")
				if checkin_after_tween and n_cb.has_meta("record_ref"):
					checkin_record_to_batch(n_cb.get_meta("record_ref") as Dictionary)
		)

	if tactile_fx_root == null or not is_inside_tree():
		return
	var burst: Node3D = Node3D.new()
	burst.position = contact_pos + Vector3(0.0, 0.04, 0.0)
	tactile_fx_root.add_child(burst)

	for i in range(5):
		var ang: float = (TAU / 5.0) * float(i) + 0.35
		var dir: Vector3 = Vector3(cos(ang), 0.0, sin(ang))
		var p_mi: MeshInstance3D = MeshInstance3D.new()
		p_mi.mesh = dust_quad_mesh
		p_mi.material_override = dust_puff_mat
		p_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		p_mi.position = dir * 0.10
		burst.add_child(p_mi)
		var p_tw: Tween = create_tween()
		p_tw.set_parallel(true)
		p_tw.tween_property(p_mi, "position", dir * 0.36 + Vector3(0.0, 0.14, 0.0), 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		p_tw.tween_property(p_mi, "scale", Vector3(0.15, 0.15, 0.15), 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)

	var burst_wr: WeakRef = weakref(burst)
	var clean_tw: Tween = create_tween()
	clean_tw.tween_interval(0.24)
	clean_tw.tween_callback(func() -> void:
		var b_cb: Node3D = burst_wr.get_ref() as Node3D
		if b_cb != null and is_instance_valid(b_cb):
			b_cb.queue_free()
	)


func spawn_block_from_entry(entry: Dictionary, play_pop_tween: bool = false) -> Node3D:
	var block_id: String = String(entry.get("id", ""))
	if not catalog.has_block(block_id):
		push_warning("Catalog missing block_id: " + block_id)
		return null
	var req_item_id: String = String(entry.get("item_id", "")).strip_edges()
	if not req_item_id.is_empty():
		var stale_rec: Dictionary = find_record_by_item_id(req_item_id)
		if not stale_rec.is_empty() and is_instance_valid(stale_rec.get("node", null)):
			remove_block_node(stale_rec["node"] as Node3D)

	var b_meta: Dictionary = catalog.get_block(block_id)
	var is_ugc: bool = catalog.is_ugc_procedural(block_id)
	var is_pal_mesh: bool = catalog.is_palette_mesh(block_id)
	var p: Array = entry.get("pos", [0.0, 0.0, 0.0])
	var rot_y: float = float(entry.get("rot_y", 0.0))
	var mirror_x: bool = bool(entry.get("mirror_x", false))
	var variant_name: String = String(entry.get("variant", "default"))
	var vars_dict: Dictionary = b_meta.get("variants", {}) if b_meta.get("variants", null) is Dictionary else {}
	if variant_name != "default" and not vars_dict.has(variant_name):
		variant_name = "default"
	var portal_to: String = String(entry.get("portal_to", ""))
	var ugc_seed: int = int(entry.get("ugc_seed", int(b_meta.get("default_seed", 101))))
	var ugc_params: Dictionary = {}
	if entry.get("ugc_params", null) is Dictionary:
		ugc_params = (entry["ugc_params"] as Dictionary).duplicate(true)

	var custom_remap: Dictionary = {}
	if entry.get("custom_remap", null) is Dictionary:
		custom_remap = (entry["custom_remap"] as Dictionary).duplicate(true)
	var custom_cap: Dictionary = {}
	if entry.get("custom_capabilities", null) is Dictionary:
		custom_cap = (entry["custom_capabilities"] as Dictionary).duplicate(true)
	var saved_state: Dictionary = {}
	if entry.get("state", null) is Dictionary:
		saved_state = (entry["state"] as Dictionary).duplicate(true)

	var inst_uid: String = (
		capability_bus.allocate_unique_uid_fast(block_id, String(entry.get("inst_uid", "")), _records_by_uid)
		if capability_bus != null
		else String(entry.get("inst_uid", block_id + "_01"))
	)
	var cap_profile: Dictionary = (
		capability_bus.build_instance_capability_profile(block_id, custom_cap, saved_state, ugc_params)
		if capability_bus != null
		else {}
	)

	var glass_mode: String = String(b_meta.get("glass_mode", "warm"))
	var remap_dict: Dictionary = catalog.resolve_effective_remap(block_id, variant_name, custom_remap)

	var inst: Node3D = null
	var eff_meta: Dictionary = b_meta
	var dyn_sockets: Array = b_meta.get("sockets", [])

	if is_ugc:
		var ugc_pkg: Dictionary = UgcProceduralAssetBuilder.instantiate_ugc_node(catalog, b_meta, ugc_seed, ugc_params, remap_dict, false)
		inst = ugc_pkg["node"]
		eff_meta = b_meta.duplicate(false)
		eff_meta["aabb"] = ugc_pkg["aabb"]
		eff_meta["lights"] = ugc_pkg["lights"]
		eff_meta["collider_boxes"] = ugc_pkg.get("collider_boxes", [])
		eff_meta["surface_planes"] = ugc_pkg.get("surface_planes", [])
		dyn_sockets = ugc_pkg["sockets"]
	elif is_pal_mesh:
		var pm_mesh: ArrayMesh = catalog.get_palette_array_mesh(block_id)
		if pm_mesh == null:
			push_warning("PaletteMesh missing for block_id: " + block_id)
			return null
		inst = ValleyPaletteMesh.instantiate_palette_mesh_node(catalog, pm_mesh, glass_mode, remap_dict, false)
	else:
		var packed: PackedScene = catalog.get_cached_glb_scene(block_id)
		if packed == null:
			push_warning("GLB missing for block_id: " + block_id)
			return null
		inst = packed.instantiate()
		bind_block_materials(inst, glass_mode, remap_dict, false)

	inst.position = Vector3(float(p[0]), float(p[1]), float(p[2]))
	var target_scale: Vector3 = Vector3(-1.0 if mirror_x else 1.0, 1.0, 1.0)
	inst.basis = Basis(Vector3.UP, deg_to_rad(rot_y)) * Basis.from_scale(target_scale)
	blocks_root.add_child(inst)

	var rec_data: Dictionary = {
		"id": block_id,
		"inst_uid": inst_uid,
		"pos": [snappedf(inst.position.x, 0.001), snappedf(inst.position.y, 0.001), snappedf(inst.position.z, 0.001)],
		"rot_y": snappedf(rot_y, 0.1),
		"mirror_x": mirror_x,
		"variant": variant_name,
		"portal_to": portal_to,
		"attached_bldg": String(entry.get("attached_bldg", "")),
		"attached_face": String(entry.get("attached_face", ""))
	}
	if not custom_remap.is_empty():
		rec_data["custom_remap"] = custom_remap.duplicate(true)
	if not custom_cap.is_empty():
		rec_data["custom_capabilities"] = custom_cap.duplicate(true)
	if not saved_state.is_empty():
		rec_data["state"] = saved_state.duplicate(true)
	var item_id_s: String = String(entry.get("item_id", "")).strip_edges()
	if not item_id_s.is_empty():
		rec_data["item_id"] = item_id_s
	if is_ugc:
		rec_data["ugc_seed"] = ugc_seed
		if not ugc_params.is_empty():
			rec_data["ugc_params"] = ugc_params.duplicate(true)

	var rec: Dictionary = {
		"node": inst,
		"lights": [],
		"light_entries": [],
		"day_win_light_entries": [],
		"power_mult": 1.0,
		"force_day_lit": false,
		"dynamic_sockets": dyn_sockets,
		"capabilities": cap_profile,
		"data": rec_data,
		"_mesh_entries": [],
		"_mm_slots": [],
		"_mm_checked_out": false
	}
	var init_st: Dictionary = cap_profile.get("state", {})
	if block_id == "in_hearth_grand":
		rec["hearth_flame"] = inst.get_node("HearthFlame")
	if init_st.has("powered"):
		rec["power_mult"] = float(init_st.get("dim_level", 1.0)) if bool(init_st.get("powered", true)) else 0.0

	_refresh_record_mesh_entries(rec)
	var skip_dir_shadow: bool = bool(eff_meta.get("is_flat_floor", false)) or block_id in ["env_wildflower_patch", "env_tall_grass_tuft"]
	if skip_dir_shadow:
		for ev_sh in rec["_mesh_entries"]:
			var mi_sh: MeshInstance3D = (ev_sh as Dictionary).get("mi", null)
			if is_instance_valid(mi_sh):
				mi_sh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var col_info: Dictionary = _attach_catalog_collider(inst, block_id, eff_meta, portal_to)
	rec["_placement_boxes"] = col_info.boxes
	col_info.erase("boxes")
	rec["collider_summary"] = col_info
	rec["aabb"] = eff_meta.get("aabb", {})
	rec["surface_planes"] = eff_meta.get("surface_planes", [])
	var suppress_omni: bool = bool(entry.get("_suppress_omni_lights", false))
	var spawned_lights: Array[OmniLight3D] = []
	if not suppress_omni:
		spawned_lights = _attach_catalog_lights(inst, block_id, eff_meta, rec)
	rec["lights"] = spawned_lights
	# Add moving panels after collecting the static meshes for MultiMesh batching.
	if "curtains" in cap_profile.get("tags", []):
		rec["curtains"] = Curtains.new(catalog, b_meta, ugc_params, remap_dict)
		inst.add_child(rec.curtains)
		sync_curtains(rec, false)

	inst.set_meta("record_ref", rec)
	refresh_functional_collider_for_record(rec)
	if not _is_bulk_loading:
		refresh_single_record_lights(rec)
	spawned_records.append(rec)
	_records_by_uid[inst_uid] = rec
	if entry.get("surface_binding") is Dictionary:
		_set_surface_binding(rec, entry.surface_binding)

	if not _is_bulk_loading:
		if is_indoor_scene and (RoomShellBuilder.is_indoor_window_block(block_id) or rec.has("curtains")):
			rebuild_indoor_window_lighting_rig(last_sun_dir_to_light)
		if capability_bus != null:
			capability_bus._persist_and_apply_effectors(self, rec, "none")
		_schedule_chemistry_rebuild()
		emit_signal("nav_region_dirty", _compute_record_nav_rect(rec), _block_affects_outdoor_flora(block_id))
		if play_pop_tween:
			rec["_mm_checked_out"] = true
			play_tactile_settle_fx(inst, target_scale, inst.position, true)
			_mm_dirty_frames = maxi(_mm_dirty_frames, 12)
		else:
			_mm_dirty_frames = maxi(_mm_dirty_frames, 2)

	return inst


func _sync_record_lights_world_pos(rec: Dictionary) -> void:
	var inst: Node3D = rec.get("node", null)
	if not is_instance_valid(inst):
		return
	for item_v in rec.get("light_entries", []):
		if item_v is Dictionary:
			var item: Dictionary = item_v
			var l_node: OmniLight3D = item.get("light", null)
			if is_instance_valid(l_node) and item.has("local_offset"):
				l_node.position = inst.to_global(item["local_offset"] as Vector3)
	for dw_v in rec.get("day_win_light_entries", []):
		if dw_v is Dictionary:
			var dw: Dictionary = dw_v
			var wl: OmniLight3D = dw.get("light", null)
			if is_instance_valid(wl) and dw.has("local_offset"):
				wl.position = inst.to_global(dw["local_offset"] as Vector3)


static func capture_node_transform_snapshot(inst: Node3D) -> Dictionary:
	if not is_instance_valid(inst) or not inst.has_meta("record_ref"):
		return {}
	var rec: Dictionary = inst.get_meta("record_ref")
	var d: Dictionary = rec.get("data", {})
	return {
		"inst_uid": String(d.get("inst_uid", "")),
		"pos": inst.position,
		"rot_y": float(d.get("rot_y", 0.0)),
		"surface_binding": d.get("surface_binding", {}).duplicate(true),
		"mirror_x": bool(d.get("mirror_x", inst.scale.x < 0.0)),
		"attached_bldg": String(d.get("attached_bldg", "")),
		"attached_face": String(d.get("attached_face", ""))
	}


func transform_placed_block(
	inst: Node3D,
	new_pos: Vector3,
	new_rot_y: float,
	new_mirror_x: bool,
	attached_bldg: String = "",
	attached_face: String = "",
	play_settle_fx: bool = true,
	emit_change: bool = true,
	surface_binding: Variant = null
) -> Dictionary:
	## 无损原位平移/旋转/镜像已放置资产: 100% 保留 inst_uid、功能状态与跨资产联动拓扑连线不断裂，并与 MultiMesh O(1) 协同!
	if not is_instance_valid(inst) or not inst.has_meta("record_ref"):
		return {"ok": false}
	var rec: Dictionary = inst.get_meta("record_ref")
	var d: Dictionary = rec["data"]
	var block_id: String = String(d.get("id", ""))
	var old_rect: Rect2 = _compute_record_nav_rect(rec)
	if surface_binding == null and d.has("surface_binding"):
		# Moving a prop off its support detaches it. Rotating it in place keeps the link.
		var moved_link := make_surface_binding(d.surface_binding, new_pos, new_rot_y, new_mirror_x, d.inst_uid)
		if not moved_link.is_empty() and surface_slot_taken(moved_link, d.inst_uid):
			return {"ok": false, "reason": "surface_occupied"}
		surface_binding = moved_link

	checkout_record_from_batch(rec)

	_stop_settle(inst)
	# During a drag the graph still refers to the last committed transform.
	if not emit_change and not _is_bulk_loading and not rec.has("_nav_drag_origin"):
		rec["_nav_drag_origin"] = old_rect
	elif emit_change and rec.has("_nav_drag_origin"):
		old_rect = rec["_nav_drag_origin"]
		rec.erase("_nav_drag_origin")
	inst.position = new_pos
	var target_scale: Vector3 = Vector3(-1.0 if new_mirror_x else 1.0, 1.0, 1.0)
	inst.basis = Basis(Vector3.UP, deg_to_rad(new_rot_y)) * Basis.from_scale(target_scale)

	if emit_change:
		for body in _iter_catalog_bodies(inst):
			body.force_update_transform()
	d["pos"] = [snappedf(new_pos.x, 0.001), snappedf(new_pos.y, 0.001), snappedf(new_pos.z, 0.001)]
	d["rot_y"] = snappedf(new_rot_y, 0.1)
	d["mirror_x"] = new_mirror_x
	d["attached_bldg"] = attached_bldg
	d["attached_face"] = attached_face
	if surface_binding is Dictionary:
		_set_surface_binding(rec, surface_binding)
	_sync_surface_children(rec, emit_change)

	_sync_record_lights_world_pos(rec)

	if is_indoor_scene and (RoomShellBuilder.is_indoor_window_block(block_id) or rec.has("curtains")):
		rebuild_indoor_window_lighting_rig(last_sun_dir_to_light)

	if capability_bus != null:
		capability_bus._persist_and_apply_effectors(self, rec, "none")

	var occupied := false
	for act in resident_actors:
		if is_instance_valid(act) and act.is_seated_or_seating() and act.occupied_seat_node == inst:
			occupied = true
			_seat_by_id(inst, act.occupied_socket_uid, act)

	if play_settle_fx and not occupied and not _surface_children.has(d.inst_uid):
		play_tactile_settle_fx(inst, target_scale, new_pos, true)
	elif emit_change:
		checkin_record_to_batch(rec)

	if emit_change:
		var new_rect: Rect2 = _compute_record_nav_rect(rec)
		_schedule_chemistry_rebuild()
		emit_signal("nav_region_dirty", old_rect.merge(new_rect), _block_affects_outdoor_flora(block_id))

	return {
		"ok": true,
		"inst_uid": String(d.get("inst_uid", "")),
		"pos": d["pos"],
		"rot_y": d["rot_y"],
		"mirror_x": new_mirror_x
	}


static func collect_node_collider_rids(node: Node) -> Array[RID]:
	var rids: Array[RID] = []
	if node is CollisionObject3D:
		rids.append((node as CollisionObject3D).get_rid())
	for c in node.get_children():
		rids.append_array(collect_node_collider_rids(c))
	return rids


static func bind_block_materials_with_catalog(catalog_ref: ValleyCatalog, node: Node, glass_mode: String, remap_dict: Dictionary, is_ghost: bool, lamp_off: bool = false) -> void:
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi.mesh != null:
			for s_idx in range(mi.mesh.get_surface_count()):
				var orig_mat: Material = mi.mesh.surface_get_material(s_idx)
				var m_name: String = orig_mat.resource_name if orig_mat != null else ""
				var slot_kind: String = "palette"
				if "glass" in m_name:
					slot_kind = "glass"
				elif "foliage" in m_name:
					slot_kind = "foliage"
				elif "shadow_gobo" in m_name:
					slot_kind = "shadow_gobo"
				var override_mat: ShaderMaterial
				if lamp_off and slot_kind == "glass":
					# Use a pooled, non-emissive shade that follows ambient light.
					override_mat = catalog_ref.get_surface_material("palette", "warm", {"window_night": "stone_warm", "window_day": "stone_warm"})
				else:
					override_mat = catalog_ref.get_surface_material(slot_kind, glass_mode, remap_dict, is_ghost)
				mi.set_surface_override_material(s_idx, override_mat)
	for child in node.get_children():
		bind_block_materials_with_catalog(catalog_ref, child, glass_mode, remap_dict, is_ghost, lamp_off)


func bind_block_materials(node: Node, glass_mode: String, remap_dict: Dictionary, is_ghost: bool) -> void:
	bind_block_materials_with_catalog(catalog, node, glass_mode, remap_dict, is_ghost)


func _rebind_record_materials(rec: Dictionary) -> void:
	# An old MultiMesh slot still uses the previous material after a power or paint change.
	var checked_out: bool = rec._mm_checked_out
	if not rec._mm_slots.is_empty():
		checkout_record_from_batch(rec)
		rec._mm_slots = []
		rec._mm_checked_out = checked_out
	var data: Dictionary = rec.data
	var glass_mode: String = catalog.get_block(data.id).get("glass_mode", "warm")
	var remap := catalog.resolve_effective_remap(data.id, data.variant, data.get("custom_remap", {}))
	bind_block_materials_with_catalog(catalog, rec.node, glass_mode, remap, false, rec.get("_lamp_off", false))
	_mm_dirty_frames = maxi(_mm_dirty_frames, 2)


# Workbench and live physics use the same local shapes, including negative offsets.
static func _is_non_walkable_surface_host(block_id: String, b_meta: Dictionary) -> bool:
	if not bool(b_meta.get("is_surface_host", false)):
		return false
	if bool(b_meta.get("is_flat_floor", false)):
		return false
	if String(b_meta.get("mount", "ground")) != "ground":
		return false
	if block_id in WALKABLE_SURFACE_HOST_IDS:
		return false
	var arch: String = String(b_meta.get("archetype", ""))
	if arch in ["ugc_tactical_crate_stack", "ugc_shipping_container"]:
		return false
	return true


static func collider_layout(block_id: String, b_meta: Dictionary, portal_to: String = "") -> Dictionary:
	var aabb_info: Dictionary = b_meta.get("aabb", {})
	var min_a: Array = aabb_info.get("min", [-0.5, 0.0, -0.5])
	var max_a: Array = aabb_info.get("max", [0.5, 1.0, 0.5])
	var min_v: Vector3 = Vector3(float(min_a[0]), float(min_a[1]), float(min_a[2]))
	var max_v: Vector3 = Vector3(float(max_a[0]), float(max_a[1]), float(max_a[2]))
	var sz: Vector3 = Vector3(maxf(max_v.x - min_v.x, 0.08), maxf(max_v.y - min_v.y, 0.06), maxf(max_v.z - min_v.z, 0.08))
	var center: Vector3 = (min_v + max_v) * 0.5

	var layer_bits: int = 1
	var is_wall_mount: bool = (String(b_meta.get("mount", "ground")) == "wall")
	if bool(b_meta.get("is_wall_host", false)):
		layer_bits = 1 | 2
	elif is_wall_mount and bool(b_meta.get("is_surface_host", false)):
		layer_bits = 4 | 8
	elif bool(b_meta.get("is_surface_host", false)):
		layer_bits = 1 | 4
	elif bool(b_meta.get("is_flat_floor", false)) or is_wall_mount or block_id in ["env_wildflower_patch", "env_tall_grass_tuft"]:
		layer_bits = 8

	if not portal_to.is_empty():
		layer_bits = layer_bits | 16

	var compound_boxes: Array = []
	if b_meta.has("collider_boxes") and (b_meta["collider_boxes"] is Array) and not (b_meta["collider_boxes"] as Array).is_empty():
		compound_boxes = b_meta["collider_boxes"]
	elif block_id == "arch_pergola_trellis_3m":
		compound_boxes = [
			{"size": Vector3(0.42, sz.y, sz.z), "center": Vector3(min_v.x + 0.21, center.y, center.z), "rot_deg": Vector3.ZERO, "layers": 1},
			{"size": Vector3(0.42, sz.y, sz.z), "center": Vector3(max_v.x - 0.21, center.y, center.z), "rot_deg": Vector3.ZERO, "layers": 1},
			{"size": Vector3(sz.x, 0.55, sz.z), "center": Vector3(center.x, max_v.y - 0.28, center.z), "rot_deg": Vector3.ZERO, "layers": 1}
		]
	elif block_id == "porch_awning_2m":
		var can_y0: float = minf(2.18, maxf(2.0, max_v.y - 0.38))
		var can_h: float = maxf(0.35, max_v.y - can_y0)
		var post_top: float = can_y0
		var post_bot: float = min_v.y
		var post_h: float = maxf(0.6, post_top - post_bot)
		var post_cy: float = post_bot + post_h * 0.5
		var post_z: float = max_v.z - 0.22
		compound_boxes = [
			{"size": Vector3(0.24, post_h, 0.24), "center": Vector3(min_v.x + 0.20, post_cy, post_z), "rot_deg": Vector3.ZERO, "layers": 1},
			{"size": Vector3(0.24, post_h, 0.24), "center": Vector3(max_v.x - 0.20, post_cy, post_z), "rot_deg": Vector3.ZERO, "layers": 1},
			{"size": Vector3(sz.x, can_h, sz.z), "center": Vector3(center.x, can_y0 + can_h * 0.5, center.z), "rot_deg": Vector3.ZERO, "layers": 1}
		]
	elif block_id == "stone_steps_2m":
		var rise_y: float = maxf(0.25, max_v.y)
		var run_z: float = maxf(0.45, max_v.z - min_v.z)
		var hyp: float = sqrt(run_z * run_z + rise_y * rise_y)
		var pitch_rad: float = atan2(rise_y, run_z)
		var pitch_deg: float = rad_to_deg(pitch_rad)
		var ramp_t: float = 0.22
		var tread_w: float = maxf(0.8, sz.x - 0.44)
		var ramp_cy: float = rise_y * 0.5 - cos(pitch_rad) * ramp_t * 0.5
		var ramp_cz: float = center.z - sin(pitch_rad) * ramp_t * 0.5
		compound_boxes = [
			{"size": Vector3(tread_w, ramp_t, hyp), "center": Vector3(center.x, ramp_cy, ramp_cz), "rot_deg": Vector3(pitch_deg, 0.0, 0.0), "layers": 4},
			{"size": Vector3(0.22, maxf(0.75, rise_y * 0.85), run_z), "center": Vector3(min_v.x + 0.11, rise_y * 0.42, center.z), "rot_deg": Vector3.ZERO, "layers": 1},
			{"size": Vector3(0.22, maxf(0.75, rise_y * 0.85), run_z), "center": Vector3(max_v.x - 0.11, rise_y * 0.42, center.z), "rot_deg": Vector3.ZERO, "layers": 1}
		]
	elif block_id == "wood_bridge_3m":
		layer_bits = 4
		var deck_z: float = sz.z * 0.78
		var crown_w: float = sz.x * 0.34
		var ramp_run: float = (sz.x - crown_w) * 0.5
		var rise_h: float = 0.526
		var ramp_hyp: float = sqrt(ramp_run * ramp_run + rise_h * rise_h)
		var ramp_deg: float = rad_to_deg(atan2(rise_h, ramp_run))
		var slab_t: float = 0.24
		var mid_x: float = crown_w * 0.5 + ramp_run * 0.5
		var mid_y: float = 0.08 + rise_h * 0.5 - cos(deg_to_rad(ramp_deg)) * (slab_t * 0.5)
		compound_boxes = [
			{"size": Vector3(crown_w + 0.08, slab_t, deck_z), "center": Vector3(center.x, 0.606 - slab_t * 0.5, center.z), "rot_deg": Vector3.ZERO, "layers": 4},
			{"size": Vector3(ramp_hyp + 0.06, slab_t, deck_z), "center": Vector3(center.x - mid_x, mid_y, center.z), "rot_deg": Vector3(0.0, 0.0, ramp_deg), "layers": 4},
			{"size": Vector3(ramp_hyp + 0.06, slab_t, deck_z), "center": Vector3(center.x + mid_x, mid_y, center.z), "rot_deg": Vector3(0.0, 0.0, -ramp_deg), "layers": 4},
		]
	elif block_id in ["door_oak_entry", "door_double_glass_french"]:
		var panel_d: float = 0.28
		var step_d: float = maxf(0.35, max_v.z - 0.22)
		compound_boxes = [
			{"size": Vector3(sz.x, maxf(2.2, max_v.y), panel_d), "center": Vector3(center.x, maxf(1.1, max_v.y * 0.5), min_v.z + panel_d * 0.5), "rot_deg": Vector3.ZERO, "layers": 1},
			{"size": Vector3(sz.x * 0.92, 0.24, step_d), "center": Vector3(center.x, -0.10, 0.22 + step_d * 0.5), "rot_deg": Vector3.ZERO, "layers": 4},
		]

	var compound := not compound_boxes.is_empty()
	if not compound:
		compound_boxes = [{"center": center, "size": sz, "layers": layer_bits}]
	var boxes: Array[Dictionary] = []
	var portal_bit: int = 16 if not portal_to.is_empty() else 0
	var layers := portal_bit
	for raw in compound_boxes:
		if not raw is Dictionary:
			continue
		var size: Vector3 = raw.get("size", Vector3.ONE)
		var offset: Vector3 = raw.get("center", Vector3.ZERO)
		var degrees: Vector3 = raw.get("rot_deg", Vector3.ZERO)
		var xf := Transform3D(Basis.from_euler(degrees * (PI / 180.0)), offset)
		var box_l: int = int(raw.get("layers", layer_bits)) | portal_bit
		if is_wall_mount:
			box_l = (box_l & ~1) | 8
		boxes.append({"size": size.max(Vector3.ONE * 0.06), "transform": xf, "layers": box_l})
		layers |= box_l
	return {"boxes": boxes, "layers": layers, "mode": "compound" if compound else "aabb_box"}


func _attach_catalog_collider(inst: Node3D, block_id: String, b_meta: Dictionary, portal_to: String) -> Dictionary:
	var layout := collider_layout(block_id, b_meta, portal_to)
	var tag_non_walkable: bool = _is_non_walkable_surface_host(block_id, b_meta)
	var layer_order: Array[int] = []
	var grouped: Dictionary = {}
	for part in layout.boxes:
		var pl: int = int((part as Dictionary).get("layers", layout.layers))
		if not grouped.has(pl):
			grouped[pl] = []
			layer_order.append(pl)
		(grouped[pl] as Array).append(part)

	for gi in range(layer_order.size()):
		var grp_l: int = layer_order[gi]
		var sb := StaticBody3D.new()
		sb.name = "CatalogBody" if gi == 0 else ("CatalogBody_L%d" % grp_l)
		sb.collision_layer = grp_l
		sb.collision_mask = 0
		sb.set_meta("block_root", inst)
		sb.set_meta("block_id", block_id)
		if tag_non_walkable:
			sb.set_meta("non_walkable_surface_host", true)
		if not portal_to.is_empty():
			sb.set_meta("portal_to", portal_to)
		var parts_in_grp: Array = grouped[grp_l]
		for part_v in parts_in_grp:
			var part: Dictionary = part_v
			var cs := CollisionShape3D.new()
			var box := BoxShape3D.new()
			box.size = part.size
			cs.shape = box
			if layout.mode == "aabb_box" and layer_order.size() == 1:
				sb.transform = part.transform
			else:
				cs.transform = part.transform
			sb.add_child(cs)
		inst.add_child(sb)
	return {"mode": layout.mode, "shape_count": layout.boxes.size(), "layers": layout.layers, "boxes": layout.boxes}


func _has_nearby_night_light(world_p: Vector3, min_dist: float) -> bool:
	var min_d2: float = min_dist * min_dist
	var len_n: int = night_point_lights.size()
	var scan_start: int = maxi(0, len_n - 64)
	for idx in range(scan_start, len_n):
		var l_node: OmniLight3D = night_point_lights[idx]["light"]
		if is_instance_valid(l_node) and l_node.position.distance_squared_to(world_p) < min_d2:
			return true
	return false


# Registry entries refer to their owning block. Local light handles must not
# retain that back-reference across scene loads or editor undo.
func _local_light(entry: Dictionary) -> Dictionary:
	var handle := entry.duplicate()
	handle.erase("rec")
	return handle


func _attach_catalog_lights(inst: Node3D, block_id: String, b_meta: Dictionary, rec: Dictionary) -> Array[OmniLight3D]:
	var created: Array[OmniLight3D] = []
	var l_entries: Array = rec.get("light_entries", [])
	var dw_entries: Array = rec.get("day_win_light_entries", [])

	if block_id == "porch_awning_2m" or block_id == "awning_striped_cafe_3m":
		var local_aw_p: Vector3 = Vector3(0.0, 1.12, 0.89) if block_id == "porch_awning_2m" else Vector3(0.0, -0.65, 0.72)
		var world_aw_p: Vector3 = inst.to_global(local_aw_p)
		if not _has_nearby_night_light(world_aw_p, 2.15):
			var porch_omni: OmniLight3D = OmniLight3D.new()
			porch_omni.light_color = Color("#FFCC82")
			porch_omni.omni_range = 5.0
			porch_omni.omni_attenuation = 1.21
			porch_omni.set_meta("desired_energy", 0.0)
			porch_omni.light_energy = 0.0
			porch_omni.visible = false
			porch_omni.position = world_aw_p
			lights_root.add_child(porch_omni)
			created.append(porch_omni)
			var entry_p: Dictionary = {"light": porch_omni, "base_energy": 1.27, "mode": "night", "local_offset": local_aw_p, "rec": rec}
			night_point_lights.append(entry_p)
			l_entries.append(_local_light(entry_p))

	if is_indoor_scene and (block_id == "in_window_curtains_large" or block_id == "window_bay_oriel" or block_id == "window_round_rose" or block_id == "ugc_indoor_daylight_window" or rec.has("curtains")):
		var win_local_off: Vector3 = Vector3(0.0, -1.35, 1.85)
		var win_omni: OmniLight3D = OmniLight3D.new()
		win_omni.light_color = Color("#FFF4DE")
		win_omni.omni_range = 6.6
		win_omni.omni_attenuation = 1.65
		win_omni.set_meta("desired_energy", 0.42)
		win_omni.light_energy = 0.42
		win_omni.position = inst.to_global(win_local_off)
		lights_root.add_child(win_omni)
		created.append(win_omni)
		day_window_lights.append(win_omni)
		dw_entries.append({"light": win_omni, "local_offset": win_local_off})

	var lights_spec: Array = b_meta.get("lights", [])
	var is_window_block: bool = block_id.begins_with("window_") or block_id == "roof_dormer_gable"
	var is_lantern: bool = block_id.begins_with("lantern_")

	for l_v in lights_spec:
		if not (l_v is Dictionary):
			continue
		var l_cfg: Dictionary = l_v
		var off_a: Array = l_cfg.get("offset", [0.0, 1.0, 0.5])
		var local_off: Vector3 = Vector3(float(off_a[0]), float(off_a[1]), float(off_a[2]))
		if is_window_block and not is_indoor_scene:
			local_off += Vector3(0.0,-0.38,0.54)
		var world_lp: Vector3 = inst.to_global(local_off)
		var mode: String = String(l_cfg.get("mode", "night"))

		if is_window_block and mode != "always" and _has_nearby_night_light(world_lp, 2.35):
			continue

		var omni: OmniLight3D = OmniLight3D.new()
		omni.light_color = Color(String(l_cfg.get("color", "#FFBE55")))
		var energy_gain: float = (0.65 if is_indoor_scene else 1.04) if is_window_block else (1.16 if is_lantern else 0.88)
		var base_e: float = float(l_cfg.get("energy", 1.2)) * energy_gain
		omni.omni_range = float(l_cfg.get("range", 5.2)) * (1.26 if is_lantern else 1.12)
		omni.omni_attenuation = 1.15 if (is_lantern or (is_window_block and not is_indoor_scene)) else 1.62
		omni.position = world_lp
		lights_root.add_child(omni)
		created.append(omni)

		var entry_item: Dictionary = {"light": omni, "base_energy": base_e, "mode": mode, "local_offset": local_off, "rec": rec}
		l_entries.append(_local_light(entry_item))
		if mode == "always":
			var init_ae: float = base_e * 0.65
			omni.set_meta("desired_energy", init_ae)
			omni.light_energy = init_ae
			omni.visible = (init_ae > 0.004)
			always_point_lights.append(entry_item)
		else:
			omni.set_meta("desired_energy", 0.0)
			omni.light_energy = 0.0
			omni.visible = false
			night_point_lights.append(entry_item)

	rec["light_entries"] = l_entries
	rec["day_win_light_entries"] = dw_entries
	return created


func _compute_continuous_light_multipliers(dusk_w: float, night_w: float, weather_id: String) -> Vector2:
	var is_rain_out: bool = (not is_indoor_scene) and (weather_id == "summer_rain")
	var day_n: float = 0.44 if is_rain_out else 0.0
	var day_a: float = 0.80 if is_rain_out else 0.62
	var night_mult: float = lerpf(lerpf(day_n, 0.74, dusk_w), 1.0, night_w)
	var always_mult: float = lerpf(lerpf(day_a, 0.88, dusk_w), 1.0, night_w)
	return Vector2(night_mult, always_mult)


func _enforce_light_visibility_and_cluster_budget() -> void:
	## r20 光照簇瘦身: 零能量光源彻底休眠 (visible=false)；超大客访家园 (>28 盏灯同亮) 按视点优先级平滑衰减并裁剪至 28 盏!
	var lit_candidates: Array[Dictionary] = []
	var sleep_cnt: int = 0
	var win_night_demote: bool = (last_night_w > 0.6)

	for w_light in day_window_lights:
		if is_instance_valid(w_light):
			var des_w: float = float(w_light.get_meta("desired_energy", w_light.light_energy))
			if des_w > 0.004:
				var d2_w: float = w_light.position.distance_squared_to(light_budget_focus_pos)
				var w_score: float = (d2_w + 1200.0) if win_night_demote else -500.0
				lit_candidates.append({"light": w_light, "score": w_score, "desired_energy": des_w})
			else:
				w_light.light_energy = 0.0
				w_light.visible = false
				sleep_cnt += 1

	for item_a in always_point_lights:
		var a_node: OmniLight3D = item_a["light"]
		if is_instance_valid(a_node):
			var des_a: float = float(a_node.get_meta("desired_energy", a_node.light_energy))
			if des_a > 0.004:
				var d2_a: float = a_node.position.distance_squared_to(light_budget_focus_pos)
				lit_candidates.append({"light": a_node, "score": d2_a * 0.6, "desired_energy": des_a})
			else:
				a_node.light_energy = 0.0
				a_node.visible = false
				sleep_cnt += 1

	for item_n in night_point_lights:
		var n_node: OmniLight3D = item_n["light"]
		if is_instance_valid(n_node):
			var des_n: float = float(n_node.get_meta("desired_energy", n_node.light_energy))
			if des_n > 0.004:
				var rec_n: Dictionary = item_n.get("rec", {})
				var prio_bias: float = -250.0 if bool(rec_n.get("force_day_lit", false)) else 0.0
				var d2_n: float = n_node.position.distance_squared_to(light_budget_focus_pos)
				lit_candidates.append({"light": n_node, "score": d2_n + prio_bias, "desired_energy": des_n})
			else:
				n_node.light_energy = 0.0
				n_node.visible = false
				sleep_cnt += 1

	if lit_candidates.size() <= MAX_ACTIVE_CLUSTER_LIGHTS:
		for cd in lit_candidates:
			var l_full: OmniLight3D = cd["light"]
			l_full.light_energy = float(cd["desired_energy"])
			l_full.visible = true
		_active_visible_omni_lights = lit_candidates.size()
		_sleeping_omni_lights = sleep_cnt
		return

	lit_candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["score"]) < float(b["score"]))
	var margin_start_idx: int = maxi(0, MAX_ACTIVE_CLUSTER_LIGHTS - 6)
	var score_start: float = float(lit_candidates[margin_start_idx]["score"])
	var cutoff_score: float = float(lit_candidates[MAX_ACTIVE_CLUSTER_LIGHTS]["score"])
	var score_span: float = cutoff_score - score_start

	var active_cnt: int = 0
	for i in range(lit_candidates.size()):
		var ln: OmniLight3D = lit_candidates[i]["light"]
		var des_e: float = float(lit_candidates[i]["desired_energy"])
		if i < MAX_ACTIVE_CLUSTER_LIGHTS:
			var atten: float = 1.0
			if i >= margin_start_idx:
				var cur_sc: float = float(lit_candidates[i]["score"])
				if score_span > 0.05 and cur_sc > 0.0:
					var t_sc: float = clampf((cur_sc - score_start) / score_span, 0.0, 1.0)
					atten = lerpf(1.0, 0.16, smoothstep(0.0, 1.0, t_sc))
				else:
					var t_rk: float = float(i - margin_start_idx + 1) / float(MAX_ACTIVE_CLUSTER_LIGHTS - margin_start_idx + 1)
					atten = lerpf(1.0, 0.20, smoothstep(0.0, 1.0, t_rk))
			ln.light_energy = des_e * atten
			ln.visible = (ln.light_energy > 0.004)
			if ln.visible:
				active_cnt += 1
			else:
				sleep_cnt += 1
		else:
			ln.light_energy = 0.0
			ln.visible = false
			sleep_cnt += 1
	_active_visible_omni_lights = active_cnt
	_sleeping_omni_lights = sleep_cnt


func update_light_budget_focus(focus_world: Vector3) -> void:
	if focus_world.distance_squared_to(light_budget_focus_pos) > 0.0225:
		light_budget_focus_pos = focus_world
		if (night_point_lights.size() + always_point_lights.size() + day_window_lights.size()) > MAX_ACTIVE_CLUSTER_LIGHTS:
			_enforce_light_visibility_and_cluster_budget()


func refresh_single_record_lights(rec: Dictionary) -> void:
	var mults: Vector2 = _compute_continuous_light_multipliers(last_dusk_w, last_night_w, last_weather_id)
	var p_mult: float = float(rec.get("power_mult", 1.0))
	var lamp_off: bool = p_mult <= 0.0 and rec.capabilities.get("state", {}).has("powered")
	if lamp_off != rec.get("_lamp_off", false):
		rec["_lamp_off"] = lamp_off
		_rebind_record_materials(rec)
	var force_day: bool = bool(rec.get("force_day_lit", false))
	var l_entries: Array = rec.get("light_entries", [])
	for item_v in l_entries:
		if not (item_v is Dictionary):
			continue
		var item: Dictionary = item_v
		var l_node: OmniLight3D = item["light"]
		if not is_instance_valid(l_node):
			continue
		var base_e: float = float(item["base_energy"])
		var mode: String = String(item.get("mode", "night"))
		var env_m: float = mults.y if mode == "always" else mults.x
		if force_day and p_mult > 0.01:
			env_m = maxf(env_m, 0.78)
		var des_e: float = base_e * env_m * p_mult
		l_node.set_meta("desired_energy", des_e)
		l_node.light_energy = des_e
		l_node.visible = (des_e > 0.004)
	if not _is_bulk_loading:
		_enforce_light_visibility_and_cluster_budget()


func set_visual_lighting_preview_active(active: bool) -> void:
	visual_preview_active = active


func apply_lights_for_time(time_preset: int, weather_id: String = "clear_pollen", is_visual_preview: bool = false) -> void:
	if not is_visual_preview and not visual_preview_active:
		last_time_preset = time_preset
	var dw: float = 1.0 if time_preset == 1 else 0.0
	var nw: float = 1.0 if time_preset == 2 else 0.0
	apply_continuous_lights(dw, nw, weather_id, last_sun_dir_to_light, is_visual_preview)


func apply_continuous_lights(
	dusk_w: float,
	night_w: float,
	weather_id: String = "clear_pollen",
	dir_to_sun: Vector3 = Vector3.ZERO,
	is_visual_preview: bool = false
) -> void:
	last_dusk_w = clampf(dusk_w, 0.0, 1.0)
	last_night_w = clampf(night_w, 0.0, 1.0)
	last_weather_id = weather_id
	if not is_visual_preview and not visual_preview_active:
		if last_night_w >= 0.55:
			last_time_preset = 2
		elif last_dusk_w >= 0.45:
			last_time_preset = 1
		else:
			last_time_preset = 0

	var mults: Vector2 = _compute_continuous_light_multipliers(last_dusk_w, last_night_w, weather_id)
	var win_col: Color = Color("#FFF4DE").lerp(Color("#FFB45E"), last_dusk_w).lerp(Color("#7FA4DE"), last_night_w)
	var win_energy: float = lerpf(lerpf(0.36, 0.48, last_dusk_w), 0.22, last_night_w)

	for item in night_point_lights:
		var l_node: OmniLight3D = item["light"]
		if is_instance_valid(l_node):
			var rec_n: Dictionary = item.get("rec", {})
			var pm_n: float = float(rec_n.get("power_mult", 1.0))
			var env_n: float = maxf(mults.x, 0.78) if (bool(rec_n.get("force_day_lit", false)) and pm_n > 0.01) else mults.x
			var des_n: float = float(item["base_energy"]) * env_n * pm_n
			l_node.set_meta("desired_energy", des_n)
			l_node.light_energy = des_n

	for item in always_point_lights:
		var a_node: OmniLight3D = item["light"]
		if is_instance_valid(a_node):
			var rec_a: Dictionary = item.get("rec", {})
			var pm_a: float = float(rec_a.get("power_mult", 1.0))
			var des_a: float = float(item["base_energy"]) * mults.y * pm_a
			a_node.set_meta("desired_energy", des_a)
			a_node.light_energy = des_a

	for w_light in day_window_lights:
		if is_instance_valid(w_light):
			w_light.light_color = win_col
			var des_w: float = 0.0 if w_light.get_meta("curtain_closed", false) else win_energy
			w_light.set_meta("desired_energy", des_w)
			w_light.light_energy = des_w

	_enforce_light_visibility_and_cluster_budget()

	if window_shaft_mat != null:
		var shaft_col: Color = Color(1.00, 0.93, 0.72).lerp(Color(1.00, 0.72, 0.38), last_dusk_w).lerp(Color(0.56, 0.70, 0.96), last_night_w)
		var night_shaft_fade: float = 1.0 - smoothstep(0.68, 0.85, last_night_w)
		var shaft_e: float = lerpf(lerpf(0.145, 0.205, last_dusk_w), 0.042, last_night_w) * night_shaft_fade
		var shimmer_e: float = 0.35 * (1.0 - smoothstep(0.55, 0.85, last_night_w))
		if last_night_w > 0.85:
			shaft_e = 0.0
			shimmer_e = 0.0
		window_shaft_mat.set_shader_parameter("beam_color", shaft_col)
		window_shaft_mat.set_shader_parameter("beam_energy", shaft_e)
		window_shaft_mat.set_shader_parameter("dust_shimmer", shimmer_e)

	if is_indoor_scene and dir_to_sun.length_squared() > 0.01:
		if dir_to_sun.normalized().distance_to(last_sun_dir_to_light) > 0.015 or indoor_window_rig == null:
			rebuild_indoor_window_lighting_rig(dir_to_sun)


func remove_block_node_bundle(inst: Node3D, cascade: bool = true, keeping_seats: bool = false) -> Dictionary:
	if is_instance_valid(inst):
		_stop_settle(inst)
	var children: Array = []
	if cascade and inst.has_meta("record_ref"):
		var host: Dictionary = inst.get_meta("record_ref")
		for child in surface_children(host.data.inst_uid):
			children.append(remove_block_node_bundle(child.node))
	## 移除节点并完整打包其序列化数据与关联的 ValleyCapabilityBus 跨资产联动边，供 Undo 100% 无损恢复!
	for i in range(spawned_records.size()):
		var rec: Dictionary = spawned_records[i]
		if rec["node"] == inst:
			var dirty_rect: Rect2 = _compute_record_nav_rect(rec)
			if rec.has("_nav_drag_origin"):
				dirty_rect = dirty_rect.merge(rec["_nav_drag_origin"])
			# queue_free waits until frame end, while an Agent can query nav immediately.
			for removed_body in _iter_catalog_bodies(inst):
				removed_body.collision_layer = 0
			checkout_record_from_batch(rec)
			var rem_uid: String = String((rec["data"] as Dictionary).get("inst_uid", ""))
			# A3: 若该家具上有居民正在落座，先安全起身回落到可用地面并清理权威占用状态，避免悬空或撤销后状态撕裂
			for act in resident_actors:
				if not is_instance_valid(act):
					continue
				var on_this_chair: bool = (act.occupied_seat_node == inst) or (not rem_uid.is_empty() and act.occupied_socket_uid.begins_with(rem_uid + ":"))
				if on_this_chair and not keeping_seats:
					var eject_pos: Vector3 = resolve_safe_seat_stand_pos(inst, act.current_anchor_pos, act.seat_facing_deg, act.last_stand_pos)
					act.last_stand_pos = eject_pos
					act.stand_up_to(eject_pos, true)
					if capability_bus != null:
						capability_bus.notify_seat_occupancy(self, inst, false, act.char_id)
			var saved_data: Dictionary = (rec["data"] as Dictionary).duplicate(true)
			_set_surface_binding(rec, {})
			if saved_data.has("state") and saved_data["state"] is Dictionary:
				(saved_data["state"] as Dictionary)["occupied"] = false
				(saved_data["state"] as Dictionary)["occupant_id"] = ""
				(saved_data["state"] as Dictionary).erase("occupant_ids")
			var block_id: String = String(saved_data.get("id", ""))
			if not rem_uid.is_empty():
				_records_by_uid.erase(rem_uid)
			var detached_links: Array = []
			if capability_bus != null and not rem_uid.is_empty():
				capability_bus._remove_fx_bundle(rem_uid)
				for li in range(capability_bus.asset_links.size() - 1, -1, -1):
					var lnk: Dictionary = capability_bus.asset_links[li]
					if String(lnk.get("source_uid", "")) == rem_uid or String(lnk.get("target_uid", "")) == rem_uid:
						detached_links.append(lnk.duplicate(true))
						capability_bus.asset_links.remove_at(li)
			var ls: Array = rec["lights"]
			for registry in [night_point_lights,always_point_lights]:
				for k in range(registry.size()-1,-1,-1):
					if registry[k]["light"] in ls: registry.remove_at(k)
			for light in ls:
				day_window_lights.erase(light)
			for l_obj in ls:
				if is_instance_valid(l_obj):
					l_obj.queue_free()
			spawned_records.remove_at(i)
			inst.queue_free()
			if is_indoor_scene and (RoomShellBuilder.is_indoor_window_block(block_id) or rec.has("curtains")):
				rebuild_indoor_window_lighting_rig(last_sun_dir_to_light)
			_mm_dirty_frames = maxi(_mm_dirty_frames, 4)
			_schedule_chemistry_rebuild()
			emit_signal("nav_region_dirty", dirty_rect, _block_affects_outdoor_flora(block_id))
			return {
				"entry": saved_data,
				"surface_children": children,
				"detached_links": detached_links
			}
	return {}


func restore_block_node_bundle(bundle: Dictionary, play_fx: bool = true) -> Node3D:
	var entry: Dictionary = bundle.get("entry", {})
	if entry.is_empty():
		return null
	var children: Array = bundle.get("surface_children", [])
	var inst: Node3D = spawn_block_from_entry(entry, play_fx and children.is_empty())
	if inst == null:
		return null
	for child in children:
		restore_block_node_bundle(child, play_fx)
	var links: Array = bundle.get("detached_links", [])
	if capability_bus != null and not links.is_empty():
		for lv in links:
			if lv is Dictionary:
				var ld: Dictionary = (lv as Dictionary).duplicate(true)
				var lid: String = String(ld.get("id", ""))
				var exists: bool = false
				for cur_l in capability_bus.asset_links:
					if String(cur_l.get("id", "")) == lid:
						exists = true
						break
				if not exists:
					capability_bus.asset_links.append(ld)
	return inst


func remove_block_node(inst: Node3D) -> Dictionary:
	var bundle: Dictionary = remove_block_node_bundle(inst)
	return bundle.get("entry", {})


func mutate_placed_ugc_node(inst: Node3D, new_seed: int, width_delta: float) -> Dictionary:
	if not inst.has_meta("record_ref"):
		return {}
	var rec: Dictionary = inst.get_meta("record_ref")
	var data: Dictionary = (rec["data"] as Dictionary).duplicate(true)
	var block_id: String = String(data.get("id", ""))
	if not catalog.is_ugc_procedural(block_id):
		return {}
	var b_meta: Dictionary = catalog.get_block(block_id)
	var base_p: Dictionary = b_meta.get("params", {})
	var cur_p: Dictionary = (data.get("ugc_params", {}) as Dictionary).duplicate(true) if data.get("ugc_params", null) is Dictionary else {}
	if absf(width_delta) > 0.001 and base_p.has("width_m"):
		var cur_w: float = float(cur_p.get("width_m", base_p.get("width_m", 2.4)))
		var min_w: float = float(base_p.get("min_width_m", 1.2))
		var max_w: float = float(base_p.get("max_width_m", 4.8))
		cur_p["width_m"] = snappedf(clampf(cur_w + width_delta, min_w, max_w), 0.05)
		data["ugc_params"] = cur_p
	if new_seed > 0:
		data["ugc_seed"] = new_seed
	var result := apply_ugc_state_to_uid(data.inst_uid, int(data.get("ugc_seed", -1)), cur_p)
	return result.get("data", {})


func paint_placed_node_custom_remap(inst: Node3D, new_custom_remap: Dictionary) -> void:
	if not inst.has_meta("record_ref"):
		return
	var rec: Dictionary = inst.get_meta("record_ref")
	var data: Dictionary = rec["data"]
	if new_custom_remap.is_empty():
		data.erase("custom_remap")
	else:
		data["custom_remap"] = new_custom_remap.duplicate(true)
	_rebind_record_materials(rec)


func apply_ugc_state_to_uid(
	inst_uid: String,
	new_seed: int,
	new_ugc_params: Dictionary,
	play_fx: bool = true
) -> Dictionary:
	var rec: Dictionary = find_record_by_uid(inst_uid)
	if rec.is_empty() or not is_instance_valid(rec.get("node", null)):
		return {"ok": false, "msg": "Asset uid not found: " + inst_uid}
	var inst: Node3D = rec["node"]
	var old_data: Dictionary = (rec["data"] as Dictionary).duplicate(true)
	var block_id: String = String(old_data.get("id", ""))
	if not catalog.is_ugc_procedural(block_id):
		return {"ok": false, "msg": "Asset is not procedural UGC: " + block_id}

	var b_meta: Dictionary = catalog.get_block(block_id)
	var before_seed: int = int(old_data.get("ugc_seed", int(b_meta.get("default_seed", 101))))
	var before_params: Dictionary = (old_data.get("ugc_params", {}) as Dictionary).duplicate(true) if old_data.get("ugc_params", null) is Dictionary else {}
	var old_rect: Rect2 = _compute_record_nav_rect(rec)
	var saved_links: Array = capability_bus.serialize_links() if capability_bus != null else []

	var final_seed: int = new_seed if new_seed > 0 else before_seed
	var clean_params: Dictionary = new_ugc_params.duplicate(true)
	var next_data: Dictionary = old_data.duplicate(true)
	next_data["ugc_seed"] = final_seed
	if clean_params.is_empty():
		next_data.erase("ugc_params")
	else:
		next_data["ugc_params"] = clean_params

	var children := surface_children(inst_uid)
	var sitters: Array[ValleyResidentActor] = []
	for actor in resident_actors:
		if is_instance_valid(actor) and actor.is_seated_or_seating() and actor.occupied_seat_node == inst:
			sitters.append(actor)
	if not children.is_empty() or not sitters.is_empty():
		var candidate := UgcProceduralAssetBuilder.build_ugc_package(catalog, b_meta, final_seed, clean_params).duplicate()
		candidate["data"] = next_data
		for actor in sitters:
			var slot := actor.occupied_socket_uid.get_slice(":seat_", 1).to_int()
			if slot < 0 or slot >= candidate.sockets.size() or candidate.sockets[slot].get("type") != "seat":
				return {"ok": false, "reason": "seat_in_use", "msg": "请先让 " + actor.char_id + " 从长椅上起身"}
		for child in children:
			var c_link: Dictionary = child.data.surface_binding
			var cand_pl: Dictionary = _bound_plane(candidate, c_link)
			if cand_pl.is_empty():
				return {"ok": false, "reason": "surface_in_use", "msg": "请先移走层板上的物品"}
			var prev_pl: Dictionary = _bound_plane(rec, c_link)
			var c_aabb: Dictionary = child.get("aabb", {})
			var c_sz: Array = c_aabb.get("size", [0.0, 0.0, 0.0])
			var req_mx: float = clampf(float(c_sz[0]) * 0.42, 0.0, 0.16)
			var req_mz: float = clampf(float(c_sz[2]) * 0.42, 0.0, 0.16)
			var cx: float = float(c_link.get("local_x", 0.0))
			var cz: float = float(c_link.get("local_z", 0.0))
			if not prev_pl.is_empty():
				req_mx = minf(req_mx, minf(cx - float(prev_pl.min_x), float(prev_pl.max_x) - cx))
				req_mz = minf(req_mz, minf(cz - float(prev_pl.min_z), float(prev_pl.max_z) - cz))
			req_mx = maxf(req_mx, 0.0)
			req_mz = maxf(req_mz, 0.0)
			if cx - req_mx < float(cand_pl.min_x) - 0.001 or cx + req_mx > float(cand_pl.max_x) + 0.001 or cz - req_mz < float(cand_pl.min_z) - 0.001 or cz + req_mz > float(cand_pl.max_z) + 0.001:
				return {"ok": false, "reason": "surface_in_use", "msg": "请先移走层板上的物品"}
	remove_block_node_bundle(inst, false, not sitters.is_empty())
	var rebuilt: Node3D = spawn_block_from_entry(next_data, play_fx and children.is_empty() and sitters.is_empty())
	if capability_bus != null:
		capability_bus.load_links_from_array(saved_links)
	if rebuilt == null or not rebuilt.has_meta("record_ref"):
		return {"ok": false, "msg": "Failed to rebuild procedural node: " + inst_uid}

	var new_rec: Dictionary = rebuilt.get_meta("record_ref")
	for actor in sitters:
		_seat_by_id(rebuilt, actor.occupied_socket_uid, actor)
	_sync_surface_children(new_rec, true)
	var new_rect: Rect2 = _compute_record_nav_rect(new_rec)
	emit_signal("nav_region_dirty", old_rect.merge(new_rect), _block_affects_outdoor_flora(block_id))

	return {
		"ok": true,
		"inst_uid": inst_uid,
		"block_id": block_id,
		"before_seed": before_seed,
		"before_params": before_params,
		"after_seed": final_seed,
		"after_params": clean_params,
		"data": (new_rec["data"] as Dictionary).duplicate(true),
		"aabb": new_rec.get("aabb", {}),
		"socket_count": (new_rec.get("dynamic_sockets", []) as Array).size()
	}


# Logical transforms are independent of squash/stretch and negative scale decomposition.
static func logical_transform(rec: Dictionary) -> Transform3D:
	var d: Dictionary = rec.data
	var p: Array = d.pos
	var scale_x := -1.0 if d.mirror_x else 1.0
	var basis := Basis(Vector3.UP, deg_to_rad(float(d.rot_y))) * Basis.from_scale(Vector3(scale_x, 1, 1))
	return Transform3D(basis, Vector3(p[0], p[1], p[2]))


func surface_children(uid: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for key in _surface_children.get(uid, {}):
		var child := find_record_by_uid(key)
		if not child.is_empty():
			out.append(child)
	return out


func _set_surface_binding(rec: Dictionary, link: Dictionary) -> void:
	var d: Dictionary = rec.data
	var previous := str(d.get("surface_binding", {}).get("host_uid", ""))
	if _surface_children.has(previous):
		_surface_children[previous].erase(d.inst_uid)
		if _surface_children[previous].is_empty():
			_surface_children.erase(previous)
	d.erase("surface_binding")
	var uid := str(link.get("host_uid", ""))
	if uid.is_empty() or uid == d.inst_uid:
		return
	if not (link.get("plane_id") is String):
		return
	for key in ["local_x", "local_z", "rot_y_rel"]:
		var number: Variant = link.get(key, 0 if key == "rot_y_rel" else null)
		if not (number is float or number is int) or not is_finite(float(number)):
			return
	if not _surface_children.has(uid):
		_surface_children[uid] = {}
	_surface_children[uid][d.inst_uid] = true
	d["surface_binding"] = link.duplicate(true)


func _can_bind(host: Dictionary, child_uid: String) -> bool:
	var seen := {}
	while not host.is_empty():
		var uid: String = host.data.inst_uid
		if uid == child_uid or seen.has(uid):
			return false
		seen[uid] = true
		if not host.data.has("surface_binding"):
			return true
		host = find_record_by_uid(str(host.data.surface_binding.get("host_uid", "")))
	return false


func _bound_plane(host: Dictionary, link: Dictionary) -> Dictionary:
	if not link.has("local_x") or not link.has("local_z"):
		return {}
	var x := float(link.local_x)
	var z := float(link.local_z)
	for pl in get_record_local_surface_planes(host):
		if pl.id == link.get("plane_id") and x >= pl.min_x - 0.001 and x <= pl.max_x + 0.001 and z >= pl.min_z - 0.001 and z <= pl.max_z + 0.001:
			return pl
	return {}


func surface_slot_taken(link: Dictionary, except_uid: String = "") -> bool:
	for child in surface_children(link.host_uid):
		var other: Dictionary = child.data.surface_binding
		if child.data.inst_uid != except_uid and other.plane_id == link.plane_id:
			if absf(other.local_x - link.local_x) < 0.001 and absf(other.local_z - link.local_z) < 0.001:
				return true
	return false


func make_surface_binding(hit: Dictionary, pos: Vector3, yaw: float, mirror: bool, child_uid: String = "") -> Dictionary:
	var host := find_record_by_uid(str(hit.get("host_uid", "")))
	if not _can_bind(host, child_uid):
		return {}
	var local := logical_transform(host).affine_inverse() * pos
	var link := {"host_uid": host.data.inst_uid, "plane_id": hit.plane_id,
		"local_x": local.x, "local_z": local.z,
		"rot_y_rel": (yaw - host.data.rot_y) * (-1.0 if host.data.mirror_x else 1.0),
		"mirror_rel": mirror != host.data.mirror_x}
	var pl := _bound_plane(host, link)
	if pl.is_empty() or absf(pl.y - local.y) > 0.001:
		return {}
	return link


static func surface_pose(host: Dictionary, link: Dictionary, plane: Dictionary) -> Dictionary:
	var pos := logical_transform(host) * Vector3(link.local_x, plane.y, link.local_z)
	var d: Dictionary = host.data
	return {"pos": pos, "rot_y": fposmod(d.rot_y + (-1.0 if d.mirror_x else 1.0) * float(link.get("rot_y_rel", 0)), 360.0),
		"mirror_x": bool(d.mirror_x) != bool(link.get("mirror_rel", false))}


func _sync_surface_children(host: Dictionary, emit_change: bool) -> void:
	for child in surface_children(host.data.inst_uid):
		var link: Dictionary = child.data.surface_binding
		var pl := _bound_plane(host, link)
		if pl.is_empty():
			continue
		var pose := surface_pose(host, link, pl)
		transform_placed_block(child.node, pose.pos, pose.rot_y, pose.mirror_x, "", "", false, emit_change, link)
		if _is_bulk_loading:
			child["_mm_checked_out"] = false


func get_record_local_surface_planes(rec: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if rec.is_empty():
		return out
	var raw_sp: Variant = rec.get("surface_planes", [])
	if raw_sp is Array and not (raw_sp as Array).is_empty():
		for pv in raw_sp:
			if pv is Dictionary:
				var plane: Dictionary = pv.duplicate(true)
				if not plane.has("id"):
					plane["id"] = "tier_%d" % out.size()
				out.append(plane)
		return out
	var d: Dictionary = rec.get("data", {})
	var bid: String = String(d.get("id", ""))
	var b_meta: Dictionary = catalog.get_block(bid) if catalog != null else {}
	if bool(b_meta.get("is_surface_host", false)) and not b_meta.has("declarative_surface_planes"):
		var aabb_d: Dictionary = rec.get("aabb", b_meta.get("aabb", {}))
		var mn: Array = aabb_d.get("min", [-0.45, 0.0, -0.35])
		var mx: Array = aabb_d.get("max", [0.45, 0.85, 0.35])
		var top_y: float = float(BUILTIN_GLB_SURFACE_TOP_Y.get(bid, float(mx[1])))
		out.append({
			"id": "tier_0",
			"y": snappedf(top_y, 0.001),
			"min_x": snappedf(float(mn[0]) * 0.92, 0.005),
			"max_x": snappedf(float(mx[0]) * 0.92, 0.005),
			"min_z": snappedf(float(mn[2]) * 0.92, 0.005),
			"max_z": snappedf(float(mx[2]) * 0.92, 0.005)
		})
	return out


func list_world_surface_planes_for_uid(inst_uid: String) -> Array[Dictionary]:
	var rec: Dictionary = find_record_by_uid(inst_uid)
	var out: Array[Dictionary] = []
	if rec.is_empty() or not is_instance_valid(rec.get("node", null)):
		return out
	var xf := logical_transform(rec)
	var planes: Array[Dictionary] = get_record_local_surface_planes(rec)
	for idx in range(planes.size()):
		var pl: Dictionary = planes[idx]
		var ly: float = float(pl.get("y", 0.75))
		var lcx: float = (float(pl.get("min_x", -0.3)) + float(pl.get("max_x", 0.3))) * 0.5
		var lcz: float = (float(pl.get("min_z", -0.3)) + float(pl.get("max_z", 0.3))) * 0.5
		var wc: Vector3 = xf * Vector3(lcx, ly, lcz)
		out.append({
			"index": idx,
			"id": String(pl.get("id", "tier_%d" % idx)),
			"local_y": ly,
			"world_y": snappedf(wc.y, 0.001),
			"world_center": [snappedf(wc.x, 0.001), snappedf(wc.y, 0.001), snappedf(wc.z, 0.001)],
			"span_xz": [
				snappedf(float(pl.get("max_x", 0.3)) - float(pl.get("min_x", -0.3)), 0.005),
				snappedf(float(pl.get("max_z", 0.3)) - float(pl.get("min_z", -0.3)), 0.005)
			],
			"local_bounds": pl
		})
	return out


func raycast_multi_surface_planes(ro: Vector3, rd: Vector3, exclude_uid: String = "") -> Dictionary:
	var best_t: float = 1e9
	var best_hit: Dictionary = {}
	for rec in spawned_records:
		var inst: Node3D = rec.get("node", null)
		if not is_instance_valid(inst):
			continue
		var d: Dictionary = rec.get("data", {})
		var uid: String = String(d.get("inst_uid", ""))
		if not exclude_uid.is_empty() and uid == exclude_uid:
			continue
		var bid: String = String(d.get("id", ""))
		var bm: Dictionary = catalog.get_block(bid) if catalog != null else {}
		var planes: Array[Dictionary] = get_record_local_surface_planes(rec)
		if planes.is_empty() or (not bool(bm.get("is_surface_host", false)) and planes.size() < 2):
			continue
		var xf := logical_transform(rec)
		var inv_xf := xf.affine_inverse()
		var l_ro: Vector3 = inv_xf * ro
		var l_rd: Vector3 = (inv_xf.basis * rd)
		if absf(l_rd.y) < 1e-4:
			continue
		for pi in range(planes.size()):
			var pl: Dictionary = planes[pi]
			var py: float = float(pl.get("y", 0.75))
			var t_hit: float = (py - l_ro.y) / l_rd.y
			if t_hit <= 0.05 or t_hit >= best_t:
				continue
			var l_pt: Vector3 = l_ro + l_rd * t_hit
			if (
				l_pt.x >= float(pl.get("min_x", -0.4)) - 0.03
				and l_pt.x <= float(pl.get("max_x", 0.4)) + 0.03
				and l_pt.z >= float(pl.get("min_z", -0.3)) - 0.03
				and l_pt.z <= float(pl.get("max_z", 0.3)) + 0.03
			):
				var w_pt: Vector3 = xf * Vector3(l_pt.x, py, l_pt.z)
				var host_origin_y: float = xf.origin.y
				if (py > 0.02 or w_pt.y > 0.04) and w_pt.y <= host_origin_y + 3.0:
					best_t = t_hit
					best_hit = {
						"found": true,
						"host_uid": uid,
						"host_node": inst,
						"plane_id": String(pl.get("id", "tier_%d" % pi)),
						"plane_index": pi,
						"position": w_pt
					}
	return best_hit


func hot_reload_placed_blueprint_instances(target_block_id: String, play_fx: bool = false) -> int:
	if target_block_id.is_empty() or not catalog.is_ugc_procedural(target_block_id):
		return 0
	var matching_uids: Array[String] = []
	for rec in spawned_records:
		var d: Dictionary = rec.get("data", {})
		if String(d.get("id", "")) == target_block_id:
			var uid: String = String(d.get("inst_uid", ""))
			if not uid.is_empty():
				matching_uids.append(uid)
	var reloaded: int = 0
	var b_meta: Dictionary = catalog.get_block(target_block_id)
	for uid in matching_uids:
		var rec_now: Dictionary = find_record_by_uid(uid)
		if rec_now.is_empty():
			continue
		var d_now: Dictionary = rec_now.get("data", {})
		var cur_s: int = int(d_now.get("ugc_seed", int(b_meta.get("default_seed", 101))))
		var cur_p: Dictionary = (d_now.get("ugc_params", {}) as Dictionary).duplicate(true) if d_now.get("ugc_params", null) is Dictionary else {}
		var res: Dictionary = apply_ugc_state_to_uid(uid, cur_s, cur_p, play_fx)
		if bool(res.get("ok", false)):
			reloaded += 1
	return reloaded


func mutate_placed_ugc_substyle(inst: Node3D, param_patch: Dictionary) -> Dictionary:
	if not inst.has_meta("record_ref"):
		return {}
	var rec: Dictionary = inst.get_meta("record_ref")
	var data: Dictionary = (rec["data"] as Dictionary).duplicate(true)
	var block_id: String = String(data.get("id", ""))
	if not catalog.is_ugc_procedural(block_id):
		return {}
	var cur_p: Dictionary = (data.get("ugc_params", {}) as Dictionary).duplicate(true) if data.get("ugc_params", null) is Dictionary else {}
	for k in param_patch.keys():
		cur_p[k] = param_patch[k]
	data["ugc_params"] = cur_p
	var result := apply_ugc_state_to_uid(data.inst_uid, int(data.get("ugc_seed", -1)), cur_p)
	return result.get("data", {})


func remove_outdoor_building_by_id(target_bid: String) -> Dictionary:
	var removed_spec: Dictionary = {}
	for i in range(outdoor_buildings.size() - 1, -1, -1):
		if String(outdoor_buildings[i].get("id", "")) == target_bid:
			removed_spec = outdoor_buildings[i].duplicate(true)
			outdoor_buildings.remove_at(i)
	if selected_bldg_id == target_bid:
		selected_bldg_id = String(outdoor_buildings[0].get("id", "")) if not outdoor_buildings.is_empty() else ""
	_rebuild_all_outdoor_buildings()
	emit_signal("structure_changed")
	return removed_spec


func cycle_node_variant(inst: Node3D) -> String:
	if not inst.has_meta("record_ref"):
		return "default"
	var rec: Dictionary = inst.get_meta("record_ref")
	var data: Dictionary = rec["data"]
	var block_id: String = String(data["id"])
	var cur_var: String = String(data.get("variant", "default"))
	var vnames: Array[String] = catalog.get_variant_names(block_id)
	var idx: int = vnames.find(cur_var)
	var next_var: String = vnames[(idx + 1) % vnames.size()]
	data["variant"] = next_var

	_rebind_record_materials(rec)
	return next_var


func trigger_summerhouse_replay() -> void:
	clear_multimesh_batches(true)
	var targets: Array[Dictionary] = []
	for bid in bldg_nodes.keys():
		var bn: Node3D = bldg_nodes[bid]
		if is_instance_valid(bn):
			targets.append({"node": bn, "scale": Vector3.ONE})
			bn.scale = Vector3.ZERO
	for rec in spawned_records:
		var n: Node3D = rec["node"]
		if is_instance_valid(n):
			targets.append({"node": n, "scale": n.scale})
			n.scale = Vector3.ZERO
	var delay: float = 0.0
	for item in targets:
		var n: Node3D = item["node"]
		var sc: Vector3 = item["scale"]
		var tw: Tween = create_tween()
		tw.tween_interval(delay)
		tw.tween_property(n, "scale", sc, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		delay += 0.028
	_mm_dirty_frames = int(ceil((delay + 0.30) * 60.0))


func get_world_sockets(socket_type: String = "") -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for ri in range(spawned_records.size()):
		var rec: Dictionary = spawned_records[ri]
		var inst: Node3D = rec["node"]
		if not is_instance_valid(inst):
			continue
		var data: Dictionary = rec["data"]
		var block_id: String = String(data["id"])
		var b_meta: Dictionary = catalog.get_block(block_id)
		var socks: Array = rec.get("dynamic_sockets", b_meta.get("sockets", []))
		var xf: Transform3D = logical_transform(rec)
		var mirror_sign: float = -1.0 if bool(data.get("mirror_x", false)) else 1.0
		var base_yaw: float = float(data.get("rot_y", 0.0))
		for si in range(socks.size()):
			var s_dict: Dictionary = socks[si]
			var stype: String = String(s_dict.get("type", ""))
			if socket_type.is_empty() or stype == socket_type:
				var off: Array = s_dict.get("offset", [0.0, 0.0, 0.0])
				var world_p: Vector3 = xf * Vector3(float(off[0]), float(off[1]), float(off[2]))
				var world_yaw: float = fposmod(base_yaw + mirror_sign * float(s_dict.get("facing_deg", 0.0)), 360.0)
				if world_yaw > 180.0:
					world_yaw -= 360.0
				var inst_uid_s: String = String(data.get("inst_uid", str(ri)))
				out.append({
					"uid": "%s:%s_%d" % [inst_uid_s, stype if not stype.is_empty() else "sock", si],
					"type": stype,
					"block_id": block_id,
					"node": inst,
					"world_pos": world_p,
					"facing_deg": world_yaw,
					"portal_to": String(data.get("portal_to", ""))
				})
	return out


func find_record_by_item_id(item_id: String) -> Dictionary:
	var want := item_id.strip_edges()
	if want.is_empty():
		return {}
	for rec in spawned_records:
		var d: Dictionary = rec.get("data", {})
		if String(d.get("item_id", "")) == want:
			return rec
	return {}


func serialize_scene_dict() -> Dictionary:
	var out: Dictionary = raw_scene_header.duplicate(true)
	if is_indoor_scene and not room_spec.is_empty():
		out["room_spec"] = room_spec.duplicate(true)
	if not is_indoor_scene:
		out["biome"] = outdoor_biome
		out["weather"] = scene_weather if transient_weather_base.is_empty() else transient_weather_base
		if has_terrain_grid and not terrain_grid_spec.is_empty():
			out["terrain_grid"] = terrain_grid_spec.duplicate(true)
	if not outdoor_buildings.is_empty():
		out["buildings"] = outdoor_buildings.duplicate(true)
	if capability_bus != null and not capability_bus.asset_links.is_empty():
		out["asset_links"] = capability_bus.serialize_links()

	var out_blocks: Array = []
	for rec in spawned_records:
		var d: Dictionary = (rec["data"] as Dictionary).duplicate(true)
		if not bool(d.get("mirror_x", false)):
			d.erase("mirror_x")
		if String(d.get("variant", "default")) == "default":
			d.erase("variant")
		if String(d.get("portal_to", "")).is_empty():
			d.erase("portal_to")
		if String(d.get("attached_bldg", "")).is_empty():
			d.erase("attached_bldg")
			d.erase("attached_face")
		if d.has("ugc_params") and (d["ugc_params"] as Dictionary).is_empty():
			d.erase("ugc_params")
		if d.has("custom_remap") and (d["custom_remap"] as Dictionary).is_empty():
			d.erase("custom_remap")
		if d.has("custom_capabilities") and (d["custom_capabilities"] as Dictionary).is_empty():
			d.erase("custom_capabilities")
		if d.has("state") and (d["state"] as Dictionary).is_empty():
			d.erase("state")
		if String(d.get("item_id", "")).is_empty():
			d.erase("item_id")
		out_blocks.append(d)
	out["blocks"] = out_blocks
	# Save socket identity, not a nearest-neighbour guess at the original position.
	# Keep authored resident membership (updating in-place when replaced via replace_char_id)
	# and append dynamically spawned residents (both custom UGC OCs and extra spawned characters).
	var matched_actor_iids: Dictionary = {}
	var out_refs: Array = out.get("residents_ref", []) if out.get("residents_ref", null) is Array else []
	for ref in out_refs:
		if not ref is Dictionary:
			continue
		var file := str(ref.get("sprite", "")).get_file()
		var explicit_cid := str(ref.get("char_id", "")).strip_edges().to_lower()
		for actor in resident_actors:
			if not is_instance_valid(actor) or matched_actor_iids.has(actor.get_instance_id()):
				continue
			var authored_orig: String = String(actor.get_meta("authored_ref_char_id", actor.char_id)).to_lower()
			var was_replaced: bool = (authored_orig != actor.char_id)
			var cid_match: bool = (
				(not explicit_cid.is_empty() and (explicit_cid == actor.char_id or explicit_cid == authored_orig))
				or file.begins_with(actor.char_id + "_")
				or file.begins_with(authored_orig + "_")
			)
			if not cid_match:
				continue
			matched_actor_iids[actor.get_instance_id()] = true
			var seated := actor.is_seated_or_seating() and not actor.occupied_socket_uid.is_empty()
			if was_replaced:
				ref.char_id = actor.char_id
			if was_replaced or seated or ref.has("seat_uid") or (file.ends_with("_sit.png") and not actor.is_seated_or_seating()) or not explicit_cid.is_empty():
				var p := actor.current_anchor_pos
				if seated:
					ref.seat_uid = actor.occupied_socket_uid
					ref.sprite = actor.char_id + "_sit.png"
					if is_instance_valid(actor.occupied_seat_node):
						var info := find_nearest_seat_anchor(actor.occupied_seat_node.position, INF, false, actor, actor.occupied_seat_node, actor.occupied_socket_uid)
						p = info.get("anchor_pos", p)
				else:
					ref.erase("seat_uid")
					ref.sprite = actor.char_id + "_front.png"
					if actor.state == ValleyResidentActor.State.HOPPING_TO_STAND:
						p = actor.last_stand_pos
				ref.pos = [p.x, p.y, p.z]
			break
	for actor in resident_actors:
		if not is_instance_valid(actor) or matched_actor_iids.has(actor.get_instance_id()):
			continue
		var is_dyn: bool = bool(actor.get_meta("dynamically_spawned", false))
		var is_custom: bool = (character_registry != null and not character_registry.is_builtin(actor.char_id))
		if is_dyn or is_custom:
			var seated_u := actor.is_seated_or_seating() and not actor.occupied_socket_uid.is_empty()
			var p_u := actor.current_anchor_pos
			if seated_u and is_instance_valid(actor.occupied_seat_node):
				var info_u := find_nearest_seat_anchor(actor.occupied_seat_node.position, INF, false, actor, actor.occupied_seat_node, actor.occupied_socket_uid)
				p_u = info_u.get("anchor_pos", p_u)
			elif not seated_u and actor.state == ValleyResidentActor.State.HOPPING_TO_STAND:
				p_u = actor.last_stand_pos
			var new_ref: Dictionary = {
				"char_id": actor.char_id,
				"sprite": actor.char_id + ("_sit.png" if seated_u else "_front.png"),
				"pos": [p_u.x, p_u.y, p_u.z]
			}
			if seated_u:
				new_ref["seat_uid"] = actor.occupied_socket_uid
			out_refs.append(new_ref)
			out["residents_ref"] = out_refs
	return out


func save_current_scene_json(target_path: String = "") -> String:
	# Explicit exports only. The game saves to a world slot, never to a template.
	if target_path.is_empty() or target_path.begins_with("res://"):
		return ""
	return target_path if write_json_file(target_path, serialize_scene_dict()) else ""


static func write_json_file(path: String, payload: Dictionary) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	var content := JSON.stringify(payload, "  ", false) + "\n"
	file.store_string(content)
	file.flush()
	var ok := file.get_error() == OK and file.get_position() == content.to_utf8_buffer().size()
	file.close()
	return ok


func _is_seat_uid_occupied(uid: String, ignore_actor: ValleyResidentActor = null) -> bool:
	if uid.is_empty():
		return false
	for act in resident_actors:
		if not is_instance_valid(act) or act == ignore_actor:
			continue
		if (act.is_seated_or_seating() and act.occupied_socket_uid == uid) or act.reserved_socket_uid() == uid:
			return true
	return false


func find_nearest_seat_anchor(
	hint_pos: Vector3,
	max_dist_xz: float = 1.65,
	only_unoccupied: bool = false,
	ignore_actor: ValleyResidentActor = null,
	seat_filter: Node3D = null,
	required_socket: String = ""
) -> Dictionary:
	var best_dist_xz: float = max_dist_xz
	var best_result: Dictionary = {}

	for ri in range(spawned_records.size()):
		var rec: Dictionary = spawned_records[ri]
		var inst: Node3D = rec["node"]
		if not is_instance_valid(inst):
			continue
		if seat_filter != null and inst != seat_filter:
			continue
		var data: Dictionary = rec["data"]
		var block_id: String = String(data["id"])
		var b_meta: Dictionary = catalog.get_block(block_id)
		var socks: Array = rec.get("dynamic_sockets", b_meta.get("sockets", []))
		var seat_indices: Array[int] = []
		for si in range(socks.size()):
			var sv: Variant = socks[si]
			if sv is Dictionary and String((sv as Dictionary).get("type", "")) == "seat":
				seat_indices.append(si)
		if seat_indices.is_empty():
			continue

		var aabb_d: Dictionary = rec.get("aabb", b_meta.get("aabb", {}))
		var min_a: Array = aabb_d.get("min", [-0.6, 0.0, -0.5])
		var max_a: Array = aabb_d.get("max", [0.6, 1.5, 0.5])
		var aabb_w: float = float(max_a[0]) - float(min_a[0])
		var front_z: float = float(max_a[2])

		var inst_uid_seat: String = String(data.get("inst_uid", str(ri)))
		for si in seat_indices:
			var uid: String = "%s:seat_%d" % [inst_uid_seat, si]
			if not required_socket.is_empty() and required_socket != uid:
				continue
			if (only_unoccupied or ignore_actor == null) and _is_seat_uid_occupied(uid, ignore_actor):
				continue
			var sd: Dictionary = socks[si]
			var off: Array = sd.get("offset", [0.0, 0.72, 0.08])
			var local_anchor: Vector3 = Vector3(float(off[0]), float(off[1]), float(off[2]))
			if seat_indices.size() == 1 and aabb_w > 2.2 and not only_unoccupied and required_socket.is_empty():
				var local_hint: Vector3 = inst.to_local(hint_pos)
				local_anchor.x = clampf(local_hint.x, float(min_a[0]) + 0.55, float(max_a[0]) - 0.55)
			var world_anchor: Vector3 = inst.to_global(local_anchor)
			var dxz: float = Vector2(world_anchor.x - hint_pos.x, world_anchor.z - hint_pos.z).length()
			var dy: float = absf(world_anchor.y - hint_pos.y)
			if dxz < best_dist_xz and dy < 1.45:
				best_dist_xz = dxz
				var has_deep_arms: bool = (front_z > 0.62)
				var world_yaw: float = data.rot_y + (-1.0 if data.mirror_x else 1.0) * float(sd.get("facing_deg", 0.0))
				var yaw_rad: float = deg_to_rad(world_yaw)
				var fwd_dir: Vector3 = Vector3(sin(yaw_rad), 0.0, cos(yaw_rad))
				var stand_front: Vector3 = inst.to_global(Vector3(local_anchor.x, 0.0, front_z + 0.56))
				if stand_front.distance_squared_to(world_anchor) < 0.05:
					stand_front = Vector3(world_anchor.x, inst.position.y, world_anchor.z) + fwd_dir * 0.92
				best_result = {
					"found": true,
					"socket_uid": uid,
					"seat_node": inst,
					"block_id": block_id,
					"anchor_pos": world_anchor,
					"facing_deg": world_yaw,
					"stand_front_pos": Vector3(stand_front.x, inst.position.y, stand_front.z),
					"torso_z_bias": 0.24 if has_deep_arms else 0.16,
					"leg_z_advance": 0.88 if has_deep_arms else 0.64
				}

	return best_result


func _clamp_indoor_stand_xz(pt: Vector3) -> Vector3:
	if not is_indoor_scene or room_spec.is_empty():
		return pt
	var wing: Rect2 = RoomShellBuilder.front_wing(room_spec)
	if wing.has_area() and wing.grow(-0.28).has_point(Vector2(pt.x, pt.z)):
		return pt
	var hx: float = maxf(1.2, float(room_spec.get("width_m", 16.0)) * 0.5 - 0.34)
	var hz: float = maxf(1.2, float(room_spec.get("depth_m", 10.5)) * 0.5 - 0.34)
	return Vector3(clampf(pt.x, -hx, hx), pt.y, clampf(pt.z, -hz, hz))


func _query_stand_floor_y(space: PhysicsDirectSpaceState3D, wx: float, wz: float, ref_y: float) -> Dictionary:
	if is_indoor_scene:
		if not contains_floor_point(Vector3(wx, 0.0, wz)):
			return {"ok": false, "y": 0.0}
		return {"ok": true, "y": 0.0}
	var excluded: Array[RID] = []
	var top_y: float = ref_y + 1.4
	var bot_y: float = ref_y - 1.6
	for _i in range(5):
		var rq := PhysicsRayQueryParameters3D.create(Vector3(wx, top_y, wz), Vector3(wx, bot_y, wz), ValleyPhysicsContract.MASK_WALKABLE_GROUND)
		rq.exclude = excluded
		var hit: Dictionary = space.intersect_ray(rq)
		if hit.is_empty():
			break
		var col: Object = hit.get("collider", null)
		var hp: Vector3 = hit.get("position", Vector3(wx, ref_y, wz))
		if col is CollisionObject3D:
			excluded.append((col as CollisionObject3D).get_rid())
		if col is Node:
			var cn: Node = col as Node
			if cn.name == "RoofSurface" or bool(cn.get_meta("non_walkable_surface_host", false)):
				top_y = hp.y - 0.05
				continue
			if bool(cn.get_meta("is_water_cell", false)):
				return {"ok": false, "y": hp.y}
		if absf(hp.y - ref_y) <= 0.85:
			return {"ok": true, "y": snappedf(hp.y, 0.001)}
	if not has_terrain_grid:
		return {"ok": absf(ref_y) <= 0.95, "y": 0.0}
	return {"ok": false, "y": ref_y}


func resolve_safe_seat_stand_pos(
	seat_node: Node3D,
	anchor_pos: Vector3,
	world_yaw_deg: float,
	fallback_pos: Vector3 = Vector3.ZERO
) -> Vector3:
	var base_y: float = seat_node.position.y if is_instance_valid(seat_node) else maxf(0.0, anchor_pos.y - 0.54)
	var seat_xz := Vector3(anchor_pos.x, base_y, anchor_pos.z)
	var yaw_rad: float = deg_to_rad(world_yaw_deg)
	var fwd := Vector3(sin(yaw_rad), 0.0, cos(yaw_rad))
	var right := Vector3(cos(yaw_rad), 0.0, -sin(yaw_rad))

	var front_ext: float = 0.52
	var back_ext: float = 0.52
	var side_ext: float = 0.55
	var seat_rids: Array[RID] = []
	if is_instance_valid(seat_node):
		seat_rids = collect_node_collider_rids(seat_node)
		if seat_node.has_meta("record_ref"):
			var s_rec: Dictionary = seat_node.get_meta("record_ref")
			var aabb_d: Dictionary = s_rec.get("aabb", {})
			var mn: Array = aabb_d.get("min", [-0.55, 0.0, -0.52])
			var mx: Array = aabb_d.get("max", [0.55, 1.2, 0.52])
			front_ext = maxf(0.35, float(mx[2]))
			back_ext = maxf(0.35, -float(mn[2]))
			side_ext = minf(1.25, maxf(0.35, maxf(absf(float(mn[0])), absf(float(mx[0])))))

	var strict_candidates: Array[Vector3] = [
		seat_xz + fwd * 0.65,
		seat_xz + fwd * maxf(0.80, front_ext + 0.30),
		seat_xz + fwd * 0.48,
		seat_xz + right * 0.65,
		seat_xz + right * maxf(0.82, side_ext + 0.30),
		seat_xz - right * 0.65,
		seat_xz - right * maxf(0.82, side_ext + 0.30),
		seat_xz - fwd * 0.65,
		seat_xz - fwd * maxf(0.82, back_ext + 0.30),
		seat_xz + (fwd + right).normalized() * maxf(0.86, side_ext + 0.28),
		seat_xz + (fwd - right).normalized() * maxf(0.86, side_ext + 0.28),
		seat_xz + (-fwd + right).normalized() * maxf(0.86, side_ext + 0.28),
		seat_xz + (-fwd - right).normalized() * maxf(0.86, side_ext + 0.28)
	]
	if fallback_pos.length_squared() > 0.0001 and fallback_pos.distance_to(seat_xz) <= 2.4:
		strict_candidates.append(Vector3(fallback_pos.x, base_y, fallback_pos.z))

	if not is_inside_tree() or get_world_3d() == null:
		return _clamp_indoor_stand_xz(strict_candidates[0])

	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var cap := CylinderShape3D.new()
	cap.radius = 0.24
	cap.height = 1.28
	var sq := PhysicsShapeQueryParameters3D.new()
	sq.shape = cap
	sq.collision_mask = ValleyPhysicsContract.LAYER_WORLD_SOLID

	var fallback_candidates: Array[Vector3] = [
		seat_xz + fwd * 0.65,
		seat_xz + fwd * 0.48,
		seat_xz + right * 0.65,
		seat_xz - right * 0.65,
		seat_xz - fwd * 0.65
	]

	for pass_idx in range(2):
		var cand_list: Array[Vector3] = strict_candidates if pass_idx == 0 else fallback_candidates
		sq.exclude = ([] as Array[RID]) if pass_idx == 0 else seat_rids
		for raw_c in cand_list:
			var c_pt: Vector3 = _clamp_indoor_stand_xz(raw_c)
			if is_indoor_scene and not contains_floor_point(c_pt):
				continue
			var fl: Dictionary = _query_stand_floor_y(space, c_pt.x, c_pt.z, base_y)
			if not bool(fl.get("ok", false)):
				continue
			var fy: float = float(fl["y"])
			var foot := Vector3(c_pt.x, fy, c_pt.z)
			sq.transform = Transform3D(Basis.IDENTITY, foot + Vector3(0.0, 0.38 + 0.64, 0.0))
			if not space.intersect_shape(sq, 2).is_empty():
				continue
			var waist_ray := PhysicsRayQueryParameters3D.create(
				Vector3(seat_xz.x, maxf(base_y, fy) + 0.78, seat_xz.z),
				Vector3(foot.x, fy + 0.78, foot.z),
				ValleyPhysicsContract.LAYER_WORLD_SOLID
			)
			waist_ray.exclude = seat_rids
			if not space.intersect_ray(waist_ray).is_empty():
				continue
			return foot

	var safe_fb: Vector3 = fallback_pos if fallback_pos.length_squared() > 0.0001 else (seat_xz + fwd * 0.65)
	return _clamp_indoor_stand_xz(Vector3(safe_fb.x, base_y, safe_fb.z))


func _seat_by_id(inst: Node3D, seat_uid: String, actor: ValleyResidentActor) -> void:
	var info := find_nearest_seat_anchor(inst.position, INF, false, actor, inst, seat_uid)
	if not info.is_empty():
		actor.sit_at_socket(info, true)
		actor.last_stand_pos = resolve_safe_seat_stand_pos(inst, info.anchor_pos, float(info.get("facing_deg", 0.0)), info.stand_front_pos)


func _spawn_resident_from_ref(ref: Dictionary, world_foot_pos: Vector3, cam_pitch_deg: float, cam_yaw_deg: float) -> ValleyResidentActor:
	var reg: ValleyCharacterRegistry = character_registry if character_registry != null else ValleyCharacterRegistry.get_shared(catalog)
	var seat_uid: String = String(ref.get("seat_uid", ""))
	var sprite_s: String = String(ref.get("sprite", ""))
	var is_sitting: bool = bool(ref.get("seated", false)) or (not seat_uid.is_empty()) or ("_sit" in sprite_s.to_lower())
	var cid: String = reg.resolve_char_id_from_ref(ref)
	var seat_info: Dictionary = {}
	if is_sitting:
		seat_info = find_nearest_seat_anchor(world_foot_pos, 1.65, false, null, null, seat_uid)
		if not seat_uid.is_empty() and seat_info.is_empty():
			is_sitting = false
			world_foot_pos.y = maxf(0.0, world_foot_pos.y - 0.73)

	var rec: Dictionary = reg.get_character_record(cid, true)
	var actor: ValleyResidentActor = ValleyResidentActor.new()
	actor.name = "Resident_" + (String(rec.get("id", cid)) + ("_sit" if is_sitting else "_front"))
	residents_root.add_child(actor)
	if not rec.is_empty():
		actor.setup_resident_from_record(rec, world_foot_pos, seat_info, cam_pitch_deg, cam_yaw_deg, is_sitting)
	else:
		var fallback_tex: String = "res://assets/characters/%s" % (sprite_s if not sprite_s.is_empty() else "marina_front.png")
		actor.setup_resident(fallback_tex, world_foot_pos, seat_info, cam_pitch_deg, cam_yaw_deg, reg)
	actor.set_meta("authored_ref_char_id", actor.char_id)
	if not current_scene_path.begins_with("guest://") and not String(ref.get("equipped_prop", "")).is_empty():
		actor.equip_handheld_prop(catalog, ref.equipped_prop)
	actor.set_hud_bubble_delegate(hud_bubble_delegate)
	resident_actors.append(actor)
	actor.bubble_changed.connect(_on_bubble_changed)
	if actor.sprite_mat != null:
		resident_mats.append(actor.sprite_mat)
	emit_signal("residents_roster_changed")
	return actor


func _spawn_scale_resident(tex_path: String, world_foot_pos: Vector3, cam_pitch_deg: float, cam_yaw_deg: float, seat_uid: String = "") -> ValleyResidentActor:
	return _spawn_resident_from_ref({
		"sprite": tex_path.get_file(),
		"seat_uid": seat_uid
	}, world_foot_pos, cam_pitch_deg, cam_yaw_deg)


func ensure_resident_present(want_char_id: String, entry_foot_pos: Vector3, cam_pitch_deg: float, cam_yaw_deg: float) -> ValleyResidentActor:
	var reg: ValleyCharacterRegistry = character_registry if character_registry != null else ValleyCharacterRegistry.get_shared(catalog)
	var clean_id: String = ValleyCharacterValidator.sanitize_char_id(want_char_id)
	if clean_id.is_empty():
		clean_id = "asya"
	for act in resident_actors:
		if is_instance_valid(act) and act.char_id.to_lower() == clean_id:
			if act.is_seated_or_seating():
				var prev_s: Node3D = act.occupied_seat_node
				act.stand_up_to(entry_foot_pos, true)
				if capability_bus != null and prev_s != null:
					capability_bus.notify_seat_occupancy(self, prev_s, false, act.char_id)
			else:
				act.walk_to_world_pos(entry_foot_pos, 4.6, true)
			return act
	if reg != null and reg.has_character(clean_id):
		return _spawn_resident_from_ref({"char_id": clean_id}, entry_foot_pos, cam_pitch_deg, cam_yaw_deg)
	return _spawn_resident_from_ref({"char_id": "asya"}, entry_foot_pos, cam_pitch_deg, cam_yaw_deg)


func spawn_or_replace_resident(
	want_char_id: String,
	world_foot_pos: Vector3,
	cam_pitch_deg: float,
	cam_yaw_deg: float,
	replace_char_id: String = "",
	seat_uid: String = ""
) -> Dictionary:
	if not world_foot_pos.is_finite() or absf(world_foot_pos.x) > 72.0 or absf(world_foot_pos.z) > 72.0 or world_foot_pos.y < -8.0 or world_foot_pos.y > 24.0:
		return {"ok": false, "reason": "invalid_position", "msg": "Position out of valid world bounds"}
	var reg: ValleyCharacterRegistry = character_registry if character_registry != null else ValleyCharacterRegistry.get_shared(catalog)
	var clean_id: String = ValleyCharacterValidator.sanitize_char_id(want_char_id)
	if clean_id.is_empty() or reg == null or not reg.has_character(clean_id):
		return {"ok": false, "reason": "unknown_character", "msg": "Character not registered: " + want_char_id}
	var rec: Dictionary = reg.get_character_record(clean_id, false)

	# 1. 若指定了 replace_char_id，先校验防重名、终止进行中的旧寻路、原位热替换并同步座椅占用者 ID
	var rep_id: String = ValleyCharacterValidator.sanitize_char_id(replace_char_id)
	if not rep_id.is_empty():
		if clean_id != rep_id:
			for existing_act in resident_actors:
				if is_instance_valid(existing_act) and existing_act.char_id.to_lower() == clean_id:
					return {"ok": false, "reason": "duplicate_char_id", "msg": "Character '%s' is already present in scene" % clean_id}
		for act in resident_actors:
			if is_instance_valid(act) and act.char_id.to_lower() == rep_id:
				if act.state == ValleyResidentActor.State.WALKING:
					act.cancel_navigation("replaced")
				var was_prop: String = act.equipped_prop_id
				act.apply_character_record(rec, true)
				act.set_hud_bubble_delegate(hud_bubble_delegate)
				act.name = "Resident_" + clean_id
				emit_signal("residents_roster_changed")
				if not was_prop.is_empty():
					act.equip_handheld_prop(catalog, was_prop)
				if capability_bus != null and act.is_seated_or_seating() and is_instance_valid(act.occupied_seat_node):
					capability_bus.notify_seat_occupancy(self, act.occupied_seat_node, true, act.char_id)
				return {
					"ok": true,
					"mode": "replaced",
					"replaced_char_id": rep_id,
					"char_id": act.char_id,
					"tier": act.character_tier,
					"pos": [act.current_anchor_pos.x, act.current_anchor_pos.y, act.current_anchor_pos.z]
				}
		return {"ok": false, "reason": "replace_target_not_found", "msg": "Target resident not in scene: " + rep_id}

	# 2. 若场景内已存在同 char_id 角色，热刷新其规范并移至目标点
	for act in resident_actors:
		if is_instance_valid(act) and act.char_id.to_lower() == clean_id:
			act.apply_character_record(rec, true)
			if act.is_seated_or_seating():
				var prev_s: Node3D = act.occupied_seat_node
				act.stand_up_to(world_foot_pos, true)
				if capability_bus != null and prev_s != null:
					capability_bus.notify_seat_occupancy(self, prev_s, false, act.char_id)
			else:
				act.walk_to_world_pos(world_foot_pos, 4.6, true)
			return {
				"ok": true,
				"mode": "relocated",
				"char_id": act.char_id,
				"tier": act.character_tier,
				"pos": [act.current_anchor_pos.x, act.current_anchor_pos.y, act.current_anchor_pos.z]
			}

	# 3. 否则生成新居民实例 (落地高度自动贴合可行走地面)
	var spawn_p: Vector3 = world_foot_pos
	if seat_uid.is_empty() and is_inside_tree() and get_world_3d() != null:
		var gh: Dictionary = ValleyPhysicsContract.query_walkable_height(get_world_3d(), spawn_p.x, spawn_p.z, spawn_p.y, 1.5, 1.5, false)
		if bool(gh.get("valid", false)):
			spawn_p.y = float(gh["y"])
	var spawned: ValleyResidentActor = _spawn_resident_from_ref({
		"char_id": clean_id,
		"seat_uid": seat_uid
	}, spawn_p, cam_pitch_deg, cam_yaw_deg)
	spawned.set_meta("dynamically_spawned", true)
	if capability_bus != null and spawned.is_seated_or_seating() and spawned.occupied_seat_node != null:
		capability_bus.notify_seat_occupancy(self, spawned.occupied_seat_node, true, spawned.char_id)
	return {
		"ok": true,
		"mode": "spawned",
		"char_id": spawned.char_id,
		"tier": spawned.character_tier,
		"pos": [spawned.current_anchor_pos.x, spawned.current_anchor_pos.y, spawned.current_anchor_pos.z]
	}


func interact_with_resident(actor: ValleyResidentActor, instant: bool = false) -> String:
	if actor == null or not is_instance_valid(actor):
		return ""
	if actor.is_seated_or_seating():
		var prev_seat: Node3D = actor.occupied_seat_node
		var safe_stand: Vector3 = resolve_safe_seat_stand_pos(prev_seat, actor.current_anchor_pos, actor.seat_facing_deg, actor.last_stand_pos)
		actor.last_stand_pos = safe_stand
		actor.stand_up_to(safe_stand, instant)
		if capability_bus != null and prev_seat != null:
			capability_bus.notify_seat_occupancy(self, prev_seat, false, actor.char_id)
		return "%s 起身离开座椅" % actor.char_id
	var free_seat: Dictionary = find_nearest_seat_anchor(actor.position, 4.8, true, actor)
	if bool(free_seat.get("found", false)):
		actor.sit_at_socket(free_seat, instant)
		if capability_bus != null and actor.occupied_seat_node != null:
			capability_bus.notify_seat_occupancy(self, actor.occupied_seat_node, true, actor.char_id)
		return "%s 落座于 %s" % [actor.char_id, String(free_seat.get("block_id", "seat"))]
	actor.trigger_greet_hop()
	return "%s 打招呼轻跳" % actor.char_id


func toggle_nearby_residents_seating(instant: bool = false) -> int:
	var changed: int = 0
	for act in resident_actors:
		if not is_instance_valid(act):
			continue
		if act.is_seated_or_seating():
			var prev_s: Node3D = act.occupied_seat_node
			var safe_stand_t: Vector3 = resolve_safe_seat_stand_pos(prev_s, act.current_anchor_pos, act.seat_facing_deg, act.last_stand_pos)
			act.last_stand_pos = safe_stand_t
			act.stand_up_to(safe_stand_t, instant)
			if capability_bus != null and prev_s != null:
				capability_bus.notify_seat_occupancy(self, prev_s, false, act.char_id)
			changed += 1
		else:
			var free_seat: Dictionary = find_nearest_seat_anchor(actor_pos_safe(act), 4.8, true, act)
			if bool(free_seat.get("found", false)):
				act.sit_at_socket(free_seat, instant)
				if capability_bus != null and act.occupied_seat_node != null:
					capability_bus.notify_seat_occupancy(self, act.occupied_seat_node, true, act.char_id)
				changed += 1
	return changed


static func actor_occupied_seat_node(act: ValleyResidentActor) -> Node3D:
	return act.occupied_seat_node if is_instance_valid(act) else null


static func actor_pos_safe(act: ValleyResidentActor) -> Vector3:
	return act.position if is_instance_valid(act) else Vector3.ZERO


func set_hud_bubble_delegate(enabled: bool) -> void:
	hud_bubble_delegate = enabled
	for act in resident_actors:
		if is_instance_valid(act):
			act.set_hud_bubble_delegate(enabled)


func set_residents_bubbles_suppressed(suppressed: bool) -> void:
	for act in resident_actors:
		if is_instance_valid(act) and act.bubble_mi != null:
			act.bubble_mi.visible = (not suppressed) and (not act.active_bubble_info.is_empty())
			act.refresh_bubble_delegate_opacity()


func set_all_residents_blink_preview(enabled: bool) -> void:
	for act in resident_actors:
		if is_instance_valid(act):
			act.set_force_blink_preview(enabled)


func sync_residents_to_camera(cam_pitch_deg: float, cam_yaw_deg: float) -> void:
	for act in resident_actors:
		if is_instance_valid(act):
			act.sync_to_camera(cam_pitch_deg, cam_yaw_deg)


func sync_cell_elevation_to_contents(min_x: float, max_x: float, min_z: float, max_z: float, old_y: float, new_y: float) -> void:
	var dy: float = new_y - old_y
	if absf(dy) < 0.001:
		return
	var is_outer_x: bool = false
	var is_outer_z: bool = false
	if has_terrain_grid and not terrain_grid_spec.is_empty():
		var g_cols: int = maxi(4, int(terrain_grid_spec.get("cols", 18)))
		var g_rows: int = maxi(4, int(terrain_grid_spec.get("rows", 12)))
		var g_cs: float = maxf(1.0, float(terrain_grid_spec.get("cell_size_m", 2.0)))
		var orig_v: Variant = terrain_grid_spec.get("origin", [])
		var g_ox: float = float((orig_v as Array)[0]) if (orig_v is Array and (orig_v as Array).size() >= 2) else float(terrain_grid_spec.get("origin_x", -float(g_cols) * g_cs * 0.5))
		var g_oz: float = float((orig_v as Array)[1]) if (orig_v is Array and (orig_v as Array).size() >= 2) else float(terrain_grid_spec.get("origin_z", -float(g_rows) * g_cs * 0.5))
		is_outer_x = absf(max_x - (g_ox + float(g_cols) * g_cs)) < 0.01
		is_outer_z = absf(max_z - (g_oz + float(g_rows) * g_cs)) < 0.01

	var known_bldg_ids: Dictionary = {}
	var shifted_bldg_ids: Dictionary = {}
	for b_spec in outdoor_buildings:
		var bid_s: String = String(b_spec.get("id", ""))
		if not bid_s.is_empty():
			known_bldg_ids[bid_s] = true
		var bp: Array = b_spec.get("pos", [0.0, 0.0, 0.0])
		var bx: float = float(bp[0])
		var bz: float = float(bp[2])
		var bx_in: bool = (bx >= min_x) and (bx <= max_x if is_outer_x else bx < max_x)
		var bz_in: bool = (bz >= min_z) and (bz <= max_z if is_outer_z else bz < max_z)
		if bx_in and bz_in:
			bp[1] = snappedf(float(bp[1]) + dy, 0.01)
			if not bid_s.is_empty():
				shifted_bldg_ids[bid_s] = true
	if not shifted_bldg_ids.is_empty():
		_rebuild_all_outdoor_buildings()

	var moved_any: bool = false
	for rec in spawned_records:
		var d: Dictionary = rec["data"]
		if d.has("surface_binding"):
			continue
		var inst: Node3D = rec["node"]
		if is_instance_valid(inst):
			var px: float = inst.position.x
			var pz: float = inst.position.z
			var px_in: bool = (px >= min_x) and (px <= max_x if is_outer_x else px < max_x)
			var pz_in: bool = (pz >= min_z) and (pz <= max_z if is_outer_z else pz < max_z)
			var in_cell: bool = px_in and pz_in
			var att_b: String = String(d.get("attached_bldg", ""))
			var should_shift: bool = false
			if not att_b.is_empty() and known_bldg_ids.has(att_b):
				should_shift = shifted_bldg_ids.has(att_b)
			else:
				should_shift = in_cell
			if should_shift:
				checkout_record_from_batch(rec)
				inst.position.y += dy
				for sb in _iter_catalog_bodies(inst):
					sb.force_update_transform()
				d["pos"] = [snappedf(inst.position.x, 0.001), snappedf(inst.position.y, 0.001), snappedf(inst.position.z, 0.001)]
				_sync_record_lights_world_pos(rec)
				_sync_surface_children(rec, false)
				for act in resident_actors:
					if is_instance_valid(act) and act.is_seated_or_seating() and act.occupied_seat_node == inst:
						_seat_by_id(inst, act.occupied_socket_uid, act)
				moved_any = true
	if moved_any:
		rebuild_multimesh_batches()
	if moved_any or not shifted_bldg_ids.is_empty():
		emit_signal("structure_changed")


const SOLID_RAIN_CANOPY_BLOCKS: Array[String] = [
	"porch_awning_2m",
	"awning_striped_cafe_3m",
	"ugc_market_stall",
	"outdoor_cafe_bistro_set",
	"bldg_stone_well_canopy",
	"greenhouse_roof_3m",
	"roof_gable_terracotta_4m",
	"roof_shed_slate_3m"
]


func is_world_point_rain_sheltered(world_p: Vector3, pad_m: float = 0.0) -> bool:
	## r26 · 判定户外坐标是否处于参数化建筑挑檐 (0.58m) 或实体雨篷/市集摊棚/遮阳伞正下方 (镂空紫藤花廊不挡雨)
	if is_indoor_scene:
		return true
	var pt_xz := Vector2(world_p.x, world_p.z)
	for b_spec in outdoor_buildings:
		var bp: Array = b_spec.get("pos", [0.0, 0.0, 0.0])
		var hw: float = float(b_spec.get("width_m", 4.0)) * 0.5 + 0.58 + pad_m
		var hd: float = float(b_spec.get("depth_m", 3.0)) * 0.5 + 0.58 + pad_m
		if hw <= 0.05 or hd <= 0.05:
			continue
		var axis := Vector2.RIGHT.rotated(-deg_to_rad(float(b_spec.get("rot_y", 0.0))))
		var d := pt_xz - Vector2(float(bp[0]), float(bp[2]))
		var lx_b: float = axis.dot(d)
		var lz_b: float = axis.orthogonal().dot(d)
		if absf(lx_b) < hw and absf(lz_b) < hd:
			return true
		var w_lay: Dictionary = OutdoorBuildingBuilder.compute_wing_layout(b_spec)
		if bool(w_lay.get("active", false)):
			var whw: float = float(w_lay["width_m"]) * 0.5 + 0.54 + pad_m
			var whd: float = float(w_lay["depth_m"]) * 0.5 + 0.54 + pad_m
			if absf(lx_b - float(w_lay["cx"])) < whw and absf(lz_b - float(w_lay["cz"])) < whd:
				return true

	for rec in spawned_records:
		var d_rec: Dictionary = rec.get("data", {})
		var bid: String = String(d_rec.get("id", ""))
		if not (bid in SOLID_RAIN_CANOPY_BLOCKS):
			continue
		var inst: Node3D = rec.get("node", null)
		if not is_instance_valid(inst):
			continue
		var aabb_d: Dictionary = rec.get("aabb", {})
		var min_a: Array = aabb_d.get("min", [-1.0, 0.0, -1.0])
		var max_a: Array = aabb_d.get("max", [1.0, 3.0, 1.0])
		var lp: Vector3 = inst.to_local(world_p)
		if lp.y + 1.35 > float(max_a[1]):
			continue
		if lp.x >= float(min_a[0]) - pad_m and lp.x <= float(max_a[0]) + pad_m and lp.z >= float(min_a[2]) - pad_m and lp.z <= float(max_a[2]) + pad_m:
			return true
	return false
