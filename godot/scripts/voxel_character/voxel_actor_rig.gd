extends Node3D
class_name VoxelActorRig
## Mai Valley Voxel Character · Live 3D Layered Voxel Skeleton, Parametric Wardrobe, Hair Collision Avoidance & Game Animation Rig.
const Patch = preload("res://scripts/voxel_character/voxel_patch_mesh.gd")
const P = preload("res://scripts/voxel_character/voxel_patterns.gd")
const Wardrobe = preload("res://scripts/voxel_character/voxel_wardrobe.gd")
const PaintShader = preload("res://shaders/voxel_character.gdshader")
const OcclusionShader = preload("res://shaders/voxel_occlusion.gdshader")
const U := Patch.UNIT_M
const FRONT_HEAD_YAW_DEG := 12.0


static func pixel_heading_deg(raw_deg: float) -> float:
	## Render game locomotion on stable 8-way voxel headings. Movement and
	## camera-facing state remain continuous outside this display orientation.
	var wrapped := wrapf(raw_deg, -180.0, 180.0)
	var a := absf(wrapped)
	var sgn := -1.0 if wrapped < 0.0 else 1.0
	if a <= 22.5:
		return 0.0
	if a <= 67.5:
		return sgn * 36.0
	if a <= 112.5:
		return sgn * 68.0
	if a <= 157.5:
		return sgn * 135.0
	return sgn * 180.0

var root_pelvis: Node3D
var torso_pivot: Node3D
var head_pivot: Node3D
var locks_rig: Node3D
var clip_socket: Node3D
var crown_attachment_socket: Node3D
var glasses_socket: Node3D
var prop_socket: Node3D
var joints: Dictionary = {}
var body_meshes: Dictionary = {}
var clothes: Dictionary = {}
var curtains: Dictionary = {}
var mats: Dictionary = {}
var occ_mats: Dictionary = {}
var maps: Dictionary = {}
var metrics: Dictionary = P.body_metrics(0)
var expression := 2
var closed := false
var blink_clock := 0.0
var editing_face := false
var painting_mode := false
var solid := ShaderMaterial.new()
var solid_occ: ShaderMaterial = null
var surfaces: Array = []
var book: Variant = null
var isolated := ""
var mode := 0
var clock := 0.0
var walk := 0.0
var seat := 0.0
var lift: Array[float] = [0.0, 0.0]
var side_locks: Array = []
var front_locks: Array = []
var braid_locks: Array = []

var _initialized := false
var _cast_shadow_enabled := true
var _occlusion_enabled := false
var _occlusion_floor_y := 0.0
var _local_aabb_min := Vector3(-0.78, -0.22, -0.78)
var _local_aabb_max := Vector3(0.78, 2.75, 0.78)
var _pixel_perfect_enabled := true
var _pixel_pitch_deg := -28.5
var _night_ambient_floor := Color(0.95, 0.95, 0.98, 1.0)
var _swim_waterline_uv := 1.0
var _swim_waterline_world_y := -999.0
var _swim_submerge_mix := 0.0
var _game_walk_blend := 0.0
var _game_seat_blend := 0.0
var _game_swim_blend := 0.0
var _game_lie_blend := 0.0
var _game_clock := 0.0
var _game_yaw_initialized := false
var _game_yaw_rad := 0.0
var _game_prof_head_yaw := 0.0
var _game_gaze_yaw := 0.0
var _game_gaze_pitch := 0.0
var _last_turn_sign := 1.0
var _active_hair_batch: Variant = null
var _active_hair_parent: Node3D = null
var _active_side_batch_r: Variant = null
var _active_side_batch_l: Variant = null
var _active_front_batch_r: Variant = null
var _active_front_batch_l: Variant = null
var _active_solid_batch: Variant = null
var _active_solid_parent: Node3D = null
var _shared_tex_key: String = ""
var _owns_textures: bool = true

# Bounded read-only GPU ImageTexture flyweight pool for Harbor peers / shared immutable books (zero duplicate VRAM textures!).
const MAX_SHARED_TEX_BUNDLES: int = 48
static var _shared_tex_bundles: Dictionary = {} # key -> {layers: Dictionary, skin_bare, skin_open, skin_closed}
static var _shared_tex_lru: Array[String] = []
var _react_kind: String = ""
var _react_t: float = 0.0
var _react_dur: float = 0.0
var _pet_tears: Array[MeshInstance3D] = []
var _skin_tex_open: ImageTexture = null
var _skin_tex_closed: ImageTexture = null
var _skin_tex_bare: ImageTexture = null
var _has_snap_origin := false
var _last_snap_origin := Vector3.ZERO
var _last_snap_enabled := true
var _has_occ_xform := false
var _last_occ_xform := Transform3D.IDENTITY
var _last_occ_floor_y := -99999.0
var _last_occ_aabb_min := Vector3.ZERO
var _last_occ_aabb_max := Vector3.ZERO
var _last_hair_lift_r := -1.0
var _last_hair_lift_l := -1.0

## Keep the alpha-backed hair shells just outside the head's voxel faces.
## 0.003u was below a stable depth-buffer step at oblique 1:1 views.
const HAIR_SHELL_OFFSET_U := 0.10
const CROWN_CAP_CENTER_Y_U := 8.32
const CROWN_CAP_HEIGHT_U := 0.36
const CROWN_CAP_BOTTOM_Y_U := CROWN_CAP_CENTER_Y_U - CROWN_CAP_HEIGHT_U * 0.5

const ATLAS_SIZE := Vector2i(128, 256)
const ATLAS_SIZE_F := Vector2(128.0, 256.0)
const ATLAS_OFFSETS := {
	"skin": Vector2i(0, 0),
	"top": Vector2i(0, 68),
	"hair": Vector2i(0, 104),
	"shoes": Vector2i(0, 132),
	"hat": Vector2i(64, 0),
	"back": Vector2i(64, 76),
	"bottom": Vector2i(64, 116),
}

var runtime_bone_batch_enabled := false
var _atlas_mat: ShaderMaterial = null
var _atlas_occ_mat: ShaderMaterial = null
var _atlas_tex_open: ImageTexture = null
var _atlas_tex_closed: ImageTexture = null
var _runtime_batched_nodes: Array[MeshInstance3D] = []


func _make_bone(parent: Node3D, title: String, pos: Vector3) -> Node3D:
	var joint := Node3D.new()
	joint.name = title
	joint.position = pos
	parent.add_child(joint)
	return joint


func _clear_children(node: Node3D) -> void:
	for child in node.get_children():
		child.free()


static func _local_xf_u(pos_u: Vector3, rot_deg: Vector3) -> Transform3D:
	if rot_deg == Vector3.ZERO:
		return Transform3D(Basis.IDENTITY, pos_u * U)
	return Transform3D(Basis.from_euler(rot_deg * (PI / 180.0), EULER_ORDER_YXZ), pos_u * U)


func _add_solid_cuboid(parent: Node3D, title: String, sz: Vector3, hex_c: String, pos: Vector3, rot := Vector3.ZERO) -> MeshInstance3D:
	var keep_named := title.begins_with("TopBun") or title.begins_with("Ahoge")
	if not keep_named and _active_solid_batch != null and parent == _active_solid_parent:
		(_active_solid_batch as Patch).box(Vector3.ZERO, sz, title, Color(hex_c), Rect2i(), _local_xf_u(pos, rot))
		return null
	var builder := Patch.new("")
	builder.box(Vector3.ZERO, sz, title, Color(hex_c))
	var m := builder.attach(parent, solid, title)
	m.position = pos * U
	m.rotation_degrees = rot
	return m


func setup(data: Variant) -> void:
	if _initialized:
		apply_book(data)
		return
	_initialized = true
	book = data
	solid.shader = PaintShader
	solid.set_shader_parameter("solid", true)
	var shared_key := _resolve_shared_tex_key(book)
	if not shared_key.is_empty():
		var bundle := _get_or_build_shared_tex_bundle(shared_key, book)
		_shared_tex_key = shared_key
		_owns_textures = false
		var b_layers: Dictionary = bundle["layers"] as Dictionary
		for layer: String in P.SIZES:
			if layer == "face":
				continue
			var mat := ShaderMaterial.new()
			mat.shader = PaintShader
			mats[layer] = mat
			maps[layer] = b_layers[layer]
			mat.set_shader_parameter("paint", maps[layer])
		_skin_tex_bare = bundle["skin_bare"] as ImageTexture
		_skin_tex_open = bundle["skin_open"] as ImageTexture
		_skin_tex_closed = bundle["skin_closed"] as ImageTexture
		maps["skin"] = _skin_tex_open
		(mats["skin"] as ShaderMaterial).set_shader_parameter("paint", _skin_tex_open)
		_atlas_tex_open = bundle.get("atlas_open", null) as ImageTexture
		_atlas_tex_closed = bundle.get("atlas_closed", null) as ImageTexture
		if runtime_bone_batch_enabled:
			_ensure_atlas_material()
	else:
		_shared_tex_key = ""
		_owns_textures = true
		for layer: String in P.SIZES:
			if layer == "face":
				continue
			var mat := ShaderMaterial.new()
			mat.shader = PaintShader
			mats[layer] = mat
			maps[layer] = ImageTexture.create_from_image(book.images[layer])
			mat.set_shader_parameter("paint", maps[layer])
	root_pelvis = _make_bone(self, "Pelvis", Vector3.ZERO)
	torso_pivot = _make_bone(root_pelvis, "Torso", Vector3(0.0, 3.2, 0.0) * U)
	head_pivot = _make_bone(root_pelvis, "Head", Vector3(0.0, 8.0, 0.0) * U)
	joints = {"头部": head_pivot, "躯干": torso_pivot, "body": torso_pivot}
	for k in 2:
		var side: String = ["右", "左"][k]
		var s := float(k * 2 - 1)
		joints[side + "臂"] = _make_bone(torso_pivot, side + "臂", Vector3(s * 2.95, 4.08, 0.08) * U)
		joints[side + "手"] = _make_bone(joints[side + "臂"], side + "手", Vector3(0.0, -1.76, 0.0) * U)
		joints[side + "腿"] = _make_bone(root_pelvis, side + "腿", Vector3(1.4 * s, 3.2, 0.0) * U)
	prop_socket = _make_bone(joints["右手"], "PropSocket", Vector3(0.0, -2.29, 1.15) * U)
	body("头部", Vector3(8.0, 8.0, 8.0), Vector3(0.0, 4.0, 0.0))
	for part: String in P.PARTS:
		if part == "发束":
			continue
		curtains[part] = _make_bone(head_pivot, part, Vector3.ZERO)
	locks_rig = _make_bone(head_pivot, "Locks", Vector3.ZERO)
	clip_socket = _make_bone(head_pivot, "Clip", Vector3(-3.45, 6.17, 4.94) * U)
	glasses_socket = _make_bone(head_pivot, "Glasses", Vector3(0.0, 2.41, 4.28) * U)
	crown_attachment_socket = _make_bone(head_pivot, "Crown", Vector3(0.0, 8.0, 0.0) * U)
	joints["hat"] = _make_bone(crown_attachment_socket, "Hat", Vector3.ZERO)
	_apply_shader_uniforms_to_all()
	refresh()
	pose(0.0)


func apply_book(data: Variant) -> void:
	if not _initialized:
		setup(data)
		return
	book = data
	refresh()


func body(part: String, sz: Vector3, off: Vector3) -> void:
	if body_meshes.has(part) and is_instance_valid(body_meshes[part]):
		(body_meshes[part] as Node).free()
	var builder := Patch.new("skin")
	builder.box(off, sz, part)
	var m := builder.attach(joints[part], mats["skin"], part + "Skin")
	(joints[part] as Node3D).move_child(m, 0)
	body_meshes[part] = m


func apply_proportions() -> void:
	metrics = P.body_metrics(int(book.settings.get("ratio", 0)))
	var leg_h: float = float(metrics["leg_h"])
	var torso_h: float = float(metrics["torso_h"])
	var uh: float = float(metrics["upper_arm_h"])
	var lh: float = float(metrics["lower_arm_h"])
	torso_pivot.position = Vector3(0.0, leg_h, 0.0) * U
	head_pivot.position = Vector3(0.0, float(metrics["body_h"]), 0.0) * U
	for k in 2:
		var side: String = ["右", "左"][k]
		var s := float(k * 2 - 1)
		(joints[side + "臂"] as Node3D).position = Vector3(s * 2.95, float(metrics["shoulder_y"]), 0.08) * U
		(joints[side + "手"] as Node3D).position = Vector3(0.0, float(metrics["elbow_y"]), 0.0) * U
		(joints[side + "腿"] as Node3D).position = Vector3(1.4 * s, leg_h, 0.0) * U
		body(side + "臂", Vector3(1.86, uh, 1.86), Vector3(0.0, -uh * 0.48, 0.0))
		body(side + "手", Vector3(1.95, lh, 1.95), Vector3(0.0, -lh * 0.49, 0.0))
		body(side + "腿", Vector3(2.09, leg_h - 0.02, 2.15), Vector3(0.0, -(leg_h - 0.02) * 0.5, 0.0))
	prop_socket.position = Vector3(0.0, float(metrics["prop_y"]), 1.15) * U
	body("躯干", Vector3(4.85, torso_h - 0.04, 2.95), Vector3(0.0, (torso_h - 0.04) * 0.5, 0.0))


func refresh(key := "") -> void:
	if not _initialized or book == null:
		return
	if not _runtime_batched_nodes.is_empty():
		_clear_runtime_bone_batches()
		key = ""
	if key in ["", "ratio"]:
		if not body_meshes.has("头部") or not is_instance_valid(body_meshes["头部"]):
			body("头部", Vector3(8.0, 8.0, 8.0), Vector3(0.0, 4.0, 0.0))
		apply_proportions()
	var want_shared_key := _resolve_shared_tex_key(book) if key.is_empty() else ""
	if key.is_empty() and not want_shared_key.is_empty():
		var bundle := _get_or_build_shared_tex_bundle(want_shared_key, book)
		_shared_tex_key = want_shared_key
		_owns_textures = false
		var b_layers: Dictionary = bundle["layers"] as Dictionary
		for layer: String in P.MATERIALS:
			if b_layers.has(layer):
				maps[layer] = b_layers[layer]
				(mats[layer] as ShaderMaterial).set_shader_parameter("paint", maps[layer])
				if occ_mats.has(layer):
					(occ_mats[layer] as ShaderMaterial).set_shader_parameter("paint", maps[layer])
		_skin_tex_bare = bundle["skin_bare"] as ImageTexture
		_skin_tex_open = bundle["skin_open"] as ImageTexture
		_skin_tex_closed = bundle["skin_closed"] as ImageTexture
		_atlas_tex_open = bundle.get("atlas_open", null) as ImageTexture
		_atlas_tex_closed = bundle.get("atlas_closed", null) as ImageTexture
		_apply_eye_texture()
	else:
		if not _owns_textures:
			_detach_shared_textures()
		for layer: String in P.MATERIALS:
			if key.is_empty() or key == "ratio" or key == layer or (layer == "hair" and key in P.HAIR_SLOTS):
				(maps[layer] as ImageTexture).update(book.images[layer])
	for layer: String in Wardrobe.EMPTY:
		if not key.is_empty() and key != "ratio" and key != layer:
			continue
		for old in clothes.get(layer, []):
			if is_instance_valid(old):
				(old as Node).free()
		clothes[layer] = []
		if layer == "hat":
			var beret: bool = int(book.settings.get("hat", 0)) == 1
			# Seat beret snugly on back-top crown pushed slightly back-right so front view shows a cute crescent over fluffy hair!
			(joints["hat"] as Node3D).position = Vector3(0.18, -0.45, -0.42) * U if beret else Vector3.ZERO
			(joints["hat"] as Node3D).rotation_degrees = Vector3(-11.0, 0.0, -8.5) if beret else Vector3.ZERO
		var bone_batches: Dictionary = {}
		var bone_order: Array[String] = []
		for item: Array in Wardrobe.pieces(layer, int(book.settings.get(layer, 0)), metrics):
			var b_key := String(item[0])
			if not bone_batches.has(b_key):
				bone_batches[b_key] = Patch.new(layer)
				bone_order.append(b_key)
			var rot_d: Vector3 = (item[4] as Vector3) if item.size() > 4 else Vector3.ZERO
			(bone_batches[b_key] as Patch).box(Vector3.ZERO, item[2] as Vector3, String(item[1]), Color.WHITE, Rect2i(), _local_xf_u(item[3] as Vector3, rot_d))
		for b_key in bone_order:
			var obj := (bone_batches[b_key] as Patch).attach(joints[b_key] as Node3D, mats[layer], layer + "_" + b_key)
			if obj != null:
				(clothes[layer] as Array).append(obj)
	if key in ["", "hair", "hat"] or key in P.HAIR_SLOTS:
		for part: String in curtains:
			if key in ["", "hair"] or key == P.hair_slot(part) or (key == "hat" and part == "头顶"):
				build_hair(part)
	if key in ["", "hair", "locks"]:
		_clear_children(locks_rig)
		braid_locks.clear()
		_last_hair_lift_r = -1.0
		_last_hair_lift_l = -1.0
		_active_hair_batch = Patch.new("hair")
		_active_hair_parent = locks_rig
		_active_solid_batch = Patch.new("")
		_active_solid_parent = locks_rig
		locks(int(book.settings.get("locks", 0)))
		(_active_hair_batch as Patch).attach(locks_rig, mats["hair"], "LocksStatic")
		(_active_solid_batch as Patch).attach(locks_rig, solid, "LocksSolid")
		_active_hair_batch = null
		_active_hair_parent = null
		_active_solid_batch = null
		_active_solid_parent = null
	if key in ["", "pin"]:
		var pin: int = int(book.settings.get("pin", 0))
		var gid_use: String = String(book.glasses_id) if pin >= 2 else "none"
		if pin >= 2 and gid_use.is_empty():
			gid_use = "glasses_round"
		var cid_use: String = String(book.clip_id) if (pin % 2) == 1 else "none"
		var cdye_use: String = String(book.clip_dye) if (pin % 2) == 1 else ""
		_rebuild_accessory_slots(gid_use, cid_use, cdye_use)
	if key in ["", "face", "skin", "ratio"]:
		if _owns_textures or _skin_tex_open == null or key in ["face", "skin"]:
			compose_face()
		else:
			_apply_eye_texture()
	elif _owns_textures and runtime_bone_batch_enabled:
		_rebuild_owned_atlas_textures()
	if runtime_bone_batch_enabled and not painting_mode and isolated.is_empty():
		_rebuild_runtime_bone_batches()
	reindex()


static func _is_fx_surface(item: MeshInstance3D) -> bool:
	if item == null:
		return true
	if bool(item.get_meta("is_fx", false)):
		return true
	var n_low := String(item.name).to_lower()
	return "tear_drop" in n_low or "pettear" in n_low


func reindex() -> void:
	var raw_nodes := find_children("*", "MeshInstance3D", true, false)
	surfaces = []
	for node_v in raw_nodes:
		var mi := node_v as MeshInstance3D
		if mi != null and is_instance_valid(mi) and not _is_fx_surface(mi) and mi not in _pet_tears:
			surfaces.append(mi)
	show_layers()
	_recompute_local_aabb()
	if _occlusion_enabled:
		var occ_created := _ensure_occlusion_materials()
		_sync_occlusion_xform(true)
		if occ_created:
			_sync_pixel_snap_origin(true)
	_sync_surface_render_flags()


func _recompute_local_aabb() -> void:
	# Compute occlusion AABB in rest pose so mid-seat refresh() never bakes seated leg rotations into standing bounds.
	var saved_rots: Array = []
	for j_node in [root_pelvis, torso_pivot, head_pivot]:
		if j_node != null and is_instance_valid(j_node):
			saved_rots.append([j_node, j_node.basis])
			j_node.basis = Basis.IDENTITY
	for j_key in ["右臂", "左臂", "右手", "左手", "右腿", "左腿"]:
		var jn := joints.get(j_key, null) as Node3D
		if jn != null and is_instance_valid(jn):
			saved_rots.append([jn, jn.basis])
			jn.basis = Basis.IDENTITY

	var has_any := false
	var acc := AABB()
	var ref_root: Node3D = root_pelvis if (root_pelvis != null and is_instance_valid(root_pelvis)) else self
	for item_v in surfaces:
		var item := item_v as MeshInstance3D
		if item == null or not is_instance_valid(item) or not item.visible or item.mesh == null or _is_fx_surface(item):
			continue
		var cur: Node3D = item
		var rel_xf := Transform3D.IDENTITY
		while cur != null and cur != ref_root and cur != self:
			rel_xf = cur.transform * rel_xf
			cur = cur.get_parent() as Node3D
		var box := rel_xf * item.mesh.get_aabb()
		if not has_any:
			acc = box
			has_any = true
		else:
			acc = acc.merge(box)
	for pair_r in saved_rots:
		(pair_r[0] as Node3D).basis = pair_r[1] as Basis
	if has_any:
		_local_aabb_min = Vector3(acc.position.x - 0.24, minf(acc.position.y - 0.24, -0.26), acc.position.z - 0.26)
		_local_aabb_max = Vector3(acc.end.x + 0.24, acc.end.y + 0.22, acc.end.z + 0.34)
	else:
		_local_aabb_min = Vector3(-0.84, -0.26, -0.84)
		_local_aabb_max = Vector3(0.84, 2.85, 0.92)
	_has_occ_xform = false


func show_layers() -> void:
	var hide_crown: bool = int(book.settings.get("hat", 0)) in P.FULL_CROWN_HATS and isolated.is_empty()
	var is_full_dress: bool = int(book.settings.get("top", 0)) in P.FULL_DRESS_TOPS and isolated.is_empty()
	for item_v in surfaces:
		var item := item_v as MeshInstance3D
		if item == null or not is_instance_valid(item) or _is_fx_surface(item):
			continue
		var key := String(item.get_meta("sheet", ""))
		if key == "_atlas" and isolated.is_empty():
			item.visible = true
			continue
		item.visible = (isolated.is_empty() or key == "skin" or key == isolated or (isolated == "hair" and locks_rig.is_ancestor_of(item)))
		if key == "bottom" and is_full_dress:
			item.visible = false
		var nm := String(item.name)
		if (nm == "CrownCap" or nm.begins_with("Ahoge") or nm.begins_with("TopBun")) and hide_crown:
			item.visible = false
	if _skin_tex_open == null:
		compose_face()
	else:
		_apply_eye_texture()


func set_expression(value: int) -> void:
	expression = value
	blink_clock = 0.0
	closed = (value == 1)
	_apply_eye_texture()


func set_blink(is_blinking: bool) -> void:
	if closed == is_blinking:
		return
	closed = is_blinking
	_apply_eye_texture()


