extends RefCounted
## Mai Valley · 居民轻量身体状态与环境体感模型（面向 preload 使用，不依赖全局 class_name 缓存）
## 严格遵循基础玩法总纲第四节：
##   1. 保留轻量饱腹、精力、困意及冷暖、干湿、空间舒适度；绝不计算心情值、好感分或任何生存惩罚。
##   2. 仅在偏离舒适区间时提供 0..2 个轻量图标提示（level 1 轻度 / level 2 明显）。
##   3. 向 Agent 仅提供纯自然语言身体感受与客观环境线索，零内部数值、零百分比、零推荐动作。
##   4. 仅极度困倦或持续户外淋雨触发温和自理提议（就地打盹 / 就近避雨）。

const DEFAULT_STATE: Dictionary = {
	"fullness": 0.78,
	"energy": 0.82,
	"sleepiness": 0.15,
	"warmth": 0.52,
	"wetness": 0.0,
	"comfort": 0.85,
	"outdoor_rain_sec": 0.0,
	"shelter_cooldown_sec": 0.0,
	"nap_cooldown_sec": 0.0,
	"recent_meal": false,
	"recent_tea": false,
}

const SELF_CARE_SHELTER_COOLDOWN_SEC: float = 45.0
const SELF_CARE_NAP_COOLDOWN_SEC: float = 60.0

# Thresholds for mild (1) and strong (2) comfort icons
const SLEEPY_MILD: float = 0.65
const SLEEPY_STRONG: float = 0.85
const SLEEPY_SELF_CARE: float = 0.88

const HUNGRY_MILD: float = 0.36
const HUNGRY_STRONG: float = 0.20

const TIRED_MILD: float = 0.36
const TIRED_STRONG: float = 0.20
const ENERGY_SELF_CARE: float = 0.12

const COLD_MILD: float = 0.34
const COLD_STRONG: float = 0.22

const HOT_MILD: float = 0.72
const HOT_STRONG: float = 0.82

const WET_MILD: float = 0.35
const WET_STRONG: float = 0.68
const WET_SELF_CARE: float = 0.72
const RAIN_SELF_CARE_SEC: float = 18.0

const CRAMPED_MILD: float = 0.40
const CRAMPED_STRONG: float = 0.25

var _states: Dictionary = {} # char_id_lower -> Dictionary


func clear_all() -> void:
	_states.clear()


func ensure_resident(cid: String) -> Dictionary:
	var key: String = cid.strip_edges().to_lower()
	if not _states.has(key):
		_states[key] = DEFAULT_STATE.duplicate(true)
	return _states[key] as Dictionary


func get_state(cid: String) -> Dictionary:
	var key: String = cid.strip_edges().to_lower()
	return ensure_resident(key).duplicate(true)


func set_need(cid: String, field: String, value: float) -> void:
	var st: Dictionary = ensure_resident(cid)
	if field in ["outdoor_rain_sec", "shelter_cooldown_sec", "nap_cooldown_sec"]:
		st[field] = maxf(0.0, value)
	elif field in ["fullness", "energy", "sleepiness", "warmth", "wetness", "comfort"]:
		st[field] = clampf(value, 0.0, 1.0)


func mark_self_care_triggered(cid: String, kind: String, cooldown_sec: float = -1.0) -> void:
	var st: Dictionary = ensure_resident(cid)
	var clean_k: String = kind.strip_edges().to_lower()
	if clean_k in ["self_care_shelter", "shelter"]:
		st["shelter_cooldown_sec"] = cooldown_sec if cooldown_sec >= 0.0 else SELF_CARE_SHELTER_COOLDOWN_SEC
		st["outdoor_rain_sec"] = 0.0
	elif clean_k in ["self_care_nap", "nap"]:
		st["nap_cooldown_sec"] = cooldown_sec if cooldown_sec >= 0.0 else SELF_CARE_NAP_COOLDOWN_SEC


static func _infer_scene_indoor(scene_path: String) -> bool:
	var low: String = scene_path.strip_edges().to_lower()
	if low.begins_with("interior://"):
		return true
	if "indoor" in low or "cottage" in low or "room" in low or "house" in low or "cafe" in low or "shop" in low:
		return not ("outdoor" in low)
	return false


