extends SceneTree
## Harbor ("海港") Wave 2-B Comprehensive Headless & Live-Wrangler Verification Suite:
##   1. Offline solo stroll fallback, IsleHarborOverlay 4-viewport zero-overflow/zero-overlap audit
##      (1320x828, 1280x720, 800x500, 540x360), chat-focus WASD/shortcut isolation, Desktop Pet Mode continuity.
##   2. IsleHarborPeers nearest-first frame-sliced VoxelPaintBook hydration (<= 2/frame), off-screen
##      bone/blink animation sleep, real-time blocklist stripping & chat suppression, fishing/seat/umbrella
##      sync, W2-A duck-typed hooks (harbor_player_say / harbor_agent_say / get_harbor_status_snapshot),
##      and objective acquaintance return summary without touching villagers.documents.
##   3. Phase 4 crash-safe harbor_escrow (zero-diff omission when empty, 2-item limit, pier/sea no-place,
##      owner-only stow, IsleUgcValidator untrusted blueprint fallback, crash-reboot auto-restore &
##      full-pocket overflow to home.storage, atomic drop_claimed + 0 G harbor_gift anti-laundering on
##      both outdoor & indoor main-island place->stow roundtrips).
##   4. Real live `wrangler dev --local` HTTP + WebSocket multi-client E2E (when `--live-harbor-url=` is passed).

