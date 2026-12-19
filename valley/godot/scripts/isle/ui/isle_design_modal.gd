extends Control
class_name IsleDesignModal
## Cozy Rounded MaiBot Millennium Custom Pixel Pattern Studio (Carbon M5 §4.2 + ACNH PRO Design).
## Dual precision 16x16 & 32x32 integer pixel canvas (320x320 desktop / 192x192 compact),
## 16-color zero-black warm palette (IsleTownHall.FLAG_PALETTE_HEX), click-drag paint + RMB eyedropper,
## flood fill, mirror symmetry, 8-slot quick deck, live rotatable 6-angle 3D-UV mannequin preview,
## 3 wearable templates (短衫 / 长裙 / 便帽) + 3 apply keycaps (Wear / Ground / Flag) + 1 Coral Save CTA.
## Strictly zero-overflow at 1320x828 (848x528), 800x500, and 540x360 (516x342).

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleDesignsScript = preload("res://scripts/isle/activities/isle_designs.gd")
const IsleTownHallScript = preload("res://scripts/isle/facilities/isle_town_hall.gd")
const Maker = preload("res://scripts/valley_character_maker.gd")
const Wardrobe = preload("res://scripts/valley_character_wardrobe.gd")
const Limbs = preload("res://scripts/valley_character_limbs.gd")
const VoxelBridge = preload("res://scripts/voxel_character/voxel_recipe_bridge.gd")
const VoxelBaker = preload("res://scripts/voxel_character/voxel_portrait_baker.gd")

signal design_saved(design_id: String, kind: String, design_name: String, pixels: PackedInt32Array)
signal design_wear_requested(design_id: String)
signal design_ground_requested(design_id: String)
signal design_flag_requested(design_id: String)
signal closed()

const WEAR_TEMPLATES: Array[Dictionary] = [
	{"id": "canvas_tee", "slot": "outfit", "label": "短衫", "icon": "shirt"},
	{"id": "canvas_coat", "slot": "outfit", "label": "卫衣", "icon": "shirt"},
	{"id": "canvas_dress", "slot": "outfit", "label": "长裙", "icon": "shirt"},
	{"id": "canvas_cap", "slot": "hat", "label": "便帽", "icon": "hat"},
	{"id": "beret_clover", "slot": "hat", "label": "贝雷", "icon": "hat"},
]
const PREVIEW_ANGLE_LABELS: Array[String] = ["正面", "右前", "右侧", "背面", "左侧", "左前"]

var designs: IsleDesignsScript
var closet: Variant = null
var _base_recipe: Dictionary = {}
var is_open: bool = false
var _is_compact: bool = false
var _tier: int = M.TIER_DESKTOP
var _selected_slot_idx: int = 0
var _slot_page: int = 0
var _active_kind: String = "s16"
var _active_name: String = "自制图案"
var _active_pixels: PackedInt32Array = PackedInt32Array()
var _active_color_idx: int = 2
var _tool_mode: String = "brush" # "brush" | "fill"
var _mirror_x: bool = false
var _painting: bool = false
var _undo_stack: Array[Dictionary] = []
var _status_msg: String = ""
var _wear_tpl_idx: int = 0
var _preview_pose: int = 0
var _preview_walking: bool = true
var _walk_phase: int = 0
var _walk_accum: float = 0.0
var _canvas_dirty: bool = true
var _canvas_tex: ImageTexture = null
var _slot_tex_cache: Dictionary = {}
var _mannequin_dirty: bool = true
var _mannequin_tex: ImageTexture = null
var _mannequin_parts: Dictionary = {}
var _mannequin_book: Variant = null
var _mannequin_recipe: Dictionary = {}
var _maker: Maker = Maker.new()
var _kstate: M.KeycapState = M.KeycapState.new()

var _panel_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
var _body_rect: Rect2 = Rect2()
var _canvas_rect: Rect2 = Rect2()
var _pal_rects: Array[Rect2] = []
var _tool_rects: Dictionary = {}
var _slot_rects: Array[Rect2] = []
var _slot_prev_rect: Rect2 = Rect2()
var _slot_next_rect: Rect2 = Rect2()
var _mannequin_rect: Rect2 = Rect2()
var _tpl_rect: Rect2 = Rect2()
var _wear_rect: Rect2 = Rect2()
var _ground_rect: Rect2 = Rect2()
var _flag_rect: Rect2 = Rect2()
var _save_rect: Rect2 = Rect2()


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	resized.connect(_on_resized)


func _on_resized() -> void:
	if is_open:
		_compute_layout()
		queue_redraw()


func setup(p_designs: IsleDesignsScript, p_closet: Variant = null) -> void:
	designs = p_designs
	closet = p_closet


func get_wear_garment_id() -> String:
	var idx := clampi(_wear_tpl_idx, 0, WEAR_TEMPLATES.size() - 1)
	return String(WEAR_TEMPLATES[idx]["id"])


func open_modal(p_base_recipe: Dictionary = {}) -> void:
	if not p_base_recipe.is_empty():
		_base_recipe = p_base_recipe.duplicate(true)
	if designs != null:
		designs.ensure_presets()
	if closet != null and closet.get("equipped") is Dictionary:
		var eq: Dictionary = closet.get("equipped")
		var cur_out := String(eq.get("outfit", ""))
		var cur_hat := String(eq.get("hat", ""))
		for ti in WEAR_TEMPLATES.size():
			var tid := String(WEAR_TEMPLATES[ti]["id"])
			if tid == cur_out or tid == cur_hat:
				_wear_tpl_idx = ti
				break
	_slot_page = 0
	_slot_tex_cache.clear()
	_load_slot(0)
	_status_msg = ""
	_walk_phase = 0
	_walk_accum = 0.0
	_canvas_dirty = true
	_mannequin_dirty = true
	_kstate.reset(self)
	is_open = true
	visible = true
	set_process(true)
	_compute_layout()
	_rebuild_canvas_tex_if_needed()
	_rebuild_mannequin_if_needed()
	IsleMotionScript.animate_modal_open(self)
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	_painting = false
	set_process(false)
	_kstate.reset(self)
	IsleMotionScript.animate_modal_close(self, func() -> void:
		closed.emit()
	)


