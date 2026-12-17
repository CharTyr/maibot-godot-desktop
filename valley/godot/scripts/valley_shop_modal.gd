extends PanelContainer
class_name ValleyShopModal
## Mai Valley · Consumer Island Market Stall Modal (买 / 卖 / 再购)
## Backed by ValleyTradeService, ValleyShopCatalog, ValleyEconomy, and world_session.commit_gameplay_op.

const UI = preload("res://scripts/valley_pocket_ui_theme.gd")
const BackpackGridView = preload("res://scripts/valley_backpack_grid_view.gd")

signal closed
signal transaction_completed(kind: String, result: Dictionary)

var game: Control = null
var active_tab: int = 0 # 0: 工具, 1: 农产, 2: 家具, 3: 出售, 4: 再购
var _title_lbl: Label = null
var _close_btn: UI.PocketKeyButton = null
var _wallet_lbl: Label = null
var _tab_btns: Array[Button] = []
var _list_vbox: VBoxContainer = null
var _cards_grid: GridContainer = null
var _is_compact_shop: bool = false
var _status_lbl: Label = null
var _go_decorate_btn: UI.PocketKeyButton = null
var _art_previews: Array[Control] = []
var _bound_baker: UgcThumbnailBaker = null


func _init() -> void:
	name = "ValleyShopModal"
	visible = false
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_theme_stylebox_override("panel", UI.make_shell_style(false, 14, 14, 12))
	anchor_left = 0.5
	anchor_right = 0.5
	anchor_top = 0.5
	anchor_bottom = 0.5
	offset_left = -300.0
	offset_right = 300.0
	offset_top = -210.0
	offset_bottom = 210.0
	pivot_offset = Vector2(300.0, 210.0)

	var root_v := VBoxContainer.new()
	root_v.add_theme_constant_override("separation", 10)
	add_child(root_v)

	var head := HBoxContainer.new()
	head.custom_minimum_size = Vector2(0, 32)
	head.add_theme_constant_override("separation", 8)
	head.alignment = BoxContainer.ALIGNMENT_CENTER
	root_v.add_child(head)

	var ic := TextureRect.new()
	ic.custom_minimum_size = Vector2(24, 24)
	ic.texture = UI.get_icon("shop", UI.COL_LIGHT_TEXT, 24)
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	head.add_child(ic)

	_title_lbl = UI.make_label("小岛杂货摊", UI.COL_LIGHT_TEXT, 24)
	_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	head.add_child(_title_lbl)

	var coin_ic := TextureRect.new()
	coin_ic.custom_minimum_size = Vector2(12, 12)
	coin_ic.texture = UI.get_icon("coin", Color("#B97E2E"), 12)
	coin_ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	head.add_child(coin_ic)

	_wallet_lbl = UI.make_label("0 风铃币", UI.COL_LIGHT_TEXT, 12)
	head.add_child(_wallet_lbl)

	_close_btn = UI.PocketKeyButton.new("close", "关闭商店", false, "normal", Vector2(68, 30), false, "关闭")
	_close_btn.pressed.connect(func() -> void: closed.emit())
	head.add_child(_close_btn)

	var tab_row := HBoxContainer.new()
	tab_row.custom_minimum_size = Vector2(0, 30)
	tab_row.add_theme_constant_override("separation", 5)
	root_v.add_child(tab_row)

	var labels: Array[String] = ["工具", "农产", "家具", "出售", "再购"]
	for i in range(labels.size()):
		var tb := Button.new()
		tb.focus_mode = Control.FOCUS_NONE
		tb.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		tb.custom_minimum_size = Vector2(62, 28)
		tb.text = labels[i]
		var pf: Font = UI.get_pixel_font()
		if pf != null:
			tb.add_theme_font_override("font", pf)
		tb.add_theme_font_size_override("font_size", 12)
		var cap_i: int = i
		tb.pressed.connect(func() -> void:
			UI.play_sfx("tab", self)
			set_active_tab(cap_i)
		)
		tab_row.add_child(tb)
		_tab_btns.append(tb)

	_status_lbl = UI.make_label("", UI.COL_LIGHT_DIM, 12)
	_status_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_status_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	tab_row.add_child(_status_lbl)

	_go_decorate_btn = UI.PocketKeyButton.new("hammer", "立刻布置新买的家园家具", false, "mint", Vector2(72, 28), false, "去布置")
	_go_decorate_btn.visible = false
	_go_decorate_btn.pressed.connect(_on_go_decorate_pressed)
	tab_row.add_child(_go_decorate_btn)

	var lcd := UI.PocketLcdPanel.new(false, 10, 10, 8)
	lcd.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_v.add_child(lcd)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lcd.add_child(scroll)

	_list_vbox = VBoxContainer.new()
	_list_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_vbox.add_theme_constant_override("separation", 6)
	scroll.add_child(_list_vbox)


