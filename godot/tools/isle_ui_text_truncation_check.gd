extends SceneTree
## Multi-resolution UI text truncation, fit_text_px width-invariant, and silent draw_text clipping regression gate.

const MainScript = preload("res://scripts/main_valley_v3.gd")
const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IconAtlas = preload("res://scripts/isle/ui/isle_pixel_icon_atlas.gd")
const Dialogue = preload("res://scripts/isle/ui/isle_dialogue_box.gd")
const ManagerLines = preload("res://scripts/isle/social/isle_manager_lines.gd")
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


func _check_dialogue_wrap() -> void:
	var tokens := M.tokenize_rich_text(ManagerLines.ARRIVAL_GUIDE)
	# Dialogue text budgets after LCD insets, padding and the cursor reserve.
	for width in [358, 442, 498, 522, 666]:
		var fs := 24 if width == 666 else 12
		var font := M.get_bold_font() if fs == 24 else M.get_body_font()
		var lines := M.wrap_rich_tokens(tokens, width, fs)
		var restored := ""
		var widest := 0.0
		for line in lines:
			var text := ""
			for token in line:
				text += token.text
			restored += text
			widest = maxf(widest, font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x)
		_check(widest <= width and restored == ManagerLines.ARRIVAL_GUIDE and lines.size() <= (3 if fs == 24 else 4),
			"Arrival dialogue fits %d px without losing text" % width, "widest line = %d" % widest)

	var dialogue := Dialogue.new()
	dialogue.open_pages([{"text": "钓钓鱼，"}])
	var phrase := dialogue._tokens
	var limit := M.measure_text_px("钓钓鱼")
	var full := M.wrap_rich_tokens(phrase, limit)
	dialogue._shown_chars = 3.0
	var partial := full.map(dialogue._visible_line)
	_check(partial == [phrase.slice(0, 2), phrase.slice(2, 3)] and full == [phrase.slice(0, 2), phrase.slice(2)],
		"Closing punctuation stays with the preceding glyph throughout typewriter reveal")
	dialogue.open_pages([{"text": "按[B]\n 打开"}])
	var second: Array = M.wrap_rich_tokens(dialogue._tokens, 150)[1]
	dialogue._shown_chars = 4.0
	_check(dialogue._visible_line(second).is_empty(), "Newlines and skipped spaces preserve the reveal timing")
	dialogue._shown_chars = 5.0
	_check(dialogue._visible_line(second) == second.slice(0, 1), "First visible token after a line break")
	dialogue.free()

	var mixed := M.tokenize_rich_text("按[B]打开")
	var exact := M.measure_rich_tokens_px(mixed)
	_check(M.wrap_rich_tokens(mixed, exact).size() == 1 and M.wrap_rich_tokens(mixed, exact - 1).size() == 2,
		"Glyph spacing applies within text runs and stops at inline key badges")


