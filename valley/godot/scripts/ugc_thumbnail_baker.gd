extends Node
class_name UgcThumbnailBaker
## Mai Valley v3 (r20) · 离屏实时烘焙与持久化缓存的 32x32 等轴像素缩略图烘焙引擎
## 核心特性:
##   1. 独立离屏 World3D 正交摄影棚 (pitch=-30°, yaw=32°, 恒定晴昼 39x5 调色板三面阶梯受光，不受主场景夜晚/天气/X-Ray 干扰)
##   2. 单帧 16x10 (512x320) 正交网格图集批处理烘焙: 冷启动仅需 1-2 帧即可烘焙全部 145+ 件 .glb 积木、程序化 UGC 蓝图与复合印章
##   3. 自动逐像素二值化去半透明毛边 + 4 邻域 1px #422A2D 暖棕手绘像素描边 (严格保底 pure_black_px == 0)
##   4. 持久化 PNG 磁盘缓存 (user://thumb_cache_r20/) + 运行时新注册 UGC 蓝图 / 框选印章即时增量单格烘焙

signal thumbnails_ready(stats: Dictionary)

const CACHE_DIR: String = "user://thumb_cache_r20"
const TILE_PX: int = 32
const ATLAS_COLS: int = 16
const ATLAS_ROWS: int = 10
const CELL_SPAN_M: float = 4.0
const FIT_HALF_M: float = 1.44
const OUTLINE_INK: Color = Color("#422A2D")

var catalog: ValleyCatalog
var icon_textures: Dictionary = {}
var is_baking: bool = false
var is_ready: bool = false
var baked_this_session: int = 0
var loaded_from_cache: int = 0
var last_bake_ms: int = 0

var _vp: SubViewport
var _stage_root: Node3D
var _cam: Camera3D
var _cam_basis: Basis
var _studio_mats: Dictionary = {}
var _fallback_tex: ImageTexture


func setup(p_catalog: ValleyCatalog) -> void:
	catalog = p_catalog
	_cam_basis = Basis.from_euler(Vector3(deg_to_rad(-30.0), deg_to_rad(32.0), 0.0))
	_build_fallback_placeholder()
	_build_offscreen_studio()


func _build_fallback_placeholder() -> void:
	var img: Image = Image.create(TILE_PX, TILE_PX, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in range(9, 23):
		for x in range(9, 23):
			var on_edge: bool = (x == 9 or x == 22 or y == 9 or y == 22)
			img.set_pixel(x, y, OUTLINE_INK if on_edge else Color("#D9CAB4"))
	_fallback_tex = ImageTexture.create_from_image(img)


func _build_offscreen_studio() -> void:
	_vp = SubViewport.new()
	_vp.name = "ThumbBakerViewport"
	_vp.own_world_3d = true
	_vp.transparent_bg = true
	_vp.size = Vector2i(ATLAS_COLS * TILE_PX, ATLAS_ROWS * TILE_PX)
	_vp.msaa_3d = Viewport.MSAA_DISABLED
	_vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	_vp.use_taa = false
	_vp.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_vp)

	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.0, 0.0, 0.0, 0.0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#8692A6")
	env.ambient_light_energy = 0.64
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.glow_enabled = false

	var we: WorldEnvironment = WorldEnvironment.new()
	we.environment = env
	_vp.add_child(we)

	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42.0, -26.0, 0.0)
	sun.light_color = Color("#FFF7EC")
	sun.light_energy = 1.06
	sun.shadow_enabled = false
	_vp.add_child(sun)

	_cam = Camera3D.new()
	_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	_cam.size = float(ATLAS_ROWS) * CELL_SPAN_M
	_cam.near = 0.5
	_cam.far = 160.0
	_cam.global_transform = Transform3D(_cam_basis, _cam_basis.z * 58.0)
	_vp.add_child(_cam)

	_stage_root = Node3D.new()
	_stage_root.name = "ThumbStageRoot"
	_vp.add_child(_stage_root)


func get_icon_texture(item_key: String) -> Texture2D:
	if icon_textures.has(item_key):
		return icon_textures[item_key]
	return _fallback_tex


