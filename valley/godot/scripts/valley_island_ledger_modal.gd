extends PanelContainer
class_name ValleyIslandLedgerModal
## Mai Valley · Stage 8 Pillar 3 (Wave G): 「家园事务册」 Open-Book Co-Build Modal
## Dual-page warm parchment book spread (580x420 standard / 520x342 compact at 540x360):
##   - Left page (#F4EDE3): 4 bookmark project cards with sage selection ribbon (#7EA386, NEVER Coral).
##   - Center spine gutter (8px): stitched linen thread knots.
##   - Right page (#FAF8F0): 3D blueprint preview + 2-track stepped pixel installment bars
##     (Coins #E2A84B + Island Produce #8AC795) + bulletin notes viewer when unlocked +
##     bottom neutral mode toggle & strictly ONE Coral primary CTA.

const UI = preload("res://scripts/valley_pocket_ui_theme.gd")
const BackpackGridView = preload("res://scripts/valley_backpack_grid_view.gd")

signal closed
signal contributed(project_id: String, result: Dictionary)

class BookSpineGutterControl extends Control:
	func _init() -> void:
		custom_minimum_size = Vector2(8, 0)
		size_flags_vertical = Control.SIZE_EXPAND_FILL
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	func _draw() -> void:
		var h := int(roundf(size.y))
		if h <= 8:
			return
		draw_rect(Rect2(0, 2, 2, h - 4), Color("#DDD3C0"), true)
		draw_rect(Rect2(3, 0, 2, h), Color("#B8AD99"), true)
		draw_rect(Rect2(6, 2, 2, h - 4), Color("#FFFDF8"), true)
		for frac in [0.18, 0.50, 0.82]:
			var ky := int(roundf(float(h) * frac)) - 3
			draw_rect(Rect2(2, ky, 4, 6), Color("#7D6B5D"), true)


class PixelInstallmentBarControl extends Control:
	var progress_ratio: float = 0.0
	var installments: int = 4
	var fill_color: Color = Color("#E2A84B")
	var highlight_color: Color = Color("#F4CA78")

	func _init(p_fill: Color = Color("#E2A84B"), p_hi: Color = Color("#F4CA78"), p_h: float = 14.0) -> void:
		fill_color = p_fill
		highlight_color = p_hi
		custom_minimum_size = Vector2(0, p_h)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	func set_progress(paid: int, target: int, ticks: int = 4) -> void:
		progress_ratio = clampf(float(paid) / maxf(1.0, float(target)), 0.0, 1.0)
		installments = maxi(2, ticks)
		queue_redraw()

	func _draw() -> void:
		var w := int(roundf(size.x))
		var h := int(roundf(size.y))
		if w < 12 or h < 8:
			return
		var border_c := Color("#422A2D")
		var trough_c := Color("#E7DFCE")
		var inner_sh := Color("#D5CCB9")
		# 2px stepped outer frame
		draw_rect(Rect2(2, 0, w - 4, h), border_c, true)
		draw_rect(Rect2(0, 2, w, h - 4), border_c, true)
		var iw := w - 4
		var ih := h - 4
		draw_rect(Rect2(2, 2, iw, ih), trough_c, true)
		draw_rect(Rect2(2, 2, iw, 2), inner_sh, true)
		# Filled integer pixel strip
		var fw := int(roundf(float(iw) * progress_ratio))
		if fw > 0:
			var fc := Color("#8AC795") if progress_ratio >= 0.999 else fill_color
			var hc := Color("#B5E2BE") if progress_ratio >= 0.999 else highlight_color
			draw_rect(Rect2(2, 2, fw, ih), fc, true)
			draw_rect(Rect2(2, 2, fw, 2), hc, true)
		# Stepped vertical installment ticks every 1/N
		for ti in range(1, installments):
			var tx := 2 + int(roundf(float(iw) * float(ti) / float(installments)))
			draw_rect(Rect2(tx - 1, 2, 2, ih), border_c, true)


class DashedRuleControl extends Control:
	func _init() -> void:
		custom_minimum_size = Vector2(0, 4)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	func _draw() -> void:
		var w := int(roundf(size.x))
		for x in range(0, w, 8):
			draw_rect(Rect2(x, 1, mini(5, w - x), 2), Color("#D6D0C0"), true)


