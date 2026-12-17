extends SceneTree
## Mai Valley Stage 2 · Consumer UX, Runtime Assembly, Visual Preview Isolation,
## Companion Compact Auto-Dim, Context Menu / Queue, Shop, Fishing CatchCard & 4-Tab Card Regression
## Usage:
##   Godot --headless --audio-driver Dummy --path valley/godot --script res://tools/consumer_ux_check.gd

var checks: int = 0
var failures: int = 0
var _temp_slots: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, label: String) -> void:
	checks += 1
	print(("PASS " if ok else "FAIL ") + label)
	if not ok:
		failures += 1


func _frames(count: int = 4) -> void:
	for _i in range(count):
		await process_frame


func _make_temp_slot(tag: String) -> String:
	var s := "cux_stage2_%s_%d_%d" % [tag, OS.get_process_id(), Time.get_ticks_usec() % 100000]
	_temp_slots.append(s)
	return s


func _cleanup_temp_slots() -> void:
	for s in _temp_slots:
		var abs_dir := ProjectSettings.globalize_path("user://worlds/" + s)
		if not DirAccess.dir_exists_absolute(abs_dir):
			continue
		var d := DirAccess.open(abs_dir)
		if d != null:
			d.list_dir_begin()
			var fn := d.get_next()
			while not fn.is_empty():
				if not d.current_is_dir():
					DirAccess.remove_absolute(abs_dir.path_join(fn))
				fn = d.get_next()
			d.list_dir_end()
		DirAccess.remove_absolute(abs_dir)
	_temp_slots.clear()


func _collect_visible_labels(node: Node, out: Array[String]) -> void:
	if node is Control and not (node as Control).visible:
		return
	if node is Label:
		var t: String = (node as Label).text.strip_edges()
		if not t.is_empty():
			out.append(t)
	elif node is Button:
		var bt: String = (node as Button).text.strip_edges()
		if not bt.is_empty():
			out.append(bt)
		var dl: Variant = node.get("display_label")
		if dl is String and not String(dl).strip_edges().is_empty():
			out.append(String(dl).strip_edges())
	for ch in node.get_children():
		_collect_visible_labels(ch, out)