func setup(p_game: Control) -> void:
	game = p_game


func adapt_to_viewport(win_sz: Vector2) -> void:
	var compact: bool = win_sz.x <= 760.0 or win_sz.y <= 480.0
	_is_compact_shop = compact
	var max_hw: float = maxf(180.0, floorf((win_sz.x - 16.0) * 0.5))
	var max_hh: float = maxf(130.0, floorf((win_sz.y - 16.0) * 0.5))
	var half_w: float = minf(300.0, max_hw)
	var half_h: float = minf(210.0, max_hh)
	offset_left = -half_w
	offset_right = half_w
	offset_top = -half_h
	offset_bottom = half_h
	pivot_offset = Vector2(half_w, half_h)
	if _title_lbl != null:
		_title_lbl.add_theme_font_size_override("font_size", 12 if compact else 24)
	if _close_btn != null:
		_close_btn.custom_minimum_size = Vector2(54, 28) if compact else Vector2(68, 30)
	for tb in _tab_btns:
		if is_instance_valid(tb):
			tb.custom_minimum_size = Vector2(46, 26) if compact else Vector2(62, 28)
	if _cards_grid != null and is_instance_valid(_cards_grid):
		_cards_grid.columns = 1 if win_sz.x < 480.0 else 2


func set_active_tab(idx: int) -> void:
	active_tab = clampi(idx, 0, 4)
	if _go_decorate_btn != null:
		_go_decorate_btn.visible = false
	refresh()


func _buy_category_for_def(def: Dictionary) -> int:
	## 0: 工具/日用, 1: 农产/食材, 2: 家具/装饰
	var ik: String = String(def.get("kind", "")).strip_edges().to_lower()
	var dep: String = String(def.get("deposit_target", "")).strip_edges().to_lower()
	if ik in ["seed", "ingredient", "pantry", "crop", "fruit", "food", "tea", "dish", "drink"]:
		return 1
	if dep == "storage" or ik in ["furniture", "decor", "placeable", "lighting", "seating"]:
		return 2
	return 0


func _is_unique_tool_already_owned(rt: ValleyGameplayRuntime, def: Dictionary) -> bool:
	if rt == null or String(def.get("kind", "")).strip_edges().to_lower() != "tool":
		return false
	var d_st: Dictionary = def.get("default_state", {}) as Dictionary if def.get("default_state", null) is Dictionary else {}
	var tool_type: String = String(d_st.get("tool_type", def.get("definition_id", ""))).strip_edges().to_lower()
	if tool_type.is_empty():
		return false
	return rt.has_accessible_tool("player", tool_type)


func _get_runtime() -> ValleyGameplayRuntime:
	if game == null:
		return null
	return game.get("gameplay_runtime") as ValleyGameplayRuntime


func _style_tabs() -> void:
	for i in range(_tab_btns.size()):
		var btn: Button = _tab_btns[i]
		var on: bool = (i == active_tab)
		var fill_c: Color = Color("#D7EBCE") if on else UI.COL_LIGHT_KEY
		var edge_c: Color = Color("#4E7859") if on else UI.COL_LIGHT_LCD_RULE
		for st in ["normal", "hover", "pressed"]:
			var sb: StyleBox = UI.make_pixel_tile_style(fill_c, UI.COL_INK if st != "normal" else edge_c, UI.COL_LIGHT_KEY_HI, 4)
			btn.add_theme_stylebox_override(st, sb)
			btn.add_theme_color_override("font_color" if st == "normal" else ("font_" + st + "_color"), UI.COL_LIGHT_TEXT)


