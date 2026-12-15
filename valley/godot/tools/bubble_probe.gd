extends SceneTree

const UITheme = preload("res://scripts/valley_pocket_ui_theme.gd")


func _initialize() -> void:
	call_deferred("run")


static func _count_pure_black_px(img: Image) -> int:
	if img == null or img.is_empty():
		return -1
	var work: Image = img
	if work.get_format() != Image.FORMAT_RGBA8:
		work = img.duplicate() as Image
		work.convert(Image.FORMAT_RGBA8)
	var raw: PackedByteArray = work.get_data()
	var n_bytes: int = raw.size()
	var black_px: int = 0
	var idx: int = 0
	while idx + 3 < n_bytes:
		if raw[idx + 3] > 0 and raw[idx] == 0 and raw[idx + 1] == 0 and raw[idx + 2] == 0:
			black_px += 1
		idx += 4
	return black_px


static func _count_opaque_px(img: Image) -> int:
	if img == null or img.is_empty():
		return 0
	var work: Image = img
	if work.get_format() != Image.FORMAT_RGBA8:
		work = img.duplicate() as Image
		work.convert(Image.FORMAT_RGBA8)
	var width_i: int = work.get_width()
	var height_i: int = work.get_height()
	var opaque: int = 0
	for y in range(height_i):
		for x in range(width_i):
			if work.get_pixel(x, y).a >= 0.45:
				opaque += 1
	return opaque


