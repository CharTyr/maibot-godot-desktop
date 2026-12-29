extends Control
class_name IsleMailboxModal
## MaiValley Rounded Millennium Editorial Mailbox & 「每日晨报」 Morning Almanac Modal.
## - Tab 0 (`收件箱`, default): Warm parchment stationery reader w/ coral wax seal, mouse-wheel
##   long-letter scrolling, icon-led letter list, pagination bar, and `"一键全收"` batch claim
##   when >= 2 unclaimed attachments exist.
## - Tab 1 (`每日晨报`): Today's date & season emblem, today & tomorrow deterministic weather
##   forecast via IsleWeather, active island visitor / festival spotlight, and today's featured
##   shop item with real thumbnail, separated by Stage 8's dashed newspaper tear rule.
## - Strictly zero-overflow at 1320x828, 800x500, and 540x360.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const MBtn = preload("res://scripts/isle/ui/isle_millennium_button.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleMailboxScript = preload("res://scripts/isle/meta/isle_mailbox.gd")
const IsleClockScript = preload("res://scripts/isle/world/isle_clock.gd")
const IsleWeatherScript = preload("res://scripts/isle/world/isle_weather.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleScrollbarDragScript = preload("res://scripts/isle/ui/isle_scrollbar_drag.gd")

signal mark_read_requested(mail_id: String)
signal claim_attachment_requested(mail_id: String)
signal claim_all_requested()
signal closed()

const TABS: Array[Dictionary] = [
	{"id": "inbox", "label": "收件箱", "icon": "mail"},
	{"id": "almanac", "label": "每日晨报", "icon": "newspaper"},
]

const WEEKDAY_ZH: Array[String] = ["日", "一", "二", "三", "四", "五", "六"]

var db: IsleContentDBScript
var mailbox: IsleMailboxScript
var thumb_baker: Variant = null

# Optional Morning Almanac context (graceful fallback when unset)
var clock: Variant = null
var shop: Variant = null
var visitors: Variant = null
var seasonal_events: Variant = null
var onboarding: Variant = null
var world_seed: int = 20260501

class BulletinNotesList extends Control:
	## Custom Millennium LCD bulletin note list (zero raw Godot ItemList, zero OS native tooltip,
	## full multi-line wrapped note legibility with IsleScrollbarDrag).
	signal item_selected(index: int)
	signal empty_clicked(at_position: Vector2, mouse_button_index: int)

	var item_count: int = 0
	var _items: Array[Dictionary] = []
	var _selected_idx: int = -1
	var _scroll_y: float = 0.0
	var _max_scroll: float = 0.0
	var _row_boxes: Array[Rect2] = []
	var _scrollbar: IsleScrollbarDragScript = IsleScrollbarDragScript.new()
	var _kstate: M.KeycapState = M.KeycapState.new()

	func _init() -> void:
		clip_contents = true
		mouse_filter = Control.MOUSE_FILTER_STOP
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		resized.connect(func() -> void:
			_rebuild_metrics()
			queue_redraw()
		)

	func clear() -> void:
		_items.clear()
		item_count = 0
		_selected_idx = -1
		_scroll_y = 0.0
		_max_scroll = 0.0
		_row_boxes.clear()
		_scrollbar.reset()
		_kstate.reset(self)
		queue_redraw()

	func add_item(p_text: String) -> int:
		var idx := _items.size()
		_items.append({"text": p_text, "meta": null, "lines": PackedStringArray()})
		item_count = _items.size()
		_rebuild_metrics()
		queue_redraw()
		return idx

	func set_item_metadata(idx: int, meta: Variant) -> void:
		if idx >= 0 and idx < _items.size():
			_items[idx]["meta"] = meta

	func get_item_metadata(idx: int) -> Variant:
		if idx >= 0 and idx < _items.size():
			return _items[idx].get("meta", null)
		return null

	func select(idx: int) -> void:
		if idx >= 0 and idx < _items.size():
			_selected_idx = idx
		else:
			_selected_idx = -1
		queue_redraw()

	func deselect_all() -> void:
		if _selected_idx != -1:
			_selected_idx = -1
			queue_redraw()

	func get_selected_items() -> PackedInt32Array:
		var out := PackedInt32Array()
		if _selected_idx >= 0 and _selected_idx < _items.size():
			out.append(_selected_idx)
		return out

	func _rebuild_metrics() -> void:
		_row_boxes.clear()
		if _items.is_empty() or size.x < 24.0 or size.y < 24.0:
			_max_scroll = 0.0
			_scroll_y = 0.0
			_scrollbar.clear_geometry()
			return
		var pad := 6.0
		var inner_w := maxf(48.0, size.x - pad * 2.0 - 8.0)
		var text_w := maxf(36.0, inner_w - 30.0)
		var cy := pad
		for i in range(_items.size()):
			var lines := M.wrap_text_px(String(_items[i].get("text", "")), text_w, 12)
			if lines.is_empty():
				lines = PackedStringArray([""])
			_items[i]["lines"] = lines
			var rh := maxf(28.0, float(lines.size()) * 15.0 + 10.0)
			_row_boxes.append(Rect2(pad, cy, inner_w, rh))
			cy += rh + 4.0
		var content_h := maxf(0.0, cy - 4.0 + pad)
		_max_scroll = maxf(0.0, content_h - size.y)
		_scroll_y = clampf(_scroll_y, 0.0, _max_scroll)
		if _max_scroll > 0.5:
			var track_r := Rect2(roundf(size.x - 7.0), 4.0, 4.0, maxf(8.0, size.y - 8.0))
			_scrollbar.configure(track_r, content_h, size.y, _scroll_y, _max_scroll, 18.0, 6.0)
		else:
			_scrollbar.clear_geometry()

	func _gui_input(event: InputEvent) -> void:
		if _max_scroll > 0.5:
			var sres := _scrollbar.handle_event(event, Vector2.ZERO, _scroll_y, _max_scroll)
			if bool(sres.get("changed", false)):
				_scroll_y = clampf(float(sres["scroll"]), 0.0, _max_scroll)
			if bool(sres.get("changed", false)) or bool(sres.get("redraw", false)):
				queue_redraw()
			if bool(sres.get("consumed", false)):
				IsleScrollbarDragScript.apply_cursor(self, [_scrollbar])
				accept_event()
				return
		var hits: Dictionary = {}
		for i in range(_row_boxes.size()):
			var vr := Rect2(_row_boxes[i].position - Vector2(0.0, _scroll_y), _row_boxes[i].size)
			if vr.end.y >= 0.0 and vr.position.y <= size.y:
				hits["n_%d" % i] = vr
		_kstate.update(self, event, hits)
		IsleScrollbarDragScript.apply_cursor(self, [_scrollbar])
		if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_WHEEL_UP and _max_scroll > 0.0:
				_scroll_y = maxf(0.0, _scroll_y - 28.0)
				_rebuild_metrics()
				queue_redraw()
				accept_event()
				return
			if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and _max_scroll > 0.0:
				_scroll_y = minf(_max_scroll, _scroll_y + 28.0)
				_rebuild_metrics()
				queue_redraw()
				accept_event()
				return
			if mb.button_index == MOUSE_BUTTON_LEFT:
				for i in range(_row_boxes.size()):
					var vr := Rect2(_row_boxes[i].position - Vector2(0.0, _scroll_y), _row_boxes[i].size)
					if vr.has_point(mb.position):
						_selected_idx = i
						ValleyPocketUiTheme.play_sfx("select", self)
						item_selected.emit(i)
						queue_redraw()
						accept_event()
						return
				deselect_all()
				empty_clicked.emit(mb.position, mb.button_index)
				accept_event()

	func _draw() -> void:
		M.draw_lcd_screen(self, Rect2(Vector2.ZERO, size), false, true)
		if _items.is_empty():
			return
		if _row_boxes.size() != _items.size():
			_rebuild_metrics()
		var f := M.get_body_font()
		for i in range(_row_boxes.size()):
			var vr := Rect2(_row_boxes[i].position.x, roundf(_row_boxes[i].position.y - _scroll_y), _row_boxes[i].size.x, _row_boxes[i].size.y)
			if vr.end.y < 2.0 or vr.position.y > size.y - 2.0:
				continue
			var is_sel := (i == _selected_idx)
			var rk := "n_%d" % i
			var face := M.draw_keycap(self, vr, "mint" if is_sel else "normal", _kstate.is_pressed(rk), _kstate.is_hovered(rk))
			var pin_ic := M.get_duotone_icon("pin", 12, false)
			if pin_ic != null:
				draw_texture(pin_ic, Vector2(face.position.x + 6.0, roundf(face.position.y + 5.0)))
			var lines: PackedStringArray = _items[i].get("lines", PackedStringArray()) as PackedStringArray
			var ty0 := roundf(face.position.y + maxf(2.0, (face.size.y - float(lines.size()) * 15.0) * 0.5))
			var ink := M.COL_ON_INK if is_sel else M.COL_INK_DEEP
			for li in range(lines.size()):
				M.draw_text(self, f, Vector2(face.position.x + 22.0, M.text_baseline_y(ty0 + float(li) * 15.0, 15.0, 12)), lines[li], HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, ink)
		if _max_scroll > 0.5:
			_scrollbar.draw(self, Color("#E3D9C3"), M.COL_HOT, Color("#D96C42"), M.COL_HOT_SIDE)


var is_open: bool = false
var _visit: Variant
var _board := VBoxContainer.new()
var _notes := BulletinNotesList.new()
var _board_empty: Control = null
var _text := LineEdit.new()
var _post_btn: MBtn = null
var _delete_btn: MBtn = null
var _note_can_delete: Array[bool] = []
var _active_tab: int = 0 # 0 = inbox (default for M3 compatibility), 1 = almanac
var _selected_id: String = ""
var _page: int = 0
var _body_scroll_line: int = 0
var _body_max_scroll: int = 0
var _body_scroll_f: float = 0.0
var _body_scrollbar: IsleScrollbarDragScript = IsleScrollbarDragScript.new()
var _is_compact: bool = false
var _tier: int = M.TIER_DESKTOP
var _tab_anim_elapsed: float = 1.0
var _kstate: M.KeycapState = M.KeycapState.new()

var _panel_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
var _tab_rects: Array[Rect2] = []
var _left_rect: Rect2 = Rect2()
var _right_rect: Rect2 = Rect2()
var _row_rects: Array[Dictionary] = []
var _pag_rects: Dictionary = {}
var _claim_rect: Rect2 = Rect2()
var _claim_all_rect: Rect2 = Rect2()
var _goto_inbox_rect: Rect2 = Rect2()
var _can_click_claim: bool = false
var _can_click_claim_all: bool = false
var _total_pages: int = 1
var _wrapped_cache_key: String = ""
var _wrapped_cache_lines: PackedStringArray = PackedStringArray()
var _almanac_cache_key: String = ""
var _almanac_cache: Dictionary = {}


func _ready() -> void:
	add_child(_board)
	_board.hide()
	_notes.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_notes.item_selected.connect(func(_idx: int) -> void: _sync_board_buttons())
	_notes.empty_clicked.connect(func(_at: Vector2, _btn: int) -> void:
		_notes.deselect_all()
		_sync_board_buttons()
	)
	_notes.resized.connect(func() -> void:
		if _board_empty != null and _board_empty.visible:
			_board_empty.queue_redraw()
	)
	_board_empty = Control.new()
	_board_empty.name = "BulletinEmptyState"
	_board_empty.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_board_empty.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_board_empty.set_anchors_preset(Control.PRESET_FULL_RECT)
	_board_empty.draw.connect(_draw_board_empty)
	_notes.add_child(_board_empty)
	_board.add_child(_notes)
	var row := HBoxContainer.new()
	_board.add_child(row)
	_text.placeholder_text = "留一句话 · 最多 120 字"
	M.style_compact_input(_text)
	_text.max_length = 120
	_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_text.text_changed.connect(func(_s: String) -> void: _sync_board_buttons())
	_text.text_submitted.connect(func(_s: String) -> void:
		if _post_btn != null and not _post_btn.disabled:
			_change_note(true)
	)
	row.add_child(_text)
	for label in ["贴留言", "删除所选"]:
		var is_post: bool = (label == "贴留言")
		var btn := MBtn.new("", "", "mint" if is_post else "normal", Vector2(78, 28), false, label)
		btn.disabled = true
		btn.pressed.connect(_change_note.bind(is_post))
		row.add_child(btn)
		if is_post:
			_post_btn = btn
		else:
			_delete_btn = btn
	_sync_board_buttons()
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_process(false)
	resized.connect(_on_resized)


func _on_resized() -> void:
	if is_open:
		_compute_layout()
		queue_redraw()


func setup(p_db: IsleContentDBScript, p_mailbox: IsleMailboxScript, p_baker: Variant = null) -> void:
	db = p_db
	mailbox = p_mailbox
	thumb_baker = p_baker


func set_almanac_context(ctx: Dictionary) -> void:
	if ctx.has("clock"):
		clock = ctx["clock"]
	if ctx.has("shop"):
		shop = ctx["shop"]
	if ctx.has("visitors"):
		visitors = ctx["visitors"]
	if ctx.has("seasonal_events"):
		seasonal_events = ctx["seasonal_events"]
	if ctx.has("onboarding"):
		onboarding = ctx["onboarding"]
	if ctx.has("world_seed"):
		world_seed = int(ctx["world_seed"])
	if ctx.has("thumb_baker") and ctx["thumb_baker"] != null:
		thumb_baker = ctx["thumb_baker"]
	_almanac_cache_key = ""
	if is_open:
		queue_redraw()


func open_almanac() -> void:
	open_modal(1)


func open_bulletin(visit) -> void:
	open_modal(2,visit)


func _draw_board_empty() -> void:
	if _board_empty == null or not _board_empty.visible:
		return
	M.draw_empty_state(
		_board_empty,
		Rect2(Vector2.ZERO, _board_empty.size),
		"newspaper",
		"还没有留言",
		""
	)


func _can_delete_note(note: Dictionary) -> bool:
	if _visit == null:
		return false
	var mode := String(_visit.mode)
	if mode.is_empty() or mode == "HOST_HOME":
		return true
	var my_fp := ""
	if _visit.k != null and _visit.k.get("harbor_identity") != null:
		my_fp = String(_visit.k.harbor_identity.fp_id)
	var host_fp := String(_visit.host_fp)
	var author_fp := String(note.get("author_fp", ""))
	return (not my_fp.is_empty()) and (my_fp == host_fp or my_fp == author_fp)


func _sync_board_buttons() -> void:
	if _board_empty != null:
		_board_empty.visible = (_notes.item_count == 0)
		if _board_empty.visible:
			_board_empty.queue_redraw()
	if _post_btn != null:
		var can_post := _visit != null and _active_tab == 2 and not IsleMailboxScript.clean_note(_text.text).is_empty()
		_post_btn.disabled = not can_post
		_post_btn.queue_redraw()
	if _delete_btn != null:
		var can_del := false
		if _visit != null and _active_tab == 2:
			var sel := _notes.get_selected_items()
			if not sel.is_empty():
				var idx := int(sel[0])
				if idx >= 0 and idx < _note_can_delete.size():
					can_del = _note_can_delete[idx]
		_delete_btn.disabled = not can_del
		_delete_btn.queue_redraw()


func _change_note(post: bool) -> void:
	if _visit == null or _active_tab != 2:
		return
	if post:
		var cleaned := IsleMailboxScript.clean_note(_text.text)
		if cleaned.is_empty():
			_sync_board_buttons()
			return
		var res_p: Dictionary = _visit.ops.edit_note("bulletin_post", {"text": cleaned})
		if res_p.ok:
			_text.clear()
			refresh_notes()
		else:
			_visit.toast("请检查留言内容、署名和公告栏距离")
			_sync_board_buttons()
		return
	var selected := _notes.get_selected_items()
	if selected.is_empty():
		_sync_board_buttons()
		return
	var sel_idx := int(selected[0])
	if sel_idx < 0 or sel_idx >= _note_can_delete.size() or not _note_can_delete[sel_idx]:
		_sync_board_buttons()
		return
	var res: Dictionary = _visit.ops.edit_note("bulletin_delete", {"note_id": _notes.get_item_metadata(sel_idx)})
	if res.ok:
		_text.clear()
		refresh_notes()
	else:
		_visit.toast("请检查留言内容、署名和公告栏距离")
		_sync_board_buttons()


func refresh_notes() -> void:
	_notes.clear()
	_note_can_delete.clear()
	if _visit == null:
		_sync_board_buttons()
		return
	var notes: Array = _visit.visible_notes()
	notes.reverse()
	for n in notes:
		var line := "%s · %s / %s　%s" % [n.game_date_label,n.author_home,n.author_name,n.text]
		var idx := _notes.add_item(line)
		_notes.set_item_metadata(idx,n.note_id)
		_note_can_delete.append(_can_delete_note(n))
	_sync_board_buttons()


func open_modal(initial_tab: int = 0, visit = null) -> void:
	_visit = visit
	_text.clear()
	_active_tab = 2 if visit != null else clampi(initial_tab, 0, 1)
	_board.visible = _active_tab == 2
	refresh_notes()
	is_open = true
	visible = true
	_page = 0
	_body_scroll_line = 0
	_body_scroll_f = 0.0
	_body_scrollbar.reset()
	_tab_anim_elapsed = IsleMotionScript.TAB_SWITCH_DUR_S
	_wrapped_cache_key = ""
	_almanac_cache_key = ""
	_kstate.reset(self)
	if _visit == null and mailbox != null and not mailbox.letters.is_empty():
		_selected_id = String(mailbox.letters[0]["id"])
		if _active_tab == 0 and not bool(mailbox.letters[0].get("read", false)):
			mark_read_requested.emit(_selected_id)
	else:
		_selected_id = ""
	_compute_layout()
	set_process(false)
	IsleMotionScript.animate_modal_open(self)
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	set_process(false)
	_row_rects.clear()
	_pag_rects.clear()
	_claim_rect = Rect2()
	_claim_all_rect = Rect2()
	_goto_inbox_rect = Rect2()
	_can_click_claim = false
	_can_click_claim_all = false
	_wrapped_cache_key = ""
	_almanac_cache_key = ""
	_body_scroll_f = 0.0
	_body_scrollbar.reset()
	_kstate.reset(self)
	IsleMotionScript.animate_modal_close(self, func() -> void:
		closed.emit()
	)


func get_panel_rect() -> Rect2:
	_compute_layout()
	return _panel_rect


func _process(delta: float) -> void:
	if not is_open:
		set_process(false)
		return
	if _tab_anim_elapsed < IsleMotionScript.TAB_SWITCH_DUR_S:
		_tab_anim_elapsed += delta
		queue_redraw()
	else:
		set_process(false)


func _switch_tab(tab_idx: int) -> void:
	var next_t := (2 if tab_idx == 0 else 1) if _visit != null else clampi(tab_idx, 0, 1)
	if next_t == _active_tab:
		return
	_active_tab = next_t
	_board.visible = _active_tab == 2
	refresh_notes()
	var anim_tabs := DisplayServer.get_name() != "headless" and not IsleMotionScript.is_reduced_motion()
	_tab_anim_elapsed = 0.0 if anim_tabs else IsleMotionScript.TAB_SWITCH_DUR_S
	_body_scroll_f = float(_body_scroll_line)
	_body_scrollbar.reset()
	_row_rects.clear()
	_pag_rects.clear()
	_goto_inbox_rect = Rect2()
	_can_click_claim = false
	_can_click_claim_all = false
	_almanac_cache_key = ""
	_kstate.reset(self)
	if _active_tab == 0 and mailbox != null and not _selected_id.is_empty():
		for l in mailbox.letters:
			if String(l.get("id", "")) == _selected_id and not bool(l.get("read", false)):
				mark_read_requested.emit(_selected_id)
				break
	if anim_tabs:
		set_process(true)
	ValleyPocketUiTheme.play_sfx("tab", self)
	_compute_layout()
	queue_redraw()


static func _calc_pag_rects(r: Rect2, total_pages: int, compact: bool) -> Dictionary:
	if total_pages <= 1:
		return {"prev_rect": Rect2(), "mid_rect": Rect2(), "next_rect": Rect2()}
	var btn_w := 22.0 if compact else 28.0
	var mid_w := 48.0 if compact else 58.0
	var total_w := btn_w * 2.0 + mid_w + 8.0
	var x0 := roundf(r.position.x + (r.size.x - total_w) * 0.5)
	var y0 := roundf(r.position.y)
	var h := roundf(r.size.y)
	return {
		"prev_rect": Rect2(x0, y0, btn_w, h),
		"mid_rect": Rect2(x0 + btn_w + 4.0, y0, mid_w, h),
		"next_rect": Rect2(x0 + btn_w + 4.0 + mid_w + 4.0, y0, btn_w, h),
	}


func _find_selected_letter() -> Dictionary:
	if mailbox == null or _selected_id.is_empty():
		return {}
	for l_all in mailbox.letters:
		if String(l_all.get("id", "")) == _selected_id:
			return l_all as Dictionary
	return {}


func _get_wrapped_body(mail_id: String, body_txt: String, wrap_w: float) -> PackedStringArray:
	var key := "%s|%d|%d" % [mail_id, int(roundf(wrap_w)), body_txt.hash()]
	if key != _wrapped_cache_key:
		_wrapped_cache_key = key
		_wrapped_cache_lines = M.wrap_text_px(body_txt, wrap_w, 12)
	return _wrapped_cache_lines


func _get_almanac_snapshot() -> Dictionary:
	var cur_dk := 0
	var hw_dk := 0
	var hemi := "north"
	var season_id := "spring"
	var dt := {"year": 2026, "month": 6, "day": 15, "weekday": 1}
	if clock != null:
		cur_dk = int(clock.call("get_current_day_key")) if clock.has_method("get_current_day_key") else 0
		hw_dk = int(clock.get("high_water_day_key")) if clock.get("high_water_day_key") != null else cur_dk
		hemi = String(clock.get("hemisphere")) if clock.get("hemisphere") != null else "north"
		season_id = String(clock.call("get_season_id")) if clock.has_method("get_season_id") else "spring"
		if clock.has_method("get_datetime"):
			dt = clock.call("get_datetime") as Dictionary
		if cur_dk > 0:
			var gdt := IsleClockScript.get_game_day_datetime(cur_dk)
			dt["month"] = int(gdt.get("month", dt.get("month", 6)))
			dt["day"] = int(gdt.get("day", dt.get("day", 15)))
			dt["weekday"] = IsleClockScript.get_game_day_weekday(cur_dk)
	var iname := String(onboarding.get("island_name")) if (onboarding != null and onboarding.get("island_name") != null and not String(onboarding.get("island_name")).is_empty()) else "MaiValley"
	var key := "%d|%d|%s|%s|%d|%s" % [cur_dk, hw_dk, hemi, season_id, world_seed, iname]
	if key == _almanac_cache_key and not _almanac_cache.is_empty():
		return _almanac_cache
	var w_today := IsleWeatherScript.day(world_seed, cur_dk, hemi)
	var w_tomorrow := IsleWeatherScript.day(world_seed, cur_dk + 1, hemi)
	var tomorrow_season := _season_id_for_day_key(cur_dk + 1, hemi, season_id)
	var ev_name := ""
	if seasonal_events != null and clock != null and seasonal_events.has_method("build_public_observation"):
		var ev_obs: Dictionary = seasonal_events.call("build_public_observation", clock, db) as Dictionary
		if bool(ev_obs.get("active", false)):
			ev_name = String(ev_obs.get("name", ""))
	var feat_id := ""
	var feat_price := 0
	var hot_id := ""
	if shop != null:
		var dl_arr: Variant = shop.get("daily_limited")
		if dl_arr is Array and not (dl_arr as Array).is_empty():
			var d0 := (dl_arr as Array)[0] as Dictionary
			feat_id = String(d0.get("id", ""))
			feat_price = int(d0.get("price", 0))
		hot_id = String(shop.get("hot_item_id")) if shop.get("hot_item_id") != null else ""
	if feat_id.is_empty():
		feat_id = hot_id if not hot_id.is_empty() else "camp_lantern"
	if feat_price <= 0 and db != null:
		feat_price = int(db.get_item(feat_id).get("buy_price", 0))
	_almanac_cache_key = key
	_almanac_cache = {
		"dt": dt,
		"iname": iname,
		"season_id": season_id,
		"w_today": w_today,
		"wt_meta": _weather_meta(w_today, season_id),
		"wtm_meta": _weather_meta(w_tomorrow, tomorrow_season),
		"sea_meta": _season_meta(season_id),
		"ev_name": ev_name,
		"feat_id": feat_id,
		"feat_price": feat_price,
		"hot_id": hot_id,
	}
	return _almanac_cache


func _collect_hit_rects() -> Dictionary:
	var hits: Dictionary = {"close": _close_rect}
	for ti in range(_tab_rects.size()):
		hits["tab_%d" % ti] = _tab_rects[ti]
	if _active_tab == 0:
		for i in range(_row_rects.size()):
			hits["row_%d" % i] = _row_rects[i]["rect"] as Rect2
		var pr: Rect2 = _pag_rects.get("prev_rect", Rect2()) as Rect2
		var nr: Rect2 = _pag_rects.get("next_rect", Rect2()) as Rect2
		if pr.has_area():
			hits["pag_prev"] = pr
		if nr.has_area():
			hits["pag_next"] = nr
		if _can_click_claim and _claim_rect.has_area():
			hits["claim"] = _claim_rect
		if _can_click_claim_all and _claim_all_rect.has_area():
			hits["claim_all"] = _claim_all_rect
	else:
		if _goto_inbox_rect.has_area():
			hits["goto_inbox"] = _goto_inbox_rect
	return hits


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_tier = M.ui_tier(vs)
	_is_compact = (_tier != M.TIER_DESKTOP)
	var is_tiny := (_tier == M.TIER_TINY)
	var pw: float = minf(vs.x - 16.0, 520.0 if is_tiny else (616.0 if _tier == M.TIER_WIDE_SHORT else (636.0 if vs.x < 820.0 else 772.0)))
	var ph: float = minf(vs.y - 16.0, 344.0 if is_tiny else (344.0 if _tier == M.TIER_WIDE_SHORT else (396.0 if vs.y < 500.0 else 476.0)))
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)

	var pad := 10.0 if _tier != M.TIER_DESKTOP else (12.0 if vs.x < 820.0 else 16.0)
	var hdr_y := py + pad
	var hdr_h := 24.0 if _tier != M.TIER_DESKTOP else 26.0
	var close_w := 26.0 if is_tiny else 28.0
	_close_rect = Rect2(px + pw - pad - close_w, hdr_y, close_w, hdr_h)

	# 2-Tab Header aligned on one exact centerline with rainbow emblem, status pills & close keycap
	_tab_rects.clear()
	var tx := px + pad + 28.0
	var tab_ws := [82.0, 96.0] if is_tiny else [86.0, 102.0]
	for ti in range(TABS.size()):
		var tw: float = float(tab_ws[ti])
		_tab_rects.append(Rect2(tx, hdr_y, tw, hdr_h))
		tx += tw + 6.0

	var body_y := hdr_y + hdr_h + 8.0
	var body_h := py + ph - pad - body_y
	var left_w := 188.0 if is_tiny else (224.0 if _tier == M.TIER_WIDE_SHORT else (234.0 if vs.x < 820.0 else 296.0))
	var split_gap := 8.0 if is_tiny else 10.0
	_left_rect = Rect2(px + pad, body_y, left_w, body_h)
	var right_x := px + pad + left_w + split_gap
	var right_w := px + pw - pad - right_x
	_right_rect = Rect2(right_x, body_y, right_w, body_h)

	if _active_tab == 2:
		_board.position = Vector2(px+pad,body_y)
		_board.size = Vector2(pw-pad*2,body_h)
		return
	var sheet_pad := 6.0 if _tier != M.TIER_DESKTOP else 8.0
	var rpad := 10.0 if is_tiny else 12.0
	var footer_h := 40.0 if _tier != M.TIER_DESKTOP else 44.0
	var cl_w := 68.0 if _tier != M.TIER_DESKTOP else 78.0
	var cl_h := 24.0 if _tier != M.TIER_DESKTOP else 26.0
	var sheet_end_x := right_x + right_w - sheet_pad
	var sheet_end_y := body_y + body_h - sheet_pad
	var btn_y := roundf(sheet_end_y - footer_h + (footer_h - cl_h) * 0.5)
	_claim_rect = Rect2(sheet_end_x - rpad - cl_w, btn_y, cl_w, cl_h)
	var all_w := 66.0 if _tier != M.TIER_DESKTOP else 76.0
	var sel_l := _find_selected_letter() if _active_tab == 0 else {}
	var sel_att := sel_l.get("attachment", {}) as Dictionary
	var can_cl := _active_tab == 0 and (not sel_att.is_empty()) and (not bool(sel_l.get("claimed", true)))
	var uncl_n := mailbox.unclaimed_count() if mailbox != null else 0
	_can_click_claim = can_cl
	_can_click_claim_all = (_active_tab == 0 and not sel_l.is_empty() and uncl_n >= 2)
	if can_cl:
		_claim_all_rect = Rect2(_claim_rect.position.x - all_w - 5.0, btn_y, all_w, cl_h)
	else:
		_claim_all_rect = Rect2(sheet_end_x - rpad - all_w, btn_y, all_w, cl_h)

	if _active_tab == 1:
		var area_r := Rect2(px + pad, body_y, pw - pad * 2.0, body_h)
		var sp := 6.0 if _is_compact else 10.0
		var sheet := Rect2(area_r.position.x + sp, area_r.position.y + sp, area_r.size.x - sp * 2.0, area_r.size.y - sp * 2.0)
		var in_pad := 10.0 if _is_compact else 16.0
		var ix := sheet.position.x + in_pad
		var iy := sheet.position.y + (8.0 if _is_compact else 12.0)
		var iw := sheet.size.x - in_pad * 2.0
		var mast_h := 24.0 if _tier != M.TIER_DESKTOP else 26.0
		var rule_y := iy + mast_h + (10.0 if _is_compact else 11.0)
		var col_y := rule_y + 3.0 + (11.0 if _is_compact else 13.0)
		var col_h := sheet.end.y - (8.0 if _is_compact else 12.0) - col_y
		var col_gap := 8.0 if _is_compact else 14.0
		var card_gap := 8.0 if _is_compact else 12.0
		var alm_left_w := roundf((iw - col_gap) * 0.54)
		var alm_right_x := ix + alm_left_w + col_gap
		var alm_right_w := iw - alm_left_w - col_gap
		var foot_strip_h := 36.0 if _tier != M.TIER_DESKTOP else 40.0
		var c3_h := col_h - foot_strip_h - card_gap
		var c4_y := col_y + c3_h + card_gap
		var c4_r := Rect2(alm_right_x, c4_y, alm_right_w, col_y + col_h - c4_y)
		var c4_pad_x := 8.0 if _is_compact else 12.0
		var go_w := 80.0 if _is_compact else 86.0
		var go_h := 24.0 if _is_compact else 28.0
		_goto_inbox_rect = Rect2(c4_r.end.x - c4_pad_x - go_w, roundf(c4_r.position.y + (c4_r.size.y - go_h) * 0.5), go_w, go_h)
	else:
		_goto_inbox_rect = Rect2()

	_row_rects.clear()
	_pag_rects.clear()
	_total_pages = 1
	if _active_tab == 0 and mailbox != null:
		var rh := 40.0 if _tier != M.TIER_DESKTOP else 44.0
		var pag_h := 20.0 if _tier != M.TIER_DESKTOP else 22.0
		var pag_reserve := pag_h + 6.0
		var max_r := maxi(1, int(floor((body_h - 14.0 - pag_reserve) / (rh + 4.0))))
		_total_pages = maxi(1, int(ceil(float(mailbox.letters.size()) / float(max_r))))
		_page = clampi(_page, 0, _total_pages - 1)
		var s0 := _page * max_r
		for k in range(mini(max_r, mailbox.letters.size() - s0)):
			var l := mailbox.letters[s0 + k]
			_row_rects.append({
				"id": String(l["id"]),
				"letter": l,
				"rect": Rect2(px + pad + 7.0, body_y + 7.0 + float(k) * (rh + 4.0), left_w - 14.0, rh),
			})
		var pag_r := Rect2(_left_rect.position.x + 6.0, _left_rect.end.y - pag_h - 4.0, _left_rect.size.x - 12.0, pag_h)
		_pag_rects = _calc_pag_rects(pag_r, _total_pages, is_tiny)
	_sync_body_scroll_metrics(0.0)


