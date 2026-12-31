extends SceneTree
## Phase 2A & 2B Adversarial Regression Suite:
## Shared Homestead Storage/Fridge, Depositor Filtering, Permission Separation,
## and Unified Multi-Home Materials (DIY / Cooking / Woodcraft / Build / Gateway / Autonomy).

const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleHomeScript = preload("res://scripts/isle/facilities/isle_home.gd")
const IsleHomesteadStorageScript = preload("res://scripts/isle/facilities/isle_homestead_storage.gd")
const IsleHouseBlueprintScript = preload("res://scripts/isle/facilities/isle_house_blueprint.gd")
const IsleBuildMaterialsScript = preload("res://scripts/isle/activities/isle_build_materials.gd")
const IsleProceduralCookingScript = preload("res://scripts/isle/activities/isle_procedural_cooking.gd")
const IsleHousekeepingScript = preload("res://scripts/isle/agents/isle_housekeeping.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const IsleHomeModalScript = preload("res://scripts/isle/ui/isle_home_modal.gd")
const IsleFoodEcologyScript = preload("res://scripts/isle/activities/isle_food_ecology.gd")
const MakerScript = preload("res://scripts/valley_character_maker.gd")
const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")

var _pass: int = 0
var _fail: int = 0
var _failures: Array[String] = []


func _assert(cond: bool, label: String, detail: Variant = "") -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		var msg := ("%s (%s)" % [label, str(detail)]) if not str(detail).is_empty() else label
		_failures.append(msg)
		printerr("  [FAIL] %s" % msg)


func _initialize() -> void:
	call_deferred("_run")


func _clear_pockets(pk: IslePocketsScript) -> void:
	if pk == null:
		return
	for i in range(pk.slots.size()):
		pk.edit_slots()[i] = {}
	pk.equipped_slot = -1


func _sample_recipe(seed_idx: int) -> Dictionary:
	return MakerScript.read_recipe(MakerScript.from_seed(seed_idx, true))


func _find_new_home_site(k: Node, initial_stage: int, avoid_cells: Array[Vector2i] = []) -> Vector2i:
	var bp0: Dictionary = IsleHouseBlueprintScript.default_blueprint_for_stage(initial_stage, "terracotta")
	var fw := 3 if initial_stage == 0 else int(bp0.get("footprint_w", 3))
	var fh := 3 if initial_stage == 0 else int(bp0.get("footprint_h", 3))
	var hero_cell: Vector2i = k.onboarding.player_tent_cell
	var best := Vector2i(-1, -1)
	var best_d := 999999
	for z in range(6, k.tile_map.HEIGHT - 8):
		for x in range(6, k.tile_map.WIDTH - 8):
			var too_close := false
			for ac in avoid_cells:
				if absi(x - ac.x) + absi(z - ac.y) < 8:
					too_close = true
					break
			if too_close:
				continue
			var ok_site := false
			if initial_stage == 0:
				ok_site = IsleOnboardingScript.can_pitch_tent_at(k.tile_map, x, z)
			else:
				var chk := IsleHouseBlueprintScript.check_outdoor_footprint_site(
					k.tile_map, x, z, -1, -1, 0, 0, fw, fh, true, bp0, ""
				)
				ok_site = bool(chk.get("ok", false))
			if ok_site:
				var d := absi(x - hero_cell.x) + absi(z - hero_cell.y)
				if d >= 7 and d < best_d:
					best_d = d
					best = Vector2i(x, z)
	return best


func _count_item_in_list(arr: Array, item_id: String) -> int:
	var tot := 0
	for v in arr:
		if v is Dictionary and String((v as Dictionary).get("id", "")) == item_id:
			tot += int((v as Dictionary).get("qty", 0))
	return tot


func _find_slot_idx(pk: IslePocketsScript, item_id: String) -> int:
	for i in range(pk.slots.size()):
		var sd := pk.get_slot(i)
		if not sd.is_empty() and String(sd.get("id", "")) == item_id:
			return i
	return -1


func _place_actor_near_world(k: Node, cid: String, pos: Vector3) -> void:
	var act: Variant = k.get_resident_actor(cid)
	if act != null and is_instance_valid(act):
		act.current_anchor_pos = pos
		act.position = pos


func _boot_kernel(slot_name: String, dir_path: String) -> Node:
	var k := IsleKernelScript.new()
	root.add_child(k)
	var bres: Dictionary = k.boot(null, PackedStringArray([
		"--isle-slot=%s" % slot_name,
		"--isle-seed=20260919",
		"--isle-sim-utc=1781488800",
		"--no-resident-gateway",
	]), dir_path)
	_assert(bool(bres.get("ok", false)), "Kernel boots cleanly (%s)" % slot_name, bres)
	k.set_process(false)
	if k.player_controller != null:
		k.player_controller.set_process(false)
	return k


func _close_kernel(k: Node) -> void:
	if k != null and is_instance_valid(k):
		if k.resident_gateway != null and k.resident_gateway.vision != null:
			k.resident_gateway.vision.dispose_all()
		k.shutdown_kernel()
		root.remove_child(k)
		k.free()
	await process_frame
	await process_frame


func _click_pos(pos: Vector2) -> InputEventMouseButton:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = pos
	return ev


func _run() -> void:
	print("=== MaiValley Phase 2A & 2B Shared Homestead Storage & Unified Materials Check ===")
	var tmp_root := "user://isle_shared_stor_test_%d_%d" % [int(Time.get_unix_time_from_system()), OS.get_process_id()]
	var slot_name := "shared_stor"
	var k := _boot_kernel(slot_name, tmp_root)

	k.ui_root.onboarding_ui.chosen_lake = true
	k._on_checkin_completed("麦麦", "clover", "north", 1)
	k.ui_root.dialogue.close_dialogue()
	if k.villagers.cabin_pending:
		var cb_r: Dictionary = k._do_place_partner_cabin(k.tile_map.get_plaza_cabin_cell(), false)
		_assert(bool(cb_r.get("ok", false)), "0.1 Partner cabin placed on plaza", cb_r)
	var tent_site: Vector2i = k._find_pitch_tent_site_near_player()
	if tent_site.x < 0:
		tent_site = IsleOnboardingScript.find_starter_site(k.tile_map)
	_assert(tent_site.x >= 0 and k._do_pitch_tent(tent_site), "0.2 Hero starter tent pitched")
	await process_frame
	if k.autonomy.is_partner_in_cabin("starter_uchi"):
		k.autonomy.emerge_partner_from_cabin("starter_uchi", k.world_props, 0.0)

	# Upgrade home_clover to stage 1 (80 cap) and unlock island designer so we can build 2nd house & a stage-0 tent
	var prep_r: Dictionary = k.session.commit_op("system", "ss_setup_homes", func() -> Dictionary:
		k.onboarding.relocation_paid = true
		k.island_eval.island_designer_unlocked = true
		k.onboarding.unlock_app("designer")
		var up1: Dictionary = k.home.request_house_upgrade(k.onboarding, true, k.tile_map, k.nook_miles)
		if not bool(up1.get("ok", false)):
			return up1
		k.diy.unlock_chef_recipes(k.db, k.nook_miles)
		return {"ok": true}
	)
	_assert(bool(prep_r.get("ok", false)) and k.home.stage == 1, "0.3 home_clover upgraded to stage 1 (80 cap)", prep_r)

	# Create 3rd resident 阿蓝 & build 2nd stage-1 house (hid2) + a 3rd stage-0 tent (hid3) for tent-exclusion checks
	var cr3: Dictionary = k.create_resident("阿蓝", _sample_recipe(77), "classic", "home_clover")
	_assert(bool(cr3.get("ok", false)), "0.4 Created 3rd resident 阿蓝", cr3)
	var cid3 := String(cr3.get("char_id", ""))
	var site2 := _find_new_home_site(k, 1)
	_assert(site2.x >= 0, "0.5 Found free site for 2nd stage-1 house")
	var b2: Dictionary = k.build_new_home_op(site2, 1, cid3, "海风二号屋")
	_assert(bool(b2.get("ok", false)), "0.6 Built 2nd stage-1 house for 阿蓝", b2)
	var hid2 := String(b2.get("home_id", ""))
	var site3 := _find_new_home_site(k, 0, [site2])
	var b3: Dictionary = k.build_new_home_op(site3, 0, "", "旧营地帐篷")
	_assert(bool(b3.get("ok", false)), "0.7 Built stage-0 tent hid3 for tent-exclusion check", b3)
	var hid3 := String(b3.get("home_id", ""))

	var h1: IsleHomeScript = k.get_home_by_id("home_clover")
	var h2: IsleHomeScript = k.get_home_by_id(hid2)
	var h3: IsleHomeScript = k.get_home_by_id(hid3)
	var db: IsleContentDBScript = k.db
	var pk_a: IslePocketsScript = k.get_resident_pockets("clover")
	var pk_b: IslePocketsScript = k.get_resident_pockets("starter_uchi")
	var pk_c: IslePocketsScript = k.get_resident_pockets(cid3)

	# Furnish hid2 with fridge, chest, workbench, stove, chair for indoor interaction tests
	k.session.commit_op("system", "ss_furnish_h2", func() -> Dictionary:
		var rd2 := (h2.rooms["main"] as Dictionary).duplicate(true)
		rd2["items"] = [
			{"uid": "ss_h2_fridge", "id": "furn_retro_fridge", "x2": -4, "z2": -4, "rot": 0, "variant": "", "meta": {}},
			{"uid": "ss_h2_chest", "id": "furn_wooden_trunk", "x2": -2, "z2": -4, "rot": 0, "variant": "", "meta": {}},
			{"uid": "ss_h2_wb", "id": "furn_diy_workbench", "x2": 2, "z2": -4, "rot": 0, "variant": "", "meta": {}},
			{"uid": "ss_h2_stove", "id": "furn_kitchen_stove", "x2": 4, "z2": -4, "rot": 0, "variant": "", "meta": {}},
			{"uid": "ss_h2_chair", "id": "furn_wooden_chair", "x2": 0, "z2": 0, "rot": 0, "variant": "", "meta": {}},
		]
		h2.rooms["main"] = rd2
		var rd1 := (h1.rooms["main"] as Dictionary).duplicate(true)
		rd1["items"] = [
			{"uid": "ss_h1_fridge", "id": "furn_retro_fridge", "x2": -4, "z2": -4, "rot": 0, "variant": "", "meta": {}},
			{"uid": "ss_h1_chest", "id": "furn_wooden_trunk", "x2": -2, "z2": -4, "rot": 0, "variant": "", "meta": {}},
		]
		h1.rooms["main"] = rd1
		return {"ok": true}
	)

	# ==========================================================================
	# 1. Shared Storage & Fridge Aggregation, Capacities, Tent Exclusion & Overflow
	# ==========================================================================
	_clear_pockets(pk_a)
	_clear_pockets(pk_b)
	_clear_pockets(pk_c)
	h1.edit_storage().clear(); h1.fridge_items.clear()
	h2.edit_storage().clear(); h2.fridge_items.clear()
	h3.edit_storage().clear(); h3.fridge_items.clear()

	# Legacy residual item sitting in stage-0 tent h3 + legacy untagged items in h1 (no deposited_by!)
	h3.edit_storage().append({"id": "clay", "qty": 3, "durability": 0, "variant": "", "meta": {}})
	h1.edit_storage().append({"id": "wood_normal", "qty": 2, "durability": 0, "variant": "", "meta": {}})
	h1.fridge_items.append({"id": "fruit_apple", "qty": 2, "durability": 0, "variant": "", "meta": {}})

	var all_homes: Array = k.get_shared_storage_homes(h1)
	_assert(all_homes.size() == 3 and all_homes[0] == h1, "1.1 collect_player_homes returns [h1, h2, h3] with preferred home first", all_homes.size())
	_assert(IsleHomesteadStorageScript.get_total_storage_capacity(all_homes) == 160, "1.2 Shared storage capacity sums stage>=1 homes only (80+80=160, ignores stage-0 tent)", IsleHomesteadStorageScript.get_total_storage_capacity(all_homes))
	_assert(IsleHomesteadStorageScript.get_total_storage_used(all_homes) == 2, "1.3 Shared storage used includes legacy stage-0 tent residual item (1+1=2)", IsleHomesteadStorageScript.get_total_storage_used(all_homes))
	_assert(IsleHomesteadStorageScript.get_total_fridge_capacity(all_homes) == 80, "1.4 Shared fridge capacity sums 40*2=80 across two stage>=1 homes", IsleHomesteadStorageScript.get_total_fridge_capacity(all_homes))

	# Clover deposits wood_normal x4 & crop_carrot x2 in home_clover
	k.take_player_control("clover")
	pk_a.add_item("wood_normal", 4)
	pk_a.add_item("crop_carrot", 2)
	k.ui_root.open_home("storage", "home_clover")
	k._on_home_deposit(_find_slot_idx(pk_a, "wood_normal"))
	k.ui_root.open_home("fridge", "home_clover")
	k._on_home_fridge_deposit(_find_slot_idx(pk_a, "crop_carrot"))
	k.ui_root.close_all_modals(true)

	# cid3 deposits wood_normal x6 & crop_carrot x3 in hid2
	k.take_player_control(cid3)
	pk_c.add_item("wood_normal", 6)
	pk_c.add_item("crop_carrot", 3)
	k.ui_root.open_home("storage", hid2)
	k._on_home_deposit(_find_slot_idx(pk_c, "wood_normal"))
	k.ui_root.open_home("fridge", hid2)
	k._on_home_fridge_deposit(_find_slot_idx(pk_c, "crop_carrot"))
	k.ui_root.close_all_modals(true)

	# Verify exact depositor tagging inside underlying home arrays
	var h1_clover_wood := 0
	var h1_untagged_wood := 0
	for st_v in h1.storage_items:
		if String(st_v.get("id", "")) == "wood_normal":
			var dep_s := IsleHomesteadStorageScript.get_entry_depositor(st_v)
			if dep_s == "clover":
				h1_clover_wood += int(st_v.get("qty", 0))
			elif dep_s.is_empty():
				h1_untagged_wood += int(st_v.get("qty", 0))
	var h2_c3_wood := 0
	for st_v2 in h2.storage_items:
		if String(st_v2.get("id", "")) == "wood_normal" and IsleHomesteadStorageScript.get_entry_depositor(st_v2) == cid3:
			h2_c3_wood += int(st_v2.get("qty", 0))
	_assert(h1_clover_wood == 4 and h1_untagged_wood == 2 and h2_c3_wood == 6, "1.5 Underlying storage preserves distinct depositor stacks (clover=4, untagged=2, cid3=6)", [h1_clover_wood, h1_untagged_wood, h2_c3_wood])

	# Partner (starter_uchi, living in partner_cabin) opens shared storage & sees merged wood_normal x12 + clay x3 (from stage-0 tent)!
	k.take_player_control("starter_uchi")
	k.ui_root.open_home("storage", "home_clover")
	var hm = k.ui_root.home_modal
	_assert(hm.is_open, "1.6 starter_uchi (partner_cabin) opens shared homestead storage cleanly")
	var all_entries: Array[Dictionary] = hm.get_visible_storage_entries()
	var merged_wood_qty := 0
	var legacy_clay_qty := 0
	var legacy_clay_idx := -1
	for ei in range(all_entries.size()):
		var ent := all_entries[ei]
		if String(ent.get("id", "")) == "wood_normal":
			merged_wood_qty += int(ent.get("qty", 0))
		elif String(ent.get("id", "")) == "clay":
			legacy_clay_qty += int(ent.get("qty", 0))
			legacy_clay_idx = ei
	_assert(merged_wood_qty == 12 and legacy_clay_qty == 3, "1.7 starter_uchi sees merged wood_normal(12) across homes + legacy tent clay(3)", [merged_wood_qty, legacy_clay_qty])

	# Withdrawing legacy tent clay strips deposited_by & succeeds cleanly
	k._on_home_withdraw(legacy_clay_idx)
	_assert(pk_b.count_item("clay") == 1 and _count_item_in_list(h3.storage_items, "clay") == 2, "1.8 Withdrawing legacy item from stage-0 tent succeeds cleanly", [pk_b.count_item("clay"), _count_item_in_list(h3.storage_items, "clay")])

	# Overflow deposit test: fill h1 to 80/80, then deposit from starter_uchi while h1 is preferred -> spills into h2 (NEVER h3 tent!)
	var h1_backup_ov := h1.storage_items.duplicate(true)
	var h3_before_ov := h3.storage_items.size()
	while h1.storage_items.size() < h1.get_storage_capacity():
		h1.edit_storage().append({"id": "furn_wooden_chair", "qty": 1, "durability": 0, "variant": "", "meta": {"fill": h1.storage_items.size()}})
	pk_b.add_item("stone", 5)
	k._on_home_deposit(_find_slot_idx(pk_b, "stone"))
	var spilled_to_h2 := false
	for sv_ov in h2.storage_items:
		if String(sv_ov.get("id", "")) == "stone" and IsleHomesteadStorageScript.get_entry_depositor(sv_ov) == "starter_uchi":
			spilled_to_h2 = true
			break
	_assert(spilled_to_h2 and h3.storage_items.size() == h3_before_ov, "1.9 Full h1 storage spills starter_uchi deposit into h2 (stage>=1) and NEVER into stage-0 tent h3")
	h1.edit_storage().assign(h1_backup_ov)
	# Remove starter_uchi's spilled stone from h2 for clean filter assertions
	var h2_clean: Array[Dictionary] = []
	for sv_c in h2.storage_items:
		if String(sv_c.get("id", "")) != "stone":
			h2_clean.append(sv_c)
	h2.edit_storage().assign(h2_clean)
	_clear_pockets(pk_b)

	# ==========================================================================
	# 2. Depositor Filter Cycle (全部 / 麦麦 / 搭档 / 阿蓝 / 未标记) + Exact Withdrawal
	# ==========================================================================
	hm.set_depositor_filter("all")
	var cycled_ids: Array[String] = [hm.get_depositor_filter()]
	for _step in range(10):
		var nxt: String = hm.cycle_depositor_filter()
		if nxt == "all":
			break
		cycled_ids.append(nxt)
	_assert(cycled_ids.has("all") and cycled_ids.has("clover") and cycled_ids.has("starter_uchi") and cycled_ids.has(cid3) and cycled_ids.has("untagged"), "2.1 Depositor filter cycles all residents + untagged cleanly", cycled_ids)

	hm.set_depositor_filter("clover")
	var cl_wood := _count_item_in_list(hm.get_visible_storage_entries(), "wood_normal")
	hm.set_depositor_filter(cid3)
	var c3_wood := _count_item_in_list(hm.get_visible_storage_entries(), "wood_normal")
	hm.set_depositor_filter("untagged")
	var ut_wood := _count_item_in_list(hm.get_visible_storage_entries(), "wood_normal")
	_assert(cl_wood == 4 and c3_wood == 6 and ut_wood == 2, "2.2 Storage depositor filters isolate clover(4), cid3(6), untagged(2) with zero misattribution", [cl_wood, c3_wood, ut_wood])

	# Withdraw 1 wood_normal while filtered to cid3 -> deducts from h2 (cid3's share), strips deposited_by so it stacks with pocket wood!
	pk_b.add_item("wood_normal", 2)
	hm.set_depositor_filter(cid3)
	var c3_wood_idx := -1
	for ei2 in range(hm.get_visible_storage_entries().size()):
		if String(hm.get_visible_storage_entries()[ei2].get("id", "")) == "wood_normal":
			c3_wood_idx = ei2
			break
	_assert(c3_wood_idx >= 0, "2.3 Found cid3 wood_normal card under cid3 filter")
	k._on_home_withdraw(c3_wood_idx)
	_assert(pk_b.count_item("wood_normal") == 3 and pk_b.count_used_slots() == 1, "2.4 Withdrawn wood strips deposited_by and merges into existing pocket stack (1 slot, qty=3)", [pk_b.count_item("wood_normal"), pk_b.count_used_slots()])
	_assert(_count_item_in_list(h2.storage_items, "wood_normal") == 5 and _count_item_in_list(h1.storage_items, "wood_normal") == 6, "2.5 Filtered withdrawal deducted strictly from cid3's h2 stack (6->5), leaving h1 untouched")

	# Fridge depositor filter check (clover=2 carrots, cid3=3 carrots, untagged=2 apples)
	k.ui_root.open_home("fridge", "home_clover")
	hm.set_depositor_filter("all")
	var fr_all_carrots := _count_item_in_list(hm.get_visible_storage_entries(), "crop_carrot")
	var fr_all_apples := _count_item_in_list(hm.get_visible_storage_entries(), "fruit_apple")
	hm.set_depositor_filter("clover")
	var fr_cl_carrots := _count_item_in_list(hm.get_visible_storage_entries(), "crop_carrot")
	hm.set_depositor_filter(cid3)
	var fr_c3_carrots := _count_item_in_list(hm.get_visible_storage_entries(), "crop_carrot")
	hm.set_depositor_filter("untagged")
	var fr_ut_apples := _count_item_in_list(hm.get_visible_storage_entries(), "fruit_apple")
	var fr_ut_carrots := _count_item_in_list(hm.get_visible_storage_entries(), "crop_carrot")
	_assert(fr_all_carrots == 5 and fr_all_apples == 2 and fr_cl_carrots == 2 and fr_c3_carrots == 3 and fr_ut_apples == 2 and fr_ut_carrots == 0, "2.6 Fridge depositor filters isolate clover(2), cid3(3), untagged(2 apples, 0 carrots)", [fr_all_carrots, fr_all_apples, fr_cl_carrots, fr_c3_carrots, fr_ut_apples, fr_ut_carrots])
	hm.close_modal()

	# ==========================================================================
	# 3. Permission Separation (Shared Storage Access != House Renovation/Decor)
	# ==========================================================================
	k.take_player_control("clover")
	var ent_h2: Dictionary = k.enter_player_home("main", hid2)
	_assert(bool(ent_h2.get("ok", false)), "3.1 Non-resident Clover enters cid3's house hid2")
	await process_frame
	var fr_ent: Dictionary = k.interior_stage.get_furniture_entry("ss_h2_fridge")
	var ch_ent: Dictionary = k.interior_stage.get_furniture_entry("ss_h2_chest")
	var fr_acts: Array = k.resolve_world_actions({"ok": true, "indoor": true, "pos": fr_ent.get("world_pos", Vector3.ZERO)})
	var ch_acts: Array = k.resolve_world_actions({"ok": true, "indoor": true, "pos": ch_ent.get("world_pos", Vector3.ZERO)})
	var fr_kinds := fr_acts.map(func(a): return String((a as Dictionary).get("kind", "")))
	var ch_kinds := ch_acts.map(func(a): return String((a as Dictionary).get("kind", "")))
	_assert(fr_kinds.has("open_fridge") and not fr_kinds.has("open_decor_mode") and not fr_kinds.has("indoor_stow_uid"), "3.2 Non-resident Clover inside hid2 gets open_fridge but NO decor/stow", fr_kinds)
	_assert(ch_kinds.has("open_home_storage") and not ch_kinds.has("open_decor_mode") and not ch_kinds.has("indoor_stow_uid"), "3.3 Non-resident Clover inside hid2 gets open_home_storage but NO decor/stow", ch_kinds)

	k.ui_root.open_home("upgrade", hid2)
	_assert(not k.ui_root.is_modal_open("home_modal"), "3.4 Direct open_home('upgrade', hid2) blocked for non-resident Clover")
	k.ui_root.open_renovation("structure", hid2)
	_assert(not k.ui_root.is_modal_open("renovation_modal"), "3.5 Direct open_renovation blocked for non-resident Clover on hid2")
	k.ui_root.open_decor_mode()
	_assert(not k.ui_root.is_modal_open("decor_ui"), "3.6 Direct open_decor_mode blocked for non-resident Clover in hid2")

	# Open shared storage in hid2 -> succeeds, but clicking [改建] tab & [布置房间] button inside modal are both blocked!
	k.ui_root.open_home("storage", hid2)
	_assert(hm.is_open and hm.home == h2, "3.7 Non-resident Clover opens shared storage inside hid2 cleanly")
	hm.size = Vector2(660, 414)
	hm._compute_layout()
	hm._gui_input(_click_pos(hm._tab_rects[2].get_center()))
	_assert(hm._tab == "storage", "3.8 Clicking '改建' tab inside modal stays blocked on non-resident house", hm._tab)
	hm._gui_input(_click_pos(hm._enter_3d_rect.get_center()))
	_assert(hm.is_open and not k.ui_root.is_modal_open("decor_ui"), "3.9 Clicking '布置房间' button inside modal stays blocked on non-resident house")
	hm.close_modal()
	k.exit_interior()
	await process_frame

	# Non-hero resident (starter_uchi) enters home_clover -> can access fridge/storage, blocked from upgrade/decor!
	k.indoor_world.enter_home_for(k, "starter_uchi", "home_clover", "main", "front", true)
	k.take_player_control("starter_uchi")
	k.set_view_resident("starter_uchi", true)
	await process_frame
	var h1_fr_ent: Dictionary = k.interior_stage.get_furniture_entry("ss_h1_fridge")
	var h1_fr_acts: Array = k.resolve_world_actions({"ok": true, "indoor": true, "pos": h1_fr_ent.get("world_pos", Vector3.ZERO)})
	var h1_fr_kinds := h1_fr_acts.map(func(a): return String((a as Dictionary).get("kind", "")))
	_assert(h1_fr_kinds.has("open_fridge") and not h1_fr_kinds.has("open_decor_mode"), "3.10 Non-resident starter_uchi in home_clover gets open_fridge but NO decor", h1_fr_kinds)
	k.ui_root.open_home("upgrade", "home_clover")
	_assert(not k.ui_root.is_modal_open("home_modal"), "3.11 Non-resident starter_uchi blocked from opening upgrade on home_clover")
	k.ui_root.open_home("fridge", "home_clover")
	_assert(hm.is_open, "3.12 Non-resident starter_uchi opens shared fridge in home_clover cleanly")
	hm.close_modal()
	k.indoor_world.exit_home_for(k, "starter_uchi", true)
	k.set_view_resident("starter_uchi", true)
	await process_frame

	# Ephemeral/away-from-island isolation check
	k.session.is_ephemeral_scene = true
	_assert(not k.can_actor_access_shared_storage("starter_uchi") and k.get_shared_homes_for_materials("starter_uchi").is_empty(), "3.13 Away/ephemeral scene revokes shared storage access and material homes")
	k.session.is_ephemeral_scene = false

	# ==========================================================================
	# 4. Phase 2B Unified Material Pulling, Priority, Locks, Harbor Gift Taint,
	#    Overflow, Disk-Fault Rollback, BuildMaterials, Gateway & Autonomy
	# ==========================================================================
	var po: Vector2i = k.tile_map.get_plaza_origin()
	var wb_cell := Vector2i(-1, -1)
	var stv_cell := Vector2i(-1, -1)
	for dz in range(-6, 7):
		for dx in range(-6, 7):
			var cc := po + Vector2i(dx, dz)
			if k.tile_map.in_bounds(cc.x, cc.y) and k.tile_map.get_walkable_land(cc.x, cc.y) and k.tile_map.get_any_placement_at(cc.x, cc.y).is_empty():
				if wb_cell.x < 0:
					wb_cell = cc
				elif stv_cell.x < 0 and cc != wb_cell:
					stv_cell = cc
					break
		if stv_cell.x >= 0:
			break
	k.tile_map.add_placement({"id": "ss_wb_out", "kind": "furniture", "item_id": "furn_diy_workbench", "cx": wb_cell.x, "cz": wb_cell.y, "w": 1, "h": 1, "blocking": true, "meta": {}})
	k.tile_map.add_placement({"id": "ss_stove_out", "kind": "furniture", "item_id": "furn_kitchen_stove", "cx": stv_cell.x, "cz": stv_cell.y, "w": 1, "h": 1, "blocking": true, "meta": {}})
	var wb_world: Vector3 = k.tile_map.cell_center_world(wb_cell.x, wb_cell.y)
	var stv_world: Vector3 = k.tile_map.cell_center_world(stv_cell.x, stv_cell.y)

	# 4A: starter_uchi (lives in partner_cabin) + clover (helper) crafts diy_wooden_chair (cost 6 wood_normal):
	# Priority: self(1) -> helper(2) -> h1 storage(2) -> h2 storage(2, harbor_gift=true!), skipping ALL locked stacks!
	k.take_player_control("starter_uchi")
	_place_actor_near_world(k, "starter_uchi", wb_world + Vector3(0.0, 0.0, 1.0))
	var team_r: Dictionary = k.request_resident_help("clover")
	_assert(bool(team_r.get("ok", false)) and k.resident_helper_cid() == "clover", "4.1 Paired starter_uchi (leader) with clover (helper)", team_r)

	_clear_pockets(pk_a); _clear_pockets(pk_b); _clear_pockets(pk_c)
	h1.edit_storage().clear(); h1.fridge_items.clear()
	h2.edit_storage().clear(); h2.fridge_items.clear()
	h3.edit_storage().clear(); h3.fridge_items.clear()

	pk_b.add_item("wood_normal", 1)
	pk_b.add_item("wood_normal", 5, -1, "", {"locked": true})
	pk_a.add_item("wood_normal", 2)
	pk_a.add_item("wood_normal", 5, -1, "", {"locked": true})
	h1.edit_storage().append({"id": "wood_normal", "qty": 2, "durability": 0, "variant": "", "meta": {"deposited_by": "clover"}})
	h1.edit_storage().append({"id": "wood_normal", "qty": 5, "durability": 0, "variant": "", "meta": {"locked": true}})
	h2.edit_storage().append({"id": "wood_normal", "qty": 2, "durability": 0, "variant": "", "meta": {"deposited_by": cid3, "harbor_gift": true, "sell_price_override": 0}})
	h2.edit_storage().append({"id": "wood_normal", "qty": 5, "durability": 0, "variant": "", "locked": true, "meta": {}})

	k.ui_root.open_diy(true, "housewares", "workbench")
	var dm = k.ui_root.diy_modal
	_assert(dm.get_preview_unlocked_count("wood_normal") == 7, "4.2 DIY preview sums self(1)+helper(2)+h1(2)+h2(2)=7 and skips ALL locked stacks", dm.get_preview_unlocked_count("wood_normal"))
	_assert(dm.get_max_craftable("diy_wooden_chair") == 1, "4.3 starter_uchi max_craftable=1 across shared homes", dm.get_max_craftable("diy_wooden_chair"))

	# Disk-fault rollback test BEFORE actual craft
	var snap_b := pk_b.to_dict()
	var snap_a := pk_a.to_dict()
	var snap_h1 := h1.storage_items.duplicate(true)
	var snap_h2 := h2.storage_items.duplicate(true)
	k.save_store._test_fail_before_rename = true
	k._on_diy_craft("diy_wooden_chair", 1)
	k.save_store._test_fail_before_rename = false
	_assert(pk_b.to_dict() == snap_b and pk_a.to_dict() == snap_a and h1.storage_items == snap_h1 and h2.storage_items == snap_h2, "4.4 Disk-fault rollback restores pockets + helper + BOTH homes 1:1")

	# Actual craft: deducts self(1->0), helper(2->0), h1(2->0), h2(2->1) and propagates 0G harbor_gift taint!
	k._on_diy_craft("diy_wooden_chair", 1)
	_assert(pk_b.count_item("wood_normal") == 5 and pk_a.count_item("wood_normal") == 5, "4.5 Self & helper unlocked wood consumed while locked stacks(5 each) untouched", [pk_b.count_item("wood_normal"), pk_a.count_item("wood_normal")])
	_assert(_count_item_in_list(h1.storage_items, "wood_normal") == 5 and _count_item_in_list(h2.storage_items, "wood_normal") == 6, "4.6 h1 unlocked(2->0) drained before h2 unlocked(2->1), all locked(5 each) untouched", [_count_item_in_list(h1.storage_items, "wood_normal"), _count_item_in_list(h2.storage_items, "wood_normal")])
	var ch_slot := pk_b.get_slot(_find_slot_idx(pk_b, "furn_wooden_chair"))
	_assert(not ch_slot.is_empty() and IslePocketsScript.is_harbor_gift_slot(ch_slot), "4.7 Crafted chair inherits 0G harbor_gift taint from h2 shared storage", ch_slot)
	dm.close_modal()

	# 4B: Cooking priority (self -> helper -> shared fridge across h1/h2 -> shared storage across h1/h2) + full-pocket overflow!
	_place_actor_near_world(k, "starter_uchi", stv_world + Vector3(0.0, 0.0, 1.0))
	_clear_pockets(pk_a); _clear_pockets(pk_b)
	h1.edit_storage().clear(); h1.fridge_items.clear()
	h2.edit_storage().clear(); h2.fridge_items.clear()
	# Fill all 20 slots of starter_uchi pockets with stone x1 so cooked output MUST overflow into shared fridge!
	for si_f in range(pk_b.capacity):
		pk_b.edit_slots()[si_f] = {"id": "stone", "qty": 1, "durability": 0, "variant": "", "meta": {}}
	pk_a.add_item("crop_carrot", 1)
	h2.fridge_items.append({"id": "crop_carrot", "qty": 1, "durability": 0, "variant": "", "meta": {"deposited_by": cid3}})
	h2.fridge_items.append({"id": "crop_carrot", "qty": 4, "durability": 0, "variant": "", "locked": true, "meta": {}})
	h1.edit_storage().append({"id": "crop_carrot", "qty": 2, "durability": 0, "variant": "", "meta": {}})
	h2.edit_storage().append({"id": "food_flour", "qty": 1, "durability": 0, "variant": "", "meta": {"deposited_by": cid3}})

	k.ui_root.open_diy(true, "cooking_book", "stove")
	_assert(dm.get_preview_unlocked_count("crop_carrot", true) == 4 and dm.get_preview_unlocked_count("food_flour", true) == 1, "4.8 Stove preview aggregates helper + h2 fridge + h1/h2 storage while skipping locked fridge", [dm.get_preview_unlocked_count("crop_carrot", true), dm.get_preview_unlocked_count("food_flour", true)])
	k._on_diy_craft("diy_cook_carrot_potage", 1)
	_assert(pk_a.count_item("crop_carrot") == 0 and _count_item_in_list(h2.fridge_items, "crop_carrot") == 4 and _count_item_in_list(h1.storage_items, "crop_carrot") == 2 and _count_item_in_list(h2.storage_items, "food_flour") == 0, "4.9 Cooking drained helper(1) + h2 fridge(1) BEFORE h1 storage(still 2), skipped locked(4), pulled flour from h2 storage")
	var ov_dish_found := false
	for ft_ov in h1.fridge_items:
		if String(ft_ov.get("id", "")) == "dish_carrot_potage" and IsleHomesteadStorageScript.get_entry_depositor(ft_ov) == "starter_uchi":
			ov_dish_found = true
			break
	_assert(ov_dish_found, "4.10 Full-pocket cooked dish overflowed cleanly into shared fridge tagged deposited_by='starter_uchi'", h1.fridge_items)

	# Freeform cooking across shared fridge/storage with harbor_gift taint!
	_clear_pockets(pk_b); _clear_pockets(pk_a)
	h1.fridge_items.clear(); h2.fridge_items.clear()
	h1.edit_storage().clear(); h2.edit_storage().clear()
	h2.fridge_items.append({"id": "crop_tomato", "qty": 2, "durability": 0, "variant": "", "meta": {"harbor_gift": true, "sell_price_override": 0}})
	k._on_diy_custom_craft({
		"kind": "freeform_cook",
		"method": "stew",
		"glaze": "cream",
		"seed": 1,
		"ingredients": {"crop_tomato": 2},
		"dish_name": "共享番茄浓汤",
		"save_recipe": false,
		"bound_cid": "starter_uchi",
		"bound_control_seq": k.control_switch_seq,
	})
	var ff_idx := _find_slot_idx(pk_b, IsleProceduralCookingScript.CUSTOM_DISH_ITEM_ID)
	_assert(ff_idx >= 0 and IslePocketsScript.is_harbor_gift_slot(pk_b.get_slot(ff_idx)), "4.11 Freeform cooking pulled shared h2 fridge tomato & propagated 0G harbor_gift taint", pk_b.get_slot(ff_idx))
	dm.close_modal()
	k.end_resident_help()

	# 4C: IsleBuildMaterials multi-home deduction + atomic refund across pockets -> h1 -> h2
	_clear_pockets(pk_a)
	h1.edit_storage().clear(); h2.edit_storage().clear()
	pk_a.add_item("stone", 1)
	h1.edit_storage().append({"id": "stone", "qty": 2, "durability": 0, "variant": "", "meta": {"deposited_by": "clover"}})
	h2.edit_storage().append({"id": "stone", "qty": 3, "durability": 0, "variant": "", "meta": {"deposited_by": cid3}})
	h2.edit_storage().append({"id": "stone", "qty": 4, "durability": 0, "variant": "", "meta": {"locked": true}})
	var ledger := IsleBuildMaterialsScript.new(pk_a, [h1, h2])
	_assert(ledger.available("stone") == 6, "4.12 IsleBuildMaterials sums pocket(1)+h1(2)+h2(3)=6 and skips locked(4)", ledger.available("stone"))
	var bm_snap := [pk_a.to_dict(), h1.storage_items.duplicate(true), h2.storage_items.duplicate(true)]
	var pay := ledger.consume_build_materials({"stone": 5})
	_assert(bool(pay.get("ok", false)) and pk_a.count_item("stone") == 0 and _count_item_in_list(h1.storage_items, "stone") == 0 and _count_item_in_list(h2.storage_items, "stone") == 5, "4.13 IsleBuildMaterials consumes pocket->h1->h2 strictly and preserves locked(4)")
	var ref_r := ledger.consume_build_materials({"stone": -5}, pay["receipt"] as Array)
	_assert(bool(ref_r.get("ok", false)) and [pk_a.to_dict(), h1.storage_items, h2.storage_items] == bm_snap, "4.14 IsleBuildMaterials refund restores exact stacks across pockets, h1, and h2")

	# 4D: Agent Gateway craft_diy uses shared homes (when use_home_storage=true) and NEVER helper pockets
	k.release_player_control_of("starter_uchi")
	_clear_pockets(pk_b); _clear_pockets(pk_a)
	h1.edit_storage().clear(); h2.edit_storage().clear()
	h1.edit_storage().append({"id": "wood_normal", "qty": 3, "durability": 0, "variant": "", "meta": {}})
	h2.edit_storage().append({"id": "wood_normal", "qty": 3, "durability": 0, "variant": "", "meta": {}})
	_place_actor_near_world(k, "starter_uchi", wb_world + Vector3(0.0, 0.0, 1.0))
	var gw_r: Dictionary = k.resident_gateway._exec_craft_diy("starter_uchi", {"recipe_id": "diy_wooden_chair", "qty": 1, "use_home_storage": true})
	_assert(bool(gw_r.get("ok", false)) and pk_b.count_item("furn_wooden_chair") == 1 and _count_item_in_list(h1.storage_items, "wood_normal") == 0 and _count_item_in_list(h2.storage_items, "wood_normal") == 0, "4.15 Gateway craft_diy pulls across shared h1+h2 storages cleanly", gw_r)

	# 4E: Autonomous fridge foraging (IsleHeroLife._fridge_meal) pulls across shared homes and NEVER touches locked food!
	_clear_pockets(pk_b)
	h1.fridge_items.clear(); h2.fridge_items.clear()
	h1.fridge_items.append({"id": "fruit_apple", "qty": 2, "durability": 0, "variant": "", "locked": true, "meta": {}})
	h2.fridge_items.append({"id": "fruit_pear", "qty": 2, "durability": 0, "variant": "", "meta": {"locked": true}})
	var meal_locked: Dictionary = k.hero_life._fridge_meal(k, "starter_uchi", pk_b)
	_assert(meal_locked.is_empty(), "4.16 Autonomous _fridge_meal refuses top-level and meta-locked food across all fridges", meal_locked)
	h2.fridge_items.append({"id": "fruit_apple", "qty": 1, "durability": 0, "variant": "", "meta": {"deposited_by": cid3}})
	var meal_ok: Dictionary = k.hero_life._fridge_meal(k, "starter_uchi", pk_b)
	_assert(bool(meal_ok.get("ok", false)) and _count_item_in_list(h1.fridge_items, "fruit_apple") == 2 and _count_item_in_list(h2.fridge_items, "fruit_pear") == 2 and _count_item_in_list(h2.fridge_items, "fruit_apple") == 0, "4.17 Autonomous _fridge_meal eats unlocked h2 apple and leaves locked h1/h2 food untouched", meal_ok)

	# ==========================================================================
	# 5. Moving, Co-Living, v9 Save/Reload Roundtrip, & 4-Res UI Layout Gate
	# ==========================================================================
	k.take_player_control("clover")
	_clear_pockets(pk_a); _clear_pockets(pk_c)
	h1.edit_storage().clear(); h2.edit_storage().clear()
	h1.fridge_items.clear(); h2.fridge_items.clear()
	# Seed shared depositor items (deposited_by=cid3) AND an explicit personal item (personal_owner=cid3) in h2
	k.session.commit_op("system", "ss_seed_move_and_save", func() -> Dictionary:
		h1.edit_storage().append({"id": "wood_normal", "qty": 4, "durability": 0, "variant": "", "meta": {"deposited_by": "clover"}})
		h1.edit_storage().append({"id": "stone", "qty": 3, "durability": 0, "variant": "", "meta": {}})
		h2.edit_storage().append({"id": "wood_normal", "qty": 5, "durability": 0, "variant": "", "meta": {"deposited_by": cid3}})
		h2.edit_storage().append({"id": "furn_wooden_table", "qty": 1, "durability": 0, "variant": "", "meta": {"personal_owner": cid3, "tag": "c3_personal"}})
		h2.fridge_items.append({"id": "crop_carrot", "qty": 3, "durability": 0, "variant": "", "meta": {"deposited_by": cid3}})
		return {"ok": true}
	)
	# Move cid3 from hid2 into home_clover (co-living with Clover!)
	var mv_co: Dictionary = k.housing.move_resident_home(k, "clover", cid3, "home_clover", true)
	_assert(bool(mv_co.get("ok", false)) and k.get_resident_home_id(cid3) == "home_clover", "5.1 cid3 moves into home_clover for co-living cleanly", mv_co)
	# Explicit personal item moved to h1, while shared deposited_by=cid3 stock stayed safely in h2 (zero loss/duplication!)
	var total_wood_after_move := _count_item_in_list(h1.storage_items, "wood_normal") + _count_item_in_list(h2.storage_items, "wood_normal")
	var personal_in_h1 := false
	for sv_p in h1.storage_items:
		var md_p: Dictionary = sv_p.get("meta", {}) as Dictionary if (sv_p.get("meta") is Dictionary) else {}
		if String(md_p.get("tag", "")) == "c3_personal":
			personal_in_h1 = true
			break
	_assert(total_wood_after_move == 9 and personal_in_h1 and _count_item_in_list(h2.fridge_items, "crop_carrot") == 3, "5.2 Moving preserves exact shared wood(9), fridge carrot(3), and transfers personal_owner item", [total_wood_after_move, personal_in_h1])

	# Save/Reload v9 roundtrip
	await _close_kernel(k)
	k = _boot_kernel(slot_name, tmp_root)
	_assert(not k.session.read_only, "5.3 Reloaded v9 save with deposited_by metadata is NOT read-only")
	var h1_re: IsleHomeScript = k.get_home_by_id("home_clover")
	var h2_re: IsleHomeScript = k.get_home_by_id(hid2)
	var re_homes: Array = k.get_shared_storage_homes(h1_re)
	var re_all := IsleHomesteadStorageScript.build_storage_entries(re_homes, k.db, "all", "all")
	var re_cl := IsleHomesteadStorageScript.build_storage_entries(re_homes, k.db, "all", "clover")
	var re_c3 := IsleHomesteadStorageScript.build_storage_entries(re_homes, k.db, "all", cid3)
	var re_ut := IsleHomesteadStorageScript.build_storage_entries(re_homes, k.db, "all", "untagged")
	_assert(_count_item_in_list(re_all, "wood_normal") == 9 and _count_item_in_list(re_cl, "wood_normal") == 4 and _count_item_in_list(re_c3, "wood_normal") == 5 and _count_item_in_list(re_ut, "stone") == 3, "5.4 Depositor provenance & untagged stock survive v9 save/reload 100% intact", [_count_item_in_list(re_all, "wood_normal"), _count_item_in_list(re_cl, "wood_normal"), _count_item_in_list(re_c3, "wood_normal"), _count_item_in_list(re_ut, "stone")])

	# 4-Resolution UI Layout Audit (1320x828, 660x414, 640x360, 540x360, 440x276)
	k.take_player_control("clover")
	k.ui_root.open_home("storage", "home_clover")
	var hm2 = k.ui_root.home_modal
	for vp_sz: Vector2 in [Vector2(1320, 828), Vector2(660, 414), Vector2(640, 360), Vector2(540, 360), Vector2(440, 276)]:
		hm2.size = vp_sz
		for tab_s: String in ["storage", "fridge"]:
			hm2.open_modal(tab_s)
			for filt_s: String in ["all", "clover", cid3, "untagged"]:
				hm2.set_depositor_filter(filt_s)
				hm2._compute_layout()
				var pr: Rect2 = hm2.get_panel_rect()
				var dr: Rect2 = hm2._depositor_filter_rect
				var dlbl: String = hm2._depositor_filter_label()
				var fits_vp: bool = pr.has_area() and pr.position.x >= 0.0 and pr.position.y >= 0.0 and pr.end.x <= vp_sz.x and pr.end.y <= vp_sz.y
				var dr_inside := dr.has_area() and pr.encloses(dr)
				var no_card_overlap := true
				for sc_v in hm2._storage_cards:
					if dr.intersects(sc_v["rect"] as Rect2):
						no_card_overlap = false
						break
				var no_tab_overlap := true
				for tr in hm2._tab_rects:
					if dr.intersects(tr as Rect2):
						no_tab_overlap = false
						break
				var txt_fits := M.measure_text_px(dlbl, 12) <= (dr.size.x - 16.0)
				_assert(fits_vp and dr_inside and no_card_overlap and no_tab_overlap and txt_fits, "5.5 HomeModal layout clean at %s tab=%s filt=%s" % [str(vp_sz), tab_s, filt_s], {"pr": pr, "dr": dr, "lbl": dlbl, "tw": M.measure_text_px(dlbl, 12)})
	hm2.close_modal()

	# ==========================================================================
	# 6. P1-07 Shared Fridge/Storage Concurrent Index-Shift Protection
	# ==========================================================================
	var pk_a_re: IslePocketsScript = k.get_resident_pockets("clover")
	_clear_pockets(pk_a_re)
	h1_re.fridge_items.clear()
	h2_re.fridge_items.clear()
	h1_re.fridge_items.append({"id": "fruit_apple", "qty": 1, "durability": 0, "variant": "", "meta": {"deposited_by": "clover"}})
	h1_re.fridge_items.append({"id": "dish_carrot_potage", "qty": 1, "durability": 0, "variant": "", "meta": {"deposited_by": "clover"}})
	h1_re.fridge_items.append({"id": "dish_grilled_lake_trout", "qty": 1, "durability": 0, "variant": "", "meta": {"deposited_by": "clover"}})

	# 6A: Select 2nd item (dish_carrot_potage at idx 1), simulate background resident eating 1st item (fruit_apple)
	# shifting array forward -> direct withdraw using stale index 1 MUST withdraw dish_carrot_potage (NEVER grilled fish)!
	k.ui_root.open_home("fridge", "home_clover")
	hm2.size = Vector2(660, 414)
	hm2._compute_layout()
	_assert(hm2._storage_cards.size() == 3 and String(hm2._storage_cards[1]["id"]) == "dish_carrot_potage", "6.1 Fridge shows [apple, stew, grilled_fish] with stew at idx 1", hm2._storage_cards.map(func(c): return String(c["id"])))
	hm2._gui_input(_click_pos((hm2._storage_cards[1]["rect"] as Rect2).get_center()))
	_assert(hm2._selected_storage_idx == 1 and String(hm2._selected_snapshot.get("id", "")) == "dish_carrot_potage", "6.2 Selected stew fingerprint captured on click", hm2._selected_snapshot)
	# Concurrent resident eats index 0 (fruit_apple) -> array shifts to [stew, grilled_fish]
	h1_re.fridge_items.remove_at(0)
	# Withdraw using stale index 1 before UI redraw!
	k._on_home_fridge_withdraw(1)
	_assert(
		pk_a_re.count_item("dish_carrot_potage") == 1
		and pk_a_re.count_item("dish_grilled_lake_trout") == 0
		and _count_item_in_list(h1_re.fridge_items, "dish_grilled_lake_trout") == 1
		and _count_item_in_list(h1_re.fridge_items, "dish_carrot_potage") == 0,
		"6.3 P1-07 stale idx=1 withdrawal relocated & withdrew stew (NEVER mis-withdrew grilled fish)",
		{"pockets_stew": pk_a_re.count_item("dish_carrot_potage"), "pockets_fish": pk_a_re.count_item("dish_grilled_lake_trout"), "fridge": h1_re.fridge_items}
	)

	# 6B: Same shift followed by clicking the modal CTA button ("取出")
	_clear_pockets(pk_a_re)
	h1_re.fridge_items.clear()
	h1_re.fridge_items.append({"id": "fruit_apple", "qty": 1, "durability": 0, "variant": "", "meta": {"deposited_by": "clover"}})
	h1_re.fridge_items.append({"id": "dish_carrot_potage", "qty": 1, "durability": 0, "variant": "", "meta": {"deposited_by": "clover"}})
	h1_re.fridge_items.append({"id": "dish_grilled_lake_trout", "qty": 1, "durability": 0, "variant": "", "meta": {"deposited_by": "clover"}})
	hm2._compute_layout()
	hm2._gui_input(_click_pos((hm2._storage_cards[1]["rect"] as Rect2).get_center()))
	h1_re.fridge_items.remove_at(0) # Resident eats fruit_apple concurrently
	hm2._gui_input(_click_pos(hm2._cta_rect.get_center()))
	_assert(
		pk_a_re.count_item("dish_carrot_potage") == 1
		and pk_a_re.count_item("dish_grilled_lake_trout") == 0
		and _count_item_in_list(h1_re.fridge_items, "dish_grilled_lake_trout") == 1,
		"6.4 P1-07 CTA click after concurrent shift withdrew exact stew (NEVER grilled fish)",
		{"pockets_stew": pk_a_re.count_item("dish_carrot_potage"), "pockets_fish": pk_a_re.count_item("dish_grilled_lake_trout")}
	)

	# 6C: Selected item itself vanishes concurrently -> returns stock_changed / refuses CTA without touching grilled fish!
	_clear_pockets(pk_a_re)
	h1_re.fridge_items.clear()
	h1_re.fridge_items.append({"id": "fruit_apple", "qty": 1, "durability": 0, "variant": "", "meta": {"deposited_by": "clover"}})
	h1_re.fridge_items.append({"id": "dish_carrot_potage", "qty": 1, "durability": 0, "variant": "", "meta": {"deposited_by": "clover"}})
	h1_re.fridge_items.append({"id": "dish_grilled_lake_trout", "qty": 1, "durability": 0, "variant": "", "meta": {"deposited_by": "clover"}})
	hm2._compute_layout()
	hm2._gui_input(_click_pos((hm2._storage_cards[1]["rect"] as Rect2).get_center()))
	var stale_stew_ent: Dictionary = hm2.get_shared_storage_entry(1)
	h1_re.fridge_items.remove_at(0) # apple eaten
	h1_re.fridge_items.remove_at(0) # stew eaten too! only grilled_fish remains at idx 0
	var vanish_r := IsleHomesteadStorageScript.withdraw_from_shared_fridge(stale_stew_ent, 1, pk_a_re, k.db)
	_assert(not bool(vanish_r.get("ok", true)) and String(vanish_r.get("reason", "")) == "stock_changed", "6.5 P1-07 vanished target returns stock_changed atomically", vanish_r)
	hm2._gui_input(_click_pos(hm2._cta_rect.get_center()))
	_assert(pk_a_re.count_item("dish_grilled_lake_trout") == 0 and h1_re.fridge_items.size() == 1, "6.6 P1-07 CTA refuses vanished selection & leaves grilled fish 100% untouched", h1_re.fridge_items)

	# 6D: Locked stack & other depositor isolation on stale index
	_clear_pockets(pk_a_re)
	h1_re.fridge_items.clear()
	h1_re.fridge_items.append({"id": "fruit_apple", "qty": 1, "durability": 0, "variant": "", "meta": {"deposited_by": "clover"}})
	h1_re.fridge_items.append({"id": "fruit_apple", "qty": 1, "durability": 0, "variant": "", "locked": true, "meta": {"deposited_by": "clover", "locked": true}})
	h1_re.fridge_items.append({"id": "fruit_apple", "qty": 1, "durability": 0, "variant": "", "meta": {"deposited_by": cid3}})
	hm2.set_depositor_filter("clover")
	hm2._compute_layout()
	var cl_unlocked_ent: Dictionary = hm2.get_shared_storage_entry(0)
	h1_re.fridge_items.remove_at(0) # unlocked clover apple eaten; locked clover apple shifts to idx 0, cid3 apple to idx 1!
	var lock_guard_r := IsleHomesteadStorageScript.withdraw_from_shared_fridge(cl_unlocked_ent, 1, pk_a_re, k.db)
	_assert(
		not bool(lock_guard_r.get("ok", true))
		and String(lock_guard_r.get("reason", "")) == "stock_changed"
		and pk_a_re.count_item("fruit_apple") == 0
		and h1_re.fridge_items.size() == 2,
		"6.7 P1-07 stale unlocked clover entry NEVER steals shifted locked stack or other depositor's stack",
		{"res": lock_guard_r, "fridge": h1_re.fridge_items}
	)
	hm2.close_modal()

	# ==========================================================================
	# 7. P1-08 Freshness-bucket identity: fresh vs aging stacks of the same ingredient never cross-match
	# ==========================================================================
	_clear_pockets(pk_a_re)
	h1_re.fridge_items.clear()
	var fresh_md := IsleFoodEcologyScript.make_fresh_meta("fruit_apple", 1, k.db, {"deposited_by": "clover"})
	var fresh_u_arr: Array = fresh_md.get("fresh_u", []) as Array
	_assert(not fresh_u_arr.is_empty(), "7.0 fruit_apple is perishable with fresh_u units", fresh_md)
	var base_life := int(fresh_u_arr[0]) if not fresh_u_arr.is_empty() else 1000
	var fresh_md2 := fresh_md.duplicate(true)
	fresh_md2["fresh_u"] = [base_life - 7]
	var aging_md := fresh_md.duplicate(true)
	aging_md["fresh_u"] = [int(base_life * 0.3)]
	aging_md["fresh_state"] = IsleFoodEcologyScript.STATE_AGING
	var fresh_slot := {"id": "fruit_apple", "qty": 1, "durability": 0, "variant": "", "meta": fresh_md}
	var fresh_slot2 := {"id": "fruit_apple", "qty": 1, "durability": 0, "variant": "", "meta": fresh_md2}
	var aging_slot := {"id": "fruit_apple", "qty": 1, "durability": 0, "variant": "", "meta": aging_md}
	var fp_fresh := IsleHomesteadStorageScript.slot_identity_fingerprint(fresh_slot, k.db)
	var fp_fresh2 := IsleHomesteadStorageScript.slot_identity_fingerprint(fresh_slot2, k.db)
	var fp_aging := IsleHomesteadStorageScript.slot_identity_fingerprint(aging_slot, k.db)
	_assert(fp_fresh == fp_fresh2, "7.1 fingerprint ignores ticking fresh_u seconds within the same bucket", [fp_fresh, fp_fresh2])
	_assert(fp_fresh != fp_aging, "7.2 fingerprint separates fresh vs aging buckets", [fp_fresh, fp_aging])

	# 7B: Fresh apple selected, eaten concurrently -> stale fresh entry must NOT withdraw the aging apple.
	h1_re.fridge_items.append(fresh_slot.duplicate(true))
	h1_re.fridge_items.append(aging_slot.duplicate(true))
	hm2.set_depositor_filter("all")
	k.ui_root.open_home("fridge", "home_clover")
	hm2.size = Vector2(660, 414)
	hm2._compute_layout()
	var fresh_card_idx := -1
	for ci in range(hm2._storage_cards.size()):
		var c_ent: Dictionary = hm2._storage_cards[ci].get("entry", {}) as Dictionary if (hm2._storage_cards[ci].get("entry") is Dictionary) else {}
		if String(c_ent.get("fingerprint", "")) == fp_fresh:
			fresh_card_idx = ci
	_assert(hm2._storage_cards.size() == 2 and fresh_card_idx >= 0, "7.3 fridge lists fresh and aging apples as separate cards", hm2._storage_cards.size())
	if fresh_card_idx >= 0:
		var fresh_rect := hm2._storage_cards[fresh_card_idx]["rect"] as Rect2
		hm2._gui_input(_click_pos(fresh_rect.get_center()))
		var stale_fresh_ent: Dictionary = hm2.get_shared_storage_entry(int(hm2._storage_cards[fresh_card_idx]["idx"]))
		h1_re.fridge_items.remove_at(0) # resident eats the fresh apple
		var fr_guard := IsleHomesteadStorageScript.withdraw_from_shared_fridge(stale_fresh_ent, 1, pk_a_re, k.db)
		_assert(
			not bool(fr_guard.get("ok", true)) and String(fr_guard.get("reason", "")) == "stock_changed"
			and pk_a_re.count_item("fruit_apple") == 0 and h1_re.fridge_items.size() == 1,
			"7.4 stale fresh entry never re-matches the aging apple",
			{"res": fr_guard, "fridge": h1_re.fridge_items}
		)
		# 7C: Second click lands where the aging apple now sits -> only re-selects, never withdraws.
		hm2._compute_layout()
		var aging_rect := hm2._storage_cards[0]["rect"] as Rect2
		var dbl := _click_pos(aging_rect.get_center())
		dbl.double_click = true
		hm2._gui_input(dbl)
		_assert(
			pk_a_re.count_item("fruit_apple") == 0 and h1_re.fridge_items.size() == 1
			and String(hm2._selected_snapshot.get("fingerprint", "")) == fp_aging,
			"7.5 double-click on a re-flowed card only re-selects the new item",
			{"fridge": h1_re.fridge_items, "sel": hm2._selected_snapshot}
		)
		hm2._gui_input(dbl)
		_assert(pk_a_re.count_item("fruit_apple") == 1 and h1_re.fridge_items.is_empty(), "7.6 confirming double-click on the same aging item withdraws it", h1_re.fridge_items)
	hm2.close_modal()

	# Clean shutdown & temp directory removal
	await _close_kernel(k)
	_cleanup_dir(ProjectSettings.globalize_path(tmp_root))

	if _fail > 0:
		printerr("ISLE_SHARED_STORAGE_CHECK_FAIL pass=%d fail=%d" % [_pass, _fail])
		for f_msg in _failures:
			printerr("  -> %s" % f_msg)
		quit(1)
		return
	print("ISLE_SHARED_STORAGE_CHECK_PASS pass=%d fail=0" % _pass)
	quit(0)


func _cleanup_dir(abs_path: String) -> void:
	if not DirAccess.dir_exists_absolute(abs_path):
		return
	var d := DirAccess.open(abs_path)
	if d == null:
		return
	d.list_dir_begin()
	var fn := d.get_next()
	while not fn.is_empty():
		if fn != "." and fn != "..":
			var p := abs_path.path_join(fn)
			if d.current_is_dir():
				_cleanup_dir(p)
			else:
				DirAccess.remove_absolute(p)
		fn = d.get_next()
	d.list_dir_end()
	DirAccess.remove_absolute(abs_path)
