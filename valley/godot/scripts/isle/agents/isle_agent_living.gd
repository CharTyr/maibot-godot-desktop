extends RefCounted
## Shared by the authenticated resident gateway and its scene projection.
const Closet = preload("res://scripts/isle/player/isle_closet.gd")
const Life = preload("res://scripts/isle/social/isle_daily_life.gd")
const Lines = preload("res://scripts/isle/social/isle_manager_lines.gd")
const FoodEcology = preload("res://scripts/isle/activities/isle_food_ecology.gd")
const HERO := "clover"
const MANAGER := "starter_uchi"
const Map = preload("res://scripts/isle/world/isle_tile_map.gd")
const TALK_DISTANCE := 2.5 * Map.TILE_SIZE_M


static func _resident_actor_in_scene(k: Node, cid: String) -> Variant:
	var key := cid.strip_edges().to_lower()
	if key == HERO:
		return k.player_actor
	if k.is_interior_active():
		return k.interior_stage._indoor_npc_actors.get(key, null)
	return k.world_props.get_npc_actor(key) if k.world_props != null else null


static func _manager_actor(k: Node) -> Variant:
	return _resident_actor_in_scene(k, MANAGER)


static func earshot_candidates(k: Node, cid: String = HERO) -> Array[String]:
	var out: Array[String] = []
	if k == null or k.mystery_tour.is_active or (k.has_method("is_on_harbor") and bool(k.call("is_on_harbor"))):
		return out
	var key := cid.strip_edges().to_lower()
	if key.is_empty():
		key = HERO
	var self_actor = _resident_actor_in_scene(k, key)
	if not is_instance_valid(self_actor) or not self_actor.is_visible_in_tree():
		return out
	var all_ids: Array = k.call("list_resident_ids") if k.has_method("list_resident_ids") else [HERO, MANAGER]
	for raw_other in all_ids:
		var other := String(raw_other).strip_edges().to_lower()
		if other.is_empty() or other == key:
			continue
		var other_actor = _resident_actor_in_scene(k, other)
		if is_instance_valid(other_actor) and other_actor.is_visible_in_tree() \
			and other_actor.global_position.distance_to(self_actor.global_position) <= TALK_DISTANCE:
			out.append(other)
	return out


static func can_talk(k: Node, cid: String = HERO) -> bool:
	return not earshot_candidates(k, cid).is_empty()


static func _new_arrivals(k: Node, text: String) -> String:
	var cabin = k.villagers.cabin
	var sections := []
	if "裙" in text or "衣" in text:
		sections.append("clothes")
	if "家具" in text:
		sections.append("furniture")
	if "帽" in text or "配饰" in text or "鞋" in text:
		sections.append("accessories")
	if "工具" in text:
		sections.append("tools")
	if "种子" in text:
		sections.append_array(["garden", "crops"])
	if sections.is_empty():
		sections = cabin.rooms.keys()
	for section in sections:
		for id in cabin.rooms[section]:
			if cabin.stock.has(id) and cabin.last_shown.get(id) == k.clock.high_water_day_key:
				return Lines.NEW_STOCK % k.db.get_item_name(id)
	return Lines.NO_NEW_STOCK


static func _mentions(text: String, words: Array) -> bool:
	return words.any(func(word): return word in text)