func run() -> void:
	var game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	game.autonomy_director.set_enabled(false)
	var total: int = 0
	if not game.uses_forward_plus():
		push_error("This test needs Forward+ and a graphical display.")
		quit(2)
		return
	print("BACKEND Forward+ ", RenderingServer.get_video_adapter_name())

	var hud = game.get("pocket_hud")
	var overlay: Control = hud.get("world_bubble_overlay") if hud != null else null
	if hud == null or overlay == null:
		push_error("Missing game.pocket_hud.world_bubble_overlay in live v3 runtime.")
		quit(1)
		return

	# 1. Verify all 10 RPC emote icons resolve cleanly without fallback loss and have 0 pure-black pixels.
	var rpc_emotes: Array[String] = ValleyPropForge.list_supported_emotes()
	var required_emotes: Array[String] = [
		"music", "heart", "alert", "question", "happy",
		"think", "sweat", "coffee", "tactical", "check"
	]
	var emote_failures: int = 0
	if rpc_emotes.size() < 10:
		print("EMOTE_LIST_TOO_SMALL ", rpc_emotes)
		emote_failures += 1
	for req_e in required_emotes:
		if not rpc_emotes.has(req_e):
			print("MISSING_SUPPORTED_EMOTE ", req_e)
			emote_failures += 1
	for em_id in rpc_emotes:
		var meta: Array = overlay.call("_emote_icon_and_color", em_id)
		var icon_id: String = String(meta[0]) if meta.size() > 0 else ""
		var em_col: Color = meta[1] if meta.size() > 1 else UITheme.COL_LIGHT_TEXT
		if icon_id.is_empty() or icon_id == "cube" or not UITheme.PIXEL_ICONS_12.has(icon_id):
			print("EMOTE_ICON_MISSING ", em_id, " -> ", icon_id)
			emote_failures += 1
			continue
		if em_id not in ["happy", "sparkle", "star", "idea"] and icon_id == "sparkle":
			print("EMOTE_UNEXPECTED_SPARKLE_FALLBACK ", em_id)
			emote_failures += 1
		var tex: ImageTexture = UITheme.get_icon(icon_id, em_col, 12)
		var ic_img: Image = tex.get_image() if tex != null else null
		var ic_opaque: int = _count_opaque_px(ic_img)
		var ic_black: int = _count_pure_black_px(ic_img)
		if ic_img == null or ic_img.get_width() != 12 or ic_img.get_height() != 12 or ic_opaque < 6 or ic_black != 0:
			print("EMOTE_TEXTURE_BAD ", em_id, " icon=", icon_id, " opaque=", ic_opaque, " black=", ic_black)
			emote_failures += 1
	print("HUD_EMOTE_ICONS count ", rpc_emotes.size(), " failures ", emote_failures)
	total += emote_failures

	# 2. Verify both 3D anchor geometry AND live 14px HUD WorldBubbleOverlayControl across all 5 variants.
	for variant in ["duo", "four", "turn", "edge", "long"]:
		var n: int = 2 if variant == "duo" else 0
		var overlaps: int = 0
		game.load_standalone_scene(n)
		for frame in range(12):
			await RenderingServer.frame_post_draw
		if variant == "turn":
			game._apply_camera_yaw_immediately(12.0)
		var actors: Array = game.scene_loader.resident_actors
		if actors.size() != (2 if n == 2 else 4) or not game.outline_quad.visible:
			total += 1
		for i in range(actors.size()):
			var actor = actors[i]
			var p: Vector3 = Vector3(float(i) * 0.45, 0.0, 1.0) if n == 2 else Vector3(-2.25 + float(i) * 1.5, 0.0, 2.5)
			if variant in ["turn", "long"]:
				p.z = 5.75
			if variant == "edge":
				p = Vector3(-12.7 + float(i) * 1.5, 0.0, 4.5)
			actor._enter_standing_immediate(p)
			if variant == "turn" and i == 1:
				actor.equip_handheld_prop(game.catalog, "umbrella")
			var msg: String = ("测试%d" % i) if n == 2 else ["刚泡了桂花茶", "留我一杯呀", "翻翻喜欢的书", "一起喝杯热茶"][i]
			if variant == "long":
				msg = "刚泡了桂花茶一起喝杯热茶"
			var em_pick: String = rpc_emotes[i % rpc_emotes.size()] if variant == "four" else "sparkle"
			actor.show_pixel_bubble(em_pick, msg, 120.0)
			if not bool(actor.hud_bubble_delegate):
				print("HUD_DELEGATE_INACTIVE ", variant, " ", actor.char_id)
				total += 1
		for a in actors:
			a._sync_attachments_transform()
		for frame in range(14):
			overlay.queue_redraw()
			await RenderingServer.frame_post_draw

		var boxes: Array[Rect2] = []
		for a in actors:
			var bubble: MeshInstance3D = a.bubble_mi
			if not bubble.visible or String(a.active_bubble_info.get("text", "")).is_empty():
				total += 1
			var local_size: Vector2 = bubble.mesh.size
			var br: Vector2 = game.pixel_cam.unproject_position(bubble.to_global(Vector3(local_size.x / 2.0, 0.0, 0.0)))
			var tl: Vector2 = game.pixel_cam.unproject_position(bubble.to_global(Vector3(-local_size.x / 2.0, local_size.y, 0.0)))
			var box := Rect2(tl, br - tl)
			if not Rect2(Vector2.ZERO, Vector2(game.sub_viewport.size)).encloses(box):
				print("OUT OF SCREEN ", variant, " ", box)
				total += 1
			for b in boxes:
				if box.intersects(b):
					overlaps += 1
					print("INTERSECTION ", n, " ", box.intersection(b))
			boxes.append(box)
		print("BOXES ", n, " ", boxes)
		print("BUBBLES ", variant, " ", actors.size(), " overlaps ", overlaps)
		total += overlaps

		# Live 14px HUD WorldBubbleOverlayControl verification
		var hud_rects: Array = overlay.get("last_placed_rects")
		var hud_overlaps: int = 0
		var hud_margin_ok: bool = true
		var win_sz: Vector2 = overlay.size
		var safe_bounds := Rect2(Vector2(14.0, 64.0), Vector2(maxf(1.0, win_sz.x - 28.0), maxf(1.0, win_sz.y - 140.0)))
		if hud_rects == null or hud_rects.size() != actors.size():
			print("HUD_COUNT_MISMATCH ", variant, " expected=", actors.size(), " got=", 0 if hud_rects == null else hud_rects.size())
			total += 1
			hud_margin_ok = false
		else:
			var checked_hud: Array[Rect2] = []
			for hr_v in hud_rects:
				var hr: Rect2 = hr_v
				if hr.size.x < 34.0 or hr.size.y < 26.0:
					print("HUD_RECT_TOO_SMALL ", variant, " ", hr)
					hud_margin_ok = false
					total += 1
				if not safe_bounds.grow(0.5).encloses(hr):
					print("HUD_OUT_OF_SAFE_MARGIN ", variant, " rect=", hr, " safe=", safe_bounds)
					hud_margin_ok = false
					total += 1
				for prev_hr in checked_hud:
					if hr.intersects(prev_hr):
						hud_overlaps += 1
						print("HUD_INTERSECTION ", variant, " ", hr.intersection(prev_hr))
				checked_hud.append(hr)
		total += hud_overlaps

		var shot: Image = root.get_texture().get_image()
		shot.save_png("user://bubbles_%s.png" % variant)
		var black_px: int = _count_pure_black_px(shot)
		if black_px != 0:
			print("PURE_BLACK_DETECTED ", variant, " px=", black_px)
			total += 1
		print("HUD_BUBBLES ", variant, " ", actors.size(), " overlaps ", hud_overlaps, " margin_ok ", hud_margin_ok, " pure_black_px ", black_px)

	# 3. Live render sweep across all 10 RPC emotes in HUD mode
	var live_actors: Array = game.scene_loader.resident_actors
	for batch_start in range(0, rpc_emotes.size(), maxi(1, live_actors.size())):
		for ai in range(live_actors.size()):
			var em_now: String = rpc_emotes[(batch_start + ai) % rpc_emotes.size()]
			live_actors[ai].show_pixel_bubble(em_now, "表情%s" % em_now, 30.0)
		for frame in range(6):
			overlay.queue_redraw()
			await RenderingServer.frame_post_draw
		var batch_rects: Array = overlay.get("last_placed_rects")
		if batch_rects == null or batch_rects.size() != live_actors.size():
			print("HUD_EMOTE_LIVE_BATCH_FAIL start=", batch_start)
			total += 1
		var em_shot_black: int = _count_pure_black_px(root.get_texture().get_image())
		if em_shot_black != 0:
			print("HUD_EMOTE_PURE_BLACK start=", batch_start, " px=", em_shot_black)
			total += 1

	print("OUTPUT ", OS.get_user_data_dir(), " failures ", total)
	game.queue_free()
	await process_frame
	quit(1 if total > 0 else 0)
