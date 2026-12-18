extends SceneTree
## godot --headless --path valley/godot --fixed-fps 30 -s tools/character_maker_check.gd -- --volatile-world

const Wardrobe = preload("res://scripts/valley_character_wardrobe.gd")
const Ink = preload("res://scripts/valley_character_ink.gd")
const Studio = preload("res://scripts/valley_character_studio.gd")
const Maker = preload("res://scripts/valley_character_maker.gd")
const Limbs = preload("res://scripts/valley_character_limbs.gd")
const Session = preload("res://scripts/valley_world_session.gd")
const Stride = preload("res://scripts/resident_stride.gd")
var failures := 0
var checks := 0


func _initialize() -> void:
	call_deferred("_run")


func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		print("FAIL ", message)
		failures += 1


func check_generator(reg: ValleyCharacterRegistry) -> void:
	var maker := reg.character_maker()
	check_reference(maker, reg)
	check_layers(maker)
	check_hair_combinations(maker)
	var original_ids := reg.list_character_ids()
	var studio := Studio.new()
	for id in original_ids:
		if reg.is_builtin(id):
			studio.begin(reg, id, "")
			check(studio.recipe == Maker.new_recipe() and not studio.editing, "neutral starting point from " + id)
	studio.free()
	var original_rigs := Stride._shared_rigs.duplicate(true)
	seed(102)
	var expected := randi()
	seed(102)
	var sample := Maker.from_seed(82)
	check(sample == Maker.from_seed(82) and sample != Maker.from_seed(83), "seed reproducibility")
	check(randi() == expected, "local RNG")
	check(Maker.read_recipe(JSON.parse_string(JSON.stringify(sample))) == sample, "recipe JSON round trip")
	for bad in [-1, 0.5, Maker.HAIR.size(), "2", false, {}, null, INF, NAN]:
		var invalid := sample.duplicate()
		invalid.hair = bad
		check(Maker.read_recipe(invalid).is_empty(), "invalid hair %s" % str(bad))
	for raw in [null, [], {}, {"version": "1"}, sample.merged({"version": 3}, true)]:
		check(Maker.read_recipe(raw).is_empty(), "missing or unknown version")
	for hair in Maker.HAIR.size():
		for outfit in Maker.OUTFITS.size():
			for locks: int in [0, 1 + ((hair + outfit) % (Maker.LOCKS.size() - 1))]:
				var recipe := Maker.from_seed(hair * 100 + outfit * 10 + locks)
				recipe.hair = hair
				recipe.outfit = outfit
				recipe.locks = locks
				recipe.face = (hair + locks) % Maker.FACES.size()
				recipe.mouth = (outfit + locks) % Maker.MOUTHS.size()
				if locks != 0:
					recipe.hair_color = "46518c"
					recipe.tips = "df96b1"
				recipe.eyes = "39c4af"
				recipe.left_eye = "ffa148"
				recipe.eye_shape = (locks + outfit) % Maker.OPTIONS.eye_shape.size()
				recipe.ears = (outfit + hair) % Maker.OPTIONS.ears.size()
				var built := maker.generate(recipe, "test_maker", "小满")
				var result := ValleyCharacterValidator.validate_pack_images(built.spec, built.images, reg.catalog)
				check(result.ok and result.tier == 1 and result.warnings.is_empty(), "pack %s %s %s" % [recipe, result.errors, result.warnings])
				for i in Maker.POSES.size():
					var slot: String = Maker.POSES[i]
					var img: Image = built.images[slot]
					check(img.get_data() == maker.render(recipe, i).get_data(), "preview matches saved %s" % slot)
					if slot == "sit":
						continue
					var feet: Vector3i = Maker.Clothes.RIG[i]
					var aligned := true
					for x in img.get_width():
						if img.get_pixel(x, 45).a > 0 and not (x >= feet.x and x < feet.x + 5 or x >= feet.y and x < feet.y + 5):
							aligned = false
					check(aligned, "all sole pixels move with boots " + slot)
					var pose_parts: Dictionary = Maker.build_pose_parts(built.part_recipe, i) if locks == 0 else {}
					for phase in Stride.POSES:
						var frame: Image
						if not pose_parts.is_empty():
							frame = Limbs.compose_articulated_walk(pose_parts, i, phase, false)
						elif i == 2 or i == 4:
							frame = Stride._compose_profile(img, feet, phase, 1 if i == 2 else -1)
						else:
							frame = Stride._compose(img, feet, phase, 0)
						check(frame.get_used_rect().end.y == 46, "grounded %s %s %s" % [slot, phase, recipe])
	check(reg.list_character_ids() == original_ids and Stride._shared_rigs == original_rigs, "preview leaves registry and stride alone")
	var count := Maker.HAIR.size() * Maker.OUTFITS.size() * 2
	print("One face, %d mixed packs, %d stride frames checked" % [count, count * 6 * Stride.POSES])
	check_ink(maker)
	check_wardrobe(maker)