func get_stats() -> Dictionary:
	return {
		"ready": is_ready,
		"total_icons": icon_textures.size(),
		"baked_this_session": baked_this_session,
		"loaded_from_cache": loaded_from_cache,
		"tile_px": TILE_PX,
		"cache_dir": CACHE_DIR,
		"last_bake_ms": last_bake_ms
	}


static func make_prefab_key(prefab_id: String) -> String:
	return "prefab:" + prefab_id


static func _cache_filename_for_key(item_key: String) -> String:
	var safe: String = item_key.replace(":", "__").replace("/", "_").replace(" ", "_")
	return "%s/%s.png" % [CACHE_DIR, safe]


func collect_all_catalog_keys() -> Array[String]:
	var keys: Array[String] = []
	if catalog == null:
		return keys
	var b_ids: Array = catalog.blocks.keys()
	b_ids.sort()
	for bid_v in b_ids:
		var bid: String = String(bid_v)
		var b_meta: Dictionary = catalog.get_block(bid)
		if bool(b_meta.get("hidden_in_drawer", false)):
			continue
		keys.append(bid)
	if catalog.prefab_mgr != null:
		for pid in catalog.prefab_mgr.prefab_order:
			keys.append(make_prefab_key(String(pid)))
	return keys


func ensure_all_baked_async(force_rebake: bool = false) -> Dictionary:
	if catalog == null or is_baking:
		return get_stats()
	is_baking = true
	var t0: int = Time.get_ticks_msec()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CACHE_DIR))

	var all_keys: Array[String] = collect_all_catalog_keys()
	var missing_keys: Array[String] = []

	for k in all_keys:
		if not force_rebake and icon_textures.has(k):
			continue
		var cache_p: String = _cache_filename_for_key(k)
		if not force_rebake and FileAccess.file_exists(cache_p):
			var cached_img: Image = Image.load_from_file(ProjectSettings.globalize_path(cache_p))
			if cached_img != null and not cached_img.is_empty() and cached_img.get_width() == TILE_PX and cached_img.get_height() == TILE_PX:
				icon_textures[k] = ImageTexture.create_from_image(cached_img)
				loaded_from_cache += 1
				continue
		missing_keys.append(k)

	if not missing_keys.is_empty():
		var batch_cap: int = ATLAS_COLS * ATLAS_ROWS
		var offset: int = 0
		while offset < missing_keys.size():
			var slice_end: int = mini(offset + batch_cap, missing_keys.size())
			var chunk: Array[String] = []
			for i in range(offset, slice_end):
				chunk.append(missing_keys[i])
			await _bake_atlas_chunk(chunk)
			offset = slice_end

	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	last_bake_ms = Time.get_ticks_msec() - t0
	is_baking = false
	is_ready = true
	var st: Dictionary = get_stats()
	emit_signal("thumbnails_ready", st)
	return st


func queue_bake_items(raw_keys: Array) -> void:
	if raw_keys.is_empty():
		return
	call_deferred("bake_items_batch_async", raw_keys.duplicate())


func bake_items_batch_async(raw_keys: Array) -> Dictionary:
	if catalog == null or raw_keys.is_empty():
		return get_stats()
	while is_baking:
		await get_tree().process_frame
	is_baking = true
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CACHE_DIR))
	var chunk: Array[String] = []
	for kv in raw_keys:
		var ks: String = String(kv)
		if not ks.is_empty():
			chunk.append(ks)
	if not chunk.is_empty():
		await _bake_atlas_chunk(chunk)
	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	is_baking = false
	var st: Dictionary = get_stats()
	emit_signal("thumbnails_ready", st)
	return st


func bake_single_item_async(item_key: String) -> Texture2D:
	if catalog == null:
		return _fallback_tex
	while is_baking:
		await get_tree().process_frame
	is_baking = true
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CACHE_DIR))
	var chunk: Array[String] = [item_key]
	await _bake_atlas_chunk(chunk)
	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	is_baking = false
	emit_signal("thumbnails_ready", get_stats())
	return get_icon_texture(item_key)


