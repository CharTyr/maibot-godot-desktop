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
const IsleHouseBlueprintScript = preload("res://scripts/isle/facilities/isle_house_blueprint.gd")

const IsleVillagersScript = preload("res://scripts/isle/social/isle_villagers.gd")
const IsleVillagerAutonomyScript = preload("res://scripts/isle/agents/isle_villager_autonomy.gd")
const IsleHousekeepingScript = preload("res://scripts/isle/agents/isle_housekeeping.gd")
const Living = preload("res://scripts/isle/agents/isle_agent_living.gd")
const Navigation = preload("res://scripts/isle/agents/isle_agent_navigation.gd")
const AgentScene = preload("res://scripts/isle/agents/isle_agent_scene.gd")
const ISLE_VERBS: PackedStringArray = [
	"start_activity", "cancel_activity", "finish_activity",
	"talk", "wear", "decorate", "set_light",
	"edit_document",
	"preview_renovation",
	"propose_renovation",
	"contribute_renovation",
	"place_partner_cabin",
	"wear_design",
	"clear_design",
	"craft_diy",
	"store_item",
	"manage_pocket",
	"claim_mail",
	"buy_display",
	"sell_pocket",
	"order_display",
	"arrange_display",
	"tend",
	"eat_meal",
	"set_rest",
	"cast_line",
	"create_ugc_item",
	"fish",
	"water_flower",
	"water_crop",
	"shake_tree",
	"react",
	"donate_project",
	"gift_player",
	"celebrate_event",
]

var vision := preload("res://scripts/isle/agents/isle_agent_vision.gd").new()
var isle_kernel: Node = null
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
			if sl != null:
				scene_loader = sl


func _sync_private_chat_slot() -> void:
	if isle_kernel != null and isle_kernel.session != null:
		if private_chat.has_method("set_storage_root"):
			var root_dir := "user://isles"
			var ss: Variant = isle_kernel.get("save_store")
			if ss != null:
				var rd := String(ss.get("root_dir")).strip_edges()
				if not rd.is_empty():
					root_dir = rd
			private_chat.call("set_storage_root", root_dir)
		private_chat.set_slot(isle_kernel.session.slot_name)
	else:
		super._sync_private_chat_slot()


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


func _validate_action_submit_args(_bound_cid: String, verb: String, args: Dictionary) -> Dictionary:
	if verb in ["water_flower", "water_crop", "shake_tree", "place_partner_cabin"]:
		var tm_pre: Variant = isle_kernel.get("tile_map") if isle_kernel != null else null
		var pc_pre := _parse_optional_cell_coords(args, tm_pre)
		if not bool(pc_pre.get("ok", false)):
			return {"ok": false, "reason": String(pc_pre.get("reason", "invalid_params"))}
	return {"ok": true}


func _is_resident_busy_for_queue(cid_l: String) -> bool:
	if cid_l == "clover" and isle_kernel != null and isle_kernel.get("villagers") != null and bool(isle_kernel.villagers.get("manager_only")):
		if isle_kernel.get("hero_life") != null and isle_kernel.hero_life.busy(isle_kernel):
			return true
		if isle_kernel.get("player_controller") != null and isle_kernel.player_controller.is_moving():
			return true
	return super._is_resident_busy_for_queue(cid_l)


func _extract_req_ctx(args: Dictionary) -> Dictionary:
	var ctx: Variant = args.get("__req_ctx", null)
	if ctx is Dictionary:
		var cd := ctx as Dictionary
		return {"request_id": String(cd.get("request_id", _active_req_id)), "epoch": int(cd.get("epoch", _active_req_epoch))}
	return {"request_id": _active_req_id, "epoch": _active_req_epoch}


static func sanitize_speech_text(raw: String, max_len: int = 60) -> String:
	var out := ""
	var prev_space := true
	for i in range(raw.length()):
		var cp := raw.unicode_at(i)
		if cp == 0x0A or cp == 0x0D or cp == 0x09:
			if not prev_space:
				out += " "
				prev_space = true
			continue
		if cp < 0x20 or cp == 0x7F:
			continue
		if cp == 0x061C or cp == 0x200E or cp == 0x200F or cp == 0xFEFF:
			continue
		if (cp >= 0x202A and cp <= 0x202E) or (cp >= 0x2066 and cp <= 0x2069):
			continue
		if cp == 0x20:
			if not prev_space:
				out += " "
				prev_space = true
			continue
		out += String.chr(cp)
		prev_space = false
		if out.length() >= max_len:
			break
	return out.strip_edges().left(max_len)


func _parse_optional_cell_coords(args: Dictionary, tm: Variant) -> Dictionary:
	var has_x := args.has("cx") and args["cx"] != null
	var has_z := args.has("cz") and args["cz"] != null
	if not has_x and not has_z:
		return {"ok": true, "mode": "auto"}
	if has_x != has_z:
		return {"ok": false, "reason": "invalid_params"}
	var rx: Variant = args["cx"]
	var rz: Variant = args["cz"]
	var cx_i := -1
	var cz_i := -1
	if typeof(rx) == TYPE_INT:
		cx_i = int(rx)
	elif typeof(rx) == TYPE_FLOAT:
		var fx := float(rx)
		if is_nan(fx) or is_inf(fx) or fx != floor(fx):
			return {"ok": false, "reason": "invalid_params"}
		cx_i = int(fx)
	else:
		return {"ok": false, "reason": "invalid_params"}
	if typeof(rz) == TYPE_INT:
		cz_i = int(rz)
	elif typeof(rz) == TYPE_FLOAT:
		var fz := float(rz)
		if is_nan(fz) or is_inf(fz) or fz != floor(fz):
			return {"ok": false, "reason": "invalid_params"}
		cz_i = int(fz)
	else:
		return {"ok": false, "reason": "invalid_params"}
	if tm != null and tm.has_method("in_bounds") and not bool(tm.call("in_bounds", cx_i, cz_i)):
		return {"ok": false, "reason": "out_of_bounds"}
	if cx_i < 0 or cz_i < 0:
		return {"ok": false, "reason": "out_of_bounds"}
	return {"ok": true, "mode": "explicit", "cx": cx_i, "cz": cz_i}


func _commit_req_id_for(cid: String, ctx: Dictionary) -> String:
	var rid := String(ctx.get("request_id", "")).strip_edges()
	if rid.is_empty():
		return ""
	return "gw:%s:%d:%s" % [cid, int(ctx.get("epoch", 1)), rid]


func _record_receipt(cid_l: String, req_epoch: int, req_id: String, method: String, fingerprint: String, result: Dictionary) -> void:
	# Opus §1.5: strip heavy `preview` payload before storing in persisted gateway receipts without deep-cloning it!
	var compact := result.duplicate(false)
	if compact.has("preview"):
		compact.erase("preview")
	super._record_receipt(cid_l, req_epoch, req_id, method, fingerprint, compact)


func _find_actor(cid_l: String) -> ValleyResidentActor:
	if cid_l == "clover" and isle_kernel != null and isle_kernel.villagers != null and isle_kernel.villagers.manager_only:
		return isle_kernel.player_actor
	if isle_kernel != null and isle_kernel.get("world_props") != null:
		var wp: Node = isle_kernel.get("world_props")
		if wp.has_method("get_npc_actor"):
			var a: Variant = wp.call("get_npc_actor", cid_l)
			if a is ValleyResidentActor and is_instance_valid(a):
				return a as ValleyResidentActor
	return super._find_actor(cid_l)


func _snapshot_resident_activity(cid_l: String) -> Dictionary:
	if cid_l == "clover" and isle_kernel != null and isle_kernel.hero_life != null and not isle_kernel.hero_life.plan.is_empty():
		return isle_kernel.hero_life.status().current
	return super._snapshot_resident_activity(cid_l)


func stop_listening() -> void:
	vision.dispose_all()
	super.stop_listening()


func _exit_tree() -> void:
	super._exit_tree()
	isle_kernel = null


func reset_for_slot_change(new_slot: String = "") -> void:
	vision.dispose_all()
	super.reset_for_slot_change(new_slot)


func _drop_lease(cid_l: String, reason: String) -> Dictionary:
	vision.clear(cid_l)
	var kept := super._drop_lease(cid_l, reason)
	if isle_kernel != null and isle_kernel.villagers != null and isle_kernel.villagers.manager_only:
		_offline_state[cid_l]["journal_cursor"] = isle_kernel.villagers.life.serial
	return kept


func _build_offline_summary(cid_l: String) -> Dictionary:
	var result := super._build_offline_summary(cid_l)
	if isle_kernel == null or isle_kernel.villagers == null or not isle_kernel.villagers.manager_only:
		return result
	var life = isle_kernel.villagers.life
	var since := int(_offline_state.get(cid_l, {}).get("journal_cursor", -1))
	var first: bool = since < 0 or since > life.serial
	var facts := []
	for fact in life.recent(cid_l, 8 if first else life.HISTORY):
		if not first and fact.id <= since:
			break
		facts.push_front({"id": fact.id, "stamp": fact.stamp, "kind": fact.kind, "summary": fact.summary})
	result["isle_recap"] = {"scope": "recent" if first else "since_disconnect", "facts": facts,
		"history_gap": not first and not life.entries.is_empty() and life.entries.front().id > since + 1}
	return result


func _handle_look(cid: String, lease: String, params: Dictionary) -> Dictionary:
	if params.has("try_on"):
		if cid != "clover" or isle_kernel == null or not isle_kernel.villagers.manager_only:
			return {"ok": false, "reason": "wrong_role"}
		if not params.try_on is Dictionary:
			return {"ok": false, "reason": "invalid_params"}
		var stage = isle_kernel.interior_stage
		if stage == null or not stage.is_active or stage.site_id != isle_kernel.Cabin.SITE or stage.room_id != "clothes":
			return {"ok": false, "reason": "wrong_shop_room", "required_room": "clothes"}
		var try_args: Dictionary = params.try_on as Dictionary
		if not (try_args.get("item_id") is String) or not (try_args.get("stock_id") is String):
			return {"ok": false, "reason": "invalid_params"}
		var item_id := String(try_args["item_id"])
		var cabin = isle_kernel.villagers.cabin
		if cabin.stock.get(item_id) != String(try_args["stock_id"]):
			return {"ok": false, "reason": "sold"}
		if Living.Closet.slot_for_garment(item_id).is_empty() or cabin.sales_room(item_id) != "clothes":
			return {"ok": false, "reason": "not_wearable"}
		var cd_chk: Dictionary = vision.check_and_mark_cooldown(cid)
		if not bool(cd_chk.get("ok", false)):
			return cd_chk
		return Living.preview(isle_kernel, try_args)
	return vision.look(isle_kernel, cid, lease, params)


