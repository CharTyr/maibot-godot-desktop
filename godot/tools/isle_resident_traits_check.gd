extends SceneTree
## Dedicated verification suite for structured resident traits, hobbies, and chronotype:
##   1. Fixed data contract (st.traits, st.hobbies, st.chronotype), toggle/mutual-exclusion/cap rules
##   2. v9 compatibility, empty-state omission (zero save drift), and v8 -> v9 migration
##   3. Fail-closed import/validation + disk tamper rejection + live tx validation rollback
##   4. Transactional save/rollback via IsleSession.commit_op in IsleVillagerModal & IsleProfileEditor
##      (strictly zero text extraction from Markdown profile documents)
##   5. Narrow-screen pixel-crisp UI audit across 440x276, 540x360, 640x360, 1320x828 (0 truncation, 0 overlap)

const KernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const IsleSaveScript = preload("res://scripts/isle/core/isle_save.gd")
const IsleResidentStateScript = preload("res://scripts/isle/core/isle_resident_state.gd")
const IsleResidentTraitsScript = preload("res://scripts/isle/core/isle_resident_traits.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const MakerScript = preload("res://scripts/valley_character_maker.gd")
const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")

var passed: int = 0
var failed: int = 0
var k: Node = null
var base_dir: String = ""
var now_utc: int = 1781488800


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String, detail: Variant = "") -> void:
	if cond:
		passed += 1
		print("[PASS] ", label)
	else:
		failed += 1
		printerr("[FAIL] ", label, (" :: " + str(detail)) if str(detail) != "" else "")


func _click(pos: Vector2, button: int = MOUSE_BUTTON_LEFT) -> InputEventMouseButton:
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	ev.pressed = true
	ev.position = pos
	return ev


func _open_kernel(slot_name: String, dir_path: String) -> Dictionary:
	k = KernelScript.new()
	root.add_child(k)
	var args := PackedStringArray([
		"--isle-slot=%s" % slot_name,
		"--isle-seed=20260404",
		"--isle-sim-utc=%d" % now_utc,
		"--no-resident-gateway",
	])
	var res: Dictionary = k.boot(null, args, dir_path)
	if bool(res.get("ok", false)):
		k.set_process(false)
		if k.player_controller != null:
			k.player_controller.set_process(false)
	return res


func _close_kernel() -> void:
	if k != null and is_instance_valid(k):
		k.shutdown_kernel()
		k.queue_free()
		k = null
	await process_frame
	await process_frame


func _setup_homestead_with_three_residents(slot_name: String, dir_path: String) -> String:
	var boot_r := _open_kernel(slot_name, dir_path)
	_check(bool(boot_r.get("ok", false)), "boot fresh slot %s" % slot_name, boot_r)
	k.ui_root.onboarding_ui.chosen_lake = true
	k._on_checkin_completed("小满", "clover", "north", 1)
	k.ui_root.dialogue.close_dialogue()
	if k.villagers.cabin_pending:
		var cb_r: Dictionary = k._do_place_partner_cabin(k.tile_map.get_plaza_cabin_cell(), false)
		_check(bool(cb_r.get("ok", false)), "place partner cabin", cb_r)
	var site: Vector2i = k._find_pitch_tent_site_near_player()
	if site.x < 0:
		site = IsleOnboardingScript.find_starter_site(k.tile_map)
	_check(site.x >= 0 and k._do_pitch_tent(site), "pitch hero tent")
	await physics_frame
	await physics_frame
	var rec3 := MakerScript.read_recipe(MakerScript.from_seed(303, true))
	var cr: Dictionary = k.create_resident("长名字测试居民第三号", rec3, "classic", "home_clover")
	_check(bool(cr.get("ok", false)), "create 3rd resident for traits check", cr)
	return String(cr.get("char_id", ""))


func _audit_rects_no_overlap(bounds: Rect2, rects: Array[Rect2]) -> Dictionary:
	var inside := true
	var overlap := false
	var min_w := 9999.0
	var min_h := 9999.0
	var detail := ""
	for i in range(rects.size()):
		var ri := rects[i]
		if not ri.has_area():
			continue
		min_w = minf(min_w, ri.size.x)
		min_h = minf(min_h, ri.size.y)
		if not bounds.grow(1.0).encloses(ri):
			inside = false
			detail = "outside bounds=%s rect=%s" % [str(bounds), str(ri)]
			break
		for j in range(i + 1, rects.size()):
			var rj := rects[j]
			if rj.has_area() and ri.grow(-0.5).intersects(rj.grow(-0.5)):
				overlap = true
				detail = "overlap %s vs %s" % [str(ri), str(rj)]
				break
		if overlap:
			break
	return {"inside": inside, "overlap": overlap, "min_w": min_w, "min_h": min_h, "detail": detail}


func _run() -> void:
	base_dir = OS.get_user_data_dir().path_join("traits_check_%d" % Time.get_ticks_usec())
	_check_1_catalog_and_toggle_rules()
	_check_2_state_export_import_and_fail_closed()
	await _check_3_villager_modal_editing_persistence_and_rollback()
	await _check_4_profile_editor_editing_zero_text_extraction_and_atomicity()
	await _check_5_narrow_screen_ui_layout_and_truncation_audit()
	await _check_6_disk_tamper_and_v8_migration_compat()
	await _close_kernel()
	print("[SUMMARY] resident_traits_check passed=%d failed=%d" % [passed, failed])
	quit(1 if failed > 0 else 0)


