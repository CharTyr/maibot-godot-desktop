extends Node
class_name ValleyAutonomousLifeDirector
## Mai Valley v3 (r21) · OC「下班后自主微生活 (After-Hours Autonomous Life)」驱动层、智能家具可供性 (Smart Object Affordances) 与 ACP 零冲突礼让内核
## 核心职责:
##   1. 100% 数据驱动的智能家具可供性感知 (discover_scene_affordances):
##      无需硬编码特定地图坐标，直接扫描场上内置 .glb、玩家自制 UGC 程序化家具及串门访客家具的 ValleyCapabilityBus 功能标签、
##      8 向 (含 45° 斜向) 旋转落座锚点与交互正面位，自动提取 6 大起居角色:
##        - rest_seat       : 斜向/正向沙发、扶手椅、飘窗榻、被炉、庭院木椅 (寻路落座 + 联动亮灯/奏乐 + 品茶/看书/打盹)
##        - musical_stage   : 钢琴、猫耳留声机、复古收音机 (走近奏乐触发漂浮音符圈 + 拿琴谱轻晃哼歌)
##        - culinary_tea    : 茶具组、咖啡甜点架、铸铁炉、壁炉、吧台矮隔墙 (升温萃香蒸汽 + 端茶杯/牛角包品尝)
##        - study_craft     : 画架、藏书博古架、书桌、园艺花台 (持画笔写生 / 翻阅藏书 / 提壶浇花)
##        - lighting_tender : 黄昏与夜晚主动提风灯巡检未点亮的落地灯/街灯并亲手点亮
##        - window_nature   : 晴日移步四格采光窗阳斑下晒太阳赏花；夏雨天自动撑起像素雨伞躲进屋檐遮阳篷下
##   2. 多 OC 视线感知偶遇寒暄与同桌陪伴对坐 (Social Micro-Interactions):
##      两位角色距离邻近且未被实体隔断高墙遮挡视线 (可透过圆拱门洞隔断互相看见!) 时自动触发对向轻跳与双人气泡寒暄；
##      同伴已落座于多座茶席/被炉/露台桌旁时，另一位角色优先选择邻近空位同桌陪伴。
##   3. 外部 Agent (ACP / JSON-RPC) 与玩家手操最高优先级零冲突礼让 (notify_external_override):
##      一旦外部 Agent 或玩家对某角色下达移动/落座/气泡/道具指令，立即挂起该角色的自治调度并进入冷却礼让期，绝不抢夺控制权!

signal autonomous_activity_started(char_id: String, role: String, target_uid: String, summary: String)
signal social_encounter_triggered(char_a: String, char_b: String, summary: String)

const TICK_INTERVAL_SEC: float = 1.25
const DEFAULT_OVERRIDE_HOLD_SEC: float = 18.0

const PERSONA_PREFS: Dictionary = {
	"marina": {"fav_roles": ["musical_stage", "culinary_tea", "rest_seat"], "drink": "tea_cup"},
	"clover": {"fav_roles": ["study_craft", "window_nature", "rest_seat"], "drink": "coffee_cup"},
	"asya":   {"fav_roles": ["culinary_tea", "study_craft", "musical_stage"], "drink": "croissant"},
	"whale":  {"fav_roles": ["rest_seat", "lighting_tender", "window_nature"], "drink": "coffee_cup"}
}

var main_ctrl: Control = null
var scene_loader: ValleySceneLoader = null
var capability_bus: ValleyCapabilityBus = null
var nav_graph: ValleyNavGraph3D = null
var workbench: SummerhouseWorkbench = null

var enabled: bool = true

func _resolve_persona_prefs(cid: String) -> Dictionary:
	var reg: ValleyCharacterRegistry = null
	if scene_loader != null and scene_loader.get("character_registry") != null:
		reg = scene_loader.character_registry
	else:
		reg = ValleyCharacterRegistry.get_shared()
	if reg != null and reg.has_character(cid):
		return reg.get_persona_prefs(cid)
	return PERSONA_PREFS.get(cid, {"fav_roles": ["rest_seat", "window_nature", "culinary_tea"], "drink": "tea_cup"})


var _tick_accum: float = 0.0
var _sim_clock: float = 0.0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

# char_id -> { "next_eval_t", "override_until_t", "active_job", "last_uid", "last_role", "activity_count", "day_extinguished_uids" }
var _actor_states: Dictionary = {}
var _bound_actor_iids: Dictionary = {}
var _pair_cooldown_until: Dictionary = {}
var _recent_events: Array[Dictionary] = []
var _affordance_cache_key: String = ""
var _affordance_static_cache: Array[Dictionary] = []
var _scene_epoch: int = 0
var _tracked_scene_path: String = ""


func _ready() -> void:
	if DisplayServer.get_name() == "headless" and Engine.max_fps == 0:
		Engine.max_fps = 60


func setup(
	p_main: Control,
	p_loader: ValleySceneLoader,
	p_bus: ValleyCapabilityBus,
	p_nav: ValleyNavGraph3D,
	p_workbench: SummerhouseWorkbench = null
) -> void:
	main_ctrl = p_main
	scene_loader = p_loader
	capability_bus = p_bus
	nav_graph = p_nav
	workbench = p_workbench
	_rng.seed = 20261211

	if scene_loader != null:
		_tracked_scene_path = scene_loader.current_scene_path
		scene_loader.structure_changed.connect(_on_scene_structure_changed)
		if scene_loader.has_signal("nav_region_dirty"):
			scene_loader.nav_region_dirty.connect(_on_scene_nav_region_dirty)
	_rebind_actors()


func notify_scene_changed() -> void:
	## 跨场景切换或重新加载场景时清理旧实例绑定、外部礼让冷却与跨场脏 UID 缓存
	_scene_epoch += 1
	_affordance_cache_key = ""
	_affordance_static_cache.clear()
	_bound_actor_iids.clear()
	_pair_cooldown_until.clear()
	for cid in _actor_states.keys():
		var st: Dictionary = _actor_states[cid]
		st["active_job"] = {}
		st["override_until_t"] = 0.0
		st["last_uid"] = ""
		st["last_role"] = "idle"
		st.erase("retry_after")
		st.erase("day_extinguished_uids")
		st["next_eval_t"] = _sim_clock + 1.8
	if scene_loader != null:
		_tracked_scene_path = scene_loader.current_scene_path
	_rebind_actors()


func _prune_stale_bound_actor_iids() -> bool:
	if _bound_actor_iids.is_empty():
		return false
	var live_iids: Dictionary = {}
	if scene_loader != null:
		for act in scene_loader.resident_actors:
			if is_instance_valid(act) and not act.is_queued_for_deletion():
				live_iids[act.get_instance_id()] = true
	var had_bound: bool = not _bound_actor_iids.is_empty()
	var stale_keys: Array = []
	for iid_v in _bound_actor_iids.keys():
		if not live_iids.has(int(iid_v)):
			stale_keys.append(iid_v)
	for sk in stale_keys:
		_bound_actor_iids.erase(sk)
	return had_bound and _bound_actor_iids.is_empty() and not live_iids.is_empty()


func _on_scene_structure_changed() -> void:
	var all_replaced: bool = _prune_stale_bound_actor_iids()
	if scene_loader != null and (scene_loader.current_scene_path != _tracked_scene_path or all_replaced):
		notify_scene_changed()
		return
	_scene_epoch += 1
	_affordance_cache_key = ""
	_affordance_static_cache.clear()
	_rebind_actors()


func _on_scene_nav_region_dirty(_dirty_rect: Rect2, _affects_flora: bool) -> void:
	_scene_epoch += 1
	_affordance_cache_key = ""
	_affordance_static_cache.clear()


