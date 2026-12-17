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
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleHomeScript = preload("res://scripts/isle/facilities/isle_home.gd")
const IsleRoomLayoutScript = preload("res://scripts/isle/world/isle_room_layout.gd")
const IsleInteriorSpecsScript = preload("res://scripts/isle/world/isle_interior_specs.gd")
const IsleInteriorStageScript = preload("res://scripts/isle/world/isle_interior_stage.gd")
const IsleItemModelForgeScript = preload("res://scripts/isle/world/isle_item_model_forge.gd")

signal interior_op_requested(op: Dictionary)
signal room_switch_requested(room_id: String)
signal closed()

const SHELF_TABS: Array[Dictionary] = [
	{"id": "all", "label": "全部", "icon": "folder"},
	{"id": "floor", "label": "家具", "icon": "sofa"},
	{"id": "surface", "label": "摆件", "icon": "lamp"},
	{"id": "wall", "label": "墙饰", "icon": "window"},
	{"id": "critter", "label": "生物", "icon": "butterfly"},
]
const LIGHT_ICONS: Array[String] = ["dawn", "sun", "dusk", "moon"]

var game: Node = null
var catalog: ValleyCatalog = null
var db: IsleContentDBScript = null
var pockets: IslePocketsScript = null
var home: IsleHomeScript = null
var stage: IsleInteriorStageScript = null
var player_controller: Node = null
var player_actor: ValleyResidentActor = null
var thumb_baker: Variant = null

var is_open: bool = false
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
var _cand_check: Dictionary = {"ok": false, "reason": "", "label": ""}
var _shake_t: float = 0.0
var _undo_stack: Array[Dictionary] = []

var _ghost_node: Node3D = null
var _ghost_sig: String = ""
var _ghost_mats: Array[ShaderMaterial] = []

# Layout hitboxes
var _tl_rect: Rect2 = Rect2()
var _room_prev_r: Rect2 = Rect2()
var _room_next_r: Rect2 = Rect2()
var _theme_btn_r: Rect2 = Rect2()
var _floor_btn_r: Rect2 = Rect2()

var _tr_rect: Rect2 = Rect2()
var _light_rects: Array[Rect2] = []
var _undo_btn_r: Rect2 = Rect2()
var _done_btn_r: Rect2 = Rect2()

var _shelf_rect: Rect2 = Rect2()
var _shelf_tab_rects: Array[Rect2] = []
var _shelf_card_rects: Array[Dictionary] = []
var _shelf_pag_rects: Dictionary = {}

var _capsule_rect: Rect2 = Rect2()
var _cap_place_r: Rect2 = Rect2()
var _cap_rot_r: Rect2 = Rect2()
var _cap_stow_r: Rect2 = Rect2()


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_PASS
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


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


func open_mode() -> void:
	if stage == null or not stage.is_active:
		return
	is_open = true
	visible = true
	_mode = "none"
	_active_item_id = ""
	_active_move_uid = ""
	_shelf_page = 0
	_undo_stack.clear()
	stage.set_decor_camera_mode(true)
	_rebuild_shelf_entries()
	_clear_ghost()
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func close_mode() -> void:
	if not is_open:
		return
	is_open = false
	visible = false
	_mode = "none"
	_active_item_id = ""
	_active_move_uid = ""
	_clear_ghost()
	if stage != null:
		stage.set_decor_camera_mode(false)
	closed.emit()


func refresh() -> void:
	if not is_open:
		return
	_rebuild_shelf_entries()
	if _mode == "move":
		var still_exists := false
		if stage != null:
			for it_v in stage.get_room_items():
				if String((it_v as Dictionary).get("uid", "")) == _active_move_uid:
					still_exists = true
					break
		if not still_exists:
			_cancel_selection()
	elif _mode == "new":
		# Re-bind source index if item stack still exists
		var rebound := _find_matching_shelf_entry(_active_item_id, _active_variant)
		if rebound.is_empty():
			_cancel_selection()
		else:
			_active_source = String(rebound["source"])
			_active_source_idx = int(rebound["source_idx"])
	_revalidate_candidate()
	_sync_ghost_transform()
	queue_redraw()


func select_shelf_item_for_test(item_id: String, x2: int, z2: int, rot_deg: int = 0) -> bool:
	## Deterministic helper for live Metal visual verification of Decorate Mode!
	_rebuild_shelf_entries()
	for e in _shelf_entries:
		if String(e["id"]) == item_id:
			_begin_place_from_entry(e)
			_cand_x2 = x2
			_cand_z2 = z2
			_cand_rot = posmod(rot_deg, 360)
			_revalidate_candidate()
			_sync_ghost_transform()
			queue_redraw()
			return true
	return false


