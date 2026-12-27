extends Control
class_name IsleToolRingUi
## Cozy Rounded MaiBot Millennium 8-slot Radial Tool Ring UI:
## - True 3-tier pixel viewport scaling (`M.ui_tier`), crisp integer durability meter per slot
## - Unoccluded Coral directional pointer between hub & hovered/equipped slot
## - Full `M.KeycapState` hover/press feedback + 1..8 / Arrow / Enter / Esc keyboard navigation.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleToolRingScript = preload("res://scripts/isle/player/isle_tool_ring.gd")

signal ring_slot_chosen(ring_idx: int)
signal unequip_requested()
signal closed()

var db: IsleContentDBScript
var pockets: IslePocketsScript
var tool_ring: IsleToolRingScript
var thumb_baker: Variant = null

var is_open: bool = false
var _hover_idx: int = -1
var _focus_idx: int = -1
var _ui_tier: int = M.TIER_DESKTOP
var _center_pos: Vector2 = Vector2.ZERO
var _ring_radius: float = 104.0
var _slot_radius: float = 28.0
var _center_radius: float = 48.0
var _slot_centers: Array[Vector2] = []
var _slot_rects: Array[Rect2] = []
var _hub_rect: Rect2 = Rect2()
var _layout_vp_size: Vector2 = Vector2.ZERO
var _open_t: float = 1.0
var _animating: bool = false
var _hover_pop: Array[float] = []
var _kstate: M.KeycapState = M.KeycapState.new()


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_reset_hover_pop()
	set_process(false)
	resized.connect(_compute_layout)


func _reset_hover_pop() -> void:
	_hover_pop.resize(IsleToolRingScript.RING_SIZE)
	for i in range(IsleToolRingScript.RING_SIZE):
		_hover_pop[i] = 0.0


func _wake_hover_spring() -> void:
	if not is_open or DisplayServer.get_name() == "headless" or IsleMotionScript.is_reduced_motion():
		return
	set_process(true)


func setup(p_db: IsleContentDBScript, p_pockets: IslePocketsScript, p_ring: IsleToolRingScript, p_baker: Variant = null) -> void:
	db = p_db
	pockets = p_pockets
	tool_ring = p_ring
	thumb_baker = p_baker


func open_ring(instant: bool = false) -> void:
	IsleMotionScript.cancel_motion(self, true, false)
	position = Vector2.ZERO
	scale = Vector2.ONE
	mouse_filter = Control.MOUSE_FILTER_STOP
	if tool_ring != null and pockets != null and db != null:
		tool_ring.auto_fill_from_pockets(pockets, db)
	is_open = true
	visible = true
	_hover_idx = -1
	_focus_idx = -1
	if tool_ring != null and pockets != null:
		for i in range(IsleToolRingScript.RING_SIZE):
			var ps0 := tool_ring.resolve_pocket_slot_for_ring(i, pockets)
			if ps0 >= 0 and ps0 == pockets.equipped_slot:
				_focus_idx = i
				break
	_reset_hover_pop()
	_kstate.reset(self)
	_compute_layout()
	var skip_anim := instant or DisplayServer.get_name() == "headless"
	var reduced := IsleMotionScript.is_reduced_motion()
	_open_t = 1.0 if skip_anim else 0.0
	_animating = not skip_anim
	modulate.a = 0.0 if (reduced and not skip_anim) else 1.0
	set_process(_animating)
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func finish_open_immediately() -> void:
	_open_t = 1.0
	_animating = false
	modulate.a = 1.0
	_reset_hover_pop()
	set_process(false)
	_compute_layout()
	queue_redraw()


func close_ring(instant: bool = false) -> void:
	if not is_open:
		return
	is_open = false
	_animating = false
	_reset_hover_pop()
	set_process(false)
	_kstate.reset(self)
	var prev_imm := IsleMotionScript.force_immediate_close
	if instant:
		IsleMotionScript.force_immediate_close = true
	IsleMotionScript.animate_modal_close(self, func() -> void:
		closed.emit()
	)
	IsleMotionScript.force_immediate_close = prev_imm