func _rebind_actors() -> void:
	if scene_loader == null:
		return
	var all_replaced: bool = _prune_stale_bound_actor_iids()
	if (not _tracked_scene_path.is_empty() and scene_loader.current_scene_path != _tracked_scene_path) or all_replaced:
		_tracked_scene_path = scene_loader.current_scene_path
		_pair_cooldown_until.clear()
		for cid_k in _actor_states.keys():
			var st_c: Dictionary = _actor_states[cid_k]
			st_c["active_job"] = {}
			st_c["override_until_t"] = 0.0
			st_c["last_uid"] = ""
			st_c.erase("retry_after")
			st_c.erase("day_extinguished_uids")
	elif _tracked_scene_path.is_empty():
		_tracked_scene_path = scene_loader.current_scene_path

	var idx: int = 0
	for act in scene_loader.resident_actors:
		if not is_instance_valid(act):
			continue
		var cid: String = act.char_id.to_lower()
		var iid: int = act.get_instance_id()
		if not _actor_states.has(cid):
			_actor_states[cid] = {
				"next_eval_t": _sim_clock + 2.2 + float(idx) * 1.6,
				"override_until_t": 0.0,
				"active_job": {},
				"last_uid": "",
				"last_role": "idle",
				"last_summary": "静享时光",
				"activity_count": 0,
				"day_extinguished_uids": {}
			}
		elif not _bound_actor_iids.has(iid):
			var st_existing: Dictionary = _actor_states[cid]
			st_existing["active_job"] = {}
			st_existing["override_until_t"] = 0.0
			st_existing.erase("retry_after")
			st_existing["next_eval_t"] = maxf(float(st_existing.get("next_eval_t", 0.0)), _sim_clock + 1.8 + float(idx) * 1.1)
		if not _bound_actor_iids.has(iid):
			_bound_actor_iids[iid] = true
			if not act.navigation_completed.is_connected(_on_actor_navigation_completed):
				act.navigation_completed.connect(_on_actor_navigation_completed)
		idx += 1


func set_enabled(flag: bool) -> Dictionary:
	enabled = flag
	if not enabled:
		for cid in _actor_states.keys():
			(_actor_states[cid] as Dictionary)["active_job"] = {}
		if scene_loader != null:
			for act in scene_loader.resident_actors:
				if is_instance_valid(act) and act.active_nav_meta.has("autonomy_job_tag"):
					act.cancel_navigation("autonomy_disabled")
	return get_status_snapshot()


func notify_external_override(char_id: String, hold_sec: float = DEFAULT_OVERRIDE_HOLD_SEC) -> void:
	## 外部 Agent (JSON-RPC) 或玩家手动接管角色时调用: 立即清除待执行的自治后续动作并进入礼让期
	var cid: String = char_id.strip_edges().to_lower()
	if cid.is_empty():
		return
	_rebind_actors()
	if not _actor_states.has(cid):
		_actor_states[cid] = {
			"next_eval_t": _sim_clock + hold_sec,
			"override_until_t": _sim_clock + hold_sec,
			"active_job": {},
			"last_uid": "",
			"last_role": "external_override",
			"last_summary": "响应外部指令中",
			"activity_count": 0,
			"day_extinguished_uids": {}
		}
	else:
		var st: Dictionary = _actor_states[cid]
		st["active_job"] = {}
		st["override_until_t"] = maxf(float(st.get("override_until_t", 0.0)), _sim_clock + maxf(hold_sec, 1.0))
		st["next_eval_t"] = maxf(float(st.get("next_eval_t", 0.0)), float(st["override_until_t"]) + 1.2)
		st["last_role"] = "external_override"
		var act := _find_actor(cid)
		if act != null and act.active_nav_meta.has("autonomy_job_tag"):
			act.cancel_navigation("interrupted")


var _shelter_accum: float = 0.0

func _process(delta: float) -> void:
	_sim_clock += delta
	if not enabled or scene_loader == null:
		return
	if workbench != null and workbench.is_open and (workbench.is_topology_mode or workbench.is_terra_mode or workbench.grabbed_node != null):
		return
	_shelter_accum += delta
	if _shelter_accum >= 0.18:
		_shelter_accum = 0.0
		sync_rain_umbrellas_now()
	_tick_accum += delta
	if _tick_accum < TICK_INTERVAL_SEC:
		return
	_tick_accum = 0.0
	_evaluate_tick()


func _get_solar_hour() -> float:
	if main_ctrl != null and ("solar_hour" in main_ctrl):
		return float(main_ctrl.get("solar_hour"))
	return 10.5


static func _is_evening_or_night_hour(hour: float) -> bool:
	return hour <= 6.5 or hour >= 17.5


func _is_rainy_outdoor() -> bool:
	return scene_loader != null and (not scene_loader.is_indoor_scene) and scene_loader.scene_weather == "summer_rain"


func _ensure_nav_ready() -> void:
	if main_ctrl != null and main_ctrl.has_method("ensure_nav_graph_baked_now"):
		main_ctrl.call("ensure_nav_graph_baked_now")


func _find_actor(char_id: String) -> ValleyResidentActor:
	if scene_loader == null:
		return null
	var want: String = char_id.strip_edges().to_lower()
	for act in scene_loader.resident_actors:
		if is_instance_valid(act) and act.char_id.to_lower() == want:
			return act
	return null


func _actor_floor_y(act: ValleyResidentActor) -> float:
	if act.is_seated_or_seating():
		if is_instance_valid(act.occupied_seat_node):
			return act.occupied_seat_node.global_position.y
		var raw_y: float = act.global_position.y if act.is_inside_tree() else act.current_anchor_pos.y
		return maxf(0.0, raw_y - 0.52)
	return act.global_position.y if act.is_inside_tree() else act.current_anchor_pos.y


func _actor_social_los_point(act: ValleyResidentActor) -> Vector3:
	var p: Vector3 = act.global_position if act.is_inside_tree() else act.current_anchor_pos
	var floor_y: float = _actor_floor_y(act)
	var eye_h: float = 0.92 if act.is_seated_or_seating() else 1.05
	return Vector3(p.x, floor_y + eye_h, p.z)


func _resolve_record_floor_y(rec: Dictionary, b_meta: Dictionary, tg_ref: ValleyTerrainGrid, probe_xz: Vector3) -> float:
	var inst: Node3D = rec.get("node", null)
	var d: Dictionary = rec.get("data", {})
	var cur_link: Dictionary = d.get("surface_binding", {}) if d.get("surface_binding", null) is Dictionary else {}
	var guard: int = 0
	var host_node: Node3D = null
	while not cur_link.is_empty() and guard < 4 and scene_loader != null:
		guard += 1
		var h_uid: String = String(cur_link.get("host_uid", ""))
		if h_uid.is_empty():
			break
		var h_rec: Dictionary = scene_loader.find_record_by_uid(h_uid)
		if h_rec.is_empty() or not is_instance_valid(h_rec.get("node", null)):
			break
		host_node = h_rec["node"]
		var hd: Dictionary = h_rec.get("data", {})
		cur_link = hd.get("surface_binding", {}) if hd.get("surface_binding", null) is Dictionary else {}
	if host_node != null:
		return host_node.global_position.y
	if not scene_loader.is_indoor_scene and tg_ref != null and tg_ref.is_active:
		return tg_ref.get_surface_height_at(probe_xz.x, probe_xz.z)
	if scene_loader.is_indoor_scene and inst != null and inst.position.y > 0.45 and inst.position.y < 2.1:
		return 0.0
	return maxf(0.0, inst.position.y if (inst != null and String(b_meta.get("mount", "ground")) == "ground") else 0.0)


