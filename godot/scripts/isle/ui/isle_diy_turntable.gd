extends SubViewport
## One GPU atlas for the visible recipe models. The cards and detail pane share tiles.

const Baker = preload("res://scripts/isle/world/isle_item_thumb_baker.gd")
const Forge = preload("res://scripts/isle/world/isle_item_model_forge.gd")
const Sprites = preload("res://scripts/isle/world/isle_critter_sprite_forge.gd")
const Ink = preload("res://shaders/diy_turntable.gdshader")
const PERIOD := 18.0
const FRAME_TIME := 1.0 / 24.0
const COLUMNS := 4

class Pivot extends Node3D:
	var tilt := Basis.IDENTITY


var _studio := SubViewport.new()
var _camera: Camera3D
var _models: Dictionary[String, Pivot] = {}
var _tiles: Dictionary[String, AtlasTexture] = {}
var _pending: Array[String] = []
var _db: IsleContentDB
var _catalog: ValleyCatalog
var _elapsed := 0.0
var _since_draw := 0.0


func _ready() -> void:
	disable_3d = true
	transparent_bg = true
	render_target_update_mode = UPDATE_DISABLED
	_camera = Baker.configure_studio(_studio)
	_camera.transform = Transform3D(Baker.studio_basis(), Baker.studio_basis().z * 42.0)
	add_child(_studio)
	var resolve := TextureRect.new()
	resolve.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	resolve.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	resolve.texture = _studio.get_texture()
	var mat := ShaderMaterial.new()
	mat.shader = Ink
	resolve.material = mat
	add_child(resolve)
	resolve.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	set_process(false)


func show_items(ids: Array[String], db: IsleContentDB, catalog: ValleyCatalog) -> void:
	_db = db
	_catalog = catalog
	for id in _models.keys():
		if not ids.has(id):
			_models[id].free()
			_models.erase(id)
	_tiles.clear()
	_pending.clear()
	set_process(not ids.is_empty())
	if ids.is_empty():
		return
	var rows := ceili(float(ids.size()) / COLUMNS)
	size = Vector2i(COLUMNS, rows) * Baker.TILE_PX
	_studio.size = size * 2
	_camera.size = rows * Baker.CELL_SPAN
	for i in ids.size():
		var id := ids[i]
		var tile := AtlasTexture.new()
		tile.atlas = get_texture()
		tile.region = Rect2(Vector2(i % COLUMNS, i / COLUMNS) * Baker.TILE_PX, Vector2.ONE * Baker.TILE_PX)
		_tiles[id] = tile
		if not _models.has(id):
			_pending.append(id)
		else:
			_place_model(id)
	_render_frame()


func _place_model(id: String) -> void:
	var view := _camera.basis
	var center := _tiles[id].region.get_center() - Vector2(size) * 0.5
	_models[id].position = (view.x * center.x - view.y * center.y) * (Baker.CELL_SPAN / Baker.TILE_PX)


func thumbnail(id: String) -> Texture2D:
	return _tiles.get(id)


func _process(delta: float) -> void:
	if not get_parent().is_visible_in_tree():
		return
	var vp := get_parent().get_viewport()
	if vp is SubViewport and vp.render_target_update_mode == UPDATE_DISABLED:
		return
	_elapsed = fmod(_elapsed + delta, PERIOD)
	_since_draw += delta
	if _pending.is_empty() and _since_draw < FRAME_TIME:
		return
	_since_draw = fmod(_since_draw, FRAME_TIME)
	_render_frame()


func _render_frame() -> void:
	var start := Time.get_ticks_usec()
	while not _pending.is_empty():
		var id := _pending.pop_front() as String
		var pivot := _build_preview(id)
		_studio.add_child(pivot)
		_models[id] = pivot
		_place_model(id)
		if Time.get_ticks_usec() - start >= Baker.BAKE_BUDGET_US:
			break
	var spin := Basis(Vector3.UP, _elapsed * TAU / PERIOD)
	for id in _models:
		var pivot := _models[id]
		pivot.basis = pivot.tilt * spin
	_studio.render_target_update_mode = UPDATE_ONCE
	render_target_update_mode = UPDATE_ONCE


func _build_preview(id: String) -> Pivot:
	var pivot := Pivot.new()
	var model: Node3D
	var bounds: AABB
	var pose := Basis.IDENTITY
	if _db.get_item_category(id) == "fish":
		var fish := _build_fish(id)
		model = fish
		bounds = fish.multimesh.get_aabb()
	else:
		model = Forge.build_item_model(id, _db, _catalog, "", {}, false)
		bounds = Baker.compute_model_bounds(model)
		Baker.apply_thumb_showcase_pose(model, id)
		if model.has_meta("voxel_tool_3d"):
			# Put most of the diagonal tilt in screen space so handles never point at the camera.
			var rod := id.ends_with("_rod")
			var tilt := deg_to_rad(24.0) if rod or id.ends_with("_axe") else model.rotation.z * 0.7
			pivot.tilt = Basis(_camera.basis.z, tilt)
			model.rotation = Vector3(deg_to_rad(-21.0) if rod else 0.0, model.rotation.y, model.rotation.z * 0.3)
		pose = model.basis.orthonormalized()
	# Fit the original bounding sphere before posing, keeping scale constant for a full turn.
	var fit := (Baker.CELL_SPAN * 0.90) / maxf(0.001, bounds.size.length())
	model.position = pose * (model.position - bounds.get_center())
	model.transform = model.transform.scaled(Vector3.ONE * fit)
	pivot.add_child(model)
	return pivot


func _build_fish(id: String) -> MultiMeshInstance3D:
	# Fish ingredients normally face the camera. Give the pixel art a rounded voxel body.
	var img := Sprites.render_fish_image(id, _db.get_fish(id), "", {}, 32)
	var box := BoxMesh.new()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	box.material = mat
	var mesh := MultiMesh.new()
	mesh.transform_format = MultiMesh.TRANSFORM_3D
	mesh.use_colors = true
	mesh.mesh = box
	mesh.instance_count = img.get_width() * img.get_height()
	var n := 0
	for x in img.get_width():
		var depth := 1.0
		for y in img.get_height():
			if img.get_pixel(x, y).a > 0.5:
				depth += 0.42
		for y in img.get_height():
			var color := img.get_pixel(x, y)
			if color.a <= 0.5:
				continue
			mesh.set_instance_transform(n, Transform3D(Basis.from_scale(Vector3(1, 1, depth)), Vector3(x, -y, 0)))
			mesh.set_instance_color(n, color)
			n += 1
	mesh.visible_instance_count = n
	var fish := MultiMeshInstance3D.new()
	fish.multimesh = mesh
	return fish
