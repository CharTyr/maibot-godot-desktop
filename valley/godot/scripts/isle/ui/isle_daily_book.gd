extends Control
## A read-only Millennium hardware journal of completed daily activities.
## The character Markdown profile remains editable separately in IsleProfileEditor.
const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const Key = preload("res://scripts/isle/ui/isle_millennium_button.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")

const ICONS := {
	"water": "water", "water_flower": "water", "water_crop": "water",
	"harvest": "leaf", "fish": "fish", "sell": "coin", "buy": "bag",
	"order": "package", "eat": "apple", "gift": "gift", "rest": "tea", "sleep": "moon",
	"awake": "sun", "craft": "hammer", "ugc_create": "hammer", "cooking": "cooking_pot",
	"manage": "shop", "partner_cabin": "shop", "store": "bag", "mail": "package",
	"plant": "leaf", "read": "book", "sit": "sofa", "place_item": "sofa",
	"wear_design": "sparkle", "renovation_draft": "hammer", "renovation_contribute": "coin",
	"stroll": "leaf", "view": "sun", "shop": "shop",
}
const SCOPE_MODES: Array[String] = ["clover", "starter_uchi", "all"]
const SCOPE_LABELS := {"clover": "主角", "starter_uchi": "搭档", "all": "全部"}
const MODE_META := {
	"awake": {"label": "醒着", "bg": Color("#EDF6EE"), "bd": Color("#88C499"), "fg": Color("#26754B"), "led": Color("#4FD07A"), "hi": Color("#D8FFE4")},
	"rest": {"label": "休息中", "bg": Color("#FAF3DF"), "bd": Color("#DFB553"), "fg": Color("#7A591E"), "led": Color("#E6B84C"), "hi": Color("#FFF7CC")},
	"sleep": {"label": "睡梦中", "bg": Color("#ECF0F8"), "bd": Color("#9FB1D4"), "fg": Color("#42567A"), "led": Color("#7C9CD6"), "hi": Color("#E6F0FF")},
}

var close := Key.new("close", "合上", "normal", Vector2(28, 26), true)
var prev := Key.new("chevron_left", "上一页", "normal", Vector2(28, 26), true)
var next := Key.new("chevron_right", "下一页", "normal", Vector2(28, 26), true)
var scope_btn := Key.new("users", "切换查看对象", "normal", Vector2(74, 28), false, "主角")
var nap := Key.new("tea", "休息", "mint", Vector2(82, 28), false, "休息")
var sleep := Key.new("moon", "睡觉", "normal", Vector2(82, 28), false, "睡觉")
var scope_idx: int = 0
var kernel: Node
var card: Rect2
var page := 0
var per_page := 6
var records: Array = []
var cached := {}
var last_serial := -1

var _ui_tier: int = M.TIER_DESKTOP
var _header_h: float = 40.0
var _kpi_rect: Rect2 = Rect2()
var _paper_rect: Rect2 = Rect2()
var _row_h: float = 28.0
var _page_lcd_rect: Rect2 = Rect2()


func _init() -> void:
	hide()
	for button in [close, prev, next, scope_btn, nap, sleep]:
		add_child(button)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	close.pressed.connect(_request_close)
	prev.pressed.connect(func() -> void: _turn(-1))
	next.pressed.connect(func() -> void: _turn(1))
	scope_btn.pressed.connect(_cycle_scope)
	nap.pressed.connect(func() -> void:
		if kernel == null or kernel.villagers == null or kernel.villagers.life == null:
			return
		_rest("rest" if kernel.villagers.life.mode == "awake" else "awake")
	)
	sleep.pressed.connect(func() -> void: _rest("sleep"))
	resized.connect(_layout)


func open(k: Node) -> void:
	kernel = k
	page = 0
	show()
	_refresh()
	IsleMotionScript.animate_modal_open(self, 0.165)
	ValleyPocketUiTheme.play_sfx("open", self)


func _request_close() -> void:
	if not visible:
		return
	ValleyPocketUiTheme.play_sfx("close", self)
	IsleMotionScript.animate_modal_close(self)


func _rest(mode: String) -> void:
	if kernel == null or kernel.hero_life == null:
		return
	var res: Dictionary = kernel.hero_life.request_rest(kernel, mode)
	if res.ok:
		hide()
	else:
		kernel.ui_root.show_toast("现在不方便休息")


func _process(_delta: float) -> void:
	if visible and kernel != null and kernel.villagers != null and kernel.villagers.life != null:
		if cached != kernel.villagers.life.body() or last_serial != kernel.villagers.life.serial:
			_refresh()


func _current_scope() -> String:
	return SCOPE_MODES[posmod(scope_idx, SCOPE_MODES.size())]


func _cycle_scope() -> void:
	scope_idx = posmod(scope_idx + 1, SCOPE_MODES.size())
	page = 0
	ValleyPocketUiTheme.play_sfx("tab", self)
	_refresh()