func tick_offscene_residents(
	residents_map: Dictionary,
	active_scene_path: String,
	dt_sec: float,
	global_env: Dictionary = {},
	active_activities: Dictionary = {}
) -> Dictionary:
	## 推进不在当前渲染场景的居民轻量需求与活动体感，保持离场生活连贯。
	var results: Dictionary = {}
	if dt_sec <= 0.0 or residents_map.is_empty():
		return results
	for raw_cid in residents_map.keys():
		var info_v: Variant = residents_map[raw_cid]
		if not (info_v is Dictionary):
			continue
		var info: Dictionary = info_v as Dictionary
		var sc_path: String = String(info.get("scene_path", ""))
		if sc_path.is_empty() or sc_path == active_scene_path or sc_path.begins_with("guest://"):
			continue
		var cid: String = String(raw_cid).strip_edges().to_lower()
		if cid.is_empty():
			continue
		var is_ind: bool = bool(info.get("is_indoor", _infer_scene_indoor(sc_path)))
		var env: Dictionary = {
			"is_indoor": is_ind,
			"is_raining": bool(global_env.get("is_raining", false)),
			"is_sheltered": is_ind or bool(info.get("is_sheltered", false)),
			"has_umbrella": bool(info.get("has_umbrella", false)),
			"near_hearth": bool(info.get("near_hearth", false)),
			"near_lamp": bool(info.get("near_lamp", false)),
			"season": String(global_env.get("season", "spring")),
			"solar_hour": float(global_env.get("solar_hour", 10.5)),
			"crowded_nearby": 0,
		}
		var tick_r: Dictionary = tick_needs(cid, dt_sec, env)
		if active_activities.has(cid) and active_activities[cid] is Dictionary:
			var act_d: Dictionary = active_activities[cid] as Dictionary
			apply_activity_effect(cid, String(act_d.get("kind", "")), dt_sec)
		results[cid] = tick_r
	return results


func _ambient_warmth_target(env_info: Dictionary) -> float:
	if env_info.has("ambient_temp"):
		return clampf(float(env_info["ambient_temp"]), 0.0, 1.0)
	var is_indoor: bool = bool(env_info.get("is_indoor", true))
	var near_hearth: bool = bool(env_info.get("near_hearth", false))
	var near_lamp: bool = bool(env_info.get("near_lamp", false))
	var is_raining: bool = bool(env_info.get("is_raining", false))
	var season: String = String(env_info.get("season", "spring")).strip_edges().to_lower()
	var hour: float = float(env_info.get("solar_hour", 10.5))

	var target: float = 0.54
	if is_indoor:
		match season:
			"winter":
				target = 0.44
			"summer":
				target = 0.60
			_:
				target = 0.54
	else:
		match season:
			"winter":
				target = 0.24
			"autumn":
				target = 0.42
			"summer":
				target = 0.68
			_:
				target = 0.52
		if is_raining:
			target -= 0.10
		if hour >= 20.5 or hour < 6.0:
			target -= 0.08
		elif season == "summer" and hour >= 12.0 and hour <= 15.5 and not is_raining:
			target += 0.12

	if near_hearth:
		target += 0.22
	elif near_lamp:
		target += 0.07
	return clampf(target, 0.08, 0.94)