func check_reference(maker: Maker, reg: ValleyCharacterRegistry) -> void:
	var reference: Dictionary = reg.get_character_record("clover").images
	var recipe := Maker.new_recipe()
	var base := maker.render(recipe, 0)
	var original: Image = reference.front
	# 参考图是 34px 宽。保留上下眼睑、虹膜高光、留白和下巴，排除原画的绿色装饰。
	for region in [Rect2i(9,20,5,4), Rect2i(20,20,5,4), Rect2i(11,24,3,1), Rect2i(20,24,3,1), Rect2i(13,22,7,6)]:
		var shifted := Rect2i(region.position + Vector2i(7,0), region.size)
		check(base.get_region(shifted).get_data() == original.get_region(region).get_data(), "reference eyes and chin %s" % region)
	for pose in [0, 3, 6]:
		var source: Image = reference[Maker.POSES[pose]]
		var dx: int = [7, 6, 6, 8, 0, 0, 7][pose]
		for outfit in [0, 1, 2]:
			recipe.outfit = outfit
			for bottom in Wardrobe.SLOTS.bottom.size():
				recipe.bottom = bottom
				var sprite := maker.render(recipe, pose)
				var drift := 0
				# 坐姿原画第 30 行还有八个发梢像素，从下一行开始核对身体。
				for y in range(31 if pose == 6 else 30, 46):
					for x in source.get_width():
						if sprite.get_pixel(x + dx, y).a != source.get_pixel(x, y).a:
							drift += 1
				check(drift == 0, "reference body silhouette pose=%d outfit=%d bottom=%d drift=%d" % [pose, outfit, bottom, drift])
				if pose == 0:
					check(sprite.get_pixel(12, 37) == Color("ffeadb") and sprite.get_pixel(35, 37) == Color("ffeadb"), "standing hands outside sleeves")
				if pose == 6:
					check(sprite.get_pixel(20, 38) == Color("ffeadb") and sprite.get_pixel(27, 38) == Color("ffeadb"), "seated hands on knees")

	# 3/4 斜侧面 (pose 1/5) 瘦身透视契约 + 外套压百褶裙物理层级契约
	for outfit in [0, 1, 2]:
		var front_coat := maker.render(Maker.new_recipe().merged({"outfit": outfit, "bottom": 0}, true), 0)
		var diag_coat := maker.render(Maker.new_recipe().merged({"outfit": outfit, "bottom": 0}, true), 1)
		var diag_with_skirt := maker.render(Maker.new_recipe().merged({"outfit": outfit, "bottom": 1, "bottom_color": 5}, true), 1)
		var side_coat := maker.render(Maker.new_recipe().merged({"outfit": outfit, "bottom": 0}, true), 2)
		var side_with_skirt := maker.render(Maker.new_recipe().merged({"outfit": outfit, "bottom": 1, "bottom_color": 5}, true), 2)
		var front_face_w := Maker.Head.contour(0, Maker._palette(Maker.new_recipe()).skin).get_used_rect().size.x
		var diag_face_w := Maker.Head.contour(1, Maker._palette(Maker.new_recipe()).skin).get_used_rect().size.x
		check(diag_face_w < front_face_w and diag_face_w <= 20, "3/4 diag face foreshortened slimmer than front")
		var front_waist_w := front_coat.get_region(Rect2i(0, 35, 48, 1)).get_used_rect().size.x
		var diag_waist_w := diag_coat.get_region(Rect2i(0, 35, 48, 1)).get_used_rect().size.x
		check(diag_waist_w < front_waist_w, "3/4 diag torso slimmer than front outfit=%d" % outfit)
		# 外套门襟像素在换上百褶裙后严禁被裙子覆盖!
		check(diag_with_skirt.get_pixel(20, 36) == diag_coat.get_pixel(20, 36), "3/4 coat lapel stays over skirt outfit=%d" % outfit)
		check(side_with_skirt.get_pixel(20, 36) == side_coat.get_pixel(20, 36), "pure side coat panel stays over skirt outfit=%d" % outfit)


	var basic := Maker.new_recipe()
	var whale: Image = reg.get_character_record("whale").images.side
	var right := maker.render(basic, 2)
	# 与侧视参考原画按鞋底对齐，额头、鼻尖、下巴和后颈落在同一铅锤直立轴线上。
	for y in range(20,28):
		var edge := right.get_region(Rect2i(0,y,48,1)).get_used_rect().end.x
		var target := whale.get_region(Rect2i(0,y,whale.get_width(),1)).get_used_rect().end.x + 1
		check(absi(edge - target) <= 1, "profile face edge y=%d" % y)
	for outfit in Maker.OUTFITS.size():
		for bottom in Wardrobe.SLOTS.bottom.size():
			var look := basic.merged({"outfit":outfit, "bottom":bottom}, true)
			var profile := maker.render(look, 2)
			var left := maker.render(look, 4)
			left.flip_x()
			check(profile.get_data() == left.get_data(), "mirrored profile %d %d" % [outfit, bottom])
			var shoulder := profile.get_region(Rect2i(0, 31, 48, 3)).get_used_rect()
			if outfit < 10:
				check(shoulder.position.x >= 18 and shoulder.end.x <= 32 and shoulder.size.x >= 8, "upright, balanced shoulder line")
				check(profile.get_pixel(22, 36) == Color("ffeadb"), "visible relaxed hand")
			else:
				var core_sh := profile.get_region(Rect2i(18, 31, 14, 3)).get_used_rect()
				check(core_sh.size.x >= 7 and shoulder.end.x <= 32, "upright NB3 split couture profile %d" % outfit)
			check(profile.get_region(Rect2i(0, 45, 48, 1)).get_used_rect() == Rect2i(21, 0, 8, 1), "staggered two-boot grounded profile stance")
			if outfit < 10 and (bottom == 1 or (outfit == 2 and bottom == 0)):
				var waist := profile.get_region(Rect2i(0,34,48,1)).get_used_rect()
				var hem := profile.get_region(Rect2i(0,39,48,1)).get_used_rect()
				check(hem.end.x > waist.end.x and hem.position.x <= waist.position.x, "flared skirt in profile %d" % outfit)
			if outfit == 0:
				for view in [0, 1, 2, 4, 5]:
					var x: int = 28 if view <= 2 else 19
					var bag := maker.render(look, view)
					check(bag.get_pixel(x, 35) == Maker._palette(look).fabric[3], "satchel above bottom %d in pose %d" % [bottom, view])
	for pose in Maker.POSES.size():
		var shirt := Maker.Clothes.render("outfit", basic, pose, Maker._palette(basic))
		var tones := {}
		for y in range(30,35):
			for x in 48:
				var pixel := shirt.get_pixel(x,y)
				if pixel.a > 0.5:
					tones[pixel.to_html()] = true
		check(tones.size() <= 6, "plain undershirt without lace or pattern")
	# 验证无嘴角色系统、3/4与纯侧收窄直立躯干、8款眼型动态染色缩略图，以及「眼睛/前发/后发」独立子图层手绘与 MVOC2 往返
	var mouth0 := maker.render(basic.merged({"mouth": 0}, true), 0).get_data()
	for m_idx in range(1, Maker.MOUTHS.size()):
		check(maker.render(basic.merged({"mouth": m_idx}, true), 0).get_data() == mouth0, "mouthless face invariant mouth=%d" % m_idx)
	var tee_front_w := Maker.Clothes.render_torso_core(basic, 0, Maker._palette(basic), false).get_region(Rect2i(0, 34, 48, 1)).get_used_rect().size.x
	var tee_diag_w := Maker.Clothes.render_torso_core(basic, 1, Maker._palette(basic), false).get_region(Rect2i(0, 34, 48, 1)).get_used_rect().size.x
	var tee_side_w := Maker.Clothes.render_torso_core(basic, 2, Maker._palette(basic), false).get_region(Rect2i(0, 34, 48, 1)).get_used_rect().size.x
	check(tee_front_w > tee_diag_w and tee_diag_w > tee_side_w and tee_diag_w <= 9 and tee_side_w <= 8, "slimmed foreshortened 3/4 and pure side torso (%d > %d > %d)" % [tee_front_w, tee_diag_w, tee_side_w])
	check(Maker.OPTIONS.eye_shape.size() == 11 and Maker.HAIR.size() == 21 and Maker.OPTIONS.bangs.size() == 22 and Maker.OUTFITS.size() == 23 and Maker.OPTIONS.hat.size() == 16 and Maker.CLIPS.size() == 6, "expanded NB3 + 4 builtin preset modular catalog counts")
	for builtin_id: String in ["clover", "whale", "asya", "marina"]:
		var br := Maker.get_builtin_preset_recipe(builtin_id)
		check(Maker.read_recipe(br) == br, "valid builtin preset modular recipe: " + builtin_id)
		var b_pack := maker.generate(br, "preset_" + builtin_id, builtin_id)
		var b_val := ValleyCharacterValidator.validate_pack_images(b_pack.spec, b_pack.images, reg.catalog)
		check(b_val.ok and b_val.warnings.is_empty(), "builtin preset modular pack clean: %s %s %s" % [builtin_id, b_val.errors, b_val.warnings])
	for st_seed in range(64):
		var st_r := Maker.from_seed(st_seed, true)
		check(st_r.ears == 0, "starter_only seed excludes fantasy ears")
		for st_slot: String in Wardrobe.SLOTS.keys():
			var st_gid: String = String(Wardrobe.SLOTS[st_slot][int(st_r[st_slot])])
			check(Wardrobe.is_starter_item(st_slot, st_gid), "starter_only seed item is starter: %s=%s" % [st_slot, st_gid])
	var isle_st := Studio.new()
	isle_st.begin_isle_player(maker, Maker.new_recipe(), "麦麦")
	check(isle_st._starter_only and not (isle_st._hair_tabs["ears"] as Control).visible, "isle onboarding studio hides fantasy ears")
	check((isle_st.choices["outfit"][15] as Control).visible and not (isle_st.choices["outfit"][10] as Control).visible and not (isle_st.choices["outfit"][20] as Control).visible, "isle onboarding studio shows basic outfits and hides special couture")
	check((isle_st.choices["hat"][13] as Control).visible and not (isle_st.choices["hat"][8] as Control).visible and not (isle_st.choices["hat"][15] as Control).visible, "isle onboarding studio shows basic caps and hides special headwear")
	isle_st.set_wardrobe_access(false)
	check((isle_st._hair_tabs["ears"] as Control).visible and (isle_st.choices["outfit"][10] as Control).visible and (isle_st.choices["hat"][15] as Control).visible, "set_wardrobe_access(false) reveals full catalog")
	isle_st.free()
	check(maker.thumbnail("eye_shape", 1, "e2487c").get_image().get_data() != maker.thumbnail("eye_shape", 1, "3fabed").get_image().get_data(), "eye_shape thumbnail follows eye color tint")

	# 验证右瞳 (right_eye) 与左瞳 (left_eye) 均可独立设置异色（包括单独只改右眼保留左眼默认天蓝原色，或双瞳同时异色）
	var right_only := basic.merged({"eye_shape": 1, "right_eye": "e2487c", "left_eye": 0}, true)
	var ro_front := maker.render(right_only, 0)
	var base_front := maker.render(basic.merged({"eye_shape": 1}, true), 0)
	check(ro_front.get_pixel(19, 24) == Color("e2487c") and ro_front.get_pixel(28, 24) == base_front.get_pixel(28, 24), "independent right_eye heterochromia keeps default left eye")
	check(maker.render(right_only, 2).get_pixel(29, 22) != maker.render(basic.merged({"eye_shape": 1}, true), 2).get_pixel(29, 22), "right profile reflects right_eye color")
	check(maker.render(right_only, 4).get_pixel(18, 22) == maker.render(basic.merged({"eye_shape": 1}, true), 4).get_pixel(18, 22), "left profile preserves default left_eye color")
	var dual_hetero := basic.merged({"eye_shape": 1, "eyes": 3, "right_eye": "e2487c", "left_eye": "38b6ff"}, true)
	check(Maker.read_spec(Ink.decode(Ink.to_code(Wardrobe.share(dual_hetero, false)))) == dual_hetero, "bilateral right_eye + left_eye code round trip")
	check(maker.thumbnail("eye_shape", 1, [0, "e2487c", 0]).get_image().get_data() != maker.thumbnail("eye_shape", 1, [0, 0, "e2487c"]).get_image().get_data(), "eye_shape thumbnail distinguishes right_eye vs left_eye")

	# 验证全部 18 款前发绝无下巴描边/领圈铃铛伪影，且全部 15 套服装 × 7 个朝向头颈交界严丝合缝零漏缝
	for b_idx in Maker.OPTIONS.bangs.size():
		var fr_b := Maker.Head.fringe(b_idx, 0, Maker._palette(basic).hair)
		check(fr_b.get_region(Rect2i(19, 26, 10, 5)).is_invisible(), "front hair %d free of chin/collar bell artifact" % b_idx)
	for out_i in Maker.OUTFITS.size():
		var r_neck := basic.merged({"outfit": out_i, "hair": 6, "bangs": 5}, true)
		for p_i in Maker.POSES.size():
			var im_n := maker.render(r_neck, p_i)
			for ny in range(25, 31):
				var row_used := im_n.get_region(Rect2i(19, ny, 11, 1)).get_used_rect()
				check(row_used.size.x >= 5, "seamless head-neck junction outfit=%d pose=%d y=%d" % [out_i, p_i, ny])

	var sub_paint := Maker.new_recipe().merged({"bangs": 0, "hair": 4}, true)
	sub_paint["body_layers"] = {"eye": {}, "front_hair": {}, "back_hair": {}}
	Ink.set_point(sub_paint["body_layers"]["eye"], "front", str(22 * 48 + 19), "ff3388", "eye")
	Ink.set_point(sub_paint["body_layers"]["front_hair"], "front", str(12 * 48 + 24), "33ddaa", "front_hair")
	Ink.set_point(sub_paint["body_layers"]["back_hair"], "back", str(20 * 48 + 24), "4488ff", "back_hair")
	var sub_code := Ink.to_code(Wardrobe.share(sub_paint, false))
	var sub_round := Maker.read_spec(Ink.decode(sub_code))
	check(sub_round == sub_paint, "direct eye/front_hair/back_hair sub-layer code round trip")
	check(maker.render(sub_paint, 0, false).get_pixel(19, 22) == Color("ff3388"), "direct painted eye pixel visible when open")
	check(maker.render(sub_paint, 0, true).get_pixel(19, 22) != Color("ff3388"), "direct painted eye pixel closes cleanly on blink")
	var sub_covered := sub_paint.merged({"bangs": 2}, true)
	check(maker.render(sub_covered, 0, false).get_pixel(19, 22) != Color("ff3388"), "front_hair naturally occludes direct painted eye")
	check(maker.render(sub_paint, 3, false).get_pixel(24, 20) == Color("4488ff"), "direct painted back_hair visible on rear view")

	# 验证 6 个朝向 × 12 个移动步态相位中脖子始终完整不断连（绝不出现 y=28 断头透明缝或被下巴吞没）
	for p_dir in range(6):
		var p_parts := Maker.build_pose_parts(basic, p_dir)
		var neck_probe_x: int = [24, 24, 24, 24, 23, 23][p_dir]
		for ph in range(Stride.POSES):
			var wf := Limbs.compose_articulated_walk(p_parts, p_dir, ph, false)
			var dy_n: int = Limbs.TORSO_PRESS[ph % 6]
			check(wf.get_pixel(neck_probe_x, 27 + dy_n).a > 0.5 and wf.get_pixel(neck_probe_x, 28 + dy_n).a > 0.5 and wf.get_pixel(neck_probe_x, 29 + dy_n).a > 0.5, "continuous neck during walk dir=%d phase=%d" % [p_dir, ph])

	var plain := maker.render(basic, 0)

	var skirt := maker.render(Wardrobe.equip(basic, "bottom", "skirt_pleated"), 0)
	check(skirt.get_pixel(16,39).a == 1 and plain.get_pixel(16,39).a == 0, "independent skirt silhouette")
	check(plain.get_pixel(14,37) == Color("ffeadb") and plain.get_pixel(33,37) == Color("ffeadb"), "base outfit hands")