func _bake_atlas_chunk(chunk_keys: Array[String]) -> void:
	for c in _stage_root.get_children():
		c.free()

	var rows_needed: int = maxi(1, int(ceil(float(chunk_keys.size()) / float(ATLAS_COLS))))
	var cols_used: int = mini(ATLAS_COLS, maxi(1, chunk_keys.size())) if rows_needed == 1 else ATLAS_COLS
	_vp.size = Vector2i(cols_used * TILE_PX, rows_needed * TILE_PX)
	_cam.size = float(rows_needed) * CELL_SPAN_M
	_cam.global_transform = Transform3D(_cam_basis, _cam_basis.z * 58.0)

	for idx in range(chunk_keys.size()):
		var key: String = chunk_keys[idx]
		var col: int = idx % cols_used
		var row: int = int(idx / cols_used)

		var cam_x: float = (float(col) - (float(cols_used) - 1.0) * 0.5) * CELL_SPAN_M
		var cam_y: float = ((float(rows_needed) - 1.0) * 0.5 - float(row)) * CELL_SPAN_M
		var tile_anchor: Vector3 = _cam_basis.x * cam_x + _cam_basis.y * cam_y

		var model_node: Node3D = _instantiate_studio_subject(key)
		if model_node == null:
			continue
		var aabb: AABB = _compute_visual_aabb(model_node)
		var center_local: Vector3 = aabb.position + aabb.size * 0.5
		var half_ext: Vector2 = _project_aabb_half_extents(aabb, center_local)
		var max_half: float = maxf(maxf(half_ext.x, half_ext.y), 0.14)
		var fit_scale: float = FIT_HALF_M / max_half

		var slot_holder: Node3D = Node3D.new()
		slot_holder.position = tile_anchor
		slot_holder.scale = Vector3.ONE * fit_scale
		model_node.position = -center_local
		slot_holder.add_child(model_node)
		_stage_root.add_child(slot_holder)

	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw

	var atlas_img: Image = _vp.get_texture().get_image()
	if atlas_img != null and not atlas_img.is_empty():
		for idx in range(chunk_keys.size()):
			var key: String = chunk_keys[idx]
			var col: int = idx % cols_used
			var row: int = int(idx / cols_used)
			var raw_tile: Image = atlas_img.get_region(Rect2i(col * TILE_PX, row * TILE_PX, TILE_PX, TILE_PX))
			var final_tile: Image = _finalize_32x32_icon(raw_tile)
			final_tile.save_png(_cache_filename_for_key(key))
			icon_textures[key] = ImageTexture.create_from_image(final_tile)
			baked_this_session += 1

	for c in _stage_root.get_children():
		c.free()


func _instantiate_studio_subject(item_key: String) -> Node3D:
	if item_key.begins_with("prefab:"):
		var pid: String = item_key.substr("prefab:".length())
		if catalog.prefab_mgr == null or not catalog.prefab_mgr.has_prefab(pid):
			return null
		var pf_node: Node3D = catalog.prefab_mgr.build_prefab_ghost_node(catalog, pid)
		if pf_node != null:
			_rebind_existing_materials_to_studio(pf_node)
		return pf_node

	if not catalog.has_block(item_key):
		return null
	var b_meta: Dictionary = catalog.get_block(item_key)
	var glass_mode: String = String(b_meta.get("glass_mode", "warm"))
	var remap_d: Dictionary = catalog.resolve_effective_remap(item_key, "default", {})
	var inst: Node3D = null

	if catalog.is_ugc_procedural(item_key):
		var def_seed: int = int(b_meta.get("default_seed", 101))
		var pkg: Dictionary = UgcProceduralAssetBuilder.instantiate_ugc_node(catalog, b_meta, def_seed, {}, remap_d, false)
		inst = pkg.get("node", null)
		if inst != null:
			_rebind_existing_materials_to_studio(inst)
	else:
		var packed: PackedScene = load("res://assets/blocks/%s.glb" % item_key)
		if packed != null:
			inst = packed.instantiate()
			_bind_glb_studio_materials(inst, glass_mode, remap_d)
	return inst


