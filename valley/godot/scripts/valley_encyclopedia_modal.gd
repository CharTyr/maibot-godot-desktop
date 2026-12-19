extends PanelContainer
class_name ValleyEncyclopediaModal
## Mai Valley · Island-Wide Shared Fish Encyclopedia Modal
## Displays all fish species, discovery stats, first catcher, max length record (cm), and representative specimen.

const UI = preload("res://scripts/valley_pocket_ui_theme.gd")
const BackpackGridView = preload("res://scripts/valley_backpack_grid_view.gd")

signal closed

var game: Control = null
var _title_lbl: Label = null
var _progress_lbl: Label = null
var _grid: GridContainer = null
var _detail_panel: PanelContainer = null
var _detail_vbox: VBoxContainer = null
var _selected_species_id: String = ""
var _art_previews: Array[Control] = []
var _bound_baker: UgcThumbnailBaker = null


class FishSilhouetteControl extends Control:
	var profile: String = "plump"

	func _init(p_profile: String = "plump") -> void:
		profile = p_profile.strip_edges().to_lower()
		custom_minimum_size = Vector2(34, 24)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var col := Color("#8A8172")
		var hi := Color("#A59C8C")
		match profile:
			"sleek", "long":
				# Slender streamlined predator / eel silhouette
				draw_rect(Rect2(6, 10, 20, 5), col, true)
				draw_rect(Rect2(10, 8, 12, 9), col, true)
				draw_rect(Rect2(2, 7, 4, 4), col, true)
				draw_rect(Rect2(2, 14, 4, 4), col, true)
				draw_rect(Rect2(25, 11, 4, 3), col, true)
				draw_rect(Rect2(23, 11, 2, 2), hi, true)
			"broad":
				# Deep-bodied carp / bream silhouette with flowing fins
				draw_rect(Rect2(9, 6, 14, 13), col, true)
				draw_rect(Rect2(7, 8, 19, 9), col, true)
				draw_rect(Rect2(13, 3, 7, 3), col, true)
				draw_rect(Rect2(13, 19, 6, 3), col, true)
				draw_rect(Rect2(2, 6, 5, 13), col, true)
				draw_rect(Rect2(25, 10, 4, 5), col, true)
				draw_rect(Rect2(23, 10, 2, 2), hi, true)
			_:
				# Plump round crucian / sunfish silhouette
				draw_rect(Rect2(9, 7, 15, 10), col, true)
				draw_rect(Rect2(12, 5, 9, 14), col, true)
				draw_rect(Rect2(3, 8, 5, 8), col, true)
				draw_rect(Rect2(24, 9, 4, 6), col, true)
				draw_rect(Rect2(22, 10, 2, 2), hi, true)


func _init() -> void:
	name = "ValleyEncyclopediaModal"
	visible = false
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_theme_stylebox_override("panel", UI.make_shell_style(false, 14, 14, 12))
	anchor_left = 0.5
	anchor_right = 0.5
	anchor_top = 0.5
	anchor_bottom = 0.5
	offset_left = -296.0
	offset_right = 296.0
	offset_top = -230.0
	offset_bottom = 230.0
	pivot_offset = Vector2(296.0, 230.0)

	var root_v := VBoxContainer.new()
	root_v.add_theme_constant_override("separation", 8)
	add_child(root_v)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	head.alignment = BoxContainer.ALIGNMENT_CENTER
	root_v.add_child(head)

	var ic := TextureRect.new()
	ic.custom_minimum_size = Vector2(24, 24)
	ic.texture = UI.get_icon("fish", UI.COL_LIGHT_TEXT, 24)
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	head.add_child(ic)

	_title_lbl = UI.make_label("全岛鱼类图鉴", UI.COL_LIGHT_TEXT, 24)
	_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	head.add_child(_title_lbl)

	_progress_lbl = UI.make_label("已收录 0 / 0", UI.COL_LIGHT_DIM, 12)
	head.add_child(_progress_lbl)

	var close_btn := UI.PocketKeyButton.new("close", "关闭图鉴", false, "normal", Vector2(68, 30), false, "关闭")
	close_btn.pressed.connect(func() -> void: closed.emit())
	head.add_child(close_btn)

	var lcd := UI.PocketLcdPanel.new(false, 10, 10, 8)
	lcd.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_v.add_child(lcd)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lcd.add_child(scroll)

	_grid = GridContainer.new()
	_grid.columns = 2
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("h_separation", 8)
	_grid.add_theme_constant_override("v_separation", 8)
	scroll.add_child(_grid)

	_detail_panel = UI.PocketLcdPanel.new(false, 8, 10, 8)
	_detail_panel.visible = false
	root_v.add_child(_detail_panel)

	_detail_vbox = VBoxContainer.new()
	_detail_vbox.add_theme_constant_override("separation", 4)
	_detail_panel.add_child(_detail_vbox)