var game: Control = null
var _is_compact: bool = false
var _selected_project_id: String = "wooden_pier"
var _action_mode: String = "coins" # "coins" | "produce"
var _status_msg: String = ""
var _is_refreshing: bool = false

var _root_v: VBoxContainer = null
var _title_lbl: Label = null
var _count_lbl: Label = null
var _wallet_lbl: Label = null
var _close_btn: UI.PocketKeyButton = null

var _left_page: PanelContainer = null
var _left_scroll: ScrollContainer = null
var _left_vbox: VBoxContainer = null
var _right_page: PanelContainer = null
var _right_scroll: ScrollContainer = null
var _right_vbox: VBoxContainer = null

var _status_lbl: Label = null
var _mode_toggle_btn: UI.PocketKeyButton = null
var _primary_cta_btn: UI.PocketKeyButton = null
var _bound_baker: UgcThumbnailBaker = null


func _init() -> void:
	name = "ValleyIslandLedgerModal"
	visible = false
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_theme_stylebox_override("panel", UI.make_shell_style(false, 14, 14, 10))
	anchor_left = 0.5
	anchor_right = 0.5
	anchor_top = 0.5
	anchor_bottom = 0.5
	offset_left = -290.0
	offset_right = 290.0
	offset_top = -210.0
	offset_bottom = 210.0
	pivot_offset = Vector2(290.0, 210.0)

	_root_v = VBoxContainer.new()
	_root_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_root_v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_root_v.add_theme_constant_override("separation", 8)
	add_child(_root_v)

	# 1. Book header bar
	var head := HBoxContainer.new()
	head.alignment = BoxContainer.ALIGNMENT_CENTER
	head.add_theme_constant_override("separation", 6)
	_root_v.add_child(head)

	var h_ic := TextureRect.new()
	h_ic.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	h_ic.custom_minimum_size = Vector2(24, 24)
	h_ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	h_ic.texture = UI.get_icon("book", UI.COL_LIGHT_TEXT, 24)
	head.add_child(h_ic)

	_title_lbl = UI.make_label("家园事务册", UI.COL_LIGHT_TEXT, 24)
	head.add_child(_title_lbl)

	_count_lbl = UI.make_label("已落成 0 / 4", UI.COL_LIGHT_DIM, 12)
	_count_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_count_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	head.add_child(_count_lbl)

	var c_ic := TextureRect.new()
	c_ic.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	c_ic.custom_minimum_size = Vector2(12, 12)
	c_ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	c_ic.texture = UI.get_icon("coin", Color("#B97E2E"), 12)
	head.add_child(c_ic)

	_wallet_lbl = UI.make_label("0 币", UI.COL_LIGHT_TEXT, 12)
	head.add_child(_wallet_lbl)

	_close_btn = UI.PocketKeyButton.new("close", "合上家园事务册", false, "normal", Vector2(68, 30), false, "关闭")
	_close_btn.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_close_btn.pressed.connect(func() -> void: closed.emit())
	head.add_child(_close_btn)

	# 2. Open-book spread body
	var spread := HBoxContainer.new()
	spread.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spread.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spread.add_theme_constant_override("separation", 0)
	_root_v.add_child(spread)

	# 2a. Left page: 4 bookmark project cards
	_left_page = PanelContainer.new()
	_left_page.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_left_page.custom_minimum_size = Vector2(216, 0)
	_left_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_left_page.add_theme_stylebox_override(
		"panel",
		UI.make_pixel_tile_style(Color("#F4EDE3"), Color("#D6D0C0"), Color("#FFFDF8"), 7)
	)
	spread.add_child(_left_page)

	_left_scroll = ScrollContainer.new()
	_left_scroll.custom_minimum_size = Vector2.ZERO
	_left_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_left_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_left_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_left_page.add_child(_left_scroll)

	_left_vbox = VBoxContainer.new()
	_left_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_left_vbox.add_theme_constant_override("separation", 6)
	_left_scroll.add_child(_left_vbox)

	# 2b. Stitched center book spine
	spread.add_child(BookSpineGutterControl.new())

	# 2c. Right page: Blueprint, Dual-Track Installments & Single Coral Action
	_right_page = PanelContainer.new()
	_right_page.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_right_page.custom_minimum_size = Vector2.ZERO
	_right_page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_right_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_right_page.add_theme_stylebox_override(
		"panel",
		UI.make_pixel_tile_style(Color("#FAF8F0"), Color("#D6D0C0"), Color("#FFFFFF"), 9)
	)
	spread.add_child(_right_page)

	var rv := VBoxContainer.new()
	rv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rv.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rv.add_theme_constant_override("separation", 6)
	_right_page.add_child(rv)

	_right_scroll = ScrollContainer.new()
	_right_scroll.custom_minimum_size = Vector2.ZERO
	_right_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_right_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_right_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rv.add_child(_right_scroll)

	_right_vbox = VBoxContainer.new()
	_right_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_right_vbox.add_theme_constant_override("separation", 6)
	_right_scroll.add_child(_right_vbox)

	_status_lbl = UI.make_label("", Color("#8F5E1E"), 12)
	_status_lbl.visible = false
	_status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rv.add_child(_status_lbl)

	var act_row := HBoxContainer.new()
	act_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	act_row.add_theme_constant_override("separation", 6)
	rv.add_child(act_row)

	_mode_toggle_btn = UI.PocketKeyButton.new("package", "切换投入方式", false, "normal", Vector2(78, 30), false, "交岛产")
	_mode_toggle_btn.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_mode_toggle_btn.pressed.connect(_on_toggle_mode_pressed)
	act_row.add_child(_mode_toggle_btn)

	_primary_cta_btn = UI.PocketKeyButton.new("coin", "向当前岛务项目投入", false, "coral", Vector2(148, 30), false, "投入风铃币")
	_primary_cta_btn.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_primary_cta_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_primary_cta_btn.pressed.connect(_on_primary_contribute_pressed)
	act_row.add_child(_primary_cta_btn)


