extends RefCounted
class_name IsleEventBus
## Typed cross-domain event bus for MaiValley ACNH baseline.
## Sibling services communicate exclusively via signals here; no circular references.

signal day_rolled_over(day_key: int, day_serial: int, summary: Dictionary)
signal pockets_changed()
signal storage_changed()
signal wallet_changed(bells: int, abd_bells: int, miles: int)
signal tool_ring_changed(equipped_slot: int)
signal stamina_changed(stamina: int, max_stamina: int)
signal tiles_changed(dirty_acres: Array)
signal player_moved_acre(acre: Vector2i)
signal dialogue_requested(speaker_id: String, pages: Array, choices: Array, on_choice: Callable)
signal toast_requested(message: String, icon_name: String)
signal app_unlocked(app_id: String)
signal facility_changed(facility_id: String, stage: int)
signal critter_caught(category: String, species_id: String, is_new: bool, size_cm: float)
signal rating_updated(stars: int, dev_pts: float, scenery_pts: float)
signal milestone_progress(metric_id: String, delta: int)
signal transaction_committed(op_name: String, revision: int)