# =============================================================================
# 1. Fixed Catalog & Toggle / Mutual Exclusion / Cap Rules
# =============================================================================
func _check_1_catalog_and_toggle_rules() -> void:
	_check(IsleResidentTraitsScript.ALL_TRAITS.size() == 16, "exactly 16 trait candidates", IsleResidentTraitsScript.ALL_TRAITS.size())
	_check(IsleResidentTraitsScript.ALL_HOBBIES.size() == 20, "exactly 20 hobby candidates", IsleResidentTraitsScript.ALL_HOBBIES.size())
	_check(IsleResidentTraitsScript.CHRONOTYPES == ["早起", "普通", "夜猫子"], "exact 3 chronotypes", IsleResidentTraitsScript.CHRONOTYPES)

	var expected_traits := ["勤快", "慵懒", "外向", "内向", "规律", "随性", "好奇", "恋家", "细心", "体贴", "专注", "活泼", "悠闲", "爱美", "贪吃", "爱玩"]
	for t in expected_traits:
		_check(IsleResidentTraitsScript.is_valid_trait(t), "valid trait candidate: %s" % t)
	var expected_hobbies := ["钓鱼", "捕虫", "潜水", "园艺", "种植", "采集", "烹饪", "木工", "建造", "绘画", "阅读", "音乐", "游戏", "穿搭", "装修", "购物", "摄影", "散步", "观景", "美食"]
	for h in expected_hobbies:
		_check(IsleResidentTraitsScript.is_valid_hobby(h), "valid hobby candidate: %s" % h)

	# Mutual exclusion swap below cap and at 5/5 cap
	var r1 := IsleResidentTraitsScript.toggle_trait(["勤快", "好奇"], "慵懒")
	_check(bool(r1["ok"]) and (r1["traits"] as Array) == ["慵懒", "好奇"] and String(r1["replaced"]) == "勤快", "opposite trait swaps cleanly below cap", r1)

	var full5 := ["勤快", "外向", "规律", "好奇", "恋家"]
	var r2 := IsleResidentTraitsScript.toggle_trait(full5, "内向")
	_check(bool(r2["ok"]) and (r2["traits"] as Array) == ["勤快", "内向", "规律", "好奇", "恋家"], "opposite trait swaps cleanly even at 5/5 cap", r2)

	var r3 := IsleResidentTraitsScript.toggle_trait(full5, "随性")
	_check(bool(r3["ok"]) and (r3["traits"] as Array) == ["勤快", "外向", "随性", "好奇", "恋家"], "规律/随性 swaps cleanly at 5/5 cap", r3)

	var r_cap := IsleResidentTraitsScript.toggle_trait(full5, "贪吃")
	_check(not bool(r_cap["ok"]) and String(r_cap["reason"]) == "max_traits_reached" and (r_cap["traits"] as Array).size() == 5, "6th non-opposite trait rejected at 5/5 cap", r_cap)

	var r_rem := IsleResidentTraitsScript.toggle_trait(full5, "好奇")
	_check(bool(r_rem["ok"]) and (r_rem["traits"] as Array) == ["勤快", "外向", "规律", "恋家"], "deselecting selected trait removes it", r_rem)

	# Hobby cap and toggle
	var h5 := ["钓鱼", "捕虫", "潜水", "园艺", "种植"]
	var hr_cap := IsleResidentTraitsScript.toggle_hobby(h5, "烹饪")
	_check(not bool(hr_cap["ok"]) and String(hr_cap["reason"]) == "max_hobbies_reached", "6th hobby rejected at 5/5 cap", hr_cap)
	var hr_rem := IsleResidentTraitsScript.toggle_hobby(h5, "潜水")
	_check(bool(hr_rem["ok"]) and (hr_rem["hobbies"] as Array) == ["钓鱼", "捕虫", "园艺", "种植"], "deselecting hobby removes it", hr_rem)
	var hr_bad := IsleResidentTraitsScript.toggle_hobby(h5, "滑板")
	_check(not bool(hr_bad["ok"]) and String(hr_bad["reason"]) == "unknown_hobby", "unknown hobby rejected", hr_bad)


