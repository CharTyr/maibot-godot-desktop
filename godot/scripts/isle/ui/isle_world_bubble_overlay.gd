extends Control
class_name IsleWorldBubbleOverlay
## Crisp HUD-resolution anti-occlusion World Speech & Wish Bubble Overlay for MaiValley Isle.
## Delegates active ValleyResidentActor bubbles (hud_bubble_delegate = true) to native screen resolution:
##   - Rounded Millennium pixel-stepped warm hardware palette (COL_LINE #5A544A, LCD cream #FBF9F0, zero pure black)
##   - Strict 12px integer pixel typography (IsleMillenniumTheme.get_body_font(), TEXTURE_FILTER_NEAREST, zero ghosting)
##   - Chinese Kinsoku line-wrapping (head/tail punctuation rules, max 2 lines, bounded width & cache)
##   - Fast anti-occlusion solver: (0,0) zero-penalty fast-path + <=12 obstacle-aware spiral candidates + branch-and-bound
##   - Automatic top-edge left/right side-tail flip, 140ms ease-out-back pop-in, smooth exp(-18*dt) shift lerp
##   - Stage 8 stepped cloud silhouette + 2 thought dots for wish bubbles (`wish:*`)
##   - Zero lazy modal instantiation (uses IsleUiRoot.peek_modal) & set_process(false) when idle.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const UI = preload("res://scripts/valley_pocket_ui_theme.gd")

const KINSOKU_HEAD_FORBIDDEN: String = "。，！？、：；》）」』】”’…—～·.,!?;:)]}"
const KINSOKU_TAIL_FORBIDDEN: String = "「『（【《“‘([{"
const OFFSCREEN_CULL_MARGIN_PX: float = 80.0
const VP_W: float = 448.0
const VP_H: float = 284.0
const MAX_VISIBLE_BUBBLES: int = 8
const MAX_PLACEMENT_CANDIDATES: int = 12
const MAX_WRAP_CACHE: int = 128

const SPIRAL_OFFSETS: Array[Vector2] = [
	Vector2(0.0, -24.0),
	Vector2(0.0, -48.0),
	Vector2(44.0, 0.0),
	Vector2(-44.0, 0.0),
	Vector2(44.0, -28.0),
	Vector2(-44.0, -28.0),
	Vector2(88.0, 0.0),
	Vector2(-88.0, 0.0),
	Vector2(0.0, -84.0),
	Vector2(0.0, 28.0),
	Vector2(132.0, 0.0),
	Vector2(-132.0, 0.0),
]

var ui_root: CanvasLayer = null
var kernel: Node = null
func _is_suspended_for_pet() -> bool:
	return ui_root != null and is_instance_valid(ui_root) and bool(ui_root.get("_desktop_pet_suspended"))


var suppressed_for_capture: bool = false:
	set(v):
		if suppressed_for_capture == v:
			return
		suppressed_for_capture = v
		_last_settled_sig = 0
		if not v and not _is_suspended_for_pet() and _has_any_active_bubble_quick():
			set_process(true)
		queue_redraw()

var _anim_states: Dictionary = {} # char_id -> {pop: float, shift: Vector2, has_shift: bool, sig: String}
var _bound_actor_ids: Dictionary = {}
var _hooked_container_ids: Dictionary = {}
var _scratch_live_cids: Dictionary = {}
var _scratch_live_iids: Dictionary = {}
var _wrap_cache: Dictionary = {} # "text|fsize|max_w|hard_w" -> PackedStringArray
var _had_active_last_frame: bool = false
var _shift_animating: bool = false
var _last_settled_sig: int = 0
var _last_delta: float = 0.016

# Per-frame shared collections between _process() and _draw()
var _frame_cache_tick: int = -1
var _frame_actors: Array[ValleyResidentActor] = []
var _frame_obstacles: Array[Rect2] = []

var last_placed_rects: Array[Rect2] = []
var last_placed_by_char: Dictionary = {}


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func setup(p_ui_root: CanvasLayer, p_kernel: Node) -> void:
	ui_root = p_ui_root
	kernel = p_kernel
	_hooked_container_ids.clear()
	_hook_actor_containers()
	set_process(true)


func notify_actors_changed() -> void:
	_hook_actor_containers()
	_last_settled_sig = 0
	if not _is_suspended_for_pet():
		set_process(true)
	queue_redraw()


func _peek_ui_modal(key: String) -> Control:
	if ui_root == null or not is_instance_valid(ui_root):
		return null
	if ui_root.has_method("peek_modal"):
		return ui_root.call("peek_modal", key) as Control
	return ui_root.get(key) as Control


