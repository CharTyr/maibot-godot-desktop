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
signal activity_lifecycle_event(event: Dictionary)
signal player_command_failed(char_id: String, cmd: Dictionary, reason_zh: String)

const ItemLedger = preload("res://scripts/valley_item_ledger.gd")
const ActionSchedulerScript = preload("res://scripts/valley_action_scheduler.gd")
const NavigationServiceScript = preload("res://scripts/valley_navigation_service.gd")
const ResidentNeedsScript = preload("res://scripts/valley_resident_needs.gd")
const TICK_INTERVAL_SEC: float = 1.25
const DEFAULT_OVERRIDE_HOLD_SEC: float = 18.0
const READING_PROGRESS_PER_SEC: float = 0.015
const READING_SESSION_MIN_SEC: float = 14.0
const READING_SESSION_MAX_SEC: float = 21.0

const BUILTIN_CHAR_NAMES_ZH: Dictionary = {
	"marina": "玛丽娜",
	"asya": "阿霞",
	"clover": "四叶",
	"whale": "鲸鲸",
}

const PERSONA_PREFS: Dictionary = {
	"marina": {"fav_roles": ["musical_stage", "culinary_tea", "rest_seat", "reading"], "drink": "tea_cup", "habits": {"fish": 0.6, "water": 0.65, "forage": 0.55, "gift": 0.8, "gaze": 1.0}},
	"clover": {"fav_roles": ["reading", "window_nature", "rest_seat", "study_craft"], "drink": "coffee_cup", "habits": {"fish": 0.45, "water": 1.0, "forage": 0.9, "gift": 0.75, "gaze": 0.85}},
	"asya":   {"fav_roles": ["culinary_tea", "study_craft", "musical_stage", "reading"], "drink": "croissant", "habits": {"fish": 0.35, "water": 0.75, "forage": 0.95, "gift": 0.9, "gaze": 0.6}},
	"whale":  {"fav_roles": ["rest_seat", "reading", "lighting_tender", "window_nature"], "drink": "coffee_cup", "habits": {"fish": 1.0, "water": 0.35, "forage": 0.4, "gift": 0.55, "gaze": 0.95}}
}

var main_ctrl: Control = null
var scene_loader: ValleySceneLoader = null
var capability_bus: ValleyCapabilityBus = null
var nav_graph: ValleyNavGraph3D = null
var workbench: SummerhouseWorkbench = null

var enabled: bool = true

func _resolve_persona_prefs(cid: String) -> Dictionary:
	var low: String = cid.strip_edges().to_lower()
	var reg: ValleyCharacterRegistry = null
	if scene_loader != null and scene_loader.get("character_registry") != null:
		reg = scene_loader.character_registry
	else:
		reg = ValleyCharacterRegistry.get_shared()
	var out: Dictionary = {}
	if reg != null and reg.has_character(cid):
		out = reg.get_persona_prefs(cid).duplicate(true)
	else:
		out = (PERSONA_PREFS.get(low, {"fav_roles": ["rest_seat", "window_nature", "culinary_tea"], "drink": "tea_cup"}) as Dictionary).duplicate(true)
	if not (out.get("habits", null) is Dictionary) or (out["habits"] as Dictionary).is_empty():
		var fb: Dictionary = PERSONA_PREFS.get(low, {}) as Dictionary
		out["habits"] = (fb.get("habits", {"fish": 0.5, "water": 0.6, "forage": 0.6, "gift": 0.5, "gaze": 0.7}) as Dictionary).duplicate(true)
	return out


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
var _affordance_epoch: int = 0
var _tracked_scene_path: String = ""
var _activity_seq: int = 0
var _hud_refresh_accum: float = 0.0
var _read_flush_accum: Dictionary = {} # char_id_lower -> float seconds buffered before next page tick
var _needs_accum: float = 0.0
var _watchdog_accum: float = 0.0
var _stale_slot_age: Dictionary = {} # char_id_lower -> float seconds without live worker
var _timed_commands: Dictionary = {} # char_id_lower -> { cmd_id, verb, remaining_s, actor_id, target_uid }
var _dispatch_guard: Dictionary = {} # char_id_lower -> int recursion depth
var _aborting_cids: Dictionary = {} # char_id_lower -> bool re-entrancy guard

var action_scheduler = ActionSchedulerScript.new()
var navigation_service = NavigationServiceScript.new()
var resident_needs = ResidentNeedsScript.new()
var _comfort_bubble_cooldown: Dictionary = {} # char_id_lower -> remaining sec


func _get_world_session():
	if main_ctrl != null and main_ctrl.get("world_session") != null:
		return main_ctrl.get("world_session")
	return null


func _get_item_ledger():
	var ws = _get_world_session()
	if ws != null and ws.get("item_ledger") != null:
		return ws.get("item_ledger")
	return null


func get_active_activity_for(char_id: String) -> Dictionary:
	var ws = _get_world_session()
	if ws == null:
		return {}
	var cid := char_id.strip_edges().to_lower()
	if ws.activities.has(cid):
		return (ws.activities[cid] as Dictionary).duplicate(true)
	return {}


func _is_formal_world() -> bool:
	if main_ctrl != null and main_ctrl.has_method("is_formal_world"):
		return bool(main_ctrl.call("is_formal_world"))
	return false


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
	if not action_scheduler.command_failed.is_connected(_on_scheduler_command_failed):
		action_scheduler.command_failed.connect(_on_scheduler_command_failed)
	if not action_scheduler.command_cancelled.is_connected(_on_scheduler_command_cancelled):
		action_scheduler.command_cancelled.connect(_on_scheduler_command_cancelled)
	if not action_scheduler.autonomy_resumed.is_connected(_on_scheduler_autonomy_resumed):
		action_scheduler.autonomy_resumed.connect(_on_scheduler_autonomy_resumed)
	if not navigation_service.continuation_ready.is_connected(_on_nav_continuation_ready):
		navigation_service.continuation_ready.connect(_on_nav_continuation_ready)
	if not navigation_service.portal_failed.is_connected(_on_nav_portal_failed):
		navigation_service.portal_failed.connect(_on_nav_portal_failed)
	_rebind_actors()


func _on_scheduler_command_failed(actor_id: String, cmd: Dictionary, reason_zh: String) -> void:
	var cid: String = actor_id.strip_edges().to_lower()
	_timed_commands.erase(cid)
	_stale_slot_age.erase(cid)
	var is_player_src: bool = String(cmd.get("source", "")) == "player"
	var act: ValleyResidentActor = _find_actor(cid)
	if act != null:
		act.clear_activity_posture()
		if is_player_src:
			act.show_pixel_bubble("question", "", 2.4)
	_record_event("command_failed", actor_id, String(cmd.get("verb", "")), reason_zh)
	if is_player_src:
		emit_signal("player_command_failed", actor_id, cmd.duplicate(true), reason_zh)


func _on_scheduler_command_cancelled(actor_id: String, cmd: Dictionary, reason: String) -> void:
	var cid: String = actor_id.strip_edges().to_lower()
	_timed_commands.erase(cid)
	_stale_slot_age.erase(cid)
	if _actor_states.has(cid):
		var st_c: Dictionary = _actor_states[cid] as Dictionary
		st_c["active_job"] = {}
		if reason in ["player_stop", "stop", "cancelled", "clear_all"]:
			st_c["sit_hold_until_t"] = 0.0
		_actor_states[cid] = st_c
	navigation_service.cancel_for(cid)
	if not (reason in ["scene_changed", "camera_left_scene", "autonomy_disabled"]):
		_interrupt_reading_record_only(cid, reason)
	var act: ValleyResidentActor = _find_actor(cid)
	if act != null:
		act.clear_activity_posture()
		if act.state == ValleyResidentActor.State.WALKING and (act.active_nav_meta.has("autonomy_job_tag") or String(act.active_nav_meta.get("owner", "")) == "scheduler"):
			var nav_cancel_reason: String = "replaced" if (reason.begins_with("preempted") or reason == "replaced") else reason
			act.cancel_navigation(nav_cancel_reason)
		var act_chk_rt = main_ctrl.get("gameplay_runtime") if main_ctrl != null else null
		if act_chk_rt != null and act_chk_rt.get("fishing") != null:
			var act_c: Dictionary = act_chk_rt.fishing.get_active_cast_for(cid)
			if not act_c.is_empty():
				act_chk_rt.fishing.cancel_cast(String(act_c.get("cast_id", "")), reason)
		var verb_c: String = String(cmd.get("verb", "")).strip_edges().to_lower()
		if act.is_seated_or_seating() and (reason in ["player_stop", "stop"] or (verb_c in ["sit", "nap", "rest"] and reason == "cancelled")):
			var prev_seat: Node3D = act.occupied_seat_node
			var safe_p: Vector3 = scene_loader.resolve_safe_seat_stand_pos(prev_seat, act.current_anchor_pos, act.seat_facing_deg, act.last_stand_pos) if scene_loader != null else act.last_stand_pos
			act.last_stand_pos = safe_p
			act.stand_up_to(safe_p, true)
			if capability_bus != null and prev_seat != null and scene_loader != null:
				capability_bus.notify_seat_occupancy(scene_loader, prev_seat, false, act.char_id)


func _on_scheduler_autonomy_resumed(actor_id: String) -> void:
	var cid: String = actor_id.strip_edges().to_lower()
	_timed_commands.erase(cid)
	_stale_slot_age.erase(cid)
	if _actor_states.has(cid):
		var st: Dictionary = _actor_states[cid] as Dictionary
		st["override_until_t"] = 0.0
		var act: ValleyResidentActor = _find_actor(cid)
		var hold_t: float = float(st.get("sit_hold_until_t", 0.0)) if (act != null and act.is_seated_or_seating()) else 0.0
		st["next_eval_t"] = maxf(_sim_clock + 2.2, hold_t)
		_actor_states[cid] = st


func _on_nav_continuation_ready(char_id: String, continuation: Dictionary, _actor: ValleyResidentActor) -> void:
	if continuation.is_empty():
		return
	_rebind_actors()
	var cmd_v: Variant = continuation.get("command", null)
	if cmd_v is Dictionary and not (cmd_v as Dictionary).is_empty():
		var cont_cmd: Dictionary = (cmd_v as Dictionary).duplicate(true)
		cont_cmd["target_scene"] = ""
		_dispatch_scheduled_command(char_id.strip_edges().to_lower(), cont_cmd)


func _on_nav_portal_failed(char_id: String, reason: String) -> void:
	var cid: String = char_id.strip_edges().to_lower()
	if cid.is_empty():
		return
	var active_cmd: Dictionary = action_scheduler.get_active_command(cid)
	if not active_cmd.is_empty() and not action_scheduler.get_queue(cid).is_empty():
		_fail_and_advance(cid, "去不了那个房间")
		return
	_abort_scheduled(cid, "portal_failed_" + reason, false)


func _abort_scheduled(cid: String, reason: String, clear_paused_agent: bool = false) -> void:
	var clean_cid: String = cid.strip_edges().to_lower()
	if clean_cid.is_empty() or bool(_aborting_cids.get(clean_cid, false)):
		return
	_aborting_cids[clean_cid] = true
	_timed_commands.erase(clean_cid)
	_stale_slot_age.erase(clean_cid)
	navigation_service.cancel_for(clean_cid)
	if _actor_states.has(clean_cid):
		var st: Dictionary = _actor_states[clean_cid] as Dictionary
		st["active_job"] = {}
		if reason in ["player_stop", "stop", "scene_changed", "clear_all"]:
			st["sit_hold_until_t"] = 0.0
		_actor_states[clean_cid] = st
	if not (reason in ["scene_changed", "camera_left_scene", "autonomy_disabled"]):
		_interrupt_reading_record_only(clean_cid, reason)
	# Release scheduler slot before cancelling actor navigation so priority 40/30 never deadlocks.
	if not action_scheduler.get_active_command(clean_cid).is_empty() or not action_scheduler.get_queue(clean_cid).is_empty() or (clear_paused_agent and not action_scheduler.get_paused_agent_queue(clean_cid).is_empty()):
		action_scheduler.cancel(clean_cid, reason, clear_paused_agent)
	var act: ValleyResidentActor = _find_actor(clean_cid)
	if act != null:
		act.clear_activity_posture()
		if act.state == ValleyResidentActor.State.WALKING and (act.active_nav_meta.has("autonomy_job_tag") or String(act.active_nav_meta.get("owner", "")) == "scheduler"):
			act.cancel_navigation(reason)
	_aborting_cids.erase(clean_cid)


func _resolve_display_name(char_id: String) -> String:
	var clean: String = char_id.strip_edges()
	var low: String = clean.to_lower()
	if BUILTIN_CHAR_NAMES_ZH.has(low):
		return String(BUILTIN_CHAR_NAMES_ZH[low])
	if scene_loader != null and scene_loader.character_registry != null:
		var rec: Dictionary = scene_loader.character_registry.get_character_record(clean, false)
		var spec_v: Variant = rec.get("spec", null)
		if spec_v is Dictionary:
			var sp: Dictionary = spec_v as Dictionary
			for k in ["display_name", "shortLabel", "name"]:
				var sdn: String = String(sp.get(k, "")).strip_edges()
				if not sdn.is_empty():
					return sdn
		var dn: String = String(rec.get("display_name", "")).strip_edges()
		if not dn.is_empty():
			return dn
	return clean


static func _clean_consumer_label(raw_label: String, fallback: String = "家具") -> String:
	var s: String = raw_label.strip_edges()
	if s.is_empty():
		return fallback
	var hash_idx: int = s.find("#")
	if hash_idx >= 0:
		s = s.substr(0, hash_idx).strip_edges()
	if s.is_empty() or s.begins_with("ugc_") or s.begins_with("prop_") or s.begins_with("inst_"):
		return fallback
	if "inst_uid" in s or "res://" in s or "user://" in s:
		return fallback
	return s


func notify_scene_changed() -> void:
	## 跨场景切换或重新加载场景时清理旧实例绑定、外部礼让冷却与跨场脏 UID 缓存
	_affordance_epoch += 1
	_affordance_cache_key = ""
	_affordance_static_cache.clear()
	_bound_actor_iids.clear()
	_pair_cooldown_until.clear()
	_read_flush_accum.clear()
	_timed_commands.clear()
	_stale_slot_age.clear()
	if scene_loader != null:
		_tracked_scene_path = scene_loader.current_scene_path
		navigation_service.on_scene_switched(_tracked_scene_path, scene_loader, main_ctrl)
	# Abort scheduled commands for residents NOT actively crossing into this new scene.
	var sched_snap: Dictionary = action_scheduler.export_snapshot()
	for sc_cid in sched_snap.keys():
		var cid_s: String = String(sc_cid)
		if not navigation_service.has_pending_portal(cid_s):
			_abort_scheduled(cid_s, "scene_changed", false)
	for cid in _actor_states.keys():
		var st: Dictionary = _actor_states[cid]
		st["active_job"] = {}
		st["override_until_t"] = 0.0
		st["sit_hold_until_t"] = 0.0
		st["last_uid"] = ""
		st["last_role"] = "idle"
		st.erase("retry_after")
		st.erase("day_extinguished_uids")
		st["next_eval_t"] = _sim_clock + 1.8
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
	_affordance_epoch += 1
	_affordance_cache_key = ""
	_affordance_static_cache.clear()
	_rebind_actors()


func _on_scene_nav_region_dirty(_dirty_rect: Rect2, _affects_flora: bool) -> void:
	# Only invalidate affordance cache; never bump navigation_service's cross-portal epoch.
	_affordance_epoch += 1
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
	var is_guest_scene: bool = scene_loader.current_scene_path.begins_with("guest://")
	for act in scene_loader.resident_actors:
		if not is_instance_valid(act):
			continue
		var cid: String = act.char_id.to_lower()
		var iid: int = act.get_instance_id()
		action_scheduler.set_guest_owned(cid, is_guest_scene)
		resident_needs.ensure_resident(cid)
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
		for cid_k in _actor_states.keys():
			var cid_s: String = String(cid_k)
			if action_scheduler.get_active_priority(cid_s) <= ActionSchedulerScript.PRIO_AUTONOMY:
				_abort_scheduled(cid_s, "autonomy_disabled", false)
			else:
				(_actor_states[cid_k] as Dictionary)["active_job"] = {}
		if scene_loader != null:
			for act in scene_loader.resident_actors:
				if is_instance_valid(act) and act.active_nav_meta.has("autonomy_job_tag") and not act.active_nav_meta.has("scheduled_cmd_id"):
					act.cancel_navigation("autonomy_disabled")
	return get_status_snapshot()


func notify_external_override(char_id: String, hold_sec: float = DEFAULT_OVERRIDE_HOLD_SEC) -> void:
	## 外部 Agent (JSON-RPC) 或玩家手动接管角色时调用: 立即结束当前自主活动/预约并进入礼让期
	var cid: String = char_id.strip_edges().to_lower()
	if cid.is_empty():
		return
	_rebind_actors()
	_abort_scheduled(cid, "external_override", false)
	if not _actor_states.has(cid):
		_actor_states[cid] = {
			"next_eval_t": _sim_clock + hold_sec,
			"override_until_t": _sim_clock + hold_sec,
			"active_job": {},
			"last_uid": "",
			"last_role": "external_override",
			"last_summary": "正在忙碌",
			"activity_count": 0,
			"day_extinguished_uids": {}
		}
	else:
		var st: Dictionary = _actor_states[cid]
		st["active_job"] = {}
		st["sit_hold_until_t"] = 0.0
		st["override_until_t"] = maxf(float(st.get("override_until_t", 0.0)), _sim_clock + maxf(hold_sec, 1.0))
		st["next_eval_t"] = maxf(float(st.get("next_eval_t", 0.0)), float(st["override_until_t"]) + 1.2)
		st["last_role"] = "external_override"


func _interrupt_reading_record_only(cid: String, reason: String) -> bool:
	var ws = _get_world_session()
	if ws == null or not ws.activities.has(cid):
		return false
	var act_rec: Dictionary = (ws.activities[cid] as Dictionary).duplicate(true)
	ws.activities.erase(cid)
	_read_flush_accum.erase(cid)
	var item_id := String(act_rec.get("item_id", ""))
	var ledger = _get_item_ledger()
	var end_prog := float(act_rec.get("current_progress", 0.0))
	if ledger != null and not item_id.is_empty():
		var it: Dictionary = ledger.get_item(item_id)
		if not it.is_empty():
			end_prog = float((it.get("state", {}) as Dictionary).get("reading_progress", end_prog))
	var ev := {
		"event_kind": "reading_interrupted" if bool(act_rec.get("book_opened", false)) else "reading_cancelled",
		"activity_id": String(act_rec.get("activity_id", "")),
		"char_id": String(act_rec.get("char_id", cid)),
		"item_id": item_id,
		"item_title": String(act_rec.get("item_title", "书籍")),
		"scene_path": String(act_rec.get("scene_path", "")),
		"book_opened": bool(act_rec.get("book_opened", false)),
		"start_progress": snappedf(float(act_rec.get("start_progress", 0.0)), 0.0001),
		"end_progress": snappedf(end_prog, 0.0001),
		"elapsed_s": snappedf(float(act_rec.get("session_elapsed_s", 0.0)), 0.1),
		"source": String(act_rec.get("source", "autonomous")),
		"outcome": reason,
		"timestamp_unix": int(Time.get_unix_time_from_system()),
	}
	emit_signal("activity_lifecycle_event", ev)
	if bool(act_rec.get("book_opened", false)) and ws.store != null and scene_loader != null and not scene_loader.current_scene_path.begins_with("guest://"):
		ws.capture(scene_loader, _get_solar_hour())
		ws.checkpoint()
	return true