# =============================================================================
# 2. IsleResidentState Interface, Empty-State Omission & Fail-Closed Validation
# =============================================================================
func _check_2_state_export_import_and_fail_closed() -> void:
	var st := IsleResidentStateScript.new()
	st.setup(null, "clover", "hero", "home_clover")
	_check(st.traits is Array and st.traits.is_empty(), "fresh resident traits defaults to []")
	_check(st.hobbies is Array and st.hobbies.is_empty(), "fresh resident hobbies defaults to []")
	_check(st.chronotype == "普通", "fresh resident chronotype defaults to 普通")

	# Empty-state omission prevents v9 save drift
	var base_d := st.export_state()
	_check(not base_d.has("traits") and not base_d.has("hobbies") and not base_d.has("chronotype"), "empty-state export omits traits/hobbies/chronotype", base_d.keys())

	# Legacy v9 dict without keys imports cleanly with 0 errors
	var st_legacy := IsleResidentStateScript.new()
	st_legacy.import_state(base_d.duplicate(true))
	_check(st_legacy.validate_state().is_empty(), "legacy v9 dict without traits/hobbies/chronotype validates cleanly", st_legacy.validate_state())
	_check(st_legacy.traits.is_empty() and st_legacy.hobbies.is_empty() and st_legacy.chronotype == "普通", "legacy import defaults to [] / [] / 普通")

	# Explicit default empty keys import cleanly and omit on re-export
	var explicit_empty := base_d.duplicate(true)
	explicit_empty["traits"] = []
	explicit_empty["hobbies"] = []
	explicit_empty["chronotype"] = "普通"
	var st_emp := IsleResidentStateScript.new()
	st_emp.import_state(explicit_empty)
	_check(st_emp.validate_state().is_empty(), "explicit empty traits/hobbies/普通 validates cleanly", st_emp.validate_state())
	var re_emp := st_emp.export_state()
	_check(not re_emp.has("traits") and not re_emp.has("hobbies") and not re_emp.has("chronotype"), "re-export after explicit defaults omits empty keys", re_emp.keys())

	# Non-empty export + roundtrip + clearing back to omitted
	var set_r := st.set_personality_profile(["勤快", "好奇", "细心"], ["钓鱼", "烹饪"], "早起")
	_check(bool(set_r.get("ok", false)), "set_personality_profile accepts valid values", set_r)
	var exp_nonempty := st.export_state()
	_check(exp_nonempty.get("traits") == ["勤快", "好奇", "细心"] and exp_nonempty.get("hobbies") == ["钓鱼", "烹饪"] and exp_nonempty.get("chronotype") == "早起", "export includes non-empty traits/hobbies/chronotype", exp_nonempty)
	var st_rt := IsleResidentStateScript.new()
	st_rt.import_state(exp_nonempty)
	_check(st_rt.validate_state().is_empty() and st_rt.traits == ["勤快", "好奇", "细心"] and st_rt.hobbies == ["钓鱼", "烹饪"] and st_rt.chronotype == "早起", "roundtrip restores exact traits/hobbies/chronotype")
	st_rt.set_personality_profile([], [], "普通")
	var exp_cleared := st_rt.export_state()
	_check(not exp_cleared.has("traits") and not exp_cleared.has("hobbies") and not exp_cleared.has("chronotype"), "clearing back to default omits keys again", exp_cleared.keys())

	# Fail-closed corruption vectors
	var bad_cases: Array[Dictionary] = [
		{"name": "traits_not_array", "patch": {"traits": "勤快"}},
		{"name": "traits_null", "patch": {"traits": null}},
		{"name": "traits_non_string_elem", "patch": {"traits": [123]}},
		{"name": "traits_unknown", "patch": {"traits": ["社恐"]}},
		{"name": "traits_whitespace", "patch": {"traits": [" 勤快 "]}},
		{"name": "traits_duplicate", "patch": {"traits": ["好奇", "好奇"]}},
		{"name": "traits_over_5", "patch": {"traits": ["勤快", "外向", "规律", "好奇", "恋家", "细心"]}},
		{"name": "traits_mutex_diligent_lazy", "patch": {"traits": ["勤快", "慵懒"]}},
		{"name": "traits_mutex_extro_intro", "patch": {"traits": ["外向", "内向"]}},
		{"name": "traits_mutex_regular_spont", "patch": {"traits": ["规律", "随性"]}},
		{"name": "hobbies_not_array", "patch": {"hobbies": "钓鱼"}},
		{"name": "hobbies_non_string_elem", "patch": {"hobbies": [42]}},
		{"name": "hobbies_unknown", "patch": {"hobbies": ["冲浪"]}},
		{"name": "hobbies_duplicate", "patch": {"hobbies": ["钓鱼", "钓鱼"]}},
		{"name": "hobbies_over_5", "patch": {"hobbies": ["钓鱼", "捕虫", "潜水", "园艺", "种植", "采集"]}},
		{"name": "chronotype_null", "patch": {"chronotype": null}},
		{"name": "chronotype_empty", "patch": {"chronotype": ""}},
		{"name": "chronotype_unknown", "patch": {"chronotype": "早睡"}},
	]
	for bc in bad_cases:
		var bad_d := base_d.duplicate(true)
		var patch := bc["patch"] as Dictionary
		for pk in patch.keys():
			bad_d[pk] = patch[pk]
		var st_bad := IsleResidentStateScript.new()
		st_bad.import_state(bad_d)
		var errs := st_bad.validate_state()
		_check(not errs.is_empty(), "fail-closed rejects %s" % String(bc["name"]), errs)

	# Direct live invalid mutation caught by validate_state()
	var st_live := IsleResidentStateScript.new()
	st_live.import_state(base_d.duplicate(true))
	st_live.traits = ["外向", "内向"]
	_check(not st_live.validate_state().is_empty(), "live validate_state catches mutually exclusive traits")
	st_live.traits = []
	st_live.chronotype = "熬夜"
	_check(not st_live.validate_state().is_empty(), "live validate_state catches invalid chronotype")


