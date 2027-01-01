extends RefCounted
const Cabin = preload("res://scripts/isle/facilities/isle_cabin.gd")
const Closet = preload("res://scripts/isle/player/isle_closet.gd")
const Layout = preload("res://scripts/isle/world/isle_room_layout.gd")
const Wallet = preload("res://scripts/isle/player/isle_wallet.gd")
const Shop = preload("res://scripts/isle/facilities/isle_shop.gd")
const Forge = preload("res://scripts/isle/world/isle_item_model_forge.gd")
const Pockets = preload("res://scripts/isle/player/isle_pockets.gd")

const SLOT_LABELS_ZH := {
	"outfit": "上装",
	"bottom": "下装",
	"shoes": "鞋履",
	"hat": "帽饰",
	"back": "背饰",
	"glasses": "镜饰",
	"clip": "发饰",
}


static func _wearable_slot_badge(id: String) -> String:
	if id in Closet.WETSUIT_IDS:
		return "潜水"
	if id in Closet.FULL_DRESS_IDS:
		return "连衣"
	var sl := Closet.slot_for_garment(id)
	return String(SLOT_LABELS_ZH.get(sl, "服饰"))


static func _recolor_live_display(k: Node, uid: String, iid: String, dye: int) -> void:
	var stg_f: Variant = k.get("_interior_stage") if k != null else null
	if stg_f == null or not bool(stg_f.get("is_active")) or uid.is_empty():
		return
	if stg_f.has_method("get_furniture_node"):
		var fnode := stg_f.call("get_furniture_node", uid) as Node3D
		if fnode != null:
			Forge.recolor_shop_fixture(fnode, iid, dye)

static var _try_on_cache: Dictionary = {} # "sig|id|pose" -> ImageTexture
static var _maker_instance: Variant = null


static func _get_maker() -> Variant:
	if _maker_instance == null:
		_maker_instance = Closet.Maker.new()
	return _maker_instance


static func clear_cache() -> void:
	_try_on_cache.clear()


static func _recipe_sig(k: Node, cid: String = "") -> String:
	var key := _active_shopper_cid(k, cid)
	var base: Dictionary = k._get_player_base_recipe() if key == "clover" else (k.call("get_resident_recipe", key) as Dictionary if k.has_method("get_resident_recipe") else {})
	if base.is_empty():
		base = k._get_player_base_recipe()
	var cl: Variant = k.call("get_resident_closet", key) if k.has_method("get_resident_closet") else k.closet
	if cl == null:
		cl = k.closet
	var des: Variant = k.call("get_main_module", "designs") if k.has_method("get_main_module") else k.designs
	if des == null:
		des = k.designs
	var parts: PackedStringArray = [
		key,
		JSON.stringify(base, "", true),
		JSON.stringify(cl.equipped, "", true),
		JSON.stringify(cl.equipped_variant, "", true),
		JSON.stringify(cl.worn_design, "", true),
	]
	if des != null and cl.worn_design is Dictionary and not (cl.worn_design as Dictionary).is_empty():
		var wkeys := (cl.worn_design as Dictionary).keys()
		wkeys.sort()
		for wk in wkeys:
			var did := String((cl.worn_design as Dictionary).get(wk, ""))
			if not did.is_empty() and des.has_method("get_design"):
				var dd: Dictionary = des.call("get_design", did) as Dictionary
				parts.append("%s:%s:%s" % [String(wk), did, String(dd.get("px", ""))])
	return "|".join(parts)


static func _cached_try_on_tex(k: Node, id: String, pose: int, dye: int = 0, cid: String = "") -> ImageTexture:
	var shop_cid := _active_shopper_cid(k, cid)
	var key := "%s|%s|%d|%d" % [_recipe_sig(k, shop_cid), id, dye, pose]
	if _try_on_cache.has(key):
		return _try_on_cache[key] as ImageTexture
	if _try_on_cache.size() >= 160:
		_try_on_cache.clear()
	var look := _try_on(k, id, dye, shop_cid)
	var maker: Variant = _get_maker()
	var tex := ImageTexture.create_from_image(maker.render(look, pose))
	_try_on_cache[key] = tex
	return tex


static func _default_shop_dye(k: Node, id: String, cid: String = "") -> int:
	var key := _active_shopper_cid(k, cid)
	var cl: Variant = k.call("get_resident_closet", key) if k.has_method("get_resident_closet") else k.closet
	if cl == null:
		cl = k.closet
	var legal := Cabin.legal_dyes_for_item(k.db, id)
	for dv in legal:
		if not cl.owns(id, dv):
			return dv
	return legal[0] if not legal.is_empty() else 0


static func open(k: Node) -> void:
	var away_main: bool = bool(k.call("is_away_from_main_island")) if k.has_method("is_away_from_main_island") else bool(k.mystery_tour.is_active)
	if k.is_interior_active() or (away_main and not k.is_visiting_home()):
		return
	if bool(k.villagers.get("cabin_pending")):
		if k.has_method("_open_partner_cabin_placement"):
			k.call("_open_partner_cabin_placement", false, false)
		return
	var house: Array = k.villagers.roster.starter_uchi.house_cell
	if house.size() < 2 or int(house[0]) < 0:
		return
	var bld: Dictionary = k.tile_map.get_placement_at(int(house[0]), int(house[1]))
	var bw := maxi(2, int(bld.get("w", 3)))
	var bh := maxi(2, int(bld.get("h", 3)))
	var porch: Vector3 = k._find_building_front_door_pos(k.tile_map, int(house[0]), int(house[1]), bw, bh)
	var door: Vector3 = k.tile_map.cell_center_world(int(house[0]) + int(bw / 2), int(house[1]) + bh - 1)
	if not k.player_controller.walk_and_interact(porch, door, {"kind": "cabin_enter"}, Vector3.ZERO, 0.55, true):
		k.ui_root.show_toast("暂时走不到搭档小屋")


