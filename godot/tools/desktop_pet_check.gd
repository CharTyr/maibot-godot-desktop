extends SceneTree
## Desktop-companion state machine and desktop capabilities ported from MaiBot.Godot.

const PetStateScript = preload("res://scripts/valley_pet_state.gd")
const DesktopCapsScript = preload("res://scripts/valley_desktop_caps.gd")
const PresenterScript = preload("res://scripts/valley_pet_presenter.gd")
const ResidentActorScript = preload("res://scripts/valley_resident_actor.gd")
const VoxelRigScript = preload("res://scripts/voxel_character/voxel_actor_rig.gd")
const VoxelBridge = preload("res://scripts/voxel_character/voxel_recipe_bridge.gd")


class FakeActor extends RefCounted:
	var active_bubble_info: Dictionary = {}
	var presentation: int = PetStateScript.State.IDLE

	func set_pet_presentation(value: int) -> void:
		presentation = value

	func show_pixel_bubble(emote: String, text: String, _duration: float) -> void:
		active_bubble_info = {"emote": emote, "text": text, "full_text": text}

	func show_dialogue_bubble(text: String, _duration: float) -> void:
		active_bubble_info = {"emote": "chat", "text": text, "full_text": text}

	func clear_pixel_bubble() -> void:
		active_bubble_info.clear()


var _pass: int = 0
var _fail: int = 0


