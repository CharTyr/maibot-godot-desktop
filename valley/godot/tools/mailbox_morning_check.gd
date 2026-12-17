extends SceneTree
## Mai Valley · Stage 8 Pillar 1 (Wave E): Morning Mailbox, Almanac & 3D Flag Verification
## Verifies:
##   1. Day-1 Morning Almanac creation, 3D MailboxUnreadFlagRig raised state, and read-on-open lowering.
##   2. 05:00 civil day crossing -> fresh Morning Almanac with real yesterday journal facts,
##      weather_model.get_forecast tonight phenomenon & tomorrow rain hint, and daily featured shop item.
##   3. Offline resident physical parcel enforces strictly empty body_text (zero fabricated prose).
##   4. Online Resident Agent `post_letter` RPC delivers written letter + real attached item transfer
##      without duplication, and emits `mail.delivered` event + `mailbox_unread` & `forecast_tonight` in observe.
##   5. Full backpack claim fails cleanly (`backpack_full`) with zero item loss; freeing 1 slot allows claim.
##   6. Guest visit return delivers objective visit postcard + souvenir + `"guest_sim"` journal record.
##   7. Persistence across export/import roundtrip.
##   8. ValleyMailboxModal zero-overflow layout check at both 1320x828 and 540x360.

const MailboxServiceScript = preload("res://scripts/valley_mailbox_service.gd")

var _passed: int = 0
var _failed: int = 0


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_passed += 1
		print("[PASS] %s" % label)
	else:
		_failed += 1
		push_error("[FAIL] %s%s" % [label, (" — " + detail) if not detail.is_empty() else ""])


func _count_control_overflows(root: Control, bounds: Rect2) -> Array[String]:
	var bad: Array[String] = []
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is Control:
			var c: Control = cur as Control
			if not c.visible:
				continue
			if c != root and (c is Label or c is Button or c is PanelContainer):
				var gr: Rect2 = c.get_global_rect()
				if gr.size.x > 1.0 and gr.size.y > 1.0:
					if gr.position.x < bounds.position.x - 1.5 or gr.position.y < bounds.position.y - 1.5 \
						or gr.end.x > bounds.end.x + 1.5 or gr.end.y > bounds.end.y + 1.5:
						bad.append("%s rect=%s outside=%s" % [c.name, str(gr), str(bounds)])
			if c is ScrollContainer:
				continue
		for ch in cur.get_children():
			stack.append(ch)
	return bad


func _initialize() -> void:
	call_deferred("_run_all")


