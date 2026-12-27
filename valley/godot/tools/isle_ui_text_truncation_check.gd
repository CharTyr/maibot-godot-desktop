extends SceneTree
## Multi-resolution UI text truncation, fit_text_px width-invariant, and silent draw_text clipping regression gate.

const MainScript = preload("res://scripts/main_valley_v3.gd")
const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const MakerScript = preload("res://scripts/valley_character_maker.gd")

var _passed: int = 0
var _failed: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_passed += 1
		print("[PASS] ", label)
	else:
		_failed += 1
		printerr("[FAIL] ", label, (" :: " + detail) if not detail.is_empty() else "")


func _wait_frames(n: int) -> void:
	for _i in range(n):
		await process_frame


func _set_res(ui: Node, win_sz: Vector2i, ui_sz: Vector2) -> void:
	root.size = win_sz
	await _wait_frames(2)
	if ui.has_method("_sync_viewport_layout"):
		ui.call("_sync_viewport_layout")
	await _wait_frames(1)
	if ui.ui_sub_viewport != null:
		ui.ui_sub_viewport.size = Vector2i(int(ui_sz.x), int(ui_sz.y))
	await _wait_frames(1)


func _force_draw_tree(n: Node) -> void:
	if n is CanvasItem and (n as CanvasItem).visible:
		(n as CanvasItem).queue_redraw()
	for ch in n.get_children():
		_force_draw_tree(ch)


func _audit_screen(tag: String, node: Node, ui_sz: Vector2) -> Array[Dictionary]:
	if node == null or not is_instance_valid(node):
		return []
	if node is Control:
		(node as Control).size = ui_sz
		if node.get("_layout_dirty") != null:
			node.set("_layout_dirty", true)
		if node.has_method("_compute_layout"):
			node.call("_compute_layout")
	M.truncation_audit_hits.clear()
	M.truncation_audit_tag = tag
	M.truncation_audit_enabled = true
	_force_draw_tree(node)
	await process_frame
	await process_frame
	M.truncation_audit_enabled = false
	var hits: Array[Dictionary] = []
	for h in M.truncation_audit_hits:
		hits.append(h as Dictionary)
	M.truncation_audit_hits.clear()
	return hits


func _keys_fit(surface: Control, keys: Dictionary, board: Rect2 = Rect2()) -> bool:
	var bounds := Rect2(Vector2.ZERO, surface.size)
	var occupied: Array[Rect2] = []
	if board.has_area():
		occupied.append(board)
	for key in keys:
		var r: Rect2 = keys[key]
		if not bounds.encloses(r) or not r.has_area():
			printerr(key, " outside ", bounds, " at ", r)
			return false
		for other in occupied:
			if other.intersects(r):
				printerr(key, " overlaps ", other, " at ", r)
				return false
		occupied.append(r)
	return true


func _compact_studio(k: Node, maker: RefCounted, viewport: Vector2) -> void:
	var ui = k.ui_root
	await _set_res(ui, Vector2i(viewport), viewport)
	ui.open_character_studio(maker, k._get_player_base_recipe(), "麦麦", false, null, "onboarding", true)
	var cs = ui.character_studio
	cs.adapt_to_viewport(viewport)
	await _wait_frames(4)
	var panel := Rect2(Vector2.ZERO, viewport)
	_check(panel.encloses(cs.get_rect()) and panel.encloses(cs.confirm.get_global_rect()) and panel.encloses(cs._btn_close.get_global_rect()), "Studio header and footer %s" % viewport, str(cs.get_rect()))
	for tab in [0, 1, 2]:
		cs._set_tab(tab)
		await _wait_frames(2)
		cs._style_canvas._rebuild_items()
		_check(_keys_fit(cs._style_canvas, cs._style_canvas.hit_map), "Studio tab %d keys fit %s" % [tab, viewport])
	cs._set_tab(3)
	await _wait_frames(3)
	var paint_keys: Dictionary = cs._paint_page.hit_map
	for part in cs.book.LAYERS:
		var key: Rect2 = paint_keys["lay_" + part]
		var min_width := 36.0 if part in cs.GROOMING_PAINT_LAYERS else 24.0
		_check(key.size.x >= min_width, "Studio %s layer width %s" % [part, viewport], str(key))
	for color in [Color.RED, Color.BLUE, Color.GREEN, Color.YELLOW, Color.WHITE]:
		cs._recent.push_back(color)
	for layer in cs.book.LAYERS:
		cs._layer = layer
		cs._paint_page._layout_all()
		var keys: Dictionary = cs._paint_page.hit_map
		_check(keys.has("rec_4") and keys.has("chip_19") and _keys_fit(cs._paint_page, keys, cs._board.get_rect()), "Studio %s paint keys and palette %s" % [layer, viewport])
	ui.close_all_modals(true)


