extends Control
class_name ValleyOnboardingFlow
## Mai Valley Stage 5C · Full ACNH-Style Camping Onboarding Experience
## Phases:
##   1. "ticket"       - 4-step Paper Boarding Ticket (name/birthday, hemisphere + real season,
##                       4-card pixel minimaps, calm Clover confirmation + optional Studio link)
##   2. "pitch_tent"   - Calm wild arrival + live 3D tent preview + mint/coral ring + 2-pill halo
##   3. "gather_fruit" - Whisper counter for shaking apple trees and foraging 2 fallen apples
##   4. "name_island"  - Naming card -> credits 220 starter coins, writes arrival journal entry, unfolds HUD

const UI = preload("res://scripts/valley_pocket_ui_theme.gd")
const IslandLayouts = preload("res://scripts/valley_island_layouts.gd")
const WeatherModel = preload("res://scripts/valley_weather_model.gd")

const MINIMAP_COLORS: Dictionary = {
	0: Color("#7BBCD1"), # Water
	1: Color("#9CCF7E"), # Level-1 flat meadow
	2: Color("#B9D681"), # Level-2 hill
	3: Color("#D2DF95"), # Level-3 peak
	4: Color("#4E8255"), # Apple tree
	5: Color("#EE895C"), # Supply stall
}

const SEASON_DESC: Dictionary = {
	"spring": "春风拂芽，百花初绽",
	"summer": "夏草茵茵，萤火微光",
	"autumn": "枫叶微染，果熟风轻",
	"winter": "初雪静落，暖炉生烟",
}

signal onboarding_completed(island_name: String)

var hud: Control = null
var game: Control = null

var _backdrop: ColorRect = null
var _sea_backdrop: Control = null
var _ticket_card: UI.PocketShellPanel = null
var _ticket_body: VBoxContainer = null
var _ticket_step_lbl: Label = null
var _name_card: UI.PocketShellPanel = null
var _name_edit: LineEdit = null
var _whisper_pill: UI.PocketShellPanel = null
var _whisper_lbl: Label = null
var _halo_pill: UI.PocketShellPanel = null
var _halo_confirm_btn: UI.PocketKeyButton = null
var _halo_retry_btn: UI.PocketKeyButton = null
var _site_reason_pill: UI.PocketShellPanel = null
var _site_reason_lbl: Label = null

var _ticket_step: int = 0
var _draft_name: String = "谷主"
var _draft_month: int = 6
var _draft_day: int = 1
var _draft_hemi: String = "north"
var _draft_layout_id: String = "meadow_pond"
var _draft_line_edit: LineEdit = null
var _portrait_tex_rect: TextureRect = null

var _waiting_for_studio: bool = false
var _bound_runtime: Variant = null

# Tent pitching 3D ghost + locked spot state
var _tent_ghost_node: Node3D = null
var _hover_tent_pos: Vector3 = Vector3.ZERO
var _hover_tent_valid: bool = false
var _hover_tent_reason_zh: String = ""
var _locked_tent_pos: Vector3 = Vector3.ZERO
var _tent_locked: bool = false


class TicketSeaBackdrop extends Control:
	var _t: float = 0.0

	func _init() -> void:
		name = "TicketSeaBackdrop"
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	func _process(delta: float) -> void:
		if not visible:
			return
		_t = fmod(_t + minf(delta, 0.1), 1024.0)
		queue_redraw()

	func _q(v: float) -> float:
		return floorf(v / 3.0) * 3.0

	func _draw() -> void:
		var sz: Vector2 = size
		if sz.x < 32.0 or sz.y < 32.0:
			return
		var g: float = 3.0
		var hy: float = _q(sz.y * 0.38)
		var sand_y: float = _q(sz.y * 0.89)

		# 1. Warm pastel sky bands (strictly opaque, pure_black_px == 0)
		var s1: float = _q(hy * 0.42)
		var s2: float = _q(hy * 0.74)
		draw_rect(Rect2(0.0, 0.0, sz.x, s1), Color("#F6E9D2"), true)
		draw_rect(Rect2(0.0, s1, sz.x, s2 - s1), Color("#F4D6B8"), true)
		draw_rect(Rect2(0.0, s2, sz.x, hy - s2), Color("#F7DFB9"), true)

		# Subtle morning sun glow disc on upper-left sky
		var sun_x: float = _q(sz.x * 0.18)
		var sun_y: float = _q(hy * 0.46)
		draw_rect(Rect2(sun_x - g * 6.0, sun_y - g * 4.0, g * 12.0, g * 8.0), Color("#FBEAC6"), true)
		draw_rect(Rect2(sun_x - g * 4.0, sun_y - g * 3.0, g * 8.0, g * 6.0), Color("#FFF5DD"), true)

		# 2. Two drifting stepped pixel clouds
		var c1x: float = _q(fposmod(sz.x * 0.14 + _t * 4.0, sz.x + 120.0) - 60.0)
		var c1y: float = _q(hy * 0.24)
		_draw_pixel_cloud(c1x, c1y, g * 24.0, g * 6.0)
		var c2x: float = _q(fposmod(sz.x * 0.68 + _t * 2.8, sz.x + 140.0) - 70.0)
		var c2y: float = _q(hy * 0.44)
		_draw_pixel_cloud(c2x, c2y, g * 30.0, g * 7.0)

		# 3. Distant hazy 2-tier island bluff silhouette on horizon (no cottage spoiler!)
		var ix0: float = _q(sz.x * 0.56)
		var iw: float = _q(sz.x * 0.26)
		var bluff_h: float = _q(maxf(g * 5.0, hy * 0.17))
		draw_rect(Rect2(ix0, hy - bluff_h, iw, bluff_h), Color("#6C8D8A"), true)
		draw_rect(Rect2(ix0 + g * 4.0, hy - bluff_h - g * 3.0, iw * 0.52, g * 3.0), Color("#7B9C97"), true)
		draw_rect(Rect2(ix0 + g * 2.0, hy - g * 2.0, iw - g * 4.0, g * 2.0), Color("#567573"), true)
		# Tiny distant islet to the left
		var ix2: float = _q(sz.x * 0.24)
		draw_rect(Rect2(ix2, hy - g * 3.0, g * 12.0, g * 3.0), Color("#7C9D98"), true)

		# 4. Stepped sea bands & animated pixel sun glints
		var sea_h: float = maxf(g * 4.0, sand_y - hy)
		var w1: float = _q(hy + sea_h * 0.34)
		var w2: float = _q(hy + sea_h * 0.70)
		draw_rect(Rect2(0.0, hy, sz.x, w1 - hy), Color("#8CC8C6"), true)
		draw_rect(Rect2(0.0, w1, sz.x, w2 - w1), Color("#6CA9BE"), true)
		draw_rect(Rect2(0.0, w2, sz.x, sand_y - w2), Color("#528BA3"), true)

		var row_step: float = g * 5.0
		var row_i: int = 0
		var ry: float = hy + g * 3.0
		while ry < sand_y - g * 3.0:
			var count_bars: int = 5 if (row_i % 2 == 0) else 4
			for bi in range(count_bars):
				var frac: float = (float(bi) + 0.35 + 0.18 * sin(float(row_i) * 2.1 + float(bi) * 1.7)) / float(count_bars)
				var drift: float = sin(_t * 1.5 + float(row_i) * 1.9 + float(bi) * 2.3) * g * 5.0
				var bx: float = _q(frac * sz.x + drift)
				var bw: float = g * (6.0 + float((row_i + bi) % 4) * 3.0)
				var gc: Color = Color("#FFF6DF") if ((row_i + bi) % 3 == 0) else Color("#A8DCE0")
				draw_rect(Rect2(bx, _q(ry), bw, g), gc, true)
			ry += row_step
			row_i += 1

		# 5. Bottom warm sandy shore & gentle animated foam line
		draw_rect(Rect2(0.0, sand_y, sz.x, sz.y - sand_y), Color("#E6D5B8"), true)
		var wave_shift: float = _q(sin(_t * 1.8) * g)
		draw_rect(Rect2(0.0, sand_y - g + wave_shift, sz.x, g * 2.0), Color("#FAF5E8"), true)
		# Subtle pebbled sand dots
		var sx: float = g * 4.0
		var idx: int = 0
		while sx < sz.x - g * 4.0:
			var sy: float = sand_y + g * (3.0 + float((idx * 5) % 4))
			if sy < sz.y - g:
				draw_rect(Rect2(_q(sx), _q(sy), g * 2.0, g), Color("#D4C09F"), true)
			sx += g * 14.0
			idx += 1

	func _draw_pixel_cloud(x: float, y: float, w: float, h: float) -> void:
		var g: float = 3.0
		draw_rect(Rect2(x, y + g, w, h - g), Color("#FFF9EE"), true)
		draw_rect(Rect2(x + g * 3.0, y - g, w - g * 6.0, g * 3.0), Color("#FFF9EE"), true)
		draw_rect(Rect2(x + g, y + h - g, w - g * 2.0, g), Color("#E6D3BC"), true)


