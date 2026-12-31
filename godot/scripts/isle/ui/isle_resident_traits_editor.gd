extends RefCounted
class_name IsleResidentTraitsEditor
## Reusable Millennium hardware editor view-controller for a resident's structured
## chronotype (早起/普通/夜猫子), traits (0..5, 3 opposite pairs + 10 independent), and hobbies (0..5).
## Fits cleanly with zero scrolling, zero truncation, and zero overlap from 440x276 through 1320x828.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const T = preload("res://scripts/isle/core/isle_resident_traits.gd")

const TAB_TRAITS := "traits"
const TAB_HOBBIES := "hobbies"
const TAB_DUTIES := "duties"
const TAB_HABITS := "habits"

var initial_traits: Array = []
var initial_hobbies: Array = []
var initial_duties: Array = []
var initial_chronotype: String = T.DEFAULT_CHRONOTYPE
var initial_learned_habits: Array = []
var initial_habit_counts: Dictionary = {}

var draft_traits: Array = []
var draft_hobbies: Array = []
var draft_duties: Array = []
var draft_chronotype: String = T.DEFAULT_CHRONOTYPE
var draft_learned_habits: Array = []
var draft_habit_counts: Dictionary = {}

var active_tab: String = TAB_TRAITS
var feedback_text: String = ""
var feedback_is_error: bool = false

var chrono_rects: Dictionary = {} # chrono_str -> Rect2
var tab_rects: Dictionary = {} # "traits"|"hobbies"|"duties"|"habits" -> Rect2
var trait_rects: Dictionary = {} # trait_str -> Rect2
var hobby_rects: Dictionary = {} # hobby_str -> Rect2
var duty_rects: Dictionary = {} # duty_str -> Rect2
var habit_row_rects: Array[Rect2] = []
var habit_rm_rects: Dictionary = {} # hkey -> Rect2
var pair_frame_rects: Array[Rect2] = []
var clear_rect: Rect2 = Rect2()
var clear_habits_rect: Rect2 = Rect2()
var bounds_rect: Rect2 = Rect2()
var _hit_rects: Dictionary = {}


func load_from_state(st: IsleResidentState) -> void:
	if st == null:
		load_values([], [], T.DEFAULT_CHRONOTYPE, [], [], {})
		return
	load_values(st.traits, st.hobbies, st.chronotype, st.duties, st.learned_habits, st.habit_counts)


func load_values(
	p_traits: Array,
	p_hobbies: Array,
	p_chronotype: String,
	p_duties: Array = [],
	p_learned_habits: Array = [],
	p_habit_counts: Dictionary = {}
) -> void:
	var clean_t := T.copy_clean_strings(p_traits)
	var clean_h := T.copy_clean_strings(p_hobbies)
	var clean_d := T.copy_clean_strings(p_duties)
	var clean_lh := T.copy_clean_strings(p_learned_habits)
	var clean_hc := T.copy_clean_habit_counts(p_habit_counts)
	var clean_c := p_chronotype if T.is_valid_chronotype(p_chronotype) else T.DEFAULT_CHRONOTYPE
	initial_traits = clean_t.duplicate()
	initial_hobbies = clean_h.duplicate()
	initial_duties = clean_d.duplicate()
	initial_chronotype = clean_c
	initial_learned_habits = clean_lh.duplicate()
	initial_habit_counts = clean_hc.duplicate()
	draft_traits = clean_t.duplicate()
	draft_hobbies = clean_h.duplicate()
	draft_duties = clean_d.duplicate()
	draft_chronotype = clean_c
	draft_learned_habits = clean_lh.duplicate()
	draft_habit_counts = clean_hc.duplicate()
	active_tab = TAB_TRAITS
	feedback_text = ""
	feedback_is_error = false


func mark_saved() -> void:
	initial_traits = draft_traits.duplicate()
	initial_hobbies = draft_hobbies.duplicate()
	initial_duties = draft_duties.duplicate()
	initial_chronotype = draft_chronotype
	initial_learned_habits = draft_learned_habits.duplicate()
	initial_habit_counts = draft_habit_counts.duplicate()
	feedback_text = ""
	feedback_is_error = false


