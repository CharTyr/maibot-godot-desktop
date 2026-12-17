extends Control
class_name IsleToolRingUi
## Cozy Rounded MaiBot Millennium 8-slot Radial Tool Ring UI.
## Displays real 3D baked tool thumbnails arranged around a central dot-matrix LCD preview disc,
## with color-coded durability meters and Mint highlight on the currently equipped tool.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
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
var _center_pos: Vector2 = Vector2.ZERO
var _ring_radius: float = 112.0
var _slot_radius: float = 28.0
var _center_radius: float = 52.0
var _slot_centers: Array[Vector2] = []


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)


func setup(p_db: IsleContentDBScript, p_pockets: IslePocketsScript, p_ring: IsleToolRingScript, p_baker: Variant = null) -> void:
	db = p_db
	pockets = p_pockets
	tool_ring = p_ring
	thumb_baker = p_baker


func open_ring() -> void:
	if tool_ring != null and pockets != null and db != null:
		tool_ring.auto_fill_from_pockets(pockets, db)
	is_open = true
	visible = true
	_hover_idx = -1
	_compute_layout()
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func close_ring() -> void:
	if not is_open:
		return
	is_open = false
	visible = false
	closed.emit()


func get_panel_rect() -> Rect2:
	_compute_layout()
	var extent := _ring_radius + _slot_radius + 8.0
	return Rect2(_center_pos - Vector2(extent, extent), Vector2(extent * 2.0, extent * 2.0))


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	var compact := (vs.x <= 760.0 or vs.y <= 480.0)
	_ring_radius = 84.0 if compact else 126.0
	_slot_radius = 28.0 if compact else 36.0
	_center_radius = 44.0 if compact else 60.0
	_center_pos = Vector2(roundf(vs.x * 0.5), roundf(vs.y * 0.5))
	_slot_centers.clear()
	for i in range(IsleToolRingScript.RING_SIZE):
		var ang := -PI * 0.5 + float(i) * TAU / float(IsleToolRingScript.RING_SIZE)
		_slot_centers.append(Vector2(
			roundf(_center_pos.x + cos(ang) * _ring_radius),
			roundf(_center_pos.y + sin(ang) * _ring_radius)
		))


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	if event is InputEventMouseMotion:
		var mp := (event as InputEventMouseMotion).position
		var hi := -1
		for i in range(_slot_centers.size()):
			if mp.distance_to(_slot_centers[i]) <= _slot_radius + 4.0:
				hi = i
				break
		if hi != _hover_idx:
			_hover_idx = hi
			queue_redraw()
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			close_ring()
			accept_event()
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		var mp := mb.position
		for i in range(_slot_centers.size()):
			if mp.distance_to(_slot_centers[i]) <= _slot_radius + 4.0:
				ring_slot_chosen.emit(i)
				close_ring()
				accept_event()
				return
		if mp.distance_to(_center_pos) <= _center_radius:
			unequip_requested.emit()
			close_ring()
			accept_event()
			return
		close_ring()
		accept_event()


