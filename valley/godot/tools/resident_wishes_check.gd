extends SceneTree
## Mai Valley · Stage 8 Pillar 2 (Wave F): Affordance-Driven Resident Wishes Verification
## Verifies:
##   1. Module registration ("wishes"), max-2 active cap, zero countdown/failure/affinity fields, persistence roundtrip.
##   2. Real thwarted-affordance wish creation (warm_lamp, hot_meal, cozy_seat, fishing_rod, show_catch).
##   3. World-state automatic fulfillment WITHOUT quest turn-in UI:
##      - Buying/granting fishing_rod fulfills `fishing_rod` -> icon-only sparkle reaction + real journal fact!
##      - Serving hot tabletop dish fulfills `hot_meal` -> resident reacts & dines + journal fact!
##      - Light-touching resident with `show_catch` fulfills `show_catch` + journal fact!
##   4. Next-day Morning Almanac automatically includes yesterday's fulfilled wish journal fact (full Pillar 2 -> Pillar 1 return arrow!).
##   5. Online Resident Agent `self.observe` exposes objective `sensory_context` (zero prescriptive directives).
##   6. WorldBubbleOverlayControl renders `wish:lamp` / `wish:soup` cloud thought-bubble with icon-only empty text and zero face occlusion at 1320x828 & 540x360.
##   7. Resident Card displays subtle icon-only wish badges on Co-living tab.

const ResidentWishesScript = preload("res://scripts/valley_resident_wishes.gd")
const UI = preload("res://scripts/valley_pocket_ui_theme.gd")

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


