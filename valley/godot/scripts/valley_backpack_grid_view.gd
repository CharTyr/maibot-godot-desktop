extends Control
## Mai Valley · 一格一物随身口袋网格（5×4 共 20 枚大格子，支持拖拽换位、空位摆放与双击手持）
## 面向 preload 使用，不声明全局 class_name。

const UI = preload("res://scripts/valley_pocket_ui_theme.gd")
const ItemLedger = preload("res://scripts/valley_item_ledger.gd")

signal item_selected(item_id: String)
signal slot_drop_requested(item_id: String, source_kind: String, target_slot: int)
signal hand_drop_requested(item_id: String, source_kind: String)
signal quick_equip_requested(item_id: String)
signal drag_state_changed(is_dragging: bool, over_hand: bool)

const COLS: int = ItemLedger.BACKPACK_COLS
const ROWS: int = ItemLedger.BACKPACK_ROWS
const CAPACITY: int = ItemLedger.BACKPACK_CAPACITY

var slot_px: int = 66
var gap_px: int = 8
var slot_items: Dictionary = {} # slot_idx -> item dict
var selected_item_id: String = ""
var hovered_slot: int = -1
var hand_drop_zone: Control = null

var _press_item: Dictionary = {}
var _press_pos: Vector2 = Vector2.ZERO
var _last_click_id: String = ""
var _last_click_ms: int = 0

var is_dragging: bool = false
var drag_item: Dictionary = {}
var drag_source: String = "" # "backpack" | "held" | "world_surface"
var drag_pointer_local: Vector2 = Vector2.ZERO
var drag_target_slot: int = -1
var drag_over_hand: bool = false


func _init(p_slot_px: int = 66, p_gap_px: int = 8) -> void:
	slot_px = clampi(p_slot_px, 48, 80)
	gap_px = clampi(p_gap_px, 4, 12)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	clip_contents = false
	z_index = 8
	mouse_filter = Control.MOUSE_FILTER_STOP
	var total_w := float(COLS * slot_px + (COLS - 1) * gap_px)
	var total_h := float(ROWS * slot_px + (ROWS - 1) * gap_px)
	custom_minimum_size = Vector2(total_w, total_h)
	size = custom_minimum_size


func set_items(p_items: Array[Dictionary], p_selected_id: String = "") -> void:
	slot_items.clear()
	for it in p_items:
		var loc: Dictionary = it.get("location", {})
		var si := int(loc.get("slot_idx", -1))
		if si >= 0 and si < CAPACITY:
			slot_items[si] = it.duplicate(true)
	if not p_selected_id.is_empty():
		selected_item_id = p_selected_id
	queue_redraw()


func cancel_drag() -> void:
	var was := is_dragging
	_press_item = {}
	is_dragging = false
	drag_item = {}
	drag_source = ""
	drag_target_slot = -1
	drag_over_hand = false
	if was:
		emit_signal("drag_state_changed", false, false)
	queue_redraw()


func begin_external_drag(item_dict: Dictionary, source_kind: String) -> void:
	if item_dict.is_empty():
		return
	_press_item = {}
	is_dragging = true
	drag_item = item_dict.duplicate(true)
	drag_source = source_kind
	selected_item_id = String(item_dict.get("item_id", ""))
	drag_pointer_local = get_local_mouse_position()
	_update_drag_target()
	emit_signal("item_selected", selected_item_id)
	emit_signal("drag_state_changed", true, drag_over_hand)
	UI.play_sfx("press", self)
	queue_redraw()


func _slot_rect(slot_idx: int) -> Rect2:
	var col := slot_idx % COLS
	var row := int(slot_idx / COLS)
	return Rect2(
		float(col * (slot_px + gap_px)),
		float(row * (slot_px + gap_px)),
		float(slot_px),
		float(slot_px)
	)


