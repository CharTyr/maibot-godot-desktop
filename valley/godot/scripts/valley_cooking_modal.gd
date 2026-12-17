extends PanelContainer
class_name ValleyCookingModal
## Mai Valley · Consumer Cooking Panel (篝火 / 灶台)
## Shows camp or stove recipes with real 3D thumbnails and live item_ledger ingredient counts.

const UI = preload("res://scripts/valley_pocket_ui_theme.gd")
const BackpackGridView = preload("res://scripts/valley_backpack_grid_view.gd")

signal closed
signal cooking_started(recipe_id: String, station_uid: String)

var game: Control = null
var station_uid: String = ""
var station_kind: String = "kitchen" # "campfire" | "kitchen"
var _title_lbl: Label = null
var _status_lbl: Label = null
var _list_vbox: VBoxContainer = null
var _art_previews: Array[Control] = []
var _bound_baker: UgcThumbnailBaker = null


func _init() -> void:
	name = "ValleyCookingModal"
	visible = false
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_theme_stylebox_override("panel", UI.make_shell_style(false, 14, 14, 12))
	anchor_left = 0.5
	anchor_right = 0.5
	anchor_top = 0.5
	anchor_bottom = 0.5
	offset_left = -268.0
	offset_right = 268.0
	offset_top = -188.0
	offset_bottom = 188.0
	pivot_offset = Vector2(268.0, 188.0)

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
	ic.texture = UI.get_icon("tea", UI.COL_LIGHT_TEXT, 24)
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	head.add_child(ic)

	_title_lbl = UI.make_label("露营篝火", UI.COL_LIGHT_TEXT, 24)
	_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_title_lbl)

	var close_btn := UI.PocketKeyButton.new("close", "关闭", false, "normal", Vector2(64, 30), false, "关闭")
	close_btn.pressed.connect(func() -> void: closed.emit())
	head.add_child(close_btn)

	_status_lbl = UI.make_label("备齐口袋食材即可下锅", UI.COL_LIGHT_DIM, 12)
	root_v.add_child(_status_lbl)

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


func open_for_station(p_uid: String, p_kind: String) -> void:
	station_uid = p_uid
	station_kind = p_kind if not p_kind.is_empty() else "kitchen"
	if _title_lbl != null:
		_title_lbl.text = "露营篝火" if station_kind == "campfire" else "厨房灶台"
	refresh()


func adapt_to_viewport(win_sz: Vector2) -> void:
	var compact: bool = win_sz.x <= 760.0 or win_sz.y <= 480.0
	var max_hw: float = maxf(180.0, floorf((win_sz.x - 16.0) * 0.5))
	var max_hh: float = maxf(120.0, floorf((win_sz.y - 16.0) * 0.5))
	var half_w: float = minf(268.0, max_hw)
	var half_h: float = minf(188.0, max_hh)
	offset_left = -half_w
	offset_right = half_w
	offset_top = -half_h
	offset_bottom = half_h
	pivot_offset = Vector2(half_w, half_h)
	if _title_lbl != null:
		_title_lbl.add_theme_font_size_override("font_size", 12 if compact else 24)


func _get_runtime() -> ValleyGameplayRuntime:
	if game == null:
		return null
	return game.get("gameplay_runtime") as ValleyGameplayRuntime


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


func _collect_available_items(rt: ValleyGameplayRuntime) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if rt == null or rt.world_session == null or rt.world_session.item_ledger == null:
		return out
	var ledger = rt.world_session.item_ledger
	var holders: Array[String] = ["player"]
	if game != null:
		var cmd_cid: String = String(game.get("command_resident_id")).strip_edges().to_lower()
		if not cmd_cid.is_empty() and not holders.has(cmd_cid):
			holders.append(cmd_cid)
	var sl = game.get("scene_loader") if game != null else null
	if sl != null:
		for act in sl.resident_actors:
			if is_instance_valid(act):
				var cl: String = act.char_id.strip_edges().to_lower()
				if not cl.is_empty() and not holders.has(cl):
					holders.append(cl)
	var seen: Dictionary = {}
	for hid in holders:
		for it in ledger.get_backpack_items_for(hid):
			var iid: String = String(it.get("item_id", ""))
			if not seen.has(iid):
				seen[iid] = true
				out.append(it)
	return out


func _count_matching_ingredient(rule: Dictionary, items: Array[Dictionary]) -> int:
	var n: int = 0
	for it in items:
		var st: Dictionary = it.get("state", {}) if it.get("state", null) is Dictionary else {}
		if not String(st.get("reserved_by_dish", "")).strip_edges().is_empty():
			continue
		var loc: Dictionary = it.get("location", {}) if it.get("location", null) is Dictionary else {}
		if String(loc.get("kind", "")) == "listed":
			continue
		var it_kind: String = String(it.get("kind", "")).strip_edges().to_lower()
		var it_cat: String = String(it.get("category", st.get("category", ""))).strip_edges().to_lower()
		var it_def: String = String(it.get("definition_id", "")).strip_edges().to_lower()
		var it_sp: String = String(st.get("species_id", "")).strip_edges().to_lower()
		if rule.has("kind") and it_kind != String(rule["kind"]).to_lower():
			continue
		if rule.has("category") and it_cat != String(rule["category"]).to_lower() and it_kind != String(rule["category"]).to_lower():
			continue
		if rule.has("def_id"):
			var wd: String = String(rule["def_id"]).to_lower()
			if it_def != wd and it_def != ("pantry_" + wd) and it_sp != wd:
				continue
		if rule.has("species_id") and it_sp != String(rule["species_id"]).to_lower():
			continue
		if it_kind == "fish":
			if bool(st.get("protected", false)):
				continue
			if bool(rule.get("edible_only", true)) and not bool(st.get("edible", true)):
				continue
		n += 1
	return n


