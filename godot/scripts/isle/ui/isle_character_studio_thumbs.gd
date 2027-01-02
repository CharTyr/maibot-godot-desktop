extends RefCounted
class_name IsleCharacterStudioThumbs
## Pure-CPU pixel-perfect Voxel Character thumbnail baker & face-style color helper for ValleyCharacterStudio.
## Zero Node3D / MeshInstance3D / ArrayMesh / ShaderMaterial / PaintBook GPU allocations:
##   - Builds exact sculpted 3D voxel quads directly on CPU matching VoxelActorRig's skeleton & parametric builders
##   - Generates ONLY the single requested garment/hair sheet (never rebuilding all 6 default sheets!)
##   - Rasterizes directly into raw PackedByteArray with precomputed sRGB<->Linear LUTs & chromatic outline pass
##   - Frame-sliced bake queue (<= 2 thumbs/frame in live mode via SceneTree.process_frame; synchronous in headless)
##   - Bounded LRU cache (MAX_CACHE_ENTRIES = 320, no cliff clear()).

const P = preload("res://scripts/voxel_character/voxel_patterns.gd")
const Atlas = preload("res://scripts/voxel_character/voxel_clover_atlas.gd")
const Wardrobe = preload("res://scripts/voxel_character/voxel_wardrobe.gd")
const PaintBook = preload("res://scripts/voxel_character/voxel_paint_book.gd")
const Bridge = preload("res://scripts/voxel_character/voxel_recipe_bridge.gd")

const U := 0.125 # Exact VoxelPatchMesh.UNIT_M
const MANNEQUIN_SKIN := Color("#EFE4D2")
const MAX_CACHE_ENTRIES := 320
const MAX_BAKES_PER_FRAME := 2
const THUMB_PITCH_DEG := -18.0
const LIGHT_DIR := Vector3(0.62, 0.42, 0.66)

# Curated Nintendo-cozy eye color presets (strictly zero pure-black)
const EYE_PRESETS: Array[Dictionary] = [
	{"name": "晴空蓝", "top": "2b58b6", "bot": "66c8ff"},
	{"name": "焦糖琥", "top": "945128", "bot": "f2b45c"},
	{"name": "森林翠", "top": "2d754a", "bot": "7ad896"},
	{"name": "樱花莓", "top": "b64268", "bot": "fa9cc0"},
	{"name": "星夜紫", "top": "54429e", "bot": "a89cf8"},
	{"name": "暖茶褐", "top": "5b3a32", "bot": "b47b62"},
	{"name": "珊瑚绯", "top": "b8443c", "bot": "f88d72"},
	{"name": "浅冰灰", "top": "5c7288", "bot": "b8d6ec"},
]

# Curated blush presets ("" clears cheek blush cleanly)
const BLUSH_PRESETS: Array[Dictionary] = [
	{"name": "蜜桃", "hex": "f9b5a0"},
	{"name": "樱桃", "hex": "f28d9b"},
	{"name": "暖杏", "hex": "f8b884"},
	{"name": "淡莓", "hex": "df9ec2"},
	{"name": "无", "hex": ""},
]

# Locks that primarily display from the back (high ponytail / back bow / half-up / low bun / low ponytail)
const REAR_LOCKS_INDICES: Array[int] = [4, 9, 10, 15, 17]
# Locks positioned on viewer-right side (side braid / asymmetric side ponytail) that pop best at -28 deg
const RIGHT_SIDE_LOCKS_INDICES: Array[int] = [3, 16]

static var _cache: Dictionary = {} # key -> ImageTexture
static var _cache_order: Array[String] = [] # LRU order: oldest at 0, newest at end
static var _bake_queue: Array[Dictionary] = []
static var _bake_queued_keys: Dictionary = {}
static var _drain_scheduled: bool = false
static var _sync_frame_id: int = -1
static var _sync_bakes_this_frame: int = 0
static var _placeholder_tex: ImageTexture = null

# Precomputed color-space LUTs + cached mannequin metrics & face image
static var _luts_ready: bool = false
static var _srgb_to_lin: PackedFloat32Array = PackedFloat32Array()
static var _lin_to_srgb8: PackedByteArray = PackedByteArray()
static var _cached_metrics: Dictionary = {}
static var _cached_neutral_face: Image = null


static func _ensure_luts() -> void:
	if _luts_ready:
		return
	_luts_ready = true
	_srgb_to_lin.resize(256)
	for i in range(256):
		var c := float(i) / 255.0
		_srgb_to_lin[i] = (c / 12.92) if (c <= 0.04045) else pow((c + 0.055) / 1.055, 2.4)
	_lin_to_srgb8.resize(1025)
	for j in range(1025):
		var v := float(j) / 1024.0
		var s := (v * 12.92) if (v <= 0.0031308) else (1.055 * pow(v, 1.0 / 2.4) - 0.055)
		_lin_to_srgb8[j] = clampi(int(roundf(s * 255.0)), 0, 255)
	_cached_metrics = P.body_metrics(0)
	_cached_neutral_face = P.faces("5c7288", "9eb8d2", "f2c4b4")


static func clear_cache() -> void:
	_cache.clear()
	_cache_order.clear()
	_bake_queue.clear()
	_bake_queued_keys.clear()


static func _touch_lru(key: String) -> void:
	var idx := _cache_order.find(key)
	if idx >= 0 and idx != _cache_order.size() - 1:
		_cache_order.remove_at(idx)
		_cache_order.append(key)


static func _put_cache(key: String, tex: ImageTexture) -> ImageTexture:
	if tex == null:
		return null
	if _cache.has(key):
		_cache[key] = tex
		_touch_lru(key)
		return tex
	while _cache_order.size() >= MAX_CACHE_ENTRIES:
		var evict_k: String = _cache_order[0]
		_cache_order.remove_at(0)
		_cache.erase(evict_k)
	_cache[key] = tex
	_cache_order.append(key)
	return tex


static func _get_placeholder_tex() -> ImageTexture:
	if _placeholder_tex != null:
		return _placeholder_tex
	var side := 42
	var buf := PackedByteArray()
	buf.resize(side * side * 4)
	buf.fill(0)
	var cx := float(side) * 0.5
	var cy := float(side) * 0.5
	for y in range(side):
		for x in range(side):
			var dx := (float(x) + 0.5 - cx) / 11.5
			var dy := (float(y) + 0.5 - cy) / 13.0
			var d2 := dx * dx + dy * dy
			if d2 <= 1.0:
				var o := (y * side + x) * 4
				if d2 >= 0.80:
					buf[o] = 198
					buf[o + 1] = 188
					buf[o + 2] = 170
					buf[o + 3] = 120
				else:
					buf[o] = 236
					buf[o + 1] = 228
					buf[o + 2] = 212
					buf[o + 3] = 160
	var img := Image.create_from_data(side, side, false, Image.FORMAT_RGBA8, buf)
	_placeholder_tex = ImageTexture.create_from_image(img)
	return _placeholder_tex


static func is_empty_style(slot: String, idx: int) -> bool:
	var opts: Array = P.OPTIONS.get(slot, []) as Array
	if opts.is_empty():
		return true
	if Wardrobe.EMPTY.has(slot):
		return idx == int(Wardrobe.EMPTY[slot])
	if slot in ["locks", "hat", "back", "pin"]:
		return idx == 0
	if slot in ["bangs", "sides", "rear", "top", "bottom", "shoes"]:
		return idx == opts.size() - 1
	return false


static func _schedule_queue_drain() -> void:
	if _drain_scheduled or _bake_queue.is_empty():
		return
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		_drain_scheduled = true
		(ml as SceneTree).process_frame.connect(_drain_bake_queue_step, CONNECT_ONE_SHOT)


static func _drain_bake_queue_step() -> void:
	_drain_scheduled = false
	var processed := 0
	while processed < MAX_BAKES_PER_FRAME and not _bake_queue.is_empty():
		var job: Dictionary = _bake_queue[0]
		_bake_queue.remove_at(0)
		var key := String(job.get("key", ""))
		_bake_queued_keys.erase(key)
		if key.is_empty() or _cache.has(key):
			continue
		var tex := _execute_bake_job(job)
		if tex != null:
			_put_cache(key, tex)
		processed += 1
	if not _bake_queue.is_empty():
		_schedule_queue_drain()


static func _can_bake_sync_this_frame() -> bool:
	if DisplayServer.get_name() == "headless":
		return true
	var cur_f := Engine.get_process_frames()
	if cur_f != _sync_frame_id:
		_sync_frame_id = cur_f
		_sync_bakes_this_frame = 0
	if _sync_bakes_this_frame < MAX_BAKES_PER_FRAME:
		_sync_bakes_this_frame += 1
		return true
	return false


# =============================================================================
# Pure-CPU Voxel Skeleton & Geometry Collector (ZERO Node3D / GPU overhead!)
# =============================================================================
static func _local_xf_u(pos_u: Vector3, rot_deg: Vector3) -> Transform3D:
	if rot_deg == Vector3.ZERO:
		return Transform3D(Basis.IDENTITY, pos_u * U)
	return Transform3D(Basis.from_euler(rot_deg * (PI / 180.0), EULER_ORDER_YXZ), pos_u * U)


static func _build_neutral_joints(metrics: Dictionary, hat_idx: int) -> Dictionary:
	var leg_h: float = float(metrics["leg_h"])
	var shoulder_y: float = float(metrics["shoulder_y"])
	var elbow_y: float = float(metrics["elbow_y"])
	var body_h: float = float(metrics["body_h"])

	var torso_xf := Transform3D(Basis.IDENTITY, Vector3(0.0, leg_h, 0.0) * U)
	var head_xf := Transform3D(Basis.IDENTITY, Vector3(0.0, body_h, 0.0) * U)
	var joints: Dictionary = {
		"头部": head_xf,
		"躯干": torso_xf,
		"body": torso_xf,
	}
	for k in 2:
		var side: String = ["右", "左"][k]
		var s := float(k * 2 - 1)
		# Matches VoxelActorRig.pose(0.0) standing rest arms (s * 3.16, shoulder_y + 0.24, rot.z = s * 14 deg)
		var arm_local := _local_xf_u(Vector3(s * 3.16, shoulder_y + 0.24, 0.0), Vector3(0.0, 0.0, s * 14.0))
		var arm_xf := torso_xf * arm_local
		var hand_xf := arm_xf * Transform3D(Basis.IDENTITY, Vector3(0.0, elbow_y, 0.0) * U)
		var leg_xf := Transform3D(Basis.IDENTITY, Vector3(1.4 * s, leg_h, 0.0) * U)
		joints[side + "臂"] = arm_xf
		joints[side + "手"] = hand_xf
		joints[side + "腿"] = leg_xf

	var crown_xf := head_xf * Transform3D(Basis.IDENTITY, Vector3(0.0, 8.0, 0.0) * U)
	if hat_idx == 1:
		joints["hat"] = crown_xf * _local_xf_u(Vector3(0.18, -0.45, -0.42), Vector3(-11.0, 0.0, -8.5))
	else:
		joints["hat"] = crown_xf
	joints["clip"] = head_xf * _local_xf_u(Vector3(-3.45, 6.17, 4.94), Vector3(-6.0, -14.0, 12.0))
	joints["glasses"] = head_xf * Transform3D(Basis.IDENTITY, Vector3(0.0, 2.41, 4.28) * U)
	return joints


static func _emit_plane(
	out_quads: Array, layer: String, center: Vector3, h: Vector3, v: Vector3, n: Vector3,
	r: Rect2i, tint: Color, xf: Transform3D
) -> void:
	var p := xf * ((center - (h + v) * 0.5) * U)
	var h_m := xf.basis * (h * U)
	var v_m := xf.basis * (v * U)
	var n_xf := (xf.basis * n).normalized()
	out_quads.append([layer, r, p, h_m, v_m, n_xf, tint])


static func _emit_box(
	out_quads: Array, layer: String, c: Vector3, sz: Vector3, part: String,
	tint: Color, patch: Rect2i, xf: Transform3D
) -> void:
	var x := Vector3.RIGHT * sz.x
	var y := Vector3.DOWN * sz.y
	var z := Vector3.BACK * sz.z
	var right: Array[Vector3] = [x, -x, -z, z, x, x]
	var down: Array[Vector3] = [y, y, y, y, z, -z]
	var d: Array[Vector3] = [z, -z, x, -x, -y, y]
	var use_patch := patch.has_area()
	var is_solid := layer.is_empty()
	for s in 6:
		var r := patch if use_patch else (Rect2i(0, 0, 1, 1) if is_solid else P.rect(layer, part, s))
		var ink := tint
		if is_solid:
			if s == 4:
				ink = tint.lightened(0.1)
			elif s == 5:
				ink = tint.darkened(0.16)
			elif s != 0:
				ink = tint.darkened(0.07)
		_emit_plane(out_quads, layer, c + d[s] * 0.5, right[s], down[s], d[s].normalized(), r, ink, xf)


static func _emit_solid(out_quads: Array, parent_xf: Transform3D, sz: Vector3, hex_c: String, pos: Vector3, rot: Vector3 = Vector3.ZERO) -> void:
	_emit_box(out_quads, "", Vector3.ZERO, sz, "", Color(hex_c), Rect2i(), parent_xf * _local_xf_u(pos, rot))


static func _emit_hair_box(out_quads: Array, head_xf: Transform3D, sz: Vector3, clip: Rect2i, pos: Vector3, rot: Vector3 = Vector3.ZERO) -> void:
	_emit_box(out_quads, "hair", Vector3.ZERO, sz, "", Color.WHITE, clip, head_xf * _local_xf_u(pos, rot))


static func _emit_lock(
	out_quads: Array, head_xf: Transform3D, part: String, title: String,
	sz: Vector3, pos: Vector3, rot: Vector3, sides_style: int, rear_style: int
) -> void:
	var area := P.rect("hair", part)
	var use_pos := pos
	var w := sz.x
	var x := use_pos.x
	if part == "后发":
		x = -x
	elif part == "侧发":
		use_pos += Vector3(-4.15 if title.ends_with("R") else 4.15, 7.10, 0.85)
		w = sz.z
		x = use_pos.z
	var end_pt := Vector2i(16, 16)
	if part == "侧发":
		end_pt = Vector2i(14, P.hair_rows_side(sides_style))
	elif part == "后发":
		end_pt = Vector2i(16, P.hair_rows_rear(rear_style))
	var start := Vector2i(
		clampi(roundi((x - w / 2.0 + 4.0) * 2.0), 0, end_pt.x - 1),
		clampi(roundi((8.0 - use_pos.y - sz.y / 2.0) * 2.0), 0, end_pt.y - 1)
	)
	start = start.min(end_pt - Vector2i.ONE)
	var size_i := Vector2i(clampi(roundi(w * 2.0), 1, end_pt.x - start.x), clampi(roundi(sz.y * 2.0), 1, end_pt.y - start.y))
	_emit_hair_box(out_quads, head_xf, sz, Rect2i(area.position + start, size_i), use_pos, rot)


static func _emit_clover_hair(out_quads: Array, head_xf: Transform3D, part: String, sides_style: int, rear_style: int) -> void:
	if part == "前发":
		_emit_hair_box(out_quads, head_xf, Vector3(2.6, 4.0, 0.96), Rect2i(0, 0, 5, 8), Vector3(-2.70, 6.00, 4.18), Vector3(-2.0, -7.0, 0.0))
		_emit_hair_box(out_quads, head_xf, Vector3(3.2, 4.0, 1.02), Rect2i(5, 0, 6, 8), Vector3(0.0, 6.00, 4.28), Vector3(-3.0, 0.0, 0.0))
		_emit_hair_box(out_quads, head_xf, Vector3(2.6, 4.0, 0.96), Rect2i(11, 0, 5, 8), Vector3(2.70, 6.00, 4.18), Vector3(-2.0, 7.0, 0.0))
		for sx: float in [-1.0, 1.0]:
			_emit_hair_box(out_quads, head_xf, Vector3(1.25, 4.8, 0.98), Rect2i(0 if sx < 0.0 else 14, 7, 2, 9), Vector3(sx * 3.78, 3.55, 4.05), Vector3(2.0, sx * 12.0, sx * 4.0))
	elif part == "侧发":
		for side_s: float in [-1.0, 1.0]:
			_emit_hair_box(out_quads, head_xf, Vector3(1.55, 4.9, 4.3), Rect2i(21, 0, 9, 10), Vector3(side_s * 4.45, 4.95, 0.10), Vector3(0.0, 0.0, side_s * -5.0))
			_emit_hair_box(out_quads, head_xf, Vector3(1.95, 3.0, 4.0), Rect2i(22, 8, 8, 8), Vector3(side_s * 4.85, 1.95, 0.05), Vector3(3.0, 0.0, side_s * -14.0))
			_emit_hair_box(out_quads, head_xf, Vector3(1.45, 2.6, 1.7), Rect2i(26, 11, 4, 5), Vector3(side_s * 4.20, 1.25, 2.75), Vector3(0.0, 0.0, side_s * 12.0))
	elif part == "后发":
		_emit_lock(out_quads, head_xf, part, "OccipitalPillow", Vector3(8.3, 4.4, 2.15), Vector3(0.0, 5.55, -3.95), Vector3(6.0, 0.0, 0.0), sides_style, rear_style)
		for sxc: float in [-1.0, 1.0]:
			var stc: String = "R" if sxc < 0.0 else "L"
			_emit_lock(out_quads, head_xf, part, "CornerBridge_%s" % stc, Vector3(2.20, 5.9, 2.6), Vector3(sxc * 3.85, 4.45, -3.25), Vector3(4.0, sxc * -22.0, 0.0), sides_style, rear_style)
		var xs: Array[float] = [-2.95, -1.48, 0.0, 1.48, 2.95]
		var zs: Array[float] = [-4.35, -4.72, -4.88, -4.72, -4.35]
		var rzs: Array[float] = [8.0, 3.5, 0.0, -3.5, -8.0]
		for i: int in range(5):
			var ext := 0.75 if i == 2 else (0.35 if i in [0, 4] else 0.0)
			_emit_lock(out_quads, head_xf, part, "CloverBobUp_%d" % i, Vector3(2.05, 4.65, 2.05), Vector3(xs[i], 4.25, zs[i]), Vector3(4.0, 0.0, rzs[i]), sides_style, rear_style)
			_emit_lock(out_quads, head_xf, part, "CloverBobHem_%d" % i, Vector3(2.10, 3.25 + ext, 1.95), Vector3(xs[i] * 1.08, 1.35 - ext * 0.35, zs[i] - 0.12), Vector3(8.0, 0.0, rzs[i] * 1.5), sides_style, rear_style)
		for sxf: float in [-1.0, 1.0]:
			var stf: String = "R" if sxf < 0.0 else "L"
			_emit_lock(out_quads, head_xf, part, "CloverBobWing_%s" % stf, Vector3(1.85, 2.95, 1.95), Vector3(sxf * 4.55, 1.65, -3.10), Vector3(6.0, sxf * -18.0, sxf * -18.0), sides_style, rear_style)


