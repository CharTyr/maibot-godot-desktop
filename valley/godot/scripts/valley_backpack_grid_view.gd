extends Control
## Mai Valley · 一格一物随身口袋网格（5×4 共 20 枚大格子，使用物品真实 3D 模型缩略图，支持拖拽换位、空位摆放与双击手持）
## 面向 preload 使用，不声明全局 class_name。

const UI = preload("res://scripts/valley_pocket_ui_theme.gd")
const ItemLedger = preload("res://scripts/valley_item_ledger.gd")

signal item_selected(item_id: String)
signal slot_drop_requested(item_id: String, source_kind: String, target_slot: int)
signal hand_drop_requested(item_id: String, source_kind: String)
signal world_drop_requested(item_id: String, source_kind: String, global_pos: Vector2)
signal world_drag_moved(global_pos: Vector2, is_dragging_now: bool)
signal quick_equip_requested(item_id: String)
signal drag_state_changed(is_dragging: bool, over_hand: bool)

const COLS: int = ItemLedger.BACKPACK_COLS
const ROWS: int = ItemLedger.BACKPACK_ROWS
const CAPACITY: int = ItemLedger.BACKPACK_CAPACITY

var slot_px: int = 70
var gap_px: int = 8
var thumb_baker: UgcThumbnailBaker = null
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


func _init(p_slot_px: int = 70, p_gap_px: int = 8) -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	clip_contents = false
	z_index = 8
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_slot_metrics(p_slot_px, p_gap_px)


func set_slot_metrics(p_slot_px: int, p_gap_px: int) -> void:
	var next_s: int = clampi(p_slot_px, 40, 84)
	var next_g: int = clampi(p_gap_px, 4, 12)
	if next_s == slot_px and next_g == gap_px and custom_minimum_size.x > 0.0:
		return
	slot_px = next_s
	gap_px = next_g
	var total_w := float(COLS * slot_px + (COLS - 1) * gap_px)
	var total_h := float(ROWS * slot_px + (ROWS - 1) * gap_px)
	custom_minimum_size = Vector2(total_w, total_h)
	size = custom_minimum_size
	queue_redraw()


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
		emit_signal("world_drag_moved", Vector2.ZERO, false)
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
					UI.play_sfx("press", self)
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
	if drag_target_slot < 0:
		emit_signal("world_drag_moved", get_global_mouse_position(), true)
	else:
		emit_signal("world_drag_moved", Vector2.ZERO, false)
	emit_signal("drag_state_changed", true, false)


func _finish_drag() -> void:
	var item_id := String(drag_item.get("item_id", ""))
	var src := drag_source
	var dst_slot := drag_target_slot
	var over_hand := drag_over_hand
	var release_global := get_global_mouse_position()
	cancel_drag()
	if item_id.is_empty():
		return
	if over_hand:
		emit_signal("hand_drop_requested", item_id, src)
	elif dst_slot >= 0:
		emit_signal("slot_drop_requested", item_id, src, dst_slot)
	else:
		emit_signal("world_drop_requested", item_id, src, release_global)


static func _build_item_tooltip(it: Dictionary) -> String:
	var title := String(it.get("title", "物品"))
	if String(it.get("kind", "")) == "book":
		var st: Dictionary = it.get("state", {})
		var pct := int(roundf(float(st.get("reading_progress", 0.0)) * 100.0))
		return "%s · 已读 %d%%" % [title, pct]
	return title


static func resolve_real_item_texture(baker: UgcThumbnailBaker, it: Dictionary) -> Texture2D:
	if baker == null or it.is_empty():
		return null
	if baker.has_method("get_icon_for_item"):
		var tex: Texture2D = baker.get_icon_for_item(it)
		if tex != null:
			return tex
	var bid := String(it.get("block_id", "")).strip_edges()
	var variant := String(it.get("variant", "default")).strip_edges()
	if bid.is_empty():
		return null
	return baker.get_item_icon_texture(bid, variant)


