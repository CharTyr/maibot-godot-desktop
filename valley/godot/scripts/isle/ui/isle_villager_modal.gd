extends Control
class_name IsleVillagerModal
## Cozy Millennium Hardware Companion Card (`家园伙伴`):
## - In MaiValley's core Dual-Resident mode (`villagers.manager_only`), displays a focused full-body
##   3D Voxel Companion Profile Card (ZERO empty 9-slot ACNH roster void, ZERO legacy affinity hearts!).
## - In multi-resident mode, displays a crisp 3-tier 2x5 resident matrix + profile card.
## - Biome-neutral copy (Ocean Island & Lake District), M.KeycapState hover/press, exact integer 2x sprites.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleVillagersScript = preload("res://scripts/isle/social/isle_villagers.gd")
const IsleClockScript = preload("res://scripts/isle/world/isle_clock.gd")
const Maker = preload("res://scripts/valley_character_maker.gd")

signal gift_villager_requested(vid: String)
signal visit_house_requested(vid: String)
signal recruit_camper_requested(vid: String)
signal closed()

const PERSONALITY_ZH := {
	"sisterly": "大姐姐",
	"jock": "运动",
	"normal": "普通",
	"peppy": "元气",
	"lazy": "悠闲",
	"snooty": "成熟",
	"cranky": "暴躁",
	"smug": "自恋",
}
const HOBBY_ZH := {
	"music": "音乐迷",
	"fitness": "健身派",
	"education": "阅读迷",
	"fashion": "时尚控",
	"nature": "自然派",
	"play": "手工派",
}

var db: IsleContentDBScript
var villagers: IsleVillagersScript
var clock: IsleClockScript
var autonomy: Variant = null
var resident_gateway: Variant = null
var thumb_baker: Variant = null
var catalog: ValleyCatalog = null

var is_open: bool = false
var _ui_tier: int = M.TIER_DESKTOP
var _is_compact: bool = false
var _selected_vid: String = ""
var _selected_ugc_slot: int = 0
var _ugc_hits: Array[Dictionary] = []
var _panel_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
var _lcd_rect: Rect2 = Rect2()
var _left_w: float = 176.0
var _visit_rect: Rect2 = Rect2()
var _cta_rect: Rect2 = Rect2()
var _tile_hits: Array[Dictionary] = []
var _kstate: M.KeycapState = M.KeycapState.new()
var _maker: Maker = Maker.new()
var _manager_tex_key: String = ""
var _manager_body_tex: ImageTexture = null


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	resized.connect(_compute_layout)


func setup(p_db: IsleContentDBScript, p_vil: IsleVillagersScript, p_clock: IsleClockScript, p_auto: Variant, p_gw: Variant, p_baker: Variant = null, p_cat: ValleyCatalog = null) -> void:
	db = p_db
	villagers = p_vil
	clock = p_clock
	autonomy = p_auto
	resident_gateway = p_gw
	thumb_baker = p_baker
	catalog = p_cat


func open_modal(focus_vid: String = "") -> void:
	is_open = true
	visible = true
	_kstate.reset(self)
	var ids := _display_ids()
	if not focus_vid.is_empty() and ids.has(focus_vid):
		_selected_vid = focus_vid
	elif not ids.is_empty():
		_selected_vid = ids[0]
	else:
		_selected_vid = ""
	_selected_ugc_slot = 0
	_compute_layout()
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	_kstate.reset(self)
	IsleMotionScript.animate_modal_close(self, func() -> void:
		closed.emit()
	)


func get_panel_rect() -> Rect2:
	_compute_layout()
	return _panel_rect


func _is_dual_resident_mode() -> bool:
	return villagers != null and villagers.manager_only


func _display_ids() -> Array[String]:
	var out: Array[String] = []
	if villagers == null:
		return out
	for k in villagers.roster.keys():
		out.append(String(k))
	out.sort()
	if not _is_dual_resident_mode():
		var cv := String(villagers.campsite.get("visitor_id", ""))
		if not cv.is_empty() and not out.has(cv):
			out.append(cv)
	return out


func _is_ai_online(vid: String) -> bool:
	if resident_gateway != null and resident_gateway.has_method("is_resident_ai_online"):
		return bool(resident_gateway.call("is_resident_ai_online", vid))
	return false


