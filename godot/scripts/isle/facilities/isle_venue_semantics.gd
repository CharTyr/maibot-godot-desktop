extends RefCounted
class_name IsleVenueSemantics
## Pure-data furniture-driven venue semantic analyzer & manager presence lamp evaluator (Phase 4).
## Buildings have no rigid job classes: actual placed furniture & tabletop items in `IsleHome.rooms`
## dynamically determine what activities a space supports. Occupied homes (`is_residential == true`)
## are strictly marked so future island visitors skip residential houses.

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")

const LAMP_PORCH_RADIUS_M: float = 4.2
const LAMP_PORCH_MAX_DY_M: float = 2.4

const CAPABILITY_ORDER: Array[String] = [
	"dining",
	"reading",
	"crafting",
	"cooking",
	"tabletop",
	"music",
	"boutique",
	"commerce",
]

# Explicit exact-ID allowlists paired with IsleContentDB tags (never substring-matched).
const BOOKSHELF_ITEM_IDS: Array[String] = [
	"furn_bookshelf",
]

const DINING_TABLE_ITEM_IDS: Array[String] = [
	"furn_dining_table",
	"furn_wooden_table",
	"furn_stone_table",
	"furn_coffee_table_set",
	"furn_kitchen_counter",
	"furn_kitchen_island_bar",
	"furn_cafe_curved_counter",
	"furn_open_market_stall",
	"furn_spooky_table",
	"furn_harvest_feast_table",
]

const DINING_SERVE_ITEM_IDS: Array[String] = [
	"furn_tea_set",
	"furn_bakery_display_case",
	"furn_siphon_brewer",
	"furn_cafe_siphon_rig",
	"furn_cafe_vintage_grinder",
	"furn_bone_china_cup",
	"furn_coffee_beans",
	"furn_hutch_china_cabinet",
	"furn_picnic_basket",
	"furn_spring_dumpling_platter",
	"furn_harvest_casserole",
	"furn_nye_noodles",
]

const WORKBENCH_ITEM_IDS: Array[String] = [
	"furn_diy_workbench",
]

const COOKING_ITEM_IDS: Array[String] = [
	"furn_kitchen_stove",
	"furn_brick_oven",
]

const MUSIC_ITEM_IDS: Array[String] = [
	"furn_piano_upright",
	"furn_record_player",
	"camp_radio",
	"toy_winter_music_box",
]

const BOUTIQUE_ITEM_IDS: Array[String] = [
	"furn_wardrobe",
	"furn_vanity_mirror_desk",
	"furn_mermaid_vanity",
	"furn_bakery_display_case",
	"furn_gallery_plinth",
	"furn_open_market_stall",
	"furn_kitchen_counter",
	"furn_hutch_china_cabinet",
]

const TABLETOP_ITEM_IDS: Array[String] = [
	"furn_tabletop_box",
	"item_tabletop_box",
]


static func _get_home_rooms(home: Variant) -> Dictionary:
	if home == null:
		return {}
	if home is Dictionary:
		var r_v: Variant = (home as Dictionary).get("rooms", {})
		return r_v as Dictionary if (r_v is Dictionary) else {}
	if home is Object:
		var r_obj: Variant = (home as Object).get("rooms")
		return r_obj as Dictionary if (r_obj is Dictionary) else {}
	return {}


static func _get_item_def(db: Variant, iid: String) -> Dictionary:
	if db == null or iid.is_empty():
		return {}
	if db is Object and (db as Object).has_method("get_item"):
		var d_v: Variant = (db as Object).call("get_item", iid)
		if d_v is Dictionary:
			return d_v as Dictionary
	return {}


static func _make_anchor(room_id: String, it: Dictionary, iid: String) -> Dictionary:
	return {
		"room_id": room_id,
		"uid": String(it.get("uid", "")),
		"id": iid,
		"x2": int(it.get("x2", 0)),
		"z2": int(it.get("z2", 0)),
	}


