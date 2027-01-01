extends Control
class_name IsleCritterpediaModal
## Cozy Rounded MaiBot Millennium 3-Tab Critterpedia App (Fish / Bugs / Sea Creatures).
## - Real 32x32 pixel silhouettes from IsleCritterSpriteForge for ALL uncaught species (zero sterile '?').
## - Living animated specimen showcase window (_process active ONLY while open):
##     * Caught Fish / Sea Creature: gentle sine swim bob + 3 slow rising translucent aqua bubbles
##     * Caught Bug: 4.5Hz 2-frame wing-flap animation + hover bob
## - Labeled fish morph pills (`常规/月白/墨影/流金`), unified Millennium pagination bar,
##   interactive KeycapState hover/press feedback, and tab SFX.
## - Strictly zero-overflow at 1320x828, 800x500, and 540x360.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleCritterpediaScript = preload("res://scripts/isle/meta/isle_critterpedia.gd")
const IsleClockScript = preload("res://scripts/isle/world/isle_clock.gd")
const IsleCritterSpriteForgeScript = preload("res://scripts/isle/world/isle_critter_sprite_forge.gd")

signal closed()
signal birds_requested()

const SILHOUETTE_MODULATE: Color = Color(0.26, 0.21, 0.19, 0.44)

const TABS: Array[Dictionary] = [
	{"id": "fish", "label": "鱼类", "icon": "fish"},
	{"id": "bug", "label": "昆虫", "icon": "butterfly"},
	{"id": "sea", "label": "海产", "icon": "snorkel"},
	{"id":"birds","label":"鸟类","icon":"leaf"},
]

const HABITAT_ZH := {
	"river": "溪流",
	"pond": "池塘",
	"clifftop": "悬崖河",
	"river_mouth": "河口",
	"sea": "大海",
	"pier": "栈桥",
	"deep_sea": "外海",
	"flying": "空中",
	"flowers": "花丛",
	"trees": "树干",
	"stumps": "树桩",
	"rocks": "岩石",
	"water_surface": "水面",
	"ground": "草地",
}

const FISH_MORPH_PILLS: Array[Dictionary] = [
	{"label": "常规", "keys": ["classic", "normal"], "dot": Color("#7EA88E")},
	{"label": "斑纹", "keys": ["spotted"], "dot": Color("#C98A5B")},
	{"label": "月白", "keys": ["amber_sheen", "albino"], "dot": Color("#ECE7DA")},
	{"label": "墨影", "keys": ["midnight_gleam", "melanistic"], "dot": Color("#5B5754")},
	{"label": "流金", "keys": ["sakura_tint", "gold"], "dot": Color("#E4B64D")},
]

var db: IsleContentDBScript
var critterpedia: IsleCritterpediaScript
var clock: IsleClockScript
var thumb_baker: Variant = null

var is_open: bool = false
var _tab_id: String = "fish"
var _selected_id: String = ""
var _page: int = 0
var _only_now: bool = false
var _preview_morph_idx: int = 0
var _is_compact: bool = false
var _tier: int = M.TIER_DESKTOP
var _anim_t: float = 0.0
var _tab_anim_elapsed: float = 1.0
var _kstate: M.KeycapState = M.KeycapState.new()

var _panel_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
var _now_btn_rect: Rect2 = Rect2()
var _tab_rects: Array[Rect2] = []
var _cell_rects: Array[Dictionary] = []
var _morph_rects: Array[Dictionary] = []
var _pag_rects: Dictionary = {}
var _total_pages: int = 1
var _layout_dirty: bool = true
var _layout_vp_size: Vector2 = Vector2(-1.0, -1.0)
var _sprite_cache: Dictionary = {} # cid -> Texture2D (time-sliced cold rasterization)
var _pending_sprites: Array[String] = []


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


func _needs_active_process() -> bool:
	if not is_open or not visible or DisplayServer.get_name() == "headless":
		return false
	if _tab_anim_elapsed < IsleMotionScript.TAB_SWITCH_DUR_S and not IsleMotionScript.is_reduced_motion():
		return true
	if not _pending_sprites.is_empty():
		return true
	if not IsleMotionScript.is_reduced_motion() and critterpedia != null and not _selected_id.is_empty() and critterpedia.has_caught(_selected_id):
		return true
	return false


func _sync_process_state() -> void:
	set_process(_needs_active_process())


func _get_or_queue_sprite(cid: String) -> Texture2D:
	if _sprite_cache.has(cid):
		return _sprite_cache[cid] as Texture2D
	if DisplayServer.get_name() == "headless":
		var tex_h := IsleCritterSpriteForgeScript.build_critter_texture(cid, db)
		if tex_h != null:
			_sprite_cache[cid] = tex_h
		return tex_h
	if not _pending_sprites.has(cid):
		_pending_sprites.append(cid)
	return null


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_process(false)
	resized.connect(_on_resized)