class DashedStubRule extends Control:
	func _init() -> void:
		custom_minimum_size = Vector2(0, 4)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	func _draw() -> void:
		var x: float = 0.0
		while x < size.x:
			draw_rect(Rect2(x, 1.0, minf(6.0, size.x - x), 2.0), Color("#D6D0C0"), true)
			x += 10.0


class PixelMinimapPreview extends Control:
	var grid_rows: Array = []

	func _init(p_grid: Array, min_sz: Vector2) -> void:
		grid_rows = p_grid
		custom_minimum_size = min_sz
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	func _draw() -> void:
		var sz: Vector2 = size
		draw_rect(Rect2(Vector2.ZERO, sz), UI.COL_INK, true)
		var inner: Rect2 = Rect2(2.0, 2.0, maxf(4.0, sz.x - 4.0), maxf(4.0, sz.y - 4.0))
		draw_rect(inner, Color("#FAF8F0"), true)
		if grid_rows.is_empty():
			return
		var rows_n: int = grid_rows.size()
		var cols_n: int = (grid_rows[0] as Array).size()
		if rows_n <= 0 or cols_n <= 0:
			return
		var cw: float = floorf(inner.size.x / float(cols_n))
		var ch: float = floorf(inner.size.y / float(rows_n))
		var cell_s: float = maxf(2.0, minf(cw, ch))
		var ox: float = roundf(inner.position.x + (inner.size.x - cell_s * float(cols_n)) * 0.5)
		var oy: float = roundf(inner.position.y + (inner.size.y - cell_s * float(rows_n)) * 0.5)
		for rz in range(rows_n):
			var row_v: Array = grid_rows[rz] as Array
			for cx in range(cols_n):
				var code: int = int(row_v[cx])
				var col: Color = MINIMAP_COLORS.get(code, MINIMAP_COLORS[1])
				draw_rect(Rect2(ox + float(cx) * cell_s, oy + float(rz) * cell_s, cell_s, cell_s), col, true)


func setup(p_hud: Control, p_game: Control) -> void:
	hud = p_hud
	game = p_game
	name = "ValleyOnboardingFlow"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	visible = false

	_backdrop = ColorRect.new()
	_backdrop.name = "OnboardingBackdrop"
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_backdrop.color = UI.COL_BACKDROP
	_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	_backdrop.visible = false
	add_child(_backdrop)

	_sea_backdrop = TicketSeaBackdrop.new()
	_sea_backdrop.visible = false
	_backdrop.add_child(_sea_backdrop)

	_whisper_pill = UI.PocketShellPanel.new(false, 10, 12, 6)
	_whisper_pill.name = "OnboardingWhisperPill"
	_whisper_pill.anchor_left = 0.5
	_whisper_pill.anchor_right = 0.5
	_whisper_pill.anchor_top = 0.0
	_whisper_pill.anchor_bottom = 0.0
	_whisper_pill.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_whisper_pill.offset_top = 12.0
	_whisper_pill.offset_bottom = 44.0
	_whisper_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_whisper_pill.visible = false
	add_child(_whisper_pill)

	_whisper_lbl = UI.make_label("", UI.COL_LIGHT_TEXT, 12)
	_whisper_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_whisper_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_whisper_pill.add_child(_whisper_lbl)

	_build_halo_controls()
	_bind_runtime_signals()


func _get_runtime() -> ValleyGameplayRuntime:
	if game == null:
		return null
	return game.get("gameplay_runtime") as ValleyGameplayRuntime


func _bind_runtime_signals() -> void:
	var rt: ValleyGameplayRuntime = _get_runtime()
	if rt == null or rt == _bound_runtime:
		return
	_bound_runtime = rt
	if not rt.onboarding_changed.is_connected(_on_onboarding_changed):
		rt.onboarding_changed.connect(_on_onboarding_changed)


func _on_onboarding_changed(_phase: String, _state: Dictionary) -> void:
	sync_to_state()


func is_active() -> bool:
	var rt: ValleyGameplayRuntime = _get_runtime()
	if rt == null or rt.onboarding == null:
		return false
	return bool(rt.onboarding.is_onboarding_active())


func is_waiting_for_studio() -> bool:
	return _waiting_for_studio


func start_or_resume() -> void:
	_bind_runtime_signals()
	var rt: ValleyGameplayRuntime = _get_runtime()
	if rt == null or rt.onboarding == null:
		return
	var dt: Dictionary = Time.get_datetime_dict_from_system()
	if rt.onboarding.phase == "ticket":
		_draft_name = String(rt.onboarding.player_name)
		_draft_month = clampi(int(dt.get("month", 6)), 1, 12)
		_draft_day = clampi(int(dt.get("day", 1)), 1, 28)
		_draft_hemi = "north"
		if rt.world_session != null and rt.world_session.settings is Dictionary:
			_draft_hemi = String(rt.world_session.settings.get("hemisphere", "north"))
		_draft_layout_id = String(rt.onboarding.island_layout_id)
		_ticket_step = 0
	sync_to_state()


