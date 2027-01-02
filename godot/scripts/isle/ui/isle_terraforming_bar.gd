extends Control
class_name IsleTerraformingBar
## Cozy Rounded MaiBot Millennium Terrain Designer Floating Toolbar (Biome-Neutral):
## - True 3-tier pixel viewport sizing (`M.ui_tier`):
##     * TIER_DESKTOP (660x414+) & TIER_WIDE_SHORT (640x360): full labeled keycaps (`道路/材质/水域/悬崖/圆角/动工`)
##       positioned cleanly between bottom-left clock & bottom-right pockets (ZERO HUD overlap!)
##     * TIER_TINY (540x360): compact icon bar centered cleanly in the open gap between clock & pockets
## - Strict integer 30px swatch stride (zero 29.5 half-pixel), live hover tooltip capsule, real pixel
##   miniatures for custom ground designs, pixel chevron pagination, and full `M.KeycapState` hover/press!

const Strokes = preload("res://scripts/isle/activities/isle_terraform_strokes.gd")
const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleDesignsScript = preload("res://scripts/isle/activities/isle_designs.gd")
const IsleTownHallScript = preload("res://scripts/isle/facilities/isle_town_hall.gd")
const VoxelBlocks = preload("res://scripts/isle/world/isle_voxel_blocks.gd")

signal build_command(command: String)
signal mode_selected(mode_id: String)
signal path_kind_selected(path_kind: int, design_slot: int)
signal voxel_options_changed()
signal roof_cutaway_toggled()
signal apply_requested()
signal exit_requested()
signal permit_locked_clicked(label: String)

const PATH_SWATCHES: Array[Dictionary] = [
	{"kind": 0, "short": "草地", "name": "草地复原", "c1": "#6F9C4C", "c2": "#90B858", "permit": ""},
	{"kind": 1, "short": "土路", "name": "暖黄泥土路", "c1": "#B29B79", "c2": "#C8B08A", "permit": "permit_path_dirt"},
	{"kind": 2, "short": "深土", "name": "深褐耕土路", "c1": "#74543E", "c2": "#8C684E", "permit": "permit_path_dark_dirt"},
	{"kind": 3, "short": "沙路", "name": "细白细沙路", "c1": "#EAD8AE", "c2": "#F6E8C8", "permit": "permit_path_sand"},
	{"kind": 4, "short": "石板", "name": "青灰石板路", "c1": "#9E9A90", "c2": "#B8B4AA", "permit": "permit_path_arched_tile"},
	{"kind": 5, "short": "窑砖", "name": "暖红窑砖路", "c1": "#C17E64", "c2": "#D68C72", "permit": "permit_path_brick"},
	{"kind": 6, "short": "木板", "name": "雪松木栈道", "c1": "#BC8654", "c2": "#D4A06E", "permit": "permit_path_wood"},
	{"kind": 7, "short": "红陶", "name": "赤陶方砖路", "c1": "#CE865C", "c2": "#E4A076", "permit": "permit_path_terracotta"},
	{"kind": 8, "short": "自制", "name": "自制图案砖", "c1": "#8FD6A0", "c2": "#F08A5D", "permit": "permit_path_custom"},
]

var terraforming: Variant = null
var designs: Variant = null
var target_valid: bool = true
var is_active: bool = false

var _swatch_open: bool = false
var _swatch_vis_t: float = 0.0
var _swatch_proxy: Control = null
var _ui_tier: int = M.TIER_DESKTOP
var _is_compact: bool = false
var _show_labels: bool = true
var _labeled_keys: Dictionary = {}
const EXTRA := {"decor": ["sofa", "摆设"], "undo": ["undo", "撤销"], "redo": ["redo", "重做"]}
const HINTS := {"road": "道路", "mat": "材质色板", "water": "水陆", "cliff": "悬崖", "chamfer": "圆角", "voxel": "砌筑", "apply": "动工", "exit": "收工"}
const WATER_TOOLS := ["挖河", "造陆", "沙岸", "石岸", "挖海湖"]
const WATER_OPS := ["carve_freshwater", "reclaim_grass", "reclaim_shore", "reclaim_shore", "carve_sea"]
var _extra := {}
var _tools := {}
var _stock := ""
var _stock_display := ""
var _stock_op := ""
var _stock_ground_path := Vector2i.ZERO
var _pocket_id := 0
var _home_id := 0
var _pocket_revision := -1
var _storage_revision := -1
var _pocket_counts := {}
var _storage_counts := {}
var pocket_scans := 0
var storage_scans := 0
var _hover_chip_layer: Control
var _bar_rect: Rect2 = Rect2()
var _btn_road: Rect2 = Rect2()
var _btn_mat: Rect2 = Rect2()
var _btn_water: Rect2 = Rect2()
var _btn_cliff: Rect2 = Rect2()
var _btn_chamfer: Rect2 = Rect2()
var _btn_voxel: Rect2 = Rect2()
var _btn_apply: Rect2 = Rect2()
var _btn_exit: Rect2 = Rect2()
var _vox_tab_panel: Rect2 = Rect2()
var _vox_tab_rects: Array[Dictionary] = []
var _vox_shape_panel: Rect2 = Rect2()
var _vox_mat_panel: Rect2 = Rect2()
var _vox_shape_rects: Array[Dictionary] = []
var _vox_mat_rects: Array[Dictionary] = []
var _vox_stamp_rects: Array[Dictionary] = []
var _btn_vox_mode: Rect2 = Rect2()
var _btn_vox_rot: Rect2 = Rect2()
var _btn_vox_stamp_sample: Rect2 = Rect2()
var _btn_vox_stamp_apply: Rect2 = Rect2()
var _btn_vox_cutaway: Rect2 = Rect2()
var roof_cutaway_active: bool = false
var _hover_vox_tip: String = ""
var _swatch_pop_rect: Rect2 = Rect2()
var _swatch_rects: Array[Dictionary] = []
var _custom_slot_rects: Array[Dictionary] = []
var _design_page: int = 0
var _design_total_pages: int = 1
var _btn_design_prev: Rect2 = Rect2()
var _btn_design_next: Rect2 = Rect2()
var _hover_swatch_name: String = ""
var _kstate: M.KeycapState = M.KeycapState.new()
var _design_thumb_cache: Dictionary = {} # design_key -> ImageTexture
var _layout_sig: String = ""
const _MAX_DESIGN_THUMB_CACHE := 64


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_process(false)
	_swatch_proxy = Control.new()
	_swatch_proxy.name = "SwatchPopoverProxy"
	_swatch_proxy.visible = false
	_swatch_proxy.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_swatch_proxy.set_anchors_preset(Control.PRESET_FULL_RECT)
	_swatch_proxy.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_swatch_proxy.draw.connect(_draw_swatch_proxy)
	add_child(_swatch_proxy)
	_hover_chip_layer = Control.new()
	_hover_chip_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hover_chip_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hover_chip_layer.z_index = 2
	_hover_chip_layer.draw.connect(_draw_chip)
	add_child(_hover_chip_layer)
	resized.connect(_on_resized)


static func _homes_cache_sig(home_or_homes: Variant) -> Vector2i:
	if home_or_homes == null:
		return Vector2i(0, -1)
	if not (home_or_homes is Array):
		return Vector2i(home_or_homes.get_instance_id(), int(home_or_homes.storage_revision))
	var arr := home_or_homes as Array
	var id_sig: int = (arr.size() * 97 + 13) & 0x7FFFFFFF
	var rev_sig: int = 17
	for h_v in arr:
		if h_v == null:
			continue
		id_sig = ((id_sig * 31) + (int(h_v.get_instance_id()) & 0x7FFFFFFF)) & 0x7FFFFFFF
		rev_sig = ((rev_sig * 31) + int(h_v.get("storage_revision"))) & 0x7FFFFFFF
	return Vector2i(id_sig, rev_sig)


func sync_stock(pockets: IslePockets, home: Variant, op: String, ground: int, path: int) -> void:
	if not is_active:
		return
	var selection := Vector2i(ground, path)
	var changed := op != _stock_op or selection != _stock_ground_path
	var h_sig := _homes_cache_sig(home)
	var read_bag := changed or _pocket_id != pockets.get_instance_id() or _pocket_revision != pockets.stock_revision
	var read_store := changed or _home_id != h_sig.x or _storage_revision != h_sig.y
	if not read_bag and not read_store:
		return
	_stock_op = op
	_stock_ground_path = selection
	var costs := Strokes.cost(op, ground, path)
	if read_bag:
		_pocket_id = pockets.get_instance_id()
		_pocket_revision = pockets.stock_revision
		_pocket_counts = Strokes.Ledger.count_available(pockets.slots, costs, pockets.equipped_slot)
		pocket_scans += int(not costs.is_empty())
	if read_store:
		_home_id = h_sig.x
		_storage_revision = h_sig.y
		_storage_counts = Strokes.Ledger.count_available_homes(home, costs)
		storage_scans += int(not costs.is_empty())
	var labels := PackedStringArray()
	var disp_labels := PackedStringArray()
	for id: String in costs:
		var item_nm := pockets.db.get_item_name(id)
		var cost_n := int(costs[id])
		var avail_n := int(_pocket_counts[id]) + int(_storage_counts.get(id, 0))
		labels.append("%s ×%d / %d" % [item_nm, cost_n, avail_n])
		disp_labels.append("%s %d / %d" % [item_nm, avail_n, cost_n])
	var raw_s := "口袋+仓  " + "   ".join(labels) if not labels.is_empty() else ""
	var disp_s := "口袋+仓库  " + "   ".join(disp_labels) if not disp_labels.is_empty() else ""
	set_stock(raw_s, disp_s)


