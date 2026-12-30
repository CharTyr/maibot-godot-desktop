extends RefCounted
## Cooperative generation on single-threaded Web. Only private candidate maps may pause.
## Cancellation wakes the current checkpoint so every suspended caller can unwind.
signal resumed
var cancelled := false
var deadline_usec := 0


func advance(budget_usec: int) -> void:
	deadline_usec = Time.get_ticks_usec() + budget_usec
	resumed.emit()


func cancel() -> void:
	cancelled = true
	resumed.emit()


func checkpoint() -> bool:
	if not cancelled and Time.get_ticks_usec() >= deadline_usec:
		await resumed
	return not cancelled
