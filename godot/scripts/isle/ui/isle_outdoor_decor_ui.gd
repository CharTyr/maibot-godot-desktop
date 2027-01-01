extends Control
class_name IsleOutdoorDecorUi
## Full Warm-Atelier 3D Outdoor Furniture Workbench (bringing back valley_owned_decor.gd craft x IsleInteriorDecorUi):
## - Supports THREE entry modes:
##     1. begin_place_from_pocket(slot_idx, item_id, variant) — immediate 3D placement with shelf ready
##     2. begin_edit_existing(pid) — move/rotate/stow placed outdoor furniture (hiding original node cleanly)
##     3. open_workbench() — browse shelf + directly click/drag any placed outdoor furniture in 3D
## - Mouse tracking across terrain, center-preserving 45°/90° 8-direction rotation (zero jump/drift!),
##   exact WORLD_OUTDOOR_FURN_SCALE (1.18) ghost parity + front-facing direction chevron
## - Press-hold-drag (0.14s / 8px) direct repositioning of placed furniture with 0.24s conflict auto-revert shake
## - Top-right 4-time visual light preview [晨/昼/暮/夜] (non-mutating) + multi-step [撤销] + [完成]
## - Centered bottom owned Pocket Furniture Shelf w/ category tabs, 3D thumbnails, count badges & pagination
## - WASD / middle-drag pan the camera, right-drag / Q/E peek, arrows nudge the selected item or pan when idle
## - Zero pure black, crisp pixel-stepped Millennium chrome, 1320x828 (660x414 @2x) & 540x360 zero-overflow!

const Infra = preload("res://scripts/isle/facilities/isle_infrastructure.gd")
const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleItemModelForgeScript = preload("res://scripts/isle/world/isle_item_model_forge.gd")
const IsleWorldPropsScript = preload("res://scripts/isle/world/isle_world_props.gd")
const IsleTreesScript = preload("res://scripts/isle/activities/isle_trees.gd")
const ValleyToyboxSfxScript = preload("res://scripts/valley_toybox_sfx.gd")

signal commit_place_requested(slot_idx: int, cell: Vector2i, rot_deg: int)
signal commit_move_requested(pid: String, cell: Vector2i, rot_deg: int)
signal stow_existing_requested(pid: String)
signal lighting_preview_requested(preset_idx: int)
signal terrain_requested()
signal mode_closed()

var _terrain_btn := Rect2()

const SHELF_TABS: Array[Dictionary] = [
	{"id": "all", "label": "全部", "icon": "folder"},
	{"id": "furniture", "label": "家具", "icon": "sofa"},
	{"id": "decor", "label": "摆件", "icon": "lamp"},
	{"id": "fence", "label": "营造", "icon": "hammer"},
	{"id": "plants", "label": "植物·生态", "icon": "leaf"},
]
const COMPASS_8_ZH: Array[String] = ["朝南", "朝东南", "朝东", "朝东北", "朝北", "朝西北", "朝西", "朝西南"]
const RMB_DRAG_THRESHOLD_PX: float = 6.0
const MAX_UNDO: int = 64

var game: Node = null
var catalog: ValleyCatalog = null
var db: IsleContentDBScript = null
var tile_map: IsleTileMapScript = null
var outdoor_root: Node3D = null
var player_controller: Node = null
var player_actor: ValleyResidentActor = null
var autonomy: Variant = null
var pockets: Variant = null
var thumb_baker: Variant = null
var world_props: Variant = null

var is_open: bool = false
var _tier: int = M.TIER_DESKTOP
var _is_compact: bool = false
var _mode: String = "none" # "none" | "place" | "edit"
var _slot_idx: int = -1
var _edit_pid: String = ""
var _item_id: String = ""
var _variant: String = ""
var _infra_entry := {}
var _manual_axis := false
var _cand_cell: Vector2i = Vector2i.ZERO
var _cand_world_pos: Variant = null
var _rot_deg: int = 0
var _rot_pivot_xz: Vector2 = Vector2.ZERO
var _has_rot_pivot: bool = false
var _cand_ok: bool = false
var _cand_reason: String = ""
var _cand_label: String = ""
var _shake_t: float = 0.0
var _pending_conflict_revert: bool = false
var _last_outdoor_draw_sig: int = 0
var _cached_ui_root: Node = null
var _has_peek_slot: int = -1

# Bottom shelf & top-right light preview + undo state
var _shelf_cat: String = "all"
var _shelf_page: int = 0
var _shelf_entries: Array[Dictionary] = []
var _light_preview_idx: int = -1
var _undo_stack: Array[Dictionary] = []
const Layout = preload("res://scripts/isle/activities/isle_outdoor_layout.gd")
const History = preload("res://scripts/isle/activities/isle_outdoor_history.gd")
var kernel: Variant
var home: Variant
var _redo_stack: Array[Dictionary] = []
var _redo_btn_r := Rect2()
var _lock_btn_r := Rect2()
var _stroke: Array[Vector2i] = []

# Direct 3D hover / press-hold-drag state for placed outdoor furniture
var _hover_pid: String = ""
var _hidden_edit_pid: String = ""
var _drag_pending: bool = false
var _drag_active: bool = false
var _drag_pid: String = ""
var _drag_press_sec: float = 0.0
var _drag_press_pos: Vector2 = Vector2.ZERO
var _drag_orig_cell: Vector2i = Vector2i.ZERO
var _drag_orig_rot: int = 0
var _ghost_dragging: bool = false

# Camera pan / oblique peek mouse state while decorating
var _rmb_pressed: bool = false
var _rmb_down_pos: Vector2 = Vector2.ZERO
var _rmb_is_dragging: bool = false

var _ghost_node: Node3D = null
var _ghost_sig: String = ""
var _ghost_mats: Array[ShaderMaterial] = []
var _ghost_std_mats: Array[StandardMaterial3D] = []
var _ghost_sprites: Array[Sprite3D] = []
var _ghost_local_aabb: AABB = AABB()
var _has_ghost_aabb: bool = false

# Layout hitboxes
var _tr_rect: Rect2 = Rect2()
var _light_rect := Rect2()
var _undo_btn_r: Rect2 = Rect2()
var _top_close_r: Rect2 = Rect2()

var _shelf_rect: Rect2 = Rect2()
var _shelf_tab_rects: Array[Rect2] = []
var _shelf_card_rects: Array[Dictionary] = []
var _shelf_pag_rects: Dictionary = {}

var _capsule_rect: Rect2 = Rect2()
var _cap_place_r: Rect2 = Rect2()
var _cap_rot_r: Rect2 = Rect2()
var _cap_stow_r: Rect2 = Rect2()
var _kstate: M.KeycapState = M.KeycapState.new()


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_PASS
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_process(false)
	if not resized.is_connected(_on_resized):
		resized.connect(_on_resized)


func _exit_tree() -> void:
	_end_camera_mouse_ops()
	_clear_selection(true)
	_undo_stack.clear()
	_redo_stack.clear()
	_cached_ui_root = null


func _on_resized() -> void:
	if is_open:
		_compute_layout()
		queue_redraw()


func setup(
	p_game: Node,
	p_catalog: ValleyCatalog,
	p_db: IsleContentDBScript,
	p_tile_map: IsleTileMapScript,
	p_outdoor_root: Node3D,
	p_ctrl: Node,
	p_actor: ValleyResidentActor,
	p_autonomy: Variant = null,
	p_pockets: Variant = null,
	p_thumb_baker: Variant = null,
	p_world_props: Variant = null
) -> void:
	game = p_game
	catalog = p_catalog
	db = p_db
	tile_map = p_tile_map
	outdoor_root = p_outdoor_root
	player_controller = p_ctrl
	player_actor = p_actor
	autonomy = p_autonomy
	pockets = p_pockets
	thumb_baker = p_thumb_baker
	world_props = p_world_props
	_has_peek_slot = -1


func _is_guest_co_decor() -> bool:
	return kernel != null and kernel.has_method("is_visiting_home") and bool(kernel.call("is_visiting_home")) and kernel.home_visit != null and String(kernel.home_visit.tier) == "full" and bool(kernel.home_visit.ready)


func _peek_pocket_slot(idx: int) -> Dictionary:
	if _is_guest_co_decor():
		if pockets == null or idx < 0 or idx >= pockets.slots.size():
			return {}
		if _has_peek_slot == -1:
			_has_peek_slot = 1 if pockets.has_method("peek_slot") else 0
		if _has_peek_slot == 1:
			return pockets.call("peek_slot", idx) as Dictionary
		return pockets.get_slot(idx)
	if pockets != null and idx >= pockets.slots.size():
		return Layout.source(pockets, home, idx)
	if pockets == null or idx < 0:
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
	_undo_stack.append(rec)
	if _undo_stack.size() > MAX_UNDO:
		_undo_stack.remove_at(0)


func open_workbench() -> void:
	if tile_map == null:
		return
	_clear_selection(true)
	is_open = true
	visible = true
	set_process(true)
	_shelf_page = 0
	_undo_stack.clear()
	_redo_stack.clear()
	_hover_pid = ""
	_kstate.reset(self)
	_rebuild_shelf_entries()
	_compute_layout()
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func _reset_yard_draft_preview() -> void:
	var bar := get_node_or_null("YardDraftBar")
	if bar != null and bar.has_method("reset"):
		bar.call("reset")


func begin_place_from_pocket(slot_idx: int, item_id: String, variant: String = "") -> void:
	if item_id.is_empty() or tile_map == null:
		return
	if _is_guest_co_decor() and not kernel.home_visit.ops.can_guest_place_pocket_slot(slot_idx):
		return
	var was_open := is_open
	_reset_yard_draft_preview()
	_clear_selection(true)
	is_open = true
	visible = true
	set_process(true)
	if not was_open:
		_undo_stack.clear()
		_redo_stack.clear()
	_mode = "place"
	_slot_idx = slot_idx
	_edit_pid = ""
	_item_id = item_id
	_variant = variant
	_rot_deg = 0
	_shake_t = 0.0
	_pending_conflict_revert = false
	_cand_cell = _pick_initial_cell_near_player()
	_sync_rot_pivot()
	_kstate.reset(self)
	_rebuild_shelf_entries()
	_revalidate()
	_sync_ghost_transform()
	_compute_layout()
	ValleyPocketUiTheme.play_sfx("open" if not was_open else "press", self)
	queue_redraw()


