extends Control
class_name IsleOutdoorDecorUi
## Tactile 3D Outdoor Furniture Workbench (matching valley_owned_decor.gd & isle_interior_decor_ui.gd).
## - Supports TWO entry modes:
##     1. begin_place_from_pocket(slot_idx, item_id, variant)
##     2. begin_edit_existing(pid)
## - Live 3D alpha_dither=0.88 ghost snapped to hovered IsleTileMap cell + elevation height
## - 2px Mint (#8FD6A0) / Coral-Crimson (#C2452F) trapezoidal footprint quad w/ 0.24s damped conflict shake
## - R / Mouse-wheel 90° rotation, WASD/Arrow micro-step, floating 3-pill capsule (放这 / 旋转 / 收回)
## - Esc / Right-click cancel, zero pure black, >=12px Zpix font, 1320x828 & 540x360 zero-overflow!

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleItemModelForgeScript = preload("res://scripts/isle/world/isle_item_model_forge.gd")
const ValleyToyboxSfxScript = preload("res://scripts/valley_toybox_sfx.gd")

signal commit_place_requested(slot_idx: int, cell: Vector2i, rot_deg: int)
signal commit_move_requested(pid: String, cell: Vector2i, rot_deg: int)
signal stow_existing_requested(pid: String)
signal mode_closed()

var game: Node = null
var catalog: ValleyCatalog = null
var db: IsleContentDBScript = null
var tile_map: IsleTileMapScript = null
var outdoor_root: Node3D = null
var player_controller: Node = null
var player_actor: ValleyResidentActor = null
var autonomy: Variant = null

var is_open: bool = false
var _is_compact: bool = false
var _mode: String = "none" # "none" | "place" | "edit"
var _slot_idx: int = -1
var _edit_pid: String = ""
var _item_id: String = ""
var _variant: String = ""
var _cand_cell: Vector2i = Vector2i.ZERO
var _rot_deg: int = 0
var _cand_ok: bool = false
var _cand_reason: String = ""
var _cand_label: String = ""
var _shake_t: float = 0.0

var _ghost_node: Node3D = null
var _ghost_sig: String = ""
var _ghost_mats: Array[ShaderMaterial] = []

# Layout hitboxes
var _capsule_rect: Rect2 = Rect2()
var _cap_place_r: Rect2 = Rect2()
var _cap_rot_r: Rect2 = Rect2()
var _cap_stow_r: Rect2 = Rect2()
var _top_close_r: Rect2 = Rect2()
var _kstate: M.KeycapState = M.KeycapState.new()


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_PASS
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func setup(
	p_game: Node,
	p_catalog: ValleyCatalog,
	p_db: IsleContentDBScript,
	p_tile_map: IsleTileMapScript,
	p_outdoor_root: Node3D,
	p_ctrl: Node,
	p_actor: ValleyResidentActor,
	p_autonomy: Variant = null
) -> void:
	game = p_game
	catalog = p_catalog
	db = p_db
	tile_map = p_tile_map
	outdoor_root = p_outdoor_root
	player_controller = p_ctrl
	player_actor = p_actor
	autonomy = p_autonomy


func begin_place_from_pocket(slot_idx: int, item_id: String, variant: String = "") -> void:
	if item_id.is_empty() or tile_map == null:
		return
	_clear_ghost()
	is_open = true
	visible = true
	_mode = "place"
	_slot_idx = slot_idx
	_edit_pid = ""
	_item_id = item_id
	_variant = variant
	_rot_deg = 0
	_shake_t = 0.0
	_cand_cell = _pick_initial_cell_near_player()
	_kstate.reset(self)
	_revalidate()
	_sync_ghost_transform()
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func begin_edit_existing(pid: String) -> void:
	if pid.is_empty() or tile_map == null or not tile_map.placements.has(pid):
		return
	var entry := tile_map.placements[pid] as Dictionary
	var kind := String(entry.get("kind", ""))
	if not (kind in ["furniture", "fence"]):
		return
	_clear_ghost()
	is_open = true
	visible = true
	_mode = "edit"
	_slot_idx = -1
	_edit_pid = pid
	_item_id = String(entry.get("item_id", ""))
	_variant = String(entry.get("variant", ""))
	_cand_cell = Vector2i(int(entry.get("cx", 0)), int(entry.get("cz", 0)))
	_rot_deg = posmod(int(entry.get("rot", 0)), 360)
	_shake_t = 0.0
	_kstate.reset(self)
	_revalidate()
	_sync_ghost_transform()
	if game != null:
		ValleyToyboxSfxScript.play("furniture_pop", game)
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func close_mode() -> void:
	if not is_open:
		return
	is_open = false
	visible = false
	_mode = "none"
	_slot_idx = -1
	_edit_pid = ""
	_item_id = ""
	_variant = ""
	_kstate.reset(self)
	_clear_ghost()
	mode_closed.emit()


