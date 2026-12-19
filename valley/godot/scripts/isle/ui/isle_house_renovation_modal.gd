extends Control
class_name IsleHouseRenovationModal
## MaiValley Rounded Millennium House Renovation & Procedural Exterior Studio.
## Features:
##   - Left Column: Real-time 3D SubViewport exterior preview (exact OutdoorBuildingBuilder + catalog pieces)
##     with turntable orbit + live 2D floorplan / site-conflict schematic + 1-click origin micro-shift!
##   - Right Column (4 tabs):
##     1. 结构 (Footprint 3x3..5x4, Floors, 8 Room toggles, Width/Depth +-1m, Partition, Garden Door, Stairs, Wing, Porch)
##     2. 外观 (6 Style Families + Shuffle + per-slot selectors + Lock toggles; instant cosmetic apply vs structural draft)
##     3. 草案 (Player & Hero AI proposals with notes, live 3D preview, Approve / Load / Request Revision / Park / Reject / Delete)
##     4. 工程 (Active preparing/constructing project: reserve G, self-supply & boat procurement, 30%+ no-interest loan,
##             revise/cancel/start with reconfirmation guard; loan repayment; independent storage upgrade; free temp escrow)

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const Blueprint = preload("res://scripts/isle/facilities/isle_house_blueprint.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")

signal closed()

const TABS: Array[Dictionary] = [
	{"id": "structure", "label": "结构", "icon": "house_edit"},
	{"id": "exterior", "label": "外观", "icon": "palette"},
	{"id": "drafts", "label": "草案", "icon": "book"},
	{"id": "project", "label": "工程", "icon": "hardhat"},
]

const ROOM_SHORT_ZH := {
	"main": "主厅",
	"back": "后室",
	"left": "左室",
	"right": "右室",
	"upstairs": "二楼",
	"upstairs_left": "二左",
	"upstairs_right": "二右",
	"basement": "地下",
}

const DRAFT_STATUS_ZH := {
	"draft": "待审",
	"revision_requested": "需修改",
	"parked": "已搁置",
	"rejected": "已拒绝",
	"approved": "已立项",
}

const ROOF_TYPE_ZH := {
	"gable": "山墙",
	"gable_wide": "宽山墙",
	"mansard": "法式",
	"hip_pavilion": "庑殿",
	"gambrel": "谷仓",
	"shed": "单坡",
	"flat_parapet": "平顶",
	"dome_kasbah": "圆顶",
}

const ROOF_COLOR_ZH := {
	"terracotta": "红陶",
	"moss_green": "苔绿",
	"slate_blue": "石青",
	"berry_red": "浆红",
	"honey_ochre": "蜜黄",
	"lavender": "梅紫",
}

const EXT_THEME_ZH := {
	"timber_cream": "奶油木",
	"butter_bakery": "黄油砖",
	"sage_clapboard": "鼠尾木",
	"blush_townhouse": "粉砖墙",
	"harbor_navy_inn": "海港蓝",
	"lavender_patisserie": "紫藤屋",
	"stone_cottage": "石墙屋",
	"red_brick_guild": "红砖坊",
	"slate_wing": "青石阁",
	"sandstone_kasbah": "暖砂岩",
}

const WING_ZH := {
	"none": "无侧翼",
	"left_l": "左L翼",
	"right_l": "右L翼",
}

const MAT_SHORT_ZH := {
	"wood_soft": "软木",
	"wood_normal": "木材",
	"wood_hard": "硬木",
	"stone": "石头",
	"clay": "黏土",
	"iron_nugget": "铁矿",
}

var kernel: Node = null
var catalog: ValleyCatalog = null

var is_open: bool = false
var _tab: String = "structure"
var _is_compact: bool = false

var _working_bp: Dictionary = {}
var _preferred_origin: Vector2i = Vector2i(-999, -999)
var _selected_room: String = "main"
var _selected_draft_id: String = ""
var _draft_page: int = 0
var _pending_procure: Dictionary = {} # {item_id, qty, max_qty, unit_price}
var _locks: Dictionary = {}
var _style_seed: int = 101
var _use_loan: bool = false
var _loan_project_id: String = ""
var _quote_cache: Dictionary = {}
var _orbit_yaw_deg: float = -24.0
var _reconfirm_hash: String = ""
var _reconfirm_quote: Dictionary = {}
var _status_banner: String = ""

var _panel_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
var _preview_rect: Rect2 = Rect2()
var _floorplan_rect: Rect2 = Rect2()
var _tab_rects: Array[Rect2] = []
var _buttons: Array[Dictionary] = [] # [{rect, action, payload, style, active, icon, label}]

# Live 3D Exterior Preview SubViewport
var _preview_vp: SubViewport = null
var _preview_world_root: Node3D = null
var _preview_model_holder: Node3D = null
var _preview_cam: Camera3D = null
var _last_preview_sig: String = ""
var _timer_acc: float = 0.0


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_ensure_preview_viewport()


func setup(p_kernel: Node, p_catalog: ValleyCatalog = null) -> void:
	kernel = p_kernel
	catalog = p_catalog


func _ensure_preview_viewport() -> void:
	if _preview_vp != null:
		return
	_preview_vp = SubViewport.new()
	_preview_vp.name = "HousePreviewViewport"
	_preview_vp.size = Vector2i(240, 176)
	_preview_vp.own_world_3d = true
	_preview_vp.transparent_bg = false
	_preview_vp.msaa_3d = Viewport.MSAA_DISABLED
	_preview_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_preview_vp)

	_preview_world_root = Node3D.new()
	_preview_world_root.name = "PreviewWorld"
	_preview_vp.add_child(_preview_world_root)

	var env_node := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#EAE2CE")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#FFF6E6")
	env.ambient_light_energy = 0.92
	env_node.environment = env
	_preview_world_root.add_child(env_node)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42.0, 28.0, 0.0)
	sun.light_color = Color("#FFF5DE")
	sun.light_energy = 1.25
	sun.shadow_enabled = false
	_preview_world_root.add_child(sun)

	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-24.0, -145.0, 0.0)
	fill.light_color = Color("#CFE2F4")
	fill.light_energy = 0.38
	fill.shadow_enabled = false
	_preview_world_root.add_child(fill)

	# Cozy grassy lawn plinth so the preview house sits grounded on sunlit turf
	var lawn := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(13.5, 0.24, 11.5)
	lawn.mesh = bm
	var lmat := StandardMaterial3D.new()
	lmat.albedo_color = Color("#8EB86B")
	lmat.roughness = 0.96
	lawn.material_override = lmat
	lawn.position = Vector3(0.0, -0.12, 0.2)
	_preview_world_root.add_child(lawn)

	_preview_model_holder = Node3D.new()
	_preview_model_holder.name = "ModelHolder"
	_preview_world_root.add_child(_preview_model_holder)

	_preview_cam = Camera3D.new()
	_preview_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	_preview_cam.size = 11.5
	_preview_cam.near = 0.5
	_preview_cam.far = 80.0
	_preview_world_root.add_child(_preview_cam)


func open_modal(initial_tab: String = "structure") -> void:
	if kernel == null:
		return
	_tab = initial_tab if initial_tab in ["structure", "exterior", "drafts", "project"] else "structure"
	var home: Variant = kernel.get("home")
	if home == null:
		return
	var ren: Variant = home.get("renovation")
	# Default working blueprint: active preparing project if any, else current house blueprint!
	if ren != null and bool(ren.call("is_preparing")):
		var ap: Dictionary = ren.get("active_project") as Dictionary
		_working_bp = Blueprint.normalize_blueprint(ap.get("blueprint", {}) as Dictionary)
		var to_arr: Array = ap.get("target_origin", []) as Array if ap.get("target_origin") is Array else []
		_preferred_origin = Vector2i(int(to_arr[0]), int(to_arr[1])) if to_arr.size() >= 2 else Vector2i(-999, -999)
	else:
		_working_bp = (home.call("get_effective_blueprint") as Dictionary).duplicate(true)
		_preferred_origin = Vector2i(-999, -999)
	if bool(_working_bp.get("is_tent", false)) and _tab == "exterior":
		_working_bp["is_tent"] = false
	_selected_room = "main"
	_draft_page = 0
	_pending_procure = {}
	_status_banner = ""
	_reconfirm_hash = ""
	_reconfirm_quote = {}
	_use_loan = false
	_loan_project_id = String((ren.active_project as Dictionary).get("id", "")) if (ren != null and bool(ren.call("is_preparing"))) else ""
	if _tab == "drafts" and ren != null and not (ren.drafts as Array).is_empty():
		_selected_draft_id = String(((ren.drafts as Array)[0] as Dictionary).get("id", ""))
	else:
		_selected_draft_id = ""
	is_open = true
	visible = true
	_refresh_quote_and_preview(true)
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	visible = false
	if _preview_vp != null:
		_preview_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	closed.emit()


func refresh() -> void:
	if not is_open:
		return
	_refresh_quote_and_preview(false)
	queue_redraw()


func _process(delta: float) -> void:
	if not is_open or kernel == null:
		return
	var home: Variant = kernel.get("home")
	if home != null and home.renovation != null and home.renovation.is_under_construction():
		_timer_acc += delta
		if _timer_acc >= 1.0:
			_timer_acc = 0.0
			queue_redraw()


func _get_selected_draft() -> Dictionary:
	if _selected_draft_id.is_empty() or kernel == null:
		return {}
	var ren: Variant = kernel.home.renovation
	for d in (ren.drafts as Array):
		if String((d as Dictionary).get("id", "")) == _selected_draft_id:
			return d as Dictionary
	return {}


func _get_preview_blueprint() -> Dictionary:
	if _tab == "drafts" and kernel != null:
		var sel := _get_selected_draft()
		if not sel.is_empty():
			return Blueprint.normalize_blueprint(sel.get("blueprint", {}) as Dictionary)
	if _tab == "project" and kernel != null and kernel.home.renovation.has_active_project():
		return Blueprint.normalize_blueprint((kernel.home.renovation.active_project as Dictionary).get("blueprint", {}) as Dictionary)
	return Blueprint.normalize_blueprint(_working_bp)


func _get_preview_origin() -> Vector2i:
	if _tab == "drafts" and kernel != null:
		var sel := _get_selected_draft()
		if not sel.is_empty():
			var pa: Array = sel.get("preferred_origin", []) as Array if sel.get("preferred_origin") is Array else []
			return Vector2i(int(pa[0]), int(pa[1])) if pa.size() >= 2 else Vector2i(-999, -999)
	if _tab == "project" and kernel != null and kernel.home.renovation.has_active_project():
		var ta: Array = (kernel.home.renovation.active_project as Dictionary).get("target_origin", []) as Array
		return Vector2i(int(ta[0]), int(ta[1])) if ta.size() >= 2 else Vector2i(-999, -999)
	return _preferred_origin


