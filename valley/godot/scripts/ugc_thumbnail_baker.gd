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

const GAMEPLAY_MODEL_ALIASES: Dictionary = {
	"fishing_rod": ["prop_fishing_rod", "default"],
	"fish_creel": ["prop_fish_creel", "default"],
	"watering_can": ["prop_watering_can", "default"],
	"camp_tent": ["prop_camp_tent", "default"],
	"campfire": ["prop_campfire_warm", "default"],
	"roasted_apple": ["prop_dish_apple_tart", "default"],
	"seed_tomato": ["prop_seed_packet", "tomato"],
	"seed_strawberry": ["prop_seed_packet", "strawberry"],
	"seed_carrot": ["prop_seed_packet", "carrot"],
	"seed_daisy": ["prop_seed_packet", "daisy"],
	"seed_tulip": ["prop_seed_packet", "tulip"],
	"seasonal_spring_seed_tulip": ["prop_seed_packet", "tulip"],
	"seed_herb_mint": ["prop_seed_packet", "herb_mint"],
	"seasonal_summer_seed_mint": ["prop_seed_packet", "herb_mint"],
	"seed_apple": ["prop_seed_packet", "apple"],
	"seed_radish": ["prop_seed_packet", "radish"],
	"seed_lavender": ["prop_seed_packet", "lavender"],
	"tea_leaves_starter": ["prop_tea_tin", "default"],
	"wheat_flour_starter": ["prop_flour_sack", "default"],
	"serving_tray_wood": ["prop_serving_tray", "default"],
	"picnic_basket": ["prop_picnic_basket", "default"],
	"apple": ["prop_fruit_apple", "default"],
	"tomato": ["prop_fruit_tomato", "default"],
	"strawberry": ["prop_fruit_strawberry", "default"],
	"herb_mint": ["prop_herb_mint", "default"],
	"carrot": ["prop_crop_carrot", "default"],
	"radish": ["prop_crop_radish", "default"],
	"daisy": ["prop_flower_daisy", "default"],
	"lavender": ["prop_flower_lavender", "default"],
	"tulip": ["prop_flower_tulip", "default"],
	"apple_tart": ["prop_dish_apple_tart", "default"],
	"herb_tea": ["prop_dish_herb_tea", "default"],
	"baked_carp": ["prop_dish_baked_carp", "default"],
	"strawberry_toast": ["prop_dish_strawberry_toast", "default"],
	"carrot_soup": ["prop_dish_carrot_soup", "default"],
	"wildflower_salad": ["prop_dish_wildflower_salad", "default"],
	"island_harvest_stew": ["prop_dish_harvest_stew", "default"],
}

const FISH_SPECIES_IDS: PackedStringArray = [
	"sunny_crucian",
	"moonlight_bass",
	"goldspot_carp",
	"mossrock_catfish",
	"mist_salmon",
	"sakura_ayu",
	"jade_medaka",
	"silverline_pike",
	"amber_koi",
	"startail_betta",
	"frost_char",
	"honey_loach",
]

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
var _studio_proto_mat: ShaderMaterial
var _fallback_tex: ImageTexture


func setup(p_catalog: ValleyCatalog) -> void:
	catalog = p_catalog
	_studio_mats.clear()
	_studio_proto_mat = ShaderMaterial.new()
	var base_sh: Shader = catalog.toon_opaque_shader if (catalog != null and catalog.toon_opaque_shader != null) else (catalog.toon_shader if (catalog != null and catalog.toon_shader != null) else (load("res://shaders/toon_palette_opaque.gdshader") as Shader))
	_studio_proto_mat.shader = base_sh
	if catalog != null and catalog.palette_tex != null:
		_studio_proto_mat.set_shader_parameter("palette_tex", catalog.palette_tex)
	_studio_proto_mat.set_shader_parameter("wind_sway", false)
	_studio_proto_mat.set_shader_parameter("wind_amp", 0.0)
	_studio_proto_mat.set_shader_parameter("ghost_mix", 0.0)
	_studio_proto_mat.set_shader_parameter("indoor_gi_active", false)
	_studio_proto_mat.set_shader_parameter("indoor_win_count", 0)
	_studio_proto_mat.set_shader_parameter("xray_active", false)
	_studio_proto_mat.set_shader_parameter("xray_front_cutaway", false)
	_studio_proto_mat.set_shader_parameter("shadow_floor", 0.54)
	_studio_proto_mat.set_shader_parameter("time_of_day_shade_bias", -0.04)
	_studio_proto_mat.set_shader_parameter("night_tint", Color(1.0, 1.0, 1.0))
	_studio_proto_mat.set_shader_parameter("emissive_strength", 0.0)
	_studio_proto_mat.set_shader_parameter("remap_src", Vector4(-1.0, -1.0, -1.0, -1.0))
	_studio_proto_mat.set_shader_parameter("remap_dst", Vector4(-1.0, -1.0, -1.0, -1.0))
	_cam_basis = Basis.from_euler(Vector3(deg_to_rad(-30.0), deg_to_rad(32.0), 0.0))
	_build_fallback_placeholder()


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


