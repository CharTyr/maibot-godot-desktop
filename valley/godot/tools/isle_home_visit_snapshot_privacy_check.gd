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