func _process(delta: float) -> void:
	if not is_open or not _preview_walking or not _mannequin_rect.has_area():
		return
	_walk_accum += delta
	if _walk_accum >= 0.095:
		_walk_accum = fmod(_walk_accum, 0.095)
		_walk_phase = (_walk_phase + 1) % Limbs.POSES
		_update_mannequin_frame()
		queue_redraw()


func set_status(msg: String) -> void:
	_status_msg = msg
	queue_redraw()


func get_panel_rect() -> Rect2:
	_compute_layout()
	return _panel_rect


func get_layout_audit() -> Dictionary:
	_compute_layout()
	var vp := Rect2(Vector2.ZERO, size)
	var rects: Array[Rect2] = [_panel_rect, _close_rect, _body_rect, _canvas_rect, _tpl_rect, _wear_rect, _ground_rect, _flag_rect, _save_rect]
	var interactive: Array[Rect2] = [_close_rect, _canvas_rect, _tpl_rect, _wear_rect, _ground_rect, _flag_rect, _save_rect]
	if _mannequin_rect.has_area():
		rects.append(_mannequin_rect)
		interactive.append(_mannequin_rect)
	if _slot_prev_rect.has_area():
		rects.append(_slot_prev_rect)
		interactive.append(_slot_prev_rect)
	if _slot_next_rect.has_area():
		rects.append(_slot_next_rect)
		interactive.append(_slot_next_rect)
	for pr in _pal_rects:
		rects.append(pr)
		interactive.append(pr)
	for tr_v in _tool_rects.values():
		var tr := tr_v as Rect2
		rects.append(tr)
		interactive.append(tr)
	for sr in _slot_rects:
		rects.append(sr)
		interactive.append(sr)
	var overflow := 0
	for r in rects:
		if r.size.x <= 0.0 or r.size.y <= 0.0:
			continue
		if r.position.x < -0.5 or r.position.y < -0.5 or r.end.x > vp.end.x + 0.5 or r.end.y > vp.end.y + 0.5:
			overflow += 1
	var internal_overlaps := 0
	for i in range(interactive.size()):
		for j in range(i + 1, interactive.size()):
			if interactive[i].grow(-0.5).intersects(interactive[j].grow(-0.5)):
				internal_overlaps += 1
	return {
		"compact": _is_compact,
		"overflow": overflow,
		"internal_overlaps": internal_overlaps,
		"panel_rect": _panel_rect,
	}


func _current_slot_id() -> String:
	if designs != null and _selected_slot_idx < designs.slots.size():
		return String(designs.slots[_selected_slot_idx].get("id", "des_slot_%d" % _selected_slot_idx))
	return "des_custom_%d" % _selected_slot_idx


func _max_slot_count() -> int:
	return IsleDesignsScript.MAX_S16_SLOTS + IsleDesignsScript.MAX_P32_SLOTS


func _total_slot_pages() -> int:
	var used := designs.slots.size() if designs != null else 0
	var shown := mini(_max_slot_count(), maxi(8, ((used / 8) + 2) * 8))
	return maxi(1, int(ceil(float(shown) / 8.0)))


func _load_slot(idx: int) -> void:
	_selected_slot_idx = clampi(idx, 0, _max_slot_count() - 1)
	_slot_page = _selected_slot_idx / 8
	_undo_stack.clear()
	if designs != null and _selected_slot_idx < designs.slots.size():
		var sl := designs.slots[_selected_slot_idx]
		_active_kind = String(sl.get("kind", "s16"))
		_active_name = String(sl.get("name", "自制图案"))
		var dim := 32 if _active_kind == "p32" else 16
		_active_pixels = IsleDesignsScript.hex_to_px_arr(String(sl.get("px", "")), dim)
	else:
		_active_kind = "s16"
		_active_name = "新图案 %d" % (_selected_slot_idx + 1)
		_active_pixels = PackedInt32Array()
		_active_pixels.resize(256)
		_active_pixels.fill(0)
	_canvas_dirty = true
	_mannequin_dirty = true


func _rebuild_canvas_tex_if_needed() -> void:
	if not _canvas_dirty and _canvas_tex != null:
		return
	_canvas_dirty = false
	var dim := 32 if _active_kind == "p32" else 16
	var pal := IsleTownHallScript.FLAG_PALETTE_HEX
	var img := Image.create(dim, dim, false, Image.FORMAT_RGBA8)
	for y in range(dim):
		for x in range(dim):
			var ii := y * dim + x
			var ci := clampi(int(_active_pixels[ii]) if ii < _active_pixels.size() else 0, 0, 15)
			img.set_pixel(x, y, Color(pal[ci]))
	_canvas_tex = ImageTexture.create_from_image(img)


func _get_slot_thumb_tex(sl: Dictionary) -> ImageTexture:
	var key := "%s:%d:%s" % [String(sl.get("id", "")), int(sl.get("rev", 1)), String(sl.get("kind", "s16"))]
	if _slot_tex_cache.has(key):
		return _slot_tex_cache[key] as ImageTexture
	var s_dim := 32 if String(sl.get("kind", "s16")) == "p32" else 16
	var s_px := IsleDesignsScript.hex_to_px_arr(String(sl.get("px", "")), s_dim)
	var pal := IsleTownHallScript.FLAG_PALETTE_HEX
	var img := Image.create(s_dim, s_dim, false, Image.FORMAT_RGBA8)
	for y in range(s_dim):
		for x in range(s_dim):
			var ci := clampi(int(s_px[y * s_dim + x]), 0, 15)
			img.set_pixel(x, y, Color(pal[ci]))
	var tex := ImageTexture.create_from_image(img)
	_slot_tex_cache[key] = tex
	return tex