func _run() -> void:
	for icon in ["paint_brush", "paint_line", "paint_fill", "paint_pick", "paint_mirror", "paint_eraser", "wear_back", "hair_bow"]:
		var rows: Array = M.EXTRA_PIXEL_ICONS_12[icon]
		_check(rows.size() == 12 and rows.all(func(row): return row.length() == 12) and M.get_duotone_icon(icon, 12) != null, "Pixel icon fits 12x12 " + icon)
	for new_icon in ["compass", "piece", "focus_timer", "app_window", "nook_stop", "key_token", "terminal"]:
		_check(
			(IconAtlas.ICONS_12.has(new_icon) or M.EXTRA_PIXEL_ICONS_12.has(new_icon))
			and IconAtlas.has_icon_20(new_icon)
			and M.get_duotone_icon(new_icon, 12) != null
			and M.get_duotone_icon(new_icon, 24) != null,
			"Wave-2a dedicated pixel icon 12x12 + 20x20 + duotone " + new_icon
		)
	var bad_i20: Array[String] = []
	for id20 in IconAtlas.ICONS_20.keys():
		var rows20: Array = IconAtlas.ICONS_20[id20]
		if rows20.size() != 20 or IconAtlas.render_native_24(String(id20)) == null:
			bad_i20.append(String(id20))
		else:
			for r20 in rows20:
				var sr20 := String(r20)
				if sr20.length() != 20:
					bad_i20.append(String(id20))
					break
				var bad_ch20 := false
				for ci20 in range(sr20.length()):
					var ch20 := sr20.substr(ci20, 1)
					if ch20 != "." and not IconAtlas.PALETTE.has(ch20):
						bad_ch20 = true
						break
				if bad_ch20:
					bad_i20.append(String(id20))
					break
	_check(bad_i20.is_empty(), "All ICONS_20 sprites are valid 20x20 palette grids", str(bad_i20))
	var bad_i12: Array[String] = []
	for id12 in IconAtlas.ICONS_12.keys():
		var rows12: Array = IconAtlas.ICONS_12[id12]
		var has_p := false
		var has_s := false
		var ok12 := rows12.size() == 12 and M.get_duotone_icon(String(id12), 12) != null
		for r12 in rows12:
			var sr := String(r12)
			if sr.length() != 12:
				ok12 = false
			for ci12 in range(sr.length()):
				var ch12 := sr.substr(ci12, 1)
				if ch12 == "#":
					has_p = true
				elif ch12 == "+":
					has_s = true
				elif ch12 != ".":
					ok12 = false
		if not ok12 or not has_p or not has_s:
			bad_i12.append(String(id12))
	_check(bad_i12.is_empty(), "All ICONS_12 sprites are valid 12x12 true two-tone (# and +) grids", str(bad_i12))
	var missing_24_native: Array[String] = []
	for e_icon in ["package", "chat", "fish", "status_heart", "gift", "mail", "envelope_open", "tent", "hammer", "home", "tool_ring", "pin", "overhead_view", "roof_cutaway", "logout", "folder", "shirt"]:
		if not IconAtlas.has_icon_20(e_icon):
			missing_24_native.append(e_icon)
	_check(missing_24_native.is_empty(), "All 24px empty-state & HUD icons resolve via native 20x20 sprites (zero 2x2 fat mixels)", str(missing_24_native))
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
	_check_dialogue_wrap()

	# 2. Live multi-resolution UI sweep across 1320x828 (660x414) and 1280x720 (640x360)
	var save_dir := OS.get_temp_dir().path_join("mv_trunc_check_%d" % Time.get_ticks_usec())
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

	# Module header engraved groove breathing space (>=5px compact / >=8px desktop below 2px groove)
	for gprof in [
		{"name": "1320x828", "win": Vector2i(1320, 828), "ui": Vector2(660, 414)},
		{"name": "540x360", "win": Vector2i(540, 360), "ui": Vector2(540, 360)},
	]:
		var gpname := String(gprof["name"])
		var gwin := gprof["win"] as Vector2i
		var guisz := gprof["ui"] as Vector2
		await _set_res(ui, gwin, guisz)

		var req_gap := 8.0 if M.ui_tier(guisz) == M.TIER_DESKTOP else 5.0

		var sm = ui.save_manager_modal
		sm.size = guisz
		sm.setup(k.save_store)
		sm.open_ingame(k.session.slot_name, false, false, Callable(), k.session.volatile_mode)
		sm._compute_layout()
		var sm_hdr_h := 48.0 if (M.ui_tier(guisz) == M.TIER_DESKTOP and guisz.x >= 760.0 and guisz.y >= 460.0) else 36.0
		var sm_groove_end: float = (sm._panel_rect as Rect2).position.y + sm_hdr_h + 2.0
		var sm_gap: float = (sm._lcd_rect as Rect2).position.y - sm_groove_end
		sm.close_modal()
		_check(sm_gap >= req_gap - 0.01, "%s SaveManager header groove clearance >= %.0fpx" % [gpname, req_gap], "gap=%.1f" % sm_gap)

		var hm = ui.home_modal
		hm.size = guisz
		hm.open_modal("storage")
		hm._compute_layout()
		var hm_hdr_h := 48.0 if (M.ui_tier(guisz) == M.TIER_DESKTOP and guisz.x >= 860.0 and guisz.y >= 530.0) else 36.0
		var hm_groove_end: float = (hm._panel_rect as Rect2).position.y + hm_hdr_h + 2.0
		var hm_gap: float = (hm._tab_rects[0] as Rect2).position.y - hm_groove_end
		hm.close_modal()
		_check(hm_gap >= req_gap - 0.01, "%s HomeModal header groove clearance >= %.0fpx" % [gpname, req_gap], "gap=%.1f" % hm_gap)

		var pam = ui.photo_album_modal
		pam.size = guisz
		pam._compute_layout()
		var pam_hdr_h := 48.0 if (String(pam._tier) == "desktop" and guisz.x >= 860.0 and guisz.y >= 530.0) else 36.0
		var pam_groove_end: float = (pam._panel_rect as Rect2).position.y + pam_hdr_h + 2.0
		var pam_gap: float = (pam._cork_rect as Rect2).position.y - pam_groove_end
		_check(pam_gap >= req_gap - 0.01, "%s PhotoAlbumModal header groove clearance >= %.0fpx" % [gpname, req_gap], "gap=%.1f" % pam_gap)

		var apm = ui.airport_modal
		apm.size = guisz
		apm.open_modal()
		apm._compute_layout()
		var apm_hdr_h := 48.0 if (M.ui_tier(guisz) == M.TIER_DESKTOP and guisz.x >= 860.0 and guisz.y >= 520.0) else 36.0
		var apm_groove_end: float = (apm._panel_rect as Rect2).position.y + apm_hdr_h + 2.0
		var apm_gap: float = (apm._lcd_rect as Rect2).position.y - apm_groove_end
		apm.close_modal()
		_check(apm_gap >= req_gap - 0.01, "%s AirportModal header groove clearance >= %.0fpx" % [gpname, req_gap], "gap=%.1f" % apm_gap)

		var gpm = ui.gift_picker_modal
		gpm.size = guisz
		gpm._compute_layout()
		var gpm_hdr_h := 48.0 if (M.ui_tier(guisz) == M.TIER_DESKTOP and guisz.x >= 760.0 and guisz.y >= 460.0) else 36.0
		var gpm_groove_end: float = (gpm._panel_rect as Rect2).position.y + gpm_hdr_h + 2.0
		var gpm_gap: float = (gpm._lcd_rect as Rect2).position.y - gpm_groove_end
		_check(gpm_gap >= req_gap - 0.01, "%s GiftPickerModal header groove clearance >= %.0fpx" % [gpname, req_gap], "gap=%.1f" % gpm_gap)

	# Break-UI worst-case currency (999,999 G + 99,999 印记) & 12-char CJK resident/island names
	var orig_pbells := int(k.wallet.pocket_bells)
	var orig_wmiles := int(k.wallet.miles)
	var orig_pname := String(k.onboarding.player_name)
	var orig_iname := String(k.onboarding.island_name)
	var orig_tm_iname := String(k.tile_map.island_name) if k.tile_map != null else ""
	k.wallet.pocket_bells = 999999
	k.wallet.miles = 99999
	var np = ui.nook_phone
	_check(np != null and np.APPS.size() == 16 and String(np.APPS[14]["icon"]) == "focus_timer", "NookPhone keeps 16 apps with dedicated focus_timer icon")
	for bprof in [
		{"name": "1320x828", "win": Vector2i(1320, 828), "ui": Vector2(660, 414)},
		{"name": "540x360", "win": Vector2i(540, 360), "ui": Vector2(540, 360)},
		{"name": "440x276", "win": Vector2i(440, 276), "ui": Vector2(440, 276)},
	]:
		var bpname := String(bprof["name"])
		var bwin := bprof["win"] as Vector2i
		var buisz := bprof["ui"] as Vector2
		await _set_res(ui, bwin, buisz)

		k.onboarding.island_name = "风铃麦浪群岛"
		if k.tile_map != null:
			k.tile_map.island_name = "风铃麦浪群岛"
		np.open_phone()
		var np_hits: Array[Dictionary] = []
		np.set("_page", 0)
		np.set("_focus_idx", 1)
		np_hits.append_array(await _audit_screen(bpname + "/NookPhone_p0_worst", np, buisz))
		np.set("_page", 1)
		np.set("_focus_idx", 14)
		np_hits.append_array(await _audit_screen(bpname + "/NookPhone_p1_worst", np, buisz))
		np.close_phone()
		_check(np_hits.is_empty(), "%s NookPhone worst-case 999,999G + 99,999印记 zero truncation" % bpname, str(np_hits.slice(0, 3)))

	k.onboarding.player_name = "麦谷远航晨风星野花影青禾"
	k.onboarding.island_name = "风铃琥珀麦浪星光海湾群岛"
	if k.tile_map != null:
		k.tile_map.island_name = "风铃琥珀麦浪星光海湾群岛"
	ui.open_passport()
	var ppm = ui.passport_modal
	for bprof2 in [
		{"name": "1320x828", "win": Vector2i(1320, 828), "ui": Vector2(660, 414)},
		{"name": "540x360", "win": Vector2i(540, 360), "ui": Vector2(540, 360)},
		{"name": "440x276", "win": Vector2i(440, 276), "ui": Vector2(440, 276)},
	]:
		var bpname2 := String(bprof2["name"])
		var bwin2 := bprof2["win"] as Vector2i
		var buisz2 := bprof2["ui"] as Vector2
		await _set_res(ui, bwin2, buisz2)
		var ppm_hits := await _audit_screen(bpname2 + "/Passport_worst", ppm, buisz2)
		var ppm_bad: Array[Dictionary] = []
		for ph in ppm_hits:
			if ":clip" in String(ph.get("tag", "")) or "999,999" in String(ph.get("orig", "")):
				ppm_bad.append(ph)
		var ppm_la: Dictionary = ppm.get_layout_audit() if (ppm != null and ppm.has_method("get_layout_audit")) else {"overflow": 1, "internal_overlaps": 1}
		_check(
			ppm_bad.is_empty() and int(ppm_la.get("overflow", 1)) == 0 and int(ppm_la.get("internal_overlaps", 1)) == 0,
			"%s PassportModal worst-case 12-char CJK + currency zero clip/currency-truncation & layout audit" % bpname2,
			"bad=%s la=%s" % [str(ppm_bad), str(ppm_la)]
		)
	ui.close_all_modals(true)

	k.wallet.pocket_bells = orig_pbells
	k.wallet.miles = orig_wmiles
	k.onboarding.player_name = orig_pname
	k.onboarding.island_name = orig_iname
	if k.tile_map != null:
		k.tile_map.island_name = orig_tm_iname

	print("[SUMMARY] isle_ui_text_truncation_check passed=%d failed=%d" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)
