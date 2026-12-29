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
		# Pin fixture clock to deterministic 12:00 noon of the booted game-day so running between
		# 00:00-04:59 local wall clock never shifts across the 05:00 rollover boundary!
		var dk: int = k.clock.get_current_day_key()
		var noon_local_sec: int = dk * IsleClock.SEC_PER_DAY + IsleClock.ROLLOVER_SEC_OF_DAY + 7 * 3600
		k.clock.fixed_offset_sec = 0
		k.clock.sim_now_utc_override = noon_local_sec - k.clock.timezone_offset_sec
		var eff_utc: int = k.clock.get_effective_utc_sec()
		k.clock.last_day_key = dk
		k.clock.high_water_day_key = dk
		k.clock.last_seen_local_sec = noon_local_sec
		k.clock.last_observed_utc_sec = eff_utc
		k.clock.high_water_utc_sec = eff_utc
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
