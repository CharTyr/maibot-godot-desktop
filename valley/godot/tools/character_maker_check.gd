extends SceneTree
## Mai Valley Voxel Character System & Studio End-to-End Verification Suite.
## godot --headless --path valley/godot --fixed-fps 30 -s tools/character_maker_check.gd -- --volatile-world

const Wardrobe = preload("res://scripts/valley_character_wardrobe.gd")
const Studio = preload("res://scripts/valley_character_studio.gd")
const Maker = preload("res://scripts/valley_character_maker.gd")
const Session = preload("res://scripts/valley_world_session.gd")
const P = preload("res://scripts/voxel_character/voxel_patterns.gd")
const Book = preload("res://scripts/voxel_character/voxel_paint_book.gd")
const Rig = preload("res://scripts/voxel_character/voxel_actor_rig.gd")
const Bridge = preload("res://scripts/voxel_character/voxel_recipe_bridge.gd")
const Baker = preload("res://scripts/voxel_character/voxel_portrait_baker.gd")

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
	check(P.OPTIONS["bangs"].size() >= 16 and P.OPTIONS["sides"].size() >= 13 and P.OPTIONS["rear"].size() >= 14 and P.OPTIONS["locks"].size() >= 14, "expanded modular hair options incl. Whale Wave & Silver Rose")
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
		var val := ValleyCharacterValidator.validate_pack_images(built["spec"], built["images"], reg.catalog)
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
	isle_st.free()


