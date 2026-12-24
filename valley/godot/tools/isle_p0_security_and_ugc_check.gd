extends SceneTree
## P0 Security, Agent Gateway, UGC Validation, CAS & Character Registry Regression Suite (Section 4.4).
## Isolated temp directories only; never touches host user:// saves or user://cache/cas.
##
## Coverage (Batch 1-3 merged contracts noted per section):
##   1. IsleResidentGateway:
##      - pre-lease action.submit with bad epoch (Dictionary) & OOB coords does not crash or leak bounds [S1-P0-47]
##      - manage_pocket(op="unlock") rejected with "player_only_unlock" [S1-P0-47]
##      - craft_diy skips locked/protected items [S1-P0-47]
##      - preview_renovation returns dry_run == true [S1-P1-35]
##      - IsleUgcRegistry.get_creator_item_ids() works & surfaces in observe().isle.ugc_crafted [S1-P0-47]
##   2. IsleUgcValidator + IsleCustomWoodcraft:
##      - S0-S7 fail-closed (no fallback ok:true bypass on >1500 tris, pure black/dark color, out-of-bounds) [S1-P0-22]
##      - declarative_sockets preserved on validated chairs & exposed by UgcProceduralAssetBuilder [S1-P0-23]
##   3. ValleyCasStore:
##      - smuggled large payload stripped by envelope allowlist (both RAM and disk) [S1-P0-49]
##      - 1e-9 float precision (100.0 vs 100.0005 do not collide in canonicalization/hash) [S1-P1-36]
##   4. ValleyCharacterRegistry + VoxelPaintBook:
##      - decode_images_from_b64_dict rejects oversized base64, corrupt PNG, & 16384x16384 IHDR bomb [S1-P0-39]
##      - VoxelPaintBook.from_voxel_dict & VoxelRecipeBridge.is_valid_voxel_dict cap inactive <= 16 [S1-P0-39]
##      - Runtime NPCs #1..#15 register uniquely without cloning Clover (_runtime_records vs MAX_GUEST_CHARACTERS=12) [S1-P0-38].

const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const ValleyCatalogScript = preload("res://scripts/valley_catalog.gd")
const IsleUgcValidatorScript = preload("res://scripts/isle/agents/isle_ugc_validator.gd")
const IsleCustomWoodcraftScript = preload("res://scripts/isle/activities/isle_custom_woodcraft.gd")
const IsleWorldPropsScript = preload("res://scripts/isle/world/isle_world_props.gd")
const UgcBuilderScript = preload("res://scripts/ugc_procedural_asset_builder.gd")
const ValleyCasStoreScript = preload("res://scripts/valley_cas_store.gd")
const ValleyCharacterRegistryScript = preload("res://scripts/valley_character_registry.gd")
const VoxelPaintBookScript = preload("res://scripts/voxel_character/voxel_paint_book.gd")
const VoxelRecipeBridgeScript = preload("res://scripts/voxel_character/voxel_recipe_bridge.gd")

var _pass: int = 0
var _fail: int = 0
var _failures: Array[String] = []
var _tmp_dirs: Array[String] = []


func _assert(cond: bool, label: String, detail: Variant = "") -> void:
	if cond:
		_pass += 1
		print("  [OK] %s" % label)
	else:
		_fail += 1
		var msg := "%s (%s)" % [label, str(detail)] if not str(detail).is_empty() else label
		_failures.append(msg)
		printerr("  [FAIL] %s" % msg)


func _make_tmp_dir(tag: String) -> String:
	var stamp := "%d_%d_%d" % [int(Time.get_unix_time_from_system()), OS.get_process_id(), int(Time.get_ticks_usec() % 100000)]
	var p := "/tmp/mv_p0_sec_%s_%s" % [tag, stamp]
	DirAccess.make_dir_recursive_absolute(p)
	_tmp_dirs.append(p)
	return p


static func _rm_tree(abs_dir: String) -> void:
	if abs_dir.is_empty() or not DirAccess.dir_exists_absolute(abs_dir):
		return
	var d := DirAccess.open(abs_dir)
	if d != null:
		d.list_dir_begin()
		var fn := d.get_next()
		while not fn.is_empty():
			if fn != "." and fn != "..":
				var child := "%s/%s" % [abs_dir.trim_suffix("/"), fn]
				if d.current_is_dir():
					_rm_tree(child)
				else:
					DirAccess.remove_absolute(child)
			fn = d.get_next()
		d.list_dir_end()
	DirAccess.remove_absolute(abs_dir)


