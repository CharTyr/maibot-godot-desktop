extends Control
class_name IsleContextMenu
## Bouncy Icon-Led Click-At-Spot World Action Popup, Hover Tag & S-Tier In-World Price/Fitting Ticket
## (Rounded Millennium Hardware UI):
## - Hold and drag with the left button, or right-click for persistent action pills.
## - Clicking physical furniture or mannequins in the Management Cabin opens an S-tier floating
##   hardware price / 3-view fitting ticket with a high-contrast dark oscilloscope price readout
##   (>11:1 contrast), exact 2x integer 3-view try-on (front/side/back), recessed balance status pill,
##   and tactile 3D mechanical Coral buy keycap while keeping adjacent displays 1-click comparable.
## - Uses M.KeycapState + mouse_default_cursor_shape (zero cursor stomping by IsleUiRoot!).

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const Maker = preload("res://scripts/valley_character_maker.gd")

signal action_selected(action: Dictionary)
signal menu_closed()
signal ticket_outside_clicked(screen_pos: Vector2)
signal dining_action_selected(action_id: String, payload: Dictionary)
signal music_action_selected(action_id: String, payload: Dictionary)
signal custom_midi_pick_requested(payload: Dictionary)
signal habitat_action_selected(action_id: String, payload: Dictionary)
signal exhibition_action_selected(action_id: String, payload: Dictionary)

const POP_ITEM_DUR_S: float = 0.145
const POP_STAGGER_S: float = 0.028
const DOUBLE_CLICK_MS: int = 400
const DOUBLE_CLICK_RADIUS_UI: float = 24.0
const HOLD_MS := 240
const DRAG_DEAD_ZONE := 14.0
const POSE_TAGS: Array[String] = ["正面", "侧面", "背面"]

const GYROID_PITCH_STEPS: Array[int] = [-5, -3, 0, 2, 4, 7]
const JUKEBOX_ARRANGEMENT_MODES: Array[String] = [
	"chamber_original",
	"rainy_music_box",
	"campfire_guitar",
	"toy_noteblock",
]
const JUKEBOX_MODE_LABELS_ZH: Dictionary = {
	"chamber_original": "室内原编",
	"rainy_music_box": "雨夜八音盒",
	"campfire_guitar": "篝火木吉他",
	"toy_noteblock": "积木音符盒",
}
const EXHIBITION_SLOTS: Array[String] = [
	"exhibit_plinth_0",
	"exhibit_plinth_1",
	"plaza_easel",
]

var is_open: bool = false
var _actions: Array[Dictionary] = []
var _anchor_pos: Vector2 = Vector2.ZERO
var _project_anchor: Callable
var _click_offset: Vector2
var _flip_below: bool = false
var _panel_rect: Rect2 = Rect2() # Bounding box of ticket or all bouncy pills
var _row_rects: Array[Rect2] = [] # CTA rect for ticket, or per-pill rects for bouncy menu
var _ticket_close_rect: Rect2 = Rect2()
var _ticket_fit_rect: Rect2 = Rect2()
var _ticket_dye_rects: Array[Dictionary] = []
var _hover_row: int = -1
var _open_msec: int = 0
var _hold_started_ms := -1
var _hold_origin := Vector2.ZERO
var _hold_pointer := Vector2.ZERO
var _drag_select := false
var _radial_layout := false
var _last_tap_ms := -1000
var _last_tap_pos := Vector2.ZERO
var _last_tap_kind := ""
var _second_tap := false
var _pop_elapsed: float = 0.0
var _pop_animating: bool = false
var _ui_tier: int = M.TIER_DESKTOP
var _kstate: M.KeycapState = M.KeycapState.new()

var _ticket: Dictionary = {}

var _hover_text: String = ""
var _hover_icon: String = ""
var _hover_pos: Vector2 = Vector2.ZERO
var _drawn_hover_pos: Vector2 = Vector2(-9999.0, -9999.0)
var _hover_text_w: float = 0.0
var _last_cursor_shape: int = -1


func _ui_to_screen(pt: Vector2) -> Vector2:
	var par := get_parent()
	while par != null:
		if par.has_method("ui_to_screen"):
			return par.call("ui_to_screen", pt) as Vector2
		par = par.get_parent()
	return pt


func _ready() -> void:
	process_priority = 11 # Reproject the click after IsleCameraRig (+10).
	visible = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_process(false)
	resized.connect(func() -> void:
		if _hold_started_ms >= 0 or _drag_select:
			close_menu()
			return
		if not is_open:
			return
		_ui_tier = M.ui_tier(size)
		if not _ticket.is_empty():
			_layout_ticket(size)
		elif not _actions.is_empty():
			_layout_bouncy_pills(size)
		queue_redraw()
	)


func _apply_cursor_shape(shape: DisplayServer.CursorShape) -> void:
	var si := int(shape)
	if si == _last_cursor_shape:
		return
	_last_cursor_shape = si
	DisplayServer.cursor_set_shape(shape)


func set_hover_hint(screen_pos: Vector2, label: String, icon_name: String = "") -> void:
	if is_open or _hold_started_ms >= 0:
		if not _hover_text.is_empty():
			_hover_text = ""
			_hover_icon = ""
			_hover_text_w = 0.0
			_drawn_hover_pos = Vector2(-9999.0, -9999.0)
			queue_redraw()
		return
	var next_pos := Vector2(roundf(screen_pos.x), roundf(screen_pos.y))
	var text_changed := (_hover_text != label)
	var icon_changed := (_hover_icon != icon_name)
	var pos_changed := (not label.is_empty() and _drawn_hover_pos != next_pos)
	if text_changed:
		_hover_text = label
		_hover_text_w = M.measure_text_px(label, 12) if not label.is_empty() else 0.0
	if icon_changed:
		_hover_icon = icon_name
	_hover_pos = next_pos
	_apply_cursor_shape(DisplayServer.CURSOR_POINTING_HAND if not label.is_empty() else DisplayServer.CURSOR_ARROW)
	if text_changed or icon_changed or pos_changed:
		_drawn_hover_pos = next_pos if not label.is_empty() else Vector2(-9999.0, -9999.0)
		queue_redraw()


func clear_hover_hint() -> void:
	if not _hover_text.is_empty():
		_hover_text = ""
		_hover_icon = ""
		_hover_text_w = 0.0
		_drawn_hover_pos = Vector2(-9999.0, -9999.0)
		_apply_cursor_shape(DisplayServer.CURSOR_ARROW)
		queue_redraw()


func finish_animation_immediately() -> void:
	_pop_elapsed = 2.0
	_pop_animating = false
	modulate.a = 1.0
	set_process(_project_anchor.is_valid())
	queue_redraw()


func is_active_for_render_budget() -> bool:
	return is_open or _pop_animating


func get_popup_bounds() -> Rect2:
	return _panel_rect