func _sync_body_scroll_metrics(tab_dy: float = 0.0) -> Dictionary:
	if _active_tab != 0 or mailbox == null:
		_body_max_scroll = 0
		_body_scroll_line = 0
		_body_scroll_f = 0.0
		_body_scrollbar.clear_geometry()
		return {}
	var sel_letter := _find_selected_letter()
	if sel_letter.is_empty():
		_body_max_scroll = 0
		_body_scroll_line = 0
		_body_scroll_f = 0.0
		_body_scrollbar.clear_geometry()
		return {}
	var rr := Rect2(_right_rect.position + Vector2(0.0, tab_dy), _right_rect.size)
	var sheet_pad := 6.0 if _tier != M.TIER_DESKTOP else 8.0
	var sheet_r := Rect2(rr.position.x + sheet_pad, rr.position.y + sheet_pad, rr.size.x - sheet_pad * 2.0, rr.size.y - sheet_pad * 2.0)
	var rpad := 10.0 if _tier == M.TIER_TINY else 12.0
	var rx := sheet_r.position.x + rpad
	var title_band_y := sheet_r.position.y + 10.0
	var title_band_h := 16.0
	var snd_band_y := title_band_y + title_band_h + 2.0
	var snd_band_h := 16.0
	var hl_top := snd_band_y + snd_band_h + 7.0
	var text_w := sheet_r.size.x - rpad * 2.0

	var att := sel_letter.get("attachment", {}) as Dictionary
	var has_att := not att.is_empty()
	var can_claim := has_att and not bool(sel_letter.get("claimed", true))
	var uncl_total := mailbox.unclaimed_count()
	var show_claim_all := (uncl_total >= 2)
	var show_footer := has_att or show_claim_all
	var footer_h := (40.0 if _tier != M.TIER_DESKTOP else 44.0) if show_footer else 0.0
	var footer_top := sheet_r.end.y - footer_h if show_footer else (sheet_r.end.y - rpad)

	var body_top_y := hl_top + 10.0
	var line_h := 18.0 if _tier != M.TIER_DESKTOP else 20.0
	var avail_h := maxf(line_h, footer_top - body_top_y - 4.0)
	var vis_lines := maxi(1, int(floor(avail_h / line_h)))
	var wrapped := _get_wrapped_body(_selected_id, String(sel_letter.get("body", "")), text_w - 10.0)
	_body_max_scroll = maxi(0, wrapped.size() - vis_lines)
	_body_scroll_line = clampi(_body_scroll_line, 0, _body_max_scroll)
	if not _body_scrollbar.is_dragging:
		_body_scroll_f = float(_body_scroll_line)
	if _body_max_scroll > 0:
		var track_x := roundf(sheet_r.end.x - rpad + 2.0)
		var track_y := body_top_y
		var track_h := maxf(20.0, footer_top - track_y - 6.0)
		var cur_s := clampf(_body_scroll_f, 0.0, float(_body_max_scroll)) if _body_scrollbar.is_dragging else float(_body_scroll_line)
		_body_scrollbar.configure(
			Rect2(track_x, track_y, 3.0, track_h),
			float(wrapped.size()),
			float(vis_lines),
			cur_s,
			float(_body_max_scroll),
			16.0,
			6.0
		)
	else:
		_body_scrollbar.clear_geometry()
	return {
		"sel_letter": sel_letter,
		"sheet_r": sheet_r,
		"rpad": rpad,
		"rx": rx,
		"title_band_y": title_band_y,
		"title_band_h": title_band_h,
		"snd_band_y": snd_band_y,
		"snd_band_h": snd_band_h,
		"hl_top": hl_top,
		"text_w": text_w,
		"att": att,
		"has_att": has_att,
		"can_claim": can_claim,
		"show_claim_all": show_claim_all,
		"show_footer": show_footer,
		"footer_top": footer_top,
		"body_top_y": body_top_y,
		"line_h": line_h,
		"vis_lines": vis_lines,
		"wrapped": wrapped,
	}


