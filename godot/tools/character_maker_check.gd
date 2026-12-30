extends SceneTree
## Mai Valley Voxel Character System & Studio End-to-End Verification Suite.
## godot --headless --path godot --fixed-fps 30 -s tools/character_maker_check.gd -- --volatile-world

const Wardrobe = preload("res://scripts/valley_character_wardrobe.gd")
const Studio = preload("res://scripts/valley_character_studio.gd")
const Maker = preload("res://scripts/valley_character_maker.gd")
const StageCtrl = preload("res://scripts/voxel_character/voxel_studio_stage.gd")
const P = preload("res://scripts/voxel_character/voxel_patterns.gd")
const Book = preload("res://scripts/voxel_character/voxel_paint_book.gd")
const Rig = preload("res://scripts/voxel_character/voxel_actor_rig.gd")
const Bridge = preload("res://scripts/voxel_character/voxel_recipe_bridge.gd")
const Baker = preload("res://scripts/voxel_character/voxel_portrait_baker.gd")
const StudioThumbs = preload("res://scripts/isle/ui/isle_character_studio_thumbs.gd")

var failures := 0
var checks := 0


func _initialize() -> void:
	call_deferred("_run")


func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		print("FAIL ", message)
		failures += 1


func _frames(n: int) -> void:
	for _i in n:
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


func _count_pure_black(img: Image) -> int:
	var cnt := 0
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			if c.a > 0.5 and c.r8 == 0 and c.g8 == 0 and c.b8 == 0:
				cnt += 1
	return cnt


func _sha256_image(img: Image) -> String:
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	h.update(("%dx%d:" % [img.get_width(), img.get_height()]).to_utf8_buffer())
	h.update(img.get_data())
	return h.finish().hex_encode()