func _slot_at_local_pos(p: Vector2) -> int:
	if p.x < 0.0 or p.y < 0.0 or p.x >= size.x or p.y >= size.y:
		return -1
	var step := float(slot_px + gap_px)
	var col := int(floorf(p.x / step))
	var row := int(floorf(p.y / step))
	if col < 0 or col >= COLS or row < 0 or row >= ROWS:
		return -1
	var idx := row * COLS + col
	if _slot_rect(idx).grow(float(gap_px) * 0.45).has_point(p):
		return idx
	return -1


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if is_dragging:
		if event is InputEventMouseMotion:
			drag_pointer_local = get_local_mouse_position()
			_update_drag_target()
			queue_redraw()
			return
		if event is InputEventKey and event.pressed and not event.echo:
			if (event as InputEventKey).keycode == KEY_ESCAPE:
				cancel_drag()
				get_viewport().set_input_as_handled()
				return
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
				drag_pointer_local = get_local_mouse_position()
				_update_drag_target()
				_finish_drag()
				get_viewport().set_input_as_handled()
				return


func _gui_input(event: InputEvent) -> void:
	if is_dragging:
		return
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if not _press_item.is_empty() and mm.position.distance_to(_press_pos) >= 5.0:
			is_dragging = true
			drag_item = _press_item.duplicate(true)
			drag_source = "backpack"
			_press_item = {}
			drag_pointer_local = mm.position
			_update_drag_target()
			emit_signal("drag_state_changed", true, drag_over_hand)
			UI.play_sfx("press", self)
			queue_redraw()
			accept_event()
			return
		var hs := _slot_at_local_pos(mm.position)
		if hs != hovered_slot:
			hovered_slot = hs
			if hs >= 0 and slot_items.has(hs):
				tooltip_text = _build_item_tooltip(slot_items[hs])
			else:
				tooltip_text = ""
			queue_redraw()
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				var si := _slot_at_local_pos(mb.position)
				if si >= 0 and slot_items.has(si):
					var hit: Dictionary = slot_items[si]
					var iid := String(hit.get("item_id", ""))
					var now_ms := Time.get_ticks_msec()
					if iid == _last_click_id and (now_ms - _last_click_ms) <= 340:
						_last_click_id = ""
						_press_item = {}
						emit_signal("quick_equip_requested", iid)
						accept_event()
						return
					_last_click_id = iid
					_last_click_ms = now_ms
					selected_item_id = iid
					_press_item = hit.duplicate(true)
					_press_pos = mb.position
					emit_signal("item_selected", iid)
					UI.play_sfx("hover", self)
					queue_redraw()
				else:
					_press_item = {}
				accept_event()
			else:
				_press_item = {}


func _update_drag_target() -> void:
	drag_over_hand = false
	if hand_drop_zone != null and is_instance_valid(hand_drop_zone) and hand_drop_zone.is_visible_in_tree():
		if hand_drop_zone.get_global_rect().has_point(get_global_mouse_position()):
			drag_over_hand = true
			drag_target_slot = -1
			emit_signal("drag_state_changed", true, true)
			return
	drag_target_slot = _slot_at_local_pos(drag_pointer_local)
	emit_signal("drag_state_changed", true, false)


func _finish_drag() -> void:
	var item_id := String(drag_item.get("item_id", ""))
	var src := drag_source
	var dst_slot := drag_target_slot
	var over_hand := drag_over_hand
	cancel_drag()
	if item_id.is_empty():
		return
	if over_hand:
		emit_signal("hand_drop_requested", item_id, src)
	elif dst_slot >= 0:
		emit_signal("slot_drop_requested", item_id, src, dst_slot)
	else:
		UI.play_sfx("close", self)


static func _build_item_tooltip(it: Dictionary) -> String:
	var title := String(it.get("title", "物品"))
	if String(it.get("kind", "")) == "book":
		var st: Dictionary = it.get("state", {})
		var pct := int(roundf(float(st.get("reading_progress", 0.0)) * 100.0))
		return "%s · 已读 %d%%" % [title, pct]
	return title