func check_layers(maker: Maker) -> void:
	var basic := Maker.new_recipe()
	check(not Maker.OPTIONS.has("face_shape") and not basic.has("face_shape"), "single fixed face contour")
	var legacy := basic.duplicate()
	legacy.version = 1
	legacy.locks = 4
	for field in ["brows", "eye_gap", "eye_level"]:
		legacy.erase(field)
	var legacy_code := Ink.to_code(Wardrobe.split(legacy)).replace(Ink.PREFIX, Ink.OLD_PREFIX)
	check(Maker.read_spec(Ink.decode(legacy_code)) == basic.merged({"hair": 4}, true), "legacy long hair import")
	var colors := Maker._palette(basic)
	for field in ["hair", "bangs"]:
		var icons := []
		for i in Maker.OPTIONS[field].size():
			var icon := maker.thumbnail(field, i).get_image()
			var only_hair := true
			for y in icon.get_height():
				for x in icon.get_width():
					var pixel := icon.get_pixel(x, y)
					if pixel.a > 0 and pixel not in colors.hair:
						only_hair = false
			check(only_hair and not icon.is_empty() and not icon.get_data() in icons, "unique hair-only icon %s %d" % [field, i])
			icons.append(icon.get_data())
	# 精灵短发露出远侧眼角，最大眼距也不能让睫毛伸出斜侧面的轮廓。
	for eye in Maker.OPTIONS.eye_shape.size():
		for level in Maker.OPTIONS.eye_level.size():
			var look := basic.merged({"hair": 6, "eye_shape": eye, "eye_level": level, "eye_gap": 2}, true)
			for view in [1,5]:
				var open_mask := BitMap.new()
				var blink_mask := BitMap.new()
				open_mask.create_from_image_alpha(maker.render(look, view))
				blink_mask.create_from_image_alpha(maker.render(look, view, true))
				check(open_mask.convert_to_image().get_data() == blink_mask.convert_to_image().get_data(), "stable exposed eyelash")
	for field in ["hair", "bangs", "locks", "ears"]:
		var seen := []
		for i in Maker.OPTIONS[field].size():
			var look := basic.duplicate()
			look[field] = i
			var front := maker.render(look, 0).get_data()
			check(front not in seen, "distinct visible %s %d" % [field, i])
			seen.append(front)
	for pose in Maker.POSES.size():
		var opened := Maker.Head.face(basic, pose, colors, false).get_data()
		var closed := Maker.Head.face(basic, pose, colors, true).get_data()
		check((opened == closed) == (pose == 3), "blink on visible faces only")
		for hair in Maker.HAIR.size():
			for bangs in Maker.OPTIONS.bangs.size():
				var draft := basic.merged({"hair": hair, "bangs": bangs, "locks": hair, "hair_color": bangs % Maker.DYES.size()}, true)
				var palette := Maker._palette(draft)
				check(Maker.Head.face(draft, pose, palette, false).get_data() == opened, "hair preserves face")
				check(Maker.Head.face(draft, pose, palette, true).get_data() == closed, "hair preserves blink")
				var before := Maker.Head.hair(draft, pose, palette)
				draft.merge({"skin": 7, "eye_shape": 3, "eyes": 5, "mouth": 4, "eye_gap": 1, "eye_level": 2, "face": 2, "brows": 3}, true)
				var after := Maker.Head.hair(draft, pose, Maker._palette(draft))
				for layer in before:
					check(before[layer].get_data() == after[layer].get_data(), "face preserves " + layer + " hair")


