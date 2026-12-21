extends RefCounted
class_name ValleyCharacterRegistry
## Mai Valley v3 · r32 Phase 1 · 单轨数据驱动角色注册表 (官方内置 + 本地 user://characters/ + 串门 guest 隔离层)
## 核心设计:
##   1. 「官方角色即第一批标准 UGC 包」: clover / whale / asya / marina 全部从 res://assets/characters/manifest.json 加载，零双轨制。
##   2. 三档渐进式回退合成:
##      - Tier 0: 仅需 front.png (46px) -> 自动探测靴位 rig，缺失 back/sit/blink 自动回退并用 3D 折腰曲面生成坐姿。
##      - Tier 1: 支持独立 front / back / side (默认朝右 +X，左侧自动水平镜像；支持可选 side_left 非对称覆写) / sit 及对应 blink。
##      - Tier 2: 支持可选 walk_front_strip / walk_back_strip / walk_side_strip / walk_side_left_strip 步距驱动序列帧。
##   3. 串门安全沙箱与像素代理合成:
##      - guest 会话隔离层退出串门即清空，绝不污染本地 user://characters/。
##      - 遇到缺失或损坏的远端自定义角色 ID，即时合成 34x46 暖色「旅人斗篷像素代理角色」(pure_black_px == 0)，保全落座、避让与气泡交互。

const BUILTIN_DIR: String = "res://assets/characters"
const BUILTIN_MANIFEST_PATH: String = "res://assets/characters/manifest.json"
const DEV_PRESETS_DIR: String = "res://assets/characters/dev_presets"
const DEV_PRESETS_MANIFEST_PATH: String = "res://assets/characters/dev_presets/manifest.json"
const USER_CHARS_DIR: String = "user://characters"
const MAX_GUEST_CHARACTERS: int = 12
const ResidentStrideScript = preload("res://scripts/resident_stride.gd")
const CharacterMaker = preload("res://scripts/valley_character_maker.gd")

const SLOT_ALIASES: Dictionary = {
	"front": ["front"],
	"front_blink": ["front_blink", "frontBlink"],
	"back": ["back"],
	"side": ["side", "side_right", "sideRight"],
	"side_blink": ["side_blink", "sideBlink", "side_right_blink", "sideRightBlink"],
	"side_left": ["side_left", "sideLeft"],
	"side_left_blink": ["side_left_blink", "sideLeftBlink"],
	"diag": ["diag", "diag_right", "diagRight"],
	"diag_blink": ["diag_blink", "diagBlink", "diag_right_blink", "diagRightBlink"],
	"diag_left": ["diag_left", "diagLeft"],
	"diag_left_blink": ["diag_left_blink", "diagLeftBlink"],
	"sit": ["sit"],
	"sit_blink": ["sit_blink", "sitBlink"],
	"walk_front_strip": ["walk_front_strip", "walkFrontStrip"],
	"walk_back_strip": ["walk_back_strip", "walkBackStrip"],
	"walk_side_strip": ["walk_side_strip", "walkSideStrip"],
	"walk_side_left_strip": ["walk_side_left_strip", "walkSideLeftStrip"]
}

static var _shared_instance: ValleyCharacterRegistry = null

var catalog: ValleyCatalog = null
var default_active_id: String = "marina"
var _builtin_records: Dictionary = {}
var _user_records: Dictionary = {}
var _guest_records: Dictionary = {}


static func get_shared(p_catalog: ValleyCatalog = null) -> ValleyCharacterRegistry:
	if _shared_instance == null:
		_shared_instance = ValleyCharacterRegistry.new(p_catalog)
	elif p_catalog != null:
		_shared_instance.catalog = p_catalog
	return _shared_instance


func _init(p_catalog: ValleyCatalog = null) -> void:
	catalog = p_catalog
	reload_all()


func reload_all() -> void:
	_builtin_records.clear()
	_user_records.clear()
	_load_builtin_manifest()
	scan_user_characters_dir()
	_sync_all_rigs_to_stride()


func character_maker() -> CharacterMaker:
	return CharacterMaker.new()


func _load_builtin_manifest() -> void:
	if not FileAccess.file_exists(BUILTIN_MANIFEST_PATH):
		push_error("Missing builtin character manifest: " + BUILTIN_MANIFEST_PATH)
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(BUILTIN_MANIFEST_PATH))
	if not (parsed is Dictionary):
		push_error("Invalid JSON in builtin character manifest")
		return
	var md: Dictionary = parsed
	default_active_id = ValleyCharacterValidator.sanitize_char_id(String(md.get("defaultActiveId", "marina")))
	if default_active_id.is_empty():
		default_active_id = "marina"
	var chars_arr: Array = md.get("characters", []) if md.get("characters", null) is Array else []
	for cv in chars_arr:
		if cv is Dictionary:
			var rec: Dictionary = _build_record_from_directory(cv as Dictionary, BUILTIN_DIR, "builtin", false)
			if bool(rec.get("ok", false)):
				_builtin_records[String(rec["id"])] = rec


func load_dev_presets() -> int:
	## 按需加载独立开发预设角色包（res://assets/characters/dev_presets/），默认正式游戏不自动注入。
	if not FileAccess.file_exists(DEV_PRESETS_MANIFEST_PATH):
		return 0
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(DEV_PRESETS_MANIFEST_PATH))
	if not (parsed is Dictionary):
		return 0
	var loaded := 0
	var chars_arr: Array = (parsed as Dictionary).get("characters", []) if (parsed as Dictionary).get("characters", null) is Array else []
	for cv in chars_arr:
		if cv is Dictionary:
			var cid_s := ValleyCharacterValidator.sanitize_char_id(String((cv as Dictionary).get("id", "")))
			if cid_s.is_empty():
				continue
			var sub_dir := DEV_PRESETS_DIR.path_join(cid_s)
			var rec: Dictionary = _build_record_from_directory(cv as Dictionary, sub_dir, "dev_preset", false)
			if bool(rec.get("ok", false)):
				_guest_records[String(rec["id"])] = rec
				loaded += 1
	_sync_all_rigs_to_stride()
	return loaded


