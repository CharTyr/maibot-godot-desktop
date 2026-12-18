extends Node
class_name IsleItemThumbBaker
## Offscreen isometric 3D studio baker rendering REAL 3D models from IsleItemModelForge
## into crisp 32x32 pixel-art thumbnails with 1px #422A2D hand-drawn pixel outline (zero pure black!).
## Every item in IslePocketModal / ToolRing / DIY / Shop displays its genuine 3D model silhouette!

const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleItemModelForgeScript = preload("res://scripts/isle/world/isle_item_model_forge.gd")
const IsleCritterSpriteForgeScript = preload("res://scripts/isle/world/isle_critter_sprite_forge.gd")

signal thumbnails_ready()

const RENDER_PX: int = 64
const TILE_PX: int = 48
const COLS: int = 12
const CELL_SPAN: float = 5.2
const FIT_HALF: float = 1.44
const OUTLINE_INK: Color = Color("#422A2D")

var db: IsleContentDBScript
var catalog: ValleyCatalog
var textures: Dictionary = {} # item_id -> ImageTexture (32x32 nearest crisp 3D model)
var is_ready: bool = false

var _vp: SubViewport
var _stage: Node3D
var _cam: Camera3D
var _cam_basis: Basis
var _baking: bool = false
var _bake_queue: Array[Dictionary] = [] # FIFO queue [{id, variant}] drained safely after any active bake!


func setup(p_db: IsleContentDBScript, p_catalog: ValleyCatalog) -> void:
	db = p_db
	catalog = p_catalog
	_cam_basis = Basis.from_euler(Vector3(deg_to_rad(-30.0), deg_to_rad(32.0), 0.0))


func get_thumb(item_id: String, variant: String = "") -> Texture2D:
	if not variant.is_empty():
		var vk := "%s|%s" % [item_id, variant]
		if textures.has(vk):
			return textures[vk] as Texture2D
		if IsleCritterSpriteForgeScript.is_2d_character_asset(item_id, db):
			var t2v: ImageTexture = IsleCritterSpriteForgeScript.build_critter_texture(item_id, db, variant)
			textures[vk] = t2v
			return t2v
	if textures.has(item_id):
		return textures[item_id] as Texture2D
	if IsleCritterSpriteForgeScript.is_2d_character_asset(item_id, db):
		var t2d: ImageTexture = IsleCritterSpriteForgeScript.build_critter_texture(item_id, db, variant)
		textures[item_id] = t2d
		return t2d
	return null


func queue_bake_item(item_id: String, variant: String = "") -> void:
	## Safe FIFO queue for runtime UGC items & customized/rare variants (never dropped if _baking is busy!).
	if db == null or item_id.is_empty():
		return
	var clean_v := variant.strip_edges()
	var key := ("%s|%s" % [item_id, clean_v]) if not clean_v.is_empty() else item_id
	if textures.has(key):
		return
	if IsleCritterSpriteForgeScript.is_2d_character_asset(item_id, db):
		textures[key] = IsleCritterSpriteForgeScript.build_critter_texture(item_id, db, clean_v)
		thumbnails_ready.emit()
		return
	for q in _bake_queue:
		if String(q.get("id", "")) == item_id and String(q.get("variant", "")) == clean_v:
			return
	_bake_queue.append({"id": item_id, "variant": clean_v})
	if not _baking and is_ready:
		_drain_bake_queue_async()


func _drain_bake_queue_async() -> void:
	if _baking or _bake_queue.is_empty():
		return
	if DisplayServer.get_name() == "headless":
		_bake_queue.clear()
		return
	var next_req := _bake_queue.pop_front() as Dictionary
	var iid := String(next_req.get("id", ""))
	var var_s := String(next_req.get("variant", ""))
	await _bake_single_async(iid, var_s)
	if not _bake_queue.is_empty():
		_drain_bake_queue_async()


func bake_variant_async(item_id: String, variant: String) -> void:
	if db == null or variant.is_empty() or DisplayServer.get_name() == "headless":
		return
	var vk := "%s|%s" % [item_id, variant]
	if textures.has(vk):
		return
	if _baking:
		queue_bake_item(item_id, variant)
		return
	await _bake_single_async(item_id, variant)
	if not _bake_queue.is_empty():
		_drain_bake_queue_async()


