extends RefCounted
const Cabin = preload("res://scripts/isle/facilities/isle_cabin.gd")
const Closet = preload("res://scripts/isle/player/isle_closet.gd")
const Layout = preload("res://scripts/isle/world/isle_room_layout.gd")
const Wallet = preload("res://scripts/isle/player/isle_wallet.gd")
const Shop = preload("res://scripts/isle/facilities/isle_shop.gd")


static func open(k: Node) -> void:
	if k.interior_stage.is_active or k.mystery_tour.is_active:
		return
	var house: Array = k.villagers.roster.starter_uchi.house_cell
	var porch: Vector3 = k._find_building_front_door_pos(k.tile_map, int(house[0]), int(house[1]), 3, 3)
	var door: Vector3 = k.tile_map.cell_center_world(int(house[0]) + 1, int(house[1]) + 2)
	if not k.player_controller.walk_and_interact(porch, door, {"kind": "cabin_enter"}):
		k.ui_root.show_toast("暂时走不到管理小屋")


static func enter(k: Node) -> void:
	if not k.villagers.manager_only or k.mystery_tour.is_active or k.interior_stage.is_active:
		return
	k._manage_cabin()
	k.ui_root.close_all_modals()
	k._deactivate_terraforming_helmet()
	if k.interior_stage.enter(Cabin.SITE).ok:
		k._play_world_foley("door_step")
		k._apply_season_visuals()
		k._sync_player_handheld_prop()
		if k.ui_root != null:
			k.ui_root.pulse_room_reveal()


static func actions(room: String, item: Dictionary, name: String, stand: Vector3, face: Vector3) -> Array[Dictionary]:
	if item.uid == "counter":
		return [
			{"kind": "cabin_sell", "label": "出售物品", "icon": "coin", "stand_pos": stand, "face_pos": face},
			{"kind": "cabin_catalog", "label": "订购目录", "icon": "package", "stand_pos": stand, "face_pos": face},
			{"kind": "cabin_ledger", "label": "进货簿", "icon": "shop", "stand_pos": stand, "face_pos": face},
			{"kind": "manager_services", "label": "办事", "icon": "terminal", "stand_pos": stand, "face_pos": face},
		]
	if item.has("department"):
		return [{"kind": "cabin_cabinet", "immediate": true, "department": item.department,
			"label": Cabin.CABINETS[item.department], "icon": "shirt" if room == "left" else "shop",
			"stand_pos": stand, "face_pos": face}]
	return [{"kind": "cabin_buy", "uid": item.uid, "id": item.id, "label": "买下 " + name,
		"immediate": true, "confirm_menu": true,
		"icon": "shirt" if room == "left" else "shop", "stand_pos": stand, "face_pos": face}]


static func _try_on(k: Node, id: String) -> Dictionary:
	var preview := Closet.new()
	preview.equipped = k.closet.equipped.duplicate()
	preview.equipped_variant = k.closet.equipped_variant.duplicate()
	preview.worn_design = k.closet.worn_design.duplicate()
	preview.grant_garment(id, 0)
	preview.equip_garment(Closet.slot_for_garment(id), id, 0)
	return preview.apply_to_recipe(k._get_player_base_recipe(), k.designs)


static func _quote(k: Node, act: Dictionary) -> Dictionary:
	var price: int = k.db.get_item(act.id).buy_price
	var left: int = k.wallet.pocket_bells + k.wallet.abd_bells - price
	var status := ""
	if k.villagers.cabin.stock.get(act.id) != act.uid:
		status = "已售罄"
	elif left < 0:
		status = "余额不足"
	elif not k.pockets.can_add(act.id, 1, "", {"stock_id": act.uid}):
		status = "口袋满了"
	var balance := ("还差 " if left < 0 else "买后余 ") + Wallet.format_number(absi(left)) + " G"
	return {"price": Wallet.format_number(price) + " G", "balance": balance, "status": status}


static func ticket(k: Node, act: Dictionary) -> Dictionary:
	var data := _quote(k, act)
	data.name = k.db.get_item_name(act.id)
	if k.villagers.cabin.last_shown.get(act.id) == k.clock.high_water_day_key:
		data.name = "新到 · " + data.name
	if not Closet.slot_for_garment(act.id).is_empty():
		var look := _try_on(k, act.id)
		var maker := Closet.Maker.new()
		data.views = []
		for pose in [0, 2, 3]:
			data.views.append(ImageTexture.create_from_image(maker.render(look, pose)))
	else:
		var fp := Layout.get_item_footprint(act.id, k.db)
		data.footprint = fp
		data.dimensions = "占地 %s × %s 米" % [str(fp.x * Layout.CELL_M).trim_suffix(".0"), str(fp.y * Layout.CELL_M).trim_suffix(".0")]
	return data


static func open_cabinet(k: Node, department: String) -> void:
	if not k.interior_stage.is_active or k.interior_stage.site_id != Cabin.SITE or not Cabin.CABINETS.has(department):
		return
	var stock: Dictionary = k.villagers.cabin.stock
	var entries: Array[Dictionary] = []
	var wearable := department in ["clothes", "accessories"]
	for id in k.villagers.cabin.rooms[department]:
		entries.append({"kind": "cabinet", "idx": -1, "id": id, "uid": stock.get(id, ""),
			"price": k.db.get_item(id).buy_price, "sold": not stock.has(id),
			"badge": "新到" if k.villagers.cabin.last_shown.get(id) == k.clock.high_water_day_key else ""})
		if wearable:
			var look := _try_on(k, id)
			entries.back().preview = ImageTexture.create_from_image(Closet.Maker.new().render(look, 0))
	k.ui_root.open_shop("buy", false, k.onboarding.native_fruit, {
		"title": Cabin.CABINETS[department], "entries": entries,
	})