func _process(delta: float) -> void:
	if not is_open:
		return
	if _shake_t > 0.0:
		_shake_t = maxf(0.0, _shake_t - delta)
		queue_redraw()
	else:
		# Keep projected 3D footprint & floating capsule locked to camera
		queue_redraw()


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
	var preferred := pc + fdir
	if _validate_cell(preferred, _rot_deg).get("ok", false):
		return preferred
	var fp := _get_tile_footprint(_rot_deg)
	for rad in range(1, 5):
		for dz in range(-rad, rad + 1):
			for dx in range(-rad, rad + 1):
				if absi(dx) != rad and absi(dz) != rad:
					continue
				var c := pc + Vector2i(dx, dz)
				if not Rect2i(c.x, c.y, fp.x, fp.y).has_point(pc) and bool(_validate_cell(c, _rot_deg).get("ok", false)):
					return c
	return preferred


func _get_tile_footprint(rot_deg: int) -> Vector2i:
	var raw_w := 1
	var raw_h := 1
	if db != null and db.has_item(_item_id):
		var idef := db.get_item(_item_id)
		var fp_a: Array = idef.get("fp", [2, 2]) as Array
		raw_w = maxi(1, int(ceil(float(int(fp_a[0]) if fp_a.size() >= 1 else 2) * 0.5)))
		raw_h = maxi(1, int(ceil(float(int(fp_a[1]) if fp_a.size() >= 2 else 2) * 0.5)))
	var nr := posmod(rot_deg, 360)
	if nr == 90 or nr == 270:
		return Vector2i(raw_h, raw_w)
	return Vector2i(raw_w, raw_h)


func _is_item_blocking() -> bool:
	if db != null and db.has_item(_item_id):
		var idef := db.get_item(_item_id)
		var tags_a: Array = idef.get("tags", []) as Array
		return not (String(idef.get("place", "floor")) == "rug" or tags_a.has("rug") or tags_a.has("mat"))
	return true


func _collect_outdoor_npc_actors() -> Array[ValleyResidentActor]:
	var out: Array[ValleyResidentActor] = []
	if outdoor_root == null or not is_instance_valid(outdoor_root):
		return out
	var seen: Dictionary = {}
	var stack: Array[Node] = []
	var wp_node: Node = outdoor_root.get_node_or_null("IsleWorldProps")
	if wp_node != null:
		var inner_npcs: Node = wp_node.get_node_or_null("IsleNpcs")
		stack.append(inner_npcs if inner_npcs != null else wp_node)
	var npcs_node: Node = outdoor_root.find_child("IsleNpcs", true, false)
	if npcs_node != null and not stack.has(npcs_node):
		stack.append(npcs_node)
	for ch in outdoor_root.get_children():
		if ch == null or not is_instance_valid(ch) or ch == _ghost_node:
			continue
		if ch is ValleyResidentActor or ch.has_method("get_occupied_npc_cells"):
			stack.append(ch)
		elif "Npc" in ch.name or "Villager" in ch.name or "Resident" in ch.name:
			stack.append(ch)
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur == null or not is_instance_valid(cur) or seen.has(cur.get_instance_id()):
			continue
		seen[cur.get_instance_id()] = true
		if cur is ValleyResidentActor:
			var actor := cur as ValleyResidentActor
			if actor != player_actor and actor.visible:
				out.append(actor)
			continue
		for sub in cur.get_children():
			stack.append(sub)
	return out


