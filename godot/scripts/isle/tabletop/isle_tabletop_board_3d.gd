extends Control
class_name IsleTabletopBoard3D
## Embeddable 3D Voxel / Flat Tabletop Board Stage for MaiValley UGC Tabletop System.
## - Embedded orthogonal SubViewport (WebGL2 gl_compatibility + forward_plus safe, zero pure black #000000).
## - `voxel_3d` mode: compiles real woodcraft RLE sketches via IsleCustomWoodcraft + UgcProceduralAssetBuilder
##   (e.g., 《潮桥湾》 17 sketches / 198 instances / 16 ivory-brass inlaid stops).
## - `flat` mode: warm oak wood board with walnut trim, neighbour paths, stop inlays, and terrain markers.
## - Interactive 3 camera presets (斜视 / 正面 / 俯视), RMB orbit drag, wheel zoom, and accurate stop/piece picking
##   across 540x360 compact through 1320x828 desktop viewports.

const W = preload("res://scripts/isle/activities/isle_custom_woodcraft.gd")
const UgcBuilder = preload("res://scripts/ugc_procedural_asset_builder.gd")
const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const Schema = preload("res://scripts/isle/tabletop/isle_tabletop_schema.gd")
const OutlinePostShader = preload("res://shaders/outline_post.gdshader")

signal stop_clicked(stop_id: String)
signal piece_clicked(piece_uid: String)
signal view_preset_changed(view_idx: int, label: String)

const COL_BG := Color("#233B3F")
const COL_SUN := Color("#FFEDCE")
const COL_AMBIENT := Color("#E4E9FF")
const COL_OAK := Color("#D8A664")
const COL_WALNUT := Color("#6E442F")
const COL_BRASS := Color("#EBB84A")
const COL_IVORY := Color("#F6E9C8")
const COL_HIGHLIGHT_STOP := Color("#78D896")
const COL_HIGHLIGHT_SEL := Color("#F29258")
const COL_HIGHLIGHT_PIECE := Color("#F6CC5E")
const COL_TIDE_BLOCKED := Color("#D96250")
const COL_LIGHTHOUSE := Color("#F4C44E")
const COL_SHORE := Color("#64B8C4")
const COL_HOVER_PILL_BG := Color("#F7F0DF")
const COL_HOVER_PILL_BD := Color("#5A544A")

## Exact Tidebridge hero camera presets: [alt_deg, az_deg, ortho_size, center_y]
const VIEW_PRESETS: Array = [
	{"alt": 37.0, "az": 16.0, "size": 16.8, "cy": 3.78, "label": "斜视"},
	{"alt": 28.5, "az": 0.0, "size": 15.2, "cy": 3.94, "label": "正面"},
	{"alt": 72.0, "az": 0.0, "size": 14.65, "cy": 3.84, "label": "俯视"},
]

const SEAT_RING_HEX: PackedStringArray = [
	"#DF6B57",
	"#4E8EC2",
	"#68B87C",
	"#E5B24A",
	"#9C6DB8",
	"#52A8A4",
	"#D48252",
	"#7A8C54",
]

const BOARD_WOOD_SHADER_CODE := """shader_type spatial;
render_mode cull_disabled, diffuse_lambert, specular_schlick_ggx;
#include "res://shaders/nature.gdshaderinc"
uniform vec4 ramp[64];
varying vec3 p;
void vertex() {
	p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	int row = clamp(int(UV.y * 64.0), 0, 63);
	// PackedColorArray uniforms are auto-linearized by Godot on Forward+ and kept sRGB on gl_compatibility.
	vec3 c = ramp[row].rgb;
	float grain = sin(p.z * 139.0 + p.y * 55.0 + sin(p.x * 1.3 + sin(p.z * 53.0)) * 2.4);
	ALBEDO = max(c * (0.98 + 0.021 * grain), mv_srgb_lit(vec3(0.05, 0.04, 0.04)));
	ROUGHNESS = 0.85;
	SPECULAR = 0.22;
}
"""

const TABLE_CLOTH_SHADER_CODE := """shader_type spatial;
#include "res://shaders/nature.gdshaderinc"
varying vec3 p;
void vertex() {
	p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	vec2 c = p.xz - vec2(6.0, 6.0);
	float edge = smoothstep(5.0, 16.0, length(c));
	vec3 tone = mix(vec3(0.115, 0.215, 0.220), vec3(0.072, 0.135, 0.148), edge);
	float n_raw = sin(dot(floor(p.xz * 26.0), vec2(72.38, 11.56))) * 7491.8;
	float noise = fract(abs(n_raw));
	float weave = sin(c.x * 95.0) * sin(c.y * 95.0);
	ALBEDO = mv_srgb_lit(max(tone * (0.956 + noise * 0.06 + weave * 0.02), vec3(0.055, 0.095, 0.105)));
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
"""

const MAX_SHARED_MESHES := 128
static var _shared_mesh_cache: Dictionary = {} # "sketch_id|dim|mount|rle" -> ArrayMesh

var viewport_3d: SubViewport = null
var world_root: Node3D = null
var board_root: Node3D = null
var dynamic_root: Node3D = null
var table_plane: MeshInstance3D = null
var camera: Camera3D = null
var display_rect: TextureRect = null
var _overlay_ctrl: Control = null
var wood_mat: ShaderMaterial = null

var board_kind: String = "flat"
var view_idx: int = 0
var rotation_offset: float = 0.0
var zoom_factor: float = 1.0

var compiled_sketch_count: int = 0
var placed_instance_count: int = 0
var last_board_signature: String = ""

var _catalog: ValleyCatalog = null
var _db: Variant = null
var _is_headless: bool = false
var _dragging_orbit: bool = false
var _board_center: Vector3 = Vector3(6.0, 3.78, 6.0)
var _board_base_size: float = 16.8
var _board_box_id: String = ""
var _compiled_meshes: Dictionary = {} # sketch_id -> ArrayMesh

var _stops_by_id: Dictionary = {}      # stop_id -> Dictionary {id, name, pos: Vector3, neighbours, terrain_tags}
var _stop_order: Array[String] = []
var _pieces_by_uid: Dictionary = {}    # piece_uid -> Dictionary {uid, name, stop_id, pos: Vector3, owner_seat, color_hex, sketch_id}
var _piece_order: Array[String] = []
var _highlight_stops: Dictionary = {}  # stop_id -> true
var _highlight_pieces: Dictionary = {} # piece_uid -> true
var _selected_stop_id: String = ""
var _selected_piece_uid: String = ""
var _hover_kind: String = ""           # "" | "stop" | "piece"
var _hover_id: String = ""
var _hover_label: String = ""


func _init() -> void:
	_is_headless = (DisplayServer.get_name() == "headless")
	mouse_filter = Control.MOUSE_FILTER_STOP
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	clip_contents = true