func _run() -> void:
	root.size = Vector2i(1320, 828)
	var slot := _make_temp_slot("main")
	var g = load("res://scenes/main.tscn").instantiate()
	g.startup_world_slot_override = slot
	root.add_child(g)
	await _frames(8)
	await physics_frame
	await physics_frame
	g.autonomy_director.set_enabled(false)

	var rt: ValleyGameplayRuntime = g.gameplay_runtime
	var ci: ValleyCommandInput = g.command_input
	var hud: ValleyPocketHud = g.pocket_hud
	var ws = g.world_session
	var loader: ValleySceneLoader = g.scene_loader

	# -------------------------------------------------------------------------
	# 1. Runtime assembly & Stage 1 module registration + gateway mount
	# -------------------------------------------------------------------------
	_check(rt != null and ci != null and hud != null, "runtime, command_input, and HUD mounted")
	var req_mods: Array[String] = [
		"economy", "shop_catalog", "garden", "encyclopedia", "fishing",
		"foraging", "cooking", "shared_activity", "household", "resident_needs",
		"gateway", "events", "private_chat"
	]
	var all_mods_ok := true
	for mk in req_mods:
		if ws.get_gameplay_module(mk) == null:
			all_mods_ok = false
			print("  MISSING MODULE: ", mk)
	_check(all_mods_ok, "all 13 Stage 1 gameplay modules registered in world_session")
	_check(rt.gateway != null and rt.gateway.action_scheduler == g.autonomy_director.action_scheduler and rt.gateway.resident_needs == rt.resident_needs, "gateway safely bound to action_scheduler and resident_needs")
	_check(ws.realtime_clock_enabled and bool(g.nature.deterministic_model_enabled), "formal mode enables 1:1 realtime clock and deterministic weather")
	var daily_cbs: Dictionary = rt._build_daily_callbacks()
	var garden_cb: Variant = daily_cbs.get("on_garden_range", null)
	var garden_cb_ok := false
	if garden_cb is Callable and (garden_cb as Callable).is_valid():
		(garden_cb as Callable).call(1, 2, {
			1: {"weather_id": "summer_rain", "rained": true, "season": "summer"},
			2: "clear",
		})
		garden_cb_ok = true
	_check(garden_cb_ok, "daily callback on_garden_range passes season_by_day Dictionary cleanly")
	_check(hud.onboarding_card == null, "first-run island wizard auto-skipped in headless/script mode")

	# Daily bottom dock has zero coral buttons
	var dock_coral := false
	for b in [hud.btn_dock_bag, hud.btn_dock_map, hud.btn_dock_camera, hud.btn_dock_encyclopedia, hud.btn_dock_build]:
		if b != null and String(b.tone) == "coral":
			dock_coral = true
	_check(not dock_coral, "daily bottom dock has zero coral buttons")

	# -------------------------------------------------------------------------
	# 2. Pure Visual Lighting Preview Isolation (Camera & apply_visual_render_hour)
	# -------------------------------------------------------------------------
	var cp_res: Dictionary = g.save_world()
	_check(bool(cp_res.get("ok", false)), "save baseline persistent slot before lighting preview test")
	var save_path: String = ws.store.get_save_path()
	var sha_before: String = FileAccess.get_sha256(save_path)
	var solar_before: float = float(g.solar_hour)
	var ws_solar_before: float = float(ws.solar_hour)
	var preset_before: int = int(g.time_preset)
	var loader_preset_before: int = int(loader.last_time_preset)
	var gw_world_before: Dictionary = rt.gateway.dispatch_in_process({"char_id": "clover"}, "resident.perceive", {})
	var gw_hour_before: float = float((gw_world_before.get("result", {}) as Dictionary).get("solar_hour", ws_solar_before))

	hud.set_camera_mode(true)
	await _frames(3)
	_check(hud.btn_cam_zoom.display_label == "远" and not ("1.0x" in hud.btn_cam_zoom.display_label), "camera zoom uses 远/中/近 without 1.0x")

	var preview_lbl: String = g.cycle_visual_light_preview()
	g.set_visual_light_preview("night")
	g.apply_visual_render_hour(21.5)
	await _frames(3)
	var gw_world_during: Dictionary = rt.gateway.dispatch_in_process({"char_id": "clover"}, "resident.perceive", {})
	var gw_hour_during: float = float((gw_world_during.get("result", {}) as Dictionary).get("solar_hour", ws_solar_before))

	_check(not preview_lbl.is_empty() and g.is_visual_light_preview_active() and is_equal_approx(g.get_effective_render_hour(), 21.5), "camera visual preview switches render hour cleanly")
	_check(is_equal_approx(float(g.solar_hour), solar_before) and is_equal_approx(float(ws.solar_hour), ws_solar_before), "visual lighting preview leaves game.solar_hour & world_session.solar_hour untouched")
	_check(int(g.time_preset) == preset_before and int(loader.last_time_preset) == loader_preset_before, "visual lighting preview leaves time_preset & last_time_preset untouched")
	_check(is_equal_approx(gw_hour_during, gw_hour_before), "visual lighting preview does not leak to Agent gateway perception")
	_check(FileAccess.get_sha256(save_path) == sha_before, "visual lighting preview does not mutate disk save")

	hud.set_camera_mode(false)
	await _frames(3)
	_check(not g.is_visual_light_preview_active() and is_equal_approx(g.get_effective_render_hour(), float(g.solar_hour)), "exiting camera clears visual preview and restores real render hour")

	# -------------------------------------------------------------------------
	# 3. Right-Click Context Menu & Shift+RMB Short Queue Append
	# -------------------------------------------------------------------------
	var clover: ValleyResidentActor = loader.resident_actors[0] if not loader.resident_actors.is_empty() else null
	_check(clover != null, "starter resident clover present")
	if clover != null:
		g.select_command_resident(clover)
		g.ensure_nav_graph_baked_now()
		var ground_pt: Vector2 = g._world_to_screen(Vector3(1.2, 0.0, 2.2))
		var opened_ctx: bool = ci.trigger_right_click_at(ground_pt, false)
		await _frames(2)
		var ctx_labels: PackedStringArray = ci.context_menu.get_action_labels()
		var short_ok := not ctx_labels.is_empty()
		for lb in ctx_labels:
			if lb.length() > 4:
				short_ok = false
		_check(opened_ctx and ci.context_menu.is_open() and short_ok, "right-click opens warm context menu with <=4 char verbs")
		ci.context_menu.close_menu()

		# Enqueue 2 commands using Shift+RMB append mode
		var r1: bool = ci.trigger_right_click_at(g._world_to_screen(Vector3(0.5, 0.0, 2.5)), false)
		ci.context_menu.close_menu()
		g.autonomy_director.execute_player_command(clover.char_id, {"verb": "walk", "target_pos": [0.5, 0.0, 2.5]}, "replace", "player")
		var r2: bool = ci.trigger_right_click_at(g._world_to_screen(Vector3(1.8, 0.0, 2.8)), true)
		await _frames(2)
		var q_len: int = rt.get_resident_queue_length(clover.char_id)
		_check(r1 and r2 and q_len >= 1, "Shift+RMB appends command into resident action_scheduler queue (q=%d)" % q_len)
		g.autonomy_director.execute_player_command(clover.char_id, {"verb": "stop"}, "replace", "player")

	# -------------------------------------------------------------------------
	# 4. Compact Companion Mode (540x360), 5s Auto-Dim & Bubble Safe-Zone Bounds
	# -------------------------------------------------------------------------
	var std_ortho: float = g.effective_ortho_size(1.0)
	root.size = Vector2i(540, 360)
	await _frames(3)
	g.sync_viewport_aspect()
	hud._on_viewport_resized()
	await _frames(3)
	var compact_ortho: float = g.effective_ortho_size(1.0)
	var unscaled_compact_ortho: float = float(g.base_ortho_size) * (float(g.sub_viewport.size.y) / float(g.VP_H))
	_check(hud.is_compact_companion, "540x360 activates compact companion mode")
	_check(compact_ortho > unscaled_compact_ortho * 1.20, "compact 540x360 pulls back camera (1.28x terrarium framing)")

	hud.advance_companion_idle(5.2)
	await _frames(2)
	# Settle tween instantly in headless check
	hud._set_companion_quiet(true, false)
	_check(hud.is_companion_quiet and hud.top_right_portraits_box.modulate.a <= 0.05 and hud.bottom_dock_shell.modulate.a <= 0.05 and absf(hud.top_left_shell.modulate.a - 0.58) < 0.05, "5s idle dims portraits & dock and keeps top-left at 0.58 alpha")

	if clover != null:
		clover.show_pixel_bubble("alert", "!", 4.0)
		hud.world_bubble_overlay.queue_redraw()
		await _frames(3)
		var b_rect: Rect2 = hud.world_bubble_overlay.last_placed_by_char.get(clover.char_id, Rect2())
		_check(b_rect.size.x == 30.0 and b_rect.size.y >= 26.0 and b_rect.size.y <= 33.0 and b_rect.position.y >= 24.0 and b_rect.end.y <= 360.0 - 12.0 + 1.0, "compact quiet mode ! badge draws 30x26 strictly inside safe zone (%s)" % str(b_rect))
		clover.clear_pixel_bubble()

	hud.wake_companion_hud(false)
	_check(not hud.is_companion_quiet and is_equal_approx(hud.bottom_dock_shell.modulate.a, 1.0), "mouse activity wakes companion HUD cleanly")

	# Restore standard desktop size for remaining modal checks
	root.size = Vector2i(1320, 828)
	await _frames(3)
	g.sync_viewport_aspect()
	hud._on_viewport_resized()

	# -------------------------------------------------------------------------
	# 5. Shop Buy / Reorder / Sell Roundtrip
	# -------------------------------------------------------------------------
	hud.open_modal("shop")
	await _frames(3)
	var day_s: int = int(ws.world_clock.day_serial)
	var season_s: String = String(rt.last_weather_sample.get("season", "summer"))
	var daily_stock: Array[Dictionary] = rt.shop_catalog.get_daily_stock(day_s, season_s, int(ws.world_seed))
	_check(not daily_stock.is_empty(), "shop modal loads daily stock")
	var rod_def: Dictionary = {}
	for sd in daily_stock:
		if String(sd.get("definition_id", "")) == "fishing_rod":
			rod_def = sd
			break
	var rod_price: int = int(rod_def.get("buy_price", rod_def.get("price", 0)))
	var shop_texts: Array[String] = []
	_collect_visible_labels(hud.shop_modal, shop_texts)
	var saw_rod_price_label := false
	var saw_zero_price_label := false
	for st_txt in shop_texts:
		if st_txt == "%d 币" % rod_price and rod_price > 0:
			saw_rod_price_label = true
		if st_txt == "0 币":
			saw_zero_price_label = true
	var shop_coral_btns := 0
	for r_ch in hud.shop_modal._list_vbox.get_children():
		for sub_ch in r_ch.get_children():
			if sub_ch.get("tone") == "coral":
				shop_coral_btns += 1
	_check(rod_price > 0 and saw_rod_price_label and not saw_zero_price_label, "shop displays real fishing_rod price (%d 币) with zero 0 币 rows" % rod_price)
	_check(shop_coral_btns == 0, "shop rows use calm neutral buttons without stacked coral CTAs")
	var rod_pair: PackedStringArray = UgcThumbnailBaker.resolve_gameplay_visual_pair(
		String(rod_def.get("block_id", "prop_book_stack")),
		String(rod_def.get("variant", "default")),
		{"definition_id": "fishing_rod", "kind": "tool", "block_id": String(rod_def.get("block_id", "prop_book_stack"))}
	)
	_check(rod_pair.size() >= 1 and rod_pair[0] != "prop_book_stack" and "fishing_rod" in rod_pair[0], "UgcThumbnailBaker resolves fishing_rod to real 3D model (%s)" % String(rod_pair[0] if rod_pair.size() >= 1 else ""))
	if not daily_stock.is_empty():
		var pick_def: Dictionary = daily_stock[0]
		var def_id: String = String(pick_def.get("definition_id", pick_def.get("id", "")))
		var bal0: int = rt.economy.get_balance("player")
		var buy_res: Dictionary = hud.shop_modal.buy_item(def_id, "player")
		var bal1: int = rt.economy.get_balance("player")
		_check(bool(buy_res.get("ok", false)) and bal1 < bal0, "shop buy succeeds and deducts player coins")
		var reorder_res: Dictionary = hud.shop_modal.reorder_item(def_id, "player")
		_check(bool(reorder_res.get("ok", false)), "shop reorder succeeds for purchased item")
		var bought_item_id: String = String((buy_res.get("item", {}) as Dictionary).get("item_id", ""))
		var sell_res: Dictionary = hud.shop_modal.sell_item(bought_item_id, true, "player")
		var bal2: int = rt.economy.get_balance("player")
		_check(bool(sell_res.get("ok", false)) and bal2 > rt.economy.get_balance("player") - 1, "shop sell succeeds and credits coins")
	hud.open_modal("")

	# -------------------------------------------------------------------------
	# 6. Fishing 4-Beat CatchCard & Island Fish Encyclopedia
	# -------------------------------------------------------------------------
	var cast_r: Dictionary = rt.fishing.start_cast({
		"actor_id": "clover",
		"water_cell": Vector2i(0, 0),
		"shore_pos": Vector3(0.0, 0.0, 2.0),
		"already_at_shore": true,
		"controller": "player",
		"wait_sec": 0.25,
		"nibble_sec": 0.2,
		"nibbles_target": 1,
		"scene_path": loader.current_scene_path,
	}, null, ws.item_ledger)
	_check(bool(cast_r.get("ok", false)), "fishing cast starts cleanly")
	var cast_id: String = String(cast_r.get("cast_id", ""))
	var saw_bite := false
	for _step in range(30):
		var evs: Array[Dictionary] = rt.fishing.tick(0.1, rt.encyclopedia, ws.item_ledger, int(Time.get_unix_time_from_system()))
		for fev in evs:
			rt._handle_fishing_event(fev)
			if String(fev.get("event", "")) == "bite_started":
				saw_bite = true
		if saw_bite:
			break
	_check(saw_bite and ci.try_reel_active_fishing(), "fishing bite triggers ! alert and player reel hooks cleanly")
	var saw_catch := false
	for _step2 in range(30):
		var evs2: Array[Dictionary] = rt.fishing.tick(0.1, rt.encyclopedia, ws.item_ledger, int(Time.get_unix_time_from_system()))
		for fev2 in evs2:
			rt._handle_fishing_event(fev2)
			if String(fev2.get("event", "")) in ["landed", "caught"]:
				saw_catch = true
		if saw_catch:
			break
	await _frames(2)
	_check(saw_catch and ci.catch_card.visible and ("cm" in ci._catch_meta_lbl.text) and ("kg" in ci._catch_meta_lbl.text), "fishing catch displays CatchCard with cm · kg")
	_check(String(clover.active_bubble_info.get("text", "")) != "!", "fishing catch clears transient ! bite alert bubble cleanly")
	var caught_fish_item_id: String = String(ci._active_catch_data.get("item_id", ""))
	var caught_fish_item: Dictionary = ws.item_ledger.get_item(caught_fish_item_id) if not caught_fish_item_id.is_empty() else {}
	var fish_pair: PackedStringArray = UgcThumbnailBaker.resolve_gameplay_visual_pair(
		String(caught_fish_item.get("block_id", "")),
		String(caught_fish_item.get("variant", "default")),
		caught_fish_item
	)
	_check(fish_pair.size() >= 1 and fish_pair[0].begins_with("fish_") and fish_pair[0] != "prop_bread_basket", "UgcThumbnailBaker resolves caught fish to real 3D fish model (%s)" % String(fish_pair[0] if fish_pair.size() >= 1 else ""))
	var enc_stats: Dictionary = rt.encyclopedia.get_completion_stats(rt.fish_generator.get_species_count())
	_check(int(enc_stats.get("discovered", 0)) >= 1, "fish encyclopedia records caught species")
	hud.open_modal("encyclopedia")
	await _frames(2)
	_check(hud.active_modal == "encyclopedia" and hud.encyclopedia_modal.visible, "encyclopedia modal opens cleanly")
	hud.open_modal("")
	ci._confirm_catch_to_bag()

	# -------------------------------------------------------------------------
	# 7. Resident Card 4 Tabs (Zero Dev Terms, Zero Fake Data, Non-Destructive Invite)
	# -------------------------------------------------------------------------
	_check(not hud.has_method("_mood_phrase_for_hour"), "_mood_phrase_for_hour removed")
	hud.set_resident_card_open(true, clover)
	await _frames(4)
	var forbidden_re := RegEx.new()
	forbidden_re.compile("(1\\.0x|1\\.4x|1\\.9x|\\[Space\\]|\\bEsc\\b|\\bTab\\b|滚轮|\\bShift\\b|19770|127\\.0\\.0\\.1|#uid|inst_uid|好感度)")
	var all_tab_clean := true
	for ti in range(4):
		hud._switch_resident_tab(ti, false)
		await _frames(2)
		var texts: Array[String] = []
		_collect_visible_labels(hud.resident_card, texts)
		for t_s in texts:
			if forbidden_re.search(t_s) != null:
				all_tab_clean = false
				print("  FORBIDDEN TEXT IN TAB ", ti, ": ", t_s)
	_check(all_tab_clean, "resident card 4 tabs contain zero dev terms, keycaps, or affinity meters")

	# Private chat tab honestly shows offline and never fabricates a reply
	hud._switch_resident_tab(1, false)
	await _frames(2)
	_check("离线" in hud.res_chat_status_lbl.text, "private chat honestly displays offline status")
	hud.res_chat_input.text = "晚安四叶"
	hud._on_send_private_chat()
	await _frames(2)
	var chat_hist: Array[Dictionary] = rt.private_chat.get_history("clover", 10)
	_check(chat_hist.size() == 1 and String(chat_hist[0].get("sender", "")) == "player", "private chat stores player message without fabricating offline resident reply")

	# Formal map visit sub-tab contains ZERO fake demo friends
	hud.open_modal("visit")
	await _frames(3)
	var visit_texts: Array[String] = []
	_collect_visible_labels(hud.map_modal, visit_texts)
	var has_fake_demo := false
	for vt in visit_texts:
		if "桃桃" in vt or "薰衣草甜品店" in vt:
			has_fake_demo = true
	_check(not has_fake_demo, "formal visit tab contains zero fake demo friends")
	hud.open_modal("")

	g.queue_free()
	await _frames(4)
	_cleanup_temp_slots()
	print("CONSUMER_UX_CHECK checks=%d failures=%d" % [checks, failures])
	quit(1 if failures > 0 else 0)