func _validate_cell(cell: Vector2i, rot_deg: int) -> Dictionary:
	if tile_map == null or _item_id.is_empty():
		return {"ok": false, "reason": "not_ready", "label": "不可摆放"}
	if tile_map.write_fence:
		return {"ok": false, "reason": "write_fenced", "label": "此地不可摆放"}
	var fp := _get_tile_footprint(rot_deg)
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
		for npc in _collect_outdoor_npc_actors():
			var np := npc.current_anchor_pos
			var nc := IsleTileMapScript.world_to_cell(np.x, np.z)
			if editing_occ and orig_cell.x > -500 and absi(nc.x - orig_cell.x) <= 2 and absi(nc.y - orig_cell.y) <= 2:
				continue
			if fp_rect.has_point(nc):
				return {"ok": false, "reason": "overlaps_npc", "label": "不能压在居民位置"}
	if not tile_map.in_bounds(cell.x, cell.y):
		return {"ok": false, "reason": "out_of_bounds", "label": "超出岛屿范围"}
	var base_lv := tile_map.get_height(cell.x, cell.y)
	for dz in range(fp.y):
		for dx in range(fp.x):
			var tx := cell.x + dx
			var tz := cell.y + dz
			if not tile_map.in_bounds(tx, tz):
				return {"ok": false, "reason": "out_of_bounds", "label": "超出岛屿范围"}
			var g := tile_map.get_ground(tx, tz)
			if g == IsleTileMapScript.Ground.SEA or g == IsleTileMapScript.Ground.RIVER or g == IsleTileMapScript.Ground.POND or g == IsleTileMapScript.Ground.WATERFALL:
				return {"ok": false, "reason": "water", "label": "不能摆在水面"}
			if g == IsleTileMapScript.Ground.PLAZA or g == IsleTileMapScript.Ground.AIRPORT_DOCK:
				return {"ok": false, "reason": "plaza", "label": "广场区不可摆放"}
			if tile_map.get_height(tx, tz) != base_lv:
				return {"ok": false, "reason": "uneven", "label": "地面高低不平"}
			if not tile_map.get_ramp_at(tx, tz).is_empty() or tile_map.is_bridge_cell(tx, tz):
				return {"ok": false, "reason": "infra", "label": "挡住桥坡通道"}
			var occ := tile_map.get_any_placement_at(tx, tz)
			if not occ.is_empty():
				var opid := String(occ.get("id", ""))
				if _edit_pid.is_empty() or opid != _edit_pid:
					return {"ok": false, "reason": "blocked", "label": "此处已有物件"}
	return {"ok": true, "reason": "", "label": ""}


func _revalidate() -> void:
	var res := _validate_cell(_cand_cell, _rot_deg)
	_cand_ok = bool(res.get("ok", false))
	_cand_reason = String(res.get("reason", ""))
	_cand_label = String(res.get("label", ""))
	_sync_ghost_tint_state(_cand_ok)


func _footprint_world_center() -> Vector3:
	var fp := _get_tile_footprint(_rot_deg)
	var wx := IsleTileMapScript.ORIGIN_X + (float(_cand_cell.x) + float(fp.x) * 0.5) * IsleTileMapScript.TILE_SIZE_M
	var wz := IsleTileMapScript.ORIGIN_Z + (float(_cand_cell.y) + float(fp.y) * 0.5) * IsleTileMapScript.TILE_SIZE_M
	var wy := tile_map.cell_surface_y(_cand_cell.x, _cand_cell.y) if (tile_map != null and tile_map.in_bounds(_cand_cell.x, _cand_cell.y)) else 0.0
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
	var sig := "%s|%s" % [_item_id, _variant]
	if _ghost_node == null or not is_instance_valid(_ghost_node) or _ghost_sig != sig:
		_clear_ghost()
		_ghost_node = IsleItemModelForgeScript.build_item_model(_item_id, db, catalog, _variant)
		_ghost_node.name = "OutdoorDecorGhost"
		_apply_preview_alpha_088(_ghost_node)
		host_parent.add_child(_ghost_node)
		_ghost_sig = sig
	_sync_ghost_tint_state(_cand_ok)
	var wc := _footprint_world_center()
	_ghost_node.position = Vector3(wc.x, wc.y + 0.02, wc.z)
	_ghost_node.rotation_degrees.y = float(_rot_deg)


func _apply_preview_alpha_088(node: Node) -> void:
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


func _rotate_candidate(delta_deg: int) -> void:
	_rot_deg = posmod(_rot_deg + delta_deg, 360)
	_revalidate()
	_sync_ghost_transform()
	ValleyPocketUiTheme.play_sfx("tab", self)
	queue_redraw()