const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleSaveScript = preload("res://scripts/isle/core/isle_save.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleHarborIdentityScript = preload("res://scripts/isle/social/isle_harbor_identity.gd")
const IsleHarborNetClientScript = preload("res://scripts/isle/social/isle_harbor_net_client.gd")
const IsleHarborPeersScript = preload("res://scripts/isle/social/isle_harbor_peers.gd")
const IsleHarborSharedItemsScript = preload("res://scripts/isle/social/isle_harbor_shared_items.gd")
const IsleHarborExcursionScript = preload("res://scripts/isle/facilities/isle_harbor_excursion.gd")
const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const VoxelBridgeScript = preload("res://scripts/voxel_character/voxel_recipe_bridge.gd")
const ValleyCatalogScript = preload("res://scripts/valley_catalog.gd")

var _pass: int = 0
var _fail: int = 0
var _failures: Array[String] = []
var _sections_done: int = 0


func _assert(cond: bool, label: String, detail: Variant = "") -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		var msg := "%s (%s)" % [label, str(detail)] if not str(detail).is_empty() else label
		_failures.append(msg)
		printerr("  [FAIL] %s" % msg)


func _initialize() -> void:
	call_deferred("_run_all")


func _extract_live_harbor_url() -> String:
	for src in [OS.get_cmdline_user_args(), OS.get_cmdline_args()]:
		for raw_a in src:
			var a := String(raw_a).strip_edges()
			if a.begins_with("--live-harbor-url="):
				return a.substr("--live-harbor-url=".length()).strip_edges()
	return OS.get_environment("MAIVALLEY_LIVE_HARBOR_URL").strip_edges()


func _make_mock_game(cat: ValleyCatalog) -> Node:
	var host := Node.new()
	host.name = "MockHarborHost"
	host.set_script(_create_mock_host_script())
	host.set("catalog", cat)
	return host


func _create_mock_host_script() -> GDScript:
	var gs := GDScript.new()
	gs.source_code = """extends Node
var catalog: ValleyCatalog = null
var isle_kernel: Node = null
var performance_tier: String = "standard"
var cam_pitch_deg: float = -28.5
var cam_yaw_deg: float = 0.0
var cam_base_yaw_deg: float = 0.0
var pixel_cam: Camera3D = null
func set_solar_hour(_h: float) -> void:
	pass
func set_performance_tier(_m: String) -> void:
	pass
"""
	gs.reload()
	return gs


func _boot_ready_kernel(slot_name: String, save_dir: String, cat: ValleyCatalog, extra_args: PackedStringArray = PackedStringArray()) -> IsleKernel:
	var host := _make_mock_game(cat)
	root.add_child(host)
	var k := IsleKernelScript.new()
	host.set("isle_kernel", k)
	k.set_meta("_test_host", host)
	root.add_child(k)
	var args := PackedStringArray(["--isle-slot=%s" % slot_name, "--isle-seed=20260808", "--no-resident-gateway"])
	for ea in extra_args:
		args.append(ea)
	var boot := k.boot(host, args, save_dir)
	_assert(bool(boot.get("ok", false)), "boot kernel %s ok" % slot_name, boot)
	if not bool(boot.get("ok", false)):
		return null
	if k.onboarding.phase == "checkin":
		k._on_checkin_completed("青芽", "clover", "north", 1)
		if k.ui_root != null and k.ui_root.dialogue != null:
			k.ui_root.dialogue.close_dialogue()
		k._do_place_partner_cabin(k.tile_map.get_plaza_cabin_cell(), false)
		var tent_site := Vector2i(k.tile_map.get_plaza_origin().x - 5, k.tile_map.get_plaza_origin().y + 1)
		for tz in range(36, 56):
			var found_t := false
			for tx in range(38, 70):
				if k.onboarding.can_pitch_tent_at(k.tile_map, tx, tz):
					tent_site = Vector2i(tx, tz)
					found_t = true
					break
			if found_t:
				break
		k._do_pitch_tent(tent_site)
		k.session.commit_op("test", "setup_harbor_items", func() -> Dictionary:
			k.wallet.add_miles(3000)
			k.pockets.add_item("tool_flimsy_rod", 1)
			k.pockets.add_item("furn_camp_stool", 1)
			k.pockets.add_item("furn_armchair_coral", 1)
			k.pockets.add_item("furn_bookshelf", 1)
			k.pockets.add_item("fruit_apple", 2)
			return {"ok": true}
		)
		k._on_stop_redeem_miles("harbor_pass")
	return k


func _free_kernel(k: IsleKernel) -> void:
	if k == null or not is_instance_valid(k):
		return
	var host: Node = k.get_meta("_test_host", null) as Node
	k.shutdown_kernel()
	k.queue_free()
	if host != null and is_instance_valid(host):
		host.queue_free()


func _make_custom_paint_book_dict(accent_hex: String) -> Dictionary:
	var rec := VoxelBridgeScript.default_maimai_recipe()
	rec["hair_color"] = accent_hex
	var book := VoxelBridgeScript.book_from_recipe(rec)
	return book.to_voxel_dict(false)


func _run_all() -> void:
	print("=== MaiValley Harbor Wave 2-B Multiplayer & Shared Items Verification Suite ===")
	var cat: ValleyCatalog = ValleyCatalogScript.new()
	cat.load_all()
	var live_url := _extract_live_harbor_url()

	_test_welcome_batches()
	await _test_offline_overlay_focus_and_pet(cat)
	await _test_peers_hydration_sleep_block_and_w2a(cat)
	await _test_phase4_escrow_shared_items_and_gifts(cat)
	await _test_review_p0_p3_fixes(cat)
	if not live_url.is_empty():
		await _test_live_wrangler_multi_client(live_url)
	else:
		print("-- 4. Live Wrangler E2E skipped (pass -- --live-harbor-url=http://127.0.0.1:<port> to run) --")
		_sections_done += 1

	_assert(_sections_done == 5, "9.1 All 5 Wave 2-B sections completed", _sections_done)
	if _fail > 0:
		printerr("ISLE_HARBOR_W2B_CHECK_FAIL pass=%d fail=%d" % [_pass, _fail])
		for f_msg in _failures:
			printerr("  -> %s" % f_msg)
		quit(1)
		return
	print("ISLE_HARBOR_W2B_CHECK_PASS pass=%d fail=0" % _pass)
	quit(0)


func _test_offline_overlay_focus_and_pet(cat: ValleyCatalog) -> void:
	print("-- 1. Offline Fallback, 4-Viewport Overlay Audit, Focus Guard & Desktop Pet Mode --")
	var tmp_dir := OS.get_user_data_dir().path_join("harbor_w2b_s1_%d" % Time.get_ticks_usec())
	var k := _boot_ready_kernel("w2b_s1", tmp_dir, cat)
	if k == null:
		return

	# Hard v8/M8 invariants
	_assert(IsleSaveScript.CURRENT_VERSION == 9, "1.1 IsleSave.CURRENT_VERSION == 9", IsleSaveScript.CURRENT_VERSION)
	_assert(k.session._modules.size() == 34, "1.2 IsleSession persistent modules == 34 (v9 residents+homes)", k.session._modules.size())
	_assert(k.ui_root.MODAL_DEFS.size() == 34, "1.3 IsleUiRoot.MODAL_DEFS == 34 (overlay is non-modal)", k.ui_root.MODAL_DEFS.size())
	_assert(not k.nook_miles.to_dict().has("harbor_escrow"), "1.4 empty harbor_escrow omitted from save dict (zero diff)")

	# Depart without server URL -> graceful offline solo stroll
	var dep := k.depart_to_harbor(true)
	_assert(bool(dep.get("ok", false)), "1.5 depart_to_harbor(true) succeeds offline", dep)
	_assert(k.harbor_net.is_offline_stroll(), "1.6 harbor_net gracefully falls back to offline solo stroll", k.harbor_net.net_state)
	_assert(k.ui_root.harbor_overlay.visible, "1.7 IsleHarborOverlay becomes visible on Harbor")
	var ov := k.ui_root.harbor_overlay
	var hud := k.ui_root.hud
	ov.size = Vector2(1280, 720)
	ov._compute_layout()
	_assert(ov.get_route_pill_text() == "" and not ov._route_pill_rect.has_area(), "1.8 offline route pill is hidden (no '[● 海港 · 单人漫步]')", [ov.get_route_pill_text(), ov._route_pill_rect])
	_assert(not ov.is_chat_expanded() and ov._chat_trigger_rect.has_area() and not ov._chat_input.visible, "1.8b Harbor chat defaults to compact [发言] button (LineEdit hidden)", [ov.is_chat_expanded(), ov._chat_trigger_rect])
	_assert(ov.get_layout_audit().is_empty(), "1.8c offline collapsed Harbor overlay 0 layout violations", ov.get_layout_audit())

	# 4-viewport zero-overflow & zero-overlap layout audit (collapsed & expanded chat, route panel open, earshot open, private passcode)
	ov.update_route_status("connected", "暗号 HARBOR7", true, 0, "HARBOR7", 4)
	ov.append_earshot_message({"msg_id": "m1", "from_fp": "hb_1111111111111111", "from_name": "阿树", "text": "海风好舒服呀"}, false)
	ov.set_chat_target("hb_1111111111111111", "阿树", false)
	var viewports: Array[Vector2] = [
		Vector2(1320, 828),
		Vector2(1280, 720),
		Vector2(800, 500),
		Vector2(540, 360),
		Vector2(660, 414), # 1320x828 scaled at ui_pixel_scale=2
		Vector2(640, 360), # 1280x720 scaled at ui_pixel_scale=2
	]
	for vp_sz in viewports:
		hud.size = vp_sz
		hud.visible = true
		ov.size = vp_sz
		ov.set_chat_expanded(false)
		ov.set_route_panel_open(false)
		ov.set_earshot_expanded(false)
		var v_col: Array = ov.get_layout_audit()
		_assert(v_col.is_empty(), "1.9a overlay collapsed chat layout 0 violations @ %dx%d" % [int(vp_sz.x), int(vp_sz.y)], v_col)

		ov.set_chat_expanded(true)
		var v_base: Array = ov.get_layout_audit()
		_assert(v_base.is_empty(), "1.9a2 overlay expanded chat layout 0 violations @ %dx%d" % [int(vp_sz.x), int(vp_sz.y)], v_base)

		ov.set_route_panel_open(true)
		var v_route: Array = ov.get_layout_audit()
		_assert(v_route.is_empty(), "1.9b overlay route panel 0 violations @ %dx%d" % [int(vp_sz.x), int(vp_sz.y)], v_route)

		ov.set_route_panel_open(false)
		ov.set_chat_expanded(false)
		ov.set_earshot_expanded(true)
		var v_ear: Array = ov.get_layout_audit()
		_assert(v_ear.is_empty(), "1.9c overlay earshot drawer 0 violations @ %dx%d" % [int(vp_sz.x), int(vp_sz.y)], v_ear)

	ov.set_earshot_expanded(false)
	ov.clear_chat_target()

	# Enter to expand -> Enter on empty / submit / Esc to collapse
	var ke_enter := InputEventKey.new()
	ke_enter.pressed = true
	ke_enter.keycode = KEY_ENTER
	ov._unhandled_input(ke_enter)
	_assert(ov.is_chat_expanded() and ov._chat_input.visible, "1.9d Enter expands collapsed Harbor chat bar")
	ov._on_chat_text_submitted("")
	_assert(not ov.is_chat_expanded() and not ov._chat_input.visible, "1.9e Enter on empty Harbor chat input collapses back to [发言]")

	# Keyboard focus guard: focusing chat blocks camera WASD pan & player shortcuts
	var cam_before := k.camera_rig.desired_target_pos
	ov.set_simulated_chat_focus_for_test(true)
	_assert(k.ui_root.is_harbor_chat_focused(), "1.10 ui_root reports harbor chat focused")
	_assert(k.player_controller._has_text_input_focus(), "1.11 player_controller detects harbor chat focus")
	k.camera_rig.pan_by_input(Vector2(1.0, 0.5), false, 0.25)
	_assert(k.camera_rig.desired_target_pos.distance_to(cam_before) < 0.0001, "1.12 camera_rig ignores WASD pan while chat focused")
	ov.set_simulated_chat_focus_for_test(false)
	_assert(not k.ui_root.is_harbor_chat_focused(), "1.13 chat focus released cleanly")
	k.camera_rig.pan_by_input(Vector2(1.0, 0.0), false, 0.25)
	_assert(k.camera_rig.desired_target_pos.distance_to(cam_before) > 0.1, "1.14 camera_rig resumes WASD pan after focus release")

	# Desktop Pet Mode toggle while on Harbor keeps Harbor active & suppresses overlay cleanly
	k.desktop_pet_mode.allow_headless_sim_for_test = true
	var pet_in := k.enter_desktop_pet_mode()
	_assert(bool(pet_in.get("ok", false)), "1.15 enter_desktop_pet_mode succeeds on Harbor", pet_in)
	_assert(k.is_on_harbor() and not ov.visible, "1.16 Desktop Pet suppresses Harbor overlay without leaving Harbor")
	var pet_out := k.exit_desktop_pet_mode(true)
	_assert(bool(pet_out.get("ok", false)), "1.17 exit_desktop_pet_mode succeeds", pet_out)
	_assert(k.is_on_harbor() and ov.visible, "1.18 Harbor overlay restored after exiting Desktop Pet Mode")

	_free_kernel(k)
	await process_frame
	_sections_done += 1


class WelcomePeers extends IsleHarborPeersScript:
	var zone := "outdoors"
	var scans := 0
	var counts := 0

	func get_local_zone() -> String:
		return zone

	func update_visibility_sleep(cam: Camera3D = null, changed: Array = []) -> void:
		if changed.is_empty():
			scans += 1
		super.update_visibility_sleep(cam, changed)

	func get_zone_peer_count(id: String) -> int:
		counts += 1
		return super.get_zone_peer_count(id)


func _test_welcome_batches() -> void:
	var peers := WelcomePeers.new()
	root.add_child(peers)
	peers.set_room_capacity(99)
	var list := []
	for i in 97:
		list.append({"fp_id":"hb_%016d" % i,"zone":"cafe" if i == 0 else "outdoors","cx":3,"cz":3})
	var near := "hb_0000000000000097"
	list.append({"fp_id":near,"cx":55,"cz":47})
	for count in [1,23,98]:
		peers.scans = 0
		peers.counts = 0
		peers.sync_initial_peers(list.slice(0,count))
		_assert(peers.scans == 1 and peers.counts == 1, "welcome scans once per group", count)
		_assert(peers.get_peer_count() == count and peers.get_all_peer_actors().is_empty(), "welcome registers before building actors", count)
	peers.tick_peers(0.016)
	_assert(peers._peers[near].actor != null and peers.get_all_peer_actors().size() <= 2, "on-screen traveler gets first model")
	peers.zone = "cafe"
	peers.refresh_for_local_zone()
	peers.tick_peers(0.016)
	_assert(peers._peers[list[0].fp_id].actor != null and peers._peers[near].actor.visible == false, "zone transition reprioritizes queued travelers")
	peers.remove_peer(list[90].fp_id)
	peers.sync_initial_peers(list.slice(1,7))
	peers.zone = "outdoors"
	peers.apply_peer_fish({"fp_id":list[1].fp_id,"phase":"cast","wx":4,"wz":4})
	peers.apply_peer_state({"fp_id":list[2].fp_id,"seat_uid":"stage:w:0:0"})
	peers.remove_peer(list[6].fp_id)
	var prev := 0
	var bounded := true
	for i in 6:
		peers.tick_peers(0.016)
		var size := peers.get_all_peer_actors().size()
		bounded = bounded and size - prev + peers.last_frame_hydrated_count <= 2
		prev = size
	_assert(bounded and prev == 5 and peers._spawn_queue.is_empty(), "reconnect and departure cancel stale actors")
	_assert(peers._peers[list[1].fp_id].bobber_node != null and peers._peers[list[2].fp_id].actor.occupied_socket_uid == "stage:w:0:0", "queued actors inherit live fishing and stage positions")
	peers.free()


func _test_peers_hydration_sleep_block_and_w2a(cat: ValleyCatalog) -> void:
	print("-- 2. Remote Peers: Frame-Sliced Hydration, Off-Screen Sleep, Blocklist, Fishing & W2-A Hooks --")
	var tmp_dir := OS.get_user_data_dir().path_join("harbor_w2b_s2_%d" % Time.get_ticks_usec())
	var k := _boot_ready_kernel("w2b_s2", tmp_dir, cat)
	if k == null:
		return
	var docs_before := IsleSaveScript.canonical_checksum(k.villagers.documents)
	k.depart_to_harbor(true)
	k.harbor_net.record_sent_for_test = true

	var peers := k.harbor_peers
	var player_pos := k.player_actor.current_anchor_pos
	var player_g := IsleHarborPeersScript.world_to_grid(player_pos)

	# Create 6 remote peers at strictly distinct distances with pre-cached VoxelPaintBook blobs
	var accents := ["#C85A4A", "#4A7AC8", "#5EA85C", "#C89A4A", "#9B5AC8", "#4AA8A8"]
	var dist_offsets := [22.0, 2.0, 14.0, 5.0, 18.0, 9.0]
	var peer_fps: Array[String] = []
	for i in range(6):
		var fp := "hb_000000000000000%d" % (i + 1)
		peer_fps.append(fp)
		var pb_d := _make_custom_paint_book_dict(accents[i])
		var pack = k.harbor_net.compute_blob_hash_and_bytes(pb_d)
		var bhash := String(pack["hash"])
		k.harbor_net.inject_blob_for_test(bhash, pb_d)
		peers.add_or_update_peer({
			"fp_id": fp,
			"name": "旅人%d" % (i + 1),
			"home": "星湾%d" % (i + 1),
			"title": "漫步者",
			"is_lake": (i % 2 == 1),
			"appearance_hash": bhash,
			"cx": clampf(player_g.x + dist_offsets[i], 2.0, 108.0),
			"cz": player_g.y,
		})

	_assert(peers.get_peer_count() == 6, "2.1 6 remote peers spawned immediately with plain default", peers.get_peer_count())
	# Step 3 frames and verify <= 2/frame AND strictly nearest-first order!
	var step_counts: Array[int] = []
	for _f in range(4):
		var c_now = peers.step_hydration_budget(player_pos)
		step_counts.append(c_now)
	_assert(peers.max_single_frame_hydrated <= 2, "2.2 frame-sliced hydration strictly <= 2 peers/frame", step_counts)
	_assert(step_counts[0] == 2 and step_counts[1] == 2 and step_counts[2] == 2 and step_counts[3] == 0, "2.3 6 peers hydrated across 3 frames (2+2+2+0)", step_counts)
	var nearest_ok := true
	for li in range(1, peers.hydration_order_log.size()):
		if float(peers.hydration_order_log[li]["dist_sq"]) + 0.01 < float(peers.hydration_order_log[li - 1]["dist_sq"]):
			nearest_ok = false
	_assert(nearest_ok and peers.hydration_order_log.size() == 6, "2.4 hydration order is strictly nearest-to-camera first", peers.hydration_order_log)

	# Off-screen animation sleep check with a real Camera3D looking straight at player_pos
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 16.0
	root.add_child(cam)
	cam.global_position = player_pos + Vector3(0.0, 14.0, 18.0)
	cam.look_at(player_pos, Vector3.UP)
	peers.update_visibility_sleep(cam)
	_assert(peers.get_awake_peer_count() > 0, "2.5 nearby peers stay awake in camera view", peers.get_awake_peer_count())
	_assert(peers.get_sleeping_peer_count() > 0, "2.6 far off-screen peers enter animation sleep", peers.get_sleeping_peer_count())
	var sleep_fp := peer_fps[0] # dist_offset = 22 tiles = 44m off-screen
	_assert(peers.is_peer_sleeping(sleep_fp), "2.7 farthest peer is sleeping")
	var sleep_act: ValleyResidentActor = (peers._peers[sleep_fp] as Dictionary)["actor"] as ValleyResidentActor
	_assert(not sleep_act.is_processing(), "2.8 sleeping peer actor pauses _process skeletal/blink updates")
	cam.queue_free()

	# Spatial chat vs murmur + real-time blocklist stripping
	var near_fp := peer_fps[1]
	k._on_harbor_chat_received({"msg_id": "c1", "from_fp": near_fp, "from_name": "旅人2", "text": "今天海港天气真好"})
	peers.apply_peer_murmur({"from_fp": peer_fps[2], "from_name": "旅人3"})
	var ear_msgs: Array = k.ui_root.harbor_overlay.get_earshot_messages_copy()
	_assert(ear_msgs.size() == 1 and String(ear_msgs[0]["text"]) == "今天海港天气真好", "2.9 earshot bar records <=14-tile chat and excludes murmur", ear_msgs)
	var pcard_before = peers.build_peer_passport_info(near_fp, k.resident_gateway)
	_assert((pcard_before.get("heard_lines", []) as Array).size() == 1, "2.10 passport snapshot carries peer heard_lines", pcard_before.get("heard_lines"))

	# Block near_fp -> immediate custom appearance strip + earshot purge + future message rejection!
	k._on_harbor_peer_block_toggled(near_fp, true)
	_assert(k.harbor_identity.is_blocked(near_fp), "2.11 blocked fp persisted in harbor_identity")
	_assert(not bool(peers.get_peer_state(near_fp).get("is_custom_hydrated", true)), "2.12 blocking immediately strips custom VoxelPaintBook to plain default")
	_assert(k.ui_root.harbor_overlay.get_earshot_messages_copy().is_empty(), "2.13 blocking purges blocked peer lines from earshot strip")
	k._on_harbor_chat_received({"msg_id": "c2", "from_fp": near_fp, "from_name": "旅人2", "text": "被屏蔽后的发言"})
	_assert(k.ui_root.harbor_overlay.get_earshot_messages_copy().is_empty(), "2.14 subsequent chat from blocked peer completely dropped")

	# Side-by-side fishing & state sync on non-blocked peer
	var fish_fp := peer_fps[3]
	peers.apply_peer_fish({"fp_id": fish_fp, "phase": "cast", "wx": 56.0, "wz": 79.0})
	_assert(String(peers.get_peer_state(fish_fp).get("fish_phase", "")) == "cast", "2.15 peer fish cast synced")
	peers.apply_peer_fish({"fp_id": fish_fp, "phase": "hook", "wx": 56.0, "wz": 79.0})
	_assert(String(peers.get_peer_state(fish_fp).get("fish_phase", "")) == "hook", "2.16 peer fish hook synced")
	peers.apply_peer_fish({"fp_id": fish_fp, "phase": "catch", "wx": 56.0, "wz": 79.0, "fish_id": "fish_sea_bass", "size_cm": 96.4})
	_assert(String(peers.get_peer_state(fish_fp).get("fish_phase", "")) == "catch", "2.17 peer fish catch synced")
	peers.apply_peer_state({"fp_id": fish_fp, "umbrella_id": "umbrella", "reaction": "sparkle"})
	_assert(String(peers.get_peer_state(fish_fp).get("umbrella_id", "")) == "umbrella", "2.18 peer umbrella state synced")

	# W2-A Duck-typed API checks on IsleKernel
	var ps_r := k.harbor_player_say("大家好呀", fish_fp)
	_assert(bool(ps_r.get("ok", false)), "2.19 harbor_player_say succeeds", ps_r)
	var cur_gen := int(ps_r.get("speech_gen", 0))
	var as_stale := k.harbor_agent_say("旧回复", fish_fp, cur_gen - 1)
	_assert(not bool(as_stale.get("ok", false)), "2.20 harbor_agent_say rejects stale speech_gen", as_stale)
	var as_ok := k.harbor_agent_say("同步回复", fish_fp, cur_gen)
	_assert(bool(as_ok.get("ok", false)), "2.21 harbor_agent_say accepts matching speech_gen", as_ok)
	var snap := k.get_harbor_status_snapshot()
	_assert(bool(snap.get("active", false)) and int(snap.get("peer_count", 0)) == 6, "2.22 get_harbor_status_snapshot accurate", snap)

	# Return home -> objective acquaintances recorded in life_summary, ZERO mutation to villagers.documents!
	var ret := k.return_from_harbor()
	_assert(bool(ret.get("ok", false)), "2.23 return_from_harbor succeeds", ret)
	var lsum: Dictionary = ret.get("life_summary", {}) as Dictionary
	var acq: Array = (lsum.get("details", {}) as Dictionary).get("acquaintances", []) as Array
	_assert(acq.size() >= 1, "2.24 return life_summary records objective acquaintances", acq)
	_assert(IsleSaveScript.canonical_checksum(k.villagers.documents) == docs_before, "2.25 villagers.documents 100% untouched after Harbor trip")

	_free_kernel(k)
	await process_frame
	_sections_done += 1


func _test_phase4_escrow_shared_items_and_gifts(cat: ValleyCatalog) -> void:
	print("-- 3. Phase 4 Crash-Safe harbor_escrow, Shared Furniture, UGC Validator & Gift Anti-Laundering --")
	var tmp_dir := OS.get_user_data_dir().path_join("harbor_w2b_s3_%d" % Time.get_ticks_usec())
	var k := _boot_ready_kernel("w2b_s3", tmp_dir, cat)
	if k == null:
		return
	k.depart_to_harbor(true)

	# Pocket modal exposes harbor_place & harbor_drop on Harbor (hiding main-island place_3d / drop)
	var stool_slot := _find_pocket_slot(k, "furn_camp_stool")
	_assert(stool_slot >= 0, "3.1 furn_camp_stool found in pockets", stool_slot)
	k.ui_root.pocket_modal.open_modal()
	k.ui_root.pocket_modal._open_slot_popover(stool_slot)
	var hb_acts: Array[String] = []
	for a_v in k.ui_root.pocket_modal._popover_actions:
		hb_acts.append(String((a_v as Dictionary).get("id", "")))
	k.ui_root.pocket_modal.close_modal()
	_assert(hb_acts.has("harbor_place") and hb_acts.has("harbor_drop") and not hb_acts.has("place_3d") and not hb_acts.has("drop"), "3.2 Harbor pocket menu exposes harbor_place & harbor_drop", hb_acts)

	# Reject pier & ocean no-place zones
	var sh := k.harbor_shared_items
	var drops := []
	for i in 19:
		drops.append({"drop_uid":"batch%d" % i,"gx":55,"gz":58,"owner_fp":"hb_0000000000000001"})
	sh.sync_initial_ground_drops(drops)
	_assert(sh.get_ground_drops_copy().size() == 19 and sh._pending_drop_visuals.size() == 19, "register all drops before rendering")
	sh.on_peer_left_cleanup([], ["batch18"])
	sh._process(0.016)
	_assert(sh._pending_drop_visuals.size() >= 10 and sh._pending_drop_visuals.size() < 18 and not sh._ground_drops.has("batch18"), "drop visuals bounded, cancelled claims stay removed")
	var batch := []
	for x in range(16,88):
		if batch.size() >= 12:
			break
		if sh._can_place_harbor_footprint(k.harbor_excursion.harbor_map,x,58,1,1,0,k.get_player_cell()).ok:
			batch.append({"uid":"batch%d" % x,"item_id":"furn_camp_stool","gx":x,"gz":58,"owner_fp":"hb_0000000000000001"})
	sh.sync_initial_placed_furniture(batch)
	_assert(batch.size() == 12 and sh.get_placed_furniture_count() == 12 and k.world_props._stream_pending, "furniture collision registered before streamed rendering")
	for entry in batch:
		_assert(not k.harbor_excursion.harbor_nav.is_walkable(entry.gx,entry.gz), "batch blocks walk immediately")
	sh.clear_runtime_scene(false,true)
	sh.sync_initial_placed_furniture([])
	_assert(sh._pending_drop_visuals.is_empty() and not sh.is_processing() and sh._furniture_acres.is_empty(), "empty reconnect cancels pending meshes and flushes removals")
	for entry in batch:
		_assert(k.harbor_excursion.harbor_nav.is_walkable(entry.gx,entry.gz), "removed batch releases walk immediately")
	var bad_pier = sh.place_furniture_from_pocket(stool_slot, Vector2i(56, 75), Vector2i(0, 1), Vector2i(56, 76), 0)
	_assert(not bool(bad_pier.get("ok", false)) and String(bad_pier.get("reason", "")) == "no_place_zone", "3.3 pier no-place zone rejected", bad_pier)
	var bad_sea = sh.place_furniture_from_pocket(stool_slot, Vector2i(90, 60), Vector2i(1, 0), Vector2i(92, 60), 0)
	_assert(not bool(bad_sea.get("ok", false)), "3.4 ocean no-place zone rejected", bad_sea)

	# Place 2 furniture items on valid Harbor land -> 3rd blocked by <= 2 limit!
	k.teleport_player_to_cell(Vector2i(42, 55))
	var p1 = sh.place_furniture_from_pocket(_find_pocket_slot(k, "furn_camp_stool"), Vector2i(42, 55), Vector2i(1, 0))
	_assert(bool(p1.get("ok", false)), "3.5 1st Harbor furniture placed cleanly", p1)
	var p2 = sh.place_furniture_from_pocket(_find_pocket_slot(k, "furn_armchair_coral"), Vector2i(42, 55), Vector2i(0, -1))
	_assert(bool(p2.get("ok", false)), "3.6 2nd Harbor furniture placed cleanly", p2)
	var p3 = sh.place_furniture_from_pocket(_find_pocket_slot(k, "furn_bookshelf"), Vector2i(42, 55), Vector2i(-1, 0))
	_assert(not bool(p3.get("ok", false)) and String(p3.get("reason", "")) == "furn_limit_reached", "3.7 3rd Harbor furniture rejected by <=2 limit", p3)
	_assert(k.nook_miles.count_harbor_escrow() == 2, "3.8 2 placed furniture items backed by harbor_escrow", k.nook_miles.count_harbor_escrow())

	# Owner vs non-owner stow permission check
	var f1_uid := String(p1.get("uid", ""))
	var f1_cell := p1.get("cell", Vector2i(51, 56)) as Vector2i
	var owner_acts := k._build_outdoor_placement_actions(k.harbor_excursion.harbor_map, k.harbor_excursion.harbor_map.get_placement_at(f1_cell.x, f1_cell.y), f1_cell, true, Vector3.ZERO, true)
	var owner_has_stow := false
	for oa in owner_acts:
		if String(oa.get("kind", "")) == "harbor_stow_furn":
			owner_has_stow = true
	_assert(owner_has_stow, "3.9 owner sees harbor_stow_furn on own placed furniture")

	# Inject a remote peer's placed furniture -> local player MUST NOT see stow!
	sh.on_furn_placed({
		"uid": "remote_f_99",
		"owner_fp": "hb_9999999999999999",
		"owner_name": "远方旅人",
		"item_id": "furn_camp_stool",
		"bp_hash": "",
		"variant": "",
		"fp_w": 1,
		"fp_d": 1,
		"gx": 46,
		"gz": 56,
		"rot": 0,
	})
	var rem_acts := k._build_outdoor_placement_actions(k.harbor_excursion.harbor_map, k.harbor_excursion.harbor_map.get_placement_at(46, 56), Vector2i(46, 56), true, Vector3.ZERO, true)
	var rem_has_stow := false
	var rem_has_inspect := false
	for ra in rem_acts:
		if String(ra.get("kind", "")) == "harbor_stow_furn":
			rem_has_stow = true
		if String(ra.get("kind", "")) == "harbor_inspect_furn":
			rem_has_inspect = true
	_assert(not rem_has_stow and rem_has_inspect, "3.10 non-owner NEVER sees stow on peer's furniture (sees inspect/sit only)", rem_acts)

	# Untrusted remote UGC blueprint validation via IsleUgcValidator (pure-black color / malformed rejected -> fallback!)
	var bad_bp_hash := "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
	var bad_bp_res = sh.validate_and_register_remote_blueprint(bad_bp_hash, {
		"name": "坏蓝图",
		"place": "floor",
		"fp": [1, 1],
		"blueprint": {"parts": [{"type": "box", "size": [1, 1, 1], "pos": [0, 0.5, 0], "color": "#000000"}]},
	})
	_assert(not bool(bad_bp_res.get("ok", false)), "3.11 IsleUgcValidator rejects illegal remote pure-black blueprint", bad_bp_res)
	_assert(sh._resolve_render_item_id("ugc_untrusted_999", bad_bp_hash, "rf_bad") == IsleHarborSharedItemsScript.FALLBACK_FURN_ITEM_ID, "3.12 rejected remote UGC falls back safely to furn_camp_stool")

	# Add a pending ground drop escrow entry, flush save to disk, and SIMULATE CRASH (NO return_from_harbor!)
	k.session.commit_op("test", "simulate_unclaimed_drop_escrow", func() -> Dictionary:
		var a_slot := _find_pocket_slot(k, "fruit_apple")
		if a_slot >= 0:
			var snap_a := k.pockets.get_slot(a_slot).duplicate(true)
			k.pockets.remove_slot(a_slot, int(snap_a.get("qty", 1)))
			k.nook_miles.add_harbor_escrow({
				"escrow_id": "crash_drop_1",
				"kind": "drop",
				"furn_uid": "",
				"drop_uid": "d_crash_1",
				"client_drop_id": "crash_drop_1",
				"slot_snapshot": snap_a,
			})
		return {"ok": true}
	)
	k.session.flush_pending_save(false, "crash_sim_flush")
	_assert(k.nook_miles.count_harbor_escrow() == 3, "3.13 3 items in persisted harbor_escrow before simulated crash", k.nook_miles.count_harbor_escrow())
	_assert(k.pockets.count_item("furn_camp_stool") == 0 and k.pockets.count_item("furn_armchair_coral") == 0 and k.pockets.count_item("fruit_apple") == 0, "3.14 escrowed items absent from pockets prior to crash")

	# Free crashed kernel WITHOUT calling return_from_harbor() and boot fresh IsleKernel from disk!
	_free_kernel(k)
	await process_frame
	var k2 := _boot_ready_kernel("w2b_s3", tmp_dir, cat)
	if k2 == null:
		return
	_assert(k2.nook_miles.harbor_escrow.is_empty(), "3.15 crash-reboot auto-reconciles harbor_escrow to empty", k2.nook_miles.harbor_escrow.size())
	_assert(not k2.nook_miles.to_dict().has("harbor_escrow"), "3.16 empty harbor_escrow omitted from save dict after recovery")
	_assert(k2.pockets.count_item("furn_camp_stool") == 1 and k2.pockets.count_item("furn_armchair_coral") == 1 and k2.pockets.count_item("fruit_apple") == 2, "3.17 ALL placed furniture & unclaimed drop 100% restored to pockets on crash reboot")

	# Full-pocket overflow to home.storage check!
	k2.session.commit_op("test", "fill_pockets_and_add_escrow", func() -> Dictionary:
		for si in range(k2.pockets.capacity):
			if k2.pockets.get_slot(si).is_empty():
				k2.pockets.slots[si] = {"id": "weed_clump", "qty": 1, "durability": 0, "variant": "", "meta": {}}
		k2.nook_miles.add_harbor_escrow({
			"escrow_id": "overflow_1",
			"kind": "placed",
			"furn_uid": "f_ovf",
			"drop_uid": "",
			"client_drop_id": "",
			"slot_snapshot": {"id": "furn_bookshelf", "qty": 1, "durability": 0, "variant": "", "meta": {}},
		})
		return {"ok": true}
	)
	var ovf_r = k2.harbor_shared_items.reconcile_harbor_escrow(false)
	_assert(bool(ovf_r.get("ok", false)) and int(ovf_r.get("to_storage", 0)) == 1, "3.18 full-pocket escrow safely overflows to home.storage", ovf_r)
	var found_in_storage := false
	for st_e in k2.home.storage_items:
		if String(st_e.get("id", "")) == "furn_bookshelf":
			found_in_storage = true
			break
	_assert(found_in_storage, "3.19 overflowed furn_bookshelf present in home.storage")

	# Free 2 pocket slots for drop_claimed gift receipt + anti-laundering roundtrip!
	k2.harbor_net.gift_receipts_enabled = true
	k2.harbor_net.current_room_id = "gift_test"
	k2.harbor_net.record_sent_for_test = true
	k2.session.commit_op("test", "clear_two_weed_slots", func() -> Dictionary:
		var cleared := 0
		for si in range(k2.pockets.capacity):
			if String(k2.pockets.get_slot(si).get("id", "")) == "weed_clump":
				k2.pockets.slots[si] = {}
				cleared += 1
				if cleared >= 2:
					break
		k2.nook_miles.add_harbor_escrow({
			"escrow_id": "given_drop_1",
			"gift_room": k2.harbor_net.gift_room_key(),
			"kind": "drop",
			"furn_uid": "",
			"drop_uid": "d_given_1",
			"client_drop_id": "given_drop_1",
			"slot_snapshot": {"id": "fruit_apple", "qty": 1, "durability": 0, "variant": "", "meta": {}},
		})
		return {"ok": true}
	)
	var my_fp2 := String(k2.harbor_identity.ensure_identity().get("fp_id", ""))
	k2.harbor_shared_items.reconcile_harbor_escrow(false)
	_assert(k2.nook_miles.harbor_escrow.size() == 1, "Disconnect timeout cannot refund an unresolved gift")
	var given := {
		"drop_uid": "d_given_1",
		"client_drop_id": "given_drop_1",
		"owner_fp": my_fp2,
		"claimer_fp": "hb_8888888888888888",
		"reclaimed": false,
		"granted_item": {},
	}
	k2.harbor_shared_items.reconcile_against_welcome(false, [], [], [given])
	_assert(k2.nook_miles.harbor_escrow.size() == 1, "Owner receipt prevents speculative refund on reconnect")
	k2.harbor_shared_items.on_drop_claimed(given)
	_assert(k2.nook_miles.harbor_escrow.is_empty(), "3.20 owner harbor_escrow cleared permanently when peer claims drop")

	# Receive peer's gift via drop_claimed -> harbor_gift: true + sell_price_override: 0!
	k2.harbor_shared_items.on_drop_claimed({
		"drop_uid": "missing_hash", "owner_fp": "hb_7777777777777777", "claimer_fp": my_fp2,
		"granted_item": {"id": "ugc_old", "qty": 1},
	})
	_assert(not k2.nook_miles.has_delivered_tabletop_drop_uid("missing_hash"), "Missing UGC hash cannot acknowledge a substitute")
	var dummy := {"name": "bad", "blueprint": {}}
	var bad_hash := String(k2.harbor_net.compute_blob_hash_and_bytes(dummy).hash)
	k2.harbor_net.inject_blob_for_test(bad_hash, dummy)
	var stools := k2.pockets.count_item("furn_camp_stool")
	k2.harbor_shared_items.on_drop_claimed({
		"drop_uid": "invalid_gift", "owner_fp": "hb_7777777777777777", "claimer_fp": my_fp2,
		"granted_item": {"id": "ugc_test", "bp_hash": bad_hash, "qty": 1},
	})
	_assert(not k2.nook_miles.has_delivered_tabletop_drop_uid("invalid_gift") and k2.pockets.count_item("furn_camp_stool") == stools, "Failed tracked blueprint registration cannot acknowledge a substitute")
	var won := {
		"drop_uid": "d_won_1",
		"client_drop_id": "peer_drop_1",
		"owner_fp": "hb_7777777777777777",
		"claimer_fp": my_fp2,
		"reclaimed": false,
		"granted_item": {
			"id": "furn_wooden_chair",
			"qty": 1,
			"variant": "",
			"meta": {
				"harbor_gift": true,
				"gift_from_fp": "hb_7777777777777777",
				"gift_from_name": "小鱼",
				"gift_from_home": "青草岛",
				"sell_price_override": 0,
			},
		},
	}
	k2.harbor_shared_items.on_drop_claimed(won)
	for n in range(130):
		k2.nook_miles.mark_tabletop_drop_uid_delivered("other_%d" % n)
	k2.harbor_shared_items.on_drop_claimed(won)
	_assert(k2.pockets.count_item("furn_wooden_chair") == 1 and k2.harbor_net.sent_frames_log.any(func(fr: Dictionary) -> bool: return fr.t == "gift_ack" and fr.drop_uid == "d_won_1"), "Receipt replay grants once and acknowledges persisted delivery")
	var gift_slot := _find_pocket_slot(k2, "furn_wooden_chair")
	_assert(gift_slot >= 0, "3.21 won Harbor gift delivered to pockets", gift_slot)
	var g_meta: Dictionary = k2.pockets.get_slot(gift_slot).get("meta", {}) as Dictionary
	_assert(bool(g_meta.get("harbor_gift", false)) and int(g_meta.get("sell_price_override", -1)) == 0 and String(g_meta.get("gift_from_name", "")) == "小鱼", "3.22 won gift carries harbor_gift + sell_price_override: 0 + provenance", g_meta)

	# Anti-laundering Test A: Main-island OUTDOOR place -> pickup via IsleTrees MUST preserve all gift metadata!
	var pl_cell := Vector2i(-1, -1)
	var pc_m := k2.get_player_cell()
	for dz in range(-5, 6):
		for dx in range(-5, 6):
			var cc := pc_m + Vector2i(dx, dz)
			if cc != pc_m and k2.tile_map.in_bounds(cc.x, cc.y) and k2.tile_map.get_walkable_land(cc.x, cc.y) and k2.tile_map.get_any_placement_at(cc.x, cc.y).is_empty():
				pl_cell = cc
				break
		if pl_cell.x >= 0:
			break
	var out_pl := k2.trees.place_furniture_from_pocket(gift_slot, pc_m, Vector2i.ZERO, 0, pl_cell)
	_assert(bool(out_pl.get("ok", false)), "3.23 gifted furniture placed outdoors on main island", out_pl)
	var out_pid := String((out_pl.get("entry", {}) as Dictionary).get("id", ""))
	var out_pk := k2.trees.pickup_placed_furniture(out_pid, k2.tile_map, k2.pockets, k2.db)
	_assert(bool(out_pk.get("ok", false)), "3.24 gifted furniture stowed back from main-island outdoor", out_pk)
	var gift_slot_after_out := _find_pocket_slot(k2, "furn_wooden_chair")
	var g_meta_out: Dictionary = k2.pockets.get_slot(gift_slot_after_out).get("meta", {}) as Dictionary
	_assert(bool(g_meta_out.get("harbor_gift", false)) and int(g_meta_out.get("sell_price_override", -1)) == 0 and String(g_meta_out.get("gift_from_home", "")) == "青草岛", "3.25 outdoor place->stow preserves harbor_gift & 0 G (anti-laundering!)", g_meta_out)

	# Anti-laundering Test B: Main-island INDOOR place -> stow via IsleHome MUST preserve all gift metadata!
	var in_pl := k2.home.apply_interior_op({"kind": "place", "room_id": "main", "source": "pocket", "source_idx": gift_slot_after_out, "x2": 2, "z2": 2, "rot": 0}, k2.pockets, k2.db)
	_assert(bool(in_pl.get("ok", false)), "3.26 gifted furniture placed indoors", in_pl)
	var in_uid := String((in_pl.get("placed", {}) as Dictionary).get("uid", ""))
	var in_st := k2.home.apply_interior_op({"kind": "stow", "room_id": "main", "uid": in_uid, "prefer_pocket": true}, k2.pockets, k2.db)
	_assert(bool(in_st.get("ok", false)), "3.27 gifted furniture stowed back from indoors", in_st)
	var gift_slot_after_in := _find_pocket_slot(k2, "furn_wooden_chair")
	var g_meta_in: Dictionary = k2.pockets.get_slot(gift_slot_after_in).get("meta", {}) as Dictionary
	_assert(bool(g_meta_in.get("harbor_gift", false)) and int(g_meta_in.get("sell_price_override", -1)) == 0 and String(g_meta_in.get("gift_from_fp", "")) == "hb_7777777777777777", "3.28 indoor place->stow preserves harbor_gift & 0 G (anti-laundering!)", g_meta_in)

	_free_kernel(k2)
	await process_frame
	_sections_done += 1


func _wait_until(pred: Callable, timeout_sec: float = 6.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout_sec * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if bool(pred.call()):
			return true
		await process_frame
	return bool(pred.call())


func _test_live_wrangler_multi_client(live_url: String) -> void:
	print("-- 4. Live Wrangler Local Multi-Client HTTP + WebSocket E2E (%s) --" % live_url)
	var id_a := IsleHarborIdentityScript.new()
	id_a.ensure_identity()
	var id_b := IsleHarborIdentityScript.new()
	id_b.ensure_identity()
	_assert(id_a.fp_id != id_b.fp_id, "4.1 distinct RSA-2048 fingerprints for Client A & Client B")

	var exc_a := IsleHarborExcursionScript.new()
	exc_a.sim_utc_override = -1
	var cli_a := IsleHarborNetClientScript.new()
	cli_a.server_base_url = live_url
	cli_a.setup(id_a, exc_a)
	root.add_child(cli_a)

	var cli_b := IsleHarborNetClientScript.new()
	cli_b.server_base_url = live_url
	cli_b.setup(id_b, null)
	root.add_child(cli_b)

	var st: Dictionary = {
		"a_welcome": {},
		"b_welcome": {},
		"b_blob": {},
		"b_move": {},
		"b_chats": [] as Array,
		"b_murmurs": [] as Array,
		"b_fish": [] as Array,
		"b_furn_placed": {},
		"b_furn_stowed": "",
		"b_peer_state": {},
		"b_err": {},
		"b_drop": {},
		"a_claimed": {},
		"b_claimed": {},
		"a_bye_ack": false,
		"b_peer_left": "",
		"channels": [] as Array,
		"channels_done": false,
	}
	cli_a.welcome_received.connect(func(m: Dictionary) -> void: st["a_welcome"] = m)
	cli_b.welcome_received.connect(func(m: Dictionary) -> void: st["b_welcome"] = m)
	cli_b.blob_ready.connect(func(_h: String, d: Dictionary) -> void: st["b_blob"] = d)
	cli_b.peer_move.connect(func(m: Dictionary) -> void: st["b_move"] = m)
	cli_b.chat_received.connect(func(m: Dictionary) -> void: (st["b_chats"] as Array).append(m))
	cli_b.murmur_received.connect(func(m: Dictionary) -> void: (st["b_murmurs"] as Array).append(m))
	cli_b.peer_fish.connect(func(m: Dictionary) -> void: (st["b_fish"] as Array).append(m))
	cli_b.furn_placed.connect(func(f: Dictionary) -> void: st["b_furn_placed"] = f)
	cli_b.furn_stowed.connect(func(u: String, _o: String) -> void: st["b_furn_stowed"] = u)
	cli_b.peer_state.connect(func(m: Dictionary) -> void: st["b_peer_state"] = m)
	cli_b.server_error.connect(func(m: Dictionary) -> void: st["b_err"] = m)
	cli_b.drop_spawned.connect(func(d: Dictionary) -> void: st["b_drop"] = d)
	cli_a.drop_claimed.connect(func(m: Dictionary) -> void: st["a_claimed"] = m)
	cli_b.drop_claimed.connect(func(m: Dictionary) -> void: st["b_claimed"] = m)
	cli_a.bye_acked.connect(func(_m: Dictionary) -> void: st["a_bye_ack"] = true)
	cli_b.peer_left.connect(func(fp: String, _rf: Array, _rd: Array) -> void: st["b_peer_left"] = fp)
	cli_a.channels_loaded.connect(func(chs: Array) -> void:
		st["channels"] = chs
		st["channels_done"] = true
	)

	var pb_a := _make_custom_paint_book_dict("#D86A50")
	var pb_pack := cli_a.compute_blob_hash_and_bytes(pb_a)
	var pb_hash := String(pb_pack["hash"])
	var code_room := "W2B%d" % (Time.get_ticks_msec() % 100000)

	# 1) Connect Client A (uploads blob + POST /match passcode + WS RSA-2048 hello -> welcome)
	cli_a.connect_harbor({
		"name": "旅人甲",
		"home": "青柠岛",
		"title": "探海客",
		"is_lake": false,
		"paint_book_dict": pb_a,
		"cx": 50.0,
		"cz": 64.0,
	}, "passcode", 0, code_room)
	var a_ok := await _wait_until(func() -> bool: return cli_a.is_connected_online() and not (st["a_welcome"] as Dictionary).is_empty(), 8.0)
	_assert(a_ok, "4.2 Client A completes live POST /match + RSA-2048 hello -> welcome", cli_a.net_state)
	_assert(int((st["a_welcome"] as Dictionary).get("server_utc_ms", 0)) > 0, "4.3 welcome delivers server_utc_ms for UTC+8 clock calibration")
	_assert(absi(exc_a.server_time_offset_sec) <= 5, "4.4 harbor_excursion server_time_offset_sec calibrated cleanly", exc_a.server_time_offset_sec)

	# 2) GET /channels check
	cli_a.request_channels()
	var ch_ok := await _wait_until(func() -> bool: return bool(st["channels_done"]), 5.0)
	_assert(ch_ok, "4.5 GET /channels completes cleanly")

	# 3) Connect Client B into same room -> sees Client A & fetches + verifies A's /blob/:hash
	cli_b.connect_harbor({
		"name": "旅人乙",
		"home": "枫叶湖",
		"title": "垂钓者",
		"is_lake": true,
		"cx": 52.0,
		"cz": 64.0,
	}, "passcode", 0, code_room)
	var b_ok := await _wait_until(func() -> bool: return cli_b.is_connected_online() and not (st["b_welcome"] as Dictionary).is_empty(), 8.0)
	_assert(b_ok, "4.6 Client B connects to same live Harbor room", cli_b.net_state)

	# Give PUT /blob a brief moment if still completing, then fetch from Client B
	await _wait_until(func() -> bool: return cli_a._uploaded_hashes.size() >= 1, 4.0)
	cli_b.fetch_blob(pb_hash)
	var blob_ok := await _wait_until(func() -> bool: return not (st["b_blob"] as Dictionary).is_empty(), 5.0)
	var b_blob_d := st["b_blob"] as Dictionary
	_assert(
		blob_ok and cli_b.has_cached_blob(pb_hash) and int(b_blob_d.get("v", -1)) == int(pb_a.get("v", -2)) and String(b_blob_d.get("face", "")) == String(pb_a.get("face", "")),
		"4.7 Client B GET /blob/:hash verified via SHA-256",
		{"blob_ok": blob_ok, "cached": cli_b.has_cached_blob(pb_hash), "uploaded": cli_a._uploaded_hashes.size(), "pb_bytes": int(pb_pack.get("byte_len", -1))}
	)

	# 4) Movement & 14-tile spatial earshot chat vs >14-tile murmur
	cli_a.send_move(50.0, 64.0, 51.0, 64.0, [[51.0, 64.0]])
	var mv_ok := await _wait_until(func() -> bool: return not (st["b_move"] as Dictionary).is_empty(), 4.0)
	_assert(mv_ok and String((st["b_move"] as Dictionary).get("fp_id", "")) == id_a.fp_id, "4.8 live peer_move delivered to Client B")

	cli_a.send_say("近处你好呀", id_b.fp_id, 1)
	var chat_ok := await _wait_until(func() -> bool: return (st["b_chats"] as Array).size() >= 1, 4.0)
	_assert(chat_ok and String(((st["b_chats"] as Array)[0] as Dictionary).get("text", "")) == "近处你好呀", "4.9 live <=14-tile chat delivered verbatim to Client B")

	# Move Client B 30 tiles away -> Client A speaks -> Client B MUST receive murmur with ZERO text!
	cli_b.send_move(82.0, 64.0, 82.0, 64.0, [])
	for _w in range(6):
		await process_frame
	cli_a.send_say("远处的悄悄话", "", 2)
	var mur_ok := await _wait_until(func() -> bool: return (st["b_murmurs"] as Array).size() >= 1, 4.0)
	var mur_msg: Dictionary = (st["b_murmurs"] as Array)[0] as Dictionary if mur_ok else {}
	_assert(mur_ok and not mur_msg.has("text"), "4.10 live >14-tile speech downgraded to text-free murmur", mur_msg)

	# Move Client B back next to Client A for fishing, co-sit & gift claim
	cli_b.send_move(52.0, 64.0, 52.0, 64.0, [])
	for _w2 in range(6):
		await process_frame

	# 5) Side-by-side fishing
	cli_a.send_fish("cast", 56.0, 79.0)
	cli_a.send_fish("catch", 56.0, 79.0, "fish_sea_bass", 92.5)
	var fish_ok := await _wait_until(func() -> bool: return (st["b_fish"] as Array).size() >= 2, 4.0)
	_assert(fish_ok, "4.11 live peer_fish cast & catch delivered", (st["b_fish"] as Array).size())

	# 6) Shared furniture place (at valid south-plaza land 51, 64 outside all 16 NO_PLACE_RECTS) + co-sit seat collision + stow
	cli_a.send_furn_place("furn_camp_stool", "", "", 1, 1, 51, 64, 0)
	var fp_ok := await _wait_until(func() -> bool: return not (st["b_furn_placed"] as Dictionary).is_empty(), 4.0)
	var live_fuid := String((st["b_furn_placed"] as Dictionary).get("uid", ""))
	_assert(fp_ok and not live_fuid.is_empty(), "4.12 live furn_placed broadcast received", live_fuid)

	var seat_id := "furn:%s:0" % live_fuid
	cli_a.send_state({"seat_uid": seat_id})
	var sit_ok := await _wait_until(func() -> bool: return String((st["b_peer_state"] as Dictionary).get("seat_uid", "")) == seat_id, 4.0)
	_assert(sit_ok, "4.13 live co-sit seat_uid broadcast received")
	cli_b.send_state({"seat_uid": seat_id})
	var col_ok := await _wait_until(func() -> bool: return String((st["b_err"] as Dictionary).get("code", "")) == "seat_occupied", 4.0)
	_assert(col_ok, "4.14 live server rejects duplicate seat occupancy (seat_occupied)", st["b_err"])
	cli_a.send_furn_stow(live_fuid)
	var stow_ok := await _wait_until(func() -> bool: return not live_fuid.is_empty() and String(st["b_furn_stowed"]) == live_fuid, 4.0)
	_assert(stow_ok, "4.15 live furn_stowed broadcast received", {"expected": live_fuid, "got": st["b_furn_stowed"]})

	# 7) Atomic ground gift drop & claim -> signed 0 G harbor_gift!
	cli_a.send_item_drop("live_drop_1", {"id": "furn_wooden_chair", "qty": 1, "name": "木椅", "category": "furniture"}, 51.0, 64.0)
	var dr_ok := await _wait_until(func() -> bool: return not (st["b_drop"] as Dictionary).is_empty(), 4.0)
	var live_duid := String((st["b_drop"] as Dictionary).get("drop_uid", ""))
	_assert(dr_ok and not live_duid.is_empty(), "4.16 live drop_spawned broadcast received", live_duid)

	cli_b.send_item_claim(live_duid)
	var cl_ok := await _wait_until(func() -> bool: return not (st["a_claimed"] as Dictionary).is_empty() and not (st["b_claimed"] as Dictionary).is_empty(), 4.0)
	var b_granted: Dictionary = (st["b_claimed"] as Dictionary).get("granted_item", {}) as Dictionary
	var b_gmeta: Dictionary = b_granted.get("meta", {}) as Dictionary
	_assert(cl_ok and bool(b_gmeta.get("harbor_gift", false)) and int(b_gmeta.get("sell_price_override", -1)) == 0, "4.17 live atomic item_claim -> drop_claimed with harbor_gift + 0 G", b_gmeta)

	# 8) Explicit bye via leave_room_gracefully -> immediate peer_left + drop purged (zero 50s ghost slot even on shutdown/slot-switch!)
	cli_a.send_bye()
	var bye_ok := await _wait_until(func() -> bool: return bool(st["a_bye_ack"]) and String(st["b_peer_left"]) == id_a.fp_id, 4.0)
	_assert(bye_ok, "4.18 explicit bye yields immediate bye_ack & peer_left (0 ghost slot)", {"a_bye_ack": st["a_bye_ack"], "b_peer_left": st["b_peer_left"], "expected_fp": id_a.fp_id})

	cli_a.leave_room_gracefully()
	cli_b.leave_room_gracefully()
	cli_a.queue_free()
	cli_b.queue_free()
	await process_frame
	_sections_done += 1


static func _find_pocket_slot(k: IsleKernel, iid: String) -> int:
	for si in range(k.pockets.capacity):
		if String(k.pockets.get_slot(si).get("id", "")) == iid:
			return si
	return -1


func _create_mock_gateway_script() -> GDScript:
	var gs := GDScript.new()
	gs.source_code = """extends "res://scripts/isle/agents/isle_resident_gateway.gd"
var reset_count: int = 0
var ingested_chats: Array[Dictionary] = []
var heard_by_fp: Dictionary = {}
func reset_harbor_session() -> void:
	reset_count += 1
func ingest_harbor_earshot_chat(msg: Dictionary, _now_override_sec: float = -1.0) -> void:
	ingested_chats.append(msg.duplicate(true))
	var fp := String(msg.get("from_fp", "")).to_lower()
	var arr: Array = heard_by_fp.get(fp, []) as Array
	arr.append({"text": String(msg.get("text", "")), "time_hm": String(msg.get("time_hm", "12:00"))})
	heard_by_fp[fp] = arr
func get_harbor_heard_lines_for_peer(fp_id: String) -> Array:
	return (heard_by_fp.get(fp_id.to_lower(), []) as Array).duplicate(true)
"""
	gs.reload()
	return gs


func _test_review_p0_p3_fixes(cat: ValleyCatalog) -> void:
	print("-- 5. Deep Review P0-P3 Regression Fixes (Dual-Full Overflow, Welcome/ByeAck Reconcile, FIFO Errors, Freed Safety, Nav Move, Seats, W2-A) --")
	var tmp_dir := OS.get_user_data_dir().path_join("harbor_w2b_s5_%d" % Time.get_ticks_usec())
	var k := _boot_ready_kernel("w2b_s5", tmp_dir, cat)
	if k == null:
		return

	# Verify P3-1 dead cache removed
	_assert(k.get("_harbor_earshot_cache") == null, "5.0 P3-1 dead _harbor_earshot_cache removed")

	# Attach lightweight duck-typed gateway mock on top of resident_gateway contract for P2-1 assertions
	var mock_gw := Node.new()
	mock_gw.set_script(_create_mock_gateway_script())
	root.add_child(mock_gw)
	var orig_gw := k.resident_gateway
	k.resident_gateway = mock_gw

	k.depart_to_harbor(true)
	k.harbor_net.record_sent_for_test = true
	var my_fp := k.harbor_identity.fp_id
	var sh := k.harbor_shared_items
	var peers := k.harbor_peers
	_assert(int(mock_gw.get("reset_count")) >= 1, "5.1 P2-1 reset_harbor_session called on Harbor depart", mock_gw.get("reset_count"))

	# === P0-1: Dual-Full (pockets 20/20 FULL + home.storage at full capacity) -> migration_overflow ZERO rollback! ===
	k.session.commit_op("test", "fill_pockets_and_storage_full", func() -> Dictionary:
		for si in range(k.pockets.capacity):
			if k.pockets.get_slot(si).is_empty():
				k.pockets.slots[si] = {"id": "weed_clump", "qty": 1, "durability": 0, "variant": "", "meta": {}}
		var st_cap := k.home.get_storage_capacity()
		while k.home.storage_items.size() < st_cap:
			k.home.storage_items.append({"id": "furn_bookshelf", "qty": 1, "durability": 0, "variant": "", "meta": {}})
		k.nook_miles.add_harbor_escrow({
			"escrow_id": "dual_full_1",
			"kind": "placed",
			"furn_uid": "f_df_1",
			"drop_uid": "",
			"client_drop_id": "",
			"slot_snapshot": {"id": "furn_camp_stool", "qty": 1, "durability": 0, "variant": "", "meta": {}},
		})
		return {"ok": true}
	)
	_assert(not k.home.can_store_item("furn_camp_stool", 1, "", {}, k.db), "5.1b P0-1 home.storage verified 100% full")
	var df_rec = sh.reconcile_harbor_escrow(false)
	_assert(bool(df_rec.get("ok", false)) and int(df_rec.get("to_overflow", 0)) == 1, "5.2 P0-1 dual-full escrow reconciles cleanly to migration_overflow (0 rollback)", df_rec)
	_assert(k.home.validate_state().is_empty(), "5.3 P0-1 home.validate_state() passes 100% after migration_overflow", k.home.validate_state())
	sh.on_drop_claimed({
		"drop_uid": "d_df_gift",
		"client_drop_id": "cd_df_gift",
		"owner_fp": "hb_5555555555555555",
		"claimer_fp": my_fp,
		"reclaimed": false,
		"granted_item": {
			"id": "furn_wooden_chair",
			"qty": 1,
			"variant": "",
			"meta": {"harbor_gift": true, "gift_from_fp": "hb_5555555555555555", "gift_from_name": "海风", "gift_from_home": "蓝湾", "sell_price_override": 0},
		},
	})
	var found_ovf_gift := false
	for mo_v in k.home.migration_overflow:
		var mo := mo_v as Dictionary
		var mm: Dictionary = mo.get("meta", {}) as Dictionary
		if String(mo.get("id", "")) == "furn_wooden_chair" and bool(mm.get("harbor_gift", false)) and int(mm.get("sell_price_override", -1)) == 0:
			found_ovf_gift = true
	_assert(found_ovf_gift and k.home.validate_state().is_empty(), "5.4 P0-1 won harbor_gift preserved in migration_overflow with 0 G & 0 rollback")

	# Free 5 pocket slots for subsequent P0-2 ~ P0-5 tests
	k.session.commit_op("test", "free_slots_for_p02", func() -> Dictionary:
		var freed := 0
		for si in range(k.pockets.capacity):
			if String(k.pockets.get_slot(si).get("id", "")) == "weed_clump":
				k.pockets.slots[si] = {}
				freed += 1
				if freed >= 6:
					break
		return {"ok": true}
	)

	# === P0-2: welcome resumed=false & resumed=true escrow reconciliation + grace_timeout offline cleanup ===
	# Case A: resumed == true where d_claimed_grace was claimed while disconnected & d_live_grace is still on ground!
	k.session.commit_op("test", "seed_welcome_resumed_true", func() -> Dictionary:
		k.nook_miles.add_harbor_escrow({
			"escrow_id": "esc_f_live",
			"kind": "placed",
			"furn_uid": "f_live_1",
			"drop_uid": "",
			"client_drop_id": "",
			"slot_snapshot": {"id": "furn_camp_stool", "qty": 1, "durability": 0, "variant": "", "meta": {}},
		})
		k.nook_miles.add_harbor_escrow({
			"escrow_id": "cd_claimed_grace",
			"kind": "drop",
			"furn_uid": "",
			"drop_uid": "d_claimed_grace",
			"client_drop_id": "cd_claimed_grace",
			"slot_snapshot": {"id": "fruit_apple", "qty": 1, "durability": 0, "variant": "", "meta": {}},
		})
		k.nook_miles.add_harbor_escrow({
			"escrow_id": "cd_still_live",
			"kind": "drop",
			"furn_uid": "",
			"drop_uid": "d_still_live",
			"client_drop_id": "cd_still_live",
			"slot_snapshot": {"id": "fruit_peach", "qty": 1, "durability": 0, "variant": "", "meta": {}},
		})
		return {"ok": true}
	)
	var apples_before_w1 := k.pockets.count_item("fruit_apple")
	k._on_harbor_welcome({
		"resumed": true,
		"peers": [],
		"placed_furniture": [{"uid": "f_live_1", "owner_fp": my_fp, "owner_name": "青芽", "item_id": "furn_camp_stool", "gx": 35, "gz": 58, "fp_w": 1, "fp_d": 1, "rot": 0}],
		"ground_drops": [{"drop_uid": "d_still_live", "client_drop_id": "cd_still_live", "owner_fp": my_fp, "gx": 52.0, "gz": 56.0, "item": {"id": "fruit_peach", "qty": 1}}],
	})
	_assert(sh.get_placed_furniture_count() == 1, "resumed furniture restored on valid harbor land")
	_assert(k.pockets.count_item("fruit_apple") == apples_before_w1, "5.5 P0-2 resumed=true consumes grace-claimed drop (ZERO 1->2 dupe!)")
	_assert(k.nook_miles.count_harbor_escrow() == 2, "5.6 P0-2 resumed=true keeps live furniture + live unclaimed drop in escrow", k.nook_miles.count_harbor_escrow())

	# Case B: resumed == false (>50s expired -> server purged furniture & unclaimed drop) -> BOTH refunded & stale scene cleared!
	var stools_before_w2 := k.pockets.count_item("furn_camp_stool")
	var peaches_before_w2 := k.pockets.count_item("fruit_peach")
	k._on_harbor_welcome({
		"resumed": false,
		"peers": [],
		"placed_furniture": [],
		"ground_drops": [],
	})
	_assert(sh.get_placed_furniture_count() == 0, "5.7 P0-2 resumed=false clears stale Harbor furniture visuals")
	_assert(k.nook_miles.harbor_escrow.is_empty(), "5.8 P0-2 resumed=false reconciles all expired escrow entries")
	_assert(k.pockets.count_item("furn_camp_stool") == stools_before_w2 + 1 and k.pockets.count_item("fruit_peach") == peaches_before_w2 + 1, "5.9 P0-2 resumed=false refunds expired furniture & unclaimed drop to pockets")

	# Case C: grace_timeout -> offline fallback cleans peers/scene & refunds escrow
	k._harbor_last_net_state = IsleHarborNetClientScript.STATE_RECONNECTING
	peers.add_or_update_peer({"fp_id": "hb_4444444444444444", "name": "风铃", "home": "星岛", "cx": 52.0, "cz": 56.0})
	k.session.commit_op("test", "seed_grace_timeout_escrow", func() -> Dictionary:
		k.nook_miles.add_harbor_escrow({
			"escrow_id": "esc_gt_1",
			"kind": "placed",
			"furn_uid": "f_gt_1",
			"drop_uid": "",
			"client_drop_id": "",
			"slot_snapshot": {"id": "furn_bookshelf", "qty": 1, "durability": 0, "variant": "", "meta": {}},
		})
		return {"ok": true}
	)
	var books_before_gt := k.pockets.count_item("furn_bookshelf")
	k._on_harbor_net_state_changed(IsleHarborNetClientScript.STATE_OFFLINE, "单人漫步")
	_assert(peers.get_peer_count() == 0 and k.nook_miles.harbor_escrow.is_empty() and k.pockets.count_item("furn_bookshelf") == books_before_gt + 1, "5.10 P0-2 grace_timeout offline fallback clears peers & refunds escrow")

	# === P0-3: bye_ack.returned_drop_ids reconciliation (anti-dupe on room switch!) ===
	k.session.commit_op("test", "seed_bye_ack_escrow", func() -> Dictionary:
		k.nook_miles.add_harbor_escrow({
			"escrow_id": "cd_bye_returned",
			"kind": "drop",
			"furn_uid": "",
			"drop_uid": "d_bye_ret",
			"client_drop_id": "cd_bye_returned",
			"slot_snapshot": {"id": "fruit_orange", "qty": 1, "durability": 0, "variant": "", "meta": {}},
		})
		k.nook_miles.add_harbor_escrow({
			"escrow_id": "cd_bye_already_claimed",
			"kind": "drop",
			"furn_uid": "",
			"drop_uid": "d_bye_clm",
			"client_drop_id": "cd_bye_already_claimed",
			"slot_snapshot": {"id": "fruit_pear", "qty": 1, "durability": 0, "variant": "", "meta": {}},
		})
		return {"ok": true}
	)
	var oranges_before := k.pockets.count_item("fruit_orange")
	var pears_before := k.pockets.count_item("fruit_pear")
	k._on_harbor_bye_acked({"t": "bye_ack", "returned_drop_ids": ["cd_bye_returned"]})
	_assert(k.pockets.count_item("fruit_orange") == oranges_before + 1 and k.pockets.count_item("fruit_pear") == pears_before and k.nook_miles.harbor_escrow.is_empty(), "5.11 P0-3 bye_ack refunds ONLY returned_drop_ids & consumes claimed drop (ZERO dupe!)")

	# === P0-4: FIFO _pending_mutations & strict item_claim drop_uid error attribution ===
	k.session.commit_op("test", "seed_p04_pending_drop", func() -> Dictionary:
		k.nook_miles.add_harbor_escrow({
			"escrow_id": "cd_p04_1",
			"kind": "drop",
			"furn_uid": "",
			"drop_uid": "",
			"client_drop_id": "cd_p04_1",
			"slot_snapshot": {"id": "fruit_cherry", "qty": 1, "durability": 0, "variant": "", "meta": {}},
		})
		return {"ok": true}
	)
	sh._pending_mutations.append({"op": "item_drop", "escrow_id": "cd_p04_1", "item_id": "fruit_cherry", "gx": 51, "gz": 56, "client_drop_id": "cd_p04_1"})
	var cherries_before := k.pockets.count_item("fruit_cherry")
	# 1) item_claim too_far carries `drop_uid` -> MUST NOT refund pending item_drop!
	sh.on_server_error({"t": "error", "code": "too_far", "drop_uid": "d_other_peer"})
	_assert(k.pockets.count_item("fruit_cherry") == cherries_before and sh._pending_mutations.size() == 1 and k.nook_miles.count_harbor_escrow() == 1, "5.12 P0-4 item_claim error with drop_uid does NOT refund item_drop escrow")
	# 2) item_drop no_place_zone (no drop_uid) -> pops FIFO & refunds exactly once (idempotent)!
	sh.on_server_error({"t": "error", "code": "no_place_zone"})
	sh.on_server_error({"t": "error", "code": "no_place_zone"})
	_assert(k.pockets.count_item("fruit_cherry") == cherries_before + 1 and sh._pending_mutations.is_empty() and k.nook_miles.harbor_escrow.is_empty(), "5.13 P0-4 item_drop no_place_zone refunds FIFO escrow strictly once")

	# === P0-5: Pending won UGC gift blueprint claim flushed on clear_runtime_scene (ZERO silent loss!) ===
	sh._pending_gift_bp_claims["bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"] = [{
		"item_id": "ugc_pending_gift_1",
		"qty": 1,
		"variant": "",
		"meta": {"harbor_gift": true, "gift_from_fp": "hb_6666666666666666", "gift_from_name": "星尘", "gift_from_home": "月湖", "sell_price_override": 0},
	}]
	var stools_before_p05 := k.pockets.count_item(IsleHarborSharedItemsScript.FALLBACK_FURN_ITEM_ID)
	sh.clear_runtime_scene(true)
	_assert(k.pockets.count_item(IsleHarborSharedItemsScript.FALLBACK_FURN_ITEM_ID) == stools_before_p05 + 1 and sh._pending_gift_bp_claims.is_empty(), "5.14 P0-5 clear_runtime_scene flushes pending won UGC gift to pockets (0 loss)")

	# === P1-1: Freed actor/bobber safety ===
	peers.add_or_update_peer({"fp_id": "hb_3333333333333333", "name": "松风", "home": "松谷", "cx": 52.0, "cz": 56.0})
	var p3_act: Node = (peers._peers["hb_3333333333333333"] as Dictionary)["actor"] as Node
	p3_act.free() # Simulate abrupt scene teardown freeing peer actor out from under pool!
	peers.tick_peers(0.016)
	peers.update_visibility_sleep()
	peers.sync_camera_angles(-28.5, 0.0)
	peers.clear_all_peers()
	_assert(peers.get_peer_count() == 0, "5.15 P1-1 freed peer actor causes ZERO cast error & cleans cleanly")

	# === P1-2 + P2-3: HTTPRequest body_size_limit, cancel_all, and _session_epoch guard ===
	var tmp_req = k.harbor_net._spawn_http_request(IsleHarborNetClientScript.MAX_BLOB_BYTES)
	_assert(tmp_req.body_size_limit == 24576 and k.harbor_net._active_http_nodes.size() >= 1, "5.16 P2-3 GET blob HTTPRequest enforces body_size_limit == 24576")
	var stale_epoch = k.harbor_net._session_epoch
	var stale_fired := {"flag": false}
	var cb_stale := func(_h: String, _d: Dictionary) -> void: stale_fired["flag"] = true
	k.harbor_net.blob_ready.connect(cb_stale)
	k.harbor_net.leave_room_gracefully()
	_assert(k.harbor_net._active_http_nodes.is_empty(), "5.17 P1-2 leave_room_gracefully cancels & clears all inflight HTTPRequests")
	k.harbor_net._emit_blob_ready_deferred("cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc", {"v": 1}, stale_epoch)
	_assert(not bool(stale_fired["flag"]), "5.18 P1-2 stale _session_epoch deferred blob_ready suppressed")
	k.harbor_net.blob_ready.disconnect(cb_stale)

	# === P1-3: Real _nav_waypoints & walk/interact/sit/stand send_move ===
	k.harbor_net.sent_frames_log.clear()
	k.teleport_player_to_cell(Vector2i(50, 56))
	var walk_dst = k.harbor_excursion.harbor_map.cell_center_world(56, 56)
	k._dispatch_rimworld_action({"kind": "walk", "stand_pos": walk_dst, "face_pos": walk_dst})
	var got_move_wps := false
	for sf in k.harbor_net.sent_frames_log:
		if String(sf.get("t", "")) == "move" and (sf.get("waypoints", []) as Array).size() >= 2:
			got_move_wps = true
			break
	_assert(got_move_wps, "5.19 P1-3 Harbor walk sends REAL non-empty _nav_waypoints", k.harbor_net.sent_frames_log)

	# === P1-4: Furniture removal stands up remote peers + seat_occupied stands up local hero ===
	sh.on_furn_placed({"uid": "f_sit_test", "owner_fp": my_fp, "owner_name": "青芽", "item_id": "furn_camp_stool", "gx": 35, "gz": 58, "fp_w": 1, "fp_d": 1, "rot": 0})
	peers.add_or_update_peer({"fp_id": "hb_2222222222222222", "name": "云朵", "home": "云岛", "cx": 35.0, "cz": 58.0, "seat_uid": "furn:f_sit_test:0"})
	_assert(String(peers.get_peer_state("hb_2222222222222222").get("seat_uid", "")) == "furn:f_sit_test:0", "5.20a P1-4 peer seated on shared furniture")
	sh.on_furn_stowed("f_sit_test", my_fp)
	_assert(String(peers.get_peer_state("hb_2222222222222222").get("seat_uid", "")) == "", "5.20b P1-4 stowing shared furniture stands up seated remote peer")

	# Optimistic local sit rejected by server `seat_occupied` -> local hero stands up!
	sh.on_furn_placed({"uid": "f_sit_rej", "owner_fp": "hb_2222222222222222", "owner_name": "云朵", "item_id": "furn_camp_stool", "gx": 36, "gz": 58, "fp_w": 1, "fp_d": 1, "rot": 0})
	k._handle_outdoor_furniture_interact({"kind": "outdoor_sit", "pid": "hb_sh_f_sit_rej", "item_id": "furn_camp_stool", "seat_hint": k.player_actor.current_anchor_pos})
	_assert(k._outdoor_seated and k._harbor_active_seat_uid == "furn:f_sit_rej:0", "5.21a P1-4 local hero optimistically seated on Harbor shared furniture")
	# Wave 3 regression: stale pre-sit state_ack (e.g. from held_tool/lantern before sit) MUST NOT knock hero off pending seat, while post-confirm eviction DOES!
	k._on_harbor_state_ack({"t": "state_ack", "seat_uid": "", "held_tool": ""})
	_assert(k._outdoor_seated and k._harbor_active_seat_uid == "furn:f_sit_rej:0", "5.21a2 Wave 3: stale pre-sit state_ack does not unseat pending sit")
	k._on_harbor_state_ack({"t": "state_ack", "seat_uid": "furn:f_sit_rej:0", "held_tool": ""})
	_assert(not k._harbor_seat_pending_ack and k._outdoor_seated, "5.21a3 Wave 3: matching state_ack confirms seat")
	sh.on_server_error({"t": "error", "code": "seat_occupied"})
	_assert(not k._outdoor_seated and k._harbor_active_seat_uid.is_empty(), "5.21b P1-4 server error seat_occupied stands local hero back up")

	# === P2-1: heard_lines dedup (no 2x duplicate!) & from_home enrichment ===
	k._on_harbor_chat_received({"msg_id": "m_dedup_1", "from_fp": "hb_2222222222222222", "from_name": "云朵", "text": "海鸥飞过来了"})
	var ing: Array = mock_gw.get("ingested_chats") as Array
	_assert(ing.size() == 1 and String((ing[0] as Dictionary).get("from_home", "")) == "云岛", "5.22 P2-1 ingest_harbor_earshot_chat enriched with peer from_home", ing)
	var dedup_lines = peers.get_heard_lines_for_peer("hb_2222222222222222", mock_gw)
	_assert(dedup_lines.size() == 1, "5.23 P2-1 get_heard_lines_for_peer returns 1 deduplicated line (not 2x!)", dedup_lines)

	# === P2-2: Deferred chat focus when set_chat_target called while overlay suppressed by closing passport modal ===
	var ov := k.ui_root.harbor_overlay
	ov.set_suppressed_by_ui(true)
	_assert(not ov.visible, "5.24a P2-2 overlay suppressed while modal open")
	ov.set_chat_target("hb_2222222222222222", "云朵", true)
	_assert(ov._pending_focus_chat, "5.24b P2-2 set_chat_target queues _pending_focus_chat while hidden")
	ov.set_suppressed_by_ui(false)
	_assert(ov.visible and not ov._pending_focus_chat, "5.24c P2-2 restoring overlay visibility consumes _pending_focus_chat")

	# === P2-4: Hover & right-click over Harbor overlay blocked from leaking to 3D world ===
	ov.size = Vector2(1280, 720)
	ov.update_route_status("connected", "公共 1 线", false, 1, "", 2)
	ov._compute_layout()
	var pill_pt: Vector2 = ov._route_pill_rect.get_center()
	var scr_pill: Vector2 = pill_pt * float(k.ui_root.ui_pixel_scale)
	_assert(k.ui_root.is_harbor_overlay_hit(scr_pill), "5.25a P2-4 ui_root.is_harbor_overlay_hit detects top route pill")
	k._on_world_hovered(scr_pill, {"ok": true, "pos": Vector3.ZERO, "cell": Vector2i(50, 56)})
	k._on_world_right_clicked(scr_pill, {"ok": true, "pos": Vector3.ZERO, "cell": Vector2i(50, 56)})
	_assert(not k.ui_root.context_menu.is_open, "5.25b P2-4 right-click over Harbor overlay does not open world context menu")

	# === Sign-off Guards: cross-action rate_limited / wrong-op mutation pop & bye_ack switch null-_ws safety ===
	sh._pending_mutations.clear()
	var seed_r := k.session.commit_op("test", "seed_signoff_guard_drop", func() -> Dictionary:
		k.nook_miles.harbor_escrow.clear()
		k.nook_miles.add_harbor_escrow({
			"escrow_id": "esc_guard_drop",
			"kind": "drop",
			"furn_uid": "",
			"drop_uid": "",
			"client_drop_id": "cd_guard",
			"slot_snapshot": {"id": "fruit_apple", "qty": 1, "durability": 0, "variant": "", "meta": {}},
		})
		return {"ok": true}
	)
	sh._pending_mutations.append({"op": "item_drop", "escrow_id": "esc_guard_drop", "client_drop_id": "cd_guard"})
	sh.on_server_error({"t": "error", "code": "rate_limited", "action": "say"})
	sh.on_server_error({"t": "error", "code": "furn_limit_reached", "action": "furn_place"})
	_assert(sh._pending_mutations.size() == 1 and k.nook_miles.harbor_escrow.size() == 1, "5.26a Sign-off: unrelated say rate_limited & furn_place error never pop/refund pending item_drop", [sh._pending_mutations.size(), k.nook_miles.harbor_escrow.size(), seed_r])
	sh.on_server_error({"t": "error", "code": "rate_limited", "action": "item_drop"})
	_assert(sh._pending_mutations.is_empty() and k.nook_miles.harbor_escrow.is_empty(), "5.26b Sign-off: exact item_drop rate_limited cleanly pops and refunds pending item_drop")

	var switch_net := IsleHarborNetClientScript.new()
	root.add_child(switch_net)
	switch_net.harbor_identity = k.nook_miles.harbor_identity
	switch_net._pending_switch = {"profile_ctx": {}, "mode": "auto", "channel_id": 0, "passcode": ""}
	switch_net.handle_incoming_message({"t": "bye_ack", "returned_drop_ids": [], "removed_furn_uids": []})
	switch_net._drain_ws_packets()
	_assert(switch_net._pending_switch.is_empty() and switch_net._bye_flush_timer == 0.0, "5.27 Sign-off: bye_ack switch resets _bye_flush_timer & _drain_ws_packets tolerates null/replaced _ws")
	switch_net.queue_free()

	# Wave 3 regressions: Harbor profile title from nook_miles.get_full_title() & _reset_gateway_harbor_session zeroes _harbor_speech_gen
	var prof_w3: Dictionary = k._build_harbor_self_profile()
	_assert(not String(prof_w3.get("title", "")).is_empty(), "5.28 Wave 3: _build_harbor_self_profile populates equipped title from nook_miles", prof_w3.get("title", ""))
	k._harbor_speech_gen = 7
	k._reset_gateway_harbor_session()
	_assert(k._harbor_speech_gen == 0, "5.29 Wave 3: _reset_gateway_harbor_session resets _harbor_speech_gen to 0", k._harbor_speech_gen)

	# Restore original gateway & verify shutdown_kernel cleans cleanly
	k.resident_gateway = orig_gw
	mock_gw.queue_free()
	_free_kernel(k)
	await process_frame
	_sections_done += 1
