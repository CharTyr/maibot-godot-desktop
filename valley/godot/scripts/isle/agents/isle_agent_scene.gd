extends RefCounted
## Project only the bound resident's facts. Observing must not advance time or consume RNG.
const Living = preload("res://scripts/isle/agents/isle_agent_living.gd")
const Layout = preload("res://scripts/isle/world/isle_room_layout.gd")
const Navigation = preload("res://scripts/isle/agents/isle_agent_navigation.gd")
const Life = preload("res://scripts/isle/social/isle_daily_life.gd")
const Shop = preload("res://scripts/isle/facilities/isle_shop.gd")


const VIEW_HEIGHT := 7.5 * Navigation.Map.TILE_SIZE_M
const FIXTURES := {"counter":"收银台", "tailor":"服装柜台", "hats":"帽子展台", "tools":"工具柜",
	"garden":"花种柜", "crops":"种子柜", "seed_trays":"育苗台", "flowers":"花苗台", "tools_table":"工具展台"}


static func label(k: Node, item: Dictionary) -> String:
	return FIXTURES.get(item.get("fixture", ""), k.db.get_item_name(item.id))


static func _footprint(k: Node, item: Dictionary) -> Array:
	var fp := Layout.get_item_footprint(item.id, k.db, int(item.get("rot", 0)))
	return [fp.x, fp.y]


static func _layout(k: Node, stage) -> Dictionary:
	var pos: Vector3 = k.player_actor.current_anchor_pos
	var pc := Layout.world_to_cell2(pos.x, pos.z)
	var mask: Dictionary = stage.current_mask_info
	var rows := []
	for z in mask.h:
		var line := ""
		for x in mask.w:
			line += "." if mask.placeable_mask[z * mask.w + x] else "#"
		rows.append(line)
	var storage := []
	for slot in k.home.storage_items.size():
		var item: Dictionary = k.home.storage_items[slot]
		if not Life.protected(item) and k.home._is_decoratable_item(item.id, k.db):
			storage.append({"slot": slot, "item": item.duplicate(true), "name": k.db.get_item_name(item.id), "size": _footprint(k, item)})
	return {"cell_m": Layout.CELL_M, "origin": [mask.ox, mask.oz], "floor": rows, "self": [pc.x, pc.y], "storage": storage,
		"legend": "右为正 x2，下为正 z2。家具坐标取左上角。点是地面，# 留空，另避开人物和现有家具。"}


static func _resident_name(k: Node, cid: String) -> String:
	if k.has_method("get_resident_display_name"):
		return String(k.call("get_resident_display_name", cid))
	return k.onboarding.player_name if cid == "clover" else k.db.get_npc_name(cid)