static func _emit_bangs_geom(out_quads: Array, head_xf: Transform3D, style: int, sides_style: int, rear_style: int) -> void:
	var part := "前发"
	match style:
		1:
			_emit_lock(out_quads, head_xf, part, "BluntMid", Vector3(6.2, 3.55, 0.94), Vector3(0.0, 6.12, 4.22), Vector3(-4.0, 0.0, 0.0), sides_style, rear_style)
			for sx: float in [-1.0, 1.0]:
				var t: String = "R" if sx < 0.0 else "L"
				_emit_lock(out_quads, head_xf, part, "HimeCorner_%s" % t, Vector3(1.55, 3.65, 0.96), Vector3(sx * 3.45, 6.08, 4.16), Vector3(-4.0, sx * 10.0, 0.0), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "HimeCheek_%s" % t, Vector3(1.42, 5.65, 1.05), Vector3(sx * 3.72, 3.15, 4.12), Vector3(2.0, sx * 14.0, sx * 5.5), sides_style, rear_style)
		2:
			var hs: Array[float] = [3.55, 3.35, 3.45, 3.20, 3.55]
			for i in 5:
				var bx := (-2.0 + float(i)) * 1.45
				_emit_lock(out_quads, head_xf, part, "Choppy_%d" % i, Vector3(1.42, hs[i], 0.90), Vector3(bx, 7.85 - hs[i] * 0.5, 4.20), Vector3(-4.0, 0.0, (float(i) - 2.0) * -2.0), sides_style, rear_style)
			for sx: float in [-1.0, 1.0]:
				_emit_lock(out_quads, head_xf, part, "ChoppySide_%s" % ("R" if sx < 0.0 else "L"), Vector3(1.12, 3.75, 0.88), Vector3(sx * 3.75, 4.75, 4.10), Vector3(-2.0, sx * 12.0, sx * 4.0), sides_style, rear_style)
		3:
			for i in 4:
				var bx := (-1.5 + float(i)) * 1.62
				var bh := 3.65 if (i == 1 or i == 2) else 3.35
				_emit_lock(out_quads, head_xf, part, "Wisp_%d" % i, Vector3(1.02, bh, 0.84), Vector3(bx, 7.88 - bh * 0.5, 4.24), Vector3(-6.0, 0.0, (1.5 - float(i)) * 4.5), sides_style, rear_style)
			for sx: float in [-1.0, 1.0]:
				_emit_lock(out_quads, head_xf, part, "AiryFrame_%s" % ("R" if sx < 0.0 else "L"), Vector3(1.15, 4.35, 0.90), Vector3(sx * 3.76, 4.45, 4.10), Vector3(0.0, sx * 14.0, sx * 5.5), sides_style, rear_style)
		4:
			_emit_lock(out_quads, head_xf, part, "SweepA", Vector3(2.55, 3.85, 0.94), Vector3(-2.60, 5.95, 4.20), Vector3(-4.0, 6.0, 11.0), sides_style, rear_style)
			_emit_lock(out_quads, head_xf, part, "SweepB", Vector3(2.95, 3.75, 0.96), Vector3(-0.32, 5.92, 4.25), Vector3(-5.0, 0.0, 15.0), sides_style, rear_style)
			_emit_lock(out_quads, head_xf, part, "SweepC", Vector3(2.85, 3.15, 0.92), Vector3(2.22, 6.25, 4.20), Vector3(-4.0, -6.0, 13.0), sides_style, rear_style)
			_emit_lock(out_quads, head_xf, part, "SweepCheek_R", Vector3(1.35, 5.05, 0.95), Vector3(-3.72, 3.65, 4.10), Vector3(2.0, -14.0, -6.0), sides_style, rear_style)
			_emit_lock(out_quads, head_xf, part, "SweepCheek_L", Vector3(1.15, 4.05, 0.90), Vector3(3.75, 4.35, 4.08), Vector3(0.0, 14.0, 5.0), sides_style, rear_style)
		5:
			for sx: float in [-1.0, 1.0]:
				var t: String = "R" if sx < 0.0 else "L"
				_emit_lock(out_quads, head_xf, part, "CurtainTop_%s" % t, Vector3(3.35, 3.65, 0.95), Vector3(sx * 2.25, 6.08, 4.22), Vector3(-5.0, sx * 8.0, sx * -15.0), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "CurtainCheek_%s" % t, Vector3(1.35, 4.85, 0.98), Vector3(sx * 3.76, 3.65, 4.12), Vector3(2.0, sx * 14.0, sx * -6.5), sides_style, rear_style)
		6:
			for sx: float in [-1.0, 1.0]:
				var t: String = "R" if sx < 0.0 else "L"
				_emit_lock(out_quads, head_xf, part, "Heart_%s" % t, Vector3(2.35, 3.75, 0.96), Vector3(sx * 1.16, 6.02, 4.26), Vector3(-6.0, 0.0, sx * 14.0), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "HeartSide_%s" % t, Vector3(1.50, 4.25, 0.92), Vector3(sx * 3.58, 4.75, 4.12), Vector3(-2.0, sx * 12.0, sx * 5.5), sides_style, rear_style)
		7:
			_emit_lock(out_quads, head_xf, part, "HugFringeMid", Vector3(5.90, 3.62, 0.96), Vector3(0.0, 6.08, 4.24), Vector3(-4.0, 0.0, 0.0), sides_style, rear_style)
			for sx: float in [-1.0, 1.0]:
				var t: String = "R" if sx < 0.0 else "L"
				_emit_lock(out_quads, head_xf, part, "HugFringeSide_%s" % t, Vector3(1.68, 3.72, 0.96), Vector3(sx * 3.38, 6.05, 4.18), Vector3(-4.0, sx * 12.0, 0.0), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "HugCheekUpper_%s" % t, Vector3(1.38, 3.95, 1.05), Vector3(sx * 3.70, 4.05, 4.14), Vector3(2.0, sx * 16.0, sx * 3.0), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "HugCheekTip_%s" % t, Vector3(1.22, 2.65, 0.98), Vector3(sx * 3.54, 1.55, 4.10), Vector3(4.0, sx * 18.0, sx * 12.0), sides_style, rear_style)
		8:
			var xs8: Array[float] = [-2.75, -1.35, 0.0, 1.35, 2.75]
			var hs8: Array[float] = [3.65, 3.50, 3.68, 3.42, 3.65]
			for i in 5:
				_emit_lock(out_quads, head_xf, part, "StarBang_%d" % i, Vector3(1.52, hs8[i], 0.96), Vector3(xs8[i], 7.88 - hs8[i] * 0.5, 4.24), Vector3(-4.5, 0.0, (float(i) - 2.0) * -2.5), sides_style, rear_style)
			for sx: float in [-1.0, 1.0]:
				var t: String = "R" if sx < 0.0 else "L"
				_emit_lock(out_quads, head_xf, part, "StarCheekIn_%s" % t, Vector3(1.28, 5.25, 0.98), Vector3(sx * 3.64, 3.40, 4.14), Vector3(2.0, sx * 16.0, sx * 8.5), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "StarCheekOut_%s" % t, Vector3(1.12, 4.05, 0.95), Vector3(sx * 4.02, 2.65, 3.72), Vector3(4.0, sx * 14.0, sx * -7.0), sides_style, rear_style)
		9:
			_emit_lock(out_quads, head_xf, part, "ScholarPartR", Vector3(3.25, 3.68, 0.95), Vector3(-2.12, 6.06, 4.22), Vector3(-5.0, -8.0, 13.0), sides_style, rear_style)
			_emit_lock(out_quads, head_xf, part, "ScholarPartL", Vector3(3.55, 3.68, 0.95), Vector3(2.02, 6.06, 4.24), Vector3(-5.0, 8.0, -11.0), sides_style, rear_style)
			for sx: float in [-1.0, 1.0]:
				var t: String = "R" if sx < 0.0 else "L"
				_emit_lock(out_quads, head_xf, part, "ScholarCheek_%s" % t, Vector3(1.25, 5.85, 0.96), Vector3(sx * 3.66, 3.05, 4.14), Vector3(2.0, sx * 16.0, sx * 4.5), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "ScholarTip_%s" % t, Vector3(1.02, 2.25, 0.88), Vector3(sx * 3.50, 0.25, 4.08), Vector3(5.0, sx * 16.0, sx * 7.0), sides_style, rear_style)
		10:
			var xs10: Array[float] = [-2.55, -1.25, 0.0, 1.25, 2.55]
			var hs10: Array[float] = [3.45, 3.78, 3.30, 3.75, 3.45]
			for i in 5:
				_emit_lock(out_quads, head_xf, part, "Plume_%d" % i, Vector3(1.34, hs10[i], 0.92), Vector3(xs10[i], 7.88 - hs10[i] * 0.5, 4.24), Vector3(-6.0, 0.0, (float(i) - 2.0) * -4.0), sides_style, rear_style)
			for sx: float in [-1.0, 1.0]:
				var t: String = "R" if sx < 0.0 else "L"
				_emit_lock(out_quads, head_xf, part, "PlumeCheek_%s" % t, Vector3(1.26, 4.95, 0.96), Vector3(sx * 3.68, 3.55, 4.12), Vector3(2.0, sx * 16.0, sx * 7.0), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "PlumeFlare_%s" % t, Vector3(1.08, 2.45, 0.90), Vector3(sx * 3.92, 1.25, 3.88), Vector3(4.0, sx * 18.0, sx * -12.0), sides_style, rear_style)
		11:
			_emit_lock(out_quads, head_xf, part, "CoverTopA", Vector3(4.35, 3.65, 0.96), Vector3(-1.82, 6.05, 4.24), Vector3(-5.0, -6.0, 12.0), sides_style, rear_style)
			_emit_lock(out_quads, head_xf, part, "CoverEye", Vector3(3.15, 4.65, 1.02), Vector3(-2.35, 4.25, 4.28), Vector3(-2.0, -10.0, 16.0), sides_style, rear_style)
			_emit_lock(out_quads, head_xf, part, "CoverTip", Vector3(1.85, 2.85, 0.95), Vector3(-3.15, 1.85, 4.16), Vector3(2.0, -14.0, 10.0), sides_style, rear_style)
			_emit_lock(out_quads, head_xf, part, "CoverOtherTop", Vector3(3.55, 3.25, 0.92), Vector3(2.20, 6.24, 4.20), Vector3(-4.0, 10.0, -13.0), sides_style, rear_style)
			_emit_lock(out_quads, head_xf, part, "CoverOtherCheek", Vector3(1.22, 4.55, 0.92), Vector3(3.72, 3.95, 4.12), Vector3(2.0, 16.0, 6.0), sides_style, rear_style)
		12:
			for i in 3:
				_emit_lock(out_quads, head_xf, part, "DragonWisp_%d" % i, Vector3(1.22, 3.45, 0.88), Vector3((-1.0 + float(i)) * 2.12, 6.15, 4.22), Vector3(-5.0, 0.0, (1.0 - float(i)) * 5.0), sides_style, rear_style)
			for sx: float in [-1.0, 1.0]:
				var t: String = "R" if sx < 0.0 else "L"
				_emit_lock(out_quads, head_xf, part, "TendrilTop_%s" % t, Vector3(1.22, 4.45, 0.96), Vector3(sx * 3.65, 4.35, 4.18), Vector3(0.0, sx * 14.0, sx * 4.0), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "TendrilMid_%s" % t, Vector3(1.05, 3.45, 0.92), Vector3(sx * 3.48, 1.25, 4.16), Vector3(4.0, sx * 14.0, sx * 6.0), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "TendrilEnd_%s" % t, Vector3(0.88, 2.15, 0.85), Vector3(sx * 3.58, -1.05, 4.05), Vector3(6.0, sx * 12.0, sx * -8.0), sides_style, rear_style)
		13:
			_emit_hair_box(out_quads, head_xf, Vector3(2.6, 4.0, 0.96), Rect2i(0, 0, 5, 8), Vector3(-2.70, 6.00, 4.18), Vector3(-2.0, -7.0, 0.0))
			_emit_hair_box(out_quads, head_xf, Vector3(3.2, 4.0, 1.02), Rect2i(5, 0, 6, 8), Vector3(0.0, 6.00, 4.26), Vector3(-3.0, 0.0, 0.0))
			_emit_hair_box(out_quads, head_xf, Vector3(2.6, 4.0, 0.96), Rect2i(11, 0, 5, 8), Vector3(2.70, 6.00, 4.18), Vector3(-2.0, 7.0, 0.0))
			for sx: float in [-1.0, 1.0]:
				_emit_hair_box(out_quads, head_xf, Vector3(1.32, 4.25, 1.00), Rect2i(0 if sx < 0.0 else 14, 7, 2, 7), Vector3(sx * 3.74, 3.85, 4.08), Vector3(2.0, sx * 14.0, sx * 4.5))
				_emit_hair_box(out_quads, head_xf, Vector3(1.24, 2.55, 0.96), Rect2i(0 if sx < 0.0 else 14, 12, 2, 4), Vector3(sx * 3.52, 1.25, 4.06), Vector3(4.0, sx * 16.0, sx * 12.0))
		14:
			_emit_hair_box(out_quads, head_xf, Vector3(2.5, 4.0, 0.96), Rect2i(0, 0, 5, 8), Vector3(-2.75, 6.00, 4.18), Vector3(-2.0, -7.0, 0.0))
			_emit_hair_box(out_quads, head_xf, Vector3(3.0, 4.5, 1.02), Rect2i(5, 0, 6, 9), Vector3(0.0, 5.75, 4.26), Vector3(-3.0, 0.0, 0.0))
			_emit_hair_box(out_quads, head_xf, Vector3(2.5, 4.0, 0.96), Rect2i(11, 0, 5, 8), Vector3(2.75, 6.00, 4.18), Vector3(-2.0, 7.0, 0.0))
			for sx: float in [-1.0, 1.0]:
				_emit_hair_box(out_quads, head_xf, Vector3(1.26, 4.35, 0.98), Rect2i(0 if sx < 0.0 else 14, 7, 2, 7), Vector3(sx * 3.72, 3.82, 4.08), Vector3(2.0, sx * 14.0, sx * 5.0))
				_emit_hair_box(out_quads, head_xf, Vector3(1.16, 2.85, 0.94), Rect2i(0 if sx < 0.0 else 14, 12, 2, 4), Vector3(sx * 3.38, 0.95, 4.04), Vector3(5.0, sx * 18.0, sx * 15.0))
		15:
			_emit_lock(out_quads, head_xf, part, "MicroMid", Vector3(5.90, 2.38, 0.96), Vector3(0.0, 6.72, 4.24), Vector3(-5.0, 0.0, 0.0), sides_style, rear_style)
			for sx: float in [-1.0, 1.0]:
				var t: String = "R" if sx < 0.0 else "L"
				_emit_lock(out_quads, head_xf, part, "MicroCorner_%s" % t, Vector3(1.52, 2.48, 0.94), Vector3(sx * 3.40, 6.66, 4.16), Vector3(-4.0, sx * 10.0, 0.0), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "MicroCheek_%s" % t, Vector3(1.12, 3.65, 0.90), Vector3(sx * 3.66, 4.42, 4.10), Vector3(2.0, sx * 15.0, sx * 7.5), sides_style, rear_style)
		16:
			_emit_lock(out_quads, head_xf, part, "CommaUp", Vector3(3.15, 3.25, 1.02), Vector3(-2.12, 6.26, 4.26), Vector3(-4.0, -6.0, 12.0), sides_style, rear_style)
			_emit_lock(out_quads, head_xf, part, "CommaHook", Vector3(1.88, 2.28, 1.06), Vector3(-0.92, 4.74, 4.34), Vector3(-6.0, -8.0, -28.0), sides_style, rear_style)
			_emit_lock(out_quads, head_xf, part, "CommaOpen", Vector3(3.38, 2.48, 0.94), Vector3(2.26, 6.72, 4.22), Vector3(-6.0, 10.0, -18.0), sides_style, rear_style)
			for sx: float in [-1.0, 1.0]:
				var t: String = "R" if sx < 0.0 else "L"
				_emit_lock(out_quads, head_xf, part, "CommaSide_%s" % t, Vector3(1.15, 3.68, 0.90), Vector3(sx * 3.74, 4.65, 4.08), Vector3(0.0, sx * 12.0, sx * 4.0), sides_style, rear_style)
		17:
			_emit_lock(out_quads, head_xf, part, "PompFront", Vector3(6.10, 1.48, 1.38), Vector3(0.0, 7.62, 3.88), Vector3(-12.0, 0.0, 0.0), sides_style, rear_style)
			_emit_lock(out_quads, head_xf, part, "PompSweep", Vector3(6.25, 0.96, 3.05), Vector3(0.0, 8.22, 2.25), Vector3(-8.0, 0.0, 0.0), sides_style, rear_style)
			for sx: float in [-1.0, 1.0]:
				var t: String = "R" if sx < 0.0 else "L"
				_emit_lock(out_quads, head_xf, part, "PompWave_%s" % t, Vector3(2.15, 1.65, 1.55), Vector3(sx * 2.95, 7.48, 3.72), Vector3(-10.0, sx * 16.0, sx * -8.0), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "PompTemple_%s" % t, Vector3(1.12, 2.85, 0.92), Vector3(sx * 3.82, 5.56, 3.90), Vector3(0.0, sx * 14.0, sx * 3.0), sides_style, rear_style)
		18:
			var wx18: Array[float] = [-2.95, -1.52, 0.0, 1.52, 2.95]
			var wy18: Array[float] = [6.36, 5.96, 6.26, 5.96, 6.36]
			var wz18: Array[float] = [4.26, 4.46, 4.38, 4.46, 4.26]
			for i in 5:
				_emit_lock(out_quads, head_xf, part, "WoolBang_%d" % i, Vector3(1.92, 2.55, 1.38), Vector3(wx18[i], wy18[i], wz18[i]), Vector3(-6.0 if (i % 2 == 0) else 5.0, 0.0, (float(i) - 2.0) * -6.0), sides_style, rear_style)
			for sx: float in [-1.0, 1.0]:
				var t: String = "R" if sx < 0.0 else "L"
				_emit_lock(out_quads, head_xf, part, "WoolCheekA_%s" % t, Vector3(1.66, 2.38, 1.34), Vector3(sx * 3.82, 4.25, 4.14), Vector3(4.0, sx * 12.0, sx * -8.0), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "WoolCheekB_%s" % t, Vector3(1.52, 2.08, 1.24), Vector3(sx * 3.68, 2.62, 4.10), Vector3(-4.0, sx * 14.0, sx * 12.0), sides_style, rear_style)
		19:
			_emit_lock(out_quads, head_xf, part, "FrontBraidBase", Vector3(7.45, 1.32, 0.98), Vector3(0.0, 7.22, 4.16), Vector3(-4.0, 0.0, 0.0), sides_style, rear_style)
			for i in 6:
				var sgn := 1.0 if (i % 2 == 0) else -1.0
				var bx := (-2.5 + float(i)) * 1.24
				_emit_lock(out_quads, head_xf, part, "FrontBraid_%d" % i, Vector3(1.32, 1.12, 0.92), Vector3(bx, 7.26 + 0.05 * sgn, 4.28), Vector3(-4.0, 0.0, 14.0 * sgn), sides_style, rear_style)
			_emit_lock(out_quads, head_xf, part, "BraidWispL", Vector3(1.12, 2.22, 0.86), Vector3(-1.75, 5.95, 4.20), Vector3(-4.0, 0.0, 10.0), sides_style, rear_style)
			_emit_lock(out_quads, head_xf, part, "BraidWispR", Vector3(1.12, 2.22, 0.86), Vector3(1.75, 5.95, 4.20), Vector3(-4.0, 0.0, -10.0), sides_style, rear_style)
			for sx: float in [-1.0, 1.0]:
				var t: String = "R" if sx < 0.0 else "L"
				_emit_lock(out_quads, head_xf, part, "BraidCheek_%s" % t, Vector3(1.20, 4.35, 0.92), Vector3(sx * 3.72, 3.95, 4.10), Vector3(2.0, sx * 14.0, sx * 5.0), sides_style, rear_style)
		20:
			_emit_lock(out_quads, head_xf, part, "TousleRoot", Vector3(6.90, 2.15, 0.96), Vector3(0.0, 7.12, 4.18), Vector3(-4.0, 0.0, 0.0), sides_style, rear_style)
			var xs20: Array[float] = [-2.78, -1.42, 0.05, 1.48, 2.82]
			var hs20: Array[float] = [3.15, 3.85, 3.05, 3.75, 3.20]
			var rzs20: Array[float] = [18.0, 9.0, -11.0, 12.0, -19.0]
			var rxs20: Array[float] = [-9.0, -7.0, -11.0, -8.0, -10.0]
			for i in 5:
				_emit_lock(out_quads, head_xf, part, "Tousle_%d" % i, Vector3(1.62, hs20[i], 1.02), Vector3(xs20[i], 7.82 - hs20[i] * 0.48, 4.26 + (0.10 if (i % 2 == 1) else 0.0)), Vector3(rxs20[i], 0.0, rzs20[i]), sides_style, rear_style)
			for sx: float in [-1.0, 1.0]:
				var t: String = "R" if sx < 0.0 else "L"
				_emit_lock(out_quads, head_xf, part, "TousleFlick_%s" % t, Vector3(1.26, 2.85, 0.96), Vector3(sx * 3.92, 5.08, 4.06), Vector3(-6.0, sx * 14.0, sx * -20.0), sides_style, rear_style)