func begin_edit_existing(pid: String) -> void:
	if pid.is_empty() or tile_map == null or not tile_map.placements.has(pid):
		return
	if _is_guest_co_decor() and not kernel.home_visit.ops.can_guest_edit_outdoor_placement(pid):
		return
	if not _is_guest_co_decor() and kernel != null and kernel.has_method("is_home_multiplayer") and bool(kernel.call("is_home_multiplayer")) and kernel.home_visit != null and kernel.home_visit.ops.is_outdoor_group_in_use_for_host(tile_map, pid):
		ValleyPocketUiTheme.play_sfx("deny", self)
		return
	var entry := tile_map.placements[pid] as Dictionary
	var kind := String(entry.get("kind", ""))
	if not (kind in ["furniture", "fence"] or kind in Infra.KINDS):
		return
	var was_open := is_open
	_reset_yard_draft_preview()
	_clear_selection(true)
	is_open = true
	visible = true
	set_process(true)
	if not was_open:
		_undo_stack.clear()
		_redo_stack.clear()
	_mode = "edit"
	_slot_idx = -1
	_edit_pid = pid
	_item_id = String(entry.get("item_id", ""))
	_variant = String(entry.get("variant", ""))
	_cand_cell = Vector2i(int(entry.get("cx", 0)), int(entry.get("cz", 0)))
	_rot_deg = posmod(int(entry.get("rot", 0)), 360)
	if _is_guest_co_decor():
		_rot_deg = posmod(roundi(float(_rot_deg) / 90.0) * 90, 360)
	_shake_t = 0.0
	_pending_conflict_revert = false
	_sync_rot_pivot()
	_set_hidden_edit_node(pid)
	_kstate.reset(self)
	_rebuild_shelf_entries()
	_revalidate()
	_sync_ghost_transform()
	_compute_layout()
	if game != null:
		ValleyToyboxSfxScript.play("furniture_pop", game)
	ValleyPocketUiTheme.play_sfx("open" if not was_open else "press", self)
	queue_redraw()


func close_mode() -> void:
	_stroke.clear()
	if not is_open:
		return
	_end_camera_mouse_ops()
	_clear_selection(true)
	_undo_stack.clear()
	_redo_stack.clear()
	if _light_preview_idx >= 0:
		_light_preview_idx = -1
		lighting_preview_requested.emit(-1)
	is_open = false
	visible = false
	set_process(false)
	_hover_pid = ""
	_shelf_card_rects.clear()
	_shelf_pag_rects.clear()
	_kstate.reset(self)
	mode_closed.emit()


func refresh() -> void:
	if not is_open:
		return
	_rebuild_shelf_entries()
	if _mode == "edit":
		if _edit_pid.is_empty() or tile_map == null or not tile_map.placements.has(_edit_pid):
			_clear_selection(true)
		else:
			_set_hidden_edit_node(_edit_pid)
	elif _mode == "place":
		if pockets != null:
			var cur_sd := _peek_pocket_slot(_slot_idx)
			if cur_sd.is_empty() or String(cur_sd.get("id", "")) != _item_id or String(cur_sd.get("variant", "")) != _variant:
				var rebound := _find_pocket_slot(_item_id, _variant)
				if rebound >= 0:
					_slot_idx = rebound
				else:
					_clear_selection(true)
	if _mode != "none":
		_revalidate()
		_sync_ghost_transform()
	_compute_layout()
	queue_redraw()


func notify_operation_committed(kind: String, res: Dictionary) -> void:
	notify_outdoor_op_result(kind, res)


func notify_outdoor_op_result(_kind: String, res: Dictionary) -> void:
	if not res.get("ok", false):
		_shake_t = 0.24
	_clear_selection(true)
	refresh()


func _record(before: Dictionary) -> void:
	var rec := History.delta(before, History.capture(tile_map, pockets, home))
	if not rec.map.is_empty():
		_redo_stack.clear()
		_push_undo(rec)


func _clear_selection(restore_hidden: bool = true) -> void:
	if restore_hidden:
		_set_hidden_edit_node("")
	_reset_drag_state(false)
	_pending_conflict_revert = false
	_mode = "none"
	_slot_idx = -1
	_edit_pid = ""
	_item_id = ""
	_infra_entry.clear()
	_manual_axis = false
	_variant = ""
	_cand_world_pos = null
	_has_rot_pivot = false
	_cand_ok = false
	_cand_reason = ""
	_cand_label = ""
	_clear_ghost()


func _set_hidden_edit_node(pid: String) -> void:
	if world_props != null and world_props.has_method("set_hidden_edit_prop"):
		_hidden_edit_pid = pid
		world_props.call("set_hidden_edit_prop", pid)
		return
	if not _hidden_edit_pid.is_empty() and world_props != null:
		var pnodes_prev: Variant = world_props.get("_prop_nodes")
		if pnodes_prev is Dictionary and (pnodes_prev as Dictionary).has(_hidden_edit_pid):
			var pn_prev := (pnodes_prev as Dictionary)[_hidden_edit_pid] as Node3D
			if pn_prev != null and is_instance_valid(pn_prev):
				pn_prev.visible = true
	_hidden_edit_pid = pid
	if not _hidden_edit_pid.is_empty() and world_props != null:
		var pnodes_cur: Variant = world_props.get("_prop_nodes")
		if pnodes_cur is Dictionary and (pnodes_cur as Dictionary).has(_hidden_edit_pid):
			var pn_cur := (pnodes_cur as Dictionary)[_hidden_edit_pid] as Node3D
			if pn_cur != null and is_instance_valid(pn_cur):
				pn_cur.visible = false


func _reset_drag_state(restore_visibility: bool = true) -> void:
	if restore_visibility:
		_set_hidden_edit_node("")
	_drag_pending = false
	_drag_active = false
	_ghost_dragging = false
	_drag_pid = ""
	_drag_press_sec = 0.0


func _activate_furniture_drag() -> void:
	if _drag_pid.is_empty() or tile_map == null or not tile_map.placements.has(_drag_pid):
		_reset_drag_state(true)
		return
	var dpid := _drag_pid
	var orig_c := _drag_orig_cell
	var orig_r := _drag_orig_rot
	begin_edit_existing(dpid)
	_drag_pending = true
	_drag_active = true
	_drag_pid = dpid
	_drag_orig_cell = orig_c
	_drag_orig_rot = orig_r
	queue_redraw()


func _end_camera_mouse_ops() -> void:
	var crig: Variant = player_controller.get("camera_rig") if player_controller != null else null
	if crig != null:
		if bool(crig.get("is_mouse_panning")):
			crig.call("end_mouse_pan")
		if bool(crig.get("is_mouse_peeking")):
			crig.call("end_mouse_peek", false)
	_rmb_pressed = false
	_rmb_is_dragging = false


func _process(delta: float) -> void:
	if not is_open:
		set_process(false)
		return
	if _drag_pending and not _drag_active and not _drag_pid.is_empty():
		_drag_press_sec += delta
		if _drag_press_sec >= 0.14:
			_activate_furniture_drag()
	# WASD always pans. Only the arrow keys switch to nudging the selected item.
	var text_focused := _has_text_input_focus()
	var pc_already_panning := player_controller != null and (not bool(player_controller.get("input_blocked")) or bool(player_controller.get("camera_framing_only")))
	if player_controller != null and not text_focused and not pc_already_panning:
		var crig: Variant = player_controller.get("camera_rig")
		if crig != null:
			var pan_with_arrows := _mode == "none"
			var cam_pan := Vector2.ZERO
			if Input.is_key_pressed(KEY_A) or (pan_with_arrows and Input.is_key_pressed(KEY_LEFT)): cam_pan.x -= 1.0
			if Input.is_key_pressed(KEY_D) or (pan_with_arrows and Input.is_key_pressed(KEY_RIGHT)): cam_pan.x += 1.0
			if Input.is_key_pressed(KEY_W) or (pan_with_arrows and Input.is_key_pressed(KEY_UP)): cam_pan.y -= 1.0
			if Input.is_key_pressed(KEY_S) or (pan_with_arrows and Input.is_key_pressed(KEY_DOWN)): cam_pan.y += 1.0
			if cam_pan.length_squared() > 0.001:
				crig.call("pan_by_input", cam_pan, Input.is_key_pressed(KEY_SHIFT), delta)
	if _shake_t > 0.0:
		_shake_t = maxf(0.0, _shake_t - delta)
		if _shake_t <= 0.0 and _pending_conflict_revert:
			_pending_conflict_revert = false
			_clear_selection(true)
		queue_redraw()
	elif _mode != "none" or not _hover_pid.is_empty():
		var cam_h := 0
		if game != null and game.get("pixel_cam") != null:
			var pcam := game.get("pixel_cam") as Camera3D
			cam_h = hash(pcam.global_transform) ^ int(roundf(pcam.size * 100.0))
		var osig := (cam_h * 31) ^ (_cand_cell.x * 733) ^ (_cand_cell.y * 1499) ^ (_rot_deg * 19) ^ _hover_pid.hash() ^ _mode.hash() ^ (1 if _cand_ok else 0)
		if osig != _last_outdoor_draw_sig:
			_last_outdoor_draw_sig = osig
			queue_redraw()


func _classify_shelf_item(iid: String) -> String:
	if db == null or not db.has_item(iid):
		return ""
	var cat := db.get_item_category(iid)
	if cat in ["seed", "flower", "fruit"] or iid == "potted_tree" or iid.begins_with("start_") or db.item_has_tag(iid, "plant") or db.item_has_tag(iid, "habitat"):
		return "plants"
	if db.get_item(iid).get("place") == "surface":
		return "decor"
	if cat == "fence" or db.item_has_tag(iid, "landscape") or db.get_item(iid).has("infra_kind"):
		return "fence"
	if cat != "furniture":
		return ""
	var idef := db.get_item(iid)
	var pl := String(idef.get("place", "floor")).strip_edges().to_lower()
	if pl in ["surface", "wall"]:
		return "decor"
	return "furniture"


func _rebuild_shelf_entries() -> void:
	_shelf_entries.clear()
	if pockets == null or db == null:
		return
	var guest_co := _is_guest_co_decor()
	var grouped: Dictionary = {}
	var order: Array[String] = []
	var total_slots: int = pockets.slots.size() if guest_co else (pockets.slots.size() + (home.storage_items.size() if home != null else 0))
	for pi in range(total_slots):
		var sd: Dictionary = _peek_pocket_slot(pi)
		if IslePockets.is_slot_dict_locked(sd):
			continue
		if sd.is_empty():
			continue
		if guest_co and not kernel.home_visit.ops.can_guest_place_pocket_slot(pi):
			continue
		var iid := String(sd.get("id", ""))
		var cls := _classify_shelf_item(iid)
		if cls.is_empty():
			continue
		if _shelf_cat != "all" and cls != _shelf_cat:
			continue
		var var_s := String(sd.get("variant", ""))
		var key := "%s|%s" % [iid, var_s]
		if grouped.has(key):
			(grouped[key] as Dictionary)["count"] = int((grouped[key] as Dictionary)["count"]) + maxi(1, int(sd.get("qty", 1)))
		else:
			grouped[key] = {"id": iid, "variant": var_s, "count": maxi(1, int(sd.get("qty", 1))), "slot_idx": pi}
			order.append(key)
	for k in order:
		_shelf_entries.append(grouped[k] as Dictionary)