func _apply_eye_texture() -> void:
	if not mats.has("skin"):
		return
	if _skin_tex_open == null:
		compose_face()
		return
	var target_tex: ImageTexture = _skin_tex_bare if isolated == "skin" else (_skin_tex_closed if closed else _skin_tex_open)
	if target_tex == null:
		return
	if maps.get("skin") != target_tex:
		maps["skin"] = target_tex
		(mats["skin"] as ShaderMaterial).set_shader_parameter("paint", target_tex)
		if occ_mats.has("skin"):
			(occ_mats["skin"] as ShaderMaterial).set_shader_parameter("paint", target_tex)
	if _atlas_mat != null:
		var target_atlas: ImageTexture = _atlas_tex_closed if closed else _atlas_tex_open
		if target_atlas != null:
			_atlas_mat.set_shader_parameter("paint", target_atlas)
			if _atlas_occ_mat != null:
				_atlas_occ_mat.set_shader_parameter("paint", target_atlas)


static func _update_or_create_tex(existing: ImageTexture, img: Image) -> ImageTexture:
	if existing != null and existing.get_width() == img.get_width() and existing.get_height() == img.get_height():
		existing.update(img)
		return existing
	return ImageTexture.create_from_image(img)


static func _resolve_shared_tex_key(p_book: Variant) -> String:
	if p_book is Object and (p_book as Object).has_meta("_shared_tex_key"):
		return String((p_book as Object).get_meta("_shared_tex_key", "")).strip_edges()
	return ""


static func _get_or_build_shared_tex_bundle(skey: String, p_book: Variant) -> Dictionary:
	if _shared_tex_bundles.has(skey):
		_shared_tex_lru.erase(skey)
		_shared_tex_lru.append(skey)
		return _shared_tex_bundles[skey] as Dictionary
	var b_layers: Dictionary = {}
	for layer: String in P.SIZES:
		if layer == "face":
			continue
		b_layers[layer] = ImageTexture.create_from_image(p_book.images[layer])
	var bare_skin: Image = p_book.images["skin"] as Image
	var face_img: Image = p_book.images["face"] as Image
	var head_pos: Vector2i = P.rect("skin", "头部").position
	var open_img: Image = bare_skin.duplicate() as Image
	open_img.blend_rect(face_img, P.rect("face", "睁眼"), head_pos)
	var closed_img: Image = bare_skin.duplicate() as Image
	closed_img.blend_rect(face_img, P.rect("face", "闭眼"), head_pos)
	var atlas_pair := _compose_atlas_images(p_book.images, open_img, closed_img)
	var bundle := {
		"layers": b_layers,
		"skin_bare": ImageTexture.create_from_image(bare_skin),
		"skin_open": ImageTexture.create_from_image(open_img),
		"skin_closed": ImageTexture.create_from_image(closed_img),
		"atlas_open": ImageTexture.create_from_image(atlas_pair[0] as Image),
		"atlas_closed": ImageTexture.create_from_image(atlas_pair[1] as Image),
	}
	if _shared_tex_bundles.size() >= MAX_SHARED_TEX_BUNDLES and not _shared_tex_lru.is_empty():
		var evict_k: String = String(_shared_tex_lru.pop_front())
		_shared_tex_bundles.erase(evict_k)
	_shared_tex_bundles[skey] = bundle
	_shared_tex_lru.append(skey)
	return bundle


func _detach_shared_textures() -> void:
	if _owns_textures or book == null:
		return
	_owns_textures = true
	_shared_tex_key = ""
	for layer: String in P.SIZES:
		if layer == "face":
			continue
		var fresh := ImageTexture.create_from_image(book.images[layer])
		maps[layer] = fresh
		if mats.has(layer):
			(mats[layer] as ShaderMaterial).set_shader_parameter("paint", fresh)
		if occ_mats.has(layer):
			(occ_mats[layer] as ShaderMaterial).set_shader_parameter("paint", fresh)
	_skin_tex_bare = null
	_skin_tex_open = null
	_skin_tex_closed = null
	_atlas_tex_open = null
	_atlas_tex_closed = null


func compose_face() -> void:
	if book == null or not mats.has("skin"):
		return
	if not _owns_textures:
		_detach_shared_textures()
	var bare_skin: Image = book.images["skin"] as Image
	var face_img: Image = book.images["face"] as Image
	var head_pos: Vector2i = P.rect("skin", "头部").position
	var open_img: Image = bare_skin.duplicate() as Image
	open_img.blend_rect(face_img, P.rect("face", "睁眼"), head_pos)
	var closed_img: Image = bare_skin.duplicate() as Image
	closed_img.blend_rect(face_img, P.rect("face", "闭眼"), head_pos)
	_skin_tex_bare = _update_or_create_tex(_skin_tex_bare, bare_skin)
	_skin_tex_open = _update_or_create_tex(_skin_tex_open, open_img)
	_skin_tex_closed = _update_or_create_tex(_skin_tex_closed, closed_img)
	var target_tex: ImageTexture = _skin_tex_bare if isolated == "skin" else (_skin_tex_closed if closed else _skin_tex_open)
	maps["skin"] = target_tex
	(mats["skin"] as ShaderMaterial).set_shader_parameter("paint", target_tex)
	if occ_mats.has("skin"):
		(occ_mats["skin"] as ShaderMaterial).set_shader_parameter("paint", target_tex)
	if runtime_bone_batch_enabled:
		var atlas_pair_c := _compose_atlas_images(book.images, open_img, closed_img)
		_atlas_tex_open = _update_or_create_tex(_atlas_tex_open, atlas_pair_c[0] as Image)
		_atlas_tex_closed = _update_or_create_tex(_atlas_tex_closed, atlas_pair_c[1] as Image)
		if _atlas_mat != null:
			var cur_at := _atlas_tex_closed if closed else _atlas_tex_open
			_atlas_mat.set_shader_parameter("paint", cur_at)
			if _atlas_occ_mat != null:
				_atlas_occ_mat.set_shader_parameter("paint", cur_at)


func repaint(layer: String, _part: String) -> void:
	if not _owns_textures:
		_detach_shared_textures()
	if layer in ["face", "skin"]:
		compose_face()
	elif maps.has(layer):
		(maps[layer] as ImageTexture).update(book.images[layer])
		if runtime_bone_batch_enabled:
			_rebuild_owned_atlas_textures()


func _apply_shader_uniforms_to_all() -> void:
	var all_mats: Array = [solid]
	if _atlas_mat != null:
		all_mats.append(_atlas_mat)
	for k: String in mats:
		all_mats.append(mats[k])
	for m_v in all_mats:
		var m := m_v as ShaderMaterial
		if m == null:
			continue
		m.set_shader_parameter("night_ambient_floor", _night_ambient_floor)
		m.set_shader_parameter("swim_waterline_uv", _swim_waterline_uv)
		m.set_shader_parameter("swim_waterline_world_y", _swim_waterline_world_y)
		m.set_shader_parameter("swim_submerge_mix", _swim_submerge_mix)
		m.set_shader_parameter("snap_to_pixel_grid", _pixel_perfect_enabled)
	_sync_pixel_snap_origin()


func set_pixel_perfect_mode(enabled: bool, cam_pitch_deg: float = -28.5) -> void:
	var changed := (_pixel_perfect_enabled != enabled) or not is_equal_approx(_pixel_pitch_deg, cam_pitch_deg)
	_pixel_perfect_enabled = enabled
	_pixel_pitch_deg = cam_pitch_deg
	var target_scale := Vector3.ONE
	if enabled:
		# Compensate orthographic camera pitch foreshortening so vertical 16-texel faces render at exact 16.000 game px tall!
		var y_comp := 1.0 / maxf(cos(deg_to_rad(absf(cam_pitch_deg))), 0.72)
		target_scale = Vector3(1.0, y_comp, 1.0)
	var scale_changed := not scale.is_equal_approx(target_scale)
	if scale_changed:
		scale = target_scale
		if _occlusion_enabled:
			_sync_occlusion_xform(true)
	if changed:
		for m_v in [solid] + ([_atlas_mat] if _atlas_mat != null else []) + mats.values() + ([solid_occ] if solid_occ != null else []) + ([_atlas_occ_mat] if _atlas_occ_mat != null else []) + occ_mats.values():
			var m := m_v as ShaderMaterial
			if m != null:
				m.set_shader_parameter("snap_to_pixel_grid", _pixel_perfect_enabled)
		_sync_pixel_snap_origin(true)
	else:
		_sync_pixel_snap_origin(false)


func _sync_pixel_snap_origin(force: bool = false) -> void:
	var orig := global_position if is_inside_tree() else position
	if not force and _has_snap_origin and _last_snap_origin.is_equal_approx(orig) and _last_snap_enabled == _pixel_perfect_enabled:
		return
	_has_snap_origin = true
	_last_snap_origin = orig
	_last_snap_enabled = _pixel_perfect_enabled
	solid.set_shader_parameter("rig_world_origin", orig)
	if _atlas_mat != null:
		_atlas_mat.set_shader_parameter("rig_world_origin", orig)
	if _runtime_batched_nodes.is_empty():
		for k: String in mats:
			(mats[k] as ShaderMaterial).set_shader_parameter("rig_world_origin", orig)
	if solid_occ != null:
		solid_occ.set_shader_parameter("rig_world_origin", orig)
		solid_occ.set_shader_parameter("snap_to_pixel_grid", _pixel_perfect_enabled)
	if _atlas_occ_mat != null:
		_atlas_occ_mat.set_shader_parameter("rig_world_origin", orig)
		_atlas_occ_mat.set_shader_parameter("snap_to_pixel_grid", _pixel_perfect_enabled)
	if _runtime_batched_nodes.is_empty():
		for k: String in occ_mats:
			var om := occ_mats[k] as ShaderMaterial
			om.set_shader_parameter("rig_world_origin", orig)
			om.set_shader_parameter("snap_to_pixel_grid", _pixel_perfect_enabled)


func set_night_ambient_floor(tint: Color) -> void:
	if _night_ambient_floor.is_equal_approx(tint):
		return
	_night_ambient_floor = tint
	_apply_shader_uniforms_to_all()


func set_swim_shader_params(waterline_uv: float, waterline_world_y: float, submerge_mix: float) -> void:
	if is_equal_approx(_swim_waterline_uv, waterline_uv) and is_equal_approx(_swim_waterline_world_y, waterline_world_y) and is_equal_approx(_swim_submerge_mix, submerge_mix):
		return
	_swim_waterline_uv = waterline_uv
	_swim_waterline_world_y = waterline_world_y
	_swim_submerge_mix = submerge_mix
	_apply_shader_uniforms_to_all()


func set_cast_shadow_enabled(enabled: bool) -> void:
	if _cast_shadow_enabled == enabled:
		return
	_cast_shadow_enabled = enabled
	_sync_surface_render_flags()


func _sync_occlusion_xform(force: bool = false) -> void:
	if not _occlusion_enabled:
		return
	var ref_node: Node3D = root_pelvis if (root_pelvis != null and is_instance_valid(root_pelvis)) else self
	var inv_xf: Transform3D
	if ref_node.is_inside_tree():
		inv_xf = ref_node.global_transform.affine_inverse()
	elif ref_node != self:
		inv_xf = (transform * ref_node.transform).affine_inverse()
	else:
		inv_xf = transform.affine_inverse()
	var occ_max := Vector3(_local_aabb_max.x, _local_aabb_max.y, _local_aabb_max.z + _game_seat_blend * 0.36)
	if (
		not force
		and _has_occ_xform
		and _last_occ_xform.is_equal_approx(inv_xf)
		and is_equal_approx(_last_occ_floor_y, _occlusion_floor_y)
		and _last_occ_aabb_min.is_equal_approx(_local_aabb_min)
		and _last_occ_aabb_max.is_equal_approx(occ_max)
	):
		return
	_has_occ_xform = true
	_last_occ_xform = inv_xf
	_last_occ_floor_y = _occlusion_floor_y
	_last_occ_aabb_min = _local_aabb_min
	_last_occ_aabb_max = occ_max
	var inv_proj := Projection(inv_xf)
	if solid_occ != null:
		solid_occ.set_shader_parameter("actor_floor_y", _occlusion_floor_y)
		solid_occ.set_shader_parameter("actor_inv_xform", inv_proj)
		solid_occ.set_shader_parameter("actor_aabb_min", _local_aabb_min)
		solid_occ.set_shader_parameter("actor_aabb_max", occ_max)
	if _atlas_occ_mat != null:
		_atlas_occ_mat.set_shader_parameter("actor_floor_y", _occlusion_floor_y)
		_atlas_occ_mat.set_shader_parameter("actor_inv_xform", inv_proj)
		_atlas_occ_mat.set_shader_parameter("actor_aabb_min", _local_aabb_min)
		_atlas_occ_mat.set_shader_parameter("actor_aabb_max", occ_max)
	for k: String in occ_mats:
		var om := occ_mats[k] as ShaderMaterial
		om.set_shader_parameter("actor_floor_y", _occlusion_floor_y)
		om.set_shader_parameter("actor_inv_xform", inv_proj)
		om.set_shader_parameter("actor_aabb_min", _local_aabb_min)
		om.set_shader_parameter("actor_aabb_max", occ_max)


func set_occlusion_overlay(enabled: bool, actor_floor_y: float) -> void:
	var state_changed := _occlusion_enabled != enabled
	_occlusion_enabled = enabled
	_occlusion_floor_y = actor_floor_y
	if enabled:
		var created := _ensure_occlusion_materials()
		_sync_occlusion_xform(created or state_changed)
		_sync_pixel_snap_origin(created or state_changed)
	if state_changed:
		_sync_surface_render_flags()


func _ensure_occlusion_materials() -> bool:
	var created := false
	if solid_occ == null:
		solid_occ = ShaderMaterial.new()
		solid_occ.shader = OcclusionShader
		solid_occ.render_priority = 2
		solid_occ.set_shader_parameter("solid", true)
		solid_occ.set_shader_parameter("actor_floor_y", _occlusion_floor_y)
		created = true
	if _atlas_mat != null and _atlas_occ_mat == null:
		_atlas_occ_mat = ShaderMaterial.new()
		_atlas_occ_mat.shader = OcclusionShader
		_atlas_occ_mat.render_priority = 2
		_atlas_occ_mat.set_shader_parameter("solid", false)
		_atlas_occ_mat.set_shader_parameter("paint", _atlas_tex_closed if closed else _atlas_tex_open)
		_atlas_occ_mat.set_shader_parameter("actor_floor_y", _occlusion_floor_y)
		_atlas_occ_mat.set_shader_parameter("snap_to_pixel_grid", _pixel_perfect_enabled)
		_atlas_occ_mat.set_shader_parameter("rig_world_origin", _last_snap_origin)
		created = true
	for layer: String in maps:
		if not occ_mats.has(layer):
			var om := ShaderMaterial.new()
			om.shader = OcclusionShader
			om.render_priority = 2
			om.set_shader_parameter("solid", false)
			om.set_shader_parameter("paint", maps[layer])
			om.set_shader_parameter("actor_floor_y", _occlusion_floor_y)
			occ_mats[layer] = om
			created = true
	return created


static func _is_thin_non_silhouette_shell(nm: String) -> bool:
	## Tight 0.008m clothing/hair shells enclosed inside core body/head silhouette boxes at 16 px/m:
	## skipping their duplicate shadow & occlusion-overlay passes cuts peer draw calls by ~45% with zero silhouette loss!
	return (
		nm == "top_右臂" or nm == "top_右手" or nm == "top_左臂" or nm == "top_左手"
		or nm == "shoes_右腿" or nm == "shoes_左腿"
		or nm == "前发发底" or nm == "侧发发底" or nm == "头顶发底" or nm == "CrownCap"
		or nm == "FrontLocks_R" or nm == "FrontLocks_L"
	)


func _sync_surface_render_flags() -> void:
	var shadow_on := GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var shadow_off := GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for item_v in surfaces:
		var item := item_v as MeshInstance3D
		if item == null or not is_instance_valid(item) or _is_fx_surface(item):
			continue
		var thin := bool(item.get_meta("thin_shell", false)) or _is_thin_non_silhouette_shell(String(item.name))
		item.cast_shadow = shadow_on if (_cast_shadow_enabled and not thin) else shadow_off
		if _occlusion_enabled and not thin:
			var key := String(item.get_meta("sheet", ""))
			if key == "_atlas" and _atlas_occ_mat != null:
				item.material_overlay = _atlas_occ_mat
			else:
				item.material_overlay = solid_occ if key.is_empty() else (occ_mats.get(key, solid_occ) as Material)
		else:
			item.material_overlay = null


func get_head_top_m() -> float:
	var body_h: float = float(metrics.get("body_h", 8.0))
	var top_vox := body_h + CROWN_CAP_CENTER_Y_U + CROWN_CAP_HEIGHT_U * 0.5
	if book != null:
		var hat_id := int(book.settings.get("hat", 0))
		if hat_id in [7, 10, 15, 16]:
			top_vox += 4.2
		elif hat_id > 0:
			top_vox += 2.6
		elif int(book.settings.get("locks", 0)) in [2, 6, 7, 12, 13, 14, 19, 20]:
			top_vox += 2.2
	return top_vox * U * scale.y


func get_hand_local_pos(side_sign: int) -> Vector3:
	# Default side_sign >= 0 uses anatomical Right hand ("右手", -X); side_sign < 0 uses Left hand ("左手", +X).
	var key := "右手" if side_sign >= 0 else "左手"
	var arm_x := -1.0 if side_sign >= 0 else 1.0
	var hand_n := joints.get(key) as Node3D
	if hand_n == null or not is_instance_valid(hand_n):
		return Vector3(arm_x * 0.48, float(metrics.get("leg_h", 3.2)) * U + 0.35, 0.22)
	var cur: Node3D = hand_n
	var xf := Transform3D(Basis.IDENTITY, Vector3(0.0, float(metrics.get("prop_y", -2.29)) * U, 1.15 * U))
	while cur != null and cur != self:
		xf = cur.transform * xf
		cur = cur.get_parent() as Node3D
	return xf.origin


func get_hand_grip_transform(side_sign: int) -> Transform3D:
	## Exact 3D palm-grip Transform3D in VoxelActorRig's parent (ValleyResidentActor) space.
	## - side_sign >= 0 -> anatomical Right hand ("右手", -X); side_sign < 0 -> Left hand ("左手", +X).
	## - origin sits snugly inside the lower-front voxel fist (including voxel_rig position, yaw & y_comp scale)
	## - basis is shear-free orthonormal forearm rotation (+X character left, -Y toward fingertips, +Z palm-forward/up)
	var key := "右手" if side_sign >= 0 else "左手"
	var arm_x := -1.0 if side_sign >= 0 else 1.0
	var hand_n := joints.get(key) as Node3D
	if hand_n == null or not is_instance_valid(hand_n):
		var fb_pos := transform * Vector3(arm_x * 0.48, float(metrics.get("leg_h", 3.2)) * U + 0.35, 0.22)
		return Transform3D(Basis(Vector3.UP, rotation.y), fb_pos)
	var lh: float = float(metrics.get("lower_arm_h", 2.24))
	# Forearm spans x in [-0.975, +0.975]U, y in [-lh, 0]U, z in [-0.975, +0.975]U.
	# Center grip at y = -lh * 0.84, z = +0.58U so a 2V (=1U) tool shaft nests right inside the voxel fist!
	var xf := Transform3D(Basis.IDENTITY, Vector3(0.0, -lh * 0.84, 0.58) * U)
	var cur: Node3D = hand_n
	while cur != null and cur != self:
		xf = cur.transform * xf
		cur = cur.get_parent() as Node3D
	var pos_parent: Vector3 = transform * xf.origin
	var rot_parent: Basis = (Basis(Vector3.UP, rotation.y) * xf.basis).orthonormalized()
	return Transform3D(rot_parent, pos_parent)


func get_night_ambient_floor() -> Color:
	return _night_ambient_floor


func is_pixel_perfect_enabled() -> bool:
	return _pixel_perfect_enabled


func get_swim_waterline_uv() -> float:
	return _swim_waterline_uv


func get_swim_waterline_world_y() -> float:
	return _swim_waterline_world_y


func get_swim_submerge_mix() -> float:
	return _swim_submerge_mix


func hair_box(parent: Node3D, title: String, sz: Vector3, clip: Rect2i, pos: Vector3, rot := Vector3.ZERO, track := "") -> MeshInstance3D:
	var keep_named := title == "CrownCap" or title.begins_with("Ahoge") or title.begins_with("TopBun")
	if not keep_named and parent == _active_hair_parent:
		if parent.name == "侧发":
			var side_batch: Variant = _active_side_batch_r if pos.x < 0.0 else _active_side_batch_l
			if side_batch != null:
				(side_batch as Patch).box(Vector3.ZERO, sz, "侧发", Color.WHITE, clip, _local_xf_u(pos, rot))
				return null
		elif track == "front_side":
			var front_batch: Variant = _active_front_batch_r if pos.x < 0.0 else _active_front_batch_l
			if front_batch != null:
				(front_batch as Patch).box(Vector3.ZERO, sz, "前发", Color.WHITE, clip, _local_xf_u(pos, rot))
				return null
		elif track.is_empty() and _active_hair_batch != null:
			(_active_hair_batch as Patch).box(Vector3.ZERO, sz, "发束" if parent == locks_rig else String(parent.name), Color.WHITE, clip, _local_xf_u(pos, rot))
			return null
	var mesh := Patch.new("hair")
	mesh.box(Vector3.ZERO, sz, "发束" if parent == locks_rig else String(parent.name), Color.WHITE, clip)
	var m := mesh.attach(parent, mats["hair"], title)
	m.position = pos * U
	m.rotation_degrees = rot
	if parent.name == "侧发":
		side_locks.append([m, m.transform, -1.0 if pos.x < 0.0 else 1.0])
	elif track == "front_side":
		front_locks.append([m, m.transform, -1.0 if pos.x < 0.0 else 1.0])
	elif track == "braid":
		braid_locks.append([m, m.transform])
	return m


