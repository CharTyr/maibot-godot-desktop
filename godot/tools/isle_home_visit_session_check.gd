extends "res://tools/home_visit_fixture.gd"


func check(k: IsleKernel) -> void:
	_assert(not k.home_visit.start(true).ok and not k.home_visit.start(false,"AAAAAA").ok,"manual only")
	var original := k.tile_map
	var session := k.session
	var packet := Snapshot.pack(k)
	var view := Snapshot.decode(packet.manifest,packet.blobs)
	k.mailbox.append_note({"note_id":"published","text":"新留言","author_fp":GUEST})
	var noted := Snapshot.pack(k)
	var changed := {noted.manifest.interiors_and_shop_chunk:noted.blobs[noted.manifest.interiors_and_shop_chunk]}
	for key in changed[noted.manifest.interiors_and_shop_chunk].parts:
		changed[key] = noted.blobs[key]
	_assert(not Snapshot.decode(noted.manifest,changed,view).is_empty(),"only changed sections required")
	var moved := k.tile_map.placements.plaza_bulletin as Dictionary
	var saved := moved.duplicate(true)
	moved.meta = {"locked":true}
	var locked := Snapshot.pack(k)
	k.tile_map.placements.plaza_bulletin = saved
	k.home_visit.mode = "VISIT_HOME"
	k.harbor_net.current_room_id = "home-ABCDEF"
	k.harbor_net.record_sent_for_test = true
	_assert(k.is_away_from_main_island() and k.is_multiplayer_active() and not k.is_on_harbor(),"separate modes")
	k.harbor_net.send_move(-3,-4,1,2,[],"home:main")
	_assert(k.harbor_net.sent_frames_log.back().cx == -3 and k.harbor_net.last_sent_zone == "home:main","indoor meters")
	_assert(k.home_visit.scene.install(k,view),"hydrate detached session")
	_assert(k.session.is_ephemeral_scene and original.write_fence and k.tile_map != original,"world isolation")
	var stock: Dictionary = k.villagers.cabin.stock
	stock.test_unit = "sold_before_echo"
	k.home_visit.ready = true
	k.home_visit.manifest_hash = packet.hash
	k.home_visit.message({"t":"home_world_patch","patch":{"sold_out":true,"unit_id":"sold_before_echo"}})
	_assert(not stock.has("test_unit"),"sold patch removes unit")
	stock.test_unit = "sold_before_echo"
	stock.test_late = "sold_before_join"
	k.home_visit.message({"t":"home_snapshot","snapshot_manifest_hash":packet.hash,"sold_units":["sold_before_join"]})
	_assert(not stock.has("test_unit") and not stock.has("test_late"),"old snapshot cannot resurrect a sold unit")
	var guest_map := k.tile_map
	var epoch := guest_map.reset_epoch
	var nav := k.tile_nav
	var visit := k.home_visit
	visit._decoded = view
	visit._download = noted.hash
	visit._waiting[noted.hash] = true
	visit._cache = changed
	visit.message({"t":"home_world_patch","patch":{"note":{"note_id":"during","text":"随后","author_fp":GUEST}}})
	visit._blob(noted.hash,noted.manifest)
	_assert(visit.manifest_hash == noted.hash and not visit.scene.needs_bind and guest_map == k.tile_map and k.tile_nav == nav and guest_map.reset_epoch == epoch,"note avoids terrain and navigation reset")
	_assert(k.mailbox.bulletin_notes.map(func(note): return note.note_id) == ["published","during"],"newer note follows root")
	visit._download = locked.hash
	visit._waiting[locked.hash] = true
	visit._cache = locked.blobs.duplicate()
	visit._blob(locked.hash,locked.manifest)
	_assert(visit.manifest_hash == locked.hash and guest_map == k.tile_map and guest_map.reset_epoch == epoch and guest_map.placements.plaza_bulletin.meta.locked,"outdoor changes preserve terrain")
	k.home_visit.ready = false
	_assert(not k.session.commit_op("clover","terraform",func(): return {"ok":true}).ok,"reject guest writes")
	_assert(k.check_and_apply_day_rollover().get("deferred_on_visit",false),"defer day")
	k.home_visit.scene.restore(k)
	k.home_visit.mode = ""
	_assert(k.session == session and k.tile_map == original and not original.write_fence,"restore identity")
	host(k,"default")
	_assert(k.is_multiplayer_active() and not k.is_away_from_main_island(),"host remains on main")
	_assert(not k.session.commit_op("player","terraform",func(): return {"ok":true}).ok,"host construction paused")
	var v := k.home_visit
	_check_host_changes(k)
	v.manifest_hash = "old"
	v._pending_publish = {"hash":"candidate","boxes":{},"npc":{}}
	k.harbor_net.server_error.emit({"action":"home_snapshot","code":"rate_limited","retry_after_ms":5000,"snapshot_manifest_hash":"candidate"})
	_assert(v.manifest_hash == "old" and v._dirty and v._pending_publish.is_empty() and v._publish_after > Time.get_ticks_msec()+4000,"rate limit defers pending publish")
	v._pending_publish = {"hash":"candidate","boxes":{},"npc":{}}
	v._confirm_publish("old",true)
	_assert(v.manifest_hash == "old" and v._pending_publish.is_empty(),"reconnect rebases on room root")
	v._pending_publish = {"hash":"candidate","boxes":{},"npc":{"name":"new"}}
	v._confirm_publish("candidate",true)
	_assert(v.manifest_hash == "candidate" and v.npc_card.name == "new","welcome recovers lost echo")
	_check_return_diary_summaries(k, view)