func _ready() -> void:
	_ensure_scene()
	resized.connect(_on_resized)
	_on_resized()


func _exit_tree() -> void:
	_dragging_orbit = false


func bind_assets(p_catalog: ValleyCatalog, p_db: Variant = null) -> void:
	_catalog = p_catalog
	_db = p_db


func _ensure_catalog() -> ValleyCatalog:
	if _catalog == null:
		_catalog = ValleyCatalog.new()
		_catalog.load_all()
	return _catalog


func _ensure_wood_material() -> ShaderMaterial:
	if wood_mat != null:
		return wood_mat
	var cat := _ensure_catalog()
	var sh := Shader.new()
	sh.code = BOARD_WOOD_SHADER_CODE
	var palette := PackedColorArray()
	palette.resize(64)
	palette.fill(Color("#EFD89B"))
	for m in W.get_available_materials(true):
		var row_i := clampi(cat.get_ramp_row(String(m.get("ramp", "wood_oak"))), 0, 63)
		palette[row_i] = Color(String(m.get("hex", "#E3A458")))
	var tones := {
		W.MAT_GLAZE_DRIFT: "#28615E",
		W.MAT_GLAZE_LAVENDER: "#3C8E72",
		W.MAT_SAGE: "#92BD6B",
		W.MAT_GLAZE_TEAL: "#56B7C0",
		W.MAT_CREAM: "#FFEABE",
		W.MAT_WALNUT: "#74442F",
		W.MAT_OAK: "#E3A458",
		W.MAT_CEDAR: "#C17B48",
		W.MAT_BRASS: "#F9BC46",
		W.MAT_TERRACOTTA: "#DF5945",
		W.MAT_STONE: "#AE977D",
		W.MAT_NAVY: "#30587A",
	}
	for k in tones.keys():
		var mdef := W.get_material_def(int(k))
		var r_idx := clampi(cat.get_ramp_row(String(mdef.get("ramp", "wood_oak"))), 0, 63)
		palette[r_idx] = Color(String(tones[k]))
	wood_mat = ShaderMaterial.new()
	wood_mat.shader = sh
	wood_mat.set_shader_parameter("ramp", palette)
	return wood_mat


func _ensure_scene() -> void:
	if viewport_3d != null and is_instance_valid(viewport_3d):
		return
	viewport_3d = SubViewport.new()
	viewport_3d.name = "TabletopBoard3DViewport"
	viewport_3d.own_world_3d = true
	viewport_3d.transparent_bg = false
	viewport_3d.msaa_3d = Viewport.MSAA_DISABLED
	viewport_3d.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	viewport_3d.use_taa = false
	viewport_3d.use_debanding = false
	viewport_3d.positional_shadow_atlas_size = 0
	viewport_3d.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	viewport_3d.render_target_update_mode = SubViewport.UPDATE_DISABLED
	viewport_3d.size = Vector2i(320, 220)
	add_child(viewport_3d)

	world_root = Node3D.new()
	world_root.name = "TabletopWorld3D"
	viewport_3d.add_child(world_root)

	camera = Camera3D.new()
	camera.name = "BoardCamera"
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.near = 0.1
	camera.far = 140.0
	camera.current = true
	world_root.add_child(camera)

	var rm := RenderingServer.get_current_rendering_method()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = COL_BG
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_sky_contribution = 0.0
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.ambient_light_color = COL_AMBIENT
	# Built-in diffuse_lambert sums sun + ambient in sRGB on gl_compatibility (~3.7% dimmer than linear^(1/2.2)).
	env.ambient_light_energy = 0.72 * (1.08 if rm == "gl_compatibility" else 1.0)
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.glow_enabled = false
	camera.environment = env

	if not _is_headless and rm in ["forward_plus", "gl_compatibility", "mobile"]:
		var post := MeshInstance3D.new()
		post.name = "TabletopOutlinePost"
		var quad := QuadMesh.new()
		quad.size = Vector2(2.0, 2.0)
		post.mesh = quad
		post.extra_cull_margin = 16384.0
		post.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var ink := ShaderMaterial.new()
		ink.shader = OutlinePostShader
		ink.set_shader_parameter("xray_active", false)
		ink.set_shader_parameter("xray_front_cutaway", false)
		ink.set_shader_parameter("indoor_mix", 0.0)
		ink.set_shader_parameter("rain_mix", 0.0)
		ink.set_shader_parameter("mist_far_strength", 0.0)
		ink.set_shader_parameter("mist_basin_strength", 0.0)
		ink.set_shader_parameter("dusk_mix", 0.0)
		ink.set_shader_parameter("night_mix", 0.0)
		ink.set_shader_parameter("hd2d_enabled", false)
		ink.set_shader_parameter("turbo_mode", false)
		post.material_override = ink
		camera.add_child(post)

	var sun := DirectionalLight3D.new()
	sun.name = "WarmTableSun"
	sun.light_color = COL_SUN
	sun.light_energy = 0.78
	sun.shadow_enabled = false
	world_root.add_child(sun)
	sun.look_at_from_position(Vector3(14.0, 22.0, 12.0), Vector3(6.0, 2.0, 6.0), Vector3.UP)

	table_plane = MeshInstance3D.new()
	table_plane.name = "TableClothPlane"
	var cloth_box := BoxMesh.new()
	cloth_box.size = Vector3(96.0, 1.0, 96.0)
	table_plane.mesh = cloth_box
	var cloth_mat := ShaderMaterial.new()
	var cloth_sh := Shader.new()
	cloth_sh.code = TABLE_CLOTH_SHADER_CODE
	cloth_mat.shader = cloth_sh
	table_plane.material_override = cloth_mat
	table_plane.position = Vector3(6.0, -0.52, 6.0)
	table_plane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	world_root.add_child(table_plane)

	board_root = Node3D.new()
	board_root.name = "StaticBoardRoot"
	world_root.add_child(board_root)

	dynamic_root = Node3D.new()
	dynamic_root.name = "DynamicMarkersRoot"
	world_root.add_child(dynamic_root)

	if display_rect == null or not is_instance_valid(display_rect):
		display_rect = TextureRect.new()
		display_rect.name = "BoardDisplayRect"
		display_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		display_rect.stretch_mode = TextureRect.STRETCH_SCALE
		display_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		display_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(display_rect)
	if not _is_headless:
		display_rect.texture = viewport_3d.get_texture()

	if _overlay_ctrl == null or not is_instance_valid(_overlay_ctrl):
		_overlay_ctrl = Control.new()
		_overlay_ctrl.name = "BoardOverlay2D"
		_overlay_ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_overlay_ctrl.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		_overlay_ctrl.draw.connect(_draw_overlay_2d)
		add_child(_overlay_ctrl)

	_update_camera()