static func make_item_variant_key(block_id: String, variant: String = "default") -> String:
	var clean_bid := block_id.strip_edges()
	var clean_var := variant.strip_edges()
	if clean_var.is_empty() or clean_var == "default":
		return clean_bid
	return "%s@%s" % [clean_bid, clean_var]


static func resolve_gameplay_visual_pair(block_id: String, variant: String = "default", item: Dictionary = {}) -> PackedStringArray:
	var clean_bid := block_id.strip_edges()
	var clean_var := variant.strip_edges()
	if clean_var.is_empty():
		clean_var = "default"
	if not item.is_empty():
		var def_id := String(item.get("definition_id", "")).strip_edges().to_lower()
		var kind_s := String(item.get("kind", "")).strip_edges().to_lower()
		var st_d: Dictionary = item.get("state", {}) if item.get("state", null) is Dictionary else {}
		if not def_id.is_empty():
			if GAMEPLAY_MODEL_ALIASES.has(def_id):
				var al: Array = GAMEPLAY_MODEL_ALIASES[def_id]
				return PackedStringArray([String(al[0]), String(al[1])])
			if def_id.begins_with("fish_"):
				var fvar := String(st_d.get("pattern_variant", st_d.get("variant", "default"))).strip_edges().to_lower()
				if fvar.is_empty() or fvar == "normal":
					fvar = "default"
				return PackedStringArray([def_id, fvar])
		if kind_s == "fish":
			var sid_f := String(st_d.get("species_id", "")).strip_edges().to_lower()
			if not sid_f.is_empty():
				var fvar2 := String(st_d.get("pattern_variant", "default")).strip_edges().to_lower()
				if fvar2.is_empty() or fvar2 == "normal":
					fvar2 = "default"
				return PackedStringArray(["fish_" + sid_f, fvar2])
		var rec_id := String(st_d.get("recipe_id", item.get("recipe_id", ""))).strip_edges().to_lower()
		if not rec_id.is_empty() and GAMEPLAY_MODEL_ALIASES.has(rec_id):
			var ral: Array = GAMEPLAY_MODEL_ALIASES[rec_id]
			return PackedStringArray([String(ral[0]), String(ral[1])])
		var plant_sid := String(st_d.get("plant_species_id", st_d.get("species_id", ""))).strip_edges().to_lower()
		if kind_s == "seed" and not plant_sid.is_empty():
			var skey := "seed_" + plant_sid
			if GAMEPLAY_MODEL_ALIASES.has(skey):
				var sal: Array = GAMEPLAY_MODEL_ALIASES[skey]
				return PackedStringArray([String(sal[0]), String(sal[1])])
			return PackedStringArray(["prop_seed_packet", plant_sid])
		if kind_s in ["fruit", "herb", "flower", "ingredient", "crop"] and not plant_sid.is_empty() and GAMEPLAY_MODEL_ALIASES.has(plant_sid):
			var pal_arr: Array = GAMEPLAY_MODEL_ALIASES[plant_sid]
			var pvar := String(pal_arr[1])
			var fcol := String(st_d.get("color", "")).strip_edges().to_lower()
			if kind_s == "flower" and not fcol.is_empty():
				pvar = fcol
			return PackedStringArray([String(pal_arr[0]), pvar])
		if clean_bid.is_empty():
			clean_bid = String(item.get("block_id", "")).strip_edges()
		if clean_var == "default":
			var iv := String(item.get("variant", "default")).strip_edges()
			if not iv.is_empty():
				clean_var = iv

	var low_bid := clean_bid.to_lower()
	if GAMEPLAY_MODEL_ALIASES.has(low_bid):
		var a2: Array = GAMEPLAY_MODEL_ALIASES[low_bid]
		var eff_v := String(a2[1]) if (clean_var == "default" or clean_var.is_empty()) else clean_var
		return PackedStringArray([String(a2[0]), eff_v])
	if low_bid in FISH_SPECIES_IDS:
		var fv := "default" if (clean_var.is_empty() or clean_var == "normal") else clean_var
		return PackedStringArray(["fish_" + low_bid, fv])
	return PackedStringArray([clean_bid, clean_var])