func _handle_journal_personal(bound_cid: String, params: Dictionary) -> Dictionary:
	if params.has("limit") and params["limit"] != null and not _is_int_like(params["limit"]):
		return _param_error("limit", "int")
	if params.has("kind") and params["kind"] != null and typeof(params["kind"]) != TYPE_STRING:
		return _param_error("kind", "string")
	if params.has("min_day") and params["min_day"] != null and not _is_int_like(params["min_day"]):
		return _param_error("min_day", "int")
	if params.has("max_day") and params["max_day"] != null and not _is_int_like(params["max_day"]):
		return _param_error("max_day", "int")
	if isle_kernel == null:
		return {"ok": false, "reason": "session_not_ready"}
	var life: Variant = isle_kernel.get("daily_life")
	if life == null and isle_kernel.get("villagers") != null:
		life = isle_kernel.villagers.get("life")
	if life == null:
		return {"ok": false, "reason": "session_not_ready"}
	var req_lim := int(params.get("limit", 24))
	var max_hist := int(life.get("HISTORY")) if life.get("HISTORY") != null else 160
	var limit := clampi(req_lim, 1, max_hist) if req_lim > 0 else max_hist
	var kind_filter := String(params.get("kind", "")).strip_edges()
	var has_day_filter := (params.has("min_day") and params["min_day"] != null) or (params.has("max_day") and params["max_day"] != null)
	var min_d := int(params.get("min_day", 0))
	var max_d := int(params.get("max_day", 2147483647))
	var all_entries: Array = life.recent(bound_cid, max_hist)
	var filtered: Array[Dictionary] = []
	for ev in all_entries:
		if not (ev is Dictionary):
			continue
		var ed := ev as Dictionary
		if not kind_filter.is_empty() and String(ed.get("kind", "")) != kind_filter:
			continue
		if has_day_filter:
			var ed_day := int(floor(float(ed.get("time", 0)) / 86400.0))
			if ed_day < min_d or ed_day > max_d:
				continue
		filtered.append(ed)
		if filtered.size() >= limit:
			break
	return {
		"ok": true,
		"char_id": bound_cid,
		"count": filtered.size(),
		"entries": filtered,
	}


func _handle_activity(bound_cid: String) -> Dictionary:
	var result := super._handle_activity(bound_cid)
	if bound_cid == "clover" and isle_kernel != null and isle_kernel.villagers.manager_only:
		result["isle_activity"] = isle_kernel.hero_life.status()
	return result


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
	var tf_o: Variant = isle_kernel.get("terraforming")
	var fg_o: Variant = isle_kernel.get("flora_genetics")
	var fm_o: Variant = isle_kernel.get("farming")
	var cf_o: Variant = isle_kernel.get("cafe")
	var sev_o: Variant = isle_kernel.get("seasonal_events")
	var aut_o: Variant = isle_kernel.get("autonomy")
	var tm_o: Variant = isle_kernel.get("tile_map")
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
	var active_ev_o: Dictionary = sev_o.call("build_public_observation", clk, isle_kernel.get("db")) as Dictionary if (sev_o != null and sev_o.has_method("build_public_observation")) else {"active": false, "id": ""}
	var ev_host_o := String(active_ev_o.get("host_id", ""))
	if bool(active_ev_o.get("active", false)) and not bool(active_ev_o.get("rolled_back", false)) and not ev_host_o.is_empty() and not (ev_host_o in ["steward_mai", "secretary_kui"]) and not vis_today.has(ev_host_o):
		vis_today.append(ev_host_o)
	var winfo_o := IsleWeatherScript.day(wseed_o, dk, hemi_o)
	var t_open := (tlr != null and int(tlr.get("stage")) >= IsleTailorScript.STAGE_OPEN and IsleTailorScript.is_open_at_hour(hr_o, th))
	var actor_cell_o := Vector2i(56, 48)
	var act_o := _find_actor(cid)
	if act_o != null and tm_o != null and tm_o.has_method("world_to_cell"):
		actor_cell_o = tm_o.call("world_to_cell", act_o.position.x, act_o.position.z) as Vector2i
	var cafe_open_o := bool(cf_o != null and bool(cf_o.get("is_open")))
	var cafe_bc: Vector2i = cf_o.get("building_cell") as Vector2i if cafe_open_o else Vector2i(-1, -1)
	var is_mgr_only := (vil != null and bool(vil.get("manager_only")))
	var isle_obs := {
		"day_key": dk,
		"player_away": bool(tour != null and bool(tour.get("is_active"))),
		"ugc_remaining_today": int(ugc.call("get_remaining_quota", cid, dk)) if ugc != null else 0,
		"visitors_today": vis_today,
		"starry_night": int(winfo_o.get("meteor", 0)) > 0,
		"unwatered_flowers_count": int(fg_o.call("count_unwatered_for_resident", tm_o, cid)) if (fg_o != null and fg_o.has_method("count_unwatered_for_resident")) else 0,
		"unwatered_crops_count": int(fm_o.call("count_unwatered_for_resident", tm_o, cid)) if (fm_o != null and fm_o.has_method("count_unwatered_for_resident")) else 0,
		"nearest_unwatered_flora": fg_o.call("peek_nearest_garden_target", tm_o, actor_cell_o, cid, 24) if (fg_o != null and fg_o.has_method("peek_nearest_garden_target")) else {},
		"active_event": active_ev_o,
	}
	if not is_mgr_only:
		isle_obs["shop_tier"] = int(shp.get("stage")) if shp != null else 0
		isle_obs["tailor_open"] = t_open
		isle_obs["concert_tonight"] = bool(con != null and con.has_method("is_concert_window_open") and bool(con.call("is_concert_window_open", dk, hw_dk, hr_o, rb_o)))
		isle_obs["island_designer_unlocked"] = bool(iev != null and bool(iev.get("island_designer_unlocked")))
		isle_obs["terraforming_unlocked"] = bool(iev != null and bool(iev.get("island_designer_unlocked")))
		isle_obs["terraforming_active"] = bool(tf_o != null and bool(tf_o.get("helmet_on")))
		isle_obs["cafe_open"] = cafe_open_o
		isle_obs["cafe_cell"] = [cafe_bc.x, cafe_bc.y] if (cafe_open_o and cafe_bc.x >= 0) else []
		isle_obs["cafe_cameo_resident_id"] = String(cf_o.call("get_cameo_villager_id", vil, aut_o, wseed_o, dk, hr_o)) if (cf_o != null and cf_o.has_method("get_cameo_villager_id")) else ""
	if vil != null:
		var ros: Dictionary = vil.get("roster") as Dictionary
		if ros.has(cid):
			var vr: Dictionary = ros[cid] as Dictionary
			if vr.has("friendship"):
				isle_obs["friendship"] = int(vr["friendship"])
			else:
				isle_obs["role"] = "manager"
			isle_obs["inventory"] = (vr.get("inventory", []) as Array).duplicate(true)
			isle_obs["ugc_crafted"] = (vr.get("ugc_crafted", []) as Array).duplicate(true)
			isle_obs["favor"] = (vr.get("favor", {}) as Dictionary).duplicate(true)
	if is_mgr_only and cid in ["clover", "starter_uchi"]:
		isle_obs["cabin_pending"] = bool(vil.get("cabin_pending"))
		isle_obs["tent_pending"] = bool(isle_kernel.onboarding.tent_pending) if isle_kernel.get("onboarding") != null else false
		isle_obs["scene"] = AgentScene.snapshot(isle_kernel, cid, winfo_o, dt_o)
		isle_obs["document"] = vil.document(cid)
		isle_obs["journal"] = vil.life.recent(cid, 32)
		isle_obs["region"] = "lake" if tm_o.is_lake() else "island"
		isle_obs["displays"] = vil.cabin.stock.duplicate()
		isle_obs["inbound"] = vil.cabin.inbound.duplicate()
		isle_obs["catalog"] = vil.cabin.known.duplicate()
		isle_obs["prices"] = {}
		isle_obs["sales_rooms"] = {}
		isle_obs["names"] = {}
		for id in vil.cabin.supply:
			isle_obs.sales_rooms[id] = vil.cabin.sales_room(id)
			isle_obs.names[id] = isle_kernel.db.get_item_name(id)
			isle_obs.prices[id] = int(isle_kernel.db.get_item(id).get("buy_price", 0))
		if cid == "starter_uchi":
			var in_cab := bool(aut_o != null and aut_o.is_partner_in_cabin(cid))
			if in_cab and tm_o != null:
				var p_cell := IsleVillagerAutonomyScript.resolve_cabin_porch_cell(vil, tm_o, isle_kernel.get("tile_nav"), cid)
				if p_cell.x >= 0:
					actor_cell_o = p_cell
			isle_obs["cell"] = [actor_cell_o.x, actor_cell_o.y]
			isle_obs["in_cabin"] = in_cab
			isle_obs["shop"] = vil.cabin.manager_view()
			isle_obs.shop["names"] = isle_obs.names
		if cid == "clover":
			var cell: Vector2i = isle_kernel.get_player_cell()
			isle_obs["cell"] = [cell.x, cell.y]
			isle_obs["moving"] = isle_kernel.player_controller.is_moving()
			isle_obs["role"] = "hero"
			isle_obs["body"] = vil.life.body()
			isle_obs["fishing_spots"] = [] if isle_kernel.hero_life.busy(isle_kernel) else isle_kernel.hero_life.fishing_spots(isle_kernel)
			isle_obs["fishing_state"] = isle_kernel.fishing.cast_state
			isle_obs["name"] = isle_kernel.onboarding.player_name
			isle_obs["wallet"] = isle_kernel.wallet.to_dict()
			if isle_kernel.get("nook_miles") != null:
				isle_obs["life_marks"] = isle_kernel.nook_miles.build_public_observation(isle_kernel.wallet, dk)
			isle_obs["inventory"] = isle_kernel.pockets.slots.duplicate(true)
			isle_obs["ugc_crafted"] = ugc.get_creator_item_ids(cid) if ugc != null else []
			isle_obs["targets"] = [] if isle_kernel.hero_life.busy(isle_kernel) else isle_kernel.hero_life.targets(isle_kernel)
			if isle_kernel.get("diy") != null:
				isle_obs["known_recipes"] = isle_kernel.diy.learned_recipes.duplicate()
				isle_obs["cooking_unlocked"] = bool(isle_kernel.diy.cooking_unlocked)
			if isle_kernel.get("mailbox") != null:
				var mail_list := []
				for lv in isle_kernel.mailbox.letters:
					var ld := lv as Dictionary
					var att_v: Variant = ld.get("attachment", ld.get("attachments", {}))
					var has_att := (att_v is Dictionary and not (att_v as Dictionary).is_empty()) or (att_v is Array and not (att_v as Array).is_empty())
					mail_list.append({
						"id": String(ld.get("id", "")),
						"sender": String(ld.get("sender", "")),
						"title": String(ld.get("title", "")),
						"read": bool(ld.get("read", false)),
						"claimed": bool(ld.get("claimed", false)),
						"has_attachment": has_att,
					})
				isle_obs["mailbox"] = mail_list
		else:
			isle_obs["name"] = isle_kernel.db.get_npc_name(cid)
		if isle_kernel.home != null and isle_kernel.home.renovation != null:
			var ren_obs: Dictionary = isle_kernel.home.renovation.build_observation_summary(isle_kernel.home, isle_kernel.clock)
			ren_obs["footprint_tiers"] = IsleHouseBlueprintScript.FOOTPRINT_TIERS.duplicate(true)
			var sf_ids: Array[String] = []
			for sf in IsleHouseBlueprintScript.STYLE_FAMILIES:
				sf_ids.append(String(sf["id"]))
			ren_obs["style_families"] = sf_ids
			isle_obs["renovation"] = ren_obs
	if is_mgr_only and cid in ["clover", "starter_uchi"]:
		var context := preload("res://scripts/isle/agents/isle_maibot_context.gd")
		isle_obs.scene.place = context._describe_location(isle_kernel, cid)
		isle_obs.scene["activity_label"] = context._describe_activity(isle_kernel, cid)
		for slot in isle_obs.get("inventory", []):
			if slot is Dictionary and slot.has("id"):
				isle_obs.names[slot.id] = isle_kernel.db.get_item_name(slot.id)
	isle_obs["companion_permissions"] = get_companion_permissions(cid)
	base["isle"] = isle_obs
	return base


func _precheck_persisted_receipt(sess: Variant, cid: String, op_name: String, ctx: Dictionary, req_args: Dictionary) -> Dictionary:
	## P1-06: Checks persisted IsleSession receipts BEFORE any mutable pre-checks (quota/flower/budget/inventory)
	## so post-reboot retries with identical (request_id, args) ALWAYS replay cleanly with replayed=true!
	var rid := _commit_req_id_for(cid, ctx)
	if rid.is_empty() or sess == null or not sess.has_method("lookup_receipt"):
		return {"found": false}
	return sess.call("lookup_receipt", cid, op_name, rid, req_args) as Dictionary