func sync_to_state() -> void:
	var rt: ValleyGameplayRuntime = _get_runtime()
	if rt == null or rt.onboarding == null:
		visible = false
		_cleanup_tent_ghost()
		return
	var ph: String = String(rt.onboarding.phase)
	if ph == "settled":
		visible = false
		_backdrop.visible = false
		if _sea_backdrop != null:
			_sea_backdrop.visible = false
		if _ticket_card != null:
			_ticket_card.visible = false
		if _name_card != null:
			_name_card.visible = false
		if _whisper_pill != null:
			_whisper_pill.visible = false
		if _halo_pill != null:
			_halo_pill.visible = false
		if _site_reason_pill != null:
			_site_reason_pill.visible = false
		_cleanup_tent_ghost()
		if hud != null and hud.has_method("sync_all_state"):
			hud.call_deferred("sync_all_state")
		return

	if _waiting_for_studio:
		visible = false
		_backdrop.visible = false
		if _sea_backdrop != null:
			_sea_backdrop.visible = false
		return

	visible = true
	match ph:
		"ticket":
			mouse_filter = Control.MOUSE_FILTER_STOP
			_backdrop.color = Color("#F6E9D2", 1.0)
			_backdrop.visible = true
			if _sea_backdrop != null:
				_sea_backdrop.visible = true
			if _whisper_pill != null:
				_whisper_pill.visible = false
			if _halo_pill != null:
				_halo_pill.visible = false
			if _site_reason_pill != null:
				_site_reason_pill.visible = false
			if _name_card != null:
				_name_card.visible = false
			_cleanup_tent_ghost()
			_show_ticket_card()
		"pitch_tent":
			mouse_filter = Control.MOUSE_FILTER_IGNORE
			_backdrop.visible = false
			if _sea_backdrop != null:
				_sea_backdrop.visible = false
			if _ticket_card != null:
				_ticket_card.visible = false
			if _name_card != null:
				_name_card.visible = false
			if _whisper_pill != null:
				_whisper_pill.visible = true
				_whisper_lbl.text = "在平坦草地上点选一处位置搭起帐篷"
				_center_whisper_pill()
			_ensure_tent_ghost()
			_sync_halo_position()
		"gather_fruit":
			mouse_filter = Control.MOUSE_FILTER_IGNORE
			_backdrop.visible = false
			if _sea_backdrop != null:
				_sea_backdrop.visible = false
			if _ticket_card != null:
				_ticket_card.visible = false
			if _name_card != null:
				_name_card.visible = false
			if _halo_pill != null:
				_halo_pill.visible = false
			if _site_reason_pill != null:
				_site_reason_pill.visible = false
			_cleanup_tent_ghost()
			if _whisper_pill != null:
				_whisper_pill.visible = true
				_whisper_lbl.text = "轻点苹果树摇落果实，拾取 2 颗红苹果 (%d/%d)" % [
					int(rt.onboarding.gathered_count),
					int(rt.onboarding.gather_target),
				]
				_center_whisper_pill()
		"name_island":
			mouse_filter = Control.MOUSE_FILTER_STOP
			_backdrop.color = UI.COL_BACKDROP
			_backdrop.visible = true
			if _sea_backdrop != null:
				_sea_backdrop.visible = false
			if _ticket_card != null:
				_ticket_card.visible = false
			if _whisper_pill != null:
				_whisper_pill.visible = false
			if _halo_pill != null:
				_halo_pill.visible = false
			if _site_reason_pill != null:
				_site_reason_pill.visible = false
			_cleanup_tent_ghost()
			_show_naming_card()


func _center_whisper_pill() -> void:
	if _whisper_pill == null or not _whisper_pill.visible:
		return
	_whisper_pill.reset_size()
	var win_sz: Vector2 = _active_win_size()
	var pw: float = maxf(160.0, _whisper_pill.size.x)
	var ph: float = maxf(30.0, _whisper_pill.size.y)
	var hw: float = roundf(pw * 0.5)
	_whisper_pill.anchor_left = 0.5
	_whisper_pill.anchor_right = 0.5
	_whisper_pill.anchor_top = 0.0
	_whisper_pill.anchor_bottom = 0.0
	_whisper_pill.offset_left = -hw
	_whisper_pill.offset_right = pw - hw
	_whisper_pill.offset_top = 12.0
	_whisper_pill.offset_bottom = 12.0 + ph


func adapt_to_viewport(win_sz: Vector2) -> void:
	if _ticket_card != null and _ticket_card.visible:
		_layout_ticket_card(win_sz)
	if _name_card != null and _name_card.visible:
		_layout_name_card(win_sz)
	if _whisper_pill != null and _whisper_pill.visible:
		_center_whisper_pill()
	if _halo_pill != null and _halo_pill.visible:
		_sync_halo_position()


func _active_win_size() -> Vector2:
	if hud != null and hud.has_method("_get_active_window_size"):
		return hud.call("_get_active_window_size")
	var vp: Viewport = get_viewport()
	if vp != null:
		return vp.get_visible_rect().size
	return Vector2(1320.0, 828.0)


func _layout_ticket_card(win_sz: Vector2) -> void:
	if _ticket_card == null:
		return
	var compact: bool = win_sz.x <= 760.0 or win_sz.y <= 480.0
	var want_w: float = (448.0 if _ticket_step == 2 else 396.0) if not compact else (360.0 if _ticket_step == 2 else 344.0)
	var want_h: float = (316.0 if _ticket_step == 2 else 238.0) if not compact else (304.0 if _ticket_step == 2 else 222.0)
	var cw: float = roundf(minf(want_w, maxf(312.0, win_sz.x - 20.0)))
	var ch: float = roundf(minf(want_h, maxf(212.0, win_sz.y - 20.0)))
	var hw: float = roundf(cw * 0.5)
	var hh: float = roundf(ch * 0.5)
	_ticket_card.offset_left = -hw
	_ticket_card.offset_right = hw
	_ticket_card.offset_top = -hh
	_ticket_card.offset_bottom = hh


func _layout_name_card(win_sz: Vector2) -> void:
	if _name_card == null:
		return
	var hw: float = roundf(minf(176.0, maxf(140.0, win_sz.x * 0.44)))
	var hh: float = 82.0
	_name_card.offset_left = -hw
	_name_card.offset_right = hw
	_name_card.offset_top = -hh
	_name_card.offset_bottom = hh