func _refresh_quote_and_preview(force_3d: bool = false) -> void:
	if kernel == null:
		return
	_working_bp = Blueprint.normalize_blueprint(_working_bp)
	if not (_working_bp["rooms"] as Dictionary).has(_selected_room):
		_selected_room = "main"
	# Quote strictly matches whichever blueprint is currently previewed (draft / active project / working edit)!
	var pbp := _get_preview_blueprint()
	var porigin := _get_preview_origin()
	_quote_cache = kernel.call("renovation_quote", pbp, porigin) as Dictionary
	_sync_loan_toggle_for_active_project()
	_rebuild_3d_preview(force_3d)


func _sync_loan_toggle_for_active_project() -> void:
	## Ensures a newly created or switched project NEVER inherits a previous project's loan toggle.
	if kernel == null or kernel.home == null or kernel.home.renovation == null:
		_use_loan = false
		_loan_project_id = ""
		_reconfirm_hash = ""
		_reconfirm_quote = {}
		return
	var ren: Variant = kernel.home.renovation
	if not ren.is_preparing():
		_use_loan = false
		_loan_project_id = ""
		_reconfirm_hash = ""
		_reconfirm_quote = {}
		return
	var cur_pid := String((ren.active_project as Dictionary).get("id", ""))
	if cur_pid != _loan_project_id:
		_use_loan = false
		_loan_project_id = cur_pid
		_reconfirm_hash = ""
		_reconfirm_quote = {}
	if int(kernel.home.loan_balance) > 0:
		_use_loan = false


func get_start_settlement_preview() -> Dictionary:
	## Exact pre-start payment & loan preview matching IsleHouseRenovation.start_construction().
	if kernel == null or kernel.home == null or kernel.home.renovation == null:
		return {}
	_sync_loan_toggle_for_active_project()
	var ren: Variant = kernel.home.renovation
	if not ren.is_preparing():
		return {}
	var ap: Dictionary = ren.active_project as Dictionary
	var q_src: Dictionary = _reconfirm_quote if not _reconfirm_quote.is_empty() else ap
	var fee := int(q_src.get("fee_bells", ap.get("fee_bells", 0)))
	var min_down := int(q_src.get("min_loan_down_payment", ap.get("min_loan_down_payment", 0)))
	var res_b := int(ap.get("reserve_bells", 0))
	var can_loan := (int(kernel.home.loan_balance) == 0)
	var use_l := _use_loan and can_loan
	var pay_now := 0
	var borrow_amt := 0
	var refund_excess := maxi(0, res_b - fee)
	if use_l:
		var down_paid := mini(res_b, fee)
		if down_paid < min_down:
			pay_now = min_down - down_paid
			down_paid = min_down
		borrow_amt = maxi(0, fee - down_paid)
	else:
		pay_now = maxi(0, fee - res_b)
	return {
		"fee_bells": fee,
		"reserve_bells": res_b,
		"min_down_payment": min_down,
		"can_loan": can_loan,
		"use_loan": use_l,
		"pay_now": pay_now,
		"borrow_amount": borrow_amt,
		"refund_excess": refund_excess,
	}


func _rebuild_3d_preview(force: bool = false) -> void:
	if _preview_vp == null or _preview_model_holder == null or _preview_cam == null:
		return
	var pbp := _get_preview_blueprint()
	var sig := "%s|%.1f" % [JSON.stringify(pbp), _orbit_yaw_deg]
	if not force and sig == _last_preview_sig:
		return
	_last_preview_sig = sig

	for c in _preview_model_holder.get_children():
		_preview_model_holder.remove_child(c)
		c.queue_free()

	if catalog != null and DisplayServer.get_name() != "headless":
		var m := Blueprint.build_exterior_preview_node(pbp, catalog)
		_preview_model_holder.add_child(m)

	var fw := int(pbp.get("footprint_w", 3))
	var floors := int(pbp.get("floors", 1))
	var focus_y := 2.4 if bool(pbp.get("is_tent", false)) else (3.6 if floors == 1 else 5.2)
	var cam_ortho := 8.8 if bool(pbp.get("is_tent", false)) else (10.2 + float(fw - 3) * 1.35 + float(floors - 1) * 2.15)
	_preview_cam.size = cam_ortho
	var dist := 22.0
	var yaw_r := deg_to_rad(_orbit_yaw_deg)
	var pitch_r := deg_to_rad(26.0)
	var cam_pos := Vector3(
		sin(yaw_r) * cos(pitch_r) * dist,
		focus_y + sin(pitch_r) * dist,
		cos(yaw_r) * cos(pitch_r) * dist
	)
	_preview_cam.look_at_from_position(cam_pos, Vector3(0.0, focus_y * 0.78, 0.0), Vector3.UP)
	if DisplayServer.get_name() != "headless":
		_preview_vp.render_target_update_mode = SubViewport.UPDATE_ONCE


func _format_dur_zh(sec: int) -> String:
	if sec <= 0:
		return "即时"
	var h := sec / 3600
	var m := (sec % 3600) / 60
	var s := sec % 60
	if h > 0:
		return "%d时%d分" % [h, m] if m > 0 else "%d小时" % h
	if m > 0:
		return "%d分%d秒" % [m, s] if s > 0 else "%d分钟" % m
	return "%d秒" % s


func _opt_label(arr: Array[Dictionary], id: String) -> String:
	for o in arr:
		if String(o["id"]) == id:
			return String(o["label"])
	return id


func _cycle_opt(arr: Array[Dictionary], cur_id: String, dir: int = 1) -> String:
	var idx := 0
	for i in range(arr.size()):
		if String(arr[i]["id"]) == cur_id:
			idx = i
			break
	return String(arr[posmod(idx + dir, arr.size())]["id"])


func _cycle_str(arr: Array, cur_s: String, dir: int = 1) -> String:
	var idx := arr.find(cur_s)
	if idx < 0:
		idx = 0
	return String(arr[posmod(idx + dir, arr.size())])


func _compute_layout_and_buttons() -> void:
	_buttons.clear()
	_tab_rects.clear()
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0 or kernel == null:
		return
	_is_compact = (vs.x <= 600.0 or vs.y <= 380.0)
	var pw := clampf(vs.x - 16.0, 508.0, 740.0)
	var ph := clampf(vs.y - 16.0, 340.0, 468.0)
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)

	var pad := 8.0 if _is_compact else 12.0
	var hdr_h := 22.0 if _is_compact else 26.0
	_close_rect = Rect2(px + pw - pad - 24.0, py + pad, 24.0, hdr_h)

	var content_y := py + pad + hdr_h + 6.0
	var content_h := py + ph - pad - content_y
	var left_w := floorf((pw - pad * 2.0 - 8.0) * (0.37 if _is_compact else 0.39))
	var right_x := px + pad + left_w + 8.0
	var right_w := px + pw - pad - right_x

	# Left column: 3D Preview + Turntable + 2D Floorplan Schematic
	var fp_h := 104.0 if _is_compact else 122.0
	var pv_h := content_h - fp_h - 6.0
	_preview_rect = Rect2(px + pad, content_y, left_w, pv_h)
	_floorplan_rect = Rect2(px + pad, _preview_rect.end.y + 6.0, left_w, fp_h)

	if _preview_vp != null:
		var target_vp := Vector2i(maxi(120, int(left_w) * 2), maxi(100, int(pv_h) * 2))
		if _preview_vp.size != target_vp:
			_preview_vp.size = target_vp
			if DisplayServer.get_name() != "headless":
				_preview_vp.render_target_update_mode = SubViewport.UPDATE_ONCE

	# Turntable orbit buttons in bottom corners of 3D preview
	_buttons.append({"rect": Rect2(_preview_rect.position.x + 5.0, _preview_rect.end.y - 24.0, 24.0, 20.0), "action": "orbit", "payload": -35.0, "style": "normal", "icon": "chevron_left", "label": ""})
	_buttons.append({"rect": Rect2(_preview_rect.end.x - 29.0, _preview_rect.end.y - 24.0, 24.0, 20.0), "action": "orbit", "payload": 35.0, "style": "normal", "icon": "chevron_right", "label": ""})

	# If site conflict has a suggested_origin, add 1-click micro-shift pill inside floorplan box
	var sug_o: Array = _quote_cache.get("suggested_origin", []) as Array if _quote_cache.get("suggested_origin") is Array else []
	if not sug_o.is_empty() and _tab in ["structure", "exterior"]:
		_buttons.append({
			"rect": Rect2(_floorplan_rect.end.x - 70.0, _floorplan_rect.end.y - 22.0, 65.0, 18.0),
			"action": "apply_suggested_origin", "payload": sug_o,
			"style": "coral", "icon": "", "label": "微调宅基",
		})

	# Right column: 4 Tabs + Body + Footer
	var tab_h := 22.0 if _is_compact else 24.0
	var tab_gap := 4.0
	var tab_w := floorf((right_w - tab_gap * 3.0) / 4.0)
	for ti in range(TABS.size()):
		_tab_rects.append(Rect2(right_x + float(ti) * (tab_w + tab_gap), content_y, tab_w, tab_h))

	var body_y := content_y + tab_h + 6.0
	var foot_h := 26.0 if _tab in ["structure", "exterior"] else 0.0
	var body_h := content_h - tab_h - 6.0 - (foot_h + 6.0 if foot_h > 0.0 else 0.0)
	var body_r := Rect2(right_x, body_y, right_w, body_h)

	match _tab:
		"structure":
			_layout_structure_tab(body_r)
		"exterior":
			_layout_exterior_tab(body_r)
		"drafts":
			_layout_drafts_tab(body_r)
		"project":
			_layout_project_tab(body_r)

	if foot_h > 0.0:
		var fy := body_r.end.y + 6.0
		var b_reset_w := 52.0
		var b_draft_w := 68.0
		var b_cta_w := right_w - b_reset_w - b_draft_w - 8.0
		_buttons.append({"rect": Rect2(right_x, fy, b_reset_w, foot_h), "action": "reset_bp", "payload": null, "style": "normal", "icon": "", "label": "重置"})
		_buttons.append({"rect": Rect2(right_x + b_reset_w + 4.0, fy, b_draft_w, foot_h), "action": "save_draft", "payload": null, "style": "mint", "icon": "", "label": "存草案"})
		var cta_info := _compute_primary_cta()
		_buttons.append({"rect": Rect2(right_x + b_reset_w + b_draft_w + 8.0, fy, b_cta_w, foot_h), "action": String(cta_info["action"]), "payload": null, "style": String(cta_info["style"]), "icon": String(cta_info["icon"]), "label": String(cta_info["label"])})