static func _answer(k: Node, text: String) -> String:
	# A topic alone (e.g. showing someone a new dress) is not a service request.
	if _mentions(text, ["再见", "回头见", "待会见", "明天见", "晚安", "先走", "先歇"]):
		return ""
	if _mentions(text, ["好看吗", "喜欢吗", "你喜欢", "合适吗", "好不好看", "你觉得", "我知道怎么", "我学会"]):
		return ""
	var location := _mentions(text, ["在哪", "哪里", "哪儿", "哪边", "哪间", "哪扇", "怎么走", "怎么买", "哪买", "哪找"])
	var asking := location or _mentions(text, ["吗", "？", "?", "请问", "有没有", "多少", "怎么", "如何", "教我", "想买", "想试穿", "有什", "哪些", "上新了没"])
	if not asking:
		return ""
	if _mentions(text, ["上新", "新款", "新到", "新货"]):
		return _new_arrivals(k, text)
	if "帐篷" in text and k.onboarding.tent_pending and _mentions(text, ["怎么搭", "搭哪", "搭在", "怎么用", "怎么放", "在哪"]):
		return Lines.PITCH
	if _mentions(text, ["怎么钓", "怎么抛", "如何钓", "教我钓", "钓鱼技巧", "钓鱼怎么", "怎么甩竿"]):
		return Lines.FISHING
	if _mentions(text, ["钓竿", "鱼竿"]) and (location or _mentions(text, ["还有", "有没有", "卖吗", "有货", "多少", "价格", "想买", "卖完", "有钓竿吗", "有鱼竿吗"])):
		if not k.villagers.cabin.stock.has("tool_flimsy_rod"):
			return Lines.ROD_SOLD
		return Lines.ROD % k.db.get_item("tool_flimsy_rod").buy_price
	var clothing := _mentions(text, ["衣服", "服装", "裙", "帽", "鞋"])
	if _mentions(text, ["试穿", "试衣间", "试衣服"]) or (clothing and (location or _mentions(text, ["能试", "可以试", "怎么试"]))):
		return Lines.CLOTHES
	if "家具" in text and (location or _mentions(text, ["怎么付", "结账", "柜台", "直接买", "能买", "可以买吗"])):
		return Lines.FURNITURE
	if location and _mentions(text, ["种子", "工具", "种苗"]):
		return Lines.SUPPLIES
	return ""


static func _reaction(text: String) -> String:
	if _mentions(text, ["晚安", "睡觉", "先歇", "歇息"]):
		return "sleep"
	if _mentions(text, ["谢谢", "多谢"]):
		return "heart"
	return "happy"


static func _has_forbidden_control_chars(text: String) -> bool:
	for i in range(text.length()):
		var cp := text.unicode_at(i)
		if cp < 0x20 or cp == 0x7F:
			return true
		if cp == 0x061C or cp == 0x200E or cp == 0x200F or cp == 0xFEFF:
			return true
		if (cp >= 0x202A and cp <= 0x202E) or (cp >= 0x2066 and cp <= 0x2069):
			return true
	return false


static func talk(k: Node, cid: String, args: Dictionary) -> Dictionary:
	if not args.get("text") is String:
		return {"ok": false, "reason": "invalid_params"}
	var text: String = args.text.strip_edges()
	if text.is_empty() or text.length() > 100 or _has_forbidden_control_chars(text):
		return {"ok": false, "reason": "invalid_text"}
	var cands := earshot_candidates(k, cid)
	var raw_target: Variant = args.get("target", args.get("target_cid", args.get("listener", null)))
	var target_id := ""
	if raw_target != null:
		if not (raw_target is String):
			return {"ok": false, "reason": "invalid_params"}
		target_id = String(raw_target).strip_edges().to_lower()
	if not target_id.is_empty():
		var valid_target: bool = (k.call("is_playable_resident", target_id) if k.has_method("is_playable_resident") else (target_id in [HERO, MANAGER]))
		if target_id == cid or not valid_target:
			return {"ok": false, "reason": "unknown_target"}
		if not cands.has(target_id):
			return {"ok": false, "reason": "not_in_earshot"}
	else:
		if cands.is_empty():
			return {"ok": false, "reason": "not_in_earshot"}
		if cands.size() > 1:
			return {"ok": false, "reason": "ambiguous_target", "candidates": cands}
		target_id = cands[0]
	if target_id != HERO and k.autonomy.get_owner(target_id) == "player":
		return {"ok": false, "reason": "player_priority_active"}
	if (cid == HERO and target_id == MANAGER) or (cid == MANAGER and target_id == HERO):
		var result: Dictionary = k.villagers.talk_to_villager(MANAGER, k.clock.get_current_day_key(), k.db, k.session.world_seed, k.nook_miles)
		if not result.ok:
			return result
	var online: bool = k.is_resident_ai_online_fast(target_id)
	var turn := {"speaker": cid, "text": text, "listener": target_id, "target": target_id, "listener_online": online}
	if not online:
		turn.reply_emote = _reaction(text)
	var name: String = String(k.call("get_resident_display_name", cid)) if k.has_method("get_resident_display_name") else (k.onboarding.player_name if cid == HERO else k.db.get_npc_name(cid))
	k.villagers.life.record(k, "talk", name + "说「" + text.left(22) + "」", turn, [cid, target_id])
	return {"ok": true, "turn_id": k.villagers.life.serial}.merged(turn)


