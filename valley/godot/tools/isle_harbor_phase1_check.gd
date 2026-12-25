extends SceneTree
## Harbor ("海港") Phase 1 Comprehensive Headless Verification Suite (`isle_harbor_phase1_check.gd`):
##   1. `IsleHarborGen` deterministic `harbor_bay` map, twin-berth pier, 5 scenic outer corners,
##      interactive props, `is_harbor_no_place_cell` / exported JSON rule parity, full A* walkability,
##      and `IsleTerrainChunks` `bay` horizon skirt build (0 errors).
##   2. `IsleHarborIdentity` RSA-2048 keygen, `"hb_"` + 16-hex fingerprint, signature roundtrip +
##      tamper rejection, blocklist, and lossless v8 `IsleNookMiles` export/import checksum determinism.
##   3. Permanent `harbor_pass` (`sell_price == 0`, 1500 印记 `once: true`, survives storage move,
##      unlimited free departures with 0 tickets consumed) + strict manual-player-UI-only Agency Guard.
##   4. Full live `IsleKernel` Harbor excursion:
##      - Solo Hero departure (`pilot_haiyan` present, `starter_uchi` absent on Harbor)
##      - `main_tile_map.write_fence == true` + checksum integrity & exact v8 persistent module count
##      - `IsleMapModal` active Harbor map sync
##      - Unified `UTC+8` weather / 29.53d moon / 44714s tide (`seed = 20261225`) without mutating home `IsleClock`
##      - Desktop Pet Mode compatibility on Harbor without kicking Hero home
##      - Harbor ocean + freshwater fishing sharing main-island daily natural cap & zero catchable bugs
##      - Deferred `05:00` day rollover executing cleanly upon return home
##      - Crash-reboot safety (reloading save boots at home with Harbor pockets & crypto identity intact)
##      - ONE concise objective `IsleDailyLife` return entry with `villagers.documents` untouched.