func _bake_single_async(item_id: String, variant: String = "") -> void:
	if db == null or item_id.is_empty():
		return
	var key := ("%s|%s" % [item_id, variant]) if not variant.is_empty() else item_id
	if textures.has(key):
		return
	if IsleCritterSpriteForgeScript.is_2d_character_asset(item_id, db):
		textures[key] = IsleCritterSpriteForgeScript.build_critter_texture(item_id, db, variant)
		thumbnails_ready.emit()
		return
	if DisplayServer.get_name() == "headless":
		return
	_baking = true
	_ensure_studio()
	_vp.size = Vector2i(RENDER_PX, RENDER_PX)
	_cam.size = CELL_SPAN
	_cam.global_transform = Transform3D(_cam_basis, _cam_basis.z * 42.0)
	for ch in _stage.get_children():
		ch.free()
	var model := IsleItemModelForgeScript.build_item_model(item_id, db, catalog, variant)
	_apply_thumb_showcase_pose(model, item_id)
	var aabb := _compute_aabb(model)
	var center := aabb.position + aabb.size * 0.5
	var half_m := maxf(0.18, maxf(aabb.size.x, maxf(aabb.size.y, aabb.size.z)) * 0.56)
	var holder := Node3D.new()
	holder.scale = Vector3.ONE * (FIT_HALF / half_m)
	model.position = -center
	holder.add_child(model)
	_stage.add_child(holder)
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img: Image = _vp.get_texture().get_image() if (_vp != null and _vp.get_texture() != null) else null
	if img != null and not img.is_empty():
		textures[key] = ImageTexture.create_from_image(_finalize_pixel_outline(img))
	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	for ch in _stage.get_children():
		ch.free()
	_baking = false
	thumbnails_ready.emit()


func bake_all_async() -> void:
	if db == null or _baking:
		return
	# All 2D character assets (fish, bugs, sea creatures, handheld tools & festival props, wearables)
	# synthesize instantly via IsleCritterSpriteForge with crisp 32x32 pixel art & zero pure black!
	var ids: Array[String] = []
	for k in db.items.keys():
		var ks := String(k)
		if textures.has(ks):
			continue
		if IsleCritterSpriteForgeScript.is_2d_character_asset(ks, db):
			textures[ks] = IsleCritterSpriteForgeScript.build_critter_texture(ks, db, "")
		else:
			ids.append(ks)
	for extra_cafe_id in [
		"cafe_blend_tide",
		"cafe_oat_latte",
		"cafe_citrus_brew",
		"cafe_cane_mocha",
		"cafe_takeout_tide",
		"cafe_takeout_oat",
		"cafe_takeout_citrus",
		"cafe_takeout_mocha",
	]:
		if not textures.has(extra_cafe_id) and not ids.has(extra_cafe_id):
			ids.append(extra_cafe_id)
	if DisplayServer.get_name() == "headless":
		is_ready = true
		thumbnails_ready.emit()
		return
	_baking = true
	ids.sort()
	if ids.is_empty():
		_baking = false
		is_ready = true
		thumbnails_ready.emit()
		return

	_ensure_studio()
	var rows := maxi(1, int(ceil(float(ids.size()) / float(COLS))))
	_vp.size = Vector2i(COLS * RENDER_PX, rows * RENDER_PX)
	_cam.size = float(rows) * CELL_SPAN
	_cam.global_transform = Transform3D(_cam_basis, _cam_basis.z * 42.0)

	for ch in _stage.get_children():
		ch.free()

	for idx in range(ids.size()):
		var iid := ids[idx]
		var col := idx % COLS
		var row := idx / COLS
		var cx := (float(col) - (float(COLS) - 1.0) * 0.5) * CELL_SPAN
		var cy := ((float(rows) - 1.0) * 0.5 - float(row)) * CELL_SPAN
		var anchor := _cam_basis.x * cx + _cam_basis.y * cy

		var model := IsleItemModelForgeScript.build_item_model(iid, db, catalog)
		_apply_thumb_showcase_pose(model, iid)
		var aabb := _compute_aabb(model)
		var center := aabb.position + aabb.size * 0.5
		var half_m := maxf(0.18, maxf(aabb.size.x, maxf(aabb.size.y, aabb.size.z)) * 0.56)
		var fit := FIT_HALF / half_m

		var holder := Node3D.new()
		holder.position = anchor
		holder.scale = Vector3.ONE * fit
		model.position = -center
		holder.add_child(model)
		_stage.add_child(holder)

	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var atlas: Image = _vp.get_texture().get_image() if (_vp != null and _vp.get_texture() != null) else null
	if atlas != null and not atlas.is_empty():
		for idx in range(ids.size()):
			var iid := ids[idx]
			var col := idx % COLS
			var row := idx / COLS
			var tile := atlas.get_region(Rect2i(col * RENDER_PX, row * RENDER_PX, RENDER_PX, RENDER_PX))
			var outlined := _finalize_pixel_outline(tile)
			textures[iid] = ImageTexture.create_from_image(outlined)
	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	for ch in _stage.get_children():
		ch.free()
	_baking = false
	is_ready = true
	thumbnails_ready.emit()
	if not _bake_queue.is_empty():
		_drain_bake_queue_async()