func clover(parent: Node3D, part: String) -> void:
	if part == "前发":
		# Smooth curved 1:1-mapped plush brow fringe (exact 4.0-voxel = 8-texel height so alpha wisps stay crisp & organic, zero M-spike!)
		hair_box(parent, "BangL", Vector3(2.6, 4.0, 0.96), Rect2i(0, 0, 5, 8), Vector3(-2.70, 6.00, 4.18), Vector3(-2.0, -7.0, 0.0))
		hair_box(parent, "BangMid", Vector3(3.2, 4.0, 1.02), Rect2i(5, 0, 6, 8), Vector3(0.0, 6.00, 4.28), Vector3(-3.0, 0.0, 0.0))
		hair_box(parent, "BangR", Vector3(2.6, 4.0, 0.96), Rect2i(11, 0, 5, 8), Vector3(2.70, 6.00, 4.18), Vector3(-2.0, 7.0, 0.0))
		for sx: float in [-1.0, 1.0]:
			var tag: String = "R" if sx < 0.0 else "L"
			hair_box(parent, "CloverCheek_%s" % tag, Vector3(1.25, 4.8, 0.98), Rect2i(0 if sx < 0.0 else 14, 7, 2, 9), Vector3(sx * 3.78, 3.55, 4.05), Vector3(2.0, sx * 12.0, sx * 4.0), "front_side")
	elif part == "侧发":
		# Fluffy flared bob sides + tucked cheek curls + continuous ear-to-back bridge (zero side notch!)
		for side_s: float in [-1.0, 1.0]:
			var tag: String = "R" if side_s < 0.0 else "L"
			hair_box(parent, "SideUpper_%s" % tag, Vector3(1.55, 4.9, 4.3), Rect2i(21, 0, 9, 10), Vector3(side_s * 4.45, 4.95, 0.10), Vector3(0.0, 0.0, side_s * -5.0))
			hair_box(parent, "SideBobFlare_%s" % tag, Vector3(1.95, 3.0, 4.0), Rect2i(22, 8, 8, 8), Vector3(side_s * 4.85, 1.95, 0.05), Vector3(3.0, 0.0, side_s * -14.0))
			hair_box(parent, "CheekCurl_%s" % tag, Vector3(1.45, 2.6, 1.7), Rect2i(26, 11, 4, 5), Vector3(side_s * 4.20, 1.25, 2.75), Vector3(0.0, 0.0, side_s * 12.0))
	elif part == "后发":
		# Sculpted multi-clump fluffy bob rear hair hugging the nape with flared W-hem (matches clover_back.png!)
		_lock(parent, "OccipitalPillow", Vector3(8.3, 4.4, 2.15), Vector3(0.0, 5.55, -3.95), Vector3(6.0, 0.0, 0.0))
		for sxc: float in [-1.0, 1.0]:
			var stc: String = "R" if sxc < 0.0 else "L"
			_lock(parent, "CornerBridge_%s" % stc, Vector3(2.20, 5.9, 2.6), Vector3(sxc * 3.85, 4.45, -3.25), Vector3(4.0, sxc * -22.0, 0.0))
		var xs: Array[float] = [-2.95, -1.48, 0.0, 1.48, 2.95]
		var zs: Array[float] = [-4.35, -4.72, -4.88, -4.72, -4.35]
		var rzs: Array[float] = [8.0, 3.5, 0.0, -3.5, -8.0]
		for i: int in range(5):
			var ext := 0.75 if i == 2 else (0.35 if i in [0, 4] else 0.0)
			_lock(parent, "CloverBobUp_%d" % i, Vector3(2.05, 4.65, 2.05), Vector3(xs[i], 4.25, zs[i]), Vector3(4.0, 0.0, rzs[i]))
			_lock(parent, "CloverBobHem_%d" % i, Vector3(2.10, 3.25 + ext, 1.95), Vector3(xs[i] * 1.08, 1.35 - ext * 0.35, zs[i] - 0.12), Vector3(8.0, 0.0, rzs[i] * 1.5))
		for sxf: float in [-1.0, 1.0]:
			var stf: String = "R" if sxf < 0.0 else "L"
			_lock(parent, "CloverBobWing_%s" % stf, Vector3(1.85, 2.95, 1.95), Vector3(sxf * 4.55, 1.65, -3.10), Vector3(6.0, sxf * -18.0, sxf * -18.0))


func _lock(parent: Node3D, title: String, sz: Vector3, pos: Vector3, rot := Vector3.ZERO, track := "") -> void:
	if parent == null:
		return
	var area := P.rect("hair", String(parent.name))
	var w := sz.x
	var x := pos.x
	if parent.name == "后发":
		x = -x
	if parent.name == "侧发":
		pos += Vector3(-4.15 if title.ends_with("R") else 4.15, 7.10, 0.85)
		w = sz.z
		x = pos.z
	var end_pt := Vector2i(16, 16)
	if parent.name == "前发":
		end_pt = Vector2i(16, 16)
	elif parent.name == "侧发":
		end_pt = Vector2i(14, P.hair_rows_side(int(book.settings["sides"])))
	elif parent.name == "后发":
		end_pt = Vector2i(16, P.hair_rows_rear(int(book.settings["rear"])))
	var start := Vector2i(clampi(roundi((x - w / 2.0 + 4.0) * 2.0), 0, end_pt.x - 1), clampi(roundi((8.0 - pos.y - sz.y / 2.0) * 2.0), 0, end_pt.y - 1))
	start = start.min(end_pt - Vector2i.ONE)
	var size_i := Vector2i(clampi(roundi(w * 2.0), 1, end_pt.x - start.x), clampi(roundi(sz.y * 2.0), 1, end_pt.y - start.y))
	hair_box(parent, title, sz, Rect2i(area.position + start, size_i), pos, rot, track)


func _build_bangs(parent: Node3D, style: int) -> void:
	match style:
		1:
			_lock(parent, "BluntMid", Vector3(6.2, 3.55, 0.94), Vector3(0.0, 6.12, 4.22), Vector3(-4.0, 0.0, 0.0))
			for sx: float in [-1.0, 1.0]:
				var t: String = "R" if sx < 0.0 else "L"
				_lock(parent, "HimeCorner_%s" % t, Vector3(1.55, 3.65, 0.96), Vector3(sx * 3.45, 6.08, 4.16), Vector3(-4.0, sx * 10.0, 0.0))
				_lock(parent, "HimeCheek_%s" % t, Vector3(1.42, 5.65, 1.05), Vector3(sx * 3.72, 3.15, 4.12), Vector3(2.0, sx * 14.0, sx * 5.5), "front_side")
		2:
			var hs: Array[float] = [3.55, 3.35, 3.45, 3.20, 3.55]
			for i in 5:
				var bx := (-2.0 + float(i)) * 1.45
				_lock(parent, "Choppy_%d" % i, Vector3(1.42, hs[i], 0.90), Vector3(bx, 7.85 - hs[i] * 0.5, 4.20), Vector3(-4.0, 0.0, (float(i) - 2.0) * -2.0))
			for sx: float in [-1.0, 1.0]:
				_lock(parent, "ChoppySide_%s" % ("R" if sx < 0.0 else "L"), Vector3(1.12, 3.75, 0.88), Vector3(sx * 3.75, 4.75, 4.10), Vector3(-2.0, sx * 12.0, sx * 4.0))
		3:
			for i in 4:
				var bx := (-1.5 + float(i)) * 1.62
				var bh := 3.65 if (i == 1 or i == 2) else 3.35
				_lock(parent, "Wisp_%d" % i, Vector3(1.02, bh, 0.84), Vector3(bx, 7.88 - bh * 0.5, 4.24), Vector3(-6.0, 0.0, (1.5 - float(i)) * 4.5))
			for sx: float in [-1.0, 1.0]:
				_lock(parent, "AiryFrame_%s" % ("R" if sx < 0.0 else "L"), Vector3(1.15, 4.35, 0.90), Vector3(sx * 3.76, 4.45, 4.10), Vector3(0.0, sx * 14.0, sx * 5.5))
		4:
			_lock(parent, "SweepA", Vector3(2.55, 3.85, 0.94), Vector3(-2.60, 5.95, 4.20), Vector3(-4.0, 6.0, 11.0))
			_lock(parent, "SweepB", Vector3(2.95, 3.75, 0.96), Vector3(-0.32, 5.92, 4.25), Vector3(-5.0, 0.0, 15.0))
			_lock(parent, "SweepC", Vector3(2.85, 3.15, 0.92), Vector3(2.22, 6.25, 4.20), Vector3(-4.0, -6.0, 13.0))
			_lock(parent, "SweepCheek_R", Vector3(1.35, 5.05, 0.95), Vector3(-3.72, 3.65, 4.10), Vector3(2.0, -14.0, -6.0), "front_side")
			_lock(parent, "SweepCheek_L", Vector3(1.15, 4.05, 0.90), Vector3(3.75, 4.35, 4.08), Vector3(0.0, 14.0, 5.0))
		5:
			for sx: float in [-1.0, 1.0]:
				var t: String = "R" if sx < 0.0 else "L"
				_lock(parent, "CurtainTop_%s" % t, Vector3(3.35, 3.65, 0.95), Vector3(sx * 2.25, 6.08, 4.22), Vector3(-5.0, sx * 8.0, sx * -15.0))
				_lock(parent, "CurtainCheek_%s" % t, Vector3(1.35, 4.85, 0.98), Vector3(sx * 3.76, 3.65, 4.12), Vector3(2.0, sx * 14.0, sx * -6.5), "front_side")
		6:
			for sx: float in [-1.0, 1.0]:
				var t: String = "R" if sx < 0.0 else "L"
				_lock(parent, "Heart_%s" % t, Vector3(2.35, 3.75, 0.96), Vector3(sx * 1.16, 6.02, 4.26), Vector3(-6.0, 0.0, sx * 14.0))
				_lock(parent, "HeartSide_%s" % t, Vector3(1.50, 4.25, 0.92), Vector3(sx * 3.58, 4.75, 4.12), Vector3(-2.0, sx * 12.0, sx * 5.5))
		7:
			_lock(parent, "HugFringeMid", Vector3(5.90, 3.62, 0.96), Vector3(0.0, 6.08, 4.24), Vector3(-4.0, 0.0, 0.0))
			for sx: float in [-1.0, 1.0]:
				var t: String = "R" if sx < 0.0 else "L"
				_lock(parent, "HugFringeSide_%s" % t, Vector3(1.68, 3.72, 0.96), Vector3(sx * 3.38, 6.05, 4.18), Vector3(-4.0, sx * 12.0, 0.0))
				_lock(parent, "HugCheekUpper_%s" % t, Vector3(1.38, 3.95, 1.05), Vector3(sx * 3.70, 4.05, 4.14), Vector3(2.0, sx * 16.0, sx * 3.0), "front_side")
				_lock(parent, "HugCheekTip_%s" % t, Vector3(1.22, 2.65, 0.98), Vector3(sx * 3.54, 1.55, 4.10), Vector3(4.0, sx * 18.0, sx * 12.0), "front_side")
		8:
			var xs8: Array[float] = [-2.75, -1.35, 0.0, 1.35, 2.75]
			var hs8: Array[float] = [3.65, 3.50, 3.68, 3.42, 3.65]
			for i in 5:
				_lock(parent, "StarBang_%d" % i, Vector3(1.52, hs8[i], 0.96), Vector3(xs8[i], 7.88 - hs8[i] * 0.5, 4.24), Vector3(-4.5, 0.0, (float(i) - 2.0) * -2.5))
			for sx: float in [-1.0, 1.0]:
				var t: String = "R" if sx < 0.0 else "L"
				_lock(parent, "StarCheekIn_%s" % t, Vector3(1.28, 5.25, 0.98), Vector3(sx * 3.64, 3.40, 4.14), Vector3(2.0, sx * 16.0, sx * 8.5), "front_side")
				_lock(parent, "StarCheekOut_%s" % t, Vector3(1.12, 4.05, 0.95), Vector3(sx * 4.02, 2.65, 3.72), Vector3(4.0, sx * 14.0, sx * -7.0), "front_side")
		9:
			_lock(parent, "ScholarPartR", Vector3(3.25, 3.68, 0.95), Vector3(-2.12, 6.06, 4.22), Vector3(-5.0, -8.0, 13.0))
			_lock(parent, "ScholarPartL", Vector3(3.55, 3.68, 0.95), Vector3(2.02, 6.06, 4.24), Vector3(-5.0, 8.0, -11.0))
			for sx: float in [-1.0, 1.0]:
				var t: String = "R" if sx < 0.0 else "L"
				_lock(parent, "ScholarCheek_%s" % t, Vector3(1.25, 5.85, 0.96), Vector3(sx * 3.66, 3.05, 4.14), Vector3(2.0, sx * 16.0, sx * 4.5), "front_side")
				_lock(parent, "ScholarTip_%s" % t, Vector3(1.02, 2.25, 0.88), Vector3(sx * 3.50, 0.25, 4.08), Vector3(5.0, sx * 16.0, sx * 7.0), "front_side")
		10:
			var xs10: Array[float] = [-2.55, -1.25, 0.0, 1.25, 2.55]
			var hs10: Array[float] = [3.45, 3.78, 3.30, 3.75, 3.45]
			for i in 5:
				_lock(parent, "Plume_%d" % i, Vector3(1.34, hs10[i], 0.92), Vector3(xs10[i], 7.88 - hs10[i] * 0.5, 4.24), Vector3(-6.0, 0.0, (float(i) - 2.0) * -4.0))
			for sx: float in [-1.0, 1.0]:
				var t: String = "R" if sx < 0.0 else "L"
				_lock(parent, "PlumeCheek_%s" % t, Vector3(1.26, 4.95, 0.96), Vector3(sx * 3.68, 3.55, 4.12), Vector3(2.0, sx * 16.0, sx * 7.0), "front_side")
				_lock(parent, "PlumeFlare_%s" % t, Vector3(1.08, 2.45, 0.90), Vector3(sx * 3.92, 1.25, 3.88), Vector3(4.0, sx * 18.0, sx * -12.0), "front_side")
		11:
			_lock(parent, "CoverTopA", Vector3(4.35, 3.65, 0.96), Vector3(-1.82, 6.05, 4.24), Vector3(-5.0, -6.0, 12.0))
			_lock(parent, "CoverEye", Vector3(3.15, 4.65, 1.02), Vector3(-2.35, 4.25, 4.28), Vector3(-2.0, -10.0, 16.0), "front_side")
			_lock(parent, "CoverTip", Vector3(1.85, 2.85, 0.95), Vector3(-3.15, 1.85, 4.16), Vector3(2.0, -14.0, 10.0), "front_side")
			_lock(parent, "CoverOtherTop", Vector3(3.55, 3.25, 0.92), Vector3(2.20, 6.24, 4.20), Vector3(-4.0, 10.0, -13.0))
			_lock(parent, "CoverOtherCheek", Vector3(1.22, 4.55, 0.92), Vector3(3.72, 3.95, 4.12), Vector3(2.0, 16.0, 6.0), "front_side")
		12:
			for i in 3:
				_lock(parent, "DragonWisp_%d" % i, Vector3(1.22, 3.45, 0.88), Vector3((-1.0 + float(i)) * 2.12, 6.15, 4.22), Vector3(-5.0, 0.0, (1.0 - float(i)) * 5.0))
			for sx: float in [-1.0, 1.0]:
				var t: String = "R" if sx < 0.0 else "L"
				_lock(parent, "TendrilTop_%s" % t, Vector3(1.22, 4.45, 0.96), Vector3(sx * 3.65, 4.35, 4.18), Vector3(0.0, sx * 14.0, sx * 4.0), "front_side")
				_lock(parent, "TendrilMid_%s" % t, Vector3(1.05, 3.45, 0.92), Vector3(sx * 3.48, 1.25, 4.16), Vector3(4.0, sx * 14.0, sx * 6.0), "front_side")
				_lock(parent, "TendrilEnd_%s" % t, Vector3(0.88, 2.15, 0.85), Vector3(sx * 3.58, -1.05, 4.05), Vector3(6.0, sx * 12.0, sx * -8.0), "front_side")
		13: # 潮鲸柔卷发（轻盈蓬松空气刘海 + 眉间水滴碎发 + 柔软贴颊内扣海浪侧发）
			hair_box(parent, "WhaleBangL", Vector3(2.6, 4.0, 0.96), Rect2i(0, 0, 5, 8), Vector3(-2.70, 6.00, 4.18), Vector3(-2.0, -7.0, 0.0))
			hair_box(parent, "WhaleBangMid", Vector3(3.2, 4.0, 1.02), Rect2i(5, 0, 6, 8), Vector3(0.0, 6.00, 4.26), Vector3(-3.0, 0.0, 0.0))
			hair_box(parent, "WhaleBangR", Vector3(2.6, 4.0, 0.96), Rect2i(11, 0, 5, 8), Vector3(2.70, 6.00, 4.18), Vector3(-2.0, 7.0, 0.0))
			for sx: float in [-1.0, 1.0]:
				var t: String = "R" if sx < 0.0 else "L"
				hair_box(parent, "WhaleCheekUp_%s" % t, Vector3(1.32, 4.25, 1.00), Rect2i(0 if sx < 0.0 else 14, 7, 2, 7), Vector3(sx * 3.74, 3.85, 4.08), Vector3(2.0, sx * 14.0, sx * 4.5), "front_side")
				hair_box(parent, "WhaleCheekTip_%s" % t, Vector3(1.24, 2.55, 0.96), Rect2i(0 if sx < 0.0 else 14, 12, 2, 4), Vector3(sx * 3.52, 1.25, 4.06), Vector3(4.0, sx * 16.0, sx * 12.0), "front_side")
		14: # 银羽尖刘海（轻盈羽毛碎刘海 + 眉间尖V发尖 + 修长贴颊包脸弧发，完美露出双瞳与白立领）
			hair_box(parent, "SilverBangL", Vector3(2.5, 4.0, 0.96), Rect2i(0, 0, 5, 8), Vector3(-2.75, 6.00, 4.18), Vector3(-2.0, -7.0, 0.0))
			hair_box(parent, "SilverBangMid", Vector3(3.0, 4.5, 1.02), Rect2i(5, 0, 6, 9), Vector3(0.0, 5.75, 4.26), Vector3(-3.0, 0.0, 0.0))
			hair_box(parent, "SilverBangR", Vector3(2.5, 4.0, 0.96), Rect2i(11, 0, 5, 8), Vector3(2.75, 6.00, 4.18), Vector3(-2.0, 7.0, 0.0))
			for sx: float in [-1.0, 1.0]:
				var t: String = "R" if sx < 0.0 else "L"
				hair_box(parent, "SilverCheekUp_%s" % t, Vector3(1.26, 4.35, 0.98), Rect2i(0 if sx < 0.0 else 14, 7, 2, 7), Vector3(sx * 3.72, 3.82, 4.08), Vector3(2.0, sx * 14.0, sx * 5.0), "front_side")
				hair_box(parent, "SilverCheekTip_%s" % t, Vector3(1.16, 2.85, 0.94), Rect2i(0 if sx < 0.0 else 14, 12, 2, 4), Vector3(sx * 3.38, 0.95, 4.04), Vector3(5.0, sx * 18.0, sx * 15.0), "front_side")
		15: # 眉上齐刘海（可爱高眉上短齐刘海，露出眉眼与清爽额际）
			_lock(parent, "MicroMid", Vector3(5.90, 2.38, 0.96), Vector3(0.0, 6.72, 4.24), Vector3(-5.0, 0.0, 0.0))
			for sx: float in [-1.0, 1.0]:
				var t: String = "R" if sx < 0.0 else "L"
				_lock(parent, "MicroCorner_%s" % t, Vector3(1.52, 2.48, 0.94), Vector3(sx * 3.40, 6.66, 4.16), Vector3(-4.0, sx * 10.0, 0.0))
				_lock(parent, "MicroCheek_%s" % t, Vector3(1.12, 3.65, 0.90), Vector3(sx * 3.66, 4.42, 4.10), Vector3(2.0, sx * 15.0, sx * 7.5))
		16: # 括号逗号发（三七分C形弧度逗号刘海，少年/中性文艺百搭）
			_lock(parent, "CommaUp", Vector3(3.15, 3.25, 1.02), Vector3(-2.12, 6.26, 4.26), Vector3(-4.0, -6.0, 12.0))
			_lock(parent, "CommaHook", Vector3(1.88, 2.28, 1.06), Vector3(-0.92, 4.74, 4.34), Vector3(-6.0, -8.0, -28.0))
			_lock(parent, "CommaOpen", Vector3(3.38, 2.48, 0.94), Vector3(2.26, 6.72, 4.22), Vector3(-6.0, 10.0, -18.0))
			for sx: float in [-1.0, 1.0]:
				var t: String = "R" if sx < 0.0 else "L"
				_lock(parent, "CommaSide_%s" % t, Vector3(1.15, 3.68, 0.90), Vector3(sx * 3.74, 4.65, 4.08), Vector3(0.0, sx * 12.0, sx * 4.0))
		17: # 清爽大背头（额前顺滑蓬松后梳弧浪，自然衔接头顶零尖角，英气利落露额）
			_lock(parent, "PompFront", Vector3(6.10, 1.48, 1.38), Vector3(0.0, 7.62, 3.88), Vector3(-12.0, 0.0, 0.0))
			_lock(parent, "PompSweep", Vector3(6.25, 0.96, 3.05), Vector3(0.0, 8.22, 2.25), Vector3(-8.0, 0.0, 0.0))
			for sx: float in [-1.0, 1.0]:
				var t: String = "R" if sx < 0.0 else "L"
				_lock(parent, "PompWave_%s" % t, Vector3(2.15, 1.65, 1.55), Vector3(sx * 2.95, 7.48, 3.72), Vector3(-10.0, sx * 16.0, sx * -8.0))
				_lock(parent, "PompTemple_%s" % t, Vector3(1.12, 2.85, 0.92), Vector3(sx * 3.82, 5.56, 3.90), Vector3(0.0, sx * 14.0, sx * 3.0))
		18: # 绵羊卷刘海（错落立体绒球卷团组成的软绵蓬松卷刘海）
			var wx18: Array[float] = [-2.95, -1.52, 0.0, 1.52, 2.95]
			var wy18: Array[float] = [6.36, 5.96, 6.26, 5.96, 6.36]
			var wz18: Array[float] = [4.26, 4.46, 4.38, 4.46, 4.26]
			for i in 5:
				_lock(parent, "WoolBang_%d" % i, Vector3(1.92, 2.55, 1.38), Vector3(wx18[i], wy18[i], wz18[i]), Vector3(-6.0 if (i % 2 == 0) else 5.0, 0.0, (float(i) - 2.0) * -6.0))
			for sx: float in [-1.0, 1.0]:
				var t: String = "R" if sx < 0.0 else "L"
				_lock(parent, "WoolCheekA_%s" % t, Vector3(1.66, 2.38, 1.34), Vector3(sx * 3.82, 4.25, 4.14), Vector3(4.0, sx * 12.0, sx * -8.0), "front_side")
				_lock(parent, "WoolCheekB_%s" % t, Vector3(1.52, 2.08, 1.24), Vector3(sx * 3.68, 2.62, 4.10), Vector3(-4.0, sx * 14.0, sx * 12.0), "front_side")
		19: # 编发额际线（横跨前额的 6 节柔顺连续法式编发发带 + 清透碎发）
			_lock(parent, "FrontBraidBase", Vector3(7.45, 1.32, 0.98), Vector3(0.0, 7.22, 4.16), Vector3(-4.0, 0.0, 0.0))
			for i in 6:
				var sgn := 1.0 if (i % 2 == 0) else -1.0
				var bx := (-2.5 + float(i)) * 1.24
				_lock(parent, "FrontBraid_%d" % i, Vector3(1.32, 1.12, 0.92), Vector3(bx, 7.26 + 0.05 * sgn, 4.28), Vector3(-4.0, 0.0, 14.0 * sgn))
			_lock(parent, "BraidWispL", Vector3(1.12, 2.22, 0.86), Vector3(-1.75, 5.95, 4.20), Vector3(-4.0, 0.0, 10.0))
			_lock(parent, "BraidWispR", Vector3(1.12, 2.22, 0.86), Vector3(1.75, 5.95, 4.20), Vector3(-4.0, 0.0, -10.0))
			for sx: float in [-1.0, 1.0]:
				var t: String = "R" if sx < 0.0 else "L"
				_lock(parent, "BraidCheek_%s" % t, Vector3(1.20, 4.35, 0.92), Vector3(sx * 3.72, 3.95, 4.10), Vector3(2.0, sx * 14.0, sx * 5.0), "front_side")
		20: # 凌乱翘碎发（干脆利落的错落少年碎发尖，充满元气冒险感）
			_lock(parent, "TousleRoot", Vector3(6.90, 2.15, 0.96), Vector3(0.0, 7.12, 4.18), Vector3(-4.0, 0.0, 0.0))
			var xs20: Array[float] = [-2.78, -1.42, 0.05, 1.48, 2.82]
			var hs20: Array[float] = [3.15, 3.85, 3.05, 3.75, 3.20]
			var rzs20: Array[float] = [18.0, 9.0, -11.0, 12.0, -19.0]
			var rxs20: Array[float] = [-9.0, -7.0, -11.0, -8.0, -10.0]
			for i in 5:
				_lock(parent, "Tousle_%d" % i, Vector3(1.62, hs20[i], 1.02), Vector3(xs20[i], 7.82 - hs20[i] * 0.48, 4.26 + (0.10 if (i % 2 == 1) else 0.0)), Vector3(rxs20[i], 0.0, rzs20[i]))
			for sx: float in [-1.0, 1.0]:
				var t: String = "R" if sx < 0.0 else "L"
				_lock(parent, "TousleFlick_%s" % t, Vector3(1.26, 2.85, 0.96), Vector3(sx * 3.92, 5.08, 4.06), Vector3(-6.0, sx * 14.0, sx * -20.0))