func _try_commit() -> void:
	_revalidate()
	if not _cand_ok:
		_shake_t = 0.24
		ValleyPocketUiTheme.play_sfx("deny", self)
		queue_redraw()
		return
	if game != null:
		ValleyToyboxSfxScript.play("furniture_pop", game)
	ValleyPocketUiTheme.play_sfx("confirm", self)
	var cur_mode := _mode
	var s_idx := _slot_idx
	var pid := _edit_pid
	var cell := _cand_cell
	var rdeg := _rot_deg
	close_mode()
	if cur_mode == "place":
		commit_place_requested.emit(s_idx, cell, rdeg)
	elif cur_mode == "edit":
		commit_move_requested.emit(pid, cell, rdeg)


func _try_stow_or_cancel() -> void:
	if _mode == "edit" and not _edit_pid.is_empty():
		var pid := _edit_pid
		ValleyPocketUiTheme.play_sfx("tab", self)
		close_mode()
		stow_existing_requested.emit(pid)
	else:
		ValleyPocketUiTheme.play_sfx("tab", self)
		close_mode()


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


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_is_compact = (vs.x <= 760.0 or vs.y <= 480.0)
	var m := 8.0 if _is_compact else 16.0

	# Top-right compact close keycap (78x32 desktop)
	var close_w := 68.0 if _is_compact else 78.0
	var close_h := 28.0 if _is_compact else 32.0
	_top_close_r = Rect2(roundf(vs.x - m - close_w), roundf(m), close_w, close_h)

	# Floating 3-pill action tray: [放这] / [旋转] / [收回] (7px outer tray pad, 6px button gap)
	var wc := _footprint_world_center()
	var sc := _project_world(wc)
	var tray_pad := 5.0 if _is_compact else 7.0
	var btn_gap := 5.0 if _is_compact else 6.0
	var w_place := 62.0 if _is_compact else 74.0
	var w_rot := 62.0 if _is_compact else 74.0
	var w_stow := 62.0 if _is_compact else 74.0
	var bh := 26.0 if _is_compact else 30.0
	var cap_w := tray_pad * 2.0 + w_place + btn_gap + w_rot + btn_gap + w_stow
	var cap_h := bh + tray_pad * 2.0
	var cap_x := clampf(roundf(sc.x - cap_w * 0.5), m, vs.x - m - cap_w)
	var cap_y := clampf(roundf(sc.y + (26.0 if _is_compact else 36.0)), m + close_h + 6.0, vs.y - m - cap_h)
	_capsule_rect = Rect2(cap_x, cap_y, cap_w, cap_h)
	var by := cap_y + tray_pad
	_cap_place_r = Rect2(cap_x + tray_pad, by, w_place, bh)
	_cap_rot_r = Rect2(_cap_place_r.end.x + btn_gap, by, w_rot, bh)
	_cap_stow_r = Rect2(_cap_rot_r.end.x + btn_gap, by, w_stow, bh)


func _hits_chrome(mp: Vector2) -> bool:
	return (_capsule_rect.has_area() and _capsule_rect.has_point(mp)) or (_top_close_r.has_area() and _top_close_r.has_point(mp))


func _update_hover_from_screen(mp: Vector2) -> void:
	if player_controller == null or not player_controller.has_method("raycast_terrain_from_screen"):
		return
	var hit: Dictionary = player_controller.call("raycast_terrain_from_screen", mp) as Dictionary
	if not bool(hit.get("ok", false)):
		return
	var hp := hit["pos"] as Vector3
	var fp := _get_tile_footprint(_rot_deg)
	var cx := int(roundf((hp.x - IsleTileMapScript.ORIGIN_X) / IsleTileMapScript.TILE_SIZE_M - float(fp.x) * 0.5))
	var cz := int(roundf((hp.z - IsleTileMapScript.ORIGIN_Z) / IsleTileMapScript.TILE_SIZE_M - float(fp.y) * 0.5))
	var nc := Vector2i(clampi(cx, 0, IsleTileMapScript.WIDTH - fp.x), clampi(cz, 0, IsleTileMapScript.HEIGHT - fp.y))
	if nc != _cand_cell:
		_cand_cell = nc
		_revalidate()
		_sync_ghost_transform()
		queue_redraw()