func _get_full_body_tex(reg: ValleyCharacterRegistry, vid: String) -> Texture2D:
	if _is_dual_resident_mode() and villagers != null and not villagers.manager_recipe.is_empty():
		var rk := JSON.stringify(villagers.manager_recipe)
		if rk != _manager_tex_key or _manager_body_tex == null:
			_manager_tex_key = rk
			var im: Image = _maker.render(villagers.manager_recipe, 0)
			if im != null and not im.is_empty():
				_manager_body_tex = ImageTexture.create_from_image(im)
		if _manager_body_tex != null:
			return _manager_body_tex
	if reg != null:
		var cid := "isle_manager_live" if (_is_dual_resident_mode() and villagers != null and not villagers.manager_recipe.is_empty()) else ("isle_npc_%s" % vid)
		var rec: Dictionary = reg.get_character_record(cid, true)
		var texs: Variant = rec.get("textures", null)
		if texs is Dictionary and (texs as Dictionary).get("front", null) is Texture2D:
			return (texs as Dictionary)["front"] as Texture2D
	return ValleyPocketUiTheme.get_character_face_icon(reg, "isle_npc_%s" % vid)


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_ui_tier = M.ui_tier(vs)
	_is_compact = (_ui_tier != M.TIER_DESKTOP)
	var is_desk := (_ui_tier == M.TIER_DESKTOP)
	var is_tiny := (_ui_tier == M.TIER_TINY)
	var dual := _is_dual_resident_mode()

	var pw: float
	var ph: float
	if dual:
		pw = minf(vs.x - 16.0, 504.0 if is_tiny else (536.0 if not is_desk else (596.0 if vs.x >= 760.0 else 556.0)))
		ph = minf(vs.y - 16.0, 326.0 if not is_desk else (376.0 if vs.y >= 460.0 else 350.0))
	else:
		pw = minf(vs.x - 16.0, 516.0 if is_tiny else (596.0 if not is_desk else (760.0 if vs.x >= 800.0 else 616.0)))
		ph = minf(vs.y - 16.0, 336.0 if not is_desk else (456.0 if vs.y >= 490.0 else 380.0))

	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)
	var pad := 10.0 if not is_desk else 14.0
	var hdr_h := 36.0 if not is_desk else 40.0
	var cw := 26.0 if not is_desk else 28.0
	var ch := 24.0 if not is_desk else 26.0
	_close_rect = Rect2(roundf(px + pw - pad - cw), roundf(py + (hdr_h - ch) * 0.5), cw, ch)
	_lcd_rect = Rect2(roundf(px + pad), roundf(py + hdr_h + 8.0), roundf(pw - pad * 2.0), roundf(ph - hdr_h - pad - 8.0))

	if dual:
		_left_w = 158.0 if not is_desk else 178.0
	else:
		_left_w = minf(224.0 if vs.x >= 800.0 else 174.0, roundf(_lcd_rect.size.x * 0.34))

	var r_pad := 10.0 if not is_desk else 14.0
	var rx0 := _lcd_rect.position.x + _left_w + r_pad
	var rw := _lcd_rect.end.x - rx0 - r_pad
	var btn_h := 28.0 if not is_desk else 30.0
	var by := _lcd_rect.end.y - btn_h - (10.0 if not is_desk else 12.0)
	var visit_w := minf(114.0 if is_desk else 100.0, floorf((rw - 10.0) * 0.48))
	var cta_w := minf(114.0 if is_desk else 100.0, floorf((rw - 10.0) * 0.48))
	_visit_rect = Rect2(roundf(rx0), roundf(by), visit_w, btn_h)
	_cta_rect = Rect2(roundf(rx0 + rw - cta_w), roundf(by), cta_w, btn_h)


