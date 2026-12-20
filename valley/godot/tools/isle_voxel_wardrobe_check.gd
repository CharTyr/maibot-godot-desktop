extends "res://tools/isle_daily_life_check.gd"
## Fresh check-in, mirror, wardrobe, Agent and saved appearance must agree.
const Closet = preload("res://scripts/isle/player/isle_closet.gd")
const Bridge = Closet.Bridge
const Maker = Closet.Maker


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
	studio._select_style(Bridge.BACK_ID_TO_VOXEL.back_backpack, "back")
	studio._select_style(Bridge.BOTTOM_ID_TO_VOXEL.pants_long, "bottom")
	studio._on_apply(false)
	k._on_checkin_completed("小满", "clover", "north", 1)
	k.ui_root.dialogue.close_dialogue()
	check(k.onboarding.phase == "active" and not k.closet.owns("dress_starcat") and k.closet.equipped.back == "back_backpack" and k.closet.equipped.bottom == "pants_long", "fresh check-in enforces ownership")
	var prior := k.onboarding.player_recipe.duplicate(true)
	var clothes := k.closet.to_dict()
	k._on_studio_open_requested("vanity")
	k.ui_root.close_character_studio()
	k._on_studio_applied(special, "不应保存")
	check(k.onboarding.player_recipe == prior and k.onboarding.player_name == "小满" and k.closet.to_dict() == clothes, "reject entire locked outfit and name")
	k._on_studio_open_requested("vanity")
	studio._select_style(Bridge.OUTFIT_ID_TO_TOP.hoodie_casual, "top")
	studio._select_style(5, "ratio")
	k.save_store._test_fail_before_rename = true
	studio._on_apply(false)
	k.save_store._test_fail_before_rename = false
	check(k.onboarding.player_recipe == prior and k.closet.to_dict() == clothes and k.player_actor.voxel_book.settings.top == 0, "failed save rolls back body, closet and actor")
	k._on_studio_open_requested("vanity")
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