func _trigger_claim_all() -> void:
	if mailbox == null:
		return
	ValleyPocketUiTheme.play_sfx("confirm", self)
	if claim_all_requested.get_connections().size() > 0:
		claim_all_requested.emit()
		return
	# Graceful fallback so batch claim works immediately via single-claim handler too!
	var target_ids: Array[String] = []
	for l in mailbox.letters:
		var att_d := l.get("attachment", {}) as Dictionary
		if not att_d.is_empty() and not bool(l.get("claimed", true)):
			target_ids.append(String(l.get("id", "")))
	for lid in target_ids:
		claim_attachment_requested.emit(lid)
		# Stop cleanly if pocket or wallet filled up and letter remained unclaimed
		var still_unclaimed := false
		for lc in mailbox.letters:
			if String(lc.get("id", "")) == lid and not bool(lc.get("claimed", true)):
				still_unclaimed = true
				break
		if still_unclaimed:
			break
	queue_redraw()


func _handle_body_scrollbar_event(event: InputEvent) -> bool:
	if _active_tab != 0 or _body_max_scroll <= 0:
		return false
	var cur_s := _body_scroll_f if _body_scrollbar.is_dragging else float(_body_scroll_line)
	var sres := _body_scrollbar.handle_event(event, Vector2.ZERO, cur_s, float(_body_max_scroll))
	if bool(sres.get("changed", false)):
		_body_scroll_f = clampf(float(sres["scroll"]), 0.0, float(_body_max_scroll))
		_body_scroll_line = clampi(int(roundf(_body_scroll_f)), 0, _body_max_scroll)
	if not _body_scrollbar.is_dragging:
		_body_scroll_f = float(_body_scroll_line)
	if bool(sres.get("changed", false)) or bool(sres.get("redraw", false)):
		queue_redraw()
	if bool(sres.get("consumed", false)):
		IsleScrollbarDragScript.apply_cursor(self, [_body_scrollbar])
		return true
	return false