static func show_turn(k: Node, result: Dictionary) -> void:
	var speaker_id := String(result.get("speaker", ""))
	var listener_id := String(result.get("listener", result.get("target", "")))
	var speaker = _resident_actor_in_scene(k, speaker_id)
	if not is_instance_valid(speaker):
		return
	var speaker_online: bool = k.is_resident_ai_online_fast(speaker_id)
	if speaker_online:
		speaker.show_dialogue_bubble(result.text, 5.5)
	else:
		speaker.show_pixel_bubble("happy", "", 2.4)
	if result.listener_online:
		return
	var listener = _resident_actor_in_scene(k, listener_id)
	if not is_instance_valid(listener):
		return
	if listener_id != HERO and not k.is_interior_active():
		k.autonomy.pause_for_conversation(listener_id, listener, speaker)
	var generation: int = k.autonomy.control.get(listener_id, {}).get("gen", -1)
	k.get_tree().create_timer(1.5).timeout.connect(func():
		if not is_instance_valid(k) or not is_instance_valid(listener) or not earshot_candidates(k, speaker_id).has(listener_id):
			return
		if not k.autonomy.is_gen_current(listener_id, generation) or k.is_resident_ai_online_fast(listener_id):
			return
		if k.villagers.life.serial != result.turn_id:
			return
		if (listener_id != HERO and k.autonomy.get_owner(listener_id) == "player") or (listener_id == HERO and k.hero_life.blocked(k)):
			return
		listener.show_pixel_bubble(String(result.get("reply_emote", "happy")), "", 2.4)
	, CONNECT_ONE_SHOT)


static func preview(k: Node, args: Dictionary, cid: String = HERO) -> Dictionary:
	var key := cid.strip_edges().to_lower()
	if key.is_empty():
		key = HERO
	var stage = k.interior_stage
	if key == HERO and (not stage.is_active or stage.site_id != k.Cabin.SITE or stage.room_id != "clothes"):
		return {"ok": false, "reason": "wrong_shop_room", "required_room": "clothes"}
	if not args.get("item_id") is String or not args.get("stock_id") is String:
		return {"ok": false, "reason": "invalid_params"}
	var id: String = args.item_id
	var cabin = k.villagers.cabin
	if cabin.stock.get(id) != args.stock_id:
		return {"ok": false, "reason": "sold"}
	var slot := Closet.slot_for_garment(id)
	if slot.is_empty() or cabin.sales_room(id) != "clothes":
		return {"ok": false, "reason": "not_wearable"}
	var cl: Variant = k.call("get_resident_closet", key) if k.has_method("get_resident_closet") else (k.closet if key == HERO else null)
	var recipe: Dictionary = k.CabinUi._try_on(k, id, 0, key)
	var maker := Closet.Maker.new()
	var image := Image.create(168, 60, false, Image.FORMAT_RGBA8)
	image.fill(Color("#fff1d8"))
	for i in 3:
		var sprite := maker.render(recipe, [0, 2, 3][i])
		image.blend_rect(sprite, Rect2i(Vector2i.ZERO, sprite.get_size()), Vector2i(28 + 56 * i, 30) - sprite.get_size() / 2)
	image.resize(672, 240, Image.INTERPOLATE_NEAREST)
	return {"ok": true, "char_id": key, "item_id": id, "stock_id": args.stock_id, "slot": slot, "name": k.db.get_item_name(id),
		"owned": cl != null and cl.owns(id, 0), "price": k.db.get_item(id).buy_price, "mimeType": "image/png",
		"data": Marshalls.raw_to_base64(image.save_png_to_buffer())}