func _process(delta: float) -> void:
	if not is_open:
		return
	if _shake_t > 0.0:
		_shake_t = maxf(0.0, _shake_t - delta)
		queue_redraw()
	elif _mode != "none":
		# Keep projected 3D footprint locked when camera peeks smoothly!
		queue_redraw()


func _player_cell2() -> Vector2i:
	if player_actor == null:
		return Vector2i(99999, 99999)
	return IsleRoomLayoutScript.world_to_cell2(player_actor.current_anchor_pos.x, player_actor.current_anchor_pos.z)


func _rebuild_shelf_entries() -> void:
	_shelf_entries.clear()
	if home == null or db == null:
		return
	var grouped: Dictionary = {} # key -> entry
	var order: Array[String] = []
	# 1. Home Storage items first (ACNH standard when inside a house!)
	for si in range(home.storage_items.size()):
		var st := home.storage_items[si]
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
			var sd := pockets.get_slot(pi)
			if sd.is_empty():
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
	if db == null or not db.has_item(iid) or db.item_has_tag(iid, "unsellable"):
		return false
	var cat := db.get_item_category(iid)
	if not (cat in ["furniture", "fish", "bug", "fossil", "flower"]):
		return false
	if _shelf_cat == "all":
		return true
	if _shelf_cat == "critter":
		return cat in ["fish", "bug", "fossil"]
	var layer := IsleRoomLayoutScript.get_item_place_layer(iid, db)
	if _shelf_cat == "floor":
		return (cat == "furniture" or cat == "flower") and (layer == "floor" or layer == "rug")
	if _shelf_cat == "surface":
		return layer == "surface"
	if _shelf_cat == "wall":
		return layer == "wall"
	return true


func _find_matching_shelf_entry(iid: String, var_s: String) -> Dictionary:
	for e in _shelf_entries:
		if String(e["id"]) == iid and String(e["variant"]) == var_s:
			return e
	return {}


func _begin_place_from_entry(entry: Dictionary) -> void:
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
	_revalidate_candidate()
	_sync_ghost_transform()
	ValleyPocketUiTheme.play_sfx("hover", self)


func _begin_move_existing(uid: String) -> void:
	if stage == null:
		return
	for it_v in stage.get_room_items():
		var it := it_v as Dictionary
		if String(it.get("uid", "")) == uid:
			_mode = "move"
			_active_move_uid = uid
			_active_item_id = String(it.get("id", ""))
			_active_variant = String(it.get("variant", ""))
			_cand_x2 = int(it.get("x2", 0))
			_cand_z2 = int(it.get("z2", 0))
			_cand_rot = int(it.get("rot", 0))
			_revalidate_candidate()
			_sync_ghost_transform()
			ValleyPocketUiTheme.play_sfx("hover", self)
			return


func _cancel_selection() -> void:
	_mode = "none"
	_active_item_id = ""
	_active_move_uid = ""
	_clear_ghost()


func _revalidate_candidate() -> void:
	if _mode == "none" or stage == null or _active_item_id.is_empty():
		_cand_check = {"ok": false, "reason": "", "label": ""}
		return
	var ign := _active_move_uid if _mode == "move" else ""
	_cand_check = IsleRoomLayoutScript.can_place(
		stage.get_room_items(), stage.current_mask_info,
		_active_item_id, _cand_x2, _cand_z2, _cand_rot, db, ign, _player_cell2()
	)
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
	_sync_ghost_tint_state(bool(_cand_check.get("ok", false)))
	var fp := IsleRoomLayoutScript.get_item_footprint(_active_item_id, db, _cand_rot)
	var pos := IsleRoomLayoutScript.cell_to_world_center(_cand_x2, _cand_z2, fp)
	var layer := IsleRoomLayoutScript.get_item_place_layer(_active_item_id, db)
	if layer == "wall":
		var hz := float(stage.current_spec.get("depth_m", 7.2)) * 0.5
		var hx := float(stage.current_spec.get("width_m", 9.6)) * 0.5
		pos.y = 1.65
		if pos.z <= -hz + 0.9: pos.z = -hz + 0.14
		elif pos.x <= -hx + 0.9: pos.x = -hx + 0.14
		elif pos.x >= hx - 0.9: pos.x = hx - 0.14
	elif layer == "rug":
		pos.y = 0.025
	else:
		pos.y = float(_cand_check.get("surface_y", 0.0)) + 0.01
	_ghost_node.position = pos
	_ghost_node.rotation_degrees.y = float(_cand_rot)


