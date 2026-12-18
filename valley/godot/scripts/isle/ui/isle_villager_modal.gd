extends Control
class_name IsleVillagerModal
## Carbon's Cozy Handheld Companion Roster Card (岛民与 AI 伙伴名录).
## Dual-res (1320x828: 820x496; 540x360: 516x340), <= 2 Layers (Chassis -> single Recessed LCD + 1px hairlines).
## ZERO developer jargon (NO RPC/Port/JSON/Agent ID/0..255 raw numbers) — warm handheld pet/passport aesthetic!
## Shows: 2x5 resident portrait matrix w/ Green AI-Online / Amber Offline-Autonomy LEDs, 6 duotone Hearts,
## Framed Photo badge, "伙伴手作工坊" 3D UGC furniture showcase, Visit House & Gift/Invite Coral CTA!

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleVillagersScript = preload("res://scripts/isle/social/isle_villagers.gd")
const IsleClockScript = preload("res://scripts/isle/world/isle_clock.gd")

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
var _is_compact: bool = false
var _selected_vid: String = ""
var _selected_ugc_slot: int = 0
var _ugc_hits: Array[Dictionary] = []
var _panel_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
var _lcd_rect: Rect2 = Rect2()
var _left_w: float = 244.0
var _visit_rect: Rect2 = Rect2()
var _cta_rect: Rect2 = Rect2()
var _tile_hits: Array[Dictionary] = []


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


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
	var ids := _display_ids()
	if not focus_vid.is_empty() and ids.has(focus_vid):
		_selected_vid = focus_vid
	elif not ids.is_empty():
		_selected_vid = ids[0]
	else:
		_selected_vid = ""
	_compute_layout()
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	visible = false
	closed.emit()


func get_panel_rect() -> Rect2:
	_compute_layout()
	return _panel_rect


func _display_ids() -> Array[String]:
	var out: Array[String] = []
	if villagers == null:
		return out
	for k in villagers.roster.keys():
		out.append(String(k))
	out.sort()
	var cv := String(villagers.campsite.get("visitor_id", ""))
	if not cv.is_empty() and not out.has(cv):
		out.append(cv)
	return out