func _compute_primary_cta() -> Dictionary:
	var ren: Variant = kernel.home.renovation
	if ren.is_under_construction():
		return {"action": "noop", "style": "locked", "icon": "hardhat", "label": "施工中"}
	var ch := String(_quote_cache.get("change_kind", "none"))
	var ok_q := bool(_quote_cache.get("ok", false))
	var fee := int(_quote_cache.get("fee_bells", 0))
	if ch == "none":
		if kernel.home.stage <= 0 and bool(_working_bp.get("is_tent", false)):
			return {"action": "set_footprint", "payload": [3, 3], "style": "coral", "icon": "home", "label": "建正式屋"}
		return {"action": "noop", "style": "locked", "icon": "check", "label": "当前一致"}
	if ch == "cosmetic":
		if kernel.home.stage <= 0:
			return {"action": "set_footprint", "payload": [3, 3], "style": "coral", "icon": "home", "label": "先建正式屋"}
		return {"action": "apply_cosmetic", "style": "coral", "icon": "palette", "label": "焕新 %sG" % IsleWalletScript.format_number(fee)}
	if not ok_q:
		return {"action": "noop", "style": "locked", "icon": "alert", "label": "方案有冲突"}
	if ren.is_preparing():
		return {"action": "revise_project", "style": "coral", "icon": "house_edit", "label": "更新工程"}
	return {"action": "create_project", "style": "coral", "icon": "hardhat", "label": "立项筹备"}


func _layout_structure_tab(br: Rect2) -> void:
	var ix := br.position.x + 8.0
	var iw := br.size.x - 16.0
	var y := br.position.y + 8.0
	var rh := 21.0 if _is_compact else 23.0
	var gap := 4.0

	# Row 1: Footprint 3x3..5x4 + Floors (1/2)
	var fp_x := ix + 34.0
	var fp_w := floorf((iw - 34.0 - 82.0 - gap * 5.0) / 4.0)
	for i in range(Blueprint.FOOTPRINT_TIERS.size()):
		var td := Blueprint.FOOTPRINT_TIERS[i]
		var tw := int(td["w"]); var th := int(td["h"])
		var is_cur := (not bool(_working_bp.get("is_tent", false))) and int(_working_bp["footprint_w"]) == tw and int(_working_bp["footprint_h"]) == th
		_buttons.append({
			"rect": Rect2(fp_x + float(i) * (fp_w + gap), y, fp_w, rh),
			"action": "set_footprint", "payload": [tw, th],
			"style": "mint" if is_cur else "normal", "active": is_cur, "icon": "", "label": "%d×%d" % [tw, th],
		})
	var fl_x := ix + iw - 78.0
	var cur_fl := int(_working_bp.get("floors", 1))
	for fl_i in [1, 2]:
		var fl_num := int(fl_i)
		var act_f: bool = (not bool(_working_bp.get("is_tent", false))) and (cur_fl == fl_num)
		_buttons.append({
			"rect": Rect2(fl_x + float(fl_num - 1) * 40.0, y, 38.0, rh),
			"action": "set_floors", "payload": fl_num,
			"style": "mint" if act_f else "normal", "active": act_f, "icon": "", "label": "一层" if fl_num == 1 else "二层",
		})

	# Row 2 & 3: 8 Room Slot Pills (4 per row)
	y += rh + 6.0
	var r_rooms: Dictionary = _working_bp.get("rooms", {}) as Dictionary
	var rw := floorf((iw - gap * 3.0) / 4.0)
	for ri in range(Blueprint.ROOM_SLOTS.size()):
		var rid := Blueprint.ROOM_SLOTS[ri]
		var col := ri % 4
		var row := ri / 4
		var on_r := r_rooms.has(rid)
		var sel_r := (_selected_room == rid)
		var st_r := "coral" if sel_r else ("mint" if on_r else "normal")
		_buttons.append({
			"rect": Rect2(ix + float(col) * (rw + gap), y + float(row) * (rh + 3.0), rw, rh),
			"action": "room_pill", "payload": rid,
			"style": st_r, "active": on_r, "icon": "", "label": String(ROOM_SHORT_ZH.get(rid, rid)),
		})

	# Row 4: Selected Room Size +/- & Toggle Off
	y += (rh + 3.0) * 2.0 + 5.0
	var sw_btn := 24.0
	var w_lbl_x := ix + 56.0
	_buttons.append({"rect": Rect2(w_lbl_x, y, sw_btn, rh), "action": "resize_room", "payload": ["w", -1.0], "style": "normal", "icon": "", "label": "-"})
	_buttons.append({"rect": Rect2(w_lbl_x + 74.0, y, sw_btn, rh), "action": "resize_room", "payload": ["w", 1.0], "style": "normal", "icon": "", "label": "+"})
	var d_lbl_x := w_lbl_x + 106.0
	_buttons.append({"rect": Rect2(d_lbl_x, y, sw_btn, rh), "action": "resize_room", "payload": ["d", -1.0], "style": "normal", "icon": "", "label": "-"})
	_buttons.append({"rect": Rect2(d_lbl_x + 74.0, y, sw_btn, rh), "action": "resize_room", "payload": ["d", 1.0], "style": "normal", "icon": "", "label": "+"})

	# Row 5: Partition, Garden Door, Stairs, Wing, Porch toggles
	y += rh + 5.0
	var rd: Dictionary = r_rooms.get(_selected_room, {}) as Dictionary
	var part_on := (rd.get("partition") is Dictionary) and bool((rd["partition"] as Dictionary).get("enabled", false))
	var gdoor_on := bool(rd.get("garden_door", false))
	var ext_d: Dictionary = _working_bp.get("exterior", {}) as Dictionary
	var wing_m := String(ext_d.get("wing_mode", "none"))
	var porch_on := bool(ext_d.get("recessed_porch", false))
	var st_side := String(_working_bp.get("stair_side", "right"))

	var fw5 := floorf((iw - gap * 4.0) / 5.0)
	_buttons.append({"rect": Rect2(ix, y, fw5, rh), "action": "toggle_partition", "payload": null, "style": "mint" if part_on else "normal", "active": part_on, "icon": "", "label": "隔断"})
	_buttons.append({"rect": Rect2(ix + (fw5 + gap), y, fw5, rh), "action": "toggle_garden_door", "payload": null, "style": "mint" if gdoor_on else ("normal" if _selected_room in ["left", "right"] else "locked"), "active": gdoor_on, "icon": "", "label": "院门"})
	_buttons.append({"rect": Rect2(ix + (fw5 + gap) * 2.0, y, fw5, rh), "action": "toggle_stairs", "payload": null, "style": "normal", "icon": "", "label": "梯·右" if st_side == "right" else "梯·左"})
	_buttons.append({"rect": Rect2(ix + (fw5 + gap) * 3.0, y, fw5, rh), "action": "cycle_wing", "payload": null, "style": "mint" if wing_m != "none" else "normal", "active": wing_m != "none", "icon": "", "label": String(WING_ZH.get(wing_m, "无翼"))})
	_buttons.append({"rect": Rect2(ix + (fw5 + gap) * 4.0, y, fw5, rh), "action": "toggle_porch", "payload": null, "style": "mint" if porch_on else "normal", "active": porch_on, "icon": "", "label": "门廊"})


func _layout_exterior_tab(br: Rect2) -> void:
	var ix := br.position.x + 8.0
	var iw := br.size.x - 16.0
	var y := br.position.y + 8.0
	var rh := 20.0 if _is_compact else 22.0
	var gap := 3.0

	# Row 1: 6 Style Families + Shuffle button (respects locked parts!)
	var shuf_w := 48.0
	var sf_w := floorf((iw - shuf_w - gap * 6.0) / 6.0)
	var cur_sf := String((_working_bp.get("exterior", {}) as Dictionary).get("style_family", "cottage"))
	for i in range(Blueprint.STYLE_FAMILIES.size()):
		var fam := Blueprint.STYLE_FAMILIES[i]
		var fid := String(fam["id"])
		var act := (fid == cur_sf)
		_buttons.append({
			"rect": Rect2(ix + float(i) * (sf_w + gap), y, sf_w, rh),
			"action": "apply_style_family", "payload": fid,
			"style": "mint" if act else "normal", "active": act, "icon": "", "label": String(fam["label"]).left(2),
		})
	_buttons.append({
		"rect": Rect2(ix + iw - shuf_w, y, shuf_w, rh),
		"action": "shuffle_style", "payload": null,
		"style": "coral", "icon": "", "label": "换一批",
	})

	# Rows 2..6: 2-column grid of 10 customizable exterior slots + per-slot Lock button!
	y += rh + 6.0
	var ext_d: Dictionary = _working_bp.get("exterior", {}) as Dictionary
	var slots := [
		{"k": "roof_type", "lbl": "顶:" + String(ROOF_TYPE_ZH.get(String(ext_d.get("roof_type", "gable")), "山墙"))},
		{"k": "roof_color", "lbl": "瓦:" + String(ROOF_COLOR_ZH.get(String(ext_d.get("roof_color", "terracotta")), "红陶"))},
		{"k": "theme", "lbl": "墙:" + String(EXT_THEME_ZH.get(String(ext_d.get("theme", "timber_cream")), "奶油木"))},
		{"k": "door_style", "lbl": "门:" + _opt_label(Blueprint.DOOR_OPTIONS, String(ext_d.get("door_style", "oak_classic"))).left(3)},
		{"k": "window_style", "lbl": "窗:" + _opt_label(Blueprint.WINDOW_OPTIONS, String(ext_d.get("window_style", "shutter_blue"))).left(3)},
		{"k": "awning_style", "lbl": "棚:" + _opt_label(Blueprint.AWNING_OPTIONS, String(ext_d.get("awning_style", "porch_default"))).left(3)},
		{"k": "crown_style", "lbl": "脊:" + _opt_label(Blueprint.CROWN_OPTIONS, String(ext_d.get("crown_style", "chimney_brick"))).left(3)},
		{"k": "lantern_style", "lbl": "灯:" + _opt_label(Blueprint.LANTERN_OPTIONS, String(ext_d.get("lantern_style", "wall_iron"))).left(3)},
		{"k": "yard_decor", "lbl": "院:" + _opt_label(Blueprint.YARD_DECOR_OPTIONS, String(ext_d.get("yard_decor", "flowerpots"))).left(3)},
		{"k": "flowerboxes", "lbl": "花箱:" + ("开" if bool(ext_d.get("flowerboxes", true)) else "关")},
	]
	var col_w := floorf((iw - 6.0) * 0.5)
	var lock_w := 24.0
	for si in range(slots.size()):
		var sd: Dictionary = slots[si]
		var col := si % 2
		var row := si / 2
		var sx := ix + float(col) * (col_w + 6.0)
		var sy := y + float(row) * (rh + 4.0)
		var k_s := String(sd["k"])
		var locked := bool(_locks.get(k_s, false))
		_buttons.append({
			"rect": Rect2(sx, sy, col_w - lock_w - 2.0, rh),
			"action": "cycle_ext_slot", "payload": k_s,
			"style": "normal", "icon": "", "label": String(sd["lbl"]),
		})
		_buttons.append({
			"rect": Rect2(sx + col_w - lock_w, sy, lock_w, rh),
			"action": "toggle_lock", "payload": k_s,
			"style": "mint" if locked else "normal", "active": locked, "icon": "", "label": "锁" if locked else "○",
		})


