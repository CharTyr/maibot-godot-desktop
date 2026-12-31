extends Control
class_name IsleTabletopModal
## MaiBot Millennium Handheld UGC Tabletop Play & Compact 4-Tab Card Creator Modal.
## - Independently lazy-mounted by IsleUiRoot (NEVER added to MODAL_DEFS -> keeps 34/34!).
## - Three seamless views: Lobby/Setup -> Live 3D Play Table -> 4-Tab Card Studio/Remix Editor.
## - Adapts cleanly from 540x360 compact screens to 1320x828 desktop displays with zero truncation
##   and zero overflow; Zpix >= 12px, IsleScrollbarDrag on long lists, zero Tween.EASE_IN,
##   zero pure black #000000, zero forbidden currency/engine jargon.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleScrollbarDragScript = preload("res://scripts/isle/ui/isle_scrollbar_drag.gd")
const Board3DScript = preload("res://scripts/isle/tabletop/isle_tabletop_board_3d.gd")
const Schema = preload("res://scripts/isle/tabletop/isle_tabletop_schema.gd")
const EngineScript = preload("res://scripts/isle/tabletop/isle_tabletop_engine.gd")
const Starter = preload("res://scripts/isle/tabletop/isle_tabletop_starter.gd")

signal open_table_requested(params: Dictionary)
signal join_table_requested(table_id: String, role: String)
signal start_match_requested(table_id: String)
signal action_submitted(table_id: String, action: Dictionary)
signal leave_table_requested(table_id: String)
signal invite_peer_requested(table_id: String, target_id: String, target_name: String)
signal takeover_requested(table_id: String, seat_id: String)
signal box_save_requested(save_mode: String, parent_box_id: String, draft_box: Dictionary)
signal box_copy_requested(src_box_id: String)
signal box_take_to_pocket_requested(box_id: String)
signal ensure_starter_requested()
signal closed()

const LICENSE_LABELS := {
	"play_only": "仅供游玩",
	"allow_copy": "允许复制",
	"allow_remix": "允许二创",
}

const TARGET_KIND_LABELS := {
	"none": "无目标",
	"stop": "落子位",
	"piece": "棋子",
	"player": "席位",
	"card": "卡牌",
}

const RULE_EVENT_LABELS := {
	"game_start": "开局时",
	"turn_start": "回合开始",
	"turn_end": "回合结束",
	"piece_move": "移动棋子",
	"piece_skill": "施放技能",
	"card_play": "打出卡牌",
	"card_draw": "摸牌时",
	"dice_roll": "掷骰时",
	"stop_enter": "进入格位",
	"stop_leave": "离开格位",
	"score_change": "得分变化",
	"var_change": "局势变化",
	"table_answer_submitted": "桌内作答",
	"world_weather_changed": "天气变化",
	"world_time_phase": "时段变化",
	"world_tide_changed": "潮汐变化",
	"world_wind_changed": "风力变化",
	"world_actor_emote": "旅人表情",
	"world_actor_action": "旅人动作",
}

const STUDIO_TABS: Array[Dictionary] = [
	{"id": "box", "label": "盒与玩法"},
	{"id": "board", "label": "棋盘地形"},
	{"id": "kit", "label": "棋子卡骰"},
	{"id": "rules", "label": "规则与试玩"},
]

const PLAY_DOCK_TABS_BASE: Array[Dictionary] = [
	{"id": "hand", "label": "手牌"},
	{"id": "dice", "label": "骰子"},
	{"id": "log", "label": "记录"},
]

const STUDIO_TERRAIN_TAGS: PackedStringArray = [
	"plain",
	"pier",
	"bridge",
	"beacon",
	"lighthouse",
	"high_tide_closed",
]

const TERRAIN_TAG_LABELS := {
	"plain": "平地",
	"pier": "码头",
	"bridge": "木桥",
	"beacon": "航标",
	"lighthouse": "灯塔",
	"high_tide_closed": "涨潮封路",
}

const SKILL_EFFECT_OPS: PackedStringArray = [
	"add_score",
	"add_piece_attr",
	"add_stop_tag",
	"remove_stop_tag",
	"draw_card",
	"set_dice_mod",
]

const CARD_EFFECT_OPS: PackedStringArray = [
	"add_score",
	"add_piece_attr",
	"add_stop_tag",
	"remove_stop_tag",
	"set_dice_mod",
	"draw_card",
	"discard_card",
]

const STUDIO_RULE_EVENTS: PackedStringArray = [
	"game_start",
	"turn_start",
	"piece_move",
	"piece_skill",
	"card_play",
	"dice_roll",
	"stop_enter",
	"table_answer_submitted",
	"world_weather_changed",
	"world_tide_changed",
	"world_time_phase",
	"world_actor_emote",
	"world_actor_action",
]

const STUDIO_RULE_COND_OPS: PackedStringArray = [
	"none",
	"stop_has_tag",
	"piece_attr_cmp",
	"score_cmp",
	"var_cmp",
	"dice_face_is",
	"world_weather_is",
	"world_tide_is",
	"hand_count_cmp",
]

const RULE_COND_LABELS := {
	"none": "无条件",
	"stop_has_tag": "格位含标",
	"piece_attr_cmp": "棋子体力",
	"score_cmp": "本席分数",
	"var_cmp": "局势计数",
	"dice_face_is": "掷出骰面",
	"world_weather_is": "海湾天气",
	"world_tide_is": "潮汐状态",
	"hand_count_cmp": "手牌数量",
}

const STUDIO_RULE_ACTION_OPS: PackedStringArray = [
	"add_score",
	"add_piece_attr",
	"draw_card",
	"add_stop_tag",
	"remove_stop_tag",
	"set_dice_mod",
	"add_var",
	"skip_next_turn",
	"emit_public_notice",
	"declare_winner",
]

const RULE_ACTION_LABELS := {
	"add_score": "加分",
	"add_piece_attr": "改体力",
	"draw_card": "摸牌",
	"add_stop_tag": "添地形标",
	"remove_stop_tag": "去地形标",
	"set_dice_mod": "改骰率",
	"add_var": "改局势",
	"skip_next_turn": "跳下回合",
	"emit_public_notice": "发提示",
	"declare_winner": "判胜",
	"discard_card": "弃对手牌",
}

const WEATHER_VALUES: PackedStringArray = ["clear", "rain", "breeze", "snow"]
const WEATHER_LABELS := {"clear": "晴", "rain": "雨", "breeze": "微风", "snow": "雪"}
const TIDE_VALUES: PackedStringArray = ["low", "mid", "high"]
const TIDE_LABELS := {"low": "退潮", "mid": "平潮", "high": "涨潮"}
const STUDIO_CMP_OPS: PackedStringArray = [">=", "==", "<=", ">", "<", "!="]
const DICE_FACE_COLORS: Array[Color] = [
	Color("#7FD198"), # Mint
	Color("#ECC45E"), # Gold / Amber
	Color("#F0936B"), # Coral
	Color("#7EC1DE"), # Sky Blue
	Color("#B89ED6"), # Lavender
	Color("#E69BA8"), # Rose
]
const STUDIO_CAPTION_W: float = 32.0
const STUDIO_RULE_ICON_W: float = 26.0

var ugc_registry: Variant = null
var tabletop_bridge: Variant = null
var catalog: ValleyCatalog = null
var db: Variant = null
var local_player_id: String = "local_player"
var local_display_name: String = "旅人"
var current_venue: String = "home_outdoor"
var on_harbor_mode: bool = false
var pocket_availability_provider: Callable = Callable()

var is_open: bool = false
var screen_mode: String = "lobby" # "lobby" | "play" | "studio"

# Lobby state
var _box_list: Array[Dictionary] = []
var _selected_box_id: String = ""
var _selected_box_assembled: Dictionary = {}
var _selected_box_meta: Dictionary = {}
var _selected_game_id: String = ""
var _selected_play_mode: String = "rules" # "rules" | "free" — strictly independent from game_id!
var _room_tables: Array[Dictionary] = []
var _invitable_peers: Array[Dictionary] = [] # [{id, name, kind}]

# Play state
var _active_table_id: String = ""
var _active_view: Dictionary = {}
var _is_remote_harbor_table: bool = false
var _play_dock_tab: String = "hand" # "hand" | "dice" | "log" | "free"
var _show_manual_sheet: bool = false
var _selected_piece_uid: String = ""
var _pending_action_kind: String = "" # "" | "move_piece" | "play_card" | "free_move_piece" | "free_toggle_tag"
var _pending_card_uid: String = ""
var _pending_card_target_kind: String = "none"
var _status_banner: String = ""
var _req_seq: int = 1

# Isolated non-destructive Studio Playtest state
var _is_playtest_session: bool = false
var _playtest_engine: EngineScript = null
var _playtest_box_clone: Dictionary = {}
var _playtest_mode: String = "rules"

# Studio state (operates strictly on deep clone _draft_box!)
var _studio_mode: String = "new" # "new" | "edit" | "remix"
var _studio_parent_box_id: String = ""
var _studio_tab: String = "box" # "box" | "board" | "kit" | "rules"
var _studio_kit_subtab: String = "dice" # "piece" | "card" | "dice"
var _studio_game_idx: int = 0
var _draft_box: Dictionary = {}
var _studio_error: String = ""
var _studio_selected_stop_idx: int = 0
var _studio_selected_terrain_tag: String = "beacon"
var _studio_selected_sketch_idx: int = 0
var _studio_selected_piece_idx: int = 0
var _studio_selected_card_idx: int = 0
var _studio_editing_rule_idx: int = -1
var _rule_draft_event: String = "stop_enter"
var _rule_draft_cond_op: String = "stop_has_tag"
var _rule_draft_cond_cmp: String = ">="
var _rule_draft_cond_param: String = "beacon"
var _rule_draft_cond_val: int = 1
var _rule_draft_act_op: String = "add_score"
var _rule_draft_act_param: String = "beacon"
var _rule_draft_act_val: int = 2

# Embedded Controls
var board_stage: Board3DScript = null
var _answer_input: LineEdit = null
var _studio_title_input: LineEdit = null
var _studio_summary_input: LineEdit = null
var _studio_game_name_input: LineEdit = null
var _studio_manual_input: LineEdit = null

# Scroll controllers (IsleScrollbarDrag!)
var _lobby_list_scroll: float = 0.0
var _lobby_list_max: float = 0.0
var _lobby_list_sb: IsleScrollbarDragScript = IsleScrollbarDragScript.new()

var _dock_scroll: float = 0.0
var _dock_max: float = 0.0
var _dock_sb: IsleScrollbarDragScript = IsleScrollbarDragScript.new()

var _studio_scroll: float = 0.0
var _studio_max: float = 0.0
var _studio_sb: IsleScrollbarDragScript = IsleScrollbarDragScript.new()

var _manual_scroll: float = 0.0
var _manual_max: float = 0.0
var _manual_sb: IsleScrollbarDragScript = IsleScrollbarDragScript.new()

# Cached layout geometry & hitboxes
var _panel_rect: Rect2 = Rect2()
var _lobby_list_rect: Rect2 = Rect2()
var _lobby_detail_rect: Rect2 = Rect2()
var _board_rect: Rect2 = Rect2()
var _dock_rect: Rect2 = Rect2()
var _dock_content_rect: Rect2 = Rect2()
var _studio_body_rect: Rect2 = Rect2()
var _manual_rect: Rect2 = Rect2()
var _hit_rects: Dictionary = {} # key -> Rect2
var _hit_payloads: Dictionary = {} # key -> Dictionary
var _kstate: M.KeycapState = M.KeycapState.new()
var _is_compact: bool = false
var _tier: int = M.TIER_DESKTOP


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	theme = ValleyPocketUiTheme.get_root_theme()
	_build_child_controls()
	resized.connect(_on_resized)


func _build_child_controls() -> void:
	if board_stage == null:
		board_stage = Board3DScript.new()
		board_stage.name = "TabletopBoard3DStage"
		board_stage.visible = false
		board_stage.stop_clicked.connect(_on_board_stop_clicked)
		board_stage.piece_clicked.connect(_on_board_piece_clicked)
		board_stage.view_preset_changed.connect(func(_i: int, _l: String) -> void: queue_redraw())
		add_child(board_stage)

	_answer_input = _make_line_edit("输入桌内作答…", 48)
	_answer_input.text_submitted.connect(func(_t: String) -> void: _submit_answer_from_input())

	_studio_title_input = _make_line_edit("桌游盒名称", 24)
	_studio_title_input.text_changed.connect(func(t: String) -> void:
		if not _draft_box.is_empty():
			_draft_box["title"] = t.strip_edges()
	)

	_studio_summary_input = _make_line_edit("一句话简介", 80)
	_studio_summary_input.text_changed.connect(func(t: String) -> void:
		if not _draft_box.is_empty():
			_draft_box["summary"] = t.strip_edges()
	)

	_studio_game_name_input = _make_line_edit("玩法名称", 24)
	_studio_game_name_input.text_changed.connect(func(t: String) -> void:
		var gd := _get_studio_active_game()
		if not gd.is_empty():
			gd["name"] = t.strip_edges()
	)

	_studio_manual_input = _make_line_edit("简要玩法说明", 200)
	_studio_manual_input.text_changed.connect(func(t: String) -> void:
		var gd := _get_studio_active_game()
		if not gd.is_empty():
			gd["manual"] = t.strip_edges()
	)


func _make_line_edit(ph: String, max_len: int) -> LineEdit:
	var le := LineEdit.new()
	le.placeholder_text = ph
	le.max_length = max_len
	le.visible = false
	le.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	le.add_theme_stylebox_override("normal", M.make_pixel_input_style(false, M.COL_SCREEN, 6, 2))
	le.add_theme_stylebox_override("focus", M.make_pixel_input_style(true, M.COL_SCREEN, 6, 2))
	M.apply_read_only_input_style(le, 6, 2)
	le.add_theme_color_override("font_color", M.COL_INK_DEEP)
	le.add_theme_color_override("font_placeholder_color", M.COL_SCREEN_DIM)
	le.add_theme_color_override("caret_color", M.COL_HOT)
	var f := M.get_body_font()
	if f != null:
		le.add_theme_font_override("font", f)
		le.add_theme_font_size_override("font_size", 12)
	add_child(le)
	return le


func setup(
	p_ugc_registry: Variant,
	p_bridge: Variant,
	p_catalog: ValleyCatalog = null,
	p_db: Variant = null,
	p_player_id: String = "local_player",
	p_display_name: String = "旅人"
) -> void:
	ugc_registry = p_ugc_registry
	tabletop_bridge = p_bridge
	if p_catalog != null:
		catalog = p_catalog
	if p_db != null:
		db = p_db
	if not p_player_id.strip_edges().is_empty():
		local_player_id = p_player_id.strip_edges()
	if not p_display_name.strip_edges().is_empty():
		local_display_name = p_display_name.strip_edges()
	if board_stage != null:
		board_stage.bind_assets(catalog, db)


func set_world_context(p_venue: String, p_on_harbor: bool, p_room_tables: Array = [], p_invitable_peers: Array = []) -> void:
	current_venue = p_venue
	on_harbor_mode = p_on_harbor
	_room_tables.clear()
	for tv in p_room_tables:
		if tv is Dictionary:
			_room_tables.append((tv as Dictionary).duplicate(true))
	_invitable_peers.clear()
	for pv in p_invitable_peers:
		if pv is Dictionary:
			_invitable_peers.append((pv as Dictionary).duplicate(true))
	if is_open:
		queue_redraw()


func adapt_to_viewport(vis_sz: Vector2) -> void:
	if vis_sz.x < 10.0 or vis_sz.y < 10.0:
		return
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	position = Vector2.ZERO
	size = vis_sz
	_compute_layout()
	queue_redraw()


func _on_resized() -> void:
	if is_open:
		_compute_layout()
		queue_redraw()


func open_lobby(focus_box_id: String = "") -> void:
	is_open = true
	visible = true
	screen_mode = "lobby"
	_is_playtest_session = false
	_show_manual_sheet = false
	_status_banner = ""
	_reload_box_library(focus_box_id)
	if tabletop_bridge != null and tabletop_bridge.has_method("set_ui_open"):
		tabletop_bridge.call("set_ui_open", true)
	_compute_layout()
	IsleMotionScript.animate_modal_open(self)
	queue_redraw()


func open_play_table(table_id: String, view: Dictionary, assembled_box: Dictionary = {}, remote_harbor: bool = false) -> void:
	is_open = true
	visible = true
	screen_mode = "play"
	_is_playtest_session = false
	_is_remote_harbor_table = remote_harbor
	_active_table_id = table_id
	_show_manual_sheet = false
	_selected_piece_uid = ""
	_pending_action_kind = ""
	_pending_card_uid = ""
	_pending_card_target_kind = "none"
	_status_banner = ""
	_dock_scroll = 0.0
	if tabletop_bridge != null and tabletop_bridge.has_method("set_ui_open"):
		tabletop_bridge.call("set_ui_open", true)
	_selected_box_assembled = assembled_box.duplicate(true)
	if not remote_harbor and assembled_box.is_empty() and not String(view.get("box_id", "")).is_empty() and ugc_registry != null and ugc_registry.has_method("get_tabletop_box_bundle_set"):
		var loaded: Dictionary = ugc_registry.call("get_tabletop_box_bundle_set", String(view["box_id"])) as Dictionary
		if bool(loaded.get("ok", false)):
			_selected_box_assembled = (loaded["assembled_box"] as Dictionary).duplicate(true)
	if board_stage != null and not _selected_box_assembled.is_empty():
		board_stage.bind_assets(catalog, db)
		board_stage.set_box_manifest(_selected_box_assembled, catalog, db)
	update_live_view(view)
	_compute_layout()
	IsleMotionScript.animate_modal_open(self)
	queue_redraw()


func open_studio(mode: String = "new", source_box_id: String = "") -> Dictionary:
	## Opens the 4-tab compact Studio editor (`"new"` | `"edit"` | `"remix"`).
	## Enforces licensing & author ownership strictly before entering edit/remix!
	_reload_box_library(source_box_id)
	_studio_error = ""
	_studio_tab = "box"
	_studio_kit_subtab = "dice"
	_studio_game_idx = 0
	_studio_scroll = 0.0
	_is_playtest_session = false
	_studio_selected_stop_idx = 0
	_studio_selected_terrain_tag = "beacon"
	_studio_selected_sketch_idx = 0
	_studio_selected_piece_idx = 0
	_studio_selected_card_idx = 0
	_studio_editing_rule_idx = -1
	_rule_draft_event = "stop_enter"
	_rule_draft_cond_op = "stop_has_tag"
	_rule_draft_cond_cmp = ">="
	_rule_draft_cond_param = "beacon"
	_rule_draft_cond_val = 1
	_rule_draft_act_op = "add_score"
	_rule_draft_act_param = "beacon"
	_rule_draft_act_val = 2

	if mode == "edit":
		var loaded := _load_box_for_studio(source_box_id)
		if loaded.is_empty():
			return {"ok": false, "error": "box_not_found"}
		var perms := _compute_effective_permissions(loaded["assembled"] as Dictionary, loaded["meta"] as Dictionary)
		if not bool(perms.get("can_edit", false)):
			_status_banner = "仅原作作者可直接编辑，请使用复制或二创"
			queue_redraw()
			return {"ok": false, "error": "not_box_author"}
		_studio_mode = "edit"
		_studio_parent_box_id = source_box_id
		_draft_box = (loaded["assembled"] as Dictionary).duplicate(true)
	elif mode == "remix":
		var loaded_r := _load_box_for_studio(source_box_id)
		if loaded_r.is_empty():
			return {"ok": false, "error": "box_not_found"}
		var perms_r := _compute_effective_permissions(loaded_r["assembled"] as Dictionary, loaded_r["meta"] as Dictionary)
		if not bool(perms_r.get("can_remix", false)):
			_status_banner = "该作品许可为「%s」，不可二创编辑" % _license_label(String((loaded_r["assembled"] as Dictionary).get("license", "play_only")))
			queue_redraw()
			return {"ok": false, "error": "license_forbids_remix"}
		var parent_box := loaded_r["assembled"] as Dictionary
		var new_id := "%s_rmx_%d" % [String(parent_box.get("box_id", "box")).substr(0, 24), Time.get_ticks_msec() % 100000]
		var rmx := Schema.build_remix_manifest(parent_box, {
			"box_id": new_id,
			"title": ("%s·改" % String(parent_box.get("title", "桌游"))).substr(0, 24),
			"box_version": 1,
		}, local_player_id, local_display_name)
		if not bool(rmx.get("ok", false)):
			return rmx
		_studio_mode = "remix"
		_studio_parent_box_id = source_box_id
		_draft_box = (rmx["manifest"] as Dictionary).duplicate(true)
	else:
		_studio_mode = "new"
		_studio_parent_box_id = ""
		_draft_box = _create_blank_box_template()

	is_open = true
	visible = true
	screen_mode = "studio"
	_sync_studio_inputs_from_draft()
	if tabletop_bridge != null and tabletop_bridge.has_method("set_ui_open"):
		tabletop_bridge.call("set_ui_open", true)
	_compute_layout()
	IsleMotionScript.animate_modal_open(self)
	queue_redraw()
	return {"ok": true, "mode": _studio_mode, "box_id": String(_draft_box.get("box_id", ""))}


func close_modal(immediate: bool = false) -> void:
	## Hides the tabletop UI window WITHOUT leaving or closing any active match!
	if not is_open:
		return
	is_open = false
	_show_manual_sheet = false
	_hide_all_line_edits()
	if board_stage != null:
		board_stage.visible = false
	if tabletop_bridge != null and tabletop_bridge.has_method("set_ui_open"):
		tabletop_bridge.call("set_ui_open", false)
	if immediate or IsleMotionScript.force_immediate_close:
		IsleMotionScript.cancel_motion(self, true)
		visible = false
		closed.emit()
	else:
		IsleMotionScript.animate_modal_close(self, func() -> void:
			closed.emit()
		)


func refresh() -> void:
	if not is_open:
		return
	if screen_mode == "lobby":
		_reload_box_library(_selected_box_id)
	elif screen_mode == "play" and not _is_playtest_session and not _is_remote_harbor_table and tabletop_bridge != null and not _active_table_id.is_empty():
		var v: Dictionary = tabletop_bridge.call("get_view", _active_table_id, local_player_id) as Dictionary
		if bool(v.get("ok", false)):
			update_live_view(v)
	_compute_layout()
	queue_redraw()


func update_live_view(view: Dictionary) -> void:
	if view.is_empty():
		return
	_active_view = _normalize_view(view)
	var view_tid := Schema._safe_str(_active_view.get("table_id", "")).strip_edges()
	if not view_tid.is_empty():
		_active_table_id = view_tid
	var mode_s := Schema._safe_str(_active_view.get("play_mode", "rules"))
	if mode_s != "free" and _play_dock_tab == "free":
		_play_dock_tab = "hand"

	# Auto-transition from Lobby -> Play ONLY when view is in active play (`playing`/`ended`),
	# falling back to `v_rev > 0 and v_in_table` ONLY when `status` is empty (local playtest views).
	# Keep `status == "lobby"` in Lobby so host can invite peers & click "开始对局"!
	if is_open and screen_mode == "lobby":
		var v_status := Schema._safe_str(_active_view.get("status", "")).strip_edges().to_lower()
		var v_rev := int(_active_view.get("state_rev", 0))
		var v_role := Schema._safe_str(_active_view.get("viewer_role", "")).strip_edges().to_lower()
		var v_in_table := (not _get_my_seat_id().is_empty()) or (v_role == "spectator")
		var is_active_play := (v_status in ["playing", "ended"]) if not v_status.is_empty() else (v_rev > 0 and v_in_table)
		if is_active_play:
			screen_mode = "play"
			_show_manual_sheet = false
			_selected_piece_uid = ""
			_pending_action_kind = ""
			_pending_card_uid = ""
			_pending_card_target_kind = "none"
			_dock_scroll = 0.0
			if _selected_box_assembled.is_empty() and not _is_remote_harbor_table:
				var v_bid := Schema._safe_str(_active_view.get("box_id", "")).strip_edges()
				if not v_bid.is_empty() and ugc_registry != null and ugc_registry.has_method("get_tabletop_box_bundle_set"):
					var loaded_b: Dictionary = ugc_registry.call("get_tabletop_box_bundle_set", v_bid) as Dictionary
					if bool(loaded_b.get("ok", false)):
						_selected_box_assembled = (loaded_b["assembled_box"] as Dictionary).duplicate(true)
			if board_stage != null and not _selected_box_assembled.is_empty():
				board_stage.bind_assets(catalog, db)
				board_stage.set_box_manifest(_selected_box_assembled, catalog, db)

	_sync_board_highlights()
	if is_open:
		_compute_layout()
		queue_redraw()


func set_status_message(msg: String) -> void:
	_status_banner = msg
	if is_open:
		queue_redraw()


func _normalize_view(raw_v: Dictionary) -> Dictionary:
	return Schema.normalize_wire_view(raw_v)


func _reload_box_library(focus_box_id: String = "") -> void:
	_box_list.clear()
	if ugc_registry != null and ugc_registry.has_method("list_tabletop_boxes"):
		var raw: Array = ugc_registry.call("list_tabletop_boxes") as Array
		for bv in raw:
			if bv is Dictionary:
				_box_list.append((bv as Dictionary).duplicate(true))
	if not focus_box_id.is_empty():
		_selected_box_id = focus_box_id
	var found := false
	for bm in _box_list:
		if String(bm.get("box_id", "")) == _selected_box_id:
			found = true
			break
	if not found:
		_selected_box_id = String(_box_list[0].get("box_id", "")) if not _box_list.is_empty() else ""
	_load_selected_box_details()