static func enter(k: Node) -> void:
	var away_main: bool = bool(k.call("is_away_from_main_island")) if k.has_method("is_away_from_main_island") else bool(k.mystery_tour.is_active)
	if not k.villagers.manager_only or (away_main and not k.is_visiting_home()) or k.is_interior_active():
		return
	k._manage_cabin()
	k.ui_root.close_all_modals(true)
	k._deactivate_terraforming_helmet()
	if k.has_method("_cancel_active_player_cast_if_any"):
		k.call("_cancel_active_player_cast_if_any")
	if k.interior_stage.enter(Cabin.SITE).ok:
		if k.nook_miles != null and k.nook_miles.get_stat("cabin_visited") < 1 and k.session != null and not k.session.read_only and not k.session.commit_unknown_locked:
			k.session.commit_op("player", "visit_cabin", func() -> Dictionary:
				k.nook_miles.set_stat_max("cabin_visited", 1)
				return {"ok": true}
			)
		if k.has_method("play_actor_interaction"):
			k.play_actor_interaction(k.player_actor, "interact_touch")
		k._play_world_foley("door_step")
		k._apply_season_visuals()
		k._sync_player_handheld_prop()
		if k.has_method("_sync_cabin_indoor_partner"):
			k.call("_sync_cabin_indoor_partner")
		if k.has_method("_sync_resident_bindings_after_actor_change"):
			k.call("_sync_resident_bindings_after_actor_change", true)
		if k.ui_root != null:
			k.ui_root.pulse_room_reveal()


static func actions(room: String, item: Dictionary, name: String, stand: Vector3, face: Vector3) -> Array[Dictionary]:
	if item.uid == "counter":
		if room != "main":
			return []
		return [{"kind": "cabin_sell", "label": "出售物品", "icon": "coin", "immediate": true,
			"stand_pos": stand, "face_pos": face}]
	if bool(item.get("fitting_room", false)):
		return [{"kind": "cabin_fitting_room", "uid": String(item.uid), "label": "进入试衣间",
			"icon": "shirt", "stand_pos": stand, "face_pos": face}]
	if bool(item.get("decor", false)):
		return [{"kind": "indoor_furniture", "sub": "admire", "uid": String(item.uid), "item_id": String(item.id),
			"label": "查看", "icon": "sparkle", "stand_pos": stand, "face_pos": face}]
	if item.has("department"):
		return [{"kind": "cabin_cabinet", "immediate": true, "department": item.department,
			"label": Cabin.CABINETS[item.department], "icon": "shirt" if room == "clothes" else "shop",
			"stand_pos": stand, "face_pos": face}]
	var iid := String(item.id)
	if not Closet.slot_for_garment(iid).is_empty():
		return [
			{"kind": "cabin_buy", "uid": item.uid, "id": iid, "dye": 0, "wear_now": true, "label": "穿上买下 " + name,
				"immediate": true, "confirm_menu": true, "icon": "shirt", "stand_pos": stand, "face_pos": face},
			{"kind": "cabin_buy", "uid": item.uid, "id": iid, "dye": 0, "wear_now": false, "label": "收入衣柜",
				"immediate": true, "confirm_menu": true, "icon": "bag", "stand_pos": stand, "face_pos": face},
		]
	return [{"kind": "cabin_buy", "uid": item.uid, "id": iid, "label": "买下 " + name,
		"immediate": true, "confirm_menu": true,
		"icon": "shirt" if room == "clothes" else "shop", "stand_pos": stand, "face_pos": face}]


static func _try_on(k: Node, id: String, dye: int = 0, cid: String = "clover") -> Dictionary:
	var key := cid.strip_edges().to_lower()
	if key.is_empty():
		key = "clover"
	var src_cl: Variant = k.call("get_resident_closet", key) if k.has_method("get_resident_closet") else k.closet
	var base_rec: Dictionary = k._get_player_base_recipe() if key == "clover" else (k.call("get_resident_recipe", key) as Dictionary if k.has_method("get_resident_recipe") else {})
	if base_rec.is_empty():
		base_rec = k._get_player_base_recipe()
	var preview := Closet.new()
	if src_cl != null:
		preview.owned = src_cl.owned.duplicate(true)
		preview.equipped = src_cl.equipped.duplicate()
		preview.equipped_variant = src_cl.equipped_variant.duplicate()
		preview.worn_design = src_cl.worn_design.duplicate()
	preview.grant_garment(id, dye)
	preview.equip_garment_smart(Closet.slot_for_garment(id), id, dye)
	var des: Variant = k.call("get_main_module", "designs") if k.has_method("get_main_module") else k.designs
	if des == null:
		des = k.designs
	return preview.apply_to_recipe(base_rec, des)


