extends RefCounted
class_name IsleVillagerAutonomy
## Pure-runtime deterministic offline daily living loop for island residents (NO save module!).
## Enforces Opus Invariant #5 (`control_gen` priority hierarchy: player 3 > agent 2 > autonomy 1):
##   - Every claim bumps `gen`; stale async completions are dropped cleanly
##   - External AI lease acquisition seamlessly pauses autonomy; lease release/expiry immediately
##     hands back control & re-plans from current clock hour!
##   - Gives cozy Chinese status descriptions for Carbon's Villager Roster Card ("正在花房窗边品茶", "正在溪畔悠闲垂钓"...).

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleRngScript = preload("res://scripts/isle/core/isle_rng.gd")

const PRIO_AUTONOMY: int = 1
const PRIO_AGENT: int = 2
const PRIO_PLAYER: int = 3

const ACTIVITIES := [
	{"id": "stroll_plaza", "label": "正在广场悠闲漫步", "short": "广场漫步", "bubble": "music"},
	{"id": "fish_bank", "label": "正在溪畔悠闲垂钓", "short": "溪畔垂钓", "bubble": "fish"},
	{"id": "water_garden", "label": "正在照料庭院花草", "short": "照料花草", "bubble": "water"},
	{"id": "sip_tea", "label": "正在阳光下惬意品茶", "short": "窗边品茶", "bubble": "tea"},
	{"id": "hum_tune", "label": "正在轻轻哼唱岛歌", "short": "哼唱岛歌", "bubble": "music"},
	{"id": "gaze_sky", "label": "正在仰望海岛云影", "short": "海边望云", "bubble": "sparkle"},
]

# control[vid] = {owner: "autonomy"|"agent"|"player", prio: int, gen: int, player_gen: int, agent_leases: {lease_id: gen}}
var control: Dictionary = {}
# plans[vid] = {day_key: int, slot_hour: int, activity: Dictionary, target_cell: Vector2i, waypoint_timer: float}
var plans: Dictionary = {}
var _tick_accum: float = 0.0


func reset_runtime() -> void:
	control.clear()
	plans.clear()
	_tick_accum = 0.0


static func _prio_for(owner: String) -> int:
	if owner == "player": return PRIO_PLAYER
	if owner == "agent": return PRIO_AGENT
	return PRIO_AUTONOMY


func _ensure_ctrl(cid: String) -> Dictionary:
	if not control.has(cid):
		control[cid] = {"owner": "autonomy", "prio": PRIO_AUTONOMY, "gen": 0, "player_gen": -1, "agent_leases": {}}
	return control[cid] as Dictionary


func _recompute_effective_owner(cid: String, cur: Dictionary, clock_hour: int, day_key: int, world_seed: int, tile_map: IsleTileMapScript) -> void:
	var prev_owner := String(cur.get("owner", "autonomy"))
	var next_owner := "autonomy"
	var next_prio := PRIO_AUTONOMY
	if int(cur.get("player_gen", -1)) >= 0:
		next_owner = "player"
		next_prio = PRIO_PLAYER
	elif not (cur.get("agent_leases", {}) as Dictionary).is_empty():
		next_owner = "agent"
		next_prio = PRIO_AGENT
	cur["owner"] = next_owner
	cur["prio"] = next_prio
	cur["gen"] = int(cur.get("gen", 0)) + 1
	control[cid] = cur
	if next_owner == "autonomy" and prev_owner != "autonomy":
		_plan_for_hour(cid, day_key, clock_hour, world_seed, tile_map)