func interrupt_resident_activity(char_id: String, reason: String = "interrupted") -> bool:
	var cid := char_id.strip_edges().to_lower()
	if cid.is_empty():
		return false
	if _actor_states.has(cid):
		(_actor_states[cid] as Dictionary)["active_job"] = {}
	var had_rec: bool = _interrupt_reading_record_only(cid, reason)
	var act := _find_actor(cid)
	if act != null and act.state == ValleyResidentActor.State.WALKING and act.active_nav_meta.has("autonomy_job_tag"):
		act.cancel_navigation("interrupted")
	var active_sched_cmd: Dictionary = action_scheduler.get_active_command(cid)
	if not active_sched_cmd.is_empty():
		if String(active_sched_cmd.get("verb", "")) == "read" and reason in ["item_unavailable", "pickup_failed", "item_moved", "actor_missing", "fetch_cancelled"]:
			var fail_res: Dictionary = action_scheduler.fail_active(cid, "找不到那本书")
			_dispatch_next_from_scheduler(cid, fail_res)
		elif reason != "replaced":
			action_scheduler.cancel(cid, reason)
	return had_rec


func notify_item_state_changed(item_id: String = "") -> void:
	var ws = _get_world_session()
	var ledger = _get_item_ledger()
	if ws == null or ledger == null or ws.activities.is_empty():
		return
	var keys: Array = ws.activities.keys()
	for ck in keys:
		var cid := String(ck)
		if not ws.activities.has(cid):
			continue
		var rec: Dictionary = ws.activities[cid]
		if String(rec.get("kind", "")) != "reading":
			continue
		var rec_iid := String(rec.get("item_id", ""))
		if not item_id.is_empty() and rec_iid != item_id:
			continue
		var phase := String(rec.get("phase", ""))
		var holder := String(rec.get("char_id", cid))
		var sc_path := String(rec.get("scene_path", ""))
		if phase == "fetching_book":
			var chk: Dictionary = ledger.is_book_accessible_for(rec_iid, holder, sc_path, scene_loader if (scene_loader != null and scene_loader.current_scene_path == sc_path) else null)
			if not bool(chk.get("ok", false)) or String(chk.get("location_kind", "")) != "world_surface":
				interrupt_resident_activity(cid, "item_unavailable")
		elif phase in ["seeking_seat", "reading", "putting_away"]:
			var held: Dictionary = ledger.get_held_item_for(holder)
			if held.is_empty() or String(held.get("item_id", "")) != rec_iid:
				interrupt_resident_activity(cid, "item_moved")


func _get_claimed_reading_books(ignore_cid: String = "") -> Dictionary:
	var claimed: Dictionary = {}
	var ws = _get_world_session()
	if ws == null:
		return claimed
	var skip_l := ignore_cid.strip_edges().to_lower()
	for ck in ws.activities.keys():
		var cid_k := String(ck)
		if cid_k == skip_l:
			continue
		var rec: Dictionary = ws.activities[cid_k]
		if String(rec.get("kind", "")) == "reading":
			var iid := String(rec.get("item_id", ""))
			if not iid.is_empty():
				claimed[iid] = true
	return claimed


func _actor_walk_origin(act: ValleyResidentActor) -> Vector3:
	if act == null:
		return Vector3.ZERO
	if act.is_seated_or_seating():
		if scene_loader != null and is_instance_valid(act.occupied_seat_node):
			return scene_loader.resolve_safe_seat_stand_pos(
				act.occupied_seat_node, act.current_anchor_pos, act.seat_facing_deg, act.last_stand_pos
			)
		return act.last_stand_pos
	if act.state == ValleyResidentActor.State.HOPPING_TO_STAND:
		return act.last_stand_pos
	return act.current_anchor_pos


func _resolve_surface_item_approach(act: ValleyResidentActor, host_uid: String, focus_fallback: Vector3 = Vector3.ZERO) -> Dictionary:
	if scene_loader == null or act == null:
		return {"ok": false}
	_ensure_nav_ready()
	var host_rec: Dictionary = scene_loader.find_record_by_uid(host_uid)
	if host_rec.is_empty() or not is_instance_valid(host_rec.get("node", null)):
		return {"ok": false}
	var inst: Node3D = host_rec["node"]
	var bid: String = String((host_rec.get("data", {}) as Dictionary).get("id", ""))
	var b_meta: Dictionary = scene_loader.catalog.get_block(bid) if scene_loader.catalog != null else {}
	var aabb_d: Dictionary = host_rec.get("aabb", b_meta.get("aabb", {}))
	var min_a: Array = aabb_d.get("min", [-0.5, 0.0, -0.5])
	var max_a: Array = aabb_d.get("max", [0.5, 1.0, 0.5])
	var min_x: float = float(min_a[0])
	var max_x: float = float(max_a[0])
	var min_z: float = float(min_a[2])
	var max_z: float = float(max_a[2])
	var tg_ref: ValleyTerrainGrid = main_ctrl.get("terrain_grid") if main_ctrl != null else null
	var origin: Vector3 = _actor_walk_origin(act)
	var nav_ready: bool = (nav_graph != null and nav_graph.is_baked)

	var local_probes: Array[Vector3] = [
		Vector3(0.0, 0.0, max_z + 0.68),
		Vector3(max_x + 0.58, 0.0, 0.12),
		Vector3(min_x - 0.58, 0.0, 0.12),
		Vector3(max_x + 0.52, 0.0, max_z + 0.42),
		Vector3(min_x - 0.52, 0.0, max_z + 0.42),
		Vector3(0.0, 0.0, min_z - 0.68),
	]
	var best_waypoints: Array[Vector3] = []
	var best_pos: Vector3 = Vector3.ZERO
	var best_len: float = 1.0e9
	var found := false
	for lp in local_probes:
		var cand: Vector3 = inst.to_global(lp)
		cand.y = _resolve_record_floor_y(host_rec, b_meta, tg_ref, cand)
		var walk_pt: Vector3 = cand
		if nav_ready:
			var ns: Dictionary = _snap_walkable(cand, 2.25)
			if not bool(ns.get("found", false)):
				continue
			walk_pt = ns["pos"]
			if not scene_loader.can_reach_interaction(walk_pt, host_rec, walk_pt):
				continue
			var route: Dictionary = nav_graph.find_path_world(scene_loader.get_world_3d(), origin, walk_pt, true)
			var rwps: Array = route.get("waypoints", [])
			if not bool(route.get("ok", false)) or bool(route.get("partial", false)) or rwps.is_empty():
				continue
			if walk_pt.distance_to(rwps.back()) > 0.60:
				continue
			var rlen: float = float(route.get("length_m", origin.distance_to(walk_pt)))
			if rlen < best_len:
				best_len = rlen
				best_pos = walk_pt
				best_waypoints.clear()
				best_waypoints.assign(rwps)
				found = true
		else:
			best_pos = walk_pt
			best_waypoints = [walk_pt]
			best_len = origin.distance_to(walk_pt)
			found = true
			break
	if not found:
		return {"ok": false}
	return {
		"ok": true,
		"approach_pos": best_pos,
		"focus_pos": focus_fallback if focus_fallback != Vector3.ZERO else inst.global_position,
		"waypoints": best_waypoints,
		"path_length_m": best_len,
		"host_uid": host_uid,
		"host_rec": host_rec,
	}


func _score_reading_seat(act: ValleyResidentActor, aff: Dictionary, origin: Vector3, preferred_seat_uid: String = "") -> float:
	var s_info: Dictionary = aff.get("seat_info", {})
	var sock_uid: String = String(s_info.get("socket_uid", ""))
	if sock_uid.is_empty():
		return -999.0
	var score: float = 1.0
	if not preferred_seat_uid.is_empty() and sock_uid == preferred_seat_uid:
		score += 10.0
	var focus_p: Vector3 = aff.get("focus_pos", aff.get("approach_pos", origin))

	# 优先选择靠窗光线好的座位
	if scene_loader != null and scene_loader.is_indoor_scene:
		var min_win_d: float = 999.0
		for rec in scene_loader.spawned_records:
			var r_bid: String = String((rec.get("data", {}) as Dictionary).get("id", ""))
			if RoomShellBuilder.is_indoor_window_block(r_bid):
				var r_node: Node3D = rec.get("node", null)
				if is_instance_valid(r_node):
					var wd: float = Vector2(focus_p.x - r_node.global_position.x, focus_p.z - r_node.global_position.z).length()
					if wd < min_win_d:
						min_win_d = wd
		if min_win_d < 900.0:
			score += maxf(0.0, 2.2 - min_win_d * 0.24)
		var bid: String = String(aff.get("block_id", ""))
		if "chair" in bid or "armchair" in bid or "daybed" in bid:
			score += 0.18

	var app_p: Vector3 = aff.get("approach_pos", origin)
	score -= clampf(origin.distance_to(app_p) * 0.04, 0.0, 0.40)

	# 避免贴身冲突，允许同桌/飘窗陪伴
	if scene_loader != null:
		for other in scene_loader.resident_actors:
			if not is_instance_valid(other) or other == act:
				continue
			if other.is_seated_or_seating():
				var seat_d: float = other.current_anchor_pos.distance_to(focus_p)
				if seat_d > 0.62 and seat_d < 2.85:
					score += 0.22
	return score


func start_reading_activity(
	char_id: String,
	preferred_item_id: String = "",
	source: String = "autonomous",
	instant_nav: bool = false,
	preferred_seat_uid: String = ""
) -> Dictionary:
	_rebind_actors()
	var ws = _get_world_session()
	var ledger = _get_item_ledger()
	if scene_loader == null or ws == null or ledger == null:
		return {"ok": false, "reason": "session_not_ready"}
	if scene_loader.current_scene_path.begins_with("guest://"):
		return {"ok": false, "reason": "guest_world"}
	var act: ValleyResidentActor = _find_actor(char_id)
	if act == null:
		return {"ok": false, "reason": "resident_not_found"}

	var cid: String = act.char_id.to_lower()
	var req_prio: int = ActionSchedulerScript.priority_for_source(source)
	var cur_sched_prio: int = action_scheduler.get_active_priority(cid)
	if cur_sched_prio > req_prio:
		return {"ok": false, "char_id": cid, "reason": "higher_priority_active"}
	if ws.activities.has(cid):
		if source == "autonomous":
			return {"ok": false, "char_id": cid, "reason": "activity_in_progress"}
		interrupt_resident_activity(cid, "replaced")
	if act.state == ValleyResidentActor.State.WALKING and source == "autonomous":
		return {"ok": false, "char_id": cid, "reason": "already_walking"}

	var book_item: Dictionary = {}
	var loc_kind: String = ""
	if not preferred_item_id.is_empty():
		var chk: Dictionary = ledger.is_book_accessible_for(preferred_item_id, act.char_id, scene_loader.current_scene_path, scene_loader)
		if not bool(chk.get("ok", false)):
			return {"ok": false, "char_id": cid, "reason": String(chk.get("reason", "book_unavailable"))}
		var claimed_chk: Dictionary = _get_claimed_reading_books(cid)
		if claimed_chk.has(preferred_item_id) and String(chk.get("location_kind", "")) == "world_surface":
			return {"ok": false, "char_id": cid, "reason": "book_claimed"}
		book_item = chk["item"] as Dictionary
		loc_kind = String(chk.get("location_kind", ""))
	else:
		var claimed: Dictionary = _get_claimed_reading_books(cid)
		var cands: Array[Dictionary] = ledger.find_accessible_books_for(act.char_id, scene_loader.current_scene_path, claimed, scene_loader)
		if source == "autonomous":
			var unfin_cands: Array[Dictionary] = []
			for cb in cands:
				if float((cb.get("state", {}) as Dictionary).get("reading_progress", 0.0)) < 0.9999:
					unfin_cands.append(cb)
			cands = unfin_cands
		if cands.is_empty():
			return {"ok": false, "char_id": cid, "reason": "all_books_finished" if source == "autonomous" else "no_accessible_book"}
		book_item = cands[0]
		loc_kind = String((book_item.get("location", {}) as Dictionary).get("kind", ""))

	var item_id: String = String(book_item.get("item_id", ""))
	var item_title: String = String(book_item.get("title", "书籍"))
	var cur_prog: float = float((book_item.get("state", {}) as Dictionary).get("reading_progress", 0.0))
	if cur_prog >= 0.9999 and source != "autonomous":
		ledger.set_reading_progress(item_id, 0.0, act.char_id)
		cur_prog = 0.0
	var now_unix: int = int(Time.get_unix_time_from_system())
	_activity_seq += 1
	var act_rec: Dictionary = {
		"activity_id": "act_read_%d_%d" % [now_unix, _activity_seq],
		"kind": "reading",
		"char_id": act.char_id,
		"item_id": item_id,
		"item_title": item_title,
		"scene_path": scene_loader.current_scene_path,
		"phase": "fetching_book",
		"source": source,
		"book_opened": false,
		"start_progress": snappedf(cur_prog, 0.0001),
		"current_progress": snappedf(cur_prog, 0.0001),
		"session_elapsed_s": 0.0,
		"target_duration_s": snappedf(_rng.randf_range(READING_SESSION_MIN_SEC, READING_SESSION_MAX_SEC), 0.1),
		"seat_uid": "",
		"seat_host_uid": "",
		"preferred_seat_uid": preferred_seat_uid,
		"seat_retry_count": 0,
		"excluded_seats": [],
		"return_target": {},
		"background_progressed": false,
		"offline_progressed": false,
		"started_at_unix": now_unix,
		"last_tick_unix": now_unix,
	}

	var st: Dictionary = _actor_states.get(cid, {})
	if source == "autonomous":
		st["override_until_t"] = 0.0

	if loc_kind == "held":
		if act.held_item_id != item_id or act.equipped_prop_id != "book":
			ledger.reconcile_live_actors(scene_loader)
		ws.activities[cid] = act_rec
		_read_flush_accum[cid] = 0.0
		_sync_reading_scheduler_phase(cid, item_id, source, "seeking_seat")
		_begin_reading_seek_seat(act, act_rec, instant_nav, preferred_seat_uid)
		return {
			"ok": true,
			"char_id": act.char_id,
			"role": "reading",
			"item_id": item_id,
			"phase": String((ws.activities.get(cid, {}) as Dictionary).get("phase", "")),
		}

	if loc_kind == "backpack":
		var take_r: Dictionary = ledger.take_from_backpack(scene_loader, act.char_id, item_id)
		if not bool(take_r.get("ok", false)):
			return {"ok": false, "char_id": cid, "reason": String(take_r.get("reason", "take_failed"))}
		ws.activities[cid] = act_rec
		_read_flush_accum[cid] = 0.0
		_sync_reading_scheduler_phase(cid, item_id, source, "seeking_seat")
		_begin_reading_seek_seat(act, act_rec, instant_nav, preferred_seat_uid)
		return {
			"ok": true,
			"char_id": act.char_id,
			"role": "reading",
			"item_id": item_id,
			"phase": String((ws.activities.get(cid, {}) as Dictionary).get("phase", "")),
		}

	if loc_kind == "world_surface":
		var loc: Dictionary = book_item.get("location", {})
		var host_uid: String = String(loc.get("host_uid", ""))
		act_rec["return_target"] = {
			"host_uid": host_uid,
			"plane_id": String(loc.get("plane_id", "tier_0")),
			"local_x": float(loc.get("local_x", 0.0)),
			"local_z": float(loc.get("local_z", 0.0)),
			"rot_y_rel": float(loc.get("rot_y_rel", 8.0)),
			"mirror_rel": bool(loc.get("mirror_rel", false)),
		}
		var item_blk: Dictionary = scene_loader.find_record_by_item_id(item_id)
		var focus_fb: Vector3 = (item_blk["node"] as Node3D).global_position if (not item_blk.is_empty() and is_instance_valid(item_blk.get("node", null))) else Vector3.ZERO
		var app: Dictionary = _resolve_surface_item_approach(act, host_uid, focus_fb)
		if not bool(app.get("ok", false)):
			return {"ok": false, "char_id": cid, "reason": "book_unreachable"}

		if act.is_seated_or_seating():
			var prev_seat: Node3D = act.occupied_seat_node
			var safe_p: Vector3 = scene_loader.resolve_safe_seat_stand_pos(prev_seat, act.current_anchor_pos, act.seat_facing_deg, act.last_stand_pos)
			act.last_stand_pos = safe_p
			act.stand_up_to(safe_p, true)
			if capability_bus != null and prev_seat != null:
				capability_bus.notify_seat_occupancy(scene_loader, prev_seat, false, act.char_id)
		elif act.state == ValleyResidentActor.State.HOPPING_TO_STAND:
			act.stand_up_to(act.last_stand_pos, true)

		act_rec["phase"] = "fetching_book"
		act_rec["fetch_host_uid"] = host_uid
		ws.activities[cid] = act_rec
		_read_flush_accum[cid] = 0.0
		_sync_reading_scheduler_phase(cid, item_id, source, "fetching_book")

		var job_tag: String = "read_fetch_%s_%d" % [cid, Time.get_ticks_msec() % 100000]
		st["active_job"] = {
			"job_tag": job_tag,
			"reading_phase": "fetching_book",
			"activity_id": String(act_rec["activity_id"]),
			"item_id": item_id,
			"focus_pos": app["focus_pos"],
		}
		st["last_uid"] = host_uid
		st["last_role"] = "reading"
		st["last_summary"] = "去取《%s》" % item_title
		st["activity_count"] = int(st.get("activity_count", 0)) + 1
		st["next_eval_t"] = _sim_clock + 16.0
		_actor_states[cid] = st

		var wps: Array[Vector3] = []
		wps.assign(app["waypoints"])
		act.follow_nav_waypoints(wps, 3.65, instant_nav, {
			"autonomy_job_tag": job_tag,
			"reading_phase": "fetching_book",
			"activity_id": String(act_rec["activity_id"]),
			"item_id": item_id,
			"instant_nav": instant_nav,
		})
		return {
			"ok": true,
			"char_id": act.char_id,
			"role": "reading",
			"item_id": item_id,
			"target_uid": host_uid,
			"phase": String((ws.activities.get(cid, {}) as Dictionary).get("phase", "fetching_book")),
		}

	return {"ok": false, "char_id": cid, "reason": "book_unavailable"}