func _load_selected_box_details() -> void:
	_selected_box_assembled.clear()
	_selected_box_meta.clear()
	if _selected_box_id.is_empty() or ugc_registry == null:
		return
	var loaded := _load_box_for_studio(_selected_box_id)
	if loaded.is_empty():
		return
	_selected_box_meta = loaded["meta"] as Dictionary
	var raw_box := loaded["assembled"] as Dictionary
	# Play-view separation: redact AST source if play_only non-author!
	_selected_box_assembled = Schema.strip_edit_source_for_play(raw_box, local_player_id)
	var games: Array = _selected_box_assembled.get("games", []) as Array if _selected_box_assembled.get("games") is Array else []
	var has_gid := false
	for gv in games:
		if gv is Dictionary and String((gv as Dictionary).get("game_id", "")) == _selected_game_id:
			has_gid = true
			break
	if not has_gid:
		_selected_game_id = String((games[0] as Dictionary).get("game_id", "")) if not games.is_empty() else ""


func _load_box_for_studio(box_id: String) -> Dictionary:
	if box_id.is_empty() or ugc_registry == null or not ugc_registry.has_method("get_tabletop_box_bundle_set"):
		return {}
	var res: Dictionary = ugc_registry.call("get_tabletop_box_bundle_set", box_id) as Dictionary
	if not bool(res.get("ok", false)):
		return {}
	return {
		"meta": (res.get("meta", {}) as Dictionary).duplicate(true),
		"assembled": (res.get("assembled_box", {}) as Dictionary).duplicate(true),
		"manifest": (res.get("manifest", {}) as Dictionary).duplicate(true),
	}


func _compute_effective_permissions(box: Dictionary, meta: Dictionary = {}) -> Dictionary:
	var perms := Schema.compute_box_permissions(box, local_player_id)
	if not meta.is_empty() and not bool(meta.get("can_edit", false)):
		perms["can_edit"] = false
	return perms


static func _license_label(lic: String) -> String:
	return String(LICENSE_LABELS.get(lic, "仅供游玩"))


func _create_blank_box_template() -> Dictionary:
	var bid := "box_custom_%d" % (Time.get_ticks_msec() % 100000)
	var stops: Array = []
	for i in range(6):
		var ang := TAU * float(i) / 6.0
		var prev_i := posmod(i - 1, 6) + 1
		var next_i := (i + 1) % 6 + 1
		stops.append({
			"id": "stop_%02d" % (i + 1),
			"name": "驿站%d" % (i + 1),
			"pos": [snappedf(4.0 + cos(ang) * 2.4, 0.01), 0.3, snappedf(4.0 + sin(ang) * 2.4, 0.01)],
			"level": 1,
			"neighbours": ["stop_%02d" % prev_i, "stop_%02d" % next_i],
			"default_terrain_tags": ["pier"] if i == 0 else (["lighthouse"] if i == 3 else ["shore"]),
		})
	return {
		"schema_version": Schema.SCHEMA_VERSION,
		"box_id": bid,
		"title": "新桌游盒",
		"summary": "旅人自制桌面小游戏",
		"box_version": 1,
		"appearance_bp_hash": "",
		"license": "allow_remix",
		"lineage": {
			"original_author_fp": local_player_id,
			"original_author_name": local_display_name,
			"original_box_hash": "",
			"current_author_fp": local_player_id,
			"current_author_name": local_display_name,
			"forked_from_hash": "",
			"ancestors": [],
		},
		"board": {
			"kind": "flat",
			"grid_w": 8,
			"grid_h": 8,
			"stops": stops,
			"sketch_bundle_hashes": [],
			"layout_bundle_hashes": [],
		},
		"shared_kit": {
			"piece_templates": [
				{
					"id": "wood_pawn",
					"name": "木雕棋子",
					"color_hex": "#DF6B57",
					"icon": "piece",
					"base_attrs": {"stamina": 2},
					"skills": [
						{
							"id": "cheer_boost",
							"name": "鼓舞加分",
							"trigger": "active",
							"cooldown": 1,
							"cost": {"stamina": 1},
							"cond": [],
							"effects": [{"op": "add_score", "delta": 1}],
						},
					],
				},
			],
			"card_templates": [
				{
					"id": "card_step_boost",
					"name": "顺风快步",
					"front_text": "获得 1 分并再摸一张牌",
					"back_label": "自制牌",
					"color_hex": "#EFE7D6",
					"tags": ["action"],
					"target_kind": "none",
					"cost": {},
					"cond": [],
					"effects": [{"op": "add_score", "delta": 1}],
				},
			],
			"dice_templates": [
				{
					"id": "custom_die",
					"name": "风向木骰",
					"color_hex": "#E6CA8A",
					"faces": [
						{"id": "f_calm", "label": "微风", "value": 1, "weight": 2.0, "tags": ["wind"], "effects": [{"op": "add_score", "delta": 1}]},
						{"id": "f_gust", "label": "疾风", "value": 2, "weight": 1.0, "tags": ["wind"], "effects": [{"op": "add_score", "delta": 2}]},
						{"id": "f_rest", "label": "歇脚", "value": 0, "weight": 1.0, "tags": ["calm"], "effects": []},
					],
				},
			],
		},
		"games": [
			{
				"game_id": "main_game",
				"name": "环岛巡游",
				"manual": "掷骰或出牌推进得分，先达到 5 分获胜！",
				"min_players": 1,
				"max_players": 4,
				"terrain_defs": {
					"lighthouse": {"label": "灯塔", "move_cost": 1, "blocked": false},
					"high_tide_closed": {"label": "涨潮封路", "move_cost": 1, "blocked": true},
				},
				"initial_setup": {
					"phases": ["action"],
					"initial_phase": "action",
					"vars": {"goal": 5},
					"pieces": [
						{"template_id": "wood_pawn", "owner_slot": 0, "stop_id": "stop_01"},
						{"template_id": "wood_pawn", "owner_slot": 1, "stop_id": "stop_04"},
					],
					"decks": [
						{"deck_id": "main", "shuffle": true, "cards": [{"template_id": "card_step_boost", "qty": 6}]},
					],
					"initial_hand_size": 2,
					"deal_from_deck": "main",
				},
				"rules": [
					{
						"id": "r_lighthouse",
						"event": "stop_enter",
						"priority": 10,
						"cond": [{"op": "stop_has_tag", "tag": "lighthouse"}],
						"actions": [{"op": "add_score", "delta": 1}],
					},
				],
				"win_rules": [
					{
						"id": "w_score_5",
						"cond": [{"op": "score_cmp", "cmp": ">=", "value": 5}],
						"reason": "率先达到 5 分获胜",
					},
				],
			},
		],
	}


func _get_studio_active_game() -> Dictionary:
	var games_v: Variant = _draft_box.get("games", [])
	if not (games_v is Array) or (games_v as Array).is_empty():
		return {}
	var games := games_v as Array
	_studio_game_idx = clampi(_studio_game_idx, 0, games.size() - 1)
	return games[_studio_game_idx] as Dictionary


func _sync_studio_inputs_from_draft() -> void:
	if _studio_title_input != null:
		_studio_title_input.text = String(_draft_box.get("title", ""))
	if _studio_summary_input != null:
		_studio_summary_input.text = String(_draft_box.get("summary", ""))
	var gd := _get_studio_active_game()
	if _studio_game_name_input != null:
		_studio_game_name_input.text = String(gd.get("name", ""))
	if _studio_manual_input != null:
		_studio_manual_input.text = String(gd.get("manual", ""))


func _hide_all_line_edits() -> void:
	for le in [_answer_input, _studio_title_input, _studio_summary_input, _studio_game_name_input, _studio_manual_input]:
		if le != null and is_instance_valid(le):
			le.visible = false
			if le.has_focus():
				le.release_focus()


# ==============================================================================
# Play Interaction & Target Selection
# ==============================================================================
func _get_my_seat_id() -> String:
	return Schema.normalize_seat_key(_active_view.get("my_seat_key", _active_view.get("my_seat_id", null)))


func _is_spectator() -> bool:
	if Schema._safe_str(_active_view.get("viewer_role", "")) == "spectator":
		return true
	return _get_my_seat_id().is_empty()


func _sync_board_highlights() -> void:
	if board_stage == null:
		return
	var hl_stops: Array = []
	var hl_pieces: Array = []
	var my_seat := _get_my_seat_id()
	var mode := String(_active_view.get("play_mode", "rules"))

	if _pending_action_kind == "play_card":
		for la_v in (_active_view.get("legal_actions", []) as Array):
			if la_v is Dictionary and String((la_v as Dictionary).get("op", "")) == "play_card" and String((la_v as Dictionary).get("card_uid", "")) == _pending_card_uid:
				var targs: Array = (la_v as Dictionary).get("targets", []) as Array
				if _pending_card_target_kind == "stop":
					hl_stops = targs.duplicate()
				elif _pending_card_target_kind == "piece":
					hl_pieces = targs.duplicate()
				break
	elif _pending_action_kind == "free_toggle_tag":
		for sv in (_active_view.get("board_stops", []) as Array):
			if sv is Dictionary:
				hl_stops.append(String((sv as Dictionary).get("id", "")))
	elif not _selected_piece_uid.is_empty():
		if mode == "free":
			for sv2 in (_active_view.get("board_stops", []) as Array):
				if sv2 is Dictionary:
					hl_stops.append(String((sv2 as Dictionary).get("id", "")))
		else:
			for la_v2 in (_active_view.get("legal_actions", []) as Array):
				if la_v2 is Dictionary and String((la_v2 as Dictionary).get("op", "")) == "move_piece" and String((la_v2 as Dictionary).get("piece_uid", "")) == _selected_piece_uid:
					hl_stops = ((la_v2 as Dictionary).get("targets", []) as Array).duplicate()
					break
	elif not my_seat.is_empty():
		# Subtle highlight on movable pieces belonging to my seat
		if mode == "free":
			for pv in (_active_view.get("pieces", []) as Array):
				if pv is Dictionary:
					hl_pieces.append(String((pv as Dictionary).get("uid", (pv as Dictionary).get("id", ""))))
		else:
			for la_v3 in (_active_view.get("legal_actions", []) as Array):
				if la_v3 is Dictionary and String((la_v3 as Dictionary).get("op", "")) == "move_piece":
					var puid_h := String((la_v3 as Dictionary).get("piece_uid", ""))
					if not puid_h.is_empty() and not hl_pieces.has(puid_h):
						hl_pieces.append(puid_h)

	board_stage.apply_tabletop_view(_active_view, hl_stops, hl_pieces, _selected_piece_uid, "")


func _maybe_takeover_before_human_action() -> int:
	var my_seat := _get_my_seat_id()
	if my_seat.is_empty() or _is_playtest_session:
		return -1
	var cur_gen := -1
	var was_agent := false
	for sv in (_active_view.get("seats", []) as Array):
		if sv is Dictionary:
			var sd := sv as Dictionary
			var sd_seat := Schema.normalize_seat_key(sd.get("seat_key", sd.get("seat_id", null)))
			var sd_pid := Schema._safe_str(sd.get("player_id", sd.get("fp_id", ""))).strip_edges()
			if sd_seat == my_seat or (not local_player_id.is_empty() and sd_pid == local_player_id):
				was_agent = bool(sd.get("is_agent", false))
				cur_gen = int(sd.get("control_gen", 0))
				break
	if was_agent:
		takeover_requested.emit(_active_table_id, my_seat)
		cur_gen += 1
		_status_banner = "已无缝接管本席位操作"
	return cur_gen


func _dispatch_game_action(action: Dictionary) -> Dictionary:
	if _is_spectator():
		_status_banner = "围观席仅可观战，不可操作"
		queue_redraw()
		return {"ok": false, "error": "spectator_cannot_act"}
	var my_seat := _get_my_seat_id()
	var payload := action.duplicate(true)
	payload["seat_id"] = my_seat
	payload["req_id"] = "ui_%d_%d" % [Time.get_ticks_msec(), _req_seq]
	_req_seq += 1
	payload["expected_rev"] = int(_active_view.get("state_rev", 1))
	var cg := _maybe_takeover_before_human_action()
	if cg >= 0:
		payload["control_gen"] = cg

	_pending_action_kind = ""
	_pending_card_uid = ""
	_pending_card_target_kind = "none"

	if _is_playtest_session and _playtest_engine != null:
		var pr := _playtest_engine.apply_action(payload)
		if bool(pr.get("ok", false)):
			_status_banner = ""
			_selected_piece_uid = ""
			update_live_view(_playtest_engine.build_view_for(my_seat))
		else:
			_status_banner = "操作未生效：%s" % _human_error(String(pr.get("error", "")))
			queue_redraw()
		return pr

	action_submitted.emit(_active_table_id, payload)
	_selected_piece_uid = ""
	_sync_board_highlights()
	queue_redraw()
	return {"ok": true, "dispatched": true}


static func _human_error(code: String) -> String:
	match code:
		"not_your_turn": return "还没轮到你的回合"
		"blocked_terrain": return "该落子位已受涨潮封路阻挡"
		"insufficient_stamina": return "棋子行动力不足"
		"not_adjacent": return "只能移动到相邻落子位"
		"invalid_dice_zero_weight": return "骰面总权重为 0，无法掷骰"
		"preempted_by_player": return "席位已由旅人亲自接管"
		"deck_empty": return "牌堆已空"
		_: return "请检查当前条件或目标"


func _on_board_piece_clicked(piece_uid: String) -> void:
	if screen_mode != "play" or _is_spectator():
		return
	if _pending_action_kind == "play_card" and _pending_card_target_kind == "piece":
		_dispatch_game_action({"op": "play_card", "card_uid": _pending_card_uid, "target_id": piece_uid})
		return
	_selected_piece_uid = "" if _selected_piece_uid == piece_uid else piece_uid
	_pending_action_kind = "free_move_piece" if String(_active_view.get("play_mode", "rules")) == "free" else "move_piece"
	_status_banner = "选择目标落子格" if not _selected_piece_uid.is_empty() else ""
	_sync_board_highlights()
	queue_redraw()


func _on_board_stop_clicked(stop_id: String) -> void:
	if screen_mode != "play" or _is_spectator():
		return
	var mode := String(_active_view.get("play_mode", "rules"))
	if _pending_action_kind == "play_card" and _pending_card_target_kind == "stop":
		_dispatch_game_action({"op": "play_card", "card_uid": _pending_card_uid, "target_id": stop_id})
		return
	if _pending_action_kind == "free_toggle_tag" and mode == "free":
		_dispatch_game_action({"op": "free_toggle_stop_tag", "stop_id": stop_id, "tag": "high_tide_closed"})
		return
	if not _selected_piece_uid.is_empty():
		var op_m := "free_move_piece" if mode == "free" else "move_piece"
		_dispatch_game_action({"op": op_m, "piece_uid": _selected_piece_uid, "to_stop": stop_id})
		return
	# Convenience: if my seat only has 1 piece and clicked stop is a legal destination, move directly!
	var my_seat := _get_my_seat_id()
	var my_pieces: Array[String] = []
	for pv in (_active_view.get("pieces", []) as Array):
		if pv is Dictionary:
			var p_owner := Schema.normalize_seat_key((pv as Dictionary).get("owner_seat", (pv as Dictionary).get("owner_seat_key", (pv as Dictionary).get("owner_seat_id", null))))
			if p_owner == my_seat:
				my_pieces.append(Schema._safe_str((pv as Dictionary).get("uid", (pv as Dictionary).get("id", ""))))
	if my_pieces.size() == 1:
		var op_d := "free_move_piece" if mode == "free" else "move_piece"
		_dispatch_game_action({"op": op_d, "piece_uid": my_pieces[0], "to_stop": stop_id})


func _submit_answer_from_input() -> void:
	if _answer_input == null:
		return
	var txt := _answer_input.text.strip_edges()
	if txt.is_empty():
		return
	_answer_input.text = ""
	_dispatch_game_action({"op": "submit_answer", "text": txt})


# ==============================================================================
# Isolated Studio Playtest (ZERO mutation of original or draft box!)
# ==============================================================================
func _launch_studio_playtest(mode: String, rng_seed: int = 0) -> Dictionary:
	var val_r := _validate_studio_draft()
	if not bool(val_r.get("ok", false)):
		_studio_error = String(val_r.get("msg", "桌游草稿校验未通过"))
		queue_redraw()
		return val_r
	_studio_error = ""
	_playtest_box_clone = _draft_box.duplicate(true)
	_playtest_mode = mode
	var gd := _get_studio_active_game()
	var gid := String(gd.get("game_id", ""))
	var min_p := maxi(1, int(gd.get("min_players", 1)))
	var seats: Array = [
		{"seat_id": "seat_0", "player_id": local_player_id, "display_name": local_display_name, "is_agent": false},
	]
	if mode == "rules" and min_p >= 2:
		seats.append({"seat_id": "seat_1", "player_id": "playtest_partner", "display_name": "试玩对手", "is_agent": true})
	_playtest_engine = EngineScript.new()
	var sr := _playtest_engine.start_session(_playtest_box_clone, gid, mode, seats, rng_seed, "tbl_playtest")
	if not bool(sr.get("ok", false)):
		_studio_error = "试玩启动失败：%s" % String(sr.get("error", ""))
		queue_redraw()
		return sr
	_is_playtest_session = true
	_is_remote_harbor_table = false
	_active_table_id = "tbl_playtest"
	screen_mode = "play"
	_selected_piece_uid = ""
	_pending_action_kind = ""
	_dock_scroll = 0.0
	if board_stage != null:
		board_stage.bind_assets(catalog, db)
		board_stage.set_box_manifest(_playtest_box_clone, catalog, db)
	update_live_view(_playtest_engine.build_view_for(local_player_id))
	_compute_layout()
	queue_redraw()
	return {"ok": true, "playtest": true, "mode": mode}


func _exit_playtest_back_to_studio() -> void:
	_is_playtest_session = false
	_playtest_engine = null
	_playtest_box_clone.clear()
	screen_mode = "studio"
	_status_banner = ""
	_sync_studio_inputs_from_draft()
	_compute_layout()
	queue_redraw()


func _validate_studio_draft() -> Dictionary:
	# Explicit check on every die so zero-weight dice give an immediate clear creator message!
	var kit: Dictionary = _draft_box.get("shared_kit", {}) as Dictionary if _draft_box.get("shared_kit") is Dictionary else {}
	for dv in (kit.get("dice_templates", []) as Array):
		if dv is Dictionary:
			var eff := Schema.compute_effective_dice(dv as Dictionary, [])
			if not bool(eff.get("ok", false)):
				return {"ok": false, "error": String(eff.get("error", "invalid_dice_zero_weight")), "msg": "骰子「%s」总权重为 0，请至少保留一面大于 0" % String((dv as Dictionary).get("name", "骰子"))}
	var chk := Schema.validate_box_manifest(_draft_box, false)
	if not bool(chk.get("ok", false)):
		return {"ok": false, "error": String(chk.get("error", "invalid_box")), "msg": "草稿未通过校验：%s" % String(chk.get("error", ""))}
	return {"ok": true}


func _commit_studio_save() -> Dictionary:
	var val_r := _validate_studio_draft()
	if not bool(val_r.get("ok", false)):
		_studio_error = String(val_r.get("msg", "保存前校验未通过"))
		queue_redraw()
		return val_r
	if _studio_mode == "remix":
		_draft_box["license"] = "allow_remix"
	_studio_error = ""
	box_save_requested.emit(_studio_mode, _studio_parent_box_id, _draft_box.duplicate(true))
	return {"ok": true}


# ==============================================================================
# Layout Engine (540x360 Compact .. 1320x828 Desktop — ZERO Overflow Guarantee!)
# ==============================================================================
func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_tier = M.ui_tier(vs)
	_is_compact = (_tier != M.TIER_DESKTOP or vs.x < 720.0 or vs.y < 430.0)
	var is_tiny := (_tier == M.TIER_TINY or vs.x <= 560.0 or vs.y <= 370.0)
	var margin := M.SP_8 if is_tiny else M.SP_16
	var pw := minf(vs.x - margin * 2.0, 524.0 if is_tiny else (624.0 if _tier == M.TIER_WIDE_SHORT else minf(vs.x - 32.0, 980.0)))
	var ph := minf(vs.y - margin * 2.0, 344.0 if is_tiny else (344.0 if _tier == M.TIER_WIDE_SHORT else minf(vs.y - 32.0, 620.0)))
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)

	_hit_rects.clear()
	_hit_payloads.clear()
	_hide_all_line_edits()

	if screen_mode == "play":
		_layout_play_screen(is_tiny)
	elif screen_mode == "studio":
		if board_stage != null:
			board_stage.visible = false
		_layout_studio_screen(is_tiny)
	else:
		if board_stage != null:
			board_stage.visible = false
		_layout_lobby_screen(is_tiny)


func _register_hit(key: String, r: Rect2, payload: Dictionary = {}) -> void:
	if r.has_area():
		_hit_rects[key] = r
		if not payload.is_empty():
			_hit_payloads[key] = payload


func _layout_lobby_screen(is_tiny: bool) -> void:
	var pad := M.SP_8 if is_tiny else M.SP_12
	var hdr_h := M.H_KEY_SM if is_tiny else M.H_KEY_MD
	var px := _panel_rect.position.x
	var py := _panel_rect.position.y
	var pw := _panel_rect.size.x
	var ph := _panel_rect.size.y

	var close_w := 26.0
	_register_hit("close_modal", Rect2(px + pw - pad - close_w, py + pad, close_w, hdr_h))

	var body_y := py + pad + hdr_h + (11.0 if is_tiny else 14.0)
	var body_h := maxf(80.0, py + ph - pad - body_y)
	var split_g := M.SP_8 if is_tiny else M.SP_12
	var inner_w := pw - pad * 2.0
	var left_w := clampf(floorf(inner_w * 0.38), 160.0 if is_tiny else 196.0, 290.0)
	_lobby_list_rect = Rect2(px + pad, body_y, left_w, body_h)
	_lobby_detail_rect = Rect2(_lobby_list_rect.end.x + split_g, body_y, maxf(120.0, px + pw - pad - (_lobby_list_rect.end.x + split_g)), body_h)

	# Left column bottom button: New Box always spans full inner width
	var btn_h := M.H_KEY_SM
	var list_bot_y := _lobby_list_rect.end.y - M.SP_8 - btn_h
	_register_hit("new_box", Rect2(_lobby_list_rect.position.x + M.SP_8, list_bot_y, _lobby_list_rect.size.x - M.SP_16, btn_h))

	# Left column scrollable list items (Boxes + Active Room Tables)
	var list_top := _lobby_list_rect.position.y + M.SP_8
	var list_vis_h := maxf(40.0, list_bot_y - M.SP_4 - list_top)
	var row_h := 34.0 if is_tiny else 40.0
	var total_rows := _box_list.size() + _room_tables.size()
	var content_h := float(total_rows) * (row_h + M.SP_4)
	_lobby_list_max = maxf(0.0, content_h - list_vis_h)
	_lobby_list_scroll = clampf(_lobby_list_scroll, 0.0, _lobby_list_max)
	var sb_r := Rect2(_lobby_list_rect.end.x - 7.0, list_top, 4.0, list_vis_h)
	_lobby_list_sb.configure(sb_r, content_h, list_vis_h, _lobby_list_scroll, _lobby_list_max)

	var ry := list_top - _lobby_list_scroll
	var item_w := _lobby_list_rect.size.x - M.SP_16 - (8.0 if _lobby_list_max > 0.5 else 0.0)
	for bi in range(_box_list.size()):
		var rr := Rect2(_lobby_list_rect.position.x + M.SP_8, ry, item_w, row_h)
		if rr.end.y >= list_top and rr.position.y <= list_top + list_vis_h:
			_register_hit("box_%d" % bi, rr.intersection(Rect2(_lobby_list_rect.position.x, list_top, _lobby_list_rect.size.x, list_vis_h)), {"box_id": String(_box_list[bi].get("box_id", ""))})
		ry += row_h + M.SP_4
	for ti in range(_room_tables.size()):
		var tr := Rect2(_lobby_list_rect.position.x + M.SP_8, ry, item_w, row_h)
		if tr.end.y >= list_top and tr.position.y <= list_top + list_vis_h:
			_register_hit("room_tbl_%d" % ti, tr.intersection(Rect2(_lobby_list_rect.position.x, list_top, _lobby_list_rect.size.x, list_vis_h)), _room_tables[ti])
		ry += row_h + M.SP_4

	# Right column detail controls
	var dx := _lobby_detail_rect.position.x + M.SP_8
	var dw := _lobby_detail_rect.size.x - M.SP_16
	var sum_s_lay := String(_selected_box_assembled.get("summary", ""))
	var max_sum_lines := _max_lobby_summary_lines(is_tiny)
	var sum_lines_lay := M.wrap_text_px(sum_s_lay, dw, 12) if not sum_s_lay.is_empty() else PackedStringArray()
	var sum_vis_n := mini(max_sum_lines, sum_lines_lay.size())
	var cur_y := _lobby_detail_rect.position.y + (64.0 if is_tiny else 70.0) + float(maxi(0, sum_vis_n - 1)) * 14.0

	# Game selector pills (independent from mode!)
	var games: Array = _selected_box_assembled.get("games", []) as Array if _selected_box_assembled.get("games") is Array else []
	if not games.is_empty():
		var g_cnt := mini(games.size(), 4)
		var gw := floorf((dw - M.SP_4 * float(maxi(0, g_cnt - 1))) / float(g_cnt))
		for gi in range(g_cnt):
			var gd := games[gi] as Dictionary
			_register_hit("pick_game_%d" % gi, Rect2(dx + float(gi) * (gw + M.SP_4), cur_y, gw, btn_h), {"game_id": String(gd.get("game_id", ""))})
		cur_y += btn_h + M.SP_8

	# Single Mode cycle toggle (模式：规则 / 模式：自由 — hit key swaps between mode_free & mode_rules for driver compat!)
	var mode_toggle_key := "mode_free" if _selected_play_mode == "rules" else "mode_rules"
	_register_hit(mode_toggle_key, Rect2(dx, cur_y, dw, btn_h))
	cur_y += btn_h + M.SP_8

	# Optional quick invite peer row when peers exist
	if not _invitable_peers.is_empty() and cur_y + btn_h + 62.0 < _lobby_detail_rect.end.y:
		var p_show := mini(_invitable_peers.size(), 2)
		var ipw := floorf((dw - M.SP_4 * float(maxi(0, p_show - 1))) / float(p_show))
		for pi in range(p_show):
			_register_hit("invite_peer_%d" % pi, Rect2(dx + float(pi) * (ipw + M.SP_4), cur_y, ipw, btn_h), _invitable_peers[pi])

	# Bottom action buttons (2 neat rows clamped inside _lobby_detail_rect!)
	var row2_y := _lobby_detail_rect.end.y - M.SP_8 - btn_h
	var row1_y := row2_y - M.SP_4 - btn_h
	var perms := _compute_effective_permissions(_selected_box_assembled, _selected_box_meta)

	# Row 1: Primary Open/Resume + Start (if lobby) + Pocket (strictly gated for play_only conservation!)
	var take_info := _resolve_take_pocket_availability()
	var can_take_pocket := bool(take_info.get("can_take", false))
	var take_label := String(take_info.get("label", "收入口袋"))
	var active_lobby_tid := ""
	var active_status := Schema._safe_str(_active_view.get("status", "")).strip_edges().to_lower()
	if not _active_table_id.is_empty() and active_status == "lobby":
		active_lobby_tid = _active_table_id
	elif tabletop_bridge != null and tabletop_bridge.has_method("get_table_summary"):
		var s_cur: Dictionary = tabletop_bridge.call("get_table_summary", "") as Dictionary
		if String(s_cur.get("status", "")).strip_edges().to_lower() == "lobby":
			active_lobby_tid = String(s_cur.get("table_id", ""))
	var remote_active_play: bool = (not _active_table_id.is_empty()) and _is_remote_harbor_table and (active_status in ["playing", "ended"])
	var local_active_play: bool = (tabletop_bridge != null and tabletop_bridge.has_method("has_active_table") and bool(tabletop_bridge.call("has_active_table")) and active_lobby_tid.is_empty())
	var has_active: bool = active_lobby_tid.is_empty() and (local_active_play or remote_active_play)
	var open_payload := {"has_active": has_active, "cancel_lobby_tid": active_lobby_tid}
	if not active_lobby_tid.is_empty() and can_take_pocket:
		var w3 := floorf((dw - M.SP_4 * 2.0) / 3.0)
		_register_hit("open_or_resume", Rect2(dx, row1_y, w3, btn_h), open_payload)
		_register_hit("start_lobby_match", Rect2(dx + w3 + M.SP_4, row1_y, w3, btn_h), {"table_id": active_lobby_tid})
		_register_hit("take_pocket", Rect2(dx + (w3 + M.SP_4) * 2.0, row1_y, dw - (w3 + M.SP_4) * 2.0, btn_h), {"label": take_label})
	elif not active_lobby_tid.is_empty():
		var w2 := floorf((dw - M.SP_4) * 0.5)
		_register_hit("open_or_resume", Rect2(dx, row1_y, w2, btn_h), open_payload)
		_register_hit("start_lobby_match", Rect2(dx + w2 + M.SP_4, row1_y, dw - w2 - M.SP_4, btn_h), {"table_id": active_lobby_tid})
	elif can_take_pocket:
		var primary_w := floorf((dw - M.SP_4) * 0.58)
		_register_hit("open_or_resume", Rect2(dx, row1_y, primary_w, btn_h), open_payload)
		_register_hit("take_pocket", Rect2(dx + primary_w + M.SP_4, row1_y, dw - primary_w - M.SP_4, btn_h), {"label": take_label})
	else:
		_register_hit("open_or_resume", Rect2(dx, row1_y, dw, btn_h), open_payload)

	# Row 2: Permission-gated Copy / Edit / Remix / Spectate (neutral secondary keycaps + duotone icons)
	var sec_btns: Array[Dictionary] = []
	if not _room_tables.is_empty():
		sec_btns.append({"key": "spectate_first", "label": "围观", "tone": "normal", "icon": "users"})
	if bool(perms.get("can_copy", false)):
		sec_btns.append({"key": "copy_box", "label": "复制", "tone": "normal", "icon": "copy"})
	if bool(perms.get("can_edit", false)):
		sec_btns.append({"key": "edit_box", "label": "编辑", "tone": "normal", "icon": "hammer"})
	if bool(perms.get("can_remix", false)):
		sec_btns.append({"key": "remix_box", "label": "二创", "tone": "normal", "icon": "shirt_pen"})
	if not sec_btns.is_empty():
		var sw := floorf((dw - M.SP_4 * float(sec_btns.size() - 1)) / float(sec_btns.size()))
		for si in range(sec_btns.size()):
			var sb_info := sec_btns[si]
			_register_hit(String(sb_info["key"]), Rect2(dx + float(si) * (sw + M.SP_4), row2_y, sw, btn_h), sb_info)