func get_icon_for_item(item: Dictionary) -> Texture2D:
	if item.is_empty():
		return _fallback_tex
	var pair := resolve_gameplay_visual_pair(String(item.get("block_id", "")), String(item.get("variant", "default")), item)
	return get_item_icon_texture(pair[0], pair[1])


func get_item_icon_texture(block_id: String, variant: String = "default") -> Texture2D:
	var pair := resolve_gameplay_visual_pair(block_id, variant)
	var clean_bid := pair[0]
	var clean_var := pair[1]
	if clean_bid.is_empty():
		return _fallback_tex
	var key := make_item_variant_key(clean_bid, clean_var)
	if icon_textures.has(key):
		return icon_textures[key]
	var cache_p: String = _cache_filename_for_key(key)
	if FileAccess.file_exists(cache_p):
		var cached_img: Image = Image.load_from_file(ProjectSettings.globalize_path(cache_p))
		if cached_img != null and not cached_img.is_empty() and cached_img.get_width() == TILE_PX and cached_img.get_height() == TILE_PX:
			var tex := ImageTexture.create_from_image(cached_img)
			icon_textures[key] = tex
			loaded_from_cache += 1
			return tex
	if catalog != null and catalog.has_block(clean_bid):
		if DisplayServer.get_name() == "headless" and catalog.is_ugc_procedural(clean_bid):
			var sw_tex := _rasterize_procedural_software_icon(clean_bid, clean_var, key)
			if sw_tex != null:
				return sw_tex
		if not is_baking:
			queue_bake_items([key])
	if key != clean_bid and icon_textures.has(clean_bid):
		return icon_textures[clean_bid]
	return _fallback_tex


func _rasterize_procedural_software_icon(block_id: String, variant_name: String, item_key: String) -> Texture2D:
	if catalog == null or not catalog.is_ugc_procedural(block_id):
		return null
	var b_meta: Dictionary = catalog.get_block(block_id)
	var remap_d: Dictionary = catalog.resolve_effective_remap(block_id, variant_name, {})
	var res: Dictionary = (load("res://scripts/ugc_declarative_v2.gd")).rasterize_32x32_preview(
		UgcProceduralAssetBuilder,
		catalog,
		b_meta,
		int(b_meta.get("default_seed", 101)),
		{},
		remap_d,
		0.0
	)
	var img: Variant = res.get("image", null)
	if img is Image and not (img as Image).is_empty():
		var tex := ImageTexture.create_from_image(img as Image)
		icon_textures[item_key] = tex
		baked_this_session += 1
		return tex
	return null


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
	var safe: String = item_key.replace(":", "__").replace("@", "__var__").replace("/", "_").replace(" ", "_")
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
		if bool(b_meta.get("hidden_in_drawer", false)) and not bool(b_meta.get("bake_thumbnail", false)):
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

	if _vp != null:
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
	if _vp != null:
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
	if _vp != null:
		_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	is_baking = false
	emit_signal("thumbnails_ready", get_stats())
	return get_icon_texture(item_key)


