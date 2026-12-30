extends SceneTree
## Automated Verification Suite for MaiValley WebGL2 + Cloudflare Pages Runtime:
##   1. IsleHarborNetClient.resolve_server_base_url() full 6-tier priority chain,
##      URL protocol sanitization (rejecting javascript:/data:/file:/ws:/whitespace),
##      and HTTPS->non-loopback HTTP mixed-content warning detection.
##   2. IsleKernel Web ?free_wardrobe=1 / window.MAIVALLEY_CONFIG.freeWardrobe session-only
##      activation without polluting persisted user://audio_settings.json.
##   3. Desktop -> Web `.mvsave.json` round-trip (custom appearance, 120-catalog garments & dyes,
##      3D UGC furniture sidecar blueprint, harbor_pass, RSA-2048 IsleHarborIdentity fp_id & blocklist),
##      Web upload error sentinels, re-export byte validity, and `prune_exported_bundles(3)` cap.
##   4. Single-threaded Web WASM 1-per-frame photo album thumbnail decoding (zero WorkerThreadPool tasks).
##   5. IsleSaveManagerModal 4-resolution `get_layout_audit()` (0 overflow / 0 overlaps) across
##      startup, ingame, slots & web import subviews.

const MainValleyV3Script = preload("res://scripts/main_valley_v3.gd")
const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const IsleSaveScript = preload("res://scripts/isle/core/isle_save.gd")
const IsleHarborNetClientScript = preload("res://scripts/isle/social/isle_harbor_net_client.gd")
const IsleHarborIdentityScript = preload("res://scripts/isle/social/isle_harbor_identity.gd")
const IsleHarborExcursionScript = preload("res://scripts/isle/facilities/isle_harbor_excursion.gd")
const IsleSaveManagerModalScript = preload("res://scripts/isle/ui/isle_save_manager_modal.gd")
const IslePhotoAlbumModalScript = preload("res://scripts/isle/ui/isle_photo_album_modal.gd")
const IsleSettingsModalScript = preload("res://scripts/isle/ui/isle_settings_modal.gd")
const IsleUgcValidatorScript = preload("res://scripts/isle/agents/isle_ugc_validator.gd")

const AUDIT_RESOLUTIONS: Array[Vector2i] = [
	Vector2i(1320, 828),
	Vector2i(800, 500),
	Vector2i(540, 360),
	Vector2i(440, 276),
]

var _pass: int = 0
var _fail: int = 0
var _failures: Array[String] = []
var _cleanup_dirs: Array[String] = []


func _assert(cond: bool, label: String, detail: Variant = "") -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		var msg := "%s (%s)" % [label, str(detail)] if not str(detail).is_empty() else label
		_failures.append(msg)
		printerr("  [FAIL] %s" % msg)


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


func _read_audio_settings() -> Dictionary:
	if not FileAccess.file_exists("user://audio_settings.json"):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("user://audio_settings.json"))
	return parsed as Dictionary if parsed is Dictionary else {}


func _initialize() -> void:
	call_deferred("_run_all")


