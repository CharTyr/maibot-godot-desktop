extends RefCounted
class_name ValleyPetState
## Desktop-companion presentation state, ported from MaiBot.Godot's PetCharacter.
## Chat activity drives the conversation pair (thinking / talking); dragging and crying are
## independent overrides. Precedence: dragging > crying > talking > thinking > idle.
## Visuals cross-fade over STATE_TRANSITION_SEC; a reply holds TALKING for speech_hold_sec(text).

signal state_changed(state: int)

enum State { IDLE, THINKING, TALKING, DRAGGING, CRYING }

const STATE_TRANSITION_SEC: float = 0.25
const SPEECH_HOLD_PER_CHAR_SEC: float = 0.06
const SPEECH_HOLD_MIN_SEC: float = 1.2
const SPEECH_HOLD_MAX_SEC: float = 5.0

var state: int = State.IDLE
var _thinking: bool = false
var _talking: bool = false
var _dragging: bool = false
var _crying: bool = false


func set_conversation(thinking: bool, talking: bool) -> void:
	_thinking = thinking
	_talking = talking
	_update_state()


func set_dragging(dragging: bool) -> void:
	_dragging = dragging
	_update_state()


func set_crying(crying: bool) -> void:
	_crying = crying
	_update_state()


func reset() -> void:
	_thinking = false
	_talking = false
	_dragging = false
	_crying = false
	_update_state()


static func speech_hold_sec(text: String) -> float:
	## How long TALKING stays on after a reply before returning to IDLE.
	return clampf(float(text.length()) * SPEECH_HOLD_PER_CHAR_SEC, SPEECH_HOLD_MIN_SEC, SPEECH_HOLD_MAX_SEC)


static func state_name(value: int) -> String:
	match value:
		State.THINKING:
			return "thinking"
		State.TALKING:
			return "talking"
		State.DRAGGING:
			return "dragging"
		State.CRYING:
			return "crying"
		_:
			return "idle"


func _update_state() -> void:
	var next: int = State.IDLE
	if _dragging:
		next = State.DRAGGING
	elif _crying:
		next = State.CRYING
	elif _talking:
		next = State.TALKING
	elif _thinking:
		next = State.THINKING
	if state == next:
		return
	state = next
	state_changed.emit(state)