func _on_resized() -> void:
	if is_open:
		_layout_dirty = true
		_compute_layout()
		queue_redraw()


func setup(p_db: IsleContentDBScript, p_critterpedia: IsleCritterpediaScript, p_clock: IsleClockScript, p_baker: Variant = null) -> void:
	db = p_db
	critterpedia = p_critterpedia
	clock = p_clock
	thumb_baker = p_baker


var journal

func get_journal():
	if journal==null:
		journal=preload("res://scripts/isle/pasture/journal.gd").new()
		add_child(journal)
		journal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		journal.closed.connect(func():
			is_open=false
			hide()
			z_index=0
			closed.emit()
		)
	return journal

func reading_journal()->bool:
	return journal!=null and journal.is_open

func show_journal(controller,page,pid,aid,data):
	IsleMotionScript.cancel_motion(self)
	scale=Vector2.ONE
	is_open=true
	show()
	z_index=1
	# The album can be open below the loupe. Match pointer order to draw order.
	move_to_front()
	set_process(false)
	get_journal().open(controller,page,pid,aid,data)
	queue_redraw()

func open_modal(initial_tab: String = "fish") -> void:
	if reading_journal(): journal.close_modal()
	_tab_id = initial_tab if initial_tab in ["fish", "bug", "sea"] else "fish"
	is_open = true
	visible = true
	_page = 0
	_only_now = false
	_preview_morph_idx = 0
	_anim_t = 0.0
	_tab_anim_elapsed = IsleMotionScript.TAB_SWITCH_DUR_S
	_kstate.reset(self)
	_ensure_selection()
	_layout_dirty = true
	_compute_layout()
	_sync_process_state()
	IsleMotionScript.animate_modal_open(self)
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func close_modal() -> void:
	if reading_journal():
		journal.close_modal()
		return
	if not is_open:
		return
	is_open = false
	set_process(false)
	_pending_sprites.clear()
	_kstate.reset(self)
	IsleMotionScript.animate_modal_close(self, func() -> void:
		if not is_open:
			_cell_rects.clear()
			_morph_rects.clear()
			_pag_rects.clear()
		closed.emit()
	)


func get_panel_rect() -> Rect2:
	_compute_layout()
	return _panel_rect


var _idle_redraw_acc: float = 0.0


func _process(delta: float) -> void:
	if not is_open or not visible:
		set_process(false)
		return
	_anim_t += delta
	var baked_any := false
	var bake_budget := 3
	while bake_budget > 0 and not _pending_sprites.is_empty():
		var cid := String(_pending_sprites.pop_front())
		if not _sprite_cache.has(cid):
			var t := IsleCritterSpriteForgeScript.build_critter_texture(cid, db)
			if t != null:
				_sprite_cache[cid] = t
				baked_any = true
		bake_budget -= 1
	if _tab_anim_elapsed < IsleMotionScript.TAB_SWITCH_DUR_S and not IsleMotionScript.is_reduced_motion():
		_tab_anim_elapsed += delta
		_idle_redraw_acc = 0.0
		queue_redraw()
		return
	if baked_any:
		queue_redraw()
		if not _needs_active_process():
			set_process(false)
		return
	# Cached ids popped this frame bake nothing, but the queue can still hold uncached cells.
	if not _pending_sprites.is_empty():
		return
	if not IsleMotionScript.is_reduced_motion() and critterpedia != null and not _selected_id.is_empty() and critterpedia.has_caught(_selected_id):
		_idle_redraw_acc += delta
		if _idle_redraw_acc >= 0.0416:
			_idle_redraw_acc = 0.0
			queue_redraw()
	else:
		set_process(false)


func _current_list() -> Array:
	if db == null:
		return []
	var base: Array = db.fish if _tab_id == "fish" else (db.bugs if _tab_id == "bug" else db.sea_creatures)
	if not _only_now or clock == null:
		return base
	var dt := clock.get_datetime()
	var cur_month := int(dt.get("month", 6))
	var cur_hour := int(dt.get("hour", 10))
	var hemi := clock.hemisphere
	var filtered: Array = []
	for item in base:
		var d := item as Dictionary
		var active_ms := IsleContentDBScript.effective_months(d, hemi)
		var hrs := d.get("hours", [0, 24]) as Array
		if active_ms.has(cur_month) and IsleContentDBScript.is_hour_in_window(cur_hour, hrs):
			filtered.append(d)
	return filtered


