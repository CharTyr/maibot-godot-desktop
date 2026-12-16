extends SceneTree
## Mai Valley · Wave 1 Pure Visual Lighting Preview Self-Check
## Verifies that ValleyLightingPreview alters ONLY visual render hour & phenomenon suppression,
## with ZERO mutation to world_session.solar_hour, world_clock, journal, or disk saves.
## Usage:
##   godot --headless --audio-driver Dummy --path valley/godot --script res://tools/lighting_preview_check.gd

const LightingPreview := preload("res://scripts/valley_lighting_preview.gd")
const WorldSession := preload("res://scripts/valley_world_session.gd")
const WeatherModel := preload("res://scripts/valley_weather_model.gd")
const ValleyNatureScript := preload("res://scripts/valley_nature.gd")

var checks: int = 0
var failures: int = 0
var test_slot: String = ""


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String) -> void:
	checks += 1
	if cond:
		print("PASS ", label)
	else:
		failures += 1
		push_error("FAIL " + label)
		print("FAIL ", label)


func _run() -> void:
	test_slot = "_lighting_preview_chk_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]

	_test_presets_cycling_and_custom_hour()
	_test_zero_mutation_to_world_session_clock_and_save()
	_test_phenomenon_suppression_during_preview()

	_cleanup_dir_recursive("user://worlds/" + test_slot)
	print("LIGHTING_PREVIEW_CHECK %d checks, %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)


func _test_presets_cycling_and_custom_hour() -> void:
	var lp = LightingPreview.new()
	_check(not lp.is_active(), "starts inactive")
	_check(lp.get_preset_label() == "", "inactive preset label is empty")
	_check(not lp.should_suppress_phenomena(), "phenomena not suppressed when inactive")
	_check(is_equal_approx(lp.effective_render_hour(13.75), 13.75), "inactive effective_render_hour passes through real_hour")

	# Preset values & labels
	_check(lp.set_preview_preset("dawn"), "set_preview_preset('dawn') returns true")
	_check(lp.is_active() and is_equal_approx(lp.effective_render_hour(13.75), 6.5) and lp.get_preset_label() == "晨", "dawn preset -> 6.5 / 晨")

	_check(lp.set_preview_preset("day"), "set_preview_preset('day') returns true")
	_check(is_equal_approx(lp.effective_render_hour(22.0), 10.5) and lp.get_preset_label() == "昼", "day preset -> 10.5 / 昼")

	_check(lp.set_preview_preset("dusk"), "set_preview_preset('dusk') returns true")
	_check(is_equal_approx(lp.effective_render_hour(9.0), 17.65) and lp.get_preset_label() == "昏", "dusk preset -> 17.65 / 昏")

	_check(lp.set_preview_preset("night"), "set_preview_preset('night') returns true")
	_check(is_equal_approx(lp.effective_render_hour(11.0), 21.5) and lp.get_preset_label() == "夜", "night preset -> 21.5 / 夜")
	_check(lp.should_suppress_phenomena(), "phenomena suppressed while preview active")

	# Invalid preset leaves active state untouched
	_check(not lp.set_preview_preset("midnight_bogus"), "invalid preset returns false")
	_check(lp.get_preset_label() == "夜", "invalid preset does not corrupt current active preset")

	# Cycling order: clear -> dawn -> day -> dusk -> night -> dawn
	lp.clear_preview()
	_check(not lp.is_active() and is_equal_approx(lp.effective_render_hour(14.5), 14.5), "clear_preview restores real hour")
	_check(lp.cycle_preview_preset() == "dawn" and lp.get_preset_label() == "晨", "cycle 1 -> dawn / 晨")
	_check(lp.cycle_preview_preset() == "day" and lp.get_preset_label() == "昼", "cycle 2 -> day / 昼")
	_check(lp.cycle_preview_preset() == "dusk" and lp.get_preset_label() == "昏", "cycle 3 -> dusk / 昏")
	_check(lp.cycle_preview_preset() == "night" and lp.get_preset_label() == "夜", "cycle 4 -> night / 夜")
	_check(lp.cycle_preview_preset() == "dawn" and lp.get_preset_label() == "晨", "cycle 5 wraps back to dawn / 晨")

	# Custom hour + wrap modulo 24 + NaN guard
	lp.set_preview_hour(18.25)
	_check(lp.is_active() and is_equal_approx(lp.effective_render_hour(8.0), 18.25), "set_preview_hour overrides render hour")
	_check(lp.get_preset_label() == "昏", "custom 18.25 hour maps to 昏 label")
	lp.set_preview_hour(26.5)
	_check(is_equal_approx(lp.effective_render_hour(8.0), 2.5), "set_preview_hour wraps 26.5 -> 2.5")
	_check(lp.get_preset_label() == "夜", "custom 2.5 hour maps to 夜 label")
	lp.set_preview_hour(NAN)
	_check(is_equal_approx(lp.effective_render_hour(8.0), 2.5), "NaN preview hour ignored safely")

	lp.clear_preview()
	_check(not lp.is_active() and lp.get_preset_label() == "", "clear_preview resets state cleanly")


func _test_zero_mutation_to_world_session_clock_and_save() -> void:
	var session = WorldSession.new()
	session.open_slot(test_slot)
	session.active_scene = "res://starter_world/01_island_home.json"
	session.scenes[session.active_scene] = {"type": "outdoor", "blocks": [], "residents_ref": []}
	session.residents["clover"] = {"scene_path": session.active_scene, "transferred": true}
	var now_utc: int = 1781500000
	session.advance_world_clock(now_utc)
	var real_hour_before: float = session.solar_hour
	var cp: Dictionary = session.checkpoint()
	_check(bool(cp["ok"]), "setup persistent world save before preview test")

	var save_path: String = session.store.get_save_path()
	var sha_before: String = FileAccess.get_sha256(save_path)
	var clock_before: Dictionary = session.world_clock.export_state()
	var journal_before: Array = session.journal_ledger.export_entries()
	var items_before: Dictionary = session.item_ledger.export_items()

	var lp = LightingPreview.new()
	for p in ["dawn", "day", "dusk", "night"]:
		lp.set_preview_preset(p)
		var visual_h: float = lp.effective_render_hour(session.solar_hour)
		_check(is_equal_approx(visual_h, float(LightingPreview.PRESETS[p])), "visual render hour switched to " + p)
		_check(is_equal_approx(session.solar_hour, real_hour_before), "session.solar_hour untouched during preview " + p)
		_check(session.world_clock.export_state() == clock_before, "world_clock untouched during preview " + p)
		_check(session.journal_ledger.export_entries() == journal_before, "journal_ledger untouched during preview " + p)
		_check(session.item_ledger.export_items() == items_before, "item_ledger untouched during preview " + p)
		_check(FileAccess.get_sha256(save_path) == sha_before, "disk save untouched during preview " + p)

	lp.set_preview_hour(3.25)
	_check(is_equal_approx(lp.effective_render_hour(session.solar_hour), 3.25), "custom hour visual render active")
	_check(is_equal_approx(session.solar_hour, real_hour_before), "session.solar_hour untouched on custom preview hour")
	lp.clear_preview()
	_check(is_equal_approx(lp.effective_render_hour(session.solar_hour), real_hour_before), "clearing preview returns exact real solar_hour")
	_check(FileAccess.get_sha256(save_path) == sha_before, "disk save remains byte-identical after full preview cycle")


func _test_phenomenon_suppression_during_preview() -> void:
	var wm = WeatherModel.new()
	var nature: Node3D = ValleyNatureScript.new()
	var lp = LightingPreview.new()

	# Find a deterministic meteor_shower night
	var target_dk: int = -1
	for dk in range(21000, 21100):
		var pl: Dictionary = wm.get_day_plan(dk, "north", 424242, 7)
		if bool(pl["has_meteor_shower"]):
			target_dk = dk
			break
	_check(target_dk > 0, "found deterministic phenomenon day for preview suppression check")
	if target_dk > 0:
		# Without preview: phenomenon active
		nature.apply_deterministic_weather(target_dk, 79200, "north", 424242, 7, lp.should_suppress_phenomena())
		_check(nature.current_phenomenon == "meteor_shower", "phenomenon active when lighting preview inactive")

		# With preview active: phenomenon suppressed in nature visuals
		lp.set_preview_preset("night")
		nature.apply_deterministic_weather(target_dk, 79200, "north", 424242, 7, lp.should_suppress_phenomena())
		_check(nature.current_phenomenon == "" and nature.current_phenomenon_label == "", "phenomenon suppressed while lighting preview active")

		# Clearing preview restores phenomenon cleanly
		lp.clear_preview()
		nature.apply_deterministic_weather(target_dk, 79200, "north", 424242, 7, lp.should_suppress_phenomena())
		_check(nature.current_phenomenon == "meteor_shower", "phenomenon restored after clearing lighting preview")

	if is_instance_valid(nature.fauna):
		nature.fauna.free()
	if is_instance_valid(nature.call_player):
		nature.call_player.free()
	nature.free()


func _cleanup_dir_recursive(path: String) -> void:
	var abs_path: String = ProjectSettings.globalize_path(path)
	if not DirAccess.dir_exists_absolute(abs_path):
		return
	var dir: DirAccess = DirAccess.open(abs_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry: String = dir.get_next()
	while not entry.is_empty():
		if entry != "." and entry != "..":
			var child: String = abs_path.path_join(entry)
			if dir.current_is_dir():
				_cleanup_dir_recursive(child)
			else:
				DirAccess.remove_absolute(child)
		entry = dir.get_next()
	dir.list_dir_end()
	DirAccess.remove_absolute(abs_path)