# =============================================================================
# 3. IsleVillagerModal Direct Editing, Multi-Resident Persistence & Rollback
# =============================================================================
func _check_3_villager_modal_editing_persistence_and_rollback() -> void:
	var slot_dir := base_dir.path_join("vm_flow")
	var cid3 := await _setup_homestead_with_three_residents("traits_vm", slot_dir)
	var vm = k.ui_root.villager_modal
	vm.setup(k.db, k.villagers, k.clock, k.autonomy, k.resident_gateway, k.thumb_baker, k.world_props.catalog, k.onboarding, k)

	# 3a. Edit Clover via VillagerModal click flow
	var clover_doc_before: Dictionary = k.villagers.document("clover")
	vm.open_modal("clover")
	vm.set_anchors_preset(Control.PRESET_TOP_LEFT)
	vm.position = Vector2.ZERO
	vm.size = Vector2(660, 414)
	vm._layout_dirty = true
	vm._compute_layout()
	vm.queue_redraw()
	await process_frame
	await process_frame
	_check(vm._edit_traits_rect.has_area(), "VillagerModal shows edit traits keycap on resident card")

	# Click [特质] keycap
	vm._gui_input(_click(vm._edit_traits_rect.get_center()))
	vm.queue_redraw()
	await process_frame
	await process_frame
	_check(vm._traits_editor_open, "clicking [特质] opens inline traits editor subview")

	# Select 早起, toggle 勤快 then swap to 慵懒, add 好奇/恋家/细心/体贴, try 6th 爱玩 (blocked)
	var te = vm._traits_editor
	vm._gui_input(_click((te.chrono_rects["早起"] as Rect2).get_center()))
	for t_click in ["勤快", "慵懒", "好奇", "恋家", "细心", "体贴", "爱玩"]:
		vm._gui_input(_click((te.trait_rects[t_click] as Rect2).get_center()))
	_check(te.draft_chronotype == "早起", "VillagerModal click sets chronotype 早起", te.draft_chronotype)
	_check(te.draft_traits == ["慵懒", "好奇", "恋家", "细心", "体贴"], "VillagerModal clicks swap 勤快->慵懒 and enforce 5-trait cap", te.draft_traits)
	_check(not te.feedback_text.is_empty(), "6th trait click shows limit feedback", te.feedback_text)

	# Switch to 爱好 tab and pick 2 hobbies
	vm._gui_input(_click((te.tab_rects["hobbies"] as Rect2).get_center()))
	vm.queue_redraw()
	await process_frame
	for h_click in ["钓鱼", "摄影"]:
		vm._gui_input(_click((te.hobby_rects[h_click] as Rect2).get_center()))
	_check(te.draft_hobbies == ["钓鱼", "摄影"], "VillagerModal hobby clicks select 钓鱼/摄影", te.draft_hobbies)

	# Fault-injected disk failure rolls back cleanly and keeps editor open with draft
	var rev_before := int(k.session.world_revision)
	k.save_store._test_fail_before_rename = true
	vm._gui_input(_click(vm._traits_save_rect.get_center()))
	k.save_store._test_fail_before_rename = false
	var st_clover: IsleResidentState = k.residents.get_resident("clover")
	_check(vm._traits_editor_open and st_clover.traits.is_empty() and st_clover.hobbies.is_empty() and st_clover.chronotype == "普通", "disk fault rolls back traits commit and keeps draft in editor", [st_clover.traits, st_clover.hobbies, st_clover.chronotype])
	_check(int(k.session.world_revision) == rev_before and te.feedback_is_error, "disk fault preserves world_revision and surfaces error feedback", te.feedback_text)

	# Normal save commits atomically via session.commit_op
	vm._gui_input(_click(vm._traits_save_rect.get_center()))
	_check(not vm._traits_editor_open, "successful save closes traits editor subview back to resident card")
	_check(st_clover.traits == ["慵懒", "好奇", "恋家", "细心", "体贴"] and st_clover.hobbies == ["钓鱼", "摄影"] and st_clover.chronotype == "早起", "Clover state committed accurately")
	_check(k.villagers.document("clover") == clover_doc_before, "editing traits never mutates Markdown document")

	# 3b. Edit 3rd resident independently (proves all 1..8 residents work and stay isolated)
	vm.open_modal(cid3)
	vm.open_traits_editor(cid3)
	vm.queue_redraw()
	await process_frame
	vm._gui_input(_click((te.chrono_rects["夜猫子"] as Rect2).get_center()))
	vm._gui_input(_click((te.trait_rects["外向"] as Rect2).get_center()))
	vm._gui_input(_click((te.trait_rects["爱玩"] as Rect2).get_center()))
	vm._gui_input(_click((te.tab_rects["hobbies"] as Rect2).get_center()))
	vm.queue_redraw()
	await process_frame
	vm._gui_input(_click((te.hobby_rects["音乐"] as Rect2).get_center()))
	vm._gui_input(_click((te.hobby_rects["游戏"] as Rect2).get_center()))
	vm._gui_input(_click(vm._traits_save_rect.get_center()))

	var st_partner: IsleResidentState = k.residents.get_resident("starter_uchi")
	var st_res3: IsleResidentState = k.residents.get_resident(cid3)
	_check(st_partner.traits.is_empty() and st_partner.hobbies.is_empty() and st_partner.chronotype == "普通", "Partner untouched by Clover & res3 edits")
	_check(st_res3.traits == ["外向", "爱玩"] and st_res3.hobbies == ["音乐", "游戏"] and st_res3.chronotype == "夜猫子", "3rd resident saved independently")

	# 3c. Live in-memory invalid mutation inside commit_op rolls back via validate_all_modules()
	var bad_tx: Dictionary = k.session.commit_op("player", "bad_direct_traits_test", func() -> Dictionary:
		st_partner.traits = ["规律", "随性"]
		return {"ok": true}
	, "", {}, false, PackedStringArray(["residents"]))
	_check(not bool(bad_tx.get("ok", false)) and String(bad_tx.get("status", "")) == "rolled_back" and String(bad_tx.get("reason", "")) == "validation_failed", "commit_op rolls back invalid in-memory mutually exclusive traits", bad_tx)
	_check(st_partner.traits.is_empty(), "Partner traits cleanly restored after validation rollback")

	# 3d. Read-only session rejects save cleanly
	k.session.read_only = true
	vm.open_modal("starter_uchi")
	vm.open_traits_editor("starter_uchi")
	vm.queue_redraw()
	await process_frame
	vm._gui_input(_click((te.trait_rects["专注"] as Rect2).get_center()))
	vm._gui_input(_click(vm._traits_save_rect.get_center()))
	_check(vm._traits_editor_open and st_partner.traits.is_empty() and te.feedback_text == "只读存档无法保存", "read_only session blocks trait save cleanly", te.feedback_text)
	k.session.read_only = false
	vm.close_modal(true)

	# 3e. Close & reopen from disk: verify persistence AND Partner's omitted empty state in raw JSON!
	await _close_kernel()
	var reopen_r := _open_kernel("traits_vm", slot_dir)
	_check(bool(reopen_r.get("ok", false)), "reopen saved v9 slot with resident traits", reopen_r)
	var st_c2: IsleResidentState = k.residents.get_resident("clover")
	var st_p2: IsleResidentState = k.residents.get_resident("starter_uchi")
	var st_32: IsleResidentState = k.residents.get_resident(cid3)
	_check(st_c2.traits == ["慵懒", "好奇", "恋家", "细心", "体贴"] and st_c2.hobbies == ["钓鱼", "摄影"] and st_c2.chronotype == "早起", "Clover traits/hobbies/chronotype survive full disk reload")
	_check(st_p2.traits.is_empty() and st_p2.hobbies.is_empty() and st_p2.chronotype == "普通", "Partner stays default empty across disk reload")
	_check(st_32.traits == ["外向", "爱玩"] and st_32.hobbies == ["音乐", "游戏"] and st_32.chronotype == "夜猫子", "3rd resident traits/hobbies/chronotype survive full disk reload")
	var partner_exp := st_p2.export_state()
	_check(not partner_exp.has("traits") and not partner_exp.has("hobbies") and not partner_exp.has("chronotype"), "untouched Partner omits empty fields on disk export")
	await _close_kernel()


