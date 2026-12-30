extends RefCounted
class_name ValleyPetPresenter
## Blinks/chat events into Valley's existing resident actor and world-bubble presentation.
## The presenter owns conversation timing; ValleyResidentActor owns joint motion and transitions.

const PetState = preload("res://scripts/valley_pet_state.gd")

signal state_changed(state: int)

var machine = PetState.new()
var actor: Variant = null
var _reply_text: String = ""
var _talk_left: float = 0.0
var _bubble_emote: String = ""
var _bubble_text: String = ""


func _init() -> void:
	machine.state_changed.connect(_on_machine_state_changed)


static func _alive(value: Variant) -> bool:
	if value == null or not is_instance_valid(value):
		return false
	return not (value is Node and (value as Node).is_queued_for_deletion())


func bind_actor(next_actor: Variant) -> void:
	if actor == next_actor and _alive(actor):
		return
	_clear_actor_presentation()
	actor = next_actor if _alive(next_actor) else null
	_apply_motion_state()
	_sync_actor_bubble()


func wait_for_reply(target_actor: Variant) -> void:
	bind_actor(target_actor)
	_reply_text = ""
	_talk_left = 0.0
	machine.set_conversation(true, false)
	_sync_actor_bubble()


func show_reply(target_actor: Variant, text: String) -> void:
	var clean := text.strip_edges()
	if clean.is_empty():
		if machine.state == PetState.State.THINKING and (target_actor == null or actor == null or target_actor == actor):
			cancel_conversation()
		return
	bind_actor(target_actor)
	_reply_text = clean
	_talk_left = PetState.speech_hold_sec(clean)
	machine.set_conversation(false, true)
	_sync_actor_bubble()


func cancel_conversation() -> void:
	_reply_text = ""
	_talk_left = 0.0
	machine.set_conversation(false, false)


func set_dragging(active: bool, target_actor: Variant = null) -> void:
	if target_actor != null:
		bind_actor(target_actor)
	machine.set_dragging(active)


func set_crying(active: bool, target_actor: Variant = null) -> void:
	if target_actor != null:
		bind_actor(target_actor)
	machine.set_crying(active)


func tick(delta: float) -> void:
	if actor != null and not _alive(actor):
		actor = null
		_reply_text = ""
		_talk_left = 0.0
		machine.reset()
	if _talk_left <= 0.0:
		return
	_talk_left = maxf(0.0, _talk_left - maxf(delta, 0.0))
	if _talk_left <= 0.0:
		_reply_text = ""
		machine.set_conversation(false, false)


func reset() -> void:
	_reply_text = ""
	_talk_left = 0.0
	machine.reset()
	_clear_actor_presentation()
	actor = null


func _on_machine_state_changed(next_state: int) -> void:
	_apply_motion_state()
	_sync_actor_bubble()
	state_changed.emit(next_state)


func _apply_motion_state() -> void:
	if _alive(actor) and actor.has_method("set_pet_presentation"):
		actor.set_pet_presentation(machine.state)


func _sync_actor_bubble() -> void:
	if not _alive(actor):
		return
	match machine.state:
		PetState.State.THINKING:
			_show_owned_bubble("think", "", 0.0)
		PetState.State.TALKING:
			if not _reply_text.is_empty():
				_show_owned_bubble("chat", _reply_text, maxf(_talk_left, 0.05))
		PetState.State.CRYING:
			_show_owned_bubble("sweat", "", 0.0)
		_:
			_clear_owned_bubble()


func _is_owned_bubble_active() -> bool:
	if _bubble_emote.is_empty() or not _alive(actor):
		return false
	var info_v: Variant = actor.get("active_bubble_info")
	if not (info_v is Dictionary) or (info_v as Dictionary).is_empty():
		return false
	var info := info_v as Dictionary
	return String(info.get("emote", "")) == _bubble_emote and String(info.get("full_text", info.get("text", ""))) == _bubble_text


func _show_owned_bubble(emote: String, text: String, duration: float) -> void:
	if duration <= 0.0 and _bubble_emote == emote and _bubble_text == text and _is_owned_bubble_active():
		return
	_clear_owned_bubble(true)
	if not _alive(actor):
		return
	if emote == "chat" and actor.has_method("show_dialogue_bubble"):
		actor.show_dialogue_bubble(text, duration)
	elif actor.has_method("show_pixel_bubble"):
		actor.show_pixel_bubble(emote, text, duration)
	else:
		return
	_bubble_emote = emote
	_bubble_text = text


func _clear_owned_bubble(force_immediate: bool = false) -> void:
	if _bubble_emote.is_empty():
		return
	if _alive(actor) and actor.has_method("clear_pixel_bubble"):
		var info_v: Variant = actor.get("active_bubble_info")
		if info_v is Dictionary and not (info_v as Dictionary).is_empty():
			var info := info_v as Dictionary
			var current_emote := String(info.get("emote", ""))
			var current_text := String(info.get("full_text", info.get("text", "")))
			# Never erase a bubble subsequently produced by autonomy, fishing, or another game system.
			if current_emote == _bubble_emote and current_text == _bubble_text:
				var still_paginating := false
				if not force_immediate and _bubble_emote == "chat" and machine.state == PetState.State.IDLE:
					var pages_v: Variant = actor.get("_bubble_pages")
					var pidx_v: Variant = actor.get("_bubble_page_idx")
					var timer_v: Variant = actor.get("_bubble_timer")
					if pages_v is Array and (pages_v as Array).size() > 1 and pidx_v != null and timer_v != null:
						still_paginating = int(pidx_v) < (pages_v as Array).size() - 1 and float(timer_v) > 0.0
				if not still_paginating:
					actor.clear_pixel_bubble()
	_bubble_emote = ""
	_bubble_text = ""


func _clear_actor_presentation() -> void:
	_clear_owned_bubble(true)
	if _alive(actor) and actor.has_method("set_pet_presentation"):
		actor.set_pet_presentation(PetState.State.IDLE)