static func _emit_sides_geom(out_quads: Array, head_xf: Transform3D, style: int, sides_style: int, rear_style: int) -> void:
	var part := "侧发"
	for sx: float in [-1.0, 1.0]:
		var t: String = "R" if sx < 0.0 else "L"
		match style:
			1:
				_emit_lock(out_quads, head_xf, part, "WaveSideA_%s" % t, Vector3(1.48, 5.40, 3.75), Vector3(sx * 0.12, -2.60, -0.25), Vector3(0.0, 0.0, sx * -4.5), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "WaveSideB_%s" % t, Vector3(1.36, 3.55, 3.15), Vector3(sx * 0.32, -6.15, -0.55), Vector3(5.0, 0.0, sx * -10.0), sides_style, rear_style)
			2:
				_emit_lock(out_quads, head_xf, part, "JellyBowl_%s" % t, Vector3(1.55, 5.20, 4.35), Vector3(sx * 0.10, -2.50, -0.55), Vector3(0.0, 0.0, sx * 7.0), sides_style, rear_style)
			3:
				_emit_lock(out_quads, head_xf, part, "WolfUpper_%s" % t, Vector3(1.38, 3.15, 3.55), Vector3(sx * 0.32, -1.85, -1.05), Vector3(0.0, 0.0, sx * -12.0), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "WolfMid_%s" % t, Vector3(1.32, 3.15, 3.25), Vector3(sx * 0.52, -4.45, -1.25), Vector3(3.0, 0.0, sx * -16.0), sides_style, rear_style)
			4:
				_emit_lock(out_quads, head_xf, part, "SleekSide_%s" % t, Vector3(1.28, 5.40, 3.45), Vector3(0.0, -2.70, -0.25), Vector3(0.0, 0.0, sx * -3.0), sides_style, rear_style)
			5:
				_emit_lock(out_quads, head_xf, part, "BobSideA_%s" % t, Vector3(1.45, 4.25, 3.95), Vector3(sx * 0.08, -2.10, -0.35), Vector3(0.0, 0.0, sx * -2.0), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "BobSideB_%s" % t, Vector3(1.35, 2.65, 3.55), Vector3(sx * -0.12, -5.05, 0.05), Vector3(0.0, 0.0, sx * 15.0), sides_style, rear_style)
			6:
				_emit_lock(out_quads, head_xf, part, "LongSideBase_%s" % t, Vector3(1.38, 5.25, 3.55), Vector3(sx * 0.08, -2.55, -0.65), Vector3(2.0, 0.0, sx * -3.5), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "LongChestLockA_%s" % t, Vector3(1.18, 4.45, 1.55), Vector3(sx * -0.08, -5.15, 1.10), Vector3(3.0, 0.0, sx * 5.5), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "LongChestLockB_%s" % t, Vector3(1.02, 3.25, 1.35), Vector3(sx * -0.22, -8.25, 1.25), Vector3(4.0, 0.0, sx * 4.0), sides_style, rear_style)
			7:
				_emit_lock(out_quads, head_xf, part, "FluffySideA_%s" % t, Vector3(1.52, 4.45, 3.85), Vector3(sx * 0.18, -2.15, -0.55), Vector3(2.0, 0.0, sx * -6.5), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "FluffySideB_%s" % t, Vector3(1.62, 4.15, 3.45), Vector3(sx * 0.58, -5.45, -0.85), Vector3(5.0, 0.0, sx * -14.0), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "FluffySideC_%s" % t, Vector3(1.45, 3.25, 2.85), Vector3(sx * 0.95, -8.15, -1.05), Vector3(7.0, 0.0, sx * -18.0), sides_style, rear_style)
			8:
				_emit_lock(out_quads, head_xf, part, "StraightSideA_%s" % t, Vector3(1.32, 5.65, 3.65), Vector3(sx * 0.06, -2.75, -0.35), Vector3(0.0, 0.0, sx * -2.0), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "StraightSideB_%s" % t, Vector3(1.22, 4.85, 3.05), Vector3(sx * 0.14, -7.35, -0.35), Vector3(2.0, 0.0, sx * -3.5), sides_style, rear_style)
			9:
				_emit_lock(out_quads, head_xf, part, "CrownBraid_%s" % t, Vector3(1.15, 1.25, 4.45), Vector3(sx * 0.28, -0.85, -0.75), Vector3(4.0, 0.0, 0.0), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "OrchidSideA_%s" % t, Vector3(1.45, 4.85, 3.75), Vector3(sx * 0.12, -2.65, -0.55), Vector3(2.0, 0.0, sx * -4.5), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "OrchidSideB_%s" % t, Vector3(1.42, 3.85, 3.25), Vector3(sx * 0.38, -6.25, -0.75), Vector3(5.0, 0.0, sx * -11.0), sides_style, rear_style)
			10:
				_emit_lock(out_quads, head_xf, part, "WhaleSideA_%s" % t, Vector3(1.55, 4.35, 3.85), Vector3(sx * 0.16, -2.12, -0.45), Vector3(2.0, 0.0, sx * -6.0), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "WhaleSideB_%s" % t, Vector3(1.68, 3.85, 3.35), Vector3(sx * 0.65, -5.25, -0.78), Vector3(5.0, 0.0, sx * -15.0), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "WhaleSideC_%s" % t, Vector3(1.55, 2.75, 2.75), Vector3(sx * 1.18, -7.45, -0.95), Vector3(7.0, 0.0, sx * -24.0), sides_style, rear_style)
			11:
				_emit_lock(out_quads, head_xf, part, "SilverSideA_%s" % t, Vector3(1.38, 4.35, 3.65), Vector3(sx * 0.06, -2.10, -0.35), Vector3(1.0, 0.0, sx * -3.0), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "SilverSideB_%s" % t, Vector3(1.22, 3.35, 2.55), Vector3(sx * -0.22, -5.25, 0.28), Vector3(3.0, 0.0, sx * 12.0), sides_style, rear_style)
			12:
				_emit_lock(out_quads, head_xf, part, "CroppedSide_%s" % t, Vector3(1.22, 3.25, 3.45), Vector3(0.0, -1.62, -0.35), Vector3(0.0, 0.0, sx * -2.0), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "CroppedBurn_%s" % t, Vector3(1.06, 1.78, 1.16), Vector3(sx * -0.05, -3.48, 1.05), Vector3(0.0, 0.0, sx * 4.0), sides_style, rear_style)
			13:
				_emit_lock(out_quads, head_xf, part, "WoolSideUpF_%s" % t, Vector3(1.88, 2.65, 2.55), Vector3(sx * 0.26, -1.45, 0.55), Vector3(4.0, 0.0, sx * -8.0), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "WoolSideUpB_%s" % t, Vector3(1.94, 2.65, 2.55), Vector3(sx * 0.34, -1.55, -1.55), Vector3(-4.0, 0.0, sx * -10.0), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "WoolSideMid_%s" % t, Vector3(2.10, 2.75, 2.95), Vector3(sx * 0.58, -3.75, -0.45), Vector3(5.0, 0.0, sx * -14.0), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "WoolSideLow_%s" % t, Vector3(1.86, 2.28, 2.45), Vector3(sx * 0.28, -5.65, -0.15), Vector3(-4.0, 0.0, sx * 10.0), sides_style, rear_style)
			14:
				_emit_lock(out_quads, head_xf, part, "FlipSideA_%s" % t, Vector3(1.38, 4.08, 3.85), Vector3(sx * 0.06, -2.04, -0.30), Vector3(0.0, 0.0, sx * -2.0), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "FlipSideB_%s" % t, Vector3(1.58, 2.68, 3.75), Vector3(sx * 0.64, -4.96, -0.18), Vector3(2.0, 0.0, sx * -28.0), sides_style, rear_style)
			15:
				_emit_lock(out_quads, head_xf, part, "BraidSideTop_%s" % t, Vector3(1.16, 3.15, 2.55), Vector3(sx * 0.04, -1.58, 0.15), Vector3(0.0, 0.0, sx * -3.0), sides_style, rear_style)
				for bi in 5:
					var sgn := 1.0 if (bi % 2 == 0) else -1.0
					var bw := 1.22 - float(bi) * 0.05
					_emit_lock(out_quads, head_xf, part, "BraidSide_%d_%s" % [bi, t], Vector3(bw, 1.44, bw + 0.06), Vector3(sx * (0.12 - float(bi) * 0.03), -3.22 - float(bi) * 1.12, 0.96), Vector3(8.0 * sgn, 26.0 * sgn, sx * (7.0 * sgn)), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "BraidTip_%s" % t, Vector3(1.06, 1.38, 1.06), Vector3(sx * -0.02, -8.72, 0.96), Vector3(5.0, 0.0, sx * -8.0), sides_style, rear_style)
			16:
				_emit_lock(out_quads, head_xf, part, "RingSideTop_%s" % t, Vector3(1.24, 3.15, 2.75), Vector3(sx * 0.06, -1.58, -0.05), Vector3(0.0, 0.0, sx * -3.0), sides_style, rear_style)
				var rws16: Array[float] = [1.62, 2.08, 1.88, 1.48, 1.06]
				var rxs16: Array[float] = [0.28, 0.44, 0.36, 0.46, 0.38]
				var rzs16: Array[float] = [0.22, -0.06, 0.24, -0.04, 0.12]
				for ri in 5:
					var sgn := 1.0 if (ri % 2 == 0) else -1.0
					var rw := rws16[ri]
					_emit_lock(out_quads, head_xf, part, "RingSide_%d_%s" % [ri, t], Vector3(rw, 1.54, rw), Vector3(sx * rxs16[ri], -3.12 - float(ri) * 1.18, rzs16[ri]), Vector3(6.0 * sgn, 34.0 * sgn, sx * -6.0), sides_style, rear_style)


