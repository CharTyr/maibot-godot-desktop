extends "res://tools/home_visit_fixture.gd"


func check(k: IsleKernel) -> void:
	_assert(not k.home_visit.start(true).ok and not k.home_visit.start(false,"AAAAAA").ok,"manual only")
	var original := k.tile_map
	var session := k.session
	var packet := Snapshot.pack(k)
	var view := Snapshot.decode(packet.manifest,packet.blobs)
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
