extends RefCounted
class_name IsleStamina
## ACNH 0..10 fruit energy gauge. Used to dig whole trees and smash rocks.

const MAX_STAMINA: int = 10

var current: int = 0
var _import_errors: Array[String] = []


func reset_fresh(_seed: int = 0) -> void:
	current = 0
	_import_errors.clear()


func eat(points: int) -> int:
	if points <= 0:
		return 0
	var before := current
	current = mini(MAX_STAMINA, current + points)
	return current - before


func consume(points: int = 1) -> bool:
	if points <= 0:
		return true
	if current < points:
		return false
	current -= points
	return true


func reset() -> void:
	current = 0


func to_dict() -> Dictionary:
	return {"current": current}


func _read_strict_int(d: Dictionary, key: String, default_val: int) -> int:
	if not d.has(key):
		return default_val
	var raw: Variant = d[key]
	if raw is int:
		return int(raw)
	if raw is float:
		var fv := float(raw)
		if is_nan(fv) or is_inf(fv) or fv != floor(fv):
			_import_errors.append("non_integer_%s" % key)
			return default_val
		return int(fv)
	_import_errors.append("invalid_type_%s" % key)
	return default_val


func from_dict(d: Dictionary) -> void:
	reset_fresh(0)
	if d.is_empty():
		return
	var raw_c := _read_strict_int(d, "current", 0)
	if raw_c < 0 or raw_c > MAX_STAMINA:
		_import_errors.append("invalid_stamina")
	current = clampi(raw_c, 0, MAX_STAMINA)


func validate_state() -> Array[String]:
	var errs: Array[String] = _import_errors.duplicate()
	if current < 0 or current > MAX_STAMINA:
		errs.append("invalid_stamina")
	return errs