func _find_pocket_slot(iid: String, var_s: String) -> int:
	if pockets == null or iid.is_empty():
		return -1
	var guest_co := _is_guest_co_decor()
	var total_slots: int = pockets.slots.size() if guest_co else (pockets.slots.size() + (home.storage_items.size() if home != null else 0))
	for pi in range(total_slots):
		var sd: Dictionary = _peek_pocket_slot(pi)
		if IslePockets.is_slot_dict_locked(sd):
			continue
		if guest_co and not kernel.home_visit.ops.can_guest_place_pocket_slot(pi):
			continue
		if not sd.is_empty() and String(sd.get("id", "")) == iid and String(sd.get("variant", "")) == var_s:
			return pi
	return -1


func _player_cell() -> Vector2i:
	if player_actor == null:
		return Vector2i(-999, -999)
	var p := player_actor.current_anchor_pos
	return IsleTileMapScript.world_to_cell(p.x, p.z)


func _pick_initial_cell_near_player() -> Vector2i:
	var pc := _player_cell()
	if pc.x < -500:
		return Vector2i(56, 48)
	var fdir := Vector2i(0, 1)
	if player_controller != null and player_controller.get("motor") != null:
		var fxz := player_controller.get("motor").get("facing_xz") as Vector2
		if fxz.length_squared() > 0.01:
			if absf(fxz.x) >= absf(fxz.y):
				fdir = Vector2i(1 if fxz.x >= 0.0 else -1, 0)
			else:
				fdir = Vector2i(0, 1 if fxz.y >= 0.0 else -1)
	# Hoist O(N_npcs) lookup ONCE outside the 81-cell spiral loop (10,000x faster than 81x full scene-tree DFS!)
	var npc_cells := _get_occupied_npc_cells()
	var preferred := pc + fdir
	if _validate_cell(preferred, _rot_deg, npc_cells).get("ok", false):
		return preferred
	var fp := _get_tile_footprint(_rot_deg)
	for rad in range(1, 5):
		for dz in range(-rad, rad + 1):
			for dx in range(-rad, rad + 1):
				if absi(dx) != rad and absi(dz) != rad:
					continue
				var c := pc + Vector2i(dx, dz)
				if not Rect2i(c.x, c.y, fp.x, fp.y).has_point(pc) and bool(_validate_cell(c, _rot_deg, npc_cells).get("ok", false)):
					return c
	return preferred


func _get_tile_footprint(rot_deg: int) -> Vector2i:
	if not _infra_entry.is_empty():
		return Vector2i(_infra_entry.w, _infra_entry.h)
	return IsleTreesScript.compute_outdoor_tile_footprint(_item_id, db, rot_deg)


func _sync_rot_pivot() -> void:
	if _item_id.is_empty():
		_has_rot_pivot = false
		return
	var fp := _get_tile_footprint(_rot_deg)
	_rot_pivot_xz = Vector2(float(_cand_cell.x) + float(fp.x) * 0.5, float(_cand_cell.y) + float(fp.y) * 0.5)
	_has_rot_pivot = true


func _is_item_blocking() -> bool:
	if db != null and db.has_item(_item_id):
		var idef := db.get_item(_item_id)
		var tags_a: Array = idef.get("tags", []) as Array
		return not (String(idef.get("place", "floor")) == "rug" or tags_a.has("rug") or tags_a.has("mat"))
	return true


func _get_occupied_npc_cells() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if world_props != null:
		if world_props.has_method("get_occupied_npc_cells"):
			var raw: Variant = world_props.call("get_occupied_npc_cells")
			if raw is Array:
				for c in (raw as Array):
					if c is Vector2i:
						out.append(c as Vector2i)
			return out
		var npc_dict: Variant = world_props.get("_npc_actors")
		if npc_dict is Dictionary:
			for a_v in (npc_dict as Dictionary).values():
				if a_v is ValleyResidentActor and is_instance_valid(a_v):
					var actor := a_v as ValleyResidentActor
					if actor != player_actor and actor.visible:
						var np := actor.current_anchor_pos
						out.append(IsleTileMapScript.world_to_cell(np.x, np.z))
			return out
	return out


func _validate_cell(cell: Vector2i, rot_deg: int, npc_cells_override: Variant = null) -> Dictionary:
	if tile_map == null or _item_id.is_empty():
		return {"ok": false, "reason": "not_ready", "label": "不可摆放"}
	var guest_co := _is_guest_co_decor()
	var host_mp: bool = (not guest_co) and kernel != null and kernel.has_method("is_home_multiplayer") and bool(kernel.call("is_home_multiplayer")) and kernel.home_visit != null
	if tile_map.write_fence and not guest_co:
		return {"ok": false, "reason": "write_fenced", "label": "此地不可摆放"}
	if Layout.locked(tile_map.placements.get(_edit_pid, {})):
		return {"ok": false, "label": "请先解锁物件"}
	if host_mp and _mode == "edit" and kernel.home_visit.ops.is_outdoor_group_in_use_for_host(tile_map, _edit_pid):
		return {"ok": false, "reason": "occupied", "label": "访客正在使用中"}
	if guest_co:
		if _mode == "edit" and not kernel.home_visit.ops.can_guest_edit_outdoor_placement(_edit_pid):
			return {"ok": false, "reason": "protected", "label": "受保护物件不可移动"}
		if _mode == "place" and not kernel.home_visit.ops.can_guest_place_pocket_slot(_slot_idx):
			return {"ok": false, "reason": "protected_item", "label": "此物品不可摆放"}
		if not kernel.home_visit.ops._soft(_item_id):
			return {"ok": false, "reason": "invalid_item", "label": "做客暂不支持摆放此物品"}
		var pc_g := _player_cell()
		if pc_g.x > -500 and Vector2(pc_g.x, pc_g.y).distance_to(Vector2(cell.x, cell.y)) > 3.5:
			return {"ok": false, "reason": "too_far", "label": "需走近身边摆放"}
	if db.get_item(_item_id).has("infra_kind"):
		if guest_co:
			return {"ok": false, "reason": "invalid_item", "label": "做客不能修建基建"}
		var npcs: Array = npc_cells_override if npc_cells_override != null else _get_occupied_npc_cells()
		return Infra.preview(tile_map, db, _item_id, cell, rot_deg, _edit_pid, not _manual_axis, npcs + [_player_cell()])
	var snap_d := Layout.snap(tile_map, db, catalog, _item_id, cell, _edit_pid)
	if not snap_d.is_empty():
		if guest_co and kernel.home_visit.ops._outdoor_group_blocked(tile_map, String(snap_d.get("host_pid", ""))):
			return {"ok": false, "reason": "surface_locked", "label": "桌面已锁定或使用中"}
		if host_mp and kernel.home_visit.ops.is_outdoor_group_in_use_for_host(tile_map, String(snap_d.get("host_pid", ""))):
			return {"ok": false, "reason": "occupied", "label": "访客正在使用中"}
		return {"ok": true}
	var fp := _get_tile_footprint(rot_deg)
	if host_mp and kernel.home_visit.ops.is_outdoor_rect_in_use_for_host(tile_map, cell, fp, _edit_pid):
		return {"ok": false, "reason": "occupied", "label": "访客正在使用中"}
	var blocking := _is_item_blocking()
	var pc := _player_cell()
	var fp_rect := Rect2i(cell.x, cell.y, fp.x, fp.y)
	if blocking and pc.x > -500 and fp_rect.has_point(pc):
		return {"ok": false, "reason": "overlaps_player", "label": "不能压在角色位置"}
	if blocking:
		var editing_occ: bool = ((_mode == "edit" or _mode == "move") and not _edit_pid.is_empty() and autonomy != null and bool(autonomy.has_method("is_furniture_occupied")) and bool(autonomy.call("is_furniture_occupied", _edit_pid)))
		var orig_cell := Vector2i(-999, -999)
		if editing_occ and tile_map.placements.has(_edit_pid):
			var orig_entry := tile_map.placements[_edit_pid] as Dictionary
			orig_cell = Vector2i(int(orig_entry.get("cx", -999)), int(orig_entry.get("cz", -999)))
		var npc_cells: Array[Vector2i] = npc_cells_override as Array[Vector2i] if npc_cells_override is Array else _get_occupied_npc_cells()
		if guest_co and kernel.get("harbor_peers") != null:
			for peer_v in kernel.harbor_peers._peers.values():
				if peer_v is Dictionary and String((peer_v as Dictionary).get("zone", "")) == "outdoors":
					npc_cells.append(Vector2i(roundi(float((peer_v as Dictionary).get("cx", -999))), roundi(float((peer_v as Dictionary).get("cz", -999)))))
		for nc in npc_cells:
			if editing_occ and orig_cell.x > -500 and absi(nc.x - orig_cell.x) <= 2 and absi(nc.y - orig_cell.y) <= 2:
				continue
			if fp_rect.has_point(nc):
				return {"ok": false, "reason": "overlaps_npc", "label": "不能压在居民位置"}
	if not tile_map.in_bounds(cell.x, cell.y):
		return {"ok": false, "reason": "out_of_bounds", "label": "超出家园范围"}
	var base_lv := tile_map.get_height(cell.x, cell.y)
	var base_sy := tile_map.cell_surface_y(cell.x, cell.y)
	for dz in range(fp.y):
		for dx in range(fp.x):
			var tx := cell.x + dx
			var tz := cell.y + dz
			if not tile_map.in_bounds(tx, tz):
				return {"ok": false, "reason": "out_of_bounds", "label": "超出家园范围"}
			if tile_map.is_boundary_ridge(tx, tz) or tile_map.is_gatehouse_cell(tx, tz) or tile_map.is_plaza_landmark_cell(tx, tz):
				return {"ok": false, "reason": "boundary", "label": "此处不可摆放"}
			if tile_map.is_plaza_curb_clearance_cell(tx, tz):
				return {"ok": false, "reason": "plaza_curb", "label": "广场边缘不可摆放"}
			var is_vox_deck := tile_map.has_voxel_deck(tx, tz)
			var is_rooftop := tile_map.has_rooftop_surface(tx, tz)
			if not is_rooftop and tile_map.is_building_doorway_or_apron_cell(tx, tz, _edit_pid):
				return {"ok": false, "reason": "building_apron", "label": "不可挡住房屋门口/屋檐"}
			var g := tile_map.get_ground(tx, tz)
			if g == IsleTileMapScript.Ground.WATERFALL or (not is_vox_deck and not is_rooftop and (g == IsleTileMapScript.Ground.SEA or g == IsleTileMapScript.Ground.RIVER or g == IsleTileMapScript.Ground.POND)):
				return {"ok": false, "reason": "water", "label": "不能摆在水面"}
			if g == IsleTileMapScript.Ground.AIRPORT_DOCK:
				return {"ok": false, "reason": "dock", "label": "码头栈桥不可摆放"}
			if (not is_vox_deck and not is_rooftop and tile_map.get_height(tx, tz) != base_lv) or absf(tile_map.cell_surface_y(tx, tz) - base_sy) > 0.04:
				return {"ok": false, "reason": "uneven", "label": "地面高低不平"}
			if not tile_map.get_ramp_at(tx, tz).is_empty() or tile_map.is_bridge_cell(tx, tz) or tile_map.is_voxel_stair(tx, tz):
				return {"ok": false, "reason": "infra", "label": "挡住桥坡通道"}
			if is_rooftop:
				if blocking and tile_map.is_rooftop_hatch_cell(tx, tz):
					return {"ok": false, "reason": "rooftop_hatch", "label": "不可挡住天台出入舱口"}
				if tile_map.is_runtime_blocked_cell(tx, tz):
					return {"ok": false, "reason": "has_voxel_blocks", "label": "此处已有砌块"}
				var rocc := tile_map.get_rooftop_placement_at(tx, tz)
				if not rocc.is_empty():
					var ropid := String(rocc.get("id", ""))
					if _edit_pid.is_empty() or ropid != _edit_pid:
						return {"ok": false, "reason": "blocked", "label": "此处已有物件"}
			else:
				if not is_vox_deck and tile_map.has_low_voxel_block_in_cell(tx, tz):
					return {"ok": false, "reason": "has_voxel_blocks", "label": "此处已有砌块"}
				var occ := tile_map.get_any_placement_at(tx, tz)
				if not occ.is_empty():
					var opid := String(occ.get("id", ""))
					if _edit_pid.is_empty() or opid != _edit_pid:
						return {"ok": false, "reason": "blocked", "label": "此处已有物件"}
	return {"ok": true, "reason": "", "label": ""}


