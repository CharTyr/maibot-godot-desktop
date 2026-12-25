extends "res://tools/isle_daily_life_check.gd"
## End-to-End Verification Suite for Developer All-Wardrobe Free Selection (`全服饰选搭（开发）`).
## Covers: default-off contracts, full_catalog_access(db), Settings modal persistence & 4-res layout audits,
## Onboarding check-in with boutique 3D garments + dye 5, Harbor outdoor wardrobe & 4-tab hero studio,
## live Harbor appearance_hash state frame broadcast, toggle-off 0-error save reload, and CLI flag preservation.

const Closet = preload("res://scripts/isle/player/isle_closet.gd")
const Bridge = Closet.Bridge
const Maker = Closet.Maker
const IsleSettingsModalScript = preload("res://scripts/isle/ui/isle_settings_modal.gd")
const IsleTailorModalScript = preload("res://scripts/isle/ui/isle_tailor_modal.gd")
const IsleOnboardingUiScript = preload("res://scripts/isle/ui/isle_onboarding_ui.gd")
const IsleHarborNetClientScript = preload("res://scripts/isle/social/isle_harbor_net_client.gd")
const MainValleyV3Script = preload("res://scripts/main_valley_v3.gd")

const NEW_31_SAMPLE_GARMENTS: Array[String] = [
	"top_poncho", "dress_overalls", "top_scarf_knit", "top_haori", "top_apron_shirt",
	"top_cropped_jacket", "top_off_shoulder", "top_asymmetric",
	"pants_cargo", "pants_flare", "pants_pumpkin", "pants_skort", "skirt_mermaid", "skirt_highlow",
	"shoes_geta", "shoes_snow_boots", "shoes_slippers", "shoes_lace_sandals",
	"hat_bucket", "hat_headphones", "hat_aviator", "hat_bunny_floppy", "hat_bamboo_cone", "hat_crown",
	"glasses_sunglasses", "glasses_half_rim", "glasses_monocle",
	"back_satchel", "back_windup_key", "back_guitar", "back_bunny_tail",
]

const AUDIT_RES: Array[Vector2i] = [
	Vector2i(1320, 828),
	Vector2i(800, 500),
	Vector2i(540, 360),
	Vector2i(440, 276),
]

const UI_TRI_RES: Array[Vector2i] = [
	Vector2i(1320, 828),
	Vector2i(800, 500),
	Vector2i(540, 360),
]


func _open_with_args(extra_args: PackedStringArray = PackedStringArray()) -> void:
	k = Kernel.new()
	root.add_child(k)
	var args := PackedStringArray(["--isle-slot=free_ward", "--isle-seed=20261231", "--isle-sim-utc=%d" % now, "--no-resident-gateway"])
	for ea in extra_args:
		args.append(ea)
	var res := k.boot(null, args, path)
	check(bool(res.get("ok", false)), "boot kernel ok", res)
	k.set_process(false)


func _read_audio_settings_json() -> Dictionary:
	if not FileAccess.file_exists("user://audio_settings.json"):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("user://audio_settings.json"))
	return parsed as Dictionary if parsed is Dictionary else {}


func _set_ctrl_size(ctrl: Control, res: Vector2i) -> void:
	ctrl.position = Vector2.ZERO
	ctrl.size = Vector2(float(res.x), float(res.y))


func _last_appearance_hash_frame(frames: Array[Dictionary]) -> String:
	for i in range(frames.size() - 1, -1, -1):
		var f: Dictionary = frames[i]
		if String(f.get("t", "")) == "state" and f.has("appearance_hash"):
			return String(f.get("appearance_hash", ""))
	return ""