func _refresh() -> void:
	if kernel == null or kernel.villagers == null or kernel.villagers.life == null:
		return
	last_serial = kernel.villagers.life.serial
	var sc := _current_scope()
	records = kernel.villagers.life.recent("" if sc == "all" else sc)
	cached = kernel.villagers.life.body()
	_layout()


func _turn(step: int) -> void:
	var pages := maxi(1, ceili(float(records.size()) / float(maxi(1, per_page))))
	var nxt := clampi(page + step, 0, pages - 1)
	if nxt != page:
		page = nxt
		ValleyPocketUiTheme.play_sfx("tab", self)
		_layout()


func _layout() -> void:
	if not visible or size.x < 10.0 or size.y < 10.0:
		return
	_ui_tier = M.ui_tier(size)
	var is_desk := (_ui_tier == M.TIER_DESKTOP)
	var is_tiny := (_ui_tier == M.TIER_TINY)
	var target_w := 564.0 if not is_tiny else 516.0
	var target_h := 378.0 if is_desk else 336.0
	var sz := Vector2(minf(size.x - 16.0, target_w), minf(size.y - 16.0, target_h))
	card = Rect2(((size - sz) * 0.5).round(), sz)

	var pad := M.SP_16 if is_desk else M.SP_12
	_header_h = 44.0 if is_desk else 36.0
	var kpi_h := 36.0 if is_desk else 32.0
	var footer_h := M.H_KEY_MD if is_desk else M.H_KEY_SM
	var kpi_y := roundf(card.position.y + _header_h + M.SP_8)
	_kpi_rect = Rect2(roundf(card.position.x + pad), kpi_y, roundf(card.size.x - pad * 2.0), kpi_h)
	var paper_y := roundf(_kpi_rect.end.y + (M.SP_12 if is_desk else M.SP_8))
	var footer_y := roundf(card.end.y - pad - footer_h)
	var paper_h := maxf(76.0, footer_y - paper_y - (M.SP_12 if is_desk else M.SP_8))
	_paper_rect = Rect2(roundf(card.position.x + pad), paper_y, roundf(card.size.x - pad * 2.0), paper_h)

	_row_h = 28.0 if is_desk else 24.0
	per_page = maxi(1, int(floorf((paper_h - M.SP_12) / _row_h)))
	var pages := maxi(1, ceili(float(records.size()) / float(per_page)))
	page = clampi(page, 0, pages - 1)

	var close_sz := Vector2(28.0, 28.0) if is_desk else Vector2(24.0, 24.0)
	close.set_key_size(close_sz)
	close.position = Vector2(roundf(card.end.x - pad - close_sz.x), roundf(card.position.y + (_header_h - close_sz.y) * 0.5))

	# Footer Group A: Pagination ([◀] 4px [1/2] 4px [▶])
	var nav_w := 28.0 if is_desk else 24.0
	var mid_w := 56.0 if is_desk else 48.0
	prev.set_key_size(Vector2(nav_w, footer_h))
	next.set_key_size(Vector2(nav_w, footer_h))
	prev.position = Vector2(roundf(card.position.x + pad), footer_y)
	_page_lcd_rect = Rect2(prev.position.x + nav_w + M.SP_4, footer_y + 1.0, mid_w, footer_h - 2.0)
	next.position = Vector2(_page_lcd_rect.end.x + M.SP_4, footer_y)
	prev.disabled = page <= 0
	next.disabled = (page + 1) * per_page >= records.size()

	# Footer Group B: Scope Filter ([主角/搭档/全部]), separated by 12/16px inter-group gap from Pagination!
	var sc_now := _current_scope()
	var sc_w := 76.0 if is_desk else 68.0
	scope_btn.set_key_size(Vector2(sc_w, footer_h))
	scope_btn.position = Vector2(roundf(next.position.x + nav_w + (M.SP_16 if is_desk else M.SP_12)), footer_y)
	scope_btn.display_label = String(SCOPE_LABELS.get(sc_now, "主角"))
	scope_btn.queue_redraw()

	# Footer Group C: Rest Actions ([休息] 8px [睡觉]) anchored right
	var cur_mode := String(cached.get("mode", "awake"))
	var act_w := 84.0 if is_desk else 76.0
	sleep.visible = cur_mode == "awake"
	sleep.set_key_size(Vector2(act_w, footer_h))
	nap.set_key_size(Vector2(act_w, footer_h))
	sleep.position = Vector2(roundf(card.end.x - pad - act_w), footer_y)
	nap.position = Vector2(roundf(sleep.position.x - (act_w + M.SP_8 if sleep.visible else 0.0)), footer_y)
	nap.display_label = String({"awake": "休息", "rest": "起身", "sleep": "唤醒"}.get(cur_mode, "休息"))
	nap.icon_name = "tea" if sleep.visible else "sun"
	nap.tooltip_text = nap.display_label
	nap.queue_redraw()
	sleep.queue_redraw()
	prev.queue_redraw()
	next.queue_redraw()
	close.queue_redraw()
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_turn(1)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_turn(-1)
		elif mb.button_index == MOUSE_BUTTON_RIGHT or (mb.button_index == MOUSE_BUTTON_LEFT and not card.has_point(mb.position)):
			_request_close()
		accept_event()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		var kc := (event as InputEventKey).keycode
		if kc == KEY_LEFT or kc == KEY_A:
			_turn(-1)
			get_viewport().set_input_as_handled()
		elif kc == KEY_RIGHT or kc == KEY_D:
			_turn(1)
			get_viewport().set_input_as_handled()