func _apply_preview_alpha_088(node: Node) -> void:
	## Authentic MaiValley palette_ramped.gdshader alpha_dither=0.88 ghost preview (matches valley_owned_decor.gd!)
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if mi.material_override is ShaderMaterial:
			var dup_o := (mi.material_override as ShaderMaterial).duplicate() as ShaderMaterial
			dup_o.set_shader_parameter("alpha_dither", 0.88)
			mi.material_override = dup_o
			_ghost_mats.append(dup_o)
		elif mi.mesh != null:
			for si in range(mi.mesh.get_surface_count()):
				var sm := mi.get_surface_override_material(si)
				if sm == null:
					sm = mi.mesh.surface_get_material(si)
				if sm is ShaderMaterial:
					var dup_s := (sm as ShaderMaterial).duplicate() as ShaderMaterial
					dup_s.set_shader_parameter("alpha_dither", 0.88)
					mi.set_surface_override_material(si, dup_s)
					_ghost_mats.append(dup_s)
	for c in node.get_children():
		_apply_preview_alpha_088(c)


func _sync_ghost_tint_state(valid: bool) -> void:
	var tint_c := Color(0.72, 0.96, 0.82) if valid else Color(0.95, 0.45, 0.36)
	var mix_v := 0.16 if valid else 0.34
	for sm in _ghost_mats:
		if is_instance_valid(sm):
			sm.set_shader_parameter("ghost_tint", tint_c)
			sm.set_shader_parameter("ghost_mix", mix_v)
			sm.set_shader_parameter("alpha_dither", 0.88)


func _clear_ghost() -> void:
	_ghost_mats.clear()
	if _ghost_node != null and is_instance_valid(_ghost_node):
		if _ghost_node.get_parent() != null:
			_ghost_node.get_parent().remove_child(_ghost_node)
		_ghost_node.queue_free()
	_ghost_node = null
	_ghost_sig = ""


func _commit_place_or_move() -> void:
	if _mode == "none" or stage == null:
		return
	_revalidate_candidate()
	if not bool(_cand_check.get("ok", false)):
		_shake_t = 0.24
		ValleyPocketUiTheme.play_sfx("deny", self)
		queue_redraw()
		return
	if _mode == "new":
		interior_op_requested.emit({
			"kind": "place",
			"room_id": stage.room_id,
			"source": _active_source,
			"source_idx": _active_source_idx,
			"x2": _cand_x2,
			"z2": _cand_z2,
			"rot": _cand_rot,
		})
	elif _mode == "move":
		# Save previous spot for undo
		for it_v in stage.get_room_items():
			var it := it_v as Dictionary
			if String(it.get("uid", "")) == _active_move_uid:
				_undo_stack.append({"kind": "move", "room_id": stage.room_id, "uid": _active_move_uid, "x2": int(it.get("x2", 0)), "z2": int(it.get("z2", 0)), "rot": int(it.get("rot", 0))})
				break
		interior_op_requested.emit({
			"kind": "move",
			"room_id": stage.room_id,
			"uid": _active_move_uid,
			"x2": _cand_x2,
			"z2": _cand_z2,
			"rot": _cand_rot,
		})
	ValleyPocketUiTheme.play_sfx("confirm", self)
	_cancel_selection()
	queue_redraw()


func _commit_stow() -> void:
	if _mode == "move" and stage != null and not _active_move_uid.is_empty():
		interior_op_requested.emit({"kind": "stow", "room_id": stage.room_id, "uid": _active_move_uid})
		ValleyPocketUiTheme.play_sfx("tab", self)
		_cancel_selection()
		queue_redraw()
	elif _mode == "new":
		_cancel_selection()
		queue_redraw()