func sync_stock_dict(pockets: IslePockets, home: Variant, costs: Dictionary, prefix: String = "") -> void:
	if not is_active:
		return
	if costs.is_empty():
		set_stock(prefix)
		return
	var p_cnt := Strokes.Ledger.count_available(pockets.slots, costs, pockets.equipped_slot)
	var s_cnt := Strokes.Ledger.count_available_homes(home, costs)
	var labels := PackedStringArray()
	var disp_labels := PackedStringArray()
	for id: String in costs:
		var item_nm := pockets.db.get_item_name(id)
		var cost_n := int(costs[id])
		var avail_n := int(p_cnt.get(id, 0)) + int(s_cnt.get(id, 0))
		labels.append("%s ×%d/%d" % [item_nm, cost_n, avail_n])
		disp_labels.append("%s %d / %d" % [item_nm, avail_n, cost_n])
	var pfx := (prefix + " ") if not prefix.is_empty() else ""
	set_stock(pfx + "  ".join(labels), pfx + "  ".join(disp_labels))


func set_stock(label: String, display_override: String = "") -> void:
	var next_disp := label if display_override.is_empty() else display_override
	if label != _stock or next_disp != _stock_display:
		_stock = label
		_stock_display = next_disp
		queue_redraw()


func get_stock_display_text() -> String:
	return _stock_display


func set_roof_cutaway_active(active: bool) -> void:
	if roof_cutaway_active != active:
		roof_cutaway_active = active
		queue_redraw()


func _draw_chip() -> void:
	var key := _kstate.hover_id
	if _labeled_keys.has(key) and key not in ["road", "mat"]:
		return
	var tip := String(EXTRA[key][1]) if EXTRA.has(key) else String(HINTS.get(key, ""))
	if tip.is_empty():
		return
	var btn: Rect2 = _collect_hit_rects()[key]
	var y := _bar_rect.position.y - 26 if _tools.is_empty() else _bar_rect.position.y - 56
	if _active_mode() == "voxel" and _vox_tab_panel.has_area():
		y = _vox_tab_panel.position.y - 26
	elif _active_mode() == "voxel" and _vox_mat_panel.has_area():
		y = _vox_mat_panel.position.y - 26
	M.draw_badge_pill(_hover_chip_layer, Rect2(clampf(btn.get_center().x - 38, 2, size.x - 78), y, 76, 21), "", tip, M.COL_PANEL, M.COL_LINE, M.COL_INK_DEEP)


static func _toybox_pop(t: float, c1: float = 2.05) -> float:
	var u := clampf(t, 0.0, 1.0)
	var c3 := c1 + 1.0
	var x := u - 1.0
	return 1.0 + c3 * x * x * x + c1 * x * x


static func _is_reduced_motion() -> bool:
	return IsleMotionScript.is_reduced_motion()


func _on_resized() -> void:
	_compute_layout()
	if _swatch_proxy != null and is_instance_valid(_swatch_proxy) and _swatch_proxy.visible:
		_swatch_proxy.queue_redraw()


func _queue_redraw_all() -> void:
	queue_redraw()
	if _swatch_proxy != null and is_instance_valid(_swatch_proxy) and _swatch_proxy.visible:
		_swatch_proxy.queue_redraw()


func _sync_swatch_proxy() -> void:
	if _swatch_proxy == null or not is_instance_valid(_swatch_proxy):
		return
	var show_p := (_swatch_vis_t > 0.02) and is_active and visible
	_swatch_proxy.visible = show_p
	if show_p:
		_swatch_proxy.modulate.a = clampf(IsleMotionScript.ease_out_ui(_swatch_vis_t), 0.0, 1.0)
		_swatch_proxy.queue_redraw()
	else:
		_swatch_proxy.modulate.a = 0.0


func _set_swatch_open(open_now: bool) -> void:
	_swatch_open = open_now
	_hover_swatch_name = ""
	if DisplayServer.get_name() == "headless":
		_swatch_vis_t = 1.0 if open_now else 0.0
		set_process(false)
	else:
		set_process(true)
	_sync_swatch_proxy()
	queue_redraw()


func _process(delta: float) -> void:
	if not is_active or not visible:
		_swatch_vis_t = 0.0
		_sync_swatch_proxy()
		set_process(false)
		return
	var target_t := 1.0 if _swatch_open else 0.0
	if DisplayServer.get_name() == "headless":
		_swatch_vis_t = target_t
		_sync_swatch_proxy()
		set_process(false)
		return
	var dur := IsleMotionScript.SWATCH_POPOVER_DUR_S if _swatch_open else 0.105
	_swatch_vis_t = move_toward(_swatch_vis_t, target_t, delta / dur)
	if is_equal_approx(_swatch_vis_t, target_t):
		_swatch_vis_t = target_t
		_sync_swatch_proxy()
		set_process(false)
		return
	_sync_swatch_proxy()


func setup(p_terraforming: Variant, p_designs: Variant = null) -> void:
	terraforming = p_terraforming
	if p_designs != null:
		designs = p_designs


func _resolve_ui_root() -> Node:
	var par := get_parent()
	while par != null:
		if par.has_method("is_any_modal_open"):
			return par
		par = par.get_parent()
	return null


func _is_blocked_by_modal() -> bool:
	var par := _resolve_ui_root()
	if par != null:
		if par.has_method("is_any_modal_open") and bool(par.call("is_any_modal_open")):
			return true
		var dlg: Variant = par.get("dialogue")
		if dlg != null and bool(dlg.get("is_open")):
			return true
	return false


func _collect_hit_rects() -> Dictionary:
	var hits: Dictionary = {
		"road": _btn_road,
		"mat": _btn_mat,
		"water": _btn_water,
		"cliff": _btn_cliff,
		"chamfer": _btn_chamfer,
		"voxel": _btn_voxel,
		"apply": _btn_apply,
		"exit": _btn_exit,
	}
	hits.merge(_extra)
	hits.merge(_tools)
	if _active_mode() == "voxel":
		for i in range(_vox_tab_rects.size()):
			hits["vt_%d" % i] = _vox_tab_rects[i]["rect"] as Rect2
		for i in range(_vox_shape_rects.size()):
			hits["vs_%d" % i] = _vox_shape_rects[i]["rect"] as Rect2
		for i in range(_vox_mat_rects.size()):
			hits["vm_%d" % i] = _vox_mat_rects[i]["rect"] as Rect2
		for i in range(_vox_stamp_rects.size()):
			hits["vst_%d" % i] = _vox_stamp_rects[i]["rect"] as Rect2
		if _btn_vox_mode.has_area():
			hits["vox_mode"] = _btn_vox_mode
		if _btn_vox_rot.has_area():
			hits["vox_rot"] = _btn_vox_rot
		if _btn_vox_stamp_sample.has_area():
			hits["vox_stamp_sample"] = _btn_vox_stamp_sample
		if _btn_vox_stamp_apply.has_area():
			hits["vox_stamp_apply"] = _btn_vox_stamp_apply
		if _btn_vox_cutaway.has_area():
			hits["vox_cutaway"] = _btn_vox_cutaway
	if _swatch_open:
		if _btn_design_prev.has_area():
			hits["d_prev"] = _btn_design_prev
		if _btn_design_next.has_area():
			hits["d_next"] = _btn_design_next
		for i in range(_swatch_rects.size()):
			hits["sw_%d" % i] = _swatch_rects[i]["rect"] as Rect2
		for i in range(_custom_slot_rects.size()):
			hits["ds_%d" % i] = _custom_slot_rects[i]["rect"] as Rect2
	return hits