func _run_all() -> void:
	var stamp := "%d_%d" % [int(Time.get_unix_time_from_system()), int(Time.get_ticks_usec() % 100000)]
	var desktop_root := OS.get_user_data_dir().path_join("mv_web_rt_desk_%s" % stamp)
	var web_root := OS.get_user_data_dir().path_join("mv_web_rt_web_%s" % stamp)
	var photo_dir := OS.get_user_data_dir().path_join("mv_web_rt_photos_%s" % stamp)
	var prune_dir := OS.get_user_data_dir().path_join("mv_web_rt_prune_%s" % stamp)
	for d in [desktop_root, web_root, photo_dir, prune_dir]:
		DirAccess.make_dir_recursive_absolute(d)
		_cleanup_dirs.append(d)

	var orig_env_harbor := OS.get_environment("MAIVALLEY_HARBOR_URL")
	var orig_env_fw := OS.get_environment("MAIVALLEY_FREE_WARDROBE")
	var orig_audio_exists := FileAccess.file_exists("user://audio_settings.json")
	var orig_audio_bytes := FileAccess.get_file_as_bytes("user://audio_settings.json") if orig_audio_exists else PackedByteArray()

	# =========================================================================
	# 1. IsleHarborNetClient URL Priority Chain & Security Guards
	# =========================================================================
	var net := IsleHarborNetClientScript.new()
	root.add_child(net)

	# Clear env for deterministic priority assertions
	OS.set_environment("MAIVALLEY_HARBOR_URL", "")
	net.server_base_url = "https://prop.example.com/"
	net.web_config_override = {
		"search": "?foo=1&harbor_url=https%3A%2F%2Fquery.example.com%2F",
		"maivalley_config": {"harborUrl": "https://config.example.com/"},
		"page_protocol": "https:",
	}
	# 1) CLI beats everything
	OS.set_environment("MAIVALLEY_HARBOR_URL", "https://env.example.com/")
	var u_cli := net.resolve_server_base_url(PackedStringArray(["--harbor-url=https://cli.example.com/"]))
	_assert(u_cli == "https://cli.example.com", "1.1 CLI --harbor-url= has top priority", u_cli)

	# 2) Env beats Web query, Web config, and server_base_url
	var u_env := net.resolve_server_base_url()
	_assert(u_env == "https://env.example.com", "1.2 Env MAIVALLEY_HARBOR_URL beats Web query/config/property", u_env)

	# 3) Web URL ?harbor_url= beats Web config and server_base_url
	OS.set_environment("MAIVALLEY_HARBOR_URL", "")
	var u_q := net.resolve_server_base_url()
	_assert(u_q == "https://query.example.com", "1.3 Web URL ?harbor_url= beats MAIVALLEY_CONFIG and property", u_q)

	# 3b) Web URL ?harbor= shorthand alias works when ?harbor_url= absent
	net.web_config_override = {
		"search": "?harbor=https://alias.example.com/",
		"maivalley_config": {"harborUrl": "https://config.example.com/"},
		"page_protocol": "https:",
	}
	var u_alias := net.resolve_server_base_url()
	_assert(u_alias == "https://alias.example.com", "1.4 Web URL ?harbor= shorthand resolves cleanly", u_alias)

	# 4) Web window.MAIVALLEY_CONFIG.harborUrl beats server_base_url
	net.web_config_override = {
		"search": "?other=1",
		"maivalley_config": {"harborUrl": "https://config.example.com///"},
		"page_protocol": "https:",
	}
	var u_cfg := net.resolve_server_base_url()
	_assert(u_cfg == "https://config.example.com", "1.5 Web MAIVALLEY_CONFIG.harborUrl beats server_base_url", u_cfg)

	# 5) server_base_url property fallback
	net.web_config_override = {"search": "", "maivalley_config": {}, "page_protocol": "https:"}
	var u_prop := net.resolve_server_base_url()
	_assert(u_prop == "https://prop.example.com", "1.6 server_base_url property fallback works", u_prop)

	# 6) Graceful offline "" fallback
	net.server_base_url = ""
	var u_off := net.resolve_server_base_url()
	_assert(u_off.is_empty(), "1.7 Unconfigured Harbor resolves to empty string (solo stroll)", u_off)

	# 6b) Desktop GUI default Harbor URL guard (enabled on desktop GUI, isolated on web/headless/-s/--harbor-offline)
	var norm_def := IsleHarborNetClientScript.normalize_base_url(IsleHarborNetClientScript.DEFAULT_DESKTOP_HARBOR_URL)
	_assert(norm_def == "https://maivalley-harbor-worker.ichar.workers.dev", "1.7b DEFAULT_DESKTOP_HARBOR_URL is valid HTTPS Worker URL", norm_def)
	_assert(IsleHarborNetClientScript.should_use_default_desktop_url(PackedStringArray(), false, "macOS", PackedStringArray(), PackedStringArray()), "1.7c Desktop GUI enables default Harbor URL")
	_assert(not IsleHarborNetClientScript.should_use_default_desktop_url(PackedStringArray(), true, "web", PackedStringArray(), PackedStringArray()), "1.7d Web launch defers to MAIVALLEY_CONFIG / query")
	_assert(not IsleHarborNetClientScript.should_use_default_desktop_url(PackedStringArray(), false, "headless", PackedStringArray(), PackedStringArray()), "1.7e Headless run stays offline by default")
	_assert(not IsleHarborNetClientScript.should_use_default_desktop_url(PackedStringArray(), false, "macOS", PackedStringArray(["-s", "res://tools/check.gd"]), PackedStringArray()), "1.7f Script runner (-s) stays offline by default")
	_assert(not IsleHarborNetClientScript.should_use_default_desktop_url(PackedStringArray(["--harbor-offline"]), false, "macOS", PackedStringArray(), PackedStringArray()), "1.7g Explicit --harbor-offline disables desktop default URL")

	# 7) Strict URL authority / port / path sanitization rejects unsafe & malformed inputs and falls through safely
	var bad_urls: Array[String] = [
		"javascript:alert(1)",
		"data:text/html,hi",
		"file:///etc/passwd",
		"ws://bad.example.com",
		"http://",
		"https://",
		"https://bad host.com",
		"https://example.com/\tfoo",
		"https://ex\nample.com",
		"https://example.com\u0007",
		"https://example.com?foo=1",
		"https://example.com#frag",
		"https://example.com\\foo",
		"https://user@example.com",
		"http://evil.com?x=@localhost",
		"https://:8787",
		"https:///foo",
		"https://example.com:",
		"https://example.com:0",
		"https://example.com:080",
		"https://example.com:99999",
		"https://example.com:abc",
		"https://example.com/../secret",
		"https://example.com/api/../admin",
		"https://example.com/api/%2e%2e/admin",
		"https://example.com/..",
		"https://[::1]:",
		"https://[::1]:0",
		"https://[::1]:70000",
		"https://[]",
		"https://[::1]extra",
		"https://a..b.com",
		"https://-bad.com",
	]
	for bad_u in bad_urls:
		_assert(IsleHarborNetClientScript.normalize_base_url(bad_u).is_empty(), "1.8 Rejects unsafe/malformed URL: %s" % bad_u)
	_assert(IsleHarborNetClientScript.normalize_base_url("http://[::1]:8787/") == "http://[::1]:8787", "1.8b Accepts valid bracketed IPv6 + port")
	_assert(IsleHarborNetClientScript.normalize_base_url("https://harbor.example.com:8443/v1/") == "https://harbor.example.com:8443/v1", "1.8c Accepts valid host + port + clean path")
	_assert(IsleHarborNetClientScript._extract_url_host("http://evil.com?x=@localhost") == "evil.com", "1.8d _extract_url_host resists ?x=@localhost spoofing")
	_assert(IsleHarborNetClientScript._extract_url_host("http://user@localhost") == "", "1.8e _extract_url_host rejects userinfo@ authority")
	net.web_config_override = {
		"search": "?harbor_url=javascript:alert(1)",
		"maivalley_config": {"harborUrl": "https://safe-cfg.example.com"},
		"page_protocol": "https:",
	}
	var u_sanitized := net.resolve_server_base_url()
	_assert(u_sanitized == "https://safe-cfg.example.com", "1.9 Rejected query scheme safely falls through to valid MAIVALLEY_CONFIG", u_sanitized)

	# 8) HTTPS -> non-loopback HTTP triggers mixed-content warning, while loopback HTTP & HTTPS do not
	net.web_config_override = {
		"search": "?harbor_url=http://insecure.example.com",
		"page_protocol": "https:",
	}
	var u_mc := net.resolve_server_base_url()
	_assert(u_mc == "http://insecure.example.com" and not net.last_mixed_content_warning.is_empty(), "1.10 HTTPS page + non-loopback HTTP emits mixed-content warning", net.last_mixed_content_warning)

	net.web_config_override = {
		"search": "?harbor_url=http://127.0.0.1:8787",
		"page_protocol": "https:",
	}
	var u_lb := net.resolve_server_base_url()
	_assert(u_lb == "http://127.0.0.1:8787" and net.last_mixed_content_warning.is_empty(), "1.11 HTTPS page + loopback 127.0.0.1 HTTP produces no mixed-content warning", net.last_mixed_content_warning)

	net.queue_free()

	# =========================================================================
	# 2. Web ?free_wardrobe=1 & MAIVALLEY_CONFIG.freeWardrobe Session Override
	# =========================================================================
	OS.set_environment("MAIVALLEY_FREE_WARDROBE", "")
	var seed_audio := {
		"ambience_volume": "medium",
		"sfx_volume": "medium",
		"ambience_muted": false,
		"sfx_muted": false,
		"quality_mode": "quality",
		"dev_free_wardrobe": false,
	}
	var fa_au := FileAccess.open("user://audio_settings.json", FileAccess.WRITE)
	_assert(fa_au != null, "2.1 Write pre-seeded audio_settings.json")
	if fa_au != null:
		fa_au.store_string(JSON.stringify(seed_audio, "\t"))
		fa_au.close()

	_assert(IsleKernelScript.read_web_free_wardrobe_flag({"search": "?free_wardrobe=1"}), "2.2 Parses ?free_wardrobe=1")
	_assert(IsleKernelScript.read_web_free_wardrobe_flag({"search": "?a=1&free_wardrobe=true"}), "2.3 Parses ?free_wardrobe=true")
	_assert(IsleKernelScript.read_web_free_wardrobe_flag({"maivalley_config": {"freeWardrobe": true}}), "2.4 Parses MAIVALLEY_CONFIG.freeWardrobe=true")
	_assert(not IsleKernelScript.read_web_free_wardrobe_flag({"search": "?free_wardrobe=0", "maivalley_config": {"freeWardrobe": false}}), "2.5 False/0 stays disabled")
	_assert(not IsleKernelScript.read_web_free_wardrobe_flag({"search": "?free_wardrobe=0", "maivalley_config": {"freeWardrobe": true}}), "2.5b ?free_wardrobe=0 overrides MAIVALLEY_CONFIG.freeWardrobe=true off")
	_assert(not IsleKernelScript.read_web_free_wardrobe_flag({"search": "?free_wardrobe=false", "maivalley_config": {"freeWardrobe": true}}), "2.5c ?free_wardrobe=false overrides MAIVALLEY_CONFIG.freeWardrobe=true off")

	var k_fw := IsleKernelScript.new()
	k_fw.web_config_override = {"search": "?free_wardrobe=1"}
	root.add_child(k_fw)
	var fw_boot := k_fw.boot(null, PackedStringArray(["--isle-slot=slot_1", "--volatile-world", "--isle-skip-onboarding", "--no-resident-gateway"]), web_root)
	_assert(bool(fw_boot.get("ok", false)) and k_fw.is_free_wardrobe_enabled(), "2.6 Web ?free_wardrobe=1 enables session free wardrobe on boot", fw_boot)
	var sm_fw := k_fw.ui_root.settings_modal as IsleSettingsModalScript
	sm_fw.open_modal()
	sm_fw._set_ambience_level("soft")
	var after_fw_audio := _read_audio_settings()
	_assert(
		String(after_fw_audio.get("ambience_volume", "")) == "soft"
		and not bool(after_fw_audio.get("dev_free_wardrobe", true))
		and not sm_fw._persisted_dev_free_wardrobe,
		"2.7 Web ?free_wardrobe=1 stays session-only and never pollutes audio_settings.json",
		after_fw_audio
	)
	sm_fw.close_modal()
	k_fw._restore_pending_harbor_items()
	for tag in ["storage_synced", "save_sync_failed", "save_synced"]:
		k_fw._on_web_lifecycle_flush([tag])
		_assert(k_fw._harbor_shared_items == null and k_fw._harbor_net == null and k_fw._harbor_excursion == null,
			"2.8 Offline storage callback keeps Harbor lazy: " + tag)
	k_fw.nook_miles.pending_tabletop_gifts["test"] = {}
	k_fw._restore_pending_harbor_items()
	_assert(k_fw._harbor_shared_items != null, "2.9 Pending tabletop gift activates recovery without outgoing escrow")
	k_fw.nook_miles.pending_tabletop_gifts.clear()
	k_fw.shutdown_kernel()
	if k_fw.get_parent() != null:
		k_fw.get_parent().remove_child(k_fw)
	k_fw.queue_free()
	await process_frame
	await process_frame

	# =========================================================================
	# 3. Desktop -> Web `.mvsave.json` Lossless Round-Trip (Appearance, Wardrobe,
	#    UGC Blueprint, Harbor Pass, RSA-2048 Identity fp_id & Export Prune)
	# =========================================================================
	var game_desk := MainValleyV3Script.new()
	game_desk.name = "DesktopExportHost"
	game_desk._isle_custom_save_root = desktop_root
	root.add_child(game_desk)
	await process_frame
	game_desk._isle_base_args = PackedStringArray(["--no-resident-gateway", "--isle-sim-utc=1798732800", "--free-wardrobe"])
	game_desk.open_isle_startup_save_select("", desktop_root)
	await process_frame

	var kd: IsleKernelScript = game_desk.isle_kernel as IsleKernelScript
	kd.request_create_new_slot()
	await process_frame
	kd = game_desk.isle_kernel as IsleKernelScript
	kd.ui_root.onboarding_ui.chosen_lake = false
	kd._on_checkin_completed("网页旅人", "clover", "north", 0)
	kd.ui_root.dialogue.close_dialogue()

	# Craft 3D UGC blueprint + equip boutique garments/dyes + unlock harbor_pass + RSA-2048 identity + blocklist
	var ugc_args := {
		"name": "海湾贝壳灯",
		"place": "floor",
		"fp": [2, 2],
		"tags": ["light"],
		"blueprint": {
			"default_seed": 2026,
			"primitives": [
				{"kind": "cylinder", "ramp": "wood_oak", "pos": [0.0, 0.10, 0.0], "size": [0.46, 0.20, 0.46]},
				{"kind": "chamfer_box", "ramp": "fabric_cream", "pos": [0.0, 0.58, 0.0], "size": [0.54, 0.48, 0.54]},
			],
			"declarative_lights": [
				{"pos": [0.0, 0.58, 0.0], "color": "#FFE8C4", "energy": 0.45, "range": 3.0},
			],
		},
	}
	var val_ugc := IsleUgcValidatorScript.validate(game_desk.catalog, ugc_args)
	_assert(bool(val_ugc.get("ok", false)), "3.1 Desktop UGC blueprint validates", val_ugc)
	var bp_hash := String(val_ugc.get("bp_hash", ""))
	var ugc_item_id := String(val_ugc.get("item_id", ""))
	var sf_ugc := kd.ugc_registry.write_blueprint_side_file(bp_hash, val_ugc.get("bp", {}) as Dictionary) if bool(val_ugc.get("ok", false)) else {"ok": false}
	_assert(bool(sf_ugc.get("ok", false)), "3.2 Desktop UGC sidecar blob written", sf_ugc)

	var sample_blocked_fp := "hb_0123456789abcdef"
	var reg_ugc_r := kd.session.commit_op("player", "register_desktop_ugc", func() -> Dictionary:
		return kd.ugc_registry.register_validated_creation(val_ugc, "clover", kd.clock.get_current_day_key())
	)
	_assert(bool(reg_ugc_r.get("ok", false)), "3.2b Desktop UGC definition registered", reg_ugc_r)
	kd.ugc_registry.publish_runtime_item(ugc_item_id)

	var prep_r := kd.session.commit_op("player", "prepare_desktop_save", func() -> Dictionary:
		kd.onboarding.island_name = "星港湾"
		kd.tile_map.island_name = "星港湾"
		kd.wallet.add_pocket_bells(6600, false)
		kd.wallet.add_miles(3000)
		kd.closet.bootstrap_from_recipe(kd._get_player_base_recipe())
		kd.closet.grant_garment("dress_starcat", 6)
		kd.closet.equip_garment("outfit", "dress_starcat", 6)
		kd.closet.grant_garment("hat_crown", 3)
		kd.closet.equip_garment("hat", "hat_crown", 3)
		kd.closet.grant_garment("back_guitar", 0)
		kd.closet.equip_garment("back", "back_guitar", 0)
		var id_r := kd.harbor_identity.ensure_identity()
		if not bool(id_r.get("ok", false)):
			return id_r
		kd.harbor_identity.set_blocked(sample_blocked_fp, true)
		return kd.pockets.add_item(ugc_item_id, 1)
	)
	_assert(bool(prep_r.get("ok", false)), "3.3 Desktop save rich state committed", prep_r)
	kd._on_stop_redeem_miles("harbor_pass")
	var expected_fp := String(kd.harbor_identity.fp_id)
	var expected_spki := String(kd.harbor_identity.pub_spki_b64)
	_assert(
		IsleHarborIdentityScript.is_valid_fp_id(expected_fp)
		and IsleHarborExcursionScript.is_harbor_pass_unlocked(kd.nook_stop, kd.pockets, kd.home),
		"3.4 Desktop RSA-2048 fp_id and harbor_pass persisted",
		expected_fp
	)

	var desktop_bundle_path := desktop_root.path_join("desktop_export.mvsave.json")
	var exp_desk := kd.save_store.export_slot_bundle(kd.session.slot_name, desktop_bundle_path)
	_assert(bool(exp_desk.get("ok", false)) and int(exp_desk.get("ugc_count", 0)) == 1 and FileAccess.file_exists(desktop_bundle_path), "3.5 Desktop export .mvsave.json succeeds with UGC", exp_desk)
	var exported_json_str := FileAccess.get_file_as_string(desktop_bundle_path)
	_assert(not exported_json_str.is_empty(), "3.6 Exported .mvsave.json text non-empty")

	if game_desk.get_parent() != null:
		game_desk.get_parent().remove_child(game_desk)
	game_desk.queue_free()
	await process_frame
	await process_frame

	# Boot fresh Web save root in startup 3-slot selector
	var game_web := MainValleyV3Script.new()
	game_web.name = "WebImportHost"
	game_web._isle_custom_save_root = web_root
	root.add_child(game_web)
	await process_frame
	game_web._isle_base_args = PackedStringArray(["--no-resident-gateway", "--isle-sim-utc=1798732800"])
	game_web.open_isle_startup_save_select("", web_root)
	await process_frame

	var kw: IsleKernelScript = game_web.isle_kernel as IsleKernelScript
	var sm_web: IsleSaveManagerModalScript = kw.ui_root.save_manager_modal as IsleSaveManagerModalScript
	sm_web.force_web_ui_for_test = true

	# Test Web upload error sentinels first (must give clean Chinese error feedback, never crash)
	var err_big := sm_web.import_web_bundle_json("__ERR__:file_too_large")
	_assert(not bool(err_big.get("ok", true)) and String(err_big.get("reason", "")) == "file_too_large" and sm_web._feedback_is_error, "3.7 Web import rejects >16 MiB sentinel cleanly", err_big)
	var err_rd := sm_web.import_web_bundle_json("__ERR__:read_failed")
	_assert(not bool(err_rd.get("ok", true)) and String(err_rd.get("reason", "")) == "read_failed", "3.8 Web import handles read_failed sentinel cleanly", err_rd)
	var err_emp := sm_web.import_web_bundle_json("")
	_assert(not bool(err_emp.get("ok", true)) and String(err_emp.get("reason", "")) == "empty_file", "3.9 Web import rejects empty upload cleanly", err_emp)

	# 4-resolution layout audit in BOTH desktop & Web modes (slots + import subviews)
	for web_flag in [false, true]:
		sm_web.force_web_ui_for_test = web_flag
		for sub_m in ["slots", "import"]:
			sm_web._sub_mode = sub_m
			for res in AUDIT_RESOLUTIONS:
				sm_web.position = Vector2.ZERO
				sm_web.size = Vector2(float(res.x), float(res.y))
				var aud: Dictionary = sm_web.get_layout_audit()
				_assert(
					int(aud.get("overflow", -1)) == 0 and int(aud.get("internal_overlaps", -1)) == 0,
					"5.1 SaveManagerModal layout audit clean (web=%s sub=%s %dx%d)" % [str(web_flag), sub_m, res.x, res.y],
					aud
				)
	sm_web._sub_mode = "slots"
	sm_web.force_web_ui_for_test = true

	# Perform simulated Web browser FileReader / Drag&Drop import into fresh Web save store!
	var imp_web := sm_web.import_web_bundle_json(exported_json_str)
	_assert(bool(imp_web.get("ok", false)), "3.10 Web import_web_bundle_json succeeds into fresh 3-slot store", imp_web)
	var imported_slot_id := String(imp_web.get("slot_id", ""))
	_assert(imported_slot_id == "slot_1" and sm_web._sub_mode == "slots" and sm_web.get_selected_slot_id() == imported_slot_id, "3.11 Imported save lands in slot_1 and focuses card", imported_slot_id)
	var card_sel := sm_web.get_selected_slot()
	_assert(
		String(card_sel.get("player_name", "")) == "网页旅人"
		and String(card_sel.get("island_name", "")) == "星港湾"
		and int(card_sel.get("ugc_count", 0)) == 1,
		"3.12 3-slot selector card shows imported player, island, and UGC count",
		card_sel
	)

	# Enter the imported slot and verify 100% lossless state restoration
	var sw_web: Dictionary = kw.request_switch_to_slot(imported_slot_id)
	await process_frame
	kw = game_web.isle_kernel as IsleKernelScript
	_assert(bool(sw_web.get("ok", false)) and kw.onboarding.phase == "active", "3.13 Entering imported Web slot succeeds", sw_web)
	_assert(
		kw.harbor_identity.fp_id == expected_fp
		and kw.harbor_identity.pub_spki_b64 == expected_spki
		and kw.harbor_identity.is_blocked(sample_blocked_fp),
		"3.14 RSA-2048 Harbor identity fp_id, SPKI, and blocklist restored 100% identically",
		{"expected": expected_fp, "got": kw.harbor_identity.fp_id}
	)
	var sig_chk := kw.harbor_identity.sign_harbor_auth("pub-1", 1798732800000, "webnonce")
	_assert(
		bool(sig_chk.get("ok", false))
		and kw.harbor_identity.verify_own_auth("pub-1", 1798732800000, "webnonce", String(sig_chk.get("sig_b64", ""))),
		"3.15 Imported RSA-2048 private key signs & verifies Harbor auth cleanly"
	)
	_assert(IsleHarborExcursionScript.is_harbor_pass_unlocked(kw.nook_stop, kw.pockets, kw.home), "3.16 Imported harbor_pass preserved")
	_assert(
		kw.closet.equipped.outfit == "dress_starcat" and int(kw.closet.equipped_variant.outfit) == 6
		and kw.closet.equipped.hat == "hat_crown" and int(kw.closet.equipped_variant.hat) == 3
		and kw.closet.equipped.back == "back_guitar"
		and kw.closet.validate_state().is_empty(),
		"3.17 Imported boutique garments & dyes preserved with 0 validation errors",
		{"eq": kw.closet.equipped, "var": kw.closet.equipped_variant}
	)
	var blob_chk := kw.save_store.read_blob_verified(imported_slot_id, bp_hash)
	_assert(bool(blob_chk.get("ok", false)) and kw.pockets.count_item(ugc_item_id) == 1, "3.18 Imported custom 3D UGC sidecar blueprint & pocket item intact", blob_chk)

	# Re-export from Web store and verify round-trip bundle validity + prune_exported_bundles(3)
	var web_reexport_path := web_root.path_join("web_reexport.mvsave.json")
	var reexp_r := kw.save_store.export_slot_bundle(imported_slot_id, web_reexport_path)
	var reexp_chk := kw.save_store.inspect_bundle_file(web_reexport_path)
	_assert(bool(reexp_r.get("ok", false)) and bool(reexp_chk.get("ok", false)) and int(reexp_r.get("ugc_count", 0)) == 1, "3.19 Re-exported Web .mvsave.json passes strict integrity inspection", reexp_chk)

	for i in range(5):
		var ep := prune_dir.path_join("slot_1_20261231_00000%d.mvsave.json" % i)
		var pr_e := kw.save_store.export_slot_bundle(imported_slot_id, ep)
		_assert(bool(pr_e.get("ok", false)), "3.20 Seed export cache file %d" % i)
	var plain_json_p := prune_dir.path_join("notes.json")
	var fake_bundle_p := prune_dir.path_join("not_a_save.mvsave.json")
	var f_plain := FileAccess.open(plain_json_p, FileAccess.WRITE)
	if f_plain != null:
		f_plain.store_string("{\"hello\":\"keep\"}")
		f_plain.close()
	var f_fake := FileAccess.open(fake_bundle_p, FileAccess.WRITE)
	if f_fake != null:
		f_fake.store_string("{\"schema\":\"foreign\"}")
		f_fake.close()
	var desktop_guard_n := kw.save_store.prune_exported_bundles(3, prune_dir)
	_assert(desktop_guard_n == 0 and kw.save_store.list_exported_bundles(prune_dir).size() == 5, "3.20b prune_exported_bundles protects non-web desktop dir by default", desktop_guard_n)
	var removed_n := kw.save_store.prune_exported_bundles(3, prune_dir, true)
	var remain_list := kw.save_store.list_exported_bundles(prune_dir)
	_assert(
		removed_n == 2
		and remain_list.size() == 3
		and FileAccess.file_exists(plain_json_p)
		and FileAccess.file_exists(fake_bundle_p),
		"3.21 prune_exported_bundles(3, dir, true) removes oldest 2 valid .mvsave.json bundles and never touches non-save JSONs",
		{"removed": removed_n, "remain": remain_list.size(), "plain": FileAccess.file_exists(plain_json_p), "fake": FileAccess.file_exists(fake_bundle_p)}
	)

	if game_web.get_parent() != null:
		game_web.get_parent().remove_child(game_web)
	game_web.queue_free()
	await process_frame
	await process_frame

	# =========================================================================
	# 4. Single-Threaded Web WASM Photo Album 1-Per-Frame Decoding
	# =========================================================================
	var img_tiny := Image.create(16, 10, false, Image.FORMAT_RGBA8)
	img_tiny.fill(Color("#E56B4E"))
	var photo_paths: Array[String] = []
	for pi in range(3):
		var pp := photo_dir.path_join("photo_179873280%d_000001.png" % pi)
		_assert(img_tiny.save_png(pp) == OK, "4.1 Write test photo PNG %d" % pi)
		photo_paths.append(pp)

	var album := IslePhotoAlbumModalScript.new()
	album.photos_dir_override = photo_dir
	album.force_web_sliced_decode_for_test = true
	root.add_child(album)
	album.open_modal()
	_assert(album._photos.size() == 3, "4.2 Photo album discovered 3 photos", album._photos.size())
	for pp in photo_paths:
		var t_imm := album._get_or_request_photo_texture(pp)
		_assert(t_imm == null, "4.3 Web sliced decode defers texture load instead of blocking")
	_assert(album._pending_task_ids.is_empty() and album._web_decode_queue.size() == 3, "4.4 Zero WorkerThreadPool tasks queued; 3 items queued in web sliced queue", {"tasks": album._pending_task_ids.size(), "q": album._web_decode_queue.size()})
	album._process(0.016)
	_assert(album._tex_cache.size() == 1 and album._web_decode_queue.size() == 2, "4.5 Frame 1 decodes exactly 1 thumbnail", album._tex_cache.size())
	album._process(0.016)
	_assert(album._tex_cache.size() == 2 and album._web_decode_queue.size() == 1, "4.6 Frame 2 decodes exactly 1 thumbnail", album._tex_cache.size())
	album._process(0.016)
	_assert(album._tex_cache.size() == 3 and album._web_decode_queue.is_empty(), "4.7 Frame 3 completes final thumbnail with empty queue", album._tex_cache.size())
	album.close_modal()
	if album.get_parent() != null:
		album.get_parent().remove_child(album)
	album.queue_free()
	await process_frame
	await process_frame

	# Restore environment & audio_settings.json cleanly
	OS.set_environment("MAIVALLEY_HARBOR_URL", orig_env_harbor)
	OS.set_environment("MAIVALLEY_FREE_WARDROBE", orig_env_fw)
	if orig_audio_exists:
		var rf := FileAccess.open("user://audio_settings.json", FileAccess.WRITE)
		if rf != null:
			rf.store_buffer(orig_audio_bytes)
			rf.close()
	elif FileAccess.file_exists("user://audio_settings.json"):
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://audio_settings.json"))
	for cd in _cleanup_dirs:
		_rm_tree(cd)

	print("=== ISLE WEB RUNTIME CHECK: %d passed, %d failed ===" % [_pass, _fail])
	if _fail > 0:
		for f_msg in _failures:
			printerr("  FAILURE: %s" % f_msg)
		quit(1)
		return
	quit(0)