func _trigger_undo() -> void:
	if _undo_stack.is_empty():
		return
	var op: Dictionary = _undo_stack.pop_back() as Dictionary
	interior_op_requested.emit(op)
	ValleyPocketUiTheme.play_sfx("tab", self)
	queue_redraw()


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_is_compact = (vs.x <= 760.0 or vs.y <= 480.0)
	var m := 8.0 if _is_compact else 16.0

	# 1. Top-Left Room & Finish Strip (compact icon-first width: 238px @ 540, 396px @ 1320!)
	var k_h := 22.0 if _is_compact else 28.0
	var top_h := k_h + (8.0 if _is_compact else 12.0)
	var ky := m + (4.0 if _is_compact else 6.0)
	var arr_w := 22.0 if _is_compact else 28.0
	var rname_w := 40.0 if _is_compact else 66.0
	var th_w := 60.0 if _is_compact else 98.0
	var fl_w := 60.0 if _is_compact else 98.0
	var tl_w := 12.0 + arr_w * 2.0 + rname_w + 8.0 + th_w + 6.0 + fl_w
	_tl_rect = Rect2(m, m, tl_w, top_h)
	var x := m + 6.0
	_room_prev_r = Rect2(x, ky, arr_w, k_h)
	_room_next_r = Rect2(x + arr_w + rname_w, ky, arr_w, k_h)
	x = _room_next_r.end.x + 8.0
	_theme_btn_r = Rect2(x, ky, th_w, k_h)
	_floor_btn_r = Rect2(x + th_w + 6.0, ky, fl_w, k_h)

	# 2. Top-Right All-Icon Lighting Strip [dawn][sun][dusk][moon] | [undo] [check 完成]
	var l_sz := 22.0 if _is_compact else 28.0
	var undo_w := 24.0 if _is_compact else 32.0
	var done_w := 28.0 if _is_compact else 68.0
	var tr_w := 12.0 + l_sz * 4.0 + 3.0 * 3.0 + 11.0 + undo_w + 6.0 + done_w
	_tr_rect = Rect2(vs.x - m - tr_w, m, tr_w, top_h)
	_light_rects.clear()
	var lx := _tr_rect.position.x + 6.0
	for _i in range(4):
		_light_rects.append(Rect2(lx, ky, l_sz, k_h))
		lx += l_sz + 3.0
	lx += 8.0
	_undo_btn_r = Rect2(lx, ky, undo_w, k_h)
	_done_btn_r = Rect2(_undo_btn_r.end.x + 6.0, ky, done_w, k_h)

	# 3. Bottom Centered Merged Storage + Pocket Shelf
	var cell_sz := 44.0 if _is_compact else 56.0
	var gap := 5.0 if _is_compact else 8.0
	var per_page := 8 if _is_compact else 10
	var shelf_h := 88.0 if _is_compact else 112.0
	var max_sw := vs.x - m * 2.0
	var shelf_w := minf(max_sw, maxf(320.0 if _is_compact else 460.0, float(per_page) * cell_sz + float(per_page - 1) * gap + 28.0))
	_shelf_rect = Rect2(roundf((vs.x - shelf_w) * 0.5), roundf(vs.y - shelf_h - m), shelf_w, shelf_h)

	_shelf_tab_rects.clear()
	var stx := _shelf_rect.position.x + 8.0
	var sty := _shelf_rect.position.y + 6.0
	var stw := 30.0 if _is_compact else 66.0
	var sth := 20.0 if _is_compact else 24.0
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

	# 4. Compact Icon-First 3-Key Action Capsule: [check 放这] [rotate_90] [package/close]
	_capsule_rect = Rect2()
	if _mode != "none" and stage != null and not _active_item_id.is_empty():
		var fp := IsleRoomLayoutScript.get_item_footprint(_active_item_id, db, _cand_rot)
		var wc := IsleRoomLayoutScript.cell_to_world_center(_cand_x2, _cand_z2, fp)
		var sc := _project_world(wc)
		var w_place := 56.0 if _is_compact else 68.0
		var w_ic := 26.0 if _is_compact else 32.0
		var cap_w := 10.0 + w_place + 4.0 + w_ic + 4.0 + w_ic
		var cap_h := 32.0 if _is_compact else 36.0
		var cap_x := clampf(roundf(sc.x - cap_w * 0.5), m, vs.x - m - cap_w)
		var cap_y := clampf(roundf(sc.y + (24.0 if _is_compact else 34.0)), _tl_rect.end.y + 8.0, _shelf_rect.position.y - cap_h - 8.0)
		_capsule_rect = Rect2(cap_x, cap_y, cap_w, cap_h)
		var bh := cap_h - 8.0
		_cap_place_r = Rect2(cap_x + 5.0, cap_y + 4.0, w_place, bh)
		_cap_rot_r = Rect2(_cap_place_r.end.x + 4.0, cap_y + 4.0, w_ic, bh)
		_cap_stow_r = Rect2(_cap_rot_r.end.x + 4.0, cap_y + 4.0, w_ic, bh)