func _input(event: InputEvent) -> void:
	if not is_active or not visible or _is_blocked_by_modal():
		return
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		var mp := mm.position
		var k_changed := _kstate.update(self, mm, _collect_hit_rects())
		if k_changed:
			_hover_chip_layer.queue_redraw()
		var next_tip := ""
		if _swatch_open:
			for sw in _swatch_rects:
				if (sw["rect"] as Rect2).has_point(mp):
					var perm := String(sw["permit"])
					next_tip = String(sw["name"]) if (perm.is_empty() or _has_permit(perm)) else ("%s（需许可）" % String(sw["name"]))
					break
			if next_tip.is_empty():
				for ds in _custom_slot_rects:
					if (ds["rect"] as Rect2).has_point(mp):
						next_tip = String((ds["slot"] as Dictionary).get("name", "自制图案"))
						break
		var next_vtip := ""
		if _active_mode() == "voxel":
			for vm in _vox_mat_rects:
				if (vm["rect"] as Rect2).has_point(mp):
					next_vtip = String(vm["name"])
					break
			if next_vtip.is_empty():
				for vs_d in _vox_shape_rects:
					if (vs_d["rect"] as Rect2).has_point(mp):
						next_vtip = String(vs_d["name"])
						break
			if next_vtip.is_empty():
				if _btn_vox_cutaway.has_area() and _btn_vox_cutaway.has_point(mp):
					next_vtip = "透视屋顶：开" if roof_cutaway_active else "透视屋顶"
				elif _btn_vox_rot.has_area() and _btn_vox_rot.has_point(mp):
					var rq_tip := _voxel_rot_q() & 3
					next_vtip = "旋转朝向" if rq_tip == 0 else ("旋转朝向 · %d" % (rq_tip * 90))
		if next_tip != _hover_swatch_name or next_vtip != _hover_vox_tip:
			_hover_swatch_name = next_tip
			_hover_vox_tip = next_vtip
			_queue_redraw_all()
		elif k_changed and _swatch_proxy != null and is_instance_valid(_swatch_proxy) and _swatch_proxy.visible:
			_swatch_proxy.queue_redraw()
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		var mp := mb.position
		var k_changed := _kstate.update(self, mb, _collect_hit_rects())
		if k_changed and _swatch_proxy != null and is_instance_valid(_swatch_proxy) and _swatch_proxy.visible:
			_swatch_proxy.queue_redraw()
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			if hit_test_point(mp):
				if handle_click(mp):
					var vp := get_viewport()
					if vp != null:
						vp.set_input_as_handled()
			elif _swatch_open:
				_set_swatch_open(false)


func set_bar_state(active: bool, target_ok: bool, immediate: bool = false) -> void:
	var prev_valid := target_valid
	target_valid = target_ok
	if active != is_active:
		set_bar_active(active, immediate)
	elif active and prev_valid != target_ok:
		queue_redraw()


func set_bar_active(active: bool, immediate: bool = false) -> void:
	if active == is_active:
		return
	is_active = active
	_pocket_revision = -1
	_storage_revision = -1
	_swatch_open = false
	_swatch_vis_t = 0.0
	_hover_swatch_name = ""
	_layout_sig = ""
	_kstate.reset(self)
	set_process(false)
	_sync_swatch_proxy()
	var use_imm := (
		immediate
		or DisplayServer.get_name() == "headless"
		or (active and IsleMotionScript.force_immediate_open)
		or (not active and IsleMotionScript.force_immediate_close)
	)
	if active:
		visible = true
		_compute_layout()
		if use_imm:
			IsleMotionScript.cancel_motion(self, true, false)
			modulate.a = 1.0
			position.y = 0.0
		else:
			IsleMotionScript.animate_modal_open(self, IsleMotionScript.TERRAFORM_BAR_IN_DUR_S)
		queue_redraw()
	else:
		_design_thumb_cache.clear()
		if use_imm:
			IsleMotionScript.cancel_motion(self, true, false)
			visible = false
			modulate.a = 1.0
			position.y = 0.0
		else:
			IsleMotionScript.animate_modal_close(self, Callable(), IsleMotionScript.TERRAFORM_BAR_OUT_DUR_S)


func get_panel_rect() -> Rect2:
	_compute_layout()
	return _bar_rect


func get_obstacle_rects() -> Array[Rect2]:
	var out: Array[Rect2] = []
	if not is_active or not visible:
		return out
	_compute_layout()
	if _bar_rect.has_area():
		out.append(_bar_rect)
	for rect: Rect2 in _tools.values():
		out.append(rect)
	if _active_mode() == "voxel":
		if _vox_shape_panel.has_area():
			out.append(_vox_shape_panel)
		if _vox_mat_panel.has_area():
			out.append(_vox_mat_panel)
		if _vox_tab_panel.has_area():
			out.append(_vox_tab_panel)
	if _swatch_open and _swatch_pop_rect.has_area():
		out.append(_swatch_pop_rect)
		if not _hover_swatch_name.is_empty():
			var tw_t := roundf(M.measure_text_px(_hover_swatch_name, 12) + 22.0)
			out.append(Rect2(roundf(_swatch_pop_rect.position.x + (_swatch_pop_rect.size.x - tw_t) * 0.5), _swatch_pop_rect.position.y - 24.0, tw_t, 20.0))
	return out


func get_button_rect(btn_id: String) -> Rect2:
	_compute_layout()
	if _extra.has(btn_id):
		return _extra[btn_id]
	if _tools.has(btn_id):
		return _tools[btn_id]
	match btn_id:
		"road": return _btn_road
		"mat": return _btn_mat
		"water": return _btn_water
		"cliff": return _btn_cliff
		"chamfer": return _btn_chamfer
		"voxel": return _btn_voxel
		"apply": return _btn_apply
		"exit": return _btn_exit
		"vox_mode": return _btn_vox_mode
		"vox_rot": return _btn_vox_rot
		"vox_stamp_sample": return _btn_vox_stamp_sample
		"vox_stamp_apply": return _btn_vox_stamp_apply
		"vox_cutaway": return _btn_vox_cutaway
		"design_prev": return _btn_design_prev
		"design_next": return _btn_design_next
	if btn_id.begins_with("vox_tab_"):
		var tid := btn_id.trim_prefix("vox_tab_")
		for vt_d in _vox_tab_rects:
			if String(vt_d["id"]) == tid:
				return vt_d["rect"] as Rect2
	if btn_id.begins_with("vox_stamp_"):
		var st_i := int(btn_id.trim_prefix("vox_stamp_"))
		for vst_d in _vox_stamp_rects:
			if int(vst_d["slot"]) == st_i:
				return vst_d["rect"] as Rect2
	if btn_id.begins_with("vox_shape_"):
		var s_id := int(btn_id.trim_prefix("vox_shape_"))
		for vs_d in _vox_shape_rects:
			if int(vs_d["id"]) == s_id:
				return vs_d["rect"] as Rect2
	if btn_id.begins_with("vox_mat_"):
		var m_id := int(btn_id.trim_prefix("vox_mat_"))
		for vm_d in _vox_mat_rects:
			if int(vm_d["id"]) == m_id:
				return vm_d["rect"] as Rect2
	if btn_id.begins_with("swatch_"):
		var k_i := int(btn_id.trim_prefix("swatch_"))
		for sw in _swatch_rects:
			if int(sw["kind"]) == k_i:
				return sw["rect"] as Rect2
	if btn_id.begins_with("design_slot_"):
		var s_i := int(btn_id.trim_prefix("design_slot_"))
		for ds in _custom_slot_rects:
			if int(ds["slot_idx"]) == s_i:
				return ds["rect"] as Rect2
	return Rect2()


func get_layout_audit() -> Dictionary:
	_compute_layout()
	var vp := Rect2(Vector2.ZERO, size)
	var rects: Array[Rect2] = [_bar_rect, _btn_road, _btn_mat, _btn_water, _btn_cliff, _btn_chamfer, _btn_voxel, _btn_apply, _btn_exit]
	for er: Rect2 in _extra.values():
		rects.append(er)
	if _active_mode() == "voxel":
		if _vox_tab_panel.has_area():
			rects.append(_vox_tab_panel)
		for vt_d in _vox_tab_rects:
			rects.append(vt_d["rect"] as Rect2)
		if _vox_shape_panel.has_area():
			rects.append(_vox_shape_panel)
		if _vox_mat_panel.has_area():
			rects.append(_vox_mat_panel)
		if _btn_vox_mode.has_area():
			rects.append(_btn_vox_mode)
		if _btn_vox_rot.has_area():
			rects.append(_btn_vox_rot)
		if _btn_vox_stamp_sample.has_area():
			rects.append(_btn_vox_stamp_sample)
		if _btn_vox_stamp_apply.has_area():
			rects.append(_btn_vox_stamp_apply)
		if _btn_vox_cutaway.has_area():
			rects.append(_btn_vox_cutaway)
		for vs_d in _vox_shape_rects:
			rects.append(vs_d["rect"] as Rect2)
		for vm_d in _vox_mat_rects:
			rects.append(vm_d["rect"] as Rect2)
		for vst_d in _vox_stamp_rects:
			rects.append(vst_d["rect"] as Rect2)
	if _swatch_open:
		rects.append(_swatch_pop_rect)
		for sw in _swatch_rects:
			rects.append(sw["rect"] as Rect2)
		for ds in _custom_slot_rects:
			rects.append(ds["rect"] as Rect2)
		if _btn_design_prev.size.x > 0.0:
			rects.append(_btn_design_prev)
		if _btn_design_next.size.x > 0.0:
			rects.append(_btn_design_next)
	var overflow := 0
	for r in rects:
		if r.position.x < -0.5 or r.position.y < -0.5 or r.end.x > vp.end.x + 0.5 or r.end.y > vp.end.y + 0.5:
			overflow += 1
	return {
		"compact": _is_compact,
		"overflow": overflow,
		"bar_rect": _bar_rect,
		"swatch_rect": _swatch_pop_rect,
		"swatch_count": _swatch_rects.size(),
		"design_slot_count": _custom_slot_rects.size(),
	}


