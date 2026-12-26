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

const RULE_EVENT_PRESETS: Array[Dictionary] = [
	{"event": "world_tide_changed", "label": "潮汐变化时", "cond": [{"op": "world_tide_is", "value": "high"}], "actions": [{"op": "add_stop_tag", "stop_id": "stop_14", "tag": "high_tide_closed"}]},
	{"event": "world_weather_changed", "label": "天气变化时", "cond": [{"op": "world_weather_is", "value": "rain"}], "actions": [{"op": "emit_public_notice", "text": "细雨落上棋盘"}]},
	{"event": "stop_enter", "label": "进入格位时", "cond": [{"op": "stop_has_tag", "tag": "lighthouse"}], "actions": [{"op": "add_score", "delta": 2}]},
	{"event": "dice_roll", "label": "掷出骰子时", "cond": [{"op": "dice_tag_has", "tag": "wind"}], "actions": [{"op": "add_score", "delta": 1}]},
	{"event": "card_play", "label": "打出卡牌时", "cond": [], "actions": [{"op": "emit_public_notice", "text": "卡牌效果生效"}]},
]

var ugc_registry: Variant = null
var tabletop_bridge: Variant = null
var catalog: ValleyCatalog = null
var db: Variant = null
var local_player_id: String = "local_player"
var local_display_name: String = "旅人"
var current_venue: String = "home_outdoor"
var on_harbor_mode: bool = false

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

	_studio_title_input = _make_line_edit("输入桌游盒名称", 24)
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
	var sb_n := StyleBoxFlat.new()
	sb_n.bg_color = M.COL_SCREEN
	sb_n.border_color = M.COL_LINE
	sb_n.set_border_width_all(1)
	sb_n.set_corner_radius_all(4)
	sb_n.content_margin_left = 6
	sb_n.content_margin_right = 6
	sb_n.content_margin_top = 2
	sb_n.content_margin_bottom = 2
	var sb_f := sb_n.duplicate() as StyleBoxFlat
	sb_f.border_color = M.COL_ACCENT_TEXT
	sb_f.set_border_width_all(2)
	le.add_theme_stylebox_override("normal", sb_n)
	le.add_theme_stylebox_override("focus", sb_f)
	le.add_theme_color_override("font_color", M.COL_INK_DEEP)
	le.add_theme_color_override("font_placeholder_color", M.COL_SCREEN_DIM)
	le.add_theme_color_override("caret_color", M.COL_INK_DEEP)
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
	if not assembled_box.is_empty():
		_selected_box_assembled = assembled_box.duplicate(true)
	elif not String(view.get("box_id", "")).is_empty() and ugc_registry != null and ugc_registry.has_method("get_tabletop_box_bundle_set"):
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
	if not String(_active_view.get("table_id", "")).is_empty():
		_active_table_id = String(_active_view["table_id"])
	var mode_s := String(_active_view.get("play_mode", "rules"))
	if mode_s != "free" and _play_dock_tab == "free":
		_play_dock_tab = "hand"
	_sync_board_highlights()
	if is_open:
		_compute_layout()
		queue_redraw()


func set_status_message(msg: String) -> void:
	_status_banner = msg
	if is_open:
		queue_redraw()


func _normalize_view(raw_v: Dictionary) -> Dictionary:
	## Normalizes both Godot IsleTabletopEngine.build_view_for(...) and Harbor TS buildViewFor(...)
	## into one consistent shape for UI rendering.
	var v := raw_v.duplicate(true)
	if not v.has("board_stops") and v.get("stops") is Array:
		var bs: Array = []
		for sv in (v["stops"] as Array):
			if sv is Dictionary:
				var sd := sv as Dictionary
				bs.append({
					"id": String(sd.get("id", "")),
					"name": String(sd.get("label", sd.get("name", sd.get("id", "")))),
					"pos": [float(sd.get("x", 0.0)), float(sd.get("y", 0.3)), float(sd.get("z", 0.0))],
					"neighbours": (sd.get("next", sd.get("neighbours", [])) as Array).duplicate(),
					"terrain_tags": (sd.get("tags", sd.get("terrain_tags", [])) as Array).duplicate(),
				})
		v["board_stops"] = bs
	if not v.has("state_rev") and v.has("rev"):
		v["state_rev"] = int(v["rev"])
	if not v.has("turn_number") and v.has("round"):
		v["turn_number"] = int(v["round"])
	if not v.has("game_name") and v.has("game_title"):
		v["game_name"] = String(v["game_title"])
	if not v.has("dice") and v.get("dice_odds") is Dictionary:
		v["dice"] = (v["dice_odds"] as Dictionary).duplicate(true)
	if not v.has("last_roll") and v.get("last_dice") is Dictionary:
		v["last_roll"] = (v["last_dice"] as Dictionary).duplicate(true)
	if not v.has("scores") and v.get("seats") is Array:
		var sc: Dictionary = {}
		for sv2 in (v["seats"] as Array):
			if sv2 is Dictionary:
				var s2 := sv2 as Dictionary
				var sid_s := str(s2.get("seat_id", ""))
				sc[sid_s] = int(s2.get("score", 0))
		v["scores"] = sc
	if not v.has("turn_seat") and v.has("turn_seat_id") and v["turn_seat_id"] != null:
		v["turn_seat"] = str(v["turn_seat_id"])
	if not v.has("is_my_turn"):
		var ms := str(v.get("my_seat_id", "")) if v.get("my_seat_id") != null else ""
		v["is_my_turn"] = (not ms.is_empty()) and (ms == str(v.get("turn_seat", "")))
	return v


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
	var sk: Variant = _active_view.get("my_seat_key", "")
	if sk is String and not (sk as String).strip_edges().is_empty():
		return (sk as String).strip_edges()
	var v: Variant = _active_view.get("my_seat_id", null)
	if v == null:
		return ""
	if v is String:
		return (v as String).strip_edges()
	if v is int or v is float:
		return "seat_%d" % int(v)
	return str(v).strip_edges()