func _show_ticket_card() -> void:
	if _ticket_card == null:
		_ticket_card = UI.PocketShellPanel.new(false, 10, 12, 10)
		_ticket_card.name = "BoardingTicketCard"
		_ticket_card.anchor_left = 0.5
		_ticket_card.anchor_right = 0.5
		_ticket_card.anchor_top = 0.5
		_ticket_card.anchor_bottom = 0.5
		_backdrop.add_child(_ticket_card)

		var root_v := VBoxContainer.new()
		root_v.add_theme_constant_override("separation", 6)
		_ticket_card.add_child(root_v)

		var head := HBoxContainer.new()
		head.add_theme_constant_override("separation", 6)
		head.alignment = BoxContainer.ALIGNMENT_CENTER
		root_v.add_child(head)

		var h_ic := TextureRect.new()
		h_ic.custom_minimum_size = Vector2(18, 18)
		h_ic.texture = UI.get_icon("map", UI.COL_LIGHT_TEXT, 18)
		h_ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		head.add_child(h_ic)

		var h_title := UI.make_label("登岛船票", UI.COL_LIGHT_TEXT, 12)
		h_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		head.add_child(h_title)

		var stamp := PanelContainer.new()
		var stamp_sb: StyleBox = UI.make_pixel_tile_style(UI.COL_CORAL, UI.COL_INK, UI.COL_CORAL_HI, 2)
		stamp_sb.content_margin_left = 5
		stamp_sb.content_margin_right = 5
		stamp_sb.content_margin_top = 1
		stamp_sb.content_margin_bottom = 1
		stamp.add_theme_stylebox_override("panel", stamp_sb)
		var stamp_lbl := UI.make_label("N°01", UI.COL_CORAL_INK, 12)
		stamp.add_child(stamp_lbl)
		head.add_child(stamp)

		_ticket_step_lbl = UI.make_label("1/4", UI.COL_LIGHT_DIM, 12)
		head.add_child(_ticket_step_lbl)

		root_v.add_child(DashedStubRule.new())

		var well := UI.PocketLcdPanel.new(false, 8, 10, 8)
		well.size_flags_vertical = Control.SIZE_EXPAND_FILL
		root_v.add_child(well)

		_ticket_body = VBoxContainer.new()
		_ticket_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_ticket_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_ticket_body.add_theme_constant_override("separation", 6)
		well.add_child(_ticket_body)

	_ticket_card.visible = true
	_rebuild_ticket_step()
	_layout_ticket_card(_active_win_size())


func _days_in_month(m: int) -> int:
	if m == 2:
		return 29
	if m in [4, 6, 9, 11]:
		return 30
	return 31


