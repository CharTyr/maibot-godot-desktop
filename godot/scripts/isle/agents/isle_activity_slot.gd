extends RefCounted
class_name IsleActivitySlot
## Per-resident pure-runtime activity lifecycle slot (zero IsleSave v9 persistence).
## Provides one unified begin -> still_valid -> finish cleanup exit so reservations,
## temporary props, and activity postures are always cleaned up on completion OR preemption.

const Quirks = preload("res://scripts/isle/agents/isle_personality_quirks.gd")

var cid: String = ""
var kind: String = ""
var control_gen: int = -1
var started_s: float = 0.0
var min_hold_s: float = 0.0
# Array of {"key": String, "token": int}
var reservations: Array[Dictionary] = []
var prop_id: String = ""
# "" | "indoor" | "outdoor" | "fishing"
var prop_scope: String = ""
var meta: Dictionary = {}


func _init(p_cid: String = "") -> void:
	cid = p_cid.strip_edges().to_lower()


func is_active() -> bool:
	return not kind.is_empty()


func begin(
	p_kind: String,
	p_gen: int,
	p_now_s: float,
	p_reservations: Array = [],
	p_prop_id: String = "",
	p_prop_scope: String = "",
	p_min_hold_s: float = 0.0,
	p_meta: Dictionary = {}
) -> bool:
	var k_clean := p_kind.strip_edges()
	if cid.is_empty() or k_clean.is_empty():
		return false
	kind = k_clean
	control_gen = p_gen
	started_s = p_now_s
	min_hold_s = maxf(0.0, p_min_hold_s)
	reservations.clear()
	for r_v in p_reservations:
		if not (r_v is Dictionary):
			continue
		var r_d := r_v as Dictionary
		var rk := String(r_d.get("key", "")).strip_edges()
		if not rk.is_empty():
			reservations.append({"key": rk, "token": int(r_d.get("token", 0))})
	prop_id = p_prop_id.strip_edges()
	prop_scope = p_prop_scope.strip_edges().to_lower()
	meta = p_meta.duplicate(true)
	return true


func add_reservation(key: String, token: int = 0) -> void:
	var rk := key.strip_edges()
	if rk.is_empty():
		return
	for i in range(reservations.size()):
		if String(reservations[i].get("key", "")) == rk:
			reservations[i] = {"key": rk, "token": token}
			return
	reservations.append({"key": rk, "token": token})


func still_valid(k: Node, _now_s: float = 0.0, allow_night: bool = false) -> bool:
	if not is_active() or k == null:
		return false
	var aut: Variant = k.get("autonomy")
	if aut == null or not aut.has_method("get_owner"):
		return false
	if String(aut.call("get_owner", cid)) != "autonomy":
		return false
	if control_gen >= 0 and aut.has_method("get_control_gen"):
		if int(aut.call("get_control_gen", cid)) != control_gen:
			return false
	# Awake check
	if cid == "clover":
		var vil: Variant = k.get("villagers")
		if vil == null or vil.get("life") == null or String(vil.life.mode) != "awake":
			return false
	else:
		if k.has_method("get_resident_body"):
			var bd: Variant = k.call("get_resident_body", cid)
			if bd == null or String(bd.mode) != "awake":
				return false
		if aut.has_method("is_partner_sleeping_in_cabin") and bool(aut.call("is_partner_sleeping_in_cabin", cid)):
			return false
	if not allow_night and k.get("clock") != null and k.clock.has_method("get_datetime"):
		var hr := posmod(int((k.clock.call("get_datetime") as Dictionary).get("hour", 10)), 24)
		var st: Variant = Quirks.settings(k.get("villagers"), cid)
		if Quirks.is_night(st, hr):
			return false
	return true


func finish(k: Node, res_hub: Variant, reason: String = "done") -> Dictionary:
	var was_active := is_active()
	var prev_kind := kind
	var prev_scope := prop_scope
	var prev_prop := prop_id
	var released := 0
	if res_hub != null and res_hub.has_method("release"):
		for r_d in reservations:
			var rk := String(r_d.get("key", ""))
			var rtok := int(r_d.get("token", 0))
			if not rk.is_empty() and bool(res_hub.call("release", rk, cid, rtok)):
				released += 1
	if k != null and not cid.is_empty():
		if prev_scope == "indoor" and not prev_prop.is_empty() and k.get("indoor_world") != null and k.indoor_world.has_method("clear_indoor_prop_for"):
			k.indoor_world.call("clear_indoor_prop_for", k, cid)
		elif prev_scope in ["fishing", "outdoor"] and not prev_prop.is_empty() and k.has_method("get_resident_actor"):
			var act_v: Variant = k.call("get_resident_actor", cid)
			if act_v != null and is_instance_valid(act_v):
				if prev_scope == "fishing" and String(act_v.get("active_activity_posture")) == "fishing" and act_v.has_method("clear_activity_posture"):
					act_v.call("clear_activity_posture")
				if String(act_v.get("equipped_prop_id")) == prev_prop and act_v.has_method("unequip_handheld_prop"):
					act_v.call("unequip_handheld_prop", false)
	kind = ""
	control_gen = -1
	started_s = 0.0
	min_hold_s = 0.0
	reservations.clear()
	prop_id = ""
	prop_scope = ""
	meta.clear()
	return {
		"ok": true,
		"was_active": was_active,
		"kind": prev_kind,
		"reason": reason,
		"released": released,
	}