func _layout_drafts_tab(br: Rect2) -> void:
	var ren: Variant = kernel.home.renovation
	var ix := br.position.x + 8.0
	var iw := br.size.x - 16.0
	var y := br.position.y + 8.0
	var rh := 22.0
	var d_arr: Array = ren.drafts as Array
	var per_page := 4
	var total_pages := maxi(1, int(ceil(float(d_arr.size()) / float(per_page))))
	_draft_page = clampi(_draft_page, 0, total_pages - 1)
	if not d_arr.is_empty() and _get_selected_draft().is_empty():
		_selected_draft_id = String((d_arr[_draft_page * per_page] as Dictionary).get("id", ""))
		_quote_cache = kernel.call("renovation_quote", _get_preview_blueprint(), _get_preview_origin()) as Dictionary

	var start_i := _draft_page * per_page
	var end_i := mini(d_arr.size(), start_i + per_page)
	for i in range(start_i, end_i):
		var row_i := i - start_i
		var d := d_arr[i] as Dictionary
		var did := String(d.get("id", ""))
		var is_sel := (did == _selected_draft_id)
		var auth_tag := "主角" if String(d.get("author", "")) == "clover" else "自拟"
		var st_zh := String(DRAFT_STATUS_ZH.get(String(d.get("status", "draft")), "待审"))
		var lbl := "%s · %s [%s]" % [auth_tag, String(d.get("title", "草案")).left(8), st_zh]
		_buttons.append({
			"rect": Rect2(ix, y + float(row_i) * (rh + 3.0), iw, rh),
			"action": "select_draft", "payload": did,
			"style": "mint" if is_sel else "normal", "active": is_sel, "icon": "", "label": lbl,
		})

	if total_pages > 1:
		var py_nav := y + float(per_page) * (rh + 3.0) + 2.0
		_buttons.append({"rect": Rect2(ix, py_nav, 36.0, 18.0), "action": "draft_page", "payload": -1, "style": "normal" if _draft_page > 0 else "locked", "icon": "chevron_left", "label": ""})
		_buttons.append({"rect": Rect2(ix + iw - 36.0, py_nav, 36.0, 18.0), "action": "draft_page", "payload": 1, "style": "normal" if _draft_page < total_pages - 1 else "locked", "icon": "chevron_right", "label": ""})

	if not _selected_draft_id.is_empty():
		var ay := br.end.y - 52.0
		var bw := floorf((iw - 8.0) / 3.0)
		_buttons.append({"rect": Rect2(ix, ay, bw, 22.0), "action": "draft_load", "payload": _selected_draft_id, "style": "normal", "icon": "", "label": "载入编辑"})
		_buttons.append({"rect": Rect2(ix + bw + 4.0, ay, bw, 22.0), "action": "draft_approve", "payload": _selected_draft_id, "style": "coral", "icon": "", "label": "采纳立项"})
		_buttons.append({"rect": Rect2(ix + (bw + 4.0) * 2.0, ay, bw, 22.0), "action": "draft_review", "payload": [_selected_draft_id, "request_revision"], "style": "normal", "icon": "", "label": "请重做"})
		var ay2 := ay + 25.0
		_buttons.append({"rect": Rect2(ix, ay2, bw, 22.0), "action": "draft_review", "payload": [_selected_draft_id, "park"], "style": "normal", "icon": "", "label": "搁置"})
		_buttons.append({"rect": Rect2(ix + bw + 4.0, ay2, bw, 22.0), "action": "draft_review", "payload": [_selected_draft_id, "reject"], "style": "normal", "icon": "", "label": "拒绝"})
		_buttons.append({"rect": Rect2(ix + (bw + 4.0) * 2.0, ay2, bw, 22.0), "action": "draft_delete", "payload": _selected_draft_id, "style": "normal", "icon": "", "label": "删除"})


func _layout_project_tab(br: Rect2) -> void:
	var ren: Variant = kernel.home.renovation
	var ix := br.position.x + 8.0
	var iw := br.size.x - 16.0
	var y := br.position.y + 8.0
	var rh := 21.0

	if ren.is_preparing():
		var ap: Dictionary = ren.active_project as Dictionary
		# Deposit G row
		var dy := y + 20.0
		var bw3 := floorf((iw - 8.0) / 3.0)
		_buttons.append({"rect": Rect2(ix, dy, bw3, rh), "action": "deposit_g", "payload": 2000, "style": "normal", "icon": "", "label": "存2千G"})
		_buttons.append({"rect": Rect2(ix + bw3 + 4.0, dy, bw3, rh), "action": "deposit_g", "payload": 10000, "style": "normal", "icon": "", "label": "存1万G"})
		_buttons.append({"rect": Rect2(ix + (bw3 + 4.0) * 2.0, dy, bw3, rh), "action": "deposit_g_all", "payload": null, "style": "mint", "icon": "", "label": "存足款"})

		# Material rows OR inline explicit procurement confirmation bar (shows qty & total G BEFORE spending!)
		if not _pending_procure.is_empty():
			var py_c := dy + rh + 28.0
			_buttons.append({"rect": Rect2(ix, py_c, 26.0, 22.0), "action": "procure_qty", "payload": -1, "style": "normal", "icon": "", "label": "-"})
			_buttons.append({"rect": Rect2(ix + 78.0, py_c, 26.0, 22.0), "action": "procure_qty", "payload": 1, "style": "normal", "icon": "", "label": "+"})
			var rem_w := iw - 112.0
			var cf_w := floorf(rem_w * 0.64)
			var cc_w := rem_w - cf_w - 4.0
			_buttons.append({"rect": Rect2(ix + 110.0, py_c, cf_w, 22.0), "action": "procure_confirm", "payload": null, "style": "coral", "icon": "", "label": "确认代购"})
			_buttons.append({"rect": Rect2(ix + 110.0 + cf_w + 4.0, py_c, cc_w, 22.0), "action": "procure_cancel", "payload": null, "style": "normal", "icon": "", "label": "取消"})
		else:
			var req_m: Dictionary = ap.get("required_materials", {}) as Dictionary
			var res_m: Dictionary = ap.get("reserve_materials", {}) as Dictionary
			var ordered_mk := _sorted_material_keys(req_m, res_m)
			var my := dy + rh + 5.0
			var shown_m := 0
			for mid in ordered_mk:
				if shown_m >= 4:
					break
				var req_q := int(req_m[mid])
				var have_q := int(res_m.get(mid, 0))
				var pend_q := int(ren.call("get_pending_procurement_qty", mid))
				var need := maxi(0, req_q - have_q)
				var max_ord := maxi(0, req_q - have_q - pend_q)
				var btn_w := 44.0
				_buttons.append({"rect": Rect2(ix + iw - btn_w * 2.0 - 4.0, my, btn_w, 18.0), "action": "supply_mat", "payload": [mid, maxi(1, need)], "style": "mint" if need > 0 else "locked", "icon": "", "label": "自备"})
				_buttons.append({"rect": Rect2(ix + iw - btn_w, my, btn_w, 18.0), "action": "procure_begin", "payload": [mid, max_ord], "style": "normal" if max_ord > 0 else "locked", "icon": "", "label": "代购"})
				my += 19.0
				shown_m += 1

		# Loan toggle + Cancel + Start Construction row (below live settlement preview line)
		_sync_loan_toggle_for_active_project()
		var ay := dy + rh + 100.0
		var can_loan := (int(kernel.home.loan_balance) == 0)
		var lw := 76.0
		var cw := 52.0
		var sw := iw - lw - cw - 8.0
		var loan_lbl := ("已选补贷" if _use_loan else "无息补贷") if can_loan else "已有贷"
		_buttons.append({"rect": Rect2(ix, ay, lw, 22.0), "action": "toggle_loan", "payload": null, "style": "mint" if (_use_loan and can_loan) else ("normal" if can_loan else "locked"), "active": _use_loan and can_loan, "icon": "", "label": loan_lbl})
		_buttons.append({"rect": Rect2(ix + lw + 4.0, ay, cw, 22.0), "action": "cancel_project", "payload": null, "style": "normal", "icon": "", "label": "撤销"})
		var start_lbl := "再次确认开工" if not _reconfirm_hash.is_empty() else "确认开工"
		_buttons.append({"rect": Rect2(ix + lw + cw + 8.0, ay, sw, 22.0), "action": "start_construction", "payload": null, "style": "coral", "icon": "hardhat", "label": start_lbl})
	elif ren.is_under_construction():
		var pre_d: Dictionary = ren.can_deliver_construction_now(kernel.home, kernel.tile_map, kernel.onboarding, kernel.clock)
		if String(pre_d.get("reason", "")) == "delivery_site_blocked":
			_buttons.append({"rect": Rect2(ix, y + 66.0, iw, 24.0), "action": "retry_delivery", "payload": null, "style": "coral", "icon": "hardhat", "label": "障碍已清理 · 重新验收交付"})

	# Bottom section: Loan Repayment + Independent Storage + Free Temp Escrow (always visible!)
	var by := br.end.y - 54.0
	var bw_b := floorf((iw - 8.0) / 3.0)
	var has_loan := (int(kernel.home.loan_balance) > 0)
	_buttons.append({"rect": Rect2(ix, by, bw_b, 22.0), "action": "pay_loan", "payload": 10000, "style": "normal" if has_loan else "locked", "icon": "", "label": "还贷1万"})
	_buttons.append({"rect": Rect2(ix + bw_b + 4.0, by, bw_b, 22.0), "action": "pay_loan_all", "payload": null, "style": "mint" if has_loan else "locked", "icon": "", "label": "结清贷"})
	var esc_n := (ren.temp_escrow_items as Array).size()
	_buttons.append({"rect": Rect2(ix + (bw_b + 4.0) * 2.0, by, bw_b, 22.0), "action": "withdraw_escrow", "payload": null, "style": "coral" if esc_n > 0 else "locked", "icon": "", "label": "取收纳(%d)" % esc_n})

	var by2 := by + 26.0
	var next_st := Blueprint.get_next_storage_tier(kernel.home.get_storage_capacity())
	var st_lbl := "独立扩仓→%d格 (%sG)" % [int(next_st.get("capacity", 0)), IsleWalletScript.format_number(int(next_st.get("cost", 0)))] if not next_st.is_empty() else "个人仓储已达上限"
	_buttons.append({"rect": Rect2(ix, by2, iw, 22.0), "action": "upgrade_storage", "payload": null, "style": "mint" if (not next_st.is_empty() and kernel.home.stage >= 1) else "locked", "icon": "package", "label": st_lbl})


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if (event as InputEventKey).keycode == KEY_ESCAPE:
			close_modal()
			accept_event()
			return
	if event is InputEventMouseButton and event.pressed and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var mp := (event as InputEventMouseButton).position
		_compute_layout_and_buttons()
		if _close_rect.has_point(mp) or not _panel_rect.has_point(mp):
			close_modal()
			accept_event()
			return
		for ti in range(_tab_rects.size()):
			if _tab_rects[ti].has_point(mp):
				_tab = String(TABS[ti]["id"])
				_pending_procure = {}
				_status_banner = ""
				if _tab == "drafts" and kernel != null and _get_selected_draft().is_empty() and not (kernel.home.renovation.drafts as Array).is_empty():
					_selected_draft_id = String(((kernel.home.renovation.drafts as Array)[0] as Dictionary).get("id", ""))
				_refresh_quote_and_preview(true)
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw()
				accept_event()
				return
		for b in _buttons:
			if (b["rect"] as Rect2).has_point(mp):
				_handle_button(String(b["action"]), b["payload"])
				accept_event()
				return


