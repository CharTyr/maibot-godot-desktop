extends RefCounted
class_name ValleyPocketHudViews
## Pocket Mai v3 · 高分 HUD 视图子组件集
## 包含:
##   1. WorldBubbleOverlayControl : 同尺度 14px 高分像素世界聊天气泡 (防面部遮挡偏移 + 140ms 弹入动效)
##   2. RoomHeaderPillButton      : 左上角可点击房间铭牌键 (悬停微抬 + 直达当前户型图)
##   3. FloorplanCanvas           : 建筑测绘级平面户型图 (16px 暗格底纹 + 琥珀当前房高亮 + 采光窗洞 + 家具俯视地标 + 居民位置钉)
##   4. PostcardTicketControl     : 实景去黑边满幅明信片车票 + PostcardActionStubControl 虚线邮票收发票槽
##   5. CameraViewfinderOverlay   : 三分线取景器 (拍立得显影弹出时自动收起左下取景角标防撞)

const UI = preload("res://scripts/valley_pocket_ui_theme.gd")
const VP_W: float = 442.0
const VP_H: float = 278.0
const OUTDOOR_INDICES: Array[int] = [0, 4, 5, 6, 7, 9]


# =============================================================================
# 离屏房间快照智能去虚空黑边裁切器 (消除室内场景四周深色虚空留白，严守 pure_black_px == 0)
# =============================================================================
static func auto_crop_non_void_room_image(raw_img: Image, out_w: int = 204, out_h: int = 126) -> Image:
	if raw_img == null or raw_img.is_empty():
		return null
	var src := raw_img.duplicate() as Image
	if src.get_format() != Image.FORMAT_RGBA8:
		src.convert(Image.FORMAT_RGBA8)
	var sw := src.get_width()
	var sh := src.get_height()
	if sw < 16 or sh < 16:
		src.resize(out_w, out_h, Image.INTERPOLATE_NEAREST)
		for py0 in range(out_h):
			for px0 in range(out_w):
				var c0 := src.get_pixel(px0, py0)
				if c0.r8 < 38 and c0.g8 < 28 and c0.b8 < 26:
					src.set_pixel(px0, py0, Color("#3A2E2A").lerp(c0, 0.35))
		return src

	var corners: Array[Color] = [
		src.get_pixel(2, 2),
		src.get_pixel(sw - 3, 2),
		src.get_pixel(2, sh - 3),
		src.get_pixel(sw - 3, sh - 3)
	]
	var dark_corners := 0
	var bg_acc := Color(0, 0, 0, 0)
	for cc in corners:
		if maxi(cc.r8, maxi(cc.g8, cc.b8)) <= 62:
			dark_corners += 1
			bg_acc += cc

	var crop_rect := Rect2i(0, 0, sw, sh)
	if dark_corners >= 3:
		var bg_ref := bg_acc / float(dark_corners)
		var min_x := sw
		var min_y := sh
		var max_x := -1
		var max_y := -1
		var sum_x := 0.0
		var sum_y := 0.0
		var hit_cnt := 0
		var step := 2 if sw <= 600 else 4
		for py in range(0, sh, step):
			for px in range(0, sw, step):
				var c := src.get_pixel(px, py)
				var lum_max := maxi(c.r8, maxi(c.g8, c.b8))
				var diff := absf(c.r - bg_ref.r) + absf(c.g - bg_ref.g) + absf(c.b - bg_ref.b)
				if lum_max > 60 or diff > 0.14:
					if px < min_x:
						min_x = px
					if px > max_x:
						max_x = px
					if py < min_y:
						min_y = py
					if py > max_y:
						max_y = py
					sum_x += float(px)
					sum_y += float(py)
					hit_cnt += 1

		if hit_cnt > 40 and max_x > min_x + 32 and max_y > min_y + 24:
			var bw := float(max_x - min_x)
			var bh := float(max_y - min_y)
			# 收紧至房间暖光主体内部 76%..82% 画幅，彻底裁去等轴切面房壳四角外的斜三角暗色虚空
			var target_aspect := float(out_w) / maxf(float(out_h), 1.0)
			var inner_w := bw * 0.78
			var inner_h := bh * 0.78
			if inner_w / maxf(inner_h, 1.0) > target_aspect:
				inner_w = inner_h * target_aspect
			else:
				inner_h = inner_w / target_aspect
			inner_w = clampf(inner_w, float(sw) * 0.34, float(sw))
			inner_h = clampf(inner_h, float(sh) * 0.34, float(sh))

			var cx := sum_x / float(hit_cnt)
			var cy := (sum_y / float(hit_cnt)) * 0.55 + float(min_y + max_y) * 0.5 * 0.45
			var want_w := clampi(int(roundf(inner_w)), 1, sw)
			var want_h := clampi(int(roundf(inner_h)), 1, sh)
			var rx := clampi(int(roundf(cx - float(want_w) * 0.5)), 0, maxi(0, sw - want_w))
			var ry := clampi(int(roundf(cy - float(want_h) * 0.5)), 0, maxi(0, sh - want_h))
			var rw := clampi(want_w, 1, maxi(1, sw - rx))
			var rh := clampi(want_h, 1, maxi(1, sh - ry))
			crop_rect = Rect2i(rx, ry, rw, rh)

	var cropped := src.get_region(crop_rect)
	cropped.resize(out_w, out_h, Image.INTERPOLATE_NEAREST)

	# 暖调暗部安全托底，确保裁切边缘绝无纯黑像素 (pure_black_px == 0)
	for py2 in range(out_h):
		for px2 in range(out_w):
			var c2 := cropped.get_pixel(px2, py2)
			if c2.r8 < 38 and c2.g8 < 28 and c2.b8 < 26:
				cropped.set_pixel(px2, py2, Color("#3A2E2A").lerp(c2, 0.35))
	return cropped