func setup(p_game: Control) -> void:
	game = p_game


func _get_runtime() -> ValleyGameplayRuntime:
	if game == null:
		return null
	return game.get("gameplay_runtime") as ValleyGameplayRuntime


func _get_thumb_baker() -> UgcThumbnailBaker:
	if game == null:
		return null
	var wb: Variant = game.get("workbench")
	if wb != null and wb.get("thumb_baker") is UgcThumbnailBaker:
		var baker: UgcThumbnailBaker = wb.get("thumb_baker") as UgcThumbnailBaker
		if _bound_baker != baker:
			_bound_baker = baker
			if baker.has_signal("thumbnails_ready") and not baker.thumbnails_ready.is_connected(_on_thumbs_ready):
				baker.thumbnails_ready.connect(_on_thumbs_ready)
		return baker
	return null


func _on_thumbs_ready(_stats: Dictionary) -> void:
	if visible and not _is_refreshing:
		refresh()


func select_project(project_id: String) -> void:
	var pid := project_id.strip_edges().to_lower()
	if not pid.is_empty():
		_selected_project_id = pid
	_status_msg = ""
	refresh()


func adapt_to_viewport(win_sz: Vector2) -> void:
	var compact: bool = win_sz.x <= 760.0 or win_sz.y <= 480.0
	_is_compact = compact
	var max_hw: float = maxf(180.0, floorf((win_sz.x - 16.0) * 0.5))
	var max_hh: float = maxf(130.0, floorf((win_sz.y - 16.0) * 0.5))
	var half_w: float = minf(260.0 if compact else 290.0, max_hw)
	var half_h: float = minf(171.0 if compact else 210.0, max_hh)
	offset_left = -half_w
	offset_right = half_w
	offset_top = -half_h
	offset_bottom = half_h
	pivot_offset = Vector2(half_w, half_h)

	add_theme_stylebox_override("panel", UI.make_shell_style(false, 14, 10 if compact else 14, 8 if compact else 10))
	if _root_v != null:
		_root_v.add_theme_constant_override("separation", 5 if compact else 8)
	if _title_lbl != null:
		_title_lbl.add_theme_font_size_override("font_size", 12 if compact else 24)
	if _close_btn != null:
		_close_btn.custom_minimum_size = Vector2(54, 24) if compact else Vector2(68, 30)
		_close_btn.queue_redraw()
	if _left_page != null:
		_left_page.custom_minimum_size = Vector2(186, 0) if compact else Vector2(216, 0)
		_left_page.add_theme_stylebox_override(
			"panel",
			UI.make_pixel_tile_style(Color("#F4EDE3"), Color("#D6D0C0"), Color("#FFFDF8"), 5 if compact else 7)
		)
	if _right_page != null:
		_right_page.add_theme_stylebox_override(
			"panel",
			UI.make_pixel_tile_style(Color("#FAF8F0"), Color("#D6D0C0"), Color("#FFFFFF"), 6 if compact else 9)
		)
	if _left_vbox != null:
		_left_vbox.add_theme_constant_override("separation", 4 if compact else 6)
	if _mode_toggle_btn != null:
		_mode_toggle_btn.custom_minimum_size = Vector2(68, 26) if compact else Vector2(82, 30)
		_mode_toggle_btn.queue_redraw()
	if _primary_cta_btn != null:
		_primary_cta_btn.custom_minimum_size = Vector2(120, 26) if compact else Vector2(148, 30)
		_primary_cta_btn.queue_redraw()