func _push_undo() -> void:
	_undo_stack.append({"kind": _active_kind, "pixels": _active_pixels.duplicate()})
	if _undo_stack.size() > 24:
		_undo_stack.pop_front()


func _rebuild_mannequin_if_needed() -> void:
	if not _mannequin_dirty and _mannequin_tex != null:
		return
	_mannequin_dirty = false
	var dim := 32 if _active_kind == "p32" else 16
	if _active_pixels.size() < dim * dim:
		return
	var hex_s := IsleDesignsScript._px_arr_to_hex(_active_pixels, dim)
	var tpl := WEAR_TEMPLATES[clampi(_wear_tpl_idx, 0, WEAR_TEMPLATES.size() - 1)]
	var gid := String(tpl["id"])
	var slot_k := String(tpl["slot"])
	var r: Dictionary
	if closet != null and closet.has_method("apply_to_recipe"):
		r = closet.call("apply_to_recipe", _base_recipe, designs) as Dictionary
	else:
		r = _base_recipe.duplicate(true) if not _base_recipe.is_empty() else Maker.new_recipe()
	r = Maker.read_recipe(r)
	if r.is_empty():
		r = Maker.new_recipe()
	if slot_k == "hat":
		var eq_h := Wardrobe.equip(r, "hat", gid)
		if not eq_h.is_empty():
			r = eq_h
	else:
		var eq_o := Wardrobe.equip(r, "outfit", gid)
		if not eq_o.is_empty():
			r = eq_o
		if gid == "canvas_dress":
			r["bottom"] = 0
	var styles: Dictionary = (r.get("styles", {}) as Dictionary).duplicate(true)
	var cur_st: Dictionary = (styles.get(gid, {}) as Dictionary).duplicate(true)
	cur_st["ugc"] = {"kind": _active_kind, "px": hex_s}
	cur_st.erase("pixels")
	styles[gid] = cur_st
	r["styles"] = styles
	var pose_idx := clampi(_preview_pose, 0, 5)
	_mannequin_parts.clear()
	_mannequin_recipe = r
	_mannequin_book = VoxelBridge.book_from_recipe(r)
	_update_mannequin_frame(r, pose_idx)