static func _emit_rear_geom(out_quads: Array, head_xf: Transform3D, style: int, sides_style: int, rear_style: int) -> void:
	var part := "后发"
	_emit_lock(out_quads, head_xf, part, "OccipitalPillow", Vector3(8.25, 4.35, 2.25), Vector3(0.0, 5.55, -3.95), Vector3(6.0, 0.0, 0.0), sides_style, rear_style)
	var cb_h := 4.15 if style == 15 else 6.05
	var cb_y := 5.38 if style == 15 else 4.45
	for sxc: float in [-1.0, 1.0]:
		var stc: String = "R" if sxc < 0.0 else "L"
		_emit_lock(out_quads, head_xf, part, "CornerBridge_%s" % stc, Vector3(2.15, cb_h, 2.65), Vector3(sxc * 3.82, cb_y, -3.28), Vector3(4.0, sxc * -24.0, 0.0), sides_style, rear_style)
	match style:
		1:
			var xs: Array[float] = [-2.95, -1.48, 0.0, 1.48, 2.95]
			var zs: Array[float] = [-4.18, -4.52, -4.68, -4.52, -4.18]
			var rzs: Array[float] = [7.0, 3.5, 0.0, -3.5, -7.0]
			for i in 5:
				var h_off := 0.45 if i == 2 else (0.20 if i in [1, 3] else 0.0)
				_emit_lock(out_quads, head_xf, part, "WaveUpper_%d" % i, Vector3(2.02, 5.60, 2.15), Vector3(xs[i], 3.20, zs[i]), Vector3(4.5, 0.0, rzs[i]), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "WaveMid_%d" % i, Vector3(2.08, 4.65, 2.15), Vector3(xs[i] * 1.08, -0.55, zs[i] - 0.24), Vector3(7.5, 0.0, rzs[i] * 1.25), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "WaveTip_%d" % i, Vector3(1.72, 3.15 + h_off, 1.85), Vector3(xs[i] * 1.14, -3.45 - h_off * 0.4, zs[i] - 0.42), Vector3(4.5, 0.0, rzs[i] * 1.4), sides_style, rear_style)
		2:
			var xs2: Array[float] = [-2.80, -1.40, 0.0, 1.40, 2.80]
			var zs2: Array[float] = [-4.35, -4.70, -4.85, -4.70, -4.35]
			var rzs2: Array[float] = [5.5, 2.8, 0.0, -2.8, -5.5]
			for i in 5:
				_emit_lock(out_quads, head_xf, part, "JellyTop_%d" % i, Vector3(1.92, 4.75, 2.10), Vector3(xs2[i], 4.35, zs2[i]), Vector3(-4.0, 0.0, rzs2[i]), sides_style, rear_style)
			for sxj: float in [-1.0, 1.0]:
				var stj: String = "R" if sxj < 0.0 else "L"
				_emit_lock(out_quads, head_xf, part, "JellyTail_%s" % stj, Vector3(1.75, 7.40, 1.95), Vector3(sxj * 2.45, -0.25, -3.78), Vector3(3.0, 0.0, sxj * -4.5), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "JellyInnerTail_%s" % stj, Vector3(1.75, 7.80, 1.95), Vector3(sxj * 0.88, -0.45, -4.08), Vector3(3.0, 0.0, sxj * -1.8), sides_style, rear_style)
		3:
			var xs3: Array[float] = [-2.75, -0.95, 0.95, 2.75]
			var zs3: Array[float] = [-4.45, -4.78, -4.78, -4.45]
			var rzs3: Array[float] = [11.0, 4.0, -4.0, -11.0]
			for i in 4:
				_emit_lock(out_quads, head_xf, part, "WolfFlare_%d" % i, Vector3(1.95, 3.55, 2.05), Vector3(xs3[i], 3.05, zs3[i]), Vector3(11.0, 0.0, rzs3[i]), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "WolfMullet_%d" % i, Vector3(1.65, 4.15, 1.90), Vector3(xs3[i] * 0.96, 0.25, zs3[i] + 0.18), Vector3(6.0, 0.0, rzs3[i] * 0.75), sides_style, rear_style)
		4:
			var xs4: Array[float] = [-2.58, -0.92, 0.92, 2.58]
			var zs4: Array[float] = [-4.32, -4.65, -4.65, -4.32]
			var rzs4: Array[float] = [5.0, 2.0, -2.0, -5.0]
			for i in 4:
				_emit_lock(out_quads, head_xf, part, "SleekPrism_%d" % i, Vector3(1.98, 5.35, 1.95), Vector3(xs4[i], 3.95, zs4[i]), Vector3(4.0, 0.0, rzs4[i]), sides_style, rear_style)
		5:
			var xs5: Array[float] = [-2.85, -1.42, 0.0, 1.42, 2.85]
			var zs5: Array[float] = [-4.38, -4.78, -4.92, -4.78, -4.38]
			for i in 5:
				_emit_lock(out_quads, head_xf, part, "BobUpper_%d" % i, Vector3(1.96, 4.55, 2.10), Vector3(xs5[i], 4.25, zs5[i]), Vector3(-3.0, 0.0, (2.0 - float(i)) * 2.2), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "BobCurl_%d" % i, Vector3(1.88, 2.85, 1.95), Vector3(xs5[i] * 0.96, 1.15, zs5[i] + 0.42), Vector3(-14.0, 0.0, (2.0 - float(i)) * 2.8), sides_style, rear_style)
		6:
			var xs6: Array[float] = [-2.90, -1.45, 0.0, 1.45, 2.90]
			var zs6: Array[float] = [-4.05, -4.38, -4.52, -4.38, -4.05]
			var rzs6: Array[float] = [4.5, 2.0, 0.0, -2.0, -4.5]
			for i in 5:
				var extra := 0.85 if i == 2 else (0.45 if i in [1, 3] else 0.0)
				_emit_lock(out_quads, head_xf, part, "StraightUp_%d" % i, Vector3(1.98, 6.25, 2.15), Vector3(xs6[i], 3.10, zs6[i]), Vector3(3.0, 0.0, rzs6[i]), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "StraightDn_%d" % i, Vector3(1.88, 5.55 + extra, 2.05), Vector3(xs6[i] * 1.04, -1.85 - extra * 0.42, zs6[i] - 0.16), Vector3(2.5, 0.0, rzs6[i] * 1.1), sides_style, rear_style)
		7:
			var xs7: Array[float] = [-3.25, -1.65, 0.0, 1.65, 3.25]
			var zs7: Array[float] = [-4.12, -4.52, -4.68, -4.52, -4.12]
			var rzs7: Array[float] = [11.0, 5.5, 0.0, -5.5, -11.0]
			for i in 5:
				_emit_lock(out_quads, head_xf, part, "StarWaveA_%d" % i, Vector3(2.15, 5.50, 2.25), Vector3(xs7[i], 3.25, zs7[i]), Vector3(4.5, 0.0, rzs7[i]), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "StarWaveB_%d" % i, Vector3(2.28, 5.10, 2.25), Vector3(xs7[i] * 1.22, -0.85, zs7[i] - 0.28), Vector3(7.5, 0.0, rzs7[i] * 1.5), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "StarWaveC_%d" % i, Vector3(1.98, 4.05, 2.00), Vector3(xs7[i] * 1.38, -4.25, zs7[i] - 0.48), Vector3(5.0, 0.0, rzs7[i] * 1.8), sides_style, rear_style)
			for sx: float in [-1.0, 1.0]:
				var t: String = "R" if sx < 0.0 else "L"
				_emit_lock(out_quads, head_xf, part, "StarBillow_%s" % t, Vector3(2.05, 5.45, 2.05), Vector3(sx * 4.85, -0.55, -3.75), Vector3(7.0, sx * -18.0, sx * -22.0), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "StarBillowTip_%s" % t, Vector3(1.75, 3.85, 1.80), Vector3(sx * 5.75, -3.85, -3.95), Vector3(4.5, sx * -22.0, sx * -28.0), sides_style, rear_style)
		8:
			var xs8: Array[float] = [-3.05, -1.52, 0.0, 1.52, 3.05]
			var zs8: Array[float] = [-4.12, -4.48, -4.64, -4.48, -4.12]
			var rzs8: Array[float] = [8.5, 4.2, 0.0, -4.2, -8.5]
			for i in 5:
				var tip_ext := 1.05 if i == 2 else (0.55 if i in [1, 3] else 0.0)
				_emit_lock(out_quads, head_xf, part, "DragonHairA_%d" % i, Vector3(2.08, 5.65, 2.20), Vector3(xs8[i], 3.25, zs8[i]), Vector3(4.0, 0.0, rzs8[i]), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "DragonHairB_%d" % i, Vector3(2.05, 4.95, 2.15), Vector3(xs8[i] * 1.14, -0.85, zs8[i] - 0.25), Vector3(7.0, 0.0, rzs8[i] * 1.35), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "DragonHairC_%d" % i, Vector3(1.72, 3.95 + tip_ext, 1.90), Vector3(xs8[i] * 1.18, -4.25 - tip_ext * 0.35, zs8[i] - 0.48), Vector3(9.0, 0.0, rzs8[i] * 1.45), sides_style, rear_style)
			for sx: float in [-1.0, 1.0]:
				_emit_lock(out_quads, head_xf, part, "DragonCurl_%s" % ("R" if sx < 0.0 else "L"), Vector3(1.75, 4.45, 1.95), Vector3(sx * 4.45, 0.65, -3.65), Vector3(6.0, sx * -16.0, sx * -16.0), sides_style, rear_style)
		9:
			var xs9: Array[float] = [-3.10, -1.55, 0.0, 1.55, 3.10]
			var zs9: Array[float] = [-4.15, -4.52, -4.68, -4.52, -4.15]
			var rzs9: Array[float] = [9.0, 4.5, 0.0, -4.5, -9.0]
			for i in 5:
				_emit_lock(out_quads, head_xf, part, "OrchidBackA_%d" % i, Vector3(2.12, 5.35, 2.20), Vector3(xs9[i], 3.35, zs9[i]), Vector3(4.0, 0.0, rzs9[i]), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "OrchidBackB_%d" % i, Vector3(2.18, 4.65, 2.15), Vector3(xs9[i] * 1.16, -0.65, zs9[i] - 0.26), Vector3(7.0, 0.0, rzs9[i] * 1.4), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "OrchidBackC_%d" % i, Vector3(1.85, 2.95, 1.90), Vector3(xs9[i] * 1.22, -3.35, zs9[i] - 0.42), Vector3(4.0, 0.0, rzs9[i] * 1.6), sides_style, rear_style)
		10:
			var xs10: Array[float] = [-2.95, -1.48, 0.0, 1.48, 2.95]
			var zs10: Array[float] = [-4.02, -4.36, -4.50, -4.36, -4.02]
			var rzs10: Array[float] = [5.5, 2.5, 0.0, -2.5, -5.5]
			for i in 5:
				var extra := 1.15 if i == 2 else (0.60 if i in [1, 3] else 0.0)
				_emit_lock(out_quads, head_xf, part, "WolfLongA_%d" % i, Vector3(1.96, 6.45, 2.15), Vector3(xs10[i], 3.10, zs10[i]), Vector3(3.5, 0.0, rzs10[i]), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "WolfLongB_%d" % i, Vector3(1.86, 6.35 + extra, 2.00), Vector3(xs10[i] * 1.08, -2.25 - extra * 0.42, zs10[i] - 0.22), Vector3(4.5, 0.0, rzs10[i] * 1.3), sides_style, rear_style)
		11:
			var xs11: Array[float] = [-3.20, -1.60, 0.0, 1.60, 3.20]
			var zs11: Array[float] = [-4.12, -4.50, -4.64, -4.50, -4.12]
			var rzs11: Array[float] = [11.5, 5.5, 0.0, -5.5, -11.5]
			for i in 5:
				_emit_lock(out_quads, head_xf, part, "WhaleWaveA_%d" % i, Vector3(2.12, 5.15, 2.18), Vector3(xs11[i], 3.35, zs11[i]), Vector3(4.5, 0.0, rzs11[i]), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "WhaleWaveB_%d" % i, Vector3(2.26, 4.25, 2.12), Vector3(xs11[i] * 1.24, -0.35, zs11[i] - 0.24), Vector3(7.5, 0.0, rzs11[i] * 1.5), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "WhaleWaveC_%d" % i, Vector3(1.98, 2.75, 1.88), Vector3(xs11[i] * 1.40, -2.85, zs11[i] - 0.40), Vector3(5.0, 0.0, rzs11[i] * 1.85), sides_style, rear_style)
			for sx: float in [-1.0, 1.0]:
				var t: String = "R" if sx < 0.0 else "L"
				_emit_lock(out_quads, head_xf, part, "WhaleBillow_%s" % t, Vector3(1.95, 4.15, 1.95), Vector3(sx * 4.48, 0.35, -3.65), Vector3(7.0, sx * -18.0, sx * -20.0), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "WhaleBillowTip_%s" % t, Vector3(1.75, 2.45, 1.72), Vector3(sx * 5.05, -1.65, -3.75), Vector3(4.5, sx * -20.0, sx * -26.0), sides_style, rear_style)
		12:
			var xs12: Array[float] = [-2.95, -1.48, 0.0, 1.48, 2.95]
			var zs12: Array[float] = [-4.15, -4.50, -4.64, -4.50, -4.15]
			var rzs12: Array[float] = [8.0, 4.0, 0.0, -4.0, -8.0]
			for i in 5:
				var mid_ext := 0.55 if i == 2 else (0.25 if i in [1, 3] else 0.0)
				_emit_lock(out_quads, head_xf, part, "SilverRearA_%d" % i, Vector3(2.02, 4.65, 2.08), Vector3(xs12[i], 3.55, zs12[i]), Vector3(3.5, 0.0, rzs12[i]), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "SilverRearB_%d" % i, Vector3(1.88, 3.45 + mid_ext, 1.90), Vector3(xs12[i] * 1.08, -0.15 - mid_ext * 0.35, zs12[i] - 0.18), Vector3(7.0, 0.0, rzs12[i] * 1.25), sides_style, rear_style)
		13:
			var xs13: Array[float] = [-2.88, -1.44, 0.0, 1.44, 2.88]
			var zs13: Array[float] = [-4.32, -4.68, -4.82, -4.68, -4.32]
			var rzs13: Array[float] = [7.0, 3.5, 0.0, -3.5, -7.0]
			for i in 5:
				_emit_lock(out_quads, head_xf, part, "FlipBobUp_%d" % i, Vector3(1.98, 4.45, 2.05), Vector3(xs13[i], 4.28, zs13[i]), Vector3(2.0, 0.0, rzs13[i]), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "FlipBobOut_%d" % i, Vector3(2.08, 2.75, 2.05), Vector3(xs13[i] * 1.12, 1.12, zs13[i] - 0.58), Vector3(24.0, 0.0, rzs13[i] * 1.6), sides_style, rear_style)
			for sxf: float in [-1.0, 1.0]:
				_emit_lock(out_quads, head_xf, part, "FlipBobWing_%s" % ("R" if sxf < 0.0 else "L"), Vector3(1.88, 2.55, 1.95), Vector3(sxf * 4.45, 1.25, -3.35), Vector3(16.0, sxf * -20.0, sxf * -24.0), sides_style, rear_style)
		14:
			var xs14: Array[float] = [-3.05, -1.52, 0.0, 1.52, 3.05]
			var zs14: Array[float] = [-4.55, -5.05, -5.22, -5.05, -4.55]
			for i in 5:
				var yo := 0.35 if (i % 2 == 0) else -0.25
				_emit_lock(out_quads, head_xf, part, "WoolRearUp_%d" % i, Vector3(2.25, 3.25, 2.38), Vector3(xs14[i], 4.45 + yo, zs14[i]), Vector3(6.0 if (i % 2 == 0) else -4.0, 0.0, (2.0 - float(i)) * 5.0), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "WoolRearLo_%d" % i, Vector3(2.38, 3.15, 2.45), Vector3(xs14[i] * 1.12, 1.42 - yo * 0.6, zs14[i] - 0.32), Vector3(10.0, 0.0, (2.0 - float(i)) * 7.5), sides_style, rear_style)
			for sxf: float in [-1.0, 1.0]:
				_emit_lock(out_quads, head_xf, part, "WoolRearCloud_%s" % ("R" if sxf < 0.0 else "L"), Vector3(2.15, 3.15, 2.25), Vector3(sxf * 4.55, 2.45, -3.45), Vector3(6.0, sxf * -18.0, sxf * -16.0), sides_style, rear_style)
		15:
			var xs15: Array[float] = [-2.55, -0.88, 0.88, 2.55]
			var zs15: Array[float] = [-4.15, -4.46, -4.46, -4.15]
			var rzs15: Array[float] = [4.0, 1.5, -1.5, -4.0]
			for i in 4:
				_emit_lock(out_quads, head_xf, part, "PixieRear_%d" % i, Vector3(1.96, 3.45, 1.66), Vector3(xs15[i], 4.88, zs15[i]), Vector3(-8.0, 0.0, rzs15[i]), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "PixieNape_%d" % i, Vector3(1.88, 2.15, 1.42), Vector3(xs15[i] * 0.96, 2.88, zs15[i] + 0.38), Vector3(-18.0, 0.0, rzs15[i] * 0.8), sides_style, rear_style)
		16:
			var xs16: Array[float] = [-2.75, -0.95, 0.95, 2.75]
			var zs16: Array[float] = [-4.45, -4.85, -4.85, -4.45]
			var rzs16: Array[float] = [14.0, 5.0, -5.0, -14.0]
			var hu16: Array[float] = [2.95, 3.35, 3.10, 2.85]
			var hl16: Array[float] = [2.65, 3.05, 2.95, 2.55]
			var rxu16: Array[float] = [20.0, 28.0, 24.0, 18.0]
			var rxl16: Array[float] = [26.0, 34.0, 30.0, 22.0]
			for i in 4:
				_emit_lock(out_quads, head_xf, part, "SpikeUp_%d" % i, Vector3(1.94, hu16[i], 2.08), Vector3(xs16[i], 4.68, zs16[i] - 0.16), Vector3(rxu16[i], 0.0, rzs16[i]), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "SpikeLo_%d" % i, Vector3(1.74, hl16[i], 1.94), Vector3(xs16[i] * 1.10, 2.15, zs16[i] - 0.44), Vector3(rxl16[i], 0.0, rzs16[i] * 1.35), sides_style, rear_style)
			_emit_lock(out_quads, head_xf, part, "SpikeCrownMid", Vector3(2.15, 2.25, 1.92), Vector3(0.18, 6.28, -4.78), Vector3(32.0, 0.0, -6.0), sides_style, rear_style)
			for sxs: float in [-1.0, 1.0]:
				_emit_lock(out_quads, head_xf, part, "SpikeTuft_%s" % ("R" if sxs < 0.0 else "L"), Vector3(1.72, 2.35, 1.85), Vector3(sxs * 4.42, 3.25, -3.28), Vector3(14.0, sxs * -18.0, sxs * -28.0), sides_style, rear_style)
		17:
			var xs17: Array[float] = [-2.95, -1.48, 0.0, 1.48, 2.95]
			var zs17: Array[float] = [-4.32, -4.68, -4.82, -4.68, -4.32]
			var rzs17: Array[float] = [6.0, 3.0, 0.0, -3.0, -6.0]
			for i in 5:
				_emit_lock(out_quads, head_xf, part, "CrimpedA_%d" % i, Vector3(2.04, 3.45, 2.15), Vector3(xs17[i], 4.35, zs17[i] - 0.12), Vector3(12.0, 0.0, rzs17[i]), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "CrimpedB_%d" % i, Vector3(2.00, 3.35, 2.08), Vector3(xs17[i] * 1.04, 1.38, zs17[i] + 0.48), Vector3(-14.0, 0.0, rzs17[i] * 1.1), sides_style, rear_style)
				_emit_lock(out_quads, head_xf, part, "CrimpedC_%d" % i, Vector3(2.06, 3.35, 2.12), Vector3(xs17[i] * 1.12, -1.52, zs17[i] - 0.36), Vector3(14.0, 0.0, rzs17[i] * 1.25), sides_style, rear_style)


static func _emit_hair_part(out_quads: Array, head_xf: Transform3D, part: String, style: int, sides_style: int, rear_style: int, hide_crown: bool = false) -> void:
	if not P.enabled(part, style):
		return
	if part != "头顶":
		if style == 0:
			_emit_clover_hair(out_quads, head_xf, part, sides_style, rear_style)
		elif part == "前发":
			_emit_bangs_geom(out_quads, head_xf, style, sides_style, rear_style)
		elif part == "侧发":
			_emit_sides_geom(out_quads, head_xf, style, sides_style, rear_style)
		elif part == "后发":
			_emit_rear_geom(out_quads, head_xf, style, sides_style, rear_style)
	elif not hide_crown:
		_emit_hair_box(out_quads, head_xf, Vector3(7.65, 0.42, 7.65), Rect2i(49, 1, 14, 14), Vector3(0.0, 8.18, 0.0))
	var r := P.rect("hair", part)
	r.size.y = 16
	match part:
		"前发":
			_emit_plane(out_quads, "hair", Vector3(0.0, 4.0, 4.004), Vector3.RIGHT * 8.0, Vector3.DOWN * 8.0, Vector3.BACK, r, Color.WHITE, head_xf)
		"侧发":
			for sx: float in [-1.0, 1.0]:
				_emit_plane(out_quads, "hair", Vector3(sx * 4.003, 4.0, 0.0), Vector3.BACK * 8.0, Vector3.DOWN * 8.0, Vector3.RIGHT * sx, r, Color.WHITE, head_xf)
		"后发":
			_emit_plane(out_quads, "hair", Vector3(0.0, 4.0, -4.003), Vector3.LEFT * 8.0, Vector3.DOWN * 8.0, Vector3.FORWARD, r, Color.WHITE, head_xf)
		"头顶":
			_emit_plane(out_quads, "hair", Vector3(0.0, 8.003, 0.0), Vector3.RIGHT * 8.0, Vector3.BACK * 8.0, Vector3.UP, r, Color.WHITE, head_xf)


static func _emit_ahoge(out_quads: Array, head_xf: Transform3D, lock_r: Rect2i, sc: float = 1.0) -> void:
	_emit_hair_box(out_quads, head_xf, Vector3(0.85, 1.85 * sc, 0.62), lock_r, Vector3(0.25, 9.05 + 0.25 * sc, 0.75), Vector3(-12.0, 0.0, -24.0))
	_emit_hair_box(out_quads, head_xf, Vector3(0.75, 1.45 * sc, 0.58), lock_r, Vector3(1.05, 9.75 + 0.45 * sc, 0.92), Vector3(-14.0, 0.0, -64.0))