static func _norm_item_snapshot(it: Dictionary) -> Dictionary:
	var copy := it.duplicate(true)
	if copy.get("meta") is Dictionary:
		copy["meta"] = FoodEcology.strip_freshness_meta(copy["meta"] as Dictionary)
	return JSON.parse_string(JSON.stringify(copy)) as Dictionary


static func _source(k: Node, args: Dictionary, storage: bool, cid: String = HERO) -> Dictionary:
	if not k.resident_gateway._is_int_like(args.get("slot")) or not args.get("item") is Dictionary:
		return {}
	var key := cid.strip_edges().to_lower()
	if key.is_empty():
		key = HERO
	var pk: Variant = k.call("get_resident_pockets", key) if k.has_method("get_resident_pockets") else (k.pockets if key == HERO else null)
	if not storage and pk == null:
		return {}
	var index := int(args.slot)
	if index < 0 or index >= (k.home.storage_items.size() if storage else pk.capacity):
		return {}
	var item: Dictionary = k.home.storage_items[index] if storage else pk.get_slot(index)
	if item.is_empty() or Life.protected(item) or (not storage and pk.equipped_slot == index):
		return {}
	if item != args.item and JSON.parse_string(JSON.stringify(item)) != args.item:
		if _norm_item_snapshot(item) != _norm_item_snapshot(args.item as Dictionary):
			return {}
	return item


static func wear(k: Node, args: Dictionary, cid: String = HERO) -> Dictionary:
	var key := cid.strip_edges().to_lower()
	if key.is_empty():
		key = HERO
	var is_swim: bool = bool(k.call("is_resident_swimming", key)) if k.has_method("is_resident_swimming") else (key == HERO and k.swim_state != null and bool(k.swim_state.is_in_water()))
	if is_swim:
		return {"ok": false, "reason": "in_water"}
	var cl: Variant = k.call("get_resident_closet", key) if k.has_method("get_resident_closet") else (k.closet if key == HERO else null)
	if cl == null:
		return {"ok": false, "reason": "not_resident"}
	if not cl.bootstrapped:
		var base_r: Dictionary = k.call("get_resident_recipe", key) if k.has_method("get_resident_recipe") else {}
		cl.bootstrap_from_recipe(base_r, true)
		cl.ensure_equipped_owned()
	var result: Dictionary
	if args.has("slot"):
		if args.has("garment_id") or _source(k, args, false, key).is_empty():
			return {"ok": false, "reason": "item_changed"}
		result = k.wear_pocket_garment(int(args.slot), key)
	else:
		var dye = args.get("dye", 0)
		if not args.get("garment_id") is String or not args.get("part") is String or not k.resident_gateway._is_int_like(dye) or dye < 0 or dye >= Closet.Maker.DYES.size():
			return {"ok": false, "reason": "invalid_params"}
		var gid_s := String(args.garment_id)
		if k.tile_map != null and k.tile_map.is_lake() and gid_s in Closet.WETSUIT_IDS:
			return {"ok": false, "reason": "lake_no_diving"}
		result = cl.equip_garment(args.part, gid_s, int(dye))
	if result.ok:
		var id: String = result.garment_id
		result["actor_cid"] = key
		k.villagers.life.record(k, "wear", "换了装扮" if id.is_empty() else "换上了" + k.db.get_item_name(id), result, [key])
	return result


static func is_lamp(k: Node, id: String) -> bool:
	return id in ["camp_lantern", "furn_desk_lamp", "furn_campfire"] or (k.db.item_has_tag(id, "light") and not k.db.item_has_tag(id, "hearth"))


static func set_light(k: Node, args: Dictionary) -> Dictionary:
	var stage = k.interior_stage
	if not stage.is_active or stage.site_id != "home:player" or args.get("room") != stage.room_id:
		return {"ok": false, "reason": "wrong_location"}
	if not args.get("uid") is String or not args.get("on") is bool:
		return {"ok": false, "reason": "invalid_params"}
	var entry: Dictionary = stage.get_furniture_entry(args.uid)
	if not entry.has("world_pos") or not is_lamp(k, entry.id):
		return {"ok": false, "reason": "not_light"}
	var changed: bool = stage.is_furniture_light_on(args.uid) != args.on
	if changed:
		k.home.set_lamp_state(stage.room_id, args.uid, args.on)
		k.villagers.life.record(k, "light", ("打开" if args.on else "关掉") + k.db.get_item_name(entry.id), {"room":stage.room_id, "uid":args.uid, "on":args.on})
	return {"ok": true, "uid": args.uid, "is_on": args.on, "changed": changed}


