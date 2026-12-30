extends "res://tools/isle_daily_life_check.gd"
## End-to-End Verification Suite for Developer All-Wardrobe Free Selection (`全服饰选搭（开发）`).
## Covers: default-off contracts, full_catalog_access(db), Settings modal persistence & 4-res layout audits,
## Onboarding check-in with boutique 3D garments + dye 5, Harbor outdoor wardrobe & 4-tab hero studio,
## live Harbor appearance_hash state frame broadcast, toggle-off 0-error save reload, and CLI flag preservation.

const Closet = preload("res://scripts/isle/player/isle_closet.gd")
const Bridge = Closet.Bridge
const Maker = Closet.Maker
const P = Bridge.P
const IsleSettingsModalScript = preload("res://scripts/isle/ui/isle_settings_modal.gd")
const IsleTailorModalScript = preload("res://scripts/isle/ui/isle_tailor_modal.gd")
const IsleOnboardingUiScript = preload("res://scripts/isle/ui/isle_onboarding_ui.gd")
const IsleHarborIdentityScript = preload("res://scripts/isle/social/isle_harbor_identity.gd")
const IsleHarborNetClientScript = preload("res://scripts/isle/social/isle_harbor_net_client.gd")
const MainValleyV3Script = preload("res://scripts/main_valley_v3.gd")

const NEW_23_HAIRSTYLES: Dictionary = {
	"bangs": [15, 16, 17, 18, 19, 20],
	"sides": [12, 13, 14, 15, 16],
	"rear": [13, 14, 15, 16, 17],
	"locks": [14, 15, 16, 17, 18, 19, 20],
}