func _image_components(img: Image) -> int:
	var w := img.get_width()
	var h := img.get_height()
	var seen := PackedByteArray()
	seen.resize(w * h)
	var count := 0
	for y in h:
		for x in w:
			if seen[y * w + x] != 0 or img.get_pixel(x, y).a <= 0.01:
				continue
			count += 1
			var q: Array[Vector2i] = [Vector2i(x, y)]
			seen[y * w + x] = 1
			while not q.is_empty():
				var p: Vector2i = q.pop_back()
				for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					var nx: int = p.x + d.x
					var ny: int = p.y + d.y
					if nx >= 0 and nx < w and ny >= 0 and ny < h and seen[ny * w + nx] == 0 and img.get_pixel(nx, ny).a > 0.01:
						seen[ny * w + nx] = 1
						q.append(Vector2i(nx, ny))
	return count


func check_hair_combinations(maker: Maker) -> void:
	var basic := Maker.new_recipe()
	var backs := []
	for hair in Maker.HAIR.size():
		var look := basic.merged({"hair": hair}, true)
		var back := maker.render(look, 3)
		check(back.get_data() not in backs, "distinct back silhouette %d" % hair)
		backs.append(back.get_data())
		var curtain := Maker.Head.hair(look, 3, Maker._palette(look)).back as Image
		check(curtain.get_used_rect().end.y <= Ink.BOOT_ROW, "back hair above stride %d" % hair)
		check(_image_components(curtain) == 1, "connected back hair silhouette %d" % hair)
		var lengths := {}
		for x in range(15, 33):
			var end := curtain.get_region(Rect2i(x, 0, 1, Ink.SIZE.y)).get_used_rect().end.y
			lengths[end] = true
		check(lengths.size() >= 3, "staggered back hair ends %d" % hair)
		if hair in [3, 10]:
			# 卷束沿双肩圆润垂落，背部中心留出自然弧形衣领口（无生硬直角方洞）。
			check(curtain.get_region(Rect2i(22, 31, 4, 5)).is_invisible(), "exposed collar on curls %d" % hair)
			for x in [5, 32]:
				var tips := curtain.get_region(Rect2i(x, 34, 11, 1)).get_used_rect()
				check(tips.size.x >= 4, "curls reach both shoulders %d at %d" % [hair, x])
		for y in range(24, 30):
			check(back.get_pixel(23, y).a > 0, "neck joins collar %d row %d" % [hair, y])
		var plain := maker.render(look, 0)
		for locks in range(1, Maker.LOCKS.size()):
			look.locks = locks
			var tied := Maker.Head.hair(look, 3, Maker._palette(look))
			for layer in tied:
				check(tied[layer].get_used_rect().end.y <= Ink.BOOT_ROW, "back locks above stride %d on hair %d" % [locks, hair])
			check(maker.render(look, 3).get_data() != back.get_data(), "visible locks from behind %d on hair %d" % [locks, hair])
			var styled := maker.render(look, 0)
			var changed := 0
			for y in Ink.BOOT_ROW:
				for x in Ink.SIZE.x:
					if plain.get_pixel(x,y) != styled.get_pixel(x,y):
						changed += 1
			check(changed >= 16, "visible locks %d on hair %d" % [locks, hair])
	for turn in [2, 4]:
		var seen := []
		for bangs in Maker.OPTIONS.bangs.size():
			var look := basic.merged({"bangs": bangs}, true)
			var image := maker.render(look, turn)
			check(image.get_data() not in seen, "distinct profile fringe %d in pose %d" % [bangs, turn])
			seen.append(image.get_data())
		for hair in [3, 4, 8, 10, 11]:
			var look := basic.merged({"hair": hair}, true)
			var image := maker.render(look, turn)
			if turn == 4:
				image.flip_x()
			var width := image.get_region(Rect2i(0,34,20,1)).get_used_rect().size.x
			check(width >= 5, "long hair reaches waist in profile %d" % hair)
	for value in 256:
		var look := Maker.from_seed(value)
		check(not ((look.hat or look.ears) and look.clip), "random headwear spacing %d" % value)
		check(Maker.read_recipe(look) == look, "valid random colors %d" % value)