func _cleanup_tmp() -> void:
	for p in _tmp_dirs:
		_rm_tree(p)
	_tmp_dirs.clear()


func _initialize() -> void:
	call_deferred("_run_all")


func _run_all() -> void:
	print("=== MaiValley P0 Security, Gateway, UGC, CAS & Character Registry Check ===")
	var catalog := ValleyCatalogScript.new()
	catalog.load_all()
	_assert(catalog.blocks.size() > 0, "0.1 ValleyCatalog loads cleanly", catalog.blocks.size())

	await _test_resident_gateway_security(catalog)
	_test_ugc_validator_and_woodcraft(catalog)
	_test_cas_store_security_and_precision()
	_test_character_registry_and_voxel_paint_book(catalog)

	_cleanup_tmp()

	if _fail > 0:
		printerr("ISLE_P0_SECURITY_AND_UGC_CHECK_FAIL pass=%d fail=%d" % [_pass, _fail])
		for f_msg in _failures:
			printerr("  -> %s" % f_msg)
		quit(1)
		return
	print("ISLE_P0_SECURITY_AND_UGC_CHECK_PASS pass=%d fail=0" % _pass)
	quit(0)


func _make_valid_chair_args(name_s: String = "稳固橡木椅") -> Dictionary:
	return {
		"name": name_s,
		"place": "floor",
		"fp": [2, 2],
		"tags": ["seat"],
		"blueprint": {
			"primitives": [
				{"kind": "box", "pos": [0.0, 0.36, 0.0], "size": [0.56, 0.08, 0.52], "ramp": "wood_oak"},
				{"kind": "box", "pos": [0.0, 0.68, -0.22], "size": [0.56, 0.56, 0.08], "ramp": "wood_oak"},
				{"kind": "box", "pos": [-0.22, 0.16, -0.20], "size": [0.08, 0.32, 0.08], "ramp": "wood_dark"},
				{"kind": "box", "pos": [0.22, 0.16, -0.20], "size": [0.08, 0.32, 0.08], "ramp": "wood_dark"},
				{"kind": "box", "pos": [-0.22, 0.16, 0.20], "size": [0.08, 0.32, 0.08], "ramp": "wood_dark"},
				{"kind": "box", "pos": [0.22, 0.16, 0.20], "size": [0.08, 0.32, 0.08], "ramp": "wood_dark"},
			],
			"sockets": [
				{"type": "seat", "pos": [0.0, 0.42, 0.02], "facing": [0.0, 0.0, 1.0]},
			],
		},
	}


