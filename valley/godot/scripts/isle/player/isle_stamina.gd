extends RefCounted
class_name IsleStamina
## ACNH 0..10 fruit energy gauge. Used to dig whole trees and smash rocks.

const MAX_STAMINA: int = 10

var current: int = 0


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


func from_dict(d: Dictionary) -> void:
	current = clampi(int(d.get("current", 0)), 0, MAX_STAMINA)