func check_ink(maker: Maker) -> void:
	var sample := Maker.new_recipe()
	for field in Maker.COLOR_FIELDS:
		sample[field] = "d96185"
	sample.left_eye = "49caec"
	sample.eye_shape = 1
	sample.locks = 3
	sample.ears = 1
	sample.pixels = {"front": {"0": "000000", "2": "29e6c1", "2207": "ffefdb", "312": "-"}, "side": {"1": "d96185"}}
	var code := Ink.to_code(sample)
	check(Maker.read_recipe(Ink.decode(code)) == sample, "complete OC code round trip")
	for invalid in ["", "MVOC1.", "MVOC2." + code, "MVOC1.----", "MVOC1.e30=", "MVOC1." + "e".repeat(Ink.MAX_CODE)]:
		check(Maker.read_recipe(Ink.decode(invalid)).is_empty(), "reject invalid code")
	for ink in [true, {"north": {}}, {"back": 9}, {"front": {"2208": "a1b2c3"}}, {"front": {"01": "-"}}, {"front": {"0": false}}, {"sit": {"-1": "-"}}]:
		check(Maker.read_recipe(sample.merged({"pixels": ink}, true)).is_empty(), "reject invalid ink")
	for rgb in ["+12345", "z123aa", "-1a2ff", "0x1234", "12345", "020202f", "#fffaa", true, -1]:
		check(Maker.read_recipe(sample.merged({"eyes": rgb}, true)).is_empty(), "reject invalid RGB")
	var pack := maker.generate(sample, "oc_sample", "南星")
	var front: Image = pack.images.front
	check(front.get_pixel(0, 0).to_html(false) != "000000" and front.get_pixel(47, 45).a == 0, "warm outlines and protected feet")
	check(front.get_pixel(2, 0).to_html(false) == "29e6c1" and pack.images.front_blink.get_pixel(2, 0) == front.get_pixel(2, 0), "shared ink on blink")
	check(front.get_pixel(19, 24).to_html(false) == sample.eyes and front.get_pixel(28, 24).to_html(false) == sample.left_eye, "independent eyes")
	var tinted := Ink.swap_color(sample, Color("d96185"), Color("819b3d"))
	check(tinted.pixels.side["1"] == "819b3d" and sample.pixels.side["1"] == "d96185", "palette swap preserves undo history")
	check(maker.render(tinted, 0).get_pixel(19, 24).to_html(false) == "819b3d", "palette swap across poses")
	check(Maker.read_recipe(Ink.decode(Ink.to_code(tinted))) == tinted, "palette mapping travels in code")
	var guarded := Maker.new_recipe()
	Ink.set_point(guarded, "front", str(22 * 48 + 19), "a120ad", "eye")
	var clean := Maker.new_recipe()
	check(maker.render(guarded, 0).get_pixel(19, 22) == Color("a120ad"), "iris detail on open eye")
	check(maker.render(guarded, 0, true).get_data() == maker.render(clean, 0, true).get_data(), "iris detail closes with eyes")
	guarded.bangs = 2
	clean.bangs = 2
	check(maker.render(guarded, 0).get_data() == maker.render(clean, 0).get_data(), "bangs hide iris detail")
	for bad in [true, {"front": []}, {"back": {"0": "face"}}, {"front": {"1075": "item"}}, {"front": {"1075": 7}}]:
		check(Maker.read_recipe(guarded.merged({"targets":bad}, true)).is_empty(), "reject invalid body mask")
	var wrong := Maker.new_recipe()
	wrong.styles = {"coat_school": {"pixels": {"side": {"20": "ffffff"}}, "targets": {"side": {"20": "face"}}}}
	check(Maker.read_recipe(wrong).is_empty(), "item mask cannot reference face")
	var traced := Maker.new_recipe().merged({"hair":4, "hat":2, "glasses":1, "clip":4, "bottom":2, "shoes":1}, true)
	for pose in Maker.POSES.size():
		for part in ["", "outfit", "bottom", "shoes", "hat", "glasses", "clip"]:
			var surface := Ink.Layer.new(part)
			var view := maker.render(traced, pose, false, surface)
			check(view.get_data() == maker.render(traced, pose).get_data(), "layer preview matches final")
			var valid := true
			for y in Ink.SIZE.y:
				for x in Ink.SIZE.x:
					var p := Vector2i(x,y)
					if surface.visible_at(p) and surface.painted.get_pixelv(p) != view.get_pixelv(p):
						valid = false
			check(valid, "visible layer color for %s in pose %d" % [part, pose])
	var whale := Wardrobe.equip(Maker.new_recipe(), "outfit", "dress_whale")
	var original := maker.render(whale, 0)
	whale.boots = "ecbf9b"
	var changed := maker.render(whale, 0)
	check(changed.get_pixel(20, 44) != original.get_pixel(20, 44) and changed.get_pixel(36, 38) == original.get_pixel(36, 38), "boot color excludes tail")
	# 验证 7 朝向 UGC 360° 柱面 UV 图案投影与分体持物手臂姿态
	var ugc_dress := Wardrobe.equip(Wardrobe.equip(Maker.new_recipe(), "outfit", "canvas_dress"), "hat", "canvas_cap")
	var plain_dress := ugc_dress.duplicate(true)
	var ugc_hex := "2".repeat(128) + "8".repeat(128)
	ugc_dress.styles["canvas_dress"] = {"ugc": {"kind": "s16", "px": ugc_hex}}
	ugc_dress.styles["canvas_cap"] = {"ugc": {"kind": "s16", "px": ugc_hex}}
	for p_i in Maker.POSES.size():
		var r_ugc := maker.render(ugc_dress, p_i)
		var r_pln := maker.render(plain_dress, p_i)
		check(r_ugc.get_data() != r_pln.get_data(), "UGC 360 UV pattern projects onto pose %d" % p_i)
	var parts_hold := Maker.build_character_parts(ugc_dress)
	for p_dir in range(6):
		var slot_h: String = Maker.POSES[p_dir]
		var idle_im := maker.render(ugc_dress, p_dir)
		var hold_im := Limbs.compose_standing_hold(parts_hold[slot_h], p_dir, false, Limbs.ArmMode.HOLD, 1)
		check(hold_im.get_data() != idle_im.get_data() and hold_im.get_used_rect().end.y == 46, "modular split-arm HOLD pose %s" % slot_h)