func _is_spectator() -> bool:
	if String(_active_view.get("viewer_role", "")) == "spectator":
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
			if String(sd.get("seat_id", "")) == my_seat or String(sd.get("player_id", "")) == local_player_id:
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
	_status_banner = "点击高亮落子位移动棋子" if not _selected_piece_uid.is_empty() else ""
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
		if pv is Dictionary and String((pv as Dictionary).get("owner_seat", (pv as Dictionary).get("owner_seat_id", ""))) == my_seat:
			my_pieces.append(String((pv as Dictionary).get("uid", (pv as Dictionary).get("id", ""))))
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
func _launch_studio_playtest(mode: String) -> Dictionary:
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
	var sr := _playtest_engine.start_session(_playtest_box_clone, gid, mode, seats, 20261226, "tbl_playtest")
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

	var close_w := 56.0 if is_tiny else 66.0
	_register_hit("close_modal", Rect2(px + pw - pad - close_w, py + pad, close_w, hdr_h))

	var body_y := py + pad + hdr_h + M.SP_8
	var body_h := maxf(80.0, py + ph - pad - body_y)
	var split_g := M.SP_8 if is_tiny else M.SP_12
	var inner_w := pw - pad * 2.0
	var left_w := clampf(floorf(inner_w * 0.38), 160.0 if is_tiny else 196.0, 290.0)
	_lobby_list_rect = Rect2(px + pad, body_y, left_w, body_h)
	_lobby_detail_rect = Rect2(_lobby_list_rect.end.x + split_g, body_y, maxf(120.0, px + pw - pad - (_lobby_list_rect.end.x + split_g)), body_h)

	# Left column bottom buttons: New Box (+ Starter if missing)
	var btn_h := M.H_KEY_SM
	var has_starter := false
	for bm in _box_list:
		if String(bm.get("box_id", "")) == Starter.TIDEBRIDGE_BOX_ID:
			has_starter = true
			break
	var list_bot_y := _lobby_list_rect.end.y - M.SP_8 - btn_h
	if not has_starter:
		var hw := floorf((_lobby_list_rect.size.x - M.SP_16 - M.SP_4) * 0.5)
		_register_hit("new_box", Rect2(_lobby_list_rect.position.x + M.SP_8, list_bot_y, hw, btn_h))
		_register_hit("install_starter", Rect2(_lobby_list_rect.position.x + M.SP_8 + hw + M.SP_4, list_bot_y, _lobby_list_rect.size.x - M.SP_16 - hw - M.SP_4, btn_h))
	else:
		_register_hit("new_box", Rect2(_lobby_list_rect.position.x + M.SP_8, list_bot_y, _lobby_list_rect.size.x - M.SP_16, btn_h))

	# Left column scrollable list items (Boxes + Active Room Tables)
	var list_top := _lobby_list_rect.position.y + 24.0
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
	var cur_y := _lobby_detail_rect.position.y + (64.0 if is_tiny else 72.0)

	# Game selector pills (independent from mode!)
	var games: Array = _selected_box_assembled.get("games", []) as Array if _selected_box_assembled.get("games") is Array else []
	if not games.is_empty():
		var g_cnt := mini(games.size(), 4)
		var gw := floorf((dw - M.SP_4 * float(maxi(0, g_cnt - 1))) / float(g_cnt))
		for gi in range(g_cnt):
			var gd := games[gi] as Dictionary
			_register_hit("pick_game_%d" % gi, Rect2(dx + float(gi) * (gw + M.SP_4), cur_y, gw, btn_h), {"game_id": String(gd.get("game_id", ""))})
		cur_y += btn_h + M.SP_8

	# Mode toggle pills (规则模式 / 自由模式 — strictly independent!)
	var mw := floorf((dw - M.SP_4) * 0.5)
	_register_hit("mode_rules", Rect2(dx, cur_y, mw, btn_h))
	_register_hit("mode_free", Rect2(dx + mw + M.SP_4, cur_y, dw - mw - M.SP_4, btn_h))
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
	var has_active: bool = (tabletop_bridge != null and tabletop_bridge.has_method("has_active_table") and bool(tabletop_bridge.call("has_active_table"))) or (not _active_table_id.is_empty() and _is_remote_harbor_table)

	# Row 1: Primary Open/Resume + Start (if lobby) + Pocket
	var active_lobby_tid := ""
	if not _active_table_id.is_empty() and String(_active_view.get("status", "")) == "lobby":
		active_lobby_tid = _active_table_id
	elif tabletop_bridge != null and tabletop_bridge.has_method("get_table_summary"):
		var s_cur: Dictionary = tabletop_bridge.call("get_table_summary", "") as Dictionary
		if String(s_cur.get("status", "")) == "lobby":
			active_lobby_tid = String(s_cur.get("table_id", ""))
	if not active_lobby_tid.is_empty():
		var w3 := floorf((dw - M.SP_4 * 2.0) / 3.0)
		_register_hit("open_or_resume", Rect2(dx, row1_y, w3, btn_h), {"has_active": has_active})
		_register_hit("start_lobby_match", Rect2(dx + w3 + M.SP_4, row1_y, w3, btn_h), {"table_id": active_lobby_tid})
		_register_hit("take_pocket", Rect2(dx + (w3 + M.SP_4) * 2.0, row1_y, dw - (w3 + M.SP_4) * 2.0, btn_h))
	else:
		var primary_w := floorf((dw - M.SP_4) * 0.58)
		_register_hit("open_or_resume", Rect2(dx, row1_y, primary_w, btn_h), {"has_active": has_active})
		_register_hit("take_pocket", Rect2(dx + primary_w + M.SP_4, row1_y, dw - primary_w - M.SP_4, btn_h))

	# Row 2: Permission-gated Copy / Edit / Remix / Spectate
	var sec_btns: Array[Dictionary] = []
	if not _room_tables.is_empty():
		sec_btns.append({"key": "spectate_first", "label": "围观", "tone": "normal"})
	if bool(perms.get("can_copy", false)):
		sec_btns.append({"key": "copy_box", "label": "复制", "tone": "normal"})
	if bool(perms.get("can_edit", false)):
		sec_btns.append({"key": "edit_box", "label": "编辑", "tone": "gold"})
	if bool(perms.get("can_remix", false)):
		sec_btns.append({"key": "remix_box", "label": "二创", "tone": "mint"})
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

	# Header buttons right-to-left: [离席退桌] --12px detent-- [收起] [说明书]
	var leave_w := 56.0 if is_tiny else 68.0
	var hide_w := 44.0 if is_tiny else 56.0
	var man_w := 52.0 if is_tiny else 60.0
	var leave_r := Rect2(px + pw - pad - leave_w, py + pad, leave_w, hdr_h)
	var hide_r := Rect2(leave_r.position.x - M.SP_12 - hide_w, py + pad, hide_w, hdr_h)
	var man_r := Rect2(hide_r.position.x - M.SP_4 - man_w, py + pad, man_w, hdr_h)
	_register_hit("leave_or_end_playtest", leave_r)
	_register_hit("hide_window", hide_r)
	_register_hit("toggle_manual", man_r)

	var body_y := py + pad + hdr_h + M.SP_8
	var body_h := maxf(80.0, py + ph - pad - body_y)
	var split_g := M.SP_8 if is_tiny else M.SP_12
	var inner_w := pw - pad * 2.0
	var board_w := floorf((inner_w - split_g) * (0.52 if is_tiny else 0.56))
	var cam_h := 20.0
	var cam_y := body_y
	var cam_w := floorf((board_w - M.SP_4 * 3.0) / 4.0)
	for ci in range(3):
		_register_hit("cam_view_%d" % ci, Rect2(px + pad + float(ci) * (cam_w + M.SP_4), cam_y, cam_w, cam_h), {"idx": ci})
	_register_hit("cam_reset", Rect2(px + pad + 3.0 * (cam_w + M.SP_4), cam_y, board_w - 3.0 * (cam_w + M.SP_4), cam_h))

	_board_rect = Rect2(px + pad, body_y + cam_h + M.SP_4, board_w, maxf(56.0, body_h - cam_h - M.SP_4))
	_dock_rect = Rect2(_board_rect.end.x + split_g, body_y, maxf(120.0, px + pw - pad - (_board_rect.end.x + split_g)), body_h)

	if board_stage != null:
		board_stage.visible = is_open and not _show_manual_sheet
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
		_register_hit("close_manual", Rect2(_manual_rect.end.x - 58.0, _manual_rect.position.y + 8.0, 50.0, 22.0))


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
						var sd := seats[si] as Dictionary
						var pr := Rect2(cr.position.x, cy, item_w, bh)
						if pr.end.y >= cr.position.y and pr.position.y <= cr.end.y:
							_register_hit("target_player_%d" % si, pr.intersection(cr), {"seat_id": String(sd.get("seat_id", ""))})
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
			var card_h := 38.0 if is_tiny else 44.0
			for hi in range(hand.size()):
				var hd := hand[hi] as Dictionary
				var hr := Rect2(cr.position.x, cy, item_w, card_h)
				if hr.end.y >= cr.position.y and hr.position.y <= cr.end.y:
					_register_hit("hand_card_%d" % hi, hr.intersection(cr), hd.duplicate(true))
				cy += card_h + M.SP_4
				total_h += card_h + M.SP_4

			# Submit answer box if legal
			var has_ans := false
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
			{"id": "free_move", "label": "点选棋子再点格位移动"},
			{"id": "free_draw", "label": "自由摸一张牌"},
			{"id": "free_reveal", "label": "亮出首张手牌"},
			{"id": "free_shuffle", "label": "洗牌"},
			{"id": "free_roll", "label": "自由掷骰"},
			{"id": "free_tag", "label": "点击格位切换涨潮标记"},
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
	var close_w := 44.0 if is_tiny else 52.0
	_register_hit("close_modal", Rect2(px + pw - pad - close_w, py + pad, close_w, hdr_h))
	_register_hit("studio_back", Rect2(px + pw - pad - close_w - M.SP_4 - back_w, py + pad, back_w, hdr_h))

	# 4 Studio tabs
	var tab_y := py + pad + hdr_h + M.SP_4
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
			if lr.end.y >= _studio_body_rect.position.y and lr.position.y <= _studio_body_rect.end.y:
				_register_hit("studio_lic_%s" % lic_id, lr.intersection(_studio_body_rect), {"license": lic_id})
		cy += row_h + M.SP_8
		total_h += row_h + M.SP_8

		# Game selector + Add Game
		var games: Array = _draft_box.get("games", []) as Array if _draft_box.get("games") is Array else []
		var g_cnt := games.size()
		var gx := bx
		for gi in range(mini(g_cnt, 4)):
			var gr := Rect2(gx, cy, 74.0, row_h)
			if gr.end.y >= _studio_body_rect.position.y and gr.position.y <= _studio_body_rect.end.y:
				_register_hit("studio_game_%d" % gi, gr.intersection(_studio_body_rect), {"idx": gi})
			gx += 78.0
		var add_g_r := Rect2(minf(gx, bx + bw - 64.0), cy, 64.0, row_h)
		if add_g_r.end.y >= _studio_body_rect.position.y and add_g_r.position.y <= _studio_body_rect.end.y:
			_register_hit("studio_add_game", add_g_r.intersection(_studio_body_rect))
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
		var bw2 := floorf((bw - M.SP_4 * 2.0) / 3.0)
		_register_hit("studio_board_flat", Rect2(bx, cy, bw2, row_h).intersection(_studio_body_rect))
		_register_hit("studio_board_3d", Rect2(bx + bw2 + M.SP_4, cy, bw2, row_h).intersection(_studio_body_rect))
		_register_hit("studio_add_stop", Rect2(bx + (bw2 + M.SP_4) * 2.0, cy, bw - (bw2 + M.SP_4) * 2.0, row_h).intersection(_studio_body_rect))
		cy += row_h + M.SP_4
		total_h += row_h + M.SP_4

		var hw_b := floorf((bw - M.SP_4) * 0.5)
		_register_hit("studio_import_sketch", Rect2(bx, cy, hw_b, row_h).intersection(_studio_body_rect))
		_register_hit("studio_toggle_tide_block", Rect2(bx + hw_b + M.SP_4, cy, bw - hw_b - M.SP_4, row_h).intersection(_studio_body_rect))
		cy += row_h + M.SP_8
		total_h += row_h + M.SP_8

		var board_d: Dictionary = _draft_box.get("board", {}) as Dictionary if _draft_box.get("board") is Dictionary else {}
		var stops: Array = board_d.get("stops", []) as Array if board_d.get("stops") is Array else []
		for si in range(stops.size()):
			var sr := Rect2(bx, cy, bw, row_h)
			if sr.end.y >= _studio_body_rect.position.y and sr.position.y <= _studio_body_rect.end.y:
				_register_hit("studio_stop_tag_%d" % si, Rect2(bx + bw - 92.0, cy, 92.0, row_h).intersection(_studio_body_rect), {"idx": si})
			cy += row_h + M.SP_4
			total_h += row_h + M.SP_4

	elif _studio_tab == "kit":
		var sw3 := floorf((bw - M.SP_4 * 2.0) / 3.0)
		_register_hit("kit_sub_piece", Rect2(bx, cy, sw3, row_h).intersection(_studio_body_rect))
		_register_hit("kit_sub_card", Rect2(bx + sw3 + M.SP_4, cy, sw3, row_h).intersection(_studio_body_rect))
		_register_hit("kit_sub_dice", Rect2(bx + (sw3 + M.SP_4) * 2.0, cy, bw - (sw3 + M.SP_4) * 2.0, row_h).intersection(_studio_body_rect))
		cy += row_h + M.SP_8
		total_h += row_h + M.SP_8

		var kit: Dictionary = _draft_box.get("shared_kit", {}) as Dictionary if _draft_box.get("shared_kit") is Dictionary else {}
		if _studio_kit_subtab == "dice":
			var dice_arr: Array = kit.get("dice_templates", []) as Array if kit.get("dice_templates") is Array else []
			if not dice_arr.is_empty():
				var d0 := dice_arr[0] as Dictionary
				var faces: Array = d0.get("faces", []) as Array if d0.get("faces") is Array else []
				cy += 20.0
				total_h += 20.0
				for fi in range(faces.size()):
					var minus_r := Rect2(bx + bw - 56.0, cy, 24.0, row_h)
					var plus_r := Rect2(bx + bw - 28.0, cy, 24.0, row_h)
					if minus_r.end.y >= _studio_body_rect.position.y and minus_r.position.y <= _studio_body_rect.end.y:
						_register_hit("die_w_minus_%d" % fi, minus_r.intersection(_studio_body_rect), {"face_idx": fi})
						_register_hit("die_w_plus_%d" % fi, plus_r.intersection(_studio_body_rect), {"face_idx": fi})
					cy += row_h + M.SP_4
					total_h += row_h + M.SP_4
		elif _studio_kit_subtab == "card":
			_register_hit("kit_add_card", Rect2(bx, cy, 96.0, row_h).intersection(_studio_body_rect))
			cy += row_h + M.SP_4
			total_h += row_h + M.SP_4
			var cards_a: Array = kit.get("card_templates", []) as Array if kit.get("card_templates") is Array else []
			for ci in range(cards_a.size()):
				var cr_k := Rect2(bx + bw - 82.0, cy, 82.0, row_h)
				if cr_k.end.y >= _studio_body_rect.position.y and cr_k.position.y <= _studio_body_rect.end.y:
					_register_hit("kit_card_target_%d" % ci, cr_k.intersection(_studio_body_rect), {"idx": ci})
				cy += row_h + M.SP_4
				total_h += row_h + M.SP_4
		else:
			_register_hit("kit_add_piece", Rect2(bx, cy, 96.0, row_h).intersection(_studio_body_rect))
			cy += row_h + M.SP_4
			total_h += row_h + M.SP_4
			var pieces_a: Array = kit.get("piece_templates", []) as Array if kit.get("piece_templates") is Array else []
			for pi in range(pieces_a.size()):
				var pr_k := Rect2(bx + bw - 88.0, cy, 88.0, row_h)
				if pr_k.end.y >= _studio_body_rect.position.y and pr_k.position.y <= _studio_body_rect.end.y:
					_register_hit("kit_piece_skill_%d" % pi, pr_k.intersection(_studio_body_rect), {"idx": pi})
				cy += row_h + M.SP_4
				total_h += row_h + M.SP_4

	elif _studio_tab == "rules":
		_register_hit("studio_add_rule", Rect2(bx, cy, 118.0, row_h).intersection(_studio_body_rect))
		cy += row_h + M.SP_8
		total_h += row_h + M.SP_8
		var gd := _get_studio_active_game()
		var rules: Array = gd.get("rules", []) as Array if gd.get("rules") is Array else []
		for ri in range(rules.size()):
			var del_r := Rect2(bx + bw - 48.0, cy, 48.0, row_h)
			if del_r.end.y >= _studio_body_rect.position.y and del_r.position.y <= _studio_body_rect.end.y:
				_register_hit("studio_del_rule_%d" % ri, del_r.intersection(_studio_body_rect), {"idx": ri})
			cy += row_h + M.SP_4
			total_h += row_h + M.SP_4

	_studio_max = maxf(0.0, total_h - _studio_body_rect.size.y)
	_studio_scroll = clampf(_studio_scroll, 0.0, _studio_max)
	_studio_sb.configure(Rect2(_studio_body_rect.end.x - 6.0, _studio_body_rect.position.y + 4.0, 4.0, _studio_body_rect.size.y - 8.0), maxf(_studio_body_rect.size.y, total_h), _studio_body_rect.size.y, _studio_scroll, _studio_max)