static func _emit_locks_geom(out_quads: Array, head_xf: Transform3D, id: int, hide_crown: bool = false) -> void:
	if id <= 0:
		return
	var lr := P.rect("hair", "发束")
	match id:
		1:
			if not hide_crown:
				_emit_ahoge(out_quads, head_xf, lr, 0.85)
			for sxt: float in [-1.0, 1.0]:
				_emit_solid(out_quads, head_xf, Vector3(1.25, 1.25, 1.25), "#D66A78", Vector3(sxt * 4.35, 6.85, -0.55))
				_emit_hair_box(out_quads, head_xf, Vector3(1.95, 3.45, 1.95), lr, Vector3(sxt * 5.35, 5.45, -0.65), Vector3(6.0, 0.0, sxt * -28.0))
				_emit_hair_box(out_quads, head_xf, Vector3(2.15, 4.15, 2.05), lr, Vector3(sxt * 6.25, 2.15, -0.85), Vector3(8.0, 0.0, sxt * -14.0))
				_emit_hair_box(out_quads, head_xf, Vector3(1.65, 3.25, 1.65), lr, Vector3(sxt * 6.55, -1.15, -1.05), Vector3(6.0, 0.0, sxt * -6.0))
		2:
			for sxb: float in [-1.0, 1.0]:
				_emit_hair_box(out_quads, head_xf, Vector3(2.85, 2.55, 2.75), lr, Vector3(sxb * 4.15, 8.35, -0.35), Vector3(0.0, 0.0, sxb * -22.0))
				_emit_hair_box(out_quads, head_xf, Vector3(2.15, 2.85, 2.15), lr, Vector3(sxb * 4.35, 8.55, -0.35), Vector3(0.0, 0.0, sxb * -22.0))
				_emit_solid(out_quads, head_xf, Vector3(1.15, 0.85, 1.15), "#B94352", Vector3(sxb * 3.85, 7.35, 0.45))
				_emit_solid(out_quads, head_xf, Vector3(0.55, 2.65, 0.40), "#B94352", Vector3(sxb * 4.55, 5.95, 0.55), Vector3(6.0, 0.0, sxb * -12.0))
				_emit_solid(out_quads, head_xf, Vector3(0.48, 2.15, 0.38), "#D66A78", Vector3(sxb * 4.85, 6.15, -0.25), Vector3(10.0, 0.0, sxb * -18.0))
		3:
			for bi: int in range(5):
				var sgn := 1.0 if (bi % 2 == 0) else -1.0
				var w := 1.55 - float(bi) * 0.08
				_emit_hair_box(out_quads, head_xf, Vector3(w, 1.65, w * 0.92), lr, Vector3(3.35 - float(bi) * 0.24, 3.85 - float(bi) * 1.42, 2.55 + float(bi) * 0.18), Vector3(10.0 * sgn, 10.0, 16.0 * sgn))
			_emit_solid(out_quads, head_xf, Vector3(1.15, 0.85, 1.05), "#7D88D8", Vector3(2.25, -2.65, 3.25))
			_emit_hair_box(out_quads, head_xf, Vector3(1.10, 1.45, 0.95), lr, Vector3(2.20, -3.65, 3.30), Vector3(4.0, 0.0, 6.0))
		4:
			_emit_solid(out_quads, head_xf, Vector3(1.85, 1.25, 1.65), "#D66A78", Vector3(0.0, 8.25, -3.65), Vector3(18.0, 0.0, 0.0))
			_emit_hair_box(out_quads, head_xf, Vector3(2.55, 3.15, 2.25), lr, Vector3(0.0, 8.95, -4.95), Vector3(46.0, 0.0, 0.0))
			_emit_hair_box(out_quads, head_xf, Vector3(2.75, 4.85, 2.15), lr, Vector3(0.0, 5.65, -6.25), Vector3(16.0, 0.0, 0.0))
			_emit_hair_box(out_quads, head_xf, Vector3(2.15, 4.45, 1.75), lr, Vector3(0.0, 1.55, -6.85), Vector3(8.0, 0.0, 0.0))
		5:
			for sxd: float in [-1.0, 1.0]:
				_emit_hair_box(out_quads, head_xf, Vector3(2.25, 1.95, 2.25), lr, Vector3(sxd * 4.65, 4.15, 0.65), Vector3(0.0, 22.0, sxd * -8.0))
				_emit_hair_box(out_quads, head_xf, Vector3(1.95, 1.95, 1.95), lr, Vector3(sxd * 4.90, 2.25, 0.65), Vector3(0.0, -22.0, sxd * -8.0))
				_emit_hair_box(out_quads, head_xf, Vector3(1.55, 1.85, 1.55), lr, Vector3(sxd * 5.05, 0.45, 0.65), Vector3(0.0, 22.0, sxd * -8.0))
				_emit_hair_box(out_quads, head_xf, Vector3(1.15, 1.55, 1.15), lr, Vector3(sxd * 5.10, -1.15, 0.65), Vector3(0.0, -22.0, sxd * -6.0))
		6:
			if not hide_crown:
				_emit_ahoge(out_quads, head_xf, lr, 1.05)
		7:
			if not hide_crown:
				_emit_ahoge(out_quads, head_xf, lr, 1.15)
			for sxb: float in [-1.0, 1.0]:
				_emit_hair_box(out_quads, head_xf, Vector3(2.25, 2.05, 2.15), lr, Vector3(sxb * 4.35, 7.25, -0.55), Vector3(0.0, 0.0, sxb * -18.0))
				_emit_hair_box(out_quads, head_xf, Vector3(1.65, 2.25, 1.65), lr, Vector3(sxb * 4.55, 7.45, -0.55), Vector3(0.0, 0.0, sxb * -18.0))
		8:
			for sxt: float in [-1.0, 1.0]:
				_emit_solid(out_quads, head_xf, Vector3(1.15, 1.15, 1.15), "#7D88D8", Vector3(sxt * 4.15, 1.95, -2.35))
				_emit_hair_box(out_quads, head_xf, Vector3(2.05, 4.15, 1.95), lr, Vector3(sxt * 4.85, 0.15, -2.55), Vector3(10.0, 0.0, sxt * -16.0))
				_emit_hair_box(out_quads, head_xf, Vector3(1.75, 3.65, 1.65), lr, Vector3(sxt * 5.35, -3.25, -2.75), Vector3(8.0, 0.0, sxt * -10.0))
		9:
			_emit_solid(out_quads, head_xf, Vector3(1.35, 1.35, 1.05), "#D8C084", Vector3(0.0, 5.85, -6.15))
			for sx: float in [-1.0, 1.0]:
				_emit_solid(out_quads, head_xf, Vector3(2.55, 1.75, 0.88), "#F0EEF8", Vector3(sx * 1.75, 5.95, -6.25), Vector3(6.0, sx * -14.0, sx * 12.0))
				_emit_solid(out_quads, head_xf, Vector3(1.02, 3.65, 0.65), "#6B74B8", Vector3(sx * 1.02, 3.65, -6.42), Vector3(14.0, 0.0, sx * 14.0))
		10:
			_emit_solid(out_quads, head_xf, Vector3(2.15, 1.15, 0.95), "#C95D6E", Vector3(0.0, 5.95, -5.15))
			_emit_hair_box(out_quads, head_xf, Vector3(2.65, 3.45, 1.75), lr, Vector3(0.0, 4.35, -5.65), Vector3(18.0, 0.0, 0.0))
			_emit_hair_box(out_quads, head_xf, Vector3(2.15, 3.25, 1.45), lr, Vector3(0.0, 1.45, -6.15), Vector3(12.0, 0.0, 0.0))
		11:
			for sx: float in [-1.0, 1.0]:
				for bi: int in range(4):
					var sgn := 1.0 if (bi % 2 == 0) else -1.0
					var w := 1.45 - float(bi) * 0.08
					_emit_hair_box(out_quads, head_xf, Vector3(w, 1.58, w * 0.92), lr, Vector3(sx * (3.45 - float(bi) * 0.18), 3.65 - float(bi) * 1.38, 2.45 + float(bi) * 0.14), Vector3(10.0 * sgn, sx * 10.0, 14.0 * sgn))
				_emit_solid(out_quads, head_xf, Vector3(1.05, 0.78, 0.98), "#D66A78", Vector3(sx * 2.75, -1.55, 2.95))
		12:
			if not hide_crown:
				_emit_hair_box(out_quads, head_xf, Vector3(1.18, 2.45, 1.12), lr, Vector3(-0.35, 9.85, 0.32), Vector3(-8.0, 0.0, 22.0))
				_emit_hair_box(out_quads, head_xf, Vector3(2.05, 1.25, 1.08), lr, Vector3(-1.55, 11.35, 0.40), Vector3(-8.0, 0.0, 14.0))
				_emit_hair_box(out_quads, head_xf, Vector3(1.22, 1.75, 1.04), lr, Vector3(-2.85, 10.75, 0.45), Vector3(-6.0, 0.0, -34.0))
		13:
			if not hide_crown:
				_emit_hair_box(out_quads, head_xf, Vector3(0.86, 1.95, 0.86), lr, Vector3(-0.08, 9.15, 0.25), Vector3(-6.0, 0.0, -16.0))
				_emit_hair_box(out_quads, head_xf, Vector3(1.42, 0.88, 0.84), lr, Vector3(0.76, 10.22, 0.28), Vector3(-6.0, 0.0, -24.0))
				_emit_hair_box(out_quads, head_xf, Vector3(0.88, 1.05, 0.82), lr, Vector3(1.58, 9.95, 0.30), Vector3(-4.0, 0.0, 38.0))
			for sxt: float in [-1.0, 1.0]:
				_emit_hair_box(out_quads, head_xf, Vector3(1.68, 2.85, 1.65), lr, Vector3(sxt * 5.26, 4.92, -0.18), Vector3(4.0, 0.0, sxt * -26.0))
				_emit_hair_box(out_quads, head_xf, Vector3(1.36, 2.72, 1.34), lr, Vector3(sxt * 5.90, 2.58, -0.32), Vector3(5.0, 0.0, sxt * -14.0))
				_emit_hair_box(out_quads, head_xf, Vector3(1.04, 1.58, 1.04), lr, Vector3(sxt * 6.20, 1.05, -0.40), Vector3(4.0, 0.0, sxt * -24.0))
		14:
			if not hide_crown:
				_emit_solid(out_quads, head_xf, Vector3(2.96, 0.72, 2.96), "#D66374", Vector3(0.0, 8.36, -0.52))
				_emit_solid(out_quads, head_xf, Vector3(1.65, 0.76, 0.62), "#F6E6D0", Vector3(0.0, 8.38, -2.02))
				_emit_hair_box(out_quads, head_xf, Vector3(3.82, 2.12, 3.12), lr, Vector3(0.0, 9.62, -0.52))
				_emit_hair_box(out_quads, head_xf, Vector3(3.12, 2.12, 3.82), lr, Vector3(0.0, 9.62, -0.52))
				_emit_hair_box(out_quads, head_xf, Vector3(2.78, 3.02, 2.78), lr, Vector3(0.0, 9.78, -0.52))
		15:
			_emit_hair_box(out_quads, head_xf, Vector3(2.35, 1.65, 1.55), lr, Vector3(0.0, 2.35, -5.18))
			_emit_hair_box(out_quads, head_xf, Vector3(3.56, 2.42, 2.36), lr, Vector3(0.0, 2.25, -6.00))
			_emit_hair_box(out_quads, head_xf, Vector3(2.76, 2.88, 2.24), lr, Vector3(0.0, 2.25, -6.00))
			_emit_hair_box(out_quads, head_xf, Vector3(2.58, 2.18, 2.88), lr, Vector3(0.0, 2.25, -6.16))
			_emit_solid(out_quads, head_xf, Vector3(5.25, 0.62, 0.62), "#B67A48", Vector3(0.0, 2.45, -6.30), Vector3(0.0, 0.0, 18.0))
			_emit_solid(out_quads, head_xf, Vector3(1.12, 1.12, 1.12), "#FFF6E0", Vector3(2.48, 3.26, -6.30))
		16:
			_emit_solid(out_quads, head_xf, Vector3(1.56, 1.28, 1.52), "#D86274", Vector3(4.46, 6.28, -0.45), Vector3(0.0, 0.0, -18.0))
			_emit_solid(out_quads, head_xf, Vector3(0.58, 1.68, 0.44), "#F2A2AE", Vector3(4.68, 5.12, 0.34), Vector3(-12.0, 0.0, -16.0))
			_emit_solid(out_quads, head_xf, Vector3(0.54, 1.48, 0.42), "#D86274", Vector3(4.86, 5.24, -1.24), Vector3(14.0, 0.0, -24.0))
			_emit_hair_box(out_quads, head_xf, Vector3(1.92, 2.65, 1.92), Rect2i(48, 16, 16, 4), Vector3(4.92, 5.58, -0.68), Vector3(6.0, 0.0, -42.0))
			_emit_hair_box(out_quads, head_xf, Vector3(2.15, 3.15, 2.05), Rect2i(48, 17, 16, 3), Vector3(5.68, 3.68, -0.82), Vector3(8.0, 0.0, -18.0))
			_emit_hair_box(out_quads, head_xf, Vector3(2.05, 3.25, 1.92), Rect2i(48, 17, 16, 3), Vector3(6.02, 1.25, -0.96), Vector3(7.0, 0.0, -8.0))
			_emit_hair_box(out_quads, head_xf, Vector3(1.48, 2.55, 1.48), Rect2i(48, 18, 16, 4), Vector3(6.14, -1.05, -1.08), Vector3(5.0, 0.0, -2.0))
		17:
			_emit_solid(out_quads, head_xf, Vector3(2.12, 1.05, 1.32), "#586E9A", Vector3(0.0, 2.26, -5.45))
			for sxb: float in [-1.0, 1.0]:
				_emit_solid(out_quads, head_xf, Vector3(1.32, 0.96, 0.56), "#7894C4", Vector3(sxb * 1.02, 2.30, -5.90), Vector3(8.0, sxb * -16.0, sxb * 16.0))
				_emit_solid(out_quads, head_xf, Vector3(0.60, 1.78, 0.42), "#A4BCE6", Vector3(sxb * 0.72, 1.18, -6.14), Vector3(18.0, 0.0, sxb * 16.0))
			_emit_hair_box(out_quads, head_xf, Vector3(2.38, 2.75, 1.96), Rect2i(48, 16, 16, 4), Vector3(0.0, 1.02, -5.82), Vector3(22.0, 0.0, 0.0))
			_emit_hair_box(out_quads, head_xf, Vector3(2.68, 3.25, 1.92), Rect2i(48, 17, 16, 3), Vector3(0.0, -1.24, -6.42), Vector3(12.0, 0.0, 0.0))
			_emit_hair_box(out_quads, head_xf, Vector3(2.08, 3.15, 2.28), Rect2i(48, 17, 16, 3), Vector3(0.0, -1.24, -6.42), Vector3(12.0, 0.0, 0.0))
			_emit_hair_box(out_quads, head_xf, Vector3(1.76, 2.68, 1.48), Rect2i(48, 18, 16, 4), Vector3(0.0, -3.52, -6.60), Vector3(4.0, 0.0, 0.0))
		18:
			for sxl: float in [-1.0, 1.0]:
				_emit_solid(out_quads, head_xf, Vector3(1.32, 0.92, 1.18), "#E6B866", Vector3(sxl * 4.52, 3.15, -0.58))
				_emit_solid(out_quads, head_xf, Vector3(0.56, 1.38, 0.44), "#F2CE7E", Vector3(sxl * 4.68, 2.42, -1.08), Vector3(14.0, 0.0, sxl * -12.0))
				_emit_hair_box(out_quads, head_xf, Vector3(1.22, 3.38, 1.24), lr, Vector3(sxl * 5.66, 1.46, -0.65), Vector3(4.0, 0.0, sxl * -12.0))
				_emit_hair_box(out_quads, head_xf, Vector3(1.06, 2.95, 1.16), lr, Vector3(sxl * 3.92, 1.52, -0.62), Vector3(4.0, 0.0, sxl * 8.0))
				_emit_hair_box(out_quads, head_xf, Vector3(2.26, 1.14, 1.24), lr, Vector3(sxl * 4.82, -0.26, -0.68), Vector3(4.0, 0.0, sxl * -4.0))
		19:
			if not hide_crown:
				for sxa: float in [-1.0, 1.0]:
					var lift := 0.26 if sxa < 0.0 else 0.0
					var spread := 0.0 if sxa < 0.0 else 0.16
					_emit_hair_box(out_quads, head_xf, Vector3(0.86, 1.96 + lift, 0.82), lr, Vector3(sxa * 0.42, 9.08 + lift * 0.5, 0.48), Vector3(-8.0, 0.0, sxa * (-20.0 if sxa < 0.0 else -26.0)))
					_emit_hair_box(out_quads, head_xf, Vector3(1.38, 0.86, 0.80), lr, Vector3(sxa * (1.36 + spread), 10.18 + lift, 0.52), Vector3(-8.0, 0.0, sxa * (-28.0 if sxa < 0.0 else -36.0)))
					_emit_hair_box(out_quads, head_xf, Vector3(0.86, 1.12, 0.78), lr, Vector3(sxa * (2.02 + spread), 9.80 + lift, 0.54), Vector3(-6.0, 0.0, sxa * 24.0))
		20:
			if not hide_crown:
				_emit_solid(out_quads, head_xf, Vector3(1.66, 0.78, 1.66), "#F08090", Vector3(0.0, 8.46, 0.62))
				_emit_solid(out_quads, head_xf, Vector3(1.76, 0.32, 1.76), "#FFF4DF", Vector3(0.0, 8.46, 0.62))
				_emit_hair_box(out_quads, head_xf, Vector3(1.38, 2.32, 1.34), lr, Vector3(0.0, 9.86, 0.62), Vector3(-6.0, 0.0, 0.0))
				for sxs: float in [-1.0, 1.0]:
					_emit_hair_box(out_quads, head_xf, Vector3(1.24, 1.92, 1.14), lr, Vector3(sxs * 1.02, 10.02, 0.66), Vector3(-8.0, 0.0, sxs * -38.0))


