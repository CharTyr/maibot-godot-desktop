extends RefCounted
class_name IsleEventBus
## Typed cross-domain event bus for MaiValley ACNH baseline.
## Sibling services communicate exclusively via signals here; no circular references.

signal day_rolled_over(day_key: int, delta_days: int)
signal player_moved_acre(acre: Vector2i)
signal transaction_committed(op_name: String, revision: int)
signal transaction_applied(op_name: String, revision: int, persisted_to_disk: bool)