func on_modal_opened(preferred_project_id: String = "") -> void:
	_status_msg = ""
	if not preferred_project_id.strip_edges().is_empty():
		_selected_project_id = preferred_project_id.strip_edges().to_lower()
	refresh()


func refresh() -> void:
	if _is_refreshing:
		return
	var rt: ValleyGameplayRuntime = _get_runtime()
	if rt == null or rt.island_projects == null:
		return
	_is_refreshing = true

	var projs: Array[Dictionary] = rt.island_projects.list_projects()
	var completed_cnt: int = int(rt.island_projects.get_completed_count())
	var coins_now: int = int(rt.economy.get_balance("player")) if rt.economy != null else 0
	var island_nm: String = String(rt.world_session.island_name).strip_edges() if rt.world_session != null else "MaiValley"
	if island_nm.is_empty():
		island_nm = "MaiValley"

	if _title_lbl != null:
		_title_lbl.text = "%s家园事务册" % (island_nm.left(4) if island_nm.length() > 4 else island_nm)
	if _count_lbl != null:
		_count_lbl.text = "已落成 %d / %d" % [completed_cnt, projs.size()]
	if _wallet_lbl != null:
		_wallet_lbl.text = "%d 币" % coins_now

	var baker: UgcThumbnailBaker = _get_thumb_baker()
	if baker != null:
		var bake_list: Array = []
		for pv in projs:
			bake_list.append({
				"definition_id": "proj_" + String(pv["project_id"]),
				"block_id": String(pv.get("preview_block_id", "prop_garden_bench")),
				"kind": "furniture",
				"variant": "default",
			})
		BackpackGridView.ensure_items_baked(baker, bake_list)

	# Ensure valid selection
	var sel_proj: Dictionary = rt.island_projects.get_project_view(_selected_project_id)
	if sel_proj.is_empty() and not projs.is_empty():
		sel_proj = projs[0]
		_selected_project_id = String(sel_proj["project_id"])

	# Auto-pick sensible mode when one track is already full
	var c_rem: int = int(sel_proj.get("coins_remaining", 0))
	var p_rem: int = int(sel_proj.get("produce_remaining", 0))
	if c_rem <= 0 and p_rem > 0:
		_action_mode = "produce"
	elif p_rem <= 0 and c_rem > 0:
		_action_mode = "coins"

	_rebuild_left_page(projs)
	_rebuild_right_page(sel_proj, rt, baker, coins_now)
	_is_refreshing = false