func _get_studio_material(slot_kind: String, glass_mode: String, remap_src: Vector4, remap_dst: Vector4) -> ShaderMaterial:
	var sig: String = "%s|%s|%s|%s" % [slot_kind, glass_mode, str(remap_src), str(remap_dst)]
	if _studio_mats.has(sig):
		return _studio_mats[sig]
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = catalog.toon_shader
	mat.set_shader_parameter("palette_tex", catalog.palette_tex)
	mat.set_shader_parameter("wind_sway", false)
	mat.set_shader_parameter("ghost_mix", 0.0)
	mat.set_shader_parameter("xray_active", false)
	mat.set_shader_parameter("xray_front_cutaway", false)
	mat.set_shader_parameter("shadow_floor", 0.54)
	mat.set_shader_parameter("time_of_day_shade_bias", -0.04)
	mat.set_shader_parameter("night_tint", Color(1.0, 1.0, 1.0))
	mat.set_shader_parameter("emissive_strength", 0.28 if slot_kind == "glass" else 0.0)
	mat.set_shader_parameter("remap_src", remap_src)
	mat.set_shader_parameter("remap_dst", remap_dst)
	_studio_mats[sig] = mat
	return mat


func _bind_glb_studio_materials(node: Node, glass_mode: String, remap_dict: Dictionary) -> void:
	var vecs: Array[Vector4] = catalog._build_remap_vectors(remap_dict)
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi.mesh != null:
			for s_idx in range(mi.mesh.get_surface_count()):
				var orig_mat: Material = mi.mesh.surface_get_material(s_idx)
				var m_name: String = orig_mat.resource_name if orig_mat != null else ""
				var slot_k: String = "glass" if ("glass" in m_name) else ("foliage" if ("foliage" in m_name) else "palette")
				mi.set_surface_override_material(s_idx, _get_studio_material(slot_k, glass_mode, vecs[0], vecs[1]))
	for c in node.get_children():
		_bind_glb_studio_materials(c, glass_mode, remap_dict)


func _rebind_existing_materials_to_studio(node: Node) -> void:
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi.material_override is ShaderMaterial:
			var sm0: ShaderMaterial = mi.material_override as ShaderMaterial
			var rs0: Variant = sm0.get_shader_parameter("remap_src")
			var rd0: Variant = sm0.get_shader_parameter("remap_dst")
			var em0: float = float(sm0.get_shader_parameter("emissive_strength")) if sm0.get_shader_parameter("emissive_strength") != null else 0.0
			var v_s0: Vector4 = rs0 if rs0 is Vector4 else Vector4(-1, -1, -1, -1)
			var v_d0: Vector4 = rd0 if rd0 is Vector4 else Vector4(-1, -1, -1, -1)
			mi.material_override = _get_studio_material("glass" if em0 > 0.1 else "palette", "warm", v_s0, v_d0)
		elif mi.mesh != null:
			for s_idx in range(mi.mesh.get_surface_count()):
				var cur_m: Material = mi.get_surface_override_material(s_idx)
				if cur_m == null:
					cur_m = mi.mesh.surface_get_material(s_idx)
				var v_s: Vector4 = Vector4(-1, -1, -1, -1)
				var v_d: Vector4 = Vector4(-1, -1, -1, -1)
				var slot_k: String = "palette"
				if cur_m is ShaderMaterial:
					var sm: ShaderMaterial = cur_m as ShaderMaterial
					var rs: Variant = sm.get_shader_parameter("remap_src")
					var rd: Variant = sm.get_shader_parameter("remap_dst")
					if rs is Vector4:
						v_s = rs
					if rd is Vector4:
						v_d = rd
					var em_v: Variant = sm.get_shader_parameter("emissive_strength")
					if em_v != null and float(em_v) > 0.1:
						slot_k = "glass"
				mi.set_surface_override_material(s_idx, _get_studio_material(slot_k, "warm", v_s, v_d))
	for c in node.get_children():
		_rebind_existing_materials_to_studio(c)