func _revalidate() -> void:
	var res := _validate_cell(_cand_cell, _rot_deg)
	var item := db.get_item(_item_id)
	if item.has("infra_kind"):
		if res.has("entry"):
			_infra_entry = res.entry
			_rot_deg = int(_infra_entry.rot)
		else:
			var bridge: bool = item.infra_kind == "bridge"
			var axis := posmod(_rot_deg / 90, 4)
			var dir := ("east" if axis % 2 == 0 else "south") if bridge else String(Infra.DIRS[axis])
			_infra_entry = Infra._entry("", _item_id, item.style, _cand_cell, dir, 3 if bridge else 0)
	_cand_ok = bool(res.get("ok", false))
	_cand_reason = String(res.get("reason", ""))
	_cand_label = String(res.get("label", ""))
	_sync_ghost_tint_state(_cand_ok)


func _footprint_world_center() -> Vector3:
	var snap := Layout.snap(tile_map, db, catalog, _item_id, _cand_cell, _edit_pid)
	if not snap.is_empty():
		return Layout.position(tile_map, tile_map.placements.get(snap.host_pid, {}) as Dictionary, snap)
	var fp := _get_tile_footprint(_rot_deg)
	if not _infra_entry.is_empty():
		var a := Vector2i(_infra_entry.cx, _infra_entry.cz)
		var bank := a
		if _infra_entry.kind == "bridge_furniture":
			bank -= Vector2i.RIGHT if _infra_entry.meta.dir == "east" else Vector2i.DOWN
		var center := tile_map.cell_center_world(a.x, a.y) + Vector3(fp.x - 1, 0, fp.y - 1)
		center.y = IsleTileMapScript.tier_y(tile_map.get_height(bank.x, bank.y))
		return center
	var wx := IsleTileMapScript.ORIGIN_X + (float(_cand_cell.x) + float(fp.x) * 0.5) * IsleTileMapScript.TILE_SIZE_M
	var wz := IsleTileMapScript.ORIGIN_Z + (float(_cand_cell.y) + float(fp.y) * 0.5) * IsleTileMapScript.TILE_SIZE_M
	var wy := tile_map.world_surface_y(wx, wz) if (tile_map != null and tile_map.in_bounds(_cand_cell.x, _cand_cell.y)) else 0.0
	return Vector3(wx, wy, wz)


func _sync_ghost_transform() -> void:
	if not is_open or _mode == "none" or _item_id.is_empty():
		_clear_ghost()
		return
	var host_parent: Node3D = outdoor_root
	if host_parent == null and game is Node3D:
		host_parent = game as Node3D
	if host_parent == null or not is_instance_valid(host_parent):
		return
	var sig := "%s|%s|%d" % [_item_id, _variant, int(_infra_entry.get("meta", {}).get("span", 0))]
	if _ghost_node == null or not is_instance_valid(_ghost_node) or _ghost_sig != sig:
		_clear_ghost()
		_ghost_node = world_props.build_infra_ghost(_infra_entry) if not _infra_entry.is_empty() else IsleItemModelForgeScript.build_item_model(_item_id, db, catalog, _variant)
		for p in Layout.children(tile_map, _edit_pid):
			var off: Array = p.meta.local_offset
			var child := IsleItemModelForgeScript.build_item_model(p.item_id, db, catalog, p.get("variant", ""), p.meta)
			var sc := 1.0 if db.item_has_tag(_item_id, "landscape") else IsleWorldPropsScript.WORLD_OUTDOOR_FURN_SCALE
			child.position = Vector3(off[0], off[1], off[2]) / sc
			child.rotation_degrees.y = float(p.rot) - float(tile_map.placements[_edit_pid].rot)
			child.scale *= IsleWorldPropsScript.WORLD_OUTDOOR_FURN_SCALE / sc
			_ghost_node.add_child(child)
		_ghost_node.name = "OutdoorDecorGhost"
		_apply_preview_alpha_088(_ghost_node)
		host_parent.add_child(_ghost_node)
		_ghost_sig = sig
		_cache_ghost_local_aabb()
	_sync_ghost_tint_state(_cand_ok)
	var wc := _footprint_world_center()
	_cand_world_pos = wc
	_ghost_node.position = Vector3(wc.x, wc.y + 0.02, wc.z)
	if not _infra_entry.is_empty():
		_ghost_node.rotation_degrees.y = -float(_rot_deg)
		return
	_ghost_node.rotation_degrees.y = float(_rot_deg)
	if not _ghost_node.has_meta("critter_2d_billboard") and not db.item_has_tag(_item_id, "landscape") and not db.item_has_tag(_item_id, "arch") and db.get_item_category(_item_id) != "fence":
		_ghost_node.scale = Vector3.ONE * IsleWorldPropsScript.WORLD_OUTDOOR_FURN_SCALE
	else:
		_ghost_node.scale = Vector3.ONE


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


func _make_ghost_material(src_mat: Material) -> Material:
	if src_mat == null:
		return null
	if src_mat is ShaderMaterial:
		var dup_sm := (src_mat as ShaderMaterial).duplicate() as ShaderMaterial
		if catalog != null and catalog.toon_shader != null and dup_sm.shader != null and dup_sm.shader != catalog.toon_shader:
			if "opaque" in String(dup_sm.shader.resource_path):
				dup_sm.shader = catalog.toon_shader
		dup_sm.set_shader_parameter("alpha_dither", 0.88)
		_ghost_mats.append(dup_sm)
		return dup_sm
	if src_mat is StandardMaterial3D:
		var dup_std := (src_mat as StandardMaterial3D).duplicate() as StandardMaterial3D
		dup_std.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		dup_std.albedo_color.a = minf(dup_std.albedo_color.a, 0.84)
		_ghost_std_mats.append(dup_std)
		return dup_std
	return src_mat


func _apply_preview_alpha_088(node: Node) -> void:
	if node is Sprite3D:
		var sp := node as Sprite3D
		sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_ghost_sprites.append(sp)
	elif node is MeshInstance3D:
		var mi := node as MeshInstance3D
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if mi.material_override != null:
			var gm_ov := _make_ghost_material(mi.material_override)
			if gm_ov != null:
				mi.material_override = gm_ov
		elif mi.mesh != null:
			for si in range(mi.mesh.get_surface_count()):
				var sm := mi.get_surface_override_material(si)
				if sm == null:
					sm = mi.mesh.surface_get_material(si)
				if sm != null:
					var gm_s := _make_ghost_material(sm)
					if gm_s != null:
						mi.set_surface_override_material(si, gm_s)
	for c in node.get_children():
		_apply_preview_alpha_088(c)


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


func _rotate_candidate(delta_deg: int) -> void:
	if _item_id == "furn_south_wood_gazebo":
		return
	if _mode == "none" or _item_id.is_empty():
		return
	if not _infra_entry.is_empty():
		_manual_axis = true
		_rot_deg = posmod(_rot_deg + (90 if delta_deg > 0 else -90), 360)
		_revalidate()
		_sync_ghost_transform()
		ValleyPocketUiTheme.play_sfx("tab", self)
		queue_redraw()
		return
	if not _has_rot_pivot:
		_sync_rot_pivot()
	if _is_guest_co_decor():
		var step_deg := 90 if delta_deg >= 0 else -90
		_rot_deg = posmod(roundi(float(_rot_deg + step_deg) / 90.0) * 90, 360)
	else:
		_rot_deg = posmod(_rot_deg + delta_deg, 360)
	var new_fp := _get_tile_footprint(_rot_deg)
	var nx := int(roundf(_rot_pivot_xz.x - float(new_fp.x) * 0.5))
	var nz := int(roundf(_rot_pivot_xz.y - float(new_fp.y) * 0.5))
	_cand_cell = Vector2i(clampi(nx, 0, IsleTileMapScript.WIDTH - new_fp.x), clampi(nz, 0, IsleTileMapScript.HEIGHT - new_fp.y))
	_revalidate()
	_sync_ghost_transform()
	ValleyPocketUiTheme.play_sfx("tab", self)
	queue_redraw()


func _try_commit() -> void:
	if _mode == "none":
		return
	_revalidate()
	if not _cand_ok:
		_shake_t = 0.24
		ValleyPocketUiTheme.play_sfx("deny", self)
		queue_redraw()
		return
	var cur_mode := _mode
	var s_idx := _slot_idx
	var pid := _edit_pid
	var cell := _cand_cell if _infra_entry.is_empty() else Vector2i(_infra_entry.cx, _infra_entry.cz)
	var rdeg := _rot_deg
	var guest_co := _is_guest_co_decor()
	var before := {} if guest_co else History.capture(tile_map, pockets, home)
	_clear_selection(cur_mode != "edit" or guest_co)
	if cur_mode == "place":
		commit_place_requested.emit(s_idx, cell, rdeg)
	else:
		commit_move_requested.emit(pid, cell, rdeg)
	if not guest_co:
		_record(before)
	_set_hidden_edit_node("")
	refresh()