static func _palette_for_item(it: Dictionary) -> Dictionary:
	var kind := String(it.get("kind", "")).to_lower()
	var bid := String(it.get("block_id", "")).to_lower()
	if kind == "book":
		return {"fill": Color("#E4EFE0"), "sel": Color("#CFE5C5"), "hi": Color("#F7FBF3"), "edge": Color("#5C8063")}
	if kind in ["drink", "food"]:
		return {"fill": Color("#FAF6EB"), "sel": Color("#E2EED9"), "hi": Color("#FFFDF8"), "edge": Color("#9A8E7D")}
	if kind in ["lamp", "tool", "instrument"]:
		return {"fill": Color("#F5EAD0"), "sel": Color("#F0DBB2"), "hi": Color("#FEF9ED"), "edge": Color("#9A7B4F")}
	if kind in ["furniture", "furniture_large", "container", "decor"]:
		return {"fill": Color("#EDE6F1"), "sel": Color("#E0D2E8"), "hi": Color("#FAF6FC"), "edge": Color("#7F6E8A")}
	if "book" in bid:
		return {"fill": Color("#E4EFE0"), "sel": Color("#CFE5C5"), "hi": Color("#F7FBF3"), "edge": Color("#5C8063")}
	if "lamp" in bid or "easel" in bid or "watering" in bid:
		return {"fill": Color("#F5EAD0"), "sel": Color("#F0DBB2"), "hi": Color("#FEF9ED"), "edge": Color("#9A7B4F")}
	return {"fill": Color("#FAF6EB"), "sel": Color("#E2EED9"), "hi": Color("#FFFDF8"), "edge": Color("#9A8E7D")}


