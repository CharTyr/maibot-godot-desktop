extends RefCounted
class_name IsleSwimState
## Pure runtime swimming & diving state machine (Opus M5 §2).
## NEVER persisted to save files — reloads always spawn on land!

enum Mode { LAND, ENTERING, SURFACE, DIVING, EXITING }

const ENTERING_DURATION_S: float = 0.50
const DIVING_DURATION_S: float = 1.10
const EXITING_DURATION_S: float = 0.32

var mode: int = Mode.LAND
var timer_s: float = 0.0
var target_sea_cell: Vector2i = Vector2i(-1, -1)
var target_exit_cell: Vector2i = Vector2i(-1, -1)
var pending_exit_after_surface: bool = false
var stroke_fast: bool = false
var submerge_blend: float = 0.0 # 0.0 surface -> 1.0 underwater
var dive_catch_consumed: bool = false
var dive_resolution_pending: bool = false
var active_outdoor_map: Variant = null


func set_active_outdoor_map(tile_map_ref: Variant) -> void:
	active_outdoor_map = tile_map_ref


func _active_outdoor_map(fallback_map: Variant = null) -> Variant:
	return active_outdoor_map if active_outdoor_map != null else fallback_map


func has_active_dive_window() -> bool:
	return (mode == Mode.DIVING or dive_resolution_pending) and not dive_catch_consumed


func consume_dive_window() -> void:
	dive_catch_consumed = true
	dive_resolution_pending = false


func clear_dive_resolution_pending() -> void:
	dive_resolution_pending = false


func is_in_water() -> bool:
	return mode != Mode.LAND


func is_surface() -> bool:
	return mode == Mode.SURFACE


func is_diving() -> bool:
	return mode == Mode.DIVING


func is_input_locked() -> bool:
	return mode == Mode.ENTERING or mode == Mode.EXITING


func mode_name() -> String:
	match mode:
		Mode.ENTERING: return "entering"
		Mode.SURFACE: return "surface"
		Mode.DIVING: return "diving"
		Mode.EXITING: return "exiting"
		_: return "land"


func can_enter(wearing_wetsuit: bool, on_entry_cell: bool, in_interior: bool, on_tour: bool, ui_blocked: bool, allow_tour_swim: bool = false) -> Dictionary:
	if mode != Mode.LAND:
		return {"ok": false, "reason": "already_swimming"}
	if in_interior:
		return {"ok": false, "reason": "in_interior"}
	if on_tour and not allow_tour_swim:
		return {"ok": false, "reason": "on_mystery_tour"}
	if ui_blocked:
		return {"ok": false, "reason": "ui_blocked"}
	if not wearing_wetsuit:
		return {"ok": false, "reason": "need_wetsuit"}
	if not on_entry_cell:
		return {"ok": false, "reason": "not_at_entry_point"}
	return {"ok": true}


func begin_enter(sea_cell: Vector2i) -> bool:
	if mode != Mode.LAND or sea_cell.x < 0:
		return false
	mode = Mode.ENTERING
	timer_s = ENTERING_DURATION_S
	target_sea_cell = sea_cell
	target_exit_cell = Vector2i(-1, -1)
	pending_exit_after_surface = false
	submerge_blend = 0.0
	dive_catch_consumed = false
	dive_resolution_pending = false
	return true


func begin_dive() -> bool:
	if mode != Mode.SURFACE:
		return false
	mode = Mode.DIVING
	timer_s = DIVING_DURATION_S
	dive_catch_consumed = false
	dive_resolution_pending = false
	return true


func begin_exit(land_cell: Vector2i) -> bool:
	if land_cell.x < 0:
		return false
	if mode == Mode.DIVING:
		target_exit_cell = land_cell
		pending_exit_after_surface = true
		return true
	if mode != Mode.SURFACE:
		return false
	mode = Mode.EXITING
	timer_s = EXITING_DURATION_S
	target_exit_cell = land_cell
	pending_exit_after_surface = false
	dive_resolution_pending = false
	return true


func force_land() -> void:
	mode = Mode.LAND
	timer_s = 0.0
	target_sea_cell = Vector2i(-1, -1)
	target_exit_cell = Vector2i(-1, -1)
	pending_exit_after_surface = false
	stroke_fast = false
	submerge_blend = 0.0
	dive_catch_consumed = false
	dive_resolution_pending = false


func force_land_from_swim() -> void:
	force_land()


func reset_to_land() -> void:
	force_land_from_swim()


func tick(delta: float) -> String:
	## Advances timers & submerge blend. Returns event: "none" | "entered_surface" | "dive_resolved" | "exited_land".
	delta = maxf(0.0, delta)
	var target_blend := 1.0 if mode == Mode.DIVING else 0.0
	submerge_blend = move_toward(submerge_blend, target_blend, delta / 0.22)
	if mode == Mode.ENTERING:
		timer_s -= delta
		if timer_s <= 0.0:
			mode = Mode.SURFACE
			timer_s = 0.0
			return "entered_surface"
	elif mode == Mode.DIVING:
		timer_s -= delta
		if timer_s <= 0.0:
			mode = Mode.SURFACE
			timer_s = 0.0
			dive_resolution_pending = not dive_catch_consumed
			return "dive_resolved"
	elif mode == Mode.EXITING:
		timer_s -= delta
		if timer_s <= 0.0:
			mode = Mode.LAND
			timer_s = 0.0
			submerge_blend = 0.0
			return "exited_land"
	return "none"