static func _quote(k: Node, act: Dictionary, cid: String = "") -> Dictionary:
	var shop_cid := _active_shopper_cid(k, cid)
	var wl: Variant = k.call("get_resident_wallet", shop_cid) if k.has_method("get_resident_wallet") else k.wallet
	if wl == null:
		wl = k.wallet
	var cl: Variant = k.call("get_resident_closet", shop_cid) if k.has_method("get_resident_closet") else k.closet
	if cl == null:
		cl = k.closet
	var pk: Variant = k.call("get_resident_pockets", shop_cid) if k.has_method("get_resident_pockets") else k.pockets
	if pk == null:
		pk = k.pockets
	var iid := String(act.get("id", ""))
	var is_wearable := not Closet.slot_for_garment(iid).is_empty()
	var sel_dye := int(act.get("dye", 0))
	var price: int = int(k.db.get_item(iid).get("buy_price", 0))
	var left: int = int(wl.pocket_bells) + int(wl.abd_bells) - price
	var status := ""
	if k.villagers.cabin.stock.get(iid) != act.uid:
		status = "已售罄"
	elif is_wearable and cl.owns(iid, sel_dye):
		status = "已拥有"
	elif left < 0:
		status = "余额不足"
	elif not is_wearable and not pk.can_add(iid, 1, "", {"stock_id": act.uid}):
		status = "口袋满了"
	var balance := ("还差 " if left < 0 else "买后余 ") + Wallet.format_number(absi(left)) + " G"
	return {"price": Wallet.format_number(price) + " G", "balance": balance, "status": status}


static func ticket(k: Node, act: Dictionary, cid: String = "") -> Dictionary:
	var shop_cid := _active_shopper_cid(k, cid)
	var cl: Variant = k.call("get_resident_closet", shop_cid) if k.has_method("get_resident_closet") else k.closet
	if cl == null:
		cl = k.closet
	var iid := String(act.get("id", ""))
	var is_wearable := not Closet.slot_for_garment(iid).is_empty()
	if is_wearable and not act.has("dye_initialized"):
		act["dye"] = _default_shop_dye(k, iid, shop_cid)
		act["dye_initialized"] = true
	var data := _quote(k, act, shop_cid)
	data.name = k.db.get_item_name(iid)
	if k.villagers.cabin.last_shown.get(iid) == k.clock.high_water_day_key:
		data.name = "新到 · " + data.name
	if is_wearable:
		var cur_dye := int(act.get("dye", 0))
		var uid_s := String(act.get("uid", ""))
		var legal := Cabin.legal_dyes_for_item(k.db, iid)
		data.slot_badge = _wearable_slot_badge(iid)
		data.dyes = legal
		data.selected_dye = cur_dye
		data.owned_dyes = (cl.owned.get(iid, []) as Array).duplicate()
		data.views = []
		for pose in [0, 2, 3]:
			data.views.append(_cached_try_on_tex(k, iid, pose, cur_dye, shop_cid))
		_recolor_live_display(k, uid_s, iid, cur_dye)
		data.on_dye_select = func(new_dye: int) -> void:
			if k == null or k.ui_root == null or k.ui_root.context_menu == null:
				return
			_recolor_live_display(k, uid_s, iid, new_dye)
			var probe := {"id": iid, "uid": uid_s, "dye": new_dye}
			var q2 := _quote(k, probe, shop_cid)
			q2["selected_dye"] = new_dye
			q2["owned_dyes"] = (cl.owned.get(iid, []) as Array).duplicate()
			q2["views"] = [
				_cached_try_on_tex(k, iid, 0, new_dye, shop_cid),
				_cached_try_on_tex(k, iid, 2, new_dye, shop_cid),
				_cached_try_on_tex(k, iid, 3, new_dye, shop_cid),
			]
			k.ui_root.context_menu.update_quote(q2)
		data.on_open_fitting = func(picked_dye: int) -> void:
			if k != null:
				open_fitting_room(k, iid, picked_dye, shop_cid)
	elif k.db.item_has_tag(act.id, "music_record"):
		var sid := String(k.db.get_item(act.id).get("song_id", act.id.trim_prefix("music_")))
		var sdef: Dictionary = k.db.get_song_def(sid) as Dictionary
		var genre: String = String(sdef.get("genre", "黑胶唱片"))
		var bpm: int = int(sdef.get("bpm", 92))
		var owned: bool = (k.concert != null and bool(k.concert.jukebox_tracks.has(sid)))
		data.footprint = Layout.get_item_footprint(act.id, k.db)
		data.dimensions = "%s · %d BPM%s" % [genre, bpm, " · 已收录" if owned else ""]
	else:
		var fp := Layout.get_item_footprint(act.id, k.db)
		data.footprint = fp
		data.dimensions = "占地 %s × %s 米" % [str(fp.x * Layout.CELL_M).trim_suffix(".0"), str(fp.y * Layout.CELL_M).trim_suffix(".0")]
	return data


static func _cabinet_entries(k: Node, department: String, cid: String = "") -> Array[Dictionary]:
	var shop_cid := _active_shopper_cid(k, cid)
	var cl: Variant = k.call("get_resident_closet", shop_cid) if k.has_method("get_resident_closet") else k.closet
	if cl == null:
		cl = k.closet
	var stock: Dictionary = k.villagers.cabin.stock
	var entries: Array[Dictionary] = []
	var wearable := department in ["clothes", "accessories"]
	for id in k.villagers.cabin.rooms[department]:
		var entry := {
			"kind": "cabinet",
			"idx": -1,
			"id": id,
			"uid": stock.get(id, ""),
			"price": int(k.db.get_item(id).get("buy_price", 0)),
			"sold": not stock.has(id),
			"badge": "新到" if k.villagers.cabin.last_shown.get(id) == k.clock.high_water_day_key else "",
		}
		if wearable:
			var init_dye := _default_shop_dye(k, id, shop_cid)
			entry["wearable"] = true
			entry["dye"] = init_dye
			entry["dyes"] = Cabin.legal_dyes_for_item(k.db, id)
			entry["owned_dyes"] = (cl.owned.get(id, []) as Array).duplicate()
			entry["preview"] = _cached_try_on_tex(k, id, 0, init_dye, shop_cid)
			entry["views"] = [
				entry["preview"],
				_cached_try_on_tex(k, id, 2, init_dye, shop_cid),
				_cached_try_on_tex(k, id, 3, init_dye, shop_cid),
			]
			entry["on_recolor"] = func(en_ref: Dictionary, new_dye: int) -> void:
				var gid := String(en_ref.get("id", ""))
				en_ref["owned_dyes"] = (cl.owned.get(gid, []) as Array).duplicate()
				en_ref["preview"] = _cached_try_on_tex(k, gid, 0, new_dye, shop_cid)
				en_ref["views"] = [
					en_ref["preview"],
					_cached_try_on_tex(k, gid, 2, new_dye, shop_cid),
					_cached_try_on_tex(k, gid, 3, new_dye, shop_cid),
				]
		entries.append(entry)
	return entries