func _try_stow_or_cancel() -> void:
	var guest_co := _is_guest_co_decor()
	if _mode == "edit":
		var pid := _edit_pid
		var before := {} if guest_co else History.capture(tile_map, pockets, home)
		_clear_selection(true)
		stow_existing_requested.emit(pid)
		if not guest_co:
			_record(before)
	else:
		_clear_selection(true)
	refresh()


func _trigger_undo(redo := false) -> void:
	var src := _redo_stack if redo else _undo_stack
	var dst := _undo_stack if redo else _redo_stack
	if src.is_empty() or kernel == null or kernel.is_away_from_main_island():
		return
	_clear_selection(true)
	var cells := _get_occupied_npc_cells()
	cells.append(_player_cell())
	var result: Dictionary = kernel.session.commit_op("player", "outdoor_decor_history", func() -> Dictionary:
		return History.replay(src.back(), redo, tile_map, pockets, home, cells, autonomy)
	, "", {}, true)
	if result.ok:
		dst.append(src.pop_back())
		kernel.tile_nav.patch_acres(result.touched_acres)
		if result.has("dirty_acres"):
			kernel._sync_infra(result)
			if kernel.sea_field != null:
				kernel.sea_field.rebuild(tile_map, kernel.tile_nav)
		var sync_acres: Array[Vector2i] = []
		var ta_v: Variant = result.get("touched_acres", [])
		if ta_v is Array:
			for ac_v in (ta_v as Array):
				if ac_v is Vector2i and not sync_acres.has(ac_v as Vector2i):
					sync_acres.append(ac_v as Vector2i)
		var focus_cell: Vector2i = cells.back()
		if kernel.camera_rig != null and is_instance_valid(kernel.camera_rig):
			var cam_p: Vector3 = kernel.camera_rig.locked_target_pos
			focus_cell = IsleTileMapScript.world_to_cell(cam_p.x, cam_p.z)
		var focus_ac := IsleTileMapScript.cell_to_acre(focus_cell.x, focus_cell.y)
		if not sync_acres.has(focus_ac):
			sync_acres.append(focus_ac)
		var player_ac := IsleTileMapScript.cell_to_acre(cells.back().x, cells.back().y)
		if not sync_acres.has(player_ac):
			sync_acres.append(player_ac)
		for ac in sync_acres:
			world_props.sync_active_props(ac, 1, true)
	else:
		kernel.ui_root.show_toast(result.get("label", "无法还原"))
	refresh()


func _toggle_lock() -> void:
	if _is_guest_co_decor():
		return
	var pid := _edit_pid if _mode == "edit" else _hover_pid
	if kernel == null or not tile_map.placements.has(pid):
		return
	var before := History.capture(tile_map, pockets, home)
	kernel.change_outdoor_setting(pid, "locked")
	_record(before)
	_clear_selection(true)
	refresh()


func _paint_to(cell: Vector2i) -> void:
	if _is_guest_co_decor():
		return
	var start: Vector2i = cell if _stroke.is_empty() else _stroke.back()
	var count := maxi(absi(cell.x - start.x), absi(cell.y - start.y))
	for i in range(count + 1):
		var c := Vector2i(Vector2(start).lerp(Vector2(cell), float(i) / maxi(1, count)).round())
		if not _stroke.has(c):
			_stroke.append(c)


func _finish_stroke() -> void:
	if _is_guest_co_decor():
		_stroke.clear()
		return
	var before := History.capture(tile_map, pockets, home)
	var iid := _item_id
	var variant := _variant
	var angle := _rot_deg
	var npc_cells := _get_occupied_npc_cells()
	for c in _stroke:
		var index := _find_pocket_slot(iid, variant)
		if index < 0:
			break
		var vchk := _validate_cell(c, angle, npc_cells)
		if bool(vchk.get("ok", false)):
			commit_place_requested.emit(index, c, angle)
	_stroke.clear()
	_record(before)
	refresh()


func _pick_outdoor_furniture_at_world(wx: float, wz: float) -> String:
	if tile_map == null:
		return ""
	var c := IsleTileMapScript.world_to_cell(wx, wz)
	var occ := tile_map.get_any_placement_at(c.x, c.y)
	if not occ.is_empty():
		var pid := String(occ.get("id", ""))
		if _is_guest_co_decor():
			return pid if kernel.home_visit.ops.can_guest_edit_outdoor_placement(pid) else ""
		var k := String(occ.get("kind", ""))
		if k in ["furniture", "fence", "flower"] or k in Infra.KINDS:
			return pid
	var vhost_id := IsleTileMapScript.voxel_surface_host_id(c.x, c.y)
	if tile_map.surface_children.has(vhost_id):
		var best_vpid := ""
		var best_vd2 := INF
		for vsub_v in (tile_map.surface_children[vhost_id] as Array):
			var vsub_id := String(vsub_v)
			if not tile_map.placements.has(vsub_id):
				continue
			if _is_guest_co_decor() and not kernel.home_visit.ops.can_guest_edit_outdoor_placement(vsub_id):
				continue
			var vp: Dictionary = tile_map.placements[vsub_id] as Dictionary
			var vpos_w := Layout.position(tile_map, {}, vp.get("meta", {}) as Dictionary)
			var vd2 := Vector2(vpos_w.x - wx, vpos_w.z - wz).length_squared()
			if vd2 < best_vd2:
				best_vd2 = vd2
				best_vpid = vsub_id
		if not best_vpid.is_empty():
			return best_vpid
	return ""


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


func _ui_pixel_scale() -> float:
	var ur := _resolve_ui_root()
	if ur != null and ur.get("ui_pixel_scale") != null:
		return maxf(1.0, float(ur.get("ui_pixel_scale")))
	return 1.0


func _is_world_in_front_of_camera(wp: Vector3) -> bool:
	if game == null:
		return true
	var pcam: Camera3D = game.get("pixel_cam") as Camera3D
	if pcam == null or not is_instance_valid(pcam):
		return true
	return not pcam.is_position_behind(wp)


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


func _calc_pag_rects(r: Rect2, total_pages: int, compact: bool) -> Dictionary:
	if total_pages <= 1:
		return {"prev_rect": Rect2(), "next_rect": Rect2()}
	var h := roundf(r.size.y)
	var btn_w := 22.0 if compact else 28.0
	var mid_w := 48.0 if compact else 58.0
	var total_w := btn_w * 2.0 + mid_w + 8.0
	var x0 := roundf(r.position.x + (r.size.x - total_w) * 0.5)
	var y0 := roundf(r.position.y)
	return {
		"prev_rect": Rect2(x0, y0, btn_w, h),
		"next_rect": Rect2(x0 + btn_w + 4.0 + mid_w + 4.0, y0, btn_w, h),
	}


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_tier = M.ui_tier(vs)
	_is_compact = (_tier == M.TIER_TINY)
	var is_large := (_tier == M.TIER_DESKTOP and vs.x >= 860.0 and vs.y >= 520.0)
	var m := 8.0 if not is_large else 16.0

	# 1. Top-Right Lighting Preview | [undo] [check 完成]
	var k_h := 22.0 if not is_large else 28.0
	var top_h := k_h + (8.0 if not is_large else 12.0)
	var ky := m + (4.0 if not is_large else 6.0)
	var light_w := 80.0 if not is_large else 92.0
	var undo_w := 24.0 if not is_large else 32.0
	var done_w := 62.0 if not is_large else 68.0
	var tr_w := 12.0 + light_w + 10.0 + undo_w * 2 + 12.0 + done_w * 2 + 84.0
	_tr_rect = Rect2(roundf(vs.x - m - tr_w), roundf(m), tr_w, top_h)
	_light_rect = Rect2(_tr_rect.position.x + 6.0, ky, light_w, k_h)
	var lx := _light_rect.end.x + 10.0
	_undo_btn_r = Rect2(lx, ky, undo_w, k_h)
	_redo_btn_r = Rect2(_undo_btn_r.end.x + 3, ky, undo_w, k_h)
	_lock_btn_r = Rect2(_redo_btn_r.end.x + 3, ky, done_w, k_h)
	_terrain_btn = Rect2(_lock_btn_r.end.x + 5.0, ky, 78, k_h)
	_top_close_r = Rect2(_terrain_btn.end.x + 7.0, ky, done_w, k_h)

	# 2. Bottom Centered Owned Pocket Furniture Shelf (labeled tabs unlocked on 640 & 660!)
	var cell_sz := 42.0 if _is_compact else (46.0 if not is_large else 56.0)
	var gap := 5.0 if not is_large else 8.0
	var per_page := 8 if _is_compact else 10
	var shelf_h := 84.0 if _is_compact else (90.0 if not is_large else 112.0)
	var max_sw := vs.x - m * 2.0
	var shelf_w := minf(max_sw, maxf(308.0 if _is_compact else (520.0 if not is_large else 460.0), float(per_page) * cell_sz + float(per_page - 1) * gap + 28.0))
	_shelf_rect = Rect2(roundf((vs.x - shelf_w) * 0.5), roundf(vs.y - shelf_h - m), shelf_w, shelf_h)

	_shelf_tab_rects.clear()
	var stx := _shelf_rect.position.x + 8.0
	var sty := _shelf_rect.position.y + 6.0
	var stw := 30.0 if _is_compact else (62.0 if not is_large else 70.0)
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

	var pag_r := Rect2(_shelf_rect.end.x - (104.0 if not is_large else 128.0), _shelf_rect.position.y + 6.0, 96.0 if not is_large else 120.0, 20.0 if not is_large else 24.0)
	_shelf_pag_rects = _calc_pag_rects(pag_r, total_pages, not is_large)

	# 3. Steady Docked 3-Pill Action Tray: [放这] / [旋转] / [收回|取消]
	# Anchored cleanly above the bottom shelf so buttons NEVER flee when moving the mouse!
	_capsule_rect = Rect2()
	if _mode != "none" and not _item_id.is_empty():
		var tray_pad := 5.0 if _is_compact else 7.0
		var btn_gap := 5.0 if _is_compact else 6.0
		var bh := 24.0 if _is_compact else 30.0
		var w_place := 62.0 if _is_compact else 74.0
		var w_rot := bh
		var w_stow := (62.0 if _is_compact else 74.0) if _mode == "edit" else bh
		var cap_w := tray_pad * 2.0 + w_place + btn_gap + w_rot + btn_gap + w_stow
		var cap_h := bh + tray_pad * 2.0
		var cap_x := clampf(roundf((vs.x - cap_w) * 0.5), m, vs.x - m - cap_w)
		var cap_y := clampf(roundf(_shelf_rect.position.y - cap_h - (6.0 if _is_compact else 8.0)), _tr_rect.end.y + 8.0, _shelf_rect.position.y - cap_h - 4.0)
		_capsule_rect = Rect2(cap_x, cap_y, cap_w, cap_h)
		var by := cap_y + tray_pad
		_cap_place_r = Rect2(cap_x + tray_pad, by, w_place, bh)
		_cap_rot_r = Rect2(_cap_place_r.end.x + btn_gap, by, w_rot, bh)
		_cap_stow_r = Rect2(_cap_rot_r.end.x + btn_gap, by, w_stow, bh)


