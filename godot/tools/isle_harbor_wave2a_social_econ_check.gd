extends SceneTree
## Harbor ("海港") Wave 2-A Comprehensive Verification Suite (`isle_harbor_wave2a_social_econ_check.gd`):
##   1. `IslePassportModal` Remote Traveler Public Card & One-Click Block:
##      - Auto cover-theme switching (`lake` pine-green vs `island` harbor-navy, incl. `is_lake` fallback)
##      - Live 3D `VoxelActorRig` / 3D portrait rendering (`VoxelPaintBook` instance, serialized dict, recipe)
##      - Read-only title plaque (never opens `_word_tray_open`, hides local `个人档案`)
##      - Earshot-only `heard_lines` rendering + live `update_remote_peer_card`
##      - One-click「屏蔽此人」immediately strips custom `paint_book` to plain default appearance,
##        hides heard lines, disables「对 Ta 说话」, and emits `peer_block_toggled`; unblock restores it
##      -「对 Ta 说话」emits `peer_say_to_requested` and cleanly closes & clears remote mode
##      - Zero state contamination when reopening local player passport
##      - 4-resolution layout audit (`1320x828`, `1280x720`, `800x500`, `540x360`): 0 overflow, 0 overlaps
##   2. `IsleHarborWakeThrottler` + `IsleResidentGateway`:
##      - Adaptive 2.5-6.0s debounce batching + <=10.0s hard cap
##      - View-lottery miss -> 0 wake events (0 tokens) while recorded in `heard_ring` & `self.observe`
##      - View-lottery hit -> single merged `harbor_earshot_batch` event with speaker metadata
##      - Consecutive reply `talk_debt` probability decay (`0.38 * 0.45^debt`), 8.0s cooldown & 45s decay
##      - Targeted priority (`target_fp == my_fp_id` and `@名字` / direct callout): 1.2s & lottery bypass
##        plus 3-in-15s extreme burst hard guard (6.0s cooldown)
##      - Blocked `fp_id`, `murmur`, empty text 100% dropped; self-echo recorded without self-wake
##      - Native `maibot_companion` direct pass-through (zero double-debounce!)
##      - Player typing/speaking increments `speech_gen`, wipes pending batch, rejects stale Agent
##        speech (`preempted_by_player`) on BOTH `action.submit("say")` and Harbor `chat.send`,
##        pushes `harbor_player_spoke`, and forwards valid Agent replies to `harbor_agent_say`
##   3. Phase 4 `harbor_gift: true` 0 G Economy & Anti-Stacking Laundering:
##      - Trophy gold fish (`length_mm` + `gold`), non-native fruit, 200% hot-item furniture, fresh dish:
##        all quote 0 G across shop counter, 24h drop-off box, Bell Boom 6/5, and seasonal derby box
##      - Strict anti-laundering isolation in `IslePockets` (add/merge/sort), `IsleHome.storage_items`,
##        `IsleHome.fridge_items` (incl. perishable fresh items & cross-sender gifts), plus placement/stow retention.