func _begin_reading_seek_seat(
	act: ValleyResidentActor,
	act_rec: Dictionary,
	instant_nav: bool = false,
	preferred_seat_uid: String = ""
) -> void:
	var ws = _get_world_session()
	var ledger = _get_item_ledger()
	if ws == null or ledger == null or scene_loader == null or act == null:
		return
	var cid: String = act.char_id.to_lower()
	var item_id: String = String(act_rec.get("item_id", ""))
	var held: Dictionary = ledger.get_held_item_for(act.char_id)
	if held.is_empty() or String(held.get("item_id", "")) != item_id:
		interrupt_resident_activity(cid, "item_moved")
		return

	if act.is_seated_or_seating() and (preferred_seat_uid.is_empty() or act.occupied_socket_uid == preferred_seat_uid):
		act_rec["seat_uid"] = act.occupied_socket_uid
		var parts: PackedStringArray = act.occupied_socket_uid.split(":")
		act_rec["seat_host_uid"] = parts[0] if parts.size() > 0 else ""
		_enter_reading_phase(act, act_rec)
		return

	var excluded: Array = act_rec.get("excluded_seats", []) if act_rec.get("excluded_seats", null) is Array else []
	var affs: Array[Dictionary] = discover_scene_affordances(act)
	var origin: Vector3 = _actor_walk_origin(act)
	var seat_choices: Array[Dictionary] = []
	for cand in affs:
		if String(cand.get("role", "")) != "rest_seat":
			continue
		var s_info: Dictionary = cand.get("seat_info", {})
		var sock_uid: String = String(s_info.get("socket_uid", ""))
		if sock_uid.is_empty() or excluded.has(sock_uid):
			continue
		if scene_loader._is_seat_uid_occupied(sock_uid, act):
			continue
		var sc: float = _score_reading_seat(act, cand, origin, preferred_seat_uid)
		if sc > -50.0:
			seat_choices.append({"score": sc, "aff": cand})
	seat_choices.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["score"]) > float(b["score"]))

	var best_aff: Dictionary = {}
	var best_wps: Array[Vector3] = []
	var nav_ready: bool = (nav_graph != null and nav_graph.is_baked)
	for ch in seat_choices:
		var cand: Dictionary = ch["aff"]
		var uid: String = String(cand.get("inst_uid", ""))
		var rec: Dictionary = scene_loader.find_record_by_uid(uid)
		if rec.is_empty() or not is_instance_valid(rec.get("node", null)):
			continue
		var goal: Vector3 = cand["approach_pos"]
		if nav_ready:
			if not scene_loader.can_reach_interaction(goal, rec, goal):
				continue
			var route: Dictionary = nav_graph.find_path_world(scene_loader.get_world_3d(), origin, goal, true)
			var rwps: Array = route.get("waypoints", [])
			if not bool(route.get("ok", false)) or bool(route.get("partial", false)) or rwps.is_empty():
				continue
			if goal.distance_to(rwps.back()) > 0.60:
				continue
			best_wps.clear()
			best_wps.assign(rwps)
		else:
			best_wps = [goal]
		best_aff = cand.duplicate(false)
		var rnode: Node3D = rec["node"]
		best_aff["target_iid"] = rnode.get_instance_id()
		best_aff["target_transform"] = rnode.global_transform
		break

	if best_aff.is_empty():
		act_rec["seat_uid"] = ""
		act_rec["seat_host_uid"] = ""
		_enter_reading_phase(act, act_rec)
		return

	if act.is_seated_or_seating():
		var prev_seat: Node3D = act.occupied_seat_node
		var safe_p2: Vector3 = scene_loader.resolve_safe_seat_stand_pos(prev_seat, act.current_anchor_pos, act.seat_facing_deg, act.last_stand_pos)
		act.last_stand_pos = safe_p2
		act.stand_up_to(safe_p2, true)
		if capability_bus != null and prev_seat != null:
			capability_bus.notify_seat_occupancy(scene_loader, prev_seat, false, act.char_id)
	elif act.state == ValleyResidentActor.State.HOPPING_TO_STAND:
		act.stand_up_to(act.last_stand_pos, true)

	var s_info_best: Dictionary = best_aff["seat_info"]
	var chosen_sock: String = String(s_info_best["socket_uid"])
	act_rec["phase"] = "seeking_seat"
	act_rec["seat_uid"] = chosen_sock
	act_rec["seat_host_uid"] = String(best_aff.get("inst_uid", ""))
	act_rec["last_tick_unix"] = int(Time.get_unix_time_from_system())

	var job_tag: String = "read_seat_%s_%d" % [cid, Time.get_ticks_msec() % 100000]
	var st: Dictionary = _actor_states.get(cid, {})
	st["active_job"] = {
		"job_tag": job_tag,
		"reading_phase": "seeking_seat",
		"activity_id": String(act_rec["activity_id"]),
		"item_id": item_id,
		"affordance": best_aff,
	}
	st["last_role"] = "reading"
	st["last_uid"] = String(best_aff.get("inst_uid", ""))
	st["last_summary"] = "找座位读《%s》" % String(act_rec.get("item_title", "书籍"))
	_actor_states[cid] = st

	act.follow_nav_waypoints(best_wps, 3.65, instant_nav, {
		"autonomy_job_tag": job_tag,
		"reading_phase": "seeking_seat",
		"activity_id": String(act_rec["activity_id"]),
		"item_id": item_id,
		"instant_nav": instant_nav,
		"reserved_socket": chosen_sock,
		"target_iid": best_aff["target_iid"],
		"target_transform": best_aff["target_transform"],
	})


func _enter_reading_phase(act: ValleyResidentActor, act_rec: Dictionary) -> void:
	var ws = _get_world_session()
	var ledger = _get_item_ledger()
	if ws == null or ledger == null or act == null:
		return
	var cid: String = act.char_id.to_lower()
	var item_id: String = String(act_rec.get("item_id", ""))
	var held: Dictionary = ledger.get_held_item_for(act.char_id)
	if held.is_empty() or String(held.get("item_id", "")) != item_id:
		interrupt_resident_activity(cid, "item_moved")
		return

	if act.held_item_id != item_id or act.equipped_prop_id != "book":
		ledger.reconcile_live_actors(scene_loader)

	var cur_prog: float = float((held.get("state", {}) as Dictionary).get("reading_progress", act_rec.get("current_progress", 0.0)))
	var first_open: bool = not bool(act_rec.get("book_opened", false))
	act_rec["phase"] = "reading"
	act_rec["book_opened"] = true
	if first_open:
		act_rec["start_progress"] = snappedf(cur_prog, 0.0001)
	act_rec["current_progress"] = snappedf(cur_prog, 0.0001)
	act_rec["last_tick_unix"] = int(Time.get_unix_time_from_system())
	_read_flush_accum[cid] = 0.0
	_sync_reading_scheduler_phase(cid, item_id, String(act_rec.get("source", "autonomous")), "reading")

	act.show_pixel_bubble("book", "", 4.4)
	var title_s: String = String(act_rec.get("item_title", "书籍"))
	var st: Dictionary = _actor_states.get(cid, {})
	st["active_job"] = {}
	st["last_role"] = "reading"
	st["last_summary"] = "正在读《%s》" % title_s
	st["next_eval_t"] = _sim_clock + maxf(10.0, float(act_rec.get("target_duration_s", 16.0)))
	_actor_states[cid] = st

	if first_open:
		var ev := {
			"event_kind": "reading_started",
			"activity_id": String(act_rec.get("activity_id", "")),
			"char_id": act.char_id,
			"item_id": item_id,
			"item_title": title_s,
			"scene_path": String(act_rec.get("scene_path", "")),
			"seat_uid": String(act_rec.get("seat_uid", "")),
			"book_opened": true,
			"start_progress": float(act_rec["start_progress"]),
			"end_progress": float(act_rec["current_progress"]),
			"elapsed_s": 0.0,
			"source": String(act_rec.get("source", "autonomous")),
			"outcome": "in_progress",
			"timestamp_unix": int(act_rec["last_tick_unix"]),
		}
		emit_signal("activity_lifecycle_event", ev)
		var sum_txt := "翻开了《%s》" % title_s
		_record_event("affordance_activity", act.char_id, String(act_rec.get("seat_host_uid", item_id)), sum_txt)
		emit_signal("autonomous_activity_started", act.char_id, "reading", String(act_rec.get("seat_host_uid", item_id)), sum_txt)
		if ws.store != null and scene_loader != null and not scene_loader.current_scene_path.begins_with("guest://"):
			ws.capture(scene_loader, _get_solar_hour())
			ws.checkpoint()


func _begin_reading_put_away(act: ValleyResidentActor, act_rec: Dictionary) -> void:
	var ws = _get_world_session()
	var ledger = _get_item_ledger()
	if ws == null or ledger == null or scene_loader == null or act == null:
		return
	var cid: String = act.char_id.to_lower()
	var item_id: String = String(act_rec.get("item_id", ""))
	var held: Dictionary = ledger.get_held_item_for(act.char_id)
	if held.is_empty() or String(held.get("item_id", "")) != item_id:
		interrupt_resident_activity(cid, "item_moved")
		return

	act_rec["phase"] = "putting_away"
	_sync_reading_scheduler_phase(cid, item_id, String(act_rec.get("source", "autonomous")), "putting_away")
	var block_id: String = String(held.get("block_id", "prop_book_stack"))
	var ret_target: Dictionary = act_rec.get("return_target", {}) if act_rec.get("return_target", null) is Dictionary else {}
	var chosen_target: Dictionary = {}
	var orig_host_uid: String = String(ret_target.get("host_uid", ""))

	if not ret_target.is_empty() and not orig_host_uid.is_empty():
		var chk_ret: Dictionary = ItemLedger._resolve_surface_target(scene_loader, block_id, ret_target, item_id)
		if bool(chk_ret.get("ok", false)):
			chosen_target = ret_target.duplicate(true)
	if chosen_target.is_empty():
		chosen_target = ledger.find_available_surface_spot(scene_loader, block_id, orig_host_uid)

	if not chosen_target.is_empty():
		var target_host: String = String(chosen_target.get("host_uid", ""))
		var app: Dictionary = _resolve_surface_item_approach(act, target_host)
		if bool(app.get("ok", false)):
			if act.is_seated_or_seating():
				var prev_seat: Node3D = act.occupied_seat_node
				var safe_p3: Vector3 = scene_loader.resolve_safe_seat_stand_pos(prev_seat, act.current_anchor_pos, act.seat_facing_deg, act.last_stand_pos)
				act.last_stand_pos = safe_p3
				act.stand_up_to(safe_p3, true)
				if capability_bus != null and prev_seat != null:
					capability_bus.notify_seat_occupancy(scene_loader, prev_seat, false, act.char_id)
			elif act.state == ValleyResidentActor.State.HOPPING_TO_STAND:
				act.stand_up_to(act.last_stand_pos, true)
			act_rec["put_away_target"] = chosen_target
			var job_tag: String = "read_put_%s_%d" % [cid, Time.get_ticks_msec() % 100000]
			var st: Dictionary = _actor_states.get(cid, {})
			st["active_job"] = {
				"job_tag": job_tag,
				"reading_phase": "putting_away",
				"activity_id": String(act_rec["activity_id"]),
				"item_id": item_id,
				"focus_pos": app["focus_pos"],
			}
			st["last_summary"] = "准备收好《%s》" % String(act_rec.get("item_title", "书籍"))
			_actor_states[cid] = st
			var wps: Array[Vector3] = []
			wps.assign(app["waypoints"])
			act.follow_nav_waypoints(wps, 3.65, false, {
				"autonomy_job_tag": job_tag,
				"reading_phase": "putting_away",
				"activity_id": String(act_rec["activity_id"]),
				"item_id": item_id,
			})
			return

	# Fallback: no reachable free surface -> stand and stow cleanly in backpack
	if act.is_seated_or_seating():
		var prev_s2: Node3D = act.occupied_seat_node
		var safe_p4: Vector3 = scene_loader.resolve_safe_seat_stand_pos(prev_s2, act.current_anchor_pos, act.seat_facing_deg, act.last_stand_pos)
		act.last_stand_pos = safe_p4
		act.stand_up_to(safe_p4, true)
		if capability_bus != null and prev_s2 != null:
			capability_bus.notify_seat_occupancy(scene_loader, prev_s2, false, act.char_id)
	elif act.state == ValleyResidentActor.State.HOPPING_TO_STAND:
		act.stand_up_to(act.last_stand_pos, true)
	var stow_r: Dictionary = ledger.stow_held_item(scene_loader, act.char_id, item_id)
	_finalize_reading_activity(act, act_rec, "backpack" if bool(stow_r.get("ok", false)) else "held")


func _finalize_reading_activity(act: ValleyResidentActor, act_rec: Dictionary, dest_kind: String) -> void:
	var ws = _get_world_session()
	var ledger = _get_item_ledger()
	if ws == null or act == null:
		return
	var cid: String = act.char_id.to_lower()
	var item_id: String = String(act_rec.get("item_id", ""))
	var title_s: String = String(act_rec.get("item_title", "书籍"))
	var end_prog: float = float(act_rec.get("current_progress", 0.0))
	if ledger != null and not item_id.is_empty():
		var it: Dictionary = ledger.get_item(item_id)
		if not it.is_empty():
			end_prog = float((it.get("state", {}) as Dictionary).get("reading_progress", end_prog))

	ws.activities.erase(cid)
	_read_flush_accum.erase(cid)

	var st: Dictionary = _actor_states.get(cid, {})
	st["active_job"] = {}
	st["last_role"] = "reading"
	st["last_summary"] = "读完放好了《%s》" % title_s
	st["next_eval_t"] = _sim_clock + _rng.randf_range(13.0, 20.0)
	_actor_states[cid] = st

	act.show_pixel_bubble("sparkle", "", 3.6)

	var ev := {
		"event_kind": "reading_finished",
		"activity_id": String(act_rec.get("activity_id", "")),
		"char_id": act.char_id,
		"item_id": item_id,
		"item_title": title_s,
		"scene_path": String(act_rec.get("scene_path", "")),
		"seat_uid": String(act_rec.get("seat_uid", "")),
		"book_opened": bool(act_rec.get("book_opened", true)),
		"start_progress": snappedf(float(act_rec.get("start_progress", 0.0)), 0.0001),
		"end_progress": snappedf(end_prog, 0.0001),
		"elapsed_s": snappedf(float(act_rec.get("session_elapsed_s", 0.0)), 0.1),
		"source": String(act_rec.get("source", "autonomous")),
		"outcome": "completed",
		"returned_to": dest_kind,
		"timestamp_unix": int(Time.get_unix_time_from_system()),
	}
	_record_event("reading_finished", act.char_id, item_id, "读完并收好了《%s》" % title_s)
	emit_signal("activity_lifecycle_event", ev)

	var active_sched: Dictionary = action_scheduler.get_active_command(cid)
	if not active_sched.is_empty() and String(active_sched.get("verb", "")) == "read":
		var comp_res: Dictionary = action_scheduler.complete_active(cid, {"item_id": item_id, "returned_to": dest_kind})
		_dispatch_next_from_scheduler(cid, comp_res)

	if ws.store != null and scene_loader != null and not scene_loader.current_scene_path.begins_with("guest://"):
		ws.capture(scene_loader, _get_solar_hour())
		ws.checkpoint()
	if main_ctrl != null and main_ctrl.get("pocket_hud") != null:
		var hud = main_ctrl.get("pocket_hud")
		if hud.has_method("sync_all_state"):
			hud.call("sync_all_state")


func _on_reading_fetch_arrived(act: ValleyResidentActor, cid: String, arrived: bool, nav_meta: Dictionary) -> void:
	var ws = _get_world_session()
	var ledger = _get_item_ledger()
	if ws == null or ledger == null or not ws.activities.has(cid):
		return
	var act_rec: Dictionary = ws.activities[cid]
	if String(act_rec.get("activity_id", "")) != String(nav_meta.get("activity_id", "")) or String(act_rec.get("phase", "")) != "fetching_book":
		return
	if not arrived:
		interrupt_resident_activity(cid, String(nav_meta.get("reason", "fetch_cancelled")))
		return

	var item_id: String = String(act_rec.get("item_id", ""))
	# 到达二次校验：书必须仍在当前场景表面且归属允许
	var chk: Dictionary = ledger.is_book_accessible_for(item_id, act.char_id, scene_loader.current_scene_path, scene_loader)
	if not bool(chk.get("ok", false)) or String(chk.get("location_kind", "")) != "world_surface":
		act.show_pixel_bubble("question", "", 2.4)
		interrupt_resident_activity(cid, "item_unavailable")
		if _actor_states.has(cid):
			(_actor_states[cid] as Dictionary)["next_eval_t"] = _sim_clock + 6.0
		return

	var pk: Dictionary = ledger.pickup_item(scene_loader, act.char_id, item_id, true)
	if not bool(pk.get("ok", false)):
		act.show_pixel_bubble("question", "", 2.4)
		interrupt_resident_activity(cid, String(pk.get("reason", "pickup_failed")))
		return

	var cur_prog: float = float(((pk["item"] as Dictionary).get("state", {}) as Dictionary).get("reading_progress", 0.0))
	act_rec["start_progress"] = snappedf(cur_prog, 0.0001)
	act_rec["current_progress"] = snappedf(cur_prog, 0.0001)
	_begin_reading_seek_seat(act, act_rec, bool(nav_meta.get("instant_nav", false)), String(act_rec.get("preferred_seat_uid", "")))