func _update_mannequin_frame(fallback_recipe: Dictionary = {}, p_pose: int = -1) -> void:
	var pose_idx := clampi(p_pose if p_pose >= 0 else _preview_pose, 0, 5)
	var walk_swing := sin(float(_walk_phase) / float(maxi(1, Limbs.POSES)) * TAU) if _preview_walking else 0.0
	var im: Image = null
	if _mannequin_book != null:
		im = VoxelBaker.render_book_pose(_mannequin_book, pose_idx, false, Vector2i(VoxelBaker.PORTRAIT_W, VoxelBaker.PORTRAIT_H), walk_swing)
	elif not _mannequin_recipe.is_empty():
		im = VoxelBaker.render_recipe_pose(_mannequin_recipe, pose_idx, false, "", walk_swing)
	elif not fallback_recipe.is_empty():
		im = VoxelBaker.render_recipe_pose(fallback_recipe, pose_idx, false, "", walk_swing)
	if im != null and not im.is_empty():
		_mannequin_tex = ImageTexture.create_from_image(im)


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_tier = M.ui_tier(vs)
	_is_compact = (_tier != M.TIER_DESKTOP)
	var is_tiny := (_tier == M.TIER_TINY)
	var is_large := (_tier == M.TIER_DESKTOP and vs.x >= 860.0 and vs.y >= 540.0)
	var pw: float = minf(vs.x - 12.0, 524.0 if is_tiny else (620.0 if _tier == M.TIER_WIDE_SHORT else (848.0 if is_large else 640.0)))
	var ph: float = minf(vs.y - 12.0, 346.0 if is_tiny else (346.0 if _tier == M.TIER_WIDE_SHORT else (528.0 if is_large else 398.0)))
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)

	var pad := 8.0 if _tier != M.TIER_DESKTOP else (16.0 if is_large else 10.0)
	var hdr_h := 22.0 if _tier != M.TIER_DESKTOP else (30.0 if is_large else 24.0)
	var close_w := 26.0 if _tier != M.TIER_DESKTOP else (32.0 if is_large else 28.0)
	_close_rect = Rect2(px + pw - pad - close_w, py + pad, close_w, hdr_h)

	var foot_h := 26.0 if _tier != M.TIER_DESKTOP else (34.0 if is_large else 28.0)
	var body_y := py + pad + hdr_h + (5.0 if _tier != M.TIER_DESKTOP else (10.0 if is_large else 6.0))
	var body_h := (py + ph - pad - foot_h - (5.0 if _tier != M.TIER_DESKTOP else (8.0 if is_large else 6.0))) - body_y
	_body_rect = Rect2(px + pad, body_y, pw - pad * 2.0, body_h)

	var left_w := 202.0 if is_tiny else (206.0 if _tier == M.TIER_WIDE_SHORT else (344.0 if is_large else 270.0))
	var c_sz := 192.0 if _tier != M.TIER_DESKTOP else (320.0 if is_large else 256.0)
	_canvas_rect = Rect2(_body_rect.position.x + floorf((left_w - c_sz) * 0.5), body_y + floorf((body_h - c_sz) * 0.5), c_sz, c_sz)

	var right_x := _body_rect.position.x + left_w + (8.0 if _tier != M.TIER_DESKTOP else (16.0 if is_large else 10.0))
	var right_end := _body_rect.end.x - (6.0 if _tier != M.TIER_DESKTOP else (12.0 if is_large else 8.0))
	var right_w := right_end - right_x

	# Split right pane cleanly into left controls column + right live 6-angle mannequin card across ALL tiers!
	var man_gap := 6.0 if is_tiny else 8.0
	var ctrl_w := 200.0 if is_tiny else (248.0 if _tier == M.TIER_WIDE_SHORT else (334.0 if is_large else 220.0))
	ctrl_w = minf(ctrl_w, right_w - 84.0 - man_gap) if right_w >= 260.0 else right_w
	var man_w := right_w - ctrl_w - man_gap

	# 8x2 Warm Zero-Black Palette
	_pal_rects.clear()
	var pal_g := 3.0 if is_tiny else (6.0 if is_large else 4.0)
	var pal_w := floorf((ctrl_w - 7.0 * pal_g) / 8.0)
	var pal_h := 18.0 if _tier != M.TIER_DESKTOP else (28.0 if is_large else 22.0)
	var pal_y0 := body_y + (8.0 if _tier != M.TIER_DESKTOP else (14.0 if is_large else 10.0))
	for pi in range(16):
		var col := pi % 8
		var row := pi / 8
		_pal_rects.append(Rect2(right_x + float(col) * (pal_w + pal_g), pal_y0 + float(row) * (pal_h + pal_g), pal_w, pal_h))

	# 5 Drawing Tool Keycaps
	_tool_rects.clear()
	var ty := pal_y0 + (pal_h + pal_g) * 2.0 + (6.0 if _tier != M.TIER_DESKTOP else (14.0 if is_large else 8.0))
	var tg := 3.0 if is_tiny else (6.0 if is_large else 4.0)
	var tools := ["brush", "fill", "mirror", "precision", "undo"]
	var tw := floorf((ctrl_w - float(tools.size() - 1) * tg) / float(tools.size()))
	var th := 22.0 if _tier != M.TIER_DESKTOP else (28.0 if is_large else 24.0)
	for ti in range(tools.size()):
		_tool_rects[tools[ti]] = Rect2(right_x + float(ti) * (tw + tg), ty, tw, th)

	# 4x2 Pattern Slot Deck + Page Controls (< 1/N >)
	_slot_rects.clear()
	var sy := ty + th + (8.0 if _tier != M.TIER_DESKTOP else (14.0 if is_large else 10.0))
	var sg := 4.0 if is_tiny else (6.0 if is_large else 5.0)
	var sw := floorf((ctrl_w - 3.0 * sg) / 4.0)
	var pag_h := 20.0 if _tier != M.TIER_DESKTOP else (24.0 if is_large else 22.0)
	var deck_avail_h := (_body_rect.end.y - 8.0 - pag_h - 6.0) - sy
	var sh := clampf(floorf((deck_avail_h - sg) * 0.5), 42.0, 76.0 if is_large else 62.0)
	for si in range(8):
		var sc := si % 4
		var sr := si / 4
		_slot_rects.append(Rect2(right_x + float(sc) * (sw + sg), sy + float(sr) * (sh + sg), sw, sh))

	var pag_y := sy + sh * 2.0 + sg + 6.0
	var pb_w := 32.0 if _tier != M.TIER_DESKTOP else 40.0
	_slot_prev_rect = Rect2(right_x, pag_y, pb_w, pag_h)
	_slot_next_rect = Rect2(right_x + ctrl_w - pb_w, pag_y, pb_w, pag_h)

	if man_w >= 80.0:
		_mannequin_rect = Rect2(right_x + ctrl_w + man_gap, pal_y0, man_w, (pag_y + pag_h) - pal_y0)
	else:
		_mannequin_rect = Rect2()

	# Bottom Footer: Wearable Template Keycap + 3 Neutral Apply Keycaps + Single Coral Save CTA
	var fy := py + ph - pad - foot_h
	var ag := 5.0 if _tier != M.TIER_DESKTOP else (8.0 if is_large else 6.0)
	var tpl_w := 62.0 if is_tiny else (92.0 if is_large else 72.0)
	var aw := 66.0 if is_tiny else (106.0 if is_large else 78.0)
	_tpl_rect = Rect2(px + pad, fy, tpl_w, foot_h)
	_wear_rect = Rect2(_tpl_rect.end.x + ag, fy, aw, foot_h)
	_ground_rect = Rect2(_wear_rect.end.x + ag, fy, aw, foot_h)
	_flag_rect = Rect2(_ground_rect.end.x + ag, fy, aw + 4.0, foot_h)
	var save_w := 92.0 if is_tiny else (148.0 if is_large else 108.0)
	_save_rect = Rect2(px + pw - pad - save_w, fy, save_w, foot_h)


func _collect_hit_rects() -> Dictionary:
	var hits: Dictionary = {
		"close": _close_rect,
		"tpl": _tpl_rect,
		"wear": _wear_rect,
		"ground": _ground_rect,
		"flag": _flag_rect,
		"save": _save_rect,
		"slot_prev": _slot_prev_rect,
		"slot_next": _slot_next_rect,
	}
	for pi in range(_pal_rects.size()):
		hits["pal_%d" % pi] = _pal_rects[pi]
	for tk in _tool_rects.keys():
		hits["tool_%s" % String(tk)] = _tool_rects[tk] as Rect2
	for si in range(_slot_rects.size()):
		hits["slot_%d" % si] = _slot_rects[si]
	if _mannequin_rect.has_area():
		hits["mannequin"] = _mannequin_rect
	return hits