func _hits_chrome(mp: Vector2) -> bool:
	return _tr_rect.has_point(mp) or _shelf_rect.has_point(mp) or (_capsule_rect.has_area() and _capsule_rect.has_point(mp))


func _update_hover_from_screen(mp: Vector2) -> void:
	if player_controller == null or not player_controller.has_method("raycast_terrain_from_screen"):
		return
	var hit: Dictionary = player_controller.call("raycast_terrain_from_screen", _ui_to_screen(mp)) as Dictionary
	if not bool(hit.get("ok", false)):
		return
	var hp := hit["pos"] as Vector3
	if _mode == "none":
		var hpid := _pick_outdoor_furniture_at_world(hp.x, hp.z)
		if hpid != _hover_pid:
			_hover_pid = hpid
			queue_redraw()
		return
	var fp := _get_tile_footprint(_rot_deg)
	var cx := int(roundf((hp.x - IsleTileMapScript.ORIGIN_X) / IsleTileMapScript.TILE_SIZE_M - float(fp.x) * 0.5))
	var cz := int(roundf((hp.z - IsleTileMapScript.ORIGIN_Z) / IsleTileMapScript.TILE_SIZE_M - float(fp.y) * 0.5))
	var nc := Vector2i(clampi(cx, 0, IsleTileMapScript.WIDTH - fp.x), clampi(cz, 0, IsleTileMapScript.HEIGHT - fp.y))
	if not _infra_entry.is_empty():
		nc = IsleTileMapScript.world_to_cell(hp.x, hp.z)
	if nc != _cand_cell:
		if not _stroke.is_empty():
			_paint_to(nc)
		_cand_cell = nc
		_sync_rot_pivot()
		_revalidate()
		_sync_ghost_transform()
		queue_redraw()