func _layout_play_screen(is_tiny: bool) -> void:
	var pad := M.SP_8 if is_tiny else M.SP_12
	var hdr_h := M.H_KEY_SM
	var px := _panel_rect.position.x
	var py := _panel_rect.position.y
	var pw := _panel_rect.size.x
	var ph := _panel_rect.size.y

	# Header buttons right-to-left: [×] --8px-- [退桌] [说明书]
	var hide_w := 26.0
	var leave_w := 56.0 if is_tiny else 68.0
	var man_w := 52.0 if is_tiny else 60.0
	var hide_r := Rect2(px + pw - pad - hide_w, py + pad, hide_w, hdr_h)
	var leave_r := Rect2(hide_r.position.x - M.SP_8 - leave_w, py + pad, leave_w, hdr_h)
	var man_r := Rect2(leave_r.position.x - M.SP_4 - man_w, py + pad, man_w, hdr_h)
	_register_hit("hide_window", hide_r)
	_register_hit("leave_or_end_playtest", leave_r)
	_register_hit("toggle_manual", man_r)

	var body_y := py + pad + hdr_h + (11.0 if is_tiny else 14.0)
	var body_h := maxf(80.0, py + ph - pad - body_y)
	var split_g := M.SP_8 if is_tiny else M.SP_12
	var inner_w := pw - pad * 2.0
	var board_w := floorf((inner_w - split_g) * (0.52 if is_tiny else 0.56))
	var cam_h := 20.0
	var cam_y := body_y
	_register_hit("cam_cycle", Rect2(px + pad, cam_y, minf(board_w, 108.0 if is_tiny else 124.0), cam_h))

	_board_rect = Rect2(px + pad, body_y + cam_h + M.SP_4, board_w, maxf(56.0, body_h - cam_h - M.SP_4))
	_dock_rect = Rect2(_board_rect.end.x + split_g, body_y, maxf(120.0, px + pw - pad - (_board_rect.end.x + split_g)), body_h)

	if board_stage != null:
		board_stage.visible = is_open and not _show_manual_sheet and (not _is_remote_harbor_table or not _selected_box_assembled.is_empty())
		board_stage.position = _board_rect.position
		board_stage.size = _board_rect.size

	# Dock top tabs
	var dock_tabs := _get_play_dock_tabs()
	var d_pad := M.SP_4 if is_tiny else M.SP_8
	var tab_y := _dock_rect.position.y + d_pad
	var tab_h := 22.0 if is_tiny else M.H_KEY_SM
	var dt_w := floorf((_dock_rect.size.x - d_pad * 2.0 - M.SP_4 * float(dock_tabs.size() - 1)) / float(dock_tabs.size()))
	for ti in range(dock_tabs.size()):
		var td := dock_tabs[ti]
		_register_hit("dock_tab_%s" % String(td["id"]), Rect2(_dock_rect.position.x + d_pad + float(ti) * (dt_w + M.SP_4), tab_y, dt_w, tab_h), td)

	# Dock scrollable content region + fixed footer action bar (with 16px seat score/hand-count strip)
	var footer_h := M.H_KEY_SM if not _is_spectator() else 0.0
	var seat_strip_h := 16.0
	var content_top := tab_y + tab_h + M.SP_4 + seat_strip_h
	var content_bot := _dock_rect.end.y - d_pad - (footer_h + M.SP_4 if footer_h > 0.0 else 0.0)
	_dock_content_rect = Rect2(_dock_rect.position.x + d_pad, content_top, _dock_rect.size.x - d_pad * 2.0, maxf(40.0, content_bot - content_top))

	# Fixed quick footer buttons for seated players: [摸牌] [掷骰] [结束回合]
	if footer_h > 0.0:
		var fy := _dock_rect.end.y - d_pad - footer_h
		var fw_all := _dock_rect.size.x - d_pad * 2.0
		var b_draw_w := floorf((fw_all - M.SP_4 * 2.0) * 0.30)
		var b_roll_w := floorf((fw_all - M.SP_4 * 2.0) * 0.32)
		var b_end_w := fw_all - b_draw_w - b_roll_w - M.SP_4 * 2.0
		_register_hit("quick_draw", Rect2(_dock_rect.position.x + d_pad, fy, b_draw_w, footer_h))
		_register_hit("quick_roll", Rect2(_dock_rect.position.x + d_pad + b_draw_w + M.SP_4, fy, b_roll_w, footer_h))
		_register_hit("quick_end_turn", Rect2(_dock_rect.position.x + d_pad + b_draw_w + b_roll_w + M.SP_4 * 2.0, fy, b_end_w, footer_h))

	_layout_play_dock_items(is_tiny)

	if _show_manual_sheet:
		var mw_s := minf(_panel_rect.size.x - 24.0, 420.0)
		var mh_s := minf(_panel_rect.size.y - 24.0, 260.0)
		_manual_rect = Rect2(roundf(_panel_rect.get_center().x - mw_s * 0.5), roundf(_panel_rect.get_center().y - mh_s * 0.5), mw_s, mh_s)
		_register_hit("close_manual", Rect2(_manual_rect.end.x - 34.0, _manual_rect.position.y + 6.0, 26.0, 24.0))
		var m_body := _get_manual_body_rect()
		var manual_s := String(_active_view.get("manual", "轮流行动，率先达成目标获胜。"))
		var m_lines := M.wrap_text_px(manual_s, maxf(40.0, m_body.size.x - 22.0), 12)
		var m_vis_h := maxf(24.0, m_body.size.y - 12.0)
		var m_content_h := float(m_lines.size()) * 18.0 + 6.0
		_manual_max = maxf(0.0, m_content_h - m_vis_h)
		_manual_scroll = clampf(_manual_scroll, 0.0, _manual_max)
		var m_sb_r := Rect2(m_body.end.x - 7.0, m_body.position.y + 4.0, 4.0, maxf(16.0, m_body.size.y - 8.0))
		_manual_sb.configure(m_sb_r, m_content_h, m_vis_h, _manual_scroll, _manual_max)
	else:
		_manual_max = 0.0
		_manual_scroll = 0.0
		_manual_sb.clear_geometry()


func _max_lobby_summary_lines(is_tiny: bool) -> int:
	var btn_h := 22.0 if is_tiny else M.H_KEY_SM
	var row2_y := _lobby_detail_rect.end.y - M.SP_8 - btn_h
	var row1_y := row2_y - M.SP_4 - btn_h
	var base_y := _lobby_detail_rect.position.y + (64.0 if is_tiny else 70.0)
	var avail_extra := row1_y - (btn_h * 2.0 + M.SP_8 * 2.0 + 4.0) - base_y
	return clampi(1 + int(floorf(maxf(0.0, avail_extra) / 14.0)), 1, 4)


func _hand_card_height(hd: Dictionary, item_w: float, is_tiny: bool) -> float:
	var front_txt := String(hd.get("front_text", "")).strip_edges()
	var inner_w := maxf(40.0, item_w - 14.0)
	if not front_txt.is_empty() and M.wrap_text_px(front_txt, inner_w, 12).size() >= 2:
		return 52.0 if is_tiny else 56.0
	return 38.0 if is_tiny else 44.0


func _get_manual_body_rect() -> Rect2:
	return Rect2(_manual_rect.position.x + 12.0, _manual_rect.position.y + 36.0, _manual_rect.size.x - 24.0, _manual_rect.size.y - 48.0)


func _get_play_dock_tabs() -> Array[Dictionary]:
	var tabs := PLAY_DOCK_TABS_BASE.duplicate()
	if String(_active_view.get("play_mode", "rules")) == "free":
		tabs.append({"id": "free", "label": "自由"})
	return tabs


func _layout_play_dock_items(is_tiny: bool) -> void:
	var cr := _dock_content_rect
	var item_w := cr.size.x - 8.0
	var cy := cr.position.y - _dock_scroll
	var total_h := 0.0
	var bh := M.H_KEY_SM

	if _play_dock_tab == "hand":
		if _is_spectator():
			total_h = 56.0
		else:
			if not _pending_action_kind.is_empty():
				var cancel_r := Rect2(cr.position.x, cy, item_w, 22.0)
				if cancel_r.end.y >= cr.position.y and cancel_r.position.y <= cr.end.y:
					_register_hit("cancel_target", cancel_r.intersection(cr))
				cy += 26.0
				total_h += 26.0
				# Player target selector chips when card targets a player
				if _pending_action_kind == "play_card" and _pending_card_target_kind == "player":
					var seats: Array = _active_view.get("seats", []) as Array if _active_view.get("seats") is Array else []
					for si in range(seats.size()):
						if not (seats[si] is Dictionary):
							continue
						var sd := seats[si] as Dictionary
						var seat_k := Schema.normalize_seat_key(sd.get("seat_key", sd.get("seat_id", null)), si)
						var pr := Rect2(cr.position.x, cy, item_w, bh)
						if pr.end.y >= cr.position.y and pr.position.y <= cr.end.y:
							_register_hit("target_player_%d" % si, pr.intersection(cr), {"seat_id": seat_k})
						cy += bh + M.SP_4
						total_h += bh + M.SP_4

			# Active skills from legal_actions
			var sk_idx := 0
			for la_v in (_active_view.get("legal_actions", []) as Array):
				if la_v is Dictionary and String((la_v as Dictionary).get("op", "")) == "use_skill":
					var skr := Rect2(cr.position.x, cy, item_w, bh)
					if skr.end.y >= cr.position.y and skr.position.y <= cr.end.y:
						_register_hit("skill_%d" % sk_idx, skr.intersection(cr), (la_v as Dictionary).duplicate(true))
					cy += bh + M.SP_4
					total_h += bh + M.SP_4
					sk_idx += 1

			# Private hand cards
			var hand: Array = _active_view.get("my_hand", []) as Array if _active_view.get("my_hand") is Array else []
			for hi in range(hand.size()):
				var hd := hand[hi] as Dictionary
				var card_h := _hand_card_height(hd, item_w, is_tiny)
				var hr := Rect2(cr.position.x, cy, item_w, card_h)
				if hr.end.y >= cr.position.y and hr.position.y <= cr.end.y:
					_register_hit("hand_card_%d" % hi, hr.intersection(cr), hd.duplicate(true))
				cy += card_h + M.SP_4
				total_h += card_h + M.SP_4

			# Submit answer box ONLY if legal AND the active game's rules actually listen to answer submission!
			var has_ans := false
			if _active_game_uses_answer_input():
				for la_a in (_active_view.get("legal_actions", []) as Array):
					if la_a is Dictionary and String((la_a as Dictionary).get("op", "")) == "submit_answer":
						has_ans = true
						break
			if has_ans:
				var ans_r := Rect2(cr.position.x, cy, item_w, bh)
				if ans_r.position.y >= cr.position.y - 2.0 and ans_r.end.y <= cr.end.y + 2.0 and _answer_input != null and not _show_manual_sheet:
					var sub_w := 52.0
					_answer_input.visible = true
					_answer_input.position = ans_r.position
					_answer_input.size = Vector2(maxf(60.0, item_w - sub_w - M.SP_4), bh)
					_register_hit("submit_answer", Rect2(ans_r.position.x + item_w - sub_w, ans_r.position.y, sub_w, bh))
				cy += bh + M.SP_4
				total_h += bh + M.SP_4

	elif _play_dock_tab == "dice":
		var dice_map: Dictionary = _active_view.get("dice", {}) as Dictionary if _active_view.get("dice") is Dictionary else {}
		var dkeys := dice_map.keys()
		dkeys.sort()
		for dk in dkeys:
			var d_entry: Dictionary = dice_map[dk] as Dictionary if dice_map[dk] is Dictionary else {}
			var faces: Array = d_entry.get("faces", []) as Array if d_entry.get("faces") is Array else []
			var block_h := 28.0 + float(faces.size()) * 18.0 + 8.0
			var roll_btn := Rect2(cr.position.x + item_w - 58.0, cy + 2.0, 56.0, 22.0)
			if not _is_spectator() and roll_btn.end.y >= cr.position.y and roll_btn.position.y <= cr.end.y:
				_register_hit("roll_die_%s" % String(dk), roll_btn.intersection(cr), {"die_id": String(dk)})
			cy += block_h + M.SP_4
			total_h += block_h + M.SP_4
		total_h += 32.0

	elif _play_dock_tab == "free":
		var free_ops: Array[Dictionary] = [
			{"id": "free_move", "label": "移动棋子"},
			{"id": "free_draw", "label": "自由摸一张牌"},
			{"id": "free_reveal", "label": "亮出首张手牌"},
			{"id": "free_shuffle", "label": "洗牌"},
			{"id": "free_roll", "label": "自由掷骰"},
			{"id": "free_tag", "label": "格位涨潮标记"},
			{"id": "free_score_plus", "label": "本席位计分 +1"},
			{"id": "free_score_minus", "label": "本席位计分 -1"},
			{"id": "free_next", "label": "切换到下一席位"},
		]
		cy += 22.0
		total_h += 22.0
		for fi in range(free_ops.size()):
			var fr := Rect2(cr.position.x, cy, item_w, bh)
			if fr.end.y >= cr.position.y and fr.position.y <= cr.end.y:
				_register_hit("free_op_%d" % fi, fr.intersection(cr), free_ops[fi])
			cy += bh + M.SP_4
			total_h += bh + M.SP_4
	else:
		var logs: Array = _active_view.get("public_log", []) as Array if _active_view.get("public_log") is Array else []
		var notices: Array = _active_view.get("private_notices", []) as Array if _active_view.get("private_notices") is Array else []
		var seats_l: Array = _active_view.get("seats", []) as Array if _active_view.get("seats") is Array else []
		total_h = float(seats_l.size() + logs.size() + notices.size() + 4) * 18.0

	_dock_max = maxf(0.0, total_h - cr.size.y)
	_dock_scroll = clampf(_dock_scroll, 0.0, _dock_max)
	_dock_sb.configure(Rect2(cr.end.x - 4.0, cr.position.y, 4.0, cr.size.y), maxf(cr.size.y, total_h), cr.size.y, _dock_scroll, _dock_max)