static func _ledger(cabin: Cabin) -> Dictionary:
	var entries: Array[Dictionary] = []
	var units := cabin.warehouse.values()
	for id in cabin.supply:
		var stored := units.count(id)
		var incoming := int(cabin.quantities.get(id, 0))
		if stored + incoming > 0:
			entries.append({"kind": "cabinet", "idx": -1, "id": id, "price": 0,
				"stored": stored, "incoming": incoming})
	return {"ledger": true, "title": "进货簿", "entries": entries,
		"summary": "在库 %d / %d" % [units.size(), Cabin.STORAGE_CAPACITY],
		"ship": "明早到货 %d 件 · 余 %d 船位" % [cabin.incoming_units(), cabin.boat_free()]}


static func open_ledger(k: Node) -> void:
	if k.interior_stage.is_active and k.interior_stage.site_id == Cabin.SITE:
		k.ui_root.open_shop("buy", false, k.onboarding.native_fruit, _ledger(k.villagers.cabin))


static func refresh(k: Node) -> void:
	var stage: Variant = k.interior_stage
	if stage != null and stage.is_active and stage.site_id == Cabin.SITE:
		stage.reconcile()
		var menu: Variant = k.ui_root.context_menu
		if menu != null and menu.is_open:
			var act: Dictionary = menu.ticket_action()
			if not act.is_empty():
				menu.update_quote(_quote(k, act))
		var modal: Variant = k.ui_root.shop_modal
		if modal.is_open and not modal.cabinet.is_empty():
			if modal.cabinet.get("ledger", false):
				modal.cabinet = _ledger(k.villagers.cabin)
				modal.queue_redraw()
				return
			var stock: Dictionary = k.villagers.cabin.stock
			for item in modal.cabinet.entries:
				item.uid = stock.get(item.id, "")
				item.sold = item.uid.is_empty()
			modal.queue_redraw()


static func list_items(k: Node, selling: bool, offset := 0) -> void:
	var entries := []
	var cabin: Cabin = k.villagers.cabin
	if selling:
		for slot in k.pockets.capacity:
			var item: Dictionary = k.pockets.get_slot(slot)
			var price := Shop.quote_single_unit_sell(item, k.db, k.onboarding.native_fruit)
			if price > 0 and item.id != "camp_tent_kit":
				entries.append({"slot": slot, "item": item.duplicate(true), "id": item.id, "price": price})
	else:
		for id in cabin.known:
			entries.append({"id": id, "uid": cabin.catalog_uid(id), "catalog": true, "price": k.db.get_item(id).buy_price})
	if entries.is_empty():
		k.ui_root.show_toast("没有可出售的物品" if selling else "还没有买过商品")
		return
	var choices := []
	for i in range(offset, mini(entries.size(), offset + 4)):
		var entry: Dictionary = entries[i]
		choices.append({"id": str(i), "label": "%s  %d G" % [k.db.get_item_name(entry.id), entry.price]})
	if entries.size() > 4:
		choices.append({"id": "next", "label": "下一页" if entries.size() > offset + 4 else "回到首页"})
	k.ui_root.open_dialogue([{"speaker_id": "", "speaker_name": "管理小屋", "text": "出售一件" if selling else "订购目录", "choices": choices}], func(cid: String) -> void:
		if cid == "next":
			list_items(k, selling, offset + 4 if entries.size() > offset + 4 else 0)
		elif cid.is_valid_int():
			confirm(k, entries[int(cid)])
	)


static func confirm(k: Node, entry: Dictionary) -> void:
	var selling := entry.has("slot")
	var order: bool = not selling and entry.get("uid", "") == ""
	var action := "出售一件" if selling else ("订购 · 明早送达" if order else "购买")
	var text := "%s   %d G" % [k.db.get_item_name(entry.id), entry.price]
	k.ui_root.open_dialogue([{"speaker_id": "", "speaker_name": "管理小屋", "text": text, "choices": [
		{"id": "yes", "label": action}, {"id": "cancel", "label": "再看看"},
	]}], func(cid: String) -> void:
		if cid != "yes":
			return
		trade(k, entry)
	)


static func trade(k: Node, entry: Dictionary) -> void:
	var selling := entry.has("slot")
	var order: bool = not selling and entry.get("uid", "") == ""
	k._guard_clock_before_economic_op()
	var result: Dictionary = k.session.commit_op("player", "cabin_trade", func() -> Dictionary:
		if selling:
			return Cabin.sell(k, entry.slot, entry.item, false)
		return k.villagers.cabin.buy(k, entry.id, entry.uid, order, entry.get("catalog", false))
	)
	if result.ok:
		refresh(k)
		k._sync_player_handheld_prop()
		k.ui_root.refresh_all_views()
		ValleyPocketUiTheme.play_sfx("confirm", k)
		var verb := "售出" if selling else ("订购" if order else "买下")
		var sign_text := "+" if selling else "−"
		k.ui_root.show_toast("%s%s  %s%s G" % [verb, k.db.get_item_name(entry.id), sign_text, Wallet.format_number(result.price)])
	else:
		var messages := {"insufficient_funds": "余额不足", "pocket_full": "口袋满了", "sold": "这件已售出", "boat_full": "明早的船已满", "item_changed": "物品已变动"}
		k.ui_root.show_toast(messages.get(result.get("reason", ""), "交易未完成"))