func hit_test_point(pt: Vector2) -> bool:
	if not is_active or not visible:
		return false
	_compute_layout()
	for rect: Rect2 in _tools.values():
		if rect.has_point(pt):
			return true
	if _active_mode() == "voxel":
		if _vox_shape_panel.has_point(pt) or _vox_mat_panel.has_point(pt) or _vox_tab_panel.has_point(pt):
			return true
	if _bar_rect.has_point(pt):
		return true
	if _swatch_open and _swatch_pop_rect.has_point(pt):
		return true
	return false


func _tool_index() -> int:
	if _active_mode() == "cliff":
		return 0 if terraforming.cliff_raise else 1
	if terraforming.water_op == "reclaim_shore":
		return 3 if terraforming.shore_kind == IsleTileMapScript.Ground.ROCK_SHORE else 2
	return WATER_OPS.find(terraforming.water_op)


func handle_click(mp: Vector2) -> bool:
	if not is_active or not visible:
		return false
	_compute_layout()
	for key: String in _extra:
		if _extra[key].has_point(mp):
			_set_swatch_open(false)
			build_command.emit(key)
			return true
	for key: String in _tools:
		if _tools[key].has_point(mp):
			var index := _tools.keys().find(key)
			if _active_mode() == "cliff":
				terraforming.cliff_raise = index == 0
			else:
				terraforming.water_op = WATER_OPS[index]
				terraforming.shore_kind = IsleTileMapScript.Ground.ROCK_SHORE if index == 3 else IsleTileMapScript.Ground.BEACH
			queue_redraw()
			return true
	if _active_mode() == "voxel":
		if _btn_vox_cutaway.has_area() and _btn_vox_cutaway.has_point(mp):
			roof_cutaway_toggled.emit()
			ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw()
			return true
		for vt_d in _vox_tab_rects:
			if (vt_d["rect"] as Rect2).has_point(mp):
				if terraforming != null:
					terraforming.set_voxel_subtab(String(vt_d["id"]))
				_layout_sig = ""
				voxel_options_changed.emit()
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw()
				return true
		for vst_d in _vox_stamp_rects:
			if (vst_d["rect"] as Rect2).has_point(mp):
				if terraforming != null:
					terraforming.set_voxel_stamp_slot(int(vst_d["slot"]))
				voxel_options_changed.emit()
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw()
				return true
		if _btn_vox_stamp_sample.has_area() and _btn_vox_stamp_sample.has_point(mp):
			if terraforming != null:
				terraforming.set_voxel_stamp_sampling(not bool(terraforming.get("voxel_stamp_sampling")))
			voxel_options_changed.emit()
			ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw()
			return true
		if _btn_vox_stamp_apply.has_area() and _btn_vox_stamp_apply.has_point(mp):
			if terraforming != null:
				terraforming.set_voxel_stamp_sampling(false)
			voxel_options_changed.emit()
			ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw()
			return true
		for vs_d in _vox_shape_rects:
			if (vs_d["rect"] as Rect2).has_point(mp):
				if terraforming != null:
					terraforming.set_voxel_shape(int(vs_d["id"]))
				voxel_options_changed.emit()
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw()
				return true
		for vm_d in _vox_mat_rects:
			if (vm_d["rect"] as Rect2).has_point(mp):
				if terraforming != null:
					terraforming.set_voxel_material(int(vm_d["id"]))
				voxel_options_changed.emit()
				ValleyPocketUiTheme.play_sfx("confirm", self)
				queue_redraw()
				return true
		if _btn_vox_mode.has_area() and _btn_vox_mode.has_point(mp):
			if terraforming != null:
				terraforming.set_voxel_remove_mode(not bool(terraforming.get("voxel_remove_mode")))
			voxel_options_changed.emit()
			ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw()
			return true
		if _btn_vox_rot.has_area() and _btn_vox_rot.has_point(mp):
			if terraforming != null:
				terraforming.rotate_voxel(1)
			voxel_options_changed.emit()
			ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw()
			return true
	if _swatch_open:
		if _btn_design_prev.size.x > 0.0 and _btn_design_prev.has_point(mp):
			if _design_page > 0:
				_design_page -= 1
				ValleyPocketUiTheme.play_sfx("tab", self)
				_queue_redraw_all()
			return true
		if _btn_design_next.size.x > 0.0 and _btn_design_next.has_point(mp):
			if _design_page + 1 < _design_total_pages:
				_design_page += 1
				ValleyPocketUiTheme.play_sfx("tab", self)
				_queue_redraw_all()
			return true
		for ds in _custom_slot_rects:
			if (ds["rect"] as Rect2).has_point(mp):
				if _has_permit("permit_path_custom"):
					var slot_i := int(ds["slot_idx"])
					path_kind_selected.emit(IsleTileMapScript.PathKind.CUSTOM, slot_i)
					_set_swatch_open(false)
					ValleyPocketUiTheme.play_sfx("confirm", self)
				else:
					ValleyPocketUiTheme.play_sfx("cancel", self)
					permit_locked_clicked.emit("自制图案砖")
				return true
		for sw in _swatch_rects:
			if (sw["rect"] as Rect2).has_point(mp):
				var pk := int(sw["kind"])
				var perm := String(sw["permit"])
				if perm.is_empty() or _has_permit(perm):
					var cur_slot := _selected_design_slot()
					path_kind_selected.emit(pk, cur_slot)
					if pk != IsleTileMapScript.PathKind.CUSTOM or _get_design_slots().size() <= 1:
						_set_swatch_open(false)
					else:
						_queue_redraw_all()
					ValleyPocketUiTheme.play_sfx("confirm", self)
				else:
					ValleyPocketUiTheme.play_sfx("cancel", self)
					permit_locked_clicked.emit(String(sw.get("name", "此路面材质")))
				return true
		if not _bar_rect.has_point(mp):
			_set_swatch_open(false)
			return false

	if not _bar_rect.has_point(mp):
		return false
	if _btn_exit.has_point(mp):
		ValleyPocketUiTheme.play_sfx("close", self)
		exit_requested.emit()
		return true
	if _btn_road.has_point(mp):
		if _designer_unlocked():
			mode_selected.emit("path")
			ValleyPocketUiTheme.play_sfx("tab", self)
			_queue_redraw_all()
		else:
			ValleyPocketUiTheme.play_sfx("cancel", self)
			permit_locked_clicked.emit("铺路改造")
		return true
	if _btn_mat.has_point(mp):
		if _active_mode() == "path":
			_set_swatch_open(not _swatch_open)
			ValleyPocketUiTheme.play_sfx("tab", self)
		elif _active_mode() == "voxel" and terraforming != null:
			var next_m := (int(terraforming.get("voxel_mat_id")) % VoxelBlocks.MAT_COUNT) + 1
			terraforming.set_voxel_material(next_m)
			voxel_options_changed.emit()
			ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw()
		return true
	if _btn_water.has_point(mp):
		if _designer_unlocked() and _has_permit("permit_waterscaping"):
			_set_swatch_open(false)
			if terraforming.water_op == "water":
				terraforming.water_op = "carve_freshwater"
			mode_selected.emit("water")
			ValleyPocketUiTheme.play_sfx("tab", self)
		else:
			ValleyPocketUiTheme.play_sfx("cancel", self)
			permit_locked_clicked.emit("水域改造")
		return true
	if _btn_cliff.has_point(mp):
		if _designer_unlocked() and _has_permit("permit_cliff"):
			_set_swatch_open(false)
			mode_selected.emit("cliff")
			ValleyPocketUiTheme.play_sfx("tab", self)
		else:
			ValleyPocketUiTheme.play_sfx("cancel", self)
			permit_locked_clicked.emit("悬崖改造")
		return true
	if _btn_chamfer.has_point(mp):
		if _designer_unlocked() and (_has_permit("permit_cliff") or _has_permit("permit_waterscaping")):
			_set_swatch_open(false)
			mode_selected.emit("chamfer")
			ValleyPocketUiTheme.play_sfx("tab", self)
		else:
			ValleyPocketUiTheme.play_sfx("cancel", self)
			permit_locked_clicked.emit("圆角修边")
		return true
	if _btn_voxel.has_point(mp):
		_set_swatch_open(false)
		mode_selected.emit("voxel")
		ValleyPocketUiTheme.play_sfx("tab", self)
		_queue_redraw_all()
		return true
	if _btn_apply.has_point(mp):
		if target_valid:
			ValleyPocketUiTheme.play_sfx("confirm", self)
			apply_requested.emit()
		else:
			ValleyPocketUiTheme.play_sfx("cancel", self)
		return true
	return true