func _household_verb(cid: String, verb: String, args: Dictionary) -> Dictionary:
	var k := isle_kernel
	if not k.villagers.manager_only or cid not in ["clover", "starter_uchi"] or k.onboarding.phase != "active":
		return {"ok": false, "reason": "not_resident"}
	var ctx := _extract_req_ctx(args)
	var payload := args.duplicate(true)
	payload.erase("__req_ctx")
	var op := "agent_" + verb
	var prior := _precheck_persisted_receipt(k.session, cid, op, ctx, payload)
	if prior.get("found", false):
		return prior.get("result", {"ok": false, "reason": "request_id_conflict"})
	if verb == "preview_renovation":
		if cid != "clover":
			return {"ok": false, "reason": "wrong_role"}
		var bp_in: Dictionary = args.get("blueprint", {}) as Dictionary if args.get("blueprint") is Dictionary else {}
		if bp_in.is_empty():
			bp_in = k.home.get_effective_blueprint()
		var style_fam := String(args.get("style_family", ""))
		var locks_d: Dictionary = args.get("locks", {}) as Dictionary if args.get("locks") is Dictionary else {}
		var proposals: Array[Dictionary] = []
		if not style_fam.is_empty():
			var seed_v := int(args.get("seed", 101))
			var cnt := clampi(int(args.get("count", 3)), 1, 6)
			proposals = IsleHouseBlueprintScript.generate_style_proposals(bp_in, style_fam, seed_v, locks_d, cnt)
			if not proposals.is_empty() and not args.has("blueprint"):
				bp_in = proposals[0]
		var pref_o := Vector2i(-999, -999)
		var po_v: Variant = args.get("preferred_origin", [])
		if po_v is Array and (po_v as Array).size() >= 2:
			pref_o = Vector2i(int((po_v as Array)[0]), int((po_v as Array)[1]))
		var q: Dictionary = k.home.renovation.quote_blueprint(bp_in, k.home, k.tile_map, k.onboarding, k.db, pref_o)
		return {"ok": true, "dry_run": true, "quote": q, "proposals": proposals}
	var aut_h: Variant = k.get("autonomy")
	if aut_h != null and aut_h.has_method("get_owner") and String(aut_h.call("get_owner", cid)) == "player":
		return {"ok": false, "reason": "player_priority_active"}
	if cid == "clover" and not k.hero_life.plan.is_empty():
		var browsing_h: bool = (k.hero_life.activity == "shop" and verb in ["buy_display", "sell_pocket", "wear"]) \
			or (k.hero_life.activity == "decorate" and verb in ["decorate", "wear", "set_light"])
		if not browsing_h and verb not in ["edit_document", "preview_renovation", "propose_renovation"]:
			return {"ok": false, "reason": "activity_in_progress"}
	if verb == "propose_renovation" and k.mystery_tour.is_active:
		return {"ok": false, "reason": "player_priority_active"}
	if verb not in ["edit_document", "propose_renovation"]:
		if verb != "talk" and (verb in ["order_display", "arrange_display"]) != (cid == "starter_uchi"):
			return {"ok": false, "reason": "wrong_role"}
		var busy: bool = k.hero_life.busy(k)
		if verb == "contribute_renovation":
			busy = k.hero_life.blocked(k) or k.fishing.cast_state != "idle" or k.villagers.life.mode != "awake"
		if verb in ["buy_display", "sell_pocket"] and k.interior_stage.is_active and k.interior_stage.site_id == k.Cabin.SITE:
			busy = k.hero_life.blocked(k) or k.fishing.cast_state != "idle" or k.villagers.life.mode != "awake"
		if verb == "wear" or (verb in ["decorate", "set_light"] and k.interior_stage.is_active and k.interior_stage.site_id == "home:player"):
			busy = k.hero_life.blocked(k) or k.fishing.cast_state != "idle" or k.villagers.life.mode != "awake"
		if verb == "talk" and (busy or k.player_controller.is_moving()):
			return {"ok": false, "reason": "busy"}
		if verb in ["set_rest", "eat_meal"]:
			var waking: bool = verb == "set_rest" and args.get("mode") == "awake" and k.villagers.life.mode != "awake"
			busy = k.hero_life.blocked(k, waking) or k.fishing.cast_state != "idle" or (k.interior_stage.is_active and k.interior_stage.site_id != "home:player")
		if k.mystery_tour.is_active or (cid == "clover" and (busy or k.player_controller.is_moving())):
			return {"ok": false, "reason": "player_priority_active"}
		if verb in ["buy_display", "sell_pocket"]:
			var required: String = "main"
			if verb == "buy_display":
				if not args.get("item_id") is String:
					return {"ok": false, "reason": "invalid_params"}
				required = k.villagers.cabin.sales_room(args.item_id)
				if required.is_empty():
					return {"ok": false, "reason": "unknown_item"}
			if not k.interior_stage.is_active or k.interior_stage.site_id != k.Cabin.SITE or k.interior_stage.room_id != required:
				return {"ok": false, "reason": "wrong_shop_room", "required_room": required}
		if verb == "arrange_display" and k.interior_stage.is_active and k.interior_stage.site_id == k.Cabin.SITE:
			return {"ok": false, "reason": "shop_occupied"}
		k._guard_clock_before_economic_op()
		if verb == "set_rest" and k.hero_life.elapsed >= 1.0:
			k.hero_life.advance(k)
	var result: Dictionary = k.session.commit_op(cid, op, func() -> Dictionary:
		match verb:
			"talk":
				return Living.talk(k, cid, args)
			"wear":
				return Living.wear(k, args)
			"set_light":
				return Living.set_light(k, args)
			"decorate":
				return Living.decorate(k, args)
			"edit_document":
				if args.get("text") is String and _is_int_like(args.get("revision")):
					var written: Dictionary = k.villagers.write_document(cid, args.text, int(args.revision))
					if written.ok:
						written.document_revision = written.revision
					return written
			"propose_renovation":
				if cid != "clover":
					return {"ok": false, "reason": "wrong_role"}
				var bp_p: Dictionary = args.get("blueprint", {}) as Dictionary if args.get("blueprint") is Dictionary else {}
				if bp_p.is_empty():
					return {"ok": false, "reason": "missing_blueprint"}
				var draft_id_p := String(args.get("draft_id", ""))
				var title_p := String(args.get("title", "主角改建提案"))
				var note_p := String(args.get("note", ""))
				var pref_p := Vector2i(-999, -999)
				var po_p: Variant = args.get("preferred_origin", [])
				if po_p is Array and (po_p as Array).size() >= 2:
					pref_p = Vector2i(int((po_p as Array)[0]), int((po_p as Array)[1]))
				var saved_d: Dictionary = k.home.renovation.save_draft(
					"clover", draft_id_p, title_p, note_p, bp_p,
					k.home, k.tile_map, k.onboarding, k.db, k.clock, pref_p
				)
				if bool(saved_d.get("ok", false)):
					k.villagers.life.record(k, "renovation_draft", "提交了改建草案「%s」" % title_p, {"draft_id": String((saved_d["draft"] as Dictionary).get("id", ""))}, ["clover"])
				return saved_d
			"contribute_renovation":
				if cid != "clover":
					return {"ok": false, "reason": "wrong_role"}
				if not k.home.renovation.is_preparing():
					return {"ok": false, "reason": "no_preparing_project"}
				var raw_b: Variant = args.get("bells", args.get("coins", args.get("funds", 0)))
				var bells_amt := int(raw_b) if _is_int_like(raw_b) else 0
				var mat_id := String(args.get("item_id", "")).strip_edges()
				var mat_qty := int(args.get("qty", 0)) if _is_int_like(args.get("qty", 0)) else 0
				if bells_amt <= 0 and (mat_id.is_empty() or mat_qty <= 0):
					return {"ok": false, "reason": "invalid_params"}
				var out_c := {"ok": true}
				if bells_amt > 0:
					var bf: Dictionary = k.home.renovation.deposit_funds("clover", bells_amt, k.wallet, k.clock)
					if not bool(bf.get("ok", false)):
						return bf
					out_c["bells_deposited"] = int(bf.get("deposited", 0))
				if not mat_id.is_empty() and mat_qty > 0:
					var mf: Dictionary = k.home.renovation.deposit_materials("clover", mat_id, mat_qty, k.pockets, k.home, k.db, k.clock)
					if not bool(mf.get("ok", false)):
						return mf
					out_c["material_deposited"] = {"item_id": mat_id, "qty": int(mf.get("deposited", 0))}
				k.villagers.life.record(k, "renovation_contribute", "为住宅改建工程投入了筹备物资", out_c, ["clover"])
				return out_c
			"buy_display":
				if args.get("item_id") is String and args.get("stock_id") is String:
					if bool(args.get("to_closet", false)):
						return k.villagers.cabin.buy_wearable_to_closet(k, args.item_id, args.stock_id, int(args.get("dye", 0)), bool(args.get("wear_now", false)))
					return k.villagers.cabin.buy(k, args.item_id, args.stock_id)
			"order_display":
				var qty: Variant = args.get("quantity", 1)
				if args.get("item_id") is String and _is_int_like(qty) and qty >= 1 and qty <= k.Cabin.BOAT_CAPACITY:
					var order: Dictionary = k.villagers.cabin.request_stock(args.item_id, k.clock.high_water_day_key, int(qty))
					if order.ok:
						k.villagers.life.record(k, "order", "采购%s ×%d" % [k.db.get_item_name(args.item_id), qty], {"item_id": args.item_id, "qty": qty}, [cid])
					return order
			"arrange_display":
				if args.get("department") is String and _is_int_like(args.get("slot")) and args.get("stock_id") is String and args.get("expected_uid") is String:
					var arranged: Dictionary = k.villagers.cabin.arrange(args.department, int(args.slot), args.expected_uid, args.stock_id, k.clock.high_water_day_key)
					if arranged.ok:
						k.villagers.cabin.last_rotation = k.clock.high_water_day_key
						k.villagers.life.record(k, "manage", "调整了店内陈列", {"department": args.department, "slot": args.slot, "stock_id": args.stock_id}, [cid])
					return arranged
			"sell_pocket":
				if _is_int_like(args.get("slot")) and args.get("item") is Dictionary:
					return k.Cabin.sell(k, int(args.slot), args.item, true)
			"eat_meal":
				if _is_int_like(args.get("slot")) and args.get("item") is Dictionary:
					return k.villagers.life.eat(k, int(args.slot), args.item, true)
			"set_rest":
				# Advancing needs just before this transaction may have woken the resident.
				if args.get("mode") == "awake" and k.villagers.life.mode == "awake":
					return {"ok": true, "mode": "awake", "unchanged": true}
				if args.get("mode") in ["sleep", "rest", "awake"]:
					return k.villagers.life.change_rest(k, args.mode, k.interior_stage.is_active)
			"cast_line":
				var water := _parse_optional_cell_coords(args, k.tile_map)
				if water.ok and water.get("mode") == "explicit":
					return k.hero_life.cast(k, Vector2i(water.cx, water.cz), false)
			"tend":
				if args.get("pid") is String and args.get("task", "") is String:
					return k.hero_life.work(k, args.pid, false, args.get("task", ""))
		return {"ok": false, "reason": "invalid_params"}
	, _commit_req_id_for(cid, ctx), payload)
	if verb == "cast_line" and not result.get("replayed", false):
		k.hero_life.cast_feedback(k, result)
	if result.ok and not result.get("replayed", false):
		if verb == "talk":
			Living.show_turn(k, result)
		elif verb == "wear":
			k._refresh_player_closet_appearance()
			k.ui_root.refresh_all_views()
		elif verb == "set_light" and result.changed:
			# Change the cached scene and sound only after the home state committed.
			var l_ent: Dictionary = k.interior_stage.get_furniture_entry(String(result.uid))
			k.play_actor_interaction(k.player_actor, "interact_touch", l_ent.get("world_pos", Vector3.ZERO) as Vector3)
			if k.interior_stage.is_furniture_light_on(result.uid) != result.is_on:
				k.interior_stage.apply_furniture_light(result.uid, result.is_on)
			k._play_world_foley("lamp_on" if result.is_on else "lamp_off")
		elif verb == "decorate":
			k.interior_stage.reconcile(false)
			k.play_actor_interaction(k.player_actor, "place_item")
			k._play_world_foley("furniture_pop")
			k.ui_root.refresh_all_views()
		elif verb == "set_rest" and not result.get("unchanged", false):
			if result.mode != "awake" and k.villagers.life.home_rest:
				k.hero_life.resume_after_rest = true
			k.hero_life._show_rest(k)
		elif verb == "eat_meal":
			var meal_iid := String((args.get("item", {}) as Dictionary).get("id", "")) if (args.get("item") is Dictionary) else ""
			k.play_actor_interaction(k.player_actor, "eat_item", Vector3.ZERO, meal_iid, "", "eat")
			k.player_actor.show_pixel_bubble("apple", "", 2.6)
			k.ui_root.refresh_all_views()
		elif verb == "tend":
			k.hero_life.feedback(k, args.pid, result)
		elif verb in ["propose_renovation", "contribute_renovation"]:
			if k.ui_root != null:
				k.ui_root.refresh_all_views()
		elif verb in ["buy_display", "sell_pocket", "arrange_display", "order_display"]:
			var act_cab := _find_actor(cid)
			if act_cab == null and cid == "clover":
				act_cab = k.player_actor
			if verb == "buy_display":
				k.play_actor_interaction(act_cab, "pickup_surface", Vector3.ZERO, String(args.get("item_id", "")), "", "pickup")
			elif verb == "arrange_display":
				k.play_actor_interaction(act_cab, "place_item")
			else:
				k.play_actor_interaction(act_cab, "present_item")
			k.CabinUi.refresh(k)
			k.ui_root.refresh_all_views()
	return result


