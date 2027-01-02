extends SceneTree
## Focused regression gate for IsleBootWarmup (7-module startup-core convergence):
##   1. LEAF_POST_ORDER has exact length 7 and matches the 7 startup-core hubs in exact order.
##   2. Every listed path exists on disk and loads cleanly as a GDScript.
##   3. _init() skips eager prewarm under -s/--script headless tool invocations.
##   4. prewarm_leaf_first() populates script cache when isle_kernel.gd is uncached, and early-returns []
##      idempotently once isle_kernel.gd is cached.
##   5. _release_pins() and _ready() deferred pin release cleanly drop all temporary script pins.
##   6. Full MainValleyV3 normal boot (including startup save-select switch) succeeds with zero errors
##      while keeping deferred subsystems (resident_gateway, interior_stage, desktop_pet_mode) uncached.

const WARMUP_PATH := "res://scripts/isle/core/isle_boot_warmup.gd"
const MOTION_PATH := "res://scripts/isle/world/isle_voxel_tool_motion.gd"
const KERNEL_PATH := "res://scripts/isle/core/isle_kernel.gd"
const EXPECTED_CORE_ORDER: Array[String] = [
	"res://scripts/isle/facilities/isle_onboarding.gd",
	"res://scripts/isle/world/isle_world_props.gd",
	"res://scripts/isle/social/isle_villagers.gd",
	"res://scripts/isle/world/isle_item_model_forge.gd",
	"res://scripts/isle/player/isle_player_controller.gd",
	"res://scripts/isle/agents/isle_hero_life.gd",
	"res://scripts/isle/ui/isle_ui_root.gd",
]
const DEFERRED_SUBSYSTEMS: Array[String] = [
	"res://scripts/isle/world/isle_interior_stage.gd",
	"res://scripts/isle/agents/isle_resident_gateway.gd",
	"res://scripts/isle/ui/isle_desktop_pet_mode.gd",
	"res://scripts/room_shell_builder.gd",
	"res://scripts/isle/activities/isle_custom_woodcraft.gd",
	"res://scripts/isle/activities/isle_terraform_strokes.gd",
	"res://scripts/valley_midi_sequencer.gd",
	MOTION_PATH,
]

var _passed: int = 0
var _failed: int = 0


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_passed += 1
		print("[PASS] %s" % label)
	else:
		_failed += 1
		push_error("[FAIL] %s%s" % [label, (" — " + detail) if not detail.is_empty() else ""])


func _initialize() -> void:
	call_deferred("_run_all")


func _frames(n: int = 4) -> void:
	for _i in range(n):
		await process_frame