func _sample_dry_shelter_point(rec: Dictionary, ref_floor_y: float, fallback_pt: Vector3) -> Dictionary:
	## 采样实心雨篷/摊棚/建筑挑檐正下方真正满足 is_world_point_rain_sheltered(pt, -0.08) 的可达干燥落脚点
	var inst: Node3D = rec.get("node", null)
	if scene_loader == null or not is_instance_valid(inst) or scene_loader.is_indoor_scene:
		return {"found": false, "pos": fallback_pt}
	var aabb_d: Dictionary = rec.get("aabb", {})
	var min_a: Array = aabb_d.get("min", [-0.8, 0.0, -0.8])
	var max_a: Array = aabb_d.get("max", [0.8, 2.4, 0.8])
	var span_r: float = clampf(maxf(absf(float(max_a[0]) - float(min_a[0])), absf(float(max_a[2]) - float(min_a[2]))) * 0.65 + 0.85, 1.2, 3.2)

	if nav_graph != null and nav_graph.is_baked:
		var center_p: Vector3 = inst.global_position
		var c_ix: int = clampi(int(roundf((center_p.x - nav_graph.min_x) / nav_graph.step_m)), 0, nav_graph.cols - 1)
		var c_iz: int = clampi(int(roundf((center_p.z - nav_graph.min_z) / nav_graph.step_m)), 0, nav_graph.rows - 1)
		var max_cells: int = maxi(2, int(ceilf(span_r / nav_graph.step_m)))
		var best_dry: Vector3 = fallback_pt
		var best_sc: float = 1.0e9
		var found_dry: bool = false
		for dz in range(-max_cells, max_cells + 1):
			var iz: int = c_iz + dz
			if iz < 0 or iz >= nav_graph.rows:
				continue
			for dx in range(-max_cells, max_cells + 1):
				var ix: int = c_ix + dx
				if ix < 0 or ix >= nav_graph.cols:
					continue
				var idx: int = iz * nav_graph.cols + ix
				if nav_graph.walkable[idx] == 0:
					continue
				var wp: Vector3 = nav_graph.index_to_world(idx)
				if absf(wp.y - ref_floor_y) > 0.78:
					continue
				var dxz: float = Vector2(wp.x - center_p.x, wp.z - center_p.z).length()
				if dxz > span_r:
					continue
				if not scene_loader.is_world_point_rain_sheltered(wp, -0.08):
					continue
				if not scene_loader.can_reach_interaction(wp, rec, wp):
					continue
				var sc: float = dxz + absf(wp.y - ref_floor_y) * 2.2
				if sc < best_sc:
					best_sc = sc
					best_dry = wp
					found_dry = true
		return {"found": found_dry, "pos": best_dry}

	var local_probes: Array[Vector3] = [
		Vector3(0.0, 0.0, 0.0),
		Vector3(0.0, 0.0, float(max_a[2]) * 0.45),
		Vector3(-0.45, 0.0, float(max_a[2]) * 0.35),
		Vector3(0.45, 0.0, float(max_a[2]) * 0.35)
	]
	for lp in local_probes:
		var wp_try: Vector3 = inst.to_global(lp)
		wp_try.y = ref_floor_y
		if scene_loader.is_world_point_rain_sheltered(wp_try, -0.08):
			return {"found": true, "pos": wp_try}
	if scene_loader.is_world_point_rain_sheltered(fallback_pt, -0.08):
		return {"found": true, "pos": fallback_pt}
	return {"found": false, "pos": fallback_pt}


func _snap_walkable(world_pos: Vector3, max_rad: float, max_step_above_ref_m: float = 0.52) -> Dictionary:
	if nav_graph == null or not nav_graph.is_baked:
		return {"found": true, "pos": world_pos}
	var c_ix: int = clampi(int(roundf((world_pos.x - nav_graph.min_x) / nav_graph.step_m)), 0, nav_graph.cols - 1)
	var c_iz: int = clampi(int(roundf((world_pos.z - nav_graph.min_z) / nav_graph.step_m)), 0, nav_graph.rows - 1)
	var max_r: int = maxi(1, int(ceilf(max_rad / nav_graph.step_m)))
	var best_idx: int = -1
	var best_sc: float = 1.0e9
	for r in range(max_r + 1):
		for dz in range(-r, r + 1):
			var iz: int = c_iz + dz
			if iz < 0 or iz >= nav_graph.rows:
				continue
			for dx in range(-r, r + 1):
				if abs(dx) != r and abs(dz) != r:
					continue
				var ix: int = c_ix + dx
				if ix < 0 or ix >= nav_graph.cols:
					continue
				var idx: int = iz * nav_graph.cols + ix
				if nav_graph.walkable[idx] == 0:
					continue
				var wp: Vector3 = nav_graph.index_to_world(idx)
				# 严禁将地面角色交互点吸附到餐桌桌面/遮阳伞顶等高出基准面 >0.52m 的孤立叠放层!
				if wp.y > world_pos.y + max_step_above_ref_m:
					continue
				var d_xz: float = Vector2(wp.x - world_pos.x, wp.z - world_pos.z).length()
				if d_xz > max_rad:
					continue
				var sc: float = d_xz + absf(wp.y - world_pos.y) * 2.2
				if sc < best_sc:
					best_sc = sc
					best_idx = idx
		if best_idx >= 0 and best_sc < nav_graph.step_m * 1.4:
			break
	if best_idx < 0:
		return {"found": false, "pos": world_pos}
	return {"found": true, "pos": nav_graph.index_to_world(best_idx)}


func _find_supported_action(cap: Dictionary, preferred_ids: Array) -> String:
	return ValleyCapabilityBus.pick_supported_action(cap, preferred_ids)


func _compute_affordance_cache_key() -> String:
	var nav_sig: String = "0"
	if nav_graph != null and nav_graph.is_baked:
		nav_sig = "1_%d_%d_%d_%d" % [nav_graph.cols, nav_graph.rows, nav_graph.walkable_count, nav_graph.climb_edge_count]
	return "%s|%d|%d|%s" % [scene_loader.current_scene_path, _scene_epoch, scene_loader.spawned_records.size(), nav_sig]


