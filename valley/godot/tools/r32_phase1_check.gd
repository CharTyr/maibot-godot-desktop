extends SceneTree
## Mai Valley v3 · r32 Phase 1 角色规范解耦、三档 UGC 接入、串门沙箱与 r31.2 木桥避让专项验收
## 支持 Headless 与 Vulkan Forward+ 双模式运行:
##   godot --headless --audio-driver Dummy --path godot --fixed-fps 30 -s tools/r32_phase1_check.gd
##   godot --audio-driver Dummy --path godot --rendering-method forward_plus --fixed-fps 30 -s tools/r32_phase1_check.gd

var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _expect(cond: bool, label: String) -> void:
	checks += 1
	if cond:
		print("PASS ", label)
	else:
		failures += 1
		print("FAIL ", label)


func _step(n: int = 1, is_headless: bool = true) -> void:
	for _i in range(n):
		await physics_frame
		await process_frame
		if not is_headless:
			await RenderingServer.frame_post_draw


static func _make_test_char_img(
	w: int,
	h: int,
	body_col: Color,
	outline_col: Color,
	grounded: bool = true,
	blink: bool = false,
	mode: String = "front",
	badge_side_x: int = -1,
	extra_silhouette_px: bool = false
) -> Image:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var cx: int = w / 2
	var skin := Color("#F6DFC8")
	var boot := Color("#5A3E36")

	# Head & hair (y = 1..22)
	for y in range(1, 23):
		var hw: int = 9 if (y > 3 and y < 21) else 6
		for x in range(cx - hw, cx + hw + 1):
			var edge: bool = (x == cx - hw or x == cx + hw or y == 1 or y == 22)
			img.set_pixel(x, y, outline_col if edge else body_col)
	if extra_silhouette_px:
		img.set_pixel(2, 5, outline_col)

	if mode in ["front", "sit"]:
		for y in range(10, 21):
			for x in range(cx - 5, cx + 6):
				img.set_pixel(x, y, skin)
		if blink:
			img.set_pixel(cx - 3, 16, outline_col)
			img.set_pixel(cx - 2, 16, outline_col)
			img.set_pixel(cx + 2, 16, outline_col)
			img.set_pixel(cx + 3, 16, outline_col)
		else:
			for y in [15, 16, 17]:
				img.set_pixel(cx - 3, y, outline_col)
				img.set_pixel(cx + 3, y, outline_col)
	elif mode == "side":
		for y in range(10, 21):
			for x in range(cx, mini(w - 2, cx + 7)):
				img.set_pixel(x, y, skin)
		if blink:
			img.set_pixel(cx + 3, 16, outline_col)
			img.set_pixel(cx + 4, 16, outline_col)
		else:
			for y in [15, 16, 17]:
				img.set_pixel(cx + 4, y, outline_col)

	# Torso / coat (y = 23..40)
	var y_torso_end: int = min(40, h - 5)
	for y in range(23, maxi(24, y_torso_end)):
		var hw_t: int = 7 if mode != "side" else 5
		for x in range(cx - hw_t, cx + hw_t + 1):
			var edge_t: bool = (x == cx - hw_t or x == cx + hw_t or y == y_torso_end - 1)
			img.set_pixel(x, y, outline_col if edge_t else body_col)

	# Asymmetric shoulder badge / satchel marker for left-vs-right side verification
	if badge_side_x >= 0 and badge_side_x + 2 < w and h >= 34:
		var badge_col := Color("#F2C94C")
		for y in range(27, 32):
			for x in range(badge_side_x, badge_side_x + 3):
				img.set_pixel(x, y, badge_col)

	# Boots (grounded at h - 1 when grounded == true, else floating at h - 3)
	var boot_bot: int = (h - 1) if grounded else maxi(25, h - 3)
	var boot_top: int = maxi(24, boot_bot - 4)
	if mode == "side":
		for y in range(boot_top, boot_bot + 1):
			for x in range(cx - 2, cx + 3):
				var b_e: bool = (x == cx - 2 or x == cx + 2 or y == boot_bot)
				img.set_pixel(x, y, outline_col if b_e else boot)
	else:
		for pair in [Vector2i(cx - 5, cx - 2), Vector2i(cx + 2, cx + 5)]:
			for y in range(boot_top, boot_bot + 1):
				for x in range(pair.x, pair.y + 1):
					var b_e: bool = (x == pair.x or x == pair.y or y == boot_bot)
					img.set_pixel(x, y, outline_col if b_e else boot)
	return img