func tick_needs(cid: String, dt_sec: float, env_info: Dictionary = {}) -> Dictionary:
	var st: Dictionary = ensure_resident(cid)
	if dt_sec <= 0.0:
		return {"state": st.duplicate(true), "self_care_proposal": evaluate_self_care(cid, env_info)}

	var is_indoor: bool = bool(env_info.get("is_indoor", true))
	var is_raining: bool = bool(env_info.get("is_raining", false))
	var is_sheltered: bool = bool(env_info.get("is_sheltered", false))
	var has_umbrella: bool = bool(env_info.get("has_umbrella", false))
	var near_hearth: bool = bool(env_info.get("near_hearth", false))
	var hour: float = float(env_info.get("solar_hour", 10.5))
	var crowded_nearby: int = int(env_info.get("crowded_nearby", 0))

	# Gentle floors: zero survival death or penalty.
	var fullness: float = maxf(0.08, float(st["fullness"]) - 0.00018 * dt_sec)
	var energy: float = maxf(0.08, float(st["energy"]) - 0.00014 * dt_sec)
	var sleep_rate: float = 0.00055 if (hour >= 22.0 or hour < 5.0) else 0.00012
	var sleepiness: float = minf(0.98, float(st["sleepiness"]) + sleep_rate * dt_sec)

	var wetness: float = float(st["wetness"])
	var rain_sec: float = float(st.get("outdoor_rain_sec", 0.0))
	var exposed_to_rain: bool = (not is_indoor) and is_raining and (not is_sheltered) and (not has_umbrella)
	if exposed_to_rain:
		wetness = minf(1.0, wetness + 0.018 * dt_sec)
		rain_sec += dt_sec
	else:
		var dry_rate: float = 0.036 if near_hearth else (0.018 if is_indoor else 0.012)
		wetness = maxf(0.0, wetness - dry_rate * dt_sec)
		rain_sec = maxf(0.0, rain_sec - dt_sec * 0.5)

	var target_w: float = _ambient_warmth_target(env_info)
	if wetness > 0.25:
		target_w = maxf(0.10, target_w - wetness * 0.16)
	var warmth: float = move_toward(float(st["warmth"]), target_w, 0.016 * dt_sec)

	# Spatial + sensory comfort.
	var base_comfort: float = 0.90
	if crowded_nearby >= 3:
		base_comfort -= 0.52
	elif crowded_nearby == 2:
		base_comfort -= 0.22
	base_comfort -= wetness * 0.30
	base_comfort -= absf(warmth - 0.52) * 0.55
	base_comfort = clampf(base_comfort, 0.10, 1.0)
	var comfort: float = move_toward(float(st["comfort"]), base_comfort, 0.04 * dt_sec)

	st["fullness"] = fullness
	st["energy"] = energy
	st["sleepiness"] = sleepiness
	st["warmth"] = warmth
	st["wetness"] = wetness
	st["comfort"] = comfort
	st["outdoor_rain_sec"] = rain_sec
	st["shelter_cooldown_sec"] = maxf(0.0, float(st.get("shelter_cooldown_sec", 0.0)) - dt_sec)
	st["nap_cooldown_sec"] = maxf(0.0, float(st.get("nap_cooldown_sec", 0.0)) - dt_sec)
	if fullness < 0.72:
		st["recent_meal"] = false
	if fullness < 0.76 and warmth < 0.58:
		st["recent_tea"] = false

	return {
		"state": st.duplicate(true),
		"self_care_proposal": evaluate_self_care(cid, env_info),
	}


func apply_activity_effect(cid: String, verb: String, dt_sec: float) -> void:
	if dt_sec <= 0.0:
		return
	var st: Dictionary = ensure_resident(cid)
	var v: String = verb.strip_edges().to_lower()
	match v:
		"eat", "meal", "snack", "cook", "cooking":
			st["fullness"] = clampf(float(st["fullness"]) + 0.08 * dt_sec, 0.0, 1.0)
			st["warmth"] = clampf(move_toward(float(st["warmth"]), 0.58, 0.025 * dt_sec), 0.0, 1.0)
			st["recent_meal"] = true
		"tea", "drink", "culinary_tea":
			st["fullness"] = clampf(float(st["fullness"]) + 0.025 * dt_sec, 0.0, 1.0)
			st["warmth"] = clampf(move_toward(float(st["warmth"]), 0.60, 0.04 * dt_sec), 0.0, 1.0)
			st["energy"] = clampf(float(st["energy"]) + 0.015 * dt_sec, 0.0, 1.0)
			st["sleepiness"] = clampf(float(st["sleepiness"]) - 0.015 * dt_sec, 0.0, 1.0)
			st["recent_tea"] = true
		"sleep", "nap", "self_care_nap":
			st["sleepiness"] = clampf(float(st["sleepiness"]) - 0.07 * dt_sec, 0.0, 1.0)
			st["energy"] = clampf(float(st["energy"]) + 0.055 * dt_sec, 0.0, 1.0)
			st["comfort"] = clampf(float(st["comfort"]) + 0.03 * dt_sec, 0.0, 1.0)
		"rest", "rest_seat", "sit":
			st["energy"] = clampf(float(st["energy"]) + 0.02 * dt_sec, 0.0, 1.0)
			st["sleepiness"] = clampf(float(st["sleepiness"]) - 0.012 * dt_sec, 0.0, 1.0)
			st["comfort"] = clampf(float(st["comfort"]) + 0.02 * dt_sec, 0.0, 1.0)
		"shelter", "self_care_shelter", "warm_up", "hearth":
			st["wetness"] = clampf(float(st["wetness"]) - 0.05 * dt_sec, 0.0, 1.0)
			st["warmth"] = clampf(move_toward(float(st["warmth"]), 0.56, 0.04 * dt_sec), 0.0, 1.0)
			st["outdoor_rain_sec"] = maxf(0.0, float(st.get("outdoor_rain_sec", 0.0)) - dt_sec)
		"read", "reading", "draw", "paint", "music", "listen", "play", "musical_stage":
			st["comfort"] = clampf(float(st["comfort"]) + 0.02 * dt_sec, 0.0, 1.0)
		"walk", "stroll", "fish", "forage", "water":
			st["energy"] = clampf(float(st["energy"]) - 0.004 * dt_sec, 0.08, 1.0)