func _handle_button(action: String, payload: Variant) -> void:
	if kernel == null or action == "noop":
		return
	var home: Variant = kernel.home
	var ren: Variant = home.renovation
	_status_banner = ""

	match action:
		"orbit":
			_orbit_yaw_deg = wrapf(_orbit_yaw_deg + float(payload), -180.0, 180.0)
			_rebuild_3d_preview(true)
		"apply_suggested_origin":
			var arr := payload as Array
			if arr.size() >= 2:
				_preferred_origin = Vector2i(int(arr[0]), int(arr[1]))
				_status_banner = "已微调宅基避开障碍"
				_refresh_quote_and_preview(false)
		"reset_bp":
			_working_bp = (home.call("get_effective_blueprint") as Dictionary).duplicate(true)
			_preferred_origin = Vector2i(-999, -999)
			_selected_room = "main"
			_refresh_quote_and_preview(true)
		"set_footprint":
			var p_arr := payload as Array
			_working_bp["is_tent"] = false
			_working_bp["footprint_w"] = int(p_arr[0])
			_working_bp["footprint_h"] = int(p_arr[1])
			_refresh_quote_and_preview(true)
		"set_floors":
			var fl := int(payload)
			_working_bp["is_tent"] = false
			_working_bp["floors"] = fl
			var rms: Dictionary = (_working_bp["rooms"] as Dictionary).duplicate(true)
			if fl >= 2 and not rms.has("upstairs"):
				rms["upstairs"] = {}
			elif fl < 2:
				rms.erase("upstairs"); rms.erase("upstairs_left"); rms.erase("upstairs_right")
			_working_bp["rooms"] = rms
			_working_bp["connections"] = Blueprint.build_default_connections(rms.keys())
			_refresh_quote_and_preview(true)
		"room_pill":
			var rid := String(payload)
			_working_bp["is_tent"] = false
			var rms: Dictionary = (_working_bp["rooms"] as Dictionary).duplicate(true)
			if not rms.has(rid):
				rms[rid] = {}
				if rid in ["upstairs", "upstairs_left", "upstairs_right"]:
					_working_bp["floors"] = 2
					if not rms.has("upstairs"):
						rms["upstairs"] = {}
				_selected_room = rid
			elif rid == _selected_room and rid != "main":
				rms.erase(rid)
				if rid == "upstairs":
					rms.erase("upstairs_left"); rms.erase("upstairs_right")
					_working_bp["floors"] = 1
				_selected_room = "main"
			else:
				_selected_room = rid
			_working_bp["rooms"] = rms
			_working_bp["connections"] = Blueprint.build_default_connections(rms.keys())
			_refresh_quote_and_preview(true)
		"resize_room":
			var pa := payload as Array
			var axis := String(pa[0]); var delta_m := float(pa[1])
			var rms: Dictionary = (_working_bp["rooms"] as Dictionary).duplicate(true)
			if rms.has(_selected_room):
				var rd: Dictionary = (rms[_selected_room] as Dictionary).duplicate(true)
				if axis == "w":
					rd["width_m"] = float(rd.get("width_m", 13.0)) + delta_m
				else:
					rd["depth_m"] = float(rd.get("depth_m", 9.6)) + delta_m
				rms[_selected_room] = rd
				_working_bp["rooms"] = rms
				_refresh_quote_and_preview(false)
		"toggle_partition":
			var rms: Dictionary = (_working_bp["rooms"] as Dictionary).duplicate(true)
			if rms.has(_selected_room):
				var rd: Dictionary = (rms[_selected_room] as Dictionary).duplicate(true)
				var p_on := (rd.get("partition") is Dictionary) and bool((rd["partition"] as Dictionary).get("enabled", false))
				rd["partition"] = {} if p_on else {"enabled": true, "x": 0.0, "end_z": -1.0, "return_m": 1.5}
				rms[_selected_room] = rd
				_working_bp["rooms"] = rms
				_refresh_quote_and_preview(false)
		"toggle_garden_door":
			if _selected_room in ["left", "right"]:
				var rms: Dictionary = (_working_bp["rooms"] as Dictionary).duplicate(true)
				if rms.has(_selected_room):
					var rd: Dictionary = (rms[_selected_room] as Dictionary).duplicate(true)
					rd["garden_door"] = not bool(rd.get("garden_door", false))
					rms[_selected_room] = rd
					_working_bp["rooms"] = rms
					_refresh_quote_and_preview(false)
		"toggle_stairs":
			_working_bp["stair_side"] = "left" if String(_working_bp.get("stair_side", "right")) == "right" else "right"
			_refresh_quote_and_preview(false)
		"cycle_wing":
			var tier := Blueprint.get_footprint_tier(int(_working_bp["footprint_w"]), int(_working_bp["footprint_h"]))
			var allowed: Array = tier["allow_wings"] as Array
			var ext := (_working_bp["exterior"] as Dictionary).duplicate(true)
			ext["wing_mode"] = _cycle_str(allowed, String(ext.get("wing_mode", "none")))
			_working_bp["exterior"] = ext
			_refresh_quote_and_preview(true)
		"toggle_porch":
			var ext := (_working_bp["exterior"] as Dictionary).duplicate(true)
			ext["recessed_porch"] = not bool(ext.get("recessed_porch", false))
			_working_bp["exterior"] = ext
			_refresh_quote_and_preview(true)
		"apply_style_family":
			var fid := String(payload)
			_working_bp = Blueprint.generate_style_proposal(_working_bp, fid, _style_seed, _locks)
			_refresh_quote_and_preview(true)
		"shuffle_style":
			_style_seed += 37
			var cur_sf := String((_working_bp["exterior"] as Dictionary).get("style_family", "cottage"))
			_working_bp = Blueprint.generate_style_proposal(_working_bp, cur_sf, _style_seed, _locks)
			_refresh_quote_and_preview(true)
		"toggle_lock":
			var lk := String(payload)
			_locks[lk] = not bool(_locks.get(lk, false))
		"cycle_ext_slot":
			var sk := String(payload)
			var ext := (_working_bp["exterior"] as Dictionary).duplicate(true)
			match sk:
				"roof_type": ext["roof_type"] = _cycle_str(Blueprint.ROOF_TYPE_OPTIONS, String(ext["roof_type"]))
				"roof_color": ext["roof_color"] = _cycle_str(Blueprint.ROOF_COLOR_TO_RAMP.keys(), String(ext["roof_color"]))
				"theme":
					ext["theme"] = _cycle_str(Blueprint.EXTERIOR_THEME_OPTIONS, String(ext["theme"]))
					ext["wall_ramp"] = ""; ext["trim_ramp"] = ""
				"door_style": ext["door_style"] = _cycle_opt(Blueprint.DOOR_OPTIONS, String(ext["door_style"]))
				"window_style": ext["window_style"] = _cycle_opt(Blueprint.WINDOW_OPTIONS, String(ext["window_style"]))
				"awning_style": ext["awning_style"] = _cycle_opt(Blueprint.AWNING_OPTIONS, String(ext["awning_style"]))
				"crown_style": ext["crown_style"] = _cycle_opt(Blueprint.CROWN_OPTIONS, String(ext["crown_style"]))
				"lantern_style": ext["lantern_style"] = _cycle_opt(Blueprint.LANTERN_OPTIONS, String(ext["lantern_style"]))
				"yard_decor": ext["yard_decor"] = _cycle_opt(Blueprint.YARD_DECOR_OPTIONS, String(ext["yard_decor"]))
				"flowerboxes": ext["flowerboxes"] = not bool(ext.get("flowerboxes", true))
			_working_bp["exterior"] = ext
			_refresh_quote_and_preview(true)
		"save_draft":
			var res: Dictionary = kernel.call("renovation_save_draft_op", "", "玩家改建草案", "", _working_bp, _preferred_origin)
			_status_banner = "已保存为免费草案" if bool(res.get("ok", false)) else "保存失败"
			if bool(res.get("ok", false)):
				_selected_draft_id = String((res.get("draft", {}) as Dictionary).get("id", ""))
		"apply_cosmetic":
			var res: Dictionary = kernel.call("renovation_apply_cosmetic_op", _working_bp)
			_status_banner = "外观已更新！" if bool(res.get("ok", false)) else _reason_zh(String(res.get("reason", "")))
			_refresh_quote_and_preview(true)
		"create_project":
			var res: Dictionary = kernel.call("renovation_create_project_op", "住宅改建工程", _working_bp, _preferred_origin)
			if bool(res.get("ok", false)):
				_use_loan = false
				_reconfirm_hash = ""
				_reconfirm_quote = {}
				_loan_project_id = String((res.get("project", {}) as Dictionary).get("id", ""))
				_tab = "project"
				_status_banner = "已立项！请筹备资金与建材"
			else:
				_status_banner = _reason_zh(String(res.get("reason", "")))
			_refresh_quote_and_preview(true)
		"revise_project":
			var res: Dictionary = kernel.call("renovation_revise_project_op", _working_bp, _preferred_origin)
			if bool(res.get("ok", false)):
				_reconfirm_hash = ""
				_reconfirm_quote = {}
				_tab = "project"
				_status_banner = "方案已改定，多余钱物已退回"
			else:
				_status_banner = _reason_zh(String(res.get("reason", "")))
			_refresh_quote_and_preview(true)
		"select_draft":
			_selected_draft_id = String(payload)
			_refresh_quote_and_preview(true)
		"draft_page":
			var d_arr_p: Array = ren.drafts as Array
			var pages_p := maxi(1, int(ceil(float(d_arr_p.size()) / 4.0)))
			_draft_page = clampi(_draft_page + int(payload), 0, pages_p - 1)
			if _draft_page * 4 < d_arr_p.size():
				_selected_draft_id = String((d_arr_p[_draft_page * 4] as Dictionary).get("id", ""))
			_refresh_quote_and_preview(true)
		"draft_load":
			var did := String(payload)
			for d in (ren.drafts as Array):
				if String((d as Dictionary).get("id", "")) == did:
					_working_bp = Blueprint.normalize_blueprint((d as Dictionary).get("blueprint", {}) as Dictionary)
					var po_a: Array = (d as Dictionary).get("preferred_origin", []) as Array if (d as Dictionary).get("preferred_origin") is Array else []
					_preferred_origin = Vector2i(int(po_a[0]), int(po_a[1])) if po_a.size() >= 2 else Vector2i(-999, -999)
					_tab = "structure"
					_refresh_quote_and_preview(true)
					break
		"draft_approve":
			var res: Dictionary = kernel.call("renovation_approve_draft_op", String(payload))
			if bool(res.get("ok", false)):
				_use_loan = false
				_reconfirm_hash = ""
				_reconfirm_quote = {}
				_loan_project_id = String((res.get("project", {}) as Dictionary).get("id", ""))
				_tab = "project"
				_status_banner = "草案已立项进入筹备！"
			else:
				_status_banner = _reason_zh(String(res.get("reason", "")))
			_refresh_quote_and_preview(true)
		"draft_review":
			var pa := payload as Array
			var res: Dictionary = kernel.call("renovation_review_draft_op", String(pa[0]), String(pa[1]), "")
			_status_banner = "已更新草案审核状态" if bool(res.get("ok", false)) else _reason_zh(String(res.get("reason", "")))
		"draft_delete":
			var res: Dictionary = kernel.call("renovation_delete_draft_op", String(payload))
			if bool(res.get("ok", false)):
				_selected_draft_id = ""
				_status_banner = "已删除草案"
				_refresh_quote_and_preview(true)
		"deposit_g":
			var res: Dictionary = kernel.call("renovation_deposit_funds_op", int(payload))
			_status_banner = "已存入工程专款" if bool(res.get("ok", false)) else _reason_zh(String(res.get("reason", "")))
		"deposit_g_all":
			if ren.is_preparing():
				var rem_b := maxi(0, int(ren.active_project["fee_bells"]) - int(ren.active_project["reserve_bells"]))
				if rem_b > 0:
					var res: Dictionary = kernel.call("renovation_deposit_funds_op", rem_b)
					_status_banner = "工程款已存足！" if bool(res.get("ok", false)) else _reason_zh(String(res.get("reason", "")))
		"supply_mat":
			var pa := payload as Array
			var res: Dictionary = kernel.call("renovation_deposit_materials_op", String(pa[0]), int(pa[1]))
			_status_banner = "已自备 %d 份建材" % int(res.get("deposited", 0)) if bool(res.get("ok", false)) else _reason_zh(String(res.get("reason", "")))
		"procure_begin":
			var pa := payload as Array
			var mid_p := String(pa[0])
			var max_q := int(pa[1])
			if max_q > 0 and Blueprint.MATERIAL_UNIT_PRICE_G.has(mid_p):
				_pending_procure = {
					"item_id": mid_p,
					"qty": mini(4, max_q),
					"max_qty": max_q,
					"unit_price": int(Blueprint.MATERIAL_UNIT_PRICE_G[mid_p]),
				}
		"procure_qty":
			if not _pending_procure.is_empty():
				_pending_procure["qty"] = clampi(int(_pending_procure["qty"]) + int(payload), 1, int(_pending_procure["max_qty"]))
		"procure_cancel":
			_pending_procure = {}
		"procure_confirm":
			if not _pending_procure.is_empty():
				var mid_c := String(_pending_procure["item_id"])
				var qty_c := int(_pending_procure["qty"])
				var res: Dictionary = kernel.call("renovation_commission_procurement_op", mid_c, qty_c)
				_pending_procure = {}
				_status_banner = "已委托代购 %s×%d（%sG），明晨起随船运达" % [String(MAT_SHORT_ZH.get(mid_c, mid_c)), qty_c, IsleWalletScript.format_number(int(res.get("cost", 0)))] if bool(res.get("ok", false)) else _reason_zh(String(res.get("reason", "")))
		"retry_delivery":
			var rd_res: Dictionary = kernel.call("check_and_deliver_house_renovation")
			if bool(rd_res.get("delivered", false)):
				_status_banner = "住宅改建已完工交付！"
			elif String(rd_res.get("reason", "")) == "delivery_site_blocked":
				_status_banner = "扩建区域仍有障碍，请清理后重试"
			else:
				_status_banner = _reason_zh(String(rd_res.get("reason", "")))
			_refresh_quote_and_preview(true)
		"toggle_loan":
			_sync_loan_toggle_for_active_project()
			if int(home.loan_balance) == 0:
				_use_loan = not _use_loan
		"cancel_project":
			var res: Dictionary = kernel.call("renovation_cancel_project_op")
			if bool(res.get("ok", false)):
				_use_loan = false
				_loan_project_id = ""
				_reconfirm_hash = ""
				_reconfirm_quote = {}
			_status_banner = "已撤案，退回 %sG" % IsleWalletScript.format_number(int(res.get("refunded_total_bells", 0))) if bool(res.get("ok", false)) else _reason_zh(String(res.get("reason", "")))
			_refresh_quote_and_preview(true)
		"start_construction":
			_sync_loan_toggle_for_active_project()
			var use_hash := _reconfirm_hash if not _reconfirm_hash.is_empty() else String(ren.active_project.get("quote_hash", ""))
			var res: Dictionary = kernel.call("renovation_start_construction_op", use_hash, _use_loan)
			if bool(res.get("ok", false)):
				_use_loan = false
				_loan_project_id = ""
				_reconfirm_hash = ""
				_reconfirm_quote = {}
				_status_banner = "改建已开工！原住宅照常可用"
			elif String(res.get("reason", "")) == "reconfirmation_required":
				var lq: Dictionary = res.get("latest_quote", {}) as Dictionary
				_reconfirm_hash = String(lq.get("quote_hash", ""))
				_reconfirm_quote = lq.duplicate(true)
				_status_banner = "报价或场地有变，请核对结算后再确认开工"
			else:
				_status_banner = _reason_zh(String(res.get("reason", "")))
			_refresh_quote_and_preview(true)
		"pay_loan":
			var amt := int(payload)
			var res_p: Dictionary = kernel.session.commit_op("player", "pay_loan_renovation", func() -> Dictionary:
				var p1: Dictionary = home.pay_loan(amt, kernel.wallet, false, kernel.nook_miles)
				if not bool(p1.get("ok", false)):
					return home.pay_loan(amt, kernel.wallet, true, kernel.nook_miles)
				return p1
			)
			_status_banner = "已还款 %sG" % IsleWalletScript.format_number(int(res_p.get("paid", 0))) if bool(res_p.get("ok", false)) else _reason_zh(String(res_p.get("reason", "")))
		"pay_loan_all":
			var bal := int(home.loan_balance)
			if bal > 0:
				var res_a: Dictionary = kernel.session.commit_op("player", "pay_loan_all_renovation", func() -> Dictionary:
					var pocket_part := mini(bal, kernel.wallet.pocket_bells)
					if pocket_part > 0:
						home.pay_loan(pocket_part, kernel.wallet, false, kernel.nook_miles)
					if home.loan_balance > 0:
						return home.pay_loan(home.loan_balance, kernel.wallet, true, kernel.nook_miles)
					return {"ok": true, "paid": pocket_part}
				)
				_status_banner = "房贷已全部结清！" if bool(res_a.get("ok", false)) else _reason_zh(String(res_a.get("reason", "")))
		"upgrade_storage":
			var res_s: Dictionary = kernel.call("renovation_upgrade_storage_op")
			_status_banner = "个人仓储已扩容至 %d 格！" % home.get_storage_capacity() if bool(res_s.get("ok", false)) else _reason_zh(String(res_s.get("reason", "")))
		"withdraw_escrow":
			var res_e: Dictionary = kernel.call("renovation_withdraw_escrow_op", 0, true)
			_status_banner = "已取回 1 件暂存家具" if bool(res_e.get("ok", false)) else _reason_zh(String(res_e.get("reason", "")))
	queue_redraw()