func _collect_hit_rects() -> Dictionary:
	var hits: Dictionary = {"close": _close_rect}
	for i in range(_tile_hits.size()):
		hits["tile_%d" % i] = _tile_hits[i]["rect"]
	for i in range(_ugc_hits.size()):
		hits["ugc_%d" % i] = _ugc_hits[i]["rect"]
	if not _selected_vid.is_empty():
		var is_camper := (villagers != null and not villagers.roster.has(_selected_vid))
		if not is_camper:
			hits["visit"] = _visit_rect
		hits["cta"] = _cta_rect
	return hits


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	_kstate.update(self, event, _collect_hit_rects())
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			ValleyPocketUiTheme.play_sfx("close", self)
			close_modal()
			accept_event()
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		var mp := mb.position
		if _close_rect.has_point(mp) or not _panel_rect.has_point(mp):
			ValleyPocketUiTheme.play_sfx("close", self)
			close_modal()
			accept_event()
			return
		for th in _tile_hits:
			if (th["rect"] as Rect2).has_point(mp):
				_selected_vid = String(th["vid"])
				_selected_ugc_slot = 0
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw()
				accept_event()
				return
		for uh in _ugc_hits:
			if (uh["rect"] as Rect2).has_point(mp):
				_selected_ugc_slot = int(uh["idx"])
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw()
				accept_event()
				return
		if not _selected_vid.is_empty():
			var is_camper := (villagers != null and not villagers.roster.has(_selected_vid))
			if not is_camper and _visit_rect.has_point(mp):
				ValleyPocketUiTheme.play_sfx("confirm", self)
				var tv := _selected_vid
				close_modal()
				visit_house_requested.emit(tv)
				accept_event()
				return
			if _cta_rect.has_point(mp):
				ValleyPocketUiTheme.play_sfx("confirm", self)
				var cv := _selected_vid
				if is_camper:
					close_modal()
					recruit_camper_requested.emit(cv)
				else:
					close_modal()
					gift_villager_requested.emit(cv)
				accept_event()
				return