static func _project_cabinet_anchor_ui(k: Node, department: String) -> Vector2:
	var ui_sz: Vector2 = k.ui_root.ui_viewport_size if k.ui_root != null else Vector2(660.0, 414.0)
	var fallback := Vector2(ui_sz.x * 0.5, ui_sz.y * 0.52)
	var stg_p: Variant = k.get("_interior_stage")
	if stg_p == null or not is_instance_valid(stg_p) or not stg_p.has_method("get_room_items"):
		return fallback
	var game_c: Node = k.get("game") as Node
	if game_c == null:
		return fallback
	var cam: Camera3D = game_c.get("pixel_cam") as Camera3D
	if cam == null:
		return fallback
	for item_v in stg_p.get_room_items():
		if item_v is Dictionary and String((item_v as Dictionary).get("department", "")) == department:
			var wp: Vector3 = (item_v as Dictionary).get("world_pos", Vector3.ZERO) as Vector3
			var vp_pt := cam.unproject_position(wp + Vector3(0.0, 0.8, 0.0))
			if game_c.has_method("sub_vp_to_screen"):
				var scr_pt := game_c.call("sub_vp_to_screen", vp_pt) as Vector2
				if k.ui_root != null and k.ui_root.has_method("screen_to_ui"):
					return k.ui_root.call("screen_to_ui", scr_pt) as Vector2
			return fallback
	return fallback


static func _resolve_open_cid(k: Node, explicit_cid: String = "") -> String:
	## Used ONLY when OPENING a new UI surface to bind it to the currently controlled resident.
	var c := explicit_cid.strip_edges().to_lower()
	if not c.is_empty():
		return c
	if k != null:
		var ctl := String(k.get("controlled_cid")).strip_edges().to_lower()
		if not ctl.is_empty():
			return ctl
	return "clover"


static func _resolve_bound_cid(explicit_cid: String = "clover") -> String:
	## Used at MUTATION / CONFIRMATION sites: NEVER reads mutable global `controlled_cid`!
	var c := explicit_cid.strip_edges().to_lower()
	return c if not c.is_empty() else "clover"


static func _capture_control_seq(k: Node) -> int:
	if k != null and k.get("control_switch_seq") != null:
		return int(k.get("control_switch_seq"))
	return -1


static func open_cabinet(k: Node, department: String, actor_cid: String = "") -> void:
	if not k.is_interior_active() or k._interior_stage.site_id != Cabin.SITE or not Cabin.CABINETS.has(department):
		return
	var bound_cid := _resolve_open_cid(k, actor_cid)
	var bound_seq := _capture_control_seq(k)
	var wl: Variant = k.call("get_resident_wallet", bound_cid) if k.has_method("get_resident_wallet") else k.wallet
	var entries := _cabinet_entries(k, department, bound_cid)
	var anchor_ui := _project_cabinet_anchor_ui(k, department)
	var wallet_total: int = (int(wl.pocket_bells) + int(wl.abd_bells)) if wl != null else 0
	k.ui_root.open_cabin_shelf_tray(
		Cabin.CABINETS[department],
		department,
		entries,
		anchor_ui,
		wallet_total,
		func(entry: Dictionary) -> void:
			if not _resident_control_ok(k, bound_cid, bound_seq):
				return
			if not bool(entry.get("sold", false)):
				trade(k, entry, false, bound_cid, bound_seq),
		bound_cid,
		bound_seq
	)


static func _counter_data(k: Node, actor_cid: String = "") -> Dictionary:
	var cid := _resolve_open_cid(k, actor_cid)
	var pk: Variant = k.call("get_resident_pockets", cid) if k.has_method("get_resident_pockets") else k.pockets
	var wl: Variant = k.call("get_resident_wallet", cid) if k.has_method("get_resident_wallet") else k.wallet
	var visiting := k.has_method("is_visiting_home") and bool(k.is_visiting_home())
	var cabin: Cabin = k.villagers.cabin
	var sell_list: Array[Dictionary] = []
	if pk != null:
		var has_peek: bool = pk.has_method("peek_slot")
		for slot in pk.capacity:
			if slot == pk.equipped_slot:
				continue
			var item: Dictionary = (pk.call("peek_slot", slot) as Dictionary) if has_peek else pk.get_slot(slot)
			var unit_price := Cabin.sell_quote(k, item)
			if unit_price > 0 and String(item.get("id", "")) not in ["camp_tent_kit", "partner_cabin_kit"]:
				var q := maxi(1, int(item.get("qty", 1)))
				sell_list.append({
					"slot": slot,
					"item": item.duplicate(true),
					"id": item.id,
					"qty": q,
					"unit_price": unit_price,
					"price": unit_price * q,
					"locked": Pockets.is_slot_dict_locked(item),
				})
	var cat_list: Array[Dictionary] = []
	var led_list: Array[Dictionary] = []
	var wh_total := 0
	if not visiting:
		for id in cabin.known:
			var buy_p := int(k.db.get_item(id).get("buy_price", 0))
			if buy_p <= 0:
				continue
			cat_list.append({
				"id": id,
				"uid": cabin.catalog_uid(id),
				"catalog": true,
				"price": buy_p,
			})
		var wh_counts: Dictionary = {}
		for wh_id in cabin.warehouse.values():
			wh_counts[wh_id] = int(wh_counts.get(wh_id, 0)) + 1
			wh_total += 1
		for id in cabin.supply:
			var stored := int(wh_counts.get(id, 0))
			var incoming := int(cabin.quantities.get(id, 0))
			if stored + incoming > 0:
				led_list.append({
					"kind": "cabinet",
					"idx": -1,
					"id": id,
					"price": 0,
					"stored": stored,
					"incoming": incoming,
				})
	return {
		"bound_cid": cid,
		"bound_control_seq": _capture_control_seq(k),
		"visitor_only": visiting,
		"wallet_total": (int(wl.pocket_bells) + int(wl.abd_bells)) if wl != null else 0,
		"sell_entries": sell_list,
		"catalog_entries": cat_list,
		"ledger_entries": led_list,
		"stored_count": wh_total,
		"storage_capacity": Cabin.STORAGE_CAPACITY,
		"incoming_count": 0 if visiting else cabin.incoming_units(),
		"free_slots": 0 if visiting else cabin.boat_free(),
	}