func _rebuild_static_affordance_cache() -> void:
	_affordance_static_cache.clear()
	if scene_loader == null or scene_loader.catalog == null:
		return
	var cat: ValleyCatalog = scene_loader.catalog
	var tg_ref: ValleyTerrainGrid = main_ctrl.get("terrain_grid") if main_ctrl != null else null
	var nav_ready: bool = (nav_graph != null and nav_graph.is_baked)

	for ri in range(scene_loader.spawned_records.size()):
		var rec: Dictionary = scene_loader.spawned_records[ri]
		var inst: Node3D = rec.get("node", null)
		if not is_instance_valid(inst):
			continue
		var d: Dictionary = rec.get("data", {})
		var bid: String = String(d.get("id", ""))
		var uid: String = String(d.get("inst_uid", ""))
		if bid.is_empty() or uid.is_empty():
			continue
		var b_meta: Dictionary = cat.get_block(bid)
		var cap: Dictionary = rec.get("capabilities", {})
		var tags: Array = cap.get("tags", [])
		var socks: Array = rec.get("dynamic_sockets", b_meta.get("sockets", []))

		# B4: 先做 O(1) 纯字典预筛，无座位且不匹配任何站立角色或窗景/避雨檐的纯装饰件直接跳过，绝不做无谓 _snap_walkable!
		var has_seat: bool = false
		for sv in socks:
			if sv is Dictionary and String((sv as Dictionary).get("type", "")) == "seat":
				has_seat = true
				break

		var stand_role: String = ""
		var stand_action: String = ""
		# A4: 严禁仅靠名称子串硬猜 action_id，所有输出 action_id 必须经过 cap.actions 严格校验存在!
		if tags.has("musical") or tags.has("acoustic") or "gramophone" in bid or "radio" in bid or ("piano" in bid and not "bench" in bid):
			var m_act: String = _find_supported_action(cap, ["start_playing", "toggle_play", "play_note", "inspect_pulse"])
			if not m_act.is_empty():
				stand_role = "musical_stage"
				stand_action = m_act
		elif tags.has("thermal") or tags.has("culinary_or_bath") or "teapot" in bid or "espresso" in bid or "bakery" in bid or bid == "ugc_partition_half_counter":
			var c_act: String = _find_supported_action(cap, ["activate_heat", "brew_tea", "toggle_heat", "inspect_pulse"])
			if not c_act.is_empty():
				stand_role = "culinary_tea"
				stand_action = c_act
		elif tags.has("workstation") or tags.has("craft") or tags.has("knowledge_or_goods") or "book" in bid or "easel" in bid or "potting" in bid or "trellis" in bid:
			var pref_w: Array = ["toggle_work", "toggle_open", "inspect_pulse"] if tags.has("workstation") else (["toggle_open", "inspect_pulse"] if tags.has("storage") else ["inspect_pulse", "toggle_work", "toggle_open"])
			var w_act: String = _find_supported_action(cap, pref_w)
			if not w_act.is_empty():
				stand_role = "study_craft"
				stand_action = w_act
		elif tags.has("lighting") or tags.has("illumination"):
			var l_act: String = _find_supported_action(cap, ["turn_on", "toggle_power"])
			if not l_act.is_empty():
				stand_role = "lighting_tender"
				stand_action = l_act

		var is_open_pergola_or_trellis: bool = ("pergola" in bid or "trellis" in bid)
		var is_canopy_candidate: bool = (not scene_loader.is_indoor_scene) and (not is_open_pergola_or_trellis) and (
			(bid in ValleySceneLoader.SOLID_RAIN_CANOPY_BLOCKS)
			or "awning" in bid
			or "stall" in bid
			or "well" in bid
			or "bistro" in bid
			or "porch" in bid
		)
		var is_win_nature: bool = (
			(scene_loader.is_indoor_scene and RoomShellBuilder.is_indoor_window_block(bid))
			or ((not scene_loader.is_indoor_scene) and (is_canopy_candidate or "pergola" in bid or "cherry" in bid))
		)

		if (not has_seat) and stand_role.is_empty() and (not is_win_nature):
			continue

		var label_zh: String = String(b_meta.get("label", bid))
		var aabb_d: Dictionary = rec.get("aabb", b_meta.get("aabb", {}))
		var min_a: Array = aabb_d.get("min", [-0.5, 0.0, -0.5])
		var max_a: Array = aabb_d.get("max", [0.5, 1.0, 0.5])
		var front_z: float = float(max_a[2])
		var back_z: float = float(min_a[2])

		# 1. 落座休憩类 (稳定 socket_uid = inst_uid:seat_si，与数组下标完全脱钩!)
		if has_seat:
			for si in range(socks.size()):
				if not (socks[si] is Dictionary):
					continue
				var sd: Dictionary = socks[si]
				if String(sd.get("type", "")) != "seat":
					continue
				var sock_uid: String = "%s:seat_%d" % [uid, si]
				var off: Array = sd.get("offset", [0.0, 0.72, 0.08])
				var local_anc: Vector3 = Vector3(float(off[0]), float(off[1]), float(off[2]))
				var world_anc: Vector3 = inst.to_global(local_anc)
				var world_yaw: float = float(d.get("rot_y", 0.0)) + (-1.0 if bool(d.get("mirror_x", false)) else 1.0) * float(sd.get("facing_deg", 0.0))
				var stand_front: Vector3 = inst.to_global(Vector3(local_anc.x, 0.0, front_z + 0.62))
				var snap_p: Vector3 = stand_front
				if nav_ready:
					var ns: Dictionary = _snap_walkable(stand_front, 1.85)
					if not bool(ns.get("found", false)) or absf(Vector3(ns["pos"]).y - stand_front.y) > 0.52:
						continue
					snap_p = ns["pos"]
				_affordance_static_cache.append({
					"role": "rest_seat",
					"inst_uid": uid,
					"block_id": bid,
					"label": label_zh,
					"approach_pos": snap_p,
					"focus_pos": world_anc,
					"seat_info": {
						"found": true,
						"socket_uid": sock_uid,
						"seat_node": inst,
						"block_id": bid,
						"anchor_pos": world_anc,
						"facing_deg": world_yaw,
						"stand_front_pos": snap_p,
						"torso_z_bias": 0.24 if front_z > 0.62 else 0.16,
						"leg_z_advance": 0.88 if front_z > 0.62 else 0.64
					}
				})

		if stand_role.is_empty() and (not is_win_nature):
			continue

		# 仅对有站立交互或窗景/避雨需求的物体计算前沿落脚点 (桌面 surface_binding 自动投影至宿主地面 Y)
		var cand_front: Vector3 = inst.to_global(Vector3(0.0, 0.0, front_z + 0.66))
		var base_floor_y: float = _resolve_record_floor_y(rec, b_meta, tg_ref, cand_front)
		cand_front.y = base_floor_y
		var stand_ok: bool = true
		var walk_pt: Vector3 = cand_front
		if nav_ready:
			var ns1: Dictionary = _snap_walkable(cand_front, 2.15)
			if bool(ns1.get("found", false)):
				walk_pt = ns1["pos"]
			else:
				var cand_back: Vector3 = inst.to_global(Vector3(0.0, 0.0, back_z - 0.66))
				cand_back.y = _resolve_record_floor_y(rec, b_meta, tg_ref, cand_back)
				var ns2: Dictionary = _snap_walkable(cand_back, 2.15)
				if bool(ns2.get("found", false)):
					walk_pt = ns2["pos"]
				else:
					stand_ok = false

		var dry_sample: Dictionary = {"found": false, "pos": walk_pt}
		if is_canopy_candidate:
			dry_sample = _sample_dry_shelter_point(rec, base_floor_y, walk_pt)
			if not stand_ok and bool(dry_sample.get("found", false)):
				walk_pt = dry_sample["pos"]
				stand_ok = true

		if not stand_ok:
			continue

		if not stand_role.is_empty():
			_affordance_static_cache.append({
				"role": stand_role,
				"inst_uid": uid,
				"block_id": bid,
				"label": label_zh,
				"approach_pos": walk_pt,
				"focus_pos": inst.position,
				"action_id": stand_action
			})

		if is_win_nature:
			var is_shelter: bool = is_canopy_candidate and bool(dry_sample.get("found", false))
			var shelter_pt: Vector3 = dry_sample["pos"] if is_shelter else walk_pt
			_affordance_static_cache.append({
				"role": "window_nature",
				"inst_uid": uid,
				"block_id": bid,
				"label": label_zh,
				"approach_pos": shelter_pt,
				"focus_pos": inst.position,
				"is_rain_shelter": is_shelter
			})


func discover_scene_affordances(ignore_actor: ValleyResidentActor = null, allow_nav_bake: bool = true) -> Array[Dictionary]:
	## 动态扫描当前场景所有家具、采光窗、避雨檐下与落座锚点 (B4: 静态预筛 + 场景/导航代次缓存，1620 物件毫秒级响应!)
	var out: Array[Dictionary] = []
	if scene_loader == null or scene_loader.catalog == null:
		return out
	if allow_nav_bake:
		_ensure_nav_ready()
	elif main_ctrl != null and main_ctrl.has_method("is_nav_physics_synced") and bool(main_ctrl.call("is_nav_physics_synced")):
		_ensure_nav_ready()
	var ckey: String = _compute_affordance_cache_key()
	if ckey != _affordance_cache_key:
		_rebuild_static_affordance_cache()
		_affordance_cache_key = ckey

	for base_aff in _affordance_static_cache:
		var role: String = String(base_aff.get("role", ""))
		var uid: String = String(base_aff.get("inst_uid", ""))
		if role == "rest_seat":
			var s_info: Dictionary = base_aff.get("seat_info", {})
			var sock_uid: String = String(s_info.get("socket_uid", ""))
			if scene_loader._is_seat_uid_occupied(sock_uid, ignore_actor):
				continue
			if not is_instance_valid(s_info.get("seat_node", null)):
				continue
			out.append(base_aff)
		elif role == "musical_stage":
			var rec_m: Dictionary = scene_loader.find_record_by_uid(uid)
			if rec_m.is_empty():
				continue
			var item_m: Dictionary = base_aff.duplicate(false)
			var st_m: Dictionary = (rec_m.get("capabilities", {}) as Dictionary).get("state", {})
			item_m["currently_playing"] = bool(st_m.get("playing", false))
			out.append(item_m)
		elif role == "lighting_tender":
			var rec_l: Dictionary = scene_loader.find_record_by_uid(uid)
			if rec_l.is_empty():
				continue
			var item_l: Dictionary = base_aff.duplicate(false)
			var cap_l: Dictionary = rec_l.get("capabilities", {})
			var st_l: Dictionary = cap_l.get("state", {})
			var is_lit: bool = bool(st_l.get("powered", true)) and float(rec_l.get("power_mult", 1.0)) > 0.05
			item_l["is_lit"] = is_lit
			item_l["force_day_lit"] = is_lit and bool(rec_l.get("force_day_lit", false))
			item_l["turn_off_action_id"] = _find_supported_action(cap_l, ["turn_off", "toggle_power"])
			out.append(item_l)
		else:
			out.append(base_aff)
	return out