func _test_resident_gateway_security(catalog: ValleyCatalogScript) -> void:
	print("-- 1. IsleResidentGateway security & contract checks --")
	var save_root := _make_tmp_dir("gw_kernel")
	var k := IsleKernelScript.new()
	root.add_child(k)
	var boot_args := PackedStringArray([
		"--isle-slot=sec_gw",
		"--isle-seed=20260404",
		"--isle-sim-utc=1781488800",
		"--no-resident-gateway",
	])
	var boot_r: Dictionary = k.boot(null, boot_args, save_root)
	_assert(bool(boot_r.get("ok", false)), "1.1 Kernel boots cleanly in isolated temp dir", boot_r)
	k.set_process(false)
	k.player_controller.set_process(false)
	k.interior_stage.catalog = catalog
	k.ui_root.onboarding_ui.chosen_lake = true
	k._on_checkin_completed("小满", "clover", "north", 1)
	k.ui_root.dialogue.close_dialogue()
	await process_frame

	var gw := k.resident_gateway
	var now_ms := Time.get_ticks_msec()

	# 1.2 Pre-lease action.submit with malformed epoch (Dictionary) + OOB coords must not crash or leak bounds [S1-P0-47]
	var unleased_cd := {"id": 901, "authenticated": true, "char_id": "clover"}
	var pre_lease_params := {
		"request_id": "pre_lease_bad_epoch_1",
		"verb": "water_flower",
		"epoch": {"bad": 1},
		"args": {"cx": 999, "cz": 999},
	}
	var pre_r: Dictionary = gw._handle_action_submit(unleased_cd, "clover", pre_lease_params, now_ms)
	_assert(not bool(pre_r.get("ok", true)) and String(pre_r.get("reason", "")) != "out_of_bounds", "1.2 Pre-lease action.submit with bad epoch rejects before bounds probe without crashing [S1-P0-47]", pre_r)

	# Acquire a real lease for "clover"
	var hero_cd := {"id": 902}
	var creds: Dictionary = gw.issue_credential("clover")
	var auth_r: Dictionary = gw._handle_authenticate(hero_cd, {"char_id": "clover", "token": String(creds.get("token", "")), "lease_ttl_ms": 60000}, now_ms)
	_assert(bool(auth_r.get("ok", false)) and not String(hero_cd.get("lease_id", "")).is_empty(), "1.3 Agent acquires clover lease cleanly", auth_r)

	# Bad epoch even WITH active lease must return structured error without crashing [S1-P0-47]
	var bad_ep_leased: Dictionary = gw._handle_action_submit(hero_cd, "clover", {
		"request_id": "leased_bad_epoch_1",
		"lease_id": String(hero_cd["lease_id"]),
		"verb": "manage_pocket",
		"epoch": {"bad": 1},
		"args": {"op": "sort"},
	}, now_ms)
	_assert(not bool(bad_ep_leased.get("ok", true)), "1.4 Leased action.submit with non-int epoch fails cleanly without crashing [S1-P0-47]", bad_ep_leased)

	# 1.5 manage_pocket(op="unlock") rejected with "player_only_unlock" [S1-P0-47]
	k.pockets.setup(k.db, 20)
	var add_lock_r: Dictionary = k.pockets.add_item("fruit_apple", 1, -1, "", {"locked": true})
	_assert(bool(add_lock_r.get("ok", false)) and bool((k.pockets.get_slot(0).get("meta", {}) as Dictionary).get("locked", false)), "1.5 Locked apple placed in slot 0")
	var unlock_r: Dictionary = gw._handle_action_submit(hero_cd, "clover", {
		"request_id": "deny_unlock_1",
		"lease_id": String(hero_cd["lease_id"]),
		"epoch": gw.get_world_epoch(),
		"verb": "manage_pocket",
		"args": {"op": "unlock", "slot": 0},
	}, now_ms)
	_assert(not bool(unlock_r.get("ok", true)) and String(unlock_r.get("reason", "")) == "player_only_unlock", "1.6 manage_pocket(op='unlock') rejected with player_only_unlock [S1-P0-47]", unlock_r)
	_assert(bool((k.pockets.get_slot(0).get("meta", {}) as Dictionary).get("locked", false)), "1.7 Locked apple remains locked after rejected unlock attempt [S1-P0-47]")

	# 1.8 craft_diy skips locked/protected items [S1-P0-47]
	var wb_cell: Vector2i = k.tile_map.get_plaza_origin() + Vector2i(5, 2)
	k.teleport_player_to_cell(wb_cell)
	k.pockets.setup(k.db, 20)
	k.diy.learn_recipe("diy_campfire")
	var add_locked_br: Dictionary = k.pockets.add_item("tree_branch", 3, -1, "", {"locked": true})
	_assert(bool(add_locked_br.get("ok", false)), "1.8 Locked tree_branch x3 placed in slot 0")
	var craft_denied: Dictionary = gw._handle_action_submit(hero_cd, "clover", {
		"request_id": "craft_locked_skip_1",
		"lease_id": String(hero_cd["lease_id"]),
		"epoch": gw.get_world_epoch(),
		"verb": "craft_diy",
		"args": {"recipe_id": "diy_campfire", "qty": 1},
	}, now_ms)
	_assert(not bool(craft_denied.get("ok", true)) and k.pockets.count_item("tree_branch") == 3 and k.pockets.count_item("furn_campfire") == 0, "1.9 craft_diy refuses to consume locked/protected tree_branch [S1-P0-47]", craft_denied)

	# Add unlocked branches -> craft_diy succeeds using ONLY unlocked slot 1, leaving locked slot 0 intact
	var add_free_br: Dictionary = k.pockets.add_item("tree_branch", 3, -1, "", {})
	_assert(bool(add_free_br.get("ok", false)) and k.pockets.count_item("tree_branch") == 6, "1.10 Unlocked tree_branch x3 placed in slot 1")
	var craft_ok: Dictionary = gw._handle_action_submit(hero_cd, "clover", {
		"request_id": "craft_unlocked_ok_1",
		"lease_id": String(hero_cd["lease_id"]),
		"epoch": gw.get_world_epoch(),
		"verb": "craft_diy",
		"args": {"recipe_id": "diy_campfire", "qty": 1},
	}, now_ms)
	var slot0_after := k.pockets.get_slot(0)
	_assert(bool(craft_ok.get("ok", false)) and k.pockets.count_item("furn_campfire") == 1, "1.11 craft_diy crafts using unlocked materials", craft_ok)
	_assert(String(slot0_after.get("id", "")) == "tree_branch" and int(slot0_after.get("qty", 0)) == 3 and bool((slot0_after.get("meta", {}) as Dictionary).get("locked", false)), "1.12 Locked slot 0 stays completely untouched by craft_diy [S1-P0-47]", slot0_after)

	# 1.13 preview_renovation returns dry_run == true [S1-P1-35]
	var prev_r: Dictionary = gw._handle_action_submit(hero_cd, "clover", {
		"request_id": "preview_ren_dry_1",
		"lease_id": String(hero_cd["lease_id"]),
		"epoch": gw.get_world_epoch(),
		"verb": "preview_renovation",
		"args": {},
	}, now_ms)
	_assert(bool(prev_r.get("ok", false)) and bool(prev_r.get("dry_run", false)) and prev_r.has("quote"), "1.13 preview_renovation returns dry_run=true with quote [S1-P1-35]", prev_r)

	# 1.14 get_creator_item_ids works directly & via observe().isle.ugc_crafted [S1-P0-47]
	var chair_val: Dictionary = IsleUgcValidatorScript.validate(catalog, _make_valid_chair_args("测试橡木椅"))
	_assert(bool(chair_val.get("ok", false)), "1.14 Valid chair passes IsleUgcValidator for creator_item_ids check", chair_val)
	var ugc_iid := String(chair_val.get("item_id", ""))
	var reg_r: Dictionary = k.ugc_registry.register_validated_creation(chair_val, "clover", 1, true)
	_assert(bool(reg_r.get("ok", false)), "1.15 Validated chair registers in ugc_registry", reg_r)
	var creator_ids: Array[String] = k.ugc_registry.get_creator_item_ids("clover")
	_assert(creator_ids.has(ugc_iid), "1.16 IsleUgcRegistry.get_creator_item_ids('clover') returns created item_id", creator_ids)
	var obs_d: Dictionary = gw._handle_observe("clover")
	var obs_crafted: Array = (obs_d.get("isle", {}) as Dictionary).get("ugc_crafted", []) as Array
	_assert(obs_crafted.has(ugc_iid), "1.17 observe('clover').isle.ugc_crafted surfaces get_creator_item_ids() [S1-P0-47]", obs_crafted)

	k.queue_free()
	await process_frame