func _run() -> void:
	var is_headless: bool = (DisplayServer.get_name() == "headless")
	var game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	game.autonomy_director.set_enabled(false)
	await _step(3, is_headless)

	var cat: ValleyCatalog = game.catalog
	var reg: ValleyCharacterRegistry = game.scene_loader.character_registry
	_expect(reg != null, "scene_loader owns unified ValleyCharacterRegistry")

	# =========================================================================
	# 1. 官方 4 角色单轨加载 + 10 项门禁 + 自动靴位反推像素级对齐校验
	# =========================================================================
	var expected_boot_x := {
		"asya": [Vector2i(13, 20), Vector2i(13, 20)],
		"clover": [Vector2i(11, 18), Vector2i(10, 17)],
		"marina": [Vector2i(12, 19), Vector2i(12, 19)],
		"whale": [Vector2i(15, 22), Vector2i(12, 18)]
	}
	for cid in ["asya", "clover", "marina", "whale"]:
		_expect(reg.has_character(cid) and reg.is_builtin(cid), "builtin character '%s' loaded via registry" % cid)
		var rec: Dictionary = reg.get_character_record(cid, false)
		var val: Dictionary = rec.get("validation", {})
		_expect(bool(val.get("ok", false)) and int(val.get("pure_black_px", 1)) == 0, "builtin '%s' passes all 10 validator gates" % cid)
		var auto_f: Vector3i = ValleyCharacterValidator.auto_detect_boot_rig(rec["images"]["front"], false)
		var auto_b: Vector3i = ValleyCharacterValidator.auto_detect_boot_rig(rec["images"]["back"], false)
		var exp_pair: Array = expected_boot_x[cid]
		_expect(Vector2i(auto_f.x, auto_f.y) == exp_pair[0] and Vector2i(auto_b.x, auto_b.y) == exp_pair[1],
			"auto_detect_boot_rig matches hand-authored boot X for '%s' (%s / %s)" % [cid, str(auto_f), str(auto_b)])

	# =========================================================================
	# 2. 10 项门禁负向拦截与 #000000 纯黑安全净化测试
	# =========================================================================
	var warm_ink := Color("#422A2D")
	var valid_base := _make_test_char_img(36, 46, Color("#7BC47F"), warm_ink, true, false, "front")

	# 2A. 身高严格锁定 46px: 45px 与 48px 必须被拒绝
	var short_45 := _make_test_char_img(36, 45, Color("#7BC47F"), warm_ink, true, false, "front")
	var tall_48 := _make_test_char_img(36, 48, Color("#7BC47F"), warm_ink, true, false, "front")
	var rep_45 := ValleyCharacterValidator.validate_pack_images({"id": "bad_short"}, {"front": short_45}, cat, true)
	var rep_48 := ValleyCharacterValidator.validate_pack_images({"id": "bad_tall"}, {"front": tall_48}, cat, true)
	_expect(not bool(rep_45["ok"]) and not bool(rep_45["checks"]["02_height_locked_46px"]), "strict height lock rejects 45px sprite")
	_expect(not bool(rep_48["ok"]) and not bool(rep_48["checks"]["02_height_locked_46px"]), "strict height lock rejects 48px sprite")

	# 2B. 宽度越界 (20px) 与底行悬空 (y=45 无接地像素) 必须被拒绝
	var narrow_20 := _make_test_char_img(20, 46, Color("#7BC47F"), warm_ink, true, false, "front")
	var floating_46 := _make_test_char_img(36, 46, Color("#7BC47F"), warm_ink, false, false, "front")
	var rep_narrow := ValleyCharacterValidator.validate_pack_images({"id": "bad_narrow"}, {"front": narrow_20}, cat, true)
	var rep_float := ValleyCharacterValidator.validate_pack_images({"id": "bad_float"}, {"front": floating_46}, cat, true)
	_expect(not bool(rep_narrow["ok"]) and not bool(rep_narrow["checks"]["03_width_bounds"]), "validator rejects <24px width sprite")
	_expect(not bool(rep_float["ok"]) and not bool(rep_float["checks"]["04_bottom_row_grounded"]), "validator rejects ungrounded floating sprite")

	# 2C. 眨眼帧改动外剪影必须被拒绝 (idle_check 保护)
	var bad_blink := _make_test_char_img(36, 46, Color("#7BC47F"), warm_ink, true, true, "front", -1, true)
	var rep_blink := ValleyCharacterValidator.validate_pack_images({"id": "bad_blink"}, {"front": valid_base, "front_blink": bad_blink}, cat, true)
	_expect(not bool(rep_blink["ok"]) and not bool(rep_blink["checks"]["07_blink_silhouette_match"]), "validator rejects blink frame that alters silhouette")

	# 2D. 纯黑 #000000 在 strict 模式下报错，在 auto_sanitize 模式下自动净化为 0 纯黑
	var pure_black_img := _make_test_char_img(36, 46, Color("#D88569"), Color(0, 0, 0, 1), true, false, "front")
	var rep_blk_strict := ValleyCharacterValidator.validate_pack_images({"id": "blk_oc"}, {"front": pure_black_img}, cat, true)
	_expect(not bool(rep_blk_strict["ok"]) and int(rep_blk_strict["pure_black_px"]) > 0, "strict validator catches #000000 pure black pixels")
	var sanitized_res := ValleyCharacterValidator.sanitize_character_image(pure_black_img)
	var post_metrics := ValleyCharacterValidator.inspect_image_metrics(sanitized_res["image"])
	_expect(int(sanitized_res["pure_black_fixed"]) > 0 and int(post_metrics["pure_black_px"]) == 0,
		"sanitize_character_image lifts all #000000 pixels to #1E1417 (pure_black_px == 0)")

	# 2E. 非法伞色色带名拦截
	var rep_bad_ramp := ValleyCharacterValidator.validate_pack_images(
		{"id": "bad_ramp_oc", "umbrella_ramp": "neon_cyber_pink_999"},
		{"front": valid_base}, cat, true
	)
	_expect(not bool(rep_bad_ramp["ok"]) and not bool(rep_bad_ramp["checks"]["10_palette_and_anchors"]),
		"validator rejects unknown umbrella_ramp outside 39x5 palette")

	# =========================================================================
	# 3. Tier 0 极简入门包 (仅 1 张 front.png，零 rig 配置 -> 自动步态 + 3D 折腰落座 + 打伞)
	# =========================================================================
	var t0_front := _make_test_char_img(34, 46, Color("#E38C6B"), Color(0, 0, 0, 1), true, false, "front")
	var reg_t0 := reg.register_custom_from_images(
		{"id": "ugc_tier0_berry", "name": "莓果见习生", "umbrella_ramp": "fabric_teal", "hand_side": -1},
		{"front": t0_front},
		false, false, true
	)
	_expect(bool(reg_t0.get("ok", false)) and int(reg_t0.get("tier", -1)) == 0 and int(reg_t0.get("pure_black_sanitized", 0)) > 0,
		"Tier 0 single-PNG character registered & pure-black sanitized")

	game.load_standalone_scene(6) # 07 瀑布山谷
	await _step(3, is_headless)
	game.ensure_nav_graph_baked_now()

	var sp_t0: Dictionary = game.scene_loader.spawn_or_replace_resident("ugc_tier0_berry", Vector3(5.8, 0.0, 5.2), game.cam_pitch_deg, game.cam_yaw_deg)
	_expect(bool(sp_t0.get("ok", false)) and String(sp_t0.get("mode", "")) == "spawned", "spawned Tier 0 OC into Scene 07")
	var actor_t0: ValleyResidentActor = null
	for a in game.scene_loader.resident_actors:
		if a.char_id == "ugc_tier0_berry":
			actor_t0 = a
			break
	_expect(actor_t0 != null and is_equal_approx(actor_t0._stand_h_m, 46.0 / 16.0), "Tier 0 OC world height locked to 46px (2.875m)")

	# 验证 Tier 0 自动探测骨骼在 12 个步距相位全程接地且无纯黑
	var t0_stride_ok := true
	actor_t0._stride.reset()
	for i in range(12):
		actor_t0._stride.advance(Vector2(0.0, actor_t0._stride.STEP_M / 6.0), 0.0)
		var ftex: Texture2D = actor_t0._stride.frame("ugc_tier0_berry", actor_t0.tex_front, false)
		var fimg: Image = ftex.get_image()
		var fm: Dictionary = ValleyCharacterValidator.inspect_image_metrics(fimg)
		if int(fm["bottom_sole_px"]) < 2 or int(fm["pure_black_px"]) != 0:
			t0_stride_ok = false
			break
	_expect(t0_stride_ok, "Tier 0 auto-rigged 12-pose walk cycle stays grounded with 0 pure black")

	# 验证 Tier 0 缺省 sit.png 时自动用 front 生成 16 段 3D 折腰坐姿曲面并装备专属色带雨伞
	actor_t0._enter_sitting_immediate(Vector3(5.8, 0.48, 5.2))
	var eq_t0 := actor_t0.equip_handheld_prop(cat, "umbrella")
	_expect(actor_t0.state == ValleyResidentActor.State.SITTING and actor_t0._sit_mesh != null and actor_t0._sit_mesh.get_surface_count() == 1 and bool(eq_t0.get("ok", false)),
		"Tier 0 synthesizes 3D hip-bent sitting mesh & equips palette umbrella")
	actor_t0.unequip_handheld_prop()
	actor_t0._enter_standing_immediate(Vector3(5.8, 0.0, 5.2))

	# =========================================================================
	# 4. Tier 1 标准完整包: 对称自动水平镜像 vs 非对称 side_left 独立覆写 + 侧向 weight_offset 归零
	# =========================================================================
	# 4A. 对称侧向包 (仅提供朝右 side.png，左侧由引擎自动镜像)
	var sym_front := _make_test_char_img(36, 46, Color("#6BA8D9"), warm_ink, true, false, "front")
	var sym_fblink := _make_test_char_img(36, 46, Color("#6BA8D9"), warm_ink, true, true, "front")
	var sym_back := _make_test_char_img(36, 46, Color("#568CB8"), warm_ink, true, false, "back")
	var sym_side_r := _make_test_char_img(34, 46, Color("#6BA8D9"), warm_ink, true, false, "side", 22) # 右侧 x=22..24 徽章
	var sym_sblink := _make_test_char_img(34, 46, Color("#6BA8D9"), warm_ink, true, true, "side", 22)
	var sym_sit := _make_test_char_img(36, 46, Color("#6BA8D9"), warm_ink, true, false, "sit")
	var sym_sit_b := _make_test_char_img(36, 46, Color("#6BA8D9"), warm_ink, true, true, "sit")

	var reg_sym := reg.register_custom_from_images(
		{"id": "ugc_tier1_sym", "name": "晴空旅人"},
		{
			"front": sym_front, "front_blink": sym_fblink, "back": sym_back,
			"side": sym_side_r, "side_blink": sym_sblink,
			"sit": sym_sit, "sit_blink": sym_sit_b
		},
		false, false, true
	)
	_expect(bool(reg_sym.get("ok", false)) and int(reg_sym.get("tier", -1)) == 1, "Tier 1 symmetric side pack registered")
	var rec_sym := reg.get_character_record("ugc_tier1_sym", false)
	var flipped_l_img: Image = (rec_sym["textures"]["side_left"] as Texture2D).get_image()
	# 原朝右图在 x=23, y=29 为黄色徽章 (#F2C94C)，镜像后应出现在 x = 34 - 1 - 23 = 10!
	_expect(flipped_l_img.get_pixel(10, 29).is_equal_approx(Color("#F2C94C")),
		"Tier 1 omits side_left -> automatically mirrors side.png horizontally for left movement")

	# 4B. 非对称侧向包 (同时提供 side.png 与独立 side_left.png，单侧背包保留在画面近端 x=15)
	var asym_side_l := _make_test_char_img(34, 46, Color("#8E7CC3"), warm_ink, true, false, "side", 15)
	asym_side_l.flip_x() # 脸朝左，徽章翻转到 x = 34 - 1 - 15 = 18 (不同于 sym 的 x=10!)
	var asym_front := _make_test_char_img(36, 46, Color("#8E7CC3"), warm_ink, true, false, "front")
	var asym_fblink := _make_test_char_img(36, 46, Color("#8E7CC3"), warm_ink, true, true, "front")
	var asym_back := _make_test_char_img(36, 46, Color("#7362A6"), warm_ink, true, false, "back")
	var asym_side_r := _make_test_char_img(34, 46, Color("#8E7CC3"), warm_ink, true, false, "side", 22)
	var asym_sit := _make_test_char_img(36, 46, Color("#8E7CC3"), warm_ink, true, false, "sit")
	var asym_sit_b := _make_test_char_img(36, 46, Color("#8E7CC3"), warm_ink, true, true, "sit")

	var reg_asym := reg.register_custom_from_images(
		{
			"id": "ugc_tier1_asym",
			"name": "星野邮差",
			"umbrella_ramp": "roof_lavender",
			"persona": {"fav_roles": ["lighting_tender", "rest_seat"], "drink": "coffee_cup"}
		},
		{
			"front": asym_front, "front_blink": asym_fblink, "back": asym_back,
			"side": asym_side_r, "side_left": asym_side_l,
			"sit": asym_sit, "sit_blink": asym_sit_b
		},
		false, false, true
	)
	_expect(bool(reg_asym.get("ok", false)) and bool(reg_asym["spec"]["has_asymmetric_side_left"]),
		"Tier 1 asymmetric side + side_left pack registered")

	actor_t0.apply_character_record(reg.get_character_record("ugc_tier1_asym", false), true)
	actor_t0._stride.reset()
	actor_t0._stride.advance(Vector2(-0.25, 0.0), 0.0)
	_expect(actor_t0.has_dedicated_side and is_zero_approx(actor_t0._stride.weight_offset()),
		"dedicated side sprite turns off temporary lateral weight_offset compensation (per r29.2 spec)")

	# =========================================================================
	# 5. Tier 2 自定义序列帧条带: 位移驱动选帧 + 等候让行强制回落第 0 帧双脚落地
	# =========================================================================
	var strip_6 := Image.create(34 * 6, 46, false, Image.FORMAT_RGBA8)
	for fi in range(6):
		var cell := _make_test_char_img(34, 46, Color("#D69E4E").lightened(float(fi) * 0.04), warm_ink, true, false, "side")
		strip_6.blit_rect(cell, Rect2i(0, 0, 34, 46), Vector2i(fi * 34, 0))
	var reg_t2 := reg.register_custom_from_images(
		{"id": "ugc_tier2_strip", "name": "风语披风客"},
		{"front": sym_front, "side": sym_side_r, "walk_side_strip": strip_6},
		false, false, true
	)
	_expect(bool(reg_t2.get("ok", false)) and int(reg_t2.get("tier", -1)) == 2, "Tier 2 6-frame walk_side_strip pack registered")
	var rec_t2 := reg.get_character_record("ugc_tier2_strip", false)
	var test_stride := preload("res://scripts/resident_stride.gd").new()
	var seen_strip_tex := {}
	for step_i in range(12):
		test_stride.advance(Vector2(test_stride.STEP_M / 6.0, 0.0), 0.0)
		var st_tex: Texture2D = test_stride.frame_from_strip(
			rec_t2["strips"]["walk_side_strip"]["texture"],
			rec_t2["textures"]["side_right"],
			6
		)
		seen_strip_tex[st_tex] = true
	test_stride.advance(Vector2.ZERO, 0.0)
	var stopped_tex: Texture2D = test_stride.frame_from_strip(
		rec_t2["strips"]["walk_side_strip"]["texture"],
		rec_t2["textures"]["side_right"],
		6
	)
	_expect(seen_strip_tex.size() == 6 and stopped_tex == rec_t2["textures"]["side_right"],
		"Tier 2 strip cycles all 6 frames by physical displacement & returns grounded base sprite when stopped")

	# =========================================================================
	# 6. UGC 自定义角色与官方角色在 07 木桥窄路迎面避让 (r31.2) + 踏草 (r31) 实机联调
	# =========================================================================
	game.load_standalone_scene(6) # 07 瀑布山谷
	await _step(3, is_headless)
	game.ensure_nav_graph_baked_now()

	var sp_custom: Dictionary = game.scene_loader.spawn_or_replace_resident("ugc_tier1_asym", Vector3(-6.2, 0.42, -1.75), game.cam_pitch_deg, game.cam_yaw_deg)
	_expect(bool(sp_custom.get("ok", false)), "spawned Tier 1 custom OC at west bridge approach")
	var custom_actor: ValleyResidentActor = null
	var marina_actor: ValleyResidentActor = null
	for act in game.scene_loader.resident_actors:
		if act.char_id == "ugc_tier1_asym":
			custom_actor = act
		elif act.char_id == "marina":
			marina_actor = act
		else:
			# 移开其余居民以免干扰木桥对向测试
			act._enter_standing_immediate(Vector3(9.5, 0.0, 6.5))

	var bridge_w := Vector3(-6.85, 0.4, 3.0)
	var bridge_e := Vector3(-3.15, 0.4, 3.0)
	custom_actor._enter_standing_immediate(bridge_w)
	marina_actor._enter_standing_immediate(bridge_e)
	custom_actor.walk_to_world_pos(bridge_e, 1.55, false)
	marina_actor.walk_to_world_pos(bridge_w, 1.55, false)

	var min_gap := INF
	var on_deck := true
	for _f in range(140):
		await _step(1, is_headless)
		var dxz := Vector2(custom_actor.position.x - marina_actor.position.x, custom_actor.position.z - marina_actor.position.z).length()
		min_gap = minf(min_gap, dxz)
		for pos in [custom_actor.position, marina_actor.position]:
			if absf(pos.z - 3.0) > 0.96 or absf(pos.y - 0.4) > 0.02:
				on_deck = false
		if custom_actor.state == ValleyResidentActor.State.STANDING and marina_actor.state == ValleyResidentActor.State.STANDING:
			break
	_expect(on_deck and min_gap >= 1.30 and custom_actor.position.distance_to(bridge_e) < 0.085 and marina_actor.position.distance_to(bridge_w) < 0.085,
		"UGC custom OC + Marina pass head-on cleanly on narrow bridge deck (min_gap=%.3fm)" % min_gap)

	if not is_headless and game.uses_forward_plus():
		await _step(2, false)
		var vp_img: Image = root.get_texture().get_image()
		var vp_m: Dictionary = ValleyCharacterValidator.inspect_image_metrics(vp_img)
		_expect(int(vp_m["pure_black_px"]) == 0, "Forward+ frame with rendered UGC custom OC has pure_black_px == 0")

	# =========================================================================
	# 7. 跨玩家串门包内嵌角色导出 -> 内存隔离热挂载 -> 未知角色代理合成 -> 返回本地零污染
	# =========================================================================
	var bundle_v2_probe: Dictionary = ValleyHomePackage.export_portable_home_bundle(
		game.scene_loader, cat, {"author_id": "tester_cha", "home_title": "星野邮差的山谷"}
	)
	_expect(String(bundle_v2_probe.get("schema", "")) == ValleyHomePackage.SCHEMA_ID_V2 and (bundle_v2_probe.get("resident_manifest", {}) as Dictionary).size() >= 1,
		"default export_portable_home_bundle produces HomeBundle v2 CAS resident_manifest")
	var bundle: Dictionary = ValleyHomePackage.export_portable_home_bundle(
		game.scene_loader, cat, {"author_id": "tester_cha", "home_title": "星野邮差的山谷"}, 1
	)
	var emb_res: Dictionary = bundle.get("embedded_residents", {})
	_expect(emb_res.has("ugc_tier1_asym") and int(bundle["stats"].get("embedded_resident_count", 0)) >= 1,
		"export_portable_home_bundle embeds active UGC custom resident spec + Base64 PNGs")

	# 模拟另一位本地没有任何自定义角色的玩家客户端串门，且追加一位未提供贴图的神秘访客角色
	reg.reload_all()
	_expect(not reg.has_character("ugc_tier1_asym"), "clean client has no local ugc_tier1_asym before visit")
	(bundle["scene"]["residents_ref"] as Array).append({
		"char_id": "unknown_remote_friend_oc",
		"name": "远方群友OC",
		"pos": [4.2, 0.0, 5.4]
	})

	var visit_report: Dictionary = game.visit_home_bundle_dict(bundle, false)
	await _step(3, is_headless)
	_expect(bool(visit_report.get("ok", false))
		and (visit_report.get("registered_residents", []) as Array).has("ugc_tier1_asym")
		and (visit_report.get("synthesized_resident_proxies", []) as Array).has("unknown_remote_friend_oc"),
		"visit_home_bundle hot-mounts embedded OC & synthesizes 46px proxy for missing remote OC")

	var found_embedded_actor := false
	var found_proxy_actor := false
	for act_g in game.scene_loader.resident_actors:
		if act_g.char_id == "ugc_tier1_asym":
			found_embedded_actor = (act_g.character_source == "guest" and act_g.has_dedicated_side)
		elif act_g.char_id == "unknown_remote_friend_oc":
			var proxy_rec := reg.get_character_record("unknown_remote_friend_oc", false)
			found_proxy_actor = (bool(proxy_rec.get("is_guest_proxy", false)) and int(proxy_rec["validation"]["pure_black_px"]) == 0)
	_expect(found_embedded_actor and found_proxy_actor,
		"both embedded guest OC and 34x46 Traveler Cloak proxy resident spawned cleanly in guest world")

	# 返回本地场景 01 -> 访客角色与代理角色必须 100% 卸载，零本地污染!
	game.load_standalone_scene(0)
	await _step(2, is_headless)
	_expect(not reg.has_character("ugc_tier1_asym") and not reg.has_character("unknown_remote_friend_oc"),
		"leaving guest bundle unloads all guest & proxy characters with zero local pollution")

	# =========================================================================
	# 8. 自审加固专项回归 (7 项边界与安全契约)
	# =========================================================================
	# 8A. 目录穿越沙箱拦截
	var unsafe_1 := reg.register_custom_from_directory("/etc", false, false, true)
	var unsafe_2 := reg.register_custom_from_directory("user://characters/../escape", false, false, true)
	_expect(not bool(unsafe_1.get("ok", true)) and String(unsafe_1.get("reason", "")) == "unsafe_dir_path"
		and not bool(unsafe_2.get("ok", true)),
		"directory sandbox rejects /etc and '..' path traversal")

	# 8B. 独立新建 ValleyCharacterRegistry.new() 不劫持全局 get_shared()
	var shared_before: ValleyCharacterRegistry = ValleyCharacterRegistry.get_shared()
	var _isolated_reg := ValleyCharacterRegistry.new(cat)
	_expect(ValleyCharacterRegistry.get_shared() == shared_before,
		"temporary ValleyCharacterRegistry.new() does not hijack get_shared()")

	# 8C. 空白透明 sit.png 与全悬空 Tier 2 序列帧条带拦截
	var blank_sit := Image.create(36, 46, false, Image.FORMAT_RGBA8)
	var rep_blank_sit := ValleyCharacterValidator.validate_pack_images(
		{"id": "bad_blank_sit"}, {"front": valid_base, "sit": blank_sit}, cat, true
	)
	var float_strip := Image.create(34 * 4, 46, false, Image.FORMAT_RGBA8)
	for fi2 in range(4):
		var fcell := _make_test_char_img(34, 46, Color("#7BC47F"), warm_ink, false, false, "side")
		float_strip.blit_rect(fcell, Rect2i(0, 0, 34, 46), Vector2i(fi2 * 34, 0))
	var rep_float_strip := ValleyCharacterValidator.validate_pack_images(
		{"id": "bad_float_strip"}, {"front": valid_base, "side": sym_side_r, "walk_side_strip": float_strip}, cat, true
	)
	_expect(not bool(rep_blank_sit["ok"]) and not bool(rep_float_strip["ok"]),
		"validator rejects blank transparent sit.png and floating Tier 2 walk strips")

	# 8D. 3/4 侧向前后错开双靴自动探测与零残影擦除
	var side_two_boots := _make_test_char_img(34, 46, Color("#7BC47F"), warm_ink, false, false, "side")
	# 清空悬空靴并在底行 y=41..45 画前后错开的两只靴子 x=[10..12] 与 x=[20..22]
	side_two_boots.fill_rect(Rect2i(0, 40, 34, 6), Color.TRANSPARENT)
	for bx_r in [Vector2i(10, 12), Vector2i(20, 22)]:
		for by in range(41, 46):
			for bx in range(bx_r.x, bx_r.y + 1):
				side_two_boots.set_pixel(bx, by, warm_ink)
	var rig_34 := ValleyCharacterValidator.auto_detect_boot_rig(side_two_boots, true)
	var comp_34 := preload("res://scripts/resident_stride.gd")._compose_profile(side_two_boots, rig_34, 3, 1)
	# 在 pose=3 (REACH[3]=0, REACH[9]=0 -> 双腿收拢于中轨 x≈14..18) 时，原两端 x=10 与 x=22 绝不能残留第三只死靴!
	_expect(rig_34.y > rig_34.x + 4 and comp_34.get_pixel(10, 45).a < 0.5 and comp_34.get_pixel(22, 45).a < 0.5,
		"3/4-side staggered two-boot rig clears both original boots with zero ghost foot")

	# 8E. 自定义 anchors 写入 spec 并在串门包导出/热加载往返中 100% 保留 + QuadMesh 宽度缓存复用
	var reg_anc := reg.register_custom_from_images(
		{
			"id": "ugc_anchor_keeper",
			"name": "锚点测试员",
			"anchors": {
				"hand_front_m": [0.61, 0.84, 0.31],
				"hand_side_m": [0.39, 0.81, 0.25],
				"hand_sit_m": [0.51, 0.27, 0.59],
				"head_top_row": 3,
				"sit_hip_from_bottom_px": 8.0
			}
		},
		{"front": sym_front, "side": sym_side_r},
		false, false, true
	)
	_expect(bool(reg_anc.get("ok", false)) and int(reg_anc["spec"]["anchors"]["head_top_row"]) == 3,
		"custom anchors preserved inside normalized character spec")

	# 8F. 落座状态下 replace_char_id 原位替换：同步座椅 occupant_id、拒绝重名替换、序列化零幽灵残留 + 越界坐标拦截
	var bad_pos_sp: Dictionary = game.scene_loader.spawn_or_replace_resident("ugc_anchor_keeper", Vector3(999.0, 0.0, 0.0), game.cam_pitch_deg, game.cam_yaw_deg)
	_expect(not bool(bad_pos_sp.get("ok", true)) and String(bad_pos_sp.get("reason", "")) == "invalid_position",
		"spawn_or_replace_resident rejects out-of-bounds coordinates")

	game.load_standalone_scene(7) # 08 甜品广场 (Marina 默认坐在露天咖啡椅上)
	await _step(3, is_headless)
	var marina_08: ValleyResidentActor = null
	for a08 in game.scene_loader.resident_actors:
		if a08.char_id == "marina":
			marina_08 = a08
			break
	_expect(marina_08 != null and marina_08.is_seated_or_seating(), "Scene 08 Marina starts seated")
	var dup_rep: Dictionary = game.scene_loader.spawn_or_replace_resident("asya", Vector3.ZERO, game.cam_pitch_deg, game.cam_yaw_deg, "marina")
	_expect(not bool(dup_rep.get("ok", true)) and String(dup_rep.get("reason", "")) == "duplicate_char_id",
		"replace_char_id rejects replacing into another char_id already present in scene")

	var rep_08: Dictionary = game.scene_loader.spawn_or_replace_resident("ugc_anchor_keeper", Vector3.ZERO, game.cam_pitch_deg, game.cam_yaw_deg, "marina")
	_expect(bool(rep_08.get("ok", false)) and marina_08.char_id == "ugc_anchor_keeper",
		"replace_char_id swaps seated Marina to ugc_anchor_keeper in place")
	var seat_rec_08: Dictionary = marina_08.occupied_seat_node.get_meta("record_ref")
	var occ_id_08: String = String(((seat_rec_08["capabilities"] as Dictionary)["state"] as Dictionary).get("occupant_id", ""))
	_expect(occ_id_08 == "ugc_anchor_keeper", "seated replace_char_id immediately syncs capability_bus occupant_id")

	# 验证转向 36px -> 34px -> 36px 时 QuadMesh 缓存零重分配
	marina_08._rebuild_stand_mesh_for(marina_08.tex_front)
	var qm_36: QuadMesh = marina_08._stand_mesh
	marina_08._rebuild_stand_mesh_for(marina_08.tex_side_right)
	var qm_34: QuadMesh = marina_08._stand_mesh
	marina_08._rebuild_stand_mesh_for(marina_08.tex_front)
	_expect(qm_36 != qm_34 and marina_08._stand_mesh == qm_36, "QuadMesh cache reuses mesh instances across directional width switches")

	var exported_08: Dictionary = ValleyHomePackage.export_portable_home_bundle(game.scene_loader, cat, {}, 1)
	var refs_08: Array = exported_08["scene"]["residents_ref"]
	var marina_ghost_cnt := 0
	var keeper_cnt := 0
	for rf in refs_08:
		var s_rf := String((rf as Dictionary).get("sprite", ""))
		if s_rf.begins_with("marina_"):
			marina_ghost_cnt += 1
		if s_rf.begins_with("ugc_anchor_keeper_"):
			keeper_cnt += 1
	_expect(marina_ghost_cnt == 0 and keeper_cnt == 1,
		"serialize_scene_dict updates replaced resident slot in-place with 0 ghost Marina entries")

	reg.reload_all()
	game.visit_home_bundle_dict(exported_08, false)
	await _step(2, is_headless)
	var visited_keeper: ValleyResidentActor = null
	for ag8 in game.scene_loader.resident_actors:
		if ag8.char_id == "ugc_anchor_keeper":
			visited_keeper = ag8
			break
	_expect(visited_keeper != null and visited_keeper.anchor_head_top_row == 3 and visited_keeper.anchor_hand_front_m.is_equal_approx(Vector3(0.61, 0.84, 0.31)),
		"custom anchors survive export_portable_home_bundle -> visit_home_bundle roundtrip")
	game.load_standalone_scene(0)
	await _step(2, is_headless)

	print("R32_PHASE1 ", checks, " checks, ", failures, " failures")
	game.queue_free()
	await process_frame
	quit(1 if failures > 0 else 0)