static func _emit_accessories_geom(out_quads: Array, joints: Dictionary, pin: int, clip_id: String, clip_dye: String, glasses_id: String = "glasses_round") -> void:
	if pin >= 2:
		var g_xf: Transform3D = joints["glasses"] as Transform3D
		var gl_id := glasses_id if not glasses_id.is_empty() else "glasses_round"
		match gl_id:
			"glasses_sunglasses":
				_emit_solid(out_quads, g_xf, Vector3(1.55, 0.50, 0.42), "#2C2634", Vector3(0.0, 0.44, 0.04))
				for sxg: float in [-2.12, 2.12]:
					_emit_solid(out_quads, g_xf, Vector3(2.85, 2.25, 0.44), "#2C2634", Vector3(sxg, 0.04, 0.02))
					_emit_solid(out_quads, g_xf, Vector3(2.25, 1.58, 0.48), "#3A3E5E", Vector3(sxg, 0.02, 0.06))
					_emit_solid(out_quads, g_xf, Vector3(0.95, 0.34, 0.52), "#8CA8D4", Vector3(sxg - 0.38, 0.38, 0.08), Vector3(0.0, 0.0, 26.0))
					_emit_solid(out_quads, g_xf, Vector3(0.36, 0.44, 2.25), "#2C2634", Vector3(sxg + (1.32 if sxg > 0.0 else -1.32), 0.58, -1.04))
			"glasses_half_rim":
				_emit_solid(out_quads, g_xf, Vector3(1.48, 0.36, 0.36), "#D8B464", Vector3(0.0, 0.48, 0.04))
				for sxg: float in [-2.08, 2.08]:
					_emit_solid(out_quads, g_xf, Vector3(2.68, 0.62, 0.44), "#6E3E2C", Vector3(sxg, 1.02, 0.04))
					_emit_solid(out_quads, g_xf, Vector3(0.40, 0.82, 0.38), "#D8B464", Vector3(sxg + (1.18 if sxg > 0.0 else -1.18), 0.54, 0.02))
					_emit_solid(out_quads, g_xf, Vector3(0.32, 0.34, 2.15), "#6E3E2C", Vector3(sxg + (1.26 if sxg > 0.0 else -1.26), 0.88, -0.98))
			"glasses_monocle":
				_emit_solid(out_quads, g_xf, Vector3(2.38, 0.36, 0.38), "#E4BE62", Vector3(2.08, 0.96, 0.04))
				_emit_solid(out_quads, g_xf, Vector3(2.38, 0.36, 0.38), "#E4BE62", Vector3(2.08, -0.96, 0.04))
				_emit_solid(out_quads, g_xf, Vector3(0.36, 1.98, 0.38), "#E4BE62", Vector3(1.04, 0.0, 0.04))
				_emit_solid(out_quads, g_xf, Vector3(0.36, 1.98, 0.38), "#E4BE62", Vector3(3.12, 0.0, 0.04))
				_emit_solid(out_quads, g_xf, Vector3(0.34, 1.15, 0.32), "#CFA248", Vector3(3.38, -0.82, -0.02), Vector3(0.0, 0.0, -14.0))
				_emit_solid(out_quads, g_xf, Vector3(0.34, 1.25, 0.32), "#E4BE62", Vector3(3.62, -1.96, -0.10), Vector3(0.0, 0.0, -6.0))
			_:
				_emit_solid(out_quads, g_xf, Vector3(1.35, 0.35, 0.32), "#413647", Vector3(0.0, 0.25, 0.0))
				for sxg: float in [-2.05, 2.05]:
					_emit_solid(out_quads, g_xf, Vector3(2.35, 0.34, 0.34), "#413647", Vector3(sxg, 0.95, 0.0))
					_emit_solid(out_quads, g_xf, Vector3(2.35, 0.34, 0.34), "#413647", Vector3(sxg, -0.95, 0.0))
					_emit_solid(out_quads, g_xf, Vector3(0.30, 0.32, 2.05), "#413647", Vector3(sxg + (1.16 if sxg > 0.0 else -1.16), 0.72, -0.95))
	if (pin % 2) != 1 or clip_id.is_empty() or clip_id == "none":
		return
	var c_xf: Transform3D = joints["clip"] as Transform3D
	var has_dye := clip_dye.length() == 6 and clip_dye.is_valid_hex_number(false)
	var dc := Color(clip_dye) if has_dye else Color.WHITE
	match clip_id:
		"pin_daisy":
			var pet_h := "#" + dc.lightened(0.18).to_html(false) if has_dye else "#FAF6EC"
			var bud_h := "#" + dc.darkened(0.18).to_html(false) if has_dye else "#F4C244"
			_emit_solid(out_quads, c_xf, Vector3(2.45, 0.92, 0.44), pet_h, Vector3.ZERO)
			_emit_solid(out_quads, c_xf, Vector3(0.92, 2.45, 0.44), pet_h, Vector3.ZERO)
			_emit_solid(out_quads, c_xf, Vector3(0.95, 0.95, 0.62), bud_h, Vector3(0.0, 0.0, 0.14))
		"pin_bow":
			var bow_h := "#" + dc.to_html(false) if has_dye else "#E26D84"
			var bow_d := "#" + dc.darkened(0.22).to_html(false) if has_dye else "#B84962"
			_emit_solid(out_quads, c_xf, Vector3(1.38, 1.25, 0.50), bow_h, Vector3(-0.98, 0.15, 0.0), Vector3(0.0, 0.0, 14.0))
			_emit_solid(out_quads, c_xf, Vector3(1.38, 1.25, 0.50), bow_h, Vector3(0.98, 0.15, 0.0), Vector3(0.0, 0.0, -14.0))
			_emit_solid(out_quads, c_xf, Vector3(0.85, 0.85, 0.65), bow_d, Vector3(0.0, 0.10, 0.12))
			_emit_solid(out_quads, c_xf, Vector3(0.55, 1.20, 0.38), bow_d, Vector3(-0.45, -0.78, -0.04), Vector3(0.0, 0.0, -16.0))
			_emit_solid(out_quads, c_xf, Vector3(0.55, 1.20, 0.38), bow_d, Vector3(0.45, -0.78, -0.04), Vector3(0.0, 0.0, 16.0))
		"pin_leaf":
			var lf_a := "#" + dc.to_html(false) if has_dye else "#67BF58"
			var lf_b := "#" + dc.lightened(0.20).to_html(false) if has_dye else "#9CE072"
			_emit_solid(out_quads, c_xf, Vector3(2.35, 0.95, 0.48), lf_a, Vector3(0.15, 0.15, 0.0), Vector3(0.0, 0.0, -24.0))
			_emit_solid(out_quads, c_xf, Vector3(1.25, 0.72, 0.50), lf_b, Vector3(-0.65, -0.35, 0.08), Vector3(0.0, 0.0, 26.0))
		"pin_star":
			var st_a := "#" + dc.to_html(false) if has_dye else "#FAD45E"
			var st_b := "#" + dc.lightened(0.24).to_html(false) if has_dye else "#FFF1A8"
			_emit_solid(out_quads, c_xf, Vector3(1.68, 1.68, 0.48), st_a, Vector3.ZERO)
			_emit_solid(out_quads, c_xf, Vector3(1.68, 1.68, 0.50), st_a, Vector3.ZERO, Vector3(0.0, 0.0, 45.0))
			_emit_solid(out_quads, c_xf, Vector3(0.88, 0.88, 0.64), st_b, Vector3(0.0, 0.0, 0.12))
		_:
			var cl_hi := "#" + dc.lightened(0.10).to_html(false) if has_dye else "#62D648"
			var cl_dk := "#" + dc.darkened(0.18).to_html(false) if has_dye else "#46A339"
			_emit_solid(out_quads, c_xf, Vector3(1.02, 1.02, 0.48), cl_hi, Vector3(-0.58, 0.58, 0.0))
			_emit_solid(out_quads, c_xf, Vector3(1.02, 1.02, 0.48), cl_dk, Vector3(0.58, 0.58, 0.0))
			_emit_solid(out_quads, c_xf, Vector3(1.02, 1.02, 0.48), cl_dk, Vector3(-0.58, -0.58, 0.0))
			_emit_solid(out_quads, c_xf, Vector3(1.02, 1.02, 0.48), cl_hi, Vector3(0.58, -0.58, 0.0))


static func _emit_body_parts(out_quads: Array, joints: Dictionary, metrics: Dictionary, visible_skin_parts: Array[String]) -> void:
	var leg_h: float = float(metrics["leg_h"])
	var torso_h: float = float(metrics["torso_h"])
	var uh: float = float(metrics["upper_arm_h"])
	var lh: float = float(metrics["lower_arm_h"])
	for part_name in visible_skin_parts:
		var xf: Transform3D = joints.get(part_name, Transform3D.IDENTITY) as Transform3D
		match part_name:
			"头部":
				_emit_box(out_quads, "skin", Vector3(0.0, 4.0, 0.0), Vector3(8.0, 8.0, 8.0), "头部", Color.WHITE, Rect2i(), xf)
			"躯干":
				_emit_box(out_quads, "skin", Vector3(0.0, (torso_h - 0.04) * 0.5, 0.0), Vector3(4.85, torso_h - 0.04, 2.95), "躯干", Color.WHITE, Rect2i(), xf)
			"右臂", "左臂":
				_emit_box(out_quads, "skin", Vector3(0.0, -uh * 0.48, 0.0), Vector3(1.86, uh, 1.86), part_name, Color.WHITE, Rect2i(), xf)
			"右手", "左手":
				_emit_box(out_quads, "skin", Vector3(0.0, -lh * 0.49, 0.0), Vector3(1.95, lh, 1.95), part_name, Color.WHITE, Rect2i(), xf)
			"右腿", "左腿":
				_emit_box(out_quads, "skin", Vector3(0.0, -(leg_h - 0.02) * 0.5, 0.0), Vector3(2.09, leg_h - 0.02, 2.15), part_name, Color.WHITE, Rect2i(), xf)


static func _build_partial_mannequin_skin(parts: Array[String], skin_col: Color, bottom_waist_only: bool = false, with_face: bool = false) -> Image:
	var img := P.blank("skin")
	for part_name: String in parts:
		if not (P.BODY as Dictionary).has(part_name):
			continue
		if bottom_waist_only and part_name == "躯干":
			for s in range(4):
				var tr := P.rect("skin", "躯干", s)
				if tr.size.y >= 3:
					img.fill_rect(Rect2i(tr.position.x, tr.end.y - 3, tr.size.x, 3), skin_col)
		else:
			for s in range(6):
				img.fill_rect(P.rect("skin", part_name, s), skin_col)
	if with_face and _cached_neutral_face != null:
		var face_r := P.rect("face", "睁眼")
		img.blend_rect(_cached_neutral_face, face_r, P.rect("skin", "头部").position)
	return img


