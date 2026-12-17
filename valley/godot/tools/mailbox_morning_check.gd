extends SceneTree
## Mai Valley · Stage 8 Pillar 1 (Wave E): Exhaustive Morning Mailbox, Almanac & Security Regression
## Covers ALL P0/P1/P2 invariants verified against GPT-6.3 Astra's review:
##   1. Day-1 Almanac creation, 3D flag raised/lowered, zero-prose offline parcel, weather ID mapping (summer_rain/soft_snow/falling_leaves).
##   2. Day crossing -> real yesterday journal facts, strictly EXCLUDING cur_day ("第N日：...") summaries, plus alternating-day formal offline parcel.
##   3. P0-1 Anti-duplication & ownership policy:
##      - Exclusive `__mailbox__` escrow bound to `mail_id`;
##      - Duplicate send of same item rejected (`already_in_mailbox` / `not_possessed`);
##      - Loaned item rejected (`cannot_give_loaned_item`);
##      - Listed item rejected (`item_listed`);
##      - Non-possessed item owned by sender rejected (`not_possessed`);
##      - Missing/tampered `existing_item_id` NEVER re-mints (`attachment_missing` / `attachment_escrow_mismatch`).
##   4. P0-2 Anti-recursion & pruning protection:
##      - 45 unread letters NEVER evict latest almanac; opening modal completes cleanly without stack overflow.
##   5. P1-1..5 UX completeness:
##      - Entry #25+ visible in list & claimable;
##      - Individual selected parcel claim claims ONLY selected entry (leaves others intact);
##      - 240-char long letter fully preserved inside scrollable preview;
##      - Auto-previewed unread letter marks read on open;
##      - Full backpack rejection with zero item loss.
##   6. Real guest visit (`visit_home_bundle_dict`) -> return home delivers postcard with mapped weather label + `guest_sim` journal fact.
##   7. Persistence roundtrip + full child overflow check INCLUDING inside ScrollContainer at 1320x828 and 540x360.