func claim(vid: String, owner: String, lease_id: String = "") -> Dictionary:
	var cid := vid.strip_edges().to_lower()
	var req_p := _prio_for(owner)
	var cur := _ensure_ctrl(cid)
	var next_gen := int(cur.get("gen", 0)) + 1
	if owner == "player":
		cur["player_gen"] = next_gen
		cur["owner"] = "player"
		cur["prio"] = PRIO_PLAYER
		cur["gen"] = next_gen
		control[cid] = cur
		return {"ok": true, "owner": "player", "gen": next_gen}
	if owner == "agent":
		var lid := lease_id if not lease_id.is_empty() else "__default_agent__"
		var leases: Dictionary = (cur.get("agent_leases", {}) as Dictionary).duplicate()
		leases[lid] = next_gen
		cur["agent_leases"] = leases
		cur["gen"] = next_gen
		if int(cur.get("player_gen", -1)) < 0:
			cur["owner"] = "agent"
			cur["prio"] = PRIO_AGENT
			control[cid] = cur
			return {"ok": true, "owner": "agent", "gen": next_gen, "lease_id": lid}
		# Player holds higher priority right now; lease is still tracked so player release falls back to agent!
		control[cid] = cur
		return {"ok": false, "queued_under_player": true, "owner": "player", "gen": next_gen, "lease_id": lid}
	if req_p < int(cur.get("prio", PRIO_AUTONOMY)):
		return {"ok": false, "owner": String(cur["owner"]), "gen": int(cur["gen"])}
	cur["owner"] = "autonomy"
	cur["prio"] = PRIO_AUTONOMY
	cur["gen"] = next_gen
	control[cid] = cur
	return {"ok": true, "owner": "autonomy", "gen": next_gen}


func release(vid: String, owner: String, gen: int = -1, clock_hour: int = 10, day_key: int = 0, world_seed: int = 101, tile_map: IsleTileMapScript = null, lease_id: String = "") -> bool:
	var cid := vid.strip_edges().to_lower()
	if not control.has(cid):
		return false
	var cur := control[cid] as Dictionary
	if owner == "player":
		var pgen := int(cur.get("player_gen", -1))
		if pgen < 0:
			return false
		if gen >= 0 and pgen != gen:
			return false
		cur["player_gen"] = -1
		_recompute_effective_owner(cid, cur, clock_hour, day_key, world_seed, tile_map)
		return true
	if owner == "agent":
		var leases: Dictionary = (cur.get("agent_leases", {}) as Dictionary).duplicate()
		if leases.is_empty():
			return false
		if not lease_id.is_empty():
			if not leases.has(lease_id):
				return false
			if gen >= 0 and int(leases[lease_id]) != gen:
				return false
			leases.erase(lease_id)
		elif gen >= 0:
			var matched_k := ""
			for lk in leases.keys():
				if int(leases[lk]) == gen:
					matched_k = String(lk); break
			if matched_k.is_empty():
				return false
			leases.erase(matched_k)
		else:
			if leases.has("__default_agent__"):
				leases.erase("__default_agent__")
			else:
				leases.clear()
		cur["agent_leases"] = leases
		_recompute_effective_owner(cid, cur, clock_hour, day_key, world_seed, tile_map)
		return true
	return false


func is_gen_current(vid: String, gen: int) -> bool:
	var cid := vid.strip_edges().to_lower()
	return int((control.get(cid, {}) as Dictionary).get("gen", -1)) == gen


func get_owner(vid: String) -> String:
	var cid := vid.strip_edges().to_lower()
	return String((control.get(cid, {}) as Dictionary).get("owner", "autonomy"))


func get_activity_label(vid: String, compact: bool = false) -> String:
	var cid := vid.strip_edges().to_lower()
	var p := plans.get(cid, {}) as Dictionary
	var act: Dictionary = p.get("activity", ACTIVITIES[0]) as Dictionary
	return String(act.get("short" if compact else "label", "广场漫步"))


func on_agent_lease_acquired(vid: String, lease_id: String = "") -> int:
	var r := claim(vid, "agent", lease_id)
	return int(r.get("gen", -1))


func on_agent_lease_ended(vid: String, clock_hour: int, day_key: int, world_seed: int, tile_map: IsleTileMapScript, lease_id: String = "") -> bool:
	return release(vid, "agent", -1, clock_hour, day_key, world_seed, tile_map, lease_id)