func _score_affordance_for_actor(
	act: ValleyResidentActor,
	aff: Dictionary,
	st: Dictionary,
	hour: float,
	rainy_out: bool,
	preferred_role: String
) -> float:
	var role: String = String(aff.get("role", ""))
	var uid: String = String(aff.get("inst_uid", ""))
	if role == "rest_seat" and act.is_seated_or_seating() and act.occupied_socket_uid == aff.seat_info.socket_uid:
		return -999.0
	var retry: Dictionary = st.get("retry_after", {})
	if retry.get("uid", "") == uid and _sim_clock < float(retry.get("time", 0.0)):
		return -999.0
	if not preferred_role.is_empty() and role != preferred_role:
		return -999.0

	var is_morning: bool = (hour > 6.5 and hour < 11.5)
	var is_evening_or_night: bool = _is_evening_or_night_hour(hour)

	# 严格全时段掌灯门控: 白昼 (6.5 < solar_hour < 17.5) 彻底封锁掌灯循环，仅允许顺手关闭显式强制点亮的白昼灯一次!
	if role == "lighting_tender":
		if is_evening_or_night:
			if bool(aff.get("is_lit", true)):
				return -999.0
		else:
			var day_off_map: Dictionary = st.get("day_extinguished_uids", {}) if st.get("day_extinguished_uids", null) is Dictionary else {}
			var off_act: String = String(aff.get("turn_off_action_id", ""))
			if (not bool(aff.get("force_day_lit", false))) or off_act.is_empty() or day_off_map.has(uid):
				return -999.0

	var score: float = 1.0
	var cid: String = act.char_id.to_lower()
	var prefs: Dictionary = _resolve_persona_prefs(cid)
	var favs: Array = prefs.get("fav_roles", [])
	var fav_idx: int = favs.find(role)
	if fav_idx == 0:
		score += 0.34
	elif fav_idx > 0:
		score += 0.18

	# 时段驱动偏好 (晨间晒阳品早茶 / 午后写生奏乐看书 / 傍晚夜间掌灯围炉小憩)
	if is_evening_or_night:
		if role == "lighting_tender":
			score += 1.45
		elif role in ["rest_seat", "culinary_tea", "musical_stage"]:
			score += 0.36
	elif is_morning:
		if role == "lighting_tender":
			score += 0.25
		elif role in ["window_nature", "culinary_tea"]:
			score += 0.42
	else:
		if role == "lighting_tender":
			score += 0.25
		elif role in ["study_craft", "musical_stage", "rest_seat"]:
			score += 0.32

	var actor_floor_y: float = _actor_floor_y(act)
	var app_p: Vector3 = aff.get("approach_pos", act.current_anchor_pos)

	# 夏雨天户外自动优先选择同高程实心遮阳篷/市集摊檐下避雨 (镂空花廊已剔除)
	if rainy_out:
		if role == "window_nature" and bool(aff.get("is_rain_shelter", false)):
			score += 1.25
			if absf(app_p.y - actor_floor_y) < 0.8:
				score += 0.35
			else:
				score -= 0.85
		elif role == "window_nature":
			score -= 0.55
		elif role == "culinary_tea":
			score += 0.35

	# 防重复疲劳惩罚
	if uid == String(st.get("last_uid", "")):
		score -= 0.72
	if role == String(st.get("last_role", "")):
		score -= 0.24

	# 距离适中偏好 + 同伴同桌陪伴加分 / 避免踩同一交互点冲突
	var dist: float = act.current_anchor_pos.distance_to(app_p)
	score -= clampf(dist * 0.035, 0.0, 0.48)

	for other in scene_loader.resident_actors:
		if not is_instance_valid(other) or other == act:
			continue
		var od_app: float = other.current_anchor_pos.distance_to(app_p)
		if od_app < 0.72 and (role != "rest_seat" or not other.is_seated_or_seating()):
			return -80.0 # 交互位已有居民停留
		if role == "rest_seat" and other.is_seated_or_seating():
			var seat_d: float = other.current_anchor_pos.distance_to(aff.get("focus_pos", app_p))
			if seat_d > 0.62 and seat_d < 2.85:
				score += 0.44 # 优先在好友对面的斜向茶椅/被炉同桌对坐陪伴!

	score += _rng.randf_range(-0.10, 0.14)
	return score


func _equip_auto_activity_prop(act: ValleyResidentActor, prop_id: String) -> void:
	if scene_loader == null or act == null:
		return
	var rainy_out: bool = _is_rainy_outdoor()
	if rainy_out and (not act.is_seated_or_seating()) and (not scene_loader.is_world_point_rain_sheltered(act.current_anchor_pos, -0.04)):
		# 雨天户外无遮蔽站立时严禁剥夺当前自动雨伞!
		if (act.equipped_prop_id in ["umbrella", "rain_umbrella"]) and bool(act.get_meta("auto_rain_umbrella", false)):
			return
		if act.equipped_prop_id.is_empty() or bool(act.get_meta("auto_activity_prop", false)):
			act.equip_handheld_prop(scene_loader.catalog, "umbrella")
			act.set_meta("auto_rain_umbrella", true)
		return
	act.equip_handheld_prop(scene_loader.catalog, prop_id)
	act.set_meta("auto_activity_prop", true)


func _evaluate_tick() -> void:
	_rebind_actors()
	if scene_loader.resident_actors.is_empty():
		return

	# r26 · 夏雨天户外无遮蔽处自动撑伞、走入屋檐/摊棚/阳伞下自动收伞，晴天或进屋自动收伞
	sync_rain_umbrellas_now()

	# 先检测是否有两位空闲且视线相通的 OC 可触发自然偶遇寒暄
	if scene_loader.resident_actors.size() >= 2:
		if _try_natural_social_encounter():
			return

	# 每次心跳至多调度 1 位到期空闲角色开启下一段微生活，节奏舒缓自然不嘈杂
	for act in scene_loader.resident_actors:
		if not is_instance_valid(act):
			continue
		var cid: String = act.char_id.to_lower()
		var st: Dictionary = _actor_states.get(cid, {})
		if _sim_clock < float(st.get("override_until_t", 0.0)):
			continue
		if _sim_clock < float(st.get("next_eval_t", 0.0)):
			continue
		if act.state == ValleyResidentActor.State.WALKING or act.state == ValleyResidentActor.State.HOPPING_TO_SEAT or act.state == ValleyResidentActor.State.HOPPING_TO_STAND:
			continue
		# A player command may replace the route without a completion callback.
		if not (st.get("active_job", {}) as Dictionary).is_empty():
			st["active_job"] = {}

		var res: Dictionary = trigger_autonomous_step_for(cid, "", false)
		if bool(res.get("ok", false)):
			return