static func _reason_zh(r: String) -> String:
	match r:
		"insufficient_bells": return "余额 G 不足"
		"insufficient_down_payment": return "首付不足工程款三成"
		"existing_loan_unpaid": return "尚有未还房贷，请先结清或全款改建"
		"materials_incomplete": return "建材尚未备齐（待到船后可开工）"
		"project_already_active": return "已有进行中的改建工程"
		"insufficient_unprotected_materials": return "背包与仓库中无可用未锁定材料"
		"storage_and_pocket_full": return "仓库和口袋均已满"
		"reconfirmation_required": return "方案或报价已变更，请重新确认"
		"wallet_and_abd_full": return "钱包与存款已达上限，无法退回余额"
		"delivery_site_blocked": return "扩建占地有新增障碍，请移开后再交付"
		"clock_rolled_back": return "时间异常，暂无法开工"
		_: return "操作暂不可用"


func _draw() -> void:
	if not is_open or kernel == null:
		return
	_compute_layout_and_buttons()
	var f := M.get_body_font()
	if f == null:
		return

	draw_rect(Rect2(Vector2.ZERO, size), M.COL_BACKDROP, true)
	M.draw_chassis(self, _panel_rect, true, M.COL_PANEL)

	var px := _panel_rect.position.x
	var py := _panel_rect.position.y
	var pad := 8.0 if _is_compact else 12.0

	# Header
	M.draw_rainbow_emblem(self, Vector2(px + pad, py + pad + 3.0), 9.0)
	M.draw_text(self, f, Vector2(px + pad + 26.0, py + pad + 15.0), "住宅改建", HORIZONTAL_ALIGNMENT_LEFT, 120.0, 12 if _is_compact else 14, M.COL_INK_DEEP, true)
	var total_g: int = int(kernel.wallet.pocket_bells) + int(kernel.wallet.abd_bells)
	var g_str := "%sG" % IsleWalletScript.format_number(total_g)
	var g_w := clampf(M.measure_text_px(g_str, 12) + 46.0, 88.0, 156.0)
	M.draw_badge_pill(self, Rect2(_close_rect.position.x - g_w - 6.0, py + pad + 1.0, g_w, _close_rect.size.y - 2.0), "coin", g_str)
	M.draw_icon_keycap(self, _close_rect, "close", "", "normal")

	# Left Column Top: Live 3D Exterior Preview Viewport
	M.draw_lcd_screen(self, _preview_rect, false, false)
	if _preview_vp != null and DisplayServer.get_name() != "headless":
		var tex := _preview_vp.get_texture()
		if tex != null:
			draw_texture_rect(tex, _preview_rect.grow(-3.0), false)
	var pbp := _get_preview_blueprint()
	var pv_badge := "帐篷" if bool(pbp.get("is_tent", false)) else ("%d×%d · %d层" % [int(pbp["footprint_w"]), int(pbp["footprint_h"]), int(pbp["floors"])])
	var pv_bw := clampf(M.measure_text_px(pv_badge, 12) + 48.0, 84.0, _preview_rect.size.x - 12.0)
	M.draw_badge_pill(self, Rect2(_preview_rect.position.x + 6.0, _preview_rect.position.y + 5.0, pv_bw, 18.0), "home", pv_badge)

	# Left Column Bottom: 2D Floorplan & Conflict Schematic
	M.draw_lcd_screen(self, _floorplan_rect, false, true)
	_draw_floorplan_schematic(f, _floorplan_rect, pbp)

	# Right Column Tabs
	var ren: Variant = kernel.home.renovation
	for ti in range(TABS.size()):
		var td := TABS[ti]
		var tid := String(td["id"])
		var act := (tid == _tab)
		var lbl := String(td["label"])
		if tid == "drafts" and not (ren.drafts as Array).is_empty():
			lbl += "%d" % (ren.drafts as Array).size()
		elif tid == "project" and ren.has_active_project():
			lbl += "·"
		M.draw_icon_keycap(self, _tab_rects[ti], String(td["icon"]), lbl, "mint" if act else "normal", act)

	# Right Column Body LCD
	var body_y := _tab_rects[0].end.y + 6.0
	var foot_h := 26.0 if _tab in ["structure", "exterior"] else 0.0
	var body_h := _panel_rect.end.y - pad - body_y - (foot_h + 6.0 if foot_h > 0.0 else 0.0)
	var body_r := Rect2(_tab_rects[0].position.x, body_y, _panel_rect.end.x - pad - _tab_rects[0].position.x, body_h)
	M.draw_lcd_screen(self, body_r, false, true)

	match _tab:
		"structure": _draw_structure_info(f, body_r)
		"exterior": _draw_exterior_info(f, body_r)
		"drafts": _draw_drafts_info(f, body_r)
		"project": _draw_project_info(f, body_r)

	# Draw all interactive keycaps cleanly on top
	for b in _buttons:
		var r := b["rect"] as Rect2
		var sty := String(b.get("style", "normal"))
		var act_b := bool(b.get("active", false))
		var ic := String(b.get("icon", ""))
		var lbl := String(b.get("label", ""))
		if not ic.is_empty():
			M.draw_icon_keycap(self, r, ic, lbl, sty, act_b)
		else:
			var rf := M.draw_keycap(self, r, sty, act_b, false)
			var ink := M.COL_ON_INK if sty == "mint" else (M.COL_HOT_INK if sty == "coral" else (M.COL_SCREEN_DIM if sty == "locked" else M.COL_INK_DEEP))
			M.draw_text(self, f, Vector2(rf.position.x + 2.0, M.text_baseline_y(rf.position.y, rf.size.y, 12)), M.fit_text_px(lbl, rf.size.x - 4.0, 12), HORIZONTAL_ALIGNMENT_CENTER, rf.size.x - 4.0, 12, ink)

	# Transient status feedback pill at top-center of modal if present
	if not _status_banner.is_empty():
		var sw := clampf(M.measure_text_px(_status_banner, 12) + 28.0, 120.0, _panel_rect.size.x - 40.0)
		var sr := Rect2(roundf(_panel_rect.position.x + (_panel_rect.size.x - sw) * 0.5), _panel_rect.end.y - 24.0, sw, 20.0)
		M.draw_badge_pill(self, sr, "sparkle", _status_banner, Color("#FFF7E4"), M.COL_GOLD, M.COL_INK_DEEP)