func _rebuild_ticket_step() -> void:
	if _ticket_body == null:
		return
	for c in _ticket_body.get_children():
		_ticket_body.remove_child(c)
		c.queue_free()
	_draft_line_edit = null
	_portrait_tex_rect = null

	if _ticket_step_lbl != null:
		_ticket_step_lbl.text = "%d/4" % (_ticket_step + 1)
	var win_sz: Vector2 = _active_win_size()
	var compact: bool = win_sz.x <= 760.0 or win_sz.y <= 480.0

	match _ticket_step:
		0:
			var q_lbl := UI.make_label("写下你的称呼与生日", UI.COL_LIGHT_TEXT, 12)
			_ticket_body.add_child(q_lbl)

			var name_row := HBoxContainer.new()
			name_row.add_theme_constant_override("separation", 8)
			name_row.alignment = BoxContainer.ALIGNMENT_CENTER
			_ticket_body.add_child(name_row)

			name_row.add_child(UI.make_label("称呼", UI.COL_LIGHT_DIM, 12))
			var edit := LineEdit.new()
			edit.text = _draft_name
			edit.max_length = 12
			edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var pf: Font = UI.get_pixel_font()
			if pf != null:
				edit.add_theme_font_override("font", pf)
			edit.add_theme_font_size_override("font_size", 12)
			edit.add_theme_color_override("font_color", UI.COL_LIGHT_TEXT)
			edit.add_theme_color_override("caret_color", UI.COL_INK)
			edit.add_theme_color_override("selection_color", Color(UI.COL_CORAL.r, UI.COL_CORAL.g, UI.COL_CORAL.b, 0.32))
			edit.add_theme_stylebox_override("normal", UI.make_pixel_tile_style(UI.COL_LIGHT_KEY, UI.COL_LIGHT_LCD_RULE, UI.COL_LIGHT_KEY_HI, 4))
			edit.add_theme_stylebox_override("focus", UI.make_pixel_tile_style(UI.COL_LIGHT_LCD, UI.COL_CORAL, UI.COL_LIGHT_KEY_HI, 4))
			edit.text_changed.connect(func(nt: String) -> void:
				_draft_name = nt.strip_edges()
			)
			name_row.add_child(edit)
			_draft_line_edit = edit

			var bday_row := HBoxContainer.new()
			bday_row.add_theme_constant_override("separation", 6)
			bday_row.alignment = BoxContainer.ALIGNMENT_CENTER
			_ticket_body.add_child(bday_row)
			bday_row.add_child(UI.make_label("生日", UI.COL_LIGHT_DIM, 12))

			var m_minus := UI.PocketKeyButton.new("", "上月", false, "normal", Vector2(28, 26), false, "-")
			var m_lbl := UI.make_label("%d月" % _draft_month, UI.COL_LIGHT_TEXT, 12)
			var m_plus := UI.PocketKeyButton.new("", "下月", false, "normal", Vector2(28, 26), false, "+")
			var d_minus := UI.PocketKeyButton.new("", "前日", false, "normal", Vector2(28, 26), false, "-")
			var d_lbl := UI.make_label("%d日" % _draft_day, UI.COL_LIGHT_TEXT, 12)
			var d_plus := UI.PocketKeyButton.new("", "后日", false, "normal", Vector2(28, 26), false, "+")

			var sync_bday := func() -> void:
				_draft_day = clampi(_draft_day, 1, _days_in_month(_draft_month))
				m_lbl.text = "%d月" % _draft_month
				d_lbl.text = "%d日" % _draft_day
			m_minus.pressed.connect(func() -> void:
				UI.play_sfx("tab", self)
				_draft_month = 12 if _draft_month <= 1 else (_draft_month - 1)
				sync_bday.call()
			)
			m_plus.pressed.connect(func() -> void:
				UI.play_sfx("tab", self)
				_draft_month = 1 if _draft_month >= 12 else (_draft_month + 1)
				sync_bday.call()
			)
			d_minus.pressed.connect(func() -> void:
				UI.play_sfx("tab", self)
				var maxd: int = _days_in_month(_draft_month)
				_draft_day = maxd if _draft_day <= 1 else (_draft_day - 1)
				sync_bday.call()
			)
			d_plus.pressed.connect(func() -> void:
				UI.play_sfx("tab", self)
				var maxd: int = _days_in_month(_draft_month)
				_draft_day = 1 if _draft_day >= maxd else (_draft_day + 1)
				sync_bday.call()
			)
			for ctrl in [m_minus, m_lbl, m_plus, d_minus, d_lbl, d_plus]:
				bday_row.add_child(ctrl)

			var sp := Control.new()
			sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
			_ticket_body.add_child(sp)

			var foot := HBoxContainer.new()
			foot.alignment = BoxContainer.ALIGNMENT_END
			_ticket_body.add_child(foot)
			var next_btn := UI.PocketKeyButton.new("chevron_right", "下一步", false, "coral", Vector2(96, 30), false, "下一步")
			next_btn.pressed.connect(func() -> void:
				UI.play_sfx("press", self)
				if _draft_line_edit != null and not _draft_line_edit.text.strip_edges().is_empty():
					_draft_name = _draft_line_edit.text.strip_edges()
				elif _draft_name.strip_edges().is_empty():
					_draft_name = "谷主"
				_ticket_step = 1
				_rebuild_ticket_step()
			)
			foot.add_child(next_btn)

		1:
			_ticket_body.add_child(UI.make_label("选择小岛所在半球（同步真实历法与季节）", UI.COL_LIGHT_TEXT, 12))
			var cur_dt: Dictionary = Time.get_datetime_dict_from_system()
			var cur_m: int = clampi(int(cur_dt.get("month", 6)), 1, 12)
			var h_row := HBoxContainer.new()
			h_row.add_theme_constant_override("separation", 10)
			h_row.alignment = BoxContainer.ALIGNMENT_CENTER
			_ticket_body.add_child(h_row)

			for hemi_id in ["north", "south"]:
				var on: bool = (_draft_hemi == hemi_id)
				var title_h: String = "北半球" if hemi_id == "north" else "南半球"
				var h_season: String = WeatherModel.season_for_month(cur_m, hemi_id)
				var h_icon: String = "sakura"
				if h_season == "summer":
					h_icon = "leaf"
				elif h_season == "autumn":
					h_icon = "maple"
				elif h_season == "winter":
					h_icon = "snowflake"
				var h_tag: String = "春季"
				if h_season == "summer":
					h_tag = "夏季"
				elif h_season == "autumn":
					h_tag = "秋季"
				elif h_season == "winter":
					h_tag = "冬季"
				var btn_h := UI.PocketKeyButton.new(
					h_icon,
					"%s · %d月%s" % [title_h, cur_m, h_tag],
					false,
					"mint" if on else "normal",
					Vector2(150 if not compact else 132, 38),
					false,
					"%s · %s" % [title_h, h_tag]
				)
				var cap_h: String = hemi_id
				btn_h.pressed.connect(func() -> void:
					UI.play_sfx("tab", self)
					_draft_hemi = cap_h
					_rebuild_ticket_step()
				)
				h_row.add_child(btn_h)

			var season_id: String = WeatherModel.season_for_month(cur_m, _draft_hemi)
			var season_zh: String = String(SEASON_DESC.get(season_id, "微风晴朗"))
			var prev_lbl := UI.make_label("%d月当下 · %s" % [cur_m, season_zh], UI.COL_LIGHT_DIM, 12)
			prev_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			_ticket_body.add_child(prev_lbl)

			var sp1 := Control.new()
			sp1.size_flags_vertical = Control.SIZE_EXPAND_FILL
			_ticket_body.add_child(sp1)

			var foot1 := HBoxContainer.new()
			foot1.add_theme_constant_override("separation", 8)
			_ticket_body.add_child(foot1)
			var prev1 := UI.PocketKeyButton.new("chevron_left", "上一步", false, "normal", Vector2(92, 30), false, "上一步")
			prev1.pressed.connect(func() -> void:
				UI.play_sfx("tab", self)
				_ticket_step = 0
				_rebuild_ticket_step()
			)
			foot1.add_child(prev1)
			var sp1b := Control.new()
			sp1b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			foot1.add_child(sp1b)
			var next1 := UI.PocketKeyButton.new("chevron_right", "下一步", false, "coral", Vector2(92, 30), false, "下一步")
			next1.pressed.connect(func() -> void:
				UI.play_sfx("press", self)
				_ticket_step = 2
				_rebuild_ticket_step()
			)
			foot1.add_child(next1)

		2:
			_ticket_body.add_child(UI.make_label("挑选一座合眼缘的小岛格局", UI.COL_LIGHT_TEXT, 12))
			var cards: Array[Dictionary] = IslandLayouts.get_layout_cards()
			var grid := GridContainer.new()
			grid.columns = 2
			grid.add_theme_constant_override("h_separation", 8)
			grid.add_theme_constant_override("v_separation", 8)
			grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
			_ticket_body.add_child(grid)

			var mm_sz: Vector2 = Vector2(68, 52) if compact else Vector2(76, 62)
			for card in cards:
				var lid: String = String(card.get("id", ""))
				var sel: bool = (_draft_layout_id == lid)
				var tile_btn := Button.new()
				tile_btn.name = "LayoutCard_" + lid
				tile_btn.focus_mode = Control.FOCUS_NONE
				tile_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
				tile_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				tile_btn.custom_minimum_size = Vector2(0, 62 if compact else 74)
				var bg_c: Color = Color("#D7EBCE") if sel else UI.COL_LIGHT_KEY
				var bd_c: Color = Color("#4E7859") if sel else UI.COL_LIGHT_LCD_RULE
				for st_k in ["normal", "hover", "pressed"]:
					tile_btn.add_theme_stylebox_override(st_k, UI.make_pixel_tile_style(bg_c, UI.COL_INK if st_k != "normal" else bd_c, UI.COL_LIGHT_KEY_HI, 4))

				var card_pad := MarginContainer.new()
				card_pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
				card_pad.add_theme_constant_override("margin_left", 6)
				card_pad.add_theme_constant_override("margin_right", 6)
				card_pad.add_theme_constant_override("margin_top", 5)
				card_pad.add_theme_constant_override("margin_bottom", 5)
				card_pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
				tile_btn.add_child(card_pad)

				var c_hbox := HBoxContainer.new()
				c_hbox.add_theme_constant_override("separation", 6)
				c_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
				c_hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
				card_pad.add_child(c_hbox)

				var mm := PixelMinimapPreview.new(card.get("minimap_grid", []) as Array, mm_sz)
				c_hbox.add_child(mm)

				var t_col := VBoxContainer.new()
				t_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				t_col.alignment = BoxContainer.ALIGNMENT_CENTER
				t_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
				t_col.add_theme_constant_override("separation", 2)
				c_hbox.add_child(t_col)

				var n_lbl := UI.make_label(String(card.get("name_zh", "MaiValley")), UI.COL_LIGHT_TEXT, 12)
				n_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
				t_col.add_child(n_lbl)

				if not compact:
					var d_lbl := UI.make_label(String(card.get("tagline_zh", "")), UI.COL_LIGHT_DIM, 12)
					d_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
					d_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
					t_col.add_child(d_lbl)

				var cap_lid: String = lid
				tile_btn.pressed.connect(func() -> void:
					UI.play_sfx("tab", self)
					_draft_layout_id = cap_lid
					_rebuild_ticket_step()
				)
				grid.add_child(tile_btn)

			var foot2 := HBoxContainer.new()
			foot2.add_theme_constant_override("separation", 8)
			_ticket_body.add_child(foot2)
			var prev2 := UI.PocketKeyButton.new("chevron_left", "上一步", false, "normal", Vector2(92, 30), false, "上一步")
			prev2.pressed.connect(func() -> void:
				UI.play_sfx("tab", self)
				_ticket_step = 1
				_rebuild_ticket_step()
			)
			foot2.add_child(prev2)
			var sp2b := Control.new()
			sp2b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			foot2.add_child(sp2b)
			var next2 := UI.PocketKeyButton.new("chevron_right", "下一步", false, "coral", Vector2(92, 30), false, "下一步")
			next2.pressed.connect(func() -> void:
				UI.play_sfx("press", self)
				_ticket_step = 3
				_rebuild_ticket_step()
			)
			foot2.add_child(next2)

		3:
			_ticket_body.add_child(UI.make_label("同行伙伴 · 将陪你一起登陆小岛", UI.COL_LIGHT_TEXT, 12))
			var mid_row := HBoxContainer.new()
			mid_row.add_theme_constant_override("separation", 12)
			mid_row.alignment = BoxContainer.ALIGNMENT_CENTER
			mid_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
			_ticket_body.add_child(mid_row)

			var frame := UI.PocketLcdPanel.new(false, 6, 4, 4)
			var p_sz: int = 56 if compact else 64
			frame.custom_minimum_size = Vector2(p_sz + 8, p_sz + 8)
			frame.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			mid_row.add_child(frame)

			_portrait_tex_rect = TextureRect.new()
			_portrait_tex_rect.custom_minimum_size = Vector2(p_sz, p_sz)
			_portrait_tex_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			_portrait_tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			frame.add_child(_portrait_tex_rect)
			_refresh_companion_portrait()

			var info_col := VBoxContainer.new()
			info_col.add_theme_constant_override("separation", 6)
			info_col.alignment = BoxContainer.ALIGNMENT_CENTER
			mid_row.add_child(info_col)

			var cname_s: String = _resolve_companion_display_name()
			info_col.add_child(UI.make_label(cname_s, UI.COL_LIGHT_TEXT, 12))

			var edit_look := UI.PocketKeyButton.new("hanger", "调整同行伙伴外观", false, "normal", Vector2(104, 30), false, "调整外观")
			edit_look.pressed.connect(_open_studio_from_ticket)
			info_col.add_child(edit_look)

			var foot3 := HBoxContainer.new()
			foot3.add_theme_constant_override("separation", 8)
			_ticket_body.add_child(foot3)
			var prev3 := UI.PocketKeyButton.new("chevron_left", "上一步", false, "normal", Vector2(92, 30), false, "上一步")
			prev3.pressed.connect(func() -> void:
				UI.play_sfx("tab", self)
				_ticket_step = 2
				_rebuild_ticket_step()
			)
			foot3.add_child(prev3)
			var sp3b := Control.new()
			sp3b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			foot3.add_child(sp3b)
			var go_btn := UI.PocketKeyButton.new("check", "启程登岛", false, "coral", Vector2(110, 32), false, "启程登岛")
			go_btn.pressed.connect(_submit_boarding_ticket)
			foot3.add_child(go_btn)

	_layout_ticket_card(win_sz)


