extends RefCounted
class_name ValleyIslandMilestones
## Mai Valley Stage 5C · Lightweight Non-Coercive "岛上小事" Milestones
## Registered as gameplay module "milestones". Rewards player Windbell Coins atomically.

const MILESTONE_DEFS: Array[Dictionary] = [
	{"id": "pitch_tent", "title_zh": "搭起第一顶帐篷", "reward": 100},
	{"id": "first_forage", "title_zh": "初尝岛果", "reward": 60},
	{"id": "buy_first_tool", "title_zh": "备齐露营工具", "reward": 80},
	{"id": "first_catch", "title_zh": "第一尾溪鱼", "reward": 120},
	{"id": "stock_first_fish", "title_zh": "池塘添新邻", "reward": 100},
	{"id": "first_plant", "title_zh": "种下第一株芽", "reward": 100},
	{"id": "first_cook", "title_zh": "营火第一道小食", "reward": 120},
	{"id": "first_decor", "title_zh": "布置小角落", "reward": 120},
	{"id": "shared_meal", "title_zh": "围坐共餐", "reward": 120},
	{"id": "build_cottage", "title_zh": "晴窗小屋落成", "reward": 200},
]

const VALID_STATES: PackedStringArray = ["pending", "completed", "claimed"]

var states: Dictionary = {} # milestone_id -> "pending" | "completed" | "claimed"


func _init() -> void:
	reset()


func reset() -> void:
	states.clear()
	for md in MILESTONE_DEFS:
		states[String(md["id"])] = "pending"


func get_state(milestone_id: String) -> String:
	var key: String = milestone_id.strip_edges()
	return String(states.get(key, "pending"))


func mark_completed(milestone_id: String) -> bool:
	var key: String = milestone_id.strip_edges()
	if not states.has(key):
		return false
	if String(states[key]) != "pending":
		return false
	states[key] = "completed"
	return true


func get_claimable_count() -> int:
	var cnt: int = 0
	for md in MILESTONE_DEFS:
		if String(states.get(String(md["id"]), "pending")) == "completed":
			cnt += 1
	return cnt


func list_milestones() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for md in MILESTONE_DEFS:
		var mid: String = String(md["id"])
		out.append({
			"id": mid,
			"title_zh": String(md["title_zh"]),
			"reward": int(md["reward"]),
			"status": String(states.get(mid, "pending")),
		})
	return out


func claim(milestone_id: String, economy) -> Dictionary:
	var key: String = milestone_id.strip_edges()
	var def: Dictionary = {}
	for md in MILESTONE_DEFS:
		if String(md["id"]) == key:
			def = md
			break
	if def.is_empty():
		return {"ok": false, "reason": "unknown_milestone"}
	var cur: String = String(states.get(key, "pending"))
	if cur == "claimed":
		return {"ok": false, "reason": "already_claimed"}
	if cur != "completed":
		return {"ok": false, "reason": "not_completed"}
	if economy == null:
		return {"ok": false, "reason": "economy_missing"}
	var reward: int = int(def["reward"])
	var cred: Dictionary = economy.credit("player", reward, "milestone_" + key)
	if not bool(cred.get("ok", false)):
		return cred
	states[key] = "claimed"
	return {
		"ok": true,
		"id": key,
		"reward": reward,
		"balance": int(cred.get("balance", 0)),
	}


func export_state() -> Dictionary:
	return {
		"schema": "mai_valley_milestones_v1",
		"states": states.duplicate(true),
	}


func import_state(raw: Dictionary) -> void:
	reset()
	if raw.is_empty():
		return
	var st_v: Variant = raw.get("states", null)
	if st_v is Dictionary:
		var raw_s: Dictionary = st_v
		for md in MILESTONE_DEFS:
			var mid: String = String(md["id"])
			if raw_s.has(mid):
				var sv: String = String(raw_s[mid]).strip_edges().to_lower()
				if sv in VALID_STATES:
					states[mid] = sv