static func inspect_home(
	home: Variant,
	db: Variant,
	residents_store: Variant = null,
	home_id: String = "",
	tile_map: Variant = null
) -> Dictionary:
	var clean_hid := home_id.strip_edges()
	var resident_ids: Array[String] = []
	var is_residential := false
	if residents_store != null and not clean_hid.is_empty() and residents_store is Object:
		var rs_obj := residents_store as Object
		if rs_obj.has_method("list_resident_ids") and rs_obj.has_method("get_home_id"):
			var r_list_v: Variant = rs_obj.call("list_resident_ids")
			if r_list_v is Array:
				for cid_v in (r_list_v as Array):
					var cid := String(cid_v).strip_edges()
					if cid.is_empty():
						continue
					if String(rs_obj.call("get_home_id", cid)).strip_edges() == clean_hid:
						resident_ids.append(cid)
			is_residential = not resident_ids.is_empty()

	var rooms := _get_home_rooms(home)
	var room_keys: Array[String] = []
	for rk in rooms.keys():
		room_keys.append(String(rk))
	room_keys.sort()

	var seat_anchors: Array[Dictionary] = []
	var table_anchors: Array[Dictionary] = []
	var serve_anchors: Array[Dictionary] = []
	var bookshelf_anchors: Array[Dictionary] = []
	var crafting_anchors: Array[Dictionary] = []
	var cooking_anchors: Array[Dictionary] = []
	var tabletop_anchors: Array[Dictionary] = []
	var music_anchors: Array[Dictionary] = []
	var boutique_anchors: Array[Dictionary] = []
	var commerce_anchors: Array[Dictionary] = []

	var total_items := 0
	for rid in room_keys:
		var rd_v: Variant = rooms.get(rid, null)
		if not (rd_v is Dictionary):
			continue
		var items_v: Variant = (rd_v as Dictionary).get("items", [])
		if not (items_v is Array):
			continue
		for it_v in (items_v as Array):
			if not (it_v is Dictionary):
				continue
			var it := it_v as Dictionary
			var iid := String(it.get("id", "")).strip_edges()
			if iid.is_empty():
				continue
			total_items += 1
			var def := _get_item_def(db, iid)
			var tags: Array = def.get("tags", []) as Array if (def.get("tags") is Array) else []
			var cat := String(def.get("category", ""))
			var meta: Dictionary = it.get("meta", {}) as Dictionary if (it.get("meta") is Dictionary) else {}
			var anchor := _make_anchor(rid, it, iid)

			if tags.has("seat") or tags.has("chair"):
				seat_anchors.append(anchor)

			if tags.has("table") or tags.has("counter") or (iid in DINING_TABLE_ITEM_IDS):
				table_anchors.append(anchor)

			if (
				tags.has("dish")
				or tags.has("edible")
				or tags.has("floral_tea")
				or tags.has("coffee_cup")
				or tags.has("cafe_reward")
				or cat == "food"
				or (iid in DINING_SERVE_ITEM_IDS)
			):
				serve_anchors.append(anchor)

			if (iid in BOOKSHELF_ITEM_IDS) or tags.has("bookshelf"):
				bookshelf_anchors.append(anchor)

			if tags.has("workbench") or (iid in WORKBENCH_ITEM_IDS):
				crafting_anchors.append(anchor)

			if tags.has("cooking") or (iid in COOKING_ITEM_IDS):
				cooking_anchors.append(anchor)

			var tt_box_id := String(meta.get("tabletop_box_id", "")).strip_edges()
			if (
				not tt_box_id.is_empty()
				or tags.has("tabletop")
				or tags.has("tabletop_box")
				or (iid in TABLETOP_ITEM_IDS)
			):
				tabletop_anchors.append(anchor)

			if (
				tags.has("music")
				or tags.has("instrument")
				or tags.has("music_record")
				or (iid in MUSIC_ITEM_IDS)
			):
				music_anchors.append(anchor)

			if (
				tags.has("wardrobe")
				or tags.has("vanity")
				or tags.has("exhibition")
				or tags.has("counter")
				or (iid in BOUTIQUE_ITEM_IDS)
			):
				boutique_anchors.append(anchor)

			var sale_v: Variant = meta.get("sale", null)
			var has_sale_meta := (sale_v is Dictionary) and int((sale_v as Dictionary).get("price", 0)) > 0
			var for_sale := bool(meta.get("for_sale", false))
			var sale_price := int(meta.get("sale_price", 0))
			if has_sale_meta:
				var sd := sale_v as Dictionary
				var sp := int(sd.get("price", 0))
				var comm_anchor := anchor.duplicate()
				comm_anchor["for_sale"] = true
				comm_anchor["sale_price"] = sp
				comm_anchor["price"] = sp
				comm_anchor["mode"] = String(sd.get("mode", "consumable"))
				comm_anchor["pinned"] = bool(sd.get("pinned", false))
				comm_anchor["seller_cid"] = String(sd.get("seller_cid", ""))
				commerce_anchors.append(comm_anchor)
			elif for_sale or sale_price > 0:
				var comm_anchor := anchor.duplicate()
				comm_anchor["for_sale"] = for_sale
				comm_anchor["sale_price"] = sale_price
				comm_anchor["price"] = sale_price
				commerce_anchors.append(comm_anchor)

	if tile_map != null and not clean_hid.is_empty():
		var lm_v: Variant = (tile_map as Dictionary).get("landmarks", null) if (tile_map is Dictionary) else ((tile_map as Object).get("landmarks") if (tile_map is Object) else null)
		if lm_v is Dictionary:
			var comm_v: Variant = (lm_v as Dictionary).get("commerce_v1", null)
			if comm_v is Dictionary:
				var pins_v: Variant = (comm_v as Dictionary).get("sold_out_pins", null)
				if pins_v is Array:
					for pin_v in (pins_v as Array):
						if not (pin_v is Dictionary):
							continue
						var pd := pin_v as Dictionary
						if String(pd.get("scope", "")) != "indoor":
							continue
						if String(pd.get("home_id", "")).strip_edges() != clean_hid:
							continue
						var pin_price := int(pd.get("price", 0))
						if pin_price <= 0:
							continue
						commerce_anchors.append({
							"room_id": String(pd.get("room_id", "main")),
							"uid": String(pd.get("host_uid", "")),
							"id": String(pd.get("item_id", "")),
							"x2": int(pd.get("x2", 0)),
							"z2": int(pd.get("z2", 0)),
							"for_sale": true,
							"sale_price": pin_price,
							"price": pin_price,
							"mode": "consumable",
							"pinned": true,
							"sold_out_pin": true,
							"pin_id": String(pd.get("pin_id", "")),
						})

	var has_seat := not seat_anchors.is_empty()
	var has_dining := (not table_anchors.is_empty() and has_seat) or (not serve_anchors.is_empty())
	var has_reading := (not bookshelf_anchors.is_empty()) and has_seat
	var has_crafting := not crafting_anchors.is_empty()
	var has_cooking := not cooking_anchors.is_empty()
	var has_tabletop := not tabletop_anchors.is_empty()
	var has_music := not music_anchors.is_empty()
	var has_boutique := not boutique_anchors.is_empty()
	var has_commerce := not commerce_anchors.is_empty()

	var dining_anchors: Array[Dictionary] = []
	if has_dining:
		dining_anchors.append_array(table_anchors)
		dining_anchors.append_array(serve_anchors)

	var cap_flags := {
		"dining": has_dining,
		"reading": has_reading,
		"crafting": has_crafting,
		"cooking": has_cooking,
		"tabletop": has_tabletop,
		"music": has_music,
		"boutique": has_boutique,
		"commerce": has_commerce,
	}
	var capabilities: Array[String] = []
	for cap_name in CAPABILITY_ORDER:
		if bool(cap_flags.get(cap_name, false)):
			capabilities.append(cap_name)

	var anchors := {
		"seats": seat_anchors,
		"dining": dining_anchors,
		"reading": bookshelf_anchors if has_reading else ([] as Array[Dictionary]),
		"crafting": crafting_anchors,
		"cooking": cooking_anchors,
		"tabletop": tabletop_anchors,
		"music": music_anchors,
		"boutique": boutique_anchors,
		"commerce": commerce_anchors,
	}

	return {
		"home_id": clean_hid,
		"is_residential": is_residential,
		"resident_ids": resident_ids,
		"capabilities": capabilities,
		"anchors": anchors,
		"seat_count": seat_anchors.size(),
		"item_count": total_items,
		"rooms_scanned": room_keys,
	}