func _process(delta: float) -> void:
	if not is_open:
		set_process(false)
		return
	var reduced := IsleMotionScript.is_reduced_motion()
	var dirty := false
	if _animating:
		var open_dur := 0.14 if reduced else 0.165
		_open_t = minf(1.0, _open_t + delta / open_dur)
		if _open_t >= 1.0:
			_open_t = 1.0
			_animating = false
		dirty = true
	if _hover_pop.size() != IsleToolRingScript.RING_SIZE:
		_reset_hover_pop()
	var active_idx := _hover_idx if _hover_idx >= 0 else _focus_idx
	var k_pop := 1.0 - exp(-22.0 * delta)
	var any_pop_moving := false
	for i in range(IsleToolRingScript.RING_SIZE):
		var target := 1.0 if ((not reduced) and i == active_idx) else 0.0
		var cur := _hover_pop[i]
		if absf(target - cur) > 0.002:
			var nxt := lerpf(cur, target, k_pop)
			if absf(target - nxt) <= 0.002:
				nxt = target
			else:
				any_pop_moving = true
			_hover_pop[i] = nxt
			dirty = true
		elif cur != target:
			_hover_pop[i] = target
			dirty = true
	if reduced:
		modulate.a = IsleMotionScript.ease_out_ui(_open_t)
	if dirty:
		queue_redraw()
	if not _animating and not any_pop_moving:
		set_process(false)


func get_panel_rect() -> Rect2:
	_compute_layout()
	var extent := _ring_radius + _slot_radius + 8.0
	return Rect2(_center_pos - Vector2(extent, extent), Vector2(extent * 2.0, extent * 2.0))


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_ui_tier = M.ui_tier(vs)
	var is_hi_raw := (vs.x >= 960.0 and vs.y >= 600.0)
	if is_hi_raw:
		_ring_radius = 128.0
		_slot_radius = 34.0
		_center_radius = 58.0
	elif _ui_tier == M.TIER_DESKTOP:
		_ring_radius = 106.0
		_slot_radius = 28.0
		_center_radius = 50.0
	else:
		_ring_radius = 94.0
		_slot_radius = 25.0
		_center_radius = 44.0
	_ring_radius = minf(_ring_radius, maxf(68.0, floorf(minf(vs.x, vs.y) * 0.5 - _slot_radius - 14.0)))
	_center_pos = Vector2(roundf(vs.x * 0.5), roundf(vs.y * 0.5))
	_slot_centers.clear()
	_slot_rects.clear()
	for i in range(IsleToolRingScript.RING_SIZE):
		var ang := -PI * 0.5 + float(i) * TAU / float(IsleToolRingScript.RING_SIZE)
		var sc := Vector2(
			roundf(_center_pos.x + cos(ang) * _ring_radius),
			roundf(_center_pos.y + sin(ang) * _ring_radius)
		)
		_slot_centers.append(sc)
		_slot_rects.append(Rect2(roundf(sc.x - _slot_radius), roundf(sc.y - _slot_radius), roundf(_slot_radius * 2.0), roundf(_slot_radius * 2.0)))
	_hub_rect = Rect2(
		roundf(_center_pos.x - _center_radius),
		roundf(_center_pos.y - _center_radius * 0.68),
		roundf(_center_radius * 2.0),
		roundf(_center_radius * 1.36)
	)
	_layout_vp_size = vs


func _collect_hit_rects() -> Dictionary:
	var hits: Dictionary = {"hub": _hub_rect}
	for i in range(_slot_rects.size()):
		hits["slot_%d" % i] = _slot_rects[i]
	return hits


func _peek_pocket_slot(slot_idx: int) -> Dictionary:
	if pockets == null or slot_idx < 0:
		return {}
	if pockets.has_method("peek_slot"):
		return pockets.call("peek_slot", slot_idx) as Dictionary
	return pockets.get_slot(slot_idx)