func _input(event: InputEvent) -> void:
	if not is_open or not _body_scrollbar.is_dragging:
		return
	if event is InputEventMouseMotion or event is InputEventMouseButton or event is InputEventScreenTouch or event is InputEventScreenDrag:
		var local_ev := make_input_local(event)
		if _handle_body_scrollbar_event(local_ev):
			var vp := get_viewport()
			if vp != null:
				vp.set_input_as_handled()


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	if _handle_body_scrollbar_event(event):
		accept_event()
		return
	_kstate.update(self, event, _collect_hit_rects())
	IsleScrollbarDragScript.apply_cursor(self, [_body_scrollbar])
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		var mp := mb.position
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			if _active_tab == 0:
				if _right_rect.has_point(mp) and _body_max_scroll > 0:
					_body_scroll_line = maxi(0, _body_scroll_line - 1)
					_body_scroll_f = float(_body_scroll_line)
					_sync_body_scroll_metrics(0.0)
					queue_redraw()
				elif _page > 0:
					_page -= 1
					ValleyPocketUiTheme.play_sfx("tab", self)
					_compute_layout()
					queue_redraw()
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if _active_tab == 0:
				if _right_rect.has_point(mp) and _body_max_scroll > 0:
					_body_scroll_line = mini(_body_max_scroll, _body_scroll_line + 1)
					_body_scroll_f = float(_body_scroll_line)
					_sync_body_scroll_metrics(0.0)
					queue_redraw()
				elif _page + 1 < _total_pages:
					_page += 1
					ValleyPocketUiTheme.play_sfx("tab", self)
					_compute_layout()
					queue_redraw()
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			close_modal()
			accept_event()
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if _close_rect.has_point(mp) or not _panel_rect.has_point(mp):
			close_modal()
			accept_event()
			return
		for ti in range(_tab_rects.size()):
			if _tab_rects[ti].has_point(mp):
				_switch_tab(ti)
				accept_event()
				return
		if _active_tab == 2:
			return
		if _active_tab == 1:
			if _goto_inbox_rect.has_area() and _goto_inbox_rect.has_point(mp):
				_switch_tab(0)
				accept_event()
				return
			accept_event()
			return
		var pr: Rect2 = _pag_rects.get("prev_rect", Rect2()) as Rect2
		var nr: Rect2 = _pag_rects.get("next_rect", Rect2()) as Rect2
		if pr.has_area() and pr.has_point(mp):
			if _page > 0:
				_page -= 1
				ValleyPocketUiTheme.play_sfx("tab", self)
				_compute_layout()
				queue_redraw()
			accept_event()
			return
		if nr.has_area() and nr.has_point(mp):
			if _page + 1 < _total_pages:
				_page += 1
				ValleyPocketUiTheme.play_sfx("tab", self)
				_compute_layout()
				queue_redraw()
			accept_event()
			return
		for rr in _row_rects:
			if (rr["rect"] as Rect2).has_point(mp):
				var next_id := String(rr["id"])
				if next_id != _selected_id:
					_selected_id = next_id
					_body_scroll_line = 0
					_body_scroll_f = 0.0
					_body_scrollbar.reset()
					ValleyPocketUiTheme.play_sfx("tab", self)
					_compute_layout()
				if not bool((rr["letter"] as Dictionary).get("read", false)):
					mark_read_requested.emit(_selected_id)
				queue_redraw()
				accept_event()
				return
		if _can_click_claim_all and _claim_all_rect.has_point(mp):
			_trigger_claim_all()
			accept_event()
			return
		if _can_click_claim and _claim_rect.has_point(mp) and not _selected_id.is_empty():
			ValleyPocketUiTheme.play_sfx("confirm", self)
			claim_attachment_requested.emit(_selected_id)
			accept_event()
			return