func _is_ai_online(vid: String) -> bool:
	if resident_gateway != null and resident_gateway.has_method("is_resident_ai_online"):
		return bool(resident_gateway.call("is_resident_ai_online", vid))
	return false


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_is_compact = (vs.x <= 760.0 or vs.y <= 480.0)
	var pw := minf(vs.x - 16.0, 516.0 if _is_compact else 820.0)
	var ph := minf(vs.y - 16.0, 340.0 if _is_compact else 496.0)
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)
	var pad := 10.0 if _is_compact else 16.0
	var cw := 26.0 if _is_compact else 32.0
	var ch := 24.0 if _is_compact else 30.0
	_close_rect = Rect2(px + pw - pad - cw, py + (6.0 if _is_compact else 10.0), cw, ch)
	if _is_compact:
		_lcd_rect = Rect2(px + 10.0, py + 45.0, pw - 20.0, ph - 55.0)
		_left_w = minf(168.0, roundf(_lcd_rect.size.x * 0.34))
	else:
		_lcd_rect = Rect2(px + 16.0, py + 62.0, pw - 32.0, ph - 78.0)
		_left_w = minf(244.0, roundf(_lcd_rect.size.x * 0.31))

	var rx0 := _lcd_rect.position.x + _left_w + (10.0 if _is_compact else 16.0)
	var rw := _lcd_rect.end.x - rx0 - (10.0 if _is_compact else 16.0)
	var btn_h := 26.0 if _is_compact else 34.0
	var by := _lcd_rect.end.y - btn_h - (8.0 if _is_compact else 14.0)
	var visit_w := 92.0 if _is_compact else 124.0
	var cta_w := 114.0 if _is_compact else 148.0
	_visit_rect = Rect2(rx0, by, visit_w, btn_h)
	_cta_rect = Rect2(rx0 + rw - cta_w, by, cta_w, btn_h)


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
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

	draw_rect(Rect2(Vector2.ZERO, size), M.COL_BACKDROP, true)
	M.draw_chassis(self, _panel_rect, true, M.COL_PANEL)
	var cnt := villagers.get_villager_count() if villagers != null else 0
	var hdr := "伙伴" if villagers != null and villagers.manager_only else "伙伴 %d/10" % cnt
	M.draw_module_header(self, _panel_rect, hdr, f, _is_compact, _close_rect.position.x - 10.0, true, not _is_compact)
	M.draw_icon_keycap(self, _close_rect, "close", "", "normal")

	# Single Recessed LCD (Layer 2) split by 1px vertical hairline
	M.draw_lcd_screen(self, _lcd_rect, false, true)
	var div_x := _lcd_rect.position.x + _left_w
	M.draw_hairline(self, div_x, _lcd_rect.position.y + 8.0, _lcd_rect.size.y - 16.0, true)

	var reg: ValleyCharacterRegistry = ValleyCharacterRegistry.get_shared(catalog)
	var ids := _display_ids()
	var pad := 6.0 if _is_compact else 10.0
	var gap := 5.0 if _is_compact else 8.0
	var tw := floorf((_left_w - pad * 2.0 - gap) * 0.5)
	var th := floorf((_lcd_rect.size.y - pad * 2.0 - gap * 4.0) / 5.0)
	for i in range(mini(10, ids.size())):
		var vid := ids[i]
		var col := i % 2
		var row := i / 2
		var tr := Rect2(_lcd_rect.position.x + pad + float(col) * (tw + gap), _lcd_rect.position.y + pad + float(row) * (th + gap), tw, th)
		var is_sel := (vid == _selected_vid)
		var is_camper := (villagers != null and not villagers.roster.has(vid))
		draw_rect(tr, M.COL_HOT if is_sel else M.COL_RULE, true)
		draw_rect(tr.grow(-2.0 if is_sel else -1.0), Color("#FFF7E4") if is_sel else (Color("#F7EFE8") if is_camper else Color("#F3EFE2")), true)
		var face := ValleyPocketUiTheme.get_character_face_icon(reg, "isle_manager_live" if villagers.manager_only and not villagers.manager_recipe.is_empty() else "isle_npc_%s" % vid)
		var fsz := 26.0 if _is_compact else 38.0
		if face != null:
			draw_texture_rect(face, Rect2(tr.position.x + 5.0, roundf(tr.position.y + (th - fsz) * 0.5), fsz, fsz), false)
		var disp := db.get_npc_name(vid) if db != null else vid
		var tx_n := tr.position.x + fsz + 8.0
		M.draw_text(self, f, Vector2(tx_n, roundf(tr.position.y + th * 0.54)), M.fit_text_px(disp, tr.end.x - tx_n - 12.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
		if is_camper and not _is_compact:
			M.draw_text(self, f, Vector2(tx_n, tr.position.y + th - 10.0), "访客", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_HOT_SIDE)
		# Hardware LED: Green = External AI Live, Amber = Offline Autonomy
		var ai_on := _is_ai_online(vid)
		var led_pos := Vector2(tr.end.x - 12.0, tr.position.y + 5.0)
		if ai_on:
			M.draw_led(self, led_pos, true)
		elif not is_camper:
			draw_rect(Rect2(led_pos, Vector2(8.0, 8.0)), M.COL_LINE, true)
			draw_rect(Rect2(led_pos + Vector2(1.0, 1.0), Vector2(6.0, 6.0)), Color("#E6B84C"), true)
		_tile_hits.append({"rect": tr, "vid": vid})

	# Right Column: Selected Companion Profile Card
	if _selected_vid.is_empty():
		return
	var rx := div_x + (10.0 if _is_compact else 18.0)
	var rw := _lcd_rect.end.x - rx - (10.0 if _is_compact else 18.0)
	var ry := _lcd_rect.position.y + (10.0 if _is_compact else 16.0)
	var vdef := db.get_villager_def(_selected_vid) if db != null else {}
	var is_camper_sel := (villagers != null and not villagers.roster.has(_selected_vid))
	var vrec: Dictionary = villagers.roster.get(_selected_vid, {}) as Dictionary if villagers != null else {}
	var disp_name := db.get_npc_name(_selected_vid) if villagers.manager_only else String(vdef.get("name", _selected_vid))
	var p_zh := String(PERSONALITY_ZH.get(String(vdef.get("personality", "normal")), "友善"))
	var h_zh := String(HOBBY_ZH.get(String(vdef.get("hobby", "nature")), "自然派"))
	var bday := String(vdef.get("birthday", "5月12日"))
	var catchp := String(vdef.get("catchphrase", "呀呼"))

	# Section 1: Portrait + Name + Cozy AI / Autonomy Status Pill
	var p_sz := 44.0 if _is_compact else 64.0
	var p_bg := Color.html(String(vdef.get("nameplate_bg", "#EADAC6"))).lerp(Color("#F3EFE2"), 0.72)
	draw_rect(Rect2(rx, ry, p_sz, p_sz), M.COL_RULE, true)
	draw_rect(Rect2(rx + 1.0, ry + 1.0, p_sz - 2.0, p_sz - 2.0), p_bg, true)
	var sel_face := ValleyPocketUiTheme.get_character_face_icon(reg, "isle_manager_live" if villagers.manager_only and not villagers.manager_recipe.is_empty() else "isle_npc_%s" % _selected_vid)
	if sel_face != null:
		draw_texture_rect(sel_face, Rect2(rx + 3.0, ry + 3.0, p_sz - 6.0, p_sz - 6.0), false)

	var ix := rx + p_sz + (10.0 if _is_compact else 14.0)
	M.draw_text(self, f, Vector2(ix, ry + (14.0 if _is_compact else 20.0)), disp_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 12 if _is_compact else 16, M.COL_INK_DEEP)
	var meta_s := ("%s · %s · %s" % [p_zh, h_zh, bday]) if _is_compact else ("%s · %s · %s · 「%s」" % [p_zh, h_zh, bday, catchp])
	if villagers.manager_only:
		meta_s = "管理小屋"
	M.draw_text(self, f, Vector2(ix, ry + (30.0 if _is_compact else 40.0)), M.fit_text_px(meta_s, rx + rw - ix, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)

	var ai_live := _is_ai_online(_selected_vid)
	var st_pill := Rect2(ix, ry + (36.0 if _is_compact else 48.0), rx + rw - ix, 20.0 if _is_compact else 24.0)
	if is_camper_sel:
		M.draw_badge_pill(self, st_pill, "tent", "露营访客", Color("#FAF3DF"), M.COL_GOLD, M.COL_INK_DEEP)
	elif ai_live:
		M.draw_badge_pill(self, st_pill, "sparkle", "在线", Color("#EDF6EE"), M.COL_METER, M.COL_ACCENT_TEXT)
	else:
		var act_s := String(autonomy.call("get_activity_label", _selected_vid, _is_compact)) if (autonomy != null and autonomy.has_method("get_activity_label")) else "海岛漫步"
		M.draw_badge_pill(self, st_pill, "sun", act_s, Color("#FAF3DF"), M.COL_GOLD, Color("#5F4820"))

	# Section 2: 6 Duotone Hearts + Today Stamps
	var y2 := ry + p_sz + (14.0 if _is_compact else 22.0)
	M.draw_hairline(self, rx, y2 - 6.0, rw)
	var f_pts := int(vrec.get("friendship", 25))
	var tier := IsleVillagersScript.get_friendship_tier(f_pts) if not is_camper_sel else 0
	var tier_lbl := IsleVillagersScript.get_friendship_label(f_pts) if not is_camper_sel else "访客"
	if villagers.manager_only:
		tier_lbl = "管理者"
	M.draw_text(self, f, Vector2(rx, y2 + 12.0), tier_lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
	var hx := rx
	var hy := y2 + 18.0
	for hi in range(0 if villagers.manager_only else 6):
		var lit := (hi < tier)
		var hic := M.get_duotone_icon("heart", 12, not lit)
		if hic != null:
			draw_texture(hic, Vector2(hx + float(hi) * 16.0, hy))
	if bool(vrec.get("photo_given", false)):
		M.draw_badge_pill(self, Rect2(hx + 100.0, hy - 4.0, 68.0, 20.0), "star", "相框", Color("#FAF0CE"), M.COL_GOLD, Color("#5F4820"))

	var cur_dk := clock.get_current_day_key() if clock != null else 0
	var talked := (int(vrec.get("last_talk_day", -99)) == cur_dk)
	var gifted := (int(vrec.get("last_gift_day", -99)) == cur_dk)
	if not is_camper_sel and not _is_compact:
		M.draw_badge_pill(self, Rect2(rx + rw - 196.0, y2 + 6.0, 94.0, 24.0), "chat", "已寒暄" if talked else "待寒暄", Color("#EDF6EE") if talked else Color("#F3EFE2"), M.COL_METER if talked else M.COL_RULE, M.COL_ACCENT_TEXT if talked else M.COL_SCREEN_DIM)
		M.draw_badge_pill(self, Rect2(rx + rw - 96.0, y2 + 6.0, 96.0, 24.0), "gift", "已赠礼" if gifted else "可赠礼", Color("#EDF6EE") if gifted else Color("#FFF7E4"), M.COL_METER if gifted else M.COL_GOLD, M.COL_ACCENT_TEXT if gifted else M.COL_INK_DEEP)

	# Section 3: AI Crafted Workshop 3-Slot 3D Showcase
	var y3 := hy + (22.0 if _is_compact else 34.0)
	M.draw_hairline(self, rx, y3 - 6.0, rw)
	var ugc_ids: Array = vrec.get("ugc_crafted", []) as Array
	var show_ids: Array = ugc_ids if not ugc_ids.is_empty() else (vdef.get("house_items", []) as Array)
	var ws_lbl := ("手作 %d 件" % ugc_ids.size()) if not ugc_ids.is_empty() else ("家中陈设" if villagers.manager_only else "钟爱陈设")
	M.draw_badge_pill(self, Rect2(rx, y3, 186.0 if _is_compact else 230.0, 20.0 if _is_compact else 24.0), "cube_plus", ws_lbl, Color("#FAF0CE"), M.COL_GOLD, Color("#5F4820"))

	var slot_sz := 38.0 if _is_compact else 58.0
	var slot_y := y3 + (26.0 if _is_compact else 34.0)
	var sel_si := clampi(_selected_ugc_slot, 0, maxi(0, mini(3, show_ids.size()) - 1))
	for si in range(3):
		var sr := Rect2(rx + float(si) * (slot_sz + (12.0 if _is_compact else 18.0)), slot_y, slot_sz, slot_sz)
		var is_sel_u := (si < show_ids.size() and si == sel_si)
		draw_rect(sr, M.COL_HOT if is_sel_u else M.COL_RULE, true)
		draw_rect(sr.grow(-2.0 if is_sel_u else -1.0), Color("#FFF7E4") if is_sel_u else Color("#F3EFE2"), true)
		if si < show_ids.size():
			var iid := String(show_ids[si])
			var tex: Texture2D = thumb_baker.call("get_thumb", iid, "") as Texture2D if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
			if tex != null:
				draw_texture_rect(tex, Rect2(sr.position + Vector2(3.0, 3.0), sr.size - Vector2(6.0, 6.0)), false)
			else:
				var ic2 := M.get_duotone_icon("sofa", 12 if _is_compact else 24)
				if ic2 != null:
					draw_texture(ic2, Vector2(roundf(sr.position.x + (slot_sz - float(12 if _is_compact else 24)) * 0.5), roundf(sr.position.y + (slot_sz - float(12 if _is_compact else 24)) * 0.5)))
			_ugc_hits.append({"rect": sr, "idx": si})
	# P2-02: Full-width wrapped name strip below workshop slots so even 16-char Chinese UGC names NEVER truncate!
	if not show_ids.is_empty():
		var sel_iid := String(show_ids[sel_si])
		var sel_nm := db.get_item_name(sel_iid) if db != null else sel_iid
		var nm_lines := M.wrap_text_px("「%s」" % sel_nm, rw, 12)
		var ny := slot_y + slot_sz + (15.0 if _is_compact else 18.0)
		for li in range(mini(2, nm_lines.size())):
			M.draw_text(self, f, Vector2(rx, ny + float(li) * 15.0), nm_lines[li], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)

	# Section 4: Footer Actions (Visit House neutral + single Coral CTA!)
	if is_camper_sel:
		M.draw_icon_keycap(self, _cta_rect, "tent", "邀请移居", "coral")
	else:
		M.draw_icon_keycap(self, _visit_rect, "home", "拜访", "normal")
		M.draw_icon_keycap(self, _cta_rect, "gift", "赠礼", "coral")