func _check_voxel_core(reg: ValleyCharacterRegistry) -> void:
	var maker := reg.character_maker()

	# 1. Default Maimai skin (#ffdbc0), widened lashes (4x2), no green clover on face, 6 ratios & 6 presets
	var def_book := Book.new()
	check(def_book.tone.to_html(false) == "ffdbc0", "default skin tone is #ffdbc0")
	var face_im: Image = def_book.images["face"]
	check(face_im.get_pixel(2, 8).to_html(false) == "422932" and face_im.get_pixel(5, 8).to_html(false) == "422932", "default face widened 4x2 lash")
	var has_green_clover := false
	for fy in range(11, 16):
		for fx in range(10, 16):
			var fc := face_im.get_pixel(fx, fy)
			if fc.a > 0.5 and fc.g > fc.r + 0.15 and fc.g > fc.b + 0.15:
				has_green_clover = true
	check(not has_green_clover, "no green clover baked on default face")
	check(P.RATIOS.size() == 6 and is_equal_approx(P.RATIOS[0], 1.0) and is_equal_approx(P.RATIOS[5], 1.25), "ratio range 1:1.00..1:1.25 (6 steps)")
	check(P.PRESETS.size() == 8, "8 character presets (Maimai + 7 reference characters incl. Whale Maid & Silver Rose)")
	check(P.OPTIONS["bangs"].size() >= 22 and P.OPTIONS["sides"].size() >= 18 and P.OPTIONS["rear"].size() >= 19 and P.OPTIONS["locks"].size() >= 21, "expanded modular hair options incl. 23 new 3D silhouettes")
	check(P.DYES.size() == 15, "expanded quick hair dyes to 15 curated swatches")
	var dyes_non_black := true
	for dh_i in range(P.DYES.size()):
		var dc := Color(String(P.DYES[dh_i]))
		if dc.r8 == 0 and dc.g8 == 0 and dc.b8 == 0:
			dyes_non_black = false
	check(dyes_non_black, "all 15 quick hair dyes respect non-pure-black floor")
	check(P.OPTIONS["top"].size() >= 23 and P.OPTIONS["bottom"].size() >= 15 and P.OPTIONS["shoes"].size() >= 13 and P.OPTIONS["hat"].size() >= 19 and P.OPTIONS["back"].size() >= 9, "expanded wardrobe + back layer counts incl. Whale Maid & Silver Rose")

	# 1b. Builtin whale / silver_rose + v3/v5->v6 legacy empty-slot migration
	var whale_book := Bridge.book_for_builtin("whale")
	check(int(whale_book.settings["top"]) == 18 and int(whale_book.settings["bottom"]) == 12 and int(whale_book.settings["hat"]) == 17 and int(whale_book.settings["back"]) == 8 and int(whale_book.settings["shoes"]) == 9 and int(whale_book.settings["locks"]) == 12, "builtin whale uses full Whale Maid voxel set")
	var rose_book := Bridge.book_for_builtin("silver_rose")
	check(int(rose_book.settings["bangs"]) == 14 and int(rose_book.settings["sides"]) == 11 and int(rose_book.settings["rear"]) == 12 and int(rose_book.settings["locks"]) == 13 and int(rose_book.settings["top"]) == 21 and int(rose_book.settings["bottom"]) == 13 and int(rose_book.settings["hat"]) == 18 and int(rose_book.settings["shoes"]) == 11 and int(rose_book.settings["back"]) == 0, "builtin silver_rose uses full Silver Rose Qipao voxel set")
	var v3_legacy := Book.new()
	check(v3_legacy.from_voxel_dict({"v": 3, "settings": {"bangs": 13, "sides": 10, "rear": 11, "top": 18, "bottom": 12, "shoes": 9}}), "v3 legacy empty-slot voxel dict parses cleanly")
	check(
		int(v3_legacy.settings["bangs"]) == (P.OPTIONS["bangs"] as Array).size() - 1
		and int(v3_legacy.settings["sides"]) == (P.OPTIONS["sides"] as Array).size() - 1
		and int(v3_legacy.settings["rear"]) == (P.OPTIONS["rear"] as Array).size() - 1
		and int(v3_legacy.settings["top"]) == int(P.Wardrobe.EMPTY["top"])
		and int(v3_legacy.settings["bottom"]) == int(P.Wardrobe.EMPTY["bottom"])
		and int(v3_legacy.settings["shoes"]) == int(P.Wardrobe.EMPTY["shoes"]),
		"v3 legacy empty indices migrate losslessly to current empty indices"
	)
	var v5_legacy := Book.new()
	check(v5_legacy.from_voxel_dict({"v": 5, "settings": {"bangs": 14, "sides": 11, "rear": 12, "top": 21, "bottom": 13, "shoes": 11}}), "v5 legacy empty-slot voxel dict parses cleanly")
	check(
		int(v5_legacy.settings["bangs"]) == (P.OPTIONS["bangs"] as Array).size() - 1
		and int(v5_legacy.settings["sides"]) == (P.OPTIONS["sides"] as Array).size() - 1
		and int(v5_legacy.settings["rear"]) == (P.OPTIONS["rear"] as Array).size() - 1
		and int(v5_legacy.settings["top"]) == int(P.Wardrobe.EMPTY["top"])
		and int(v5_legacy.settings["bottom"]) == int(P.Wardrobe.EMPTY["bottom"])
		and int(v5_legacy.settings["shoes"]) == int(P.Wardrobe.EMPTY["shoes"]),
		"v5 legacy empty indices migrate losslessly to current empty indices"
	)
	var v6_legacy := Book.new()
	check(v6_legacy.from_voxel_dict({"v": 6, "settings": {"bangs": 15, "sides": 12, "rear": 13, "top": 22, "bottom": 14, "shoes": 12}}), "v6 legacy empty-slot voxel dict parses cleanly")
	check(
		int(v6_legacy.settings["bangs"]) == (P.OPTIONS["bangs"] as Array).size() - 1
		and int(v6_legacy.settings["sides"]) == (P.OPTIONS["sides"] as Array).size() - 1
		and int(v6_legacy.settings["rear"]) == (P.OPTIONS["rear"] as Array).size() - 1
		and int(v6_legacy.settings["top"]) == int(P.Wardrobe.EMPTY["top"])
		and int(v6_legacy.settings["bottom"]) == int(P.Wardrobe.EMPTY["bottom"])
		and int(v6_legacy.settings["shoes"]) == int(P.Wardrobe.EMPTY["shoes"])
		and v6_legacy.glasses_id == "glasses_round",
		"v6 legacy empty indices & default glasses_id migrate losslessly to v8"
	)
	var v7_legacy := Book.new()
	check(v7_legacy.from_voxel_dict({"v": 7, "settings": {"bangs": 15, "sides": 12, "rear": 13, "top": 30, "bottom": 20, "shoes": 16}}), "v7 legacy empty-slot voxel dict parses cleanly")
	check(
		int(v7_legacy.settings["bangs"]) == (P.OPTIONS["bangs"] as Array).size() - 1
		and int(v7_legacy.settings["sides"]) == (P.OPTIONS["sides"] as Array).size() - 1
		and int(v7_legacy.settings["rear"]) == (P.OPTIONS["rear"] as Array).size() - 1
		and int(v7_legacy.settings["top"]) == int(P.Wardrobe.EMPTY["top"])
		and int(v7_legacy.settings["bottom"]) == int(P.Wardrobe.EMPTY["bottom"])
		and int(v7_legacy.settings["shoes"]) == int(P.Wardrobe.EMPTY["shoes"]),
		"v7 legacy empty hair/garment indices migrate losslessly to v9"
	)
	var v8_empty := Book.new()
	check(v8_empty.from_voxel_dict({"v": 8, "settings": {"bangs": 21, "sides": 17, "rear": 18, "top": 30, "bottom": 20, "shoes": 16}}), "v8 legacy empty-slot voxel dict parses cleanly")
	check(
		int(v8_empty.settings["bangs"]) == (P.OPTIONS["bangs"] as Array).size() - 1
		and int(v8_empty.settings["sides"]) == (P.OPTIONS["sides"] as Array).size() - 1
		and int(v8_empty.settings["rear"]) == (P.OPTIONS["rear"] as Array).size() - 1
		and int(v8_empty.settings["top"]) == 37
		and int(v8_empty.settings["top"]) == int(P.Wardrobe.EMPTY["top"])
		and int(v8_empty.settings["bottom"]) == int(P.Wardrobe.EMPTY["bottom"])
		and int(v8_empty.settings["shoes"]) == int(P.Wardrobe.EMPTY["shoes"]),
		"v8 empty top=30 migrates losslessly to v9 empty top=37"
	)
	var v8_ov_src := P.blank("top")
	var v8_chest_pt := P.rect("top", "衣身", 0).position + Vector2i(4, 4)
	v8_ov_src.set_pixelv(v8_chest_pt, Color("e55284"))
	var v8_ov_b64 := Marshalls.raw_to_base64(v8_ov_src.save_png_to_buffer())
	var v8_coat := Book.new()
	check(
		v8_coat.from_voxel_dict({
			"v": 8,
			"settings": {"top": 2, "hat": 2},
			"garment_ids": {"outfit": "canvas_coat", "hat": "canvas_cap"},
			"dyes": {"top": "678ac1", "hat": "d66a78"},
			"overlays": {"top": v8_ov_b64},
		}),
		"v8 shared-cut canvas_coat + canvas_cap dict parses cleanly"
	)
	check(
		int(v8_coat.settings["top"]) == 31
		and int(v8_coat.settings["hat"]) == 25
		and String(v8_coat.dyes.get("top", "")) == "678ac1"
		and String(v8_coat.dyes.get("hat", "")) == "d66a78"
		and (v8_coat.overlays["top"] as Image).get_pixelv(v8_chest_pt).to_html(false) == "e55284",
		"v8 -> v9 upgrades canvas_coat (2->31) & canvas_cap (2->25) while preserving dyes & painted overlays"
	)
	for up_case in [
		["canvas_tee", 19, 30], ["canvas_coat", 2, 31], ["canvas_dress", 4, 32],
		["coat_clover", 0, 33], ["coat_asya", 3, 34], ["coat_marina", 9, 35], ["dress_whale", 18, 36],
	]:
		var ub := Book.new()
		check(
			ub.from_voxel_dict({"v": 8, "settings": {"top": int(up_case[1])}, "garment_ids": {"outfit": String(up_case[0])}})
			and int(ub.settings["top"]) == int(up_case[2]),
			"v8 -> v9 upgrades %s (%d -> %d)" % [String(up_case[0]), int(up_case[1]), int(up_case[2])]
		)
	var v8_keep_hoodie := Book.new()
	check(
		v8_keep_hoodie.from_voxel_dict({"v": 8, "settings": {"top": 2}, "garment_ids": {"outfit": "hoodie_casual"}})
		and int(v8_keep_hoodie.settings["top"]) == 2,
		"v8 -> v9 preserves hoodie_casual on top=2 without false upgrade"
	)
	var v8_keep_custom_top := Book.new()
	check(
		v8_keep_custom_top.from_voxel_dict({"v": 8, "settings": {"top": 5}, "garment_ids": {"outfit": "canvas_coat"}})
		and int(v8_keep_custom_top.settings["top"]) == 5,
		"v8 -> v9 does not override manually switched top index when not matching old shared index"
	)

	# 1c. Verify all 23 new non-duplicate 3D hairstyle silhouettes render distinctly (StudioThumbs + Rig + crown-hat auto-hide)
	var new_hair_batches: Dictionary = {
		"bangs": [15, 16, 17, 18, 19, 20],
		"sides": [12, 13, 14, 15, 16],
		"rear": [13, 14, 15, 16, 17],
		"locks": [14, 15, 16, 17, 18, 19, 20],
	}
	var hair_test_dye := Color(String(P.DYES[9]))
	for h_slot in new_hair_batches.keys():
		var h_seen: Dictionary = {}
		var h_indices: Array = new_hair_batches[h_slot] as Array
		var h_ok := true
		var h_pb := 0
		for h_idx in h_indices:
			var th_tex := StudioThumbs._bake_hair_thumb_now(String(h_slot), int(h_idx), hair_test_dye)
			if th_tex == null:
				h_ok = false
				break
			var th_im := th_tex.get_image()
			if th_im == null or th_im.is_empty():
				h_ok = false
				break
			h_pb += _count_pure_black(th_im)
			var h_sig := th_im.get_data().hex_encode().md5_text()
			if h_seen.has(h_sig):
				h_ok = false
				break
			h_seen[h_sig] = int(h_idx)
		check(h_ok and h_seen.size() == h_indices.size() and h_pb == 0, "all %d new %s hairstyles render 100%% distinct 3D thumbnails with 0 pure-black px" % [h_indices.size(), String(h_slot)])

	var rig_crown := Rig.new()
	var b_crown := Book.new()
	b_crown.settings["hat"] = 0
	b_crown.settings["locks"] = 0
	b_crown.rebuild()
	rig_crown.setup(b_crown)
	var base_head_top := rig_crown.get_head_top_m()
	for crown_lock_idx in [14, 19, 20]:
		b_crown.settings["locks"] = crown_lock_idx
		b_crown.settings["hat"] = 0
		b_crown.rebuild()
		rig_crown.apply_book(b_crown)
		var tall_top := rig_crown.get_head_top_m()
		var had_visible_crown := false
		for ch_n in rig_crown.locks_rig.get_children():
			var nm := String(ch_n.name)
			if (nm.begins_with("TopBun") or nm.begins_with("Ahoge")) and (ch_n as Node3D).visible:
				had_visible_crown = true
		b_crown.settings["hat"] = 1
		rig_crown.apply_book(b_crown)
		var all_hidden_under_hat := true
		for ch_n in rig_crown.locks_rig.get_children():
			var nm := String(ch_n.name)
			if (nm.begins_with("TopBun") or nm.begins_with("Ahoge")) and (ch_n as Node3D).visible:
				all_hidden_under_hat = false
		check(tall_top > base_head_top + 0.05 and had_visible_crown and all_hidden_under_hat, "crown lock %d raises head_top_m and auto-hides cleanly under full-crown hat" % crown_lock_idx)
	rig_crown.free()

	# 2. Preset switching preserves custom face & skin
	def_book.begin()
	def_book.put("face", Vector2i(7, 13), Color("e85c74"))
	def_book.commit()
	def_book.recolor(true, Color("f4be95"))
	var face_before := (def_book.images["face"] as Image).get_data()
	var skin_before := (def_book.images["skin"] as Image).get_data()
	for pi in range(P.PRESETS.size()):
		def_book.apply_preset(pi)
		check((def_book.images["face"] as Image).get_data() == face_before, "preset %d preserves custom face" % pi)
		check((def_book.images["skin"] as Image).get_data() == skin_before, "preset %d preserves custom skin" % pi)
		var rec_p := Bridge.recipe_from_book(def_book)
		var clean_p := Maker.read_recipe(rec_p)
		check(not clean_p.is_empty() and clean_p.has("voxel"), "preset %d recipe valid & keeps voxel payload" % pi)
		var built := maker.generate(clean_p, "preset_vox_%d" % pi, String(P.PRESETS[pi]["name"]))
		var val := ValleyCharacterRegistry.validate_pack_images(built["spec"], built["images"], reg.catalog)
		check(val["ok"] and (val["warnings"] as Array).is_empty(), "preset %d pack validates clean %s %s" % [pi, val["errors"], val["warnings"]])
		for slot_k in (built["images"] as Dictionary).keys():
			var sim: Image = built["images"][slot_k]
			check(_count_pure_black(sim) == 0, "preset %d slot %s zero pure black" % [pi, slot_k])

	# 3. Garment overlay isolation: paint on top, erase restores base, PNG hair share isolates face/clothes
	var b_iso := Book.new()
	var base_px := (b_iso.images["top"] as Image).get_pixel(10, 10)
	b_iso.begin()
	b_iso.put("top", Vector2i(10, 10), Color("e55284"))
	b_iso.commit()
	check((b_iso.images["top"] as Image).get_pixel(10, 10).to_html(false) == "e55284", "overlay paint on garment")
	b_iso.begin()
	b_iso.put("top", Vector2i(10, 10), Color.TRANSPARENT)
	b_iso.commit()
	check((b_iso.images["top"] as Image).get_pixel(10, 10).to_rgba32() == base_px.to_rgba32(), "erasing garment overlay restores base texture")

	b_iso.style("bangs", 8)
	b_iso.recolor(false, Color("7484e6"))
	b_iso.begin()
	b_iso.put("hair", Vector2i(4, 3), Color("ffd866"))
	b_iso.commit()
	var hair_png := b_iso.export_layer("hair").save_png_to_buffer()
	var b_target := Book.new()
	b_target.style("top", 2)
	b_target.recolor(true, Color("dc9569"))
	var target_top_before := (b_target.images["top"] as Image).get_data()
	var target_skin_before := (b_target.images["skin"] as Image).get_data()
	check(b_target.load_layer(Book.decode(hair_png)) == "hair", "import shared hair PNG")
	check(int(b_target.settings["bangs"]) == 8 and (b_target.images["hair"] as Image).get_pixel(4, 3).to_html(false) == "ffd866", "shared hair keeps style & custom pixel")
	check((b_target.images["top"] as Image).get_data() == target_top_before and (b_target.images["skin"] as Image).get_data() == target_skin_before, "shared hair does not alter face/skin/clothes")

	# 4. Head-to-body ratio geometry scaling + pixel-perfect 1:1 grid invariants
	check(is_equal_approx(P.body_metrics(0)["body_h"], 8.0) and is_equal_approx(P.body_metrics(5)["body_h"], 10.5), "all 6 ratios sit on exact 0.5-voxel (1-game-px) heights")
	for ri_chk in range(6):
		var bh_px := float(P.body_metrics(ri_chk)["body_h"]) * 2.0
		check(is_equal_approx(bh_px, roundf(bh_px)), "ratio %d head height %.2fpx is exact integer game pixel" % [ri_chk, bh_px])
	var portrait_maimai := Baker.render_book_pose(Book.new(), 0, false)
	var eye_blue_cols: Array[int] = []
	for px_x in range(portrait_maimai.get_width()):
		var c_p := portrait_maimai.get_pixel(px_x, 24)
		if c_p.a > 0.5 and c_p.b > c_p.r + 0.15 and c_p.b > 0.55:
			eye_blue_cols.append(px_x)
	var found_eye_row := false
	for py_y in range(10, 36):
		var b_cols: Array[int] = []
		for px_x in range(portrait_maimai.get_width()):
			var c_p := portrait_maimai.get_pixel(px_x, py_y)
			if c_p.a > 0.5 and c_p.b > c_p.r + 0.15 and c_p.b > 0.55:
				b_cols.append(px_x)
		if b_cols.size() == 4 and (b_cols[1] - b_cols[0] == 1) and (b_cols[3] - b_cols[2] == 1) and (b_cols[2] - b_cols[1] == 5):
			found_eye_row = true
			break
	check(found_eye_row, "1:1 pixel-perfect portrait renders exact symmetric 2px + 4px-gap + 2px iris columns")

	var rig := Rig.new()
	rig.setup(b_target)
	rig.set_pixel_perfect_mode(true, -28.5)
	var h0 := rig.get_head_top_m()
	b_target.style("ratio", 5)
	rig.refresh("ratio")
	var h5 := rig.get_head_top_m()
	check(h5 > h0 + 0.25, "1:1.25 ratio taller than 1:1.00 (%.2fm > %.2fm)" % [h5, h0])
	rig.free()

	# 5. Recipe validation & JSON round-trip & malformed rejection
	var sample := Maker.from_seed(82)
	check(sample == Maker.from_seed(82) and sample != Maker.from_seed(83), "seed reproducibility")
	check(Maker.read_recipe(JSON.parse_string(JSON.stringify(sample))) == sample, "recipe JSON round trip")
	for raw in [null, [], {}, {"version": "1"}, sample.merged({"version": 3}, true), {"version": 2, "voxel": {"v": 99}}]:
		check(Maker.read_recipe(raw).is_empty(), "malformed recipe rejected")

	# 6. Isle onboarding studio fallback + strict non-overflow compact layout check
	var isle_st := Studio.new()
	root.add_child(isle_st)
	isle_st.begin_isle_player(null, {"version": 99}, "")
	check(not isle_st.recipe.is_empty() and isle_st.original_name == "麦麦" and isle_st.recipe.has("voxel"), "begin_isle_player safely falls back to voxel Maimai")
	for vp_sz in [Vector2(1320, 828), Vector2(660, 414), Vector2(540, 360)]:
		isle_st.adapt_to_viewport(vp_sz)
		var min_sz := isle_st.get_combined_minimum_size()
		var target_w := isle_st.offset_right - isle_st.offset_left
		var target_h := isle_st.offset_bottom - isle_st.offset_top
		check(target_w <= vp_sz.x and target_h <= vp_sz.y, "studio fits viewport %s" % str(vp_sz))
		check(min_sz.x <= target_w + 1.0 and min_sz.y <= target_h + 1.0, "studio style min_size %s fits within panel %s at %s" % [str(min_sz), str(Vector2(target_w, target_h)), str(vp_sz)])
		isle_st._set_right_mode(1)
		var min_paint := isle_st.get_combined_minimum_size()
		check(min_paint.x <= target_w + 1.0 and min_paint.y <= target_h + 1.0, "studio paint min_size %s fits within panel %s at %s" % [str(min_paint), str(Vector2(target_w, target_h)), str(vp_sz)])
		isle_st._set_right_mode(0)
		# Verify Hair tab 2x8 dye swatch grid (15 dyes + 1 custom) has zero overlap and stays inside panel
		isle_st._set_tab(1)
		isle_st._style_canvas.size = Vector2(maxf(200.0, target_w * 0.54), maxf(180.0, target_h - 90.0))
		isle_st._style_canvas._rebuild_items()
		var dye_rects: Array[Rect2] = []
		var dye_in_bounds := true
		for g_it in isle_st._style_canvas.items:
			var gk := String(g_it.get("kind", ""))
			if gk == "hair_dye" or gk == "hair_custom":
				var dr: Rect2 = g_it["rect"]
				dye_rects.append(dr)
				if dr.position.x < 0.0 or dr.position.y < 0.0 or dr.end.x > isle_st._style_canvas.size.x + 1.0 or dr.end.y > isle_st._style_canvas.size.y + 1.0:
					dye_in_bounds = false
		var dye_overlap := false
		for di_a in range(dye_rects.size()):
			for di_b in range(di_a + 1, dye_rects.size()):
				if dye_rects[di_a].intersects(dye_rects[di_b]):
					dye_overlap = true
		check(dye_rects.size() == P.DYES.size() + 1 and dye_in_bounds and not dye_overlap, "studio Hair tab 2x8 dye grid (%d swatches) has zero overlap/overflow at %s" % [dye_rects.size(), str(vp_sz)])
		isle_st._set_tab(0)
	isle_st.free()