func _resolve_companion_display_name() -> String:
	var loader: ValleySceneLoader = game.get("scene_loader") as ValleySceneLoader if game != null else null
	if loader != null and loader.character_registry != null:
		var cid: String = String(hud.call("get_selected_or_first_resident_id")) if (hud != null and hud.has_method("get_selected_or_first_resident_id")) else "clover"
		if cid.is_empty():
			cid = "clover"
		var rec: Dictionary = loader.character_registry.get_character_record(cid, false)
		var spec_v: Variant = rec.get("spec", null)
		if spec_v is Dictionary and not String((spec_v as Dictionary).get("display_name", "")).is_empty():
			return String((spec_v as Dictionary)["display_name"])
	return "四叶"


func _refresh_companion_portrait() -> void:
	if _portrait_tex_rect == null:
		return
	var loader: ValleySceneLoader = game.get("scene_loader") as ValleySceneLoader if game != null else null
	if loader == null or loader.character_registry == null:
		return
	var cid: String = "clover"
	if not loader.resident_actors.is_empty() and is_instance_valid(loader.resident_actors[0]):
		cid = loader.resident_actors[0].char_id
	_portrait_tex_rect.texture = UI.get_character_face_icon(loader.character_registry, cid)


func _open_studio_from_ticket() -> void:
	if hud == null:
		return
	UI.play_sfx("press", self)
	_waiting_for_studio = true
	visible = false
	_backdrop.visible = false
	hud.call("open_modal", "maker")
	var st = hud.get("studio")
	if st != null and st.has_method("show_wardrobe"):
		st.call("show_wardrobe")


func on_studio_finished() -> void:
	if not _waiting_for_studio:
		return
	_waiting_for_studio = false
	_ticket_step = 3
	sync_to_state()
	_refresh_companion_portrait()


func _submit_boarding_ticket() -> void:
	submit_ticket_values(_draft_name, _draft_month, _draft_day, _draft_hemi, _draft_layout_id)


func submit_ticket_values(p_name: String, month: int, day: int, hemi: String, layout_id: String) -> Dictionary:
	var rt: ValleyGameplayRuntime = _get_runtime()
	if rt == null or rt.onboarding == null:
		return {"ok": false, "reason": "not_ready"}
	UI.play_sfx("success", self)
	rt.onboarding.submit_ticket(p_name, month, day, layout_id)
	if rt.world_session != null:
		rt.world_session.set_hemisphere(hemi)
		rt.world_session.gameplay["onboarding"] = rt.onboarding.export_state()
	var lay_res: Dictionary = rt.apply_wild_island_layout(layout_id)
	sync_to_state()
	return lay_res