static func _resident_control_ok(k: Node, bound_cid: String = "clover", bound_control_seq: int = -1) -> bool:
	## Verifies that the player STILL controls the exact resident bound when this UI panel/confirm opened,
	## AND that control has not switched away and switched back (bound_control_seq == control_switch_seq).
	## Delayed confirmation callbacks after switching/releasing control are strictly rejected!
	if k == null:
		return false
	var want := bound_cid.strip_edges().to_lower()
	if want.is_empty():
		want = "clover"
	var ctl := String(k.get("controlled_cid")).strip_edges().to_lower()
	var cur_seq := _capture_control_seq(k)
	if bound_control_seq >= 0 and cur_seq >= 0 and bound_control_seq != cur_seq:
		if k.get("ui_root") != null:
			k.ui_root.show_toast("操作已失效，请重新打开")
		ValleyPocketUiTheme.play_sfx("deny", k)
		return false
	if ctl == want:
		return true
	if want == "clover" and k.has_method("_require_hero_control"):
		return bool(k.call("_require_hero_control"))
	if k.get("ui_root") != null:
		k.ui_root.show_toast("请先切回操控对应居民")
	ValleyPocketUiTheme.play_sfx("deny", k)
	return false


static func _hero_control_ok(k: Node) -> bool:
	return _resident_control_ok(k, "clover")


static func _counter_callbacks(k: Node, actor_cid: String = "") -> Dictionary:
	var bound_cid := _resolve_open_cid(k, actor_cid)
	var bound_seq := _capture_control_seq(k)
	var visiting := k.has_method("is_visiting_home") and bool(k.is_visiting_home())
	var cbs := {
		"on_sell": func(entries_arr: Array) -> void:
			if not _resident_control_ok(k, bound_cid, bound_seq):
				return
			sell_batch(k, entries_arr, bound_cid, bound_seq),
	}
	if not visiting:
		cbs["on_catalog_buy"] = func(entry: Dictionary) -> void:
			if not _resident_control_ok(k, bound_cid, bound_seq):
				return
			trade(k, entry, false, bound_cid, bound_seq)
	return cbs


static func sell_batch(k: Node, entries_arr: Array, actor_cid: String = "clover", bound_control_seq: int = -1) -> void:
	if entries_arr.is_empty():
		return
	var bound_cid := _resolve_bound_cid(actor_cid)
	if not _resident_control_ok(k, bound_cid, bound_control_seq):
		return
	var pk: Variant = k.call("get_resident_pockets", bound_cid) if k.has_method("get_resident_pockets") else k.pockets
	var wl: Variant = k.call("get_resident_wallet", bound_cid) if k.has_method("get_resident_wallet") else k.wallet
	if pk == null or wl == null:
		return
	k._guard_clock_before_economic_op()
	var result: Dictionary = k.session.commit_op(bound_cid, "cabin_sell_batch", func() -> Dictionary:
		var total_earned := 0
		var total_qty := 0
		var sold_slots := 0
		var last_reason := ""
		for ev in entries_arr:
			if not (ev is Dictionary):
				continue
			var ed := ev as Dictionary
			var sl := int(ed.get("slot", -1))
			var want_qty := maxi(1, int(ed.get("qty", int((ed.get("item", {}) as Dictionary).get("qty", 1)))))
			var r: Dictionary = Cabin.sell(k, sl, ed.get("item", {}) as Dictionary, false, false, want_qty, bound_cid, pk, wl)
			if bool(r.get("ok", false)):
				total_earned += int(r.get("price", 0))
				total_qty += int(r.get("qty", want_qty))
				sold_slots += 1
			else:
				last_reason = String(r.get("reason", ""))
		if sold_slots <= 0:
			return {"ok": false, "reason": last_reason if not last_reason.is_empty() else "cannot_sell"}
		return {"ok": true, "earned": total_earned, "qty": total_qty, "slots": sold_slots, "actor_cid": bound_cid}
	)
	var ledger_m: Variant = k.ui_root.cabin_ledger_modal if (k.ui_root != null and k.ui_root.has_modal_built("cabin_ledger_modal")) else null
	if bool(result.get("ok", false)) and String(result.get("status", "")) != "rolled_back" and not bool(result.get("rolled_back", false)):
		if k.has_method("is_visiting_home") and bool(k.is_visiting_home()) and k.get("home_visit") != null:
			k.home_visit.facts["购物"] = true
		refresh(k)
		if bound_cid == "clover" or (k.has_method("is_traveling_resident") and bool(k.call("is_traveling_resident", bound_cid))):
			k._sync_player_handheld_prop()
		k.ui_root.refresh_all_views()
		ValleyPocketUiTheme.play_sfx("confirm", k)
		var msg_ok := "已售出 %d 件 · +%s G" % [int(result.get("qty", 1)), Wallet.format_number(int(result.get("earned", 0)))]
		if ledger_m != null and ledger_m.is_open and ledger_m.has_method("set_feedback"):
			ledger_m.call("set_feedback", true, msg_ok)
	else:
		refresh(k)
		ValleyPocketUiTheme.play_sfx("deny", k)
		var messages := {"insufficient_funds": "余额不足", "pocket_full": "口袋已满", "sold": "已售出", "boat_full": "明早补给位已满", "item_changed": "物品状态已刷新，请再点一次", "read_only_session": "当前存档为只读模式", "cannot_sell": "这件物品暂不能出售", "protected": "已锁定或装备中的物品不可出售"}
		var err_msg := String(messages.get(String(result.get("reason", "")), "交易未完成"))
		if ledger_m != null and ledger_m.is_open and ledger_m.has_method("set_feedback"):
			ledger_m.call("set_feedback", false, err_msg)
		elif k.ui_root != null:
			k.ui_root.show_toast(err_msg)


