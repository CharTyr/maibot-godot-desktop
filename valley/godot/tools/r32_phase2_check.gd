extends SceneTree
## Mai Valley v3 · r32 Phase 2 自动化验收测试 (32 张 46px 双档侧身立绘、斜侧/正侧切换、寒暄全身转向、竖直深度与 3x 完美像素栅格)

var checks: int = 0
var failures: int = 0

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
	var game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	game.autonomy_director.set_enabled(false)
	game.load_standalone_scene(6) # Scene 07 Waterfall Valley
	for _i in range(8):
		await physics_frame
		await process_frame

	var win_sz: Vector2i = DisplayServer.window_get_size()
	_check(game.VP_W == 442 and game.VP_H == 278, "SubViewport locked at 442x278 (440x276 active)")
	_check(is_equal_approx(game.pixel_cam.size, 17.375), "Scene 07 ortho_height_m aligned to native 17.375m (16.0 px/m)")

	var reg: ValleyCharacterRegistry = game.scene_loader.character_registry
	for cid in ["clover", "whale", "asya", "marina"]:
		var rec: Dictionary = reg.get_character_record(cid, true)
		_check(not rec.is_empty(), "builtin record loaded for " + cid)
		var texs: Dictionary = rec.get("textures", {})
		for slot in ["side_right", "side_right_blink", "side_left", "side_left_blink", "diag_right", "diag_right_blink", "diag_left", "diag_left_blink"]:
			var t: Texture2D = texs.get(slot, null)
			_check(t != null and t.get_height() == 46 and t.get_width() >= 24 and t.get_width() <= 48, "%s.%s is valid 46px texture" % [cid, slot])
		# Verify left/right asymmetry is genuinely distinct image data
		var sr_img: Image = (texs["side_right"] as Texture2D).get_image()
		var sl_mir: Image = (texs["side_left"] as Texture2D).get_image().duplicate()
		sl_mir.flip_x()
		var diff_asym: int = 0
		if sr_img.get_size() != sl_mir.get_size():
			diff_asym = 999
		else:
			for y in range(46):
				for x in range(sr_img.get_width()):
					if not sr_img.get_pixel(x, y).is_equal_approx(sl_mir.get_pixel(x, y)):
						diff_asym += 1
		_check(diff_asym > 10, "%s side_left preserves genuine asymmetric details vs mirrored side_right (diff=%d)" % [cid, diff_asym])

	var asya: ValleyResidentActor = null
	var marina: ValleyResidentActor = null
	var clover: ValleyResidentActor = null
	var whale: ValleyResidentActor = null
	for act in game.scene_loader.resident_actors:
		match act.char_id:
			"asya": asya = act
			"marina": marina = act
			"clover": clover = act
			"whale": whale = act

	_check(asya != null and marina != null and clover != null and whale != null, "all 4 official residents active in Scene 07")

	# Verify stride 45° diag vs 90° side selection
	asya._stride.reset()
	asya._stride.advance(Vector2(0.10, 0.10), 0.0) # ~45 deg diagonal toward SE
	_check(asya._stride.diag_dir() == 1 and asya._stride.side_dir() == 0, "45-deg SE walk selects diag_right (+1)")
	asya._stride.advance(Vector2(0.18, 0.0), 0.0) # 90 deg pure East
	_check(asya._stride.side_dir() == 1, "90-deg E walk selects side_right (+1)")
	asya._stride.advance(Vector2(-0.18, 0.0), 0.0) # 90 deg pure West
	_check(asya._stride.side_dir() == -1, "90-deg W walk selects side_left (-1)")

	# Verify face-to-face greeting whole-body orientation (side for same-row, diag for staggered)
	clover._enter_standing_immediate(Vector3(10.0, 0.01, 7.5))
	whale._enter_standing_immediate(Vector3(12.0, 0.01, 7.5))
	clover.face_towards_world_pos(whale.current_anchor_pos, 5.0)
	whale.face_towards_world_pos(clover.current_anchor_pos, 5.0)
	_check(clover._standing_facing_mode == "side" and clover._standing_facing_dir == 1, "same-row greeting faces side (+1)")
	_check(whale._standing_facing_mode == "side" and whale._standing_facing_dir == -1, "same-row greeting faces side (-1)")

	asya._enter_standing_immediate(Vector3(6.0, 0.01, 8.0))
	marina._enter_standing_immediate(Vector3(8.0, 0.01, 6.8))
	asya.face_towards_world_pos(marina.current_anchor_pos, 5.0)
	marina.face_towards_world_pos(asya.current_anchor_pos, 5.0)
	_check(asya._standing_facing_mode == "diag" and asya._standing_facing_dir == 1, "staggered greeting faces diag (+1)")
	_check(marina._standing_facing_mode == "diag" and marina._standing_facing_dir == -1, "staggered greeting faces diag (-1)")

	if game.uses_forward_plus():
		clover.show_pixel_bubble("happy", "木桥风景真好", 5.0)
		whale.show_pixel_bubble("heart", "一起去散步吧", 5.0)
		for _f in range(4):
			await RenderingServer.frame_post_draw
		var img: Image = root.get_texture().get_image()
		_check(img.get_width() == 1320 and img.get_height() == 828, "Forward+ renders exact 3x integer 1320x828 frame (got %dx%d)" % [img.get_width(), img.get_height()])
		var pure_black: int = 0
		for y in range(0, img.get_height(), 2):
			for x in range(0, img.get_width(), 2):
				var c: Color = img.get_pixel(x, y)
				if c.r8 == 0 and c.g8 == 0 and c.b8 == 0:
					pure_black += 1
		_check(pure_black == 0, "Forward+ frame maintains pure_black_px == 0")

	print("R32_PHASE2 %d checks, %d failures" % [checks, failures])
	game.queue_free()
	await process_frame
	quit(1 if failures > 0 else 0)