func _bind_baker(baker: UgcThumbnailBaker) -> void:
	if baker == null or baker == _bound_baker:
		return
	_bound_baker = baker
	if baker.has_signal("thumbnails_ready") and not baker.thumbnails_ready.is_connected(_on_thumbnails_ready):
		baker.thumbnails_ready.connect(_on_thumbnails_ready)


func _on_thumbnails_ready(_stats: Dictionary) -> void:
	for art in _art_previews:
		if is_instance_valid(art):
			art.queue_redraw()


func _build_def_preview_item(def: Dictionary) -> Dictionary:
	var def_id: String = String(def.get("definition_id", def.get("id", "")))
	return {
		"definition_id": def_id,
		"kind": String(def.get("kind", "")),
		"block_id": String(def.get("block_id", "")),
		"variant": String(def.get("variant", "default")),
		"state": (def.get("default_state", {}) as Dictionary).duplicate(true) if def.get("default_state", null) is Dictionary else {},
	}


func refresh() -> void:
	_style_tabs()
	if _list_vbox == null:
		return
	_art_previews.clear()
	for ch in _list_vbox.get_children():
		_list_vbox.remove_child(ch)
		ch.queue_free()

	var rt: ValleyGameplayRuntime = _get_runtime()
	if rt == null or rt.economy == null or rt.shop_catalog == null or rt.world_session == null:
		_list_vbox.add_child(UI.make_label("小摊正在整理货架", UI.COL_LIGHT_DIM, 12))
		return

	var bal: int = int(rt.economy.get_balance("player"))
	_wallet_lbl.text = "%d 风铃币" % bal

	var wb = game.get("workbench")
	var baker: UgcThumbnailBaker = wb.thumb_baker if (wb != null and wb.get("thumb_baker") != null) else null
	_bind_baker(baker)
	var day_s: int = int(rt.world_session.world_clock.day_serial) if rt.world_session.world_clock != null else 1
	var season: String = String(rt.last_weather_sample.get("season", "summer"))
	var w_seed: int = int(rt.world_session.world_seed)

	if active_tab in [0, 1, 2]:
		if active_tab == 0 and rt.onboarding != null and String(rt.onboarding.settlement_stage) == "tent":
			_add_cottage_upgrade_banner(rt, bal)
		var stock: Array[Dictionary] = rt.shop_catalog.get_daily_stock(day_s, season, w_seed)
		var filtered: Array[Dictionary] = []
		for item_def in stock:
			if _buy_category_for_def(item_def) == active_tab:
				filtered.append(item_def)
		if filtered.is_empty():
			_list_vbox.add_child(UI.make_label("这个分类今天已售空", UI.COL_LIGHT_DIM, 12))
			return
		var bake_list: Array = []
		for f_def in filtered:
			bake_list.append(_build_def_preview_item(f_def))
		BackpackGridView.ensure_items_baked(baker, bake_list)
		_cards_grid = _make_cards_grid()
		_list_vbox.add_child(_cards_grid)
		for f_def2 in filtered:
			_add_buy_row(f_def2, baker, false, rt)
	elif active_tab == 3:
		var sellable: Array[Dictionary] = []
		for holder_id in ["player", String(game.get("command_resident_id"))]:
			if holder_id.is_empty():
				continue
			for it in rt.world_session.item_ledger.get_backpack_items_for(holder_id):
				if String(it.get("owner_id", "")).to_lower() == holder_id.to_lower():
					sellable.append(it)
		if sellable.is_empty():
			_list_vbox.add_child(UI.make_label("口袋里没有可出售的物品", UI.COL_LIGHT_DIM, 12))
			return
		BackpackGridView.ensure_items_baked(baker, sellable)
		_cards_grid = _make_cards_grid()
		_list_vbox.add_child(_cards_grid)
		for s_it in sellable:
			_add_sell_row(s_it, baker, rt)
	else:
		var reorders: Array[Dictionary] = rt.shop_catalog.get_reorder_catalog("player")
		if reorders.is_empty():
			_list_vbox.add_child(UI.make_label("买过的日常物品会收录在这里", UI.COL_LIGHT_DIM, 12))
			return
		var bake_r: Array = []
		for r_def in reorders:
			bake_r.append(_build_def_preview_item(r_def))
		BackpackGridView.ensure_items_baked(baker, bake_r)
		_cards_grid = _make_cards_grid()
		_list_vbox.add_child(_cards_grid)
		for r_def in reorders:
			_add_buy_row(r_def, baker, true, rt)