func _check_p0_p1_regressions(reg: ValleyCharacterRegistry) -> void:
	var maker := reg.character_maker()
	var base_pack := maker.generate(Bridge.default_maimai_recipe(), "base_reg", "基线")
	var base_imgs: Dictionary = base_pack["images"] as Dictionary

	# S1-P0-38: Runtime scope (LRU 64, exempt from clear_guest_characters) vs Guest hard cap 12 (incl. proxy)
	reg.clear_guest_characters()
	for i in range(15):
		var sp_rt: Dictionary = (base_pack["spec"] as Dictionary).duplicate(true)
		sp_rt["id"] = "isle_npc_rt_%d" % i
		var res_rt := reg.register_custom_from_images(sp_rt, base_imgs, false, true, true, {}, "runtime")
		check(bool(res_rt.get("ok", false)) and String(res_rt.get("source", "")) == "runtime", "S1-P0-38 runtime NPC #%d registers without hitting 12 guest cap" % i)
	reg.clear_guest_characters()
	check(reg.has_character("isle_npc_rt_0") and reg.has_character("isle_npc_rt_14"), "S1-P0-38 clear_guest_characters preserves runtime NPCs")
	var lazy_r := reg.register_runtime_recipe(Bridge.default_maimai_recipe(), "isle_npc_lazy_0", "惰性居民")
	var lazy_rec := reg.get_character_record("isle_npc_lazy_0", false)
	check(bool(lazy_r.get("ok", false)) and not bool(lazy_rec.get("poses_baked", true)) and (lazy_rec["images"] as Dictionary).size() == 1, "S1-P0-38 runtime recipe registers lazily with front-only pose")
	reg.ensure_record_poses(lazy_rec)
	check(bool(lazy_rec.get("poses_baked", false)) and (lazy_rec["images"] as Dictionary).has("sit"), "S1-P0-38 ensure_record_poses bakes remaining poses on demand")
	for gi in range(ValleyCharacterRegistry.MAX_GUEST_CHARACTERS):
		var sp_g: Dictionary = (base_pack["spec"] as Dictionary).duplicate(true)
		sp_g["id"] = "guest_cap_%d" % gi
		check(bool(reg.register_custom_from_images(sp_g, base_imgs, false, true, true).get("ok", false)), "S1-P0-38 guest #%d within cap" % gi)
	var sp_over: Dictionary = (base_pack["spec"] as Dictionary).duplicate(true)
	sp_over["id"] = "guest_cap_overflow"
	check(not bool(reg.register_custom_from_images(sp_over, base_imgs, false, true, true).get("ok", false)), "S1-P0-38 13th guest rejected")
	var prox_over := reg.register_guest_proxy_character("guest_proxy_overflow")
	check(prox_over == reg.default_active_id and not reg.has_character("guest_proxy_overflow"), "S1-P0-38 guest proxy enforces MAX_GUEST_CHARACTERS=12")
	reg.clear_guest_characters()

	# S1-P0-39: PNG b64 pre-len + IHDR bomb check, voxel.inactive caps/format, stash skip transparent, Wardrobe.normalize_styles
	var oversized_b64 := "A".repeat(ValleyCharacterRegistry.MAX_PNG_B64_LEN + 4)
	var dec_big := ValleyCharacterRegistry.decode_images_from_b64_dict({"front": oversized_b64})
	check((dec_big["images"] as Dictionary).is_empty() and not (dec_big["decode_errors"] as Array).is_empty(), "S1-P0-39 rejects oversized base64 before base64_to_raw")
	var fake_ihdr := PackedByteArray([
		137, 80, 78, 71, 13, 10, 26, 10,
		0, 0, 0, 13, 73, 72, 68, 82,
		0, 0, 64, 0, 0, 0, 64, 0,
		8, 6, 0, 0, 0, 0, 0, 0, 0
	]) # 16384x16384 PNG bomb IHDR
	var dec_bomb := ValleyCharacterRegistry.decode_images_from_b64_dict({"front": Marshalls.raw_to_base64(fake_ihdr)})
	check((dec_bomb["images"] as Dictionary).is_empty() and not (dec_bomb["decode_errors"] as Array).is_empty(), "S1-P0-39 rejects 16384x16384 PNG IHDR bomb before load_png_from_buffer")

	var b_stash := Book.new()
	b_stash.apply_preset(1)
	check(b_stash.inactive.is_empty(), "S1-P0-39 stash() skips all-transparent overlays on apply_preset")
	var tiny_png := Marshalls.raw_to_base64(P.blank("top").save_png_to_buffer())
	var bad_inact_keys := {"v": Book.VERSION, "settings": {}, "inactive": {"evil_key": tiny_png}}
	check(not Bridge.is_valid_voxel_dict(bad_inact_keys), "S1-P0-39 is_valid_voxel_dict rejects invalid inactive key format")
	var over_inact: Dictionary = {}
	for ii in range(20):
		over_inact["top:%d" % ii] = tiny_png
	check(not Bridge.is_valid_voxel_dict({"v": Book.VERSION, "settings": {}, "inactive": over_inact}), "S1-P0-39 is_valid_voxel_dict rejects inactive.size() > 16")
	var b_cap := Book.new()
	check(b_cap.from_voxel_dict({"v": Book.VERSION, "settings": {}, "inactive": over_inact}) and b_cap.inactive.size() <= Book.MAX_INACTIVE, "S1-P0-39 from_voxel_dict caps inactive <= 16")
	var bad_styles := {"coat_post": {"boots": 2}, "shoes_boots": "corrupt"}
	check(not Wardrobe.normalize_styles(bad_styles, Maker.POSES, Maker.DYES.size()), "S1-P0-39 normalize_styles handles corrupt non-dict BASE_SHOES without crashing")
	var leg_styles := {"coat_post": {"boots": 2}}
	check(Wardrobe.normalize_styles(leg_styles, Maker.POSES, Maker.DYES.size()) and int((leg_styles.get(Wardrobe.BASE_SHOES, {}) as Dictionary).get("boots", -1)) == 2, "S1-P0-39 normalize_styles migrates legacy boots cleanly after key snapshot")

	# S1-P0-40: Studio picker hide() teardown, _visible_parts stride-6, VoxelStudioStage SubViewport framing
	var st_iso := Studio.new()
	root.add_child(st_iso)
	st_iso.begin_isle_player(maker, Bridge.default_maimai_recipe(), "主角")
	st_iso._open_custom_color("skin")
	st_iso._on_custom_color_live(Color("dc9569"))
	st_iso.hide() # Simulates external ESC close_character_studio()
	var partner_r := Bridge.default_maimai_recipe()
	st_iso.begin_isle_player(maker, partner_r, "搭档")
	var partner_tone_before := st_iso.book.tone.to_html(false)
	var partner_past_before := st_iso.book.past.size()
	st_iso._set_tab(1)
	check(st_iso.book.tone.to_html(false) == partner_tone_before and st_iso.book.past.size() == partner_past_before, "S1-P0-40 external hide() dismisses picker & prevents cross-character skin/undo corruption")
	st_iso._layer = "hat"
	var hat_parts := st_iso._visible_parts()
	check(hat_parts.size() >= 4 and "帽身" in hat_parts and "帽檐" in hat_parts and "帽顶" in hat_parts, "S1-P0-40 _visible_parts iterates full stride-6 faces for multi-part hats (%s)" % str(hat_parts))
	st_iso.free()

	var host_sv := SubViewport.new()
	host_sv.size = Vector2i(660, 414)
	root.add_child(host_sv)
	var st_vp := SubViewport.new()
	var st_cam := Camera3D.new()
	var st_rect := TextureRect.new()
	st_rect.size = Vector2(200.0, 260.0)
	host_sv.add_child(st_vp)
	st_vp.add_child(st_cam)
	host_sv.add_child(st_rect)
	var sc := StageCtrl.new()
	sc.prepare(st_vp, st_cam, st_rect)
	sc.frame(StageCtrl.PITCH, false, Vector3(0.0, 1.0, 0.0), 1.8)
	check(sc.step_px == 3 and st_vp.size.x <= 100 and st_vp.size.y <= 110 and sc.span.x > 0.7 and sc.span.y > 0.7, "S1-P0-40 VoxelStudioStage sizes tightly to host SubViewport (step=%d vp=%s span=%s)" % [sc.step_px, str(st_vp.size), str(sc.span)])
	host_sv.free()

	# S1-P0-41: Boutique garment & hat dyes preserved + skin preserved on top=0 + monotonic side hair
	for chk_g in [
		["top", 0], ["top", 18], ["top", 11], ["top", 21],
		["top", 30], ["top", 31], ["top", 32], ["top", 33], ["top", 34], ["top", 35], ["top", 36],
		["bottom", 0], ["bottom", 12], ["shoes", 0],
		["hat", 3], ["hat", 6], ["hat", 9], ["hat", 18], ["hat", 25],
	]:
		var g_lay: String = chk_g[0]
		var g_st: int = chk_g[1]
		var im_raw := P.garment(g_lay, g_st, "")
		var im_dyed := P.garment(g_lay, g_st, "678ac1")
		check(im_raw.get_data() != im_dyed.get_data() and _count_pure_black(im_raw) == 0 and _count_pure_black(im_dyed) == 0, "S1-P0-41 paid dye visibly tints %s style %d with 0 pure-black px" % [g_lay, g_st])
	var top0_raw := P.garment("top", 0, "")
	var top0_dyed := P.garment("top", 0, "678ac1")
	var tf0 := P.rect("top", "衣身", 0)
	check(top0_raw.get_pixel(tf0.position.x + 4, tf0.position.y + 7).to_rgba32() == top0_dyed.get_pixel(tf0.position.x + 4, tf0.position.y + 7).to_rgba32(), "S1-P0-41 top=0 preserves midriff skin pixel while dyeing jacket")
	var hair_long := P.blank("hair")
	P.hair_area(hair_long, "侧发", 6, Color("84503c"))
	var lum_mid := hair_long.get_pixel(18, 10).get_luminance()
	var lum_low := hair_long.get_pixel(18, 17).get_luminance()
	var lum_tip := hair_long.get_pixel(18, 21).get_luminance()
	check(lum_mid >= lum_low - 0.01 and lum_low >= lum_tip - 0.01, "S1-P0-41 long side hair shading is monotonic top-to-bottom (%.3f >= %.3f >= %.3f)" % [lum_mid, lum_low, lum_tip])

	# S1-P1-30: flood() visited bitmap on overlay erase, braid tie parented under pivot, is_fx excluded in reindex, canvas_tee & 2nd eye recolor
	var b_fl := Book.new()
	b_fl.put("top", Vector2i(10, 10), Color("e55284"))
	b_fl.flood("top", P.rect("top", "衣身", 0), Vector2i(10, 10), Color.TRANSPARENT)
	check(true, "S1-P1-30 flood() with transparent dest on overlay terminates cleanly")

	var b_canvas := Book.new()
	var r_canvas := Bridge.recipe_from_book(b_canvas)
	r_canvas["outfit"] = Wardrobe.SLOTS["outfit"].find("canvas_tee")
	r_canvas["hat"] = Wardrobe.SLOTS["hat"].find("canvas_cap")
	r_canvas["fabric"] = 6
	var b_from_c := Bridge.book_from_recipe(r_canvas)
	var r_round := Bridge.recipe_from_book(b_from_c)
	check(Wardrobe.item(r_round, "outfit") == "canvas_tee" and Wardrobe.item(r_round, "hat") == "canvas_cap" and int(r_round.get("fabric", 0)) == 6, "S1-P1-30 recipe_from_book preserves explicit canvas_tee/canvas_cap & dyes")
	var f_iris := P.faces()
	Bridge._tint_face_irises(f_iris, "da9a2e", "da9a2e")
	var iris_1 := f_iris.get_pixel(4, 10).to_rgba32()
	Bridge._tint_face_irises(f_iris, "5e9d89", "5e9d89")
	var iris_2 := f_iris.get_pixel(4, 10).to_rgba32()
	check(iris_1 != iris_2, "S1-P1-30 second consecutive _tint_face_irises updates iris color")

	var rig_fx := Rig.new()
	root.add_child(rig_fx)
	var b_braid := Book.new()
	b_braid.settings["locks"] = 3
	b_braid.rebuild()
	rig_fx.setup(b_braid)
	var bpiv := rig_fx.locks_rig.get_node_or_null("BraidPivot")
	check(bpiv != null and bpiv.get_node_or_null("BraidTie") != null, "S1-P1-30 BraidTie is parented inside BraidPivot")
	rig_fx.apply_pet_presentation("crying", 1.0, 0.5)
	rig_fx.apply_pet_presentation("", 0.0, 0.5)
	rig_fx.reindex()
	var tears_hidden := true
	for t_m in rig_fx._pet_tears:
		if t_m.visible or t_m in rig_fx.surfaces:
			tears_hidden = false
	check(tears_hidden and not rig_fx._pet_tears.is_empty(), "S1-P1-30 reindex() excludes is_fx tear nodes and keeps them hidden")
	var tex_open_ref: ImageTexture = rig_fx._skin_tex_open
	var tex_closed_ref: ImageTexture = rig_fx._skin_tex_closed
	rig_fx.set_blink(true)
	check(rig_fx.maps["skin"] == tex_closed_ref, "S1-P1-30 set_blink(true) swaps to prebaked closed texture in O(1)")
	rig_fx.set_blink(false)
	check(rig_fx.maps["skin"] == tex_open_ref, "S1-P1-30 set_blink(false) swaps back to prebaked open texture in O(1)")
	rig_fx.free()