func _is_ring_slot_occupied(ring_idx: int) -> bool:
	return tool_ring != null and pockets != null and tool_ring.resolve_pocket_slot_for_ring(ring_idx, pockets) >= 0


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	_kstate.update(self, event, _collect_hit_rects())
	if event is InputEventMouseMotion:
		var mp := (event as InputEventMouseMotion).position
		var hi := -1
		for i in range(_slot_rects.size()):
			if _slot_rects[i].has_point(mp):
				hi = i
				break
		if hi != _hover_idx:
			_hover_idx = hi
			if hi >= 0:
				_focus_idx = hi
				ValleyPocketUiTheme.play_sfx("select", self)
			_wake_hover_spring()
			queue_redraw()
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			ValleyPocketUiTheme.play_sfx("close", self)
			close_ring()
			accept_event()
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		var mp := mb.position
		for i in range(_slot_rects.size()):
			if _slot_rects[i].has_point(mp):
				if _is_ring_slot_occupied(i):
					ValleyPocketUiTheme.play_sfx("confirm", self)
					ring_slot_chosen.emit(i)
					close_ring(true)
				else:
					ValleyPocketUiTheme.play_sfx("deny", self)
				accept_event()
				return
		if _hub_rect.has_point(mp):
			ValleyPocketUiTheme.play_sfx("tab", self)
			unequip_requested.emit()
			close_ring(true)
			accept_event()
			return
		ValleyPocketUiTheme.play_sfx("close", self)
		close_ring()
		accept_event()


func _unhandled_input(event: InputEvent) -> void:
	if not is_open:
		return
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		var kc := (event as InputEventKey).keycode
		if kc >= KEY_1 and kc <= KEY_8:
			var idx := kc - KEY_1
			if _is_ring_slot_occupied(idx):
				ValleyPocketUiTheme.play_sfx("confirm", self)
				ring_slot_chosen.emit(idx)
				close_ring(true)
			else:
				ValleyPocketUiTheme.play_sfx("deny", self)
			get_viewport().set_input_as_handled()
			return
		if kc == KEY_RIGHT or kc == KEY_D or kc == KEY_DOWN or kc == KEY_S:
			_focus_idx = 0 if _focus_idx < 0 else posmod(_focus_idx + 1, IsleToolRingScript.RING_SIZE)
			_hover_idx = _focus_idx
			ValleyPocketUiTheme.play_sfx("select", self)
			_wake_hover_spring()
			queue_redraw()
			get_viewport().set_input_as_handled()
			return
		if kc == KEY_LEFT or kc == KEY_A or kc == KEY_UP or kc == KEY_W:
			_focus_idx = (IsleToolRingScript.RING_SIZE - 1) if _focus_idx < 0 else posmod(_focus_idx - 1, IsleToolRingScript.RING_SIZE)
			_hover_idx = _focus_idx
			ValleyPocketUiTheme.play_sfx("select", self)
			_wake_hover_spring()
			queue_redraw()
			get_viewport().set_input_as_handled()
			return
		if kc == KEY_ENTER or kc == KEY_KP_ENTER or kc == KEY_SPACE:
			if _focus_idx >= 0 and _focus_idx < IsleToolRingScript.RING_SIZE:
				if _is_ring_slot_occupied(_focus_idx):
					ValleyPocketUiTheme.play_sfx("confirm", self)
					ring_slot_chosen.emit(_focus_idx)
					close_ring(true)
				else:
					ValleyPocketUiTheme.play_sfx("deny", self)
			else:
				unequip_requested.emit()
				close_ring(true)
			get_viewport().set_input_as_handled()
			return