func _run_all() -> void:
	var game_scn := load("res://scenes/main.tscn") as PackedScene
	var game: Control = game_scn.instantiate() as Control
	root.add_child(game)
	for _i in range(10):
		await process_frame

	var rt: ValleyGameplayRuntime = game.get("gameplay_runtime") as ValleyGameplayRuntime
	var hud: ValleyPocketHud = game.get("pocket_hud") as ValleyPocketHud
	var ci: ValleyCommandInput = game.get("command_input") as ValleyCommandInput
	var loader: ValleySceneLoader = game.get("scene_loader") as ValleySceneLoader
	var ws = game.get("world_session")

	_check(rt != null and rt.mailbox != null, "runtime_mailbox_registered")
	_check(hud != null and hud.mailbox_modal != null, "hud_mailbox_modal_mounted")

	# 1. Boot Day-1 almanac + 3D MailboxUnreadFlagRig
	var day1_alm: Dictionary = rt.mailbox.get_latest_almanac()
	_check(not day1_alm.is_empty(), "day1_almanac_created")
	_check(not String(day1_alm.get("tonight_forecast_zh", "")).is_empty(), "day1_tonight_forecast_populated")
	_check(not (day1_alm.get("featured_shop", {}) as Dictionary).is_empty(), "day1_featured_shop_populated")
	_check(int((day1_alm.get("featured_shop", {}) as Dictionary).get("price", 0)) > 0, "day1_featured_shop_has_price")
	_check(rt.mailbox.has_unread_or_unclaimed(), "day1_mailbox_initially_unread")

	# Verify 3D flag rig on starter_path_mailbox_01
	var mb_rec: Dictionary = loader.find_record_by_uid("starter_path_mailbox_01")
	var mb_node: Node3D = mb_rec.get("node", null) as Node3D if not mb_rec.is_empty() else null
	var flag_pv: Node3D = mb_node.get_node_or_null("MailboxUnreadFlagPivot") as Node3D if mb_node != null else null
	_check(flag_pv != null, "3d_mailbox_flag_rig_attached")
	if flag_pv != null:
		_check(absf(flag_pv.rotation_degrees.x) < 20.0, "3d_flag_raised_when_unread", "rot_x=%.1f" % flag_pv.rotation_degrees.x)

	# 2. Clicking mailbox opens ValleyMailboxModal and marks almanac read -> flag lowers
	var click_ok: bool = ci._try_handle_special_asset_left_click("starter_path_mailbox_01")
	await process_frame
	_check(click_ok, "mailbox_left_click_handled")
	_check(hud.active_modal == "mailbox" and hud.mailbox_modal.visible, "mailbox_click_opens_modal")
	_check(not rt.mailbox.has_unread_or_unclaimed(), "opening_mailbox_marks_almanac_read")
	if rt.world_visuals != null:
		rt.world_visuals._sync_mailbox_flag(true)
	if flag_pv != null:
		_check(flag_pv.rotation_degrees.x > 70.0, "3d_flag_lowered_when_all_read", "rot_x=%.1f" % flag_pv.rotation_degrees.x)
	hud.open_modal("")
	await process_frame

	# 3. Record a real Day-1 journal fact, then cross 05:00 into Day 2 -> Morning Almanac reflects yesterday's fact!
	var cur_d: int = int(ws.world_clock.day_serial)
	ws.journal_ledger.record_fact({
		"kind": "reading",
		"icon": "book",
		"char_id": "clover",
		"participants": ["clover"],
		"scene_path": loader.current_scene_path,
		"source": "autonomy",
		"outcome": "done",
		"summary": "在台灯下读完了《晴风海图》",
		"day_serial": cur_d,
	})
	var base_utc: int = maxi(int(ws.world_clock.utc_high_water), int(Time.get_unix_time_from_system()))
	var next_utc: int = base_utc + 86400
	rt.advance_realtime_clock(next_utc)
	await process_frame
	var day2_alm: Dictionary = rt.mailbox.get_latest_almanac()
	_check(int(day2_alm.get("day_serial", 0)) == cur_d + 1, "day_crossing_delivers_new_almanac", "got=%s" % str(day2_alm.get("day_serial", 0)))
	var hl_arr: Array = day2_alm.get("yesterday_highlights", []) as Array
	var found_fact: bool = false
	for h in hl_arr:
		if "晴风海图" in String(h):
			found_fact = true
			break
	_check(found_fact, "day2_almanac_includes_real_yesterday_journal_fact", "hl=%s" % str(hl_arr))
	_check(not String(day2_alm.get("tomorrow_hint_zh", "")).is_empty(), "day2_almanac_has_tomorrow_forecast_hint")
	_check(rt.mailbox.has_unread_or_unclaimed(), "day2_almanac_re_raises_unread_flag")

	# 4. Offline parcel strictly has zero prose (body_text == "")
	var parcel_res: Dictionary = rt.deliver_offline_parcel_op("clover", "heart", {
		"kind": "fruit",
		"definition_id": "harvest_apple",
		"title": "清甜红苹果",
		"block_id": "prop_bread_basket",
		"handheld_prop": "apple_fruit",
		"state": {"edible": true, "servings_left": 1, "species_id": "apple"},
	})
	_check(bool(parcel_res.get("ok", false)), "offline_parcel_delivered")
	var parcel_e: Dictionary = parcel_res.get("entry", {}) as Dictionary
	_check(String(parcel_e.get("body_text", "X")).is_empty(), "offline_parcel_zero_prose_invariant")
	var parcel_id: String = String(parcel_e.get("mail_id", ""))

	# 5. Online Agent `post_letter` via gateway + attached real item transfer (no duplication) + observe fields
	var gw = rt.gateway
	_check(gw != null, "resident_gateway_available")
	# Give clover a real book item in her backpack to attach to her letter
	var clover_item_res: Dictionary = ws.item_ledger.create_item({
		"kind": "book",
		"title": "四叶手抄笔记",
		"block_id": "prop_book_stack",
		"owner_id": "clover",
		"owner_scope": "private",
		"location": {"kind": "backpack", "holder_id": "clover", "slot_idx": ws.item_ledger.find_free_backpack_slot("clover")},
	})
	var attached_iid: String = String((clover_item_res.get("item", {}) as Dictionary).get("item_id", ""))
	_check(not attached_iid.is_empty(), "created_clover_item_for_letter_attachment")

	var letter_res: Dictionary = rt.deliver_agent_letter_op(
		"clover",
		"海风里的小纸条",
		"今晚池塘边很安静，把我的手抄笔记放在信箱里啦。",
		attached_iid
	)
	_check(bool(letter_res.get("ok", false)), "agent_letter_delivered", str(letter_res))
	var letter_e: Dictionary = letter_res.get("entry", {}) as Dictionary
	var letter_id: String = String(letter_e.get("mail_id", ""))
	_check(String(letter_e.get("body_text", "")).contains("手抄笔记"), "agent_letter_preserves_real_prose")
	# Attached item must no longer be in clover's backpack (moved to storage hold, no dupe)
	var held_in_storage: Dictionary = ws.item_ledger.get_item(attached_iid)
	_check(String((held_in_storage.get("location", {}) as Dictionary).get("kind", "")) == "storage", "attached_item_held_in_storage_no_dupe")

	# Check observe response exposes forecast_tonight & mailbox_unread
	var obs_d: Dictionary = gw._handle_observe("clover")
	var obs_res: Dictionary = obs_d.get("result", obs_d) as Dictionary if obs_d.has("result") else obs_d
	_check(obs_res.has("forecast_tonight") and not (obs_res.get("forecast_tonight", {}) as Dictionary).is_empty(), "gateway_observe_exposes_forecast_tonight")
	_check(int(obs_res.get("mailbox_unread", 0)) >= 2, "gateway_observe_exposes_mailbox_unread", "got=%s" % str(obs_res.get("mailbox_unread", -1)))
	_check(gw.ALLOWED_VERBS.has("post_letter"), "gateway_allows_post_letter_verb")

	# 6. Full-backpack protection: fill all player slots -> claim must fail cleanly without losing item
	var filler_ids: Array[String] = []
	while true:
		var free_s: int = ws.item_ledger.find_free_backpack_slot("player")
		if free_s < 0:
			break
		var fi: Dictionary = ws.item_ledger.create_item({
			"kind": "fruit",
			"title": "占位果实_%d" % free_s,
			"block_id": "prop_apple_basket",
			"owner_id": "player",
			"location": {"kind": "backpack", "holder_id": "player", "slot_idx": free_s},
		})
		filler_ids.append(String((fi.get("item", {}) as Dictionary).get("item_id", "")))
	_check(ws.item_ledger.find_free_backpack_slot("player") < 0, "player_backpack_filled_for_test")

	var full_claim: Dictionary = rt.claim_mailbox_attachment_op(letter_id, "player")
	_check(not bool(full_claim.get("ok", true)) and String(full_claim.get("reason", "")) == "backpack_full", "full_bag_claim_rejected_cleanly", str(full_claim))
	_check(not bool(rt.mailbox.get_entry(letter_id).get("claimed", true)), "full_bag_letter_remains_unclaimed")

	# Free 2 slots -> claim both letter attachment and offline parcel
	for k in range(mini(2, filler_ids.size())):
		ws.item_ledger.consume_item(filler_ids[k])
	var claim_letter: Dictionary = rt.claim_mailbox_attachment_op(letter_id, "player")
	_check(bool(claim_letter.get("ok", false)), "letter_attachment_claimed_after_freeing_slot", str(claim_letter))
	var claimed_it: Dictionary = ws.item_ledger.get_item(attached_iid)
	_check(String((claimed_it.get("location", {}) as Dictionary).get("holder_id", "")) == "player", "attached_item_transferred_to_player_backpack")
	_check(bool(rt.mailbox.get_entry(letter_id).get("claimed", false)), "letter_marked_claimed")

	var claim_parcel: Dictionary = rt.claim_mailbox_attachment_op(parcel_id, "player")
	_check(bool(claim_parcel.get("ok", false)), "offline_parcel_claimed_to_player", str(claim_parcel))

	# 7. Guest visit return postcard + guest_sim journal entry
	var pc_res: Dictionary = rt.record_guest_visit_return_postcard({
		"home_title": "海盐灯塔岛",
		"author_id": "momo",
		"hemisphere": "south",
		"weather_label": "微雨",
	})
	_check(bool(pc_res.get("ok", false)), "guest_visit_return_postcard_delivered", str(pc_res))
	var pc_entry: Dictionary = pc_res.get("entry", {}) as Dictionary
	_check(String(pc_entry.get("kind", "")) == "postcard" and "海盐灯塔岛" in String(pc_entry.get("body_text", "")), "postcard_carries_objective_visit_fact")
	var guest_j: Array[Dictionary] = ws.journal_ledger.query_entries("", 12, "visit")
	var found_guest_sim: bool = false
	for gj in guest_j:
		if String(gj.get("source", "")) == "guest_sim" and "海盐灯塔岛" in String(gj.get("summary", "")):
			found_guest_sim = true
			break
	_check(found_guest_sim, "guest_visit_records_guest_sim_journal_fact")

	# 8. Export/Import persistence roundtrip
	var exported: Dictionary = rt.mailbox.export_state()
	var copy_mb = MailboxServiceScript.new()
	copy_mb.import_state(exported)
	_check(copy_mb.entries.size() == rt.mailbox.entries.size(), "mailbox_persistence_roundtrip_count")
	_check(copy_mb.last_almanac_day == rt.mailbox.last_almanac_day, "mailbox_persistence_roundtrip_day")

	# 9. UI zero-overflow layout check at 1320x828 and 540x360
	hud.open_modal("mailbox")
	for sz in [Vector2(1320, 828), Vector2(540, 360)]:
		root.size = Vector2i(int(sz.x), int(sz.y))
		hud.size = sz
		hud.mailbox_modal.adapt_to_viewport(sz)
		hud.mailbox_modal.refresh(false)
		for _f in range(3):
			await process_frame
		var m_rect: Rect2 = hud.mailbox_modal.get_global_rect()
		var vp_rect := Rect2(Vector2.ZERO, sz)
		_check(
			m_rect.position.x >= -1.0 and m_rect.position.y >= -1.0 and m_rect.end.x <= sz.x + 1.0 and m_rect.end.y <= sz.y + 1.0,
			"mailbox_modal_fits_viewport_%dx%d" % [int(sz.x), int(sz.y)],
			"modal=%s vp=%s" % [str(m_rect), str(vp_rect)]
		)
		var ovs: Array[String] = _count_control_overflows(hud.mailbox_modal, m_rect)
		_check(ovs.is_empty(), "mailbox_modal_zero_child_overflow_%dx%d" % [int(sz.x), int(sz.y)], str(ovs))

	print("[SUMMARY] mailbox_morning_check: passed=%d failed=%d" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)