func _rebuild_left_page(projs: Array[Dictionary]) -> void:
	for ch in _left_vbox.get_children():
		_left_vbox.remove_child(ch)
		ch.queue_free()

	for pv in projs:
		var pid: String = String(pv["project_id"])
		var is_sel: bool = (pid == _selected_project_id)
		var is_done: bool = bool(pv.get("completed", false))
		var bg: Color = Color("#EDF4EB") if is_done else (Color("#FAF8F0") if is_sel else Color("#ECE2D4"))
		var bd: Color = Color("#8F7A60") if is_sel else (Color("#8FB094") if is_done else Color("#D6D0C0"))

		var card := PanelContainer.new()
		card.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		card.mouse_filter = Control.MOUSE_FILTER_STOP
		card.focus_mode = Control.FOCUS_ALL
		card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		card.custom_minimum_size = Vector2(0, 52 if _is_compact else 64)
		card.add_theme_stylebox_override(
			"panel",
			UI.make_pixel_tile_style(bg, bd, Color("#FFFFFF"), 4 if _is_compact else 5)
		)
		var cap_pid := pid
		card.gui_input.connect(func(ev: InputEvent) -> void:
			var click_ok: bool = ev is InputEventMouseButton and ev.pressed and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT
			var key_ok: bool = ev.is_action_pressed("ui_accept")
			if click_ok or key_ok:
				UI.play_sfx("tab", self)
				select_project(cap_pid)
		)

		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_theme_constant_override("separation", 5)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(row)

		# 3px sage vertical bookmark ribbon on selected card (strictly NOT Coral!)
		var strip := ColorRect.new()
		strip.custom_minimum_size = Vector2(3, 30 if _is_compact else 38)
		strip.color = Color("#7EA386") if is_sel else Color(0, 0, 0, 0)
		strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(strip)

		var ic := TextureRect.new()
		ic.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		ic.custom_minimum_size = Vector2(12, 12)
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ic.texture = UI.get_icon(String(pv.get("icon", "home")), Color("#4E7859") if is_done else UI.COL_LIGHT_TEXT, 12)
		ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(ic)

		var tv := VBoxContainer.new()
		tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tv.add_theme_constant_override("separation", 2)
		tv.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(tv)

		var t_lbl := UI.make_label(String(pv.get("title_zh", pid)), UI.COL_LIGHT_TEXT, 12)
		t_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		t_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tv.add_child(t_lbl)

		var sub_s := "已落成" if is_done else ("%d/%d币 · %d/%d物" % [
			int(pv["coins_paid"]), int(pv["target_coins"]),
			int(pv["produce_paid"]), int(pv["target_produce"])
		])
		var sub_lbl := UI.make_label(sub_s, Color("#4E7859") if is_done else UI.COL_LIGHT_DIM, 12)
		sub_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		sub_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tv.add_child(sub_lbl)

		if is_done:
			var chk := TextureRect.new()
			chk.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			chk.custom_minimum_size = Vector2(12, 12)
			chk.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			chk.texture = UI.get_icon("check", Color("#4E7859"), 12)
			chk.mouse_filter = Control.MOUSE_FILTER_IGNORE
			row.add_child(chk)

		_left_vbox.add_child(card)