func _bake_atlas_chunk(chunk_keys: Array[String]) -> void:
	if _vp == null:
		_build_offscreen_studio()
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

	var atlas_img: Image = _vp.get_texture().get_image() if (_vp != null and _vp.get_texture() != null) else null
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
	else:
		for key in chunk_keys:
			var bid_sw := key
			var var_sw := "default"
			if "@" in key:
				var sp_i := key.find("@")
				bid_sw = key.substr(0, sp_i)
				var_sw = key.substr(sp_i + 1)
			if catalog != null and catalog.is_ugc_procedural(bid_sw):
				_rasterize_procedural_software_icon(bid_sw, var_sw, key)

	for c in _stage_root.get_children():
		c.free()


func _instantiate_studio_block_node(block_id: String, variant_name: String, custom_rm: Dictionary, ugc_seed_ov: int = -1, ugc_params_ov: Dictionary = {}) -> Node3D:
	if not catalog.has_block(block_id):
		return null
	var b_meta: Dictionary = catalog.get_block(block_id)
	var glass_mode: String = String(b_meta.get("glass_mode", "warm"))
	var remap_d: Dictionary = catalog.resolve_effective_remap(block_id, variant_name, custom_rm)
	var inst: Node3D = null

	if catalog.is_ugc_procedural(block_id):
		var def_seed: int = ugc_seed_ov if ugc_seed_ov > 0 else int(b_meta.get("default_seed", 101))
		var pkg: Dictionary = UgcProceduralAssetBuilder.build_ugc_package(catalog, b_meta, def_seed, ugc_params_ov)
		var root_u: Node3D = Node3D.new()
		root_u.name = block_id
		var mi_u: MeshInstance3D = MeshInstance3D.new()
		mi_u.name = "ProceduralMesh"
		mi_u.mesh = pkg.get("mesh", null)
		root_u.add_child(mi_u)
		_bind_glb_studio_materials(root_u, glass_mode, remap_d)
		inst = root_u
	elif catalog.is_palette_mesh(block_id):
		var pm_mesh: ArrayMesh = catalog.get_palette_array_mesh(block_id)
		if pm_mesh != null:
			var root_p: Node3D = Node3D.new()
			root_p.name = block_id
			var mi_p: MeshInstance3D = MeshInstance3D.new()
			mi_p.name = "PaletteMesh"
			mi_p.mesh = pm_mesh
			root_p.add_child(mi_p)
			_bind_glb_studio_materials(root_p, glass_mode, remap_d)
			inst = root_p
	else:
		var packed: PackedScene = catalog.get_cached_glb_scene(block_id)
		if packed == null:
			packed = catalog.get_cached_glb_scene(block_id)
		if packed != null:
			inst = packed.instantiate()
			_bind_glb_studio_materials(inst, glass_mode, remap_d)
	return inst


func _instantiate_studio_subject(item_key: String) -> Node3D:
	if item_key.begins_with("prefab:"):
		var pid: String = item_key.substr("prefab:".length())
		if catalog.prefab_mgr == null or not catalog.prefab_mgr.has_prefab(pid):
			return null
		var pf: Dictionary = catalog.prefab_mgr.get_prefab(pid)
		var pf_root: Node3D = Node3D.new()
		pf_root.name = "StudioPrefab_" + pid
		for bv in pf.get("buildings", []):
			if bv is Dictionary:
				var bd: Dictionary = (bv as Dictionary).duplicate(true)
				var off_b: Array = bd.get("offset", [0.0, 0.0, 0.0])
				bd["id"] = String(bd.get("local_id", "studio_b"))
				bd["pos"] = [float(off_b[0]), float(off_b[1]), float(off_b[2])]
				bd["rot_y"] = float(bd.get("rot_y", 0.0))
				var bn: Node3D = OutdoorBuildingBuilder.build_building_node(bd, catalog, false)
				_rebind_existing_materials_to_studio(bn)
				pf_root.add_child(bn)
		for ev in pf.get("blocks", []):
			if not (ev is Dictionary):
				continue
			var ed: Dictionary = ev as Dictionary
			var bid: String = String(ed.get("id", ""))
			var var_name: String = String(ed.get("variant", "default"))
			var custom_rm: Dictionary = ed.get("custom_remap", {}) if ed.get("custom_remap", null) is Dictionary else {}
			var u_seed: int = int(ed.get("ugc_seed", -1))
			var u_params: Dictionary = ed.get("ugc_params", {}) if ed.get("ugc_params", null) is Dictionary else {}
			var sub_node: Node3D = _instantiate_studio_block_node(bid, var_name, custom_rm, u_seed, u_params)
			if sub_node != null:
				var off_a: Array = ed.get("offset", [0.0, 0.0, 0.0])
				sub_node.position = Vector3(float(off_a[0]), float(off_a[1]), float(off_a[2]))
				sub_node.rotation_degrees.y = float(ed.get("rot_y", 0.0))
				if bool(ed.get("mirror_x", false)):
					sub_node.scale.x = -1.0
				pf_root.add_child(sub_node)
		return pf_root

	if "@" in item_key:
		var sep := item_key.find("@")
		var bid_v := item_key.substr(0, sep)
		var var_v := item_key.substr(sep + 1)
		return _instantiate_studio_block_node(bid_v, var_v, {})
	return _instantiate_studio_block_node(item_key, "default", {})


