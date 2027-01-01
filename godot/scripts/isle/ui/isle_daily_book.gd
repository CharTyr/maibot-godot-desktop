extends Control
## A read-only Millennium hardware journal of completed daily activities.
## The character Markdown profile remains editable separately in IsleProfileEditor.
const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const Key = preload("res://scripts/isle/ui/isle_millennium_button.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")

const ICONS := {
	"water": "water", "water_flower": "water", "water_crop": "water",
	"harvest": "leaf", "pickup": "leaf", "fish": "fish", "sell": "coin", "buy": "bag",
	"order": "package", "eat": "apple", "gift": "gift", "rest": "tea", "sleep": "moon",
	"awake": "sun", "craft": "hammer", "ugc_create": "hammer", "cooking": "cooking_pot",
	"manage": "shop", "partner_cabin": "shop", "store": "bag", "mail": "package",
	"plant": "leaf", "read": "book", "sit": "sofa", "place_item": "sofa",
	"wear_design": "sparkle", "renovation_draft": "hammer", "renovation_contribute": "coin",
	"stroll": "leaf", "view": "sun", "shop": "shop",
	# MV-16: memorable first catches & Mystery Tours + G1/G2/G4 icons (verified in atlas / theme)
	"bug": "butterfly", "sea": "snorkel", "tour": "plane", "life_marks": "stamp",
	"focus": "clock", "dine": "cooking_pot", "photo": "camera", "keepsake": "star",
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
var co_focus_btn := Key.new("sparkle", "切换番茄专注静心陪伴", "mint", Vector2(78, 24), false, "陪伴开")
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
var is_open: bool = false
var _closing: bool = false
var _cached_full_i: int = -1
var _cached_ener_i: int = -1
var _cached_mode: String = ""
var _cached_nh_mode: String = ""
var _cached_scope: String = ""
var _cached_focus_active: bool = false
var _cached_focus_rem: int = -1
var _cached_co_presence: bool = true

var _ui_tier: int = M.TIER_DESKTOP
var _header_h: float = 40.0
var _kpi_rect: Rect2 = Rect2()
var _focus_rect: Rect2 = Rect2()
var _paper_rect: Rect2 = Rect2()
var _row_h: float = 28.0
var _page_lcd_rect: Rect2 = Rect2()


func _init() -> void:
	hide()
	for button in [close, prev, next, scope_btn, co_focus_btn, nap, sleep]:
		add_child(button)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_process(false)
	close.pressed.connect(_request_close)
	prev.pressed.connect(func() -> void: _turn(-1))
	next.pressed.connect(func() -> void: _turn(1))
	scope_btn.pressed.connect(_cycle_scope)
	co_focus_btn.pressed.connect(_toggle_focus_co_presence)
	nap.pressed.connect(func() -> void:
		if not is_open or _closing:
			return
		var sc_p := _current_scope()
		if _is_non_hero_scope(sc_p):
			_wake_non_hero(sc_p)
			return
		if kernel == null or kernel.villagers == null or kernel.villagers.life == null:
			return
		_rest("rest" if kernel.villagers.life.mode == "awake" else "awake")
	)
	sleep.pressed.connect(func() -> void:
		if not is_open or _closing or _is_non_hero_scope(_current_scope()):
			return
		_rest("sleep")
	)
	resized.connect(_layout)


func open(k: Node, initial_scope: String = "") -> void:
	kernel = k
	page = 0
	is_open = true
	_closing = false
	last_serial = -1
	_cached_scope = ""
	var target_sc := initial_scope.strip_edges().to_lower()
	if target_sc.is_empty() and kernel != null and is_instance_valid(kernel):
		if kernel.has_method("get_controlled_cid"):
			target_sc = String(kernel.call("get_controlled_cid")).strip_edges().to_lower()
		elif kernel.get("controlled_cid") != null:
			target_sc = String(kernel.get("controlled_cid")).strip_edges().to_lower()
		if target_sc.is_empty():
			if kernel.has_method("get_view_cid"):
				target_sc = String(kernel.call("get_view_cid")).strip_edges().to_lower()
			elif kernel.get("view_cid") != null:
				target_sc = String(kernel.get("view_cid")).strip_edges().to_lower()
	if not target_sc.is_empty():
		var modes_open := _scope_modes()
		var idx_open := modes_open.find(target_sc)
		if idx_open >= 0:
			scope_idx = idx_open
	show()
	_refresh(true)
	set_process(DisplayServer.get_name() != "headless")
	IsleMotionScript.animate_modal_open(self, IsleMotionScript.MODAL_COMPACT_OPEN_DUR_S)
	ValleyPocketUiTheme.play_sfx("open", self)


func close_immediate() -> void:
	is_open = false
	_closing = false
	set_process(false)
	IsleMotionScript.cancel_motion(self, true, false)
	hide()


func _request_close() -> void:
	if not is_open or _closing:
		return
	is_open = false
	_closing = true
	set_process(false)
	ValleyPocketUiTheme.play_sfx("close", self)
	IsleMotionScript.animate_modal_close(self, func() -> void:
		_closing = false
	)


func _rest(mode: String) -> void:
	if kernel == null or kernel.hero_life == null:
		return
	var res: Dictionary = kernel.hero_life.request_rest(kernel, mode)
	if res.ok:
		close_immediate()
	else:
		kernel.ui_root.show_toast("现在不方便休息")


func _resident_body_vitals(cid: String) -> Dictionary:
	if _is_non_hero_scope(cid) and kernel != null and is_instance_valid(kernel) and kernel.has_method("get_resident_body"):
		var bd: Variant = kernel.call("get_resident_body", cid)
		if bd != null:
			return {
				"fullness": clampi(roundi(float(bd.get("fullness"))), 0, 100),
				"energy": clampi(roundi(float(bd.get("energy"))), 0, 100),
				"mode": String(bd.get("mode")),
				"home_rest": bool(bd.get("home_rest")),
			}
	if kernel != null and is_instance_valid(kernel) and kernel.villagers != null and kernel.villagers.life != null:
		var life_v: Variant = kernel.villagers.life
		return {
			"fullness": clampi(roundi(float(life_v.fullness)), 0, 100),
			"energy": clampi(roundi(float(life_v.energy)), 0, 100),
			"mode": String(life_v.mode),
			"home_rest": bool(life_v.home_rest),
		}
	return {"fullness": 100, "energy": 100, "mode": "awake", "home_rest": false}


func _resident_body_mode(cid: String) -> String:
	if not _is_non_hero_scope(cid):
		return String(cached.get("mode", "awake"))
	return String(_resident_body_vitals(cid).get("mode", "awake"))


func _wake_non_hero(cid: String) -> void:
	if kernel == null or not is_instance_valid(kernel) or not _is_non_hero_scope(cid):
		return
	if _resident_body_mode(cid) == "awake":
		_refresh(false)
		return
	var res: Dictionary = {}
	if kernel.has_method("wake_resident"):
		res = kernel.call("wake_resident", cid, "player") as Dictionary
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("confirm", self)
		if kernel.get("ui_root") != null:
			kernel.ui_root.show_toast("已唤醒%s" % _resident_name_for(cid))
		_refresh(true)
		close_immediate()
	elif kernel.get("ui_root") != null:
		kernel.ui_root.show_toast("现在不方便唤醒")


func _toggle_focus_co_presence() -> void:
	if not is_open or _closing or kernel == null or kernel.get("nook_miles") == null:
		return
	var nm: Variant = kernel.nook_miles
	if not nm.has_method("toggle_focus_co_presence"):
		return
	var sess: Variant = kernel.get("session")
	if sess != null and sess.has_method("commit_op") and not bool(sess.get("read_only")) and not bool(sess.get("commit_unknown_locked")):
		sess.call("commit_op", "player", "toggle_focus_co_presence", func() -> Dictionary:
			var next_cp := bool(nm.call("toggle_focus_co_presence"))
			return {"ok": true, "focus_co_presence": next_cp}
		, "", {}, true)
	else:
		nm.call("toggle_focus_co_presence")
	if kernel.get("autonomy") != null and kernel.autonomy.has_method("set_co_focus_serene"):
		kernel.autonomy.call("set_co_focus_serene", bool(nm.get("focus_active")) and bool(nm.get("focus_co_presence")))
	ValleyPocketUiTheme.play_sfx("tab", self)
	_refresh(false)


func _process(_delta: float) -> void:
	if not is_open or _closing or not visible:
		set_process(false)
		return
	if kernel == null or kernel.villagers == null or kernel.villagers.life == null:
		return
	var life: Variant = kernel.villagers.life
	var cur_serial := int(life.serial)
	var sc_p := _current_scope()
	var vit_p := _resident_body_vitals(sc_p)
	var full_i := int(vit_p.get("fullness", 100))
	var ener_i := int(vit_p.get("energy", 100))
	var mode_s := String(life.mode)
	var nh_mode_s := _resident_body_mode(sc_p)
	var nm: Variant = kernel.get("nook_miles")
	var f_act := nm != null and bool(nm.get("focus_active"))
	var f_rem := int(nm.call("get_focus_remaining_sec")) if (nm != null and nm.has_method("get_focus_remaining_sec")) else 0
	var f_cp := bool(nm.get("focus_co_presence")) if nm != null else true
	if cur_serial != last_serial:
		_refresh(true)
	elif full_i != _cached_full_i or ener_i != _cached_ener_i or mode_s != _cached_mode or nh_mode_s != _cached_nh_mode or f_act != _cached_focus_active or f_rem != _cached_focus_rem or f_cp != _cached_co_presence:
		_refresh(false)


func _scope_modes() -> Array[String]:
	var out: Array[String] = []
	if kernel != null and is_instance_valid(kernel) and kernel.has_method("list_resident_ids"):
		for v in kernel.call("list_resident_ids"):
			var s := String(v).strip_edges().to_lower()
			if not s.is_empty() and not out.has(s):
				out.append(s)
	if out.is_empty():
		out = ["clover", "starter_uchi"]
	out.append("all")
	return out


func _is_non_hero_scope(sc: String) -> bool:
	return sc != "clover" and sc != "all"


func _is_manager_scope(sc: String) -> bool:
	if kernel != null and is_instance_valid(kernel) and kernel.has_method("is_shop_manager"):
		return bool(kernel.call("is_shop_manager", sc))
	return sc == "starter_uchi"


func _resident_name_for(cid: String) -> String:
	if kernel != null and is_instance_valid(kernel) and kernel.has_method("get_resident_display_name"):
		var knm := String(kernel.call("get_resident_display_name", cid)).strip_edges()
		if not knm.is_empty():
			return knm
	if cid == "clover":
		var pn: String = String(kernel.onboarding.player_name).strip_edges() if (kernel != null and kernel.onboarding != null) else ""
		return pn if not pn.is_empty() else "主角"
	var pnm: String = String(kernel.db.get_npc_name(cid)).strip_edges() if (kernel != null and kernel.get("db") != null) else ""
	return pnm if not pnm.is_empty() else ("搭档" if cid == "starter_uchi" else cid)


func _current_scope() -> String:
	var modes := _scope_modes()
	return modes[posmod(scope_idx, modes.size())]


func _cycle_scope() -> void:
	var modes := _scope_modes()
	scope_idx = posmod(scope_idx + 1, modes.size())
	page = 0
	ValleyPocketUiTheme.play_sfx("tab", self)
	_refresh(true)


func _refresh(reload_records: bool = true) -> void:
	if kernel == null or kernel.villagers == null or kernel.villagers.life == null:
		return
	var life: Variant = kernel.villagers.life
	var sc := _current_scope()
	if reload_records or last_serial != int(life.serial) or _cached_scope != sc:
		last_serial = int(life.serial)
		_cached_scope = sc
		records = life.recent("" if sc == "all" else sc)
	var vit_r := _resident_body_vitals(sc)
	_cached_full_i = int(vit_r.get("fullness", 100))
	_cached_ener_i = int(vit_r.get("energy", 100))
	_cached_mode = String(life.mode)
	_cached_nh_mode = _resident_body_mode(sc)
	var nm_r: Variant = kernel.get("nook_miles")
	_cached_focus_active = nm_r != null and bool(nm_r.get("focus_active"))
	_cached_focus_rem = int(nm_r.call("get_focus_remaining_sec")) if (nm_r != null and nm_r.has_method("get_focus_remaining_sec")) else 0
	_cached_co_presence = bool(nm_r.get("focus_co_presence")) if nm_r != null else true
	cached = {
		"fullness": _cached_full_i,
		"energy": _cached_ener_i,
		"mode": _cached_mode,
		"home_rest": bool(vit_r.get("home_rest", false)),
	}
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
	var sc_now := _current_scope()
	var is_nh_layout := _is_non_hero_scope(sc_now)
	var show_focus_strip := (not is_nh_layout) and (kernel != null and kernel.get("nook_miles") != null)
	var show_sub_strip := show_focus_strip or is_nh_layout
	var focus_h := (32.0 if is_desk else 28.0) if show_sub_strip else 0.0
	if show_sub_strip:
		_focus_rect = Rect2(roundf(card.position.x + pad), roundf(_kpi_rect.end.y + M.SP_8), roundf(card.size.x - pad * 2.0), focus_h)
	else:
		_focus_rect = Rect2()
	var paper_top := _focus_rect.end.y if show_sub_strip else _kpi_rect.end.y
	var paper_y := roundf(paper_top + (M.SP_8 if show_sub_strip else (M.SP_12 if is_desk else M.SP_8)))
	var footer_y := roundf(card.end.y - pad - footer_h)
	var paper_h := maxf(76.0, footer_y - paper_y - (M.SP_12 if is_desk else M.SP_8))
	_paper_rect = Rect2(roundf(card.position.x + pad), paper_y, roundf(card.size.x - pad * 2.0), paper_h)

	co_focus_btn.visible = show_focus_strip
	if show_focus_strip:
		var cf_btn_w := 80.0 if is_desk else 72.0
		var cf_btn_h := 24.0 if is_desk else 22.0
		co_focus_btn.set_key_size(Vector2(cf_btn_w, cf_btn_h))
		co_focus_btn.position = Vector2(roundf(_focus_rect.end.x - cf_btn_w - 6.0), roundf(_focus_rect.position.y + (_focus_rect.size.y - cf_btn_h) * 0.5))
		co_focus_btn.display_label = "陪伴开" if _cached_co_presence else "陪伴关"
		co_focus_btn.tone = "mint" if _cached_co_presence else "normal"
		co_focus_btn.icon_name = "sparkle" if _cached_co_presence else "clock"
		co_focus_btn.queue_redraw()

	_row_h = 28.0 if is_desk else 24.0
	per_page = maxi(1, int(floorf((paper_h - M.SP_12) / _row_h)))
	var pages := maxi(1, ceili(float(records.size()) / float(per_page)))
	page = clampi(page, 0, pages - 1)

	var close_sz := Vector2(28.0, 28.0) if is_desk else Vector2(24.0, 24.0)
	close.set_key_size(close_sz)
	close.position = Vector2(roundf(card.end.x - pad - close_sz.x), roundf(card.position.y + (_header_h - close_sz.y) * 0.5))

	# Footer Group A: Pagination ([◀] 4px [1/2] 4px [▶]) — hidden when only 1 page exists
	var show_pages := pages > 1
	var nav_w := 28.0 if is_desk else 24.0
	var mid_w := 56.0 if is_desk else 48.0
	prev.visible = show_pages
	next.visible = show_pages
	if show_pages:
		prev.set_key_size(Vector2(nav_w, footer_h))
		next.set_key_size(Vector2(nav_w, footer_h))
		prev.position = Vector2(roundf(card.position.x + pad), footer_y)
		_page_lcd_rect = Rect2(prev.position.x + nav_w + M.SP_4, footer_y + 1.0, mid_w, footer_h - 2.0)
		next.position = Vector2(_page_lcd_rect.end.x + M.SP_4, footer_y)
		prev.disabled = page <= 0
		next.disabled = (page + 1) * per_page >= records.size()
	else:
		_page_lcd_rect = Rect2()

	# Footer Group C: Hero Rest Actions ([休息] 8px [睡觉]) OR Non-Hero Wake Action ([唤醒]) anchored right
	var cur_mode := String(cached.get("mode", "awake"))
	var is_nh_now := _is_non_hero_scope(sc_now)
	var nh_mode_now := _resident_body_mode(sc_now) if is_nh_now else "awake"
	var show_hero_rest := not is_nh_now
	var show_nh_wake := is_nh_now and nh_mode_now != "awake"
	var act_w := 84.0 if is_desk else 76.0
	sleep.visible = show_hero_rest and cur_mode == "awake"
	nap.visible = show_hero_rest or show_nh_wake
	sleep.set_key_size(Vector2(act_w, footer_h))
	nap.set_key_size(Vector2(act_w, footer_h))
	sleep.position = Vector2(roundf(card.end.x - pad - act_w), footer_y)
	nap.position = Vector2(roundf(sleep.position.x - (act_w + M.SP_8 if sleep.visible else 0.0)), footer_y)
	if show_nh_wake:
		nap.display_label = "唤醒"
		nap.icon_name = "sun"
		nap.tone = "coral"
		nap.hover_label = "唤醒%s" % _resident_name_for(sc_now)
	else:
		nap.display_label = String({"awake": "休息", "rest": "起身", "sleep": "唤醒"}.get(cur_mode, "休息"))
		nap.icon_name = "tea" if sleep.visible else "sun"
		nap.tone = "normal" if cur_mode == "awake" else "coral"
		nap.hover_label = nap.display_label
	nap.queue_redraw()
	sleep.queue_redraw()

	# Footer Group B: Scope Filter ([主角/搭档/居民/全部]), dynamically sized to fit resident names at >= 12px!
	var sc_x := roundf(next.position.x + nav_w + (M.SP_16 if is_desk else M.SP_12)) if show_pages else roundf(card.position.x + pad)
	var sc_right_limit := (nap.position.x - (M.SP_12 if is_desk else M.SP_8)) if nap.visible else (card.end.x - pad)
	var min_sc_w := 76.0 if is_desk else 68.0
	var max_sc_w := maxf(min_sc_w, floorf(sc_right_limit - sc_x))
	var raw_sc_lbl: String = String(SCOPE_LABELS.get(sc_now, ""))
	if raw_sc_lbl.is_empty():
		raw_sc_lbl = _resident_name_for(sc_now)
	# IsleMillenniumButton face_w = sc_w - 2, icon+gap = 16, horizontal padding = 8 => text budget = sc_w - 26.
	var needed_sc_w := ceilf(M.measure_text_px(raw_sc_lbl, 12)) + 30.0
	var sc_w := clampf(maxf(min_sc_w, needed_sc_w), min_sc_w, max_sc_w)
	scope_btn.set_key_size(Vector2(sc_w, footer_h))
	scope_btn.position = Vector2(sc_x, footer_y)
	scope_btn.display_label = M.fit_text_px(raw_sc_lbl, maxf(8.0, sc_w - 26.0), 12)
	scope_btn.queue_redraw()
	prev.queue_redraw()
	next.queue_redraw()
	close.queue_redraw()
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if not is_open or _closing or not visible:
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
	if not is_open or _closing or not visible:
		return
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		var vp := get_viewport()
		if vp != null:
			var fo := vp.gui_get_focus_owner()
			if fo is LineEdit or fo is TextEdit:
				return
		var kc := (event as InputEventKey).keycode
		if kc == KEY_LEFT or kc == KEY_A:
			_turn(-1)
			if vp != null:
				vp.set_input_as_handled()
		elif kc == KEY_RIGHT or kc == KEY_D:
			_turn(1)
			if vp != null:
				vp.set_input_as_handled()


func _resident_ai_online(cid: String) -> bool:
	var gw: Variant = kernel.get("_resident_gateway") if kernel != null else null
	if gw != null and is_instance_valid(gw) and gw.has_method("is_resident_ai_online"):
		return bool(gw.call("is_resident_ai_online", cid))
	return false


func _resident_activity_label(cid: String) -> String:
	if _resident_ai_online(cid):
		return "在线协作"
	if kernel != null and kernel.has_method("get_resident_activity_label"):
		var ks := String(kernel.call("get_resident_activity_label", cid))
		if not ks.is_empty():
			return ks.replace("海岛", "家园")
	if kernel != null and kernel.get("autonomy") != null and kernel.autonomy.has_method("get_activity_label"):
		var s := String(kernel.autonomy.call("get_activity_label", cid, false))
		if not s.is_empty():
			return s.replace("海岛", "家园")
	return "家园漫步"


func _partner_ai_online() -> bool:
	return _resident_ai_online("starter_uchi")


func _partner_activity_label() -> String:
	return _resident_activity_label("starter_uchi")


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
	var sc_draw := _current_scope()
	var is_non_hero_tab := _is_non_hero_scope(sc_draw)
	var is_manager_tab := is_non_hero_tab and _is_manager_scope(sc_draw)
	var cur_mode := String(cached.get("mode", "awake"))
	var nh_draw_mode := _resident_body_mode(sc_draw) if is_non_hero_tab else "awake"
	var meta: Dictionary = {}
	var show_status_pill := false
	if is_non_hero_tab:
		if nh_draw_mode != "awake":
			meta = MODE_META.get(nh_draw_mode, MODE_META["rest"]) as Dictionary
			show_status_pill = true
		elif _resident_ai_online(sc_draw):
			meta = {
				"label": "在线协作",
				"bg": Color("#EDF6EE"),
				"bd": Color("#88C499"),
				"fg": Color("#26754B"),
				"led": Color("#4FD07A"),
				"hi": Color("#D8FFE4"),
			}
			show_status_pill = true
	elif cur_mode != "awake":
		meta = MODE_META.get(cur_mode, MODE_META["rest"]) as Dictionary
		show_status_pill = true
	var st_lbl := String(meta.get("label", ""))
	var st_w := roundf(M.measure_text_px(st_lbl, 12) + 28.0) if show_status_pill else 0.0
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
	var title := "共同状态" if sc_draw == "all" else ("%s的状态" % _resident_name_for(sc_draw))
	var right_limit := st_r.position.x if show_status_pill else close.position.x
	var title_w := maxf(48.0, right_limit - hx - 8.0)
	M.draw_text(self, f, Vector2(hx, M.text_baseline_y(card.position.y, _header_h, 12)), M.fit_text_px(title, title_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)

	# Status LED pill right of title (shown only for non-default rest/sleep/AI-online states)
	if show_status_pill:
		M._draw_round_box(self, st_r, meta["bg"] as Color, meta["bd"] as Color, 1, 10)
		M.draw_colored_led(self, Vector2(st_r.position.x + 7.0, roundf(st_r.position.y + (st_h - 6.0) * 0.5)), true, meta["led"] as Color, meta["hi"] as Color)
		M.draw_text(self, f, Vector2(st_r.position.x + 17.0, M.text_baseline_y(st_r.position.y, st_h, 12)), st_lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, meta["fg"] as Color)
	M.draw_engraved_groove(self, card.position.x + pad, roundf(card.position.y + _header_h), card.size.x - pad * 2.0)

	# Two Cozy Hardware Vital KPI Cards (per-resident real fullness & energy!)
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

	# Secondary Strip: Non-hero activity & cabin/diary summary OR Hero Pomodoro Co-Focus Card
	if _focus_rect.has_area() and is_non_hero_tab:
		var act_lbl := "正在睡觉" if nh_draw_mode == "sleep" else ("正在休息" if nh_draw_mode == "rest" else _resident_activity_label(sc_draw))
		var sec_ic := "book"
		var sec_lbl := "日记"
		var sec_val := "已记 %d 条" % records.size()
		if is_manager_tab and kernel != null and kernel.villagers != null and kernel.villagers.cabin != null:
			sec_ic = "shop"
			sec_lbl = "小屋"
			var cab: Variant = kernel.villagers.cabin
			var stock_n := (cab.stock as Dictionary).size() if cab.get("stock") is Dictionary else 0
			var wh_n := (cab.warehouse as Dictionary).size() if cab.get("warehouse") is Dictionary else 0
			sec_val = "在架 %d · 仓库 %d" % [stock_n, wh_n]
		var p_cards := [
			{"ic": "sun", "lbl": "", "val": act_lbl},
			{"ic": sec_ic, "lbl": sec_lbl, "val": sec_val},
		]
		for i in range(2):
			var sr := Rect2(roundf(_focus_rect.position.x + float(i) * (half_w + k_gap)), _focus_rect.position.y, half_w, _focus_rect.size.y)
			M.draw_cozy_card(self, sr, Color("#F8F4E7"), Color("#D6CCB6"), Color("#DDD5C4"), 2.0)
			var pc: Dictionary = p_cards[i]
			var pic := M.get_duotone_icon(String(pc["ic"]), 12, false)
			var sx := sr.position.x + 8.0
			if pic != null:
				draw_texture(pic, Vector2(sx, roundf(sr.position.y + (sr.size.y - 12.0) * 0.5)))
				sx += 16.0
			var lbl_p := String(pc["lbl"])
			var vx := sx
			if not lbl_p.is_empty():
				M.draw_text(self, f, Vector2(sx, M.text_baseline_y(sr.position.y, sr.size.y, 12)), lbl_p, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
				vx = sx + 32.0
			M.draw_text(self, f, Vector2(vx, M.text_baseline_y(sr.position.y, sr.size.y, 12)), M.fit_text_px(String(pc["val"]), maxf(36.0, sr.end.x - vx - 8.0), 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
	elif _focus_rect.has_area() and kernel != null and kernel.get("nook_miles") != null:
		var nm_d: Variant = kernel.nook_miles
		var f_on := bool(nm_d.get("focus_active"))
		var f_cp_on := bool(nm_d.get("focus_co_presence"))
		M.draw_cozy_card(self, _focus_rect, Color("#F8F4E7") if not f_on else Color("#EFF8F1"), Color("#68A67D") if f_on else Color("#D6CCB6"), Color("#A9D4B5") if f_on else Color("#DDD5C4"), 2.0)
		var fx := _focus_rect.position.x + 8.0
		var fy := _focus_rect.position.y
		var fh := _focus_rect.size.y
		var f_ic := M.get_duotone_icon("clock", 12, false)
		if f_ic != null:
			draw_texture(f_ic, Vector2(fx, roundf(fy + (fh - 12.0) * 0.5)))
			fx += 16.0
		var f_title := "番茄专注"
		M.draw_text(self, f, Vector2(fx, M.text_baseline_y(fy, fh, 12)), f_title, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
		if f_on and nm_d.has_method("format_focus_mm_ss"):
			var f_stat_x := fx + M.measure_text_px(f_title, 12) + 10.0
			var f_stat_w := maxf(48.0, co_focus_btn.position.x - f_stat_x - 8.0)
			var f_stat := "进行中 %s · %s" % [String(nm_d.call("format_focus_mm_ss")), "静心同在" if f_cp_on else "各自忙碌"]
			M.draw_text(self, f, Vector2(f_stat_x, M.text_baseline_y(fy, fh, 12)), M.fit_text_px(f_stat, f_stat_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#246E44"))

	# Recessed Dot-Matrix LCD Status & Activity Feed
	M.draw_lcd_screen(self, _paper_rect, false, true)
	if records.is_empty():
		M.draw_empty_state(self, _paper_rect, "status_heart", "今天还没有新动态", "")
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
				if parts.size() == 1:
					sum_txt = "%s · %s" % [_resident_name_for(String(parts[0])), sum_txt]
			M.draw_text(self, f, Vector2(sum_x, base_y), M.fit_text_px(sum_txt, sum_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)

	# Unified Recessed LCD Page Indicator between Prev & Next keycaps (only when >1 page)
	var pages := maxi(1, ceili(float(records.size()) / float(maxi(1, per_page))))
	if _page_lcd_rect.has_area() and pages > 1:
		M.draw_lcd_screen(self, _page_lcd_rect, false, false)
		M.draw_text(self, f, Vector2(_page_lcd_rect.position.x, M.text_baseline_y(_page_lcd_rect.position.y, _page_lcd_rect.size.y, 12)), "%d / %d" % [page + 1, pages], HORIZONTAL_ALIGNMENT_CENTER, _page_lcd_rect.size.x, 12, M.COL_SCREEN_INK)