func _run() -> void:
	for icon in ["paint_brush", "paint_line", "paint_fill", "paint_pick", "paint_mirror", "paint_eraser", "wear_back", "hair_bow"]:
		var rows: Array = M.EXTRA_PIXEL_ICONS_12[icon]
		_check(rows.size() == 12 and rows.all(func(row): return row.length() == 12) and M.get_duotone_icon(icon, 12) != null, "Pixel icon fits 12x12 " + icon)
	# 1. Core fit_text_px invariant: fitted string NEVER exceeds max_px (catches spacing_glyph +1px bug)
	var samples := [
		"hat_straw_ribbon",
		"全服饰选搭 · 全部款式可用",
		"1,200G",
		"金秋南瓜蔬菜咖喱",
		"金色麦穗",
		"双层承物台面 · 抽屉暗格 · 圆拱顶",
	]
	var fit_ok := true
	var fit_err := ""
	for s in samples:
		for mx in [24.0, 38.0, 46.0, 48.0, 50.0, 62.0, 70.0, 94.0, 126.0, 143.0]:
			var fitted := M.fit_text_px(s, mx, 12)
			var fw := M.measure_text_px(fitted, 12)
			if fw > mx + 0.01:
				fit_ok = false
				fit_err = "s='%s' mx=%.1f fitted='%s' fw=%.1f" % [s, mx, fitted, fw]
				break
		if not fit_ok:
			break
	_check(fit_ok, "fit_text_px never exceeds max_px (including glyph spacing before '..')", fit_err)

	# 2. Live multi-resolution UI sweep across 1320x828 (660x414) and 1280x720 (640x360)
	var save_dir := "/tmp/mv_trunc_check_%d" % (Time.get_ticks_usec() % 100000)
	DirAccess.make_dir_recursive_absolute(save_dir)
	var host := MainScript.new()
	host._isle_custom_save_root = save_dir
	root.add_child(host)
	await _wait_frames(3)
	host.boot_isle_kernel(PackedStringArray(["--isle-skip-onboarding", "--no-resident-gateway", "--harbor-offline", "--free-wardrobe"]), save_dir)
	var k: Node = host.isle_kernel
	var ui = k.ui_root
	var maker := MakerScript.new()
	await _wait_frames(2)

	for viewport in [Vector2(440, 276), Vector2(540, 360), Vector2(640, 320)]:
		await _compact_studio(k, maker, viewport)
		ui.open_design_studio(k._get_player_base_recipe())
		var ds = ui.design_modal
		ds.size = viewport
		var layout: Dictionary = ds.get_layout_audit()
		var tools: Dictionary = ds._tool_rects
		_check(layout.overflow == 0 and layout.internal_overlaps == 0 and tools.size() == 10 and tools["clear"].size.x >= 38.0, "Design tools and clear action %s" % viewport, str(layout))
		for key in tools:
			var rect: Rect2 = tools[key]
			var hint: Rect2 = ds._hint_rect(rect, ds.TOOL_NAMES[key])
			_check(rect.size.x >= 20.0 and not rect.intersects(hint) and not hint.intersects(ds._mannequin_rect) and Rect2(Vector2.ZERO, viewport).encloses(hint), "Design %s key and hint %s" % [key, viewport], str(rect))
		for i in ds._cat_tab_rects.size():
			var tab: Rect2 = ds._cat_tab_rects[i]
			var hint: Rect2 = ds._hint_rect(tab, ds.SLOT_TABS[i].label)
			_check(Rect2(Vector2.ZERO, viewport).encloses(hint) and not hint.intersects(tab) and not hint.intersects(ds._mannequin_rect), "Garment category hint %s at %s" % [i, viewport])
		ui.close_all_modals(true)

	# Woodcraft studio short windows: every key stays inside its pane, >= 18px tall, no overlaps.
	for wc_vp in [Vector2(440, 276), Vector2(640, 320), Vector2(660, 414)]:
		ui.open_woodcraft_studio(true)
		await _wait_frames(1)
		var wcm = ui.woodcraft_studio_modal
		if wcm != null:
			wcm.size = wc_vp
			var la: Dictionary = wcm.get_layout_audit()
			var bad: Array[String] = []
			for pane_keys in [["_left_pane_rect", ["_tool_btn_rects", "_shape_btn_rects", "_sym_btn_rects", "_nudge_btn_rects"]], ["_right_pane_rect", ["_func_mat_rects", "_struct_mat_rects"]]]:
				var pane: Rect2 = wcm.get(pane_keys[0])
				var rs: Array[Rect2] = []
				for arr_name in pane_keys[1]:
					for it in wcm.get(arr_name):
						rs.append((it as Dictionary)["rect"] as Rect2)
				if pane_keys[0] == "_left_pane_rect":
					rs.append(wcm.get("_rot_shape_rect"))
				else:
					rs.append_array([wcm.get("_flower_btn_rect"), wcm.get("_name_rect"), wcm.get("_craft_btn_rect")])
				for r in rs:
					if not pane.encloses(r) or r.size.y < 18.0:
						bad.append("%s %s" % [pane_keys[0], r])
			_check(bad.is_empty() and int(la["overflow"]) == 0 and int(la["internal_overlaps"]) == 0, "Woodcraft %dx%d keys fit panes (>=18px, no overlap)" % [int(wc_vp.x), int(wc_vp.y)], "%s overflow=%d overlaps=%d" % [str(bad.slice(0, 3)), int(la["overflow"]), int(la["internal_overlaps"])])
		ui.close_all_modals(true)

	if k.db.recipes is Dictionary:
		for rid in k.db.recipes.keys():
			k.diy.learn_recipe(String(rid))
	k.diy.unlock_chef_recipes(k.db, null)

	for prof in [
		{"name": "1320x828", "win": Vector2i(1320, 828), "ui": Vector2(660, 414)},
		{"name": "1280x720", "win": Vector2i(1280, 720), "ui": Vector2(640, 360)},
	]:
		var pname := String(prof["name"])
		var w_sz := prof["win"] as Vector2i
		var uisz := prof["ui"] as Vector2
		await _set_res(ui, w_sz, uisz)

		# Character Studio Wardrobe (user screenshot bug: page 3 full-wardrobe hint + cards)
		ui.open_character_studio(maker, k._get_player_base_recipe(), "麦麦", false, null, "onboarding", true)
		var cs = ui.character_studio
		var cs_hits: Array[Dictionary] = []
		if cs != null:
			cs.set("_starter_only", true)
			cs.set("_tab_idx", 2)
			if cs.has_method("_sync_tab_visibility"):
				cs.call("_sync_tab_visibility")
			for wsl in ["top", "shoes"]:
				cs.set("_wardrobe_slot", wsl)
				for pg in range(4):
					cs.set("_wardrobe_page", pg)
					cs_hits.append_array(await _audit_screen("%s/CharStudio_%s_p%d" % [pname, wsl, pg], cs, uisz))
		ui.close_all_modals(true)
		_check(cs_hits.is_empty(), "%s CharacterStudio wardrobe hint & cards zero truncation" % pname, str(cs_hits.slice(0, 3)))

		# Woodcraft Studio (left-pane buttons + sketchbook starter blueprints)
		ui.open_woodcraft_studio(true)
		await _wait_frames(1)
		var wc_hits := await _audit_screen(pname + "/Woodcraft_main", ui.woodcraft_studio_modal, uisz)
		if ui.woodcraft_studio_modal != null:
			ui.woodcraft_studio_modal.set("_sketchbook_open", true)
			wc_hits.append_array(await _audit_screen(pname + "/Woodcraft_sketch", ui.woodcraft_studio_modal, uisz))
		ui.close_all_modals(true)
		_check(wc_hits.is_empty(), "%s WoodcraftStudio buttons & sketchbook zero truncation" % pname, str(wc_hits.slice(0, 3)))

		# Design Studio (4 built-in pattern slot names)
		ui.open_design_studio(k._get_player_base_recipe())
		var ds_hits := await _audit_screen(pname + "/DesignStudio", ui.design_modal, uisz)
		ui.close_all_modals(true)
		_check(ds_hits.is_empty(), "%s DesignStudio pattern slot names zero truncation" % pname, str(ds_hits.slice(0, 3)))

		# DIY Modal (all recipes across pages + left LCD bounds)
		ui.open_diy(true)
		var diy_hits: Array[Dictionary] = []
		var diy_bounds_ok := true
		if ui.diy_modal != null:
			for pg in range(6):
				ui.diy_modal.set("_page", pg)
				diy_hits.append_array(await _audit_screen("%s/DIY_p%d" % [pname, pg], ui.diy_modal, uisz))
				var lr: Rect2 = ui.diy_modal.get("_left_lcd_r") as Rect2
				for cd in (ui.diy_modal.get("_card_rects") as Array):
					var cr: Rect2 = (cd as Dictionary)["rect"] as Rect2
					if not lr.encloses(cr):
						diy_bounds_ok = false
		ui.close_all_modals(true)
		_check(diy_hits.is_empty(), "%s DIY modal all recipes zero truncation" % pname, str(diy_hits.slice(0, 3)))
		_check(diy_bounds_ok, "%s DIY modal card grid enclosed inside _left_lcd_r" % pname)

		# Tailor Modal (8-char garments gracefully use authored short name)
		ui.open_tailor("wardrobe", k._get_player_base_recipe())
		var tl_hits: Array[Dictionary] = []
		if ui.tailor_modal != null:
			for pg in range(4):
				ui.tailor_modal.set("_page", pg)
				tl_hits.append_array(await _audit_screen("%s/Tailor_p%d" % [pname, pg], ui.tailor_modal, uisz))
		ui.close_all_modals(true)
		_check(tl_hits.is_empty(), "%s Tailor modal garment cards zero truncation" % pname, str(tl_hits.slice(0, 3)))

		# Camera Mode ("最远" button)
		ui.open_camera_mode()
		var cm_hits := await _audit_screen(pname + "/CameraMode", ui.camera_mode, uisz)
		ui.close_all_modals(true)
		_check(cm_hits.is_empty(), "%s CameraMode controls zero truncation" % pname, str(cm_hits.slice(0, 3)))

		# Cabin Shelf Tray (>=1,000G prices & garment short names)
		var tray_entries: Array[Dictionary] = [
			{"id": "top_trench", "price": 1520, "dye": 0},
			{"id": "top_sailor", "price": 1180, "dye": 0},
			{"id": "coat_asya", "price": 1880, "dye": 0},
			{"id": "hat_straw", "price": 800, "dye": 0},
		]
		ui.open_cabin_shelf_tray("服饰展示柜", "clothes", tray_entries, uisz * 0.5, 5000)
		var tray_hits := await _audit_screen(pname + "/CabinShelfTray", ui.cabin_shelf_tray, uisz)
		ui.close_all_modals(true)
		_check(tray_hits.is_empty(), "%s CabinShelfTray names & 4-digit prices zero truncation" % pname, str(tray_hits.slice(0, 3)))

		# Event Modal (fishing_tourney + fireworks_show 2-line balanced labels)
		var ev_hits: Array[Dictionary] = []
		for ev_id in ["fishing_tourney", "fireworks_show"]:
			ui.open_event_modal(ev_id, 0)
			ev_hits.append_array(await _audit_screen("%s/Event_%s" % [pname, ev_id], ui.event_modal, uisz))
			ui.close_all_modals(true)
		_check(ev_hits.is_empty(), "%s EventModal rewards zero truncation" % pname, str(ev_hits.slice(0, 3)))

		# Tabletop Hub (Tidebridge wrapped multi-line summary)
		k.open_tabletop_hub()
		await _wait_frames(1)
		var tt_hits := await _audit_screen(pname + "/Tabletop_lobby", ui.tabletop_modal, uisz)
		ui.close_all_modals(true)
		_check(tt_hits.is_empty(), "%s TabletopModal lobby summary zero truncation" % pname, str(tt_hits.slice(0, 3)))

	# Cabin Ledger Modal: visitor single-tab sell mode across 1320x828 (660x414), 540x360, and 440x276
	var visitor_sell_data := {
		"visitor_only": true,
		"wallet_total": 12450,
		"sell_entries": [
			{"slot": 0, "id": "fruit_apple", "qty": 3, "unit_price": 100, "price": 300, "locked": false, "item": {"id": "fruit_apple", "qty": 3}},
			{"slot": 1, "id": "wood_soft", "qty": 5, "unit_price": 60, "price": 300, "locked": false, "item": {"id": "wood_soft", "qty": 5}},
		],
		"catalog_entries": [],
		"ledger_entries": [],
		"stored_count": 0,
		"storage_capacity": 200,
		"incoming_count": 0,
		"free_slots": 0,
	}
	for lprof in [
		{"name": "1320x828", "win": Vector2i(1320, 828), "ui": Vector2(660, 414)},
		{"name": "540x360", "win": Vector2i(540, 360), "ui": Vector2(540, 360)},
		{"name": "440x276", "win": Vector2i(440, 276), "ui": Vector2(440, 276)},
	]:
		var lpname := String(lprof["name"])
		var lwin := lprof["win"] as Vector2i
		var luisz := lprof["ui"] as Vector2
		await _set_res(ui, lwin, luisz)
		ui.open_cabin_ledger("sell", visitor_sell_data, {})
		var lm = ui.cabin_ledger_modal
		var lm_hits := await _audit_screen(lpname + "/CabinLedger_visitor", lm, luisz)
		var lm_bounds_ok: bool = lm != null and lm.get_visible_tab_ids() == ["sell"] and Rect2(Vector2.ZERO, luisz).encloses(lm._panel_rect) and lm._panel_rect.encloses(lm._tab_rects[0]) and lm._panel_rect.encloses(lm._cta_rect)
		ui.close_all_modals(true)
		_check(lm_hits.is_empty() and lm_bounds_ok, "%s CabinLedgerModal visitor single-tab zero truncation & clean bounds" % lpname, str(lm_hits.slice(0, 3)))

	print("[SUMMARY] isle_ui_text_truncation_check passed=%d failed=%d" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)