static func open_ledger(k: Node, actor_cid: String = "") -> void:
	if k.has_method("is_visiting_home") and bool(k.is_visiting_home()):
		if k.ui_root != null:
			k.ui_root.show_toast("做客期间不能进行这项操作")
		return
	var bound_cid := _resolve_open_cid(k, actor_cid)
	var stg_l: Variant = k.get("_interior_stage")
	if stg_l != null and stg_l.is_active and stg_l.site_id == Cabin.SITE:
		k.ui_root.open_cabin_ledger("ledger", _counter_data(k, bound_cid), _counter_callbacks(k, bound_cid))


static func refresh(k: Node) -> void:
	var stage: Variant = k.get("_interior_stage")
	if stage != null and stage.is_active and stage.site_id == Cabin.SITE:
		stage.reconcile()
		var menu: Variant = k.ui_root.context_menu
		if menu != null and menu.is_open:
			var act: Dictionary = menu.ticket_action()
			if not act.is_empty():
				menu.update_quote(_quote(k, act))
		var tray: Variant = k.ui_root.cabin_shelf_tray
		if tray != null and tray.is_open and Cabin.CABINETS.has(String(tray.department)):
			var t_cid := String(tray.get("bound_cid")) if tray.get("bound_cid") != null else "clover"
			var t_wl: Variant = k.call("get_resident_wallet", t_cid) if k.has_method("get_resident_wallet") else k.wallet
			var t_bal: int = (int(t_wl.pocket_bells) + int(t_wl.abd_bells)) if t_wl != null else 0
			tray.refresh_entries(_cabinet_entries(k, String(tray.department), t_cid), t_bal)
	if k.ui_root != null and k.ui_root.has_modal_built("cabin_ledger_modal"):
		var ledger_m: Variant = k.ui_root.cabin_ledger_modal
		if ledger_m != null and ledger_m.is_open:
			var l_cid := String(ledger_m.get("bound_cid"))
			ledger_m.refresh_data(_counter_data(k, l_cid))


static func list_items(k: Node, selling: bool, _offset := 0, actor_cid: String = "") -> void:
	if k.ui_root == null:
		return
	var visiting := k.has_method("is_visiting_home") and bool(k.is_visiting_home())
	if visiting and not selling:
		k.ui_root.show_toast("做客期间不能进行这项操作")
		return
	var bound_cid := _resolve_open_cid(k, actor_cid)
	var data := _counter_data(k, bound_cid)
	k.ui_root.open_cabin_ledger("sell" if (selling or visiting) else "catalog", data, _counter_callbacks(k, bound_cid))


static func confirm(k: Node, entry: Dictionary, actor_cid: String = "clover") -> void:
	var bound_cid := _resolve_bound_cid(actor_cid)
	var bound_seq := _capture_control_seq(k)
	var entry_snap := entry.duplicate(true)
	var selling := entry_snap.has("slot")
	var order: bool = not selling and entry_snap.get("uid", "") == ""
	var action := "出售一件" if selling else ("订购 · 明早送达" if order else "购买")
	var text := "%s   %d G" % [k.db.get_item_name(entry_snap.id), entry_snap.price]
	k.ui_root.open_dialogue([{"speaker_id": "", "speaker_name": "搭档小屋", "text": text, "choices": [
		{"id": "yes", "label": action}, {"id": "cancel", "label": "再看看"},
	]}], func(cid: String) -> void:
		if cid != "yes":
			return
		# Strictly re-verify that control is STILL on the bound resident & generation at confirm time!
		if not _resident_control_ok(k, bound_cid, bound_seq):
			return
		trade(k, entry_snap, false, bound_cid, bound_seq)
	)