# =============================================================================
# Phase 2 · Tent Placement Preview Ghost + Footprint Ring + 2-Pill Halo
# =============================================================================
func _build_halo_controls() -> void:
	_halo_pill = UI.PocketShellPanel.new(false, 8, 8, 6)
	_halo_pill.name = "TentConfirmHalo"
	_halo_pill.visible = false
	_halo_pill.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_halo_pill)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 6)
	hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	_halo_pill.add_child(hbox)

	_halo_confirm_btn = UI.PocketKeyButton.new("check", "确认在此搭帐篷", false, "coral", Vector2(88, 28), false, "搭在这里")
	_halo_confirm_btn.pressed.connect(func() -> void:
		if _tent_locked:
			confirm_tent_at(_locked_tent_pos)
	)
	hbox.add_child(_halo_confirm_btn)

	_halo_retry_btn = UI.PocketKeyButton.new("", "重新选位置", false, "normal", Vector2(82, 28), false, "换个地方")
	_halo_retry_btn.pressed.connect(func() -> void:
		UI.play_sfx("tab", self)
		_tent_locked = false
		_sync_halo_position()
	)
	hbox.add_child(_halo_retry_btn)

	_site_reason_pill = UI.PocketShellPanel.new(false, 6, 10, 4)
	_site_reason_pill.name = "TentSiteReasonPill"
	_site_reason_pill.visible = false
	_site_reason_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_site_reason_pill)
	_site_reason_lbl = UI.make_label("", UI.COL_DANGER, 12)
	_site_reason_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_site_reason_pill.add_child(_site_reason_lbl)


func _ensure_tent_ghost() -> void:
	if _tent_ghost_node != null and is_instance_valid(_tent_ghost_node):
		return
	var loader: ValleySceneLoader = game.get("scene_loader") as ValleySceneLoader if game != null else null
	if loader == null or loader.catalog == null:
		return
	var b_meta: Dictionary = loader.catalog.get_block("prop_camp_tent")
	if b_meta.is_empty():
		return
	var remap_d: Dictionary = loader.catalog.resolve_effective_remap("prop_camp_tent", "default", {})
	var ugc_pkg: Dictionary = UgcProceduralAssetBuilder.instantiate_ugc_node(loader.catalog, b_meta, 101, {}, remap_d, true)
	var node: Node3D = ugc_pkg.get("node", null) as Node3D
	if node == null:
		return
	node.name = "OnboardingTentPreviewGhost"
	loader.blocks_root.add_child(node)
	_tent_ghost_node = node
	_tent_locked = false
	_update_tent_preview_world_pos(Vector3(-2.0, 0.0, -2.0))


func _cleanup_tent_ghost() -> void:
	if _tent_ghost_node != null and is_instance_valid(_tent_ghost_node):
		_tent_ghost_node.queue_free()
	_tent_ghost_node = null
	_tent_locked = false
	_hover_tent_reason_zh = ""
	if _site_reason_pill != null:
		_site_reason_pill.visible = false
	queue_redraw()


func _raycast_plane_y0(screen_pos: Vector2) -> Dictionary:
	if game == null:
		return {"ok": false}
	var cam: Camera3D = game.get("pixel_cam") as Camera3D
	if cam == null:
		return {"ok": false}
	var vp_pt: Vector2 = game.call("sub_vp_to_screen", Vector2.ZERO)
	if game.has_method("screen_to_sub_vp"):
		vp_pt = game.call("screen_to_sub_vp", screen_pos)
	var ro: Vector3 = cam.project_ray_origin(vp_pt)
	var rd: Vector3 = cam.project_ray_normal(vp_pt)
	var hit_v: Variant = Plane(Vector3.UP, 0.0).intersects_ray(ro, rd)
	if hit_v == null or not (hit_v is Vector3):
		return {"ok": false}
	return {"ok": true, "pos": hit_v as Vector3}


func _update_tent_preview_world_pos(raw_pos: Vector3) -> void:
	var loader: ValleySceneLoader = game.get("scene_loader") as ValleySceneLoader if game != null else null
	var tg = game.get("terrain_grid") if game != null else null
	var site: Dictionary = IslandLayouts.validate_tent_site(raw_pos, tg, loader.spawned_records if loader != null else [])
	_hover_tent_pos = site.get("snapped_pos", Vector3(snappedf(raw_pos.x, 0.25), 0.0, snappedf(raw_pos.z, 0.25))) as Vector3
	_hover_tent_valid = bool(site.get("ok", false))
	_hover_tent_reason_zh = String(site.get("reason_zh", "")) if not _hover_tent_valid else ""
	if _tent_ghost_node != null and is_instance_valid(_tent_ghost_node):
		_tent_ghost_node.position = _hover_tent_pos
	if loader != null and loader.catalog != null:
		loader.catalog.set_ghost_feedback_state("valid" if _hover_tent_valid else "overlap")
	_sync_site_reason_pill()
	queue_redraw()


func _sync_site_reason_pill() -> void:
	if _site_reason_pill == null or _site_reason_lbl == null:
		return
	if _tent_locked or _hover_tent_valid or _hover_tent_reason_zh.is_empty():
		_site_reason_pill.visible = false
		return
	_site_reason_lbl.text = _hover_tent_reason_zh
	_site_reason_pill.visible = true
	_site_reason_pill.reset_size()
	var win_sz: Vector2 = _active_win_size()
	var sp: Vector2 = game.call("_world_to_screen", _hover_tent_pos + Vector3(0.0, 2.2, 0.0)) if (game != null and game.has_method("_world_to_screen")) else (win_sz * 0.5)
	var pw: float = maxf(140.0, _site_reason_pill.size.x)
	var ph: float = maxf(26.0, _site_reason_pill.size.y)
	_site_reason_pill.position = Vector2(
		roundf(clampf(sp.x - pw * 0.5, 8.0, maxf(8.0, win_sz.x - pw - 8.0))),
		roundf(clampf(sp.y - ph - 10.0, 50.0, maxf(50.0, win_sz.y - ph - 12.0)))
	)


func _input(event: InputEvent) -> void:
	var rt: ValleyGameplayRuntime = _get_runtime()
	if not visible or rt == null or rt.onboarding == null or rt.onboarding.phase != "pitch_tent":
		return
	if event is InputEventMouseMotion and not _tent_locked:
		var hit: Dictionary = _raycast_plane_y0((event as InputEventMouseMotion).position)
		if bool(hit.get("ok", false)):
			_update_tent_preview_world_pos(hit["pos"] as Vector3)


func handle_world_left_click(screen_pos: Vector2) -> bool:
	var rt: ValleyGameplayRuntime = _get_runtime()
	if rt == null or rt.onboarding == null or rt.onboarding.phase != "pitch_tent":
		return false
	var hit: Dictionary = _raycast_plane_y0(screen_pos)
	if not bool(hit.get("ok", false)):
		return false
	_update_tent_preview_world_pos(hit["pos"] as Vector3)
	if not _hover_tent_valid:
		UI.play_sfx("tab", self)
		if hud != null and hud.has_method("show_toast"):
			hud.call("show_toast", "换片平坦开阔的草地吧")
		return true
	_tent_locked = true
	_locked_tent_pos = _hover_tent_pos
	UI.play_sfx("press", self)
	_sync_halo_position()
	return true