func _layout_studio_screen(is_tiny: bool) -> void:
	var pad := M.SP_8 if is_tiny else M.SP_12
	var hdr_h := M.H_KEY_SM
	var px := _panel_rect.position.x
	var py := _panel_rect.position.y
	var pw := _panel_rect.size.x
	var ph := _panel_rect.size.y

	var back_w := 56.0 if is_tiny else 66.0
	var close_w := 26.0
	_register_hit("close_modal", Rect2(px + pw - pad - close_w, py + pad, close_w, hdr_h))
	_register_hit("studio_back", Rect2(px + pw - pad - close_w - M.SP_8 - back_w, py + pad, back_w, hdr_h))

	# 4 Studio tabs (>=5px compact / >=8px desktop breathing clearance below 2px engraved groove at hdr_h + 4..6)
	var tab_y := py + pad + hdr_h + (11.0 if is_tiny else 14.0)
	var inner_w := pw - pad * 2.0
	var tw := floorf((inner_w - M.SP_4 * 3.0) / 4.0)
	for ti in range(STUDIO_TABS.size()):
		_register_hit("studio_tab_%s" % String(STUDIO_TABS[ti]["id"]), Rect2(px + pad + float(ti) * (tw + M.SP_4), tab_y, tw, hdr_h), STUDIO_TABS[ti])

	# Footer bar: [自由试玩] [规则试玩] [保存成品]
	var foot_h := M.H_KEY_SM if is_tiny else M.H_KEY_MD
	var foot_y := py + ph - pad - foot_h
	var fw3 := floorf((inner_w - M.SP_8 * 2.0) / 3.0)
	_register_hit("studio_playtest_free", Rect2(px + pad, foot_y, fw3, foot_h))
	_register_hit("studio_playtest_rules", Rect2(px + pad + fw3 + M.SP_8, foot_y, fw3, foot_h))
	_register_hit("studio_save", Rect2(px + pad + (fw3 + M.SP_8) * 2.0, foot_y, inner_w - (fw3 + M.SP_8) * 2.0, foot_h))

	var body_y := tab_y + hdr_h + M.SP_4
	var body_h := maxf(60.0, foot_y - M.SP_4 - body_y)
	_studio_body_rect = Rect2(px + pad, body_y, inner_w, body_h)

	var bx := _studio_body_rect.position.x + M.SP_8
	var bw := _studio_body_rect.size.x - M.SP_16 - 8.0
	var cy := _studio_body_rect.position.y + M.SP_8 - _studio_scroll
	var total_h := 16.0
	var row_h := M.H_KEY_SM

	var studio_hint_rect := Rect2()
	var studio_hint_label := ""

	if _studio_tab == "box":
		if _studio_title_input != null:
			_place_studio_input(_studio_title_input, Rect2(bx + 68.0, cy, maxf(80.0, bw - 68.0), row_h))
		cy += row_h + M.SP_4
		total_h += row_h + M.SP_4

		if _studio_summary_input != null:
			_place_studio_input(_studio_summary_input, Rect2(bx + 68.0, cy, maxf(80.0, bw - 68.0), row_h))
		cy += row_h + M.SP_8
		total_h += row_h + M.SP_8

		# 3-tier License buttons (locked to allow_remix in remix mode!)
		var lw := floorf((bw - 68.0 - M.SP_4 * 2.0) / 3.0)
		for li in range(Schema.LICENSES.size()):
			var lic_id := String(Schema.LICENSES[li])
			var lr := Rect2(bx + 68.0 + float(li) * (lw + M.SP_4), cy, lw, row_h)
			_register_studio_hit("studio_lic_%s" % lic_id, lr, {"license": lic_id})
		cy += row_h + M.SP_8
		total_h += row_h + M.SP_8

		# Game selector + Add Game
		var games: Array = _draft_box.get("games", []) as Array if _draft_box.get("games") is Array else []
		var g_cnt := games.size()
		var gx := bx
		for gi in range(mini(g_cnt, 4)):
			var gr := Rect2(gx, cy, 74.0, row_h)
			_register_studio_hit("studio_game_%d" % gi, gr, {"idx": gi})
			gx += 78.0
		var add_g_r := Rect2(minf(gx, bx + bw - 64.0), cy, 64.0, row_h)
		_register_studio_hit("studio_add_game", add_g_r)
		cy += row_h + M.SP_4
		total_h += row_h + M.SP_4

		if _studio_game_name_input != null:
			_place_studio_input(_studio_game_name_input, Rect2(bx + 68.0, cy, maxf(80.0, bw - 68.0), row_h))
		cy += row_h + M.SP_4
		total_h += row_h + M.SP_4

		if _studio_manual_input != null:
			_place_studio_input(_studio_manual_input, Rect2(bx + 68.0, cy, maxf(80.0, bw - 68.0), row_h))
		cy += row_h + M.SP_8
		total_h += row_h + M.SP_8 + 24.0

	elif _studio_tab == "board":
		var board_w := floorf((bw - M.SP_4) * 0.5)
		_register_studio_hit("studio_board_kind", Rect2(bx, cy, board_w, row_h))
		_register_studio_hit("studio_add_stop", Rect2(bx + board_w + M.SP_4, cy, bw - board_w - M.SP_4, row_h))
		cy += row_h + M.SP_4
		total_h += row_h + M.SP_4

		# Terrain tag selector (caption + cycle key) + boolean switch toggle
		var t_left := floorf((bw - M.SP_8) * 0.52)
		_register_studio_hit("studio_terrain_cycle", Rect2(bx + STUDIO_CAPTION_W, cy, maxf(48.0, t_left - STUDIO_CAPTION_W), row_h))
		_register_studio_hit("studio_terrain_block", Rect2(bx + t_left + M.SP_8, cy, bw - t_left - M.SP_8, row_h))
		cy += row_h + M.SP_4
		total_h += row_h + M.SP_4

		# Terrain gameplay stats: move_cost +/- and on_enter score +/-
		var half_w := floorf((bw - M.SP_8) * 0.5)
		_register_studio_hit("studio_terrain_cost_minus", Rect2(bx + half_w - 56.0, cy, 26.0, row_h))
		_register_studio_hit("studio_terrain_cost_plus", Rect2(bx + half_w - 26.0, cy, 26.0, row_h))
		_register_studio_hit("studio_terrain_enter_minus", Rect2(bx + bw - 56.0, cy, 26.0, row_h))
		_register_studio_hit("studio_terrain_enter_plus", Rect2(bx + bw - 26.0, cy, 26.0, row_h))
		cy += row_h + M.SP_4
		total_h += row_h + M.SP_4

		# 3D Woodcraft sketch selector (caption + cycle key) + place / remove miniature instance
		var sk_w1 := floorf(bw * 0.44)
		var sk_w2 := floorf(bw * 0.30)
		_register_studio_hit("studio_sketch_cycle", Rect2(bx + STUDIO_CAPTION_W, cy, maxf(48.0, sk_w1 - STUDIO_CAPTION_W), row_h))
		_register_studio_hit("studio_place_sketch", Rect2(bx + sk_w1 + M.SP_4, cy, sk_w2, row_h))
		_register_studio_hit("studio_remove_sketch", Rect2(bx + sk_w1 + sk_w2 + M.SP_8, cy, bw - sk_w1 - sk_w2 - M.SP_8, row_h))
		cy += row_h + M.SP_8
		total_h += row_h + M.SP_8

		var board_d: Dictionary = _draft_box.get("board", {}) as Dictionary if _draft_box.get("board") is Dictionary else {}
		var stops: Array = board_d.get("stops", []) as Array if board_d.get("stops") is Array else []
		for si in range(stops.size()):
			_register_studio_hit("studio_select_stop_%d" % si, Rect2(bx, cy, bw - 96.0, row_h), {"idx": si})
			_register_studio_hit("studio_stop_tag_%d" % si, Rect2(bx + bw - 92.0, cy, 92.0, row_h), {"idx": si})
			cy += row_h + M.SP_4
			total_h += row_h + M.SP_4

	elif _studio_tab == "kit":
		var sw3 := floorf((bw - M.SP_4 * 2.0) / 3.0)
		var kit_sub_gap := M.SP_4 if _studio_body_rect.size.y < 165.0 else M.SP_8
		_register_studio_hit("kit_sub_piece", Rect2(bx, cy, sw3, row_h))
		_register_studio_hit("kit_sub_card", Rect2(bx + sw3 + M.SP_4, cy, sw3, row_h))
		_register_studio_hit("kit_sub_dice", Rect2(bx + (sw3 + M.SP_4) * 2.0, cy, bw - (sw3 + M.SP_4) * 2.0, row_h))
		cy += row_h + kit_sub_gap
		total_h += row_h + kit_sub_gap

		var kit: Dictionary = _draft_box.get("shared_kit", {}) as Dictionary if _draft_box.get("shared_kit") is Dictionary else {}
		if _studio_kit_subtab == "dice":
			var dice_arr: Array = kit.get("dice_templates", []) as Array if kit.get("dice_templates") is Array else []
			if not dice_arr.is_empty():
				var d0 := dice_arr[0] as Dictionary
				var faces: Array = d0.get("faces", []) as Array if d0.get("faces") is Array else []
				var dm := _studio_dice_bar_metrics()
				var pre_h := float(dm["hdr_h"]) + float(dm["bar_h"]) + float(dm["bar_gap"])
				cy += pre_h
				total_h += pre_h
				for fi in range(faces.size()):
					_register_studio_hit("die_w_minus_%d" % fi, Rect2(bx + bw - 52.0, cy, 24.0, row_h), {"face_idx": fi})
					_register_studio_hit("die_w_plus_%d" % fi, Rect2(bx + bw - 24.0, cy, 24.0, row_h), {"face_idx": fi})
					cy += row_h + M.SP_4
					total_h += row_h + M.SP_4
				if not faces.is_empty():
					total_h = maxf(0.0, total_h - M.SP_8)
		elif _studio_kit_subtab == "card":
			var cards_a: Array = kit.get("card_templates", []) as Array if kit.get("card_templates") is Array else []
			_register_studio_hit("kit_add_card", Rect2(bx, cy, 88.0, row_h))
			cy += row_h + M.SP_4
			total_h += row_h + M.SP_4
			if not cards_a.is_empty():
				_studio_selected_card_idx = clampi(_studio_selected_card_idx, 0, cards_a.size() - 1)
				# Selected card editor: target kind + deck qty +/-
				var half_c := floorf((bw - M.SP_8) * 0.5)
				_register_studio_hit("kit_card_sel_target", Rect2(bx, cy, half_c, row_h))
				_register_studio_hit("kit_card_deck_minus", Rect2(bx + bw - 56.0, cy, 26.0, row_h))
				_register_studio_hit("kit_card_deck_plus", Rect2(bx + bw - 26.0, cy, 26.0, row_h))
				cy += row_h + M.SP_4
				total_h += row_h + M.SP_4
				# Selected card effect: op cycle + param cycle + val +/-
				var ew1 := floorf((bw - 64.0) * 0.52)
				var ew2 := bw - 64.0 - ew1 - M.SP_4
				_register_studio_hit("kit_card_eff_op", Rect2(bx, cy, ew1, row_h))
				_register_studio_hit("kit_card_eff_param", Rect2(bx + ew1 + M.SP_4, cy, ew2, row_h))
				_register_studio_hit("kit_card_eff_minus", Rect2(bx + bw - 56.0, cy, 26.0, row_h))
				_register_studio_hit("kit_card_eff_plus", Rect2(bx + bw - 26.0, cy, 26.0, row_h))
				cy += row_h + M.SP_8
				total_h += row_h + M.SP_8
			for ci in range(cards_a.size()):
				_register_studio_hit("kit_select_card_%d" % ci, Rect2(bx, cy, bw - 86.0, row_h), {"idx": ci})
				_register_studio_hit("kit_card_target_%d" % ci, Rect2(bx + bw - 82.0, cy, 82.0, row_h), {"idx": ci})
				cy += row_h + M.SP_4
				total_h += row_h + M.SP_4
		else:
			var pieces_a: Array = kit.get("piece_templates", []) as Array if kit.get("piece_templates") is Array else []
			_register_studio_hit("kit_add_piece", Rect2(bx, cy, 88.0, row_h))
			cy += row_h + M.SP_4
			total_h += row_h + M.SP_4
			if not pieces_a.is_empty():
				_studio_selected_piece_idx = clampi(_studio_selected_piece_idx, 0, pieces_a.size() - 1)
				var sel_p := pieces_a[_studio_selected_piece_idx] as Dictionary
				var has_sk := sel_p.get("skills") is Array and not (sel_p["skills"] as Array).is_empty()
				var half_p := floorf((bw - M.SP_8) * 0.5)
				_register_studio_hit("kit_piece_stam_minus", Rect2(bx + half_p - 56.0, cy, 26.0, row_h))
				_register_studio_hit("kit_piece_stam_plus", Rect2(bx + half_p - 26.0, cy, 26.0, row_h))
				_register_studio_hit("kit_piece_skill_%d" % _studio_selected_piece_idx, Rect2(bx + half_p + M.SP_8, cy, bw - half_p - M.SP_8, row_h), {"idx": _studio_selected_piece_idx})
				cy += row_h + M.SP_4
				total_h += row_h + M.SP_4
				if has_sk:
					# Skill cost & cooldown
					_register_studio_hit("kit_skill_cost_minus", Rect2(bx + half_p - 56.0, cy, 26.0, row_h))
					_register_studio_hit("kit_skill_cost_plus", Rect2(bx + half_p - 26.0, cy, 26.0, row_h))
					_register_studio_hit("kit_skill_cd_minus", Rect2(bx + bw - 56.0, cy, 26.0, row_h))
					_register_studio_hit("kit_skill_cd_plus", Rect2(bx + bw - 26.0, cy, 26.0, row_h))
					cy += row_h + M.SP_4
					total_h += row_h + M.SP_4
					# Skill effect op + param + val +/-
					var sw1 := floorf((bw - 64.0) * 0.52)
					var sw2 := bw - 64.0 - sw1 - M.SP_4
					_register_studio_hit("kit_skill_eff_op", Rect2(bx, cy, sw1, row_h))
					_register_studio_hit("kit_skill_eff_param", Rect2(bx + sw1 + M.SP_4, cy, sw2, row_h))
					_register_studio_hit("kit_skill_eff_minus", Rect2(bx + bw - 56.0, cy, 26.0, row_h))
					_register_studio_hit("kit_skill_eff_plus", Rect2(bx + bw - 26.0, cy, 26.0, row_h))
					cy += row_h + M.SP_8
					total_h += row_h + M.SP_8
			for pi in range(pieces_a.size()):
				_register_studio_hit("kit_select_piece_%d" % pi, Rect2(bx, cy, bw, row_h), {"idx": pi})
				cy += row_h + M.SP_4
				total_h += row_h + M.SP_4

	elif _studio_tab == "rules":
		# Declarative Rule Composer: Caption + Cycle Keys + Commit
		var rem_w := bw - STUDIO_CAPTION_W
		var add_w := clampf(floorf(rem_w * 0.36), 96.0, 148.0)
		var ev_w := rem_w - add_w - M.SP_4
		_register_studio_hit("rule_ev_cycle", Rect2(bx + STUDIO_CAPTION_W, cy, ev_w, row_h))
		_register_studio_hit("studio_add_rule", Rect2(bx + STUDIO_CAPTION_W + ev_w + M.SP_4, cy, add_w, row_h))
		cy += row_h + M.SP_4
		total_h += row_h + M.SP_4

		var step_total := 60.0 # 4px gap + 26px minus + 4px gap + 26px plus
		var pair_w := rem_w - step_total
		var rc_w1 := floorf((pair_w - M.SP_4) * 0.52)
		var rc_w2 := pair_w - M.SP_4 - rc_w1
		_register_studio_hit("rule_cond_cycle", Rect2(bx + STUDIO_CAPTION_W, cy, rc_w1, row_h))
		_register_studio_hit("rule_cond_param", Rect2(bx + STUDIO_CAPTION_W + rc_w1 + M.SP_4, cy, rc_w2, row_h))
		_register_studio_hit("rule_cond_minus", Rect2(bx + bw - 56.0, cy, 26.0, row_h))
		_register_studio_hit("rule_cond_plus", Rect2(bx + bw - 26.0, cy, 26.0, row_h))
		cy += row_h + M.SP_4
		total_h += row_h + M.SP_4

		_register_studio_hit("rule_act_cycle", Rect2(bx + STUDIO_CAPTION_W, cy, rc_w1, row_h))
		_register_studio_hit("rule_act_param", Rect2(bx + STUDIO_CAPTION_W + rc_w1 + M.SP_4, cy, rc_w2, row_h))
		_register_studio_hit("rule_act_minus", Rect2(bx + bw - 56.0, cy, 26.0, row_h))
		_register_studio_hit("rule_act_plus", Rect2(bx + bw - 26.0, cy, 26.0, row_h))
		cy += row_h + M.SP_8
		total_h += row_h + M.SP_8

		var gd := _get_studio_active_game()
		var rules: Array = gd.get("rules", []) as Array if gd.get("rules") is Array else []
		var edit_x := bx + bw - STUDIO_RULE_ICON_W * 2.0 - M.SP_4
		var del_x := bx + bw - STUDIO_RULE_ICON_W
		for ri in range(rules.size()):
			_register_studio_hit("studio_edit_rule_%d" % ri, Rect2(edit_x, cy, STUDIO_RULE_ICON_W, row_h), {"idx": ri})
			_register_studio_hit("studio_del_rule_%d" % ri, Rect2(del_x, cy, STUDIO_RULE_ICON_W, row_h), {"idx": ri})
			cy += row_h + M.SP_4
			total_h += row_h + M.SP_4

	_studio_max = maxf(0.0, total_h - _studio_body_rect.size.y)
	_studio_scroll = clampf(_studio_scroll, 0.0, _studio_max)
	_studio_sb.configure(Rect2(_studio_body_rect.end.x - 6.0, _studio_body_rect.position.y + 4.0, 4.0, _studio_body_rect.size.y - 8.0), maxf(_studio_body_rect.size.y, total_h), _studio_body_rect.size.y, _studio_scroll, _studio_max)


func _resolve_take_pocket_availability() -> Dictionary:
	if _selected_box_id.is_empty():
		return {"can_take": false, "label": "收入口袋"}
	if pocket_availability_provider.is_valid():
		var res_v: Variant = pocket_availability_provider.call(_selected_box_id)
		if res_v is Dictionary:
			return res_v as Dictionary
	var perms := _compute_effective_permissions(_selected_box_assembled, _selected_box_meta)
	var ownership := String(_selected_box_meta.get("ownership", ""))
	var is_allowed := bool(perms.get("can_edit", false)) or bool(perms.get("can_copy", false)) or ownership == "builtin"
	return {"can_take": is_allowed, "label": "收入口袋"}


func _register_studio_hit(key: String, r: Rect2, payload: Dictionary = {}) -> void:
	if _studio_row_visible(r.position.y, r.size.y):
		_register_hit(key, r, payload)


func _studio_row_visible(y: float, height: float) -> bool:
	return y >= _studio_body_rect.position.y and y + height <= _studio_body_rect.end.y


func _studio_dice_bar_metrics() -> Dictionary:
	var ultra_tight := _studio_body_rect.size.y < 165.0
	var tight := _studio_body_rect.size.y < 190.0
	return {
		"hdr_h": 14.0 if ultra_tight else (15.0 if tight else 18.0),
		"bar_h": 14.0 if ultra_tight else (16.0 if tight else 20.0),
		"bar_gap": 3.0 if ultra_tight else (5.0 if tight else 8.0),
	}


func _ensure_studio_terrain_def(tag: String) -> Dictionary:
	var gd := _get_studio_active_game()
	if gd.is_empty():
		return {}
	var tdefs: Dictionary = gd.get("terrain_defs", {}) as Dictionary if gd.get("terrain_defs") is Dictionary else {}
	if not tdefs.has(tag) or not (tdefs[tag] is Dictionary):
		tdefs[tag] = {
			"label": String(TERRAIN_TAG_LABELS.get(tag, tag)),
			"move_cost": 1,
			"blocked": (tag == "high_tide_closed"),
		}
	gd["terrain_defs"] = tdefs
	return tdefs[tag] as Dictionary


func _get_studio_terrain_enter_score(tag: String) -> int:
	var td := _ensure_studio_terrain_def(tag)
	var effs: Array = td.get("on_enter_effects", []) as Array if td.get("on_enter_effects") is Array else []
	for ev in effs:
		if ev is Dictionary and String((ev as Dictionary).get("op", "")) == "add_score":
			return int((ev as Dictionary).get("delta", 0))
	return 0


func _set_studio_terrain_enter_score(tag: String, delta: int) -> void:
	var td := _ensure_studio_terrain_def(tag)
	var clamped := clampi(delta, -3, 5)
	if clamped == 0:
		td.erase("on_enter_effects")
	else:
		td["on_enter_effects"] = [{"op": "add_score", "delta": clamped}]


func _get_studio_woodcraft_sketches() -> Array:
	if ugc_registry != null and ugc_registry.has_method("list_woodcraft_sketches"):
		var raw_v: Variant = ugc_registry.call("list_woodcraft_sketches")
		if raw_v is Array:
			return raw_v as Array
	return []


func _place_studio_sketch_instance() -> bool:
	var sks := _get_studio_woodcraft_sketches()
	if sks.is_empty() or not (_draft_box.get("board") is Dictionary):
		_studio_error = "木作草图册暂无已存草图"
		return false
	_studio_selected_sketch_idx = posmod(_studio_selected_sketch_idx, sks.size())
	var src_sk := sks[_studio_selected_sketch_idx] as Dictionary
	var bd := _draft_box["board"] as Dictionary
	var in_sk: Dictionary = bd.get("inline_sketches", {}) as Dictionary if bd.get("inline_sketches") is Dictionary else {}
	var src_id := String(src_sk.get("id", "sk_%d" % _studio_selected_sketch_idx)).strip_edges()
	var sk_key := "wc_%s" % src_id
	if not in_sk.has(sk_key):
		in_sk[sk_key] = {
			"name": String(src_sk.get("name", "木作微缩")),
			"dim": 12 if int(src_sk.get("dim", 12)) == 12 else 8,
			"mount_mode": String(src_sk.get("mount_mode", "ground")),
			"rle": String(src_sk.get("rle", "")),
		}
	bd["inline_sketches"] = in_sk
	var in_insts: Array = bd.get("inline_instances", []) as Array if bd.get("inline_instances") is Array else []
	if in_insts.size() >= Schema.MAX_LAYOUT_INSTANCES:
		_studio_error = "棋盘立体组件实例数已达上限"
		return false
	var stops: Array = bd.get("stops", []) as Array if bd.get("stops") is Array else []
	var at_pos: Array = [4.0, 0.3, 4.0]
	if not stops.is_empty():
		var sidx := clampi(_studio_selected_stop_idx, 0, stops.size() - 1)
		var sp_v: Variant = (stops[sidx] as Dictionary).get("pos", [4.0, 0.3, 4.0])
		if sp_v is Array and (sp_v as Array).size() >= 3:
			at_pos = [float((sp_v as Array)[0]), float((sp_v as Array)[1]), float((sp_v as Array)[2])]
	in_insts.append({
		"id": sk_key,
		"at": at_pos,
		"cell_size": 1.0,
		"yaw": 0.0,
	})
	bd["inline_instances"] = in_insts
	bd["kind"] = "voxel_3d"
	_studio_error = ""
	return true


func _remove_last_studio_sketch_instance() -> bool:
	if not (_draft_box.get("board") is Dictionary):
		return false
	var bd := _draft_box["board"] as Dictionary
	var in_insts: Array = bd.get("inline_instances", []) as Array if bd.get("inline_instances") is Array else []
	if in_insts.is_empty():
		return false
	in_insts.pop_back()
	bd["inline_instances"] = in_insts
	return true


func _ensure_primary_deck_cards_array() -> Array:
	var gd := _get_studio_active_game()
	if gd.is_empty():
		return []
	var setup: Dictionary = gd.get("initial_setup", {}) as Dictionary if gd.get("initial_setup") is Dictionary else {}
	var decks: Array = setup.get("decks", []) as Array if setup.get("decks") is Array else []
	if decks.is_empty():
		decks.append({"deck_id": "main", "shuffle": true, "cards": []})
		setup["deal_from_deck"] = "main"
	var d0 := decks[0] as Dictionary
	if not (d0.get("cards") is Array):
		d0["cards"] = []
	decks[0] = d0
	setup["decks"] = decks
	gd["initial_setup"] = setup
	return d0["cards"] as Array


func _get_card_deck_qty(card_id: String) -> int:
	var deck_cards := _ensure_primary_deck_cards_array()
	for cv in deck_cards:
		if cv is Dictionary and String((cv as Dictionary).get("template_id", "")) == card_id:
			return int((cv as Dictionary).get("qty", 0))
	return 0


func _set_card_deck_qty(card_id: String, qty: int) -> void:
	var deck_cards := _ensure_primary_deck_cards_array()
	var clean_q := clampi(qty, 0, 20)
	for i in range(deck_cards.size()):
		if deck_cards[i] is Dictionary and String((deck_cards[i] as Dictionary).get("template_id", "")) == card_id:
			if clean_q <= 0:
				deck_cards.remove_at(i)
			else:
				(deck_cards[i] as Dictionary)["qty"] = clean_q
			return
	if clean_q > 0:
		deck_cards.append({"template_id": card_id, "qty": clean_q})


func _studio_die_id_and_faces() -> Dictionary:
	var kit: Dictionary = _draft_box.get("shared_kit", {}) as Dictionary if _draft_box.get("shared_kit") is Dictionary else {}
	var dice_a: Array = kit.get("dice_templates", []) as Array if kit.get("dice_templates") is Array else []
	if dice_a.is_empty() or not (dice_a[0] is Dictionary):
		return {"die_id": "custom_die", "face_ids": PackedStringArray(["f_calm"]), "face_labels": {"f_calm": "首面"}}
	var d0 := dice_a[0] as Dictionary
	var fids := PackedStringArray()
	var flabels: Dictionary = {}
	for fv in (d0.get("faces", []) as Array):
		if fv is Dictionary:
			var fid := String((fv as Dictionary).get("id", ""))
			if not fid.is_empty():
				fids.append(fid)
				flabels[fid] = String((fv as Dictionary).get("label", fid))
	if fids.is_empty():
		fids.append("f_calm")
		flabels["f_calm"] = "首面"
	return {"die_id": String(d0.get("id", "custom_die")), "face_ids": fids, "face_labels": flabels}


func _build_effect_dict(op: String, param: String, val: int, target_kind: String = "none", is_skill: bool = false) -> Dictionary:
	var die_info := _studio_die_id_and_faces()
	var fids: PackedStringArray = die_info["face_ids"] as PackedStringArray
	var first_face := String(fids[0]) if not fids.is_empty() else "f_calm"
	match op:
		"add_score":
			return {"op": "add_score", "seat": "$target" if target_kind == "player" else "$actor", "delta": val if val != 0 else 1}
		"add_piece_attr":
			return {"op": "add_piece_attr", "piece": "$target" if target_kind == "piece" else "$piece", "attr": "stamina", "delta": val if val != 0 else 1, "min": 0}
		"add_stop_tag":
			var tag_a := param if STUDIO_TERRAIN_TAGS.has(param) else "beacon"
			var st_ref := "$target" if target_kind == "stop" else "$stop"
			return {"op": "add_stop_tag", "stop_id": st_ref, "tag": tag_a}
		"remove_stop_tag":
			var tag_r := param if STUDIO_TERRAIN_TAGS.has(param) else "high_tide_closed"
			var st_ref2 := "$target" if target_kind == "stop" else "$stop"
			return {"op": "remove_stop_tag", "stop_id": st_ref2, "tag": tag_r}
		"set_dice_mod":
			var fid := param if fids.has(param) else first_face
			return {"op": "set_dice_mod", "die_id": String(die_info["die_id"]), "face_id": fid, "delta": float(val if val != 0 else 2), "expires": "roll", "source": "skill" if is_skill else "card"}
		"draw_card":
			return {"op": "draw_card", "seat": "$actor", "count": clampi(maxi(1, val), 1, 3)}
		"discard_card":
			return {"op": "discard_card", "seat": "$target" if target_kind == "player" else "$next", "count": clampi(maxi(1, val), 1, 2)}
		"add_var":
			var vk := param if not param.strip_edges().is_empty() else "progress"
			return {"op": "add_var", "key": vk, "delta": val if val != 0 else 1}
		"skip_next_turn":
			return {"op": "skip_next_turn", "seat": "$next"}
		"emit_public_notice":
			return {"op": "emit_public_notice", "text": "自制规则触发生效！"}
		"declare_winner":
			return {"op": "declare_winner", "seat": "$actor", "reason": "达成自制胜利条件"}
		_:
			return {"op": "add_score", "seat": "$actor", "delta": 1}


func _effect_param_label(eff: Dictionary) -> String:
	var op := String(eff.get("op", "add_score"))
	match op:
		"add_stop_tag", "remove_stop_tag":
			var t := String(eff.get("tag", "beacon"))
			return String(TERRAIN_TAG_LABELS.get(t, t))
		"set_dice_mod":
			var die_info := _studio_die_id_and_faces()
			var flabels: Dictionary = die_info["face_labels"] as Dictionary
			var fid := String(eff.get("face_id", ""))
			return String(flabels.get(fid, fid))
		"add_piece_attr":
			return "体力"
		"add_var":
			return String(eff.get("key", "progress"))
		"draw_card", "discard_card":
			return "%d张" % maxi(1, int(eff.get("count", 1)))
		"add_score":
			return "%+d分" % int(eff.get("delta", 1))
		_:
			return String(RULE_ACTION_LABELS.get(op, op))


func _effect_numeric_value(eff: Dictionary) -> int:
	var op := String(eff.get("op", "add_score"))
	if op in ["draw_card", "discard_card"]:
		return int(eff.get("count", 1))
	return int(roundf(float(eff.get("delta", 1))))


func _describe_effect_zh(eff: Dictionary) -> String:
	var op := String(eff.get("op", "add_score"))
	match op:
		"add_score": return "分数 %+d" % int(eff.get("delta", 1))
		"add_piece_attr": return "棋子体力 %+d" % int(eff.get("delta", 1))
		"add_stop_tag": return "添地形标「%s」" % String(TERRAIN_TAG_LABELS.get(String(eff.get("tag", "")), String(eff.get("tag", ""))))
		"remove_stop_tag": return "去地形标「%s」" % String(TERRAIN_TAG_LABELS.get(String(eff.get("tag", "")), String(eff.get("tag", ""))))
		"set_dice_mod": return "骰面「%s」权重 %+d" % [_effect_param_label(eff), int(roundf(float(eff.get("delta", 2))))]
		"draw_card": return "摸 %d 张牌" % maxi(1, int(eff.get("count", 1)))
		"discard_card": return "令对手弃 %d 张牌" % maxi(1, int(eff.get("count", 1)))
		"add_var": return "局势 %+d" % int(eff.get("delta", 1))
		"skip_next_turn": return "跳过下回合"
		"emit_public_notice": return "发局面提示"
		"declare_winner": return "宣布获胜"
		_: return String(RULE_ACTION_LABELS.get(op, op))


func _cycle_effect_param(eff: Dictionary, target_kind: String, is_skill: bool) -> Dictionary:
	var op := String(eff.get("op", "add_score"))
	var val := _effect_numeric_value(eff)
	if op in ["add_stop_tag", "remove_stop_tag"]:
		var cur_t := String(eff.get("tag", "beacon"))
		var idx := STUDIO_TERRAIN_TAGS.find(cur_t)
		var next_t := String(STUDIO_TERRAIN_TAGS[(idx + 1) % STUDIO_TERRAIN_TAGS.size()])
		return _build_effect_dict(op, next_t, val, target_kind, is_skill)
	if op == "set_dice_mod":
		var die_info := _studio_die_id_and_faces()
		var fids: PackedStringArray = die_info["face_ids"] as PackedStringArray
		var idx2 := fids.find(String(eff.get("face_id", "")))
		var next_f := String(fids[(idx2 + 1) % maxi(1, fids.size())])
		return _build_effect_dict(op, next_f, val, target_kind, is_skill)
	return eff


func _adjust_effect_value(eff: Dictionary, step: int, target_kind: String, is_skill: bool) -> Dictionary:
	var op := String(eff.get("op", "add_score"))
	var cur_v := _effect_numeric_value(eff)
	var nv := clampi(cur_v + step, -5, 10)
	if op in ["draw_card", "discard_card"]:
		nv = clampi(cur_v + step, 1, 3)
	elif nv == 0:
		nv = 1 if step >= 0 else -1
	var param := String(eff.get("tag", eff.get("face_id", eff.get("key", ""))))
	return _build_effect_dict(op, param, nv, target_kind, is_skill)