func _draw() -> void:
	if not is_open:
		return
	_compute_layout()
	var f := M.get_body_font()
	if f == null:
		return

	draw_rect(Rect2(Vector2.ZERO, size), M.COL_BACKDROP, true)
	M.draw_chassis(self, _panel_rect, true, M.COL_PANEL)

	var is_tiny := (_tier == M.TIER_TINY)
	var pad := 10.0 if _tier != M.TIER_DESKTOP else (12.0 if size.x < 820.0 else 16.0)
	var px := _panel_rect.position.x
	var py := _panel_rect.position.y
	var pw := _panel_rect.size.x

	# 2-Tab Header: Rainbow mark + [收件箱] / [每日晨报] + status badges + pure [close] icon on ONE centerline
	var hdr_y := py + pad
	var hdr_h := 24.0 if _tier != M.TIER_DESKTOP else 26.0
	M.draw_rainbow_emblem(self, Vector2(px + pad, roundf(hdr_y + (hdr_h - 14.0) * 0.5)), 10.0)
	for ti in range(TABS.size()):
		var active := (ti == _active_tab or (ti == 0 and _active_tab == 2))
		var tk := "tab_%d" % ti
		M.draw_icon_keycap(
			self,
			_tab_rects[ti],
			"book" if ti == 0 and _visit != null else String(TABS[ti]["icon"]),
			"家园留言" if ti == 0 and _visit != null else String(TABS[ti]["label"]),
			"mint" if active else "normal",
			_kstate.is_pressed(tk),
			_kstate.is_hovered(tk)
		)

	var rx_hdr := _close_rect.position.x - 8.0
	var pill_h := hdr_h - 2.0
	var pill_y := roundf(hdr_y + (hdr_h - pill_h) * 0.5)
	var uncl := mailbox.unclaimed_count() if mailbox != null and _visit == null else 0
	if uncl > 0:
		var u_lbl := "%d" % uncl if is_tiny else "%d 待领" % uncl
		var uw := maxf(48.0 if is_tiny else 86.0, M.measure_text_px(u_lbl, 12) + 46.0)
		if rx_hdr - uw > _tab_rects[1].end.x + 6.0:
			rx_hdr -= uw
			M.draw_badge_pill(self, Rect2(rx_hdr, pill_y, uw, pill_h), "gift", u_lbl, Color("#FDF3E7"), Color("#E6B08E"), M.COL_HOT_SIDE)
			rx_hdr -= 6.0
	var unrd := mailbox.unread_count() if mailbox != null and _visit == null else 0
	if unrd > 0:
		var r_lbl := "%d" % unrd if is_tiny else "%d 未读" % unrd
		var rw_u := maxf(48.0 if is_tiny else 86.0, M.measure_text_px(r_lbl, 12) + 46.0)
		if rx_hdr - rw_u > _tab_rects[1].end.x + 6.0:
			rx_hdr -= rw_u
			M.draw_badge_pill(self, Rect2(rx_hdr, pill_y, rw_u, pill_h), "mail", r_lbl)
	M.draw_icon_keycap(self, _close_rect, "close", "", "normal", _kstate.is_pressed("close"), _kstate.is_hovered("close"))

	var tab_dy := IsleMotionScript.calc_tab_switch_offset_y(_tab_anim_elapsed)
	if _active_tab == 2:
		return
	if _active_tab == 1:
		var body_y := hdr_y + hdr_h + 8.0
		var body_h := _panel_rect.end.y - pad - body_y
		_draw_almanac_tab(f, Rect2(px + pad, body_y + tab_dy, pw - pad * 2.0, body_h), uncl, unrd)
	else:
		_draw_inbox_tab(f, tab_dy, uncl)