static func decorate(k: Node, args: Dictionary, cid := "clover") -> Dictionary:
	const Yards = preload("res://scripts/isle/agents/isle_yard_actions.gd")
	if args.get("room") in ["yard:hero", "yard:partner"]:
		return Yards.apply(k, cid, [args])
	if cid == "starter_uchi":
		return Yards.upstairs(k, args)
	var stage = k.interior_stage
	if not stage.is_active or stage.site_id != "home:player" or stage.room_id != args.get("room"):
		return {"ok": false, "reason": "wrong_location"}
	if k._indoor_seated or k.player_actor.is_seated_or_seating() or k.player_actor.is_getting_up():
		return {"ok": false, "reason": "occupied"}
	var kind = args.get("kind")
	if kind not in ["place", "move", "stow"]:
		return {"ok": false, "reason": "invalid_params"}
	var op := {"kind": kind, "room_id": stage.room_id}
	if kind != "stow":
		for key in ["x2", "z2", "rot"]:
			var value = args.get(key, 0 if key == "rot" else null)
			if not k.resident_gateway._is_int_like(value) or absf(value) > 512:
				return {"ok": false, "reason": "invalid_params"}
			op[key] = int(value)
		if op.rot not in [0, 45, 90, 135, 180, 225, 270, 315]:
			return {"ok": false, "reason": "invalid_rot"}
	var id: String
	var room_items_live: Array = stage.get_room_items()
	op["occupied_uids"] = k._sync_runtime_occupied_uids_for_room(stage.room_id)
	if kind == "place":
		op.source = args.get("source", "pocket")
		if op.source not in ["pocket", "storage"]:
			return {"ok": false, "reason": "invalid_source"}
		var item := _source(k, args, op.source == "storage")
		if item.is_empty():
			return {"ok": false, "reason": "item_changed"}
		id = item.id
		op.source_idx = int(args.slot)
		if k.is_home_multiplayer() and k.home_visit != null and k.home_visit.ops.is_indoor_rect_in_use_for_host(stage.room_id, room_items_live, id, int(op.x2), int(op.z2), int(op.rot), ""):
			return {"ok": false, "reason": "occupied"}
	else:
		var index := room_items_live.find_custom(func(item): return item.uid == args.get("uid"))
		if index < 0 or Life.protected(room_items_live[index]):
			return {"ok": false, "reason": "item_changed"}
		for gj in k.home.room_item_group_indices(room_items_live, index, k.db):
			if gj != index and Life.protected(room_items_live[gj]):
				return {"ok": false, "reason": "protected_surface"}
		if k.is_home_multiplayer() and k.home_visit != null:
			if k.home_visit.ops.is_indoor_group_in_use_for_host(stage.room_id, room_items_live, index):
				return {"ok": false, "reason": "occupied"}
			if kind == "move" and k.home_visit.ops.is_indoor_rect_in_use_for_host(stage.room_id, room_items_live, String(room_items_live[index].id), int(op.x2), int(op.z2), int(op.rot), String(room_items_live[index].uid)):
				return {"ok": false, "reason": "occupied"}
		op.uid = room_items_live[index].uid
		id = room_items_live[index].id
	var pos: Vector3 = k.player_actor.current_anchor_pos
	var result: Dictionary = k.home.apply_interior_op(op, k.pockets, k.db, k.IsleRoomLayoutScript.world_to_cell2(pos.x, pos.z), k.tile_map, k.nook_miles)
	if result.ok:
		if kind == "place" and k.has_method("sync_decor_placed_peak"):
			k.call("sync_decor_placed_peak")
		var label: String = {"place":"摆好", "move":"挪动", "stow":"收起"}[kind]
		k.villagers.life.record(k, "decorate", label + k.db.get_item_name(id), {"room": stage.room_id, "kind": kind, "item_id": id})
	return result.duplicate(true)
