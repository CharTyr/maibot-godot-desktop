extends Control
class_name IsleInteriorDecorUi
## Live 3D Interior Decorating Overlay (valley_owned_decor.gd craft x Rounded Millennium Hardware UI).
## - 2.4m local warm-sand 0.5m ruler grid projected in 3D around the active furniture piece
## - 2px Mint (#8FD6A0) / Crimson (#C2452F) trapezoidal footprint w/ 0.24s damped conflict shake
## - 0.88 translucent real 3D .glb preview ghost tracking mouse / arrow keys (R rotate, X stow, Esc done)
## - Floating 3-key action capsule: [放这] (single Coral CTA) / [旋转] / [收回] + conflict reason pill
## - Top-left Room Switcher + 8 Themes + 4 Floor Patterns; Top-right [晨/昼/暮/夜] pure visual light preview + [撤销] + [完成]
## - Centered bottom merged Storage + Pocket 48x48 3D-thumb shelf w/ category tabs & pagination (1320 & 540 zero-overflow!).

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleHomeScript = preload("res://scripts/isle/facilities/isle_home.gd")
const IsleRoomLayoutScript = preload("res://scripts/isle/world/isle_room_layout.gd")
const IsleInteriorSpecsScript = preload("res://scripts/isle/world/isle_interior_specs.gd")
const IsleInteriorStageScript = preload("res://scripts/isle/world/isle_interior_stage.gd")
const IsleItemModelForgeScript = preload("res://scripts/isle/world/isle_item_model_forge.gd")
const ValleyRoomFinishesScript = preload("res://scripts/valley_room_finishes.gd")
const ValleyToyboxSfxScript = preload("res://scripts/valley_toybox_sfx.gd")

signal interior_op_requested(op: Dictionary)
signal room_switch_requested(room_id: String)
signal room_draft_apply_requested(draft_id: String, draft: Dictionary)
signal room_draft_discard_requested(draft_id: String)
signal closed()

const MAX_UNDO: int = 64

const SHELF_TABS: Array[Dictionary] = [
	{"id": "all", "label": "全部", "icon": "folder"},
	{"id": "floor", "label": "家具", "icon": "sofa"},
	{"id": "surface", "label": "摆件", "icon": "lamp"},
	{"id": "wall", "label": "墙饰", "icon": "window"},
	{"id": "critter", "label": "生物", "icon": "butterfly"},
]
const COMPASS_8_ZH: Array[String] = ["朝南", "朝东南", "朝东", "朝东北", "朝北", "朝西北", "朝西", "朝西南"]

var game: Node = null
var kernel: Node = null
var catalog: ValleyCatalog = null
var db: IsleContentDBScript = null
var pockets: IslePocketsScript = null
var home: IsleHomeScript = null
var stage: IsleInteriorStageScript = null
var player_controller: Node = null
var player_actor: ValleyResidentActor = null
var thumb_baker: Variant = null

var is_open: bool = false
var _tier: int = M.TIER_DESKTOP
var _is_compact: bool = false
var _shelf_cat: String = "all"
var _shelf_page: int = 0
var _shelf_entries: Array[Dictionary] = [] # Aggregated Storage + Pocket decoratable items

# Active editing target: either placing a new item from shelf ("new") OR moving an existing room item ("move")
var _mode: String = "none" # "none" | "new" | "move"
var _active_item_id: String = ""
var _active_variant: String = ""
var _active_source: String = "storage"
var _active_source_idx: int = -1
var _active_move_uid: String = ""
var _cand_x2: int = -1
var _cand_z2: int = -1
var _cand_rot: int = 0
var _cand_world_pos: Variant = null
var _rot_pivot_xz: Vector2 = Vector2.ZERO
var _has_rot_pivot: bool = false
var _cand_check: Dictionary = {"ok": false, "reason": "", "label": ""}
var _shake_t: float = 0.0
var _pending_conflict_revert: bool = false
var _undo_stack: Array[Dictionary] = []
var _redo_stack: Array[Dictionary] = []
var _undo_room_id: String = ""
var _pending_op_ctx: Dictionary = {}
var _guest_pending_req_id: String = ""
var _guest_pending_kind: String = ""
var _guest_selection_gen: int = 0
var _guest_pending_gen: int = 0
var _guest_pending_since_ms: int = 0
var _last_decor_draw_sig: int = 0
var _cached_ui_root: Node = null
var _has_peek_slot: int = -1

# Press-hold-drag state (0.14s threshold) for tactile direct manipulation of placed furniture
var _drag_pending: bool = false
var _drag_active: bool = false
var _drag_uid: String = ""
var _drag_press_sec: float = 0.0
var _drag_press_pos: Vector2 = Vector2.ZERO
var _drag_orig_x2: int = 0
var _drag_orig_z2: int = 0
var _drag_orig_rot: int = 0
var _hidden_drag_uid: String = ""
var _hidden_stacked_uids: Array[String] = []

var _ghost_node: Node3D = null
var _ghost_sig: String = ""
var _ghost_mats: Array[ShaderMaterial] = []
var _ghost_std_mats: Array[StandardMaterial3D] = []
var _ghost_sprites: Array[Sprite3D] = []
var _ghost_local_aabb: AABB = AABB()
var _has_ghost_aabb: bool = false
var _ghost_dragging: bool = false

# G11 zero-mutation room_drafts preview state (never mutates home.rooms until player applies!)
var _available_room_drafts: Array[Dictionary] = []
var _injected_room_drafts: Array[Dictionary] = []
var _preview_draft_id: String = ""
var _preview_draft: Dictionary = {}
var _preview_draft_idx: int = -1
var _draft_ghost_root: Node3D = null
var _draft_ghost_mats: Array[ShaderMaterial] = []
var _draft_ghost_std_mats: Array[StandardMaterial3D] = []
var _draft_ghost_sprites: Array[Sprite3D] = []
var _draft_hidden_live_uids: Array[String] = []

# Layout hitboxes
var _tl_rect: Rect2 = Rect2()
var _room_prev_r: Rect2 = Rect2()
var _room_next_r: Rect2 = Rect2()
var _theme_btn_r: Rect2 = Rect2()
var _floor_btn_r: Rect2 = Rect2()

var _tr_rect: Rect2 = Rect2()
var _light_rect := Rect2()
var _undo_btn_r: Rect2 = Rect2()
var _redo_btn_r: Rect2 = Rect2()
var _done_btn_r: Rect2 = Rect2()

var _shelf_rect: Rect2 = Rect2()
var _shelf_tab_rects: Array[Rect2] = []
var _shelf_card_rects: Array[Dictionary] = []
var _shelf_pag_rects: Dictionary = {}
var _draft_toggle_r: Rect2 = Rect2()

var _capsule_rect: Rect2 = Rect2()
var _cap_place_r: Rect2 = Rect2()
var _cap_rot_r: Rect2 = Rect2()
var _cap_stow_r: Rect2 = Rect2()
var _draft_apply_r: Rect2 = Rect2()
var _draft_cycle_r: Rect2 = Rect2()
var _draft_discard_r: Rect2 = Rect2()
var _kstate: M.KeycapState = M.KeycapState.new()


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_PASS
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_process(false)
	if not resized.is_connected(_on_resized):
		resized.connect(_on_resized)


func _is_guest_co_decor() -> bool:
	return kernel != null and kernel.has_method("is_visiting_home") and bool(kernel.call("is_visiting_home")) and kernel.home_visit != null and String(kernel.home_visit.tier) == "full" and bool(kernel.home_visit.ready)


func _is_host_multiplayer() -> bool:
	return (not _is_guest_co_decor()) and kernel != null and kernel.has_method("is_home_multiplayer") and bool(kernel.call("is_home_multiplayer")) and kernel.home_visit != null


func _rot_step_deg(fast_90: bool) -> int:
	if _is_guest_co_decor():
		return 90
	return 90 if fast_90 else 45


func _has_guest_pending_op() -> bool:
	return not _guest_pending_req_id.is_empty()


func _clear_guest_pending_op() -> void:
	_guest_pending_req_id = ""
	_guest_pending_kind = ""
	_guest_pending_gen = 0
	_guest_pending_since_ms = 0


func _exit_tree() -> void:
	_reset_drag_state(true)
	clear_room_draft_preview()
	_clear_ghost()
	_undo_stack.clear()
	_pending_op_ctx.clear()
	_clear_guest_pending_op()
	_guest_selection_gen += 1
	_cand_world_pos = null
	_cached_ui_root = null


func _on_resized() -> void:
	if is_open:
		_compute_layout()
		queue_redraw()


func setup(
	p_game: Node,
	p_catalog: ValleyCatalog,
	p_db: IsleContentDBScript,
	p_pockets: IslePocketsScript,
	p_home: IsleHomeScript,
	p_stage: IsleInteriorStageScript,
	p_ctrl: Node,
	p_actor: ValleyResidentActor,
	p_baker: Variant = null
) -> void:
	game = p_game
	catalog = p_catalog
	db = p_db
	pockets = p_pockets
	home = p_home
	stage = p_stage
	player_controller = p_ctrl
	player_actor = p_actor
	thumb_baker = p_baker
	_has_peek_slot = -1


func _peek_pocket_slot(idx: int) -> Dictionary:
	if pockets == null or idx < 0 or idx >= pockets.slots.size():
		return {}
	if _has_peek_slot == -1:
		_has_peek_slot = 1 if pockets.has_method("peek_slot") else 0
	if _has_peek_slot == 1:
		return pockets.call("peek_slot", idx) as Dictionary
	return pockets.get_slot(idx)


func get_xray_focus_world() -> Variant:
	if is_open and _mode != "none" and _cand_world_pos is Vector3:
		return _cand_world_pos
	return null


func _push_undo(rec: Dictionary) -> void:
	var rid := String(rec.get("room_id", stage.room_id if stage != null else "main"))
	if _undo_room_id != rid:
		_undo_stack.clear()
		_redo_stack.clear()
		_undo_room_id = rid
	_redo_stack.clear()
	_undo_stack.append(rec)
	if _undo_stack.size() > MAX_UNDO:
		_undo_stack.remove_at(0)


func open_mode() -> void:
	if stage == null or not stage.is_active:
		return
	is_open = true
	visible = true
	set_process(true)
	_mode = "none"
	_active_item_id = ""
	_active_move_uid = ""
	_cand_world_pos = null
	_pending_conflict_revert = false
	_pending_op_ctx.clear()
	_clear_guest_pending_op()
	_guest_selection_gen += 1
	_shelf_page = 0
	_undo_stack.clear()
	_redo_stack.clear()
	_undo_room_id = stage.room_id
	_kstate.reset(self)
	clear_room_draft_preview()
	stage.set_decor_camera_mode(true)
	_rebuild_shelf_entries()
	_rebuild_room_drafts()
	_clear_ghost()
	_compute_layout()
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func close_mode() -> void:
	if not is_open:
		return
	_reset_drag_state(true)
	clear_room_draft_preview()
	is_open = false
	visible = false
	set_process(false)
	_mode = "none"
	_active_item_id = ""
	_active_move_uid = ""
	_cand_world_pos = null
	_pending_conflict_revert = false
	_pending_op_ctx.clear()
	_clear_guest_pending_op()
	_guest_selection_gen += 1
	_undo_stack.clear()
	_redo_stack.clear()
	_undo_room_id = ""
	_shelf_card_rects.clear()
	_shelf_pag_rects.clear()
	_kstate.reset(self)
	_clear_ghost()
	if stage != null:
		stage.set_decor_camera_mode(false)
	closed.emit()


func refresh() -> void:
	if not is_open:
		return
	if stage != null and stage.room_id != _undo_room_id:
		_undo_stack.clear()
		_redo_stack.clear()
		_undo_room_id = stage.room_id
		clear_room_draft_preview()
	_rebuild_shelf_entries()
	_rebuild_room_drafts()
	if _mode == "move":
		var still_exists := false
		if stage != null:
			for it_v in stage.get_room_items():
				if String((it_v as Dictionary).get("uid", "")) == _active_move_uid:
					still_exists = true
					break
		if not still_exists:
			_cancel_selection()
		else:
			_set_hidden_drag_node(_active_move_uid)
	elif _mode == "new":
		# Re-bind source index if item stack still exists (keep selection intact while guest ACK is in flight)
		var rebound := _find_matching_shelf_entry(_active_item_id, _active_variant)
		if rebound.is_empty():
			if _guest_pending_req_id.is_empty():
				_cancel_selection()
		else:
			_active_source = String(rebound["source"])
			_active_source_idx = int(rebound["source_idx"])
	_revalidate_candidate()
	_sync_ghost_transform()
	_compute_layout()
	queue_redraw()


func notify_interior_op_result(op: Dictionary, res: Dictionary) -> void:
	## Explicit commit callback from IsleKernel driving undo push, SFX, and selection clear accurately.
	if not is_open:
		_pending_op_ctx.clear()
		_clear_guest_pending_op()
		return
	var ctx := _pending_op_ctx.duplicate(true)
	_pending_op_ctx.clear()
	var ok := bool(res.get("ok", false))
	var kind := String(op.get("kind", ctx.get("kind", "")))
	if ok and bool(res.get("pending", false)):
		_guest_pending_req_id = String(res.get("id", ""))
		_guest_pending_kind = kind
		_guest_pending_gen = _guest_selection_gen
		_guest_pending_since_ms = Time.get_ticks_msec()
		ValleyPocketUiTheme.play_sfx("press", self)
		queue_redraw()
		return
	if not ok:
		if kind in ["place", "move"]:
			_shake_t = 0.24
			ValleyPocketUiTheme.play_sfx("deny", self)
		elif kind == "stow":
			ValleyPocketUiTheme.play_sfx("deny", self)
		queue_redraw()
		return
	var rid := String(op.get("room_id", stage.room_id if stage != null else "main"))
	match kind:
		"place":
			var nuid := String(res.get("uid", (res.get("placed", {}) as Dictionary).get("uid", "")))
			if nuid.is_empty() and ctx.has("before_uids"):
				nuid = _find_newly_placed_uid(ctx["before_uids"] as Dictionary)
			if not nuid.is_empty() and not bool(ctx.get("from_undo", false)):
				_push_undo({
					"undo_kind": "place",
					"room_id": rid,
					"uid": nuid,
					"prefer_pocket": String(ctx.get("source", op.get("source", ""))) == "pocket",
				})
			ValleyPocketUiTheme.play_sfx("confirm", self)
			_cancel_selection()
		"move":
			var prev_rec: Dictionary = ctx.get("prev_rec", {}) as Dictionary
			if not prev_rec.is_empty() and not bool(ctx.get("from_undo", false)):
				if int(op.get("x2", prev_rec["x2"])) != int(prev_rec["x2"]) or int(op.get("z2", prev_rec["z2"])) != int(prev_rec["z2"]) or int(op.get("rot", prev_rec["rot"])) != int(prev_rec["rot"]):
					_push_undo(prev_rec)
			ValleyPocketUiTheme.play_sfx("confirm", self)
			_cancel_selection()
		"stow":
			var saved_main: Dictionary = ctx.get("saved_main", {}) as Dictionary
			if not saved_main.is_empty() and not bool(ctx.get("from_undo", false)):
				_push_undo({
					"undo_kind": "stow",
					"room_id": rid,
					"item": saved_main,
					"stacked": ctx.get("saved_stacked", []),
				})
			ValleyPocketUiTheme.play_sfx("tab", self)
			_cancel_selection()
	_rebuild_shelf_entries()
	_compute_layout()
	queue_redraw()