func _run() -> void:
	var reg := ValleyCharacterRegistry.new()
	var maker := reg.character_maker()

	_check_voxel_core(reg)
	_check_p0_p1_regressions(reg)

	var ids := reg.list_character_ids()
	var studio := Studio.new()
	root.add_child(studio)
	studio.begin(reg, "clover")
	await _frames(4)
	check(studio.visible and not studio.editing, "open voxel studio cleanly for builtin")
	check(studio.get_global_rect().encloses(studio.confirm.get_global_rect()), "confirm button fits inside studio")

	# Test blank name rejection
	studio.name_input.text = "   "
	await _click(studio.confirm)
	check(not studio.message.text.is_empty() and studio.visible, "blank name rejected cleanly")

	# Cancel hides cleanly without mutating registry
	studio._on_cancel()
	await _frames(2)
	check(not studio.visible and reg.list_character_ids() == ids, "cancel leaves registry untouched")

	# Apply Starcat preset + ratio 1:1.20 + custom face dot + undo/redo + bundle round-trip
	studio.begin(reg, "clover")
	await _frames(2)
	studio._apply_preset(1)
	studio._select_style(4, "ratio")
	check(int(studio.book.settings["top"]) == 11 and int(studio.book.settings["back"]) == 1 and int(studio.book.settings["ratio"]) == 4, "studio preset + ratio updates book & rig")
	studio._history(false)
	check(int(studio.book.settings["ratio"]) == 3, "studio undo restores previous ratio")
	studio._history(true)
	check(int(studio.book.settings["ratio"]) == 4, "studio redo reapplies ratio")

	# Head-to-body slider: a whole drag is one undo step; cancel and drag-back leave no history.
	var past_r: int = studio.book.past.size()
	studio._begin_ratio_drag()
	for ri in [5, 2, 0, 1]:
		studio._preview_ratio(ri)
	studio._end_ratio_drag()
	check(int(studio.book.settings["ratio"]) == 1 and studio.book.past.size() == past_r + 1, "ratio slider drag commits exactly one undo step")
	studio._history(false)
	check(int(studio.book.settings["ratio"]) == 4, "undo after ratio slider drag restores the pre-drag ratio")
	past_r = studio.book.past.size()
	studio._begin_ratio_drag()
	studio._preview_ratio(0)
	studio._end_ratio_drag(true)
	check(int(studio.book.settings["ratio"]) == 4 and studio.book.past.size() == past_r, "cancelled ratio drag restores ratio without history")
	studio._begin_ratio_drag()
	studio._preview_ratio(2)
	studio._preview_ratio(4)
	studio._end_ratio_drag()
	check(int(studio.book.settings["ratio"]) == 4 and studio.book.past.size() == past_r, "ratio drag back to the start leaves no history")

	studio.book.begin()
	studio.book.put("face", Vector2i(7, 13), Color("ff6688"))
	studio.book.commit()
	studio.actor.repaint("face", "睁眼")
	studio._sync_recipe_from_book()

	var applied_payload: Array = []
	studio.applied.connect(func(r_out: Dictionary, disp_out: String, copy_out: bool) -> void:
		applied_payload.assign([r_out, disp_out, copy_out])
	)
	studio.name_input.text = "星猫小满"
	await _click(studio.confirm)
	await _frames(2)
	check(applied_payload.size() == 3 and String(applied_payload[1]) == "星猫小满", "studio confirm emits applied recipe & name")

	if applied_payload.size() == 3:
		var cid := "oc_starcat_check"
		var built_oc := maker.generate(applied_payload[0] as Dictionary, cid, String(applied_payload[1]))
		var reg_oc := reg.register_custom_from_images(built_oc["spec"] as Dictionary, built_oc["images"] as Dictionary, false, false, false)
		check(bool(reg_oc.get("ok", false)) and reg.is_builtin("clover") and reg.list_character_ids().size() == ids.size() + 1, "new voxel OC registered without overwriting builtin")
		var exported := reg.export_character_for_bundle(cid)
		var tex := ((reg.get_character_record(cid, false)["images"]["front"]) as Image).get_data()
		reg.reload_all()
		check(not reg.has_character(cid), "reload starts clean")
		var re_reg := reg.register_custom_from_b64_payload(exported["spec"] as Dictionary, exported["textures_b64"] as Dictionary, false, false, true)
		check(bool(re_reg.get("ok", false)) and reg.has_character(cid), "b64 bundle round-trip re-registers voxel OC cleanly")
		check((reg.get_character_record(cid, false)["images"]["front"] as Image).get_data() == tex, "cold reload reproduces exact portrait texture")
		var reloaded_book := Bridge.book_from_record(reg.get_character_record(cid, false))
		check(int(reloaded_book.settings["ratio"]) == 4 and (reloaded_book.images["face"] as Image).get_pixel(7, 13).to_html(false) == "ff6688", "cold reload restores voxel ratio & hand-painted face")
	studio.free()

	# Voxel adaptation checks: explicit empty unequip, distinct garments/clips, v4->v5 migration,
	# IsleDesignModal voxel preview + layout, smooth 3D turnaround, bed lying & sofa sit-reading!
	var ClosetScript = preload("res://scripts/isle/player/isle_closet.gd")
	var DesignModalScript = preload("res://scripts/isle/ui/isle_design_modal.gd")
	var OnboardScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")

	check(int(Bridge.OUTFIT_ID_TO_TOP.get("coat_school", -1)) == 0, "default coat_school maps to top=0")
	check(P.PRESETS.size() >= 7, "7th Whale Maid preset preserved")

	# 1. Explicit empty slot unequip (including custom studio recipe & signature set extras)
	var b_full := Book.new()
	b_full.settings["bottom"] = 1
	b_full.settings["back"] = 1
	b_full.rebuild()
	var r_full := Bridge.recipe_from_book(b_full)
	var cl_emp = ClosetScript.new()
	cl_emp.bootstrap_from_recipe(r_full)
	cl_emp.equip_garment("bottom", "")
	cl_emp.equip_garment("back", "")
	var b_emp := Bridge.book_from_recipe(cl_emp.apply_to_recipe(r_full))
	check(int(b_emp.settings.get("bottom", -1)) == P.Wardrobe.EMPTY["bottom"], "explicit empty bottom clears studio pants")
	check(int(b_emp.settings.get("back", -1)) == 0, "explicit empty back clears studio backpack")
	var cl_sc = ClosetScript.new()
	cl_sc.bootstrap_from_recipe(OnboardScript.get_preset_base_recipe())
	cl_sc.grant_garment("dress_starcat", 0)
	cl_sc.equip_garment("outfit", "dress_starcat", 0)
	cl_sc.equip_garment("back", "")
	var b_sc_noback := Bridge.book_from_recipe(cl_sc.apply_to_recipe(OnboardScript.get_preset_base_recipe()))
	check(int(b_sc_noback.settings.get("back", -1)) == 0, "explicit empty back overrides outfit signature back extra")

	# 2. Distinct shop garments, shoes_rain, all 5 hair clips & clip dyeing
	var base_st := OnboardScript.get_preset_base_recipe()
	var render_pair := func(slot_k: String, gid: String, dye: int = 0) -> PackedByteArray:
		var cl_p = ClosetScript.new()
		cl_p.bootstrap_from_recipe(base_st)
		cl_p.equip_garment("hat", "")
		cl_p.grant_garment(gid, dye)
		cl_p.equip_garment(slot_k, gid, dye)
		return Baker.render_recipe_pose(cl_p.apply_to_recipe(base_st), 0, false).get_data()
	check(render_pair.call("outfit", "base_daily") != render_pair.call("outfit", "tee_stripe"), "base_daily and tee_stripe render distinctly")
	check(render_pair.call("outfit", "coat_post") != render_pair.call("outfit", "coat_check"), "coat_post and coat_check render distinctly")
	check(render_pair.call("outfit", "dress_sundress") != render_pair.call("outfit", "dress_whale"), "dress_sundress and dress_whale render distinctly")
	check(render_pair.call("shoes", "shoes_mid_boots") != render_pair.call("shoes", "shoes_rain"), "shoes_mid_boots and shoes_rain render distinctly")
	var clip_imgs: Dictionary = {}
	for cid_p in ["pin_daisy", "pin_bow", "pin_leaf", "pin_star", "pin_clover"]:
		clip_imgs[cid_p] = render_pair.call("clip", cid_p, 0)
	check(clip_imgs["pin_daisy"] != clip_imgs["pin_bow"] and clip_imgs["pin_bow"] != clip_imgs["pin_leaf"] and clip_imgs["pin_leaf"] != clip_imgs["pin_star"] and clip_imgs["pin_star"] != clip_imgs["pin_clover"], "all 5 hair clips render with distinct geometry/colors")
	check(render_pair.call("clip", "pin_bow", 0) != render_pair.call("clip", "pin_bow", 4), "hair clip dyeing visibly changes rendered clip")
	var cl_noclip = ClosetScript.new()
	cl_noclip.bootstrap_from_recipe(base_st)
	cl_noclip.equip_garment("clip", "")
	check(int(Bridge.book_from_recipe(cl_noclip.apply_to_recipe(base_st)).settings.get("pin", -1)) == 0, "empty clip maps to pin=0")

	# 2b. Verify all 31 new non-duplicate 3D silhouettes render distinctly (incl. 4 distinct glasses styles & custom UGC pattern projection!)
	var new_slot_batches: Dictionary = {
		"outfit": ["top_poncho", "dress_overalls", "top_scarf_knit", "top_haori", "top_apron_shirt", "top_cropped_jacket", "top_off_shoulder", "top_asymmetric"],
		"bottom": ["pants_cargo", "pants_flare", "pants_pumpkin", "pants_skort", "skirt_mermaid", "skirt_highlow"],
		"hat": ["hat_bucket", "hat_headphones", "hat_aviator", "hat_bunny_floppy", "hat_bamboo_cone", "hat_crown"],
		"shoes": ["shoes_geta", "shoes_snow_boots", "shoes_slippers", "shoes_lace_sandals"],
		"back": ["back_satchel", "back_windup_key", "back_guitar", "back_bunny_tail"],
		"glasses": ["glasses_round", "glasses_sunglasses", "glasses_half_rim", "glasses_monocle"],
	}
	for sl_k in new_slot_batches.keys():
		var seen_hashes: Dictionary = {}
		var batch_ids: Array = new_slot_batches[sl_k] as Array
		var unique_ok := true
		for gid_n in batch_ids:
			var icon_im: Image = Baker.render_garment_icon(String(gid_n), String(sl_k), 0)
			if icon_im == null or icon_im.is_empty():
				unique_ok = false
				break
			var h_key := icon_im.get_data().hex_encode().md5_text()
			if seen_hashes.has(h_key):
				unique_ok = false
				break
			seen_hashes[h_key] = gid_n
		check(unique_ok and seen_hashes.size() == batch_ids.size(), "all %d %s silhouettes render cleanly with 100%% distinct 3D pixels" % [batch_ids.size(), String(sl_k)])
	var ugc_book := Book.new()
	ugc_book.settings["top"] = Bridge.OUTFIT_ID_TO_TOP["top_poncho"]
	ugc_book.rebuild("top")
	var pre_ugc := (ugc_book.images["top"] as Image).get_data()
	var ugc_px := ""
	for _ui in range(256):
		ugc_px += "5"
	var ugc_pal := preload("res://scripts/isle/facilities/isle_town_hall.gd").FLAG_PALETTE_HEX
	ugc_book.apply_ugc_design("top", {"kind": "s16", "px": ugc_px}, ugc_pal)
	check((ugc_book.images["top"] as Image).get_data() != pre_ugc, "custom UGC pattern projects cleanly onto new 3D poncho silhouette")
	for c_pair in [["top", "canvas_tee", 30], ["top", "canvas_coat", 31], ["top", "canvas_dress", 32], ["hat", "canvas_cap", 25]]:
		var c_lay: String = c_pair[0]
		var c_gid: String = c_pair[1]
		var c_idx: int = int(c_pair[2])
		var cb := Book.new()
		cb.settings[c_lay] = c_idx
		cb.rebuild(c_lay)
		var pre_c := (cb.images[c_lay] as Image).get_data()
		cb.apply_ugc_design(c_lay, {"kind": "s16", "px": ugc_px}, ugc_pal)
		check((cb.images[c_lay] as Image).get_data() != pre_c and _count_pure_black(cb.images[c_lay] as Image) == 0, "custom UGC pattern projects cleanly onto %s (%s=%d) with 0 pure-black px" % [c_gid, c_lay, c_idx])

	# 2c. Hard gate: 100% injective clothing_m5.json -> 3D voxel index mapping & 100% distinct SHA-256 thumbnails + 0 pure-black px
	check(32 in P.FULL_DRESS_TOPS and 25 in P.FULL_CROWN_HATS and P.Wardrobe.EMPTY["top"] == 37 and Bridge.TOP_TO_OUTFIT_ID.size() == 38 and Bridge.HAT_TO_ID.size() == 26, "canvas_dress in FULL_DRESS_TOPS, canvas_cap in FULL_CROWN_HATS, and canonical bridge tables aligned")
	var cm5_parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://assets/isle_data/clothing_m5.json"))
	check(cm5_parsed is Dictionary and (cm5_parsed as Dictionary).get("garments") is Array, "clothing_m5.json loads cleanly for injective garment gate")
	if cm5_parsed is Dictionary:
		var cm5_garments: Array = (cm5_parsed as Dictionary).get("garments", []) as Array
		var voxel_maps_by_slot: Dictionary = {
			"outfit": Bridge.OUTFIT_ID_TO_TOP,
			"bottom": Bridge.BOTTOM_ID_TO_VOXEL,
			"shoes": Bridge.SHOES_ID_TO_VOXEL,
			"hat": Bridge.HAT_ID_TO_VOXEL,
			"back": Bridge.BACK_ID_TO_VOXEL,
		}
		var seen_voxel_by_slot: Dictionary = {}
		var seen_studio_sha_by_slot: Dictionary = {}
		var seen_baker_sha_by_slot: Dictionary = {}
		var voxel_collisions: Array[String] = []
		var studio_collisions: Array[String] = []
		var baker_collisions: Array[String] = []
		var total_pb_studio := 0
		var total_pb_baker := 0
		var modeled_count := 0
		for gv in cm5_garments:
			var g: Dictionary = gv as Dictionary
			var gid := String(g.get("id", ""))
			var slot := String(g.get("slot", ""))
			var mid := String(g.get("maker_id", gid))
			if voxel_maps_by_slot.has(slot):
				var vmap: Dictionary = voxel_maps_by_slot[slot] as Dictionary
				var vidx := int(vmap.get(gid, vmap.get(mid, -1)))
				if vidx < 0:
					voxel_collisions.append("%s:%s missing voxel index" % [slot, gid])
				else:
					if not seen_voxel_by_slot.has(slot):
						seen_voxel_by_slot[slot] = {}
					var smap: Dictionary = seen_voxel_by_slot[slot] as Dictionary
					if smap.has(vidx):
						voxel_collisions.append("%s:%s collides with %s on idx=%d" % [slot, gid, String(smap[vidx]), vidx])
					else:
						smap[vidx] = gid
			if gid == "shoes_barefoot":
				continue
			modeled_count += 1
			var st_tex := StudioThumbs.get_garment_thumb(slot, gid, 0)
			if st_tex == null or st_tex.get_image() == null or st_tex.get_image().is_empty():
				studio_collisions.append("%s:%s null studio thumb" % [slot, gid])
			else:
				var st_im := st_tex.get_image()
				total_pb_studio += _count_pure_black(st_im)
				var st_sha := _sha256_image(st_im)
				if not seen_studio_sha_by_slot.has(slot):
					seen_studio_sha_by_slot[slot] = {}
				var sh_map: Dictionary = seen_studio_sha_by_slot[slot] as Dictionary
				if sh_map.has(st_sha):
					studio_collisions.append("%s:%s matches %s studio thumb sha=%s" % [slot, gid, String(sh_map[st_sha]), st_sha.substr(0, 12)])
				else:
					sh_map[st_sha] = gid
			var bk_im := Baker.render_garment_icon(gid, slot, 0)
			if bk_im == null or bk_im.is_empty():
				baker_collisions.append("%s:%s null baker icon" % [slot, gid])
			else:
				total_pb_baker += _count_pure_black(bk_im)
				var bk_sha := _sha256_image(bk_im)
				if not seen_baker_sha_by_slot.has(slot):
					seen_baker_sha_by_slot[slot] = {}
				var bh_map: Dictionary = seen_baker_sha_by_slot[slot] as Dictionary
				if bh_map.has(bk_sha):
					baker_collisions.append("%s:%s matches %s baker icon sha=%s" % [slot, gid, String(bh_map[bk_sha]), bk_sha.substr(0, 12)])
				else:
					bh_map[bk_sha] = gid
		check(voxel_collisions.is_empty(), "clothing_m5.json 100%% injective slot->voxel mapping (0 collisions): %s" % str(voxel_collisions))
		check(studio_collisions.is_empty() and total_pb_studio == 0 and modeled_count == 119, "all %d modeled garments have 100%% distinct StudioThumbs SHA-256 hashes & 0 pure-black px (pb=%d): %s" % [modeled_count, total_pb_studio, str(studio_collisions)])
		check(baker_collisions.is_empty() and total_pb_baker == 0, "all %d modeled garments have 100%% distinct VoxelPortraitBaker SHA-256 hashes & 0 pure-black px (pb=%d): %s" % [modeled_count, total_pb_baker, str(baker_collisions)])

	# 3. v4 -> v5 legacy empty-slot migration
	var v4_book := Book.new()
	v4_book.from_voxel_dict({"v": 4, "settings": {"top": 19, "shoes": 10, "bottom": 13, "hat": 0, "back": 0}})
	check(int(v4_book.settings.get("top", -1)) == P.Wardrobe.EMPTY["top"] and int(v4_book.settings.get("shoes", -1)) == P.Wardrobe.EMPTY["shoes"], "v4 empty top/shoes migrate cleanly to v5 empty indices")

	# 4. IsleDesignModal voxel preview respects ratio & zero overflow at desktop + 2x pixel UI
	var dm = DesignModalScript.new()
	root.add_child(dm)
	dm._active_pixels.resize(256)
	dm._active_pixels.fill(2)
	var b_r0 := Book.new(); b_r0.settings["ratio"] = 0; b_r0.rebuild()
	var b_r5 := Book.new(); b_r5.settings["ratio"] = 5; b_r5.rebuild()
	dm._base_recipe = Bridge.recipe_from_book(b_r0)
	dm._mannequin_dirty = true
	dm._rebuild_mannequin_if_needed()
	var dm_px0: PackedByteArray = dm._mannequin_tex.get_image().get_data() if dm._mannequin_tex != null else PackedByteArray()
	var dm_2d_cnt: int = dm._mannequin_parts.size()
	dm._base_recipe = Bridge.recipe_from_book(b_r5)
	dm._mannequin_dirty = true
	dm._rebuild_mannequin_if_needed()
	var dm_px5: PackedByteArray = dm._mannequin_tex.get_image().get_data() if dm._mannequin_tex != null else PackedByteArray()
	check(dm_2d_cnt == 0 and not dm_px0.is_empty() and dm_px0 != dm_px5, "IsleDesignModal uses 3D voxel preview and respects head-to-body ratio")
	dm.set_anchors_preset(Control.PRESET_TOP_LEFT)
	dm.size = Vector2(660.0, 414.0)
	var dm_aud: Dictionary = dm.get_layout_audit()
	check(dm._mannequin_rect.has_area() and int(dm_aud.get("overflow", 1)) == 0 and int(dm_aud.get("internal_overlaps", 1)) == 0, "IsleDesignModal shows 3D mannequin cleanly at 660x414 with zero overflow/overlap")
	dm.queue_free()

	# 5. Smooth 3D turnaround + bed lying centering & orientation + sofa sit-reading hands
	var rig_t := Rig.new()
	root.add_child(rig_t)
	rig_t.setup(Book.new())
	rig_t.apply_game_pose(0.0, {"yaw_rad": 0.0, "instant": true})
	var mid_yaw_seen := false
	for _ti in range(18):
		rig_t.apply_game_pose(0.0167, {"yaw_rad": PI, "moving": true, "instant": false})
		var ydeg := absf(rad_to_deg(rig_t.rotation.y))
		if ydeg > 15.0 and ydeg < 165.0:
			mid_yaw_seen = true
	check(mid_yaw_seen and absf(angle_difference(rig_t.rotation.y, PI)) < 0.05, "3D voxel rig smoothly rotates through intermediate angles before settling to 180 deg")
	# 5b. Fitting micro-reactions displace joints smoothly and return cleanly to rest
	rig_t.pose(0.0)
	var rest_pelvis_y: float = rig_t.root_pelvis.position.y
	var rest_rarm_rot: Vector3 = (rig_t.joints["右臂"] as Node3D).rotation_degrees
	for r_kind in ["outfit", "bottom", "shoes", "hat", "back", "confirm"]:
		rig_t.trigger_fitting_reaction(r_kind)
		rig_t.pose(0.20)
		var moved_now: bool = rig_t.is_playing_fitting_reaction() and (
			absf(rig_t.root_pelvis.position.y - rest_pelvis_y) > 0.001
			or (rig_t.joints["右臂"] as Node3D).rotation_degrees.distance_to(rest_rarm_rot) > 0.5
			or absf(rig_t.torso_pivot.rotation_degrees.y) > 0.5
			or absf((rig_t.joints["右腿"] as Node3D).rotation_degrees.x) > 0.5
		)
		rig_t.pose(0.60)
		var settled_now: bool = (not rig_t.is_playing_fitting_reaction()) and absf(rig_t.root_pelvis.rotation_degrees.y) < 0.01 and absf(rig_t.torso_pivot.rotation_degrees.y) < 0.01
		check(moved_now and settled_now, "VoxelActorRig fitting micro-reaction '%s' animates and returns cleanly to rest" % r_kind)

	# Bed lying centering (ratio 0 & ratio 5) + mattress y=0 + pillow lift
	for r_idx in [0, 5]:
		var b_lie := Book.new()
		b_lie.settings["ratio"] = r_idx
		b_lie.rebuild()
		rig_t.apply_book(b_lie)
		rig_t.apply_game_pose(0.0, {"lying_weight": 1.0, "yaw_rad": PI * 0.5, "blinking": true, "instant": true})
		var exp_z := (float(rig_t.metrics["body_h"]) + 8.0) * 0.5 * Rig.U
		check(absf(rig_t.root_pelvis.rotation_degrees.x - (-88.0)) < 0.5 and absf(rig_t.root_pelvis.position.z - exp_z) < 0.005 and absf(rig_t.rotation.y - PI * 0.5) < 0.01 and rig_t.closed, "bed lying centers body on origin at exact foot yaw (ratio %d)" % r_idx)

	# Sofa sit-reading rests thighs/skirt on cushion top y=0, shifts forward by seat_z_bias, and cradles book between both hands
	rig_t.apply_game_pose(0.0, {"seat_weight": 1.0, "seat_z_bias": 0.22, "reading": true, "yaw_rad": 0.0, "instant": true})
	var exp_sit_y := -(float(rig_t.metrics["leg_h"]) - 1.30) * Rig.U
	check(absf(rig_t.root_pelvis.position.y - exp_sit_y) < 0.002 and absf(rig_t.root_pelvis.position.z - 0.22) < 0.005 and absf((rig_t.joints["左腿"] as Node3D).rotation_degrees.x - (-86.0)) < 0.5, "seated pose rests thighs/skirt cleanly on cushion y=0 with forward seat_z_bias")
	var rh := rig_t.get_hand_grip_transform(1).origin
	var lh := rig_t.get_hand_grip_transform(-1).origin
	check(rh.z > 0.25 and lh.z > 0.25 and absf(rh.x + lh.x) < 0.02 and (lh.x - rh.x) > 0.18 and (lh.x - rh.x) < 0.85, "seated reading brings both voxel hands forward to cradle open book (rh=%s lh=%s)" % [str(rh), str(lh)])
	rig_t.queue_free()

	await _frames(2)
	print("CHARACTER_MAKER checks=", checks, " failures=", failures)
	quit(1 if failures else 0)