func scan_user_characters_dir() -> int:
	var loaded_count: int = 0
	if not DirAccess.dir_exists_absolute(USER_CHARS_DIR):
		return 0
	var da: DirAccess = DirAccess.open(USER_CHARS_DIR)
	if da == null:
		return 0
	da.list_dir_begin()
	var entry: String = da.get_next()
	while not entry.is_empty():
		if da.current_is_dir() and not entry.begins_with("."):
			var dir_p: String = USER_CHARS_DIR + "/" + entry
			var spec_d: Dictionary = _read_dir_spec_or_infer(dir_p, entry)
			var rec: Dictionary = _build_record_from_directory(spec_d, dir_p, "user", true)
			if bool(rec.get("ok", false)):
				_user_records[String(rec["id"])] = rec
				loaded_count += 1
		entry = da.get_next()
	da.list_dir_end()
	_sync_all_rigs_to_stride()
	return loaded_count


static func _read_dir_spec_or_infer(dir_path: String, fallback_folder_id: String) -> Dictionary:
	for jf in ["character.json", "manifest.json"]:
		var jp: String = dir_path.path_join(jf)
		if FileAccess.file_exists(jp):
			var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(jp))
			if parsed is Dictionary:
				var d: Dictionary = (parsed as Dictionary).duplicate(true)
				if d.has("characters") and d["characters"] is Array and not (d["characters"] as Array).is_empty():
					if (d["characters"] as Array)[0] is Dictionary:
						d = ((d["characters"] as Array)[0] as Dictionary).duplicate(true)
				if not d.has("id"):
					d["id"] = ValleyCharacterValidator.sanitize_char_id(fallback_folder_id)
				return d
	var cid: String = ValleyCharacterValidator.sanitize_char_id(fallback_folder_id)
	return {
		"id": cid,
		"name": fallback_folder_id,
		"shortLabel": fallback_folder_id.substr(0, mini(6, fallback_folder_id.length()))
	}


static func _load_image_any_path(file_path: String) -> Image:
	if file_path.begins_with("res://"):
		if ResourceLoader.exists(file_path):
			var res: Resource = load(file_path)
			if res is Texture2D:
				var im: Image = (res as Texture2D).get_image()
				if im != null:
					if im.is_compressed():
						im.decompress()
					im.convert(Image.FORMAT_RGBA8)
					return im
	if FileAccess.file_exists(file_path):
		var raw: PackedByteArray = FileAccess.get_file_as_bytes(file_path)
		if not raw.is_empty():
			var img: Image = Image.new()
			if img.load_png_from_buffer(raw) == OK:
				img.convert(Image.FORMAT_RGBA8)
				return img
	return null


static func collect_images_from_directory(raw_spec: Dictionary, dir_path: String) -> Dictionary:
	var cid: String = ValleyCharacterValidator.sanitize_char_id(String(raw_spec.get("id", dir_path.get_file())))
	var assets_d: Dictionary = raw_spec.get("assets", {}) if raw_spec.get("assets", null) is Dictionary else {}
	var images: Dictionary = {}

	for canon_slot in SLOT_ALIASES.keys():
		var aliases: Array = SLOT_ALIASES[canon_slot]
		var chosen_rel: String = ""
		for al in aliases:
			if assets_d.has(al) and not String(assets_d[al]).strip_edges().is_empty():
				chosen_rel = String(assets_d[al]).strip_edges()
				break
		var candidates: Array[String] = []
		if not chosen_rel.is_empty():
			# Restrict asset filenames strictly inside dir_path (no cross-directory escape)
			var safe_leaf: String = chosen_rel.replace("\\", "/").get_file()
			if not safe_leaf.is_empty() and not (".." in chosen_rel):
				candidates.append(dir_path.path_join(safe_leaf))
		candidates.append(dir_path.path_join("%s.png" % canon_slot))
		if not cid.is_empty():
			candidates.append(dir_path.path_join("%s_%s.png" % [cid, canon_slot]))
		for cp in candidates:
			var im: Image = _load_image_any_path(cp)
			if im != null:
				images[canon_slot] = im
				break
	return images


static func decode_images_from_b64_dict(textures_b64: Dictionary) -> Dictionary:
	var images: Dictionary = {}
	var errors: Array[String] = []
	for canon_slot in SLOT_ALIASES.keys():
		var b64_str: String = ""
		for al in SLOT_ALIASES[canon_slot]:
			if textures_b64.has(al) and textures_b64[al] is String:
				b64_str = String(textures_b64[al]).strip_edges()
				break
		if b64_str.is_empty():
			continue
		if b64_str.begins_with("data:image/"):
			var comma_i: int = b64_str.find(",")
			if comma_i >= 0:
				b64_str = b64_str.substr(comma_i + 1)
		var raw: PackedByteArray = Marshalls.base64_to_raw(b64_str)
		if raw.is_empty() or raw.size() > ValleyCharacterValidator.MAX_PNG_BYTES:
			errors.append("Invalid or oversized PNG payload for slot '%s' (%d bytes)" % [canon_slot, raw.size()])
			continue
		var img: Image = Image.new()
		if img.load_png_from_buffer(raw) != OK:
			errors.append("Corrupted PNG bytes in slot '%s'" % canon_slot)
			continue
		img.convert(Image.FORMAT_RGBA8)
		images[canon_slot] = img
	return {"images": images, "decode_errors": errors}