static func snapshot(k: Node, cid: String, weather: Dictionary, dt: Dictionary) -> Dictionary:
	var life = k.villagers.life
	var hero: bool = cid == "clover"
	var is_manager: bool = bool(k.call("is_shop_manager", cid)) if k.has_method("is_shop_manager") else (cid == "starter_uchi")
	var on_harbor_global: bool = k.has_method("is_on_harbor") and bool(k.call("is_on_harbor"))
	var hero_on_harbor: bool = hero and on_harbor_global
	var eff_dt: Dictionary = dt
	var eff_weather: Dictionary = weather
	if hero_on_harbor and k.get("harbor_excursion") != null:
		eff_dt = k.harbor_excursion.get_harbor_datetime()
		eff_weather = k.harbor_excursion.sample_harbor_weather()
	var w_is_precip: bool = bool(eff_weather.get("is_precipitating_now", eff_weather.get("is_precipitating", false)))
	var w_precip_s: String = String(eff_weather.get("precipitation", ""))
	var w_sky_s: String = String(eff_weather.get("sky", "clear"))
	var scene := {
		"time": "%02d/%02d %02d:%02d" % [int(eff_dt.get("month", 1)), int(eff_dt.get("day", 1)), int(eff_dt.get("hour", 10)), int(eff_dt.get("minute", 0))],
		"weather": w_precip_s if (w_is_precip and not w_precip_s.is_empty()) else w_sky_s,
		"people": [], "furniture": [],
	}
	scene.can_talk = Living.can_talk(k, cid)
	scene.conversation = []
	for entry in life.recent(cid):
		if entry.kind == "talk":
			scene.conversation.push_front({"turn_id": entry.id, "stamp": entry.stamp}.merged(entry.details))
			if scene.conversation.size() >= 6:
				break
	var stage = k.interior_stage
	var inside: bool = stage != null and stage.is_active
	var on_tour_global: bool = k.get("mystery_tour") != null and bool(k.mystery_tour.is_active)
	var partner_in_cabin: bool = is_manager and (not on_tour_global) and k.autonomy != null and k.autonomy.is_partner_in_cabin(cid)
	var partner_visiting_home: bool = is_manager and (not on_tour_global) and k.autonomy != null and k.autonomy.has_method("is_partner_visiting_home") and bool(k.autonomy.call("is_partner_visiting_home", cid))
	var partner_room: String = k.autonomy.get_partner_cabin_room(cid) if partner_in_cabin else ""
	var npc_self = k.world_props.get_npc_actor(cid) if ((not hero) and k.world_props != null and not on_harbor_global) else null
	var self_actor = k.player_actor if hero else npc_self
	scene.site = "harbor" if hero_on_harbor else ("mystery_tour" if (on_tour_global and self_actor != null) else ("outdoors" if self_actor != null else "unknown"))
	if hero and inside:
		scene.site = stage.site_id
		scene.room = stage.room_id
		if stage.site_id == "home:player":
			scene.layout = _layout(k, stage)
		if stage.site_id == k.Cabin.SITE:
			scene.rooms = k.Cabin.TITLES
			scene.offers = []
			for id in k.villagers.cabin.stock:
				if k.villagers.cabin.sales_room(id) == stage.room_id:
					scene.offers.append({"item_id": id, "stock_id": k.villagers.cabin.stock[id], "name": k.db.get_item_name(id),
						"price": k.db.get_item(id).buy_price, "department": k.villagers.cabin.supply[id]})
		for other in stage._indoor_npc_actors:
			var actor = stage._indoor_npc_actors[other]
			if is_instance_valid(actor) and actor.is_visible_in_tree():
				var distance: float = actor.position.distance_to(self_actor.position)
				scene.people.append({"char_id": other, "name": _resident_name(k, other), "distance_m": snappedf(distance, 0.1)})
		for item in stage.get_room_items():
			var entry: Dictionary = stage.get_furniture_entry(item.uid)
			if not entry.has("world_pos"):
				continue
			var distance: float = entry.world_pos.distance_to(self_actor.current_anchor_pos)
			var obj := _furniture(k, item, stage.room_id if stage.site_id == "home:player" else "")
			if stage.site_id == k.Cabin.SITE:
				if k.villagers.cabin.stock.get(item.id) == item.uid:
					obj.actions.append("buy_display")
					obj.stock_id = item.uid
					obj.price = k.db.get_item(item.id).buy_price
				elif item.has("department"):
					obj.department = item.department
					obj.actions.append("shop")
				elif item.uid == "counter":
					obj.actions.append("sell_pocket")
			obj["distance_m"] = snappedf(distance, 0.1)
			scene.furniture.append(obj)
		scene.furniture.sort_custom(func(a, b): return a.distance_m < b.distance_m)
	elif partner_visiting_home:
		scene.site = "home:player"
		scene.room = "main"
		if k.get("hero_life") != null:
			var hc_s: Vector2i = Navigation._resident_here_cell(k, cid)
			scene.cell = [hc_s.x, hc_s.y]
			scene.map = Navigation.describe(k, hc_s)
		if inside and stage.site_id == "home:player" and stage.room_id == "main":
			var in_vis = stage._indoor_npc_actors.get(cid, null)
			var ref_v: Vector3 = in_vis.position if is_instance_valid(in_vis) else Vector3.ZERO
			if is_instance_valid(k.player_actor) and k.player_actor.is_visible_in_tree():
				var p_dist_v: float = k.player_actor.position.distance_to(ref_v) if is_instance_valid(in_vis) else 0.0
				scene.people.append({"char_id": "clover", "name": k.onboarding.player_name, "distance_m": snappedf(p_dist_v, 0.1)})
	elif partner_in_cabin:
		scene.site = k.Cabin.SITE
		scene.room = partner_room
		var porch_c: Vector2i = k.autonomy.resolve_cabin_porch_cell(k.villagers, k.tile_map, k.tile_nav, cid)
		if porch_c.x >= 0:
			scene.cell = [porch_c.x, porch_c.y]
			if not k.mystery_tour.is_active:
				scene.map = Navigation.describe(k, porch_c)
		if inside and stage.site_id == k.Cabin.SITE and stage.room_id == partner_room:
			var indoor_self = stage._indoor_npc_actors.get(cid, null)
			var ref_pos: Vector3 = indoor_self.position if is_instance_valid(indoor_self) else Vector3.ZERO
			if is_instance_valid(k.player_actor) and k.player_actor.is_visible_in_tree():
				var p_dist: float = k.player_actor.position.distance_to(ref_pos) if is_instance_valid(indoor_self) else 0.0
				scene.people.append({"char_id": "clover", "name": k.onboarding.player_name, "distance_m": snappedf(p_dist, 0.1)})
			for other_in in stage._indoor_npc_actors:
				if other_in == cid:
					continue
				var in_act = stage._indoor_npc_actors[other_in]
				if is_instance_valid(in_act) and in_act.is_visible_in_tree():
					var o_dist: float = in_act.position.distance_to(ref_pos) if is_instance_valid(indoor_self) else 0.0
					scene.people.append({"char_id": other_in, "name": _resident_name(k, other_in), "distance_m": snappedf(o_dist, 0.1)})
	elif self_actor != null:
		var active_tm = k._active_outdoor_map_for(cid) if k.has_method("_active_outdoor_map_for") else ((k._active_outdoor_map() if k.has_method("_active_outdoor_map") else k.tile_map) if hero_on_harbor else k.tile_map)
		if active_tm == null:
			active_tm = k.tile_map
		var cell: Vector2i = active_tm.world_to_cell(self_actor.position.x, self_actor.position.z)
		scene.cell = [cell.x, cell.y]
		if not hero_on_harbor:
			scene.map = Navigation.describe(k, cell)
		if k.world_props != null:
			var outdoor_ids: Array = []
			if k.has_method("list_resident_ids"):
				for rid in k.call("list_resident_ids"):
					var rs := String(rid)
					if rs == "clover" and inside:
						continue
					if not outdoor_ids.has(rs):
						outdoor_ids.append(rs)
			for npc_k in k.world_props._npc_actors.keys():
				var ns := String(npc_k)
				if not outdoor_ids.has(ns):
					outdoor_ids.append(ns)
			if not inside and not outdoor_ids.has("clover"):
				outdoor_ids.append("clover")
			for other in outdoor_ids:
				var actor = k.player_actor if other == "clover" else k.world_props.get_npc_actor(other)
				if other == cid or not is_instance_valid(actor) or not actor.is_visible_in_tree():
					continue
				var distance: float = actor.position.distance_to(self_actor.position)
				if distance <= VIEW_HEIGHT * 1.6:
					scene.people.append({"char_id": other, "name": _resident_name(k, other), "distance_m": snappedf(distance, 0.1)})
	if not hero:
		if is_manager:
			scene.in_cabin = partner_in_cabin
			scene.cabin_pending = bool(k.villagers.get("cabin_pending"))
			if scene.in_cabin:
				scene.site = k.Cabin.SITE
				scene.room = partner_room
		scene.activity = k.autonomy.get_activity_label(cid) if (k.autonomy != null and k.autonomy.plans.has(cid)) else ""
		return scene
	var design_summaries := []
	if k.get("designs") != null:
		for ds in k.designs.slots:
			design_summaries.append({"id": String(ds.get("id", "")), "name": String(ds.get("name", "")), "kind": String(ds.get("kind", "s16"))})
	scene.wardrobe = {
		"equipped": k.closet.equipped.duplicate(),
		"dyes": k.closet.equipped_variant.duplicate(),
		"worn_design": k.closet.worn_design.duplicate(),
		"designs": design_summaries,
		"owned": [],
	}
	for id in k.closet.owned:
		scene.wardrobe.owned.append({"garment_id": id, "part": Living.Closet.slot_for_garment(id), "dyes": k.closet.owned[id].duplicate(),
			"name": k.db.get_item_name(id) if k.db.has_item(id) else id})
	scene.home_rooms = k.home.get_unlocked_rooms()
	scene.home_connections = k.home.get_room_connections()
	scene.body = {
		"hunger": "很饿" if life.fullness <= 15 else ("饿了" if life.fullness <= Life.HUNGRY else ("很饱" if life.fullness >= 90 else "不饿")),
		"energy": "累了" if life.energy <= Life.TIRED else ("有些疲惫" if life.energy < 55 else "精力充足"),
		"mode": life.mode,
	}
	if not life.bed.is_empty():
		scene.body.bed = life.bed.duplicate()
	scene.activity = k.hero_life.status()
	scene.moving = k.player_controller.is_moving()
	scene.seated = k.player_actor.is_seated_or_seating()
	scene.inventory = []
	for slot in k.pockets.capacity:
		var item: Dictionary = k.pockets.get_slot(slot)
		if item.is_empty():
			continue
		var actions := []
		var is_prot := Life.protected(item)
		var meta_d: Dictionary = item.get("meta", {}) if item.get("meta") is Dictionary else {}
		var fresh_ok := true
		var fresh_s := -1
		if meta_d.get("fresh_u") is Array and not (meta_d["fresh_u"] as Array).is_empty():
			fresh_s = int((meta_d["fresh_u"] as Array)[0])
			fresh_ok = fresh_s > 0
		if not is_prot and slot != k.pockets.equipped_slot:
			if item.id in Living.Closet.WETSUIT_IDS or not String(k.db.get_item(item.id).get("wearable_slot", "")).is_empty():
				actions.append("wear")
			if k.home._is_decoratable_item(item.id, k.db):
				actions.append("place")
			if inside and stage.site_id == k.Cabin.SITE and stage.room_id == "main" and Shop.quote_single_unit_sell(item, k.db, k.onboarding.native_fruit) > 0:
				actions.append("sell_pocket")
			if String(item.id) != "spoiled_food" and fresh_ok and k.db.get_edible_stamina(item.id) > 0 and int(k.db.get_item(item.id).get("max_sips", 0)) <= 1 and life.fullness < 100:
				actions.append("eat_meal")
		var entry_d := {"slot": slot, "item": item.duplicate(true), "name": k.db.get_item_name(item.id), "locked": is_prot, "actions": actions}
		if fresh_s >= 0:
			entry_d["freshness_s"] = fresh_s
		scene.inventory.append(entry_d)
		if "place" in actions:
			scene.inventory.back().size = _footprint(k, item)
	if k.onboarding.player_tent_cell.x >= 0 and (not inside or stage.site_id == k.Cabin.SITE):
		scene.home = []
		for room in scene.home_rooms:
			for item in k.home.rooms[room].items:
				scene.home.append(_furniture(k, item, room))
	return scene


static func _furniture(k: Node, item: Dictionary, room: String) -> Dictionary:
	var actions := []
	if not room.is_empty():
		if k.db.item_has_tag(item.id, "seat"):
			actions.append("sit")
		if item.id == "furn_bookshelf" or k.db.item_has_tag(item.id, "seat"):
			actions.append("read")
	var data := {"uid": item.uid, "id": item.id, "name": label(k, item), "actions": actions}
	if not room.is_empty():
		data.room = room
		if k.db.item_has_tag(item.id, "bed"):
			actions.append_array(["rest", "sleep"])
		if Living.is_lamp(k, item.id):
			actions.append("set_light")
			data.is_on = k.home.get_lamp_state(room, item.uid)
		data.merge({"x2": item.x2, "z2": item.z2, "rot": item.get("rot", 0), "size": _footprint(k, item)})
	return data
