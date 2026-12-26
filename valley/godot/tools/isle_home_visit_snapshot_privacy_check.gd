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
	_check_pattern_groups(k)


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