func _build_record_from_directory(
	raw_spec: Dictionary,
	dir_path: String,
	source_layer: String,
	auto_sanitize_black: bool
) -> Dictionary:
	var images: Dictionary = collect_images_from_directory(raw_spec, dir_path)
	return _assemble_validated_record(raw_spec, images, source_layer, dir_path, auto_sanitize_black)


func _assemble_validated_record(
	raw_spec: Dictionary,
	raw_images: Dictionary,
	source_layer: String,
	origin_path: String,
	auto_sanitize_black: bool,
	raw_parts: Dictionary = {}
) -> Dictionary:
	var val: Dictionary = ValleyCharacterValidator.validate_pack_images(
		raw_spec,
		raw_images,
		catalog,
		not auto_sanitize_black
	)
	if not bool(val.get("ok", false)):
		return {
			"ok": false,
			"validation": val,
			"errors": val.get("errors", [])
		}

	var cid: String = String(val["char_id"])
	var clean_images: Dictionary = {}
	var black_fixed_total: int = 0
	for k in raw_images.keys():
		if raw_images[k] is Image:
			var san: Dictionary = ValleyCharacterValidator.sanitize_character_image(raw_images[k])
			clean_images[k] = san["image"]
			black_fixed_total += int(san["pure_black_fixed"])

	# 构建 Texture2D 表与三档回退链路
	var tex_map: Dictionary = {}
	for k in clean_images.keys():
		# 内置角色直接优先复用 Godot ResourceLoader 导入的 Texture2D，确保既有测试引用一致
		var loaded_tex: Texture2D = null
		if source_layer == "builtin" and not origin_path.is_empty():
			var assets_d: Dictionary = raw_spec.get("assets", {}) if raw_spec.get("assets", null) is Dictionary else {}
			for al in SLOT_ALIASES.get(k, [k]):
				if assets_d.has(al):
					var rp: String = origin_path.path_join(String(assets_d[al]))
					if ResourceLoader.exists(rp):
						loaded_tex = load(rp) as Texture2D
					break
		if loaded_tex == null:
			loaded_tex = ImageTexture.create_from_image(clean_images[k])
		tex_map[k] = loaded_tex

	var tex_front: Texture2D = tex_map["front"]
	var tex_front_blink: Texture2D = tex_map.get("front_blink", tex_front)
	var tex_back: Texture2D = tex_map.get("back", tex_front)
	var has_custom_sit: bool = tex_map.has("sit")
	var tex_sit: Texture2D = tex_map.get("sit", tex_front)
	var tex_sit_blink: Texture2D = tex_map.get("sit_blink", tex_sit if has_custom_sit else tex_front_blink)

	# If creator only drew side_left.png without side.png, auto-mirror side_left -> side_right as well
	if not clean_images.has("side") and clean_images.has("side_left"):
		var auto_sr: Image = (clean_images["side_left"] as Image).duplicate() as Image
		auto_sr.flip_x()
		clean_images["side"] = auto_sr
		tex_map["side"] = ImageTexture.create_from_image(auto_sr)
		if clean_images.has("side_left_blink") and not clean_images.has("side_blink"):
			var auto_srb: Image = (clean_images["side_left_blink"] as Image).duplicate() as Image
			auto_srb.flip_x()
			clean_images["side_blink"] = auto_srb
			tex_map["side_blink"] = ImageTexture.create_from_image(auto_srb)

	var has_dedicated_side: bool = clean_images.has("side")
	var tex_side_right: Texture2D = tex_map.get("side", null)
	var tex_side_right_blink: Texture2D = tex_map.get("side_blink", tex_side_right)
	var tex_side_left: Texture2D = tex_map.get("side_left", null)
	var tex_side_left_blink: Texture2D = tex_map.get("side_left_blink", null)
	var has_asymmetric_side_left: bool = raw_images.has("side_left") and raw_images.has("side")

	if has_dedicated_side and tex_side_left == null:
		var flipped_side: Image = (clean_images["side"] as Image).duplicate() as Image
		flipped_side.flip_x()
		tex_side_left = ImageTexture.create_from_image(flipped_side)
		if clean_images.has("side_blink"):
			var flipped_sb: Image = (clean_images["side_blink"] as Image).duplicate() as Image
			flipped_sb.flip_x()
			tex_side_left_blink = ImageTexture.create_from_image(flipped_sb)
		else:
			tex_side_left_blink = tex_side_left
	elif tex_side_left != null and tex_side_left_blink == null:
		tex_side_left_blink = tex_side_left

	if not clean_images.has("diag") and clean_images.has("diag_left"):
		var auto_dr: Image = (clean_images["diag_left"] as Image).duplicate() as Image
		auto_dr.flip_x()
		clean_images["diag"] = auto_dr
		tex_map["diag"] = ImageTexture.create_from_image(auto_dr)
		if clean_images.has("diag_left_blink") and not clean_images.has("diag_blink"):
			var auto_drb: Image = (clean_images["diag_left_blink"] as Image).duplicate() as Image
			auto_drb.flip_x()
			clean_images["diag_blink"] = auto_drb
			tex_map["diag_blink"] = ImageTexture.create_from_image(auto_drb)

	var has_dedicated_diag: bool = clean_images.has("diag")
	var tex_diag_right: Texture2D = tex_map.get("diag", null)
	var tex_diag_right_blink: Texture2D = tex_map.get("diag_blink", tex_diag_right)
	var tex_diag_left: Texture2D = tex_map.get("diag_left", null)
	var tex_diag_left_blink: Texture2D = tex_map.get("diag_left_blink", null)
	if has_dedicated_diag and tex_diag_left == null:
		var flipped_diag: Image = (clean_images["diag"] as Image).duplicate() as Image
		flipped_diag.flip_x()
		tex_diag_left = ImageTexture.create_from_image(flipped_diag)
		if clean_images.has("diag_blink"):
			var flipped_db: Image = (clean_images["diag_blink"] as Image).duplicate() as Image
			flipped_db.flip_x()
			tex_diag_left_blink = ImageTexture.create_from_image(flipped_db)
		else:
			tex_diag_left_blink = tex_diag_left
	elif tex_diag_left != null and tex_diag_left_blink == null:
		tex_diag_left_blink = tex_diag_left

	# Tier 2 序列帧条带元数据
	var strips: Dictionary = {}
	for sk in ["walk_front_strip", "walk_back_strip", "walk_side_strip", "walk_side_left_strip"]:
		if clean_images.has(sk):
			var ref_slot: String = "front"
			if "back" in sk and clean_images.has("back"):
				ref_slot = "back"
			elif "side_left" in sk and clean_images.has("side_left"):
				ref_slot = "side_left"
			elif "side" in sk and clean_images.has("side"):
				ref_slot = "side"
			var ref_w: int = (clean_images[ref_slot] as Image).get_width()
			var count_f: int = (clean_images[sk] as Image).get_width() / maxi(1, ref_w)
			strips[sk] = {
				"texture": tex_map[sk],
				"frames": count_f
			}
	if strips.has("walk_side_strip") and not strips.has("walk_side_left_strip") and not has_asymmetric_side_left:
		# 将朝右行走条带逐帧水平翻转生成朝左行走条带
		var right_strip_img: Image = clean_images["walk_side_strip"]
		var cnt: int = int(strips["walk_side_strip"]["frames"])
		var fw: int = right_strip_img.get_width() / maxi(1, cnt)
		var left_strip_img: Image = Image.create(right_strip_img.get_width(), 46, false, Image.FORMAT_RGBA8)
		for fi in range(cnt):
			var cell := Image.create(fw, 46, false, Image.FORMAT_RGBA8)
			cell.blit_rect(right_strip_img, Rect2i(fi * fw, 0, fw, 46), Vector2i.ZERO)
			cell.flip_x()
			left_strip_img.blit_rect(cell, Rect2i(0, 0, fw, 46), Vector2i(fi * fw, 0))
		strips["walk_side_left_strip"] = {
			"texture": ImageTexture.create_from_image(left_strip_img),
			"frames": cnt
		}

	# 骨骼 rig (支持显式声明或自动探测)
	var raw_rig: Dictionary = raw_spec.get("rig", {}) if raw_spec.get("rig", null) is Dictionary else {}
	var front_img: Image = clean_images["front"]
	var back_img: Image = clean_images.get("back", front_img)
	var rig_front: Vector3i = ValleyCharacterValidator.parse_rig_vec(raw_rig.get("front", null), front_img, false)
	var rig_back: Vector3i = ValleyCharacterValidator.parse_rig_vec(raw_rig.get("back", null), back_img, false)
	var rig_side_r: Vector3i = rig_front
	var rig_side_l: Vector3i = rig_front
	if has_dedicated_side:
		var side_r_img: Image = clean_images["side"]
		rig_side_r = ValleyCharacterValidator.parse_rig_vec(raw_rig.get("side", null), side_r_img, true)
		if clean_images.has("side_left"):
			rig_side_l = ValleyCharacterValidator.parse_rig_vec(raw_rig.get("side_left", null), clean_images["side_left"], true)
		else:
			var max_sx: int = maxi(0, side_r_img.get_width() - 5)
			var mir_lx: int = clampi(side_r_img.get_width() - 5 - rig_side_r.y, 0, max_sx)
			var mir_rx: int = clampi(side_r_img.get_width() - 5 - rig_side_r.x, 0, max_sx)
			rig_side_l = Vector3i(mir_lx, mir_rx, rig_side_r.z)
	var rig_diag_r: Vector3i = rig_front
	var rig_diag_l: Vector3i = rig_front
	if has_dedicated_diag:
		var diag_r_img: Image = clean_images["diag"]
		rig_diag_r = ValleyCharacterValidator.parse_rig_vec(raw_rig.get("diag", null), diag_r_img, false)
		if clean_images.has("diag_left"):
			rig_diag_l = ValleyCharacterValidator.parse_rig_vec(raw_rig.get("diag_left", null), clean_images["diag_left"], false)
		else:
			var max_dx: int = maxi(0, diag_r_img.get_width() - 5)
			rig_diag_l = Vector3i(clampi(diag_r_img.get_width() - 5 - rig_diag_r.y, 0, max_dx), clampi(diag_r_img.get_width() - 5 - rig_diag_r.x, 0, max_dx), rig_diag_r.z)

	# 动画节律、挂点、伞布与性格偏好归一化
	var anim_d: Dictionary = raw_spec.get("anim", {}) if raw_spec.get("anim", null) is Dictionary else {}
	var blink_offset: float = clampf(float(anim_d.get("blinkOffset", raw_spec.get("blink_offset", float(cid.hash() & 255) / 80.0))), 0.0, 10.0)
	var blink_period: float = clampf(float(anim_d.get("blinkPeriod", raw_spec.get("blink_period", 3.95))), 1.6, 9.0)
	var hand_side: int = -1 if int(raw_spec.get("hand_side", 1)) < 0 else 1

	var umb_ramp: String = String(raw_spec.get("umbrella_ramp", "fabric_coral")).strip_edges()
	if catalog != null and not catalog.ramp_rows.is_empty() and not catalog.ramp_rows.has(umb_ramp):
		umb_ramp = "fabric_coral"
	elif umb_ramp.is_empty():
		umb_ramp = "fabric_coral"

	var raw_anc: Dictionary = raw_spec.get("anchors", {}) if raw_spec.get("anchors", null) is Dictionary else {}
	var anchors: Dictionary = {
		"hand_front_m": _vec3_from_arr(raw_anc.get("hand_front_m", [0.52, 0.78, 0.28]), Vector3(0.52, 0.78, 0.28)),
		"hand_side_m": _vec3_from_arr(raw_anc.get("hand_side_m", [0.34, 0.78, 0.22]), Vector3(0.34, 0.78, 0.22)),
		"hand_sit_m": _vec3_from_arr(raw_anc.get("hand_sit_m", [0.48, 0.24, 0.56]), Vector3(0.48, 0.24, 0.56)),
		"head_top_row": clampi(int(raw_anc.get("head_top_row", 0)), 0, 14),
		"sit_hip_from_bottom_px": clampf(float(raw_anc.get("sit_hip_from_bottom_px", 7.0)), 4.0, 14.0)
	}

	var raw_persona: Dictionary = raw_spec.get("persona", {}) if raw_spec.get("persona", null) is Dictionary else {}
	var fav_roles: Array[String] = []
	if raw_persona.get("fav_roles", null) is Array:
		for rv in raw_persona["fav_roles"]:
			var rs: String = String(rv).strip_edges()
			if rs in ValleyCharacterValidator.VALID_ROLES and not fav_roles.has(rs):
				fav_roles.append(rs)
	if fav_roles.is_empty():
		fav_roles = ["rest_seat", "window_nature", "culinary_tea"]
	var drink_s: String = String(raw_persona.get("drink", "tea_cup")).strip_edges()
	if not (drink_s in ValleyCharacterValidator.VALID_DRINKS):
		drink_s = "tea_cup"

	var clean_spec: Dictionary = {
		"schema": ValleyCharacterValidator.SCHEMA_ID,
		"id": cid,
		"name": String(raw_spec.get("name", cid)),
		"shortLabel": String(raw_spec.get("shortLabel", raw_spec.get("short_label", cid))),
		"tier": int(val["tier"]),
		"source": source_layer,
		"is_guest_proxy": bool(raw_spec.get("is_guest_proxy", false)),
		"hasTail": bool(raw_spec.get("hasTail", false)),
		"hand_side": hand_side,
		"umbrella_ramp": umb_ramp,
		"has_dedicated_side": has_dedicated_side,
		"has_dedicated_diag": has_dedicated_diag,
		"has_asymmetric_side_left": has_asymmetric_side_left,
		"has_custom_sit": has_custom_sit,
		"anim": {
			"blinkOffset": blink_offset,
			"blinkPeriod": blink_period
		},
		"rig": {
			"front": [rig_front.x, rig_front.y, rig_front.z],
			"back": [rig_back.x, rig_back.y, rig_back.z],
			"side": [rig_side_r.x, rig_side_r.y, rig_side_r.z],
			"side_left": [rig_side_l.x, rig_side_l.y, rig_side_l.z],
			"diag": [rig_diag_r.x, rig_diag_r.y, rig_diag_r.z],
			"diag_left": [rig_diag_l.x, rig_diag_l.y, rig_diag_l.z]
		},
		"anchors": {
			"hand_front_m": [(anchors["hand_front_m"] as Vector3).x, (anchors["hand_front_m"] as Vector3).y, (anchors["hand_front_m"] as Vector3).z],
			"hand_side_m": [(anchors["hand_side_m"] as Vector3).x, (anchors["hand_side_m"] as Vector3).y, (anchors["hand_side_m"] as Vector3).z],
			"hand_sit_m": [(anchors["hand_sit_m"] as Vector3).x, (anchors["hand_sit_m"] as Vector3).y, (anchors["hand_sit_m"] as Vector3).z],
			"head_top_row": int(anchors["head_top_row"]),
			"sit_hip_from_bottom_px": float(anchors["sit_hip_from_bottom_px"])
		},
		"persona": {
			"fav_roles": fav_roles,
			"drink": drink_s,
			"habits": ((raw_spec.get("persona", {}) as Dictionary).get("habits", {}) as Dictionary).duplicate(true) if (raw_spec.get("persona", null) is Dictionary and (raw_spec.get("persona", {}) as Dictionary).get("habits", null) is Dictionary) else {}
		}
	}

	var appearance := CharacterMaker.read_spec(raw_spec)
	if not appearance.is_empty():
		clean_spec.merge(CharacterMaker.Wardrobe.split(appearance))

	ResidentStrideScript.register_character_rig(cid, rig_front, rig_back, rig_side_r, rig_side_l, rig_diag_r, rig_diag_l)

	return {
		"ok": true,
		"id": cid,
		"source": source_layer,
		"origin_path": origin_path,
		"tier": int(val["tier"]),
		"is_guest_proxy": bool(raw_spec.get("is_guest_proxy", false)),
		"pure_black_sanitized": black_fixed_total,
		"spec": clean_spec,
		"images": clean_images,
		"parts": raw_parts,
		"part_recipe": appearance,
		"textures": {
			"front": tex_front,
			"front_blink": tex_front_blink,
			"back": tex_back,
			"sit": tex_sit,
			"sit_blink": tex_sit_blink,
			"side_right": tex_side_right,
			"side_right_blink": tex_side_right_blink,
			"side_left": tex_side_left,
			"side_left_blink": tex_side_left_blink,
			"diag_right": tex_diag_right,
			"diag_right_blink": tex_diag_right_blink,
			"diag_left": tex_diag_left,
			"diag_left_blink": tex_diag_left_blink
		},
		"strips": strips,
		"anchors": anchors,
		"rig_vecs": {
			"front": rig_front,
			"back": rig_back,
			"side_right": rig_side_r,
			"side_left": rig_side_l,
			"diag_right": rig_diag_r,
			"diag_left": rig_diag_l
		},
		"validation": val
	}