const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleSaveScript = preload("res://scripts/isle/core/isle_save.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleTileNavScript = preload("res://scripts/isle/world/isle_tile_nav.gd")
const IsleTerrainChunksScript = preload("res://scripts/isle/world/isle_terrain_chunks.gd")
const IsleHarborGenScript = preload("res://scripts/isle/world/isle_harbor_gen.gd")
const IsleHarborIdentityScript = preload("res://scripts/isle/social/isle_harbor_identity.gd")
const IsleHarborExcursionScript = preload("res://scripts/isle/facilities/isle_harbor_excursion.gd")
const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")
const IsleNookStopScript = preload("res://scripts/isle/facilities/isle_nook_stop.gd")
const IsleFishingScript = preload("res://scripts/isle/activities/isle_fishing.gd")
const IsleMysteryTourScript = preload("res://scripts/isle/facilities/isle_mystery_tour.gd")
const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const IsleResidentGatewayScript = preload("res://scripts/isle/agents/isle_resident_gateway.gd")
const IsleAgentSceneScript = preload("res://scripts/isle/agents/isle_agent_scene.gd")
const IsleMaiBotContextScript = preload("res://scripts/isle/agents/isle_maibot_context.gd")
const IsleCabinUiScript = preload("res://scripts/isle/ui/isle_cabin_ui.gd")

var _pass: int = 0
var _fail: int = 0
var _failures: Array[String] = []
var _sections_done: int = 0


func _assert(cond: bool, label: String, detail: Variant = "") -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		var msg := "%s (%s)" % [label, str(detail)] if not str(detail).is_empty() else label
		_failures.append(msg)
		printerr("  [FAIL] %s" % msg)


func _initialize() -> void:
	call_deferred("_run_all")


func _run_all() -> void:
	print("=== MaiValley Harbor Phase 1 Verification Suite ===")
	var db := IsleContentDBScript.new()
	_assert(db.load_all(), "0.1 IsleContentDB loads cleanly", db.items.size())

	_test_harbor_map_and_bay_skirt(db)
	_test_harbor_crypto_identity(db)
	_test_harbor_pass_item_and_catalog(db)
	await _test_live_kernel_harbor_lifecycle(db)
	_assert(_sections_done == 4, "9.1 All 4 Harbor Phase 1 sections completed", _sections_done)

	if _fail > 0:
		printerr("ISLE_HARBOR_PHASE1_CHECK_FAIL pass=%d fail=%d" % [_pass, _fail])
		for f_msg in _failures:
			printerr("  -> %s" % f_msg)
		quit(1)
		return
	print("ISLE_HARBOR_PHASE1_CHECK_PASS pass=%d fail=0" % _pass)
	quit(0)


func _test_harbor_map_and_bay_skirt(db: IsleContentDBScript) -> void:
	print("-- 1. IsleHarborGen Bay Map, Twin-Berth Pier, 5 Corners, No-Place Mask & Bay Skirt --")
	var g1 := IsleHarborGenScript.generate_harbor_map(db)
	var g2 := IsleHarborGenScript.generate_harbor_map(db)
	var hmap := g1.get("tile_map", null) as IsleTileMapScript
	var hmap2 := g2.get("tile_map", null) as IsleTileMapScript
	_assert(hmap != null and hmap2 != null, "1.1 generate_harbor_map returns valid IsleTileMap")
	if hmap == null or hmap2 == null:
		return

	var dig1 := IsleMysteryTourScript._fast_tile_map_digest(hmap)
	var dig2 := IsleMysteryTourScript._fast_tile_map_digest(hmap2)
	_assert(dig1 == dig2 and not dig1.is_empty(), "1.2 generate_harbor_map is 100% deterministic", "%s vs %s" % [dig1, dig2])
	_assert(hmap.is_harbor_bay(), "1.3 harbor map reports is_harbor_bay() == true")
	_assert(not hmap.is_lake(), "1.4 harbor map keeps is_lake() == false for ocean tide & swash shaders")

	# Verify terrain ingredients: mountain waterfall, freshwater pond, creek/river, ocean bay, sandy beaches
	var wf_cnt := 0
	var pond_cnt := 0
	var river_cnt := 0
	var sea_cnt := 0
	var beach_cnt := 0
	var high_alpine_cnt := 0
	for cz in range(IsleTileMapScript.HEIGHT):
		for cx in range(IsleTileMapScript.WIDTH):
			var gr := hmap.get_ground(cx, cz)
			if gr == IsleTileMapScript.Ground.WATERFALL:
				wf_cnt += 1
			elif gr == IsleTileMapScript.Ground.POND:
				pond_cnt += 1
			elif gr == IsleTileMapScript.Ground.RIVER:
				river_cnt += 1
			elif gr == IsleTileMapScript.Ground.SEA:
				sea_cnt += 1
			elif gr == IsleTileMapScript.Ground.BEACH:
				beach_cnt += 1
			if hmap.get_height(cx, cz) >= 2 and not hmap.is_water_cell(cx, cz):
				high_alpine_cnt += 1
	_assert(wf_cnt >= 2, "1.5 mountain waterfall cells present", wf_cnt)
	_assert(pond_cnt >= 16, "1.6 freshwater pond cells present", pond_cnt)
	_assert(river_cnt >= 20, "1.7 freshwater creek cells feeding into East bay", river_cnt)
	_assert(sea_cnt >= 1200, "1.8 South & East tidal ocean bay cells present", sea_cnt)
	_assert(beach_cnt >= 40, "1.9 tidal beach cove cells present", beach_cnt)
	_assert(high_alpine_cnt >= 200, "1.10 North & West elevated alpine ridges present", high_alpine_cnt)

	# Verify twin-berth pier & 5 scenic corners
	var berth_cells: Dictionary = hmap.landmarks.get("berth_cells", {}) as Dictionary
	var b_west: Array = berth_cells.get("west_seaplane", []) as Array
	var b_east: Array = berth_cells.get("east_ferry", []) as Array
	_assert(b_west.size() == 2 and b_east.size() == 2, "1.11 twin-berth south pier landmarks defined", berth_cells)
	var corners: Array = g1.get("corners", []) as Array
	_assert(corners.size() == 5, "1.12 5 quiet outer scenic corners defined", corners.size())

	# Verify interactive props (campfire, sit-able seats, warm lamps, lighthouse)
	var has_campfire := false
	var seat_cnt := 0
	var light_cnt := 0
	var has_lighthouse := false
	for pv in hmap.placements.values():
		var pd := pv as Dictionary
		var iid := String(pd.get("item_id", ""))
		if iid == "furn_campfire":
			has_campfire = true
		if iid == "furn_harbor_lighthouse" or String(pd.get("kind", "")) == "harbor_grand_lighthouse":
			has_lighthouse = true
		if db.item_has_tag(iid, "seat"):
			seat_cnt += 1
		if db.item_has_tag(iid, "light"):
			light_cnt += 1
	_assert(has_campfire, "1.13 Harbor has interactive furn_campfire")
	_assert(seat_cnt >= 8, "1.14 Harbor has >= 8 sit-able benches/stools", seat_cnt)
	_assert(light_cnt >= 6, "1.15 Harbor has >= 6 warm lamps/lanterns", light_cnt)
	_assert(has_lighthouse, "1.16 Harbor has coastal lighthouse landmark")

	# Verify no-place mask & JSON rule parity (P1-2: server-aligned 11 rects + ocean mask across all 10,752 cells!)
	var spawn_c: Vector2i = g1.get("spawn_cell", IsleHarborGenScript.SPAWN_CELL) as Vector2i
	var rules: Dictionary = IsleHarborGenScript.export_no_place_rules_dict()
	var rects_arr: Array = rules.get("rects", []) as Array
	_assert(rects_arr.size() == 16, "1.17 export_no_place_rules_dict has all 16 server-aligned rects (incl. Phase 5/6 landmarks)", rects_arr.size())
	_assert(IsleHarborGenScript.is_harbor_no_place_cell(spawn_c.x, spawn_c.y), "1.18 spawn arrival cell is in no-place mask")
	_assert(IsleHarborGenScript.is_harbor_no_place_cell(56, 76), "1.19 south twin-berth pier deck is in no-place mask")
	_assert(IsleHarborGenScript.is_harbor_no_place_cell(56, 62), "1.20 central arrival walkway is in no-place mask")
	_assert(IsleHarborGenScript.is_harbor_no_place_cell(67, 39), "1.20b NE stone ramp (ne_stone_ramp) is in no-place mask")
	_assert(IsleHarborGenScript.is_harbor_no_place_cell(50, 3) and IsleHarborGenScript.is_harbor_no_place_cell(3, 50), "1.20c north & west ridge margins are in no-place mask")
	_assert(IsleHarborGenScript.is_harbor_ocean_cell(95, 50) and IsleHarborGenScript.is_harbor_no_place_cell(95, 50), "1.20d East ocean bay cell blocked by is_harbor_ocean_cell + no-place mask")
	_assert(not IsleHarborGenScript.is_harbor_no_place_cell(35, 58), "1.21 open West meadow clearing allows placement")
	for cv_np in corners:
		var cd_np := cv_np as Dictionary
		var ca_np: Array = cd_np.get("cell", []) as Array
		_assert(not IsleHarborGenScript.is_harbor_no_place_cell(int(ca_np[0]), int(ca_np[1])), "1.21b scenic corner '%s' remains placeable" % String(cd_np.get("id", "")), ca_np)
	var parity_mismatches := 0
	var max_dh := 0
	for cz in range(IsleTileMapScript.HEIGHT):
		for cx in range(IsleTileMapScript.WIDTH):
			var direct := IsleHarborGenScript.is_harbor_no_place_cell(cx, cz)
			var from_rules := IsleHarborGenScript.is_harbor_ocean_cell(cx, cz)
			if not from_rules:
				for rv in rects_arr:
					var rd := rv as Dictionary
					if cx >= int(rd["x0"]) and cx <= int(rd["x1"]) and cz >= int(rd["z0"]) and cz <= int(rd["z1"]):
						from_rules = true
						break
			if direct != from_rules:
				parity_mismatches += 1
			var h0 := hmap.get_height(cx, cz)
			for dn: Vector2i in [Vector2i(1, 0), Vector2i(0, 1)]:
				var nx := cx + dn.x
				var nz := cz + dn.y
				if IsleTileMapScript.in_bounds(nx, nz):
					var dh := absi(h0 - hmap.get_height(nx, nz))
					if dh > max_dh:
						max_dh = dh
	_assert(parity_mismatches == 0, "1.22 exported JSON no-place rules + ocean mask match is_harbor_no_place_cell 100% (10,752 cells)", parity_mismatches)
	_assert(max_dh <= 1, "1.22b P2-1 full-map 4-neighbor cliff continuity max_dh <= 1 (incl. cx=0/cz=0 edges)", max_dh)

	# Verify full A* walkable nav connectivity from pier spawn to central plaza and all 5 outer scenic corners
	var nav := IsleTileNavScript.new()
	nav.setup(hmap)
	_assert(nav.is_walkable(spawn_c.x, spawn_c.y), "1.23 Harbor pier spawn cell is walkable", spawn_c)
	var plaza_center := Vector2i(56, 60)
	var p_plaza := nav.find_path_cells(spawn_c, plaza_center)
	_assert(bool(p_plaza.get("ok", false)), "1.24 Pier spawn connects via A* to central gathering plaza", p_plaza)
	for cv in corners:
		var cd := cv as Dictionary
		var ca: Array = cd.get("cell", []) as Array
		var target_c := Vector2i(int(ca[0]), int(ca[1]))
		var res_p := nav.find_path_cells(spawn_c, target_c)
		_assert(bool(res_p.get("ok", false)), "1.25 Pier spawn connects via A* to corner '%s'" % String(cd.get("id", "")), target_c)

	# Verify IsleTerrainChunks bay horizon skirt & chunk build with 0 errors
	var tc := IsleTerrainChunksScript.new()
	root.add_child(tc)
	var mat_g := ShaderMaterial.new()
	mat_g.shader = load("res://shaders/meadow_grass.gdshader")
	tc.setup(hmap, null, mat_g)
	tc.apply_time_of_day(0.0, Color(0.95, 0.96, 1.0), 0.0, 0.0, 0.0, 0.35, 0.0)
	var acre_sp := IsleTileMapScript.cell_to_acre(spawn_c.x, spawn_c.y)
	tc.set_active_window(acre_sp, 1, true)
	var has_bay_meshes := tc._horizon_water_mi != null and tc._horizon_water_mi.mesh != null and tc._horizon_ground_mi != null and tc._horizon_ground_mi.mesh != null and tc._horizon_cliff_mi != null and tc._horizon_cliff_mi.mesh != null
	_assert(tc._horizon_skirt_root != null and tc._horizon_skirt_root.get_child_count() >= 3 and has_bay_meshes, "1.26 bay horizon skirt builds alpine mountain + ocean bay geometry", tc._horizon_skirt_root.get_child_count() if tc._horizon_skirt_root != null else 0)
	_assert(not bool(tc.mat_water.get_shader_parameter("lake_mode")), "1.27 bay water shader keeps lake_mode == false (ocean tide + swash)")
	var tint_val := float(tc.mat_ground.get_shader_parameter("lake_forest_tint"))
	_assert(tint_val > 0.35 and tint_val < 0.50, "1.28 bay ground shader blends alpine ridge tint (>0.35) + wet beach sand (<0.50)", tint_val)
	tc.queue_free()
	_sections_done += 1


func _test_harbor_crypto_identity(db: IsleContentDBScript) -> void:
	print("-- 2. IsleHarborIdentity RSA-2048, Fingerprint, Signature & v8 Save Determinism --")
	var nm_fresh := IsleNookMilesScript.new()
	nm_fresh.setup(db)
	_assert(not nm_fresh.harbor_identity.has_identity(), "2.1 fresh save lazily defers RSA keygen")
	_assert(not nm_fresh.to_dict().has("harbor_identity"), "2.2 untouched v8 save omits harbor_identity key (zero diff on old saves)")

	var gen_r := nm_fresh.harbor_identity.ensure_identity()
	_assert(bool(gen_r.get("ok", false)) and bool(gen_r.get("generated", false)), "2.3 RSA-2048 keypair generated cleanly", gen_r)
	var fp := nm_fresh.harbor_identity.fp_id
	_assert(fp.begins_with("hb_") and fp.length() == 19, "2.4 fingerprint matches hb_ + 16 hex chars", fp)
	var raw_spki := Marshalls.base64_to_raw(nm_fresh.harbor_identity.pub_spki_b64)
	var hc := HashingContext.new()
	hc.start(HashingContext.HASH_SHA256)
	hc.update(raw_spki)
	var expected_fp := "hb_" + hc.finish().hex_encode().substr(0, 16)
	_assert(fp == expected_fp, "2.5 fingerprint matches SHA-256(SPKI DER) prefix", "%s vs %s" % [fp, expected_fp])

	# Signature roundtrip + tamper rejection
	var ts_ms := 1766620800000
	var signed := nm_fresh.harbor_identity.sign_harbor_auth("hb_public_01", ts_ms, "nonce_xyz789")
	_assert(bool(signed.get("ok", false)) and not String(signed.get("sig_b64", "")).is_empty(), "2.6 sign_harbor_auth succeeds", signed)
	var sig_b64 := String(signed.get("sig_b64", ""))
	_assert(IsleHarborIdentityScript.verify_harbor_auth(nm_fresh.harbor_identity.pub_pem, fp, "hb_public_01", ts_ms, "nonce_xyz789", sig_b64), "2.7 verify_harbor_auth accepts valid signature")
	_assert(not IsleHarborIdentityScript.verify_harbor_auth(nm_fresh.harbor_identity.pub_pem, fp, "hb_public_02", ts_ms, "nonce_xyz789", sig_b64), "2.8 verify_harbor_auth rejects tampered room_code")
	_assert(not IsleHarborIdentityScript.verify_harbor_auth(nm_fresh.harbor_identity.pub_pem, fp, "hb_public_01", ts_ms + 1, "nonce_xyz789", sig_b64), "2.9 verify_harbor_auth rejects tampered ts_ms")
	_assert(not IsleHarborIdentityScript.verify_harbor_auth(nm_fresh.harbor_identity.pub_pem, fp, "hb_public_01", ts_ms, "nonce_bad", sig_b64), "2.10 verify_harbor_auth rejects tampered nonce")

	# Blocklist & lossless v8 export/import roundtrip
	_assert(nm_fresh.harbor_identity.set_blocked("hb_deadbeef00112233", true), "2.11 set_blocked adds valid fp")
	_assert(nm_fresh.harbor_identity.is_blocked("hb_deadbeef00112233"), "2.12 is_blocked returns true")
	_assert(not nm_fresh.harbor_identity.set_blocked(fp, true), "2.13 cannot self-block own fingerprint")

	var d1 := nm_fresh.to_dict()
	var nm_reloaded := IsleNookMilesScript.new()
	nm_reloaded.setup(db)
	nm_reloaded.from_dict(d1)
	var d2 := nm_reloaded.to_dict()
	_assert(IsleSaveScript.canonical_checksum(d1) == IsleSaveScript.canonical_checksum(d2), "2.14 v8 nook_miles export/import with harbor_identity is byte-deterministic")
	_assert(nm_reloaded.harbor_identity.fp_id == fp, "2.15 reloaded fp_id preserved")
	_assert(nm_reloaded.harbor_identity.is_blocked("hb_deadbeef00112233"), "2.16 reloaded blocklist preserved")
	_assert(nm_reloaded.validate_state().is_empty(), "2.17 nook_miles.validate_state() passes with harbor_identity", nm_reloaded.validate_state())
	var signed_reload := nm_reloaded.harbor_identity.sign_harbor_auth("hb_public_01", ts_ms, "nonce_reload")
	_assert(IsleHarborIdentityScript.verify_harbor_auth(nm_fresh.harbor_identity.pub_pem, fp, "hb_public_01", ts_ms, "nonce_reload", String(signed_reload.get("sig_b64", ""))), "2.18 reloaded private key signs valid messages verified by original pubkey")
	_sections_done += 1


func _test_harbor_pass_item_and_catalog(db: IsleContentDBScript) -> void:
	print("-- 3. Permanent harbor_pass Item, Catalog Contract & Gateway Agency Guard --")
	var hp_def := db.get_item("harbor_pass")
	_assert(not hp_def.is_empty(), "3.1 harbor_pass exists in items_core.json")
	_assert(int(hp_def.get("sell_price", -1)) == 0, "3.2 harbor_pass sell_price == 0", hp_def.get("sell_price", -1))
	_assert(int(hp_def.get("buy_price", -1)) == 0, "3.3 harbor_pass buy_price == 0", hp_def.get("buy_price", -1))
	_assert(int(hp_def.get("stack_limit", 0)) == 1, "3.4 harbor_pass stack_limit == 1", hp_def.get("stack_limit", 0))
	_assert(db.item_has_tag("harbor_pass", "unsellable") and db.item_has_tag("harbor_pass", "key_item"), "3.5 harbor_pass tagged unsellable + key_item", hp_def.get("tags", []))

	var found_offer := {}
	for o in IsleNookStopScript.MILES_CATALOG:
		if String(o.get("id", "")) == "harbor_pass":
			found_offer = o
			break
	_assert(not found_offer.is_empty(), "3.6 harbor_pass offer exists in IsleNookStop.MILES_CATALOG")
	_assert(int(found_offer.get("cost", 0)) == 1500 and bool(found_offer.get("once", false)), "3.7 harbor_pass costs 1500 印记 and once == true", found_offer)

	# Gateway Agency Guard: zero harbor departure verb exposed to external agents
	var has_harbor_verb := false
	for v_s in IsleResidentGatewayScript.ISLE_VERBS:
		if "harbor" in String(v_s).to_lower():
			has_harbor_verb = true
	_assert(not has_harbor_verb, "3.8 IsleResidentGateway exposes ZERO harbor departure verb")
	_sections_done += 1


func _test_live_kernel_harbor_lifecycle(db: IsleContentDBScript) -> void:
	print("-- 4. Live IsleKernel Harbor Excursion, Solo Hero, UTC+8 Weather/Tide, Fishing Cap, Rollover & Crash Safety --")
	var tmp_dir := OS.get_user_data_dir().path_join("harbor_phase1_%d" % Time.get_ticks_usec())
	# Base UTC = 2026-06-14 20:55:00 UTC -> 2026-06-15 04:55:00 UTC+8 (5 min before 05:00 rollover!)
	var base_utc := Time.get_unix_time_from_datetime_dict({"year": 2026, "month": 6, "day": 14, "hour": 20, "minute": 55, "second": 0})
	var args := PackedStringArray(["--isle-slot=harbor_p1", "--isle-seed=20260615", "--isle-sim-utc=%d" % base_utc, "--no-resident-gateway"])
	var k := IsleKernelScript.new()
	root.add_child(k)
	var boot := k.boot(null, args, tmp_dir)
	_assert(bool(boot.get("ok", false)), "4.1 live IsleKernel boots cleanly", boot)
	if not bool(boot.get("ok", false)):
		k.queue_free()
		return

	# Check hard v8 + persistent module count + modal/app budget contracts
	_assert(IsleSaveScript.CURRENT_VERSION == 8, "4.2 IsleSave.CURRENT_VERSION == 8", IsleSaveScript.CURRENT_VERSION)
	_assert(k.session._modules.size() == 38, "4.3 exact 38 persistent modules in IsleSession (zero new top-level save modules)", k.session._modules.size())
	_assert(k.ui_root.MODAL_DEFS.size() <= 34, "4.4 MODAL_DEFS <= 34", k.ui_root.MODAL_DEFS.size())

	# Complete Day-1 check-in & place partner cabin + tent so travel is unlocked
	k._on_checkin_completed("小满", "clover", "north", 1)
	k.ui_root.dialogue.close_dialogue()
	k._do_place_partner_cabin(k.tile_map.get_plaza_cabin_cell(), false)
	var tent_site := Vector2i(k.tile_map.get_plaza_origin().x - 5, k.tile_map.get_plaza_origin().y + 1)
	for tz in range(36, 56):
		var found_t := false
		for tx in range(38, 70):
			if k.onboarding.can_pitch_tent_at(k.tile_map, tx, tz):
				tent_site = Vector2i(tx, tz)
				found_t = true
				break
		if found_t:
			break
	k._do_pitch_tent(tent_site)
	_assert(not k.villagers.cabin_pending and not k.onboarding.tent_pending, "4.5 Day-1 partner cabin and player tent settled")

	# Verify locked Harbor before redemption
	_assert(not k.nook_stop.has_harbor_pass(k.pockets, k.home), "4.6 harbor_pass initially locked")
	var dep_locked := k.depart_to_harbor(true)
	_assert(not bool(dep_locked.get("ok", false)) and String(dep_locked.get("reason", "")) == "harbor_pass_required", "4.7 departure blocked before harbor_pass redemption", dep_locked)

	# Grant 3000 印记 + flimsy rod, redeem harbor_pass (1500 印记, once: true)
	k.session.commit_op("test", "grant_miles_and_rod", func() -> Dictionary:
		k.wallet.add_miles(3000)
		k.pockets.add_item("tool_flimsy_rod", 1)
		return {"ok": true}
	)
	var miles_before := k.wallet.miles
	k._on_stop_redeem_miles("harbor_pass")
	_assert(k.wallet.miles == miles_before - 1500, "4.8 harbor_pass costs exactly 1500 印记", "%d -> %d" % [miles_before, k.wallet.miles])
	_assert(k.nook_stop.has_harbor_pass(k.pockets, k.home), "4.9 harbor_pass unlocked after redemption")
	_assert(k.pockets.count_item("harbor_pass") == 1, "4.10 harbor_pass item delivered to pockets")

	# Double redemption blocked
	var red2 := k.nook_stop.redeem_miles_offer("harbor_pass", k.wallet, k.pockets, k.diy, k.nook_miles, k.terraforming, k.island_eval, k.db, k.tile_map.is_lake(), k.villagers, k.ugc_registry, k.designs)
	_assert(not bool(red2.get("ok", false)) and String(red2.get("reason", "")) == "already_redeemed", "4.11 second harbor_pass redemption blocked", red2)

	# P3-1: harbor_pass non-giftable, undroppable, and exposes open_airport shortcut in pocket modal on main island
	var hp_slot := -1
	for si_hp in range(k.pockets.capacity):
		if String(k.pockets.get_slot(si_hp).get("id", "")) == "harbor_pass":
			hp_slot = si_hp
			break
	_assert(hp_slot >= 0, "4.11b harbor_pass found in pockets for P3-1 check", hp_slot)
	if hp_slot >= 0:
		k.ui_root.gift_picker_modal.open_for_villager("starter_uchi", "搭档")
		_assert(not k.ui_root.gift_picker_modal._is_slot_giftable(hp_slot), "4.11c P3-1 harbor_pass excluded from GiftPickerModal")
		k.ui_root.gift_picker_modal.close_modal()
		var gift_hp := k.villagers.give_gift("starter_uchi", hp_slot, false, k.clock.get_current_day_key(), k.pockets, k.wallet, k.db, k.onboarding.native_fruit, k.session.world_seed, k.mailbox, k.nook_miles)
		_assert(not bool(gift_hp.get("ok", false)), "4.11d P3-1 villagers.give_gift rejects harbor_pass", gift_hp)
		k.ui_root.pocket_modal.open_modal()
		k.ui_root.pocket_modal._open_slot_popover(hp_slot)
		var hp_act_ids: Array[String] = []
		for pa_v in k.ui_root.pocket_modal._popover_actions:
			hp_act_ids.append(String((pa_v as Dictionary).get("id", "")))
		_assert(hp_act_ids.has("open_airport") and not hp_act_ids.has("drop"), "4.11e P3-1 harbor_pass pocket menu exposes open_airport and hides drop", hp_act_ids)
		k.ui_root.pocket_modal.close_modal()
		k._on_pocket_action("drop", hp_slot, {})
		_assert(k.pockets.count_item("harbor_pass") == 1, "4.11f P3-1 dropping harbor_pass rejected; stays in pockets")

	# Move harbor_pass out of pockets into home storage -> permanent pass STILL grants access!
	k.session.commit_op("test", "stow_pass_to_storage", func() -> Dictionary:
		for si in range(k.pockets.capacity):
			if String(k.pockets.get_slot(si).get("id", "")) == "harbor_pass":
				k.pockets.remove_slot(si, 1)
				k.home._append_or_merge_storage("harbor_pass", 1, 0, "", {}, k.db)
				break
		return {"ok": true}
	)
	_assert(k.pockets.count_item("harbor_pass") == 0 and k.nook_stop.has_harbor_pass(k.pockets, k.home), "4.12 harbor_pass remains permanently active even when stored at home")

	# Strict Agency Guard: non-UI departure MUST fail!
	var dep_auto := k.depart_to_harbor(false)
	_assert(not bool(dep_auto.get("ok", false)) and String(dep_auto.get("reason", "")) == "manual_player_ui_only", "4.13 non-UI depart_to_harbor(false) rejected", dep_auto)
	var dep_default := k.depart_to_harbor()
	_assert(not bool(dep_default.get("ok", false)) and String(dep_default.get("reason", "")) == "manual_player_ui_only", "4.14 default depart_to_harbor() rejected", dep_default)

	# Verify AirportModal shows unlocked Harbor route & triggers departure cleanly
	k.ui_root.open_airport()
	_assert(k.ui_root.airport_modal.is_harbor_unlocked(), "4.15 IsleAirportModal detects unlocked harbor_pass")
	var tickets_before := k.pockets.count_item("nook_miles_ticket")
	var main_digest_before := IsleMysteryTourScript._fast_tile_map_digest(k.tile_map)
	var clock_tz_before := k.clock.timezone_offset_sec
	var clock_utc_before := k.clock.sim_now_utc_override
	var clock_day_before := k.clock.get_current_day_key()
	var docs_before := IsleSaveScript.canonical_checksum(k.villagers.documents)

	# Pre-seed 3 natural fish catches on main island today to prove shared daily quota
	var dk_today := k.clock.get_current_day_key()
	k.session.commit_op("test", "seed_main_fish_cap", func() -> Dictionary:
		k.critterpedia.daily_fish_spawn_day_key = dk_today
		k.critterpedia.daily_fish_spawn_count = 3
		return {"ok": true}
	)

	# Trigger departure via AirportModal manual UI method!
	k.world_props._m8_sakura_tinted = true
	k.ui_root.airport_modal.activate_harbor_departure()
	_assert(k.is_on_harbor(), "4.16 IsleAirportModal manual CTA activates Harbor excursion")
	_assert(not k.world_props._m8_sakura_tinted, "4.16b P2-2 sakura tint reset on Harbor departure")
	_assert(k.pockets.count_item("nook_miles_ticket") == tickets_before, "4.17 Harbor departure consumes 0 nook_miles_ticket")
	_assert(k.harbor_identity.has_identity() and k.harbor_identity.fp_id.begins_with("hb_"), "4.18 Harbor departure lazily persists save-bound RSA-2048 fp_id", k.harbor_identity.fp_id)
	_assert(k.tile_map.write_fence == true, "4.19 main_tile_map.write_fence == true while on Harbor")
	_assert(k.world_props._npc_actors.has("pilot_haiyan"), "4.20 pilot_haiyan present on Harbor pier")
	_assert(not k.world_props._npc_actors.has("starter_uchi"), "4.21 Hero departs SOLO: starter_uchi NOT spawned on Harbor")
	_assert(k.ui_root.map_modal != null and k.ui_root.map_modal.tile_map == k.harbor_excursion.harbor_map, "4.22 full map IsleMapModal synced to Harbor map")

	# Verify Desktop Pet Mode compatibility on Harbor (does NOT kick Hero home!)
	if k.desktop_pet_mode != null:
		k.desktop_pet_mode.allow_headless_sim_for_test = true
	var pet_in := k.enter_desktop_pet_mode()
	_assert(bool(pet_in.get("ok", false)) and k.is_desktop_pet_active() and k.is_on_harbor(), "4.23 Desktop Pet Mode enters cleanly on Harbor without kicking home", pet_in)
	k.exit_desktop_pet_mode()
	_assert(not k.is_desktop_pet_active() and k.is_on_harbor(), "4.24 exiting Desktop Pet Mode keeps Hero at Harbor")

	# Verify unified UTC+8 Harbor weather/tide/moon without mutating home IsleClock
	# 2026-07-20 06:30:00 UTC -> 2026-07-20 14:30:00 UTC+8
	var h_sim_utc := Time.get_unix_time_from_datetime_dict({"year": 2026, "month": 7, "day": 20, "hour": 6, "minute": 30, "second": 0})
	k.harbor_excursion.sim_utc_override = h_sim_utc
	var snap_clk := k.get_display_clock_snapshot()
	_assert(String(snap_clk.get("hm", "")) == "14:30" and bool(snap_clk.get("is_harbor", false)), "4.25 Harbor display clock anchored to UTC+8", snap_clk)
	var w_hb := k.get_live_weather_sample()
	_assert(int(w_hb.get("harbor_weather_seed", 0)) == 20261225, "4.26 Harbor weather uses deterministic seed 20261225", w_hb)
	_assert(float(w_hb.get("moon_phase", -1.0)) >= 0.0 and float(w_hb.get("moon_phase", 2.0)) <= 1.0, "4.27 Harbor lunar phase valid", w_hb.get("moon_phase"))
	_assert(float(w_hb.get("tide_level", -9.0)) >= -1.01 and float(w_hb.get("tide_level", 9.0)) <= 1.01, "4.28 Harbor 44714s semidiurnal tide valid", w_hb.get("tide_level"))
	_assert(k.clock.timezone_offset_sec == clock_tz_before and k.clock.sim_now_utc_override == clock_utc_before, "4.29 home IsleClock offset/time completely unmutated by Harbor UTC+8")

	# P2-3: NookPhone top bar & CameraMode watermark sync to Harbor UTC+8 clock & location
	var phone_snap: Dictionary = k.ui_root.nook_phone._get_phone_clock_snapshot()
	var cam_snap: Dictionary = k.ui_root.camera_mode._get_camera_clock_snapshot()
	_assert(bool(phone_snap.get("is_harbor", false)) and String(phone_snap.get("hm", "")) == "14:30", "4.29b P2-3 NookPhone top bar uses Harbor UTC+8 clock", phone_snap)
	_assert(bool(cam_snap.get("is_harbor", false)) and String(cam_snap.get("hm", "")) == "14:30", "4.29c P2-3 CameraMode watermark uses Harbor UTC+8 clock", cam_snap)

	# P3-2: Low-tide rock pools on Harbor use HARBOR_WEATHER_SEED (20261225) & harbor_day_key
	k._sync_isle_atmosphere(true)
	var exp_rp := k.terrain_chunks.get_low_tide_rock_pool_cells(float(w_hb.get("tide_level", 0.0)), IsleHarborExcursionScript.HARBOR_WEATHER_SEED, k.harbor_excursion.get_harbor_day_key())
	_assert(k.get_low_tide_rock_pool_cells() == exp_rp, "4.29d P3-2 Harbor low-tide rock pools use seed 20261225 & harbor_day_key")

	# P0-1: Pocket place/place_3d/drop/plant/bury_bells/apply_compost blocked on Harbor (0 item evaporation, 0 decor_placed_peak pollution!)
	var peak_before_hb := k.nook_miles.get_stat("decor_placed_peak")
	var hb_decor_cnt := k.trees.count_outdoor_placed_decor(k.harbor_excursion.harbor_map)
	_assert(hb_decor_cnt == 0, "4.29e P0-1 count_outdoor_placed_decor excludes Harbor builtin furniture", hb_decor_cnt)
	k.session.commit_op("test", "grant_p0_test_items", func() -> Dictionary:
		k.pockets.add_item("furn_camp_stool", 1)
		k.pockets.add_item("seed_rose_red", 1)
		k.pockets.add_item("compost_mulch", 1)
		k.pockets.add_item("bells_bag_1000", 1)
		k.pockets.add_item("tool_iron_axe", 1)
		k.pockets.add_item("tool_flimsy_shovel", 1)
		k.pockets.add_item("tool_flimsy_watering_can", 1)
		return {"ok": true}
	)
	var stool_slot := -1
	var seed_slot := -1
	var mulch_slot := -1
	var bag_slot := -1
	for si_p0 in range(k.pockets.capacity):
		var sid_p0 := String(k.pockets.get_slot(si_p0).get("id", ""))
		if sid_p0 == "furn_camp_stool": stool_slot = si_p0
		elif sid_p0 == "seed_rose_red": seed_slot = si_p0
		elif sid_p0 == "compost_mulch": mulch_slot = si_p0
		elif sid_p0 == "bells_bag_1000": bag_slot = si_p0
	k.ui_root.pocket_modal.open_modal()
	_assert(k.ui_root.pocket_modal.on_harbor_mode, "4.29f P0-1 IslePocketModal sets on_harbor_mode == true on Harbor")
	k.ui_root.pocket_modal._open_slot_popover(stool_slot)
	var stool_acts: Array[String] = []
	for sa_v in k.ui_root.pocket_modal._popover_actions:
		stool_acts.append(String((sa_v as Dictionary).get("id", "")))
	_assert(not stool_acts.has("place_3d") and not stool_acts.has("drop"), "4.29g P0-1 PocketModal hides place_3d & drop on Harbor", stool_acts)
	k.ui_root.pocket_modal.close_modal()
	k._on_pocket_action("place", stool_slot, {})
	k._on_pocket_action("place_3d", stool_slot, {})
	k._on_pocket_action("drop", stool_slot, {})
	k._on_pocket_action("plant", seed_slot, {})
	k._on_pocket_action("bury_bells", bag_slot, {})
	k._on_pocket_action("apply_compost", mulch_slot, {})
	_assert(k.pockets.count_item("furn_camp_stool") == 1 and k.pockets.count_item("seed_rose_red") == 1 and k.pockets.count_item("bells_bag_1000") == 1 and k.pockets.count_item("compost_mulch") == 1, "4.29h P0-1 Harbor pocket place/drop/plant/bury_bells/compost never deducts or evaporates pocket items")
	_assert(k.nook_miles.get_stat("decor_placed_peak") == peak_before_hb, "4.29i P0-1 Harbor never inflates decor_placed_peak", "%d vs %d" % [k.nook_miles.get_stat("decor_placed_peak"), peak_before_hb])

	# P1-1: Harbor builtin trees & flowers protected against chop/fell/shake/shovel/water/ornamental with 0 save pollution
	var hb_tree_pid := ""
	var hb_tree_cell := Vector2i(-1, -1)
	var hb_flw_pid := ""
	var hb_flw_cell := Vector2i(-1, -1)
	for pk_hb in k.harbor_excursion.harbor_map.placements.keys():
		var pd_hb := k.harbor_excursion.harbor_map.placements[pk_hb] as Dictionary
		var kd_hb := String(pd_hb.get("kind", ""))
		if hb_tree_pid.is_empty() and kd_hb in ["pine_tree", "cedar_tree", "hardwood_tree", "palm_tree", "tree"]:
			hb_tree_pid = String(pk_hb)
			hb_tree_cell = Vector2i(int(pd_hb["cx"]), int(pd_hb["cz"]))
		elif hb_flw_pid.is_empty() and kd_hb == "flower":
			hb_flw_pid = String(pk_hb)
			hb_flw_cell = Vector2i(int(pd_hb["cx"]), int(pd_hb["cz"]))
	_assert(not hb_tree_pid.is_empty() and not hb_flw_pid.is_empty(), "4.29j found Harbor builtin tree & flower for P1-1 check")
	k.pockets.equip_slot(k._find_tool_slot_by_kind("axe"))
	var t_acts_hb := k._build_outdoor_placement_actions(k.harbor_excursion.harbor_map, k.harbor_excursion.harbor_map.placements[hb_tree_pid], hb_tree_cell, true, Vector3.ZERO, true)
	_assert(t_acts_hb.is_empty(), "4.29k P1-1 Harbor builtin tree exposes zero chop/fell/shake actions", t_acts_hb)
	k._last_context_target = {"kind": "chop_tree", "pid": hb_tree_pid, "cell": hb_tree_cell}
	k._execute_context_target_action(k._last_context_target)
	k._last_context_target = {"kind": "fell_tree", "pid": hb_tree_pid, "cell": hb_tree_cell}
	k._execute_context_target_action(k._last_context_target)
	k._last_context_target = {"kind": "tree", "pid": hb_tree_pid, "cell": hb_tree_cell}
	k._execute_context_target_action(k._last_context_target)
	k.pockets.equip_slot(k._find_tool_slot_by_kind("shovel"))
	var f_acts_hb := k._build_outdoor_ground_actions(k.harbor_excursion.harbor_map, k.harbor_excursion.harbor_map.placements[hb_flw_pid], hb_flw_cell)
	_assert(f_acts_hb.is_empty(), "4.29l P1-1 Harbor builtin flower exposes zero dig/water/ornamental actions", f_acts_hb)
	k._last_context_target = {"kind": "shovel_cell", "cell": hb_flw_cell}
	k._execute_context_target_action(k._last_context_target)
	var orn_hb := k.toggle_plant_ornamental_op(hb_flw_cell)
	k.pockets.equip_slot(k._find_tool_slot_by_kind("watering_can"))
	var wat_hb := k.water_cell_op(hb_flw_cell)
	_assert(not bool(orn_hb.get("ok", false)) and not bool(wat_hb.get("ok", false)), "4.29m P1-1 Harbor toggle_ornamental & water_cell_op rejected")
	_assert(k.harbor_excursion.harbor_map.placements.has(hb_tree_pid) and k.harbor_excursion.harbor_map.placements.has(hb_flw_pid), "4.29n P1-1 Harbor builtin tree & flower remain completely intact")
	_assert(not k.rocks_dig.tree_chops_today.has(hb_tree_pid) and not k.trees.tree_shake_counts.has(hb_tree_pid), "4.29o P1-1 zero Harbor tree IDs polluted into rocks_dig or trees save dicts")

	# P1-3: Block CabinUi.open/enter and depart_mystery_tour while on Harbor!
	IsleCabinUiScript.open(k)
	IsleCabinUiScript.enter(k)
	_assert(not k.interior_stage.is_active and k.is_on_harbor(), "4.29p P1-3 CabinUi.open/enter blocked while on Harbor")
	var mt_from_hb := k.depart_mystery_tour()
	_assert(not bool(mt_from_hb.get("ok", false)) and String(mt_from_hb.get("reason", "")) == "on_harbor" and k.tile_map.write_fence, "4.29q P1-3 depart_mystery_tour blocked on Harbor & write_fence preserved", mt_from_hb)

	# P1-4: AgentScene, MaiBotContext & ResidentGateway observe distinguish clover (harbor) vs starter_uchi (home)!
	var sc_clover := IsleAgentSceneScript.snapshot(k, "clover", w_hb, k.harbor_excursion.get_harbor_datetime())
	var sc_partner := IsleAgentSceneScript.snapshot(k, "starter_uchi", {}, k.clock.get_datetime())
	_assert(String(sc_clover.get("site", "")) == "harbor" and not sc_clover.has("map") and String(sc_clover.get("time", "")).ends_with("14:30"), "4.29r P1-4 AgentScene for clover reports site='harbor', UTC+8 time, and zero main-island map leak", sc_clover)
	_assert(String(sc_partner.get("site", "")) != "harbor", "4.29s P1-4 AgentScene for starter_uchi stays on main island (not 'harbor')", sc_partner.get("site", ""))
	_assert(IsleMaiBotContextScript._describe_location(k, "clover") == "海港", "4.29t P1-4 MaiBotContext reports '海港' for clover", IsleMaiBotContextScript._describe_location(k, "clover"))
	_assert(IsleMaiBotContextScript._describe_location(k, "starter_uchi") != "海港", "4.29u P1-4 MaiBotContext keeps starter_uchi on main island", IsleMaiBotContextScript._describe_location(k, "starter_uchi"))
	var mb_cl := IsleMaiBotContextScript.build_snapshot(k, "clover")
	var mb_pt := IsleMaiBotContextScript.build_snapshot(k, "starter_uchi")
	_assert(int(mb_cl.get("day_key", -1)) == k.harbor_excursion.get_harbor_day_key() and String(mb_cl.get("time", "")).ends_with("14:30") and String(mb_cl.get("location", "")) == "海港", "4.29u1 P1-4 MaiBotContext.build_snapshot('clover') uses Harbor UTC+8 day_key/time/weather", mb_cl)
	_assert(int(mb_pt.get("day_key", -1)) == dk_today and String(mb_pt.get("location", "")) != "海港", "4.29u2 P1-4 MaiBotContext.build_snapshot('starter_uchi') stays on main-island day_key/location", mb_pt)
	var gw_chk := IsleResidentGatewayScript.new()
	gw_chk.isle_kernel = k
	var obs_cl := gw_chk._handle_observe("clover")
	var obs_pt := gw_chk._handle_observe("starter_uchi")
	var cl_isle: Dictionary = obs_cl.get("isle", {}) as Dictionary
	var pt_isle: Dictionary = obs_pt.get("isle", {}) as Dictionary
	_assert(int((cl_isle.get("environment", {}) as Dictionary).get("day_key", -1)) == k.harbor_excursion.get_harbor_day_key() and String(cl_isle.get("time", "")).ends_with("14:30") and String((cl_isle.get("scene", {}) as Dictionary).get("site", "")) == "harbor", "4.29v P1-4 gateway observe('clover') uses Harbor UTC+8 time/weather & site='harbor'", cl_isle.get("time", ""))
	_assert(int((pt_isle.get("environment", {}) as Dictionary).get("day_key", -1)) == dk_today and String((pt_isle.get("scene", {}) as Dictionary).get("site", "")) != "harbor", "4.29w P1-4 gateway observe('starter_uchi') stays on main island day_key & non-harbor site")
	gw_chk.free()

	# Verify zero catchable bugs on Harbor + ocean & freshwater fishing pools + shared daily natural fish cap
	k._trigger_critter_refresh(true)
	_assert(k.bugs.active_bugs.is_empty(), "4.30 catchable bug spawns disabled on Harbor", k.bugs.active_bugs.size())

	# Check BOTH ocean bay AND mountain freshwater pond/creek resolve valid fish habitats & pools on Harbor
	var hmap := k.harbor_excursion.harbor_map
	var sea_cell := Vector2i(62, 81)
	var pond_cell := Vector2i(36, 36)
	for cz in range(28, 46):
		for cx in range(26, 46):
			if hmap.get_ground(cx, cz) == IsleTileMapScript.Ground.POND:
				pond_cell = Vector2i(cx, cz)
				break
	var sea_hab := IsleFishingScript.detect_water_habitat(hmap, sea_cell)
	var pond_hab := IsleFishingScript.detect_water_habitat(hmap, pond_cell)
	_assert(sea_hab in ["sea", "pier"], "4.31 Harbor South/East bay classifies as ocean habitat", sea_hab)
	_assert(pond_hab == "pond", "4.32 Harbor NW mountain tarn/pond classifies as freshwater pond habitat", pond_hab)
	var sea_pool := IsleFishingScript.get_eligible_fish(db, sea_hab, "north", 7, 14, false, false)
	var pond_pool := IsleFishingScript.get_eligible_fish(db, pond_hab, "north", 7, 14, false, false)
	_assert(not sea_pool.is_empty() and not pond_pool.is_empty(), "4.33 both ocean & freshwater fish pools non-empty on Harbor", "%d / %d" % [sea_pool.size(), pond_pool.size()])

	# Simulate catching a natural Harbor fish through kernel reel_fish flow -> increments shared daily cap & lands in pockets!
	var rod_slot := k._find_tool_slot_by_kind("rod")
	k.pockets.equip_slot(rod_slot)
	var sh_uid := "harbor_test_sea_fish"
	var sea_wp := hmap.cell_center_world(sea_cell.x, sea_cell.y)
	k.fishing.sync_daily_quota(dk_today, k.critterpedia.daily_fish_spawn_day_key, k.critterpedia.daily_fish_spawn_count)
	k.fishing.active_shadows[sh_uid] = {
		"uid": sh_uid,
		"fish_id": String(sea_pool[0]["id"]),
		"habitat": sea_hab,
		"shadow": int(sea_pool[0].get("shadow", 3)),
		"cell": sea_cell,
		"world_pos": sea_wp,
		"facing": 0.0,
		"baited": false,
		"is_baited": false,
		"state": "idle",
		"patrol_angle": 0.0,
		"patrol_speed": 0.4,
		"patrol_radius": 1.2,
		"anchor_pos": sea_wp,
	}
	k.fishing.cast_state = "biting"
	k.fishing.hooked_shadow_uid = sh_uid
	k.fishing.cast_bobber_pos = sea_wp
	k.fishing.cast_bobber_cell = sea_cell
	k.fishing.cast_habitat = sea_hab
	k.fishing._active_on_tour = false
	k._last_context_target = {"kind": "reel_fish"}
	k._execute_context_target_action({"kind": "reel_fish"})
	var caught_id := String(sea_pool[0]["id"])
	_assert(k.pockets.count_item(caught_id) >= 1, "4.34 Harbor caught fish goes directly into Hero pockets", caught_id)
	_assert(k.critterpedia.daily_fish_spawn_count >= 4, "4.35 Harbor natural catch increments shared main-island daily cap", k.critterpedia.daily_fish_spawn_count)
	_assert(k.harbor_excursion.session_catches.size() == 1, "4.36 Harbor excursion tracked catch for return summary", k.harbor_excursion.session_catches)

	# Exhaust shared daily cap -> Harbor cannot spawn extra natural fish
	k.critterpedia.daily_fish_spawn_count = IsleFishingScript.DAILY_SPAWN_CAP
	k.fishing.active_shadows.clear()
	k.fishing.sync_daily_quota(dk_today, dk_today, IsleFishingScript.DAILY_SPAWN_CAP)
	var rem_cap := k.fishing.remaining_daily_spawns(dk_today, false)
	_assert(rem_cap == 0, "4.37 Harbor respects exhausted main-island DAILY_SPAWN_CAP", rem_cap)

	# Deferred 05:00 day rollover while at Harbor: advance home clock +10 min past 05:00!
	k.clock.sim_now_utc_override = base_utc + 600 # 05:05 UTC+8 next game day!
	var def_ro := k.check_and_apply_day_rollover()
	_assert(not bool(def_ro.get("rolled", true)) and bool(def_ro.get("deferred_on_harbor", false)), "4.38 05:00 day rollover deferred while at Harbor", def_ro)
	_assert(k.harbor_excursion.deferred_rollover_pending, "4.39 deferred_rollover_pending flag set")
	_assert(k.clock.high_water_day_key == clock_day_before, "4.40 home high_water_day_key unchanged until return")

	# Return home cleanly on live kernel -> verifies write_fence, executes deferred 05:00 rollover & logs ONE objective IsleDailyLife entry!
	var fp_before_crash := k.harbor_identity.fp_id
	var life_before: int = int((k.villagers.life.entries as Array).size())
	var ret := k.return_from_harbor()
	_assert(bool(ret.get("ok", false)) and bool(ret.get("main_island_intact", false)), "4.41 return_from_harbor succeeds with main_island_intact == true", ret)
	_assert(not k.is_on_harbor() and not k.tile_map.write_fence, "4.42 write_fence released after return")
	_assert(String(ret.get("checksum", "")) == main_digest_before and bool(ret.get("write_fence_ok", false)), "4.43 pre-rollover main_tile_map write-fence checksum matches departure digest", ret.get("checksum", ""))
	_assert(k.world_props._npc_actors.has("starter_uchi"), "4.44 starter_uchi restored on main island after return")
	var ret_ro: Dictionary = ret.get("day_rollover", {}) as Dictionary
	var ro_sum: Dictionary = ret_ro.get("summary", {}) as Dictionary
	_assert(bool(ret_ro.get("ok", false)) and int(ro_sum.get("days_processed", 0)) == 1 and k.clock.high_water_day_key == clock_day_before + 1, "4.45 deferred 05:00 day rollover executed cleanly on return", ret_ro)

	# Verify ONE concise objective Harbor entry in IsleDailyLife and villagers.documents untouched!
	var harbor_entries: Array[Dictionary] = []
	for i in range(life_before, (k.villagers.life.entries as Array).size()):
		var ev_l: Dictionary = k.villagers.life.entries[i] as Dictionary
		if String(ev_l.get("kind", "")) == "harbor":
			harbor_entries.append(ev_l)
	_assert(harbor_entries.size() == 1, "4.46 exactly ONE harbor entry appended to IsleDailyLife on return", harbor_entries)
	if not harbor_entries.is_empty():
		var h_txt := String(harbor_entries[0].get("summary", ""))
		_assert(h_txt.begins_with("去了海港吹风垂钓，带回了"), "4.47 Harbor return summary states objective fishing catch", h_txt)
	_assert(IsleSaveScript.canonical_checksum(k.villagers.documents) == docs_before, "4.48 villagers.documents NEVER mutated by Harbor excursion")

	# Unlimited second free trip & empty-catch return summary check (no rollover -> exact digest match!)
	var main_digest_trip2 := IsleMysteryTourScript._fast_tile_map_digest(k.tile_map)
	var dep2 := k.depart_to_harbor(true)
	_assert(bool(dep2.get("ok", false)) and int(dep2.get("ticket_consumed", -1)) == 0, "4.49 unlimited free second Harbor departure works", dep2)
	var life_before2: int = int((k.villagers.life.entries as Array).size())
	var ret2 := k.return_from_harbor()
	_assert(bool(ret2.get("ok", false)) and IsleMysteryTourScript._fast_tile_map_digest(k.tile_map) == main_digest_trip2, "4.50 second Harbor return preserves exact main_tile_map digest")
	var entries_now: Array = k.villagers.life.entries as Array
	var last_ev: Dictionary = entries_now[entries_now.size() - 1] as Dictionary if entries_now.size() > life_before2 else {}
	_assert(String(last_ev.get("summary", "")) == "去海港逛了一圈平安返航", "4.51 catchless Harbor trip logs concise stroll summary", last_ev)

	# Crash-reboot safety: depart to Harbor, flush save, terminate kernel cleanly (simulating abrupt exit at Harbor), and reboot fresh!
	var dep3 := k.depart_to_harbor(true)
	_assert(bool(dep3.get("ok", false)) and k.is_on_harbor(), "4.52 third Harbor departure for crash-reboot test succeeds", dep3)
	var fl_r := k.session.flush_pending_save(true, "harbor_crash_test")
	_assert(bool(fl_r.get("ok", false)), "4.53 save flushes cleanly while at Harbor", fl_r)
	k.queue_free()
	await process_frame
	var k_crash := IsleKernelScript.new()
	root.add_child(k_crash)
	var boot_crash := k_crash.boot(null, PackedStringArray(["--isle-slot=harbor_p1", "--isle-sim-utc=%d" % (base_utc + 600), "--no-resident-gateway"]), tmp_dir)
	_assert(bool(boot_crash.get("ok", false)), "4.54 fresh reboot after Harbor crash succeeds", boot_crash)
	_assert(not k_crash.is_on_harbor() and not k_crash.tile_map.write_fence, "4.55 reboot safely lands on home island with write_fence == false")
	_assert(k_crash.pockets.count_item(caught_id) >= 1, "4.56 caught Harbor fish preserved across crash reboot")
	_assert(k_crash.harbor_identity.fp_id == fp_before_crash, "4.57 cryptographic fp_id preserved across crash reboot")
	k_crash.queue_free()
	await process_frame
	_sections_done += 1