func _on_reading_seat_arrived(act: ValleyResidentActor, cid: String, arrived: bool, nav_meta: Dictionary, active_job: Dictionary) -> void:
	var ws = _get_world_session()
	var ledger = _get_item_ledger()
	if ws == null or ledger == null or not ws.activities.has(cid):
		return
	var act_rec: Dictionary = ws.activities[cid]
	if String(act_rec.get("activity_id", "")) != String(nav_meta.get("activity_id", "")) or String(act_rec.get("phase", "")) != "seeking_seat":
		return
	var item_id: String = String(act_rec.get("item_id", ""))
	var held: Dictionary = ledger.get_held_item_for(act.char_id)
	if held.is_empty() or String(held.get("item_id", "")) != item_id:
		interrupt_resident_activity(cid, "item_moved")
		return

	var aff: Dictionary = active_job.get("affordance", {})
	var s_info: Dictionary = aff.get("seat_info", {})
	var sock_uid: String = String(s_info.get("socket_uid", act_rec.get("seat_uid", "")))
	var reason_s: String = String(nav_meta.get("reason", ""))
	if not arrived and reason_s in ["interrupted", "replaced"]:
		if reason_s != "replaced":
			interrupt_resident_activity(cid, "interrupted")
		return

	var seat_ok: bool = arrived and not s_info.is_empty()
	if seat_ok:
		var rec: Dictionary = scene_loader.find_record_by_uid(String(aff.get("inst_uid", "")))
		var rec_node: Node3D = rec.get("node", null) if not rec.is_empty() else null
		if (rec.is_empty()
			or not is_instance_valid(rec_node)
			or rec_node.get_instance_id() != int(aff.get("target_iid", -1))
			or rec_node.global_transform != aff.get("target_transform", Transform3D.IDENTITY)
			or scene_loader._is_seat_uid_occupied(sock_uid, act)):
			seat_ok = false

	if not seat_ok:
		var excl: Array = act_rec.get("excluded_seats", []) if act_rec.get("excluded_seats", null) is Array else []
		if not sock_uid.is_empty() and not excl.has(sock_uid):
			excl.append(sock_uid)
		act_rec["excluded_seats"] = excl
		var tries: int = int(act_rec.get("seat_retry_count", 0)) + 1
		act_rec["seat_retry_count"] = tries
		act_rec["preferred_seat_uid"] = ""
		if tries <= 3:
			_begin_reading_seek_seat(act, act_rec, bool(nav_meta.get("instant_nav", false)), "")
		else:
			act_rec["seat_uid"] = ""
			act_rec["seat_host_uid"] = ""
			_enter_reading_phase(act, act_rec)
		return

	act.sit_at_socket(s_info, bool(nav_meta.get("instant_nav", false)))
	if capability_bus != null and act.occupied_seat_node != null:
		capability_bus.notify_seat_occupancy(scene_loader, act.occupied_seat_node, true, act.char_id)
	act_rec["seat_uid"] = sock_uid
	act_rec["seat_host_uid"] = String(aff.get("inst_uid", ""))
	_enter_reading_phase(act, act_rec)


func _on_reading_put_away_arrived(act: ValleyResidentActor, cid: String, arrived: bool, nav_meta: Dictionary) -> void:
	var ws = _get_world_session()
	var ledger = _get_item_ledger()
	if ws == null or ledger == null or not ws.activities.has(cid):
		return
	var act_rec: Dictionary = ws.activities[cid]
	if String(act_rec.get("activity_id", "")) != String(nav_meta.get("activity_id", "")) or String(act_rec.get("phase", "")) != "putting_away":
		return
	var item_id: String = String(act_rec.get("item_id", ""))
	var held: Dictionary = ledger.get_held_item_for(act.char_id)
	if held.is_empty() or String(held.get("item_id", "")) != item_id:
		interrupt_resident_activity(cid, "item_moved")
		return
	var put_reason: String = String(nav_meta.get("reason", ""))
	if not arrived and put_reason in ["interrupted", "replaced"]:
		if put_reason != "replaced":
			interrupt_resident_activity(cid, "interrupted")
		return

	var target: Dictionary = act_rec.get("put_away_target", {}) if act_rec.get("put_away_target", null) is Dictionary else {}
	if arrived and not target.is_empty():
		var place_r: Dictionary = ledger.place_item_on_surface(scene_loader, act.char_id, item_id, target)
		if bool(place_r.get("ok", false)):
			_finalize_reading_activity(act, act_rec, "world_surface")
			return
		# 目标桌面中途被占用：尝试同桌或房间内其他空位，否则收入背包
		var block_id: String = String(held.get("block_id", "prop_book_stack"))
		var alt_target: Dictionary = ledger.find_available_surface_spot(scene_loader, block_id, String(target.get("host_uid", "")))
		if not alt_target.is_empty() and String(alt_target.get("host_uid", "")) == String(target.get("host_uid", "")):
			var place_alt: Dictionary = ledger.place_item_on_surface(scene_loader, act.char_id, item_id, alt_target)
			if bool(place_alt.get("ok", false)):
				_finalize_reading_activity(act, act_rec, "world_surface")
				return

	var stow_r: Dictionary = ledger.stow_held_item(scene_loader, act.char_id, item_id)
	_finalize_reading_activity(act, act_rec, "backpack" if bool(stow_r.get("ok", false)) else "held")


func advance_activities(delta: float, non_autonomous_only: bool = false) -> void:
	if delta <= 0.0 or scene_loader == null:
		return
	var ws = _get_world_session()
	var ledger = _get_item_ledger()
	if ws == null or ledger == null or ws.activities.is_empty():
		return
	var cur_scene: String = scene_loader.current_scene_path
	if cur_scene.begins_with("guest://"):
		return

	# 1. 切镜头期间的离场房间简化推进（与关机补算严格分离）
	var off_events: Array[Dictionary] = ws.tick_offscene_activities(cur_scene, delta, scene_loader.catalog)
	for ev in off_events:
		emit_signal("activity_lifecycle_event", ev)

	# 2. 当前活跃场景内的进行中活动
	var keys: Array = ws.activities.keys()
	var any_reading_progressed := false
	for ck in keys:
		var cid: String = String(ck)
		if not ws.activities.has(cid):
			continue
		var act_rec: Dictionary = ws.activities[cid]
		if String(act_rec.get("kind", "")) != "reading":
			continue
		if String(act_rec.get("scene_path", "")) != cur_scene:
			continue
		var act: ValleyResidentActor = _find_actor(cid)
		if act == null or not is_instance_valid(act):
			continue
		var phase: String = String(act_rec.get("phase", ""))

		if phase == "seeking_seat":
			var seat_uid: String = String(act_rec.get("seat_uid", ""))
			if act.state == ValleyResidentActor.State.WALKING and not seat_uid.is_empty() and scene_loader._is_seat_uid_occupied(seat_uid, act):
				act.cancel_navigation("seat_taken")
			continue

		if phase != "reading":
			continue
		if non_autonomous_only and String(act_rec.get("source", "autonomous")) == "autonomous":
			continue

		var item_id: String = String(act_rec.get("item_id", ""))
		var held: Dictionary = ledger.get_held_item_for(act.char_id)
		if held.is_empty() or String(held.get("item_id", "")) != item_id:
			interrupt_resident_activity(cid, "item_moved")
			continue

		var step_s: float = 0.0
		if delta >= 0.5:
			step_s = delta + float(_read_flush_accum.get(cid, 0.0))
			_read_flush_accum[cid] = 0.0
		else:
			var buf: float = float(_read_flush_accum.get(cid, 0.0)) + delta
			if buf >= 1.0:
				step_s = buf
				_read_flush_accum[cid] = 0.0
			else:
				_read_flush_accum[cid] = buf
				continue

		var adv: Dictionary = ledger.advance_reading_progress(item_id, step_s * READING_PROGRESS_PER_SEC, act.char_id)
		var new_prog: float = float(act_rec.get("current_progress", 0.0))
		if bool(adv.get("ok", false)):
			new_prog = float(((adv["item"] as Dictionary).get("state", {}) as Dictionary).get("reading_progress", new_prog))
		var elapsed: float = float(act_rec.get("session_elapsed_s", 0.0)) + step_s
		act_rec["session_elapsed_s"] = snappedf(elapsed, 0.01)
		act_rec["current_progress"] = snappedf(new_prog, 0.0001)
		act_rec["last_tick_unix"] = int(Time.get_unix_time_from_system())
		any_reading_progressed = true
		emit_signal("activity_lifecycle_event", {
			"event_kind": "reading_progress",
			"activity_id": String(act_rec.get("activity_id", "")),
			"char_id": act.char_id,
			"item_id": item_id,
			"item_title": String(act_rec.get("item_title", "书籍")),
			"scene_path": cur_scene,
			"seat_uid": String(act_rec.get("seat_uid", "")),
			"book_opened": true,
			"start_progress": float(act_rec.get("start_progress", 0.0)),
			"end_progress": float(act_rec["current_progress"]),
			"elapsed_s": float(act_rec["session_elapsed_s"]),
			"source": String(act_rec.get("source", "autonomous")),
			"outcome": "in_progress",
			"timestamp_unix": int(act_rec["last_tick_unix"]),
		})

		if act.active_bubble_info.is_empty() and int(floorf(elapsed)) % 7 == 0:
			act.show_pixel_bubble("book", "", 3.6)

		var target_dur: float = maxf(4.0, float(act_rec.get("target_duration_s", 16.0)))
		if elapsed >= target_dur or new_prog >= 0.9999:
			_begin_reading_put_away(act, act_rec)

	if any_reading_progressed and main_ctrl != null and main_ctrl.get("pocket_hud") != null:
		_hud_refresh_accum += delta
		if _hud_refresh_accum >= 1.2:
			_hud_refresh_accum = 0.0
			var hud = main_ctrl.get("pocket_hud")
			if bool(hud.get("is_resident_card_open")) and hud.has_method("_refresh_resident_card_contents"):
				hud.call("_refresh_resident_card_contents")


func reconcile_activities_for_current_scene() -> void:
	_rebind_actors()
	var ws = _get_world_session()
	var ledger = _get_item_ledger()
	if ws == null or ledger == null or scene_loader == null:
		return
	var cur_scene: String = scene_loader.current_scene_path
	if cur_scene.begins_with("guest://") or ws.activities.is_empty():
		return

	var keys: Array = ws.activities.keys()
	for ck in keys:
		var cid: String = String(ck)
		if not ws.activities.has(cid):
			continue
		var act_rec: Dictionary = ws.activities[cid]
		if String(act_rec.get("kind", "")) != "reading" or String(act_rec.get("scene_path", "")) != cur_scene:
			continue
		_read_flush_accum[cid] = 0.0
		var act: ValleyResidentActor = _find_actor(cid)
		if act == null or not is_instance_valid(act):
			continue
		var item_id: String = String(act_rec.get("item_id", ""))
		var phase: String = String(act_rec.get("phase", ""))

		if phase == "fetching_book":
			var chk: Dictionary = ledger.is_book_accessible_for(item_id, act.char_id, cur_scene, scene_loader)
			if not bool(chk.get("ok", false)):
				ws.activities.erase(cid)
			else:
				var src_s: String = String(act_rec.get("source", "autonomous"))
				var pref_seat: String = String(act_rec.get("preferred_seat_uid", ""))
				ws.activities.erase(cid)
				start_reading_activity(act.char_id, item_id, src_s, false, pref_seat)
			continue

		var held: Dictionary = ledger.get_held_item_for(act.char_id)
		if held.is_empty() or String(held.get("item_id", "")) != item_id:
			ws.activities.erase(cid)
			continue

		if phase == "seeking_seat":
			_begin_reading_seek_seat(act, act_rec, false, String(act_rec.get("preferred_seat_uid", "")))
		elif phase == "putting_away":
			_begin_reading_put_away(act, act_rec)
		elif phase == "reading":
			var seat_uid: String = String(act_rec.get("seat_uid", ""))
			if not seat_uid.is_empty() and not act.is_seated_or_seating():
				var host_uid: String = String(act_rec.get("seat_host_uid", seat_uid.split(":")[0]))
				var h_rec: Dictionary = scene_loader.find_record_by_uid(host_uid)
				if not h_rec.is_empty() and is_instance_valid(h_rec.get("node", null)) and not scene_loader._is_seat_uid_occupied(seat_uid, act):
					var s_info: Dictionary = scene_loader.find_nearest_seat_anchor((h_rec["node"] as Node3D).global_position, 2.5, true, act, h_rec["node"])
					if bool(s_info.get("found", false)):
						act.sit_at_socket(s_info, true)
						if capability_bus != null and act.occupied_seat_node != null:
							capability_bus.notify_seat_occupancy(scene_loader, act.occupied_seat_node, true, act.char_id)
			if act.held_item_id != item_id or act.equipped_prop_id != "book":
				ledger.reconcile_live_actors(scene_loader)
			_sync_reading_scheduler_phase(cid, item_id, String(act_rec.get("source", "autonomous")), "reading")
			if _actor_states.has(cid):
				var st_r: Dictionary = _actor_states[cid]
				st_r["last_role"] = "reading"
				st_r["last_summary"] = "正在读《%s》" % String(act_rec.get("item_title", "书籍"))


func _try_quiet_stroll(act: ValleyResidentActor, st: Dictionary, instant_nav: bool) -> Dictionary:
	if scene_loader == null or nav_graph == null or not nav_graph.is_baked:
		st["next_eval_t"] = _sim_clock + _rng.randf_range(9.0, 14.0)
		return {"ok": true, "char_id": act.char_id, "role": "quiet_idle", "summary": "安静发了会儿呆"}
	var origin: Vector3 = _actor_walk_origin(act)
	for _attempt in range(6):
		var ang: float = _rng.randf_range(0.0, TAU)
		var rad: float = _rng.randf_range(1.6, 3.8)
		var probe: Vector3 = origin + Vector3(cos(ang) * rad, 0.0, sin(ang) * rad)
		var snapped: Dictionary = _snap_walkable(probe, 1.4)
		if not bool(snapped.get("found", false)):
			continue
		var goal: Vector3 = snapped["pos"]
		if absf(goal.y - origin.y) > 0.55 or origin.distance_to(goal) < 1.1:
			continue
		var route: Dictionary = nav_graph.find_path_world(scene_loader.get_world_3d(), origin, goal, true)
		var rwps: Array = route.get("waypoints", [])
		if not bool(route.get("ok", false)) or bool(route.get("partial", false)) or rwps.is_empty():
			continue
		if act.is_seated_or_seating():
			var prev_s: Node3D = act.occupied_seat_node
			act.stand_up_to(act.last_stand_pos, true)
			if capability_bus != null and prev_s != null:
				capability_bus.notify_seat_occupancy(scene_loader, prev_s, false, act.char_id)
		var cid: String = act.char_id.to_lower()
		var job_tag: String = "stroll_%s_%d" % [cid, Time.get_ticks_msec() % 100000]
		st["active_job"] = {"job_tag": job_tag, "quiet_stroll": true}
		st["last_role"] = "quiet_stroll"
		st["last_summary"] = "在屋里慢慢踱步"
		st["next_eval_t"] = _sim_clock + _rng.randf_range(10.0, 16.0)
		var wps: Array[Vector3] = []
		wps.assign(rwps)
		act.follow_nav_waypoints(wps, 3.1, instant_nav, {"autonomy_job_tag": job_tag, "quiet_stroll": true})
		return {"ok": true, "char_id": act.char_id, "role": "quiet_stroll", "summary": "在屋里慢慢踱步"}
	st["next_eval_t"] = _sim_clock + _rng.randf_range(9.0, 14.0)
	return {"ok": true, "char_id": act.char_id, "role": "quiet_idle", "summary": "安静发了会儿呆"}


var _shelter_accum: float = 0.0

func _process(delta: float) -> void:
	_sim_clock += delta
	if scene_loader == null:
		return
	if navigation_service.get_pending_portal_count() > 0:
		navigation_service.tick_pending_portals(scene_loader, main_ctrl)
	if workbench != null and workbench.is_open and (workbench.is_topology_mode or workbench.is_terra_mode or workbench.grabbed_node != null):
		return
	_tick_timed_commands(delta)
	_watchdog_accum += delta
	if _watchdog_accum >= 0.5:
		var dt_wd: float = _watchdog_accum
		_watchdog_accum = 0.0
		_tick_scheduler_watchdog(dt_wd)
	_needs_accum += delta
	if _needs_accum >= 0.5:
		var dt_needs: float = _needs_accum
		_needs_accum = 0.0
		_tick_resident_needs(dt_needs)
	if enabled:
		advance_activities(delta)
	else:
		# 即使暂停自由调度，玩家/Agent 明确下达的活动仍继续推进
		advance_activities(delta, true)
	if not enabled:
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
	return "%s|%d|%d|%s" % [scene_loader.current_scene_path, _affordance_epoch, scene_loader.spawned_records.size(), nav_sig]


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

		var label_zh: String = _clean_consumer_label(String(b_meta.get("label", "")), "家具")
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
				var seat_probes: Array[Vector3] = [
					Vector3(local_anc.x, 0.0, front_z + 0.62),
					Vector3(float(max_a[0]) + 0.56, 0.0, local_anc.z),
					Vector3(float(min_a[0]) - 0.56, 0.0, local_anc.z),
					Vector3(local_anc.x, 0.0, back_z - 0.60),
				]
				var snap_p: Vector3 = inst.to_global(seat_probes[0])
				var seat_found: bool = not nav_ready
				if nav_ready:
					for sp_local in seat_probes:
						var sp_world: Vector3 = inst.to_global(sp_local)
						var ns: Dictionary = _snap_walkable(sp_world, 1.65)
						if not bool(ns.get("found", false)):
							continue
						var cand_p: Vector3 = ns["pos"]
						if absf(cand_p.y - sp_world.y) > 0.52:
							continue
						if not scene_loader.can_reach_interaction(cand_p, rec, cand_p):
							continue
						snap_p = cand_p
						seat_found = true
						break
				if not seat_found:
					continue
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

	# 夏雨天户外自动优先选择同高程实心遮阳篷/市集摊檐下避雨，拒绝淋雨坐露天木椅
	if rainy_out:
		if role == "window_nature" and bool(aff.get("is_rain_shelter", false)):
			score += 1.25
			if absf(app_p.y - actor_floor_y) < 0.8:
				score += 0.35
			else:
				score -= 0.85
		elif role == "rest_seat" and scene_loader != null and not scene_loader.is_indoor_scene:
			if scene_loader.is_world_point_rain_sheltered(app_p, -0.04):
				score += 0.45
			else:
				score -= 1.15
		elif role == "window_nature":
			score -= 0.55
		elif role == "culinary_tea":
			score += 0.35

	# 黄昏/夜晚围炉夜话与音乐沙龙聆听磁吸: 篝火/壁炉旁座位与正在奏乐同伴附近的空座显著升温!
	if scene_loader != null and role in ["rest_seat", "culinary_tea"]:
		for rec_h in scene_loader.spawned_records:
			var rn_h: Node3D = rec_h.get("node", null)
			if not is_instance_valid(rn_h):
				continue
			var cap_h: Dictionary = rec_h.get("capabilities", {})
			var tags_h: Array = cap_h.get("tags", [])
			var st_h: Dictionary = cap_h.get("state", {})
			if is_evening_or_night and tags_h.has("thermal") and bool(st_h.get("active_heat", st_h.get("heated", st_h.get("powered", false)))):
				if rn_h.global_position.distance_to(app_p) < 3.8:
					score += 0.68
			elif tags_h.has("musical") and bool(st_h.get("playing", false)) and role == "rest_seat":
				if rn_h.global_position.distance_to(app_p) < 4.8:
					score += 0.55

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
	# 严禁凭空变出书本道具，也绝不覆盖角色当前真实持有的账本物品
	if prop_id == "book" or not act.held_item_id.is_empty():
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

	var ws = _get_world_session()
	# 每次心跳至多调度 1 位到期空闲角色开启下一段微生活，节奏舒缓自然不嘈杂
	for act in scene_loader.resident_actors:
		if not is_instance_valid(act):
			continue
		var cid: String = act.char_id.to_lower()
		var st: Dictionary = _actor_states.get(cid, {})
		if _sim_clock < float(st.get("override_until_t", 0.0)):
			continue
		if action_scheduler.get_active_priority(cid) > ActionSchedulerScript.PRIO_IDLE:
			continue
		if _sim_clock < float(st.get("next_eval_t", 0.0)):
			continue
		if ws != null and ws.activities.has(cid):
			continue
		if act.state == ValleyResidentActor.State.WALKING or act.state == ValleyResidentActor.State.HOPPING_TO_SEAT or act.state == ValleyResidentActor.State.HOPPING_TO_STAND:
			continue
		# A player command may replace the route without a completion callback.
		if not (st.get("active_job", {}) as Dictionary).is_empty():
			st["active_job"] = {}

		if _try_micro_drama(act, st):
			return

		var res: Dictionary = trigger_autonomous_step_for(cid, "", false)
		if bool(res.get("ok", false)):
			return