func _active_mode() -> String:
	return String(terraforming.get("active_mode")) if terraforming != null else "path"


func _selected_path_kind() -> int:
	return int(terraforming.get("selected_path_kind")) if terraforming != null else 1


func _selected_design_slot() -> int:
	return int(terraforming.get("selected_design_slot")) if terraforming != null else 0


func _get_design_slots() -> Array:
	if designs == null:
		return []
	var arr: Variant = designs.get("slots")
	return arr as Array if (arr is Array) else []


func _designer_unlocked() -> bool:
	if terraforming == null:
		return true
	return bool(terraforming.get("designer_unlocked_cached"))


func _voxel_mat_id() -> int:
	return clampi(int(terraforming.get("voxel_mat_id")), 1, VoxelBlocks.MAT_COUNT) if terraforming != null else 1


func _voxel_shape_id() -> int:
	return clampi(int(terraforming.get("voxel_shape_id")), 0, VoxelBlocks.SHAPE_COUNT - 1) if terraforming != null else 0


func _voxel_rot_q() -> int:
	if terraforming == null:
		return 0
	if _voxel_subtab() == "stamp":
		return int(terraforming.get("voxel_stamp_rot")) & 3
	return int(terraforming.get("voxel_rot_q")) & 3


func _voxel_remove_mode() -> bool:
	return bool(terraforming.get("voxel_remove_mode")) if terraforming != null else false


func _voxel_subtab() -> String:
	if terraforming == null:
		return "basic"
	var st := String(terraforming.get("voxel_subtab"))
	return st if st in ["basic", "func", "stamp"] else "basic"


func _voxel_stamp_slot() -> int:
	return clampi(int(terraforming.get("voxel_stamp_slot")), 0, VoxelBlocks.MAX_STAMP_SLOTS - 1) if terraforming != null else 0


func _voxel_stamp_sampling() -> bool:
	return bool(terraforming.get("voxel_stamp_sampling")) if terraforming != null else false


func _has_permit(pid: String) -> bool:
	if pid.is_empty():
		return true
	if terraforming != null and terraforming.has_method("has_permit"):
		return bool(terraforming.call("has_permit", pid))
	return false


func _swatch_for_kind(pk: int) -> Dictionary:
	for sw in PATH_SWATCHES:
		if int(sw["kind"]) == pk:
			return sw
	return PATH_SWATCHES[0]