func notify_guest_home_op_ack(ack: Dictionary) -> void:
	var ack_id := String(ack.get("req_id", ""))
	if ack_id.is_empty() or ack_id != _guest_pending_req_id:
		return
	var p_kind := _guest_pending_kind
	var gen_match := (_guest_pending_gen == _guest_selection_gen)
	_clear_guest_pending_op()
	if not is_open:
		return
	if not gen_match:
		_rebuild_shelf_entries()
		_compute_layout()
		queue_redraw()
		return
	if bool(ack.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("tab" if p_kind == "stow" else "confirm", self)
		_cancel_selection()
		_rebuild_shelf_entries()
		_compute_layout()
	else:
		_shake_t = 0.24
		ValleyPocketUiTheme.play_sfx("deny", self)
	queue_redraw()


func begin_place_from_pocket_slot(slot_idx: int) -> bool:
	## Seamlessly starts indoor placement for a specific pocket furniture slot (called when clicking "选位摆放" indoors).
	if not is_open or pockets == null or slot_idx < 0 or _has_guest_pending_op():
		return false
	var sd := _peek_pocket_slot(slot_idx)
	if sd.is_empty():
		return false
	var target_iid := String(sd.get("id", ""))
	var target_var := String(sd.get("variant", ""))
	_shelf_cat = "all"
	_shelf_page = 0
	_rebuild_shelf_entries()
	for e in _shelf_entries:
		if String(e.get("source", "")) == "pocket" and int(e.get("source_idx", -1)) == slot_idx:
			_begin_place_from_entry(e)
			queue_redraw()
			return true
	for e in _shelf_entries:
		if String(e.get("source", "")) == "pocket" and String(e.get("id", "")) == target_iid and String(e.get("variant", "")) == target_var:
			_begin_place_from_entry(e)
			queue_redraw()
			return true
	return false


func select_shelf_item_for_test(item_id: String, x2: int, z2: int, rot_deg: int = 0) -> bool:
	## Deterministic helper for live Metal visual verification of Decorate Mode!
	if _has_guest_pending_op():
		return false
	_rebuild_shelf_entries()
	for e in _shelf_entries:
		if String(e["id"]) == item_id:
			_begin_place_from_entry(e)
			_cand_x2 = x2
			_cand_z2 = z2
			_cand_rot = posmod(roundi(float(rot_deg) / 90.0) * 90, 360) if _is_guest_co_decor() else posmod(rot_deg, 360)
			_sync_rot_pivot()
			_revalidate_candidate()
			_sync_ghost_transform()
			queue_redraw()
			return true
	return false


func _process(delta: float) -> void:
	if not is_open:
		set_process(false)
		return
	if _has_guest_pending_op() and _guest_pending_since_ms > 0 and Time.get_ticks_msec() - _guest_pending_since_ms >= 15000:
		_clear_guest_pending_op()
		queue_redraw()
	if _drag_pending and not _drag_active and not _drag_uid.is_empty():
		_drag_press_sec += delta
		if _drag_press_sec >= 0.14:
			_activate_furniture_drag()
	if _shake_t > 0.0:
		_shake_t = maxf(0.0, _shake_t - delta)
		if _shake_t <= 0.0 and _pending_conflict_revert:
			_pending_conflict_revert = false
			_cancel_selection()
		queue_redraw()
	elif _mode != "none":
		# Redraw only when camera projection or candidate footprint actually changes!
		var cam_h := 0
		if game != null and game.get("pixel_cam") != null:
			var pcam := game.get("pixel_cam") as Camera3D
			cam_h = hash(pcam.global_transform) ^ int(roundf(pcam.size * 100.0))
		var dsig := (cam_h * 31) ^ (_cand_x2 * 733) ^ (_cand_z2 * 1499) ^ (_cand_rot * 19) ^ _mode.hash() ^ (1 if bool(_cand_check.get("ok", false)) else 0)
		if dsig != _last_decor_draw_sig:
			_last_decor_draw_sig = dsig
			queue_redraw()


func _set_hidden_drag_node(uid: String) -> void:
	if not _hidden_drag_uid.is_empty() and stage != null:
		var prev_n := stage.get_furniture_node(_hidden_drag_uid)
		if prev_n != null and is_instance_valid(prev_n):
			prev_n.visible = true
	for suid in _hidden_stacked_uids:
		if stage != null:
			var sn := stage.get_furniture_node(suid)
			if sn != null and is_instance_valid(sn):
				sn.visible = true
	_hidden_stacked_uids.clear()
	_hidden_drag_uid = uid
	if not _hidden_drag_uid.is_empty() and stage != null:
		var cur_n := stage.get_furniture_node(_hidden_drag_uid)
		if cur_n != null and is_instance_valid(cur_n):
			cur_n.visible = false
		# If moving a table host, also hide surface items stacked atop it so no orphaned duplicates float in place!
		var r_items := stage.get_room_items()
		var host_idx := -1
		for ri in range(r_items.size()):
			if String((r_items[ri] as Dictionary).get("uid", "")) == _hidden_drag_uid:
				host_idx = ri
				break
		if host_idx >= 0 and db != null:
			for si in IsleHomeScript.surface_indices(r_items, host_idx, db):
				var su := String((r_items[si] as Dictionary).get("uid", ""))
				if su.is_empty() or su == _hidden_drag_uid:
					continue
				var sn2 := stage.get_furniture_node(su)
				if sn2 != null and is_instance_valid(sn2):
					sn2.visible = false
					_hidden_stacked_uids.append(su)


func _reset_drag_state(restore_visibility: bool = true) -> void:
	if restore_visibility:
		_set_hidden_drag_node("")
	_drag_pending = false
	_drag_active = false
	_drag_uid = ""
	_drag_press_sec = 0.0


func _activate_furniture_drag() -> void:
	if _drag_uid.is_empty() or stage == null or _has_guest_pending_op():
		_reset_drag_state(not _has_guest_pending_op())
		return
	_drag_active = true
	_begin_move_existing(_drag_uid)
	if _mode != "move":
		_reset_drag_state(true)
		return
	if game != null:
		ValleyToyboxSfxScript.play("furniture_pop", game)
	queue_redraw()


func _auto_align_wall_yaw() -> void:
	if stage == null or _active_item_id.is_empty():
		return
	if IsleRoomLayoutScript.get_item_place_layer(_active_item_id, db) != "wall":
		return
	var fp_cur := IsleRoomLayoutScript.get_item_footprint(_active_item_id, db, _cand_rot)
	# Pass 180 so resolve_footprint_wall selects the closest wall band without sticking to the old side!
	var side := IsleRoomLayoutScript.resolve_footprint_wall(_cand_x2, _cand_z2, fp_cur, stage.current_spec, 180)
	if not side.is_empty():
		var new_rot := IsleRoomLayoutScript.wall_yaw_deg_for_side(side)
		if new_rot != _cand_rot:
			var cx := float(_cand_x2) + float(fp_cur.x) * 0.5
			var cz := float(_cand_z2) + float(fp_cur.y) * 0.5
			_cand_rot = new_rot
			var fp_new := IsleRoomLayoutScript.get_item_footprint(_active_item_id, db, _cand_rot)
			_cand_x2 = int(roundf(cx - float(fp_new.x) * 0.5))
			_cand_z2 = int(roundf(cz - float(fp_new.y) * 0.5))


func _clamp_candidate_to_room() -> void:
	if stage == null or _active_item_id.is_empty():
		return
	var mi: Dictionary = stage.current_mask_info
	var fp := IsleRoomLayoutScript.get_item_footprint(_active_item_id, db, _cand_rot)
	var min_x := -int(ceil(float(mi.get("hx", 5.0)) * 2.0))
	var max_x := int(ceil(float(mi.get("hx", 5.0)) * 2.0)) - fp.x
	var min_z := -int(ceil(float(mi.get("hz", 4.0)) * 2.0))
	var max_z := int(ceil(float(mi.get("fz", mi.get("hz", 4.0))) * 2.0)) - fp.y
	_cand_x2 = clampi(_cand_x2, min_x, maxi(min_x, max_x))
	_cand_z2 = clampi(_cand_z2, min_z, maxi(min_z, max_z))


func _player_cell2() -> Vector2i:
	if player_actor == null:
		return Vector2i(99999, 99999)
	return IsleRoomLayoutScript.world_to_cell2(player_actor.current_anchor_pos.x, player_actor.current_anchor_pos.z)


func _rebuild_shelf_entries() -> void:
	_shelf_entries.clear()
	if home == null or db == null:
		return
	var guest_co := _is_guest_co_decor()
	var grouped: Dictionary = {} # key -> entry
	var order: Array[String] = []
	# 1. Home Storage items first (ACNH standard when inside a house; skipped for visiting guests!)
	if not guest_co:
		for si in range(home.storage_items.size()):
			var st := home.storage_items[si]
			if IsleHomeScript.is_explicitly_user_locked(st):
				continue
			var iid := String(st.get("id", ""))
			if not _matches_shelf_filter(iid):
				continue
			var var_s := String(st.get("variant", ""))
			var key := "S|%s|%s" % [iid, var_s]
			if grouped.has(key):
				(grouped[key] as Dictionary)["count"] = int((grouped[key] as Dictionary)["count"]) + maxi(1, int(st.get("qty", 1)))
			else:
				grouped[key] = {"id": iid, "variant": var_s, "count": maxi(1, int(st.get("qty", 1))), "source": "storage", "source_idx": si}
				order.append(key)
	# 2. Pockets items merged right into the same shelf!
	if pockets != null:
		for pi in range(pockets.slots.size()):
			if guest_co and not kernel.home_visit.ops.can_guest_place_pocket_slot(pi):
				continue
			var sd := _peek_pocket_slot(pi)
			if sd.is_empty():
				continue
			if IsleHomeScript.is_explicitly_user_locked(sd):
				continue
			var iid := String(sd.get("id", ""))
			if not _matches_shelf_filter(iid):
				continue
			var var_s := String(sd.get("variant", ""))
			var key := "P|%s|%s" % [iid, var_s]
			if grouped.has(key):
				(grouped[key] as Dictionary)["count"] = int((grouped[key] as Dictionary)["count"]) + maxi(1, int(sd.get("qty", 1)))
			else:
				grouped[key] = {"id": iid, "variant": var_s, "count": maxi(1, int(sd.get("qty", 1))), "source": "pocket", "source_idx": pi}
				order.append(key)
	for k in order:
		_shelf_entries.append(grouped[k] as Dictionary)


func _matches_shelf_filter(iid: String) -> bool:
	if db == null or not db.has_item(iid) or IsleHomeScript._is_key_item(iid, db):
		return false
	var cat := db.get_item_category(iid)
	if not (cat in ["furniture", "fish", "bug", "sea", "flower"]):
		return false
	if _shelf_cat == "all":
		return true
	if _shelf_cat == "critter":
		return cat in ["fish", "bug", "sea"]
	var layer := IsleRoomLayoutScript.get_item_place_layer(iid, db)
	if _shelf_cat == "floor":
		return (cat in ["furniture", "flower"]) and (layer == "floor" or layer == "rug")
	if _shelf_cat == "surface":
		return layer == "surface"
	if _shelf_cat == "wall":
		return layer == "wall"
	return true


func set_room_drafts_override(drafts_list: Array) -> void:
	_injected_room_drafts.clear()
	for dv in drafts_list:
		if dv is Dictionary:
			_injected_room_drafts.append((dv as Dictionary).duplicate(true))
	if is_open:
		_rebuild_room_drafts()
		_compute_layout()
		queue_redraw()


func get_available_room_drafts(rid: String = "") -> Array[Dictionary]:
	## Reads zero-mutation room_drafts for `rid` from IsleHouseRenovation (or injected override).
	var target_rid := rid if not rid.is_empty() else (stage.room_id if stage != null else "main")
	var raw_list: Array = []
	if not _injected_room_drafts.is_empty():
		raw_list = _injected_room_drafts
	elif home != null and home.renovation != null:
		var ren: Variant = home.renovation
		if ren.has_method("get_room_drafts"):
			var got_v: Variant = ren.call("get_room_drafts", target_rid)
			if got_v is Array:
				raw_list = got_v as Array
		else:
			var rd_v: Variant = ren.get("room_drafts")
			if rd_v is Array:
				raw_list = rd_v as Array
			elif rd_v is Dictionary:
				var by_r: Variant = (rd_v as Dictionary).get(target_rid, [])
				if by_r is Array:
					raw_list = by_r as Array
				else:
					for vv in (rd_v as Dictionary).values():
						if vv is Dictionary:
							raw_list.append(vv)
	var out: Array[Dictionary] = []
	for dv in raw_list:
		if not (dv is Dictionary):
			continue
		var d := dv as Dictionary
		var st := String(d.get("status", "draft")).strip_edges().to_lower()
		if st in ["discarded", "rejected", "applied"]:
			continue
		var drid := String(d.get("room_id", d.get("room", target_rid))).strip_edges()
		if not drid.is_empty() and drid != target_rid:
			continue
		out.append(d.duplicate(true))
	return out


func _rebuild_room_drafts() -> void:
	_available_room_drafts = get_available_room_drafts()
	if not _preview_draft_id.is_empty():
		var found_idx := -1
		for i in range(_available_room_drafts.size()):
			if String(_available_room_drafts[i].get("id", "")) == _preview_draft_id:
				found_idx = i
				break
		if found_idx < 0:
			clear_room_draft_preview()
		else:
			_preview_draft_idx = found_idx


func is_previewing_room_draft() -> bool:
	return not _preview_draft_id.is_empty()


func get_previewed_room_draft() -> Dictionary:
	return _preview_draft.duplicate(true)


func preview_room_draft(draft_or_id: Variant) -> bool:
	## Enters zero-mutation 3D ghost preview for a room layout draft (never mutates home.rooms!).
	if stage == null:
		return false
	_rebuild_room_drafts()
	var chosen: Dictionary = {}
	var chosen_idx := -1
	if draft_or_id is Dictionary:
		chosen = (draft_or_id as Dictionary).duplicate(true)
		var cid := String(chosen.get("id", ""))
		for i in range(_available_room_drafts.size()):
			if String(_available_room_drafts[i].get("id", "")) == cid:
				chosen_idx = i
				break
	else:
		var want_id := String(draft_or_id).strip_edges()
		for i in range(_available_room_drafts.size()):
			var d := _available_room_drafts[i]
			if want_id.is_empty() or String(d.get("id", "")) == want_id:
				chosen = d.duplicate(true)
				chosen_idx = i
				break
	if chosen.is_empty():
		return false
	_cancel_selection()
	_clear_draft_ghosts()
	_preview_draft = chosen
	_preview_draft_id = String(chosen.get("id", "room_draft_%d" % maxi(0, chosen_idx)))
	_preview_draft_idx = chosen_idx
	_spawn_draft_ghosts(chosen)
	_compute_layout()
	ValleyPocketUiTheme.play_sfx("tab", self)
	queue_redraw()
	return true


func cycle_room_draft_preview(step: int = 1) -> bool:
	_rebuild_room_drafts()
	if _available_room_drafts.is_empty():
		clear_room_draft_preview()
		return false
	if _preview_draft_id.is_empty():
		return preview_room_draft(_available_room_drafts[0])
	if _available_room_drafts.size() <= 1:
		clear_room_draft_preview()
		_compute_layout()
		queue_redraw()
		return false
	var nxt := posmod(_preview_draft_idx + step, _available_room_drafts.size())
	return preview_room_draft(_available_room_drafts[nxt])


func clear_room_draft_preview() -> void:
	_clear_draft_ghosts()
	_preview_draft_id = ""
	_preview_draft = {}
	_preview_draft_idx = -1


func apply_previewed_room_draft() -> bool:
	if _preview_draft_id.is_empty():
		return false
	var did := _preview_draft_id
	var dcopy := _preview_draft.duplicate(true)
	clear_room_draft_preview()
	ValleyPocketUiTheme.play_sfx("confirm", self)
	room_draft_apply_requested.emit(did, dcopy)
	_rebuild_room_drafts()
	_compute_layout()
	queue_redraw()
	return true


func discard_previewed_room_draft() -> bool:
	if _preview_draft_id.is_empty():
		return false
	var did := _preview_draft_id
	clear_room_draft_preview()
	ValleyPocketUiTheme.play_sfx("tab", self)
	room_draft_discard_requested.emit(did)
	_rebuild_room_drafts()
	_compute_layout()
	queue_redraw()
	return true


func _clear_draft_ghosts() -> void:
	if stage != null:
		for uid in _draft_hidden_live_uids:
			var ln := stage.get_furniture_node(uid)
			if ln != null and is_instance_valid(ln):
				ln.visible = true
	_draft_hidden_live_uids.clear()
	_draft_ghost_mats.clear()
	_draft_ghost_std_mats.clear()
	_draft_ghost_sprites.clear()
	if _draft_ghost_root != null and is_instance_valid(_draft_ghost_root):
		if _draft_ghost_root.get_parent() != null:
			_draft_ghost_root.get_parent().remove_child(_draft_ghost_root)
		_draft_ghost_root.queue_free()
	_draft_ghost_root = null


func _spawn_draft_ghosts(draft: Dictionary) -> void:
	if stage == null or catalog == null or db == null:
		return
	var items_v: Variant = draft.get("items", [])
	if not (items_v is Array):
		return
	# Temporarily hide live room furniture visuals (ZERO data mutation) so draft 3D ghosts read cleanly!
	for live_v in stage.get_room_items():
		if live_v is Dictionary:
			var luid := String((live_v as Dictionary).get("uid", ""))
			if not luid.is_empty():
				var ln := stage.get_furniture_node(luid)
				if ln != null and is_instance_valid(ln) and ln.visible:
					ln.visible = false
					_draft_hidden_live_uids.append(luid)

	_draft_ghost_root = Node3D.new()
	_draft_ghost_root.name = "RoomDraftPreviewGhosts"
	stage.add_child(_draft_ghost_root)

	var is_cabin := (stage.site_id == IsleInteriorStageScript.Cabin.SITE)
	var draft_items: Array = []
	for di in range((items_v as Array).size()):
		var dv_i: Variant = (items_v as Array)[di]
		if dv_i is Dictionary:
			var dc := (dv_i as Dictionary).duplicate(true)
			if String(dc.get("uid", "")).is_empty():
				dc["uid"] = "_draft_%d" % di
			draft_items.append(dc)
	for iv in draft_items:
		var it := iv as Dictionary
		var iid := String(it.get("id", "")).strip_edges()
		if iid.is_empty() or not db.has_item(iid):
			continue
		var var_s := String(it.get("variant", ""))
		var x2 := int(it.get("x2", 0))
		var z2 := int(it.get("z2", 0))
		var rot := posmod(int(it.get("rot", 0)), 360)
		var gnode: Node3D = IsleItemModelForgeScript.build_item_model(iid, db, catalog, var_s)
		if gnode == null:
			continue
		_apply_preview_alpha_into(gnode, _draft_ghost_mats, _draft_ghost_std_mats, _draft_ghost_sprites)
		_draft_ghost_root.add_child(gnode)
		var fp := IsleRoomLayoutScript.get_item_footprint(iid, db, rot)
		var layer := IsleRoomLayoutScript.get_item_place_layer(iid, db)
		var pos := IsleRoomLayoutScript.cell_to_world_center(x2, z2, fp)
		if layer == "wall":
			pos = IsleRoomLayoutScript.compute_wall_world_pos(x2, z2, fp, stage.current_spec, rot)
		elif layer == "rug":
			pos.y = 0.025
		else:
			var chk_d := IsleRoomLayoutScript.can_place(draft_items, stage.current_mask_info, iid, x2, z2, rot, db, String(it.get("uid", "")), Vector2i(99999, 99999), catalog)
			var sy := float(chk_d.get("surface_y", 0.0))
			if sy > 0.01 and not is_cabin:
				sy *= IsleInteriorStageScript.INDOOR_FURN_SCALE
			pos.y = sy + 0.01
		gnode.position = pos
		gnode.rotation_degrees.y = float(rot)
		var scale_in := (not is_cabin) and (layer != "rug") and (layer != "wall")
		gnode.scale = (Vector3.ONE * IsleInteriorStageScript.INDOOR_FURN_SCALE) if (scale_in and not gnode.has_meta("critter_2d_billboard")) else Vector3.ONE

	var mint_tint := Color(0.72, 0.96, 0.82)
	for sm in _draft_ghost_mats:
		if is_instance_valid(sm):
			sm.set_shader_parameter("ghost_tint", mint_tint)
			sm.set_shader_parameter("ghost_mix", 0.22)
			sm.set_shader_parameter("alpha_dither", 0.88)
	for sp in _draft_ghost_sprites:
		if is_instance_valid(sp):
			sp.modulate = Color(0.86, 1.0, 0.92, 0.84)


func _find_matching_shelf_entry(iid: String, var_s: String) -> Dictionary:
	for e in _shelf_entries:
		if String(e["id"]) == iid and String(e["variant"]) == var_s:
			return e
	return {}


func _begin_place_from_entry(entry: Dictionary) -> void:
	if _has_guest_pending_op():
		return
	clear_room_draft_preview()
	_set_hidden_drag_node("")
	_guest_selection_gen += 1
	_mode = "new"
	_active_item_id = String(entry["id"])
	_active_variant = String(entry.get("variant", ""))
	_active_source = String(entry["source"])
	_active_source_idx = int(entry["source_idx"])
	_active_move_uid = ""
	_cand_rot = 0
	if stage != null:
		var spot := IsleRoomLayoutScript.find_spiral_free_spot(stage.get_room_items(), stage.current_mask_info, _active_item_id, -1, -1, 0, db)
		if bool(spot.get("ok", false)):
			_cand_x2 = int(spot["x2"])
			_cand_z2 = int(spot["z2"])
		else:
			_cand_x2 = 0
			_cand_z2 = 0
	_auto_align_wall_yaw()
	_sync_rot_pivot()
	_revalidate_candidate()
	_sync_ghost_transform()
	ValleyPocketUiTheme.play_sfx("press", self)


func _begin_move_existing(uid: String) -> void:
	if stage == null or _has_guest_pending_op():
		return
	clear_room_draft_preview()
	var r_items := stage.get_room_items()
	for ri in range(r_items.size()):
		var it := r_items[ri] as Dictionary
		if String(it.get("uid", "")) == uid:
			if _is_host_multiplayer() and kernel.home_visit.ops.is_indoor_group_in_use_for_host(stage.room_id, r_items, ri):
				ValleyPocketUiTheme.play_sfx("deny", self)
				if kernel.ui_root != null:
					kernel.ui_root.show_toast("访客正在使用该家具或桌面桌游，暂时无法挪动")
				return
			_guest_selection_gen += 1
			_mode = "move"
			_active_move_uid = uid
			_active_item_id = String(it.get("id", ""))
			_active_variant = String(it.get("variant", ""))
			_cand_x2 = int(it.get("x2", 0))
			_cand_z2 = int(it.get("z2", 0))
			_cand_rot = posmod(roundi(float(it.get("rot", 0)) / 90.0) * 90, 360) if _is_guest_co_decor() else int(it.get("rot", 0))
			_set_hidden_drag_node(uid)
			_sync_rot_pivot()
			_revalidate_candidate()
			_sync_ghost_transform()
			ValleyPocketUiTheme.play_sfx("press", self)
			return


func _sync_rot_pivot() -> void:
	if _active_item_id.is_empty():
		_has_rot_pivot = false
		return
	var fp := IsleRoomLayoutScript.get_item_footprint(_active_item_id, db, _cand_rot)
	_rot_pivot_xz = Vector2(float(_cand_x2) + float(fp.x) * 0.5, float(_cand_z2) + float(fp.y) * 0.5)
	_has_rot_pivot = true


func _rotate_candidate(delta_deg: int) -> void:
	if _mode == "none" or _active_item_id.is_empty() or _has_guest_pending_op():
		return
	if IsleRoomLayoutScript.get_item_place_layer(_active_item_id, db) == "wall":
		ValleyPocketUiTheme.play_sfx("cancel", self)
		return
	if not _has_rot_pivot:
		_sync_rot_pivot()
	if _is_guest_co_decor():
		var step_90 := -90 if delta_deg < 0 else 90
		_cand_rot = posmod(roundi(float(_cand_rot) / 90.0) * 90 + step_90, 360)
	else:
		_cand_rot = posmod(_cand_rot + delta_deg, 360)
	var new_fp := IsleRoomLayoutScript.get_item_footprint(_active_item_id, db, _cand_rot)
	_cand_x2 = int(roundf(_rot_pivot_xz.x - float(new_fp.x) * 0.5))
	_cand_z2 = int(roundf(_rot_pivot_xz.y - float(new_fp.y) * 0.5))
	_revalidate_candidate()
	_sync_ghost_transform()
	ValleyPocketUiTheme.play_sfx("tab", self)
	queue_redraw()


func _cancel_selection() -> void:
	_reset_drag_state(true)
	_ghost_dragging = false
	_pending_conflict_revert = false
	_guest_selection_gen += 1
	_mode = "none"
	_active_item_id = ""
	_active_move_uid = ""
	_cand_world_pos = null
	_has_rot_pivot = false
	_clear_ghost()


func _revalidate_candidate() -> void:
	if _mode == "none" or stage == null or _active_item_id.is_empty():
		_cand_check = {"ok": false, "reason": "", "label": ""}
		return
	var ign := _active_move_uid if _mode == "move" else ""
	var r_items := stage.get_room_items()
	var pc2 := _player_cell2()
	_cand_check = IsleRoomLayoutScript.can_place(
		r_items, stage.current_mask_info,
		_active_item_id, _cand_x2, _cand_z2, _cand_rot, db, ign, pc2, catalog
	)
	# Mirror IsleHome.apply_interior_op carried tabletop surface validation so preview matches commit!
	if bool(_cand_check.get("ok", false)) and _mode == "move" and not _active_move_uid.is_empty() and IsleRoomLayoutScript.item_is_table_host(_active_item_id, db):
		var host_idx := -1
		for ri in range(r_items.size()):
			if String((r_items[ri] as Dictionary).get("uid", "")) == _active_move_uid:
				host_idx = ri
				break
		if host_idx >= 0:
			var carried := IsleHomeScript.surface_indices(r_items, host_idx, db)
			if not carried.is_empty():
				var cur := r_items[host_idx] as Dictionary
				var old_x2 := int(cur.get("x2", 0))
				var old_z2 := int(cur.get("z2", 0))
				var old_rot := posmod(int(cur.get("rot", 0)), 360)
				var old_fp := IsleRoomLayoutScript.get_item_footprint(_active_item_id, db, old_rot)
				var new_fp := IsleRoomLayoutScript.get_item_footprint(_active_item_id, db, _cand_rot)
				var delta_rot := posmod(_cand_rot - old_rot, 360)
				var dx := _cand_x2 - old_x2
				var dz := _cand_z2 - old_z2
				var carried_uid_set := {}
				for cj in carried:
					carried_uid_set[String((r_items[cj] as Dictionary).get("uid", ""))] = true
				var sim_items: Array = []
				for j in range(r_items.size()):
					if j == host_idx:
						var moved_tbl := cur.duplicate(true)
						moved_tbl["x2"] = _cand_x2
						moved_tbl["z2"] = _cand_z2
						moved_tbl["rot"] = _cand_rot
						sim_items.append(moved_tbl)
					elif not carried_uid_set.has(String((r_items[j] as Dictionary).get("uid", ""))):
						sim_items.append(r_items[j])
				var old_cx := float(old_x2) + float(old_fp.x) * 0.5
				var old_cz := float(old_z2) + float(old_fp.y) * 0.5
				var new_cx := float(_cand_x2) + float(new_fp.x) * 0.5
				var new_cz := float(_cand_z2) + float(new_fp.y) * 0.5
				for cj in carried:
					var sj := r_items[cj] as Dictionary
					var siid := String(sj.get("id", ""))
					var suid := String(sj.get("uid", ""))
					var sx2 := int(sj.get("x2", 0))
					var sz2 := int(sj.get("z2", 0))
					var srot := posmod(int(sj.get("rot", 0)), 360)
					var snrot := posmod(srot + delta_rot, 360)
					var sfp_old := IsleRoomLayoutScript.get_item_footprint(siid, db, srot)
					var sfp_new := IsleRoomLayoutScript.get_item_footprint(siid, db, snrot)
					var snx2 := sx2 + dx
					var snz2 := sz2 + dz
					if delta_rot != 0:
						var rx := (float(sx2) + float(sfp_old.x) * 0.5) - old_cx
						var rz := (float(sz2) + float(sfp_old.y) * 0.5) - old_cz
						var rad := deg_to_rad(float(delta_rot))
						var cs := cos(rad)
						var sn := sin(rad)
						var rrx := rx * cs + rz * sn
						var rrz := -rx * sn + rz * cs
						snx2 = clampi(int(roundf(new_cx + rrx - float(sfp_new.x) * 0.5)), _cand_x2, _cand_x2 + maxi(0, new_fp.x - sfp_new.x))
						snz2 = clampi(int(roundf(new_cz + rrz - float(sfp_new.y) * 0.5)), _cand_z2, _cand_z2 + maxi(0, new_fp.y - sfp_new.y))
					var s_chk := IsleRoomLayoutScript.can_place(sim_items, stage.current_mask_info, siid, snx2, snz2, snrot, db, suid, pc2, catalog)
					if not bool(s_chk.get("ok", false)):
						_cand_check = s_chk
						break
					var sim_s := sj.duplicate(true)
					sim_s["x2"] = snx2
					sim_s["z2"] = snz2
					sim_s["rot"] = snrot
					sim_items.append(sim_s)
	if bool(_cand_check.get("ok", false)) and _is_host_multiplayer():
		if _mode == "move" and not _active_move_uid.is_empty():
			var h_mi: int = home._find_room_item_index(r_items, _active_move_uid) if home != null else -1
			if h_mi >= 0 and kernel.home_visit.ops.is_indoor_group_in_use_for_host(stage.room_id, r_items, h_mi):
				_cand_check = {"ok": false, "reason": "occupied", "label": "访客正在使用中"}
		if bool(_cand_check.get("ok", false)) and kernel.home_visit.ops.is_indoor_rect_in_use_for_host(stage.room_id, r_items, _active_item_id, _cand_x2, _cand_z2, _cand_rot, ign):
			_cand_check = {"ok": false, "reason": "occupied", "label": "访客正在使用中"}
	elif bool(_cand_check.get("ok", false)) and _is_guest_co_decor():
		var occ_g: Dictionary = {"occupied_uids": kernel._sync_runtime_occupied_uids_for_room(stage.room_id)}
		if _mode == "move" and not _active_move_uid.is_empty():
			var g_mi: int = home._find_room_item_index(r_items, _active_move_uid) if home != null else -1
			if g_mi >= 0 and kernel.home_visit.ops._indoor_group_blocked(stage.room_id, r_items, g_mi, occ_g):
				_cand_check = {"ok": false, "reason": "protected", "label": "受保护或使用中"}
		if bool(_cand_check.get("ok", false)):
			var g_rect := Rect2i(Vector2i(_cand_x2, _cand_z2), IsleRoomLayoutScript.get_item_footprint(_active_item_id, db, _cand_rot))
			for gj in r_items.size():
				var gex: Dictionary = r_items[gj] as Dictionary
				if not ign.is_empty() and String(gex.get("uid", "")) == ign:
					continue
				var gex_r := Rect2i(Vector2i(int(gex.get("x2", 0)), int(gex.get("z2", 0))), IsleRoomLayoutScript.get_item_footprint(String(gex.get("id", "")), db, int(gex.get("rot", 0))))
				if g_rect.intersects(gex_r) and kernel.home_visit.ops._indoor_group_blocked(stage.room_id, r_items, gj, occ_g):
					_cand_check = {"ok": false, "reason": "protected", "label": "桌面已锁定或使用中"}
					break
	_sync_ghost_tint_state(bool(_cand_check.get("ok", false)))


func _sync_ghost_transform() -> void:
	if _mode == "none" or stage == null or catalog == null or _active_item_id.is_empty():
		_clear_ghost()
		return
	var sig := "%s|%s" % [_active_item_id, _active_variant]
	if _ghost_node == null or not is_instance_valid(_ghost_node) or _ghost_sig != sig:
		_clear_ghost()
		_ghost_node = IsleItemModelForgeScript.build_item_model(_active_item_id, db, catalog, _active_variant)
		_ghost_node.name = "DecorPreviewGhost"
		_apply_preview_alpha_088(_ghost_node)
		stage.add_child(_ghost_node)
		_ghost_sig = sig
		_cache_ghost_local_aabb()
	_sync_ghost_tint_state(bool(_cand_check.get("ok", false)))
	var fp := IsleRoomLayoutScript.get_item_footprint(_active_item_id, db, _cand_rot)
	var pos := IsleRoomLayoutScript.cell_to_world_center(_cand_x2, _cand_z2, fp)
	var layer := IsleRoomLayoutScript.get_item_place_layer(_active_item_id, db)
	var is_cabin := (stage.site_id == IsleInteriorStageScript.Cabin.SITE)
	var scale_indoor := (not is_cabin) and (layer != "rug") and (layer != "wall")
	if layer == "wall":
		pos = IsleRoomLayoutScript.compute_wall_world_pos(_cand_x2, _cand_z2, fp, stage.current_spec, _cand_rot)
	elif layer == "rug":
		pos.y = 0.025
	else:
		var sy := float(_cand_check.get("surface_y", 0.0))
		if sy > 0.01 and not is_cabin:
			sy *= IsleInteriorStageScript.INDOOR_FURN_SCALE
		pos.y = sy + 0.01
	_ghost_node.position = pos
	_cand_world_pos = stage.to_global(pos) if stage.is_inside_tree() else pos
	_ghost_node.rotation_degrees.y = float(_cand_rot)
	if scale_indoor and not _ghost_node.has_meta("critter_2d_billboard"):
		_ghost_node.scale = Vector3.ONE * IsleInteriorStageScript.INDOOR_FURN_SCALE
	else:
		_ghost_node.scale = Vector3.ONE


func _make_ghost_material(src_mat: Material, sm_out: Array[ShaderMaterial], std_out: Array[StandardMaterial3D]) -> Material:
	if src_mat is ShaderMaterial:
		var dup_sm := (src_mat as ShaderMaterial).duplicate() as ShaderMaterial
		if catalog != null and catalog.toon_shader != null and dup_sm.shader != null and dup_sm.shader != catalog.toon_shader:
			if "opaque" in String(dup_sm.shader.resource_path):
				dup_sm.shader = catalog.toon_shader
		dup_sm.set_shader_parameter("alpha_dither", 0.88)
		sm_out.append(dup_sm)
		return dup_sm
	if src_mat is StandardMaterial3D:
		var dup_std := (src_mat as StandardMaterial3D).duplicate() as StandardMaterial3D
		dup_std.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		dup_std.albedo_color.a = minf(dup_std.albedo_color.a, 0.84)
		std_out.append(dup_std)
		return dup_std
	return src_mat


func _apply_preview_alpha_into(node: Node, sm_out: Array[ShaderMaterial], std_out: Array[StandardMaterial3D], sp_out: Array[Sprite3D]) -> void:
	if node is Sprite3D:
		var sp := node as Sprite3D
		sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		sp_out.append(sp)
	elif node is MeshInstance3D:
		var mi := node as MeshInstance3D
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if mi.material_override != null:
			mi.material_override = _make_ghost_material(mi.material_override, sm_out, std_out)
		elif mi.mesh != null:
			for si in range(mi.mesh.get_surface_count()):
				var sm := mi.get_surface_override_material(si)
				if sm == null:
					sm = mi.mesh.surface_get_material(si)
				if sm != null:
					mi.set_surface_override_material(si, _make_ghost_material(sm, sm_out, std_out))
	for c in node.get_children():
		_apply_preview_alpha_into(c, sm_out, std_out, sp_out)


func _apply_preview_alpha_088(node: Node) -> void:
	## Authentic MaiValley toon_palette alpha_dither=0.88 ghost preview (swaps opaque variant to dither-capable shader!)
	_apply_preview_alpha_into(node, _ghost_mats, _ghost_std_mats, _ghost_sprites)


func _sync_ghost_tint_state(valid: bool) -> void:
	var tint_c := Color(0.72, 0.96, 0.82) if valid else Color(0.95, 0.45, 0.36)
	var mix_v := 0.16 if valid else 0.34
	for sm in _ghost_mats:
		if is_instance_valid(sm):
			sm.set_shader_parameter("ghost_tint", tint_c)
			sm.set_shader_parameter("ghost_mix", mix_v)
			sm.set_shader_parameter("alpha_dither", 0.88)
	var std_tint := Color(0.86, 1.0, 0.92, 0.84) if valid else Color(1.0, 0.62, 0.56, 0.84)
	for st in _ghost_std_mats:
		if is_instance_valid(st):
			st.albedo_color.a = 0.84
			st.emission_enabled = not valid
			if not valid:
				st.emission = Color(0.65, 0.18, 0.14)
	for sp in _ghost_sprites:
		if is_instance_valid(sp):
			sp.modulate = std_tint


static func _detach_ghost_materials(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		mi.material_override = null
		if mi.mesh != null:
			for si in range(mi.mesh.get_surface_count()):
				mi.set_surface_override_material(si, null)
	for c in node.get_children():
		_detach_ghost_materials(c)


func _clear_ghost() -> void:
	if _ghost_node != null and is_instance_valid(_ghost_node):
		_detach_ghost_materials(_ghost_node)
		if _ghost_node.get_parent() != null:
			_ghost_node.get_parent().remove_child(_ghost_node)
		_ghost_node.queue_free()
	_ghost_mats.clear()
	_ghost_std_mats.clear()
	_ghost_sprites.clear()
	_cand_world_pos = null
	_ghost_node = null
	_ghost_sig = ""
	_has_ghost_aabb = false
	_ghost_local_aabb = AABB()


static func _merge_local_mesh_aabb(node: Node, xf: Transform3D, st: Dictionary) -> void:
	var cur := xf
	if node is Node3D:
		cur = xf * (node as Node3D).transform
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.visible and mi.mesh != null:
			var ma := mi.mesh.get_aabb()
			if ma.size.length_squared() > 0.0001:
				var wa := cur * ma
				if not bool(st["has"]):
					st["aabb"] = wa
					st["has"] = true
				else:
					st["aabb"] = (st["aabb"] as AABB).merge(wa)
	for ch in node.get_children():
		_merge_local_mesh_aabb(ch, cur, st)


func _cache_ghost_local_aabb() -> void:
	_has_ghost_aabb = false
	_ghost_local_aabb = AABB()
	if _ghost_node == null or not is_instance_valid(_ghost_node):
		return
	var st := {"has": false, "aabb": AABB()}
	for ch in _ghost_node.get_children():
		_merge_local_mesh_aabb(ch, Transform3D.IDENTITY, st)
	if bool(st["has"]):
		_ghost_local_aabb = st["aabb"] as AABB
		_has_ghost_aabb = true


func _commit_place_or_move() -> void:
	if _mode == "none" or stage == null or not _guest_pending_req_id.is_empty():
		return
	_revalidate_candidate()
	if not bool(_cand_check.get("ok", false)):
		_shake_t = 0.24
		ValleyPocketUiTheme.play_sfx("deny", self)
		queue_redraw()
		return
	var rid := stage.room_id
	if _mode == "new":
		var before_uids := _snapshot_room_uids()
		var src_copy := _active_source
		var op := {
			"kind": "place",
			"room_id": rid,
			"source": _active_source,
			"source_idx": _active_source_idx,
			"x2": _cand_x2,
			"z2": _cand_z2,
			"rot": _cand_rot,
		}
		_pending_op_ctx = {"kind": "place", "source": src_copy, "before_uids": before_uids}
		interior_op_requested.emit(op)
		# Fallback if listener didn't invoke notify_interior_op_result synchronously
		if not _pending_op_ctx.is_empty():
			var nuid := _find_newly_placed_uid(before_uids)
			notify_interior_op_result(op, {"ok": not nuid.is_empty(), "uid": nuid})
	elif _mode == "move":
		var prev_rec: Dictionary = {}
		for it_v in stage.get_room_items():
			var it := it_v as Dictionary
			if String(it.get("uid", "")) == _active_move_uid:
				prev_rec = {
					"undo_kind": "move",
					"kind": "move",
					"room_id": rid,
					"uid": _active_move_uid,
					"x2": int(it.get("x2", 0)),
					"z2": int(it.get("z2", 0)),
					"rot": int(it.get("rot", 0)),
				}
				break
		var moved_uid := _active_move_uid
		var op_m := {
			"kind": "move",
			"room_id": rid,
			"uid": moved_uid,
			"x2": _cand_x2,
			"z2": _cand_z2,
			"rot": _cand_rot,
		}
		_pending_op_ctx = {"kind": "move", "prev_rec": prev_rec}
		interior_op_requested.emit(op_m)
		if not _pending_op_ctx.is_empty():
			var moved_ok := false
			if not prev_rec.is_empty():
				for it_after_v in stage.get_room_items():
					var it_after := it_after_v as Dictionary
					if String(it_after.get("uid", "")) == moved_uid:
						moved_ok = (int(it_after.get("x2", 0)) == _cand_x2 and int(it_after.get("z2", 0)) == _cand_z2 and posmod(int(it_after.get("rot", 0)), 360) == posmod(_cand_rot, 360))
						break
			notify_interior_op_result(op_m, {"ok": moved_ok, "uid": moved_uid})


func _commit_stow() -> void:
	if not _guest_pending_req_id.is_empty():
		return
	if _mode == "move" and stage != null and not _active_move_uid.is_empty():
		var saved_main: Dictionary = {}
		var saved_stacked: Array[Dictionary] = []
		var r_items := stage.get_room_items()
		var host_idx := -1
		for ri in range(r_items.size()):
			var it := r_items[ri] as Dictionary
			if String(it.get("uid", "")) == _active_move_uid:
				saved_main = it.duplicate(true)
				host_idx = ri
				break
		if host_idx >= 0 and IsleRoomLayoutScript.item_is_table_host(String(saved_main.get("id", "")), db):
			for cj in IsleHomeScript.surface_indices(r_items, host_idx, db):
				saved_stacked.append((r_items[cj] as Dictionary).duplicate(true))
		var stowed_uid := _active_move_uid
		var op_s := {"kind": "stow", "room_id": stage.room_id, "uid": stowed_uid}
		_pending_op_ctx = {"kind": "stow", "saved_main": saved_main, "saved_stacked": saved_stacked}
		interior_op_requested.emit(op_s)
		if not _pending_op_ctx.is_empty():
			var still_there := false
			for it_v in stage.get_room_items():
				if String((it_v as Dictionary).get("uid", "")) == stowed_uid:
					still_there = true
					break
			notify_interior_op_result(op_s, {"ok": not still_there})
	elif _mode == "new":
		_cancel_selection()
		queue_redraw()


func _find_source_slot_for_undo(iid: String, var_s: String, allow_locked: bool = false) -> Dictionary:
	if home != null:
		for si in range(home.storage_items.size() - 1, -1, -1):
			var st := home.storage_items[si]
			if not allow_locked and IsleHomeScript.is_explicitly_user_locked(st):
				continue
			if String(st.get("id", "")) == iid and String(st.get("variant", "")) == var_s:
				return {"source": "storage", "source_idx": si}
	if pockets != null:
		for pi in range(pockets.slots.size() - 1, -1, -1):
			var sd := _peek_pocket_slot(pi)
			if sd.is_empty() or (not allow_locked and IsleHomeScript.is_explicitly_user_locked(sd)):
				continue
			if String(sd.get("id", "")) == iid and String(sd.get("variant", "")) == var_s:
				return {"source": "pocket", "source_idx": pi}
	if not allow_locked:
		return _find_source_slot_for_undo(iid, var_s, true)
	return {}


func _remap_undo_uid(old_uid: String, new_uid: String) -> void:
	if old_uid.is_empty() or new_uid.is_empty() or old_uid == new_uid:
		return
	for stack_ref in [_undo_stack, _redo_stack]:
		for urec in stack_ref:
			if String(urec.get("uid", "")) == old_uid:
				urec["uid"] = new_uid
			var item_v: Variant = urec.get("item", null)
			if item_v is Dictionary and String((item_v as Dictionary).get("uid", "")) == old_uid:
				(item_v as Dictionary)["uid"] = new_uid
			var st_v: Variant = urec.get("stacked", null)
			if st_v is Array:
				for sj_v in (st_v as Array):
					if sj_v is Dictionary and String((sj_v as Dictionary).get("uid", "")) == old_uid:
						(sj_v as Dictionary)["uid"] = new_uid


func _snapshot_room_uids() -> Dictionary:
	var out: Dictionary = {}
	if stage != null:
		for it_v in stage.get_room_items():
			var u := String((it_v as Dictionary).get("uid", ""))
			if not u.is_empty():
				out[u] = true
	return out


func _find_newly_placed_uid(before_uids: Dictionary) -> String:
	if stage != null:
		for it_v in stage.get_room_items():
			var u := String((it_v as Dictionary).get("uid", ""))
			if not u.is_empty() and not before_uids.has(u):
				return u
	return ""


func _trigger_undo(redo: bool = false) -> void:
	_reset_drag_state(true)
	_cancel_selection()
	var src_stack: Array[Dictionary] = _redo_stack if redo else _undo_stack
	var dst_stack: Array[Dictionary] = _undo_stack if redo else _redo_stack
	if src_stack.is_empty() or stage == null:
		return
	if stage.room_id != _undo_room_id:
		_undo_stack.clear()
		_redo_stack.clear()
		_undo_room_id = stage.room_id
		queue_redraw()
		return
	var rec: Dictionary = src_stack.pop_back() as Dictionary
	var ukind := String(rec.get("undo_kind", rec.get("kind", "")))
	var rid := String(rec.get("room_id", stage.room_id))
	if rid != stage.room_id:
		_undo_stack.clear()
		_redo_stack.clear()
		_undo_room_id = stage.room_id
		queue_redraw()
		return
	_pending_op_ctx = {"from_undo": true}
	var inverse_rec: Dictionary = {}
	match ukind:
		"place":
			var uid := String(rec.get("uid", ""))
			if uid.is_empty():
				_pending_op_ctx.clear()
				return
			var saved_main: Dictionary = {}
			var saved_stacked: Array[Dictionary] = []
			var r_items := stage.get_room_items()
			var host_idx := -1
			for ri in range(r_items.size()):
				var it := r_items[ri] as Dictionary
				if String(it.get("uid", "")) == uid:
					saved_main = it.duplicate(true)
					host_idx = ri
					break
			if saved_main.is_empty():
				_pending_op_ctx.clear()
				src_stack.append(rec)
				ValleyPocketUiTheme.play_sfx("deny", self)
				queue_redraw()
				return
			if host_idx >= 0 and IsleRoomLayoutScript.item_is_table_host(String(saved_main.get("id", "")), db):
				for cj in IsleHomeScript.surface_indices(r_items, host_idx, db):
					saved_stacked.append((r_items[cj] as Dictionary).duplicate(true))
			interior_op_requested.emit({
				"kind": "stow",
				"room_id": rid,
				"uid": uid,
				"prefer_pocket": bool(rec.get("prefer_pocket", false)),
			})
			var still_there := false
			for it_after_v in stage.get_room_items():
				if String((it_after_v as Dictionary).get("uid", "")) == uid:
					still_there = true
					break
			if still_there:
				_pending_op_ctx.clear()
				src_stack.append(rec)
				ValleyPocketUiTheme.play_sfx("deny", self)
				queue_redraw()
				return
			inverse_rec = {
				"undo_kind": "stow",
				"room_id": rid,
				"item": saved_main,
				"stacked": saved_stacked,
				"prefer_pocket": bool(rec.get("prefer_pocket", false)),
			}
		"stow":
			var main_it := rec.get("item", {}) as Dictionary
			var src := _find_source_slot_for_undo(String(main_it.get("id", "")), String(main_it.get("variant", "")))
			if src.is_empty():
				_pending_op_ctx.clear()
				src_stack.append(rec)
				ValleyPocketUiTheme.play_sfx("deny", self)
				queue_redraw()
				return
			var before_main := _snapshot_room_uids()
			interior_op_requested.emit({
				"kind": "place",
				"room_id": rid,
				"source": String(src["source"]),
				"source_idx": int(src["source_idx"]),
				"x2": int(main_it.get("x2", 0)),
				"z2": int(main_it.get("z2", 0)),
				"rot": int(main_it.get("rot", 0)),
			})
			var restored_main_uid := _find_newly_placed_uid(before_main)
			if restored_main_uid.is_empty():
				# Table host restore failed (e.g. player standing on cell) — NEVER dump tabletop items onto bare floor!
				_pending_op_ctx.clear()
				src_stack.append(rec)
				ValleyPocketUiTheme.play_sfx("deny", self)
				queue_redraw()
				return
			_remap_undo_uid(String(main_it.get("uid", "")), restored_main_uid)
			for st_v in (rec.get("stacked", []) as Array):
				var sj := st_v as Dictionary
				var ssrc := _find_source_slot_for_undo(String(sj.get("id", "")), String(sj.get("variant", "")))
				if not ssrc.is_empty():
					var before_st := _snapshot_room_uids()
					_pending_op_ctx = {"from_undo": true}
					interior_op_requested.emit({
						"kind": "place",
						"room_id": rid,
						"source": String(ssrc["source"]),
						"source_idx": int(ssrc["source_idx"]),
						"x2": int(sj.get("x2", 0)),
						"z2": int(sj.get("z2", 0)),
						"rot": int(sj.get("rot", 0)),
					})
					var restored_st_uid := _find_newly_placed_uid(before_st)
					_remap_undo_uid(String(sj.get("uid", "")), restored_st_uid)
			inverse_rec = {
				"undo_kind": "place",
				"room_id": rid,
				"uid": restored_main_uid,
				"prefer_pocket": bool(rec.get("prefer_pocket", String(src["source"]) == "pocket")),
			}
		"move":
			var m_uid := String(rec.get("uid", ""))
			var cur_x2 := 0
			var cur_z2 := 0
			var cur_rot := 0
			var found_m := false
			for it_v in stage.get_room_items():
				var it := it_v as Dictionary
				if String(it.get("uid", "")) == m_uid:
					cur_x2 = int(it.get("x2", 0))
					cur_z2 = int(it.get("z2", 0))
					cur_rot = int(it.get("rot", 0))
					found_m = true
					break
			if not found_m:
				_pending_op_ctx.clear()
				src_stack.append(rec)
				ValleyPocketUiTheme.play_sfx("deny", self)
				queue_redraw()
				return
			interior_op_requested.emit({
				"kind": "move",
				"room_id": rid,
				"uid": m_uid,
				"x2": int(rec.get("x2", cur_x2)),
				"z2": int(rec.get("z2", cur_z2)),
				"rot": int(rec.get("rot", cur_rot)),
			})
			var move_applied := false
			for it_after_v in stage.get_room_items():
				var it_a := it_after_v as Dictionary
				if String(it_a.get("uid", "")) == m_uid:
					move_applied = (int(it_a.get("x2", 0)) == int(rec.get("x2", cur_x2)) and int(it_a.get("z2", 0)) == int(rec.get("z2", cur_z2)) and posmod(int(it_a.get("rot", 0)), 360) == posmod(int(rec.get("rot", cur_rot)), 360))
					break
			if not move_applied:
				_pending_op_ctx.clear()
				src_stack.append(rec)
				ValleyPocketUiTheme.play_sfx("deny", self)
				queue_redraw()
				return
			inverse_rec = {
				"undo_kind": "move",
				"kind": "move",
				"room_id": rid,
				"uid": m_uid,
				"x2": cur_x2,
				"z2": cur_z2,
				"rot": cur_rot,
			}
		"set_theme":
			var prev_th := String(stage.current_spec.get("theme", "oak_warm"))
			interior_op_requested.emit({"kind": "set_theme", "room_id": rid, "theme": String(rec.get("theme", "oak_warm"))})
			inverse_rec = {"undo_kind": "set_theme", "room_id": rid, "theme": prev_th}
		"set_floor_pattern":
			var rd_cur := home.rooms.get(rid, {}) as Dictionary if home != null else {}
			var prev_fp := int(rd_cur.get("floor_pattern", -1))
			interior_op_requested.emit({"kind": "set_floor_pattern", "room_id": rid, "floor_pattern": int(rec.get("floor_pattern", -1))})
			inverse_rec = {"undo_kind": "set_floor_pattern", "room_id": rid, "floor_pattern": prev_fp}
		_:
			interior_op_requested.emit(rec)
	if not inverse_rec.is_empty():
		dst_stack.append(inverse_rec)
		if dst_stack.size() > MAX_UNDO:
			dst_stack.remove_at(0)
	_pending_op_ctx.clear()
	_rebuild_shelf_entries()
	ValleyPocketUiTheme.play_sfx("tab", self)
	queue_redraw()


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_tier = M.ui_tier(vs)
	_is_compact = (_tier == M.TIER_TINY)
	var is_large := (_tier == M.TIER_DESKTOP and vs.x >= 860.0 and vs.y >= 520.0)
	var m := 8.0 if not is_large else 16.0

	# 1. Top-Left Room & Finish Strip (non-overlapping across 540, 640, 660 & 1320!)
	var k_h := 22.0 if not is_large else 28.0
	var top_h := k_h + (8.0 if not is_large else 12.0)
	var ky := m + (4.0 if not is_large else 6.0)
	var arr_w := 22.0 if not is_large else 28.0
	var rname_w := 40.0 if _is_compact else (48.0 if not is_large else 66.0)
	var th_w := 60.0 if _is_compact else (68.0 if not is_large else 98.0)
	var fl_w := 60.0 if _is_compact else (68.0 if not is_large else 98.0)
	var tl_w := 12.0 + arr_w * 2.0 + rname_w + 8.0 + th_w + 6.0 + fl_w
	_tl_rect = Rect2(m, m, tl_w, top_h)
	var x := m + 6.0
	_room_prev_r = Rect2(x, ky, arr_w, k_h)
	_room_next_r = Rect2(x + arr_w + rname_w, ky, arr_w, k_h)
	x = _room_next_r.end.x + 8.0
	_theme_btn_r = Rect2(x, ky, th_w, k_h)
	_floor_btn_r = Rect2(x + th_w + 6.0, ky, fl_w, k_h)

	# 2. Top-Right Lighting Preview | [undo] [redo] [check 完成]
	var light_w := 80.0 if not is_large else 92.0
	var undo_w := 24.0 if not is_large else 32.0
	var redo_w := undo_w
	var done_w := 28.0 if _is_compact else (60.0 if not is_large else 68.0)
	var tr_w := 12.0 + light_w + 10.0 + undo_w + 4.0 + redo_w + 6.0 + done_w
	_tr_rect = Rect2(vs.x - m - tr_w, m, tr_w, top_h)
	_light_rect = Rect2(_tr_rect.position.x + 6.0, ky, light_w, k_h)
	var lx := _light_rect.end.x + 10.0
	_undo_btn_r = Rect2(lx, ky, undo_w, k_h)
	_redo_btn_r = Rect2(_undo_btn_r.end.x + 4.0, ky, redo_w, k_h)
	_done_btn_r = Rect2(_redo_btn_r.end.x + 6.0, ky, done_w, k_h)

	# 3. Bottom Centered Merged Storage + Pocket Shelf (labeled tabs unlocked on 640 & 660!)
	var cell_sz := 44.0 if _is_compact else (46.0 if not is_large else 56.0)
	var gap := 5.0 if not is_large else 8.0
	var per_page := 8 if _is_compact else 10
	var shelf_h := 88.0 if _is_compact else (92.0 if not is_large else 112.0)
	var max_sw := vs.x - m * 2.0
	var shelf_w := minf(max_sw, maxf(320.0 if _is_compact else (520.0 if not is_large else 460.0), float(per_page) * cell_sz + float(per_page - 1) * gap + 28.0))
	_shelf_rect = Rect2(roundf((vs.x - shelf_w) * 0.5), roundf(vs.y - shelf_h - m), shelf_w, shelf_h)

	_shelf_tab_rects.clear()
	var stx := _shelf_rect.position.x + 8.0
	var sty := _shelf_rect.position.y + 6.0
	var stw := 30.0 if _is_compact else (60.0 if not is_large else 70.0)
	var sth := 20.0 if not is_large else 24.0
	for _ti in range(SHELF_TABS.size()):
		_shelf_tab_rects.append(Rect2(stx, sty, stw, sth))
		stx += stw + 4.0

	var total_pages := maxi(1, int(ceil(float(_shelf_entries.size()) / float(per_page))))
	_shelf_page = clampi(_shelf_page, 0, total_pages - 1)
	var start_idx := _shelf_page * per_page
	var count_vis := mini(per_page, _shelf_entries.size() - start_idx)
	_shelf_card_rects.clear()
	var row_y := sty + sth + 6.0
	var total_row_w := float(maxi(1, count_vis)) * cell_sz + float(maxi(0, count_vis - 1)) * gap
	var cx0 := roundf(_shelf_rect.position.x + (_shelf_rect.size.x - total_row_w) * 0.5)
	for i in range(count_vis):
		var e := _shelf_entries[start_idx + i]
		_shelf_card_rects.append({"entry": e, "rect": Rect2(cx0 + float(i) * (cell_sz + gap), row_y, cell_sz, cell_sz)})

	# Compute pagination hit rects inside _compute_layout() matching M.draw_pagination_bar!
	var pag_r := Rect2(_shelf_rect.end.x - (104.0 if not is_large else 128.0), _shelf_rect.position.y + 6.0, 96.0 if not is_large else 120.0, 20.0 if not is_large else 24.0)
	_shelf_pag_rects = _calc_pag_rects(pag_r, total_pages, not is_large)

	# Optional G11 room_drafts toggle pill inside the existing shelf top row (only shown when drafts exist)
	_draft_toggle_r = Rect2()
	if not _available_room_drafts.is_empty() and not _shelf_tab_rects.is_empty():
		var dt_x0 := _shelf_tab_rects[_shelf_tab_rects.size() - 1].end.x + 6.0
		var dt_x1 := (pag_r.position.x - 6.0) if total_pages > 1 else (_shelf_rect.end.x - 8.0)
		var avail_w := dt_x1 - dt_x0
		if avail_w >= 44.0:
			var want_w := minf(avail_w, 64.0 if _is_compact else (76.0 if not is_large else 88.0))
			_draft_toggle_r = Rect2(roundf(dt_x0), sty, roundf(want_w), sth)

	# 4. Steady Docked 3-Key Action Tray: [放这] / [旋转] / [收回|取消] OR G11 Room Draft Preview [应用] / [换案|退出] / [舍弃]
	_capsule_rect = Rect2()
	_draft_apply_r = Rect2()
	_draft_cycle_r = Rect2()
	_draft_discard_r = Rect2()
	if _mode != "none" and stage != null and not _active_item_id.is_empty():
		var tray_pad := 5.0 if _is_compact else 7.0
		var btn_gap := 5.0 if _is_compact else 6.0
		var bh := 26.0 if _is_compact else 30.0
		var w_place := 62.0 if _is_compact else 74.0
		var w_rot := bh
		var w_stow := (62.0 if _is_compact else 74.0) if _mode == "move" else bh
		var cap_w := tray_pad * 2.0 + w_place + btn_gap + w_rot + btn_gap + w_stow
		var cap_h := bh + tray_pad * 2.0
		var cap_x := clampf(roundf((vs.x - cap_w) * 0.5), m, vs.x - m - cap_w)
		var cap_y := clampf(roundf(_shelf_rect.position.y - cap_h - (6.0 if _is_compact else 8.0)), _tl_rect.end.y + 8.0, _shelf_rect.position.y - cap_h - 4.0)
		_capsule_rect = Rect2(cap_x, cap_y, cap_w, cap_h)
		var by := cap_y + tray_pad
		_cap_place_r = Rect2(cap_x + tray_pad, by, w_place, bh)
		_cap_rot_r = Rect2(_cap_place_r.end.x + btn_gap, by, w_rot, bh)
		_cap_stow_r = Rect2(_cap_rot_r.end.x + btn_gap, by, w_stow, bh)
	elif not _preview_draft_id.is_empty() and stage != null:
		var tray_pad_d := 5.0 if _is_compact else 7.0
		var btn_gap_d := 5.0 if _is_compact else 6.0
		var w_app := 62.0 if _is_compact else 74.0
		var w_cyc := 62.0 if _is_compact else 74.0
		var w_dis := 62.0 if _is_compact else 74.0
		var bh_d := 26.0 if _is_compact else 30.0
		var cap_w_d := tray_pad_d * 2.0 + w_app + btn_gap_d + w_cyc + btn_gap_d + w_dis
		var cap_h_d := bh_d + tray_pad_d * 2.0
		var cap_x_d := clampf(roundf((vs.x - cap_w_d) * 0.5), m, vs.x - m - cap_w_d)
		var cap_y_d := clampf(roundf(_shelf_rect.position.y - cap_h_d - (6.0 if _is_compact else 8.0)), _tl_rect.end.y + 8.0, _shelf_rect.position.y - cap_h_d - 4.0)
		_capsule_rect = Rect2(cap_x_d, cap_y_d, cap_w_d, cap_h_d)
		var by_d := cap_y_d + tray_pad_d
		_draft_apply_r = Rect2(cap_x_d + tray_pad_d, by_d, w_app, bh_d)
		_draft_cycle_r = Rect2(_draft_apply_r.end.x + btn_gap_d, by_d, w_cyc, bh_d)
		_draft_discard_r = Rect2(_draft_cycle_r.end.x + btn_gap_d, by_d, w_dis, bh_d)


func _calc_pag_rects(r: Rect2, total_pages: int, compact: bool) -> Dictionary:
	if total_pages <= 1:
		return {"prev_rect": Rect2(), "next_rect": Rect2()}
	var h := roundf(r.size.y)
	var btn_w := 22.0 if compact else 28.0
	var mid_w := 48.0 if compact else 58.0
	var total_w := btn_w * 2.0 + mid_w + 8.0
	var x0 := roundf(r.position.x + (r.size.x - total_w) * 0.5)
	var y0 := roundf(r.position.y)
	var prev_r := Rect2(x0, y0, btn_w, h)
	var next_r := Rect2(x0 + btn_w + 4.0 + mid_w + 4.0, y0, btn_w, h)
	return {"prev_rect": prev_r, "next_rect": next_r}


func _resolve_ui_root() -> Node:
	if is_instance_valid(_cached_ui_root):
		return _cached_ui_root
	var par := get_parent()
	while par != null:
		if par.has_method("screen_to_ui"):
			_cached_ui_root = par
			return par
		par = par.get_parent()
	return null


func _screen_to_ui(pt: Vector2) -> Vector2:
	var ur := _resolve_ui_root()
	if ur != null:
		return ur.call("screen_to_ui", pt) as Vector2
	return pt


func _ui_to_screen(pt: Vector2) -> Vector2:
	var ur := _resolve_ui_root()
	if ur != null:
		return ur.call("ui_to_screen", pt) as Vector2
	return pt


func _project_world(wp: Vector3) -> Vector2:
	if game != null:
		if game.has_method("_world_to_screen"):
			return _screen_to_ui(game.call("_world_to_screen", wp) as Vector2)
		var pcam: Camera3D = game.get("pixel_cam") as Camera3D
		if pcam != null and game.has_method("sub_vp_to_screen"):
			return _screen_to_ui(game.call("sub_vp_to_screen", pcam.unproject_position(wp)) as Vector2)
	return size * 0.5


func _has_text_input_focus() -> bool:
	var vp := get_viewport()
	if vp == null:
		return false
	var fo := vp.gui_get_focus_owner()
	return fo is LineEdit or fo is TextEdit


func _shelf_total_pages() -> int:
	var per_page := 8 if _is_compact else 10
	return maxi(1, int(ceil(float(_shelf_entries.size()) / float(per_page))))


func _point_hits_ui_chrome(mp: Vector2) -> bool:
	return _tl_rect.has_point(mp) or _tr_rect.has_point(mp) or _shelf_rect.has_point(mp) or (_capsule_rect.has_area() and _capsule_rect.has_point(mp))


func _collect_hit_rects() -> Dictionary:
	var hits: Dictionary = {
		"room_prev": _room_prev_r,
		"room_next": _room_next_r,
		"theme": _theme_btn_r,
		"floor": _floor_btn_r,
		"undo": _undo_btn_r,
		"redo": _redo_btn_r,
		"done": _done_btn_r,
	}
	hits["light"] = _light_rect
	for ti in range(_shelf_tab_rects.size()):
		hits["stab_%d" % ti] = _shelf_tab_rects[ti]
	for ci in range(_shelf_card_rects.size()):
		hits["scard_%d" % ci] = _shelf_card_rects[ci]["rect"] as Rect2
	var pr: Rect2 = _shelf_pag_rects.get("prev_rect", Rect2()) as Rect2
	var nr: Rect2 = _shelf_pag_rects.get("next_rect", Rect2()) as Rect2
	if pr.has_area():
		hits["pag_prev"] = pr
	if nr.has_area():
		hits["pag_next"] = nr
	if _draft_toggle_r.has_area():
		hits["draft_toggle"] = _draft_toggle_r
	if _capsule_rect.has_area():
		if _mode != "none":
			hits["cap_place"] = _cap_place_r
			hits["cap_rot"] = _cap_rot_r
			hits["cap_stow"] = _cap_stow_r
		elif not _preview_draft_id.is_empty():
			hits["draft_apply"] = _draft_apply_r
			hits["draft_cycle"] = _draft_cycle_r
			hits["draft_discard"] = _draft_discard_r
	return hits


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	_kstate.update(self, event, _collect_hit_rects())
	if event is InputEventMouseMotion:
		var mp := (event as InputEventMouseMotion).position
		if _drag_pending and not _drag_active and (mp - _drag_press_pos).length() >= 8.0:
			_activate_furniture_drag()
		if _mode != "none" and (_ghost_dragging or _drag_active) and player_controller != null and player_controller.has_method("raycast_indoor_floor_from_screen"):
			var hit: Dictionary = player_controller.call("raycast_indoor_floor_from_screen", _ui_to_screen(mp), 0.0) as Dictionary
			if bool(hit.get("ok", false)):
				var hp := hit["pos"] as Vector3
				var fp := IsleRoomLayoutScript.get_item_footprint(_active_item_id, db, _cand_rot)
				var nc := IsleRoomLayoutScript.world_to_min_cell(hp.x, hp.z, fp)
				if nc.x != _cand_x2 or nc.y != _cand_z2:
					_cand_x2 = nc.x
					_cand_z2 = nc.y
					_auto_align_wall_yaw()
					_sync_rot_pivot()
					_revalidate_candidate()
					_sync_ghost_transform()
					queue_redraw()
	elif event is InputEventMouseButton and not (event as InputEventMouseButton).pressed:
		var mb_up := event as InputEventMouseButton
		if mb_up.button_index == MOUSE_BUTTON_LEFT and _ghost_dragging:
			_ghost_dragging = false
			accept_event()
		elif mb_up.button_index == MOUSE_BUTTON_LEFT and _drag_pending:
			var was_drag := _drag_active
			var d_uid := _drag_uid
			var orig_x2 := _drag_orig_x2
			var orig_z2 := _drag_orig_z2
			var orig_rot := _drag_orig_rot
			_reset_drag_state(false)
			if was_drag:
				_revalidate_candidate()
				var moved_any := (_cand_x2 != orig_x2 or _cand_z2 != orig_z2 or _cand_rot != orig_rot)
				if bool(_cand_check.get("ok", false)):
					if moved_any:
						_commit_place_or_move()
					else:
						# Stay in move mode with original node hidden so user can rotate/nudge without duplicate!
						_set_hidden_drag_node(d_uid)
						queue_redraw()
				else:
					# Conflict auto-revert with visible damped shake before clearing selection!
					_shake_t = 0.24
					_pending_conflict_revert = true
					ValleyPocketUiTheme.play_sfx("deny", self)
					queue_redraw()
			elif not d_uid.is_empty():
				# Quick tap (< 0.14s): select placed furniture into 3-key action capsule (hiding original node!)
				_begin_move_existing(d_uid)
				queue_redraw()
			accept_event()
	elif event is InputEventMagnifyGesture:
		var crig_in: Variant = player_controller.get("camera_rig") if player_controller != null else null
		if crig_in != null and crig_in.has_method("apply_magnify_gesture"):
			crig_in.call("apply_magnify_gesture", (event as InputEventMagnifyGesture).factor)
		accept_event()
		return
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		var mp := mb.position
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			if _shelf_rect.has_point(mp):
				if _shelf_page > 0:
					_shelf_page -= 1
					_compute_layout()
					queue_redraw()
				accept_event(); return
			if _mode != "none":
				_rotate_candidate(_rot_step_deg(mb.shift_pressed or mb.ctrl_pressed))
				accept_event(); return
			var crig_wu: Variant = player_controller.get("camera_rig") if player_controller != null else null
			if crig_wu != null:
				crig_wu.call("step_zoom", -1); accept_event(); return
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if _shelf_rect.has_point(mp):
				if _shelf_page + 1 < _shelf_total_pages():
					_shelf_page += 1
					_compute_layout()
					queue_redraw()
				accept_event(); return
			if _mode != "none":
				_rotate_candidate(-_rot_step_deg(mb.shift_pressed or mb.ctrl_pressed))
				accept_event(); return
			var crig_wd: Variant = player_controller.get("camera_rig") if player_controller != null else null
			if crig_wd != null:
				crig_wd.call("step_zoom", 1); accept_event(); return
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			if _mode != "none":
				_rotate_candidate(_rot_step_deg(mb.shift_pressed))
				accept_event()
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		# 1. Top-Right Controls
		if _done_btn_r.has_point(mp):
			close_mode(); accept_event(); return
		if _undo_btn_r.has_point(mp):
			if not _is_guest_co_decor():
				_trigger_undo(false)
			accept_event(); return
		if _redo_btn_r.has_point(mp):
			if not _is_guest_co_decor():
				_trigger_undo(true)
			accept_event(); return
		if _light_rect.has_point(mp) and stage != null:
			stage.set_visual_light_preview(M.next_light_preview(stage.visual_light_preview_idx))
			ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw(); accept_event(); return
		# 2. Top-Left Room & Finish Controls
		if _room_prev_r.has_point(mp) or _room_next_r.has_point(mp):
			if home != null and stage != null:
				var unlocked := home.get_unlocked_rooms()
				if unlocked.size() > 1:
					var ci := unlocked.find(stage.room_id)
					var step := -1 if _room_prev_r.has_point(mp) else 1
					var nxt := unlocked[posmod(ci + step, unlocked.size())]
					_cancel_selection()
					_clear_guest_pending_op()
					clear_room_draft_preview()
					_undo_stack.clear()
					_redo_stack.clear()
					_undo_room_id = nxt
					room_switch_requested.emit(nxt)
					ValleyPocketUiTheme.play_sfx("tab", self)
			accept_event(); return
		if _theme_btn_r.has_point(mp) and home != null and stage != null and home.stage > 0 and not _is_guest_co_decor():
			var cur_th := String(stage.current_spec.get("theme", "oak_warm"))
			_push_undo({"undo_kind": "set_theme", "room_id": stage.room_id, "theme": cur_th})
			interior_op_requested.emit({"kind": "set_theme", "room_id": stage.room_id, "theme": RoomShellBuilder.next_theme_id(cur_th)})
			ValleyPocketUiTheme.play_sfx("tab", self)
			accept_event(); return
		if _floor_btn_r.has_point(mp) and home != null and stage != null and home.stage > 0 and not _is_guest_co_decor():
			var rd := home.rooms.get(stage.room_id, {}) as Dictionary
			var cur_fp := int(rd.get("floor_pattern", -1))
			_push_undo({"undo_kind": "set_floor_pattern", "room_id": stage.room_id, "floor_pattern": cur_fp})
			var n_pats := maxi(1, IsleInteriorSpecsScript.FLOOR_LAYING_KEYS.size())
			var next_fp := (cur_fp + 1) % n_pats
			interior_op_requested.emit({"kind": "set_floor_pattern", "room_id": stage.room_id, "floor_pattern": next_fp})
			ValleyPocketUiTheme.play_sfx("tab", self)
			accept_event(); return
		# 3. Floating Action Capsule (item edit OR G11 room draft preview)
		if _capsule_rect.has_area() and _capsule_rect.has_point(mp):
			if _mode != "none":
				if _cap_place_r.has_point(mp):
					_commit_place_or_move()
				elif _cap_rot_r.has_point(mp):
					_rotate_candidate(_rot_step_deg(mb.shift_pressed))
				elif _cap_stow_r.has_point(mp):
					_commit_stow()
			elif not _preview_draft_id.is_empty():
				if _draft_apply_r.has_point(mp):
					apply_previewed_room_draft()
				elif _draft_cycle_r.has_point(mp):
					cycle_room_draft_preview(1)
				elif _draft_discard_r.has_point(mp):
					discard_previewed_room_draft()
			accept_event(); return
		# 4. Shelf Tabs, G11 Room Draft Toggle, Pagination & Item Cards
		if _shelf_rect.has_point(mp):
			if _draft_toggle_r.has_area() and _draft_toggle_r.has_point(mp):
				if _preview_draft_id.is_empty():
					cycle_room_draft_preview(1)
				else:
					clear_room_draft_preview()
					_compute_layout()
					ValleyPocketUiTheme.play_sfx("tab", self)
					queue_redraw()
				accept_event(); return
			for ti in range(_shelf_tab_rects.size()):
				if _shelf_tab_rects[ti].has_point(mp):
					_shelf_cat = String(SHELF_TABS[ti]["id"])
					_shelf_page = 0
					_rebuild_shelf_entries()
					queue_redraw(); accept_event(); return
			var pr: Rect2 = _shelf_pag_rects.get("prev_rect", Rect2()) as Rect2
			var nr: Rect2 = _shelf_pag_rects.get("next_rect", Rect2()) as Rect2
			if pr.has_area() and pr.has_point(mp):
				if _shelf_page > 0:
					_shelf_page -= 1
					_compute_layout()
					queue_redraw()
				accept_event(); return
			if nr.has_area() and nr.has_point(mp):
				if _shelf_page + 1 < _shelf_total_pages():
					_shelf_page += 1
					_compute_layout()
					queue_redraw()
				accept_event(); return
			for cd in _shelf_card_rects:
				if (cd["rect"] as Rect2).has_point(mp):
					if not _has_guest_pending_op():
						_begin_place_from_entry(cd["entry"] as Dictionary)
						queue_redraw()
					accept_event(); return
			accept_event(); return
		# 5. Click inside 3D Room Viewport: place if holding ghost, else pick 3D furniture via ray first!
		if _has_guest_pending_op():
			accept_event(); return
		if player_controller != null and player_controller.has_method("raycast_indoor_floor_from_screen"):
			var hit: Dictionary = player_controller.call("raycast_indoor_floor_from_screen", _ui_to_screen(mp), 0.0) as Dictionary
			if bool(hit.get("ok", false)):
				var hp := hit["pos"] as Vector3
				if _mode != "none":
					var fp_t := IsleRoomLayoutScript.get_item_footprint(_active_item_id, db, _cand_rot)
					var nc_t := IsleRoomLayoutScript.world_to_min_cell(hp.x, hp.z, fp_t)
					var moved_cell := (nc_t.x != _cand_x2 or nc_t.y != _cand_z2)
					if moved_cell:
						_cand_x2 = nc_t.x
						_cand_z2 = nc_t.y
						_auto_align_wall_yaw()
						_sync_rot_pivot()
						_revalidate_candidate()
						_sync_ghost_transform()
						queue_redraw()
					if mb.double_click and not moved_cell:
						_ghost_dragging = false
						_commit_place_or_move()
					else:
						_ghost_dragging = true
				elif stage != null:
					var uid := ""
					var ro: Variant = hit.get("ray_origin", null)
					var rd: Variant = hit.get("ray_dir", null)
					if ro is Vector3 and rd is Vector3:
						var ray_hit: Dictionary = stage.pick_placed_item_hit_by_ray(ro as Vector3, rd as Vector3)
						uid = String(ray_hit.get("uid", ""))
					if uid.is_empty():
						uid = stage.pick_placed_item_uid_at_world(hp.x, hp.z)
					if not uid.is_empty():
						var entry := stage.get_furniture_entry(uid)
						_drag_pending = true
						_drag_active = false
						_drag_uid = uid
						_drag_press_sec = 0.0
						_drag_press_pos = mp
						_drag_orig_x2 = int(entry.get("x2", 0))
						_drag_orig_z2 = int(entry.get("z2", 0))
						_drag_orig_rot = int(entry.get("rot", 0))
				accept_event()


func _unhandled_input(event: InputEvent) -> void:
	if not is_open:
		return
	if event is InputEventMagnifyGesture:
		var crig_inu: Variant = player_controller.get("camera_rig") if player_controller != null else null
		if crig_inu != null and crig_inu.has_method("apply_magnify_gesture"):
			crig_inu.call("apply_magnify_gesture", (event as InputEventMagnifyGesture).factor)
		var vp_mg := get_viewport()
		if vp_mg != null:
			vp_mg.set_input_as_handled()
		return
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		if _has_text_input_focus():
			return
		var kc := (event as InputEventKey).keycode
		match kc:
			KEY_ESCAPE, KEY_H:
				if _has_guest_pending_op():
					close_mode()
				elif _mode != "none":
					_cancel_selection(); queue_redraw()
				elif not _preview_draft_id.is_empty():
					clear_room_draft_preview(); _compute_layout(); queue_redraw()
				else:
					close_mode()
				get_viewport().set_input_as_handled()
			KEY_R:
				if _mode != "none" and not _has_guest_pending_op():
					_rotate_candidate(_rot_step_deg((event as InputEventKey).shift_pressed))
					get_viewport().set_input_as_handled()
			KEY_Z:
				if ((event as InputEventKey).ctrl_pressed or (event as InputEventKey).meta_pressed) and not _is_guest_co_decor() and not _has_guest_pending_op():
					_trigger_undo((event as InputEventKey).shift_pressed)
					get_viewport().set_input_as_handled()
			KEY_Y:
				if ((event as InputEventKey).ctrl_pressed or (event as InputEventKey).meta_pressed) and not _is_guest_co_decor() and not _has_guest_pending_op():
					_trigger_undo(true)
					get_viewport().set_input_as_handled()
			KEY_Q:
				if player_controller != null and player_controller.get("camera_rig") != null:
					player_controller.get("camera_rig").call("step_peek_yaw", -1, true)
					get_viewport().set_input_as_handled()
			KEY_E:
				if player_controller != null and player_controller.get("camera_rig") != null:
					player_controller.get("camera_rig").call("step_peek_yaw", 1, true)
					get_viewport().set_input_as_handled()
			KEY_V:
				if not (event as InputEventKey).is_command_or_control_pressed() and player_controller != null and player_controller.get("camera_rig") != null:
					player_controller.get("camera_rig").call("toggle_overhead_view", false)
					get_viewport().set_input_as_handled()
			KEY_X, KEY_BACKSPACE:
				if _mode != "none" and not _has_guest_pending_op():
					_commit_stow(); get_viewport().set_input_as_handled()
			KEY_SPACE, KEY_ENTER:
				if _mode != "none" and not _has_guest_pending_op():
					_commit_place_or_move(); get_viewport().set_input_as_handled()
			KEY_W, KEY_UP:
				if _mode != "none" and not _has_guest_pending_op(): _cand_z2 -= 1; _clamp_candidate_to_room(); _auto_align_wall_yaw(); _sync_rot_pivot(); _revalidate_candidate(); _sync_ghost_transform(); queue_redraw(); get_viewport().set_input_as_handled()
			KEY_S, KEY_DOWN:
				if _mode != "none" and not _has_guest_pending_op(): _cand_z2 += 1; _clamp_candidate_to_room(); _auto_align_wall_yaw(); _sync_rot_pivot(); _revalidate_candidate(); _sync_ghost_transform(); queue_redraw(); get_viewport().set_input_as_handled()
			KEY_A, KEY_LEFT:
				if _mode != "none" and not _has_guest_pending_op(): _cand_x2 -= 1; _clamp_candidate_to_room(); _auto_align_wall_yaw(); _sync_rot_pivot(); _revalidate_candidate(); _sync_ghost_transform(); queue_redraw(); get_viewport().set_input_as_handled()
			KEY_D, KEY_RIGHT:
				if _mode != "none" and not _has_guest_pending_op(): _cand_x2 += 1; _clamp_candidate_to_room(); _auto_align_wall_yaw(); _sync_rot_pivot(); _revalidate_candidate(); _sync_ghost_transform(); queue_redraw(); get_viewport().set_input_as_handled()


func _draw() -> void:
	if not is_open or stage == null or home == null:
		return
	_compute_layout()
	var f := M.get_body_font()
	if f == null:
		return

	# 1. 3D Local 2.4m Warm-Sand Ruler Grid + 2px Green/Red Trapezoidal Footprint + Conflict Pill
	if _mode != "none" and not _active_item_id.is_empty():
		_draw_3d_placement_overlay(f)

	# 2. Top-Left Room Switcher + Theme + Floor Pattern Floating Strip (Icon-Led!)
	M.draw_chassis(self, _tl_rect, true, M.COL_PANEL)
	var unlocked := home.get_unlocked_rooms()
	var r_idx := maxi(0, unlocked.find(stage.room_id))
	var multi_r := unlocked.size() > 1
	M.draw_icon_keycap(self, _room_prev_r, "chevron_left", "", "normal" if multi_r else "locked", multi_r and _kstate.is_pressed("room_prev"), multi_r and _kstate.is_hovered("room_prev"))
	var rn_lbl := String(IsleHomeScript.ROOM_NAMES_ZH.get(stage.room_id, stage.room_id))
	if multi_r and not _is_compact:
		rn_lbl = "%s %d/%d" % [rn_lbl, r_idx + 1, unlocked.size()]
	M.draw_text(self, f, Vector2(_room_prev_r.end.x, M.text_baseline_y(_room_prev_r.position.y, _room_prev_r.size.y, 12)), M.fit_text_px(rn_lbl, _room_next_r.position.x - _room_prev_r.end.x, 12), HORIZONTAL_ALIGNMENT_CENTER, _room_next_r.position.x - _room_prev_r.end.x, 12, M.COL_INK_DEEP)
	M.draw_icon_keycap(self, _room_next_r, "chevron_right", "", "normal" if multi_r else "locked", multi_r and _kstate.is_pressed("room_next"), multi_r and _kstate.is_hovered("room_next"))

	var can_finish := home.stage > 0
	var raw_th := "帐篷" if not can_finish else IsleInteriorSpecsScript.theme_label_zh(String(stage.current_spec.get("theme", "oak_warm"))).replace("客厅", "").replace("书房", "").replace("花房", "")
	var th_nm := raw_th.substr(0, 2) if _is_compact else raw_th
	M.draw_icon_keycap(self, _theme_btn_r, "roller", th_nm, "normal" if can_finish else "locked", can_finish and _kstate.is_pressed("theme"), can_finish and _kstate.is_hovered("theme"))

	var rd := home.rooms.get(stage.room_id, {}) as Dictionary
	var fp_i := int(rd.get("floor_pattern", -1))
	var raw_fl := "草席"
	if can_finish:
		if fp_i >= 0 and fp_i < IsleInteriorSpecsScript.FLOOR_LAYING_KEYS.size():
			var lk_fp := IsleInteriorSpecsScript.FLOOR_LAYING_KEYS[fp_i]
			raw_fl = String(ValleyRoomFinishesScript.LAYING.get(lk_fp, RoomShellBuilder.floor_pattern_label_zh(fp_i)))
		else:
			raw_fl = "原木地板"
	var fl_nm := raw_fl.substr(0, 2) if _is_compact else raw_fl
	M.draw_icon_keycap(self, _floor_btn_r, "window", fl_nm, "normal" if can_finish else "locked", can_finish and _kstate.is_pressed("floor"), can_finish and _kstate.is_hovered("floor"))

	# 3. Top-Right Lighting Preview + Hairline + Undo + Done Strip
	M.draw_chassis(self, _tr_rect, true, M.COL_PANEL)
	M.draw_light_key(self, _light_rect, stage.visual_light_preview_idx, _kstate)
	M.draw_hairline(self, _undo_btn_r.position.x - 4.0, _undo_btn_r.position.y + 2.0, _undo_btn_r.size.y - 4.0, true, M.COL_LO)
	var can_undo := (not _is_guest_co_decor()) and (not _undo_stack.is_empty())
	M.draw_icon_keycap(self, _undo_btn_r, "undo", "", "normal" if can_undo else "locked", can_undo and _kstate.is_pressed("undo"), can_undo and _kstate.is_hovered("undo"))
	var can_redo := (not _is_guest_co_decor()) and (not _redo_stack.is_empty())
	M.draw_icon_keycap(self, _redo_btn_r, "redo", "", "normal" if can_redo else "locked", can_redo and _kstate.is_pressed("redo"), can_redo and _kstate.is_hovered("redo"))
	M.draw_icon_keycap(self, _done_btn_r, "check", "" if _is_compact else "完成", "mint", _kstate.is_pressed("done"), _kstate.is_hovered("done"))

	# 4. Floating 3-Key Action Tray (ONLY Coral CTA = [check 放这] OR [check 应用]!)
	if _capsule_rect.has_area():
		M.draw_chassis(self, _capsule_rect, true, M.COL_PANEL)
		if _mode != "none":
			var valid_ok := bool(_cand_check.get("ok", false))
			M.draw_icon_keycap(self, _cap_place_r, "check", "放这", "coral" if valid_ok else "locked", valid_ok and _kstate.is_pressed("cap_place"), valid_ok and _kstate.is_hovered("cap_place"))
			M.draw_icon_keycap(self, _cap_rot_r, "rotate_45", "", "normal", _kstate.is_pressed("cap_rot"), _kstate.is_hovered("cap_rot"))
			M.draw_icon_keycap(self, _cap_stow_r, "package" if _mode == "move" else "close", "收回" if _mode == "move" else "", "normal", _kstate.is_pressed("cap_stow"), _kstate.is_hovered("cap_stow"))
		elif not _preview_draft_id.is_empty():
			var d_title := String(_preview_draft.get("title", "布置草案")).strip_edges()
			if d_title.is_empty():
				d_title = "布置草案"
			var d_cnt := (_preview_draft.get("items", []) as Array).size() if (_preview_draft.get("items") is Array) else 0
			var d_pill := "%s（%d 件预览）" % [d_title, d_cnt]
			var d_pw := clampf(roundf(M.measure_text_px(d_pill, 12) + 28.0), 84.0, size.x - 20.0)
			var d_pr := Rect2(roundf((size.x - d_pw) * 0.5), roundf(_capsule_rect.position.y - 30.0), d_pw, 24.0)
			M._draw_round_box(self, d_pr, M.COL_SCREEN, M.COL_LINE, 2, 10, M.COL_FLOAT_SHADOW, Vector2(0.0, 2.0), 4)
			M.draw_text(self, f, Vector2(d_pr.position.x + 14.0, M.text_baseline_y(d_pr.position.y, d_pr.size.y, 12)), M.fit_text_px(d_pill, d_pw - 28.0, 12), HORIZONTAL_ALIGNMENT_CENTER, d_pw - 28.0, 12, M.COL_INK_DEEP)
			M.draw_icon_keycap(self, _draft_apply_r, "check", "应用", "coral", _kstate.is_pressed("draft_apply"), _kstate.is_hovered("draft_apply"))
			var cyc_lbl := "换案" if _available_room_drafts.size() > 1 else "退出"
			var cyc_ic := "chevron_right" if _available_room_drafts.size() > 1 else "close"
			M.draw_icon_keycap(self, _draft_cycle_r, cyc_ic, cyc_lbl, "normal", _kstate.is_pressed("draft_cycle"), _kstate.is_hovered("draft_cycle"))
			M.draw_icon_keycap(self, _draft_discard_r, "trash", "舍弃", "danger", _kstate.is_pressed("draft_discard"), _kstate.is_hovered("draft_discard"))

	# 5. Centered Bottom Merged Storage + Pocket 3D-Thumb Drawer (Icon-First Tabs + Clean Cards!)
	M.draw_chassis(self, _shelf_rect, true, M.COL_PANEL)
	for ti in range(SHELF_TABS.size()):
		var act := (String(SHELF_TABS[ti]["id"]) == _shelf_cat)
		var stk := "stab_%d" % ti
		M.draw_icon_keycap(self, _shelf_tab_rects[ti], String(SHELF_TABS[ti]["icon"]), "" if _is_compact else String(SHELF_TABS[ti]["label"]), "mint" if act else "normal", _kstate.is_pressed(stk), _kstate.is_hovered(stk))
	if _draft_toggle_r.has_area():
		var dt_lbl := "草案" if _is_compact else ("草案 %d" % _available_room_drafts.size())
		M.draw_icon_keycap(self, _draft_toggle_r, "house_edit", dt_lbl, "mint" if not _preview_draft_id.is_empty() else "normal", _kstate.is_pressed("draft_toggle"), _kstate.is_hovered("draft_toggle"))
	var per_page := 8 if _is_compact else 10
	var total_pages := maxi(1, int(ceil(float(_shelf_entries.size()) / float(per_page))))
	var is_large_p := (_tier == M.TIER_DESKTOP and size.x >= 860.0 and size.y >= 520.0)
	var pag_r := Rect2(_shelf_rect.end.x - (104.0 if not is_large_p else 128.0), _shelf_rect.position.y + 6.0, 96.0 if not is_large_p else 120.0, 20.0 if not is_large_p else 24.0)
	M.draw_pagination_bar(self, pag_r, _shelf_page, total_pages, not is_large_p, _kstate)

	if _shelf_card_rects.is_empty():
		M.draw_text(self, f, Vector2(_shelf_rect.position.x + 12.0, _shelf_rect.position.y + _shelf_rect.size.y * 0.68), "暂无家具", HORIZONTAL_ALIGNMENT_CENTER, _shelf_rect.size.x - 24.0, 12, M.COL_SCREEN_DIM)
	else:
		for ci in range(_shelf_card_rects.size()):
			var cd := _shelf_card_rects[ci]
			var r := cd["rect"] as Rect2
			var e := cd["entry"] as Dictionary
			var iid := String(e["id"])
			var var_s := String(e.get("variant", ""))
			var is_sel := (_mode == "new" and _active_item_id == iid and _active_variant == var_s and _active_source == String(e["source"]))
			var sck := "scard_%d" % ci
			var cf := M.draw_slot_keytile(self, r, is_sel, _kstate.is_pressed(sck), _kstate.is_hovered(sck), true)
			var th: Texture2D = thumb_baker.get_thumb(iid, var_s) if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
			if th != null:
				M.draw_pixel_thumb(self, th, cf.grow(-2.0))
			# Subtle 6x6 warm-gold corner pip ONLY for pocket items (storage items stay 100% clean!)
			if String(e["source"]) == "pocket":
				draw_rect(Rect2(cf.position.x + 3.0, cf.position.y + 3.0, 6.0, 6.0), M.COL_GOLD, true)
				draw_rect(Rect2(cf.position.x + 3.0, cf.position.y + 3.0, 6.0, 6.0), M.COL_LINE, false, 1.0)
			var cnt := int(e.get("count", 1))
			if cnt > 1:
				var cnt_s := "×%d" % cnt
				var cw_b := clampf(M.measure_text_px(cnt_s, 12) + 6.0, 18.0, cf.size.x - 2.0)
				var cnt_r := Rect2(roundf(cf.end.x - cw_b - 1.0), roundf(cf.end.y - 13.0), roundf(cw_b), 13.0)
				M._draw_round_box(self, cnt_r, M.COL_SCREEN, M.COL_LINE, 1, 4)
				M.draw_text(self, f, Vector2(cnt_r.position.x, M.text_baseline_y(cnt_r.position.y, cnt_r.size.y, 12)), cnt_s, HORIZONTAL_ALIGNMENT_CENTER, cnt_r.size.x, 12, M.COL_INK_DEEP)


func _draw_3d_placement_overlay(f: Font) -> void:
	var fp := IsleRoomLayoutScript.get_item_footprint(_active_item_id, db, _cand_rot)
	var wc := IsleRoomLayoutScript.cell_to_world_center(_cand_x2, _cand_z2, fp)
	var shake_px := 0.0 if IsleMotionScript.is_reduced_motion() else (sin(_shake_t * 52.0) * (_shake_t / 0.24) * 4.0 if _shake_t > 0.0 else 0.0)
	var shake_v := Vector2(roundf(shake_px), 0.0)

	# 1. Local 2.4m Warm-Sand 0.5m Ruler Grid (radial alpha fade, never noisy full-room checkerboard!)
	var gx0 := int(floor((wc.x - 2.4) / 0.5))
	var gx1 := int(ceil((wc.x + 2.4) / 0.5))
	var gz0 := int(floor((wc.z - 2.4) / 0.5))
	var gz1 := int(ceil((wc.z + 2.4) / 0.5))
	var hx := float(stage.current_mask_info.get("hx", 4.8)) - 0.35
	var hz := float(stage.current_mask_info.get("hz", 3.6)) - 0.35
	var fz := float(stage.current_mask_info.get("fz", 3.6)) - 0.35
	for ix in range(gx0, gx1 + 1):
		var wx := clampf(float(ix) * 0.5, -hx, hx)
		var dist_x := absf(wx - wc.x)
		if dist_x > 2.45: continue
		var a := lerpf(0.46, 0.10, clampf(dist_x / 2.45, 0.0, 1.0))
		var p0 := _project_world(Vector3(wx, 0.02, clampf(wc.z - 2.4, -hz, fz)))
		var p1 := _project_world(Vector3(wx, 0.02, clampf(wc.z + 2.4, -hz, fz)))
		draw_line(p0, p1, Color(0.79, 0.73, 0.62, a), 1.0)
	for iz in range(gz0, gz1 + 1):
		var wz := clampf(float(iz) * 0.5, -hz, fz)
		var dist_z := absf(wz - wc.z)
		if dist_z > 2.45: continue
		var a := lerpf(0.46, 0.10, clampf(dist_z / 2.45, 0.0, 1.0))
		var p0 := _project_world(Vector3(clampf(wc.x - 2.4, -hx, hx), 0.02, wz))
		var p1 := _project_world(Vector3(clampf(wc.x + 2.4, -hx, hx), 0.02, wz))
		draw_line(p0, p1, Color(0.79, 0.73, 0.62, a), 1.0)

	# 2. 2px Mint / Crimson Trapezoidal Footprint Quad (wrapping actual rotated 3D mesh bounds) + Front Facing Direction Chevron
	var sy_raw := float(_cand_check.get("surface_y", 0.0))
	if sy_raw > 0.01 and stage.site_id != IsleInteriorStageScript.Cabin.SITE:
		sy_raw *= IsleInteriorStageScript.INDOOR_FURN_SCALE
	var y_fp := sy_raw + 0.03
	var r_rad := deg_to_rad(float(_cand_rot))
	var fp_base := IsleRoomLayoutScript.get_item_footprint(_active_item_id, db, 0)
	var base_hx := float(fp_base.x) * 0.25
	var base_hz := float(fp_base.y) * 0.25
	var loc_min_x := -base_hx
	var loc_max_x := base_hx
	var loc_min_z := -base_hz
	var loc_max_z := base_hz
	if _has_ghost_aabb and _ghost_node != null and is_instance_valid(_ghost_node) and IsleRoomLayoutScript.get_item_place_layer(_active_item_id, db) != "wall":
		var sc_f := _ghost_node.scale.x
		loc_min_x = minf(loc_min_x, _ghost_local_aabb.position.x * sc_f - 0.05)
		loc_max_x = maxf(loc_max_x, _ghost_local_aabb.end.x * sc_f + 0.05)
		loc_min_z = minf(loc_min_z, _ghost_local_aabb.position.z * sc_f - 0.05)
		loc_max_z = maxf(loc_max_z, _ghost_local_aabb.end.z * sc_f + 0.05)
	var xf_fp := Transform3D(Basis(Vector3.UP, r_rad), Vector3(wc.x, y_fp, wc.z))
	var pts := PackedVector2Array([
		(_project_world(xf_fp * Vector3(loc_min_x, 0.0, loc_min_z)) + shake_v).round(),
		(_project_world(xf_fp * Vector3(loc_max_x, 0.0, loc_min_z)) + shake_v).round(),
		(_project_world(xf_fp * Vector3(loc_max_x, 0.0, loc_max_z)) + shake_v).round(),
		(_project_world(xf_fp * Vector3(loc_min_x, 0.0, loc_max_z)) + shake_v).round(),
	])
	var ok := bool(_cand_check.get("ok", false))
	var edge_c := M.COL_ON if ok else M.COL_DANGER
	var fill_c := Color(edge_c.r, edge_c.g, edge_c.b, 0.20)
	draw_colored_polygon(pts, fill_c)
	for i in range(4):
		draw_line(pts[i], pts[(i + 1) % 4], edge_c, 2.0)
	if IsleRoomLayoutScript.get_item_place_layer(_active_item_id, db) != "wall":
		var mid_x := (loc_min_x + loc_max_x) * 0.5
		var tip_w := xf_fp * Vector3(mid_x, 0.0, loc_max_z + 0.26)
		var base_l := xf_fp * Vector3(mid_x - 0.18, 0.0, loc_max_z + 0.03)
		var base_r := xf_fp * Vector3(mid_x + 0.18, 0.0, loc_max_z + 0.03)
		var tri := PackedVector2Array([
			(_project_world(tip_w) + shake_v).round(),
			(_project_world(base_r) + shake_v).round(),
			(_project_world(base_l) + shake_v).round(),
		])
		draw_colored_polygon(tri, edge_c)

	# 3. Cozy rounded item name + footprint pill OR red conflict pill above ghost (24px tall, 14px side pad)
	var top_pt := _project_world(Vector3(wc.x, y_fp + 1.15, wc.z)) + shake_v
	var dim_fp := fp_base if (_cand_rot % 90 != 0) else fp
	var dir_lbl := COMPASS_8_ZH[posmod(int(roundf(float(_cand_rot) / 45.0)), 8)]
	var pill_txt := "%s（%.1f×%.1fm · %s）" % [db.get_item_name(_active_item_id), float(dim_fp.x) * 0.5, float(dim_fp.y) * 0.5, dir_lbl] if _cand_rot != 0 else "%s（%.1f×%.1fm）" % [db.get_item_name(_active_item_id), float(dim_fp.x) * 0.5, float(dim_fp.y) * 0.5]
	if not ok and not String(_cand_check.get("label", "")).is_empty():
		pill_txt = String(_cand_check["label"])
	var pill_h := 24.0
	var pw := clampf(roundf(M.measure_text_px(pill_txt, 12) + 28.0), 48.0, size.x - 20.0)
	var clean_pill := M.fit_text_px(pill_txt, pw - 28.0, 12)
	var max_pill_y := (_capsule_rect.position.y - pill_h - 6.0) if _capsule_rect.has_area() else (_shelf_rect.position.y - 68.0)
	var pr := Rect2(
		clampf(roundf(top_pt.x - pw * 0.5), 10.0, size.x - pw - 10.0),
		clampf(roundf(top_pt.y - 28.0), _tl_rect.end.y + 6.0, maxf(_tl_rect.end.y + 6.0, max_pill_y)),
		pw,
		pill_h
	)
	var pill_bg := M.COL_SCREEN if ok else Color("#FDF1EA")
	var pill_bd := M.COL_LINE if ok else M.COL_DANGER
	M._draw_round_box(self, pr, pill_bg, pill_bd, 2, 10, M.COL_FLOAT_SHADOW, Vector2(0.0, 2.0), 4)
	M.draw_text(self, f, Vector2(pr.position.x + 14.0, M.text_baseline_y(pr.position.y, pr.size.y, 12)), clean_pill, HORIZONTAL_ALIGNMENT_CENTER, pr.size.x - 28.0, 12, M.COL_INK_DEEP if ok else M.COL_DANGER)