static func _vec3_from_arr(v: Variant, def_v: Vector3) -> Vector3:
	if v is Vector3:
		return v
	if v is Array and (v as Array).size() >= 3:
		var a: Array = v
		return Vector3(
			clampf(float(a[0]), -2.0, 2.0),
			clampf(float(a[1]), -1.5, 3.5),
			clampf(float(a[2]), -2.0, 2.0)
		)
	return def_v


func _sync_all_rigs_to_stride() -> void:
	for layer_d in [_builtin_records, _user_records, _guest_records]:
		for cid in layer_d.keys():
			var rec: Dictionary = layer_d[cid]
			var rv: Dictionary = rec["rig_vecs"]
			ResidentStrideScript.register_character_rig(
				cid, rv["front"], rv["back"], rv["side_right"], rv["side_left"], rv.get("diag_right", rv["front"]), rv.get("diag_left", rv["front"])
			)


func has_character(char_id: String) -> bool:
	var cid: String = ValleyCharacterValidator.sanitize_char_id(char_id)
	return _guest_records.has(cid) or _user_records.has(cid) or _builtin_records.has(cid)


func is_builtin(char_id: String) -> bool:
	var cid: String = ValleyCharacterValidator.sanitize_char_id(char_id)
	return _builtin_records.has(cid) and not _user_records.has(cid) and not _guest_records.has(cid)