func _try_natural_social_encounter() -> bool:
	var n: int = scene_loader.resident_actors.size()
	var w3d: World3D = scene_loader.get_world_3d()
	for i in range(n):
		var a: ValleyResidentActor = scene_loader.resident_actors[i]
		if not is_instance_valid(a) or a.state == ValleyResidentActor.State.WALKING:
			continue
		var ca: String = a.char_id.to_lower()
		var sta: Dictionary = _actor_states.get(ca, {})
		if _sim_clock < float(sta.get("override_until_t", 0.0)):
			continue
		var eye_a: Vector3 = _actor_social_los_point(a)
		var floor_a: float = _actor_floor_y(a)
		for j in range(i + 1, n):
			var b: ValleyResidentActor = scene_loader.resident_actors[j]
			if not is_instance_valid(b) or b.state == ValleyResidentActor.State.WALKING:
				continue
			var cb: String = b.char_id.to_lower()
			var stb: Dictionary = _actor_states.get(cb, {})
			if _sim_clock < float(stb.get("override_until_t", 0.0)):
				continue
			var pair_k: String = "%s|%s" % [ca, cb] if ca < cb else "%s|%s" % [cb, ca]
			if _sim_clock < float(_pair_cooldown_until.get(pair_k, 0.0)):
				continue
			var floor_b: float = _actor_floor_y(b)
			if absf(floor_a - floor_b) > 1.35:
				continue
			var eye_b: Vector3 = _actor_social_los_point(b)
			var dist: float = eye_a.distance_to(eye_b)
			if dist > 0.55 and dist <= 3.35:
				var los: Dictionary = ValleyPhysicsContract.raycast_los(w3d, eye_a, eye_b, false)
				if bool(los.get("clear", true)):
					_pair_cooldown_until[pair_k] = _sim_clock + 24.0
					_execute_social_greeting_pair(a, b)
					return true
	return false


func trigger_social_encounter_now(char_a: String = "", char_b: String = "") -> Dictionary:
	_rebind_actors()
	if scene_loader == null or scene_loader.resident_actors.size() < 2:
		return {"ok": false, "msg": "Need at least 2 residents in scene"}
	var a: ValleyResidentActor = _find_actor(char_a) if not char_a.is_empty() else scene_loader.resident_actors[0]
	var b: ValleyResidentActor = _find_actor(char_b) if not char_b.is_empty() else null
	if b == null:
		for cand in scene_loader.resident_actors:
			if is_instance_valid(cand) and cand != a:
				b = cand
				break
	if a == null or b == null or a == b:
		return {"ok": false, "msg": "Could not resolve distinct resident pair"}
	var w3d: World3D = scene_loader.get_world_3d()
	var eye_a: Vector3 = _actor_social_los_point(a)
	var eye_b: Vector3 = _actor_social_los_point(b)
	var los: Dictionary = ValleyPhysicsContract.raycast_los(w3d, eye_a, eye_b, false)
	var summary: String = _execute_social_greeting_pair(a, b)
	return {
		"ok": true,
		"char_a": a.char_id,
		"char_b": b.char_id,
		"los_clear": bool(los.get("clear", true)),
		"distance_m": snappedf(eye_a.distance_to(eye_b), 0.01),
		"summary": summary
	}


func _execute_social_greeting_pair(a: ValleyResidentActor, b: ValleyResidentActor) -> String:
	var dialogues: Array[Array] = [
		["happy", "今天光影真暖", "heart", "一起喝杯热茶"],
		["happy", "在这儿碰到你啦", "happy", "好巧呀"],
		["coffee", "刚泡了桂花茶", "heart", "留我一杯呀"]
	]
	var pick: Array = dialogues[posmod(_rng.randi(), dialogues.size())]
	a.face_towards_world_pos(b.current_anchor_pos, 6.2)
	b.face_towards_world_pos(a.current_anchor_pos, 6.2)
	a.trigger_greet_hop()
	b.trigger_greet_hop()
	a.show_pixel_bubble(String(pick[0]), String(pick[1]), 5.2)
	b.show_pixel_bubble(String(pick[2]), String(pick[3]), 5.4)

	var ca: String = a.char_id.to_lower()
	var cb: String = b.char_id.to_lower()
	if _actor_states.has(ca):
		(_actor_states[ca] as Dictionary)["next_eval_t"] = _sim_clock + 7.5
		(_actor_states[ca] as Dictionary)["last_summary"] = "与 %s 偶遇寒暄" % b.char_id
	if _actor_states.has(cb):
		(_actor_states[cb] as Dictionary)["next_eval_t"] = _sim_clock + 8.0
		(_actor_states[cb] as Dictionary)["last_summary"] = "回应 %s 的招呼" % a.char_id

	var sum_txt: String = "%s 与 %s 对视寒暄:「%s / %s」" % [a.char_id, b.char_id, String(pick[1]), String(pick[3])]
	_record_event("social_encounter", a.char_id, b.char_id, sum_txt)
	emit_signal("social_encounter_triggered", a.char_id, b.char_id, sum_txt)
	return sum_txt