func check_wardrobe(maker: Maker) -> void:
	var base := Maker.new_recipe().merged({"hat": 1, "outfit": 2}, true)
	var original: Dictionary = Wardrobe.split(base).appearance
	check(not original.has("hat") and not original.has("outfit") and not original.has("styles") and not original.has("boots"), "wearables separate from OC")
	var bare := Maker.read_spec({"appearance": original})
	check(bare.hat == 0 and bare.outfit == 4 and Wardrobe.split(bare).wardrobe.equipped.is_empty(), "body works without equipment")
	check(Wardrobe.equip(base, "hat", "coat_school").is_empty(), "reject mixed slots")
	var dyed := Wardrobe.equip(base.merged({"hat_color": "a2455e"}, true), "hat", "")
	check(not Wardrobe.share(dyed, false).wardrobe.styles.has("beret_clover"), "unworn customizations stay local")
	var local := Wardrobe.try_on(dyed, Maker.new_recipe(), false)
	check(Wardrobe.equip(local, "hat", "beret_clover").hat_color == "a2455e", "local item survives import")
	for bad in [{"equipped": {"hat": "unknown"}}, {"styles": {"bad_item": {}}}, {"styles": {"coat_check": {"fabric": 1234}}}, {"styles": {"band_lace": {"pixels": {"back": {"-1": "dddddd"}}}}}]:
		var spec := Wardrobe.split(base)
		spec.wardrobe.merge(bad, true)
		check(Maker.read_spec(spec).is_empty(), "unknown equipment or invalid dye")
	for slot in Wardrobe.SLOTS:
		for id in Wardrobe.SLOTS[slot]:
			if id.is_empty():
				continue
			var look := Wardrobe.equip(bare, slot, id)
			for dye in Wardrobe.DYES[slot]:
				look[dye] = "a666bf" if dye != "trim" else 3
			look.styles[id] = {"pixels": {"front": {"1": "cc7d31"}, "sit": {"1": "cc7d31"}}}
			var pack := maker.generate(look, "oc_test", "小满")
			check(pack.spec.appearance == original and pack.spec.wardrobe.equipped[slot] == id, "body is stable with " + id)
			check(pack.images.front.get_pixel(1, 0).to_html(false) == "cc7d31", "item mark on " + id)
			var removed := Wardrobe.equip(look, slot, "")
			check(maker.render(removed, 0).get_pixel(1, 0).a == 0, "item mark removed with " + id)
			var recovered := Maker.read_spec(Ink.decode(Ink.to_code(Wardrobe.split(removed))))
			var worn := Wardrobe.equip(recovered, slot, id)
			check(worn == look, "re-equip exact style after serialization " + id)
			var rebuilt := maker.generate(worn, "oc_test", "小满")
			for pose in pack.images:
				check(pack.images[pose].get_data() == rebuilt.images[pose].get_data(), "item round trip %s %s" % [id, pose])
	for hair in Maker.HAIR.size():
		for hat in Wardrobe.SLOTS.hat:
			var recipe := Wardrobe.equip(Maker.new_recipe().merged({"hair": hair}, true), "hat", hat)
			var outfit := maker.generate(recipe, "oc_test", "小满")
			var result := ValleyCharacterValidator.validate_pack_images(outfit.spec, outfit.images)
			check(result.ok and result.warnings.is_empty(), "headwear %d %s" % [hair, hat])


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _click(control: Control) -> void:
	var point := control.get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = point
	root.push_input(motion, true)
	for pressed in [true, false]:
		var mouse := InputEventMouseButton.new()
		mouse.position = point
		mouse.button_index = MOUSE_BUTTON_LEFT
		mouse.pressed = pressed
		root.push_input(mouse, true)
	await _frames(2)


func _stroke(studio: Studio, start: Vector2i, end: Vector2i) -> void:
	var origin := studio._pixel_view.get_global_rect().position + Vector2.ONE * floorf(Studio.ZOOM * 0.5)
	for pressed in [true, false]:
		var point := origin + Vector2(start if pressed else end) * Studio.ZOOM
		var motion := InputEventMouseMotion.new()
		motion.position = point
		motion.button_mask = 0 if pressed else MOUSE_BUTTON_MASK_LEFT
		root.push_input(motion, true)
		var mouse := InputEventMouseButton.new()
		mouse.position = point
		mouse.button_index = MOUSE_BUTTON_LEFT
		mouse.pressed = pressed
		root.push_input(mouse, true)
	await _frames(2)


func check_ink_guards(studio: Studio) -> void:
	var start := studio.recipe.duplicate(true)
	var base := Maker.new_recipe().merged({"hair":4, "hair_color":"9d6c48", "hat":1, "hat_color":"9d6c48"}, true)
	studio._set_recipe(base)
	studio._select_layer("")
	studio._view_pose(0)
	studio._pick_color(Color("67fbd3"))
	var hat := Vector2i(24, 3)
	var free := Vector2i(0, 0)
	var shoe := Vector2i(20, 44)
	var steps := studio._previous.size()
	for p in [free, hat, shoe]:
		await _stroke(studio, p, p)
	studio._select_tool(4)
	await _stroke(studio, hat, hat)
	check(studio.recipe == base and studio._previous.size() == steps, "locked brush and swap ignore outside, other layers and covered hair")
	studio._select_layer("hat")
	await _stroke(studio, hat, hat)
	check(studio._frame.get_pixelv(hat) == Color("67fbd3") and studio.recipe.swaps.is_empty(), "change only selected layer, even at equal colors")
	studio._select_layer("shoes")
	studio._pick_color(Color("e593c1"))
	await _stroke(studio, shoe, shoe)
	check(studio._frame.get_pixelv(shoe) == Color("e593c1"), "paint existing sole on shoes")
	studio._select_layer("outfit")
	studio._view_pose(3)
	var collar := Vector2i(23, 31)
	studio._choose("hair", 3)
	await _stroke(studio, collar, collar)
	check(studio._frame.get_pixelv(collar) == Color("e593c1"), "garment ink between waves")
	studio._choose("hair", 4)
	check(studio._frame.get_pixelv(collar) != Color("e593c1"), "straight hair covers garment ink")
	studio._select_tool(2)
	await _stroke(studio, collar, collar)
	studio._choose("hair", 10)
	check(studio._frame.get_pixelv(collar) == Color("e593c1"), "covered ink survives eraser and reappears between ringlets")
	studio._choose("hair", 4)
	studio._select_layer("")
	studio._select_tool(0)
	var tip := Vector2i(16,33)
	await _stroke(studio, tip, tip)
	var stroke := studio.recipe.duplicate(true)
	check(studio._frame.get_pixelv(tip) == Color("e593c1"), "paint on back hair")
	studio._choose("hair", 6)
	check(studio._frame.get_pixelv(tip) != Color("e593c1"), "no floating hair mark after haircut")
	check(studio.recipe.pixels.get("back", {}).size() >= 1, "hidden marks preserved in recipe")
	studio._select_tool(2)
	await _stroke(studio, tip, tip)
	studio._select_tool(0)
	studio._choose("hair", 4)
	check(studio._frame.get_pixelv(tip) == Color("e593c1"), "long hair mark reappears")
	studio._randomize()
	check(studio.recipe.pixels == stroke.pixels and studio.recipe.styles.beret_clover.swaps == stroke.styles.beret_clover.swaps, "random preserves drawing and hat recolor")
	studio._undo()
	studio._clear_ink()
	check(studio.recipe.pixels.is_empty() and not studio.recipe.has("targets"), "clear removes bindings")
	studio._undo()
	check(studio.recipe == stroke and Maker.read_spec(Ink.decode(Ink.to_code(Wardrobe.share(stroke,false)))) == stroke, "bound ink undo and code round trip")
	studio._view_pose(6)
	var a := Vector2i(22,12)
	var b := Vector2i(24,12)
	await _stroke(studio, a, a)
	studio._view_pose(0)
	studio._pick_color(Color("de2917"))
	await _stroke(studio, a, b)
	var source := studio.recipe.duplicate(true)
	studio._sync_layer()
	studio._view_pose(6)
	check(studio._frame.get_pixelv(a) == Color("e593c1") and studio._frame.get_pixelv(b) == Color("de2917"), "sync protects destination drawing")
	studio._undo()
	check(studio.recipe == source, "sync is one undo step")
	var press := InputEventMouseButton.new()
	press.position = Vector2(24,15) * Studio.ZOOM
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	studio._paint_input(press)
	root.focus_exited.emit()
	check(not studio._drawing, "focus loss ends stroke")
	studio._undo()
	check(studio.recipe == source, "interrupted stroke can be undone")
	studio._toggle_shape()
	await _stroke(studio, free, free)
	check(studio._frame.get_pixelv(free) == Color("de2917"), "free brush can extend silhouette")
	var protected := studio.recipe.duplicate(true)
	await _stroke(studio, shoe, shoe)
	check(studio.recipe == protected, "free brush cannot add a foot to body layer")
	studio._view_pose(0)
	studio._select_layer("shoes")
	studio._select_tool(2)
	await _stroke(studio, shoe, shoe)
	check(studio.recipe == protected, "free eraser cannot cut out shoes")
	studio._toggle_shape()
	studio._set_recipe(start)
	studio._select_layer("hat")
	studio._view_pose(0)