static func trade(k: Node, entry: Dictionary, p_allow_settlement: bool = false, actor_cid: String = "clover", bound_control_seq: int = -1) -> void:
	var bound_cid := _resolve_bound_cid(actor_cid)
	if not p_allow_settlement and not _resident_control_ok(k, bound_cid, bound_control_seq):
		return
	var pk: Variant = k.call("get_resident_pockets", bound_cid) if k.has_method("get_resident_pockets") else k.pockets
	var wl: Variant = k.call("get_resident_wallet", bound_cid) if k.has_method("get_resident_wallet") else k.wallet
	var cl: Variant = k.call("get_resident_closet", bound_cid) if k.has_method("get_resident_closet") else k.closet
	if pk == null or wl == null or cl == null:
		return
	var selling := entry.has("slot")
	var order: bool = not selling and entry.get("uid", "") == ""
	var disp_wp := Vector3.ZERO
	var stg_t: Variant = k.get("_interior_stage")
	if not selling and not order and stg_t != null and stg_t.is_active:
		var fent: Dictionary = stg_t.get_furniture_entry(String(entry.get("uid", "")))
		disp_wp = fent.get("world_pos", Vector3.ZERO) as Vector3
	k._guard_clock_before_economic_op()
	var iid_t := String(entry.get("id", ""))
	if k.is_visiting_home() and bool(entry.get("catalog", false)):
		return
	var is_wearable_buy := (not selling) and (not order) and (not Closet.slot_for_garment(iid_t).is_empty()) and (bound_cid == "clover" or (k.has_method("is_playable_resident") and bool(k.call("is_playable_resident", bound_cid))))
	if k.is_visiting_home() and not selling and not is_wearable_buy:
		var order_result: Dictionary = k.home_visit.ops.buy(iid_t, String(entry.get("uid", "")))
		k.ui_root.show_toast("已预扣，等待店主确认" if order_result.ok else "请检查营业时间、余额和口袋空间")
		return
	var buy_dye := int(entry.get("dye", _default_shop_dye(k, iid_t, bound_cid))) if is_wearable_buy else int(entry.get("dye", 0))
	var wear_now := bool(entry.get("wear_now", true))
	var result: Dictionary = k.session.commit_op(bound_cid, "cabin_trade", func() -> Dictionary:
		if selling:
			return Cabin.sell(k, entry.slot, entry.item, false, false, int(entry.get("qty", 1)), bound_cid, pk, wl)
		if is_wearable_buy:
			return k.villagers.cabin.buy_wearable_to_closet(k, entry.id, entry.uid, buy_dye, wear_now, false, entry.get("catalog", false), bound_cid, cl, wl)
		return k.villagers.cabin.buy(k, entry.id, entry.uid, order, entry.get("catalog", false), bound_cid, pk, wl)
	)
	if bool(result.get("ok", false)) and String(result.get("status", "")) != "rolled_back" and not bool(result.get("rolled_back", false)):
		if k.has_method("is_visiting_home") and bool(k.is_visiting_home()) and k.get("home_visit") != null:
			k.home_visit.facts["购物"] = true
		if bool(result.get("to_closet", false)):
			if k.has_method("refresh_resident_closet_appearance"):
				k.call("refresh_resident_closet_appearance", bound_cid)
			elif bound_cid == "clover":
				k._refresh_player_closet_appearance()
			var fit_act: Variant = k.call("get_resident_actor", bound_cid) if k.has_method("get_resident_actor") else k.player_actor
			if bool(result.get("wore", false)) and fit_act != null and is_instance_valid(fit_act) and fit_act.get("voxel_rig") != null:
				fit_act.voxel_rig.trigger_fitting_reaction("confirm")
		if k.has_method("play_actor_interaction") and not bool(result.get("wore", false)):
			var act_tr: Variant = k.call("get_resident_actor", bound_cid) if k.has_method("get_resident_actor") else k.player_actor
			var p_act: Variant = stg_t._indoor_npc_actors.get("starter_uchi", null) if (stg_t != null and stg_t.is_active) else null
			var p_wp: Vector3 = p_act.current_anchor_pos if p_act != null else Vector3(-0.25, 0.0, -2.75)
			if selling or order or bool(entry.get("catalog", false)):
				k.play_actor_interaction(act_tr, "present_item", p_wp)
				if p_act != null and bound_cid == "clover":
					k.play_actor_interaction(p_act, "present_item", k.player_actor.current_anchor_pos if k.player_actor != null else Vector3.ZERO)
			else:
				k.play_actor_interaction(act_tr, "pickup_surface", disp_wp + Vector3(0.0, 0.45, 0.0), String(entry.get("id", "")), "", "pickup")
		refresh(k)
		if bound_cid == "clover" or (k.has_method("is_traveling_resident") and bool(k.call("is_traveling_resident", bound_cid))):
			k._sync_player_handheld_prop()
		k.ui_root.refresh_all_views()
		if not selling and k.ui_root != null:
			var bought_nm: String = String(k.db.get_item_name(String(entry.get("id", ""))))
			var ok_msg := ("已订购 %s · 明早送达" % bought_nm) if order else ("已购入 %s" % bought_nm)
			if k.ui_root.has_modal_built("cabin_shelf_tray") and k.ui_root.cabin_shelf_tray.is_open and k.ui_root.cabin_shelf_tray.has_method("set_purchase_feedback"):
				k.ui_root.cabin_shelf_tray.call("set_purchase_feedback", true, ok_msg)
			elif k.ui_root.has_modal_built("cabin_ledger_modal") and k.ui_root.cabin_ledger_modal.is_open and k.ui_root.cabin_ledger_modal.has_method("set_feedback"):
				k.ui_root.cabin_ledger_modal.call("set_feedback", true, ok_msg)
		ValleyPocketUiTheme.play_sfx("confirm", k)
	else:
		refresh(k)
		ValleyPocketUiTheme.play_sfx("deny", k)
		var messages := {"insufficient_funds": "余额不足", "pocket_full": "口袋已满", "sold": "已售出", "already_owned": "已拥有此配色", "illegal_dye": "无此配色", "boat_full": "明早补给位已满", "item_changed": "物品已变动", "protected": "已锁定或装备中的物品不可出售"}
		var err_s := String(messages.get(String(result.get("reason", "")), "交易未完成"))
		if k.ui_root != null and k.ui_root.has_modal_built("cabin_shelf_tray") and k.ui_root.cabin_shelf_tray.is_open and k.ui_root.cabin_shelf_tray.has_method("set_purchase_feedback"):
			k.ui_root.cabin_shelf_tray.call("set_purchase_feedback", false, err_s)
		elif k.ui_root != null and k.ui_root.has_modal_built("cabin_ledger_modal") and k.ui_root.cabin_ledger_modal.is_open and k.ui_root.cabin_ledger_modal.has_method("set_feedback"):
			k.ui_root.cabin_ledger_modal.call("set_feedback", false, err_s)
		elif k.ui_root != null:
			k.ui_root.show_toast(err_s)