func _project_world(wp: Vector3) -> Vector2:
	if game != null:
		if game.has_method("_world_to_screen"):
			return game.call("_world_to_screen", wp) as Vector2
		if game.has_method("project_world_to_screen"):
			return game.call("project_world_to_screen", wp) as Vector2
		var pcam: Camera3D = game.get("pixel_cam") as Camera3D
		if pcam != null and game.has_method("sub_vp_to_screen"):
			return game.call("sub_vp_to_screen", pcam.unproject_position(wp)) as Vector2
	return size * 0.5


func _point_hits_ui_chrome(mp: Vector2) -> bool:
	return _tl_rect.has_point(mp) or _tr_rect.has_point(mp) or _shelf_rect.has_point(mp) or (_capsule_rect.has_area() and _capsule_rect.has_point(mp))


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	if event is InputEventMouseMotion:
		var mp := (event as InputEventMouseMotion).position
		if _mode != "none" and not _point_hits_ui_chrome(mp) and player_controller != null and player_controller.has_method("raycast_indoor_floor_from_screen"):
			var hit: Dictionary = player_controller.call("raycast_indoor_floor_from_screen", mp, 0.0) as Dictionary
			if bool(hit.get("ok", false)):
				var hp := hit["pos"] as Vector3
				var fp := IsleRoomLayoutScript.get_item_footprint(_active_item_id, db, _cand_rot)
				var nc := IsleRoomLayoutScript.world_to_min_cell(hp.x, hp.z, fp)
				if nc.x != _cand_x2 or nc.y != _cand_z2:
					_cand_x2 = nc.x
					_cand_z2 = nc.y
					_revalidate_candidate()
					_sync_ghost_transform()
					queue_redraw()
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		var mp := mb.position
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and _shelf_rect.has_point(mp):
			_shelf_page = maxi(0, _shelf_page - 1); queue_redraw(); accept_event(); return
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and _shelf_rect.has_point(mp):
			_shelf_page += 1; queue_redraw(); accept_event(); return
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			if _mode != "none":
				_cand_rot = posmod(_cand_rot + 90, 360)
				_revalidate_candidate()
				_sync_ghost_transform()
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw()
				accept_event()
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		# 1. Top-Right Controls
		if _done_btn_r.has_point(mp):
			close_mode(); accept_event(); return
		if _undo_btn_r.has_point(mp):
			_trigger_undo(); accept_event(); return
		for li in range(_light_rects.size()):
			if _light_rects[li].has_point(mp) and stage != null:
				var next_l := -1 if stage.visual_light_preview_idx == li else li
				stage.set_visual_light_preview(next_l)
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
					room_switch_requested.emit(nxt)
					ValleyPocketUiTheme.play_sfx("tab", self)
			accept_event(); return
		if _theme_btn_r.has_point(mp) and home != null and stage != null and home.stage > 0:
			var cur_th := String(stage.current_spec.get("theme", "oak_warm"))
			interior_op_requested.emit({"kind": "set_theme", "room_id": stage.room_id, "theme": RoomShellBuilder.next_theme_id(cur_th)})
			ValleyPocketUiTheme.play_sfx("tab", self)
			accept_event(); return
		if _floor_btn_r.has_point(mp) and home != null and stage != null and home.stage > 0:
			var rd := home.rooms.get(stage.room_id, {}) as Dictionary
			var next_fp := (int(rd.get("floor_pattern", -1)) + 1) % 4
			interior_op_requested.emit({"kind": "set_floor_pattern", "room_id": stage.room_id, "floor_pattern": next_fp})
			ValleyPocketUiTheme.play_sfx("tab", self)
			accept_event(); return
		# 3. Floating Action Capsule
		if _capsule_rect.has_area() and _capsule_rect.has_point(mp):
			if _cap_place_r.has_point(mp):
				_commit_place_or_move()
			elif _cap_rot_r.has_point(mp):
				_cand_rot = posmod(_cand_rot + 90, 360)
				_revalidate_candidate(); _sync_ghost_transform()
				ValleyPocketUiTheme.play_sfx("tab", self); queue_redraw()
			elif _cap_stow_r.has_point(mp):
				_commit_stow()
			accept_event(); return
		# 4. Shelf Tabs, Pagination & Item Cards
		if _shelf_rect.has_point(mp):
			for ti in range(_shelf_tab_rects.size()):
				if _shelf_tab_rects[ti].has_point(mp):
					_shelf_cat = String(SHELF_TABS[ti]["id"])
					_shelf_page = 0
					_rebuild_shelf_entries()
					queue_redraw(); accept_event(); return
			var pr: Rect2 = _shelf_pag_rects.get("prev_rect", Rect2()) as Rect2
			var nr: Rect2 = _shelf_pag_rects.get("next_rect", Rect2()) as Rect2
			if pr.has_area() and pr.has_point(mp):
				_shelf_page = maxi(0, _shelf_page - 1); queue_redraw(); accept_event(); return
			if nr.has_area() and nr.has_point(mp):
				_shelf_page += 1; queue_redraw(); accept_event(); return
			for cd in _shelf_card_rects:
				if (cd["rect"] as Rect2).has_point(mp):
					_begin_place_from_entry(cd["entry"] as Dictionary)
					queue_redraw(); accept_event(); return
			accept_event(); return
		# 5. Click inside 3D Room Viewport: place if holding ghost, else pick existing 3D furniture!
		if player_controller != null and player_controller.has_method("raycast_indoor_floor_from_screen"):
			var hit: Dictionary = player_controller.call("raycast_indoor_floor_from_screen", mp, 0.0) as Dictionary
			if bool(hit.get("ok", false)):
				var hp := hit["pos"] as Vector3
				if _mode != "none":
					_commit_place_or_move()
				elif stage != null:
					var uid := stage.pick_placed_item_uid_at_world(hp.x, hp.z)
					if not uid.is_empty():
						_begin_move_existing(uid)
						queue_redraw()
				accept_event()