func is_dirty() -> bool:
	if not T.equals_profile(
		initial_traits,
		initial_hobbies,
		initial_chronotype,
		draft_traits,
		draft_hobbies,
		draft_chronotype,
		initial_duties,
		draft_duties,
		initial_learned_habits,
		draft_learned_habits
	):
		return true
	return initial_habit_counts != draft_habit_counts


func is_habits_dirty() -> bool:
	return initial_learned_habits != draft_learned_habits or initial_habit_counts != draft_habit_counts


func set_feedback(msg: String, is_err: bool = false) -> void:
	feedback_text = msg
	feedback_is_error = is_err


func clear_layout() -> void:
	chrono_rects.clear()
	tab_rects.clear()
	trait_rects.clear()
	hobby_rects.clear()
	duty_rects.clear()
	habit_row_rects.clear()
	habit_rm_rects.clear()
	pair_frame_rects.clear()
	clear_rect = Rect2()
	clear_habits_rect = Rect2()
	_hit_rects.clear()


func get_hit_rects() -> Dictionary:
	return _hit_rects


func _has_any_non_default() -> bool:
	return not T.is_default_empty(draft_traits, draft_hobbies, draft_chronotype, draft_duties)


func compute_layout(bounds: Rect2, is_desk: bool) -> void:
	bounds_rect = bounds
	clear_layout()
	if bounds.size.x < 120.0 or bounds.size.y < 90.0:
		return

	var x0 := roundf(bounds.position.x)
	var y0 := roundf(bounds.position.y)
	var w := roundf(bounds.size.x)
	var top_h := 26.0 if (is_desk and bounds.size.y >= 210.0) else 24.0

	# Band 1: Chronotype 3-way selector (left) + Traits/Hobbies/Duties/Habits counter tabs (right).
	var wide_bar := w >= 486.0
	var lbl_w := 30.0 if wide_bar else 25.0
	var c_gap := 3.0 if wide_bar else 2.0
	var c_widths: Array[float] = [42.0, 42.0, 54.0]
	if not wide_bar:
		c_widths = [32.0, 32.0, 44.0]
	var chrono_total_w := lbl_w + c_widths[0] + c_widths[1] + c_widths[2] + c_gap * 2.0
	var tab_gap := 3.0 if wide_bar else 2.0
	var single_row_avail := w - chrono_total_w - 4.0 - tab_gap * 3.0
	var single_row_tab_w := floorf(single_row_avail / 4.0)
	var tab_w := 68.0 if (is_desk and wide_bar) else clampf(single_row_tab_w, 56.0, 68.0)
	var tabs_total_w := tab_w * 4.0 + tab_gap * 3.0
	var stacked_top := (chrono_total_w + tabs_total_w + 4.0) > w
	if stacked_top:
		tab_w = clampf(floorf((w - tab_gap * 3.0) / 4.0), 56.0, 68.0)
		tabs_total_w = tab_w * 4.0 + tab_gap * 3.0

	var cx := x0 + lbl_w
	for ci in range(T.CHRONOTYPES.size()):
		var cname := T.CHRONOTYPES[ci]
		var cw := c_widths[ci]
		var cr := Rect2(roundf(cx), y0, cw, top_h)
		chrono_rects[cname] = cr
		_hit_rects["tr_chrono_%d" % ci] = cr
		cx += cw + c_gap

	var tab_y := y0 + top_h + 4.0 if stacked_top else y0
	var tab_x0 := x0 if stacked_top else roundf(x0 + w - tabs_total_w)
	var tr_tab_r := Rect2(tab_x0, tab_y, tab_w, top_h)
	var hb_tab_r := Rect2(roundf(tab_x0 + tab_w + tab_gap), tab_y, tab_w, top_h)
	var du_tab_r := Rect2(roundf(tab_x0 + (tab_w + tab_gap) * 2.0), tab_y, tab_w, top_h)
	var ha_tab_r := Rect2(roundf(tab_x0 + (tab_w + tab_gap) * 3.0), tab_y, tab_w, top_h)
	tab_rects[TAB_TRAITS] = tr_tab_r
	tab_rects[TAB_HOBBIES] = hb_tab_r
	tab_rects[TAB_DUTIES] = du_tab_r
	tab_rects[TAB_HABITS] = ha_tab_r
	_hit_rects["tr_tab_traits"] = tr_tab_r
	_hit_rects["tr_tab_hobbies"] = hb_tab_r
	_hit_rects["tr_tab_duties"] = du_tab_r
	_hit_rects["tr_tab_habits"] = ha_tab_r

	var top_bottom := tab_y + top_h
	var grid_y0 := top_bottom + (9.0 if is_desk else 7.0)
	var footer_h := 20.0
	var footer_y := roundf(bounds.end.y - footer_h)
	var grid_h := maxf(76.0, footer_y - 4.0 - grid_y0)

	if active_tab == TAB_HABITS:
		if not draft_learned_habits.is_empty() or not draft_habit_counts.is_empty():
			var clh_w := 60.0
			clear_habits_rect = Rect2(roundf(x0 + w - clh_w), footer_y, clh_w, footer_h)
			_hit_rects["tr_clear_habits"] = clear_habits_rect
	elif _has_any_non_default():
		var clr_w := 42.0
		clear_rect = Rect2(roundf(x0 + w - clr_w), footer_y, clr_w, footer_h)
		_hit_rects["tr_clear"] = clear_rect

	# Band 2: Active selection grid (zero scroll, zero overlap, zero truncation at >= 440x276).
	if active_tab == TAB_TRAITS:
		var outer_gap := 8.0 if w < 440.0 else 10.0
		var pair_pad_x := 3.0
		var pair_pad_y := 2.0
		var pair_in_gap := 4.0
		var row_gap := 4.0 if grid_h < 120.0 else (6.0 if grid_h < 155.0 else 8.0)
		var max_rh := 26.0 if grid_h < 125.0 else 30.0
		var row_h := clampf(floorf((grid_h - pair_pad_y * 2.0 - row_gap * 2.0) / 3.0), 22.0, max_rh)
		var pair_box_h := row_h + pair_pad_y * 2.0
		var pair_w := floorf((w - outer_gap * 2.0) / 3.0)
		var pair_row_total := pair_w * 3.0 + outer_gap * 2.0
		var pair_x0 := roundf(x0 + floorf((w - pair_row_total) * 0.5))

		for pi in range(T.MUTUALLY_EXCLUSIVE_TRAIT_PAIRS.size()):
			var pair := T.MUTUALLY_EXCLUSIVE_TRAIT_PAIRS[pi] as Array
			var px := roundf(pair_x0 + float(pi) * (pair_w + outer_gap))
			var frame_r := Rect2(px, roundf(grid_y0), pair_w, pair_box_h)
			pair_frame_rects.append(frame_r)
			var half_w := floorf((pair_w - pair_pad_x * 2.0 - pair_in_gap) * 0.5)
			var left_t := String(pair[0])
			var right_t := String(pair[1])
			var lr := Rect2(roundf(px + pair_pad_x), roundf(grid_y0 + pair_pad_y), half_w, row_h)
			var rr := Rect2(roundf(px + pair_w - pair_pad_x - half_w), roundf(grid_y0 + pair_pad_y), half_w, row_h)
			trait_rects[left_t] = lr
			trait_rects[right_t] = rr
			_hit_rects["tr_trait_%s" % left_t] = lr
			_hit_rects["tr_trait_%s" % right_t] = rr

		var col_gap := 5.0 if w < 440.0 else 6.0
		var chip_w := floorf((w - col_gap * 4.0) / 5.0)
		var ind_total_w := chip_w * 5.0 + col_gap * 4.0
		var ind_x0 := roundf(x0 + floorf((w - ind_total_w) * 0.5))
		var ind_y0 := roundf(grid_y0 + pair_box_h + row_gap)
		for idx in range(T.INDEPENDENT_TRAITS.size()):
			var tname := T.INDEPENDENT_TRAITS[idx]
			var col := idx % 5
			var row := idx / 5
			var tr := Rect2(
				roundf(ind_x0 + float(col) * (chip_w + col_gap)),
				roundf(ind_y0 + float(row) * (row_h + row_gap)),
				chip_w,
				row_h
			)
			trait_rects[tname] = tr
			_hit_rects["tr_trait_%s" % tname] = tr
	elif active_tab == TAB_HOBBIES:
		var col_gap := 5.0 if w < 440.0 else 6.0
		var row_gap := 2.0 if grid_h < 98.0 else (3.0 if grid_h < 118.0 else (5.0 if grid_h < 148.0 else 6.0))
		var max_rh := 26.0 if grid_h < 125.0 else 30.0
		var row_h := clampf(floorf((grid_h - row_gap * 3.0) / 4.0), 20.0, max_rh)
		var chip_w := floorf((w - col_gap * 4.0) / 5.0)
		var grid_total_w := chip_w * 5.0 + col_gap * 4.0
		var gx0 := roundf(x0 + floorf((w - grid_total_w) * 0.5))
		for idx in range(T.ALL_HOBBIES.size()):
			var hname := T.ALL_HOBBIES[idx]
			var col := idx % 5
			var row := idx / 5
			var hr := Rect2(
				roundf(gx0 + float(col) * (chip_w + col_gap)),
				roundf(grid_y0 + float(row) * (row_h + row_gap)),
				chip_w,
				row_h
			)
			hobby_rects[hname] = hr
			_hit_rects["tr_hobby_%s" % hname] = hr
	elif active_tab == TAB_DUTIES:
		var col_gap := 8.0 if w < 440.0 else 10.0
		var row_gap := 8.0 if grid_h < 120.0 else 10.0
		var row_h := clampf(floorf((grid_h - row_gap) / 2.0), 26.0, 38.0)
		var chip_w := floorf((w - col_gap * 2.0) / 3.0)
		var grid_total_w := chip_w * 3.0 + col_gap * 2.0
		var gx0 := roundf(x0 + floorf((w - grid_total_w) * 0.5))
		var grid_total_h := row_h * 2.0 + row_gap
		var gy0 := roundf(grid_y0 + maxf(0.0, floorf((grid_h - grid_total_h) * 0.35)))
		for idx in range(T.ALL_DUTIES.size()):
			var dname := T.ALL_DUTIES[idx]
			var col := idx % 3
			var row := idx / 3
			var dr := Rect2(
				roundf(gx0 + float(col) * (chip_w + col_gap)),
				roundf(gy0 + float(row) * (row_h + row_gap)),
				chip_w,
				row_h
			)
			duty_rects[dname] = dr
			_hit_rects["tr_duty_%s" % dname] = dr
	else:
		var row_gap_h := 4.0 if grid_h < 100.0 else 6.0
		var row_h_h := clampf(floorf((grid_h - row_gap_h * 2.0) / 3.0), 22.0, 32.0)
		var rm_w := 26.0
		var rm_gap := 6.0
		var card_w := maxf(80.0, w - rm_w - rm_gap)
		for hi in range(mini(T.MAX_LEARNED_HABITS, draft_learned_habits.size())):
			var hkey := String(draft_learned_habits[hi])
			var ry := roundf(grid_y0 + float(hi) * (row_h_h + row_gap_h))
			var row_r := Rect2(x0, ry, card_w, row_h_h)
			var rm_r := Rect2(roundf(x0 + card_w + rm_gap), ry, rm_w, row_h_h)
			habit_row_rects.append(row_r)
			habit_rm_rects[hkey] = rm_r
			_hit_rects["tr_habit_rm_%d" % hi] = rm_r