func _on_resized() -> void:
	var w := maxi(32, int(roundf(maxf(32.0, size.x - 4.0))))
	var h := maxi(32, int(roundf(maxf(32.0, size.y - 4.0))))
	if display_rect != null and is_instance_valid(display_rect):
		display_rect.position = Vector2(2.0, 2.0)
		display_rect.size = Vector2(float(w), float(h))
	if viewport_3d != null and is_instance_valid(viewport_3d):
		var next_sz := Vector2i(w, h)
		if viewport_3d.size != next_sz:
			viewport_3d.size = next_sz
	if _overlay_ctrl != null and is_instance_valid(_overlay_ctrl):
		_overlay_ctrl.position = Vector2.ZERO
		_overlay_ctrl.size = size
		_overlay_ctrl.queue_redraw()
	_update_camera()
	_request_render()
	queue_redraw()


func _request_render() -> void:
	if _overlay_ctrl != null and is_instance_valid(_overlay_ctrl):
		_overlay_ctrl.queue_redraw()
	if _is_headless or viewport_3d == null or not is_instance_valid(viewport_3d) or not is_visible_in_tree():
		return
	viewport_3d.render_target_update_mode = SubViewport.UPDATE_DISABLED
	viewport_3d.render_target_update_mode = SubViewport.UPDATE_ONCE


func _clear_children(parent_n: Node) -> void:
	if parent_n == null or not is_instance_valid(parent_n):
		return
	for ch in parent_n.get_children():
		parent_n.remove_child(ch)
		ch.queue_free()


static func _safe_color(raw_hex: String, fallback: Color = COL_BRASS) -> Color:
	var s := raw_hex.strip_edges()
	if s.is_empty() or not s.begins_with("#"):
		return fallback
	var c := Color(s)
	if c.r <= 0.04 and c.g <= 0.04 and c.b <= 0.04:
		return fallback
	return c