func _try_micro_drama(act: ValleyResidentActor, st: Dictionary) -> bool:
	if not enabled or scene_loader == null or act == null or not is_instance_valid(act):
		return false
	if scene_loader.current_scene_path.begins_with("guest://"):
		return false
	var cid: String = act.char_id.to_lower()
	var ws = _get_world_session()
	if ws != null and ws.activities.has(cid):
		return false
	if _sim_clock < float(st.get("micro_drama_cd_until", 0.0)):
		return false
	var day_s: int = int(ws.world_clock.day_serial) if (ws != null and ws.world_clock != null) else 1
	if int(st.get("micro_drama_day", -1)) != day_s:
		st["micro_drama_day"] = day_s
		st["micro_drama_count"] = 0
	if int(st.get("micro_drama_count", 0)) >= 6:
		return false
	var rt = main_ctrl.get("gameplay_runtime") if main_ctrl != null else null
	if rt == null or ws == null:
		return false

	var prefs: Dictionary = _resolve_persona_prefs(act.char_id)
	var habits: Dictionary = prefs.get("habits", {}) as Dictionary if prefs.get("habits", null) is Dictionary else {}
	var is_outdoor: bool = not scene_loader.is_indoor_scene
	var need_st: Dictionary = resident_needs.get_state(cid)
	var rain_amt: float = 0.0
	if rt.get("last_weather_sample") is Dictionary:
		rain_amt = float((rt.get("last_weather_sample") as Dictionary).get("rain_intensity", 0.0))
	if scene_loader.scene_weather == "summer_rain":
		rain_amt = maxf(rain_amt, 0.75)

	# 1. Hungry self-initiated dining at hot tabletop dish (single-diner two-stage shared meal)
	if float(need_st.get("fullness", 1.0)) < 0.35 and ws.item_ledger != null:
		var found_hot_dish: bool = false
		var surf_items: Array[Dictionary] = ws.item_ledger.get_surface_items_in_scene(scene_loader.current_scene_path)
		for sit in surf_items:
			var sk: String = String(sit.get("kind", "")).to_lower()
			var sst: Dictionary = sit.get("state", {}) if sit.get("state", null) is Dictionary else {}
			if (sk in ["food", "dish", "tea", "drink"]) and int(sst.get("servings_left", sst.get("servings_remaining", 0))) > 0 and float(sst.get("temp_c", 22.0)) >= 40.0:
				found_hot_dish = true
				var solo_diners: Array[String] = [act.char_id]
				var mres: Dictionary = rt.host_tabletop_shared_meal(String(sit.get("item_id", "")), "", solo_diners, "autonomy")
				if bool(mres.get("ok", false)):
					st["micro_drama_cd_until"] = _sim_clock + 95.0
					st["micro_drama_count"] = int(st.get("micro_drama_count", 0)) + 1
					st["next_eval_t"] = _sim_clock + 16.0
					return true
		if not found_hot_dish and rt.has_method("note_thwarted_affordance"):
			rt.call("note_thwarted_affordance", cid, "hot_meal", scene_loader.current_scene_path)

	# 1b. Stage 8 Pillar 2: Observe genuine thwarted affordances (strictly factual, zero fabricated quests)
	if rt.has_method("note_thwarted_affordance"):
		var cur_hr: float = _get_solar_hour()
		if (not is_outdoor) and (cur_hr >= 18.0 or cur_hr <= 6.2) and rt.has_method("_scene_has_lit_lamp_record") and (rt.call("_scene_has_lit_lamp_record") as Dictionary).is_empty():
			rt.call("note_thwarted_affordance", cid, "warm_lamp", scene_loader.current_scene_path)
		var is_chilly_out: bool = is_outdoor and (rain_amt >= 0.45 or scene_loader.scene_weather == "soft_snow" or String((rt.get("last_weather_sample") as Dictionary).get("season", "") if rt.get("last_weather_sample") is Dictionary else "") == "winter")
		if is_chilly_out and rt.has_method("_scene_has_hearth_record") and (rt.call("_scene_has_hearth_record") as Dictionary).is_empty():
			rt.call("note_thwarted_affordance", cid, "warm_hearth", scene_loader.current_scene_path)
		if rt.has_method("_scene_find_free_seat_uid") and String(rt.call("_scene_find_free_seat_uid")).is_empty():
			rt.call("note_thwarted_affordance", cid, "cozy_seat", scene_loader.current_scene_path)
		if is_outdoor and rain_amt < 0.45 and not rt.has_accessible_tool(act.char_id, "fishing_rod"):
			var tg_w = main_ctrl.get("terrain_grid") if main_ctrl != null else null
			if tg_w != null and bool(tg_w.get("is_active")):
				rt.call("note_thwarted_affordance", cid, "fishing_rod", scene_loader.current_scene_path)
		if rt.has_method("get_tonight_forecast_summary"):
			var tfc: Dictionary = rt.call("get_tonight_forecast_summary")
			if not String(tfc.get("tonight_phenomenon", "")).is_empty():
				rt.call("note_thwarted_affordance", cid, "stargaze", scene_loader.current_scene_path)

	# Build weighted candidate pool among living micro-dramas
	var candidates: Array[Dictionary] = []

	# 2. Garden watering (unwatered planted outdoor plot)
	if is_outdoor and rain_amt < 0.35 and rt.get("garden") != null and rt.has_accessible_tool(act.char_id, "watering_can"):
		for puid_v in rt.garden.plots.keys():
			var puid: String = String(puid_v)
			var pd: Dictionary = rt.garden.get_plot(puid)
			if String(pd.get("scene_path", "")) != scene_loader.current_scene_path:
				continue
			var pls: Array[Dictionary] = rt.garden.list_plants_in_plot(puid)
			var needs_w: bool = false
			for pl in pls:
				if int(pl.get("last_watered_day", -999)) < day_s:
					needs_w = true
					break
			if needs_w:
				var rec_p: Dictionary = scene_loader.find_record_by_uid(puid)
				if not rec_p.is_empty() and (nav_graph == null or not nav_graph.is_baked or bool(nav_graph.compute_asset_approach_point(scene_loader, rec_p, act.current_anchor_pos, act).get("ok", false))):
					candidates.append({"kind": "water", "weight": float(habits.get("water", 0.6)), "target_uid": puid})
					break

	# 3. Autonomous shore fishing (only when rain < 0.5, rod accessible, water reachable)
	if is_outdoor and rain_amt < 0.5 and rt.get("fishing") != null and rt.has_accessible_tool(act.char_id, "fishing_rod"):
		var tg = main_ctrl.get("terrain_grid") if main_ctrl != null else null
		if tg != null and bool(tg.get("is_active")):
			var best_wc := Vector2i(-1, -1)
			var best_d := 1.0e9
			for rz in range(1, int(tg.rows) - 1):
				for cx in range(1, int(tg.cols) - 1):
					if tg.is_water(cx, rz):
						var sh: Dictionary = rt.fishing.find_shore_for_water(tg, Vector2i(cx, rz))
						if bool(sh.get("ok", false)):
							var sp: Vector3 = sh["shore_pos"]
							var d_s: float = sp.distance_to(act.current_anchor_pos)
							if d_s < best_d and d_s <= 14.0:
								best_d = d_s
								best_wc = Vector2i(cx, rz)
			if best_wc.x >= 0:
				candidates.append({"kind": "fish", "weight": float(habits.get("fish", 0.5)), "water_cell": best_wc})

	# 4. Forage ripe ground fruit
	if is_outdoor and rt.get("foraging") != null:
		var frs: Array[Dictionary] = rt.foraging.list_fruits_in_scene(scene_loader.current_scene_path)
		for fr in frs:
			if String(fr.get("state", "")) == "world_ground":
				var pv: Variant = fr.get("pos", Vector3.ZERO)
				var gp: Vector3 = pv if pv is Vector3 else Vector3.ZERO
				if pv is Array and (pv as Array).size() >= 3:
					gp = Vector3(float((pv as Array)[0]), float((pv as Array)[1]), float((pv as Array)[2]))
				if gp.distance_to(act.current_anchor_pos) <= 12.0:
					candidates.append({"kind": "forage", "weight": float(habits.get("forage", 0.6)), "target_pos": gp, "tree_id": String(fr.get("tree_id", ""))})
					break

	# 5. Spontaneous small gift offer to player (resident holds shareable non-protected item, no pending gift)
	if ws.item_ledger != null and not rt.has_pending_gift_from(act.char_id):
		var bp_items: Array[Dictionary] = ws.item_ledger.get_backpack_items_for(act.char_id)
		for bi in bp_items:
			var bk: String = String(bi.get("kind", "")).to_lower()
			var bst: Dictionary = bi.get("state", {}) if bi.get("state", null) is Dictionary else {}
			if bk in ["fruit", "flower", "fish", "herb"] and not bool(bst.get("protected", false)):
				candidates.append({"kind": "gift", "weight": float(habits.get("gift", 0.5)) * 0.65, "item_id": String(bi.get("item_id", ""))})
				break

	# 6. Natural phenomenon / sunset stargazing
	var phen: String = String(rt.get("current_phenomenon")) if rt != null else ""
	if is_outdoor and (not phen.is_empty() or _get_solar_hour() >= 17.2 or _get_solar_hour() <= 6.8):
		candidates.append({"kind": "gaze", "weight": float(habits.get("gaze", 0.7)) * (1.5 if not phen.is_empty() else 0.45)})

	if candidates.is_empty():
		return false
	# Keep natural pacing: ~32% chance on eligible eval ticks so furniture/reading autonomy stays lively too
	if _rng.randf() > 0.34:
		return false

	var total_w: float = 0.0
	for c in candidates:
		total_w += maxf(0.05, float(c.get("weight", 0.5)))
	var pick_r: float = _rng.randf() * total_w
	var chosen: Dictionary = candidates[0]
	var acc_w: float = 0.0
	for c2 in candidates:
		acc_w += maxf(0.05, float(c2.get("weight", 0.5)))
		if pick_r <= acc_w:
			chosen = c2
			break

	var dk: String = String(chosen.get("kind", ""))
	var dispatched: bool = false
	match dk:
		"water":
			var r_w: Dictionary = execute_player_command(act.char_id, {"verb": "water", "target_uid": String(chosen["target_uid"]), "duration_s": 4.0}, "replace", "autonomy")
			dispatched = bool(r_w.get("ok", false))
		"fish":
			var r_f: Dictionary = execute_player_command(act.char_id, {"verb": "fish", "water_cell": chosen["water_cell"], "duration_s": 14.0}, "replace", "autonomy")
			dispatched = bool(r_f.get("ok", false))
		"forage":
			var r_fo: Dictionary = execute_player_command(act.char_id, {"verb": "forage", "target_uid": String(chosen.get("tree_id", "")), "target_pos": chosen["target_pos"], "duration_s": 3.0}, "replace", "autonomy")
			dispatched = bool(r_fo.get("ok", false))
		"gift":
			var r_g: Dictionary = rt.create_resident_gift_offer(act.char_id, "player", String(chosen["item_id"]), "")
			if bool(r_g.get("ok", false)):
				if act.state == ValleyResidentActor.State.STANDING:
					act.trigger_greet_hop()
				act.show_pixel_bubble("heart", "", 3.4)
				dispatched = true
		"gaze":
			act.show_pixel_bubble("sparkle" if not phen.is_empty() else "leaf", "", 3.4)
			dispatched = true

	if dispatched:
		st["micro_drama_cd_until"] = _sim_clock + 95.0 + _rng.randf_range(0.0, 35.0)
		st["micro_drama_count"] = int(st.get("micro_drama_count", 0)) + 1
		st["next_eval_t"] = _sim_clock + 14.0
		return true
	return false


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
	var icon_pairs: Array[Array] = [
		["sparkle", "heart"],
		["chat", "heart"],
		["leaf", "sparkle"]
	]
	var pick: Array = icon_pairs[posmod(_rng.randi(), icon_pairs.size())]
	a.face_towards_world_pos(b.current_anchor_pos, 6.2)
	b.face_towards_world_pos(a.current_anchor_pos, 6.2)
	if a.state == ValleyResidentActor.State.STANDING:
		a.trigger_greet_hop()
	if b.state == ValleyResidentActor.State.STANDING:
		b.trigger_greet_hop()
	a.show_pixel_bubble(String(pick[0]), "", 4.2)
	b.show_pixel_bubble(String(pick[1]), "", 4.4)

	var name_a: String = _resolve_display_name(a.char_id)
	var name_b: String = _resolve_display_name(b.char_id)
	var ca: String = a.char_id.to_lower()
	var cb: String = b.char_id.to_lower()
	if _actor_states.has(ca):
		(_actor_states[ca] as Dictionary)["next_eval_t"] = _sim_clock + 7.5
		(_actor_states[ca] as Dictionary)["last_summary"] = "与%s碰面致意" % name_b
	if _actor_states.has(cb):
		(_actor_states[cb] as Dictionary)["next_eval_t"] = _sim_clock + 8.0
		(_actor_states[cb] as Dictionary)["last_summary"] = "向%s回应致意" % name_a

	var sum_txt: String = "和%s碰面打了招呼" % name_b
	_record_event("social_encounter", a.char_id, b.char_id, sum_txt)
	emit_signal("activity_lifecycle_event", {
		"event_kind": "social_encounter",
		"kind": "social",
		"icon": "users",
		"char_id": a.char_id,
		"participants": [a.char_id, b.char_id],
		"target_uid": b.char_id,
		"target_label": name_b,
		"scene_path": scene_loader.current_scene_path if scene_loader != null else "",
		"source": "autonomous",
		"outcome": "done",
		"summary": sum_txt,
		"timestamp_unix": int(Time.get_unix_time_from_system()),
	})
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
	if action_scheduler.get_active_priority(cid) > ActionSchedulerScript.PRIO_AUTONOMY:
		return {"ok": false, "char_id": cid, "reason": "higher_priority_active"}
	if act.state == ValleyResidentActor.State.WALKING:
		return {"ok": false, "char_id": cid, "reason": "already_walking"}
	var ws = _get_world_session()
	if preferred_role == "reading":
		return start_reading_activity(act.char_id, "", "autonomous", instant_nav)
	if preferred_role == "quiet_stroll":
		return _try_quiet_stroll(act, st, instant_nav)
	if preferred_role.is_empty():
		if ws != null and ws.activities.has(cid):
			return {"ok": false, "char_id": cid, "reason": "activity_in_progress"}
		# 存在真实可读的书时，优先自然开启一轮完整阅读，而非机械空逛
		var ledger = _get_item_ledger()
		if ledger != null and scene_loader != null and not scene_loader.current_scene_path.begins_with("guest://"):
			var raw_books: Array[Dictionary] = ledger.find_accessible_books_for(act.char_id, scene_loader.current_scene_path, _get_claimed_reading_books(cid), scene_loader)
			var cands_b: Array[Dictionary] = []
			for rb in raw_books:
				if float((rb.get("state", {}) as Dictionary).get("reading_progress", 0.0)) < 0.9999:
					cands_b.append(rb)
			if not cands_b.is_empty():
				var read_prob: float = 0.60 if String(st.get("last_role", "")) != "reading" else 0.18
				if _rng.randf() < read_prob:
					var read_try: Dictionary = start_reading_activity(act.char_id, "", "autonomous", instant_nav)
					if bool(read_try.get("ok", false)):
						return read_try
		# 偶尔安静发呆或慢悠悠踱步，避免机械反复在家具之间折返
		var idle_roll: float = _rng.randf()
		if idle_roll < 0.14 and String(st.get("last_role", "")) != "quiet_idle":
			st["last_role"] = "quiet_idle"
			st["last_summary"] = "静静看了一会儿风景"
			st["next_eval_t"] = _sim_clock + _rng.randf_range(9.0, 15.0)
			return {"ok": true, "char_id": act.char_id, "role": "quiet_idle", "summary": "静静看了一会儿风景"}
		if idle_roll < 0.24 and String(st.get("last_role", "")) != "quiet_stroll":
			return _try_quiet_stroll(act, st, instant_nav)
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
	var origin := _actor_walk_origin(act)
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
		var safe_p2: Vector3 = scene_loader.resolve_safe_seat_stand_pos(prev_seat, act.current_anchor_pos, act.seat_facing_deg, act.last_stand_pos)
		act.last_stand_pos = safe_p2
		act.stand_up_to(safe_p2, true)
		if capability_bus != null and prev_seat != null:
			capability_bus.notify_seat_occupancy(scene_loader, prev_seat, false, act.char_id)
	elif act.state == ValleyResidentActor.State.HOPPING_TO_STAND:
		act.stand_up_to(act.last_stand_pos, true)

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