func _check_return_diary_summaries(k: IsleKernel, view: Dictionary) -> void:
	# 1. Host summary with no guests -> "开门迎客：暂无来客"
	var before_n := k.villagers.life.entries.size()
	k.home_visit.people.clear()
	k.home_visit.facts.clear()
	k.home_visit.finish("结束迎客")
	_assert(k.villagers.life.entries.size() == before_n + 1, "host finish records diary entry")
	var host_sum := String((k.villagers.life.entries.back() as Dictionary).get("summary", ""))
	_assert(host_sum == "开门迎客：暂无来客", "host empty guests diary summary", host_sum)

	# 2. Guest return with empty people (before any peer sync) -> no dangling "，见到"
	k.home_visit.mode = "VISIT_HOME"
	k.home_visit.ready = true
	k.harbor_net.current_room_id = "home-DIARY0"
	_assert(k.home_visit.scene.install(k, view), "install guest view for nameless return diary")
	var visited_name: String = k.tile_map.island_name
	k.home_visit.people.clear()
	k.home_visit.facts.clear()
	var guest_before: int = k.home_visit.scene.original.villagers.life.entries.size()
	k.home_visit.finish("提前返航")
	_assert(k.villagers.life.entries.size() == guest_before + 1, "guest nameless finish records diary entry")
	var empty_sum := String((k.villagers.life.entries.back() as Dictionary).get("summary", ""))
	_assert(empty_sum == "前往" + visited_name + "做客" and not empty_sum.contains("，见到"), "guest nameless return has no dangling '，见到'", empty_sum)

	# 3. Guest return with people and facts -> appends "，见到..." and " · ..."
	k.home_visit.mode = "VISIT_HOME"
	k.home_visit.ready = true
	k.harbor_net.current_room_id = "home-DIARY1"
	_assert(k.home_visit.scene.install(k, view), "install guest view for named return diary")
	k.home_visit.people = {GUEST: "小青"}
	k.home_visit.facts = {"潜海": true}
	k.home_visit.finish("圆满返航")
	var named_sum := String((k.villagers.life.entries.back() as Dictionary).get("summary", ""))
	_assert(named_sum == "前往" + visited_name + "做客，见到小青 · 潜海", "guest named return includes people and facts", named_sum)