func satisfy_meal(cid: String, fullness_delta: float = 0.36, warmth_delta: float = 0.24, is_drink: bool = false) -> Dictionary:
	var st: Dictionary = ensure_resident(cid)
	st["fullness"] = clampf(float(st["fullness"]) + maxf(0.05, fullness_delta), 0.0, 1.0)
	if warmth_delta > 0.0:
		st["warmth"] = clampf(maxf(float(st["warmth"]), move_toward(float(st["warmth"]), 0.64, warmth_delta)), 0.0, 1.0)
	st["energy"] = clampf(float(st["energy"]) + (0.14 if is_drink else 0.18), 0.0, 1.0)
	st["sleepiness"] = clampf(float(st["sleepiness"]) - (0.08 if is_drink else 0.05), 0.0, 1.0)
	st["comfort"] = clampf(float(st["comfort"]) + 0.10, 0.0, 1.0)
	if is_drink:
		st["recent_tea"] = true
	else:
		st["recent_meal"] = true
	return st.duplicate(true)


func evaluate_self_care(cid: String, env_info: Dictionary = {}) -> Dictionary:
	var st: Dictionary = ensure_resident(cid)
	var is_indoor: bool = bool(env_info.get("is_indoor", true))
	var is_raining: bool = bool(env_info.get("is_raining", false))
	var is_sheltered: bool = bool(env_info.get("is_sheltered", false))
	var has_umbrella: bool = bool(env_info.get("has_umbrella", false))

	if float(st.get("nap_cooldown_sec", 0.0)) <= 0.0 and (float(st["sleepiness"]) >= SLEEPY_SELF_CARE or float(st["energy"]) <= ENERGY_SELF_CARE):
		return {
			"kind": "self_care_nap",
			"verb": "nap",
			"priority": 30,
			"reason_zh": "实在太困了，先打个盹",
		}

	var exposed_rain: bool = (not is_indoor) and is_raining and (not is_sheltered) and (not has_umbrella)
	if float(st.get("shelter_cooldown_sec", 0.0)) <= 0.0 and exposed_rain and (float(st["wetness"]) >= WET_SELF_CARE or float(st.get("outdoor_rain_sec", 0.0)) >= RAIN_SELF_CARE_SEC):
		return {
			"kind": "self_care_shelter",
			"verb": "shelter",
			"priority": 30,
			"reason_zh": "淋了不少雨，先找地方避避雨",
		}

	return {}