func _get_design_thumb(sd: Dictionary) -> ImageTexture:
	var kind_s := String(sd.get("kind", "s16"))
	var px_hex := String(sd.get("px", ""))
	var ck := "%s|%s|%d|%d" % [kind_s, String(sd.get("id", "")), px_hex.length(), px_hex.hash()]
	if _design_thumb_cache.has(ck):
		return _design_thumb_cache[ck] as ImageTexture
	var dim := 32 if kind_s == "p32" else 16
	var px_arr := IsleDesignsScript.hex_to_px_arr(px_hex, dim)
	var pal := IsleTownHallScript.FLAG_PALETTE_HEX
	var img := Image.create_empty(16, 16, false, Image.FORMAT_RGBA8)
	var ds := dim / 16
	for y in range(16):
		for x in range(16):
			var ci := clampi(int(px_arr[(y * ds) * dim + (x * ds)]) if ((y * ds) * dim + (x * ds)) < px_arr.size() else 0, 0, 15)
			img.set_pixel(x, y, Color(pal[ci]))
	var tex := ImageTexture.create_from_image(img)
	if _design_thumb_cache.size() >= _MAX_DESIGN_THUMB_CACHE:
		_design_thumb_cache.clear()
	_design_thumb_cache[ck] = tex
	return tex


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	var slots_arr := _get_design_slots()
	var show_custom_row := _has_permit("permit_path_custom") and (_selected_path_kind() == IsleTileMapScript.PathKind.CUSTOM) and not slots_arr.is_empty()
	var next_sig := "%d|%d|%d|%d|%d" % [int(vs.x), int(vs.y), 1 if show_custom_row else 0, _design_page, slots_arr.size()]
	next_sig += _active_mode() + "|" + _voxel_subtab()
	if next_sig == _layout_sig and _bar_rect.has_area():
		return
	_layout_sig = next_sig
	_ui_tier = M.ui_tier(vs)
	_is_compact = vs.x < 856
	_show_labels = vs.x >= 940
	_labeled_keys.clear()
	_custom_slot_rects.clear()
	_btn_design_prev = Rect2()
	_btn_design_next = Rect2()
	_design_total_pages = 1
	var order: Array[String] = ["road", "mat", "water", "cliff", "chamfer", "voxel", "decor", "undo", "redo", "apply", "exit"]
	var bh := 32.0
	var gap := 2.0
	var widths: Dictionary = {}
	if _show_labels:
		bh = 42.0
		gap = 3.0
		for id in order:
			_labeled_keys[id] = true
			widths[id] = 60.0
	elif vs.x >= 856.0:
		bh = 34.0
		gap = 2.0
		for id in ["road", "water", "cliff", "voxel", "decor", "apply"]:
			_labeled_keys[id] = true
		for id in order:
			widths[id] = 46.0 if _labeled_keys.has(id) else 26.0
	elif vs.x >= 636.0:
		bh = 32.0
		gap = 2.0
		for id in ["decor", "apply"]:
			_labeled_keys[id] = true
		for id in order:
			widths[id] = 50.0 if _labeled_keys.has(id) else 25.0
	else:
		bh = 30.0
		gap = 2.0
		for id in order:
			widths[id] = 24.0
	var bw := 10.0 + gap * float(order.size() - 1)
	for id in order:
		bw += float(widths[id])
	var bx := roundf((vs.x - bw) * 0.5)
	var by := vs.y - bh - 8
	if _show_labels:
		bx = roundf((vs.x - bw) * 0.5)
	elif vs.x >= 856.0:
		var left_clear := 232.0
		var right_clear := vs.x - 180.0
		bx = roundf((left_clear + right_clear - bw) * 0.5)
	elif vs.x >= 636.0:
		var left_clear := 234.0 if vs.x > 760.0 else 138.0
		var right_clear := vs.x - (180.0 if vs.x > 760.0 else 142.0)
		bx = roundf((left_clear + right_clear - bw) * 0.5)
		if bx < left_clear or bx + bw > right_clear:
			by -= 42
			bx = roundf((vs.x - bw) * 0.5)
	else:
		bx = maxf(158, bx)
		if bx + bw > vs.x - 74:
			by -= 42
			bx = roundf((vs.x - bw) * 0.5)
	_bar_rect = Rect2(bx, by, bw, bh)
	var cur_x := bx + 5.0
	var key_y := by + 3.0
	var key_h := bh - 6.0
	var key_rects: Dictionary = {}
	for id in order:
		var kw := float(widths[id])
		key_rects[id] = Rect2(cur_x, key_y, kw, key_h)
		cur_x += kw + gap
	_btn_road = key_rects["road"]
	_btn_mat = key_rects["mat"]
	_btn_water = key_rects["water"]
	_btn_cliff = key_rects["cliff"]
	_btn_chamfer = key_rects["chamfer"]
	_btn_voxel = key_rects["voxel"]
	for cmd in EXTRA:
		_extra[cmd] = key_rects[cmd]
	_btn_apply = key_rects["apply"]
	_btn_exit = key_rects["exit"]
	_tools.clear()
	_vox_tab_rects.clear()
	_vox_shape_rects.clear()
	_vox_mat_rects.clear()
	_vox_stamp_rects.clear()
	_vox_tab_panel = Rect2()
	_vox_shape_panel = Rect2()
	_vox_mat_panel = Rect2()
	_btn_vox_mode = Rect2()
	_btn_vox_rot = Rect2()
	_btn_vox_stamp_sample = Rect2()
	_btn_vox_stamp_apply = Rect2()
	_btn_vox_cutaway = Rect2()
	if _active_mode() == "voxel":
		var subtab := _voxel_subtab()
		var wide_sub := vs.x >= 760.0
		var s_gap := 3.0 if wide_sub else 2.0
		var s_h := 24.0
		var rot_w := 28.0
		var top_y_ref := by
		if subtab == "stamp":
			# Row 1 (Stamp subtab): [印1][印2][印3] + [采样] + [盖印] + [rotate_90 icon]
			var st_w := 50.0 if wide_sub else 46.0
			var st_cnt := VoxelBlocks.MAX_STAMP_SLOTS + 2
			var sp_w := 10.0 + float(st_cnt) * st_w + rot_w + float(st_cnt) * s_gap
			var sp_h := s_h + 6.0
			var sp_x := clampf(roundf(bx + (bw - sp_w) * 0.5), 6.0, vs.x - sp_w - 6.0)
			var sp_y := by - sp_h - 4.0
			_vox_shape_panel = Rect2(sp_x, sp_y, sp_w, sp_h)
			var sx := sp_x + 5.0
			for si in range(VoxelBlocks.MAX_STAMP_SLOTS):
				_vox_stamp_rects.append({"slot": si, "short": "印%d" % (si + 1), "name": "印章槽 %d" % (si + 1), "rect": Rect2(sx, sp_y + 3.0, st_w, s_h)})
				sx += st_w + s_gap
			_btn_vox_stamp_sample = Rect2(sx, sp_y + 3.0, st_w, s_h)
			sx += st_w + s_gap
			_btn_vox_stamp_apply = Rect2(sx, sp_y + 3.0, st_w, s_h)
			sx += st_w + s_gap
			_btn_vox_rot = Rect2(sx, sp_y + 3.0, rot_w, s_h)
			top_y_ref = sp_y
		else:
			# Row 1 (Basic or Func shapes) + [放置/拆除] + [rotate_90 icon]
			var vis_shapes: Array[Dictionary] = []
			for sh_d in VoxelBlocks.SHAPES:
				if String(sh_d.get("group", "basic")) == subtab:
					vis_shapes.append(sh_d)
			var s_w := 48.0 if wide_sub else (44.0 if vis_shapes.size() >= 6 else 48.0)
			var sp_w := 10.0 + float(vis_shapes.size() + 1) * s_w + rot_w + float(vis_shapes.size() + 1) * s_gap
			var sp_h := s_h + 6.0
			var sp_x := clampf(roundf(bx + (bw - sp_w) * 0.5), 6.0, vs.x - sp_w - 6.0)
			var sp_y := by - sp_h - 4.0
			_vox_shape_panel = Rect2(sp_x, sp_y, sp_w, sp_h)
			var sx := sp_x + 5.0
			for sh_d in vis_shapes:
				_vox_shape_rects.append({
					"id": int(sh_d["id"]),
					"short": String(sh_d["short"]),
					"name": String(sh_d["name"]),
					"rect": Rect2(sx, sp_y + 3.0, s_w, s_h),
				})
				sx += s_w + s_gap
			_btn_vox_mode = Rect2(sx, sp_y + 3.0, s_w, s_h)
			sx += s_w + s_gap
			_btn_vox_rot = Rect2(sx, sp_y + 3.0, rot_w, s_h)
			# Row 2: 9 Base Material Swatches (40px labeled at 600..759 -> 386px; 30px swatch-only at <600 -> 296px!)
			var show_mat_lbl := vs.x >= 600.0
			var m_gap := 2.0
			var m_w := 46.0 if wide_sub else (40.0 if show_mat_lbl else 30.0)
			var m_h := 24.0
			var mp_w := 10.0 + float(VoxelBlocks.MAT_COUNT) * m_w + float(VoxelBlocks.MAT_COUNT - 1) * m_gap
			var mp_h := m_h + 6.0
			var mp_x := clampf(roundf(bx + (bw - mp_w) * 0.5), 6.0, vs.x - mp_w - 6.0)
			var mp_y := sp_y - mp_h - 4.0
			_vox_mat_panel = Rect2(mp_x, mp_y, mp_w, mp_h)
			var mx := mp_x + 5.0
			for mi in range(VoxelBlocks.MAT_COUNT):
				var md := VoxelBlocks.MATERIALS[mi]
				_vox_mat_rects.append({
					"id": int(md["id"]),
					"short": String(md["short"]),
					"name": String(md["name"]),
					"c1": String(md["c1"]),
					"c2": String(md["c2"]),
					"rect": Rect2(mx, mp_y + 3.0, m_w, m_h),
				})
				mx += m_w + m_gap
			top_y_ref = mp_y
		# Compact 3-tab selector strip + [roof_cutaway icon] cutaway toggle centered cleanly above active voxel sub-panel!
		var t_w := 46.0 if wide_sub else 42.0
		var cut_w := 28.0
		var t_h := 22.0
		var t_gap := 3.0
		var tp_w := 10.0 + 3.0 * t_w + cut_w + 3.0 * t_gap
		var tp_h := t_h + 6.0
		var tp_x := clampf(roundf(bx + (bw - tp_w) * 0.5), 6.0, vs.x - tp_w - 6.0)
		var tp_y := top_y_ref - tp_h - 4.0
		_vox_tab_panel = Rect2(tp_x, tp_y, tp_w, tp_h)
		var tx := tp_x + 5.0
		for td in [
			{"id": "basic", "short": "基础", "name": "基础结构块"},
			{"id": "func", "short": "功能", "name": "生活功能块"},
			{"id": "stamp", "short": "印章", "name": "结构蓝图印章"},
		]:
			_vox_tab_rects.append({"id": String(td["id"]), "short": String(td["short"]), "name": String(td["name"]), "rect": Rect2(tx, tp_y + 3.0, t_w, t_h)})
			tx += t_w + t_gap
		_btn_vox_cutaway = Rect2(tx, tp_y + 3.0, cut_w, t_h)
	else:
		var labels := WATER_TOOLS if _active_mode() == "water" else (["筑高 +1", "削平 -1"] if _active_mode() == "cliff" else [])
		for i in range(labels.size()):
			_tools[labels[i]] = Rect2(_bar_rect.get_center().x + (i - labels.size() * 0.5) * 60, by - 29, 57, 25)
	var pop_w := 316.0
	var pop_h := 38.0 + (32.0 if show_custom_row else 0.0)
	var px := clampf(roundf(bx + (bw - pop_w) * 0.5), 8, vs.x - pop_w - 8)
	var py := by - pop_h - 5
	_swatch_pop_rect = Rect2(px, py, pop_w, pop_h)
	_swatch_rects.clear()
	for i in range(PATH_SWATCHES.size()):
		var sw := PATH_SWATCHES[i].duplicate()
		sw.rect = Rect2(px + 6 + i * 34, py + pop_h - 32, 30, 26)
		_swatch_rects.append(sw)
	if show_custom_row:
		_layout_custom_design_row(slots_arr, px, py + 4, pop_w, 24, 5)


func _layout_custom_design_row(slots_arr: Array, px: float, py: float, pop_w: float, row_h: float, max_per: int) -> void:
	var need_paging := slots_arr.size() > max_per
	var per_page := max_per - 1 if need_paging else max_per
	_design_total_pages = maxi(1, int(ceil(float(slots_arr.size()) / float(per_page))))
	_design_page = clampi(_design_page, 0, _design_total_pages - 1)
	var start_i := _design_page * per_page
	var end_i := mini(slots_arr.size(), start_i + per_page)
	var x0 := px + 6.0
	var avail_w := pop_w - 12.0
	if need_paging:
		var nav_w := 24.0
		_btn_design_prev = Rect2(px + 6.0, py, nav_w, row_h)
		_btn_design_next = Rect2(px + pop_w - 6.0 - nav_w, py, nav_w, row_h)
		x0 = _btn_design_prev.end.x + 4.0
		avail_w = _btn_design_next.position.x - 4.0 - x0
	var gap := 3.0 if _ui_tier != M.TIER_DESKTOP else 4.0
	var cnt := maxi(1, per_page)
	var item_w := floorf((avail_w - gap * float(cnt - 1)) / float(cnt))
	for di in range(start_i, end_i):
		var local_i := di - start_i
		_custom_slot_rects.append({
			"slot_idx": di,
			"slot": slots_arr[di],
			"rect": Rect2(roundf(x0 + float(local_i) * (item_w + gap)), py, item_w, row_h),
		})