# =============================================================================
# 4. IsleProfileEditor Integration, Zero Text Extraction & Joint Atomicity
# =============================================================================
func _check_4_profile_editor_editing_zero_text_extraction_and_atomicity() -> void:
	var slot_dir := base_dir.path_join("profile_flow")
	await _setup_homestead_with_three_residents("traits_pe", slot_dir)

	# 4a. Zero text extraction: writing trait/hobby/chronotype keywords into Markdown NEVER touches structured fields!
	k._open_profiles()
	k.ui_root.dialogue.close_dialogue("starter_uchi")
	var pe = k.ui_root.profile_editor
	_check(pe.is_open and pe._bound_cid == "starter_uchi", "IsleProfileEditor resolves starter_uchi automatically from _open_profiles()", pe._bound_cid)
	pe.editor.text = "## 性格与喜好\n勤快、外向、早起、夜猫子、钓鱼、烹饪、木工、绘画"
	pe.apply.pressed.emit()
	var st_p: IsleResidentState = k.residents.get_resident("starter_uchi")
	_check(int(k.villagers.document("starter_uchi").get("revision", 0)) == 1, "Markdown save increments document revision")
	_check(st_p.traits.is_empty() and st_p.hobbies.is_empty() and st_p.chronotype == "普通", "zero text extraction: Markdown keywords NEVER populate traits/hobbies/chronotype", [st_p.traits, st_p.hobbies, st_p.chronotype])

	# 4b. Traits-only edit inside IsleProfileEditor commits via session.commit_op WITHOUT bumping doc.revision!
	k._open_profiles()
	k.ui_root.dialogue.close_dialogue("starter_uchi")
	pe.set_anchors_preset(Control.PRESET_TOP_LEFT)
	pe.position = Vector2.ZERO
	pe.size = Vector2(660, 414)
	pe._layout()
	pe.queue_redraw()
	await process_frame
	pe._gui_input(_click(pe._tab_traits_rect.get_center()))
	pe.queue_redraw()
	await process_frame
	_check(pe._active_tab == "traits" and not pe.editor.visible, "clicking [特质] tab in ProfileEditor switches to traits view")
	var pte = pe._traits_editor
	pe._gui_input(_click((pte.chrono_rects["夜猫子"] as Rect2).get_center()))
	pe._gui_input(_click((pte.trait_rects["细心"] as Rect2).get_center()))
	pe._gui_input(_click((pte.trait_rects["体贴"] as Rect2).get_center()))
	pe._gui_input(_click((pte.tab_rects["hobbies"] as Rect2).get_center()))
	pe.queue_redraw()
	await process_frame
	pe._gui_input(_click((pte.hobby_rects["木工"] as Rect2).get_center()))
	pe._gui_input(_click((pte.hobby_rects["烹饪"] as Rect2).get_center()))

	# Unsaved discard guard arms on first close attempt
	pe.close_editor()
	_check(pe.is_open and pe._discard_armed, "ProfileEditor discard guard catches unsaved trait edits")
	pe.apply.pressed.emit()
	_check(not pe.is_open, "ProfileEditor closes after saving trait edits")
	_check(st_p.traits == ["细心", "体贴"] and st_p.hobbies == ["木工", "烹饪"] and st_p.chronotype == "夜猫子", "ProfileEditor saved Partner traits/hobbies/chronotype")
	_check(int(k.villagers.document("starter_uchi").get("revision", 0)) == 1, "traits-only save does NOT bump Markdown document revision")

	# 4c. Combined Markdown + traits edit rolls back BOTH atomically on disk fault, then commits BOTH atomically!
	k._open_profiles()
	k.ui_root.dialogue.close_dialogue("clover")
	var st_c: IsleResidentState = k.residents.get_resident("clover")
	pe.size = Vector2(660, 414)
	pe._layout()
	pe.editor.text = "## 近况\n今天天气不错"
	pe.set_active_tab("traits")
	pe.queue_redraw()
	await process_frame
	pe._gui_input(_click((pte.chrono_rects["早起"] as Rect2).get_center()))
	pe._gui_input(_click((pte.trait_rects["勤快"] as Rect2).get_center()))
	k.save_store._test_fail_before_rename = true
	pe.apply.pressed.emit()
	k.save_store._test_fail_before_rename = false
	_check(pe.is_open and st_c.traits.is_empty() and st_c.chronotype == "普通" and int(k.villagers.document("clover").get("revision", 0)) == 0, "disk fault on joint Profile+Traits save rolls back BOTH atomically", [st_c.traits, k.villagers.document("clover")])
	pe.apply.pressed.emit()
	_check(not pe.is_open and st_c.traits == ["勤快"] and st_c.chronotype == "早起" and int(k.villagers.document("clover").get("revision", 0)) == 1, "joint Profile+Traits save commits BOTH atomically")
	await _close_kernel()