const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleClockScript = preload("res://scripts/isle/world/isle_clock.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleHomeScript = preload("res://scripts/isle/facilities/isle_home.gd")
const IsleShopScript = preload("res://scripts/isle/facilities/isle_shop.gd")
const IsleTownHallScript = preload("res://scripts/isle/facilities/isle_town_hall.gd")
const IsleSeasonalEventsScript = preload("res://scripts/isle/facilities/isle_seasonal_events.gd")
const IsleFoodEcologyScript = preload("res://scripts/isle/activities/isle_food_ecology.gd")
const IsleVisitorsScript = preload("res://scripts/isle/facilities/isle_visitors.gd")
const IsleDiyScript = preload("res://scripts/isle/activities/isle_diy.gd")
const IslePassportModalScript = preload("res://scripts/isle/ui/isle_passport_modal.gd")
const IsleHarborWakeThrottlerScript = preload("res://scripts/isle/agents/isle_harbor_wake_throttler.gd")
const IsleResidentGatewayScript = preload("res://scripts/isle/agents/isle_resident_gateway.gd")
const VoxelPaintBookScript = preload("res://scripts/voxel_character/voxel_paint_book.gd")
const VoxelBridgeScript = preload("res://scripts/voxel_character/voxel_recipe_bridge.gd")

const FOUR_RES: Array[Vector2i] = [
	Vector2i(1320, 828),
	Vector2i(1280, 720),
	Vector2i(800, 500),
	Vector2i(540, 360),
]

var _pass: int = 0
var _fail: int = 0
var _failures: Array[String] = []
var _sections_done: int = 0


class MockHarborIdentity extends RefCounted:
	var fp_id: String = "hb_1111222233334444"
	var blocked_fps: Dictionary = {}

	func is_blocked(fp: String) -> bool:
		return bool(blocked_fps.get(fp, false))


class MockOnboarding extends RefCounted:
	var player_name: String = "麦麦"


class MockHeroLife extends RefCounted:
	var activity: String = ""
	var plan: Array = []

	func busy(k: Node) -> bool:
		return k != null and k.has_method("is_on_harbor") and bool(k.call("is_on_harbor"))

	func status() -> Dictionary:
		return {"current": {}}


class MockPlayerController extends RefCounted:
	var player_commanded_move: bool = false
	var _pending_action: Dictionary = {}

	func is_moving() -> bool:
		return false


class MockVillagers extends RefCounted:
	var manager_only: bool = true
	var roster: Dictionary = {}


class MockHarborKernel extends Node:
	var on_harbor: bool = true
	var tile_map := preload("res://scripts/isle/world/isle_tile_map.gd").new()
	var session = null
	var villagers := MockVillagers.new()
	var hero_life := MockHeroLife.new()
	var player_controller := MockPlayerController.new()
	var player_actor = null
	var _live_song_steps_left: int = 0
	var onboarding := MockOnboarding.new()
	var harbor_identity := MockHarborIdentity.new()
	var said_log: Array[Dictionary] = []

	func is_on_harbor() -> bool:
		return on_harbor

	func is_multiplayer_active() -> bool:
		return is_on_harbor()

	func get_harbor_status_snapshot() -> Dictionary:
		return {
			"room_id": "pub-1",
			"display_label": "公共 1 线",
			"peer_count": 4,
			"connected": true,
		}

	func harbor_agent_say(text: String, target_fp: String, speech_gen: int) -> Dictionary:
		said_log.append({
			"text": text,
			"target_fp": target_fp,
			"speech_gen": speech_gen,
		})
		return {"ok": true, "text": text, "target_fp": target_fp, "speech_gen": speech_gen}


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


func _run_all() -> void:
	print("=== MaiValley Harbor Wave 2-A Social & Economy Verification Suite ===")
	var db := IsleContentDBScript.new()
	_assert(db.load_all(), "0.1 IsleContentDB loads cleanly", db.items.size())

	await _test_passport_remote_peer_card(db)
	_test_harbor_wake_throttler_and_gateway()
	_test_harbor_gift_economy_and_anti_laundering(db)

	_assert(_sections_done == 3, "9.1 All 3 Wave 2-A sections completed", _sections_done)
	if _fail > 0:
		printerr("ISLE_HARBOR_WAVE2A_CHECK_FAIL pass=%d fail=%d" % [_pass, _fail])
		for f_msg in _failures:
			printerr("  -> %s" % f_msg)
		quit(1)
		return
	print("ISLE_HARBOR_WAVE2A_CHECK_PASS pass=%d fail=0" % _pass)
	quit(0)


func _set_ctrl_res(ctrl: Control, res: Vector2i) -> void:
	ctrl.set_anchors_preset(Control.PRESET_TOP_LEFT)
	ctrl.position = Vector2.ZERO
	ctrl.size = Vector2(float(res.x), float(res.y))
	ctrl.custom_minimum_size = Vector2(float(res.x), float(res.y))


func _make_custom_peer_book() -> VoxelPaintBookScript:
	var pb := VoxelPaintBookScript.new(true)
	pb.style("top", 2)
	pb.set_slot_dye("top", "e85d75")
	pb.recolor(false, Color("#3B82C4"))
	pb.rebuild()
	return pb


func _test_passport_remote_peer_card(db: IsleContentDBScript) -> void:
	print("-- 1. IslePassportModal Remote Traveler Public Card, Block Strip & 4-Res Layout --")
	var modal := IslePassportModalScript.new()
	var onb := IsleOnboardingScript.new()
	onb.player_name = "麦麦"
	onb.island_name = "青草岛"
	onb.hemisphere = "north"
	onb.native_fruit = "fruit_apple"
	var miles := IsleNookMilesScript.new()
	miles.setup(db)
	var wallet := IsleWalletScript.new()
	wallet.add_pocket_bells(12345)
	wallet.add_miles(2000)

	modal.setup(db, onb, miles, wallet)
	modal.biome_override = "island"
	root.add_child(modal)
	_set_ctrl_res(modal, Vector2i(1320, 828))
	await process_frame

	var block_events: Array[Dictionary] = []
	var say_events: Array[Dictionary] = []
	modal.peer_block_toggled.connect(func(fp: String, blk: bool) -> void:
		block_events.append({"fp": fp, "blocked": blk})
	)
	modal.peer_say_to_requested.connect(func(fp: String, nm: String) -> void:
		say_events.append({"fp": fp, "name": nm})
	)

	# 1.1 Open remote LAKE traveler with custom VoxelPaintBook instance
	var custom_book := _make_custom_peer_book()
	var peer_lake := {
		"fp_id": "hb_0123456789abcdef",
		"name": "松子",
		"home_name": "松岚湖",
		"home_biome": "lake",
		"title": "吹海风的旅人",
		"paint_book": custom_book,
		"blocked": false,
		"heard_lines": [
			{"text": "今天海港的潮声好清澈呀！", "time_hm": "14:12"},
			"刚刚在东湾钓到一条大鱼",
			{"text": "要不要一起去篝火旁坐坐？", "time_hm": "14:15"},
			{"text": "我带了刚烤好的苹果派", "time_hm": "14:16"},
		],
	}
	modal.open_remote_peer_card(peer_lake)
	await process_frame

	_assert(modal.is_open and modal.is_remote_peer_mode(), "1.1 open_remote_peer_card activates remote mode")
	_assert(modal.get_remote_peer_fp() == "hb_0123456789abcdef", "1.2 get_remote_peer_fp returns exact fp_id", modal.get_remote_peer_fp())
	_assert(String(modal.get_cover_theme().get("id", "")) == "lake", "1.3 Lake remote peer switches leather cover to COVER_THEME_LAKE", modal.get_cover_theme().get("id", ""))
	_assert(not modal._profile_btn.visible and modal._say_to_btn.visible and modal._block_btn.visible, "1.4 Remote mode hides local 个人档案 and shows 对 Ta 说话 + 屏蔽此人")
	_assert(modal._active_book == custom_book, "1.5 Unblocked remote peer renders custom VoxelPaintBook on 3D portrait")
	_assert(modal._headless_3d_tex != null and modal._headless_3d_tex.get_width() > 0, "1.6 3D portrait texture rendered cleanly in headless mode")

	# Read-only title plaque cannot open word tray
	modal._toggle_word_tray()
	_assert(not modal._word_tray_open, "1.7 Remote mode title plaque is strictly read-only (never opens word tray)")
	_assert(not modal._hit_rects.has("title_plaque"), "1.8 Remote mode omits interactive title_plaque hit rect")

	# 1.2 One-click「屏蔽此人」immediately strips custom paint_book -> plain default preset & emits signal
	modal._block_btn.pressed.emit()
	_assert(bool(modal._remote_peer_info.get("blocked", false)), "1.9 Clicking 屏蔽此人 flips blocked state to true")
	_assert(modal._active_book != custom_book and modal._active_book == modal._remote_plain_book, "1.10 Blocking immediately strips custom paint_book to plain default appearance")
	_assert(modal._say_to_btn.disabled, "1.11 Blocking disables 对 Ta 说话 button")
	_assert(modal._block_btn.display_label == "取消屏蔽", "1.12 Block button switches label to 取消屏蔽", modal._block_btn.display_label)
	_assert(block_events.size() == 1 and String(block_events[0]["fp"]) == "hb_0123456789abcdef" and bool(block_events[0]["blocked"]) == true, "1.13 peer_block_toggled emitted with (fp_id, true)", block_events)

	# 1.3 Unblock restores custom paint_book and re-enables「对 Ta 说话」
	modal._block_btn.pressed.emit()
	_assert(not bool(modal._remote_peer_info.get("blocked", true)), "1.14 Clicking 取消屏蔽 restores unblocked state")
	_assert(modal._active_book == custom_book, "1.15 Unblocking restores custom paint_book on 3D portrait")
	_assert(not modal._say_to_btn.disabled and modal._block_btn.display_label == "屏蔽此人", "1.16 Unblocking re-enables 对 Ta 说话 & resets button label")
	_assert(block_events.size() == 2 and bool(block_events[1]["blocked"]) == false, "1.17 peer_block_toggled emitted with (fp_id, false)")

	# 1.4 Live update_remote_peer_card with serialized VoxelPaintBook Dictionary & island biome (via is_lake=false)
	var peer_island_dict: Dictionary = custom_book.to_voxel_dict(false)
	modal.open_remote_peer_card({
		"fp_id": "hb_fedcba9876543210",
		"name": "珊瑚",
		"home_name": "白鸥屿",
		"is_lake": false,
		"title": "捡贝壳的漫游者",
		"paint_book": peer_island_dict,
		"blocked": false,
		"heard_lines": [],
	})
	_assert(String(modal.get_cover_theme().get("id", "")) == "island", "1.18 Island remote peer switches cover to COVER_THEME_ISLAND")
	_assert(modal._active_book != null and modal._active_book != modal._remote_plain_book, "1.19 Serialized paint_book Dictionary hydrates cleanly for 3D portrait")
	modal.update_remote_peer_card({
		"fp_id": "hb_fedcba9876543210",
		"heard_lines": [{"text": "海鸥飞过栈桥啦", "time_hm": "15:02"}],
	})
	_assert((modal._remote_peer_info.get("heard_lines", []) as Array).size() == 1 and String(modal._remote_peer_info.get("home_name", "")) == "白鸥屿", "1.20 update_remote_peer_card updates heard_lines while preserving existing peer fields")

	# 1.5 4-resolution layout audits (1320x828, 1280x720, 800x500, 540x360) for remote normal, empty, blocked & local modes
	for res in FOUR_RES:
		var rtag := "%dx%d" % [res.x, res.y]
		_set_ctrl_res(modal, res)
		modal.open_remote_peer_card(peer_lake)
		var audit_norm := modal.get_layout_audit()
		_assert(int(audit_norm.get("overflow", -1)) == 0 and int(audit_norm.get("internal_overlaps", -1)) == 0 and bool(audit_norm.get("remote_peer_mode", false)), "1.21.%s Remote card (4 lines) layout clean" % rtag, audit_norm)

		var peer_blk := peer_lake.duplicate(false)
		peer_blk["blocked"] = true
		modal.update_remote_peer_card(peer_blk)
		var audit_blk := modal.get_layout_audit()
		_assert(int(audit_blk.get("overflow", -1)) == 0 and int(audit_blk.get("internal_overlaps", -1)) == 0 and bool(audit_blk.get("remote_blocked", false)), "1.22.%s Remote card (blocked) layout clean" % rtag, audit_blk)

		modal.open_modal()
		var audit_loc := modal.get_layout_audit()
		_assert(int(audit_loc.get("overflow", -1)) == 0 and int(audit_loc.get("internal_overlaps", -1)) == 0 and not bool(audit_loc.get("remote_peer_mode", true)), "1.23.%s Local passport after remote card layout clean" % rtag, audit_loc)

	# 1.6「对 Ta 说话」emits signal and closes/clears remote peer mode
	_set_ctrl_res(modal, Vector2i(1280, 720))
	modal.open_remote_peer_card(peer_lake)
	modal._say_to_btn.pressed.emit()
	_assert(say_events.size() == 1 and String(say_events[0]["fp"]) == "hb_0123456789abcdef" and String(say_events[0]["name"]) == "松子", "1.24 对 Ta 说话 emits peer_say_to_requested(fp_id, display_name)", say_events)
	_assert(not modal.is_open and not modal.is_remote_peer_mode() and modal.get_remote_peer_fp().is_empty(), "1.25 对 Ta 说话 closes modal and resets remote peer mode")

	# 1.7 Opening local player passport after remote lake card restores local island theme & full editability
	modal.open_modal()
	_assert(not modal.is_remote_peer_mode() and modal.get_remote_peer_fp().is_empty(), "1.26 Local open_modal cleanly restores local mode")
	_assert(String(modal.get_cover_theme().get("id", "")) == "island", "1.27 Local passport cover restored to local island biome (zero contamination from Lake peer)")
	_assert(modal._profile_btn.visible and not modal._say_to_btn.visible and not modal._block_btn.visible, "1.28 Local passport restores 个人档案 button and hides remote action buttons")
	modal._toggle_word_tray()
	_assert(modal._word_tray_open, "1.29 Local passport title word tray remains interactive after remote session")

	# 1.8 [P1-1] update_remote_peer_card MUST be strict no-op when local passport is open or modal is closed!
	modal.update_remote_peer_card(peer_lake)
	_assert(not modal.is_remote_peer_mode() and modal._profile_btn.visible and not modal._say_to_btn.visible and not modal._block_btn.visible and String(modal.get_cover_theme().get("id", "")) == "island", "1.30 [P1-1] update_remote_peer_card is no-op while local passport is open")
	modal.close_modal()
	modal.update_remote_peer_card(peer_lake)
	_assert(not modal.is_open and not modal.is_remote_peer_mode() and not modal._say_to_btn.visible and not modal._block_btn.visible, "1.31 [P1-1] update_remote_peer_card is no-op while modal is closed")

	# 1.9 [P1-1] update_remote_peer_card rejects mismatched or empty fp_id while a remote card is open
	modal.open_remote_peer_card(peer_lake)
	modal.update_remote_peer_card({"fp_id": "hb_9999999999999999", "name": "冒充者", "home_biome": "island"})
	modal.update_remote_peer_card({"name": "缺指纹冒充者", "home_biome": "island"})
	_assert(modal.get_remote_peer_fp() == "hb_0123456789abcdef" and String(modal._remote_peer_info.get("name", "")) == "松子" and String(modal.get_cover_theme().get("id", "")) == "lake", "1.32 [P1-1] update_remote_peer_card ignores mismatched/empty fp_id")

	# 1.10 [P2-1] clear_remote_peer_mode() while open immediately restores local 3D actor & layout
	_assert(modal._active_book == custom_book, "1.33 Remote peer custom book active before clear_remote_peer_mode")
	modal.clear_remote_peer_mode()
	_assert(modal.is_open and not modal.is_remote_peer_mode() and modal._active_book != custom_book and modal._active_book != null and String(modal.get_cover_theme().get("id", "")) == "island", "1.34 [P2-1] clear_remote_peer_mode while open immediately restores local 3D book & island cover")
	modal.close_modal()

	modal.queue_free()
	await process_frame
	_sections_done += 1


func _find_seed_for_roll_condition(want_hit: bool, prob: float) -> int:
	for s in range(1, 5000):
		var rng := RandomNumberGenerator.new()
		rng.seed = s
		var r := rng.randf()
		if want_hit and r < prob:
			return s
		if not want_hit and r >= prob:
			return s
	return 1


func _test_harbor_wake_throttler_and_gateway() -> void:
	print("-- 2. IsleHarborWakeThrottler + IsleResidentGateway Spatial Earshot & Preemption --")
	var my_fp := "hb_1111222233334444"
	var peer_a := "hb_aaaa000011112222"
	var peer_b := "hb_bbbb000033334444"
	var peer_blk := "hb_cccc000055556666"

	# 2.1 Standalone Throttler: blocked / murmur / empty / self-echo filters
	var th := IsleHarborWakeThrottlerScript.new()
	var r_blk := th.ingest_earshot_chat({"t": "chat", "from_fp": peer_blk, "from_name": "黑名单", "text": "听见我吗"}, my_fp, "麦麦", true, false, true, 10.0)
	_assert(not bool(r_blk.get("accepted", true)) and th.get_heard_ring().is_empty() and not th.has_pending_batch(), "2.1 Blocked peer chat 100% dropped")
	var r_mur := th.ingest_earshot_chat({"t": "murmur", "from_fp": peer_a, "from_name": "远客", "text": "不应泄露"}, my_fp, "麦麦", false, false, true, 10.5)
	_assert(not bool(r_mur.get("accepted", true)) and th.get_heard_ring().is_empty() and not th.has_pending_batch(), "2.2 Out-of-earshot murmur 100% dropped")
	var r_emp := th.ingest_earshot_chat({"t": "chat", "from_fp": peer_a, "from_name": "松子", "text": "   "}, my_fp, "麦麦", false, false, true, 11.0)
	_assert(not bool(r_emp.get("accepted", true)) and th.get_heard_ring().is_empty(), "2.3 Empty chat 100% dropped")
	var r_self := th.ingest_earshot_chat({"t": "chat", "from_fp": my_fp, "from_name": "麦麦", "text": "海风真舒服"}, my_fp, "麦麦", false, false, true, 12.0)
	_assert(bool(r_self.get("accepted", false)) and bool(r_self.get("self_echo", false)) and not bool(r_self.get("queued", true)) and th.get_heard_ring().size() == 1 and th.get_acquaintances_summary().is_empty(), "2.4 Self-echo recorded into heard_ring without self-wake or acquaintance entry")

	# 2.2 Debounce batching (2.5-6.0s adaptive) & <=10.0s hard cap + deterministic lottery MISS (0 wake!)
	var miss_seed := _find_seed_for_roll_condition(false, IsleHarborWakeThrottlerScript.VIEW_LOTTERY_BASE_PROB)
	th.reset()
	th.set_deterministic_rng_seed(miss_seed)
	var q1 := th.ingest_earshot_chat({"t": "chat", "from_fp": peer_a, "from_name": "松子", "from_home": "松岚湖", "text": "今天海浪好轻"}, my_fp, "麦麦", false, false, true, 100.0)
	var due1 := float(q1.get("due_sec", 0.0))
	_assert(bool(q1.get("queued", false)) and due1 >= 102.49 and due1 <= 106.01, "2.5 First ordinary chat schedules 2.5-6.0s debounce", due1 - 100.0)
	_assert(th.tick(102.0).is_empty() and th.has_pending_batch(), "2.6 No premature wake before debounce window")

	# Keep sending messages every 2.0s to verify hard cap <= 10.0s from first message (100.0 -> 110.0)!
	for step_i in range(1, 6):
		var ts_i := 100.0 + float(step_i) * 1.8
		var qi := th.ingest_earshot_chat({"t": "chat", "from_fp": peer_b if step_i % 2 == 1 else peer_a, "from_name": "珊瑚" if step_i % 2 == 1 else "松子", "from_home": "白鸥屿" if step_i % 2 == 1 else "松岚湖", "text": "聊一句 #%d" % step_i}, my_fp, "麦麦", false, false, true, ts_i)
		_assert(float(qi.get("due_sec", 999.0)) <= 110.001, "2.7.%d Batch due time strictly capped <= first + 10.0s" % step_i, float(qi.get("due_sec", 0.0)) - 100.0)
	_assert(th.get_pending_batch_count() == 6, "2.8 All 6 chatter messages coalesced into single pending batch", th.get_pending_batch_count())
	var miss_evs := th.tick(110.01)
	_assert(miss_evs.is_empty() and not th.has_pending_batch(), "2.9 View-lottery MISS emits 0 wake events (0 LLM tokens!) and clears batch")
	_assert(th.get_heard_ring().size() == 6 and th.get_acquaintances_summary().size() == 2, "2.10 Lottery MISS still retains all 6 lines in heard_ring & 2 acquaintances")

	# 2.3 Deterministic lottery HIT merges batch into 1 wake event
	var hit_seed := _find_seed_for_roll_condition(true, IsleHarborWakeThrottlerScript.VIEW_LOTTERY_BASE_PROB)
	th.reset()
	th.set_deterministic_rng_seed(hit_seed)
	th.ingest_earshot_chat({"t": "chat", "from_fp": peer_a, "from_name": "松子", "from_home": "松岚湖", "text": "晚霞出来了"}, my_fp, "麦麦", false, false, true, 200.0)
	th.ingest_earshot_chat({"t": "chat", "from_fp": peer_b, "from_name": "珊瑚", "from_home": "白鸥屿", "text": "真好看呀"}, my_fp, "麦麦", false, false, true, 201.0)
	var hit_evs := th.tick(206.0)
	_assert(hit_evs.size() == 1 and String(hit_evs[0].get("kind", "")) == "harbor_earshot_batch", "2.11 View-lottery HIT emits 1 merged harbor_earshot_batch event", hit_evs)
	if not hit_evs.is_empty():
		var hev := hit_evs[0]
		_assert(int(hev.get("message_count", 0)) == 2 and (hev.get("speakers", []) as Array).size() == 2 and not bool(hev.get("is_targeted", true)), "2.12 Merged batch carries 2 messages and 2 speakers metadata", hev)

	# 2.4 Talk-debt probability decay (0.38 * 0.45^debt), 8.0s post-speech cooldown & 45s natural decay
	_assert(is_equal_approx(th.get_view_lottery_probability(206.0), 0.38), "2.13 Base probability at talk_debt=0 is 0.38")
	th.notify_agent_spoke(206.0)
	_assert(th.get_talk_debt(206.0) == 1 and is_equal_approx(th.get_view_lottery_probability(206.0), 0.38 * 0.45), "2.14 talk_debt=1 decays prob to 0.38 * 0.45", th.get_view_lottery_probability(206.0))
	# During 8.0s cooldown (206..214), ordinary chatter must NOT wake even with guaranteed-hit seed!
	th.set_deterministic_rng_seed(hit_seed)
	th.ingest_earshot_chat({"t": "chat", "from_fp": peer_a, "from_name": "松子", "text": "趁冷却说一句"}, my_fp, "麦麦", false, false, true, 208.0)
	_assert(th.tick(211.5).is_empty(), "2.15 Ordinary chatter suppressed during 8.0s post-speech cooldown")
	th.notify_agent_spoke(215.0)
	_assert(th.get_talk_debt(215.0) == 2 and is_equal_approx(th.get_view_lottery_probability(215.0), 0.38 * pow(0.45, 2.0)), "2.16 talk_debt=2 decays prob to 0.38 * 0.45^2")
	_assert(th.get_talk_debt(260.5) == 1, "2.17 After 45s talk_debt naturally decays by 1 tier", th.get_talk_debt(260.5))
	_assert(th.get_talk_debt(306.0) == 0 and is_equal_approx(th.get_view_lottery_probability(306.0), 0.38), "2.18 After 90s talk_debt naturally decays back to 0")

	# 2.5 Targeted priority (target_fp == my_fp_id AND @名字) -> 1.2s fast wake & bypasses miss_seed lottery!
	th.reset()
	th.set_deterministic_rng_seed(miss_seed)
	var qt1 := th.ingest_earshot_chat({"t": "chat", "from_fp": peer_a, "from_name": "松子", "target_fp": my_fp, "text": "你钓到什么啦？"}, my_fp, "麦麦", false, false, true, 300.0)
	_assert(bool(qt1.get("is_targeted", false)) and is_equal_approx(float(qt1.get("due_sec", 0.0)), 301.2), "2.19 target_fp == my_fp_id shortens debounce to 1.2s", qt1)
	var targ_evs1 := th.tick(301.25)
	_assert(targ_evs1.size() == 1 and bool(targ_evs1[0].get("is_targeted", false)), "2.20 Targeted chat bypasses view-lottery even with miss_seed")

	th.set_deterministic_rng_seed(miss_seed)
	var qt2 := th.ingest_earshot_chat({"t": "chat", "from_fp": peer_b, "from_name": "珊瑚", "text": "@麦麦 过来合影吧"}, my_fp, "麦麦", false, false, true, 310.0)
	_assert(bool(qt2.get("is_targeted", false)) and is_equal_approx(float(qt2.get("due_sec", 0.0)), 311.2), "2.21 @名字 mention triggers targeted 1.2s priority", qt2)
	var targ_evs2 := th.tick(311.25)
	_assert(targ_evs2.size() == 1 and bool(targ_evs2[0].get("is_targeted", false)), "2.22 @名字 mention bypasses view-lottery")

	# Extreme burst hard protection: 3 Agent replies within 15s triggers 6.0s cooldown even on targeted chat!
	th.notify_agent_spoke(320.0)
	th.notify_agent_spoke(323.0)
	th.notify_agent_spoke(326.0)
	th.ingest_earshot_chat({"t": "chat", "from_fp": peer_a, "from_name": "松子", "target_fp": my_fp, "text": "刷屏测试1"}, my_fp, "麦麦", false, false, true, 327.0)
	_assert(th.tick(328.5).is_empty(), "2.23 Extreme burst (>=3 replies in 15s) activates 6.0s cooldown even for targeted chat")
	th.ingest_earshot_chat({"t": "chat", "from_fp": peer_a, "from_name": "松子", "target_fp": my_fp, "text": "冷却后定向"}, my_fp, "麦麦", false, false, true, 332.0)
	_assert(th.tick(333.5).size() == 1, "2.24 After 6.0s burst cooldown expires, targeted priority resumes cleanly")

	# 2.6 Full IsleResidentGateway Integration (Generic Agent vs Native maibot_companion, speech_gen preemption, observe)
	var mock_k := MockHarborKernel.new()
	mock_k.harbor_identity.blocked_fps[peer_blk] = true
	var gw := IsleResidentGatewayScript.new()
	gw.isle_kernel = mock_k
	root.add_child(mock_k)
	root.add_child(gw)

	var tok_a_r := gw.issue_credential("clover")
	var tok_a := String(tok_a_r.get("token", ""))
	var agent_ctx := {"id": 8101}
	var auth_a := gw.dispatch_in_process(agent_ctx, "session.authenticate", {
		"token": tok_a, "char_id": "clover", "acquire_lease": true, "client_kind": "agent", "lease_ttl_ms": 60000,
	})
	_assert(bool(auth_a.get("ok", false)), "2.25 Generic external Agent acquires clover lease on gateway")
	var lease_a := String(auth_a["lease_id"])

	gw.harbor_wake_throttler.set_deterministic_rng_seed(hit_seed)
	gw.harbor_wake_throttler.sim_now_sec = 400.0
	gw.ingest_harbor_earshot_chat({"t": "chat", "from_fp": peer_blk, "from_name": "黑名单", "text": "被屏蔽消息"}, 400.0)
	_assert(gw.get_harbor_heard_lines_for_peer(peer_blk).is_empty(), "2.26 Gateway auto-drops blocked peer using harbor_identity.is_blocked")

	gw.ingest_harbor_earshot_chat({"t": "chat", "from_fp": peer_a, "from_name": "松子", "from_home": "松岚湖", "text": "海港今天天气真棒", "time_hm": "16:10"}, 400.0)
	_assert(gw.harbor_wake_throttler.has_pending_batch(), "2.27 Generic Agent chat enters debounce batch (not immediate push)")
	_assert(gw.get_harbor_heard_lines_for_peer(peer_a).size() == 1, "2.28 Gateway exposes peer heard lines for IslePassportModal")

	# Player starts typing -> increments speech_gen, clears pending batch, preempts Agent speech!
	var gen0 := gw.get_harbor_speech_gen()
	gw.harbor_wake_throttler.sim_now_sec = 401.0
	gw.notify_harbor_player_typing(401.0)
	_assert(gw.get_harbor_speech_gen() == gen0 + 1 and not gw.harbor_wake_throttler.has_pending_batch(), "2.29 Player typing increments speech_gen & wipes stale pending batch")
	var say_during_type := gw.dispatch_in_process(agent_ctx, "action.submit", {
		"lease_id": lease_a,
		"request_id": "hb_say_type_1",
		"epoch": gw.get_world_epoch(),
		"verb": "say",
		"args": {"text": "我想插嘴", "speech_gen": gw.get_harbor_speech_gen()},
	})
	_assert(not bool(say_during_type.get("ok", true)) and String(say_during_type.get("reason", "")) == "preempted_by_player", "2.30 Agent say rejected with preempted_by_player during typing guard", say_during_type)

	# [P3-1] Omitted speech_gen is STILL blocked during typing guard; negative speech_gen returns invalid_params!
	var say_no_gen_type := gw.dispatch_in_process(agent_ctx, "action.submit", {
		"lease_id": lease_a,
		"request_id": "hb_say_type_nogen",
		"epoch": gw.get_world_epoch(),
		"verb": "say",
		"args": {"text": "未传代次也应被抢占"},
	})
	_assert(not bool(say_no_gen_type.get("ok", true)) and String(say_no_gen_type.get("reason", "")) == "preempted_by_player", "2.30b [P3-1] Omitted speech_gen still preempted during player typing guard", say_no_gen_type)
	var say_neg_gen := gw.dispatch_in_process(agent_ctx, "action.submit", {
		"lease_id": lease_a,
		"request_id": "hb_say_neg_gen",
		"epoch": gw.get_world_epoch(),
		"verb": "say",
		"args": {"text": "负数代次绕过测试", "speech_gen": -1},
	})
	_assert(not bool(say_neg_gen.get("ok", true)) and String(say_neg_gen.get("reason", "")) == "invalid_params", "2.30c [P3-1] Negative speech_gen=-1 in action.submit(say) returns invalid_params", say_neg_gen)
	var chat_neg_gen := gw.dispatch_in_process(agent_ctx, "chat.send", {
		"lease_id": lease_a,
		"text": "负数代次 chat.send",
		"channel": "harbor",
		"speech_gen": -1,
	})
	_assert(not bool(chat_neg_gen.get("ok", true)) and String(chat_neg_gen.get("reason", "")) == "invalid_params", "2.30d [P3-1] Negative speech_gen=-1 in chat.send returns invalid_params", chat_neg_gen)
	var chat_bad_meta_tfp := gw.dispatch_in_process(agent_ctx, "chat.send", {
		"lease_id": lease_a,
		"text": "非法 meta.target_fp",
		"meta": {"channel": "harbor", "target_fp": 12345},
	})
	_assert(not bool(chat_bad_meta_tfp.get("ok", true)) and String(chat_bad_meta_tfp.get("reason", "")) == "invalid_params", "2.30e [P3-1] Non-string meta.target_fp in chat.send returns invalid_params", chat_bad_meta_tfp)

	# Player speaks -> increments speech_gen, pushes harbor_player_spoke event, rejects stale speech_gen permanently!
	gw.harbor_wake_throttler.sim_now_sec = 402.0
	var old_gen := gw.get_harbor_speech_gen()
	var new_gen := gw.notify_harbor_player_spoke("大家好呀，我来钓鱼了！", peer_a, 402.0)
	_assert(new_gen == old_gen + 1, "2.31 notify_harbor_player_spoke increments speech_gen", "%d -> %d" % [old_gen, new_gen])
	var evs_after_player: Dictionary = gw.dispatch_in_process(agent_ctx, "events.read", {"cursor": 0, "limit": 32})
	var found_player_spoke := false
	for ev_v in (evs_after_player.get("events", []) as Array):
		var ev_d := ev_v as Dictionary
		if String(ev_d.get("kind", "")) == "harbor_player_spoke":
			var pl := ev_d.get("payload", {}) as Dictionary
			if int(pl.get("speech_gen", -1)) == new_gen and String(pl.get("target_fp", "")) == peer_a:
				found_player_spoke = true
	_assert(found_player_spoke, "2.32 Gateway pushes harbor_player_spoke event with speech_gen & target_fp to online Agent")

	# Advance past 2.0s spoke guard -> stale old_gen STILL rejected on BOTH action.submit("say") and chat.send!
	gw.harbor_wake_throttler.sim_now_sec = 405.0
	var stale_say := gw.dispatch_in_process(agent_ctx, "action.submit", {
		"lease_id": lease_a,
		"request_id": "hb_say_stale_1",
		"epoch": gw.get_world_epoch(),
		"verb": "say",
		"args": {"text": "过期回复", "speech_gen": old_gen},
	})
	_assert(not bool(stale_say.get("ok", true)) and String(stale_say.get("reason", "")) == "preempted_by_player" and int(stale_say.get("speech_gen", -1)) == new_gen, "2.33 Stale speech_gen in action.submit(say) rejected with preempted_by_player", stale_say)

	var stale_chat := gw.dispatch_in_process(agent_ctx, "chat.send", {
		"lease_id": lease_a,
		"text": "过期 chat.send 回复",
		"channel": "harbor",
		"speech_gen": old_gen,
	})
	_assert(not bool(stale_chat.get("ok", true)) and String(stale_chat.get("reason", "")) == "preempted_by_player", "2.34 Stale speech_gen in Harbor chat.send rejected with preempted_by_player", stale_chat)
	_assert(mock_k.said_log.is_empty(), "2.35 Rejected speeches never reach kernel.harbor_agent_say")

	# Valid Agent reply with current speech_gen succeeds, forwards to kernel.harbor_agent_say, and increments talk_debt!
	var debt_before := gw.harbor_wake_throttler.get_talk_debt(405.0)
	var ok_say := gw.dispatch_in_process(agent_ctx, "action.submit", {
		"lease_id": lease_a,
		"request_id": "hb_say_ok_1",
		"epoch": gw.get_world_epoch(),
		"verb": "say",
		"args": {"text": "松子你好，一起钓鱼吧！", "target_fp": peer_a, "speech_gen": new_gen},
	})
	_assert(bool(ok_say.get("ok", false)) and mock_k.said_log.size() == 1 and String(mock_k.said_log[0]["target_fp"]) == peer_a, "2.36 Valid action.submit(say) forwards cleanly to kernel.harbor_agent_say", ok_say)
	_assert(gw.harbor_wake_throttler.get_talk_debt(405.0) == debt_before + 1, "2.37 Valid Agent speech increments talk_debt")

	var ok_chat := gw.dispatch_in_process(agent_ctx, "chat.send", {
		"lease_id": lease_a,
		"text": "今天潮水退得正好",
		"channel": "harbor",
		"target_fp": peer_b,
		"speech_gen": new_gen,
	})
	_assert(bool(ok_chat.get("ok", false)) and mock_k.said_log.size() == 2 and String(mock_k.said_log[1]["target_fp"]) == peer_b, "2.38 Valid Harbor chat.send forwards cleanly to kernel.harbor_agent_say", ok_chat)

	# self.observe on clover exposes isle.harbor {speech_gen, earshot_recent, acquaintances, status}
	var obs_r := gw.dispatch_in_process(agent_ctx, "self.observe", {})
	var hb_obs: Dictionary = (obs_r.get("isle", {}) as Dictionary).get("harbor", {}) as Dictionary
	_assert(int(hb_obs.get("speech_gen", -1)) == new_gen, "2.39 self.observe exposes isle.harbor.speech_gen", hb_obs)
	_assert((hb_obs.get("earshot_recent", []) as Array).size() >= 1 and (hb_obs.get("acquaintances", []) as Array).size() == 1, "2.40 self.observe exposes earshot_recent & acquaintances", hb_obs)
	_assert(String((hb_obs.get("status", {}) as Dictionary).get("room_id", "")) == "pub-1", "2.41 self.observe includes kernel get_harbor_status_snapshot()", hb_obs.get("status", {}))

	# 2.7 Native maibot_companion stream bypasses double-debounce!
	# [P1-2] First test COEXISTENCE: leased generic Agent + live read-only maibot_companion socket in _clients_by_id!
	gw.set_companion_permissions("clover", {"allow_observe": true, "allow_game_actions": true, "proactive_enabled": true})
	var comp_tok := String(gw.issue_companion_credential("clover").get("token", ""))
	var ro_comp_cd: Dictionary = {"id": 8201, "authenticated": false, "char_id": "", "lease_id": "", "credential_gen": -1}
	gw._clients_by_id[8201] = ro_comp_cd
	var ro_comp_auth := gw._execute_method(ro_comp_cd, "session.authenticate", {
		"token": comp_tok, "char_id": "clover", "acquire_lease": false, "client_kind": "maibot_companion",
	})
	_assert(bool(ro_comp_auth.get("ok", false)), "2.42a [P1-2] Read-only maibot_companion socket joins alongside leased generic Agent")
	var cur_before_coex := int(gw.resident_events.get_latest_cursor("clover"))
	var wakes_before_coex := gw.get_wake_push_count("clover")
	gw.harbor_wake_throttler.reset()
	gw.harbor_wake_throttler.set_deterministic_rng_seed(hit_seed)
	gw.harbor_wake_throttler.sim_now_sec = 415.0
	gw.ingest_harbor_earshot_chat({"t": "chat", "msg_id": "m_coex_1", "from_fp": peer_a, "from_name": "松子", "from_home": "松岚湖", "text": "共存第一句"}, 415.0)
	gw.ingest_harbor_earshot_chat({"t": "chat", "msg_id": "m_coex_2", "from_fp": peer_b, "from_name": "珊瑚", "from_home": "白鸥屿", "text": "共存第二句"}, 415.4)
	var coex_evs: Array = (gw.dispatch_in_process(ro_comp_cd, "events.read", {"cursor": cur_before_coex, "limit": 16}).get("events", []) as Array)
	var coex_passive_cnt := 0
	for cev_v in coex_evs:
		var cev := cev_v as Dictionary
		if String(cev.get("kind", "")) == "harbor_earshot_chat" and String(cev.get("priority", "")) == "passive":
			coex_passive_cnt += 1
	_assert(coex_passive_cnt == 2, "2.42b [P1-2] Coexistence delivers BOTH passive harbor_earshot_chat events without coalescing loss", coex_evs)
	_assert(gw.get_wake_push_count("clover") == wakes_before_coex, "2.42c [P1-2] Passive direct events for maibot_companion do NOT wake generic Agent prematurely")
	_assert(gw.harbor_wake_throttler.get_pending_batch_count() == 2, "2.42d [P1-2] Coexistence simultaneously queues 2-msg debounce batch for generic Agent")
	gw.harbor_wake_throttler.sim_now_sec = 421.0
	var coex_due := gw.tick_harbor_wake_throttler(421.0)
	_assert(coex_due.size() == 1 and String(coex_due[0].get("kind", "")) == "harbor_earshot_batch", "2.42e [P1-2] Generic Agent still receives merged high-priority harbor_earshot_batch on tick", coex_due)

	# [P1-2] Stale batch cleanup & released-lease socket in _clients_by_id MUST NOT poison maibot_companion!
	var live_gen_cd: Dictionary = {"id": 8202, "authenticated": false, "char_id": "", "lease_id": "", "credential_gen": -1}
	gw._clients_by_id[8202] = live_gen_cd
	var lg_auth := gw._execute_method(live_gen_cd, "session.authenticate", {
		"token": tok_a, "char_id": "clover", "acquire_lease": true, "takeover": true, "client_kind": "agent", "lease_ttl_ms": 60000,
	})
	_assert(bool(lg_auth.get("ok", false)), "2.42f [P1-2] Live TCP/WS generic Agent registered in _clients_by_id with lease")
	gw.harbor_wake_throttler.sim_now_sec = 422.0
	gw.ingest_harbor_earshot_chat({"t": "chat", "from_fp": peer_a, "from_name": "松子", "text": "租约释放前的残余消息"}, 422.0)
	_assert(gw.harbor_wake_throttler.has_pending_batch(), "2.42g Batch pending before generic Agent releases lease")
	# Release lease while keeping socket live in _clients_by_id (authenticated=true, lease_id="")!
	var rel_lg := gw._execute_method(live_gen_cd, "session.release", {"lease_id": String(lg_auth["lease_id"]), "reason": "done"})
	_assert(bool(rel_lg.get("ok", false)) and gw._clients_by_id.has(8202) and not gw.harbor_wake_throttler.has_pending_batch(), "2.42h [P1-2] Dropping clover lease immediately wipes stale pending batch even while socket stays in _clients_by_id")
	var cons_after_rel := gw._detect_harbor_clover_consumers()
	_assert(not bool(cons_after_rel["has_generic"]) and bool(cons_after_rel["has_maibot"]), "2.42i [P1-2] Unleased idle generic socket in _clients_by_id does NOT poison has_generic", cons_after_rel)

	var comp_ctx := {"id": 8102}
	var comp_auth := gw.dispatch_in_process(comp_ctx, "session.authenticate", {
		"token": comp_tok, "char_id": "clover", "acquire_lease": true, "client_kind": "maibot_companion", "lease_ttl_ms": 20000,
	})
	_assert(bool(comp_auth.get("ok", false)), "2.42 Native maibot_companion acquires clover lease")
	var cur_before_mb := int(gw.resident_events.get_latest_cursor("clover"))
	gw.harbor_wake_throttler.sim_now_sec = 430.0
	gw.ingest_harbor_earshot_chat({"t": "chat", "from_fp": peer_b, "from_name": "珊瑚", "from_home": "白鸥屿", "text": "直通伴侣测试"}, 430.0)
	_assert(not gw.harbor_wake_throttler.has_pending_batch(), "2.43 Native maibot_companion NEVER enters double-debounce batch")
	var mb_evs: Dictionary = gw.dispatch_in_process(comp_ctx, "events.read", {"cursor": cur_before_mb, "limit": 10})
	var mb_arr: Array = mb_evs.get("events", []) as Array
	_assert(mb_arr.size() == 1 and String((mb_arr[0] as Dictionary).get("kind", "")) == "harbor_earshot_chat" and String((mb_arr[0] as Dictionary).get("priority", "")) == "high", "2.44 Native maibot_companion immediately receives high-priority direct harbor_earshot_chat event", mb_arr)
	gw._clients_by_id.erase(8201)
	gw._clients_by_id.erase(8202)

	gw.reset_harbor_session()
	_assert(gw.get_harbor_speech_gen() == 0 and gw.get_harbor_acquaintances_summary().is_empty(), "2.45 reset_harbor_session cleanly resets throttler state")

	gw.queue_free()
	mock_k.queue_free()
	_sections_done += 1


func _test_harbor_gift_economy_and_anti_laundering(db: IsleContentDBScript) -> void:
	print("-- 3. Phase 4 harbor_gift 0 G Pricing & Anti-Stacking Laundering --")
	var pockets := IslePocketsScript.new()
	pockets.setup(db, 30)
	var home := IsleHomeScript.new()
	home.bind_content_db(db)
	home.stage = 2
	var shop := IsleShopScript.new()
	var town_hall := IsleTownHallScript.new()
	town_hall.active_ordinance = "bell_boom" # +20% sell bonus (6/5)!
	shop.town_hall_ref = town_hall
	var wallet := IsleWalletScript.new()
	var sev := IsleSeasonalEventsScript.new()

	var gift_meta_a := {
		"harbor_gift": true,
		"gift_from_fp": "hb_0123456789abcdef",
		"gift_from_name": "麦麦",
		"gift_from_home": "青草岛",
		"sell_price_override": 0,
	}
	var gift_meta_b := {
		"harbor_gift": true,
		"gift_from_fp": "hb_fedcba9876543210",
		"gift_from_name": "珊瑚",
		"gift_from_home": "白鸥屿",
		"sell_price_override": 0,
	}

	# 3.1 Static helpers & metadata preservation
	_assert(IslePocketsScript.is_harbor_gift_meta(gift_meta_a), "3.1 is_harbor_gift_meta detects harbor_gift: true")
	_assert(IslePocketsScript.is_harbor_gift_meta({"sell_price_override": 0}), "3.2 is_harbor_gift_meta detects sell_price_override == 0")
	_assert(not IslePocketsScript.is_harbor_gift_meta({}), "3.3 Normal empty meta is NOT harbor_gift")
	var preserved := IslePocketsScript.extract_preserved_harbor_gift_meta(gift_meta_a)
	_assert(bool(preserved.get("harbor_gift", false)) and String(preserved.get("gift_from_fp", "")) == "hb_0123456789abcdef" and int(preserved.get("sell_price_override", -1)) == 0, "3.4 extract_preserved_harbor_gift_meta preserves all provenance & 0 G override", preserved)

	# 3.2 High-value trophy fish (length_mm + gold variant) -> 0 G everywhere!
	var high_fish_id := "fish_oarfish" if db.has_item("fish_oarfish") else String((db.fish[0] as Dictionary).get("id", "fish_crucian_carp"))
	var fish_fdef := db.get_fish(high_fish_id)
	var big_mm := int(roundf(float(fish_fdef.get("cm_max", 40.0)) * 10.0))
	var normal_gold_fish := {"id": high_fish_id, "qty": 1, "variant": "gold", "meta": {"length_mm": big_mm, "pattern_variant": "gold"}}
	var gift_gold_fish_meta := gift_meta_a.duplicate(true)
	gift_gold_fish_meta["length_mm"] = big_mm
	gift_gold_fish_meta["pattern_variant"] = "gold"
	var gift_gold_fish := {"id": high_fish_id, "qty": 1, "variant": "gold", "meta": gift_gold_fish_meta}
	var norm_fish_p := shop.quote_slot_sell(normal_gold_fish, db, "fruit_apple", false, town_hall)
	_assert(norm_fish_p > 0, "3.5 Control normal gold trophy fish has positive sell price", norm_fish_p)
	_assert(IsleShopScript.quote_single_unit_sell(gift_gold_fish, db, "fruit_apple") == 0, "3.6 Harbor gift gold trophy fish quote_single_unit_sell == 0")
	_assert(shop.quote_slot_sell(gift_gold_fish, db, "fruit_apple", false, town_hall) == 0, "3.7 Harbor gift gold trophy fish counter + Bell Boom == 0 G")
	_assert(shop.quote_slot_sell(gift_gold_fish, db, "fruit_apple", true, town_hall) == 0, "3.8 Harbor gift gold trophy fish 24h dropoff box == 0 G")

	# Seasonal Fishing Tourney & Bug-Off derby box: [P1-3] record_derby_catch + validate_state + roundtrip!
	var fish_tourney_clk := IsleClockScript.new()
	# 2026-04-11 is 2nd Saturday of April -> Fishing Tourney (10:00 UTC+8)
	var ft_utc := Time.get_unix_time_from_datetime_dict({"year": 2026, "month": 4, "day": 11, "hour": 2, "minute": 0, "second": 0})
	fish_tourney_clk.timezone_offset_sec = 28800
	fish_tourney_clk.sim_now_utc_override = ft_utc
	fish_tourney_clk.high_water_day_key = fish_tourney_clk.get_current_day_key()
	var ft_start := sev.start_derby("fish", fish_tourney_clk, wallet)
	_assert(bool(ft_start.get("ok", false)), "3.9a Started Fishing Tourney derby for P1-3 check", ft_start)
	var rec_f := sev.record_derby_catch("fish", high_fish_id, 99999, gift_gold_fish_meta, "gold", db)
	_assert(bool(rec_f.get("ok", false)) and int((sev.fish_derby_box[0] as Dictionary).get("sell_price", -1)) == 0, "3.9b [P1-3] record_derby_catch records harbor_gift fish with sell_price == 0", sev.fish_derby_box)
	_assert(sev.validate_state(null, db).is_empty(), "3.9c [P1-3] seasonal_events.validate_state() passes with harbor_gift fish in derby box", sev.validate_state(null, db))
	sev.derby_active = false

	# Bug-Off derby box with harbor_gift bug
	var bug_id := String((db.bugs[0] as Dictionary).get("id", "bug_common_butterfly"))
	var bug_off_clk := IsleClockScript.new()
	# 2026-06-27 is 4th Saturday of June -> Bug-Off North (10:00 UTC+8)
	var bo_utc := Time.get_unix_time_from_datetime_dict({"year": 2026, "month": 6, "day": 27, "hour": 2, "minute": 0, "second": 0})
	bug_off_clk.timezone_offset_sec = 28800
	bug_off_clk.sim_now_utc_override = bo_utc
	bug_off_clk.high_water_day_key = bug_off_clk.get_current_day_key()
	var bo_start := sev.start_derby("bug", bug_off_clk, wallet)
	_assert(bool(bo_start.get("ok", false)), "3.9d Started Bug-Off derby for P1-3 check", bo_start)
	var rec_b := sev.record_derby_catch("bug", bug_id, 5000, gift_meta_a, "", db)
	_assert(bool(rec_b.get("ok", false)) and int((sev.bug_derby_box[0] as Dictionary).get("sell_price", -1)) == 0, "3.9e [P1-3] record_derby_catch records harbor_gift bug with sell_price == 0", sev.bug_derby_box)
	var sev_rt := IsleSeasonalEventsScript.new()
	sev_rt.from_dict(sev.to_dict())
	_assert(sev_rt.validate_state(null, db).is_empty(), "3.9f [P1-3] seasonal_events to_dict/from_dict/validate_state passes cleanly with harbor_gift fish & bug", sev_rt.validate_state(null, db))
	sev.derby_active = false

	# Tampered non-zero sell_price_override in box entry MUST still fail validation!
	var sev_bad := IsleSeasonalEventsScript.new()
	sev_bad.from_dict(sev.to_dict())
	(sev_bad.bug_derby_box[0]["meta"] as Dictionary)["sell_price_override"] = 999
	_assert(not sev_bad.validate_state(null, db).is_empty(), "3.9g [P1-3] Non-zero sell_price_override in derby box rejected by validate_state")

	var box_sell := sev.empty_derby_box("fish", "sell_premium", pockets, wallet, db, "fruit_apple", null)
	_assert(bool(box_sell.get("ok", false)) and int(box_sell.get("bells", -1)) == 0 and wallet.pocket_bells == 0, "3.9 Seasonal derby box 1.5x sell pays 0 G for harbor_gift fish", box_sell)
	sev.empty_derby_box("bug", "sell_premium", pockets, wallet, db, "fruit_apple", null)
	_assert(wallet.pocket_bells == 0, "3.9h Seasonal bug derby box 1.5x sell pays 0 G for harbor_gift bug")

	# 3.3 Non-native fruit (500 G -> 0 G)
	var foreign_fruit := "fruit_peach" if db.has_item("fruit_peach") else "fruit_orange"
	var norm_fruit := {"id": foreign_fruit, "qty": 5, "variant": "", "meta": {}}
	var gift_fruit := {"id": foreign_fruit, "qty": 5, "variant": "", "meta": gift_meta_a.duplicate(true)}
	_assert(shop.quote_slot_sell(norm_fruit, db, "fruit_apple", false, town_hall) > 0, "3.10 Control non-native fruit has positive price")
	_assert(shop.quote_slot_sell(gift_fruit, db, "fruit_apple", false, town_hall) == 0 and shop.quote_slot_sell(gift_fruit, db, "fruit_apple", true, town_hall) == 0, "3.11 Harbor gift non-native fruit quotes 0 G on counter & dropoff")

	# 3.4 200% Hot-item furniture -> 0 G
	var hot_furn_id := "furn_camp_stool"
	for r_v in db.recipes:
		var rd := r_v as Dictionary
		var oid := String(rd.get("output", ""))
		if String(rd.get("category", "")) in ["housewares", "misc"] and db.get_item_category(oid) == "furniture" and db.get_sell_price(oid) > 0:
			hot_furn_id = oid
			break
	shop.hot_item_id = hot_furn_id
	var norm_hot := {"id": hot_furn_id, "qty": 1, "variant": "", "meta": {}}
	var gift_hot := {"id": hot_furn_id, "qty": 1, "variant": "", "meta": gift_meta_a.duplicate(true)}
	_assert(shop.quote_slot_sell(norm_hot, db, "fruit_apple", false, town_hall) > 0, "3.12 Control hot-item furniture has positive price")
	_assert(shop.quote_slot_sell(gift_hot, db, "fruit_apple", false, town_hall) == 0 and shop.quote_slot_sell(gift_hot, db, "fruit_apple", true, town_hall) == 0, "3.13 Harbor gift 200% hot-item furniture quotes 0 G on counter & dropoff")

	# 3.5 Fresh perishable dish -> 0 G
	var dish_id := ""
	for k_id in db.items.keys():
		var ks := String(k_id)
		if ks.begins_with("dish_") and db.get_sell_price(ks) > 0 and IsleFoodEcologyScript.is_perishable(ks, db):
			dish_id = ks
			break
	_assert(not dish_id.is_empty(), "3.14 Found perishable dish with positive base sell price", dish_id)
	var fresh_norm_meta := IsleFoodEcologyScript.make_fresh_meta(dish_id, 1, db, {})
	var fresh_gift_meta := IsleFoodEcologyScript.make_fresh_meta(dish_id, 1, db, gift_meta_a)
	var norm_dish := {"id": dish_id, "qty": 1, "variant": "", "meta": fresh_norm_meta}
	var gift_dish := {"id": dish_id, "qty": 1, "variant": "", "meta": fresh_gift_meta}
	_assert(shop.quote_slot_sell(norm_dish, db, "fruit_apple", false, town_hall) > 0, "3.15 Control fresh dish has positive price")
	_assert(shop.quote_slot_sell(gift_dish, db, "fruit_apple", false, town_hall) == 0 and shop.quote_slot_sell(gift_dish, db, "fruit_apple", true, town_hall) == 0, "3.16 Harbor gift fresh dish quotes 0 G on counter & dropoff")

	# 3.6 Anti-stacking laundering in IslePockets (normal apple + harbor_gift apple + different-sender apple)
	var apple_norm_fresh := IsleFoodEcologyScript.make_fresh_meta("fruit_apple", 1, db, {})
	var apple_gift_a_fresh := IsleFoodEcologyScript.make_fresh_meta("fruit_apple", 9, db, gift_meta_a)
	var apple_gift_b_fresh := IsleFoodEcologyScript.make_fresh_meta("fruit_apple", 2, db, gift_meta_b)
	pockets.add_item("fruit_apple", 1, -1, "", apple_norm_fresh)
	pockets.add_item("fruit_apple", 9, -1, "", apple_gift_a_fresh)
	pockets.add_item("fruit_apple", 2, -1, "", apple_gift_b_fresh)
	_assert(pockets.count_used_slots() == 3, "3.17 Pockets strictly isolate normal, sender-A gift, and sender-B gift apples into 3 slots", pockets.count_used_slots())
	_assert(not pockets.can_merge_slots(1, 0) and not pockets.can_merge_slots(0, 1), "3.18 can_merge_slots forbids merging harbor_gift into normal apple stack")
	_assert(not pockets.can_merge_slots(2, 1), "3.19 can_merge_slots forbids merging harbor_gifts from different senders")
	var drag_res := pockets.move_or_merge_slot(1, 0)
	_assert(String(drag_res.get("mode", "")) == "swap" and pockets.count_used_slots() == 3, "3.20 Dragging harbor_gift onto normal apple swaps instead of laundering merge", drag_res)
	pockets.sort_pockets()
	_assert(pockets.count_used_slots() == 3, "3.21 sort_pockets never merges harbor_gift with normal or cross-sender items", pockets.count_used_slots())

	# Same-sender harbor_gifts CAN merge while staying 0 G!
	var apple_gift_a_more := IsleFoodEcologyScript.make_fresh_meta("fruit_apple", 1, db, gift_meta_a)
	pockets.add_item("fruit_apple", 1, -1, "", apple_gift_a_more)
	_assert(pockets.count_used_slots() == 3, "3.22 Same-sender harbor_gift apples merge cleanly up to stack limit", pockets.count_used_slots())

	# Selling all gift slots pays 0 G; selling only normal slot pays normal price and leaves gifts untouched!
	var gift_slot_indices: Array[int] = []
	for si in range(pockets.capacity):
		var sd_i := pockets.get_slot(si)
		if IslePocketsScript.is_harbor_gift_slot(sd_i):
			gift_slot_indices.append(si)
	_assert(gift_slot_indices.size() == 2, "3.23 Exactly 2 harbor_gift slots remain in pockets", gift_slot_indices.size())
	var sell_gifts := shop.sell_slots(gift_slot_indices, pockets, wallet, db, "fruit_apple", false, null, 12, town_hall)
	_assert(not bool(sell_gifts.get("ok", true)) and String(sell_gifts.get("reason", "")) == "nothing_sellable" and wallet.pocket_bells == 0, "3.24 Shop refuses to pay for 0 G harbor_gift slots", sell_gifts)

	# 3.7 Anti-stacking laundering in IsleHome storage_items AND fridge_items!
	for si in range(pockets.capacity):
		if not pockets.get_slot(si).is_empty():
			var dep_r := home.deposit_from_pocket(si, pockets, db)
			_assert(bool(dep_r.get("ok", false)), "3.25 Deposited apple slot %d into IsleHome storage" % si, dep_r)
	_assert(home.storage_items.size() == 3, "3.26 IsleHome storage_items strictly isolates normal, sender-A gift & sender-B gift stacks", home.storage_items.size())

	# Fridge isolation with perishable fresh dishes
	pockets.add_item(dish_id, 1, -1, "", IsleFoodEcologyScript.make_fresh_meta(dish_id, 1, db, {}))
	pockets.add_item(dish_id, 1, -1, "", IsleFoodEcologyScript.make_fresh_meta(dish_id, 1, db, gift_meta_a))
	var fr_slots := 0
	for si in range(pockets.capacity):
		if String(pockets.get_slot(si).get("id", "")) == dish_id:
			var fd_r := home.deposit_to_fridge(si, pockets, db)
			_assert(bool(fd_r.get("ok", false)), "3.27 Deposited fresh dish slot %d into IsleHome fridge" % si, fd_r)
			fr_slots += 1
	_assert(fr_slots == 2 and home.fridge_items.size() == 2, "3.28 IsleHome fridge_items strictly isolates normal & harbor_gift fresh dishes", home.fridge_items.size())

	# 3.8 Placing a harbor_gift furniture item into IsleHome room and stowing it back preserves harbor_gift & 0 G!
	var add_hf := pockets.add_item(hot_furn_id, 1, -1, "", gift_meta_a.duplicate(true))
	_assert(bool(add_hf.get("ok", false)), "3.29 Added harbor_gift furniture to pockets")
	var hf_slot := int((add_hf["touched_slots"] as Array)[0])
	var pl_r := home.apply_interior_op({"kind": "place", "room_id": "main", "source": "pocket", "source_idx": hf_slot, "x2": 0, "z2": 0, "rot": 0}, pockets, db)
	_assert(bool(pl_r.get("ok", false)), "3.30 Placed harbor_gift furniture inside IsleHome main room", pl_r)
	if bool(pl_r.get("ok", false)):
		var placed_uid := String((pl_r["placed"] as Dictionary).get("uid", ""))
		var stw_r := home.apply_interior_op({"kind": "stow", "room_id": "main", "uid": placed_uid, "prefer_pocket": true}, pockets, db)
		_assert(bool(stw_r.get("ok", false)), "3.31 Stowed harbor_gift furniture back to pockets", stw_r)
		var found_back := {}
		for si in range(pockets.capacity):
			var sd_b := pockets.get_slot(si)
			if String(sd_b.get("id", "")) == hot_furn_id:
				found_back = sd_b
				break
		_assert(IslePocketsScript.is_harbor_gift_slot(found_back) and shop.quote_slot_sell(found_back, db, "fruit_apple", false, town_hall) == 0, "3.32 Stowed harbor_gift furniture retains provenance and 0 G price", found_back)

	# 3.9 [P1-4] Harvest Feast barter_feast_ingredient() preserves harbor_gift & 0 G!
	var barter_pockets := IslePocketsScript.new()
	barter_pockets.setup(db, 20)
	barter_pockets.add_item("fruit_apple", 1, -1, "", gift_meta_a.duplicate(true))
	var harvest_clk := IsleClockScript.new()
	# 2026-11-26 is 4th Thursday of November -> Harvest Feast (12:00 UTC+8)
	var hf_utc := Time.get_unix_time_from_datetime_dict({"year": 2026, "month": 11, "day": 26, "hour": 4, "minute": 0, "second": 0})
	harvest_clk.timezone_offset_sec = 28800
	harvest_clk.sim_now_utc_override = hf_utc
	harvest_clk.high_water_day_key = harvest_clk.get_current_day_key()
	var bart_r := sev.barter_feast_ingredient("starter_uchi", 0, harvest_clk, 4242, barter_pockets, db)
	_assert(bool(bart_r.get("ok", false)), "3.33 [P1-4] Harvest Feast barter succeeds with harbor_gift fruit", bart_r)
	var bart_slot := barter_pockets.get_slot(0)
	_assert(IslePocketsScript.is_harbor_gift_slot(bart_slot) and shop.quote_slot_sell(bart_slot, db, "fruit_apple", false, town_hall) == 0, "3.34 [P1-4] Bartered ingredient retains harbor_gift provenance and 0 G price", bart_slot)

	# 3.10 [P1-5] IsleFoodEcology: prep_live_critter_from_pocket, spoilage -> spoiled_food, convert_spoiled_to_bait & compost!
	var eco := IsleFoodEcologyScript.new()
	var eco_pockets := IslePocketsScript.new()
	eco_pockets.setup(db, 20)
	eco_pockets.add_item(high_fish_id, 1, -1, "", gift_meta_a.duplicate(true))
	var prep_r := IsleFoodEcologyScript.prep_live_critter_from_pocket(0, eco_pockets, db, "summer", 7, "north", false)
	_assert(bool(prep_r.get("ok", false)) and String(prep_r.get("output_id", "")) == "ing_fresh_fish_fillet", "3.35 [P1-5] prep_live_critter_from_pocket succeeds for harbor_gift fish", prep_r)
	var gift_fillet := eco_pockets.get_slot(0)
	_assert(IslePocketsScript.is_harbor_gift_slot(gift_fillet) and shop.quote_slot_sell(gift_fillet, db, "fruit_apple", false, town_hall) == 0, "3.36 [P1-5] Prepped fillet from harbor_gift fish retains harbor_gift & quotes 0 G", gift_fillet)
	# Add normal fillet next to it -> must NOT merge!
	eco_pockets.add_item("ing_fresh_fish_fillet", 1, -1, "", IsleFoodEcologyScript.make_fresh_meta("ing_fresh_fish_fillet", 1, db, {}))
	_assert(eco_pockets.count_used_slots() == 2, "3.37 [P1-5] Prepped harbor_gift fillet stays isolated from normal fillet")

	# Spoil BOTH fillets in pockets -> spoiled_food stacks MUST stay strictly isolated (gift vs normal)!
	var sp_res := eco.advance_running_freshness(float(IsleFoodEcologyScript.LIFE_RAW_SEC * 2), eco_pockets, null, db, false)
	_assert(int(sp_res.get("spoiled_count", 0)) >= 2 and eco_pockets.count_used_slots() == 2, "3.38 [P1-5] Spoiling normal & harbor_gift fillets produces 2 isolated spoiled_food stacks", sp_res)
	var gift_spoiled_idx := -1
	var norm_spoiled_idx := -1
	for si in range(eco_pockets.capacity):
		var sdi := eco_pockets.get_slot(si)
		if String(sdi.get("id", "")) == "spoiled_food":
			if IslePocketsScript.is_harbor_gift_slot(sdi):
				gift_spoiled_idx = si
			else:
				norm_spoiled_idx = si
	_assert(gift_spoiled_idx >= 0 and norm_spoiled_idx >= 0, "3.39 [P1-5] Both harbor_gift spoiled_food and normal spoiled_food exist separately")
	# Convert harbor_gift spoiled_food -> fish_bait (must stay 0 G and NOT merge with normal fish_bait!)
	eco_pockets.add_item("fish_bait", 1)
	var bait_r := IsleFoodEcologyScript.convert_spoiled_to_bait(gift_spoiled_idx, eco_pockets)
	_assert(bool(bait_r.get("ok", false)), "3.40 [P1-5] convert_spoiled_to_bait succeeds on harbor_gift spoiled_food", bait_r)
	var gift_bait_cnt := 0
	var norm_bait_cnt := 0
	for si in range(eco_pockets.capacity):
		var sdb := eco_pockets.get_slot(si)
		if String(sdb.get("id", "")) == "fish_bait":
			if IslePocketsScript.is_harbor_gift_slot(sdb):
				gift_bait_cnt += 1
				_assert(shop.quote_slot_sell(sdb, db, "fruit_apple", false, town_hall) == 0, "3.41 [P1-5] fish_bait crafted from harbor_gift spoiled_food quotes 0 G", sdb)
			else:
				norm_bait_cnt += 1
	_assert(gift_bait_cnt == 1 and norm_bait_cnt == 1, "3.42 [P1-5] harbor_gift fish_bait does not merge with normal fish_bait")

	# Also verify storage/fridge spoilage isolation in IsleHome!
	var eco_home := IsleHomeScript.new()
	eco_home.bind_content_db(db)
	eco_home.stage = 2
	eco_home.storage_items.append({"id": "ing_fresh_fish_fillet", "qty": 1, "durability": 0, "variant": "", "meta": IsleFoodEcologyScript.make_fresh_meta("ing_fresh_fish_fillet", 1, db, {})})
	eco_home.storage_items.append({"id": "ing_fresh_fish_fillet", "qty": 1, "durability": 0, "variant": "", "meta": IsleFoodEcologyScript.make_fresh_meta("ing_fresh_fish_fillet", 1, db, gift_meta_a)})
	eco.advance_running_freshness(float(IsleFoodEcologyScript.LIFE_RAW_SEC * 2), null, eco_home, db, false)
	_assert(eco_home.storage_items.size() == 2 and (IslePocketsScript.is_harbor_gift_slot(eco_home.storage_items[0]) != IslePocketsScript.is_harbor_gift_slot(eco_home.storage_items[1])), "3.43 [P1-5] Home storage spoilage keeps harbor_gift & normal spoiled_food separate", eco_home.storage_items)

	# 3.11 [P1-5] IsleVisitors.commission_specimen() blocks 3x specimen laundering with harbor_gift critters!
	var vis := IsleVisitorsScript.new()
	var vis_dk := 20500
	vis.active_plaza = {"visit_id": "v_langhua_1", "vid": "visitor_langhua", "dk": vis_dk, "commissioned": false}
	var vis_pockets := IslePocketsScript.new()
	vis_pockets.setup(db, 20)
	vis_pockets.add_item(high_fish_id, 1, -1, "", gift_meta_a.duplicate(true))
	vis_pockets.add_item(high_fish_id, 1, -1, "", gift_meta_a.duplicate(true))
	vis_pockets.add_item(high_fish_id, 1, -1, "", gift_meta_a.duplicate(true))
	var comm_3g := vis.commission_specimen("visitor_langhua", high_fish_id, vis_dk, vis_dk, vis_pockets, db, false)
	_assert(not bool(comm_3g.get("ok", true)) and String(comm_3g.get("reason", "")) == "need_three_specimens", "3.44 [P1-5] commission_specimen rejects 3 harbor_gift fish", comm_3g)
	vis_pockets.add_item(high_fish_id, 1)
	vis_pockets.add_item(high_fish_id, 1)
	var comm_2n := vis.commission_specimen("visitor_langhua", high_fish_id, vis_dk, vis_dk, vis_pockets, db, false)
	_assert(not bool(comm_2n.get("ok", true)) and String(comm_2n.get("reason", "")) == "need_three_specimens", "3.45 [P1-5] commission_specimen rejects 2 normal + 3 harbor_gift fish", comm_2n)
	vis_pockets.add_item(high_fish_id, 1)
	var comm_3n := vis.commission_specimen("visitor_langhua", high_fish_id, vis_dk, vis_dk, vis_pockets, db, false)
	_assert(bool(comm_3n.get("ok", false)) and vis_pockets.count_item(high_fish_id) == 3, "3.46 [P1-5] commission_specimen succeeds with 3 normal fish while leaving 3 harbor_gift fish untouched", comm_3n)

	# 3.12 [P1-5] IsleDiy.craft_on() propagates harbor_gift & 0 G to crafted furniture, tools & cooked dishes!
	var diy := IsleDiyScript.new()
	diy.setup(db)
	diy.cooking_unlocked = true
	var diy_pockets := IslePocketsScript.new()
	diy_pockets.setup(db, 30)

	# Find 1 craft furniture recipe, 1 tool recipe, and 1 cooking dish recipe
	var furn_rec := {}
	var tool_rec := {}
	var cook_rec := {}
	for r_v in db.recipes:
		var rd := r_v as Dictionary
		var r_id := String(rd.get("id", ""))
		var o_id := String(rd.get("output", ""))
		var wk := String(rd.get("workbench_kind", "craft"))
		var ings: Dictionary = rd.get("ingredients", {}) as Dictionary
		if ings.is_empty() or db.get_sell_price(o_id) <= 0:
			continue
		if furn_rec.is_empty() and wk == "craft" and db.get_item_category(o_id) == "furniture":
			furn_rec = rd
		elif tool_rec.is_empty() and wk == "craft" and db.get_item_category(o_id) == "tool":
			tool_rec = rd
		elif cook_rec.is_empty() and wk == "cooking" and o_id.begins_with("dish_"):
			cook_rec = rd
	_assert(not furn_rec.is_empty() and not tool_rec.is_empty() and not cook_rec.is_empty(), "3.47 Found craft furniture, tool & cooking recipes for DIY taint tests")

	# Craft furniture with harbor_gift ingredients
	diy.learn_recipe(String(furn_rec["id"]))
	for ik in (furn_rec["ingredients"] as Dictionary).keys():
		diy_pockets.add_item(String(ik), int((furn_rec["ingredients"] as Dictionary)[ik]), -1, "", gift_meta_a.duplicate(true))
	var cr_f := diy.craft_on(String(furn_rec["id"]), diy_pockets, "craft")
	_assert(bool(cr_f.get("ok", false)), "3.48 [P1-5] DIY craft furniture with harbor_gift material succeeds", cr_f)
	var crafted_furn := {}
	for si in range(diy_pockets.capacity):
		var sdi := diy_pockets.get_slot(si)
		if String(sdi.get("id", "")) == String(furn_rec["output"]):
			crafted_furn = sdi
			break
	_assert(IslePocketsScript.is_harbor_gift_slot(crafted_furn) and shop.quote_slot_sell(crafted_furn, db, "fruit_apple", false, town_hall) == 0, "3.49 [P1-5] Crafted furniture from harbor_gift material quotes 0 G", crafted_furn)

	# Craft tool with harbor_gift ingredients -> equippable, valid, 0 G
	diy.learn_recipe(String(tool_rec["id"]))
	for ik in (tool_rec["ingredients"] as Dictionary).keys():
		diy_pockets.add_item(String(ik), int((tool_rec["ingredients"] as Dictionary)[ik]), -1, "", gift_meta_a.duplicate(true))
	var cr_t := diy.craft_on(String(tool_rec["id"]), diy_pockets, "craft")
	_assert(bool(cr_t.get("ok", false)), "3.50 [P1-5] DIY craft tool with harbor_gift material succeeds", cr_t)
	var tool_slot_i := -1
	for si in range(diy_pockets.capacity):
		var sdi := diy_pockets.get_slot(si)
		if String(sdi.get("id", "")) == String(tool_rec["output"]):
			tool_slot_i = si
			break
	_assert(tool_slot_i >= 0 and diy_pockets.equip_slot(tool_slot_i) and shop.quote_slot_sell(diy_pockets.get_slot(tool_slot_i), db, "fruit_apple", false, town_hall) == 0, "3.51 [P1-5] Crafted harbor_gift tool equips cleanly and quotes 0 G")

	# Cook dish with harbor_gift ingredient -> 0 G and does NOT merge with normal dish!
	diy.learn_recipe(String(cook_rec["id"]))
	var cook_out := String(cook_rec["output"])
	diy_pockets.add_item(cook_out, 1, -1, "", IsleFoodEcologyScript.make_fresh_meta(cook_out, 1, db, {}))
	for ik in (cook_rec["ingredients"] as Dictionary).keys():
		diy_pockets.add_item(String(ik), int((cook_rec["ingredients"] as Dictionary)[ik]), -1, "", gift_meta_a.duplicate(true))
	var cr_c := diy.craft_on(String(cook_rec["id"]), diy_pockets, "cooking")
	_assert(bool(cr_c.get("ok", false)), "3.52 [P1-5] Cooking dish with harbor_gift ingredient succeeds", cr_c)
	var dish_gift_slots := 0
	var dish_norm_slots := 0
	for si in range(diy_pockets.capacity):
		var sdi := diy_pockets.get_slot(si)
		if String(sdi.get("id", "")) == cook_out:
			if IslePocketsScript.is_harbor_gift_slot(sdi):
				dish_gift_slots += 1
				_assert(shop.quote_slot_sell(sdi, db, "fruit_apple", false, town_hall) == 0, "3.53 [P1-5] Cooked dish using harbor_gift ingredient quotes 0 G", sdi)
			else:
				dish_norm_slots += 1
	_assert(dish_gift_slots == 1 and dish_norm_slots == 1, "3.54 [P1-5] Cooked harbor_gift dish stays isolated from normal cooked dish")

	# 3.13 [P2-2] IslePockets.open_bells_bag() blocks opening harbor_gift bells bag!
	var bag_pockets := IslePocketsScript.new()
	bag_pockets.setup(db, 20)
	bag_pockets.add_item("bells_bag_10000", 1, -1, "", gift_meta_a.duplicate(true))
	var bag_wallet := IsleWalletScript.new()
	var open_gbag := bag_pockets.open_bells_bag(0, bag_wallet)
	_assert(not bool(open_gbag.get("ok", true)) and String(open_gbag.get("reason", "")) == "harbor_gift_not_cashable" and bag_wallet.pocket_bells == 0, "3.55 [P2-2] open_bells_bag rejects harbor_gift bells_bag with harbor_gift_not_cashable", open_gbag)

	# 3.14 Save roundtrip & validate_state() across pockets, home, diy, visitors, seasonal_events!
	var p_rt := IslePocketsScript.new()
	p_rt.setup(db, 30)
	p_rt.from_dict(diy_pockets.to_dict())
	_assert(p_rt.validate_state().is_empty(), "3.56 Roundtripped pockets with harbor_gift tools/furniture/dishes pass validate_state()", p_rt.validate_state())
	var h_rt := IsleHomeScript.new()
	h_rt.bind_content_db(db)
	h_rt.from_dict(eco_home.to_dict(), db)
	_assert(h_rt.validate_state().is_empty(), "3.57 Roundtripped home with harbor_gift spoiled_food passes validate_state()", h_rt.validate_state())
	var v_rt := IsleVisitorsScript.new()
	v_rt.from_dict(vis.to_dict())
	_assert(v_rt.validate_state().is_empty(), "3.58 Roundtripped visitors passes validate_state()", v_rt.validate_state())
	var d_rt := IsleDiyScript.new()
	d_rt.setup(db)
	d_rt.from_dict(diy.to_dict())
	_assert(d_rt.validate_state().is_empty(), "3.59 Roundtripped diy passes validate_state()", d_rt.validate_state())

	_sections_done += 1