func _on_actor_navigation_completed(char_id: String, final_pos: Vector3, arrived: bool, nav_meta: Dictionary) -> void:
	var cid: String = char_id.to_lower()
	var route_owner: String = String(nav_meta.get("owner", "")).strip_edges().to_lower()
	if route_owner == "daemon":
		return
	var kind_s: String = String(nav_meta.get("kind", ""))
	if kind_s == "scheduler_cross_portal" or (kind_s == "cross_portal" and route_owner == "scheduler"):
		var act_p: ValleyResidentActor = _find_actor(cid)
		if act_p != null:
			navigation_service.on_actor_navigation_completed(act_p, final_pos, arrived, nav_meta, scene_loader, main_ctrl, -1, "scheduler")
		return
	var job_tag: String = String(nav_meta.get("autonomy_job_tag", ""))
	if job_tag.is_empty():
		return
	if not arrived and String(nav_meta.get("reason", "")) == "replaced":
		return
	if not _actor_states.has(cid):
		return
	var st: Dictionary = _actor_states[cid]
	var is_scheduled_cmd: bool = nav_meta.has("scheduled_cmd_id")
	var is_non_auto_read: bool = false
	if nav_meta.has("reading_phase"):
		var ws_cb = _get_world_session()
		if ws_cb != null and ws_cb.activities.has(cid):
			var rec_cb: Dictionary = ws_cb.activities[cid]
			if String(rec_cb.get("source", "autonomous")) != "autonomous":
				is_non_auto_read = true
	if _sim_clock < float(st.get("override_until_t", 0.0)) and not is_non_auto_read and not is_scheduled_cmd:
		st["active_job"] = {}
		return
	var active_job: Dictionary = st.get("active_job", {})
	if String(active_job.get("job_tag", "")) != job_tag:
		return
	st["active_job"] = {}

	var act: ValleyResidentActor = _find_actor(cid)
	if is_scheduled_cmd:
		_on_scheduled_nav_arrived(act, cid, arrived, nav_meta, active_job)
		return
	if nav_meta.has("reading_phase"):
		if act == null:
			interrupt_resident_activity(cid, "actor_missing")
			return
		var r_phase: String = String(nav_meta.get("reading_phase", ""))
		if r_phase == "fetching_book":
			_on_reading_fetch_arrived(act, cid, arrived, nav_meta)
		elif r_phase == "seeking_seat":
			_on_reading_seat_arrived(act, cid, arrived, nav_meta, active_job)
		elif r_phase == "putting_away":
			_on_reading_put_away_arrived(act, cid, arrived, nav_meta)
		return

	if bool(nav_meta.get("quiet_stroll", false)):
		st["next_eval_t"] = _sim_clock + _rng.randf_range(8.5, 14.0)
		return

	var aff: Dictionary = active_job.get("affordance", {})
	if not arrived:
		if nav_meta.get("reason", "") in ["blocked", "wrong_level", "reservation_timeout", "resident_blocked"]:
			st["retry_after"] = {"uid": String(aff.get("inst_uid", "")), "time": _sim_clock + 30.0}
		st["next_eval_t"] = _sim_clock + 4.5
		return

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
	var lbl: String = _clean_consumer_label(String(aff.get("label", "")), "家具")
	var prefs: Dictionary = _resolve_persona_prefs(cid)
	var fav_drink: String = String(prefs.get("drink", "tea_cup"))
	var rainy_out: bool = _is_rainy_outdoor()
	var hour: float = _get_solar_hour()
	var summary: String = ""
	var j_kind: String = "daily"
	var j_icon: String = "leaf"
	var j_item_title: String = ""
	var j_outcome: String = "done"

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
					act.show_pixel_bubble("sparkle", "", 4.6)
				else:
					_equip_auto_activity_prop(act, fav_drink)
					act.show_pixel_bubble("tea", "", 4.6)
				st["next_eval_t"] = _sim_clock + _rng.randf_range(14.0, 21.0)
				j_kind = "seat"
				j_icon = "seat"
				summary = "坐在%s上惬意小憩" % lbl

		"musical_stage":
			_equip_auto_activity_prop(act, "music_sheet")
			act.trigger_greet_hop()
			act.show_pixel_bubble("music", "", 4.6)
			st["next_eval_t"] = _sim_clock + _rng.randf_range(11.5, 16.5)
			j_kind = "music"
			j_icon = "music"
			summary = "在%s旁聆听乐曲" % lbl

		"culinary_tea":
			var prop_c: String = "croissant" if ("bakery" in bid or "cake" in bid) else fav_drink
			_equip_auto_activity_prop(act, prop_c)
			act.show_pixel_bubble("tea", "", 4.6)
			st["next_eval_t"] = _sim_clock + _rng.randf_range(10.5, 15.0)
			j_kind = "tea"
			j_icon = "cup"
			summary = "在%s旁泡茶享点心" % lbl

		"study_craft":
			if "easel" in bid:
				_equip_auto_activity_prop(act, "paintbrush")
				act.show_pixel_bubble("sparkle", "", 4.6)
				j_kind = "craft_draw"
				j_icon = "sparkle"
				j_item_title = "画笔"
				j_outcome = "tool_held"
				summary = "在%s前拿起了画笔" % lbl
			elif "potting" in bid or "trellis" in bid:
				_equip_auto_activity_prop(act, "watering_can")
				act.show_pixel_bubble("leaf", "", 4.6)
				j_kind = "tool_pickup"
				j_icon = "leaf"
				j_item_title = "水壶"
				j_outcome = "tool_held"
				summary = "在%s旁拿起了水壶" % lbl
			else:
				act.show_pixel_bubble("sparkle", "", 4.2)
				j_kind = "tidy"
				j_icon = "sparkle"
				summary = "在%s前整理了一会儿" % lbl
			st["next_eval_t"] = _sim_clock + _rng.randf_range(11.0, 16.0)

		"lighting_tender":
			j_kind = "lamp"
			j_icon = "lamp"
			if bool(aff.get("daytime_turn_off", false)):
				if not (st.get("day_extinguished_uids", null) is Dictionary):
					st["day_extinguished_uids"] = {}
				(st["day_extinguished_uids"] as Dictionary)[uid] = true
				act.show_pixel_bubble("check", "", 4.2)
				st["next_eval_t"] = _sim_clock + _rng.randf_range(10.0, 14.5)
				summary = "顺手熄灭了%s" % lbl
			else:
				_equip_auto_activity_prop(act, "hand_lantern")
				act.trigger_greet_hop()
				act.show_pixel_bubble("sparkle", "", 4.4)
				st["next_eval_t"] = _sim_clock + _rng.randf_range(8.5, 12.5)
				summary = "点亮了%s" % lbl

		"window_nature":
			j_kind = "window"
			j_icon = "leaf"
			if rainy_out:
				if scene_loader.is_world_point_rain_sheltered(act.current_anchor_pos, -0.04):
					if (act.equipped_prop_id in ["umbrella", "rain_umbrella"]) and bool(act.get_meta("auto_rain_umbrella", false)):
						act.unequip_handheld_prop()
					act.show_pixel_bubble("sparkle", "", 4.6)
					summary = "在%s檐下收伞听雨" % lbl
				else:
					act.equip_handheld_prop(scene_loader.catalog, "umbrella")
					act.set_meta("auto_rain_umbrella", true)
					act.show_pixel_bubble("sweat", "", 4.6)
					summary = "撑伞来到%s旁听雨" % lbl
			else:
				_equip_auto_activity_prop(act, "flower_bouquet")
				act.show_pixel_bubble("leaf", "", 4.6)
				summary = "来到%s边晒了会儿太阳" % lbl
			st["next_eval_t"] = _sim_clock + _rng.randf_range(10.0, 15.0)

	if not summary.is_empty():
		st["last_summary"] = summary
		_record_event("affordance_activity", act.char_id, uid, summary)
		emit_signal("activity_lifecycle_event", {
			"event_kind": "affordance_executed",
			"kind": j_kind,
			"icon": j_icon,
			"char_id": act.char_id,
			"participants": [act.char_id],
			"item_id": "",
			"item_title": j_item_title,
			"target_uid": uid,
			"target_label": lbl,
			"scene_path": scene_loader.current_scene_path,
			"source": "autonomous",
			"outcome": j_outcome,
			"summary": summary,
			"timestamp_unix": int(Time.get_unix_time_from_system()),
		})
		emit_signal("autonomous_activity_started", act.char_id, role, uid, summary)