func _run() -> void:
	path = OS.get_user_data_dir().path_join("free_wardrobe_dev_%d" % Time.get_ticks_usec())
	if FileAccess.file_exists("user://audio_settings.json"):
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://audio_settings.json"))

	_open_with_args()

	# =========================================================================
	# 1. Default OFF contracts & full_catalog_access(db) catalog completeness
	# =========================================================================
	check(not k.is_free_wardrobe_enabled(), "default dev_free_wardrobe is OFF")
	check(not k.ui_root.tailor_modal.free_wardrobe_mode, "tailor_modal starts with free_wardrobe_mode=false")
	check(not k.ui_root.onboarding_ui.dev_free_wardrobe, "onboarding_ui starts with dev_free_wardrobe=false")

	var full_acc := Closet.full_catalog_access(k.db)
	var db_garment_count := k.db.garments_by_id.size()
	check(full_acc.size() >= db_garment_count and db_garment_count == 120, "full_catalog_access exposes 100%% of db garments (%d/%d)" % [full_acc.size(), db_garment_count])
	var all_valid_slots := true
	var all_nine_dyes := true
	for gid_k in full_acc.keys():
		var gid := String(gid_k)
		if Closet.slot_for_garment(gid).is_empty():
			all_valid_slots = false
		var d_arr: Array = full_acc[gid_k] as Array
		if d_arr.size() != Maker.DYES.size():
			all_nine_dyes = false
	check(all_valid_slots, "every key in full_catalog_access has a non-empty slot_for_garment")
	check(all_nine_dyes, "every key in full_catalog_access unlocks all 9 dye indices 0..8")
	var all_31_present := true
	for g31 in NEW_31_SAMPLE_GARMENTS:
		if not full_acc.has(g31):
			all_31_present = false
	check(all_31_present, "full_catalog_access includes all 31 newly added 3D silhouettes & multi-style eyewear")

	# Default-off wardrobe & closet strict ownership enforcement
	var probe_closet := Closet.new()
	probe_closet.bootstrap_from_recipe({})
	var locked_eq := probe_closet.equip_garment("outfit", "dress_starcat", 0)
	check(not bool(locked_eq.get("ok", false)) and String(locked_eq.get("reason", "")) == "not_owned", "default-off closet rejects unowned dress_starcat with not_owned")

	var tm: IsleTailorModalScript = k.ui_root.tailor_modal as IsleTailorModalScript
	tm.closet = probe_closet
	tm.open_modal("wardrobe", Onboarding.get_preset_base_recipe())
	check(not tm._owns_garment_any("dress_starcat"), "default-off tailor wardrobe hides unowned dress_starcat")
	check(not tm._owns_garment_dye("tee_stripe", 5), "default-off tailor wardrobe locks unowned dye 5")
	tm.close_modal()
	tm.closet = k.closet

	var locked_book := Bridge.PaintBook.new()
	locked_book.apply_preset(1)
	var locked_rec := Bridge.recipe_from_book(locked_book)
	var fresh_ob := Onboarding.new()
	var rej_chk := fresh_ob.complete_checkin("小满", "clover", "north", 0, "2026-12-31", "fruit_apple", 12, 31, locked_rec)
	check(not bool(rej_chk.get("ok", false)) and String(rej_chk.get("reason", "")) == "not_owned", "default-off onboarding rejects unowned boutique outfit")

	# Default-off _open_profiles omits free_tailor and hero studio remains grooming-only
	k._open_profiles()
	var def_choices: Array = k.ui_root.dialogue._pages[0].get("choices", []) as Array
	var has_free_choice_off := false
	for ch in def_choices:
		if String((ch as Dictionary).get("id", "")) == "free_tailor":
			has_free_choice_off = true
	check(not has_free_choice_off, "default-off _open_profiles omits free_tailor choice")
	k.ui_root.dialogue.close_dialogue()
	k._on_studio_open_requested("hero")
	check(not k.ui_root.character_studio._tab_btns[2].visible, "default-off hero studio stays grooming-only (tab 2 hidden)")
	k.ui_root.close_character_studio()

	# =========================================================================
	# 2. Settings toggle ON + audio_settings.json persistence + 4-res layout audits
	# =========================================================================
	var sm: IsleSettingsModalScript = k.ui_root.settings_modal as IsleSettingsModalScript
	sm.open_modal()
	for res in AUDIT_RES:
		_set_ctrl_size(sm, res)
		var aud_off: Dictionary = sm.get_layout_audit()
		check(bool(aud_off.get("ok", false)) and int(aud_off.get("overflow_count", -1)) == 0 and int(aud_off.get("internal_overlaps", -1)) == 0, "Settings layout audit clean (OFF) at %dx%d" % [res.x, res.y], aud_off)

	sm.set_free_wardrobe_enabled(true, true)
	check(k.is_free_wardrobe_enabled(), "toggling Settings ON enables kernel free_wardrobe")
	check(bool(_read_audio_settings_json().get("dev_free_wardrobe", false)), "Settings toggle persists dev_free_wardrobe=true to user://audio_settings.json")
	check(k.ui_root.tailor_modal.free_wardrobe_mode and k.ui_root.onboarding_ui.dev_free_wardrobe, "Settings toggle syncs tailor_modal and onboarding_ui")
	for res in AUDIT_RES:
		_set_ctrl_size(sm, res)
		var aud_on_pre: Dictionary = sm.get_layout_audit()
		check(bool(aud_on_pre.get("ok", false)) and int(aud_on_pre.get("overflow_count", -1)) == 0 and int(aud_on_pre.get("internal_overlaps", -1)) == 0, "Settings layout audit clean (ON, pre-checkin) at %dx%d" % [res.x, res.y], aud_on_pre)
	sm.close_modal()

	# Onboarding UI toggle sync & 5-step layout audit across 1320x828 / 800x500 / 540x360
	var ob_ui: IsleOnboardingUiScript = k.ui_root.onboarding_ui as IsleOnboardingUiScript
	ob_ui.open_checkin()
	for res in UI_TRI_RES:
		_set_ctrl_size(ob_ui, res)
		for st_i in range(IsleOnboardingUiScript.CHECKIN_STEP_COUNT):
			ob_ui.step = st_i
			var oa: Dictionary = ob_ui.get_layout_audit()
			check(int(oa.get("overflow", -1)) == 0 and int(oa.get("internal_overlaps", -1)) == 0 and ob_ui._dev_wardrobe_rect.has_area(), "Onboarding step %d audit clean with dev toggle at %dx%d" % [st_i, res.x, res.y], oa)

	# Verify onboarding footer toggle flips state & persists cleanly
	ob_ui.free_wardrobe_toggled.emit(false)
	check(not k.is_free_wardrobe_enabled() and not bool(_read_audio_settings_json().get("dev_free_wardrobe", true)), "Onboarding toggle OFF syncs & persists false")
	ob_ui.free_wardrobe_toggled.emit(true)
	check(k.is_free_wardrobe_enabled() and bool(_read_audio_settings_json().get("dev_free_wardrobe", false)), "Onboarding toggle ON syncs & persists true")

	# =========================================================================
	# 3. Check-in with non-starter boutique 3D garments + non-zero dyes (dye=5)
	# =========================================================================
	k._on_studio_open_requested("onboarding")
	var studio = k.ui_root.character_studio
	check(studio._tab_btns[2].visible, "onboarding studio shows Wardrobe tab")
	check(studio.select_wardrobe_garment("outfit", "top_haori", 5), "studio selects boutique top_haori dye 5")
	check(studio.select_wardrobe_garment("bottom", "skirt_highlow", 5), "studio selects boutique skirt_highlow dye 5")
	check(studio.select_wardrobe_garment("hat", "hat_crown", 5), "studio selects boutique hat_crown dye 5")
	check(studio.select_wardrobe_garment("glasses", "glasses_monocle", 0), "studio selects boutique glasses_monocle")
	check(studio.select_wardrobe_garment("shoes", "shoes_lace_sandals", 5), "studio selects boutique shoes_lace_sandals dye 5")
	check(studio.select_wardrobe_garment("back", "back_guitar", 0), "studio selects boutique back_guitar")
	check(Closet.permits_studio_outfit(studio.recipe, full_acc), "onboarding boutique 3D recipe passes permits_studio_outfit under full_catalog_access")
	studio._on_apply(false)
	check(not ob_ui.custom_player_recipe.is_empty(), "onboarding studio stores custom boutique player recipe")

	k._on_checkin_completed("跨年旅人", "clover", "north", 1)
	k.ui_root.dialogue.close_dialogue()
	check(k.onboarding.phase == "active", "check-in with boutique 3D garments & dye 5 succeeds to active phase")
	check(
		k.closet.equipped.outfit == "top_haori" and int(k.closet.equipped_variant.outfit) == 5
		and k.closet.equipped.bottom == "skirt_highlow" and int(k.closet.equipped_variant.bottom) == 5
		and k.closet.equipped.hat == "hat_crown" and int(k.closet.equipped_variant.hat) == 5
		and k.closet.equipped.glasses == "glasses_monocle"
		and k.closet.equipped.shoes == "shoes_lace_sandals" and int(k.closet.equipped_variant.shoes) == 5
		and k.closet.equipped.back == "back_guitar",
		"check-in preserves all 6 boutique 3D garments & dye 5 in closet",
		{"eq": k.closet.equipped, "var": k.closet.equipped_variant}
	)
	check(k.closet.validate_state().is_empty(), "closet validates 0 errors after boutique check-in", k.closet.validate_state())
	check(k.closet.owned.size() < 75, "closet.owned stays compact (%d entries, never dumped entire catalog)" % k.closet.owned.size())

	# Settings layout audit when active + ON (shows `立即换装` coral CTA!) across all 4 resolutions
	sm.open_modal()
	check(sm._quick_wardrobe_rect.has_area(), "Settings shows quick_wardrobe pill when enabled & active")
	for res in AUDIT_RES:
		_set_ctrl_size(sm, res)
		var aud_act: Dictionary = sm.get_layout_audit()
		check(bool(aud_act.get("ok", false)) and int(aud_act.get("overflow_count", -1)) == 0 and int(aud_act.get("internal_overlaps", -1)) == 0 and sm._quick_wardrobe_rect.has_area(), "Settings layout audit clean (ON + 立即换装) at %dx%d" % [res.x, res.y], aud_act)
	sm.close_modal()
	sm.quick_wardrobe_requested.emit()
	check(k.ui_root.tailor_modal.is_open and k.ui_root.tailor_modal.mode == "wardrobe", "Settings quick_wardrobe_requested opens IsleTailorModal(wardrobe)")

	# =========================================================================
	# 4. IsleTailorModal(wardrobe) 100% catalog + 9 dyes + 9-tab layout + boutique isolation
	# =========================================================================
	tm = k.ui_root.tailor_modal as IsleTailorModalScript
	tm._tab_id = "all"
	tm._tab_items_dirty = true
	var all_tab_items: Array = tm._real_garments_for_tab()
	check(all_tab_items.size() == db_garment_count, "wardrobe 'all' tab exposes 100%% of catalog (%d/%d garments)" % [all_tab_items.size(), db_garment_count])
	var union_ids: Dictionary = {}
	for tdef in tm.WARDROBE_TABS:
		tm._tab_id = String(tdef["id"])
		tm._tab_items_dirty = true
		for gd in tm._real_garments_for_tab():
			union_ids[String(gd.get("id", ""))] = true
	check(union_ids.size() == db_garment_count, "union of all 8 category tabs exposes 100%% of catalog (%d/%d garments)" % [union_ids.size(), db_garment_count])
	var union_has_31 := true
	for g31 in NEW_31_SAMPLE_GARMENTS:
		if not union_ids.has(g31):
			union_has_31 = false
	check(union_has_31, "wardrobe tabs include all 31 newly added 3D silhouettes & eyewear")
	var all_9_ok := true
	for di in range(Maker.DYES.size()):
		if not tm._can_use_dye_in_current_mode("dress_starcat", di):
			all_9_ok = false
	check(all_9_ok, "wardrobe free mode unlocks all 9 dyes (0..8) on unowned boutique garment")
	tm.select_garment_in_draft("outfit", "dress_starcat", 6)
	check(String(tm._draft_eq.get("outfit", "")) == "dress_starcat" and int(tm._draft_var.get("outfit", -1)) == 6, "select_garment_in_draft preserves dye 6 without snapping back to closet.owned")
	for res in UI_TRI_RES:
		_set_ctrl_size(tm, res)
		var ta: Dictionary = tm.get_layout_audit()
		check(int(ta.get("overflow", -1)) == 0 and int(ta.get("internal_overlaps", -1)) == 0, "TailorModal 9-tab free_wardrobe audit clean at %dx%d" % [res.x, res.y], ta)
	tm.close_modal()

	# Boutique fitting room mode stays unaffected (still charges for unowned boutique items)
	tm.open_boutique_fitting(k._get_player_base_recipe(), {"dress_dragon": "stk_test_1"}, 5000, "dress_dragon", 0)
	check(not tm._is_free_wardrobe_active() and tm.get_fitting_cart().size() == 1 and tm.get_fitting_cart_total() > 0, "boutique_fitting mode stays strict & charges normal shop prices")
	tm.close_modal()

	# =========================================================================
	# 5. Live Harbor Outdoor Wardrobe + 4-Tab Hero Studio + Real-Time appearance_hash Sync
	# =========================================================================
	k._do_place_partner_cabin(k.tile_map.get_plaza_cabin_cell(), false)
	var tent_site := Onboarding.find_starter_site(k.tile_map)
	k._do_pitch_tent(tent_site)
	k.session.commit_op("test", "unlock_harbor_pass", func() -> Dictionary:
		k.wallet.add_miles(3000)
		return {"ok": true}
	)
	k._on_stop_redeem_miles("harbor_pass")
	var dep := k.depart_to_harbor(true)
	check(bool(dep.get("ok", false)) and k.is_on_harbor(), "departed to Harbor outdoors cleanly", dep)

	k.harbor_net.record_sent_for_test = true
	k.harbor_net.sent_frames_log.clear()

	# _open_profiles includes free_tailor when ON, and hero studio opens full 4 tabs
	k._open_profiles()
	var on_choices: Array = k.ui_root.dialogue._pages[0].get("choices", []) as Array
	var has_free_choice_on := false
	for ch in on_choices:
		if String((ch as Dictionary).get("id", "")) == "free_tailor" and String((ch as Dictionary).get("label", "")) == "主角 · 全服饰换装":
			has_free_choice_on = true
	check(has_free_choice_on, "enabled _open_profiles offers '主角 · 全服饰换装' choice on Harbor")
	k.ui_root.dialogue.close_dialogue()

	# Confirm new unowned boutique outfit via open_home_wardrobe() outdoors on Harbor (no physical furn_wardrobe!)
	var open_hw := k.open_home_wardrobe()
	check(bool(open_hw.get("ok", false)) and k.ui_root.tailor_modal.is_open, "open_home_wardrobe succeeds outdoors on Harbor without physical wardrobe")
	tm.select_garment_in_draft("outfit", "dress_starcat", 6)
	tm.select_garment_in_draft("hat", "hat_aviator", 3)
	tm.select_garment_in_draft("glasses", "glasses_sunglasses", 0)
	tm.select_garment_in_draft("shoes", "shoes_geta", 4)
	tm.select_garment_in_draft("back", "back_windup_key", 0)
	k._on_wardrobe_apply(tm._draft_eq.duplicate(true), tm._draft_var.duplicate(true), {})
	tm.close_modal()
	check(
		k.closet.equipped.outfit == "dress_starcat" and int(k.closet.equipped_variant.outfit) == 6
		and k.closet.equipped.hat == "hat_aviator" and int(k.closet.equipped_variant.hat) == 3
		and k.closet.equipped.glasses == "glasses_sunglasses"
		and k.closet.equipped.shoes == "shoes_geta" and int(k.closet.equipped_variant.shoes) == 4
		and k.closet.equipped.back == "back_windup_key",
		"Harbor outdoor wardrobe confirm equips & auto-grants all newly chosen boutique items + dyes"
	)
	var hash1 := _last_appearance_hash_frame(k.harbor_net.sent_frames_log)
	check(IsleHarborNetClientScript.is_valid_sha256_hex(hash1) and k.harbor_net.has_cached_blob(hash1), "Harbor wardrobe confirm emits valid 64-hex appearance_hash via state frame", {"hash1": hash1, "frames": k.harbor_net.sent_frames_log.size()})

	# Open 4-tab Hero Studio on Harbor, change outfit & dye, confirm live second appearance_hash!
	k._on_studio_open_requested("hero")
	studio = k.ui_root.character_studio
	check(studio._tab_btns[2].visible, "enabled hero studio unlocks full 4-tab editing (Wardrobe tab visible)")
	check(studio.select_wardrobe_garment("outfit", "top_off_shoulder", 7), "hero studio selects top_off_shoulder dye 7")
	check(studio.select_wardrobe_garment("bottom", "skirt_mermaid", 2), "hero studio selects skirt_mermaid dye 2")
	check(studio.select_wardrobe_garment("hat", "hat_bunny_floppy", 8), "hero studio selects hat_bunny_floppy dye 8")
	studio._on_apply(false)
	var hash2 := _last_appearance_hash_frame(k.harbor_net.sent_frames_log)
	check(IsleHarborNetClientScript.is_valid_sha256_hex(hash2) and hash2 != hash1 and k.harbor_net.has_cached_blob(hash2), "Harbor hero studio apply emits new distinct 64-hex appearance_hash via state frame", {"hash1": hash1, "hash2": hash2})

	# Return home cleanly
	k.return_from_harbor()
	check(not k.is_on_harbor(), "returned home from Harbor cleanly")

	# =========================================================================
	# 6. Toggle OFF afterwards -> 0 validation errors, commit_op ok, save reload keeps outfit & re-locks catalog
	# =========================================================================
	k.set_free_wardrobe_enabled(false, true)
	check(not k.is_free_wardrobe_enabled() and not bool(_read_audio_settings_json().get("dev_free_wardrobe", true)), "toggling dev_free_wardrobe OFF persists false")
	var val_errs := k.closet.validate_state()
	check(val_errs.is_empty(), "closet.validate_state returns 0 errors after toggling free_wardrobe OFF", val_errs)
	var post_commit := k.session.commit_op("test", "post_toggle_off_commit", func() -> Dictionary:
		return {"ok": true}
	)
	check(bool(post_commit.get("ok", false)), "session.commit_op succeeds after toggling free_wardrobe OFF", post_commit)
	var saved_closet := k.closet.to_dict()

	k.shutdown_kernel()
	k.queue_free()
	await process_frame

	# Reload same save with dev_free_wardrobe OFF
	_open_with_args()
	check(not k.is_free_wardrobe_enabled(), "reloaded save respects dev_free_wardrobe=false")
	check(k.closet.validate_state().is_empty(), "reloaded save closet validates with 0 errors", k.closet.validate_state())
	check(k.closet.to_dict() == saved_closet, "reloaded save preserves equipped boutique outfit & dyes intact")
	check(
		k.closet.equipped.outfit == "top_off_shoulder" and int(k.closet.equipped_variant.outfit) == 7
		and k.closet.equipped.bottom == "skirt_mermaid" and int(k.closet.equipped_variant.bottom) == 2
		and k.closet.equipped.hat == "hat_bunny_floppy" and int(k.closet.equipped_variant.hat) == 8
		and k.closet.equipped.shoes == "shoes_geta" and int(k.closet.equipped_variant.shoes) == 4
		and k.closet.equipped.back == "back_windup_key",
		"reloaded boutique outfit slots & dyes match exact saved state"
	)
	var relocked_r := k.closet.equip_garment("outfit", "dress_dragon", 7)
	check(not bool(relocked_r.get("ok", false)) and String(relocked_r.get("reason", "")) == "not_owned", "unowned dress_dragon remains locked after toggling free_wardrobe OFF")

	k.shutdown_kernel()
	k.queue_free()
	await process_frame

	# =========================================================================
	# 7. CLI --free-wardrobe boot override & MainValleyV3 reusable args preservation
	# =========================================================================
	_open_with_args(PackedStringArray(["--free-wardrobe"]))
	check(k.is_free_wardrobe_enabled(), "CLI --free-wardrobe auto-enables free wardrobe at boot even when saved JSON is false")
	var mv3 := MainValleyV3Script.new()
	var reused: PackedStringArray = mv3._extract_reusable_isle_args(PackedStringArray(["--free-wardrobe", "--isle-slot=slot_2", "--harbor-url=https://example.test"]))
	check("--free-wardrobe" in reused and "--harbor-url=https://example.test" in reused and not ("--isle-slot=slot_2" in reused), "MainValleyV3._extract_reusable_isle_args preserves --free-wardrobe across slot switches", reused)
	mv3.free()

	k.shutdown_kernel()
	k.queue_free()
	await process_frame

	print("[SUMMARY] free_wardrobe_dev catalog=%d passed=%d failed=%d" % [full_acc.size(), passed, failed])
	quit(1 if failed else 0)