func refresh() -> void:
	if _list_vbox == null:
		return
	_art_previews.clear()
	for ch in _list_vbox.get_children():
		_list_vbox.remove_child(ch)
		ch.queue_free()

	var rt: ValleyGameplayRuntime = _get_runtime()
	if rt == null or rt.cooking == null:
		_list_vbox.add_child(UI.make_label("灶火正在准备", UI.COL_LIGHT_DIM, 12))
		return

	var wb = game.get("workbench") if game != null else null
	var baker: UgcThumbnailBaker = wb.thumb_baker if (wb != null and wb.get("thumb_baker") != null) else null
	_bind_baker(baker)

	var all_recipes: Array[Dictionary] = rt.cooking.list_recipes()
	var shown: Array[Dictionary] = []
	for rec in all_recipes:
		if station_kind == "campfire":
			if String(rec.get("station", "")) != "campfire" and not bool(rec.get("camp_friendly", false)):
				continue
		shown.append(rec)

	if shown.is_empty():
		_list_vbox.add_child(UI.make_label("暂无可烹制菜谱", UI.COL_LIGHT_DIM, 12))
		return

	var avail_items: Array[Dictionary] = _collect_available_items(rt)
	var bake_items: Array = []
	for rec in shown:
		bake_items.append({
			"kind": "tea" if bool(rec.get("is_drink", false)) else "food",
			"definition_id": "dish_" + String(rec.get("id", "")),
			"block_id": String(rec.get("block_id", "prop_bread_basket")),
			"variant": "default",
			"state": {"recipe_id": String(rec.get("id", ""))},
		})
	BackpackGridView.ensure_items_baked(baker, bake_items)

	var busy: bool = rt.cooking.is_station_occupied(station_uid)
	if busy:
		_status_lbl.text = "炉灶上正在慢火烹煮中"
	else:
		_status_lbl.text = "备齐口袋食材即可下锅"

	var used_coral_cta: bool = false
	for idx in range(shown.size()):
		var rec: Dictionary = shown[idx]
		var preview_it: Dictionary = bake_items[idx]
		var rid: String = String(rec.get("id", ""))
		var ing_rules: Array = rec.get("ingredients", []) as Array if rec.get("ingredients", null) is Array else []
		var ing_parts: Array[String] = []
		var all_ok: bool = not busy
		for rv in ing_rules:
			if not (rv is Dictionary):
				continue
			var r_d: Dictionary = rv
			var need_c: int = maxi(1, int(r_d.get("count", 1)))
			var have_c: int = _count_matching_ingredient(r_d, avail_items)
			if have_c < need_c:
				all_ok = false
			ing_parts.append("%s %d/%d" % [String(r_d.get("label_zh", "食材")), mini(have_c, need_c), need_c])

		var row := HBoxContainer.new()
		row.custom_minimum_size = Vector2(0, 52)
		row.add_theme_constant_override("separation", 8)
		row.alignment = BoxContainer.ALIGNMENT_CENTER

		var art := BackpackGridView.ItemArtPreview.new(Vector2(40, 40))
		art.set_item(preview_it, baker)
		_art_previews.append(art)
		row.add_child(art)

		var mid_v := VBoxContainer.new()
		mid_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mid_v.add_theme_constant_override("separation", 2)
		row.add_child(mid_v)

		var servings_n: int = maxi(1, int(rec.get("servings", 1)))
		var title_text: String = "%s · %d份" % [String(rec.get("name_zh", rid)), servings_n]
		var name_lbl := UI.make_label(title_text, UI.COL_LIGHT_TEXT, 12)
		name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		mid_v.add_child(name_lbl)

		var flavor_s: String = String(rec.get("flavor_zh", "")).strip_edges()
		if not flavor_s.is_empty():
			var fl_lbl := UI.make_label(flavor_s, UI.COL_LIGHT_DIM, 12)
			fl_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			mid_v.add_child(fl_lbl)

		var ing_lbl := UI.make_label(" · ".join(ing_parts), Color("#4E7859") if all_ok else UI.COL_LIGHT_DIM, 12)
		ing_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		mid_v.add_child(ing_lbl)

		var btn_tone: String = "normal"
		if all_ok:
			if not used_coral_cta:
				btn_tone = "coral"
				used_coral_cta = true
			else:
				btn_tone = "mint"
		var cook_btn := UI.PocketKeyButton.new(
			"",
			"开始烹制",
			false,
			btn_tone,
			Vector2(64, 30),
			false,
			"烹煮中" if busy else ("下锅" if all_ok else "缺料")
		)
		cook_btn.disabled = not all_ok
		cook_btn.pressed.connect(func() -> void:
			var res: Dictionary = rt.start_player_cooking(rid, station_uid)
			if bool(res.get("ok", false)):
				UI.play_sfx("success", self)
				cooking_started.emit(rid, station_uid)
				closed.emit()
			else:
				_status_lbl.text = String(res.get("reason_zh", "材料还不够"))
				refresh()
		)
		row.add_child(cook_btn)
		_list_vbox.add_child(row)