func _draw() -> void:
	if not visible:
		return
	var f := M.get_body_font()
	if f == null:
		return

	draw_rect(Rect2(Vector2.ZERO, size), M.COL_BACKDROP, true)
	M.draw_chassis(self, card, true, M.COL_PANEL)

	var is_desk := (_ui_tier == M.TIER_DESKTOP)
	var pad := M.SP_16 if is_desk else M.SP_12
	var cur_mode := String(cached.get("mode", "awake"))
	var meta: Dictionary = MODE_META.get(cur_mode, MODE_META["awake"]) as Dictionary
	var st_lbl := String(meta["label"])
	var st_w := roundf(M.measure_text_px(st_lbl, 12) + 28.0)
	var st_h := 22.0 if is_desk else 20.0
	var st_r := Rect2(roundf(close.position.x - 8.0 - st_w), roundf(card.position.y + (_header_h - st_h) * 0.5), st_w, st_h)

	# Header: Rainbow emblem + status icon + character status title + engraved groove
	var hx := roundf(card.position.x + pad)
	var y_mid := roundf(card.position.y + _header_h * 0.5)
	var eh := 12.0 if is_desk else 10.0
	var ew := M.draw_rainbow_emblem(self, Vector2(hx, roundf(y_mid - (eh + 2.0) * 0.5)), eh)
	hx += ew + 7.0
	var b_ic := M.get_duotone_icon("status_heart", 12, false)
	if b_ic != null:
		draw_texture(b_ic, Vector2(hx, roundf(y_mid - 6.0)))
		hx += 17.0
	var pname: String = String(kernel.onboarding.player_name).strip_edges() if (kernel != null and kernel.onboarding != null) else ""
	if pname.is_empty():
		pname = "主角"
	var partner_nm: String = String(kernel.db.get_npc_name("starter_uchi")).strip_edges() if (kernel != null and kernel.get("db") != null) else ""
	if partner_nm.is_empty():
		partner_nm = "搭档"
	var sc_draw := _current_scope()
	var title := "%s的状态" % pname if sc_draw == "clover" else ("%s的状态" % partner_nm if sc_draw == "starter_uchi" else "共同状态")
	var title_w := maxf(48.0, st_r.position.x - hx - 8.0)
	M.draw_text(self, f, Vector2(hx, M.text_baseline_y(card.position.y, _header_h, 12)), M.fit_text_px(title, title_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)

	# Status LED pill right of title
	M._draw_round_box(self, st_r, meta["bg"] as Color, meta["bd"] as Color, 1, 10)
	M.draw_colored_led(self, Vector2(st_r.position.x + 7.0, roundf(st_r.position.y + (st_h - 6.0) * 0.5)), true, meta["led"] as Color, meta["hi"] as Color)
	M.draw_text(self, f, Vector2(st_r.position.x + 17.0, M.text_baseline_y(st_r.position.y, st_h, 12)), st_lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, meta["fg"] as Color)
	M.draw_engraved_groove(self, card.position.x + pad, roundf(card.position.y + _header_h), card.size.x - pad * 2.0)

	# Two Cozy Hardware Vital KPI Cards (Fullness & Energy w/ 10-segment LCD meters)
	var k_gap := M.SP_12 if is_desk else M.SP_8
	var half_w := floorf((_kpi_rect.size.x - k_gap) * 0.5)
	for i in range(2):
		var kr := Rect2(roundf(_kpi_rect.position.x + float(i) * (half_w + k_gap)), _kpi_rect.position.y, half_w, _kpi_rect.size.y)
		M.draw_cozy_card(self, kr, Color("#F8F4E7"), Color("#D6CCB6"), Color("#DDD5C4"), 3.0)
		var val := clampi(roundi(float(cached.get("fullness", 100.0) if i == 0 else cached.get("energy", 100.0))), 0, 100)
		var ic_name := "apple" if i == 0 else "sparkle"
		var ic := M.get_duotone_icon(ic_name, 12, false)
		var kx := kr.position.x + 8.0
		if ic != null:
			draw_texture(ic, Vector2(kx, roundf(kr.position.y + (kr.size.y - 12.0) * 0.5)))
			kx += 16.0
		var lbl := "饱腹" if i == 0 else "精力"
		M.draw_text(self, f, Vector2(kx, M.text_baseline_y(kr.position.y, kr.size.y, 12)), lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
		var val_s := "%d" % val
		var val_w := 28.0
		var meter_x := kx + 32.0
		var meter_w := maxf(36.0, kr.end.x - val_w - 10.0 - meter_x)
		var meter_h := 11.0 if is_desk else 10.0
		var fill_c := Color("#E48050") if i == 0 else M.COL_METER
		if val <= 25:
			fill_c = M.COL_DANGER
		M.draw_segmented_meter(self, Rect2(meter_x, roundf(kr.position.y + (kr.size.y - meter_h) * 0.5), meter_w, meter_h), float(val) / 100.0, 10, fill_c)
		M.draw_text(self, f, Vector2(kr.end.x - val_w - 6.0, M.text_baseline_y(kr.position.y, kr.size.y, 12)), val_s, HORIZONTAL_ALIGNMENT_RIGHT, val_w, 12, M.COL_INK_DEEP)

	# Recessed Dot-Matrix LCD Status & Activity Feed
	M.draw_lcd_screen(self, _paper_rect, false, true)
	if records.is_empty():
		M.draw_empty_state(self, _paper_rect, "status_heart", "今天还没有新动态", "散步、采摘、下厨或小憩都会记录在这里")
	else:
		var count := mini(per_page, records.size() - page * per_page)
		var stamp_w := 98.0 if is_desk else 90.0
		var row_pad := 10.0
		for i in range(count):
			var e: Dictionary = records[page * per_page + i] as Dictionary
			var ry := roundf(_paper_rect.position.y + 6.0 + float(i) * _row_h)
			var row_r := Rect2(_paper_rect.position.x + 6.0, ry, _paper_rect.size.x - 12.0, _row_h)
			if (i % 2) == 1:
				draw_rect(row_r, Color("#F4EFE0", 0.55), true)
			if i > 0:
				M.draw_hairline(self, _paper_rect.position.x + 10.0, ry, _paper_rect.size.x - 20.0, false, Color("#E7DFCC"))
			var base_y := M.text_baseline_y(ry, _row_h, 12)
			var stamp_s := String(e.get("stamp", ""))
			M.draw_text(self, f, Vector2(_paper_rect.position.x + row_pad, base_y), M.fit_text_px(stamp_s, stamp_w - 4.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
			var ic_k := String(ICONS.get(String(e.get("kind", "")), "book"))
			var e_ic := M.get_duotone_icon(ic_k, 12, false)
			var ic_x := _paper_rect.position.x + row_pad + stamp_w + 2.0
			if e_ic != null:
				draw_texture(e_ic, Vector2(ic_x, roundf(ry + (_row_h - 12.0) * 0.5)))
			var sum_x := ic_x + 18.0
			var sum_w := _paper_rect.end.x - sum_x - row_pad
			var sum_txt := String(e.get("summary", ""))
			if sc_draw == "all":
				var parts: Array = e.get("participants", []) as Array if e.get("participants") is Array else []
				if "starter_uchi" in parts and not ("clover" in parts):
					sum_txt = "%s · %s" % [partner_nm, sum_txt]
				elif "clover" in parts and not ("starter_uchi" in parts):
					sum_txt = "%s · %s" % [pname, sum_txt]
			M.draw_text(self, f, Vector2(sum_x, base_y), M.fit_text_px(sum_txt, sum_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)

	# Unified Recessed LCD Page Indicator between Prev & Next keycaps
	var pages := maxi(1, ceili(float(records.size()) / float(maxi(1, per_page))))
	M.draw_lcd_screen(self, _page_lcd_rect, false, false)
	M.draw_text(self, f, Vector2(_page_lcd_rect.position.x, M.text_baseline_y(_page_lcd_rect.position.y, _page_lcd_rect.size.y, 12)), "%d / %d" % [page + 1, pages], HORIZONTAL_ALIGNMENT_CENTER, _page_lcd_rect.size.x, 12, M.COL_SCREEN_INK)
	var hint_x := scope_btn.position.x + scope_btn.size.x + 10.0
	var hint_w := nap.position.x - hint_x - 10.0
	if hint_w >= 64.0:
		var rest_hint := "实时恢复精力" if cur_mode == "awake" else "恢复中 · 顶部可随时唤醒"
		M.draw_text(self, f, Vector2(hint_x, M.text_baseline_y(_page_lcd_rect.position.y, _page_lcd_rect.size.y, 12)), M.fit_text_px(rest_hint, hint_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