func _build_sides(parent: Node3D, style: int) -> void:
	for sx: float in [-1.0, 1.0]:
		var t: String = "R" if sx < 0.0 else "L"
		match style:
			1:
				_lock(parent, "WaveSideA_%s" % t, Vector3(1.48, 5.40, 3.75), Vector3(sx * 0.12, -2.60, -0.25), Vector3(0.0, 0.0, sx * -4.5))
				_lock(parent, "WaveSideB_%s" % t, Vector3(1.36, 3.55, 3.15), Vector3(sx * 0.32, -6.15, -0.55), Vector3(5.0, 0.0, sx * -10.0))
			2:
				_lock(parent, "JellyBowl_%s" % t, Vector3(1.55, 5.20, 4.35), Vector3(sx * 0.10, -2.50, -0.55), Vector3(0.0, 0.0, sx * 7.0))
			3:
				_lock(parent, "WolfUpper_%s" % t, Vector3(1.38, 3.15, 3.55), Vector3(sx * 0.32, -1.85, -1.05), Vector3(0.0, 0.0, sx * -12.0))
				_lock(parent, "WolfMid_%s" % t, Vector3(1.32, 3.15, 3.25), Vector3(sx * 0.52, -4.45, -1.25), Vector3(3.0, 0.0, sx * -16.0))
			4:
				_lock(parent, "SleekSide_%s" % t, Vector3(1.28, 5.40, 3.45), Vector3(0.0, -2.70, -0.25), Vector3(0.0, 0.0, sx * -3.0))
			5:
				_lock(parent, "BobSideA_%s" % t, Vector3(1.45, 4.25, 3.95), Vector3(sx * 0.08, -2.10, -0.35), Vector3(0.0, 0.0, sx * -2.0))
				_lock(parent, "BobSideB_%s" % t, Vector3(1.35, 2.65, 3.55), Vector3(sx * -0.12, -5.05, 0.05), Vector3(0.0, 0.0, sx * 15.0))
			6:
				_lock(parent, "LongSideBase_%s" % t, Vector3(1.38, 5.25, 3.55), Vector3(sx * 0.08, -2.55, -0.65), Vector3(2.0, 0.0, sx * -3.5))
				_lock(parent, "LongChestLockA_%s" % t, Vector3(1.18, 4.45, 1.55), Vector3(sx * -0.08, -5.15, 1.10), Vector3(3.0, 0.0, sx * 5.5))
				_lock(parent, "LongChestLockB_%s" % t, Vector3(1.02, 3.25, 1.35), Vector3(sx * -0.22, -8.25, 1.25), Vector3(4.0, 0.0, sx * 4.0))
			7:
				_lock(parent, "FluffySideA_%s" % t, Vector3(1.52, 4.45, 3.85), Vector3(sx * 0.18, -2.15, -0.55), Vector3(2.0, 0.0, sx * -6.5))
				_lock(parent, "FluffySideB_%s" % t, Vector3(1.62, 4.15, 3.45), Vector3(sx * 0.58, -5.45, -0.85), Vector3(5.0, 0.0, sx * -14.0))
				_lock(parent, "FluffySideC_%s" % t, Vector3(1.45, 3.25, 2.85), Vector3(sx * 0.95, -8.15, -1.05), Vector3(7.0, 0.0, sx * -18.0))
			8:
				_lock(parent, "StraightSideA_%s" % t, Vector3(1.32, 5.65, 3.65), Vector3(sx * 0.06, -2.75, -0.35), Vector3(0.0, 0.0, sx * -2.0))
				_lock(parent, "StraightSideB_%s" % t, Vector3(1.22, 4.85, 3.05), Vector3(sx * 0.14, -7.35, -0.35), Vector3(2.0, 0.0, sx * -3.5))
			9:
				_lock(parent, "CrownBraid_%s" % t, Vector3(1.15, 1.25, 4.45), Vector3(sx * 0.28, -0.85, -0.75), Vector3(4.0, 0.0, 0.0))
				_lock(parent, "OrchidSideA_%s" % t, Vector3(1.45, 4.85, 3.75), Vector3(sx * 0.12, -2.65, -0.55), Vector3(2.0, 0.0, sx * -4.5))
				_lock(parent, "OrchidSideB_%s" % t, Vector3(1.42, 3.85, 3.25), Vector3(sx * 0.38, -6.25, -0.75), Vector3(5.0, 0.0, sx * -11.0))
			10: # 潮鲸浪卷侧（蓬松垂肩海浪大卷，尾端外扬渐露冰青卷翘，收于腰际不遮裙摆与鲸尾）
				_lock(parent, "WhaleSideA_%s" % t, Vector3(1.55, 4.35, 3.85), Vector3(sx * 0.16, -2.12, -0.45), Vector3(2.0, 0.0, sx * -6.0))
				_lock(parent, "WhaleSideB_%s" % t, Vector3(1.68, 3.85, 3.35), Vector3(sx * 0.65, -5.25, -0.78), Vector3(5.0, 0.0, sx * -15.0))
				_lock(parent, "WhaleSideC_%s" % t, Vector3(1.55, 2.75, 2.75), Vector3(sx * 1.18, -7.45, -0.95), Vector3(7.0, 0.0, sx * -24.0))
			11: # 银羽锁骨侧（修长轻盈齐锁骨内扣侧发，干净利落露出雾蓝短盖肩袖与露臂袖套）
				_lock(parent, "SilverSideA_%s" % t, Vector3(1.38, 4.35, 3.65), Vector3(sx * 0.06, -2.10, -0.35), Vector3(1.0, 0.0, sx * -3.0))
				_lock(parent, "SilverSideB_%s" % t, Vector3(1.22, 3.35, 2.55), Vector3(sx * -0.22, -5.25, 0.28), Vector3(3.0, 0.0, sx * 12.0))
			12: # 露耳超短鬓（清爽收高短鬓角，完全露出侧颊与颈线，适配少年/精灵短发）
				_lock(parent, "CroppedSide_%s" % t, Vector3(1.22, 3.25, 3.45), Vector3(0.0, -1.62, -0.35), Vector3(0.0, 0.0, sx * -2.0))
				_lock(parent, "CroppedBurn_%s" % t, Vector3(1.06, 1.78, 1.16), Vector3(sx * -0.05, -3.48, 1.05), Vector3(0.0, 0.0, sx * 4.0))
			13: # 绵羊蓬蓬卷（圆润鼓胀的云朵绒球叠层侧发）
				_lock(parent, "WoolSideUpF_%s" % t, Vector3(1.88, 2.65, 2.55), Vector3(sx * 0.26, -1.45, 0.55), Vector3(4.0, 0.0, sx * -8.0))
				_lock(parent, "WoolSideUpB_%s" % t, Vector3(1.94, 2.65, 2.55), Vector3(sx * 0.34, -1.55, -1.55), Vector3(-4.0, 0.0, sx * -10.0))
				_lock(parent, "WoolSideMid_%s" % t, Vector3(2.10, 2.75, 2.95), Vector3(sx * 0.58, -3.75, -0.45), Vector3(5.0, 0.0, sx * -14.0))
				_lock(parent, "WoolSideLow_%s" % t, Vector3(1.86, 2.28, 2.45), Vector3(sx * 0.28, -5.65, -0.15), Vector3(-4.0, 0.0, sx * 10.0))
			14: # 外翘小鸭尾（复古俏皮齐颌向外翻翘的鸭尾侧发）
				_lock(parent, "FlipSideA_%s" % t, Vector3(1.38, 4.08, 3.85), Vector3(sx * 0.06, -2.04, -0.30), Vector3(0.0, 0.0, sx * -2.0))
				_lock(parent, "FlipSideB_%s" % t, Vector3(1.58, 2.68, 3.75), Vector3(sx * 0.64, -4.96, -0.18), Vector3(2.0, 0.0, sx * -28.0))
			15: # 垂耳细麻花（修长贴耳鬓角自然聚拢为 5 节立体菱形交错麻花侧辫 + 轻盈小尾刷）
				_lock(parent, "BraidSideTop_%s" % t, Vector3(1.16, 3.15, 2.55), Vector3(sx * 0.04, -1.58, 0.15), Vector3(0.0, 0.0, sx * -3.0))
				for bi in 5:
					var sgn := 1.0 if (bi % 2 == 0) else -1.0
					var bw := 1.22 - float(bi) * 0.05
					_lock(parent, "BraidSide_%d_%s" % [bi, t], Vector3(bw, 1.44, bw + 0.06), Vector3(sx * (0.12 - float(bi) * 0.03), -3.22 - float(bi) * 1.12, 0.96), Vector3(8.0 * sgn, 26.0 * sgn, sx * (7.0 * sgn)))
				_lock(parent, "BraidTip_%s" % t, Vector3(1.06, 1.38, 1.06), Vector3(sx * -0.02, -8.72, 0.96), Vector3(5.0, 0.0, sx * -8.0))
			16: # 螺旋蛋卷侧（经典复古洋娃娃感上丰下收 5 环立体螺旋蛋卷）
				_lock(parent, "RingSideTop_%s" % t, Vector3(1.24, 3.15, 2.75), Vector3(sx * 0.06, -1.58, -0.05), Vector3(0.0, 0.0, sx * -3.0))
				var rws16: Array[float] = [1.62, 2.08, 1.88, 1.48, 1.06]
				var rxs16: Array[float] = [0.28, 0.44, 0.36, 0.46, 0.38]
				var rzs16: Array[float] = [0.22, -0.06, 0.24, -0.04, 0.12]
				for ri in 5:
					var sgn := 1.0 if (ri % 2 == 0) else -1.0
					var rw := rws16[ri]
					_lock(parent, "RingSide_%d_%s" % [ri, t], Vector3(rw, 1.54, rw), Vector3(sx * rxs16[ri], -3.12 - float(ri) * 1.18, rzs16[ri]), Vector3(6.0 * sgn, 34.0 * sgn, sx * -6.0))


func _build_rear(parent: Node3D, style: int) -> void:
	_lock(parent, "OccipitalPillow", Vector3(8.25, 4.35, 2.25), Vector3(0.0, 5.55, -3.95), Vector3(6.0, 0.0, 0.0))
	var cb_h := 4.15 if style == 15 else 6.05
	var cb_y := 5.38 if style == 15 else 4.45
	for sxc: float in [-1.0, 1.0]:
		var stc: String = "R" if sxc < 0.0 else "L"
		_lock(parent, "CornerBridge_%s" % stc, Vector3(2.15, cb_h, 2.65), Vector3(sxc * 3.82, cb_y, -3.28), Vector3(4.0, sxc * -24.0, 0.0))
	match style:
		1:
			var xs: Array[float] = [-2.95, -1.48, 0.0, 1.48, 2.95]
			var zs: Array[float] = [-4.18, -4.52, -4.68, -4.52, -4.18]
			var rzs: Array[float] = [7.0, 3.5, 0.0, -3.5, -7.0]
			for i in 5:
				var h_off := 0.45 if i == 2 else (0.20 if i in [1, 3] else 0.0)
				_lock(parent, "WaveUpper_%d" % i, Vector3(2.02, 5.60, 2.15), Vector3(xs[i], 3.20, zs[i]), Vector3(4.5, 0.0, rzs[i]))
				_lock(parent, "WaveMid_%d" % i, Vector3(2.08, 4.65, 2.15), Vector3(xs[i] * 1.08, -0.55, zs[i] - 0.24), Vector3(7.5, 0.0, rzs[i] * 1.25))
				_lock(parent, "WaveTip_%d" % i, Vector3(1.72, 3.15 + h_off, 1.85), Vector3(xs[i] * 1.14, -3.45 - h_off * 0.4, zs[i] - 0.42), Vector3(4.5, 0.0, rzs[i] * 1.4))
		2:
			var xs2: Array[float] = [-2.80, -1.40, 0.0, 1.40, 2.80]
			var zs2: Array[float] = [-4.35, -4.70, -4.85, -4.70, -4.35]
			var rzs2: Array[float] = [5.5, 2.8, 0.0, -2.8, -5.5]
			for i in 5:
				_lock(parent, "JellyTop_%d" % i, Vector3(1.92, 4.75, 2.10), Vector3(xs2[i], 4.35, zs2[i]), Vector3(-4.0, 0.0, rzs2[i]))
			for sxj: float in [-1.0, 1.0]:
				var stj: String = "R" if sxj < 0.0 else "L"
				_lock(parent, "JellyTail_%s" % stj, Vector3(1.75, 7.40, 1.95), Vector3(sxj * 2.45, -0.25, -3.78), Vector3(3.0, 0.0, sxj * -4.5))
				_lock(parent, "JellyInnerTail_%s" % stj, Vector3(1.75, 7.80, 1.95), Vector3(sxj * 0.88, -0.45, -4.08), Vector3(3.0, 0.0, sxj * -1.8))
		3:
			var xs3: Array[float] = [-2.75, -0.95, 0.95, 2.75]
			var zs3: Array[float] = [-4.45, -4.78, -4.78, -4.45]
			var rzs3: Array[float] = [11.0, 4.0, -4.0, -11.0]
			for i in 4:
				_lock(parent, "WolfFlare_%d" % i, Vector3(1.95, 3.55, 2.05), Vector3(xs3[i], 3.05, zs3[i]), Vector3(11.0, 0.0, rzs3[i]))
				_lock(parent, "WolfMullet_%d" % i, Vector3(1.65, 4.15, 1.90), Vector3(xs3[i] * 0.96, 0.25, zs3[i] + 0.18), Vector3(6.0, 0.0, rzs3[i] * 0.75))
		4:
			var xs4: Array[float] = [-2.58, -0.92, 0.92, 2.58]
			var zs4: Array[float] = [-4.32, -4.65, -4.65, -4.32]
			var rzs4: Array[float] = [5.0, 2.0, -2.0, -5.0]
			for i in 4:
				_lock(parent, "SleekPrism_%d" % i, Vector3(1.98, 5.35, 1.95), Vector3(xs4[i], 3.95, zs4[i]), Vector3(4.0, 0.0, rzs4[i]))
		5:
			var xs5: Array[float] = [-2.85, -1.42, 0.0, 1.42, 2.85]
			var zs5: Array[float] = [-4.38, -4.78, -4.92, -4.78, -4.38]
			for i in 5:
				_lock(parent, "BobUpper_%d" % i, Vector3(1.96, 4.55, 2.10), Vector3(xs5[i], 4.25, zs5[i]), Vector3(-3.0, 0.0, (2.0 - float(i)) * 2.2))
				_lock(parent, "BobCurl_%d" % i, Vector3(1.88, 2.85, 1.95), Vector3(xs5[i] * 0.96, 1.15, zs5[i] + 0.42), Vector3(-14.0, 0.0, (2.0 - float(i)) * 2.8))
		6:
			var xs6: Array[float] = [-2.90, -1.45, 0.0, 1.45, 2.90]
			var zs6: Array[float] = [-4.05, -4.38, -4.52, -4.38, -4.05]
			var rzs6: Array[float] = [4.5, 2.0, 0.0, -2.0, -4.5]
			for i in 5:
				var extra := 0.85 if i == 2 else (0.45 if i in [1, 3] else 0.0)
				_lock(parent, "StraightUp_%d" % i, Vector3(1.98, 6.25, 2.15), Vector3(xs6[i], 3.10, zs6[i]), Vector3(3.0, 0.0, rzs6[i]))
				_lock(parent, "StraightDn_%d" % i, Vector3(1.88, 5.55 + extra, 2.05), Vector3(xs6[i] * 1.04, -1.85 - extra * 0.42, zs6[i] - 0.16), Vector3(2.5, 0.0, rzs6[i] * 1.1))
		7:
			var xs7: Array[float] = [-3.25, -1.65, 0.0, 1.65, 3.25]
			var zs7: Array[float] = [-4.12, -4.52, -4.68, -4.52, -4.12]
			var rzs7: Array[float] = [11.0, 5.5, 0.0, -5.5, -11.0]
			for i in 5:
				_lock(parent, "StarWaveA_%d" % i, Vector3(2.15, 5.50, 2.25), Vector3(xs7[i], 3.25, zs7[i]), Vector3(4.5, 0.0, rzs7[i]))
				_lock(parent, "StarWaveB_%d" % i, Vector3(2.28, 5.10, 2.25), Vector3(xs7[i] * 1.22, -0.85, zs7[i] - 0.28), Vector3(7.5, 0.0, rzs7[i] * 1.5))
				_lock(parent, "StarWaveC_%d" % i, Vector3(1.98, 4.05, 2.00), Vector3(xs7[i] * 1.38, -4.25, zs7[i] - 0.48), Vector3(5.0, 0.0, rzs7[i] * 1.8))
			for sx: float in [-1.0, 1.0]:
				var t: String = "R" if sx < 0.0 else "L"
				_lock(parent, "StarBillow_%s" % t, Vector3(2.05, 5.45, 2.05), Vector3(sx * 4.85, -0.55, -3.75), Vector3(7.0, sx * -18.0, sx * -22.0))
				_lock(parent, "StarBillowTip_%s" % t, Vector3(1.75, 3.85, 1.80), Vector3(sx * 5.75, -3.85, -3.95), Vector3(4.5, sx * -22.0, sx * -28.0))
		8:
			var xs8: Array[float] = [-3.05, -1.52, 0.0, 1.52, 3.05]
			var zs8: Array[float] = [-4.12, -4.48, -4.64, -4.48, -4.12]
			var rzs8: Array[float] = [8.5, 4.2, 0.0, -4.2, -8.5]
			for i in 5:
				var tip_ext := 1.05 if i == 2 else (0.55 if i in [1, 3] else 0.0)
				_lock(parent, "DragonHairA_%d" % i, Vector3(2.08, 5.65, 2.20), Vector3(xs8[i], 3.25, zs8[i]), Vector3(4.0, 0.0, rzs8[i]))
				_lock(parent, "DragonHairB_%d" % i, Vector3(2.05, 4.95, 2.15), Vector3(xs8[i] * 1.14, -0.85, zs8[i] - 0.25), Vector3(7.0, 0.0, rzs8[i] * 1.35))
				_lock(parent, "DragonHairC_%d" % i, Vector3(1.72, 3.95 + tip_ext, 1.90), Vector3(xs8[i] * 1.18, -4.25 - tip_ext * 0.35, zs8[i] - 0.48), Vector3(9.0, 0.0, rzs8[i] * 1.45))
			for sx: float in [-1.0, 1.0]:
				_lock(parent, "DragonCurl_%s" % ("R" if sx < 0.0 else "L"), Vector3(1.75, 4.45, 1.95), Vector3(sx * 4.45, 0.65, -3.65), Vector3(6.0, sx * -16.0, sx * -16.0))
		9:
			var xs9: Array[float] = [-3.10, -1.55, 0.0, 1.55, 3.10]
			var zs9: Array[float] = [-4.15, -4.52, -4.68, -4.52, -4.15]
			var rzs9: Array[float] = [9.0, 4.5, 0.0, -4.5, -9.0]
			for i in 5:
				_lock(parent, "OrchidBackA_%d" % i, Vector3(2.12, 5.35, 2.20), Vector3(xs9[i], 3.35, zs9[i]), Vector3(4.0, 0.0, rzs9[i]))
				_lock(parent, "OrchidBackB_%d" % i, Vector3(2.18, 4.65, 2.15), Vector3(xs9[i] * 1.16, -0.65, zs9[i] - 0.26), Vector3(7.0, 0.0, rzs9[i] * 1.4))
				_lock(parent, "OrchidBackC_%d" % i, Vector3(1.85, 2.95, 1.90), Vector3(xs9[i] * 1.22, -3.35, zs9[i] - 0.42), Vector3(4.0, 0.0, rzs9[i] * 1.6))
		10:
			var xs10: Array[float] = [-2.95, -1.48, 0.0, 1.48, 2.95]
			var zs10: Array[float] = [-4.02, -4.36, -4.50, -4.36, -4.02]
			var rzs10: Array[float] = [5.5, 2.5, 0.0, -2.5, -5.5]
			for i in 5:
				var extra := 1.15 if i == 2 else (0.60 if i in [1, 3] else 0.0)
				_lock(parent, "WolfLongA_%d" % i, Vector3(1.96, 6.45, 2.15), Vector3(xs10[i], 3.10, zs10[i]), Vector3(3.5, 0.0, rzs10[i]))
				_lock(parent, "WolfLongB_%d" % i, Vector3(1.86, 6.35 + extra, 2.00), Vector3(xs10[i] * 1.08, -2.25 - extra * 0.42, zs10[i] - 0.22), Vector3(4.5, 0.0, rzs10[i] * 1.3))
		11: # 潮鲸海浪卷（丰盈水波大卷 + 双侧飘逸外卷海浪尾，收在腰裙上方完整露出大鲸鱼摆尾与白围裙蝴蝶结）
			var xs11: Array[float] = [-3.20, -1.60, 0.0, 1.60, 3.20]
			var zs11: Array[float] = [-4.12, -4.50, -4.64, -4.50, -4.12]
			var rzs11: Array[float] = [11.5, 5.5, 0.0, -5.5, -11.5]
			for i in 5:
				_lock(parent, "WhaleWaveA_%d" % i, Vector3(2.12, 5.15, 2.18), Vector3(xs11[i], 3.35, zs11[i]), Vector3(4.5, 0.0, rzs11[i]))
				_lock(parent, "WhaleWaveB_%d" % i, Vector3(2.26, 4.25, 2.12), Vector3(xs11[i] * 1.24, -0.35, zs11[i] - 0.24), Vector3(7.5, 0.0, rzs11[i] * 1.5))
				_lock(parent, "WhaleWaveC_%d" % i, Vector3(1.98, 2.75, 1.88), Vector3(xs11[i] * 1.40, -2.85, zs11[i] - 0.40), Vector3(5.0, 0.0, rzs11[i] * 1.85))
			for sx: float in [-1.0, 1.0]:
				var t: String = "R" if sx < 0.0 else "L"
				_lock(parent, "WhaleBillow_%s" % t, Vector3(1.95, 4.15, 1.95), Vector3(sx * 4.48, 0.35, -3.65), Vector3(7.0, sx * -18.0, sx * -20.0))
				_lock(parent, "WhaleBillowTip_%s" % t, Vector3(1.75, 2.45, 1.72), Vector3(sx * 5.05, -1.65, -3.75), Vector3(4.5, sx * -20.0, sx * -26.0))
		12: # 银羽齐肩卷（清透层次感齐肩银发，干净收于肩背处完整露出新中式旗袍与裙摆）
			var xs12: Array[float] = [-2.95, -1.48, 0.0, 1.48, 2.95]
			var zs12: Array[float] = [-4.15, -4.50, -4.64, -4.50, -4.15]
			var rzs12: Array[float] = [8.0, 4.0, 0.0, -4.0, -8.0]
			for i in 5:
				var mid_ext := 0.55 if i == 2 else (0.25 if i in [1, 3] else 0.0)
				_lock(parent, "SilverRearA_%d" % i, Vector3(2.02, 4.65, 2.08), Vector3(xs12[i], 3.55, zs12[i]), Vector3(3.5, 0.0, rzs12[i]))
				_lock(parent, "SilverRearB_%d" % i, Vector3(1.88, 3.45 + mid_ext, 1.90), Vector3(xs12[i] * 1.08, -0.15 - mid_ext * 0.35, zs12[i] - 0.18), Vector3(7.0, 0.0, rzs12[i] * 1.25))
		13: # 外翘小波波（复古俏皮发尾整体外翻翘起的齐肩波波头）
			var xs13: Array[float] = [-2.88, -1.44, 0.0, 1.44, 2.88]
			var zs13: Array[float] = [-4.32, -4.68, -4.82, -4.68, -4.32]
			var rzs13: Array[float] = [7.0, 3.5, 0.0, -3.5, -7.0]
			for i in 5:
				_lock(parent, "FlipBobUp_%d" % i, Vector3(1.98, 4.45, 2.05), Vector3(xs13[i], 4.28, zs13[i]), Vector3(2.0, 0.0, rzs13[i]))
				_lock(parent, "FlipBobOut_%d" % i, Vector3(2.08, 2.75, 2.05), Vector3(xs13[i] * 1.12, 1.12, zs13[i] - 0.58), Vector3(24.0, 0.0, rzs13[i] * 1.6))
			for sxf: float in [-1.0, 1.0]:
				_lock(parent, "FlipBobWing_%s" % ("R" if sxf < 0.0 else "L"), Vector3(1.88, 2.55, 1.95), Vector3(sxf * 4.45, 1.25, -3.35), Vector3(16.0, sxf * -20.0, sxf * -24.0))
		14: # 蓬松绵羊卷（圆鼓鼓云朵绒球错落排布的羊羔卷后发）
			var xs14: Array[float] = [-3.05, -1.52, 0.0, 1.52, 3.05]
			var zs14: Array[float] = [-4.55, -5.05, -5.22, -5.05, -4.55]
			for i in 5:
				var yo := 0.35 if (i % 2 == 0) else -0.25
				_lock(parent, "WoolRearUp_%d" % i, Vector3(2.25, 3.25, 2.38), Vector3(xs14[i], 4.45 + yo, zs14[i]), Vector3(6.0 if (i % 2 == 0) else -4.0, 0.0, (2.0 - float(i)) * 5.0))
				_lock(parent, "WoolRearLo_%d" % i, Vector3(2.38, 3.15, 2.45), Vector3(xs14[i] * 1.12, 1.42 - yo * 0.6, zs14[i] - 0.32), Vector3(10.0, 0.0, (2.0 - float(i)) * 7.5))
			for sxf: float in [-1.0, 1.0]:
				_lock(parent, "WoolRearCloud_%s" % ("R" if sxf < 0.0 else "L"), Vector3(2.15, 3.15, 2.25), Vector3(sxf * 4.55, 2.45, -3.45), Vector3(6.0, sxf * -18.0, sxf * -16.0))
		15: # 精灵超短发（利落贴颈双层羽化收高的少年/精灵超短发，干净自然露出后颈）
			var xs15: Array[float] = [-2.55, -0.88, 0.88, 2.55]
			var zs15: Array[float] = [-4.15, -4.46, -4.46, -4.15]
			var rzs15: Array[float] = [4.0, 1.5, -1.5, -4.0]
			for i in 4:
				_lock(parent, "PixieRear_%d" % i, Vector3(1.96, 3.45, 1.66), Vector3(xs15[i], 4.88, zs15[i]), Vector3(-8.0, 0.0, rzs15[i]))
				_lock(parent, "PixieNape_%d" % i, Vector3(1.88, 2.15, 1.42), Vector3(xs15[i] * 0.96, 2.88, zs15[i] + 0.38), Vector3(-18.0, 0.0, rzs15[i] * 0.8))
		16: # 刺猬翘短发（蓬松错落不对称向外放射挑翘的元气短发后脑勺）
			var xs16: Array[float] = [-2.75, -0.95, 0.95, 2.75]
			var zs16: Array[float] = [-4.45, -4.85, -4.85, -4.45]
			var rzs16: Array[float] = [14.0, 5.0, -5.0, -14.0]
			var hu16: Array[float] = [2.95, 3.35, 3.10, 2.85]
			var hl16: Array[float] = [2.65, 3.05, 2.95, 2.55]
			var rxu16: Array[float] = [20.0, 28.0, 24.0, 18.0]
			var rxl16: Array[float] = [26.0, 34.0, 30.0, 22.0]
			for i in 4:
				_lock(parent, "SpikeUp_%d" % i, Vector3(1.94, hu16[i], 2.08), Vector3(xs16[i], 4.68, zs16[i] - 0.16), Vector3(rxu16[i], 0.0, rzs16[i]))
				_lock(parent, "SpikeLo_%d" % i, Vector3(1.74, hl16[i], 1.94), Vector3(xs16[i] * 1.10, 2.15, zs16[i] - 0.44), Vector3(rxl16[i], 0.0, rzs16[i] * 1.35))
			_lock(parent, "SpikeCrownMid", Vector3(2.15, 2.25, 1.92), Vector3(0.18, 6.28, -4.78), Vector3(32.0, 0.0, -6.0))
			for sxs: float in [-1.0, 1.0]:
				_lock(parent, "SpikeTuft_%s" % ("R" if sxs < 0.0 else "L"), Vector3(1.72, 2.35, 1.85), Vector3(sxs * 4.42, 3.25, -3.28), Vector3(14.0, sxs * -18.0, sxs * -28.0))
		17: # 复古水波纹（三层起伏清晰凹凸 Z 深度的复古 S 形水波纹中长发）
			var xs17: Array[float] = [-2.95, -1.48, 0.0, 1.48, 2.95]
			var zs17: Array[float] = [-4.32, -4.68, -4.82, -4.68, -4.32]
			var rzs17: Array[float] = [6.0, 3.0, 0.0, -3.0, -6.0]
			for i in 5:
				_lock(parent, "CrimpedA_%d" % i, Vector3(2.04, 3.45, 2.15), Vector3(xs17[i], 4.35, zs17[i] - 0.12), Vector3(12.0, 0.0, rzs17[i]))
				_lock(parent, "CrimpedB_%d" % i, Vector3(2.00, 3.35, 2.08), Vector3(xs17[i] * 1.04, 1.38, zs17[i] + 0.48), Vector3(-14.0, 0.0, rzs17[i] * 1.1))
				_lock(parent, "CrimpedC_%d" % i, Vector3(2.06, 3.35, 2.12), Vector3(xs17[i] * 1.12, -1.52, zs17[i] - 0.36), Vector3(14.0, 0.0, rzs17[i] * 1.25))


