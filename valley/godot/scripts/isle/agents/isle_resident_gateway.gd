extends "res://scripts/valley_resident_gateway.gd"
class_name IsleResidentGateway
## AI-Native External Resident Agent Gateway for MaiValley ACNH Isle mode (loopback 127.0.0.1:19780).
## Subclasses ValleyResidentGateway for 100% protocol/SDK/security parity while adding Isle living verbs
## AND procedural 3D item/furniture creation (`create_ugc_item`) backed by IsleUgcValidator (S0-S7) & IsleUgcRegistry!

const IsleUgcValidatorScript = preload("res://scripts/isle/agents/isle_ugc_validator.gd")
const IsleUgcRegistryScript = preload("res://scripts/isle/agents/isle_ugc_registry.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleWeatherScript = preload("res://scripts/isle/world/isle_weather.gd")
const IsleTailorScript = preload("res://scripts/isle/facilities/isle_tailor.gd")

const ISLE_VERBS: PackedStringArray = [
	"create_ugc_item",
	"fish",
	"water_flower",
	"shake_tree",
	"react",
	"donate_project",
	"gift_player",
]

var isle_kernel: Node = null
var _active_req_id: String = ""
var _active_req_epoch: int = 1
var _allow_kernel_listen: bool = false
var _place_seq: int = 0


func setup_isle(p_kernel: Node) -> void:
	isle_kernel = p_kernel
	if p_kernel != null:
		world_session = p_kernel.get("session")
		var game_ref: Variant = p_kernel.get("game")
		if game_ref is Control:
			main_ctrl = game_ref as Control
		if game_ref != null:
			var sl: Variant = game_ref.get("scene_loader")
			if sl is ValleySceneLoader:
				scene_loader = sl as ValleySceneLoader


func _is_verb_allowed(verb: String) -> bool:
	return (verb in ALLOWED_VERBS) or (verb in ISLE_VERBS)


func start_listening(p_port: int = DEFAULT_PORT) -> bool:
	## P1-05: Refuse implicit auto-listen from ValleyResidentGateway.import_state() when Kernel owns lifecycle!
	if not _allow_kernel_listen:
		return true
	return super.start_listening(p_port)


func start_listening_from_kernel(p_port: int = DEFAULT_PORT) -> bool:
	_allow_kernel_listen = true
	var ok_l := super.start_listening(p_port)
	_allow_kernel_listen = false
	return ok_l


func _handle_action_submit(cd: Dictionary, bound_cid: String, params: Dictionary, now_ms: int) -> Dictionary:
	var prev_id := _active_req_id
	var prev_ep := _active_req_epoch
	var cur_id := String(params.get("request_id", ""))
	var cur_ep := int(params.get("epoch", get_world_epoch()))
	_active_req_id = cur_id
	_active_req_epoch = cur_ep
	var p_use := params.duplicate(true)
	if not cur_id.is_empty():
		var a_in: Dictionary = (p_use.get("args", {}) as Dictionary).duplicate(true) if p_use.get("args") is Dictionary else {}
		a_in["__req_ctx"] = {"request_id": cur_id, "epoch": cur_ep}
		p_use["args"] = a_in
	var res := super._handle_action_submit(cd, bound_cid, p_use, now_ms)
	_active_req_id = prev_id
	_active_req_epoch = prev_ep
	return res


func _extract_req_ctx(args: Dictionary) -> Dictionary:
	var ctx: Variant = args.get("__req_ctx", null)
	if ctx is Dictionary:
		var cd := ctx as Dictionary
		return {"request_id": String(cd.get("request_id", _active_req_id)), "epoch": int(cd.get("epoch", _active_req_epoch))}
	return {"request_id": _active_req_id, "epoch": _active_req_epoch}


func _commit_req_id_for(cid: String, ctx: Dictionary) -> String:
	var rid := String(ctx.get("request_id", "")).strip_edges()
	if rid.is_empty():
		return ""
	return "gw:%s:%d:%s" % [cid, int(ctx.get("epoch", 1)), rid]


func _record_receipt(cid_l: String, req_epoch: int, req_id: String, method: String, fingerprint: String, result: Dictionary) -> void:
	# Opus §1.5: strip heavy `preview` payload before storing in persisted gateway receipts!
	var compact := result.duplicate(true)
	if compact.has("preview"):
		compact.erase("preview")
	super._record_receipt(cid_l, req_epoch, req_id, method, fingerprint, compact)


func _find_actor(cid_l: String) -> ValleyResidentActor:
	if isle_kernel != null and isle_kernel.get("world_props") != null:
		var wp: Node = isle_kernel.get("world_props")
		if wp.has_method("get_npc_actor"):
			var a: Variant = wp.call("get_npc_actor", cid_l)
			if a is ValleyResidentActor and is_instance_valid(a):
				return a as ValleyResidentActor
	return super._find_actor(cid_l)


func _handle_observe(bound_cid: String) -> Dictionary:
	var base := super._handle_observe(bound_cid)
	if not bool(base.get("ok", false)) or isle_kernel == null:
		return base
	var cid := bound_cid.strip_edges().to_lower()
	var vil: Variant = isle_kernel.get("villagers")
	var clk: Variant = isle_kernel.get("clock")
	var ugc: Variant = isle_kernel.get("ugc_registry")
	var tour: Variant = isle_kernel.get("mystery_tour")
	var vis: Variant = isle_kernel.get("visitors")
	var shp: Variant = isle_kernel.get("shop")
	var tlr: Variant = isle_kernel.get("tailor")
	var th: Variant = isle_kernel.get("town_hall")
	var iev: Variant = isle_kernel.get("island_eval")
	var con: Variant = isle_kernel.get("concert")
	var hev: Variant = isle_kernel.get("home_eval")
	var sess_o: Variant = isle_kernel.get("session")
	var dk := int(clk.call("get_current_day_key")) if clk != null else 0
	var hw_dk := int(clk.get("high_water_day_key")) if clk != null else dk
	var dt_o: Dictionary = clk.call("get_datetime") as Dictionary if clk != null else {}
	var hr_o := int(dt_o.get("hour", 10))
	var hemi_o := String(clk.get("hemisphere")) if clk != null else "north"
	var wseed_o := int(sess_o.get("world_seed")) if sess_o != null else 101
	var rb_o := bool(clk.call("is_clock_rolled_back")) if (clk != null and clk.has_method("is_clock_rolled_back")) else false
	var perf_o := int(isle_kernel.get("_live_song_steps_left")) > 0 if isle_kernel != null else false
	var vis_today: Array = vis.call("get_visitors_today", dk, hw_dk, hr_o) as Array if (vis != null and vis.has_method("get_visitors_today")) else []
	if con != null and con.has_method("is_xian_on_plaza") and bool(con.call("is_xian_on_plaza", dk, hw_dk, hr_o, rb_o, perf_o)):
		if not vis_today.has("musician_xian"):
			vis_today.append("musician_xian")
	var winfo_o := IsleWeatherScript.day(wseed_o, dk, hemi_o)
	var t_open := (tlr != null and int(tlr.get("stage")) >= IsleTailorScript.STAGE_OPEN and IsleTailorScript.is_open_at_hour(hr_o, th))
	var isle_obs := {
		"day_key": dk,
		"player_away": bool(tour != null and bool(tour.get("is_active"))),
		"ugc_remaining_today": int(ugc.call("get_remaining_quota", cid, dk)) if ugc != null else 0,
		"visitors_today": vis_today,
		"starry_night": int(winfo_o.get("meteor", 0)) > 0,
		"shop_tier": int(shp.get("stage")) if shp != null else 0,
		"tailor_open": t_open,
		"island_stars": int(iev.get("cached_stars")) if iev != null else 1,
		"concert_tonight": bool(con != null and con.has_method("is_concert_window_open") and bool(con.call("is_concert_window_open", dk, hw_dk, hr_o, rb_o))),
		"island_designer_unlocked": bool(iev != null and bool(iev.get("island_designer_unlocked"))),
		"hha_last_rank": String(hev.get("last_rank")) if hev != null else "",
	}
	if vil != null:
		var ros: Dictionary = vil.get("roster") as Dictionary
		if ros.has(cid):
			var vr: Dictionary = ros[cid] as Dictionary
			isle_obs["friendship"] = int(vr.get("friendship", 25))
			isle_obs["inventory"] = (vr.get("inventory", []) as Array).duplicate(true)
			isle_obs["ugc_crafted"] = (vr.get("ugc_crafted", []) as Array).duplicate(true)
			isle_obs["favor"] = (vr.get("favor", {}) as Dictionary).duplicate(true)
	base["isle"] = isle_obs
	return base


func _precheck_persisted_receipt(sess: Variant, cid: String, op_name: String, ctx: Dictionary, req_args: Dictionary) -> Dictionary:
	## P1-06: Checks persisted IsleSession receipts BEFORE any mutable pre-checks (quota/flower/budget/inventory)
	## so post-reboot retries with identical (request_id, args) ALWAYS replay cleanly with replayed=true!
	var rid := _commit_req_id_for(cid, ctx)
	if rid.is_empty() or sess == null or not sess.has_method("lookup_receipt"):
		return {"found": false}
	return sess.call("lookup_receipt", cid, op_name, rid, req_args) as Dictionary


func _execute_resident_verb(bound_cid: String, verb: String, args: Dictionary) -> Dictionary:
	if isle_kernel == null:
		return super._execute_resident_verb(bound_cid, verb, args)
	var cid := bound_cid.strip_edges().to_lower()
	var aut: Variant = isle_kernel.get("autonomy")
	if aut != null and aut.has_method("get_owner") and String(aut.call("get_owner", cid)) == "player":
		return {"ok": false, "reason": "player_priority_active"}
	var tour: Variant = isle_kernel.get("mystery_tour")
	var player_away: bool = (tour != null and bool(tour.get("is_active")))

	match verb:
		"create_ugc_item":
			return _exec_create_ugc_item(cid, args)
		"gift_player":
			if player_away:
				return {"ok": false, "reason": "player_away"}
			return _exec_gift_player(cid, args)
		"react", "emote":
			var emo := String(args.get("reaction", args.get("emote", "sparkle"))).strip_edges().to_lower()
			var act := _find_actor(cid)
			if act != null:
				act.show_pixel_bubble(emo if not emo.is_empty() else "sparkle", "", 2.4)
				act.trigger_greet_hop()
			return {"ok": true, "emote": emo}
		"say":
			var txt := String(args.get("text", "")).strip_edges().left(60)
			var act := _find_actor(cid)
			if act != null:
				act.show_pixel_bubble("chat", txt.left(18), 3.0)
			return {"ok": true, "text": txt}
		"walk", "move_to":
			var tx := int(args.get("cx", args.get("x", -1)))
			var tz := int(args.get("cz", args.get("z", -1)))
			var tm: Variant = isle_kernel.get("tile_map")
			if tm != null and tm.call("in_bounds", tx, tz) and bool(tm.call("get_walkable_land", tx, tz)):
				var act := _find_actor(cid)
				if act != null:
					var wp: Vector3 = tm.call("cell_center_world", tx, tz) as Vector3
					act.current_anchor_pos = wp
					act.position = wp
				return {"ok": true, "cell": [tx, tz]}
			return {"ok": false, "reason": "invalid_target_cell"}
		"fish":
			var vil_f: Variant = isle_kernel.get("villagers")
			var sess_f: Variant = isle_kernel.get("session")
			var db_f: Variant = isle_kernel.get("db")
			var clk_f: Variant = isle_kernel.get("clock")
			var ctx_f := _extract_req_ctx(args)
			var req_f := {"verb": "fish"}
			var hit_f := _precheck_persisted_receipt(sess_f, cid, "agent_fish", ctx_f, req_f)
			if bool(hit_f.get("found", false)):
				if bool(hit_f.get("conflict", false)):
					return {"ok": false, "reason": "request_id_conflict"}
				return hit_f["result"] as Dictionary
			if vil_f == null or sess_f == null or not (vil_f.get("roster") as Dictionary).has(cid):
				return {"ok": false, "reason": "not_resident"}
			var act := _find_actor(cid)
			var dk_f := int(clk_f.call("get_current_day_key")) if clk_f != null else 0
			var fish_pool: Array = db_f.get("fish") as Array if db_f != null else []
			var caught_id := "fish_crucian_carp"
			if not fish_pool.is_empty():
				var idx_f := posmod(cid.hash() + dk_f * 13 + int(sess_f.get("world_revision")), fish_pool.size())
				caught_id = String((fish_pool[idx_f] as Dictionary).get("id", "fish_crucian_carp"))
			var f_res: Dictionary = sess_f.call("commit_op", cid, "agent_fish", func() -> Dictionary:
				var add_r: Dictionary = vil_f.call("add_item_to_villager_inventory", cid, caught_id, false) as Dictionary
				if not bool(add_r.get("ok", false)):
					return add_r
				add_r["caught_id"] = caught_id
				return add_r
			, _commit_req_id_for(cid, ctx_f), req_f) as Dictionary
			if bool(f_res.get("ok", false)) and not bool(f_res.get("replayed", false)) and act != null:
				act.show_pixel_bubble("fish", "", 2.4)
			return f_res
		"water_flower":
			var vil_w: Variant = isle_kernel.get("villagers")
			var tm_w: Variant = isle_kernel.get("tile_map")
			var sess_w: Variant = isle_kernel.get("session")
			var ctx_w := _extract_req_ctx(args)
			var req_w := {"verb": "water_flower"}
			var hit_w := _precheck_persisted_receipt(sess_w, cid, "agent_water_flower", ctx_w, req_w)
			if bool(hit_w.get("found", false)):
				if bool(hit_w.get("conflict", false)):
					return {"ok": false, "reason": "request_id_conflict"}
				return hit_w["result"] as Dictionary
			if vil_w == null or tm_w == null or sess_w == null or not (vil_w.get("roster") as Dictionary).has(cid):
				return {"ok": false, "reason": "not_resident"}
			var target_fpid := ""
			var pls_w: Dictionary = tm_w.get("placements") as Dictionary
			var pkeys_w := pls_w.keys()
			pkeys_w.sort()
			for pk in pkeys_w:
				var pd := pls_w[pk] as Dictionary
				if String(pd.get("kind", "")) == "flower":
					var fmeta: Dictionary = pd.get("meta", {}) as Dictionary
					if not bool(fmeta.get("watered_today", false)):
						target_fpid = String(pk); break
			if target_fpid.is_empty():
				return {"ok": false, "reason": "no_unwatered_flower"}
			var w_res: Dictionary = sess_w.call("commit_op", cid, "agent_water_flower", func() -> Dictionary:
				var fcopy: Dictionary = (pls_w[target_fpid] as Dictionary).duplicate(true)
				var fm: Dictionary = (fcopy.get("meta", {}) as Dictionary).duplicate(true)
				fm["watered_today"] = true
				fcopy["meta"] = fm
				fcopy.erase("watered")
				if not bool(tm_w.call("update_placement", target_fpid, fcopy)):
					return {"ok": false, "reason": "map_write_fenced"}
				return {"ok": true, "activity": "water_flower", "flower_pid": target_fpid}
			, _commit_req_id_for(cid, ctx_w), req_w) as Dictionary
			if bool(w_res.get("ok", false)) and not bool(w_res.get("replayed", false)):
				var act := _find_actor(cid)
				if act != null: act.show_pixel_bubble("water", "", 2.4)
			return w_res
		"shake_tree":
			var vil_t: Variant = isle_kernel.get("villagers")
			var tm_t: Variant = isle_kernel.get("tile_map")
			var sess_t: Variant = isle_kernel.get("session")
			var ctx_t := _extract_req_ctx(args)
			var req_t := {"verb": "shake_tree"}
			var hit_t := _precheck_persisted_receipt(sess_t, cid, "agent_shake_tree", ctx_t, req_t)
			if bool(hit_t.get("found", false)):
				if bool(hit_t.get("conflict", false)):
					return {"ok": false, "reason": "request_id_conflict"}
				return hit_t["result"] as Dictionary
			if vil_t == null or tm_t == null or sess_t == null or not (vil_t.get("roster") as Dictionary).has(cid):
				return {"ok": false, "reason": "not_resident"}
			var target_tpid := ""
			var pls_t: Dictionary = tm_t.get("placements") as Dictionary
			var pkeys_t := pls_t.keys()
			pkeys_t.sort()
			for pk in pkeys_t:
				var pd := pls_t[pk] as Dictionary
				if String(pd.get("kind", "")) in ["hardwood_tree", "cedar_tree", "fruit_tree"]:
					target_tpid = String(pk); break
			if target_tpid.is_empty():
				return {"ok": false, "reason": "no_tree"}
			var t_res: Dictionary = sess_t.call("commit_op", cid, "agent_shake_tree", func() -> Dictionary:
				var add_t: Dictionary = vil_t.call("add_item_to_villager_inventory", cid, "tree_branch", false) as Dictionary
				if not bool(add_t.get("ok", false)):
					return add_t
				add_t["tree_pid"] = target_tpid
				return add_t
			, _commit_req_id_for(cid, ctx_t), req_t) as Dictionary
			if bool(t_res.get("ok", false)) and not bool(t_res.get("replayed", false)):
				var act := _find_actor(cid)
				if act != null: act.show_pixel_bubble("leaf", "", 2.2)
			return t_res
		"donate_project":
			var con: Variant = isle_kernel.get("construction")
			var vil_d: Variant = isle_kernel.get("villagers")
			var clk_d: Variant = isle_kernel.get("clock")
			var raw_bells: Variant = args.get("bells", 0)
			if not (raw_bells is int or raw_bells is float) or int(raw_bells) <= 0:
				return {"ok": false, "reason": "invalid_amount"}
			var amt := int(raw_bells)
			var sess: Variant = isle_kernel.get("session")
			var ctx_d := _extract_req_ctx(args)
			var req_d := {"verb": "donate_project", "bells": amt}
			var hit_d := _precheck_persisted_receipt(sess, cid, "agent_donate_project", ctx_d, req_d)
			if bool(hit_d.get("found", false)):
				if bool(hit_d.get("conflict", false)):
					return {"ok": false, "reason": "request_id_conflict"}
				return hit_d["result"] as Dictionary
			var proj: Dictionary = con.get("active_project") as Dictionary if con != null else {}
			if proj.is_empty():
				return {"ok": false, "reason": "no_active_project"}
			if amt > 2000:
				return {"ok": false, "reason": "exceeds_villager_daily_budget"}
			var dk_d := int(clk_d.call("get_current_day_key")) if clk_d != null else 0
			var c_res: Dictionary = sess.call("commit_op", cid, "agent_donate_project", func() -> Dictionary:
				var cur_p: Dictionary = (con.get("active_project") as Dictionary).duplicate(true)
				if cur_p.is_empty():
					return {"ok": false, "reason": "no_active_project"}
				var cost := int(cur_p.get("cost", 98000))
				var don := int(cur_p.get("donated", 0))
				if don >= cost:
					return {"ok": false, "reason": "already_funded"}
				var add_v := mini(amt, cost - don)
				if vil_d == null:
					return {"ok": false, "reason": "villagers_unavailable"}
				var b_res: Dictionary = vil_d.call("spend_villager_daily_budget", cid, dk_d, add_v) as Dictionary
				if not bool(b_res.get("ok", false)):
					return b_res
				cur_p["donated"] = don + add_v
				con.set("active_project", cur_p)
				return {"ok": true, "donated_added": add_v, "donated_total": int(cur_p["donated"]), "cost": cost, "budget_remaining": int(b_res.get("remaining", 0))}
			, _commit_req_id_for(cid, ctx_d), req_d) as Dictionary
			return c_res
		"place_item":
			return _exec_place_item(cid, args)
		"offer_item":
			if player_away:
				return {"ok": false, "reason": "player_away"}
			return _exec_gift_player(cid, args)
		"post_letter":
			var mb: Variant = isle_kernel.get("mailbox")
			var clk: Variant = isle_kernel.get("clock")
			var db: Variant = isle_kernel.get("db")
			var sess: Variant = isle_kernel.get("session")
			if mb == null or sess == null:
				return {"ok": false, "reason": "mailbox_unavailable"}
			var body := String(args.get("body", "")).strip_edges().left(240)
			if body.is_empty():
				return {"ok": false, "reason": "empty_body"}
			var title := String(args.get("title", "来自岛民伙伴的来信")).strip_edges().left(32)
			var sender_nm := String(db.call("get_npc_name", cid)) if db != null else cid
			var dk := int(clk.call("get_current_day_key")) if clk != null else 0
			var ctx_l := _extract_req_ctx(args)
			return sess.call("commit_op", cid, "agent_post_letter", func() -> Dictionary:
				var l := mb.call("deliver_letter", sender_nm, title, body, dk) as Dictionary
				return {"ok": true, "mail_id": String(l.get("id", ""))}
			, _commit_req_id_for(cid, ctx_l), {"verb": "post_letter", "title": title, "body": body}) as Dictionary
		"idle", "stop", "stop_activity", "wait", "stand":
			return {"ok": true, "state": "idle"}
	return super._execute_resident_verb(bound_cid, verb, args)


func _exec_create_ugc_item(cid: String, args: Dictionary) -> Dictionary:
	## Opus §1.5 Full AI Procedural 3D Item Creation Pipeline:
	##   1. Check daily/island quota
	##   2. Static + CPU Raster Validate (S0-S7) — stop here if dry_run!
	##   3. Write content-addressed side file BEFORE commit
	##   4. Commit atomically via session.commit_op with session-level `gw:` request_id
	##   5. Queue 48x48 3D thumbnail & emit resident event `ugc_created`!
	var ugc: Variant = isle_kernel.get("ugc_registry")
	var vil: Variant = isle_kernel.get("villagers")
	var clk: Variant = isle_kernel.get("clock")
	var sess: Variant = isle_kernel.get("session")
	var cat: ValleyCatalog = null
	if isle_kernel.get("game") != null:
		cat = isle_kernel.get("game").get("catalog") as ValleyCatalog
	if cat == null and isle_kernel.get("thumb_baker") != null:
		cat = isle_kernel.get("thumb_baker").get("catalog") as ValleyCatalog
	if cat == null:
		cat = ValleyCatalog.new()
		cat.load_all()
	if ugc == null or sess == null:
		return {"ok": false, "reason": "ugc_registry_unavailable"}
	var dk := int(clk.call("get_current_day_key")) if clk != null else 0
	var dry_run := bool(args.get("dry_run", false))
	var ctx_u := _extract_req_ctx(args)
	if dry_run:
		var hit_dry := _precheck_persisted_receipt(sess, cid, "ugc_create", ctx_u, {"verb": "create_ugc_item", "dry_run": true})
		if bool(hit_dry.get("found", false)):
			return {"ok": false, "reason": "request_id_conflict"}
	var val := IsleUgcValidatorScript.validate(cat, args)
	if not bool(val.get("ok", false)):
		if not dry_run:
			var hit_inv := _precheck_persisted_receipt(sess, cid, "ugc_create", ctx_u, {"verb": "create_ugc_item", "__invalid__": true})
			if bool(hit_inv.get("found", false)):
				return {"ok": false, "reason": "request_id_conflict"}
		else:
			val["dry_run"] = true
		return val
	if dry_run:
		return {
			"ok": true,
			"dry_run": true,
			"item_id": String(val["item_id"]),
			"aabb": val["aabb"],
			"triangle_count": int(val["triangle_count"]),
			"preview": val["preview"],
			"warnings": val.get("warnings", []),
		}

	var bp_hash := String(val["bp_hash"])
	var pre_iid := String(val["item_id"])
	var req_u := {"verb": "create_ugc_item", "name": String(val["name"]), "bp_hash": bp_hash, "item_id": pre_iid}
	var hit_u := _precheck_persisted_receipt(sess, cid, "ugc_create", ctx_u, req_u)
	if bool(hit_u.get("found", false)):
		if bool(hit_u.get("conflict", false)):
			return {"ok": false, "reason": "request_id_conflict"}
		var rep_u := (hit_u["result"] as Dictionary).duplicate(true)
		rep_u["aabb"] = val["aabb"]
		rep_u["triangle_count"] = int(val["triangle_count"])
		rep_u["preview"] = val["preview"]
		rep_u["warnings"] = val.get("warnings", [])
		return rep_u

	if bool(sess.get("read_only")) or bool(sess.get("commit_unknown_locked")):
		return {"ok": false, "reason": "read_only_session"}
	if vil == null or not (vil.get("roster") as Dictionary).has(cid):
		return {"ok": false, "reason": "not_resident"}
	if int(ugc.call("get_remaining_quota", cid, dk)) <= 0:
		return {"ok": false, "reason": "daily_ugc_quota_exceeded"}
	var vr_pre: Dictionary = (vil.get("roster") as Dictionary)[cid] as Dictionary
	if (vr_pre.get("inventory", []) as Array).size() >= 8:
		return {"ok": false, "reason": "villager_inventory_full"}
	var ugc_defs: Dictionary = ugc.get("defs") as Dictionary
	var already_defined := ugc_defs.has(pre_iid)
	if already_defined:
		if String((ugc_defs[pre_iid] as Dictionary).get("bp_hash", "")) != bp_hash:
			return {"ok": false, "reason": "ugc_id_collision"}
	else:
		var sf_res: Dictionary = ugc.call("write_blueprint_side_file", bp_hash, val["bp"] as Dictionary) as Dictionary
		if not bool(sf_res.get("ok", false)):
			return sf_res

	var commit_req_id := _commit_req_id_for(cid, ctx_u)
	var c_res: Dictionary = sess.call("commit_op", cid, "ugc_create", func() -> Dictionary:
		var reg_r: Dictionary = ugc.call("register_validated_creation", val, cid, dk) as Dictionary
		if not bool(reg_r.get("ok", false)):
			return reg_r
		var iid := String(reg_r["item_id"])
		var inv_r: Dictionary = vil.call("add_item_to_villager_inventory", cid, iid, true) as Dictionary
		if not bool(inv_r.get("ok", false)):
			return inv_r
		return {"ok": true, "item_id": iid, "deduped": bool(reg_r.get("deduped", false))}
	, commit_req_id, req_u) as Dictionary

	if not bool(c_res.get("ok", false)):
		return c_res
	var item_id := String(c_res["item_id"])
	ugc.call("publish_runtime_item", item_id)
	var tb: Variant = isle_kernel.get("thumb_baker")
	if tb != null and tb.has_method("queue_bake_item"):
		tb.call("queue_bake_item", item_id, "")
	if not bool(c_res.get("replayed", false)):
		notify_resident_event(cid, "ugc_created", {"item_id": item_id, "name": String(val["name"])})
	return {
		"ok": true,
		"item_id": item_id,
		"deduped": bool(c_res.get("deduped", false)),
		"replayed": bool(c_res.get("replayed", false)),
		"aabb": val["aabb"],
		"triangle_count": int(val["triangle_count"]),
		"preview": val["preview"],
		"warnings": val.get("warnings", []),
	}


func _exec_place_item(cid: String, args: Dictionary) -> Dictionary:
	var item_id := String(args.get("item_id", "")).strip_edges()
	var cx := int(args.get("cx", -1))
	var cz := int(args.get("cz", -1))
	var vil: Variant = isle_kernel.get("villagers")
	var tm: Variant = isle_kernel.get("tile_map")
	var db: Variant = isle_kernel.get("db")
	var sess: Variant = isle_kernel.get("session")
	if vil == null or tm == null or db == null or sess == null or item_id.is_empty():
		return {"ok": false, "reason": "invalid_args"}
	var idef: Dictionary = db.call("get_item", item_id) as Dictionary
	if idef.is_empty():
		return {"ok": false, "reason": "unknown_item"}
	var fp_a: Array = idef.get("fp", [2, 2]) as Array
	var w_t := maxi(1, int(ceil(float(int(fp_a[0]) if fp_a.size() >= 1 else 2) * 0.5)))
	var h_t := maxi(1, int(ceil(float(int(fp_a[1]) if fp_a.size() >= 2 else 2) * 0.5)))
	var blk := String(idef.get("place", "floor")) != "rug"
	var ctx_p := _extract_req_ctx(args)
	var req_p := {"verb": "place_item", "item_id": item_id, "cx": cx, "cz": cz}
	var hit_p := _precheck_persisted_receipt(sess, cid, "agent_place_item", ctx_p, req_p)
	if bool(hit_p.get("found", false)):
		if bool(hit_p.get("conflict", false)):
			return {"ok": false, "reason": "request_id_conflict"}
		return hit_p["result"] as Dictionary
	var commit_req_id := _commit_req_id_for(cid, ctx_p)
	var pres: Dictionary = sess.call("commit_op", cid, "agent_place_item", func() -> Dictionary:
		if not bool(tm.call("can_place_footprint", cx, cz, w_t, h_t, false, false)):
			return {"ok": false, "reason": "footprint_blocked"}
		if blk:
			var p_act: Variant = isle_kernel.get("player_actor")
			var istg: Variant = isle_kernel.get("interior_stage")
			var mtour: Variant = isle_kernel.get("mystery_tour")
			var player_on_main := (p_act != null) and (istg == null or not bool(istg.get("is_active"))) and (mtour == null or not bool(mtour.get("is_active")))
			if player_on_main:
				var pc_p: Vector2i = isle_kernel.call("get_player_cell") as Vector2i
				if Rect2i(cx, cz, w_t, h_t).has_point(pc_p):
					return {"ok": false, "reason": "overlaps_player"}
		var rm: Dictionary = vil.call("remove_item_from_villager_inventory", cid, item_id) as Dictionary
		if not bool(rm.get("ok", false)):
			return rm
		_place_seq += 1
		var pid := "ugc_pl_%s_%d_%d_%d_%d" % [cid, cx, cz, int(sess.get("next_seq")), _place_seq]
		if not bool(tm.call("add_placement", {"id": pid, "kind": "furniture", "item_id": item_id, "def_id": item_id, "cx": cx, "cz": cz, "w": w_t, "h": h_t, "blocking": blk, "owner": cid})):
			return {"ok": false, "reason": "placement_failed"}
		return {"ok": true, "placement_id": pid, "item_id": item_id, "cell": [cx, cz]}
	, commit_req_id, req_p) as Dictionary
	if bool(pres.get("ok", false)) and not bool(pres.get("replayed", false)):
		var nav: Variant = isle_kernel.get("tile_nav")
		var wp_n: Variant = isle_kernel.get("world_props")
		var touched_ac: Array[Vector2i] = []
		for dz_a in range(h_t):
			for dx_a in range(w_t):
				var ac_t := IsleTileMapScript.cell_to_acre(cx + dx_a, cz + dz_a)
				if not touched_ac.has(ac_t):
					touched_ac.append(ac_t)
		if nav != null and nav.has_method("patch_acres"):
			nav.call("patch_acres", touched_ac)
		var sf: Variant = isle_kernel.get("sea_field")
		if sf != null and sf.has_method("rebuild"):
			sf.call("rebuild", tm, nav)
		if wp_n != null and wp_n.has_method("sync_active_props") and not touched_ac.is_empty():
			wp_n.call("sync_active_props", touched_ac[0], 1, true)
	return pres


func _exec_gift_player(cid: String, args: Dictionary) -> Dictionary:
	## Moves an item (including AI-crafted 3D UGC furniture!) from villager inventory -> player pockets or mailbox!
	var item_id := String(args.get("item_id", "")).strip_edges()
	var note := String(args.get("note", "这是我为你亲手打造的心意礼物，快摆进屋里看看吧！")).strip_edges().left(160)
	var vil: Variant = isle_kernel.get("villagers")
	var pk: Variant = isle_kernel.get("pockets")
	var mb: Variant = isle_kernel.get("mailbox")
	var db: Variant = isle_kernel.get("db")
	var clk: Variant = isle_kernel.get("clock")
	var sess: Variant = isle_kernel.get("session")
	if vil == null or sess == null or item_id.is_empty():
		return {"ok": false, "reason": "invalid_args"}
	var sender_nm := String(db.call("get_npc_name", cid)) if db != null else cid
	var item_nm := String(db.call("get_item_name", item_id)) if db != null else item_id
	var dk := int(clk.call("get_current_day_key")) if clk != null else 0
	var ctx_g := _extract_req_ctx(args)
	var commit_req_id := _commit_req_id_for(cid, ctx_g)
	return sess.call("commit_op", cid, "agent_gift_player", func() -> Dictionary:
		var rm: Dictionary = vil.call("remove_item_from_villager_inventory", cid, item_id) as Dictionary
		if not bool(rm.get("ok", false)):
			return rm
		var it_d: Dictionary = rm.get("item", {}) as Dictionary
		var var_s := String(it_d.get("variant", ""))
		var meta_d := (it_d.get("meta", {}) as Dictionary).duplicate(true)
		var dest := "pockets"
		if pk != null and bool(pk.call("can_add", item_id, 1, var_s, meta_d)):
			pk.call("add_item", item_id, 1, -1, var_s, meta_d)
		elif mb != null:
			mb.call("deliver_letter", sender_nm, "送你的手作「%s」" % item_nm, note, dk, {"item_id": item_id, "qty": 1, "variant": var_s, "meta": meta_d})
			dest = "mailbox"
		else:
			return {"ok": false, "reason": "player_pocket_full"}
		return {"ok": true, "item_id": item_id, "delivered_to": dest}
	, commit_req_id, {"verb": "gift_player", "item_id": item_id, "note": note}) as Dictionary


func is_resident_ai_online(vid: String) -> bool:
	return _leases.has(vid.strip_edges().to_lower())


func export_state() -> Dictionary:
	return super.export_state()


func import_state(d: Dictionary) -> void:
	super.import_state(d)


func to_dict() -> Dictionary:
	return export_state()


func from_dict(d: Dictionary) -> void:
	import_state(d)


func validate_state() -> Array[String]:
	return []