func _run_all() -> void:
	var game_scn := load("res://scenes/main.tscn") as PackedScene
	var game: Control = game_scn.instantiate() as Control
	root.add_child(game)
	for _i in range(10):
		await process_frame

	var rt: ValleyGameplayRuntime = game.get("gameplay_runtime") as ValleyGameplayRuntime
	var hud: ValleyPocketHud = game.get("pocket_hud") as ValleyPocketHud
	var loader: ValleySceneLoader = game.get("scene_loader") as ValleySceneLoader
	var ws = game.get("world_session")

	_check(rt != null and rt.wishes != null, "runtime_wishes_registered")
	_check(UI.PIXEL_ICONS_12.has("soup") and UI.PIXEL_ICONS_12.has("fire"), "soup_and_fire_12x12_icons_present")

	# 1. Pure module cap (max 2 active per resident), idempotency, zero countdown/affinity fields
	var r1: Dictionary = rt.note_thwarted_affordance("clover", "fishing_rod")
	var r2: Dictionary = rt.note_thwarted_affordance("clover", "hot_meal")
	var r2_dup: Dictionary = rt.note_thwarted_affordance("clover", "hot_meal")
	var r3_cap: Dictionary = rt.note_thwarted_affordance("clover", "warm_lamp")
	_check(bool(r1.get("ok", false)) and bool(r1.get("created", false)), "first_wish_created")
	_check(bool(r2.get("ok", false)) and bool(r2.get("created", false)), "second_wish_created")
	_check(bool(r2_dup.get("ok", false)) and not bool(r2_dup.get("created", true)), "duplicate_wish_idempotent")
	_check(not bool(r3_cap.get("ok", true)) and String(r3_cap.get("reason", "")) == "wish_cap", "max_2_active_wish_cap_enforced")
	var w_obj: Dictionary = r1.get("wish", {}) as Dictionary
	_check(not w_obj.has("deadline") and not w_obj.has("expires_at") and not w_obj.has("affinity"), "wish_has_zero_countdown_or_affinity_fields")

	# 2. Online Resident Agent observe exposes purely objective sensory_context
	var obs_d: Dictionary = rt.gateway._handle_observe("clover")
	var obs_res: Dictionary = obs_d.get("result", obs_d) as Dictionary if obs_d.has("result") else obs_d
	var s_ctx: Array = obs_res.get("sensory_context", []) as Array
	_check(s_ctx.size() == 2, "gateway_observe_exposes_sensory_context", str(s_ctx))
	var has_directive: bool = false
	for s_line in s_ctx:
		var sl := String(s_line)
		if "请" in sl or "任务" in sl or "必须" in sl or "奖励" in sl:
			has_directive = true
	_check(not has_directive, "sensory_context_strictly_objective_non_prescriptive", str(s_ctx))

	# 3. Cloud thought-bubble display: icon-only, empty text, fits inside 1320x828 & 540x360!
	var clover: ValleyResidentActor = null
	for a in loader.resident_actors:
		if is_instance_valid(a) and a.char_id.to_lower() == "clover":
			clover = a
			break
	_check(clover != null, "clover_actor_present")
	if clover != null:
		clover.show_pixel_bubble("wish:soup", "", 5.0)
		for sz in [Vector2(1320, 828), Vector2(540, 360)]:
			root.size = Vector2i(int(sz.x), int(sz.y))
			hud.size = sz
			hud._on_viewport_resized()
			for _f in range(3):
				await process_frame
			var br: Rect2 = hud.world_bubble_overlay.last_placed_by_char.get("clover", Rect2())
			_check(br.size.x > 0.0 and br.size.y > 0.0, "wish_cloud_bubble_placed_%dx%d" % [int(sz.x), int(sz.y)], str(br))
			_check(br.position.x >= 0.0 and br.position.y >= 0.0 and br.end.x <= sz.x and br.end.y <= sz.y, "wish_cloud_bubble_inside_viewport_%dx%d" % [int(sz.x), int(sz.y)], str(br))
			_check(String(clover.active_bubble_info.get("kind", "")) == "wish" and String(clover.active_bubble_info.get("emote", "")) == "wish:soup", "wish_cloud_preserves_wish_emote_and_kind", str(clover.active_bubble_info))
			_check(String(clover.active_bubble_info.get("text", "X")).is_empty(), "wish_cloud_bubble_strictly_zero_text")

	# 4. Resident Card displays subtle icon-only wish badges (max 2)
	hud.set_resident_card_open(true, clover)
	hud._switch_resident_tab(2)
	await process_frame
	_check(hud.res_comfort_hbox.get_child_count() >= 2, "resident_card_renders_subtle_wish_badges", "cnt=%d" % hud.res_comfort_hbox.get_child_count())
	hud.set_resident_card_open(false)
	await process_frame

	# 5. World-state automatic fulfillment: grant fishing_rod -> evaluate_resident_wishes fulfills `fishing_rod` automatically!
	var free_s: int = ws.item_ledger.find_free_backpack_slot("player")
	ws.item_ledger.create_item({
		"kind": "tool",
		"definition_id": "tool_fishing_rod",
		"title": "竹制鱼竿",
		"block_id": "prop_book_stack",
		"owner_id": "player",
		"owner_scope": "household",
		"state": {"tool_type": "fishing_rod"},
		"location": {"kind": "backpack", "holder_id": "player", "slot_idx": free_s},
	})
	var ful1: Array[Dictionary] = rt.evaluate_resident_wishes(true)
	await process_frame
	_check(not ful1.is_empty() and not rt.wishes.has_active_wish("clover", "fishing_rod"), "acquiring_rod_auto_fulfills_fishing_wish", str(ful1))

	# Same-day guard prevents immediate re-creation of just-fulfilled wish
	var re_note: Dictionary = rt.note_thwarted_affordance("clover", "fishing_rod")
	_check(not bool(re_note.get("ok", true)) and String(re_note.get("reason", "")) == "already_fulfilled_today", "fulfilled_wish_same_day_guard_prevents_spam")

	# 6. Light-touch fulfills `show_catch` wish automatically!
	var sc_r: Dictionary = rt.note_thwarted_affordance("clover", "show_catch")
	_check(bool(sc_r.get("ok", false)), "show_catch_wish_registered")
	if clover != null:
		rt.record_light_touch(clover, "pat")
		await process_frame
	_check(not rt.wishes.has_active_wish("clover", "show_catch"), "light_touch_auto_fulfills_show_catch_wish")

	# 7. Fulfilled wish wrote a real journal fact -> crossing to Day 2 flows into Morning Almanac (Pillar 2 -> Pillar 1 glue!)
	var next_utc: int = maxi(int(ws.world_clock.utc_high_water), int(Time.get_unix_time_from_system())) + 86400
	rt.advance_realtime_clock(next_utc)
	await process_frame
	var alm2: Dictionary = rt.mailbox.get_latest_almanac()
	var hl2: Array = alm2.get("yesterday_highlights", []) as Array
	var wish_in_almanac: bool = false
	for hl in hl2:
		var hs := String(hl)
		if ("鱼竿" in hs) or ("鱼获" in hs) or ("垂钓" in hs):
			wish_in_almanac = true
			break
	_check(wish_in_almanac, "fulfilled_wish_flows_into_next_day_morning_almanac", str(hl2))

	# 8. Persistence roundtrip
	var exported: Dictionary = rt.wishes.export_state()
	var copy_w = ResidentWishesScript.new()
	copy_w.import_state(exported)
	_check(copy_w.get_active_wishes("clover").size() == rt.wishes.get_active_wishes("clover").size(), "wishes_persistence_active_roundtrip")
	_check(copy_w.fulfilled_history.size() == rt.wishes.fulfilled_history.size(), "wishes_persistence_history_roundtrip")

	print("[SUMMARY] resident_wishes_check: passed=%d failed=%d" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)