func _draw_floorplan_schematic(f: Font, fr: Rect2, bp: Dictionary) -> void:
	var rms: Dictionary = bp.get("rooms", {}) as Dictionary
	var cx := fr.position.x + fr.size.x * 0.5
	var cy := fr.position.y + fr.size.y * 0.48
	var slots_pos := {
		"main": Rect2(cx - 22.0, cy - 11.0, 44.0, 24.0),
		"back": Rect2(cx - 18.0, cy - 34.0, 36.0, 19.0),
		"left": Rect2(cx - 60.0, cy - 10.0, 34.0, 22.0),
		"right": Rect2(cx + 26.0, cy - 10.0, 34.0, 22.0),
		"upstairs": Rect2(cx + 64.0, cy - 28.0, 28.0, 18.0),
		"upstairs_left": Rect2(cx + 64.0, cy - 8.0, 28.0, 14.0),
		"upstairs_right": Rect2(cx + 64.0, cy + 8.0, 28.0, 14.0),
		"basement": Rect2(cx - 92.0, cy - 26.0, 28.0, 18.0),
	}
	# Keep schematic compact inside fr with crisp breathing gaps at 540x360!
	var sx_lim := fr.size.x * 0.45
	if sx_lim < 94.0:
		var c1 := fr.position.x + fr.size.x * 0.42
		var cy1 := fr.position.y + fr.size.y * 0.50
		slots_pos["main"] = Rect2(c1 - 18.0, cy1 - 10.0, 36.0, 22.0)
		slots_pos["back"] = Rect2(c1 - 16.0, cy1 - 31.0, 32.0, 18.0)
		slots_pos["left"] = Rect2(c1 - 50.0, cy1 - 9.0, 29.0, 20.0)
		slots_pos["right"] = Rect2(c1 + 21.0, cy1 - 9.0, 29.0, 20.0)
		slots_pos["upstairs"] = Rect2(fr.end.x - 34.0, fr.position.y + 7.0, 28.0, 15.0)
		slots_pos["upstairs_left"] = Rect2(fr.end.x - 34.0, fr.position.y + 24.0, 28.0, 14.0)
		slots_pos["upstairs_right"] = Rect2(fr.end.x - 34.0, fr.position.y + 40.0, 28.0, 14.0)
		slots_pos["basement"] = Rect2(fr.position.x + 6.0, fr.position.y + 7.0, 28.0, 15.0)
	for rid in Blueprint.ROOM_SLOTS:
		var r: Rect2 = slots_pos[rid] as Rect2
		var on_r := rms.has(rid)
		var sel := (rid == _selected_room and _tab == "structure")
		var bg := Color("#FFE6D6") if sel else (Color("#DFF2E4") if on_r else Color("#EFEAD9"))
		var bd := M.COL_HOT if sel else (M.COL_METER if on_r else M.COL_RULE)
		draw_rect(r, bd, true)
		draw_rect(r.grow(-1.0), bg, true)
		M.draw_text(self, f, Vector2(r.position.x, M.text_baseline_y(r.position.y, r.size.y, 12)), String(ROOM_SHORT_ZH.get(rid, rid)).left(2), HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 12, M.COL_INK_DEEP if on_r else M.COL_SCREEN_DIM)

	# Conflict / Displaced summary bar along bottom of floorplan
	var site_confs: Array = _quote_cache.get("site_conflicts", []) as Array if _quote_cache.get("site_conflicts") is Array else []
	var disp: Array = _quote_cache.get("displaced_furniture", []) as Array if _quote_cache.get("displaced_furniture") is Array else []
	var errs: Array = _quote_cache.get("errors", []) as Array if _quote_cache.get("errors") is Array else []
	var summary := "布局合规 · 可施工"
	var col_s := M.COL_ACCENT_TEXT
	if not site_confs.is_empty():
		summary = String((site_confs[0] as Dictionary).get("label", "室外场地冲突"))
		col_s = M.COL_DANGER
	elif not errs.is_empty():
		summary = "房间数或面积超限"
		col_s = M.COL_DANGER
	elif not disp.is_empty():
		summary = "有 %d 件家具将免费暂存" % disp.size()
		col_s = Color("#946834")
	var has_shift_btn := (_quote_cache.get("suggested_origin", []) is Array) and (_quote_cache.get("suggested_origin", []) as Array).size() == 2
	var sum_w := fr.size.x - (76.0 if has_shift_btn else 12.0)
	M.draw_text(self, f, Vector2(fr.position.x + 6.0, fr.end.y - 7.0), M.fit_text_px(summary, sum_w, 12), HORIZONTAL_ALIGNMENT_LEFT, sum_w, 12, col_s)


func _draw_structure_info(f: Font, br: Rect2) -> void:
	var ix := br.position.x + 8.0
	var iw := br.size.x - 16.0
	var y := br.position.y + 8.0
	var rh := 21.0 if _is_compact else 23.0
	M.draw_text(self, f, Vector2(ix, M.text_baseline_y(y, rh, 12)), "占地", HORIZONTAL_ALIGNMENT_LEFT, 32.0, 12, M.COL_SCREEN_DIM)

	var row4_y := y + rh + 6.0 + (rh + 3.0) * 2.0 + 5.0
	var rms: Dictionary = _working_bp.get("rooms", {}) as Dictionary
	var rd: Dictionary = rms.get(_selected_room, {}) as Dictionary
	var rlbl := String(ROOM_SHORT_ZH.get(_selected_room, "主厅"))
	M.draw_text(self, f, Vector2(ix, M.text_baseline_y(row4_y, rh, 12)), rlbl, HORIZONTAL_ALIGNMENT_LEFT, 52.0, 12, M.COL_INK_DEEP, true)
	M.draw_text(self, f, Vector2(ix + 82.0, M.text_baseline_y(row4_y, rh, 12)), "宽%.0fm" % float(rd.get("width_m", 13.0)), HORIZONTAL_ALIGNMENT_CENTER, 46.0, 12, M.COL_INK_DEEP)
	M.draw_text(self, f, Vector2(ix + 188.0, M.text_baseline_y(row4_y, rh, 12)), "深%.0fm" % float(rd.get("depth_m", 9.6)), HORIZONTAL_ALIGNMENT_CENTER, 46.0, 12, M.COL_INK_DEEP)

	# Quote summary along bottom of structure LCD (wraps materials cleanly onto 2 lines if needed!)
	var mats: Dictionary = _quote_cache.get("materials", {}) as Dictionary if _quote_cache.get("materials") is Dictionary else {}
	var m_parts: Array[String] = []
	for mk in mats.keys():
		m_parts.append("%s×%d" % [String(MAT_SHORT_ZH.get(String(mk), String(mk))), int(mats[mk])])
	var m_str := "建材: " + (" ".join(m_parts) if not m_parts.is_empty() else "无需建材")
	var need_wrap := M.measure_text_px(m_str, 12) > iw and m_parts.size() > 3
	var qy := br.end.y - (56.0 if need_wrap else 42.0)
	M.draw_hairline(self, ix, qy - 6.0, iw)
	var fee := int(_quote_cache.get("fee_bells", 0))
	var dur := int(_quote_cache.get("duration_sec", 0))
	var ch := String(_quote_cache.get("change_kind", "none"))
	var ch_zh := "结构工程" if ch == "structural" else ("纯外观" if ch == "cosmetic" else "无变更")
	M.draw_text(self, f, Vector2(ix, qy + 10.0), "%s · %sG · 工期 %s" % [ch_zh, IsleWalletScript.format_number(fee), _format_dur_zh(dur)], HORIZONTAL_ALIGNMENT_LEFT, iw, 12, M.COL_INK_DEEP, true)
	if need_wrap:
		var mid_i := int(ceil(float(m_parts.size()) * 0.5))
		var l1 := "建材: " + " ".join(m_parts.slice(0, mid_i))
		var l2 := "     " + " ".join(m_parts.slice(mid_i, m_parts.size()))
		M.draw_text(self, f, Vector2(ix, qy + 27.0), M.fit_text_px(l1, iw, 12), HORIZONTAL_ALIGNMENT_LEFT, iw, 12, M.COL_SCREEN_DIM)
		M.draw_text(self, f, Vector2(ix, qy + 42.0), M.fit_text_px(l2, iw, 12), HORIZONTAL_ALIGNMENT_LEFT, iw, 12, M.COL_SCREEN_DIM)
	else:
		M.draw_text(self, f, Vector2(ix, qy + 28.0), M.fit_text_px(m_str, iw, 12), HORIZONTAL_ALIGNMENT_LEFT, iw, 12, M.COL_SCREEN_DIM)


