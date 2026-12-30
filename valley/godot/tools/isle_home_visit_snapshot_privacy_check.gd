extends "res://tools/home_visit_fixture.gd"


func check(k: IsleKernel) -> void:
	var canary := "私密哨兵_DO_NOT_EXPORT"
	k.villagers.documents.clover = canary
	k.nook_miles.home_pending.bad = {"secret":canary}
	k.home.storage_items.append({"id":canary})
	k.home.fridge_items.append({"id":canary})
	k.mailbox.letters.append({"body":canary})
	k.tile_map.placements.plaza_bulletin.meta = {"locked":true,"contents":{"secret":canary}}
	k.tile_map.landmarks.gen_params["token"] = canary
	var packet := Snapshot.pack(k)
	_assert(not packet.is_empty(),"public projection")
	if packet.is_empty():
		return
	var raw := ""
	for h in packet.blobs:
		var blob: Dictionary = packet.blobs[h]
		var bytes := JSON.stringify(blob).to_utf8_buffer()
		_assert(bytes.size() <= (2047 if h == packet.hash else 24576),"byte cap")
		_assert(k.harbor_net._serialize_blob_matching_hash(h,blob).ok,"hash")
		raw += JSON.stringify(blob)
		if blob.has("data") and blob.has("band"):
			raw += Marshalls.base64_to_raw(blob.data).get_string_from_utf8()
	_assert(not raw.contains(canary) and not raw.contains(k.harbor_identity.priv_pem.left(20)),"no private bytes")
	var unpacked := Snapshot.decode(packet.manifest,packet.blobs)
	_assert(not unpacked.is_empty(),"unpack")
	if not unpacked.is_empty():
		_assert(unpacked.outdoor_world_chunk.plaza_bulletin.meta == {"locked":true},"nested whitelist")
		_assert(Marshalls.base64_to_raw(unpacked.terrain_chunk.ground_b64) == k.tile_map.ground_arr,"RLE round trip")
	_assert(Snapshot.expand([1,10753]).is_empty(),"reject oversized RLE")
	packet.blobs.erase(packet.manifest.assets)
	_assert(Snapshot.decode(packet.manifest,packet.blobs).is_empty(),"missing index")
	k.mailbox.letters.clear()
	k.home.storage_items.clear()
	k.home.fridge_items.clear()
	k.nook_miles.home_pending.clear()
	_check_harbor_gift_projection(k)
	_check_pattern_groups(k)
	_check_snapshot_upload(k)


func _check_harbor_gift_projection(k: IsleKernel) -> void:
	var secret_fp := "hb_gift_secret_0123"
	var secret_name := "密友赠礼人"
	var secret_home := "秘密赠礼岛"
	var gift_meta := {
		"harbor_gift": true,
		"gift_from_fp": secret_fp,
		"gift_from_name": secret_name,
		"gift_from_home": secret_home,
		"sell_price_override": 0,
	}
	var out_pid := "pf_gift_privacy_test"
	k.tile_map.placements[out_pid] = {
		"id": out_pid, "kind": "furniture", "item_id": "furn_wooden_chair",
		"cx": 30, "cz": 45, "w": 1, "h": 1, "rot": 0, "blocking": true, "meta": gift_meta.duplicate(true),
	}
	var in_uid := "rf_gift_privacy_test"
	k.home.rooms.main.items.append({
		"id": "furn_wooden_chair", "uid": in_uid, "x2": -2, "z2": 0, "rot": 0, "meta": gift_meta.duplicate(true),
	})
	var pkt := Snapshot.pack(k)
	_assert(not pkt.is_empty(), "harbor gift snapshot packs cleanly")
	if not pkt.is_empty():
		var dump := ""
		for blob in pkt.blobs.values():
			dump += JSON.stringify(blob)
			if blob.has("data") and blob.has("band"):
				dump += Marshalls.base64_to_raw(blob.data).get_string_from_utf8()
		for leaked in ["harbor_gift", "gift_from_fp", "gift_from_name", "gift_from_home", "sell_price_override", secret_fp, secret_name, secret_home]:
			_assert(not dump.contains(leaked), "harbor gift snapshot strips private field: " + leaked)
		var decoded := Snapshot.decode(pkt.manifest, pkt.blobs)
		_assert(not decoded.is_empty(), "harbor gift snapshot decodes")
		if not decoded.is_empty():
			var out_pub: Dictionary = decoded.outdoor_world_chunk.get(out_pid, {})
			_assert(bool(out_pub.get("meta", {}).get("protected", false)), "outdoor harbor gift derives meta.protected = true", out_pub)
			var in_found := {}
			for it in decoded.interiors_and_shop_chunk.home.rooms.main.items:
				if String(it.get("uid", "")) == in_uid:
					in_found = it
					break
			_assert(bool(in_found.get("meta", {}).get("protected", false)), "indoor harbor gift derives meta.protected = true", in_found)
	k.tile_map.placements.erase(out_pid)
	k.home.rooms.main.items.pop_back()