func _test_ugc_validator_and_woodcraft(catalog: ValleyCatalogScript) -> void:
	print("-- 2. IsleUgcValidator & IsleCustomWoodcraft S0-S7 fail-closed + declarative_sockets --")

	# 2.1 Over-budget >1500 tris rejected fail-closed by IsleUgcValidator & IsleCustomWoodcraft [S1-P0-22, S1-P0-23]
	var over_1500_prims: Array = [
		{
			"kind": "repeat_linear",
			"count": 18,
			"step": [0.0, 0.05, 0.0],
			"items": [
				{
					"kind": "arch",
					"pos": [0.0, 0.05, 0.0],
					"span": 0.56,
					"rise": 0.28,
					"depth": 0.14,
					"radial_t": 0.10,
					"segments": 16,
					"ramp": "wood_oak",
				},
			],
		},
	]
	var over_args := {
		"name": "超预算拱门堆",
		"place": "floor",
		"fp": [2, 2],
		"tags": [],
		"blueprint": {"primitives": over_1500_prims},
	}
	var val_over: Dictionary = IsleUgcValidatorScript.validate(catalog, over_args)
	_assert(not bool(val_over.get("ok", true)), "2.1 IsleUgcValidator rejects >1500 tri blueprint fail-closed [S1-P0-22/23]", val_over)

	var wc_over: Dictionary = IsleCustomWoodcraftScript._finalize_ugc_payload(
		catalog, "vox", "超预算拱门堆", "麦麦", "ground", "floor",
		false, 0.0, over_1500_prims, [], [], [], PackedStringArray([]), "#C99862", {"wood_normal": 2}
	)
	_assert(not bool(wc_over.get("ok", true)), "2.2 IsleCustomWoodcraft._finalize_ugc_payload fails closed on >1500 tris (no fallback bypass) [S1-P0-22]", wc_over)

	# 2.3 Pure-black / forbidden dark color & outline ramp rejected fail-closed [S1-P0-22, S1-P0-23]
	var dark_hex := "#" + "050505"
	var pure_black_light_args := {
		"name": "纯黑灯具",
		"place": "floor",
		"fp": [2, 2],
		"tags": ["light"],
		"blueprint": {
			"primitives": [{"kind": "box", "pos": [0.0, 0.35, 0.0], "size": [0.4, 0.7, 0.4], "ramp": "wood_oak"}],
			"lights": [{"offset": [0.0, 0.6, 0.0], "color": dark_hex, "energy": 1.0, "range": 3.0}],
		},
	}
	var val_dark: Dictionary = IsleUgcValidatorScript.validate(catalog, pure_black_light_args)
	_assert(not bool(val_dark.get("ok", true)), "2.3 IsleUgcValidator rejects pure-black/sub-0x30 light color", val_dark)

	var outline_prims: Array = [{"kind": "box", "pos": [0.0, 0.35, 0.0], "size": [0.4, 0.7, 0.4], "ramp": "outline"}]
	var wc_outline: Dictionary = IsleCustomWoodcraftScript._finalize_ugc_payload(
		catalog, "vox", "非法描边块", "麦麦", "ground", "floor",
		false, 0.0, outline_prims, [], [], [], PackedStringArray([]), "#C99862", {"wood_normal": 2}
	)
	_assert(not bool(wc_outline.get("ok", true)), "2.4 IsleCustomWoodcraft._finalize_ugc_payload fails closed on forbidden outline ramp [S1-P0-22]", wc_outline)

	# 2.5 Out-of-bounds geometry rejected fail-closed by validator & woodcraft [S1-P0-22]
	var oob_prims: Array = [{"kind": "box", "pos": [4.0, 0.4, 0.0], "size": [0.4, 0.8, 0.4], "ramp": "wood_oak"}]
	var oob_args := {
		"name": "越界木箱",
		"place": "floor",
		"fp": [2, 2],
		"tags": [],
		"blueprint": {"primitives": oob_prims},
	}
	var val_oob: Dictionary = IsleUgcValidatorScript.validate(catalog, oob_args)
	_assert(not bool(val_oob.get("ok", true)) and String(val_oob.get("reason", "")) == "ugc_out_of_bounds", "2.5 IsleUgcValidator rejects out-of-bounds blueprint", val_oob)

	var wc_oob: Dictionary = IsleCustomWoodcraftScript._finalize_ugc_payload(
		catalog, "vox", "越界木箱", "麦麦", "ground", "floor",
		false, 0.0, oob_prims, [], [], [], PackedStringArray([]), "#C99862", {"wood_normal": 2}
	)
	_assert(not bool(wc_oob.get("ok", true)), "2.6 IsleCustomWoodcraft._finalize_ugc_payload fails closed on out-of-bounds geometry (no fallback bypass) [S1-P0-22]", wc_oob)

	# 2.7 Validated chair preserves declarative_sockets (not clobbered to []) [S1-P0-23]
	var chair_v: Dictionary = IsleUgcValidatorScript.validate(catalog, _make_valid_chair_args("实木靠背椅"))
	_assert(bool(chair_v.get("ok", false)), "2.7 Valid chair blueprint passes S0-S7 validation", chair_v)
	var clean_chair_bp: Dictionary = chair_v.get("bp", {}) as Dictionary
	var decl_sockets: Array = clean_chair_bp.get("declarative_sockets", []) as Array
	var built_pkg: Dictionary = UgcBuilderScript.build_ugc_package(catalog, clean_chair_bp, int(clean_chair_bp.get("default_seed", 101)))
	var pkg_sockets: Array = built_pkg.get("sockets", []) as Array
	_assert(decl_sockets.size() >= 1, "2.8 IsleUgcValidator preserves declarative_sockets on validated chair [S1-P0-23]", decl_sockets)
	_assert(pkg_sockets.size() >= 1, "2.9 UgcProceduralAssetBuilder exposes seat socket from validated chair [S1-P0-23]", pkg_sockets)