func _draw() -> void:
	if not is_active or not visible:
		return
	_compute_layout()
	var f := M.get_body_font()
	if f == null:
		return

	var mode := _active_mode()
	var sel_pk := _selected_path_kind()
	var cur_sw := _swatch_for_kind(sel_pk)

	# Layer 1: Floating bottom-center rounded Millennium chassis
	M.draw_chassis(self, _bar_rect, true, M.COL_PANEL)

	# Layer 2: Tool mode keycaps + single Coral Apply CTA + pure [close] icon keycap
	var des_ok := _designer_unlocked()
	M.draw_icon_keycap(self, _btn_road, "shovel_build", "铺路" if _labeled_keys.has("road") else "", "mint" if mode == "path" else ("normal" if des_ok else "locked"), mode == "path" or (des_ok and _kstate.is_pressed("road")), des_ok and _kstate.is_hovered("road"))

	var mat_active := (mode == "path" and des_ok) or mode == "voxel"
	var mat_tone := "normal" if mat_active else "locked"
	var mf := M.draw_keycap(self, _btn_mat, mat_tone, _swatch_open or (mat_active and _kstate.is_pressed("mat")), mat_active and _kstate.is_hovered("mat"))
	var mat_labeled := _labeled_keys.has("mat")
	var sw_sz := 12.0
	var sw_x := roundf(mf.position.x + (5.0 if mat_labeled else (mf.size.x - sw_sz) * 0.5))
	var sw_y := roundf(mf.position.y + (mf.size.y - sw_sz) * 0.5)
	var disp_c1 := Color(String(cur_sw["c1"]))
	var disp_c2 := Color(String(cur_sw["c2"]))
	var disp_short := String(cur_sw["short"])
	if mode == "voxel":
		var vmd := VoxelBlocks.get_material_info(_voxel_mat_id())
		disp_c1 = Color(String(vmd["c1"]))
		disp_c2 = Color(String(vmd["c2"]))
		disp_short = String(vmd["short"])
	draw_rect(Rect2(sw_x, sw_y, sw_sz, sw_sz), disp_c1, true)
	draw_rect(Rect2(sw_x, sw_y, sw_sz * 0.5, sw_sz * 0.5), disp_c2, true)
	draw_rect(Rect2(sw_x, sw_y, sw_sz, sw_sz), M.COL_LINE, false, 1.0)
	if mat_labeled:
		M.draw_text(self, f, Vector2(sw_x + sw_sz + 5.0, M.text_baseline_y(mf.position.y, mf.size.y, 12)), M.fit_text_px(disp_short, mf.end.x - (sw_x + sw_sz + 7.0), 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP if mat_active else M.COL_SCREEN_DIM)

	var has_w := des_ok and _has_permit("permit_waterscaping")
	var has_c := des_ok and _has_permit("permit_cliff")
	M.draw_icon_keycap(self, _btn_water, "waterfall", "水陆" if _labeled_keys.has("water") else "", "mint" if mode == "water" else ("normal" if has_w else "locked"), mode == "water" or (has_w and _kstate.is_pressed("water")), has_w and _kstate.is_hovered("water"))
	M.draw_icon_keycap(self, _btn_cliff, "hardhat", "悬崖" if _labeled_keys.has("cliff") else "", "mint" if mode == "cliff" else ("normal" if has_c else "locked"), mode == "cliff" or (has_c and _kstate.is_pressed("cliff")), has_c and _kstate.is_hovered("cliff"))
	M.draw_icon_keycap(self, _btn_chamfer, "chamfer_corner", "圆角" if _labeled_keys.has("chamfer") else "", "mint" if mode == "chamfer" else ("normal" if (has_w or has_c) else "locked"), mode == "chamfer" or ((has_w or has_c) and _kstate.is_pressed("chamfer")), (has_w or has_c) and _kstate.is_hovered("chamfer"))
	M.draw_icon_keycap(self, _btn_voxel, "cube_plus", "砌筑" if _labeled_keys.has("voxel") else "", "mint" if mode == "voxel" else "normal", mode == "voxel" or _kstate.is_pressed("voxel"), _kstate.is_hovered("voxel"))

	for cmd: String in EXTRA:
		M.draw_icon_keycap(self, _extra[cmd], EXTRA[cmd][0], EXTRA[cmd][1] if _labeled_keys.has(cmd) else "", "normal", _kstate.is_pressed(cmd), _kstate.is_hovered(cmd))
	for label: String in _tools:
		var selected := _tools.keys().find(label) == _tool_index()
		M.draw_icon_keycap(self, _tools[label], "", label, "mint" if selected else "normal", selected, _kstate.is_hovered(label))

	# Voxel 1m Masonry floating sub-panels (3-Tab Strip + Row 1 Shapes/Stamps + Row 2 9 Materials)
	if mode == "voxel" and _vox_shape_panel.has_area():
		var subtab := _voxel_subtab()
		var sel_shape := _voxel_shape_id()
		var sel_mat := _voxel_mat_id()
		var is_rm := _voxel_remove_mode()
		var rot_q := _voxel_rot_q() & 3
		if _vox_tab_panel.has_area():
			M.draw_chassis(self, _vox_tab_panel, true, M.COL_PANEL)
			for ti in range(_vox_tab_rects.size()):
				var td := _vox_tab_rects[ti]
				var is_sel_t := String(td["id"]) == subtab
				M.draw_icon_keycap(self, td["rect"] as Rect2, "", String(td["short"]), "mint" if is_sel_t else "normal", is_sel_t or _kstate.is_pressed("vt_%d" % ti), _kstate.is_hovered("vt_%d" % ti))
			if _btn_vox_cutaway.has_area():
				M.draw_icon_keycap(self, _btn_vox_cutaway, "roof_cutaway", "", "mint" if roof_cutaway_active else "normal", roof_cutaway_active or _kstate.is_pressed("vox_cutaway"), _kstate.is_hovered("vox_cutaway"))
		M.draw_chassis(self, _vox_shape_panel, true, M.COL_PANEL)
		if subtab == "stamp":
			var sel_slot := _voxel_stamp_slot()
			var is_samp := _voxel_stamp_sampling()
			for si in range(_vox_stamp_rects.size()):
				var std := _vox_stamp_rects[si]
				var is_sel_st := int(std["slot"]) == sel_slot
				M.draw_icon_keycap(self, std["rect"] as Rect2, "", String(std["short"]), "mint" if is_sel_st else "normal", is_sel_st or _kstate.is_pressed("vst_%d" % si), _kstate.is_hovered("vst_%d" % si))
			M.draw_icon_keycap(self, _btn_vox_stamp_sample, "", "采样", "coral" if is_samp else "normal", is_samp or _kstate.is_pressed("vox_stamp_sample"), _kstate.is_hovered("vox_stamp_sample"))
			M.draw_icon_keycap(self, _btn_vox_stamp_apply, "", "盖印", "mint" if not is_samp else "normal", (not is_samp) or _kstate.is_pressed("vox_stamp_apply"), _kstate.is_hovered("vox_stamp_apply"))
			M.draw_icon_keycap(self, _btn_vox_rot, "rotate_90", "", "mint" if rot_q != 0 else "normal", _kstate.is_pressed("vox_rot"), _kstate.is_hovered("vox_rot"))
		else:
			for si in range(_vox_shape_rects.size()):
				var sd := _vox_shape_rects[si]
				var sr := sd["rect"] as Rect2
				var is_sel_s := int(sd["id"]) == sel_shape
				M.draw_icon_keycap(self, sr, "", String(sd["short"]), "mint" if is_sel_s else "normal", is_sel_s or _kstate.is_pressed("vs_%d" % si), _kstate.is_hovered("vs_%d" % si))
			M.draw_icon_keycap(self, _btn_vox_mode, "", "拆除" if is_rm else "放置", "coral" if is_rm else "mint", _kstate.is_pressed("vox_mode"), _kstate.is_hovered("vox_mode"))
			M.draw_icon_keycap(self, _btn_vox_rot, "rotate_90", "", "mint" if rot_q != 0 else "normal", _kstate.is_pressed("vox_rot"), _kstate.is_hovered("vox_rot"))
		if rot_q != 0 and _btn_vox_rot.has_area():
			var ang_s := str(rot_q * 90)
			var ang_w := M.measure_text_px(ang_s, 12) + 8.0
			var ang_x := minf(size.x - ang_w - 4.0, roundf(_vox_shape_panel.end.x + 4.0))
			var ang_y := roundf(_btn_vox_rot.position.y + (_btn_vox_rot.size.y - 16.0) * 0.5)
			var ang_r := Rect2(ang_x, ang_y, ang_w, 16.0)
			M._draw_round_box(self, ang_r, M.COL_SCREEN, M.COL_LINE, 1, 4)
			M.draw_text(self, f, Vector2(ang_r.position.x, M.text_baseline_y(ang_r.position.y, ang_r.size.y, 12)), ang_s, HORIZONTAL_ALIGNMENT_CENTER, ang_r.size.x, 12, M.COL_INK_DEEP)
		if subtab != "stamp":
			if _vox_mat_panel.has_area():
				M.draw_chassis(self, _vox_mat_panel, true, M.COL_PANEL)
				var show_mat_lbl := size.x >= 600.0
				for mi in range(_vox_mat_rects.size()):
					var md := _vox_mat_rects[mi]
					var mr := md["rect"] as Rect2
					var is_sel_m := int(md["id"]) == sel_mat
					var mk := "vm_%d" % mi
					var mf2 := M.draw_keycap(self, mr, "mint" if is_sel_m else "normal", is_sel_m or _kstate.is_pressed(mk), _kstate.is_hovered(mk))
					if is_sel_m:
						M.draw_focus_brackets(self, mr, 0.0, M.COL_HOT)
					var cs_sz := 7.0 if (show_mat_lbl and size.x < 760.0) else (9.0 if show_mat_lbl else 14.0)
					var cs_x := roundf(mf2.position.x + (2.0 if (show_mat_lbl and size.x < 760.0) else (3.0 if show_mat_lbl else (mf2.size.x - cs_sz) * 0.5)))
					var cs_y := roundf(mf2.position.y + (mf2.size.y - cs_sz) * 0.5)
					var c1 := Color(String(md["c1"]))
					var c2 := Color(String(md["c2"]))
					draw_rect(Rect2(cs_x, cs_y, cs_sz, cs_sz), c1, true)
					draw_rect(Rect2(cs_x, cs_y, floorf(cs_sz * 0.5), cs_sz), c2, true)
					draw_rect(Rect2(cs_x, cs_y, cs_sz, cs_sz), M.COL_LINE, false, 1.0)
					if show_mat_lbl:
						var mlbl := M.fit_text_px(String(md["short"]), maxf(10.0, mf2.end.x - (cs_x + cs_sz + 2.0)), 12)
						M.draw_text(self, f, Vector2(cs_x + cs_sz + 2.0, M.text_baseline_y(mf2.position.y, mf2.size.y, 12)), mlbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ON_INK if is_sel_m else M.COL_INK_DEEP)

	var vox_top_y := _vox_tab_panel.position.y if _vox_tab_panel.has_area() else (_vox_mat_panel.position.y if _vox_mat_panel.has_area() else _vox_shape_panel.position.y)
	var stock_shown := _stock_display if not _stock_display.is_empty() else _stock
	if not stock_shown.is_empty():
		var sy := _swatch_pop_rect.position.y if _swatch_open else (vox_top_y if (mode == "voxel" and _vox_shape_panel.has_area()) else _bar_rect.position.y - (30 if not _tools.is_empty() else 0))
		var width := M.measure_text_px(stock_shown, 12) + 28
		M.draw_badge_pill(self, Rect2(clampf(_bar_rect.get_center().x - width * 0.5, 4.0, maxf(4.0, size.x - width - 4.0)), sy - 24, width, 21), "", stock_shown, M.COL_PANEL, M.COL_LINE, M.COL_INK_DEEP)
	elif mode == "voxel" and not _hover_vox_tip.is_empty() and _vox_shape_panel.has_area():
		var vtw := roundf(M.measure_text_px(_hover_vox_tip, 12) + 22.0)
		var vtr := Rect2(roundf(_vox_shape_panel.get_center().x - vtw * 0.5), vox_top_y - 24.0, vtw, 20.0)
		M.draw_lcd_screen(self, vtr, true, false)
		M.draw_text(self, f, Vector2(vtr.position.x, M.text_baseline_y(vtr.position.y, vtr.size.y, 12)), _hover_vox_tip, HORIZONTAL_ALIGNMENT_CENTER, vtr.size.x, 12, M.COL_SCOPE_INK)

	M.draw_icon_keycap(self, _btn_apply, "hammer", "动工" if _labeled_keys.has("apply") else "", "coral" if target_valid else "locked", target_valid and _kstate.is_pressed("apply"), target_valid and _kstate.is_hovered("apply"))
	M.draw_icon_keycap(self, _btn_exit, "close", "收工" if _labeled_keys.has("exit") else "", "normal", _kstate.is_pressed("exit"), _kstate.is_hovered("exit"))


func _draw_swatch_proxy() -> void:
	if _swatch_proxy == null or not is_instance_valid(_swatch_proxy):
		return
	if not is_active or not visible or _swatch_vis_t <= 0.02:
		return
	_compute_layout()
	var f := M.get_body_font()
	if f == null:
		return
	var p := _swatch_proxy
	var k_pos := IsleMotionScript.ease_out_gentle_back(_swatch_vis_t) if _swatch_open else IsleMotionScript.ease_out_ui(_swatch_vis_t)
	var off := Vector2.ZERO
	if not IsleMotionScript.is_reduced_motion():
		var origin_dx := clampf((_btn_mat.get_center().x - _swatch_pop_rect.get_center().x) * 0.25, -14.0, 14.0) if _btn_mat.has_area() else 0.0
		var origin_dy := clampf(_btn_mat.get_center().y - _swatch_pop_rect.end.y + 8.0, 8.0, 14.0) if _btn_mat.has_area() else 12.0
		off = Vector2(roundf(origin_dx * (1.0 - k_pos)), roundf(origin_dy * (1.0 - k_pos)))
	var sel_pk := _selected_path_kind()
	p.draw_set_transform(off, 0.0, Vector2.ONE)

	# Conditional 9-path swatch popover anchored cleanly above!
	M.draw_chassis(p, _swatch_pop_rect, true, M.COL_PANEL)
	var sel_ds := _selected_design_slot()
	if _btn_design_prev.has_area():
		var can_p := _design_page > 0
		M.draw_icon_keycap(p, _btn_design_prev, "chevron_left", "", "normal" if can_p else "locked", can_p and _kstate.is_pressed("d_prev"), can_p and _kstate.is_hovered("d_prev"))
	if _btn_design_next.has_area():
		var can_n := (_design_page + 1 < _design_total_pages)
		M.draw_icon_keycap(p, _btn_design_next, "chevron_right", "", "normal" if can_n else "locked", can_n and _kstate.is_pressed("d_next"), can_n and _kstate.is_hovered("d_next"))
	for di in range(_custom_slot_rects.size()):
		var ds := _custom_slot_rects[di]
		var dr := ds["rect"] as Rect2
		var si := int(ds["slot_idx"])
		var is_ds_sel := (si == sel_ds)
		var dk := "ds_%d" % di
		var df := M.draw_keycap(p, dr, "mint" if is_ds_sel else "normal", is_ds_sel or _kstate.is_pressed(dk), _kstate.is_hovered(dk))
		var sd := ds["slot"] as Dictionary
		var d_tex := _get_design_thumb(sd)
		var tx_d := df.position.x + 3.0
		if d_tex != null and df.size.y >= 18.0:
			var th_sz := 16.0
			var tr_d := Rect2(roundf(df.position.x + 3.0), roundf(df.position.y + (df.size.y - th_sz) * 0.5), th_sz, th_sz)
			p.draw_texture_rect(d_tex, tr_d, false)
			p.draw_rect(tr_d, M.COL_LINE, false, 1.0)
			tx_d = tr_d.end.x + 4.0
		var lbl := M.fit_text_px(String(sd.get("name", "图案%d" % (si + 1))), maxf(12.0, df.end.x - tx_d - 2.0), 12)
		M.draw_text(p, f, Vector2(tx_d, M.text_baseline_y(df.position.y, df.size.y, 12)), lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ON_INK if is_ds_sel else M.COL_INK_DEEP)
	for swi in range(_swatch_rects.size()):
		var sw := _swatch_rects[swi]
		var r := sw["rect"] as Rect2
		var pk := int(sw["kind"])
		var ok_p := _has_permit(String(sw["permit"]))
		var is_sel := (pk == sel_pk)
		var sk := "sw_%d" % swi
		var sf := M.draw_keycap(p, r, "mint" if is_sel else ("normal" if ok_p else "locked"), is_sel or (ok_p and _kstate.is_pressed(sk)), ok_p and _kstate.is_hovered(sk))
		if is_sel:
			M.draw_focus_brackets(p, r, 0.0, M.COL_HOT)
		var c1 := Color(String(sw["c1"]))
		var c2 := Color(String(sw["c2"]))
		if not ok_p:
			c1 = c1.lerp(M.COL_PANEL, 0.55)
			c2 = c2.lerp(M.COL_PANEL, 0.55)
		var sw_in := 3.0
		var sw_r := Rect2(sf.position.x + sw_in, sf.position.y + sw_in, maxf(8.0, sf.size.x - sw_in * 2.0), maxf(8.0, sf.size.y - sw_in * 2.0))
		var half_w := floorf(sw_r.size.x * 0.5)
		p.draw_rect(Rect2(sw_r.position.x, sw_r.position.y, half_w, sw_r.size.y), c1, true)
		p.draw_rect(Rect2(sw_r.position.x + half_w, sw_r.position.y, sw_r.size.x - half_w, sw_r.size.y), c2, true)
		M._draw_round_box(p, sw_r, Color(0, 0, 0, 0), M.COL_LINE, 1, 4)

	# Live hover swatch tooltip capsule centered cleanly above swatch popover
	if not _hover_swatch_name.is_empty():
		var tw_t := roundf(M.measure_text_px(_hover_swatch_name, 12) + 22.0)
		var tip_r := Rect2(roundf(_swatch_pop_rect.position.x + (_swatch_pop_rect.size.x - tw_t) * 0.5), _swatch_pop_rect.position.y - 24.0, tw_t, 20.0)
		M.draw_lcd_screen(p, tip_r, true, false)
		M.draw_text(p, f, Vector2(tip_r.position.x, M.text_baseline_y(tip_r.position.y, tip_r.size.y, 12)), _hover_swatch_name, HORIZONTAL_ALIGNMENT_CENTER, tip_r.size.x, 12, M.COL_SCOPE_INK)

	p.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