func setup(p_game: Control) -> void:
	game = p_game


func adapt_to_viewport(win_sz: Vector2) -> void:
	var compact: bool = win_sz.x <= 760.0 or win_sz.y <= 480.0
	var max_hw: float = maxf(180.0, floorf((win_sz.x - 16.0) * 0.5))
	var max_hh: float = maxf(120.0, floorf((win_sz.y - 16.0) * 0.5))
	var half_w: float = minf(296.0, max_hw)
	var half_h: float = minf(230.0, max_hh)
	offset_left = -half_w
	offset_right = half_w
	offset_top = -half_h
	offset_bottom = half_h
	pivot_offset = Vector2(half_w, half_h)
	if _title_lbl != null:
		_title_lbl.add_theme_font_size_override("font_size", 12 if compact else 24)
	if _grid != null:
		_grid.columns = 1 if compact else 2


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


func _find_caught_item_for_species(rt: ValleyGameplayRuntime, species_id: String) -> Dictionary:
	if rt == null or rt.world_session == null or rt.world_session.item_ledger == null:
		return {}
	var ledger = rt.world_session.item_ledger
	var want_l: String = species_id.strip_edges().to_lower()
	for ik in ledger.items.keys():
		var it: Dictionary = ledger.items[ik] as Dictionary
		if String(it.get("kind", "")).to_lower() != "fish":
			continue
		var st: Dictionary = it.get("state", {}) if it.get("state", null) is Dictionary else {}
		var sid: String = String(st.get("species_id", String(it.get("definition_id", "")).trim_prefix("fish_"))).to_lower()
		if sid == want_l:
			return it.duplicate(true)
	return {}