func _draw_inbox_tab(f: Font, tab_dy: float, uncl_total: int) -> void:
	if mailbox == null:
		return
	var lr := Rect2(_left_rect.position + Vector2(0.0, tab_dy), _left_rect.size)
	var rr := Rect2(_right_rect.position + Vector2(0.0, tab_dy), _right_rect.size)
	var sel_letter := _find_selected_letter()
	if _row_rects.is_empty() and sel_letter.is_empty():
		# One empty inbox, one message: two side-by-side empty panels read as two separate problems.
		var all_r := lr.merge(rr)
		M.draw_lcd_screen(self, all_r, false, false)
		M.draw_empty_state(self, all_r, "mail", "信箱空空的", "家园寄来的信件与包裹会出现在这里")
		return
	M.draw_lcd_screen(self, lr, false, true)
	M.draw_lcd_screen(self, rr, false, false)

	# Left Letter List: Icon-First Status + interactive hover/press
	for idx_r in range(_row_rects.size()):
		var row := _row_rects[idx_r]
		var r := Rect2((row["rect"] as Rect2).position + Vector2(0.0, tab_dy), (row["rect"] as Rect2).size)
		var l := row["letter"] as Dictionary
		var is_sel := (String(row["id"]) == _selected_id)
		var rk := "row_%d" % idx_r
		var cf := M.draw_keycap(self, r, "mint" if is_sel else "normal", _kstate.is_pressed(rk), _kstate.is_hovered(rk))
		var att_d := l.get("attachment", {}) as Dictionary
		var has_unclaimed := (not bool(l.get("claimed", true))) and (not att_d.is_empty())
		var is_unread := not bool(l.get("read", false))
		var st_icon := "gift" if has_unclaimed else ("mail" if is_unread else "envelope_open")
		var ic := M.get_duotone_icon(st_icon, 12, (not has_unclaimed) and (not is_unread))
		if ic != null:
			draw_texture(ic, Vector2(cf.position.x + 8.0, roundf(cf.position.y + (cf.size.y - 12.0) * 0.5)))
		var tx_l := cf.position.x + 26.0
		var tw_l := cf.size.x - 34.0
		var title_s := M.fit_text_px(String(l.get("title", "")), tw_l, 12)
		var snd_s := M.fit_text_px(String(l.get("sender", "")), tw_l, 12)
		var half_h := cf.size.y * 0.5
		M.draw_text(self, f, Vector2(tx_l, M.text_baseline_y(cf.position.y + 1.0, half_h, 12)), title_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ON_INK if is_sel else M.COL_INK_DEEP)
		M.draw_text(self, f, Vector2(tx_l, M.text_baseline_y(cf.position.y + half_h - 1.0, half_h, 12)), snd_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ON_INK if is_sel else M.COL_SCREEN_DIM)

	var pag_h := 20.0 if _tier != M.TIER_DESKTOP else 22.0
	M.draw_pagination_bar(
		self,
		Rect2(lr.position.x + 6.0, lr.end.y - pag_h - 4.0, lr.size.x - 12.0, pag_h),
		_page,
		_total_pages,
		_tier == M.TIER_TINY,
		_kstate
	)

	if sel_letter.is_empty():
		M.draw_empty_state(self, rr, "envelope_open", "选一封信查看")
		return

	# Right Warm Parchment Stationery Sheet w/ Coral Wax Seal Emblem!
	var bm := _sync_body_scroll_metrics(tab_dy)
	if bm.is_empty():
		return
	var sheet_r: Rect2 = bm["sheet_r"] as Rect2
	M.draw_cozy_card(self, sheet_r, Color("#FCF6E6"), Color("#DDD0B4"), Color("#E6DCC6"), 3.5)

	var rpad := float(bm["rpad"])
	var rx := float(bm["rx"])
	var title_band_y := float(bm["title_band_y"])
	var title_band_h := float(bm["title_band_h"])
	var snd_band_y := float(bm["snd_band_y"])
	var snd_band_h := float(bm["snd_band_h"])
	var seal_sz := 20.0 if _tier == M.TIER_TINY else 26.0
	var seal_r := Rect2(sheet_r.end.x - rpad - seal_sz, roundf(title_band_y + ((snd_band_y + snd_band_h) - title_band_y - seal_sz) * 0.5), seal_sz, seal_sz)
	M._draw_round_box(self, seal_r, Color("#F8DFD6"), Color("#D97A66"), 1, int(seal_sz * 0.5))
	var seal_ic_px := 12 if seal_sz < 26.0 else 24
	M.draw_icon(self, Vector2(seal_r.position.x + (seal_sz - float(seal_ic_px)) * 0.5, seal_r.position.y + (seal_sz - float(seal_ic_px)) * 0.5), "wax_seal", seal_ic_px)

	var head_w := seal_r.position.x - rx - 8.0
	var text_w := float(bm["text_w"])
	M.draw_text(self, f, Vector2(rx, M.text_baseline_y(title_band_y, title_band_h, 12)), M.fit_text_px(String(sel_letter.get("title", "")), head_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
	M.draw_text(self, f, Vector2(rx, M.text_baseline_y(snd_band_y, snd_band_h, 12)), M.fit_text_px("来自  %s" % String(sel_letter.get("sender", "")), head_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
	var hl_top := float(bm["hl_top"])
	M.draw_dashed_rule(self, rx, hl_top, text_w, Color("#D2C4A8"), Color("#FFFDF6"))

	var att: Dictionary = bm["att"] as Dictionary
	var has_att := bool(bm["has_att"])
	var can_claim := bool(bm["can_claim"])
	var show_claim_all := bool(bm["show_claim_all"])
	var show_footer := bool(bm["show_footer"])
	_can_click_claim = can_claim
	_can_click_claim_all = show_claim_all

	var footer_top := float(bm["footer_top"])
	var body_top_y := float(bm["body_top_y"])
	var line_h := float(bm["line_h"])
	var vis_lines := int(bm["vis_lines"])
	var wrapped: PackedStringArray = bm["wrapped"] as PackedStringArray

	for li in range(vis_lines):
		var row_top := body_top_y + float(li) * line_h
		var rule_y := row_top + line_h - 2.0
		if rule_y < footer_top - 4.0:
			M.draw_hairline(self, rx, rule_y, text_w - 10.0, false, Color(0.76, 0.70, 0.56, 0.28))
		var src_i := _body_scroll_line + li
		if src_i < wrapped.size():
			M.draw_text(self, f, Vector2(rx, M.text_baseline_y(row_top, line_h, 12)), wrapped[src_i], HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_SCREEN_INK)

	# Draggable Scrollbar whenever letter exceeds visible height
	if _body_max_scroll > 0:
		_body_scrollbar.draw(self, Color("#E3D9C3"), M.COL_HOT, Color("#D96C42"), M.COL_HOT_SIDE)

	# On-Demand Footer (Attachment Claim and/or Batch "一键全收")
	if show_footer:
		M.draw_hairline(self, rx, footer_top, text_w)
		var foot_band_h := sheet_r.end.y - footer_top
		var btn_h := 24.0 if _tier != M.TIER_DESKTOP else 26.0
		var btn_y := roundf(footer_top + (foot_band_h - btn_h) * 0.5)
		var cl_w := 68.0 if _tier != M.TIER_DESKTOP else 78.0
		var all_w := 66.0 if _tier != M.TIER_DESKTOP else 76.0
		_claim_rect = Rect2(sheet_r.end.x - rpad - cl_w, btn_y, cl_w, btn_h)
		if can_claim:
			_claim_all_rect = Rect2(_claim_rect.position.x - all_w - 5.0, btn_y, all_w, btn_h)
		else:
			_claim_all_rect = Rect2(sheet_r.end.x - rpad - all_w, btn_y, all_w, btn_h)

		var buttons_left := (_claim_all_rect.position.x if (show_claim_all and can_claim) else (_claim_rect.position.x if has_att else _claim_all_rect.position.x))
		var foot_ty := M.text_baseline_y(footer_top, foot_band_h, 12)
		if has_att:
			var iid := String(att.get("item_id", ""))
			var bells_a := int(att.get("bells", 0))
			var tsz := 26.0 if _is_compact else 32.0
			var ay := roundf(footer_top + (foot_band_h - tsz) * 0.5)
			var max_att_w := maxf(36.0, buttons_left - rx - tsz - 10.0)
			if not iid.is_empty():
				var th: Texture2D = thumb_baker.get_thumb(iid, String(att.get("variant", ""))) if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
				if th != null:
					M.draw_pixel_thumb(self, th, Rect2(rx, ay, tsz, tsz))
				var nm := db.get_item_name(iid) if db != null else iid
				var q_a := maxi(1, int(att.get("qty", 1)))
				var lbl_a := "%s ×%d" % [nm, q_a] if q_a > 1 else nm
				M.draw_text(self, f, Vector2(rx + tsz + 6.0, foot_ty), M.fit_text_px(lbl_a, max_att_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT)
			elif bells_a > 0:
				var b_ic := M.get_duotone_icon("bell_bag", 24)
				if b_ic != null:
					draw_texture_rect(b_ic, Rect2(rx + 2.0, roundf(footer_top + (foot_band_h - 24.0) * 0.5), 24.0, 24.0), false)
				M.draw_text(self, f, Vector2(rx + 32.0, foot_ty), M.fit_text_px("%d G" % bells_a, max_att_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT)

			if can_claim:
				M.draw_icon_keycap(self, _claim_rect, "gift", "收下", "coral", _kstate.is_pressed("claim"), _kstate.is_hovered("claim"))
			elif not show_claim_all:
				M.draw_badge_pill(self, Rect2(_claim_rect.position.x, _claim_rect.position.y + 2.0, _claim_rect.size.x, _claim_rect.size.y - 4.0), "check", "已收", Color("#EDF6EE"), Color("#A9D2B2"), M.COL_ACCENT_TEXT)

		if show_claim_all:
			# Strictly ONE Coral primary CTA per view: neutral secondary when single claim is Coral, Coral when solo!
			var all_tone := "normal" if can_claim else "coral"
			M.draw_icon_keycap(self, _claim_all_rect, "package", "全收", all_tone, _kstate.is_pressed("claim_all"), _kstate.is_hovered("claim_all"))


func _season_meta(season_id: String) -> Dictionary:
	match season_id:
		"summer":
			return {"icon": "leaf", "label": "仲夏"}
		"autumn":
			return {"icon": "maple", "label": "金秋"}
		"winter":
			return {"icon": "snowflake", "label": "冬雪"}
		_:
			return {"icon": "sakura", "label": "暖春"}


func _season_id_for_day_key(dk: int, hemi: String, fallback_season_id: String) -> String:
	## Season of a specific 05:00 game-day (hemisphere-aware), so tomorrow's forecast season
	## never inherits today's season on season-boundary days.
	if dk <= 0:
		return fallback_season_id
	if clock != null and clock.has_method("get_season_id_for_day_key"):
		var s := String(clock.call("get_season_id_for_day_key", dk))
		if not s.is_empty():
			return s
	# Static fallback mirroring IsleClockScript._season_for_month (read-only, never mutates clock).
	var dt := IsleClockScript.get_game_day_datetime(dk)
	var m := int(dt.get("month", 6))
	var north_season := "winter"
	if m >= 3 and m <= 5:
		north_season = "spring"
	elif m >= 6 and m <= 8:
		north_season = "summer"
	elif m >= 9 and m <= 11:
		north_season = "autumn"
	if hemi == "south":
		match north_season:
			"spring":
				return "autumn"
			"summer":
				return "winter"
			"autumn":
				return "spring"
			"winter":
				return "summer"
	return north_season


func _weather_meta(w_info: Dictionary, season_id: String = "") -> Dictionary:
	## Live-consistent weather label: winter always renders ambient falling snow outdoors
	## (see IsleKernel._resolve_live_weather_id -> "soft_snow"), so a clear/partly/cloudy
	## winter day is reported as snowing instead of "晴间多云" with a sun icon.
	var precip := String(w_info.get("precipitation", ""))
	var sky := String(w_info.get("sky", "clear"))
	var is_winter := (season_id == "winter")
	if precip == "snow" or sky == "snow":
		return {"icon": "snow", "label": "飘雪", "wet": true}
	if precip == "rain" or sky == "rain":
		return {"icon": "rain", "label": "细雨", "wet": true}
	if sky == "cloudy":
		if is_winter:
			return {"icon": "snow", "label": "阴天飘雪", "wet": true}
		return {"icon": "dawn", "label": "多云", "wet": false}
	if is_winter:
		# clear / partly in winter: bright sky, but snow is still falling outside.
		return {"icon": "snow", "label": "晴间飘雪", "wet": true}
	if sky == "partly":
		return {"icon": "sun", "label": "晴间多云", "wet": false}
	return {"icon": "sun", "label": "晴朗", "wet": false}


func _editorial_line(w_info: Dictionary, season_id: String) -> String:
	## Concise, factual weather- & season-aware status line when no festival is active.
	var precip := String(w_info.get("precipitation", ""))
	var sky := String(w_info.get("sky", "clear"))
	if precip == "snow" or sky == "snow":
		return "今日飘雪，暂无特殊节庆"
	if precip == "rain" or sky == "rain":
		return "今日有雨，花草作物自动浇水"
	if season_id == "winter":
		return "冬日微雪，暂无特殊节庆"
	if sky == "cloudy":
		return "今日多云，暂无特殊节庆"
	if season_id == "autumn":
		return "秋日晴朗，暂无特殊节庆"
	if season_id == "summer":
		return "夏日晴朗，暂无特殊节庆"
	return "春日晴朗，暂无特殊节庆"


func _draw_almanac_tab(f: Font, area_r: Rect2, uncl_n: int, unrd_n: int) -> void:
	M.draw_lcd_screen(self, area_r, false, false)
	var sp := 6.0 if _is_compact else 10.0
	var sheet := Rect2(area_r.position.x + sp, area_r.position.y + sp, area_r.size.x - sp * 2.0, area_r.size.y - sp * 2.0)
	M.draw_cozy_card(self, sheet, Color("#FCF8EC"), Color("#DDD2B8"), Color("#E6DCC6"), 3.5)

	var in_pad := 10.0 if _is_compact else 16.0
	var ix := sheet.position.x + in_pad
	var iy := sheet.position.y + (8.0 if _is_compact else 12.0)
	var iw := sheet.size.x - in_pad * 2.0

	var snap := _get_almanac_snapshot()
	var dt := snap["dt"] as Dictionary
	var season_id := String(snap.get("season_id", "spring"))
	var w_today := snap["w_today"] as Dictionary
	var wt_meta := snap["wt_meta"] as Dictionary
	var wtm_meta := snap["wtm_meta"] as Dictionary
	var sea_meta := snap["sea_meta"] as Dictionary
	var iname := String(snap["iname"])
	var wd_s := WEEKDAY_ZH[clampi(int(dt.get("weekday", 1)), 0, 6)]
	var date_s := "%d月%d日 · 周%s · %s" % [int(dt.get("month", 6)), int(dt.get("day", 15)), wd_s, String(sea_meta["label"])]

	# 1. Newspaper Masthead (leaf icon, title, date string & weather pill on one shared vertical centerline)
	var mast_h := 24.0 if _tier != M.TIER_DESKTOP else 26.0
	var sea_ic_px := 12 if _tier == M.TIER_TINY else 24
	M.draw_icon(self, Vector2(ix, roundf(iy + (mast_h - float(sea_ic_px)) * 0.5)), String(sea_meta["icon"]), sea_ic_px)
	var tx_m := ix + float(sea_ic_px) + 8.0
	var wt_lbl := String(wt_meta["label"])
	var wp_w := maxf(76.0, M.measure_text_px(wt_lbl, 12) + 46.0)
	var wp_h := 20.0 if _tier != M.TIER_DESKTOP else 22.0
	var wp_r := Rect2(ix + iw - wp_w, roundf(iy + (mast_h - wp_h) * 0.5), wp_w, wp_h)
	M.draw_badge_pill(self, wp_r, String(wt_meta["icon"]), wt_lbl, Color("#F4EFE0"), Color("#D6CBB4"), M.COL_INK_DEEP)

	var head_title := M.fit_text_px("%s · 晨报" % iname, maxf(96.0, (wp_r.position.x - tx_m) * 0.52), 12)
	var title_w := M.measure_text_px(head_title, 12)
	M.draw_text(self, f, Vector2(tx_m, M.text_baseline_y(iy, mast_h, 12)), head_title, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
	var date_x := tx_m + title_w + 10.0
	var date_max_w := wp_r.position.x - date_x - 8.0
	if date_max_w >= 44.0:
		M.draw_text(self, f, Vector2(date_x, M.text_baseline_y(iy, mast_h, 12)), M.fit_text_px(date_s, date_max_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)

	# 2. Stage 8 Dashed Newspaper Tear Rule (10-12px above, 12-14px below)
	var rule_y := iy + mast_h + (10.0 if _is_compact else 11.0)
	M.draw_dashed_rule(self, ix, rule_y, iw)

	# 3. Two-Column Editorial Broadsheet Body
	var col_y := rule_y + 3.0 + (11.0 if _is_compact else 13.0)
	var col_h := sheet.end.y - (8.0 if _is_compact else 12.0) - col_y
	var col_gap := 8.0 if _is_compact else 14.0
	var card_gap := 8.0 if _is_compact else 12.0
	var left_w := roundf((iw - col_gap) * 0.54)
	var right_x := ix + left_w + col_gap
	var right_w := iw - left_w - col_gap
	var short_cards := col_h < 166.0
	var cp := 6.0 if short_cards else (10.0 if _is_compact else 14.0)
	var chdr_h := 14.0 if _is_compact else 16.0
	var div_above := 3.0 if short_cards else (6.0 if _is_compact else 8.0)
	var div_below := 4.0 if short_cards else (9.0 if _is_compact else 13.0)
	var row_stride := 16.0 if short_cards else (19.0 if _is_compact else 24.0)
	var row_h := 14.0 if short_cards else (16.0 if _is_compact else 20.0)

	# Left Card A: Today & Tomorrow Weather Forecast
	var c1_h := roundf((col_h - card_gap) * 0.52)
	var c1_r := Rect2(ix, col_y, left_w, c1_h)
	M.draw_cozy_card(self, c1_r, Color("#F6EFE0"), Color("#DFD4BC"), Color(0, 0, 0, 0), 3.0)
	var c1_hdr_y := c1_r.position.y + cp
	M.draw_icon(self, Vector2(c1_r.position.x + cp, roundf(c1_hdr_y + (chdr_h - 12.0) * 0.5)), String(wt_meta["icon"]), 12)
	M.draw_text(self, f, Vector2(c1_r.position.x + cp + 18.0, M.text_baseline_y(c1_hdr_y, chdr_h, 12)), "天气", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
	var c1_div_y := c1_hdr_y + chdr_h + div_above
	M.draw_hairline(self, c1_r.position.x + cp, c1_div_y, c1_r.size.x - cp * 2.0)

	var meteor_tier := int(w_today.get("meteor", 0))
	var c1_avail := c1_r.end.y - cp - (c1_div_y + 1.0)
	var r1_top := roundf(c1_div_y + 1.0 + maxf(div_below * 0.5, (c1_avail - (row_stride + row_h)) * 0.5))
	var today_txt := "今日实况 · %s" % String(wt_meta["label"])
	M.draw_icon(self, Vector2(c1_r.position.x + cp, roundf(r1_top + (row_h - 12.0) * 0.5)), String(wt_meta["icon"]), 12)
	var r1_full_max_w := c1_r.size.x - cp * 2.0 - 18.0
	var r1_max_w := r1_full_max_w
	if meteor_tier > 0:
		var m_lbl := "流星雨"
		var m_ph := 18.0 if _tier != M.TIER_DESKTOP else 20.0
		var m_full_w := maxf(82.0, M.measure_text_px(m_lbl, 12) + 46.0)
		# Never let the meteor badge squeeze today's live-weather label into "..":
		# fall back to an icon-only capsule when the full badge cannot coexist (tiny layouts).
		var today_full_w := M.measure_text_px(today_txt, 12)
		var use_text_badge := (today_full_w <= r1_full_max_w - m_full_w - 6.0)
		var m_pw := m_full_w if use_text_badge else 28.0
		var m_txt := m_lbl if use_text_badge else ""
		M.draw_badge_pill(self, Rect2(c1_r.end.x - cp - m_pw, roundf(r1_top + (row_h - m_ph) * 0.5), m_pw, m_ph), "meteor", m_txt, Color("#ECE7F7"), Color("#B6A9DA"), Color("#46396E"))
		r1_max_w = maxf(40.0, r1_full_max_w - m_pw - 6.0)
	M.draw_text(self, f, Vector2(c1_r.position.x + cp + 18.0, M.text_baseline_y(r1_top, row_h, 12)), M.fit_text_px(today_txt, r1_max_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_INK)

	var r2_top := r1_top + row_stride
	var tm_wet := bool(wtm_meta.get("wet", false))
	var tm_txt := "明日预报 · %s" % String(wtm_meta["label"])
	M.draw_icon(self, Vector2(c1_r.position.x + cp, roundf(r2_top + (row_h - 12.0) * 0.5)), String(wtm_meta["icon"]), 12)
	M.draw_text(self, f, Vector2(c1_r.position.x + cp + 18.0, M.text_baseline_y(r2_top, row_h, 12)), M.fit_text_px(tm_txt, c1_r.size.x - cp * 2.0 - 18.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT if tm_wet else M.COL_SCREEN_DIM)

	# Left Card B: Active Visitor & Seasonal Festival Spotlight
	var c2_y := c1_r.end.y + card_gap
	var c2_r := Rect2(ix, c2_y, left_w, col_y + col_h - c2_y)
	M.draw_cozy_card(self, c2_r, Color("#F6EFE0"), Color("#DFD4BC"), Color(0, 0, 0, 0), 3.0)
	var c2_hdr_y := c2_r.position.y + cp
	M.draw_icon(self, Vector2(c2_r.position.x + cp, roundf(c2_hdr_y + (chdr_h - 12.0) * 0.5)), "flag", 12)
	M.draw_text(self, f, Vector2(c2_r.position.x + cp + 18.0, M.text_baseline_y(c2_hdr_y, chdr_h, 12)), "家园动态", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
	var c2_div_y := c2_hdr_y + chdr_h + div_above
	M.draw_hairline(self, c2_r.position.x + cp, c2_div_y, c2_r.size.x - cp * 2.0)

	var ev_name := String(snap["ev_name"])

	var v_row_top := c2_div_y + 1.0 + div_below
	if not ev_name.is_empty():
		var ev_h := 20.0 if _tier != M.TIER_DESKTOP else 22.0
		M.draw_badge_pill(self, Rect2(c2_r.position.x + cp, v_row_top, c2_r.size.x - cp * 2.0, ev_h), "sparkle", "节庆 · %s" % ev_name, Color("#FDF3E7"), Color("#E6B08E"), M.COL_HOT_SIDE, false)
	else:
		M.draw_icon(self, Vector2(c2_r.position.x + cp, roundf(v_row_top + (row_h - 12.0) * 0.5)), "sparkle", 12)
		var ed_txt := _editorial_line(w_today, season_id)
		M.draw_text(self, f, Vector2(c2_r.position.x + cp + 18.0, M.text_baseline_y(v_row_top, row_h, 12)), M.fit_text_px(ed_txt, c2_r.size.x - cp * 2.0 - 18.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)

	# Right Card C: Today's Featured Cabin Item w/ Real Thumbnail
	var foot_strip_h := 36.0 if _tier != M.TIER_DESKTOP else 40.0
	var c3_h := col_h - foot_strip_h - card_gap
	var c3_r := Rect2(right_x, col_y, right_w, c3_h)
	M.draw_cozy_card(self, c3_r, Color("#F6EFE0"), Color("#DFD4BC"), Color(0, 0, 0, 0), 3.0)
	var c3_hdr_y := c3_r.position.y + cp
	M.draw_icon(self, Vector2(c3_r.position.x + cp, roundf(c3_hdr_y + (chdr_h - 12.0) * 0.5)), "shop", 12)
	M.draw_text(self, f, Vector2(c3_r.position.x + cp + 18.0, M.text_baseline_y(c3_hdr_y, chdr_h, 12)), "搭档小屋精选", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
	var c3_div_y := c3_hdr_y + chdr_h + div_above
	M.draw_hairline(self, c3_r.position.x + cp, c3_div_y, c3_r.size.x - cp * 2.0)

	var feat_id := String(snap["feat_id"])
	var feat_price := int(snap["feat_price"])
	var hot_id := String(snap["hot_id"])

	var box_y := c3_div_y + 1.0 + (8.0 if _is_compact else 12.0)
	var tsz := 38.0 if _is_compact else 48.0
	var tbox := Rect2(c3_r.position.x + cp, box_y, tsz, tsz)
	M.draw_cozy_card(self, tbox, Color("#FBF8EE"), Color("#D6CBB4"), Color(0, 0, 0, 0), 2.5)
	var th_f: Texture2D = thumb_baker.get_thumb(feat_id) if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
	if th_f != null:
		M.draw_pixel_thumb(self, th_f, tbox.grow(-2.0))
	else:
		M.draw_icon(self, Vector2(tbox.position.x + (tsz - 24.0) * 0.5, tbox.position.y + (tsz - 24.0) * 0.5), "shop", 24)

	var fx := tbox.end.x + (10.0 if _is_compact else 12.0)
	var fw := c3_r.end.x - cp - fx
	var feat_nm := db.get_item_name(feat_id) if db != null else "家园小物"
	var price_txt := "%s G" % IsleWalletScript.format_number(feat_price) if feat_price > 0 else ""
	var f_line_sp := 18.0 if _is_compact else 20.0
	if price_txt.is_empty():
		M.draw_text(self, f, Vector2(fx, M.text_baseline_y(box_y, tsz, 12)), M.fit_text_px(feat_nm, fw, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
	else:
		var f_top := roundf(box_y + (tsz - f_line_sp * 2.0) * 0.5)
		M.draw_text(self, f, Vector2(fx, M.text_baseline_y(f_top, f_line_sp, 12)), M.fit_text_px(feat_nm, fw, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
		M.draw_text(self, f, Vector2(fx, M.text_baseline_y(f_top + f_line_sp, f_line_sp, 12)), M.fit_text_px(price_txt, fw, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT)

	if not hot_id.is_empty():
		var hot_h := 22.0 if _is_compact else 26.0
		var hot_y := tbox.end.y + (8.0 if _is_compact else 12.0)
		if hot_y + hot_h <= c3_r.end.y - (6.0 if _is_compact else 10.0):
			var hot_nm := db.get_item_name(hot_id) if db != null else hot_id
			M.draw_badge_pill(self, Rect2(c3_r.position.x + cp, hot_y, c3_r.size.x - cp * 2.0, hot_h), "fire", "高价 · %s" % hot_nm, Color("#FDF3E7"), Color("#E6B08E"), M.COL_HOT_SIDE, false)

	# Right Card D: Quick Inbox Summary + Switch Keycap
	var c4_y := c3_r.end.y + card_gap
	var c4_r := Rect2(right_x, c4_y, right_w, col_y + col_h - c4_y)
	M.draw_cozy_card(self, c4_r, Color("#F6EFE0"), Color("#DFD4BC"), Color(0, 0, 0, 0), 3.0)
	var sum_txt := "%d 待领 · %d 未读" % [uncl_n, unrd_n] if (uncl_n > 0 and unrd_n > 0) else (("%d 待领" % uncl_n) if uncl_n > 0 else (("%d 未读" % unrd_n) if unrd_n > 0 else "0 未读"))
	var c4_pad_x := 8.0 if _is_compact else 12.0
	var go_w := 80.0 if _is_compact else 86.0
	var go_h := 24.0 if _is_compact else 28.0
	if _visit != null:
		sum_txt = "%d 条留言" % _visit.visible_notes().size()
	var go_draw_r := Rect2(c4_r.end.x - c4_pad_x - go_w, roundf(c4_r.position.y + (c4_r.size.y - go_h) * 0.5), go_w, go_h)
	M.draw_text(self, f, Vector2(c4_r.position.x + c4_pad_x, M.text_baseline_y(c4_r.position.y, c4_r.size.y, 12)), M.fit_text_px(sum_txt, go_draw_r.position.x - c4_r.position.x - c4_pad_x - 6.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_INK)
	M.draw_icon_keycap(self, go_draw_r, "book" if _visit != null else "mail", "家园留言" if _visit != null else "收件箱", "mint" if (uncl_n > 0 or unrd_n > 0) else "normal", _kstate.is_pressed("goto_inbox"), _kstate.is_hovered("goto_inbox"))