func _rebuild_right_page(pv: Dictionary, rt: ValleyGameplayRuntime, baker: UgcThumbnailBaker, coins_now: int) -> void:
	for ch in _right_vbox.get_children():
		_right_vbox.remove_child(ch)
		ch.queue_free()

	if pv.is_empty():
		return

	var pid: String = String(pv["project_id"])
	var is_done: bool = bool(pv.get("completed", false))
	var c_paid: int = int(pv["coins_paid"])
	var c_tgt: int = int(pv["target_coins"])
	var c_rem: int = int(pv["coins_remaining"])
	var c_step: int = mini(int(pv["coin_step"]), c_rem)
	var p_paid: int = int(pv["produce_paid"])
	var p_tgt: int = int(pv["target_produce"])
	var p_rem: int = int(pv["produce_remaining"])

	# 1. Blueprint title header with baked 3D thumbnail
	var bh := HBoxContainer.new()
	bh.alignment = BoxContainer.ALIGNMENT_CENTER
	bh.add_theme_constant_override("separation", 8)
	_right_vbox.add_child(bh)

	var thumb_sz: int = 38 if _is_compact else 46
	var thumb_box := PanelContainer.new()
	thumb_box.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	thumb_box.custom_minimum_size = Vector2(thumb_sz, thumb_sz)
	thumb_box.add_theme_stylebox_override(
		"panel",
		UI.make_pixel_tile_style(Color("#F4EDE3"), Color("#D6D0C0"), Color("#FFFDF8"), 3)
	)
	bh.add_child(thumb_box)

	var art := BackpackGridView.ItemArtPreview.new(Vector2(thumb_sz - 6, thumb_sz - 6))
	art.set_item({
		"definition_id": "proj_" + pid,
		"block_id": String(pv.get("preview_block_id", "prop_garden_bench")),
		"kind": "furniture",
		"variant": "default",
	}, baker)
	thumb_box.add_child(art)

	var bv := VBoxContainer.new()
	bv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bv.add_theme_constant_override("separation", 2)
	bh.add_child(bv)

	var name_lbl := UI.make_label(String(pv["title_zh"]), UI.COL_LIGHT_TEXT, 12)
	bv.add_child(name_lbl)

	var desc_lbl := UI.make_label(String(pv["desc_zh"]), UI.COL_LIGHT_DIM, 12)
	desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	bv.add_child(desc_lbl)

	_right_vbox.add_child(DashedRuleControl.new())

	# 2. Track 1: Windbell Coins installment bar
	var c_row := HBoxContainer.new()
	c_row.alignment = BoxContainer.ALIGNMENT_CENTER
	c_row.add_theme_constant_override("separation", 5)
	_right_vbox.add_child(c_row)

	var c_ic := TextureRect.new()
	c_ic.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	c_ic.custom_minimum_size = Vector2(12, 12)
	c_ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	c_ic.texture = UI.get_icon("coin", Color("#B97E2E"), 12)
	c_row.add_child(c_ic)

	var c_t := UI.make_label("风铃币分期", UI.COL_LIGHT_TEXT, 12)
	c_t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c_row.add_child(c_t)

	var c_num := UI.make_label("%d / %d" % [c_paid, c_tgt], Color("#4E7859") if c_rem == 0 else Color("#8F5E1E"), 12)
	c_row.add_child(c_num)

	var bar_h: float = 12.0 if _is_compact else 14.0
	var c_bar := PixelInstallmentBarControl.new(Color("#E2A84B"), Color("#F4CA78"), bar_h)
	c_bar.set_progress(c_paid, c_tgt, int(pv.get("installments", 4)))
	_right_vbox.add_child(c_bar)

	# 3. Track 2: Island Produce bar
	var p_row := HBoxContainer.new()
	p_row.alignment = BoxContainer.ALIGNMENT_CENTER
	p_row.add_theme_constant_override("separation", 5)
	_right_vbox.add_child(p_row)

	var p_ic := TextureRect.new()
	p_ic.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	p_ic.custom_minimum_size = Vector2(12, 12)
	p_ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	p_ic.texture = UI.get_icon("package", Color("#4E7859"), 12)
	p_row.add_child(p_ic)

	var p_t := UI.make_label("岛产 · %s" % String(pv["produce_label_zh"]), UI.COL_LIGHT_TEXT, 12)
	p_t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p_t.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	p_row.add_child(p_t)

	var p_num := UI.make_label("%d / %d" % [p_paid, p_tgt], Color("#4E7859") if p_rem == 0 else UI.COL_LIGHT_TEXT, 12)
	p_row.add_child(p_num)

	var p_bar := PixelInstallmentBarControl.new(Color("#8AC795"), Color("#B5E2BE"), bar_h)
	p_bar.set_progress(p_paid, p_tgt, maxi(2, p_tgt))
	_right_vbox.add_child(p_bar)

	# 4. Eligible backpack produce summary OR completed bulletin notes!
	var elig_items: Array[Dictionary] = []
	if rt.world_session != null and rt.world_session.item_ledger != null:
		elig_items = rt.island_projects.find_eligible_produce_items(pid, "player", rt.world_session.item_ledger)

	if pid == "seaside_bulletin_board" and is_done:
		var notes: Array[Dictionary] = rt.island_projects.list_bulletin_notes(6)
		var bn_head := UI.make_label("海边布告栏留痕 (%d)" % notes.size(), UI.COL_LIGHT_DIM, 12)
		_right_vbox.add_child(bn_head)
		for bn in notes:
			var bn_line := UI.make_label("· %s：%s" % [String(bn.get("author_name", "岛上")), String(bn.get("text", ""))], UI.COL_LIGHT_TEXT, 12)
			bn_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_right_vbox.add_child(bn_line)
	elif not is_done:
		var hint_s := ""
		if _action_mode == "produce":
			if elig_items.is_empty():
				hint_s = "行囊里暂无可交付的%s（先去钓鱼、采摘或做道菜吧）" % String(pv["produce_label_zh"])
			else:
				hint_s = "将从行囊交付 1 份「%s」（共有 %d 份可用）" % [String(elig_items[0].get("title", "岛产")), elig_items.size()]
		else:
			hint_s = "本期投入 %d 风铃币，分次筹齐随时不限期" % c_step
		var h_lbl := UI.make_label(hint_s, UI.COL_LIGHT_DIM, 12)
		h_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_right_vbox.add_child(h_lbl)

	if _status_lbl != null:
		_status_lbl.visible = not _status_msg.is_empty()
		_status_lbl.text = _status_msg

	# 5. Bottom action row: strictly ONE Coral primary CTA!
	if _mode_toggle_btn != null and _primary_cta_btn != null:
		if is_done:
			_mode_toggle_btn.visible = false
			_primary_cta_btn.tone = "mint"
			_primary_cta_btn.icon_name = "check"
			_primary_cta_btn.display_label = "已在岛上落成"
			_primary_cta_btn.disabled = true
		else:
			var both_open: bool = (c_rem > 0 and p_rem > 0)
			_mode_toggle_btn.visible = both_open
			if both_open:
				_mode_toggle_btn.tone = "normal"
				_mode_toggle_btn.icon_name = "package" if _action_mode == "coins" else "coin"
				_mode_toggle_btn.display_label = "交岛产" if _action_mode == "coins" else "筹风铃币"
				_mode_toggle_btn.disabled = false
			if _action_mode == "produce":
				_primary_cta_btn.icon_name = "package"
				_primary_cta_btn.display_label = "交付岛产 (1份)"
				var can_give: bool = not elig_items.is_empty()
				_primary_cta_btn.tone = "coral" if can_give else "normal"
				_primary_cta_btn.disabled = not can_give
			else:
				_primary_cta_btn.icon_name = "coin"
				_primary_cta_btn.display_label = "投入 %d 币" % c_step
				var can_pay: bool = (c_step > 0 and coins_now >= c_step)
				_primary_cta_btn.tone = "coral" if can_pay else "normal"
				_primary_cta_btn.disabled = not can_pay
		_mode_toggle_btn.queue_redraw()
		_primary_cta_btn.queue_redraw()