func _update_card_front_text(cd: Dictionary) -> void:
	var effs: Array = cd.get("effects", []) as Array if cd.get("effects") is Array else []
	if effs.is_empty() or not (effs[0] is Dictionary):
		cd["front_text"] = "无额外效果"
		return
	cd["front_text"] = _describe_effect_zh(effs[0] as Dictionary)


func _build_rule_cond_from_composer() -> Array:
	match _rule_draft_cond_op:
		"none":
			return []
		"stop_has_tag":
			var t := _rule_draft_cond_param if STUDIO_TERRAIN_TAGS.has(_rule_draft_cond_param) else "beacon"
			return [{"op": "stop_has_tag", "stop_id": "$stop", "tag": t}]
		"piece_attr_cmp":
			return [{"op": "piece_attr_cmp", "piece": "$piece", "attr": "stamina", "cmp": _rule_draft_cond_cmp, "value": _rule_draft_cond_val}]
		"score_cmp":
			return [{"op": "score_cmp", "seat": "$actor", "cmp": _rule_draft_cond_cmp, "value": _rule_draft_cond_val}]
		"var_cmp":
			return [{"op": "var_cmp", "key": "goal", "cmp": _rule_draft_cond_cmp, "value": _rule_draft_cond_val}]
		"dice_face_is":
			var die_info := _studio_die_id_and_faces()
			var fids: PackedStringArray = die_info["face_ids"] as PackedStringArray
			var fid := _rule_draft_cond_param if fids.has(_rule_draft_cond_param) else String(fids[0])
			return [{"op": "dice_face_is", "die_id": String(die_info["die_id"]), "face_id": fid}]
		"world_weather_is":
			var w := _rule_draft_cond_param if WEATHER_VALUES.has(_rule_draft_cond_param) else "rain"
			return [{"op": "world_weather_is", "value": w}]
		"world_tide_is":
			var ti := _rule_draft_cond_param if TIDE_VALUES.has(_rule_draft_cond_param) else "high"
			return [{"op": "world_tide_is", "value": ti}]
		"hand_count_cmp":
			return [{"op": "hand_count_cmp", "seat": "$actor", "cmp": _rule_draft_cond_cmp, "value": maxi(0, _rule_draft_cond_val)}]
		_:
			return []


func _build_rule_action_from_composer() -> Array:
	var eff := _build_effect_dict(_rule_draft_act_op, _rule_draft_act_param, _rule_draft_act_val, "none", false)
	if _rule_draft_act_op in ["add_stop_tag", "remove_stop_tag"]:
		var stops: Array = (_draft_box.get("board", {}) as Dictionary).get("stops", []) as Array if _draft_box.get("board") is Dictionary else []
		if not stops.is_empty():
			var sidx := clampi(_studio_selected_stop_idx, 0, stops.size() - 1)
			var is_world_ev := _rule_draft_event.begins_with("world_") or _rule_draft_event in ["game_start", "turn_start"]
			eff["stop_id"] = String((stops[sidx] as Dictionary).get("id", "stop_01")) if is_world_ev else "$stop"
	return [eff]


func _load_rule_into_composer(rule_idx: int) -> void:
	var gd := _get_studio_active_game()
	var ra: Array = gd.get("rules", []) as Array if gd.get("rules") is Array else []
	if rule_idx < 0 or rule_idx >= ra.size():
		return
	var rd := ra[rule_idx] as Dictionary
	_studio_editing_rule_idx = rule_idx
	_rule_draft_event = String(rd.get("event", "stop_enter"))
	var conds: Array = rd.get("cond", []) as Array if rd.get("cond") is Array else []
	if conds.is_empty() or not (conds[0] is Dictionary):
		_rule_draft_cond_op = "none"
	else:
		var c0 := conds[0] as Dictionary
		_rule_draft_cond_op = String(c0.get("op", "none"))
		_rule_draft_cond_cmp = String(c0.get("cmp", ">="))
		if c0.has("tag"):
			_rule_draft_cond_param = String(c0["tag"])
		elif c0.has("face_id"):
			_rule_draft_cond_param = String(c0["face_id"])
		elif c0.has("value") and c0["value"] is String:
			_rule_draft_cond_param = String(c0["value"])
		if c0.has("value") and (c0["value"] is int or c0["value"] is float):
			_rule_draft_cond_val = int(c0["value"])
	var acts: Array = rd.get("actions", []) as Array if rd.get("actions") is Array else []
	if not acts.is_empty() and acts[0] is Dictionary:
		var a0 := acts[0] as Dictionary
		_rule_draft_act_op = String(a0.get("op", "add_score"))
		_rule_draft_act_param = String(a0.get("tag", a0.get("face_id", a0.get("key", "beacon"))))
		_rule_draft_act_val = _effect_numeric_value(a0)


func _commit_rule_from_composer() -> Dictionary:
	var gd := _get_studio_active_game()
	if gd.is_empty():
		return {"ok": false}
	var ra: Array = gd.get("rules", []) as Array if gd.get("rules") is Array else []
	var rule_rec := {
		"id": "r_custom_%d" % (Time.get_ticks_usec() % 100000),
		"event": _rule_draft_event,
		"priority": 10,
		"cond": _build_rule_cond_from_composer(),
		"actions": _build_rule_action_from_composer(),
	}
	if _studio_editing_rule_idx >= 0 and _studio_editing_rule_idx < ra.size():
		rule_rec["id"] = String((ra[_studio_editing_rule_idx] as Dictionary).get("id", rule_rec["id"]))
		ra[_studio_editing_rule_idx] = rule_rec
		_studio_editing_rule_idx = -1
	else:
		if ra.size() >= Schema.MAX_RULES_PER_GAME:
			_studio_error = "当前玩法规则数量已达上限"
			return {"ok": false}
		ra.append(rule_rec)
	gd["rules"] = ra
	_studio_error = ""
	return {"ok": true, "rule": rule_rec}


func _summarize_rule_zh(rd: Dictionary) -> String:
	var ev_s := String(RULE_EVENT_LABELS.get(String(rd.get("event", "")), "事件"))
	var conds: Array = rd.get("cond", []) as Array if rd.get("cond") is Array else []
	var cond_s := "任意"
	if not conds.is_empty() and conds[0] is Dictionary:
		var c0 := conds[0] as Dictionary
		var cop := String(c0.get("op", ""))
		if cop == "stop_has_tag":
			cond_s = "含%s" % String(TERRAIN_TAG_LABELS.get(String(c0.get("tag", "")), String(c0.get("tag", ""))))
		elif cop == "world_weather_is":
			cond_s = "天气%s" % String(WEATHER_LABELS.get(String(c0.get("value", "")), String(c0.get("value", ""))))
		elif cop == "world_tide_is":
			cond_s = "%s" % String(TIDE_LABELS.get(String(c0.get("value", "")), String(c0.get("value", ""))))
		elif cop == "dice_face_is":
			cond_s = "骰=%s" % String(c0.get("face_id", ""))
		else:
			cond_s = "%s%s%s" % [String(RULE_COND_LABELS.get(cop, cop)), String(c0.get("cmp", "")), str(c0.get("value", ""))]
	var acts: Array = rd.get("actions", []) as Array if rd.get("actions") is Array else []
	var act_s := _describe_effect_zh(acts[0] as Dictionary) if (not acts.is_empty() and acts[0] is Dictionary) else "无动作"
	return "当%s·%s→%s" % [ev_s, cond_s, act_s]


func _composer_cond_param_label() -> String:
	match _rule_draft_cond_op:
		"stop_has_tag": return String(TERRAIN_TAG_LABELS.get(_rule_draft_cond_param, _rule_draft_cond_param))
		"world_weather_is": return String(WEATHER_LABELS.get(_rule_draft_cond_param, _rule_draft_cond_param))
		"world_tide_is": return String(TIDE_LABELS.get(_rule_draft_cond_param, _rule_draft_cond_param))
		"dice_face_is":
			var di := _studio_die_id_and_faces()
			var fl: Dictionary = di["face_labels"] as Dictionary
			return String(fl.get(_rule_draft_cond_param, _rule_draft_cond_param))
		"piece_attr_cmp", "score_cmp", "var_cmp", "hand_count_cmp":
			return "%s%d" % [_rule_draft_cond_cmp, _rule_draft_cond_val]
		_: return "—"


func _composer_act_param_label() -> String:
	var eff := _build_effect_dict(_rule_draft_act_op, _rule_draft_act_param, _rule_draft_act_val, "none", false)
	return _effect_param_label(eff)


func _place_studio_input(le: LineEdit, r: Rect2) -> void:
	if _studio_row_visible(r.position.y, r.size.y):
		le.visible = true
		le.position = r.position
		le.size = r.size
	else:
		le.visible = false


func get_layout_audit() -> Array[String]:
	## Self-audit ensuring zero overflow & zero overlap at any viewport size (540x360..1320x828).
	_compute_layout()
	var violations: Array[String] = []
	var vp := Rect2(Vector2.ZERO, size)
	if not _panel_rect.has_area():
		violations.append("empty_panel_rect")
		return violations
	if _panel_rect.position.x < -0.5 or _panel_rect.position.y < -0.5 or _panel_rect.end.x > vp.end.x + 0.5 or _panel_rect.end.y > vp.end.y + 0.5:
		violations.append("panel_overflow:%s_vp_%s" % [str(_panel_rect), str(size)])
	for k in _hit_rects.keys():
		var r: Rect2 = _hit_rects[k] as Rect2
		if r.position.x < _panel_rect.position.x - 1.0 or r.position.y < _panel_rect.position.y - 1.0 or r.end.x > _panel_rect.end.x + 1.0 or r.end.y > _panel_rect.end.y + 1.0:
			violations.append("control_overflow:%s:%s" % [String(k), str(r)])
	if screen_mode == "play" and _board_rect.intersects(_dock_rect):
		violations.append("board_dock_overlap")
	if screen_mode == "lobby" and _lobby_list_rect.intersects(_lobby_detail_rect):
		violations.append("lobby_columns_overlap")
	return violations


func _active_game_uses_answer_input() -> bool:
	var box_d: Dictionary = _playtest_box_clone if (_is_playtest_session and not _playtest_box_clone.is_empty()) else _selected_box_assembled
	if box_d.is_empty():
		return false
	var games_v: Variant = box_d.get("games", [])
	if not (games_v is Array):
		return false
	var cur_gid := String(_active_view.get("game_id", _selected_game_id)).strip_edges()
	var cur_gnm := String(_active_view.get("game_name", "")).strip_edges()
	var matched_any := false
	for gv in (games_v as Array):
		if not (gv is Dictionary):
			continue
		var gd := gv as Dictionary
		if not cur_gid.is_empty() and String(gd.get("game_id", "")) != cur_gid:
			continue
		if cur_gid.is_empty() and not cur_gnm.is_empty() and String(gd.get("name", "")) != cur_gnm:
			continue
		matched_any = true
		var rules_v: Variant = gd.get("rules", [])
		if rules_v is Array:
			for rv in (rules_v as Array):
				if rv is Dictionary:
					var rd := rv as Dictionary
					var ev_s := String(rd.get("event", rd.get("on", rd.get("trigger", "")))).strip_edges()
					if ev_s in ["table_answer_submitted", "answer_submitted"]:
						return true
	if not matched_any:
		for gv2 in (games_v as Array):
			if gv2 is Dictionary and (gv2 as Dictionary).get("rules") is Array:
				for rv2 in ((gv2 as Dictionary)["rules"] as Array):
					if rv2 is Dictionary:
						var rd2 := rv2 as Dictionary
						var ev2 := String(rd2.get("event", rd2.get("on", rd2.get("trigger", "")))).strip_edges()
						if ev2 in ["table_answer_submitted", "answer_submitted"]:
							return true
	return false


func _input(event: InputEvent) -> void:
	if not is_open or not visible or not _show_manual_sheet:
		return
	if event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo and ke.keycode == KEY_ESCAPE:
			_show_manual_sheet = false
			_compute_layout()
			queue_redraw()
			get_viewport().set_input_as_handled()


# ==============================================================================
# Input Handling
# ==============================================================================
func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return

	# Scrollbar drag handling first (manual overlay takes priority when visible!)
	if _show_manual_sheet:
		var sb_m := _manual_sb.handle_event(event, Vector2.ZERO, _manual_scroll, _manual_max)
		if bool(sb_m.get("consumed", false)):
			_manual_scroll = float(sb_m["scroll"])
			_compute_layout()
			queue_redraw()
			accept_event()
			return
		if bool(sb_m.get("redraw", false)):
			queue_redraw()
	if screen_mode == "lobby":
		var sb_r := _lobby_list_sb.handle_event(event, Vector2.ZERO, _lobby_list_scroll, _lobby_list_max)
		if bool(sb_r.get("consumed", false)):
			_lobby_list_scroll = float(sb_r["scroll"])
			_compute_layout()
			queue_redraw()
			accept_event()
			return
	elif screen_mode == "play" and not _show_manual_sheet:
		var sb_d := _dock_sb.handle_event(event, Vector2.ZERO, _dock_scroll, _dock_max)
		if bool(sb_d.get("consumed", false)):
			_dock_scroll = float(sb_d["scroll"])
			_compute_layout()
			queue_redraw()
			accept_event()
			return
	elif screen_mode == "studio":
		var sb_s := _studio_sb.handle_event(event, Vector2.ZERO, _studio_scroll, _studio_max)
		if bool(sb_s.get("consumed", false)):
			_studio_scroll = float(sb_s["scroll"])
			_compute_layout()
			queue_redraw()
			accept_event()
			return

	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _kstate.update(self, mm, _hit_rects):
			queue_redraw()
		IsleScrollbarDragScript.apply_cursor(self, [_manual_sb, _lobby_list_sb, _dock_sb, _studio_sb])
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		var mp := mb.position
		if _kstate.update(self, mb, _hit_rects):
			queue_redraw()
		if mb.pressed and (mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN):
			var delta_s := -24.0 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 24.0
			if _show_manual_sheet and _manual_rect.has_point(mp):
				_manual_scroll = clampf(_manual_scroll + delta_s, 0.0, _manual_max)
				_compute_layout()
				queue_redraw()
				accept_event()
				return
			if screen_mode == "lobby" and _lobby_list_rect.has_point(mp):
				_lobby_list_scroll = clampf(_lobby_list_scroll + delta_s, 0.0, _lobby_list_max)
				_compute_layout()
				queue_redraw()
				accept_event()
				return
			if screen_mode == "play" and _dock_rect.has_point(mp):
				_dock_scroll = clampf(_dock_scroll + delta_s, 0.0, _dock_max)
				_compute_layout()
				queue_redraw()
				accept_event()
				return
			if screen_mode == "studio" and _studio_body_rect.has_point(mp):
				_studio_scroll = clampf(_studio_scroll + delta_s, 0.0, _studio_max)
				_compute_layout()
				queue_redraw()
				accept_event()
				return
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			if not _panel_rect.has_point(mp):
				if _show_manual_sheet:
					_show_manual_sheet = false
					_compute_layout()
					queue_redraw()
				else:
					close_modal()
				accept_event()
				return
			_handle_click(mp)
			accept_event()