static func _active_shopper_cid(k: Node, explicit_cid: String = "") -> String:
	var clean := explicit_cid.strip_edges().to_lower()
	if not clean.is_empty():
		return clean
	if k != null and k.has_method("is_visiting_home") and bool(k.is_visiting_home()) and k.has_method("get_traveler_cid"):
		var tr := String(k.call("get_traveler_cid")).strip_edges().to_lower()
		if not tr.is_empty():
			return tr
	if k != null and k.has_method("is_playable_resident"):
		var ctl := String(k.get("controlled_cid")).strip_edges().to_lower()
		if bool(k.call("is_playable_resident", ctl)):
			return ctl
	return "clover"


static func open_fitting_room(k: Node, initial_garment: String = "", initial_dye: int = -1, actor_cid: String = "") -> Dictionary:
	var stg_fr: Variant = k.get("_interior_stage")
	if stg_fr == null or not stg_fr.is_active or stg_fr.site_id != Cabin.SITE:
		return {"ok": false, "reason": "not_in_cabin"}
	var cid := _active_shopper_cid(k, actor_cid)
	var cl: Variant = k.call("get_resident_closet", cid) if k.has_method("get_resident_closet") else k.closet
	var wl: Variant = k.call("get_resident_wallet", cid) if k.has_method("get_resident_wallet") else k.wallet
	if cl != null and cl.is_wearing_wetsuit():
		if k.ui_root != null:
			k.ui_root.show_toast("请先换下潜水服再进试衣间")
		ValleyPocketUiTheme.play_sfx("deny", k)
		return {"ok": false, "reason": "wetsuit_forbidden"}
	var stock_map: Dictionary = {}
	for dept in ["clothes", "accessories"]:
		for id in k.villagers.cabin.rooms.get(dept, []):
			var gid := String(id)
			if k.villagers.cabin.stock.has(gid) and not Closet.slot_for_garment(gid).is_empty():
				stock_map[gid] = String(k.villagers.cabin.stock[gid])
	var wallet_total: int = (int(wl.pocket_bells) + int(wl.abd_bells)) if wl != null else 0
	var base_rec: Dictionary = k._get_player_base_recipe() if cid == "clover" else (k.call("get_resident_recipe", cid) as Dictionary if k.has_method("get_resident_recipe") else k._get_player_base_recipe())
	if k.ui_root != null:
		k.ui_root.open_boutique_fitting(base_rec, stock_map, wallet_total, initial_garment, initial_dye)
	return {"ok": true, "available_styles": stock_map.size(), "actor_cid": cid}


static func checkout_fitting_room(k: Node, cart: Array, eq: Dictionary, ev: Dictionary, wear_now: bool, actor_cid: String = "") -> Dictionary:
	k._guard_clock_before_economic_op()
	var cid := _active_shopper_cid(k, actor_cid)
	var commit_actor := "player" if cid == "clover" else cid
	var result: Dictionary = k.session.commit_op(commit_actor, "cabin_fitting_checkout", func() -> Dictionary:
		return k.villagers.cabin.buy_fitting_room_cart(k, cart, eq, ev, wear_now, cid)
	)
	if bool(result.get("ok", false)) and String(result.get("status", "")) != "rolled_back" and not bool(result.get("rolled_back", false)):
		if k.has_method("is_visiting_home") and bool(k.is_visiting_home()) and k.get("home_visit") != null:
			k.home_visit.facts["购物"] = true
		if k.has_method("refresh_resident_closet_appearance"):
			k.call("refresh_resident_closet_appearance", cid)
		elif cid == "clover":
			k._refresh_player_closet_appearance()
		refresh(k)
		k._sync_player_handheld_prop()
		if k.ui_root != null:
			if k.ui_root.has_modal_built("tailor_modal") and k.ui_root.tailor_modal.is_open:
				k.ui_root.tailor_modal.close_modal()
			k.ui_root.refresh_all_views()
		if wear_now and k.player_actor != null and k.player_actor.get("voxel_rig") != null:
			k.player_actor.voxel_rig.trigger_fitting_reaction("confirm")
		ValleyPocketUiTheme.play_sfx("confirm", k)
	else:
		refresh(k)
		ValleyPocketUiTheme.play_sfx("deny", k)
		var reason := String(result.get("reason", ""))
		var msg_map := {
			"insufficient_funds": "余额不足",
			"sold": "部分服饰刚被买走",
			"already_owned": "部分配色已在衣柜中",
			"wetsuit_forbidden": "请先换下潜水服",
		}
		var err_s := String(msg_map.get(reason, "结账未完成"))
		if k.ui_root != null and k.ui_root.has_modal_built("tailor_modal") and k.ui_root.tailor_modal.is_open:
			k.ui_root.tailor_modal.set_status(err_s)
	return result