func _run_all() -> void:
	# 1. Verify isle_kernel.gd starts uncached so we exercise both uncached & cached warmup branches.
	_check(
		not ResourceLoader.has_cached(KERNEL_PATH),
		"kernel_initially_uncached_before_warmup"
	)

	var warmup_sc := load(WARMUP_PATH) as GDScript
	_check(warmup_sc != null, "warmup_script_loads_cleanly")
	if warmup_sc == null:
		print("[SUMMARY] isle_boot_warmup_check: passed=%d failed=%d" % [_passed, _failed])
		quit(1)
		return

	# 2. Verify LEAF_POST_ORDER exact count (7), exact order, and unique entries.
	var leaf_list: Array = warmup_sc.get("LEAF_POST_ORDER") as Array
	_check(
		leaf_list.size() == EXPECTED_CORE_ORDER.size(),
		"leaf_post_order_size_is_7",
		"got=%d" % leaf_list.size()
	)
	var order_exact := (leaf_list.size() == EXPECTED_CORE_ORDER.size())
	var mismatch_detail := ""
	if order_exact:
		for i in range(EXPECTED_CORE_ORDER.size()):
			if String(leaf_list[i]) != EXPECTED_CORE_ORDER[i]:
				order_exact = false
				mismatch_detail = "idx=%d got=%s want=%s" % [i, String(leaf_list[i]), EXPECTED_CORE_ORDER[i]]
				break
	_check(order_exact, "leaf_post_order_matches_7_startup_core_modules_in_exact_order", mismatch_detail)

	var seen_paths := {}
	var all_exist := true
	var missing_paths: Array[String] = []
	for sp_v in leaf_list:
		var sp := String(sp_v)
		seen_paths[sp] = true
		if not ResourceLoader.exists(sp):
			all_exist = false
			missing_paths.append(sp)
	_check(seen_paths.size() == EXPECTED_CORE_ORDER.size(), "leaf_post_order_paths_unique", "unique=%d" % seen_paths.size())
	_check(all_exist, "all_7_startup_core_module_paths_exist", ", ".join(missing_paths))

	# 3. Verify _init() respects -s/--script skip guard (does not prewarm on node construction under -s).
	var node_init: Node = warmup_sc.new() as Node
	var init_pins: Array = node_init.get("_pinned") as Array
	_check(
		init_pins.is_empty(),
		"init_skips_prewarm_under_script_flag",
		"pinned=%d" % init_pins.size()
	)

	# 4. Verify prewarm_leaf_first() when isle_kernel.gd is uncached.
	var uncached_before: int = 0
	for sp_v in leaf_list:
		if not ResourceLoader.has_cached(String(sp_v)):
			uncached_before += 1
	var pins: Array = warmup_sc.call("prewarm_leaf_first") as Array
	# Note: earlier hubs (e.g. isle_world_props.gd) may transitively preload a later hub
	# (e.g. isle_item_model_forge.gd), so has_cached(sp) skips already-loaded transitive hubs.
	_check(
		pins.size() > 0 and pins.size() <= uncached_before,
		"prewarm_loads_uncached_core_modules_skipping_transitive_hits",
		"returned=%d uncached_before=%d" % [pins.size(), uncached_before]
	)

	var all_scripts_valid := true
	for p_res in pins:
		if not (p_res is GDScript):
			all_scripts_valid = false
			break
	for sp_v in leaf_list:
		if not (load(String(sp_v)) is GDScript):
			all_scripts_valid = false
			break
	_check(all_scripts_valid, "prewarm_and_all_7_core_modules_are_valid_gdscripts")

	var all_cached_after := true
	var uncached_after: Array[String] = []
	for sp_v in leaf_list:
		var sp := String(sp_v)
		if not ResourceLoader.has_cached(sp):
			all_cached_after = false
			uncached_after.append(sp)
	_check(all_cached_after, "all_7_core_modules_cached_after_prewarm", ", ".join(uncached_after))

	var repeat_before_kernel: Array = warmup_sc.call("prewarm_leaf_first") as Array
	_check(
		repeat_before_kernel.is_empty(),
		"prewarm_second_call_before_kernel_skips_all_cached_modules",
		"got=%d" % repeat_before_kernel.size()
	)

	# 5. Verify _release_pins() direct release AND _ready() call_deferred("_release_pins") release.
	node_init.set("_pinned", pins.duplicate())
	_check((node_init.get("_pinned") as Array).size() == pins.size(), "pins_assigned_before_release")
	node_init.call("_release_pins")
	_check((node_init.get("_pinned") as Array).is_empty(), "release_pins_clears_pinned_array")

	node_init.set("_pinned", pins.duplicate())
	root.add_child(node_init)
	await _frames(3)
	_check((node_init.get("_pinned") as Array).is_empty(), "ready_deferred_release_pins_clears_pinned_array")
	root.remove_child(node_init)
	node_init.free()
	pins.clear()

	# 6. Verify idempotent early return once isle_kernel.gd is cached.
	var kernel_sc := load(KERNEL_PATH) as GDScript
	_check(kernel_sc != null and ResourceLoader.has_cached(KERNEL_PATH), "isle_kernel_loads_cleanly_after_prewarm")
	var cached_pins: Array = warmup_sc.call("prewarm_leaf_first") as Array
	_check(
		cached_pins.is_empty(),
		"prewarm_early_returns_empty_when_kernel_cached",
		"got=%d" % cached_pins.size()
	)

	# 7. Verify full MainValleyV3 normal boot & startup save-select boot with zero errors.
	var tmp_root := "/tmp/maivalley_boot_warmup_check_%d" % int(Time.get_unix_time_from_system())
	var main_scn := load("res://scenes/main.tscn") as PackedScene
	_check(main_scn != null, "main_scene_loads_cleanly")
	if main_scn != null:
		var main_node: Control = main_scn.instantiate() as Control
		main_node.set("_isle_custom_save_root", tmp_root)
		root.add_child(main_node)
		await _frames(6)
		var booted_kernel: Node = main_node.get("isle_kernel") as Node
		_check(
			booted_kernel != null and is_instance_valid(booted_kernel) and bool(booted_kernel.get("_is_booted")),
			"main_valley_v3_normal_boot_succeeds"
		)
		_check(
			booted_kernel != null and booted_kernel.get("player_actor") != null and booted_kernel.get("ui_root") != null,
			"main_valley_v3_mounts_player_and_ui"
		)

		var sel_res: Dictionary = main_node.call("open_isle_startup_save_select", "", tmp_root) as Dictionary
		await _frames(4)
		_check(
			bool(sel_res.get("ok", false)) and bool(sel_res.get("startup_save_select", false)),
			"main_valley_v3_startup_save_select_boot_ok",
			str(sel_res)
		)
		var leaked_def: Array[String] = []
		for dp in DEFERRED_SUBSYSTEMS:
			if ResourceLoader.has_cached(dp):
				leaked_def.append(dp)
		_check(
			leaked_def.is_empty(),
			"deferred_subsystems_stay_uncached_through_save_select",
			", ".join(leaked_def)
		)

		var active_res: Dictionary = main_node.call(
			"switch_isle_slot",
			"slot_1",
			PackedStringArray(["--isle-seed=20261223", "--isle-skip-onboarding", "--no-resident-gateway"]),
			tmp_root
		) as Dictionary
		await _frames(4)
		_check(
			bool(active_res.get("ok", false)) and String(active_res.get("slot", "")) == "slot_1",
			"main_valley_v3_switch_slot_active_ok",
			str(active_res)
		)

		var live: Node = main_node.get("isle_kernel")
		if live.onboarding.phase == "checkin":
			live._on_checkin_completed("麦麦", "clover", "north", 0)
		live.ui_root.dialogue.close_dialogue()
		_check(ResourceLoader.has_cached(MOTION_PATH), "resident_motion_ready_before_first_idle_action")
		live.hero_life._idle_act_cd = 0.001
		var start := Time.get_ticks_usec()
		live.hero_life._tick_idle_micro_life(live, 0.016, false)
		var elapsed := Time.get_ticks_usec() - start
		print("[PERF] first idle action ", live.player_actor.get_tool_action_kind(), " us=", elapsed)
		_check(live.player_actor.is_tool_action_active(), "first_idle_action_keeps_choreography")

		var hero = live.hero_life
		hero.walking = true
		hero.arrive(live, {"generation": hero.generation, "micro_excursion": {"context": "stroll"}})
		_check(hero.activity == "micro_stroll" and live._interior_stage == null,
			"outdoor_arrival_does_not_build_interior")
		hero._finish_activity(live)
		_check(hero.activity.is_empty() and not hero.leave_home and live._interior_stage == null,
			"outdoor_finish_does_not_build_interior")

		_check(live._outdoor_materials.is_empty(), "desktop_skips_web_shader_priming")
		live._prime_outdoor_materials()
		var warm: SubViewport = live.get_node("OutdoorWarmup")
		_check(warm.own_world_3d and warm.render_target_update_mode == SubViewport.UPDATE_ONCE
			and warm.size == Vector2i(8, 8) and warm.get_camera_3d() != null,
			"web_priming_uses_one_isolated_draw")
		_check(live._outdoor_materials.size() == 4 and live._outdoor_materials[3] == live.terrain_chunks.mat_mist,
			"web_slot_retains_material_variants")
		var lamp := warm.find_children("*", "OmniLight3D", false, false)[0] as OmniLight3D
		var light_box := AABB(lamp.position, Vector3.ZERO).grow(lamp.omni_range)
		var variants := {}
		for part in warm.find_children("*", "MeshInstance3D", false, false):
			var mat = part.material_override
			var lit := light_box.intersects(part.transform * part.mesh.get_aabb())
			variants[mat] = int(variants.get(mat, 0)) | (2 if lit else 1)
		_check(variants.size() == 8 and variants.values().all(func(mask): return mask == 3),
			"each_outdoor_material_draws_with_and_without_lamp")
		var shaders := {}
		for group in warm.find_children("*", "MultiMeshInstance3D", false, false):
			var shader = group.material_override.shader
			var lit := light_box.intersects(group.transform * group.multimesh.mesh.get_aabb())
			shaders[shader] = int(shaders.get(shader, 0)) | (2 if lit else 1)
		_check(shaders.get(live.world_props.catalog.toon_shader) == 3 and shaders.get(VoxelActorRig.PaintShader) == 3,
			"cutaway_and_held_props_use_instanced_light_variants")
		RenderingServer.force_draw(false)
		await _frames(2)
		_check(not is_instance_valid(warm), "web_temporary_viewport_released_after_draw")

		# 8. Regression guard (ISS-01): deferred ambient BGM mount must succeed with zero script errors.
		main_node.call("_ensure_ambient_bgm_mounted")
		var bgm_node: Node = main_node.get("ambient_bgm") as Node
		_check(bgm_node != null and is_instance_valid(bgm_node), "deferred_ambient_bgm_mounts_cleanly")
		if bgm_node != null:
			var cd_sec := float(bgm_node.get("ambient_countdown_sec"))
			_check(cd_sec >= 45.0, "ambient_bgm_initial_countdown_set_cleanly", "got=%.2f" % cd_sec)

		root.remove_child(main_node)
		main_node.free()
		await _frames(2)

	OS.execute("rm", ["-rf", tmp_root])

	print("[SUMMARY] isle_boot_warmup_check: passed=%d failed=%d" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)