func _assert(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
		print("[PASS] ", msg)
	else:
		_fail += 1
		push_error("[FAIL] " + msg)


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	# 1. Pet presentation state machine
	var pet := PetStateScript.new()
	var seen: Array = []
	pet.state_changed.connect(func(st: int) -> void: seen.append(st))
	_assert(pet.state == PetStateScript.State.IDLE and seen.is_empty(), "1.1 Starts IDLE without emitting")
	pet.set_conversation(true, false)
	_assert(pet.state == PetStateScript.State.THINKING and seen == [PetStateScript.State.THINKING], "1.2 Thinking while waiting for a reply")
	pet.set_conversation(true, false)
	_assert(seen.size() == 1, "1.3 Repeating the same flags emits nothing")
	pet.set_conversation(true, true)
	_assert(pet.state == PetStateScript.State.TALKING and seen.size() == 2, "1.4 Talking outranks thinking")
	pet.set_dragging(true)
	_assert(pet.state == PetStateScript.State.DRAGGING, "1.5 Dragging outranks talking")
	pet.set_crying(true)
	_assert(pet.state == PetStateScript.State.DRAGGING and seen.size() == 3, "1.6 Crying waits under dragging")
	pet.set_dragging(false)
	_assert(pet.state == PetStateScript.State.CRYING, "1.7 Crying surfaces after dragging ends")
	pet.set_crying(false)
	_assert(pet.state == PetStateScript.State.TALKING, "1.8 Talking resumes after crying")
	pet.set_conversation(false, false)
	_assert(pet.state == PetStateScript.State.IDLE, "1.9 Idle once conversation flags clear")
	pet.set_crying(true)
	pet.set_dragging(true)
	var before_reset: int = seen.size()
	pet.reset()
	_assert(
		pet.state == PetStateScript.State.IDLE and seen.size() == before_reset + 1 and seen.back() == PetStateScript.State.IDLE,
		"1.10 Reset clears every flag"
	)
	pet.reset()
	_assert(seen.size() == before_reset + 1, "1.10b Reset is idempotent")
	_assert(is_equal_approx(PetStateScript.STATE_TRANSITION_SEC, 0.25), "1.11 Transition duration matches the pet (0.25s)")
	_assert(
		is_equal_approx(PetStateScript.speech_hold_sec("嗯"), 1.2)
		and is_equal_approx(PetStateScript.speech_hold_sec("x".repeat(50)), 3.0)
		and is_equal_approx(PetStateScript.speech_hold_sec("x".repeat(200)), 5.0),
		"1.12 Speech hold clamps 1.2-5.0s at 0.06s per character"
	)
	var names_ok := true
	for st_i in [PetStateScript.State.IDLE, PetStateScript.State.THINKING, PetStateScript.State.TALKING, PetStateScript.State.DRAGGING, PetStateScript.State.CRYING]:
		names_ok = names_ok and not PetStateScript.state_name(st_i).is_empty()
	_assert(
		names_ok and PetStateScript.state_name(PetStateScript.State.THINKING) == "thinking" and PetStateScript.state_name(999) == "idle",
		"1.13 state_name maps every state and falls back to idle"
	)

	# 2. Screen capture encoding
	var img := Image.create(64, 32, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.2, 0.4, 0.6, 1.0))
	var enc: Dictionary = DesktopCapsScript.encode_screen_image(img, 1797853952.0)
	var png: PackedByteArray = enc.get("png", PackedByteArray())
	_assert(
		bool(enc.get("ok", false)) and png.size() > 8 and png[0] == 0x89 and png[1] == 0x50 and png[2] == 0x4E and png[3] == 0x47,
		"2.1 Screen frame encodes to PNG bytes"
	)
	_assert(
		String(enc.get("captured_at", "")) == "2026-12-21T11:52:32Z",
		"2.2 captured_at is UTC ISO-8601 (got %s)" % String(enc.get("captured_at", ""))
	)
	var dec := Image.new()
	var dec_err := dec.load_png_from_buffer(png)
	_assert(
		dec_err == OK and dec.get_format() == Image.FORMAT_RGB8 and dec.get_size() == Vector2i(64, 32),
		"2.3 Encoded frame is RGB8 at source size"
	)
	var wide := Image.create(3840, 100, false, Image.FORMAT_RGB8)
	wide.fill(Color(0.5, 0.5, 0.5))
	var enc_wide: Dictionary = DesktopCapsScript.encode_screen_image(wide, 0.0)
	var dec_wide := Image.new()
	var wide_err := dec_wide.load_png_from_buffer(enc_wide.get("png", PackedByteArray()))
	_assert(
		bool(enc_wide.get("ok", false)) and wide_err == OK and dec_wide.get_size() == Vector2i(1920, 50),
		"2.4 Longest edge clamps to 1920 with Lanczos (got %s)" % str(dec_wide.get_size())
	)
	_assert(wide.get_width() == 3840, "2.5 Encoding leaves the source image untouched")
	var empty_enc: Dictionary = DesktopCapsScript.encode_screen_image(Image.new(), 0.0)
	_assert(
		not bool(empty_enc.get("ok", true)) and String(empty_enc.get("error", "")) == DesktopCapsScript.ERR_SCREEN_EMPTY,
		"2.6 Empty frame is rejected with the pet's message"
	)

	# 3. Platform gate and capture ack payload
	var expected_support: bool = (
		(OS.get_name() == "Windows" and DisplayServer.get_name() == "Windows")
		or (OS.get_name() == "macOS" and DisplayServer.get_name() == "macOS" and DisplayServer.has_feature(DisplayServer.FEATURE_SCREEN_CAPTURE))
		or (OS.get_name() in ["Linux", "FreeBSD", "NetBSD", "OpenBSD"] and DisplayServer.get_name() != "headless" and DisplayServer.has_feature(DisplayServer.FEATURE_SCREEN_CAPTURE))
	)
	_assert(
		DesktopCapsScript.is_screen_capture_supported() == expected_support,
		"3.1 Screen capture support matches platform gate (%s)" % str(expected_support)
	)
	_assert(
		DesktopCapsScript.is_screen_capture_supported_for("Windows", "Windows", true, false)
		and DesktopCapsScript.is_screen_capture_supported_for("macOS", "macOS", true, false)
		and not DesktopCapsScript.is_screen_capture_supported_for("macOS", "macOS", false, false)
		and DesktopCapsScript.is_screen_capture_supported_for("Linux", "X11", true, false)
		and not DesktopCapsScript.is_screen_capture_supported_for("Linux", "Wayland", false, false)
		and not DesktopCapsScript.is_screen_capture_supported_for("Linux", "headless", true, false)
		and not DesktopCapsScript.is_screen_capture_supported_for("Windows", "Windows", true, true),
		"3.1a Pure platform matrix covers Windows, macOS, Linux X11/Wayland, headless, and web/mobile"
	)
	var caps: Dictionary = DesktopCapsScript.get_platform_capabilities()
	_assert(
		bool(caps.get("screen_capture_supported", false)) == expected_support
		and not String(caps.get("os", "")).is_empty()
		and (OS.get_name() != "macOS" or bool(caps.get("app_titles_supported", false))),
		"3.1b Platform capability summary reports truthfully including macOS titles (%s)" % String(caps.get("os", ""))
	)
	_assert(
		int(enc.get("width", 0)) == 64 and int(enc.get("height", 0)) == 32
		and DesktopCapsScript.build_screen_ack_from_capture(enc).has("result"),
		"3.1c encode_screen_image reports output dimensions and builds valid ack payload"
	)
	var perm_res: Dictionary = DesktopCapsScript.open_screen_permission_settings()
	_assert(
		not bool(perm_res.get("ok", true)) and not String(perm_res.get("error", "")).is_empty(),
		"3.1d open_screen_permission_settings safely declines in headless mode"
	)
	var ack: Dictionary = DesktopCapsScript.capture_screen_ack()
	if expected_support:
		var ok_or_perm: bool = (
			(ack.has("result") and String((ack["result"] as Dictionary).get("base64", "")).length() > 0)
			or (OS.get_name() == "macOS" and String(ack.get("error", "")).find(DesktopCapsScript.ERR_SCREEN_MACOS_PERM) >= 0)
		)
		_assert(ok_or_perm, "3.2 capture_screen ack carries base64 PNG or reports macOS permission prompt")
	else:
		_assert(
			not ack.has("result")
			and String(ack.get("error", "")) == DesktopCapsScript.PREFIX_CAPTURE + DesktopCapsScript.ERR_SCREEN_UNSUPPORTED,
			"3.2 capture_screen ack reports the unsupported desktop (%s)" % String(ack.get("error", ""))
		)

	# 4. Running applications
	var apps: Dictionary = DesktopCapsScript.read_running_applications()
	var items: Array = apps.get("items", [])
	var shape_ok := bool(apps.get("ok", false)) and not items.is_empty()
	var own_seen := false
	for it in items:
		if not (it is Dictionary):
			shape_ok = false
			continue
		var d: Dictionary = it
		var proc_s: String = String(d.get("process", "")) if d.get("process") is String else ""
		var title_s: String = String(d.get("title", "")) if d.get("title") is String else ""
		if not (d.get("process") is String) or not (d.get("title") is String) or proc_s.is_empty() \
				or proc_s.length() > DesktopCapsScript.MAX_FIELD_LENGTH or title_s.length() > DesktopCapsScript.MAX_FIELD_LENGTH:
			shape_ok = false
		if proc_s == OS.get_executable_path().get_file():
			own_seen = true
	_assert(shape_ok, "4.1 Running applications list is non-empty with process/title strings (%d items)" % items.size())
	_assert(own_seen, "4.2 Own process appears in the running applications list")
	var ack_apps: Dictionary = DesktopCapsScript.applications_ack()
	var ack_items: Array = (ack_apps.get("result", {}) as Dictionary).get("items", [])
	_assert(ack_apps.has("result") and ack_items.size() == items.size(), "4.3 applications ack wraps items (%d)" % ack_items.size())
	_assert(
		DesktopCapsScript._limit_field("x".repeat(5000)).length() == DesktopCapsScript.MAX_FIELD_LENGTH,
		"4.4 Fields cap at 4096 characters"
	)
	var merged_mac: Array = DesktopCapsScript._merge_macos_window_titles(
		[
			{"pid": 100, "process": "Code"},
			{"pid": 200, "process": "Finder"},
			{"pid": 300, "process": "daemon_bg"},
		],
		[
			{"pid": 100, "owner": "Code", "title": "MaiValley\tWorkspace"},
			{"pid": 100, "owner": "Code", "title": "Older Back Window"},
			{"pid": 200, "owner": "Finder", "title": ""},
			{"pid": 400, "owner": "Preview", "title": "Sketch.png"},
		]
	)
	_assert(
		merged_mac.size() == 4
		and String((merged_mac[0] as Dictionary).get("title", "")) == "MaiValley Workspace"
		and String((merged_mac[1] as Dictionary).get("title", "")) == ""
		and String((merged_mac[3] as Dictionary).get("process", "")) == "Preview"
		and String((merged_mac[3] as Dictionary).get("title", "")) == "Sketch.png",
		"4.5 macOS window title merge attaches frontmost title, sanitizes whitespace, and keeps untitled/fallback rows"
	)
	var app_sum: Dictionary = DesktopCapsScript.summarize_running_applications([
		{"process": "launchd", "title": ""},
		{"process": "svchost", "title": ""},
		{"process": "Electron Helper", "title": ""},
		{"process": "T3 Code", "title": "MaiValley"},
		{"process": "T3 Code", "title": "MaiValley"},
		{"process": "QQ", "title": "QQ"},
		{"process": "Godot", "title": ""},
	], 5)
	var sum_entries: Array = app_sum.get("entries", []) as Array
	_assert(
		sum_entries.size() == 3
		and String(sum_entries[0]) == "T3 Code「MaiValley」"
		and String(sum_entries[1]) == "QQ"
		and String(sum_entries[2]) == "Godot"
		and int(app_sum.get("titled_count", 0)) == 2,
		"4.6 summarize_running_applications prioritizes titled apps, filters OS noise, and deduplicates (%s)" % str(sum_entries)
	)
	var bg_img := Image.create(2560, 1440, false, Image.FORMAT_RGBA8)
	bg_img.fill(Color(0.3, 0.5, 0.7, 1.0))
	var scr_job := DesktopCapsScript.submit_encode_screen_job(bg_img, 1, "屏幕2", 2560, 1440)
	var scr_res := DesktopCapsScript.wait_job(scr_job)
	_assert(
		bool(scr_job.get("used_worker", false)) == DesktopCapsScript.can_use_worker_threads()
		and bool(scr_res.get("ok", false))
		and int(scr_res.get("width", 0)) == 1920
		and int(scr_res.get("height", 0)) == 1080
		and int(scr_res.get("screen_index", -1)) == 1
		and not String(scr_res.get("base64", "")).is_empty(),
		"4.7 WorkerThreadPool screen encode job downscales 2560x1440 -> 1920x1080 PNG off main thread"
	)
	var apps_job := DesktopCapsScript.submit_read_applications_job()
	var apps_bg_res := DesktopCapsScript.wait_job(apps_job)
	_assert(
		bool(apps_job.get("used_worker", false)) == DesktopCapsScript.can_use_worker_threads()
		and bool(apps_bg_res.get("ok", false))
		and (apps_bg_res.get("items", []) as Array).size() > 0,
		"4.8 WorkerThreadPool running-applications scan completes off main thread (%d items)" % (apps_bg_res.get("items", []) as Array).size()
	)

	# 5. Presenter binds chat events to actor motion and owned world bubbles
	var fake := FakeActor.new()
	var presenter := PresenterScript.new()
	presenter.wait_for_reply(fake)
	_assert(
		presenter.machine.state == PetStateScript.State.THINKING
		and fake.presentation == PetStateScript.State.THINKING
		and String(fake.active_bubble_info.get("emote", "")) == "think",
		"5.1 Waiting shows thinking motion and a persistent think bubble"
	)
	presenter.show_reply(fake, "你好")
	_assert(
		presenter.machine.state == PetStateScript.State.TALKING
		and fake.presentation == PetStateScript.State.TALKING
		and String(fake.active_bubble_info.get("full_text", "")) == "你好",
		"5.2 A resident reply shows talking motion and its dialogue bubble"
	)
	presenter.set_dragging(true)
	_assert(
		presenter.machine.state == PetStateScript.State.DRAGGING and fake.active_bubble_info.is_empty(),
		"5.3 Dragging takes over motion and temporarily stows the chat bubble"
	)
	presenter.set_dragging(false)
	_assert(
		presenter.machine.state == PetStateScript.State.TALKING
		and String(fake.active_bubble_info.get("emote", "")) == "chat",
		"5.4 Releasing a drag restores the remaining reply"
	)
	presenter.tick(5.1)
	_assert(
		presenter.machine.state == PetStateScript.State.IDLE
		and fake.presentation == PetStateScript.State.IDLE
		and fake.active_bubble_info.is_empty(),
		"5.5 Speech hold expiry returns motion and bubble to idle"
	)
	presenter.set_crying(true, fake)
	_assert(
		presenter.machine.state == PetStateScript.State.CRYING
		and String(fake.active_bubble_info.get("emote", "")) == "sweat",
		"5.6 Crying has its own presentation and bubble"
	)
	presenter.set_crying(false)
	fake.active_bubble_info = {"emote": "heart", "text": "", "full_text": ""}
	presenter.wait_for_reply(fake)
	fake.active_bubble_info = {"emote": "heart", "text": "", "full_text": ""}
	presenter.cancel_conversation()
	_assert(
		String(fake.active_bubble_info.get("emote", "")) == "heart",
		"5.7 Presenter never clears a bubble replaced by another game system"
	)
	var other_fake := FakeActor.new()
	presenter.wait_for_reply(other_fake)
	_assert(
		fake.presentation == PetStateScript.State.IDLE and other_fake.presentation == PetStateScript.State.THINKING,
		"5.8 Switching actors releases the previous actor's presentation"
	)
	presenter.show_reply(other_fake, "   ")
	_assert(
		presenter.machine.state == PetStateScript.State.IDLE
		and other_fake.presentation == PetStateScript.State.IDLE
		and other_fake.active_bubble_info.is_empty(),
		"5.9 Empty/whitespace reply cleanly cancels thinking state without freezing"
	)
	presenter.reset()

	# 6. Actor-side 0.25s interruptible transitions
	var motion_actor := ResidentActorScript.new()
	motion_actor.set_pet_presentation(PetStateScript.State.THINKING)
	motion_actor._tick_pet_presentation(0.125)
	_assert(
		motion_actor.pet_presentation_state == PetStateScript.State.THINKING
		and is_equal_approx(motion_actor.pet_presentation_weight, 0.5),
		"6.1 Thinking fades in over 0.25s"
	)
	motion_actor.set_pet_presentation(PetStateScript.State.TALKING)
	motion_actor._tick_pet_presentation(0.25)
	_assert(
		motion_actor.pet_presentation_state == PetStateScript.State.TALKING
		and motion_actor.pet_presentation_weight == 0.0,
		"6.2 State changes fade the old action out before switching"
	)
	motion_actor._tick_pet_presentation(0.25)
	_assert(is_equal_approx(motion_actor.pet_presentation_weight, 1.0), "6.3 New action reaches full weight")
	motion_actor.clear_pet_presentation()
	_assert(
		motion_actor.pet_presentation_state == PetStateScript.State.IDLE and motion_actor.pet_presentation_weight == 0.0,
		"6.4 Clear restores the neutral pose immediately"
	)
	motion_actor.free()

	# 7. Actual voxel joint actions and tear cleanup
	var rig := VoxelRigScript.new()
	rig.setup(VoxelBridge.book_for_builtin("clover"))
	rig.apply_game_pose(0.0, {})
	var neutral_head: Vector3 = rig.head_pivot.rotation_degrees
	var neutral_arm: Vector3 = (rig.joints["右臂"] as Node3D).rotation_degrees
	rig.apply_pet_presentation("thinking", 1.0, 0.5)
	_assert(
		rig.head_pivot.rotation_degrees.distance_to(neutral_head) > 1.0
		and (rig.joints["右臂"] as Node3D).rotation_degrees.distance_to(neutral_arm) > 20.0,
		"7.1 Thinking tilts the head and raises a hand toward the chin"
	)
	rig.apply_game_pose(0.0, {})
	neutral_head = rig.head_pivot.rotation_degrees
	rig.apply_pet_presentation("talking", 1.0, 0.5)
	_assert(rig.head_pivot.rotation_degrees.distance_to(neutral_head) > 0.5, "7.2 Talking animates a nod/gesture pose")
	rig.apply_game_pose(0.0, {})
	var neutral_y: float = rig.root_pelvis.position.y
	rig.apply_pet_presentation("dragging", 1.0, 0.5)
	_assert(rig.root_pelvis.position.y > neutral_y, "7.3 Dragging lifts and swings the body")
	rig.apply_game_pose(0.0, {})
	rig.apply_pet_presentation("crying", 1.0, 0.5)
	var tears_visible := rig._pet_tears.size() == 2
	for tear in rig._pet_tears:
		tears_visible = tears_visible and tear.visible
	_assert(tears_visible, "7.4 Crying bows the head and emits two animated tears")
	rig.apply_pet_presentation("idle", 0.0, 0.0)
	var tears_hidden := true
	for tear in rig._pet_tears:
		tears_hidden = tears_hidden and not tear.visible
	_assert(tears_hidden, "7.5 Leaving crying hides every tear")
	rig.free()

	print("VALLEY_DESKTOP_PET_CHECK pass=%d fail=%d" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)