func build_hair(part: String) -> void:
	var parent: Node3D = curtains[part]
	_clear_children(parent)
	side_locks = side_locks.filter(func(pair: Array) -> bool: return is_instance_valid(pair[0]))
	front_locks = front_locks.filter(func(pair: Array) -> bool: return is_instance_valid(pair[0]))
	_last_hair_lift_r = -1.0
	_last_hair_lift_l = -1.0
	var style: int = int(book.settings[P.hair_slot(part)])
	if not P.enabled(part, style):
		return
	var st := Patch.new("hair")
	_active_hair_batch = st
	_active_hair_parent = parent
	if part == "侧发":
		_active_side_batch_r = Patch.new("hair")
		_active_side_batch_l = Patch.new("hair")
	elif part == "前发":
		_active_front_batch_r = Patch.new("hair")
		_active_front_batch_l = Patch.new("hair")
	if part != "头顶":
		if style == 0:
			clover(parent, part)
		elif part == "前发":
			_build_bangs(parent, style)
		elif part == "侧发":
			_build_sides(parent, style)
		elif part == "后发":
			_build_rear(parent, style)
	else:
		if not (int(book.settings.get("hat", 0)) in P.FULL_CROWN_HATS):
			hair_box(parent, "CrownCap", Vector3(7.65, CROWN_CAP_HEIGHT_U, 7.65), Rect2i(49, 1, 14, 14), Vector3(0.0, CROWN_CAP_CENTER_Y_U, 0.0))
	if part == "侧发":
		var mr := (_active_side_batch_r as Patch).attach(parent, mats["hair"], "SideLocks_R")
		if mr != null:
			side_locks.append([mr, mr.transform, -1.0])
		var ml := (_active_side_batch_l as Patch).attach(parent, mats["hair"], "SideLocks_L")
		if ml != null:
			side_locks.append([ml, ml.transform, 1.0])
		_active_side_batch_r = null
		_active_side_batch_l = null
	elif part == "前发":
		var fr := (_active_front_batch_r as Patch).attach(parent, mats["hair"], "FrontLocks_R")
		if fr != null:
			front_locks.append([fr, fr.transform, -1.0])
		var fl := (_active_front_batch_l as Patch).attach(parent, mats["hair"], "FrontLocks_L")
		if fl != null:
			front_locks.append([fl, fl.transform, 1.0])
		_active_front_batch_r = null
		_active_front_batch_l = null
	_active_hair_batch = null
	_active_hair_parent = null
	var r := P.rect("hair", part)
	match part:
		"前发":
			r.size.y = 16
			st.plane(Vector3(0.0, 4.0, 4.0 + HAIR_SHELL_OFFSET_U), Vector3.RIGHT * 8.0, Vector3.DOWN * 8.0, Vector3.BACK, part, 0, r)
		"侧发":
			r.size.y = 16
			for sx: float in [-1.0, 1.0]:
				st.plane(Vector3(sx * (4.0 + HAIR_SHELL_OFFSET_U), 4.0, 0.0), Vector3.BACK * 8.0, Vector3.DOWN * 8.0, Vector3.RIGHT * sx, part, 0, r)
		"后发":
			r.size.y = 16
			st.plane(Vector3(0.0, 4.0, -(4.0 + HAIR_SHELL_OFFSET_U)), Vector3.LEFT * 8.0, Vector3.DOWN * 8.0, Vector3.FORWARD, part, 0, r)
		"头顶":
			r.size.y = 16
			st.plane(Vector3(0.0, 8.0 + HAIR_SHELL_OFFSET_U, 0.0), Vector3.RIGHT * 8.0, Vector3.BACK * 8.0, Vector3.UP, part, 0, r)
	st.attach(parent, mats["hair"], part + "发底")


func _apply_hair_avoidance(lift_r: float, lift_l: float) -> void:
	if is_equal_approx(lift_r, _last_hair_lift_r) and is_equal_approx(lift_l, _last_hair_lift_l):
		return
	_last_hair_lift_r = lift_r
	_last_hair_lift_l = lift_l
	var raise := maxf(lift_r, lift_l)
	locks_rig.position.z = -raise * 2.35 * U
	for pair_v in side_locks:
		var pair: Array = pair_v
		var obj: MeshInstance3D = pair[0]
		if not is_instance_valid(obj):
			continue
		var rest: Transform3D = pair[1]
		var sx_s: float = float(pair[2]) if pair.size() >= 3 else (-1.0 if rest.origin.x < 0.0 else 1.0)
		var weight := smoothstep(0.0, 0.85, lift_r if sx_s < 0.0 else lift_l)
		var axis := Vector3(0.0, 7.1, 1.88) * U
		var swing := Basis(Vector3.RIGHT, deg_to_rad(26.0 * weight))
		obj.transform = Transform3D(swing * rest.basis, axis + swing * (rest.origin - axis))
	for pair_v in front_locks:
		var pair: Array = pair_v
		var obj: MeshInstance3D = pair[0]
		if not is_instance_valid(obj):
			continue
		var rest: Transform3D = pair[1]
		var sx := float(pair[2]) if pair.size() >= 3 else signf(rest.origin.x)
		var weight := smoothstep(0.0, 0.85, lift_r if sx < 0.0 else lift_l)
		var axis := Vector3(sx * 3.6, 7.4, 4.15) * U
		var swing := Basis(Vector3.BACK, deg_to_rad(-sx * 12.0 * weight))
		obj.transform = Transform3D(swing * rest.basis, axis + swing * (rest.origin - axis) + Vector3(-sx * 0.45 * weight, 0.35 * weight, 0.55 * weight) * U)
	for pair_v in braid_locks:
		var pair: Array = pair_v
		var node: Node3D = pair[0] as Node3D
		if node == null or not is_instance_valid(node):
			continue
		if pair.size() >= 3:
			var side_sign_x: float = float(pair[2])
			var weight_p := smoothstep(0.0, 0.85, lift_r if side_sign_x < 0.0 else lift_l)
			node.rotation = Vector3(deg_to_rad(30.0 * weight_p), 0.0, 0.0)
		else:
			var rest: Transform3D = pair[1]
			var weight := smoothstep(0.0, 0.85, lift_r if rest.origin.x < 0.0 else lift_l)
			var axis := Vector3(0.0, 6.2, 0.5) * U
			var swing := Basis(Vector3.RIGHT, deg_to_rad(30.0 * weight))
			node.transform = Transform3D(swing * rest.basis, axis + swing * (rest.origin - axis))


func trigger_fitting_reaction(kind: String) -> void:
	var clean := kind.strip_edges()
	if clean == "wetsuit":
		clean = "outfit"
	_react_kind = clean
	_react_t = 0.0
	match clean:
		"outfit", "top":
			_react_dur = 0.42
		"bottom":
			_react_dur = 0.44
		"shoes":
			_react_dur = 0.42
		"hat", "clip", "glasses", "pin":
			_react_dur = 0.40
		"back":
			_react_dur = 0.46
		"confirm":
			_react_dur = 0.55
		_:
			_react_kind = ""
			_react_dur = 0.0


func is_playing_fitting_reaction() -> bool:
	return _react_dur > 0.0 and _react_t < _react_dur


func _fitting_reaction_wants_blink() -> bool:
	if _react_dur <= 0.0 or _react_t >= _react_dur:
		return false
	if _react_kind == "confirm":
		return true
	if _react_kind in ["hat", "clip", "glasses", "pin"]:
		var u := clampf(_react_t / _react_dur, 0.0, 1.0)
		return u >= 0.25 and u <= 0.65
	return false


func _apply_fitting_reaction_overlay(dt: float, apply_joints: bool = true) -> void:
	if _react_dur <= 0.0:
		return
	_react_t += maxf(dt, 0.0)
	if _react_t >= _react_dur:
		_react_kind = ""
		_react_t = 0.0
		_react_dur = 0.0
		return
	if not apply_joints:
		return
	var u := clampf(_react_t / _react_dur, 0.0, 1.0)
	var env := sin(u * PI)
	var r_up: Node3D = joints.get("右臂", null) as Node3D
	var l_up: Node3D = joints.get("左臂", null) as Node3D
	var r_low: Node3D = joints.get("右手", null) as Node3D
	var r_leg: Node3D = joints.get("右腿", null) as Node3D
	var l_leg: Node3D = joints.get("左腿", null) as Node3D
	match _react_kind:
		"outfit", "top":
			root_pelvis.position.y += absf(sin(u * PI * 2.0)) * 0.35 * U
			if r_up != null:
				r_up.rotation_degrees += Vector3(-18.0 * env, 0.0, -22.0 * env)
			if l_up != null:
				l_up.rotation_degrees += Vector3(-18.0 * env, 0.0, 22.0 * env)
			head_pivot.rotation_degrees.x += 9.0 * env
		"bottom":
			var sway := sin(u * PI * 2.0) * env
			torso_pivot.rotation_degrees.y += sway * 16.0
			root_pelvis.rotation_degrees.y += -sway * 10.0
			if r_up != null:
				r_up.rotation_degrees.z += -14.0 * env
			if l_up != null:
				l_up.rotation_degrees.z += 14.0 * env
		"shoes":
			if u < 0.5 and r_leg != null:
				r_leg.rotation_degrees.x += -26.0 * sin(u * 2.0 * PI)
			elif u >= 0.5 and l_leg != null:
				l_leg.rotation_degrees.x += -26.0 * sin((u - 0.5) * 2.0 * PI)
			head_pivot.rotation_degrees.x += 7.0 * env
		"hat", "clip", "glasses", "pin":
			if r_up != null:
				r_up.rotation_degrees += Vector3(-78.0, 18.0, -34.0) * env
			if r_low != null:
				r_low.rotation_degrees.z += -42.0 * env
			head_pivot.rotation_degrees.z += -6.0 * env
		"back":
			torso_pivot.rotation_degrees.y += 18.0 * env
			head_pivot.rotation_degrees.y += 22.0 * env
		"confirm":
			var ease_u := u * u * (3.0 - 2.0 * u)
			root_pelvis.rotation_degrees.y += ease_u * 360.0
			root_pelvis.position.y += sin(u * PI) * 1.15 * U
			if r_up != null:
				r_up.rotation_degrees.z += -38.0 * env
			if l_up != null:
				l_up.rotation_degrees.z += 38.0 * env


func pose(dt: float) -> void:
	if not _initialized:
		return
	var rate := dt / 0.16
	clock += dt
	blink_clock = fmod(blink_clock + dt, 3.4)
	var want_closed := expression == 1 or (expression == 2 and not editing_face and blink_clock > 3.26)
	walk = move_toward(walk, float(mode == 1), rate)
	seat = move_toward(seat, float(mode == 4), rate)
	var s := sin(clock * 7.4) * walk
	var bounce := floorf(absf(s) * 1.45) * 0.5 if _pixel_perfect_enabled else (absf(s) * 0.24)
	root_pelvis.position = Vector3(0.0, (bounce - seat * float(metrics["seat_drop"])) * U, 0.0)
	root_pelvis.rotation_degrees = Vector3.ZERO
	torso_pivot.rotation_degrees = Vector3.ZERO
	for k in 2:
		var target := float(mode == 3 or mode == (2 if k == 0 else 5))
		lift[k] = move_toward(lift[k], target, rate)
		var f := smoothstep(0.0, 1.0, lift[k])
		var sign_x := float(2 * k - 1)
		var side: String = ["右", "左"][k]
		var up: Node3D = joints[side + "臂"]
		var lower: Node3D = joints[side + "手"]
		var leg: Node3D = joints[side + "腿"]
		leg.rotation.x = lerpf(-sign_x * s * 0.50, deg_to_rad(-78.0), seat)
		up.position = Vector3(sign_x * 3.16, float(metrics["shoulder_y"]) + 0.24 - 0.64 * f, f * 1.44) * U
		up.rotation_degrees = Vector3(sign_x * s * 22.0 * (1.0 - f), -sign_x * 38.0 * f, sign_x * lerpf(14.0 + seat * 2.5, 94.0, f))
		lower.rotation_degrees = Vector3(0.0, 0.0, sign_x * f * (38.0 + sin(clock * 8.2) * 8.5))
	var both := minf(lift[0], lift[1])
	var one := lift[0] - lift[1]
	var studio_prof_yaw := 0.0
	if not painting_mode and not editing_face:
		var cur_y := wrapf(rotation_degrees.y, -180.0, 180.0)
		var abs_y := absf(cur_y)
		if abs_y > 54.0 and abs_y < 120.0:
			var prof_w := 1.0 - clampf(absf(abs_y - 84.0) / 34.0, 0.0, 1.0)
			studio_prof_yaw = -signf(cur_y) * 18.0 * prof_w
		elif abs_y < 28.0:
			var front_w := 1.0 - clampf(abs_y / 28.0, 0.0, 1.0)
			studio_prof_yaw = FRONT_HEAD_YAW_DEG * front_w
	head_pivot.rotation_degrees = Vector3(-3.0 * both, one * 3.0 + studio_prof_yaw, 0.0 if _pixel_perfect_enabled else (-one * 3.5 + s * 1.6))
	head_pivot.position = Vector3(0.0, float(metrics["body_h"]), 0.0) * U
	_apply_fitting_reaction_overlay(dt, true)
	if not editing_face and _fitting_reaction_wants_blink():
		want_closed = true
	set_blink(want_closed)
	_apply_hair_avoidance(lift[0], lift[1])
	_sync_pixel_snap_origin()