func get_character_record(char_id: String, fallback_to_default: bool = true) -> Dictionary:
	var cid: String = ValleyCharacterValidator.sanitize_char_id(char_id)
	if _guest_records.has(cid):
		return _guest_records[cid]
	if _user_records.has(cid):
		return _user_records[cid]
	if _builtin_records.has(cid):
		return _builtin_records[cid]
	if fallback_to_default and _builtin_records.has(default_active_id):
		return _builtin_records[default_active_id]
	return {}


func resolve_char_id_from_ref(ref_or_path: Variant) -> String:
	if ref_or_path is Dictionary:
		var d: Dictionary = ref_or_path
		if d.has("char_id") and not String(d["char_id"]).strip_edges().is_empty():
			return ValleyCharacterValidator.sanitize_char_id(String(d["char_id"]))
		if d.has("sprite"):
			return resolve_char_id_from_sprite_name(String(d["sprite"]))
	elif ref_or_path is String:
		return resolve_char_id_from_sprite_name(String(ref_or_path))
	return default_active_id


func resolve_char_id_from_sprite_name(sprite_path_or_id: String) -> String:
	var raw: String = sprite_path_or_id.strip_edges()
	var direct_id: String = ValleyCharacterValidator.sanitize_char_id(raw)
	if has_character(direct_id):
		return direct_id
	var base: String = raw.get_file().get_basename().to_lower()
	for suffix in ["_front_blink", "_sit_blink", "_side_left_blink", "_side_blink", "_front", "_back", "_sit", "_side_left", "_side", "_diag_left_blink", "_diag_blink", "_diag_left", "_diag"]:
		if base.ends_with(suffix):
			var stripped: String = ValleyCharacterValidator.sanitize_char_id(base.substr(0, base.length() - suffix.length()))
			if not stripped.is_empty():
				return stripped
	# 前缀匹配已注册角色 (长 ID 优先避免前缀误吞)
	var all_ids: Array[String] = list_character_ids()
	all_ids.sort_custom(func(a: String, b: String) -> bool: return a.length() > b.length())
	for cid in all_ids:
		if base == cid or base.begins_with(cid + "_"):
			return cid
	return ValleyCharacterValidator.sanitize_char_id(base) if not base.is_empty() else default_active_id