func _sync_halo_position() -> void:
	if _halo_pill == null:
		return
	if not _tent_locked:
		_halo_pill.visible = false
		return
	_halo_pill.visible = true
	_halo_pill.reset_size()
	var win_sz: Vector2 = _active_win_size()
	var sp: Vector2 = game.call("_world_to_screen", _locked_tent_pos) if (game != null and game.has_method("_world_to_screen")) else (win_sz * 0.5)
	var pw: float = maxf(184.0, _halo_pill.size.x)
	var ph: float = maxf(40.0, _halo_pill.size.y)
	_halo_pill.position = Vector2(
		roundf(clampf(sp.x - pw * 0.5, 8.0, maxf(8.0, win_sz.x - pw - 8.0))),
		roundf(clampf(sp.y + 28.0, 48.0, maxf(48.0, win_sz.y - ph - 10.0)))
	)


func confirm_tent_at(world_pos: Vector3) -> Dictionary:
	var rt: ValleyGameplayRuntime = _get_runtime()
	if rt == null:
		return {"ok": false, "reason": "not_ready"}
	var res: Dictionary = rt.pitch_camp_tent(world_pos)
	if bool(res.get("ok", false)):
		UI.play_sfx("success", self)
		_cleanup_tent_ghost()
		sync_to_state()
	return res


func _draw() -> void:
	var rt: ValleyGameplayRuntime = _get_runtime()
	if not visible or rt == null or rt.onboarding == null or rt.onboarding.phase != "pitch_tent":
		return
	if game == null or not game.has_method("_world_to_screen"):
		return
	var target_pos: Vector3 = _locked_tent_pos if _tent_locked else _hover_tent_pos
	var ok_col: Color = UI.COL_MINT if (_hover_tent_valid or _tent_locked) else UI.COL_DANGER
	var fill_col: Color = Color(ok_col.r, ok_col.g, ok_col.b, 0.16)
	# Project exact 3D tent footprint rectangle on ground (4.0m x 3.4m) + future cottage outer clearance dashed frame (4.8m x 3.6m)
	var corners_tent: Array[Vector3] = [
		target_pos + Vector3(-2.0, 0.04, -1.7),
		target_pos + Vector3(2.0, 0.04, -1.7),
		target_pos + Vector3(2.0, 0.04, 1.7),
		target_pos + Vector3(-2.0, 0.04, 1.7),
	]
	var pts: PackedVector2Array = PackedVector2Array()
	for c3 in corners_tent:
		var p2: Vector2 = game.call("_world_to_screen", c3)
		pts.append(Vector2(roundf(p2.x), roundf(p2.y)))
	if pts.size() == 4:
		draw_colored_polygon(pts, Color(ok_col.r, ok_col.g, ok_col.b, 0.14))
		# Clean corner L-brackets + subtle dashed edges (never heavy dotted dark box over foreground props)
		for ei in range(4):
			var a: Vector2 = pts[ei]
			var b: Vector2 = pts[(ei + 1) % 4]
			var seg_len: float = a.distance_to(b)
			var steps: int = maxi(6, int(roundf(seg_len / 6.0)))
			for si in range(steps + 1):
				var t: float = float(si) / float(steps)
				var near_corner: bool = (t <= 0.18 or t >= 0.82)
				if not near_corner and (si % 2 != 0):
					continue
				var p: Vector2 = Vector2(roundf(lerpf(a.x, b.x, t)), roundf(lerpf(a.y, b.y, t)))
				draw_rect(Rect2(p.x, p.y, 2.0, 2.0), Color(ok_col.r, ok_col.g, ok_col.b, 0.92 if near_corner else 0.58), true)


# =============================================================================
# Phase 4 · Camp Naming Ceremony
# =============================================================================
func _show_naming_card() -> void:
	if _name_card == null:
		_name_card = UI.PocketShellPanel.new(false, 14, 16, 14)
		_name_card.name = "CampNamingCard"
		_name_card.anchor_left = 0.5
		_name_card.anchor_right = 0.5
		_name_card.anchor_top = 0.5
		_name_card.anchor_bottom = 0.5
		_backdrop.add_child(_name_card)

		var vbox := VBoxContainer.new()
		vbox.add_theme_constant_override("separation", 10)
		_name_card.add_child(vbox)

		var title := UI.make_label("给这座新小岛起个名字", UI.COL_LIGHT_TEXT, 12)
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vbox.add_child(title)

		_name_edit = LineEdit.new()
		_name_edit.text = "MaiValley"
		_name_edit.max_length = 16
		var pf: Font = UI.get_pixel_font()
		if pf != null:
			_name_edit.add_theme_font_override("font", pf)
		_name_edit.add_theme_font_size_override("font_size", 12)
		_name_edit.add_theme_color_override("font_color", UI.COL_LIGHT_TEXT)
		_name_edit.add_theme_color_override("caret_color", UI.COL_INK)
		_name_edit.add_theme_color_override("selection_color", Color(UI.COL_CORAL.r, UI.COL_CORAL.g, UI.COL_CORAL.b, 0.32))
		_name_edit.add_theme_stylebox_override("normal", UI.make_pixel_tile_style(UI.COL_LIGHT_KEY, UI.COL_LIGHT_LCD_RULE, UI.COL_LIGHT_KEY_HI, 4))
		_name_edit.add_theme_stylebox_override("focus", UI.make_pixel_tile_style(UI.COL_LIGHT_LCD, UI.COL_CORAL, UI.COL_LIGHT_KEY_HI, 4))
		_name_edit.text_submitted.connect(func(sub_t: String) -> void:
			confirm_island_name(sub_t)
		)
		vbox.add_child(_name_edit)

		var ok_btn := UI.PocketKeyButton.new("check", "定下岛名", false, "coral", Vector2(112, 32), false, "定下岛名")
		ok_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		ok_btn.pressed.connect(func() -> void:
			confirm_island_name(_name_edit.text if _name_edit != null else "MaiValley")
		)
		vbox.add_child(ok_btn)

	_name_card.visible = true
	_layout_name_card(_active_win_size())
	if _name_edit != null:
		_name_edit.call_deferred("grab_focus")
		_name_edit.set_deferred("caret_column", _name_edit.text.length())


func confirm_island_name(island_name_str: String) -> Dictionary:
	var rt: ValleyGameplayRuntime = _get_runtime()
	if rt == null:
		return {"ok": false, "reason": "not_ready"}
	var res: Dictionary = rt.complete_arrival_naming(island_name_str)
	if bool(res.get("ok", false)):
		sync_to_state()
		if hud != null and hud.has_method("show_toast"):
			hud.call("show_toast", "营地已安顿好，去小摊备齐鱼竿和洒水壶吧")
		if hud != null and hud.has_method("sync_all_state"):
			hud.call("sync_all_state")
		onboarding_completed.emit(String(res.get("island_name", "MaiValley")))
	return res
