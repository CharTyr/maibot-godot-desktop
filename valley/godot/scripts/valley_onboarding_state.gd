extends RefCounted
class_name ValleyOnboardingState
## Mai Valley Stage 5B · Persistent Onboarding & Camp Settlement State
## Registered as gameplay module "onboarding".
## Legacy/settled worlds default safely to phase="settled", settlement_stage="cottage".

const VALID_PHASES: PackedStringArray = ["ticket", "pitch_tent", "gather_fruit", "name_island", "settled"]
const VALID_STAGES: PackedStringArray = ["wild", "tent", "cottage"]

var phase: String = "settled"
var player_name: String = "谷主"
var player_birthday: Dictionary = {"month": 6, "day": 1}
var island_layout_id: String = "meadow_pond"
var arrival_unix: int = 0
var settlement_stage: String = "cottage"
var tent_pos: Array = []
var campfire_pos: Array = []
var cottage_built_unix: int = 0
var gather_target: int = 2
var gathered_count: int = 0


func reset_settled() -> void:
	phase = "settled"
	player_name = "谷主"
	player_birthday = {"month": 6, "day": 1}
	island_layout_id = "meadow_pond"
	arrival_unix = 0
	settlement_stage = "cottage"
	tent_pos = []
	campfire_pos = []
	cottage_built_unix = 0
	gather_target = 2
	gathered_count = 0


func begin_fresh_wild() -> void:
	phase = "ticket"
	player_name = "谷主"
	player_birthday = {"month": 6, "day": 1}
	island_layout_id = "meadow_pond"
	arrival_unix = 0
	settlement_stage = "wild"
	tent_pos = []
	campfire_pos = []
	cottage_built_unix = 0
	gather_target = 2
	gathered_count = 0


func submit_ticket(p_name: String, month: int, day: int, layout_id: String) -> void:
	var clean_name: String = p_name.strip_edges()
	if not clean_name.is_empty():
		player_name = clean_name.left(12)
	player_birthday = {
		"month": clampi(month, 1, 12),
		"day": clampi(day, 1, 31),
	}
	var clean_lid: String = layout_id.strip_edges().to_lower()
	if not clean_lid.is_empty():
		island_layout_id = clean_lid
	phase = "pitch_tent"
	if settlement_stage == "cottage":
		settlement_stage = "wild"


func mark_tent_pitched(t_pos: Vector3, c_pos: Vector3) -> void:
	tent_pos = [snappedf(t_pos.x, 0.01), snappedf(t_pos.y, 0.01), snappedf(t_pos.z, 0.01)]
	campfire_pos = [snappedf(c_pos.x, 0.01), snappedf(c_pos.y, 0.01), snappedf(c_pos.z, 0.01)]
	settlement_stage = "tent"
	if phase == "pitch_tent":
		phase = "gather_fruit"


func record_foraged_fruit(count: int = 1) -> bool:
	if phase != "gather_fruit":
		return false
	gathered_count = clampi(gathered_count + maxi(1, count), 0, gather_target)
	if gathered_count >= gather_target:
		phase = "name_island"
		return true
	return false


func complete_naming(now_unix: int = -1) -> void:
	arrival_unix = now_unix if now_unix > 0 else int(Time.get_unix_time_from_system())
	phase = "settled"


func mark_cottage_built(now_unix: int = -1) -> void:
	settlement_stage = "cottage"
	cottage_built_unix = now_unix if now_unix > 0 else int(Time.get_unix_time_from_system())
	phase = "settled"


func is_onboarding_active() -> bool:
	return phase != "settled"


func get_tent_pos_vec3(fallback: Vector3 = Vector3(-2.2, 0.0, -2.6)) -> Vector3:
	if tent_pos.size() >= 3:
		return Vector3(float(tent_pos[0]), float(tent_pos[1]), float(tent_pos[2]))
	return fallback


func export_state() -> Dictionary:
	return {
		"schema": "mai_valley_onboarding_v1",
		"phase": phase,
		"player_name": player_name,
		"player_birthday": player_birthday.duplicate(true),
		"island_layout_id": island_layout_id,
		"arrival_unix": arrival_unix,
		"settlement_stage": settlement_stage,
		"tent_pos": tent_pos.duplicate(),
		"campfire_pos": campfire_pos.duplicate(),
		"cottage_built_unix": cottage_built_unix,
		"gather_target": gather_target,
		"gathered_count": gathered_count,
	}


func import_state(raw: Dictionary) -> void:
	reset_settled()
	if raw.is_empty():
		return
	var ph: String = String(raw.get("phase", "settled")).strip_edges().to_lower()
	if ph in VALID_PHASES:
		phase = ph
	var pn: String = String(raw.get("player_name", "谷主")).strip_edges()
	if not pn.is_empty():
		player_name = pn.left(12)
	var b_v: Variant = raw.get("player_birthday", null)
	if b_v is Dictionary:
		var bd: Dictionary = b_v
		player_birthday = {
			"month": clampi(int(bd.get("month", 6)), 1, 12),
			"day": clampi(int(bd.get("day", 1)), 1, 31),
		}
	var lid: String = String(raw.get("island_layout_id", "meadow_pond")).strip_edges().to_lower()
	if not lid.is_empty():
		island_layout_id = lid
	arrival_unix = maxi(0, int(raw.get("arrival_unix", 0)))
	var stg: String = String(raw.get("settlement_stage", "cottage")).strip_edges().to_lower()
	if stg in VALID_STAGES:
		settlement_stage = stg
	var tp_v: Variant = raw.get("tent_pos", null)
	if tp_v is Array and (tp_v as Array).size() >= 3:
		tent_pos = [float((tp_v as Array)[0]), float((tp_v as Array)[1]), float((tp_v as Array)[2])]
	var cp_v: Variant = raw.get("campfire_pos", null)
	if cp_v is Array and (cp_v as Array).size() >= 3:
		campfire_pos = [float((cp_v as Array)[0]), float((cp_v as Array)[1]), float((cp_v as Array)[2])]
	cottage_built_unix = maxi(0, int(raw.get("cottage_built_unix", 0)))
	gather_target = clampi(int(raw.get("gather_target", 2)), 1, 10)
	gathered_count = clampi(int(raw.get("gathered_count", 0)), 0, gather_target)