class PublishProbe extends IsleHarborNetClient:
	var uploads := []

	func upload_snapshot(blobs: Dictionary, _deadline_ms: int, callback: Callable) -> void:
		uploads.append(blobs)
		callback.call({"ok":true})


func _check_host_changes(k: IsleKernel) -> void:
	var visit := k.home_visit
	var memo: Dictionary = visit._host_snapshot
	var base := Snapshot.update_packet(k,memo)
	visit.manifest_hash = base.hash
	visit.npc_card = base.assets.people.starter_uchi
	var paid := k.session.commit_op("player","private_balance",func():
		k.wallet.add_miles(1)
		return {"ok":true})
	_assert(paid.ok,"private balance committed",paid.get("reason",""))
	_assert(not visit._dirty,"private transaction never requests publication")
	var original := k.harbor_net
	var net := PublishProbe.new()
	net.current_room_id = original.current_room_id
	net.record_sent_for_test = true
	k._harbor_net = net
	visit._publish(false)
	_assert(is_same(base,memo.packet) and net.uploads.is_empty() and net.sent_frames_log.is_empty() and visit._pending_publish.is_empty(),"private transaction reuses packet without upload")
	visit._defer_publish()
	visit._publish_after = 1
	visit._publish(false)
	_assert(net.uploads.size() == 1 and net.uploads[0] == base.blobs and visit._pending_publish.get("hash") == base.hash,"lost echo reasserts unchanged root and dependencies")
	_assert(net.sent_frames_log.size() == 1 and net.sent_frames_log[0].get("snapshot_manifest_hash") == base.hash,"exactly one root announcement")
	visit._confirm_publish(base.hash,false)
	_assert(visit._pending_publish.is_empty() and visit._publish_after == 0 and not visit._dirty,"echo clears retry state")
	k._harbor_net = original
	net.free()
	var board: Dictionary = k.tile_map.placements.plaza_bulletin
	var metadata: Dictionary = board.get("meta",{})
	board.meta = metadata.duplicate()
	board.meta.private_text = "hidden"
	_assert(is_same(base,Snapshot.update_packet(k,memo)),"unpublished nested metadata ignored")
	k.mailbox.append_note({"note_id":"only_inside","text":"公告","author_fp":GUEST})
	var noted := Snapshot.update_packet(k,memo)
	_assert(noted.hash != base.hash and noted.manifest.interiors_and_shop_chunk != base.manifest.interiors_and_shop_chunk,"bulletin changes its section")
	for section in ["terrain_chunk","outdoor_world_chunk","assets"]:
		_assert(noted.manifest[section] == base.manifest[section],"unchanged section hash " + section)
	_assert(is_same(noted.assets,base.assets) and is_same(noted.blobs[base.manifest.terrain_chunk],base.blobs[base.manifest.terrain_chunk]),"assets and RLE chunks retained")
	var before: Dictionary = memo.bands.duplicate()
	board.meta.locked = not board.meta.get("locked",false)
	var changed := Snapshot.update_packet(k,memo)
	for i in 6:
		_assert(is_same(before[i],memo.bands[i]) == (i != int(board.cz)/16),"only changed placement band encoded")
	var decoded := Snapshot.decode(changed.manifest,changed.blobs)
	_assert(decoded.outdoor_world_chunk.plaza_bulletin.meta.locked == board.meta.locked and not decoded.outdoor_world_chunk.plaza_bulletin.meta.has("private_text"),"incremental packet preserves whitelist")
	board.meta = metadata
	var name := k.tile_map.island_name
	k.tile_map.island_name = "改名"
	var renamed := Snapshot.update_packet(k,memo)
	_assert(renamed.manifest.terrain_chunk != base.manifest.terrain_chunk and renamed.manifest.outdoor_world_chunk == base.manifest.outdoor_world_chunk,"rename refreshes terrain and placement revert is exact")
	k.tile_map.island_name = name
