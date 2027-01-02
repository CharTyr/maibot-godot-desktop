extends "res://tools/isle_daily_life_check.gd"
## Fresh check-in, mirror, wardrobe, Agent and saved appearance must agree.
const Closet = preload("res://scripts/isle/player/isle_closet.gd")
const Bridge = Closet.Bridge
const Maker = Closet.Maker
const StudioThumbs = preload("res://scripts/isle/ui/isle_character_studio_thumbs.gd")


static func _sha256_img(img: Image) -> String:
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	h.update(("%dx%d:" % [img.get_width(), img.get_height()]).to_utf8_buffer())
	h.update(img.get_data())
	return h.finish().hex_encode()


static func _pure_black_count(img: Image) -> int:
	var n := 0
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			if c.a > 0.5 and c.r8 == 0 and c.g8 == 0 and c.b8 == 0:
				n += 1
	return n


func _run() -> void:
	path = OS.get_user_data_dir().path_join("voxel_wardrobe_%d" % Time.get_ticks_usec())
	_open()
	var registered := true
	for id: String in k.db.garments_by_id:
		var def: Dictionary = k.db.get_item(id)
		registered = registered and k.db.has_item(id) and (id in Closet.WETSUIT_IDS or def.get("wearable_slot") == Closet.slot_for_garment(id))
		registered = registered and k.db.garments_by_id[id].get("starter", false) == (id in Closet.STARTER_GARMENTS)
	check(registered, "garment catalog matches pocket actions, starter rules and slots")
	var locked := Bridge.PaintBook.new()
	locked.apply_preset(1)
	var special := Bridge.recipe_from_book(locked)
	var isolated := Closet.new()
	isolated.bootstrap_from_recipe(special)
	check(not isolated.owns("dress_starcat") and not isolated.owns("back_cat_tail"), "bootstrap cannot grant a paid set")
	var fresh := Onboarding.new()
	check(not fresh.complete_checkin("小满", "clover", "north", 0, "2026-06-15", "fruit_apple", 6, 1, special).ok and fresh.phase == "checkin", "reject unowned check-in before mutating the slot")
	check(Closet.permits_studio_outfit(Onboarding.get_preset_base_recipe(), Closet.starter_access()), "default check-in has a complete starter outfit")
	k._on_studio_open_requested("onboarding")
	var studio = k.ui_root.character_studio
	for i in Bridge.P.PRESETS.size():
		studio._apply_preset(i)
		check(Closet.permits_studio_outfit(studio.recipe, Closet.starter_access()), "starter layers for preset %d" % i)
	studio._apply_preset(1)
	studio._select_style(Bridge.OUTFIT_ID_TO_TOP.dress_starcat, "top")
	check(studio.book.settings.top != Bridge.OUTFIT_ID_TO_TOP.dress_starcat and studio.book.settings.bangs == Bridge.P.PRESETS[1].settings.bangs, "use preset hair without locked outfit")
	studio._select_style(3, "pin")
	check(studio.book.clip_id in Closet.STARTER_GARMENTS and Closet.garment_from_recipe(studio.recipe, "clip") == studio.book.clip_id and Closet.garment_from_recipe(studio.recipe, "glasses") == "glasses_round", "starter clip and glasses share the pin layer")
	var tampered: Dictionary = studio.recipe.duplicate(true)
	tampered.voxel.clip_id = "pin_clover"
	check(not Closet.permits_studio_outfit(tampered, Closet.starter_access()), "reject locked clip under a starter ID")
	var tampered_gl: Dictionary = studio.recipe.duplicate(true)
	tampered_gl.voxel.glasses_id = "glasses_monocle"
	check(not Closet.permits_studio_outfit(tampered_gl, Closet.starter_access()), "reject locked glasses_monocle under a starter ID")
	studio._select_style(Bridge.BACK_ID_TO_VOXEL.back_backpack, "back")
	studio._select_style(Bridge.BOTTOM_ID_TO_VOXEL.pants_long, "bottom")
	studio._on_apply(false)
	k._on_checkin_completed("小满", "clover", "north", 1)
	k.ui_root.dialogue.close_dialogue()
	check(k.onboarding.phase == "active" and not k.closet.owns("dress_starcat") and k.closet.equipped.back == "back_backpack" and k.closet.equipped.bottom == "pants_long", "fresh check-in enforces ownership")
	var prior := k.onboarding.player_recipe.duplicate(true)
	var clothes := k.closet.to_dict()
	var evicted_studio = studio
	k._on_studio_open_requested("vanity")
	studio = k.ui_root.character_studio
	evicted_studio.canceled.emit()
	evicted_studio.applied.emit(prior, "僵尸实例", false)
	check(studio != evicted_studio and studio.visible and k.onboarding.player_recipe == prior and k.onboarding.player_name == "小满" and k.closet.to_dict() == clothes, "evicted onboarding studio cannot mutate state or close rebuilt studio")
	k.ui_root.close_character_studio()
	k._on_studio_applied(special, "不应保存")
	check(k.onboarding.player_recipe == prior and k.onboarding.player_name == "小满" and k.closet.to_dict() == clothes, "reject entire locked outfit and name")
	k._on_studio_open_requested("vanity")
	studio = k.ui_root.character_studio
	studio._select_style(Bridge.OUTFIT_ID_TO_TOP.hoodie_casual, "top")
	studio._select_style(5, "ratio")
	k.save_store._test_fail_before_rename = true
	studio._on_apply(false)
	k.save_store._test_fail_before_rename = false
	check(k.onboarding.player_recipe == prior and k.closet.to_dict() == clothes and k.player_actor.voxel_book.settings.top == 0, "failed save rolls back body, closet and actor")
	k._on_studio_open_requested("vanity")
	studio = k.ui_root.character_studio
	studio._select_style(Bridge.OUTFIT_ID_TO_TOP.hoodie_casual, "top")
	studio._select_style(5, "ratio")
	studio._on_apply(false)
	check(k.closet.equipped.outfit == "hoodie_casual" and k.player_actor.voxel_book.settings.top == Bridge.OUTFIT_ID_TO_TOP.hoodie_casual and k.player_actor.voxel_book.settings.ratio == 5, "mirror saves clothes and body together")
	var hero := login("clover", 12)
	var gw := k.resident_gateway
	for slot in ["back", "bottom"]:
		var removed := submit(hero, "wear", {"part":slot, "garment_id":""}, "remove_" + slot)
		var observed: Dictionary = gw._handle_observe("clover").isle.scene.wardrobe
		check(removed.ok and observed.equipped[slot] == "" and k.player_actor.voxel_book.settings[slot] == Bridge.P.Wardrobe.EMPTY[slot], "unequip " + slot, [removed, k.player_actor.voxel_book.settings])
	check(not submit(hero, "wear", {"part":"outfit", "garment_id":"dress_starcat"}, "locked").ok, "agent cannot bypass ownership")
	check(k.pockets.add_item("coat_check", 1, -1, "", {"dye":4}).ok, "dyed garment in pocket")
	var wore_coat := false
	for entry in gw._handle_observe("clover").isle.scene.inventory:
		if entry.item.id == "coat_check":
			wore_coat = submit(hero, "wear", {"slot":entry.slot, "item":entry.item}, "coat").ok
	check(wore_coat, "wear actual inventory item")
	k._on_studio_open_requested("vanity")
	studio = k.ui_root.character_studio
	check(studio.book.settings.top == Bridge.OUTFIT_ID_TO_TOP.coat_check and studio.book.settings.back == 0 and studio.book.settings.bottom == Bridge.P.Wardrobe.EMPTY.bottom, "opens on agent's current outfit")
	studio._select_style(Bridge.OUTFIT_ID_TO_TOP.tee_stripe, "top")
	studio._select_style(Bridge.OUTFIT_ID_TO_TOP.coat_check, "top")
	check(studio.book.dyes.get("top") == Bridge.MAKER_DYE_HEX[4] and studio.recipe.voxel.dyes.get("top") == Bridge.MAKER_DYE_HEX[4], "switching back to a dyed-only item restores its color")
	studio._select_style(1, "ratio")
	studio._on_apply(false)
	check(k.closet.equipped.outfit == "coat_check" and k.closet.equipped_variant.outfit == 4 and not k.closet.owns("coat_check", 0), "face edit preserves exact purchased item and variant")
	var saved := k.closet.to_dict()
	k.queue_free()
	await process_frame
	_open()
	check(k.closet.to_dict() == saved and k.player_actor.voxel_book.settings.ratio == 1 and k.player_actor.voxel_book.settings.back == 0 and k.player_actor.voxel_book.settings.bottom == Bridge.P.Wardrobe.EMPTY.bottom, "reload restores matching outfit and actor")
	k._on_studio_open_requested("manager")
	var manager_studio = k.ui_root.character_studio
	manager_studio._apply_preset(1)
	manager_studio._on_apply(false)
	check(Closet.garment_from_recipe(k.villagers.manager_recipe, "outfit") == "dress_starcat" and k.closet.to_dict() == saved, "manager styling remains independent of hero ownership")
	_check_store_unlock()
	k.queue_free()
	await process_frame
	_open()
	check(k.closet.equipped.outfit == "dress_starcat" and k.closet.owns("dress_starcat") and not k.villagers.cabin.stock.has("dress_starcat") and k.player_actor.voxel_book.settings.top == Bridge.OUTFIT_ID_TO_TOP.dress_starcat, "purchased dress and sold display survive reload")
	var old := Maker.new_recipe()
	old.erase("back")
	old.hair = 4
	old.outfit = Closet.Wardrobe.SLOTS.outfit.find("coat_check")
	saved = k.closet.to_dict()
	var old_copy := old.duplicate(true)
	k.onboarding.player_recipe = old
	var preview := CabinUi._try_on(k, "beret_clover")
	check(preview.has("voxel") and preview.has("_voxel_sync") and k.onboarding.player_recipe == old_copy and k.closet.to_dict() == saved, "legacy fitting stays read-only")
	check(Maker.new().render(preview, 3).get_data() == Maker.VoxelBaker.render_recipe_pose(preview, 3).get_data(), "legacy fitting uses voxel renderer")
	_check_nintendo_boutique_and_starter_recipes()
	k.queue_free()
	await process_frame
	print("[SUMMARY] voxel wardrobe passed=%d failed=%d" % [passed, failed])
	quit(1 if failed else 0)