func _ensure_studio() -> void:
	if _vp != null:
		return
	_vp = SubViewport.new()
	_vp.name = "IsleThumbStudioVP"
	_vp.own_world_3d = true
	_vp.transparent_bg = true
	_vp.msaa_3d = Viewport.MSAA_DISABLED
	_vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	_vp.use_taa = false
	_vp.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_vp)

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.2, 0.2, 0.2, 0.0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#E5DDD0")
	env.ambient_light_energy = 0.66
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var we := WorldEnvironment.new()
	we.environment = env
	_vp.add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-38.0, -34.0, 0.0)
	sun.light_color = Color("#FFF4E2")
	sun.light_energy = 0.94
	sun.shadow_enabled = false
	_vp.add_child(sun)

	_cam = Camera3D.new()
	_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	_cam.near = 0.5
	_cam.far = 120.0
	_vp.add_child(_cam)

	_stage = Node3D.new()
	_vp.add_child(_stage)


func ensure_baked() -> void:
	if is_ready:
		return
	if not _baking:
		bake_all_async()
	while not is_ready:
		await thumbnails_ready


static func _apply_thumb_showcase_pose(model: Node3D, item_id: String) -> void:
	## Fishing rods point along +Z in hand for water aiming; turn broadside in the 48x48 thumb studio
	## so the arched bamboo rod, spinning reel, taut fishing line & coral/cream bobber read unmistakably!
	if item_id in ["tool_flimsy_rod", "tool_rod", "tool_golden_rod"]:
		model.rotation_degrees = Vector3(0.0, -76.0, 0.0)
	elif item_id.begins_with("bug_"):
		if "butterfly" in item_id or "moth" in item_id or "alexandra" in item_id or "kite" in item_id:
			model.rotation_degrees = Vector3(14.0, 14.0, 0.0)
		else:
			model.rotation_degrees = Vector3(4.0, 12.0, 0.0)
	elif item_id in ["sea_starfish", "sea_sand_dollar_live", "sea_abalone", "sea_scallop", "sea_venus_clam", "sea_horseshoe_crab", "zodiac_star_fragment"]:
		model.rotation_degrees = Vector3(24.0, -14.0, 0.0)
	elif item_id.begins_with("sea_"):
		model.rotation_degrees = Vector3(6.0, 10.0, 0.0)
	elif item_id.begins_with("music_song_"):
		model.rotation_degrees = Vector3(-18.0, 24.0, 0.0)
	elif item_id.begins_with("dish_") or item_id.begins_with("food_"):
		model.rotation_degrees = Vector3(16.0, -24.0, 0.0)
	elif item_id.begins_with("cafe_"):
		model.rotation_degrees = Vector3(12.0, -22.0, 0.0)
	elif item_id.begins_with("gyroid_"):
		model.rotation_degrees = Vector3(-4.0, -16.0, 0.0)
	elif item_id.begins_with("hha_") or item_id.begins_with("flower_"):
		model.rotation_degrees = Vector3(-6.0, -14.0, 0.0)