static func _merge_pill_context(base: Dictionary, context: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for k in context.keys():
		var ks := String(k)
		if ks == "callbacks":
			continue
		out[ks] = context[k]
	for bk in base.keys():
		out[bk] = base[bk]
	var cbs_v: Variant = context.get("callbacks", {})
	if cbs_v is Dictionary:
		var aid := String(out.get("action_id", ""))
		if not aid.is_empty() and (cbs_v as Dictionary).has(aid):
			out["callback"] = (cbs_v as Dictionary)[aid]
	return out


static func _gyroid_pitch_label_zh(semi: int) -> String:
	match semi:
		-5: return "低音"
		-3: return "次低"
		2: return "明亮"
		4: return "清脆"
		7: return "高音"
		_: return "原调"


static func _next_gyroid_pitch(semi: int) -> int:
	var idx := GYROID_PITCH_STEPS.find(semi)
	if idx < 0:
		return GYROID_PITCH_STEPS[2] # 0
	return GYROID_PITCH_STEPS[(idx + 1) % GYROID_PITCH_STEPS.size()]


static func is_habitat_item(item_id: String, meta: Dictionary = {}) -> bool:
	if item_id.begins_with("furn_aquarium_") or item_id.begins_with("furn_terrarium_"):
		return true
	if item_id in ["furn_outdoor_koi_basin", "furn_fish_cooler", "furn_artisanal_bug_cage"]:
		return true
	if item_id.begins_with("fish_") or item_id.begins_with("bug_") or item_id.begins_with("sea_"):
		return true
	return not String(meta.get("habitat_kind", "")).strip_edges().is_empty()


static func resolve_habitat_kind(item_id: String, meta: Dictionary = {}) -> String:
	var explicit := String(meta.get("habitat_kind", "")).strip_edges().to_lower()
	if not explicit.is_empty():
		return explicit
	if item_id.begins_with("furn_aquarium_"):
		return "aquarium"
	if item_id.begins_with("furn_terrarium_"):
		return "terrarium"
	if item_id == "furn_outdoor_koi_basin":
		return "koi_basin"
	if item_id == "furn_fish_cooler":
		return "cooler"
	if item_id == "furn_artisanal_bug_cage":
		return "cage"
	if item_id.begins_with("bug_"):
		return "terrarium"
	if item_id.begins_with("fish_") or item_id.begins_with("sea_"):
		return "aquarium"
	return "aquarium"


static func build_dining_pills(context: Dictionary = {}) -> Array[Dictionary]:
	## G1 Shared Dining capsule pills: 品尝, 邀搭档共餐 (0 new modals!).
	var portions: int = int(context.get("served_portions", 2))
	var no_servings: bool = (portions <= 0)
	var invite_disabled: bool = no_servings or bool(context.get("invite_disabled", false))
	var out: Array[Dictionary] = [
		_merge_pill_context({
			"kind": "g1_taste_dish",
			"action_id": "taste_dish",
			"pill_group": "g1_dining",
			"label": "品尝",
			"icon": "cooking_pot",
			"tone": "coral",
			"capsule": true,
			"served_portions": portions,
			"disabled": no_servings,
		}, context),
		_merge_pill_context({
			"kind": "g1_invite_partner_dine",
			"action_id": "invite_partner_dine",
			"pill_group": "g1_dining",
			"label": "邀搭档共餐",
			"icon": "users",
			"tone": "mint",
			"capsule": true,
			"served_portions": portions,
			"disabled": invite_disabled,
		}, context),
	]
	return out


static func build_show_and_tell_pills(context: Dictionary = {}) -> Array[Dictionary]:
	## G1 Zero-Ownership-Transfer Show-and-Tell capsule pills: 看一看, 帮她摆好, 留作纪念, 邀搭档来看.
	var is_keepsake: bool = bool(context.get("is_keepsake", false))
	var can_help_place: bool = bool(context.get("can_help_place", true))
	var can_invite_partner: bool = bool(context.get("can_invite_partner", true))
	var out: Array[Dictionary] = [
		_merge_pill_context({
			"kind": "g1_moment_inspect",
			"action_id": "inspect",
			"pill_group": "g1_show_and_tell",
			"label": "看一看",
			"icon": "search",
			"tone": "coral",
			"capsule": true,
		}, context),
		_merge_pill_context({
			"kind": "g1_moment_help_place",
			"action_id": "help_place",
			"pill_group": "g1_show_and_tell",
			"label": "帮她摆好",
			"icon": "house_edit",
			"tone": "mint",
			"capsule": true,
			"disabled": not can_help_place,
		}, context),
		_merge_pill_context({
			"kind": "g1_moment_mark_keepsake",
			"action_id": "mark_keepsake",
			"pill_group": "g1_show_and_tell",
			"label": "留作纪念",
			"icon": "star",
			"tone": "normal",
			"capsule": true,
			"is_keepsake": is_keepsake,
			"disabled": is_keepsake,
		}, context),
		_merge_pill_context({
			"kind": "g1_moment_invite_partner",
			"action_id": "invite_partner",
			"pill_group": "g1_show_and_tell",
			"label": "邀搭档来看",
			"icon": "users",
			"tone": "normal",
			"capsule": true,
			"disabled": not can_invite_partner,
		}, context),
	]
	return out


static func build_gyroid_pills(context: Dictionary = {}) -> Array[Dictionary]:
	## G3 2-tap Gyroid tuning & mute capsule pills (pattern 0..3, major-pentatonic pitch lock, mute).
	var meta_v: Variant = context.get("meta", {})
	var meta: Dictionary = (meta_v as Dictionary) if (meta_v is Dictionary) else {}
	var pat_idx: int = clampi(int(context.get("pattern_idx", meta.get("pattern_idx", 0))), 0, 3)
	var pitch_semi: int = int(context.get("pitch_semi", meta.get("pitch_semi", 0)))
	var muted: bool = bool(context.get("muted", meta.get("muted", false)))
	var next_pat: int = (pat_idx + 1) % 4
	var next_pitch: int = _next_gyroid_pitch(pitch_semi)
	var out: Array[Dictionary] = [
		_merge_pill_context({
			"kind": "g3_gyroid_cycle_pattern",
			"action_id": "gyroid_cycle_pattern",
			"pill_group": "g3_gyroid",
			"label": "换节拍 %d/4" % (pat_idx + 1),
			"icon": "gyroid",
			"tone": "mint",
			"capsule": true,
			"pattern_idx": pat_idx,
			"next_pattern_idx": next_pat,
		}, context),
		_merge_pill_context({
			"kind": "g3_gyroid_cycle_pitch",
			"action_id": "gyroid_cycle_pitch",
			"pill_group": "g3_gyroid",
			"label": "调音高·%s" % _gyroid_pitch_label_zh(pitch_semi),
			"icon": "music",
			"tone": "normal",
			"capsule": true,
			"pitch_semi": pitch_semi,
			"next_pitch_semi": next_pitch,
		}, context),
		_merge_pill_context({
			"kind": "g3_gyroid_toggle_mute",
			"action_id": "gyroid_toggle_mute",
			"pill_group": "g3_gyroid",
			"label": "取消静音" if muted else "静音",
			"icon": "sliders",
			"tone": "coral" if muted else "normal",
			"capsule": true,
			"muted": muted,
			"next_muted": not muted,
		}, context),
	]
	return out


static func build_jukebox_pills(context: Dictionary = {}) -> Array[Dictionary]:
	## G3 Jukebox 4-mode arrangement cycle pill + Desktop-only custom .mid picker trigger (0 new modals!).
	var cur_mode: String = String(context.get("arrangement_mode", "chamber_original"))
	var mode_idx: int = JUKEBOX_ARRANGEMENT_MODES.find(cur_mode)
	if mode_idx < 0:
		mode_idx = 0
		cur_mode = JUKEBOX_ARRANGEMENT_MODES[0]
	var next_mode: String = JUKEBOX_ARRANGEMENT_MODES[(mode_idx + 1) % JUKEBOX_ARRANGEMENT_MODES.size()]
	var mode_lbl: String = String(JUKEBOX_MODE_LABELS_ZH.get(cur_mode, "室内原编"))
	var is_playing: bool = bool(context.get("is_playing", true))
	var custom_active: bool = bool(context.get("custom_midi_active", false))
	var is_desktop: bool = (not OS.has_feature("web")) and bool(context.get("allow_desktop_midi", true))

	var out: Array[Dictionary] = [
		_merge_pill_context({
			"kind": "g3_jukebox_cycle_mode",
			"action_id": "jukebox_cycle_mode",
			"pill_group": "g3_jukebox",
			"label": "编曲·%s" % mode_lbl,
			"icon": "vinyl",
			"tone": "coral",
			"capsule": true,
			"arrangement_mode": cur_mode,
			"next_arrangement_mode": next_mode,
			"mode_index": mode_idx,
		}, context),
	]
	if bool(context.get("include_toggle_play", true)):
		out.append(_merge_pill_context({
			"kind": "g3_jukebox_toggle_play",
			"action_id": "jukebox_toggle_play",
			"pill_group": "g3_jukebox",
			"label": "暂停播放" if is_playing else "播放唱片",
			"icon": "music",
			"tone": "mint",
			"capsule": true,
			"is_playing": is_playing,
		}, context))
	if is_desktop:
		out.append(_merge_pill_context({
			"kind": "g3_jukebox_pick_custom_midi",
			"action_id": "jukebox_pick_custom_midi",
			"pill_group": "g3_jukebox",
			"label": "自选乐谱",
			"icon": "folder",
			"tone": "normal",
			"capsule": true,
			"desktop_only": true,
			"file_ext": ".mid",
		}, context))
		if custom_active:
			out.append(_merge_pill_context({
				"kind": "g3_jukebox_clear_custom_midi",
				"action_id": "jukebox_clear_custom_midi",
				"pill_group": "g3_jukebox",
				"label": "切回内置曲",
				"icon": "undo",
				"tone": "normal",
				"capsule": true,
				"desktop_only": true,
			}, context))
	return out


static func build_instrument_pills(context: Dictionary = {}) -> Array[Dictionary]:
	## G3 Placed instrument pentatonic overlay trigger pill.
	var out: Array[Dictionary] = [
		_merge_pill_context({
			"kind": "g3_instrument_play",
			"action_id": "instrument_play",
			"pill_group": "g3_instrument",
			"label": "自由弹奏",
			"icon": "guitar",
			"tone": "coral",
			"capsule": true,
		}, context),
	]
	if bool(context.get("can_jam_sync", false)):
		out.append(_merge_pill_context({
			"kind": "g3_instrument_jam_sync",
			"action_id": "instrument_jam_sync",
			"pill_group": "g3_instrument",
			"label": "合奏呼应",
			"icon": "music",
			"tone": "mint",
			"capsule": true,
		}, context))
	return out


static func default_habitat_capacity(item_id: String, single_wrapped: bool = false) -> int:
	if single_wrapped:
		return 1
	match item_id:
		"furn_aquarium_panorama", "furn_terrarium_conservatory":
			return 6
		"furn_outdoor_koi_basin":
			return 4
		"furn_aquarium_tabletop", "furn_terrarium_dome":
			return 3
		"furn_fish_cooler", "furn_artisanal_bug_cage":
			return 2
		_:
			return 1 if (item_id.begins_with("fish_") or item_id.begins_with("bug_") or item_id.begins_with("sea_")) else 3


static func build_habitat_pills(context: Dictionary = {}) -> Array[Dictionary]:
	## G5 Living Habitat capsule pills: 放养/取出, 喂食, 清洁, 换景, 开关灯 (reuses pocket picker, 0 new modals!).
	## Supports furn_aquarium_*, furn_terrarium_*, furn_outdoor_koi_basin, furn_fish_cooler,
	## furn_artisanal_bug_cage, and single-wrapped critter tanks.
	var item_id: String = String(context.get("item_id", ""))
	var meta_v: Variant = context.get("meta", {})
	var meta: Dictionary = (meta_v as Dictionary) if (meta_v is Dictionary) else {}
	var hab_kind: String = resolve_habitat_kind(item_id, meta)
	var is_single_wrapped: bool = bool(context.get("single_wrapped", item_id.begins_with("fish_") or item_id.begins_with("bug_") or item_id.begins_with("sea_")))
	var occ_v: Variant = meta.get("occupants", [])
	var occ_cnt: int = (occ_v as Array).size() if (occ_v is Array) else (1 if is_single_wrapped else 0)
	var hab_cap: int = int(meta.get("habitat_cap", context.get("habitat_cap", default_habitat_capacity(item_id, is_single_wrapped))))
	var scape_v: Variant = meta.get("scape", {})
	var scape: Dictionary = (scape_v as Dictionary) if (scape_v is Dictionary) else {}
	var light_on: bool = String(scape.get("lighting", "warm_amber")) != "off"
	var stock_icon: String = "fish" if hab_kind in ["aquarium", "koi_basin", "cooler"] else "butterfly"

	var out: Array[Dictionary] = [
		_merge_pill_context({
			"kind": "g5_habitat_stock_toggle",
			"action_id": "stock_or_remove",
			"pill_group": "g5_habitat",
			"label": "放养/取出",
			"icon": stock_icon,
			"tone": "coral",
			"capsule": true,
			"habitat_kind": hab_kind,
			"single_wrapped": is_single_wrapped,
			"occupant_count": occ_cnt,
			"habitat_cap": hab_cap,
			"use_pocket_picker": not is_single_wrapped,
		}, context),
		_merge_pill_context({
			"kind": "g5_habitat_feed",
			"action_id": "feed",
			"pill_group": "g5_habitat",
			"label": "喂食",
			"icon": "fish_bait",
			"tone": "mint",
			"capsule": true,
			"habitat_kind": hab_kind,
			"disabled": (not is_single_wrapped) and occ_cnt <= 0,
		}, context),
		_merge_pill_context({
			"kind": "g5_habitat_clean",
			"action_id": "clean",
			"pill_group": "g5_habitat",
			"label": "清洁",
			"icon": "water",
			"tone": "normal",
			"capsule": true,
			"habitat_kind": hab_kind,
		}, context),
		_merge_pill_context({
			"kind": "g5_habitat_scape",
			"action_id": "scape",
			"pill_group": "g5_habitat",
			"label": "换景",
			"icon": "leaf",
			"tone": "normal",
			"capsule": true,
			"habitat_kind": hab_kind,
			"use_pocket_picker": true,
		}, context),
		_merge_pill_context({
			"kind": "g5_habitat_toggle_light",
			"action_id": "toggle_light",
			"pill_group": "g5_habitat",
			"label": "开关灯",
			"icon": "lamp",
			"tone": "mint" if light_on else "normal",
			"capsule": true,
			"habitat_kind": hab_kind,
			"light_on": light_on,
			"next_light_on": not light_on,
		}, context),
	]
	return out


static func build_exhibition_pills(context: Dictionary = {}) -> Array[Dictionary]:
	## G10 Seasonal Exhibition capsule pills: 参展, 取回, 欣赏 (zero G, zero buy button!).
	## Supports exhibit_plinth_0 (Hero), exhibit_plinth_1 (Partner), and plaza_easel.
	var slot_id: String = String(context.get("exhibit_slot", context.get("slot_id", "exhibit_plinth_0")))
	if not EXHIBITION_SLOTS.has(slot_id):
		slot_id = "exhibit_plinth_0"
	var has_exhibit: bool = bool(context.get("has_exhibit", false))
	var is_partner_slot: bool = (slot_id == "exhibit_plinth_1")
	var can_curate: bool = bool(context.get("can_curate", not is_partner_slot))
	var can_reclaim: bool = has_exhibit and bool(context.get("can_reclaim", not is_partner_slot))
	var is_easel: bool = (slot_id == "plaza_easel")

	var out: Array[Dictionary] = []
	if can_curate:
		out.append(_merge_pill_context({
			"kind": "g10_exhibit_curate",
			"action_id": "curate",
			"pill_group": "g10_exhibition",
			"label": "参展",
			"icon": "palette" if is_easel else "stamp",
			"tone": "coral",
			"capsule": true,
			"exhibit_slot": slot_id,
			"use_pocket_picker": not is_easel,
			"use_design_picker": is_easel,
		}, context))
	if can_reclaim:
		out.append(_merge_pill_context({
			"kind": "g10_exhibit_reclaim",
			"action_id": "reclaim",
			"pill_group": "g10_exhibition",
			"label": "取回",
			"icon": "package",
			"tone": "normal",
			"capsule": true,
			"exhibit_slot": slot_id,
		}, context))
	if has_exhibit or is_partner_slot:
		out.append(_merge_pill_context({
			"kind": "g10_exhibit_admire",
			"action_id": "admire",
			"pill_group": "g10_exhibition",
			"label": "欣赏",
			"icon": "sparkle",
			"tone": "mint",
			"capsule": true,
			"exhibit_slot": slot_id,
			"disabled": not has_exhibit,
		}, context))
	return out


func open_dining_menu(screen_pos: Vector2, context: Dictionary = {}) -> void:
	open_at(screen_pos, build_dining_pills(context))


func open_show_and_tell_menu(screen_pos: Vector2, context: Dictionary = {}) -> void:
	open_at(screen_pos, build_show_and_tell_pills(context))


func open_gyroid_menu(screen_pos: Vector2, context: Dictionary = {}) -> void:
	open_at(screen_pos, build_gyroid_pills(context))


func open_jukebox_menu(screen_pos: Vector2, context: Dictionary = {}) -> void:
	open_at(screen_pos, build_jukebox_pills(context))


func open_instrument_menu(screen_pos: Vector2, context: Dictionary = {}) -> void:
	open_at(screen_pos, build_instrument_pills(context))


func open_habitat_menu(screen_pos: Vector2, context: Dictionary = {}) -> void:
	open_at(screen_pos, build_habitat_pills(context))


func open_exhibition_menu(screen_pos: Vector2, context: Dictionary = {}) -> void:
	open_at(screen_pos, build_exhibition_pills(context))


func _dispatch_chosen_action(raw_act: Dictionary) -> void:
	var cb: Variant = raw_act.get("callback", Callable())
	var chosen: Dictionary = raw_act.duplicate(true)
	if cb is Callable and (cb as Callable).is_valid():
		(cb as Callable).call(chosen)
	var grp := String(chosen.get("pill_group", ""))
	var aid := String(chosen.get("action_id", chosen.get("kind", "")))
	if grp == "g1_dining" or grp == "g1_show_and_tell":
		dining_action_selected.emit(aid, chosen)
	elif grp == "g3_gyroid" or grp == "g3_jukebox" or grp == "g3_instrument":
		music_action_selected.emit(aid, chosen)
		if aid == "jukebox_pick_custom_midi" and not OS.has_feature("web"):
			custom_midi_pick_requested.emit(chosen)
	elif grp == "g5_habitat":
		habitat_action_selected.emit(aid, chosen)
	elif grp == "g10_exhibition":
		exhibition_action_selected.emit(aid, chosen)
	action_selected.emit(chosen)


func is_action_menu_open() -> bool:
	return is_open and _ticket.is_empty()


func _clamp_anchor(point: Vector2, vs: Vector2) -> Vector2:
	return point.round().clamp(Vector2(14, 14), vs - Vector2(14, 14))


func _follow_world_click() -> void:
	var point: Vector2 = _project_anchor.call() + _click_offset
	if not Rect2(Vector2.ZERO, size).has_point(point):
		close_menu()
		return
	var anchor := _clamp_anchor(point, size)
	if anchor == _anchor_pos:
		return
	_anchor_pos = anchor
	_layout_bouncy_pills(size)
	_hover_row = _hover_row_at(get_local_mouse_position())
	_kstate.set_hover("row_%d" % _hover_row if _hover_row >= 0 else "", self)
	queue_redraw()


func begin_hold(point: Vector2, actions: Array[Dictionary], double_click: bool) -> void:
	if actions.is_empty():
		return
	clear_hover_hint()
	_hold_origin = point
	_hold_pointer = point
	_hold_started_ms = Time.get_ticks_msec()
	_actions = actions
	_second_tap = (
		double_click and _hold_started_ms - _last_tap_ms <= DOUBLE_CLICK_MS
		and point.distance_to(_last_tap_pos) <= DOUBLE_CLICK_RADIUS_UI and actions[0].kind == _last_tap_kind
	)
	_last_tap_ms = -1000
	set_process(true)


func _finish_tap(point: Vector2) -> void:
	var first := _actions[0]
	if point.distance_to(_hold_origin) > DRAG_DEAD_ZONE:
		close_menu()
		return
	if _second_tap:
		_try_quick_action(first)
	else:
		close_menu()
		_last_tap_ms = Time.get_ticks_msec()
		_last_tap_pos = _hold_origin
		_last_tap_kind = first.kind


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and (_hold_started_ms >= 0 or _drag_select):
		close_menu()


func open_at(screen_pos: Vector2, actions: Array[Dictionary], ticket: Dictionary = {}, project_anchor: Callable = Callable(), drag_select: bool = false) -> void:
	_hold_started_ms = -1
	_last_tap_ms = -1000
	_drag_select = drag_select
	if actions.is_empty():
		close_menu()
		return
	clear_hover_hint()
	_actions = actions.duplicate(true)
	_hover_row = -1
	_kstate.reset(self)
	var vs := size
	if vs.x < 64.0:
		vs = Vector2(660.0, 414.0)
	_ui_tier = M.ui_tier(vs)
	_anchor_pos = screen_pos if _drag_select else _clamp_anchor(screen_pos, vs)
	_project_anchor = project_anchor
	if _project_anchor.is_valid():
		# A mesh hit may report the tile center. Preserve the actual point the player clicked.
		_click_offset = screen_pos - (_project_anchor.call() as Vector2)
	_ticket = ticket
	if _ticket.is_empty():
		_ticket_close_rect = Rect2()
		_layout_bouncy_pills(vs)
	else:
		_layout_ticket(vs)
	_open_msec = Time.get_ticks_msec()
	is_open = true
	mouse_filter = Control.MOUSE_FILTER_PASS
	if _drag_select or DisplayServer.get_name() == "headless":
		_pop_elapsed = 2.0
		_pop_animating = false
		modulate.a = 1.0
		set_process(_project_anchor.is_valid())
	else:
		_pop_elapsed = 0.0
		_pop_animating = true
		var rm_open := IsleMotionScript.is_reduced_motion()
		modulate.a = 0.25 if not _ticket.is_empty() else (0.0 if rm_open else 1.0)
		set_process(true)
	ValleyPocketUiTheme.play_sfx("tab", self)
	queue_redraw()


func ticket_action() -> Dictionary:
	return _actions[0] if not _ticket.is_empty() and not _actions.is_empty() else {}


func update_quote(quote: Dictionary) -> void:
	_ticket.merge(quote, true)
	if quote.has("selected_dye"):
		var nd := int(quote["selected_dye"])
		for i in range(_actions.size()):
			_actions[i]["dye"] = nd
	if not _ticket.is_empty():
		_layout_ticket(size if size.x >= 64.0 else Vector2(660.0, 414.0))
	queue_redraw()


func _ticket_enabled() -> bool:
	return (not _ticket.is_empty()) and String(_ticket.get("status", "")).is_empty()


func _layout_ticket(vs: Vector2) -> void:
	var tier := M.ui_tier(vs)
	var is_tiny := (tier == M.TIER_TINY)
	var fitting := _ticket.has("views")
	var dyes_arr: Array = _ticket.get("dyes", []) as Array
	var has_dyes := fitting and dyes_arr.size() > 0
	var width := (308.0 if is_tiny else 320.0) if fitting else (270.0 if is_tiny else 286.0)
	var height := ((216.0 if is_tiny else 220.0) if has_dyes else (196.0 if is_tiny else 200.0)) if fitting else (136.0 if is_tiny else 142.0)
	width = minf(width, vs.x - 12.0)
	height = minf(height, vs.y - 12.0)
	# Keep neighboring displays clickable when comparing items along a showroom row.
	var gap := 34.0 if vs.y <= 430.0 else 64.0
	var above := _anchor_pos.y - gap - height
	var below := _anchor_pos.y + gap
	var x := _anchor_pos.x - width * 0.5
	var y := above
	if below + height < vs.y - 10.0 and (_anchor_pos.y > vs.y * 0.55 or above < 10.0):
		y = below
	elif above < 10.0:
		x = _anchor_pos.x + gap if _anchor_pos.x < vs.x * 0.5 else _anchor_pos.x - gap - width
		y = _anchor_pos.y - height * 0.5
	var rx := roundf(clampf(x, 6.0, maxf(6.0, vs.x - width - 6.0)))
	var ry := roundf(clampf(y, 6.0, maxf(6.0, vs.y - height - 6.0)))
	_panel_rect = Rect2(rx, ry, width, height)
	_ticket_close_rect = Rect2(_panel_rect.end.x - 10.0 - 22.0, _panel_rect.position.y + 8.0, 22.0, 22.0)
	var cta_h := 28.0 if fitting else 30.0
	var cta_y := _panel_rect.end.y - 9.0 - cta_h
	var has_fit_jump := fitting and (_ticket.get("on_open_fitting", Callable()) is Callable) and (_ticket.get("on_open_fitting", Callable()) as Callable).is_valid()
	if fitting and _actions.size() >= 2:
		var prim_w := 82.0 if is_tiny else 88.0
		var sec_w := 48.0 if is_tiny else 56.0
		var fit_w := 44.0 if is_tiny else 48.0
		var prim_r := Rect2(_panel_rect.end.x - 10.0 - prim_w, cta_y, prim_w, cta_h)
		var sec_r := Rect2(prim_r.position.x - 4.0 - sec_w, cta_y, sec_w, cta_h)
		_row_rects = [prim_r, sec_r]
		_ticket_fit_rect = Rect2(sec_r.position.x - 4.0 - fit_w, cta_y, fit_w, cta_h) if has_fit_jump else Rect2()
	else:
		var cta_w := 92.0 if is_tiny else 98.0
		_row_rects = [Rect2(_panel_rect.end.x - 10.0 - cta_w, cta_y, cta_w, cta_h)]
		_ticket_fit_rect = Rect2()
	_ticket_dye_rects.clear()
	if has_dyes:
		var sw_sz := 16.0
		var sw_gap := 5.0
		var sw_y := cta_y - 6.0 - sw_sz
		var tot_sw := float(dyes_arr.size()) * sw_sz + float(maxi(0, dyes_arr.size() - 1)) * sw_gap
		var sx0 := roundf(_panel_rect.position.x + (_panel_rect.size.x - tot_sw) * 0.5)
		for di in range(dyes_arr.size()):
			_ticket_dye_rects.append({"dye": int(dyes_arr[di]), "rect": Rect2(sx0 + float(di) * (sw_sz + sw_gap), sw_y, sw_sz, sw_sz)})


func _draw_ticket(f: Font) -> void:
	var r := _panel_rect
	var x := r.position.x
	var y := r.position.y
	var t := clampf(_pop_elapsed / POP_ITEM_DUR_S, 0.0, 1.0)
	var ease_k := IsleMotionScript.ease_out_ui(t)
	var pop_off := Vector2.ZERO
	if not IsleMotionScript.is_reduced_motion():
		var to_anchor := _anchor_pos - r.get_center()
		var dir := to_anchor.normalized() if to_anchor.length_squared() > 1.0 else Vector2(0.0, 1.0)
		pop_off = (dir * (6.0 * (1.0 - ease_k))).round()
	draw_set_transform(pop_off, 0.0)

	# Layer 1: Molded Millennium Hardware Chassis
	M.draw_chassis(self, r, true, M.COL_PANEL)

	var status := String(_ticket.get("status", ""))
	var enabled := status.is_empty()
	var affordable := (status != "余额不足" and status != "已售罄")

	# Header Row: [New pill if new] [Item Name] --- [Dark Oscilloscope Price Readout] [x]
	var raw_name := String(_ticket.get("name", ""))
	var is_new := raw_name.begins_with("新到 · ")
	var clean_name := raw_name.substr(5) if is_new else raw_name

	var price_str := String(_ticket.get("price", ""))
	var price_w := clampf(M.measure_text_px(price_str, 12) + 34.0, 82.0, 136.0)
	var price_r := Rect2(_ticket_close_rect.position.x - price_w - 6.0, y + 8.0, price_w, 22.0)
	M.draw_price_tag(self, price_r, price_str, affordable, true, true)
	M.draw_icon_keycap(self, _ticket_close_rect, "close", "", "normal", _kstate.is_pressed("close"), _kstate.is_hovered("close"))

	var title_x := x + 10.0
	if is_new:
		var nb_r := Rect2(title_x, y + 10.0, 30.0, 18.0)
		M._draw_round_box(self, nb_r, M.COL_ON, M.COL_ON_SIDE, 1, 4)
		M.draw_text(self, f, Vector2(nb_r.position.x, M.text_baseline_y(nb_r.position.y, nb_r.size.y, 12)), "新到", HORIZONTAL_ALIGNMENT_CENTER, nb_r.size.x, 12, M.COL_ON_INK)
		title_x = nb_r.end.x + 4.0
	var slot_badge := String(_ticket.get("slot_badge", ""))
	if not slot_badge.is_empty():
		var sb_r := Rect2(title_x, y + 10.0, 32.0, 18.0)
		M._draw_round_box(self, sb_r, Color("#EFE9DA"), Color("#C6BBA4"), 1, 4)
		M.draw_text(self, f, Vector2(sb_r.position.x, M.text_baseline_y(sb_r.position.y, sb_r.size.y, 12)), slot_badge, HORIZONTAL_ALIGNMENT_CENTER, sb_r.size.x, 12, M.COL_SCREEN_DIM)
		title_x = sb_r.end.x + 4.0
	var title_max_w := maxf(32.0, price_r.position.x - title_x - 6.0)
	M.draw_text(self, f, Vector2(title_x, M.text_baseline_y(y + 8.0, 22.0, 12)), M.fit_text_px(clean_name, title_max_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_INK_DEEP)

	# Layer 2: Recessed Dot-Matrix LCD Display Well
	var well_bot_pad := 105.0 if not _ticket_dye_rects.is_empty() else 83.0
	var well := Rect2(x + 8.0, y + 35.0, r.size.x - 16.0, r.size.y - well_bot_pad)
	M.draw_lcd_screen(self, well, false, true)
	if _ticket.has("views"):
		var views_arr: Array = _ticket.get("views", []) as Array
		var col_w := floorf((well.size.x - 4.0) / 3.0)
		for i in range(mini(3, views_arr.size())):
			var cell_x := well.position.x + 2.0 + float(i) * col_w
			if i > 0:
				M.draw_hairline(self, cell_x, well.position.y + 8.0, well.size.y - 16.0, true, M.COL_RULE)
			var tex := views_arr[i] as Texture2D
			if tex != null:
				# Strict 2x integer magnification for 48x46 character views -> 96x92 crisp pixels!
				var dims := tex.get_size() * 2.0
				var img_y := roundf(well.position.y + (well.size.y - 16.0 - dims.y) * 0.5)
				var img_x := roundf(cell_x + (col_w - dims.x) * 0.5)
				draw_texture_rect(tex, Rect2(Vector2(img_x, img_y), dims), false)
			if i < POSE_TAGS.size():
				M.draw_text(self, f, Vector2(cell_x, well.end.y - 4.0), POSE_TAGS[i], HORIZONTAL_ALIGNMENT_CENTER, col_w, 12, M.COL_SCREEN_DIM)
	else:
		var fp: Vector2i = _ticket.get("footprint", Vector2i(1, 1)) as Vector2i
		var grid_area := Rect2(well.position.x + 8.0, well.position.y + 6.0, 68.0, well.size.y - 12.0)
		M._draw_round_box(self, grid_area, Color("#F3EFE2"), M.COL_RULE, 1, 5)
		var step := minf(11.0, floorf(minf(grid_area.size.x - 10.0, grid_area.size.y - 10.0) / float(maxi(1, maxi(fp.x, fp.y)))))
		var gw := float(fp.x) * step
		var gh := float(fp.y) * step
		var top := Vector2(roundf(grid_area.position.x + (grid_area.size.x - gw) * 0.5), roundf(grid_area.position.y + (grid_area.size.y - gh) * 0.5))
		for col_i in range(fp.x):
			for row_i in range(fp.y):
				var tr := Rect2(top + Vector2(float(col_i) * step, float(row_i) * step), Vector2(step - 1.0, step - 1.0))
				draw_rect(tr, Color("#569B78"), true)
				draw_rect(Rect2(tr.position.x, tr.position.y, tr.size.x, 1.0), Color("#8BD4A8"), true)
		var info_x := grid_area.end.x + 12.0
		var info_w := maxf(40.0, well.end.x - info_x - 8.0)
		var dim_s := String(_ticket.get("dimensions", ""))
		if status == "已售罄":
			M.draw_text(self, f, Vector2(info_x, well.position.y + 22.0), M.fit_text_px(dim_s, info_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_INK_DEEP)
			M.draw_text(self, f, Vector2(info_x, well.position.y + 40.0), M.fit_text_px("已售罄 · 明日补货", info_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_DANGER)
		else:
			M.draw_text(self, f, Vector2(info_x, M.text_baseline_y(well.position.y, well.size.y, 12)), M.fit_text_px(dim_s, info_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_INK_DEEP)

	# Optional Dye Swatch Beans for Wearable Mannequins
	if not _ticket_dye_rects.is_empty():
		var sel_dye := int(_ticket.get("selected_dye", 0))
		var owned_dyes: Array = _ticket.get("owned_dyes", []) as Array
		for si in range(_ticket_dye_rects.size()):
			var sd := _ticket_dye_rects[si]
			var dv := clampi(int(sd["dye"]), 0, Maker.DYES.size() - 1)
			var sr := sd["rect"] as Rect2
			var dcol := Color("#D8CEBE")
			if dv > 0 and dv < Maker.RAMPS.size() and not (Maker.RAMPS[dv] as Array).is_empty():
				var hex_i := int((Maker.RAMPS[dv] as Array)[2])
				dcol = Color.hex((hex_i << 8) | 255)
			var is_sel := (dv == sel_dye)
			var is_hov := _kstate.is_hovered("tdye_%d" % si)
			var rim := M.COL_HOT if is_sel else (M.COL_INK_DEEP if is_hov else M.COL_LINE)
			M._draw_round_box(self, sr, dcol, rim, 2 if is_sel else 1, 5)
			if owned_dyes.has(dv):
				draw_rect(Rect2(sr.end.x - 5.0, sr.position.y + 2.0, 3.0, 3.0), Color("#3E9A64"), true)

	# Footer: High-Contrast Balance Pill + Optional Store-Only Keycap + Tactile Coral Buy Keycap
	var button := _row_rects[0]
	var left_btn := _ticket_fit_rect if _ticket_fit_rect.has_area() else (_row_rects[1] if _row_rects.size() >= 2 else button)
	if _ticket_fit_rect.has_area():
		M.draw_icon_keycap(self, _ticket_fit_rect, "", "混搭", "normal", _kstate.is_pressed("fit_jump"), _kstate.is_hovered("fit_jump"))
	var bal_raw := String(_ticket.get("balance", "")).strip_edges()
	var bal_norm := bal_raw
	for pref in ["买后余 ", "当前余额 ", "持有 ", "余额 "]:
		if bal_norm.begins_with(pref):
			bal_norm = "余 " + bal_norm.substr(pref.length()).strip_edges()
			break
	var bal_text := "已售罄" if status == "已售罄" else ("已收入衣柜" if status == "已拥有" else bal_norm)
	var bal_w := maxf(40.0, left_btn.position.x - (x + 10.0) - 6.0)
	var bal_r := Rect2(x + 10.0, button.position.y + 2.0, bal_w, button.size.y - 4.0)
	var show_bal_ic := M.measure_text_px(bal_text, 12) + 26.0 <= bal_r.size.x
	if enabled:
		M.draw_badge_pill(self, bal_r, "coin" if show_bal_ic else "", bal_text, Color("#EDF6EE"), Color("#A9D2B2"), M.COL_ACCENT_TEXT, false)
	else:
		M.draw_badge_pill(self, bal_r, "alert" if show_bal_ic else "", bal_text, Color("#FCECE8"), Color("#DDA092"), M.COL_DANGER, false)
	if _row_rects.size() >= 2:
		var sec_r := _row_rects[1]
		var sec_prs := enabled and _kstate.is_pressed("row_1")
		var sec_hov := enabled and (_kstate.is_hovered("row_1") or _hover_row == 1)
		var sec_lbl := "入柜" if sec_r.size.x < 62.0 else "收入衣柜"
		M.draw_icon_keycap(self, sec_r, "", sec_lbl, "normal" if enabled else "locked", sec_prs, sec_hov)
	var cta_pressed := enabled and _kstate.is_pressed("row_0")
	var cta_hovered := enabled and (_kstate.is_hovered("row_0") or _hover_row == 0)
	var prim_lbl := ("穿上买下" if _row_rects.size() >= 2 else "买下") if enabled else status
	M.draw_icon_keycap(self, button, ("shirt" if _row_rects.size() >= 2 else "bag") if enabled else "", prim_lbl, "coral" if enabled else "locked", cta_pressed, cta_hovered)
	draw_set_transform(Vector2.ZERO, 0.0)


func _layout_ring(vs: Vector2, widths: Array[float], height: float) -> bool:
	var n := widths.size()
	var radius := Vector2(80, 56) if n <= 4 else Vector2(106, 76)
	var safe := Rect2(Vector2.ZERO, vs).grow(-6.0)
	var rects: Array[Rect2] = []
	var bounds := Rect2(_anchor_pos, Vector2.ZERO)
	for i in range(n):
		var start := PI if n == 2 else -PI * 0.5
		var offset := Vector2.from_angle(start + TAU * float(i) / float(n)) * radius
		var extent := Vector2(widths[i], height)
		var rect := Rect2((_anchor_pos + offset - extent * 0.5).round(), extent)
		if not safe.encloses(rect) or rect.grow(DRAG_DEAD_ZONE).has_point(_anchor_pos):
			return false
		for other in rects:
			if rect.grow(6.0).intersects(other):
				return false
		rects.append(rect)
		bounds = bounds.merge(rect)
	_row_rects = rects
	_panel_rect = bounds.grow(2.0)
	_flip_below = false
	return true


func _layout_bouncy_pills(vs: Vector2) -> void:
	_row_rects.clear()
	var n := _actions.size()
	var is_tiny := (_ui_tier == M.TIER_TINY)
	var pill_h := 26.0 if is_tiny else 28.0
	var gap_x := 6.0 if is_tiny else 7.0
	var gap_y := 6.0
	var pad_edge := 10.0
	var max_row_w := vs.x - pad_edge * 2.0

	var widths: Array[float] = []
	for act in _actions:
		var lbl := String(act.get("label", "前往"))
		var tw := M.measure_text_px(lbl, 12)
		var cap := 180.0 if is_tiny else 224.0
		var pad_extra := 36.0 if bool(act.get("capsule", false)) else 32.0
		var pw := roundf(clampf(tw + pad_extra, 64.0 if is_tiny else 70.0, cap))
		widths.append(pw)

	# Near edges or for long labels, use the clamped rows and require a direct hit.
	_radial_layout = _drag_select and _layout_ring(vs, widths, pill_h)
	if _radial_layout:
		return

	var rows: Array[Array] = []
	var cur_row: Array[int] = []
	var cur_w := 0.0
	var max_per_row := 3 if (is_tiny or n == 5) else 4
	for i in range(n):
		var add_w := widths[i] + (gap_x if not cur_row.is_empty() else 0.0)
		if not cur_row.is_empty() and (cur_row.size() >= max_per_row or cur_w + add_w > max_row_w):
			rows.append(cur_row)
			cur_row = [i]
			cur_w = widths[i]
		else:
			cur_row.append(i)
			cur_w += add_w
	if not cur_row.is_empty():
		rows.append(cur_row)

	var total_h := float(rows.size()) * pill_h + float(maxi(0, rows.size() - 1)) * gap_y
	var arch_px := 5.0 if (rows.size() == 1 and n >= 2 and n <= 4) else 0.0
	var clearance := 16.0 if is_tiny else 18.0
	var top_safe := 42.0 if is_tiny else 50.0
	_flip_below = (_anchor_pos.y - clearance - total_h - arch_px < top_safe)

	var base_y := 0.0
	if _flip_below:
		base_y = clampf(_anchor_pos.y + clearance, pad_edge, maxf(pad_edge, vs.y - total_h - arch_px - pad_edge))
	else:
		base_y = clampf(_anchor_pos.y - clearance - total_h, pad_edge + arch_px, maxf(pad_edge, vs.y - total_h - pad_edge))

	_row_rects.resize(n)
	var bounds := Rect2()
	var has_b := false
	for r_idx in range(rows.size()):
		var r_ids: Array = rows[r_idx]
		var rw := 0.0
		for k in range(r_ids.size()):
			rw += widths[int(r_ids[k])]
			if k > 0:
				rw += gap_x
		var start_x := roundf(clampf(_anchor_pos.x - rw * 0.5, pad_edge, maxf(pad_edge, vs.x - rw - pad_edge)))
		var ry := roundf(base_y + float(r_idx) * (pill_h + gap_y))
		var x_cur := start_x
		var r_cnt := r_ids.size()
		for k in range(r_cnt):
			var idx := int(r_ids[k])
			var arch_off := 0.0
			if arch_px > 0.0 and r_cnt >= 3:
				var norm := absf((float(k) - float(r_cnt - 1) * 0.5) / maxf(1.0, float(r_cnt - 1) * 0.5))
				var lift := roundf((1.0 - norm * norm) * arch_px)
				arch_off = lift if _flip_below else -lift
			var rect := Rect2(x_cur, ry + arch_off, widths[idx], pill_h)
			_row_rects[idx] = rect
			if not has_b:
				bounds = rect
				has_b = true
			else:
				bounds = bounds.merge(rect)
			x_cur += widths[idx] + gap_x
	_panel_rect = bounds.grow(2.0) if has_b else Rect2()


func close_menu(play_sfx: bool = false) -> void:
	if _hold_started_ms >= 0:
		_hold_started_ms = -1
		_actions = []
		set_process(false)
		queue_redraw()
	if not is_open:
		modulate.a = 1.0
		return
	if play_sfx:
		ValleyPocketUiTheme.play_sfx("close", self)
	is_open = false
	_drag_select = false
	_radial_layout = false
	_project_anchor = Callable()
	_pop_animating = false
	modulate.a = 1.0
	set_process(false)
	_kstate.reset(self)
	if not _ticket.is_empty():
		_apply_cursor_shape(DisplayServer.CURSOR_ARROW)
	_ticket = {}
	_ticket_close_rect = Rect2()
	_ticket_fit_rect = Rect2()
	_ticket_dye_rects.clear()
	_actions.clear()
	_row_rects.clear()
	_hover_row = -1
	_panel_rect = Rect2()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	menu_closed.emit()
	queue_redraw()


func _update_hold(now_ms: int, pressed: bool) -> void:
	if _hold_started_ms < 0:
		return
	# A rod tap on land may arrive only on release, after the charge recognizer finishes.
	if not pressed:
		_finish_tap(_hold_pointer)
	elif now_ms - _hold_started_ms >= HOLD_MS:
		open_at(_hold_origin, _actions, {}, Callable(), true)
		_update_drag_hover(_hold_pointer)
	else:
		queue_redraw()


func _process(delta: float) -> void:
	if _hold_started_ms >= 0:
		_update_hold(Time.get_ticks_msec(), Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT))
		return
	if _project_anchor.is_valid():
		_follow_world_click()
	if not is_open or not _pop_animating:
		return
	_pop_elapsed += delta
	var reduced := IsleMotionScript.is_reduced_motion()
	var is_ticket := not _ticket.is_empty()
	var total_dur := POP_ITEM_DUR_S if (is_ticket or reduced) else (POP_ITEM_DUR_S + float(maxi(0, _actions.size() - 1)) * POP_STAGGER_S + 0.04)
	if _pop_elapsed >= total_dur:
		_pop_animating = false
		set_process(_project_anchor.is_valid())
	if is_ticket or reduced:
		if not _pop_animating:
			modulate.a = 1.0
		else:
			var tk := IsleMotionScript.ease_out_ui(clampf(_pop_elapsed / POP_ITEM_DUR_S, 0.0, 1.0))
			modulate.a = clampf(lerpf(0.25 if is_ticket else 0.0, 1.0, tk), 0.0, 1.0)
	queue_redraw()


func _collect_hit_rects() -> Dictionary:
	var hits: Dictionary = {}
	if not _ticket.is_empty():
		if _ticket_close_rect.has_area():
			hits["close"] = _ticket_close_rect
		if _ticket_fit_rect.has_area():
			hits["fit_jump"] = _ticket_fit_rect
		for di in range(_ticket_dye_rects.size()):
			hits["tdye_%d" % di] = _ticket_dye_rects[di]["rect"] as Rect2
		if _ticket_enabled():
			for ri in range(_row_rects.size()):
				hits["row_%d" % ri] = _row_rects[ri]
		return hits
	for i in range(_row_rects.size()):
		if i < _actions.size() and not bool(_actions[i].get("disabled", false)):
			hits["row_%d" % i] = _row_rects[i]
	return hits


func _consume_event() -> void:
	var vp := get_viewport()
	if vp != null:
		vp.set_input_as_handled()


func _hover_row_at(point: Vector2) -> int:
	for i in range(_row_rects.size()):
		if _row_rects[i].has_point(point):
			if not _ticket.is_empty():
				return i if _ticket_enabled() else -1
			return -1 if bool(_actions[i].get("disabled", false)) else i
	return -1


func _try_quick_action(first: Dictionary) -> void:
	var kind := String(first.get("kind", ""))
	if first.get("confirm_menu", false) or kind in ["trade_otter", "return_from_harbor", "cabin_buy"]:
		close_menu(true)
		return
	close_menu()
	if first.get("no_double_click", false) or kind in ["fell_tree", "open_home_venue", "commerce_buy_item", "commerce_price_item", "commerce_unlist_item", "commerce_config_stall"]:
		ValleyPocketUiTheme.play_sfx("deny", self)
		var msg := String(first.get("double_click_blocked_toast", ""))
		if not msg.is_empty():
			_dispatch_chosen_action({"kind": "double_click_blocked", "disabled": true, "disabled_toast": msg})
	elif first.get("disabled", false):
		ValleyPocketUiTheme.play_sfx("deny", self)
		if String(first.get("pill_group", "")).is_empty():
			_dispatch_chosen_action(first)
		elif not String(first.get("disabled_toast", "")).is_empty():
			action_selected.emit({"kind": "disabled_toast", "disabled": true, "disabled_toast": first.disabled_toast})
	else:
		ValleyPocketUiTheme.play_sfx("confirm", self)
		_dispatch_chosen_action(first)


func _drag_row_at(point: Vector2) -> int:
	var offset := point - _anchor_pos
	if offset.length() < DRAG_DEAD_ZONE or not Rect2(Vector2.ZERO, size).has_point(point):
		return -1
	var direction := offset.normalized()
	var best := -1
	var score := 0.6
	for i in range(_row_rects.size()):
		var rect := _row_rects[i]
		if rect.has_point(point):
			return -1 if _actions[i].get("disabled", false) else i
		if _radial_layout:
			var alignment := direction.dot((rect.get_center() - _anchor_pos).normalized())
			if alignment > score:
				score = alignment
				best = i
	if best < 0 or _actions[best].get("disabled", false):
		return -1
	# Confirmation and destructive actions require releasing on the actual button.
	var act := _actions[best]
	if act.get("confirm_menu", false) or act.get("no_double_click", false) or act.get("kind") in ["fell_tree", "break_rock", "trade_otter", "return_from_harbor"]:
		return -1
	return best


func _update_drag_hover(point: Vector2) -> void:
	var target := _drag_row_at(point)
	if target != _hover_row:
		_hover_row = target
		_kstate.set_hover("row_%d" % target if target >= 0 else "", self)
		queue_redraw()


func _input(event: InputEvent) -> void:
	if _hold_started_ms >= 0:
		if event is InputEventMouseMotion:
			_hold_pointer = event.position
		elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
			_consume_event()
			_finish_tap(event.position)
		elif event is InputEventMouseButton and event.pressed:
			close_menu()
		elif event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
			close_menu()
			_consume_event()
		return
	if not is_open:
		return
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		var kc := (event as InputEventKey).keycode
		if kc == KEY_ESCAPE:
			close_menu(true)
			_consume_event()
			return
		if (kc == KEY_ENTER or kc == KEY_KP_ENTER) and not _ticket.is_empty():
			if not _ticket_enabled():
				ValleyPocketUiTheme.play_sfx("deny", self)
			elif not _actions.is_empty():
				var chosen_k := _actions[0]
				close_menu(false)
				_dispatch_chosen_action(chosen_k)
			_consume_event()
			return
	if _drag_select and event is InputEventMouse:
		_consume_event()
		if event is InputEventMouseMotion:
			_update_drag_hover(event.position)
		elif event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
			var target := _drag_row_at(event.position)
			var chosen := _actions[target] if target >= 0 else {}
			close_menu(target < 0)
			if not chosen.is_empty():
				ValleyPocketUiTheme.play_sfx("confirm", self)
				_dispatch_chosen_action(chosen)
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			close_menu(true)
		return
	_kstate.update(self, event, _collect_hit_rects())
	if event is InputEventMouseMotion:
		var nh := _hover_row_at((event as InputEventMouseMotion).position)
		if nh != _hover_row:
			_hover_row = nh
			if nh >= 0:
				ValleyPocketUiTheme.play_sfx("hover", self)
			queue_redraw()
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT]:
			_consume_event()
			return
		var mp := mb.position
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if not _ticket.is_empty():
				for di in range(_ticket_dye_rects.size()):
					if (_ticket_dye_rects[di]["rect"] as Rect2).has_point(mp):
						var picked_dye := int(_ticket_dye_rects[di]["dye"])
						var cb: Variant = _ticket.get("on_dye_select", Callable())
						if cb is Callable and (cb as Callable).is_valid():
							(cb as Callable).call(picked_dye)
						ValleyPocketUiTheme.play_sfx("press", self)
						_consume_event()
						return
			if not _ticket.is_empty() and _ticket_fit_rect.has_area() and _ticket_fit_rect.has_point(mp):
				var fit_cb: Variant = _ticket.get("on_open_fitting", Callable())
				var cur_d := int(_ticket.get("selected_dye", 0))
				close_menu(false)
				if fit_cb is Callable and (fit_cb as Callable).is_valid():
					(fit_cb as Callable).call(cur_d)
				_consume_event()
				return
			if not _ticket.is_empty() and _ticket_close_rect.has_area() and _ticket_close_rect.has_point(mp):
				close_menu(true)
				_consume_event()
				return
			for i in range(_row_rects.size()):
				if _row_rects[i].has_point(mp):
					if not _ticket.is_empty() and not _ticket_enabled():
						ValleyPocketUiTheme.play_sfx("deny", self)
						_consume_event()
						return
					if _ticket.is_empty() and i < _actions.size() and bool(_actions[i].get("disabled", false)):
						ValleyPocketUiTheme.play_sfx("deny", self)
						_consume_event()
						return
					var chosen_raw := _actions[i]
					if _ticket.is_empty():
						ValleyPocketUiTheme.play_sfx("confirm", self)
					close_menu(false)
					_dispatch_chosen_action(chosen_raw)
					_consume_event()
					return
			if not _ticket.is_empty():
				_consume_event()
				if not _panel_rect.has_point(mp):
					close_menu(false)
					ticket_outside_clicked.emit(_ui_to_screen(mp))
				return
			# Fast double-click near anchor directly executes first non-confirmation world interaction (e.g. Tree -> 取木)!
			if _ticket.is_empty() and not _actions.is_empty():
				var elapsed_ms := Time.get_ticks_msec() - _open_msec
				var max_dbl_ms := 650 if mb.double_click else DOUBLE_CLICK_MS
				if elapsed_ms >= 0 and elapsed_ms <= max_dbl_ms and mp.distance_to(_anchor_pos) <= DOUBLE_CLICK_RADIUS_UI:
					_consume_event()
					_try_quick_action(_actions[0])
					return
		close_menu(true)
		if mb.button_index == MOUSE_BUTTON_LEFT or mb.button_index == MOUSE_BUTTON_RIGHT:
			_consume_event()


func _draw() -> void:
	if _hold_started_ms >= 0:
		var progress := clampf(float(Time.get_ticks_msec() - _hold_started_ms) / HOLD_MS, 0.0, 1.0)
		if progress > 0.25:
			draw_arc(_hold_origin, 9, 0, TAU, 32, M.COL_FLOAT_SHADOW, 4)
			draw_arc(_hold_origin, 9, -PI * 0.5, TAU * (progress - 0.25), 32, M.COL_HOT, 2)
		return
	var f := M.get_body_font()
	if f == null:
		return
	# 1. Unobtrusive floating hover tag above cursor when hovering an interactable world object
	if not is_open and not _hover_text.is_empty():
		var tw := _hover_text_w if _hover_text_w > 0.0 else M.measure_text_px(_hover_text, 12)
		var has_ic := not _hover_icon.is_empty()
		var pad_extra := 30.0 if has_ic else 16.0
		var vs := size
		var max_pw := maxf(80.0, vs.x - 16.0)
		var pw := roundf(minf(max_pw, tw + pad_extra))
		var ph := 22.0
		var hx := roundf(clampf(_hover_pos.x - pw * 0.5, 8.0, maxf(8.0, vs.x - pw - 8.0)))
		# Near the top edge place the hint below the cursor, clear of the HUD keys.
		var toolbar_bottom := M.SP_16 + M.H_KEY_LG + M.SP_4
		var hy := _hover_pos.y - ph - M.SP_8
		if hy < toolbar_bottom:
			hy = maxf(toolbar_bottom, _hover_pos.y + M.SP_12)
		hy = roundf(clampf(hy, M.SP_8, maxf(M.SP_8, vs.y - ph - M.SP_8)))
		var hr := Rect2(hx, hy, pw, ph)
		M._draw_round_box(self, Rect2(hx + 1.0, hy + 2.0, pw, ph), M.COL_FLOAT_SHADOW, Color(0, 0, 0, 0), 0, 5)
		M.draw_lcd_screen(self, hr, false, false)
		var tx := hx + 8.0
		if has_ic:
			var ic := M.get_duotone_icon(_hover_icon, 12, false)
			if ic != null:
				draw_texture_rect(ic, Rect2(hx + 6.0, hy + 5.0, 12.0, 12.0), false)
			tx = hx + 22.0
		var disp_hover := M.fit_text_px(_hover_text, maxf(24.0, pw - pad_extra + 2.0), 12)
		M.draw_text(self, f, Vector2(tx, M.text_baseline_y(hy, ph, 12)), disp_hover, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_INK_DEEP)
		return

	if not is_open or _actions.is_empty():
		return

	if not _ticket.is_empty():
		_draw_ticket(f)
		return

	# 2. Crisp warm click-origin beacon dot right at the clicked object
	var reduced := IsleMotionScript.is_reduced_motion()
	var a := _anchor_pos
	if _drag_select:
		if _hover_row >= 0:
			draw_line(a, _row_rects[_hover_row].get_center(), M.COL_HOT, 2)
		draw_arc(a, DRAG_DEAD_ZONE, 0, TAU, 32, M.COL_SCREEN, 1)
	var dot_u := 1.0 if reduced else clampf(_pop_elapsed / 0.12, 0.0, 1.0)
	var dot_r := 4.0 if reduced else roundf(4.0 * IsleMotionScript.ease_out_gentle_back(dot_u))
	if dot_r >= 2.0:
		draw_rect(Rect2(a.x - dot_r + 1.0, a.y - dot_r + 1.0, dot_r * 2.0, dot_r * 2.0), M.COL_FLOAT_SHADOW, true)
		M._draw_chamfer_rect(self, a.x - dot_r, a.y - dot_r, dot_r * 2.0, dot_r * 2.0, 1.0, M.COL_HOT)
		draw_rect(Rect2(a.x - dot_r + 2.0, a.y - dot_r + 2.0, maxf(2.0, dot_r * 2.0 - 4.0), maxf(2.0, dot_r * 2.0 - 4.0)), M.COL_SCREEN, true)

	# 3. Staggered Pixel-Locked Spring-Bouncing Rounded Millennium Icon Pills (ZERO width squish!)
	for i in range(_actions.size()):
		var act := _actions[i]
		var target_r := _row_rects[i]
		var raw_u := 1.0 if reduced else clampf((_pop_elapsed - float(i) * POP_STAGGER_S) / POP_ITEM_DUR_S, 0.0, 1.0)
		if raw_u <= 0.001:
			continue
		var is_settled := reduced or (raw_u >= 1.0)
		var b_val := 1.0 if is_settled else IsleMotionScript.ease_out_gentle_back(raw_u)
		var is_dis := bool(act.get("disabled", false))
		var rk := "row_%d" % i
		var is_hov := (not is_dis) and (_kstate.is_hovered(rk) or i == _hover_row)
		var is_prs := (not is_dis) and _kstate.is_pressed(rk)
		var hov_lift := 0.0 if reduced else ((-2.0 if not _flip_below else 2.0) if (is_hov and not is_prs and is_settled) else 0.0)

		var tgt_c := target_r.get_center() + Vector2(0.0, hov_lift)
		var cur_c := tgt_c if is_settled else _anchor_pos.lerp(tgt_c, clampf(b_val, 0.0, 1.05))
		var r := Rect2(roundf(cur_c.x - target_r.size.x * 0.5), roundf(cur_c.y - target_r.size.y * 0.5), target_r.size.x, target_r.size.y)

		var is_capsule := bool(act.get("capsule", false))
		var pref_tone := String(act.get("tone", ""))
		var ic_name := String(act.get("icon", "pin"))
		var ic := M.get_duotone_icon(ic_name, 12, is_dis)
		if is_capsule:
			var rad := int(roundf(r.size.y * 0.48))
			var fill_c := Color("#FAF5E8")
			var border_c := Color("#C6B89E")
			var lip_c := Color("#DDD2BE")
			var well_c := Color("#EFE8D6")
			var ink_c := M.COL_INK_DEEP
			if is_dis:
				fill_c = Color("#EFECE3")
				border_c = Color("#CFC7B6")
				lip_c = Color("#DCD5C6")
				well_c = Color("#E5E0D4")
				ink_c = M.COL_SCREEN_DIM
			elif is_hov:
				if pref_tone == "coral" or (pref_tone.is_empty() and i == 0):
					fill_c = M.COL_HOT
					border_c = M.COL_HOT_SIDE
					lip_c = M.COL_HOT_SIDE
					well_c = Color("#F5A58E")
					ink_c = M.COL_HOT_INK
				else:
					fill_c = Color("#E5F4EC")
					border_c = Color("#6FB58A")
					lip_c = Color("#B8DEC7")
					well_c = Color("#CFEBD9")
					ink_c = M.COL_ACCENT_TEXT
			elif pref_tone == "coral":
				fill_c = Color("#FFF4EC")
				border_c = Color("#E09E82")
				lip_c = Color("#EAC4B2")
				well_c = Color("#FCE5D8")
				ink_c = M.COL_INK_DEEP
			elif pref_tone == "mint":
				fill_c = Color("#EEF7F1")
				border_c = Color("#96C6A8")
				lip_c = Color("#C9E2D2")
				well_c = Color("#DCF0E3")
				ink_c = M.COL_INK_DEEP
			var press_dy := 1.0 if is_prs else 0.0
			var pr_cap := Rect2(r.position.x, r.position.y + press_dy, r.size.x, r.size.y)
			M._draw_round_box(self, Rect2(r.position.x + 1.0, r.position.y + 3.0, r.size.x, r.size.y), M.COL_FLOAT_SHADOW, Color(0, 0, 0, 0), 0, rad)
			if not is_prs:
				M._draw_round_box(self, Rect2(pr_cap.position.x, pr_cap.position.y + 2.0, pr_cap.size.x, pr_cap.size.y), lip_c, Color(0, 0, 0, 0), 0, rad)
			M._draw_round_box(self, pr_cap, fill_c, border_c, 1, rad)
			var well_sz := 18.0
			var well_r := Rect2(pr_cap.position.x + 5.0, roundf(pr_cap.position.y + (pr_cap.size.y - well_sz) * 0.5), well_sz, well_sz)
			M._draw_round_box(self, well_r, well_c, Color(0, 0, 0, 0), 0, 9)
			if ic != null:
				draw_texture_rect(ic, Rect2(well_r.position.x + 3.0, well_r.position.y + 3.0, 12.0, 12.0), false)
			var lbl_cap := M.fit_text_px(String(act.get("label", "前往")), pr_cap.size.x - 32.0, 12)
			M.draw_text(self, f, Vector2(well_r.end.x + 5.0, M.text_baseline_y(pr_cap.position.y, pr_cap.size.y, 12)), lbl_cap, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, ink_c)
		else:
			M._draw_round_box(self, Rect2(r.position.x + 1.0, r.position.y + 2.0, r.size.x, r.size.y), M.COL_FLOAT_SHADOW, Color(0, 0, 0, 0), 0, 6)
			var tone := "locked" if is_dis else ("coral" if (is_hov and (pref_tone == "coral" or (pref_tone.is_empty() and i == 0))) else ("mint" if is_hov else "normal"))
			var face := M.draw_keycap(self, r, tone, is_prs, is_hov)
			var ic_y := roundf(face.position.y + (face.size.y - 12.0) * 0.5)
			if ic != null:
				draw_texture_rect(ic, Rect2(face.position.x + 6.0, ic_y, 12.0, 12.0), false)
			var lbl := M.fit_text_px(String(act.get("label", "前往")), face.size.x - 24.0, 12)
			var ink := M.COL_SCREEN_DIM if is_dis else (M.COL_HOT_INK if (is_hov and (pref_tone == "coral" or (pref_tone.is_empty() and i == 0))) else (M.COL_ON_INK if is_hov else M.COL_INK_DEEP))
			M.draw_text(self, f, Vector2(face.position.x + 21.0, M.text_baseline_y(face.position.y, face.size.y, 12)), lbl, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, ink)