func _unhandled_input(event: InputEvent) -> void:
	if not is_open:
		return
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		var kc := (event as InputEventKey).keycode
		match kc:
			KEY_ESCAPE, KEY_H:
				if _mode != "none":
					_cancel_selection(); queue_redraw()
				else:
					close_mode()
				get_viewport().set_input_as_handled()
			KEY_R:
				if _mode != "none":
					_cand_rot = posmod(_cand_rot + 90, 360)
					_revalidate_candidate(); _sync_ghost_transform()
					ValleyPocketUiTheme.play_sfx("tab", self); queue_redraw()
					get_viewport().set_input_as_handled()
			KEY_X, KEY_BACKSPACE:
				if _mode != "none":
					_commit_stow(); get_viewport().set_input_as_handled()
			KEY_SPACE, KEY_ENTER:
				if _mode != "none":
					_commit_place_or_move(); get_viewport().set_input_as_handled()
			KEY_W, KEY_UP:
				if _mode != "none": _cand_z2 -= 1; _revalidate_candidate(); _sync_ghost_transform(); queue_redraw(); get_viewport().set_input_as_handled()
			KEY_S, KEY_DOWN:
				if _mode != "none": _cand_z2 += 1; _revalidate_candidate(); _sync_ghost_transform(); queue_redraw(); get_viewport().set_input_as_handled()
			KEY_A, KEY_LEFT:
				if _mode != "none": _cand_x2 -= 1; _revalidate_candidate(); _sync_ghost_transform(); queue_redraw(); get_viewport().set_input_as_handled()
			KEY_D, KEY_RIGHT:
				if _mode != "none": _cand_x2 += 1; _revalidate_candidate(); _sync_ghost_transform(); queue_redraw(); get_viewport().set_input_as_handled()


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
	M.draw_icon_keycap(self, _room_prev_r, "chevron_left", "", "normal" if multi_r else "locked")
	var rn_lbl := String(IsleHomeScript.ROOM_NAMES_ZH.get(stage.room_id, stage.room_id))
	if multi_r and not _is_compact:
		rn_lbl = "%s %d/%d" % [rn_lbl, r_idx + 1, unlocked.size()]
	M.draw_text(self, f, Vector2(_room_prev_r.end.x, _room_prev_r.position.y + (15.0 if _is_compact else 18.0)), M.fit_text_px(rn_lbl, _room_next_r.position.x - _room_prev_r.end.x, 12), HORIZONTAL_ALIGNMENT_CENTER, _room_next_r.position.x - _room_prev_r.end.x, 12, M.COL_INK_DEEP)
	M.draw_icon_keycap(self, _room_next_r, "chevron_right", "", "normal" if multi_r else "locked")

	var can_finish := home.stage > 0
	var raw_th := "帐篷" if not can_finish else IsleInteriorSpecsScript.theme_label_zh(String(stage.current_spec.get("theme", "oak_warm"))).replace("客厅", "").replace("书房", "").replace("花房", "")
	var th_nm := raw_th.substr(0, 2) if _is_compact else raw_th
	M.draw_icon_keycap(self, _theme_btn_r, "roller", th_nm, "normal" if can_finish else "locked")

	var rd := home.rooms.get(stage.room_id, {}) as Dictionary
	var fp_i := int(rd.get("floor_pattern", -1))
	var raw_fl := "草席" if not can_finish else (RoomShellBuilder.floor_pattern_label_zh(fp_i) if fp_i >= 0 else "原木地板")
	var fl_nm := raw_fl.substr(0, 2) if _is_compact else raw_fl
	M.draw_icon_keycap(self, _floor_btn_r, "window", fl_nm, "normal" if can_finish else "locked")

	# 3. Top-Right All-Icon 4-Time Visual Light Preview + Hairline + Undo + Done Strip
	M.draw_chassis(self, _tr_rect, true, M.COL_PANEL)
	for li in range(4):
		var act_l := (stage.visual_light_preview_idx == li)
		M.draw_icon_keycap(self, _light_rects[li], LIGHT_ICONS[li], "", "mint" if act_l else "normal", act_l)
	M.draw_hairline(self, _undo_btn_r.position.x - 4.0, _undo_btn_r.position.y + 2.0, _undo_btn_r.size.y - 4.0, true, M.COL_LO)
	var can_undo := not _undo_stack.is_empty()
	M.draw_icon_keycap(self, _undo_btn_r, "undo", "", "normal" if can_undo else "locked")
	M.draw_icon_keycap(self, _done_btn_r, "check", "" if _is_compact else "完成", "mint")

	# 4. Compact Icon-First 3-Key Action Capsule (ONLY Coral CTA = [check 放这]!)
	if _capsule_rect.has_area():
		M.draw_chassis(self, _capsule_rect, true, M.COL_PANEL)
		var valid_ok := bool(_cand_check.get("ok", false))
		M.draw_icon_keycap(self, _cap_place_r, "check", "放这", "coral" if valid_ok else "locked")
		M.draw_icon_keycap(self, _cap_rot_r, "rotate_90", "", "normal")
		M.draw_icon_keycap(self, _cap_stow_r, "package" if _mode == "move" else "close", "", "normal")

	# 5. Centered Bottom Merged Storage + Pocket 3D-Thumb Drawer (Icon-First Tabs + Clean Cards!)
	M.draw_chassis(self, _shelf_rect, true, M.COL_PANEL)
	for ti in range(SHELF_TABS.size()):
		var act := (String(SHELF_TABS[ti]["id"]) == _shelf_cat)
		M.draw_icon_keycap(self, _shelf_tab_rects[ti], String(SHELF_TABS[ti]["icon"]), "" if _is_compact else String(SHELF_TABS[ti]["label"]), "mint" if act else "normal", act)
	var per_page := 8 if _is_compact else 10
	var total_pages := maxi(1, int(ceil(float(_shelf_entries.size()) / float(per_page))))
	var pag_r := Rect2(_shelf_rect.end.x - (104.0 if _is_compact else 128.0), _shelf_rect.position.y + 6.0, 96.0 if _is_compact else 120.0, 20.0 if _is_compact else 24.0)
	_shelf_pag_rects = M.draw_pagination_bar(self, pag_r, _shelf_page, total_pages, _is_compact)

	if _shelf_card_rects.is_empty():
		M.draw_text(self, f, Vector2(_shelf_rect.position.x + 12.0, _shelf_rect.position.y + _shelf_rect.size.y * 0.68), "暂无可摆家具（直接点击屋内家具也可移动）", HORIZONTAL_ALIGNMENT_CENTER, _shelf_rect.size.x - 24.0, 12, M.COL_SCREEN_DIM)
	else:
		for cd in _shelf_card_rects:
			var r := cd["rect"] as Rect2
			var e := cd["entry"] as Dictionary
			var iid := String(e["id"])
			var var_s := String(e.get("variant", ""))
			var is_sel := (_mode == "new" and _active_item_id == iid and _active_variant == var_s and _active_source == String(e["source"]))
			var cf := M.draw_slot_keytile(self, r, is_sel, false, false, true)
			var th: Texture2D = thumb_baker.get_thumb(iid, var_s) if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
			if th != null:
				var tsz := floorf(minf(cf.size.x - 6.0, cf.size.y - 6.0))
				draw_texture_rect(th, Rect2(roundf(cf.position.x + (cf.size.x - tsz) * 0.5), roundf(cf.position.y + (cf.size.y - tsz) * 0.5), tsz, tsz), false)
			# Subtle 6x6 warm-gold corner pip ONLY for pocket items (storage items stay 100% clean!)
			if String(e["source"]) == "pocket":
				draw_rect(Rect2(cf.position.x + 3.0, cf.position.y + 3.0, 6.0, 6.0), M.COL_GOLD, true)
				draw_rect(Rect2(cf.position.x + 3.0, cf.position.y + 3.0, 6.0, 6.0), M.COL_LINE, false, 1.0)
			var cnt := int(e.get("count", 1))
			if cnt > 1:
				var cnt_s := "×%d" % cnt
				var cw_b := clampf(M.measure_text_px(cnt_s, 12) + 4.0, 16.0, cf.size.x - 4.0)
				var cnt_r := Rect2(cf.end.x - cw_b - 1.0, cf.end.y - 13.0, cw_b, 12.0)
				draw_rect(cnt_r, Color(0.98, 0.965, 0.925, 0.94), true)
				draw_rect(cnt_r, M.COL_LINE, false, 1.0)
				M.draw_text(self, f, Vector2(cnt_r.position.x, cnt_r.end.y - 1.0), cnt_s, HORIZONTAL_ALIGNMENT_CENTER, cnt_r.size.x, 12, M.COL_INK_DEEP)