static func draw_item_pixel_art(canvas: CanvasItem, it: Dictionary, rect: Rect2) -> void:
	var kind := String(it.get("kind", "")).to_lower()
	var bid := String(it.get("block_id", "")).to_lower()
	var ink := UI.COL_INK
	var cx := rect.position.x + rect.size.x * 0.5
	var cy := rect.position.y + rect.size.y * 0.5
	var s := minf(rect.size.x, rect.size.y)

	var draw_kind := kind
	if draw_kind.is_empty() or draw_kind in ["prop", "item", "misc"]:
		if "book" in bid:
			draw_kind = "book"
		elif "lamp" in bid:
			draw_kind = "lamp"
		elif "cup" in bid or "tea" in bid:
			draw_kind = "drink"
		elif "chair" in bid or "easel" in bid or "watering" in bid:
			draw_kind = "tool"
		elif "desk" in bid or "table" in bid or "basket" in bid or "box" in bid:
			draw_kind = "container"

	if draw_kind == "book":
		var bw := roundf(s * 0.62)
		var bh := roundf(s * 0.76)
		var bx := roundf(cx - bw * 0.5)
		var by := roundf(cy - bh * 0.5)
		canvas.draw_rect(Rect2(bx, by, bw, bh), ink, true)
		canvas.draw_rect(Rect2(bx + 2, by + 2, bw - 4, bh - 4), Color("#638C6B"), true)
		canvas.draw_rect(Rect2(bx + 2, by + 2, 5, bh - 4), Color("#4A6E52"), true)
		canvas.draw_rect(Rect2(bx + bw - 6, by + 3, 4, bh - 6), Color("#FAF4E4"), true)
		var em := maxf(6.0, roundf(bw * 0.28))
		canvas.draw_rect(Rect2(roundf(bx + 7 + (bw - 14 - em) * 0.5), roundf(by + bh * 0.28), em, em), Color("#DCEAD0"), true)
		canvas.draw_rect(Rect2(roundf(bx + bw * 0.44), by + bh - 3, 4, 6), Color("#E36F5B"), true)
		return

	if draw_kind == "lamp":
		var shade_w := roundf(s * 0.64)
		var shade_h := roundf(s * 0.38)
		var lx := roundf(cx - shade_w * 0.5)
		var ly := roundf(cy - s * 0.40)
		canvas.draw_rect(Rect2(lx, ly, shade_w, shade_h), ink, true)
		canvas.draw_rect(Rect2(lx + 2, ly + 2, shade_w - 4, shade_h - 4), Color("#F6D68B"), true)
		canvas.draw_rect(Rect2(lx + 4, ly + 2, shade_w - 8, 3), Color("#FFF7DC"), true)
		var stem_x := roundf(cx - 3.0)
		canvas.draw_rect(Rect2(stem_x, ly + shade_h, 6, roundf(s * 0.28)), ink, true)
		canvas.draw_rect(Rect2(stem_x + 2, ly + shade_h, 2, roundf(s * 0.28)), Color("#C49456"), true)
		var base_w := roundf(s * 0.48)
		canvas.draw_rect(Rect2(roundf(cx - base_w * 0.5), ly + shade_h + roundf(s * 0.24), base_w, 6), ink, true)
		canvas.draw_rect(Rect2(roundf(cx - base_w * 0.5) + 2, ly + shade_h + roundf(s * 0.24) + 2, base_w - 4, 2), Color("#D8AA6C"), true)
		return

	if draw_kind in ["drink", "food"]:
		var cw := roundf(s * 0.56)
		var ch := roundf(s * 0.48)
		var bx := roundf(cx - cw * 0.5 - 2.0)
		var by := roundf(cy - ch * 0.5 + 3.0)
		canvas.draw_rect(Rect2(bx, by, cw, ch), ink, true)
		canvas.draw_rect(Rect2(bx + 2, by + 2, cw - 4, ch - 4), Color("#FFF8EC"), true)
		canvas.draw_rect(Rect2(bx + 3, by + 3, cw - 6, 4), Color("#B8D4B2"), true)
		canvas.draw_rect(Rect2(bx + cw, by + 4, 5, maxf(8.0, ch - 8.0)), ink, true)
		canvas.draw_rect(Rect2(bx + cw, by + 6, 3, maxf(4.0, ch - 12.0)), Color("#FFF8EC"), true)
		return

	if draw_kind in ["tool", "instrument", "seat_small"]:
		var bw := roundf(s * 0.58)
		var bh := roundf(s * 0.72)
		var bx := roundf(cx - bw * 0.5)
		var by := roundf(cy - bh * 0.5)
		canvas.draw_rect(Rect2(bx, by, bw, bh), ink, true)
		canvas.draw_rect(Rect2(bx + 2, by + 2, bw - 4, bh - 4), Color("#C99663"), true)
		canvas.draw_rect(Rect2(bx + 4, by + 4, bw - 8, roundf(bh * 0.38)), Color("#E8C496"), true)
		canvas.draw_rect(Rect2(bx + 4, by + bh - 8, bw - 8, 4), Color("#8B5F3A"), true)
		return

	if draw_kind in ["furniture", "furniture_large", "container", "decor"]:
		var bs := roundf(s * 0.72)
		var bx := roundf(cx - bs * 0.5)
		var by := roundf(cy - bs * 0.5)
		canvas.draw_rect(Rect2(bx, by, bs, bs), ink, true)
		canvas.draw_rect(Rect2(bx + 2, by + 2, bs - 4, bs - 4), Color("#D9BA8C"), true)
		canvas.draw_rect(Rect2(bx + 2, by + roundf(bs * 0.36), bs - 4, 2), ink, true)
		canvas.draw_rect(Rect2(roundf(cx - 5.0), by + roundf(bs * 0.28), 10, 7), Color("#F6DFB0"), true)
		return

	var ic_px := 24
	var ic_name := "leaf" if ("flower" in bid or "plant" in bid or kind == "seed") else "cube"
	var ic_tex := UI.get_icon(ic_name, ink, ic_px)
	if ic_tex != null:
		canvas.draw_texture(ic_tex, Vector2(roundf(cx - 12.0), roundf(cy - 12.0)))


