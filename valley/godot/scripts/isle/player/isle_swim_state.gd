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
## Ephemeral runtime-only loaner wetsuit worn on ocean mystery tours (W0-7 / G7).
## NEVER persisted into save files or IsleCloset; always cleared on tour return.
var tour_loaner_wetsuit_worn: bool = false


func set_active_outdoor_map(tile_map_ref: Variant) -> void:
	active_outdoor_map = tile_map_ref
	if is_lake_map(tile_map_ref):
		tour_loaner_wetsuit_worn = false


func _active_outdoor_map(fallback_map: Variant = null) -> Variant:
	return active_outdoor_map if active_outdoor_map != null else fallback_map


func get_active_outdoor_map(fallback_map: Variant = null) -> Variant:
	return _active_outdoor_map(fallback_map)


static func is_lake_map(tile_map_ref: Variant) -> bool:
	return tile_map_ref != null and tile_map_ref.has_method("is_lake") and bool(tile_map_ref.call("is_lake"))


static func is_ocean_tour_map(tile_map_ref: Variant) -> bool:
	return tile_map_ref != null and not is_lake_map(tile_map_ref)


func set_tour_loaner_wetsuit(worn: bool, on_tour: bool = true, tour_map_ref: Variant = null) -> Dictionary:
	## Puts on or returns the ephemeral dockside loaner wetsuit on ocean mystery tours.
	## Lake home maps and Lake tours remain 100% freshwater/no-wetsuit.
	if not worn:
		if is_in_water():
			return {"ok": false, "reason": "player_swimming", "tour_loaner_wetsuit_worn": tour_loaner_wetsuit_worn}
		tour_loaner_wetsuit_worn = false
		return {"ok": true, "tour_loaner_wetsuit_worn": false}
	if not on_tour:
		tour_loaner_wetsuit_worn = false
		return {"ok": false, "reason": "home_no_loaner_wetsuit", "tour_loaner_wetsuit_worn": false}
	var eff_map: Variant = tour_map_ref if tour_map_ref != null else active_outdoor_map
	if eff_map != null and is_lake_map(eff_map):
		tour_loaner_wetsuit_worn = false
		return {"ok": false, "reason": "lake_freshwater_no_wetsuit", "tour_loaner_wetsuit_worn": false}
	tour_loaner_wetsuit_worn = true
	return {"ok": true, "tour_loaner_wetsuit_worn": true}


func toggle_tour_loaner_wetsuit(on_tour: bool = true, tour_map_ref: Variant = null) -> Dictionary:
	return set_tour_loaner_wetsuit(not tour_loaner_wetsuit_worn, on_tour, tour_map_ref)


func clear_tour_loaner_wetsuit() -> void:
	tour_loaner_wetsuit_worn = false


func is_wearing_effective_wetsuit(
	closet_wearing_wetsuit: bool,
	on_tour: bool = false,
	allow_tour_swim: bool = false,
	map_ref: Variant = null
) -> bool:
	## Resolves wetsuit status without leaking tour loaner gear to home maps or Lake saves.
	var eff_map: Variant = map_ref if map_ref != null else active_outdoor_map
	if eff_map != null and is_lake_map(eff_map):
		return false
	if on_tour:
		return allow_tour_swim and (closet_wearing_wetsuit or tour_loaner_wetsuit_worn)
	return closet_wearing_wetsuit


func export_tour_ephemeral() -> Dictionary:
	## Pure in-memory transactional snapshot for tour rollback (NEVER persisted to isle.json or IsleCloset!).
	return {
		"active": true,
		"tour_loaner_wetsuit_worn": tour_loaner_wetsuit_worn,
	}


func import_tour_ephemeral(snap: Dictionary) -> void:
	if snap.is_empty() or (snap.has("active") and not bool(snap.get("active", false))):
		tour_loaner_wetsuit_worn = false
		return
	tour_loaner_wetsuit_worn = bool(snap.get("tour_loaner_wetsuit_worn", false))


func reset_on_tour_return() -> void:
	## Restores dry land state and clears all ephemeral tour wetsuit / map pointers on return home.
	force_land()
	tour_loaner_wetsuit_worn = false
	active_outdoor_map = null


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
	if not on_tour and active_outdoor_map != null and is_lake_map(active_outdoor_map):
		return {"ok": false, "reason": "lake_freshwater_no_wetsuit"}
	if on_tour:
		var tour_ocean_ok: bool = allow_tour_swim and not (active_outdoor_map != null and is_lake_map(active_outdoor_map))
		if not tour_ocean_ok:
			return {"ok": false, "reason": "on_mystery_tour"}
	if ui_blocked:
		return {"ok": false, "reason": "ui_blocked"}
	var effective_wetsuit: bool = wearing_wetsuit or (on_tour and allow_tour_swim and tour_loaner_wetsuit_worn)
	if not effective_wetsuit:
		return {"ok": false, "reason": "need_wetsuit"}
	if not on_entry_cell:
		return {"ok": false, "reason": "not_at_entry_point"}
	return {
		"ok": true,
		"used_loaner_wetsuit": (not wearing_wetsuit) and on_tour and allow_tour_swim and tour_loaner_wetsuit_worn,
	}


func can_enter_ocean_tour(
	closet_wearing_wetsuit: bool,
	on_entry_cell: bool,
	in_interior: bool,
	ui_blocked: bool,
	tour_map_ref: Variant = null
) -> Dictionary:
	var eff_map: Variant = tour_map_ref if tour_map_ref != null else active_outdoor_map
	if not is_ocean_tour_map(eff_map):
		return {"ok": false, "reason": "on_mystery_tour"}
	var prev_map: Variant = active_outdoor_map
	active_outdoor_map = eff_map
	var res: Dictionary = can_enter(closet_wearing_wetsuit, on_entry_cell, in_interior, true, ui_blocked, true)
	active_outdoor_map = prev_map
	return res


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