func get_hub_display_lines() -> Dictionary:
	if tool_ring == null or pockets == null or db == null:
		return {"title": "", "subtitle": "", "equipped": false}
	var eq := pockets.get_equipped_item()
	var eq_id := String(eq.get("id", ""))
	var active_idx := _hover_idx if _hover_idx >= 0 else _focus_idx
	var preview_id := eq_id
	var preview_slot := pockets.equipped_slot
	if active_idx >= 0 and active_idx < IsleToolRingScript.RING_SIZE:
		var ps := tool_ring.resolve_pocket_slot_for_ring(active_idx, pockets)
		if ps >= 0:
			preview_slot = ps
			preview_id = tool_ring.ring_slots[active_idx]
		else:
			preview_slot = -1
			preview_id = ""
	var has_any_tool := false
	for ti in range(IsleToolRingScript.RING_SIZE):
		if tool_ring.resolve_pocket_slot_for_ring(ti, pockets) >= 0:
			has_any_tool = true
			break
	if not preview_id.is_empty():
		var is_eq := (preview_slot == pockets.equipped_slot)
		var sub := "当前手持" if is_eq else ""
		var sdata := _peek_pocket_slot(preview_slot) if preview_slot >= 0 else {}
		var dur_i := int(sdata.get("durability", -1))
		var max_d := int(db.get_item(preview_id).get("durability", 0))
		if dur_i >= 0 and max_d > 0:
			sub = "耐久 %d/%d" % [dur_i, max_d]
		return {"title": db.get_item_name(preview_id), "subtitle": sub, "equipped": is_eq, "has_any_tool": has_any_tool}
	if not has_any_tool:
		return {"title": "暂无工具", "subtitle": "工作台制作", "equipped": false, "has_any_tool": false}
	return {"title": "点此收起" if not eq_id.is_empty() else "工具轮盘", "subtitle": "", "equipped": false, "has_any_tool": true}