func get_comfort_icons(cid: String) -> Array[Dictionary]:
	## 仅在偏离舒适状态时返回 0..2 个图标（level 1 轻度 / level 2 明显），舒适时返回空数组。
	var st: Dictionary = ensure_resident(cid)
	var cands: Array[Dictionary] = []

	var sleepiness: float = float(st["sleepiness"])
	if sleepiness >= SLEEPY_STRONG:
		cands.append({"kind": "sleepy", "level": 2, "tip": "很困", "_sev": sleepiness + 1.0})
	elif sleepiness >= SLEEPY_MILD:
		cands.append({"kind": "sleepy", "level": 1, "tip": "有点困", "_sev": sleepiness})

	var wetness: float = float(st["wetness"])
	if wetness >= WET_STRONG:
		cands.append({"kind": "wet", "level": 2, "tip": "淋湿了", "_sev": wetness + 1.0})
	elif wetness >= WET_MILD:
		cands.append({"kind": "wet", "level": 1, "tip": "有点潮", "_sev": wetness})

	var warmth: float = float(st["warmth"])
	if warmth <= COLD_STRONG:
		cands.append({"kind": "cold", "level": 2, "tip": "好冷", "_sev": (1.0 - warmth) + 1.0})
	elif warmth <= COLD_MILD:
		cands.append({"kind": "cold", "level": 1, "tip": "有点冷", "_sev": 1.0 - warmth})
	elif warmth >= HOT_STRONG:
		cands.append({"kind": "hot", "level": 2, "tip": "好热", "_sev": warmth + 1.0})
	elif warmth >= HOT_MILD:
		cands.append({"kind": "hot", "level": 1, "tip": "有点热", "_sev": warmth})

	var fullness: float = float(st["fullness"])
	if fullness <= HUNGRY_STRONG:
		cands.append({"kind": "hungry", "level": 2, "tip": "很饿", "_sev": (1.0 - fullness) + 1.0})
	elif fullness <= HUNGRY_MILD:
		cands.append({"kind": "hungry", "level": 1, "tip": "有点饿", "_sev": 1.0 - fullness})

	var energy: float = float(st["energy"])
	if energy <= TIRED_STRONG:
		cands.append({"kind": "tired", "level": 2, "tip": "很累", "_sev": (1.0 - energy) + 1.0})
	elif energy <= TIRED_MILD:
		cands.append({"kind": "tired", "level": 1, "tip": "有点累", "_sev": 1.0 - energy})

	var comfort: float = float(st["comfort"])
	if comfort <= CRAMPED_STRONG:
		cands.append({"kind": "cramped", "level": 2, "tip": "太挤了", "_sev": (1.0 - comfort) + 1.0})
	elif comfort <= CRAMPED_MILD:
		cands.append({"kind": "cramped", "level": 1, "tip": "有点局促", "_sev": 1.0 - comfort})

	cands.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var la: int = int(a["level"])
		var lb: int = int(b["level"])
		if la != lb:
			return la > lb
		return float(a["_sev"]) > float(b["_sev"])
	)

	var out: Array[Dictionary] = []
	for i in range(mini(2, cands.size())):
		var item: Dictionary = cands[i]
		out.append({
			"kind": String(item["kind"]),
			"level": int(item["level"]),
			"tip": String(item["tip"]),
		})
	return out