static func _make_std_mat(col: Color, rough: float = 0.82, unshaded: bool = false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(maxf(col.r, 0.06), maxf(col.g, 0.05), maxf(col.b, 0.05), col.a)
	m.roughness = rough
	if unshaded:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if col.a < 0.99:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m


func set_box_manifest(box: Dictionary, p_catalog: ValleyCatalog = null, p_db: Variant = null) -> Dictionary:
	## Loads a tabletop box (assembled or manifest-only) into the 3D stage.
	## Supports both `voxel_3d` (real woodcraft RLE sketches + instances) and `flat` wooden board.
	if p_catalog != null:
		_catalog = p_catalog
	if p_db != null:
		_db = p_db
	_ensure_scene()
	var board_d: Dictionary = box.get("board", {}) as Dictionary if box.get("board") is Dictionary else {}
	var b_kind := String(board_d.get("kind", "flat")).strip_edges().to_lower()
	if b_kind != "voxel_3d":
		b_kind = "flat"
	var bid := String(box.get("box_id", ""))
	var sk_map: Dictionary = board_d.get("inline_sketches", {}) as Dictionary if board_d.get("inline_sketches") is Dictionary else {}
	var inst_arr: Array = board_d.get("inline_instances", []) as Array if board_d.get("inline_instances") is Array else []
	var stops_arr: Array = board_d.get("stops", []) as Array if board_d.get("stops") is Array else []

	var sig := "%s|%s" % [bid, Schema.compute_hash(board_d)]
	if sig == last_board_signature and not _stops_by_id.is_empty():
		return {
			"ok": true,
			"cached": true,
			"board_kind": board_kind,
			"compiled_sketches": compiled_sketch_count,
			"placed_instances": placed_instance_count,
			"stops": _stop_order.size(),
		}

	last_board_signature = sig
	_board_box_id = bid
	board_kind = b_kind
	compiled_sketch_count = 0
	placed_instance_count = 0
	_compiled_meshes.clear()
	_clear_children(board_root)

	# Parse static stops first so both flat and 3D modes have coordinates immediately
	_stops_by_id.clear()
	_stop_order.clear()
	for sv in stops_arr:
		if not (sv is Dictionary):
			continue
		var sd := sv as Dictionary
		var sid := String(sd.get("id", "")).strip_edges()
		if sid.is_empty():
			continue
		var pos_v := _parse_stop_vec3(sd)
		var tags_out: Array[String] = []
		var raw_tags: Variant = sd.get("default_terrain_tags", sd.get("terrain_tags", sd.get("tags", [])))
		if raw_tags is Array:
			for tv in (raw_tags as Array):
				tags_out.append(String(tv))
		var nbs_out: Array[String] = []
		var raw_nbs: Variant = sd.get("neighbours", sd.get("next", []))
		if raw_nbs is Array:
			for nv in (raw_nbs as Array):
				nbs_out.append(String(nv))
		_stops_by_id[sid] = {
			"id": sid,
			"name": String(sd.get("name", sd.get("label", sid))),
			"pos": pos_v,
			"level": int(sd.get("level", 1)),
			"neighbours": nbs_out,
			"terrain_tags": tags_out,
		}
		_stop_order.append(sid)

	if b_kind == "voxel_3d" and not sk_map.is_empty() and not inst_arr.is_empty():
		_build_voxel_3d_board(sk_map, inst_arr)
	else:
		board_kind = "flat"
		_build_flat_board(board_d)

	_recompute_framing_bounds()
	_update_camera()
	_rebuild_dynamic_overlays()
	_request_render()
	queue_redraw()
	return {
		"ok": true,
		"cached": false,
		"board_kind": board_kind,
		"compiled_sketches": compiled_sketch_count,
		"placed_instances": placed_instance_count,
		"stops": _stop_order.size(),
	}


static func _parse_stop_vec3(sd: Dictionary) -> Vector3:
	if sd.get("pos") is Array and (sd["pos"] as Array).size() >= 3:
		var pa := sd["pos"] as Array
		return Vector3(float(pa[0]), float(pa[1]), float(pa[2]))
	if sd.get("position") is Array and (sd["position"] as Array).size() >= 3:
		var pb := sd["position"] as Array
		return Vector3(float(pb[0]), float(pb[1]), float(pb[2]))
	return Vector3(float(sd.get("x", 0.0)), float(sd.get("y", 0.35)), float(sd.get("z", 0.0)))


func _compile_sketch_mesh(sk_id: String, entry: Dictionary) -> ArrayMesh:
	var dim := int(entry.get("dim", 12))
	var mount_mode := String(entry.get("mount_mode", "ground"))
	var rle := String(entry.get("rle", ""))
	if rle.is_empty() or not (dim in [8, 12]):
		return null
	var cache_key := "%s|%d|%s|%s" % [sk_id, dim, mount_mode, rle]
	if _shared_mesh_cache.has(cache_key):
		var cached := _shared_mesh_cache[cache_key] as ArrayMesh
		_shared_mesh_cache.erase(cache_key)
		_shared_mesh_cache[cache_key] = cached
		return cached
	var cat := _ensure_catalog()
	var cells := W.decode_grid_rle(rle, dim)
	if cells.is_empty():
		return null
	var title := String(entry.get("name", sk_id))
	var data := W.compile_voxel_studio(cat, cells, dim, mount_mode, title, "潮桥工坊", "", _db)
	if not bool(data.get("ok", false)):
		return null
	var pkg := UgcBuilder.build_ugc_package(cat, data["bp"] as Dictionary, 101, {})
	var mesh := pkg.get("mesh", null) as ArrayMesh
	if mesh != null:
		if _shared_mesh_cache.size() >= MAX_SHARED_MESHES:
			_shared_mesh_cache.erase(_shared_mesh_cache.keys()[0])
		_shared_mesh_cache[cache_key] = mesh
	return mesh


func _build_voxel_3d_board(sk_map: Dictionary, inst_arr: Array) -> void:
	var mat := _ensure_wood_material()
	var sk_dims: Dictionary = {}
	var sk_keys := sk_map.keys()
	sk_keys.sort()
	for sk_k in sk_keys:
		var sk_id := String(sk_k)
		var entry: Variant = sk_map[sk_k]
		if not (entry is Dictionary):
			continue
		var ed := entry as Dictionary
		var mesh := _compile_sketch_mesh(sk_id, ed)
		if mesh != null:
			_compiled_meshes[sk_id] = mesh
			sk_dims[sk_id] = int(ed.get("dim", 12))
			compiled_sketch_count += 1

	# Group static sketch instances by sketch_id into MultiMeshInstance3D (e.g. 198 -> 17 draw calls)
	# while preserving movable preview pawns as standalone named MeshInstance3D nodes for live toggling.
	var batched_xforms: Dictionary = {} # ref_id -> Array[Transform3D]
	var batch_order: Array[String] = []
	for inst_v in inst_arr:
		if not (inst_v is Dictionary):
			continue
		var inst := inst_v as Dictionary
		var ref_id := String(inst.get("id", ""))
		if not _compiled_meshes.has(ref_id):
			continue
		var at_v: Variant = inst.get("at", [0.0, 0.0, 0.0])
		if not (at_v is Array) or (at_v as Array).size() < 3:
			continue
		var at := at_v as Array
		var dim := int(sk_dims.get(ref_id, 12))
		var cell_m := W.studio_cell_m(dim)
		var pos_v := Vector3(float(at[0]), float(at[1]), float(at[2]))
		var cs_v: Variant = inst.get("cell_size", 1.0)
		var sc_v: Vector3
		if cs_v is Array and (cs_v as Array).size() >= 3:
			var csa := cs_v as Array
			sc_v = Vector3(float(csa[0]), float(csa[1]), float(csa[2])) / cell_m
		else:
			sc_v = Vector3.ONE * (float(cs_v) / cell_m)
		var yaw_rad := deg_to_rad(float(inst.get("yaw", 0.0)))
		if bool(inst.get("movable", false)):
			var mi := MeshInstance3D.new()
			mi.name = "StaticMovablePreviewPawn"
			mi.mesh = _compiled_meshes[ref_id] as ArrayMesh
			mi.material_override = mat
			mi.position = pos_v
			mi.scale = sc_v
			mi.rotation.y = yaw_rad
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			board_root.add_child(mi)
		else:
			if not batched_xforms.has(ref_id):
				batched_xforms[ref_id] = [] as Array[Transform3D]
				batch_order.append(ref_id)
			var xf := Transform3D(Basis(Vector3.UP, yaw_rad).scaled(sc_v), pos_v)
			(batched_xforms[ref_id] as Array[Transform3D]).append(xf)
		placed_instance_count += 1

	for ref_id in batch_order:
		var xfs: Array[Transform3D] = batched_xforms[ref_id] as Array[Transform3D]
		var mesh_ref := _compiled_meshes[ref_id] as ArrayMesh
		if xfs.size() == 1:
			var mi1 := MeshInstance3D.new()
			mi1.name = "BoardSketch_" + ref_id
			mi1.mesh = mesh_ref
			mi1.material_override = mat
			mi1.transform = xfs[0]
			mi1.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			board_root.add_child(mi1)
		else:
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = mesh_ref
			mm.instance_count = xfs.size()
			for idx in range(xfs.size()):
				mm.set_instance_transform(idx, xfs[idx])
			var mmi := MultiMeshInstance3D.new()
			mmi.name = "BoardBatch_" + ref_id
			mmi.multimesh = mm
			mmi.material_override = mat
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			board_root.add_child(mmi)


func _build_flat_board(board_d: Dictionary) -> void:
	var min_x := 0.0
	var max_x := maxf(4.0, float(board_d.get("grid_w", 8)))
	var min_z := 0.0
	var max_z := maxf(4.0, float(board_d.get("grid_h", 8)))
	if not _stop_order.is_empty():
		var first_p: Vector3 = (_stops_by_id[_stop_order[0]] as Dictionary)["pos"] as Vector3
		min_x = first_p.x
		max_x = first_p.x
		min_z = first_p.z
		max_z = first_p.z
		for sid in _stop_order:
			var sp: Vector3 = (_stops_by_id[sid] as Dictionary)["pos"] as Vector3
			min_x = minf(min_x, sp.x)
			max_x = maxf(max_x, sp.x)
			min_z = minf(min_z, sp.z)
			max_z = maxf(max_z, sp.z)

	var pad := 1.4
	var bw := maxf(4.2, (max_x - min_x) + pad * 2.0)
	var bd := maxf(4.2, (max_z - min_z) + pad * 2.0)
	var cx := (min_x + max_x) * 0.5
	var cz := (min_z + max_z) * 0.5

	# Warm oak board surface
	var slab_mi := MeshInstance3D.new()
	var slab := BoxMesh.new()
	slab.size = Vector3(bw, 0.24, bd)
	slab_mi.mesh = slab
	slab_mi.material_override = _make_std_mat(COL_OAK, 0.86)
	slab_mi.position = Vector3(cx, 0.12, cz)
	slab_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	board_root.add_child(slab_mi)
	placed_instance_count += 1

	# Walnut bevel trim rails
	var trim_mat := _make_std_mat(COL_WALNUT, 0.82)
	var rail_t := 0.22
	for side_z in [cz - bd * 0.5 - rail_t * 0.45, cz + bd * 0.5 + rail_t * 0.45]:
		var rm := MeshInstance3D.new()
		var rb := BoxMesh.new()
		rb.size = Vector3(bw + rail_t * 1.9, 0.30, rail_t)
		rm.mesh = rb
		rm.material_override = trim_mat
		rm.position = Vector3(cx, 0.15, side_z)
		rm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		board_root.add_child(rm)
		placed_instance_count += 1
	for side_x in [cx - bw * 0.5 - rail_t * 0.45, cx + bw * 0.5 + rail_t * 0.45]:
		var rm2 := MeshInstance3D.new()
		var rb2 := BoxMesh.new()
		rb2.size = Vector3(rail_t, 0.30, bd)
		rm2.mesh = rb2
		rm2.material_override = trim_mat
		rm2.position = Vector3(side_x, 0.15, cz)
		rm2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		board_root.add_child(rm2)
		placed_instance_count += 1

	# Connecting walnut inlay lines between neighbour stops
	var drawn_edges: Dictionary = {}
	var edge_mat := _make_std_mat(Color("#8E6542"), 0.85)
	for sid in _stop_order:
		var sd := _stops_by_id[sid] as Dictionary
		var pa: Vector3 = sd["pos"] as Vector3
		for nb in (sd["neighbours"] as Array):
			var nbs := String(nb)
			if not _stops_by_id.has(nbs):
				continue
			var ek := "%s|%s" % [sid, nbs] if sid < nbs else "%s|%s" % [nbs, sid]
			if drawn_edges.has(ek):
				continue
			drawn_edges[ek] = true
			var pb: Vector3 = (_stops_by_id[nbs] as Dictionary)["pos"] as Vector3
			var flat_a := Vector3(pa.x, 0.255, pa.z)
			var flat_b := Vector3(pb.x, 0.255, pb.z)
			var diff := flat_b - flat_a
			var dist := diff.length()
			if dist < 0.05:
				continue
			var bar_mi := MeshInstance3D.new()
			var bar_m := BoxMesh.new()
			bar_m.size = Vector3(0.11, 0.025, dist)
			bar_mi.mesh = bar_m
			bar_mi.material_override = edge_mat
			bar_mi.position = (flat_a + flat_b) * 0.5
			bar_mi.rotation.y = atan2(diff.x, diff.z)
			bar_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			board_root.add_child(bar_mi)
			placed_instance_count += 1

	# Stop inlay discs
	var brass_m := _make_std_mat(COL_BRASS, 0.55)
	var ivory_m := _make_std_mat(COL_IVORY, 0.80)
	for sid2 in _stop_order:
		var sd2 := _stops_by_id[sid2] as Dictionary
		var sp2: Vector3 = sd2["pos"] as Vector3
		var base_y := maxf(0.26, sp2.y)
		sd2["pos"] = Vector3(sp2.x, base_y, sp2.z)
		_stops_by_id[sid2] = sd2

		var rim := MeshInstance3D.new()
		var rc := CylinderMesh.new()
		rc.top_radius = 0.44
		rc.bottom_radius = 0.46
		rc.height = 0.04
		rc.radial_segments = 20
		rim.mesh = rc
		rim.material_override = brass_m
		rim.position = Vector3(sp2.x, base_y - 0.015, sp2.z)
		rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		board_root.add_child(rim)

		var disc := MeshInstance3D.new()
		var dc := CylinderMesh.new()
		dc.top_radius = 0.36
		dc.bottom_radius = 0.36
		dc.height = 0.035
		dc.radial_segments = 20
		disc.mesh = dc
		disc.material_override = ivory_m
		disc.position = Vector3(sp2.x, base_y, sp2.z)
		disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		board_root.add_child(disc)
		placed_instance_count += 1


func _recompute_framing_bounds() -> void:
	if board_kind == "voxel_3d" and _board_box_id == "box_tidebridge_v1":
		_board_center = Vector3(6.0, 3.78, 6.0)
		_board_base_size = 16.8
		if table_plane != null:
			table_plane.position = Vector3(6.0, -0.52, 6.0)
		return
	if _stop_order.is_empty():
		_board_center = Vector3(6.0, 1.0, 6.0)
		_board_base_size = 12.0
		return
	var p0: Vector3 = (_stops_by_id[_stop_order[0]] as Dictionary)["pos"] as Vector3
	var min_v := p0
	var max_v := p0
	for sid in _stop_order:
		var p: Vector3 = (_stops_by_id[sid] as Dictionary)["pos"] as Vector3
		min_v = min_v.min(p)
		max_v = max_v.max(p)
	_board_center = (min_v + max_v) * 0.5
	var span := maxf(max_v.x - min_v.x, max_v.z - min_v.z)
	_board_base_size = clampf(span * 1.48 + 3.4, 7.5, 22.0)
	if table_plane != null:
		table_plane.position = Vector3(_board_center.x, -0.52, _board_center.z)


func apply_tabletop_view(
	view: Dictionary,
	highlight_stops: Array = [],
	highlight_pieces: Array = [],
	selected_piece_uid: String = "",
	selected_stop_id: String = ""
) -> void:
	## Synchronizes live stops, terrain tags, pieces, and legal target highlights from either
	## local IsleTabletopEngine.build_view_for(...) OR Harbor Worker `table_view`.
	_ensure_scene()
	_highlight_stops.clear()
	for hs in highlight_stops:
		var s := String(hs).strip_edges()
		if not s.is_empty():
			_highlight_stops[s] = true
	_highlight_pieces.clear()
	for hp in highlight_pieces:
		var p := String(hp).strip_edges()
		if not p.is_empty():
			_highlight_pieces[p] = true
	_selected_piece_uid = selected_piece_uid.strip_edges()
	_selected_stop_id = selected_stop_id.strip_edges()

	# Merge live stop terrain tags (supports both Godot `board_stops` and Harbor TS `stops`)
	var raw_stops: Array = []
	if view.get("board_stops") is Array:
		raw_stops = view["board_stops"] as Array
	elif view.get("stops") is Array:
		raw_stops = view["stops"] as Array
	for sv in raw_stops:
		if not (sv is Dictionary):
			continue
		var sd := sv as Dictionary
		var sid := String(sd.get("id", "")).strip_edges()
		if sid.is_empty():
			continue
		var tags_arr: Array[String] = []
		var raw_t: Variant = sd.get("terrain_tags", sd.get("tags", []))
		if raw_t is Array:
			for tv in (raw_t as Array):
				tags_arr.append(String(tv))
		if _stops_by_id.has(sid):
			(_stops_by_id[sid] as Dictionary)["terrain_tags"] = tags_arr
		else:
			var nbs_arr: Array[String] = []
			var rn: Variant = sd.get("neighbours", sd.get("next", []))
			if rn is Array:
				for nv in (rn as Array):
					nbs_arr.append(String(nv))
			_stops_by_id[sid] = {
				"id": sid,
				"name": String(sd.get("name", sd.get("label", sid))),
				"pos": _parse_stop_vec3(sd),
				"level": int(sd.get("level", 1)),
				"neighbours": nbs_arr,
				"terrain_tags": tags_arr,
			}
			_stop_order.append(sid)

	# Build seat index map for owner color coding (type-safe against numeric/null wire seat_id!)
	var seat_slot_by_id: Dictionary = {}
	if view.get("seats") is Array:
		var seats_a := view["seats"] as Array
		for si in range(seats_a.size()):
			if seats_a[si] is Dictionary:
				var srec := seats_a[si] as Dictionary
				var raw_sid: Variant = srec.get("seat_id", null)
				var slot_i := int(srec.get("slot_index", int(raw_sid) if (raw_sid is int or raw_sid is float) else si))
				var seat_k := Schema.normalize_seat_key(srec.get("seat_key", raw_sid), slot_i)
				seat_slot_by_id[seat_k] = slot_i

	# Parse live pieces
	_pieces_by_uid.clear()
	_piece_order.clear()
	var pieces_by_stop: Dictionary = {}
	var raw_pieces: Array = view.get("pieces", []) as Array if view.get("pieces") is Array else []
	for pv in raw_pieces:
		if not (pv is Dictionary):
			continue
		var pd := pv as Dictionary
		var puid := String(pd.get("uid", pd.get("id", ""))).strip_edges()
		if puid.is_empty():
			continue
		var sid := String(pd.get("stop_id", "")).strip_edges()
		var arr_s: Array = pieces_by_stop.get(sid, []) as Array
		arr_s.append(puid)
		pieces_by_stop[sid] = arr_s

	for pv2 in raw_pieces:
		if not (pv2 is Dictionary):
			continue
		var pd2 := pv2 as Dictionary
		var puid2 := String(pd2.get("uid", pd2.get("id", ""))).strip_edges()
		if puid2.is_empty():
			continue
		var sid2 := String(pd2.get("stop_id", "")).strip_edges()
		var base_pos := Vector3(6.0, 0.3, 6.0)
		if _stops_by_id.has(sid2):
			base_pos = (_stops_by_id[sid2] as Dictionary)["pos"] as Vector3
		elif pd2.has("x") and pd2.has("z"):
			base_pos = Vector3(float(pd2.get("x", 0.0)), float(pd2.get("y", 0.3)), float(pd2.get("z", 0.0)))
		var cluster: Array = pieces_by_stop.get(sid2, [puid2]) as Array
		var c_idx := cluster.find(puid2)
		var offset := Vector3.ZERO
		if cluster.size() > 1 and c_idx >= 0:
			var ang := TAU * float(c_idx) / float(cluster.size())
			offset = Vector3(cos(ang) * 0.28, 0.0, sin(ang) * 0.28)
		var owner_s := Schema.normalize_seat_key(pd2.get("owner_seat", pd2.get("owner_seat_key", pd2.get("owner_seat_id", null))))
		var slot_i := int(seat_slot_by_id.get(owner_s, 0))
		_pieces_by_uid[puid2] = {
			"uid": puid2,
			"name": String(pd2.get("name", pd2.get("template_id", puid2))),
			"template_id": String(pd2.get("template_id", "")),
			"sketch_id": String(pd2.get("sketch_id", "")),
			"color_hex": String(pd2.get("color_hex", SEAT_RING_HEX[posmod(slot_i, SEAT_RING_HEX.size())])),
			"owner_seat": owner_s,
			"slot_index": slot_i,
			"stop_id": sid2,
			"pos": base_pos + offset,
			"attrs": (pd2.get("attrs", {}) as Dictionary).duplicate(true) if pd2.get("attrs") is Dictionary else {},
		}
		_piece_order.append(puid2)

	# Hide static preview movable pawn when runtime pieces are active
	if board_root != null:
		var preview_p := board_root.get_node_or_null("StaticMovablePreviewPawn")
		if preview_p != null:
			preview_p.visible = _piece_order.is_empty()

	_rebuild_dynamic_overlays()
	_request_render()
	queue_redraw()


func _rebuild_dynamic_overlays() -> void:
	_clear_children(dynamic_root)
	if dynamic_root == null:
		return

	# 1. Stop terrain status rings & clickable target highlight halos
	for sid in _stop_order:
		var sd := _stops_by_id[sid] as Dictionary
		var sp: Vector3 = sd["pos"] as Vector3
		var tags: Array = sd.get("terrain_tags", []) as Array
		var is_hl := _highlight_stops.has(sid)
		var is_sel := (sid == _selected_stop_id)
		var is_blocked := tags.has("high_tide_closed") or tags.has("blocked")

		if is_blocked:
			var blk_mi := MeshInstance3D.new()
			var bm := CylinderMesh.new()
			bm.top_radius = 0.50
			bm.bottom_radius = 0.52
			bm.height = 0.08
			bm.radial_segments = 16
			blk_mi.mesh = bm
			blk_mi.material_override = _make_std_mat(Color(COL_TIDE_BLOCKED.r, COL_TIDE_BLOCKED.g, COL_TIDE_BLOCKED.b, 0.82), 0.55)
			blk_mi.position = sp + Vector3(0.0, 0.04, 0.0)
			blk_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			dynamic_root.add_child(blk_mi)
		elif tags.has("lighthouse") or tags.has("beacon"):
			var lh_mi := MeshInstance3D.new()
			var lm := CylinderMesh.new()
			lm.top_radius = 0.48
			lm.bottom_radius = 0.48
			lm.height = 0.035
			lm.radial_segments = 16
			lh_mi.mesh = lm
			lh_mi.material_override = _make_std_mat(Color(COL_LIGHTHOUSE.r, COL_LIGHTHOUSE.g, COL_LIGHTHOUSE.b, 0.72), 0.45, true)
			lh_mi.position = sp + Vector3(0.0, 0.02, 0.0)
			lh_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			dynamic_root.add_child(lh_mi)

		if is_hl or is_sel:
			var ring_mi := MeshInstance3D.new()
			var rm := TorusMesh.new()
			rm.inner_radius = 0.42
			rm.outer_radius = 0.58 if is_sel else 0.54
			rm.rings = 18
			rm.ring_segments = 8
			ring_mi.mesh = rm
			ring_mi.material_override = _make_std_mat(COL_HIGHLIGHT_SEL if is_sel else COL_HIGHLIGHT_STOP, 0.40, true)
			ring_mi.position = sp + Vector3(0.0, 0.08, 0.0)
			ring_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			dynamic_root.add_child(ring_mi)

	# 2. Runtime pieces (woodcraft compiled sketch mesh OR carved wooden pawn)
	var cam_yaw := float((VIEW_PRESETS[view_idx] as Dictionary)["az"]) + rotation_offset + 14.0
	for puid in _piece_order:
		var pd := _pieces_by_uid[puid] as Dictionary
		var pp: Vector3 = pd["pos"] as Vector3
		var sk_id := String(pd.get("sketch_id", ""))
		var slot_i := int(pd.get("slot_index", 0))
		var seat_col := Color(SEAT_RING_HEX[posmod(slot_i, SEAT_RING_HEX.size())])
		var piece_col := _safe_color(String(pd.get("color_hex", "")), seat_col)
		var is_hl_p := _highlight_pieces.has(puid)
		var is_sel_p := (puid == _selected_piece_uid)

		# Owner seat base ring beneath every piece
		var base_ring := MeshInstance3D.new()
		var br_m := CylinderMesh.new()
		br_m.top_radius = 0.34 if not is_sel_p else 0.40
		br_m.bottom_radius = 0.36 if not is_sel_p else 0.42
		br_m.height = 0.055
		br_m.radial_segments = 18
		base_ring.mesh = br_m
		base_ring.material_override = _make_std_mat(COL_HIGHLIGHT_PIECE if (is_sel_p or is_hl_p) else seat_col, 0.5, is_sel_p or is_hl_p)
		base_ring.position = pp + Vector3(0.0, 0.03, 0.0)
		base_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		dynamic_root.add_child(base_ring)

		if not sk_id.is_empty() and _compiled_meshes.has(sk_id):
			var p_mi := MeshInstance3D.new()
			p_mi.mesh = _compiled_meshes[sk_id] as ArrayMesh
			p_mi.material_override = _ensure_wood_material()
			p_mi.position = pp + Vector3(0.0, 0.05, 0.0)
			var cell_m := W.studio_cell_m(12)
			var u_scale := 0.105 if sk_id == "gull" else 0.095
			p_mi.scale = Vector3.ONE * (u_scale / cell_m)
			p_mi.rotation_degrees.y = cam_yaw
			p_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			dynamic_root.add_child(p_mi)
		else:
			# Hand-turned wooden pawn figurine
			var body_mi := MeshInstance3D.new()
			var body_m := CylinderMesh.new()
			body_m.top_radius = 0.14
			body_m.bottom_radius = 0.24
			body_m.height = 0.62
			body_m.radial_segments = 14
			body_mi.mesh = body_m
			body_mi.material_override = _make_std_mat(piece_col, 0.72)
			body_mi.position = pp + Vector3(0.0, 0.35, 0.0)
			body_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			dynamic_root.add_child(body_mi)

			var head_mi := MeshInstance3D.new()
			var head_m := SphereMesh.new()
			head_m.radius = 0.19
			head_m.height = 0.38
			head_m.radial_segments = 14
			head_m.rings = 8
			head_mi.mesh = head_m
			head_mi.material_override = _make_std_mat(piece_col.lightened(0.12), 0.68)
			head_mi.position = pp + Vector3(0.0, 0.78, 0.0)
			head_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			dynamic_root.add_child(head_mi)


func set_view_preset(idx: int) -> void:
	view_idx = posmod(idx, VIEW_PRESETS.size())
	_update_camera()
	_rebuild_dynamic_overlays()
	_request_render()
	var lbl := String((VIEW_PRESETS[view_idx] as Dictionary)["label"])
	view_preset_changed.emit(view_idx, lbl)
	queue_redraw()


func cycle_view_preset() -> void:
	set_view_preset(view_idx + 1)


func reset_camera() -> void:
	rotation_offset = 0.0
	zoom_factor = 1.0
	set_view_preset(0)


func set_zoom(z: float) -> void:
	zoom_factor = clampf(z, 0.55, 1.50)
	if _overlay_ctrl != null and is_instance_valid(_overlay_ctrl):
		_overlay_ctrl.position = Vector2.ZERO
		_overlay_ctrl.size = size
		_overlay_ctrl.queue_redraw()
	_update_camera()
	_request_render()
	queue_redraw()


func rotate_yaw(delta_deg: float) -> void:
	rotation_offset = wrapf(rotation_offset + delta_deg, -180.0, 180.0)
	_update_camera()
	_rebuild_dynamic_overlays()
	_request_render()
	queue_redraw()


func get_view_preset_label() -> String:
	return String((VIEW_PRESETS[view_idx] as Dictionary)["label"])


func _update_camera() -> void:
	if camera == null or not is_instance_valid(camera):
		return
	var preset := VIEW_PRESETS[view_idx] as Dictionary
	var alt := deg_to_rad(float(preset["alt"]))
	var az := deg_to_rad(float(preset["az"]) + rotation_offset)
	var center := _board_center
	var ortho_sz := _board_base_size * zoom_factor
	if board_kind == "voxel_3d" and _board_box_id == "box_tidebridge_v1":
		center = Vector3(6.0, float(preset["cy"]), 6.0)
		ortho_sz = float(preset["size"]) * zoom_factor
	else:
		var scale_ratio := float(preset["size"]) / 16.8
		ortho_sz = _board_base_size * scale_ratio * zoom_factor

	# Ensure wide/short aspect ratios never clip left/right edges of the board!
	var disp_w := maxf(32.0, size.x - 4.0)
	var disp_h := maxf(32.0, size.y - 4.0)
	var aspect := disp_w / maxf(1.0, disp_h)
	if aspect < 1.15:
		ortho_sz = maxf(ortho_sz, ortho_sz * (1.15 / maxf(0.45, aspect)))

	camera.set_orthogonal(ortho_sz, 0.1, 140.0)
	var offset := Vector3(sin(az) * cos(alt), sin(alt), cos(az) * cos(alt)) * 42.0
	camera.look_at_from_position(center + offset, center, Vector3.UP)


func project_world_to_local(world_pt: Vector3) -> Vector2:
	## Maps a 3D world point cleanly to this Control's local 2D pixel coordinates.
	## Uses analytic orthogonal projection matching Camera3D.KEEP_HEIGHT 1:1 so it works identically
	## in both headless frame-0 verification AND live GPU rendering at 540x360..1320x828!
	if camera == null or not is_instance_valid(camera):
		return Vector2(-999.0, -999.0)
	var disp_pos := display_rect.position if (display_rect != null and is_instance_valid(display_rect)) else Vector2(2.0, 2.0)
	var disp_sz := display_rect.size if (display_rect != null and is_instance_valid(display_rect) and display_rect.size.x >= 16.0) else Vector2(maxf(32.0, size.x - 4.0), maxf(32.0, size.y - 4.0))
	if not _is_headless and viewport_3d != null and viewport_3d.size.x >= 16 and viewport_3d.size.y >= 16:
		var vp_pt := camera.unproject_position(world_pt)
		var sx := disp_sz.x / float(viewport_3d.size.x)
		var sy := disp_sz.y / float(viewport_3d.size.y)
		return disp_pos + Vector2(vp_pt.x * sx, vp_pt.y * sy)
	var cam_local := camera.transform.affine_inverse() * world_pt
	var half_h := maxf(0.01, camera.size * 0.5)
	var aspect := disp_sz.x / maxf(1.0, disp_sz.y)
	var half_w := half_h * aspect
	var ndc_x := cam_local.x / half_w
	var ndc_y := cam_local.y / half_h
	return disp_pos + Vector2((ndc_x * 0.5 + 0.5) * disp_sz.x, (0.5 - ndc_y * 0.5) * disp_sz.y)


func locate_stop_screen_pos(stop_id: String) -> Vector2:
	if not _stops_by_id.has(stop_id):
		return Vector2(-999.0, -999.0)
	var sp: Vector3 = (_stops_by_id[stop_id] as Dictionary)["pos"] as Vector3
	return project_world_to_local(sp)


func locate_piece_screen_pos(piece_uid: String) -> Vector2:
	if not _pieces_by_uid.has(piece_uid):
		return Vector2(-999.0, -999.0)
	var pp: Vector3 = (_pieces_by_uid[piece_uid] as Dictionary)["pos"] as Vector3
	return project_world_to_local(pp + Vector3(0.0, 0.42, 0.0))


func pick_at_local_pos(local_pos: Vector2) -> Dictionary:
	var hit_rad := clampf(minf(size.x, size.y) * 0.095, 16.0, 34.0)
	var best_piece := ""
	var best_piece_d := hit_rad
	for puid in _piece_order:
		var pt := locate_piece_screen_pos(puid)
		var d := pt.distance_to(local_pos)
		if d < best_piece_d:
			best_piece_d = d
			best_piece = puid

	var best_stop := ""
	var best_stop_d := hit_rad
	for sid in _stop_order:
		var pt2 := locate_stop_screen_pos(sid)
		var d2 := pt2.distance_to(local_pos)
		if d2 < best_stop_d:
			best_stop_d = d2
			best_stop = sid

	# When stops are actively highlighted as move/card targets, prefer a highlighted stop on overlap!
	if not best_stop.is_empty() and _highlight_stops.has(best_stop) and not _highlight_pieces.has(best_piece):
		var sd := _stops_by_id[best_stop] as Dictionary
		return {"kind": "stop", "id": best_stop, "label": String(sd.get("name", best_stop)), "dist": best_stop_d}
	if not best_piece.is_empty() and (best_stop.is_empty() or best_piece_d <= best_stop_d * 1.15 or _highlight_pieces.has(best_piece)):
		var pd := _pieces_by_uid[best_piece] as Dictionary
		return {"kind": "piece", "id": best_piece, "label": String(pd.get("name", best_piece)), "dist": best_piece_d}
	if not best_stop.is_empty():
		var sd2 := _stops_by_id[best_stop] as Dictionary
		return {"kind": "stop", "id": best_stop, "label": String(sd2.get("name", best_stop)), "dist": best_stop_d}
	return {}


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			_dragging_orbit = mb.pressed
			accept_event()
			return
		if mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			set_zoom(zoom_factor * 0.90)
			accept_event()
			return
		if mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			set_zoom(zoom_factor * 1.10)
			accept_event()
			return
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			var hit := pick_at_local_pos(mb.position)
			if not hit.is_empty():
				if String(hit["kind"]) == "piece":
					piece_clicked.emit(String(hit["id"]))
				else:
					stop_clicked.emit(String(hit["id"]))
			accept_event()
			return
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _dragging_orbit:
			if (mm.button_mask & MOUSE_BUTTON_MASK_RIGHT) == 0:
				_dragging_orbit = false
			else:
				rotate_yaw(mm.relative.x * 0.35)
				accept_event()
				return
		var hit_m := pick_at_local_pos(mm.position)
		var nk := String(hit_m.get("kind", ""))
		var nid := String(hit_m.get("id", ""))
		var nlbl := String(hit_m.get("label", ""))
		if nk != _hover_kind or nid != _hover_id:
			_hover_kind = nk
			_hover_id = nid
			_hover_label = nlbl
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if not nid.is_empty() else Control.CURSOR_ARROW
			if _overlay_ctrl != null and is_instance_valid(_overlay_ctrl):
				_overlay_ctrl.queue_redraw()
			queue_redraw()


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	if r.size.x < 8.0 or r.size.y < 8.0:
		return
	draw_rect(r, COL_BG, true)


func _draw_overlay_2d() -> void:
	if _overlay_ctrl == null:
		return
	var ci := _overlay_ctrl
	var r := Rect2(Vector2.ZERO, size)
	if r.size.x < 8.0 or r.size.y < 8.0:
		return
	# Crisp Millennium recessed bezel around 3D stage (zero pure black!)
	M._draw_round_box(ci, r, Color(0, 0, 0, 0), M.COL_LINE, 2, 4)

	# 2D crisp highlight rings + stop tags projected accurately over the 3D SubViewport
	for sid in _stop_order:
		var is_hl := _highlight_stops.has(sid)
		var is_sel := (sid == _selected_stop_id)
		var is_hov := (_hover_kind == "stop" and _hover_id == sid)
		if is_hl or is_sel or is_hov:
			var pt := locate_stop_screen_pos(sid)
			if r.grow(-6.0).has_point(pt):
				var rad := 10.0 if size.x < 340.0 else 13.0
				var fill_c := COL_HIGHLIGHT_SEL if is_sel else (COL_HIGHLIGHT_STOP if is_hl else COL_BRASS)
				M.draw_pixel_ring(ci, pt, rad, 2.0, fill_c, M.COL_INK_DEEP)

	for puid in _piece_order:
		var is_hl_p := _highlight_pieces.has(puid)
		var is_sel_p := (puid == _selected_piece_uid)
		var is_hov_p := (_hover_kind == "piece" and _hover_id == puid)
		if is_hl_p or is_sel_p or is_hov_p:
			var pt_p := locate_piece_screen_pos(puid)
			if r.grow(-6.0).has_point(pt_p):
				var rad_p := 11.0 if size.x < 340.0 else 14.0
				M.draw_pixel_ring(ci, pt_p, rad_p, 2.0, COL_HIGHLIGHT_PIECE if (is_sel_p or is_hl_p) else COL_BRASS, M.COL_INK_DEEP)

	# Subtle bottom-left hover tooltip pill (Zpix 12px, strictly clamped inside stage)
	if not _hover_label.is_empty():
		var f := M.get_body_font()
		if f != null:
			var prefix := "棋子：" if _hover_kind == "piece" else "落子位："
			var txt := prefix + _hover_label
			var pw := clampf(M.measure_text_px(txt, 12) + 14.0, 56.0, maxf(64.0, size.x - 16.0))
			var ph := 20.0
			var pr := Rect2(8.0, size.y - ph - 8.0, pw, ph)
			M._draw_round_box(ci, pr, COL_HOVER_PILL_BG, COL_HOVER_PILL_BD, 1, 4)
			M.draw_text(ci, f, Vector2(pr.position.x + 7.0, M.text_baseline_y(pr.position.y, pr.size.y, 12)), M.fit_text_px(txt, pw - 14.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