func _make_cards_grid() -> GridContainer:
	var g := GridContainer.new()
	var win_w: float = get_viewport_rect().size.x if is_inside_tree() else 1320.0
	g.columns = 1 if (win_w > 64.0 and win_w < 480.0) else 2
	g.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	g.add_theme_constant_override("h_separation", 8)
	g.add_theme_constant_override("v_separation", 8)
	return g


func _count_owned_by_def(rt: ValleyGameplayRuntime, def_id: String) -> int:
	if rt == null or rt.world_session == null or rt.world_session.item_ledger == null:
		return 0
	var want_l: String = def_id.strip_edges().to_lower()
	var n: int = 0
	for ik in rt.world_session.item_ledger.items.keys():
		var it: Dictionary = rt.world_session.item_ledger.items[ik] as Dictionary
		if String(it.get("definition_id", "")).strip_edges().to_lower() == want_l:
			n += 1
	return n


static func _shop_badge_zh(def: Dictionary, owned_n: int, is_reorder: bool) -> String:
	if is_reorder:
		return "已有×%d" % owned_n if owned_n > 0 else "常备补货"
	var grp: String = String(def.get("stock_group", "")).to_lower()
	var tag: String = "当季" if grp == "seasonal" else ("今日" if grp == "daily_rotation" else "")
	if owned_n > 0:
		return ("%s · 已有×%d" % [tag, owned_n]) if not tag.is_empty() else ("已有×%d" % owned_n)
	if not tag.is_empty():
		return tag + "限定" if grp == "seasonal" else "今日轮换"
	var k: String = String(def.get("kind", "")).to_lower()
	match k:
		"tool": return "随身工具"
		"seed": return "花圃良种"
		"container": return "便携收纳"
		"tray": return "茶点托盘"
		"ingredient": return "厨房常备"
		"book": return "随身读物"
	return "小岛好物"


