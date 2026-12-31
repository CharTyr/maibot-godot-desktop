extends RefCounted
class_name IsleEventModalViews
## Modular per-festival view renderers for IsleEventModal.
## Keeps IsleEventModal clean and maintainable while ensuring crisp integer pixel art,
## zero text truncation, centered 6x6 LEDs, tactile M.KeycapState, and biome-neutral copy.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")


static func _rpad(host: Control) -> float:
	var tier := int(host.get("_tier"))
	return 12.0 if tier == 2 else (10.0 if (tier == 1 and (host.get("_panel_rect") as Rect2).size.y >= 420.0) else 8.0)


static func _is_short_body(host: Control) -> bool:
	return (host.get("_left_lcd_r") as Rect2).size.y < 330.0


static func draw_derby_view(host: Control, f: Font, is_fish: bool, compact: bool) -> void:
	var r_pad := _rpad(host)
	var short_b := _is_short_body(host)
	var left_r: Rect2 = host.get("_left_lcd_r") as Rect2
	var right_r: Rect2 = host.get("_right_lcd_r") as Rect2
	var cta_r: Rect2 = host.get("_cta_rect") as Rect2
	var sec1: Rect2 = host.get("_sec_btn1_rect") as Rect2
	var sec2: Rect2 = host.get("_sec_btn2_rect") as Rect2
	var sec3: Rect2 = host.get("_sec_btn3_rect") as Rect2
	var box_card: Rect2 = host.get("_derby_box_card_r") as Rect2
	var tier := int(host.get("_tier"))
	var kstate: M.KeycapState = host.get("_kstate") as M.KeycapState
	var sev: Variant = host.get("seasonal_events")
	var db: Variant = host.get("db")
	var clock: Variant = host.get("clock")

	var lx := left_r.position.x + r_pad
	var ly := left_r.position.y + r_pad
	var lw := left_r.size.x - r_pad * 2.0

	var bal: int = int(sev.get("fish_pts_balance" if is_fish else "bug_pts_balance")) if sev != null else 0
	var lt: int = int(sev.get("fish_pts_lifetime" if is_fish else "bug_pts_lifetime")) if sev != null else 0
	var box_arr: Array = (sev.get("fish_derby_box" if is_fish else "bug_derby_box") as Array) if sev != null else []
	var troph_arr: Array = (sev.get("fish_trophies_awarded" if is_fish else "bug_trophies_awarded") as Array) if sev != null else []
	var d_act: bool = bool(sev.get("derby_active")) if sev != null else false
	var d_tl: float = float(sev.get("derby_time_left_s")) if sev != null else 0.0
	var d_cat: int = int(sev.get("derby_catches_round")) if sev != null else 0
	var ev_now: Dictionary = host.call("_current_ev_info") as Dictionary
	var is_redeem_only := (String(ev_now.get("phase", "")) == "redeem_only")

	M.draw_text(host, f, Vector2(lx, ly + (13.0 if not short_b else 11.0)), "本轮战绩", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
	var tile_h := 48.0 if not short_b else 36.0
	var tile_y := ly + (20.0 if not short_b else 16.0)
	var tw2 := floorf((lw - 8.0) * 0.5)
	var t_str := "%02d:%02d" % [int(d_tl) / 60, int(d_tl) % 60] if d_act else ("兑奖中" if is_redeem_only else "待开赛")
	M.draw_stat_tile(host, Rect2(lx, tile_y, tw2, tile_h), "clock", "计时", t_str, M.COL_ACCENT_TEXT if d_act else M.COL_INK_DEEP, short_b)
	var catch_val := ("%d 只" % d_cat) if d_act else ("%d/40" % box_arr.size())
	M.draw_stat_tile(host, Rect2(lx + tw2 + 8.0, tile_y, lw - tw2 - 8.0, tile_h), "fish" if is_fish else "butterfly", "收获" if d_act else ("保温箱" if is_fish else "捕虫笼"), catch_val, M.COL_HOT_SIDE if (d_act and d_cat >= 3) else M.COL_INK_DEEP, short_b)

	if box_card.size.y >= 50.0:
		M.draw_cozy_card(host, box_card, Color("#F3EDE0"), Color("#DDD3BE"), Color(0, 0, 0, 0), 4.0)
		var hdr_s := ("%s %d/40" % ["保温箱" if is_fish else "捕虫笼", box_arr.size()]) if not box_arr.is_empty() else "限定礼单"
		M.draw_text(host, f, Vector2(box_card.position.x + 10.0, box_card.position.y + 16.0), hdr_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT)
		host.call("_draw_pager_for", f, "derby")

		var show_ids: Array[String] = []
		var cols_d := 5
		var rows_d := 2
		var d_per := int(host.get("_derby_per_page"))
		var d_page := int(host.get("_derby_page"))
		if not box_arr.is_empty():
			var st_d := d_page * d_per
			var ed_d := mini(box_arr.size(), st_d + d_per)
			for bi in range(st_d, ed_d):
				show_ids.append(String((box_arr[bi] as Dictionary).get("id", "")))
			cols_d = 5
			rows_d = 2 if d_per >= 10 else 1
		elif db != null:
			var sp: Array = (db.call("get_seasonal_event", String(host.get("active_event_id"))) as Dictionary).get("swag_pool", []) as Array
			cols_d = 4
			rows_d = 2 if box_card.size.y >= 112.0 else 1
			for si in range(mini(cols_d * rows_d, sp.size())):
				show_ids.append(String(sp[si]))

		var g_top := box_card.position.y + (24.0 if not short_b else 21.0)
		var foot_h := 6.0
		var grid_h := box_card.end.y - foot_h - g_top
		var g_x := 2.0 if not compact else 2.0
		var g_y := 6.0 if not compact else 4.0
		var pad_x := 4.0 if not compact else 4.0
		var cell_w := floorf((box_card.size.x - pad_x * 2.0 - g_x * float(cols_d - 1)) / float(cols_d))
		var cell_h := floorf((grid_h - g_y * float(maxi(0, rows_d - 1))) / float(rows_d))
		var show_lbl := (not compact and cell_h >= 66.0)
		var th_max_h := cell_h - (18.0 if show_lbl else 4.0)
		var th_sz := clampf(minf(cell_w - 6.0, th_max_h), 24.0, 62.0 if not short_b else 44.0)
		var total_grid_w := float(cols_d) * cell_w + float(cols_d - 1) * g_x
		var start_gx := roundf(box_card.position.x + (box_card.size.x - total_grid_w) * 0.5)
		var actual_rows := maxi(1, int(ceil(float(show_ids.size()) / float(cols_d))))
		var used_h := float(actual_rows) * cell_h + float(actual_rows - 1) * g_y
		var start_gy := roundf(g_top + maxf(0.0, (grid_h - used_h) * 0.5))

		for idx_s in range(show_ids.size()):
			var cx_d := idx_s % cols_d
			var cy_d := idx_s / cols_d
			var cr_d := Rect2(start_gx + float(cx_d) * (cell_w + g_x), start_gy + float(cy_d) * (cell_h + g_y), cell_w, cell_h)
			if cr_d.end.y <= box_card.end.y - 3.0:
				var nm_d := String(db.call("get_item_name", show_ids[idx_s])) if (show_lbl and db != null) else (show_ids[idx_s] if show_lbl else "")
				var wrap_two := show_lbl and cell_h >= 66.0 and M.measure_text_px(nm_d, 12) > cell_w
				var cur_th_sz := clampf(minf(cell_w - 6.0, cell_h - 30.0), 24.0, th_sz) if wrap_two else th_sz
				var th_r := Rect2(roundf(cr_d.position.x + (cell_w - cur_th_sz) * 0.5), cr_d.position.y + 1.0, cur_th_sz, cur_th_sz)
				host.call("_draw_thumb_box", th_r, show_ids[idx_s], Color("#FAF6EB"))
				if show_lbl:
					if wrap_two:
						var n_ch := nm_d.length()
						var split_i := clampi((n_ch + 1) / 2, 1, maxi(1, n_ch - 1))
						var l1 := nm_d.substr(0, split_i)
						var l2 := nm_d.substr(split_i)
						if M.measure_text_px(l1, 12) > cell_w or M.measure_text_px(l2, 12) > cell_w:
							var wlines := M.wrap_text_px(nm_d, cell_w, 12)
							l1 = String(wlines[0]) if wlines.size() > 0 else nm_d
							l2 = String(wlines[1]) if wlines.size() > 1 else ""
							if wlines.size() > 2:
								l2 = M.fit_text_px(l2 + String(wlines[2]), cell_w, 12)
						M.draw_text(host, f, Vector2(cr_d.position.x, th_r.end.y + 13.0), l1, HORIZONTAL_ALIGNMENT_CENTER, cell_w, 12, M.COL_INK_DEEP)
						if not l2.is_empty():
							M.draw_text(host, f, Vector2(cr_d.position.x, th_r.end.y + 26.0), l2, HORIZONTAL_ALIGNMENT_CENTER, cell_w, 12, M.COL_INK_DEEP)
					else:
						M.draw_text(host, f, Vector2(cr_d.position.x, th_r.end.y + 14.0), M.fit_text_px(nm_d, cell_w, 12), HORIZONTAL_ALIGNMENT_CENTER, cell_w, 12, M.COL_INK_DEEP)

	var en1: bool = bool(host.call("_is_btn_enabled", "sec1"))
	var en2: bool = bool(host.call("_is_btn_enabled", "sec2"))
	var en3: bool = bool(host.call("_is_btn_enabled", "sec3"))
	var sec3_lbl := "10分兑礼" if sec3.size.x >= 92.0 else "兑礼"
	M.draw_icon_keycap(host, sec1, "bag", "取回", "normal" if en1 else "locked", en1 and kstate.is_pressed("sec1"), en1 and kstate.is_hovered("sec1"))
	M.draw_icon_keycap(host, sec2, "coin", "售出", "normal" if en2 else "locked", en2 and kstate.is_pressed("sec2"), en2 and kstate.is_hovered("sec2"))
	M.draw_icon_keycap(host, sec3, "gift", sec3_lbl, "mint" if en3 else "locked", en3 and kstate.is_pressed("sec3"), en3 and kstate.is_hovered("sec3"))

	# Right Card: Points + Segmented Trophy Bar + 3D Trophy Cards + Coral CTA
	var rx := right_r.position.x + r_pad
	var ry := right_r.position.y + r_pad
	var rw := right_r.size.x - r_pad * 2.0
	M.draw_text(host, f, Vector2(rx, ry + (13.0 if not short_b else 11.0)), "奖杯", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
	var next_goal := 100 if lt < 100 else (200 if lt < 200 else 300)
	var score_lbl := "积分"
	var score_val := ""
	var score_col := M.COL_ACCENT_TEXT
	if lt <= 0 and bal <= 0:
		if d_act:
			score_val = "0 / 100"
		else:
			score_val = "暂无积分" if is_redeem_only else "开赛后累计"
			score_col = M.COL_SCREEN_DIM
	elif lt <= 0:
		score_val = "可兑 %d" % bal
	else:
		score_val = "%d / %d" % [lt, next_goal]
		if bal > 0 and bal != lt:
			var alt_lbl := "积分 · 可兑 %d" % bal
			if M.measure_text_px(alt_lbl, 12) <= rw - 32.0:
				score_lbl = alt_lbl
	M.draw_stat_tile(host, Rect2(rx, ry + (20.0 if not short_b else 16.0), rw, tile_h), "star", score_lbl, score_val, score_col, short_b)

	var bar_y := ry + (74.0 if not short_b else 58.0)
	M.draw_segmented_meter(host, Rect2(rx, bar_y, rw, 8.0), clampf(float(lt) / 300.0, 0.0, 1.0), 12, M.COL_METER)

	var tr_y := bar_y + (13.0 if not short_b else 10.0)
	var pfx_t := "trophy_fish_" if is_fish else "trophy_bug_"
	var tiers := [["bronze", "青铜杯", 100], ["silver", "白银杯", 200], ["gold", "黄金杯", 300]]
	var avail_tr := cta_r.position.y - 8.0 - tr_y
	var row_h := clampf(floorf((avail_tr - 10.0) / 3.0), 22.0, 44.0 if tier == 2 else 36.0)
	for ti in range(3):
		var td: Array = tiers[ti]
		var got := troph_arr.has(String(td[0]))
		var ty := tr_y + float(ti) * (row_h + 5.0)
		if ty + row_h <= cta_r.position.y - 4.0:
			M.draw_cozy_card(host, Rect2(rx, ty, rw, row_h), Color("#EBF6EE") if got else Color("#F4EFE3"), Color("#78B68A") if got else Color("#DCD2BD"), Color(0, 0, 0, 0), 4.0)
			var t_ic_sz := row_h - 6.0
			host.call("_draw_thumb_box", Rect2(rx + 4.0, ty + 3.0, t_ic_sz, t_ic_sz), pfx_t + String(td[0]), Color("#FAF6EB"))
			var cy_t := M.text_baseline_y(ty, row_h, 12)
			M.draw_text(host, f, Vector2(rx + t_ic_sz + 10.0, cy_t), "%s · %d" % [String(td[1]), int(td[2])], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP if got else M.COL_SCREEN_DIM)
			M.draw_text(host, f, Vector2(rx, cy_t), "已获" if got else "未达", HORIZONTAL_ALIGNMENT_RIGHT, rw - 8.0, 12, M.COL_ACCENT_TEXT if got else M.COL_SCREEN_DIM)

	var cur_dk := int(clock.call("get_current_day_key")) if clock != null else 0
	var free_hw := int(sev.get("fish_free_entry_hw_dk" if is_fish else "bug_free_entry_hw_dk")) if sev != null else -1
	var is_event_live := (String(ev_now.get("id", "")) == String(host.get("active_event_id"))) and not bool(ev_now.get("rolled_back", false))
	var cta_ok: bool = bool(host.call("_is_btn_enabled", "cta"))
	var cta_lbl := "进行中" if d_act else ("仅兑奖" if is_redeem_only else ("已满 40/40" if box_arr.size() >= 40 else ("非赛会日" if not is_event_live else ("免费开赛" if free_hw < cur_dk else "开赛 · 500 G"))))
	M.draw_icon_keycap(host, cta_r, "fish" if is_fish else "butterfly", cta_lbl, "coral" if cta_ok else "locked", cta_ok and kstate.is_pressed("cta"), cta_ok and kstate.is_hovered("cta"))


static func draw_fireworks_view(host: Control, f: Font, compact: bool) -> void:
	var r_pad := _rpad(host)
	var short_b := _is_short_body(host)
	var left_r: Rect2 = host.get("_left_lcd_r") as Rect2
	var right_r: Rect2 = host.get("_right_lcd_r") as Rect2
	var cta_r: Rect2 = host.get("_cta_rect") as Rect2
	var sec1: Rect2 = host.get("_sec_btn1_rect") as Rect2
	var tab_rects: Array = host.get("_tab_rects") as Array
	var q_strip: Rect2 = host.get("_queue_strip_rect") as Rect2
	var item_rects: Array = host.get("_item_rects") as Array
	var subtab := int(host.get("active_subtab"))
	var draft_q: Array = host.get("_draft_fw_queue") as Array
	var tier := int(host.get("_tier"))
	var kstate: M.KeycapState = host.get("_kstate") as M.KeycapState
	var sev: Variant = host.get("seasonal_events")
	var db: Variant = host.get("db")
	var designs: Variant = host.get("designs")

	var lx := left_r.position.x + r_pad
	var ly := left_r.position.y + r_pad
	var lw := left_r.size.x - r_pad * 2.0

	if tab_rects.size() >= 2:
		M.draw_icon_keycap(host, tab_rects[0] as Rect2, "gift", "烟火抽签", "mint" if subtab == 0 else "normal", kstate.is_pressed("tab_0"), kstate.is_hovered("tab_0"))
		M.draw_icon_keycap(host, tab_rects[1] as Rect2, "sparkle", "自制礼花", "mint" if subtab == 1 else "normal", kstate.is_pressed("tab_1"), kstate.is_hovered("tab_1"))

	var content_y := ((tab_rects[0] as Rect2).end.y + (8.0 if not short_b else 5.0)) if not tab_rects.is_empty() else (ly + 30.0)
	if subtab == 0:
		var ev_def: Dictionary = db.call("get_seasonal_event", "fireworks_show") as Dictionary if db != null else {}
		var pool: Array = ev_def.get("raffle_pool", []) as Array
		var cols := 4
		var cg := 8.0 if not short_b else 5.0
		var cw := floorf((lw - cg * 3.0) / 4.0)
		var avail_h := left_r.end.y - r_pad - content_y
		var ch := clampf(floorf((avail_h - cg) * 0.5), 48.0, 136.0 if tier == 2 else (112.0 if not short_b else 96.0))
		var show_lbl := (not compact and ch >= 66.0)
		for i in range(mini(8, pool.size())):
			var iid := String(pool[i])
			var r := Rect2(lx + float(i % cols) * (cw + cg), content_y + float(i / cols) * (ch + cg), cw, ch)
			if r.end.y <= left_r.end.y - r_pad + 0.5:
				M.draw_cozy_card(host, r, Color("#F4EFE3"), Color("#DCD2BD"), Color(0, 0, 0, 0), 4.0)
				var nm := String(db.call("get_item_name", iid)) if (show_lbl and db != null) else (iid if show_lbl else "")
				var wrap_two := show_lbl and ch >= 66.0 and M.measure_text_px(nm, 12) > cw - 4.0
				var lbl_res := 32.0 if wrap_two else (22.0 if show_lbl else 8.0)
				var th_sz := minf(cw - 12.0, ch - lbl_res)
				var th_y := roundf(r.position.y + (ch - (26.0 if wrap_two else (16.0 if show_lbl else 0.0)) - th_sz) * 0.5)
				host.call("_draw_thumb_box", Rect2(roundf(r.position.x + (cw - th_sz) * 0.5), maxf(r.position.y + 4.0, th_y), th_sz, th_sz), iid, Color("#FAF6EB"))
				if show_lbl:
					if wrap_two:
						var n_ch := nm.length()
						var split_i := clampi((n_ch + 1) / 2, 1, maxi(1, n_ch - 1))
						var l1 := nm.substr(0, split_i)
						var l2 := nm.substr(split_i)
						if M.measure_text_px(l1, 12) > cw - 4.0 or M.measure_text_px(l2, 12) > cw - 4.0:
							var wlines := M.wrap_text_px(nm, cw - 4.0, 12)
							l1 = String(wlines[0]) if wlines.size() > 0 else nm
							l2 = String(wlines[1]) if wlines.size() > 1 else ""
							if wlines.size() > 2:
								l2 = M.fit_text_px(l2 + String(wlines[2]), cw - 4.0, 12)
						M.draw_text(host, f, Vector2(r.position.x + 2.0, r.end.y - 17.0), l1, HORIZONTAL_ALIGNMENT_CENTER, cw - 4.0, 12, M.COL_INK_DEEP)
						if not l2.is_empty():
							M.draw_text(host, f, Vector2(r.position.x + 2.0, r.end.y - 4.0), l2, HORIZONTAL_ALIGNMENT_CENTER, cw - 4.0, 12, M.COL_INK_DEEP)
					else:
						M.draw_text(host, f, Vector2(r.position.x + 2.0, r.end.y - 5.0), M.fit_text_px(nm, cw - 4.0, 12), HORIZONTAL_ALIGNMENT_CENTER, cw - 4.0, 12, M.COL_INK_DEEP)
	else:
		M.draw_text(host, f, Vector2(lx, content_y + 12.0), "队列 %d/10" % draft_q.size(), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT)
		host.call("_draw_pager_for", f, "fw_design")
		var q_y := q_strip.position.y
		var q_sz := q_strip.size.y
		for qi in range(10):
			var qr := Rect2(lx + float(qi) * (q_sz + 4.0), q_y, q_sz, q_sz)
			if qr.end.x <= left_r.end.x - r_pad:
				if qi < draft_q.size():
					host.call("_draw_design_swatch", qr, int(draft_q[qi]), true)
				else:
					M.draw_cozy_card(host, qr, Color("#EFE8D8"), Color("#D8CEBA"), Color(0, 0, 0, 0), 2.0)
		var slots_arr: Array = (designs.get("slots") as Array) if (designs != null and designs.get("slots") is Array) else []
		for idx_ir in range(item_rects.size()):
			var ir: Dictionary = item_rects[idx_ir] as Dictionary
			if String(ir.get("kind", "")) != "fw_design":
				continue
			var dr := ir["rect"] as Rect2
			var hov := kstate.is_hovered("item_%d" % idx_ir)
			var draw_r := Rect2(dr.position + Vector2(0.0, -1.0 if hov else 0.0), dr.size)
			var si := int(ir.get("slot_idx", 0))
			var snm := "图案%d" % (si + 1)
			if si < slots_arr.size() and slots_arr[si] is Dictionary:
				snm = String((slots_arr[si] as Dictionary).get("name", snm))
			var in_q := draft_q.has(si)
			M.draw_cozy_card(host, draw_r, Color("#EBF6EE") if in_q else Color("#F4EFE3"), Color("#70B083") if (in_q or hov) else Color("#DCD2BD"), Color("#DFD6C4"), 4.0)
			var show_lbl_f := (not compact and draw_r.size.y >= 62.0)
			var sw_sz := minf(draw_r.size.x - 14.0, draw_r.size.y - (22.0 if show_lbl_f else 8.0))
			var sw_y := roundf(draw_r.position.y + (draw_r.size.y - (16.0 if show_lbl_f else 0.0) - sw_sz) * 0.5)
			var sw_r := Rect2(roundf(draw_r.position.x + (draw_r.size.x - sw_sz) * 0.5), maxf(draw_r.position.y + 4.0, sw_y), sw_sz, sw_sz)
			host.call("_draw_design_swatch", sw_r, si, false)
			if in_q:
				M.draw_led(host, Vector2(draw_r.end.x - 10.0, draw_r.position.y + 4.0), true)
			if show_lbl_f:
				M.draw_text(host, f, Vector2(draw_r.position.x + 2.0, draw_r.end.y - 5.0), M.fit_text_px(snm, draw_r.size.x - 4.0, 12), HORIZONTAL_ALIGNMENT_CENTER, draw_r.size.x - 4.0, 12, M.COL_INK_DEEP)

	var rx := right_r.position.x + r_pad
	var ry := right_r.position.y + r_pad
	var rw := right_r.size.x - r_pad * 2.0
	M.draw_text(host, f, Vector2(rx, ry + (13.0 if not short_b else 11.0)), "花火摊", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
	var draws_n := int(sev.get("raffle_draws_total")) if sev != null else 0
	var q_cur := (sev.get("firework_queue") as Array).size() if (sev != null and sev.get("firework_queue") is Array) else 0
	M.draw_stat_tile(host, Rect2(rx, ry + (20.0 if not short_b else 16.0), rw, 50.0 if not short_b else 38.0), "sparkle", "抽签 / 队列", "%d 次 · %d 发" % [draws_n, q_cur], M.COL_HOT_SIDE, short_b)
	if designs != null and designs.get("slots") is Array and not draft_q.is_empty():
		var slots_r: Array = designs.get("slots") as Array
		var preview_si := clampi(int(draft_q[0]), 0, maxi(0, slots_r.size() - 1))
		if preview_si < slots_r.size() and slots_r[preview_si] is Dictionary:
			var pv_nm := String((slots_r[preview_si] as Dictionary).get("name", "自制礼花"))
			var sky_top := ry + (78.0 if not short_b else 60.0)
			var bot_lim := (sec1.position.y if subtab == 1 else cta_r.position.y) - (8.0 if not short_b else 5.0)
			var sky_h := minf(152.0 if not short_b else 88.0, bot_lim - sky_top)
			if sky_h >= 36.0:
				var sky_r := Rect2(rx, sky_top, rw, sky_h)
				M.draw_cozy_card(host, sky_r, Color("#24263D"), Color("#565B82"), Color("#DCD2BE"), 4.0)
				if sky_h < 76.0:
					var sq_c := clampf(sky_h - 10.0, 24.0, 52.0)
					var sw_c := Rect2(sky_r.position.x + 8.0, roundf(sky_r.position.y + (sky_h - sq_c) * 0.5), sq_c, sq_c)
					host.call("_draw_design_swatch", sw_c, preview_si, true)
					var cap_x := sw_c.end.x + 8.0
					var cap_w := sky_r.end.x - cap_x - 6.0
					M.draw_text(host, f, Vector2(cap_x, M.text_baseline_y(sky_r.position.y, sky_h, 12)), M.fit_text_px(pv_nm, cap_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#F8D466"))
				else:
					var sq := minf(sky_h - 30.0, 96.0)
					host.call("_draw_design_swatch", Rect2(roundf(sky_r.position.x + (rw - sq) * 0.5), sky_r.position.y + 8.0, sq, sq), preview_si, true)
					M.draw_text(host, f, Vector2(sky_r.position.x, sky_r.end.y - 7.0), M.fit_text_px(pv_nm, rw - 8.0, 12), HORIZONTAL_ALIGNMENT_CENTER, rw, 12, Color("#F8D466"))
	if subtab == 1 and sec1.size.x > 0.0:
		var en_s1: bool = bool(host.call("_is_btn_enabled", "sec1"))
		M.draw_icon_keycap(host, sec1, "close", "清空队列", "normal" if en_s1 else "locked", en_s1 and kstate.is_pressed("sec1"), en_s1 and kstate.is_hovered("sec1"))
	var en_cta: bool = bool(host.call("_is_btn_enabled", "cta"))
	M.draw_icon_keycap(host, cta_r, "sparkle", "抽签 · 500 G" if subtab == 0 else "装填礼花", "coral" if en_cta else "locked", en_cta and kstate.is_pressed("cta"), en_cta and kstate.is_hovered("cta"))


static func draw_pumpkin_view(host: Control, f: Font, _compact: bool) -> void:
	var r_pad := _rpad(host)
	var short_b := _is_short_body(host)
	var left_r: Rect2 = host.get("_left_lcd_r") as Rect2
	var right_r: Rect2 = host.get("_right_lcd_r") as Rect2
	var cta_r: Rect2 = host.get("_cta_rect") as Rect2
	var sec1: Rect2 = host.get("_sec_btn1_rect") as Rect2
	var item_rects: Array = host.get("_item_rects") as Array
	var tier := int(host.get("_tier"))
	var kstate: M.KeycapState = host.get("_kstate") as M.KeycapState
	var sev: Variant = host.get("seasonal_events")
	var db: Variant = host.get("db")
	var pockets: Variant = host.get("pockets")

	var lx := left_r.position.x + r_pad
	var ly := left_r.position.y + r_pad
	var lw := left_r.size.x - r_pad * 2.0
	var c_cnt := int(pockets.call("count_item", "item_candy")) if pockets != null else 0
	var l_cnt := int(pockets.call("count_item", "item_lollipop")) if pockets != null else 0
	M.draw_text(host, f, Vector2(lx, ly + (13.0 if not short_b else 11.0)), "糖果袋", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
	var tw2 := floorf((lw - 8.0) * 0.5)
	var tile_h := 48.0 if not short_b else 36.0
	M.draw_stat_tile(host, Rect2(lx, ly + (20.0 if not short_b else 16.0), tw2, tile_h), "gift", "水果硬糖", "%d 颗" % c_cnt, M.COL_HOT_SIDE, short_b)
	M.draw_stat_tile(host, Rect2(lx + tw2 + 8.0, ly + (20.0 if not short_b else 16.0), lw - tw2 - 8.0, tile_h), "star", "琥珀棒棒糖", "%d 支" % l_cnt, M.COL_ACCENT_TEXT, short_b)
	var prev_ids := ["furn_spooky_carriage", "furn_pumpkin_throne", "furn_spooky_arch", "furn_spooky_lantern_set"]
	var psz := 60.0 if tier == 2 else (52.0 if not short_b else 34.0)
	var py_p := ly + (76.0 if not short_b else 58.0)
	var pg := floorf((lw - psz * 4.0) / 3.0)
	for i in range(prev_ids.size()):
		var pr := Rect2(lx + float(i) * (psz + pg), py_p, psz, psz)
		if pr.end.x <= left_r.end.x - r_pad + 1.0:
			host.call("_draw_thumb_box", pr, prev_ids[i])
	var first_pv_y := 0.0
	for ir in item_rects:
		if String((ir as Dictionary).get("kind", "")) == "pumpkin_villager":
			first_pv_y = ((ir as Dictionary)["rect"] as Rect2).position.y
			break
	var en_cta: bool = bool(host.call("_is_btn_enabled", "cta"))
	if first_pv_y > 0.0:
		M.draw_text(host, f, Vector2(lx, first_pv_y - 6.0), "伙伴", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT)
		host.call("_draw_pager_for", f, "roster")
		for idx_ir in range(item_rects.size()):
			var ir: Dictionary = item_rects[idx_ir] as Dictionary
			if String(ir.get("kind", "")) != "pumpkin_villager":
				continue
			var vr := ir["rect"] as Rect2
			var vid := String(ir.get("vid", ""))
			var vnm := String(db.call("get_npc_name", vid)) if db != null else vid
			var ik := "item_%d" % idx_ir
			M.draw_icon_keycap(host, vr, "gift", vnm, "mint" if en_cta else "locked", en_cta and kstate.is_pressed(ik), en_cta and kstate.is_hovered(ik))

	var rx := right_r.position.x + r_pad
	var ry := right_r.position.y + r_pad
	var rw := right_r.size.x - r_pad * 2.0
	var ev_p_v: Dictionary = host.call("_current_ev_info") as Dictionary
	var tier_c: int = int(host.call("_effective_pumpkin_tier", ev_p_v))
	M.draw_text(host, f, Vector2(rx, ry + (13.0 if not short_b else 11.0)), "南瓜爵", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
	M.draw_stat_tile(host, Rect2(rx, ry + (20.0 if not short_b else 16.0), rw, tile_h), "star", "回礼进度", "%d / 2" % tier_c, M.COL_HOT_SIDE, short_b)
	if sec1.size.x > 0.0:
		var en_s1: bool = bool(host.call("_is_btn_enabled", "sec1"))
		M.draw_icon_keycap(host, sec1, "star", "赠棒棒糖", "mint" if en_s1 else "locked", en_s1 and kstate.is_pressed("sec1"), en_s1 and kstate.is_hovered("sec1"))
	M.draw_icon_keycap(host, cta_r, "gift", "赠水果糖", "coral" if en_cta else "locked", en_cta and kstate.is_pressed("cta"), en_cta and kstate.is_hovered("cta"))


static func draw_harvest_view(host: Control, f: Font, compact: bool) -> void:
	var r_pad := _rpad(host)
	var short_b := _is_short_body(host)
	var left_r: Rect2 = host.get("_left_lcd_r") as Rect2
	var right_r: Rect2 = host.get("_right_lcd_r") as Rect2
	var cta_r: Rect2 = host.get("_cta_rect") as Rect2
	var sec1: Rect2 = host.get("_sec_btn1_rect") as Rect2
	var item_rects: Array = host.get("_item_rects") as Array
	var sel_idx := int(host.get("selected_course_idx"))
	var tier := int(host.get("_tier"))
	var kstate: M.KeycapState = host.get("_kstate") as M.KeycapState
	var db: Variant = host.get("db")
	var pockets: Variant = host.get("pockets")

	var lx := left_r.position.x + r_pad
	var ly := left_r.position.y + r_pad
	var lw := left_r.size.x - r_pad * 2.0
	var ev_h: Dictionary = host.call("_current_ev_info") as Dictionary
	var done_arr: Array = host.call("_effective_harvest_done", ev_h) as Array
	M.draw_text(host, f, Vector2(lx, ly + 12.0), "丰收主菜 %d/4" % done_arr.size(), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)

	var ev_def: Dictionary = db.call("get_seasonal_event", "harvest_feast") as Dictionary if db != null else {}
	var courses: Array = ev_def.get("courses", []) as Array
	var grid_bot_y := ly + 22.0
	for idx_ir in range(item_rects.size()):
		var ir: Dictionary = item_rects[idx_ir] as Dictionary
		if String(ir.get("kind", "")) != "harvest_course":
			continue
		var idx := int(ir.get("idx", 0))
		var cr := ir["rect"] as Rect2
		grid_bot_y = maxf(grid_bot_y, cr.end.y)
		var hov := kstate.is_hovered("item_%d" % idx_ir)
		var draw_r := Rect2(cr.position + Vector2(0.0, -1.0 if hov else 0.0), cr.size)
		var cd: Dictionary = courses[idx] as Dictionary if idx < courses.size() else {}
		var cid := String(cd.get("id", ""))
		var done := done_arr.has(cid)
		var sel := (idx == sel_idx)
		var fill_c := Color("#EBF6EE") if done else (Color("#FDF4DF") if sel else Color("#F4EFE3"))
		var bd_c := M.COL_HOT if sel else (Color("#70B083") if done else Color("#DCD2BD"))
		M.draw_cozy_card(host, draw_r, fill_c, bd_c, Color("#DFD6C4"), 4.0)
		if sel:
			M.draw_focus_brackets(host, draw_r, 0.0, M.COL_HOT)

		var rew_id := String(cd.get("reward_item", ""))
		var rew_nm := String(db.call("get_item_name", rew_id)) if (db != null and not rew_id.is_empty()) else ""
		var t_pad := 6.0 if not short_b else 5.0
		var tsz := clampf(draw_r.size.y - t_pad * 2.0, 34.0, 56.0 if tier == 2 else (46.0 if not short_b else 42.0))
		var tr_c := Rect2(draw_r.position.x + t_pad, roundf(draw_r.position.y + (draw_r.size.y - tsz) * 0.5), tsz, tsz)
		if not rew_id.is_empty():
			host.call("_draw_thumb_box", tr_c, rew_id, Color("#FAF6EB"))
		var tx_c := tr_c.end.x + (5.0 if not compact else 4.0)
		var tw_c := draw_r.end.x - tx_c - 4.0
		M.draw_text(host, f, Vector2(tx_c, draw_r.position.y + (20.0 if not short_b else 16.0)), M.fit_text_px(String(cd.get("name", cid)), tw_c, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, sel)
		if not short_b and not rew_nm.is_empty():
			M.draw_text(host, f, Vector2(tx_c, draw_r.position.y + 39.0), M.fit_text_px(rew_nm, tw_c, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#8A5A28"))
		var badge_h := 18.0 if short_b else 20.0
		var badge_y := draw_r.end.y - t_pad - badge_h
		var badge_r := Rect2(tx_c, badge_y, minf(tw_c, 74.0 if not compact else 56.0), badge_h)
		M.draw_cozy_card(host, badge_r, Color("#D8EEDF") if done else Color("#F8EBD0"), Color("#70B083") if done else Color("#DEB978"), Color(0, 0, 0, 0), 3.0)
		M.draw_text(host, f, Vector2(badge_r.position.x, M.text_baseline_y(badge_r.position.y, badge_h, 12)), "已呈上" if done else "待备齐", HORIZONTAL_ALIGNMENT_CENTER, badge_r.size.x, 12, M.COL_ACCENT_TEXT if done else Color("#8A541C"))

	var grand_y := grid_bot_y + (8.0 if not short_b else 5.0)
	var grand_h := left_r.end.y - r_pad - grand_y
	if grand_h >= 40.0:
		var gr_h := Rect2(lx, grand_y, lw, grand_h)
		M.draw_cozy_card(host, gr_h, Color("#FEF4E4"), Color("#DFB97E"), Color(0, 0, 0, 0), 4.0)
		M.draw_text(host, f, Vector2(gr_h.position.x + 10.0, gr_h.position.y + 15.0), "全席礼", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#7A4618"))
		var grand_ids := ["furn_harvest_feast_table", "furn_harvest_chair", "furn_harvest_table_setting", "furn_harvest_hearth", "furn_harvest_platter"]
		var g_sz := clampf(grand_h - 24.0, 22.0, 48.0 if tier == 2 else (42.0 if not short_b else 28.0))
		var g_gap := clampf(floorf((lw - 20.0 - g_sz * float(grand_ids.size())) / float(grand_ids.size() - 1)), 4.0, 22.0)
		var g_y_th := roundf(gr_h.position.y + 18.0 + maxf(0.0, (grand_h - 21.0 - g_sz) * 0.5))
		for gi in range(grand_ids.size()):
			var gr_i := Rect2(gr_h.position.x + 10.0 + float(gi) * (g_sz + g_gap), g_y_th, g_sz, g_sz)
			if gr_i.end.x <= gr_h.end.x - 6.0 and gr_i.end.y <= gr_h.end.y - 3.0:
				host.call("_draw_thumb_box", gr_i, grand_ids[gi], Color("#FAF6EB"))

	var rx := right_r.position.x + r_pad
	var ry := right_r.position.y + r_pad
	var rw := right_r.size.x - r_pad * 2.0
	var sel_c: Dictionary = courses[sel_idx] as Dictionary if sel_idx < courses.size() else {}
	M.draw_text(host, f, Vector2(rx, ry + 13.0), M.fit_text_px(String(sel_c.get("name", "丰收佳肴")), rw, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
	var ing_d: Dictionary = sel_c.get("ingredients", {}) as Dictionary
	var iy := ry + 22.0
	var th_i := 28.0 if not short_b else 22.0
	var bot_lim := (sec1.position.y if sec1.size.x > 0.0 else cta_r.position.y) - 6.0
	for ik in ing_d.keys():
		var need := int(ing_d[ik])
		var have := int(pockets.call("count_item", String(ik))) if pockets != null else 0
		var nm := String(db.call("get_item_name", String(ik))) if db != null else String(ik)
		if iy + th_i <= bot_lim:
			host.call("_draw_thumb_box", Rect2(rx, iy, th_i, th_i), String(ik))
			M.draw_text(host, f, Vector2(rx + th_i + 8.0, M.text_baseline_y(iy, th_i, 12)), M.fit_text_px("%s %d/%d" % [nm, have, need], rw - th_i - 10.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT if have >= need else M.COL_INK_DEEP)
			iy += th_i + (5.0 if not short_b else 3.0)
	var extra_lines: Array[Array] = []
	if sel_c.has("any_of"):
		var opts: Array = sel_c["any_of"] as Array
		var first_o := String(opts[0]) if not opts.is_empty() else "crop_pumpkin_yellow"
		extra_lines.append([first_o, "异色南瓜 ×1", M.COL_INK_DEEP])
	if sel_c.has("any_category"):
		extra_lines.append(["fish_sea_bass", "家园鱼类 ×1", M.COL_INK_DEEP])
	if sel_c.has("any_fish_min_price"):
		extra_lines.append(["fish_red_snapper", "珍鱼 ×1", M.COL_INK_DEEP])
	if sel_c.has("secret_item"):
		var s_iid := String(sel_c["secret_item"])
		var s_nm := String(db.call("get_item_name", s_iid)) if db != null else s_iid
		extra_lines.append([s_iid, "秘料 · %s" % s_nm, M.COL_HOT_SIDE])
	for el in extra_lines:
		if iy + th_i <= bot_lim:
			host.call("_draw_thumb_box", Rect2(rx, iy, th_i, th_i), String(el[0]))
			M.draw_text(host, f, Vector2(rx + th_i + 8.0, M.text_baseline_y(iy, th_i, 12)), M.fit_text_px(String(el[1]), rw - th_i - 10.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, el[2] as Color)
			iy += th_i + (4.0 if not short_b else 3.0)

	if sec1.size.x > 0.0:
		var en_s1: bool = bool(host.call("_is_btn_enabled", "sec1"))
		M.draw_icon_keycap(host, sec1, "gift", "换食材", "mint" if en_s1 else "locked", en_s1 and kstate.is_pressed("sec1"), en_s1 and kstate.is_hovered("sec1"))
	var is_done := done_arr.has(String(sel_c.get("id", "")))
	var en_cta: bool = bool(host.call("_is_btn_enabled", "cta"))
	M.draw_icon_keycap(host, cta_r, "cup", "已完成" if is_done else "呈交食材", "coral" if en_cta else "locked", en_cta and kstate.is_pressed("cta"), en_cta and kstate.is_hovered("cta"))


static func draw_winter_view(host: Control, f: Font, compact: bool) -> void:
	var r_pad := _rpad(host)
	var short_b := _is_short_body(host)
	var left_r: Rect2 = host.get("_left_lcd_r") as Rect2
	var right_r: Rect2 = host.get("_right_lcd_r") as Rect2
	var cta_r: Rect2 = host.get("_cta_rect") as Rect2
	var item_rects: Array = host.get("_item_rects") as Array
	var tier := int(host.get("_tier"))
	var kstate: M.KeycapState = host.get("_kstate") as M.KeycapState
	var db: Variant = host.get("db")
	var pockets: Variant = host.get("pockets")

	var lx := left_r.position.x + r_pad
	var ly := left_r.position.y + r_pad
	var lw := left_r.size.x - r_pad * 2.0
	var ev_w: Dictionary = host.call("_current_ev_info") as Dictionary
	var deliv_arr: Array = host.call("_effective_winter_delivered", ev_w) as Array
	var ros_ids: Array = host.call("_ordered_roster_ids") as Array
	M.draw_text(host, f, Vector2(lx, ly + 13.0), "星夜派礼 %d/%d" % [deliv_arr.size(), maxi(1, ros_ids.size())], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
	host.call("_draw_pager_for", f, "roster")
	var has_sack := pockets != null and int(pockets.call("count_item", "item_magic_gift_sack")) > 0
	var last_row_y := ly + 22.0
	for idx_ir in range(item_rects.size()):
		var ir: Dictionary = item_rects[idx_ir] as Dictionary
		if String(ir.get("kind", "")) != "winter_villager":
			continue
		var wr := ir["rect"] as Rect2
		last_row_y = maxf(last_row_y, wr.end.y)
		var vid := String(ir.get("vid", ""))
		var vnm := String(db.call("get_npc_name", vid)) if db != null else vid
		var sent := deliv_arr.has(vid)
		var can_send := (not sent) and has_sack
		var hov := kstate.is_hovered("item_%d" % idx_ir)
		M.draw_cozy_card(host, wr, Color("#EBF6EE") if sent else (Color("#FDF5E4") if can_send else Color("#F4EFE3")), Color("#70B083") if sent else (M.COL_HOT if (can_send and hov) else Color("#DCD2BD")), Color(0, 0, 0, 0), 4.0)
		M.draw_led(host, Vector2(wr.position.x + 6.0, roundf(wr.position.y + (wr.size.y - 6.0) * 0.5)), sent)
		var cy_w := M.text_baseline_y(wr.position.y, wr.size.y, 12)
		M.draw_text(host, f, Vector2(wr.position.x + 18.0, cy_w), M.fit_text_px(vnm, wr.size.x * 0.50, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
		var st_s := "已送" if sent else ("派礼" if has_sack else "需袋")
		M.draw_text(host, f, Vector2(wr.position.x, cy_w), st_s, HORIZONTAL_ALIGNMENT_RIGHT, wr.size.x - 7.0, 12, M.COL_ACCENT_TEXT if sent else (M.COL_HOT_SIDE if has_sack else M.COL_SCREEN_DIM))

	var gal_y := last_row_y + (8.0 if not short_b else 5.0)
	var gal_h := left_r.end.y - r_pad - gal_y
	if gal_h >= 44.0:
		var gr_w := Rect2(lx, gal_y, lw, gal_h)
		M.draw_cozy_card(host, gr_w, Color("#FDF2F0"), Color("#DFACA8"), Color(0, 0, 0, 0), 4.0)
		M.draw_text(host, f, Vector2(gr_w.position.x + 10.0, gr_w.position.y + 15.0), "星夜礼单", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#7A3030"))
		var w_gal := ["furn_festive_wreath", "furn_festive_stocking", "furn_festive_sleigh", "photo_xueling", "toy_winter_music_box"]
		var w_caps := ["花环", "长袜", "雪橇", "相框", "音乐盒"]
		var show_cap := (not compact and gal_h >= 92.0)
		var w_sz := clampf(minf(floorf((lw - 20.0 - 32.0) / 5.0), gal_h - (40.0 if show_cap else 24.0)), 22.0, 62.0 if tier == 2 else (52.0 if not short_b else 34.0))
		var wg_x := floorf((lw - 20.0 - w_sz * 5.0) / 4.0)
		var wy_g := roundf(gr_w.position.y + 20.0 + maxf(0.0, (gal_h - 22.0 - w_sz - (15.0 if show_cap else 0.0)) * 0.5))
		for wi_g in range(w_gal.size()):
			var wr_g := Rect2(gr_w.position.x + 10.0 + float(wi_g) * (w_sz + wg_x), wy_g, w_sz, w_sz)
			if wr_g.end.x <= gr_w.end.x - 6.0 and wr_g.end.y <= gr_w.end.y - 3.0:
				host.call("_draw_thumb_box", wr_g, w_gal[wi_g], Color("#FAF6EB"))
				if show_cap:
					M.draw_text(host, f, Vector2(wr_g.position.x - 2.0, wr_g.end.y + 13.0), w_caps[wi_g], HORIZONTAL_ALIGNMENT_CENTER, w_sz + 4.0, 12, M.COL_INK_DEEP)

	var rx := right_r.position.x + r_pad
	var ry := right_r.position.y + r_pad
	var rw := right_r.size.x - r_pad * 2.0
	M.draw_text(host, f, Vector2(rx, ry + (13.0 if not short_b else 11.0)), "星夜回礼", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
	var is_d25 := bool(ev_w.get("dec25_stocking_window", false))
	M.draw_stat_tile(host, Rect2(rx, ry + (20.0 if not short_b else 16.0), rw, 48.0 if not short_b else 36.0), "gift", "已派礼", "%d / %d" % [deliv_arr.size(), maxi(1, ros_ids.size())], M.COL_ACCENT_TEXT, short_b)
	var w_items := ["photo_xueling", "toy_winter_music_box"] if is_d25 else ["furn_festive_wreath", "furn_festive_stocking", "furn_festive_sleigh"]
	var wsz := 56.0 if tier == 2 else (46.0 if not short_b else 34.0)
	var wy_i := ry + (78.0 if not short_b else 60.0)
	if wy_i + wsz <= cta_r.position.y - 6.0:
		for i_w in range(w_items.size()):
			var r_wi := Rect2(rx + float(i_w) * (wsz + 8.0), wy_i, wsz, wsz)
			if r_wi.end.x <= right_r.end.x - r_pad + 1.0:
				host.call("_draw_thumb_box", r_wi, w_items[i_w])
	var en_cta: bool = bool(host.call("_is_btn_enabled", "cta"))
	var sev_w: Variant = host.get("seasonal_events")
	var gy_w := int(ev_w.get("year", 2026))
	var d25_claimed := sev_w != null and int(sev_w.get("winter_stocking_claimed_max_year")) >= gy_w
	var cta_w := ("已领取" if d25_claimed else ("开启长袜" if en_cta else "未完成派礼")) if is_d25 else ("持有礼物袋" if has_sack else ("已领礼物袋" if not en_cta else "领礼物袋"))
	M.draw_icon_keycap(host, cta_r, "gift", cta_w, "coral" if en_cta else "locked", en_cta and kstate.is_pressed("cta"), en_cta and kstate.is_hovered("cta"))


static func draw_nye_view(host: Control, f: Font, _compact: bool) -> void:
	var r_pad := _rpad(host)
	var short_b := _is_short_body(host)
	var left_r: Rect2 = host.get("_left_lcd_r") as Rect2
	var right_r: Rect2 = host.get("_right_lcd_r") as Rect2
	var cta_r: Rect2 = host.get("_cta_rect") as Rect2
	var sec1: Rect2 = host.get("_sec_btn1_rect") as Rect2
	var tier := int(host.get("_tier"))
	var kstate: M.KeycapState = host.get("_kstate") as M.KeycapState

	var lx := left_r.position.x + r_pad
	var ly := left_r.position.y + r_pad
	var lw := left_r.size.x - r_pad * 2.0
	var ev_n: Dictionary = host.call("_current_ev_info") as Dictionary
	var is_celeb := (String(ev_n.get("phase", "")) == "celebration")
	var cd_txt := String(ev_n.get("countdown_text", "00:00:12"))
	var celeb_y := int(ev_n.get("celebration_year", 2027))

	var star_pts := [[0.14, 0.20], [0.85, 0.18], [0.20, 0.78], [0.80, 0.76], [0.50, 0.18], [0.30, 0.30], [0.72, 0.32]]
	for sp_i in range(star_pts.size()):
		var sp: Array = star_pts[sp_i]
		var sx := roundf(left_r.position.x + left_r.size.x * float(sp[0]))
		var sy := roundf(left_r.position.y + left_r.size.y * float(sp[1]))
		var sc := Color("#DF9E2C") if (sp_i % 3 == 0) else (Color("#E47852") if (sp_i % 3 == 1) else Color("#5C9CC0"))
		host.draw_rect(Rect2(sx - 1.0, sy - 3.0, 2.0, 6.0), sc, true)
		host.draw_rect(Rect2(sx - 3.0, sy - 1.0, 6.0, 2.0), sc, true)

	if is_celeb:
		M.draw_text(host, f, Vector2(lx, ly + 16.0), "新年快乐", HORIZONTAL_ALIGNMENT_CENTER, lw, 12, Color("#A45E14"), true)
	var clk_h := 56.0 if not short_b else 44.0
	var clk_w := minf(lw - 8.0, 204.0 if tier >= 1 else 164.0)
	var clk_r := Rect2(roundf(left_r.position.x + (left_r.size.x - clk_w) * 0.5), roundf(left_r.position.y + (left_r.size.y - clk_h) * 0.5 - (8.0 if not short_b else 4.0)), clk_w, clk_h)
	M.draw_cozy_card(host, clk_r, Color("#F3EBD6"), Color("#D4BE8A"), Color("#E6D9B8"), 3.0)
	var big_col := Color("#A45E14") if is_celeb else M.COL_INK_DEEP
	M.draw_text(host, f, Vector2(clk_r.position.x, M.text_baseline_y(clk_r.position.y, clk_r.size.y, 24)), cd_txt, HORIZONTAL_ALIGNMENT_CENTER, clk_r.size.x, 24, big_col)
	var yr_lbl := "%d 新年" % celeb_y
	var yr_w := maxf(84.0, M.measure_text_px(yr_lbl, 12) + 42.0)
	var yr_y := roundf(clk_r.end.y + (12.0 if not short_b else 8.0))
	if yr_y + 20.0 <= left_r.end.y - r_pad:
		var yr_r := Rect2(roundf(left_r.position.x + (left_r.size.x - yr_w) * 0.5), yr_y, yr_w, 20.0)
		M.draw_badge_pill(host, yr_r, "sparkle", yr_lbl, Color("#FFF2DE"), Color("#E2B678"), Color("#8C4D16"))

	var rx := right_r.position.x + r_pad
	var ry := right_r.position.y + r_pad
	var rw := right_r.size.x - r_pad * 2.0
	M.draw_text(host, f, Vector2(rx, ry + (13.0 if not short_b else 11.0)), "跨年好礼", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
	M.draw_stat_tile(host, Rect2(rx, ry + (20.0 if not short_b else 16.0), rw, 48.0 if not short_b else 36.0), "sparkle", "应援包", "荧光棒 · 气泡饮", M.COL_HOT_SIDE, short_b)
	var nye_items := ["item_glow_lightstick", "item_sparkling_cider", "hat_nye_silk_top", "furn_new_year_arch"]
	var n_sz := clampf(floorf((rw - 18.0) / 4.0), 28.0, 58.0 if tier == 2 else (50.0 if not short_b else 36.0))
	var n_y := ry + (78.0 if not short_b else 60.0)
	var nye_bot := (sec1.position.y if sec1.size.x > 0.0 else cta_r.position.y) - 8.0
	if n_y + n_sz <= nye_bot:
		var ng := floorf((rw - n_sz * 4.0) / 3.0)
		for ni in range(nye_items.size()):
			var nr := Rect2(rx + float(ni) * (n_sz + ng), n_y, n_sz, n_sz)
			if nr.end.x <= right_r.end.x - r_pad + 1.0:
				host.call("_draw_thumb_box", nr, nye_items[ni])
	var guide_y := n_y + n_sz + (10.0 if not short_b else 6.0)
	if nye_bot - guide_y >= 36.0:
		var gr := Rect2(rx, guide_y, rw, nye_bot - guide_y)
		M.draw_cozy_card(host, gr, Color("#F2F4FB"), Color("#C6CEE8"), Color(0, 0, 0, 0), 4.0)
		M.draw_text(host, f, Vector2(gr.position.x + 10.0, gr.position.y + (20.0 if not short_b else 15.0)), "迎新礼", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#354070"), true)
		M.draw_text(host, f, Vector2(gr.position.x + 10.0, gr.position.y + (40.0 if not short_b else 32.0)), M.fit_text_px("金色拱门 · 1,000 印记", rw - 20.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT)
	if sec1.size.x > 0.0:
		var en_s1: bool = bool(host.call("_is_btn_enabled", "sec1"))
		M.draw_icon_keycap(host, sec1, "star", "礼帽 · 500 G", "normal" if en_s1 else "locked", en_s1 and kstate.is_pressed("sec1"), en_s1 and kstate.is_hovered("sec1"))
	var en_cta: bool = bool(host.call("_is_btn_enabled", "cta"))
	var cta_n := ("举杯迎新" if en_cta else "已迎 %d" % celeb_y) if is_celeb else ("领应援包" if en_cta else "已领取")
	M.draw_icon_keycap(host, cta_r, "sparkle", cta_n, "coral" if en_cta else "locked", en_cta and kstate.is_pressed("cta"), en_cta and kstate.is_hovered("cta"))


static func draw_spring_view(host: Control, f: Font, compact: bool) -> void:
	var r_pad := _rpad(host)
	var short_b := _is_short_body(host)
	var left_r: Rect2 = host.get("_left_lcd_r") as Rect2
	var right_r: Rect2 = host.get("_right_lcd_r") as Rect2
	var cta_r: Rect2 = host.get("_cta_rect") as Rect2
	var sec1: Rect2 = host.get("_sec_btn1_rect") as Rect2
	var item_rects: Array = host.get("_item_rects") as Array
	var tier := int(host.get("_tier"))
	var kstate: M.KeycapState = host.get("_kstate") as M.KeycapState
	var db: Variant = host.get("db")

	var lx := left_r.position.x + r_pad
	var ly := left_r.position.y + r_pad
	var lw := left_r.size.x - r_pad * 2.0
	var ev_s: Dictionary = host.call("_current_ev_info") as Dictionary
	var gr_arr: Array = host.call("_effective_spring_greeted", ev_s) as Array
	var ros_ids: Array = host.call("_ordered_roster_ids") as Array
	var is_live := (String(ev_s.get("id", "")) == "spring_festival" and not bool(ev_s.get("rolled_back", false)))

	M.draw_text(host, f, Vector2(lx, ly + 13.0), "新春拜年 %d/%d" % [gr_arr.size(), maxi(1, ros_ids.size())], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#7A2622"), true)
	host.call("_draw_pager_for", f, "roster")
	var last_row_y := ly + 22.0
	for idx_ir in range(item_rects.size()):
		var ir: Dictionary = item_rects[idx_ir] as Dictionary
		if String(ir.get("kind", "")) != "spring_villager":
			continue
		var sr := ir["rect"] as Rect2
		last_row_y = maxf(last_row_y, sr.end.y)
		var vid := String(ir.get("vid", ""))
		var vnm := String(db.call("get_npc_name", vid)) if db != null else vid
		var done := gr_arr.has(vid)
		var can_g := is_live and not done
		var hov := kstate.is_hovered("item_%d" % idx_ir)
		var fill_s := Color("#EBF6EE") if done else (Color("#FDF1E8") if can_g else Color("#F4EFE3"))
		var bd_s := Color("#70B083") if done else (Color("#D9564E") if (can_g and hov) else Color("#DFB8AC"))
		M.draw_cozy_card(host, sr, fill_s, bd_s, Color(0, 0, 0, 0), 4.0)
		M.draw_led(host, Vector2(sr.position.x + 6.0, roundf(sr.position.y + (sr.size.y - 6.0) * 0.5)), done)
		var cy_s := M.text_baseline_y(sr.position.y, sr.size.y, 12)
		M.draw_text(host, f, Vector2(sr.position.x + 18.0, cy_s), M.fit_text_px(vnm, sr.size.x * 0.52, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
		var st_s := "已拜年" if done else ("拜年" if is_live else "未开放")
		M.draw_text(host, f, Vector2(sr.position.x, cy_s), st_s, HORIZONTAL_ALIGNMENT_RIGHT, sr.size.x - 7.0, 12, M.COL_ACCENT_TEXT if done else (Color("#C2423A") if is_live else M.COL_SCREEN_DIM))

	var cur_y := last_row_y + (8.0 if not short_b else 5.0)
	var rem_h := left_r.end.y - r_pad - cur_y
	if rem_h >= 40.0:
		var ban_h := (58.0 if rem_h >= 160.0 else (46.0 if rem_h >= 100.0 else 0.0)) if not short_b else (42.0 if rem_h >= 94.0 else 0.0)
		if ban_h > 0.0:
			var br := Rect2(lx, cur_y, lw, ban_h)
			M.draw_cozy_card(host, br, Color("#FEF2EB"), Color("#E6B5A8"), Color(0, 0, 0, 0), 4.0)
			var b_th := ban_h - 10.0
			host.call("_draw_thumb_box", Rect2(br.position.x + 6.0, br.position.y + 5.0, b_th, b_th), "furn_spring_lion_arch", Color("#FAF6EB"))
			var bx_t := br.position.x + b_th + 14.0
			var bw_t := br.end.x - bx_t - 8.0
			M.draw_text(host, f, Vector2(bx_t, br.position.y + (20.0 if not short_b else 17.0)), "拜年全园礼", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#8A2A24"), true)
			M.draw_text(host, f, Vector2(bx_t, br.position.y + (40.0 if not short_b else 34.0)), M.fit_text_px("迎福牌楼 · 1,000 印记", bw_t, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
			cur_y = br.end.y + (8.0 if not short_b else 5.0)
			rem_h = left_r.end.y - r_pad - cur_y

		if rem_h >= 34.0:
			var gal_r := Rect2(lx, cur_y, lw, rem_h)
			M.draw_cozy_card(host, gal_r, Color("#F6EFE2"), Color("#E0CDB9"), Color(0, 0, 0, 0), 4.0)
			var use_2rows := (rem_h >= (134.0 if not short_b else 88.0))
			var sp_ids := ["furn_spring_lion_arch", "furn_spring_kumquat_tree", "furn_spring_dumpling_platter", "furn_spring_couplet_screen", "hat_lion_dance_hood", "furn_spring_rice_cake_box", "item_spring_lantern_hand", "item_red_envelope"] if use_2rows else ["furn_spring_kumquat_tree", "furn_spring_dumpling_platter", "furn_spring_couplet_screen", "hat_lion_dance_hood", "furn_spring_rice_cake_box"]
			var cols_sp := 4 if use_2rows else 5
			var rows_sp := 2 if use_2rows else 1
			var top_off := 21.0 if (not compact and rem_h >= 68.0) else 5.0
			if top_off >= 18.0:
				M.draw_text(host, f, Vector2(gal_r.position.x + 10.0, gal_r.position.y + 15.0), "新春年货", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#8A2A24"))
			var g_sp := 2.0 if not short_b else 2.0
			var g_sp_y := 6.0 if not short_b else 4.0
			var avail_g_h := rem_h - top_off - 6.0
			var cw_sp := floorf((lw - 8.0 - g_sp * float(cols_sp - 1)) / float(cols_sp))
			var ch_sp := floorf((avail_g_h - g_sp_y * float(rows_sp - 1)) / float(rows_sp))
			var lbl_sp := (not compact and ch_sp >= 60.0)
			var th_sp := clampf(minf(cw_sp - 6.0, ch_sp - (18.0 if lbl_sp else 2.0)), 22.0, 58.0 if tier == 2 else (50.0 if not short_b else 36.0))
			var tot_w := float(cols_sp) * cw_sp + float(cols_sp - 1) * g_sp
			var sx_0 := roundf(gal_r.position.x + (lw - tot_w) * 0.5)
			var tot_h := float(rows_sp) * ch_sp + float(rows_sp - 1) * g_sp_y
			var sy_0 := roundf(gal_r.position.y + top_off + maxf(0.0, (avail_g_h - tot_h) * 0.5))
			for idx_sp in range(sp_ids.size()):
				var cx_s := idx_sp % cols_sp
				var cy_s := idx_sp / cols_sp
				var cr_s := Rect2(sx_0 + float(cx_s) * (cw_sp + g_sp), sy_0 + float(cy_s) * (ch_sp + g_sp_y), cw_sp, ch_sp)
				var thr_s := Rect2(roundf(cr_s.position.x + (cw_sp - th_sp) * 0.5), cr_s.position.y + 1.0, th_sp, th_sp)
				if thr_s.end.y <= gal_r.end.y - 3.0:
					host.call("_draw_thumb_box", thr_s, sp_ids[idx_sp], Color("#FCEFE8"))
					if lbl_sp:
						var snm: String = String(db.call("get_item_name", sp_ids[idx_sp])) if db != null else String(sp_ids[idx_sp])
						M.draw_text(host, f, Vector2(cr_s.position.x, thr_s.end.y + 14.0), M.fit_text_px(snm, cw_sp, 12), HORIZONTAL_ALIGNMENT_CENTER, cw_sp, 12, M.COL_INK_DEEP)

	var rx := right_r.position.x + r_pad
	var ry := right_r.position.y + r_pad
	var rw := right_r.size.x - r_pad * 2.0
	var day_lbl := "除夕" if String(ev_s.get("phase", "")) == "eve" else ("正月初%d" % clampi(int(ev_s.get("spring_day_index", 1)), 1, 3))
	M.draw_text(host, f, Vector2(rx, ry + (13.0 if not short_b else 11.0)), "年货亭", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#7A2622"), true)
	M.draw_stat_tile(host, Rect2(rx, ry + (20.0 if not short_b else 16.0), rw, 48.0 if not short_b else 36.0), "gift", day_lbl, "红封 1,688 · 宫灯", Color("#C2423A"), short_b)
	var r_items := ["item_red_envelope", "item_spring_lantern_hand", "furn_spring_rice_cake_box"]
	var r_sz := clampf(floorf((rw - 16.0) / 3.0), 30.0, 74.0 if tier == 2 else (62.0 if not short_b else 44.0))
	var sp_top := ry + (76.0 if not short_b else 60.0)
	var sp_bot := (sec1.position.y if sec1.size.x > 0.0 else cta_r.position.y) - 8.0
	var r_y := roundf(sp_top + maxf(0.0, (sp_bot - sp_top - r_sz) * 0.5))
	if r_y + r_sz <= sp_bot:
		var rg_r := floorf((rw - r_sz * 3.0) / 2.0)
		for ri in range(r_items.size()):
			var rr := Rect2(rx + float(ri) * (r_sz + rg_r), r_y, r_sz, r_sz)
			if rr.end.x <= right_r.end.x - r_pad + 1.0:
				host.call("_draw_thumb_box", rr, r_items[ri], Color("#FCEFE8"))
	if sec1.size.x > 0.0:
		var en_s1: bool = bool(host.call("_is_btn_enabled", "sec1"))
		M.draw_icon_keycap(host, sec1, "sparkle", "年货抽签 · 500 G", "gold" if en_s1 else "locked", en_s1 and kstate.is_pressed("sec1"), en_s1 and kstate.is_hovered("sec1"))
	var en_cta: bool = bool(host.call("_is_btn_enabled", "cta"))
	var cta_s := "领红封 · 1,688 G" if en_cta else "已领红封"
	M.draw_icon_keycap(host, cta_r, "gift", cta_s, "coral" if en_cta else "locked", en_cta and kstate.is_pressed("cta"), en_cta and kstate.is_hovered("cta"))


static func draw_cherry_view(host: Control, f: Font, compact: bool) -> void:
	var r_pad := _rpad(host)
	var short_b := _is_short_body(host)
	var left_r: Rect2 = host.get("_left_lcd_r") as Rect2
	var right_r: Rect2 = host.get("_right_lcd_r") as Rect2
	var cta_r: Rect2 = host.get("_cta_rect") as Rect2
	var tier := int(host.get("_tier"))
	var kstate: M.KeycapState = host.get("_kstate") as M.KeycapState
	var sev: Variant = host.get("seasonal_events")
	var db: Variant = host.get("db")
	var pockets: Variant = host.get("pockets")

	var lx := left_r.position.x + r_pad
	var ly := left_r.position.y + r_pad
	var lw := left_r.size.x - r_pad * 2.0
	var caught := int(sev.get("petals_caught_total")) if sev != null else 0
	var p_cnt := int(pockets.call("count_item", "cherry_blossom_petal")) if pockets != null else 0
	M.draw_text(host, f, Vector2(lx, ly + (13.0 if not short_b else 11.0)), "樱花祭", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
	M.draw_stat_tile(host, Rect2(lx, ly + (20.0 if not short_b else 16.0), lw, 48.0 if not short_b else 36.0), "leaf", "花瓣 / 累计", "%d / %d" % [p_cnt, caught], M.COL_HOT_SIDE, short_b)
	var guide_top := ly + (76.0 if not short_b else 60.0)
	var guide_r := Rect2(lx, guide_top, lw, left_r.end.y - r_pad - guide_top)
	if guide_r.size.y >= 54.0:
		M.draw_cozy_card(host, guide_r, Color("#FDF2F6"), Color("#E6B8CA"), Color(0, 0, 0, 0), 4.0)
		var p_sz := clampf(minf(guide_r.size.y - 34.0, 88.0 if not short_b else 52.0), 32.0, 88.0)
		var p_blk_h := p_sz + (20.0 if not short_b else 16.0)
		var p_y0 := roundf(guide_r.position.y + maxf(6.0, (guide_r.size.y - p_blk_h) * 0.5))
		host.call("_draw_thumb_box", Rect2(roundf(guide_r.position.x + (guide_r.size.x - p_sz) * 0.5), p_y0, p_sz, p_sz), "cherry_blossom_petal", Color("#FAF6EB"))
		M.draw_text(host, f, Vector2(guide_r.position.x, p_y0 + p_sz + (17.0 if not short_b else 14.0)), "樱花花瓣", HORIZONTAL_ALIGNMENT_CENTER, guide_r.size.x, 12, Color("#7A3950"))

	var rx := right_r.position.x + r_pad
	var ry := right_r.position.y + r_pad
	var rw := right_r.size.x - r_pad * 2.0
	M.draw_text(host, f, Vector2(rx, ry + (13.0 if not short_b else 11.0)), "限定工作台", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
	var cb_items := ["furn_outdoor_picnic_set", "furn_blossom_viewing_lantern", "furn_cherry_blossom_bonsai", "furn_cherry_blossom_branches", "furn_cherry_blossom_pond_stone", "furn_sakura_petal_pile"]
	var avail_cb := cta_r.position.y - 8.0 - (ry + 22.0)
	var cb_g := 8.0 if not short_b else 5.0
	var cb_w := floorf((rw - cb_g * 2.0) / 3.0)
	var cb_h := floorf((avail_cb - cb_g) * 0.5)
	var show_lbl_cb := (not compact and cb_h >= 62.0)
	var cb_sz := clampf(minf(cb_w, cb_h - (16.0 if show_lbl_cb else 2.0)), 28.0, 74.0 if tier == 2 else (62.0 if not short_b else 42.0))
	for cbi in range(cb_items.size()):
		var cx_b := rx + float(cbi % 3) * (cb_w + cb_g)
		var cy_b := ry + 22.0 + float(cbi / 3) * (cb_h + cb_g)
		var cbr := Rect2(roundf(cx_b + (cb_w - cb_sz) * 0.5), cy_b, cb_sz, cb_sz)
		if cbr.end.x <= right_r.end.x - r_pad + 1.0 and cbr.end.y <= cta_r.position.y - 4.0:
			host.call("_draw_thumb_box", cbr, cb_items[cbi])
			if show_lbl_cb and cbr.end.y + 14.0 <= cta_r.position.y - 4.0:
				var cnm: String = String(db.call("get_item_name", cb_items[cbi])) if db != null else String(cb_items[cbi])
				M.draw_text(host, f, Vector2(cx_b, cbr.end.y + 13.0), M.fit_text_px(cnm, cb_w, 12), HORIZONTAL_ALIGNMENT_CENTER, cb_w, 12, M.COL_INK_DEEP)
	M.draw_icon_keycap(host, cta_r, "leaf", "出发", "coral", kstate.is_pressed("cta"), kstate.is_hovered("cta"))