func get_persona_prefs(char_id: String) -> Dictionary:
	var rec: Dictionary = get_character_record(char_id, true)
	if not rec.is_empty() and rec.has("spec"):
		var p: Dictionary = (rec["spec"] as Dictionary).get("persona", {})
		if not p.is_empty():
			return p.duplicate(true)
	return {"fav_roles": ["rest_seat", "window_nature", "culinary_tea"], "drink": "tea_cup"}


func list_character_ids() -> Array[String]:
	var seen: Dictionary = {}
	var out: Array[String] = []
	for layer_d in [_builtin_records, _user_records, _guest_records]:
		for cid in layer_d.keys():
			if not seen.has(cid):
				seen[cid] = true
				out.append(String(cid))
	out.sort()
	return out


func list_catalog_summaries() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for cid in list_character_ids():
		var rec: Dictionary = get_character_record(cid, false)
		if rec.is_empty():
			continue
		var sp: Dictionary = (rec["spec"] as Dictionary).duplicate(true)
		sp["available_slots"] = (rec["images"] as Dictionary).keys()
		sp["strip_slots"] = (rec["strips"] as Dictionary).keys()
		out.append(sp)
	return out


func register_custom_from_directory(
	dir_path: String,
	persist_to_user: bool = false,
	is_guest: bool = false,
	auto_sanitize_black: bool = true
) -> Dictionary:
	if not ValleyCharacterValidator.is_safe_character_dir_path(dir_path):
		return {
			"ok": false,
			"reason": "unsafe_dir_path",
			"errors": ["Directory path '%s' must stay inside user://characters/ or res://assets/characters/ without '..'" % dir_path]
		}
	var spec_d: Dictionary = _read_dir_spec_or_infer(dir_path, dir_path.get_file())
	var images: Dictionary = collect_images_from_directory(spec_d, dir_path)
	return register_custom_from_images(spec_d, images, persist_to_user, is_guest, auto_sanitize_black)