func draw_into(ci: CanvasItem, f: Font, bounds: Rect2, is_desk: bool, kstate: M.KeycapState) -> void:
	compute_layout(bounds, is_desk)
	if bounds.size.x < 120.0 or bounds.size.y < 90.0:
		return

	var x0 := roundf(bounds.position.x)
	var y0 := roundf(bounds.position.y)
	var w := roundf(bounds.size.x)
	var first_chrono_r := chrono_rects.get(T.CHRONOTYPES[0], Rect2()) as Rect2
	var top_h := first_chrono_r.size.y if first_chrono_r.has_area() else 24.0

	# Chronotype label + 3-way segmented keycaps
	M.draw_text(ci, f, Vector2(x0, M.text_baseline_y(y0, top_h, 12)), "作息", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
	for ci_idx in range(T.CHRONOTYPES.size()):
		var cname := T.CHRONOTYPES[ci_idx]
		var cr := chrono_rects.get(cname, Rect2()) as Rect2
		if not cr.has_area():
			continue
		var is_sel := (draft_chronotype == cname)
		var hk := "tr_chrono_%d" % ci_idx
		var face := M.draw_keycap(ci, cr, "mint" if is_sel else "normal", kstate.is_pressed(hk), kstate.is_hovered(hk) or is_sel)
		M.draw_text(ci, f, Vector2(face.position.x, M.text_baseline_y(face.position.y, face.size.y, 12)), cname, HORIZONTAL_ALIGNMENT_CENTER, face.size.x, 12, M.COL_ON_INK if is_sel else M.COL_INK_DEEP)

	# Section tabs: 性格 n/5 | 爱好 n/5 | 分工 n/6 | 习惯 n/3
	var tab_specs := [
		{"id": TAB_TRAITS, "hk": "tr_tab_traits", "lbl": "性格 %d/%d" % [draft_traits.size(), T.MAX_TRAITS]},
		{"id": TAB_HOBBIES, "hk": "tr_tab_hobbies", "lbl": "爱好 %d/%d" % [draft_hobbies.size(), T.MAX_HOBBIES]},
		{"id": TAB_DUTIES, "hk": "tr_tab_duties", "lbl": "分工 %d/%d" % [draft_duties.size(), T.MAX_DUTIES]},
		{"id": TAB_HABITS, "hk": "tr_tab_habits", "lbl": "习惯 %d/%d" % [draft_learned_habits.size(), T.MAX_LEARNED_HABITS]},
	]
	for ts in tab_specs:
		var tid := String(ts["id"])
		var tr := tab_rects.get(tid, Rect2()) as Rect2
		if not tr.has_area():
			continue
		var is_act := (active_tab == tid)
		var hk := String(ts["hk"])
		var face := M.draw_keycap(ci, tr, "mint" if is_act else "normal", kstate.is_pressed(hk), kstate.is_hovered(hk) or is_act)
		M.draw_text(ci, f, Vector2(face.position.x, M.text_baseline_y(face.position.y, face.size.y, 12)), String(ts["lbl"]), HORIZONTAL_ALIGNMENT_CENTER, face.size.x, 12, M.COL_ON_INK if is_act else M.COL_INK_DEEP)

	var du_r := tab_rects.get(TAB_DUTIES, tab_rects.get(TAB_HOBBIES, Rect2())) as Rect2
	var sep_y := (du_r.end.y if du_r.has_area() else (y0 + top_h)) + 3.0
	M.draw_hairline(ci, x0, sep_y, w)

	# Selection Grid
	if active_tab == TAB_TRAITS:
		var at_cap := draft_traits.size() >= T.MAX_TRAITS
		for pi in range(T.MUTUALLY_EXCLUSIVE_TRAIT_PAIRS.size()):
			var pair := T.MUTUALLY_EXCLUSIVE_TRAIT_PAIRS[pi] as Array
			var left_t := String(pair[0])
			var right_t := String(pair[1])
			var pair_has_sel := draft_traits.has(left_t) or draft_traits.has(right_t)
			if pi < pair_frame_rects.size():
				var fr := pair_frame_rects[pi]
				M._draw_round_box(
					ci,
					fr,
					Color("#EAF4EC") if pair_has_sel else Color("#EFE8D6"),
					Color("#88BE98") if pair_has_sel else Color("#CFC5AF"),
					1,
					6
				)
				var mid_x := roundf(fr.position.x + fr.size.x * 0.5)
				M.draw_hairline(ci, mid_x, fr.position.y + 4.0, fr.size.y - 8.0, true, Color("#D6CCB6"))
			for tname in [left_t, right_t]:
				var tr := trait_rects.get(tname, Rect2()) as Rect2
				if not tr.has_area():
					continue
				var is_sel := draft_traits.has(tname)
				var opp_sel := draft_traits.has(T.opposite_trait(tname))
				var blocked := at_cap and not is_sel and not opp_sel
				var hk := "tr_trait_%s" % tname
				var tone := "mint" if is_sel else ("locked" if blocked else "normal")
				var face := M.draw_keycap(ci, tr, tone, not blocked and kstate.is_pressed(hk), (not blocked and kstate.is_hovered(hk)) or is_sel)
				var fg := M.COL_ON_INK if is_sel else (M.COL_SCREEN_DIM if blocked else M.COL_INK_DEEP)
				M.draw_text(ci, f, Vector2(face.position.x, M.text_baseline_y(face.position.y, face.size.y, 12)), tname, HORIZONTAL_ALIGNMENT_CENTER, face.size.x, 12, fg)

		for tname in T.INDEPENDENT_TRAITS:
			var tr := trait_rects.get(tname, Rect2()) as Rect2
			if not tr.has_area():
				continue
			var is_sel := draft_traits.has(tname)
			var blocked := at_cap and not is_sel
			var hk := "tr_trait_%s" % tname
			var tone := "mint" if is_sel else ("locked" if blocked else "normal")
			var face := M.draw_keycap(ci, tr, tone, not blocked and kstate.is_pressed(hk), (not blocked and kstate.is_hovered(hk)) or is_sel)
			var fg := M.COL_ON_INK if is_sel else (M.COL_SCREEN_DIM if blocked else M.COL_INK_DEEP)
			M.draw_text(ci, f, Vector2(face.position.x, M.text_baseline_y(face.position.y, face.size.y, 12)), tname, HORIZONTAL_ALIGNMENT_CENTER, face.size.x, 12, fg)
	elif active_tab == TAB_HOBBIES:
		var at_cap := draft_hobbies.size() >= T.MAX_HOBBIES
		for hname in T.ALL_HOBBIES:
			var hr := hobby_rects.get(hname, Rect2()) as Rect2
			if not hr.has_area():
				continue
			var is_sel := draft_hobbies.has(hname)
			var blocked := at_cap and not is_sel
			var hk := "tr_hobby_%s" % hname
			var tone := "mint" if is_sel else ("locked" if blocked else "normal")
			var face := M.draw_keycap(ci, hr, tone, not blocked and kstate.is_pressed(hk), (not blocked and kstate.is_hovered(hk)) or is_sel)
			var fg := M.COL_ON_INK if is_sel else (M.COL_SCREEN_DIM if blocked else M.COL_INK_DEEP)
			M.draw_text(ci, f, Vector2(face.position.x, M.text_baseline_y(face.position.y, face.size.y, 12)), hname, HORIZONTAL_ALIGNMENT_CENTER, face.size.x, 12, fg)
	elif active_tab == TAB_DUTIES:
		for dname in T.ALL_DUTIES:
			var dr := duty_rects.get(dname, Rect2()) as Rect2
			if not dr.has_area():
				continue
			var is_sel := draft_duties.has(dname)
			var hk := "tr_duty_%s" % dname
			var face := M.draw_keycap(ci, dr, "mint" if is_sel else "normal", kstate.is_pressed(hk), kstate.is_hovered(hk) or is_sel)
			var fg := M.COL_ON_INK if is_sel else M.COL_INK_DEEP
			M.draw_text(ci, f, Vector2(face.position.x, M.text_baseline_y(face.position.y, face.size.y, 12)), dname, HORIZONTAL_ALIGNMENT_CENTER, face.size.x, 12, fg)
	else:
		if draft_learned_habits.is_empty():
			var empty_y := roundf(sep_y + 24.0)
			M.draw_text(ci, f, Vector2(x0, empty_y), "暂无习惯", HORIZONTAL_ALIGNMENT_CENTER, w, 12, M.COL_SCREEN_DIM)
		else:
			var ic_x := M.get_duotone_icon("close", 12, false)
			for hi in range(mini(habit_row_rects.size(), draft_learned_habits.size())):
				var hkey := String(draft_learned_habits[hi])
				var row_r := habit_row_rects[hi]
				M._draw_round_box(ci, row_r, Color("#F6F1E3"), Color("#CFC5AF"), 1, 5)
				var hlbl := T.format_habit_label(hkey)
				M.draw_text(ci, f, Vector2(row_r.position.x + 8.0, M.text_baseline_y(row_r.position.y, row_r.size.y, 12)), M.fit_text_px(hlbl, maxf(40.0, row_r.size.x - 16.0), 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
				var rm_r := habit_rm_rects.get(hkey, Rect2()) as Rect2
				if rm_r.has_area():
					var hk_rm := "tr_habit_rm_%d" % hi
					var rface := M.draw_keycap(ci, rm_r, "normal", kstate.is_pressed(hk_rm), kstate.is_hovered(hk_rm))
					if ic_x != null:
						ci.draw_texture(ic_x, Vector2(roundf(rface.position.x + (rface.size.x - 12.0) * 0.5), roundf(rface.position.y + (rface.size.y - 12.0) * 0.5)))
					else:
						M.draw_text(ci, f, Vector2(rface.position.x, M.text_baseline_y(rface.position.y, rface.size.y, 12)), "×", HORIZONTAL_ALIGNMENT_CENTER, rface.size.x, 12, M.COL_SCREEN_DIM)

	# Band 3: Bottom summary / feedback strip + compact Clear keycap
	var footer_h := 20.0
	var footer_y := roundf(bounds.end.y - footer_h)
	var active_clr_r := clear_habits_rect if clear_habits_rect.has_area() else clear_rect
	var sum_w := w - (active_clr_r.size.x + 6.0 if active_clr_r.has_area() else 0.0)
	if clear_habits_rect.has_area():
		var chface := M.draw_keycap(ci, clear_habits_rect, "normal", kstate.is_pressed("tr_clear_habits"), kstate.is_hovered("tr_clear_habits"))
		M.draw_text(ci, f, Vector2(chface.position.x, M.text_baseline_y(chface.position.y, chface.size.y, 12)), "清除习惯", HORIZONTAL_ALIGNMENT_CENTER, chface.size.x, 12, M.COL_SCREEN_DIM)
	elif clear_rect.has_area():
		var cface := M.draw_keycap(ci, clear_rect, "normal", kstate.is_pressed("tr_clear"), kstate.is_hovered("tr_clear"))
		M.draw_text(ci, f, Vector2(cface.position.x, M.text_baseline_y(cface.position.y, cface.size.y, 12)), "清空", HORIZONTAL_ALIGNMENT_CENTER, cface.size.x, 12, M.COL_SCREEN_DIM)
	if not feedback_text.is_empty():
		var fcol := M.COL_DANGER if feedback_is_error else M.STATUS_WARN_FG
		M.draw_text(ci, f, Vector2(x0, M.text_baseline_y(footer_y, footer_h, 12)), M.fit_text_px(feedback_text, sum_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, fcol)
	else:
		var sum_txt := T.format_summary_for_width(
			draft_traits,
			draft_hobbies,
			draft_chronotype,
			sum_w,
			func(s: String) -> float: return M.measure_text_px(s, 12),
			draft_duties
		)
		M.draw_text(ci, f, Vector2(x0, M.text_baseline_y(footer_y, footer_h, 12)), sum_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)


func handle_click(mp: Vector2, host: Node) -> Dictionary:
	## Handles a left mouse click inside the traits editor; returns {"handled": bool, "changed": bool}.
	for cname in T.CHRONOTYPES:
		var cr := chrono_rects.get(cname, Rect2()) as Rect2
		if cr.has_area() and cr.has_point(mp):
			var changed := (draft_chronotype != cname)
			draft_chronotype = cname
			feedback_text = ""
			feedback_is_error = false
			ValleyPocketUiTheme.play_sfx("tab", host)
			return {"handled": true, "changed": changed}

	for tid in [TAB_TRAITS, TAB_HOBBIES, TAB_DUTIES, TAB_HABITS]:
		var tr := tab_rects.get(tid, Rect2()) as Rect2
		if tr.has_area() and tr.has_point(mp):
			if active_tab != tid:
				active_tab = tid
				feedback_text = ""
				feedback_is_error = false
				ValleyPocketUiTheme.play_sfx("tab", host)
			return {"handled": true, "changed": false}

	if clear_habits_rect.has_area() and clear_habits_rect.has_point(mp):
		var had_h := not draft_learned_habits.is_empty() or not draft_habit_counts.is_empty()
		draft_learned_habits = []
		draft_habit_counts = {}
		feedback_text = ""
		feedback_is_error = false
		ValleyPocketUiTheme.play_sfx("tab", host)
		return {"handled": true, "changed": had_h}

	if clear_rect.has_area() and clear_rect.has_point(mp):
		var had_any := _has_any_non_default()
		draft_traits = []
		draft_hobbies = []
		draft_duties = []
		draft_chronotype = T.DEFAULT_CHRONOTYPE
		feedback_text = ""
		feedback_is_error = false
		ValleyPocketUiTheme.play_sfx("tab", host)
		return {"handled": true, "changed": had_any}

	if active_tab == TAB_TRAITS:
		for tname in T.ALL_TRAITS:
			var tr := trait_rects.get(tname, Rect2()) as Rect2
			if tr.has_area() and tr.has_point(mp):
				var res := T.toggle_trait(draft_traits, tname)
				if bool(res.get("ok", false)):
					draft_traits = res["traits"] as Array
					feedback_text = ""
					feedback_is_error = false
					ValleyPocketUiTheme.play_sfx("tab", host)
					return {"handled": true, "changed": true}
				feedback_text = "性格最多选 %d 项" % T.MAX_TRAITS
				feedback_is_error = false
				ValleyPocketUiTheme.play_sfx("deny", host)
				return {"handled": true, "changed": false}
	elif active_tab == TAB_HOBBIES:
		for hname in T.ALL_HOBBIES:
			var hr := hobby_rects.get(hname, Rect2()) as Rect2
			if hr.has_area() and hr.has_point(mp):
				var res := T.toggle_hobby(draft_hobbies, hname)
				if bool(res.get("ok", false)):
					draft_hobbies = res["hobbies"] as Array
					feedback_text = ""
					feedback_is_error = false
					ValleyPocketUiTheme.play_sfx("tab", host)
					return {"handled": true, "changed": true}
				feedback_text = "爱好最多选 %d 项" % T.MAX_HOBBIES
				feedback_is_error = false
				ValleyPocketUiTheme.play_sfx("deny", host)
				return {"handled": true, "changed": false}
	elif active_tab == TAB_DUTIES:
		for dname in T.ALL_DUTIES:
			var dr := duty_rects.get(dname, Rect2()) as Rect2
			if dr.has_area() and dr.has_point(mp):
				var res := T.toggle_duty(draft_duties, dname)
				if bool(res.get("ok", false)):
					draft_duties = res["duties"] as Array
					feedback_text = ""
					feedback_is_error = false
					ValleyPocketUiTheme.play_sfx("tab", host)
					return {"handled": true, "changed": true}
				ValleyPocketUiTheme.play_sfx("deny", host)
				return {"handled": true, "changed": false}
	else:
		for hkey_v in habit_rm_rects.keys():
			var hkey := String(hkey_v)
			var rm_r := habit_rm_rects[hkey_v] as Rect2
			if rm_r.has_area() and rm_r.has_point(mp):
				var rem_r := T.remove_learned_habit(draft_learned_habits, draft_habit_counts, hkey)
				draft_learned_habits = rem_r["habits"] as Array
				draft_habit_counts = rem_r["counts"] as Dictionary
				feedback_text = ""
				feedback_is_error = false
				ValleyPocketUiTheme.play_sfx("tab", host)
				return {"handled": true, "changed": bool(rem_r.get("changed", false))}

	return {"handled": false, "changed": false}