func check_studio(studio: Studio) -> void:
	var picker: Button = studio.pickers.hair_color
	var before := studio.recipe.duplicate(true)
	await _click(picker)
	var palette := studio.palette
	check(palette.is_visible_in_tree() and studio.portrait.is_visible_in_tree(), "inline palette with live preview")
	check(palette.hex_input.text.to_lower() == Maker.swatch(before, "hair_color").to_html(false), "open at current tint")
	await _click(palette.hue)
	await _click(palette.plane)
	check(studio.recipe != before and studio.recipe.hair_color == palette.hex_input.text.to_lower(), "HSV updates recipe")
	await _click(palette.cancel)
	check(studio.recipe == before, "cancel restores previous tint")
	await _click(picker)
	for value in ["abc", "c9b97d", "#A4D9F0"]:
		palette.hex_input.text = value
		palette.hex_input.text_changed.emit(value)
		check(palette.done.disabled == (value == "abc"), "validate hex " + value)
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	root.push_input(esc, true)
	await _frames(3)
	check(studio.visible and not palette.is_visible_in_tree() and str(studio.recipe.hair_color) == "a4d9f0", "picker closes without losing draft")
	await _click(studio.undo)
	check(str(studio.recipe.hair_color) == "7", "one undo per color edit")
	await _click(studio.redo)
	check(str(studio.recipe.hair_color) == "a4d9f0", "redo RGB color")
	await _click(studio.tabs[3])
	await _click(studio.choices.hat[0])
	check(studio.recipe.hat == 0, "paint without headwear")
	await _click(studio.tabs[4])
	check(studio._pixel_view.visible and studio.walk.disabled and studio._frame.get_size() == Ink.SIZE, "ink canvas")
	await _click(studio._brush)
	check(not studio._pixel_view.visible, "palette blocks painting")
	palette._set_color(Color("ef569d"))
	await _click(palette.done)
	check(studio._pixel_view.visible and studio._brush_color == Color("ef569d"), "brush picks custom color")
	var origin := Vector2i(17, 10)
	await _stroke(studio, origin, Vector2i(21, 14))
	check(studio.recipe.pixels.get("front", {}).size() == 5 and not studio._drawing, "single interpolated stroke")
	await _click(studio.undo)
	check(studio.recipe.pixels.is_empty(), "undo entire stroke")
	await _click(studio.redo)
	check(studio._frame.get_pixelv(origin).to_html(false) == "ef569d", "redo stroke")
	await _click(studio._tools[2])
	await _stroke(studio, origin, origin)
	check(studio._shape_locked and studio._frame.get_pixelv(origin).a == 1 and studio.recipe.pixels.front.size() == 4, "locked eraser only removes ink")
	await _click(studio._lock_shape)
	await _stroke(studio, origin, origin)
	check(studio._frame.get_pixelv(origin).a == 0, "erase base art when unlocked")
	await _click(studio._tools[3])
	await _stroke(studio, origin, origin)
	check(studio._frame.get_pixelv(origin).a == 1 and studio.recipe.pixels.get("front", {}).size() == 4, "restore base art")
	await _click(studio._lock_shape)
	await _click(studio._tools[1])
	await _stroke(studio, origin, origin)
	check(studio._brush_color == studio._frame.get_pixelv(origin) and studio._tool == 0, "pick from canvas")
	await _click(studio._copy_pose)
	await _click(studio._views[6])
	check(studio.pose == 6 and studio.recipe.pixels.get("sit", {}).size() == 4, "sync standing to seated")
	await _click(studio._views[2])
	studio._toggle_mirror()
	studio._pick_color(Color("fce971"))
	await _stroke(studio, origin, origin)
	check(studio._frame.get_pixel(30, 10) == studio._frame.get_pixelv(origin) and studio.recipe.pixels.get("side", {}).size() == 2, "mirror brush")
	studio._toggle_mirror()
	await _click(studio._copy_pose)
	check(studio.recipe.pixels.get("side_left", {}).size() == 2, "sync side views")
	studio._pick_color(Color("c74255"))
	await _click(studio._tools[4])
	await _stroke(studio, origin, origin)
	check(studio.recipe.swaps.get("fce971") == "c74255", "replace matching pixels across views")
	await _click(studio._views[0])
	await _click(studio.tabs[3])
	await _click(studio.choices.hat[1])
	await _click(studio.choices.hat_color[5])
	await _click(studio.tabs[4])
	await _click(studio._ink_tabs.hat)
	var mark := Vector2i(24, 3)
	studio._pick_color(Color("67fbd3"))
	await _stroke(studio, mark, mark)
	check(studio._frame.get_pixelv(mark).to_html(false) == "67fbd3", "paint on beret")
	var body: Dictionary = Wardrobe.split(studio.recipe).appearance
	studio._unequip_all()
	check(studio._frame.get_pixelv(mark).to_html(false) != "67fbd3" and body == Wardrobe.split(studio.recipe).appearance, "unequip hides item mark, preserves OC")
	studio._choose("hat", 1)
	check(studio._frame.get_pixelv(mark).to_html(false) == "67fbd3" and studio.recipe.hat_color == 5, "re-equip restores beret and dye")
	await check_ink_guards(studio)
	studio._choose("outfit", 2)
	var last := studio.recipe.duplicate(true)
	studio._import_code("invalid")
	check(studio.recipe == last and not studio.message.text.is_empty(), "bad code leaves draft intact")
	studio._randomize()
	studio._import_code(Ink.to_code(Wardrobe.share(last, false)))
	check(Wardrobe.share(studio.recipe, false) == Wardrobe.share(last, false), "restore after import")
	var before_dress: Dictionary = Wardrobe.split(studio.recipe).wardrobe
	var other := Maker.new_recipe().merged({"hair": 3}, true)
	studio._import_code(Ink.to_code(Wardrobe.share(other, true)))
	var after_import := Wardrobe.split(studio.recipe)
	check(after_import.appearance == Wardrobe.split(other).appearance and after_import.wardrobe == before_dress, "body code keeps local wardrobe")
	studio._undo()