func _rebuild_detail_drawer(rt: ValleyGameplayRuntime, all_sp: Array[Dictionary], baker: UgcThumbnailBaker) -> void:
	if _detail_panel == null or _detail_vbox == null:
		return
	for ch in _detail_vbox.get_children():
		_detail_vbox.remove_child(ch)
		ch.queue_free()
	if _selected_species_id.is_empty():
		_detail_panel.visible = false
		return
	var sp_found: Dictionary = {}
	for sp in all_sp:
		if String(sp.get("species_id", sp.get("id", ""))) == _selected_species_id:
			sp_found = sp
			break
	var rec: Dictionary = rt.encyclopedia.get_entry(_selected_species_id)
	if sp_found.is_empty() or rec.is_empty():
		_detail_panel.visible = false
		return

	_detail_panel.visible = true
	var top_h := HBoxContainer.new()
	top_h.add_theme_constant_override("separation", 8)
	top_h.alignment = BoxContainer.ALIGNMENT_CENTER
	_detail_vbox.add_child(top_h)

	var fid_d: String = _selected_species_id if _selected_species_id.begins_with("fish_") else ("fish_" + _selected_species_id)
	var fvar_d: String = String(rec.get("best_pattern_variant", (rec.get("representative_specimen", {}) as Dictionary).get("pattern_variant", "normal")))
	var art_d := BackpackGridView.ItemArtPreview.new(Vector2(44, 44))
	art_d.set_item({
		"definition_id": fid_d,
		"kind": "fish",
		"block_id": fid_d,
		"variant": fvar_d,
		"state": {"species_id": _selected_species_id, "pattern_variant": fvar_d},
	}, baker)
	_art_previews.append(art_d)
	top_h.add_child(art_d)

	var info_v := VBoxContainer.new()
	info_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_v.add_theme_constant_override("separation", 2)
	top_h.add_child(info_v)

	var max_cm_d: float = float(rec.get("max_length_mm", 0)) / 10.0
	var title_r := UI.make_label("%s · 最大 %.1f cm · 钓获 %d 次" % [String(sp_found.get("name_zh", _selected_species_id)), max_cm_d, int(rec.get("catch_count", 1))], UI.COL_LIGHT_TEXT, 12)
	title_r.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	info_v.add_child(title_r)

	var desc_s: String = String(sp_found.get("description_zh", "栖息在MaiValley水域的鱼种。"))
	var desc_l := UI.make_label(desc_s, UI.COL_LIGHT_DIM, 12)
	desc_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info_v.add_child(desc_l)

	var w_d: Dictionary = sp_found.get("weights", {}) if sp_found.get("weights", null) is Dictionary else {}
	var badge_s: String = "活跃：%s · %s · %s" % [
		_water_label(w_d.get("terrain", {})),
		_top_weight_zh(w_d.get("season", {}), {"spring": "春", "summer": "夏", "autumn": "秋", "winter": "冬"}, "四季"),
		_top_weight_zh(w_d.get("time", {}), {"dawn": "清晨", "day": "白昼", "dusk": "黄昏", "night": "入夜"}, "全天"),
	]
	info_v.add_child(UI.make_label(badge_s, Color("#4E7859"), 12))

	var foot_h := HBoxContainer.new()
	foot_h.add_theme_constant_override("separation", 6)
	foot_h.alignment = BoxContainer.ALIGNMENT_CENTER
	_detail_vbox.add_child(foot_h)

	var seen_v: Array = rec.get("variants_seen", []) if rec.get("variants_seen", null) is Array else []
	var var_row := HBoxContainer.new()
	var_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var_row.add_theme_constant_override("separation", 6)
	foot_h.add_child(var_row)
	var_row.add_child(UI.make_label("变异：", UI.COL_LIGHT_DIM, 12))
	for vp in [["albino", "月白", Color("#ECE7DA")], ["melanistic", "墨影", Color("#5B5754")], ["gold", "流金", Color("#E4B64D")], ["spotted", "星斑", Color("#73A69E")]]:
		var vk: String = String(vp[0])
		var got_v: bool = seen_v.has(vk)
		var dot := ColorRect.new()
		dot.custom_minimum_size = Vector2(8, 8)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		dot.color = (vp[2] as Color) if got_v else Color("#CFC7B8")
		var_row.add_child(dot)
		var_row.add_child(UI.make_label(String(vp[1]), UI.COL_LIGHT_TEXT if got_v else Color("#A59C8C"), 12))

	var owned_fish: Dictionary = _find_caught_item_for_species(rt, _selected_species_id)
	var rep_id: String = String(rec.get("representative_item_id", ""))
	var is_already_rep: bool = (not owned_fish.is_empty()) and String(owned_fish.get("item_id", "")) == rep_id
	var rep_btn := UI.PocketKeyButton.new("", "设为本鱼种代表标本", false, "normal", Vector2(92, 26), false, "已是代表鱼" if is_already_rep else "设为代表鱼")
	rep_btn.disabled = owned_fish.is_empty() or is_already_rep
	rep_btn.pressed.connect(func() -> void:
		if owned_fish.is_empty() or rt.world_session == null:
			return
		var f_iid: String = String(owned_fish.get("item_id", ""))
		var f_st: Dictionary = owned_fish.get("state", {}) if owned_fish.get("state", null) is Dictionary else {}
		var spec_d: Dictionary = {
			"species_id": _selected_species_id,
			"species_name": String(sp_found.get("name_zh", _selected_species_id)),
			"pattern_variant": String(f_st.get("pattern_variant", "normal")),
			"length_mm": int(f_st.get("length_mm", 200)),
		}
		var sl = game.get("scene_loader") if game != null else null
		var r_rep: Dictionary = rt.world_session.commit_gameplay_op(sl, float(rt.world_session.solar_hour), func() -> Dictionary:
			return rt.encyclopedia.set_representative(_selected_species_id, f_iid, spec_d, owned_fish, rt.world_session.item_ledger, "player")
		)
		if bool(r_rep.get("ok", false)):
			UI.play_sfx("success", self)
			refresh()
	)
	foot_h.add_child(rep_btn)