func _compute_visual_aabb(root: Node3D) -> AABB:
	var state: Dictionary = {"has": false, "min": Vector3.ZERO, "max": Vector3.ZERO}
	_accumulate_mesh_aabb(root, Transform3D.IDENTITY, state)
	if not bool(state["has"]):
		return AABB(Vector3(-0.45, 0.0, -0.45), Vector3(0.9, 0.9, 0.9))
	var mn: Vector3 = state["min"]
	var mx: Vector3 = state["max"]
	return AABB(mn, Vector3(maxf(mx.x - mn.x, 0.06), maxf(mx.y - mn.y, 0.06), maxf(mx.z - mn.z, 0.06)))


static func _accumulate_mesh_aabb(node: Node, parent_xf: Transform3D, state: Dictionary) -> void:
	var cur_xf: Transform3D = parent_xf
	if node is Node3D:
		cur_xf = parent_xf * (node as Node3D).transform
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi.mesh != null and mi.visible:
			var b: AABB = mi.mesh.get_aabb()
			for ix in range(2):
				for iy in range(2):
					for iz in range(2):
						var corner: Vector3 = b.position + Vector3(
							b.size.x * float(ix),
							b.size.y * float(iy),
							b.size.z * float(iz)
						)
						var wp: Vector3 = cur_xf * corner
						if not bool(state["has"]):
							state["has"] = true
							state["min"] = wp
							state["max"] = wp
						else:
							var mn0: Vector3 = state["min"]
							var mx0: Vector3 = state["max"]
							state["min"] = Vector3(minf(mn0.x, wp.x), minf(mn0.y, wp.y), minf(mn0.z, wp.z))
							state["max"] = Vector3(maxf(mx0.x, wp.x), maxf(mx0.y, wp.y), maxf(mx0.z, wp.z))
	for c in node.get_children():
		_accumulate_mesh_aabb(c, cur_xf, state)


func _project_aabb_half_extents(aabb: AABB, center_local: Vector3) -> Vector2:
	var hx: float = 0.08
	var hy: float = 0.08
	for ix in range(2):
		for iy in range(2):
			for iz in range(2):
				var corner: Vector3 = aabb.position + Vector3(
					aabb.size.x * float(ix),
					aabb.size.y * float(iy),
					aabb.size.z * float(iz)
				) - center_local
				hx = maxf(hx, absf(corner.dot(_cam_basis.x)))
				hy = maxf(hy, absf(corner.dot(_cam_basis.y)))
	return Vector2(hx, hy)


static func _finalize_32x32_icon(raw_tile: Image) -> Image:
	var out: Image = Image.create(TILE_PX, TILE_PX, false, Image.FORMAT_RGBA8)
	var solid: PackedByteArray = PackedByteArray()
	solid.resize(TILE_PX * TILE_PX)

	for y in range(TILE_PX):
		for x in range(TILE_PX):
			# 保留最外圈 1px 给 #422A2D 像素描边，防止贴边截断
			if x == 0 or x == TILE_PX - 1 or y == 0 or y == TILE_PX - 1:
				solid[y * TILE_PX + x] = 0
			else:
				solid[y * TILE_PX + x] = 1 if raw_tile.get_pixel(x, y).a >= 0.42 else 0

	for y in range(TILE_PX):
		for x in range(TILE_PX):
			var idx: int = y * TILE_PX + x
			if solid[idx] == 1:
				var c: Color = raw_tile.get_pixel(x, y)
				out.set_pixel(x, y, Color(
					maxf(c.r, 0.045),
					maxf(c.g, 0.035),
					maxf(c.b, 0.032),
					1.0
				))
			else:
				var has_solid_nb: bool = (
					(x > 0 and solid[idx - 1] == 1)
					or (x + 1 < TILE_PX and solid[idx + 1] == 1)
					or (y > 0 and solid[idx - TILE_PX] == 1)
					or (y + 1 < TILE_PX and solid[idx + TILE_PX] == 1)
				)
				if has_solid_nb:
					out.set_pixel(x, y, OUTLINE_INK)
				else:
					out.set_pixel(x, y, Color(0.0, 0.0, 0.0, 0.0))
	return out