func _add_cottage_upgrade_banner(rt: ValleyGameplayRuntime, bal: int) -> void:
	var cost: int = ValleyGameplayRuntime.COTTAGE_UPGRADE_COST
	var card := UI.PocketLcdPanel.new(false, 8, 8, 6)
	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 8)
	hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	card.add_child(hbox)

	var ic := TextureRect.new()
	ic.custom_minimum_size = Vector2(24, 24)
	ic.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	ic.texture = UI.get_icon("home", UI.COL_LIGHT_TEXT, 24)
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	hbox.add_child(ic)

	var txt_col := VBoxContainer.new()
	txt_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	txt_col.add_theme_constant_override("separation", 2)
	hbox.add_child(txt_col)

	var title_lbl := UI.make_label("晴窗小屋建设计划", UI.COL_LIGHT_TEXT, 12)
	txt_col.add_child(title_lbl)

	var remain_c: int = maxi(0, cost - bal)
	var sub_txt: String = "已攒够 %d / %d 风铃币" % [bal, cost] if remain_c <= 0 else "已攒 %d / %d 风铃币 · 还差 %d" % [bal, cost, remain_c]
	var sub_lbl := UI.make_label(sub_txt, UI.COL_LIGHT_DIM, 12)
	sub_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	txt_col.add_child(sub_lbl)

	var bar_bg := PanelContainer.new()
	bar_bg.custom_minimum_size = Vector2(0, 10)
	bar_bg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var track_sb := StyleBoxFlat.new()
	track_sb.bg_color = Color("#E7DFCE")
	track_sb.border_color = UI.COL_INK
	track_sb.set_border_width_all(2)
	track_sb.set_content_margin_all(0)
	bar_bg.add_theme_stylebox_override("panel", track_sb)
	var fill_ratio: float = clampf(float(bal) / float(maxi(1, cost)), 0.0, 1.0)
	var bar_fill := ColorRect.new()
	bar_fill.color = UI.COL_CORAL if fill_ratio >= 1.0 else Color("#8AC795")
	bar_fill.anchor_left = 0.0
	bar_fill.anchor_top = 0.0
	bar_fill.anchor_bottom = 1.0
	bar_fill.anchor_right = fill_ratio
	bar_bg.add_child(bar_fill)
	txt_col.add_child(bar_bg)

	var can_afford: bool = bal >= cost
	var btn := UI.PocketKeyButton.new(
		"home",
		"将露营帐篷扩建为晴窗小屋",
		false,
		"coral" if can_afford else "normal",
		Vector2(84, 30),
		false,
		"申请建屋"
	)
	btn.disabled = not can_afford
	btn.pressed.connect(func() -> void:
		var res: Dictionary = rt.upgrade_tent_to_cottage()
		if bool(res.get("ok", false)):
			_status_lbl.text = "小屋落成"
			transaction_completed.emit("upgrade_cottage", res)
		else:
			_status_lbl.text = String(res.get("reason_zh", "暂时无法建屋"))
		var hud = game.get("pocket_hud") if game != null else null
		if hud != null and hud.has_method("sync_top_bar"):
			hud.call("sync_top_bar")
		refresh()
	)
	hbox.add_child(btn)
	_list_vbox.add_child(card)


func _add_buy_row(def: Dictionary, baker: UgcThumbnailBaker, is_reorder: bool, rt: ValleyGameplayRuntime = null) -> void:
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sb: StyleBox = UI.make_pixel_tile_style(Color("#FAF8F0"), Color("#D6D0C0"), Color("#FFFFFF"), 4)
	sb.content_margin_left = 7
	sb.content_margin_right = 7
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	card.add_theme_stylebox_override("panel", sb)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 7)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	card.add_child(row)

	var well := PanelContainer.new()
	well.custom_minimum_size = Vector2(46, 46)
	well.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	well.add_theme_stylebox_override("panel", UI.make_pixel_tile_style(Color("#F4EDE3"), Color("#DCD4C2"), Color("#FFFFFF"), 4))
	var art := BackpackGridView.ItemArtPreview.new(Vector2(40, 40))
	art.set_item(_build_def_preview_item(def), baker)
	_art_previews.append(art)
	well.add_child(art)
	row.add_child(well)

	var right_v := VBoxContainer.new()
	right_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_v.add_theme_constant_override("separation", 3)
	row.add_child(right_v)

	var name_s: String = String(def.get("title", def.get("label", "物品")))
	var lbl := UI.make_label(name_s, UI.COL_LIGHT_TEXT, 12)
	lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	right_v.add_child(lbl)

	var def_id: String = String(def.get("definition_id", def.get("id", "")))
	var owned_cnt: int = _count_owned_by_def(rt, def_id)
	var badge_s: String = _shop_badge_zh(def, owned_cnt, is_reorder)
	var badge_l := UI.make_label(badge_s, Color("#4E7859") if ("当季" in badge_s or "今日" in badge_s) else UI.COL_LIGHT_DIM, 12)
	badge_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	right_v.add_child(badge_l)

	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 4)
	foot.alignment = BoxContainer.ALIGNMENT_CENTER
	right_v.add_child(foot)

	var price: int = int(def.get("reorder_price", def.get("buy_price", def.get("price", 0)))) if is_reorder else int(def.get("buy_price", def.get("price", 0)))
	var price_lbl := UI.make_label("%d 币" % price, Color("#8F5E1E"), 12)
	price_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(price_lbl)

	var already_owned_tool: bool = (not is_reorder) and _is_unique_tool_already_owned(rt, def)
	var btn_txt: String = "已拥有" if already_owned_tool else ("再购" if is_reorder else "购买")
	var act_btn := UI.PocketKeyButton.new("", btn_txt, false, "mint" if already_owned_tool else "normal", Vector2(54, 24), false, btn_txt)
	act_btn.disabled = already_owned_tool
	if not already_owned_tool:
		act_btn.pressed.connect(func() -> void:
			var res: Dictionary = reorder_item(def_id) if is_reorder else buy_item(def_id)
			_show_tx_feedback(res, "已订购" if is_reorder else "已买下")
		)
	foot.add_child(act_btn)
	(_cards_grid if _cards_grid != null else _list_vbox).add_child(card)