func _test_cas_store_security_and_precision() -> void:
	print("-- 3. ValleyCasStore allowlist stripping & 1e-9 float precision --")
	var cas_dir := _make_tmp_dir("cas")
	var cas := ValleyCasStoreScript.new(cas_dir, 4 * 1024 * 1024)

	# 3.1 Smuggled large field stripped by canonical envelope allowlist [S1-P0-49]
	var bp := {
		"name": "cas_allowlist_box",
		"primitives": [{"kind": "box", "size": [0.5, 0.5, 0.5], "ramp": "wood_oak"}],
	}
	var env: Dictionary = ValleyCasStoreScript.pack_blueprint_envelope(bp)
	var cas_hash := String(env.get("cas_hash", ""))
	env["smuggled"] = "Z".repeat(256 * 1024)
	env["extra_evil_field"] = {"nested": [1, 2, 3]}
	var put_r: Dictionary = cas.put_blob(cas_hash, env, true)
	_assert(bool(put_r.get("ok", false)), "3.1 CAS put_blob accepts valid core envelope", put_r)
	var stored_env: Dictionary = cas.get_blob_envelope(cas_hash)
	_assert(not stored_env.has("smuggled") and not stored_env.has("extra_evil_field"), "3.2 CAS envelope allowlist strips smuggled fields in RAM [S1-P0-49]", stored_env.keys())

	var hx := ValleyCasStoreScript.hex_from_cas_hash(cas_hash)
	var disk_blob_path := cas_dir.path_join(hx.substr(0, 2)).path_join(hx + ".json")
	var disk_txt := FileAccess.get_file_as_string(disk_blob_path)
	_assert(not disk_txt.is_empty() and not ("smuggled" in disk_txt) and disk_txt.to_utf8_buffer().size() < 4096, "3.3 Persisted CAS envelope on disk excludes 256KB smuggled payload [S1-P0-49]", disk_txt.to_utf8_buffer().size())

	# 3.4 1e-9 float precision (100.0 vs 100.0005 must NOT collapse via relative is_equal_approx) [S1-P1-36]
	var c_int_f := ValleyCasStoreScript.canonicalize_variant(100.0)
	var c_frac_f := ValleyCasStoreScript.canonicalize_variant(100.0005)
	var c_big_int := ValleyCasStoreScript.canonicalize_variant(1000.0)
	var c_big_frac := ValleyCasStoreScript.canonicalize_variant(1000.0001)
	var c_eps_int := ValleyCasStoreScript.canonicalize_variant(100.0 + 1e-11)
	_assert(c_int_f == "100" and c_eps_int == "100", "3.4 Exact/sub-1e-9 integer floats still canonicalize as integer", [c_int_f, c_eps_int])
	_assert(c_int_f != c_frac_f, "3.5 100.0 vs 100.0005 stay distinct under 1e-9 float precision [S1-P1-36]", [c_int_f, c_frac_f])
	_assert(c_big_int != c_big_frac, "3.6 1000.0 vs 1000.0001 stay distinct under 1e-9 float precision [S1-P1-36]", [c_big_int, c_big_frac])
	var h_a := ValleyCasStoreScript.compute_blueprint_cas_hash({"x": 100.0})
	var h_b := ValleyCasStoreScript.compute_blueprint_cas_hash({"x": 100.0005})
	_assert(h_a != h_b, "3.7 CAS hashes for 100.0 vs 100.0005 do not collide [S1-P1-36]", [h_a, h_b])