# =============================================================================
# 5. Narrow-Screen Pixel-Crisp Audit across 440x276, 540x360, 640x360, 1320x828
# =============================================================================
func _check_5_narrow_screen_ui_layout_and_truncation_audit() -> void:
	var slot_dir := base_dir.path_join("ui_audit")
	var cid3 := await _setup_homestead_with_three_residents("traits_ui", slot_dir)
	var st_c: IsleResidentState = k.residents.get_resident("clover")
	IsleResidentTraitsScript.commit_resident_profile_tags(
		k.session,
		st_c,
		["勤快", "外向", "规律", "好奇", "细心"],
		["钓鱼", "捕虫", "潜水", "园艺", "种植"],
		"夜猫子",
		"player"
	)
	var st3: IsleResidentState = k.residents.get_resident(cid3)
	IsleResidentTraitsScript.commit_resident_profile_tags(
		k.session,
		st3,
		["勤快", "外向", "规律", "好奇", "细心"],
		["钓鱼", "捕虫", "潜水", "园艺", "种植"],
		"夜猫子",
		"player"
	)

	var vm = k.ui_root.villager_modal
	vm.setup(k.db, k.villagers, k.clock, k.autonomy, k.resident_gateway, k.thumb_baker, k.world_props.catalog, k.onboarding, k)
	var vps: Array[Vector2] = [Vector2(440, 276), Vector2(540, 360), Vector2(640, 360), Vector2(1320, 828)]

	for vp in vps:
		# 5a. VillagerModal resident card with worst-case 5 traits + 5 hobbies + 夜猫子
		#     (3-resident 10-CJK-name card requires >= 540x360; at 440x276 verify traits row + editor directly)
		vm.open_modal(cid3)
		vm.set_anchors_preset(Control.PRESET_TOP_LEFT)
		vm.position = Vector2.ZERO
		vm.size = vp
		vm._layout_dirty = true
		vm._compute_layout()
		M.truncation_audit_hits.clear()
		M.truncation_audit_tag = "vm_card_%dx%d" % [int(vp.x), int(vp.y)]
		M.truncation_audit_enabled = true
		vm.queue_redraw()
		await process_frame
		await process_frame
		M.truncation_audit_enabled = false
		var card_hits: Array = M.truncation_audit_hits.duplicate(true)
		M.truncation_audit_hits.clear()
		var card_rects: Array[Rect2] = [vm._close_rect, vm._edit_traits_rect, vm._follow_rect, vm._control_rect, vm._chat_rect, vm._cfg_rect, vm._cta_rect]
		var card_geom := _audit_rects_no_overlap(vm._panel_rect, card_rects)
		if vp.x >= 540.0:
			_check(card_hits.is_empty() and bool(card_geom["inside"]) and not bool(card_geom["overlap"]), "VillagerModal 3-res card + traits row crisp at %dx%d" % [int(vp.x), int(vp.y)], {"hits": card_hits, "geom": card_geom})
		else:
			_check(bool(card_geom["inside"]) and not bool(card_geom["overlap"]), "VillagerModal traits row geometry clean at 440x276", card_geom)

		# 5b. VillagerModal inline traits editor on BOTH 性格 and 爱好 tabs
		vm.open_traits_editor(cid3)
		for tab_name in ["traits", "hobbies"]:
			vm._traits_editor.active_tab = tab_name
			vm._layout_dirty = true
			vm._compute_layout()
			M.truncation_audit_hits.clear()
			M.truncation_audit_tag = "vm_te_%s_%dx%d" % [tab_name, int(vp.x), int(vp.y)]
			M.truncation_audit_enabled = true
			vm.queue_redraw()
			await process_frame
			await process_frame
			M.truncation_audit_enabled = false
			var te_hits: Array = M.truncation_audit_hits.duplicate(true)
			M.truncation_audit_hits.clear()
			var all_r: Array[Rect2] = [vm._traits_back_rect, vm._traits_save_rect]
			var map_r: Dictionary = vm._traits_editor.get_hit_rects()
			for rk in map_r.keys():
				all_r.append(map_r[rk] as Rect2)
			var geom := _audit_rects_no_overlap(vm._lcd_rect, all_r)
			_check(
				te_hits.is_empty() and bool(geom["inside"]) and not bool(geom["overlap"]) and float(geom["min_h"]) >= 20.0,
				"VillagerModal traits editor (%s) crisp at %dx%d" % [tab_name, int(vp.x), int(vp.y)],
				{"hits": te_hits, "geom": geom}
			)
		vm.close_modal(true)

		# 5c. IsleProfileEditor traits tab on BOTH 性格 and 爱好 sub-tabs
		var pe = k.ui_root.profile_editor
		pe.open(k.get_resident_display_name(cid3), k.villagers.document(cid3).text, func(_md: String) -> bool: return true, cid3, k)
		pe.set_anchors_preset(Control.PRESET_TOP_LEFT)
		pe.position = Vector2.ZERO
		pe.size = vp
		pe.set_active_tab("traits")
		for tab_name in ["traits", "hobbies"]:
			pe._traits_editor.active_tab = tab_name
			pe._layout()
			M.truncation_audit_hits.clear()
			M.truncation_audit_tag = "pe_te_%s_%dx%d" % [tab_name, int(vp.x), int(vp.y)]
			M.truncation_audit_enabled = true
			pe.queue_redraw()
			await process_frame
			await process_frame
			M.truncation_audit_enabled = false
			var pe_hits: Array = M.truncation_audit_hits.duplicate(true)
			M.truncation_audit_hits.clear()
			var pe_rects: Array[Rect2] = [pe._tab_text_rect, pe._tab_traits_rect, Rect2(pe.apply.position, pe.apply.size), Rect2(pe.close_btn.position, pe.close_btn.size)]
			var map_p: Dictionary = pe._traits_editor.get_hit_rects()
			for pk in map_p.keys():
				pe_rects.append(map_p[pk] as Rect2)
			var pgeom := _audit_rects_no_overlap(pe.card, pe_rects)
			_check(
				pe_hits.is_empty() and bool(pgeom["inside"]) and not bool(pgeom["overlap"]) and float(pgeom["min_h"]) >= 20.0,
				"ProfileEditor traits tab (%s) crisp at %dx%d" % [tab_name, int(vp.x), int(vp.y)],
				{"hits": pe_hits, "geom": pgeom}
			)
		pe.close_immediate()

	await _close_kernel()

	# 5d. Also audit 2-resident VillagerModal card + worst-case traits row at 440x276 (zero truncation/overlap)
	var slot_dir2 := base_dir.path_join("ui_audit_2res")
	var b2 := _open_kernel("traits_ui2", slot_dir2)
	_check(bool(b2.get("ok", false)), "boot 2-res slot for 440x276 card audit", b2)
	k.ui_root.onboarding_ui.chosen_lake = true
	k._on_checkin_completed("小满", "clover", "north", 1)
	k.ui_root.dialogue.close_dialogue()
	if k.villagers.cabin_pending:
		k._do_place_partner_cabin(k.tile_map.get_plaza_cabin_cell(), false)
	var site2: Vector2i = k._find_pitch_tent_site_near_player()
	if site2.x < 0:
		site2 = IsleOnboardingScript.find_starter_site(k.tile_map)
	k._do_pitch_tent(site2)
	await physics_frame
	IsleResidentTraitsScript.commit_resident_profile_tags(
		k.session,
		k.residents.get_resident("clover"),
		["勤快", "外向", "规律", "好奇", "细心"],
		["钓鱼", "捕虫", "潜水", "园艺", "种植"],
		"夜猫子",
		"player"
	)
	var vm2 = k.ui_root.villager_modal
	vm2.setup(k.db, k.villagers, k.clock, k.autonomy, k.resident_gateway, k.thumb_baker, k.world_props.catalog, k.onboarding, k)
	vm2.open_modal("clover")
	vm2.set_anchors_preset(Control.PRESET_TOP_LEFT)
	vm2.position = Vector2.ZERO
	vm2.size = Vector2(440, 276)
	vm2._layout_dirty = true
	vm2._compute_layout()
	M.truncation_audit_hits.clear()
	M.truncation_audit_tag = "vm_2res_card_440x276"
	M.truncation_audit_enabled = true
	vm2.queue_redraw()
	await process_frame
	await process_frame
	M.truncation_audit_enabled = false
	var hits_2res: Array = M.truncation_audit_hits.duplicate(true)
	M.truncation_audit_hits.clear()
	var rects_2res: Array[Rect2] = [vm2._close_rect, vm2._edit_traits_rect, vm2._follow_rect, vm2._control_rect, vm2._chat_rect, vm2._cfg_rect]
	var geom_2res := _audit_rects_no_overlap(vm2._panel_rect, rects_2res)
	_check(hits_2res.is_empty() and bool(geom_2res["inside"]) and not bool(geom_2res["overlap"]), "VillagerModal 2-res card + worst-case traits row crisp at 440x276", {"hits": hits_2res, "geom": geom_2res})
	vm2.close_modal(true)
	await _close_kernel()