static func ensure_items_baked(baker: UgcThumbnailBaker, items: Array) -> void:
	if baker == null or items.is_empty():
		return
	var missing: Array[String] = []
	for raw_it in items:
		if not (raw_it is Dictionary) or (raw_it as Dictionary).is_empty():
			continue
		var it: Dictionary = raw_it as Dictionary
		var pair: PackedStringArray = UgcThumbnailBaker.resolve_gameplay_visual_pair(
			String(it.get("block_id", "")),
			String(it.get("variant", "default")),
			it
		)
		var bid: String = pair[0] if pair.size() >= 1 else ""
		var vname: String = pair[1] if pair.size() >= 2 else "default"
		if bid.is_empty():
			continue
		if baker.catalog != null and not baker.catalog.has_block(bid):
			continue
		var key: String = UgcThumbnailBaker.make_item_variant_key(bid, vname)
		if not baker.icon_textures.has(key) and not missing.has(key):
			missing.append(key)
	if not missing.is_empty():
		baker.queue_bake_items(missing)


static func draw_real_model_thumbnail(canvas: CanvasItem, baker: UgcThumbnailBaker, it: Dictionary, rect: Rect2, alpha_mult: float = 1.0) -> void:
	var tex := resolve_real_item_texture(baker, it)
	if tex == null:
		return
	var avail := minf(rect.size.x, rect.size.y)
	# 32x32 实机等轴模型缩略图优先 2x (64px) 或 1x (32px) 整数倍缩放，保持像素边缘绝对锐利
	var draw_dim := 64.0 if avail >= 64.0 else (48.0 if avail >= 48.0 else (32.0 if avail >= 32.0 else floorf(avail)))
	var px := roundf(rect.position.x + (rect.size.x - draw_dim) * 0.5)
	var py := roundf(rect.position.y + (rect.size.y - draw_dim) * 0.5)
	var tint := Color(1.0, 1.0, 1.0, alpha_mult)
	canvas.draw_texture_rect(tex, Rect2(px, py, draw_dim, draw_dim), false, tint)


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
	var fill_c: Color = Color("#D8EAD0") if is_sel else Color("#FAF6EB")
	var hi_c: Color = Color("#F5FAF2") if is_sel else Color("#FFFDF8")
	var edge_c: Color = UI.COL_INK if (is_sel or is_hov) else Color("#A59987")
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

	var ikind_s: String = String(it.get("kind", "")).to_lower()
	var st: Dictionary = it.get("state", {}) if it.get("state", null) is Dictionary else {}
	var is_dish_card: bool = ikind_s in ["food", "tea", "dish", "drink"] or int(st.get("servings_left", 0)) > 0
	var is_cont_card: bool = bool(it.get("is_container", false)) or bool(it.get("is_tray", false)) or bool(st.get("is_container", false)) or bool(st.get("is_tray", false)) or ikind_s in ["container", "tray"]
	var has_corner_badge: bool = (ikind_s == "seed") or is_dish_card or is_cont_card
	var art_rect: Rect2 = Rect2(x + 3, y + 1, w - 6, h - 13) if (has_corner_badge and w < 54.0) else Rect2(x + 1, y + 1, w - 2, h - 4)
	draw_real_model_thumbnail(self, thumb_baker, it, art_rect, alpha_mult)

	var pf: Font = UI.get_pixel_font()
	if ikind_s == "book":
		var prog := clampf(float(st.get("reading_progress", 0.0)), 0.0, 1.0)
		if prog > 0.001:
			var bw := w - 12.0
			draw_rect(Rect2(x + 6, y + h - 6, bw, 3), Color(0.76, 0.73, 0.65, 0.9 * alpha_mult), true)
			draw_rect(Rect2(x + 6, y + h - 6, maxf(3.0, bw * prog), 3), Color(0.38, 0.64, 0.46, alpha_mult), true)
	elif ikind_s == "seed":
		# Distinct crop-colored pip + 1-char crop tag so seed packets are instantly readable
		var sp_s: String = (
			String(st.get("plant_species_id", "")) + " "
			+ String(st.get("species_id", "")) + " "
			+ String(it.get("definition_id", "")) + " "
			+ String(it.get("variant", "")) + " "
			+ String(it.get("title", ""))
		).to_lower()
		var pip_c: Color = Color("#D98245")
		var seed_tag: String = "种"
		if "carrot" in sp_s or "萝卜" in sp_s:
			pip_c = Color("#D97A3E")
			seed_tag = "萝"
		elif "strawberry" in sp_s or "草莓" in sp_s:
			pip_c = Color("#CF545B")
			seed_tag = "莓"
		elif "tomato" in sp_s or "番茄" in sp_s:
			pip_c = Color("#E0664D")
			seed_tag = "茄"
		elif "daisy" in sp_s or "雏菊" in sp_s:
			pip_c = Color("#E8C85B")
			seed_tag = "菊"
		elif "mint" in sp_s or "薄荷" in sp_s:
			pip_c = Color("#5CA88E")
			seed_tag = "荷"
		elif "tulip" in sp_s or "郁金香" in sp_s:
			pip_c = Color("#E27A6E")
			seed_tag = "郁"
		pip_c.a *= alpha_mult
		draw_rect(Rect2(x + 4, y + 4, 6, 6), pip_c, true)
		if pf != null and w >= 40.0:
			draw_rect(Rect2(x + w - 16, y + h - 15, 13, 12), Color(fill_c.r, fill_c.g, fill_c.b, 0.92 * alpha_mult), true)
			draw_string(pf, Vector2(x + w - 15, y + h - 5), seed_tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(UI.COL_INK.r, UI.COL_INK.g, UI.COL_INK.b, alpha_mult))
	elif is_dish_card:
		var serv_l: int = int(st.get("servings_left", st.get("servings_remaining", 0)))
		var temp_c: float = float(st.get("temp_c", 22.0))
		var t_dot_c: Color = Color("#EE895C", alpha_mult) if temp_c >= 45.0 else Color("#8EC7D2", alpha_mult)
		draw_rect(Rect2(x + w - 10, y + 5, 5, 5), t_dot_c, true)
		if serv_l > 0 and pf != null and w >= 40.0:
			draw_rect(Rect2(x + w - 20, y + h - 15, 17, 12), Color(fill_c.r, fill_c.g, fill_c.b, 0.92 * alpha_mult), true)
			draw_string(pf, Vector2(x + w - 19, y + h - 5), "×%d" % serv_l, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(UI.COL_INK.r, UI.COL_INK.g, UI.COL_INK.b, alpha_mult))
	elif is_cont_card:
		var fill_n: int = int(it.get("_ui_fill_count", 0))
		var cap_n: int = maxi(1, int(it.get("container_capacity", st.get("container_capacity", it.get("tray_capacity", st.get("tray_capacity", 6))))))
		var badge_c: Color = Color("#4E7859", alpha_mult) if fill_n > 0 else Color(UI.COL_LIGHT_DIM.r, UI.COL_LIGHT_DIM.g, UI.COL_LIGHT_DIM.b, alpha_mult)
		if pf != null and w >= 40.0:
			var b_str: String = "%d/%d" % [fill_n, cap_n]
			var b_w: float = pf.get_string_size(b_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
			draw_rect(Rect2(x + 4, y + h - 15, b_w + 3, 12), Color(fill_c.r, fill_c.g, fill_c.b, 0.92 * alpha_mult), true)
			draw_string(pf, Vector2(x + 5, y + h - 5), b_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, badge_c)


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
	var thumb_baker: UgcThumbnailBaker = null

	func _init(min_sz: Vector2 = Vector2(48, 48)) -> void:
		custom_minimum_size = min_sz
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_item(it: Dictionary, baker: UgcThumbnailBaker = null) -> void:
		item_dict = it.duplicate(true)
		if baker != null:
			thumb_baker = baker
		queue_redraw()

	func _draw() -> void:
		if item_dict.is_empty() or thumb_baker == null:
			return
		var canvas_script := load("res://scripts/valley_backpack_grid_view.gd")
		if canvas_script != null:
			canvas_script.draw_real_model_thumbnail(self, thumb_baker, item_dict, Rect2(Vector2.ZERO, size), 1.0)