func _hook_container(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	var iid := node.get_instance_id()
	if _hooked_container_ids.has(iid):
		return
	_hooked_container_ids[iid] = true
	if not node.child_entered_tree.is_connected(_on_container_child_entered):
		node.child_entered_tree.connect(_on_container_child_entered)


func _hook_actor_containers() -> void:
	if kernel == null or not is_instance_valid(kernel):
		return
	var wp: Node = kernel.get("world_props") as Node
	if wp != null and is_instance_valid(wp):
		_hook_container(wp)
		var npcs_r: Node = wp.get("_npcs_root") as Node
		if npcs_r != null and is_instance_valid(npcs_r):
			_hook_container(npcs_r)
	var istage: Node = kernel.get("_interior_stage") as Node
	if istage != null and is_instance_valid(istage):
		_hook_container(istage)
		var in_holder: Node = istage.get("_indoor_npcs_holder") as Node
		if in_holder != null and is_instance_valid(in_holder):
			_hook_container(in_holder)
	var hpeers_v: Variant = kernel.get("_harbor_peers")
	if is_instance_valid(hpeers_v) and hpeers_v is Node:
		var hpeers := hpeers_v as Node
		var proot_v: Variant = hpeers.get("peers_root")
		if is_instance_valid(proot_v) and proot_v is Node:
			_hook_container(proot_v as Node)
		var in_proot_v: Variant = hpeers.get("indoor_peers_root")
		if is_instance_valid(in_proot_v) and in_proot_v is Node:
			_hook_container(in_proot_v as Node)


func _bind_actor(act: ValleyResidentActor) -> void:
	if act == null or not is_instance_valid(act):
		return
	if not act.hud_bubble_delegate:
		act.set_hud_bubble_delegate(true)
	var iid := act.get_instance_id()
	if not _bound_actor_ids.has(iid):
		_bound_actor_ids[iid] = true
		if not act.bubble_changed.is_connected(_on_actor_bubble_changed):
			act.bubble_changed.connect(_on_actor_bubble_changed)


func _on_container_child_entered(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	if node is ValleyResidentActor:
		var act := node as ValleyResidentActor
		_bind_actor(act)
		if not _is_suspended_for_pet():
			set_process(true)
		return
	var nm := String(node.name)
	if nm == "InteriorNpcs" or nm == "NpcsRoot" or nm == "HarborPeersRoot" or nm == "HarborIndoorPeersRoot" or nm.find("Npc") >= 0:
		_hook_container(node)
		for ch in node.get_children():
			if ch is ValleyResidentActor:
				_bind_actor(ch as ValleyResidentActor)
		if not _is_suspended_for_pet():
			set_process(true)


func _get_harbor_cafe_plaque_info() -> Dictionary:
	if kernel == null or not is_instance_valid(kernel):
		return {}
	if not (kernel.has_method("is_on_harbor") and bool(kernel.call("is_on_harbor"))):
		return {}
	var istage: Node = kernel.get("_interior_stage") as Node
	if istage != null and (istage.get("is_active") == true):
		return {}
	var wp: Node = kernel.get("world_props") as Node
	if wp == null or not is_instance_valid(wp) or not wp.has_method("get_harbor_cafe_occupancy_state"):
		return {}
	var st: Dictionary = wp.call("get_harbor_cafe_occupancy_state") as Dictionary
	var cnt := int(st.get("count", 0))
	if cnt < 1:
		return {}
	var anc_v: Variant = wp.call("get_harbor_cafe_plaque_anchor_world") if wp.has_method("get_harbor_cafe_plaque_anchor_world") else null
	var has_anchor := (anc_v is Vector3) and bool(st.get("plaque_visible", false))
	var label_s := String(st.get("label_text", ""))
	if label_s.is_empty():
		label_s = "屋内 %d 人" % cnt
	return {
		"count": cnt,
		"text": label_s,
		"has_anchor": has_anchor,
		"anchor_world": (anc_v as Vector3) if has_anchor else Vector3.ZERO,
	}


func _occupancy_plaques() -> Array:
	if kernel != null and kernel.has_method("is_home_multiplayer") and kernel.is_home_multiplayer():
		return kernel.home_visit.plaques.values() if kernel.multiplayer_zone() == "outdoors" else []
	var cafe := _get_harbor_cafe_plaque_info()
	return [] if cafe.is_empty() else [cafe]


func _cabin_wing_plaques() -> Array:
	if kernel == null or not is_instance_valid(kernel):
		return []
	var istage: Node = kernel.get("_interior_stage") as Node if is_instance_valid(kernel.get("_interior_stage")) else null
	if istage == null or not bool(istage.get("is_active")):
		return []
	if String(istage.get("site_id")) != "manager_cabin" or String(istage.get("room_id")) != "main":
		return []
	var spec_v: Variant = istage.get("current_spec")
	if not (spec_v is Dictionary):
		return []
	var spec := spec_v as Dictionary
	var rsb := load("res://scripts/room_shell_builder.gd") as Script
	if rsb == null:
		return []
	var origin: Vector3 = (istage as Node3D).global_position if (istage is Node3D) else Vector3.ZERO
	var out: Array = []
	for door_v in (rsb.call("doors", spec) as Array):
		if not (door_v is Dictionary):
			continue
		var door := door_v as Dictionary
		var d_target := String(door.get("target", ""))
		var txt := "家具区" if d_target == "left" else ("服装区" if d_target == "clothes" else "工具杂货")
		var dot_col := Color("#C2764B") if d_target == "left" else (Color("#B65769") if d_target == "clothes" else Color("#548C58"))
		var dc: Vector3 = rsb.call("room_door_center_for", spec, door) as Vector3
		out.append({
			"target": d_target,
			"text": txt,
			"dot_color": dot_col,
			"anchor_world": origin + dc + Vector3(0.0, 4.18, 0.56),
		})
	return out


func _has_any_active_bubble_quick() -> bool:
	if not _occupancy_plaques().is_empty() or not _cabin_wing_plaques().is_empty():
		return true
	for act in _collect_live_actors():
		if not act.active_bubble_info.is_empty() and act.bubble_mi != null and act.bubble_mi.visible:
			return true
	return false


func _collect_live_actors() -> Array[ValleyResidentActor]:
	var out: Array[ValleyResidentActor] = []
	if kernel == null or not is_instance_valid(kernel):
		return out
	## R2-R.1: `is_instance_valid()` is ALWAYS checked BEFORE `as` / `is` (a freed object cast
	## raises "Trying to cast a freed object").
	var pa_v: Variant = kernel.get("player_actor")
	if is_instance_valid(pa_v) and pa_v is ValleyResidentActor:
		out.append(pa_v as ValleyResidentActor)
	var istage: Node = kernel.get("_interior_stage") as Node if is_instance_valid(kernel.get("_interior_stage")) else null
	var is_in: bool = (istage != null and (istage.get("is_active") == true))
	if is_in:
		var in_map: Variant = istage.get("_indoor_npc_actors")
		if in_map is Dictionary:
			for act_v in (in_map as Dictionary).values():
				if is_instance_valid(act_v) and act_v is ValleyResidentActor:
					out.append(act_v as ValleyResidentActor)
	else:
		var wp_v: Variant = kernel.get("world_props")
		var wp: Node = wp_v as Node if is_instance_valid(wp_v) else null
		if wp != null:
			var out_map: Variant = wp.get("_npc_actors")
			if out_map is Dictionary:
				for act_v in (out_map as Dictionary).values():
					if is_instance_valid(act_v) and act_v is ValleyResidentActor:
						out.append(act_v as ValleyResidentActor)
	var hpeers_v: Variant = kernel.get("_harbor_peers")
	if is_instance_valid(hpeers_v) and hpeers_v is Node and (hpeers_v as Node).has_method("get_all_peer_actors"):
		var p_acts: Variant = (hpeers_v as Node).call("get_all_peer_actors")
		if p_acts is Array:
			for pact_v in (p_acts as Array):
				if is_instance_valid(pact_v) and pact_v is ValleyResidentActor:
					var pact := pact_v as ValleyResidentActor
					if pact.visible and not bool(pact.get_meta("harbor_sleeping", false)):
						out.append(pact)
	return out


func _emote_icon_and_color(emote_id: String) -> Array:
	var e := emote_id.strip_edges().to_lower()
	match e:
		"heart", "love", "like":
			return ["heart", Color("#D85858"), Color("#FFF7F3")]
		"music", "note", "sing":
			return ["music", Color("#4D8C8A"), Color("#F5FBFA")]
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
		"sleep", "zzz", "nap":
			return ["moon", Color("#4C72A8"), Color("#F6F8FC")]
		"sparkle", "star", "idea", "happy":
			return ["sparkle", Color("#C98A2E"), Color("#FFFDF4")]
		"chat", "greet", "wave":
			return ["chat", Color("#5B785A"), Color("#FBF9F0")]
	if e.is_empty() or e == "none":
		return ["", M.COL_INK_DEEP, M.COL_SCREEN]
	return ["sparkle", Color("#C98A2E"), M.COL_SCREEN]


func _resolve_icon_texture(icon_id: String, col: Color, use_custom_tint: bool = true) -> Texture2D:
	if icon_id.is_empty():
		return null
	# Always keep cached duotone icons opaque (apply fade alpha at draw_texture time so cache never explodes!)
	var tint_opaque := Color(col.r, col.g, col.b, 1.0)
	return M.get_duotone_icon(icon_id, 12, false, tint_opaque if use_custom_tint else Color(0, 0, 0, 0))


func _ui_scale_f() -> float:
	if ui_root != null and ui_root.get("ui_pixel_scale") != null:
		return maxf(1.0, float(ui_root.get("ui_pixel_scale")))
	return 1.0


func _world_to_hud(game_c: Node, cam: Camera3D, world_p: Vector3, win_sz: Vector2) -> Vector2:
	var vp_pt := cam.unproject_position(world_p)
	if game_c != null and game_c.has_method("sub_vp_to_screen"):
		var scr_pt := game_c.call("sub_vp_to_screen", vp_pt) as Vector2
		if ui_root != null and ui_root.has_method("screen_to_ui"):
			return ui_root.call("screen_to_ui", scr_pt) as Vector2
		return scr_pt / _ui_scale_f()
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


func _wrap_pixel_lines(font: Font, text_s: String, fsize: int, max_w: float, hard_max_w: float = -1.0) -> PackedStringArray:
	var clean := text_s.replace("\r\n", " ").replace("\n", " ").replace("\r", " ").strip_edges()
	if clean.is_empty():
		return PackedStringArray()
	var eff_hard := maxf(max_w, hard_max_w) if hard_max_w > 0.0 else (max_w + 14.0)
	var ck := "%s|%d|%d|%d" % [clean, fsize, int(roundf(max_w)), int(roundf(eff_hard))]
	if _wrap_cache.has(ck):
		return _wrap_cache[ck] as PackedStringArray
	if font.get_string_size(clean, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x <= max_w:
		var single := PackedStringArray([clean])
		if _wrap_cache.size() >= MAX_WRAP_CACHE:
			_wrap_cache.clear()
		_wrap_cache[ck] = single
		return single
	var lines := PackedStringArray()
	var cur := ""
	var consumed := 0
	var squeeze_limit := minf(max_w + 14.0, eff_hard)
	for i in range(clean.length()):
		var ch := clean.substr(i, 1)
		var cand := cur + ch
		if not cur.is_empty() and font.get_string_size(cand, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x > max_w:
			# Kinsoku: closing punctuation never wraps alone onto the start of a new line,
			# while strictly respecting hard_max_w so compact bubbles NEVER overflow!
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
			font.get_string_size(l1 + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x > eff_hard
			or l1.substr(l1.length() - 1, 1) in KINSOKU_TAIL_FORBIDDEN
		):
			l1 = l1.substr(0, l1.length() - 1)
		lines[1] = (l1 + "…") if not l1.is_empty() else "…"
	if _wrap_cache.size() >= MAX_WRAP_CACHE:
		_wrap_cache.clear()
	_wrap_cache[ck] = lines
	return lines


func _collect_open_ui_obstacles(win_sz: Vector2) -> Array[Rect2]:
	var obstacles: Array[Rect2] = []
	if ui_root == null or not is_instance_valid(ui_root):
		return obstacles
	var hud_n: Variant = ui_root.get("hud")
	if hud_n != null and is_instance_valid(hud_n) and hud_n.has_method("get_obstacle_rects"):
		var h_rects: Array = hud_n.call("get_obstacle_rects") as Array
		for rv in h_rects:
			if rv is Rect2 and (rv as Rect2).has_area():
				obstacles.append((rv as Rect2).grow(4.0))
	var hb_ov_v: Variant = ui_root.get("harbor_overlay")
	if is_instance_valid(hb_ov_v) and hb_ov_v is Control:
		var hb_ov := hb_ov_v as Control
		if hb_ov.visible and hb_ov.has_method("get_obstacle_rects"):
			var hb_rects: Array = hb_ov.call("get_obstacle_rects") as Array
			for hrv in hb_rects:
				if hrv is Rect2 and (hrv as Rect2).has_area():
					obstacles.append((hrv as Rect2).grow(4.0))
	var ctx_m: Control = ui_root.get("context_menu") as Control
	if ctx_m != null and is_instance_valid(ctx_m) and ctx_m.visible:
		var menu_r: Variant = ctx_m.get("_panel_rect")
		if menu_r is Rect2 and (menu_r as Rect2).has_area():
			obstacles.append((menu_r as Rect2).grow(6.0))
	var dlg: Control = ui_root.get("dialogue") as Control
	if dlg != null and is_instance_valid(dlg) and (dlg.get("is_open") == true):
		var dh := clampf(win_sz.y * 0.28, 108.0, 196.0)
		obstacles.append(Rect2(Vector2(win_sz.x * 0.14, win_sz.y - dh - 14.0), Vector2(win_sz.x * 0.72, dh + 14.0)))
	# Use non-materializing peek_modal() so idle/bubble frames NEVER trigger lazy modal instantiation!
	var dec: Control = _peek_ui_modal("decor_ui")
	if dec != null and is_instance_valid(dec) and (dec.get("is_open") == true):
		obstacles.append(Rect2(Vector2(0.0, win_sz.y - 118.0), Vector2(win_sz.x, 118.0)))
	var odec: Control = _peek_ui_modal("outdoor_decor_ui")
	if odec != null and is_instance_valid(odec) and (odec.get("is_open") == true):
		obstacles.append(Rect2(Vector2(0.0, win_sz.y - 118.0), Vector2(win_sz.x, 118.0)))
	var tbar: Control = _peek_ui_modal("terraforming_bar")
	if tbar != null and is_instance_valid(tbar) and (tbar.get("is_active") == true or tbar.visible):
		obstacles.append(Rect2(Vector2(0.0, win_sz.y - 84.0), Vector2(win_sz.x, 84.0)))
	var tray: Control = _peek_ui_modal("cabin_shelf_tray")
	if tray != null and is_instance_valid(tray) and tray.get("is_open") == true:
		var tray_r: Variant = tray.get("_panel_rect")
		if tray_r is Rect2 and (tray_r as Rect2).has_area():
			obstacles.append((tray_r as Rect2).grow(6.0))
	return obstacles


func _resolve_full_text_for_cid(cid: String, fallback_text: String) -> String:
	for act in _collect_live_actors():
		if act.char_id == cid:
			if not act.active_bubble_info.is_empty():
				return String(act.active_bubble_info.get("full_text", act.active_bubble_info.get("text", fallback_text)))
			break
	return fallback_text


func _on_actor_bubble_changed(cid: String, emote_s: String, text_s: String, is_shown: bool) -> void:
	if is_shown:
		var full_t := _resolve_full_text_for_cid(cid, text_s)
		var sig := emote_s + "|" + full_t
		var prev_st: Variant = _anim_states.get(cid, null)
		# Avoid resetting pop animation on multi-page advance of the exact same full_text!
		if prev_st is Dictionary and String((prev_st as Dictionary).get("sig", "")) == sig:
			_last_settled_sig = 0
			if not _is_suspended_for_pet():
				set_process(true)
				queue_redraw()
			return
		_anim_states[cid] = {
			"pop": 0.01,
			"shift": Vector2.ZERO,
			"has_shift": false,
			"sig": sig,
		}
		_last_settled_sig = 0
		if not _is_suspended_for_pet():
			set_process(true)
	else:
		_anim_states.erase(cid)
		_last_settled_sig = 0
		if not _is_suspended_for_pet():
			set_process(true)
	if not _is_suspended_for_pet():
		queue_redraw()


static func _hash_obstacles(obstacles: Array[Rect2]) -> int:
	var h: int = obstacles.size() * 65537
	for r in obstacles:
		h ^= (int(roundf(r.position.x)) * 73856093) ^ (int(roundf(r.position.y)) * 19349663) ^ (int(roundf(r.size.x)) * 83492791) ^ (int(roundf(r.size.y)) * 40503)
	return h


func _process(delta: float) -> void:
	_last_delta = clampf(delta, 0.001, 0.1)
	if kernel == null or not is_instance_valid(kernel) or _is_suspended_for_pet():
		set_process(false)
		return
	_hook_actor_containers()
	var actors := _collect_live_actors()
	var has_active := false
	var has_wish := false
	var animating := _shift_animating
	var frame_sig: int = int(size.x) * 73856093 ^ int(size.y) * 19349663 ^ (1 if suppressed_for_capture else 0)
	var game_c: Node = kernel.get("game") as Node
	if game_c != null:
		var cam: Camera3D = game_c.get("pixel_cam") as Camera3D
		if cam != null:
			var cp := cam.global_position
			var cr := cam.global_rotation
			frame_sig ^= (int(roundf(cp.x * 32.0)) * 83492791) ^ (int(roundf(cp.y * 32.0)) * 2654435761) ^ (int(roundf(cp.z * 32.0)) * 40503) ^ int(roundf(cam.size * 64.0)) ^ (int(roundf(cr.y * 200.0)) * 97)
	_scratch_live_cids.clear()
	_scratch_live_iids.clear()
	for act in actors:
		_scratch_live_cids[act.char_id] = true
		var iid := act.get_instance_id()
		_scratch_live_iids[iid] = true
		_bind_actor(act)
		var ap := act.global_position
		var ainfo_p: Dictionary = act.get_bubble_anchor_info()
		var posture_bits: int = (1 if bool(ainfo_p.get("is_lying", false)) else 0) | (2 if bool(ainfo_p.get("has_umbrella", false)) else 0)
		frame_sig ^= (int(roundf(ap.x * 32.0)) * 131) ^ (int(roundf(ap.y * 32.0)) * 257) ^ (int(roundf(ap.z * 32.0)) * 521) ^ (posture_bits * 997)
		if not act.active_bubble_info.is_empty() and act.bubble_mi != null and act.bubble_mi.visible:
			has_active = true
			var cid := act.char_id
			var em_raw := String(act.active_bubble_info.get("emote", ""))
			if String(act.active_bubble_info.get("kind", "")) == "wish" or em_raw.strip_edges().to_lower().begins_with("wish:"):
				has_wish = true
			var full_t := String(act.active_bubble_info.get("full_text", act.active_bubble_info.get("text", "")))
			var sig := em_raw + "|" + full_t
			frame_sig ^= sig.hash()
			var st: Dictionary = _anim_states.get(cid, {"pop": 0.01, "shift": Vector2.ZERO, "has_shift": false, "sig": sig})
			if String(st.get("sig", "")) != sig:
				st["pop"] = 0.01
				st["has_shift"] = false
				st["sig"] = sig
				animating = true
			var cur_p := float(st.get("pop", 1.0))
			if cur_p < 1.0:
				if DisplayServer.get_name() == "headless":
					cur_p = 1.0
				else:
					cur_p = minf(1.0, cur_p + delta / 0.15)
				st["pop"] = cur_p
				animating = true
			_anim_states[cid] = st
	if _bound_actor_ids.size() > _scratch_live_iids.size():
		for k_iid in _bound_actor_ids.keys():
			if not _scratch_live_iids.has(k_iid):
				_bound_actor_ids.erase(k_iid)
	if _anim_states.size() > _scratch_live_cids.size():
		for k_cid in _anim_states.keys():
			if not _scratch_live_cids.has(k_cid):
				_anim_states.erase(k_cid)

	for plaque_info in _occupancy_plaques():
		has_active = true
		if bool(plaque_info.get("has_anchor", false)):
			var pa_w: Vector3 = plaque_info["anchor_world"] as Vector3
			frame_sig ^= (int(plaque_info["count"]) * 4099) ^ (int(roundf(pa_w.x * 16.0)) * 733) ^ (int(roundf(pa_w.z * 16.0)) * 1511)
		else:
			frame_sig ^= (int(plaque_info["count"]) * 8191)

	for wing_info in _cabin_wing_plaques():
		has_active = true
		var wa_w: Vector3 = wing_info["anchor_world"] as Vector3
		frame_sig ^= (String(wing_info["target"]).hash() * 31) ^ (int(roundf(wa_w.x * 16.0)) * 1019) ^ (int(roundf(wa_w.z * 16.0)) * 2027)

	if has_active:
		var obs := _collect_open_ui_obstacles(size)
		_frame_actors = actors
		_frame_obstacles = obs
		_frame_cache_tick = Engine.get_process_frames()
		frame_sig ^= _hash_obstacles(obs)
		if has_wish and not IsleMotionScript.is_reduced_motion():
			frame_sig ^= int(Time.get_ticks_msec() / 120) * 19937
		if animating or not _had_active_last_frame or frame_sig != _last_settled_sig:
			_last_settled_sig = frame_sig
			queue_redraw()
		_had_active_last_frame = true
		return

	_frame_actors.clear()
	_frame_obstacles.clear()
	_frame_cache_tick = -1
	_shift_animating = false
	if _had_active_last_frame:
		_last_settled_sig = 0
		_had_active_last_frame = false
		queue_redraw()
	# Sleep completely (0 CPU cost/frame) once player actor is mounted and no bubbles are visible;
	# wakes instantly via bubble_changed or container child_entered_tree!
	if kernel.get("player_actor") != null:
		set_process(false)


static func _eval_candidate_penalty(
	cand_r: Rect2, eff_dx: float, eff_dy: float,
	char_id: String, placed_bubbles: Array[Rect2], ui_obstacles: Array[Rect2],
	face_guards: Array[Dictionary], best_pen: float
) -> float:
	# Strongly prefer staying horizontally centered above the speaker's head over drifting sideways!
	var pen := absf(eff_dx) * 1.45 + absf(eff_dy) * 0.55
	if pen >= best_pen:
		return pen
	# Branch-and-bound: check highest-weight collisions first for immediate early pruning!
	for pb in placed_bubbles:
		var grow_pb := pb.grow(4.0)
		if cand_r.intersects(grow_pb):
			var b_inter := cand_r.intersection(grow_pb)
			pen += 1000000.0 + b_inter.size.x * b_inter.size.y * 50.0
			if pen >= best_pen:
				return pen
	for obs_r in ui_obstacles:
		if cand_r.intersects(obs_r):
			var o_inter := cand_r.intersection(obs_r)
			pen += 12000.0 + o_inter.size.x * o_inter.size.y * 6.0
			if pen >= best_pen:
				return pen
	for fg in face_guards:
		var fg_r: Rect2 = fg["rect"]
		if cand_r.intersects(fg_r):
			var inter := cand_r.intersection(fg_r)
			var w_mult := 1.4 if String(fg["cid"]) == char_id else 4.5
			pen += (4000.0 + inter.size.x * inter.size.y * 2.0) * w_mult
			if pen >= best_pen:
				return pen
	return pen


func _solve_bubble_shift(
	char_id: String, base_pos: Vector2, anchor_sp: Vector2,
	box_w: float, box_h: float, tail_pad_h: float,
	near_top_edge: bool, zoom_scale: float,
	side_margin: float, top_safe_y: float, bot_safe_y: float, win_sz: Vector2,
	placed_bubbles: Array[Rect2], ui_obstacles: Array[Rect2], face_guards: Array[Dictionary]
) -> Vector2:
	var max_x := maxf(side_margin, win_sz.x - box_w - side_margin)
	var max_y := maxf(top_safe_y, bot_safe_y - box_h - tail_pad_h)
	var total_h := box_h + tail_pad_h

	# Fast-path: test (0, 0) first! If unoccluded & unclipped, accept immediately in O(F+U+B) with 1 eval!
	var c0_x := roundf(clampf(base_pos.x, side_margin, max_x))
	var c0_y := roundf(clampf(base_pos.y, top_safe_y, max_y))
	var r0 := Rect2(Vector2(c0_x, c0_y), Vector2(box_w, total_h))
	var best_shift := Vector2(c0_x - base_pos.x, c0_y - base_pos.y)
	var best_pen := _eval_candidate_penalty(r0, best_shift.x, best_shift.y, char_id, placed_bubbles, ui_obstacles, face_guards, 1e12)
	if not near_top_edge and best_pen < 3500.0 and absf(best_shift.x) < 0.5 and absf(best_shift.y) < 0.5:
		return best_shift

	# Build <= MAX_PLACEMENT_CANDIDATES (12) deduplicated obstacle-aware + spiral candidates!
	var seen_keys: Dictionary = {Vector2i(int(c0_x), int(c0_y)): true}
	var cands: Array[Vector2] = []

	if near_top_edge:
		var face_clear_x := 28.0 * zoom_scale
		var side_y := maxf(top_safe_y, anchor_sp.y - box_h * 0.5)
		cands.append(Vector2(anchor_sp.x + face_clear_x, side_y))
		cands.append(Vector2(anchor_sp.x - face_clear_x - box_w, side_y))

	# Obstacle-aware escapes strictly for rects that actually collide with r0!
	for pb in placed_bubbles:
		if r0.intersects(pb.grow(4.0)):
			cands.append(Vector2(base_pos.x, pb.position.y - box_h - 14.0))
			cands.append(Vector2(pb.end.x + 8.0, base_pos.y))
			cands.append(Vector2(pb.position.x - box_w - 8.0, base_pos.y))
			if cands.size() >= 6:
				break
	if cands.size() < 8:
		for obs_r in ui_obstacles:
			if r0.intersects(obs_r):
				cands.append(Vector2(base_pos.x, obs_r.end.y + 8.0))
				cands.append(Vector2(base_pos.x, obs_r.position.y - box_h - 10.0))
				cands.append(Vector2(obs_r.end.x + 8.0, base_pos.y))
				cands.append(Vector2(obs_r.position.x - box_w - 8.0, base_pos.y))
				if cands.size() >= 8:
					break
	if cands.size() < 10:
		for fg in face_guards:
			var fg_r: Rect2 = fg["rect"]
			if r0.intersects(fg_r):
				cands.append(Vector2(base_pos.x, fg_r.position.y - total_h - 3.0))
				cands.append(Vector2(fg_r.end.x + 8.0, base_pos.y))
				cands.append(Vector2(fg_r.position.x - box_w - 8.0, base_pos.y))
				if cands.size() >= 10:
					break

	var evaluated := 1
	for raw_pos in cands:
		if evaluated >= MAX_PLACEMENT_CANDIDATES:
			break
		var cx := roundf(clampf(raw_pos.x, side_margin, max_x))
		var cy := roundf(clampf(raw_pos.y, top_safe_y, max_y))
		var key := Vector2i(int(cx), int(cy))
		if seen_keys.has(key):
			continue
		seen_keys[key] = true
		evaluated += 1
		var eff_dx := cx - base_pos.x
		var eff_dy := cy - base_pos.y
		var pen := _eval_candidate_penalty(Rect2(Vector2(cx, cy), Vector2(box_w, total_h)), eff_dx, eff_dy, char_id, placed_bubbles, ui_obstacles, face_guards, best_pen)
		if pen < best_pen:
			best_pen = pen
			best_shift = Vector2(eff_dx, eff_dy)
			if best_pen < 0.01:
				return best_shift

	# Compact spiral fallback filling remaining budget up to MAX_PLACEMENT_CANDIDATES (12)
	for off in SPIRAL_OFFSETS:
		if evaluated >= MAX_PLACEMENT_CANDIDATES:
			break
		var cx := roundf(clampf(base_pos.x + off.x, side_margin, max_x))
		var cy := roundf(clampf(base_pos.y + off.y, top_safe_y, max_y))
		var key := Vector2i(int(cx), int(cy))
		if seen_keys.has(key):
			continue
		seen_keys[key] = true
		evaluated += 1
		var eff_dx := cx - base_pos.x
		var eff_dy := cy - base_pos.y
		var pen := _eval_candidate_penalty(Rect2(Vector2(cx, cy), Vector2(box_w, total_h)), eff_dx, eff_dy, char_id, placed_bubbles, ui_obstacles, face_guards, best_pen)
		if pen < best_pen:
			best_pen = pen
			best_shift = Vector2(eff_dx, eff_dy)
			if best_pen < 0.01:
				return best_shift

	return best_shift


func _draw() -> void:
	last_placed_rects.clear()
	last_placed_by_char.clear()
	_shift_animating = false
	if suppressed_for_capture or kernel == null or not is_instance_valid(kernel):
		return
	var game_c: Node = kernel.get("game") as Node
	if game_c == null:
		return
	var cam: Camera3D = game_c.get("pixel_cam") as Camera3D
	var font: Font = M.get_body_font()
	if cam == null or font == null:
		return

	var win_sz := size
	if win_sz.x < 64.0 or win_sz.y < 64.0:
		return

	var base_ortho: float = 17.375
	if game_c.get("base_ortho_size") != null:
		base_ortho = float(game_c.get("base_ortho_size"))
	# Compute guard scale directly in UI-pixel coordinates (win_sz.y) so 1080p (3x) and 1440p (4x)
	# NEVER shrink face & umbrella guards by 1/ui_pixel_scale!
	var cam_zoom: float = clampf(base_ortho / maxf(0.1, cam.size), 0.5, 3.0)
	var zoom_scale: float = clampf((win_sz.y / 568.0) * cam_zoom, 0.58, 2.2)

	var use_frame_cache: bool = (_frame_cache_tick == Engine.get_process_frames())
	var ui_obstacles: Array[Rect2] = _frame_obstacles if use_frame_cache else _collect_open_ui_obstacles(win_sz)
	var actors: Array[ValleyResidentActor] = _frame_actors if use_frame_cache else _collect_live_actors()

	var face_guards: Array[Dictionary] = []
	var anchor_cache: Dictionary = {}
	var speaker_xs: Dictionary = {}
	var speakers: Array[ValleyResidentActor] = []
	var pa: ValleyResidentActor = kernel.get("player_actor") as ValleyResidentActor
	for act in actors:
		var ainfo: Dictionary = act.get_bubble_anchor_info()
		var iid := act.get_instance_id()
		anchor_cache[iid] = ainfo
		var is_lying_a := bool(ainfo.get("is_lying", false))
		var head_sp := _world_to_hud(game_c, cam, ainfo.get("face_top_world", act.global_position + Vector3(0.0, 2.5, 0.0)) as Vector3, win_sz)
		var torso_sp := _world_to_hud(game_c, cam, ainfo.get("face_bot_world", act.global_position + Vector3(0.0, 0.95, 0.0)) as Vector3, win_sz)
		var min_vis_y := minf(head_sp.y, torso_sp.y)
		var max_vis_y := maxf(head_sp.y, torso_sp.y)
		if (
			head_sp.x < -OFFSCREEN_CULL_MARGIN_PX
			or head_sp.x > win_sz.x + OFFSCREEN_CULL_MARGIN_PX
			or max_vis_y < -OFFSCREEN_CULL_MARGIN_PX
			or min_vis_y > win_sz.y + OFFSCREEN_CULL_MARGIN_PX
		):
			continue
		var face_half_w := (20.0 if is_lying_a else 24.0) * zoom_scale
		var fh := clampf(absf(torso_sp.y - head_sp.y) + (10.0 if is_lying_a else 14.0) * zoom_scale, (22.0 if is_lying_a else 36.0) * zoom_scale, (46.0 if is_lying_a else 88.0) * zoom_scale)
		# Guard strictly starts AT head_sp.y (never extending upward into the speaker's own overhead bubble zone!)
		face_guards.append({
			"cid": act.char_id,
			"rect": Rect2(Vector2(head_sp.x - face_half_w, head_sp.y), Vector2(face_half_w * 2.0, fh)),
		})
		if bool(ainfo.get("has_umbrella", false)):
			var anc_u_w: Vector3 = ainfo.get("anchor_world", act.global_position + Vector3(0.0, 3.6, 0.0)) as Vector3
			var umb_top := _world_to_hud(game_c, cam, anc_u_w + Vector3(0.0, -0.10, 0.0), win_sz)
			var umb_rim := _world_to_hud(game_c, cam, anc_u_w + Vector3(0.0, -0.95, 0.0), win_sz)
			var umb_half_w := 52.0 * zoom_scale
			var umb_h := clampf(absf(umb_rim.y - umb_top.y) + 8.0 * zoom_scale, 30.0 * zoom_scale, 76.0 * zoom_scale)
			face_guards.append({
				"cid": act.char_id,
				"rect": Rect2(Vector2(umb_top.x - umb_half_w, umb_top.y), Vector2(umb_half_w * 2.0, umb_h)),
			})
		if not act.active_bubble_info.is_empty() and act.bubble_mi != null and act.bubble_mi.visible:
			speaker_xs[iid] = head_sp.x
			speakers.append(act)

	var placed_bubbles: Array[Rect2] = []
	var tier := M.ui_tier(win_sz)
	var is_compact: bool = (tier != M.TIER_DESKTOP)
	var cam_m: Control = _peek_ui_modal("camera_mode")
	var is_cam_m: bool = (cam_m != null and is_instance_valid(cam_m) and (cam_m.get("is_open") == true))
	var top_safe_y := 22.0 if is_cam_m else (36.0 if is_compact else 46.0)
	var bot_safe_y := (win_sz.y - 38.0) if is_compact else (win_sz.y - 54.0)
	var wrap_max_w := 124.0 if tier == M.TIER_TINY else 148.0
	var side_margin := 10.0 if is_compact else 14.0

	# Harbor Phase 5: Crisp native-resolution outdoor entrance occupancy plaque ("屋内 N 人") anchored to CafeOccupancyPlaque
	for plaque_info in _occupancy_plaques():
		if not plaque_info.get("has_anchor",false):
			continue
		var p_anc: Vector3 = plaque_info["anchor_world"] as Vector3
		var p_sp := _world_to_hud(game_c, cam, p_anc, win_sz)
		if p_sp.x > -60.0 and p_sp.x < win_sz.x + 60.0 and p_sp.y > -24.0 and p_sp.y < win_sz.y + 24.0:
			var p_txt := String(plaque_info.get("text", ""))
			var pfsize := 12
			var p_tw := font.get_string_size(p_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, pfsize).x
			var pw := roundf(maxf(66.0, p_tw + 26.0))
			if int(pw) % 2 == 1:
				pw += 1.0
			var ph := 22.0
			var px := roundf(clampf(p_sp.x - pw * 0.5, side_margin, maxf(side_margin, win_sz.x - pw - side_margin)))
			var py := roundf(clampf(p_sp.y - ph * 0.5, top_safe_y, maxf(top_safe_y, bot_safe_y - ph)))
			var p_rect := Rect2(px, py, pw, ph)
			var p_drop := Color(0.20, 0.14, 0.10, 0.28)
			var p_border := Color("#3A2A22")
			var p_fill := Color("#5B3F30")
			var p_hi := Color("#7A5844")
			var p_dot := Color("#FFB85C")
			var p_dot_hi := Color("#FFE69A")
			var p_ink := Color("#FAF3E3")
			M._draw_round_box(self, Rect2(px + 1.0, py + 2.0, pw, ph), p_drop, Color(0, 0, 0, 0), 0, 4)
			M._draw_round_box(self, p_rect, p_fill, p_border, 1, 4)
			draw_rect(Rect2(px + 2.0, py + 1.0, pw - 4.0, 1.0), p_hi, true)
			# Glowing warm amber occupancy pip
			draw_rect(Rect2(px + 7.0, py + roundf((ph - 6.0) * 0.5), 6.0, 6.0), p_dot, true)
			draw_rect(Rect2(px + 8.0, py + roundf((ph - 6.0) * 0.5) + 1.0, 2.0, 2.0), p_dot_hi, true)
			var p_asc := font.get_ascent(pfsize)
			var p_ty := roundf(py + (ph - 12.0) * 0.5 + p_asc - 1.0)
			M.draw_text(self, font, Vector2(roundf(px + 17.0), p_ty), p_txt, HORIZONTAL_ALIGNMENT_LEFT, -1.0, pfsize, p_ink)
			placed_bubbles.append(p_rect)
			last_placed_rects.append(p_rect)

	# Partner Cabin Front Lobby: crisp native 12px department wayfinding plaques above the 3 wing doors
	var cabin_ui_blocked := ui_root != null and is_instance_valid(ui_root) and (
		(ui_root.has_method("is_input_blocked") and bool(ui_root.call("is_input_blocked")))
		or (ui_root.has_method("is_modal_open") and (
			bool(ui_root.call("is_modal_open", "decor_ui"))
			or bool(ui_root.call("is_modal_open", "outdoor_decor_ui"))
			or bool(ui_root.call("is_modal_open", "cabin_shelf_tray"))
		))
	)
	if not is_cam_m and not cabin_ui_blocked:
		for wing_info in _cabin_wing_plaques():
			var w_anc: Vector3 = wing_info["anchor_world"] as Vector3
			var w_sp := _world_to_hud(game_c, cam, w_anc, win_sz)
			if w_sp.x > -48.0 and w_sp.x < win_sz.x + 48.0 and w_sp.y > -20.0 and w_sp.y < win_sz.y + 20.0:
				var w_txt := String(wing_info.get("text", ""))
				var wfsize := 12
				var w_tw := font.get_string_size(w_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, wfsize).x
				var ww := roundf(maxf(58.0, w_tw + 22.0))
				if int(ww) % 2 == 1:
					ww += 1.0
				var wh := 20.0
				var wx := roundf(clampf(w_sp.x - ww * 0.5, side_margin, maxf(side_margin, win_sz.x - ww - side_margin)))
				var wy := roundf(clampf(w_sp.y - wh * 0.5, top_safe_y, maxf(top_safe_y, bot_safe_y - wh)))
				var w_rect := Rect2(wx, wy, ww, wh)
				var blocked_by_hud := false
				for obs_r in ui_obstacles:
					if w_rect.intersects(obs_r.grow(2.0)):
						var shifted_x := roundf(obs_r.position.x - ww - 6.0)
						var shifted_r := Rect2(shifted_x, wy, ww, wh)
						if shifted_x >= side_margin and not shifted_r.intersects(obs_r.grow(2.0)):
							wx = shifted_x
							w_rect = shifted_r
						else:
							blocked_by_hud = true
							break
				if blocked_by_hud:
					continue
				M._draw_round_box(self, Rect2(wx + 1.0, wy + 2.0, ww, wh), Color(0.24, 0.16, 0.11, 0.22), Color(0, 0, 0, 0), 0, 4)
				M._draw_round_box(self, w_rect, Color("#FAF0D6"), Color("#7A523B"), 1, 4)
				draw_rect(Rect2(wx + 2.0, wy + 1.0, ww - 4.0, 1.0), Color("#FFFBF0"), true)
				var w_dot: Color = wing_info.get("dot_color", Color("#C2764B")) as Color
				draw_rect(Rect2(wx + 6.0, wy + roundf((wh - 6.0) * 0.5), 6.0, 6.0), w_dot, true)
				var w_asc := font.get_ascent(wfsize)
				var w_ty := roundf(wy + (wh - 12.0) * 0.5 + w_asc - 1.0)
				M.draw_text(self, font, Vector2(roundf(wx + 15.0), w_ty), w_txt, HORIZONTAL_ALIGNMENT_LEFT, -1.0, wfsize, Color("#4A2E24"))
				placed_bubbles.append(w_rect)
				last_placed_rects.append(w_rect)

	if speakers.is_empty():
		return

	# Cap visible bubbles at MAX_VISIBLE_BUBBLES (prioritizing player & center-most speakers)
	if speakers.size() > MAX_VISIBLE_BUBBLES:
		var mid_x := win_sz.x * 0.5
		speakers.sort_custom(func(a: ValleyResidentActor, b: ValleyResidentActor) -> bool:
			if a == pa:
				return true
			if b == pa:
				return false
			var da := absf(float(speaker_xs.get(a.get_instance_id(), mid_x)) - mid_x)
			var db := absf(float(speaker_xs.get(b.get_instance_id(), mid_x)) - mid_x)
			return da < db
		)
		speakers.resize(MAX_VISIBLE_BUBBLES)

	# Left-to-right screen sort using pre-projected screen_x (zero re-projections inside comparator!)
	speakers.sort_custom(func(a: ValleyResidentActor, b: ValleyResidentActor) -> bool:
		var ax := float(speaker_xs.get(a.get_instance_id(), 0.0))
		var bx := float(speaker_xs.get(b.get_instance_id(), 0.0))
		if absf(ax - bx) > 2.0:
			return ax < bx
		return a.char_id < b.char_id
	)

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
				_: em_col = Color("#C68B34")

		var fsize := 12
		var is_bang_badge: bool = (not is_wish_bubble) and ((text_s == "!") or (emote_l == "alert" and text_s.is_empty()))
		var lines := PackedStringArray()
		var has_rich_keys: bool = false
		var rich_lines: Array = []
		var has_icon := not em_icon.is_empty()
		var pad_x := 10.0
		var pad_y := 6.0
		var icon_span := 0.0
		var line_h := 16.0
		var box_w := 32.0
		var box_h := 26.0
		if is_wish_bubble:
			has_icon = true
			box_w = 28.0 if is_compact else 34.0
			box_h = 24.0 if is_compact else 28.0
		elif is_bang_badge:
			has_icon = false
			box_w = 30.0
			box_h = 26.0
		else:
			var rich_tokens: Array[Dictionary] = []
			if text_s.find("[") >= 0:
				rich_tokens = M.tokenize_rich_text(text_s)
				for rt_v in rich_tokens:
					if String((rt_v as Dictionary).get("kind", "")) == "key":
						has_rich_keys = true
						break
			if has_rich_keys:
				var max_box_w_r: float = 188.0 if is_compact else 248.0
				var wrap_w_r: float = 156.0 if tier == M.TIER_TINY else 192.0
				line_h = 18.0
				var est_icon_span_r: float = (16.0 if not text_s.is_empty() else 12.0) if has_icon else 0.0
				var hard_text_w_r: float = maxf(64.0, max_box_w_r - pad_x * 2.0 - est_icon_span_r)
				rich_lines = M.wrap_rich_tokens(rich_tokens, minf(wrap_w_r, hard_text_w_r), fsize)
				if rich_lines.size() > 3:
					rich_lines.resize(3)
				var text_w_r: float = 0.0
				for rln in rich_lines:
					text_w_r = maxf(text_w_r, M.measure_rich_tokens_px(rln as Array, fsize))
				icon_span = (16.0 if rich_lines.size() > 0 else 12.0) if has_icon else 0.0
				box_w = roundf(clampf(pad_x * 2.0 + icon_span + text_w_r, 34.0, max_box_w_r))
				if int(box_w) % 2 == 1:
					box_w += 1.0
				var content_h_r: float = maxf(16.0, float(maxi(1, rich_lines.size())) * line_h)
				box_h = roundf(pad_y * 2.0 + content_h_r)
				if int(box_h) % 2 == 1:
					box_h += 1.0
			else:
				var max_box_w := 156.0 if is_compact else 212.0
				var est_icon_span := (16.0 if not text_s.is_empty() else 12.0) if has_icon else 0.0
				var hard_text_w := maxf(48.0, max_box_w - pad_x * 2.0 - est_icon_span)
				var eff_wrap_w := minf(wrap_max_w, hard_text_w)
				lines = _wrap_pixel_lines(font, text_s, fsize, eff_wrap_w, hard_text_w)
				var text_w := 0.0
				for ln in lines:
					text_w = maxf(text_w, font.get_string_size(ln, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x)
				icon_span = (16.0 if lines.size() > 0 else 12.0) if has_icon else 0.0
				box_w = roundf(clampf(pad_x * 2.0 + icon_span + text_w, 34.0, max_box_w))
				if int(box_w) % 2 == 1:
					box_w += 1.0
				var content_h := maxf(14.0, float(maxi(1, lines.size())) * line_h)
				box_h = roundf(pad_y * 2.0 + content_h)
				if int(box_h) % 2 == 1:
					box_h += 1.0

		var ainfo_s: Dictionary = anchor_cache.get(act.get_instance_id(), act.get_bubble_anchor_info()) as Dictionary
		var anchor_w_s: Vector3 = ainfo_s.get("anchor_world", act.global_position + Vector3(0.0, 2.6, 0.0)) as Vector3
		var anchor_sp := _world_to_hud(game_c, cam, anchor_w_s, win_sz)
		var wish_side_sign: float = 1.0 if (anchor_sp.x < win_sz.x * 0.72) else -1.0
		var tail_pad_h := 10.0 if is_wish_bubble else 7.0
		var base_pos := Vector2(roundf(anchor_sp.x - box_w * 0.5), roundf(anchor_sp.y - box_h - tail_pad_h - 3.0))
		if is_wish_bubble:
			var tx_off := (14.0 if is_compact else 18.0) * wish_side_sign
			var ty_off := (11.0 if is_compact else 13.0) * zoom_scale
			base_pos = Vector2(roundf(anchor_sp.x - box_w * 0.5 + tx_off), roundf(anchor_sp.y - box_h - ty_off))
		var near_top_edge: bool = base_pos.y < top_safe_y + 4.0
		var side_tail_dir: int = 0 # 0 = bottom tail, -1 = bubble on right (tail left), 1 = bubble on left (tail right)

		var best_shift := _solve_bubble_shift(
			act.char_id, base_pos, anchor_sp, box_w, box_h, tail_pad_h,
			near_top_edge, zoom_scale, side_margin, top_safe_y, bot_safe_y, win_sz,
			placed_bubbles, ui_obstacles, face_guards
		)

		var st_d: Dictionary = _anim_states.get(act.char_id, {"pop": 1.0, "shift": best_shift, "has_shift": false})
		var smooth_shift := best_shift
		if bool(st_d.get("has_shift", false)):
			var prev_shift: Vector2 = st_d.get("shift", best_shift)
			smooth_shift = prev_shift.lerp(best_shift, 1.0 - exp(-18.0 * _last_delta))
			if smooth_shift.distance_to(best_shift) < 1.25:
				smooth_shift = best_shift
			else:
				_shift_animating = true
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

		if final_rect.end.y > anchor_sp.y - 4.0:
			if final_rect.position.x >= anchor_sp.x + 8.0:
				side_tail_dir = -1
			elif final_rect.end.x <= anchor_sp.x - 8.0:
				side_tail_dir = 1

		var rm := IsleMotionScript.is_reduced_motion()
		if is_wish_bubble:
			# Stage 8 soft stepped cloud thought-bubble with 2 detached thought dots & integer +-1px bob
			var w_alpha := clampf(float(st_d.get("pop", 1.0)), 0.0, 1.0)
			var bob_y := 0.0 if rm else roundf(sin(float(Time.get_ticks_msec()) * 0.0026 + float(absi(act.char_id.hash()) % 17)) * 1.0)
			var wrx := roundf(final_rect.position.x)
			var wry := roundf(final_rect.position.y + bob_y)
			var wrw := final_rect.size.x
			var wrh := final_rect.size.y
			var is_warm_wish: bool = (wish_icon_id in ["lamp", "soup", "fire"])
			var bc_raw: Color = Color("#7A5A43") if is_warm_wish else Color("#5A6858")
			var cu_raw: Color = Color("#F4E7D4") if is_warm_wish else Color("#E4EFE2")
			var border_c := Color(bc_raw.r, bc_raw.g, bc_raw.b, w_alpha)
			var cushion_c := Color(cu_raw.r, cu_raw.g, cu_raw.b, w_alpha)
			var fill_c := Color(M.COL_SCREEN.r, M.COL_SCREEN.g, M.COL_SCREEN.b, w_alpha)
			var drop_c := Color(0.29, 0.27, 0.23, 0.16 * w_alpha)

			draw_rect(Rect2(wrx + 4, wry + 3, wrw - 8, wrh), drop_c, true)
			draw_rect(Rect2(wrx + 6, wry - 2, wrw - 12, wrh + 4), border_c, true)
			draw_rect(Rect2(wrx + 2, wry, wrw - 4, wrh), border_c, true)
			draw_rect(Rect2(wrx, wry + 4, wrw, wrh - 8), border_c, true)
			draw_rect(Rect2(wrx - 2, wry + 7, wrw + 4, wrh - 14), border_c, true)

			draw_rect(Rect2(wrx + 6, wry, wrw - 12, wrh), fill_c, true)
			draw_rect(Rect2(wrx + 2, wry + 2, wrw - 4, wrh - 4), fill_c, true)
			draw_rect(Rect2(wrx, wry + 7, wrw, wrh - 14), fill_c, true)
			draw_rect(Rect2(wrx + 4, wry + wrh - 4, wrw - 8, 2), cushion_c, true)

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

			var w_ic_tex := _resolve_icon_texture(em_icon, em_col, true)
			if w_ic_tex != null:
				draw_texture(w_ic_tex, Vector2(roundf(wrx + (wrw - 12.0) * 0.5), roundf(wry + (wrh - 12.0) * 0.5)), Color(1.0, 1.0, 1.0, w_alpha))
			continue

		# 150ms pixel-locked vertical spring pop-in (strictly integer offset, ZERO fractional scale blur!)
		var raw_t := clampf(float(st_d.get("pop", 1.0)), 0.0, 1.0)
		var alpha := clampf(raw_t * 1.45, 0.0, 1.0)
		var bounce_y := 0.0
		if not rm and raw_t < 1.0:
			var k_pop := IsleMotionScript.ease_out_gentle_back(raw_t)
			bounce_y = roundf((10.0 if is_bang_badge else 8.0) * (1.0 - k_pop))

		var tail_tip_x := clampf(roundf(anchor_sp.x), final_rect.position.x + 11.0, final_rect.end.x - 11.0)
		var pivot := Vector2(tail_tip_x, final_rect.end.y + 6.0)
		if side_tail_dir == -1:
			pivot = Vector2(final_rect.position.x - 5.0, clampf(roundf(anchor_sp.y), final_rect.position.y + 8.0, final_rect.end.y - 8.0))
		elif side_tail_dir == 1:
			pivot = Vector2(final_rect.end.x + 5.0, clampf(roundf(anchor_sp.y), final_rect.position.y + 8.0, final_rect.end.y - 8.0))
		draw_set_transform(pivot + Vector2(0.0, bounce_y), 0.0, Vector2.ONE)

		var rx := roundf(final_rect.position.x - pivot.x)
		var ry := roundf(final_rect.position.y - pivot.y)
		var rw := final_rect.size.x
		var rh := final_rect.size.y
		var ink := Color(M.COL_LINE.r, M.COL_LINE.g, M.COL_LINE.b, alpha)
		var bg := Color(fill_col.r, fill_col.g, fill_col.b, alpha)
		var hi := Color(M.COL_KEY_HI.r, M.COL_KEY_HI.g, M.COL_KEY_HI.b, 0.92 * alpha)
		var bev := Color(M.COL_LO.r, M.COL_LO.g, M.COL_LO.b, 0.55 * alpha)
		var drop := Color(0.29, 0.27, 0.23, 0.20 * alpha)

		# Crisp 1-uipx stepped pixel speech bubble frame (becomes 2px crisp outline at 2x UI scale!)
		M._draw_round_box(self, Rect2(rx + 1.0, ry + 2.0, rw, rh), drop, Color(0, 0, 0, 0), 0, 6)
		M._draw_round_box(self, Rect2(rx, ry, rw, rh), bg, ink, 1, 6)
		if rw > 8.0:
			draw_rect(Rect2(rx + 3.0, ry + 1.0, rw - 6.0, 1.0), hi, true)
			draw_rect(Rect2(rx + 3.0, ry + rh - 2.0, rw - 6.0, 1.0), bev, true)

		# Crisp 1-uipx stepped pixel pointer tail (bottom or side-mounted near top safe edge)
		if side_tail_dir == -1:
			var lx := rx
			draw_rect(Rect2(lx, -3, 1, 6), bg, true)
			draw_rect(Rect2(lx - 1, -3, 1, 6), ink, true)
			draw_rect(Rect2(lx - 1, -2, 1, 4), bg, true)
			draw_rect(Rect2(lx - 2, -2, 1, 4), ink, true)
			draw_rect(Rect2(lx - 2, -1, 1, 2), bg, true)
			draw_rect(Rect2(lx - 3, -1, 1, 2), ink, true)
		elif side_tail_dir == 1:
			var r_edge := rx + rw
			draw_rect(Rect2(r_edge - 1, -3, 1, 6), bg, true)
			draw_rect(Rect2(r_edge, -3, 1, 6), ink, true)
			draw_rect(Rect2(r_edge, -2, 1, 4), bg, true)
			draw_rect(Rect2(r_edge + 1, -2, 1, 4), ink, true)
			draw_rect(Rect2(r_edge + 1, -1, 1, 2), bg, true)
			draw_rect(Rect2(r_edge + 2, -1, 1, 2), ink, true)
		else:
			var tx := 0.0
			var ty := ry + rh
			draw_rect(Rect2(tx - 3, ty - 1, 6, 1), bg, true)
			draw_rect(Rect2(tx - 3, ty, 6, 1), ink, true)
			draw_rect(Rect2(tx - 2, ty, 4, 1), bg, true)
			draw_rect(Rect2(tx - 2, ty + 1, 4, 1), ink, true)
			draw_rect(Rect2(tx - 1, ty + 1, 2, 1), bg, true)
			draw_rect(Rect2(tx - 1, ty + 2, 2, 1), ink, true)

		if is_bang_badge:
			var bang_ic := _resolve_icon_texture("alert", Color("#C95B4B"), true)
			if bang_ic != null:
				draw_texture(bang_ic, Vector2(roundf(rx + (rw - 12.0) * 0.5), roundf(ry + (rh - 12.0) * 0.5)), Color(1.0, 1.0, 1.0, alpha))
		else:
			var content_x := rx + pad_x
			var no_text: bool = rich_lines.is_empty() if has_rich_keys else lines.is_empty()
			if has_icon:
				var ic_tex := _resolve_icon_texture(em_icon, em_col, true)
				if ic_tex != null:
					var ic_x := roundf(rx + (rw - 12.0) * 0.5) if no_text else roundf(content_x)
					draw_texture(ic_tex, Vector2(ic_x, roundf(ry + (rh - 12.0) * 0.5)), Color(1.0, 1.0, 1.0, alpha))
				content_x += icon_span

			var text_col := Color(M.COL_INK_DEEP.r, M.COL_INK_DEEP.g, M.COL_INK_DEEP.b, alpha)
			var asc := font.get_ascent(fsize)
			if has_rich_keys:
				for li in range(rich_lines.size()):
					var ly: float = roundf(ry + pad_y + float(li) * line_h + asc)
					M.draw_rich_text_line(self, font, Vector2(roundf(content_x), ly), rich_lines[li] as Array, fsize, text_col)
			else:
				for li in range(lines.size()):
					var ly := roundf(ry + pad_y + float(li) * line_h + asc - 1.0)
					M.draw_text(self, font, Vector2(roundf(content_x), ly), lines[li], HORIZONTAL_ALIGNMENT_LEFT, -1.0, fsize, text_col)

		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