func trigger_autonomous_step_for(
	char_id: String,
	preferred_role: String = "",
	instant_nav: bool = false
) -> Dictionary:
	## 为指定 OC 立即评估并启动当前环境最高效用的智能家具微生活行为 (支持 instant_nav 无等待一步到位验证!)
	_rebind_actors()
	var act: ValleyResidentActor = _find_actor(char_id)
	if act == null and scene_loader != null and not scene_loader.resident_actors.is_empty():
		act = scene_loader.resident_actors[0]
	if act == null:
		return {"ok": false, "msg": "No resident actor found"}

	var cid: String = act.char_id.to_lower()
	var st: Dictionary = _actor_states.get(cid, {})
	if act.state == ValleyResidentActor.State.WALKING:
		return {"ok": false, "char_id": cid, "reason": "already_walking"}
	st["override_until_t"] = 0.0
	var affs: Array[Dictionary] = discover_scene_affordances(act)
	if affs.is_empty():
		st["next_eval_t"] = _sim_clock + 8.0
		return {"ok": false, "char_id": cid, "msg": "No reachable smart object affordances"}

	var hour: float = _get_solar_hour()
	var is_evening_or_night: bool = _is_evening_or_night_hour(hour)
	var rainy_out: bool = _is_rainy_outdoor()
	# Score once. Only route the highest-ranked candidates until a complete path is found.
	var choices: Array[Dictionary] = []
	for cand in affs:
		var score := _score_affordance_for_actor(act, cand, st, hour, rainy_out, preferred_role)
		if score >= -40.0:
			choices.append({"score": score, "aff": cand})
	choices.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["score"]) > float(b["score"]))
	var best_aff: Dictionary = {}
	var best_score: float = -100.0
	var waypoints: Array[Vector3] = []
	var path_len_m := 0.0
	var origin := act.last_stand_pos if act.is_seated_or_seating() else act.current_anchor_pos
	if nav_graph != null and nav_graph.is_baked:
		for choice in choices:
			var candidate: Dictionary = choice["aff"]
			var goal: Vector3 = candidate["approach_pos"]
			var cand_uid: String = String(candidate.get("inst_uid", ""))
			var rec: Dictionary = scene_loader.find_record_by_uid(cand_uid)
			if not scene_loader.can_reach_interaction(goal, rec, goal):
				continue
			var cand_role: String = String(candidate.get("role", ""))
			var daytime_turn_off: bool = (cand_role == "lighting_tender" and not is_evening_or_night)
			var cand_act: String = String(candidate.get("turn_off_action_id", "")) if daytime_turn_off else String(candidate.get("action_id", ""))
			if not cand_act.is_empty() and capability_bus != null and not capability_bus.can_invoke_action(scene_loader, cand_uid, cand_act):
				continue
			var route: Dictionary = nav_graph.find_path_world(scene_loader.get_world_3d(), origin, goal, true)
			var route_wps: Array = route.get("waypoints", [])
			if not bool(route.get("ok", false)) or bool(route.get("partial", false)) or route_wps.is_empty():
				continue
			if goal.distance_to(route_wps.back()) > 0.55:
				continue
			waypoints.assign(route_wps)
			path_len_m = float(route.get("length_m", 0.0))
			best_aff = candidate.duplicate(false)
			if daytime_turn_off:
				best_aff["action_id"] = cand_act
				best_aff["daytime_turn_off"] = true
			var rec_node: Node3D = rec["node"]
			best_aff["target_transform"] = rec_node.global_transform
			best_aff["target_iid"] = rec_node.get_instance_id()
			best_score = float(choice["score"])
			break
	if best_aff.is_empty():
		st["next_eval_t"] = _sim_clock + 7.0
		return {"ok": false, "char_id": cid, "reason": "no_reachable_affordance", "msg": "No reachable eligible target"}

	# 若当前正坐在旧椅子上，先起身释放旧座位联动信号
	if act.is_seated_or_seating():
		var prev_seat: Node3D = act.occupied_seat_node
		act.stand_up_to(act.last_stand_pos, true)
		if capability_bus != null and prev_seat != null:
			capability_bus.notify_seat_occupancy(scene_loader, prev_seat, false, act.char_id)

	var job_tag: String = "auto_%s_%d" % [cid, Time.get_ticks_msec() % 100000]
	var job: Dictionary = {
		"job_tag": job_tag,
		"affordance": best_aff,
		"score": snappedf(best_score, 0.01)
	}
	st["active_job"] = job
	st["last_uid"] = String(best_aff.get("inst_uid", ""))
	st["last_role"] = String(best_aff.get("role", ""))
	st["activity_count"] = int(st.get("activity_count", 0)) + 1
	st["next_eval_t"] = _sim_clock + _rng.randf_range(11.0, 17.5)
	_actor_states[cid] = st

	# 夜间去掌灯时提前提上手提黄铜风灯；夏雨天户外露天行走优先撑起自动雨伞 (可替换先前自动活动道具)
	if rainy_out and not scene_loader.is_world_point_rain_sheltered(act.position, 0.06):
		if act.equipped_prop_id.is_empty() or bool(act.get_meta("auto_activity_prop", false)) or bool(act.get_meta("auto_rain_umbrella", false)):
			act.equip_handheld_prop(scene_loader.catalog, "umbrella")
			act.set_meta("auto_rain_umbrella", true)
	elif String(best_aff.get("role", "")) == "lighting_tender" and not bool(best_aff.get("daytime_turn_off", false)):
		_equip_auto_activity_prop(act, "hand_lantern")

	var meta := {"autonomy_job_tag": job_tag}
	if best_aff.has("seat_info"):
		var s_info_m: Dictionary = best_aff["seat_info"]
		meta["reserved_socket"] = s_info_m["socket_uid"]
		meta["target_iid"] = best_aff["target_iid"]
		meta["target_transform"] = best_aff["target_transform"]
	act.follow_nav_waypoints(waypoints, 3.65, instant_nav, meta)
	return {
		"ok": true,
		"char_id": act.char_id,
		"role": String(best_aff.get("role", "")),
		"target_uid": String(best_aff.get("inst_uid", "")),
		"target_block_id": String(best_aff.get("block_id", "")),
		"target_label": String(best_aff.get("label", "")),
		"utility_score": snappedf(best_score, 0.01),
		"waypoint_count": waypoints.size(),
		"path_length_m": snappedf(path_len_m, 0.01),
		"summary": String(st.get("last_summary", ""))
	}


func _on_actor_navigation_completed(char_id: String, _final_pos: Vector3, arrived: bool, nav_meta: Dictionary) -> void:
	var job_tag: String = String(nav_meta.get("autonomy_job_tag", ""))
	if job_tag.is_empty():
		return
	var cid: String = char_id.to_lower()
	if not _actor_states.has(cid):
		return
	var st: Dictionary = _actor_states[cid]
	if _sim_clock < float(st.get("override_until_t", 0.0)):
		st["active_job"] = {}
		return
	var active_job: Dictionary = st.get("active_job", {})
	if String(active_job.get("job_tag", "")) != job_tag:
		return
	st["active_job"] = {}
	var aff: Dictionary = active_job.get("affordance", {})
	if not arrived:
		if nav_meta.get("reason", "") in ["blocked", "wrong_level", "reservation_timeout", "resident_blocked"]:
			st["retry_after"] = {"uid": String(aff.get("inst_uid", "")), "time": _sim_clock + 30.0}
		st["next_eval_t"] = _sim_clock + 4.5
		return

	var act: ValleyResidentActor = _find_actor(cid)
	if act == null:
		return
	var rec: Dictionary = scene_loader.find_record_by_uid(String(aff.get("inst_uid", "")))
	if rec.is_empty():
		st["next_eval_t"] = _sim_clock + 4.5
		return
	var rec_node: Node3D = rec.get("node", null)
	if (not is_instance_valid(rec_node)
		or not scene_loader.can_reach_interaction(act.current_anchor_pos, rec, aff.get("approach_pos", act.current_anchor_pos))
		or rec_node.get_instance_id() != int(aff.get("target_iid", -1))
		or rec_node.global_transform != aff.get("target_transform", Transform3D.IDENTITY)):
		st["next_eval_t"] = _sim_clock + 4.5
		return
	if aff.has("seat_info") and (aff["seat_info"] as Dictionary).get("seat_node", null) != rec_node:
		return
	_perform_arrival_affordance(act, st, aff)