# =============================================================================
# 6. Disk Tamper Fail-Closed & v8 -> v9 Migration Compatibility
# =============================================================================
func _check_6_disk_tamper_and_v8_migration_compat() -> void:
	var slot_dir := base_dir.path_join("tamper_v9")
	await _setup_homestead_with_three_residents("traits_tamper", slot_dir)
	var clean_wd: Dictionary = k.session.export_world_dict()
	await _close_kernel()

	# Tamper clover with mutually exclusive ["勤快", "慵懒"] on disk -> MUST open read_only!
	var bad_wd := clean_wd.duplicate(true)
	var mods := bad_wd["modules"] as Dictionary
	var res_mod := mods["residents"] as Dictionary
	var by_id := res_mod["by_id"] as Dictionary
	var clover_d := by_id["clover"] as Dictionary
	clover_d["traits"] = ["勤快", "慵懒"]
	by_id["clover"] = clover_d
	var store := IsleSaveScript.new(slot_dir)
	var env := IsleSaveScript.build_envelope(bad_wd, 99, 9)
	var f := FileAccess.open(store.primary_path("traits_tamper"), FileAccess.WRITE)
	f.store_string(JSON.stringify(env))
	f.close()
	var bak_p := store.backup_path("traits_tamper")
	if FileAccess.file_exists(bak_p):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(bak_p))

	var tamper_boot := _open_kernel("traits_tamper", slot_dir)
	_check(not bool(tamper_boot.get("ok", false)) and k.session.read_only, "tampered mutually-exclusive traits on disk fails closed into read_only", tamper_boot)
	await _close_kernel()

	# v8 -> v9 migration produces valid residents with omitted empty traits/hobbies/chronotype
	var v8_wd := clean_wd.duplicate(true)
	var v8_mods := v8_wd["modules"] as Dictionary
	var v8_clover := ((v8_mods["residents"] as Dictionary)["by_id"] as Dictionary)["clover"] as Dictionary
	var v8_home := ((v8_mods["homes"] as Dictionary)["by_id"] as Dictionary)["home_clover"] as Dictionary
	v8_mods["wallet"] = (v8_clover["wallet"] as Dictionary).duplicate(true)
	v8_mods["pockets"] = (v8_clover["pockets"] as Dictionary).duplicate(true)
	v8_mods["stamina"] = (v8_clover["stamina"] as Dictionary).duplicate(true)
	v8_mods["closet"] = (v8_clover["closet"] as Dictionary).duplicate(true)
	v8_mods["tool_ring"] = (v8_clover["tool_ring"] as Dictionary).duplicate(true)
	v8_mods["home"] = (v8_home["home"] as Dictionary).duplicate(true)
	var v8_vl := v8_mods["villagers"] as Dictionary
	var v8_life := (v8_vl["life"] as Dictionary).duplicate(true)
	# Authentic v8 worlds only had clover + starter_uchi; strip v9 res_* journal entries from synthetic fixture.
	var v8_entries: Array = []
	for e_v in (v8_life.get("entries", []) as Array):
		var ed := e_v as Dictionary
		var parts: Array = ed.get("participants", []) as Array
		var has_v9 := false
		for pv in parts:
			if String(pv).begins_with("res_"):
				has_v9 = true
				break
		if not has_v9:
			v8_entries.append(ed.duplicate(true))
	v8_life["entries"] = v8_entries
	for bk in ["fullness", "energy", "mode", "sleep_at", "home_rest", "bed"]:
		v8_life[bk] = (v8_clover["body"] as Dictionary)[bk]
	v8_vl["life"] = v8_life
	v8_mods.erase("residents")
	v8_mods.erase("homes")
	var v8_dir := base_dir.path_join("v8_compat")
	var store8 := IsleSaveScript.new(v8_dir)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(store8.slot_dir("traits_v8")))
	var env8 := IsleSaveScript.build_envelope(v8_wd, 5, 8)
	var f8 := FileAccess.open(store8.primary_path("traits_v8"), FileAccess.WRITE)
	f8.store_string(JSON.stringify(env8))
	f8.close()
	var v8_boot := _open_kernel("traits_v8", v8_dir)
	_check(bool(v8_boot.get("ok", false)) and not k.session.read_only, "v8 -> v9 save migrates and boots cleanly with traits defaults", v8_boot)
	if bool(v8_boot.get("ok", false)):
		var st_v8c: IsleResidentState = k.residents.get_resident("clover")
		var st_v8p: IsleResidentState = k.residents.get_resident("starter_uchi")
		_check(st_v8c.traits.is_empty() and st_v8c.hobbies.is_empty() and st_v8c.chronotype == "普通", "migrated v8 clover defaults to [] / [] / 普通")
		_check(st_v8p.traits.is_empty() and st_v8p.hobbies.is_empty() and st_v8p.chronotype == "普通", "migrated v8 partner defaults to [] / [] / 普通")
		var exp_v8c := st_v8c.export_state()
		_check(not exp_v8c.has("traits") and not exp_v8c.has("hobbies") and not exp_v8c.has("chronotype"), "migrated v8 resident omits empty traits/hobbies/chronotype on export")
	await _close_kernel()