func _ensure_selection() -> void:
	var arr := _current_list()
	for x in arr:
		if String((x as Dictionary).get("id", "")) == _selected_id:
			return
	_selected_id = String((arr[0] as Dictionary).get("id", "")) if not arr.is_empty() else ""
	_preview_morph_idx = 0


func _collect_hit_rects() -> Dictionary:
	var hits: Dictionary = {"close": _close_rect}
	if _now_btn_rect.has_area():
		hits["now_filter"] = _now_btn_rect
	for ti in range(_tab_rects.size()):
		hits["tab_%d" % ti] = _tab_rects[ti]
	for ci in range(_cell_rects.size()):
		hits["cell_%d" % ci] = _cell_rects[ci]["rect"] as Rect2
	for mi in range(_morph_rects.size()):
		hits["morph_%d" % mi] = _morph_rects[mi]["rect"] as Rect2
	var pr: Rect2 = _pag_rects.get("prev_rect", Rect2()) as Rect2
	var nr: Rect2 = _pag_rects.get("next_rect", Rect2()) as Rect2
	if pr.has_area():
		hits["pag_prev"] = pr
	if nr.has_area():
		hits["pag_next"] = nr
	return hits


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_tier = M.ui_tier(vs)
	_is_compact = (_tier == M.TIER_TINY)
	var is_large := (_tier == M.TIER_DESKTOP and vs.x >= 860.0 and vs.y >= 530.0)
	var pw: float = minf(vs.x - 16.0, 520.0 if _is_compact else (616.0 if _tier == M.TIER_WIDE_SHORT else (846.0 if is_large else 636.0)))
	var ph: float = minf(vs.y - 16.0, 344.0 if _is_compact else (344.0 if _tier == M.TIER_WIDE_SHORT else (524.0 if is_large else 396.0)))
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)

	var pad := 10.0 if not is_large else 16.0
	var hdr_y := py + pad
	var hdr_h := 24.0 if not is_large else 30.0
	var close_w := 26.0 if _is_compact else (32.0 if is_large else 28.0)
	_close_rect = Rect2(px + pw - pad - close_w, hdr_y, close_w, hdr_h)
	var now_w := 98.0 if not is_large else 108.0
	_now_btn_rect = Rect2(_close_rect.position.x - now_w - 6.0, hdr_y, now_w, hdr_h)

	var tab_gap_y := 6.0 if not is_large else 10.0
	_tab_rects.clear()
	var tx := px + pad
	var ty := hdr_y + hdr_h + tab_gap_y
	var tw := minf(106.0 if _is_compact else 112.0, floorf((pw-pad*2.-18.)/4.))
	var th := 22.0 if not is_large else 28.0
	for _i in range(TABS.size()):
		_tab_rects.append(Rect2(tx, ty, tw, th))
		tx += tw + 6.0

	var body_y := ty + th + tab_gap_y
	var body_h := py + ph - pad - body_y
	var split_gap := 8.0 if not is_large else 14.0
	var left_w := 240.0 if _is_compact else (298.0 if _tier == M.TIER_WIDE_SHORT else (roundf((pw - pad * 2.0 - split_gap) * 0.57) if is_large else 312.0))

	_cell_rects.clear()
	var list := _current_list()
	var cols := 4 if _is_compact else (6 if is_large else 5)
	var rows_vis := 5 if is_large else 4
	var per_page := cols * rows_vis
	_total_pages = maxi(1, int(ceil(float(list.size()) / float(per_page))))
	_page = clampi(_page, 0, _total_pages - 1)
	var pag_h := 20.0 if not is_large else 24.0
	var pag_reserve := (pag_h + 4.0) if _total_pages > 1 else 0.0
	var gap := 4.0 if not is_large else 6.0
	var lpad := 6.0 if not is_large else 8.0
	var grid_w := left_w - lpad * 2.0
	var cw := floorf((grid_w - gap * float(cols - 1)) / float(cols))
	var ch := floorf((body_h - lpad * 2.0 - pag_reserve - gap * float(rows_vis - 1)) / float(rows_vis))
	var s0 := _page * per_page
	for k in range(mini(per_page, list.size() - s0)):
		var r_i := k / cols
		var c_i := k % cols
		var cd := list[s0 + k] as Dictionary
		_cell_rects.append({
			"rect": Rect2(px + pad + lpad + float(c_i) * (cw + gap), body_y + lpad + float(r_i) * (ch + gap), cw, ch),
			"id": String(cd["id"]),
		})
	var pag_r := Rect2(px + pad + 6.0, body_y + body_h - pag_h - 4.0, left_w - 12.0, pag_h)
	_pag_rects = _calc_pag_rects(pag_r, _total_pages, _is_compact)
	_layout_dirty = false
	_layout_vp_size = vs


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	_kstate.update(self, event, _collect_hit_rects())
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			if _page > 0:
				_page -= 1
				_compute_layout()
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw()
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if _page + 1 < _total_pages:
				_page += 1
				_compute_layout()
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw()
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			close_modal()
			accept_event()
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		var mp := mb.position
		if _close_rect.has_point(mp) or not _panel_rect.has_point(mp):
			close_modal()
			accept_event()
			return
		if _now_btn_rect.has_point(mp):
			_only_now = not _only_now
			_page = 0
			_cell_rects.clear()
			_morph_rects.clear()
			_pag_rects.clear()
			_ensure_selection()
			_compute_layout()
			_sync_process_state()
			ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw()
			accept_event()
			return
		for ti in range(_tab_rects.size()):
			if _tab_rects[ti].has_point(mp):
				var next_id := String(TABS[ti]["id"])
				if next_id=="birds":
					birds_requested.emit()
					accept_event()
					return
				if next_id != _tab_id:
					_tab_id = next_id
					_page = 0
					_preview_morph_idx = 0
					_tab_anim_elapsed = 0.0
					_cell_rects.clear()
					_morph_rects.clear()
					_pag_rects.clear()
					_ensure_selection()
					_compute_layout()
					_sync_process_state()
					ValleyPocketUiTheme.play_sfx("tab", self)
					queue_redraw()
				accept_event()
				return
		var pr: Rect2 = _pag_rects.get("prev_rect", Rect2()) as Rect2
		var nr: Rect2 = _pag_rects.get("next_rect", Rect2()) as Rect2
		if pr.has_area() and pr.has_point(mp):
			if _page > 0:
				_page -= 1
				_compute_layout()
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw()
			accept_event()
			return
		if nr.has_area() and nr.has_point(mp):
			if _page + 1 < _total_pages:
				_page += 1
				_compute_layout()
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw()
			accept_event()
			return
		for md in _morph_rects:
			if (md["rect"] as Rect2).has_point(mp) and bool(md.get("owned", false)):
				_preview_morph_idx = int(md["idx"])
				ValleyPocketUiTheme.play_sfx("press", self)
				queue_redraw()
				accept_event()
				return
		for c in _cell_rects:
			if (c["rect"] as Rect2).has_point(mp):
				var nid := String(c["id"])
				if nid != _selected_id:
					_selected_id = nid
					_preview_morph_idx = 0
					_morph_rects.clear()
					_sync_process_state()
				ValleyPocketUiTheme.play_sfx("press", self)
				queue_redraw()
				accept_event()
				return