func _handle_click(mp: Vector2) -> void:
	if _show_manual_sheet:
		if _hit_rects.has("close_manual") and (_hit_rects["close_manual"] as Rect2).has_point(mp):
			_show_manual_sheet = false
			_compute_layout()
			queue_redraw()
		elif not _manual_rect.has_point(mp):
			_show_manual_sheet = false
			_compute_layout()
			queue_redraw()
		return

	var hit_key := ""
	for k in _hit_rects.keys():
		if (_hit_rects[k] as Rect2).has_point(mp):
			hit_key = String(k)
			break
	if hit_key.is_empty():
		return

	var payload: Dictionary = _hit_payloads.get(hit_key, {}) as Dictionary
	match hit_key:
		"close_modal", "hide_window":
			close_modal()
		"toggle_manual":
			_show_manual_sheet = not _show_manual_sheet
			if _show_manual_sheet:
				_manual_scroll = 0.0
			_compute_layout()
			queue_redraw()
		"leave_or_end_playtest":
			if _is_playtest_session:
				_exit_playtest_back_to_studio()
			else:
				leave_table_requested.emit(_active_table_id)
				_active_table_id = ""
				_active_view.clear()
				open_lobby(_selected_box_id)
		"new_box":
			open_studio("new")
		"mode_rules":
			_selected_play_mode = "rules"
			_compute_layout()
			queue_redraw()
		"mode_free":
			_selected_play_mode = "free"
			_compute_layout()
			queue_redraw()
		"cam_cycle":
			if board_stage != null:
				board_stage.rotation_offset = 0.0
				board_stage.zoom_factor = 1.0
				board_stage.cycle_view_preset()
		"open_or_resume":
			var cancel_lob_tid := String(payload.get("cancel_lobby_tid", "")).strip_edges()
			if not cancel_lob_tid.is_empty():
				leave_table_requested.emit(cancel_lob_tid)
				_active_table_id = ""
				_active_view.clear()
				_is_remote_harbor_table = false
				_compute_layout()
				queue_redraw()
			elif bool(payload.get("has_active", false)) and not _active_table_id.is_empty() and not _active_view.is_empty():
				open_play_table(_active_table_id, _active_view, _selected_box_assembled, _is_remote_harbor_table)
			else:
				open_table_requested.emit({
					"box_id": _selected_box_id,
					"game_id": _selected_game_id,
					"play_mode": _selected_play_mode,
					"venue": current_venue,
				})
		"start_lobby_match":
			var st_tid := String(payload.get("table_id", _active_table_id))
			if not st_tid.is_empty():
				start_match_requested.emit(st_tid)
		"take_pocket":
			if not _selected_box_id.is_empty():
				box_take_to_pocket_requested.emit(_selected_box_id)
				_compute_layout()
				queue_redraw()
		"spectate_first":
			if not _room_tables.is_empty():
				join_table_requested.emit(String(_room_tables[0].get("table_id", "")), "spectator")
		"copy_box":
			if not _selected_box_id.is_empty():
				box_copy_requested.emit(_selected_box_id)
		"edit_box":
			open_studio("edit", _selected_box_id)
		"remix_box":
			open_studio("remix", _selected_box_id)
		"cam_reset":
			if board_stage != null:
				board_stage.reset_camera()
		"cancel_target":
			_pending_action_kind = ""
			_pending_card_uid = ""
			_pending_card_target_kind = "none"
			_selected_piece_uid = ""
			_status_banner = ""
			_sync_board_highlights()
			_compute_layout()
			queue_redraw()
		"quick_draw":
			var op_dr := "free_draw_card" if String(_active_view.get("play_mode", "rules")) == "free" else "draw_card"
			_dispatch_game_action({"op": op_dr})
		"quick_roll":
			var dice_m: Dictionary = _active_view.get("dice", {}) as Dictionary if _active_view.get("dice") is Dictionary else {}
			var dks := dice_m.keys()
			dks.sort()
			if not dks.is_empty():
				var op_rl := "free_roll_dice" if String(_active_view.get("play_mode", "rules")) == "free" else "roll_dice"
				_dispatch_game_action({"op": op_rl, "die_id": String(dks[0])})
		"quick_end_turn":
			var op_et := "free_next_turn" if String(_active_view.get("play_mode", "rules")) == "free" else "end_turn"
			_dispatch_game_action({"op": op_et})
		"submit_answer":
			_submit_answer_from_input()
		"studio_back":
			open_lobby(_selected_box_id)
		"studio_playtest_free":
			_launch_studio_playtest("free")
		"studio_playtest_rules":
			_launch_studio_playtest("rules")
		"studio_save":
			_commit_studio_save()
		"studio_add_game":
			var games_a: Array = _draft_box.get("games", []) as Array if _draft_box.get("games") is Array else []
			if games_a.size() < Schema.MAX_GAMES_PER_BOX:
				var ng_idx := games_a.size() + 1
				var tmpl_g: Dictionary = (games_a[0] as Dictionary).duplicate(true) if not games_a.is_empty() else {}
				tmpl_g["game_id"] = "game_%d" % ng_idx
				tmpl_g["name"] = "玩法 %d" % ng_idx
				games_a.append(tmpl_g)
				_draft_box["games"] = games_a
				_studio_game_idx = games_a.size() - 1
				_sync_studio_inputs_from_draft()
				_compute_layout()
				queue_redraw()
		"studio_board_kind":
			if _draft_box.get("board") is Dictionary:
				var board := _draft_box["board"] as Dictionary
				board["kind"] = "flat" if board.get("kind") == "voxel_3d" else "voxel_3d"
				queue_redraw()
		"studio_terrain_cycle":
			var ti_c := STUDIO_TERRAIN_TAGS.find(_studio_selected_terrain_tag)
			_studio_selected_terrain_tag = String(STUDIO_TERRAIN_TAGS[(ti_c + 1) % STUDIO_TERRAIN_TAGS.size()])
			_ensure_studio_terrain_def(_studio_selected_terrain_tag)
			queue_redraw()
		"studio_terrain_block":
			var td_b := _ensure_studio_terrain_def(_studio_selected_terrain_tag)
			td_b["blocked"] = not bool(td_b.get("blocked", false))
			queue_redraw()
		"studio_terrain_cost_minus":
			var td_cm := _ensure_studio_terrain_def(_studio_selected_terrain_tag)
			td_cm["move_cost"] = clampi(int(td_cm.get("move_cost", 1)) - 1, 0, 5)
			queue_redraw()
		"studio_terrain_cost_plus":
			var td_cp := _ensure_studio_terrain_def(_studio_selected_terrain_tag)
			td_cp["move_cost"] = clampi(int(td_cp.get("move_cost", 1)) + 1, 0, 5)
			queue_redraw()
		"studio_terrain_enter_minus":
			_set_studio_terrain_enter_score(_studio_selected_terrain_tag, _get_studio_terrain_enter_score(_studio_selected_terrain_tag) - 1)
			queue_redraw()
		"studio_terrain_enter_plus":
			_set_studio_terrain_enter_score(_studio_selected_terrain_tag, _get_studio_terrain_enter_score(_studio_selected_terrain_tag) + 1)
			queue_redraw()
		"studio_sketch_cycle":
			var sks_c := _get_studio_woodcraft_sketches()
			if not sks_c.is_empty():
				_studio_selected_sketch_idx = (_studio_selected_sketch_idx + 1) % sks_c.size()
				_studio_error = ""
			else:
				_studio_error = "木作草图册暂无已存草图"
			queue_redraw()
		"studio_place_sketch":
			_place_studio_sketch_instance()
			queue_redraw()
		"studio_remove_sketch":
			_remove_last_studio_sketch_instance()
			queue_redraw()
		"studio_add_stop":
			if _draft_box.get("board") is Dictionary:
				var bd := _draft_box["board"] as Dictionary
				var st_a: Array = bd.get("stops", []) as Array if bd.get("stops") is Array else []
				if st_a.size() < Schema.MAX_STOPS:
					var ni := st_a.size() + 1
					var prev_id := String((st_a[-1] as Dictionary).get("id", "stop_01")) if not st_a.is_empty() else ""
					var sid_new := "stop_%02d" % ni
					st_a.append({
						"id": sid_new,
						"name": "新格位%d" % ni,
						"pos": [2.0 + float(ni % 5) * 1.4, 0.3, 2.0 + float(ni / 5) * 1.4],
						"level": 1,
						"neighbours": [prev_id] if not prev_id.is_empty() else [],
						"default_terrain_tags": [_studio_selected_terrain_tag],
					})
					if not prev_id.is_empty():
						((st_a[-2] as Dictionary)["neighbours"] as Array).append(sid_new)
					bd["stops"] = st_a
					_studio_selected_stop_idx = st_a.size() - 1
					_compute_layout()
					queue_redraw()
		"kit_sub_piece":
			_studio_kit_subtab = "piece"
			_studio_scroll = 0.0
			_compute_layout()
			queue_redraw()
		"kit_sub_card":
			_studio_kit_subtab = "card"
			_studio_scroll = 0.0
			_compute_layout()
			queue_redraw()
		"kit_sub_dice":
			_studio_kit_subtab = "dice"
			_studio_scroll = 0.0
			_compute_layout()
			queue_redraw()
		"kit_add_card":
			var kit_c := _draft_box.get("shared_kit", {}) as Dictionary
			var ca: Array = kit_c.get("card_templates", []) as Array
			if ca.size() < Schema.MAX_CARD_TEMPLATES:
				var ci_n := ca.size() + 1
				var new_cid := "card_new_%d" % ci_n
				var new_card := {
					"id": new_cid,
					"name": "自制牌 %d" % ci_n,
					"front_text": "分数 +1",
					"back_label": "自制牌",
					"color_hex": "#EFE7D6",
					"tags": ["action"],
					"target_kind": "none",
					"cost": {},
					"cond": [],
					"effects": [{"op": "add_score", "seat": "$actor", "delta": 1}],
				}
				ca.append(new_card)
				kit_c["card_templates"] = ca
				_studio_selected_card_idx = ca.size() - 1
				# Automatically insert new card into active game's primary deck (qty=2) so it can be drawn & played!
				_set_card_deck_qty(new_cid, 2)
				_compute_layout()
				queue_redraw()
		"kit_card_sel_target":
			var cards_t: Array = (_draft_box.get("shared_kit", {}) as Dictionary).get("card_templates", []) as Array
			if not cards_t.is_empty():
				var cd_t := cards_t[clampi(_studio_selected_card_idx, 0, cards_t.size() - 1)] as Dictionary
				var cycle_t: PackedStringArray = PackedStringArray(["none", "stop", "piece", "player"])
				var next_tk: String = String(cycle_t[(cycle_t.find(String(cd_t.get("target_kind", "none"))) + 1) % cycle_t.size()])
				cd_t["target_kind"] = next_tk
				var effs_t: Array = cd_t.get("effects", []) as Array if cd_t.get("effects") is Array else []
				if not effs_t.is_empty() and effs_t[0] is Dictionary:
					var e0 := effs_t[0] as Dictionary
					var cur_op := String(e0.get("op", "add_score"))
					var cur_p := String(e0.get("tag", e0.get("face_id", "beacon")))
					effs_t[0] = _build_effect_dict(cur_op, cur_p, _effect_numeric_value(e0), next_tk, false)
					cd_t["effects"] = effs_t
				_update_card_front_text(cd_t)
				queue_redraw()
		"kit_card_deck_minus", "kit_card_deck_plus":
			var cards_q: Array = (_draft_box.get("shared_kit", {}) as Dictionary).get("card_templates", []) as Array
			if not cards_q.is_empty():
				var cd_q := cards_q[clampi(_studio_selected_card_idx, 0, cards_q.size() - 1)] as Dictionary
				var cid_q := String(cd_q.get("id", ""))
				var step_q := -1 if hit_key == "kit_card_deck_minus" else 1
				_set_card_deck_qty(cid_q, _get_card_deck_qty(cid_q) + step_q)
				queue_redraw()
		"kit_card_eff_op", "kit_card_eff_param", "kit_card_eff_minus", "kit_card_eff_plus":
			var cards_e: Array = (_draft_box.get("shared_kit", {}) as Dictionary).get("card_templates", []) as Array
			if not cards_e.is_empty():
				var cd_e := cards_e[clampi(_studio_selected_card_idx, 0, cards_e.size() - 1)] as Dictionary
				var tk_e := String(cd_e.get("target_kind", "none"))
				var effs_e: Array = cd_e.get("effects", []) as Array if cd_e.get("effects") is Array else []
				var cur_eff: Dictionary = (effs_e[0] as Dictionary) if (not effs_e.is_empty() and effs_e[0] is Dictionary) else {"op": "add_score", "seat": "$actor", "delta": 1}
				if hit_key == "kit_card_eff_op":
					var oi := CARD_EFFECT_OPS.find(String(cur_eff.get("op", "add_score")))
					var next_op := String(CARD_EFFECT_OPS[(oi + 1) % CARD_EFFECT_OPS.size()])
					cur_eff = _build_effect_dict(next_op, _studio_selected_terrain_tag, 2 if next_op == "set_dice_mod" else 1, tk_e, false)
				elif hit_key == "kit_card_eff_param":
					cur_eff = _cycle_effect_param(cur_eff, tk_e, false)
				else:
					var st_e := -1 if hit_key == "kit_card_eff_minus" else 1
					cur_eff = _adjust_effect_value(cur_eff, st_e, tk_e, false)
				cd_e["effects"] = [cur_eff]
				_update_card_front_text(cd_e)
				queue_redraw()
		"kit_add_piece":
			var kit_p := _draft_box.get("shared_kit", {}) as Dictionary
			var pa: Array = kit_p.get("piece_templates", []) as Array
			if pa.size() < Schema.MAX_PIECE_TEMPLATES:
				var pi_n := pa.size() + 1
				pa.append({
					"id": "piece_new_%d" % pi_n,
					"name": "新棋子 %d" % pi_n,
					"color_hex": "#4E8EC2",
					"icon": "piece",
					"base_attrs": {"stamina": 2},
					"skills": [
						{"id": "sk_custom_%d" % pi_n, "name": "自制技能", "trigger": "active", "cooldown": 1, "cost": {"stamina": 1}, "cond": [], "effects": [{"op": "add_score", "seat": "$actor", "delta": 1}]},
					],
				})
				kit_p["piece_templates"] = pa
				_studio_selected_piece_idx = pa.size() - 1
				_compute_layout()
				queue_redraw()
		"kit_piece_stam_minus", "kit_piece_stam_plus":
			var pieces_st: Array = (_draft_box.get("shared_kit", {}) as Dictionary).get("piece_templates", []) as Array
			if not pieces_st.is_empty():
				var pd_s := pieces_st[clampi(_studio_selected_piece_idx, 0, pieces_st.size() - 1)] as Dictionary
				var ba: Dictionary = pd_s.get("base_attrs", {}) as Dictionary if pd_s.get("base_attrs") is Dictionary else {}
				var step_s := -1 if hit_key == "kit_piece_stam_minus" else 1
				ba["stamina"] = clampi(int(ba.get("stamina", 2)) + step_s, 0, 9)
				pd_s["base_attrs"] = ba
				queue_redraw()
		"kit_skill_cost_minus", "kit_skill_cost_plus", "kit_skill_cd_minus", "kit_skill_cd_plus", "kit_skill_eff_op", "kit_skill_eff_param", "kit_skill_eff_minus", "kit_skill_eff_plus":
			var pieces_sk: Array = (_draft_box.get("shared_kit", {}) as Dictionary).get("piece_templates", []) as Array
			if not pieces_sk.is_empty():
				var pd_k := pieces_sk[clampi(_studio_selected_piece_idx, 0, pieces_sk.size() - 1)] as Dictionary
				var sks_k: Array = pd_k.get("skills", []) as Array if pd_k.get("skills") is Array else []
				if not sks_k.is_empty() and sks_k[0] is Dictionary:
					var sk0 := sks_k[0] as Dictionary
					if hit_key == "kit_skill_cost_minus" or hit_key == "kit_skill_cost_plus":
						var c_d: Dictionary = sk0.get("cost", {}) as Dictionary if sk0.get("cost") is Dictionary else {}
						var nv_c := clampi(int(c_d.get("stamina", 0)) + (-1 if hit_key == "kit_skill_cost_minus" else 1), 0, 5)
						if nv_c <= 0:
							c_d.erase("stamina")
						else:
							c_d["stamina"] = nv_c
						sk0["cost"] = c_d
					elif hit_key == "kit_skill_cd_minus" or hit_key == "kit_skill_cd_plus":
						sk0["cooldown"] = clampi(int(sk0.get("cooldown", 1)) + (-1 if hit_key == "kit_skill_cd_minus" else 1), 0, 5)
					else:
						var s_effs: Array = sk0.get("effects", []) as Array if sk0.get("effects") is Array else []
						var cur_se: Dictionary = (s_effs[0] as Dictionary) if (not s_effs.is_empty() and s_effs[0] is Dictionary) else {"op": "add_score", "seat": "$actor", "delta": 1}
						if hit_key == "kit_skill_eff_op":
							var soi := SKILL_EFFECT_OPS.find(String(cur_se.get("op", "add_score")))
							var next_sop := String(SKILL_EFFECT_OPS[(soi + 1) % SKILL_EFFECT_OPS.size()])
							cur_se = _build_effect_dict(next_sop, _studio_selected_terrain_tag, 2 if next_sop == "set_dice_mod" else 1, "none", true)
						elif hit_key == "kit_skill_eff_param":
							cur_se = _cycle_effect_param(cur_se, "none", true)
						else:
							cur_se = _adjust_effect_value(cur_se, -1 if hit_key == "kit_skill_eff_minus" else 1, "none", true)
						sk0["effects"] = [cur_se]
					queue_redraw()
		"rule_ev_cycle":
			var ev_i := STUDIO_RULE_EVENTS.find(_rule_draft_event)
			_rule_draft_event = String(STUDIO_RULE_EVENTS[(ev_i + 1) % STUDIO_RULE_EVENTS.size()])
			queue_redraw()
		"rule_cond_cycle":
			var co_i := STUDIO_RULE_COND_OPS.find(_rule_draft_cond_op)
			_rule_draft_cond_op = String(STUDIO_RULE_COND_OPS[(co_i + 1) % STUDIO_RULE_COND_OPS.size()])
			if _rule_draft_cond_op == "stop_has_tag" and not STUDIO_TERRAIN_TAGS.has(_rule_draft_cond_param):
				_rule_draft_cond_param = _studio_selected_terrain_tag
			elif _rule_draft_cond_op == "world_weather_is":
				_rule_draft_cond_param = "rain"
			elif _rule_draft_cond_op == "world_tide_is":
				_rule_draft_cond_param = "high"
			elif _rule_draft_cond_op == "dice_face_is":
				var di_r := _studio_die_id_and_faces()
				_rule_draft_cond_param = String((di_r["face_ids"] as PackedStringArray)[0])
			queue_redraw()
		"rule_cond_param":
			if _rule_draft_cond_op == "stop_has_tag":
				var ti_r := STUDIO_TERRAIN_TAGS.find(_rule_draft_cond_param)
				_rule_draft_cond_param = String(STUDIO_TERRAIN_TAGS[(ti_r + 1) % STUDIO_TERRAIN_TAGS.size()])
			elif _rule_draft_cond_op == "world_weather_is":
				var wi_r := WEATHER_VALUES.find(_rule_draft_cond_param)
				_rule_draft_cond_param = String(WEATHER_VALUES[(wi_r + 1) % WEATHER_VALUES.size()])
			elif _rule_draft_cond_op == "world_tide_is":
				var tdi_r := TIDE_VALUES.find(_rule_draft_cond_param)
				_rule_draft_cond_param = String(TIDE_VALUES[(tdi_r + 1) % TIDE_VALUES.size()])
			elif _rule_draft_cond_op == "dice_face_is":
				var di_p := _studio_die_id_and_faces()
				var fids_p: PackedStringArray = di_p["face_ids"] as PackedStringArray
				var fi_p := fids_p.find(_rule_draft_cond_param)
				_rule_draft_cond_param = String(fids_p[(fi_p + 1) % maxi(1, fids_p.size())])
			else:
				var cmp_i := STUDIO_CMP_OPS.find(_rule_draft_cond_cmp)
				_rule_draft_cond_cmp = String(STUDIO_CMP_OPS[(cmp_i + 1) % STUDIO_CMP_OPS.size()])
			queue_redraw()
		"rule_cond_minus", "rule_cond_plus":
			_rule_draft_cond_val = clampi(_rule_draft_cond_val + (-1 if hit_key == "rule_cond_minus" else 1), 0, 20)
			queue_redraw()
		"rule_act_cycle":
			var ao_i := STUDIO_RULE_ACTION_OPS.find(_rule_draft_act_op)
			_rule_draft_act_op = String(STUDIO_RULE_ACTION_OPS[(ao_i + 1) % STUDIO_RULE_ACTION_OPS.size()])
			if _rule_draft_act_op in ["add_stop_tag", "remove_stop_tag"]:
				_rule_draft_act_param = _studio_selected_terrain_tag
			elif _rule_draft_act_op == "set_dice_mod":
				var di_a := _studio_die_id_and_faces()
				_rule_draft_act_param = String((di_a["face_ids"] as PackedStringArray)[0])
			elif _rule_draft_act_op == "add_var":
				_rule_draft_act_param = "goal"
			queue_redraw()
		"rule_act_param":
			if _rule_draft_act_op in ["add_stop_tag", "remove_stop_tag"]:
				var ti_a := STUDIO_TERRAIN_TAGS.find(_rule_draft_act_param)
				_rule_draft_act_param = String(STUDIO_TERRAIN_TAGS[(ti_a + 1) % STUDIO_TERRAIN_TAGS.size()])
			elif _rule_draft_act_op == "set_dice_mod":
				var di_a2 := _studio_die_id_and_faces()
				var fids_a2: PackedStringArray = di_a2["face_ids"] as PackedStringArray
				var fi_a2 := fids_a2.find(_rule_draft_act_param)
				_rule_draft_act_param = String(fids_a2[(fi_a2 + 1) % maxi(1, fids_a2.size())])
			queue_redraw()
		"rule_act_minus", "rule_act_plus":
			var nv_a := clampi(_rule_draft_act_val + (-1 if hit_key == "rule_act_minus" else 1), -5, 10)
			if nv_a == 0:
				nv_a = 1 if hit_key == "rule_act_plus" else -1
			_rule_draft_act_val = nv_a
			queue_redraw()
		"studio_add_rule":
			_commit_rule_from_composer()
			_compute_layout()
			queue_redraw()
		_:
			_handle_dynamic_hit(hit_key, payload)


func _handle_dynamic_hit(hit_key: String, payload: Dictionary) -> void:
	if hit_key.begins_with("box_"):
		_selected_box_id = String(payload.get("box_id", ""))
		_load_selected_box_details()
		_compute_layout()
		queue_redraw()
	elif hit_key.begins_with("room_tbl_"):
		var tid := String(payload.get("table_id", ""))
		if not tid.is_empty():
			join_table_requested.emit(tid, "player")
	elif hit_key.begins_with("pick_game_"):
		_selected_game_id = String(payload.get("game_id", ""))
		queue_redraw()
	elif hit_key.begins_with("invite_peer_"):
		var target_id := String(payload.get("id", ""))
		var target_nm := String(payload.get("name", target_id))
		invite_peer_requested.emit(_active_table_id, target_id, target_nm)
	elif hit_key.begins_with("cam_view_"):
		if board_stage != null:
			board_stage.set_view_preset(int(payload.get("idx", 0)))
	elif hit_key.begins_with("dock_tab_"):
		_play_dock_tab = String(payload.get("id", "hand"))
		_dock_scroll = 0.0
		_compute_layout()
		queue_redraw()
	elif hit_key.begins_with("skill_"):
		_dispatch_game_action({
			"op": "use_skill",
			"piece_uid": String(payload.get("piece_uid", "")),
			"skill_id": String(payload.get("skill_id", "")),
		})
	elif hit_key.begins_with("hand_card_"):
		var cuid := String(payload.get("card_uid", ""))
		var tk := String(payload.get("target_kind", "none"))
		var mode := String(_active_view.get("play_mode", "rules"))
		if mode == "free":
			_dispatch_game_action({"op": "free_play_card", "card_uid": cuid, "face_up": true})
		elif tk == "none" or tk.is_empty():
			_dispatch_game_action({"op": "play_card", "card_uid": cuid})
		else:
			_pending_action_kind = "play_card"
			_pending_card_uid = cuid
			_pending_card_target_kind = tk
			_status_banner = "《%s》· 选择%s" % [
				String(payload.get("name", "")),
				"落子位" if tk == "stop" else ("棋子" if tk == "piece" else "席位"),
			]
			_sync_board_highlights()
			_compute_layout()
			queue_redraw()
	elif hit_key.begins_with("target_player_"):
		var t_sid := String(payload.get("seat_id", ""))
		if _pending_action_kind == "play_card" and not _pending_card_uid.is_empty():
			_dispatch_game_action({"op": "play_card", "card_uid": _pending_card_uid, "target_id": t_sid})
	elif hit_key.begins_with("roll_die_"):
		var did := String(payload.get("die_id", ""))
		var op_r := "free_roll_dice" if String(_active_view.get("play_mode", "rules")) == "free" else "roll_dice"
		_dispatch_game_action({"op": op_r, "die_id": did})
	elif hit_key.begins_with("free_op_"):
		var fid := String(payload.get("id", ""))
		match fid:
			"free_move":
				_status_banner = "选择棋子与目标格位"
				queue_redraw()
			"free_draw":
				_dispatch_game_action({"op": "free_draw_card"})
			"free_reveal":
				var h_arr: Array = _active_view.get("my_hand", []) as Array if _active_view.get("my_hand") is Array else []
				if not h_arr.is_empty():
					_dispatch_game_action({"op": "free_reveal_card", "card_uid": String((h_arr[0] as Dictionary).get("card_uid", ""))})
				else:
					_status_banner = "手牌为空，请先摸牌"
					queue_redraw()
			"free_shuffle":
				_dispatch_game_action({"op": "free_shuffle_deck"})
			"free_roll":
				var dm: Dictionary = _active_view.get("dice", {}) as Dictionary if _active_view.get("dice") is Dictionary else {}
				if not dm.is_empty():
					_dispatch_game_action({"op": "free_roll_dice", "die_id": String(dm.keys()[0])})
			"free_tag":
				_pending_action_kind = "free_toggle_tag"
				_status_banner = "选择格位切换涨潮标记"
				_sync_board_highlights()
				queue_redraw()
			"free_score_plus":
				_dispatch_game_action({"op": "free_add_score", "delta": 1})
			"free_score_minus":
				_dispatch_game_action({"op": "free_add_score", "delta": -1})
			"free_next":
				_dispatch_game_action({"op": "free_next_turn"})
	elif hit_key.begins_with("studio_tab_"):
		_studio_tab = String(payload.get("id", "box"))
		_studio_scroll = 0.0
		_compute_layout()
		queue_redraw()
	elif hit_key.begins_with("studio_lic_"):
		if _studio_mode == "remix":
			_studio_error = "二创作品固定继承「允许二创」许可"
		else:
			_draft_box["license"] = String(payload.get("license", "allow_remix"))
			_studio_error = ""
		queue_redraw()
	elif hit_key.begins_with("studio_game_"):
		_studio_game_idx = int(payload.get("idx", 0))
		_sync_studio_inputs_from_draft()
		_compute_layout()
		queue_redraw()
	elif hit_key.begins_with("studio_select_stop_"):
		_studio_selected_stop_idx = int(payload.get("idx", 0))
		queue_redraw()
	elif hit_key.begins_with("studio_stop_tag_"):
		var si := int(payload.get("idx", 0))
		var stops: Array = (_draft_box.get("board", {}) as Dictionary).get("stops", []) as Array
		if si >= 0 and si < stops.size():
			_studio_selected_stop_idx = si
			var sd := stops[si] as Dictionary
			var tags: Array = sd.get("default_terrain_tags", []) as Array if sd.get("default_terrain_tags") is Array else []
			if tags.has(_studio_selected_terrain_tag):
				tags.erase(_studio_selected_terrain_tag)
			else:
				tags.append(_studio_selected_terrain_tag)
			sd["default_terrain_tags"] = tags
			_ensure_studio_terrain_def(_studio_selected_terrain_tag)
			queue_redraw()
	elif hit_key.begins_with("die_w_minus_") or hit_key.begins_with("die_w_plus_"):
		var fi := int(payload.get("face_idx", 0))
		var delta_w := -1.0 if hit_key.begins_with("die_w_minus_") else 1.0
		var dice_a: Array = (_draft_box.get("shared_kit", {}) as Dictionary).get("dice_templates", []) as Array
		if not dice_a.is_empty():
			var faces: Array = (dice_a[0] as Dictionary).get("faces", []) as Array
			if fi >= 0 and fi < faces.size():
				var fd := faces[fi] as Dictionary
				var cur_w := float(fd.get("weight", 1.0))
				if delta_w < 0.0 and cur_w <= 0.001:
					return
				fd["weight"] = maxf(0.0, cur_w + delta_w)
				var eff := Schema.compute_effective_dice(dice_a[0] as Dictionary, [])
				_studio_error = "" if bool(eff.get("ok", false)) else "骰面总权重不能为 0，保存已拦截"
				queue_redraw()
	elif hit_key.begins_with("kit_select_card_"):
		_studio_selected_card_idx = int(payload.get("idx", 0))
		_compute_layout()
		queue_redraw()
	elif hit_key.begins_with("kit_card_target_"):
		var ci := int(payload.get("idx", 0))
		var cards_a: Array = (_draft_box.get("shared_kit", {}) as Dictionary).get("card_templates", []) as Array
		if ci >= 0 and ci < cards_a.size():
			_studio_selected_card_idx = ci
			var cd := cards_a[ci] as Dictionary
			var cycle: PackedStringArray = PackedStringArray(["none", "stop", "piece", "player"])
			var cur_i := cycle.find(String(cd.get("target_kind", "none")))
			var next_tk: String = String(cycle[(cur_i + 1) % cycle.size()])
			cd["target_kind"] = next_tk
			var effs_c: Array = cd.get("effects", []) as Array if cd.get("effects") is Array else []
			if not effs_c.is_empty() and effs_c[0] is Dictionary:
				var e0 := effs_c[0] as Dictionary
				effs_c[0] = _build_effect_dict(String(e0.get("op", "add_score")), String(e0.get("tag", e0.get("face_id", "beacon"))), _effect_numeric_value(e0), next_tk, false)
				cd["effects"] = effs_c
			_update_card_front_text(cd)
			queue_redraw()
	elif hit_key.begins_with("kit_select_piece_"):
		_studio_selected_piece_idx = int(payload.get("idx", 0))
		_compute_layout()
		queue_redraw()
	elif hit_key.begins_with("kit_piece_skill_"):
		var pi := int(payload.get("idx", 0))
		var pieces_a: Array = (_draft_box.get("shared_kit", {}) as Dictionary).get("piece_templates", []) as Array
		if pi >= 0 and pi < pieces_a.size():
			_studio_selected_piece_idx = pi
			var pd := pieces_a[pi] as Dictionary
			var sks: Array = pd.get("skills", []) as Array if pd.get("skills") is Array else []
			if sks.is_empty():
				sks.append({"id": "sk_boost", "name": "顺风借帆", "trigger": "active", "cooldown": 1, "cost": {"stamina": 1}, "cond": [], "effects": [{"op": "add_score", "seat": "$actor", "delta": 1}]})
			else:
				sks.clear()
			pd["skills"] = sks
			_compute_layout()
			queue_redraw()
	elif hit_key.begins_with("studio_edit_rule_"):
		_load_rule_into_composer(int(payload.get("idx", 0)))
		queue_redraw()
	elif hit_key.begins_with("studio_del_rule_"):
		var ri := int(payload.get("idx", 0))
		var gd_d := _get_studio_active_game()
		var ra_d: Array = gd_d.get("rules", []) as Array if gd_d.get("rules") is Array else []
		if ri >= 0 and ri < ra_d.size():
			ra_d.remove_at(ri)
			gd_d["rules"] = ra_d
			if _studio_editing_rule_idx == ri:
				_studio_editing_rule_idx = -1
			elif _studio_editing_rule_idx > ri:
				_studio_editing_rule_idx -= 1
			_compute_layout()
			queue_redraw()


# ==============================================================================
# Drawing (MaiBot Millennium Hardware Craft, Zpix >= 12px, Zero Pure Black)
# ==============================================================================
func _draw() -> void:
	if not is_open:
		return
	var f := M.get_body_font()
	if f == null:
		return
	draw_rect(Rect2(Vector2.ZERO, size), M.COL_BACKDROP, true)
	M.draw_chassis(self, _panel_rect, true, M.COL_PANEL)

	if screen_mode == "play":
		_draw_play_screen(f)
	elif screen_mode == "studio":
		_draw_studio_screen(f)
	else:
		_draw_lobby_screen(f)


func _draw_btn(key: String, label: String, tone: String = "normal", icon_name: String = "") -> void:
	if not _hit_rects.has(key):
		return
	var r: Rect2 = _hit_rects[key] as Rect2
	var is_locked := (tone == "locked")
	var pressed := (not is_locked) and _kstate.is_pressed(key)
	var hovered := (not is_locked) and _kstate.is_hovered(key)
	var use_icon := not icon_name.is_empty() and (label.is_empty() or (16.0 + M.measure_text_px(label, 12) <= r.size.x - 10.0))
	if not use_icon:
		var face := M.draw_keycap(self, r, tone, pressed, hovered)
		var f := M.get_body_font()
		if f != null:
			var col := M.COL_INK_DEEP
			if tone in ["mint", "on"]:
				col = M.COL_ON_INK
			elif tone in ["coral", "hot"]:
				col = M.COL_HOT_INK
			elif tone == "danger":
				col = Color("#FFF9F2")
			elif is_locked:
				col = M.COL_SCREEN_DIM
			M.draw_text(self, f, Vector2(face.position.x + 2.0, M.text_baseline_y(face.position.y, face.size.y, 12)), M.fit_text_px(label, face.size.x - 4.0, 12), HORIZONTAL_ALIGNMENT_CENTER, face.size.x - 4.0, 12, col)
	else:
		M.draw_icon_keycap(self, r, icon_name, label, tone, pressed, hovered)


func _draw_cycle_key(key: String, value: String, tone: String = "normal") -> void:
	if not _hit_rects.has(key):
		return
	var r: Rect2 = _hit_rects[key] as Rect2
	var is_locked := (tone == "locked")
	var face := M.draw_keycap(self, r, tone, (not is_locked) and _kstate.is_pressed(key), (not is_locked) and _kstate.is_hovered(key))
	var f := M.get_body_font()
	if f == null:
		return
	var col := M.COL_INK_DEEP
	if tone in ["mint", "on"]:
		col = M.COL_ON_INK
	elif tone in ["coral", "hot"]:
		col = M.COL_HOT_INK
	elif is_locked:
		col = M.COL_SCREEN_DIM
	var mid := roundf(face.get_center().y)
	var text_w := maxf(8.0, face.size.x - 24.0)
	var fitted := M.fit_text_px(value, text_w, 12)
	M.draw_text(self, f, Vector2(face.position.x + 6.0, M.text_baseline_y(face.position.y, face.size.y, 12)), fitted, HORIZONTAL_ALIGNMENT_CENTER, text_w, 12, col)
	M.draw_icon(self, Vector2(face.end.x - 16.0, mid - 6.0), "cycle", 12, is_locked)


func _draw_readout_pill(key: String, value: String, dimmed: bool = false) -> void:
	if not _hit_rects.has(key):
		return
	var r: Rect2 = _hit_rects[key] as Rect2
	var f := M.get_body_font()
	if f == null:
		return
	M._draw_round_box(self, Rect2(r.position.x, r.position.y + 1.0, r.size.x, maxf(10.0, r.size.y - 2.0)), Color("#F4EFE1") if dimmed else Color("#FAF6EA"), M.COL_RULE, 1, 5)
	var fitted := M.fit_text_px(value, maxf(8.0, r.size.x - 10.0), 12)
	M.draw_text(self, f, Vector2(r.position.x + 5.0, M.text_baseline_y(r.position.y, r.size.y, 12)), fitted, HORIZONTAL_ALIGNMENT_CENTER, r.size.x - 10.0, 12, M.COL_SCREEN_DIM if dimmed else M.COL_INK_DEEP)