func _check_pattern_groups(k: IsleKernel) -> void:
	k.designs.reset_fresh()
	var at := 0
	for i in 50:
		var pixels := PackedInt32Array()
		pixels.resize(256)
		pixels[0] = i % 16
		pixels[1] = i / 16
		_assert(k.designs.save_slot("", "s16", "图案%d" % i, pixels).ok, "save pattern")
	for z in range(10,86):
		for x in range(8,104):
			if k.designs.apply_to_ground(k.tile_map,x,z,k.designs.slots[at].id).ok:
				at += 1
			if at == 50:
				break
		if at == 50:
			break
	_assert(at == 50 and k.designs.validate_state().is_empty(), "50 public designs")
	var packet := Snapshot.pack(k)
	_assert(packet.blobs.size() <= 48, "fresh island fits default IP burst, got %d" % packet.blobs.size())
	_assert(packet.assets.patterns.size() == 50, "all referenced designs retained")
	var refs: Dictionary = packet.assets.patterns
	var first: String = refs.values()[0]
	_assert(refs.values().count(first) == 50, "50 small designs share one chunk")
	var decoded := Snapshot.resolve_patterns(refs,packet.blobs)
	_assert(decoded.size() == 50, "group decoded")
	for design in k.designs.slots:
		_assert(decoded.get(design.id) == design, "pattern preserved")
	var bad: Dictionary = packet.blobs.duplicate(true)
	bad[first].patterns.pop_back()
	_assert(Snapshot.resolve_patterns(refs,bad).is_empty(), "incomplete group rejected")
	var one: Dictionary = k.designs.slots[0]
	_assert(Snapshot.resolve_patterns({one.id:first},{first:one}) == {one.id:one}, "legacy singleton")
	var slots := []
	var ids := {}
	var blobs := {}
	for i in 24:
		var id := "large_%d" % i
		slots.append({"id":id,"kind":"p32","name":"中文🌊".repeat(5),"px":"a".repeat(1024),"rev":1,"private":"hidden"})
		ids[id] = {}
	_assert(Snapshot._pack_patterns(blobs,ids,slots) and blobs.size() == 2, "multi-byte names split")
	for blob in blobs.values():
		_assert(JSON.stringify(blob).to_utf8_buffer().size() <= 24576, "pattern byte cap")
		_assert(not JSON.stringify(blob).contains("hidden"), "pattern whitelist")
	_assert(Snapshot.resolve_patterns(ids,blobs).size() == 24, "split group round trip")


class SnapshotClient extends IsleHarborNetClient:
	var remote := {}
	var pages := []

	func _request_missing_blobs(_base: String, page: Array, done: Callable) -> void:
		pages.append(page.size())
		done.call({"ok":true,"missing":page.filter(func(h): return not remote.has(h))})


func _check_snapshot_upload(k: IsleKernel) -> void:
	var net := SnapshotClient.new()
	for code in [404,405]:
		var failure := SnapshotClient._missing_blob_response(HTTPRequest.RESULT_SUCCESS,code,PackedByteArray())
		_assert(not failure.ok and failure.reason == "missing_snapshot_api" and failure.status == code,"unsupported Worker reported")
	var bad := SnapshotClient._missing_blob_response(HTTPRequest.RESULT_SUCCESS,200,'{"ok":true}'.to_utf8_buffer())
	_assert(not bad.ok and bad.reason == "invalid_missing_response","invalid probe cannot confirm upload")
	net.cli_args_override = PackedStringArray(["--harbor-url=http://127.0.0.1:1"])
	k.add_child(net)
	var held := []
	net.mock_blob_put_handler = func(h: String, _raw: PackedByteArray, done: Callable):
		held.append({"hash":h,"done":done})
	var blobs := {}
	for i in 61:
		var blob := {"value":i}
		blobs[JSON.stringify(blob).sha256_text()] = blob
	var results := []
	var deadline := Time.get_ticks_msec() + 45000
	net.upload_snapshot(blobs,deadline,results.append)
	_assert(net.pages == [60,1] and held.size() == 4 and results.is_empty(),"probe all pages before bounded PUTs")
	if held.is_empty():
		net.free()
		return
	var first: Dictionary = held.pop_front()
	first.done.call(false,"http_429",2500)
	net._process(0)
	_assert(held.size() == 3 and net.snapshot_upload_progress().contains("等待配额"),"429 pauses queue")
	net._put_resume_ms = 0
	net._process(0)
	_assert(held.size() == 4 and held.back().hash == first.hash,"resume rejected hash")
	var peak := 0
	while not held.is_empty():
		peak = maxi(peak,held.size())
		var sent: Dictionary = held.pop_front()
		net.remote[sent.hash] = true
		sent.done.call(true,"")
	_assert(results.size() == 1 and results[0].ok and peak == 4 and net.remote.size() == 61,"all ACKs under PUT cap")
	net.upload_snapshot(blobs,deadline,results.append)
	_assert(results.size() == 2 and results[1].ok and held.is_empty(),"reopen rechecks without new writes")
	net.remote.erase(first.hash)
	net.upload_snapshot(blobs,deadline,results.append)
	_assert(held.size() == 1 and held[0].hash == first.hash,"eviction overrides local confirmation")
	if held.size() == 1:
		held.pop_front().done.call(true,"")
	_assert(results.size() == 3 and results[2].ok,"repair evicted part before opening")
	net.remote.clear()
	net.upload_snapshot(blobs,deadline,results.append)
	net.leave_room_gracefully()
	for late in held:
		late.done.call(true,"")
	_assert(results.size() == 3 and held.size() == 4 and net._pending_blob_puts.is_empty() and net.snapshot_upload_progress().is_empty(),"disconnect cancels queue and ignores late ACKs")
	for i in 300:
		net.mark_blob_uploaded_for_test(str(i).sha256_text())
	_assert(net._uploaded_hashes.size() == net.MAX_BLOB_LRU and not net.is_blob_upload_confirmed("0".sha256_text()),"bounded confirmations")
	net.free()