func _guard_state_for_verb(cid: String, verb: String) -> Dictionary:
	var aut: Variant = isle_kernel.get("autonomy")
	if aut != null and aut.has_method("get_owner") and String(aut.call("get_owner", cid)) == "player":
		return {"ok": false, "reason": "player_priority_active"}
	var route_command := verb in ["start_activity", "cancel_activity", "finish_activity"]
	if cid == "clover" and isle_kernel.villagers.manager_only and not route_command:
		var browsing: bool = (isle_kernel.hero_life.activity == "shop" and verb in ["buy_display", "sell_pocket", "wear", "wear_design", "clear_design", "manage_pocket"]) \
			or (isle_kernel.hero_life.activity == "decorate" and verb in ["decorate", "wear", "wear_design", "clear_design", "set_light", "store_item", "manage_pocket", "craft_diy"])
		if not isle_kernel.hero_life.plan.is_empty() and not browsing and verb not in ["edit_document", "preview_renovation", "propose_renovation", "create_ugc_item"]:
			return {"ok": false, "reason": "activity_in_progress"}
	return {"ok": true}


func _execute_resident_verb(bound_cid: String, verb: String, args: Dictionary) -> Dictionary:
	if isle_kernel == null:
		return super._execute_resident_verb(bound_cid, verb, args)
	var cid := bound_cid.strip_edges().to_lower()
	var aut: Variant = isle_kernel.get("autonomy")
	var tour: Variant = isle_kernel.get("mystery_tour")
	var player_away: bool = (tour != null and bool(tour.get("is_active")))
	var route_command := verb in ["start_activity", "cancel_activity", "finish_activity"]
	var hero_direct_verbs := [
		"talk", "wear", "decorate", "set_light", "edit_document",
		"preview_renovation", "propose_renovation", "contribute_renovation",
		"place_partner_cabin", "wear_design", "clear_design", "craft_diy",
		"store_item", "manage_pocket", "claim_mail", "create_ugc_item", "post_letter",
		"buy_display", "sell_pocket", "order_display", "arrange_display",
		"tend", "eat_meal", "set_rest", "cast_line",
	]
	# Transactional verbs check persisted receipts inside their handlers BEFORE mutable state guards.
	var self_guarded_verbs := [
		"talk", "wear", "decorate", "set_light", "edit_document", "preview_renovation",
		"propose_renovation", "contribute_renovation", "buy_display", "sell_pocket",
		"order_display", "arrange_display", "tend", "eat_meal", "set_rest", "cast_line",
		"place_partner_cabin", "wear_design", "clear_design", "craft_diy", "store_item",
		"manage_pocket", "claim_mail", "create_ugc_item", "gift_player", "offer_item",
		"fish", "water_flower", "water_crop", "shake_tree", "donate_project",
		"place_item", "celebrate_event", "post_letter",
	]
	if verb not in self_guarded_verbs:
		var g_chk := _guard_state_for_verb(cid, verb)
		if not bool(g_chk.get("ok", false)):
			return g_chk
	if cid == "clover" and isle_kernel.villagers.manager_only and not route_command and verb not in hero_direct_verbs:
		if isle_kernel.hero_life.busy(isle_kernel) or isle_kernel.player_controller.is_moving():
			return {"ok": false, "reason": "player_priority_active"}
		if verb in ["walk", "move_to"]:
			var target := Navigation.destination(isle_kernel, args, _parse_optional_cell_coords(args, isle_kernel.tile_map))
			if not target.ok:
				return target
			return isle_kernel.hero_life.walk_to(isle_kernel, target)
		if verb not in ["say", "react", "emote"]:
			return {"ok": false, "reason": "unsupported_hero_action"}

	match verb:
		"start_activity", "cancel_activity", "finish_activity":
			if cid != "clover":
				return {"ok": false, "reason": "wrong_role"}
			return isle_kernel.hero_life.direct(isle_kernel, verb, args)
		"talk", "wear", "decorate", "set_light", "edit_document", "preview_renovation", "propose_renovation", "contribute_renovation", "buy_display", "sell_pocket", "order_display", "arrange_display", "tend", "eat_meal", "set_rest", "cast_line":
			return _household_verb(cid, verb, args)
		"place_partner_cabin":
			return _exec_place_partner_cabin(cid, args)
		"wear_design", "clear_design":
			return _exec_design_wear(cid, verb, args)
		"craft_diy":
			return _exec_craft_diy(cid, args)
		"store_item":
			return _exec_store_item(cid, args)
		"manage_pocket":
			return _exec_manage_pocket(cid, args)
		"claim_mail":
			return _exec_claim_mail(cid, args)
		"create_ugc_item":
			return _exec_create_ugc_item(cid, args)
		"gift_player":
			return _exec_gift_player(cid, args, player_away)
		"react", "emote":
			var emo := String(args.get("reaction", args.get("emote", "sparkle"))).strip_edges().to_lower()
			var act := _find_actor(cid)
			if act != null:
				act.show_pixel_bubble(emo if not emo.is_empty() else "sparkle", "", 2.4)
				act.trigger_greet_hop()
			return {"ok": true, "emote": emo}
		"say":
			if args.has("text") and args["text"] != null and typeof(args["text"]) != TYPE_STRING:
				return {"ok": false, "reason": "invalid_params"}
			var txt := sanitize_speech_text(String(args.get("text", "")), 60)
			if txt.is_empty():
				return {"ok": false, "reason": "empty_text"}
			var act := _find_actor(cid)
			if act != null:
				act.show_dialogue_bubble(txt.left(18), 3.0)
			return {"ok": true, "text": txt}
		"walk", "move_to":
			var rx_w: Variant = args.get("cx", args.get("x", null))
			var rz_w: Variant = args.get("cz", args.get("z", null))
			if not _is_int_like(rx_w) or not _is_int_like(rz_w):
				return {"ok": false, "reason": "invalid_target_cell"}
			var tx := int(rx_w)
			var tz := int(rz_w)
			var tm: Variant = isle_kernel.get("tile_map")
			var nav_m: Variant = isle_kernel.get("tile_nav")
			var walkable_ok: bool = (tm != null and bool(tm.call("in_bounds", tx, tz)) and (bool(nav_m.call("is_walkable", tx, tz)) if nav_m != null else bool(tm.call("get_walkable_land", tx, tz))))
			if walkable_ok:
				var in_cab_w: bool = (aut != null and aut.has_method("is_partner_in_cabin") and bool(aut.call("is_partner_in_cabin", cid)))
				var act := _find_actor(cid)
				if act == null:
					return {"ok": false, "reason": "resident_not_in_scene"}
				if nav_m != null:
					var start_c: Vector2i = tm.call("world_to_cell", act.position.x, act.position.z) as Vector2i
					if in_cab_w:
						var porch_c := IsleVillagerAutonomyScript.resolve_cabin_porch_cell(isle_kernel.get("villagers"), tm, nav_m, cid)
						if porch_c.x >= 0:
							start_c = porch_c
					if bool(nav_m.call("is_walkable", start_c.x, start_c.y)):
						var p_chk: Dictionary = nav_m.call("find_path_cells", start_c, Vector2i(tx, tz)) as Dictionary
						if not bool(p_chk.get("ok", false)):
							return {"ok": false, "reason": "unreachable", "cell": [tx, tz]}
				if in_cab_w:
					aut.call("emerge_partner_from_cabin", cid, isle_kernel.get("world_props"), 45.0)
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
			var g_f := _guard_state_for_verb(cid, "fish")
			if not bool(g_f.get("ok", false)):
				return g_f
			if vil_f == null or sess_f == null or not (vil_f.get("roster") as Dictionary).has(cid):
				return {"ok": false, "reason": "not_resident"}
			var act := _find_actor(cid)
			var dk_f := int(clk_f.call("get_current_day_key")) if clk_f != null else 0
			var fish_pool: Array = db_f.get("fish") as Array if db_f != null else []
			var caught_id := "fish_crucian_carp"
			if isle_kernel.tile_map != null and isle_kernel.tile_map.is_lake():
				fish_pool = fish_pool.filter(func(f): return f.get("habitat") in ["pond", "river", "clifftop"])
			if not fish_pool.is_empty():
				var idx_f := posmod(cid.hash() + dk_f * 13 + int(sess_f.get("world_revision")), fish_pool.size())
				caught_id = String((fish_pool[idx_f] as Dictionary).get("id", "fish_crucian_carp"))
			var f_res: Dictionary = sess_f.call("commit_op", cid, "agent_fish", func() -> Dictionary:
				var add_r: Dictionary = vil_f.call("add_item_to_villager_inventory", cid, caught_id, false) as Dictionary
				if not bool(add_r.get("ok", false)):
					return add_r
				add_r["caught_id"] = caught_id
				if bool(vil_f.get("manager_only")):
					vil_f.life.record(isle_kernel, "fish", "钓到了" + String(db_f.call("get_item_name", caught_id)), {"item_id": caught_id}, [cid])
				return add_r
			, _commit_req_id_for(cid, ctx_f), req_f) as Dictionary
			if bool(f_res.get("ok", false)) and not bool(f_res.get("replayed", false)) and act != null:
				act.show_pixel_bubble("fish", "", 2.4)
			return f_res
		"water_flower":
			var vil_w: Variant = isle_kernel.get("villagers")
			var tm_w: Variant = isle_kernel.get("tile_map")
			var fg_w: Variant = isle_kernel.get("flora_genetics")
			var sess_w: Variant = isle_kernel.get("session")
			var ctx_w := _extract_req_ctx(args)
			var coord_w := _parse_optional_cell_coords(args, tm_w)
			if not bool(coord_w.get("ok", false)):
				return {"ok": false, "reason": String(coord_w.get("reason", "invalid_params"))}
			var req_w := {"verb": "water_flower"}
			var explicit_w := String(coord_w.get("mode", "auto")) == "explicit"
			var opt_cx := int(coord_w.get("cx", -1))
			var opt_cz := int(coord_w.get("cz", -1))
			if explicit_w:
				req_w["cx"] = opt_cx
				req_w["cz"] = opt_cz
			var hit_w := _precheck_persisted_receipt(sess_w, cid, "agent_water_flower", ctx_w, req_w)
			if bool(hit_w.get("found", false)):
				if bool(hit_w.get("conflict", false)):
					return {"ok": false, "reason": "request_id_conflict"}
				return hit_w["result"] as Dictionary
			var g_w := _guard_state_for_verb(cid, "water_flower")
			if not bool(g_w.get("ok", false)):
				return g_w
			if vil_w == null or tm_w == null or sess_w == null or not (vil_w.get("roster") as Dictionary).has(cid):
				return {"ok": false, "reason": "not_resident"}
			if bool(tm_w.get("write_fence")):
				return {"ok": false, "reason": "map_write_fenced"}
			var target_fpid := ""
			var target_fcell := Vector2i(-1, -1)
			var pls_w: Dictionary = tm_w.get("placements") as Dictionary
			if explicit_w:
				var gp_opt: Dictionary = tm_w.call("get_ground_placement_at", opt_cx, opt_cz) as Dictionary
				if gp_opt.is_empty() or String(gp_opt.get("kind", "")) != "flower":
					return {"ok": false, "reason": "target_changed"}
				var gp_opt_md: Dictionary = (gp_opt.get("meta", {}) as Dictionary) if (gp_opt.get("meta") is Dictionary) else {}
				if String(gp_opt.get("item_id", "")) == "flower_lily_of_valley" or bool(gp_opt_md.get("sterile", false)):
					return {"ok": false, "reason": "target_changed"}
				target_fpid = String(gp_opt.get("id", ""))
				target_fcell = Vector2i(opt_cx, opt_cz)
			else:
				var pkeys_w := pls_w.keys()
				pkeys_w.sort()
				for pk in pkeys_w:
					var pd := pls_w[pk] as Dictionary
					if String(pd.get("kind", "")) == "flower":
						var fmeta: Dictionary = pd.get("meta", {}) as Dictionary
						if String(pd.get("item_id", "")) == "flower_lily_of_valley" or bool(fmeta.get("sterile", false)):
							continue
						var ws_arr: Array = fmeta.get("waterers", []) as Array if (fmeta.get("waterers") is Array) else []
						if not bool(fmeta.get("watered_today", false)) or (not ws_arr.has(cid) and ws_arr.size() < 5):
							target_fpid = String(pk)
							target_fcell = Vector2i(int(pd.get("cx", -1)), int(pd.get("cz", -1)))
							break
			if target_fpid.is_empty():
				return {"ok": false, "reason": "no_unwatered_flower"}
			var w_res: Dictionary = sess_w.call("commit_op", cid, "agent_water_flower", func() -> Dictionary:
				if fg_w != null and fg_w.has_method("water_flower_area") and target_fcell.x >= 0:
					var fwr: Dictionary = fg_w.call("water_flower_area", target_fcell, tm_w, false, cid) as Dictionary
					if not bool(fwr.get("ok", false)):
						return fwr
					return {"ok": true, "activity": "water_flower", "flower_pid": target_fpid, "cell": [target_fcell.x, target_fcell.y], "visitor_added": int(fwr.get("visitor_added", 0))}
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
				if bool(vil_w.get("manager_only")):
					vil_w.life.record(isle_kernel, "water_flower", "给花朵浇了水", {"cell": [target_fcell.x, target_fcell.y]}, [cid])
				var act := _find_actor(cid)
				if act != null: act.show_pixel_bubble("water", "", 2.4)
			return w_res
		"water_crop":
			var vil_wc: Variant = isle_kernel.get("villagers")
			var tm_wc: Variant = isle_kernel.get("tile_map")
			var fm_wc: Variant = isle_kernel.get("farming")
			var sess_wc: Variant = isle_kernel.get("session")
			var ctx_wc := _extract_req_ctx(args)
			var coord_wc := _parse_optional_cell_coords(args, tm_wc)
			if not bool(coord_wc.get("ok", false)):
				return {"ok": false, "reason": String(coord_wc.get("reason", "invalid_params"))}
			var req_wc := {"verb": "water_crop"}
			var explicit_wc := String(coord_wc.get("mode", "auto")) == "explicit"
			var opt_ccx := int(coord_wc.get("cx", -1))
			var opt_ccz := int(coord_wc.get("cz", -1))
			if explicit_wc:
				req_wc["cx"] = opt_ccx
				req_wc["cz"] = opt_ccz
			var hit_wc := _precheck_persisted_receipt(sess_wc, cid, "agent_water_crop", ctx_wc, req_wc)
			if bool(hit_wc.get("found", false)):
				if bool(hit_wc.get("conflict", false)):
					return {"ok": false, "reason": "request_id_conflict"}
				return hit_wc["result"] as Dictionary
			var g_wc := _guard_state_for_verb(cid, "water_crop")
			if not bool(g_wc.get("ok", false)):
				return g_wc
			if vil_wc == null or tm_wc == null or sess_wc == null or fm_wc == null or not (vil_wc.get("roster") as Dictionary).has(cid):
				return {"ok": false, "reason": "not_resident"}
			if bool(tm_wc.get("write_fence")):
				return {"ok": false, "reason": "map_write_fenced"}
			var target_cpid := ""
			var target_ccell := Vector2i(-1, -1)
			var pls_wc: Dictionary = tm_wc.get("placements") as Dictionary
			if explicit_wc:
				var gp_c: Dictionary = tm_wc.call("get_ground_placement_at", opt_ccx, opt_ccz) as Dictionary
				if gp_c.is_empty() or String(gp_c.get("kind", "")) != "crop":
					return {"ok": false, "reason": "target_changed"}
				target_cpid = String(gp_c.get("id", ""))
				target_ccell = Vector2i(opt_ccx, opt_ccz)
			else:
				var pkeys_wc := pls_wc.keys()
				pkeys_wc.sort()
				for pk in pkeys_wc:
					var pd := pls_wc[pk] as Dictionary
					if String(pd.get("kind", "")) == "crop":
						var cmeta: Dictionary = pd.get("meta", {}) as Dictionary
						if int(cmeta.get("stage", 0)) < 3 and not bool(cmeta.get("watered_today", false)):
							target_cpid = String(pk)
							target_ccell = Vector2i(int(pd.get("cx", -1)), int(pd.get("cz", -1)))
							break
			if target_cpid.is_empty():
				return {"ok": false, "reason": "no_unwatered_crop"}
			var wc_res: Dictionary = sess_wc.call("commit_op", cid, "agent_water_crop", func() -> Dictionary:
				var cwr: Dictionary = fm_wc.call("water_crop_area", target_ccell, tm_wc, false, cid) as Dictionary
				if not bool(cwr.get("ok", false)):
					return cwr
				return {"ok": true, "activity": "water_crop", "crop_pid": target_cpid, "cell": [target_ccell.x, target_ccell.y]}
			, _commit_req_id_for(cid, ctx_wc), req_wc) as Dictionary
			if bool(wc_res.get("ok", false)) and not bool(wc_res.get("replayed", false)):
				if bool(vil_wc.get("manager_only")):
					vil_wc.life.record(isle_kernel, "water_crop", "照料并浇灌了菜地", {"cell": [target_ccell.x, target_ccell.y]}, [cid])
				var act_c := _find_actor(cid)
				if act_c != null: act_c.show_pixel_bubble("water", "", 2.4)
			return wc_res
		"shake_tree":
			var vil_t: Variant = isle_kernel.get("villagers")
			var tm_t: Variant = isle_kernel.get("tile_map")
			var tr_t: Variant = isle_kernel.get("trees")
			var sess_t: Variant = isle_kernel.get("session")
			var ctx_t := _extract_req_ctx(args)
			var coord_t := _parse_optional_cell_coords(args, tm_t)
			if not bool(coord_t.get("ok", false)):
				return {"ok": false, "reason": String(coord_t.get("reason", "invalid_params"))}
			var req_t := {"verb": "shake_tree"}
			if String(coord_t.get("mode", "auto")) == "explicit":
				req_t["cx"] = int(coord_t["cx"])
				req_t["cz"] = int(coord_t["cz"])
			var hit_t := _precheck_persisted_receipt(sess_t, cid, "agent_shake_tree", ctx_t, req_t)
			if bool(hit_t.get("found", false)):
				if bool(hit_t.get("conflict", false)):
					return {"ok": false, "reason": "request_id_conflict"}
				return hit_t["result"] as Dictionary
			var g_t := _guard_state_for_verb(cid, "shake_tree")
			if not bool(g_t.get("ok", false)):
				return g_t
			if vil_t == null or tm_t == null or sess_t == null or not (vil_t.get("roster") as Dictionary).has(cid):
				return {"ok": false, "reason": "not_resident"}
			var act_t := _find_actor(cid)
			var my_cell_t := Vector2i(56, 48)
			if act_t != null:
				my_cell_t = tm_t.call("world_to_cell", act_t.position.x, act_t.position.z) as Vector2i
			var target_tpid := ""
			var pls_t: Dictionary = tm_t.get("placements") as Dictionary
			if String(coord_t.get("mode", "auto")) == "explicit":
				var tp_ex: Dictionary = tm_t.call("get_placement_at", int(coord_t["cx"]), int(coord_t["cz"])) as Dictionary
				if tp_ex.is_empty() or String(tp_ex.get("kind", "")) not in ["hardwood_tree", "cedar_tree", "fruit_tree"]:
					return {"ok": false, "reason": "no_tree"}
				target_tpid = String(tp_ex.get("id", ""))
			else:
				var best_d2 := 1 << 30
				var any_tree_found := false
				var pkeys_t := pls_t.keys()
				pkeys_t.sort()
				for pk in pkeys_t:
					var pd := pls_t[pk] as Dictionary
					if String(pd.get("kind", "")) in ["hardwood_tree", "cedar_tree", "fruit_tree"]:
						any_tree_found = true
						var pid_s := String(pk)
						if tr_t != null and tr_t.has_method("can_shake_tree") and not bool(tr_t.call("can_shake_tree", pid_s)):
							continue
						var dx_t := int(pd.get("cx", 0)) - my_cell_t.x
						var dz_t := int(pd.get("cz", 0)) - my_cell_t.y
						var d2_t := dx_t * dx_t + dz_t * dz_t
						if d2_t < best_d2:
							best_d2 = d2_t
							target_tpid = pid_s
				if target_tpid.is_empty():
					return {"ok": false, "reason": "tree_shake_exhausted" if any_tree_found else "no_tree"}
			if tr_t != null and tr_t.has_method("can_shake_tree") and not bool(tr_t.call("can_shake_tree", target_tpid)):
				return {"ok": false, "reason": "tree_shake_exhausted", "tree_pid": target_tpid}
			var t_res: Dictionary = sess_t.call("commit_op", cid, "agent_shake_tree", func() -> Dictionary:
				var add_t: Dictionary = vil_t.call("add_item_to_villager_inventory", cid, "tree_branch", false) as Dictionary
				if not bool(add_t.get("ok", false)):
					return add_t
				if tr_t != null and tr_t.has_method("_record_tree_shake"):
					add_t["shakes"] = int(tr_t.call("_record_tree_shake", target_tpid))
					add_t["remaining_shakes"] = int(tr_t.call("remaining_tree_shakes", target_tpid))
				add_t["tree_pid"] = target_tpid
				if bool(vil_t.get("manager_only")):
					vil_t.life.record(isle_kernel, "harvest", "摇树拾起了树枝", {"tree_pid": target_tpid, "item_id": "tree_branch"}, [cid])
				return add_t
			, _commit_req_id_for(cid, ctx_t), req_t) as Dictionary
			if bool(t_res.get("ok", false)) and not bool(t_res.get("replayed", false)):
				var t_pl: Dictionary = pls_t.get(target_tpid, {}) as Dictionary
				var t_wp: Vector3 = tm_t.call("cell_center_world", int(t_pl.get("cx", my_cell_t.x)), int(t_pl.get("cz", my_cell_t.y))) as Vector3
				var wp_t: Variant = isle_kernel.get("world_props")
				if wp_t != null and wp_t.has_method("play_tree_shake"):
					wp_t.call("play_tree_shake", target_tpid)
				if act_t != null:
					isle_kernel.play_actor_interaction(act_t, "shake_tree", t_wp)
					act_t.play_item_transfer_arc("tree_branch", t_wp + Vector3(0.0, 1.8, 0.0), act_t.current_anchor_pos, "pickup", {"db": isle_kernel.get("db"), "catalog": wp_t.get("catalog") if wp_t != null else null, "delay": 0.22})
					act_t.show_pixel_bubble("leaf", "", 2.2)
			return t_res
		"donate_project":
			var con: Variant = isle_kernel.get("construction")
			var vil_d: Variant = isle_kernel.get("villagers")
			var clk_d: Variant = isle_kernel.get("clock")
			var raw_bells: Variant = args.get("bells", args.get("coins", args.get("funds", 0)))
			if not _is_int_like(raw_bells) or int(raw_bells) <= 0:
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
			var g_d := _guard_state_for_verb(cid, "donate_project")
			if not bool(g_d.get("ok", false)):
				return g_d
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
		"celebrate_event":
			var sev_c: Variant = isle_kernel.get("seasonal_events")
			var clk_c: Variant = isle_kernel.get("clock")
			var sess_c: Variant = isle_kernel.get("session")
			if sess_c == null:
				return {"ok": false, "reason": "session_unavailable"}
			var style_c := String(args.get("style", "cheer")).strip_edges().to_lower()
			if not (style_c in ["cheer", "sparkler", "toast", "clap", "dance"]):
				style_c = "cheer"
			var ctx_ce := _extract_req_ctx(args)
			# Receipt hash uses strictly client-supplied inputs so post-event idempotent replay never false-conflicts!
			var req_ce := {"verb": "celebrate_event", "style": style_c}
			var hit_ce := _precheck_persisted_receipt(sess_c, cid, "agent_celebrate_event", ctx_ce, req_ce)
			if bool(hit_ce.get("found", false)):
				if bool(hit_ce.get("conflict", false)):
					return {"ok": false, "reason": "request_id_conflict"}
				return hit_ce["result"] as Dictionary
			var g_ce := _guard_state_for_verb(cid, "celebrate_event")
			if not bool(g_ce.get("ok", false)):
				return g_ce
			var ev_c: Dictionary = sev_c.call("build_public_observation", clk_c, isle_kernel.get("db")) as Dictionary if (sev_c != null and sev_c.has_method("build_public_observation")) else {"active": false, "id": "", "rolled_back": false}
			if bool(ev_c.get("rolled_back", false)):
				return {"ok": false, "reason": "clock_rolled_back"}
			var ev_id_c := String(ev_c.get("id", ""))
			if not bool(ev_c.get("active", false)) or ev_id_c.is_empty():
				return {"ok": false, "reason": "no_active_event"}
			var ce_res: Dictionary = sess_c.call("commit_op", cid, "agent_celebrate_event", func() -> Dictionary:
				return {"ok": true, "activity": "celebrate_event", "event_id": ev_id_c, "event_active": true, "style": style_c}
			, _commit_req_id_for(cid, ctx_ce), req_ce) as Dictionary
			if bool(ce_res.get("ok", false)) and not bool(ce_res.get("replayed", false)):
				var act_ce := _find_actor(cid)
				if act_ce != null:
					var bub := "sparkle" if style_c in ["sparkler", "toast"] else ("music" if style_c == "dance" else "heart")
					act_ce.show_pixel_bubble(bub, "", 2.6)
					act_ce.trigger_greet_hop()
			return ce_res
		"offer_item":
			return _exec_gift_player(cid, args, player_away)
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
			var ctx_l := _extract_req_ctx(args)
			var req_l := {"verb": "post_letter", "title": title, "body": body}
			var hit_l := _precheck_persisted_receipt(sess, cid, "agent_post_letter", ctx_l, req_l)
			if bool(hit_l.get("found", false)):
				if bool(hit_l.get("conflict", false)):
					return {"ok": false, "reason": "request_id_conflict"}
				return hit_l["result"] as Dictionary
			var g_l := _guard_state_for_verb(cid, "post_letter")
			if not bool(g_l.get("ok", false)):
				return g_l
			var sender_nm := String(db.call("get_npc_name", cid)) if db != null else cid
			var dk := int(clk.call("get_current_day_key")) if clk != null else 0
			return sess.call("commit_op", cid, "agent_post_letter", func() -> Dictionary:
				var l := mb.call("deliver_letter", sender_nm, title, body, dk) as Dictionary
				return {"ok": true, "mail_id": String(l.get("id", ""))}
			, _commit_req_id_for(cid, ctx_l), req_l) as Dictionary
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
	if ugc != null and ugc.get("catalog") is ValleyCatalog:
		cat = ugc.get("catalog") as ValleyCatalog
	if cat == null and isle_kernel.get("game") != null:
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

	var g_u := _guard_state_for_verb(cid, "create_ugc_item")
	if not bool(g_u.get("ok", false)):
		return g_u
	if bool(sess.get("read_only")) or bool(sess.get("commit_unknown_locked")):
		return {"ok": false, "reason": "read_only_session"}
	var is_hero_creator := (cid == "clover" and vil != null and bool(vil.get("manager_only")))
	var pock_u: Variant = isle_kernel.get("pockets")
	var home_u: Variant = isle_kernel.get("home")
	if not is_hero_creator and (vil == null or not (vil.get("roster") as Dictionary).has(cid)):
		return {"ok": false, "reason": "not_resident"}
	if int(ugc.call("get_remaining_quota", cid, dk)) <= 0:
		return {"ok": false, "reason": "daily_ugc_quota_exceeded"}
	if is_hero_creator:
		var p_free := int(pock_u.call("count_free_slots")) if pock_u != null else 0
		var s_free := (int(home_u.call("get_storage_capacity")) - int(home_u.call("get_storage_used_count"))) if home_u != null else 0
		if p_free <= 0 and s_free <= 0:
			return {"ok": false, "reason": "pocket_full"}
	else:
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
		var delivered_to := "villager_inventory"
		if is_hero_creator:
			ugc.call("publish_runtime_item", iid)
			if pock_u != null and int(pock_u.call("count_free_slots")) > 0:
				var add_hr: Dictionary = pock_u.call("add_item", iid, 1) as Dictionary
				if not bool(add_hr.get("ok", false)):
					return add_hr
				delivered_to = "pockets"
			elif home_u != null:
				(home_u.get("storage_items") as Array).append({"id": iid, "qty": 1})
				delivered_to = "home_storage"
			else:
				return {"ok": false, "reason": "pocket_full"}
		else:
			var inv_r: Dictionary = vil.call("add_item_to_villager_inventory", cid, iid, true) as Dictionary
			if not bool(inv_r.get("ok", false)):
				return inv_r
		if not bool(reg_r.get("deduped", false)) and isle_kernel.get("nook_miles") != null:
			isle_kernel.nook_miles.record_stat("ugc_crafted", 1)
			if is_hero_creator:
				isle_kernel.nook_miles.record_stat("diy_crafted", 1)
		if vil != null and bool(vil.get("manager_only")):
			vil.life.record(isle_kernel, "ugc_create", "亲手打造了「%s」" % String(val["name"]), {"item_id": iid, "delivered_to": delivered_to}, [cid])
		return {"ok": true, "item_id": iid, "delivered_to": delivered_to, "deduped": bool(reg_r.get("deduped", false))}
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
	if not _is_int_like(args.get("cx", null)) or not _is_int_like(args.get("cz", null)):
		return {"ok": false, "reason": "invalid_args"}
	var cx := int(args["cx"])
	var cz := int(args["cz"])
	var vil: Variant = isle_kernel.get("villagers")
	var tm: Variant = isle_kernel.get("tile_map")
	var db: Variant = isle_kernel.get("db")
	var sess: Variant = isle_kernel.get("session")
	if vil == null or tm == null or db == null or sess == null or item_id.is_empty():
		return {"ok": false, "reason": "invalid_args"}
	var ctx_p := _extract_req_ctx(args)
	var req_p := {"verb": "place_item", "item_id": item_id, "cx": cx, "cz": cz}
	var hit_p := _precheck_persisted_receipt(sess, cid, "agent_place_item", ctx_p, req_p)
	if bool(hit_p.get("found", false)):
		if bool(hit_p.get("conflict", false)):
			return {"ok": false, "reason": "request_id_conflict"}
		return hit_p["result"] as Dictionary
	var g_p := _guard_state_for_verb(cid, "place_item")
	if not bool(g_p.get("ok", false)):
		return g_p
	var idef: Dictionary = db.call("get_item", item_id) as Dictionary
	if idef.is_empty():
		return {"ok": false, "reason": "unknown_item"}
	var fp_a: Array = idef.get("fp", [2, 2]) as Array
	var w_t := maxi(1, int(ceil(float(int(fp_a[0]) if fp_a.size() >= 1 else 2) * 0.5)))
	var h_t := maxi(1, int(ceil(float(int(fp_a[1]) if fp_a.size() >= 2 else 2) * 0.5)))
	var blk := String(idef.get("place", "floor")) != "rug"
	var commit_req_id := _commit_req_id_for(cid, ctx_p)
	var pres: Dictionary = sess.call("commit_op", cid, "agent_place_item", func() -> Dictionary:
		if blk:
			var fp_rect := Rect2i(cx, cz, w_t, h_t)
			var cabin_porch := IsleVillagerAutonomyScript.resolve_cabin_porch_cell(vil, tm, null, "starter_uchi")
			if cabin_porch.x >= 0 and fp_rect.has_point(cabin_porch):
				return {"ok": false, "reason": "blocks_doorway"}
			if isle_kernel.get("onboarding") != null and isle_kernel.onboarding.player_tent_cell.x >= 0 and isle_kernel.get("hero_life") != null:
				var h_porch_w: Vector3 = isle_kernel.hero_life.home_door(isle_kernel)
				var h_porch_c := IsleTileMapScript.world_to_cell(h_porch_w.x, h_porch_w.z)
				if fp_rect.has_point(h_porch_c):
					return {"ok": false, "reason": "blocks_doorway"}
		if not bool(tm.call("can_place_footprint", cx, cz, w_t, h_t, false, false)):
			return {"ok": false, "reason": "footprint_blocked"}
		if blk:
			var fp_rect := Rect2i(cx, cz, w_t, h_t)
			var p_act: Variant = isle_kernel.get("player_actor")
			var istg: Variant = isle_kernel.get("interior_stage")
			var mtour: Variant = isle_kernel.get("mystery_tour")
			var player_on_main := (p_act != null) and (istg == null or not bool(istg.get("is_active"))) and (mtour == null or not bool(mtour.get("is_active")))
			if player_on_main:
				var pc_p: Vector2i = isle_kernel.call("get_player_cell") as Vector2i
				if fp_rect.has_point(pc_p):
					return {"ok": false, "reason": "overlaps_player"}
		var rm: Dictionary = vil.call("remove_item_from_villager_inventory", cid, item_id) as Dictionary
		if not bool(rm.get("ok", false)):
			return rm
		_place_seq += 1
		var pid := "ugc_pl_%s_%d_%d_%d_%d" % [cid, cx, cz, int(sess.get("next_seq")), _place_seq]
		if not bool(tm.call("add_placement", {"id": pid, "kind": "furniture", "item_id": item_id, "def_id": item_id, "cx": cx, "cz": cz, "w": w_t, "h": h_t, "blocking": blk, "owner": cid})):
			return {"ok": false, "reason": "placement_failed"}
		if bool(vil.get("manager_only")):
			vil.life.record(isle_kernel, "place_item", "在户外摆放了「%s」" % String(db.call("get_item_name", item_id)), {"item_id": item_id, "cell": [cx, cz]}, [cid])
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
		var act_pl := _find_actor(cid)
		if act_pl != null:
			var pl_wp: Vector3 = tm.call("cell_center_world", cx, cz) as Vector3
			isle_kernel.play_actor_interaction(act_pl, "place_item", pl_wp, item_id, "", "place")
	return pres


func _exec_gift_player(cid: String, args: Dictionary, player_away: bool = false) -> Dictionary:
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
	var ctx_g := _extract_req_ctx(args)
	var req_g := {"verb": "gift_player", "item_id": item_id, "note": note}
	var hit_g := _precheck_persisted_receipt(sess, cid, "agent_gift_player", ctx_g, req_g)
	if bool(hit_g.get("found", false)):
		if bool(hit_g.get("conflict", false)):
			return {"ok": false, "reason": "request_id_conflict"}
		return hit_g["result"] as Dictionary
	var g_g := _guard_state_for_verb(cid, "gift_player")
	if not bool(g_g.get("ok", false)):
		return g_g
	if player_away:
		return {"ok": false, "reason": "player_away"}
	var sender_nm := String(db.call("get_npc_name", cid)) if db != null else cid
	var item_nm := String(db.call("get_item_name", item_id)) if db != null else item_id
	var dk := int(clk.call("get_current_day_key")) if clk != null else 0
	var commit_req_id := _commit_req_id_for(cid, ctx_g)
	var g_res := sess.call("commit_op", cid, "agent_gift_player", func() -> Dictionary:
		var rm: Dictionary = vil.call("remove_item_from_villager_inventory", cid, item_id) as Dictionary
		if not bool(rm.get("ok", false)):
			return rm
		var it_d: Dictionary = rm.get("item", {}) as Dictionary
		var var_s := String(it_d.get("variant", ""))
		var meta_d := (it_d.get("meta", {}) as Dictionary).duplicate(true)
		if bool(vil.get("manager_only")):
			meta_d["gift_from"] = cid
			meta_d["protected"] = true
		var dest := "pockets"
		if pk != null and bool(pk.call("can_add", item_id, 1, var_s, meta_d)):
			pk.call("add_item", item_id, 1, -1, var_s, meta_d)
		elif mb != null:
			mb.call("deliver_letter", sender_nm, "送你的工作台「%s」" % item_nm, note, dk, {"item_id": item_id, "qty": 1, "variant": var_s, "meta": meta_d})
			dest = "mailbox"
		else:
			return {"ok": false, "reason": "player_pocket_full"}
		if bool(vil.get("manager_only")):
			vil.life.record(isle_kernel, "gift", "把「%s」送给了%s" % [item_nm, isle_kernel.onboarding.player_name if isle_kernel.get("onboarding") != null else "主角"], {"item_id": item_id, "delivered_to": dest}, [cid, "clover"])
		return {"ok": true, "item_id": item_id, "delivered_to": dest}
	, commit_req_id, req_g) as Dictionary
	if bool(g_res.get("ok", false)) and not bool(g_res.get("replayed", false)):
		var act_g := _find_actor(cid)
		if act_g != null:
			var p_act_g: Variant = isle_kernel.get("player_actor")
			isle_kernel.play_actor_interaction(act_g, "present_item", p_act_g.current_anchor_pos if p_act_g != null else Vector3.ZERO)
			act_g.show_pixel_bubble("gift", "", 2.4)
	return g_res




func _require_hero_ready(cid: String, allow_indoor: bool = true) -> Dictionary:
	var k := isle_kernel
	if k == null or not k.villagers.manager_only or k.onboarding.phase != "active":
		return {"ok": false, "reason": "not_resident"}
	if cid != "clover":
		return {"ok": false, "reason": "wrong_role"}
	if k.mystery_tour.is_active or k.hero_life.blocked(k) or k.fishing.cast_state != "idle" or k.villagers.life.mode != "awake" or k.player_controller.is_moving():
		return {"ok": false, "reason": "player_priority_active"}
	if not allow_indoor and k.interior_stage.is_active:
		return {"ok": false, "reason": "must_be_outdoors"}
	return {"ok": true}


func _exec_place_partner_cabin(cid: String, args: Dictionary) -> Dictionary:
	var k := isle_kernel
	var ctx := _extract_req_ctx(args)
	var payload := args.duplicate(true)
	payload.erase("__req_ctx")
	var prior := _precheck_persisted_receipt(k.session, cid, "agent_place_partner_cabin", ctx, payload)
	if bool(prior.get("found", false)):
		return prior.get("result", {"ok": false, "reason": "request_id_conflict"})
	var g_pc := _guard_state_for_verb(cid, "place_partner_cabin")
	if not bool(g_pc.get("ok", false)):
		return g_pc
	var rdy := _require_hero_ready(cid, false)
	if not bool(rdy.get("ok", false)):
		return rdy
	var is_relocate := not bool(k.villagers.cabin_pending)
	var coords := _parse_optional_cell_coords(args, k.tile_map)
	if not bool(coords.get("ok", false)):
		return coords
	var site := Vector2i(-1, -1)
	if String(coords.get("mode", "auto")) == "explicit":
		site = Vector2i(int(coords["cx"]), int(coords["cz"]))
	else:
		var prefer_plaza := bool(args.get("prefer_plaza", true))
		var ignore_pid := "house_starter_uchi" if is_relocate else ""
		var plaza_c: Vector2i = k.tile_map.get_plaza_cabin_cell()
		if prefer_plaza and bool(IsleVillagersScript.can_place_partner_cabin_at(k.tile_map, plaza_c.x, plaza_c.y, ignore_pid).get("ok", false)):
			site = plaza_c
		else:
			site = k._find_partner_cabin_site_near_player(is_relocate)
	if site.x < 0:
		return {"ok": false, "reason": "no_valid_cabin_site"}
	var res: Dictionary = k.session.commit_op(cid, "agent_place_partner_cabin", func() -> Dictionary:
		var pr: Dictionary = k.villagers.place_partner_cabin(k.tile_map, k.pockets, site.x, site.y, is_relocate)
		if bool(pr.get("ok", false)):
			k.villagers.life.record(k, "partner_cabin", "安放了搭档小屋", {"cell": [site.x, site.y], "relocated": is_relocate}, ["clover", "starter_uchi"])
		return pr
	, _commit_req_id_for(cid, ctx), payload)
	if bool(res.get("ok", false)) and not bool(res.get("replayed", false)):
		var bw := int(res.get("w", 3))
		var bh := int(res.get("h", 3))
		var pc_now: Vector2i = k.get_player_cell()
		if Rect2i(site.x, site.y, bw, bh).has_point(pc_now):
			var door_pos: Vector3 = k._find_building_front_door_pos(k.tile_map, site.x, site.y, bw, bh)
			k.teleport_player_to_cell(IsleTileMapScript.world_to_cell(door_pos.x, door_pos.z))
		k.tile_nav.setup(k.tile_map)
		if k.sea_field != null:
			k.sea_field.rebuild(k.tile_map, k.tile_nav)
		k.world_props.hide_partner_cabin_ghost()
		k.world_props.rebuild_landmarks(k.onboarding, k.town_hall, k.villagers)
		var site_acre := IsleTileMapScript.cell_to_acre(site.x, site.y)
		k.world_props.sync_active_props(site_acre, 2, true)
		if k.autonomy != null and k.clock != null:
			var dt_c: Dictionary = k.clock.get_datetime()
			k.autonomy.send_to_cabin(IsleVillagersScript.MANAGER_ID, k.villagers, k.tile_map, k.tile_nav, k.world_props, k.clock.get_current_day_key(), int(dt_c.get("hour", 10)))
		k._sync_world_visual_hooks()
		k.ui_root.refresh_all_views()
	return res


func _exec_design_wear(cid: String, verb: String, args: Dictionary) -> Dictionary:
	var k := isle_kernel
	var ctx := _extract_req_ctx(args)
	var payload := args.duplicate(true)
	payload.erase("__req_ctx")
	var op := "agent_" + verb
	var prior := _precheck_persisted_receipt(k.session, cid, op, ctx, payload)
	if bool(prior.get("found", false)):
		return prior.get("result", {"ok": false, "reason": "request_id_conflict"})
	var g_dw := _guard_state_for_verb(cid, verb)
	if not bool(g_dw.get("ok", false)):
		return g_dw
	var rdy := _require_hero_ready(cid, true)
	if not bool(rdy.get("ok", false)):
		return rdy
	if k.swim_state != null and k.swim_state.is_in_water():
		return {"ok": false, "reason": "in_water"}
	var res: Dictionary = k.session.commit_op(cid, op, func() -> Dictionary:
		if verb == "clear_design":
			var slot_c := String(args.get("slot", "outfit")).strip_edges()
			return k.closet.set_worn_design("", "", slot_c)
		var design_id := String(args.get("design_id", "")).strip_edges()
		if design_id.is_empty() or k.designs.get_slot_by_id(design_id).is_empty():
			return {"ok": false, "reason": "unknown_design"}
		var garment_id := String(args.get("garment_id", "canvas_tee")).strip_edges()
		var slot_id := String(args.get("slot", "")).strip_edges()
		var wr: Dictionary = k.closet.set_worn_design(design_id, garment_id, slot_id)
		if bool(wr.get("ok", false)):
			var d_nm := String(k.designs.get_slot_by_id(design_id).get("name", design_id))
			k.villagers.life.record(k, "wear_design", "换上了自制图案「%s」" % d_nm, {"design_id": design_id, "slot": String(wr.get("slot", slot_id))}, ["clover"])
		return wr
	, _commit_req_id_for(cid, ctx), payload)
	if bool(res.get("ok", false)) and not bool(res.get("replayed", false)):
		k._refresh_player_closet_appearance()
		k.ui_root.refresh_all_views()
	return res


func _has_nearby_crafting_station(k: Node, st_kind: String) -> bool:
	var want_stove := (st_kind == "cooking")
	if k.interior_stage != null and k.interior_stage.is_active:
		for item in k.interior_stage.get_room_items():
			var iid := String(item.get("id", ""))
			if want_stove and (k.db.item_has_tag(iid, "stove") or "stove" in iid or "oven" in iid or "kitchen" in iid):
				return true
			if not want_stove and (k.db.item_has_tag(iid, "workbench") or "workbench" in iid):
				return true
		return false
	var pc: Vector2i = k.get_player_cell()
	if k.tile_map == null:
		return false
	if not want_stove:
		var po_wb: Vector2i = k.tile_map.get_plaza_origin() + Vector2i(5, 1)
		var pdx := po_wb.x - pc.x
		var pdz := po_wb.y - pc.y
		if pdx * pdx + pdz * pdz <= 25:
			return true
	var checked_pids := {}
	for dz in range(-4, 5):
		for dx in range(-4, 5):
			if dx * dx + dz * dz > 16:
				continue
			var cx := pc.x + dx
			var cz := pc.y + dz
			if not k.tile_map.in_bounds(cx, cz):
				continue
			var pd: Dictionary = k.tile_map.get_placement_at(cx, cz)
			if pd.is_empty():
				continue
			var pid := String(pd.get("id", ""))
			if checked_pids.has(pid):
				continue
			checked_pids[pid] = true
			var iid := String(pd.get("item_id", pd.get("def_id", "")))
			var pkind := String(pd.get("kind", ""))
			if want_stove:
				if k.db.item_has_tag(iid, "stove") or "stove" in iid or "oven" in iid or "kitchen" in iid:
					return true
			else:
				if pkind == "workbench" or k.db.item_has_tag(iid, "workbench") or "workbench" in iid:
					return true
	return false


func _exec_craft_diy(cid: String, args: Dictionary) -> Dictionary:
	var k := isle_kernel
	var ctx := _extract_req_ctx(args)
	var payload := args.duplicate(true)
	payload.erase("__req_ctx")
	var prior := _precheck_persisted_receipt(k.session, cid, "agent_craft_diy", ctx, payload)
	if bool(prior.get("found", false)):
		return prior.get("result", {"ok": false, "reason": "request_id_conflict"})
	var g_cd := _guard_state_for_verb(cid, "craft_diy")
	if not bool(g_cd.get("ok", false)):
		return g_cd
	var rdy := _require_hero_ready(cid, true)
	if not bool(rdy.get("ok", false)):
		return rdy
	var recipe_id := String(args.get("recipe_id", "")).strip_edges()
	var raw_qty: Variant = args.get("qty", 1)
	if not _is_int_like(raw_qty):
		return {"ok": false, "reason": "invalid_params"}
	var batch_qty := clampi(int(raw_qty), 1, 5)
	if recipe_id.is_empty():
		return {"ok": false, "reason": "invalid_params"}
	var st_kind: String = k.diy.get_recipe_station_kind(recipe_id)
	if not _has_nearby_crafting_station(k, st_kind):
		return {"ok": false, "reason": "station_not_nearby", "required_station": "stove" if st_kind == "cooking" else "workbench"}
	var res: Dictionary = k.session.commit_op(cid, "agent_craft_diy", func() -> Dictionary:
		var cr: Dictionary = k.diy.craft_on(recipe_id, k.pockets, st_kind, k.nook_miles, batch_qty, IsleHousekeepingScript.excluded(k))
		if bool(cr.get("ok", false)):
			var verb_zh := "做了" if st_kind == "cooking" else "制作"
			k.villagers.life.record(k, st_kind, verb_zh + k.db.get_item_name(String(cr.get("output", ""))) + " ×%d" % int(cr.get("qty", 1)), {"item_id": String(cr.get("output", ""))}, ["clover"])
			k.villagers.life.effort(2)
			k.tool_ring.auto_fill_from_pockets(k.pockets, k.db)
		return cr
	, _commit_req_id_for(cid, ctx), payload)
	if bool(res.get("ok", false)) and not bool(res.get("replayed", false)):
		var out_iid := String(res.get("output", ""))
		k.play_actor_interaction(k.player_actor, "cook_stir" if st_kind == "cooking" else "craft_work", Vector3.ZERO, out_iid, "", "pickup")
		if k.thumb_baker != null and k.thumb_baker.has_method("queue_bake_item"):
			k.thumb_baker.call("queue_bake_item", out_iid, "")
		k.ui_root.refresh_all_views()
	return res


func _exec_store_item(cid: String, args: Dictionary) -> Dictionary:
	var k := isle_kernel
	var ctx := _extract_req_ctx(args)
	var payload := args.duplicate(true)
	payload.erase("__req_ctx")
	var prior := _precheck_persisted_receipt(k.session, cid, "agent_store_item", ctx, payload)
	if bool(prior.get("found", false)):
		return prior.get("result", {"ok": false, "reason": "request_id_conflict"})
	var g_st := _guard_state_for_verb(cid, "store_item")
	if not bool(g_st.get("ok", false)):
		return g_st
	var rdy := _require_hero_ready(cid, true)
	if not bool(rdy.get("ok", false)):
		return rdy
	if k.interior_stage == null or not k.interior_stage.is_active or k.interior_stage.site_id != "home:player":
		return {"ok": false, "reason": "must_be_at_home"}
	var mode := String(args.get("mode", "deposit")).strip_edges().to_lower()
	if not _is_int_like(args.get("slot", null)):
		return {"ok": false, "reason": "invalid_params"}
	var raw_sq: Variant = args.get("qty", 1)
	if not _is_int_like(raw_sq):
		return {"ok": false, "reason": "invalid_params"}
	var slot_idx := int(args["slot"])
	var qty := maxi(1, int(raw_sq))
	var res: Dictionary = k.session.commit_op(cid, "agent_store_item", func() -> Dictionary:
		if mode == "deposit":
			var p_it: Dictionary = k.pockets.get_slot(slot_idx)
			if not p_it.is_empty() and Living.Life.protected(p_it):
				return {"ok": false, "reason": "protected"}
			return k.home.deposit_from_pocket(slot_idx, k.pockets, k.db)
		if mode == "withdraw":
			return k.home.withdraw_to_pocket(slot_idx, qty, k.pockets, k.db)
		if mode == "fridge_deposit":
			var pf_it: Dictionary = k.pockets.get_slot(slot_idx)
			if not pf_it.is_empty() and Living.Life.protected(pf_it):
				return {"ok": false, "reason": "protected"}
			return k.home.deposit_to_fridge(slot_idx, k.pockets, k.db)
		if mode == "fridge_withdraw":
			return k.home.withdraw_from_fridge(slot_idx, qty, k.pockets, k.db)
		return {"ok": false, "reason": "invalid_mode"}
	, _commit_req_id_for(cid, ctx), payload)
	if bool(res.get("ok", false)) and not bool(res.get("replayed", false)):
		k.play_actor_interaction(k.player_actor, "place_item" if "deposit" in mode else "pickup_surface", Vector3.ZERO, String(res.get("item_id", "")), "", "place" if "deposit" in mode else "pickup")
		k.ui_root.refresh_all_views()
	return res


func _exec_manage_pocket(cid: String, args: Dictionary) -> Dictionary:
	var k := isle_kernel
	var ctx := _extract_req_ctx(args)
	var payload := args.duplicate(true)
	payload.erase("__req_ctx")
	var prior := _precheck_persisted_receipt(k.session, cid, "agent_manage_pocket", ctx, payload)
	if bool(prior.get("found", false)):
		return prior.get("result", {"ok": false, "reason": "request_id_conflict"})
	var g_mp := _guard_state_for_verb(cid, "manage_pocket")
	if not bool(g_mp.get("ok", false)):
		return g_mp
	var rdy := _require_hero_ready(cid, true)
	if not bool(rdy.get("ok", false)):
		return rdy
	var op_m := String(args.get("op", "")).strip_edges().to_lower()
	if op_m == "unlock":
		return {"ok": false, "reason": "player_only_unlock"}
	var res: Dictionary = k.session.commit_op(cid, "agent_manage_pocket", func() -> Dictionary:
		if op_m == "sort":
			k.pockets.sort_pockets()
			return {"ok": true, "op": "sort"}
		if not _is_int_like(args.get("slot", null)):
			return {"ok": false, "reason": "invalid_params"}
		var slot_i := int(args["slot"])
		if slot_i < 0 or slot_i >= k.pockets.capacity:
			return {"ok": false, "reason": "slot_out_of_range"}
		var cur_it: Dictionary = k.pockets.get_slot(slot_i)
		if op_m == "lock":
			if cur_it.is_empty():
				return {"ok": false, "reason": "empty_slot"}
			var meta_d: Dictionary = (cur_it.get("meta", {}) as Dictionary).duplicate(true) if cur_it.get("meta") is Dictionary else {}
			meta_d["locked"] = true
			cur_it["meta"] = meta_d
			k.pockets.slots[slot_i] = cur_it
			return {"ok": true, "op": op_m, "slot": slot_i, "locked": Living.Life.protected(cur_it)}
		if op_m == "split":
			var raw_qs: Variant = args.get("qty", 1)
			var raw_ts: Variant = args.get("to_slot", -1)
			if not _is_int_like(raw_qs) or not _is_int_like(raw_ts):
				return {"ok": false, "reason": "invalid_params"}
			var qty_s := int(raw_qs)
			var to_s := int(raw_ts)
			if qty_s <= 1 and to_s < 0:
				return k.pockets.split_one(slot_i)
			return k.pockets.split_slot(slot_i, qty_s, to_s)
		if op_m in ["move", "swap"]:
			if not _is_int_like(args.get("to_slot", null)):
				return {"ok": false, "reason": "invalid_params"}
			return k.pockets.move_or_merge_slot(slot_i, int(args["to_slot"]))
		return {"ok": false, "reason": "invalid_op"}
	, _commit_req_id_for(cid, ctx), payload)
	if bool(res.get("ok", false)) and not bool(res.get("replayed", false)):
		k.ui_root.refresh_all_views()
	return res


func _exec_claim_mail(cid: String, args: Dictionary) -> Dictionary:
	var k := isle_kernel
	var ctx := _extract_req_ctx(args)
	var payload := args.duplicate(true)
	payload.erase("__req_ctx")
	var prior := _precheck_persisted_receipt(k.session, cid, "agent_claim_mail", ctx, payload)
	if bool(prior.get("found", false)):
		return prior.get("result", {"ok": false, "reason": "request_id_conflict"})
	var g_cm := _guard_state_for_verb(cid, "claim_mail")
	if not bool(g_cm.get("ok", false)):
		return g_cm
	var rdy := _require_hero_ready(cid, true)
	if not bool(rdy.get("ok", false)):
		return rdy
	if k.mailbox == null:
		return {"ok": false, "reason": "mailbox_unavailable"}
	k._guard_clock_before_economic_op()
	var mail_id := String(args.get("mail_id", "")).strip_edges()
	if mail_id.is_empty():
		for lv in k.mailbox.letters:
			var ld := lv as Dictionary
			var att_v: Variant = ld.get("attachment", ld.get("attachments", {}))
			var has_att := (att_v is Dictionary and not (att_v as Dictionary).is_empty()) or (att_v is Array and not (att_v as Array).is_empty())
			if has_att and not bool(ld.get("claimed", false)):
				mail_id = String(ld.get("id", ""))
				break
	if mail_id.is_empty():
		return {"ok": false, "reason": "no_unclaimed_mail"}
	var res: Dictionary = k.session.commit_op(cid, "agent_claim_mail", func() -> Dictionary:
		k.mailbox.mark_read(mail_id)
		var cr: Dictionary = k.mailbox.claim_attachment(mail_id, k.pockets, k.wallet)
		if bool(cr.get("ok", false)):
			k.villagers.life.record(k, "mail", "从信箱取出了包裹", {"mail_id": mail_id}, ["clover"])
		return cr
	, _commit_req_id_for(cid, ctx), payload)
	if bool(res.get("ok", false)) and not bool(res.get("replayed", false)):
		k.play_actor_interaction(k.player_actor, "pickup_surface", Vector3.ZERO, String(res.get("item_id", "")), "", "pickup")
		if k.world_props != null:
			k.world_props.wobble_mailbox()
		k._sync_world_visual_hooks()
		k.ui_root.refresh_all_views()
	return res


func is_resident_ai_online(vid: String) -> bool:
	return is_agent_online(vid)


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