func _collect_hit_rects() -> Dictionary:
	var hits: Dictionary = {
		"terrain": _terrain_btn,
		"undo": _undo_btn_r,
		"redo": _redo_btn_r,
		"lock": _lock_btn_r,
		"close": _top_close_r,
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
	if _capsule_rect.has_area():
		hits["place"] = _cap_place_r
		hits["rot"] = _cap_rot_r
		hits["stow"] = _cap_stow_r
	return hits


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	_kstate.update(self, event, _collect_hit_rects())
	var crig: Variant = player_controller.get("camera_rig") if player_controller != null else null

	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		var mp := mm.position
		if crig != null and bool(crig.get("is_mouse_panning")):
			crig.call("update_mouse_pan", mm.relative * _ui_pixel_scale())
			accept_event()
			return
		if _rmb_pressed and crig != null:
			if not _rmb_is_dragging and mp.distance_to(_rmb_down_pos) >= RMB_DRAG_THRESHOLD_PX:
				_rmb_is_dragging = true
				crig.call("begin_mouse_peek", MOUSE_BUTTON_RIGHT)
			if _rmb_is_dragging:
				crig.call("update_mouse_peek_dx", mm.relative.x * _ui_pixel_scale())
				accept_event()
				return
		if _drag_pending and not _drag_active and (mp - _drag_press_pos).length() >= 8.0:
			_activate_furniture_drag()
		# Only drag the ghost while left mouse is held (_ghost_dragging / _drag_active), NEVER on free hover,
		# so moving the mouse toward [旋转] / [放这] / [收回] keeps the furniture steady!
		if _mode == "none":
			if not _hits_chrome(mp):
				_update_hover_from_screen(mp)
		elif _ghost_dragging or _drag_active:
			_update_hover_from_screen(mp)
		return

	if event is InputEventMouseButton and not (event as InputEventMouseButton).pressed:
		var mb_up := event as InputEventMouseButton
		if mb_up.button_index == MOUSE_BUTTON_MIDDLE and crig != null:
			crig.call("end_mouse_pan")
			accept_event()
			return
		if mb_up.button_index == MOUSE_BUTTON_RIGHT:
			var was_rmb_drag := _rmb_is_dragging
			_rmb_pressed = false
			_rmb_is_dragging = false
			if crig != null and bool(crig.get("is_mouse_peeking")):
				crig.call("end_mouse_peek", mb_up.shift_pressed)
			if not was_rmb_drag and _mode != "none":
				_rotate_candidate(90 if mb_up.shift_pressed else 45)
			accept_event()
			return
		if mb_up.button_index == MOUSE_BUTTON_LEFT and _ghost_dragging:
			if not _stroke.is_empty():
				_finish_stroke()
			_ghost_dragging = false
			accept_event()
			return
		if mb_up.button_index == MOUSE_BUTTON_LEFT and _drag_pending:
			var was_drag := _drag_active
			var d_pid := _drag_pid
			var orig_cell := _drag_orig_cell
			var orig_rot := _drag_orig_rot
			_reset_drag_state(false)
			if was_drag:
				_revalidate()
				var moved_any := (_cand_cell != orig_cell or _rot_deg != orig_rot)
				if _cand_ok:
					if moved_any:
						_try_commit()
					else:
						# Stay in edit mode with original node hidden so user can rotate/nudge seamlessly!
						_set_hidden_edit_node(d_pid)
						queue_redraw()
				else:
					_shake_t = 0.24
					_pending_conflict_revert = true
					ValleyPocketUiTheme.play_sfx("deny", self)
					queue_redraw()
			elif not d_pid.is_empty():
				begin_edit_existing(d_pid)
			accept_event()
			return

	elif event is InputEventMagnifyGesture:
		if crig != null and crig.has_method("apply_magnify_gesture"):
			crig.call("apply_magnify_gesture", (event as InputEventMagnifyGesture).factor)
		accept_event()
		return
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		var mp := mb.position
		if mb.button_index == MOUSE_BUTTON_MIDDLE and crig != null:
			crig.call("begin_mouse_pan")
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			if _shelf_rect.has_point(mp):
				if _shelf_page > 0:
					_shelf_page -= 1; _compute_layout(); queue_redraw()
				accept_event(); return
			if _mode != "none":
				_rotate_candidate(90 if (mb.shift_pressed or mb.ctrl_pressed) else 45); accept_event(); return
			if crig != null:
				crig.call("step_zoom", -1); accept_event(); return
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if _shelf_rect.has_point(mp):
				if _shelf_page + 1 < _shelf_total_pages():
					_shelf_page += 1; _compute_layout(); queue_redraw()
				accept_event(); return
			if _mode != "none":
				_rotate_candidate(-90 if (mb.shift_pressed or mb.ctrl_pressed) else -45); accept_event(); return
			if crig != null:
				crig.call("step_zoom", 1); accept_event(); return
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			_rmb_pressed = true
			_rmb_is_dragging = false
			_rmb_down_pos = mp
			accept_event()
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		# 1. Top-Right Lighting + Undo + Done Strip
		if _top_close_r.has_point(mp):
			close_mode(); accept_event(); return
		if _terrain_btn.has_point(mp):
			if not _is_guest_co_decor():
				close_mode()
				terrain_requested.emit()
			accept_event()
			return
		if _redo_btn_r.has_point(mp):
			_trigger_undo(true); accept_event(); return
		if _lock_btn_r.has_point(mp):
			_toggle_lock(); accept_event(); return
		if _undo_btn_r.has_point(mp):
			_trigger_undo(); accept_event(); return
		if _light_rect.has_point(mp):
			_light_preview_idx = M.next_light_preview(_light_preview_idx)
			lighting_preview_requested.emit(_light_preview_idx)
			ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw(); accept_event(); return
		# 2. Floating 3-Key Action Capsule
		if _capsule_rect.has_area() and _capsule_rect.has_point(mp):
			if _cap_place_r.has_point(mp):
				_try_commit()
			elif _cap_rot_r.has_point(mp):
				_rotate_candidate(90 if mb.shift_pressed else 45)
			elif _cap_stow_r.has_point(mp):
				_try_stow_or_cancel()
			accept_event()
			return
		# 3. Bottom Owned Pocket Shelf
		if _shelf_rect.has_point(mp):
			for ti in range(_shelf_tab_rects.size()):
				if _shelf_tab_rects[ti].has_point(mp):
					_shelf_cat = String(SHELF_TABS[ti]["id"])
					_shelf_page = 0
					_rebuild_shelf_entries()
					ValleyPocketUiTheme.play_sfx("tab", self)
					queue_redraw(); accept_event(); return
			var pr: Rect2 = _shelf_pag_rects.get("prev_rect", Rect2()) as Rect2
			var nr: Rect2 = _shelf_pag_rects.get("next_rect", Rect2()) as Rect2
			if pr.has_area() and pr.has_point(mp):
				if _shelf_page > 0:
					_shelf_page -= 1; _compute_layout(); queue_redraw()
				accept_event(); return
			if nr.has_area() and nr.has_point(mp):
				if _shelf_page + 1 < _shelf_total_pages():
					_shelf_page += 1; _compute_layout(); queue_redraw()
				accept_event(); return
			for cd in _shelf_card_rects:
				if (cd["rect"] as Rect2).has_point(mp):
					var e := cd["entry"] as Dictionary
					begin_place_from_pocket(int(e.get("slot_idx", -1)), String(e.get("id", "")), String(e.get("variant", "")))
					accept_event(); return
			accept_event(); return
		# 4. Click/Drag on Island Ground: move ghost to clicked spot & drag while held; double-click or [放这] confirms!
		if _mode != "none":
			var prev_c := _cand_cell
			_update_hover_from_screen(mp)
			if not _is_guest_co_decor() and _mode == "place" and _get_tile_footprint(_rot_deg) == Vector2i.ONE and (db.get_item_category(_item_id) == "fence" or db.get_item(_item_id).get("place") == "rug" or db.item_has_tag(_item_id, "mat")):
				_stroke.clear()
				_paint_to(_cand_cell)
				_ghost_dragging = true
			elif mb.double_click and _cand_cell == prev_c:
				_ghost_dragging = false
				_try_commit()
			else:
				_ghost_dragging = true
			accept_event()
			return
		if player_controller != null and player_controller.has_method("raycast_terrain_from_screen"):
			var hit: Dictionary = player_controller.call("raycast_terrain_from_screen", _ui_to_screen(mp)) as Dictionary
			if bool(hit.get("ok", false)):
				var hp := hit["pos"] as Vector3
				var pid := _pick_outdoor_furniture_at_world(hp.x, hp.z)
				if not pid.is_empty() and tile_map != null and tile_map.placements.has(pid):
					if tile_map.placements[pid].kind == "flower":
						_hover_pid = pid
						_toggle_lock()
						accept_event(); return
					var pe := tile_map.placements[pid] as Dictionary
					_drag_pending = true
					_drag_active = false
					_drag_pid = pid
					_drag_press_sec = 0.0
					_drag_press_pos = mp
					_drag_orig_cell = Vector2i(int(pe.get("cx", 0)), int(pe.get("cz", 0)))
					_drag_orig_rot = posmod(int(pe.get("rot", 0)), 360)
			accept_event()


func _unhandled_input(event: InputEvent) -> void:
	if not is_open:
		return
	if event is InputEventMagnifyGesture:
		var crig_u: Variant = player_controller.get("camera_rig") if player_controller != null else null
		if crig_u != null and crig_u.has_method("apply_magnify_gesture"):
			crig_u.call("apply_magnify_gesture", (event as InputEventMagnifyGesture).factor)
		var vp_mg := get_viewport()
		if vp_mg != null:
			vp_mg.set_input_as_handled()
		return
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		if _has_text_input_focus():
			return
		var ke := event as InputEventKey
		var kc := ke.keycode
		match kc:
			KEY_ESCAPE:
				var draft_bar := get_node_or_null("YardDraftBar")
				if _mode != "none":
					_clear_selection(true)
					queue_redraw()
				elif draft_bar != null and draft_bar.has_method("is_previewing") and bool(draft_bar.call("is_previewing")):
					draft_bar.call("reset")
				else:
					close_mode()
				get_viewport().set_input_as_handled()
			KEY_L:
				_toggle_lock()
				get_viewport().set_input_as_handled()
			KEY_TAB:
				close_mode()
				get_viewport().set_input_as_handled()
			KEY_Z, KEY_Y:
				if ke.ctrl_pressed or ke.meta_pressed:
					_trigger_undo(ke.shift_pressed or kc == KEY_Y)
					get_viewport().set_input_as_handled()
			KEY_R:
				if _mode != "none":
					_rotate_candidate(90 if ke.shift_pressed else 45)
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
				if not ke.is_command_or_control_pressed() and player_controller != null and player_controller.get("camera_rig") != null:
					player_controller.get("camera_rig").call("toggle_overhead_view", false)
					get_viewport().set_input_as_handled()
			KEY_U:
				if not ke.is_command_or_control_pressed():
					var par_u := get_parent()
					while par_u != null:
						if par_u.has_signal("roof_cutaway_requested"):
							par_u.emit_signal("roof_cutaway_requested")
							break
						par_u = par_u.get_parent()
					get_viewport().set_input_as_handled()
			KEY_X, KEY_BACKSPACE:
				if _mode != "none":
					_try_stow_or_cancel()
					get_viewport().set_input_as_handled()
			KEY_SPACE, KEY_ENTER:
				if _mode != "none":
					_try_commit()
					get_viewport().set_input_as_handled()
			KEY_UP:
				if _mode != "none":
					_cand_cell.y = maxi(0, _cand_cell.y - 1)
					_sync_rot_pivot(); _revalidate(); _sync_ghost_transform(); queue_redraw()
					get_viewport().set_input_as_handled()
			KEY_DOWN:
				if _mode != "none":
					var fp_s := _get_tile_footprint(_rot_deg)
					_cand_cell.y = mini(IsleTileMapScript.HEIGHT - fp_s.y, _cand_cell.y + 1)
					_sync_rot_pivot(); _revalidate(); _sync_ghost_transform(); queue_redraw()
					get_viewport().set_input_as_handled()
			KEY_LEFT:
				if _mode != "none":
					_cand_cell.x = maxi(0, _cand_cell.x - 1)
					_sync_rot_pivot(); _revalidate(); _sync_ghost_transform(); queue_redraw()
					get_viewport().set_input_as_handled()
			KEY_RIGHT:
				if _mode != "none":
					var fp_d := _get_tile_footprint(_rot_deg)
					_cand_cell.x = mini(IsleTileMapScript.WIDTH - fp_d.x, _cand_cell.x + 1)
					_sync_rot_pivot(); _revalidate(); _sync_ghost_transform(); queue_redraw()
					get_viewport().set_input_as_handled()


func _draw() -> void:
	if not is_open or tile_map == null:
		return
	_compute_layout()
	var f := M.get_body_font()
	if f == null:
		return

	var ts := IsleTileMapScript.TILE_SIZE_M
	var ox := IsleTileMapScript.ORIGIN_X
	var oz := IsleTileMapScript.ORIGIN_Z

	# 0. Subtle highlight on hovered placed outdoor furniture when browsing (_mode == "none")
	if _mode == "none" and not _hover_pid.is_empty() and tile_map.placements.has(_hover_pid):
		var he := tile_map.placements[_hover_pid] as Dictionary
		var hcx := int(he.get("cx", 0))
		var hcz := int(he.get("cz", 0))
		var hw := maxi(1, int(he.get("w", 1)))
		var hh := maxi(1, int(he.get("h", 1)))
		var hx0 := ox + float(hcx) * ts
		var hz0 := oz + float(hcz) * ts
		var hx1 := ox + float(hcx + hw) * ts
		var hz1 := oz + float(hcz + hh) * ts
		var hwy := tile_map.world_surface_y((hx0 + hx1) * 0.5, (hz0 + hz1) * 0.5) + 0.06
		var hpts := PackedVector2Array([
			_project_world(Vector3(hx0, hwy, hz0)).round(),
			_project_world(Vector3(hx1, hwy, hz0)).round(),
			_project_world(Vector3(hx1, hwy, hz1)).round(),
			_project_world(Vector3(hx0, hwy, hz1)).round(),
		])
		draw_colored_polygon(hpts, Color(M.COL_ON.r, M.COL_ON.g, M.COL_ON.b, 0.16))
		for hi in range(4):
			draw_line(hpts[hi], hpts[(hi + 1) % 4], M.COL_ON, 2.0)

	# 0b. Multi-cell drag-paint preview for fences/mats so every cell's validity is clear before mouse-up
	if _mode == "place" and _stroke.size() > 1 and not _item_id.is_empty():
		var stroke_npcs := _get_occupied_npc_cells()
		for sc in _stroke:
			var sx0 := ox + float(sc.x) * ts
			var sz0 := oz + float(sc.y) * ts
			var sx1 := sx0 + ts
			var sz1 := sz0 + ts
			var swy := tile_map.world_surface_y((sx0 + sx1) * 0.5, (sz0 + sz1) * 0.5) + 0.06
			var s_mid := Vector3((sx0 + sx1) * 0.5, swy, (sz0 + sz1) * 0.5)
			if not _is_world_in_front_of_camera(s_mid):
				continue
			var s_ok := bool(_validate_cell(sc, _rot_deg, stroke_npcs).get("ok", false))
			var s_col := M.COL_ON if s_ok else M.COL_DANGER
			var spts := PackedVector2Array([
				_project_world(Vector3(sx0, swy, sz0)).round(),
				_project_world(Vector3(sx1, swy, sz0)).round(),
				_project_world(Vector3(sx1, swy, sz1)).round(),
				_project_world(Vector3(sx0, swy, sz1)).round(),
			])
			draw_colored_polygon(spts, Color(s_col.r, s_col.g, s_col.b, 0.24))
			for si in range(4):
				draw_line(spts[si], spts[(si + 1) % 4], s_col, 2.0)

	# 1-3. Local 2-tile warm-sand ruler grid, 2px footprint quad + facing chevron, and floating label pill
	if _mode != "none" and not _item_id.is_empty():
		var fp := _get_tile_footprint(_rot_deg)
		var wc := _footprint_world_center()
		var wy := wc.y
		var shake_px := 0.0 if IsleMotionScript.is_reduced_motion() else (sin(_shake_t * 52.0) * (_shake_t / 0.24) * 4.0 if _shake_t > 0.0 else 0.0)
		var shake_v := Vector2(roundf(shake_px), 0.0)

		var anchor := _cand_cell if _infra_entry.is_empty() else Vector2i(_infra_entry.cx, _infra_entry.cz)
		var x_min := maxi(0, anchor.x - 2)
		var x_max := mini(IsleTileMapScript.WIDTH, anchor.x + fp.x + 2)
		var z_min := maxi(0, anchor.y - 2)
		var z_max := mini(IsleTileMapScript.HEIGHT, anchor.y + fp.y + 2)
		var gy := wy + 0.04
		for gx in range(x_min, x_max + 1):
			var wx_g := ox + float(gx) * ts
			var p0 := _project_world(Vector3(wx_g, gy, oz + float(z_min) * ts)).round()
			var p1 := _project_world(Vector3(wx_g, gy, oz + float(z_max) * ts)).round()
			draw_line(p0, p1, Color(0.84, 0.78, 0.66, 0.36), 1.0)
		for gz in range(z_min, z_max + 1):
			var wz_g := oz + float(gz) * ts
			var p0 := _project_world(Vector3(ox + float(x_min) * ts, gy, wz_g)).round()
			var p1 := _project_world(Vector3(ox + float(x_max) * ts, gy, wz_g)).round()
			draw_line(p0, p1, Color(0.84, 0.78, 0.66, 0.36), 1.0)

		var x0 := ox + float(anchor.x) * ts
		var z0 := oz + float(anchor.y) * ts
		var x1 := ox + float(anchor.x + fp.x) * ts
		var z1 := oz + float(anchor.y + fp.y) * ts
		var y_fp := wy + 0.06
		var r_rad := deg_to_rad(float(_rot_deg))
		var fp_base := _get_tile_footprint(0)
		var base_hx := float(fp_base.x) * ts * 0.5
		var base_hz := float(fp_base.y) * ts * 0.5
		var loc_min_x := -base_hx
		var loc_max_x := base_hx
		var loc_min_z := -base_hz
		var loc_max_z := base_hz
		if _has_ghost_aabb and _ghost_node != null and is_instance_valid(_ghost_node):
			var sc_f := _ghost_node.scale.x
			loc_min_x = minf(loc_min_x, _ghost_local_aabb.position.x * sc_f - 0.06)
			loc_max_x = maxf(loc_max_x, _ghost_local_aabb.end.x * sc_f + 0.06)
			loc_min_z = minf(loc_min_z, _ghost_local_aabb.position.z * sc_f - 0.06)
			loc_max_z = maxf(loc_max_z, _ghost_local_aabb.end.z * sc_f + 0.06)
		var xf_fp := Transform3D(Basis(Vector3.UP, r_rad), Vector3(wc.x, y_fp, wc.z))
		var pts := PackedVector2Array([
			(_project_world(xf_fp * Vector3(loc_min_x, 0.0, loc_min_z)) + shake_v).round(),
			(_project_world(xf_fp * Vector3(loc_max_x, 0.0, loc_min_z)) + shake_v).round(),
			(_project_world(xf_fp * Vector3(loc_max_x, 0.0, loc_max_z)) + shake_v).round(),
			(_project_world(xf_fp * Vector3(loc_min_x, 0.0, loc_max_z)) + shake_v).round(),
		])
		var edge_c := M.COL_ON if _cand_ok else M.COL_DANGER
		draw_colored_polygon(pts, Color(edge_c.r, edge_c.g, edge_c.b, 0.22))
		for i in range(4):
			draw_line(pts[i], pts[(i + 1) % 4], edge_c, 2.0)

		# Front-facing direction chevron anchored outside the actual front edge so rotation orientation is unmistakable!
		var mid_x := (loc_min_x + loc_max_x) * 0.5
		var tip_w := xf_fp * Vector3(mid_x, 0.0, loc_max_z + 0.34)
		var base_l := xf_fp * Vector3(mid_x - 0.24, 0.0, loc_max_z + 0.04)
		var base_r := xf_fp * Vector3(mid_x + 0.24, 0.0, loc_max_z + 0.04)
		var tri := PackedVector2Array([
			(_project_world(tip_w) + shake_v).round(),
			(_project_world(base_r) + shake_v).round(),
			(_project_world(base_l) + shake_v).round(),
		])
		draw_colored_polygon(tri, edge_c)

		# Cozy rounded item name / conflict reason pill above ghost
		var top_pt := _project_world(Vector3(wc.x, y_fp + 1.35, wc.z)) + shake_v
		var item_nm := db.get_item_name(_item_id) if db != null else _item_id
		var dir_lbl := COMPASS_8_ZH[posmod(int(roundf(float(_rot_deg) / 45.0)), 8)]
		var ok_pill_txt := ("%s · %s" % [item_nm, dir_lbl]) if _rot_deg != 0 else item_nm
		if not _infra_entry.is_empty():
			ok_pill_txt = item_nm + " · " + _cand_label
		var pill_txt := ok_pill_txt if _cand_ok else (_cand_label if not _cand_label.is_empty() else "此处不可摆放")
		var pill_h := 24.0
		var pw := clampf(roundf(M.measure_text_px(pill_txt, 12) + 28.0), 48.0, size.x - 20.0)
		var clean_pill := M.fit_text_px(pill_txt, pw - 28.0, 12)
		var max_pill_y := (_capsule_rect.position.y - pill_h - 6.0) if _capsule_rect.has_area() else (_shelf_rect.position.y - pill_h - 8.0)
		var pr := Rect2(
			clampf(roundf(top_pt.x - pw * 0.5), 10.0, size.x - pw - 10.0),
			clampf(roundf(top_pt.y - 28.0), _tr_rect.end.y + 6.0, maxf(_tr_rect.end.y + 6.0, max_pill_y)),
			pw,
			pill_h
		)
		var pill_bg := M.COL_SCREEN if _cand_ok else Color("#FDF1EA")
		var pill_bd := M.COL_LINE if _cand_ok else M.COL_DANGER
		M._draw_round_box(self, pr, pill_bg, pill_bd, 2, 10, M.COL_FLOAT_SHADOW, Vector2(0.0, 2.0), 4)
		M.draw_text(self, f, Vector2(pr.position.x + 14.0, M.text_baseline_y(pr.position.y, pr.size.y, 12)), clean_pill, HORIZONTAL_ALIGNMENT_CENTER, pr.size.x - 28.0, 12, M.COL_INK_DEEP if _cand_ok else M.COL_DANGER)

	# 4. Top-Right Lighting Preview + Hairline + Undo + Done Strip
	var guest_co_draw := _is_guest_co_decor()
	M.draw_chassis(self, _tr_rect, true, M.COL_PANEL)
	M.draw_light_key(self, _light_rect, _light_preview_idx, _kstate)
	M.draw_hairline(self, _undo_btn_r.position.x - 4.0, _undo_btn_r.position.y + 2.0, _undo_btn_r.size.y - 4.0, true, M.COL_LO)
	M.draw_icon_keycap(self, _terrain_btn, "hardhat", "地形施工", "locked" if guest_co_draw else "mint", not guest_co_draw and _kstate.is_pressed("terrain"), not guest_co_draw and _kstate.is_hovered("terrain"))
	var can_undo := (not guest_co_draw) and (not _undo_stack.is_empty())
	M.draw_icon_keycap(self, _undo_btn_r, "undo", "", "normal" if can_undo else "locked", can_undo and _kstate.is_pressed("undo"), can_undo and _kstate.is_hovered("undo"))
	var can_redo := (not guest_co_draw) and (not _redo_stack.is_empty())
	M.draw_icon_keycap(self, _redo_btn_r, "redo", "", "normal" if can_redo else "locked", can_redo and _kstate.is_pressed("redo"), can_redo and _kstate.is_hovered("redo"))
	var lock_pid := _edit_pid if _mode == "edit" else _hover_pid
	var can_lock := (not guest_co_draw) and (not lock_pid.is_empty() and tile_map.placements.has(lock_pid))
	var locked := Layout.locked(tile_map.placements.get(lock_pid, {}))
	M.draw_icon_keycap(self, _lock_btn_r, "lock", "解锁" if locked else "锁定", "locked" if guest_co_draw else ("mint" if locked else ("normal" if can_lock else "locked")), can_lock and _kstate.is_pressed("lock"), can_lock and _kstate.is_hovered("lock"))
	for p in tile_map.placements.values():
		if not Layout.locked(p):
			continue
		var lock_wpos: Vector3
		var p_meta: Dictionary = p.get("meta", {}) as Dictionary if (p.get("meta") is Dictionary) else {}
		var h_pid := String(p_meta.get("host_pid", ""))
		if not h_pid.is_empty() and tile_map.placements.has(h_pid):
			lock_wpos = Layout.position(tile_map, tile_map.placements[h_pid] as Dictionary, p_meta) + Vector3.UP * 0.85
		elif kernel != null and kernel.has_method("_placement_center_world"):
			lock_wpos = (kernel.call("_placement_center_world", tile_map, p) as Vector3) + Vector3.UP * 1.2
		else:
			lock_wpos = tile_map.cell_center_world(int(p.get("cx", 0)), int(p.get("cz", 0))) + Vector3.UP * 1.2
		if not _is_world_in_front_of_camera(lock_wpos):
			continue
		var pos := _project_world(lock_wpos).round()
		var badge_r := Rect2(pos.x - 9.0, pos.y - 9.0, 18.0, 18.0)
		M._draw_round_box(self, badge_r, M.COL_SCREEN, M.COL_LINE, 1, 5)
		M.draw_icon(self, Vector2(badge_r.position.x + 3.0, badge_r.position.y + 3.0), "lock", 12, false)
	M.draw_icon_keycap(self, _top_close_r, "check", "完成", "mint", _kstate.is_pressed("close"), _kstate.is_hovered("close"))

	# 5. Floating compact action tray: [放这] / [rotate_45] / [收回|close]
	if _capsule_rect.has_area():
		M.draw_chassis(self, _capsule_rect, true, M.COL_PANEL)
		M.draw_icon_keycap(self, _cap_place_r, "check", "放这", "coral" if _cand_ok else "locked", _cand_ok and _kstate.is_pressed("place"), _cand_ok and _kstate.is_hovered("place"))
		M.draw_icon_keycap(self, _cap_rot_r, "rotate_45", "", "normal", _kstate.is_pressed("rot"), _kstate.is_hovered("rot"))
		M.draw_icon_keycap(self, _cap_stow_r, "package" if _mode == "edit" else "close", "收回" if _mode == "edit" else "", "normal", _kstate.is_pressed("stow"), _kstate.is_hovered("stow"))

	# 6. Centered Bottom Owned Pocket Furniture Shelf (valley_owned_decor.gd craft!)
	M.draw_chassis(self, _shelf_rect, true, M.COL_PANEL)
	for ti in range(SHELF_TABS.size()):
		var act := (String(SHELF_TABS[ti]["id"]) == _shelf_cat)
		var stk := "stab_%d" % ti
		M.draw_icon_keycap(self, _shelf_tab_rects[ti], String(SHELF_TABS[ti]["icon"]), "" if _is_compact else String(SHELF_TABS[ti]["label"]), "mint" if act else "normal", _kstate.is_pressed(stk), _kstate.is_hovered(stk))
	var per_page := 8 if _is_compact else 10
	var total_pages := maxi(1, int(ceil(float(_shelf_entries.size()) / float(per_page))))
	var is_large_p := (_tier == M.TIER_DESKTOP and size.x >= 860.0 and size.y >= 520.0)
	var pag_r := Rect2(_shelf_rect.end.x - (104.0 if not is_large_p else 128.0), _shelf_rect.position.y + 6.0, 96.0 if not is_large_p else 120.0, 20.0 if not is_large_p else 24.0)
	M.draw_pagination_bar(self, pag_r, _shelf_page, total_pages, not is_large_p, _kstate)

	if _shelf_card_rects.is_empty():
		M.draw_text(self, f, Vector2(_shelf_rect.position.x + 12.0, _shelf_rect.position.y + _shelf_rect.size.y * 0.68), "口袋与仓库暂无物件", HORIZONTAL_ALIGNMENT_CENTER, _shelf_rect.size.x - 24.0, 12, M.COL_SCREEN_DIM)
	else:
		for ci in range(_shelf_card_rects.size()):
			var cd := _shelf_card_rects[ci]
			var r := cd["rect"] as Rect2
			var e := cd["entry"] as Dictionary
			var iid := String(e["id"])
			var var_s := String(e.get("variant", ""))
			var is_sel := (_mode == "place" and _item_id == iid and _variant == var_s)
			var sck := "scard_%d" % ci
			var cf := M.draw_slot_keytile(self, r, is_sel, _kstate.is_pressed(sck), _kstate.is_hovered(sck), true)
			var th: Texture2D = thumb_baker.get_thumb(iid, var_s) if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
			if th != null:
				M.draw_pixel_thumb(self, th, cf.grow(-2.0))
			var cnt := int(e.get("count", 1))
			if cnt > 1:
				var cnt_s := "×%d" % cnt
				var cw_b := clampf(M.measure_text_px(cnt_s, 12) + 6.0, 18.0, cf.size.x - 2.0)
				var cnt_r := Rect2(roundf(cf.end.x - cw_b - 1.0), roundf(cf.end.y - 13.0), roundf(cw_b), 13.0)
				M._draw_round_box(self, cnt_r, M.COL_SCREEN, M.COL_LINE, 1, 4)
				M.draw_text(self, f, Vector2(cnt_r.position.x, M.text_baseline_y(cnt_r.position.y, cnt_r.size.y, 12)), cnt_s, HORIZONTAL_ALIGNMENT_CENTER, cnt_r.size.x, 12, M.COL_INK_DEEP)