func register_custom_from_b64_payload(
	raw_spec: Dictionary,
	textures_b64: Dictionary,
	persist_to_user: bool = false,
	is_guest: bool = false,
	auto_sanitize_black: bool = true
) -> Dictionary:
	var dec: Dictionary = decode_images_from_b64_dict(textures_b64)
	var dec_errs: Array = dec.get("decode_errors", [])
	if not dec_errs.is_empty():
		return {"ok": false, "errors": dec_errs}
	return register_custom_from_images(raw_spec, dec["images"], persist_to_user, is_guest, auto_sanitize_black)


func register_custom_from_images(
	raw_spec: Dictionary,
	images: Dictionary,
	persist_to_user: bool = false,
	is_guest: bool = false,
	auto_sanitize_black: bool = true,
	raw_parts: Dictionary = {}
) -> Dictionary:
	var source_layer: String = "guest" if is_guest else "user"
	var cid: String = ValleyCharacterValidator.sanitize_char_id(String(raw_spec.get("id", "")))
	var dest_dir: String = (USER_CHARS_DIR + "/" + cid) if (persist_to_user and not is_guest and not cid.is_empty()) else ""
	var rec: Dictionary = _assemble_validated_record(raw_spec, images, source_layer, dest_dir, auto_sanitize_black, raw_parts)
	if not bool(rec.get("ok", false)):
		return rec

	if is_guest:
		if _guest_records.size() >= MAX_GUEST_CHARACTERS and not _guest_records.has(cid):
			return {"ok": false, "errors": ["Guest character cap reached (%d)" % MAX_GUEST_CHARACTERS]}
		_guest_records[cid] = rec
	else:
		_user_records[cid] = rec
		if persist_to_user and not dest_dir.is_empty():
			_persist_record_to_disk(rec, dest_dir)
	_sync_all_rigs_to_stride()
	return {
		"ok": true,
		"char_id": cid,
		"source": source_layer,
		"tier": int(rec["tier"]),
		"pure_black_sanitized": int(rec["pure_black_sanitized"]),
		"spec": (rec["spec"] as Dictionary).duplicate(true)
	}


