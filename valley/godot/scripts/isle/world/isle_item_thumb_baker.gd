extends Node
class_name IsleItemThumbBaker
## Offscreen isometric 3D studio baker rendering REAL 3D models from IsleItemModelForge
## into crisp 32x32 pixel-art thumbnails with 1px #422A2D hand-drawn pixel outline (zero pure black!).
## Every item in IslePocketModal / ToolRing / DIY / Shop displays its genuine 3D model silhouette!

const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleItemModelForgeScript = preload("res://scripts/isle/world/isle_item_model_forge.gd")

signal thumbnails_ready()

const TILE_PX: int = 32
const COLS: int = 12
const CELL_SPAN: float = 3.2
const FIT_HALF: float = 1.18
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


func setup(p_db: IsleContentDBScript, p_catalog: ValleyCatalog) -> void:
	db = p_db
	catalog = p_catalog
	_cam_basis = Basis.from_euler(Vector3(deg_to_rad(-30.0), deg_to_rad(32.0), 0.0))


func get_thumb(item_id: String) -> Texture2D:
	if textures.has(item_id):
		return textures[item_id] as Texture2D
	return null


func bake_all_async() -> void:
	if db == null or _baking:
		return
	if DisplayServer.get_name() == "headless":
		is_ready = true
		thumbnails_ready.emit()
		return
	_baking = true
	var ids: Array[String] = []
	for k in db.items.keys():
		if not textures.has(String(k)):
			ids.append(String(k))
	ids.sort()
	if ids.is_empty():
		_baking = false
		is_ready = true
		thumbnails_ready.emit()
		return

	_ensure_studio()
	var rows := maxi(1, int(ceil(float(ids.size()) / float(COLS))))
	_vp.size = Vector2i(COLS * TILE_PX, rows * TILE_PX)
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
			var tile := atlas.get_region(Rect2i(col * TILE_PX, row * TILE_PX, TILE_PX, TILE_PX))
			var outlined := _finalize_pixel_outline(tile)
			textures[iid] = ImageTexture.create_from_image(outlined)
	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	for ch in _stage.get_children():
		ch.free()
	_baking = false
	is_ready = true
	thumbnails_ready.emit()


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
	env.ambient_light_color = Color("#EDE6D8")
	env.ambient_light_energy = 0.85
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var we := WorldEnvironment.new()
	we.environment = env
	_vp.add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42.0, -28.0, 0.0)
	sun.light_color = Color("#FFF8EC")
	sun.light_energy = 1.15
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
	var w := src.get_width()
	var h := src.get_height()
	var out := Image.create(w, h, false, Image.FORMAT_RGBA8)
	out.fill(Color(0.2, 0.2, 0.2, 0.0))
	var solid := PackedByteArray()
	solid.resize(w * h)
	solid.fill(0)
	for y in range(h):
		for x in range(w):
			var c := src.get_pixel(x, y)
			if c.a >= 0.45:
				solid[y * w + x] = 1
				# Strictly floor pure black -> warm ink
				var r := maxf(c.r, 0.16)
				var g := maxf(c.g, 0.12)
				var b := maxf(c.b, 0.12)
				out.set_pixel(x, y, Color(r, g, b, 1.0))
	# Crisp 4-neighbor 1px #422A2D pixel-art outline around the 3D model silhouette!
	for y in range(h):
		for x in range(w):
			if solid[y * w + x] == 1:
				continue
			var adj := false
			if x > 0 and solid[y * w + x - 1] == 1: adj = true
			elif x < w - 1 and solid[y * w + x + 1] == 1: adj = true
			elif y > 0 and solid[(y - 1) * w + x] == 1: adj = true
			elif y < h - 1 and solid[(y + 1) * w + x] == 1: adj = true
			if adj:
				out.set_pixel(x, y, OUTLINE_INK)
	return out