func _paint_at(mp: Vector2, is_eyedrop: bool = false) -> void:
	if not _canvas_rect.has_point(mp):
		return
	var dim := 32 if _active_kind == "p32" else 16
	var cell_px := _canvas_rect.size.x / float(dim)
	var cx := clampi(int((mp.x - _canvas_rect.position.x) / cell_px), 0, dim - 1)
	var cy := clampi(int((mp.y - _canvas_rect.position.y) / cell_px), 0, dim - 1)
	var idx := cy * dim + cx
	if idx < 0 or idx >= _active_pixels.size():
		return
	if is_eyedrop:
		_active_color_idx = clampi(int(_active_pixels[idx]), 0, 15)
		queue_redraw()
		return
	if _tool_mode == "fill":
		var orig := int(_active_pixels[idx])
		if orig == _active_color_idx:
			return
		var q: Array[Vector2i] = [Vector2i(cx, cy)]
		var head := 0
		while head < q.size():
			var cur := q[head]; head += 1
			var ci := cur.y * dim + cur.x
			if int(_active_pixels[ci]) != orig:
				continue
			_active_pixels[ci] = _active_color_idx
			for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var nx: int = cur.x + d.x
				var ny: int = cur.y + d.y
				if nx >= 0 and ny >= 0 and nx < dim and ny < dim and int(_active_pixels[ny * dim + nx]) == orig:
					q.append(Vector2i(nx, ny))
	else:
		_active_pixels[idx] = _active_color_idx
		if _mirror_x:
			_active_pixels[cy * dim + (dim - 1 - cx)] = _active_color_idx
	_canvas_dirty = true
	_mannequin_dirty = true
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		if (event as InputEventKey).keycode == KEY_ESCAPE:
			close_modal(); accept_event(); return
	_kstate.update(self, event, _collect_hit_rects())
	if event is InputEventMouseMotion and _painting:
		_paint_at((event as InputEventMouseMotion).position, false)
		accept_event()
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if not mb.pressed:
			_painting = false
			return
		var mp := mb.position
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			if _canvas_rect.has_point(mp):
				_paint_at(mp, true)
			else:
				close_modal()
			accept_event(); return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if _close_rect.has_point(mp) or not _panel_rect.has_point(mp):
			close_modal(); accept_event(); return
		if _canvas_rect.has_point(mp):
			_push_undo()
			_painting = true
			_paint_at(mp, false)
			accept_event(); return
		if _mannequin_rect.has_area() and _mannequin_rect.has_point(mp):
			var footer_split_y := _mannequin_rect.end.y - 26.0
			if mp.y >= footer_split_y:
				var dir_step := -1 if mp.x < _mannequin_rect.get_center().x else 1
				_preview_pose = posmod(_preview_pose + dir_step, PREVIEW_ANGLE_LABELS.size())
				_mannequin_dirty = true
			else:
				_preview_walking = not _preview_walking
				_update_mannequin_frame()
			ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw(); accept_event(); return
		if _tpl_rect.has_point(mp):
			_wear_tpl_idx = (_wear_tpl_idx + 1) % WEAR_TEMPLATES.size()
			_mannequin_dirty = true
			ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw(); accept_event(); return
		for pi in range(_pal_rects.size()):
			if _pal_rects[pi].has_point(mp):
				_active_color_idx = pi
				ValleyPocketUiTheme.play_sfx("press", self)
				queue_redraw(); accept_event(); return
		if (_tool_rects.get("brush", Rect2()) as Rect2).has_point(mp):
			_tool_mode = "brush"; ValleyPocketUiTheme.play_sfx("tab", self); queue_redraw(); accept_event(); return
		if (_tool_rects.get("fill", Rect2()) as Rect2).has_point(mp):
			_tool_mode = "fill"; ValleyPocketUiTheme.play_sfx("tab", self); queue_redraw(); accept_event(); return
		if (_tool_rects.get("mirror", Rect2()) as Rect2).has_point(mp):
			_mirror_x = not _mirror_x; ValleyPocketUiTheme.play_sfx("tab", self); queue_redraw(); accept_event(); return
		if (_tool_rects.get("precision", Rect2()) as Rect2).has_point(mp):
			_push_undo()
			if _active_kind == "s16":
				_active_kind = "p32"
				_active_pixels = IsleDesignsScript.upscale_16_to_32(_active_pixels)
			else:
				_active_kind = "s16"
				_active_pixels = IsleDesignsScript.downsample_32_to_16(_active_pixels)
			_canvas_dirty = true
			_mannequin_dirty = true
			ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw(); accept_event(); return
		if (_tool_rects.get("undo", Rect2()) as Rect2).has_point(mp):
			if not _undo_stack.is_empty():
				var prev := _undo_stack.pop_back() as Dictionary
				_active_kind = String(prev["kind"])
				_active_pixels = prev["pixels"] as PackedInt32Array
				_canvas_dirty = true
				_mannequin_dirty = true
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw()
			accept_event(); return
		if _slot_prev_rect.has_point(mp):
			if _slot_page > 0:
				_slot_page -= 1
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw()
			accept_event(); return
		if _slot_next_rect.has_point(mp):
			if _slot_page < _total_slot_pages() - 1:
				_slot_page += 1
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw()
			accept_event(); return
		for si in range(_slot_rects.size()):
			if _slot_rects[si].has_point(mp):
				var global_si := _slot_page * 8 + si
				if global_si < _max_slot_count():
					_load_slot(global_si)
					ValleyPocketUiTheme.play_sfx("tab", self)
					queue_redraw()
				accept_event(); return
		if _save_rect.has_point(mp):
			_slot_tex_cache.clear()
			ValleyPocketUiTheme.play_sfx("confirm", self)
			design_saved.emit(_current_slot_id(), _active_kind, _active_name, _active_pixels.duplicate())
			accept_event(); return
		if _wear_rect.has_point(mp):
			_slot_tex_cache.clear()
			ValleyPocketUiTheme.play_sfx("confirm", self)
			design_saved.emit(_current_slot_id(), _active_kind, _active_name, _active_pixels.duplicate())
			design_wear_requested.emit(_current_slot_id())
			accept_event(); return
		if _ground_rect.has_point(mp):
			_slot_tex_cache.clear()
			ValleyPocketUiTheme.play_sfx("confirm", self)
			design_saved.emit(_current_slot_id(), _active_kind, _active_name, _active_pixels.duplicate())
			design_ground_requested.emit(_current_slot_id())
			accept_event(); return
		if _flag_rect.has_point(mp):
			_slot_tex_cache.clear()
			ValleyPocketUiTheme.play_sfx("confirm", self)
			design_saved.emit(_current_slot_id(), _active_kind, _active_name, _active_pixels.duplicate())
			design_flag_requested.emit(_current_slot_id())
			accept_event(); return