func apply_game_pose(dt: float, p: Dictionary) -> void:
	if not _initialized:
		return
	_game_clock += maxf(dt, 0.0)
	var moving := bool(p.get("moving", false))
	var stride_phase := float(p.get("stride_phase", 0.0))
	var run_ratio := clampf(float(p.get("run_ratio", 0.5)), 0.0, 1.0)
	var seat_target := clampf(float(p.get("seat_weight", 0.0)), 0.0, 1.0)
	var seat_z_bias_m := float(p.get("seat_z_bias", 0.0))
	var lie_target := clampf(float(p.get("lying_weight", 0.0)), 0.0, 1.0)
	var reading := bool(p.get("reading", false))
	var swim_active := bool(p.get("swim_active", false))
	var blinking := bool(p.get("blinking", false))
	var arm_hold := int(p.get("arm_hold_mode", 0))
	var holding_umbrella := bool(p.get("holding_umbrella", false))
	var umbrella_side_open := clampf(float(p.get("umbrella_side_open", 0.0)), 0.0, 1.0)
	var hand_side := int(p.get("hand_side", 1))
	var fishing_phase := String(p.get("fishing_phase", ""))
	var fishing_phase_t := float(p.get("fishing_phase_t", 0.0))
	var tool_act: Dictionary = p.get("tool_action", {}) as Dictionary
	var allow_seated_act := bool(tool_act.get("seated_ok", false))
	var has_tool_act := not tool_act.is_empty() and lie_target < 0.4 and (seat_target < 0.4 or allow_seated_act)
	var greet_w := clampf(float(p.get("greet_weight", 0.0)), 0.0, 1.0)
	var target_yaw_rad := float(p.get("yaw_rad", 0.0))
	var target_prof_yaw := float(p.get("profile_head_yaw_deg", 0.0))
	var target_gaze_yaw := clampf(float(p.get("gaze_yaw_deg", 0.0)), -26.0, 26.0)
	var target_gaze_pitch := clampf(float(p.get("gaze_pitch_deg", 0.0)), -20.0, 16.0)
	var instant := bool(p.get("instant", false))

	# Smooth 3D voxel turnaround interpolation when moving/turning (never snaps instantaneously like a 2D flip!)
	if instant or not _game_yaw_initialized:
		_game_yaw_initialized = true
		_game_yaw_rad = target_yaw_rad
		_game_prof_head_yaw = target_prof_yaw
		_game_gaze_yaw = target_gaze_yaw
		_game_gaze_pitch = target_gaze_pitch
	elif dt > 0.0:
		var diff := angle_difference(_game_yaw_rad, target_yaw_rad)
		if absf(diff) > PI - 0.06:
			diff = _last_turn_sign * PI
		elif absf(diff) > 0.05:
			_last_turn_sign = 1.0 if diff >= 0.0 else -1.0
		var turn_step := absf(diff) * (1.0 - exp(-11.5 * dt))
		var min_step := deg_to_rad(360.0) * dt
		var max_step := deg_to_rad(960.0) * dt
		var step_rad := clampf(maxf(turn_step, min_step), 0.0, max_step)
		if absf(diff) <= step_rad:
			_game_yaw_rad = target_yaw_rad
		else:
			_game_yaw_rad = wrapf(_game_yaw_rad + signf(diff) * step_rad, -PI, PI)
		var head_step := maxf(absf(target_prof_yaw - _game_prof_head_yaw) * 12.0, 140.0) * dt
		_game_prof_head_yaw = move_toward(_game_prof_head_yaw, target_prof_yaw, head_step)
		var gaze_step := 105.0 * dt
		_game_gaze_yaw = move_toward(_game_gaze_yaw, target_gaze_yaw, gaze_step)
		_game_gaze_pitch = move_toward(_game_gaze_pitch, target_gaze_pitch, gaze_step)

	rotation = Vector3(0.0, _game_yaw_rad, 0.0)
	var want_closed := blinking

	var blend_step := 1.0 if instant else (0.0 if dt <= 0.0 else clampf(dt / 0.12, 0.0, 1.0))
	if blend_step > 0.0:
		_game_walk_blend = move_toward(_game_walk_blend, 1.0 if moving else 0.0, blend_step)
		_game_seat_blend = seat_target if instant else move_toward(_game_seat_blend, seat_target, blend_step)
		_game_lie_blend = lie_target if instant else move_toward(_game_lie_blend, lie_target, blend_step)
		_game_swim_blend = move_toward(_game_swim_blend, 1.0 if swim_active else 0.0, blend_step)

	# Quantize walk cadence to 12 crisp pixel-art animation steps & exact 0.5-voxel (1-game-pixel) vertical bounce!
	var rest_w := maxf(_game_seat_blend, _game_lie_blend)
	var q_phase := roundf(stride_phase / (TAU / 12.0)) * (TAU / 12.0) if _pixel_perfect_enabled else stride_phase
	var q_walk := 1.0 if (_pixel_perfect_enabled and _game_walk_blend > 0.35) else (0.0 if _pixel_perfect_enabled else _game_walk_blend)
	var s := sin(q_phase) * q_walk * (1.0 - rest_w)
	var swim_wave := sin(_game_clock * 5.2) * _game_swim_blend
	var walk_amp := lerpf(0.75, 1.10, run_ratio)
	var bounce := floorf(absf(s) * 1.45) * 0.5 if _pixel_perfect_enabled else (absf(s) * 0.22 * walk_amp)

	# Seated rests the underside of thighs/boots/skirt (-1.24 U below hip) cleanly ON cushion top y=0 (+1.30 U pivot)
	# and shifts forward by seat_z_bias so the back clears the backrest and boots sit at the front edge!
	# Bed lying centers the body midpoint at origin (0, 0, 0) with mattress top at y=0 and local +Z -> feet.
	var seat_y_drop := float(metrics["leg_h"]) - 1.30
	var hold_k := 0 if hand_side >= 0 else 1
	var hold_sx := -1.0 if hold_k == 0 else 1.0
	var act_pelvis_x_u := (float(tool_act.get("pelvis_x_v", 0.0)) * 0.5) if has_tool_act else 0.0
	var act_pelvis_y_u := (float(tool_act.get("pelvis_y_v", 0.0)) * 0.5) if has_tool_act else 0.0
	var act_pelvis_z_u := (float(tool_act.get("pelvis_z_v", 0.0)) * 0.5) if has_tool_act else 0.0
	var act_spin_deg := float(tool_act.get("pelvis_spin_deg", 0.0)) if has_tool_act else 0.0
	var act_pelvis_pitch := float(tool_act.get("pelvis_pitch_deg", 0.0)) if has_tool_act else 0.0
	var act_pelvis_roll := float(tool_act.get("pelvis_roll_deg", 0.0)) if has_tool_act else 0.0
	var act_head_pillow_z_u := float(tool_act.get("head_pillow_z_u", 0.0)) if has_tool_act else 0.0
	var act_torso_rot: Vector3 = (tool_act.get("torso_rot_deg", Vector3.ZERO) as Vector3) if has_tool_act else Vector3.ZERO
	if has_tool_act and bool(tool_act.get("happy_blink", false)):
		want_closed = true
	if not has_tool_act and not fishing_phase.is_empty() and rest_w < 0.4:
		match fishing_phase:
			"casting":
				var ct_f := clampf(fishing_phase_t / 0.60, 0.0, 1.0)
				if ct_f < 0.36:
					var uu_f := ct_f / 0.36
					var sm_f := uu_f * uu_f * (3.0 - 2.0 * uu_f)
					act_torso_rot = Vector3(lerpf(0.0, -14.0, sm_f), lerpf(0.0, hold_sx * 16.0, sm_f), 0.0)
					act_pelvis_y_u = 0.20 * sm_f
				elif ct_f < 0.72:
					var ww_f := (ct_f - 0.36) / 0.36
					var eo_f := 1.0 - pow(1.0 - ww_f, 3.0)
					act_torso_rot = Vector3(lerpf(-14.0, 16.0, eo_f), lerpf(hold_sx * 16.0, -hold_sx * 14.0, eo_f), 0.0)
					act_pelvis_y_u = lerpf(0.20, -0.35, eo_f)
				else:
					var st_f := (ct_f - 0.72) / 0.28
					act_torso_rot = Vector3(lerpf(16.0, 0.0, st_f), lerpf(-hold_sx * 14.0, 0.0, st_f), 0.0)
					act_pelvis_y_u = lerpf(-0.35, 0.0, st_f)
			"biting":
				act_torso_rot = Vector3(-11.0 + sin(fishing_phase_t * 32.0) * 3.5, hold_sx * 8.0, 0.0)
				act_pelvis_y_u = -0.25
			"reeling":
				var rc_f := sin(fposmod(fishing_phase_t * 3.2, 1.0) * PI)
				act_torso_rot = Vector3(lerpf(-6.0, -16.0, rc_f), hold_sx * lerpf(6.0, 14.0, rc_f), 0.0)
				act_pelvis_y_u = -0.25 * rc_f
			"landed":
				var lc_f := absf(sin(clampf(fishing_phase_t / 0.56, 0.0, 1.0) * PI * 2.0))
				act_torso_rot = Vector3(-8.0, 0.0, 0.0)
				act_pelvis_y_u = 0.65 * lc_f
	var eff_act_pelvis_y := act_pelvis_y_u * lerpf(1.0, 0.32, _game_seat_blend)
	var stand_or_sit_y := bounce + eff_act_pelvis_y - _game_seat_blend * seat_y_drop
	var seat_z_u := clampf(seat_z_bias_m / U, 0.0, 2.4) * _game_seat_blend
	var body_h_u := float(metrics["body_h"])
	var lie_y := 1.75
	var lie_z := (body_h_u + 8.0) * 0.5
	root_pelvis.position = Vector3(act_pelvis_x_u * (1.0 - rest_w), lerpf(stand_or_sit_y, lie_y, _game_lie_blend), lerpf(seat_z_u + act_pelvis_z_u * (1.0 - rest_w), lie_z, _game_lie_blend)) * U
	if absf(act_pelvis_pitch) > 0.01 and rest_w < 0.4:
		root_pelvis.basis = (Basis(Vector3.RIGHT, deg_to_rad(act_pelvis_pitch)) * Basis(Vector3.UP, deg_to_rad(act_pelvis_roll + act_spin_deg))).orthonormalized()
	else:
		root_pelvis.rotation_degrees = Vector3(lerpf(0.0, -88.0, _game_lie_blend), act_spin_deg * (1.0 - rest_w), act_pelvis_roll * (1.0 - rest_w))
	var torso_act_scale := (1.0 - _game_lie_blend) if allow_seated_act else (1.0 - rest_w)
	torso_pivot.rotation_degrees = act_torso_rot * torso_act_scale

	# Determine which arm holds a prop (in character local coords: k=0 is Right arm at -X, k=1 is Left arm at +X).
	# Default hand_side >= 0 uses anatomical Right hand (k=0, "右手"); hand_side < 0 uses Left hand (k=1, "左手").
	var lift_vals: Array[float] = [0.0, 0.0]

	for k in 2:
		var sign_x := float(2 * k - 1)
		var side: String = ["右", "左"][k]
		var up: Node3D = joints[side + "臂"]
		var lower: Node3D = joints[side + "手"]
		var leg: Node3D = joints[side + "腿"]

		var leg_walk_x := -sign_x * s * 0.54 * walk_amp
		var leg_swim_x := -sign_x * swim_wave * 0.45
		var leg_act_x := 0.0
		var leg_act_z := 0.0
		if has_tool_act and bool(tool_act.get("use_legs", false)):
			leg_act_x = deg_to_rad(float(tool_act.get("leg_hold_x_deg", 0.0)) if k == hold_k else float(tool_act.get("leg_off_x_deg", 0.0)))
			leg_act_z = deg_to_rad(float(tool_act.get("leg_hold_z_deg", 0.0)) if k == hold_k else float(tool_act.get("leg_off_z_deg", 0.0)))
		var seat_leg_base := deg_to_rad(-86.0) + (leg_act_x if (has_tool_act and bool(tool_act.get("seated_leg_swing", false))) else 0.0)
		var leg_sit_x := lerpf(leg_walk_x + leg_swim_x + leg_act_x, seat_leg_base, _game_seat_blend)
		leg.rotation = Vector3(lerpf(leg_sit_x, deg_to_rad(4.0), _game_lie_blend), 0.0, leg_act_z * (1.0 - rest_w))

		var arm_x := sign_x * s * 24.0 * walk_amp
		var arm_y := 0.0
		var arm_z := sign_x * (14.0 + _game_seat_blend * 3.0)
		var elbow_x := 0.0
		var elbow_z := 0.0
		var f_lift := 0.0

		if _game_lie_blend > 0.5:
			var breath := sin(_game_clock * 2.2) * 1.6
			arm_x = -10.0 + breath
			arm_z = sign_x * 11.0
			elbow_x = -14.0
		elif _game_swim_blend > 0.05:
			arm_x = lerpf(arm_x, -36.0 + sign_x * swim_wave * 24.0, _game_swim_blend)
			arm_z = lerpf(arm_z, sign_x * (34.0 + absf(swim_wave) * 18.0), _game_swim_blend)
			elbow_x = -22.0 * _game_swim_blend
		elif reading and _game_seat_blend > 0.4 and not (has_tool_act and bool(tool_act.get("reading_override", false))):
			# Cradling an open book comfortably with both hands wrapped around left/right book edges while seated!
			arm_x = -54.0
			arm_y = -sign_x * 10.0
			arm_z = sign_x * 4.0
			elbow_x = -26.0
			elbow_z = 0.0
		elif has_tool_act and k == hold_k and not (holding_umbrella and bool(tool_act.get("preserve_umbrella_hold", false))):
			var ha: Vector3 = tool_act.get("hold_arm_deg", Vector3(-34.0, 0.0, sign_x * 18.0)) as Vector3
			var he: Vector3 = tool_act.get("hold_elbow_deg", Vector3(-18.0, 0.0, 0.0)) as Vector3
			f_lift = float(tool_act.get("hold_lift", 0.0))
			arm_x = ha.x
			arm_y = ha.y
			arm_z = ha.z
			elbow_x = he.x
			elbow_z = he.z
		elif has_tool_act and k != hold_k and bool(tool_act.get("use_off_arm", false)):
			var oa: Vector3 = tool_act.get("off_arm_deg", Vector3.ZERO) as Vector3
			var oe: Vector3 = tool_act.get("off_elbow_deg", Vector3.ZERO) as Vector3
			f_lift = float(tool_act.get("off_lift", 0.0))
			arm_x = oa.x
			arm_y = oa.y
			arm_z = oa.z
			elbow_x = oe.x
			elbow_z = oe.z
		elif holding_umbrella and k == hold_k:
			# Cozy raised bent-elbow umbrella carry (works standing, walking, AND seated on benches).
			# When turning diagonally such that the holding hand would cross in front of the face
			# (umbrella_side_open > 0), smoothly open the arm outward to the side so the shaft & J-handle
			# frame the cheek cleanly and NEVER bisect the 8x8 pixel eyes/mouth!
			var umb_bob := sin(stride_phase) * 2.2 * _game_walk_blend
			f_lift = 0.64 + 0.14 * greet_w
			var bow_comp := (act_torso_rot.x * 0.85) if (has_tool_act and bool(tool_act.get("preserve_umbrella_hold", false))) else 0.0
			arm_x = lerpf(-54.0, -24.0, umbrella_side_open) + umb_bob - 5.0 * greet_w - bow_comp
			arm_y = sign_x * lerpf(-14.0, 22.0, umbrella_side_open)
			arm_z = sign_x * lerpf(38.0, 56.0, umbrella_side_open)
			elbow_x = lerpf(-32.0, -38.0, umbrella_side_open) - 4.0 * greet_w
			elbow_z = -sign_x * lerpf(8.0, 14.0, umbrella_side_open)
		elif greet_w > 0.02 and k == ((1 - hold_k) if holding_umbrella else hold_k):
			f_lift = greet_w
			arm_x = 0.0
			arm_y = -sign_x * 32.0 * f_lift
			arm_z = sign_x * lerpf(14.0, 88.0, f_lift)
			elbow_z = sign_x * 34.0 * f_lift
		elif arm_hold > 0 and k == hold_k and _game_seat_blend < 0.75:
			if not fishing_phase.is_empty():
				match fishing_phase:
					"casting":
						var ct_a := clampf(fishing_phase_t / 0.60, 0.0, 1.0)
						if ct_a < 0.36:
							var uu := ct_a / 0.36
							arm_x = lerpf(-38.0, -118.0, uu * uu * (3.0 - 2.0 * uu))
							elbow_x = lerpf(-16.0, -32.0, uu)
							f_lift = 0.68 * uu
						elif ct_a < 0.72:
							var ww := (ct_a - 0.36) / 0.36
							arm_x = lerpf(-118.0, -28.0, 1.0 - pow(1.0 - ww, 3.0))
							elbow_x = lerpf(-32.0, -10.0, ww)
							f_lift = lerpf(0.68, 0.16, ww)
						else:
							var st_a := (ct_a - 0.72) / 0.28
							arm_x = lerpf(-28.0, -40.0, st_a)
							elbow_x = lerpf(-10.0, -18.0, st_a)
							f_lift = lerpf(0.16, 0.10, st_a)
					"nibbling":
						arm_x = -40.0 + sin(fishing_phase_t * 18.0) * 6.0
						elbow_x = -20.0
					"biting":
						arm_x = -58.0 + sin(fishing_phase_t * 32.0) * 10.0
						elbow_x = -32.0
						f_lift = 0.32
					"reeling":
						var rc := sin(fposmod(fishing_phase_t * 3.2, 1.0) * PI)
						arm_x = lerpf(-34.0, -76.0, rc) + sin(fishing_phase_t * 28.0) * 5.0
						elbow_x = lerpf(-18.0, -36.0, rc)
						f_lift = 0.42 * rc
					"landed":
						f_lift = 0.85
						arm_z = sign_x * 86.0
						arm_y = -sign_x * 28.0
						elbow_z = sign_x * 26.0
					_:
						arm_x = -38.0
						elbow_x = -16.0
			elif arm_hold in [2, 4]:
				# HOLD_HIGH (lantern / wand / bug net; Limbs.ArmMode.HOLD_HIGH == 4)
				f_lift = 0.42
				arm_x = -56.0
				arm_y = -sign_x * 12.0
				arm_z = sign_x * 26.0
				elbow_x = -26.0
			else:
				# HOLD (watering can / coffee / shovel / fishing rod idle)
				arm_x = -34.0
				arm_z = sign_x * 18.0
				elbow_x = -18.0
		elif _game_seat_blend > 0.5:
			arm_x = lerpf(arm_x, -26.0, _game_seat_blend)
			elbow_x = -14.0 * _game_seat_blend

		lift_vals[k] = f_lift
		up.position = Vector3(sign_x * (2.95 + 0.21 * f_lift), float(metrics["shoulder_y"]) + 0.20 * f_lift - 0.55 * f_lift, f_lift * 1.25) * U
		up.rotation_degrees = Vector3(arm_x, arm_y, arm_z)
		lower.rotation_degrees = Vector3(elbow_x, 0.0, elbow_z)

	var head_act_scale := (1.0 - _game_lie_blend) if allow_seated_act else (1.0 - rest_w)
	var gaze_suppress := 0.25 if has_tool_act else 1.0
	var act_head_pitch := (float(tool_act.get("head_pitch_deg", 0.0)) if has_tool_act else 0.0) + _game_gaze_pitch * gaze_suppress
	var act_head_yaw := (float(tool_act.get("head_yaw_deg", 0.0)) if has_tool_act else 0.0) * head_act_scale + _game_gaze_yaw * gaze_suppress * (1.0 - _game_lie_blend)
	var act_head_roll := float(tool_act.get("head_roll_deg", 0.0)) if has_tool_act else 0.0
	var base_head_pitch := (0.0 if _pixel_perfect_enabled else (-2.5 * maxf(lift_vals[0], lift_vals[1]))) + act_head_pitch
	var head_pitch := lerpf(base_head_pitch, 6.0, _game_lie_blend)
	var head_roll := act_head_roll * head_act_scale + (0.0 if _pixel_perfect_enabled else (s * 1.4))
	head_pivot.rotation_degrees = Vector3(head_pitch, lerpf(_game_prof_head_yaw + act_head_yaw, 0.0, _game_lie_blend), head_roll)
	# Couple head_pivot cleanly to the rotated collar/neck tip of torso_pivot when bowing/leaning,
	# while preserving Pillow lift (+1.55 U along local +Z -> world +Y) when lying flat!
	var leg_h_u := float(metrics["leg_h"])
	var neck_u := Vector3(0.0, body_h_u, act_head_pillow_z_u * (1.0 - rest_w))
	if act_torso_rot != Vector3.ZERO and _game_lie_blend < 0.99:
		neck_u = Vector3(0.0, leg_h_u, act_head_pillow_z_u * (1.0 - rest_w)) + torso_pivot.transform.basis * Vector3(0.0, body_h_u - leg_h_u, 0.0)
	head_pivot.position = Vector3(
		lerpf(neck_u.x, 0.0, _game_lie_blend),
		lerpf(neck_u.y, body_h_u, _game_lie_blend),
		lerpf(neck_u.z, 1.55, _game_lie_blend)
	) * U
	_apply_fitting_reaction_overlay(dt, rest_w < 0.4)
	if rest_w < 0.4 and _fitting_reaction_wants_blink():
		want_closed = true
	set_blink(want_closed)
	_apply_hair_avoidance(lift_vals[0], lift_vals[1])
	_sync_pixel_snap_origin()
	if _occlusion_enabled:
		_sync_occlusion_xform()


func _ensure_pet_tears() -> void:
	if not _pet_tears.is_empty() or head_pivot == null:
		return
	for side in [-1.0, 1.0]:
		var tear := _add_solid_cuboid(
			head_pivot,
			"PetTearL" if side < 0.0 else "PetTearR",
			Vector3(0.68, 1.65, 0.42),
			"#5FC7EF",
			Vector3(side * 2.25, 2.45, 5.15)
		)
		if tear != null:
			tear.set_meta("is_fx", true)
			tear.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			tear.visible = false
			_pet_tears.append(tear)