# =============================================================================
# Fast Raw-PackedByteArray Software Rasterizer & Chromatic Outline
# =============================================================================
static func _pack_sheet_bytes(sheets: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for k in sheets.keys():
		var im := sheets[k] as Image
		if im == null or im.is_empty():
			continue
		if im.get_format() != Image.FORMAT_RGBA8:
			im.convert(Image.FORMAT_RGBA8)
		out[k] = {"w": im.get_width(), "h": im.get_height(), "bytes": im.get_data()}
	return out


static func _rect_has_opaque_bytes(sh: Dictionary, r: Rect2i) -> bool:
	if sh.is_empty() or not r.has_area():
		return false
	var w := int(sh["w"])
	var h := int(sh["h"])
	var bytes: PackedByteArray = sh["bytes"] as PackedByteArray
	var x0 := clampi(r.position.x, 0, w - 1)
	var y0 := clampi(r.position.y, 0, h - 1)
	var x1 := clampi(r.end.x, x0 + 1, w)
	var y1 := clampi(r.end.y, y0 + 1, h)
	for y in range(y0, y1):
		var row_o := y * w * 4
		for x in range(x0, x1):
			if bytes[row_o + x * 4 + 3] >= 128:
				return true
	return false


static func _raster_tri_bytes(
	buf: PackedByteArray, w: int, h: int, zbuf: PackedFloat32Array,
	sh: Dictionary, r: Rect2i,
	a: Vector3, b: Vector3, c: Vector3,
	ua: Vector2, ub: Vector2, uc: Vector2, mult: Color
) -> void:
	var min_x := clampi(int(floorf(minf(a.x, minf(b.x, c.x)))), 0, w - 1)
	var max_x := clampi(int(ceilf(maxf(a.x, maxf(b.x, c.x)))), 0, w - 1)
	var min_y := clampi(int(floorf(minf(a.y, minf(b.y, c.y)))), 0, h - 1)
	var max_y := clampi(int(ceilf(maxf(a.y, maxf(b.y, c.y)))), 0, h - 1)
	var denom := (b.y - c.y) * (a.x - c.x) + (c.x - b.x) * (a.y - c.y)
	if absf(denom) < 1e-5:
		return
	var inv_d := 1.0 / denom
	var has_tex := not sh.is_empty()
	var tex_w := int(sh.get("w", 0)) if has_tex else 0
	var tex_h := int(sh.get("h", 0)) if has_tex else 0
	var tex_bytes: PackedByteArray = (sh["bytes"] as PackedByteArray) if has_tex else PackedByteArray()
	var srgb_lut := _srgb_to_lin
	var lin_lut := _lin_to_srgb8
	var mr := mult.r
	var mg := mult.g
	var mb := mult.b

	var solid_r8 := maxi(14, int(lin_lut[clampi(int(mr * 1024.0 + 0.5), 0, 1024)]))
	var solid_g8 := maxi(11, int(lin_lut[clampi(int(mg * 1024.0 + 0.5), 0, 1024)]))
	var solid_b8 := maxi(11, int(lin_lut[clampi(int(mb * 1024.0 + 0.5), 0, 1024)]))

	var dy_bc := (b.y - c.y) * inv_d
	var dx_cb := (c.x - b.x) * inv_d
	var dy_ca := (c.y - a.y) * inv_d
	var dx_ac := (a.x - c.x) * inv_d
	var rx0 := r.position.x
	var ry0 := r.position.y
	var rsx := float(r.size.x)
	var rsy := float(r.size.y)

	for py in range(min_y, max_y + 1):
		var fy := float(py) + 0.5 - c.y
		var row_idx := py * w
		var l1_y := dx_cb * fy
		var l2_y := dx_ac * fy
		for px in range(min_x, max_x + 1):
			var fx := float(px) + 0.5 - c.x
			var l1 := dy_bc * fx + l1_y
			var l2 := dy_ca * fx + l2_y
			var l3 := 1.0 - l1 - l2
			if l1 < -0.022 or l2 < -0.022 or l3 < -0.022:
				continue
			var z := l1 * a.z + l2 * b.z + l3 * c.z
			var idx := row_idx + px
			if z <= zbuf[idx]:
				continue
			var o := idx * 4
			if has_tex:
				var u := clampf(l1 * ua.x + l2 * ub.x + l3 * uc.x, 0.0, 0.999)
				var v := clampf(l1 * ua.y + l2 * ub.y + l3 * uc.y, 0.0, 0.999)
				var tx := clampi(rx0 + int(u * rsx), 0, tex_w - 1)
				var ty := clampi(ry0 + int(v * rsy), 0, tex_h - 1)
				var to := (ty * tex_w + tx) * 4
				if tex_bytes[to + 3] < 128:
					continue
				var lr := srgb_lut[tex_bytes[to]] * mr
				var lg := srgb_lut[tex_bytes[to + 1]] * mg
				var lb := srgb_lut[tex_bytes[to + 2]] * mb
				buf[o] = maxi(14, int(lin_lut[clampi(int(lr * 1024.0 + 0.5), 0, 1024)]))
				buf[o + 1] = maxi(11, int(lin_lut[clampi(int(lg * 1024.0 + 0.5), 0, 1024)]))
				buf[o + 2] = maxi(11, int(lin_lut[clampi(int(lb * 1024.0 + 0.5), 0, 1024)]))
				buf[o + 3] = 255
			else:
				buf[o] = solid_r8
				buf[o + 1] = solid_g8
				buf[o + 2] = solid_b8
				buf[o + 3] = 255
			zbuf[idx] = z


static func _apply_chromatic_outline_bytes(buf: PackedByteArray, w: int, h: int) -> void:
	var src := buf.duplicate()
	# Match Color(hit).darkened(0.56).lerp(Color("3b2732"), 0.58) directly in 8-bit integer math!
	# Color("3b2732") = (59, 39, 50); dark_factor = 0.44 * 0.42 = 0.1848; ink_bias = 0.58 * (59, 39, 50)
	for y in range(h):
		var row_o := y * w * 4
		for x in range(w):
			var o := row_o + x * 4
			if src[o + 3] >= 128:
				continue
			var no := -1
			if x > 0 and src[o - 1] >= 128:
				no = o - 4
			elif x + 1 < w and src[o + 7] >= 128:
				no = o + 4
			elif y > 0 and src[o - w * 4 + 3] >= 128:
				no = o - w * 4
			elif y + 1 < h and src[o + w * 4 + 3] >= 128:
				no = o + w * 4
			if no >= 0:
				buf[o] = maxi(14, clampi(int(roundf(float(src[no]) * 0.1848 + 34.22)), 14, 255))
				buf[o + 1] = maxi(11, clampi(int(roundf(float(src[no + 1]) * 0.1848 + 22.62)), 11, 255))
				buf[o + 2] = maxi(11, clampi(int(roundf(float(src[no + 2]) * 0.1848 + 29.00)), 11, 255))
				buf[o + 3] = 255


static func _crop_square_tex_from_bytes(buf: PackedByteArray, w: int, h: int, pad_px: int = 2, min_side: int = 42) -> ImageTexture:
	var min_x := w
	var min_y := h
	var max_x := -1
	var max_y := -1
	for y in range(h):
		var row_o := y * w * 4
		for x in range(w):
			if buf[row_o + x * 4 + 3] > 0:
				if x < min_x: min_x = x
				if x > max_x: max_x = x
				if y < min_y: min_y = y
				if y > max_y: max_y = y
	if max_x < min_x or max_y < min_y:
		return null
	var uw := max_x - min_x + 1
	var uh := max_y - min_y + 1
	var side := maxi(min_side, maxi(uw, uh) + pad_px * 2)
	var out_buf := PackedByteArray()
	out_buf.resize(side * side * 4)
	out_buf.fill(0)
	var ox := (side - uw) / 2
	var oy := (side - uh) / 2
	for y in range(uh):
		var src_row := ((min_y + y) * w + min_x) * 4
		var dst_row := ((oy + y) * side + ox) * 4
		for i in range(uw * 4):
			out_buf[dst_row + i] = buf[src_row + i]
	var out_img := Image.create_from_data(side, side, false, Image.FORMAT_RGBA8, out_buf)
	return ImageTexture.create_from_image(out_img)


static func _project_pt(p_rig: Vector3, model_rot: Basis, cam_rot: Basis, y_comp: float) -> Vector3:
	var pw := model_rot * p_rig
	pw.y *= y_comp
	return cam_rot * pw


static func _apply_overhang_ao_bytes(buf: PackedByteArray, zbuf: PackedFloat32Array, w: int, h: int, ss: int, lx_sgn: float) -> void:
	## Subtle screen-space depth-step contact shadow on the supersampled buffer:
	## bangs overhanging the forehead, hat brims over hair, and front cheek locks over rear/side hair
	## cast a clean, warm micro-shadow so overlapping voxel planes read with unmistakable 3D depth.
	var dx_l := int(roundf(lx_sgn * float(maxi(1, ss / 2))))
	var dy_up := maxi(1, int(roundf(float(ss) * 0.75)))
	var dy_up2 := maxi(1, int(roundf(float(ss) * 0.5)))
	var dx_side := int(roundf(lx_sgn * float(maxi(1, int(roundf(float(ss) * 0.65))))))
	var z_thresh_v := 0.036
	var z_thresh_h := 0.045
	for y in range(h):
		var row_i := y * w
		for x in range(w):
			var idx := row_i + x
			var o := idx * 4
			if buf[o + 3] < 128:
				continue
			var zc := zbuf[idx]
			var occ_hits := 0
			# 1. Overhead / light-side overhang (hat brim -> bangs, bangs -> forehead)
			var nx1 := x + dx_l
			var ny1 := y - dy_up
			if nx1 >= 0 and nx1 < w and ny1 >= 0 and ny1 < h:
				var ni1 := ny1 * w + nx1
				if buf[ni1 * 4 + 3] >= 128 and (zbuf[ni1] - zc) > z_thresh_v:
					occ_hits += 1
			var ny2 := y - dy_up2
			if ny2 >= 0 and ny2 < h:
				var ni2 := ny2 * w + x
				if buf[ni2 * 4 + 3] >= 128 and (zbuf[ni2] - zc) > z_thresh_v:
					occ_hits += 1
			# 2. Lateral depth step (front cheek lock -> recessed side/back hair)
			var nx3 := x + dx_side
			if nx3 >= 0 and nx3 < w:
				var ni3 := row_i + nx3
				if buf[ni3 * 4 + 3] >= 128 and (zbuf[ni3] - zc) > z_thresh_h:
					occ_hits += 1
			if occ_hits > 0:
				var f_r := 0.80 if occ_hits >= 2 else 0.88
				var f_g := 0.77 if occ_hits >= 2 else 0.86
				var f_b := 0.84 if occ_hits >= 2 else 0.91
				buf[o] = maxi(14, int(roundf(float(buf[o]) * f_r)))
				buf[o + 1] = maxi(11, int(roundf(float(buf[o + 1]) * f_g)))
				buf[o + 2] = maxi(11, int(roundf(float(buf[o + 2]) * f_b)))


static func _downsample_medoid_bytes(hi_buf: PackedByteArray, hi_w: int, hi_h: int, dst_w: int, dst_h: int, ss: int) -> PackedByteArray:
	## Coverage-thresholded integer RGB medoid downsampling (ss x ss -> 1 px):
	## preserves crisp quantized pixel-art colors with ZERO bilinear muddiness and ZERO dropped 1px slivers.
	var out := PackedByteArray()
	out.resize(dst_w * dst_h * 4)
	out.fill(0)
	var min_cov := 7 if ss >= 4 else (4 if ss == 3 else 2)
	var sample_os := PackedInt32Array()
	sample_os.resize(ss * ss)
	for dy in range(dst_h):
		var sy0 := dy * ss
		var dst_row := dy * dst_w
		for dx in range(dst_w):
			var sx0 := dx * ss
			var occ := 0
			var sr := 0
			var sg := 0
			var sb := 0
			for ky in range(ss):
				var srow := (sy0 + ky) * hi_w
				for kx in range(ss):
					var so := (srow + sx0 + kx) * 4
					if hi_buf[so + 3] >= 128:
						sample_os[occ] = so
						occ += 1
						sr += hi_buf[so]
						sg += hi_buf[so + 1]
						sb += hi_buf[so + 2]
			if occ < min_cov:
				continue
			var best_o := sample_os[0]
			if occ >= 3:
				var mr := sr / occ
				var mg := sg / occ
				var mb := sb / occ
				var best_d := 2147483647
				for k in range(occ):
					var so := sample_os[k]
					var dr := hi_buf[so] - mr
					var dg := hi_buf[so + 1] - mg
					var db := hi_buf[so + 2] - mb
					var d2 := dr * dr + dg * dg + db * db
					if d2 < best_d:
						best_d = d2
						best_o = so
						if best_d == 0:
							break
			var doff := (dst_row + dx) * 4
			out[doff] = hi_buf[best_o]
			out[doff + 1] = hi_buf[best_o + 1]
			out[doff + 2] = hi_buf[best_o + 2]
			out[doff + 3] = 255
	return out


static func _despeckle_orphans_bytes(buf: PackedByteArray, w: int, h: int) -> void:
	## Clear isolated 1px orphan specks (0 cardinal neighbors and <=1 diagonal neighbor) before outlining.
	var src := buf.duplicate()
	for y in range(1, h - 1):
		var row_i := y * w
		for x in range(1, w - 1):
			var idx := row_i + x
			var o := idx * 4
			if src[o + 3] < 128:
				continue
			if src[(idx - 1) * 4 + 3] < 128 and src[(idx + 1) * 4 + 3] < 128 and src[(idx - w) * 4 + 3] < 128 and src[(idx + w) * 4 + 3] < 128:
				var nd := (
					(1 if src[(idx - w - 1) * 4 + 3] >= 128 else 0)
					+ (1 if src[(idx - w + 1) * 4 + 3] >= 128 else 0)
					+ (1 if src[(idx + w - 1) * 4 + 3] >= 128 else 0)
					+ (1 if src[(idx + w + 1) * 4 + 3] >= 128 else 0)
				)
				if nd <= 1:
					buf[o + 3] = 0


static func _compute_directional_shade_lin(n_world: Vector3, light_n: Vector3, depth_behind_m: float) -> Color:
	## Crisp 3D directional cel shading with unmistakable Front vs. Top vs. Side vs. Underside separation
	## across ALL hair colors (orange, purple, blue, white, black) + gentle depth-recession shading for back hair.
	var d := n_world.dot(light_n)
	var shade_srgb: Color
	if n_world.y > 0.68 and d > 0.12:
		# Sunlit top plane (crown / hat top)
		shade_srgb = Color(1.03, 1.02, 0.99)
	elif d >= 0.36:
		# Front lit plane (clean, vibrant, flattering for skin/eyes/bangs)
		shade_srgb = Color(0.99, 0.98, 0.97)
	elif d >= -0.06:
		# Mid oblique plane (bevels, angled ear sides, softly turned hair locks)
		shade_srgb = Color(0.82, 0.80, 0.86)
	elif d >= -0.52 and n_world.y >= -0.45:
		# Shaded side plane (clear ~36% value drop, balanced warm-plum shadow so purple/blue hair reads 3D too!)
		shade_srgb = Color(0.64, 0.61, 0.71)
	else:
		# Deep underside / overhang shadow (never near pure black)
		shade_srgb = Color(0.51, 0.48, 0.58)
	# Gentle depth-recession falloff pushes rear/side-recessed hair cleanly behind the front face & bangs
	if depth_behind_m > 0.22:
		var rec_t := clampf((depth_behind_m - 0.22) / 0.85, 0.0, 1.0)
		var rec_srgb := Color(1.0, 1.0, 1.0).lerp(Color(0.84, 0.82, 0.89), rec_t)
		shade_srgb = Color(shade_srgb.r * rec_srgb.r, shade_srgb.g * rec_srgb.g, shade_srgb.b * rec_srgb.b, 1.0)
	return shade_srgb.srgb_to_linear()


static func _render_cpu_quads_thumb(
	raw_quads: Array, sheets: Dictionary, yaw_deg: float, pitch_deg: float,
	canvas_side: int = 58, supersample: int = 2, exact_side: int = 0
) -> ImageTexture:
	_ensure_luts()
	var packed_sheets := _pack_sheet_bytes(sheets)
	var model_rot := Basis(Vector3.UP, deg_to_rad(yaw_deg))
	var cam_rot := Basis(Vector3.RIGHT, -deg_to_rad(pitch_deg))
	var y_comp := 1.0 / maxf(cos(deg_to_rad(absf(pitch_deg))), 0.72)
	var lx_sgn := 1.0 if yaw_deg >= 0.0 else -1.0
	var light_n := Vector3(LIGHT_DIR.x * lx_sgn, LIGHT_DIR.y, LIGHT_DIR.z).normalized()

	var pre_quads: Array = []
	var min_x := INF
	var max_x := -INF
	var min_y := INF
	var max_y := -INF
	var max_z := -INF
	for q_v in raw_quads:
		var q: Array = q_v
		var n_world := (model_rot * (q[5] as Vector3)).normalized()
		var n_cam := cam_rot * n_world
		if n_cam.z <= 0.02:
			continue
		var layer := String(q[0])
		var r: Rect2i = q[1] as Rect2i
		var sh: Dictionary = {} if layer.is_empty() else (packed_sheets.get(layer, {}) as Dictionary)
		if not layer.is_empty() and (sh.is_empty() or not _rect_has_opaque_bytes(sh, r)):
			continue
		var p_l: Vector3 = q[2] as Vector3
		var h_l: Vector3 = q[3] as Vector3
		var v_l: Vector3 = q[4] as Vector3
		var q0 := _project_pt(p_l, model_rot, cam_rot, y_comp)
		var q1 := _project_pt(p_l + h_l, model_rot, cam_rot, y_comp)
		var q2 := _project_pt(p_l + v_l, model_rot, cam_rot, y_comp)
		var q3 := _project_pt(p_l + h_l + v_l, model_rot, cam_rot, y_comp)
		min_x = minf(min_x, minf(minf(q0.x, q1.x), minf(q2.x, q3.x)))
		max_x = maxf(max_x, maxf(maxf(q0.x, q1.x), maxf(q2.x, q3.x)))
		min_y = minf(min_y, minf(minf(q0.y, q1.y), minf(q2.y, q3.y)))
		max_y = maxf(max_y, maxf(maxf(q0.y, q1.y), maxf(q2.y, q3.y)))
		var qz_max := maxf(maxf(q0.z, q1.z), maxf(q2.z, q3.z))
		if qz_max > max_z:
			max_z = qz_max
		pre_quads.append([sh, r, q0, q1, q2, q3, n_world, q[6] as Color])

	if pre_quads.is_empty() or not is_finite(min_x):
		return null

	var quads: Array = []
	for pq_v in pre_quads:
		var pq: Array = pq_v
		var q0: Vector3 = pq[2] as Vector3
		var q1: Vector3 = pq[3] as Vector3
		var q2: Vector3 = pq[4] as Vector3
		var q3: Vector3 = pq[5] as Vector3
		var qz_avg := (q0.z + q1.z + q2.z + q3.z) * 0.25
		var shade_lin := _compute_directional_shade_lin(pq[6] as Vector3, light_n, maxf(0.0, max_z - qz_avg))
		var tint_lin := (pq[7] as Color).srgb_to_linear()
		var mult := Color(tint_lin.r * shade_lin.r, tint_lin.g * shade_lin.g, tint_lin.b * shade_lin.b, 1.0)
		quads.append([pq[0], pq[1], q0, q1, q2, q3, mult])

	var ss := clampi(supersample, 1, 4)
	var span_x := maxf(0.05, max_x - min_x)
	var span_y := maxf(0.05, max_y - min_y)
	var cx := (min_x + max_x) * 0.5
	var cy := (min_y + max_y) * 0.5

	if exact_side > 0:
		# Exact 1:1 logical-uipx output (zero fractional nearest-neighbor downscaling!):
		# outer 1px transparent ring + 1px unbroken chromatic outline + centered inner silhouette.
		var out_side := maxi(16, exact_side)
		var inner_side := maxi(12, out_side - 4)
		var hi_side := inner_side * ss
		var hi_avail := maxf(4.0, float(hi_side) - 1.0)
		var hi_scale_px := minf(hi_avail / span_x, hi_avail / span_y)
		var half_hi := float(hi_side) * 0.5

		var hi_buf := PackedByteArray()
		hi_buf.resize(hi_side * hi_side * 4)
		hi_buf.fill(0)
		var hi_zbuf := PackedFloat32Array()
		hi_zbuf.resize(hi_side * hi_side)
		hi_zbuf.fill(-1e9)

		for qd_v in quads:
			var qd: Array = qd_v
			var sh: Dictionary = qd[0] as Dictionary
			var r: Rect2i = qd[1] as Rect2i
			var q0: Vector3 = qd[2] as Vector3
			var q1: Vector3 = qd[3] as Vector3
			var q2: Vector3 = qd[4] as Vector3
			var q3: Vector3 = qd[5] as Vector3
			var mult: Color = qd[6] as Color
			var s0 := Vector3(half_hi + (q0.x - cx) * hi_scale_px, half_hi - (q0.y - cy) * hi_scale_px, q0.z)
			var s1 := Vector3(half_hi + (q1.x - cx) * hi_scale_px, half_hi - (q1.y - cy) * hi_scale_px, q1.z)
			var s2 := Vector3(half_hi + (q2.x - cx) * hi_scale_px, half_hi - (q2.y - cy) * hi_scale_px, q2.z)
			var s3 := Vector3(half_hi + (q3.x - cx) * hi_scale_px, half_hi - (q3.y - cy) * hi_scale_px, q3.z)
			_raster_tri_bytes(hi_buf, hi_side, hi_side, hi_zbuf, sh, r, s0, s1, s3, Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(1.0, 1.0), mult)
			_raster_tri_bytes(hi_buf, hi_side, hi_side, hi_zbuf, sh, r, s0, s3, s2, Vector2(0.0, 0.0), Vector2(1.0, 1.0), Vector2(0.0, 1.0), mult)

		_apply_overhang_ao_bytes(hi_buf, hi_zbuf, hi_side, hi_side, ss, lx_sgn)
		var inner_buf := _downsample_medoid_bytes(hi_buf, hi_side, hi_side, inner_side, inner_side, ss) if ss > 1 else hi_buf

		# Re-center the downsampled opaque bounding box cleanly inside [2, out_side - 2]
		var bx0 := inner_side
		var by0 := inner_side
		var bx1 := -1
		var by1 := -1
		for y in range(inner_side):
			var ro := y * inner_side * 4
			for x in range(inner_side):
				if inner_buf[ro + x * 4 + 3] >= 128:
					if x < bx0: bx0 = x
					if x > bx1: bx1 = x
					if y < by0: by0 = y
					if y > by1: by1 = y
		if bx1 < bx0 or by1 < by0:
			return null
		var uw := bx1 - bx0 + 1
		var uh := by1 - by0 + 1
		var out_buf := PackedByteArray()
		out_buf.resize(out_side * out_side * 4)
		out_buf.fill(0)
		var ox := 2 + (inner_side - uw) / 2
		var oy := 2 + (inner_side - uh) / 2
		for y in range(uh):
			var sr := ((by0 + y) * inner_side + bx0) * 4
			var dr := ((oy + y) * out_side + ox) * 4
			for i in range(uw * 4):
				out_buf[dr + i] = inner_buf[sr + i]
		_despeckle_orphans_bytes(out_buf, out_side, out_side)
		_apply_chromatic_outline_bytes(out_buf, out_side, out_side)
		var exact_img := Image.create_from_data(out_side, out_side, false, Image.FORMAT_RGBA8, out_buf)
		return ImageTexture.create_from_image(exact_img)

	# Standard auto-cropped square thumbnail (Character Studio / Wardrobe / Passport headless)
	var pad := 4.0
	var avail := float(canvas_side) - pad * 2.0
	var hi_c := canvas_side * ss
	var scale_px := minf(avail / span_x, avail / span_y) * float(ss)
	var half_c := float(hi_c) * 0.5

	var hi_buf2 := PackedByteArray()
	hi_buf2.resize(hi_c * hi_c * 4)
	hi_buf2.fill(0)
	var hi_zbuf2 := PackedFloat32Array()
	hi_zbuf2.resize(hi_c * hi_c)
	hi_zbuf2.fill(-1e9)

	for qd_v in quads:
		var qd: Array = qd_v
		var sh: Dictionary = qd[0] as Dictionary
		var r: Rect2i = qd[1] as Rect2i
		var q0: Vector3 = qd[2] as Vector3
		var q1: Vector3 = qd[3] as Vector3
		var q2: Vector3 = qd[4] as Vector3
		var q3: Vector3 = qd[5] as Vector3
		var mult: Color = qd[6] as Color
		var s0 := Vector3(half_c + (q0.x - cx) * scale_px, half_c - (q0.y - cy) * scale_px, q0.z)
		var s1 := Vector3(half_c + (q1.x - cx) * scale_px, half_c - (q1.y - cy) * scale_px, q1.z)
		var s2 := Vector3(half_c + (q2.x - cx) * scale_px, half_c - (q2.y - cy) * scale_px, q2.z)
		var s3 := Vector3(half_c + (q3.x - cx) * scale_px, half_c - (q3.y - cy) * scale_px, q3.z)
		_raster_tri_bytes(hi_buf2, hi_c, hi_c, hi_zbuf2, sh, r, s0, s1, s3, Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(1.0, 1.0), mult)
		_raster_tri_bytes(hi_buf2, hi_c, hi_c, hi_zbuf2, sh, r, s0, s3, s2, Vector2(0.0, 0.0), Vector2(1.0, 1.0), Vector2(0.0, 1.0), mult)

	_apply_overhang_ao_bytes(hi_buf2, hi_zbuf2, hi_c, hi_c, ss, lx_sgn)
	var buf := _downsample_medoid_bytes(hi_buf2, hi_c, hi_c, canvas_side, canvas_side, ss) if ss > 1 else hi_buf2
	_despeckle_orphans_bytes(buf, canvas_side, canvas_side)
	_apply_chromatic_outline_bytes(buf, canvas_side, canvas_side)
	return _crop_square_tex_from_bytes(buf, canvas_side, canvas_side, 2, 42)


static func _render_rig_thumb(
	b: PaintBook, yaw_deg: float, pitch_deg: float,
	visible_skin_parts: Array[String], canvas_side: int = 58
) -> ImageTexture:
	## Pure-CPU full-book portrait renderer (compatible with IslePassportModal headless portraits, ZERO GPU/Node3D!).
	if b == null:
		return null
	_ensure_luts()
	var metrics := P.body_metrics(int(b.settings.get("ratio", 0)))
	var hat_idx := int(b.settings.get("hat", 0))
	var hide_crown := hat_idx in P.FULL_CROWN_HATS
	var is_full_dress := int(b.settings.get("top", 0)) in P.FULL_DRESS_TOPS
	var joints := _build_neutral_joints(metrics, hat_idx)
	var head_xf: Transform3D = joints["头部"] as Transform3D

	var skin_src := b.images.get("skin") as Image
	var skin_img: Image = (skin_src.duplicate() as Image) if skin_src != null else P.blank("skin")
	var face_im := b.images.get("face") as Image
	if face_im != null:
		skin_img.blend_rect(face_im, P.rect("face", "睁眼"), P.rect("skin", "头部").position)
	var sheets: Dictionary = {
		"skin": skin_img,
		"hair": b.images.get("hair"),
		"top": b.images.get("top"),
		"bottom": b.images.get("bottom"),
		"shoes": b.images.get("shoes"),
		"hat": b.images.get("hat"),
		"back": b.images.get("back"),
	}

	var raw_quads: Array = []
	_emit_body_parts(raw_quads, joints, metrics, visible_skin_parts)
	for layer: String in Wardrobe.EMPTY:
		if layer == "bottom" and is_full_dress:
			continue
		var style_id := int(b.settings.get(layer, 0))
		for item: Array in Wardrobe.pieces(layer, style_id, metrics):
			var b_key := String(item[0])
			var b_xf: Transform3D = joints.get(b_key, Transform3D.IDENTITY) as Transform3D
			var rot_d: Vector3 = (item[4] as Vector3) if item.size() > 4 else Vector3.ZERO
			_emit_box(raw_quads, layer, Vector3.ZERO, item[2] as Vector3, String(item[1]), Color.WHITE, Rect2i(), b_xf * _local_xf_u(item[3] as Vector3, rot_d))
	var bangs_s := int(b.settings.get("bangs", 0))
	var sides_s := int(b.settings.get("sides", 0))
	var rear_s := int(b.settings.get("rear", 0))
	var locks_s := int(b.settings.get("locks", 0))
	_emit_hair_part(raw_quads, head_xf, "前发", bangs_s, sides_s, rear_s, hide_crown)
	_emit_hair_part(raw_quads, head_xf, "侧发", sides_s, sides_s, rear_s, hide_crown)
	_emit_hair_part(raw_quads, head_xf, "后发", rear_s, sides_s, rear_s, hide_crown)
	_emit_hair_part(raw_quads, head_xf, "头顶", rear_s, sides_s, rear_s, hide_crown)
	_emit_locks_geom(raw_quads, head_xf, locks_s, hide_crown)
	_emit_accessories_geom(raw_quads, joints, int(b.settings.get("pin", 0)), String(b.clip_id), String(b.clip_dye), String(b.glasses_id))
	return _render_cpu_quads_thumb(raw_quads, sheets, yaw_deg, pitch_deg, canvas_side)


static func _bake_hair_thumb_now(slot: String, idx: int, dye: Color) -> ImageTexture:
	_ensure_luts()
	var bangs_empty := maxi(0, (P.OPTIONS["bangs"] as Array).size() - 1)
	var sides_empty := maxi(0, (P.OPTIONS["sides"] as Array).size() - 1)
	var rear_empty := maxi(0, (P.OPTIONS["rear"] as Array).size() - 1)
	var short_rear := mini(4, maxi(0, (P.OPTIONS["rear"] as Array).size() - 2))
	var short_sides := mini(4, maxi(0, (P.OPTIONS["sides"] as Array).size() - 2))

	var bangs_s := bangs_empty
	var sides_s := sides_empty
	var rear_s := rear_empty
	var locks_s := 0
	var yaw_deg := 26.0
	var body_parts: Array[String] = ["头部"]
	if slot != "bangs":
		body_parts.append("躯干")

	match slot:
		"bangs":
			bangs_s = idx
			sides_s = short_sides
			rear_s = short_rear
			yaw_deg = 24.0
		"sides":
			sides_s = idx
			rear_s = short_rear
			yaw_deg = 46.0
		"rear":
			rear_s = idx
			yaw_deg = 140.0
		"locks":
			locks_s = idx
			bangs_s = 0
			sides_s = short_sides
			rear_s = short_rear
			if idx in REAR_LOCKS_INDICES:
				yaw_deg = 142.0
			elif idx in RIGHT_SIDE_LOCKS_INDICES:
				yaw_deg = -28.0
			else:
				yaw_deg = 26.0

	var hair_img := P.blank("hair")
	if P.enabled("前发", bangs_s):
		P.hair_area(hair_img, "前发", bangs_s, dye)
	if P.enabled("侧发", sides_s):
		P.hair_area(hair_img, "侧发", sides_s, dye)
	if P.enabled("后发", rear_s):
		P.hair_area(hair_img, "后发", rear_s, dye)
		P.hair_area(hair_img, "头顶", rear_s, dye)
	if locks_s > 0:
		P.hair_area(hair_img, "发束", locks_s, dye)

	var skin_img := _build_partial_mannequin_skin(body_parts, MANNEQUIN_SKIN, false, true)
	var joints := _build_neutral_joints(_cached_metrics, 0)
	var head_xf: Transform3D = joints["头部"] as Transform3D
	var raw_quads: Array = []
	_emit_body_parts(raw_quads, joints, _cached_metrics, body_parts)
	_emit_hair_part(raw_quads, head_xf, "前发", bangs_s, sides_s, rear_s)
	_emit_hair_part(raw_quads, head_xf, "侧发", sides_s, sides_s, rear_s)
	_emit_hair_part(raw_quads, head_xf, "后发", rear_s, sides_s, rear_s)
	_emit_hair_part(raw_quads, head_xf, "头顶", rear_s, sides_s, rear_s)
	_emit_locks_geom(raw_quads, head_xf, locks_s)

	return _render_cpu_quads_thumb(raw_quads, {"skin": skin_img, "hair": hair_img}, yaw_deg, THUMB_PITCH_DEG, 58)


static func _bake_wardrobe_thumb_now(slot: String, idx: int, clean_dye: String, clip_id: String, clean_cdye: String, glasses_id: String = "glasses_round") -> ImageTexture:
	_ensure_luts()
	var body_parts: Array[String] = []
	var yaw_deg := 22.0
	var pitch_deg := THUMB_PITCH_DEG
	var bottom_waist := false
	var with_face := false
	match slot:
		"top":
			body_parts = ["躯干", "右臂", "左臂", "右手", "左手", "右腿", "左腿"]
			yaw_deg = 20.0
		"bottom":
			body_parts = ["躯干", "右腿", "左腿"]
			bottom_waist = true
			yaw_deg = 20.0
		"shoes":
			body_parts = ["右腿", "左腿"]
			yaw_deg = 32.0
		"hat":
			body_parts = ["头部"]
			yaw_deg = 24.0
		"back":
			body_parts = ["躯干", "右臂", "左臂", "右手", "左手", "右腿", "左腿"]
			yaw_deg = 142.0
		"pin":
			body_parts = ["头部"]
			with_face = true
			yaw_deg = 22.0
			pitch_deg = -12.0

	var skin_img := _build_partial_mannequin_skin(body_parts, MANNEQUIN_SKIN, bottom_waist, with_face)
	var sheets: Dictionary = {"skin": skin_img}
	var joints := _build_neutral_joints(_cached_metrics, idx if slot == "hat" else 0)
	var raw_quads: Array = []
	_emit_body_parts(raw_quads, joints, _cached_metrics, body_parts)

	if slot == "pin":
		var cid := clip_id if not clip_id.is_empty() else "pin_clover"
		var gid_use := glasses_id if not glasses_id.is_empty() else "glasses_round"
		_emit_accessories_geom(raw_quads, joints, idx, cid, clean_cdye, gid_use)
	elif Wardrobe.EMPTY.has(slot):
		sheets[slot] = P.garment(slot, idx, clean_dye)
		for item: Array in Wardrobe.pieces(slot, idx, _cached_metrics):
			var b_key := String(item[0])
			var b_xf: Transform3D = joints.get(b_key, Transform3D.IDENTITY) as Transform3D
			var rot_d: Vector3 = (item[4] as Vector3) if item.size() > 4 else Vector3.ZERO
			_emit_box(raw_quads, slot, Vector3.ZERO, item[2] as Vector3, String(item[1]), Color.WHITE, Rect2i(), b_xf * _local_xf_u(item[3] as Vector3, rot_d))

	return _render_cpu_quads_thumb(raw_quads, sheets, yaw_deg, pitch_deg, 58)


static func _execute_bake_job(job: Dictionary) -> ImageTexture:
	if String(job.get("kind", "")) == "hair":
		return _bake_hair_thumb_now(String(job["slot"]), int(job["idx"]), job["dye"] as Color)
	return _bake_wardrobe_thumb_now(
		String(job["slot"]),
		int(job["idx"]),
		String(job.get("dye_hex", "")),
		String(job.get("clip_id", "pin_clover")),
		String(job.get("clip_dye", "")),
		String(job.get("glasses_id", "glasses_round"))
	)


static func get_hair_thumb(slot: String, idx: int, dye: Color) -> ImageTexture:
	if is_empty_style(slot, idx):
		return null
	var dye_hex := dye.to_html(false)
	var key := "rig_hair34:%s:%d:%s" % [slot, idx, dye_hex]
	if _cache.has(key):
		_touch_lru(key)
		return _cache[key] as ImageTexture
	if _can_bake_sync_this_frame():
		var tex := _bake_hair_thumb_now(slot, idx, dye)
		if tex != null:
			return _put_cache(key, tex)
		return null
	if not _bake_queued_keys.has(key):
		_bake_queued_keys[key] = true
		_bake_queue.append({"kind": "hair", "key": key, "slot": slot, "idx": idx, "dye": dye})
		_schedule_queue_drain()
	return _get_placeholder_tex()


static func get_wardrobe_thumb(slot: String, idx: int, dye_hex: String = "", clip_id: String = "pin_clover", clip_dye: String = "", glasses_id: String = "glasses_round") -> ImageTexture:
	if is_empty_style(slot, idx):
		return null
	var clean_dye := dye_hex.strip_edges().trim_prefix("#").to_lower()
	var clean_cdye := clip_dye.strip_edges().trim_prefix("#").to_lower()
	var key := "rig_ward:%s:%d:%s:%s:%s:%s" % [slot, idx, clean_dye, clip_id if slot == "pin" else "", clean_cdye if slot == "pin" else "", glasses_id if slot == "pin" else ""]
	if _cache.has(key):
		_touch_lru(key)
		return _cache[key] as ImageTexture
	if _can_bake_sync_this_frame():
		var tex := _bake_wardrobe_thumb_now(slot, idx, clean_dye, clip_id, clean_cdye, glasses_id)
		if tex != null:
			return _put_cache(key, tex)
		return null
	if not _bake_queued_keys.has(key):
		_bake_queued_keys[key] = true
		_bake_queue.append({
			"kind": "wardrobe",
			"key": key,
			"slot": slot,
			"idx": idx,
			"dye_hex": clean_dye,
			"clip_id": clip_id,
			"clip_dye": clean_cdye,
			"glasses_id": glasses_id,
		})
		_schedule_queue_drain()
	return _get_placeholder_tex()


static func get_garment_thumb(slot: String, gid: String, dye: int = 0) -> ImageTexture:
	if gid.is_empty():
		return null
	var dye_hex := Bridge._color_hex_from_maker(dye, false)
	match slot:
		"outfit":
			if not Bridge.OUTFIT_ID_TO_TOP.has(gid):
				return null
			return get_wardrobe_thumb("top", int(Bridge.OUTFIT_ID_TO_TOP[gid]), dye_hex)
		"bottom":
			if not Bridge.BOTTOM_ID_TO_VOXEL.has(gid):
				return null
			return get_wardrobe_thumb("bottom", int(Bridge.BOTTOM_ID_TO_VOXEL[gid]), dye_hex)
		"shoes":
			if not Bridge.SHOES_ID_TO_VOXEL.has(gid):
				return null
			return get_wardrobe_thumb("shoes", int(Bridge.SHOES_ID_TO_VOXEL[gid]), dye_hex)
		"hat":
			if not Bridge.HAT_ID_TO_VOXEL.has(gid):
				return null
			return get_wardrobe_thumb("hat", int(Bridge.HAT_ID_TO_VOXEL[gid]), dye_hex)
		"back":
			if not Bridge.BACK_ID_TO_VOXEL.has(gid):
				return null
			return get_wardrobe_thumb("back", int(Bridge.BACK_ID_TO_VOXEL[gid]), "")
		"glasses":
			return get_wardrobe_thumb("pin", 2, "", "pin_clover", "", gid)
		"clip":
			return get_wardrobe_thumb("pin", 1, "", gid, dye_hex, "glasses_round")
	return null


# =============================================================================
# Face Style Color Helpers
# =============================================================================
static func derive_eye_pair(base_col: Color) -> Array[Color]:
	## Derives a crisp jewel anime iris pair [upper_deep, lower_glow] from any custom color (strictly non-black).
	var safe := Atlas.sanitize_non_black(Color.from_rgba8(base_col.r8, base_col.g8, base_col.b8))
	var h := safe.h
	var s := safe.s
	var v := safe.v
	var c_top := Atlas.sanitize_non_black(Color.from_hsv(h, clampf(s * 1.12, 0.0, 1.0), clampf(v * 0.72, 0.16, 0.86)))
	var c_bot := Atlas.sanitize_non_black(Color.from_hsv(fposmod(h - 0.028, 1.0), clampf(s * 0.84, 0.0, 1.0), clampf(v * 1.24 + 0.14, 0.34, 0.99)))
	return [c_top, c_bot]


static func _write_eye_pair_pixels(f_im: Image, c_top: Color, c_bot: Color) -> void:
	if f_im.get_pixel(2, 8).a < 0.5 and f_im.get_pixel(10, 8).a < 0.5:
		# Restore ONLY the open-eye region (x=2..13, y=8..13) so cleared cheek blush & closed-eye half stay untouched!
		var def_f := P.faces(c_top.to_html(false), c_bot.to_html(false))
		f_im.blit_rect(def_f, Rect2i(2, 8, 12, 6), Vector2i(2, 8))
	else:
		for bx in [4, 10]:
			for dy in range(2):
				for dx in range(2):
					f_im.set_pixel(bx + dx, 10 + dy, c_top)
					f_im.set_pixel(bx + dx, 12 + dy, c_bot)


static func apply_eye_preset_to_book(book: PaintBook, preset_idx: int) -> bool:
	if book == null or preset_idx < 0 or preset_idx >= EYE_PRESETS.size():
		return false
	var ep: Dictionary = EYE_PRESETS[preset_idx]
	var c_top := Atlas.sanitize_non_black(Color(String(ep["top"])))
	var c_bot := Atlas.sanitize_non_black(Color(String(ep["bot"])))
	var f_im: Image = book.images.get("face") as Image
	if f_im == null:
		return false
	book.begin()
	_write_eye_pair_pixels(f_im, c_top, c_bot)
	book.edited = true
	return book.commit()


static func apply_custom_eye_color(book: PaintBook, base_col: Color, record_undo: bool = true) -> bool:
	if book == null:
		return false
	var f_im: Image = book.images.get("face") as Image
	if f_im == null:
		return false
	var pair := derive_eye_pair(base_col)
	if record_undo:
		book.begin()
	_write_eye_pair_pixels(f_im, pair[0], pair[1])
	if record_undo:
		book.edited = true
		return book.commit()
	return true


static func apply_blush_preset_to_book(book: PaintBook, preset_idx: int) -> bool:
	if book == null or preset_idx < 0 or preset_idx >= BLUSH_PRESETS.size():
		return false
	var hex_s := String(BLUSH_PRESETS[preset_idx]["hex"])
	return apply_custom_blush_color(book, Color(hex_s) if not hex_s.is_empty() else Color.TRANSPARENT, hex_s.is_empty(), true)


static func apply_custom_blush_color(book: PaintBook, col: Color, clear: bool = false, record_undo: bool = true) -> bool:
	if book == null:
		return false
	var f_im: Image = book.images.get("face") as Image
	if f_im == null:
		return false
	var use_col := Color.TRANSPARENT if clear else Atlas.sanitize_non_black(Color.from_rgba8(col.r8, col.g8, col.b8))
	if record_undo:
		book.begin()
	for bx in [0, 14, 16, 30]:
		for dy in range(2):
			for dx in range(2):
				f_im.set_pixel(bx + dx, 12 + dy, use_col)
	if record_undo:
		book.edited = true
		return book.commit()
	return true


static func get_current_eye_pair(book: PaintBook) -> Array[Color]:
	var fallback: Array[Color] = [Color("2b58b6"), Color("66c8ff")]
	if book == null:
		return fallback
	var f_im: Image = book.images.get("face") as Image
	if f_im == null:
		return fallback
	var px_top := f_im.get_pixel(4, 10)
	var px_bot := f_im.get_pixel(4, 12)
	if px_top.a < 0.5:
		return fallback
	return [px_top, px_bot if px_bot.a >= 0.5 else px_top.lightened(0.32)]


static func get_current_eye_color(book: PaintBook) -> Color:
	var pair := get_current_eye_pair(book)
	return pair[0].lerp(pair[1], 0.48)


static func get_current_blush_color(book: PaintBook) -> Color:
	if book == null:
		return Color("f9b5a0")
	var f_im: Image = book.images.get("face") as Image
	if f_im == null:
		return Color("f9b5a0")
	var px := f_im.get_pixel(0, 12)
	return px if px.a >= 0.5 else Color("f9b5a0")


static func detect_eye_preset_index(book: PaintBook) -> int:
	if book == null:
		return -1
	var f_im: Image = book.images.get("face") as Image
	if f_im == null:
		return -1
	var px_top := f_im.get_pixel(4, 10)
	if px_top.a < 0.5:
		return -1
	for i in range(EYE_PRESETS.size()):
		if Color(String(EYE_PRESETS[i]["top"])).to_rgba32() == px_top.to_rgba32():
			return i
	return -1


static func detect_blush_preset_index(book: PaintBook) -> int:
	if book == null:
		return -1
	var f_im: Image = book.images.get("face") as Image
	if f_im == null:
		return -1
	var px := f_im.get_pixel(0, 12)
	if px.a < 0.5:
		return BLUSH_PRESETS.size() - 1
	for i in range(BLUSH_PRESETS.size()):
		var h := String(BLUSH_PRESETS[i]["hex"])
		if not h.is_empty() and Color(h).to_rgba32() == px.to_rgba32():
			return i
	return -1