func _draw_switch_key(key: String, label: String, on: bool, on_text: String = "是", off_text: String = "否") -> void:
	if not _hit_rects.has(key):
		return
	var r: Rect2 = _hit_rects[key] as Rect2
	var face := M.draw_keycap(self, r, "normal", _kstate.is_pressed(key), _kstate.is_hovered(key))
	var f := M.get_body_font()
	if f == null:
		return
	var mid := roundf(face.get_center().y)
	var baseline := M.text_baseline_y(face.position.y, face.size.y, 12)
	var val_str := on_text if on else off_text
	var val_w := M.measure_text_px(val_str, 12)
	var end_x := face.end.x - 40.0
	var lbl_max_w := maxf(16.0, end_x - val_w - (face.position.x + M.SP_8) - M.SP_8)
	M.draw_text(self, f, Vector2(face.position.x + M.SP_8, baseline), M.fit_text_px(label, lbl_max_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
	M.draw_text(self, f, Vector2(end_x - val_w, baseline), val_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT if on else M.COL_INK_DEEP)
	var track := Rect2(face.end.x - 32.0, mid - 6.0, 24.0, 12.0)
	M._draw_round_box(self, track, M.COL_METER if on else M.COL_SCREEN_DIM, M.COL_LINE, 1, 5)
	var knob_x := track.end.x - 10.0 if on else track.position.x + 2.0
	M._draw_round_box(self, Rect2(knob_x, mid - 4.0, 8.0, 8.0), M.COL_SCREEN, M.COL_SCREEN, 0, 3)


func _draw_dice_stacked_bar(f: Font, bar_r: Rect2, faces: Array, eff_faces: Array, eff_ok: bool) -> void:
	if not eff_ok or faces.is_empty():
		M._draw_round_box(self, bar_r, Color("#F9EAE4"), M.COL_DANGER, 1, 4)
		M.draw_text(self, f, Vector2(bar_r.position.x, M.text_baseline_y(bar_r.position.y, bar_r.size.y, 12)), "无有效权重 (0%)", HORIZONTAL_ALIGNMENT_CENTER, bar_r.size.x, 12, M.COL_DANGER)
		return
	M._draw_round_box(self, bar_r, Color("#EFE9DB"), M.COL_LINE, 1, 4)
	var inner_r := Rect2(bar_r.position.x + 1.0, bar_r.position.y + 1.0, maxf(2.0, bar_r.size.x - 2.0), maxf(2.0, bar_r.size.y - 2.0))
	var active_indices: Array[int] = []
	var active_pcts: Array[float] = []
	for fi in range(faces.size()):
		var fd := faces[fi] as Dictionary
		var w_v := float(fd.get("weight", 0.0))
		var pct := float((eff_faces[fi] as Dictionary).get("probability_pct", 0.0)) if fi < eff_faces.size() else 0.0
		if w_v > 0.0001 and pct > 0.0001:
			active_indices.append(fi)
			active_pcts.append(pct)
	if active_indices.is_empty():
		return
	var cur_x := inner_r.position.x
	var end_x := inner_r.end.x
	var total_w := inner_r.size.x
	for ai in range(active_indices.size()):
		var fi := active_indices[ai]
		var pct := active_pcts[ai]
		var seg_w := (end_x - cur_x) if (ai == active_indices.size() - 1) else maxf(2.0, roundf(total_w * (pct / 100.0)))
		seg_w = minf(seg_w, maxf(0.0, end_x - cur_x))
		if seg_w <= 0.0:
			continue
		var seg_r := Rect2(cur_x, inner_r.position.y, seg_w, inner_r.size.y)
		var seg_col: Color = DICE_FACE_COLORS[fi % DICE_FACE_COLORS.size()]
		draw_rect(seg_r, seg_col, true)
		draw_rect(Rect2(seg_r.position.x, seg_r.position.y, seg_r.size.x, 1.0), seg_col.lightened(0.28), true)
		if ai > 0:
			draw_rect(Rect2(seg_r.position.x, seg_r.position.y, 1.0, seg_r.size.y), M.COL_LINE, true)
		if seg_r.size.y >= 14.0:
			var pct_s := ("%d%%" % int(roundf(pct))) if absf(pct - roundf(pct)) < 0.05 else ("%.1f%%" % pct)
			if M.measure_text_px(pct_s, 12) + 6.0 > seg_r.size.x:
				pct_s = "%d%%" % int(roundf(pct))
			if M.measure_text_px(pct_s, 12) + 6.0 <= seg_r.size.x:
				M.draw_text(self, f, Vector2(seg_r.position.x, M.text_baseline_y(seg_r.position.y, seg_r.size.y, 12)), pct_s, HORIZONTAL_ALIGNMENT_CENTER, seg_r.size.x, 12, M.COL_INK_DEEP)
		cur_x += seg_w
	M._draw_round_box(self, bar_r, Color(0, 0, 0, 0), M.COL_LINE, 1, 4)


func _draw_screen_header_chrome(hdr_h: float, right_limit_x: float, title_end_x: float) -> void:
	var is_tiny := (_tier == M.TIER_TINY)
	var pad := M.SP_8 if is_tiny else M.SP_12
	var px := _panel_rect.position.x
	var py := _panel_rect.position.y
	var pw := _panel_rect.size.x
	if not is_tiny and right_limit_x - title_end_x >= 56.0:
		M.draw_vent_louvers(self, right_limit_x - 16.0, roundf(py + pad + (hdr_h - 10.0) * 0.5), 6, 10.0)
		M.draw_led(self, Vector2(roundf(right_limit_x - 10.0), roundf(py + pad + (hdr_h - 6.0) * 0.5)), true)
	M.draw_engraved_groove(self, px + pad, roundf(py + pad + hdr_h + 4.0), pw - pad * 2.0)


func _draw_lobby_screen(f: Font) -> void:
	var is_tiny := (_tier == M.TIER_TINY)
	var pad := M.SP_8 if is_tiny else M.SP_12
	var hdr_h := M.H_KEY_SM if is_tiny else M.H_KEY_MD
	var px := _panel_rect.position.x
	var py := _panel_rect.position.y
	M.draw_rainbow_emblem(self, Vector2(px + pad, roundf(py + pad + (hdr_h - 12.0) * 0.5)), 10.0)
	M.draw_text(self, f, Vector2(px + pad + 22.0, M.text_baseline_y(py + pad, hdr_h, 12)), "棋牌桌游室", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
	var close_x := (_hit_rects["close_modal"] as Rect2).position.x - M.SP_8 if _hit_rects.has("close_modal") else (_panel_rect.end.x - 80.0)
	_draw_screen_header_chrome(hdr_h, close_x, px + pad + 22.0 + M.measure_text_px("棋牌桌游室", 12) + M.SP_12)
	_draw_btn("close_modal", "", "normal", "close")

	# Left column: Box library
	M.draw_lcd_screen(self, _lobby_list_rect, false, true)
	for bi in range(_box_list.size()):
		var k := "box_%d" % bi
		if not _hit_rects.has(k):
			continue
		var r: Rect2 = _hit_rects[k] as Rect2
		var bm := _box_list[bi]
		var is_sel := String(bm.get("box_id", "")) == _selected_box_id
		var face := M.draw_keycap(self, r, "mint" if is_sel else "normal", _kstate.is_pressed(k), _kstate.is_hovered(k))
		var title_s := String(bm.get("title", "桌游盒"))
		var lic_s := _license_label(String(bm.get("license", "play_only")))
		M.draw_text(self, f, Vector2(face.position.x + 6.0, face.position.y + 14.0), M.fit_text_px(title_s, face.size.x - 12.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ON_INK if is_sel else M.COL_INK_DEEP)
		if face.size.y >= 28.0:
			M.draw_text(self, f, Vector2(face.position.x + 6.0, face.end.y - 3.0), M.fit_text_px(lic_s, face.size.x - 12.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ON_INK if is_sel else M.COL_SCREEN_DIM)
	for ti in range(_room_tables.size()):
		var tk := "room_tbl_%d" % ti
		if not _hit_rects.has(tk):
			continue
		var tr: Rect2 = _hit_rects[tk] as Rect2
		var rt := _room_tables[ti]
		var face_t := M.draw_keycap(self, tr, "gold", _kstate.is_pressed(tk), _kstate.is_hovered(tk))
		var t_lbl := "热桌：%s (%d人)" % [String(rt.get("title", "桌游")), int(rt.get("player_count", 1))]
		M.draw_text(self, f, Vector2(face_t.position.x + 6.0, M.text_baseline_y(face_t.position.y, face_t.size.y, 12)), M.fit_text_px(t_lbl, face_t.size.x - 12.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
	var lobby_empty := _box_list.is_empty() and _room_tables.is_empty()
	if lobby_empty:
		var nb_r: Rect2 = _hit_rects.get("new_box", Rect2()) as Rect2
		var empty_h := maxf(48.0, (nb_r.position.y - M.SP_8) - _lobby_list_rect.position.y) if nb_r.has_area() else _lobby_list_rect.size.y
		M.draw_empty_state(self, Rect2(_lobby_list_rect.position, Vector2(_lobby_list_rect.size.x, empty_h)), "package", "暂无桌游盒", "")
	_lobby_list_sb.draw(self, M.COL_RULE, M.COL_LO, M.COL_LINE, M.COL_INK_DEEP)
	_draw_btn("new_box", "新建桌游盒", "coral" if lobby_empty else "normal", "cube_plus")

	# Right column: Inspector
	M.draw_lcd_screen(self, _lobby_detail_rect, false, true)
	var dx := _lobby_detail_rect.position.x + M.SP_8
	var dy := _lobby_detail_rect.position.y + M.SP_8
	var dw := _lobby_detail_rect.size.x - M.SP_16
	if _selected_box_assembled.is_empty():
		M.draw_empty_state(self, _lobby_detail_rect, "book", "新建后可编排棋盘与规则" if lobby_empty else "选择桌游盒查看详情", "")
		return

	var b_title := String(_selected_box_assembled.get("title", "桌游盒"))
	var lic_str := _license_label(String(_selected_box_assembled.get("license", "play_only")))
	var badge_w := 98.0
	M.draw_text(self, f, Vector2(dx, dy + 13.0), M.fit_text_px(b_title, dw - badge_w - 6.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
	M.draw_badge_pill(self, Rect2(dx + dw - badge_w, dy, badge_w, 18.0), "stamp", lic_str)

	var lin: Dictionary = _selected_box_assembled.get("lineage", {}) as Dictionary if _selected_box_assembled.get("lineage") is Dictionary else {}
	var orig_nm := String(lin.get("original_author_name", "工坊"))
	var anc: Array = lin.get("ancestors", []) as Array if lin.get("ancestors") is Array else []
	var credit_s := "原作：%s" % orig_nm if anc.is_empty() else "原作：%s · 历经 %d 代改编" % [orig_nm, anc.size()]
	M.draw_text(self, f, Vector2(dx, dy + 32.0), M.fit_text_px(credit_s, dw, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
	var sum_s := String(_selected_box_assembled.get("summary", ""))
	if not sum_s.is_empty():
		var max_sum_lines := _max_lobby_summary_lines(is_tiny)
		var sum_lines := M.wrap_text_px(sum_s, dw, 12)
		var show_n := mini(max_sum_lines, sum_lines.size())
		for li in range(show_n):
			var line_txt := String(sum_lines[li])
			if li == show_n - 1 and sum_lines.size() > show_n:
				var rem := line_txt
				for ri in range(li + 1, sum_lines.size()):
					rem += String(sum_lines[ri])
				line_txt = M.fit_text_px(rem, dw, 12)
			M.draw_text(self, f, Vector2(dx, dy + 47.0 + float(li) * 14.0), line_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_INK)

	var games: Array = _selected_box_assembled.get("games", []) as Array if _selected_box_assembled.get("games") is Array else []
	for gi in range(mini(games.size(), 4)):
		var gd := games[gi] as Dictionary
		var active_g := String(gd.get("game_id", "")) == _selected_game_id
		_draw_btn("pick_game_%d" % gi, String(gd.get("name", "玩法")), "mint" if active_g else "normal")

	var mode_draw_key := "mode_free" if _selected_play_mode == "rules" else "mode_rules"
	_draw_cycle_key(mode_draw_key, "模式：自由" if _selected_play_mode == "free" else "模式：规则", "gold" if _selected_play_mode == "free" else "mint")

	for pi in range(mini(_invitable_peers.size(), 2)):
		var pk := "invite_peer_%d" % pi
		if _hit_rects.has(pk):
			_draw_btn(pk, "邀请 %s" % String(_invitable_peers[pi].get("name", "旅人")), "normal")

	if not _status_banner.is_empty():
		var st_y := _lobby_detail_rect.end.y - M.H_KEY_SM * 2.0 - M.SP_20
		M.draw_text(self, f, Vector2(dx, st_y), M.fit_text_px(_status_banner, dw, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_DANGER)

	var open_pl := _hit_payloads.get("open_or_resume", {}) as Dictionary
	var has_active := bool(open_pl.get("has_active", false))
	var cancel_lob_tid := String(open_pl.get("cancel_lobby_tid", "")).strip_edges()
	var open_lbl := "退出等待" if not cancel_lob_tid.is_empty() else ("回到对局" if has_active else "开桌游玩")
	var open_ico := "logout" if not cancel_lob_tid.is_empty() else "sparkle"
	_draw_btn("open_or_resume", open_lbl, "normal" if not cancel_lob_tid.is_empty() else "coral", open_ico)
	if _hit_rects.has("start_lobby_match"):
		_draw_btn("start_lobby_match", "开始对局", "coral", "check")
	if _hit_rects.has("take_pocket"):
		var tp_lbl := String((_hit_payloads.get("take_pocket", {}) as Dictionary).get("label", "收入口袋"))
		_draw_btn("take_pocket", tp_lbl, "normal", "bag")
	for sk in ["spectate_first", "copy_box", "edit_box", "remix_box"]:
		if _hit_rects.has(sk):
			var sp := _hit_payloads.get(sk, {}) as Dictionary
			_draw_btn(sk, String(sp.get("label", "")), String(sp.get("tone", "normal")), String(sp.get("icon", "")))


func _draw_play_screen(f: Font) -> void:
	var pad := M.SP_8 if _is_compact else M.SP_12
	var px := _panel_rect.position.x
	var py := _panel_rect.position.y

	var mode_s := String(_active_view.get("play_mode", "rules"))
	var turn_n := int(_active_view.get("turn_number", 1))
	var game_nm := String(_active_view.get("game_name", "桌游对局"))
	var mode_lbl := "自由" if mode_s == "free" else "规则"
	var hdr_txt := "%s · 第%d回合 · %s" % [game_nm, turn_n, mode_lbl]
	if _is_playtest_session:
		hdr_txt = "试玩 · " + hdr_txt
	elif bool(_active_view.get("ended", false)):
		hdr_txt = "已完赛 · " + String(_active_view.get("win_reason", "胜负已分"))

	var left_lim := (_hit_rects["toggle_manual"] as Rect2).position.x - M.SP_8 if _hit_rects.has("toggle_manual") else (_panel_rect.end.x - 160.0)
	M.draw_rainbow_emblem(self, Vector2(px + pad, roundf(py + pad + (M.H_KEY_SM - 12.0) * 0.5)), 10.0)
	var fit_hdr := M.fit_text_px(hdr_txt, maxf(68.0, left_lim - (px + pad + 22.0)), 12)
	M.draw_text(self, f, Vector2(px + pad + 22.0, M.text_baseline_y(py + pad, M.H_KEY_SM, 12)), fit_hdr, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
	_draw_screen_header_chrome(M.H_KEY_SM, left_lim, px + pad + 22.0 + M.measure_text_px(fit_hdr, 12) + M.SP_12)

	_draw_btn("toggle_manual", "说明书", "gold" if _show_manual_sheet else "normal", "book")
	_draw_btn("leave_or_end_playtest", "回工坊" if _is_playtest_session else "退桌", "normal", "chevron_left" if _is_playtest_session else "logout")
	_draw_btn("hide_window", "", "normal", "close")

	# Single camera cycle toggle (top-left of board; also resets orbit/zoom)
	var cam_labels := ["斜视", "正面", "俯视"]
	var cur_vi := clampi(board_stage.view_idx if board_stage != null else 0, 0, cam_labels.size() - 1)
	_draw_cycle_key("cam_cycle", "视角：" + cam_labels[cur_vi], "normal")

	# Right dock
	M.draw_lcd_screen(self, _dock_rect, false, true)
	for td in _get_play_dock_tabs():
		var tid := String(td["id"])
		_draw_btn("dock_tab_%s" % tid, String(td["label"]), "mint" if tid == _play_dock_tab else "normal")

	# Compact always-visible seat score & opponent hand-count strip (never reveals opponent card faces!)
	var strip_seats: Array = _active_view.get("seats", []) as Array if _active_view.get("seats") is Array else []
	var strip_scores: Dictionary = _active_view.get("scores", {}) as Dictionary if _active_view.get("scores") is Dictionary else {}
	var strip_turn := Schema.normalize_seat_key(_active_view.get("turn_seat_key", _active_view.get("turn_seat", null)))
	if not strip_seats.is_empty():
		var parts: PackedStringArray = PackedStringArray()
		for si_st in range(strip_seats.size()):
			var sv: Variant = strip_seats[si_st]
			if sv is Dictionary:
				var sd := sv as Dictionary
				var s_sid := Schema.normalize_seat_key(sd.get("seat_key", sd.get("seat_id", null)), si_st)
				var s_nm := Schema._safe_str(sd.get("display_name", sd.get("name", s_sid)))
				var s_sc := int(strip_scores.get(s_sid, sd.get("score", 0)))
				var s_hc := int(sd.get("hand_count", 0))
				var mark := "▶" if s_sid == strip_turn else ""
				parts.append("%s%s %d分·%d牌" % [mark, s_nm, s_sc, s_hc])
		var strip_y := _dock_content_rect.position.y - 4.0
		M.draw_text(self, f, Vector2(_dock_content_rect.position.x + 2.0, strip_y), M.fit_text_px("  ".join(parts), _dock_content_rect.size.x - 4.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_INK)

	_draw_play_dock_content(f)

	if not _is_spectator():
		_draw_btn("quick_draw", "摸牌", "normal", "diy_card")
		_draw_btn("quick_roll", "掷骰", "normal", "sparkle")
		_draw_btn("quick_end_turn", "结束回合", "coral", "check")

	if _show_manual_sheet:
		_draw_manual_overlay(f)


func _draw_play_dock_content(f: Font) -> void:
	var cr := _dock_content_rect
	var item_w := cr.size.x - 8.0
	var cy := cr.position.y - _dock_scroll

	if _play_dock_tab == "hand":
		if _is_spectator():
			M.draw_empty_state(self, cr, "users", "围观中 · 仅公开局面", "手牌与操作区已对围观席隐藏")
		else:
			if not _pending_action_kind.is_empty():
				_draw_btn("cancel_target", "取消当前目标选择", "coral")
				cy += 26.0
				if _pending_action_kind == "play_card" and _pending_card_target_kind == "player":
					var seats: Array = _active_view.get("seats", []) as Array if _active_view.get("seats") is Array else []
					for si in range(seats.size()):
						var sd := seats[si] as Dictionary
						_draw_btn("target_player_%d" % si, "选择席位：%s" % String(sd.get("display_name", sd.get("name", ""))), "gold")
						cy += M.H_KEY_SM + M.SP_4
			var sk_i := 0
			for la_v in (_active_view.get("legal_actions", []) as Array):
				if la_v is Dictionary and String((la_v as Dictionary).get("op", "")) == "use_skill":
					_draw_btn("skill_%d" % sk_i, String((la_v as Dictionary).get("label", "棋子技能")), "gold")
					cy += M.H_KEY_SM + M.SP_4
					sk_i += 1
			var hand: Array = _active_view.get("my_hand", []) as Array if _active_view.get("my_hand") is Array else []
			var is_tiny_play := (_tier == M.TIER_TINY)
			if hand.is_empty() and sk_i == 0:
				M.draw_text(self, f, Vector2(cr.position.x + 4.0, cr.position.y + 18.0), "当前无手牌", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
			for hi in range(hand.size()):
				var hd := hand[hi] as Dictionary
				var card_h := _hand_card_height(hd, item_w, is_tiny_play)
				var hk := "hand_card_%d" % hi
				if _hit_rects.has(hk):
					var hr: Rect2 = _hit_rects[hk] as Rect2
					var is_sel_c := String(hd.get("card_uid", "")) == _pending_card_uid
					var face := M.draw_tinted_keycap(self, hr, Color("#F4ECD8") if not is_sel_c else M.COL_ON, _kstate.is_pressed(hk), _kstate.is_hovered(hk))
					var inner_w := maxf(40.0, face.size.x - 12.0)
					if face.size.y >= 16.0:
						M.draw_text(self, f, Vector2(face.position.x + 6.0, face.position.y + 13.0), M.fit_text_px(String(hd.get("name", "卡牌")), inner_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
					var front_txt := String(hd.get("front_text", "")).strip_edges()
					if not front_txt.is_empty() and face.size.y >= 28.0:
						var f_col := M.COL_INK_DEEP if is_sel_c else M.COL_SCREEN_DIM
						var f_lines := M.wrap_text_px(front_txt, inner_w, 12)
						if face.size.y >= 44.0 and f_lines.size() >= 2:
							M.draw_text(self, f, Vector2(face.position.x + 6.0, face.position.y + 28.0), String(f_lines[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, f_col)
							var l2 := String(f_lines[1])
							if f_lines.size() > 2:
								for ri_c in range(2, f_lines.size()):
									l2 += String(f_lines[ri_c])
								l2 = M.fit_text_px(l2, inner_w, 12)
							M.draw_text(self, f, Vector2(face.position.x + 6.0, face.end.y - 3.0), l2, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, f_col)
						else:
							M.draw_text(self, f, Vector2(face.position.x + 6.0, face.end.y - 3.0), M.fit_text_px(front_txt, inner_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, f_col)
				cy += card_h + M.SP_4
			if _hit_rects.has("submit_answer"):
				_draw_btn("submit_answer", "提交", "mint")

	elif _play_dock_tab == "dice":
		var dice_map: Dictionary = _active_view.get("dice", {}) as Dictionary if _active_view.get("dice") is Dictionary else {}
		var dkeys := dice_map.keys()
		dkeys.sort()
		for dk in dkeys:
			var d_entry: Dictionary = dice_map[dk] as Dictionary if dice_map[dk] is Dictionary else {}
			var d_nm := String(d_entry.get("name", dk))
			if cy + 16.0 >= cr.position.y and cy <= cr.end.y:
				M.draw_text(self, f, Vector2(cr.position.x + 2.0, cy + 15.0), M.fit_text_px(d_nm, item_w - 64.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
			_draw_btn("roll_die_%s" % String(dk), "掷骰", "gold")
			cy += 26.0
			var faces: Array = d_entry.get("faces", []) as Array if d_entry.get("faces") is Array else []
			for fv in faces:
				if fv is Dictionary:
					var fd := fv as Dictionary
					var pct := float(fd.get("probability_pct", float(fd.get("probability", 0.0)) * 100.0))
					var fline := "%s  %.1f%%" % [String(fd.get("label", fd.get("id", ""))), pct]
					if cy + 14.0 >= cr.position.y and cy <= cr.end.y:
						M.draw_text(self, f, Vector2(cr.position.x + 6.0, cy + 13.0), M.fit_text_px(fline, item_w - 8.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_INK)
					cy += 18.0
			cy += 8.0
		var lr: Dictionary = _active_view.get("last_roll", {}) as Dictionary if _active_view.get("last_roll") is Dictionary else {}
		if not lr.is_empty() and cy + 16.0 >= cr.position.y and cy <= cr.end.y:
			M.draw_text(self, f, Vector2(cr.position.x + 2.0, cy + 14.0), M.fit_text_px("最近结果：%s" % String(lr.get("label", "")), item_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT)

	elif _play_dock_tab == "free":
		if cy + 16.0 >= cr.position.y and cy <= cr.end.y:
			M.draw_text(self, f, Vector2(cr.position.x + 2.0, cy + 14.0), M.fit_text_px("自由桌面 · 不改原作", item_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_HOT_SIDE)
		for fi in range(9):
			var fk := "free_op_%d" % fi
			if _hit_rects.has(fk):
				var fp := _hit_payloads.get(fk, {}) as Dictionary
				_draw_btn(fk, String(fp.get("label", "")), "normal")

	else:
		var scores: Dictionary = _active_view.get("scores", {}) as Dictionary if _active_view.get("scores") is Dictionary else {}
		var turn_sk_log := Schema.normalize_seat_key(_active_view.get("turn_seat_key", _active_view.get("turn_seat", null)))
		var seats_log: Array = _active_view.get("seats", []) as Array if _active_view.get("seats") is Array else []
		for si_lg in range(seats_log.size()):
			var sv: Variant = seats_log[si_lg]
			if sv is Dictionary:
				var sd := sv as Dictionary
				var sid := Schema.normalize_seat_key(sd.get("seat_key", sd.get("seat_id", null)), si_lg)
				var nm := Schema._safe_str(sd.get("display_name", sd.get("name", sid)))
				var sc_v := int(scores.get(sid, sd.get("score", 0)))
				var hc := int(sd.get("hand_count", 0))
				var cur_mk := "▶ " if sid == turn_sk_log else ""
				var line_s := "%s%s：%d分 · 手牌%d" % [cur_mk, nm, sc_v, hc]
				if cy + 14.0 >= cr.position.y and cy <= cr.end.y:
					M.draw_text(self, f, Vector2(cr.position.x + 2.0, cy + 14.0), M.fit_text_px(line_s, item_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
				cy += 18.0
		var logs: Array = _active_view.get("public_log", []) as Array if _active_view.get("public_log") is Array else []
		for li in range(logs.size() - 1, maxi(-1, logs.size() - 10), -1):
			var le: Variant = logs[li]
			var ltxt := String((le as Dictionary).get("text", (le as Dictionary).get("message", ""))) if le is Dictionary else String(le)
			if cy + 14.0 >= cr.position.y and cy <= cr.end.y:
				M.draw_text(self, f, Vector2(cr.position.x + 2.0, cy + 14.0), M.fit_text_px(ltxt, item_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
			cy += 18.0

	if not _status_banner.is_empty():
		var ban_r := Rect2(cr.position.x, cr.end.y - 18.0, item_w, 18.0)
		M._draw_round_box(self, ban_r, Color("#FBF1DA"), M.COL_HOT_SIDE, 1, 3)
		M.draw_text(self, f, Vector2(ban_r.position.x + 4.0, M.text_baseline_y(ban_r.position.y, ban_r.size.y, 12)), M.fit_text_px(_status_banner, ban_r.size.x - 8.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)

	_dock_sb.draw(self, M.COL_RULE, M.COL_LO, M.COL_LINE, M.COL_INK_DEEP)


func _draw_manual_overlay(f: Font) -> void:
	M.draw_chassis(self, _manual_rect, true, M.COL_PANEL)
	M.draw_text(self, f, Vector2(_manual_rect.position.x + 12.0, _manual_rect.position.y + 22.0), "玩法说明书", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
	_draw_btn("close_manual", "", "normal", "close")
	var body_r := _get_manual_body_rect()
	M.draw_lcd_screen(self, body_r, false, false)
	var manual_s := String(_active_view.get("manual", "轮流行动，率先达成目标获胜。"))
	var lines := M.wrap_text_px(manual_s, maxf(40.0, body_r.size.x - 22.0), 12)
	var line_h := 18.0
	var top_y := body_r.position.y + 6.0
	var bot_y := body_r.end.y - 6.0
	var y_m := top_y + 12.0 - _manual_scroll
	for ln in lines:
		if y_m - 12.0 >= top_y - 2.0 and y_m <= bot_y + 2.0:
			M.draw_text(self, f, Vector2(body_r.position.x + 8.0, y_m), ln, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_INK)
		y_m += line_h
	_manual_sb.draw(self, M.COL_RULE, M.COL_LO, M.COL_LINE, M.COL_INK_DEEP)


func _draw_studio_screen(f: Font) -> void:
	var pad := M.SP_8 if _is_compact else M.SP_12
	var px := _panel_rect.position.x
	var py := _panel_rect.position.y
	var title_s := "二创工坊" if _studio_mode == "remix" else ("编辑桌游盒" if _studio_mode == "edit" else "新建桌游盒")
	M.draw_rainbow_emblem(self, Vector2(px + pad, roundf(py + pad + (M.H_KEY_SM - 12.0) * 0.5)), 10.0)
	M.draw_text(self, f, Vector2(px + pad + 22.0, M.text_baseline_y(py + pad, M.H_KEY_SM, 12)), title_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
	var back_x := (_hit_rects["studio_back"] as Rect2).position.x - M.SP_8 if _hit_rects.has("studio_back") else (_panel_rect.end.x - 140.0)
	_draw_screen_header_chrome(M.H_KEY_SM, back_x, px + pad + 22.0 + M.measure_text_px(title_s, 12) + M.SP_12)
	_draw_btn("studio_back", "回大厅", "normal", "chevron_left")
	_draw_btn("close_modal", "", "normal", "close")

	for td in STUDIO_TABS:
		var tid := String(td["id"])
		_draw_btn("studio_tab_%s" % tid, String(td["label"]), "mint" if tid == _studio_tab else "normal")

	M.draw_lcd_screen(self, _studio_body_rect, false, true)
	var bx := _studio_body_rect.position.x + M.SP_8
	var bw := _studio_body_rect.size.x - M.SP_16 - 8.0
	var cy := _studio_body_rect.position.y + M.SP_8 - _studio_scroll
	var row_h := M.H_KEY_SM

	var studio_hint_rect := Rect2()
	var studio_hint_label := ""

	if _studio_tab == "box":
		if _studio_row_visible(cy, row_h):
			M.draw_text(self, f, Vector2(bx, M.text_baseline_y(cy, row_h, 12)), "盒子名称", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
		cy += row_h + M.SP_4
		if _studio_row_visible(cy, row_h):
			M.draw_text(self, f, Vector2(bx, M.text_baseline_y(cy, row_h, 12)), "盒子简介", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
		cy += row_h + M.SP_8
		if _studio_row_visible(cy, row_h):
			M.draw_text(self, f, Vector2(bx, M.text_baseline_y(cy, row_h, 12)), "分享许可", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
		var cur_lic := String(_draft_box.get("license", "allow_remix"))
		for lic_id in Schema.LICENSES:
			var active_l := String(lic_id) == cur_lic
			var tone_l := "mint" if active_l else ("locked" if _studio_mode == "remix" else "normal")
			_draw_btn("studio_lic_%s" % String(lic_id), _license_label(String(lic_id)), tone_l)
		cy += row_h + M.SP_8
		var games: Array = _draft_box.get("games", []) as Array if _draft_box.get("games") is Array else []
		for gi in range(mini(games.size(), 4)):
			_draw_btn("studio_game_%d" % gi, String((games[gi] as Dictionary).get("name", "玩法")), "mint" if gi == _studio_game_idx else "normal")
		_draw_btn("studio_add_game", "+ 玩法", "gold")
		cy += row_h + M.SP_4
		if _studio_row_visible(cy, row_h):
			M.draw_text(self, f, Vector2(bx, M.text_baseline_y(cy, row_h, 12)), "玩法名称", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
		cy += row_h + M.SP_4
		if _studio_row_visible(cy, row_h):
			M.draw_text(self, f, Vector2(bx, M.text_baseline_y(cy, row_h, 12)), "说明书", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
		cy += row_h + M.SP_8
		var lin: Dictionary = _draft_box.get("lineage", {}) as Dictionary if _draft_box.get("lineage") is Dictionary else {}
		var attr_s := "署名链：%s" % String(lin.get("original_author_name", local_display_name))
		if lin.get("ancestors") is Array and not (lin["ancestors"] as Array).is_empty():
			attr_s += " → %s（不可删改）" % local_display_name
		if _studio_row_visible(cy, 14.0):
			M.draw_text(self, f, Vector2(bx, cy + 12.0), M.fit_text_px(attr_s, bw, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)

	elif _studio_tab == "board":
		var b_kind := String((_draft_box.get("board", {}) as Dictionary).get("kind", "flat"))
		_draw_btn("studio_board_kind", "立体木作" if b_kind == "voxel_3d" else "平面棋盘", "normal", "cycle")
		_draw_btn("studio_add_stop", "+ 落子位", "gold")
		cy += row_h + M.SP_4

		var t_lbl_cur := String(TERRAIN_TAG_LABELS.get(_studio_selected_terrain_tag, _studio_selected_terrain_tag))
		var td_cur := _ensure_studio_terrain_def(_studio_selected_terrain_tag)
		var is_blk_cur := bool(td_cur.get("blocked", false))
		if _studio_row_visible(cy, row_h):
			M.draw_text(self, f, Vector2(bx, M.text_baseline_y(cy, row_h, 12)), "地形", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
		_draw_cycle_key("studio_terrain_cycle", t_lbl_cur, "gold")
		_draw_switch_key("studio_terrain_block", "阻挡", is_blk_cur, "是", "否")
		cy += row_h + M.SP_4

		var half_w := floorf((bw - M.SP_8) * 0.5)
		if _studio_row_visible(cy, row_h):
			var m_cost := int(td_cur.get("move_cost", 1))
			var e_sc := _get_studio_terrain_enter_score(_studio_selected_terrain_tag)
			M.draw_text(self, f, Vector2(bx, M.text_baseline_y(cy, row_h, 12)), M.fit_text_px("移动耗体力 %d" % m_cost, half_w - 60.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_INK)
			_draw_btn("studio_terrain_cost_minus", "-", "locked" if m_cost <= 0 else "normal")
			_draw_btn("studio_terrain_cost_plus", "+", "locked" if m_cost >= 5 else "normal")
			M.draw_text(self, f, Vector2(bx + half_w + M.SP_8, M.text_baseline_y(cy, row_h, 12)), M.fit_text_px("踩入分 %+d" % e_sc, half_w - 60.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_INK)
			_draw_btn("studio_terrain_enter_minus", "-", "locked" if e_sc <= -3 else "normal")
			_draw_btn("studio_terrain_enter_plus", "+", "locked" if e_sc >= 5 else "normal")
		cy += row_h + M.SP_4

		var sks_l := _get_studio_woodcraft_sketches()
		var sk_val := "暂无"
		if not sks_l.is_empty():
			var cur_sk := sks_l[posmod(_studio_selected_sketch_idx, sks_l.size())] as Dictionary
			sk_val = String(cur_sk.get("name", "木作"))
		var inst_cnt := ((_draft_box.get("board", {}) as Dictionary).get("inline_instances", []) as Array).size() if (_draft_box.get("board", {}) as Dictionary).get("inline_instances") is Array else 0
		if _studio_row_visible(cy, row_h):
			M.draw_text(self, f, Vector2(bx, M.text_baseline_y(cy, row_h, 12)), "草图", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
		_draw_cycle_key("studio_sketch_cycle", sk_val, "locked" if sks_l.is_empty() else "normal")
		_draw_btn("studio_place_sketch", "放微缩(%d)" % inst_cnt, "mint")
		_draw_btn("studio_remove_sketch", "删实例", "locked" if inst_cnt <= 0 else "normal")
		cy += row_h + M.SP_8

		var stops: Array = (_draft_box.get("board", {}) as Dictionary).get("stops", []) as Array
		for si in range(stops.size()):
			var sd := stops[si] as Dictionary
			if _studio_row_visible(cy, row_h):
				var tgs_arr: Array = sd.get("default_terrain_tags", []) as Array if sd.get("default_terrain_tags") is Array else []
				var zh_tags: PackedStringArray = PackedStringArray()
				for tv_s in tgs_arr:
					zh_tags.append(String(TERRAIN_TAG_LABELS.get(String(tv_s), String(tv_s))))
				var st_lbl := "%s（%s）" % [String(sd.get("name", "")), "·".join(zh_tags) if not zh_tags.is_empty() else "常规"]
				_draw_btn("studio_select_stop_%d" % si, st_lbl, "mint" if si == _studio_selected_stop_idx else "normal")
				var has_cur := tgs_arr.has(_studio_selected_terrain_tag)
				_draw_btn("studio_stop_tag_%d" % si, ("去%s" if has_cur else "添%s") % t_lbl_cur, "gold" if has_cur else "normal")
			cy += row_h + M.SP_4

	elif _studio_tab == "kit":
		_draw_btn("kit_sub_piece", "棋子", "mint" if _studio_kit_subtab == "piece" else "normal")
		_draw_btn("kit_sub_card", "卡牌", "mint" if _studio_kit_subtab == "card" else "normal")
		_draw_btn("kit_sub_dice", "骰子概率", "mint" if _studio_kit_subtab == "dice" else "normal")
		cy += row_h + M.SP_8
		var kit: Dictionary = _draft_box.get("shared_kit", {}) as Dictionary if _draft_box.get("shared_kit") is Dictionary else {}
		if _studio_kit_subtab == "dice":
			var dice_a: Array = kit.get("dice_templates", []) as Array if kit.get("dice_templates") is Array else []
			if not dice_a.is_empty():
				var d0 := dice_a[0] as Dictionary
				var eff := Schema.compute_effective_dice(d0, [])
				var eff_ok := bool(eff.get("ok", false))
				var faces: Array = d0.get("faces", []) as Array if d0.get("faces") is Array else []
				var eff_faces: Array = eff.get("faces", []) as Array if eff_ok else []
				var dm := _studio_dice_bar_metrics()
				var hdr_h_d := float(dm["hdr_h"])
				var bar_h_d := float(dm["bar_h"])
				var bar_gap_d := float(dm["bar_gap"])
				var hdr_d := "%s · 实时归一概率" % String(d0.get("name", "骰子")) if eff_ok else "总权重为 0，已拦截保存！"
				if _studio_row_visible(cy, hdr_h_d):
					M.draw_text(self, f, Vector2(bx, M.text_baseline_y(cy, hdr_h_d, 12)), M.fit_text_px(hdr_d, bw, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT if eff_ok else M.COL_DANGER)
				cy += hdr_h_d
				var bar_r := Rect2(bx, cy, bw, bar_h_d)
				if _studio_row_visible(cy, bar_h_d):
					_draw_dice_stacked_bar(f, bar_r, faces, eff_faces, eff_ok)
				cy += bar_h_d + bar_gap_d
				var pct_col_w := 46.0
				var pct_x := bx + bw - 52.0 - pct_col_w - M.SP_4
				for fi in range(faces.size()):
					var fd := faces[fi] as Dictionary
					var pct := float((eff_faces[fi] as Dictionary).get("probability_pct", 0.0)) if fi < eff_faces.size() else 0.0
					var w_val := float(fd.get("weight", 0.0))
					var is_zero := w_val <= 0.001
					var w_str := ("%d" % int(roundf(w_val))) if absf(w_val - roundf(w_val)) < 0.001 else ("%.1f" % w_val)
					var label_f := "%s · 权%s" % [String(fd.get("label", "")), w_str]
					var pct_f := "%.1f%%" % pct
					if _studio_row_visible(cy, row_h):
						var sw_r := Rect2(bx, roundf(cy + (row_h - 10.0) * 0.5), 10.0, 10.0)
						var sw_col: Color = Color("#EAE4D6") if is_zero else DICE_FACE_COLORS[fi % DICE_FACE_COLORS.size()]
						var sw_bd: Color = M.COL_RULE if is_zero else M.COL_LINE
						M._draw_round_box(self, sw_r, sw_col, sw_bd, 1, 3)
						var text_x := bx + 15.0
						var text_max_w := maxf(24.0, pct_x - text_x - M.SP_4)
						var base_y := M.text_baseline_y(cy, row_h, 12)
						M.draw_text(self, f, Vector2(text_x, base_y), M.fit_text_px(label_f, text_max_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM if is_zero else M.COL_INK_DEEP)
						M.draw_text(self, f, Vector2(pct_x, base_y), pct_f, HORIZONTAL_ALIGNMENT_RIGHT, pct_col_w, 12, M.COL_SCREEN_DIM if is_zero else M.COL_ACCENT_TEXT)
						_draw_btn("die_w_minus_%d" % fi, "-", "locked" if is_zero else "normal")
						_draw_btn("die_w_plus_%d" % fi, "+", "normal")
					cy += row_h + M.SP_4
		elif _studio_kit_subtab == "card":
			_draw_btn("kit_add_card", "+ 新增卡牌", "gold")
			cy += row_h + M.SP_4
			var cards_a: Array = kit.get("card_templates", []) as Array if kit.get("card_templates") is Array else []
			if not cards_a.is_empty():
				var sel_c := cards_a[clampi(_studio_selected_card_idx, 0, cards_a.size() - 1)] as Dictionary
				var tk_sel := String(TARGET_KIND_LABELS.get(String(sel_c.get("target_kind", "none")), "无目标"))
				var deck_q := _get_card_deck_qty(String(sel_c.get("id", "")))
				var half_c := floorf((bw - M.SP_8) * 0.5)
				_draw_btn("kit_card_sel_target", "目标：%s" % tk_sel, "normal")
				if _studio_row_visible(cy, row_h):
					M.draw_text(self, f, Vector2(bx + half_c + M.SP_8, M.text_baseline_y(cy, row_h, 12)), M.fit_text_px("牌堆 %d张" % deck_q, half_c - 60.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_INK)
				_draw_btn("kit_card_deck_minus", "-", "normal")
				_draw_btn("kit_card_deck_plus", "+", "normal")
				cy += row_h + M.SP_4
				var c_effs: Array = sel_c.get("effects", []) as Array if sel_c.get("effects") is Array else []
				var c_e0: Dictionary = (c_effs[0] as Dictionary) if (not c_effs.is_empty() and c_effs[0] is Dictionary) else {"op": "add_score", "delta": 1}
				_draw_btn("kit_card_eff_op", "效果：%s" % String(RULE_ACTION_LABELS.get(String(c_e0.get("op", "add_score")), "加分")), "gold")
				_draw_btn("kit_card_eff_param", _effect_param_label(c_e0), "normal")
				_draw_btn("kit_card_eff_minus", "-", "normal")
				_draw_btn("kit_card_eff_plus", "+", "normal")
				cy += row_h + M.SP_8
			for ci in range(cards_a.size()):
				var cd := cards_a[ci] as Dictionary
				if _studio_row_visible(cy, row_h):
					var q_i := _get_card_deck_qty(String(cd.get("id", "")))
					var c_lbl := "%s · %d张 · %s" % [String(cd.get("name", "")), q_i, String(cd.get("front_text", ""))]
					_draw_btn("kit_select_card_%d" % ci, c_lbl, "mint" if ci == _studio_selected_card_idx else "normal")
					var tk_zh := String(TARGET_KIND_LABELS.get(String(cd.get("target_kind", "none")), "无目标"))
					_draw_btn("kit_card_target_%d" % ci, "目标：%s" % tk_zh, "normal")
				cy += row_h + M.SP_4
		else:
			_draw_btn("kit_add_piece", "+ 新增棋子", "gold")
			cy += row_h + M.SP_4
			var pieces_a: Array = kit.get("piece_templates", []) as Array if kit.get("piece_templates") is Array else []
			if not pieces_a.is_empty():
				var sel_p := pieces_a[clampi(_studio_selected_piece_idx, 0, pieces_a.size() - 1)] as Dictionary
				var stam_v := int((sel_p.get("base_attrs", {}) as Dictionary).get("stamina", 2))
				var has_sk := sel_p.get("skills") is Array and not (sel_p["skills"] as Array).is_empty()
				var half_p := floorf((bw - M.SP_8) * 0.5)
				if _studio_row_visible(cy, row_h):
					M.draw_text(self, f, Vector2(bx, M.text_baseline_y(cy, row_h, 12)), M.fit_text_px("基础体力 %d" % stam_v, half_p - 60.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_INK)
				_draw_btn("kit_piece_stam_minus", "-", "normal")
				_draw_btn("kit_piece_stam_plus", "+", "normal")
				_draw_btn("kit_piece_skill_%d" % _studio_selected_piece_idx, "主动技能：开" if has_sk else "主动技能：关", "mint" if has_sk else "normal")
				cy += row_h + M.SP_4
				if has_sk:
					var sk0 := (sel_p["skills"] as Array)[0] as Dictionary
					var sk_cost := int((sk0.get("cost", {}) as Dictionary).get("stamina", 0))
					var sk_cd := int(sk0.get("cooldown", 1))
					if _studio_row_visible(cy, row_h):
						M.draw_text(self, f, Vector2(bx, M.text_baseline_y(cy, row_h, 12)), M.fit_text_px("耗体力 %d" % sk_cost, half_p - 60.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_INK)
						M.draw_text(self, f, Vector2(bx + half_p + M.SP_8, M.text_baseline_y(cy, row_h, 12)), M.fit_text_px("冷却 %d回合" % sk_cd, half_p - 60.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_INK)
					_draw_btn("kit_skill_cost_minus", "-", "normal")
					_draw_btn("kit_skill_cost_plus", "+", "normal")
					_draw_btn("kit_skill_cd_minus", "-", "normal")
					_draw_btn("kit_skill_cd_plus", "+", "normal")
					cy += row_h + M.SP_4
					var s_effs: Array = sk0.get("effects", []) as Array if sk0.get("effects") is Array else []
					var s_e0: Dictionary = (s_effs[0] as Dictionary) if (not s_effs.is_empty() and s_effs[0] is Dictionary) else {"op": "add_score", "delta": 1}
					_draw_btn("kit_skill_eff_op", "技效：%s" % String(RULE_ACTION_LABELS.get(String(s_e0.get("op", "add_score")), "加分")), "gold")
					_draw_btn("kit_skill_eff_param", _effect_param_label(s_e0), "normal")
					_draw_btn("kit_skill_eff_minus", "-", "normal")
					_draw_btn("kit_skill_eff_plus", "+", "normal")
					cy += row_h + M.SP_8
			for pi in range(pieces_a.size()):
				var pd := pieces_a[pi] as Dictionary
				var has_sk2 := pd.get("skills") is Array and not (pd["skills"] as Array).is_empty()
				if _studio_row_visible(cy, row_h):
					var p_lbl := "%s · 体力%d · %s" % [String(pd.get("name", "")), int((pd.get("base_attrs", {}) as Dictionary).get("stamina", 2)), "有技能" if has_sk2 else "无技能"]
					_draw_btn("kit_select_piece_%d" % pi, p_lbl, "mint" if pi == _studio_selected_piece_idx else "normal")
				cy += row_h + M.SP_4

	elif _studio_tab == "rules":
		var ev_lbl := String(RULE_EVENT_LABELS.get(_rule_draft_event, _rule_draft_event))
		if _studio_row_visible(cy, row_h):
			M.draw_text(self, f, Vector2(bx, M.text_baseline_y(cy, row_h, 12)), "触发", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
		_draw_cycle_key("rule_ev_cycle", ev_lbl, "gold")
		_draw_btn("studio_add_rule", "保存编辑" if _studio_editing_rule_idx >= 0 else "+ 添加此规则", "mint")
		cy += row_h + M.SP_4

		var co_lbl := String(RULE_COND_LABELS.get(_rule_draft_cond_op, _rule_draft_cond_op))
		var cond_is_num := _rule_draft_cond_op in ["piece_attr_cmp", "score_cmp", "var_cmp", "hand_count_cmp"]
		if _studio_row_visible(cy, row_h):
			M.draw_text(self, f, Vector2(bx, M.text_baseline_y(cy, row_h, 12)), "条件", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
		_draw_cycle_key("rule_cond_cycle", co_lbl, "normal")
		if _rule_draft_cond_op == "none":
			_draw_readout_pill("rule_cond_param", "—", true)
		else:
			_draw_cycle_key("rule_cond_param", _composer_cond_param_label(), "normal")
		_draw_btn("rule_cond_minus", "-", "locked" if (not cond_is_num or _rule_draft_cond_val <= 0) else "normal")
		_draw_btn("rule_cond_plus", "+", "locked" if (not cond_is_num or _rule_draft_cond_val >= 20) else "normal")
		cy += row_h + M.SP_4

		var ao_lbl := String(RULE_ACTION_LABELS.get(_rule_draft_act_op, _rule_draft_act_op))
		var act_param_cycle := _rule_draft_act_op in ["add_stop_tag", "remove_stop_tag", "set_dice_mod"]
		var act_is_num := _rule_draft_act_op in ["add_score", "add_piece_attr", "draw_card", "add_var", "set_dice_mod", "discard_card"]
		if _studio_row_visible(cy, row_h):
			M.draw_text(self, f, Vector2(bx, M.text_baseline_y(cy, row_h, 12)), "动作", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
		_draw_cycle_key("rule_act_cycle", ao_lbl, "normal")
		if act_param_cycle:
			_draw_cycle_key("rule_act_param", _composer_act_param_label(), "normal")
		else:
			_draw_readout_pill("rule_act_param", _composer_act_param_label(), false)
		_draw_btn("rule_act_minus", "-", "locked" if not act_is_num else "normal")
		_draw_btn("rule_act_plus", "+", "locked" if not act_is_num else "normal")
		cy += row_h + M.SP_8

		var gd_r := _get_studio_active_game()
		var rules: Array = gd_r.get("rules", []) as Array if gd_r.get("rules") is Array else []
		var rule_txt_w := bw - (STUDIO_RULE_ICON_W * 2.0 + M.SP_4 + M.SP_8)
		for ri in range(rules.size()):
			var rd := rules[ri] as Dictionary
			if _studio_row_visible(cy, row_h):
				var edit_key := "studio_edit_rule_%d" % ri
				var del_key := "studio_del_rule_%d" % ri
				var del_hov := _kstate.is_hovered(del_key)
				M.draw_text(self, f, Vector2(bx, M.text_baseline_y(cy, row_h, 12)), M.fit_text_px(_summarize_rule_zh(rd), rule_txt_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT if ri == _studio_editing_rule_idx else M.COL_SCREEN_INK)
				_draw_btn(edit_key, "", "gold" if ri == _studio_editing_rule_idx else "normal", "paint_line")
				_draw_btn(del_key, "", "danger" if del_hov else "normal", "trash")
				if _kstate.is_hovered(edit_key) and _hit_rects.has(edit_key):
					studio_hint_rect = _hit_rects[edit_key] as Rect2
					studio_hint_label = "编辑规则"
				elif del_hov and _hit_rects.has(del_key):
					studio_hint_rect = _hit_rects[del_key] as Rect2
					studio_hint_label = "删除规则"
			cy += row_h + M.SP_4

	if not _studio_error.is_empty():
		var err_r := Rect2(bx, _studio_body_rect.end.y - 20.0, bw, 18.0)
		M._draw_round_box(self, err_r, Color("#FDEBE4"), M.COL_DANGER, 1, 3)
		M.draw_text(self, f, Vector2(err_r.position.x + 6.0, M.text_baseline_y(err_r.position.y, err_r.size.y, 12)), M.fit_text_px(_studio_error, err_r.size.x - 12.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_DANGER)

	_studio_sb.draw(self, M.COL_RULE, M.COL_LO, M.COL_LINE, M.COL_INK_DEEP)

	_draw_btn("studio_playtest_free", "自由试玩", "normal", "hand")
	_draw_btn("studio_playtest_rules", "规则试玩", "normal", "sparkle")
	_draw_btn("studio_save", "保存成品", "coral", "check")

	if studio_hint_rect.has_area() and not studio_hint_label.is_empty():
		M.draw_key_hint(self, studio_hint_rect, studio_hint_label)