func _add_sell_row(it: Dictionary, baker: UgcThumbnailBaker, rt: ValleyGameplayRuntime) -> void:
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sb: StyleBox = UI.make_pixel_tile_style(Color("#FAF8F0"), Color("#D6D0C0"), Color("#FFFFFF"), 4)
	sb.content_margin_left = 7
	sb.content_margin_right = 7
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	card.add_theme_stylebox_override("panel", sb)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 7)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	card.add_child(row)

	var well := PanelContainer.new()
	well.custom_minimum_size = Vector2(46, 46)
	well.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	well.add_theme_stylebox_override("panel", UI.make_pixel_tile_style(Color("#F4EDE3"), Color("#DCD4C2"), Color("#FFFFFF"), 4))
	var art := BackpackGridView.ItemArtPreview.new(Vector2(40, 40))
	art.set_item(it, baker)
	_art_previews.append(art)
	well.add_child(art)
	row.add_child(well)

	var right_v := VBoxContainer.new()
	right_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_v.add_theme_constant_override("separation", 4)
	row.add_child(right_v)

	var title_s: String = String(it.get("title", "物品"))
	var lbl := UI.make_label(title_s, UI.COL_LIGHT_TEXT, 12)
	lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	right_v.add_child(lbl)

	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 4)
	foot.alignment = BoxContainer.ALIGNMENT_CENTER
	right_v.add_child(foot)

	var sell_p: int = int(rt.trade_service.compute_sell_price(it, rt.shop_catalog))
	var sp_lbl := UI.make_label("+%d 币" % sell_p, Color("#4E7859"), 12)
	sp_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(sp_lbl)

	var iid: String = String(it.get("item_id", ""))
	var seller_id: String = String(it.get("owner_id", "player"))
	var sell_btn := UI.PocketKeyButton.new("", "出售", false, "normal", Vector2(54, 24), false, "出售")
	sell_btn.pressed.connect(func() -> void:
		var res: Dictionary = sell_item(iid, false, seller_id)
		if not bool(res.get("ok", false)) and String(res.get("reason", "")) == "protected_item":
			_status_lbl.text = "珍贵收藏受保护"
			return
		_show_tx_feedback(res, "已售出")
	)
	foot.add_child(sell_btn)
	(_cards_grid if _cards_grid != null else _list_vbox).add_child(card)


func buy_item(def_id: String, buyer_id: String = "player") -> Dictionary:
	var rt: ValleyGameplayRuntime = _get_runtime()
	if rt == null or rt.world_session == null or rt.trade_service == null:
		return {"ok": false, "reason": "not_ready"}
	var day_s: int = int(rt.world_session.world_clock.day_serial) if rt.world_session.world_clock != null else 1
	var season: String = String(rt.last_weather_sample.get("season", "summer"))
	var w_seed: int = int(rt.world_session.world_seed)
	var loader: ValleySceneLoader = game.get("scene_loader") as ValleySceneLoader
	var res: Dictionary = rt.world_session.commit_gameplay_op(loader, float(rt.world_session.solar_hour), func() -> Dictionary:
		return rt.trade_service.buy_from_shop(
			rt.economy,
			rt.world_session.item_ledger,
			rt.shop_catalog,
			buyer_id,
			def_id,
			day_s,
			season,
			w_seed
		)
	)
	if bool(res.get("ok", false)):
		UI.play_sfx("coin", self)
		if rt.has_method("notify_tool_purchased"):
			rt.call("notify_tool_purchased", def_id)
		transaction_completed.emit("buy", res)
	refresh()
	return res