static func _persist_record_to_disk(rec: Dictionary, dest_dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dest_dir)
	var imgs: Dictionary = rec["images"]
	var assets_out: Dictionary = {}
	for slot_k in imgs.keys():
		var fn: String = "%s.png" % String(slot_k)
		(imgs[slot_k] as Image).save_png(dest_dir.path_join(fn))
		assets_out[String(slot_k)] = fn
	var sp_save: Dictionary = (rec["spec"] as Dictionary).duplicate(true)
	sp_save["assets"] = assets_out
	var f: FileAccess = FileAccess.open(dest_dir.path_join("character.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(sp_save, "  ", false) + "\n")
		f.close()


func export_character_for_bundle(char_id: String) -> Dictionary:
	var cid: String = ValleyCharacterValidator.sanitize_char_id(char_id)
	var rec: Dictionary = get_character_record(cid, false)
	if rec.is_empty() or String(rec.get("source", "")) == "builtin":
		return {}
	var imgs: Dictionary = rec["images"]
	var b64_map: Dictionary = {}
	for slot_k in imgs.keys():
		var buf: PackedByteArray = (imgs[slot_k] as Image).save_png_to_buffer()
		b64_map[String(slot_k)] = Marshalls.raw_to_base64(buf)
	var sp_clean: Dictionary = (rec["spec"] as Dictionary).duplicate(true)
	sp_clean.erase("source")
	sp_clean.erase("is_guest_proxy")
	return {
		"spec": sp_clean,
		"textures_b64": b64_map
	}


func clear_guest_characters() -> void:
	var removed_ids: Array = _guest_records.keys()
	_guest_records.clear()
	for cid in removed_ids:
		var s_id: String = String(cid)
		if not _user_records.has(s_id) and not _builtin_records.has(s_id):
			ResidentStrideScript.unregister_character_rig(s_id)
	_sync_all_rigs_to_stride()


func register_guest_proxy_character(missing_id: String, hint_meta: Dictionary = {}) -> String:
	## 为串门包中缺失或贴图损坏的未知角色动态合成 34x46 暖色旅人斗篷像素代理角色 (零纯黑、严格 46px 接地)
	var cid: String = ValleyCharacterValidator.sanitize_char_id(missing_id)
	if cid.is_empty():
		cid = "guest_traveler_proxy"
	if _guest_records.has(cid):
		return cid

	var cloak_palettes: Array[Array] = [
		[Color("#D97A5B"), Color("#B55B42"), Color("#F2A888"), "fabric_coral"],
		[Color("#5B9E94"), Color("#417870"), Color("#89C7BC"), "fabric_teal"],
		[Color("#D8A64E"), Color("#B08034"), Color("#F0C878"), "fabric_ochre"],
		[Color("#8D7BB8"), Color("#6B5A94"), Color("#B7A7DC"), "roof_lavender"]
	]
	var pal: Array = cloak_palettes[absi(cid.hash()) % cloak_palettes.size()]
	var c_mid: Color = pal[0]
	var c_dark: Color = pal[1]
	var c_light: Color = pal[2]
	var umb_r: String = String(pal[3])

	var imgs: Dictionary = _synthesize_traveler_cloak_sprites(c_mid, c_dark, c_light)
	var raw_spec: Dictionary = {
		"id": cid,
		"name": String(hint_meta.get("name", "访客旅人·" + cid.substr(0, mini(10, cid.length())))),
		"shortLabel": "旅人",
		"is_guest_proxy": true,
		"hand_side": 1,
		"umbrella_ramp": umb_r,
		"rig": {
			"front": [11, 18, 41],
			"back": [11, 18, 41],
			"side": [14, 14, 41]
		}
	}
	var rec: Dictionary = _assemble_validated_record(raw_spec, imgs, "guest", "", true)
	if bool(rec.get("ok", false)):
		_guest_records[cid] = rec
		_sync_all_rigs_to_stride()
		return cid
	return default_active_id


static func _synthesize_traveler_cloak_sprites(c_mid: Color, c_dark: Color, c_light: Color) -> Dictionary:
	var ink := Color("#422A2D")
	var skin := Color("#F6DFC8")
	var cheek := Color("#E8A58E")
	var boot := Color("#5A3E36")
	var scarf := Color("#F3EAD8")

	var front := _paint_traveler_frame(34, 46, ink, skin, cheek, boot, scarf, c_mid, c_dark, c_light, "front", false)
	var front_blink := _paint_traveler_frame(34, 46, ink, skin, cheek, boot, scarf, c_mid, c_dark, c_light, "front", true)
	var back := _paint_traveler_frame(34, 46, ink, skin, cheek, boot, scarf, c_mid, c_dark, c_light, "back", false)
	var side := _paint_traveler_frame(34, 46, ink, skin, cheek, boot, scarf, c_mid, c_dark, c_light, "side", false)
	var side_blink := _paint_traveler_frame(34, 46, ink, skin, cheek, boot, scarf, c_mid, c_dark, c_light, "side", true)
	var sit := _paint_traveler_frame(34, 46, ink, skin, cheek, boot, scarf, c_mid, c_dark, c_light, "sit", false)
	var sit_blink := _paint_traveler_frame(34, 46, ink, skin, cheek, boot, scarf, c_mid, c_dark, c_light, "sit", true)
	return {
		"front": front,
		"front_blink": front_blink,
		"back": back,
		"side": side,
		"side_blink": side_blink,
		"sit": sit,
		"sit_blink": sit_blink
	}


static func _paint_traveler_frame(
	w: int,
	h: int,
	ink: Color,
	skin: Color,
	cheek: Color,
	boot: Color,
	scarf: Color,
	c_mid: Color,
	c_dark: Color,
	c_light: Color,
	mode: String,
	blink: bool
) -> Image:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var cx: float = float(w - 1) * 0.5
	# 1. 兜帽与头部 (y = 0..23)
	for y in range(0, 24):
		var t: float = float(y) / 23.0
		var half_w: int = clampi(roundi(4.0 + sin(clampf(t * 1.15, 0.0, 1.0) * PI * 0.72) * 8.5), 3, 12)
		if y == 0:
			half_w = 3
		elif y == 1:
			half_w = 6
		var x0: int = roundi(cx) - half_w
		var x1: int = roundi(cx) + half_w
		for x in range(x0, x1 + 1):
			var is_border: bool = (x == x0 or x == x1 or y == 0 or y == 23)
			var col: Color = ink if is_border else (c_light if y < 6 else (c_dark if x > roundi(cx) + 4 else c_mid))
			img.set_pixel(x, y, col)

	if mode in ["front", "sit"]:
		for y in range(10, 22):
			for x in range(11, 23):
				img.set_pixel(x, y, skin)
		img.set_pixel(11, 18, cheek)
		img.set_pixel(22, 18, cheek)
		if blink:
			for x in [13, 14, 19, 20]:
				img.set_pixel(x, 16, ink)
		else:
			for y in [15, 16, 17]:
				img.set_pixel(13, y, ink)
				img.set_pixel(20, y, ink)
	elif mode == "side":
		for y in range(10, 22):
			for x in range(16, 25):
				if x < w - 2:
					img.set_pixel(x, y, skin)
		img.set_pixel(21, 18, cheek)
		if blink:
			img.set_pixel(20, 16, ink)
			img.set_pixel(21, 16, ink)
		else:
			for y in [15, 16, 17]:
				img.set_pixel(21, y, ink)

	# 2. 围巾与旅人斗篷躯干 (y = 23..40)
	for y in range(23, 27):
		for x in range(10, 24):
			img.set_pixel(x, y, ink if (x == 10 or x == 23) else scarf)
	for y in range(27, 41):
		var flare: int = (y - 27) / 4
		var x0: int = 9 - flare if mode != "side" else 11 - flare / 2
		var x1: int = 24 + flare if mode != "side" else 22 + flare / 2
		for x in range(x0, x1 + 1):
			var border: bool = (x == x0 or x == x1 or y == 40)
			img.set_pixel(x, y, ink if border else (c_dark if x > roundi(cx) + 2 else c_mid))

	# 3. 接地双靴 (y = 41..45，严格踩齐底行 y=45)
	if mode == "side":
		for y in range(41, 46):
			for x in range(14, 20):
				var b_edge: bool = (x == 14 or x == 19 or y == 45)
				img.set_pixel(x, y, ink if b_edge else boot)
	else:
		for bx_pair in [Vector2i(12, 15), Vector2i(18, 21)]:
			for y in range(41, 46):
				for x in range(bx_pair.x, bx_pair.y + 1):
					var b_edge: bool = (x == bx_pair.x or x == bx_pair.y or y == 45)
					img.set_pixel(x, y, ink if b_edge else boot)
	return img