func _place_studio_input(le: LineEdit, r: Rect2) -> void:
	if r.position.y >= _studio_body_rect.position.y - 2.0 and r.end.y <= _studio_body_rect.end.y + 2.0:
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


# ==============================================================================
# Input Handling
# ==============================================================================
func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return

	# Scrollbar drag handling first
	if screen_mode == "lobby":
		var sb_r := _lobby_list_sb.handle_event(event, Vector2.ZERO, _lobby_list_scroll, _lobby_list_max)
		if bool(sb_r.get("consumed", false)):
			_lobby_list_scroll = float(sb_r["scroll"])
			_compute_layout()
			queue_redraw()
			accept_event()
			return
	elif screen_mode == "play":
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
		IsleScrollbarDragScript.apply_cursor(self, [_lobby_list_sb, _dock_sb, _studio_sb])
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		var mp := mb.position
		if _kstate.update(self, mb, _hit_rects):
			queue_redraw()
		if mb.pressed and (mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN):
			var delta_s := -24.0 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 24.0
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
		"install_starter":
			ensure_starter_requested.emit()
		"mode_rules":
			_selected_play_mode = "rules"
			queue_redraw()
		"mode_free":
			_selected_play_mode = "free"
			queue_redraw()
		"open_or_resume":
			if bool(payload.get("has_active", false)) and not _active_table_id.is_empty() and not _active_view.is_empty():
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
		"studio_board_flat":
			if _draft_box.get("board") is Dictionary:
				(_draft_box["board"] as Dictionary)["kind"] = "flat"
				queue_redraw()
		"studio_board_3d":
			if _draft_box.get("board") is Dictionary:
				(_draft_box["board"] as Dictionary)["kind"] = "voxel_3d"
				queue_redraw()
		"studio_import_sketch":
			if ugc_registry != null and ugc_registry.has_method("list_woodcraft_sketches"):
				var sks: Array = ugc_registry.call("list_woodcraft_sketches") as Array
				if not sks.is_empty() and _draft_box.get("board") is Dictionary:
					var first_sk := sks[0] as Dictionary
					var bd_s := _draft_box["board"] as Dictionary
					var in_sk: Dictionary = bd_s.get("inline_sketches", {}) as Dictionary if bd_s.get("inline_sketches") is Dictionary else {}
					var sk_key := "sketch_%d" % (in_sk.size() + 1)
					in_sk[sk_key] = {
						"name": String(first_sk.get("name", "木作模型")),
						"dim": int(first_sk.get("dim", 12)),
						"mount_mode": String(first_sk.get("mount_mode", "ground")),
						"rle": String(first_sk.get("rle", "")),
					}
					bd_s["inline_sketches"] = in_sk
					bd_s["kind"] = "voxel_3d"
					_studio_error = ""
				else:
					_studio_error = "木作草图册暂无已存草图"
				queue_redraw()
		"studio_toggle_tide_block":
			var gd_t := _get_studio_active_game()
			if not gd_t.is_empty():
				var tdefs: Dictionary = gd_t.get("terrain_defs", {}) as Dictionary if gd_t.get("terrain_defs") is Dictionary else {}
				var ht: Dictionary = tdefs.get("high_tide_closed", {"label": "涨潮封路", "move_cost": 1, "blocked": true}) as Dictionary
				ht["blocked"] = not bool(ht.get("blocked", true))
				tdefs["high_tide_closed"] = ht
				gd_t["terrain_defs"] = tdefs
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
						"default_terrain_tags": ["shore"],
					})
					if not prev_id.is_empty():
						((st_a[-2] as Dictionary)["neighbours"] as Array).append(sid_new)
					bd["stops"] = st_a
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
				ca.append({
					"id": "card_new_%d" % ci_n,
					"name": "新卡牌 %d" % ci_n,
					"front_text": "获得 1 分",
					"back_label": "自制牌",
					"color_hex": "#EFE7D6",
					"tags": ["action"],
					"target_kind": "none",
					"cost": {},
					"cond": [],
					"effects": [{"op": "add_score", "delta": 1}],
				})
				kit_c["card_templates"] = ca
				_compute_layout()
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
					"skills": [],
				})
				kit_p["piece_templates"] = pa
				_compute_layout()
				queue_redraw()
		"studio_add_rule":
			var gd_r := _get_studio_active_game()
			if not gd_r.is_empty():
				var ra: Array = gd_r.get("rules", []) as Array if gd_r.get("rules") is Array else []
				if ra.size() < Schema.MAX_RULES_PER_GAME:
					var preset := RULE_EVENT_PRESETS[ra.size() % RULE_EVENT_PRESETS.size()]
					ra.append({
						"id": "r_custom_%d" % (ra.size() + 1),
						"event": String(preset["event"]),
						"priority": 10,
						"cond": (preset["cond"] as Array).duplicate(true),
						"actions": (preset["actions"] as Array).duplicate(true),
					})
					gd_r["rules"] = ra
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
			_status_banner = "请点选目标（%s）以打出《%s》" % [
				"落子位" if tk == "stop" else ("棋子" if tk == "piece" else "席位"),
				String(payload.get("name", "")),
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
				_status_banner = "在棋盘上点选任意棋子再点目标格位"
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
				_status_banner = "在棋盘上点击任意格位切换涨潮标记"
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
	elif hit_key.begins_with("studio_stop_tag_"):
		var si := int(payload.get("idx", 0))
		var stops: Array = (_draft_box.get("board", {}) as Dictionary).get("stops", []) as Array
		if si >= 0 and si < stops.size():
			var sd := stops[si] as Dictionary
			var tags: Array = sd.get("default_terrain_tags", []) as Array if sd.get("default_terrain_tags") is Array else []
			if tags.has("high_tide_closed"):
				tags.erase("high_tide_closed")
				if not tags.has("lighthouse"):
					tags.append("lighthouse")
			elif tags.has("lighthouse"):
				tags.erase("lighthouse")
			else:
				tags.append("high_tide_closed")
			sd["default_terrain_tags"] = tags
			queue_redraw()
	elif hit_key.begins_with("die_w_minus_") or hit_key.begins_with("die_w_plus_"):
		var fi := int(payload.get("face_idx", 0))
		var delta_w := -1.0 if hit_key.begins_with("die_w_minus_") else 1.0
		var dice_a: Array = (_draft_box.get("shared_kit", {}) as Dictionary).get("dice_templates", []) as Array
		if not dice_a.is_empty():
			var faces: Array = (dice_a[0] as Dictionary).get("faces", []) as Array
			if fi >= 0 and fi < faces.size():
				var fd := faces[fi] as Dictionary
				fd["weight"] = maxf(0.0, float(fd.get("weight", 1.0)) + delta_w)
				var eff := Schema.compute_effective_dice(dice_a[0] as Dictionary, [])
				_studio_error = "" if bool(eff.get("ok", false)) else "骰面总权重不能为 0，保存已拦截"
				queue_redraw()
	elif hit_key.begins_with("kit_card_target_"):
		var ci := int(payload.get("idx", 0))
		var cards_a: Array = (_draft_box.get("shared_kit", {}) as Dictionary).get("card_templates", []) as Array
		if ci >= 0 and ci < cards_a.size():
			var cd := cards_a[ci] as Dictionary
			var cycle := ["none", "stop", "piece", "player"]
			var cur_i := cycle.find(String(cd.get("target_kind", "none")))
			cd["target_kind"] = cycle[(cur_i + 1) % cycle.size()]
			queue_redraw()
	elif hit_key.begins_with("kit_piece_skill_"):
		var pi := int(payload.get("idx", 0))
		var pieces_a: Array = (_draft_box.get("shared_kit", {}) as Dictionary).get("piece_templates", []) as Array
		if pi >= 0 and pi < pieces_a.size():
			var pd := pieces_a[pi] as Dictionary
			var sks: Array = pd.get("skills", []) as Array if pd.get("skills") is Array else []
			if sks.is_empty():
				sks.append({"id": "sk_boost", "name": "顺风借帆", "trigger": "active", "cooldown": 1, "cost": {}, "cond": [], "effects": [{"op": "add_score", "delta": 1}]})
			else:
				sks.clear()
			pd["skills"] = sks
			queue_redraw()
	elif hit_key.begins_with("studio_del_rule_"):
		var ri := int(payload.get("idx", 0))
		var gd_d := _get_studio_active_game()
		var ra_d: Array = gd_d.get("rules", []) as Array if gd_d.get("rules") is Array else []
		if ri >= 0 and ri < ra_d.size():
			ra_d.remove_at(ri)
			gd_d["rules"] = ra_d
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
	if icon_name.is_empty():
		var face := M.draw_keycap(self, r, tone, _kstate.is_pressed(key), _kstate.is_hovered(key))
		var f := M.get_body_font()
		if f != null:
			var col := M.COL_ON_INK if tone in ["mint", "coral"] else M.COL_INK_DEEP
			M.draw_text(self, f, Vector2(face.position.x + 2.0, M.text_baseline_y(face.position.y, face.size.y, 12)), M.fit_text_px(label, face.size.x - 4.0, 12), HORIZONTAL_ALIGNMENT_CENTER, face.size.x - 4.0, 12, col)
	else:
		M.draw_icon_keycap(self, r, icon_name, label, tone, _kstate.is_pressed(key), _kstate.is_hovered(key))


func _draw_lobby_screen(f: Font) -> void:
	var pad := M.SP_8 if _is_compact else M.SP_12
	var px := _panel_rect.position.x
	var py := _panel_rect.position.y
	M.draw_rainbow_emblem(self, Vector2(px + pad, py + pad + 5.0), 10.0)
	M.draw_text(self, f, Vector2(px + pad + 24.0, M.text_baseline_y(py + pad, M.H_KEY_SM, 12)), "棋牌桌游室", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
	_draw_btn("close_modal", "收起", "normal")

	# Left column: Box library
	M.draw_lcd_screen(self, _lobby_list_rect, false, true)
	M.draw_text(self, f, Vector2(_lobby_list_rect.position.x + M.SP_8, _lobby_list_rect.position.y + 16.0), "桌游盒收藏 (%d)" % _box_list.size(), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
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
	_lobby_list_sb.draw(self, M.COL_RULE, M.COL_LO, M.COL_LINE, M.COL_INK_DEEP)
	_draw_btn("new_box", "新建桌游盒", "coral")
	if _hit_rects.has("install_starter"):
		_draw_btn("install_starter", "领潮桥湾", "mint")

	# Right column: Inspector
	M.draw_lcd_screen(self, _lobby_detail_rect, false, true)
	var dx := _lobby_detail_rect.position.x + M.SP_8
	var dy := _lobby_detail_rect.position.y + M.SP_8
	var dw := _lobby_detail_rect.size.x - M.SP_16
	if _selected_box_assembled.is_empty():
		M.draw_empty_state(self, _lobby_detail_rect, "book", "选择或新建桌游盒", "内置《潮桥湾》支持一盒两玩")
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
		M.draw_text(self, f, Vector2(dx, dy + 47.0), M.fit_text_px(sum_s, dw, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_INK)

	var games: Array = _selected_box_assembled.get("games", []) as Array if _selected_box_assembled.get("games") is Array else []
	for gi in range(mini(games.size(), 4)):
		var gd := games[gi] as Dictionary
		var active_g := String(gd.get("game_id", "")) == _selected_game_id
		_draw_btn("pick_game_%d" % gi, String(gd.get("name", "玩法")), "mint" if active_g else "normal")

	_draw_btn("mode_rules", "规则模式", "mint" if _selected_play_mode == "rules" else "normal")
	_draw_btn("mode_free", "自由模式", "gold" if _selected_play_mode == "free" else "normal")

	for pi in range(mini(_invitable_peers.size(), 2)):
		var pk := "invite_peer_%d" % pi
		if _hit_rects.has(pk):
			_draw_btn(pk, "邀请 %s" % String(_invitable_peers[pi].get("name", "旅人")), "normal")

	if not _status_banner.is_empty():
		var st_y := _lobby_detail_rect.end.y - M.H_KEY_SM * 2.0 - M.SP_20
		M.draw_text(self, f, Vector2(dx, st_y), M.fit_text_px(_status_banner, dw, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_DANGER)

	var has_active := bool((_hit_payloads.get("open_or_resume", {}) as Dictionary).get("has_active", false))
	_draw_btn("open_or_resume", "回到对局" if has_active else "开桌游玩", "coral")
	if _hit_rects.has("start_lobby_match"):
		_draw_btn("start_lobby_match", "开始对局", "mint")
	_draw_btn("take_pocket", "收入口袋", "normal")
	for sk in ["spectate_first", "copy_box", "edit_box", "remix_box"]:
		if _hit_rects.has(sk):
			var sp := _hit_payloads.get(sk, {}) as Dictionary
			_draw_btn(sk, String(sp.get("label", "")), String(sp.get("tone", "normal")))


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
	M.draw_text(self, f, Vector2(px + pad, M.text_baseline_y(py + pad, M.H_KEY_SM, 12)), M.fit_text_px(hdr_txt, maxf(80.0, left_lim - (px + pad)), 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)

	_draw_btn("toggle_manual", "说明书", "gold" if _show_manual_sheet else "normal")
	_draw_btn("hide_window", "收起", "normal")
	_draw_btn("leave_or_end_playtest", "回工坊" if _is_playtest_session else "退桌", "coral")

	# Camera preset strip buttons drawn on panel (top-left of board)
	var cam_labels := ["斜视", "正面", "俯视"]
	var cur_vi := board_stage.view_idx if board_stage != null else 0
	for ci in range(3):
		_draw_btn("cam_view_%d" % ci, cam_labels[ci], "mint" if ci == cur_vi else "normal")
	_draw_btn("cam_reset", "复位", "normal")

	# Right dock
	M.draw_lcd_screen(self, _dock_rect, false, true)
	for td in _get_play_dock_tabs():
		var tid := String(td["id"])
		_draw_btn("dock_tab_%s" % tid, String(td["label"]), "mint" if tid == _play_dock_tab else "normal")

	# Compact always-visible seat score & opponent hand-count strip (never reveals opponent card faces!)
	var strip_seats: Array = _active_view.get("seats", []) as Array if _active_view.get("seats") is Array else []
	var strip_scores: Dictionary = _active_view.get("scores", {}) as Dictionary if _active_view.get("scores") is Dictionary else {}
	var strip_turn := String(_active_view.get("turn_seat", ""))
	if not strip_seats.is_empty():
		var parts: PackedStringArray = PackedStringArray()
		for sv in strip_seats:
			if sv is Dictionary:
				var sd := sv as Dictionary
				var s_sid := String(sd.get("seat_id", ""))
				var s_nm := String(sd.get("display_name", sd.get("name", s_sid)))
				var s_sc := int(strip_scores.get(s_sid, 0))
				var s_hc := int(sd.get("hand_count", 0))
				var mark := "▶" if s_sid == strip_turn else ""
				parts.append("%s%s %d分·%d牌" % [mark, s_nm, s_sc, s_hc])
		var strip_y := _dock_content_rect.position.y - 4.0
		M.draw_text(self, f, Vector2(_dock_content_rect.position.x + 2.0, strip_y), M.fit_text_px("  ".join(parts), _dock_content_rect.size.x - 4.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_INK)

	_draw_play_dock_content(f)

	if not _is_spectator():
		_draw_btn("quick_draw", "摸牌", "normal")
		_draw_btn("quick_roll", "掷骰", "gold")
		_draw_btn("quick_end_turn", "结束回合", "coral")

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
			var card_h := 38.0 if _is_compact else 44.0
			if hand.is_empty() and sk_i == 0:
				M.draw_text(self, f, Vector2(cr.position.x + 4.0, cr.position.y + 18.0), "暂无手牌，可点下方摸牌或点棋盘移子", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
			for hi in range(hand.size()):
				var hk := "hand_card_%d" % hi
				if _hit_rects.has(hk):
					var hr: Rect2 = _hit_rects[hk] as Rect2
					var hd := hand[hi] as Dictionary
					var is_sel_c := String(hd.get("card_uid", "")) == _pending_card_uid
					var face := M.draw_tinted_keycap(self, hr, Color("#F4ECD8") if not is_sel_c else M.COL_ON, _kstate.is_pressed(hk), _kstate.is_hovered(hk))
					M.draw_text(self, f, Vector2(face.position.x + 6.0, face.position.y + 14.0), M.fit_text_px(String(hd.get("name", "卡牌")), face.size.x - 12.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
					if face.size.y >= 28.0:
						M.draw_text(self, f, Vector2(face.position.x + 6.0, face.end.y - 3.0), M.fit_text_px(String(hd.get("front_text", "")), face.size.x - 12.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP if is_sel_c else M.COL_SCREEN_DIM)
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
		for sv in (_active_view.get("seats", []) as Array):
			if sv is Dictionary:
				var sd := sv as Dictionary
				var sid := String(sd.get("seat_id", ""))
				var nm := String(sd.get("display_name", sd.get("name", sid)))
				var sc_v := int(scores.get(sid, sd.get("score", 0)))
				var hc := int(sd.get("hand_count", 0))
				var cur_mk := "▶ " if sid == String(_active_view.get("turn_seat", "")) else ""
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
	_draw_btn("close_manual", "关闭", "normal")
	var body_r := Rect2(_manual_rect.position.x + 12.0, _manual_rect.position.y + 36.0, _manual_rect.size.x - 24.0, _manual_rect.size.y - 48.0)
	M.draw_lcd_screen(self, body_r, false, false)
	var manual_s := String(_active_view.get("manual", "在棋盘上点选棋子与高亮格位即可游玩。"))
	var lines := M.wrap_text_px(manual_s, body_r.size.x - 16.0, 12)
	var y_m := body_r.position.y + 18.0
	for ln in lines:
		if y_m > body_r.end.y - 6.0:
			break
		M.draw_text(self, f, Vector2(body_r.position.x + 8.0, y_m), ln, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_INK)
		y_m += 18.0


func _draw_studio_screen(f: Font) -> void:
	var pad := M.SP_8 if _is_compact else M.SP_12
	var px := _panel_rect.position.x
	var py := _panel_rect.position.y
	var title_s := "二创工坊（署名不可改）" if _studio_mode == "remix" else ("编辑桌游盒" if _studio_mode == "edit" else "新建桌游盒")
	M.draw_rainbow_emblem(self, Vector2(px + pad, py + pad + 5.0), 10.0)
	M.draw_text(self, f, Vector2(px + pad + 24.0, M.text_baseline_y(py + pad, M.H_KEY_SM, 12)), title_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
	_draw_btn("studio_back", "回大厅", "normal")
	_draw_btn("close_modal", "收起", "normal")

	for td in STUDIO_TABS:
		var tid := String(td["id"])
		_draw_btn("studio_tab_%s" % tid, String(td["label"]), "mint" if tid == _studio_tab else "normal")

	M.draw_lcd_screen(self, _studio_body_rect, false, true)
	var bx := _studio_body_rect.position.x + M.SP_8
	var bw := _studio_body_rect.size.x - M.SP_16 - 8.0
	var cy := _studio_body_rect.position.y + M.SP_8 - _studio_scroll
	var row_h := M.H_KEY_SM

	if _studio_tab == "box":
		M.draw_text(self, f, Vector2(bx, M.text_baseline_y(cy, row_h, 12)), "盒子名称", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
		cy += row_h + M.SP_4
		M.draw_text(self, f, Vector2(bx, M.text_baseline_y(cy, row_h, 12)), "盒子简介", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
		cy += row_h + M.SP_8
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
		M.draw_text(self, f, Vector2(bx, M.text_baseline_y(cy, row_h, 12)), "玩法名称", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
		cy += row_h + M.SP_4
		M.draw_text(self, f, Vector2(bx, M.text_baseline_y(cy, row_h, 12)), "说明书", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
		cy += row_h + M.SP_8
		var lin: Dictionary = _draft_box.get("lineage", {}) as Dictionary if _draft_box.get("lineage") is Dictionary else {}
		var attr_s := "署名链：%s" % String(lin.get("original_author_name", local_display_name))
		if lin.get("ancestors") is Array and not (lin["ancestors"] as Array).is_empty():
			attr_s += " → %s（不可删改）" % local_display_name
		if cy + 14.0 <= _studio_body_rect.end.y:
			M.draw_text(self, f, Vector2(bx, cy + 12.0), M.fit_text_px(attr_s, bw, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)

	elif _studio_tab == "board":
		var b_kind := String((_draft_box.get("board", {}) as Dictionary).get("kind", "flat"))
		_draw_btn("studio_board_flat", "平面棋盘", "mint" if b_kind == "flat" else "normal")
		_draw_btn("studio_board_3d", "立体木作", "mint" if b_kind == "voxel_3d" else "normal")
		_draw_btn("studio_add_stop", "+ 落子位", "gold")
		cy += row_h + M.SP_4
		var gd_tb := _get_studio_active_game()
		var tdefs_b: Dictionary = gd_tb.get("terrain_defs", {}) as Dictionary if gd_tb.get("terrain_defs") is Dictionary else {}
		var ht_blk := bool((tdefs_b.get("high_tide_closed", {}) as Dictionary).get("blocked", true))
		_draw_btn("studio_import_sketch", "导入木作草图", "normal")
		_draw_btn("studio_toggle_tide_block", "涨潮封路：阻挡" if ht_blk else "涨潮封路：可通", "mint" if ht_blk else "normal")
		cy += row_h + M.SP_8
		var stops: Array = (_draft_box.get("board", {}) as Dictionary).get("stops", []) as Array
		for si in range(stops.size()):
			var sd := stops[si] as Dictionary
			if cy + row_h >= _studio_body_rect.position.y and cy <= _studio_body_rect.end.y:
				var tgs := "·".join(PackedStringArray(sd.get("default_terrain_tags", []) as Array))
				var st_lbl := "%s（%s）" % [String(sd.get("name", "")), tgs if not tgs.is_empty() else "常规"]
				M.draw_text(self, f, Vector2(bx, M.text_baseline_y(cy, row_h, 12)), M.fit_text_px(st_lbl, bw - 96.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_INK)
				_draw_btn("studio_stop_tag_%d" % si, "切地形标", "normal")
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
				var hdr_d := "%s · 实时归一概率" % String(d0.get("name", "骰子")) if eff_ok else "总权重为 0，已拦截保存！"
				M.draw_text(self, f, Vector2(bx, cy + 14.0), M.fit_text_px(hdr_d, bw, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT if eff_ok else M.COL_DANGER)
				cy += 20.0
				var faces: Array = d0.get("faces", []) as Array if d0.get("faces") is Array else []
				var eff_faces: Array = eff.get("faces", []) as Array if eff_ok else []
				for fi in range(faces.size()):
					var fd := faces[fi] as Dictionary
					var pct := float((eff_faces[fi] as Dictionary).get("probability_pct", 0.0)) if fi < eff_faces.size() else 0.0
					var w_val := float(fd.get("weight", 0.0))
					var w_str := ("%d" % int(roundf(w_val))) if absf(w_val - roundf(w_val)) < 0.001 else ("%.1f" % w_val)
					var line_f := "%s · 权%s → %.1f%%" % [String(fd.get("label", "")), w_str, pct]
					if cy + row_h >= _studio_body_rect.position.y and cy <= _studio_body_rect.end.y:
						M.draw_text(self, f, Vector2(bx, M.text_baseline_y(cy, row_h, 12)), M.fit_text_px(line_f, bw - 62.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_INK)
						_draw_btn("die_w_minus_%d" % fi, "-", "normal")
						_draw_btn("die_w_plus_%d" % fi, "+", "normal")
					cy += row_h + M.SP_4
		elif _studio_kit_subtab == "card":
			_draw_btn("kit_add_card", "+ 新增卡牌", "gold")
			cy += row_h + M.SP_4
			var cards_a: Array = kit.get("card_templates", []) as Array if kit.get("card_templates") is Array else []
			for ci in range(cards_a.size()):
				var cd := cards_a[ci] as Dictionary
				if cy + row_h >= _studio_body_rect.position.y and cy <= _studio_body_rect.end.y:
					M.draw_text(self, f, Vector2(bx, M.text_baseline_y(cy, row_h, 12)), M.fit_text_px(String(cd.get("name", "")), bw - 88.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_INK)
					var tk_zh := String(TARGET_KIND_LABELS.get(String(cd.get("target_kind", "none")), "无目标"))
					_draw_btn("kit_card_target_%d" % ci, "目标：%s" % tk_zh, "normal")
				cy += row_h + M.SP_4
		else:
			_draw_btn("kit_add_piece", "+ 新增棋子", "gold")
			cy += row_h + M.SP_4
			var pieces_a: Array = kit.get("piece_templates", []) as Array if kit.get("piece_templates") is Array else []
			for pi in range(pieces_a.size()):
				var pd := pieces_a[pi] as Dictionary
				var has_sk := pd.get("skills") is Array and not (pd["skills"] as Array).is_empty()
				if cy + row_h >= _studio_body_rect.position.y and cy <= _studio_body_rect.end.y:
					M.draw_text(self, f, Vector2(bx, M.text_baseline_y(cy, row_h, 12)), M.fit_text_px(String(pd.get("name", "")), bw - 92.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_INK)
					_draw_btn("kit_piece_skill_%d" % pi, "有技能" if has_sk else "加技能", "mint" if has_sk else "normal")
				cy += row_h + M.SP_4

	elif _studio_tab == "rules":
		_draw_btn("studio_add_rule", "+ 新增规则卡", "gold")
		cy += row_h + M.SP_8
		var gd_r := _get_studio_active_game()
		var rules: Array = gd_r.get("rules", []) as Array if gd_r.get("rules") is Array else []
		for ri in range(rules.size()):
			var rd := rules[ri] as Dictionary
			var ev_s := String(RULE_EVENT_LABELS.get(String(rd.get("event", "")), "对局事件"))
			var ac_n := (rd.get("actions", []) as Array).size() if rd.get("actions") is Array else 0
			if cy + row_h >= _studio_body_rect.position.y and cy <= _studio_body_rect.end.y:
				M.draw_text(self, f, Vector2(bx, M.text_baseline_y(cy, row_h, 12)), M.fit_text_px("当%s → 执行 %d 项动作" % [ev_s, ac_n], bw - 54.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_INK)
				_draw_btn("studio_del_rule_%d" % ri, "删除", "normal")
			cy += row_h + M.SP_4

	if not _studio_error.is_empty():
		var err_r := Rect2(bx, _studio_body_rect.end.y - 20.0, bw, 18.0)
		M._draw_round_box(self, err_r, Color("#FDEBE4"), M.COL_DANGER, 1, 3)
		M.draw_text(self, f, Vector2(err_r.position.x + 6.0, M.text_baseline_y(err_r.position.y, err_r.size.y, 12)), M.fit_text_px(_studio_error, err_r.size.x - 12.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_DANGER)

	_studio_sb.draw(self, M.COL_RULE, M.COL_LO, M.COL_LINE, M.COL_INK_DEEP)

	_draw_btn("studio_playtest_free", "自由试玩", "normal")
	_draw_btn("studio_playtest_rules", "规则试玩", "gold")
	_draw_btn("studio_save", "保存成品", "coral")