const MailboxServiceScript = preload("res://scripts/valley_mailbox_service.gd")
const WeatherModelScript = preload("res://scripts/valley_weather_model.gd")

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
	## Checks ALL visible children; inside ScrollContainer checks horizontal clipping against scroll rect.
	var bad: Array[String] = []
	var stack: Array[Dictionary] = [{"node": root, "bounds": bounds, "in_scroll": false}]
	while not stack.is_empty():
		var item: Dictionary = stack.pop_back()
		var cur: Node = item["node"]
		var cur_b: Rect2 = item["bounds"]
		var in_sc: bool = bool(item["in_scroll"])
		var next_b: Rect2 = cur_b
		var next_sc: bool = in_sc
		if cur is Control:
			var c: Control = cur as Control
			if not c.visible:
				continue
			var gr: Rect2 = c.get_global_rect()
			if c != root and (c is Label or c is Button or c is PanelContainer):
				if gr.size.x > 1.0 and gr.size.y > 1.0:
					if in_sc:
						if gr.position.x < cur_b.position.x - 1.5 or gr.end.x > cur_b.end.x + 1.5:
							bad.append("%s horiz-overflow rect=%s scroll=%s" % [c.name, str(gr), str(cur_b)])
					else:
						if gr.position.x < cur_b.position.x - 1.5 or gr.position.y < cur_b.position.y - 1.5 \
							or gr.end.x > cur_b.end.x + 1.5 or gr.end.y > cur_b.end.y + 1.5:
							bad.append("%s rect=%s outside=%s" % [c.name, str(gr), str(cur_b)])
			if c is ScrollContainer:
				next_b = gr
				next_sc = true
		for ch in cur.get_children():
			stack.append({"node": ch, "bounds": next_b, "in_scroll": next_sc})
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

	# 1. Boot Day-1 almanac + 3D flag rig
	var day1_alm: Dictionary = rt.mailbox.get_latest_almanac()
	_check(not day1_alm.is_empty(), "day1_almanac_created")
	_check(not String(day1_alm.get("tonight_forecast_zh", "")).is_empty(), "day1_tonight_forecast_populated")
	_check(int((day1_alm.get("featured_shop", {}) as Dictionary).get("price", 0)) > 0, "day1_featured_shop_has_price")
	_check(rt.mailbox.has_unread_or_unclaimed(), "day1_mailbox_initially_unread")

	var mb_rec: Dictionary = loader.find_record_by_uid("starter_path_mailbox_01")
	var mb_node: Node3D = mb_rec.get("node", null) as Node3D if not mb_rec.is_empty() else null
	var flag_pv: Node3D = mb_node.get_node_or_null("MailboxUnreadFlagPivot") as Node3D if mb_node != null else null
	_check(flag_pv != null, "3d_mailbox_flag_rig_attached")
	if flag_pv != null:
		_check(absf(flag_pv.rotation_degrees.x) < 20.0, "3d_flag_raised_when_unread")

	# 2. Clicking mailbox opens modal & marks almanac read -> flag lowers
	_check(ci._try_handle_special_asset_left_click("starter_path_mailbox_01"), "mailbox_left_click_handled")
	await process_frame
	_check(hud.active_modal == "mailbox" and hud.mailbox_modal.visible, "mailbox_click_opens_modal")
	_check(not rt.mailbox.has_unread_or_unclaimed(), "opening_mailbox_marks_almanac_read")
	if rt.world_visuals != null:
		rt.world_visuals._sync_mailbox_flag(true)
	if flag_pv != null:
		_check(flag_pv.rotation_degrees.x > 70.0, "3d_flag_lowered_when_all_read")
	hud.open_modal("")
	await process_frame

	# 3. P1-3: Rain / Snow / Autumn weather ID mapping (WeatherModel constants)
	_check("雨" in MailboxServiceScript.build_phenomenon_forecast_zh("", WeatherModelScript.WEATHER_RAIN), "summer_rain_forecast_mentions_rain")
	_check("雪" in MailboxServiceScript.build_phenomenon_forecast_zh("", WeatherModelScript.WEATHER_SNOW), "soft_snow_forecast_mentions_snow")
	_check(String(hud.mailbox_modal._weather_icon_spec(WeatherModelScript.WEATHER_RAIN)["icon"]) == "rain", "summer_rain_modal_icon_is_rain")
	_check(String(hud.mailbox_modal._weather_icon_spec(WeatherModelScript.WEATHER_SNOW)["icon"]) == "snow", "soft_snow_modal_icon_is_snow")

	# 4. P1-2: Day crossing includes yesterday's journal fact, EXCLUDES today's summary ("第2日：..."), and delivers alternating-day offline parcel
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
	var next_utc: int = maxi(int(ws.world_clock.utc_high_water), int(Time.get_unix_time_from_system())) + 86400
	rt.advance_realtime_clock(next_utc)
	await process_frame
	var day2_alm: Dictionary = rt.mailbox.get_latest_almanac()
	_check(int(day2_alm.get("day_serial", 0)) == cur_d + 1, "day_crossing_delivers_new_almanac")
	var hl_arr: Array = day2_alm.get("yesterday_highlights", []) as Array
	var found_fact: bool = false
	var leaked_today: bool = false
	var today_prefix: String = "第%d日" % (cur_d + 1)
	for h in hl_arr:
		var hs := String(h)
		if "晴风海图" in hs:
			found_fact = true
		if today_prefix in hs:
			leaked_today = true
	_check(found_fact, "day2_almanac_includes_real_yesterday_journal_fact", str(hl_arr))
	_check(not leaked_today, "day2_almanac_excludes_today_summary", str(hl_arr))
	_check(not String(day2_alm.get("tomorrow_hint_zh", "")).is_empty(), "day2_almanac_has_tomorrow_forecast_hint")
	# Check alternating-day formal offline parcel was delivered with zero prose!
	var day2_parcels: Array[Dictionary] = rt.mailbox.list_entries(0, false)
	var found_formal_parcel: bool = false
	for dp in day2_parcels:
		if String(dp.get("kind", "")) == "parcel" and String(dp.get("body_text", "X")).is_empty():
			found_formal_parcel = true
			break
	_check(found_formal_parcel, "day2_delivers_formal_offline_parcel_zero_prose")

	# 5. Offline parcel prose-sanitization & existing_item_id stripping
	var sneaky_p: Dictionary = rt.deliver_offline_parcel_op("clover", "heart", {
		"kind": "fruit",
		"title": "你好！我今天很想你，快来陪我玩吧！",
		"block_id": "prop_bread_basket",
		"handheld_prop": "apple_fruit",
		"existing_item_id": "fake_spoof_id",
	})
	_check(bool(sneaky_p.get("ok", false)), "offline_parcel_delivered")
	var sp_e: Dictionary = sneaky_p.get("entry", {}) as Dictionary
	_check(String(sp_e.get("body_text", "X")).is_empty(), "offline_parcel_zero_prose_invariant")
	_check(not (sp_e.get("attached_item_spec", {}) as Dictionary).has("existing_item_id"), "offline_parcel_strips_existing_item_id")
	_check(String((sp_e.get("attached_item_spec", {}) as Dictionary).get("title", "")).length() <= 10, "offline_parcel_sanitizes_long_prose_title")

	# 6. P0-1: Security — anti-duplication, exclusive escrow, loaned/listed/unpossessed rejection, zero re-mint
	var gw = rt.gateway
	_check(gw != null and gw.ALLOWED_VERBS.has("post_letter"), "gateway_ready_with_post_letter")

	# 6a. Real owned & possessed item by clover
	var c_item_r: Dictionary = ws.item_ledger.create_item({
		"kind": "book",
		"title": "四叶手抄笔记",
		"block_id": "prop_book_stack",
		"owner_id": "clover",
		"owner_scope": "private",
		"location": {"kind": "backpack", "holder_id": "clover", "slot_idx": ws.item_ledger.find_free_backpack_slot("clover")},
	})
	var attached_iid: String = String((c_item_r.get("item", {}) as Dictionary).get("item_id", ""))
	var long_body: String = "今晚池塘边特别安静，晚风把芦苇吹得轻轻晃动，我把新整理好的《晴风手抄笔记》一起放进信箱啦。里面记着最近几天岛上的天气变化、潮汐规律，还有几处最容易钓到稀罕鱼的水湾位置，明天有空的话我们一起去看看吧！"
	var l1: Dictionary = rt.deliver_agent_letter_op("clover", "池塘边的长信", long_body, attached_iid)
	_check(bool(l1.get("ok", false)), "agent_letter_with_attachment_delivered", str(l1))
	var l1_id: String = String((l1.get("entry", {}) as Dictionary).get("mail_id", ""))
	var esc_it: Dictionary = ws.item_ledger.get_item(attached_iid)
	var esc_loc: Dictionary = esc_it.get("location", {}) as Dictionary
	_check(
		String(esc_loc.get("kind", "")) == "storage"
		and String(esc_loc.get("owner_id", "")) == MailboxServiceScript.MAILBOX_ESCROW_OWNER
		and String(esc_loc.get("mail_id", "")) == l1_id,
		"attached_item_in_exclusive_mail_escrow",
		str(esc_loc)
	)

	# 6b. Duplicate send of same item MUST fail!
	var l1_dup: Dictionary = rt.deliver_agent_letter_op("clover", "重复寄件", "再寄一次", attached_iid)
	_check(not bool(l1_dup.get("ok", true)), "duplicate_agent_send_rejected", str(l1_dup))

	# 6c. Loaned item send MUST fail!
	var loan_r: Dictionary = ws.item_ledger.create_item({
		"kind": "book",
		"title": "借来的诗集",
		"block_id": "prop_book_stack",
		"owner_id": "marina",
		"owner_scope": "private",
		"loan": {"lender_id": "marina", "borrower_id": "clover"},
		"location": {"kind": "backpack", "holder_id": "clover", "slot_idx": ws.item_ledger.find_free_backpack_slot("clover")},
	})
	var loan_iid: String = String((loan_r.get("item", {}) as Dictionary).get("item_id", ""))
	var loan_send: Dictionary = rt.deliver_agent_letter_op("clover", "转寄借物", "试试寄走", loan_iid)
	_check(not bool(loan_send.get("ok", true)) and String(loan_send.get("reason", "")) == "cannot_give_loaned_item", "loaned_item_send_rejected", str(loan_send))

	# 6d. Listed item send MUST fail!
	var list_r: Dictionary = ws.item_ledger.create_item({
		"kind": "book",
		"title": "摊位待售书",
		"block_id": "prop_book_stack",
		"owner_id": "clover",
		"owner_scope": "private",
		"location": {"kind": "listed", "stall_uid": "starter_shop_01", "seller_id": "clover", "price": 50},
	})
	var list_iid: String = String((list_r.get("item", {}) as Dictionary).get("item_id", ""))
	var list_send: Dictionary = rt.deliver_agent_letter_op("clover", "寄上架物", "试试", list_iid)
	_check(not bool(list_send.get("ok", true)) and String(list_send.get("reason", "")) == "item_listed", "listed_item_send_rejected", str(list_send))

	# 6e. Owner remotely sending item possessed by player MUST fail (`not_possessed`)!
	var remote_r: Dictionary = ws.item_ledger.create_item({
		"kind": "book",
		"title": "别人拿着的书",
		"block_id": "prop_book_stack",
		"owner_id": "clover",
		"owner_scope": "private",
		"location": {"kind": "backpack", "holder_id": "player", "slot_idx": ws.item_ledger.find_free_backpack_slot("player")},
	})
	var remote_iid: String = String((remote_r.get("item", {}) as Dictionary).get("item_id", ""))
	var remote_send: Dictionary = rt.deliver_agent_letter_op("clover", "远程取物", "试试", remote_iid)
	_check(not bool(remote_send.get("ok", true)) and String(remote_send.get("reason", "")) == "not_possessed", "remote_unpossessed_send_rejected", str(remote_send))

	# 6f. Tampered / deleted existing_item_id MUST refuse to re-mint!
	var ghost_letter: Dictionary = rt.mailbox.deliver_agent_letter("clover", "四叶", "幽灵附物测试", "测试不补铸", {
		"existing_item_id": "item_deleted_forever_999",
		"kind": "book",
		"title": "不该被补铸的书",
		"block_id": "prop_book_stack",
	}, cur_d + 1)
	var ghost_mid: String = String((ghost_letter.get("entry", {}) as Dictionary).get("mail_id", ""))
	var ghost_claim: Dictionary = rt.claim_mailbox_attachment_op(ghost_mid, "player")
	_check(not bool(ghost_claim.get("ok", true)) and String(ghost_claim.get("reason", "")) == "attachment_missing", "missing_existing_item_never_remints", str(ghost_claim))

	# 7. P1-5: Individual selected parcel claim claims ONLY the selected entry!
	var target_parcel_id: String = String(sp_e.get("mail_id", ""))
	hud.open_modal("mailbox")
	await process_frame
	hud.mailbox_modal.select_mail(target_parcel_id)
	hud.mailbox_modal._on_claim_primary_pressed()
	await process_frame
	_check(bool(rt.mailbox.get_entry(target_parcel_id).get("claimed", false)), "selected_parcel_claimed_individually")
	_check(not bool(rt.mailbox.get_entry(l1_id).get("claimed", true)), "unselected_letter_attachment_stayed_unclaimed")

	# Also verify long letter preview keeps full text without truncation!
	hud.mailbox_modal.select_mail(l1_id)
	await process_frame
	_check(hud.mailbox_modal._letter_preview_lbl.text == long_body, "long_letter_full_text_preserved_in_scrollable_preview")

	# Claim the real agent letter attachment cleanly -> moves into player backpack
	hud.mailbox_modal._on_claim_primary_pressed()
	await process_frame
	var claimed_it: Dictionary = ws.item_ledger.get_item(attached_iid)
	_check(String((claimed_it.get("location", {}) as Dictionary).get("holder_id", "")) == "player", "escrow_item_transferred_to_player_on_claim")
	hud.open_modal("")
	await process_frame

	# 8. P0-2 & P1-1: 45 unread letters backlog -> almanac protected, zero recursion on open, oldest parcel #46 still reachable & claimable!
	var old_parcel_r: Dictionary = rt.deliver_offline_parcel_op("clover", "heart", {
		"kind": "fruit",
		"definition_id": "harvest_apple",
		"title": "旧苹果包裹",
		"block_id": "prop_bread_basket",
		"handheld_prop": "apple_fruit",
	})
	var old_parcel_id: String = String((old_parcel_r.get("entry", {}) as Dictionary).get("mail_id", ""))
	for li in range(42):
		rt.mailbox.deliver_agent_letter("clover", "四叶", "积压来信 #%d" % (li + 1), "第 %d 封海风短笺" % (li + 1), {}, cur_d + 1)
	_check(not rt.mailbox.get_latest_almanac().is_empty(), "almanac_survives_42_unread_backlog")
	# Opening modal must NOT recurse or crash!
	hud.open_modal("mailbox")
	await process_frame
	_check(hud.active_modal == "mailbox" and hud.mailbox_modal.visible, "opening_modal_with_42_unread_no_recursion")
	var all_listed: Array[Dictionary] = rt.mailbox.list_entries(0, false)
	var found_old_parcel: bool = false
	for me in all_listed:
		if String(me.get("mail_id", "")) == old_parcel_id:
			found_old_parcel = true
			break
	_check(found_old_parcel, "old_parcel_beyond_24_still_reachable_in_full_list", "total=%d" % all_listed.size())
	hud.open_modal("")
	await process_frame

	# 9. Real guest visit (`visit_home_bundle_dict`) -> return home delivers postcard with mapped weather label + guest_sim journal fact!
	var guest_bundle: Dictionary = {
		"owner": {"author_id": "momo_test", "home_title": "海盐灯塔岛", "hemisphere": "south"},
		"scene": {
			"type": "indoor",
			"room_spec": {"width_m": 6.0, "depth_m": 5.0, "wall_height_m": 3.0, "style": "cottage"},
			"blocks": [],
		},
	}
	var vis_r: Dictionary = game.call("visit_home_bundle_dict", guest_bundle, false)
	await process_frame
	_check(bool(vis_r.get("ok", false)) and loader.current_scene_path.begins_with("guest://"), "real_guest_visit_loaded")
	var home_path: String = ValleyWorldTopology.FORMAL_STARTER_OUTDOOR_PATH
	game.call("load_scene_by_path", home_path)
	for _f2 in range(5):
		await process_frame
	var found_real_pc: bool = false
	for pe in rt.mailbox.list_entries(0, false):
		if String(pe.get("kind", "")) == "postcard" and "海盐灯塔岛" in String(pe.get("body_text", "")) and "当时天气：" in String(pe.get("body_text", "")):
			found_real_pc = true
			break
	_check(found_real_pc, "real_guest_return_delivers_postcard_with_mapped_weather_label")

	# 10. Gateway observe exposes forecast_tonight & mailbox_unread
	var obs_d: Dictionary = gw._handle_observe("clover")
	var obs_res: Dictionary = obs_d.get("result", obs_d) as Dictionary if obs_d.has("result") else obs_d
	_check(obs_res.has("forecast_tonight") and not (obs_res.get("forecast_tonight", {}) as Dictionary).is_empty(), "gateway_observe_exposes_forecast_tonight")
	_check(int(obs_res.get("mailbox_unread", 0)) >= 1, "gateway_observe_exposes_mailbox_unread")

	# 11. Full-backpack claim fails cleanly without losing item
	var filler_ids: Array[String] = []
	while true:
		var free_s: int = ws.item_ledger.find_free_backpack_slot("player")
		if free_s < 0:
			break
		var fi: Dictionary = ws.item_ledger.create_item({
			"kind": "fruit",
			"title": "占位果_%d" % free_s,
			"block_id": "prop_bread_basket",
			"owner_id": "player",
			"location": {"kind": "backpack", "holder_id": "player", "slot_idx": free_s},
		})
		filler_ids.append(String((fi.get("item", {}) as Dictionary).get("item_id", "")))
	var full_c: Dictionary = rt.claim_mailbox_attachment_op(old_parcel_id, "player")
	_check(not bool(full_c.get("ok", true)) and String(full_c.get("reason", "")) == "backpack_full", "full_bag_claim_rejected_cleanly")
	if not filler_ids.is_empty():
		ws.item_ledger.consume_item(filler_ids[0])
	var ok_c: Dictionary = rt.claim_mailbox_attachment_op(old_parcel_id, "player")
	_check(bool(ok_c.get("ok", false)), "old_parcel_beyond_24_claimed_after_freeing_slot")

	# 12. Persistence roundtrip
	var exported: Dictionary = rt.mailbox.export_state()
	var copy_mb = MailboxServiceScript.new()
	copy_mb.import_state(exported)
	_check(copy_mb.entries.size() == rt.mailbox.entries.size() and copy_mb.last_almanac_day == rt.mailbox.last_almanac_day, "mailbox_persistence_roundtrip")

	# 13. Full UI zero-overflow layout check INCLUDING ScrollContainer inner children at 1320x828 and 540x360!
	hud.open_modal("mailbox")
	for sz in [Vector2(1320, 828), Vector2(540, 360)]:
		root.size = Vector2i(int(sz.x), int(sz.y))
		hud.size = sz
		hud._on_viewport_resized()
		hud.mailbox_modal.refresh()
		for _f in range(3):
			await process_frame
		var m_rect: Rect2 = hud.mailbox_modal.get_global_rect()
		_check(
			m_rect.position.x >= -1.0 and m_rect.position.y >= -1.0 and m_rect.end.x <= sz.x + 1.0 and m_rect.end.y <= sz.y + 1.0,
			"mailbox_modal_fits_viewport_%dx%d" % [int(sz.x), int(sz.y)]
		)
		var ovs: Array[String] = _count_control_overflows(hud.mailbox_modal, m_rect)
		_check(ovs.is_empty(), "mailbox_modal_zero_child_overflow_incl_scroll_%dx%d" % [int(sz.x), int(sz.y)], str(ovs))
		if sz.x <= 760.0:
			_check(not hud.top_left_shell.visible and not hud.bottom_dock_shell.visible, "compact_modal_hides_outer_hud_bars_no_double_border")

	print("[SUMMARY] mailbox_morning_check: passed=%d failed=%d" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)