func _draw_3d_placement_overlay(f: Font) -> void:
	var fp := IsleRoomLayoutScript.get_item_footprint(_active_item_id, db, _cand_rot)
	var wc := IsleRoomLayoutScript.cell_to_world_center(_cand_x2, _cand_z2, fp)
	var shake_px := sin(_shake_t * 52.0) * (_shake_t / 0.24) * 3.0 if _shake_t > 0.0 else 0.0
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

	# 2. 2px Mint / Crimson Trapezoidal Footprint Quad
	var x0 := float(_cand_x2) * 0.5
	var z0 := float(_cand_z2) * 0.5
	var x1 := float(_cand_x2 + fp.x) * 0.5
	var z1 := float(_cand_z2 + fp.y) * 0.5
	var y_fp := float(_cand_check.get("surface_y", 0.0)) + 0.03
	var pts := PackedVector2Array([
		_project_world(Vector3(x0, y_fp, z0)) + shake_v,
		_project_world(Vector3(x1, y_fp, z0)) + shake_v,
		_project_world(Vector3(x1, y_fp, z1)) + shake_v,
		_project_world(Vector3(x0, y_fp, z1)) + shake_v,
	])
	var ok := bool(_cand_check.get("ok", false))
	var edge_c := M.COL_ON if ok else M.COL_DANGER
	var fill_c := Color(edge_c.r, edge_c.g, edge_c.b, 0.20)
	draw_colored_polygon(pts, fill_c)
	for i in range(4):
		draw_line(pts[i], pts[(i + 1) % 4], edge_c, 2.0)

	# 3. Item name + footprint badge OR red conflict reason pill above ghost
	var top_pt := _project_world(Vector3(wc.x, y_fp + 1.15, wc.z)) + shake_v
	var pill_txt := "%s（%.1f×%.1fm）" % [db.get_item_name(_active_item_id), float(fp.x) * 0.5, float(fp.y) * 0.5]
	if not ok and not String(_cand_check.get("label", "")).is_empty():
		pill_txt = String(_cand_check["label"])
	var pw := roundf(M.measure_text_px(pill_txt, 12) + 18.0)
	var pr := Rect2(clampf(roundf(top_pt.x - pw * 0.5), 10.0, size.x - pw - 10.0), clampf(roundf(top_pt.y - 24.0), _tl_rect.end.y + 6.0, _shelf_rect.position.y - 68.0), pw, 22.0)
	draw_rect(pr, M.COL_SCREEN, true)
	draw_rect(pr, M.COL_LINE if ok else M.COL_DANGER, false, 2.0)
	M.draw_text(self, f, Vector2(pr.position.x, pr.position.y + 15.0), pill_txt, HORIZONTAL_ALIGNMENT_CENTER, pr.size.x, 12, M.COL_INK_DEEP if ok else M.COL_DANGER)