func _check_store_unlock() -> void:
	var shop := k.villagers.cabin
	var day := k.clock.get_current_day_key()
	check(shop.request_stock("dress_starcat", day).ok, "manager can order the locked outfit")
	shop.deliver(day + 1, k.mailbox, k.db)
	var uid := shop.catalog_uid("dress_starcat")
	check(not uid.is_empty() and shop.arrange("clothes", 0, shop.stock.canvas_tee, uid, day + 1).ok, "display delivered dress")
	k.wallet.credit_bells(2400)
	var hero := login("clover", 13)
	CabinUi.enter(k)
	check(k.switch_interior_room("clothes").ok, "visit display")
	var args := {"item_id":"dress_starcat", "stock_id":uid}
	var preview := preload("res://scripts/isle/agents/isle_agent_living.gd").preview(k, args)
	check(preview.ok and not preview.owned and not k.closet.owns("dress_starcat"), "try-on does not grant ownership")
	var sale := submit(hero, "buy_display", args, "dress")
	check(sale.ok and sale.price == 2400 and not shop.stock.has("dress_starcat"), "purchase removes one display at catalog price", sale)
	var dressed := false
	for entry in k.resident_gateway._handle_observe("clover").isle.scene.inventory:
		if entry.item.id == "dress_starcat":
			dressed = submit(hero, "wear", {"slot":entry.slot,"item":entry.item}, "wear_purchase").ok
	check(dressed, "wear from pocket")
	k.exit_interior()
	k._on_studio_open_requested("vanity")
	var st = k.ui_root.character_studio
	st._apply_preset(1)
	st._on_apply(false)
	check(k.closet.equipped.outfit == "dress_starcat" and not k.closet.owns("back_cat_tail") and k.player_actor.voxel_book.settings.top == Bridge.OUTFIT_ID_TO_TOP.dress_starcat, "own dress without unlocking matching extras")