func _perform_arrival_affordance(act: ValleyResidentActor, st: Dictionary, aff: Dictionary) -> void:
	if scene_loader == null:
		return
	var cid: String = act.char_id.to_lower()
	var role: String = String(aff.get("role", ""))
	var uid: String = String(aff.get("inst_uid", ""))
	var bid: String = String(aff.get("block_id", ""))
	var lbl: String = String(aff.get("label", bid))
	var prefs: Dictionary = _resolve_persona_prefs(cid)
	var fav_drink: String = String(prefs.get("drink", "tea_cup"))
	var rainy_out: bool = _is_rainy_outdoor()
	var hour: float = _get_solar_hour()
	var summary: String = ""

	if role in ["musical_stage", "culinary_tea", "study_craft", "lighting_tender"]:
		var action_id := String(aff.get("action_id", ""))
		if capability_bus == null or action_id.is_empty() or not capability_bus.invoke_asset_action(scene_loader, uid, action_id):
			st["next_eval_t"] = _sim_clock + 4.5
			return

	if role != "rest_seat" and aff.has("focus_pos"):
		act.face_towards_world_pos(aff["focus_pos"], 10.0)

	match role:
		"rest_seat":
			var s_info: Dictionary = aff.get("seat_info", {})
			var s_uid: String = String(s_info.get("socket_uid", ""))
			if not s_info.is_empty() and not scene_loader._is_seat_uid_occupied(s_uid, act):
				act.sit_at_socket(s_info, false)
				if capability_bus != null and act.occupied_seat_node != null:
					capability_bus.notify_seat_occupancy(scene_loader, act.occupied_seat_node, true, act.char_id)
				if hour >= 21.0 or hour < 5.8:
					_equip_auto_activity_prop(act, "book")
					act.show_pixel_bubble("think", "夜读小憩", 6.2)
				else:
					_equip_auto_activity_prop(act, fav_drink)
					act.show_pixel_bubble("coffee", "坐下歇歇", 6.0)
				st["next_eval_t"] = _sim_clock + _rng.randf_range(14.0, 21.0)
				summary = "%s 落座于 #%s (%s) 惬意小憩" % [act.char_id, uid, lbl]

		"musical_stage":
			_equip_auto_activity_prop(act, "music_sheet")
			act.trigger_greet_hop()
			act.show_pixel_bubble("music", "旋律真治愈", 6.0)
			st["next_eval_t"] = _sim_clock + _rng.randf_range(11.5, 16.5)
			summary = "%s 开启了 #%s (%s) 聆听乐曲" % [act.char_id, uid, lbl]

		"culinary_tea":
			var prop_c: String = "croissant" if ("bakery" in bid or "cake" in bid) else fav_drink
			_equip_auto_activity_prop(act, prop_c)
			act.show_pixel_bubble("coffee", "茶香暖洋洋", 5.8)
			st["next_eval_t"] = _sim_clock + _rng.randf_range(10.5, 15.0)
			summary = "%s 在 #%s (%s) 泡茶享点心" % [act.char_id, uid, lbl]

		"study_craft":
			if "easel" in bid:
				_equip_auto_activity_prop(act, "paintbrush")
				act.show_pixel_bubble("happy", "画张新速写", 5.8)
			elif "potting" in bid or "trellis" in bid:
				_equip_auto_activity_prop(act, "watering_can")
				act.show_pixel_bubble("happy", "给花浇点水", 5.8)
			else:
				_equip_auto_activity_prop(act, "book")
				act.show_pixel_bubble("think", "翻翻喜欢的书", 5.8)
			st["next_eval_t"] = _sim_clock + _rng.randf_range(11.0, 16.0)
			summary = "%s 在 #%s (%s) 专注手作阅读" % [act.char_id, uid, lbl]

		"lighting_tender":
			if bool(aff.get("daytime_turn_off", false)):
				if not (st.get("day_extinguished_uids", null) is Dictionary):
					st["day_extinguished_uids"] = {}
				(st["day_extinguished_uids"] as Dictionary)[uid] = true
				act.show_pixel_bubble("check", "收好白昼灯火", 5.2)
				st["next_eval_t"] = _sim_clock + _rng.randf_range(10.0, 14.5)
				summary = "%s 顺手熄灭了白昼灯 #%s (%s)" % [act.char_id, uid, lbl]
			else:
				_equip_auto_activity_prop(act, "hand_lantern")
				act.trigger_greet_hop()
				act.show_pixel_bubble("happy", "点亮暖灯咯", 5.4)
				st["next_eval_t"] = _sim_clock + _rng.randf_range(8.5, 12.5)
				summary = "%s 提灯点亮了 #%s (%s)" % [act.char_id, uid, lbl]

		"window_nature":
			if rainy_out:
				if scene_loader.is_world_point_rain_sheltered(act.current_anchor_pos, -0.04):
					if (act.equipped_prop_id in ["umbrella", "rain_umbrella"]) and bool(act.get_meta("auto_rain_umbrella", false)):
						act.unequip_handheld_prop()
					act.show_pixel_bubble("happy", "檐下听夏雨", 5.8)
					summary = "%s 走入 #%s (%s) 檐下收伞听雨" % [act.char_id, uid, lbl]
				else:
					act.equip_handheld_prop(scene_loader.catalog, "umbrella")
					act.set_meta("auto_rain_umbrella", true)
					act.show_pixel_bubble("sweat", "撑伞听夏雨", 5.8)
					summary = "%s 撑伞来到 #%s (%s) 避雨听雨" % [act.char_id, uid, lbl]
			else:
				_equip_auto_activity_prop(act, "flower_bouquet")
				act.show_pixel_bubble("happy", "窗边阳光真好", 5.8)
				summary = "%s 来到 #%s (%s) 沐浴天光" % [act.char_id, uid, lbl]
			st["next_eval_t"] = _sim_clock + _rng.randf_range(10.0, 15.0)

	if not summary.is_empty():
		st["last_summary"] = summary
		_record_event("affordance_activity", act.char_id, uid, summary)
		emit_signal("autonomous_activity_started", act.char_id, role, uid, summary)


func record_player_touch_perception(actor: ValleyResidentActor, feedback: String = "") -> void:
	## 玩家轻触居民只记录被动感知，不中断导航、不清除预约、也不触发外部接管或唤醒 Agent。
	if actor == null or not is_instance_valid(actor):
		return
	var detail: String = "轻触回应(%s)" % feedback if not feedback.is_empty() else "轻触回应"
	_record_event("player_light_touch", actor.char_id, "player", detail)


func _record_event(kind: String, actor_id: String, target_id: String, summary: String) -> void:
	_recent_events.append({
		"t": snappedf(_sim_clock, 0.01),
		"kind": kind,
		"actor": actor_id,
		"target": target_id,
		"summary": summary
	})
	if _recent_events.size() > 24:
		_recent_events.pop_front()


func get_status_snapshot() -> Dictionary:
	# A1: 纯只读状态快照，绝不触发 _rebind_actors 副作用
	var actors_out: Array[Dictionary] = []
	if scene_loader != null:
		for act in scene_loader.resident_actors:
			if not is_instance_valid(act):
				continue
			var cid: String = act.char_id.to_lower()
			var st: Dictionary = _actor_states.get(cid, {})
			var ov_rem: float = maxf(0.0, float(st.get("override_until_t", 0.0)) - _sim_clock)
			actors_out.append({
				"char_id": act.char_id,
				"state": act.get_state_name() if act.has_method("get_state_name") else str(act.state),
				"pos": [snappedf(act.position.x, 0.01), snappedf(act.position.y, 0.01), snappedf(act.position.z, 0.01)],
				"equipped_prop": act.equipped_prop_id,
				"last_role": String(st.get("last_role", "idle")),
				"last_uid": String(st.get("last_uid", "")),
				"last_summary": String(st.get("last_summary", "")),
				"activity_count": int(st.get("activity_count", 0)),
				"external_override_active": ov_rem > 0.01,
				"override_remaining_sec": snappedf(ov_rem, 0.1)
			})
	var affs: Array[Dictionary] = discover_scene_affordances(null, false)
	return {
		"ok": true,
		"enabled": enabled,
		"solar_hour": snappedf(_get_solar_hour(), 0.01),
		"rainy_outdoor": _is_rainy_outdoor(),
		"affordance_count": affs.size(),
		"residents": actors_out,
		"recent_events": _recent_events.duplicate(true)
	}


func sync_rain_umbrellas_now() -> void:
	if scene_loader == null or scene_loader.resident_actors.is_empty():
		return
	var rainy_out: bool = _is_rainy_outdoor()
	for act_r in scene_loader.resident_actors:
		if not is_instance_valid(act_r):
			continue
		var cid_r: String = act_r.char_id.to_lower()
		var st_r: Dictionary = _actor_states.get(cid_r, {})
		if float(st_r.get("override_until_t", 0.0)) > _sim_clock:
			continue
		var is_auto_umb: bool = (act_r.equipped_prop_id in ["umbrella", "rain_umbrella"]) and bool(act_r.get_meta("auto_rain_umbrella", false))
		if not rainy_out:
			if is_auto_umb:
				act_r.unequip_handheld_prop()
			continue
		if is_auto_umb:
			# 深入挑檐/摊棚内侧 6cm 自动收伞，避免檐口贴边闪烁
			if scene_loader.is_world_point_rain_sheltered(act_r.position, -0.06):
				act_r.unequip_handheld_prop()
		elif act_r.state == ValleyResidentActor.State.STANDING or act_r.state == ValleyResidentActor.State.WALKING:
			var can_replace_prop: bool = act_r.equipped_prop_id.is_empty() or bool(act_r.get_meta("auto_activity_prop", false))
			# 走出挑檐/摊棚外侧 14cm 自动撑伞 (允许替换先前的自动微生活手持物)
			if can_replace_prop and not scene_loader.is_world_point_rain_sheltered(act_r.position, 0.14):
				act_r.equip_handheld_prop(scene_loader.catalog, "umbrella")
				act_r.set_meta("auto_rain_umbrella", true)