func refresh() -> void:
	if _grid == null:
		return
	_art_previews.clear()
	for ch in _grid.get_children():
		_grid.remove_child(ch)
		ch.queue_free()

	var rt: ValleyGameplayRuntime = game.get("gameplay_runtime") as ValleyGameplayRuntime if game != null else null
	if rt == null or rt.fish_generator == null or rt.encyclopedia == null:
		_grid.add_child(UI.make_label("图鉴尚未整理完成", UI.COL_LIGHT_DIM, 12))
		if _detail_panel != null:
			_detail_panel.visible = false
		return

	var wb = game.get("workbench") if game != null else null
	var baker: UgcThumbnailBaker = wb.thumb_baker if (wb != null and wb.get("thumb_baker") != null) else null
	_bind_baker(baker)

	var all_sp: Array[Dictionary] = rt.fish_generator.list_species()
	var stats: Dictionary = rt.encyclopedia.get_completion_stats(all_sp.size())
	_progress_lbl.text = "已收录 %d / %d" % [int(stats.get("discovered", 0)), int(stats.get("total", all_sp.size()))]

	var known_items: Array = []
	for sp_b in all_sp:
		var sp_id_b: String = String(sp_b.get("species_id", sp_b.get("id", "")))
		var rec_b: Dictionary = rt.encyclopedia.get_entry(sp_id_b)
		if not rec_b.is_empty():
			if _selected_species_id.is_empty():
				_selected_species_id = sp_id_b
			var fid: String = sp_id_b if sp_id_b.begins_with("fish_") else ("fish_" + sp_id_b)
			var fvar: String = String(rec_b.get("best_pattern_variant", "default"))
			known_items.append({
				"definition_id": fid,
				"kind": "fish",
				"block_id": fid,
				"variant": fvar,
				"state": {"species_id": sp_id_b, "pattern_variant": fvar},
			})
	BackpackGridView.ensure_items_baked(baker, known_items)

	var hud = game.get("pocket_hud")
	for sp in all_sp:
		var sp_id: String = String(sp.get("species_id", sp.get("id", "")))
		var rec: Dictionary = rt.encyclopedia.get_entry(sp_id)
		var known: bool = not rec.is_empty()
		var is_sel: bool = known and (sp_id == _selected_species_id)

		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var fill_c: Color = Color("#F1F7F1") if is_sel else (Color("#FAF6EB") if known else Color("#ECE6D6"))
		var edge_c: Color = UI.COL_CORAL if is_sel else (Color("#7EA386") if known else UI.COL_LIGHT_LCD_RULE)
		var sb: StyleBox = UI.make_pixel_tile_style(fill_c, edge_c, UI.COL_LIGHT_KEY_HI, 6)
		sb.content_margin_left = 8
		sb.content_margin_right = 8
		sb.content_margin_top = 6
		sb.content_margin_bottom = 6
		card.add_theme_stylebox_override("panel", sb)
		if known:
			card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			var cap_sid: String = sp_id
			card.gui_input.connect(func(ev: InputEvent) -> void:
				if ev is InputEventMouseButton and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT and (ev as InputEventMouseButton).pressed:
					_selected_species_id = cap_sid
					UI.play_sfx("tab", self)
					refresh()
			)

		var hbox := HBoxContainer.new()
		hbox.add_theme_constant_override("separation", 8)
		hbox.alignment = BoxContainer.ALIGNMENT_CENTER
		hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(hbox)

		if known and baker != null:
			var fid2: String = sp_id if sp_id.begins_with("fish_") else ("fish_" + sp_id)
			var fvar2: String = String(rec.get("best_pattern_variant", "default"))
			var art := BackpackGridView.ItemArtPreview.new(Vector2(34, 34))
			art.mouse_filter = Control.MOUSE_FILTER_IGNORE
			art.set_item({
				"definition_id": fid2,
				"kind": "fish",
				"block_id": fid2,
				"variant": fvar2,
				"state": {"species_id": sp_id, "pattern_variant": fvar2},
			}, baker)
			_art_previews.append(art)
			hbox.add_child(art)
		else:
			var sil := FishSilhouetteControl.new(String(sp.get("body_profile", "plump")))
			hbox.add_child(sil)

		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_theme_constant_override("separation", 2)
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hbox.add_child(col)

		var title_s: String = String(sp.get("name_zh", "未知鱼种")) if known else "未遇见"
		var t_lbl := UI.make_label(title_s, UI.COL_LIGHT_TEXT if known else UI.COL_LIGHT_DIM, 12)
		t_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(t_lbl)

		if known:
			var max_cm: float = float(rec.get("max_length_mm", 0)) / 10.0
			var first_id: String = String(rec.get("first_actor_id", rec.get("first_catcher", "")))
			var catcher_zh: String = first_id
			if first_id == "player":
				catcher_zh = String(rt.onboarding.player_name) if (rt.onboarding != null and not String(rt.onboarding.player_name).is_empty()) else "我"
			elif hud != null and hud.has_method("_char_display_name") and not first_id.is_empty():
				catcher_zh = String(hud.call("_char_display_name", first_id))
			var sub_s: String = "最大 %.1f cm" % max_cm if catcher_zh.is_empty() else ("最大 %.1f cm · 首钓 %s" % [max_cm, catcher_zh])
			var s_lbl := UI.make_label(sub_s, UI.COL_LIGHT_DIM, 12)
			s_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			col.add_child(s_lbl)
		else:
			var w_dict: Dictionary = (sp.get("weights", {}) as Dictionary).get("terrain", {}) if sp.get("weights", null) is Dictionary else {}
			var water_zh: String = _water_label(w_dict if not w_dict.is_empty() else sp.get("waters", []))
			var w_lbl := UI.make_label("出没于%s" % water_zh, UI.COL_LIGHT_DIM, 12)
			w_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			col.add_child(w_lbl)

		_grid.add_child(card)

	_rebuild_detail_drawer(rt, all_sp, baker)


static func _top_weight_zh(weights: Variant, label_map: Dictionary, fallback: String) -> String:
	if not (weights is Dictionary) or (weights as Dictionary).is_empty():
		return fallback
	var d: Dictionary = weights as Dictionary
	var best_k: String = ""
	var best_v: float = -1.0
	for k in d.keys():
		var v: float = float(d[k])
		if v > best_v:
			best_v = v
			best_k = String(k).to_lower()
	return String(label_map.get(best_k, fallback))


static func _water_label(waters: Variant) -> String:
	if waters is Dictionary and not (waters as Dictionary).is_empty():
		var best_k: String = ""
		var best_w: float = -1.0
		for wk in (waters as Dictionary).keys():
			var wv: float = float((waters as Dictionary)[wk])
			if wv > best_w:
				best_w = wv
				best_k = String(wk).to_lower()
		return _water_label([best_k])
	if waters is Array and not (waters as Array).is_empty():
		var w0: String = String((waters as Array)[0]).to_lower()
		match w0:
			"pond":
				return "池塘"
			"river":
				return "溪流"
			"waterfall":
				return "瀑布"
			"coast", "sea":
				return "海湾"
	return "岛上水域"