# =============================================================================
# 1. 高分 HUD 同尺度世界聊天气泡层 (14px 像素字 + 防遮挡避让 + 140ms 弹入淡出)
# =============================================================================
class WorldBubbleOverlayControl extends Control:
	const KINSOKU_HEAD_FORBIDDEN: String = "。，！？、：；》）」』】”’…—～·.,!?;:)]}"
	const KINSOKU_TAIL_FORBIDDEN: String = "「『（【《“‘([{"
	const OFFSCREEN_CULL_MARGIN_PX: float = 80.0

	var hud: Control = null
	var suppressed_for_capture: bool = false
	var _anim_states: Dictionary = {} # char_id -> {pop: float, shift: Vector2, has_shift: bool, sig: String}
	var _bound_actor_ids: Dictionary = {}
	var _had_active_last_frame: bool = false
	var _last_delta: float = 0.016
	var last_placed_rects: Array[Rect2] = []
	var last_placed_by_char: Dictionary = {}

	func _init() -> void:
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR

	func _emote_icon_and_color(emote_id: String) -> Array:
		var e := emote_id.strip_edges().to_lower()
		match e:
			"heart", "love", "like":
				return ["heart", Color("#DE6650"), Color("#FFF7F3")]
			"music", "note", "sing":
				return ["music", Color("#4D918C"), Color("#F5FBFA")]
			"tea", "cup", "coffee", "food":
				return ["tea", Color("#B66E38"), Color("#FFFBF2")]
			"book", "read", "study":
				return ["book", Color("#4A6A80"), Color("#F7FAFC")]
			"leaf", "flower", "nature":
				return ["leaf", Color("#4C8A5B"), Color("#F6FBF5")]
			"check", "ok":
				return ["check", Color("#4C8A5B"), Color("#F6FBF5")]
			"question", "think":
				return ["question", Color("#4A6A80"), Color("#F6FAFD")]
			"alert", "exclamation", "tactical":
				return ["alert", Color("#C95B4B"), Color("#FFF7F4")]
			"sweat":
				return ["sweat", Color("#4E88A8"), Color("#F5FAFD")]
			"sparkle", "star", "idea", "happy":
				return ["sparkle", Color("#CF8B34"), Color("#FFFDF4")]
			"chat", "greet", "wave":
				return ["chat", Color("#6A7B5E"), Color("#FFFDF7")]
		if e.is_empty() or e == "none":
			return ["", UI.COL_LIGHT_TEXT, Color("#FFFDF7")]
		return ["sparkle", Color("#CF8B34"), Color("#FFFDF7")]

	func _world_to_hud(cam: Camera3D, world_p: Vector3, win_sz: Vector2) -> Vector2:
		var vp_pt := cam.unproject_position(world_p)
		if hud != null and hud.game != null and hud.game.has_method("sub_vp_to_screen"):
			return hud.game.call("sub_vp_to_screen", vp_pt)
		var vp := cam.get_viewport()
		var vp_sz := Vector2(vp.get_visible_rect().size) if vp != null else Vector2(VP_W, VP_H)
		if vp_sz.x <= 450.0 and vp_sz.y <= 286.0:
			return Vector2(
				((vp_pt.x - 1.0) / maxf(vp_sz.x - 2.0, 1.0)) * win_sz.x,
				((vp_pt.y - 1.0) / maxf(vp_sz.y - 2.0, 1.0)) * win_sz.y
			)
		return Vector2(
			(vp_pt.x / maxf(vp_sz.x, 1.0)) * win_sz.x,
			(vp_pt.y / maxf(vp_sz.y, 1.0)) * win_sz.y
		)

	func _wrap_pixel_lines(font: Font, text_s: String, fsize: int, max_w: float) -> PackedStringArray:
		var clean := text_s.replace("\r\n", " ").replace("\n", " ").replace("\r", " ").strip_edges()
		if clean.is_empty():
			return PackedStringArray()
		if font.get_string_size(clean, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x <= max_w:
			return PackedStringArray([clean])
		var lines := PackedStringArray()
		var cur := ""
		var consumed := 0
		var squeeze_limit := max_w + 14.0
		for i in range(clean.length()):
			var ch := clean.substr(i, 1)
			var cand := cur + ch
			if not cur.is_empty() and font.get_string_size(cand, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x > max_w:
				# Kinsoku: closing punctuation never wraps alone onto the start of a new line.
				if ch in KINSOKU_HEAD_FORBIDDEN:
					if font.get_string_size(cand, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x <= squeeze_limit:
						cur = cand
						continue
					if cur.length() >= 2:
						var split_h := cur.length() - 1
						while split_h > 1 and cur.substr(split_h, 1) in KINSOKU_HEAD_FORBIDDEN:
							split_h -= 1
						var head_keep := cur.substr(0, split_h)
						var carry_h := cur.substr(split_h)
						lines.append(head_keep)
						consumed += head_keep.length()
						cur = carry_h + ch
						if lines.size() >= 2:
							break
						continue
				# Kinsoku: opening quotes never hang orphaned at the end of a line.
				var split_t := cur.length()
				while split_t > 1 and cur.substr(split_t - 1, 1) in KINSOKU_TAIL_FORBIDDEN:
					split_t -= 1
				if split_t < cur.length():
					var head_t := cur.substr(0, split_t)
					var carry_t := cur.substr(split_t)
					lines.append(head_t)
					consumed += head_t.length()
					cur = carry_t + ch
				else:
					lines.append(cur)
					consumed += cur.length()
					cur = ch
				if lines.size() >= 2:
					break
			else:
				cur = cand
		if not cur.is_empty() and lines.size() < 2:
			lines.append(cur)
			consumed += cur.length()
		if lines.size() == 2 and consumed < clean.length():
			var l1 := lines[1]
			while l1.length() > 0 and (
				font.get_string_size(l1 + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x > max_w
				or l1.substr(l1.length() - 1, 1) in KINSOKU_TAIL_FORBIDDEN
			):
				l1 = l1.substr(0, l1.length() - 1)
			lines[1] = (l1 + "…") if not l1.is_empty() else "…"
		return lines

	func _collect_open_ui_obstacles() -> Array[Rect2]:
		var obstacles: Array[Rect2] = []
		if hud == null:
			return obstacles
		if (hud.get("is_resident_card_open") == true):
			var rc := hud.get("resident_card") as Control
			if rc != null and is_instance_valid(rc) and rc.visible:
				obstacles.append(rc.get_rect().grow(6.0))
		var pc := hud.get("polaroid_card") as Control
		if pc != null and is_instance_valid(pc) and pc.visible:
			obstacles.append(pc.get_rect().grow(4.0))
		var wb := hud.get("workbench") as Control
		if wb != null and (wb.get("is_open") == true):
			var cp := wb.get("context_pill") as Control
			if cp != null and is_instance_valid(cp) and cp.visible:
				obstacles.append(cp.get_rect().grow(4.0))
			var bp := wb.get("bottom_panel") as Control
			if bp != null and is_instance_valid(bp) and bp.visible:
				obstacles.append(bp.get_rect().grow(4.0))
		return obstacles

	func _on_actor_bubble_changed(cid: String, emote_s: String, text_s: String, is_shown: bool) -> void:
		if is_shown:
			_anim_states[cid] = {
				"pop": 0.01,
				"shift": Vector2.ZERO,
				"has_shift": false,
				"sig": emote_s + "|" + text_s
			}
		else:
			_anim_states.erase(cid)
		queue_redraw()

	func _process(delta: float) -> void:
		_last_delta = clampf(delta, 0.001, 0.1)
		if hud == null:
			return
		var loader: ValleySceneLoader = hud.get("scene_loader") as ValleySceneLoader
		if loader == null:
			return
		var has_active := false
		var needs_redraw := false
		var live_cids: Dictionary = {}
		var live_iids: Dictionary = {}
		for act in loader.resident_actors:
			if not is_instance_valid(act):
				continue
			live_cids[act.char_id] = true
			if not act.hud_bubble_delegate:
				act.set_hud_bubble_delegate(true)
			var iid := act.get_instance_id()
			live_iids[iid] = true
			if not _bound_actor_ids.has(iid):
				_bound_actor_ids[iid] = true
				if not act.bubble_changed.is_connected(_on_actor_bubble_changed):
					act.bubble_changed.connect(_on_actor_bubble_changed)
			if not act.active_bubble_info.is_empty() and act.bubble_mi != null and act.bubble_mi.visible:
				has_active = true
				var cid := act.char_id
				var full_t := String(act.active_bubble_info.get("full_text", act.active_bubble_info.get("text", "")))
				var sig := String(act.active_bubble_info.get("emote", "")) + "|" + full_t
				var st: Dictionary = _anim_states.get(cid, {"pop": 0.01, "shift": Vector2.ZERO, "has_shift": false, "sig": sig})
				if String(st.get("sig", "")) != sig:
					st["pop"] = 0.01
					st["has_shift"] = false
					st["sig"] = sig
				var cur_p := float(st.get("pop", 1.0))
				if cur_p < 1.0:
					cur_p = minf(1.0, cur_p + delta / 0.14)
					st["pop"] = cur_p
				_anim_states[cid] = st
				needs_redraw = true
		if _bound_actor_ids.size() > live_iids.size():
			_bound_actor_ids = live_iids
		if _anim_states.size() > live_cids.size():
			for k_cid in _anim_states.keys():
				if not live_cids.has(k_cid):
					_anim_states.erase(k_cid)
		if has_active or needs_redraw or _had_active_last_frame:
			queue_redraw()
		_had_active_last_frame = has_active

	func _draw() -> void:
		last_placed_rects.clear()
		last_placed_by_char.clear()
		if suppressed_for_capture or hud == null:
			return
		var wb: Control = hud.get("workbench") as Control
		if wb != null and (wb.get("is_open") == true) and (wb.get("is_topology_mode") == true):
			return
		var game_c: Control = hud.get("game") as Control
		var loader: ValleySceneLoader = hud.get("scene_loader") as ValleySceneLoader
		if game_c == null or loader == null:
			return
		var cam: Camera3D = game_c.get("pixel_cam") as Camera3D
		var font := UI.get_pixel_font()
		if cam == null or font == null:
			return

		var win_sz := size
		if win_sz.x < 64.0 or win_sz.y < 64.0:
			return

		var base_ortho: float = 17.375
		if hud.has_method("_resolve_base_ortho_size"):
			base_ortho = float(hud.call("_resolve_base_ortho_size"))
		elif game_c.get("base_ortho_size") != null:
			base_ortho = float(game_c.get("base_ortho_size"))
		var zoom_scale: float = clampf(base_ortho / maxf(0.1, cam.size), 0.5, 3.0)
		var ui_obstacles: Array[Rect2] = _collect_open_ui_obstacles()

		# 1. 采集同屏可见角色的面部/躯干屏幕保护框（随实时正交变焦等比缩放），并剔除屏外角色避免边缘幽灵气泡
		var face_guards: Array[Dictionary] = []
		var speakers: Array[ValleyResidentActor] = []
		for act in loader.resident_actors:
			if not is_instance_valid(act):
				continue
			var head_y := 2.15 if act.is_seated_or_seating() else 2.75
			var head_sp := _world_to_hud(cam, act.global_position + Vector3(0.0, head_y, 0.0), win_sz)
			var torso_sp := _world_to_hud(cam, act.global_position + Vector3(0.0, 0.95, 0.0), win_sz)
			var min_vis_y := minf(head_sp.y, torso_sp.y)
			var max_vis_y := maxf(head_sp.y, torso_sp.y)
			if (
				head_sp.x < -OFFSCREEN_CULL_MARGIN_PX
				or head_sp.x > win_sz.x + OFFSCREEN_CULL_MARGIN_PX
				or max_vis_y < -OFFSCREEN_CULL_MARGIN_PX
				or min_vis_y > win_sz.y + OFFSCREEN_CULL_MARGIN_PX
			):
				continue
			var face_half_w := 25.0 * zoom_scale
			var face_top_pad := 6.0 * zoom_scale
			var fh := clampf(absf(torso_sp.y - head_sp.y) + 18.0 * zoom_scale, 44.0 * zoom_scale, 96.0 * zoom_scale)
			face_guards.append({
				"cid": act.char_id,
				"rect": Rect2(Vector2(head_sp.x - face_half_w, head_sp.y - face_top_pad), Vector2(face_half_w * 2.0, fh))
			})
			if act.equipped_prop_id in ["umbrella", "rain_umbrella"]:
				var umb_y_off := -0.45 if act.is_seated_or_seating() else 0.0
				var umb_top := _world_to_hud(cam, act.global_position + Vector3(0.0, 3.82 + umb_y_off, 0.0), win_sz)
				var umb_rim := _world_to_hud(cam, act.global_position + Vector3(0.0, 2.82 + umb_y_off, 0.0), win_sz)
				var umb_half_w := 56.0 * zoom_scale
				var umb_top_pad := 4.0 * zoom_scale
				var umb_h := clampf(absf(umb_rim.y - umb_top.y) + 12.0 * zoom_scale, 34.0 * zoom_scale, 84.0 * zoom_scale)
				face_guards.append({
					"cid": act.char_id,
					"rect": Rect2(Vector2(umb_top.x - umb_half_w, umb_top.y - umb_top_pad), Vector2(umb_half_w * 2.0, umb_h))
				})
			if not act.active_bubble_info.is_empty() and act.bubble_mi != null and act.bubble_mi.visible:
				speakers.append(act)

		if speakers.is_empty():
			return

		# 按屏幕 X 从左到右稳定排序，避免双人对话气泡交叉抢位
		speakers.sort_custom(func(a: ValleyResidentActor, b: ValleyResidentActor) -> bool:
			var ax := _world_to_hud(cam, a.global_position, win_sz).x
			var bx := _world_to_hud(cam, b.global_position, win_sz).x
			if absf(ax - bx) > 2.0:
				return ax < bx
			return a.char_id < b.char_id
		)

		var placed_bubbles: Array[Rect2] = []
		var is_compact: bool = win_sz.x <= 760.0 or win_sz.y <= 480.0
		var is_quiet: bool = hud != null and hud.get("is_companion_quiet") == true
		var is_cam_m: bool = hud != null and hud.get("is_camera_mode") == true
		var top_safe_y := 24.0 if (is_quiet or is_cam_m) else (42.0 if is_compact else 64.0)
		var bot_safe_y := (win_sz.y - 12.0) if is_quiet else ((win_sz.y - 44.0) if is_compact else (win_sz.y - 76.0))
		var wrap_max_w := 116.0 if is_compact else 152.0
		var side_margin := 10.0 if is_compact else 14.0

		for act in speakers:
			var info: Dictionary = act.active_bubble_info
			var emote_s := String(info.get("emote", ""))
			var emote_l := emote_s.strip_edges().to_lower()
			var is_wish_bubble: bool = (String(info.get("kind", "")) == "wish") or emote_l.begins_with("wish:")
			var wish_icon_id: String = emote_l.substr(5) if emote_l.begins_with("wish:") else emote_l
			var text_s := "" if is_wish_bubble else String(info.get("full_text", info.get("text", ""))).strip_edges()
			var em_meta := _emote_icon_and_color(wish_icon_id if is_wish_bubble else emote_s)
			var em_icon := wish_icon_id if is_wish_bubble else String(em_meta[0])
			var em_col: Color = em_meta[1]
			var fill_col: Color = em_meta[2]
			if is_wish_bubble:
				match wish_icon_id:
					"lamp": em_col = Color("#C8842E")
					"soup": em_col = Color("#C46843")
					"fire": em_col = Color("#D96B43")
					"seat": em_col = Color("#5E8266")
					"fish": em_col = Color("#4D8A8C")
					"sparkle": em_col = Color("#C68B34")
					_: em_col = Color("#C68B34")

			var fsize := 12
			var is_bang_badge: bool = (not is_wish_bubble) and ((text_s == "!") or (emote_l == "alert" and text_s.is_empty()))
			var lines := PackedStringArray()
			var has_icon := not em_icon.is_empty()
			var pad_x := 10.0
			var pad_y := 6.0
			var icon_span := 0.0
			var line_h := 16.0
			var box_w := 30.0
			var box_h := 26.0
			if is_wish_bubble:
				has_icon = true
				box_w = 26.0 if is_compact else 32.0
				box_h = 24.0 if is_compact else 28.0
			elif is_bang_badge:
				has_icon = false
				box_w = 30.0
				box_h = 26.0
			else:
				lines = _wrap_pixel_lines(font, text_s, fsize, wrap_max_w)
				var text_w := 0.0
				for ln in lines:
					text_w = maxf(text_w, font.get_string_size(ln, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x)
				icon_span = (16.0 if lines.size() > 0 else 14.0) if has_icon else 0.0
				var max_box_w := 148.0 if is_compact else 204.0
				box_w = roundf(clampf(pad_x * 2.0 + icon_span + text_w, 34.0, max_box_w))
				if int(box_w) % 2 == 1:
					box_w += 1.0
				var content_h := maxf(14.0, float(maxi(1, lines.size())) * line_h)
				box_h = roundf(pad_y * 2.0 + content_h)
				if int(box_h) % 2 == 1:
					box_h += 1.0

			var crown_y := maxf(2.05, act._bubble_base_y - 0.14)
			var anchor_sp := _world_to_hud(cam, act.global_position + Vector3(0.0, crown_y, 0.0), win_sz)
			var wish_side_sign: float = 1.0 if (anchor_sp.x < win_sz.x * 0.72) else -1.0
			var base_pos := Vector2(anchor_sp.x - box_w * 0.5, anchor_sp.y - box_h - 9.0 * zoom_scale)
			if is_wish_bubble:
				var tx_off := (14.0 if is_compact else 18.0) * wish_side_sign
				var ty_off := (11.0 if is_compact else 13.0) * zoom_scale
				base_pos = Vector2(roundf(anchor_sp.x - box_w * 0.5 + tx_off), roundf(anchor_sp.y - box_h - ty_off))
			var tail_pad_h := 10.0 if is_wish_bubble else 7.0
			var near_top_edge: bool = base_pos.y < top_safe_y + 4.0
			var side_tail_dir: int = 0 # 0 = bottom tail, -1 = bubble on right (tail on left), 1 = bubble on left (tail on right)

			# 防遮挡求解：多梯级水平/垂直偏移 + 顶部贴边自动切左右侧挂尾标 + 已放置气泡避让
			var x_offsets: Array[float] = [0.0, -42.0, 42.0, -84.0, 84.0, -128.0, 128.0, -176.0, 176.0, 224.0, -224.0]
			var y_offsets: Array[float] = [0.0, -22.0, -44.0, -68.0, -96.0, -128.0, -162.0, -198.0, 16.0, 38.0]
			if near_top_edge:
				var face_clear_x := 28.0 * zoom_scale
				x_offsets.insert(0, (anchor_sp.x + face_clear_x) - base_pos.x)
				x_offsets.insert(1, (anchor_sp.x - face_clear_x - box_w) - base_pos.x)
				y_offsets.insert(0, maxf(top_safe_y, anchor_sp.y - box_h * 0.5) - base_pos.y)
			for pb_prev in placed_bubbles:
				y_offsets.append((pb_prev.position.y - box_h - 14.0) - base_pos.y)
				x_offsets.append((pb_prev.end.x + 8.0) - base_pos.x)
				x_offsets.append((pb_prev.position.x - box_w - 8.0) - base_pos.x)
			for fg_prev in face_guards:
				var fg_r0: Rect2 = fg_prev["rect"]
				if absf(fg_r0.get_center().x - anchor_sp.x) <= box_w + 48.0 * zoom_scale:
					y_offsets.append((fg_r0.position.y - box_h - 10.0) - base_pos.y)
					x_offsets.append((fg_r0.position.x - box_w - 8.0) - base_pos.x)
					x_offsets.append((fg_r0.end.x + 8.0) - base_pos.x)
			for obs_r0 in ui_obstacles:
				x_offsets.append((obs_r0.position.x - box_w - 8.0) - base_pos.x)
				x_offsets.append((obs_r0.end.x + 8.0) - base_pos.x)
				y_offsets.append((obs_r0.position.y - box_h - 10.0) - base_pos.y)
				y_offsets.append((obs_r0.end.y + 8.0) - base_pos.y)

			var best_shift := Vector2.ZERO
			var best_pen := 1e12

			for dy in y_offsets:
				for dx in x_offsets:
					var cand_x := roundf(clampf(base_pos.x + dx, side_margin, maxf(side_margin, win_sz.x - box_w - side_margin)))
					var cand_y := roundf(clampf(base_pos.y + dy, top_safe_y, maxf(top_safe_y, bot_safe_y - box_h - 7.0)))
					var cand_r := Rect2(Vector2(cand_x, cand_y), Vector2(box_w, box_h + 7.0))
					var eff_dx := cand_x - base_pos.x
					var eff_dy := cand_y - base_pos.y
					var pen := absf(eff_dx) * 0.45 + absf(eff_dy) * 0.75

					for fg in face_guards:
						var fg_r: Rect2 = fg["rect"]
						if cand_r.intersects(fg_r):
							var inter := cand_r.intersection(fg_r)
							var w_mult := 1.4 if String(fg["cid"]) == act.char_id else 4.5
							pen += (4000.0 + inter.size.x * inter.size.y * 2.0) * w_mult

					for obs_r in ui_obstacles:
						if cand_r.intersects(obs_r):
							var o_inter := cand_r.intersection(obs_r)
							pen += 12000.0 + o_inter.size.x * o_inter.size.y * 6.0

					for pb in placed_bubbles:
						var grow_pb := pb.grow(4.0)
						if cand_r.intersects(grow_pb):
							var b_inter := cand_r.intersection(grow_pb)
							pen += 1000000.0 + b_inter.size.x * b_inter.size.y * 50.0

					if pen < best_pen:
						best_pen = pen
						best_shift = Vector2(eff_dx, eff_dy)

			var st_d: Dictionary = _anim_states.get(act.char_id, {"pop": 1.0, "shift": best_shift, "has_shift": false})
			var smooth_shift := best_shift
			if bool(st_d.get("has_shift", false)):
				var prev_shift: Vector2 = st_d.get("shift", best_shift)
				smooth_shift = prev_shift.lerp(best_shift, 1.0 - exp(-18.0 * _last_delta))
				if smooth_shift.distance_to(best_shift) < 1.25:
					smooth_shift = best_shift
			st_d["shift"] = smooth_shift
			st_d["has_shift"] = true
			_anim_states[act.char_id] = st_d

			var final_pos := Vector2(
				clampf(roundf(base_pos.x + smooth_shift.x), side_margin, maxf(side_margin, win_sz.x - box_w - side_margin)),
				clampf(roundf(base_pos.y + smooth_shift.y), top_safe_y, maxf(top_safe_y, bot_safe_y - box_h - tail_pad_h))
			)
			var final_rect := Rect2(final_pos, Vector2(box_w, box_h))
			var full_bubble_rect := Rect2(final_pos, Vector2(box_w, box_h + tail_pad_h))
			placed_bubbles.append(full_bubble_rect)
			last_placed_rects.append(full_bubble_rect)
			last_placed_by_char[act.char_id] = full_bubble_rect

			# Determine side-mounted tail when positioned beside head near top safe zone
			if final_rect.end.y > anchor_sp.y - 4.0:
				if final_rect.position.x >= anchor_sp.x + 8.0:
					side_tail_dir = -1
				elif final_rect.end.x <= anchor_sp.x - 8.0:
					side_tail_dir = 1

			if is_wish_bubble:
				# Stage 8 Pillar 2: Soft stepped cloud thought-bubble with 2 detached thought dots & integer +-1px bob
				var w_alpha := clampf(float(st_d.get("pop", 1.0)), 0.0, 1.0)
				var bob_y := roundf(sin(float(Time.get_ticks_msec()) * 0.0026 + float(absi(act.char_id.hash()) % 17)) * 1.0)
				var wrx := roundf(final_rect.position.x)
				var wry := roundf(final_rect.position.y + bob_y)
				var wrw := final_rect.size.x
				var wrh := final_rect.size.y
				var is_warm_wish: bool = (wish_icon_id in ["lamp", "soup", "fire"])
				var bc_raw: Color = Color("#7A5A43") if is_warm_wish else Color("#636E5B")
				var cu_raw: Color = Color("#F6EAD9") if is_warm_wish else Color("#E8F0E6")
				var border_c := Color(bc_raw.r, bc_raw.g, bc_raw.b, w_alpha)
				var cushion_c := Color(cu_raw.r, cu_raw.g, cu_raw.b, w_alpha)
				var fill_c := Color(1.0, 0.992, 0.969, w_alpha) # #FFFDF7
				var drop_c := Color(0.24, 0.18, 0.16, 0.14 * w_alpha)

				# Subtle warm shadow + cloud arches + side ears
				draw_rect(Rect2(wrx + 4, wry + 3, wrw - 8, wrh), drop_c, true)
				draw_rect(Rect2(wrx + 6, wry - 2, wrw - 12, wrh + 4), border_c, true)
				draw_rect(Rect2(wrx + 2, wry, wrw - 4, wrh), border_c, true)
				draw_rect(Rect2(wrx, wry + 4, wrw, wrh - 8), border_c, true)
				draw_rect(Rect2(wrx - 2, wry + 7, wrw + 4, wrh - 14), border_c, true)

				# Inner milk-cream cloud body + 2px semantic bottom cushion
				draw_rect(Rect2(wrx + 6, wry, wrw - 12, wrh), fill_c, true)
				draw_rect(Rect2(wrx + 2, wry + 2, wrw - 4, wrh - 4), fill_c, true)
				draw_rect(Rect2(wrx, wry + 7, wrw, wrh - 14), fill_c, true)
				draw_rect(Rect2(wrx + 4, wry + wrh - 4, wrw - 8, 2), cushion_c, true)

				# 2 detached pixel thought-trail dots (bottom or side-mounted)
				if side_tail_dir == -1:
					var mid_y := roundf(wry + wrh * 0.5)
					draw_rect(Rect2(wrx - 7, mid_y, 4, 4), border_c, true)
					draw_rect(Rect2(wrx - 6, mid_y + 1, 2, 2), fill_c, true)
					draw_rect(Rect2(wrx - 11, mid_y + 3, 2, 2), border_c, true)
				elif side_tail_dir == 1:
					var r_ex := wrx + wrw
					var mid_y2 := roundf(wry + wrh * 0.5)
					draw_rect(Rect2(r_ex + 3, mid_y2, 4, 4), border_c, true)
					draw_rect(Rect2(r_ex + 4, mid_y2 + 1, 2, 2), fill_c, true)
					draw_rect(Rect2(r_ex + 9, mid_y2 + 3, 2, 2), border_c, true)
				else:
					var d_tx := roundf(clampf(anchor_sp.x, wrx + 8.0, wrx + wrw - 8.0))
					var d_sign := 1.0 if (d_tx > anchor_sp.x) else -1.0
					draw_rect(Rect2(d_tx - 2, wry + wrh + 3, 4, 4), border_c, true)
					draw_rect(Rect2(d_tx - 1, wry + wrh + 4, 2, 2), fill_c, true)
					draw_rect(Rect2(d_tx - 1 - 4 * d_sign, wry + wrh + 8, 2, 2), border_c, true)

				# Crisp 1x 12x12 centered wish icon
				var w_ic_tex := UI.get_icon(em_icon, Color(em_col.r, em_col.g, em_col.b, w_alpha), 12)
				if w_ic_tex != null:
					draw_texture(w_ic_tex, Vector2(roundf(wrx + (wrw - 12.0) * 0.5), roundf(wry + (wrh - 12.0) * 0.5)))
				continue

			# 140ms 柔和背弹插值 (0 -> 1.04 -> 1.0)
			var raw_t := clampf(float(st_d.get("pop", 1.0)), 0.0, 1.0)
			var alpha := clampf(raw_t * 1.35, 0.0, 1.0)
			var s_back := 1.0
			if raw_t < 1.0:
				var c1 := 1.55
				var c3 := c1 + 1.0
				var tm1 := raw_t - 1.0
				s_back = 1.0 + c3 * tm1 * tm1 * tm1 + c1 * tm1 * tm1
				s_back = clampf(s_back, 0.72, 1.05)

			var tail_tip_x := clampf(roundf(anchor_sp.x), final_rect.position.x + 11.0, final_rect.end.x - 11.0)
			var pivot := Vector2(tail_tip_x, final_rect.end.y + 6.0)
			if side_tail_dir == -1:
				pivot = Vector2(final_rect.position.x - 5.0, clampf(roundf(anchor_sp.y), final_rect.position.y + 8.0, final_rect.end.y - 8.0))
			elif side_tail_dir == 1:
				pivot = Vector2(final_rect.end.x + 5.0, clampf(roundf(anchor_sp.y), final_rect.position.y + 8.0, final_rect.end.y - 8.0))
			draw_set_transform(pivot, 0.0, Vector2(s_back, s_back))

			var rx := roundf(final_rect.position.x - pivot.x)
			var ry := roundf(final_rect.position.y - pivot.y)
			var rw := final_rect.size.x
			var rh := final_rect.size.y
			var ink := Color(UI.COL_INK.r, UI.COL_INK.g, UI.COL_INK.b, alpha)
			var bg := Color(fill_col.r, fill_col.g, fill_col.b, alpha)
			var hi := Color(1.0, 1.0, 1.0, 0.92 * alpha)
			var bev := Color(0.89, 0.85, 0.77, alpha)
			var drop := Color(0.20, 0.14, 0.14, 0.20 * alpha)

			# 暖调投影 + 双层 2px 阶梯像素圆角气泡框
			draw_rect(Rect2(rx + 3, ry + 3, rw - 6, rh), drop, true)
			draw_rect(Rect2(rx + 2, ry, rw - 4, rh), ink, true)
			draw_rect(Rect2(rx, ry + 2, rw, rh - 4), ink, true)
			draw_rect(Rect2(rx + 2, ry + 2, rw - 4, rh - 4), bg, true)
			draw_rect(Rect2(rx + 4, ry + 2, rw - 8, 2), hi, true)
			draw_rect(Rect2(rx + 4, ry + rh - 4, rw - 8, 2), bev, true)

			# 阶梯像素小尖角尾巴 (底部或左右侧挂)
			if side_tail_dir == -1:
				var lx := rx
				draw_rect(Rect2(lx, -5, 2, 10), bg, true)
				draw_rect(Rect2(lx - 2, -5, 2, 10), ink, true)
				draw_rect(Rect2(lx - 2, -3, 2, 6), bg, true)
				draw_rect(Rect2(lx - 4, -3, 2, 6), ink, true)
				draw_rect(Rect2(lx - 4, -1, 2, 2), bg, true)
				draw_rect(Rect2(lx - 6, -1, 2, 2), ink, true)
			elif side_tail_dir == 1:
				var r_edge := rx + rw
				draw_rect(Rect2(r_edge - 2, -5, 2, 10), bg, true)
				draw_rect(Rect2(r_edge, -5, 2, 10), ink, true)
				draw_rect(Rect2(r_edge, -3, 2, 6), bg, true)
				draw_rect(Rect2(r_edge + 2, -3, 2, 6), ink, true)
				draw_rect(Rect2(r_edge + 2, -1, 2, 2), bg, true)
				draw_rect(Rect2(r_edge + 4, -1, 2, 2), ink, true)
			else:
				var tx := 0.0
				var ty := ry + rh
				draw_rect(Rect2(tx - 5, ty - 2, 10, 2), bg, true)
				draw_rect(Rect2(tx - 5, ty, 10, 2), ink, true)
				draw_rect(Rect2(tx - 3, ty, 6, 2), bg, true)
				draw_rect(Rect2(tx - 3, ty + 2, 6, 2), ink, true)
				draw_rect(Rect2(tx - 1, ty + 2, 2, 2), bg, true)
				draw_rect(Rect2(tx - 1, ty + 4, 2, 2), ink, true)

			if is_bang_badge:
				var bang_col := Color(Color("#C95B4B").r, Color("#C95B4B").g, Color("#C95B4B").b, alpha)
				var bx0 := roundf(rx + rw * 0.5 - 2.0)
				var by0 := roundf(ry + 5.0)
				draw_rect(Rect2(bx0, by0, 4.0, 9.0), bang_col, true)
				draw_rect(Rect2(bx0, by0 + 11.0, 4.0, 4.0), bang_col, true)
			else:
				var content_x := rx + pad_x
				if has_icon:
					var ic_tex := UI.get_icon(em_icon, Color(em_col.r, em_col.g, em_col.b, alpha), 12)
					if ic_tex != null:
						draw_texture(ic_tex, Vector2(roundf(content_x), roundf(ry + (rh - 12.0) * 0.5)))
					content_x += icon_span

				var text_col := Color(UI.COL_LIGHT_TEXT.r, UI.COL_LIGHT_TEXT.g, UI.COL_LIGHT_TEXT.b, alpha)
				var asc := font.get_ascent(fsize)
				for li in range(lines.size()):
					var ly := roundf(ry + pad_y + float(li) * line_h + asc - 1.0)
					draw_string(font, Vector2(roundf(content_x), ly), lines[li], HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, text_col)

			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


# =============================================================================
# 2. 日常左上房间铭牌胶囊键 (点击直开建筑平面户型图并自动定位) + 基础小控件
# =============================================================================
class RoomHeaderPillButton extends Button:
	var icon_rect: TextureRect
	var title_lbl: Label
	var pin_rect: TextureRect
	var _hovered: bool = false

	func _init() -> void:
		flat = true
		focus_mode = Control.FOCUS_NONE
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		tooltip_text = "查看当前建筑户型图"
		custom_minimum_size = Vector2(108, 30)
		var empty_s := StyleBoxEmpty.new()
		for st in ["normal", "hover", "pressed", "focus"]:
			add_theme_stylebox_override(st, empty_s)

		var hbox := HBoxContainer.new()
		hbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		hbox.add_theme_constant_override("separation", 6)
		hbox.alignment = BoxContainer.ALIGNMENT_CENTER
		hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(hbox)

		var pad_l := Control.new()
		pad_l.custom_minimum_size = Vector2(4, 0)
		pad_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hbox.add_child(pad_l)

		icon_rect = TextureRect.new()
		icon_rect.custom_minimum_size = Vector2(24, 24)
		icon_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon_rect.texture = UI.get_icon("home", UI.COL_LIGHT_TEXT, 24)
		icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hbox.add_child(icon_rect)

		title_lbl = UI.make_label("山谷", UI.COL_LIGHT_TEXT, 12)
		title_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hbox.add_child(title_lbl)

		pin_rect = TextureRect.new()
		pin_rect.custom_minimum_size = Vector2(12, 12)
		pin_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		pin_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pin_rect.texture = UI.get_icon("pin", UI.COL_CORAL, 12)
		pin_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hbox.add_child(pin_rect)

		var pad_r := Control.new()
		pad_r.custom_minimum_size = Vector2(4, 0)
		pad_r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hbox.add_child(pad_r)

		resized.connect(_sync_min_width)
		mouse_entered.connect(func() -> void:
			_hovered = true
			UI.play_sfx("hover", self)
			queue_redraw()
		)
		mouse_exited.connect(func() -> void:
			_hovered = false
			queue_redraw()
		)

	func refresh_min_size() -> void:
		var f := UI.get_pixel_font()
		var tw := f.get_string_size(title_lbl.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x if f != null else 56.0
		custom_minimum_size = Vector2(roundf(tw + 62.0), 30.0)
		queue_redraw()

	func _sync_min_width() -> void:
		queue_redraw()

	func _draw() -> void:
		if _hovered:
			var w := roundf(size.x)
			var h := roundf(size.y)
			draw_rect(Rect2(2, 1, w - 4, h - 2), Color("#E4DDD0"), true)
			draw_rect(Rect2(2, 1, w - 4, 2), Color("#FFFDF8"), true)


class SteppedRailControl extends Control:
	func _draw() -> void:
		var w := roundf(size.x)
		var h := roundf(size.y)
		draw_rect(Rect2(2, 0, w - 4, h), UI.COL_LIGHT_RULE, true)
		draw_rect(Rect2(0, 2, w, h - 4), UI.COL_LIGHT_RULE, true)
		draw_rect(Rect2(2, 2, w - 4, h - 4), Color("#DFD7C4"), true)


class SteppedPillControl extends Control:
	func _draw() -> void:
		var w := roundf(size.x)
		var h := roundf(size.y)
		draw_rect(Rect2(2, 0, w - 4, h), UI.COL_INK, true)
		draw_rect(Rect2(0, 2, w, h - 4), UI.COL_INK, true)
		draw_rect(Rect2(2, 2, w - 4, h - 4), UI.COL_MINT, true)
		draw_rect(Rect2(4, 2, w - 8, 2), UI.COL_MINT_HI, true)


class PixelDottedRule extends Control:
	var rule_col: Color
	func _init(c: Color = Color("#D6D0C0")) -> void:
		rule_col = c
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _draw() -> void:
		var x := 2.0
		while x < size.x - 4.0:
			draw_rect(Rect2(x, 1.0, 2.0, 1.0), rule_col, true)
			x += 5.0


class DiaryEventBadge extends Control:
	var icon_id: String
	func _init(p_ic: String) -> void:
		icon_id = p_ic
		custom_minimum_size = Vector2(20, 20)
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var chip_c := Color("#E5EFE3")
		var ink_c := Color("#36593E")
		match icon_id:
			"heart":
				chip_c = Color("#F7E3DA")
				ink_c = Color("#9D4B34")
			"cup", "tea":
				chip_c = Color("#F4E9D5")
				ink_c = Color("#7A522C")
			"book":
				chip_c = Color("#E2EAEF")
				ink_c = Color("#365468")
			"users":
				chip_c = Color("#EBE3F2")
				ink_c = Color("#57436B")
		draw_rect(Rect2(2, 0, 16, 20), UI.COL_LIGHT_LCD_RULE, true)
		draw_rect(Rect2(0, 2, 20, 16), UI.COL_LIGHT_LCD_RULE, true)
		draw_rect(Rect2(1, 1, 18, 18), chip_c, true)
		var tex := UI.get_icon(icon_id, ink_c, 12)
		if tex != null:
			draw_texture(tex, Vector2(4, 4))


# =============================================================================
# 3. 左侧建筑平面图目录行 (带当前所在屋琥珀定位点 + 屋内居民迷你像素头像徽章)
# =============================================================================
class MapDirectoryRow extends Button:
	var icon_id: String
	var title_str: String
	var is_selected: bool
	var is_player_here: bool
	var resident_faces: Array[Texture2D] = []
	var _hovered: bool = false

	func _init(
		p_icon: String,
		p_title: String,
		p_sel: bool,
		p_here: bool = false,
		p_faces: Array[Texture2D] = []
	) -> void:
		icon_id = p_icon
		title_str = p_title
		is_selected = p_sel
		is_player_here = p_here
		resident_faces = p_faces
		custom_minimum_size = Vector2(154, 30)
		focus_mode = Control.FOCUS_NONE
		flat = true
		texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var empty_s := StyleBoxEmpty.new()
		for st in ["normal", "hover", "pressed", "focus"]:
			add_theme_stylebox_override(st, empty_s)
		mouse_entered.connect(func() -> void:
			_hovered = true
			if not is_selected:
				UI.play_sfx("hover", self)
			queue_redraw()
		)
		mouse_exited.connect(func() -> void:
			_hovered = false
			queue_redraw()
		)

	func _draw() -> void:
		var w := roundf(size.x)
		var h := roundf(size.y)
		if is_selected:
			var fill_c := Color("#F6C58E") if is_player_here else UI.COL_MINT
			var hi_c := Color("#FDE4C4") if is_player_here else UI.COL_MINT_HI
			draw_rect(Rect2(2, 0, w - 4, h), UI.COL_INK, true)
			draw_rect(Rect2(0, 2, w, h - 4), UI.COL_INK, true)
			draw_rect(Rect2(2, 2, w - 4, h - 4), fill_c, true)
			draw_rect(Rect2(4, 2, w - 8, 2), hi_c, true)
		elif is_player_here:
			draw_rect(Rect2(2, 1, w - 4, h - 2), Color("#F6E9D5"), true)
			draw_rect(Rect2(2, 1, w - 4, h - 2), UI.COL_CORAL, false, 1.0)
		elif _hovered:
			draw_rect(Rect2(2, 1, w - 4, h - 2), Color("#E1D9C6"), true)

		var ic_col := UI.COL_CORAL_INK if (is_selected and is_player_here) else (
			UI.COL_MINT_INK if is_selected else (UI.COL_CORAL if is_player_here else (UI.COL_LIGHT_TEXT if _hovered else UI.COL_LIGHT_DIM))
		)
		var ic_tex := UI.get_icon("pin" if is_player_here else icon_id, ic_col, 12)
		if ic_tex != null:
			draw_texture(ic_tex, Vector2(7, roundf((h - 12.0) * 0.5)))

		# 右侧在场居民迷你头像叠排 (最多展示 2 枚 14x14 像素头像)
		var badge_reserve := 6.0
		if not resident_faces.is_empty():
			var show_n := mini(2, resident_faces.size())
			badge_reserve = float(show_n) * 14.0 + 10.0
			var bx := w - 20.0
			for fi in range(show_n):
				var ftex := resident_faces[fi]
				if ftex != null:
					var by := roundf((h - 16.0) * 0.5)
					draw_rect(Rect2(bx - 1, by - 1, 16, 16), UI.COL_INK, true)
					draw_rect(Rect2(bx, by, 14, 14), Color("#FFFDF7"), true)
					draw_texture_rect(ftex, Rect2(Vector2(bx, by), Vector2(14, 14)), false)
					bx -= 13.0

		var f := UI.get_pixel_font()
		if f != null:
			var tc := UI.COL_CORAL_INK if (is_selected and is_player_here) else (UI.COL_MINT_INK if is_selected else UI.COL_LIGHT_TEXT)
			var ty := roundf((h + f.get_ascent(12) - f.get_descent(12)) * 0.5)
			draw_string(f, Vector2(23, ty), title_str, HORIZONTAL_ALIGNMENT_LEFT, maxf(36.0, w - 25.0 - badge_reserve), 12, tc)


# =============================================================================
# 4. 建筑级平面户型图画布 (测绘暗格底纹 + 琥珀当前房高亮 + 窗户采光开口 + 家具俯视剪影 + 居民图钉)
# =============================================================================
class FloorplanCanvas extends Control:
	signal room_clicked(target_path: String)

	var hud: Control = null
	var home_key: String = "bldg_main_gable"
	var room_boxes: Array[Dictionary] = []
	var door_segments: Array[Dictionary] = []
	var stair_link: Dictionary = {}
	var hovered_idx: int = -1

	func _init() -> void:
		texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		clip_contents = true
		resized.connect(func() -> void: rebuild_layout(home_key))
		mouse_exited.connect(func() -> void: _set_hovered_room(-1))

	func _archetype_for_room(h_key: String, label_s: String, tag_s: String) -> String:
		if "厨房" in label_s or "甜品" in label_s or "烘焙" in label_s or h_key in ["bldg_east_wing", "bldg_bakery_2f", "bldg_lavender_patisserie"]:
			if tag_s == "2F":
				return "bedroom"
			return "kitchen"
		if "温室" in label_s or "花" in label_s or h_key == "greenhouse_base_3m":
			return "greenhouse"
		if "茶" in label_s or h_key == "bldg_hillside_teahouse":
			return "teahouse"
		if tag_s == "2F" or "卧" in label_s or "阁楼" in label_s:
			return "bedroom"
		return "parlor"

	func _resolve_custom_room_exterior_path(main_path: String, loader: ValleySceneLoader, topo: ValleyWorldTopology) -> String:
		var cand := ""
		if loader != null and loader.current_scene_path == main_path:
			cand = String(loader.room_spec.get("exit_portal_to", ""))
		if cand.is_empty() and hud != null:
			var game_n: Variant = hud.get("game")
			if game_n != null:
				var ws: Variant = game_n.get("world_session")
				if ws != null and ws.get("scenes") is Dictionary:
					var sc_map: Dictionary = ws.get("scenes")
					if sc_map.has(main_path) and sc_map[main_path] is Dictionary:
						var rs_cached: Variant = (sc_map[main_path] as Dictionary).get("room_spec", {})
						if rs_cached is Dictionary:
							cand = String((rs_cached as Dictionary).get("exit_portal_to", ""))
		if cand.is_empty() and (main_path.begins_with("user://") or main_path.begins_with("res://")):
			var disk_sc: Dictionary = ValleyWorldTopology._read_scene(main_path)
			var rs_disk: Variant = disk_sc.get("room_spec", {})
			if rs_disk is Dictionary:
				cand = String((rs_disk as Dictionary).get("exit_portal_to", ""))
		if cand.is_empty() and topo != null:
			var raw_links: Variant = topo.get("ugc_door_links")
			if raw_links is Dictionary:
				var links_d: Dictionary = raw_links
				for ok_p in links_d.keys():
					if String(links_d[ok_p]) == main_path:
						var sep_i := String(ok_p).find("::")
						if sep_i > 0:
							cand = String(ok_p).substr(0, sep_i)
						break
		if cand.begins_with("interior://") or cand.begins_with("guest://"):
			return ""
		return cand

	func rebuild_layout(p_home_key: String) -> void:
		home_key = p_home_key
		room_boxes.clear()
		door_segments.clear()
		stair_link.clear()
		_set_hovered_room(-1)

		if hud == null or hud.get("world_topology") == null:
			queue_redraw()
			return

		var topo: ValleyWorldTopology = hud.get("world_topology") as ValleyWorldTopology
		var loader: ValleySceneLoader = hud.get("scene_loader") as ValleySceneLoader
		var w := size.x if size.x >= 120.0 else 470.0
		var h := size.y if size.y >= 120.0 else 338.0

		var is_formal_mode: bool = hud != null and hud.has_method("_is_formal_world") and bool(hud.call("_is_formal_world"))

		if home_key == "__outdoor__":
			if is_formal_mode:
				var settlement_stage: String = "cottage"
				var rt_fp: Variant = null
				var game_fp: Variant = hud.get("game")
				if game_fp != null and game_fp.get("gameplay_runtime") != null:
					rt_fp = game_fp.get("gameplay_runtime")
					if rt_fp.get("onboarding") != null:
						settlement_stage = String(rt_fp.get("onboarding").get("settlement_stage"))
				var out_p := ValleyWorldTopology.FORMAL_STARTER_OUTDOOR_PATH
				var out_t := String(hud.call("_clean_scene_title", out_p)) if hud.has_method("_clean_scene_title") else topo.get_friendly_title(out_p)
				var map_m: float = 16.0
				var map_w: float = maxf(180.0, w - map_m * 2.0)
				var map_h: float = maxf(120.0, h - map_m * 2.0)
				var map_rect := Rect2(Vector2(roundf((w - map_w) * 0.5), roundf((h - map_h) * 0.5)), Vector2(roundf(map_w), roundf(map_h)))
				room_boxes.append({
					"path": out_p,
					"label": out_t,
					"tag": "主岛",
					"rect": map_rect,
					"is_outdoor": true,
					"is_live_island_map": true,
					"archetype": "outdoor"
				})
				if settlement_stage != "wild":
					var home_p := ValleyWorldTopology.FORMAL_STARTER_TENT_PATH if settlement_stage == "tent" else ValleyWorldTopology.FORMAL_STARTER_COTTAGE_PATH
					var home_t := "露营帐篷" if settlement_stage == "tent" else topo.get_friendly_title(home_p)
					var tent_wpos: Vector3 = rt_fp.onboarding.get_tent_pos_vec3(Vector3(-2.2, 0.0, -2.6)) if (rt_fp != null and rt_fp.get("onboarding") != null) else Vector3(-2.2, 0.0, -2.6)
					var tg_fp: Variant = game_fp.get("terrain_grid") if game_fp != null else null
					var home_pt: Vector2 = _world_xz_to_island_map(tent_wpos, map_rect, tg_fp)
					var hb_sz := Vector2(58.0, 40.0) if settlement_stage == "tent" else Vector2(68.0, 44.0)
					var home_r := Rect2(Vector2(roundf(clampf(home_pt.x - hb_sz.x * 0.5, map_rect.position.x + 12.0, map_rect.end.x - hb_sz.x - 12.0)), roundf(clampf(home_pt.y - hb_sz.y * 0.5, map_rect.position.y + 12.0, map_rect.end.y - hb_sz.y - 12.0))), hb_sz)
					room_boxes.append({
						"path": home_p,
						"label": home_t,
						"tag": "帐篷" if settlement_stage == "tent" else "小屋",
						"rect": home_r,
						"is_outdoor": false,
						"is_island_building_pin": true,
						"archetype": "bedroom" if settlement_stage == "tent" else "parlor"
					})
				queue_redraw()
				return
			var out_list: Array[int] = []
			for oi in OUTDOOR_INDICES:
				out_list.append(oi)
			if loader != null and ValleyWorldTopology.BUILTIN_SCENES.size() > 10:
				var p10 := String(ValleyWorldTopology.BUILTIN_SCENES[10].get("path", ""))
				if loader.current_scene_path == p10 and not out_list.has(10):
					out_list.append(10)
			var cols := 3
			var cw := roundf((w - 56.0) / float(cols))
			var ch := 88.0 if out_list.size() > 6 else 98.0
			for i in range(out_list.size()):
				var s_idx := out_list[i]
				if s_idx < 0 or s_idx >= ValleyWorldTopology.BUILTIN_SCENES.size():
					continue
				var sd: Dictionary = ValleyWorldTopology.BUILTIN_SCENES[s_idx]
				var r := int(floor(float(i) / float(cols)))
				var c := i % cols
				var rect := Rect2(Vector2(18.0 + float(c) * (cw + 10.0), 42.0 + float(r) * (ch + 12.0)), Vector2(cw, ch))
				room_boxes.append({
					"path": String(sd["path"]),
					"label": String(sd["title"]),
					"tag": "山谷景点",
					"rect": rect,
					"is_outdoor": true,
					"archetype": "outdoor"
				})
			_center_floorplan_elements(w, h)
			queue_redraw()
			return

		# 访客串门场景：独立展示朋友家当前平面，不混入房东本地出口路径
		if home_key == "__current_room__" and loader != null and loader.current_scene_path.begins_with("guest://"):
			var g_p := loader.current_scene_path
			var g_lbl := String(hud.call("_clean_scene_title", g_p))
			var g_rs: Dictionary = loader.room_spec if loader.is_indoor_scene else {}
			var gw_m := clampf(float(g_rs.get("width_m", 16.0)), 8.0, 26.0)
			var gd_m := clampf(float(g_rs.get("depth_m", 11.0)), 6.0, 20.0)
			var g_sc := minf(220.0 / gw_m, 142.0 / gd_m)
			var gmw := roundf(clampf(gw_m * g_sc, 164.0, 236.0))
			var gmh := roundf(clampf(gd_m * g_sc, 108.0, 148.0))
			room_boxes.append({
				"path": g_p,
				"label": g_lbl,
				"tag": "串门",
				"rect": Rect2(Vector2(w * 0.5 - gmw * 0.5, h * 0.48 - gmh * 0.5), Vector2(gmw, gmh)),
				"is_outdoor": not loader.is_indoor_scene,
				"archetype": _archetype_for_room(g_p, g_lbl, "1F")
			})
			_center_floorplan_elements(w, h)
			queue_redraw()
			return

		var main_path := ""
		var home_title := "主厅"
		var out_scene_path := ""
		var out_scene_title := ""
		if home_key == "__current_room__" and loader != null:
			var cur_p := loader.current_scene_path
			main_path = cur_p
			var guard := 0
			while topo.room_plans.has(main_path) and guard < 6:
				var rp_d: Dictionary = topo.room_plans[main_path]
				var par_p := String(rp_d.get("parent", ""))
				if par_p.is_empty():
					break
				main_path = par_p
				guard += 1
			home_title = String(hud.call("_clean_scene_title", main_path))
			out_scene_path = _resolve_custom_room_exterior_path(main_path, loader, topo)
			if not out_scene_path.is_empty():
				out_scene_title = String(hud.call("_clean_scene_title", out_scene_path))
		elif home_key == ValleyWorldTopology.FORMAL_STARTER_TENT_KEY:
			main_path = ValleyWorldTopology.FORMAL_STARTER_TENT_PATH
			home_title = "露营帐篷"
			out_scene_path = ValleyWorldTopology.FORMAL_STARTER_OUTDOOR_PATH
			out_scene_title = topo.get_friendly_title(out_scene_path)
		elif ValleyWorldTopology.FORMAL_HOMES.has(home_key):
			var f_info: Dictionary = ValleyWorldTopology.FORMAL_HOMES[home_key]
			main_path = String(f_info.get("path", ""))
			home_title = String(f_info.get("title", "晴窗小屋"))
			out_scene_path = String(f_info.get("outside_path", ""))
			if not out_scene_path.is_empty():
				out_scene_title = topo.get_friendly_title(out_scene_path)
		elif is_formal_mode and topo.find_formal_index_by_path(home_key) >= 0:
			main_path = home_key
			home_title = String(hud.call("_clean_scene_title", main_path))
			out_scene_path = _resolve_custom_room_exterior_path(main_path, loader, topo)
			if not out_scene_path.is_empty():
				out_scene_title = String(hud.call("_clean_scene_title", out_scene_path))
		elif ValleyWorldTopology.HOMES.has(home_key):
			var info: Dictionary = ValleyWorldTopology.HOMES[home_key]
			main_path = ValleyWorldTopology.home_path(home_key)
			home_title = String(info.get("title", "主厅"))
			var out_idx := int(info.get("outside", 0))
			if out_idx >= 0 and out_idx < ValleyWorldTopology.BUILTIN_SCENES.size():
				var out_sd: Dictionary = ValleyWorldTopology.BUILTIN_SCENES[out_idx]
				out_scene_path = String(out_sd["path"])
				out_scene_title = String(out_sd["title"])
		else:
			queue_redraw()
			return

		var has_2f := topo.stair_targets.has(main_path)
		var doors_1f_pre: Array = topo.room_doors.get(main_path, [])
		var has_right_1f := false
		for dv_p in doors_1f_pre:
			if dv_p is Dictionary and String((dv_p as Dictionary).get("side", "")) == "right":
				has_right_1f = true
				break

		var f1_cx := w * (0.28 if (has_2f and has_right_1f) else (0.35 if has_2f else 0.50))
		var f1_cy := h * 0.48
		var main_rect := Rect2(Vector2(f1_cx - 84.0, f1_cy - 56.0), Vector2(168.0, 112.0))
		room_boxes.append({
			"path": main_path,
			"label": home_title if not has_2f else "一楼主厅",
			"tag": "1F",
			"rect": main_rect,
			"is_outdoor": false,
			"archetype": _archetype_for_room(home_key, home_title, "1F")
		})

		var doors_1f: Array = topo.room_doors.get(main_path, [])
		for dv in doors_1f:
			if not (dv is Dictionary):
				continue
			var dd: Dictionary = dv
			var side := String(dd.get("side", "right"))
			var r_rect := Rect2()
			var d_p0 := Vector2.ZERO
			var d_p1 := Vector2.ZERO
			if side == "left":
				r_rect = Rect2(Vector2(main_rect.position.x - 122.0, f1_cy - 45.0), Vector2(108.0, 90.0))
				d_p0 = Vector2(r_rect.end.x, f1_cy)
				d_p1 = Vector2(main_rect.position.x, f1_cy)
			elif side == "right":
				r_rect = Rect2(Vector2(main_rect.end.x + 14.0, f1_cy - 45.0), Vector2(108.0, 90.0))
				d_p0 = Vector2(main_rect.end.x, f1_cy)
				d_p1 = Vector2(r_rect.position.x, f1_cy)
			else:
				r_rect = Rect2(Vector2(f1_cx - 62.0, main_rect.position.y - 96.0), Vector2(124.0, 82.0))
				d_p0 = Vector2(f1_cx, r_rect.end.y)
				d_p1 = Vector2(f1_cx, main_rect.position.y)
			var sub_lbl := String(hud.call("sanitize_room_display_title", String(dd.get("name", "侧室"))))
			room_boxes.append({
				"path": String(dd.get("target", "")),
				"label": sub_lbl,
				"tag": "1F",
				"rect": r_rect,
				"is_outdoor": false,
				"archetype": _archetype_for_room(home_key, sub_lbl, "1F")
			})
			door_segments.append({"p0": d_p0, "p1": d_p1, "orient": "h" if side in ["left", "right"] else "v"})

		if not out_scene_path.is_empty():
			var out_rect := Rect2(Vector2(f1_cx - 78.0, main_rect.end.y + 18.0), Vector2(156.0, 64.0))
			room_boxes.append({
				"path": out_scene_path,
				"label": out_scene_title,
				"tag": "前院",
				"rect": out_rect,
				"is_outdoor": true,
				"archetype": "outdoor"
			})
			door_segments.append({"p0": Vector2(f1_cx, main_rect.end.y), "p1": Vector2(f1_cx, out_rect.position.y), "orient": "v"})

		if has_2f:
			var upper_path := String(topo.stair_targets[main_path])
			var f1_right_edge := main_rect.end.x + (122.0 if has_right_1f else 0.0)
			var f2_cx := f1_right_edge + 36.0 + 68.0
			var f2_cy := h * 0.34
			var up_rect := Rect2(Vector2(f2_cx - 68.0, f2_cy - 44.0), Vector2(136.0, 88.0))
			var up_short := String(hud.call("_clean_scene_title", upper_path))
			room_boxes.append({
				"path": upper_path,
				"label": up_short,
				"tag": "2F",
				"rect": up_rect,
				"is_outdoor": false,
				"archetype": _archetype_for_room(home_key, up_short, "2F")
			})
			stair_link = {
				"p0": Vector2(main_rect.end.x - 10.0, main_rect.position.y + 18.0),
				"p1": Vector2(up_rect.position.x, up_rect.position.y + 26.0)
			}
			var doors_2f: Array = topo.room_doors.get(upper_path, [])
			for idx2 in range(doors_2f.size()):
				var d2: Dictionary = doors_2f[idx2]
				var w2 := 64.0 if doors_2f.size() > 1 else 136.0
				var r2_rect := Rect2(
					Vector2(f2_cx - 68.0 + float(idx2) * 72.0, up_rect.end.y + 16.0),
					Vector2(w2, 68.0)
				)
				var sub2_lbl := String(hud.call("sanitize_room_display_title", String(d2.get("name", "二楼侧室"))))
				room_boxes.append({
					"path": String(d2.get("target", "")),
					"label": sub2_lbl,
					"tag": "2F",
					"rect": r2_rect,
					"is_outdoor": false,
					"archetype": _archetype_for_room(home_key, sub2_lbl, "2F")
				})
				door_segments.append({
					"p0": Vector2(r2_rect.get_center().x, up_rect.end.y),
					"p1": Vector2(r2_rect.get_center().x, r2_rect.position.y),
					"orient": "v"
				})

		_center_floorplan_elements(w, h)
		queue_redraw()

	func _center_floorplan_elements(w: float, h: float) -> void:
		if room_boxes.is_empty():
			return
		var bounds: Rect2 = room_boxes[0]["rect"]
		for rb_v in room_boxes:
			bounds = bounds.merge(rb_v["rect"] as Rect2)
		var max_span_w := maxf(160.0, w - 24.0)
		var max_span_h := maxf(140.0, h - 24.0)
		var fit_s := minf(1.0, minf(max_span_w / maxf(bounds.size.x, 1.0), max_span_h / maxf(bounds.size.y, 1.0)))
		if fit_s < 0.999:
			var piv := bounds.get_center()
			for i_s in range(room_boxes.size()):
				var rs0: Rect2 = room_boxes[i_s]["rect"]
				room_boxes[i_s]["rect"] = Rect2(piv + (rs0.position - piv) * fit_s, rs0.size * fit_s)
			for i_d2 in range(door_segments.size()):
				door_segments[i_d2]["p0"] = piv + ((door_segments[i_d2]["p0"] as Vector2) - piv) * fit_s
				door_segments[i_d2]["p1"] = piv + ((door_segments[i_d2]["p1"] as Vector2) - piv) * fit_s
			if not stair_link.is_empty():
				stair_link["p0"] = piv + ((stair_link["p0"] as Vector2) - piv) * fit_s
				stair_link["p1"] = piv + ((stair_link["p1"] as Vector2) - piv) * fit_s
			bounds = room_boxes[0]["rect"]
			for rb_v2 in room_boxes:
				bounds = bounds.merge(rb_v2["rect"] as Rect2)
		var shift := (Vector2(w * 0.5, h * 0.52) - bounds.get_center()).round()
		for i_rb in range(room_boxes.size()):
			var r0: Rect2 = room_boxes[i_rb]["rect"]
			room_boxes[i_rb]["rect"] = Rect2((r0.position + shift).round(), r0.size.round())
		for i_ds in range(door_segments.size()):
			door_segments[i_ds]["p0"] = ((door_segments[i_ds]["p0"] as Vector2) + shift).round()
			door_segments[i_ds]["p1"] = ((door_segments[i_ds]["p1"] as Vector2) + shift).round()
		if not stair_link.is_empty():
			stair_link["p0"] = ((stair_link["p0"] as Vector2) + shift).round()
			stair_link["p1"] = ((stair_link["p1"] as Vector2) + shift).round()

	func _set_hovered_room(index: int) -> void:
		if index == hovered_idx:
			return
		hovered_idx = index
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if index >= 0 else Control.CURSOR_ARROW
		if index >= 0 and hud != null:
			UI.play_sfx("hover", hud)
		queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseMotion:
			var mp := (event as InputEventMouseMotion).position
			var hit := -1
			for i in range(room_boxes.size() - 1, -1, -1):
				if (room_boxes[i]["rect"] as Rect2).has_point(mp):
					hit = i
					break
			_set_hovered_room(hit)
		elif event is InputEventMouseButton and event.pressed and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			var mp2 := (event as InputEventMouseButton).position
			for i in range(room_boxes.size() - 1, -1, -1):
				var rb: Dictionary = room_boxes[i]
				if (rb["rect"] as Rect2).has_point(mp2):
					emit_signal("room_clicked", String(rb["path"]))
					accept_event()
					return


	func _world_xz_to_island_map(wp: Vector3, map_r: Rect2, tg: Variant) -> Vector2:
		var inner := map_r.grow(-6.0)
		var min_x := -15.0
		var max_x := 15.0
		var min_z := -11.0
		var max_z := 11.0
		if tg != null and int(tg.get("cols")) > 0 and int(tg.get("rows")) > 0:
			var csz: float = maxf(0.5, float(tg.get("cell_size_m")))
			var half_w: float = float(int(tg.get("cols"))) * csz * 0.5
			var half_d: float = float(int(tg.get("rows"))) * csz * 0.5
			min_x = -half_w
			max_x = half_w
			min_z = -half_d
			max_z = half_d
		var ux := clampf((wp.x - min_x) / maxf(1.0, max_x - min_x), 0.04, 0.96)
		var uz := clampf((wp.z - min_z) / maxf(1.0, max_z - min_z), 0.04, 0.96)
		return Vector2(roundf(inner.position.x + ux * inner.size.x), roundf(inner.position.y + uz * inner.size.y))


	func _draw_live_terrain_island_map(box_r: Rect2, is_cur: bool, loader: ValleySceneLoader) -> void:
		var x := roundf(box_r.position.x)
		var y := roundf(box_r.position.y)
		var w := roundf(box_r.size.x)
		var h := roundf(box_r.size.y)
		draw_rect(Rect2(x, y, w, h), UI.COL_CORAL if is_cur else UI.COL_INK, true)
		var inner := Rect2(x + 2.0, y + 2.0, w - 4.0, h - 4.0)
		draw_rect(inner, Color("#73B4C2"), true) # Coastal sea surround

		var game_n: Variant = hud.get("game") if hud != null else null
		var tg: Variant = game_n.get("terrain_grid") if game_n != null else null
		var cols: int = 0
		var rows: int = 0
		var cells_arr: Array = []
		if tg != null and bool(tg.get("is_active")) and int(tg.get("cols")) > 0 and int(tg.get("rows")) > 0:
			cols = int(tg.get("cols"))
			rows = int(tg.get("rows"))
		elif game_n != null and game_n.get("world_session") != null:
			var sc_d: Dictionary = game_n.get("world_session").scenes.get(ValleyWorldTopology.FORMAL_STARTER_OUTDOOR_PATH, {}) as Dictionary
			var td: Dictionary = sc_d.get("terrain", {}) if sc_d.get("terrain", null) is Dictionary else {}
			cols = int(td.get("cols", 0))
			rows = int(td.get("rows", 0))
			cells_arr = td.get("cells", []) as Array if td.get("cells", null) is Array else []

		if cols > 0 and rows > 0:
			var map_in := inner.grow(-4.0)
			var cw: float = map_in.size.x / float(cols)
			var ch: float = map_in.size.y / float(rows)
			for rz in range(rows):
				for cx in range(cols):
					var lv: int = 1
					var wat: bool = false
					var is_ramp: bool = false
					if tg != null and bool(tg.get("is_active")) and int(tg.get("cols")) == cols:
						lv = int(tg.get_level(cx, rz))
						wat = bool(tg.is_water(cx, rz))
						if tg.has_method("is_ramp"):
							is_ramp = bool(tg.is_ramp(cx, rz))
					elif rz < cells_arr.size() and cells_arr[rz] is Array and cx < (cells_arr[rz] as Array).size():
						var cell_v: Variant = (cells_arr[rz] as Array)[cx]
						if cell_v is Dictionary:
							lv = int((cell_v as Dictionary).get("level", 1))
							wat = bool((cell_v as Dictionary).get("water", false))
							is_ramp = String((cell_v as Dictionary).get("ramp_dir", "")) != ""
						elif cell_v is int or cell_v is float:
							lv = int(cell_v)
					var px := floorf(map_in.position.x + float(cx) * cw)
					var py := floorf(map_in.position.y + float(rz) * ch)
					var pw := ceilf(cw) + 0.5
					var ph := ceilf(ch) + 0.5
					var col_c := Color("#B8D29B")
					if wat:
						col_c = Color("#6FB2BF")
					elif is_ramp:
						col_c = Color("#DFC496")
					elif lv <= 0:
						col_c = Color("#E7D6B3")
					elif lv == 2:
						col_c = Color("#9FC07F")
					elif lv >= 3:
						col_c = Color("#87AB6B")
					draw_rect(Rect2(px, py, pw, ph), col_c, true)
					if wat and rz > 0:
						draw_rect(Rect2(px, py, pw, 1.5), Color("#B8E3E8"), true)

		# Project outdoor trees, shop stall & garden beds from live scene or saved outdoor scene
		var recs_src: Array = []
		if loader != null and not loader.is_indoor_scene and loader.current_scene_path == ValleyWorldTopology.FORMAL_STARTER_OUTDOOR_PATH:
			for sr in loader.spawned_records:
				recs_src.append(sr.get("data", {}))
		elif game_n != null and game_n.get("world_session") != null:
			var sc_o: Dictionary = game_n.get("world_session").scenes.get(ValleyWorldTopology.FORMAL_STARTER_OUTDOOR_PATH, {}) as Dictionary
			recs_src = sc_o.get("blocks", []) as Array if sc_o.get("blocks", null) is Array else []
		for rd_v in recs_src:
			if not (rd_v is Dictionary):
				continue
			var rd: Dictionary = rd_v as Dictionary
			var bid: String = String(rd.get("id", "")).to_lower()
			var p_a: Array = rd.get("pos", [0.0, 0.0, 0.0]) as Array if rd.get("pos", null) is Array else [0.0, 0.0, 0.0]
			if p_a.size() < 3:
				continue
			var pt: Vector2 = _world_xz_to_island_map(Vector3(float(p_a[0]), 0.0, float(p_a[2])), box_r, tg)
			if "tree_" in bid:
				var tc: Color = Color("#5B8449") if "apple" in bid else Color("#6C9257")
				draw_rect(Rect2(pt.x - 4, pt.y - 4, 8, 8), tc, true)
				if "apple" in bid:
					draw_rect(Rect2(pt.x - 1, pt.y - 2, 2, 2), Color("#D85C54"), true)
			elif "market_stall" in bid or "shop_stall" in bid or String(rd.get("inst_uid", "")) == "starter_shop_01":
				draw_rect(Rect2(pt.x - 7, pt.y - 5, 14, 10), UI.COL_INK, true)
				draw_rect(Rect2(pt.x - 5, pt.y - 3, 10, 6), Color("#EE895C"), true)
			elif "garden" in bid or "planter" in bid:
				draw_rect(Rect2(pt.x - 5, pt.y - 3, 10, 6), Color("#8B6349"), true)

		# Draw live resident mini-portraits at their actual outdoor coordinates!
		if loader != null and not loader.is_indoor_scene and loader.character_registry != null:
			var reg_m: ValleyCharacterRegistry = loader.character_registry
			for act_m in loader.resident_actors:
				if not is_instance_valid(act_m):
					continue
				var apt: Vector2 = _world_xz_to_island_map(act_m.global_position, box_r, tg)
				var face_t: Texture2D = UI.get_character_face_icon(reg_m, act_m.char_id)
				draw_rect(Rect2(apt.x - 9, apt.y - 9, 18, 18), UI.COL_INK, true)
				draw_rect(Rect2(apt.x - 7, apt.y - 7, 14, 14), UI.COL_LIGHT_LCD, true)
				if face_t != null:
					draw_texture_rect(face_t, Rect2(apt.x - 7, apt.y - 7, 14, 14), false)

	func _draw_drafting_grid() -> void:
		var minor_c := Color(0.68, 0.63, 0.53, 0.14)
		var major_c := Color(0.60, 0.54, 0.45, 0.22)
		var gx := 16.0
		var idx_x := 1
		while gx < size.x - 8.0:
			draw_line(Vector2(gx, 6.0), Vector2(gx, size.y - 6.0), major_c if (idx_x % 4 == 0) else minor_c, 1.0)
			gx += 16.0
			idx_x += 1
		var gy := 16.0
		var idx_y := 1
		while gy < size.y - 8.0:
			draw_line(Vector2(6.0, gy), Vector2(size.x - 6.0, gy), major_c if (idx_y % 4 == 0) else minor_c, 1.0)
			gy += 16.0
			idx_y += 1

	func _draw_furniture_landmarks(box_r: Rect2, archetype: String, is_cur: bool, loader: ValleySceneLoader) -> void:
		var inner := box_r.grow(-9.0)
		if inner.size.x < 44.0 or inner.size.y < 36.0:
			return
		var stroke_c := Color(0.56, 0.36, 0.24, 0.34) if is_cur else Color(0.44, 0.38, 0.31, 0.26)
		var fill_c := Color(0.88, 0.76, 0.60, 0.32) if is_cur else Color(0.83, 0.78, 0.69, 0.30)
		var hearth_c := Color(0.93, 0.54, 0.36, 0.48) if is_cur else Color(0.84, 0.55, 0.40, 0.32)

		# 若为当前所处室内房间，直接将真实 3D 重点家具投影为建筑俯视地标!
		if is_cur and loader != null and loader.is_indoor_scene and not loader.room_spec.is_empty():
			var rw_m := maxf(6.0, float(loader.room_spec.get("width_m", 16.0)))
			var rd_m := maxf(5.0, float(loader.room_spec.get("depth_m", 10.5)))
			var drawn := 0
			for rec in loader.spawned_records:
				if drawn >= 11:
					break
				var d: Dictionary = rec.get("data", {})
				var bid := String(d.get("id", "")).to_lower()
				if "rug" in bid or "wall_" in bid or "sconce" in bid or "window" in bid or "curtain" in bid or "ceiling" in bid or "prop_" in bid:
					continue
				var is_landmark := (
					"fireplace" in bid or "hearth" in bid or "stove" in bid
					or "table" in bid or "counter" in bid or "sofa" in bid
					or "bed" in bid or "piano" in bid or "book" in bid or "shelf" in bid or "cabinet" in bid
				)
				if not is_landmark:
					continue
				var p_arr: Array = d.get("pos", [0.0, 0.0, 0.0])
				var nx := clampf(float(p_arr[0]) / rw_m + 0.5, 0.08, 0.92)
				var nz := clampf(float(p_arr[2]) / rd_m + 0.5, 0.10, 0.90)
				var fp := Vector2(roundf(inner.position.x + nx * inner.size.x), roundf(inner.position.y + nz * inner.size.y))
				if "fireplace" in bid or "hearth" in bid or "stove" in bid:
					var hr := Rect2(fp - Vector2(10, 5), Vector2(20, 10))
					draw_rect(hr, hearth_c, true)
					draw_rect(hr, stroke_c, false, 1.0)
				elif "round" in bid:
					draw_circle(fp, 7.0, fill_c)
					draw_arc(fp, 7.0, 0.0, TAU, 12, stroke_c, 1.0)
				elif "sofa" in bid or "bed" in bid:
					var sr := Rect2(fp - Vector2(11, 6), Vector2(22, 12))
					draw_rect(sr, fill_c, true)
					draw_rect(sr, stroke_c, false, 1.0)
				else:
					var cr := Rect2(fp - Vector2(8, 5), Vector2(16, 10))
					draw_rect(cr, fill_c, true)
					draw_rect(cr, stroke_c, false, 1.0)
				drawn += 1
			if drawn > 0:
				return

		# 未进入房间的标准建筑平面家具图例 (厨房料理台+圆桌 / 壁炉+沙发 / 花房苗床 / 二楼床铺书桌)
		match archetype:
			"kitchen":
				var cnt_top := Rect2(inner.position + Vector2(3, 2), Vector2(minf(46.0, inner.size.x * 0.44), 9.0))
				draw_rect(cnt_top, fill_c, true)
				draw_rect(cnt_top, stroke_c, false, 1.0)
				draw_rect(Rect2(cnt_top.position + Vector2(6, 2), Vector2(10, 5)), hearth_c, true)
				var t_c := Vector2(inner.end.x - 18.0, inner.end.y - 14.0)
				draw_circle(t_c, 7.5, fill_c)
				draw_arc(t_c, 7.5, 0.0, TAU, 12, stroke_c, 1.0)
			"greenhouse":
				var b1 := Rect2(inner.position + Vector2(4, 6), Vector2(14, inner.size.y - 12.0))
				var b2 := Rect2(Vector2(inner.end.x - 18.0, inner.position.y + 6.0), Vector2(14, inner.size.y - 12.0))
				var herb_c := Color(0.54, 0.78, 0.56, 0.32)
				draw_rect(b1, herb_c, true)
				draw_rect(b1, stroke_c, false, 1.0)
				draw_rect(b2, herb_c, true)
				draw_rect(b2, stroke_c, false, 1.0)
			"bedroom":
				var bed_r := Rect2(inner.position + Vector2(4, inner.size.y - 22.0), Vector2(26, 18))
				draw_rect(bed_r, fill_c, true)
				draw_rect(bed_r, stroke_c, false, 1.0)
				draw_rect(Rect2(bed_r.position + Vector2(2, 2), Vector2(7, 14)), Color(1.0, 0.99, 0.96, 0.55), true)
			_:
				var h_rect := Rect2(Vector2(roundf(inner.get_center().x - 12.0), inner.position.y + 1.0), Vector2(24, 8))
				draw_rect(h_rect, hearth_c, true)
				draw_rect(h_rect, stroke_c, false, 1.0)
				var sf_r := Rect2(Vector2(inner.position.x + 5.0, inner.end.y - 16.0), Vector2(26, 11))
				draw_rect(sf_r, fill_c, true)
				draw_rect(sf_r, stroke_c, false, 1.0)

	func _draw_architectural_room(rb: Dictionary, box_r: Rect2, is_cur: bool, is_hov: bool, loader: ValleySceneLoader) -> void:
		var x := roundf(box_r.position.x)
		var y := roundf(box_r.position.y)
		var w := roundf(box_r.size.x)
		var h := roundf(box_r.size.y)
		var is_out := bool(rb.get("is_outdoor", false))

		if is_out:
			if bool(rb.get("is_live_island_map", false)):
				_draw_live_terrain_island_map(box_r, is_cur, loader)
				return
			var lawn_fill := Color("#FBF0D9") if is_cur else (Color("#EEF4E3") if is_hov else Color("#E5ECD8"))
			if is_cur:
				draw_rect(Rect2(x - 3, y - 3, w + 6, h + 6), UI.COL_CORAL, false, 2.0)
			draw_rect(Rect2(x + 2, y + 2, w - 4, h - 4), lawn_fill, true)
			draw_rect(Rect2(x, y, w, h), UI.COL_CORAL if is_cur else Color("#7D8C70"), false, 2.0)
			var tree_c := Color("#8AB67D") if is_cur else Color("#A5C58E")
			draw_circle(Vector2(x + 14, y + h - 14), 6.0, tree_c)
			draw_circle(Vector2(x + 22, y + h - 11), 4.5, tree_c)
			draw_circle(Vector2(x + w - 15, y + h - 14), 6.0, tree_c)
			for si in range(3):
				draw_rect(Rect2(x + w * 0.5 - 4 + float(si - 1) * 3.0, y + 6 + float(si) * 6.0, 5, 3), Color("#C7BFA9"), true)
			return

		if is_cur:
			draw_rect(Rect2(x - 4, y - 4, w + 8, h + 8), Color(0.93, 0.54, 0.36, 0.28), true)
			draw_rect(Rect2(x - 3, y - 3, w + 6, h + 6), UI.COL_CORAL, false, 2.0)

		var wall_cavity := UI.COL_CORAL if is_cur else (Color("#B8C7B4") if is_hov else Color("#CFC5AF"))
		var floor_fill := Color("#FFF6E6") if is_cur else (Color("#FFFDF7") if is_hov else Color("#F4EFE3"))
		var plank_line := Color(0.58, 0.38, 0.22, 0.13) if is_cur else Color(0.45, 0.37, 0.28, 0.10)

		draw_rect(Rect2(x, y, w, h), UI.COL_INK, true)
		draw_rect(Rect2(x + 2, y + 2, w - 4, h - 4), wall_cavity, true)
		draw_rect(Rect2(x + 5, y + 5, w - 10, h - 10), Color("#A66341") if is_cur else Color("#8D8170"), true)
		draw_rect(Rect2(x + 6, y + 6, w - 12, h - 12), floor_fill, true)

		var glass_fill := Color("#C9ECE8")
		var glass_rib := Color("#5F9E99")
		if w >= 104.0:
			var win_w := 22.0
			var wx1 := roundf(x + w * 0.24 - win_w * 0.5)
			var wx2 := roundf(x + w * 0.76 - win_w * 0.5)
			for wx in [wx1, wx2]:
				draw_rect(Rect2(wx, y + 1, win_w, 5), glass_fill, true)
				draw_line(Vector2(wx, y + 3), Vector2(wx + win_w, y + 3), glass_rib, 1.0)
		if h >= 84.0:
			var wy := roundf(y + h * 0.36)
			draw_rect(Rect2(x + 1, wy, 5, 18), glass_fill, true)
			draw_line(Vector2(x + 3, wy), Vector2(x + 3, wy + 18), glass_rib, 1.0)

		var py := y + 18.0
		while py < y + h - 10.0:
			draw_line(Vector2(x + 8, py), Vector2(x + w - 8, py), plank_line, 1.0)
			py += 12.0

		_draw_furniture_landmarks(box_r, String(rb.get("archetype", "parlor")), is_cur, loader)

	func _draw_doorway_with_swing(ds: Dictionary) -> void:
		var p0: Vector2 = ds["p0"]
		var p1: Vector2 = ds["p1"]
		var orient := String(ds.get("orient", "h"))
		var mid := ((p0 + p1) * 0.5).round()

		if orient == "h":
			var x_min := minf(p0.x, p1.x) - 6.0
			var span_w := absf(p1.x - p0.x) + 12.0
			draw_rect(Rect2(x_min, mid.y - 8.0, span_w, 16.0), Color("#EFE7D6"), true)
			draw_line(Vector2(x_min, mid.y - 8.0), Vector2(x_min + span_w, mid.y - 8.0), UI.COL_INK, 2.0)
			draw_line(Vector2(x_min, mid.y + 8.0), Vector2(x_min + span_w, mid.y + 8.0), UI.COL_INK, 2.0)
			var hinge := Vector2(mid.x, mid.y - 7.0)
			draw_line(hinge, hinge + Vector2(0, 14.0), Color("#C9B99F"), 1.0)
			draw_line(hinge, hinge + Vector2(13.0, 0.0), UI.COL_CORAL, 2.0)
			draw_arc(hinge, 13.0, 0.0, PI * 0.5, 10, Color(0.85, 0.48, 0.32, 0.75), 1.5)
		else:
			var y_min := minf(p0.y, p1.y) - 6.0
			var span_h := absf(p1.y - p0.y) + 12.0
			draw_rect(Rect2(mid.x - 9.0, y_min, 18.0, span_h), Color("#EFE7D6"), true)
			draw_line(Vector2(mid.x - 9.0, y_min), Vector2(mid.x - 9.0, y_min + span_h), UI.COL_INK, 2.0)
			draw_line(Vector2(mid.x + 9.0, y_min), Vector2(mid.x + 9.0, y_min + span_h), UI.COL_INK, 2.0)
			var hinge_v := Vector2(mid.x - 8.0, mid.y)
			draw_line(hinge_v, hinge_v + Vector2(16.0, 0.0), Color("#C9B99F"), 1.0)
			draw_line(hinge_v, hinge_v + Vector2(0.0, -14.0), UI.COL_CORAL, 2.0)
			draw_arc(hinge_v, 14.0, -PI * 0.5, 0.0, 10, Color(0.85, 0.48, 0.32, 0.75), 1.5)

	func _draw_staircase_symbol(sp0: Vector2, sp1: Vector2, f: Font) -> void:
		var mid := Vector2(roundf((sp0.x + sp1.x) * 0.5), roundf(sp1.y))
		draw_dashed_line(sp0, Vector2(mid.x - 16.0, sp0.y), UI.COL_LIGHT_DIM, 2.0, 4.0)
		var st_r := Rect2(Vector2(mid.x - 14.0, minf(sp0.y, sp1.y) - 4.0), Vector2(24.0, 32.0))
		draw_rect(st_r, Color("#EFE8D8"), true)
		draw_rect(st_r, UI.COL_INK, false, 2.0)
		for ti in range(1, 5):
			var ty := st_r.position.y + float(ti) * (st_r.size.y / 5.0)
			draw_line(Vector2(st_r.position.x + 2, ty), Vector2(st_r.end.x - 2, ty), UI.COL_LIGHT_DIM, 1.0)
		draw_line(Vector2(st_r.get_center().x, st_r.end.y - 4), Vector2(st_r.get_center().x, st_r.position.y + 4), UI.COL_CORAL, 1.5)
		draw_dashed_line(Vector2(st_r.end.x, sp1.y), sp1, UI.COL_LIGHT_DIM, 2.0, 4.0)
		if f != null:
			draw_string(f, Vector2(st_r.position.x + 2, st_r.position.y - 4), "楼梯", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, UI.COL_LIGHT_DIM)

	func _draw() -> void:
		var f := UI.get_pixel_font()
		if f == null:
			return
		_draw_drafting_grid()

		var loader: ValleySceneLoader = hud.get("scene_loader") as ValleySceneLoader if hud != null else null
		var cur_path := loader.current_scene_path if loader != null else ""

		# 右上角建筑指北针标尺
		var cx_n := roundf(size.x - 28.0)
		var cy_n := 22.0
		draw_circle(Vector2(cx_n, cy_n), 11.0, Color(0.85, 0.81, 0.73, 0.55))
		draw_line(Vector2(cx_n, cy_n + 6), Vector2(cx_n, cy_n - 6), UI.COL_INK, 2.0)
		draw_colored_polygon(PackedVector2Array([Vector2(cx_n, cy_n - 8), Vector2(cx_n - 4, cy_n - 2), Vector2(cx_n + 4, cy_n - 2)]), UI.COL_CORAL)
		draw_string(f, Vector2(cx_n - 20, cy_n + 4), "北", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, UI.COL_LIGHT_DIM)

		if not stair_link.is_empty():
			_draw_staircase_symbol(stair_link["p0"], stair_link["p1"], f)

		for i in range(room_boxes.size()):
			var rb: Dictionary = room_boxes[i]
			var rect: Rect2 = rb["rect"]
			var r_path := String(rb["path"])
			var is_cur := (r_path == cur_path)
			var is_hov := (i == hovered_idx)
			var box_r := Rect2(rect.position + Vector2(0.0, -2.0 if is_hov else 0.0), rect.size)
			_draw_architectural_room(rb, box_r, is_cur, is_hov, loader)

		for ds in door_segments:
			_draw_doorway_with_swing(ds)

		for i in range(room_boxes.size()):
			var rb: Dictionary = room_boxes[i]
			var rect: Rect2 = rb["rect"]
			var r_path := String(rb["path"])
			var is_cur := (r_path == cur_path)
			var is_hov := (i == hovered_idx)
			var box_r := Rect2(rect.position + Vector2(0.0, -2.0 if is_hov else 0.0), rect.size)

			var is_live_map: bool = bool(rb.get("is_live_island_map", false))
			var is_bldg_pin: bool = bool(rb.get("is_island_building_pin", false))

			if is_cur:
				var pill_r := Rect2(box_r.position + Vector2(8, 8), Vector2(38, 16))
				draw_rect(pill_r, UI.COL_CORAL, true)
				draw_rect(pill_r, UI.COL_INK, false, 1.0)
				draw_string(f, pill_r.position + Vector2(7, 13), "当前", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, UI.COL_INK_DEEP)
			elif is_hov:
				draw_string(f, box_r.position + Vector2(9, 19), "前往", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, UI.COL_MINT_INK)
				draw_texture(UI.get_icon("chevron_right", UI.COL_MINT_INK, 12), box_r.position + Vector2(38, 8))
			elif not is_bldg_pin and not is_live_map:
				var tag_s := String(rb.get("tag", ""))
				if tag_s == "1F":
					tag_s = "一楼"
				elif tag_s == "2F":
					tag_s = "二楼"
				draw_string(f, box_r.position + Vector2(10, 19), tag_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, UI.COL_LIGHT_DIM)

			if not is_live_map:
				var lbl_s := String(rb.get("label", ""))
				var t_col := UI.COL_CORAL_INK if is_cur else UI.COL_LIGHT_TEXT
				var t_sz := f.get_string_size(lbl_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12)
				var tx := box_r.position.x + maxf(6.0, (box_r.size.x - t_sz.x) * 0.5)
				var ty := box_r.position.y + box_r.size.y * (0.60 if is_bldg_pin else 0.56)
				draw_rect(Rect2(Vector2(roundf(tx - 4.0), roundf(ty - 12.0)), Vector2(minf(t_sz.x + 8.0, box_r.size.x - 10.0), 16.0)), Color(1.0, 0.98, 0.94, 0.88), true)
				draw_string(f, Vector2(roundf(tx), roundf(ty)), lbl_s, HORIZONTAL_ALIGNMENT_LEFT, box_r.size.x - 12.0, 12, t_col)

			if is_cur and loader != null and not is_live_map:
				var reg := loader.character_registry
				var pin_x := box_r.end.x - 28.0
				for act in loader.resident_actors:
					if pin_x < box_r.position.x + 46.0 or box_r.size.y < 80.0:
						break
					if is_instance_valid(act):
						var f_tex := UI.get_character_face_icon(reg, act.char_id)
						if f_tex != null:
							var py_pin := box_r.position.y + 8.0
							draw_rect(Rect2(pin_x - 1.0, py_pin - 1.0, 22.0, 22.0), UI.COL_INK, true)
							draw_rect(Rect2(pin_x, py_pin, 20.0, 20.0), Color("#FFFDF7"), true)
							draw_texture_rect(f_tex, Rect2(Vector2(pin_x, py_pin), Vector2(20, 20)), false)
							draw_rect(Rect2(pin_x + 8.0, py_pin + 21.0, 4.0, 3.0), UI.COL_CORAL, true)
							pin_x -= 24.0


# =============================================================================
# 5. 对称三卡串门车票系统：满幅去黑边明信片票 + 虚线邮票本屋寄出/粘贴车票槽
# =============================================================================
class PostcardTicketControl extends Control:
	var on_visit_cb: Callable
	var is_featured: bool = false
	var _hovered: bool = false
	var _inner_box: VBoxContainer
	var _cta_btn: UI.PocketKeyButton

	func _init(
		home_title: String,
		host_subtitle: String,
		host_char_id: String,
		snapshot_tex: Texture2D,
		p_featured: bool,
		reg: ValleyCharacterRegistry,
		on_visit: Callable,
		illustration_kind: String = "atelier"
	) -> void:
		on_visit_cb = on_visit
		is_featured = p_featured
		custom_minimum_size = Vector2(186, 232)
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

		_inner_box = VBoxContainer.new()
		_inner_box.position = Vector2(10, 10)
		_inner_box.size = Vector2(166, 212)
		_inner_box.add_theme_constant_override("separation", 8)
		_inner_box.mouse_filter = Control.MOUSE_FILTER_PASS
		add_child(_inner_box)

		var art := PostcardPhotoView.new(snapshot_tex, illustration_kind)
		art.custom_minimum_size = Vector2(166, 114)
		_inner_box.add_child(art)

		var host_row := HBoxContainer.new()
		host_row.add_theme_constant_override("separation", 7)
		host_row.alignment = BoxContainer.ALIGNMENT_CENTER
		host_row.mouse_filter = Control.MOUSE_FILTER_PASS
		_inner_box.add_child(host_row)

		var face := TextureRect.new()
		face.custom_minimum_size = Vector2(24, 24)
		face.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		face.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		face.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		face.texture = UI.get_character_face_icon(reg, host_char_id)
		face.mouse_filter = Control.MOUSE_FILTER_IGNORE
		host_row.add_child(face)

		var title_col := VBoxContainer.new()
		title_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title_col.add_theme_constant_override("separation", 1)
		title_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var t_lbl := UI.make_label(home_title, UI.COL_LIGHT_TEXT, 12)
		t_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		title_col.add_child(t_lbl)
		var sub_lbl := UI.make_label(host_subtitle, UI.COL_LIGHT_DIM, 12)
		sub_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		title_col.add_child(sub_lbl)
		host_row.add_child(title_col)

		var init_tone := "coral" if is_featured else "normal"
		_cta_btn = UI.PocketKeyButton.new("train", "出发拜访", false, init_tone, Vector2(166, 34), false, "出发拜访" if is_featured else "前往串门")
		_cta_btn.pressed.connect(on_visit_cb)
		_inner_box.add_child(_cta_btn)

		mouse_entered.connect(_on_ticket_hover.bind(true))
		mouse_exited.connect(_on_ticket_hover.bind(false))

	func _on_ticket_hover(state: bool) -> void:
		_hovered = state
		if state:
			UI.play_sfx("hover", self)
		_inner_box.position.y = 8.0 if _hovered else 10.0
		if not is_featured and _cta_btn != null:
			_cta_btn.tone = "mint" if _hovered else "normal"
			_cta_btn.queue_redraw()
		queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			UI.play_sfx("press", self)
			on_visit_cb.call()
			accept_event()

	func _draw() -> void:
		var y_off := -2.0 if _hovered else 0.0
		var w := roundf(size.x)
		var h := roundf(size.y - 4.0)

		draw_rect(Rect2(4, 6, w - 8, h - 2), UI.COL_LIGHT_DROP, true)
		draw_rect(Rect2(4, y_off, w - 8, h), UI.COL_INK, true)
		draw_rect(Rect2(2, y_off + 2, w - 4, h - 4), UI.COL_INK, true)
		draw_rect(Rect2(0, y_off + 4, w, h - 8), UI.COL_INK, true)

		var card_bg := Color("#F7F2E6") if _hovered else UI.COL_LIGHT_SHELL
		draw_rect(Rect2(4, y_off + 2, w - 8, h - 5), card_bg, true)
		draw_rect(Rect2(2, y_off + 4, w - 4, h - 9), card_bg, true)
		draw_rect(Rect2(4, y_off + 2, w - 8, 2), UI.COL_LIGHT_SHELL_HI, true)

		var notch_y := roundf(y_off + 136.0)
		var x_dot := 12.0
		while x_dot < w - 12.0:
			draw_rect(Rect2(x_dot, notch_y, 3.0, 1.0), UI.COL_LIGHT_RULE, true)
			x_dot += 6.0

		draw_rect(Rect2(0, notch_y - 5, 5, 10), UI.COL_INK, true)
		draw_rect(Rect2(0, notch_y - 3, 3, 6), UI.COL_LIGHT_LCD, true)
		draw_rect(Rect2(w - 5, notch_y - 5, 5, 10), UI.COL_INK, true)
		draw_rect(Rect2(w - 3, notch_y - 3, 3, 6), UI.COL_LIGHT_LCD, true)


class PostcardActionStubControl extends Control:
	var feedback: Label
	var btn_share: UI.PocketKeyButton
	var btn_import: UI.PocketKeyButton

	func _init(
		current_room_title: String,
		live_snap_tex: Texture2D,
		on_share: Callable,
		on_import: Callable
	) -> void:
		custom_minimum_size = Vector2(186, 232)
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

		var vbox := VBoxContainer.new()
		vbox.position = Vector2(12, 12)
		vbox.size = Vector2(162, 206)
		vbox.add_theme_constant_override("separation", 7)
		add_child(vbox)

		var stamp_row := HBoxContainer.new()
		stamp_row.add_theme_constant_override("separation", 8)
		stamp_row.alignment = BoxContainer.ALIGNMENT_CENTER
		vbox.add_child(stamp_row)

		var mini_photo := PostcardPhotoView.new(live_snap_tex, "atelier")
		mini_photo.custom_minimum_size = Vector2(58, 42)
		stamp_row.add_child(mini_photo)

		var meta_col := VBoxContainer.new()
		meta_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		meta_col.add_theme_constant_override("separation", 2)
		var tag_l := UI.make_label("本屋车票台", UI.COL_LIGHT_DIM, 12)
		meta_col.add_child(tag_l)
		var rm_l := UI.make_label(current_room_title, UI.COL_LIGHT_TEXT, 12)
		rm_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		meta_col.add_child(rm_l)
		stamp_row.add_child(meta_col)

		var rule := PixelDottedRule.new(UI.COL_LIGHT_RULE)
		rule.custom_minimum_size = Vector2(0, 6)
		vbox.add_child(rule)

		var spacer_top := Control.new()
		spacer_top.custom_minimum_size = Vector2(0, 4)
		vbox.add_child(spacer_top)

		btn_share = UI.PocketKeyButton.new("share", "复制并保存当前房间车票", false, "mint", Vector2(162, 42), false, "复制本屋车票")
		btn_share.pressed.connect(on_share)
		vbox.add_child(btn_share)

		btn_import = UI.PocketKeyButton.new("folder", "从剪贴板粘贴好友车票码", false, "normal", Vector2(162, 42), false, "粘贴车票串门")
		btn_import.pressed.connect(on_import)
		vbox.add_child(btn_import)

		feedback = UI.make_label("", UI.COL_LIGHT_DIM)
		feedback.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		vbox.add_child(feedback)

	func _draw() -> void:
		var w := roundf(size.x)
		var h := roundf(size.y - 4.0)
		draw_rect(Rect2(2, 2, w - 4, h - 4), Color("#F6F2E6"), true)
		var dash_c := Color("#9E9480")
		var x := 6.0
		while x < w - 8.0:
			draw_rect(Rect2(x, 1, 5, 2), dash_c, true)
			draw_rect(Rect2(x, h - 3, 5, 2), dash_c, true)
			x += 9.0
		var y := 6.0
		while y < h - 8.0:
			draw_rect(Rect2(1, y, 2, 5), dash_c, true)
			draw_rect(Rect2(w - 3, y, 2, 5), dash_c, true)
			y += 9.0
		var c_ink := UI.COL_INK
		draw_rect(Rect2(1, 1, 5, 2), c_ink, true)
		draw_rect(Rect2(1, 1, 2, 5), c_ink, true)
		draw_rect(Rect2(w - 6, 1, 5, 2), c_ink, true)
		draw_rect(Rect2(w - 3, 1, 2, 5), c_ink, true)
		draw_rect(Rect2(1, h - 3, 5, 2), c_ink, true)
		draw_rect(Rect2(1, h - 6, 2, 5), c_ink, true)
		draw_rect(Rect2(w - 6, h - 3, 5, 2), c_ink, true)
		draw_rect(Rect2(w - 3, h - 6, 2, 5), c_ink, true)


class PostcardPhotoView extends Control:
	var snap_tex: Texture2D = null
	var illust_kind: String = "atelier"
	static var _pixel_atelier_tex: ImageTexture = null
	static var _pixel_patisserie_tex: ImageTexture = null

	func _init(p_tex: Texture2D, p_kind: String = "atelier") -> void:
		snap_tex = p_tex
		illust_kind = p_kind
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	static func _get_pixel_patisserie_illustration() -> ImageTexture:
		if _pixel_patisserie_tex != null:
			return _pixel_patisserie_tex
		var iw := 102
		var ih := 63
		var img := Image.create(iw, ih, false, Image.FORMAT_RGBA8)
		for y in range(ih):
			var bg := Color("#E7DFF3").lerp(Color("#FAF0E6"), float(y) / 36.0) if y < 36 else Color("#D8C9B6").lerp(Color("#C2B19C"), float(y - 36) / 27.0)
			for x in range(iw):
				img.set_pixel(x, y, bg)
		for y in range(20, 48):
			for x in range(24, 78):
				var wc := Color("#FFF9F0")
				if x == 24 or x == 77 or y == 20 or y == 47:
					wc = Color("#4D393B")
				img.set_pixel(x, y, wc)
		for ry in range(15, 24):
			for rx in range(21, 81):
				var stripe := (((rx - 21) >> 2) % 2 == 0)
				var ac := Color("#9B7EC4") if stripe else Color("#FFF8EE")
				if ry == 15 or ry == 23:
					ac = Color("#422A2D")
				img.set_pixel(rx, ry, ac)
		for wy in range(27, 41):
			for wx in range(30, 56):
				var gc := Color("#FFE7A8") if ((wx + wy) % 5 != 0) else Color("#FFF7D8")
				if wx == 43 or wy == 34:
					gc = Color("#6B5152")
				img.set_pixel(wx, wy, gc)
		for dy in range(28, 47):
			for dx in range(62, 72):
				img.set_pixel(dx, dy, Color("#8CC7BE") if (dx > 62 and dx < 71) else Color("#422A2D"))
		for lx in range(8, 94, 3):
			var ly := 47 + (lx % 4)
			img.set_pixel(lx, ly, Color("#8E6EC2"))
			img.set_pixel(lx, ly + 1, Color("#6A996E"))
		_pixel_patisserie_tex = ImageTexture.create_from_image(img)
		return _pixel_patisserie_tex

	static func _get_pixel_atelier_illustration() -> ImageTexture:
		if _pixel_atelier_tex != null:
			return _pixel_atelier_tex
		var iw := 102
		var ih := 63
		var img := Image.create(iw, ih, false, Image.FORMAT_RGBA8)
		for y in range(ih):
			var sky_c := Color("#F3D5C8").lerp(Color("#FCEEE2"), float(y) / 38.0) if y < 38 else Color("#95C496").lerp(Color("#7EAD83"), float(y - 38) / 25.0)
			for x in range(iw):
				img.set_pixel(x, y, sky_c)

		for y in range(8, 19):
			for x in range(74, 85):
				if Vector2(x - 79, y - 13).length() <= 5.2:
					img.set_pixel(x, y, Color("#FFF9EA"))
		for cx in range(18, 35):
			img.set_pixel(cx, 13, Color("#FFFDF8"))
			img.set_pixel(cx, 14, Color("#FFFDF8"))
		for cx in range(21, 31):
			img.set_pixel(cx, 11, Color("#FFFDF8"))
			img.set_pixel(cx, 12, Color("#FFFDF8"))

		for x in range(6, 96):
			if x % 5 != 0:
				img.set_pixel(x, 35, Color("#D8C3A5"))
				img.set_pixel(x, 36, Color("#C2AA8B"))
				img.set_pixel(x, 37, Color("#D8C3A5"))

		for y in range(23, 45):
			img.set_pixel(19, y, Color("#6D4C3D"))
			img.set_pixel(20, y, Color("#573B2F"))
		for y in range(14, 32):
			for x in range(8, 32):
				var d := Vector2((x - 20) * 0.85, y - 23).length()
				if d <= 9.2:
					var pk := Color("#F6B8C6") if ((x + y) % 3 != 0) else Color("#FFD7E0")
					if y > 27:
						pk = Color("#E096A8")
					img.set_pixel(x, y, pk)

		for y in range(28, 47):
			for x in range(40, 76):
				var wc := Color("#F7EFE0")
				if x == 40 or x == 75 or y == 28 or y == 46 or x == 58:
					wc = Color("#5A3E36")
				img.set_pixel(x, y, wc)
		for y in range(20, 27):
			img.set_pixel(67, y, Color("#8D6D61"))
			img.set_pixel(68, y, Color("#73564C"))
		for ry in range(17, 29):
			var half_span := int(float(ry - 16) * 1.75)
			for rx in range(58 - half_span, 58 + half_span + 1):
				if rx >= 36 and rx < 80:
					var rc := Color("#EE895C") if (ry % 2 == 0) else Color("#DC764B")
					if rx == 58 - half_span or rx == 58 + half_span or ry == 28:
						rc = Color("#422A2D")
					img.set_pixel(rx, ry, rc)
		for wy in range(32, 41):
			var win_xs: Array[int] = [44, 45, 46, 47, 48, 49, 50, 51, 64, 65, 66, 67, 68, 69, 70, 71]
			for wx in win_xs:
				var gc := Color("#FFE699") if ((wx + wy) % 4 != 0) else Color("#FFF4C8")
				if wx in [47, 67] or wy == 36:
					gc = Color("#6D4C3D")
				img.set_pixel(wx, wy, gc)
		for dy in range(34, 46):
			for dx in range(55, 61):
				img.set_pixel(dx, dy, Color("#B87E56") if dx > 55 and dx < 60 else Color("#422A2D"))

		for sy in range(47, 60, 4):
			var off := int(floor(float(sy - 47) / 3.0))
			for sx in range(54 - off, 61 - off):
				img.set_pixel(sx, sy, Color("#DCD4C2"))
				img.set_pixel(sx, sy + 1, Color("#C4BBA7"))
		var fl_xs: Array[int] = [35, 38, 42, 66, 70, 74, 80, 84]
		for fx in fl_xs:
			var fy: int = 47 + (fx % 5)
			img.set_pixel(fx, fy, Color("#EE895C") if fx % 2 == 0 else Color("#FFF3A8"))
			img.set_pixel(fx, fy + 1, Color("#5C8E61"))

		_pixel_atelier_tex = ImageTexture.create_from_image(img)
		return _pixel_atelier_tex

	func _draw() -> void:
		var fallback_tex := _get_pixel_patisserie_illustration() if illust_kind == "patisserie" else _get_pixel_atelier_illustration()
		var tex := snap_tex if snap_tex != null else fallback_tex
		draw_rect(Rect2(Vector2.ZERO, size), UI.COL_INK, true)
		if tex != null:
			draw_texture_rect(tex, Rect2(Vector2(2, 2), size - Vector2(4, 4)), false)

		if size.x >= 120.0:
			var sx := size.x - 26.0
			var sy := 7.0
			var stamp_c := Color(0.28, 0.19, 0.18, 0.50) if snap_tex == null else Color(0.98, 0.95, 0.88, 0.72)
			draw_arc(Vector2(sx + 8, sy + 8), 7.5, 0.0, TAU, 16, stamp_c, 1.5)
			draw_arc(Vector2(sx + 8, sy + 8), 4.8, 0.0, TAU, 12, stamp_c, 1.0)
			for wi in range(3):
				var wy := sy + 4.0 + float(wi) * 4.0
				draw_line(Vector2(sx - 10.0, wy), Vector2(sx - 1.0, wy), stamp_c, 1.0)


# =============================================================================
# 6. 相机三分线取景器覆盖层 (拍立得显影弹出时自动收起左下角标防撞 + 焦段微标)
# =============================================================================
class CameraViewfinderOverlay extends Control:
	var hide_bottom_left_corner: bool = false
	var zoom_label_str: String = "远"

	func _draw() -> void:
		var m := 34.0
		var r := Rect2(Vector2(m, m), size - Vector2(m * 2.0, m * 2.0 + 42.0))
		if r.size.x < 80.0 or r.size.y < 80.0:
			return
		var grid_c := Color(0.98, 0.96, 0.90, 0.18)
		draw_line(Vector2(roundf(r.position.x + r.size.x / 3.0), r.position.y), Vector2(roundf(r.position.x + r.size.x / 3.0), r.end.y), grid_c, 1.0)
		draw_line(Vector2(roundf(r.position.x + r.size.x * 2.0 / 3.0), r.position.y), Vector2(roundf(r.position.x + r.size.x * 2.0 / 3.0), r.end.y), grid_c, 1.0)
		draw_line(Vector2(r.position.x, roundf(r.position.y + r.size.y / 3.0)), Vector2(r.end.x, roundf(r.position.y + r.size.y / 3.0)), grid_c, 1.0)
		draw_line(Vector2(r.position.x, roundf(r.position.y + r.size.y * 2.0 / 3.0)), Vector2(r.end.x, roundf(r.position.y + r.size.y * 2.0 / 3.0)), grid_c, 1.0)

		var br_c := Color("#FAF5E8")
		var sh_c := Color(0.16, 0.12, 0.12, 0.35)
		var L := 22.0
		var w := 3.0
		# 左上
		draw_rect(Rect2(r.position + Vector2(1, 1), Vector2(L, w)), sh_c, true)
		draw_rect(Rect2(r.position + Vector2(1, 1), Vector2(w, L)), sh_c, true)
		draw_rect(Rect2(r.position, Vector2(L, w)), br_c, true)
		draw_rect(Rect2(r.position, Vector2(w, L)), br_c, true)
		# 右上
		draw_rect(Rect2(Vector2(r.end.x - L + 1, r.position.y + 1), Vector2(L, w)), sh_c, true)
		draw_rect(Rect2(Vector2(r.end.x - w + 1, r.position.y + 1), Vector2(w, L)), sh_c, true)
		draw_rect(Rect2(Vector2(r.end.x - L, r.position.y), Vector2(L, w)), br_c, true)
		draw_rect(Rect2(Vector2(r.end.x - w, r.position.y), Vector2(w, L)), br_c, true)
		# 左下 (当左下拍立得相纸上浮显影时自动收起，彻底消除角标与相纸重叠!)
		if not hide_bottom_left_corner:
			draw_rect(Rect2(Vector2(r.position.x + 1, r.end.y - w + 1), Vector2(L, w)), sh_c, true)
			draw_rect(Rect2(Vector2(r.position.x + 1, r.end.y - L + 1), Vector2(w, L)), sh_c, true)
			draw_rect(Rect2(Vector2(r.position.x, r.end.y - w), Vector2(L, w)), br_c, true)
			draw_rect(Rect2(Vector2(r.position.x, r.end.y - L), Vector2(w, L)), br_c, true)
		# 右下
		draw_rect(Rect2(Vector2(r.end.x - L + 1, r.end.y - w + 1), Vector2(L, w)), sh_c, true)
		draw_rect(Rect2(Vector2(r.end.x - w + 1, r.end.y - L + 1), Vector2(w, L)), sh_c, true)
		draw_rect(Rect2(Vector2(r.end.x - L, r.end.y - w), Vector2(L, w)), br_c, true)
		draw_rect(Rect2(Vector2(r.end.x - w, r.end.y - L), Vector2(w, L)), br_c, true)

		# 中心极轻柔十字对焦准星
		var cc := r.get_center().round()
		draw_rect(Rect2(cc - Vector2(6, 0), Vector2(13, 1)), Color(0.98, 0.96, 0.90, 0.36), true)
		draw_rect(Rect2(cc - Vector2(0, 6), Vector2(1, 13)), Color(0.98, 0.96, 0.90, 0.36), true)
