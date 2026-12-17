extends Control
class_name IsleConcertModal
## Dual-Resolution (1320x828 & 540x360) Acoustic Concert Request & Home Vinyl Jukebox Modal.
## <= 2 Layers (Chassis -> Single Recessed LCD + 1px hairlines), pure [close] icon, single Coral CTA, zero pure black!
## Modes:
##   - "live_concert": Saturday 18:00-23:59 (or 3-star debut) plaza live song request w/ Musician Xian (弦音)
##   - "jukebox": Indoor record player / camp radio vinyl registration & playback

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleConcertScript = preload("res://scripts/isle/facilities/isle_concert.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleItemModelForgeScript = preload("res://scripts/isle/world/isle_item_model_forge.gd")

signal request_live_song_requested(req_mode: String, arg: String)
signal finish_live_concert_requested()
signal register_pocket_record_requested(pocket_slot: int)
signal play_jukebox_song_requested(song_id: String)
signal closed()

const MOOD_PASTEL := {
	"breezy": Color("#EAF3F8"),
	"cozy": Color("#FCF2D2"),
	"wistful": Color("#EBF2E2"),
	"adventure": Color("#FAE8DF"),
}

var db: IsleContentDBScript
var concert: IsleConcertScript
var pockets: IslePocketsScript

var is_open: bool = false
var mode: String = "live_concert" # "live_concert" | "jukebox"
var is_playing_live: bool = false
var _is_compact: bool = false
var _selected_song_id: String = "song_01"
var _status_msg: String = ""
var _eq_time: float = 0.0
var _eq_decay: float = 1.0
var _cover_tex_cache: Dictionary = {} # song_id -> ImageTexture

var _panel_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
var _body_rect: Rect2 = Rect2()
var _cta_rect: Rect2 = Rect2()
var _sec_rect: Rect2 = Rect2()
var _card_hits: Array[Dictionary] = []


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func setup(p_db: IsleContentDBScript, p_concert: IsleConcertScript, p_pockets: IslePocketsScript) -> void:
	db = p_db
	concert = p_concert
	pockets = p_pockets


func open_modal(p_mode: String = "live_concert") -> void:
	mode = "jukebox" if p_mode == "jukebox" else "live_concert"
	is_open = true
	visible = true
	_status_msg = ""
	if concert != null:
		if mode == "jukebox" and not concert.active_indoor_song_id.is_empty():
			_selected_song_id = concert.active_indoor_song_id
		elif mode == "jukebox" and not concert.jukebox_tracks.is_empty():
			_selected_song_id = concert.jukebox_tracks[0]
		elif not concert.last_song_id.is_empty():
			_selected_song_id = concert.last_song_id
		else:
			_selected_song_id = "song_01"
	_compute_layout()
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	visible = false
	closed.emit()


func set_status(msg: String) -> void:
	_status_msg = msg
	queue_redraw()


func get_panel_rect() -> Rect2:
	_compute_layout()
	return _panel_rect


func _process(delta: float) -> void:
	if not is_open:
		return
	if DisplayServer.get_name() == "headless":
		return
	var active_audio := is_playing_live or (mode == "jukebox" and concert != null and not concert.active_indoor_song_id.is_empty())
	if active_audio:
		_eq_time += delta
		_eq_decay = 1.0
		queue_redraw()
	elif _eq_decay > 0.01:
		_eq_decay = maxf(0.0, _eq_decay - delta / 0.14)
		queue_redraw()


func _get_cover_tex(sdef: Dictionary) -> Texture2D:
	var sid := String(sdef.get("id", "song_01"))
	if _cover_tex_cache.has(sid):
		return _cover_tex_cache[sid] as Texture2D
	var img := IsleItemModelForgeScript.build_song_cover_image(sdef)
	var tex := ImageTexture.create_from_image(img)
	_cover_tex_cache[sid] = tex
	return tex


func _find_pocket_record_for_register() -> int:
	## P2-04: Strictly prefer the currently selected song's unregistered vinyl in pockets BEFORE falling back!
	if pockets == null or concert == null:
		return -1
	var sel_iid := "music_%s" % _selected_song_id
	if not _selected_song_id.is_empty() and not concert.jukebox_tracks.has(_selected_song_id):
		for i in range(pockets.slots.size()):
			var sd := pockets.get_slot(i)
			if not sd.is_empty() and String(sd.get("id", "")) == sel_iid:
				return i
	for i in range(pockets.slots.size()):
		var sd2 := pockets.get_slot(i)
		if sd2.is_empty():
			continue
		var iid := String(sd2.get("id", ""))
		if iid.begins_with("music_song_"):
			var song_id := iid.trim_prefix("music_")
			if not concert.jukebox_tracks.has(song_id):
				return i
	return -1


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_is_compact = (vs.x <= 760.0 or vs.y <= 480.0)
	var pw := 516.0 if _is_compact else 828.0
	var ph := 340.0 if _is_compact else 508.0
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)

	if _is_compact:
		_close_rect = Rect2(px + pw - 10.0 - 26.0, py + 6.0, 26.0, 24.0)
		_body_rect = Rect2(px + 10.0, py + 42.0, 496.0, 254.0)
		_cta_rect = Rect2(px + pw - 10.0 - 124.0, py + ph - 34.0, 124.0, 28.0)
		_sec_rect = Rect2(_cta_rect.position.x - 86.0 - 6.0, py + ph - 34.0, 86.0, 28.0)
	else:
		_close_rect = Rect2(px + pw - 16.0 - 32.0, py + 10.0, 32.0, 30.0)
		_body_rect = Rect2(px + 16.0, py + 54.0, 796.0, 394.0)
		_cta_rect = Rect2(px + pw - 16.0 - 156.0, py + ph - 48.0, 156.0, 36.0)
		_sec_rect = Rect2(_cta_rect.position.x - 118.0 - 8.0, py + ph - 48.0, 118.0, 36.0)


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if not mb.pressed:
			return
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
		if _cta_rect.has_point(mp):
			ValleyPocketUiTheme.play_sfx("confirm", self)
			if mode == "live_concert":
				if is_playing_live:
					finish_live_concert_requested.emit()
				else:
					request_live_song_requested.emit("title", _selected_song_id)
			else:
				if concert != null and concert.active_indoor_song_id == _selected_song_id:
					play_jukebox_song_requested.emit("")
				else:
					play_jukebox_song_requested.emit(_selected_song_id)
			accept_event()
			return
		if _sec_rect.has_point(mp):
			ValleyPocketUiTheme.play_sfx("tab", self)
			if mode == "live_concert":
				if is_playing_live:
					finish_live_concert_requested.emit()
				else:
					request_live_song_requested.emit("mood", "random")
			else:
				var pslot := _find_pocket_record_for_register()
				if pslot >= 0:
					register_pocket_record_requested.emit(pslot)
			accept_event()
			return
		for ch in _card_hits:
			if (ch["rect"] as Rect2).has_point(mp):
				var sid := String(ch["song_id"])
				if sid != _selected_song_id:
					_selected_song_id = sid
					_status_msg = ""
					ValleyPocketUiTheme.play_sfx("tab", self)
					queue_redraw()
				accept_event()
				return