static func is_venue_lamp_lit(
	home_id: String,
	homes_store: Variant,
	indoor_world: Variant,
	tile_map: Variant = null,
	get_actor_pos_fn: Callable = Callable()
) -> bool:
	var clean_hid := home_id.strip_edges()
	if clean_hid.is_empty() or homes_store == null or not (homes_store is Object):
		return false
	var hs_obj := homes_store as Object
	if not hs_obj.has_method("get_home_venue"):
		return false
	var venue_v: Variant = hs_obj.call("get_home_venue", clean_hid)
	if not (venue_v is Dictionary):
		return false
	var manager_cid := String((venue_v as Dictionary).get("manager_cid", "")).strip_edges()
	if manager_cid.is_empty():
		return false

	# 1. Manager is indoors inside ANY room of this venue building.
	if indoor_world != null and indoor_world is Object:
		var iw_obj := indoor_world as Object
		if iw_obj.has_method("is_in_home") and bool(iw_obj.call("is_in_home", manager_cid, clean_hid)):
			return true
		# If manager is indoors in a DIFFERENT building, they are not standing at this porch.
		if iw_obj.has_method("is_indoors") and bool(iw_obj.call("is_indoors", manager_cid)):
			return false

	# 2. Manager is outdoors near the south front porch doorway (<= 4.2m).
	if tile_map != null and get_actor_pos_fn.is_valid() and hs_obj.has_method("get_home_door_cell"):
		var door_cell_v: Variant = hs_obj.call("get_home_door_cell", clean_hid, tile_map)
		if door_cell_v is Vector2i:
			var door_cell := door_cell_v as Vector2i
			if door_cell.x >= 0 and door_cell.y >= 0:
				var door_pos := Vector3.ZERO
				if tile_map is Object and (tile_map as Object).has_method("cell_center_world"):
					var dp_v: Variant = (tile_map as Object).call("cell_center_world", door_cell.x, door_cell.y)
					if dp_v is Vector3:
						door_pos = dp_v as Vector3
					else:
						var xz0 := IsleTileMapScript.cell_center_xz(door_cell.x, door_cell.y)
						door_pos = Vector3(xz0.x, 0.0, xz0.y)
				else:
					var xz1 := IsleTileMapScript.cell_center_xz(door_cell.x, door_cell.y)
					door_pos = Vector3(xz1.x, 0.0, xz1.y)
				var actor_pos_v: Variant = get_actor_pos_fn.call(manager_cid)
				if actor_pos_v is Vector3:
					var ap := actor_pos_v as Vector3
					if is_finite(ap.x) and is_finite(ap.y) and is_finite(ap.z):
						var xz_dist := Vector2(ap.x - door_pos.x, ap.z - door_pos.z).length()
						if xz_dist <= LAMP_PORCH_RADIUS_M and absf(ap.y - door_pos.y) <= LAMP_PORCH_MAX_DY_M:
							return true
				elif actor_pos_v is Vector2:
					var ap2 := actor_pos_v as Vector2
					if is_finite(ap2.x) and is_finite(ap2.y):
						if ap2.distance_to(Vector2(door_pos.x, door_pos.z)) <= LAMP_PORCH_RADIUS_M:
							return true
	return false