func _has_morph(collected: Array, keys: Array) -> bool:
	for k in keys:
		if collected.has(String(k)):
			return true
	return false


func _draw() -> void:
	if reading_journal(): return
	if (not is_open and not IsleMotionScript.is_closing(self)) or db == null or critterpedia == null:
		return
	if _layout_dirty or _layout_vp_size != size:
		_compute_layout()
	var f := M.get_body_font()
	if f == null:
		return

	draw_rect(Rect2(Vector2.ZERO, size), M.COL_BACKDROP, true)
	M.draw_chassis(self, _panel_rect, true, M.COL_PANEL)

	_morph_rects.clear()
	var is_large := (_tier == M.TIER_DESKTOP and size.x >= 860.0 and size.y >= 530.0)
	var pad := 10.0 if not is_large else 16.0
	var px := _panel_rect.position.x
	var py := _panel_rect.position.y
	var pw := _panel_rect.size.x
	var ph := _panel_rect.size.y

	var hdr_y := py + pad
	var hdr_h := 24.0 if not is_large else 30.0
	var emb_h := 10.0 if not is_large else 14.0
	var ew := M.draw_rainbow_emblem(self, Vector2(px + pad, roundf(hdr_y + (hdr_h - (emb_h + 4.0)) * 0.5)), emb_h)
	M.draw_text(self, f, Vector2(px + pad + ew + 8.0, M.text_baseline_y(hdr_y, hdr_h, 12)), "生物图鉴", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
	M.draw_icon_keycap(self, _now_btn_rect, "clock", "此刻可捕", "mint" if _only_now else "normal", _kstate.is_pressed("now_filter"), _kstate.is_hovered("now_filter"))
	M.draw_icon_keycap(self, _close_rect, "close", "", "normal", _kstate.is_pressed("close"), _kstate.is_hovered("close"))

	# 3 Category Tabs with caught counters & level keycap feedback (never sunken for active)
	for ti in range(TABS.size()):
		var tid := String(TABS[ti]["id"])
		var active := (tid == _tab_id)
		var tk := "tab_%d" % ti
		var tot := db.fish.size() if tid == "fish" else (db.bugs.size() if tid == "bug" else db.sea_creatures.size())
		if tid=="birds": tot=0
		var got := critterpedia.count_caught_in_category(tid) if tid!="birds" else 0
		var lbl := "%s %d/%d" % [String(TABS[ti]["label"]), got, tot] if tot > 0 else String(TABS[ti]["label"])
		M.draw_icon_keycap(
			self,
			_tab_rects[ti],
			String(TABS[ti]["icon"]),
			lbl,
			"mint" if active else "normal",
			_kstate.is_pressed(tk),
			_kstate.is_hovered(tk)
		)

	var tab_dy := IsleMotionScript.calc_tab_switch_offset_y(_tab_anim_elapsed)
	var tab_gap_y := 6.0 if not is_large else 10.0
	var body_y := _tab_rects[0].end.y + tab_gap_y + tab_dy
	var body_h := py + ph - pad - (_tab_rects[0].end.y + tab_gap_y)
	var split_gap := 8.0 if not is_large else 14.0
	var left_w := 240.0 if _is_compact else (298.0 if _tier == M.TIER_WIDE_SHORT else (roundf((pw - pad * 2.0 - split_gap) * 0.57) if is_large else 312.0))
	var left_r := Rect2(px + pad, body_y, left_w, body_h)
	M.draw_lcd_screen(self, left_r, false, true)

	var right_x := left_r.end.x + split_gap
	var right_r := Rect2(right_x, body_y, px + pw - pad - right_x, body_h)
	M.draw_lcd_screen(self, right_r, false, true)

	if _cell_rects.is_empty():
		M.draw_empty_state(self, left_r, "clock", "此刻暂无出没", "")

	# Specimen Grid: Real 32x32 Pixel Sprites (caught) & Authentic Warm Silhouettes (uncaught)!
	var cold_budget := 3
	for ci in range(_cell_rects.size()):
		var c := _cell_rects[ci]
		var cr := Rect2((c["rect"] as Rect2).position + Vector2(0.0, tab_dy), (c["rect"] as Rect2).size)
		var cid := String(c["id"])
		var caught := critterpedia.has_caught(cid)
		var donated := critterpedia.is_donated(cid)
		var is_sel := (cid == _selected_id)
		var ck := "cell_%d" % ci
		var cf := M.draw_keycap(self, cr, "mint" if is_sel else "normal", _kstate.is_pressed(ck), _kstate.is_hovered(ck))
		if is_sel:
			M.draw_focus_brackets(self, cr, 0.0, M.COL_HOT)
		var trect := cf.grow(-1.0)
		if caught:
			var th: Texture2D = thumb_baker.get_thumb(cid) if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
			if th == null:
				if _sprite_cache.has(cid):
					th = _sprite_cache[cid] as Texture2D
				elif cold_budget > 0 or DisplayServer.get_name() == "headless":
					th = IsleCritterSpriteForgeScript.build_critter_texture(cid, db)
					if th != null:
						_sprite_cache[cid] = th
					cold_budget -= 1
				else:
					th = _get_or_queue_sprite(cid)
			if th != null:
				M.draw_pixel_thumb(self, th, trect)
			if donated:
				draw_rect(Rect2(cf.end.x - 9.0, cf.position.y + 3.0, 6.0, 6.0), M.COL_GOLD, true)
				draw_rect(Rect2(cf.end.x - 8.0, cf.position.y + 4.0, 4.0, 4.0), M.COL_LINE, false, 1.0)
		else:
			var sil_tex: Texture2D = null
			if _sprite_cache.has(cid):
				sil_tex = _sprite_cache[cid] as Texture2D
			elif cold_budget > 0 or DisplayServer.get_name() == "headless":
				sil_tex = IsleCritterSpriteForgeScript.build_critter_texture(cid, db)
				if sil_tex != null:
					_sprite_cache[cid] = sil_tex
				cold_budget -= 1
			else:
				sil_tex = _get_or_queue_sprite(cid)
			if sil_tex != null:
				M.draw_pixel_thumb(self, sil_tex, trect, SILHOUETTE_MODULATE)
	if not _pending_sprites.is_empty():
		_sync_process_state()

	# Unified Millennium Hardware Pagination Bar
	var pag_h := 20.0 if not is_large else 24.0
	M.draw_pagination_bar(
		self,
		Rect2(left_r.position.x + 6.0, left_r.end.y - pag_h - 4.0, left_r.size.x - 12.0, pag_h),
		_page,
		_total_pages,
		_is_compact,
		_kstate
	)

	# Right Living Specimen Showcase & Telemetry Pane
	if _selected_id.is_empty():
		M.draw_empty_state(self, right_r, "fish", "选择物种查看详情")
		return
	var def := db.get_fish(_selected_id) if _tab_id == "fish" else (db.get_bug(_selected_id) if _tab_id == "bug" else db.get_sea_creature(_selected_id))
	var caught_sel := critterpedia.has_caught(_selected_id)
	var entry := critterpedia.get_entry(_selected_id)
	var rpad := 10.0 if not is_large else 16.0
	var sec_gap := 10.0 if _tier != M.TIER_DESKTOP else (20.0 if is_large else 12.0)
	var lbl_gap := 5.0 if not is_large else 8.0
	var lbl_h := 13.0
	var rx := right_r.position.x + rpad
	var ry := right_r.position.y + rpad
	var rw := right_r.size.x - rpad * 2.0

	var pbox := 56.0 if _tier != M.TIER_DESKTOP else (80.0 if is_large else 62.0)
	var win_r := Rect2(rx, ry, pbox, pbox)
	var active_morph_key := ""
	if caught_sel and _tab_id == "fish" and _preview_morph_idx > 0 and _preview_morph_idx < FISH_MORPH_PILLS.size():
		var mkeys: Array = FISH_MORPH_PILLS[_preview_morph_idx]["keys"] as Array
		if not mkeys.is_empty():
			active_morph_key = String(mkeys[mkeys.size() - 1])
	_draw_living_specimen_window(win_r, _selected_id, caught_sel, active_morph_key)

	var info_x := rx + pbox + 10.0
	var info_w := rw - pbox - 10.0
	var disp_nm := String(def.get("name", _selected_id)) if caught_sel else "未遇见"
	var nm_h := 17.0
	var sub_h := 16.0
	var raw_hab := String(def.get("habitat", "deep_sea" if _tab_id == "sea" else ""))
	var hab_s := String(HABITAT_ZH.get(raw_hab, "外海" if _tab_id == "sea" else "家园"))
	if bool(def.get("lake_deep", false)):
		hab_s = "深湖 · 湖区"
	else:
		var b_pref := String(def.get("biome", ""))
		if b_pref == "lake":
			hab_s = "%s · 湖区" % hab_s
		elif b_pref == "island":
			hab_s = "%s · 海岛" % hab_s
		elif b_pref == "island_only" or _tab_id == "sea":
			hab_s = "%s · 海域" % hab_s
	if caught_sel:
		var stack_top := roundf(ry + maxf(0.0, (pbox - (nm_h + sub_h * 2.0 + 4.0)) * 0.5))
		M.draw_text(self, f, Vector2(info_x, M.text_baseline_y(stack_top, nm_h, 12)), M.fit_text_px(disp_nm, info_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
		var price_s := "%d G" % int(def.get("price", 0))
		M.draw_text(self, f, Vector2(info_x, M.text_baseline_y(stack_top + nm_h + 2.0, sub_h, 12)), M.fit_text_px(price_s, info_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT)
		var max_cm := float(entry.get("max_cm", 0.0))
		var meta_s := ("%.1f cm · %s" % [max_cm, hab_s]) if max_cm > 0.0 else hab_s
		M.draw_text(self, f, Vector2(info_x, M.text_baseline_y(stack_top + nm_h + sub_h + 4.0, sub_h, 12)), M.fit_text_px(meta_s, info_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
	else:
		var u_blk := nm_h + 4.0 + sub_h
		var u_y0 := roundf(ry + (pbox - u_blk) * 0.5)
		M.draw_text(self, f, Vector2(info_x, M.text_baseline_y(u_y0, nm_h, 12)), M.fit_text_px(disp_nm, info_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
		M.draw_text(self, f, Vector2(info_x, M.text_baseline_y(u_y0 + nm_h + 4.0, sub_h, 12)), M.fit_text_px(hab_s, info_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)

	# 12-Month Seasonal Matrix (6x2 stepped rounded chips!)
	var m_lbl_y := ry + pbox + sec_gap
	M.draw_text(self, f, Vector2(rx, M.text_baseline_y(m_lbl_y, lbl_h, 12)), "活跃月份", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
	var my := m_lbl_y + lbl_h + lbl_gap
	var hemi := clock.hemisphere if clock != null else "north"
	var cur_month := int(clock.get_datetime().get("month", 6)) if clock != null else 6
	var cur_hour := int(clock.get_datetime().get("hour", 10)) if clock != null else 10
	var active_ms := IsleContentDBScript.effective_months(def, hemi)
	var m_gap := 3.0 if not is_large else 4.0
	var mcw := floorf((rw - m_gap * 5.0) / 6.0)
	var mch := 18.0 if _tier != M.TIER_DESKTOP else (24.0 if is_large else 20.0)
	for mi in range(12):
		var m_num := mi + 1
		var col_i := mi % 6
		var row_i := mi / 6
		var mr := Rect2(rx + float(col_i) * (mcw + m_gap), my + float(row_i) * (mch + m_gap), mcw, mch)
		var is_act := active_ms.has(m_num)
		var is_cur_m := (m_num == cur_month)
		M._draw_round_box(self, mr, M.COL_ON if is_act else M.COL_SHELL, M.COL_HOT if is_cur_m else M.COL_RULE, 2 if is_cur_m else 1, 3)
		M.draw_text(self, f, Vector2(mr.position.x, M.text_baseline_y(mr.position.y, mr.size.y, 12)), "%d" % m_num, HORIZONTAL_ALIGNMENT_CENTER, mr.size.x, 12, M.COL_ON_INK if is_act else M.COL_SCREEN_DIM)

	# 24-Hour Active Band + Live Coral Hour Needle
	var h_lbl_y := my + mch * 2.0 + m_gap + sec_gap
	var hrs := def.get("hours", [0, 24]) as Array
	var hr_val := "全天" if (hrs.size() >= 2 and int(hrs[0]) == 0 and int(hrs[1]) >= 24) else ("%02d:00-%02d:00" % [int(hrs[0]), int(hrs[1])])
	var h_base := M.text_baseline_y(h_lbl_y, lbl_h, 12)
	M.draw_text(self, f, Vector2(rx, h_base), "出没时段", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
	M.draw_text(self, f, Vector2(rx, h_base), M.fit_text_px(hr_val, rw - 54.0, 12), HORIZONTAL_ALIGNMENT_RIGHT, rw, 12, M.COL_INK_DEEP)
	var hy := h_lbl_y + lbl_h + lbl_gap
	var band_h := 13.0 if _tier != M.TIER_DESKTOP else (18.0 if is_large else 15.0)
	var seg_w := rw / 24.0
	for h in range(24):
		var on_h := IsleContentDBScript.is_hour_in_window(h, hrs)
		draw_rect(Rect2(rx + float(h) * seg_w, hy, maxf(1.0, seg_w - 1.0), band_h), M.COL_METER if on_h else M.COL_METER_TRACK, true)
	var needle_x := roundf(rx + (float(cur_hour) + 0.5) * seg_w)
	draw_rect(Rect2(needle_x - 1.0, hy - 2.0, 2.0, band_h + 4.0), M.COL_HOT, true)

	# Interactive Clickable Fish Morph Pills (`常规 / 斑纹 / 月白 / 墨影 / 流金`)
	var next_y := hy + band_h + sec_gap
	if caught_sel and _tab_id == "fish":
		var pill_h := 20.0 if not is_large else 24.0
		if next_y + pill_h <= right_r.end.y - rpad + 2.0:
			var vars: Array = entry.get("variants", []) as Array
			var p_cnt := FISH_MORPH_PILLS.size()
			var pgap := 3.0 if not is_large else 5.0
			var pw_m := floorf((rw - pgap * float(p_cnt - 1)) / float(p_cnt))
			for vi in range(p_cnt):
				var mp_d := FISH_MORPH_PILLS[vi]
				var has_v := (vi == 0) or _has_morph(vars, mp_d["keys"] as Array)
				var is_prev := (vi == _preview_morph_idx)
				var pr_m := Rect2(rx + float(vi) * (pw_m + pgap), next_y, pw_m, pill_h)
				var mk := "morph_%d" % vi
				_morph_rects.append({"rect": pr_m, "idx": vi, "owned": has_v})
				var is_hov := has_v and _kstate.is_hovered(mk)
				var bg_c := Color("#EBF6EC") if is_prev else (Color("#FFFDF6") if is_hov else (Color("#FAF6EA") if has_v else Color("#ECE6D8")))
				var bd_c := M.COL_HOT if is_prev else (M.COL_LINE if is_hov else (Color("#8AB896") if has_v else M.COL_RULE))
				M._draw_round_box(self, pr_m, bg_c, bd_c, 2 if is_prev else 1, int(pill_h * 0.45))
				var dot_c: Color = (mp_d["dot"] as Color) if has_v else Color("#C8C0AE")
				var dot_sz := 7.0
				var dot_gap := 4.0
				var lbl_m := M.fit_text_px(String(mp_d["label"]), maxf(12.0, pr_m.size.x - dot_sz - dot_gap - 6.0), 12)
				var unit_w := dot_sz + dot_gap + M.measure_text_px(lbl_m, 12)
				var dot_x := roundf(pr_m.position.x + maxf(3.0, (pr_m.size.x - unit_w) * 0.5))
				var dot_y := roundf(pr_m.position.y + (pill_h - dot_sz) * 0.5)
				draw_rect(Rect2(dot_x, dot_y, dot_sz, dot_sz), dot_c, true)
				draw_rect(Rect2(dot_x, dot_y, dot_sz, dot_sz), M.COL_LINE, false, 1.0)
				M.draw_text(
					self,
					f,
					Vector2(dot_x + dot_sz + dot_gap, M.text_baseline_y(pr_m.position.y, pill_h, 12)),
					lbl_m,
					HORIZONTAL_ALIGNMENT_LEFT,
					-1.0,
					12,
					M.COL_INK_DEEP if has_v else M.COL_SCREEN_DIM
				)


func _draw_living_specimen_window(win_r: Rect2, cid: String, caught_sel: bool, morph_override: String = "") -> void:
	var is_aqua := (_tab_id == "fish" or _tab_id == "sea")
	var bg_col := Color("#ECE5D4")
	var bd_col := M.COL_RULE
	if caught_sel:
		bg_col = Color("#D7EEF0") if is_aqua else Color("#E7F1DA")
		bd_col = Color("#8EBCC4") if is_aqua else Color("#9BB88A")
	M.draw_cozy_card(self, win_r, bg_col, bd_col, Color(0, 0, 0, 0), 3.0)

	if not caught_sel:
		var sil_t := IsleCritterSpriteForgeScript.build_critter_texture(cid, db)
		if sil_t != null:
			var pad_s := 5.0 if _tier != M.TIER_DESKTOP else 8.0
			M.draw_pixel_thumb(self, sil_t, Rect2(win_r.position + Vector2(pad_s, pad_s), win_r.size - Vector2(pad_s * 2.0, pad_s * 2.0)), SILHOUETTE_MODULATE)
		return

	var pad_i := 5.0 if _tier != M.TIER_DESKTOP else 8.0
	var inner_win := Rect2(win_r.position + Vector2(pad_i, pad_i), win_r.size - Vector2(pad_i * 2.0, pad_i * 2.0))
	var reduced := IsleMotionScript.is_reduced_motion()
	var eff_t := 0.0 if reduced else _anim_t
	if is_aqua:
		# Subtle aqua water bands + 3 slow rising translucent pixel bubbles!
		draw_rect(Rect2(win_r.position.x + 3.0, win_r.position.y + 4.0, win_r.size.x - 6.0, 4.0), Color(0.95, 0.99, 1.0, 0.45), true)
		var bub_phases := [0.18, 0.48, 0.76]
		var bub_xs := [0.22, 0.74, 0.48]
		for bi in range(3):
			var u := fposmod(eff_t * 0.34 + float(bub_phases[bi]), 1.0)
			var bx := roundf(win_r.position.x + win_r.size.x * float(bub_xs[bi]) + (0.0 if reduced else sin(eff_t * 2.4 + float(bi) * 2.1) * 2.2))
			var by := roundf(win_r.end.y - 6.0 - u * (win_r.size.y - 12.0))
			var bsz := 3.0 if bi == 0 else 2.0
			var ba := clampf(sin(u * PI) * 0.72, 0.15, 0.72)
			draw_rect(Rect2(bx, by, bsz, bsz), Color(0.96, 0.99, 1.0, ba), true)

		var swim_y := 0.0 if reduced else sin(eff_t * 2.6) * 2.5
		var swim_x := 0.0 if reduced else cos(eff_t * 1.4) * 1.4
		var spr: Texture2D = null
		if _tab_id == "sea" and thumb_baker != null and thumb_baker.has_method("get_thumb"):
			spr = thumb_baker.get_thumb(cid)
		if spr == null:
			spr = IsleCritterSpriteForgeScript.build_critter_texture(cid, db, morph_override)
		if spr != null:
			M.draw_pixel_thumb(self, spr, Rect2(inner_win.position + Vector2(roundf(swim_x), roundf(swim_y)), inner_win.size))
	else:
		# Caught 3D Bug specimen thumbnail with lively gentle hover bob!
		var hover_y := 0.0 if reduced else sin(eff_t * 4.2) * 2.2
		var b_spr: Texture2D = thumb_baker.get_thumb(cid) if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
		if b_spr == null:
			var flap_frame := 0 if reduced else (int(floor(eff_t * 4.5)) % 2)
			b_spr = IsleCritterSpriteForgeScript.build_critter_texture(cid, db, "", {}, flap_frame)
		if b_spr != null:
			M.draw_pixel_thumb(self, b_spr, Rect2(inner_win.position + Vector2(0.0, roundf(hover_y)), inner_win.size))