func _draw() -> void:
	if not is_open or db == null:
		return
	_compute_layout()
	_card_hits.clear()
	var f := M.get_body_font()
	if f == null:
		return

	draw_rect(Rect2(Vector2.ZERO, size), M.COL_BACKDROP, true)
	M.draw_chassis(self, _panel_rect, true, M.COL_PANEL)

	var songs := db.get_all_songs()
	var sel_def := db.get_song_def(_selected_song_id)
	if sel_def.is_empty() and not songs.is_empty():
		sel_def = songs[0] as Dictionary
		_selected_song_id = String(sel_def.get("id", "song_01"))

	var title_s := ""
	if mode == "live_concert":
		title_s = "弦音点歌台" if _is_compact else "晴风广场音乐会 · 弦音木吉他点歌台"
	else:
		title_s = "居家黑胶唱机" if _is_compact else "居家黑胶唱机 · 已藏原声唱片播放"

	var owned_cnt := concert.collected_songs.size() if (concert != null and mode == "live_concert") else (concert.jukebox_tracks.size() if concert != null else 0)
	var badge_w := 86.0 if _is_compact else 112.0
	var badge_r := Rect2(_close_rect.position.x - badge_w - 8.0, _close_rect.position.y + 1.0, badge_w, _close_rect.size.y - 2.0)
	M.draw_module_header(self, _panel_rect, title_s, f, _is_compact, badge_r.position.x - 8.0, true, not _is_compact)
	M.draw_badge_pill(self, badge_r, "vinyl", "%d / 12" % owned_cnt, Color("#FAF3DF"), M.COL_GOLD, M.COL_INK_DEEP)
	M.draw_icon_keycap(self, _close_rect, "close", "", "normal")

	# Single Recessed LCD body (<= 2 layers!)
	M.draw_lcd_screen(self, _body_rect, false, true)
	var bx := _body_rect.position.x
	var by := _body_rect.position.y
	var bw := _body_rect.size.x

	# 1. Top Now-Playing Track Strip + 12-band 2px-stepped Dark EQ Oscilloscope
	var top_h := 38.0 if _is_compact else 68.0
	var pad := 8.0 if _is_compact else 14.0
	var cov_sz := 28.0 if _is_compact else 48.0
	var cov_r := Rect2(bx + pad, by + (5.0 if _is_compact else 10.0), cov_sz, cov_sz)
	var sel_tex := _get_cover_tex(sel_def)
	if sel_tex != null:
		draw_texture_rect(sel_tex, cov_r, false)
	draw_rect(cov_r, M.COL_LINE, false, 1.0)

	var eq_w := 112.0 if _is_compact else 184.0
	var eq_h := 28.0 if _is_compact else 44.0
	var eq_r := Rect2(bx + bw - pad - eq_w, by + (5.0 if _is_compact else 12.0), eq_w, eq_h)
	draw_rect(eq_r, Color("#5A544A"), true)
	draw_rect(eq_r.grow(-1.0), Color("#403C37"), true)
	var n_bars := 10 if _is_compact else 12
	var bar_w := 8.0 if _is_compact else 10.0
	var bar_gap := 3.0 if _is_compact else 4.0
	var bars_tot := float(n_bars) * bar_w + float(n_bars - 1) * bar_gap
	var b_x0 := roundf(eq_r.position.x + (eq_r.size.x - bars_tot) * 0.5)
	var eq_inner_h := eq_r.size.y - 6.0
	var stepped_t := floorf(_eq_time * 18.0) / 18.0
	var is_hl := (DisplayServer.get_name() == "headless")
	var playing_now := is_playing_live or (mode == "jukebox" and concert != null and not concert.active_indoor_song_id.is_empty())
	var song_bpm := float(int(sel_def.get("bpm", 96)))
	for bi in range(n_bars):
		var h_frac := 0.22 + 0.14 * sin(float(bi) * 0.9)
		if is_hl:
			h_frac = clampf(0.28 + 0.44 * absf(sin(float(bi) * 0.72 + float(int(sel_def.get("num", 1))) * 0.5)), 0.16, 0.88)
		elif playing_now:
			var wave := 0.5 + 0.5 * sin(stepped_t * (song_bpm / 15.0) + float(bi) * 0.65)
			var wave2 := 0.5 + 0.5 * cos(stepped_t * 5.2 - float(bi) * 0.41)
			h_frac = clampf(0.18 + (wave * 0.55 + wave2 * 0.32), 0.16, 0.94)
		else:
			var d_u := IsleMotionScript.ease_out_ui(_eq_decay)
			h_frac = lerpf(0.14, 0.42, d_u)
		var px_h := maxf(4.0, floorf((h_frac * eq_inner_h) * 0.5) * 2.0)
		var bar_x := b_x0 + float(bi) * (bar_w + bar_gap)
		var bar_bot := eq_r.end.y - 3.0
		var y_cur := bar_bot - px_h
		draw_rect(Rect2(bar_x, y_cur, bar_w, px_h), Color("#8FD6A0"), true)
		if px_h >= eq_inner_h * 0.45:
			var mid_h := px_h - floorf((eq_inner_h * 0.45) * 0.5) * 2.0
			draw_rect(Rect2(bar_x, y_cur, bar_w, mid_h), Color("#E6B84C"), true)
		if px_h >= eq_inner_h * 0.72:
			draw_rect(Rect2(bar_x, y_cur, bar_w, 4.0), Color("#F08A5D"), true)

	var info_x := cov_r.end.x + (8.0 if _is_compact else 12.0)
	var info_w := eq_r.position.x - info_x - 8.0
	var s_num := int(sel_def.get("num", 1))
	var s_title := String(sel_def.get("title", "晴风晚风"))
	var s_genre := String(sel_def.get("genre", "海岛民谣"))
	if _is_compact:
		M.draw_text(self, f, Vector2(info_x, by + 17.0), M.fit_text_px("%02d · %s" % [s_num, s_title], info_w, 12), HORIZONTAL_ALIGNMENT_LEFT, info_w, 12, M.COL_INK_DEEP, true)
		M.draw_text(self, f, Vector2(info_x, by + 32.0), M.fit_text_px("%s · %d BPM" % [s_genre, int(song_bpm)], info_w, 12), HORIZONTAL_ALIGNMENT_LEFT, info_w, 12, M.COL_SCREEN_DIM)
	else:
		M.draw_text(self, f, Vector2(info_x, by + 28.0), M.fit_text_px("%02d · %s" % [s_num, s_title], info_w, 16), HORIZONTAL_ALIGNMENT_LEFT, info_w, 16, M.COL_INK_DEEP, true)
		var sub_hint := "本周首场点歌赠送实体黑胶唱片" if mode == "live_concert" else ("正在室内循环播放" if (concert != null and concert.active_indoor_song_id == _selected_song_id) else "点击下方按钮在屋内播放已登记唱片")
		M.draw_text(self, f, Vector2(info_x, by + 50.0), M.fit_text_px("%s · %d BPM · %s" % [s_genre, int(song_bpm), sub_hint], info_w, 12), HORIZONTAL_ALIGNMENT_LEFT, info_w, 12, M.COL_SCREEN_DIM)

	var hl_y := by + top_h + (4.0 if _is_compact else 8.0)
	M.draw_hairline(self, bx + pad, hl_y, bw - pad * 2.0)

	# 2. 4x3 Matrix of all 12 original acoustic songs (ZERO scrollbars!)
	var g_pad_x := 8.0 if _is_compact else 14.0
	var col_gap := 6.0 if _is_compact else 10.0
	var row_gap := 6.0 if _is_compact else 10.0
	var cw := 115.0 if _is_compact else 184.0
	var ch := 56.0 if _is_compact else 88.0
	var gx0 := roundf(bx + (bw - (4.0 * cw + 3.0 * col_gap)) * 0.5)
	var gy0 := hl_y + (6.0 if _is_compact else 10.0)

	for idx in range(mini(12, songs.size())):
		var sd := songs[idx] as Dictionary
		var sid := String(sd.get("id", ""))
		var col := idx % 4
		var row := idx / 4
		var cr := Rect2(gx0 + float(col) * (cw + col_gap), gy0 + float(row) * (ch + row_gap), cw, ch)
		var is_sel := (sid == _selected_song_id)
		var is_owned := false
		if concert != null:
			is_owned = concert.collected_songs.has(sid) if mode == "live_concert" else concert.jukebox_tracks.has(sid)
		var is_now_playing := (mode == "jukebox" and concert != null and concert.active_indoor_song_id == sid)
		var bd := M.COL_HOT if is_sel else (M.COL_METER if is_now_playing else M.COL_RULE)
		var bg := Color("#FFF7E4") if is_sel else (Color("#E8F6EB") if is_now_playing else Color("#F3EFE2"))
		draw_rect(cr, bd, true)
		draw_rect(cr.grow(-2.0 if is_sel else -1.0), bg, true)

		var ctex := _get_cover_tex(sd)
		var g_name := String(sd.get("genre", "海岛民谣"))
		var g_bg: Color = MOOD_PASTEL.get(String(sd.get("mood", "breezy")), Color("#EBF2E2")) as Color
		if _is_compact:
			var sm_r := Rect2(cr.position.x + 6.0, cr.position.y + 6.0, 22.0, 22.0)
			if ctex != null:
				draw_texture_rect(ctex, sm_r, false)
			draw_rect(sm_r, M.COL_LINE, false, 1.0)
			M.draw_led(self, Vector2(cr.end.x - 14.0, cr.position.y + 6.0), is_owned)
			M.draw_text(self, f, Vector2(cr.position.x + 32.0, cr.position.y + 20.0), M.fit_text_px(String(sd.get("title", "")), 66.0, 12), HORIZONTAL_ALIGNMENT_LEFT, 66.0, 12, M.COL_INK_DEEP)
			var tag_r := Rect2(cr.position.x + 6.0, cr.position.y + 34.0, cw - 12.0, 16.0)
			draw_rect(tag_r, M.COL_RULE, true)
			draw_rect(tag_r.grow(-1.0), g_bg, true)
			M.draw_text(self, f, Vector2(tag_r.position.x + 2.0, tag_r.position.y + 12.0), M.fit_text_px(g_name, tag_r.size.x - 4.0, 12), HORIZONTAL_ALIGNMENT_CENTER, tag_r.size.x - 4.0, 12, M.COL_SCREEN_DIM)
		else:
			var lg_r := Rect2(cr.position.x + 10.0, cr.position.y + 10.0, 36.0, 36.0)
			if ctex != null:
				draw_texture_rect(ctex, lg_r, false)
			draw_rect(lg_r, M.COL_LINE, false, 1.0)
			M.draw_led(self, Vector2(cr.end.x - 16.0, cr.position.y + 10.0), is_owned)
			var t_str := "%02d %s" % [int(sd.get("num", idx + 1)), String(sd.get("title", ""))]
			M.draw_text(self, f, Vector2(lg_r.end.x + 8.0, cr.position.y + 26.0), M.fit_text_px(t_str, cw - 72.0, 12), HORIZONTAL_ALIGNMENT_LEFT, cw - 72.0, 12, M.COL_INK_DEEP, is_sel)
			var st_lbl := "播放中" if is_now_playing else ("已藏" if is_owned else "未藏")
			M.draw_text(self, f, Vector2(lg_r.end.x + 8.0, cr.position.y + 44.0), st_lbl, HORIZONTAL_ALIGNMENT_LEFT, 72.0, 12, M.COL_ACCENT_TEXT if is_owned else M.COL_SCREEN_DIM)
			var tag_r2 := Rect2(cr.position.x + 10.0, cr.end.y - 28.0, cw - 20.0, 20.0)
			draw_rect(tag_r2, M.COL_RULE, true)
			draw_rect(tag_r2.grow(-1.0), g_bg, true)
			M.draw_text(self, f, Vector2(tag_r2.position.x + 4.0, tag_r2.position.y + 14.0), "%s · %d" % [g_name, int(sd.get("bpm", 96))], HORIZONTAL_ALIGNMENT_CENTER, tag_r2.size.x - 8.0, 12, M.COL_SCREEN_DIM)
		_card_hits.append({"rect": cr, "song_id": sid})

	# 3. Footer: status badge pill + secondary action + single Coral CTA
	var pslot := _find_pocket_record_for_register()
	var show_sec := (mode == "live_concert") or (pslot >= 0)
	var pill_end_x := (_sec_rect.position.x - 8.0) if show_sec else (_cta_rect.position.x - 10.0)
	var pill_r := Rect2(_body_rect.position.x, _cta_rect.position.y, maxf(100.0, pill_end_x - _body_rect.position.x), _cta_rect.size.y)
	var foot_txt := _status_msg
	if foot_txt.is_empty():
		if mode == "live_concert":
			foot_txt = "周六首场完听赠黑胶" if _is_compact else "已藏黑胶 %d / 12 · 周六首场点歌获赠实体黑胶唱片" % owned_cnt
		else:
			foot_txt = "已登记 %d / 12 首" % owned_cnt if _is_compact else "已登记 %d / 12 首唱片 · 可将口袋里的黑胶登记至唱机" % owned_cnt
	M.draw_badge_pill(self, pill_r, "vinyl", foot_txt, Color("#F3EFE2"), M.COL_RULE, M.COL_SCREEN_INK)

	if mode == "live_concert":
		if is_playing_live:
			M.draw_icon_keycap(self, _sec_rect, "sparkle", "跳过" if _is_compact else "跳至终曲", "normal")
			M.draw_icon_keycap(self, _cta_rect, "guitar", "结束演奏" if _is_compact else "谢幕领黑胶", "coral")
		else:
			M.draw_icon_keycap(self, _sec_rect, "sparkle", "随心点" if _is_compact else "随心点歌", "normal")
			M.draw_icon_keycap(self, _cta_rect, "guitar", "点播演奏", "coral")
	else:
		if pslot >= 0:
			M.draw_icon_keycap(self, _sec_rect, "vinyl", "登记" if _is_compact else "登记唱片", "mint")
		var can_play := concert != null and concert.jukebox_tracks.has(_selected_song_id)
		var is_cur := concert != null and concert.active_indoor_song_id == _selected_song_id and not _selected_song_id.is_empty()
		M.draw_icon_keycap(self, _cta_rect, "music", "停止播放" if is_cur else "播放唱片", "coral" if can_play else "locked")
