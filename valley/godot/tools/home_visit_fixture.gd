extends "res://tools/isle_harbor_wave2b_multiplayer_check.gd"
const Snapshot = preload("res://scripts/isle/social/isle_home_snapshot.gd")
const Ops = preload("res://scripts/isle/social/isle_home_ops.gd")
const Guest = preload("res://scripts/isle/social/isle_guest_scene.gd")
const GUEST := "hb_1234567890abcdef"


func _run_all() -> void:
	var cat := ValleyCatalogScript.new()
	cat.load_all()
	var base := "user://visit_%d_%d" % [OS.get_process_id(),Time.get_ticks_usec()]
	var k := _boot_ready_kernel("slot_1",base,cat)
	if k != null:
		k.harbor_identity.ensure_identity()
		k.clock.fixed_offset_sec += (12 - int(k.clock.get_datetime().hour)) * 3600
		check(k)
		_free_kernel(k)
	await process_frame
	print("HOME_VISIT %s pass=%d fail=%d" % [get_script().resource_path,_pass,_fail])
	quit(0 if _fail == 0 and _pass > 1 else 1)


func check(_k: IsleKernel) -> void:
	_assert(false,"missing case")


func host(k: IsleKernel, level: String, zone := "outdoors") -> void:
	k.home_visit.mode = "HOST_HOME"
	k.home_visit.host_fp = k.harbor_identity.fp_id
	k.home_visit.ready = true
	k.home_visit.tiers[GUEST] = level
	k.session.hosting_home = true
	k.harbor_net.record_sent_for_test = true
	k.harbor_net.current_room_id = "home-ABCDEFG"
	k.harbor_peers.add_or_update_peer({"fp_id":GUEST,"zone":zone,"cx":0,"cz":0})