func _draw() -> void:
	if not is_open or tool_ring == null or pockets == null or db == null:
		return
	if _slot_rects.is_empty() or _layout_vp_size != size:
		_compute_layout()
	if _slot_rects.is_empty():
		return
	var f := M.get_body_font()
	if f == null:
		return

	var reduced := IsleMotionScript.is_reduced_motion()
	var alpha_f := 1.0 if reduced else clampf(_open_t / 0.78, 0.0, 1.0)
	if _hover_pop.size() != IsleToolRingScript.RING_SIZE:
		_reset_hover_pop()

	draw_rect(Rect2(Vector2.ZERO, size), Color(0.18, 0.16, 0.14, 0.34 * alpha_f), true)

	# Pixel-stepped Molded Beige Ring Cartridge Track (radial starburst 0.48x -> 1.06x -> 1.0x)
	var track_w := 16.0 if _ui_tier != M.TIER_DESKTOP else 18.0
	var track_r := _ring_radius
	if not reduced and _open_t < 0.999:
		var track_u := clampf(_open_t / 0.80, 0.0, 1.0)
		track_r = _ring_radius * lerpf(0.48, 1.0, IsleMotionScript.ease_out_toybox_pop(track_u))
	M.draw_pixel_ring(self, _center_pos, track_r, track_w, Color(0.92, 0.89, 0.82, 0.86 * alpha_f), Color(0.35, 0.33, 0.29, 0.72 * alpha_f))

	var active_idx := _hover_idx if _hover_idx >= 0 else _focus_idx
	var hub_info := get_hub_display_lines()
	var has_any_tool := bool(hub_info.get("has_any_tool", false))
	var hub_title := String(hub_info.get("title", ""))
	var hub_sub := String(hub_info.get("subtitle", ""))
	var hub_eq := bool(hub_info.get("equipped", false))

	# 8 radial tool keycaps with staggered starburst burst (0.42x -> 1.08x -> 1.0x) + +6px spoke hover pop
	# Drawn before hub chassis so tucked slots emerge cleanly from behind the center during opening!
	for i in range(IsleToolRingScript.RING_SIZE):
		var ang := -PI * 0.5 + float(i) * TAU / float(IsleToolRingScript.RING_SIZE)
		var spoke := Vector2(cos(ang), sin(ang))
		var r_mult := 1.0
		if not reduced and _open_t < 0.999:
			var slot_u := clampf((_open_t - float(i) * 0.055) / 0.62, 0.0, 1.0)
			r_mult = lerpf(0.42, 1.0, IsleMotionScript.ease_out_toybox_pop(slot_u))
		var pop_px := 0.0 if reduced else (_hover_pop[i] * 6.0)
		var draw_dist := _ring_radius * r_mult + pop_px
		var sc_draw := Vector2(
			roundf(_center_pos.x + spoke.x * draw_dist),
			roundf(_center_pos.y + spoke.y * draw_dist)
		)
		var sr := Rect2(
			roundf(sc_draw.x - _slot_radius),
			roundf(sc_draw.y - _slot_radius),
			roundf(_slot_radius * 2.0),
			roundf(_slot_radius * 2.0)
		)
		var pslot := tool_ring.resolve_pocket_slot_for_ring(i, pockets)
		var iid := tool_ring.ring_slots[i] if pslot >= 0 else ""
		var is_eq := (pslot >= 0 and pslot == pockets.equipped_slot)
		var sk := "slot_%d" % i
		var is_hov := (i == _hover_idx) or _kstate.is_hovered(sk)
		var is_prs := _kstate.is_pressed(sk)
		var is_occ := not iid.is_empty()

		if is_occ:
			var tone := "mint" if (is_eq or is_hov) else "normal"
			var face := M.draw_keycap(self, sr, tone, is_prs, is_hov)
			if is_hov or is_eq:
				M.draw_focus_brackets(self, sr, 0.0, M.COL_HOT)
			if is_eq:
				M.draw_led(self, Vector2(face.end.x - 8.0, face.position.y + 2.0), true)

			var sdict := _peek_pocket_slot(pslot)
			var dur := int(sdict.get("durability", -1))
			var max_dur := int(db.get_item(iid).get("durability", 0))
			var has_dur := (dur >= 0 and max_dur > 0)
			var thumb_box := Rect2(face.position.x + 2.0, face.position.y + 1.0, face.size.x - 4.0, face.size.y - (8.0 if has_dur else 2.0))
			var slot_var := String(sdict.get("variant", ""))
			var thumb: Texture2D = thumb_baker.get_thumb(iid, slot_var) if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
			if thumb != null:
				M.draw_pixel_thumb(self, thumb, thumb_box)
			else:
				var icon_n := String(db.get_item(iid).get("icon", "tool_ring"))
				var tex := M.get_duotone_icon(icon_n, 24)
				if tex != null:
					draw_texture(tex, Vector2(roundf(thumb_box.position.x + (thumb_box.size.x - 24.0) * 0.5), roundf(thumb_box.position.y + (thumb_box.size.y - 24.0) * 0.5)))

			# Crisp pixel durability bar along bottom rim of tool keycap
			if has_dur:
				var frac := clampf(float(dur) / float(max_dur), 0.0, 1.0)
				var bar_w := face.size.x - 10.0
				var bar_r := Rect2(roundf(face.position.x + 5.0), roundf(face.end.y - 6.0), bar_w, 4.0)
				draw_rect(bar_r, Color("#686054"), true)
				draw_rect(bar_r.grow(-1.0), M.COL_METER_TRACK, true)
				var fill_w := maxf(1.0, roundf((bar_w - 2.0) * frac)) if dur > 0 else 0.0
				if fill_w > 0.0:
					var d_col := M.COL_METER if frac > 0.45 else (M.COL_GOLD if frac > 0.2 else M.COL_DANGER)
					draw_rect(Rect2(bar_r.position.x + 1.0, bar_r.position.y + 1.0, fill_w, 2.0), d_col, true)
		else:
			M.draw_slot_keytile(self, sr, false, false, is_hov, false)

	# Central Millennium recessed LCD hub (drawn AFTER slots so starburst emerges cleanly, BEFORE pointer so pointer is NEVER occluded!)
	var hub_hov := _kstate.is_hovered("hub")
	var hub_prs := _kstate.is_pressed("hub")
	M.draw_chassis(self, _hub_rect, true, Color("#EFE8D6") if hub_hov else M.COL_SHELL)
	var lcd_r := Rect2(_hub_rect.position + Vector2(5.0, 5.0 + (1.0 if hub_prs else 0.0)), _hub_rect.size - Vector2(10.0, 10.0))
	M.draw_lcd_screen(self, lcd_r, false, true)

	if not hub_sub.is_empty():
		var top_pad := 4.0
		var bot_pad := 4.0
		var usable_h := maxf(28.0, lcd_r.size.y - top_pad - bot_pad)
		var r1_h := floorf(usable_h * 0.5)
		var r2_h := usable_h - r1_h
		var nm := M.fit_text_px(hub_title, lcd_r.size.x - 8.0, 12)
		var title_col := M.COL_INK_DEEP if not has_any_tool else M.COL_SCREEN_INK
		var sub_col := M.COL_ACCENT_TEXT if (hub_eq or not has_any_tool) else M.COL_SCREEN_DIM
		M.draw_text(self, f, Vector2(lcd_r.position.x + 4.0, M.text_baseline_y(lcd_r.position.y + top_pad, r1_h, 12)), nm, HORIZONTAL_ALIGNMENT_CENTER, lcd_r.size.x - 8.0, 12, title_col)
		M.draw_text(self, f, Vector2(lcd_r.position.x + 4.0, M.text_baseline_y(lcd_r.position.y + top_pad + r1_h, r2_h, 12)), M.fit_text_px(hub_sub, lcd_r.size.x - 8.0, 12), HORIZONTAL_ALIGNMENT_CENTER, lcd_r.size.x - 8.0, 12, sub_col)
	else:
		var nm_single := M.fit_text_px(hub_title, lcd_r.size.x - 8.0, 12)
		var single_col := M.COL_SCREEN_INK if (active_idx >= 0 and tool_ring.resolve_pocket_slot_for_ring(active_idx, pockets) >= 0) else (M.COL_INK_DEEP if hub_hov else M.COL_SCREEN_DIM)
		M.draw_text(self, f, Vector2(lcd_r.position.x + 4.0, M.text_baseline_y(lcd_r.position.y, lcd_r.size.y, 12)), nm_single, HORIZONTAL_ALIGNMENT_CENTER, lcd_r.size.x - 8.0, 12, single_col)

	# Unoccluded Coral pixel diamond pointer placed cleanly in the radial channel between hub & active slot!
	if active_idx >= 0 and active_idx < _slot_centers.size():
		var dir_p := (_slot_centers[active_idx] - _center_pos).normalized()
		var ptr_r_mult := 1.0
		if not reduced and _open_t < 0.999:
			var ptr_u := clampf((_open_t - float(active_idx) * 0.055) / 0.62, 0.0, 1.0)
			ptr_r_mult = lerpf(0.42, 1.0, IsleMotionScript.ease_out_toybox_pop(ptr_u))
		var ptr_pop := 0.0 if reduced else (_hover_pop[active_idx] * 4.0)
		var ptr_dist := _ring_radius * ptr_r_mult - _slot_radius - 6.0 + ptr_pop
		if ptr_dist > 18.0:
			M.draw_pixel_pointer(self, _center_pos, dir_p, ptr_dist, M.COL_HOT, M.COL_LINE)

	# Empty-ring starter acquisition banner cleanly below the ring (never overflows viewport!)
	if not has_any_tool:
		var twigs := pockets.count_item("tree_branch")
		var tip_txt := "摇树捡树枝(%d/5) → 广场右侧工作台制作工具" % mini(twigs, 5)
		var max_bw := minf(size.x - 24.0, 380.0)
		var bw := clampf(M.measure_text_px(tip_txt, 12) + 40.0, 220.0, max_bw)
		var bh := 30.0
		var by := minf(size.y - bh - 12.0, _center_pos.y + _ring_radius + _slot_radius + 12.0)
		var br := Rect2(roundf((size.x - bw) * 0.5), roundf(by), bw, bh)
		M.draw_chassis(self, br, true, M.COL_PANEL)
		var inner_b := Rect2(br.position.x + 5.0, br.position.y + 5.0, br.size.x - 10.0, br.size.y - 10.0)
		M.draw_lcd_screen(self, inner_b, false, false)
		var ic_h := M.get_duotone_icon("hammer", 12, false)
		var tx_b := inner_b.position.x + 7.0
		if ic_h != null:
			draw_texture(ic_h, Vector2(tx_b, roundf(inner_b.position.y + (inner_b.size.y - 12.0) * 0.5)))
			tx_b += 16.0
		var fit_tip := M.fit_text_px(tip_txt, inner_b.end.x - tx_b - 6.0, 12)
		M.draw_text(self, f, Vector2(tx_b, M.text_baseline_y(inner_b.position.y, inner_b.size.y, 12)), fit_tip, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_ACCENT_TEXT)