class _MockHarborHttpWsServer extends RefCounted:
	var tcp_server: TCPServer = TCPServer.new()
	var port: int = 0
	var _http_conns: Array[Dictionary] = []
	var _ws_conns: Array[Dictionary] = []
	var blobs: Dictionary = {} # hash -> PackedByteArray
	var put_hashes: Array[String] = []
	var get_hashes: Array[String] = []
	var blob_404_count: int = 0
	var hello_hashes: Array[String] = []
	var state_hashes: Array[String] = []
	var latest_appearance_hash: String = ""
	var hold_welcome: bool = false
	var _held_welcomes: Array[Dictionary] = [] # {ws_conn, msg}

	func start() -> bool:
		for p in range(19120, 19220):
			if tcp_server.listen(p, "127.0.0.1") == OK:
				port = p
				return true
		return false

	func base_url() -> String:
		return "http://127.0.0.1:%d" % port

	func stop() -> void:
		for c in _http_conns:
			var peer: StreamPeerTCP = c["peer"]
			if peer != null:
				peer.disconnect_from_host()
		_http_conns.clear()
		for wc in _ws_conns:
			var peer2: StreamPeerTCP = wc["peer"]
			if peer2 != null:
				peer2.disconnect_from_host()
		_ws_conns.clear()
		_held_welcomes.clear()
		tcp_server.stop()

	func force_drop_all_ws() -> void:
		for wc in _ws_conns:
			var peer: StreamPeerTCP = wc["peer"]
			if peer != null:
				peer.disconnect_from_host()
		_ws_conns.clear()
		_held_welcomes.clear()

	func has_held_welcome() -> bool:
		return not _held_welcomes.is_empty()

	func release_held_welcomes() -> void:
		hold_welcome = false
		var pending := _held_welcomes.duplicate()
		_held_welcomes.clear()
		for item in pending:
			var wc: Dictionary = item["wc"]
			if wc in _ws_conns:
				_ws_send_text(wc["peer"] as StreamPeerTCP, JSON.stringify(item["msg"]))

	func poll() -> void:
		while tcp_server.is_connection_available():
			var peer := tcp_server.take_connection()
			if peer != null:
				peer.set_no_delay(true)
				_http_conns.append({"peer": peer, "buf": PackedByteArray()})
		var keep_http: Array[Dictionary] = []
		for c in _http_conns:
			var peer: StreamPeerTCP = c["peer"]
			peer.poll()
			var st := peer.get_status()
			if st == StreamPeerTCP.STATUS_ERROR or st == StreamPeerTCP.STATUS_NONE:
				continue
			var avail := peer.get_available_bytes()
			if avail > 0:
				var rd := peer.get_data(avail)
				if int(rd[0]) == OK:
					var buf: PackedByteArray = c["buf"]
					buf.append_array(rd[1] as PackedByteArray)
					c["buf"] = buf
			if not _try_handle_http(c):
				keep_http.append(c)
		_http_conns = keep_http

		var keep_ws: Array[Dictionary] = []
		for wc in _ws_conns:
			var peer: StreamPeerTCP = wc["peer"]
			peer.poll()
			var st := peer.get_status()
			if st != StreamPeerTCP.STATUS_CONNECTED:
				continue
			var avail := peer.get_available_bytes()
			if avail > 0:
				var rd := peer.get_data(avail)
				if int(rd[0]) == OK:
					var buf: PackedByteArray = wc["buf"]
					buf.append_array(rd[1] as PackedByteArray)
					wc["buf"] = buf
			if _drain_ws_frames(wc):
				keep_ws.append(wc)
		_ws_conns = keep_ws

	func _find_header_end(buf: PackedByteArray) -> int:
		var n := buf.size()
		for i in range(n - 3):
			if buf[i] == 13 and buf[i + 1] == 10 and buf[i + 2] == 13 and buf[i + 3] == 10:
				return i
		return -1

	func _try_handle_http(c: Dictionary) -> bool:
		var buf: PackedByteArray = c["buf"]
		var hdr_end := _find_header_end(buf)
		if hdr_end < 0:
			return false
		var hdr_text := buf.slice(0, hdr_end).get_string_from_utf8()
		var lines := hdr_text.split("\r\n")
		if lines.is_empty():
			return true
		var req_parts := lines[0].split(" ")
		if req_parts.size() < 2:
			return true
		var method := req_parts[0].strip_edges().to_upper()
		var req_path := req_parts[1].strip_edges()
		var headers: Dictionary = {}
		for li in range(1, lines.size()):
			var colon := lines[li].find(":")
			if colon > 0:
				headers[lines[li].substr(0, colon).strip_edges().to_lower()] = lines[li].substr(colon + 1).strip_edges()
		var body_start := hdr_end + 4
		var content_len := int(String(headers.get("content-length", "0")))
		if buf.size() < body_start + content_len:
			return false
		var body := buf.slice(body_start, body_start + content_len)
		var peer: StreamPeerTCP = c["peer"]

		if String(headers.get("upgrade", "")).to_lower() == "websocket" and req_path.begins_with("/ws/"):
			var ws_key := String(headers.get("sec-websocket-key", ""))
			var hctx := HashingContext.new()
			hctx.start(HashingContext.HASH_SHA1)
			hctx.update((ws_key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").to_utf8_buffer())
			var accept := Marshalls.raw_to_base64(hctx.finish())
			var resp := "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: %s\r\n\r\n" % accept
			peer.put_data(resp.to_utf8_buffer())
			_ws_conns.append({
				"peer": peer,
				"buf": buf.slice(body_start + content_len),
				"room_id": req_path.substr(4),
			})
			return true

		if method == "POST" and req_path == "/match":
			var resp_json := JSON.stringify({
				"ok": true,
				"room_id": "pub-1",
				"ws_path": "/ws/pub-1",
				"display_label": "公共 1 线",
				"is_private": false,
				"channel_id": 1,
				"passcode": "",
			})
			_send_http_response(peer, 200, "OK", "application/json; charset=utf-8", resp_json.to_utf8_buffer())
			peer.disconnect_from_host()
			return true

		if req_path.begins_with("/blob/"):
			var bhash := req_path.substr(6).strip_edges().to_lower()
			if method == "PUT":
				var actual := IsleHarborIdentityScript.sha256_bytes(body).hex_encode()
				if actual == bhash and not body.is_empty():
					blobs[bhash] = body
					put_hashes.append(bhash)
					_send_http_response(peer, 200, "OK", "application/json", "{\"ok\":true}".to_utf8_buffer())
				else:
					_send_http_response(peer, 400, "Bad Request", "application/json", "{\"ok\":false}".to_utf8_buffer())
				peer.disconnect_from_host()
				return true
			if method == "GET":
				get_hashes.append(bhash)
				if blobs.has(bhash):
					_send_http_response(peer, 200, "OK", "application/json; charset=utf-8", blobs[bhash] as PackedByteArray)
				else:
					blob_404_count += 1
					_send_http_response(peer, 404, "Not Found", "application/json", "{\"error\":\"not_found\"}".to_utf8_buffer())
				peer.disconnect_from_host()
				return true

		_send_http_response(peer, 404, "Not Found", "application/json", "{\"error\":\"unknown_route\"}".to_utf8_buffer())
		peer.disconnect_from_host()
		return true

	func _send_http_response(peer: StreamPeerTCP, code: int, status: String, content_type: String, body: PackedByteArray) -> void:
		var head := "HTTP/1.1 %d %s\r\nContent-Type: %s\r\nContent-Length: %d\r\nConnection: close\r\n\r\n" % [code, status, content_type, body.size()]
		var out := head.to_utf8_buffer()
		out.append_array(body)
		peer.put_data(out)

	func _ws_send_text(peer: StreamPeerTCP, txt: String) -> void:
		var payload := txt.to_utf8_buffer()
		var hdr := PackedByteArray()
		hdr.append(0x81)
		var plen := payload.size()
		if plen < 126:
			hdr.append(plen)
		elif plen <= 65535:
			hdr.append(126)
			hdr.append((plen >> 8) & 0xFF)
			hdr.append(plen & 0xFF)
		else:
			hdr.append(127)
			for shift in [56, 48, 40, 32, 24, 16, 8, 0]:
				hdr.append((plen >> shift) & 0xFF)
		hdr.append_array(payload)
		peer.put_data(hdr)

	func _drain_ws_frames(wc: Dictionary) -> bool:
		var buf: PackedByteArray = wc["buf"]
		var peer: StreamPeerTCP = wc["peer"]
		while buf.size() >= 2:
			var b0 := int(buf[0])
			var b1 := int(buf[1])
			var opcode := b0 & 0x0F
			var masked := (b1 & 0x80) != 0
			var plen := b1 & 0x7F
			var off := 2
			if plen == 126:
				if buf.size() < 4:
					break
				plen = (int(buf[2]) << 8) | int(buf[3])
				off = 4
			elif plen == 127:
				if buf.size() < 10:
					break
				plen = 0
				for bi in range(2, 10):
					plen = (plen << 8) | int(buf[bi])
				off = 10
			var need := off + (4 if masked else 0) + plen
			if buf.size() < need:
				break
			var payload := PackedByteArray()
			payload.resize(plen)
			if masked:
				var m0 := int(buf[off])
				var m1 := int(buf[off + 1])
				var m2 := int(buf[off + 2])
				var m3 := int(buf[off + 3])
				var pstart := off + 4
				for i in range(plen):
					var mv := m0 if (i % 4 == 0) else (m1 if (i % 4 == 1) else (m2 if (i % 4 == 2) else m3))
					payload[i] = int(buf[pstart + i]) ^ mv
			else:
				payload = buf.slice(off, off + plen)
			buf = buf.slice(need)
			wc["buf"] = buf
			if opcode == 8:
				peer.disconnect_from_host()
				return false
			if opcode == 1:
				_handle_ws_json(wc, payload.get_string_from_utf8())
		wc["buf"] = buf
		return true

	func _handle_ws_json(wc: Dictionary, raw_s: String) -> void:
		var parsed: Variant = JSON.parse_string(raw_s)
		if not (parsed is Dictionary):
			return
		var msg := parsed as Dictionary
		var t := String(msg.get("t", ""))
		if t == "ping":
			_ws_send_text(wc["peer"] as StreamPeerTCP, "{\"t\":\"pong\"}")
			return
		if t == "hello":
			var ah := String(msg.get("appearance_hash", ""))
			hello_hashes.append(ah)
			if not ah.is_empty():
				if not blobs.has(ah):
					blob_404_count += 1
				latest_appearance_hash = ah
			var welcome_msg := {
				"t": "welcome",
				"room_id": String(wc.get("room_id", "pub-1")),
				"display_label": "公共 1 线",
				"is_private": false,
				"server_utc_ms": int(Time.get_unix_time_from_system() * 1000.0),
				"resumed": hello_hashes.size() > 1,
				"self_state": {
					"fp_id": String(msg.get("fp_id", "")),
					"zone": String(msg.get("zone", "outdoors")),
					"cx": float(msg.get("cx", 56.0)),
					"cz": float(msg.get("cz", 73.0)),
					"appearance_hash": ah,
				},
				"peers": [],
				"placed_furniture": [],
				"ground_drops": [],
			}
			if hold_welcome:
				_held_welcomes.append({"wc": wc, "msg": welcome_msg})
			else:
				_ws_send_text(wc["peer"] as StreamPeerTCP, JSON.stringify(welcome_msg))
			return
		if t == "state":
			if msg.has("appearance_hash"):
				var sah := String(msg.get("appearance_hash", ""))
				state_hashes.append(sah)
				if not sah.is_empty():
					if not blobs.has(sah):
						blob_404_count += 1
					latest_appearance_hash = sah
			_ws_send_text(wc["peer"] as StreamPeerTCP, JSON.stringify({
				"t": "state_ack",
				"appearance_hash": latest_appearance_hash,
			}))
			return
		if t == "bye":
			_ws_send_text(wc["peer"] as StreamPeerTCP, "{\"t\":\"bye_ack\",\"returned_drop_ids\":[],\"removed_furn_uids\":[]}")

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
	var orig_audio_exists := FileAccess.file_exists("user://audio_settings.json")
	var orig_audio_bytes := FileAccess.get_file_as_bytes("user://audio_settings.json") if orig_audio_exists else PackedByteArray()
	if orig_audio_exists:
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

	# Onboarding UI toggle sync & 1.0 header-chip layout audit across 1320x828 / 800x500 / 540x360 + 440x276 (ON & OFF)
	var ob_ui: IsleOnboardingUiScript = k.ui_root.onboarding_ui as IsleOnboardingUiScript
	ob_ui.open_checkin()
	for res in UI_TRI_RES:
		_set_ctrl_size(ob_ui, res)
		for st_i in range(IsleOnboardingUiScript.CHECKIN_STEP_COUNT):
			ob_ui.step = st_i
			var oa: Dictionary = ob_ui.get_layout_audit()
			var want_chip: bool = (st_i in [0, 1]) and ob_ui.dev_free_wardrobe
			check(
				int(oa.get("overflow", -1)) == 0
				and int(oa.get("internal_overlaps", -1)) == 0
				and (ob_ui._dev_wardrobe_rect.has_area() == want_chip),
				"Onboarding step %d audit clean with 1.0 header-chip contract at %dx%d" % [st_i, res.x, res.y],
				oa
			)

	# [P1-2 / 1.0 §4.2] Regression across all 4 resolutions (incl. 440x276) with dev_free_wardrobe OFF & ON:
	# Steps 0-1 show _dev_wardrobe_rect ONLY when dev_free_wardrobe is ON; Steps >= 2 omit it completely.
	for res4 in AUDIT_RES:
		_set_ctrl_size(ob_ui, res4)
		for st_chk in [0, 1, 3]:
			ob_ui.step = st_chk
			for fw_state in [false, true]:
				ob_ui.set_free_wardrobe_enabled(fw_state)
				var oa3: Dictionary = ob_ui.get_layout_audit()
				var dev_r: Rect2 = ob_ui._dev_wardrobe_rect
				var next_pos: Vector2 = ob_ui._next_btn.position
				if st_chk in [0, 1]:
					var chip_ok := (dev_r.has_area() and dev_r.end.y <= next_pos.y - 4.0) if fw_state else (not dev_r.has_area())
					check(
						int(oa3.get("overflow", -1)) == 0
						and int(oa3.get("internal_overlaps", -1)) == 0
						and chip_ok,
						"[1.0 §4.2] Onboarding Step %d (%s) header chip clean & conditional at %dx%d" % [st_chk, "ON" if fw_state else "OFF", res4.x, res4.y],
						{"audit": oa3, "dev_r": dev_r, "next_pos": next_pos}
					)
				else:
					var reg_end_x := ob_ui._region_btn.position.x + ob_ui._region_btn.size.x
					check(
						int(oa3.get("overflow", -1)) == 0
						and int(oa3.get("internal_overlaps", -1)) == 0
						and not dev_r.has_area()
						and reg_end_x <= next_pos.x - 1.0,
						"[P1-2] Onboarding Step 3 (%s) pure primary footer zero overflow & zero overlap at %dx%d" % ["ON" if fw_state else "OFF", res4.x, res4.y],
						{"audit": oa3, "reg_end_x": reg_end_x, "dev_r": dev_r, "next_x": next_pos.x}
					)
	ob_ui.set_free_wardrobe_enabled(true)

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
	# 7. CLI --free-wardrobe boot override, P2-1 non-pollution, P2-2 clip reset,
	#    P3-1 unbootstrapped studio apply, 23 hairstyles + 15 hair dyes compatibility,
	#    and P1-1 real local HTTP+WS Harbor appearance sync (RECONNECTING & HANDSHAKING)
	# =========================================================================
	# [P2-1] Pre-seed audio_settings.json with dev_free_wardrobe=false, boot with --free-wardrobe,
	#        adjust ambience/sfx/quality -> persisted JSON MUST keep dev_free_wardrobe=false;
	#        explicit Settings toggle MUST persist user intent!
	var pre_seed := {
		"ambience_volume": "medium",
		"sfx_volume": "medium",
		"ambience_muted": false,
		"sfx_muted": false,
		"quality_mode": "quality",
		"dev_free_wardrobe": false,
	}
	var fa_seed := FileAccess.open("user://audio_settings.json", FileAccess.WRITE)
	check(fa_seed != null, "[P2-1] write pre-seeded audio_settings.json")
	if fa_seed != null:
		fa_seed.store_string(JSON.stringify(pre_seed, "\t"))
		fa_seed.close()

	_open_with_args(PackedStringArray(["--free-wardrobe"]))
	check(k.is_free_wardrobe_enabled(), "CLI --free-wardrobe auto-enables free wardrobe at boot even when saved JSON is false")
	var sm_p21: IsleSettingsModalScript = k.ui_root.settings_modal as IsleSettingsModalScript
	sm_p21.open_modal()
	check(sm_p21.dev_free_wardrobe and not sm_p21._persisted_dev_free_wardrobe, "[P2-1] Settings modal separates active session override (true) from persisted value (false)")
	sm_p21._set_ambience_level("soft")
	sm_p21._set_sfx_level("full")
	sm_p21._set_quality_mode("turbo")
	var after_vol := _read_audio_settings_json()
	check(
		String(after_vol.get("ambience_volume", "")) == "soft"
		and String(after_vol.get("sfx_volume", "")) == "full"
		and String(after_vol.get("quality_mode", "")) == "turbo"
		and not bool(after_vol.get("dev_free_wardrobe", true)),
		"[P2-1] adjusting audio/quality under --free-wardrobe preserves persisted dev_free_wardrobe=false",
		after_vol
	)
	# Volume slider: the leftmost stop mutes, dragging previews live, only release persists.
	sm_p21._compute_layout()
	check(String(sm_p21._amb_rects[0]["id"]) == "off", "[slider] leftmost ambience stop is mute")
	var v_stops: Array[float] = sm_p21._volume_stops(sm_p21._amb_rects)
	var v_y := (sm_p21._amb_rects[0]["rect"] as Rect2).get_center().y
	var v_press := InputEventMouseButton.new()
	v_press.button_index = MOUSE_BUTTON_LEFT
	v_press.pressed = true
	v_press.position = Vector2(v_stops[3], v_y)
	sm_p21._gui_input(v_press)
	var v_move := InputEventMouseMotion.new()
	v_move.button_mask = MOUSE_BUTTON_MASK_LEFT
	v_move.position = Vector2(v_stops[0] - 40.0, v_y)
	sm_p21._gui_input(v_move)
	check(sm_p21.ambience_level == "off" and String(_read_audio_settings_json().get("ambience_volume", "")) == "soft", "[slider] dragging past the left end previews mute without saving")
	var v_release := InputEventMouseButton.new()
	v_release.button_index = MOUSE_BUTTON_LEFT
	v_release.position = v_move.position
	sm_p21._gui_input(v_release)
	var v_saved := _read_audio_settings_json()
	check(String(v_saved.get("ambience_volume", "")) == "off" and bool(v_saved.get("ambience_muted", false)), "[slider] release persists mute")
	var tick_mid := ValleyPocketUiTheme.get_slider_tick_stream(false)
	var tick_edge := ValleyPocketUiTheme.get_slider_tick_stream(true)
	check(
		tick_mid != null and tick_edge != null
		and tick_mid == ValleyPocketUiTheme.get_slider_tick_stream(false)
		and tick_mid.format == AudioStreamWAV.FORMAT_16_BITS and tick_mid.mix_rate == 44100 and not tick_mid.stereo
		and tick_edge.data.size() > tick_mid.data.size()
		and absi(tick_mid.data.decode_s16(0)) == 0 and absi(tick_mid.data.decode_s16(tick_mid.data.size() - 2)) <= 2
		and absi(tick_edge.data.decode_s16(0)) == 0 and absi(tick_edge.data.decode_s16(tick_edge.data.size() - 2)) <= 2,
		"[slider_sfx] procedural detent & edge WAVs are cached 16-bit 44.1kHz mono with click-free zero endpoints"
	)
	check(
		ValleyPocketUiTheme.slider_tick_pitch(0.0, true) < ValleyPocketUiTheme.slider_tick_pitch(0.0, false)
		and ValleyPocketUiTheme.slider_tick_pitch(0.0, false) < ValleyPocketUiTheme.slider_tick_pitch(0.5, false)
		and ValleyPocketUiTheme.slider_tick_pitch(0.5, false) < ValleyPocketUiTheme.slider_tick_pitch(1.0, false)
		and ValleyPocketUiTheme.slider_tick_pitch(1.0, false) < ValleyPocketUiTheme.slider_tick_pitch(1.0, true),
		"[slider_sfx] slider tick pitch rises smoothly across [0, 1] with distinct low/high end-stops"
	)
	sm_p21._set_ambience_level("soft")
	sm_p21.set_free_wardrobe_enabled(true, true)
	check(bool(_read_audio_settings_json().get("dev_free_wardrobe", false)), "[P2-1] explicit Settings ON toggle persists dev_free_wardrobe=true")
	sm_p21.set_free_wardrobe_enabled(false, true)
	check(not bool(_read_audio_settings_json().get("dev_free_wardrobe", true)) and not k.is_free_wardrobe_enabled(), "[P2-1] explicit Settings OFF toggle persists dev_free_wardrobe=false and disables session")
	sm_p21.close_modal()

	# Re-enable free wardrobe for P2-2, P3-1, and 23-hairstyle compatibility checks
	k.set_free_wardrobe_enabled(true, false)
	check(not bool(_read_audio_settings_json().get("dev_free_wardrobe", true)), "[P2-1] non-persistent kernel session override leaves audio_settings.json false")

	# [P2-2] Equipped pin_star dye 5 -> studio.select_wardrobe_garment("clip", "pin_star", 0) resets to 0!
	k.session.commit_op("test", "equip_dyed_clip_p22", func() -> Dictionary:
		k.closet.grant_garment("pin_star", 5)
		return k.closet.equip_garment("clip", "pin_star", 5)
	)
	check(k.closet.equipped.clip == "pin_star" and int(k.closet.equipped_variant.clip) == 5, "[P2-2] pre-equipped pin_star dye 5")
	k._on_studio_open_requested("hero")
	var st_p22 = k.ui_root.character_studio
	check(int(st_p22.original.get("clip_color", -1)) == 5 and int(st_p22.recipe.get("clip_color", -1)) == 5, "[P2-2] studio loads original clip_color == 5")
	check(st_p22.select_wardrobe_garment("clip", "pin_star", 0), "[P2-2] select_wardrobe_garment('clip', 'pin_star', 0) returns true")
	check(int(st_p22.recipe.get("clip_color", -1)) == 0 and st_p22.book.clip_dye.is_empty(), "[P2-2] dyed clip reset to dye 0 sets recipe.clip_color==0 and book.clip_dye==''", {"clip_color": st_p22.recipe.get("clip_color"), "clip_dye": st_p22.book.clip_dye})
	st_p22._on_apply(false)
	check(k.closet.equipped.clip == "pin_star" and int(k.closet.equipped_variant.clip) == 0 and k.closet.validate_state().is_empty(), "[P2-2] applied clip reset persists equipped_variant['clip']==0 cleanly", {"eq": k.closet.equipped.clip, "var": k.closet.equipped_variant.clip})

	# [23 Hairstyles + 15 Hair Dyes + 120 Full Wardrobe x 9 Dyes Compatibility]
	check(P.DYES.size() == 15, "[Hair+Wardrobe] 15 curated quick hair dyes present", P.DYES.size())
	var hair_23_count := 0
	k._on_studio_open_requested("hero")
	var st_hw = k.ui_root.character_studio
	var all_23_hair_ok := true
	for h_slot in NEW_23_HAIRSTYLES.keys():
		var h_arr: Array = NEW_23_HAIRSTYLES[h_slot] as Array
		for h_idx in h_arr:
			hair_23_count += 1
			st_hw._select_style(int(h_idx), String(h_slot))
			if int(st_hw.book.settings.get(String(h_slot), -1)) != int(h_idx):
				all_23_hair_ok = false
	check(hair_23_count == 23 and all_23_hair_ok, "[Hair+Wardrobe] ValleyCharacterStudio supports all 23 new 3D hairstyles in free wardrobe mode", {"count": hair_23_count})
	var all_15_dyes_ok := true
	for hdi in range(P.DYES.size()):
		st_hw._pick_hair_dye(hdi)
		if st_hw.book.dye.to_html(false) != Color(String(P.DYES[hdi])).to_html(false):
			all_15_dyes_ok = false
	check(all_15_dyes_ok, "[Hair+Wardrobe] ValleyCharacterStudio supports all 15 hair dye swatches in free wardrobe mode")
	check(st_hw.select_wardrobe_garment("outfit", "top_haori", 5) and st_hw.select_wardrobe_garment("hat", "hat_crown", 3), "[Hair+Wardrobe] combines 23rd 3D hairstyle + 15th hair dye with full-catalog dyed garments")
	st_hw._on_apply(false)
	var saved_vox: Dictionary = k.onboarding.player_recipe.get("voxel", {}) as Dictionary
	var saved_vox_set: Dictionary = saved_vox.get("settings", {}) as Dictionary
	check(
		int(saved_vox_set.get("bangs", -1)) == 20
		and int(saved_vox_set.get("sides", -1)) == 16
		and int(saved_vox_set.get("rear", -1)) == 17
		and int(saved_vox_set.get("locks", -1)) == 20
		and k.closet.equipped.outfit == "top_haori" and int(k.closet.equipped_variant.outfit) == 5
		and k.closet.equipped.hat == "hat_crown" and int(k.closet.equipped_variant.hat) == 3
		and k.closet.validate_state().is_empty(),
		"[Hair+Wardrobe] applying combined 23-hair + 15-dye + full-wardrobe outfit preserves all slots cleanly",
		{"vox_set": saved_vox_set, "eq": k.closet.equipped, "var": k.closet.equipped_variant}
	)

	# [P3-1] _on_studio_applied defensive bootstrap when free_mode=true and closet.bootstrapped=false
	k.closet.reset_fresh(0)
	check(not k.closet.bootstrapped, "[P3-1] reset closet to unbootstrapped state")
	k._on_studio_open_requested("hero")
	var st_p31 = k.ui_root.character_studio
	check(st_p31.select_wardrobe_garment("outfit", "top_poncho", 4), "[P3-1] select boutique top_poncho dye 4 before unbootstrapped studio apply")
	st_p31._on_apply(false)
	check(
		k.closet.bootstrapped
		and k.closet.equipped.outfit == "top_poncho"
		and int(k.closet.equipped_variant.outfit) == 4
		and k.closet.validate_state().is_empty(),
		"[P3-1] _on_studio_applied auto-bootstraps closet & grants boutique outfit cleanly",
		{"bootstrapped": k.closet.bootstrapped, "eq": k.closet.equipped, "var": k.closet.equipped_variant}
	)

	var mv3 := MainValleyV3Script.new()
	var reused: PackedStringArray = mv3._extract_reusable_isle_args(PackedStringArray(["--free-wardrobe", "--isle-slot=slot_2", "--harbor-url=https://example.test"]))
	check("--free-wardrobe" in reused and "--harbor-url=https://example.test" in reused and not ("--isle-slot=slot_2" in reused), "MainValleyV3._extract_reusable_isle_args preserves --free-wardrobe across slot switches", reused)
	mv3.free()

	k.shutdown_kernel()
	k.queue_free()
	await process_frame

	# =========================================================================
	# 8. [P1-1] Real Local HTTP+WS Server: refresh_self_appearance during
	#    STATE_RECONNECTING and STATE_HANDSHAKING (PUT /blob/<ahash>, 0x 404, server convergence)
	# =========================================================================
	await _verify_p1_1_live_http_ws_appearance_sync()

	# Restore pre-existing user://audio_settings.json (or remove test artifact) so test runs never pollute user config
	if orig_audio_exists:
		var rf_au := FileAccess.open("user://audio_settings.json", FileAccess.WRITE)
		if rf_au != null:
			rf_au.store_buffer(orig_audio_bytes)
			rf_au.close()
	elif FileAccess.file_exists("user://audio_settings.json"):
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://audio_settings.json"))

	print("[SUMMARY] free_wardrobe_dev catalog=%d passed=%d failed=%d" % [full_acc.size(), passed, failed])
	quit(1 if failed else 0)


func _make_test_paint_book_dict(hair_hex: String, top_idx: int) -> Dictionary:
	var b := Bridge.PaintBook.new()
	b.dye = Color(hair_hex)
	b.settings["top"] = top_idx
	b.rebuild("top")
	return b.to_voxel_dict(false)


func _wait_server_until(srv: _MockHarborHttpWsServer, pred: Callable, timeout_sec: float = 5.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout_sec * 1000.0)
	while Time.get_ticks_msec() < deadline:
		srv.poll()
		if bool(pred.call()):
			return true
		await process_frame
	srv.poll()
	return bool(pred.call())


func _verify_p1_1_live_http_ws_appearance_sync() -> void:
	var srv := _MockHarborHttpWsServer.new()
	var started := srv.start()
	check(started, "[P1-1] started local mock HTTP+WS Harbor server on 127.0.0.1:%d" % srv.port)
	if not started:
		return

	var id_a := IsleHarborIdentityScript.new()
	id_a.ensure_identity()
	var cli := IsleHarborNetClientScript.new()
	cli.server_base_url = srv.base_url()
	cli.setup(id_a)
	root.add_child(cli)

	var peer_cli := IsleHarborNetClientScript.new()
	peer_cli.server_base_url = srv.base_url()
	root.add_child(peer_cli)
	var fetched_blobs: Dictionary = {}
	peer_cli.blob_ready.connect(func(h: String, d: Dictionary) -> void: fetched_blobs[h] = d)

	var pb0 := _make_test_paint_book_dict("4a76c6", 2)
	var pb1 := _make_test_paint_book_dict("d85a6a", 5)
	var pb2 := _make_test_paint_book_dict("5ea85c", 8)
	var pb3 := _make_test_paint_book_dict("b870d8", 11)
	var h0 := String(cli.compute_blob_hash_and_bytes(pb0)["hash"])
	var h1 := String(cli.compute_blob_hash_and_bytes(pb1)["hash"])
	var h2 := String(cli.compute_blob_hash_and_bytes(pb2)["hash"])
	var h3 := String(cli.compute_blob_hash_and_bytes(pb3)["hash"])

	# Phase A: Initial online connection uploads pb0 and converges server state to h0
	cli.connect_harbor({
		"name": "海港测",
		"home": "晴湾",
		"paint_book_dict": pb0,
		"cx": 56.0,
		"cz": 73.0,
	}, "channel", 1)
	var conn_ok := await _wait_server_until(srv, func() -> bool:
		return cli.is_connected_online() and srv.blobs.has(h0) and srv.latest_appearance_hash == h0
	)
	check(conn_ok and srv.blob_404_count == 0, "[P1-1] initial connect uploads h0 and converges with 0 404s", {"state": cli.net_state, "latest": srv.latest_appearance_hash, "404": srv.blob_404_count})

	# Phase B: Force disconnect -> STATE_RECONNECTING -> call refresh_self_appearance(pb1)
	srv.force_drop_all_ws()
	var recon_entered := await _wait_server_until(srv, func() -> bool:
		return cli.net_state == IsleHarborNetClientScript.STATE_RECONNECTING
	)
	check(recon_entered and not cli.is_connected_online(), "[P1-1] client enters STATE_RECONNECTING on abrupt WS drop", cli.net_state)

	# Keep reconnect backoff fast after triggering upload during STATE_RECONNECTING
	cli._reconnect_wait_s = 0.25
	cli.refresh_self_appearance(pb1)
	var put1_ok := await _wait_server_until(srv, func() -> bool:
		return srv.blobs.has(h1)
	)
	check(put1_ok and (h1 in srv.put_hashes), "[P1-1] refresh_self_appearance during STATE_RECONNECTING executes real PUT /blob/<h1_hash>", {"puts": srv.put_hashes.size(), "state": cli.net_state})

	var recon_done := await _wait_server_until(srv, func() -> bool:
		return cli.is_connected_online() and srv.latest_appearance_hash == h1
	)
	check(recon_done and srv.blob_404_count == 0, "[P1-1] after reconnect hello/welcome server holds h1 blob (0 404s) and converges to h1", {"latest": srv.latest_appearance_hash, "404": srv.blob_404_count})
	peer_cli.fetch_blob(h1)
	var get1_ok := await _wait_server_until(srv, func() -> bool: return fetched_blobs.has(h1))
	check(get1_ok and srv.blob_404_count == 0, "[P1-1] remote peer GET /blob/<h1_hash> returns 200 OK with valid SHA-256 (0 404s)")

	# Phase C: Hold welcome -> drop WS -> reconnect into STATE_HANDSHAKING -> call refresh_self_appearance(pb2)
	srv.hold_welcome = true
	srv.force_drop_all_ws()
	var recon2_entered := await _wait_server_until(srv, func() -> bool:
		return cli.net_state == IsleHarborNetClientScript.STATE_RECONNECTING
	)
	check(recon2_entered, "[P1-1] client enters STATE_RECONNECTING before HANDSHAKING test")
	cli._reconnect_wait_s = 0.05
	var hs_entered := await _wait_server_until(srv, func() -> bool:
		return cli.net_state == IsleHarborNetClientScript.STATE_HANDSHAKING and srv.has_held_welcome()
	)
	check(hs_entered, "[P1-1] client reaches STATE_HANDSHAKING with hello(h1) sent and welcome held", cli.net_state)

	cli.refresh_self_appearance(pb2)
	var put2_ok := await _wait_server_until(srv, func() -> bool:
		return srv.blobs.has(h2)
	)
	check(put2_ok and (h2 in srv.put_hashes) and cli.net_state == IsleHarborNetClientScript.STATE_HANDSHAKING, "[P1-1] refresh_self_appearance during STATE_HANDSHAKING executes real PUT /blob/<h2_hash>")

	srv.release_held_welcomes()
	var hs_converged := await _wait_server_until(srv, func() -> bool:
		return cli.is_connected_online() and srv.latest_appearance_hash == h2
	)
	check(hs_converged and (h2 in srv.state_hashes) and srv.blob_404_count == 0, "[P1-1] post-welcome reconciler broadcasts state(h2) and server converges to h2 with 0 404s", {"latest": srv.latest_appearance_hash, "state_hashes": srv.state_hashes, "404": srv.blob_404_count})
	peer_cli.fetch_blob(h2)
	var get2_ok := await _wait_server_until(srv, func() -> bool: return fetched_blobs.has(h2))
	check(get2_ok and srv.blob_404_count == 0, "[P1-1] remote peer GET /blob/<h2_hash> returns 200 OK with valid SHA-256 (0 404s)")

	# Phase D: Un-uploaded offline refresh (empty base) must NOT poison _uploaded_hashes; welcome reconciles PUT + state(h3)
	var saved_base := cli.active_base_url
	cli.active_base_url = ""
	cli.server_base_url = ""
	cli.refresh_self_appearance(pb3)
	var offline_dedup := "%s|%s" % [saved_base, h3]
	check(not cli._uploaded_hashes.has(offline_dedup) and not srv.blobs.has(h3), "[P1-1] offline refresh_self_appearance with empty base never marks _uploaded_hashes")
	cli.active_base_url = saved_base
	cli.server_base_url = saved_base
	cli._handle_welcome({
		"t": "welcome",
		"room_id": "pub-1",
		"display_label": "公共 1 线",
		"is_private": false,
		"resumed": true,
		"self_state": {"zone": "outdoors", "cx": 56.0, "cz": 73.0, "appearance_hash": h2},
	})
	var late_ok := await _wait_server_until(srv, func() -> bool:
		return srv.blobs.has(h3) and srv.latest_appearance_hash == h3
	)
	check(late_ok and (h3 in srv.put_hashes) and (h3 in srv.state_hashes) and srv.blob_404_count == 0, "[P1-1] welcome reconciles previously un-uploaded h3 via real PUT + state(h3) with 0 404s", {"latest": srv.latest_appearance_hash, "404": srv.blob_404_count})

	cli.leave_room_gracefully()
	peer_cli.leave_room_gracefully()
	cli.queue_free()
	peer_cli.queue_free()
	srv.stop()
	await process_frame