func reorder_item(def_id: String, buyer_id: String = "player") -> Dictionary:
	var rt: ValleyGameplayRuntime = _get_runtime()
	if rt == null or rt.world_session == null or rt.trade_service == null:
		return {"ok": false, "reason": "not_ready"}
	var day_s: int = int(rt.world_session.world_clock.day_serial) if rt.world_session.world_clock != null else 1
	var loader: ValleySceneLoader = game.get("scene_loader") as ValleySceneLoader
	var res: Dictionary = rt.world_session.commit_gameplay_op(loader, float(rt.world_session.solar_hour), func() -> Dictionary:
		return rt.trade_service.reorder_item(
			rt.economy,
			rt.world_session.item_ledger,
			rt.shop_catalog,
			buyer_id,
			def_id,
			day_s
		)
	)
	if bool(res.get("ok", false)):
		UI.play_sfx("coin", self)
		transaction_completed.emit("reorder", res)
	refresh()
	return res


func sell_item(item_id: String, confirm_protected: bool = false, seller_id: String = "player") -> Dictionary:
	var rt: ValleyGameplayRuntime = _get_runtime()
	if rt == null or rt.world_session == null or rt.trade_service == null:
		return {"ok": false, "reason": "not_ready"}
	var loader: ValleySceneLoader = game.get("scene_loader") as ValleySceneLoader
	var res: Dictionary = rt.world_session.commit_gameplay_op(loader, float(rt.world_session.solar_hour), func() -> Dictionary:
		return rt.trade_service.sell_item(
			rt.economy,
			rt.world_session.item_ledger,
			seller_id,
			item_id,
			confirm_protected,
			rt.shop_catalog,
			rt.item_policy
		)
	)
	if bool(res.get("ok", false)):
		UI.play_sfx("coin", self)
		transaction_completed.emit("sell", res)
	refresh()
	return res


func _is_furniture_tx_item(it: Dictionary) -> bool:
	if it.is_empty():
		return false
	var ik: String = String(it.get("kind", "")).strip_edges().to_lower()
	if ik in ["furniture", "decor", "placeable", "lighting", "seating"]:
		return true
	return not (ik in ["tool", "seed", "ingredient", "pantry", "fish", "fruit", "food", "tea", "dish", "drink", "book", ""])


func _on_go_decorate_pressed() -> void:
	if _go_decorate_btn != null:
		_go_decorate_btn.visible = false
	closed.emit()
	if game == null:
		return
	var wb = game.get("workbench")
	var hud = game.get("pocket_hud")
	if wb != null:
		if game.has_method("_sync_workbench_formal_decor_contract"):
			game.call("_sync_workbench_formal_decor_contract")
		wb.set_workbench_open(true)
		if hud != null and hud.has_method("sync_all_state"):
			hud.call("sync_all_state")


func _show_tx_feedback(res: Dictionary, ok_msg: String) -> void:
	if bool(res.get("ok", false)):
		var bought_it: Dictionary = res.get("item", {}) as Dictionary if res.get("item", null) is Dictionary else {}
		if _is_furniture_tx_item(bought_it):
			_status_lbl.text = "已收入家装袋"
			if _go_decorate_btn != null:
				_go_decorate_btn.visible = true
		else:
			_status_lbl.text = ok_msg
	else:
		var reason: String = String(res.get("reason", ""))
		match reason:
			"insufficient_funds":
				_status_lbl.text = "风铃币不足"
			"backpack_full":
				_status_lbl.text = "口袋已满"
			"not_unlocked":
				_status_lbl.text = "尚未收录"
			_:
				_status_lbl.text = "暂时无法成交"
	var hud = game.get("pocket_hud") if game != null else null
	if hud != null and hud.has_method("sync_top_bar"):
		hud.call("sync_top_bar")