func _plan_for_hour(cid: String, day_key: int, clock_hour: int, world_seed: int, tile_map: IsleTileMapScript) -> void:
	var rng := IsleRngScript.for_stream(world_seed, "routine_%s" % cid, day_key * 24 + posmod(clock_hour, 24))
	var act: Dictionary = ACTIVITIES[rng.randi_range(0, ACTIVITIES.size() - 1)]
	var target := Vector2i(56, 63)
	if tile_map != null:
		var po := tile_map.get_plaza_origin()
		for _i in range(24):
			var tx := clampi(po.x + rng.randi_range(-12, 14), 10, IsleTileMapScript.WIDTH - 12)
			var tz := clampi(po.y + rng.randi_range(-8, 12), 12, IsleTileMapScript.HEIGHT - 12)
			if tile_map.get_walkable_land(tx, tz):
				target = Vector2i(tx, tz)
				break
	plans[cid] = {
		"day_key": day_key,
		"slot_hour": clock_hour,
		"activity": act,
		"target_cell": target,
		"waypoint_timer": rng.randf_range(4.0, 9.0),
	}


func tick(delta: float, villagers: Variant, world_props: Variant, tile_map: IsleTileMapScript, clock_hour: int, day_key: int, world_seed: int) -> void:
	if villagers == null or tile_map == null:
		return
	var ros: Dictionary = villagers.get("roster") as Dictionary
	for vid_k in ros.keys():
		var cid := String(vid_k).strip_edges().to_lower()
		if not control.has(cid):
			control[cid] = {"owner": "autonomy", "prio": PRIO_AUTONOMY, "gen": 1}
		if get_owner(cid) != "autonomy":
			continue
		if world_props != null and world_props.has_method("is_concert_spectator") and bool(world_props.call("is_concert_spectator", cid)):
			continue
		var p := plans.get(cid, {}) as Dictionary
		if p.is_empty() or int(p.get("day_key", -1)) != day_key or int(p.get("slot_hour", -1)) != clock_hour:
			_plan_for_hour(cid, day_key, clock_hour, world_seed, tile_map)
			p = plans[cid] as Dictionary

		# Gently stroll villager actor toward target cell & show cozy periodic emotion bubbles!
		if world_props != null and world_props.has_method("get_npc_actor"):
			var actor: ValleyResidentActor = world_props.call("get_npc_actor", cid) as ValleyResidentActor
			if actor != null and is_instance_valid(actor):
				var tgt_c: Vector2i = p["target_cell"] as Vector2i
				var tgt_w := tile_map.cell_center_world(tgt_c.x, tgt_c.y)
				var d2 := Vector2(tgt_w.x - actor.current_anchor_pos.x, tgt_w.z - actor.current_anchor_pos.z)
				var dist := d2.length()
				if dist > 0.35:
					var dir := d2.normalized()
					var spd := 1.45
					var step := minf(dist, spd * delta)
					var next_p := Vector3(actor.current_anchor_pos.x + dir.x * step, 0.0, actor.current_anchor_pos.z + dir.y * step)
					next_p.y = tile_map.world_surface_y(next_p.x, next_p.z)
					actor.apply_driven_motion(next_p, dir, step / maxf(delta, 0.001), delta)
				else:
					var wt := float(p.get("waypoint_timer", 5.0)) - delta
					if wt <= 0.0:
						var act_d: Dictionary = p.get("activity", ACTIVITIES[0]) as Dictionary
						actor.show_pixel_bubble(String(act_d.get("bubble", "sparkle")), "", 2.0)
						_plan_for_hour(cid, day_key, clock_hour + 1, world_seed + int(Time.get_ticks_msec() % 97), tile_map)
						(plans[cid] as Dictionary)["slot_hour"] = clock_hour
					else:
						p["waypoint_timer"] = wt
						plans[cid] = p