func _run() -> void:
	var game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	if game.get("isle_mode_active"):
		game.isle_mode_active = false
		if game.get("isle_kernel") != null and is_instance_valid(game.isle_kernel):
			game.isle_kernel.queue_free()
		game._start_world(PackedStringArray(["--legacy-world", "--volatile-world"]))
		await _frames(4)
	game.autonomy_director.set_enabled(false)
	var loader: ValleySceneLoader = game.scene_loader
	var reg := loader.character_registry
	var hud: ValleyPocketHud = game.pocket_hud
	var studio := hud.studio

	_check_voxel_core(reg)
	check(game.world_session.store == null, "test game isolated")

	var ids := reg.list_character_ids()
	var clover: ValleyResidentActor = game.rpc_daemon._find_resident("clover")
	check(clover != null and clover.voxel_rig != null and clover.sprite_mi.layers == 0, "ValleyResidentActor runs native 3D VoxelActorRig with hidden 2D quad")

	var seat := clover.occupied_socket_uid
	var pos := clover.current_anchor_pos

	# Open studio from resident card
	hud.set_resident_card_open(true, clover)
	await _frames(12)
	await _click(hud.btn_res_maker)
	check(hud.active_modal == "maker" and studio.visible and not studio.editing, "open voxel studio from resident card")
	if not studio.visible:
		quit(1)
		return
	await _frames(8)
	check(studio.get_global_rect().encloses(studio.confirm.get_global_rect()), "confirm button fits inside studio")

	# Test blank name rejection
	studio.name_input.text = "   "
	await _click(studio.confirm)
	check(not studio.message.text.is_empty() and studio.visible, "blank name rejected cleanly")

	# Cancel leaves world untouched
	var esc := InputEventKey.new()
	esc.pressed = true
	esc.keycode = KEY_ESCAPE
	root.push_input(esc, true)
	await _frames(4)
	check(not studio.visible and hud.active_modal.is_empty() and reg.list_character_ids() == ids and clover.char_id == "clover", "cancel leaves world untouched")

	# Real world save/reload persistence with custom voxel preset + ratio + hand paint
	var slot := "maker_check_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	game.world_session.open_slot(slot)
	var store = game.world_session.store
	hud.open_modal("maker")
	await _frames(8)

	# Apply Starcat preset + ratio 1:1.20 + custom face dot + undo/redo check
	studio._apply_preset(1)
	studio._select_style(4, "ratio")
	check(int(studio.book.settings["top"]) == 11 and int(studio.book.settings["back"]) == 1 and int(studio.book.settings["ratio"]) == 4, "studio preset + ratio updates book & rig")
	studio._history(false)
	check(int(studio.book.settings["ratio"]) == 3, "studio undo restores previous ratio")
	studio._history(true)
	check(int(studio.book.settings["ratio"]) == 4, "studio redo reapplies ratio")

	studio.book.begin()
	studio.book.put("face", Vector2i(7, 13), Color("ff6688"))
	studio.book.commit()
	studio.actor.repaint("face", "睁眼")
	studio._sync_recipe_from_book()

	studio.name_input.text = "星猫小满"
	await _click(studio.confirm)
	await _frames(6)

	var cid := hud.selected_resident_id
	check(cid.begins_with("oc_") and reg.is_builtin("clover") and reg.list_character_ids().size() == ids.size() + 1, "new voxel OC registered without overwriting builtin")
	check(clover.char_id == cid and clover.occupied_socket_uid == seat and clover.current_anchor_pos == pos, "same resident and seat preserved")
	check(clover.voxel_book != null and int(clover.voxel_book.settings["top"]) == 11 and int(clover.voxel_book.settings["back"]) == 1 and int(clover.voxel_book.settings["ratio"]) == 4, "live actor voxel rig updated with Starcat + ratio 1:1.20")
	check((clover.voxel_book.images["face"] as Image).get_pixel(7, 13).to_html(false) == "ff6688", "live actor preserved hand-painted face pixel")

	var tex := clover.tex_front.get_image().get_data()
	var saved: Dictionary = store.load_world()
	check(saved["ok"] and (saved["world"]["character_packs"] as Dictionary).has(cid), "voxel OC persisted in world save")
	if saved["ok"]:
		reg.reload_all()
		check(not reg.has_character(cid), "reload starts clean")
		var session := Session.new()
		session.open_slot(slot)
		session.restore_dependencies(loader)
		check(session.load_error.is_empty() and reg.has_character(cid), "world re-registers voxel OC from disk")
		check((reg.get_character_record(cid)["images"]["front"] as Image).get_data() == tex, "cold reload reproduces exact portrait texture")
		var reloaded_book := Bridge.book_from_record(reg.get_character_record(cid))
		check(int(reloaded_book.settings["ratio"]) == 4 and (reloaded_book.images["face"] as Image).get_pixel(7, 13).to_html(false) == "ff6688", "cold reload restores voxel ratio & hand-painted face")

	# Reopen wardrobe & copy as another resident
	hud.set_resident_card_open(true, clover)
	await _frames(8)
	check(hud.btn_res_dress.visible, "custom voxel OC shows wardrobe shortcut")
	hud.open_modal("maker")
	await _frames(6)
	studio._apply_preset(3) # 白龙圣女
	studio.name_input.text = "霜月白龙"
	studio.copy_button.pressed.emit()
	await _frames(6)
	var copy_id := hud.selected_resident_id
	check(copy_id != cid and hud._char_display_name(copy_id) == "霜月白龙", "save copy creates second voxel OC")

	# Visiting guest safety
	var bundle := ValleyHomePackage.export_portable_home_bundle(loader, loader.catalog, {}, 1)
	check((bundle["embedded_residents"] as Dictionary).has(copy_id), "portable bundle embeds voxel OC")
	var snapshot_hash := FileAccess.get_sha256(store.get_save_path())
	check(bool(game.visit_home_bundle_dict(bundle)["ok"]) and not studio.visible, "visiting closes draft cleanly")
	hud.set_resident_card_open(true)
	check(not hud.btn_res_maker.visible and FileAccess.get_sha256(store.get_save_path()) == snapshot_hash, "guest cannot edit local world")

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

	for path in [store.get_save_path(), store.get_backup_path()]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(store.get_base_dir())
	game.queue_free()
	await _frames(3)
	print("CHARACTER_MAKER checks=", checks, " failures=", failures)
	quit(1 if failures else 0)