func apply_pet_presentation(state_name: String, weight: float, presentation_clock: float) -> void:
	## Additive, interruptible companion motion. The base locomotion/tool pose is already final;
	## these small joint offsets communicate chat state without replacing walking or sitting.
	for tear in _pet_tears:
		if is_instance_valid(tear):
			tear.visible = false
	if not _initialized:
		return
	var w := clampf(weight, 0.0, 1.0) * (1.0 - _game_lie_blend)
	if w <= 0.0001:
		return
	var t := maxf(presentation_clock, 0.0)
	var right_arm := joints["右臂"] as Node3D
	var left_arm := joints["左臂"] as Node3D
	var right_hand := joints["右手"] as Node3D
	var left_hand := joints["左手"] as Node3D

	match state_name:
		"thinking":
			var ponder := sin(t * 1.65)
			torso_pivot.rotation_degrees += Vector3(4.0, -6.0, -3.5 + ponder * 1.2) * w
			head_pivot.rotation_degrees += Vector3(6.0 + ponder * 1.8, -6.0, -8.5) * w
			right_arm.rotation_degrees = right_arm.rotation_degrees.lerp(Vector3(-78.0, 18.0, 10.0), w)
			right_hand.rotation_degrees = right_hand.rotation_degrees.lerp(Vector3(-56.0, 0.0, 0.0), w)
			left_arm.rotation_degrees = left_arm.rotation_degrees.lerp(Vector3(-44.0, -24.0, 14.0), w)
		"talking":
			var nod := sin(t * 7.2)
			var gesture := sin(t * 4.1)
			root_pelvis.position.y += absf(nod) * 0.20 * U * w
			torso_pivot.rotation_degrees += Vector3(1.5, gesture * 2.8, 0.0) * w
			head_pivot.rotation_degrees += Vector3(nod * 4.2, gesture * 1.8, -gesture * 1.5) * w
			right_arm.rotation_degrees += Vector3(-10.0, 0.0, -8.0 - gesture * 5.0) * w
			left_arm.rotation_degrees += Vector3(-10.0, 0.0, 8.0 + gesture * 5.0) * w
		"dragging":
			var swing := sin(t * 8.0)
			root_pelvis.position.y += (1.10 + absf(swing) * 0.20) * U * w
			torso_pivot.rotation_degrees += Vector3(0.0, 0.0, swing * 9.0) * w
			head_pivot.rotation_degrees += Vector3(-4.0, 0.0, -swing * 7.0) * w
			right_arm.rotation_degrees += Vector3(-24.0, 0.0, -52.0) * w
			left_arm.rotation_degrees += Vector3(-24.0, 0.0, 52.0) * w
			(joints["右腿"] as Node3D).rotation_degrees += Vector3(swing * 13.0, 0.0, 0.0) * w
			(joints["左腿"] as Node3D).rotation_degrees += Vector3(-swing * 13.0, 0.0, 0.0) * w
		"crying":
			var sob := sin(t * 5.4)
			torso_pivot.rotation_degrees += Vector3(8.0 + sob * 1.2, 0.0, 0.0) * w
			head_pivot.rotation_degrees += Vector3(13.0 + sob * 1.6, 0.0, sin(t * 1.8) * 2.0) * w
			right_arm.rotation_degrees = right_arm.rotation_degrees.lerp(Vector3(-84.0, 20.0, 8.0), w)
			left_arm.rotation_degrees = left_arm.rotation_degrees.lerp(Vector3(-84.0, -20.0, -8.0), w)
			right_hand.rotation_degrees = right_hand.rotation_degrees.lerp(Vector3(-54.0, 0.0, 0.0), w)
			left_hand.rotation_degrees = left_hand.rotation_degrees.lerp(Vector3(-54.0, 0.0, 0.0), w)
			_ensure_pet_tears()
			for i in range(_pet_tears.size()):
				var tear := _pet_tears[i]
				var side := -1.0 if i == 0 else 1.0
				var fall := fposmod(t * 1.35 + float(i) * 0.43, 1.0)
				tear.visible = w > 0.04
				tear.position = Vector3(side * 2.25, 2.55 - fall * 1.55, 5.15) * U
				tear.scale = Vector3(w, (0.72 + (1.0 - fall) * 0.28) * w, w)
	_sync_pixel_snap_origin()
	if _occlusion_enabled:
		_sync_occlusion_xform()


func lock_block(title: String, sz: Vector3, pos: Vector3, rot := Vector3.ZERO, track := "") -> void:
	hair_box(locks_rig, title, sz, P.rect("hair", "发束"), pos, rot, track)


func _add_ahoge(sc := 1.0) -> void:
	lock_block("Ahoge", Vector3(0.85, 1.85 * sc, 0.62), Vector3(0.25, 9.05 + 0.25 * sc, 0.75), Vector3(-12.0, 0.0, -24.0))
	lock_block("AhogeTip", Vector3(0.75, 1.45 * sc, 0.58), Vector3(1.05, 9.75 + 0.45 * sc, 0.92), Vector3(-14.0, 0.0, -64.0))


func locks(id: int) -> void:
	match id:
		1:
			_add_ahoge(0.85)
			for sxt: float in [-1.0, 1.0]:
				var stt: String = "R" if sxt < 0.0 else "L"
				_add_solid_cuboid(locks_rig, "TwinTie_%s" % stt, Vector3(1.25, 1.25, 1.25), "#D66A78", Vector3(sxt * 4.35, 6.85, -0.55))
				lock_block("TwinTop_%s" % stt, Vector3(1.95, 3.45, 1.95), Vector3(sxt * 5.35, 5.45, -0.65), Vector3(6.0, 0.0, sxt * -28.0))
				lock_block("TwinMid_%s" % stt, Vector3(2.15, 4.15, 2.05), Vector3(sxt * 6.25, 2.15, -0.85), Vector3(8.0, 0.0, sxt * -14.0))
				lock_block("TwinTip_%s" % stt, Vector3(1.65, 3.25, 1.65), Vector3(sxt * 6.55, -1.15, -1.05), Vector3(6.0, 0.0, sxt * -6.0))
		2:
			for sxb: float in [-1.0, 1.0]:
				var stb: String = "R" if sxb < 0.0 else "L"
				lock_block("BunCore_%s" % stb, Vector3(2.85, 2.55, 2.75), Vector3(sxb * 4.15, 8.35, -0.35), Vector3(0.0, 0.0, sxb * -22.0))
				lock_block("BunCap_%s" % stb, Vector3(2.15, 2.85, 2.15), Vector3(sxb * 4.35, 8.55, -0.35), Vector3(0.0, 0.0, sxb * -22.0))
				_add_solid_cuboid(locks_rig, "BunTie_%s" % stb, Vector3(1.15, 0.85, 1.15), "#B94352", Vector3(sxb * 3.85, 7.35, 0.45))
				_add_solid_cuboid(locks_rig, "BunRibA_%s" % stb, Vector3(0.55, 2.65, 0.40), "#B94352", Vector3(sxb * 4.55, 5.95, 0.55), Vector3(6.0, 0.0, sxb * -12.0))
				_add_solid_cuboid(locks_rig, "BunRibB_%s" % stb, Vector3(0.48, 2.15, 0.38), "#D66A78", Vector3(sxb * 4.85, 6.15, -0.25), Vector3(10.0, 0.0, sxb * -18.0))
		3:
			var axis_u3 := Vector3(0.0, 6.2, 0.5)
			var b_piv := _make_bone(locks_rig, "BraidPivot", axis_u3 * U)
			var b_patch := Patch.new("hair")
			var hair_clip := P.rect("hair", "发束")
			for bi: int in range(5):
				var sgn := 1.0 if (bi % 2 == 0) else -1.0
				var w := 1.55 - float(bi) * 0.08
				var pos_b := Vector3(3.35 - float(bi) * 0.24, 3.85 - float(bi) * 1.42, 2.55 + float(bi) * 0.18) - axis_u3
				b_patch.box(Vector3.ZERO, Vector3(w, 1.65, w * 0.92), "发束", Color.WHITE, hair_clip, _local_xf_u(pos_b, Vector3(10.0 * sgn, 10.0, 16.0 * sgn)))
			b_patch.box(Vector3.ZERO, Vector3(1.10, 1.45, 0.95), "发束", Color.WHITE, hair_clip, _local_xf_u(Vector3(2.20, -3.65, 3.30) - axis_u3, Vector3(4.0, 0.0, 6.0)))
			b_patch.attach(b_piv, mats["hair"], "BraidStrand")
			_add_solid_cuboid(b_piv, "BraidTie", Vector3(1.15, 0.85, 1.05), "#7D88D8", Vector3(2.25, -2.65, 3.25) - axis_u3)
			braid_locks.append([b_piv, b_piv.transform, 1.0])
		4:
			_add_solid_cuboid(locks_rig, "PonyTie", Vector3(1.85, 1.25, 1.65), "#D66A78", Vector3(0.0, 8.25, -3.65), Vector3(18.0, 0.0, 0.0))
			lock_block("PonyArch", Vector3(2.55, 3.15, 2.25), Vector3(0.0, 8.95, -4.95), Vector3(46.0, 0.0, 0.0))
			lock_block("PonyMid", Vector3(2.75, 4.85, 2.15), Vector3(0.0, 5.65, -6.25), Vector3(16.0, 0.0, 0.0))
			lock_block("PonyTip", Vector3(2.15, 4.45, 1.75), Vector3(0.0, 1.55, -6.85), Vector3(8.0, 0.0, 0.0))
		5:
			for sxd: float in [-1.0, 1.0]:
				var std: String = "R" if sxd < 0.0 else "L"
				lock_block("DrillA_%s" % std, Vector3(2.25, 1.95, 2.25), Vector3(sxd * 4.65, 4.15, 0.65), Vector3(0.0, 22.0, sxd * -8.0))
				lock_block("DrillB_%s" % std, Vector3(1.95, 1.95, 1.95), Vector3(sxd * 4.90, 2.25, 0.65), Vector3(0.0, -22.0, sxd * -8.0))
				lock_block("DrillC_%s" % std, Vector3(1.55, 1.85, 1.55), Vector3(sxd * 5.05, 0.45, 0.65), Vector3(0.0, 22.0, sxd * -8.0))
				lock_block("DrillD_%s" % std, Vector3(1.15, 1.55, 1.15), Vector3(sxd * 5.10, -1.15, 0.65), Vector3(0.0, -22.0, sxd * -6.0))
		6:
			_add_ahoge(1.05)
		7:
			_add_ahoge(1.15)
			for sxb: float in [-1.0, 1.0]:
				var stb: String = "R" if sxb < 0.0 else "L"
				lock_block("MiniBunA_%s" % stb, Vector3(2.25, 2.05, 2.15), Vector3(sxb * 4.35, 7.25, -0.55), Vector3(0.0, 0.0, sxb * -18.0))
				lock_block("MiniBunB_%s" % stb, Vector3(1.65, 2.25, 1.65), Vector3(sxb * 4.55, 7.45, -0.55), Vector3(0.0, 0.0, sxb * -18.0))
		8:
			for sxt: float in [-1.0, 1.0]:
				var stt: String = "R" if sxt < 0.0 else "L"
				_add_solid_cuboid(locks_rig, "LowTie_%s" % stt, Vector3(1.15, 1.15, 1.15), "#7D88D8", Vector3(sxt * 4.15, 1.95, -2.35))
				lock_block("LowTwinA_%s" % stt, Vector3(2.05, 4.15, 1.95), Vector3(sxt * 4.85, 0.15, -2.55), Vector3(10.0, 0.0, sxt * -16.0))
				lock_block("LowTwinB_%s" % stt, Vector3(1.75, 3.65, 1.65), Vector3(sxt * 5.35, -3.25, -2.75), Vector3(8.0, 0.0, sxt * -10.0))
		9:
			_add_solid_cuboid(locks_rig, "BackBowKnot", Vector3(1.35, 1.35, 1.05), "#D8C084", Vector3(0.0, 5.85, -6.15))
			for sx: float in [-1.0, 1.0]:
				var t: String = "R" if sx < 0.0 else "L"
				_add_solid_cuboid(locks_rig, "BackBowWing_%s" % t, Vector3(2.55, 1.75, 0.88), "#F0EEF8", Vector3(sx * 1.75, 5.95, -6.25), Vector3(6.0, sx * -14.0, sx * 12.0))
				_add_solid_cuboid(locks_rig, "BackBowTail_%s" % t, Vector3(1.02, 3.65, 0.65), "#6B74B8", Vector3(sx * 1.02, 3.65, -6.42), Vector3(14.0, 0.0, sx * 14.0))
		10:
			_add_solid_cuboid(locks_rig, "HalfTie", Vector3(2.15, 1.15, 0.95), "#C95D6E", Vector3(0.0, 5.95, -5.15))
			lock_block("HalfFallA", Vector3(2.65, 3.45, 1.75), Vector3(0.0, 4.35, -5.65), Vector3(18.0, 0.0, 0.0))
			lock_block("HalfFallB", Vector3(2.15, 3.25, 1.45), Vector3(0.0, 1.45, -6.15), Vector3(12.0, 0.0, 0.0))
		11:
			var axis_u11 := Vector3(0.0, 6.2, 0.5)
			var hair_clip11 := P.rect("hair", "发束")
			for sx: float in [-1.0, 1.0]:
				var t: String = "R" if sx < 0.0 else "L"
				var tb_piv := _make_bone(locks_rig, "TwinBraidPivot_%s" % t, axis_u11 * U)
				var tb_patch := Patch.new("hair")
				for bi: int in range(4):
					var sgn := 1.0 if (bi % 2 == 0) else -1.0
					var w := 1.45 - float(bi) * 0.08
					var pos_tb := Vector3(sx * (3.45 - float(bi) * 0.18), 3.65 - float(bi) * 1.38, 2.45 + float(bi) * 0.14) - axis_u11
					tb_patch.box(Vector3.ZERO, Vector3(w, 1.58, w * 0.92), "发束", Color.WHITE, hair_clip11, _local_xf_u(pos_tb, Vector3(10.0 * sgn, sx * 10.0, 14.0 * sgn)))
				tb_patch.attach(tb_piv, mats["hair"], "TwinBraidStrand_%s" % t)
				_add_solid_cuboid(tb_piv, "TwinBraidTie_%s" % t, Vector3(1.05, 0.78, 0.98), "#D66A78", Vector3(sx * 2.75, -1.55, 2.95) - axis_u11)
				braid_locks.append([tb_piv, tb_piv.transform, sx])
		12: # 潮鲸大呆毛（标志性向左上方高拱的饱满水波呆毛，从白蕾丝发带上方优雅探出清晰弯弧）
			lock_block("Ahoge", Vector3(1.18, 2.45, 1.12), Vector3(-0.35, 9.85, 0.32), Vector3(-8.0, 0.0, 22.0))
			lock_block("AhogeArc", Vector3(2.05, 1.25, 1.08), Vector3(-1.55, 11.35, 0.40), Vector3(-8.0, 0.0, 14.0))
			lock_block("AhogeTip", Vector3(1.22, 1.75, 1.04), Vector3(-2.85, 10.75, 0.45), Vector3(-6.0, 0.0, -34.0))
		13: # 呆毛短双尾（发顶优雅向右弯弧细呆毛 + 两侧轻盈外扬高位短双马尾）
			lock_block("Ahoge", Vector3(0.86, 1.95, 0.86), Vector3(-0.08, 9.15, 0.25), Vector3(-6.0, 0.0, -16.0))
			lock_block("AhogeArc", Vector3(1.42, 0.88, 0.84), Vector3(0.76, 10.22, 0.28), Vector3(-6.0, 0.0, -24.0))
			lock_block("AhogeTip", Vector3(0.88, 1.05, 0.82), Vector3(1.58, 9.95, 0.30), Vector3(-4.0, 0.0, 38.0))
			for sxt: float in [-1.0, 1.0]:
				var stt: String = "R" if sxt < 0.0 else "L"
				lock_block("ShortTwinA_%s" % stt, Vector3(1.68, 2.85, 1.65), Vector3(sxt * 5.26, 4.92, -0.18), Vector3(4.0, 0.0, sxt * -26.0))
				lock_block("ShortTwinB_%s" % stt, Vector3(1.36, 2.72, 1.34), Vector3(sxt * 5.90, 2.58, -0.32), Vector3(5.0, 0.0, sxt * -14.0))
				lock_block("ShortTwinTip_%s" % stt, Vector3(1.04, 1.58, 1.04), Vector3(sxt * 6.20, 1.05, -0.40), Vector3(4.0, 0.0, sxt * -24.0))
		14: # 高盘大丸子（发顶饱满圆润大丸子头 + 莓红发圈与奶杏小蝴蝶结，戴满冠帽自动隐藏不穿模）
			_add_solid_cuboid(locks_rig, "TopBunTie", Vector3(2.96, 0.72, 2.96), "#D66374", Vector3(0.0, 8.36, -0.52))
			_add_solid_cuboid(locks_rig, "TopBunBow", Vector3(1.65, 0.76, 0.62), "#F6E6D0", Vector3(0.0, 8.38, -2.02))
			lock_block("TopBunCore", Vector3(3.82, 2.12, 3.12), Vector3(0.0, 9.62, -0.52))
			lock_block("TopBunCross", Vector3(3.12, 2.12, 3.82), Vector3(0.0, 9.62, -0.52))
			lock_block("TopBunDome", Vector3(2.78, 3.02, 2.78), Vector3(0.0, 9.78, -0.52))
		15: # 低挽发髻结（后颈温柔优雅圆润低挽发髻 + 暖木珍珠发簪，自然探出各类中短后发）
			lock_block("LowBunNeck", Vector3(2.35, 1.65, 1.55), Vector3(0.0, 2.35, -5.18))
			lock_block("LowBunA", Vector3(3.56, 2.42, 2.36), Vector3(0.0, 2.25, -6.00))
			lock_block("LowBunB", Vector3(2.76, 2.88, 2.24), Vector3(0.0, 2.25, -6.00))
			lock_block("LowBunDome", Vector3(2.58, 2.18, 2.88), Vector3(0.0, 2.25, -6.16))
			_add_solid_cuboid(locks_rig, "LowBunPin", Vector3(5.25, 0.62, 0.62), "#B67A48", Vector3(0.0, 2.45, -6.30), Vector3(0.0, 0.0, 18.0))
			_add_solid_cuboid(locks_rig, "LowBunPearl", Vector3(1.12, 1.12, 1.12), "#FFF6E0", Vector3(2.48, 3.26, -6.30))
		16: # 歪扎侧马尾（不对称俏皮单侧高位马尾 + 珊瑚双飘带发圈，上/中/尾分片 UV 顺滑无断层）
			_add_solid_cuboid(locks_rig, "SidePonyTie", Vector3(1.56, 1.28, 1.52), "#D86274", Vector3(4.46, 6.28, -0.45), Vector3(0.0, 0.0, -18.0))
			_add_solid_cuboid(locks_rig, "SidePonyRibA", Vector3(0.58, 1.68, 0.44), "#F2A2AE", Vector3(4.68, 5.12, 0.34), Vector3(-12.0, 0.0, -16.0))
			_add_solid_cuboid(locks_rig, "SidePonyRibB", Vector3(0.54, 1.48, 0.42), "#D86274", Vector3(4.86, 5.24, -1.24), Vector3(14.0, 0.0, -24.0))
			hair_box(locks_rig, "SidePonyArch", Vector3(1.92, 2.65, 1.92), Rect2i(48, 16, 16, 4), Vector3(4.92, 5.58, -0.68), Vector3(6.0, 0.0, -42.0))
			hair_box(locks_rig, "SidePonyUpper", Vector3(2.15, 3.15, 2.05), Rect2i(48, 17, 16, 3), Vector3(5.68, 3.68, -0.82), Vector3(8.0, 0.0, -18.0))
			hair_box(locks_rig, "SidePonyMid", Vector3(2.05, 3.25, 1.92), Rect2i(48, 17, 16, 3), Vector3(6.02, 1.25, -0.96), Vector3(7.0, 0.0, -8.0))
			hair_box(locks_rig, "SidePonyTip", Vector3(1.48, 2.55, 1.48), Rect2i(48, 18, 16, 4), Vector3(6.14, -1.05, -1.08), Vector3(5.0, 0.0, -2.0))
		17: # 低扎单马尾（温婉后颈低马尾 + 立体雾蓝蝴蝶结双飘带 + 上/中/尾分片 UV 柔顺渐变发尾）
			_add_solid_cuboid(locks_rig, "LowPonyTie", Vector3(2.12, 1.05, 1.32), "#586E9A", Vector3(0.0, 2.26, -5.45))
			for sxb: float in [-1.0, 1.0]:
				var stb: String = "R" if sxb < 0.0 else "L"
				_add_solid_cuboid(locks_rig, "LowPonyBow_%s" % stb, Vector3(1.32, 0.96, 0.56), "#7894C4", Vector3(sxb * 1.02, 2.30, -5.90), Vector3(8.0, sxb * -16.0, sxb * 16.0))
				_add_solid_cuboid(locks_rig, "LowPonyRib_%s" % stb, Vector3(0.60, 1.78, 0.42), "#A4BCE6", Vector3(sxb * 0.72, 1.18, -6.14), Vector3(18.0, 0.0, sxb * 16.0))
			hair_box(locks_rig, "LowPonyUpper", Vector3(2.38, 2.75, 1.96), Rect2i(48, 16, 16, 4), Vector3(0.0, 1.02, -5.82), Vector3(22.0, 0.0, 0.0))
			hair_box(locks_rig, "LowPonyMid", Vector3(2.68, 3.25, 1.92), Rect2i(48, 17, 16, 3), Vector3(0.0, -1.24, -6.42), Vector3(12.0, 0.0, 0.0))
			hair_box(locks_rig, "LowPonyMidCore", Vector3(2.08, 3.15, 2.28), Rect2i(48, 17, 16, 3), Vector3(0.0, -1.24, -6.42), Vector3(12.0, 0.0, 0.0))
			hair_box(locks_rig, "LowPonyTip", Vector3(1.76, 2.68, 1.48), Rect2i(48, 18, 16, 4), Vector3(0.0, -3.52, -6.60), Vector3(4.0, 0.0, 0.0))
		18: # 双环麻花辫（甜美可爱的耳侧清晰镂空环状麻花辫 + 暖金缎带结与小飘尾）
			for sxl: float in [-1.0, 1.0]:
				var stl: String = "R" if sxl < 0.0 else "L"
				_add_solid_cuboid(locks_rig, "LoopTie_%s" % stl, Vector3(1.32, 0.92, 1.18), "#E6B866", Vector3(sxl * 4.52, 3.15, -0.58))
				_add_solid_cuboid(locks_rig, "LoopRib_%s" % stl, Vector3(0.56, 1.38, 0.44), "#F2CE7E", Vector3(sxl * 4.68, 2.42, -1.08), Vector3(14.0, 0.0, sxl * -12.0))
				lock_block("LoopOut_%s" % stl, Vector3(1.22, 3.38, 1.24), Vector3(sxl * 5.66, 1.46, -0.65), Vector3(4.0, 0.0, sxl * -12.0))
				lock_block("LoopIn_%s" % stl, Vector3(1.06, 2.95, 1.16), Vector3(sxl * 3.92, 1.52, -0.62), Vector3(4.0, 0.0, sxl * 8.0))
				lock_block("LoopBot_%s" % stl, Vector3(2.26, 1.14, 1.24), Vector3(sxl * 4.82, -0.26, -0.68), Vector3(4.0, 0.0, sxl * -4.0))
		19: # 双芽小呆毛（灵动微不对称嫩芽状双呆毛，充满元气生命力，戴满冠帽自动隐藏）
			for sxa: float in [-1.0, 1.0]:
				var sta: String = "R" if sxa < 0.0 else "L"
				var lift := 0.26 if sxa < 0.0 else 0.0
				var spread := 0.0 if sxa < 0.0 else 0.16
				lock_block("Ahoge_%s" % sta, Vector3(0.86, 1.96 + lift, 0.82), Vector3(sxa * 0.42, 9.08 + lift * 0.5, 0.48), Vector3(-8.0, 0.0, sxa * (-20.0 if sxa < 0.0 else -26.0)))
				lock_block("AhogeArc_%s" % sta, Vector3(1.38, 0.86, 0.80), Vector3(sxa * (1.36 + spread), 10.18 + lift, 0.52), Vector3(-8.0, 0.0, sxa * (-28.0 if sxa < 0.0 else -36.0)))
				lock_block("AhogeTip_%s" % sta, Vector3(0.86, 1.12, 0.78), Vector3(sxa * (2.02 + spread), 9.80 + lift, 0.54), Vector3(-6.0, 0.0, sxa * 24.0))
		20: # 头顶小揪揪（俏皮朝天苹果头小喷泉揪揪 + 珊瑚奶白双色皮筋，戴满冠帽自动隐藏）
			_add_solid_cuboid(locks_rig, "TopBunSproutTie", Vector3(1.66, 0.78, 1.66), "#F08090", Vector3(0.0, 8.46, 0.62))
			_add_solid_cuboid(locks_rig, "TopBunSproutTrim", Vector3(1.76, 0.32, 1.76), "#FFF4DF", Vector3(0.0, 8.46, 0.62))
			lock_block("TopBunSproutM", Vector3(1.38, 2.32, 1.34), Vector3(0.0, 9.86, 0.62), Vector3(-6.0, 0.0, 0.0))
			for sxs: float in [-1.0, 1.0]:
				var sts: String = "R" if sxs < 0.0 else "L"
				lock_block("TopBunSprout_%s" % sts, Vector3(1.24, 1.92, 1.14), Vector3(sxs * 1.02, 10.02, 0.66), Vector3(-8.0, 0.0, sxs * -38.0))


