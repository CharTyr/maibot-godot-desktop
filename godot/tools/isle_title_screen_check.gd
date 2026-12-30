extends SceneTree
## End-to-End Automated Verification Suite for MaiValley Scheme-B Retro Millennium Monitor Boot,
## Main Title Screen (`IsleTitleScreen`), and Dynamic All-Residents Dock Vista Staging.

const MainValleyV3Script = preload("res://scripts/main_valley_v3.gd")
const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleTitleScreenScript = preload("res://scripts/isle/ui/isle_title_screen.gd")
const Frontend = preload("res://scripts/isle/ui/isle_frontend_sfx.gd")
const Showcase = preload("res://tools/isle_frontend_sfx_export.gd")
const IsleBootAudioScript = preload("res://scripts/isle/ui/isle_boot_audio.gd")
const IsleCritterBug3DScript = preload("res://scripts/isle/world/isle_critter_bug_3d.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const IsleSaveScript = preload("res://scripts/isle/core/isle_save.gd")


class _P26AudioOrderHost extends MainValleyV3Script:
	var saw_boot: bool = false
	var sfx_muted_at_boot: bool = false
	var sfx_level_at_boot: String = ""
	var nature_muted_at_boot: bool = false

	func boot_isle_kernel(_p_args: PackedStringArray, _p_custom_save_root: String = "", _startup_ui: Node = null) -> Dictionary:
		saw_boot = true
		sfx_muted_at_boot = ValleyPocketUiTheme.sfx_muted
		sfx_level_at_boot = ValleyPocketUiTheme.sfx_volume_level
		nature_muted_at_boot = (nature != null and nature.muted)
		return {"ok": true}

var _pass: int = 0
var _fail: int = 0
var _failures: Array[String] = []
var _tmp_root: String = ""


func _assert(cond: bool, label: String, detail: Variant = "") -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		var msg := "%s (%s)" % [label, str(detail)] if not str(detail).is_empty() else label
		_failures.append(msg)
		printerr("  [FAIL] %s" % msg)


static func _rm_tree(abs_dir: String) -> void:
	if abs_dir.is_empty() or not DirAccess.dir_exists_absolute(abs_dir):
		return
	var d := DirAccess.open(abs_dir)
	if d != null:
		d.list_dir_begin()
		var fn := d.get_next()
		while not fn.is_empty():
			if fn != "." and fn != "..":
				var child := "%s/%s" % [abs_dir.trim_suffix("/"), fn]
				if d.current_is_dir():
					_rm_tree(child)
				else:
					DirAccess.remove_absolute(child)
			fn = d.get_next()
		d.list_dir_end()
	DirAccess.remove_absolute(abs_dir)


static func _count_world_roots(sub_vp: SubViewport) -> int:
	if sub_vp == null:
		return 0
	var cnt := 0
	for ch in sub_vp.get_children():
		if ch is Node3D and (String(ch.name).begins_with("IsleWorldRoot") or ch.find_child("IsleOutdoorRoot", true, false) != null):
			cnt += 1
	return cnt


func _force_draw_tree(n: Node) -> void:
	if n is CanvasItem and (n as CanvasItem).visible:
		(n as CanvasItem).queue_redraw()
	for ch in n.get_children():
		_force_draw_tree(ch)


func _audit_title_screen(tag: String, ts: Control, ui_sz: Vector2) -> Dictionary:
	ts.size = ui_sz
	ts.set("_layout_dirty", true)
	ts.call("_compute_layout")
	ts.call("_sync_reveal_overlay")
	M.truncation_audit_hits.clear()
	M.truncation_audit_tag = tag
	M.truncation_audit_enabled = true
	_force_draw_tree(ts)
	await process_frame
	await process_frame
	M.truncation_audit_enabled = false
	var hits: Array[Dictionary] = []
	for h in M.truncation_audit_hits:
		hits.append(h as Dictionary)
	M.truncation_audit_hits.clear()
	var la: Dictionary = ts.call("get_layout_audit") as Dictionary
	la["trunc_hits"] = hits
	return la


func _check_pairwise_spacing(actors: Array, min_dist: float, min_y: float = -0.22) -> Dictionary:
	var min_found := 999.0
	var all_above_water := true
	var min_y_found := 999.0
	for i in range(actors.size()):
		var ai: Node3D = actors[i] as Node3D
		if ai == null:
			all_above_water = false
			continue
		min_y_found = minf(min_y_found, ai.global_position.y)
		if ai.global_position.y < min_y:
			all_above_water = false
		for j in range(i + 1, actors.size()):
			var aj: Node3D = actors[j] as Node3D
			var d := Vector2(ai.global_position.x, ai.global_position.z).distance_to(Vector2(aj.global_position.x, aj.global_position.z))
			min_found = minf(min_found, d)
	return {"ok": min_found >= min_dist and all_above_water, "min_dist": min_found, "min_y": min_y_found, "above_water": all_above_water}


# Eight windows of relative loudness and high-frequency energy. Quantizing both
# ignores minor PCM differences such as a change to the deterministic noise seed.
static func _audio_fingerprint(pcm: PackedByteArray) -> String:
	var n := pcm.size() / 2
	var power := 0.0
	var bins: Array[float] = []
	var brightness: Array[float] = []
	for j in range(8):
		var e := 0.0
		var d := 0.0
		for i in range(j * n / 8, (j + 1) * n / 8):
			var x := float(pcm.decode_s16(i * 2))
			var dx := x - pcm.decode_s16(maxi(0, i - 1) * 2)
			e += x * x
			d += dx * dx
		bins.append(e)
		brightness.append(sqrt(d / maxf(e, 1.0)))
		power += e
	var fingerprint := PackedInt32Array()
	for j in range(8):
		var level := roundi(32.0 * sqrt(bins[j] / maxf(power, 1.0)))
		fingerprint.append(level)
		fingerprint.append(roundi(80.0 * brightness[j]) if level > 0 else 0)
	return fingerprint.to_byte_array().hex_encode()


func _check_pcm(label: String, pcm: PackedByteArray, hashes: Dictionary) -> void:
	var n := pcm.size() / 2
	var peak := 0
	var sum := 0.0
	var energy := 0.0
	for i in range(n):
		var sample := pcm.decode_s16(i * 2)
		sum += sample
		energy += sample * sample
		peak = maxi(peak, absi(sample))
	var rms := sqrt(energy / n) / 32767.0
	var h := _audio_fingerprint(pcm)
	_assert(is_finite(rms) and rms > 0.001 and peak <= 0.88 * 32767 and absf(sum / n) < 1.0, label + " RMS, peak and DC", [rms, peak, sum / n])
	_assert(pcm.decode_s16(0) == 0 and pcm.decode_s16(pcm.size() - 2) == 0, label + " silent edges")
	_assert(not hashes.has(h), label + " distinct acoustic fingerprint", hashes.get(h, ""))
	hashes[h] = label


func _check_frontend_audio() -> void:
	var hashes := {}
	var ids := ["power_on", "raster_reveal", "vista_bloom"]
	for i in range(4):
		ids.append("diag_ok_%d" % i)
	for i in range(5):
		ids.append("meter_tick_%d" % i)
	for cid in ids + Showcase.TITLE.slice(1) + Showcase.DECK:
		var wav := IsleBootAudioScript.get_cached_cue(cid) if cid in ids else Frontend.get_cached_cue(cid)
		var valid := wav != null and wav.format == AudioStreamWAV.FORMAT_16_BITS and wav.mix_rate == 44100 and not wav.stereo and wav.loop_mode == AudioStreamWAV.LOOP_DISABLED and wav.data.size() > 400
		_assert(valid, cid + " 44.1 kHz mono non-looping PCM16")
		if valid:
			_check_pcm(cid, wav.data, hashes)
	_assert(hashes.size() == 24, "12 boot variants and 12 title/deck cues")
	var mixes := {
		"boot": IsleBootAudioScript.render_boot_sequence_wav_bytes(),
		"title": Showcase.showcase(Showcase.TITLE),
		"deck": Showcase.showcase(Showcase.DECK),
	}
	_assert(mixes.boot.size() == 44 + 44100 * 4 * 2, "Exactly four seconds of boot audio")
	for label in mixes:
		var riff: PackedByteArray = mixes[label]
		var ok := (
			riff.size() > 44 and riff.slice(0, 4).get_string_from_ascii() == "RIFF"
			and riff.decode_u32(4) == riff.size() - 8 and riff.slice(8, 16).get_string_from_ascii() == "WAVEfmt "
			and riff.decode_u32(16) == 16 and riff.decode_u16(20) == 1 and riff.decode_u16(22) == 1
			and riff.decode_u32(24) == 44100 and riff.decode_u32(28) == 88200
			and riff.decode_u16(32) == 2 and riff.decode_u16(34) == 16
			and riff.slice(36, 40).get_string_from_ascii() == "data" and riff.decode_u32(40) == riff.size() - 44
		)
		_assert(ok, label + " valid RIFF/WAVE header")
		if ok:
			_check_pcm(label, riff.slice(44), hashes)


func _check_frontend_input() -> void:
	# Exercise the real player ring on the silent Dummy driver, with no world
	# transition listeners attached. Restore the normal headless guard afterwards.
	var title := IsleTitleScreenScript.new()
	title.size = Vector2(660, 414)
	root.add_child(title)
	title.open_title([], "", true)
	var ring := ValleyPocketUiTheme._sfx_ring_idx
	Frontend.play_frontend_sfx("title_depart", title)
	_assert(ValleyPocketUiTheme._sfx_ring_idx == ring, "Headless SFX guard")
	var allowed := ValleyPocketUiTheme._sfx_audio_allowed
	var muted := ValleyPocketUiTheme.sfx_muted
	var level := ValleyPocketUiTheme.sfx_volume_level
	ValleyPocketUiTheme._sfx_audio_allowed = 1
	ValleyPocketUiTheme.sfx_muted = true
	Frontend.play_frontend_sfx("title_depart", title)
	ValleyPocketUiTheme.sfx_muted = false
	ValleyPocketUiTheme.sfx_volume_level = "off"
	Frontend.play_frontend_sfx("title_depart", title)
	_assert(ValleyPocketUiTheme._sfx_ring_idx == ring, "Mute and off prevent playback")
	ValleyPocketUiTheme.sfx_volume_level = "medium"
	title.open_title([], "", false, true, true)
	_assert(title._boot_audio._players.size() == 3 and title._boot_audio._players[0].playing, "Power switch starts on forced boot")
	title.skip_boot_to_settled()
	_assert(not title._boot_audio._players[0].playing and ValleyPocketUiTheme._sfx_ring_idx == ring, "Skip stops the boot without a replacement sound")
	var motion := InputEventMouseMotion.new()
	motion.position = title._btn_primary_rect.get_center()
	title._gui_input(motion)
	motion.position = title._btn_saves_rect.get_center()
	title._gui_input(motion)
	_assert(ValleyPocketUiTheme._sfx_ring_idx == ring + 1 and ValleyPocketUiTheme._last_ui_sfx_kind == "title_hover", "Rapid key hover throttled")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = title._icon_well_rect.get_center()
	click.pressed = true
	title._gui_input(click)
	click.pressed = false
	title._gui_input(click)
	_assert(ValleyPocketUiTheme._last_ui_sfx_kind == "title_robin_chirp" and ValleyPocketUiTheme._last_ui_sfx_player.bus == &"SFX" and float(title._perch_robin.get_pose_state().get("hop_t", 0.0)) > 0.5, "Robin perch click triggers 3D hop and routes title_robin_chirp to SFX")
	title.set_overlay_covered(true)
	_assert(not title._settled_layer.visible, "Title settled layer hides cleanly when overlay_covered=true")
	title.set_overlay_covered(false)
	_assert(title._settled_layer.visible, "Title settled layer restores cleanly when overlay_covered=false")
	# P2-5: Effective reduced motion preference propagates to 3D perched Robin AND live Web matchMedia change wakes/pauses it while settled
	title._perch_robin._allow_process_in_headless_for_test = true
	title.force_reduced_motion_for_test = true
	title.open_title([], "", true)
	_assert(bool(title._perch_robin.get_pose_state().get("reduced_motion", false)) and not title._perch_robin.is_processing(), "P2-5 Effective reduced-motion preference propagates to perched Robin")
	title.force_reduced_motion_for_test = false
	title._web_rm_state_override_for_test = 1
	title.open_title([], "", true)
	_assert(bool(title._perch_robin.get_pose_state().get("reduced_motion", false)) and not title._perch_robin.is_processing(), "P2-5 Initial Web prefers-reduced-motion pauses perched Robin while settled")
	title._web_rm_state_override_for_test = 0
	title.refresh_effective_reduced_motion()
	_assert(not bool(title._perch_robin.get_pose_state().get("reduced_motion", true)) and title._perch_robin.is_processing(), "P2-5 Live Web prefers-reduced-motion OFF wakes perched Robin immediately while settled")
	title._web_rm_state_override_for_test = 1
	title._gui_input(motion)
	_assert(bool(title._perch_robin.get_pose_state().get("reduced_motion", false)) and not title._perch_robin.is_processing(), "P2-5 Pointer motion refreshes reduced-motion state live if MediaQuery changed")
	title._web_rm_state_override_for_test = -1
	title._perch_robin._allow_process_in_headless_for_test = false
	title.open_title([], "", true)
	# P2-8: Teardown 3D SubViewport & meshes on close_title(), lazily rebuild on open_title()
	title._perch_robin._allow_headless_scene_for_test = true
	title._perch_robin.ensure_scene()
	_assert(title._perch_robin.has_live_scene(), "P2-8 Perched Robin scene created when Title is open")
	title.close_title()
	_assert(not title._perch_robin.has_live_scene(), "P2-8 close_title() tears down perched Robin 3D SubViewport & meshes")
	title.open_title([], "", true)
	_assert(title._perch_robin.has_live_scene(), "P2-8 open_title() lazily rebuilds perched Robin 3D scene")
	title._perch_robin.teardown_scene()
	title._perch_robin._allow_headless_scene_for_test = false
	title._activate_hit("settings")
	_assert(ValleyPocketUiTheme._last_ui_sfx_kind == "title_panel_open", "Title panel latch")
	# P2-7 (Title Screen): Hosted primary transition MUST NOT play title_depart optimistically before host validation; rejection plays cancel
	var hosted_title := IsleTitleScreenScript.new()
	hosted_title.size = Vector2(660, 414)
	root.add_child(hosted_title)
	hosted_title.new_homestead_requested.connect(func() -> void: hosted_title.begin_transition())
	hosted_title.open_title([], "", true)
	ValleyPocketUiTheme._last_ui_sfx_kind = ""
	hosted_title._activate_hit("primary")
	_assert(hosted_title._transition_pending and ValleyPocketUiTheme._last_ui_sfx_kind != "title_depart", "P2-7 Hosted Title primary CTA defers title_depart until host validation succeeds", ValleyPocketUiTheme._last_ui_sfx_kind)
	hosted_title.finish_transition({"ok": false, "reason": "slot_missing"})
	_assert(not hosted_title._transition_pending and ValleyPocketUiTheme._last_ui_sfx_kind == "cancel", "P2-7 Rejected hosted Title transition plays cancel instead of title_depart", ValleyPocketUiTheme._last_ui_sfx_kind)
	hosted_title.queue_free()
	# Standalone Title Screen (no host transition listener) plays title_depart immediately
	title._activate_hit("primary")
	title.queue_free()
	_assert(ValleyPocketUiTheme._last_ui_sfx_kind == "title_depart" and ValleyPocketUiTheme._last_ui_sfx_player.is_inside_tree(), "Departure survives title teardown")

	var deck := IsleSaveManagerModal.new()
	deck.set_anchors_preset(Control.PRESET_TOP_LEFT)
	deck.size = Vector2(660, 414)
	root.add_child(deck)
	deck.set_anchors_preset(Control.PRESET_TOP_LEFT)
	var store := IsleSaveScript.new(_tmp_root.path_join("sound_slots"), _tmp_root.path_join("sound_recovery"))
	deck.setup(store)
	var seed_world := {
		"version": IsleSaveScript.CURRENT_VERSION,
		"world_id": "isle_sound_slot_1",
		"world_seed": 20260501,
		"modules": {
			"onboarding": {"phase": "active", "player_name": "小满", "island_name": "海风岛", "player_preset": "clover"},
			"tile_map": {"island_name": "海风岛", "hemisphere": "north", "layout_id": 0, "biome_kind": "island"},
		},
	}
	store.save_slot_atomic("slot_1", seed_world, 1, 0)
	var deck_enter_calls := [0]
	var deck_create_calls := [0]
	deck.create_new_slot_requested.connect(func() -> void:
		deck_create_calls[0] = int(deck_create_calls[0]) + 1
		deck.begin_slot_transition("cart_insert_enter")
	)
	deck.enter_slot_requested.connect(func(_sid: String) -> void:
		deck_enter_calls[0] = int(deck_enter_calls[0]) + 1
		deck.begin_slot_transition("cart_insert_enter")
	)
	deck.open_startup("slot_1", [], true)
	_assert(ValleyPocketUiTheme._last_ui_sfx_kind == "save_deck_open", "Deck open")
	_assert(deck._btn_primary_rect.has_area() and deck._btn_delete_rect.has_area() and deck._btn_export_rect.has_area(), "Occupied slot footer exposes primary, delete and export controls")
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = KEY_RIGHT
	deck._unhandled_input(key)
	_assert(ValleyPocketUiTheme._last_ui_sfx_kind == "cart_focus_empty", "Horizontal KEY_RIGHT focus on empty bay")
	_assert(not deck._btn_primary_rect.has_area() and not deck._btn_delete_rect.has_area() and not deck._btn_export_rect.has_area() and deck._btn_new_rect.has_area() and deck._hit_id_at(deck._btn_new_rect.get_center()) == "new_slot", "Empty slot footer omits delete/export/right-CTA and keeps single 新建家园 CTA")
	key.keycode = KEY_LEFT
	deck._unhandled_input(key)
	_assert(ValleyPocketUiTheme._last_ui_sfx_kind == "cart_focus_occupied", "Horizontal KEY_LEFT focus back on occupied bay")
	key.keycode = KEY_DOWN
	deck._unhandled_input(key)
	_assert(ValleyPocketUiTheme._last_ui_sfx_kind == "cart_focus_empty", "Arrow KEY_DOWN focus on empty bay")
	# P2-7: Transition rejection MUST NOT play cart_insert_enter (plays cancel instead); acceptance plays cart_insert_enter
	ValleyPocketUiTheme._last_ui_sfx_kind = ""
	key.keycode = KEY_ENTER
	deck._unhandled_input(key)
	_assert(int(deck_create_calls[0]) == 1 and ValleyPocketUiTheme._last_ui_sfx_kind != "cart_insert_enter", "P2-7 Enter on empty bay does not prematurely play cart_insert_enter before validation", ValleyPocketUiTheme._last_ui_sfx_kind)
	deck.finish_slot_transition({"ok": false, "reason": "simulated_reject"})
	_assert(ValleyPocketUiTheme._last_ui_sfx_kind == "cancel", "P2-7 Rejected empty-bay transition plays cancel instead of cart_insert_enter", ValleyPocketUiTheme._last_ui_sfx_kind)
	deck._unhandled_input(key)
	deck.finish_slot_transition({"ok": true})
	_assert(ValleyPocketUiTheme._last_ui_sfx_kind == "cart_insert_enter", "P2-7 Accepted empty-bay transition plays cart_insert_enter", ValleyPocketUiTheme._last_ui_sfx_kind)
	click.position = (deck._card_rects[0].rect as Rect2).get_center()
	click.pressed = true
	deck._gui_input(click)
	click.pressed = false
	deck._gui_input(click)
	_assert(ValleyPocketUiTheme._last_ui_sfx_kind == "cart_focus_occupied", "Mouse selects occupied cartridge")
	ValleyPocketUiTheme._last_ui_sfx_kind = ""
	deck._activate_hit("primary_cta")
	_assert(int(deck_enter_calls[0]) == 1 and ValleyPocketUiTheme._last_ui_sfx_kind != "cart_insert_enter", "P2-7 Occupied slot entry does not prematurely play cart_insert_enter")
	deck.finish_slot_transition({"ok": false, "reason": "slot_missing"})
	_assert(ValleyPocketUiTheme._last_ui_sfx_kind == "cancel", "P2-7 Rejected occupied-slot transition plays cancel")
	deck._activate_hit("primary_cta")
	deck.finish_slot_transition({"ok": true})
	_assert(ValleyPocketUiTheme._last_ui_sfx_kind == "cart_insert_enter", "P2-7 Accepted occupied-slot transition plays cart_insert_enter")
	# P1: Web async IDBFS persist defers cart_delete_eject and cart_write_seal until sync settles
	deck.simulate_web_persist_for_test = true
	deck.request_delete_selected()
	_assert(ValleyPocketUiTheme._last_ui_sfx_kind == "cart_delete_arm", "Delete arm")
	var deletion_web := deck.confirm_delete_selected()
	_assert(deletion_web.ok and deck.has_pending_web_persist() and ValleyPocketUiTheme._last_ui_sfx_kind != "cart_delete_eject", "P1 Web delete defers cart_delete_eject until IDBFS sync completes", ValleyPocketUiTheme._last_ui_sfx_kind)
	deck.resolve_web_persist_for_test(false, "quota_exceeded")
	_assert(not deck.has_pending_web_persist() and ValleyPocketUiTheme._last_ui_sfx_kind == "cancel" and deck._feedback_is_error, "P1 Failed Web delete IDBFS sync plays cancel and suppresses cart_delete_eject", ValleyPocketUiTheme._last_ui_sfx_kind)
	# Web import pending -> success & failure
	ValleyPocketUiTheme._last_ui_sfx_kind = ""
	deck._finish_import_result({"ok": true, "slot_id": "slot_1", "summary": {"player_name": "小满", "island_name": "海风岛"}}, "")
	_assert(deck.has_pending_web_persist() and ValleyPocketUiTheme._last_ui_sfx_kind != "cart_write_seal", "P1 Web import defers cart_write_seal until IDBFS sync completes", ValleyPocketUiTheme._last_ui_sfx_kind)
	deck.resolve_web_persist_for_test(false, "idbfs_err")
	_assert(ValleyPocketUiTheme._last_ui_sfx_kind == "cancel" and deck._feedback_is_error, "P1 Failed Web import IDBFS sync plays cancel and suppresses cart_write_seal", ValleyPocketUiTheme._last_ui_sfx_kind)
	deck._finish_import_result({"ok": true, "slot_id": "slot_1", "summary": {"player_name": "小满", "island_name": "海风岛"}}, "")
	deck.resolve_web_persist_for_test(true)
	_assert(ValleyPocketUiTheme._last_ui_sfx_kind == "cart_write_seal" and not deck._feedback_is_error, "P1 Succeeded Web import IDBFS sync plays cart_write_seal", ValleyPocketUiTheme._last_ui_sfx_kind)
	# P1-B: Generation-scoped Web persistence callbacks ignore stale op from before reopen, and missing bridge fails closed
	ValleyPocketUiTheme._last_ui_sfx_kind = ""
	deck._finish_import_result({"ok": true, "slot_id": "slot_1", "summary": {"player_name": "小满", "island_name": "海风岛"}}, "")
	var stale_op_id: int = deck.get_last_pending_web_persist_op_id()
	deck.open_startup("slot_1", [], true) # increments _open_generation without clearing pending op
	deck.set_feedback("全新界面提示", false)
	ValleyPocketUiTheme._last_ui_sfx_kind = ""
	deck._settle_web_persist_op(stale_op_id, true)
	_assert(ValleyPocketUiTheme._last_ui_sfx_kind != "cart_write_seal" and deck._feedback_text == "全新界面提示", "P1-B Late Web persistence callback from prior modal generation is ignored", [ValleyPocketUiTheme._last_ui_sfx_kind, deck._feedback_text])
	deck.simulate_web_persist_for_test = false
	deck.force_missing_web_bridge_for_test = true
	ValleyPocketUiTheme._last_ui_sfx_kind = ""
	deck._finish_import_result({"ok": true, "slot_id": "slot_1", "summary": {"player_name": "小满", "island_name": "海风岛"}}, "")
	await process_frame
	_assert(ValleyPocketUiTheme._last_ui_sfx_kind == "cancel" and deck._feedback_is_error and "idbfs_bridge_unavailable" in deck._feedback_text, "P1-B Missing Web IDBFS bridge fails closed with cancel + error (never claims success)", [ValleyPocketUiTheme._last_ui_sfx_kind, deck._feedback_text])
	deck.force_missing_web_bridge_for_test = false
	# P1-A: Web recovery failure must NOT leave an unconfirmed slot enterable or block retry with slots_full!
	# Occupy slot_2 as well so ONLY 1 free slot (slot_3) remains when recovering slot_1.
	var rec_events: Array = []
	deck.slot_recovered.connect(func(src_s: String, dst_s: String) -> void: rec_events.append([src_s, dst_s]))
	store.save_slot_atomic("slot_1", seed_world, 1, 0)
	store.save_slot_atomic("slot_1", seed_world, 2, 1) # rotates gen 1 into valid .bak
	store.save_slot_atomic("slot_2", seed_world, 1, 0) # fills 2nd slot so only slot_3 is free!
	store.set_last_active_slot("slot_2")
	var bad_pf := FileAccess.open(store.primary_path("slot_1"), FileAccess.WRITE)
	if bad_pf != null:
		bad_pf.store_string("{corrupt_primary")
		bad_pf.close()
	deck.simulate_web_persist_for_test = true
	deck.open_startup("slot_1", [], true)
	ValleyPocketUiTheme._last_ui_sfx_kind = ""
	var rec_web_fail := deck.trigger_recover_selected()
	var staged_rec_id := String(rec_web_fail.get("restored_slot", ""))
	_assert(bool(rec_web_fail.get("ok", false)) and staged_rec_id == "slot_3" and deck._slot_transition_pending and deck.has_pending_web_persist() and rec_events.is_empty() and ValleyPocketUiTheme._last_ui_sfx_kind != "cart_write_seal", "P1-A Web recovery holds modal busy and defers slot_recovered + seal until IDBFS settles", [rec_web_fail, rec_events, ValleyPocketUiTheme._last_ui_sfx_kind])
	deck.resolve_web_persist_for_test(false, "quota_exceeded")
	_assert(not deck._slot_transition_pending and rec_events.is_empty() and ValleyPocketUiTheme._last_ui_sfx_kind == "cancel" and deck._feedback_is_error and deck.get_selected_slot_id() == "slot_1", "P1-A Failed Web recovery IDBFS sync stays on current slot, suppresses slot_recovered & plays cancel", [rec_events, ValleyPocketUiTheme._last_ui_sfx_kind, deck.get_selected_slot_id()])
	_assert(store.is_slot_web_unconfirmed(staged_rec_id) and store.get_last_active_slot() == "slot_2", "P1-A Failed Web recovery marks staged slot unconfirmed and preserves prior last_active_slot", [store.is_slot_web_unconfirmed(staged_rec_id), store.get_last_active_slot()])
	# Selecting the unconfirmed slot MUST show locked/disabled primary CTA (cannot enter unpersisted slot!)
	deck.select_slot_by_id(staged_rec_id)
	var unconf_cta: Dictionary = deck._primary_cta_spec(deck.get_selected_slot())
	_assert(not bool(unconf_cta.get("enabled", true)) and String(unconf_cta.get("action", "")) == "none", "P1-A Unconfirmed Web recovery slot disables entry CTA until IDBFS confirms", unconf_cta)
	# Retry recovery directly on slot_1 WITHOUT deleting slot_3 -> MUST reuse slot_3 instead of hitting slots_full!
	deck.select_slot_by_id("slot_1")
	ValleyPocketUiTheme._last_ui_sfx_kind = ""
	var rec_web_ok := deck.trigger_recover_selected()
	_assert(bool(rec_web_ok.get("ok", false)) and bool(rec_web_ok.get("reused_unconfirmed", false)) and String(rec_web_ok.get("restored_slot", "")) == staged_rec_id and rec_events.is_empty(), "P1-A Retrying Web recovery reuses unconfirmed slot_3 without hitting slots_full", rec_web_ok)
	deck.resolve_web_persist_for_test(true)
	_assert(not deck._slot_transition_pending and not store.is_slot_web_unconfirmed(staged_rec_id) and store.get_last_active_slot() == staged_rec_id and rec_events.size() == 1 and ValleyPocketUiTheme._last_ui_sfx_kind == "cart_write_seal", "P1-A Confirmed Web recovery promotes slot_3, emits slot_recovered and plays cart_write_seal", [store.is_slot_web_unconfirmed(staged_rec_id), store.get_last_active_slot(), rec_events, ValleyPocketUiTheme._last_ui_sfx_kind])

	# Round-4 P1-1: Import A -> Delete -> Import B into same slot_3 token race
	if store.slot_exists("slot_3"):
		store.delete_slot("slot_3")
	store.save_slot_atomic("slot_1", seed_world, 1, 0)
	store.save_slot_atomic("slot_2", seed_world, 1, 0)
	store.set_last_active_slot("slot_2")
	var world_a: Dictionary = seed_world.duplicate(true)
	(world_a["modules"]["onboarding"] as Dictionary)["island_name"] = "晨雾岛"
	(world_a["modules"]["tile_map"] as Dictionary)["island_name"] = "晨雾岛"
	var world_b: Dictionary = seed_world.duplicate(true)
	(world_b["modules"]["onboarding"] as Dictionary)["island_name"] = "晚霞岛"
	(world_b["modules"]["tile_map"] as Dictionary)["island_name"] = "晚霞岛"
	var exp_a: Dictionary = store.export_slot_bundle("slot_1", _tmp_root.path_join("bundle_a.mvsave.json"), world_a, 1)
	var exp_b: Dictionary = store.export_slot_bundle("slot_1", _tmp_root.path_join("bundle_b.mvsave.json"), world_b, 1)
	var json_a: String = FileAccess.get_file_as_string(String(exp_a.get("abs_path", "")))
	var json_b: String = FileAccess.get_file_as_string(String(exp_b.get("abs_path", "")))
	var imp_events: Array = []
	var bg_events: Array[String] = []
	deck.slot_imported.connect(func(ns: String, sp: String) -> void: imp_events.append([ns, sp]))
	deck.web_persist_confirmed_background.connect(func(bs: String) -> void: bg_events.append(bs))
	deck.open_startup("slot_2", [], true)
	IsleSaveScript.clear_pending_web_persist_ops_for_test()
	var imp_a: Dictionary = deck.import_web_bundle_json(json_a)
	var op_a_id: int = deck.get_last_pending_web_persist_op_id()
	_assert(bool(imp_a.get("ok", false)) and String(imp_a.get("slot_id", "")) == "slot_3" and int(imp_a.get("web_confirm_token", -1)) > 0 and store.is_slot_web_unconfirmed("slot_3"), "R4-P1-1 Import A stages slot_3 as web_unconfirmed with monotonic token", imp_a)
	# Delete slot_3 while Import A's IDBFS sync is still pending, then import B into slot_3
	deck.select_slot_by_id("slot_3")
	deck.request_delete_selected()
	var del_mid: Dictionary = deck.confirm_delete_selected()
	var op_del_id: int = deck.get_last_pending_web_persist_op_id()
	_assert(bool(del_mid.get("ok", false)) and not store.is_slot_web_unconfirmed("slot_3"), "R4-P1-1 Deleting unconfirmed slot_3 while Import A is pending clears unconfirmed state")
	var imp_b: Dictionary = deck.import_web_bundle_json(json_b)
	var op_b_id: int = deck.get_last_pending_web_persist_op_id()
	_assert(bool(imp_b.get("ok", false)) and String(imp_b.get("slot_id", "")) == "slot_3" and int(imp_b.get("web_confirm_token", -1)) > int(imp_a.get("web_confirm_token", -1)), "R4-P1-1 Replacement Import B into slot_3 receives a newer write_token", [imp_a, imp_b])
	# Now settle stale Import A callback as true while Import B is still pending!
	ValleyPocketUiTheme._last_ui_sfx_kind = ""
	ValleyPocketUiTheme._last_ui_sfx_ms = 0
	deck.resolve_web_persist_for_test(true, "", op_a_id)
	_assert(store.is_slot_web_unconfirmed("slot_3") and store.get_last_active_slot() == "slot_2" and ValleyPocketUiTheme._last_ui_sfx_kind != "cart_write_seal" and imp_events.is_empty(), "R4-P1-1 Stale Import A callback cannot unlock replacement Import B, touch last_active_slot, or play seal", [store.is_slot_web_unconfirmed("slot_3"), store.get_last_active_slot(), ValleyPocketUiTheme._last_ui_sfx_kind, imp_events])
	# Settle Import B callback as true -> slot_3 unlocks cleanly
	deck.resolve_web_persist_for_test(true, "", op_b_id)
	_assert(not store.is_slot_web_unconfirmed("slot_3") and store.get_last_active_slot() == "slot_3" and imp_events.size() == 1 and ValleyPocketUiTheme._last_ui_sfx_kind == "cart_write_seal", "R4-P1-1 Matching Import B token confirms slot_3, promotes last_active_slot and plays seal", [store.is_slot_web_unconfirmed("slot_3"), store.get_last_active_slot(), imp_events, ValleyPocketUiTheme._last_ui_sfx_kind])
	deck.resolve_web_persist_for_test(true, "", op_del_id)

	# Round-4 P1-2a: Closing SaveManager BEFORE Web import IDBFS settles still unlocks slot_3 in storage without stale UI SFX or hijacking last_active_slot
	store.delete_slot("slot_3")
	store.set_last_active_slot("slot_2")
	deck.open_startup("slot_2", [], true)
	IsleSaveScript.clear_pending_web_persist_ops_for_test()
	imp_events.clear()
	bg_events.clear()
	var imp_close: Dictionary = deck.import_web_bundle_json(json_a)
	var op_close_id: int = deck.get_last_pending_web_persist_op_id()
	_assert(bool(imp_close.get("ok", false)) and String(imp_close.get("slot_id", "")) == "slot_3" and store.is_slot_web_unconfirmed("slot_3"), "R4-P1-2a Import into slot_3 armed before close_modal()")
	deck.close_modal()
	_assert(deck.has_pending_web_persist(), "R4-P1-2a close_modal() keeps pending Web persistence op alive for storage confirmation")
	ValleyPocketUiTheme._last_ui_sfx_kind = ""
	ValleyPocketUiTheme._last_ui_sfx_ms = 0
	deck.resolve_web_persist_for_test(true, "", op_close_id)
	_assert(not store.is_slot_web_unconfirmed("slot_3") and store.get_last_active_slot() == "slot_2" and ValleyPocketUiTheme._last_ui_sfx_kind != "cart_write_seal" and imp_events.is_empty() and bg_events == ["slot_3"], "R4-P1-2a Background IDBFS settle after close_modal() unlocks slot_3, preserves last_active_slot, suppresses stale SFX, and emits web_persist_confirmed_background", [store.is_slot_web_unconfirmed("slot_3"), store.get_last_active_slot(), ValleyPocketUiTheme._last_ui_sfx_kind, bg_events])

	# Round-4 P1-2b: Same-bundle Web import retry with 2 other slots occupied reuses unconfirmed slot_3 without slots_full!
	store.delete_slot("slot_3")
	store.set_last_active_slot("slot_2")
	deck.open_startup("slot_2", [], true)
	IsleSaveScript.clear_pending_web_persist_ops_for_test()
	var imp_try1: Dictionary = deck.import_web_bundle_json(json_a)
	var op_try1_id: int = deck.get_last_pending_web_persist_op_id()
	deck.resolve_web_persist_for_test(false, "quota_exceeded", op_try1_id)
	_assert(store.is_slot_web_unconfirmed("slot_3") and store.get_last_active_slot() == "slot_2" and ValleyPocketUiTheme._last_ui_sfx_kind == "cancel", "R4-P1-2b Failed Web import keeps slot_3 unconfirmed and preserves last_active_slot")
	ValleyPocketUiTheme._last_ui_sfx_kind = ""
	ValleyPocketUiTheme._last_ui_sfx_ms = 0
	var imp_try2: Dictionary = deck.import_web_bundle_json(json_a)
	var op_try2_id: int = deck.get_last_pending_web_persist_op_id()
	_assert(bool(imp_try2.get("ok", false)) and bool(imp_try2.get("reused_unconfirmed", false)) and String(imp_try2.get("slot_id", "")) == "slot_3" and int(imp_try2.get("web_confirm_token", -1)) > int(imp_try1.get("web_confirm_token", -1)), "R4-P1-2b Retrying same bundle reuses unconfirmed slot_3 with fresh token instead of hitting slots_full", [imp_try1, imp_try2])
	deck.resolve_web_persist_for_test(true, "", op_try2_id)
	_assert(not store.is_slot_web_unconfirmed("slot_3") and store.get_last_active_slot() == "slot_3" and ValleyPocketUiTheme._last_ui_sfx_kind == "cart_write_seal", "R4-P1-2b Confirmed retry unlocks slot_3 and plays cart_write_seal")

	# Round-5 P1-A (IDBFS settles mid-close BEFORE m.closed fires), R5-P2 (background settle preserves Title focus),
	# and R5-P1-B (originating modal freed via free() before IDBFS settles still unlocks slot & updates surviving IsleUiRoot!)
	var r5_store := IsleSaveScript.new(_tmp_root.path_join("r5_slots"), _tmp_root.path_join("r5_recovery"))
	r5_store.save_slot_atomic("slot_1", seed_world, 1, 0)
	r5_store.set_last_active_slot("slot_1")
	var r5_ui := IsleUiRoot.new()
	root.add_child(r5_ui)
	r5_ui.open_title_screen(r5_store, "slot_1", true, r5_store.list_fixed_slots(), true)
	r5_ui.open_save_manager_startup(r5_store, "slot_1", r5_ui.title_screen.slots, true, "slots")
	var r5_sm: IsleSaveManagerModal = r5_ui.save_manager_modal
	if r5_sm.size.x < 16.0:
		r5_sm.size = Vector2(660, 414)
	r5_sm.simulate_web_persist_for_test = true
	IsleSaveScript.clear_pending_web_persist_ops_for_test()
	var r5_imp2: Dictionary = r5_sm.import_web_bundle_json(json_a)
	var r5_op2: int = r5_sm.get_last_pending_web_persist_op_id()
	_assert(bool(r5_imp2.get("ok", false)) and String(r5_imp2.get("slot_id", "")) == "slot_2" and r5_store.is_slot_web_unconfirmed("slot_2"), "R5-P1-A Import into slot_2 staged as web_unconfirmed on IsleUiRoot")
	# Simulate mid-close tween: close_modal sets is_open = false, IDBFS settles BEFORE m.closed fires!
	var r5_preview_events: Array = []
	r5_ui.save_preview_slot_changed.connect(func(d: Dictionary) -> void: r5_preview_events.append(d))
	var prev_imm_close := IsleMotionScript.force_immediate_close
	var prev_hl_tw := IsleMotionScript._allow_tween_in_headless_for_test
	IsleMotionScript.force_immediate_close = false
	IsleMotionScript._allow_tween_in_headless_for_test = true
	r5_preview_events.clear()
	r5_sm.close_modal()
	_assert(not r5_sm.is_open and r5_ui.title_screen._overlay_covered, "R5-P1-A Modal is mid-close tween (is_open=false, closed signal not yet emitted)")
	IsleSaveScript.resolve_next_web_persist_for_test(true, "", r5_op2)
	# Now finish the close tween so m.closed fires AFTER background settle!
	IsleMotionScript.cancel_motion(r5_sm, true, true)
	IsleMotionScript.force_immediate_close = prev_imm_close
	IsleMotionScript._allow_tween_in_headless_for_test = prev_hl_tw
	var ts_slot2_r5a: Dictionary = {}
	for ts_s in r5_ui.title_screen.slots:
		if String(ts_s.get("slot_id", "")) == "slot_2":
			ts_slot2_r5a = ts_s
			break
	var r5a_emitted_sid := String((r5_preview_events.back() as Dictionary).get("slot_id", "")) if not r5_preview_events.is_empty() else ""
	_assert(String(ts_slot2_r5a.get("status", "")) == "ok" and not bool(ts_slot2_r5a.get("web_unconfirmed", true)) and String(r5_ui.title_screen.focused_slot_id) == "slot_1" and r5_preview_events.size() == 1 and r5a_emitted_sid == "slot_1", "R5-P1-A/R6-P2 m.closed after mid-close IDBFS settle keeps slot_2 fresh AND preserves Title focus & dock preview on slot_1", [ts_slot2_r5a, r5_ui.title_screen.focused_slot_id, r5_preview_events])
	# Reopening SaveManager from Title Screen must show slot_2 unlocked & enterable!
	r5_ui.open_save_manager_startup(r5_store, "slot_2", r5_ui.title_screen.slots, true, "slots")
	var r5_cta2: Dictionary = r5_sm._primary_cta_spec(r5_sm.get_selected_slot())
	_assert(bool(r5_cta2.get("enabled", false)) and String(r5_cta2.get("action", "")) == "enter", "R5-P1-A Reopening SaveManager from Title Screen shows slot_2 unlocked and enterable", r5_cta2)
	r5_sm.close_modal()

	# R5-P2: Background confirmation preserves Title Screen's current valid focused_slot_id ("slot_1") & dock preview!
	r5_store.delete_slot("slot_2")
	r5_store.set_last_active_slot("slot_1")
	r5_ui.title_screen.sync_slots(r5_store.list_fixed_slots(), "slot_1")
	r5_ui.open_save_manager_startup(r5_store, "slot_1", r5_ui.title_screen.slots, true, "slots")
	r5_sm.simulate_web_persist_for_test = true
	IsleSaveScript.clear_pending_web_persist_ops_for_test()
	var r5_imp_p2: Dictionary = r5_sm.import_web_bundle_json(json_a)
	var r5_op_p2: int = r5_sm.get_last_pending_web_persist_op_id()
	r5_sm.close_modal()
	r5_preview_events.clear()
	IsleSaveScript.resolve_next_web_persist_for_test(true, "", r5_op_p2)
	var ts_slot2_p2: Dictionary = {}
	for ts_s2 in r5_ui.title_screen.slots:
		if String(ts_s2.get("slot_id", "")) == "slot_2":
			ts_slot2_p2 = ts_s2
			break
	_assert(bool(r5_imp_p2.get("ok", false)) and String(r5_ui.title_screen.focused_slot_id) == "slot_1" and r5_ui.title_screen.get_saved_count() >= 2 and String(ts_slot2_p2.get("status", "")) == "ok" and r5_preview_events.is_empty(), "R5-P2 Background Web confirmation preserves Title Screen focused_slot_id ('slot_1') and dock preview while updating slot_2 to ok", [r5_ui.title_screen.focused_slot_id, r5_ui.title_screen.get_saved_count(), ts_slot2_p2, r5_preview_events])

	# R5-P1-B: Freeing originating SaveManagerModal (simulating switch_isle_slot teardown) BEFORE IDBFS settles still unlocks slot_3 in static IsleSave & updates surviving IsleUiRoot!
	var deck_temp := IsleSaveManagerModal.new()
	deck_temp.size = Vector2(660, 414)
	root.add_child(deck_temp)
	deck_temp.setup(r5_store)
	deck_temp.simulate_web_persist_for_test = true
	deck_temp.open_startup("slot_1", [], true)
	IsleSaveScript.clear_pending_web_persist_ops_for_test()
	var r5_imp3: Dictionary = deck_temp.import_web_bundle_json(json_b)
	var r5_op3: int = deck_temp.get_last_pending_web_persist_op_id()
	_assert(bool(r5_imp3.get("ok", false)) and String(r5_imp3.get("slot_id", "")) == "slot_3" and r5_store.is_slot_web_unconfirmed("slot_3"), "R5-P1-B Temp modal stages slot_3 as web_unconfirmed before teardown")
	root.remove_child(deck_temp)
	deck_temp.free()
	_assert(IsleSaveScript.has_pending_web_persist_ops(), "R5-P1-B Static IsleSave keeps pending Web persist op alive after originating modal is freed")
	IsleSaveScript.resolve_next_web_persist_for_test(true, "", r5_op3)
	var ts_slot3_p1b: Dictionary = {}
	for ts_s3 in r5_ui.title_screen.slots:
		if String(ts_s3.get("slot_id", "")) == "slot_3":
			ts_slot3_p1b = ts_s3
			break
	r5_ui.open_save_manager_startup(r5_store, "slot_3", r5_ui.title_screen.slots, true, "slots")
	var r5_cta3: Dictionary = r5_sm._primary_cta_spec(r5_sm.get_selected_slot())
	_assert(not r5_store.is_slot_web_unconfirmed("slot_3") and r5_store.get_last_active_slot() == "slot_1" and String(ts_slot3_p1b.get("status", "")) == "ok" and bool(r5_cta3.get("enabled", false)) and String(r5_cta3.get("action", "")) == "enter", "R5-P1-B Resolving static op after modal teardown unlocks slot_3, preserves last_active_slot ('slot_1'), notifies surviving IsleUiRoot, and makes slot_3 enterable", [r5_store.is_slot_web_unconfirmed("slot_3"), r5_store.get_last_active_slot(), ts_slot3_p1b, r5_cta3])
	r5_ui.close_all_modals(true)
	root.remove_child(r5_ui)
	r5_ui.free()
	IsleSaveScript.clear_pending_web_persist_ops_for_test()

	# Round-4 P2: IsleMotion.animate_modal_open & animate_modal_close respect system prefers-reduced-motion via is_reduced_motion()
	var prev_im_rm: bool = IsleMotionScript.reduced_motion
	var prev_im_sys: int = IsleMotionScript._system_reduced_motion_override_for_test
	var prev_im_hl: bool = IsleMotionScript._allow_tween_in_headless_for_test
	var m_ctrl := Control.new()
	m_ctrl.size = Vector2(200, 120)
	m_ctrl.position = Vector2(10, 40)
	root.add_child(m_ctrl)
	IsleMotionScript.reduced_motion = false
	IsleMotionScript._allow_tween_in_headless_for_test = true
	IsleMotionScript._system_reduced_motion_override_for_test = 1
	IsleMotionScript.animate_modal_open(m_ctrl, 0.20)
	_assert(is_equal_approx(m_ctrl.position.y, 40.0) and is_equal_approx(m_ctrl.modulate.a, 0.0), "R4-P2 animate_modal_open uses opacity-only (0px slide) when system prefers-reduced-motion=1 & app reduced_motion=false", [m_ctrl.position.y, m_ctrl.modulate.a])
	IsleMotionScript.cancel_motion(m_ctrl, true, false)
	IsleMotionScript._system_reduced_motion_override_for_test = 0
	IsleMotionScript.animate_modal_open(m_ctrl, 0.20)
	_assert(is_equal_approx(m_ctrl.position.y, 52.0), "R4-P2 animate_modal_open applies +12px slide when system prefers-reduced-motion=0", m_ctrl.position.y)
	IsleMotionScript.cancel_motion(m_ctrl, true, false)
	m_ctrl.position = Vector2(10, 40)
	m_ctrl.visible = true
	IsleMotionScript._system_reduced_motion_override_for_test = 1
	IsleMotionScript.animate_modal_close(m_ctrl, Callable(), 0.12)
	var tw_close_rm := m_ctrl.get_meta("_isle_motion_tw") as Tween
	if tw_close_rm != null and tw_close_rm.is_valid():
		tw_close_rm.custom_step(0.04)
	_assert(is_equal_approx(m_ctrl.position.y, 40.0) and m_ctrl.modulate.a < 0.95, "R4-P2 animate_modal_close uses opacity-only (0px drop) when system prefers-reduced-motion=1", [m_ctrl.position.y, m_ctrl.modulate.a])
	IsleMotionScript.cancel_motion(m_ctrl, true, false)
	m_ctrl.position = Vector2(10, 40)
	m_ctrl.visible = true
	IsleMotionScript._system_reduced_motion_override_for_test = 0
	IsleMotionScript.animate_modal_close(m_ctrl, Callable(), 0.12)
	var tw_close_std := m_ctrl.get_meta("_isle_motion_tw") as Tween
	if tw_close_std != null and tw_close_std.is_valid():
		tw_close_std.custom_step(0.04)
	_assert(m_ctrl.position.y > 40.0 and m_ctrl.modulate.a < 0.95, "R4-P2 animate_modal_close applies downward tuck when system prefers-reduced-motion=0", [m_ctrl.position.y, m_ctrl.modulate.a])
	IsleMotionScript.cancel_motion(m_ctrl, true, false)
	m_ctrl.free()
	IsleMotionScript._system_reduced_motion_override_for_test = 1
	var tf_bar_sc := load("res://scripts/isle/ui/isle_terraforming_bar.gd")
	_assert(tf_bar_sc != null and bool(tf_bar_sc.call("_is_reduced_motion")), "R4-P2 IsleTerraformingBar._is_reduced_motion respects system prefers-reduced-motion")
	IsleMotionScript.reduced_motion = prev_im_rm
	IsleMotionScript._system_reduced_motion_override_for_test = prev_im_sys
	IsleMotionScript._allow_tween_in_headless_for_test = prev_im_hl

	for cl_sid in ["slot_2", staged_rec_id, "slot_3"]:
		if not cl_sid.is_empty() and store.slot_exists(cl_sid):
			store.delete_slot(cl_sid)
	# Re-seed slot_1 & test desktop (non-Web) immediate delete eject + import seal
	deck.simulate_web_persist_for_test = false
	store.save_slot_atomic("slot_1", seed_world, 1, 0)
	deck.open_startup("slot_1", [], true)
	deck.request_delete_selected()
	var deletion := deck.confirm_delete_selected()
	_assert(deletion.ok and ValleyPocketUiTheme._last_ui_sfx_kind == "cart_delete_eject", "Successful desktop deletion ejects immediately")
	deck._finish_import_result({"ok": false}, "")
	_assert(ValleyPocketUiTheme._last_ui_sfx_kind != "cart_write_seal", "Failed import has no seal")
	deck._finish_import_result({"ok": true, "slot_id": "slot_1"}, "")
	_assert(ValleyPocketUiTheme._last_ui_sfx_kind == "cart_write_seal", "Desktop import completion seal")
	# P2-1: Across ALL 4 viewports with 5 bundles + empty/non-empty feedback, drawn cards + 3px focus halo stay >= 2px above pagination across real non-headless tab-switch curve!
	deck._sub_mode = "import"
	deck._bundles = []
	for bi in range(5):
		deck._bundles.append({
			"filename": "homestead_%d.mvsave.json" % (bi + 1),
			"abs_path": _tmp_root.path_join("homestead_%d.mvsave.json" % (bi + 1)),
			"player_name": "小满%d" % (bi + 1),
			"island_name": "海风岛%d" % (bi + 1),
			"is_lake": (bi % 2 == 1),
			"days_played": bi + 1,
			"total_bells": 1200 * (bi + 1),
			"ugc_count": bi,
			"exported_at_unix": 1781488800,
		})
	for imp_vp in [Vector2(660, 414), Vector2(640, 360), Vector2(540, 360), Vector2(440, 276)]:
		for imp_fb in ["", "已导出存档包：homestead_1.mvsave.json"]:
			deck._feedback_text = imp_fb
			deck.size = imp_vp
			deck._bundle_page = 0
			deck._layout_dirty = true
			deck._compute_layout()
			var imp_audit: Dictionary = deck.get_layout_audit()
			var all_enclosed := true
			var pag_y: float = deck._pag_prev_rect.position.y
			for ce in deck._card_rects:
				var cr: Rect2 = ce["rect"] as Rect2
				if cr.position.y < deck._lcd_rect.position.y or cr.end.y > deck._lcd_rect.end.y or (deck._pag_prev_rect.has_area() and (cr.end.y + 3.0) > pag_y - 2.0):
					all_enclosed = false
			var anim_clear := true
			for anim_s in [0.0, 0.03, 0.08, 0.5, 1.0]:
				for dr in deck.get_import_drawn_card_rects(anim_s):
					if deck._pag_prev_rect.has_area() and ((dr.end.y + 3.0) > pag_y - 2.0 or dr.grow(3.0).intersects(deck._pag_prev_rect)):
						anim_clear = false
			var exp_bpp := 2 if imp_vp.y < 300.0 else 3
			_assert(deck._effective_bundles_per_page() == exp_bpp and deck._card_rects.size() == exp_bpp and int(imp_audit["overflow"]) == 0 and int(imp_audit["internal_overlaps"]) == 0 and all_enclosed and anim_clear, "P2-1 Import %dx%d 5-bundle +3px halo & tab animation clean (fb=%s)" % [int(imp_vp.x), int(imp_vp.y), "on" if not imp_fb.is_empty() else "off"], [imp_audit, deck._card_rects, deck._lcd_rect, deck._pag_prev_rect])
	# Resize from 660x414 (per_page=3, selected=2 on page 0) -> 440x276 (per_page=2) must resync _bundle_page to 1 so selected=2 stays visible
	deck.size = Vector2(660, 414)
	deck._selected_bundle_idx = 2
	deck._bundle_page = 0
	deck._layout_dirty = true
	deck._compute_layout()
	deck.size = Vector2(440, 276)
	deck._layout_dirty = true
	deck._compute_layout()
	var sel2_visible := false
	for ce_v in deck._card_rects:
		if int(ce_v["index"]) == 2:
			sel2_visible = true
	_assert(deck._bundle_page == 1 and sel2_visible, "P2-1 Resizing 660x414 -> 440x276 resyncs _bundle_page to keep selected bundle #2 visible", [deck._bundle_page, deck._card_rects])
	deck._bundle_page = 0
	deck._compute_layout()
	deck._activate_hit("pag_next")
	_assert(deck._bundle_page == 1 and deck._selected_bundle_idx == 2, "P2-1 Import pagination advances by effective bundles-per-page (2)")
	deck._sub_mode = "slots"
	deck.close_modal()
	_assert(ValleyPocketUiTheme._last_ui_sfx_kind == "save_deck_close", "Deck close")
	deck.queue_free()
	await process_frame
	for player in ValleyPocketUiTheme._sfx_players:
		player.stop()
	ValleyPocketUiTheme.sfx_muted = muted
	ValleyPocketUiTheme.sfx_volume_level = level
	ValleyPocketUiTheme._sfx_audio_allowed = allowed


func _initialize() -> void:
	call_deferred("_run_all")


func _run_all() -> void:
	var stamp := "%d_%d" % [int(Time.get_unix_time_from_system()), int(Time.get_ticks_usec() % 100000)]
	_tmp_root = OS.get_user_data_dir().path_join("mv_title_chk_%s" % stamp)
	DirAccess.make_dir_recursive_absolute(_tmp_root)

	var audio_cfg_path := "user://audio_settings.json"
	var had_audio_cfg := FileAccess.file_exists(audio_cfg_path)
	var orig_audio_bytes: PackedByteArray = FileAccess.get_file_as_bytes(audio_cfg_path) if had_audio_cfg else PackedByteArray()
	var test_port := 29890 + int(Time.get_ticks_usec() % 300)
	var game := MainValleyV3Script.new()
	game.name = "MainValleyTitleTestHost"
	game._isle_custom_save_root = _tmp_root
	root.add_child(game)
	await process_frame

	game._isle_base_args = PackedStringArray(["--resident-port=%d" % test_port, "--isle-sim-utc=1781488800"])

	# =========================================================================
	# 1. Cold `--isle-title` Boot, Scheme B Stages, Skip Behavior & 0-Save Dock
	# =========================================================================
	var boot0: Dictionary = game.open_isle_startup_title("", _tmp_root, false)
	await process_frame
	var k = game.isle_kernel
	var ts = k.ui_root.title_screen

	_assert(bool(boot0.get("ok", false)) and bool(boot0.get("startup_title", false)), "1.1 Cold --isle-title boots cleanly", boot0)
	_assert(k._startup_select_mode and k._startup_title_mode and ts != null and ts.is_open, "1.2 IsleTitleScreen opens in startup title mode")
	_assert(not k.ui_root.save_manager_modal.is_open and not k.ui_root.hud.visible and not k.ui_root.world_bubble_overlay.visible, "1.3 HUD, world bubbles, and SaveManager are hidden on Title Screen")
	_assert(ts.stage == IsleTitleScreenScript.STAGE_SETTLED and not ts.is_processing(), "1.4 Headless boot auto-settles to STAGE_SETTLED with set_process(false)")
	_assert(not ResourceLoader.has_cached("res://scripts/isle/agents/isle_resident_gateway.gd"), "1.5 Resident gateway stays uncached on startup Title Screen")

	# 1.5b Frameless Wordmark B + Articulated 3D Perched Robin on `i`
	var standalone_robin: Node3D = IsleCritterBug3DScript.build_standalone_songbird_node("ambient_songbird_robin", true)
	var has_head_p: bool = standalone_robin != null and standalone_robin.has_meta("head_piv") and standalone_robin.has_meta("wing_l_piv") and standalone_robin.has_meta("wing_r_piv")
	var outline_meshes: int = 0
	if standalone_robin != null:
		for ch_m in standalone_robin.find_children("*Outline", "MeshInstance3D", true, false):
			outline_meshes += 1
		standalone_robin.free()
	_assert(has_head_p and outline_meshes >= 4, "1.5b Standalone 3D Robin builds HeadPivot, WingPivots & #2D251E outline meshes", [has_head_p, outline_meshes])

	var pr_node = ts._perch_robin
	_assert(pr_node != null and not pr_node.is_processing() and not ts.is_processing(), "1.5c Perched Robin is mounted and keeps set_process(false) in headless mode")
	var la_t0: Dictionary = ts.get_layout_audit()
	var wm_r0: Rect2 = la_t0.get("wordmark_rect", Rect2()) as Rect2
	var perch_p0: Vector2 = la_t0.get("perch_anchor_px", Vector2.ZERO) as Vector2
	_assert(wm_r0.has_area() and perch_p0.x > wm_r0.position.x and perch_p0.x < wm_r0.end.x, "1.5d Frameless Wordmark B computes valid perch anchor on dotless i", [wm_r0, perch_p0])

	# Deterministic pointer tracking left (dock) vs right (menu), idle saccade & click hop!
	pr_node.set_pointer_screen_pos(Vector2(perch_p0.x - 180.0, perch_p0.y + 90.0))
	for _s1 in range(12):
		pr_node.step_motion(0.04)
	var pose_left: Dictionary = pr_node.get_pose_state()
	pr_node.set_pointer_screen_pos(Vector2(perch_p0.x + 160.0, perch_p0.y - 60.0))
	for _s2 in range(14):
		pr_node.step_motion(0.04)
	var pose_right: Dictionary = pr_node.get_pose_state()
	_assert(float(pose_left["head_yaw"]) < -0.25 and float(pose_right["head_yaw"]) > 0.20 and float(pose_left["head_pitch"]) > 0.08, "1.5e Perched Robin smoothly tracks mouse cursor left/right/down", [pose_left, pose_right])

	# Idle curiosity saccade triggers after >1.6s of no mouse movement
	var yaw_before_idle: float = float(pose_right["head_yaw"])
	for _si in range(60):
		pr_node.step_motion(0.04)
	var pose_idle: Dictionary = pr_node.get_pose_state()
	_assert(absf(float(pose_idle["head_yaw"]) - yaw_before_idle) > 0.08, "1.5f Autonomous curiosity saccade fires after >1.6s cursor idle", [yaw_before_idle, pose_idle])

	# Click easter egg on Robin hit rect triggers hop + wing flutter + robin_clicked signal without firing CTA
	var robin_sig_hits := [0]
	var cta_robin_hits := [0]
	var on_robin_cb := func() -> void: robin_sig_hits[0] += 1
	var on_cta_probe := func() -> void: cta_robin_hits[0] += 1
	ts.robin_clicked.connect(on_robin_cb)
	ts.new_homestead_requested.connect(on_cta_probe)
	var r_down := InputEventMouseButton.new()
	r_down.button_index = MOUSE_BUTTON_LEFT
	r_down.pressed = true
	r_down.position = ts._icon_well_rect.get_center()
	ts._gui_input(r_down)
	var r_up := InputEventMouseButton.new()
	r_up.button_index = MOUSE_BUTTON_LEFT
	r_up.pressed = false
	r_up.position = ts._icon_well_rect.get_center()
	ts._gui_input(r_up)
	var pose_hop: Dictionary = pr_node.get_pose_state()
	_assert(robin_sig_hits[0] == 1 and cta_robin_hits[0] == 0 and float(pose_hop["hop_t"]) > 0.5 and float(pose_hop["flutter_t"]) > 0.5, "1.5g Clicking perched Robin triggers hop, wing flutter & robin_clicked signal without firing CTA", [robin_sig_hits[0], cta_robin_hits[0], pose_hop])
	ts.robin_clicked.disconnect(on_robin_cb)
	ts.new_homestead_requested.disconnect(on_cta_probe)

	# Verify 0-save dock has ZERO visible characters!
	_assert(k.get_startup_dock_preview_actors().is_empty(), "1.6 0-save Title Screen spawns 0 dock preview residents", k.get_startup_dock_preview_actors().size())
	_assert(k.world_props._npc_actors.is_empty(), "1.7 0-save Title Screen clears all world prop NPCs on dock", k.world_props._npc_actors.size())
	_assert(k.player_actor == null or not k.player_actor.visible, "1.8 0-save Title Screen hides player_actor")
	_assert(String(ts.get_layout_audit().get("primary_label", "")) == "开启新家园", "1.9 0-save primary CTA is '开启新家园'", ts.get_layout_audit())
	_assert(ts._saves_btn_label() == "导入存档", "1.10 0-save secondary saves button is '导入存档'")
	_assert(IsleTitleScreenScript._resolve_release_version_label("") == "" and IsleTitleScreenScript._resolve_release_version_label("r33.0-nintendo") == "", "1.10b Pre-release dev version hides terminal version label")
	_assert(IsleTitleScreenScript._resolve_release_version_label() == "v1.0.0" and IsleTitleScreenScript._resolve_release_version_label("0.9.0") == "v0.9.0" and IsleTitleScreenScript._resolve_release_version_label("v0.9.0") == "v0.9.0" and IsleTitleScreenScript._resolve_release_version_label("1.0") == "v1.0", "1.10c Clean semantic release version formats with leading 'v'")
	var empty_lines: Array[String] = ts._build_terminal_lines()
	_assert(empty_lines == ["像素视口与光影管线已就绪", "四季天象与环境音景已校准", "本地存档 · 空闲槽位已就绪", "海湾航站 · 实时潮汐已同步"], "1.10d 0-save terminal lines match Option 2 copy", empty_lines)

	# Verify Scheme B 4-stage state transitions + mouse/key skip consumes event without firing CTA
	var cta_fired := [false]
	var on_new_probe := func() -> void: cta_fired[0] = true
	ts.new_homestead_requested.connect(on_new_probe)

	ts.set_boot_time_for_preview(0.35)
	_assert(ts.stage == IsleTitleScreenScript.STAGE_TERMINAL and not ts._reveal_rect.visible, "1.11 Stage 0 (0.35s) is TERMINAL with CRT reveal overlay hidden")
	ts.set_boot_time_for_preview(1.65)
	_assert(ts.stage == IsleTitleScreenScript.STAGE_REVEAL and ts._reveal_rect.visible, "1.12 Stage 1 (1.65s) is REVEAL with shader ColorRect visible")
	ts.set_boot_time_for_preview(2.50)
	_assert(ts.stage == IsleTitleScreenScript.STAGE_PUSH and not ts._reveal_rect.visible, "1.13 Stage 2 (2.50s) is PUSH with bezel zoom-out")

	# Mouse press directly on primary CTA rect during Stage 0 skips to STAGE_SETTLED and does NOT trigger CTA!
	ts.set_boot_time_for_preview(0.40)
	var click_skip := InputEventMouseButton.new()
	click_skip.button_index = MOUSE_BUTTON_LEFT
	click_skip.pressed = true
	click_skip.position = ts._btn_primary_rect.get_center()
	ts._gui_input(click_skip)
	_assert(ts.stage == IsleTitleScreenScript.STAGE_SETTLED and not ts.is_processing() and not cta_fired[0], "1.14 Left-click during boot skips to STAGE_SETTLED without triggering CTA")

	# Modifier key does NOT skip; Space key DOES skip during Stage 1 without triggering CTA
	ts.set_boot_time_for_preview(1.55)
	var shift_ev := InputEventKey.new()
	shift_ev.keycode = KEY_SHIFT
	shift_ev.pressed = true
	ts._unhandled_input(shift_ev)
	_assert(ts.stage == IsleTitleScreenScript.STAGE_REVEAL, "1.15 Modifier key (Shift) does not skip boot")
	var space_ev := InputEventKey.new()
	space_ev.keycode = KEY_SPACE
	space_ev.pressed = true
	ts._unhandled_input(space_ev)
	_assert(ts.stage == IsleTitleScreenScript.STAGE_SETTLED and not ts.is_processing() and not cta_fired[0], "1.16 Space key skips boot cleanly without triggering CTA")
	ts.new_homestead_requested.disconnect(on_new_probe)

	# Reduced motion flag skips immediately with 0 boot cues and 0 Ambience ducking
	var prev_rm := IsleMotionScript.reduced_motion
	IsleMotionScript.reduced_motion = true
	ts.open_title(ts.slots, "", false, true)
	_assert(ts.stage == IsleTitleScreenScript.STAGE_SETTLED and not ts.is_processing(), "1.17 reduced_motion auto-skips straight to STAGE_SETTLED")
	_assert(ts._boot_audio != null and ts._boot_audio.fired_cues.is_empty() and absf(ValleyPocketUiTheme.get_boot_ambience_duck_db()) < 0.01, "1.17b reduced_motion fires 0 boot cues and applies 0 dB Ambience duck")
	IsleMotionScript.reduced_motion = prev_rm

	await _check_frontend_input()
	var prewarm_deadline := Time.get_ticks_msec() + 3000
	while IsleBootAudioScript._arrival_task != -1 and Time.get_ticks_msec() < prewarm_deadline:
		await process_frame
	_assert(IsleBootAudioScript._arrival_task == -1 and IsleBootAudioScript._wav_cache.has("raster_reveal") and IsleBootAudioScript._wav_cache.has("vista_bloom"), "Desktop pre-render completes safely after skip and title teardown")
	_check_frontend_audio()

	# 1.20 Live boot audio choreography timeline (0.0s -> 3.0s) + Ambience ducking & 1:1 restoration on settle, skip, and early free()
	ValleyPocketUiTheme.ensure_audio_buses()
	var amb_idx := AudioServer.get_bus_index("Ambience")
	var base_amb_db := AudioServer.get_bus_volume_db(amb_idx)
	ts.open_title(ts.slots, "", true, true, false)
	_assert(ts._boot_audio.fired_cues.is_empty() and absf(AudioServer.get_bus_volume_db(amb_idx) - base_amb_db) < 0.02, "1.20a skip_boot=true fires 0 boot cues and leaves Ambience bus untouched")

	ts.open_title(ts.slots, "", false, true, true)
	var duck_stage0_db := AudioServer.get_bus_volume_db(amb_idx)
	_assert(absf(duck_stage0_db - (base_amb_db - 14.0)) < 0.05, "1.20b Stage 0 ducks Ambience bus by -14.0 dB behind monitor glass", [base_amb_db, duck_stage0_db])
	var saw_mid_swell := false
	for _st in range(100):
		if ts.stage == IsleTitleScreenScript.STAGE_SETTLED:
			break
		ts.step_boot_timeline(0.035)
		if ts.stage == IsleTitleScreenScript.STAGE_REVEAL and ts.boot_elapsed_s > 1.70:
			var mid_db := AudioServer.get_bus_volume_db(amb_idx)
			if mid_db > duck_stage0_db + 1.0 and mid_db < base_amb_db - 0.5:
				saw_mid_swell = true
	var cues: Array[String] = ts._boot_audio.fired_cues
	var idx_pow := cues.find("power_on")
	var idx_d0 := cues.find("diag_ok_0")
	var idx_d1 := cues.find("diag_ok_1")
	var idx_d2 := cues.find("diag_ok_2")
	var idx_d3 := cues.find("diag_ok_3")
	var idx_rev := cues.find("raster_reveal")
	var idx_blm := cues.find("vista_bloom")
	var order_ok := (
		idx_pow == 0
		and idx_d0 > idx_pow and idx_d1 > idx_d0 and idx_d2 > idx_d1 and idx_d3 > idx_d2
		and idx_rev > idx_d3 and idx_blm > idx_rev
		and cues.count("power_on") == 1
		and cues.count("raster_reveal") == 1
		and cues.count("vista_bloom") == 1
	)
	_assert(order_ok and saw_mid_swell, "1.20c Full 0->3s boot triggers all stage cues once in exact order with smooth Ambience swell", cues)
	_assert(absf(AudioServer.get_bus_volume_db(amb_idx) - base_amb_db) < 0.02 and absf(ValleyPocketUiTheme.get_boot_ambience_duck_db()) < 0.01, "1.20d Settling restores Ambience bus dB 1:1", [base_amb_db, AudioServer.get_bus_volume_db(amb_idx)])

	# Mid-boot skip immediately restores Ambience bus dB 1:1
	ts.open_title(ts.slots, "", false, true, true)
	ts.step_boot_timeline(0.05)
	ts.skip_boot_to_settled()
	_assert(absf(AudioServer.get_bus_volume_db(amb_idx) - base_amb_db) < 0.02 and absf(ValleyPocketUiTheme.get_boot_ambience_duck_db()) < 0.01, "1.20e Mid-boot skip_boot_to_settled restores Ambience bus dB 1:1")

	# Early free() of a standalone IsleTitleScreen mid-boot restores Ambience bus dB 1:1 via _exit_tree()
	var tmp_ts := IsleTitleScreenScript.new()
	root.add_child(tmp_ts)
	tmp_ts.open_title([], "", false, true, true)
	_assert(AudioServer.get_bus_volume_db(amb_idx) < base_amb_db - 10.0, "1.20f Standalone mid-boot title screen applies Ambience duck")
	root.remove_child(tmp_ts)
	tmp_ts.free()
	_assert(absf(AudioServer.get_bus_volume_db(amb_idx) - base_amb_db) < 0.02 and absf(ValleyPocketUiTheme.get_boot_ambience_duck_db()) < 0.01, "1.20g Early free() mid-boot restores Ambience bus dB 1:1 cleanly")

	# =========================================================================
	# 2. Title -> Save Manager (0 extra disk reads) & Title -> Settings Guards
	# =========================================================================
	var sm = k.ui_root.save_manager_modal
	var cbefore: Dictionary = sm.get_slot_cache_stats()
	ts._activate_hit("saves")
	await process_frame
	var cstats: Dictionary = sm.get_slot_cache_stats()
	_assert(sm.is_open and sm.mode == "startup" and sm.can_return_to_title and sm._sub_mode == "import", "2.1 0-save '导入存档' opens SaveManager in startup import mode with return-to-title")
	_assert(int(cstats.get("disk_reads", -1)) == int(cbefore.get("disk_reads", 0)) and int(cstats.get("cache_hits", 0)) >= int(cbefore.get("cache_hits", 0)) + 1, "2.2 Opening SaveManager from Title performs 0 extra disk reads", cstats)
	_assert(ts._overlay_covered, "2.3 Title screen marks itself covered while SaveManager is open")
	sm.close_modal()
	await process_frame
	_assert(not sm.is_open and ts.is_open and not ts._overlay_covered, "2.4 Closing SaveManager returns cleanly to settled Title Screen")

	# Settings modal on Title Screen
	ts._activate_hit("settings")
	await process_frame
	var setm = k.ui_root.settings_modal
	_assert(setm != null and setm.is_open and ts._overlay_covered, "2.5 Settings button opens IsleSettingsModal over Title Screen")
	_assert(not ResourceLoader.has_cached("res://scripts/isle/agents/isle_resident_gateway.gd"), "2.6 Opening Settings on Title Screen keeps resident gateway uncached")
	setm.set_active_tab(1)
	setm._issue_token_for_selected()
	_assert("进入家园存档" in setm._feedback_text, "2.7 Startup Settings Tab 1 token action shows friendly guard message", setm._feedback_text)
	# P2-4: Live Ambience mute/unmute from "off" updates game.nature.muted immediately on Title Screen
	_assert(FileAccess.file_exists(audio_cfg_path) == had_audio_cfg and (not had_audio_cfg or FileAccess.get_file_as_bytes(audio_cfg_path) == orig_audio_bytes), "Boot, skip and UI sound cues leave audio settings untouched")
	# Restore the settings after explicitly exercising the persistence controls.
	var prev_amb: String = setm.ambience_level
	var prev_sfx: String = setm.sfx_level
	setm._set_ambience_level("off", false)
	_assert(game.nature != null and game.nature.muted, "2.7b Setting Ambience to 'off' mutes live nature audio")
	setm._set_ambience_level("medium", false)
	_assert(game.nature != null and not game.nature.muted, "2.7c Unmuting Ambience from 'off' unmutes live nature.muted immediately")
	var valid_vol_levels := ["off", "soft", "medium", "full"]
	var restore_amb := prev_amb if (prev_amb in valid_vol_levels) else "medium"
	var restore_sfx := prev_sfx if (prev_sfx in valid_vol_levels) else "medium"
	setm._set_ambience_level(restore_amb, false)
	setm._set_sfx_level(restore_sfx, false)
	if had_audio_cfg:
		var wf := FileAccess.open(audio_cfg_path, FileAccess.WRITE)
		if wf != null:
			wf.store_buffer(orig_audio_bytes)
			wf.close()
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(audio_cfg_path))
	var audio_restored_ok := (FileAccess.file_exists(audio_cfg_path) == had_audio_cfg) and ((not had_audio_cfg) or FileAccess.get_file_as_bytes(audio_cfg_path) == orig_audio_bytes)
	_assert(audio_restored_ok, "2.7d user://audio_settings.json restored byte-for-byte after audio test")
	setm.set_active_tab(1)
	await process_frame
	setm.close_modal()
	await process_frame
	_assert(not setm.is_open and ts.is_open and not ts._overlay_covered, "2.8 Closing Settings returns cleanly to settled Title Screen")

	# P2-2: Malformed non-String / traversal entries in v9 residents.order never error in summarize_world_dict
	var malformed_world := {
		"world_id": "malformed_test",
		"world_seed": 12345,
		"modules": {
			"onboarding": {"phase": "active", "player_name": "测试", "island_name": "净岛"},
			"residents": {
				"order": ["clover", {"bad": 1}, ["nested"], 42, "../evil", "UPPER", "res_valid"],
				"by_id": {
					"clover": {"role": "hero"},
					"res_valid": {"role": "resident", "display_name": "小青", "preset": "scholar"},
					"../evil": {"role": "resident", "display_name": "坏人"},
				},
			},
		},
	}
	var m_sum := IsleSaveScript.summarize_world_dict(malformed_world, 1781488800)
	var m_res: Array = m_sum.get("preview_residents", []) as Array
	var m_ids: Array[String] = []
	for mr in m_res:
		m_ids.append(String((mr as Dictionary).get("char_id", "")))
	_assert(m_ids == ["clover", "res_valid"], "2.9 P2-2 summarize_world_dict skips non-String and invalid char_id entries cleanly", m_ids)

	# =========================================================================
	# 3. 0-Save Multi-Resolution Layout & Truncation Audit (Desktop & Web)
	# =========================================================================
	var audit_resolutions := [
		Vector2(660, 414),
		Vector2(640, 360),
		Vector2(540, 360),
		Vector2(440, 276),
	]
	for web_mode in [false, true]:
		ts.force_web_ui_for_test = web_mode
		var mode_tag := "web" if web_mode else "desk"
		for vp_sz in audit_resolutions:
			ts.set_boot_time_for_preview(0.95)
			var a0 := await _audit_title_screen("0save_%s_s0_%dx%d" % [mode_tag, int(vp_sz.x), int(vp_sz.y)], ts, vp_sz)
			var a0_diags: Array = a0.get("terminal_diag_rects", []) as Array
			var a0_prompt: Rect2 = a0.get("terminal_prompt_rect", Rect2()) as Rect2
			var a0_diag_clear: bool = a0_diags.size() == 4 and (a0_diags[3] as Rect2).end.y <= a0_prompt.position.y - 4.0
			_assert(int(a0["overflow"]) == 0 and int(a0["internal_overlaps"]) == 0 and int(a0["terminal_overlaps"]) == 0 and a0_diag_clear and (a0["trunc_hits"] as Array).is_empty(), "3.1 0-save Stage 0 clean & non-overlapping CRT rows at %s %dx%d" % [mode_tag, int(vp_sz.x), int(vp_sz.y)], a0)
			ts.set_boot_time_for_preview(3.0)
			var a3 := await _audit_title_screen("0save_%s_s3_%dx%d" % [mode_tag, int(vp_sz.x), int(vp_sz.y)], ts, vp_sz)
			var plaque_r: Rect2 = a3.get("plaque_rect", Rect2()) as Rect2
			var wm_r3: Rect2 = a3.get("wordmark_rect", Rect2()) as Rect2
			_assert(int(a3["overflow"]) == 0 and int(a3["internal_overlaps"]) == 0 and wm_r3.has_area() and plaque_r.size.y <= 82.0 and not bool(a3["is_processing"]) and (a3["trunc_hits"] as Array).is_empty(), "3.2 0-save Stage 3 frameless Wordmark B + Robin clean at %s %dx%d" % [mode_tag, int(vp_sz.x), int(vp_sz.y)], a3)
			_assert(bool(a3["show_quit"]) == (not web_mode), "3.3 Quit button visibility matches platform (%s)" % mode_tag)
	ts.force_web_ui_for_test = false

	# =========================================================================
	# 4. New Homestead (Option 2 Pier Stage) -> Live Pier Actors & Multi-Res Audit -> Cancel Step 0
	# =========================================================================
	ts._activate_hit("primary")
	await process_frame
	await process_frame
	k = game.isle_kernel
	var ob0 = k.ui_root.onboarding_ui
	_assert(not k._startup_select_mode and k.onboarding.phase == "checkin" and ob0.visible and ob0.can_return_to_saves, "4.1 Clicking '开启新家园' enters Option 2 Onboarding Step 0")
	_assert(k.get_checkin_pier_preview_actors().size() == 1, "4.1b Onboarding Step 0 stages 1 live Hero actor on the 3D pier", k.get_checkin_pier_preview_actors().size())
	_assert(ob0._fitting_stage == null or not ob0._fitting_stage.visible, "4.1c Redundant in-card fitting stage stays hidden when live 3D pier backdrop is active")

	# Advancing Step 0 -> Step 1 stages Hero + Partner duo on the pier, and `↺ 转身` rotates them!
	var yaw0: float = float(k._checkin_pier_preview_yaw_deg)
	var yaw1: float = ob0.cycle_preview_yaw(1)
	_assert(absf(yaw1 - 45.0) < 0.1 and absf(float(k._checkin_pier_preview_yaw_deg) - 45.0) < 0.1 and absf(yaw1 - yaw0) > 10.0, "4.1d Clicking ↺ 转身 rotates live pier preview actors across 8 angles", [yaw0, yaw1, k._checkin_pier_preview_yaw_deg])
	ob0._on_next()
	await process_frame
	_assert(ob0.step == 1 and k.get_checkin_pier_preview_actors().size() == 2, "4.1e Onboarding Step 1 stages Hero + Partner duo (2 actors) on the 3D pier", k.get_checkin_pier_preview_actors().size())
	ob0.select_partner_preset("scholar")
	await process_frame
	_assert(k.get_checkin_pier_preview_actors().size() == 2, "4.1f Switching partner preset refreshes live 3D pier duo cleanly")

	# Multi-resolution layout + truncation audit across ALL 5 steps & ALL 4 viewport tiers in Option 2 right-docked mode!
	for ob_step in range(5):
		ob0.step = ob_step
		ob0._layout_dirty = true
		for ob_vp0 in [Vector2(660, 414), Vector2(640, 360), Vector2(540, 360), Vector2(440, 276)]:
			ob0.size = ob_vp0
			ob0._layout_dirty = true
			ob0._sync_controls()
			M.truncation_audit_hits.clear()
			M.truncation_audit_tag = "onboard_s%d_%dx%d" % [ob_step, int(ob_vp0.x), int(ob_vp0.y)]
			M.truncation_audit_enabled = true
			_force_draw_tree(ob0)
			await process_frame
			M.truncation_audit_enabled = false
			var t_hits: Array = M.truncation_audit_hits.duplicate()
			M.truncation_audit_hits.clear()
			var ola: Dictionary = ob0.get_layout_audit()
			var cr_o: Rect2 = ola.get("card_rect", Rect2()) as Rect2
			var docked_right: bool = cr_o.position.x >= ob_vp0.x * 0.42
			_assert(int(ola["overflow"]) == 0 and int(ola["internal_overlaps"]) == 0 and docked_right and t_hits.is_empty(), "4.1g Onboarding Option 2 Step %d clean right-docked at %dx%d" % [ob_step, int(ob_vp0.x), int(ob_vp0.y)], [ola, t_hits])
	ob0.step = 0
	ob0._sync_controls()
	ob0.step_changed.emit(0)
	await process_frame
	_assert(k.get_checkin_pier_preview_actors().size() == 1, "4.1h Returning to Step 0 restores solo Hero actor on the 3D pier")
	var pier_reg_ids: Array[String] = k._checkin_pier_preview_reg_ids.duplicate()
	var shared_reg0 := ValleyCharacterRegistry.get_shared(game.catalog)

	k.ui_root.onboarding_ui._on_back()
	await process_frame
	await process_frame
	k = game.isle_kernel
	ts = k.ui_root.title_screen
	var pier_leaks: Array[String] = []
	for prid in pier_reg_ids:
		if shared_reg0.has_character(prid):
			pier_leaks.append(prid)
	_assert(k._startup_select_mode and k._startup_title_mode and ts.is_open and ts.stage == IsleTitleScreenScript.STAGE_SETTLED, "4.2 Cancelling Onboarding Step 0 returns directly to settled Title Screen")
	_assert(k.save_store.list_slots().is_empty() and k.get_startup_dock_preview_actors().is_empty() and k.get_checkin_pier_preview_actors().is_empty() and pier_leaks.is_empty(), "4.3 Cancelled draft leaves 0 orphan slots, 0 dock/pier actors, and 0 leaked preview registry IDs", pier_leaks)

	# P2-5: If delete_unstarted_slot fails (e.g. draft_changed), cancelling Step 0 surfaces an error and does NOT silently jump back!
	ts._activate_hit("primary")
	await process_frame
	await process_frame
	k = game.isle_kernel
	var fail_slot := String(k.session.slot_name)
	var bumped_save: Dictionary = k.save_store.save_slot_atomic(fail_slot, k.session.export_world_dict(), k.session.save_generation + 5, k.session.save_generation)
	_assert(bool(bumped_save.get("ok", false)), "4.4 P2-5 bump draft generation to simulate draft_changed conflict", bumped_save)
	k.ui_root.onboarding_ui._on_back()
	await process_frame
	await process_frame
	_assert(game.isle_kernel == k and not k._startup_select_mode and k.onboarding.phase == "checkin", "4.5 P2-5 failed draft delete keeps user safely in Boarding Pass without silently jumping away")
	_assert(k.ui_root.onboarding_ui.feedback_is_error and "未能删除登记草稿" in k.ui_root.onboarding_ui.feedback_text, "4.5b P2-5 failed draft delete shows visible error feedback directly on Boarding Pass UI", k.ui_root.onboarding_ui.feedback_text)
	# Verify feedback banner on onboarding_ui has ZERO overlap against footer buttons, _dev_wardrobe_rect, portrait, studio, and reset button across all 4 tiers!
	var ob_ui = k.ui_root.onboarding_ui
	for ob_vp in [Vector2(660, 414), Vector2(640, 360), Vector2(540, 360), Vector2(440, 276)]:
		ob_ui.size = ob_vp
		ob_ui._layout_dirty = true
		ob_ui._sync_controls()
		var ob_la: Dictionary = ob_ui.get_layout_audit()
		var fb_r: Rect2 = ob_la.get("feedback_rect", Rect2()) as Rect2
		var card_r: Rect2 = ob_la.get("card_rect", Rect2()) as Rect2
		var lcd_r: Rect2 = ob_la.get("lcd_rect", Rect2()) as Rect2
		var turn_r: Rect2 = ob_la.get("turn_btn_rect", Rect2()) as Rect2
		var back_r: Rect2 = Rect2(ob_ui._back_btn.position, ob_ui._back_btn.size)
		var next_r: Rect2 = Rect2(ob_ui._next_btn.position, ob_ui._next_btn.size)
		var dw_r: Rect2 = ob_ui._dev_wardrobe_rect
		var st_r: Rect2 = ob_ui._studio_rect
		var rst_r: Rect2 = ob_ui._reset_avatar_rect
		var pt_r: Rect2 = ob_ui._step0_port_rect
		var no_hit: bool = (
			fb_r.has_area()
			and card_r.encloses(fb_r)
			and (not lcd_r.has_area() or not fb_r.intersects(lcd_r))
			and (not turn_r.has_area() or not turn_r.intersects(card_r))
			and (not dw_r.has_area() or not fb_r.intersects(dw_r))
			and not fb_r.intersects(back_r)
			and not fb_r.intersects(next_r)
			and not fb_r.intersects(st_r)
			and st_r.end.y <= fb_r.position.y - 4.0
			and (not rst_r.has_area() or not fb_r.intersects(rst_r))
			and (not pt_r.has_area() or not fb_r.intersects(pt_r))
			and int(ob_la["overflow"]) == 0
			and int(ob_la["internal_overlaps"]) == 0
		)
		_assert(no_hit, "4.5c Onboarding feedback banner zero-overlap at %dx%d" % [int(ob_vp.x), int(ob_vp.y)], [fb_r, lcd_r, dw_r, back_r, next_r, st_r, ob_la])

	# Also verify unified Step 0 cancel failure behavior in --isle-save-select mode (non-title)!
	var prev_bwt: bool = game._booted_with_title
	game._booted_with_title = false
	ob_ui.set_feedback("", false)
	ob_ui._on_back()
	await process_frame
	await process_frame
	_assert(game.isle_kernel == k and k.onboarding.phase == "checkin" and ob_ui.feedback_is_error and "未能删除登记草稿" in ob_ui.feedback_text, "4.5d Unified Step 0 cancel failure also keeps user safely on Step 0 with visible error in --isle-save-select mode")
	game._booted_with_title = prev_bwt
	_assert(game.isle_kernel.save_store.delete_slot(fail_slot).ok, "4.6 P2-5 clean up simulated conflict slot")
	game.open_isle_startup_title("", _tmp_root, true)
	await process_frame
	k = game.isle_kernel
	ts = k.ui_root.title_screen

	# =========================================================================
	# 5. Multi-Resident Island Save (3 Residents: clover + starter_uchi + res_3)
	# =========================================================================
	ts._activate_hit("primary")
	await process_frame
	await process_frame
	k = game.isle_kernel
	var slot_island := String(k.session.slot_name)
	k.ui_root.onboarding_ui.chosen_lake = false
	k._on_checkin_completed("小满", "clover", "north", 0)
	k.ui_root.dialogue.close_dialogue()

	var setup_isl: Dictionary = k.session.commit_op("player", "setup_island_outfits", func() -> Dictionary:
		k.onboarding.island_name = "海风岛"
		k.tile_map.island_name = "海风岛"
		k.closet.bootstrap_from_recipe(k._get_player_base_recipe())
		k.closet.grant_garment("hoodie_casual", 2)
		k.closet.equip_garment("outfit", "hoodie_casual", 2)
		var partner_st = k.residents.get_resident("starter_uchi")
		if partner_st != null:
			partner_st.closet.bootstrap_from_recipe(IsleOnboardingScript.get_partner_preset_recipe(k.villagers.partner_preset))
			partner_st.closet.grant_garment("top_sailor", 1)
			partner_st.closet.equip_garment("top", "top_sailor", 1)
		return {"ok": true}
	)
	_assert(bool(setup_isl.get("ok", false)), "5.1 Ocean Island hero + partner outfits committed", setup_isl)

	var r3_rec := IsleOnboardingScript.get_partner_preset_recipe("scholar")
	var cr3: Dictionary = k.create_resident("星野", r3_rec, "scholar")
	_assert(bool(cr3.get("ok", false)), "5.2 Created 3rd permanent resident '星野' on Island save", cr3)
	var r3_cid := String(cr3.get("char_id", ""))
	if not r3_cid.is_empty():
		k.session.commit_op("player", "dress_r3", func() -> Dictionary:
			var r3_st = k.residents.get_resident(r3_cid)
			if r3_st != null:
				r3_st.closet.grant_garment("top_trench", 0)
				r3_st.closet.equip_garment("top", "top_trench", 0)
			return {"ok": true}
		)
	var save1: Dictionary = k.manual_save_now()
	_assert(bool(save1.get("ok", false)), "5.3 Saved 3-resident Ocean Island slot", save1)

	# Return from in-game to Title Screen (skip_boot = true)
	k.request_return_to_startup()
	await process_frame
	await process_frame
	k = game.isle_kernel
	ts = k.ui_root.title_screen
	var isl_actors: Array = k.get_startup_dock_preview_actors()
	var isl_spacing := _check_pairwise_spacing(isl_actors, 1.10)
	var isl_lines: Array[String] = ts._build_terminal_lines()

	_assert(k._startup_select_mode and k._startup_title_mode and ts.is_open and ts.stage == IsleTitleScreenScript.STAGE_SETTLED, "5.4 In-game return lands on settled Title Screen (skip_boot)")
	_assert(not k.tile_map.is_lake(), "5.5 Title preview generates Ocean Island landform for Island save")
	_assert(isl_actors.size() == 3, "5.6 Ocean Island dock stages ALL 3 residents", isl_actors.size())
	_assert(bool(isl_spacing["ok"]), "5.7 All 3 Island dock residents are grounded above water & spaced >= 1.10m", isl_spacing)
	_assert(String(ts.get_layout_audit().get("primary_label", "")) == "继续家园 · 小满", "5.8 Primary CTA shows '继续家园 · 小满'", ts.get_layout_audit())
	_assert(ts._saves_btn_label() == "存档 1/3", "5.9 Secondary saves button shows '存档 1/3'")
	_assert(isl_lines[0] == "像素视口与光影管线已就绪" and isl_lines[1] == "四季天象与环境音景已校准" and isl_lines[2] == "本地存档 · 海风岛" and isl_lines[3] == "海岛航站 · 实时潮汐已同步", "5.10 Terminal diagnostics match Option 2 copy for Island save", isl_lines)
	_assert(_count_world_roots(game.sub_viewport) == 1, "5.11 Exactly 1 world root in SubViewport after return to Title", _count_world_roots(game.sub_viewport))

	# =========================================================================
	# 6. Multi-Resident Lake Save (4 Residents) + Live Save Manager Morphing
	# =========================================================================
	ts._activate_hit("saves")
	await process_frame
	k.request_create_new_slot()
	await process_frame
	await process_frame
	k = game.isle_kernel
	var slot_lake := String(k.session.slot_name)
	k.ui_root.onboarding_ui.chosen_lake = true
	k._on_checkin_completed("青禾", "yuzu", "south", 1)
	k.ui_root.dialogue.close_dialogue()

	k.session.commit_op("player", "setup_lake_island_name", func() -> Dictionary:
		k.onboarding.island_name = "松烟湖"
		k.tile_map.island_name = "松烟湖"
		k.closet.bootstrap_from_recipe(k._get_player_base_recipe())
		k.closet.grant_garment("dress_linen", 1)
		k.closet.equip_garment("outfit", "dress_linen", 1)
		return {"ok": true}
	)
	var cr_l3: Dictionary = k.create_resident("洛白", IsleOnboardingScript.get_partner_preset_recipe("night_wolf"), "night_wolf")
	var cr_l4: Dictionary = k.create_resident("阿橘", IsleOnboardingScript.get_partner_preset_recipe("silver_rose"), "silver_rose")
	_assert(bool(cr_l3.get("ok", false)) and bool(cr_l4.get("ok", false)), "6.1 Created 3rd & 4th residents on Lake District save")
	var save2: Dictionary = k.manual_save_now()
	_assert(bool(save2.get("ok", false)), "6.2 Saved 4-resident Lake District slot", save2)

	k.request_return_to_startup()
	await process_frame
	await process_frame
	k = game.isle_kernel
	ts = k.ui_root.title_screen
	var lake_actors: Array = k.get_startup_dock_preview_actors()
	var lake_spacing := _check_pairwise_spacing(lake_actors, 1.10)
	var lake_lines: Array[String] = ts._build_terminal_lines()

	_assert(k.tile_map.is_lake(), "6.3 Title preview generates Lake District landform for Lake save")
	_assert(lake_actors.size() == 4, "6.4 Lake District dock stages ALL 4 residents", lake_actors.size())
	_assert(bool(lake_spacing["ok"]), "6.5 All 4 Lake dock residents are grounded above water & spaced >= 1.10m", lake_spacing)
	_assert(String(ts.get_layout_audit().get("primary_label", "")) == "继续家园 · 青禾", "6.6 Primary CTA shows '继续家园 · 青禾'")
	_assert(ts._saves_btn_label() == "存档 2/3", "6.7 Secondary saves button shows '存档 2/3'")
	_assert(lake_lines[1] == "四季天象与环境音景已校准" and lake_lines[2] == "本地存档 · 松烟湖" and lake_lines[3] == "湖区航站 · 实时潮汐已同步", "6.8 Terminal diagnostics match Option 2 copy for Lake save", lake_lines)

	# Multi-resolution audit with existing saves (both Stage 0 & Stage 3, Desktop & Web)
	for web_mode2 in [false, true]:
		ts.force_web_ui_for_test = web_mode2
		var mtag2 := "web" if web_mode2 else "desk"
		for vp_sz2 in audit_resolutions:
			ts.set_boot_time_for_preview(0.95)
			var b0 := await _audit_title_screen("saved_%s_s0_%dx%d" % [mtag2, int(vp_sz2.x), int(vp_sz2.y)], ts, vp_sz2)
			_assert(int(b0["overflow"]) == 0 and int(b0["internal_overlaps"]) == 0 and (b0["trunc_hits"] as Array).is_empty(), "6.9 Saved Stage 0 clean at %s %dx%d" % [mtag2, int(vp_sz2.x), int(vp_sz2.y)], b0)
			ts.set_boot_time_for_preview(3.0)
			var b3 := await _audit_title_screen("saved_%s_s3_%dx%d" % [mtag2, int(vp_sz2.x), int(vp_sz2.y)], ts, vp_sz2)
			_assert(int(b3["overflow"]) == 0 and int(b3["internal_overlaps"]) == 0 and (b3["trunc_hits"] as Array).is_empty(), "6.10 Saved Stage 3 clean at %s %dx%d" % [mtag2, int(vp_sz2.x), int(vp_sz2.y)], b3)
	ts.force_web_ui_for_test = false

	# Live switching preview slot inside Save Manager updates biome AND resident count dynamically in a SINGLE regen!
	ts._activate_hit("saves")
	await process_frame
	sm = k.ui_root.save_manager_modal

	# 6.10b 3-Bay Horizontal Cartridge Deck geometry + KEY_LEFT/KEY_RIGHT navigation + 4-tier layout & truncation audit
	for sm_vp in [Vector2(660, 414), Vector2(640, 360), Vector2(540, 360), Vector2(440, 276)]:
		sm.size = sm_vp
		sm._layout_dirty = true
		sm._compute_layout()
		M.truncation_audit_hits.clear()
		M.truncation_audit_tag = "cartridge_saves_%dx%d" % [int(sm_vp.x), int(sm_vp.y)]
		M.truncation_audit_enabled = true
		_force_draw_tree(sm)
		await process_frame
		M.truncation_audit_enabled = false
		var sm_thits: Array = M.truncation_audit_hits.duplicate()
		M.truncation_audit_hits.clear()
		var sm_la: Dictionary = sm.get_layout_audit()
		var crs: Array = sm._card_rects
		var horiz_ok: bool = (
			crs.size() == 3
			and (crs[0]["rect"] as Rect2).position.x < (crs[1]["rect"] as Rect2).position.x
			and (crs[1]["rect"] as Rect2).position.x < (crs[2]["rect"] as Rect2).position.x
			and absf((crs[0]["rect"] as Rect2).position.y - (crs[1]["rect"] as Rect2).position.y) < 1.0
		)
		_assert(horiz_ok and int(sm_la["overflow"]) == 0 and int(sm_la["internal_overlaps"]) == 0 and sm_thits.is_empty(), "6.10b 3-bay horizontal cartridge deck clean at %dx%d" % [int(sm_vp.x), int(sm_vp.y)], [sm_la, sm_thits])
	sm.size = Vector2(660, 414)
	sm._layout_dirty = true
	sm._compute_layout()
	sm.select_slot_by_id("slot_1")
	var k_right := InputEventKey.new()
	k_right.keycode = KEY_RIGHT
	k_right.pressed = true
	sm._unhandled_input(k_right)
	var after_right: int = sm.selected_index
	var k_left := InputEventKey.new()
	k_left.keycode = KEY_LEFT
	k_left.pressed = true
	sm._unhandled_input(k_left)
	_assert(after_right == 1 and sm.selected_index == 0, "6.10c KEY_RIGHT / KEY_LEFT navigate horizontally across 3 cartridge bays", [after_right, sm.selected_index])
	sm.select_slot_by_id(slot_lake)
	await process_frame
	var regen_before_isl: int = int(k._startup_preview_regen_count)
	sm.select_slot_by_id(slot_island)
	await process_frame
	_assert(not k.tile_map.is_lake() and k.get_startup_dock_preview_actors().size() == 3, "6.11 Selecting Island slot in SaveManager morphs live vista to Island + 3 dock residents", k.get_startup_dock_preview_actors().size())
	_assert(int(k._startup_preview_regen_count) == regen_before_isl + 1, "6.11b P2-1 Switching Lake -> Island regenerates terrain AT MOST ONCE", [regen_before_isl, k._startup_preview_regen_count])
	var regen_before_lk: int = int(k._startup_preview_regen_count)
	sm.select_slot_by_id(slot_lake)
	await process_frame
	_assert(k.tile_map.is_lake() and k.get_startup_dock_preview_actors().size() == 4, "6.12 Selecting Lake slot in SaveManager morphs live vista to Lake + 4 dock residents", k.get_startup_dock_preview_actors().size())
	_assert(int(k._startup_preview_regen_count) == regen_before_lk + 1, "6.12b P2-1 Switching Island -> Lake regenerates terrain AT MOST ONCE", [regen_before_lk, k._startup_preview_regen_count])
	var prev_reg_ids: Array[String] = k._startup_dock_preview_reg_ids.duplicate()
	var shared_reg := ValleyCharacterRegistry.get_shared(game.catalog)
	_assert(prev_reg_ids.size() == 4 and shared_reg.has_character(prev_reg_ids[0]), "6.12c P2-6 Preview registry IDs are tracked while staged on dock", prev_reg_ids)

	# P2-1 edge case: highlighting an EMPTY slot ('slot_3') while SaveManager is open switches vista to default North Island + 0 dock actors,
	# and closing SaveManager back to TitleScreen restores the existing South Lake slot + 4 dock actors!
	sm.select_slot_by_id("slot_3")
	await process_frame
	_assert(not k.tile_map.is_lake() and k.tile_map.hemisphere == "north" and k.get_startup_dock_preview_actors().is_empty(), "6.12d P2-1 Selecting empty slot_3 in SaveManager resets vista to North Island + 0 dock actors", [k.tile_map.is_lake(), k.tile_map.hemisphere, k.get_startup_dock_preview_actors().size()])
	# Also verify failed empty-slot transition in finish_slot_transition() syncs background vista to the selected empty slot!
	sm.select_slot_by_id(slot_lake)
	await process_frame
	sm.selected_index = 2 # empty slot_3 without emitting preview yet (mirrors direct card_2 click)
	sm.finish_slot_transition({"ok": false, "reason": "simulated_slot_unavailable"})
	await process_frame
	_assert(not k.tile_map.is_lake() and k.tile_map.hemisphere == "north" and k.get_startup_dock_preview_actors().is_empty(), "6.12f Failed empty-slot transition in finish_slot_transition syncs vista to selected empty slot")
	sm.close_modal()
	await process_frame
	_assert(k.tile_map.is_lake() and k.tile_map.hemisphere == "south" and k.get_startup_dock_preview_actors().size() == 4, "6.12e P2-1 Closing SaveManager back to TitleScreen restores South Lake slot + 4 dock actors", [k.tile_map.is_lake(), k.tile_map.hemisphere, k.get_startup_dock_preview_actors().size()])
	prev_reg_ids = k._startup_dock_preview_reg_ids.duplicate()

	# Clicking primary CTA enters Lake slot directly and tears down preview dock actors & temporary registry entries with 0 leaks
	var p27_allowed := ValleyPocketUiTheme._sfx_audio_allowed
	var p27_muted := ValleyPocketUiTheme.sfx_muted
	var p27_level := ValleyPocketUiTheme.sfx_volume_level
	ValleyPocketUiTheme._sfx_audio_allowed = 1
	ValleyPocketUiTheme.sfx_muted = false
	ValleyPocketUiTheme.sfx_volume_level = "medium"
	ValleyPocketUiTheme._last_ui_sfx_kind = ""
	ts._activate_hit("primary")
	_assert(ts._transition_pending and ValleyPocketUiTheme._last_ui_sfx_kind != "title_depart", "6.13a P2-7 Live Title primary CTA defers title_depart until kernel slot transition succeeds", ValleyPocketUiTheme._last_ui_sfx_kind)
	await process_frame
	await process_frame
	k = game.isle_kernel
	_assert(ValleyPocketUiTheme._last_ui_sfx_kind == "title_depart", "6.13c P2-7 Confirmed live Title slot transition plays title_depart on host root", ValleyPocketUiTheme._last_ui_sfx_kind)
	ValleyPocketUiTheme.sfx_muted = p27_muted
	ValleyPocketUiTheme.sfx_volume_level = p27_level
	ValleyPocketUiTheme._sfx_audio_allowed = p27_allowed
	_assert(not k._startup_select_mode and k.session.slot_name == slot_lake and k.get_startup_dock_preview_actors().is_empty(), "6.13 Clicking '继续家园 · 青禾' enters Lake slot and clears dock preview actors")
	var leaked_reg_ids: Array[String] = []
	for pid in prev_reg_ids:
		if shared_reg.has_character(pid):
			leaked_reg_ids.append(pid)
	_assert(leaked_reg_ids.is_empty(), "6.13b P2-6 All temporary isle_title_prev_* records evicted from ValleyCharacterRegistry on exit", leaked_reg_ids)
	_assert(_count_world_roots(game.sub_viewport) == 1, "6.14 Exactly 1 world root in SubViewport after entering Lake slot", _count_world_roots(game.sub_viewport))

	# The header save goes through the live kernel commit. Only successful writes
	# should acknowledge a seal. Export the same world inside the temporary root.
	var allowed := ValleyPocketUiTheme._sfx_audio_allowed
	var muted := ValleyPocketUiTheme.sfx_muted
	var level := ValleyPocketUiTheme.sfx_volume_level
	ValleyPocketUiTheme._sfx_audio_allowed = 1
	ValleyPocketUiTheme.sfx_muted = false
	ValleyPocketUiTheme.sfx_volume_level = "medium"
	k.open_save_manager()
	sm = k.ui_root.save_manager_modal
	var generation: int = k.session.save_generation
	sm._activate_hit("hdr_save")
	_assert(k.session.save_generation > generation and ValleyPocketUiTheme._last_ui_sfx_kind == "cart_write_seal", "6.15 Committed manual save plays a seal")
	sm.select_slot_by_id(slot_island)
	var export_result: Dictionary = sm.trigger_export_selected(_tmp_root.path_join("audio_check.mvsave.json"))
	_assert(export_result.ok and ValleyPocketUiTheme._last_ui_sfx_kind == "cart_write_seal", "6.16 Export success plays a seal", export_result)
	# P2-3: In-game mode selecting empty slot_3 elevates 新建家园 to single Coral primary CTA
	sm.select_slot_by_id(slot_lake)
	_assert(not sm.is_new_slot_primary_cta(), "6.17 P2-3 In-game occupied slot keeps 新建家园 secondary")
	sm.select_slot_by_id("slot_3")
	_assert(sm.is_new_slot_primary_cta() and String(sm._primary_cta_spec(sm.get_selected_slot()).get("tone", "")) == "coral", "6.18 P2-3 In-game empty slot elevates 新建家园 to Coral primary CTA")
	# P1: In-game manual save in Web async mode defers cart_write_seal until save_synced (and suppresses on save_sync_failed & stale modal reopen)
	sm.select_slot_by_id(slot_lake)
	sm.simulate_web_persist_for_test = true
	ValleyPocketUiTheme._last_ui_sfx_kind = ""
	sm._activate_hit("hdr_save")
	_assert(k._pending_manual_save_count == 1 and ValleyPocketUiTheme._last_ui_sfx_kind != "cart_write_seal", "6.19 P1 Web manual save defers cart_write_seal until save_synced", ValleyPocketUiTheme._last_ui_sfx_kind)
	k._on_web_lifecycle_flush(["save_sync_failed"])
	_assert(k._pending_manual_save_count == 0 and ValleyPocketUiTheme._last_ui_sfx_kind == "cancel", "6.20 P1 Web manual save_sync_failed plays cancel and suppresses seal", ValleyPocketUiTheme._last_ui_sfx_kind)
	ValleyPocketUiTheme._last_ui_sfx_kind = ""
	sm._activate_hit("hdr_save")
	_assert(k._pending_manual_save_count == 1 and ValleyPocketUiTheme._last_ui_sfx_kind != "cart_write_seal", "6.21 P1 Second Web manual save defers seal cleanly")
	k._on_web_lifecycle_flush(["save_synced"])
	_assert(k._pending_manual_save_count == 0 and ValleyPocketUiTheme._last_ui_sfx_kind == "cart_write_seal", "6.22 P1 Web manual save_synced plays cart_write_seal", ValleyPocketUiTheme._last_ui_sfx_kind)
	# P1-B: Closing & reopening SaveManager before late save_synced arrives suppresses stale seal and feedback overwrite
	sm._activate_hit("hdr_save")
	_assert(k._pending_manual_save_count == 1, "6.22b P1-B Third Web manual save armed before close/reopen")
	sm.close_modal()
	k.open_save_manager()
	sm = k.ui_root.save_manager_modal
	sm.simulate_web_persist_for_test = true
	sm.set_feedback("重开后保持原样", false)
	ValleyPocketUiTheme._last_ui_sfx_kind = ""
	k._on_web_lifecycle_flush(["save_synced"])
	_assert(k._pending_manual_save_count == 0 and ValleyPocketUiTheme._last_ui_sfx_kind != "cart_write_seal" and sm._feedback_text == "重开后保持原样", "6.22c P1-B Late save_synced after modal close/reopen suppresses stale seal and preserves new feedback", [ValleyPocketUiTheme._last_ui_sfx_kind, sm._feedback_text])
	sm.simulate_web_persist_for_test = false
	sm.close_modal()
	ValleyPocketUiTheme.sfx_muted = muted
	ValleyPocketUiTheme.sfx_volume_level = level
	ValleyPocketUiTheme._sfx_audio_allowed = allowed

	# P2-2: Centered fallback (use_live_3d_backdrop == false) Step 1 & Step 4 layout clean at 440x276
	var ob_fb := IsleOnboardingUi.new()
	ob_fb.size = Vector2(440, 276)
	root.add_child(ob_fb)
	ob_fb.use_live_3d_backdrop = false
	ob_fb.open_checkin()
	ob_fb.use_live_3d_backdrop = false
	ob_fb.step = 1
	ob_fb._layout_dirty = true
	ob_fb._sync_controls()
	var fb_st1: Rect2 = ob_fb._partner_studio_rect
	var fb_bk1 := Rect2(ob_fb._back_btn.position, ob_fb._back_btn.size)
	_assert(fb_st1.end.y <= fb_bk1.position.y - 6.0 and not fb_st1.intersects(fb_bk1), "6.23 P2-2 Centered fallback Step 1 left column clears footer at 440x276", [fb_st1, fb_bk1])
	ob_fb.step = 4
	ob_fb._layout_dirty = true
	ob_fb._sync_controls()
	var fb_st4: Rect2 = ob_fb._studio_rect
	var fb_bk4 := Rect2(ob_fb._back_btn.position, ob_fb._back_btn.size)
	_assert(fb_st4.end.y <= fb_bk4.position.y - 6.0 and not fb_st4.intersects(fb_bk4), "6.24 P2-2 Centered fallback Step 4 left column clears footer at 440x276", [fb_st4, fb_bk4])
	ob_fb.free()

	# P2-4: Studio check-in preview records ('isle_checkin_preview' & 'isle_partner_checkin_preview') are evicted on check-in teardown
	var reg_chk := ValleyCharacterRegistry.get_shared(game.catalog)
	IsleCloset.bake_live_player_record(IsleOnboardingScript.get_preset_base_recipe("clover"), null, null, reg_chk, "麦麦", "isle_checkin_preview")
	IsleCloset.bake_live_player_record(IsleOnboardingScript.get_partner_preset_recipe("scholar"), null, null, reg_chk, "搭档", "isle_partner_checkin_preview")
	_assert(reg_chk.has_character("isle_checkin_preview") and reg_chk.has_character("isle_partner_checkin_preview"), "6.25 P2-4 Studio checkin preview records exist before teardown")
	k._clear_checkin_pier_preview_actors()
	_assert(not reg_chk.has_character("isle_checkin_preview") and not reg_chk.has_character("isle_partner_checkin_preview"), "6.26 P2-4 _clear_checkin_pier_preview_actors evicts both studio checkin preview records")

	# P2-6: Desktop cold start applies persisted user://audio_settings.json BEFORE boot_isle_kernel() opens TitleScreen
	var p26_f := FileAccess.open(audio_cfg_path, FileAccess.WRITE)
	if p26_f != null:
		p26_f.store_string(JSON.stringify({"sfx_muted": true, "sfx_volume": "off", "ambience_muted": true, "ambience_volume": "off"}))
		p26_f.close()
	ValleyPocketUiTheme.sfx_muted = false
	ValleyPocketUiTheme.sfx_volume_level = "medium"
	var cold_host := _P26AudioOrderHost.new()
	cold_host.name = "ColdStartAudioOrderHost"
	cold_host._isle_custom_save_root = _tmp_root.path_join("cold_p26")
	DirAccess.make_dir_recursive_absolute(cold_host._isle_custom_save_root)
	root.add_child(cold_host)
	await process_frame
	_assert(cold_host.saw_boot and cold_host.sfx_muted_at_boot and cold_host.sfx_level_at_boot == "off" and cold_host.nature_muted_at_boot, "6.27 P2-6 Desktop cold start applies persisted audio settings strictly BEFORE boot_isle_kernel()", [cold_host.saw_boot, cold_host.sfx_muted_at_boot, cold_host.sfx_level_at_boot, cold_host.nature_muted_at_boot])
	cold_host.queue_free()
	await process_frame

	# P2-5: Separate explicit app reduced_motion from live system prefers-reduced-motion:
	# With NO reduced_motion key in audio_settings.json, opening IsleSettingsModal & tweaking audio volume
	# MUST NOT latch IsleMotion.reduced_motion or bake "reduced_motion" to disk, so flipping OS prefers-reduced-motion OFF wakes Robin!
	var prev_rm_app := IsleMotionScript.reduced_motion
	IsleMotionScript.reduced_motion = false
	var p25_f := FileAccess.open(audio_cfg_path, FileAccess.WRITE)
	if p25_f != null:
		p25_f.store_string(JSON.stringify({"ambience_volume": "medium", "sfx_volume": "medium"}))
		p25_f.close()
	var p25_set := IsleSettingsModal.new()
	root.add_child(p25_set)
	p25_set.open_modal("", false)
	p25_set._set_ambience_level("soft", false)
	var saved_p25: Variant = JSON.parse_string(FileAccess.get_file_as_string(audio_cfg_path))
	var baked_rm := (saved_p25 is Dictionary) and (saved_p25 as Dictionary).has("reduced_motion")
	_assert(not IsleMotionScript.reduced_motion and not baked_rm, "6.27b P2-5 Settings load & volume edit never latch or bake transient system reduced_motion", [IsleMotionScript.reduced_motion, saved_p25])
	p25_set.close_modal()
	p25_set.queue_free()
	var p25_ts := IsleTitleScreenScript.new()
	p25_ts.size = Vector2(660, 414)
	root.add_child(p25_ts)
	p25_ts._perch_robin._allow_process_in_headless_for_test = true
	p25_ts._web_rm_state_override_for_test = 1
	p25_ts.open_title([], "", true)
	_assert(bool(p25_ts._perch_robin.get_pose_state().get("reduced_motion", false)) and not p25_ts._perch_robin.is_processing(), "6.27c P2-5 System reduced-motion=1 pauses Robin without latching app override")
	p25_ts._web_rm_state_override_for_test = 0
	p25_ts.refresh_effective_reduced_motion()
	_assert(not bool(p25_ts._perch_robin.get_pose_state().get("reduced_motion", true)) and p25_ts._perch_robin.is_processing(), "6.27d P2-5 Flipping system reduced-motion=0 after Settings open wakes Robin live")
	p25_ts._perch_robin._allow_process_in_headless_for_test = false
	p25_ts.queue_free()
	IsleMotionScript.reduced_motion = prev_rm_app

	# P1-A kernel guard + P2-7 mid-boot teardown failure plays cancel on surviving host!
	k.save_store.mark_slot_web_unconfirmed("slot_3", "recover_slot", slot_island)
	var unconf_sw: Dictionary = k.request_switch_to_slot("slot_3")
	_assert(not bool(unconf_sw.get("ok", true)) and String(unconf_sw.get("reason", "")) == "slot_persist_unconfirmed", "6.27e P1-A IsleKernel.request_switch_to_slot blocks entering web_unconfirmed slot", unconf_sw)
	k.save_store.clear_slot_web_unconfirmed("slot_3")
	# Simulate Title Screen switching into a slot that exists on disk but fails mid-boot after tearing down old kernel/title!
	game.open_isle_startup_title(slot_island, _tmp_root, true)
	await process_frame
	k = game.isle_kernel
	var ts_fail = k.ui_root.title_screen
	var corrupt_pf := FileAccess.open(k.save_store.primary_path(slot_island), FileAccess.WRITE)
	if corrupt_pf != null:
		corrupt_pf.store_string("{broken_mid_boot_json")
		corrupt_pf.close()
	var island_bak := String(k.save_store.backup_path(slot_island))
	if FileAccess.file_exists(island_bak):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(island_bak))
	var f_allowed := ValleyPocketUiTheme._sfx_audio_allowed
	var f_muted := ValleyPocketUiTheme.sfx_muted
	var f_level := ValleyPocketUiTheme.sfx_volume_level
	ValleyPocketUiTheme._sfx_audio_allowed = 1
	ValleyPocketUiTheme.sfx_muted = false
	ValleyPocketUiTheme.sfx_volume_level = "medium"
	ValleyPocketUiTheme._last_ui_sfx_kind = ""
	ValleyPocketUiTheme._last_ui_sfx_ms = 0
	ts_fail._activate_hit("primary")
	await process_frame
	await process_frame
	_assert(ValleyPocketUiTheme._last_ui_sfx_kind == "cancel", "6.27f P2-7 Failed Title slot switch after kernel/UI teardown still plays cancel from surviving host", ValleyPocketUiTheme._last_ui_sfx_kind)
	# Also verify SaveManagerModal mid-boot teardown failure plays cancel from surviving host!
	k = game.isle_kernel
	var sm_fail = k.ui_root.save_manager_modal
	sm_fail.select_slot_by_id(slot_lake)
	var corrupt_lake_pf := FileAccess.open(k.save_store.primary_path(slot_lake), FileAccess.WRITE)
	if corrupt_lake_pf != null:
		corrupt_lake_pf.store_string("{broken_lake_mid_boot")
		corrupt_lake_pf.close()
	var lake_bak := String(k.save_store.backup_path(slot_lake))
	if FileAccess.file_exists(lake_bak):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(lake_bak))
	ValleyPocketUiTheme._last_ui_sfx_kind = ""
	ValleyPocketUiTheme._last_ui_sfx_ms = 0
	sm_fail._activate_hit("primary_cta")
	await process_frame
	await process_frame
	_assert(ValleyPocketUiTheme._last_ui_sfx_kind == "cancel", "6.27g P2-7 Failed SaveManager slot switch after kernel/UI teardown still plays cancel from surviving host", ValleyPocketUiTheme._last_ui_sfx_kind)
	ValleyPocketUiTheme.sfx_muted = f_muted
	ValleyPocketUiTheme.sfx_volume_level = f_level
	ValleyPocketUiTheme._sfx_audio_allowed = f_allowed
	k = game.isle_kernel
	# Restore exact original user://audio_settings.json bytes (or absence)
	if had_audio_cfg:
		var rf_end := FileAccess.open(audio_cfg_path, FileAccess.WRITE)
		if rf_end != null:
			rf_end.store_buffer(orig_audio_bytes)
			rf_end.close()
	elif FileAccess.file_exists(audio_cfg_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(audio_cfg_path))
	game._apply_saved_audio_settings()
	var end_cfg_match := (FileAccess.file_exists(audio_cfg_path) == had_audio_cfg) and ((not had_audio_cfg) or FileAccess.get_file_as_bytes(audio_cfg_path) == orig_audio_bytes)
	_assert(end_cfg_match, "6.28 Exact user://audio_settings.json state restored 1:1 after P2-6 cold-start check")

	# Clean up
	for sfx_p in ValleyPocketUiTheme._sfx_players:
		if sfx_p != null and is_instance_valid(sfx_p):
			sfx_p.stop()
			sfx_p.stream = null
			sfx_p.queue_free()
	ValleyPocketUiTheme._sfx_players.clear()
	ValleyPocketUiTheme._last_ui_sfx_player = null
	if game.isle_kernel != null and game.isle_kernel.has_method("shutdown_kernel"):
		game.isle_kernel.call("shutdown_kernel")
	game.queue_free()
	await process_frame
	await process_frame
	await create_timer(0.08).timeout
	_rm_tree(_tmp_root)

	print("ISLE_TITLE_SCREEN_CHECK pass=%d fail=%d" % [_pass, _fail])
	if _fail > 0:
		for fmsg in _failures:
			printerr("  FAILURE: %s" % fmsg)
	quit(0 if _fail == 0 else 1)