func _draw() -> void:
	if not is_open:
		return
	_compute_layout()
	_tile_hits.clear()
	_ugc_hits.clear()
	var f := M.get_body_font()
	if f == null:
		return

	var is_desk := (_ui_tier == M.TIER_DESKTOP)
	var dual := _is_dual_resident_mode()
	var pad := 10.0 if not is_desk else 14.0
	var hdr_h := 36.0 if not is_desk else 40.0

	draw_rect(Rect2(Vector2.ZERO, size), M.COL_BACKDROP, true)
	M.draw_chassis(self, _panel_rect, true, M.COL_PANEL)

	# Header: Rainbow emblem + title + groove + close keycap
	var cnt := villagers.get_villager_count() if villagers != null else 0
	var hdr := "家园伙伴" if dual else ("伙伴名录 %d/10" % cnt)
	var hx := roundf(_panel_rect.position.x + pad)
	var y_mid := roundf(_panel_rect.position.y + hdr_h * 0.5)
	var eh := 12.0 if is_desk else 10.0
	var ew := M.draw_rainbow_emblem(self, Vector2(hx, roundf(y_mid - (eh + 2.0) * 0.5)), eh)
	hx += ew + 7.0
	M.draw_text(self, f, Vector2(hx, M.text_baseline_y(_panel_rect.position.y, hdr_h, 12)), hdr, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
	if is_desk:
		M.draw_vent_louvers(self, _close_rect.position.x - 10.0, roundf(y_mid - 5.0), 5, 10.0)
	M.draw_engraved_groove(self, _panel_rect.position.x + 10.0, roundf(_panel_rect.position.y + hdr_h), _panel_rect.size.x - 20.0)
	M.draw_icon_keycap(self, _close_rect, "close", "", "normal", _kstate.is_pressed("close"), _kstate.is_hovered("close"))

	# Single Recessed LCD split by 1px vertical hairline
	M.draw_lcd_screen(self, _lcd_rect, false, true)
	var div_x := _lcd_rect.position.x + _left_w
	M.draw_hairline(self, div_x, _lcd_rect.position.y + 8.0, _lcd_rect.size.y - 16.0, true)

	var reg: ValleyCharacterRegistry = ValleyCharacterRegistry.get_shared(catalog)
	if dual:
		_draw_dual_resident_card(f, reg, div_x, is_desk)
	else:
		_draw_legacy_roster_card(f, reg, div_x, is_desk)


func _draw_dual_resident_card(f: Font, reg: ValleyCharacterRegistry, div_x: float, is_desk: bool) -> void:
	if _selected_vid.is_empty():
		M.draw_empty_state(self, _lcd_rect, "users", "暂无同行伙伴", "前往搭档小屋即可结识伙伴")
		return

	var vdef := db.get_villager_def(_selected_vid) if db != null else {}
	var vrec: Dictionary = villagers.roster.get(_selected_vid, {}) as Dictionary if villagers != null else {}
	var disp_name := db.get_npc_name(_selected_vid) if db != null else _selected_vid
	var ai_live := _is_ai_online(_selected_vid)
	var act_lbl := "在线协作" if ai_live else (String(autonomy.call("get_activity_label", _selected_vid, not is_desk)) if (autonomy != null and autonomy.has_method("get_activity_label")) else "家园漫步")
	act_lbl = act_lbl.replace("海岛", "家园")

	# Left Showcase Bay: Full-body 3D Voxel Sprite + Nameplate + Role + Live Status LED Pill
	var lx0 := _lcd_rect.position.x + 10.0
	var lw := _left_w - 20.0
	var port_sz := 124.0 if is_desk else 112.0
	var port_r := Rect2(roundf(lx0 + (lw - port_sz) * 0.5), roundf(_lcd_rect.position.y + (16.0 if is_desk else 12.0)), port_sz, port_sz)
	var p_bg := Color.html(String(vdef.get("nameplate_bg", "#EADAC6"))).lerp(Color("#FCF9F1"), 0.78)
	M.draw_cozy_card(self, port_r, p_bg, Color("#CFC4AE"), Color("#E2DAC7"), 4.0)
	var ped_w := roundf(port_sz * 0.58)
	M._draw_round_box(self, Rect2(roundf(port_r.position.x + (port_sz - ped_w) * 0.5), port_r.end.y - 16.0, ped_w, 8.0), Color("#E3D9C4"), Color(0, 0, 0, 0), 0, 4)
	var body_tex := _get_full_body_tex(reg, _selected_vid)
	if body_tex != null:
		M.draw_pixel_thumb(self, body_tex, Rect2(port_r.position + Vector2(6.0, 6.0), port_r.size - Vector2(12.0, 12.0)))

	var ny := port_r.end.y + (12.0 if is_desk else 9.0)
	M.draw_text(self, f, Vector2(lx0, M.text_baseline_y(ny, 16.0, 12)), M.fit_text_px(disp_name, lw, 12), HORIZONTAL_ALIGNMENT_CENTER, lw, 12, M.COL_INK_DEEP)
	M.draw_text(self, f, Vector2(lx0, M.text_baseline_y(ny + 18.0, 14.0, 12)), "搭档小屋 · 搭档", HORIZONTAL_ALIGNMENT_CENTER, lw, 12, M.COL_SCREEN_DIM)

	var pill_h := 22.0 if is_desk else 20.0
	var pill_y := minf(_lcd_rect.end.y - pill_h - 10.0, ny + 40.0)
	var pill_w := minf(lw, maxf(96.0, M.measure_text_px(act_lbl, 12) + 34.0))
	var st_r := Rect2(roundf(lx0 + (lw - pill_w) * 0.5), roundf(pill_y), pill_w, pill_h)
	M._draw_round_box(self, st_r, Color("#EDF6EE") if ai_live else Color("#FAF3DF"), M.COL_METER if ai_live else M.COL_GOLD, 1, 10)
	if ai_live:
		M.draw_led(self, Vector2(st_r.position.x + 8.0, roundf(st_r.position.y + (pill_h - 6.0) * 0.5)), true)
	else:
		M.draw_colored_led(self, Vector2(st_r.position.x + 8.0, roundf(st_r.position.y + (pill_h - 6.0) * 0.5)), true, M.COL_GOLD, Color("#FFF7CC"))
	M.draw_text(self, f, Vector2(st_r.position.x + 19.0, M.text_baseline_y(st_r.position.y, pill_h, 12)), M.fit_text_px(act_lbl, pill_w - 24.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT if ai_live else Color("#6C4F1A"))

	# Right Bay: Daily Interaction Stamps + 3D Furnishing Showcase + Actions
	var r_pad := 14.0 if is_desk else 10.0
	var rx := div_x + r_pad
	var rw := _lcd_rect.end.x - rx - r_pad
	var ry := _lcd_rect.position.y + (14.0 if is_desk else 10.0)

	# Section 1: Today's companion status strip
	M.draw_text(self, f, Vector2(rx, M.text_baseline_y(ry, 14.0, 12)), "今日互动", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
	var cur_dk := clock.get_current_day_key() if clock != null else 0
	var talked := (int(vrec.get("last_talk_day", -99)) == cur_dk)
	var gifted := (int(vrec.get("last_gift_day", -99)) == cur_dk)
	var st_y := ry + 20.0
	var p_gap := 8.0
	var pw2 := floorf((rw - p_gap) * 0.5)
	var ph2 := 24.0 if is_desk else 22.0
	M.draw_badge_pill(self, Rect2(rx, st_y, pw2, ph2), "chat", "今日已寒暄" if talked else "今日待寒暄", Color("#EDF6EE") if talked else Color("#F3EFE2"), M.COL_METER if talked else M.COL_RULE, M.COL_ACCENT_TEXT if talked else M.COL_SCREEN_DIM)
	M.draw_badge_pill(self, Rect2(rx + pw2 + p_gap, st_y, pw2, ph2), "gift", "今日已赠礼" if gifted else "今日可赠礼", Color("#EDF6EE") if gifted else Color("#FFF7E4"), M.COL_METER if gifted else M.COL_GOLD, M.COL_ACCENT_TEXT if gifted else M.COL_INK_DEEP)

	# Section 2: Companion Home Furnishings / Handcrafted Works (3 slots)
	var y2 := st_y + ph2 + (14.0 if is_desk else 10.0)
	M.draw_hairline(self, rx, y2 - 6.0, rw)
	var ugc_ids: Array = vrec.get("ugc_crafted", []) as Array
	var show_ids: Array = ugc_ids if not ugc_ids.is_empty() else (vdef.get("house_items", []) as Array)
	var ws_lbl := ("伙伴工作台 %d 件" % ugc_ids.size()) if not ugc_ids.is_empty() else "小屋陈设"
	var ws_w := minf(rw, maxf(96.0, M.measure_text_px(ws_lbl, 12) + 42.0))
	M.draw_badge_pill(self, Rect2(rx, y2, ws_w, 22.0 if is_desk else 20.0), "cube_plus", ws_lbl, Color("#FAF0CE"), M.COL_GOLD, Color("#5F4820"))

	var slot_sz := 50.0 if is_desk else 44.0
	var slot_gap := 12.0 if is_desk else 10.0
	var slot_y := y2 + (28.0 if is_desk else 24.0)
	var sel_si := clampi(_selected_ugc_slot, 0, maxi(0, mini(3, show_ids.size()) - 1))
	for si in range(3):
		var sr := Rect2(rx + float(si) * (slot_sz + slot_gap), slot_y, slot_sz, slot_sz)
		var has_u := si < show_ids.size()
		var is_sel_u := (has_u and si == sel_si)
		var u_key := "ugc_%d" % si
		var sf := M.draw_slot_keytile(self, sr, is_sel_u, false, has_u and _kstate.is_hovered(u_key), has_u)
		if has_u:
			var iid := String(show_ids[si])
			var tex: Texture2D = thumb_baker.call("get_thumb", iid, "") as Texture2D if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
			if tex != null:
				M.draw_pixel_thumb(self, tex, sf)
			else:
				var ic2 := M.get_duotone_icon("sofa", 24)
				if ic2 != null:
					draw_texture(ic2, Vector2(roundf(sf.position.x + (sf.size.x - 24.0) * 0.5), roundf(sf.position.y + (sf.size.y - 24.0) * 0.5)))
			_ugc_hits.append({"rect": sr, "idx": si})

	if not show_ids.is_empty():
		var sel_iid := String(show_ids[sel_si])
		var sel_nm := db.get_item_name(sel_iid) if db != null else sel_iid
		var nm_lines := M.wrap_text_px("「%s」" % sel_nm, rw, 12)
		var ny2 := slot_y + slot_sz + 14.0
		for li in range(mini(2, nm_lines.size())):
			if ny2 + float(li) * 15.0 < _visit_rect.position.y - 6.0:
				M.draw_text(self, f, Vector2(rx, ny2 + float(li) * 15.0), nm_lines[li], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)

	# Section 3: Footer Actions
	M.draw_icon_keycap(self, _visit_rect, "home", "拜访小屋", "normal", _kstate.is_pressed("visit"), _kstate.is_hovered("visit"))
	M.draw_icon_keycap(self, _cta_rect, "gift", "赠送礼物", "coral", _kstate.is_pressed("cta"), _kstate.is_hovered("cta"))


func _draw_legacy_roster_card(f: Font, reg: ValleyCharacterRegistry, div_x: float, is_desk: bool) -> void:
	var ids := _display_ids()
	var pad := 6.0 if not is_desk else 8.0
	var gap := 5.0 if not is_desk else 6.0
	var tw := floorf((_left_w - pad * 2.0 - gap) * 0.5)
	var th := floorf((_lcd_rect.size.y - pad * 2.0 - gap * 4.0) / 5.0)
	for i in range(mini(10, ids.size())):
		var vid := ids[i]
		var col := i % 2
		var row := i / 2
		var tr := Rect2(_lcd_rect.position.x + pad + float(col) * (tw + gap), _lcd_rect.position.y + pad + float(row) * (th + gap), tw, th)
		var is_sel := (vid == _selected_vid)
		var is_camper := (villagers != null and not villagers.roster.has(vid))
		var tk := "tile_%d" % i
		var face_t := M.draw_keycap(self, tr, "mint" if is_sel else "normal", _kstate.is_pressed(tk), _kstate.is_hovered(tk) or is_sel)
		if is_sel:
			M.draw_focus_brackets(self, tr, 0.0, M.COL_HOT)
		var face := ValleyPocketUiTheme.get_character_face_icon(reg, "isle_npc_%s" % vid)
		var fsz := 24.0 if not is_desk else 28.0
		if face != null:
			M.draw_pixel_thumb(self, face, Rect2(roundf(face_t.position.x + 3.0), roundf(face_t.position.y + (face_t.size.y - fsz) * 0.5), fsz, fsz))
		var disp := db.get_npc_name(vid) if db != null else vid
		var tx_n := face_t.position.x + fsz + 5.0
		M.draw_text(self, f, Vector2(tx_n, M.text_baseline_y(face_t.position.y, face_t.size.y, 12)), M.fit_text_px(disp, face_t.end.x - tx_n - 10.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ON_INK if is_sel else M.COL_INK_DEEP)
		var ai_on := _is_ai_online(vid)
		var led_pos := Vector2(face_t.end.x - 8.0, face_t.position.y + 3.0)
		if ai_on:
			M.draw_led(self, led_pos, true)
		elif not is_camper:
			M.draw_colored_led(self, led_pos, true, M.COL_GOLD, Color("#FFF7CC"))
		_tile_hits.append({"rect": tr, "vid": vid})

	if _selected_vid.is_empty():
		return
	var rx := div_x + (10.0 if not is_desk else 14.0)
	var rw := _lcd_rect.end.x - rx - (10.0 if not is_desk else 14.0)
	var ry := _lcd_rect.position.y + (10.0 if not is_desk else 14.0)
	var vdef := db.get_villager_def(_selected_vid) if db != null else {}
	var is_camper_sel := (villagers != null and not villagers.roster.has(_selected_vid))
	var vrec: Dictionary = villagers.roster.get(_selected_vid, {}) as Dictionary if villagers != null else {}
	var disp_name := String(vdef.get("name", _selected_vid))
	var p_zh := String(PERSONALITY_ZH.get(String(vdef.get("personality", "normal")), "友善"))
	var h_zh := String(HOBBY_ZH.get(String(vdef.get("hobby", "nature")), "自然派"))
	var bday := String(vdef.get("birthday", "5月12日"))

	var p_sz := 48.0 if not is_desk else 56.0
	var p_bg := Color.html(String(vdef.get("nameplate_bg", "#EADAC6"))).lerp(Color("#FAF6EA"), 0.72)
	M._draw_round_box(self, Rect2(rx, ry, p_sz, p_sz), p_bg, Color("#CFC4AE"), 1, 9)
	var sel_face := ValleyPocketUiTheme.get_character_face_icon(reg, "isle_npc_%s" % _selected_vid)
	if sel_face != null:
		M.draw_pixel_thumb(self, sel_face, Rect2(rx + 2.0, ry + 2.0, p_sz - 4.0, p_sz - 4.0))

	var ix := rx + p_sz + 10.0
	var info_w := rx + rw - ix
	M.draw_text(self, f, Vector2(ix, ry + 14.0), disp_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
	M.draw_text(self, f, Vector2(ix, ry + 28.0), M.fit_text_px("%s · %s · %s" % [p_zh, h_zh, bday], info_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
	var ai_live := _is_ai_online(_selected_vid)
	var st_lbl := "露营访客" if is_camper_sel else ("在线" if ai_live else (String(autonomy.call("get_activity_label", _selected_vid, not is_desk)) if (autonomy != null and autonomy.has_method("get_activity_label")) else "家园漫步"))
	st_lbl = st_lbl.replace("海岛", "家园")
	var st_w := minf(info_w, maxf(84.0, M.measure_text_px(st_lbl, 12) + 44.0))
	M.draw_badge_pill(self, Rect2(ix, ry + 34.0, st_w, 20.0), "tent" if is_camper_sel else ("sparkle" if ai_live else "sun"), st_lbl, Color("#EDF6EE") if ai_live else Color("#FAF3DF"), M.COL_METER if ai_live else M.COL_GOLD, M.COL_ACCENT_TEXT if ai_live else Color("#5F4820"))

	var y2 := ry + p_sz + 14.0
	M.draw_hairline(self, rx, y2 - 6.0, rw)
	var f_pts := int(vrec.get("friendship", 25))
	var tier := IsleVillagersScript.get_friendship_tier(f_pts) if not is_camper_sel else 0
	var tier_lbl := IsleVillagersScript.get_friendship_label(f_pts) if not is_camper_sel else "访客"
	M.draw_text(self, f, Vector2(rx, y2 + 12.0), tier_lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
	var hy := y2 + 18.0
	for hi in range(6):
		var hic := M.get_duotone_icon("heart", 12, not (hi < tier))
		if hic != null:
			draw_texture(hic, Vector2(rx + float(hi) * 15.0, hy))
	if bool(vrec.get("photo_given", false)):
		M.draw_badge_pill(self, Rect2(rx + 96.0, hy - 4.0, 68.0, 20.0), "star", "相框", Color("#FAF0CE"), M.COL_GOLD, Color("#5F4820"))

	var y3 := hy + 24.0
	M.draw_hairline(self, rx, y3 - 6.0, rw)
	var ugc_ids: Array = vrec.get("ugc_crafted", []) as Array
	var show_ids: Array = ugc_ids if not ugc_ids.is_empty() else (vdef.get("house_items", []) as Array)
	var ws_lbl := ("工作台 %d 件" % ugc_ids.size()) if not ugc_ids.is_empty() else "钟爱陈设"
	var ws_w := minf(rw, maxf(96.0, M.measure_text_px(ws_lbl, 12) + 42.0))
	M.draw_badge_pill(self, Rect2(rx, y3, ws_w, 20.0), "cube_plus", ws_lbl, Color("#FAF0CE"), M.COL_GOLD, Color("#5F4820"))
	var slot_sz := 42.0 if not is_desk else 48.0
	var slot_y := y3 + 26.0
	var sel_si := clampi(_selected_ugc_slot, 0, maxi(0, mini(3, show_ids.size()) - 1))
	for si in range(3):
		var sr := Rect2(rx + float(si) * (slot_sz + 10.0), slot_y, slot_sz, slot_sz)
		var has_u := si < show_ids.size()
		var is_sel_u := (has_u and si == sel_si)
		var sf := M.draw_slot_keytile(self, sr, is_sel_u, false, has_u and _kstate.is_hovered("ugc_%d" % si), has_u)
		if has_u:
			var iid := String(show_ids[si])
			var tex: Texture2D = thumb_baker.call("get_thumb", iid, "") as Texture2D if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
			if tex != null:
				M.draw_pixel_thumb(self, tex, sf)
			_ugc_hits.append({"rect": sr, "idx": si})
	if not show_ids.is_empty():
		var sel_iid := String(show_ids[sel_si])
		var sel_nm := db.get_item_name(sel_iid) if db != null else sel_iid
		M.draw_text(self, f, Vector2(rx, slot_y + slot_sz + 14.0), M.fit_text_px("「%s」" % sel_nm, rw, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)

	if is_camper_sel:
		M.draw_icon_keycap(self, _cta_rect, "tent", "邀请移居", "coral", _kstate.is_pressed("cta"), _kstate.is_hovered("cta"))
	else:
		M.draw_icon_keycap(self, _visit_rect, "home", "拜访", "normal", _kstate.is_pressed("visit"), _kstate.is_hovered("visit"))
		M.draw_icon_keycap(self, _cta_rect, "gift", "赠礼", "coral", _kstate.is_pressed("cta"), _kstate.is_hovered("cta"))