func _on_toggle_mode_pressed() -> void:
	UI.play_sfx("tab", self)
	_status_msg = ""
	_action_mode = "produce" if _action_mode == "coins" else "coins"
	refresh()


func _on_primary_contribute_pressed() -> void:
	var rt: ValleyGameplayRuntime = _get_runtime()
	if rt == null or rt.island_projects == null:
		return
	var pv: Dictionary = rt.island_projects.get_project_view(_selected_project_id)
	if pv.is_empty() or bool(pv.get("completed", false)):
		return
	var res: Dictionary = {}
	if _action_mode == "produce":
		var elig: Array[Dictionary] = rt.island_projects.find_eligible_produce_items(_selected_project_id, "player", rt.world_session.item_ledger)
		if elig.is_empty():
			UI.play_sfx("tab", self)
			_status_msg = "行囊里暂无可交付的%s" % String(pv["produce_label_zh"])
			refresh()
			return
		var iid: String = String(elig[0].get("item_id", ""))
		res = rt.contribute_to_island_project_op(_selected_project_id, "player", 0, iid)
	else:
		var c_step: int = mini(int(pv["coin_step"]), int(pv["coins_remaining"]))
		res = rt.contribute_to_island_project_op(_selected_project_id, "player", c_step, "")

	if bool(res.get("ok", false)):
		UI.play_sfx("success", self)
		if bool(res.get("just_completed", false)):
			_status_msg = "「%s」已在岛上落成！" % String(pv["title_zh"])
		elif _action_mode == "produce":
			_status_msg = "已交付 1 份%s" % String(res.get("item_title", "岛产"))
		else:
			_status_msg = "已投入 %d 风铃币" % int(res.get("coins_contributed", 0))
		contributed.emit(_selected_project_id, res)
	else:
		UI.play_sfx("tab", self)
		_status_msg = String(res.get("reason_zh", "暂时无法投入"))
	refresh()