func _run() -> void:
	var game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	game.autonomy_director.set_enabled(false)
	var loader: ValleySceneLoader = game.scene_loader
	var reg := loader.character_registry
	var hud: ValleyPocketHud = game.pocket_hud
	var studio := hud.studio
	check_generator(reg)
	check(game.world_session.store == null, "test game isolated")
	var ids := reg.list_character_ids()
	var clover: ValleyResidentActor = game.rpc_daemon._find_resident("clover")
	var seat := clover.occupied_socket_uid
	var pos := clover.current_anchor_pos
	hud.set_resident_card_open(true, clover)
	await _frames(18)
	await _click(hud.btn_res_maker)
	check(hud.active_modal == "maker" and studio.visible and not studio.editing, "open studio from card")
	if not studio.visible:
		quit(1)
		return
	await _frames(18)
	check(studio.get_global_rect().encloses(studio.confirm.get_global_rect()), "confirm fits")
	var before := studio.recipe.duplicate()
	await _click(studio.choices.hair[1])
	check(studio.recipe.hair == 1, "click hair thumbnail")
	await _click(studio.undo)
	check(studio.recipe == before, "undo selection")
	var tile: Button = studio.choices.hair[3]
	var front_icon := tile.icon.get_image().get_data()
	studio._view_pose(3)
	var plain_icon := tile.icon.get_image().get_data()
	check(plain_icon != front_icon, "back hair gallery follows turn")
	var blue := before.merged({"hair": 3, "hair_color": "7899d1", "tips": "90c7df"}, true)
	studio._import_code(Ink.to_code(Wardrobe.share(blue, false)))
	check(studio.recipe == blue and studio.choices.dye[0].button_pressed, "custom RGB tips select dye mode on import")
	var dyed_icon := tile.icon.get_image().get_data()
	check(dyed_icon == studio.maker.back_hair_thumbnail(3, blue).get_image().get_data(), "gallery uses imported hair colors")
	studio._choose("dye", 1)
	check(tile.icon.get_image().get_data() != dyed_icon, "gallery follows dye placement")
	studio._reset()
	check(tile.icon.get_image().get_data() == plain_icon, "reset clears gallery dye")
	studio._view_pose(0)
	check(tile.icon.get_image().get_data() == front_icon, "restore front thumbnails after turn")
	studio._randomize()
	studio._reset()
	check(studio.recipe == before and studio.undo.disabled, "restore starting look")
	await _click(studio.walk)
	for i in 6:
		studio._turn(1)
		check(studio.pose == (i + 1) % 6 and studio._steps.size() == Stride.POSES, "walking orientation")
	await _click(studio.sit)
	check(not studio.walking and studio.pose == 6, "preview sit")
	studio.name_input.text = "  "
	await _click(studio.confirm)
	check(not studio.message.text.is_empty() and studio.visible, "blank name")
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = KEY_TAB
	root.push_input(key, true)
	check(not game.workbench.is_open and studio.visible, "Tab stays in editor")
	key.keycode = KEY_ESCAPE
	root.push_input(key, true)
	check(not studio.visible and hud.active_modal.is_empty() and reg.list_character_ids() == ids and clover.char_id == "clover", "cancel leaves world untouched")
	var slot := "maker_check_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	game.world_session.open_slot(slot)
	var store = game.world_session.store
	hud.open_modal("maker")
	await _frames(18)
	for field in Studio.HAIR_PARTS:
		await _click(studio._hair_tabs[field])
		var last: Button = studio.choices[field].back()
		check(last.is_visible_in_tree() and studio.pages[0].get_global_rect().encloses(last.get_global_rect()), "gallery fits " + field)
		await _click(last)
		check(studio.recipe[field] == Maker.OPTIONS[field].size() - 1, "last gallery tile " + field)
		await _click(studio.choices[field][0])
	await _click(studio._hair_tabs.locks)
	await _click(studio.choices.hair_color[7])
	await _click(studio.choices.locks[2])
	await check_studio(studio)
	studio.name_input.text = "青禾"
	var look := studio.recipe.duplicate()
	await _click(studio.confirm)
	var cid := hud.selected_resident_id
	check(cid.begins_with("oc_") and reg.is_builtin("clover") and reg.list_character_ids().size() == ids.size() + 1, "new id without overwriting preset")
	check(clover.char_id == cid and not seat.is_empty() and clover.occupied_socket_uid == seat and clover.current_anchor_pos == pos, "same resident and seat")
	check(str(look.hair_color) == "a4d9f0" and look.locks == 2 and Maker.read_spec(clover.character_spec) == look, "chosen colors and locks registered")
	check(hud._char_display_name(cid) == "青禾" and not DirAccess.dir_exists_absolute("user://characters/" + cid), "name and world-only scope")
	var tex := clover.tex_front.get_image().get_data()
	var saved: Dictionary = store.load_world()
	check(saved.ok and saved.world.character_packs.has(cid), "creation writes real world storage")
	if saved.ok:
		reg.reload_all()
		check(not reg.has_character(cid), "reload starts without world character")
		var session := Session.new()
		session.open_slot(slot)
		session.restore_dependencies(loader)
		check(session.load_error.is_empty() and reg.has_character(cid), "world re-registers character")
		check(reg.get_character_record(cid).images.front.get_data() == tex, "exact saved texture")
	hud.set_resident_card_open(true, clover)
	await _frames(12)
	check(hud.btn_res_dress.visible, "OC has wardrobe shortcut")
	await _click(hud.btn_res_dress)
	await _frames(12)
	check(studio.editing and studio.recipe == look and studio.name_input.text == "青禾" and studio.pages[2].visible, "resume wardrobe from disk")
	await _click(studio.choices.outfit[4])
	await _click(studio.tabs[3])
	await _click(studio.choices.hat[0])
	await _click(studio.confirm)
	var changed: Dictionary = store.load_world().world.character_packs[cid].spec
	check(changed.appearance == saved.world.character_packs[cid].spec.appearance and changed.wardrobe.equipped.is_empty(), "on-disk outfit change preserves body")
	check(clover.char_id == cid and clover.occupied_socket_uid == seat and clover.current_anchor_pos == pos, "dressing preserves seat and actor")
	hud.open_modal("maker")
	studio._choose("outfit", 2)
	studio._choose("hat", 1)
	check(studio.recipe == look, "wardrobe restores dyed and painted item")
	studio._choose("hair", 4)
	studio.name_input.text = "小禾"
	studio.confirm.pressed.emit()
	check(clover.char_id == cid and clover.tex_front.get_image().get_data() != tex and hud._char_display_name(cid) == "小禾", "in-place edit")
	hud.open_modal("maker")
	studio._choose("outfit", 3)
	studio.name_input.text = "海盐"
	studio.copy_button.pressed.emit()
	var copy := hud.selected_resident_id
	check(copy != cid and hud._char_display_name(copy) == "海盐" and hud._char_display_name(cid) == "小禾", "save as another partner")
	var reloaded: Dictionary = store.load_world()
	check(reloaded.ok and reloaded.world.character_packs.has(copy) and reloaded.world.character_packs[cid].spec.name == "小禾", "both reusable from disk")
	var pack := reg.export_character_for_bundle(copy)
	pack.spec.appearance = {"version": 999}
	var guest := reg.register_custom_from_b64_payload(pack.spec, pack.textures_b64, false, true)
	check(guest.ok and not guest.spec.has("appearance"), "unknown recipe retains portable art")
	reg.clear_guest_characters()
	var snapshot := FileAccess.get_sha256(store.get_save_path())
	var bundle := ValleyHomePackage.export_portable_home_bundle(loader, loader.catalog, {}, 1)
	check(bundle.embedded_residents.has(copy), "guest pack includes generated resident")
	hud.open_modal("maker")
	check(game.visit_home_bundle_dict(bundle).ok and not studio.visible, "scene switch closes draft")
	hud.set_resident_card_open(true)
	hud.open_modal("maker")
	studio.confirm.pressed.emit()
	check(not hud.btn_res_maker.visible and not hud.btn_res_dress.visible and not studio.visible and FileAccess.get_sha256(store.get_save_path()) == snapshot, "guest cannot edit local world")
	for path in [store.get_save_path(), store.get_backup_path()]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(store.get_base_dir())
	game.queue_free()
	await _frames(3)
	print("CHARACTER_MAKER checks=", checks, " failures=", failures)
	quit(1 if failures else 0)