func _draw_pocket_slot(r: Rect2, is_drop_target: bool, is_hover: bool) -> void:
	var x := roundf(r.position.x)
	var y := roundf(r.position.y)
	var w := roundf(r.size.x)
	var h := roundf(r.size.y)
	var rim := Color("#4B8662") if is_drop_target else (Color("#A69C88") if is_hover else Color("#CFC7B4"))
	var fill := Color("#D8EEDB") if is_drop_target else Color("#ECE6D6")
	var inner_sh := Color("#C3DFC8") if is_drop_target else Color("#DFD8C5")
	draw_rect(Rect2(x + 2, y, w - 4, h), rim, true)
	draw_rect(Rect2(x, y + 2, w, h - 4), rim, true)
	draw_rect(Rect2(x + 2, y + 2, w - 4, h - 4), fill, true)
	draw_rect(Rect2(x + 2, y + 2, w - 4, 2), inner_sh, true)


func _draw_item_card(it: Dictionary, r: Rect2, is_sel: bool, is_hov: bool, alpha_mult: float = 1.0) -> void:
	var pal := _palette_for_item(it)
	var fill_c: Color = pal["sel"] if is_sel else pal["fill"]
	var hi_c: Color = pal["hi"]
	var edge_c: Color = UI.COL_INK if (is_sel or is_hov) else pal["edge"]
	fill_c.a *= alpha_mult
	hi_c.a *= alpha_mult
	edge_c.a *= alpha_mult

	var x := roundf(r.position.x)
	var y := roundf(r.position.y)
	var w := roundf(r.size.x)
	var h := roundf(r.size.y)

	draw_rect(Rect2(x + 2, y, w - 4, h), edge_c, true)
	draw_rect(Rect2(x, y + 2, w, h - 4), edge_c, true)
	draw_rect(Rect2(x + 2, y + 2, w - 4, h - 4), fill_c, true)
	draw_rect(Rect2(x + 4, y + 2, w - 8, 2), hi_c, true)

	draw_item_pixel_art(self, it, Rect2(x + 6, y + 5, w - 12, h - 14))

	if String(it.get("kind", "")) == "book":
		var st: Dictionary = it.get("state", {})
		var prog := clampf(float(st.get("reading_progress", 0.0)), 0.0, 1.0)
		if prog > 0.001:
			var bw := w - 12.0
			draw_rect(Rect2(x + 6, y + h - 7, bw, 3), Color(0.76, 0.73, 0.65, 0.9 * alpha_mult), true)
			draw_rect(Rect2(x + 6, y + h - 7, maxf(3.0, bw * prog), 3), Color(0.38, 0.64, 0.46, alpha_mult), true)


func _draw() -> void:
	var dragging_id := String(drag_item.get("item_id", "")) if is_dragging else ""
	for si in range(CAPACITY):
		var r := _slot_rect(si)
		var is_target := is_dragging and si == drag_target_slot
		var is_hov := (not is_dragging) and si == hovered_slot
		_draw_pocket_slot(r, is_target, is_hov)

		if slot_items.has(si):
			var it: Dictionary = slot_items[si]
			var iid := String(it.get("item_id", ""))
			var inner := r.grow(-2.0)
			if iid == dragging_id:
				draw_rect(inner, Color(0.55, 0.50, 0.44, 0.20), true)
			else:
				_draw_item_card(it, inner, iid == selected_item_id, is_hov, 1.0)

	if is_dragging and not drag_item.is_empty():
		var gs := float(slot_px - 4)
		var ghost_r := Rect2(roundf(drag_pointer_local.x - gs * 0.5), roundf(drag_pointer_local.y - gs * 0.5), gs, gs)
		_draw_item_card(drag_item, ghost_r, true, true, 0.90)


class ItemArtPreview extends Control:
	var item_dict: Dictionary = {}

	func _init(min_sz: Vector2 = Vector2(48, 48)) -> void:
		custom_minimum_size = min_sz
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_item(it: Dictionary) -> void:
		item_dict = it.duplicate(true)
		queue_redraw()

	func _draw() -> void:
		if item_dict.is_empty():
			return
		var canvas_script := load("res://scripts/valley_backpack_grid_view.gd")
		if canvas_script != null:
			canvas_script.draw_item_pixel_art(self, item_dict, Rect2(Vector2.ZERO, size))