func _collect_hit_rects() -> Dictionary:
	return {
		"close": _top_close_r,
		"place": _cap_place_r,
		"rot": _cap_rot_r,
		"stow": _cap_stow_r,
	}


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	_kstate.update(self, event, _collect_hit_rects())
	if event is InputEventMouseMotion:
		var mp := (event as InputEventMouseMotion).position
		if not _hits_chrome(mp):
			_update_hover_from_screen(mp)
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		var mp := mb.position
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_rotate_candidate(90)
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_rotate_candidate(-90)
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			close_mode()
			accept_event()
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if _top_close_r.has_point(mp):
			close_mode()
			accept_event()
			return
		if _capsule_rect.has_area() and _capsule_rect.has_point(mp):
			if _cap_place_r.has_point(mp):
				_try_commit()
			elif _cap_rot_r.has_point(mp):
				_rotate_candidate(90)
			elif _cap_stow_r.has_point(mp):
				_try_stow_or_cancel()
			accept_event()
			return
		# Click directly on island ground to confirm placement
		_update_hover_from_screen(mp)
		_try_commit()
		accept_event()


func _unhandled_input(event: InputEvent) -> void:
	if not is_open:
		return
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		var kc := (event as InputEventKey).keycode
		match kc:
			KEY_ESCAPE:
				close_mode()
				get_viewport().set_input_as_handled()
			KEY_R:
				_rotate_candidate(90)
				get_viewport().set_input_as_handled()
			KEY_X, KEY_BACKSPACE:
				_try_stow_or_cancel()
				get_viewport().set_input_as_handled()
			KEY_SPACE, KEY_ENTER:
				_try_commit()
				get_viewport().set_input_as_handled()
			KEY_W, KEY_UP:
				_cand_cell.y = maxi(0, _cand_cell.y - 1)
				_revalidate(); _sync_ghost_transform(); queue_redraw()
				get_viewport().set_input_as_handled()
			KEY_S, KEY_DOWN:
				_cand_cell.y = mini(IsleTileMapScript.HEIGHT - 1, _cand_cell.y + 1)
				_revalidate(); _sync_ghost_transform(); queue_redraw()
				get_viewport().set_input_as_handled()
			KEY_A, KEY_LEFT:
				_cand_cell.x = maxi(0, _cand_cell.x - 1)
				_revalidate(); _sync_ghost_transform(); queue_redraw()
				get_viewport().set_input_as_handled()
			KEY_D, KEY_RIGHT:
				_cand_cell.x = mini(IsleTileMapScript.WIDTH - 1, _cand_cell.x + 1)
				_revalidate(); _sync_ghost_transform(); queue_redraw()
				get_viewport().set_input_as_handled()