static func _crc32_ieee(data: PackedByteArray) -> int:
	var crc: int = 0xFFFFFFFF
	for b in data:
		crc ^= int(b)
		for _bit in range(8):
			if (crc & 1) != 0:
				crc = ((crc >> 1) & 0x7FFFFFFF) ^ 0xEDB88320
			else:
				crc = (crc >> 1) & 0x7FFFFFFF
	return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF


static func _build_fake_png_ihdr(width: int, height: int) -> PackedByteArray:
	## Constructs a minimal PNG signature + CRC-valid IHDR chunk declaring arbitrary (width, height)
	## to verify pre-decode IHDR dimension guarding without allocating gigabytes.
	var chunk := StreamPeerBuffer.new()
	chunk.big_endian = true
	chunk.put_data("IHDR".to_ascii_buffer())
	chunk.put_u32(width)
	chunk.put_u32(height)
	chunk.put_u8(8) # bit depth
	chunk.put_u8(6) # RGBA
	chunk.put_u8(0) # compression
	chunk.put_u8(0) # filter
	chunk.put_u8(0) # interlace
	var crc_val: int = _crc32_ieee(chunk.data_array)

	var buf := StreamPeerBuffer.new()
	buf.big_endian = true
	buf.put_data(PackedByteArray([137, 80, 78, 71, 13, 10, 26, 10])) # PNG magic
	buf.put_u32(13) # IHDR length
	buf.put_data(chunk.data_array)
	buf.put_u32(crc_val)
	return buf.data_array