func _draw() -> void:
	if not is_open:
		return
	_compute_layout()
	_rebuild_canvas_tex_if_needed()
	_rebuild_mannequin_if_needed()
	var f := M.get_body_font()
	if f == null:
		return
	draw_rect(Rect2(Vector2.ZERO, size), M.COL_BACKDROP, true)
	M.draw_chassis(self, _panel_rect, true, M.COL_PANEL)

	var is_tiny := (_tier == M.TIER_TINY)
	var is_large := (_tier == M.TIER_DESKTOP and size.x >= 860.0 and size.y >= 540.0)
	var pad := 8.0 if _tier != M.TIER_DESKTOP else (16.0 if is_large else 10.0)
	var px := _panel_rect.position.x
	var py := _panel_rect.position.y
	M.draw_rainbow_emblem(self, Vector2(px + pad, roundf(py + pad + (_close_rect.size.y - 14.0) * 0.5)), 10.0)
	M.draw_text(self, f, Vector2(px + pad + 28.0, M.text_baseline_y(py + pad, _close_rect.size.y, 12)), "图案工坊", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
	var dim_lbl := "32×32" if _active_kind == "p32" else "16×16"
	var dim_w := maxf(66.0, M.measure_text_px(dim_lbl, 12) + 42.0)
	M.draw_badge_pill(self, Rect2(_close_rect.position.x - dim_w - 6.0, py + pad + 1.0, dim_w, _close_rect.size.y - 2.0), "sparkle", dim_lbl, Color("#EDF6EE"), Color("#A9D2B2"), M.COL_ACCENT_TEXT)
	M.draw_icon_keycap(self, _close_rect, "close", "", "normal", _kstate.is_pressed("close"), _kstate.is_hovered("close"))

	M.draw_lcd_screen(self, _body_rect, false, true)
	var left_w := 202.0 if is_tiny else (206.0 if _tier == M.TIER_WIDE_SHORT else (344.0 if is_large else 270.0))
	M.draw_hairline(self, _body_rect.position.x + left_w, _body_rect.position.y + 8.0, _body_rect.size.y - 16.0, true)

	# Cached Pixel Canvas (1 texture draw call + crisp 1px pixel grid!)
	var pal := IsleTownHallScript.FLAG_PALETTE_HEX
	var dim := 32 if _active_kind == "p32" else 16
	var cell_px := _canvas_rect.size.x / float(dim)
	if _canvas_tex != null:
		draw_texture_rect(_canvas_tex, _canvas_rect, false)
	for g in range(1, dim):
		var is_mid := (g == dim / 2)
		var gc := Color(0.35, 0.33, 0.29, 0.26 if is_mid else 0.13)
		var gx := roundf(_canvas_rect.position.x + float(g) * cell_px)
		var gy := roundf(_canvas_rect.position.y + float(g) * cell_px)
		draw_rect(Rect2(gx, _canvas_rect.position.y, 1.0, _canvas_rect.size.y), gc, true)
		draw_rect(Rect2(_canvas_rect.position.x, gy, _canvas_rect.size.x, 1.0), gc, true)
	_draw_template_uv_guides()
	draw_rect(_canvas_rect, M.COL_LINE, false, 2.0)

	# 16 Warm Colors Palette with interactive hover/press
	for pi in range(_pal_rects.size()):
		var pr := _pal_rects[pi]
		var is_sel_c := (pi == _active_color_idx)
		var is_hov_c := _kstate.is_hovered("pal_%d" % pi)
		var bd_c := M.COL_HOT if is_sel_c else (M.COL_INK if is_hov_c else M.COL_LINE)
		draw_rect(pr, bd_c, true)
		draw_rect(pr.grow(-2.0 if is_sel_c else -1.0), Color(pal[pi]), true)
		if is_sel_c:
			draw_rect(Rect2(pr.position.x + 2.0, pr.position.y + 2.0, pr.size.x - 4.0, 1.0), Color("#FFFBF0"), true)

	# 5 Tools with tactile KeycapState
	var short_tool := (not is_large and (_tool_rects["brush"] as Rect2).size.x < 56.0)
	M.draw_icon_keycap(self, _tool_rects["brush"] as Rect2, "shirt_pen", "笔" if short_tool else "画笔", "mint" if _tool_mode == "brush" else "normal", _kstate.is_pressed("tool_brush"), _kstate.is_hovered("tool_brush"))
	M.draw_icon_keycap(self, _tool_rects["fill"] as Rect2, "roller", "填" if short_tool else "填充", "mint" if _tool_mode == "fill" else "normal", _kstate.is_pressed("tool_fill"), _kstate.is_hovered("tool_fill"))
	M.draw_icon_keycap(self, _tool_rects["mirror"] as Rect2, "sliders", "轴" if short_tool else "对称", "mint" if _mirror_x else "normal", _kstate.is_pressed("tool_mirror"), _kstate.is_hovered("tool_mirror"))
	M.draw_icon_keycap(self, _tool_rects["precision"] as Rect2, "sparkle", "32" if _active_kind == "s16" else "16", "normal", _kstate.is_pressed("tool_precision"), _kstate.is_hovered("tool_precision"))
	M.draw_icon_keycap(self, _tool_rects["undo"] as Rect2, "undo", "撤" if short_tool else "撤销", "normal" if not _undo_stack.is_empty() else "locked", not _undo_stack.is_empty() and _kstate.is_pressed("tool_undo"), not _undo_stack.is_empty() and _kstate.is_hovered("tool_undo"))

	# 8 Pattern Slots (Paginated across ALL slots!) with cached full-res pixel textures
	for si in range(_slot_rects.size()):
		var sr := _slot_rects[si]
		var global_si := _slot_page * 8 + si
		var active_s := (global_si == _selected_slot_idx)
		var sk := "slot_%d" % si
		var sf := M.draw_keycap(self, sr, "mint" if active_s else "normal", _kstate.is_pressed(sk), _kstate.is_hovered(sk))
		if active_s:
			M.draw_led(self, Vector2(sf.end.x - 8.0, sf.position.y + 3.0), true)
		if designs != null and global_si < designs.slots.size():
			var sl := designs.slots[global_si]
			var stex := _get_slot_thumb_tex(sl)
			var show_nm := (sf.size.y >= 54.0)
			var avail_h := sf.size.y - (18.0 if show_nm else 6.0)
			var p_sz := minf(sf.size.x - 8.0, avail_h)
			p_sz = 32.0 if p_sz >= 32.0 else 16.0
			var ox := floorf(sf.position.x + (sf.size.x - p_sz) * 0.5)
			var oy := floorf(sf.position.y + (avail_h - p_sz) * 0.5 + 2.0)
			draw_texture_rect(stex, Rect2(ox, oy, p_sz, p_sz), false)
			draw_rect(Rect2(ox, oy, p_sz, p_sz), M.COL_LINE, false, 1.0)
			if show_nm:
				M.draw_text(self, f, Vector2(sf.position.x + 2.0, sf.end.y - 3.0), M.fit_text_px(String(sl.get("name", "")), sf.size.x - 4.0, 12), HORIZONTAL_ALIGNMENT_CENTER, sf.size.x - 4.0, 12, M.COL_ON_INK if active_s else M.COL_INK_DEEP)
		else:
			M.draw_text(self, f, Vector2(sf.position.x, M.text_baseline_y(sf.position.y, sf.size.y, 12)), "+", HORIZONTAL_ALIGNMENT_CENTER, sf.size.x, 12, M.COL_VENT)

	# Slot Deck Page Strip
	var tot_p := _total_slot_pages()
	var can_prev := _slot_page > 0
	var can_next := _slot_page < tot_p - 1
	M.draw_icon_keycap(self, _slot_prev_rect, "chevron_left", "", "normal" if can_prev else "locked", can_prev and _kstate.is_pressed("slot_prev"), can_prev and _kstate.is_hovered("slot_prev"))
	M.draw_icon_keycap(self, _slot_next_rect, "chevron_right", "", "normal" if can_next else "locked", can_next and _kstate.is_pressed("slot_next"), can_next and _kstate.is_hovered("slot_next"))
	var mid_x := _slot_prev_rect.end.x + 4.0
	var mid_w := _slot_next_rect.position.x - mid_x - 4.0
	if mid_w >= 28.0:
		var pg_r := Rect2(mid_x, _slot_prev_rect.position.y, mid_w, _slot_prev_rect.size.y)
		M._draw_round_box(self, pg_r, Color("#F3EFE2"), M.COL_RULE, 1, 5)
		M.draw_text(self, f, Vector2(pg_r.position.x, M.text_baseline_y(pg_r.position.y, pg_r.size.y, 12)), "%d / %d" % [_slot_page + 1, tot_p], HORIZONTAL_ALIGNMENT_CENTER, pg_r.size.x, 12, M.COL_SCREEN_INK)

	# Live 6-Angle UV Mannequin Preview Card (exact integer pixel scaling!)
	if _mannequin_rect.has_area():
		var mh := _kstate.is_hovered("mannequin")
		M.draw_cozy_card(self, _mannequin_rect, Color("#FAF6EB") if mh else M.COL_SHELL, M.COL_LINE if mh else M.COL_RULE, Color("#E4DDD0"), 3.0)
		if _mannequin_tex != null:
			var avail_r := Rect2(_mannequin_rect.position.x + 4.0, _mannequin_rect.position.y + 18.0, _mannequin_rect.size.x - 8.0, maxf(32.0, _mannequin_rect.size.y - 40.0))
			M.draw_pixel_thumb(self, _mannequin_tex, avail_r)
		var motion_badge := "步态" if _preview_walking else "站姿"
		M.draw_text(self, f, Vector2(_mannequin_rect.position.x + 4.0, _mannequin_rect.position.y + 14.0), motion_badge, HORIZONTAL_ALIGNMENT_CENTER, _mannequin_rect.size.x - 8.0, 12, M.COL_ACCENT_TEXT if _preview_walking else M.COL_SCREEN_DIM)
		var ang_txt := "< %s >" % PREVIEW_ANGLE_LABELS[clampi(_preview_pose, 0, PREVIEW_ANGLE_LABELS.size() - 1)]
		M.draw_text(self, f, Vector2(_mannequin_rect.position.x + 4.0, _mannequin_rect.end.y - 7.0), ang_txt, HORIZONTAL_ALIGNMENT_CENTER, _mannequin_rect.size.x - 8.0, 12, M.COL_SCREEN_INK)

	# Bottom Bar: Template Selector + 3 Apply Keycaps + Status + Single Coral Save CTA
	var tpl_def := WEAR_TEMPLATES[clampi(_wear_tpl_idx, 0, WEAR_TEMPLATES.size() - 1)]
	var tpl_lbl := String(tpl_def["label"])
	M.draw_icon_keycap(self, _tpl_rect, String(tpl_def["icon"]), tpl_lbl, "mint", _kstate.is_pressed("tpl"), _kstate.is_hovered("tpl"))
	M.draw_icon_keycap(self, _wear_rect, "shirt", "穿上" if not is_large else "穿上身", "normal", _kstate.is_pressed("wear"), _kstate.is_hovered("wear"))
	M.draw_icon_keycap(self, _ground_rect, "roller", "铺地" if not is_large else "铺地面", "normal", _kstate.is_pressed("ground"), _kstate.is_hovered("ground"))
	M.draw_icon_keycap(self, _flag_rect, "flag", "设旗" if is_tiny else "设旗帜", "normal", _kstate.is_pressed("flag"), _kstate.is_hovered("flag"))
	if not _status_msg.is_empty():
		var sx := _flag_rect.end.x + 6.0
		var sw_s := _save_rect.position.x - sx - 6.0
		if sw_s > 30.0:
			M.draw_text(self, f, Vector2(sx, M.text_baseline_y(_save_rect.position.y, _save_rect.size.y, 12)), M.fit_text_px(_status_msg, sw_s, 12), HORIZONTAL_ALIGNMENT_CENTER, sw_s, 12, M.COL_ACCENT_TEXT)
	M.draw_icon_keycap(self, _save_rect, "check", "保存", "coral", _kstate.is_pressed("save"), _kstate.is_hovered("save"))


func _draw_template_uv_guides() -> void:
	## 在画布上绘制极轻柔的裁缝制版虚线，直观提示领口、肩袖区、收腰线与帽檐配色带。
	var tpl := WEAR_TEMPLATES[clampi(_wear_tpl_idx, 0, WEAR_TEMPLATES.size() - 1)]
	var gid := String(tpl["id"])
	var c0 := _canvas_rect.position
	var cw := _canvas_rect.size.x
	var ch := _canvas_rect.size.y
	var guide_col := Color(0.26, 0.16, 0.18, 0.24)
	var hi_col := Color(0.98, 0.96, 0.90, 0.28)
	if gid in ["canvas_tee", "canvas_coat"]:
		# 领口弧线 + 左右肩袖采样线 (u=0.24 / 0.76) + 罗纹下摆线 (v=0.84)
		var neck_l := c0.x + cw * 0.34
		var neck_r := c0.x + cw * 0.66
		var neck_b := c0.y + ch * 0.14
		_draw_dashed_seg(Vector2(neck_l, c0.y + 2.0), Vector2(neck_l, neck_b), guide_col, hi_col)
		_draw_dashed_seg(Vector2(neck_l, neck_b), Vector2(neck_r, neck_b), guide_col, hi_col)
		_draw_dashed_seg(Vector2(neck_r, neck_b), Vector2(neck_r, c0.y + 2.0), guide_col, hi_col)
		var slv_y := c0.y + ch * 0.44
		_draw_dashed_seg(Vector2(c0.x + cw * 0.24, c0.y + 2.0), Vector2(c0.x + cw * 0.24, slv_y), guide_col, hi_col)
		_draw_dashed_seg(Vector2(c0.x + cw * 0.76, c0.y + 2.0), Vector2(c0.x + cw * 0.76, slv_y), guide_col, hi_col)
		if gid == "canvas_coat":
			var hem_y := c0.y + ch * 0.84
			_draw_dashed_seg(Vector2(c0.x + 2.0, hem_y), Vector2(c0.x + cw - 2.0, hem_y), guide_col, hi_col)
	elif gid == "canvas_dress":
		# 领口 + 收腰线 (v=0.52) + 裙摆滚边线 (v=0.84)
		var neck_l := c0.x + cw * 0.34
		var neck_r := c0.x + cw * 0.66
		var neck_b := c0.y + ch * 0.12
		_draw_dashed_seg(Vector2(neck_l, c0.y + 2.0), Vector2(neck_l, neck_b), guide_col, hi_col)
		_draw_dashed_seg(Vector2(neck_l, neck_b), Vector2(neck_r, neck_b), guide_col, hi_col)
		_draw_dashed_seg(Vector2(neck_r, neck_b), Vector2(neck_r, c0.y + 2.0), guide_col, hi_col)
		var waist_y := c0.y + ch * 0.52
		_draw_dashed_seg(Vector2(c0.x + 2.0, waist_y), Vector2(c0.x + cw - 2.0, waist_y), guide_col, hi_col)
	elif gid == "canvas_cap":
		# 帽冠弧顶区 + 下沿帽檐取色带 (v=0.80)
		var brim_y := c0.y + ch * 0.80
		_draw_dashed_seg(Vector2(c0.x + 2.0, brim_y), Vector2(c0.x + cw - 2.0, brim_y), guide_col, hi_col)
	elif gid == "beret_clover":
		# 贝雷帽中心徽章安全区
		var top_y := c0.y + ch * 0.16
		var bot_y := c0.y + ch * 0.84
		_draw_dashed_seg(Vector2(c0.x + 2.0, top_y), Vector2(c0.x + cw - 2.0, top_y), guide_col, hi_col)
		_draw_dashed_seg(Vector2(c0.x + 2.0, bot_y), Vector2(c0.x + cw - 2.0, bot_y), guide_col, hi_col)


func _draw_dashed_seg(a: Vector2, b: Vector2, c_dark: Color, c_light: Color) -> void:
	var dir := b - a
	var dist := dir.length()
	if dist < 2.0:
		return
	var u := dir / dist
	var t := 0.0
	var step := 6.0
	while t < dist:
		var t1 := minf(t + 3.0, dist)
		draw_line(a + u * t + Vector2(1.0, 1.0), a + u * t1 + Vector2(1.0, 1.0), c_light, 1.0)
		draw_line(a + u * t, a + u * t1, c_dark, 1.0)
		t += step