func get_feelings_for_agent(cid: String, env_info: Dictionary = {}) -> Dictionary:
	## 纯自然语言身体感受与客观环境描述，严格不含任何数值、百分比或推荐动作。
	var st: Dictionary = ensure_resident(cid)
	var body_notes: Array[String] = []
	var env_notes: Array[String] = []

	var fullness: float = float(st["fullness"])
	var energy: float = float(st["energy"])
	var sleepiness: float = float(st["sleepiness"])
	var warmth: float = float(st["warmth"])
	var wetness: float = float(st["wetness"])
	var comfort: float = float(st["comfort"])

	if bool(st.get("recent_meal", false)) and fullness >= 0.72:
		body_notes.append("刚吃过点心，胃里很踏实")
	elif bool(st.get("recent_tea", false)) and warmth >= 0.54:
		body_notes.append("刚喝过热茶，身子暖融融的")
	elif fullness <= HUNGRY_STRONG:
		body_notes.append("肚子咕咕叫，空落落的")
	elif fullness <= HUNGRY_MILD:
		body_notes.append("肚子微微有点饿")

	if sleepiness >= SLEEPY_STRONG:
		body_notes.append("眼皮沉甸甸的，困意一阵阵涌上来")
	elif sleepiness >= SLEEPY_MILD:
		body_notes.append("隐约有些犯困")
	elif energy <= TIRED_STRONG:
		body_notes.append("浑身乏力，觉得挺累")
	elif energy <= TIRED_MILD:
		body_notes.append("精力比刚才弱了些")

	if wetness >= WET_STRONG:
		body_notes.append("衣服被雨水打湿了不少，凉丝丝贴在身上")
	elif wetness >= WET_MILD:
		body_notes.append("肩头和衣角沾了些湿气")

	if warmth <= COLD_STRONG:
		body_notes.append("手脚发凉，觉得有些冷")
	elif warmth <= COLD_MILD:
		body_notes.append("空气带点凉意")
	elif warmth >= HOT_STRONG:
		body_notes.append("身上燥热，额头微微出汗")
	elif warmth >= HOT_MILD:
		body_notes.append("觉得稍微有点闷热")

	if comfort <= CRAMPED_STRONG:
		body_notes.append("周围挤得转不开身，觉得局促")
	elif comfort <= CRAMPED_MILD:
		body_notes.append("身旁空间略微有些紧凑")

	if body_notes.is_empty():
		body_notes.append("身体舒展轻快，感觉很自在")

	var is_indoor: bool = bool(env_info.get("is_indoor", env_info.get("indoor", true)))
	var weather_s: String = String(env_info.get("weather", "")).strip_edges().to_lower()
	var is_raining: bool = bool(env_info.get("is_raining", "rain" in weather_s or "storm" in weather_s))
	var is_snowing: bool = bool(env_info.get("is_snowing", "snow" in weather_s))
	var near_hearth: bool = bool(env_info.get("near_hearth", false))
	var near_lamp: bool = bool(env_info.get("near_lamp", false))
	var season: String = String(env_info.get("season", "")).strip_edges().to_lower()

	if near_hearth:
		env_notes.append("炉火旁烘着柔和的暖意")
	elif near_lamp:
		env_notes.append("灯下光线温和")
	if is_snowing:
		env_notes.append("窗外飘着细雪，屋里安静暖和" if is_indoor else "细雪轻轻落下，冬日空气清冽")
	elif is_raining:
		env_notes.append("窗外雨声淅沥" if is_indoor else "细雨正落下来")
	elif not is_indoor:
		match season:
			"winter":
				env_notes.append("冬日室外风声清冽")
			"summer":
				env_notes.append("夏日户外阳光明亮")
			"autumn":
				env_notes.append("秋风清爽")
			_:
				env_notes.append("微风拂面，气息清新")
	else:
		env_notes.append("屋里安静温和")

	var combined: Array[String] = []
	for i in range(mini(2, body_notes.size())):
		combined.append(body_notes[i])
	if not env_notes.is_empty():
		combined.append(env_notes[0])
	var summary_text: String = "，".join(combined) + "。"

	return {
		"summary": summary_text,
		"body": body_notes,
		"environment": env_notes,
	}


func export_state() -> Dictionary:
	return _states.duplicate(true)


func import_state(raw: Dictionary) -> void:
	_states.clear()
	for k in raw.keys():
		if not (raw[k] is Dictionary):
			continue
		var key: String = String(k).strip_edges().to_lower()
		var src: Dictionary = raw[k] as Dictionary
		var merged: Dictionary = DEFAULT_STATE.duplicate(true)
		for f in ["fullness", "energy", "sleepiness", "warmth", "wetness", "comfort"]:
			if src.has(f):
				merged[f] = clampf(float(src[f]), 0.0, 1.0)
		if src.has("outdoor_rain_sec"):
			merged["outdoor_rain_sec"] = maxf(0.0, float(src["outdoor_rain_sec"]))
		if src.has("shelter_cooldown_sec"):
			merged["shelter_cooldown_sec"] = maxf(0.0, float(src["shelter_cooldown_sec"]))
		if src.has("nap_cooldown_sec"):
			merged["nap_cooldown_sec"] = maxf(0.0, float(src["nap_cooldown_sec"]))
		if src.has("recent_meal"):
			merged["recent_meal"] = bool(src["recent_meal"])
		if src.has("recent_tea"):
			merged["recent_tea"] = bool(src["recent_tea"])
		_states[key] = merged