func _draw() -> void:
	if not is_open or tile_map == null or _item_id.is_empty():
		return
	_compute_layout()
	var f := M.get_body_font()
	if f == null:
		return

	var fp := _get_tile_footprint(_rot_deg)
	var ts := IsleTileMapScript.TILE_SIZE_M
	var ox := IsleTileMapScript.ORIGIN_X
	var oz := IsleTileMapScript.ORIGIN_Z
	var wy := tile_map.cell_surface_y(_cand_cell.x, _cand_cell.y) if tile_map.in_bounds(_cand_cell.x, _cand_cell.y) else 0.0
	var shake_px := sin(_shake_t * 52.0) * (_shake_t / 0.24) * 3.0 if _shake_t > 0.0 else 0.0
	var shake_v := Vector2(roundf(shake_px), 0.0)

	# 1. Local 2-tile warm-sand ruler grid around active footprint
	var x_min := maxi(0, _cand_cell.x - 2)
	var x_max := mini(IsleTileMapScript.WIDTH, _cand_cell.x + fp.x + 2)
	var z_min := maxi(0, _cand_cell.y - 2)
	var z_max := mini(IsleTileMapScript.HEIGHT, _cand_cell.y + fp.y + 2)
	var gy := wy + 0.04
	for gx in range(x_min, x_max + 1):
		var wx_g := ox + float(gx) * ts
		var p0 := _project_world(Vector3(wx_g, gy, oz + float(z_min) * ts))
		var p1 := _project_world(Vector3(wx_g, gy, oz + float(z_max) * ts))
		draw_line(p0, p1, Color(0.84, 0.78, 0.66, 0.34), 1.0)
	for gz in range(z_min, z_max + 1):
		var wz_g := oz + float(gz) * ts
		var p0 := _project_world(Vector3(ox + float(x_min) * ts, gy, wz_g))
		var p1 := _project_world(Vector3(ox + float(x_max) * ts, gy, wz_g))
		draw_line(p0, p1, Color(0.84, 0.78, 0.66, 0.34), 1.0)

	# 2. Mint / Coral-Red 2px trapezoidal footprint quad
	var x0 := ox + float(_cand_cell.x) * ts
	var z0 := oz + float(_cand_cell.y) * ts
	var x1 := ox + float(_cand_cell.x + fp.x) * ts
	var z1 := oz + float(_cand_cell.y + fp.y) * ts
	var y_fp := wy + 0.06
	var pts := PackedVector2Array([
		_project_world(Vector3(x0, y_fp, z0)) + shake_v,
		_project_world(Vector3(x1, y_fp, z0)) + shake_v,
		_project_world(Vector3(x1, y_fp, z1)) + shake_v,
		_project_world(Vector3(x0, y_fp, z1)) + shake_v,
	])
	var edge_c := M.COL_ON if _cand_ok else M.COL_DANGER
	draw_colored_polygon(pts, Color(edge_c.r, edge_c.g, edge_c.b, 0.22))
	for i in range(4):
		draw_line(pts[i], pts[(i + 1) % 4], edge_c, 2.0)

	# 3. Cozy rounded item name / conflict reason pill above ghost (24px tall, 14px side pad)
	var wc := _footprint_world_center()
	var top_pt := _project_world(Vector3(wc.x, y_fp + 1.25, wc.z)) + shake_v
	var item_nm := db.get_item_name(_item_id) if db != null else _item_id
	var pill_txt := item_nm if _cand_ok else (_cand_label if not _cand_label.is_empty() else "此处不可摆放")
	var pill_h := 24.0
	var pw := clampf(roundf(M.measure_text_px(pill_txt, 12) + 28.0), 48.0, size.x - 20.0)
	var clean_pill := M.fit_text_px(pill_txt, pw - 28.0, 12)
	var pr := Rect2(
		clampf(roundf(top_pt.x - pw * 0.5), 10.0, size.x - pw - 10.0),
		clampf(roundf(top_pt.y - 28.0), 10.0, _capsule_rect.position.y - pill_h - 6.0),
		pw,
		pill_h
	)
	var pill_bg := M.COL_SCREEN if _cand_ok else Color("#FDF1EA")
	var pill_bd := M.COL_LINE if _cand_ok else M.COL_DANGER
	M._draw_round_box(self, pr, pill_bg, pill_bd, 2, 10, M.COL_FLOAT_SHADOW, Vector2(0.0, 2.0), 4)
	M.draw_text(self, f, Vector2(pr.position.x + 14.0, M.text_baseline_y(pr.position.y, pr.size.y, 12)), clean_pill, HORIZONTAL_ALIGNMENT_CENTER, pr.size.x - 28.0, 12, M.COL_INK_DEEP if _cand_ok else M.COL_DANGER)

	# 4. Top-right quick Cancel keycap (78x32 desktop)
	M._draw_round_box(self, Rect2(_top_close_r.position + Vector2(0.0, 3.0), _top_close_r.size), M.COL_FLOAT_SHADOW, Color(0, 0, 0, 0), 0, 10)
	M.draw_icon_keycap(self, _top_close_r, "close", "取消", "normal", _kstate.is_pressed("close"), _kstate.is_hovered("close"))

	# 5. Floating 3-pill action tray: [放这] / [旋转] / [收回]
	if _capsule_rect.has_area():
		M.draw_chassis(self, _capsule_rect, true, M.COL_PANEL)
		M.draw_icon_keycap(self, _cap_place_r, "check", "放这", "coral" if _cand_ok else "locked", _cand_ok and _kstate.is_pressed("place"), _cand_ok and _kstate.is_hovered("place"))
		M.draw_icon_keycap(self, _cap_rot_r, "rotate_90", "旋转", "normal", _kstate.is_pressed("rot"), _kstate.is_hovered("rot"))
		M.draw_icon_keycap(self, _cap_stow_r, "package", "收回", "normal", _kstate.is_pressed("stow"), _kstate.is_hovered("stow"))