func _compute_aabb(node: Node3D) -> AABB:
	var state := {"has_any": false, "acc": AABB(Vector3(-0.25, 0.0, -0.25), Vector3(0.5, 0.5, 0.5))}
	_accumulate_aabb(node, Transform3D.IDENTITY, state)
	return state["acc"] as AABB


func _accumulate_aabb(cur: Node, parent_xf: Transform3D, state: Dictionary) -> void:
	var xf := parent_xf
	if cur is Node3D:
		var n3 := cur as Node3D
		if not n3.visible:
			return
		xf = parent_xf * n3.transform
		if n3 is MeshInstance3D:
			var mi := n3 as MeshInstance3D
			if mi.mesh != null:
				var a := mi.mesh.get_aabb()
				if a.size.length() > 0.001:
					var b := xf * a
					if not bool(state["has_any"]):
						state["acc"] = b
						state["has_any"] = true
					else:
						state["acc"] = (state["acc"] as AABB).merge(b)
	for ch in cur.get_children():
		_accumulate_aabb(ch, xf, state)


static func _finalize_pixel_outline(src: Image) -> Image:
	## Tight-crops the 3D render silhouette and aspect-fits it into 44x44 centered inside 48x48,
	## then adds a crisp 1px #422A2D pixel-art outline (zero wasted margin, zero pure black!).
	var sw := src.get_width()
	var sh := src.get_height()
	var min_x := sw
	var min_y := sh
	var max_x := -1
	var max_y := -1
	for y in range(sh):
		for x in range(sw):
			if src.get_pixel(x, y).a >= 0.45:
				if x < min_x: min_x = x
				if x > max_x: max_x = x
				if y < min_y: min_y = y
				if y > max_y: max_y = y

	var out := Image.create(TILE_PX, TILE_PX, false, Image.FORMAT_RGBA8)
	out.fill(Color(0.2, 0.2, 0.2, 0.0))
	if max_x < min_x or max_y < min_y:
		return out

	var crop_w := max_x - min_x + 1
	var crop_h := max_y - min_y + 1
	var cropped := src.get_region(Rect2i(min_x, min_y, crop_w, crop_h))
	var max_inner := TILE_PX - 4 # 44px inside 48px -> 2px clean margin for 1px outline!
	var sc := float(max_inner) / float(maxi(crop_w, crop_h))
	var dw := maxi(4, int(roundf(float(crop_w) * sc)))
	var dh := maxi(4, int(roundf(float(crop_h) * sc)))
	cropped.resize(dw, dh, Image.INTERPOLATE_NEAREST)

	var ox := (TILE_PX - dw) / 2
	var oy := (TILE_PX - dh) / 2
	var solid := PackedByteArray()
	solid.resize(TILE_PX * TILE_PX)
	solid.fill(0)
	for y in range(dh):
		for x in range(dw):
			var c := cropped.get_pixel(x, y)
			if c.a >= 0.45:
				var tx := ox + x
				var ty := oy + y
				if tx >= 1 and tx < TILE_PX - 1 and ty >= 1 and ty < TILE_PX - 1:
					solid[ty * TILE_PX + tx] = 1
					var r := maxf(c.r, 0.16)
					var g := maxf(c.g, 0.12)
					var b := maxf(c.b, 0.12)
					out.set_pixel(tx, ty, Color(r, g, b, 1.0))

	# Crisp 4-neighbor 1px #422A2D pixel-art outline around the tight-fitted 3D silhouette!
	for y in range(TILE_PX):
		for x in range(TILE_PX):
			if solid[y * TILE_PX + x] == 1:
				continue
			var adj := false
			if x > 0 and solid[y * TILE_PX + x - 1] == 1: adj = true
			elif x < TILE_PX - 1 and solid[y * TILE_PX + x + 1] == 1: adj = true
			elif y > 0 and solid[(y - 1) * TILE_PX + x] == 1: adj = true
			elif y < TILE_PX - 1 and solid[(y + 1) * TILE_PX + x] == 1: adj = true
			if adj:
				out.set_pixel(x, y, OUTLINE_INK)
	return out