func _rebuild_accessory_slots(glasses_id: String, clip_id: String, clip_dye: String = "") -> void:
	_clear_children(glasses_socket)
	_clear_children(clip_socket)
	if not glasses_id.is_empty() and glasses_id != "none":
		var g_batch := Patch.new("")
		_active_solid_batch = g_batch
		_active_solid_parent = glasses_socket
		match glasses_id:
			"glasses_sunglasses":
				# Bold coastal wide-frame sunglasses with dark tinted ocean-plum lenses, specular bar & temple arms
				_add_solid_cuboid(glasses_socket, "SunBridge", Vector3(1.55, 0.50, 0.42), "#2C2634", Vector3(0.0, 0.44, 0.04))
				for sxg: float in [-2.12, 2.12]:
					var stg: String = "R" if sxg < 0.0 else "L"
					_add_solid_cuboid(glasses_socket, "SunFrame_%s" % stg, Vector3(2.85, 2.25, 0.44), "#2C2634", Vector3(sxg, 0.04, 0.02))
					_add_solid_cuboid(glasses_socket, "SunLens_%s" % stg, Vector3(2.25, 1.58, 0.48), "#3A3E5E", Vector3(sxg, 0.02, 0.06))
					_add_solid_cuboid(glasses_socket, "SunGlint_%s" % stg, Vector3(0.95, 0.34, 0.52), "#8CA8D4", Vector3(sxg - 0.38, 0.38, 0.08), Vector3(0.0, 0.0, 26.0))
					_add_solid_cuboid(glasses_socket, "SunTemple_%s" % stg, Vector3(0.36, 0.44, 2.25), "#2C2634", Vector3(sxg + (1.32 if sxg > 0.0 else -1.32), 0.58, -1.04))
			"glasses_half_rim":
				# Refined tortoiseshell browline half-rim glasses (open lower view + gold bridge + temple arms)
				_add_solid_cuboid(glasses_socket, "HalfBridge", Vector3(1.48, 0.36, 0.36), "#D8B464", Vector3(0.0, 0.48, 0.04))
				for sxg: float in [-2.08, 2.08]:
					var stg: String = "R" if sxg < 0.0 else "L"
					_add_solid_cuboid(glasses_socket, "HalfBrow_%s" % stg, Vector3(2.68, 0.62, 0.44), "#6E3E2C", Vector3(sxg, 1.02, 0.04))
					_add_solid_cuboid(glasses_socket, "HalfSide_%s" % stg, Vector3(0.40, 0.82, 0.38), "#D8B464", Vector3(sxg + (1.18 if sxg > 0.0 else -1.18), 0.54, 0.02))
					_add_solid_cuboid(glasses_socket, "HalfTemple_%s" % stg, Vector3(0.32, 0.34, 2.15), "#6E3E2C", Vector3(sxg + (1.26 if sxg > 0.0 else -1.26), 0.88, -0.98))
			"glasses_monocle":
				# Asymmetric antique gold left-eye monocle with delicate hanging gold chain along outer cheek
				_add_solid_cuboid(glasses_socket, "MonoTop", Vector3(2.38, 0.36, 0.38), "#E4BE62", Vector3(2.08, 0.96, 0.04))
				_add_solid_cuboid(glasses_socket, "MonoBot", Vector3(2.38, 0.36, 0.38), "#E4BE62", Vector3(2.08, -0.96, 0.04))
				_add_solid_cuboid(glasses_socket, "MonoIn", Vector3(0.36, 1.98, 0.38), "#E4BE62", Vector3(1.04, 0.0, 0.04))
				_add_solid_cuboid(glasses_socket, "MonoOut", Vector3(0.36, 1.98, 0.38), "#E4BE62", Vector3(3.12, 0.0, 0.04))
				_add_solid_cuboid(glasses_socket, "MonoChainA", Vector3(0.34, 1.15, 0.32), "#CFA248", Vector3(3.38, -0.82, -0.02), Vector3(0.0, 0.0, -14.0))
				_add_solid_cuboid(glasses_socket, "MonoChainB", Vector3(0.34, 1.25, 0.32), "#E4BE62", Vector3(3.62, -1.96, -0.10), Vector3(0.0, 0.0, -6.0))
			_:
				_add_solid_cuboid(glasses_socket, "Bridge", Vector3(1.35, 0.35, 0.32), "#413647", Vector3(0.0, 0.25, 0.0))
				for sxg: float in [-2.05, 2.05]:
					var stg: String = "R" if sxg < 0.0 else "L"
					_add_solid_cuboid(glasses_socket, "RimTop_%s" % stg, Vector3(2.35, 0.34, 0.34), "#413647", Vector3(sxg, 0.95, 0.0))
					_add_solid_cuboid(glasses_socket, "RimBot_%s" % stg, Vector3(2.35, 0.34, 0.34), "#413647", Vector3(sxg, -0.95, 0.0))
					_add_solid_cuboid(glasses_socket, "RimTemple_%s" % stg, Vector3(0.30, 0.32, 2.05), "#413647", Vector3(sxg + (1.16 if sxg > 0.0 else -1.16), 0.72, -0.95))
		g_batch.attach(glasses_socket, solid, "GlassesMerged")
		_active_solid_batch = null
		_active_solid_parent = null
	if clip_id.is_empty() or clip_id == "none":
		return
	var c_batch := Patch.new("")
	_active_solid_batch = c_batch
	_active_solid_parent = clip_socket
	var has_dye := clip_dye.length() == 6 and clip_dye.is_valid_hex_number(false)
	var dc := Color(clip_dye) if has_dye else Color.WHITE
	clip_socket.rotation_degrees = Vector3(-6.0, -14.0, 12.0)
	match clip_id:
		"pin_daisy":
			var pet_h := "#" + dc.lightened(0.18).to_html(false) if has_dye else "#FAF6EC"
			var bud_h := "#" + dc.darkened(0.18).to_html(false) if has_dye else "#F4C244"
			_add_solid_cuboid(clip_socket, "DaisyH", Vector3(2.45, 0.92, 0.44), pet_h, Vector3.ZERO)
			_add_solid_cuboid(clip_socket, "DaisyV", Vector3(0.92, 2.45, 0.44), pet_h, Vector3.ZERO)
			_add_solid_cuboid(clip_socket, "DaisyCore", Vector3(0.95, 0.95, 0.62), bud_h, Vector3(0.0, 0.0, 0.14))
		"pin_bow":
			var bow_h := "#" + dc.to_html(false) if has_dye else "#E26D84"
			var bow_d := "#" + dc.darkened(0.22).to_html(false) if has_dye else "#B84962"
			_add_solid_cuboid(clip_socket, "BowL", Vector3(1.38, 1.25, 0.50), bow_h, Vector3(-0.98, 0.15, 0.0), Vector3(0.0, 0.0, 14.0))
			_add_solid_cuboid(clip_socket, "BowR", Vector3(1.38, 1.25, 0.50), bow_h, Vector3(0.98, 0.15, 0.0), Vector3(0.0, 0.0, -14.0))
			_add_solid_cuboid(clip_socket, "BowKnot", Vector3(0.85, 0.85, 0.65), bow_d, Vector3(0.0, 0.10, 0.12))
			_add_solid_cuboid(clip_socket, "BowTailL", Vector3(0.55, 1.20, 0.38), bow_d, Vector3(-0.45, -0.78, -0.04), Vector3(0.0, 0.0, -16.0))
			_add_solid_cuboid(clip_socket, "BowTailR", Vector3(0.55, 1.20, 0.38), bow_d, Vector3(0.45, -0.78, -0.04), Vector3(0.0, 0.0, 16.0))
		"pin_leaf":
			var lf_a := "#" + dc.to_html(false) if has_dye else "#67BF58"
			var lf_b := "#" + dc.lightened(0.20).to_html(false) if has_dye else "#9CE072"
			_add_solid_cuboid(clip_socket, "LeafMain", Vector3(2.35, 0.95, 0.48), lf_a, Vector3(0.15, 0.15, 0.0), Vector3(0.0, 0.0, -24.0))
			_add_solid_cuboid(clip_socket, "LeafBud", Vector3(1.25, 0.72, 0.50), lf_b, Vector3(-0.65, -0.35, 0.08), Vector3(0.0, 0.0, 26.0))
		"pin_star":
			var st_a := "#" + dc.to_html(false) if has_dye else "#FAD45E"
			var st_b := "#" + dc.lightened(0.24).to_html(false) if has_dye else "#FFF1A8"
			_add_solid_cuboid(clip_socket, "StarSqA", Vector3(1.68, 1.68, 0.48), st_a, Vector3.ZERO)
			_add_solid_cuboid(clip_socket, "StarSqB", Vector3(1.68, 1.68, 0.50), st_a, Vector3.ZERO, Vector3(0.0, 0.0, 45.0))
			_add_solid_cuboid(clip_socket, "StarCore", Vector3(0.88, 0.88, 0.64), st_b, Vector3(0.0, 0.0, 0.12))
		_:
			var cl_hi := "#" + dc.lightened(0.10).to_html(false) if has_dye else "#62D648"
			var cl_dk := "#" + dc.darkened(0.18).to_html(false) if has_dye else "#46A339"
			_add_solid_cuboid(clip_socket, "LeafTL", Vector3(1.02, 1.02, 0.48), cl_hi, Vector3(-0.58, 0.58, 0.0))
			_add_solid_cuboid(clip_socket, "LeafTR", Vector3(1.02, 1.02, 0.48), cl_dk, Vector3(0.58, 0.58, 0.0))
			_add_solid_cuboid(clip_socket, "LeafBL", Vector3(1.02, 1.02, 0.48), cl_dk, Vector3(-0.58, -0.58, 0.0))
			_add_solid_cuboid(clip_socket, "LeafBR", Vector3(1.02, 1.02, 0.48), cl_hi, Vector3(0.58, -0.58, 0.0))
	c_batch.attach(clip_socket, solid, "ClipMerged")
	_active_solid_batch = null
	_active_solid_parent = null


static func _compose_atlas_images(images: Dictionary, skin_open_img: Image, skin_closed_img: Image) -> Array:
	var atlas_open := Image.create_empty(ATLAS_SIZE.x, ATLAS_SIZE.y, false, Image.FORMAT_RGBA8)
	atlas_open.fill(Color(0.0, 0.0, 0.0, 0.0))
	for layer_k: String in ATLAS_OFFSETS:
		var dst_off: Vector2i = ATLAS_OFFSETS[layer_k]
		var src_img: Image = skin_open_img if layer_k == "skin" else (images.get(layer_k, null) as Image)
		if src_img == null:
			continue
		if src_img.get_format() != Image.FORMAT_RGBA8:
			src_img = src_img.duplicate() as Image
			src_img.convert(Image.FORMAT_RGBA8)
		atlas_open.blit_rect(src_img, Rect2i(Vector2i.ZERO, src_img.get_size()), dst_off)
	var atlas_closed := atlas_open.duplicate() as Image
	var closed_src := skin_closed_img
	if closed_src != null:
		if closed_src.get_format() != Image.FORMAT_RGBA8:
			closed_src = closed_src.duplicate() as Image
			closed_src.convert(Image.FORMAT_RGBA8)
		atlas_closed.blit_rect(closed_src, Rect2i(Vector2i.ZERO, closed_src.get_size()), ATLAS_OFFSETS["skin"])
	return [atlas_open, atlas_closed]


func _ensure_atlas_material() -> ShaderMaterial:
	if _atlas_mat == null:
		_atlas_mat = ShaderMaterial.new()
		_atlas_mat.shader = PaintShader
		_atlas_mat.set_shader_parameter("solid", false)
		_atlas_mat.set_shader_parameter("night_ambient_floor", _night_ambient_floor)
		_atlas_mat.set_shader_parameter("swim_waterline_uv", _swim_waterline_uv)
		_atlas_mat.set_shader_parameter("swim_waterline_world_y", _swim_waterline_world_y)
		_atlas_mat.set_shader_parameter("swim_submerge_mix", _swim_submerge_mix)
		_atlas_mat.set_shader_parameter("snap_to_pixel_grid", _pixel_perfect_enabled)
		_atlas_mat.set_shader_parameter("rig_world_origin", _last_snap_origin)
	var cur_at := _atlas_tex_closed if closed else _atlas_tex_open
	if cur_at != null:
		_atlas_mat.set_shader_parameter("paint", cur_at)
	return _atlas_mat


func _rebuild_owned_atlas_textures() -> void:
	if book == null:
		return
	var bare_skin: Image = book.images["skin"] as Image
	var face_img: Image = book.images["face"] as Image
	var head_pos: Vector2i = P.rect("skin", "头部").position
	var open_img: Image = bare_skin.duplicate() as Image
	open_img.blend_rect(face_img, P.rect("face", "睁眼"), head_pos)
	var closed_img: Image = bare_skin.duplicate() as Image
	closed_img.blend_rect(face_img, P.rect("face", "闭眼"), head_pos)
	var pair := _compose_atlas_images(book.images, open_img, closed_img)
	_atlas_tex_open = _update_or_create_tex(_atlas_tex_open, pair[0] as Image)
	_atlas_tex_closed = _update_or_create_tex(_atlas_tex_closed, pair[1] as Image)
	if _atlas_mat != null:
		var cur_at := _atlas_tex_closed if closed else _atlas_tex_open
		_atlas_mat.set_shader_parameter("paint", cur_at)
		if _atlas_occ_mat != null:
			_atlas_occ_mat.set_shader_parameter("paint", cur_at)


func _clear_runtime_bone_batches() -> void:
	for bn in _runtime_batched_nodes:
		if bn != null and is_instance_valid(bn):
			var p := bn.get_parent()
			if p != null:
				p.remove_child(bn)
			bn.free()
	_runtime_batched_nodes.clear()


func _remap_mesh_uvs_to_atlas(mi: MeshInstance3D, sheet: String) -> void:
	if mi == null or mi.mesh == null or not ATLAS_OFFSETS.has(sheet):
		return
	var arrays := mi.mesh.surface_get_arrays(0)
	if arrays.is_empty():
		return
	var uvs_in: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	if uvs_in.is_empty():
		return
	var sheet_sz := Vector2(P.SIZES.get(sheet, Vector2i.ONE))
	var off := Vector2(ATLAS_OFFSETS[sheet])
	var uvs_out := PackedVector2Array()
	uvs_out.resize(uvs_in.size())
	for i in range(uvs_in.size()):
		uvs_out[i] = (uvs_in[i] * sheet_sz + off) / ATLAS_SIZE_F
	arrays[Mesh.ARRAY_TEX_UV] = uvs_out
	var new_mesh := ArrayMesh.new()
	new_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mi.mesh = new_mesh
	mi.material_override = _ensure_atlas_material()
	mi.set_meta("sheet", "_atlas")


func _rebuild_runtime_bone_batches() -> void:
	_clear_runtime_bone_batches()
	if root_pelvis == null or book == null:
		return
	if _atlas_tex_open == null or _atlas_tex_closed == null:
		_rebuild_owned_atlas_textures()
	var amat := _ensure_atlas_material()

	# Apply exact visibility rules (full dress / full crown hat) before merging visible static bone pieces.
	var hide_crown: bool = int(book.settings.get("hat", 0)) in P.FULL_CROWN_HATS
	var is_full_dress: bool = int(book.settings.get("top", 0)) in P.FULL_DRESS_TOPS

	var dynamic_set: Dictionary = {}
	for pair_v in side_locks:
		if (pair_v as Array).size() > 0 and is_instance_valid((pair_v as Array)[0]):
			dynamic_set[((pair_v as Array)[0] as Node).get_instance_id()] = true
	for pair_v in front_locks:
		if (pair_v as Array).size() > 0 and is_instance_valid((pair_v as Array)[0]):
			dynamic_set[((pair_v as Array)[0] as Node).get_instance_id()] = true
	for pair_v in braid_locks:
		if (pair_v as Array).size() > 0 and is_instance_valid((pair_v as Array)[0]):
			dynamic_set[((pair_v as Array)[0] as Node).get_instance_id()] = true
	for tear_mi in _pet_tears:
		if tear_mi != null and is_instance_valid(tear_mi):
			dynamic_set[tear_mi.get_instance_id()] = true

	var bone_anchors: Dictionary = {}
	for b_node in [
		torso_pivot,
		head_pivot,
		joints.get("右臂", null),
		joints.get("右手", null),
		joints.get("左臂", null),
		joints.get("左手", null),
		joints.get("右腿", null),
		joints.get("左腿", null),
	]:
		if b_node is Node3D and is_instance_valid(b_node):
			bone_anchors[(b_node as Node3D).get_instance_id()] = b_node

	var buckets: Dictionary = {} # "bone_iid|thin_flag" -> Dictionary
	var to_free: Array[MeshInstance3D] = []

	for node_v in find_children("*", "MeshInstance3D", true, false):
		var mi := node_v as MeshInstance3D
		if mi == null or not is_instance_valid(mi) or mi.mesh == null or _is_fx_surface(mi):
			continue
		var sheet := String(mi.get_meta("sheet", ""))
		if not ATLAS_OFFSETS.has(sheet):
			continue
		var nm := String(mi.name)
		var vis := true
		if sheet == "bottom" and is_full_dress:
			vis = false
		if (nm == "CrownCap" or nm.begins_with("Ahoge") or nm.begins_with("TopBun")) and hide_crown:
			vis = false
		if not vis:
			to_free.append(mi)
			continue
		var is_dyn := dynamic_set.has(mi.get_instance_id()) or (locks_rig != null and locks_rig.is_ancestor_of(mi))
		if is_dyn:
			_remap_mesh_uvs_to_atlas(mi, sheet)
			continue

		var cur: Node3D = mi.get_parent() as Node3D
		var rel_xf := mi.transform
		var anchor: Node3D = null
		while cur != null and cur != self:
			if bone_anchors.has(cur.get_instance_id()):
				anchor = cur
				break
			rel_xf = cur.transform * rel_xf
			cur = cur.get_parent() as Node3D
		if anchor == null:
			_remap_mesh_uvs_to_atlas(mi, sheet)
			continue

		# Keep Head face-framing thin shells (sh=0) in their own non-shadow mesh so bangs never cast shadow onto eyes;
		# on limbs & torso, tight 0.008m clothing/shoe shells merge cleanly with their core limb into 1 single draw!
		var thin_bucket := (anchor == head_pivot) and _is_thin_non_silhouette_shell(nm)
		var bkey := "%d|%d" % [anchor.get_instance_id(), 1 if thin_bucket else 0]
		if not buckets.has(bkey):
			buckets[bkey] = {
				"anchor": anchor,
				"thin": thin_bucket,
				"verts": PackedVector3Array(),
				"norms": PackedVector3Array(),
				"colors": PackedColorArray(),
				"uvs": PackedVector2Array(),
				"indices": PackedInt32Array(),
			}
		var bkt: Dictionary = buckets[bkey]
		var arrays := mi.mesh.surface_get_arrays(0)
		var v_in: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var n_in: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var c_in: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		var uv_in: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var idx_in: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		if v_in.is_empty() or uv_in.size() != v_in.size():
			continue
		var det := rel_xf.basis.determinant()
		var n_basis := rel_xf.basis.inverse().transposed() if absf(det) > 1e-8 else Basis.IDENTITY
		var flip_w := det < 0.0
		var v_out: PackedVector3Array = bkt["verts"]
		var n_out: PackedVector3Array = bkt["norms"]
		var c_out: PackedColorArray = bkt["colors"]
		var uv_out: PackedVector2Array = bkt["uvs"]
		var idx_out: PackedInt32Array = bkt["indices"]
		var base_v := v_out.size()
		var sheet_sz := Vector2(P.SIZES.get(sheet, Vector2i.ONE))
		var off := Vector2(ATLAS_OFFSETS[sheet])
		for vi in range(v_in.size()):
			v_out.append(rel_xf * v_in[vi])
			n_out.append((n_basis * n_in[vi]).normalized())
			c_out.append(c_in[vi] if vi < c_in.size() else Color.WHITE)
			uv_out.append((uv_in[vi] * sheet_sz + off) / ATLAS_SIZE_F)
		if not idx_in.is_empty():
			var ti := 0
			while ti + 2 < idx_in.size():
				idx_out.append(base_v + idx_in[ti])
				idx_out.append(base_v + idx_in[ti + (2 if flip_w else 1)])
				idx_out.append(base_v + idx_in[ti + (1 if flip_w else 2)])
				ti += 3
		else:
			var ui := 0
			while ui + 2 < v_in.size():
				idx_out.append(base_v + ui)
				idx_out.append(base_v + ui + (2 if flip_w else 1))
				idx_out.append(base_v + ui + (1 if flip_w else 2))
				ui += 3
		to_free.append(mi)

	for old_mi in to_free:
		if is_instance_valid(old_mi):
			var p_old := old_mi.get_parent()
			if p_old != null:
				p_old.remove_child(old_mi)
			old_mi.free()

	for bkey in buckets.keys():
		var bkt: Dictionary = buckets[bkey]
		var v_arr: PackedVector3Array = bkt["verts"]
		if v_arr.is_empty():
			continue
		var anchor_n: Node3D = bkt["anchor"] as Node3D
		var is_thin_b: bool = bool(bkt["thin"])
		var out_arrays := []
		out_arrays.resize(Mesh.ARRAY_MAX)
		out_arrays[Mesh.ARRAY_VERTEX] = v_arr
		out_arrays[Mesh.ARRAY_NORMAL] = bkt["norms"]
		out_arrays[Mesh.ARRAY_COLOR] = bkt["colors"]
		out_arrays[Mesh.ARRAY_TEX_UV] = bkt["uvs"]
		out_arrays[Mesh.ARRAY_INDEX] = bkt["indices"]
		var merged_mesh := ArrayMesh.new()
		merged_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out_arrays)
		var merged_mi := MeshInstance3D.new()
		merged_mi.name = ("BatchThin_" if is_thin_b else "Batch_") + String(anchor_n.name)
		merged_mi.mesh = merged_mesh
		merged_mi.material_override = amat
		merged_mi.set_meta("sheet", "_atlas")
		if is_thin_b:
			merged_mi.set_meta("thin_shell", true)
		anchor_n.add_child(merged_mi)
		_runtime_batched_nodes.append(merged_mi)