func _test_character_registry_and_voxel_paint_book(catalog: ValleyCatalogScript) -> void:
	print("-- 4. ValleyCharacterRegistry PNG IHDR, VoxelPaintBook inactive cap & runtime NPCs #1..#15 --")

	# 4.1 Oversized base64 string (> 131076 chars) rejected BEFORE decoding [S1-P0-39]
	var dec_big: Dictionary = ValleyCharacterRegistryScript.decode_images_from_b64_dict({"front": "A".repeat(140000)})
	_assert(not (dec_big.get("decode_errors", []) as Array).is_empty() and (dec_big.get("images", {}) as Dictionary).is_empty(), "4.1 decode_images_from_b64_dict rejects oversized >131076-char b64 payload [S1-P0-39]", dec_big)

	# 4.2 16384x16384 IHDR decompression bomb rejected pre-decode [S1-P0-39]
	var bomb_b64 := Marshalls.raw_to_base64(_build_fake_png_ihdr(16384, 16384))
	var dec_bomb: Dictionary = ValleyCharacterRegistryScript.decode_images_from_b64_dict({"front": bomb_b64})
	_assert(not (dec_bomb.get("decode_errors", []) as Array).is_empty() and (dec_bomb.get("images", {}) as Dictionary).is_empty(), "4.2 decode_images_from_b64_dict rejects 16384x16384 IHDR bomb [S1-P0-39]", dec_bomb)

	# 4.3 Valid PNG with disallowed height (32x32 != 46) rejected by IHDR check [S1-P0-39]
	var bad_h_img := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	bad_h_img.fill(Color("#8C6D53"))
	var bad_h_b64 := Marshalls.raw_to_base64(bad_h_img.save_png_to_buffer())
	var dec_bad_h: Dictionary = ValleyCharacterRegistryScript.decode_images_from_b64_dict({"front": bad_h_b64})
	_assert(not (dec_bad_h.get("decode_errors", []) as Array).is_empty() and (dec_bad_h.get("images", {}) as Dictionary).is_empty(), "4.3 decode_images_from_b64_dict rejects non-46px height PNG IHDR [S1-P0-39]", dec_bad_h)

	# 4.4 Corrupt non-PNG bytes rejected cleanly
	var dec_corrupt: Dictionary = ValleyCharacterRegistryScript.decode_images_from_b64_dict({"front": Marshalls.raw_to_base64("not_a_valid_png_stream".to_utf8_buffer())})
	_assert(not (dec_corrupt.get("decode_errors", []) as Array).is_empty() and (dec_corrupt.get("images", {}) as Dictionary).is_empty(), "4.4 decode_images_from_b64_dict rejects corrupt PNG magic", dec_corrupt)

	# 4.5 Valid 34x46 non-black PNG decodes cleanly
	var good_img := Image.create(34, 46, false, Image.FORMAT_RGBA8)
	good_img.fill(Color("#8C6D53"))
	var good_b64 := Marshalls.raw_to_base64(good_img.save_png_to_buffer())
	var dec_ok: Dictionary = ValleyCharacterRegistryScript.decode_images_from_b64_dict({"front": good_b64})
	_assert((dec_ok.get("decode_errors", []) as Array).is_empty() and (dec_ok.get("images", {}) as Dictionary).has("front"), "4.5 Valid 34x46 PNG decodes cleanly", dec_ok.get("decode_errors", []))

	# 4.6 VoxelPaintBook.from_voxel_dict caps inactive <= 16 & strips bad keys [S1-P0-39]
	var book := VoxelPaintBookScript.new()
	var vd: Dictionary = book.to_voxel_dict()
	var ov_sample := Marshalls.raw_to_base64(good_img.save_png_to_buffer())
	var bloat_inactive: Dictionary = {}
	for i in range(25):
		bloat_inactive["top:%d" % i] = ov_sample
	bloat_inactive["../../evil_key"] = ov_sample
	vd["inactive"] = bloat_inactive
	var book2 := VoxelPaintBookScript.new()
	var _loaded_v: bool = book2.from_voxel_dict(vd)
	_assert(book2.inactive.size() <= 16, "4.6 VoxelPaintBook.from_voxel_dict caps inactive <= 16 [S1-P0-39]", book2.inactive.size())
	_assert(not book2.inactive.has("../../evil_key"), "4.7 VoxelPaintBook.from_voxel_dict rejects malformed inactive keys [S1-P0-39]")
	_assert(not VoxelRecipeBridgeScript.is_valid_voxel_dict(vd), "4.8 VoxelRecipeBridge.is_valid_voxel_dict rejects >16 inactive entries [S1-P0-39]")

	# 4.9 Runtime NPCs #1..#15 register uniquely without cloning Clover (_runtime_records vs MAX_GUEST_CHARACTERS=12) [S1-P0-38]
	var reg := ValleyCharacterRegistryScript.new(catalog)
	var wp := IsleWorldPropsScript.new()
	var npc_ids: PackedStringArray = PackedStringArray([
		"steward_mai", "twin_lizi", "twin_songguo", "starter_uchi", "starter_jock",
		"secretary_kui", "pilot_haiyan", "vil_maisui", "vil_migan", "vil_taiwan",
		"vil_zisu", "vil_yansong", "vil_hupo", "vil_baihua", "vil_shayu",
	])
	var cloned_clover: Array[String] = []
	for nid in npc_ids:
		var rec: Dictionary = wp._ensure_unique_npc_record(reg, nid, nid)
		var got_id := String(rec.get("id", ""))
		if got_id != "isle_npc_" + nid or got_id == "clover":
			cloned_clover.append("%s->%s" % [nid, got_id])
	_assert(cloned_clover.is_empty(), "4.9 All 15 runtime NPCs #1..#15 register unique records (never clone Clover) [S1-P0-38]", cloned_clover)

	var rt_recs: Variant = reg.get("_runtime_records")
	_assert(rt_recs is Dictionary and (rt_recs as Dictionary).size() >= 15, "4.10 ValleyCharacterRegistry stores Isle NPCs in _runtime_records (>=15) [S1-P0-38]", 0 if not (rt_recs is Dictionary) else (rt_recs as Dictionary).size())

	# Clearing external guests must NOT evict runtime Isle NPCs
	reg.clear_guest_characters()
	var npc15_after: Dictionary = reg.get_character_record("isle_npc_vil_shayu", false)
	_assert(String(npc15_after.get("id", "")) == "isle_npc_vil_shayu", "4.11 clear_guest_characters() preserves _runtime_records NPC #15 [S1-P0-38]", npc15_after.get("id", ""))

	# External guest proxy registrations must still obey MAX_GUEST_CHARACTERS = 12 [S1-P0-38]
	for gi in range(ValleyCharacterRegistryScript.MAX_GUEST_CHARACTERS + 3):
		reg.register_guest_proxy_character("ext_guest_%02d" % gi)
	var g_recs: Variant = reg.get("_guest_records")
	_assert(g_recs is Dictionary and (g_recs as Dictionary).size() <= ValleyCharacterRegistryScript.MAX_GUEST_CHARACTERS, "4.12 register_guest_proxy_character() enforces MAX_GUEST_CHARACTERS=12 cap [S1-P0-38]", 0 if not (g_recs is Dictionary) else (g_recs as Dictionary).size())

	wp.free()