func record_player_touch_perception(actor: ValleyResidentActor, _feedback: String = "") -> void:
	## 玩家轻触居民只记录被动感知，不中断导航、不清除预约、也不触发外部接管或唤醒 Agent。
	if actor == null or not is_instance_valid(actor):
		return
	_record_event("player_light_touch", actor.char_id, "player", "轻触回应")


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
	var ws = _get_world_session()
	var actors_out: Array[Dictionary] = []
	if scene_loader != null:
		for act in scene_loader.resident_actors:
			if not is_instance_valid(act):
				continue
			var cid: String = act.char_id.to_lower()
			var st: Dictionary = _actor_states.get(cid, {})
			var ov_rem: float = maxf(0.0, float(st.get("override_until_t", 0.0)) - _sim_clock)
			var cur_act: Dictionary = (ws.activities[cid] as Dictionary).duplicate(true) if (ws != null and ws.activities.has(cid)) else {}
			actors_out.append({
				"char_id": act.char_id,
				"state": act.get_state_name() if act.has_method("get_state_name") else str(act.state),
				"pos": [snappedf(act.position.x, 0.01), snappedf(act.position.y, 0.01), snappedf(act.position.z, 0.01)],
				"equipped_prop": act.equipped_prop_id,
				"held_item_id": act.held_item_id,
				"active_activity": cur_act,
				"last_role": String(st.get("last_role", "idle")),
				"last_uid": String(st.get("last_uid", "")),
				"last_summary": String(st.get("last_summary", "")),
				"status_phrase": get_status_phrase(act.char_id),
				"comfort_icons": get_resident_comfort_icons(act.char_id),
				"active_command": action_scheduler.get_active_command(cid),
				"queue_length": action_scheduler.get_queue(cid).size(),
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
		"active_activities": ws.activities.duplicate(true) if ws != null else {},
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


func _sync_reading_scheduler_phase(cid: String, item_id: String, source: String, phase: String) -> void:
	var active: Dictionary = action_scheduler.get_active_command(cid)
	if not active.is_empty() and String(active.get("verb", "")) == "read":
		action_scheduler.set_active_meta(cid, "reading_phase", phase)
		return
	var req_prio: int = ActionSchedulerScript.priority_for_source(source)
	if action_scheduler.get_active_priority(cid) <= req_prio:
		action_scheduler.submit(cid, {
			"verb": "read",
			"item_id": item_id,
			"meta": {"reading_phase": phase},
		}, "replace", source)


func get_status_phrase(char_id: String) -> String:
	var cid: String = char_id.strip_edges().to_lower()
	var act: ValleyResidentActor = _find_actor(cid)
	var ws = _get_world_session()
	var cur_act: Dictionary = (ws.activities[cid] as Dictionary) if (ws != null and ws.activities.has(cid)) else {}
	return action_scheduler.get_status_phrase(cid, act, cur_act)


func get_action_queue(actor_id: String) -> Array[Dictionary]:
	return action_scheduler.get_queue(actor_id)


func get_active_command(actor_id: String) -> Dictionary:
	return action_scheduler.get_active_command(actor_id)


func cancel_resident_commands(actor_id: String, reason: String = "cancelled") -> Dictionary:
	var cid: String = actor_id.strip_edges().to_lower()
	var drop_paused: bool = reason in ["player_stop", "stop", "clear_all"]
	_abort_scheduled(cid, reason, drop_paused)
	return {"ok": true, "char_id": cid, "reason": reason}


func get_resident_comfort_icons(char_id: String) -> Array[Dictionary]:
	return resident_needs.get_comfort_icons(char_id)


func get_resident_feelings_for_agent(char_id: String) -> Dictionary:
	var act: ValleyResidentActor = _find_actor(char_id)
	return resident_needs.get_feelings_for_agent(char_id, _build_env_info_for(act))


func _build_env_info_for(act: ValleyResidentActor) -> Dictionary:
	var is_indoor: bool = scene_loader != null and scene_loader.is_indoor_scene
	var rainy_out: bool = _is_rainy_outdoor()
	var sheltered: bool = is_indoor
	var has_umb: bool = false
	var near_hearth: bool = false
	var near_lamp: bool = false
	var crowded: int = 0
	if act != null and is_instance_valid(act) and scene_loader != null:
		if not is_indoor:
			sheltered = scene_loader.is_world_point_rain_sheltered(act.current_anchor_pos, -0.04)
		has_umb = act.equipped_prop_id in ["umbrella", "rain_umbrella"]
		for other in scene_loader.resident_actors:
			if is_instance_valid(other) and other != act:
				if other.current_anchor_pos.distance_to(act.current_anchor_pos) < 1.35:
					crowded += 1
		for rec in scene_loader.spawned_records:
			var rn: Node3D = rec.get("node", null)
			if not is_instance_valid(rn):
				continue
			var d_m: float = rn.global_position.distance_to(act.current_anchor_pos)
			if d_m > 3.2:
				continue
			var cap: Dictionary = rec.get("capabilities", {})
			var tags: Array = cap.get("tags", [])
			var st_c: Dictionary = cap.get("state", {})
			if tags.has("thermal") and bool(st_c.get("active_heat", st_c.get("heated", st_c.get("powered", false)))):
				near_hearth = true
			elif tags.has("lighting") and bool(st_c.get("powered", false)):
				near_lamp = true
	return {
		"is_indoor": is_indoor,
		"is_raining": rainy_out,
		"is_cold": (not is_indoor) and scene_loader.scene_weather == "soft_snow",
		"is_sheltered": sheltered,
		"has_umbrella": has_umb,
		"near_hearth": near_hearth,
		"near_lamp": near_lamp,
		"solar_hour": _get_solar_hour(),
		"crowded_nearby": crowded,
	}


func _tick_resident_needs(dt_sec: float) -> void:
	if scene_loader == null or scene_loader.resident_actors.is_empty():
		return
	var is_guest_sc: bool = scene_loader.current_scene_path.begins_with("guest://")
	if is_guest_sc:
		return
	var ws = _get_world_session()
	for act in scene_loader.resident_actors:
		if not is_instance_valid(act):
			continue
		var cid: String = act.char_id.to_lower()
		var env: Dictionary = _build_env_info_for(act)
		var tick_res: Dictionary = resident_needs.tick_needs(cid, dt_sec, env)

		var active_cmd: Dictionary = action_scheduler.get_active_command(cid)
		if not active_cmd.is_empty():
			resident_needs.apply_activity_effect(cid, String(active_cmd.get("verb", "")), dt_sec)
		elif ws != null and ws.activities.has(cid):
			resident_needs.apply_activity_effect(cid, String((ws.activities[cid] as Dictionary).get("kind", "")), dt_sec)
		elif act.is_seated_or_seating():
			resident_needs.apply_activity_effect(cid, "sit", dt_sec)

		if enabled and not is_guest_sc:
			var proposal: Dictionary = tick_res.get("self_care_proposal", {}) as Dictionary
			if not proposal.is_empty() and action_scheduler.get_active_priority(cid) < ActionSchedulerScript.PRIO_SELF_CARE:
				var sc_kind: String = String(proposal.get("kind", ""))
				resident_needs.mark_self_care_triggered(cid, sc_kind)
				execute_player_command(act.char_id, {
					"verb": String(proposal.get("verb", "nap")),
					"duration_s": 8.0,
					"label_zh": String(proposal.get("reason_zh", "")),
					"meta": {"self_care_kind": sc_kind},
				}, "replace", "self_care")
			else:
				var cd_left: float = maxf(0.0, float(_comfort_bubble_cooldown.get(cid, 6.0)) - dt_sec)
				_comfort_bubble_cooldown[cid] = cd_left
				var active_verb: String = String(active_cmd.get("verb", "")).strip_edges().to_lower()
				var busy_act: bool = (ws != null and ws.activities.has(cid)) or (active_verb in ["read", "fish", "cook"])
				if cd_left <= 0.0 and not busy_act and act.active_bubble_info.is_empty() and (act.state == ValleyResidentActor.State.STANDING or act.is_seated_or_seating()):
					var c_icons: Array[Dictionary] = resident_needs.get_comfort_icons(cid)
					if not c_icons.is_empty():
						var ck: String = String(c_icons[0].get("kind", ""))
						var emote_id: String = "coffee" if ck == "hungry" else ("think" if ck in ["sleepy", "tired"] else "sweat")
						act.show_pixel_bubble(emote_id, "", 2.6)
						_comfort_bubble_cooldown[cid] = 24.0

	# Also advance lightweight needs for off-scene residents tracked by world_session.
	if ws != null and not is_guest_sc and ws.residents is Dictionary and not (ws.residents as Dictionary).is_empty():
		resident_needs.tick_offscene_residents(
			ws.residents,
			scene_loader.current_scene_path,
			dt_sec,
			{
				"solar_hour": _get_solar_hour(),
				"is_raining": scene_loader.scene_weather == "summer_rain",
				"is_cold": scene_loader.scene_weather == "soft_snow",
				"season": "spring",
			},
			ws.activities
		)


func _tick_scheduler_watchdog(dt_sec: float, stale_threshold_s: float = 1.0) -> Array[String]:
	var cleaned: Array[String] = []
	var snap: Dictionary = action_scheduler.export_snapshot()
	var ws = _get_world_session()
	var rt_wd = main_ctrl.get("gameplay_runtime") if main_ctrl != null else null
	for raw_cid in snap.keys():
		var cid: String = String(raw_cid)
		var slot: Dictionary = snap[cid] as Dictionary
		var active_cmd: Dictionary = slot.get("active_cmd", {}) as Dictionary
		if active_cmd.is_empty():
			_stale_slot_age.erase(cid)
			continue
		var act: ValleyResidentActor = _find_actor(cid)
		var has_live_cast: bool = (
			String(active_cmd.get("verb", "")).to_lower() == "fish"
			and rt_wd != null
			and rt_wd.get("fishing") != null
			and not rt_wd.fishing.get_active_cast_for(cid).is_empty()
		)
		var is_alive: bool = (
			navigation_service.has_pending_portal(cid)
			or _timed_commands.has(cid)
			or has_live_cast
			or (ws != null and ws.activities.has(cid))
			or (act != null and act.state in [
				ValleyResidentActor.State.WALKING,
				ValleyResidentActor.State.HOPPING_TO_SEAT,
				ValleyResidentActor.State.HOPPING_TO_STAND,
			])
		)
		if is_alive:
			_stale_slot_age.erase(cid)
			continue
		var age: float = float(_stale_slot_age.get(cid, 0.0)) + dt_sec
		if age >= stale_threshold_s:
			_stale_slot_age.erase(cid)
			_abort_scheduled(cid, "watchdog_stale_slot", false)
			cleaned.append(cid)
		else:
			_stale_slot_age[cid] = age
	return cleaned


func _tick_timed_commands(delta: float) -> void:
	if _timed_commands.is_empty() or delta <= 0.0:
		return
	var keys: Array = _timed_commands.keys()
	for ck in keys:
		var cid: String = String(ck)
		if not _timed_commands.has(cid):
			continue
		var rec: Dictionary = _timed_commands[cid] as Dictionary
		var active_cmd: Dictionary = action_scheduler.get_active_command(cid)
		if active_cmd.is_empty() or String(active_cmd.get("id", "")) != String(rec.get("cmd_id", "")):
			_timed_commands.erase(cid)
			continue
		var rem: float = float(rec.get("remaining_s", 0.0)) - delta
		if rem > 0.0:
			rec["remaining_s"] = rem
			_timed_commands[cid] = rec
			continue
		_timed_commands.erase(cid)
		var act: ValleyResidentActor = _find_actor(cid)
		if act != null:
			var verb_done: String = String(rec.get("verb", ""))
			if verb_done == "cook":
				act.play_cooking_cue("done")
			elif verb_done == "fish":
				act.play_fishing_cue("landed")
			act.clear_activity_posture()
		var comp_res: Dictionary = action_scheduler.complete_active(cid, {"verb": String(rec.get("verb", ""))})
		_dispatch_next_from_scheduler(cid, comp_res)


static func _parse_target_pos(raw_pos: Variant, fallback: Vector3) -> Vector3:
	if raw_pos is Vector3:
		return raw_pos as Vector3
	if raw_pos is Array and (raw_pos as Array).size() >= 3:
		var ar: Array = raw_pos as Array
		return Vector3(float(ar[0]), float(ar[1]), float(ar[2]))
	return fallback


func execute_player_command(
	actor_id: String,
	cmd: Dictionary,
	mode: String = "replace",
	source: String = "player"
) -> Dictionary:
	## 统一执行玩家/自理/Agent 指令，支持 replace/append 队列与 13 项核心生活动词。
	_rebind_actors()
	if scene_loader == null:
		return {"ok": false, "reason": "scene_not_ready", "reason_zh": "场景尚未就绪"}
	if scene_loader.current_scene_path.begins_with("guest://"):
		return {"ok": false, "reason": "guest_owned", "reason_zh": "不能直接安排访客"}

	var act: ValleyResidentActor = _find_actor(actor_id)
	if act == null:
		return {"ok": false, "reason": "resident_not_found", "reason_zh": "找不到这位居民"}
	var cid: String = act.char_id.to_lower()
	var verb: String = String(cmd.get("verb", "")).strip_edges().to_lower()

	if verb == "stop":
		var stop_res: Dictionary = cancel_resident_commands(cid, "player_stop")
		stop_res["verb"] = "stop"
		stop_res["char_id"] = act.char_id
		return stop_res

	var sub_res: Dictionary = action_scheduler.submit(cid, cmd, mode, source)
	if not bool(sub_res.get("ok", false)):
		return sub_res
	if bool(sub_res.get("queued", false)):
		return sub_res

	var active_cmd: Dictionary = sub_res.get("command", {}) as Dictionary
	var exec_res: Dictionary = _dispatch_scheduled_command(cid, active_cmd)
	var out: Dictionary = sub_res.duplicate(true)
	out["dispatch"] = exec_res
	return out


func _dispatch_next_from_scheduler(cid: String, adv_res: Dictionary) -> void:
	var next_cmd: Dictionary = adv_res.get("next_cmd", {}) as Dictionary
	if next_cmd.is_empty():
		return
	var depth: int = int(_dispatch_guard.get(cid, 0))
	if depth >= 16:
		_abort_scheduled(cid, "dispatch_depth_limit", true)
		return
	_dispatch_guard[cid] = depth + 1
	_dispatch_scheduled_command(cid, next_cmd)
	_dispatch_guard[cid] = depth


func _fail_and_advance(cid: String, reason_zh: String) -> Dictionary:
	var fail_res: Dictionary = action_scheduler.fail_active(cid, reason_zh)
	_dispatch_next_from_scheduler(cid, fail_res)
	return {"ok": false, "reason_zh": reason_zh, "scheduler": fail_res}


func _dispatch_scheduled_command(cid: String, cmd: Dictionary) -> Dictionary:
	if scene_loader == null:
		return _fail_and_advance(cid, "场景尚未就绪")
	var act: ValleyResidentActor = _find_actor(cid)
	if act == null:
		return _fail_and_advance(cid, "居民不在当前场景")

	_timed_commands.erase(cid)
	var verb: String = String(cmd.get("verb", "")).strip_edges().to_lower()
	var cmd_id: String = String(cmd.get("id", ""))
	var target_uid: String = String(cmd.get("target_uid", "")).strip_edges()
	var target_scene: String = String(cmd.get("target_scene", "")).strip_edges()
	var item_id: String = String(cmd.get("item_id", "")).strip_edges()
	var target_actor_id: String = String(cmd.get("target_actor_id", "")).strip_edges()
	var meta: Dictionary = cmd.get("meta", {}) as Dictionary if cmd.get("meta", null) is Dictionary else {}
	var instant_flag: bool = bool(meta.get("instant", false))
	var src_str: String = String(cmd.get("source", "player"))

	if _actor_states.has(cid):
		var st_c: Dictionary = _actor_states[cid] as Dictionary
		st_c["active_job"] = {}
		st_c["override_until_t"] = 0.0
		if verb != "sit":
			st_c["sit_hold_until_t"] = 0.0
		_actor_states[cid] = st_c

	# Cross-scene navigation first when command targets another scene.
	if not target_scene.is_empty() and target_scene != scene_loader.current_scene_path:
		_ensure_nav_ready()
		var nav_cross: Dictionary = navigation_service.request_navigate(
			act,
			_parse_target_pos(cmd.get("target_pos", null), act.current_anchor_pos),
			target_scene,
			{
				"owner": "scheduler",
				"instant": instant_flag,
				"target_uid": target_uid,
				"continuation": {"command": cmd.duplicate(true)},
			},
			nav_graph,
			scene_loader,
			navigation_service.get_scene_epoch()
		)
		if not bool(nav_cross.get("ok", false)):
			return _fail_and_advance(cid, "去不了那个房间")
		return nav_cross

	var rt_disp = main_ctrl.get("gameplay_runtime") if main_ctrl != null else null
	if verb == "fish" and rt_disp != null and rt_disp.has_method("find_accessible_tool"):
		var rod_chk: Dictionary = rt_disp.find_accessible_tool(cid, "fishing_rod")
		if not bool(rod_chk.get("ok", false)):
			return _fail_and_advance(cid, "需要鱼竿才能钓鱼")
	elif verb == "water" and rt_disp != null and rt_disp.has_method("find_accessible_tool"):
		var can_chk: Dictionary = rt_disp.find_accessible_tool(cid, "watering_can")
		if not bool(can_chk.get("ok", false)):
			return _fail_and_advance(cid, "需要洒水壶才能浇水")

	match verb:
		"stand":
			if act.is_seated_or_seating():
				var prev_seat: Node3D = act.occupied_seat_node
				var safe_p: Vector3 = scene_loader.resolve_safe_seat_stand_pos(prev_seat, act.current_anchor_pos, act.seat_facing_deg, act.last_stand_pos)
				act.last_stand_pos = safe_p
				act.stand_up_to(safe_p, instant_flag)
				if capability_bus != null and prev_seat != null:
					capability_bus.notify_seat_occupancy(scene_loader, prev_seat, false, act.char_id)
			act.clear_activity_posture()
			var comp_stand: Dictionary = action_scheduler.complete_active(cid, {"verb": "stand"})
			_dispatch_next_from_scheduler(cid, comp_stand)
			return {"ok": true, "verb": "stand"}

		"read":
			var read_res: Dictionary = start_reading_activity(
				act.char_id,
				item_id,
				src_str,
				instant_flag,
				String(meta.get("seat_uid", ""))
			)
			if not bool(read_res.get("ok", false)):
				return _fail_and_advance(cid, "找不到那本书")
			return read_res

		"walk":
			_ensure_nav_ready()
			var goal_pos: Vector3 = _parse_target_pos(cmd.get("target_pos", null), act.current_anchor_pos)
			if not target_uid.is_empty():
				var rec_w: Dictionary = scene_loader.find_record_by_uid(target_uid)
				if rec_w.is_empty():
					return _fail_and_advance(cid, "找不到要去的位置")
				if nav_graph != null and nav_graph.is_baked:
					var ap_w: Dictionary = nav_graph.compute_asset_approach_point(scene_loader, rec_w, act.current_anchor_pos, act)
					if bool(ap_w.get("ok", false)):
						goal_pos = ap_w["approach_pos"]
				else:
					goal_pos = (rec_w["node"] as Node3D).global_position
			return _start_scheduled_walk(act, cid, cmd, goal_pos, {}, instant_flag)

		"sit":
			_ensure_nav_ready()
			var seat_aff: Dictionary = _resolve_seat_affordance_for_cmd(act, target_uid, cmd.get("target_pos", null))
			if seat_aff.is_empty():
				return _fail_and_advance(cid, "没有空座位")
			var s_info: Dictionary = seat_aff.get("seat_info", {}) as Dictionary
			var rec_s: Dictionary = scene_loader.find_record_by_uid(String(seat_aff.get("inst_uid", "")))
			var extra_s: Dictionary = {"seat_info": s_info, "affordance": seat_aff}
			if not rec_s.is_empty() and is_instance_valid(rec_s.get("node", null)):
				var s_node: Node3D = rec_s["node"]
				extra_s["reserved_socket"] = String(s_info.get("socket_uid", ""))
				extra_s["target_iid"] = s_node.get_instance_id()
				extra_s["target_transform"] = s_node.global_transform
			return _start_scheduled_walk(act, cid, cmd, seat_aff["approach_pos"], extra_s, instant_flag)

		"fish", "forage", "water", "cook", "tea", "light":
			_ensure_nav_ready()
			var goal_v: Vector3 = act.current_anchor_pos
			var focus_v: Vector3 = Vector3.ZERO
			var needs_walk: bool = false
			var raw_wc: Variant = cmd.get("water_cell", meta.get("water_cell", null))
			if verb == "fish" and raw_wc != null and rt_disp != null and rt_disp.get("fishing") != null:
				var tg_f = main_ctrl.get("terrain_grid") if main_ctrl != null else null
				var wc_f: Vector2i = raw_wc if raw_wc is Vector2i else Vector2i.ZERO
				if raw_wc is Array and (raw_wc as Array).size() >= 2:
					wc_f = Vector2i(int((raw_wc as Array)[0]), int((raw_wc as Array)[1]))
				goal_v = _parse_target_pos(cmd.get("target_pos", null), act.current_anchor_pos)
				focus_v = goal_v
				if tg_f != null:
					var sh_f: Dictionary = rt_disp.fishing.find_shore_for_water(tg_f, wc_f)
					if not bool(sh_f.get("ok", false)):
						return _fail_and_advance(cid, "那处水岸走不到")
					goal_v = sh_f["shore_pos"]
					focus_v = sh_f["water_pos"]
				var w_pos_arr: Array = [focus_v.x, focus_v.y, focus_v.z]
				cmd["water_pos"] = w_pos_arr
				action_scheduler.set_active_meta(cid, "water_pos", w_pos_arr)
				needs_walk = act.current_anchor_pos.distance_to(goal_v) > 0.95
				var prev_cast: Dictionary = rt_disp.fishing.get_active_cast_for(cid)
				if not prev_cast.is_empty():
					rt_disp.fishing.cancel_cast(String(prev_cast.get("cast_id", "")), "replaced")
				var ws_f = _get_world_session()
				var creel_id_f: String = rt_disp.find_possessed_creel(act.char_id, src_str == "player") if rt_disp.has_method("find_possessed_creel") else ""
				var cast_res: Dictionary = rt_disp.fishing.start_cast({
					"actor_id": act.char_id,
					"water_cell": wc_f,
					"shore_pos": goal_v,
					"already_at_shore": false,
					"controller": "player" if src_str == "player" else "resident",
					"creel_item_id": creel_id_f,
					"scene_path": scene_loader.current_scene_path if scene_loader != null else "",
					"day_serial": int(ws_f.world_clock.day_serial) if (ws_f != null and ws_f.world_clock != null) else 1,
				}, tg_f, ws_f.item_ledger if ws_f != null else null)
				if not bool(cast_res.get("ok", false)):
					var c_reason: String = String(cast_res.get("reason", ""))
					var c_msg: String = "口袋已满" if "full" in c_reason else "暂时无法抛竿"
					return _fail_and_advance(cid, c_msg)
			elif not target_uid.is_empty():
				var rec_t: Dictionary = scene_loader.find_record_by_uid(target_uid)
				if rec_t.is_empty() or not is_instance_valid(rec_t.get("node", null)):
					var miss_msg: String = "找不到那盏灯" if verb == "light" else "找不到目标"
					return _fail_and_advance(cid, miss_msg)
				focus_v = (rec_t["node"] as Node3D).global_position
				if nav_graph != null and nav_graph.is_baked:
					var ap_t: Dictionary = nav_graph.compute_asset_approach_point(scene_loader, rec_t, act.current_anchor_pos, act)
					if not bool(ap_t.get("ok", false)):
						return _fail_and_advance(cid, "走不到那里")
					goal_v = ap_t["approach_pos"]
				else:
					goal_v = focus_v
				needs_walk = act.current_anchor_pos.distance_to(goal_v) > 1.15
			elif cmd.get("target_pos", null) != null:
				goal_v = _parse_target_pos(cmd["target_pos"], act.current_anchor_pos)
				focus_v = goal_v
				needs_walk = act.current_anchor_pos.distance_to(goal_v) > 1.15
			elif verb == "light":
				var lamp_aff: Dictionary = _find_first_affordance_by_role(act, "lighting_tender")
				if lamp_aff.is_empty():
					return _fail_and_advance(cid, "附近没有可操作的灯")
				cmd["target_uid"] = String(lamp_aff.get("inst_uid", ""))
				goal_v = lamp_aff["approach_pos"]
				focus_v = lamp_aff.get("focus_pos", goal_v)
				needs_walk = act.current_anchor_pos.distance_to(goal_v) > 1.15
			if needs_walk:
				return _start_scheduled_walk(act, cid, cmd, goal_v, {"focus_pos": focus_v}, instant_flag)
			_complete_or_hold_scheduled_verb(act, cid, cmd, focus_v)
			return {"ok": true, "verb": verb, "cmd_id": cmd_id}

		"visit_resident", "give":
			var other_act: ValleyResidentActor = _find_actor(target_actor_id)
			if other_act == null or other_act == act:
				return _fail_and_advance(cid, "对方不在这里")
			var dist_o: float = act.current_anchor_pos.distance_to(other_act.current_anchor_pos)
			if dist_o > 2.2:
				_ensure_nav_ready()
				var dir_xz: Vector3 = (act.current_anchor_pos - other_act.current_anchor_pos)
				dir_xz.y = 0.0
				var offset_v: Vector3 = dir_xz.normalized() * 1.15 if dir_xz.length_squared() > 0.01 else Vector3(1.15, 0.0, 0.0)
				var approach_o: Vector3 = other_act.current_anchor_pos + offset_v
				return _start_scheduled_walk(act, cid, cmd, approach_o, {"focus_pos": other_act.current_anchor_pos, "target_actor_id": other_act.char_id}, instant_flag)
			_complete_or_hold_scheduled_verb(act, cid, cmd, other_act.current_anchor_pos)
			return {"ok": true, "verb": verb, "cmd_id": cmd_id}

		"nap", "rest":
			var seat_nap: Dictionary = _resolve_seat_affordance_for_cmd(act, target_uid, null)
			if not act.is_seated_or_seating() and not seat_nap.is_empty():
				var s_inf_n: Dictionary = seat_nap.get("seat_info", {}) as Dictionary
				var extra_n: Dictionary = {"seat_info": s_inf_n, "affordance": seat_nap}
				var rec_n: Dictionary = scene_loader.find_record_by_uid(String(seat_nap.get("inst_uid", "")))
				if not rec_n.is_empty() and is_instance_valid(rec_n.get("node", null)):
					var n_node: Node3D = rec_n["node"]
					extra_n["reserved_socket"] = String(s_inf_n.get("socket_uid", ""))
					extra_n["target_iid"] = n_node.get_instance_id()
					extra_n["target_transform"] = n_node.global_transform
				return _start_scheduled_walk(act, cid, cmd, seat_nap["approach_pos"], extra_n, instant_flag)
			_complete_or_hold_scheduled_verb(act, cid, cmd, Vector3.ZERO)
			return {"ok": true, "verb": verb, "cmd_id": cmd_id}

		"shelter":
			if _is_rainy_outdoor() and not scene_loader.is_world_point_rain_sheltered(act.current_anchor_pos, -0.04):
				if act.held_item_id.is_empty():
					act.equip_handheld_prop(scene_loader.catalog, "umbrella")
					act.set_meta("auto_rain_umbrella", true)
				var affs_sh: Array[Dictionary] = discover_scene_affordances(act)
				for sh_a in affs_sh:
					if String(sh_a.get("role", "")) == "window_nature" and bool(sh_a.get("is_rain_shelter", false)):
						return _start_scheduled_walk(act, cid, cmd, sh_a["approach_pos"], {"focus_pos": sh_a.get("focus_pos", Vector3.ZERO)}, instant_flag)
			_complete_or_hold_scheduled_verb(act, cid, cmd, Vector3.ZERO)
			return {"ok": true, "verb": "shelter", "cmd_id": cmd_id}

		_:
			return _fail_and_advance(cid, "暂时做不到这件事")


func _resolve_seat_affordance_for_cmd(act: ValleyResidentActor, target_uid: String, raw_target_pos: Variant) -> Dictionary:
	var affs: Array[Dictionary] = discover_scene_affordances(act)
	var ref_pos: Vector3 = _parse_target_pos(raw_target_pos, act.current_anchor_pos)
	var best: Dictionary = {}
	var best_d: float = 1.0e9
	for cand in affs:
		if String(cand.get("role", "")) != "rest_seat":
			continue
		if not target_uid.is_empty() and String(cand.get("inst_uid", "")) != target_uid:
			continue
		var s_info: Dictionary = cand.get("seat_info", {}) as Dictionary
		var sock_uid: String = String(s_info.get("socket_uid", ""))
		if sock_uid.is_empty() or scene_loader._is_seat_uid_occupied(sock_uid, act):
			continue
		var d: float = ref_pos.distance_to(cand.get("approach_pos", ref_pos))
		if d < best_d:
			best_d = d
			best = cand
	return best


func _find_first_affordance_by_role(act: ValleyResidentActor, want_role: String) -> Dictionary:
	var affs: Array[Dictionary] = discover_scene_affordances(act)
	var best: Dictionary = {}
	var best_d: float = 1.0e9
	for cand in affs:
		if String(cand.get("role", "")) != want_role:
			continue
		var d: float = act.current_anchor_pos.distance_to(cand.get("approach_pos", act.current_anchor_pos))
		if d < best_d:
			best_d = d
			best = cand
	return best


func _start_scheduled_walk(
	act: ValleyResidentActor,
	cid: String,
	cmd: Dictionary,
	goal_pos: Vector3,
	extra: Dictionary,
	instant_flag: bool
) -> Dictionary:
	var origin: Vector3 = _actor_walk_origin(act)
	var wps: Array[Vector3] = []
	if nav_graph != null and nav_graph.is_baked:
		var snapped: Dictionary = _snap_walkable(goal_pos, 2.2)
		var walk_goal: Vector3 = snapped["pos"] if bool(snapped.get("found", false)) else goal_pos
		var route: Dictionary = nav_graph.find_path_world(scene_loader.get_world_3d(), origin, walk_goal, true)
		var rwps: Array = route.get("waypoints", [])
		if not bool(route.get("ok", false)) or bool(route.get("partial", false)) or rwps.is_empty():
			return _fail_and_advance(cid, "走不到那里")
		wps.assign(rwps)
	else:
		wps = [goal_pos]

	if act.is_seated_or_seating():
		var prev_s: Node3D = act.occupied_seat_node
		var safe_p: Vector3 = scene_loader.resolve_safe_seat_stand_pos(prev_s, act.current_anchor_pos, act.seat_facing_deg, act.last_stand_pos)
		act.last_stand_pos = safe_p
		act.stand_up_to(safe_p, true)
		if capability_bus != null and prev_s != null:
			capability_bus.notify_seat_occupancy(scene_loader, prev_s, false, act.char_id)
	elif act.state == ValleyResidentActor.State.HOPPING_TO_STAND:
		act.stand_up_to(act.last_stand_pos, true)

	var job_tag: String = "sched_%s_%s_%d" % [cid, String(cmd.get("id", "c")), Time.get_ticks_msec() % 100000]
	var st: Dictionary = _actor_states.get(cid, {})
	st["active_job"] = {
		"job_tag": job_tag,
		"scheduled_cmd": cmd.duplicate(true),
		"extra": extra.duplicate(false),
	}
	_actor_states[cid] = st

	var nav_meta: Dictionary = {
		"owner": "scheduler",
		"autonomy_job_tag": job_tag,
		"scheduled_cmd_id": String(cmd.get("id", "")),
		"scheduled_verb": String(cmd.get("verb", "")),
		"instant_nav": instant_flag,
	}
	if extra.has("reserved_socket"):
		nav_meta["reserved_socket"] = extra["reserved_socket"]
		nav_meta["target_iid"] = extra["target_iid"]
		nav_meta["target_transform"] = extra["target_transform"]

	act.follow_nav_waypoints(wps, 3.9, instant_flag, nav_meta)
	return {"ok": true, "walking": true, "cmd_id": String(cmd.get("id", "")), "waypoints": wps.size()}


func _on_scheduled_nav_arrived(
	act: ValleyResidentActor,
	cid: String,
	arrived: bool,
	nav_meta: Dictionary,
	active_job: Dictionary
) -> void:
	var cmd_id: String = String(nav_meta.get("scheduled_cmd_id", ""))
	var active_cmd: Dictionary = action_scheduler.get_active_command(cid)
	if active_cmd.is_empty() or String(active_cmd.get("id", "")) != cmd_id:
		return
	if act == null or not arrived:
		_fail_and_advance(cid, "中途停下了")
		return

	var extra: Dictionary = active_job.get("extra", {}) as Dictionary if active_job.get("extra", null) is Dictionary else {}
	var verb: String = String(active_cmd.get("verb", ""))
	if verb == "walk":
		var comp_w: Dictionary = action_scheduler.complete_active(cid, {"verb": "walk", "pos": act.current_anchor_pos})
		_dispatch_next_from_scheduler(cid, comp_w)
		return
	if verb == "sit" or (verb in ["nap", "rest"] and extra.has("seat_info")):
		var s_info: Dictionary = extra.get("seat_info", {}) as Dictionary
		var sock_uid: String = String(s_info.get("socket_uid", ""))
		if s_info.is_empty() or scene_loader._is_seat_uid_occupied(sock_uid, act):
			_fail_and_advance(cid, "座位已经被占了")
			return
		act.sit_at_socket(s_info, bool(nav_meta.get("instant_nav", false)))
		if capability_bus != null and act.occupied_seat_node != null:
			capability_bus.notify_seat_occupancy(scene_loader, act.occupied_seat_node, true, act.char_id)
		_complete_or_hold_scheduled_verb(act, cid, active_cmd, Vector3.ZERO)
		return

	_complete_or_hold_scheduled_verb(act, cid, active_cmd, extra.get("focus_pos", Vector3.ZERO))


func _complete_or_hold_scheduled_verb(
	act: ValleyResidentActor,
	cid: String,
	cmd: Dictionary,
	focus_pos: Vector3
) -> void:
	var verb: String = String(cmd.get("verb", "")).strip_edges().to_lower()
	var target_uid: String = String(cmd.get("target_uid", "")).strip_edges()
	var dur_s: float = float(cmd.get("duration_s", 0.0))

	if focus_pos != Vector3.ZERO and act.state == ValleyResidentActor.State.STANDING:
		act.face_towards_world_pos(focus_pos, 8.0)

	var rt_v = main_ctrl.get("gameplay_runtime") if main_ctrl != null else null
	var ws_v = _get_world_session()
	var sc_path_v: String = scene_loader.current_scene_path if scene_loader != null else ""
	var day_sv: int = int(ws_v.world_clock.day_serial) if (ws_v != null and ws_v.world_clock != null) else 1

	match verb:
		"fish":
			if not act.held_item_id.is_empty() and ws_v != null and ws_v.item_ledger != null:
				ws_v.item_ledger.stow_held_item(scene_loader, act.char_id, act.held_item_id)
			var cmd_meta: Dictionary = cmd.get("meta", {}) as Dictionary if cmd.get("meta", null) is Dictionary else {}
			var raw_wpos: Variant = cmd.get("water_pos", cmd_meta.get("water_pos", null))
			var fish_focus: Vector3 = _parse_target_pos(raw_wpos, focus_pos) if raw_wpos != null else focus_pos
			act.set_activity_posture("fishing", fish_focus, scene_loader.catalog)
			if rt_v != null and rt_v.get("fishing") != null:
				var cur_cast: Dictionary = rt_v.fishing.get_active_cast_for(cid)
				if cur_cast.is_empty() and main_ctrl != null and main_ctrl.get("terrain_grid") != null:
					var wc_auto: Variant = cmd.get("water_cell", cmd_meta.get("water_cell", null))
					if wc_auto != null:
						rt_v.fishing.start_cast({
							"actor_id": act.char_id,
							"controller": "resident",
							"water_cell": wc_auto,
							"shore_pos": act.current_anchor_pos,
							"already_at_shore": true,
						}, main_ctrl.get("terrain_grid"), ws_v.item_ledger if ws_v != null else null)
						cur_cast = rt_v.fishing.get_active_cast_for(cid)
				if not cur_cast.is_empty():
					if String(cur_cast.get("phase", "")) == "walking_to_shore":
						rt_v.fishing.arrive_at_shore(String(cur_cast.get("cast_id", "")))
					act.set_fishing_motion_phase("casting", fish_focus, {"catalog": scene_loader.catalog})
					if dur_s <= 0.0:
						return
		"forage":
			act.set_activity_posture("foraging", focus_pos, scene_loader.catalog)
			if rt_v != null and rt_v.get("foraging") != null and ws_v != null and ws_v.item_ledger != null:
				var f_cand: Array[Dictionary] = rt_v.foraging.list_fruits_in_scene(sc_path_v)
				var chosen_fuid := ""
				for fr in f_cand:
					var fst: String = String(fr.get("state", ""))
					if fst in ["on_tree", "world_ground"] and (target_uid.is_empty() or String(fr.get("tree_id", "")) == target_uid):
						chosen_fuid = String(fr.get("fruit_uid", ""))
						break
				if not chosen_fuid.is_empty():
					var h_res: Dictionary = ws_v.commit_gameplay_op(scene_loader, float(ws_v.solar_hour), func() -> Dictionary:
						return rt_v.foraging.harvest_fruit(chosen_fuid, act.char_id, false, ws_v.item_ledger, day_sv)
					)
					if bool(h_res.get("ok", false)):
						if rt_v.get("world_visuals") != null:
							rt_v.world_visuals.play_tree_shake_fx(target_uid)
							rt_v.world_visuals.sync_fruits()
						ws_v.record_journal_fact({
							"kind": "foraging",
							"icon": "leaf",
							"char_id": act.char_id,
							"participants": [act.char_id],
							"item_title": String((h_res.get("item", {}) as Dictionary).get("title", "晴风苹果")),
							"scene_path": sc_path_v,
							"source": "player" if String(cmd.get("source", "")) == "player" else "autonomous",
							"outcome": "completed",
							"summary": "采下了一颗%s" % String((h_res.get("item", {}) as Dictionary).get("title", "晴风苹果")),
						})
		"water":
			act.set_activity_posture("watering", focus_pos, scene_loader.catalog)
			if rt_v != null and rt_v.get("garden") != null and ws_v != null and not target_uid.is_empty():
				var g_plants: Array[Dictionary] = rt_v.garden.list_plants_in_plot(target_uid)
				if not g_plants.is_empty():
					ws_v.commit_gameplay_op(scene_loader, float(ws_v.solar_hour), func() -> Dictionary:
						var last_w := {"ok": false}
						for gp in g_plants:
							last_w = rt_v.garden.water_plant(String(gp.get("plant_id", "")), day_sv, act.char_id)
						return last_w
					)
					if rt_v.get("world_visuals") != null:
						rt_v.world_visuals.sync_garden_plants()
			if not target_uid.is_empty() and capability_bus != null:
				var rec_w: Dictionary = scene_loader.find_record_by_uid(target_uid)
				if not rec_w.is_empty():
					var act_w: String = _find_supported_action(rec_w.get("capabilities", {}), ["tend_garden", "toggle_work", "inspect_pulse"])
					if not act_w.is_empty():
						capability_bus.invoke_asset_action(scene_loader, target_uid, act_w)
		"cook":
			act.set_activity_posture("cooking", focus_pos, scene_loader.catalog)
			if not target_uid.is_empty() and capability_bus != null:
				var rec_c: Dictionary = scene_loader.find_record_by_uid(target_uid)
				if not rec_c.is_empty():
					var act_c: String = _find_supported_action(rec_c.get("capabilities", {}), ["activate_heat", "toggle_heat", "inspect_pulse"])
					if not act_c.is_empty():
						capability_bus.invoke_asset_action(scene_loader, target_uid, act_c)
		"tea":
			act.set_activity_posture("tea", focus_pos, scene_loader.catalog)
			resident_needs.apply_activity_effect(cid, "tea", 6.0)
			if not target_uid.is_empty() and capability_bus != null:
				var rec_t: Dictionary = scene_loader.find_record_by_uid(target_uid)
				if not rec_t.is_empty():
					var act_t: String = _find_supported_action(rec_t.get("capabilities", {}), ["brew_tea", "activate_heat", "inspect_pulse"])
					if not act_t.is_empty():
						capability_bus.invoke_asset_action(scene_loader, target_uid, act_t)
		"light":
			if not target_uid.is_empty() and capability_bus != null:
				var rec_l: Dictionary = scene_loader.find_record_by_uid(target_uid)
				if not rec_l.is_empty():
					var act_l: String = _find_supported_action(rec_l.get("capabilities", {}), ["toggle_power", "turn_on", "turn_off"])
					if not act_l.is_empty():
						capability_bus.invoke_asset_action(scene_loader, target_uid, act_l)
			act.show_pixel_bubble("sparkle", "", 3.4)
		"visit_resident":
			var target_act: ValleyResidentActor = _find_actor(String(cmd.get("target_actor_id", "")))
			if target_act != null and target_act != act:
				_execute_social_greeting_pair(act, target_act)
		"give":
			var recv_act: ValleyResidentActor = _find_actor(String(cmd.get("target_actor_id", "")))
			if recv_act != null:
				act.face_towards_world_pos(recv_act.current_anchor_pos, 5.0)
				recv_act.face_towards_world_pos(act.current_anchor_pos, 5.0)
				act.show_pixel_bubble("heart", "", 3.6)
				recv_act.show_pixel_bubble("sparkle", "", 3.6)
				var recv_name: String = _resolve_display_name(recv_act.char_id)
				_record_event("give_item", act.char_id, recv_act.char_id, "向%s递出一份心意" % recv_name)
		"nap", "rest":
			act.set_activity_posture("napping", Vector3.ZERO, scene_loader.catalog)
			resident_needs.apply_activity_effect(cid, "nap", 4.0)
		"shelter":
			resident_needs.apply_activity_effect(cid, "shelter", 4.0)
			act.show_pixel_bubble("sparkle", "", 3.2)
		"sit":
			if String(cmd.get("source", "")) == "player" and _actor_states.has(cid):
				var hold_dur: float = maxf(120.0, dur_s)
				var st_sit: Dictionary = _actor_states[cid] as Dictionary
				st_sit["sit_hold_until_t"] = _sim_clock + hold_dur
				st_sit["next_eval_t"] = maxf(float(st_sit.get("next_eval_t", 0.0)), _sim_clock + hold_dur)
				_actor_states[cid] = st_sit

	if dur_s > 0.0:
		_timed_commands[cid] = {
			"cmd_id": String(cmd.get("id", "")),
			"verb": verb,
			"remaining_s": dur_s,
			"actor_id": act.char_id,
			"target_uid": target_uid,
		}
		return

	var comp_res: Dictionary = action_scheduler.complete_active(cid, {"verb": verb, "target_uid": target_uid})
	_dispatch_next_from_scheduler(cid, comp_res)


func on_fishing_activity_event(ev: Dictionary) -> void:
	if scene_loader == null:
		return
	var rt_e = main_ctrl.get("gameplay_runtime") if main_ctrl != null else null
	var cast_id: String = String(ev.get("cast_id", ""))
	var c_d: Dictionary = rt_e.fishing.get_cast(cast_id) if (rt_e != null and rt_e.get("fishing") != null and not cast_id.is_empty()) else {}
	var actor_id: String = String(ev.get("actor_id", c_d.get("actor_id", ""))).strip_edges()
	if actor_id.is_empty():
		return
	var cid: String = actor_id.to_lower()
	var act: ValleyResidentActor = _find_actor(cid)
	var ev_kind: String = String(ev.get("event", ""))
	var w_pos: Vector3 = Vector3.ZERO
	if not c_d.is_empty() and rt_e != null and rt_e.get("world_visuals") != null and rt_e.world_visuals.has_method("_resolve_cast_water_pos"):
		w_pos = rt_e.world_visuals.call("_resolve_cast_water_pos", c_d)

	if act != null and is_instance_valid(act):
		if ev_kind != "fishing_ended" and act.equipped_prop_id != "fishing_rod" and act.held_item_id.is_empty() and scene_loader.catalog != null:
			act.equip_handheld_prop(scene_loader.catalog, "fishing_rod")
			act.set_meta("auto_activity_prop", true)
		match ev_kind:
			"phase_changed", "returned_to_waiting":
				var ph_n: String = String(ev.get("phase", "waiting"))
				act.set_fishing_motion_phase(ph_n, w_pos, {"catalog": scene_loader.catalog})
			"nibble":
				act.set_fishing_motion_phase("nibble_pulse", w_pos, {"catalog": scene_loader.catalog})
			"bite_started":
				act.set_fishing_motion_phase("biting", w_pos, {"catalog": scene_loader.catalog})
			"resident_hooked":
				act.set_fishing_motion_phase("reeling", w_pos, {"catalog": scene_loader.catalog})
			"landed", "caught":
				var catch_d: Dictionary = ev.get("catch", ev) as Dictionary if ev.get("catch", null) is Dictionary else ev
				var spec_d: Dictionary = catch_d.get("specimen", {}) as Dictionary if catch_d.get("specimen", null) is Dictionary else {}
				act.set_fishing_motion_phase("landed", w_pos, {"catalog": scene_loader.catalog, "specimen": spec_d, "show_bubble": true})
			"escaped":
				act.set_fishing_motion_phase("escaped", w_pos, {"catalog": scene_loader.catalog, "show_bubble": true})
			"fishing_ended":
				act.clear_activity_posture()

	if ev_kind == "fishing_ended":
		var active_cmd: Dictionary = action_scheduler.get_active_command(cid)
		if not active_cmd.is_empty() and String(active_cmd.get("verb", "")).to_lower() == "fish" and not _timed_commands.has(cid):
			var comp_f: Dictionary = action_scheduler.complete_active(cid, {"verb": "fish", "reason": String(ev.get("reason", ""))})
			_dispatch_next_from_scheduler(cid, comp_f)


func notify_newly_placed_furniture(changed_uids: Array) -> Dictionary:
	if scene_loader == null or changed_uids.is_empty() or scene_loader.current_scene_path.begins_with("guest://"):
		return {"ok": false, "curious_actors": 0}
	_affordance_epoch += 1
	_affordance_cache_key = ""
	_affordance_static_cache.clear()
	_ensure_nav_ready()
	_rebind_actors()

	var ws = _get_world_session()
	var assigned: int = 0
	var used_uids: Dictionary = {}
	for act in scene_loader.resident_actors:
		if not is_instance_valid(act) or assigned >= 2:
			continue
		var cid: String = act.char_id.to_lower()
		if action_scheduler.get_active_priority(cid) > ActionSchedulerScript.PRIO_AUTONOMY:
			continue
		if ws != null and ws.activities.has(cid):
			continue
		var picked_uid: String = ""
		var picked_rec: Dictionary = {}
		var best_d: float = 1.0e9
		for raw_uid in changed_uids:
			var uid_s: String = String(raw_uid).strip_edges()
			if uid_s.is_empty() or used_uids.has(uid_s):
				continue
			var rec_f: Dictionary = scene_loader.find_record_by_uid(uid_s)
			if rec_f.is_empty() or not is_instance_valid(rec_f.get("node", null)):
				continue
			var fn: Node3D = rec_f["node"] as Node3D
			var d: float = act.current_anchor_pos.distance_to(fn.global_position)
			if d < best_d:
				best_d = d
				picked_uid = uid_s
				picked_rec = rec_f
		if picked_uid.is_empty():
			continue
		used_uids[picked_uid] = true
		var bid: String = String((picked_rec.get("data", {}) as Dictionary).get("id", "")).to_lower()
		var meta: Dictionary = scene_loader.catalog.get_block(bid) if scene_loader.catalog != null else {}
		var tags: Array = meta.get("tags", []) as Array if meta.get("tags", null) is Array else []
		var lbl: String = _clean_consumer_label(String(meta.get("label", "")), "新家具")
		if act.state == ValleyResidentActor.State.STANDING:
			act.trigger_greet_hop()
		act.show_pixel_bubble("happy", "", 2.6)
		var want_verb: String = "walk"
		if "seat" in bid or "chair" in bid or "bench" in bid or "sofa" in bid or "bed" in bid or tags.has("seating"):
			want_verb = "sit"
		elif "lamp" in bid or "lantern" in bid or "sconce" in bid or tags.has("lighting"):
			want_verb = "light"
		elif "tea" in bid or "coffee" in bid:
			want_verb = "tea"
		execute_player_command(act.char_id, {
			"verb": want_verb,
			"target_uid": picked_uid,
			"label_zh": "看看" + lbl,
		}, "replace", "autonomous")
		_record_event("new_furniture_curiosity", act.char_id, picked_uid, "好奇走近新添置的%s" % lbl)
		assigned += 1
	return {"ok": assigned > 0, "curious_actors": assigned}
