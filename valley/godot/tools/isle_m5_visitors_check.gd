extends SceneTree
## M5 Weekly Visitors (120-Day Anti-Drought), Clock Rollback Immunity, Starlight Wishing,
## Visitor Economy Atomicity, Gateway Readonly Contract & Dual-Res UI Gate (Opus §4 Invariants #2 & #3).

const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const IsleClockScript = preload("res://scripts/isle/world/isle_clock.gd")
const IsleWeatherScript = preload("res://scripts/isle/world/isle_weather.gd")
const IsleVisitorSchedulerScript = preload("res://scripts/isle/facilities/isle_visitor_scheduler.gd")
const IsleVisitorsScript = preload("res://scripts/isle/facilities/isle_visitors.gd")
const IsleShopScript = preload("res://scripts/isle/facilities/isle_shop.gd")
const IsleSaveScript = preload("res://scripts/isle/core/isle_save.gd")

var _pass: int = 0
var _fail: int = 0


func _assert(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		printerr("  [FAIL] %s" % msg)


func _init() -> void:
	call_deferred("_run")


func _dispose_kernel(k: Node) -> void:
	if k == null or not is_instance_valid(k):
		return
	if k.has_method("shutdown_kernel"):
		k.call("shutdown_kernel")
	if k.get_parent() != null:
		k.get_parent().remove_child(k)
	k.free()


func _cleanup_dir(abs_path: String) -> void:
	if abs_path.is_empty() or not DirAccess.dir_exists_absolute(abs_path):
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


func _run() -> void:
	print("=== MaiValley ACNH M5 Visitors, 120-Day Anti-Drought & Starlight Check ===")
	const FIXED_SIM_UTC: int = 1781494200
	var tmp_root := "user://isle_m5_visitors_test_%d_%d" % [int(Time.get_unix_time_from_system()), OS.get_process_id()]

	# 1. 120-Day Multi-Seed Two-Week Anti-Drought & Determinism Simulation (Opus §4 Invariant #2)
	for test_seed in [20260501, 9912345]:
		var weeks_a: Array[Dictionary] = []
		var weeks_b: Array[Dictionary] = []
		var prev_p: Array[String] = []
		var prev_pw: Dictionary = {}
		var prev_b := false
		var prev_bw := -1
		var star_nights_seen := 0
		var base_wid := IsleClockScript.get_week_id_for_day_key(20500)
		for w_i in range(18): # 18 weeks = 126 days!
			var wid := base_wid + w_i * 7
			var pl := IsleVisitorSchedulerScript.build_week_plan(test_seed, wid, prev_p, prev_pw, prev_b, prev_bw, true, "north")
			var pl_dup := IsleVisitorSchedulerScript.build_week_plan(test_seed, wid, prev_p, prev_pw, prev_b, prev_bw, true, "north")
			_assert(JSON.stringify(pl) == JSON.stringify(pl_dup), "Week plan seed=%d wid=%d is 100%% deterministic" % [test_seed, wid])
			weeks_a.append(pl)
			# Check <= 1 appearance per week per visitor
			var plaza_d: Dictionary = pl.get("plaza", {}) as Dictionary
			var seen_w: Dictionary = {}
			for wd_k in plaza_d.keys():
				var vid := String(plaza_d[wd_k])
				_assert(not seen_w.has(vid), "Visitor %s appears at most once in week %d" % [vid, w_i])
				seen_w[vid] = int(wd_k)
			# Verify star_night_dk (if >= 0) is genuinely a meteor night in IsleWeather!
			var s_dk := int(pl.get("star_night_dk", -1))
			if s_dk >= 0:
				star_nights_seen += 1
				var wi := IsleWeatherScript.day(test_seed, s_dk, "north")
				_assert(int(wi.get("meteor", 0)) > 0, "visitor_xingyu scheduled strictly on meteor night (dk=%d)" % s_dk)
			# Update prev trackers
			prev_p.clear()
			prev_pw.clear()
			for v_k in seen_w.keys():
				prev_p.append(String(v_k))
				prev_pw[String(v_k)] = int(seen_w[v_k])
			prev_bw = int(pl.get("beach_weekday", -1))
			prev_b = (prev_bw >= 1)
			weeks_b.append(seen_w)

		# Verify EVERY eligible plaza visitor appears >= 1 time in EVERY consecutive 2-week window!
		var drought_fail := false
		for w_i in range(weeks_b.size() - 1):
			var w0 := weeks_b[w_i]
			var w1 := weeks_b[w_i + 1]
			for vid in ["visitor_rongsha", "tailor_fangsha", "visitor_chanming", "visitor_langhua"]:
				if not w0.has(vid) and not w1.has(vid):
					drought_fail = true
					printerr("  [DROUGHT] seed=%d weeks %d-%d missed %s" % [test_seed, w_i, w_i + 1, vid])
		_assert(not drought_fail, "Seed %d passes 126-day consecutive 2-week anti-drought guarantee" % test_seed)

		# Beach visitor (visitor_ouming) 2-week anti-drought + ZERO consecutive-week weekday clashes!
		var beach_drought := false
		var weekday_clash := false
		for w_i in range(weeks_a.size() - 1):
			var bw0 := int(weeks_a[w_i].get("beach_weekday", -1))
			var bw1 := int(weeks_a[w_i + 1].get("beach_weekday", -1))
			if bw0 < 1 and bw1 < 1:
				beach_drought = true
			if bw0 >= 1 and bw1 >= 1 and bw0 == bw1:
				weekday_clash = true
			var w0 := weeks_b[w_i]
			var w1 := weeks_b[w_i + 1]
			for vk in w1.keys():
				if w0.has(vk) and int(w0[vk]) == int(w1[vk]):
					weekday_clash = true
		_assert(not beach_drought, "Seed %d passes beach visitor 2-week anti-drought guarantee" % test_seed)
		_assert(not weekday_clash, "Seed %d guarantees ZERO consecutive-week weekday repeat across all 18 weeks" % test_seed)
		_assert(star_nights_seen > 0, "Seed %d scheduled at least one visitor_xingyu meteor night across 18 weeks" % test_seed)

	# 2. Boot Full Kernel for Live Starlight, Rollback Immunity, Visitors Economy & Gateway Check
	var kernel := IsleKernelScript.new()
	root.add_child(kernel)
	var bres := kernel.boot(null, PackedStringArray(["--isle-skip-onboarding", "--no-resident-gateway", "--isle-slot=vis_s1", "--isle-seed=20260501", "--isle-sim-utc=%d" % FIXED_SIM_UTC]), tmp_root)
	_assert(bool(bres.get("ok", false)), "Kernel boots cleanly for M5 visitors test")
	if not bool(bres.get("ok", false)):
		_finish(kernel, tmp_root)
		return
	kernel.clock.timezone_offset_sec = 28800
	kernel.clock.sim_now_utc_override = FIXED_SIM_UTC
	var init_dk := kernel.clock.get_current_day_key()
	kernel.clock.high_water_day_key = init_dk
	kernel.clock.last_day_key = init_dk
	kernel.clock.last_observed_utc_sec = FIXED_SIM_UTC

	# Find a real meteor night dk >= current_day_key (180-day scan prevents 40-day 3.49% miss OOB)
	var cur_dk := kernel.clock.get_current_day_key()
	var met_dk := cur_dk
	var found_heavy_meteor := false
	for off in range(180):
		var wi := IsleWeatherScript.day(kernel.session.world_seed, cur_dk + off, kernel.clock.hemisphere)
		if int(wi.get("meteor", 0)) == 2:
			met_dk = cur_dk + off
			found_heavy_meteor = true
			break
	_assert(found_heavy_meteor, "Found heavy meteor night within deterministic 180-day scan")
	var met_list := IsleWeatherScript.meteors(kernel.session.world_seed, met_dk, kernel.clock.hemisphere)
	_assert(met_list.size() >= 25, "Heavy meteor shower generates abundant stars (got %d)" % met_list.size())

	# Set clock to met_dk night
	kernel.clock.fixed_offset_sec += (met_dk - kernel.clock.get_current_day_key()) * IsleClockScript.SEC_PER_DAY
	var live_met_dk := kernel.clock.get_current_day_key()
	kernel.clock.high_water_day_key = live_met_dk
	kernel.clock.last_day_key = live_met_dk
	var live_meteors := IsleWeatherScript.meteors(kernel.session.world_seed, live_met_dk, kernel.clock.hemisphere)
	_assert(live_meteors.size() >= 7, "Active meteor night has >= 7 live timestamps (got %d)" % live_meteors.size())

	# Make 5 valid wishes bare-handed + test duplicate meteor_idx rejected!
	kernel.pockets.unequip()
	for wi_i in range(mini(5, live_meteors.size())):
		var wr := kernel.wish_on_meteor(wi_i, live_meteors[wi_i] + 0.4)
		_assert(bool(wr.get("ok", false)), "Star wish #%d succeeds within 2.5s window" % wi_i)
	var dup_w := kernel.wish_on_meteor(0, live_meteors[0] + 0.5)
	_assert(bool(dup_w.get("replayed", false)) and kernel.starlight.wished.size() == 5, "Duplicate meteor_idx wish adds 0 to wished count")

	# Same-night rollback epoch bump -> further wishes rejected!
	kernel.clock.clock_rollback_event_id += 1
	var rb_w := kernel.wish_on_meteor(6, live_meteors[6] + 0.4)
	_assert(not bool(rb_w.get("ok", false)) and String(rb_w.get("reason", "")) == "rollback_epoch_changed", "Same-night clock rollback voids remaining wishes")

	# Cross-day rollback (cur_dk < hw) -> visitors_today == [], payout == 0!
	var saved_hw := kernel.clock.high_water_day_key
	kernel.clock.high_water_day_key = live_met_dk + 3
	_assert(kernel.visitors.get_visitors_today(live_met_dk, kernel.clock.high_water_day_key, 20).is_empty(), "cur_dk < hw suppresses ALL visitors")
	var rb_pay := kernel.starlight.payout_if_due(live_met_dk, kernel.tile_map, kernel.mailbox, kernel.session.world_seed, kernel.clock.high_water_day_key)
	_assert(int(rb_pay.get("total", 0)) == 0, "cur_dk < hw blocks star shard settlement")
	kernel.clock.high_water_day_key = saved_hw

	# Next-day settlement: total shards (beach + mail) == 5, kind == "star_shard" (NEVER "shell"), settled ONCE!
	var shells_before := 0
	for pv in kernel.tile_map.placements.values():
		if String((pv as Dictionary).get("kind", "")) == "shell":
			shells_before += 1
	var pay1 := kernel.session.commit_op("system", "settle_shards", func() -> Dictionary:
		return kernel.starlight.payout_if_due(live_met_dk + 1, kernel.tile_map, kernel.mailbox, kernel.session.world_seed, live_met_dk + 1)
	)
	_assert(int(pay1.get("total", 0)) == 5 and int(pay1.get("beach_placed", 0)) + int(pay1.get("mailed", 0)) == 5, "Exact 5 star shards settled (beach + mail conservation)")
	var shells_after := 0
	var shards_on_beach := 0
	var first_shard_cell := Vector2i(-1, -1)
	for pv2 in kernel.tile_map.placements.values():
		var pd2 := pv2 as Dictionary
		var k2 := String(pd2.get("kind", ""))
		if k2 == "shell": shells_after += 1
		elif k2 == "star_shard":
			shards_on_beach += 1
			if first_shard_cell.x < 0:
				first_shard_cell = Vector2i(int(pd2.get("cx", -1)), int(pd2.get("cz", -1)))
	_assert(shells_after == shells_before and shards_on_beach == int(pay1.get("beach_placed", 0)), "Star shards use kind='star_shard', NEVER 'shell'")
	# Verify settled beach star_shard is genuinely pickable via IsleTrees.pickup_at()!
	_assert(int(pay1.get("beach_placed", 0)) > 0 and first_shard_cell.x >= 0, "At least one settled star_shard landed on beach for pickup verification")
	if first_shard_cell.x >= 0:
		var pick_sh := kernel.session.commit_op("player", "pickup_star_shard", func() -> Dictionary:
			return kernel.trees.pickup_at(first_shard_cell.x, first_shard_cell.y)
		)
		_assert(bool(pick_sh.get("ok", false)) and String(pick_sh.get("item_id", "")).find("star_fragment") >= 0, "Beach star_shard is cleanly picked up via trees.pickup_at() into pockets")
	var pay2 := kernel.starlight.payout_if_due(live_met_dk + 2, kernel.tile_map, kernel.mailbox, kernel.session.world_seed, live_met_dk + 2)
	_assert(int(pay2.get("total", 0)) == 0, "Star shards settle strictly ONCE (no double payout)")

	# 3. Visitor Economies: 1.5x Floor Buy (ZERO impact on shop.lifetime_volume_bells!), 3-Specimen Commission, Rugs+Tickets, Gull 5 Parts!
	var dk_v := live_met_dk + 1
	kernel.clock.high_water_day_key = dk_v
	var vol_before := kernel.shop.lifetime_volume_bells
	kernel.visitors.active_plaza = {"visit_id": "v_bug_1", "vid": "visitor_chanming", "dk": dk_v, "commissioned": false}
	kernel.pockets.add_item("bug_common_butterfly", 1)
	var b_slot := -1
	for i in range(kernel.pockets.slots.size()):
		if String(kernel.pockets.get_slot(i).get("id", "")) == "bug_common_butterfly":
			b_slot = i; break
	_assert(b_slot >= 0, "Located bug_common_butterfly in pockets for visitor_chanming sale")
	var unit_q := IsleShopScript.quote_single_unit_sell(kernel.pockets.get_slot(b_slot), kernel.db, kernel.onboarding.native_fruit)
	var exp_15 := int((unit_q * 3) / 2)
	var bells_v0 := kernel.wallet.pocket_bells
	var vs_r := kernel.session.commit_op("player", "sell_chanming", func() -> Dictionary:
		return kernel.visitors.sell_critters_premium("visitor_chanming", [b_slot], dk_v, dk_v, kernel.pockets, kernel.wallet, kernel.db, kernel.onboarding.native_fruit)
	)
	_assert(bool(vs_r.get("ok", false)) and int(vs_r.get("payout", 0)) == exp_15 and kernel.wallet.pocket_bells == bells_v0 + exp_15, "visitor_chanming pays exact floor(base*3/2) integer Bells")
	_assert(kernel.shop.lifetime_volume_bells == vol_before, "Visitor 1.5x sales NEVER increment shop.lifetime_volume_bells")

	# 3-specimen commission -> next-day mail ledger delivers model_bug_common_butterfly!
	for _c in range(3):
		kernel.pockets.add_item("bug_common_butterfly", 1)
	var cm_r := kernel.session.commit_op("player", "comm_bug", func() -> Dictionary:
		return kernel.visitors.commission_specimen("visitor_chanming", "bug_common_butterfly", dk_v, dk_v, kernel.pockets, kernel.db)
	)
	_assert(bool(cm_r.get("ok", false)) and String(cm_r.get("model_id", "")) == "model_bug_common_butterfly", "3-specimen commission queues model_bug_common_butterfly in ledger")
	var flushed := kernel.visitors.flush_ledger(dk_v + 1, kernel.mailbox)
	_assert(flushed >= 1, "Next-day flush_ledger mails commissioned 3D specimen trophy")

	# Rug Merchant `visitor_rongsha`: S/M/L -> 1/2/3 tickets -> 5 tickets exchange!
	kernel.wallet.add_pocket_bells(20000, false)
	kernel.visitors.active_plaza = {"visit_id": "v_rug_1", "vid": "visitor_rongsha", "dk": dk_v, "commissioned": false}
	var br_l := kernel.visitors.buy_rug("L", dk_v, dk_v, kernel.session.world_seed, kernel.pockets, kernel.wallet, kernel.db)
	var br_m := kernel.visitors.buy_rug("M", dk_v, dk_v, kernel.session.world_seed, kernel.pockets, kernel.wallet, kernel.db)
	_assert(bool(br_l.get("ok", false)) and bool(br_m.get("ok", false)) and kernel.visitors.rug_tickets == 5, "L (3) + M (2) rugs yield 5 visitor_rongsha tickets")
	var red_r := kernel.visitors.redeem_rug_tickets(dk_v, dk_v, kernel.session.world_seed, kernel.pockets, kernel.db)
	_assert(bool(red_r.get("ok", false)) and kernel.visitors.rug_tickets == 0, "5 tickets redeem mystery wall/floor cleanly")

	# Beach Traveler `visitor_ouming`: bury 5 parts -> rollback rejects dig -> normal dig works -> rollover turns remaining to rusty_part!
	kernel.visitors.active_beach = {"visit_id": "v_gull_1", "vid": "visitor_ouming", "dk": dk_v}
	var buried := kernel.visitors._bury_gull_parts("v_gull_1", kernel.tile_map, kernel.session.world_seed, dk_v)
	kernel.visitors.gull = {"visit_id": "v_gull_1", "buried": buried, "returned": false, "done": false}
	_assert(buried.size() == 5, "visitor_ouming buries 5 comm_part spots on beach")
	var dig_rb := kernel.visitors.dig_gull_part(buried[0], dk_v, dk_v + 2, kernel.tile_map, kernel.pockets)
	_assert(not bool(dig_rb.get("ok", false)) and String(dig_rb.get("reason", "")) == "clock_rolled_back", "dig_gull_part strictly rejects clock rollback (cur_dk < hw_dk)")
	var dig_r := kernel.visitors.dig_gull_part(buried[0], dk_v, dk_v, kernel.tile_map, kernel.pockets)
	_assert(bool(dig_r.get("ok", false)) and kernel.visitors.count_valid_gull_parts(kernel.pockets) == 1, "Digging comm_part tags visit_id cleanly")
	var cl_v := kernel.visitors.close_visit(dk_v + 1, kernel.tile_map)
	_assert(int(cl_v.get("rusty_converted", 0)) == 4, "Un-dug comm_part placements convert to rusty_part at 05:00 close_visit")

	# Verify plaza stall buy rejects wrong visitor & clock rollback, AND crossing 19:00 syncs visitor_xingyu!
	kernel.tailor.ensure_daily_stock(kernel.db, kernel.session.world_seed, dk_v)
	kernel.visitors.active_plaza = {"visit_id": "v_rug_1", "vid": "visitor_rongsha", "dk": dk_v, "commissioned": false}
	var w_pre_st := kernel.wallet.pocket_bells
	kernel._on_visitor_buy_stall_item(0)
	_assert(kernel.wallet.pocket_bells == w_pre_st, "Stall purchase rejected when tailor_fangsha is NOT active plaza visitor")
	# Crossing 18:59 -> 19:00 on a scheduled star_night_dk automatically spawns visitor_xingyu (WITHOUT manually clearing signature)!
	var dt_18 := kernel.clock.get_datetime()
	var target_1859 := Time.get_unix_time_from_datetime_dict({"year": int(dt_18["year"]), "month": int(dt_18["month"]), "day": int(dt_18["day"]), "hour": 18, "minute": 59, "second": 50})
	kernel.clock.sim_now_utc_override = target_1859 - kernel.clock.timezone_offset_sec
	kernel.clock.fixed_offset_sec = 0
	var dk_star := kernel.clock.get_current_day_key()
	kernel.visitors.plan["star_night_dk"] = dk_star
	kernel.clock.high_water_day_key = dk_star
	kernel._sync_main_island_npcs()
	kernel._tick_m5_outdoor_runtime(0.05, kernel.get_player_cell(), kernel.clock.get_datetime(), false)
	_assert(not kernel.world_props._npc_actors.has("visitor_xingyu"), "At 18:59 before nightfall visitor_xingyu is not yet spawned")
	# Advance live clock 15 seconds across 19:00 boundary WITHOUT touching _last_visitors_today_sig!
	kernel.clock.sim_now_utc_override += 15
	kernel._tick_m5_outdoor_runtime(0.05, kernel.get_player_cell(), kernel.clock.get_datetime(), false)
	_assert(kernel._last_visitors_today_sig.find("visitor_xingyu") >= 0 and kernel.world_props._npc_actors.has("visitor_xingyu"), "Real 18:59 -> 19:00 transition automatically spawns visitor_xingyu 3D actor in world_props")
	# Upgrading Town Hall / syncing main island NPCs MUST preserve today's spawned visitor_xingyu actor!
	kernel._sync_main_island_npcs()
	_assert(kernel.world_props._npc_actors.has("visitor_xingyu"), "Main-island NPC resync (Town Hall upgrade / villager recruit) preserves active visitors")

	# Fault injection atomicity on rug purchase
	var cs_v_pre := IsleSaveScript.canonical_checksum(kernel.session.export_world_dict())
	var w_v_pre := kernel.wallet.pocket_bells
	kernel.save_store._test_fail_before_rename = true
	var fi_rug := kernel.session.commit_op("player", "rug_fail", func() -> Dictionary:
		return kernel.visitors.buy_rug("S", dk_v, dk_v, kernel.session.world_seed, kernel.pockets, kernel.wallet, kernel.db)
	)
	kernel.save_store._test_fail_before_rename = false
	_assert(not bool(fi_rug.get("ok", false)) and kernel.wallet.pocket_bells == w_v_pre and IsleSaveScript.canonical_checksum(kernel.session.export_world_dict()) == cs_v_pre, "Fault-injected visitor purchase rolls back atomically")

	# 4. Gateway Readonly Observe Fields (Opus §3.5 — ONLY 4 public fields, zero secret leaks!)
	var obs := kernel.resident_gateway._handle_observe("npc_1")
	var isle_obs: Dictionary = obs.get("isle", {}) as Dictionary
	_assert(isle_obs.has("visitors_today") and isle_obs.has("starry_night") and isle_obs.has("shop_tier") and isle_obs.has("tailor_open"), "Gateway observe includes all 4 M5 readonly isle fields")
	for secret_k in ["meteors", "wished", "otter", "rug_tickets", "ledger", "swimming", "swim_state"]:
		_assert(not isle_obs.has(secret_k), "Gateway observe does NOT leak secret field '%s'" % secret_k)

	_finish(kernel, tmp_root)


func _finish(kernel: Node, tmp_root: String = "") -> void:
	_dispose_kernel(kernel)
	if not tmp_root.is_empty():
		_cleanup_dir(ProjectSettings.globalize_path(tmp_root))
	print("ISLE_M5_VISITORS_%s pass=%d fail=%d" % ["PASS" if _fail == 0 else "FAIL", _pass, _fail])
	quit(0 if _fail == 0 else 1)
