extends SceneTree
## P2 Bounded Stateful Model Checking & Shrinking Property Suite (MaiValley).
## Runs deterministic multi-seed interleaved action sequences with automatic
## minimal-trace shrinking directly against real production classes:
##   1. Control Preemption, Leases & MaiBot Companion Revocation
##      (ValleyResidentGateway, IsleMaiBotCompanion, IsleMaiBotClient)
##   2. Multi-Resident Shared Storage/Fridge & Player Commerce Conservation
##      (IsleHomesteadStorage, IslePlayerCommerce, IsleHome, IslePockets,
##       IsleContentDB, IsleResidentsStore)
##   3. 1m Voxel Masonry Undo/Redo Conservation + Home Visit Permissions
##      (IsleVoxelBlocks, IsleTileMap, IsleIslandGen, IsleHomeOps)

const ValleyResidentGatewayScript = preload("res://scripts/valley_resident_gateway.gd")
const IsleMaiBotCompanionScript = preload("res://scripts/isle/agents/isle_maibot_companion.gd")
const IsleMaiBotClientScript = preload("res://scripts/isle/agents/isle_maibot_client.gd")
const IsleHomesteadStorageScript = preload("res://scripts/isle/facilities/isle_homestead_storage.gd")
const IslePlayerCommerceScript = preload("res://scripts/isle/facilities/isle_player_commerce.gd")
const IsleHomeScript = preload("res://scripts/isle/facilities/isle_home.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleResidentsStoreScript = preload("res://scripts/isle/core/isle_residents_store.gd")
const IsleVoxelBlocksScript = preload("res://scripts/isle/world/isle_voxel_blocks.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleIslandGenScript = preload("res://scripts/isle/world/isle_island_gen.gd")
const IsleHomeOpsScript = preload("res://scripts/isle/social/isle_home_ops.gd")
const IsleFoodEcologyScript = preload("res://scripts/isle/activities/isle_food_ecology.gd")
const IsleAgentNavigationScript = preload("res://scripts/isle/agents/isle_agent_navigation.gd")
const IsleTileNavScript = preload("res://scripts/isle/world/isle_tile_nav.gd")
const ValleyResidentActorScript = preload("res://scripts/valley_resident_actor.gd")
const IsleWeatherScript = preload("res://scripts/isle/world/isle_weather.gd")


class MinimalWorldPropsMock extends RefCounted:
	var npcs: Dictionary = {}

	func get_npc_actor(cid: String) -> Node3D:
		return npcs.get(cid, null) as Node3D


class MinimalNavKernelMock extends Node:
	var tile_map: IsleTileMapScript = null
	var tile_nav: IsleTileNavScript = null
	var player_actor: Node3D = null
	var world_props: MinimalWorldPropsMock = null
	var resident_ids: Array[String] = ["clover", "starter_uchi", "res_000001"]

	func list_resident_ids() -> Array:
		return resident_ids.duplicate()

	func _active_outdoor_map():
		return tile_map

	func _active_outdoor_nav():
		return tile_nav

	func _is_resident_indoors(_cid: String) -> bool:
		return false


class ModelGateway extends "res://scripts/valley_resident_gateway.gd":
	var model_control_gen: Dictionary = {"clover": 1, "starter_uchi": 1}

	func _get_resident_control_gen(cid_l: String) -> int:
		return int(model_control_gen.get(cid_l, 0))

	func reset_for_slot_change(new_slot: String = "") -> void:
		super.reset_for_slot_change(new_slot)
		model_control_gen = {"clover": 1, "starter_uchi": 1}


class MinimalVisitHost extends RefCounted:
	const HOST := "host"
	const VISIT := "visit"
	var mode: String = "visit"
	var ready: bool = true
	var tier: String = "default"
	var k: Object = null


class MinimalKernelAdapter extends RefCounted:
	var tile_map: IsleTileMapScript = null
	var home: IsleHomeScript = null
	var db: IsleContentDBScript = null


var _passed: int = 0
var _failed: int = 0
var _failures: Array[String] = []
var _model_stats: Dictionary = {}
var _start_msec: int = 0


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_passed += 1
	else:
		_failed += 1
		var msg := ("%s -- %s" % [label, detail]) if not detail.is_empty() else label
		_failures.append(msg)
		printerr("[FAIL] %s" % msg)


## Deterministic prefix-halving + single-step elimination shrinker.
## Given an action array `ops` and a predicate `fails_fn(candidate) -> bool`,
## returns a minimal reproducing action trace.
func _shrink_trace(ops: Array, fails_fn: Callable) -> Array:
	var best := ops.duplicate(true)
	if not bool(fails_fn.call(best)):
		return best
	var changed := true
	while changed and best.size() > 1:
		changed = false
		var half := maxi(1, int(best.size() / 2))
		if half < best.size():
			var head := best.slice(0, half)
			if bool(fails_fn.call(head)):
				best = head
				changed = true
				continue
		for i in range(best.size() - 1, -1, -1):
			if best.size() <= 1:
				break
			var cand := best.slice(0, i)
			if i + 1 < best.size():
				cand.append_array(best.slice(i + 1))
			if bool(fails_fn.call(cand)):
				best = cand
				changed = true
				break
	return best


func _init() -> void:
	_start_msec = Time.get_ticks_msec()
	call_deferred("_run_all")


func _run_all() -> void:
	print("=== P2 Bounded Stateful Model Checking (MaiValley GDScript) ===")
	_test_shrinker_sanity()
	_run_model_1_gateway_and_maibot()
	_run_model_2_storage_fridge_commerce()
	_run_model_3a_voxel_masonry_undo_redo()
	_run_model_3b_home_visit_permissions()
	_run_model_4_multi_agent_nav_bubbles_weather()

	var elapsed_ms := Time.get_ticks_msec() - _start_msec
	print("--- Model Checking Stats ---")
	for mk in _model_stats.keys():
		print("  %s: %s" % [String(mk), String(_model_stats[mk])])
	print("RESULT: passed=%d failed=%d elapsed_ms=%d" % [_passed, _failed, elapsed_ms])
	if _failed > 0:
		for f_msg in _failures:
			printerr("  FAILURE: %s" % f_msg)
	quit(0 if _failed == 0 else 1)


func _test_shrinker_sanity() -> void:
	var ops: Array = ["a", "b", "trigger_x", "c", "trigger_y", "d"]
	var shrunk := _shrink_trace(ops, func(cand: Array) -> bool:
		var ix := cand.find("trigger_x")
		var iy := cand.find("trigger_y")
		return ix >= 0 and iy > ix
	)
	_check(
		shrunk.size() == 2 and String(shrunk[0]) == "trigger_x" and String(shrunk[1]) == "trigger_y",
		"shrinker_produces_minimal_2_step_trace",
		str(shrunk)
	)


# ==============================================================================
# MODEL 1: Control Preemption, Leases & MaiBot Companion Revocation
# ==============================================================================
const M1_RESIDENTS: Array[String] = ["clover", "starter_uchi"]
const M1_TINY_PNG_B64 := "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="


func _m1_replay(ops: Array, collect_detail: bool) -> Dictionary:
	var gw := ModelGateway.new()
	gw.setup(null, null, null, 19780, false)
	var comp := IsleMaiBotCompanionScript.new()
	comp.setup(null)
	comp.async_desktop_caps_enabled = false
	comp.platform_caps_override = {
		"screen_capture_supported": true,
		"applications_supported": true,
		"screen_capture_note": "",
		"applications_note": "",
	}
	comp.screens_override = [{"index": 0, "primary": true, "label": "主屏", "detail": "1920x1080"}]
	comp.selected_bot_id = IsleMaiBotClientScript.generate_uuid_n()
	comp.capture_provider = func(_idx: int) -> Dictionary:
		return {"result": {"base64": M1_TINY_PNG_B64, "width": 1, "height": 1, "captured_at": "2027-01-01T00:00:00Z"}}
	comp.applications_provider = func() -> Dictionary:
		return {"result": {"items": [{"name": "Editor", "title": "main.gd"}]}}

	var now_ms: int = 10_000
	var agent_tokens: Dictionary = {} # cid -> String
	var comp_tokens: Dictionary = {} # cid -> String
	var issued_tokens: Array[String] = []
	var agent_ctxs: Dictionary = {} # cid -> Dictionary
	var comp_ctxs: Dictionary = {} # cid -> Dictionary
	var agent_prev_gen: Dictionary = {"clover": 0, "starter_uchi": 0}
	var comp_prev_gen: Dictionary = {"clover": 0, "starter_uchi": 0}
	var expected_perms: Dictionary = {
		"clover": {"allow_observe": true, "allow_game_actions": false, "proactive_enabled": true},
		"starter_uchi": {"allow_observe": true, "allow_game_actions": false, "proactive_enabled": true},
	}
	var player_held: Dictionary = {"clover": false, "starter_uchi": false}
	var slot_idx: int = 1
	var stale_agent_ctxs: Array[Dictionary] = []
	var stale_comp_ctxs: Array[Dictionary] = []
	var violations: Array[String] = []

	for step_i in range(ops.size()):
		var op: Dictionary = ops[step_i] as Dictionary
		var kind := String(op.get("k", ""))
		var cid := String(op.get("cid", "clover"))
		var b_val := bool(op.get("b", false))
		var i_val := int(op.get("i", 0))

		match kind:
			"issue_agent":
				var r := gw.issue_credential(cid)
				if not bool(r.get("ok", false)):
					violations.append("step %d issue_agent failed: %s" % [step_i, str(r)])
				else:
					var tok := String(r["token"])
					agent_tokens[cid] = tok
					issued_tokens.append(tok)
					if agent_ctxs.has(cid):
						stale_agent_ctxs.append((agent_ctxs[cid] as Dictionary).duplicate(true))
						agent_ctxs.erase(cid)
			"issue_comp":
				var r_c := gw.issue_companion_credential(cid)
				if not bool(r_c.get("ok", false)):
					violations.append("step %d issue_comp failed: %s" % [step_i, str(r_c)])
				else:
					var ctok := String(r_c["token"])
					comp_tokens[cid] = ctok
					issued_tokens.append(ctok)
					if comp_ctxs.has(cid):
						stale_comp_ctxs.append((comp_ctxs[cid] as Dictionary).duplicate(true))
						comp_ctxs.erase(cid)
			"set_perms":
				var allow_obs := bool(op.get("obs", true))
				var allow_act := bool(op.get("act", false))
				var allow_pro := bool(op.get("pro", true))
				expected_perms[cid] = {
					"allow_observe": allow_obs,
					"allow_game_actions": allow_act,
					"proactive_enabled": allow_pro,
				}
				gw.set_companion_permissions(cid, expected_perms[cid] as Dictionary)
			"auth_agent":
				if agent_tokens.has(cid):
					var ctx := {"id": 100 + step_i}
					var ar := gw.dispatch_in_process(ctx, "session.authenticate", {
						"token": String(agent_tokens[cid]),
						"char_id": cid,
						"acquire_lease": true,
						"takeover": b_val,
						"lease_ttl_ms": i_val,
					}, now_ms)
					if bool(ar.get("ok", false)):
						agent_ctxs[cid] = ctx
			"auth_comp":
				if comp_tokens.has(cid):
					var cctx := {"id": 500 + step_i}
					var cr := gw.dispatch_in_process(cctx, "session.authenticate", {
						"token": String(comp_tokens[cid]),
						"char_id": cid,
						"acquire_lease": b_val,
						"takeover": false,
						"client_kind": "maibot_companion",
						"lease_ttl_ms": i_val,
					}, now_ms)
					if bool(cr.get("ok", false)):
						if b_val:
							var ret_ttl := int(cr.get("lease_ttl_ms", 0))
							if ret_ttl > gw.MAX_COMPANION_LEASE_TTL_MS or ret_ttl < gw.MIN_LEASE_TTL_MS:
								violations.append("step %d companion lease_ttl_ms out of bounds: %d" % [step_i, ret_ttl])
						comp_ctxs[cid] = cctx
					else:
						var ep := expected_perms[cid] as Dictionary
						if b_val and (not bool(ep["allow_observe"]) or not bool(ep["allow_game_actions"])):
							if not (String(cr.get("reason", "")) in ["companion_observe_not_authorized", "companion_action_not_authorized"]):
								violations.append("step %d companion auth bad reason: %s" % [step_i, str(cr)])
			"set_player_prio":
				gw.set_player_priority(cid, b_val, "model_check")
				player_held[cid] = b_val
			"handoff":
				var prev_o := String(op.get("prev", "agent"))
				var new_o := String(op.get("new", "player"))
				var next_cg := int(gw.model_control_gen.get(cid, 1)) + 1
				gw.model_control_gen[cid] = next_cg
				gw.on_resident_control_changed(cid, prev_o, new_o, next_cg)
			"rpc_stale_cgen":
				if agent_ctxs.has(cid) and gw.is_agent_online(cid, now_ms):
					var cur_cg := int(gw.model_control_gen.get(cid, 1))
					var sr := gw.dispatch_in_process(agent_ctxs[cid] as Dictionary, "action.cancel", {
						"control_gen": maxi(0, cur_cg - 1),
					}, now_ms)
					if bool(sr.get("ok", false)):
						violations.append("step %d stale control_gen accepted: %s" % [step_i, str(sr)])
			"rpc_cancel_player_prio":
				if bool(player_held[cid]) and agent_ctxs.has(cid) and gw.is_agent_online(cid, now_ms):
					var cur_cg2 := int(gw.model_control_gen.get(cid, 1))
					var pr := gw.dispatch_in_process(agent_ctxs[cid] as Dictionary, "action.cancel", {
						"control_gen": cur_cg2,
					}, now_ms)
					if bool(pr.get("ok", false)) and String(pr.get("reason", "")) != "preempted_by_player":
						violations.append("step %d action.cancel bypassed player priority: %s" % [step_i, str(pr)])
			"tick_leases":
				now_ms += i_val
				gw.tick_leases(now_ms)
			"revoke_comp":
				var before_cg := gw.get_companion_credential_gen(cid)
				var rc := gw.revoke_companion_credential(cid, "model_revoke")
				var after_cg := gw.get_companion_credential_gen(cid)
				if not bool(rc.get("ok", false)) or after_cg <= before_cg:
					violations.append("step %d revoke_comp did not bump gen: %d -> %d" % [step_i, before_cg, after_cg])
				if gw.has_companion_credential(cid):
					violations.append("step %d revoke_comp left credential hash" % step_i)
				if comp_ctxs.has(cid):
					stale_comp_ctxs.append((comp_ctxs[cid] as Dictionary).duplicate(true))
					comp_ctxs.erase(cid)
				comp_tokens.erase(cid)
			"revoke_agent":
				var before_ag := gw.get_credential_gen(cid)
				var ra := gw.revoke_resident(cid, "model_revoke")
				var after_ag := gw.get_credential_gen(cid)
				if not bool(ra.get("ok", false)) or after_ag <= before_ag:
					violations.append("step %d revoke_agent did not bump gen: %d -> %d" % [step_i, before_ag, after_ag])
				if gw.has_credential(cid):
					violations.append("step %d revoke_agent left credential hash" % step_i)
				if agent_ctxs.has(cid):
					stale_agent_ctxs.append((agent_ctxs[cid] as Dictionary).duplicate(true))
					agent_ctxs.erase(cid)
				agent_tokens.erase(cid)
			"bump_epoch":
				var ep_before := gw.get_world_epoch()
				var ep_after := gw.bump_world_epoch()
				if ep_after != ep_before + 1:
					violations.append("step %d bump_world_epoch non-monotonic: %d -> %d" % [step_i, ep_before, ep_after])
			"reset_slot":
				slot_idx += 1
				gw.reset_for_slot_change("model_slot_%d" % slot_idx)
				agent_tokens.clear()
				comp_tokens.clear()
				agent_ctxs.clear()
				comp_ctxs.clear()
				stale_agent_ctxs.clear()
				stale_comp_ctxs.clear()
				agent_prev_gen = {"clover": 0, "starter_uchi": 0}
				comp_prev_gen = {"clover": 0, "starter_uchi": 0}
				expected_perms = {
					"clover": {"allow_observe": true, "allow_game_actions": false, "proactive_enabled": true},
					"starter_uchi": {"allow_observe": true, "allow_game_actions": false, "proactive_enabled": true},
				}
				player_held = {"clover": false, "starter_uchi": false}
				# Strict slot isolation invariants
				if gw.has_any_credentials():
					violations.append("step %d reset_for_slot_change kept credentials" % step_i)
				if gw.get_world_epoch() != 1:
					violations.append("step %d reset_for_slot_change kept epoch=%d" % [step_i, gw.get_world_epoch()])
				for rc_id in M1_RESIDENTS:
					if gw.is_agent_online(rc_id, now_ms):
						violations.append("step %d reset_for_slot_change kept lease on %s" % [step_i, rc_id])
					if gw._get_resident_handoff_gen(rc_id) != 0:
						violations.append("step %d reset_for_slot_change leaked _handoff_control_gen=%d on %s" % [step_i, gw._get_resident_handoff_gen(rc_id), rc_id])
			"comp_screen":
				comp.set_desktop_screen_read(b_val)
				if not b_val:
					if comp.is_screen_read_authorized_for_active_target():
						violations.append("step %d screen read stayed authorized after false" % step_i)
					var pend_s := comp.get_pending_desktop_confirm()
					if String(pend_s.get("kind", "")) == "screen":
						violations.append("step %d screen confirm survived disable" % step_i)
			"comp_apps":
				comp.set_desktop_app_read(b_val)
				if not b_val:
					if comp.is_app_read_authorized_for_active_target():
						violations.append("step %d app read stayed authorized after false" % step_i)
					var pend_a := comp.get_pending_desktop_confirm()
					if String(pend_a.get("kind", "")) == "apps":
						violations.append("step %d apps confirm survived disable" % step_i)
			"comp_confirm_toggle":
				comp.set_confirm_before_desktop_send(b_val)
			"comp_queue_screen_confirm":
				comp.set_desktop_screen_read(true)
				comp.set_confirm_before_desktop_send(true)
				comp.client.state = IsleMaiBotClientScript.ConnState.READY
				comp.client._ws_stage = "ready"
				comp._finish_remote_screen_capture("cmd_%d" % step_i, {
					"ok": true,
					"png": Marshalls.base64_to_raw(M1_TINY_PNG_B64),
					"base64": M1_TINY_PNG_B64,
					"captured_at": "2027-01-01T00:00:00Z",
					"width": 1,
					"height": 1,
					"screen_index": 0,
					"screen_label": "主屏",
					"ack_result": {"base64": M1_TINY_PNG_B64, "width": 1, "height": 1},
				})
			"comp_tick":
				comp.tick(float(i_val))
			"comp_revoke_all":
				comp.revoke_all_desktop_permissions()
				if comp.is_screen_read_authorized_for_active_target():
					violations.append("step %d revoke_all left screen authorized" % step_i)
				if comp.is_app_read_authorized_for_active_target():
					violations.append("step %d revoke_all left app authorized" % step_i)
				if comp.has_pending_desktop_confirm():
					violations.append("step %d revoke_all left pending desktop confirm" % step_i)

		# Global invariants checked after EVERY single transition!
		for chk_cid in M1_RESIDENTS:
			var online_a := gw.is_agent_online(chk_cid, now_ms)
			var status_a := gw.get_lease_status(chk_cid, now_ms)
			if online_a != bool(status_a.get("online", false)):
				violations.append("step %d online/status mismatch on %s" % [step_i, chk_cid])
			var cur_ag := gw.get_credential_gen(chk_cid)
			var cur_cg := gw.get_companion_credential_gen(chk_cid)
			if cur_ag < int(agent_prev_gen[chk_cid]):
				violations.append("step %d agent credential_gen regressed on %s" % [step_i, chk_cid])
			if cur_cg < int(comp_prev_gen[chk_cid]):
				violations.append("step %d companion credential_gen regressed on %s" % [step_i, chk_cid])
			agent_prev_gen[chk_cid] = cur_ag
			comp_prev_gen[chk_cid] = cur_cg

			var ep_chk := expected_perms[chk_cid] as Dictionary
			if gw.is_companion_observe_allowed(chk_cid) != bool(ep_chk["allow_observe"]):
				violations.append("step %d observe permission drift on %s" % [step_i, chk_cid])
			if gw.is_companion_action_allowed(chk_cid) != bool(ep_chk["allow_game_actions"]):
				violations.append("step %d action permission drift on %s" % [step_i, chk_cid])

			if gw._leases.has(chk_cid):
				var ld := gw._leases[chk_cid] as Dictionary
				var l_scope := String(ld.get("credential_scope", "agent"))
				var l_kind := String(ld.get("client_kind", "agent"))
				if l_kind == "maibot_companion":
					if int(ld.get("ttl_ms", 0)) > gw.MAX_COMPANION_LEASE_TTL_MS:
						violations.append("step %d active companion lease ttl_ms > 30000" % step_i)
					if int(status_a.get("remaining_ms", 0)) > gw.MAX_COMPANION_LEASE_TTL_MS:
						violations.append("step %d active companion lease remaining_ms > 30000" % step_i)
					if not bool(ep_chk["allow_observe"]) or not bool(ep_chk["allow_game_actions"]):
						violations.append("step %d active companion lease without permissions on %s" % [step_i, chk_cid])
				if l_scope == "companion" and not gw.has_companion_credential(chk_cid):
					violations.append("step %d companion lease survived revoked credential on %s" % [step_i, chk_cid])
				if l_scope == "agent" and not gw.has_credential(chk_cid):
					violations.append("step %d agent lease survived revoked credential on %s" % [step_i, chk_cid])
			if bool(player_held[chk_cid]) and gw._get_resident_control_owner(chk_cid) != "player":
				violations.append("step %d player priority overridden on %s" % [step_i, chk_cid])

		# Check a bounded sample of stale contexts are still rejected
		if not stale_agent_ctxs.is_empty():
			var sc_a := (stale_agent_ctxs.back() as Dictionary).duplicate(true)
			var sr_a := gw.dispatch_in_process(sc_a, "events.read", {}, now_ms)
			if not sr_a.has("_rpc_error"):
				violations.append("step %d stale agent context succeeded: %s" % [step_i, str(sr_a)])
		if not stale_comp_ctxs.is_empty():
			var sc_c := (stale_comp_ctxs.back() as Dictionary).duplicate(true)
			var sr_c := gw.dispatch_in_process(sc_c, "events.read", {}, now_ms)
			if not sr_c.has("_rpc_error"):
				violations.append("step %d stale companion context succeeded: %s" % [step_i, str(sr_c)])

		# Verify export_state never leaks any plaintext issued token
		if step_i % 5 == 0 or step_i == ops.size() - 1:
			var exp_json := JSON.stringify(gw.export_state())
			for tok_s in issued_tokens:
				if exp_json.contains(tok_s):
					violations.append("step %d export_state leaked plaintext token!" % step_i)
					break

		if not violations.is_empty() and not collect_detail:
			break

	comp.shutdown()
	comp.free()
	gw.free()
	return {"ok": violations.is_empty(), "violations": violations}


func _run_model_1_gateway_and_maibot() -> void:
	var seq_count: int = 220
	var total_steps: int = 0
	var failed_seeds: int = 0
	var first_minimal: String = ""
	var kinds: Array[String] = [
		"issue_agent", "issue_comp", "set_perms", "auth_agent", "auth_comp",
		"set_player_prio", "handoff", "rpc_stale_cgen", "rpc_cancel_player_prio",
		"tick_leases", "revoke_comp", "revoke_agent", "bump_epoch", "reset_slot",
		"comp_screen", "comp_apps", "comp_confirm_toggle", "comp_queue_screen_confirm",
		"comp_tick", "comp_revoke_all",
	]

	for seed_i in range(seq_count):
		var rng := RandomNumberGenerator.new()
		rng.seed = 0x110000 + seed_i * 7919
		var length := rng.randi_range(16, 28)
		var ops: Array = []
		for _s in range(length):
			var k := kinds[rng.randi_range(0, kinds.size() - 1)]
			var cid := M1_RESIDENTS[rng.randi_range(0, 1)]
			ops.append({
				"k": k,
				"cid": cid,
				"b": rng.randi_range(0, 1) == 1,
				"i": rng.randi_range(100, 90000) if k in ["auth_agent", "auth_comp", "tick_leases"] else rng.randi_range(1, 25),
				"obs": rng.randi_range(0, 3) != 0,
				"act": rng.randi_range(0, 1) == 1,
				"pro": rng.randi_range(0, 1) == 1,
				"prev": "agent" if rng.randi_range(0, 1) == 0 else "player",
				"new": "player" if rng.randi_range(0, 1) == 0 else "autonomy",
			})
		total_steps += ops.size()
		var res := _m1_replay(ops, false)
		if not bool(res["ok"]):
			failed_seeds += 1
			if first_minimal.is_empty():
				var shrunk := _shrink_trace(ops, func(c: Array) -> bool: return not bool(_m1_replay(c, false)["ok"]))
				var det := _m1_replay(shrunk, true)
				first_minimal = "seed=%d shrunk_len=%d/%d trace=%s violation=%s" % [
					seed_i, shrunk.size(), ops.size(), JSON.stringify(shrunk), String((det["violations"] as Array)[0])
				]
				break

	_model_stats["model_1_gateway_maibot"] = "sequences=%d steps=%d failed=%d" % [seq_count, total_steps, failed_seeds]
	_check(failed_seeds == 0, "model_1_gateway_leases_and_maibot_invariants", first_minimal)

	# Regression check for discovered bug: Slot 1 handoff must not leak _handoff_control_gen into Slot 2!
	var gw_reg := ModelGateway.new()
	gw_reg.setup(null, null, null, 19780, false)
	gw_reg.on_resident_control_changed("starter_uchi", "agent", "player", 2)
	gw_reg.reset_for_slot_change("model_slot_clean")
	var tok_r := String(gw_reg.issue_credential("starter_uchi")["token"])
	var ctx_r := {"id": 9001}
	var auth_r := gw_reg.dispatch_in_process(ctx_r, "session.authenticate", {"token": tok_r, "char_id": "starter_uchi", "acquire_lease": true}, 1000)
	var cancel_r := gw_reg.dispatch_in_process(ctx_r, "action.cancel", {}, 1100)
	_check(
		gw_reg._get_resident_handoff_gen("starter_uchi") == 0
		and bool(auth_r.get("ok", false))
		and bool(cancel_r.get("ok", false)),
		"model_1_regression_reset_for_slot_change_clears_handoff_gen",
		"hgen=%d auth=%s cancel=%s" % [gw_reg._get_resident_handoff_gen("starter_uchi"), str(auth_r), str(cancel_r)]
	)
	gw_reg.free()


# ==============================================================================
# MODEL 2: Multi-Resident Shared Storage/Fridge & Player Commerce Conservation
# ==============================================================================
const M2_RESIDENTS: Array[String] = ["clover", "starter_uchi", "res_000001"]
const M2_ITEMS_FOOD: Array[String] = ["fruit_apple", "fruit_pear", "fruit_peach"]
const M2_ITEMS_MAT: Array[String] = ["wood_normal", "stone", "clay", "iron_nugget"]
const M2_FORBIDDEN_LIST_ITEMS: Array[String] = [
	"tool_flimsy_axe", "nook_miles_ticket", "harbor_pass",
	"bells_bag_1000", "camp_tent_kit", "balloon_present",
	"tailor_kit", "diy_recipe_card", "wetsuit_leaf",
]


func _m2_inventory_totals(pockets_list: Array, homes: Array) -> Dictionary:
	var counts: Dictionary = {}
	var gift_counts: Dictionary = {}
	for pk_v in pockets_list:
		var pk := pk_v as IslePocketsScript
		for s_v in pk.slots:
			var sd := s_v as Dictionary
			if sd.is_empty():
				continue
			var iid := String(sd.get("id", ""))
			var q := int(sd.get("qty", 0))
			counts[iid] = int(counts.get(iid, 0)) + q
			if IslePocketsScript.is_harbor_gift_slot(sd):
				gift_counts[iid] = int(gift_counts.get(iid, 0)) + q
	for h_v in homes:
		var h := h_v as IsleHomeScript
		for arr in [h.storage_items, h.fridge_items, h.migration_overflow]:
			for sd_v in arr:
				var sd := sd_v as Dictionary
				if sd.is_empty():
					continue
				var iid := String(sd.get("id", ""))
				var q := int(sd.get("qty", 0))
				counts[iid] = int(counts.get(iid, 0)) + q
				if IslePocketsScript.is_harbor_gift_slot(sd):
					gift_counts[iid] = int(gift_counts.get(iid, 0)) + q
	return {"counts": counts, "gifts": gift_counts}


func _m2_dict_eq(a: Dictionary, b: Dictionary) -> bool:
	if a.size() != b.size():
		return false
	for k in a.keys():
		if int(a[k]) != int(b.get(k, -999999)):
			return false
	return true


func _m2_replay(ops: Array, db: IsleContentDBScript, rstore: IsleResidentsStoreScript) -> Dictionary:
	var pockets_list: Array = []
	for _r in range(M2_RESIDENTS.size()):
		var pk := IslePocketsScript.new()
		pk.setup(db, 20)
		pockets_list.append(pk)
	var h0 := IsleHomeScript.new()
	h0.bind_content_db(db)
	h0.stage = 2
	h0.bound_home_id = "home_clover"
	var h1 := IsleHomeScript.new()
	h1.bind_content_db(db)
	h1.stage = 2
	h1.bound_home_id = "home_partner_cabin"
	var homes: Array = [h0, h1]

	# Seed initial realistic stocks (including harbor_gift 0 G apples!)
	(pockets_list[0] as IslePocketsScript).add_item("fruit_apple", 4, -1, "", {})
	(pockets_list[0] as IslePocketsScript).add_item("wood_normal", 6, -1, "", {})
	(pockets_list[0] as IslePocketsScript).add_item("stone", 4, -1, "", {})
	(pockets_list[1] as IslePocketsScript).add_item("fruit_pear", 3, -1, "", {})
	(pockets_list[1] as IslePocketsScript).add_item("clay", 5, -1, "", {})
	(pockets_list[1] as IslePocketsScript).add_item("fruit_apple", 2, -1, "", {"harbor_gift": true, "sell_price_override": 0, "gift_from_fp": "hb_peer_a"})
	(pockets_list[2] as IslePocketsScript).add_item("fruit_peach", 3, -1, "", {})
	(pockets_list[2] as IslePocketsScript).add_item("iron_nugget", 3, -1, "", {})
	(pockets_list[2] as IslePocketsScript).add_item("furn_wooden_table", 1, -1, "", {})

	var baseline := _m2_inventory_totals(pockets_list, homes)
	var saved_snapshots: Array[Dictionary] = [] # [{entry, is_fridge, expected_fp}]
	var violations: Array[String] = []

	for step_i in range(ops.size()):
		var op: Dictionary = ops[step_i] as Dictionary
		var kind := String(op.get("k", ""))
		var ri := int(op.get("ri", 0)) % M2_RESIDENTS.size()
		var hi := int(op.get("hi", 0)) % homes.size()
		var si := int(op.get("si", 0))
		var qty := maxi(1, int(op.get("q", 1)))
		var is_fr := bool(op.get("fr", false))
		var pk := pockets_list[ri] as IslePocketsScript
		var dep_cid := M2_RESIDENTS[ri]
		var target_h := homes[hi] as IsleHomeScript

		match kind:
			"deposit_storage":
				IsleHomesteadStorageScript.deposit_to_shared_storage(si % pk.slots.size(), pk, homes, db, dep_cid)
			"deposit_fridge":
				IsleHomesteadStorageScript.deposit_to_shared_fridge(si % pk.slots.size(), pk, homes, db, dep_cid)
			"withdraw_fresh":
				var ents_f := IsleHomesteadStorageScript.build_fridge_entries(homes, db, "all") if is_fr else IsleHomesteadStorageScript.build_storage_entries(homes, db, "all", "all")
				var unlocked_ents: Array[Dictionary] = []
				for ev in ents_f:
					if not bool(ev.get("locked", false)):
						unlocked_ents.append(ev)
				if not unlocked_ents.is_empty():
					var pick_e := unlocked_ents[si % unlocked_ents.size()]
					if is_fr:
						IsleHomesteadStorageScript.withdraw_from_shared_fridge(pick_e, qty, pk, db)
					else:
						IsleHomesteadStorageScript.withdraw_from_shared_storage(pick_e, qty, pk, db)
			"snapshot":
				var filt := "all" if (si % 3 == 0) else M2_RESIDENTS[si % M2_RESIDENTS.size()]
				var ents_s := IsleHomesteadStorageScript.build_fridge_entries(homes, db, filt) if is_fr else IsleHomesteadStorageScript.build_storage_entries(homes, db, "all", filt)
				if not ents_s.is_empty():
					var picked := ents_s[si % ents_s.size()]
					saved_snapshots.append({
						"entry": picked,
						"is_fridge": is_fr,
						"fp": String(picked.get("fingerprint", "")),
						"was_locked": bool(picked.get("locked", false)),
					})
					if saved_snapshots.size() > 8:
						saved_snapshots.pop_front()
			"toggle_lock":
				var arr_l: Array[Dictionary] = target_h.fridge_items if is_fr else target_h.edit_storage()
				if not arr_l.is_empty():
					var idx_l := si % arr_l.size()
					var cur_slot := arr_l[idx_l].duplicate(true)
					var next_lock := not bool(cur_slot.get("locked", false))
					cur_slot["locked"] = next_lock
					var md_l: Dictionary = (cur_slot.get("meta", {}) as Dictionary).duplicate(true) if (cur_slot.get("meta") is Dictionary) else {}
					if next_lock:
						md_l["locked"] = true
					else:
						md_l.erase("locked")
					cur_slot["meta"] = md_l
					arr_l[idx_l] = cur_slot
			"withdraw_stale":
				if not saved_snapshots.is_empty():
					var snap_rec := saved_snapshots[si % saved_snapshots.size()]
					var snap_ent := snap_rec["entry"] as Dictionary
					var snap_fr := bool(snap_rec["is_fridge"])
					var snap_was_locked := bool(snap_rec["was_locked"])
					var snap_fp := String(snap_rec["fp"])
					# Only test unlocked snapshot against live mutations (incl. concurrent locking!)
					if not snap_was_locked:
						var has_exact_unlocked_match := false
						for ch_v in homes:
							var ch_h := ch_v as IsleHomeScript
							var c_arr: Array[Dictionary] = ch_h.fridge_items if snap_fr else ch_h.storage_items
							for live_s in c_arr:
								if IsleHomesteadStorageScript.slot_identity_fingerprint(live_s, db) == snap_fp and not bool(live_s.get("locked", false)):
									has_exact_unlocked_match = true
									break
						var wd_r := IsleHomesteadStorageScript.withdraw_from_shared_fridge(snap_ent, 1, pk, db) if snap_fr else IsleHomesteadStorageScript.withdraw_from_shared_storage(snap_ent, 1, pk, db)
						if not has_exact_unlocked_match and bool(wd_r.get("ok", false)):
							violations.append("step %d stale unlocked snapshot stole mutated/locked slot! res=%s snap_fp=%s" % [step_i, str(wd_r), snap_fp])
			"commerce_checks":
				# Forbidden items must NEVER pass can_item_be_listed
				var f_iid := M2_FORBIDDEN_LIST_ITEMS[si % M2_FORBIDDEN_LIST_ITEMS.size()]
				if bool(IslePlayerCommerceScript.can_item_be_listed(f_iid, {}, db).get("ok", false)):
					violations.append("step %d forbidden item passed can_item_be_listed: %s" % [step_i, f_iid])
				# Harbor gift & commerce replica must NEVER pass can_item_be_listed
				if bool(IslePlayerCommerceScript.can_item_be_listed("fruit_apple", {"harbor_gift": true, "sell_price_override": 0}, db).get("ok", false)):
					violations.append("step %d harbor_gift passed can_item_be_listed" % step_i)
				if bool(IslePlayerCommerceScript.can_item_be_listed("fruit_apple", {"commerce_replica": true}, db).get("ok", false)):
					violations.append("step %d commerce_replica passed can_item_be_listed" % step_i)
				# Sale meta validator fail-closed checks
				var bad_sales: Array = [
					{"price": 0, "seller_cid": "clover", "pinned": false, "mode": "consumable"},
					{"price": 100000, "seller_cid": "clover", "pinned": false, "mode": "consumable"},
					{"price": true, "seller_cid": "clover", "pinned": false, "mode": "consumable"},
					{"price": 100.5, "seller_cid": "clover", "pinned": false, "mode": "consumable"},
					{"price": 100, "seller_cid": "clover", "pinned": false, "mode": "bogus"},
					{"price": 100, "seller_cid": "../evil", "pinned": false, "mode": "consumable"},
					{"price": 100, "seller_cid": "clover", "pinned": false, "mode": "consumable", "extra": 1},
				]
				var bad_s: Variant = bad_sales[si % bad_sales.size()]
				if IslePlayerCommerceScript.validate_sale_meta(bad_s).is_empty():
					violations.append("step %d bad sale meta accepted: %s" % [step_i, str(bad_s)])
				# Replica 0 G propagation across pocket stripping
				var rep_meta := IslePlayerCommerceScript._build_replica_delivery_meta(
					"furn_wooden_table", {"design_id": "des_test_1"}, db, null, "resident"
				)
				rep_meta["sale"] = {"price": 500, "seller_cid": "clover", "pinned": false, "mode": "replica"}
				var stripped := IslePlayerCommerceScript.strip_sale_meta_for_pocket(rep_meta)
				if not bool(stripped.get("harbor_gift", false)) or int(stripped.get("sell_price_override", -1)) != 0 or not bool(stripped.get("commerce_replica", false)):
					violations.append("step %d strip_sale_meta_for_pocket lost 0G replica seal: %s" % [step_i, str(stripped)])
				if stripped.has("sale"):
					violations.append("step %d strip_sale_meta_for_pocket kept sale key" % step_i)
				# Payee resolution must always land on a real resident
				var mgr_opts: Array[String] = ["", "nonexistent_ghost", "  STARTER_UCHI ", "res_000001"]
				var sel_opts: Array[String] = ["", "ghost_2", "clover", "res_000001"]
				var payee := IslePlayerCommerceScript.resolve_payee_cid(
					mgr_opts[si % mgr_opts.size()],
					sel_opts[(ri + si) % sel_opts.size()],
					rstore
				)
				if not rstore.has_resident(payee):
					violations.append("step %d resolve_payee_cid returned nonexistent resident: %s" % [step_i, payee])

		# Strict conservation checked after EVERY step!
		var cur_tot := _m2_inventory_totals(pockets_list, homes)
		if not _m2_dict_eq(cur_tot["counts"] as Dictionary, baseline["counts"] as Dictionary):
			violations.append("step %d ITEM CONSERVATION BROKEN! before=%s after=%s" % [step_i, str(baseline["counts"]), str(cur_tot["counts"])])
		if not _m2_dict_eq(cur_tot["gifts"] as Dictionary, baseline["gifts"] as Dictionary):
			violations.append("step %d HARBOR GIFT 0G CONSERVATION BROKEN! before=%s after=%s" % [step_i, str(baseline["gifts"]), str(cur_tot["gifts"])])
		if not violations.is_empty():
			break

	return {"ok": violations.is_empty(), "violations": violations}


func _run_model_2_storage_fridge_commerce() -> void:
	var db := IsleContentDBScript.new()
	db.load_all()
	var rstore := IsleResidentsStoreScript.new()
	rstore.setup(db)
	rstore.ensure_resident("starter_uchi", "manager", "home_partner_cabin")
	rstore.ensure_resident("res_000001", "resident", "home_clover")

	var seq_count: int = 160
	var total_steps: int = 0
	var failed_seeds: int = 0
	var first_minimal: String = ""
	var kinds: Array[String] = [
		"deposit_storage", "deposit_fridge", "withdraw_fresh",
		"snapshot", "toggle_lock", "withdraw_stale", "commerce_checks",
	]

	for seed_i in range(seq_count):
		var rng := RandomNumberGenerator.new()
		rng.seed = 0x220000 + seed_i * 6151
		var length := rng.randi_range(22, 30)
		var ops: Array = []
		for _s in range(length):
			ops.append({
				"k": kinds[rng.randi_range(0, kinds.size() - 1)],
				"ri": rng.randi_range(0, 2),
				"hi": rng.randi_range(0, 1),
				"si": rng.randi_range(0, 19),
				"q": rng.randi_range(1, 3),
				"fr": rng.randi_range(0, 1) == 1,
			})
		total_steps += ops.size()
		var res := _m2_replay(ops, db, rstore)
		if not bool(res["ok"]):
			failed_seeds += 1
			if first_minimal.is_empty():
				var shrunk := _shrink_trace(ops, func(c: Array) -> bool: return not bool(_m2_replay(c, db, rstore)["ok"]))
				var det := _m2_replay(shrunk, db, rstore)
				first_minimal = "seed=%d shrunk_len=%d/%d trace=%s violation=%s" % [
					seed_i, shrunk.size(), ops.size(), JSON.stringify(shrunk), String((det["violations"] as Array)[0])
				]
				break

	_model_stats["model_2_storage_commerce"] = "sequences=%d steps=%d failed=%d" % [seq_count, total_steps, failed_seeds]
	_check(failed_seeds == 0, "model_2_shared_storage_fridge_and_commerce_invariants", first_minimal)

	# Dedicated lock-protection probe:
	# (a) Stale UNLOCKED snapshot replayed after slot becomes locked MUST fail with stock_changed.
	var pk_probe := IslePocketsScript.new()
	pk_probe.setup(db, 20)
	var h_probe := IsleHomeScript.new()
	h_probe.bind_content_db(db)
	h_probe.stage = 2
	h_probe.bound_home_id = "home_clover"
	h_probe.edit_storage().append({
		"id": "wood_normal",
		"qty": 2,
		"durability": 0,
		"variant": "",
		"meta": {"deposited_by": "clover"},
	})
	var unlocked_snap := IsleHomesteadStorageScript.build_storage_entries([h_probe], db, "all", "all")[0]
	var locked_mut := h_probe.storage_items[0].duplicate(true)
	locked_mut["locked"] = true
	var lm_m: Dictionary = (locked_mut["meta"] as Dictionary).duplicate(true)
	lm_m["locked"] = true
	locked_mut["meta"] = lm_m
	h_probe.edit_storage()[0] = locked_mut
	var stale_lock_wd := IsleHomesteadStorageScript.withdraw_from_shared_storage(unlocked_snap, 1, pk_probe, db)
	_check(
		not bool(stale_lock_wd.get("ok", false))
		and String(stale_lock_wd.get("reason", "")) == "stock_changed"
		and pk_probe.count_item("wood_normal") == 0,
		"model_2_stale_unlocked_snapshot_never_steals_locked_slot",
		"res=%s pocket_wood=%d" % [str(stale_lock_wd), pk_probe.count_item("wood_normal")]
	)
	# (b) When a player manually withdraws a meta.locked slot (IsleHomeModal has no warehouse unlock button),
	# verify meta.locked survives into the pocket instead of being silently unlocked.
	var locked_ents := IsleHomesteadStorageScript.build_storage_entries([h_probe], db, "all", "all")
	var direct_wd := IsleHomesteadStorageScript.withdraw_from_shared_storage(locked_ents[0], 1, pk_probe, db)
	var pulled_slot := pk_probe.get_slot(0)
	var pulled_meta: Dictionary = pulled_slot.get("meta", {}) as Dictionary if (pulled_slot.get("meta") is Dictionary) else {}
	_check(
		bool(direct_wd.get("ok", false)) and bool(pulled_meta.get("locked", false)),
		"model_2_manual_withdraw_preserves_meta_locked_flag",
		"res=%s pulled=%s" % [str(direct_wd), str(pulled_slot)]
	)
	print("  [NOTE] IsleHomesteadStorage allows direct withdraw when snapshot carries locked=true (UI has no warehouse unlock button); top-level-only locked=true (without meta.locked) is dropped on withdraw.")


# ==============================================================================
# MODEL 3A: 1m Voxel Masonry Undo/Redo Conservation
# ==============================================================================
func _m3a_find_clean_voxel_origin(tm: IsleTileMapScript) -> Vector2i:
	for cz in range(20, IsleTileMapScript.HEIGHT - 20):
		for cx in range(20, IsleTileMapScript.WIDTH - 20):
			var all_ok := true
			for dz in range(6):
				for dx in range(6):
					if tm.get_ground(cx + dx, cz + dz) != IsleTileMapScript.Ground.GRASS:
						all_ok = false
						break
					var chk := IsleVoxelBlocksScript.can_place_block(tm, Vector3i((cx + dx) * 2, 0, (cz + dz) * 2), [], null, 0)
					if not bool(chk.get("ok", false)):
						all_ok = false
						break
				if not all_ok:
					break
			if all_ok:
				return Vector2i(cx * 2, cz * 2)
	return Vector2i(-1, -1)


func _m3a_capture_cell_datums(tm: IsleTileMapScript, base_vx: int, base_vz: int) -> Dictionary:
	var out: Dictionary = {}
	var bx0 := base_vx >> 1
	var bz0 := base_vz >> 1
	for dz in range(6):
		for dx in range(6):
			var cx := bx0 + dx
			var cz := bz0 + dz
			out["%d,%d" % [cx, cz]] = IsleVoxelBlocksScript.voxel_terrain_datum_y(tm, cx, cz)
	return out


func _m3a_snapshot_shadow(shadow_pk: Dictionary, shadow_meta: Dictionary) -> Dictionary:
	return {"pk": shadow_pk.duplicate(true), "meta": shadow_meta.duplicate(true)}


func _m3a_replay(ops: Array, base_tm: IsleTileMapScript, base_vorigin: Vector2i, initial_datums: Dictionary) -> Dictionary:
	var tm := IsleTileMapScript.new()
	tm.import_state(base_tm.export_state())
	var shadow_pk: Dictionary = {} # Vector3i -> int
	var shadow_meta: Dictionary = {} # Vector3i -> Dictionary
	var undo_stack: Array[Dictionary] = []
	var redo_stack: Array[Dictionary] = []
	var violations: Array[String] = []
	var touched_vpos: Dictionary = {}

	var apply_stroke := func(stroke: Dictionary, forward: bool) -> void:
		var vp: Vector3i = stroke["vpos"] as Vector3i
		var pk_val := int(stroke["next_pk"] if forward else stroke["prev_pk"])
		var md_val := (stroke["next_meta"] as Dictionary).duplicate(true) if forward else (stroke["prev_meta"] as Dictionary).duplicate(true)
		if pk_val != IsleVoxelBlocksScript.get_block_v(tm, vp):
			IsleVoxelBlocksScript.set_block(tm, vp.x, vp.y, vp.z, pk_val)
		if pk_val > 0:
			IsleVoxelBlocksScript.set_block_meta(tm, vp, md_val)
			shadow_pk[vp] = pk_val
			if md_val.is_empty():
				shadow_meta.erase(vp)
			else:
				shadow_meta[vp] = md_val.duplicate(true)
		else:
			shadow_pk.erase(vp)
			shadow_meta.erase(vp)

	for step_i in range(ops.size()):
		var op: Dictionary = ops[step_i] as Dictionary
		var kind := String(op.get("k", ""))
		var dx := int(op.get("dx", 0))
		var dy := int(op.get("dy", 0))
		var dz := int(op.get("dz", 0))
		var vpos := Vector3i(base_vorigin.x + dx, dy, base_vorigin.y + dz)

		match kind:
			"place":
				var mat_id := int(op.get("mat", 1))
				var shape_id := int(op.get("sh", 0))
				var rot_q := int(op.get("rq", 0))
				if bool(IsleVoxelBlocksScript.can_place_block(tm, vpos, [], null, shape_id).get("ok", false)):
					var prev_pk := IsleVoxelBlocksScript.get_block_v(tm, vpos)
					var prev_md := IsleVoxelBlocksScript.get_block_meta(tm, vpos)
					var packed := IsleVoxelBlocksScript.pack_block(mat_id, shape_id, rot_q)
					var sr := IsleVoxelBlocksScript.set_block(tm, vpos.x, vpos.y, vpos.z, packed)
					if bool(sr.get("ok", false)):
						touched_vpos[vpos] = true
						shadow_pk[vpos] = packed
						shadow_meta.erase(vpos)
						undo_stack.append({"vpos": vpos, "prev_pk": prev_pk, "prev_meta": prev_md, "next_pk": packed, "next_meta": {}})
						redo_stack.clear()
			"erase":
				if bool(IsleVoxelBlocksScript.can_remove_block(tm, vpos).get("ok", false)):
					var prev_pk2 := IsleVoxelBlocksScript.get_block_v(tm, vpos)
					var prev_md2 := IsleVoxelBlocksScript.get_block_meta(tm, vpos)
					var er := IsleVoxelBlocksScript.set_block(tm, vpos.x, vpos.y, vpos.z, 0)
					if bool(er.get("ok", false)):
						touched_vpos[vpos] = true
						shadow_pk.erase(vpos)
						shadow_meta.erase(vpos)
						undo_stack.append({"vpos": vpos, "prev_pk": prev_pk2, "prev_meta": prev_md2, "next_pk": 0, "next_meta": {}})
						redo_stack.clear()
			"toggle_bolt":
				var pk_b := IsleVoxelBlocksScript.get_block_v(tm, vpos)
				if pk_b > 0 and ((pk_b >> 5) & 0x0F) == IsleVoxelBlocksScript.SHAPE_DOOR:
					var prev_md_b := IsleVoxelBlocksScript.get_block_meta(tm, vpos)
					var tb := IsleVoxelBlocksScript.toggle_door_bolt(tm, vpos)
					if bool(tb.get("ok", false)):
						var next_md_b := IsleVoxelBlocksScript.get_block_meta(tm, vpos)
						touched_vpos[vpos] = true
						if next_md_b.is_empty():
							shadow_meta.erase(vpos)
						else:
							shadow_meta[vpos] = next_md_b.duplicate(true)
						undo_stack.append({"vpos": vpos, "prev_pk": pk_b, "prev_meta": prev_md_b, "next_pk": pk_b, "next_meta": next_md_b})
						redo_stack.clear()
			"set_plaque":
				var pk_p := IsleVoxelBlocksScript.get_block_v(tm, vpos)
				if pk_p > 0 and ((pk_p >> 5) & 0x0F) == IsleVoxelBlocksScript.SHAPE_PLAQUE:
					var did := String(op.get("did", "des_model_1"))
					var prev_md_p := IsleVoxelBlocksScript.get_block_meta(tm, vpos)
					var sp := IsleVoxelBlocksScript.set_plaque_design_id(tm, vpos, did)
					if bool(sp.get("ok", false)):
						var next_md_p := IsleVoxelBlocksScript.get_block_meta(tm, vpos)
						touched_vpos[vpos] = true
						shadow_meta[vpos] = next_md_p.duplicate(true)
						undo_stack.append({"vpos": vpos, "prev_pk": pk_p, "prev_meta": prev_md_p, "next_pk": pk_p, "next_meta": next_md_p})
						redo_stack.clear()
			"delete_design":
				var del_did := String(op.get("did", "des_model_1"))
				IsleVoxelBlocksScript.on_design_deleted(tm, del_did)
				for mv in shadow_meta.keys():
					var md_chk := shadow_meta[mv] as Dictionary
					if String(md_chk.get("design_id", "")) == del_did:
						md_chk["design_id"] = "des_preset_0"
						shadow_meta[mv] = md_chk
				# External cascade invalidates prior per-stroke undo frames touching that design
				undo_stack.clear()
				redo_stack.clear()
				for tv_v in touched_vpos.keys():
					var tv := tv_v as Vector3i
					if IsleVoxelBlocksScript.get_block_v(tm, tv) > 0:
						var pk_chk := IsleVoxelBlocksScript.get_block_v(tm, tv)
						if ((pk_chk >> 5) & 0x0F) == IsleVoxelBlocksScript.SHAPE_PLAQUE and IsleVoxelBlocksScript.get_plaque_design_id(tm, tv) == del_did:
							violations.append("step %d on_design_deleted left reference to %s at %s" % [step_i, del_did, str(tv)])
			"undo":
				if not undo_stack.is_empty():
					var st_u := undo_stack.pop_back() as Dictionary
					apply_stroke.call(st_u, false)
					redo_stack.append(st_u)
			"redo":
				if not redo_stack.is_empty():
					var st_r := redo_stack.pop_back() as Dictionary
					apply_stroke.call(st_r, true)
					undo_stack.append(st_r)
			"stamp_roundtrip":
				var s_mat := int(op.get("mat", 1))
				var s_sh := int(op.get("sh", 0))
				var s_rq := int(op.get("rq", 0))
				var stamp_in := {
					"name": "m3_stamp",
					"size": [2, 2, 3],
					"blocks": [
						[0, 0, 0, IsleVoxelBlocksScript.pack_block(s_mat, s_sh, s_rq)],
						[1, 1, 2, IsleVoxelBlocksScript.pack_block(mini(9, s_mat), (s_sh + 1) % 10, (s_rq + 1) & 3)],
					],
				}
				var rot4 := IsleVoxelBlocksScript.rotate_stamp(stamp_in, 4)
				if JSON.stringify(rot4["size"]) != JSON.stringify(stamp_in["size"]) or JSON.stringify(rot4["blocks"]) != JSON.stringify(stamp_in["blocks"]):
					violations.append("step %d rotate_stamp(4) != identity! in=%s out=%s" % [step_i, str(stamp_in), str(rot4)])
				var sv := IsleVoxelBlocksScript.save_stamp(tm, int(op.get("slot", 0)) % 3, stamp_in)
				if not bool(sv.get("ok", false)):
					violations.append("step %d save_stamp failed: %s" % [step_i, str(sv)])

		# Invariants after EVERY transition!
		var cnt := IsleVoxelBlocksScript.count_blocks(tm)
		if cnt > IsleVoxelBlocksScript.MAX_ISLAND_VOXEL_BLOCKS:
			violations.append("step %d block count exceeded max: %d" % [step_i, cnt])
		if cnt != shadow_pk.size():
			violations.append("step %d block count mismatch: real=%d shadow=%d" % [step_i, cnt, shadow_pk.size()])
		for tv_v in touched_vpos.keys():
			var tv := tv_v as Vector3i
			var real_pk := IsleVoxelBlocksScript.get_block_v(tm, tv)
			var exp_pk := int(shadow_pk.get(tv, 0))
			if real_pk != exp_pk:
				violations.append("step %d block mismatch at %s: real=%d exp=%d" % [step_i, str(tv), real_pk, exp_pk])
			var real_md := IsleVoxelBlocksScript.get_block_meta(tm, tv)
			var exp_md := (shadow_meta.get(tv, {}) as Dictionary) if shadow_meta.has(tv) else {}
			if real_md != exp_md:
				violations.append("step %d meta mismatch at %s: real=%s exp=%s" % [step_i, str(tv), str(real_md), str(exp_md)])
		for dk in initial_datums.keys():
			var parts := String(dk).split(",")
			var d_now := IsleVoxelBlocksScript.voxel_terrain_datum_y(tm, int(parts[0]), int(parts[1]))
			if not is_equal_approx(d_now, float(initial_datums[dk])):
				violations.append("step %d terrain datum drifted at %s: %f -> %f" % [step_i, String(dk), float(initial_datums[dk]), d_now])
		if not violations.is_empty():
			break

	# Final JSON round-trip losslessness check on landmarks["voxel_blocks_v1"]
	if violations.is_empty() and tm.landmarks.has(IsleVoxelBlocksScript.LANDMARK_KEY):
		var raw_lm := JSON.stringify(tm.landmarks[IsleVoxelBlocksScript.LANDMARK_KEY])
		var parsed_lm: Variant = JSON.parse_string(raw_lm)
		var tm2 := IsleTileMapScript.new()
		tm2.import_state(tm.export_state())
		tm2.landmarks[IsleVoxelBlocksScript.LANDMARK_KEY] = parsed_lm
		if IsleVoxelBlocksScript.count_blocks(tm2) != IsleVoxelBlocksScript.count_blocks(tm):
			violations.append("voxel_blocks_v1 JSON round-trip count mismatch")
		for tv_v2 in touched_vpos.keys():
			var tv2 := tv_v2 as Vector3i
			if IsleVoxelBlocksScript.get_block_v(tm2, tv2) != IsleVoxelBlocksScript.get_block_v(tm, tv2):
				violations.append("voxel_blocks_v1 JSON round-trip block mismatch at %s" % str(tv2))
			if IsleVoxelBlocksScript.get_block_meta(tm2, tv2) != IsleVoxelBlocksScript.get_block_meta(tm, tv2):
				violations.append("voxel_blocks_v1 JSON round-trip meta mismatch at %s" % str(tv2))

	return {"ok": violations.is_empty(), "violations": violations}


func _run_model_3a_voxel_masonry_undo_redo() -> void:
	var base_tm := IsleTileMapScript.new()
	IsleIslandGenScript.generate_island(base_tm, 20261231, 0, "north", "MaiValley", false)
	var vorigin := _m3a_find_clean_voxel_origin(base_tm)
	_check(vorigin.x >= 0, "model_3a_found_clean_build_region", str(vorigin))
	if vorigin.x < 0:
		return
	var initial_datums := _m3a_capture_cell_datums(base_tm, vorigin.x, vorigin.y)

	var seq_count: int = 110
	var total_steps: int = 0
	var failed_seeds: int = 0
	var first_minimal: String = ""
	var kinds: Array[String] = ["place", "place", "place", "erase", "toggle_bolt", "set_plaque", "delete_design", "undo", "redo", "stamp_roundtrip"]
	var designs: Array[String] = ["des_model_1", "des_model_2", "des_model_3"]

	for seed_i in range(seq_count):
		var rng := RandomNumberGenerator.new()
		rng.seed = 0x310000 + seed_i * 4099
		var length := rng.randi_range(22, 36)
		var ops: Array = []
		for _s in range(length):
			ops.append({
				"k": kinds[rng.randi_range(0, kinds.size() - 1)],
				"dx": rng.randi_range(0, 5),
				"dy": rng.randi_range(0, 4),
				"dz": rng.randi_range(0, 5),
				"mat": rng.randi_range(1, IsleVoxelBlocksScript.MAT_COUNT),
				"sh": rng.randi_range(0, IsleVoxelBlocksScript.SHAPE_COUNT - 1),
				"rq": rng.randi_range(0, 3),
				"did": designs[rng.randi_range(0, designs.size() - 1)],
				"slot": rng.randi_range(0, 2),
			})
		total_steps += ops.size()
		var res := _m3a_replay(ops, base_tm, vorigin, initial_datums)
		if not bool(res["ok"]):
			failed_seeds += 1
			if first_minimal.is_empty():
				var shrunk := _shrink_trace(ops, func(c: Array) -> bool: return not bool(_m3a_replay(c, base_tm, vorigin, initial_datums)["ok"]))
				var det := _m3a_replay(shrunk, base_tm, vorigin, initial_datums)
				first_minimal = "seed=%d shrunk_len=%d/%d trace=%s violation=%s" % [
					seed_i, shrunk.size(), ops.size(), JSON.stringify(shrunk), String((det["violations"] as Array)[0])
				]
				break

	_model_stats["model_3a_voxel_masonry"] = "sequences=%d steps=%d failed=%d" % [seq_count, total_steps, failed_seeds]
	_check(failed_seeds == 0, "model_3a_voxel_masonry_undo_redo_and_datum_invariants", first_minimal)


# ==============================================================================
# MODEL 3B: Home Visit Permission & Tier Transition State Machine
# ==============================================================================
func _m3b_replay(ops: Array, db: IsleContentDBScript) -> Dictionary:
	var tm := IsleTileMapScript.new()
	tm.clear()
	var home := IsleHomeScript.new()
	home.bind_content_db(db)
	home.stage = 3
	var kernel := MinimalKernelAdapter.new()
	kernel.tile_map = tm
	kernel.home = home
	kernel.db = db
	var visit := MinimalVisitHost.new()
	visit.k = kernel
	var home_ops := IsleHomeOpsScript.new()
	home_ops.visit = weakref(visit)

	var fp_a := "hb_guest_a_1111"
	var fp_b := "hb_guest_b_2222"

	# Populate outdoor placements: host, guest_a, guest_b
	tm.placements["p_host"] = {"id": "p_host", "kind": "furniture", "item_id": "furn_wooden_table", "cx": 10, "cz": 10, "w": 2, "h": 1, "rot": 0, "meta": {}}
	tm.placements["p_ga"] = {"id": "p_ga", "kind": "furniture", "item_id": "furn_wooden_chair", "cx": 14, "cz": 10, "w": 1, "h": 1, "rot": 0, "meta": {"placed_by": "guest", "placed_by_fp": fp_a}}
	tm.placements["p_gb"] = {"id": "p_gb", "kind": "furniture", "item_id": "furn_wooden_chair", "cx": 16, "cz": 10, "w": 1, "h": 1, "rot": 0, "meta": {"placed_by": "guest", "placed_by_fp": fp_b}}

	# Populate indoor room items: host table + guest_a lamp ON IT (mixed!), and guest_a table + host lamp ON IT (mixed!)
	var items: Array = [
		{"uid": "u_host_tbl", "id": "furn_wooden_table", "x2": 4, "z2": 4, "rot": 0, "meta": {}},
		{"uid": "u_ga_lamp_on_host", "id": "camp_lantern", "x2": 4, "z2": 4, "rot": 0, "host_uid": "u_host_tbl", "meta": {"placed_by": "guest", "placed_by_fp": fp_a}},
		{"uid": "u_ga_tbl_mixed", "id": "furn_wooden_table", "x2": 10, "z2": 4, "rot": 0, "meta": {"placed_by": "guest", "placed_by_fp": fp_a}},
		{"uid": "u_host_lamp_on_ga", "id": "camp_lantern", "x2": 10, "z2": 4, "rot": 0, "host_uid": "u_ga_tbl_mixed", "meta": {}},
		{"uid": "u_gb_chair", "id": "furn_wooden_chair", "x2": 16, "z2": 4, "rot": 0, "meta": {"placed_by": "guest", "placed_by_fp": fp_b}},
	]
	home.rooms["main"]["items"] = items

	var guest_tiers: Dictionary = {fp_a: "default", fp_b: "default"}
	var all_ops: Array[String] = [
		"water", "toggle", "bulletin_post", "bulletin_delete",
		"shake_tree", "harvest", "chop_wood", "hit_rock", "move_flower",
		"place", "move", "rotate", "stow",
		"fell_tree", "break_rock", "chop_stump", "open_storage", "dig", "pluck_flower", "terraform_paint",
	]
	var zones: Array[String] = ["outdoors", "home:main", "home:left", "cabin:left"]
	var tiers: Array[String] = ["default", "assist", "full"]
	var violations: Array[String] = []

	for step_i in range(ops.size()):
		var op: Dictionary = ops[step_i] as Dictionary
		var kind := String(op.get("k", ""))
		var gfp := fp_a if int(op.get("g", 0)) == 0 else fp_b
		var other_fp := fp_b if gfp == fp_a else fp_a
		var cur_tier := String(op.get("tier", "default"))
		var zone := String(op.get("zone", "outdoors"))
		var test_op := String(op.get("op", "water"))

		if kind == "set_tier":
			guest_tiers[gfp] = cur_tier
		elif kind == "downgrade_all":
			guest_tiers[fp_a] = "default"
			guest_tiers[fp_b] = "default"

		# Evaluate permission matrix invariants for BOTH guests at their current tier
		for chk_fp in [fp_a, fp_b]:
			var t_s := String(guest_tiers[chk_fp])
			visit.tier = t_s
			for z_chk in zones:
				for op_chk in all_ops:
					var ok_a := IsleHomeOpsScript.allowed(op_chk, z_chk, t_s)
					if t_s == "default":
						if op_chk in ["shake_tree", "harvest", "chop_wood", "hit_rock", "move_flower", "place", "move", "rotate", "stow", "fell_tree", "break_rock", "chop_stump", "open_storage", "dig", "pluck_flower", "terraform_paint"] and ok_a:
							violations.append("step %d default tier allowed %s in %s" % [step_i, op_chk, z_chk])
					if t_s == "assist":
						if op_chk in ["fell_tree", "break_rock", "chop_stump", "move_flower", "place", "move", "rotate", "stow", "open_storage", "dig", "pluck_flower", "terraform_paint"] and ok_a:
							violations.append("step %d assist tier allowed %s in %s" % [step_i, op_chk, z_chk])
					if op_chk in ["fell_tree", "break_rock", "chop_stump", "open_storage", "dig", "pluck_flower", "terraform_paint"] and ok_a:
						violations.append("step %d tier=%s allowed forbidden op %s" % [step_i, t_s, op_chk])
					if z_chk == "cabin:left" and ok_a:
						violations.append("step %d tier=%s allowed op %s inside cabin:left" % [step_i, t_s, op_chk])

		# Ownership & mixed host+guest surface take-back invariants!
		visit.tier = String(guest_tiers[gfp])
		var owns_host_out := home_ops._guest_owns(tm.placements["p_host"] as Dictionary, gfp)
		var owns_other_out := home_ops._guest_owns(tm.placements["p_gb" if gfp == fp_a else "p_ga"] as Dictionary, gfp)
		if owns_host_out:
			violations.append("step %d guest %s claimed ownership of host outdoor item" % [step_i, gfp])
		if owns_other_out:
			violations.append("step %d guest %s claimed ownership of %s outdoor item" % [step_i, gfp, other_fp])
		if visit.tier != "full":
			if home_ops.can_guest_take_back_outdoor("p_ga") or home_ops.can_guest_take_back_outdoor("p_gb"):
				violations.append("step %d tier=%s allowed outdoor take-back" % [step_i, visit.tier])
			if home_ops.can_guest_take_back_indoor("main", items, 1):
				violations.append("step %d tier=%s allowed indoor take-back" % [step_i, visit.tier])
		# Mixed tables: NEVER liftable as a group by guest A!
		if home_ops._guest_owns_group(items, 0, fp_a):
			violations.append("step %d guest A lifted host table carrying guest lamp" % step_i)
		if home_ops._guest_owns_group(items, 2, fp_a):
			violations.append("step %d guest A lifted mixed guest table carrying host lamp" % step_i)
		if home_ops._guest_owns_group(items, 4, fp_a):
			violations.append("step %d guest A lifted guest B chair" % step_i)

		# Ensure targeted op check matches tier matrix
		if test_op in ["place", "move", "rotate", "stow"] and IsleHomeOpsScript.allowed(test_op, zone, String(guest_tiers[gfp])):
			if String(guest_tiers[gfp]) != "full":
				violations.append("step %d decor op %s allowed at tier=%s" % [step_i, test_op, String(guest_tiers[gfp])])

		# Unused local suppression
		if tiers.is_empty():
			break
		if not violations.is_empty():
			break

	return {"ok": violations.is_empty(), "violations": violations}


func _run_model_3b_home_visit_permissions() -> void:
	var db := IsleContentDBScript.new()
	db.load_all()
	var seq_count: int = 110
	var total_steps: int = 0
	var failed_seeds: int = 0
	var first_minimal: String = ""
	var tiers: Array[String] = ["default", "assist", "full"]
	var zones: Array[String] = ["outdoors", "home:main", "home:left", "cabin:left"]
	var all_ops: Array[String] = ["water", "shake_tree", "move_flower", "place", "stow", "fell_tree", "break_rock"]

	for seed_i in range(seq_count):
		var rng := RandomNumberGenerator.new()
		rng.seed = 0x320000 + seed_i * 5101
		var length := rng.randi_range(12, 20)
		var ops: Array = []
		for _s in range(length):
			ops.append({
				"k": "downgrade_all" if rng.randi_range(0, 5) == 0 else "set_tier",
				"g": rng.randi_range(0, 1),
				"tier": tiers[rng.randi_range(0, tiers.size() - 1)],
				"zone": zones[rng.randi_range(0, zones.size() - 1)],
				"op": all_ops[rng.randi_range(0, all_ops.size() - 1)],
			})
		total_steps += ops.size()
		var res := _m3b_replay(ops, db)
		if not bool(res["ok"]):
			failed_seeds += 1
			if first_minimal.is_empty():
				var shrunk := _shrink_trace(ops, func(c: Array) -> bool: return not bool(_m3b_replay(c, db)["ok"]))
				var det := _m3b_replay(shrunk, db)
				first_minimal = "seed=%d shrunk_len=%d/%d trace=%s violation=%s" % [
					seed_i, shrunk.size(), ops.size(), JSON.stringify(shrunk), String((det["violations"] as Array)[0])
				]
				break

	_model_stats["model_3b_home_visit_perms"] = "sequences=%d steps=%d failed=%d" % [seq_count, total_steps, failed_seeds]
	_check(failed_seeds == 0, "model_3b_home_visit_permission_and_ownership_invariants", first_minimal)


# ==============================================================================
# MODEL 4: Multi-Agent Anti-Stacking, Speech+Emote Non-Clobber & Weather Truth
# ==============================================================================
func _run_model_4_multi_agent_nav_bubbles_weather() -> void:
	# 4A. Multi-Agent spatial anti-stacking across randomized target collisions
	var tm := IsleTileMapScript.new()
	IsleIslandGenScript.generate_island(tm, 20261223, 0, "north", "MaiValley", false)
	var nav := IsleTileNavScript.new()
	nav.setup(tm)
	var po := tm.get_plaza_origin()
	var open_cells: Array[Vector2i] = []
	for dz in range(0, 7):
		for dx in range(0, 7):
			var c := Vector2i(po.x + dx, po.y + dz)
			if tm.in_bounds(c.x, c.y) and nav.is_walkable(c.x, c.y):
				open_cells.append(c)

	var mk := MinimalNavKernelMock.new()
	mk.tile_map = tm
	mk.tile_nav = nav
	mk.world_props = MinimalWorldPropsMock.new()
	var a_clover := Node3D.new()
	var a_partner := Node3D.new()
	var a_res1 := Node3D.new()
	mk.player_actor = a_clover
	mk.world_props.npcs["starter_uchi"] = a_partner
	mk.world_props.npcs["res_000001"] = a_res1
	root.add_child(mk)
	mk.add_child(a_clover)
	mk.add_child(a_partner)
	mk.add_child(a_res1)

	var rng := RandomNumberGenerator.new()
	rng.seed = 0x44002027
	var trials := 80
	var nav_violations: Array[String] = []
	for ti in range(trials):
		if open_cells.size() < 4:
			break
		var target := open_cells[rng.randi_range(0, open_cells.size() - 1)]
		var start_p := open_cells[rng.randi_range(0, open_cells.size() - 1)]
		var wp_t := tm.cell_center_world(target.x, target.y)
		a_clover.position = wp_t
		a_partner.position = tm.cell_center_world(start_p.x, start_p.y)
		var other_c := open_cells[(ti * 7 + 3) % open_cells.size()]
		a_res1.position = tm.cell_center_world(other_c.x, other_c.y)

		var resolved := IsleAgentNavigationScript.resolve_unstacked_walk_cell(mk, "starter_uchi", target, start_p)
		if resolved == target or resolved == other_c:
			nav_violations.append("trial %d stacked on occupied cell target=%s other=%s got=%s" % [ti, str(target), str(other_c), str(resolved)])
			break
		if not nav.is_walkable(resolved.x, resolved.y):
			nav_violations.append("trial %d resolved non-walkable cell %s" % [ti, str(resolved)])
			break
		if tm.get_height(resolved.x, resolved.y) != tm.get_height(target.x, target.y):
			nav_violations.append("trial %d elevation mismatch at %s" % [ti, str(resolved)])
			break
		# If an E/W neighbor (|dx|==1, dz==0) is unoccupied & walkable at same height, it must be preferred.
		var ew_free := false
		for sgn in [-1, 1]:
			var ew := target + Vector2i(sgn, 0)
			if ew != other_c and tm.in_bounds(ew.x, ew.y) and nav.is_walkable(ew.x, ew.y) and tm.get_height(ew.x, ew.y) == tm.get_height(target.x, target.y):
				ew_free = true
				break
		if ew_free and not (absi(resolved.x - target.x) == 1 and resolved.y == target.y):
			nav_violations.append("trial %d missed E/W preference target=%s got=%s" % [ti, str(target), str(resolved)])
			break

	root.remove_child(mk)
	mk.free()
	_check(nav_violations.is_empty(), "model_4a_multi_agent_walk_anti_stacking", String(nav_violations[0]) if not nav_violations.is_empty() else "")

	# 4B. Speech + Emote bubble non-clobber & queued reaction replay (ISS-06)
	var actor := ValleyResidentActorScript.new()
	actor.show_pixel_bubble("sparkle", "今天海风真舒服呀", 4.5)
	var protected_info: Dictionary = actor.show_pixel_bubble("heart", "", 1.8, "", true)
	var kept_text := String(actor.active_bubble_info.get("text", "")) == "今天海风真舒服呀"
	var updated_emote := String(actor.active_bubble_info.get("emote", "")) == "heart"
	var queued_ok := not actor._pending_react_bubble.is_empty() and String(actor._pending_react_bubble.get("emote", "")) == "heart"
	_check(
		kept_text and updated_emote and queued_ok and not protected_info.is_empty(),
		"model_4b_speech_bubble_protected_from_immediate_react_clobber",
		"info=%s pending=%s" % [str(actor.active_bubble_info), str(actor._pending_react_bubble)]
	)
	# Default (preserve_speech=false) symbol-only wave/small-talk call DOES clear old speech text.
	actor.show_pixel_bubble("happy", "", 2.0)
	_check(
		String(actor.active_bubble_info.get("text", "")).is_empty() and actor._pending_react_bubble.is_empty(),
		"model_4b_default_symbol_bubble_clears_old_speech"
	)
	# Explicit new speech DOES replace previous speech cleanly and clears pending react.
	actor.show_pixel_bubble("sparkle", "先说一句", 4.0)
	actor.show_pixel_bubble("heart", "", 1.8, "", true)
	actor.show_pixel_bubble("music", "换一句新台词", 3.5)
	_check(
		String(actor.active_bubble_info.get("text", "")) == "换一句新台词" and actor._pending_react_bubble.is_empty(),
		"model_4b_new_speech_replaces_speech_and_clears_pending_react"
	)
	actor.free()

	# 4C. Winter clear-sky weather semantic coherence across all 12 months x 24 hours (ISS-07)
	var w_violations: Array[String] = []
	for month in range(1, 13):
		for hour in range(0, 24, 3):
			var local_sec := int(Time.get_unix_time_from_datetime_dict({
				"year": 2026, "month": month, "day": 15, "hour": hour, "minute": 0, "second": 0,
			}))
			var samp := IsleWeatherScript.sample_at(20261223, local_sec, "north", false)
			var wid := String(samp.get("weather_id", ""))
			var sky := String(samp.get("sky", ""))
			var fsky := String(samp.get("forecast_sky", ""))
			if month in [12, 1, 2] and wid == "clear_pollen":
				w_violations.append("winter month=%d hr=%d emitted clear_pollen" % [month, hour])
				break
			if sky.is_empty() or fsky.is_empty():
				w_violations.append("month=%d hr=%d missing sky/forecast_sky: %s" % [month, hour, str(samp)])
				break
			if wid == "clear_winter" and (not (sky in ["clear", "partly", "cloudy"]) or bool(samp.get("is_precipitating_now", false))):
				w_violations.append("clear_winter sky mismatch: %s" % str(samp))
				break
			if bool(samp.get("is_precipitating_now", false)) and not (sky in ["rain", "snow"]):
				w_violations.append("is_precipitating_now=true but sky=%s at month=%d hr=%d" % [sky, month, hour])
				break
		if not w_violations.is_empty():
			break
	_check(w_violations.is_empty(), "model_4c_weather_sky_and_winter_id_coherence", String(w_violations[0]) if not w_violations.is_empty() else "")
	_model_stats["model_4_nav_bubbles_weather"] = "nav_trials=%d nav_fail=%d weather_fail=%d" % [trials, nav_violations.size(), w_violations.size()]