func _check_nintendo_boutique_and_starter_recipes() -> void:
	# A. Brand-new save owns starter DIY recipes for Wardrobe (furn_wardrobe) and Vanity (furn_vanity_mirror_desk)
	var fresh_diy := preload("res://scripts/isle/activities/isle_diy.gd").new()
	fresh_diy.setup(k.db)
	fresh_diy.reset_fresh()
	check(fresh_diy.is_learned("diy_wardrobe") and fresh_diy.is_learned("diy_vanity_mirror_desk"), "fresh save grants diy_wardrobe and diy_vanity_mirror_desk starter recipes")
	check(k.diy.is_learned("diy_wardrobe") and k.diy.is_learned("diy_vanity_mirror_desk"), "migrated/loaded save auto-unlocks starter diy_wardrobe and diy_vanity_mirror_desk")
	for si in k.pockets.capacity:
		k.pockets.slots[si] = {}
	k.pockets.add_item("wood_normal", 20)
	k.pockets.add_item("wood_hard", 5)
	k.pockets.add_item("iron_nugget", 2)
	var cr_ward: Dictionary = k.diy.craft("diy_wardrobe", k.pockets)
	var cr_van: Dictionary = k.diy.craft("diy_vanity_mirror_desk", k.pockets)
	check(bool(cr_ward.get("ok", false)) and bool(cr_van.get("ok", false)) and k.pockets.count_item("furn_wardrobe") == 1 and k.pockets.count_item("furn_vanity_mirror_desk") == 1, "player can craft both furn_wardrobe and furn_vanity_mirror_desk at workbench from starter recipes")

	# B. Vanity / Hero Profile hides Wardrobe tab & garment paint layers, skips wardrobe in randomize, and preserves decals!
	var px16 := PackedInt32Array()
	px16.resize(256)
	px16.fill(5)
	k.designs.save_slot("des_ward_test", "s16", "四叶印花", px16)
	k.closet.grant_garment("tee_stripe", 0)
	k.closet.grant_garment("pants_long", 0)
	k.closet.grant_garment("dress_sundress", 0)
	k.closet.equip_garment("outfit", "tee_stripe", 0)
	k.closet.equip_garment("bottom", "pants_long", 0)
	k.closet.worn_design["outfit"] = "des_ward_test"
	k.closet.worn_design["bottom"] = "des_ward_test"

	for groom_src in ["vanity", "hero"]:
		k._on_studio_open_requested(groom_src)
		var st = k.ui_root.character_studio
		check(not st._tab_btns[2].visible, groom_src + " studio hides Wardrobe top tab")
		st._set_tab(2)
		check(st._tab_idx == 0, groom_src + " studio clamps tab 2 to 0")
		st._set_tab(3)
		st._paint_page._layout_all()
		var hm: Dictionary = st._paint_page.hit_map as Dictionary
		var has_face_lay: bool = hm.has("lay_face") and hm.has("lay_hair")
		var has_cloth_lay: bool = hm.has("lay_top") or hm.has("lay_bottom")
		check(has_face_lay and not has_cloth_lay, groom_src + " paint tab restricts layers to face/skin/hair")
		var pre_top: int = int(st.book.settings.get("top", -1))
		var pre_bot: int = int(st.book.settings.get("bottom", -1))
		st._randomize_look()
		check(int(st.book.settings.get("top", -1)) == pre_top and int(st.book.settings.get("bottom", -1)) == pre_bot, groom_src + " randomize keeps hero outfit & bottom untouched")
		st._on_apply(false)
		check(k.closet.equipped.outfit == "tee_stripe" and k.closet.equipped.bottom == "pants_long" and k.closet.worn_design.get("outfit", "") == "des_ward_test" and k.closet.worn_design.get("bottom", "") == "des_ward_test", groom_src + " save preserves equipped outfit and custom decals")

	# Partner studio still retains full Wardrobe tab
	k._on_studio_open_requested("manager")
	check(k.ui_root.character_studio._tab_btns[2].visible, "partner studio keeps full Wardrobe tab")
	k.ui_root.close_character_studio()

	# C. Design Modal removes direct wear/clear buttons & uses 3D fitting stage with automatic back turn
	k.ui_root.open_design_studio(k._get_player_base_recipe())
	var dm = k.ui_root.design_modal
	check(not dm._wear_rect.has_area() and not dm._clear_wear_rect.has_area() and dm._ground_rect.has_area() and dm._flag_rect.has_area() and dm._save_rect.has_area(), "design modal removes wear/clear buttons and keeps ground/flag/save")
	dm._select_category_tab(4) # back slot
	check(dm._fitting_stage != null and absf(dm._fitting_stage.yaw_deg - 148.0) < 1.0, "design modal 3D stage auto-turns to 148 deg on back slot")
	dm._select_category_tab(0) # outfit slot
	check(absf(dm._fitting_stage.yaw_deg) < 30.0, "design modal 3D stage returns to front view on outfit slot")
	dm.close_modal()

	# D. Wardrobe 3D stage micro-reactions, Smart Top/Bottom Memory & Direct Decal Apply/Clear!
	k.open_home_wardrobe()
	var tm = k.ui_root.tailor_modal
	check(tm.is_open and tm.mode == "wardrobe" and tm._fitting_stage != null, "home wardrobe opens with 3D fitting stage")
	# Dress -> stashes pants_long (+ decal) & clears bottom; Top -> restores pants_long (+ decal)!
	tm.select_garment_in_draft("outfit", "dress_sundress", 0)
	check(String(tm._draft_eq.get("bottom", "")) == "" and tm._fitting_stage.actor.is_playing_fitting_reaction(), "trying full dress clears bottom and triggers fitting micro-reaction")
	tm.select_garment_in_draft("outfit", "hoodie_casual", 0)
	check(String(tm._draft_eq.get("bottom", "")) == "pants_long" and String(tm._draft_design.get("bottom", "")) == "des_ward_test", "switching back to separate top auto-restores stashed bottom and its decal")
	# Explicit unequip on bottom is respected across dress -> top!
	tm.select_garment_in_draft("bottom", "", 0)
	tm.select_garment_in_draft("outfit", "dress_sundress", 0)
	tm.select_garment_in_draft("outfit", "tee_stripe", 0)
	check(String(tm._draft_eq.get("bottom", "")) == "", "explicitly unequipped bottom stays unequipped after trying dress")
	tm.select_garment_in_draft("bottom", "pants_long", 0)
	# Auto-turn on back tab in wardrobe
	tm._tab_id = "back"
	tm._fitting_stage.set_focus_slot("back", true)
	check(absf(tm._fitting_stage.yaw_deg - 148.0) < 1.0, "wardrobe 3D stage auto-turns to rear on back tab")
	# Direct decal apply & clear in wardrobe
	check(tm.apply_decal_in_draft("outfit", "des_ward_test") and String(tm._draft_design.get("outfit", "")) == "des_ward_test", "wardrobe applies custom decal directly in draft")
	k._on_wardrobe_apply(tm._draft_eq, tm._draft_var, {"outfit": "des_ward_test", "bottom": "", "hat": "", "shoes": "", "back": ""})
	check(k.closet.worn_design.get("outfit", "") == "des_ward_test" and not k.closet.worn_design.has("bottom"), "wardrobe atomic commit saves outfit decal and clears removed bottom decal")
	check(tm.apply_decal_in_draft("outfit", "") and not tm._draft_design.has("outfit"), "wardrobe clears decal in draft")
	k._on_wardrobe_apply(tm._draft_eq, tm._draft_var, {"outfit": "", "bottom": "", "hat": "", "shoes": "", "back": ""})
	check(k.closet.worn_design.is_empty(), "wardrobe atomic commit clears all decals cleanly")

	# E. True Top/Bottom Split (1:1 WYSIWYG) + New 32-Cut Non-Duplicate Silhouettes + Full-Body 3D Mirror Framing + 4-Resolution Layout Audit!
	check(Closet.is_full_dress("dress_overalls") and Closet.is_full_dress("canvas_dress") and not Closet.is_full_dress("top_poncho") and not Closet.is_full_dress("top_haori"), "dress_overalls & canvas_dress are full-body while poncho/haori remain mix-and-match tops")
	# Verify all 8 formerly-duplicated pairs now have independent 3D voxel IDs and distinct thumbnails (0 pure-black)
	for dedup_pair in [
		["outfit", "base_daily", "canvas_tee", 19, 30],
		["outfit", "hoodie_casual", "canvas_coat", 2, 31],
		["outfit", "dress_sundress", "canvas_dress", 4, 32],
		["outfit", "coat_school", "coat_clover", 0, 33],
		["outfit", "coat_post", "coat_asya", 3, 34],
		["outfit", "top_trench", "coat_marina", 9, 35],
		["outfit", "dress_whale_maid", "dress_whale", 18, 36],
		["hat", "cap_casual", "canvas_cap", 2, 25],
	]:
		var d_slot: String = dedup_pair[0]
		var g_keep: String = dedup_pair[1]
		var g_new: String = dedup_pair[2]
		var idx_keep: int = int(dedup_pair[3])
		var idx_new: int = int(dedup_pair[4])
		var vmap_d: Dictionary = Bridge.OUTFIT_ID_TO_TOP if d_slot == "outfit" else Bridge.HAT_ID_TO_VOXEL
		var t_keep := StudioThumbs.get_garment_thumb(d_slot, g_keep, 0)
		var t_new := StudioThumbs.get_garment_thumb(d_slot, g_new, 0)
		var i_keep := t_keep.get_image() if t_keep != null else null
		var i_new := t_new.get_image() if t_new != null else null
		check(
			int(vmap_d.get(g_keep, -1)) == idx_keep
			and int(vmap_d.get(g_new, -1)) == idx_new
			and i_keep != null and i_new != null
			and _sha256_img(i_keep) != _sha256_img(i_new)
			and _pure_black_count(i_keep) == 0 and _pure_black_count(i_new) == 0,
			"dedup pair %s (%d) vs %s (%d) have distinct 3D models & SHA-256 thumbs with 0 pure-black px" % [g_keep, idx_keep, g_new, idx_new]
		)
	# Verify v8 -> v9 PaintBook migration inside wardrobe pipeline (empty top=30 -> 37 & canvas_coat 2 -> 31)
	var pb_v8 := Bridge.PaintBook.new()
	check(
		pb_v8.from_voxel_dict({"v": 8, "settings": {"top": 30}})
		and int(pb_v8.settings["top"]) == Bridge.P.Wardrobe.EMPTY["top"]
		and Bridge.P.Wardrobe.EMPTY["top"] == 37,
		"v8 empty top=30 migrates to v9 empty top=37"
	)
	var pb_v8_coat := Bridge.PaintBook.new()
	check(
		pb_v8_coat.from_voxel_dict({"v": 8, "settings": {"top": 2}, "garment_ids": {"outfit": "canvas_coat"}, "dyes": {"top": "5e9d89"}})
		and int(pb_v8_coat.settings["top"]) == 31
		and String(pb_v8_coat.dyes.get("top", "")) == "5e9d89",
		"v8 canvas_coat top=2 migrates to top=31 preserving dye"
	)
	# Verify TailorModal card text respects cf inner padding (>= 4 uipx each side, 7-char names never hug right border)
	tm.size = Vector2(660.0, 414.0)
	tm._tab_id = "outfit"
	tm._compute_layout()
	var M_ui = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
	var pad_cards: Array = tm._card_rects as Array
	var pad_ok: bool = not pad_cards.is_empty()
	for card_d in pad_cards:
		var cr: Rect2 = (card_d as Dictionary)["rect"] as Rect2
		var it_d: Dictionary = (card_d as Dictionary)["item"] as Dictionary
		if bool(it_d.get("unequip", false)) or cr.size.x < 68.0:
			continue
		var cf_w: float = roundf(cr.size.x) - 2.0
		var txt_w: float = maxf(16.0, cf_w - 8.0)
		var full_nm: String = String(it_d.get("name", ""))
		var short_nm: String = String(it_d.get("short", full_nm))
		var shown: String = short_nm if (bool(tm._is_compact) or float(M_ui.measure_text_px(full_nm, 12)) > txt_w) else full_nm
		var fitted: String = String(M_ui.fit_text_px(shown, txt_w, 12))
		if float(M_ui.measure_text_px(fitted, 12)) > cf_w - 8.0 + 0.01 or fitted.ends_with(".."):
			pad_ok = false
	check(pad_ok, "TailorModal garment card labels stay within cf inner 4 uipx padding with 0 truncation")
	tm.select_garment_in_draft("bottom", "pants_cargo", 0)
	tm.select_garment_in_draft("outfit", "canvas_dress", 0)
	check(String(tm._draft_eq.get("bottom", "")) == "", "trying canvas_dress hides separate bottom")
	tm.select_garment_in_draft("outfit", "canvas_tee", 0)
	check(String(tm._draft_eq.get("bottom", "")) == "pants_cargo", "switching from canvas_dress to canvas_tee restores pants_cargo")
	tm.select_garment_in_draft("outfit", "dress_overalls", 0)
	check(String(tm._draft_eq.get("bottom", "")) == "", "trying dress_overalls hides separate bottom")
	tm.select_garment_in_draft("outfit", "top_cropped_jacket", 0)
	check(String(tm._draft_eq.get("bottom", "")) == "pants_cargo", "switching from dress_overalls to cropped jacket restores pants_cargo")
	tm.select_garment_in_draft("glasses", "glasses_sunglasses", 0)
	check(String(tm._draft_eq.get("glasses", "")) == "glasses_sunglasses", "home wardrobe equips new glasses_sunglasses cleanly")
	tm.select_garment_in_draft("glasses", "", 0)
	for split_pair in [
		["dress_starcat", "skirt_starcat"],
		["dress_scholar", "skirt_scholar"],
		["dress_dragon", "skirt_dragon"],
		["dress_lady", "skirt_lady"],
		["dress_maid", "skirt_maid"],
		["dress_whale", "skirt_whale_maid"],
		["dress_silver_rose", "skirt_silver_rose"],
	]:
		var top_gid: String = split_pair[0]
		var bot_gid: String = split_pair[1]
		check(not Closet.is_full_dress(top_gid) and Closet.slot_for_garment(top_gid) == "outfit" and Closet.slot_for_garment(bot_gid) == "bottom" and k.db.has_item(bot_gid), "%s and %s split cleanly into independent outfit + bottom" % [top_gid, bot_gid])
	for vp_sz in [Vector2(1320, 828), Vector2(800, 500), Vector2(660, 414), Vector2(540, 360)]:
		tm.size = vp_sz
		tm._tab_id = "outfit"
		tm._decal_popup_open = false
		var ta_norm: Dictionary = tm.get_layout_audit()
		var fm: Dictionary = tm._fitting_stage.get_framing_metrics()
		var st_r: Rect2 = ta_norm.get("stage_rect", Rect2()) as Rect2
		var min_stage_h := 180.0 if vp_sz.y <= 370.0 else 220.0
		check(
			int(ta_norm.get("overflow", 1)) == 0
			and int(ta_norm.get("internal_overlaps", 1)) == 0
			and st_r.size.y >= min_stage_h
			and not bool(fm.get("has_upscale_crop_shader", true))
			and float(fm.get("visible_min_y_m", 0.0)) <= -0.15
			and float(fm.get("visible_max_y_m", 0.0)) >= 2.55
			and float(fm.get("visible_width_m", 0.0)) >= 2.05,
			"full-body 3D stage head-to-toe framing & zero overlap at %dx%d" % [int(vp_sz.x), int(vp_sz.y)],
			fm
		)
		tm._decal_popup_open = true
		var ta_pop: Dictionary = tm.get_layout_audit()
		check(int(ta_pop.get("overflow", 1)) == 0 and int(ta_pop.get("internal_overlaps", 1)) == 0, "wardrobe + decal popover zero overflow/overlap at %dx%d" % [int(vp_sz.x), int(vp_sz.y)])
	tm._decal_popup_open = false
	tm.close_modal()