func _draw() -> void:
	if not is_open or tool_ring == null or pockets == null or db == null:
		return
	_compute_layout()
	var f := ValleyPocketUiTheme.get_pixel_font()
	if f == null:
		return

	draw_rect(Rect2(Vector2.ZERO, size), Color(0.18, 0.16, 0.14, 0.34), true)

	# 24px Translucent Molded Beige Ring Cartridge Track (replaces jagged thin white circle wire!)
	var track_w := 20.0 if size.x <= 760.0 else 26.0
	draw_arc(_center_pos, _ring_radius, 0.0, TAU, 64, Color(0.35, 0.33, 0.29, 0.65), track_w + 4.0, false)
	draw_arc(_center_pos, _ring_radius, 0.0, TAU, 64, Color(0.92, 0.89, 0.82, 0.78), track_w, false)
	draw_arc(_center_pos, _ring_radius - track_w * 0.5 + 1.0, 0.0, TAU, 64, Color(0.96, 0.94, 0.89, 0.72), 1.5, false)

	# Coral directional pointer pointing from hub toward hovered/equipped slot
	var ptr_idx := _hover_idx
	if ptr_idx < 0:
		for i in range(IsleToolRingScript.RING_SIZE):
			var ps0 := tool_ring.resolve_pocket_slot_for_ring(i, pockets)
			if ps0 >= 0 and ps0 == pockets.equipped_slot:
				ptr_idx = i
				break
	if ptr_idx >= 0 and ptr_idx < _slot_centers.size():
		var dir_p := (_slot_centers[ptr_idx] - _center_pos).normalized()
		var perp := Vector2(-dir_p.y, dir_p.x)
		var tip := _center_pos + dir_p * (_center_radius + 14.0)
		var b1 := _center_pos + dir_p * (_center_radius + 3.0) + perp * 7.0
		var b2 := _center_pos + dir_p * (_center_radius + 3.0) - perp * 7.0
		draw_colored_polygon(PackedVector2Array([tip, b1, b2]), M.COL_HOT)
		draw_polyline(PackedVector2Array([tip, b1, b2, tip]), M.COL_LINE, 1.5)

	# Central Millennium recessed LCD hub
	var hub_r := Rect2(
		roundf(_center_pos.x - _center_radius),
		roundf(_center_pos.y - _center_radius * 0.72),
		roundf(_center_radius * 2.0),
		roundf(_center_radius * 1.44)
	)
	M.draw_chassis(self, hub_r, true, M.COL_SHELL)
	var lcd_r := Rect2(hub_r.position + Vector2(6.0, 6.0), hub_r.size - Vector2(12.0, 12.0))
	M.draw_lcd_screen(self, lcd_r, false, true)

	var eq := pockets.get_equipped_item()
	var eq_id := String(eq.get("id", ""))
	var preview_id := eq_id
	var preview_slot := pockets.equipped_slot
	if _hover_idx >= 0 and _hover_idx < IsleToolRingScript.RING_SIZE:
		var ps := tool_ring.resolve_pocket_slot_for_ring(_hover_idx, pockets)
		if ps >= 0:
			preview_slot = ps
			preview_id = tool_ring.ring_slots[_hover_idx]
		else:
			preview_slot = -1
			preview_id = ""

	if not preview_id.is_empty():
		var nm := db.get_item_name(preview_id)
		M.draw_text(self, f, Vector2(lcd_r.position.x + 4.0, roundf(lcd_r.position.y + lcd_r.size.y * 0.48)), nm, HORIZONTAL_ALIGNMENT_CENTER, lcd_r.size.x - 8.0, 12, M.COL_SCREEN_INK)
		var tier_s := String(db.get_item(preview_id).get("tier", "standard"))
		var sub := "当前手持" if (preview_slot == pockets.equipped_slot) else ("金色工坊" if tier_s == "golden" else ("轻巧工具" if tier_s == "flimsy" else "常用工具"))
		M.draw_text(self, f, Vector2(lcd_r.position.x + 4.0, roundf(lcd_r.position.y + lcd_r.size.y * 0.80)), sub, HORIZONTAL_ALIGNMENT_CENTER, lcd_r.size.x - 8.0, 12, M.COL_ACCENT_TEXT if preview_slot == pockets.equipped_slot else M.COL_SCREEN_DIM)
	else:
		var lbl := "收起工具" if not eq_id.is_empty() else "工具轮盘"
		M.draw_text(self, f, Vector2(lcd_r.position.x + 4.0, roundf(lcd_r.position.y + lcd_r.size.y * 0.58)), lbl, HORIZONTAL_ALIGNMENT_CENTER, lcd_r.size.x - 8.0, 12, M.COL_SCREEN_DIM)

	# 8 radial tool keycaps
	for i in range(IsleToolRingScript.RING_SIZE):
		var sc := _slot_centers[i]
		var sr := Rect2(roundf(sc.x - _slot_radius), roundf(sc.y - _slot_radius), roundf(_slot_radius * 2.0), roundf(_slot_radius * 2.0))
		var pslot := tool_ring.resolve_pocket_slot_for_ring(i, pockets)
		var iid := tool_ring.ring_slots[i] if pslot >= 0 else ""
		var is_eq := (pslot >= 0 and pslot == pockets.equipped_slot)
		var is_hov := (i == _hover_idx)

		var tone := "mint" if is_eq else "neutral"
		var face := M.draw_keycap(self, sr, tone, is_hov, false)

		if not iid.is_empty():
			var avail_h := maxf(18.0, face.size.y - 4.0)
			var slot_var := String(pockets.get_slot(pslot).get("variant", ""))
			var thumb: Texture2D = thumb_baker.get_thumb(iid, slot_var) if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
			if thumb != null:
				var tsz := floorf(minf(face.size.x - 4.0, avail_h))
				var tx := roundf(face.position.x + (face.size.x - tsz) * 0.5)
				var ty := roundf(face.position.y + (face.size.y - tsz) * 0.5)
				draw_texture_rect(thumb, Rect2(tx, ty, tsz, tsz), false)
			else:
				var icon_n := String(db.get_item(iid).get("icon", "tool_ring"))
				var tex := M.get_duotone_icon(icon_n, 24)
				draw_texture_rect(tex, Rect2(roundf(face.position.x + (face.size.x - 24.0) * 0.5), roundf(face.position.y + (face.size.y - 24.0) * 0.5), 24.0, 24.0), false)
		else:
			draw_rect(Rect2(roundf(face.position.x + face.size.x * 0.5 - 3.0), roundf(face.position.y + face.size.y * 0.5 - 1.0), 6.0, 2.0), M.COL_VENT, true)