func _draw_exterior_info(f: Font, br: Rect2) -> void:
	var ix := br.position.x + 8.0
	var iw := br.size.x - 16.0
	var qy := br.end.y - 22.0
	M.draw_hairline(self, ix, qy - 12.0, iw)
	var ch := String(_quote_cache.get("change_kind", "none"))
	var fee := int(_quote_cache.get("fee_bells", 0))
	var info := "纯外观焕新保留房间与家具 · %sG" % IsleWalletScript.format_number(fee) if ch == "cosmetic" else ("含结构变更，需立项施工" if ch == "structural" else "点选上方部件或风格生成外观")
	M.draw_text(self, f, Vector2(ix, qy), M.fit_text_px(info, iw, 12), HORIZONTAL_ALIGNMENT_LEFT, iw, 12, M.COL_ACCENT_TEXT if ch == "cosmetic" else M.COL_SCREEN_DIM)


func _draw_drafts_info(f: Font, br: Rect2) -> void:
	var ren: Variant = kernel.home.renovation
	var ix := br.position.x + 8.0
	var iw := br.size.x - 16.0
	var d_arr: Array = ren.drafts as Array
	if d_arr.is_empty():
		M.draw_text(self, f, Vector2(ix, br.position.y + 42.0), "暂无草案，可在结构/外观页保存或等待主角提案", HORIZONTAL_ALIGNMENT_CENTER, iw, 12, M.COL_SCREEN_DIM)
		return
	var total_pages := maxi(1, int(ceil(float(d_arr.size()) / 4.0)))
	if total_pages > 1:
		var py_nav := br.position.y + 8.0 + 4.0 * 25.0 + 14.0
		M.draw_text(self, f, Vector2(ix, py_nav), "第 %d / %d 页（共 %d 份）" % [_draft_page + 1, total_pages, d_arr.size()], HORIZONTAL_ALIGNMENT_CENTER, iw, 12, M.COL_SCREEN_DIM)
	var dd := _get_selected_draft()
	if not dd.is_empty():
		# Show live-recomputed _quote_cache so fee, conflicts & displaced furniture ALWAYS match preview!
		var iy := br.end.y - 86.0
		M.draw_hairline(self, ix, iy - 6.0, iw)
		var note := String(dd.get("note", ""))
		if note.is_empty():
			note = "未填写说明"
		M.draw_text(self, f, Vector2(ix, iy + 9.0), M.fit_text_px("备注: " + note, iw, 12), HORIZONTAL_ALIGNMENT_LEFT, iw, 12, M.COL_INK_DEEP)
		var disp_n := (_quote_cache.get("displaced_furniture", []) as Array).size()
		var qline := "报价 %sG · %s · 暂存%d件" % [IsleWalletScript.format_number(int(_quote_cache.get("fee_bells", 0))), "合规" if bool(_quote_cache.get("ok", false)) else "有冲突", disp_n]
		M.draw_text(self, f, Vector2(ix, iy + 25.0), M.fit_text_px(qline, iw, 12), HORIZONTAL_ALIGNMENT_LEFT, iw, 12, M.COL_ACCENT_TEXT if bool(_quote_cache.get("ok", false)) else M.COL_DANGER)


static func _sorted_material_keys(req_m: Dictionary, res_m: Dictionary) -> Array[String]:
	var incomplete: Array[String] = []
	var complete: Array[String] = []
	for mk in req_m.keys():
		var mid := String(mk)
		if int(res_m.get(mid, 0)) < int(req_m[mid]):
			incomplete.append(mid)
		else:
			complete.append(mid)
	incomplete.sort()
	complete.sort()
	var out: Array[String] = []
	for a in incomplete:
		out.append(a)
	for b in complete:
		out.append(b)
	return out


func _draw_project_info(f: Font, br: Rect2) -> void:
	var ren: Variant = kernel.home.renovation
	var ix := br.position.x + 8.0
	var iw := br.size.x - 16.0
	var y := br.position.y + 8.0

	if ren.is_preparing():
		var settle := get_start_settlement_preview()
		var ap: Dictionary = ren.active_project as Dictionary
		var fee := int(settle.get("fee_bells", ap.get("fee_bells", 0)))
		var res_b := int(settle.get("reserve_bells", ap.get("reserve_bells", 0)))
		var min_d := int(settle.get("min_down_payment", ap.get("min_loan_down_payment", 0)))
		M.draw_text(self, f, Vector2(ix, y + 12.0), M.fit_text_px("筹备中 · 专款 %s/%sG (首付≥%sG)" % [IsleWalletScript.format_number(res_b), IsleWalletScript.format_number(fee), IsleWalletScript.format_number(min_d)], iw, 12), HORIZONTAL_ALIGNMENT_LEFT, iw, 12, M.COL_INK_DEEP, true)

		if not _pending_procure.is_empty():
			var p_mid := String(_pending_procure["item_id"])
			var p_qty := int(_pending_procure["qty"])
			var p_unit := int(_pending_procure["unit_price"])
			var p_tot := p_qty * p_unit
			var cy := y + 48.0
			M.draw_text(self, f, Vector2(ix, cy + 10.0), M.fit_text_px("委托代购 %s（单价%dG · 随晨船分批运达）" % [String(MAT_SHORT_ZH.get(p_mid, p_mid)), p_unit], iw, 12), HORIZONTAL_ALIGNMENT_LEFT, iw, 12, M.COL_INK_DEEP, true)
			M.draw_text(self, f, Vector2(ix + 28.0, cy + 36.0), "×%d" % p_qty, HORIZONTAL_ALIGNMENT_CENTER, 48.0, 12, M.COL_INK_DEEP, true)
			M.draw_text(self, f, Vector2(ix, cy + 56.0), "实际总价: %sG（不占个人仓库）" % IsleWalletScript.format_number(p_tot), HORIZONTAL_ALIGNMENT_LEFT, iw, 12, M.COL_ACCENT_TEXT, true)
		else:
			var req_m: Dictionary = ap.get("required_materials", {}) as Dictionary
			var res_m: Dictionary = ap.get("reserve_materials", {}) as Dictionary
			var ordered_mk := _sorted_material_keys(req_m, res_m)
			var my := y + 46.0
			var shown_m := 0
			for mid in ordered_mk:
				if shown_m >= 4:
					break
				var have_q := int(res_m.get(mid, 0))
				var req_q := int(req_m[mid])
				var pend_q := int(ren.call("get_pending_procurement_qty", mid))
				var m_txt := "%s %d/%d" % [String(MAT_SHORT_ZH.get(mid, mid)), have_q, req_q]
				if pend_q > 0:
					m_txt += " (在途%d)" % pend_q
				M.draw_text(self, f, Vector2(ix, my + 12.0), m_txt, HORIZONTAL_ALIGNMENT_LEFT, iw - 96.0, 12, M.COL_ACCENT_TEXT if have_q >= req_q else M.COL_INK_DEEP)
				my += 19.0
				shown_m += 1

		# Always show exact pre-start payment & loan breakdown right above the Start Construction row!
		var rh_p := 21.0 if _is_compact else 22.0
		var sy_p := (y + 20.0) + rh_p + 94.0
		var pay_n := int(settle.get("pay_now", 0))
		var bor_n := int(settle.get("borrow_amount", 0))
		var ref_n := int(settle.get("refund_excess", 0))
		var s_line := ""
		var s_col := M.COL_INK_DEEP
		if bool(settle.get("use_loan", false)):
			s_line = "开工结算: 另付 %sG · 无息借 %sG" % [IsleWalletScript.format_number(pay_n), IsleWalletScript.format_number(bor_n)]
			s_col = Color("#946834") if bor_n > 0 else M.COL_ACCENT_TEXT
		else:
			s_line = "开工结算: 另付 %sG · 借款 0G" % IsleWalletScript.format_number(pay_n)
			s_col = M.COL_ACCENT_TEXT if pay_n == 0 else M.COL_INK_DEEP
		if ref_n > 0:
			s_line += " (退 %sG)" % IsleWalletScript.format_number(ref_n)
		M.draw_text(self, f, Vector2(ix, sy_p), M.fit_text_px(s_line, iw, 12), HORIZONTAL_ALIGNMENT_LEFT, iw, 12, s_col, true)
	elif ren.is_under_construction():
		var ap2: Dictionary = ren.active_project as Dictionary
		var rem_s := int(ren.call("get_remaining_construction_sec", kernel.clock))
		var tot_s := maxi(1, int(ap2.get("duration_sec", 1)))
		var pct := clampf(1.0 - float(rem_s) / float(tot_s), 0.0, 1.0)
		var pre_d: Dictionary = ren.can_deliver_construction_now(kernel.home, kernel.tile_map, kernel.onboarding, kernel.clock)
		var blocked_d := (String(pre_d.get("reason", "")) == "delivery_site_blocked")
		M.draw_text(self, f, Vector2(ix, y + 16.0), ("待清障碍 · %s" if blocked_d else "施工中 · %s") % String(ap2.get("title", "住宅改建")), HORIZONTAL_ALIGNMENT_LEFT, iw, 12, M.COL_DANGER if blocked_d else M.COL_INK_DEEP, true)
		M.draw_text(self, f, Vector2(ix, y + 36.0), "扩建占地有新障碍，移开后可按原方案交付" if blocked_d else ("剩余 %s · 原宅照常可用，离线照常计时" % _format_dur_zh(rem_s)), HORIZONTAL_ALIGNMENT_LEFT, iw, 12, M.COL_DANGER if blocked_d else M.COL_ACCENT_TEXT)
		var bar_r := Rect2(ix, y + 48.0, iw, 12.0)
		draw_rect(bar_r, M.COL_METER_TRACK, true)
		draw_rect(Rect2(bar_r.position.x, bar_r.position.y, roundf(bar_r.size.x * pct), bar_r.size.y), M.COL_METER, true)
		draw_rect(bar_r, M.COL_LINE, false, 1.0)
	else:
		M.draw_text(self, f, Vector2(ix, y + 26.0), "当前无进行中的结构改建工程", HORIZONTAL_ALIGNMENT_LEFT, iw, 12, M.COL_SCREEN_DIM)
		var owned_m: Dictionary = ren.owned_building_materials as Dictionary
		if not owned_m.is_empty():
			var oparts: Array[String] = []
			for ok in owned_m.keys():
				oparts.append("%s×%d" % [String(MAT_SHORT_ZH.get(String(ok), String(ok))), int(owned_m[ok])])
			M.draw_text(self, f, Vector2(ix, y + 46.0), M.fit_text_px("专属建材库: " + " ".join(oparts), iw, 12), HORIZONTAL_ALIGNMENT_LEFT, iw, 12, M.COL_ACCENT_TEXT)

	# Bottom section header line: Loan balance + Storage capacity
	var by := br.end.y - 68.0
	M.draw_hairline(self, ix, by - 4.0, iw)
	var loan_b := int(kernel.home.loan_balance)
	var l_txt := "无息房贷: %sG" % IsleWalletScript.format_number(loan_b) if loan_b > 0 else "无房贷 · 个人仓 %d/%d格" % [kernel.home.get_storage_used_count(), kernel.home.get_storage_capacity()]
	M.draw_text(self, f, Vector2(ix, by + 9.0), M.fit_text_px(l_txt, iw, 12), HORIZONTAL_ALIGNMENT_LEFT, iw, 12, M.COL_INK_DEEP)