func _get_studio_material(slot_kind: String, glass_mode: String, remap_src: Vector4, remap_dst: Vector4) -> ShaderMaterial:
	var sig: String = "%s|%s|%s|%s" % [slot_kind, glass_mode, str(remap_src), str(remap_dst)]
	if _studio_mats.has(sig):
		return _studio_mats[sig]
	var mat: ShaderMaterial
	if _studio_proto_mat != null:
		mat = _studio_proto_mat.duplicate() as ShaderMaterial
	else:
		mat = ShaderMaterial.new()
		mat.shader = catalog.toon_opaque_shader if (catalog != null and catalog.toon_opaque_shader != null) else catalog.toon_shader
	mat.set_shader_parameter("palette_tex", catalog.palette_tex)
	mat.set_shader_parameter("wind_sway", false)
	mat.set_shader_parameter("wind_amp", 0.0)
	mat.set_shader_parameter("ghost_mix", 0.0)
	mat.set_shader_parameter("indoor_gi_active", false)
	mat.set_shader_parameter("indoor_win_count", 0)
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


func _clean_remap_vectors_from_live_mat(sm: ShaderMaterial) -> Array[Vector4]:
	if catalog != null:
		for pool_k in catalog._mat_pool.keys():
			if catalog._mat_pool[pool_k] == sm:
				var base_rm: Dictionary = catalog._mat_base_remaps.get(pool_k, {})
				return catalog._build_remap_vectors(base_rm)
	return [Vector4(-1.0, -1.0, -1.0, -1.0), Vector4(-1.0, -1.0, -1.0, -1.0)]


func _rebind_existing_materials_to_studio(node: Node) -> void:
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi.material_override is ShaderMaterial:
			var sm0: ShaderMaterial = mi.material_override as ShaderMaterial
			var vecs0: Array[Vector4] = _clean_remap_vectors_from_live_mat(sm0)
			var em0: float = float(sm0.get_shader_parameter("emissive_strength")) if sm0.get_shader_parameter("emissive_strength") != null else 0.0
			mi.material_override = _get_studio_material("glass" if em0 > 0.05 else "palette", "warm", vecs0[0], vecs0[1])
		elif mi.mesh != null:
			for s_idx in range(mi.mesh.get_surface_count()):
				var orig_m: Material = mi.mesh.surface_get_material(s_idx)
				var orig_name: String = orig_m.resource_name if orig_m != null else ""
				var cur_m: Material = mi.get_surface_override_material(s_idx)
				var vecs: Array[Vector4] = [Vector4(-1.0, -1.0, -1.0, -1.0), Vector4(-1.0, -1.0, -1.0, -1.0)]
				var slot_k: String = "glass" if ("glass" in orig_name) else ("foliage" if ("foliage" in orig_name) else "palette")
				if cur_m is ShaderMaterial:
					vecs = _clean_remap_vectors_from_live_mat(cur_m as ShaderMaterial)
				mi.set_surface_override_material(s_idx, _get_studio_material(slot_k, "warm", vecs[0], vecs[1]))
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
