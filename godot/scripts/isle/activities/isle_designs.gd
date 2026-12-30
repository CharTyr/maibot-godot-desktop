extends RefCounted
class_name IsleDesigns
## Custom Pixel Pattern Studio (我的设计 · 16x16 & 32x32) (Opus M5 §1.3 & Carbon §4.2).
## - Up to 50 `s16` (16x16) + 10 (expandable to 20 via `pattern_pro_slots`) `p32` (32x32) slots stored as compact hex 4-bit palette index strings (0..15).
## - Strict zero-black palette (reuses `IsleTownHall.FLAG_PALETTE_HEX` 16 warm shades).
## - Ground mats live in `ground` overlay dict ("cx,cz" -> design_id) WITHOUT mutating `tile_map.path_arr`!
## - Deleting a slot cascades cleanly to clear ALL `ground`, `closet.worn_design`, AND `exhibition["plaza_easel"]` references.
## - Op return dicts NEVER include pixel payloads (keeps persistent receipts compact!).

const IsleTownHallScript = preload("res://scripts/isle/facilities/isle_town_hall.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleClosetScript = preload("res://scripts/isle/player/isle_closet.gd")

signal slot_deleted(design_id: String)

const MAX_S16_SLOTS: int = 50
const MAX_P32_SLOTS: int = 10
const MAX_P32_SLOTS_EXPANDED: int = 20
const HEX_CHARS := "0123456789abcdef"

var slots: Array[Dictionary] = [] # [{id, kind:"s16"|"p32", name, px, rev}]
var ground: Dictionary = {} # "cx,cz" -> design_id
var max_p32_slots: int = MAX_P32_SLOTS
var _ugc_registry_ref: Variant = null
var _next_design_seq: int = 1
var _slot_by_id: Dictionary = {} # design_id -> index in slots
var _dirty_validation: bool = true
var _cached_validation_errs: Array[String] = []
var _validated_slots_size: int = -1
var _validated_ground_size: int = -1
var _import_errors: Array[String] = []
static var _palette_rgba_lut: PackedByteArray = PackedByteArray()


func bind_ugc_registry(ugc_registry: Variant) -> void:
	_ugc_registry_ref = ugc_registry


func get_max_p32_slots() -> int:
	return max_p32_slots


func expand_p32_slots(target_cap: int = MAX_P32_SLOTS_EXPANDED) -> Dictionary:
	if target_cap != MAX_P32_SLOTS_EXPANDED:
		return {"ok": false, "reason": "invalid_p32_cap"}
	if max_p32_slots >= target_cap:
		return {"ok": false, "reason": "already_expanded", "max_p32_slots": max_p32_slots}
	max_p32_slots = target_cap
	_mark_dirty()
	return {"ok": true, "max_p32_slots": max_p32_slots}


func _rebuild_slot_index() -> void:
	_slot_by_id.clear()
	for i in range(slots.size()):
		var sid := String(slots[i].get("id", ""))
		if not sid.is_empty():
			_slot_by_id[sid] = i


func _mark_dirty() -> void:
	_dirty_validation = true


func reset_fresh() -> void:
	slots.clear()
	ground.clear()
	max_p32_slots = MAX_P32_SLOTS
	_slot_by_id.clear()
	_next_design_seq = 1
	_import_errors.clear()
	_cached_validation_errs.clear()
	_validated_slots_size = -1
	_validated_ground_size = -1
	_dirty_validation = true


func ensure_presets() -> void:
	if not slots.is_empty():
		return
	slots.append({"id": "des_preset_0", "kind": "s16", "name": "金色麦穗", "px": _make_preset_wheat(), "rev": 1})
	slots.append({"id": "des_preset_1", "kind": "s16", "name": "碧海波纹", "px": _make_preset_wave(), "rev": 1})
	slots.append({"id": "des_preset_2", "kind": "s16", "name": "红果田园", "px": _make_preset_apple(), "rev": 1})
	slots.append({"id": "des_preset_3", "kind": "s16", "name": "星月夜曲", "px": _make_preset_star_moon(), "rev": 1})
	_rebuild_slot_index()
	_mark_dirty()


static func _px_arr_to_hex(pixels: PackedInt32Array, dim: int) -> String:
	var n := dim * dim
	var buf := PackedByteArray()
	buf.resize(n)
	for i in range(n):
		var ci := clampi(int(pixels[i]) if i < pixels.size() else 0, 0, 15)
		buf[i] = (48 + ci) if ci < 10 else (87 + ci)
	return buf.get_string_from_ascii()


static func hex_to_px_arr(hex_s: String, dim: int) -> PackedInt32Array:
	var n := dim * dim
	var out := PackedInt32Array()
	out.resize(n)
	var bytes := hex_s.to_ascii_buffer()
	var blen := bytes.size()
	for i in range(n):
		if i < blen:
			var b := int(bytes[i])
			if b >= 48 and b <= 57:
				out[i] = b - 48
			elif b >= 97 and b <= 102:
				out[i] = b - 87
			elif b >= 65 and b <= 70:
				out[i] = b - 55
			else:
				out[i] = 0
		else:
			out[i] = 0
	return out


static func is_valid_hex_px(hex_s: String, kind: String) -> bool:
	var dim := 32 if kind == "p32" else 16
	var expected := dim * dim
	if hex_s.length() != expected:
		return false
	var bytes := hex_s.to_ascii_buffer()
	if bytes.size() != expected:
		return false
	for i in range(expected):
		var b := int(bytes[i])
		if not ((b >= 48 and b <= 57) or (b >= 97 and b <= 102) or (b >= 65 and b <= 70)):
			return false
	return true


static func upscale_16_to_32(px16: PackedInt32Array) -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(1024)
	for y in range(32):
		for x in range(32):
			var sx := x / 2
			var sy := y / 2
			var si := sy * 16 + sx
			out[y * 32 + x] = clampi(int(px16[si]) if si < px16.size() else 0, 0, 15)
	return out


static func downsample_32_to_16(px32: PackedInt32Array) -> PackedInt32Array:
	## 2x2 mode pooling with zero Dictionary allocations (also used when setting island flag!).
	var out := PackedInt32Array()
	out.resize(256)
	var sz := px32.size()
	for y in range(16):
		var r0 := (y * 2) * 32
		var r1 := r0 + 32
		var dst_row := y * 16
		for x in range(16):
			var x2 := x * 2
			var i0 := r0 + x2
			var i1 := i0 + 1
			var i2 := r1 + x2
			var i3 := i2 + 1
			var c0 := clampi(int(px32[i0]) if i0 < sz else 0, 0, 15)
			var c1 := clampi(int(px32[i1]) if i1 < sz else 0, 0, 15)
			var c2 := clampi(int(px32[i2]) if i2 < sz else 0, 0, 15)
			var c3 := clampi(int(px32[i3]) if i3 < sz else 0, 0, 15)
			var best_c := c0
			var best_n := 1 + (1 if c1 == c0 else 0) + (1 if c2 == c0 else 0) + (1 if c3 == c0 else 0)
			if best_n < 3:
				var n1 := 1 + (1 if c2 == c1 else 0) + (1 if c3 == c1 else 0)
				if n1 > best_n:
					best_n = n1
					best_c = c1
				var n2 := 1 + (1 if c3 == c2 else 0)
				if n2 > best_n:
					best_c = c2
			out[dst_row + x] = best_c
	return out


func get_slot_by_id(design_id: String) -> Dictionary:
	if design_id.is_empty():
		return {}
	if _slot_by_id.size() != slots.size():
		_rebuild_slot_index()
	if _slot_by_id.has(design_id):
		var idx := int(_slot_by_id[design_id])
		if idx >= 0 and idx < slots.size() and String(slots[idx].get("id", "")) == design_id:
			return slots[idx]
		_rebuild_slot_index()
		if _slot_by_id.has(design_id):
			return slots[int(_slot_by_id[design_id])]
	return {}


func count_by_kind(kind: String) -> int:
	var n := 0
	for s in slots:
		if String(s.get("kind", "s16")) == kind:
			n += 1
	return n


static func _extract_seq_from_id(sid: String) -> int:
	var parts := sid.split("_")
	if parts.size() == 3 and parts[0] == "des" and (parts[1] == "s16" or parts[1] == "p32") and parts[2].is_valid_int():
		return int(parts[2])
	return -1


func save_slot(design_id: String, kind: String, design_name: String, pixels: PackedInt32Array) -> Dictionary:
	## Saves or updates a 16x16 or 32x32 design slot with monotonic collision-free IDs. Return dict strips raw pixels.
	var k := "p32" if kind == "p32" else "s16"
	var dim := 32 if k == "p32" else 16
	var hex_s := _px_arr_to_hex(pixels, dim)
	var clean_name := design_name.strip_edges().left(16)
	if clean_name.is_empty():
		clean_name = "自制图案"
	var clean_id := design_id.strip_edges()
	if not clean_id.is_empty():
		if _slot_by_id.size() != slots.size():
			_rebuild_slot_index()
		if _slot_by_id.has(clean_id):
			var i := int(_slot_by_id[clean_id])
			if i >= 0 and i < slots.size() and String(slots[i].get("id", "")) == clean_id:
				var old_k := String(slots[i].get("kind", "s16"))
				if old_k != k:
					var lim := max_p32_slots if k == "p32" else MAX_S16_SLOTS
					if count_by_kind(k) >= lim:
						return {"ok": false, "reason": "slot_limit_reached"}
				var rev := int(slots[i].get("rev", 1)) + 1
				slots[i] = {"id": clean_id, "kind": k, "name": clean_name, "px": hex_s, "rev": rev}
				_mark_dirty()
				return {"ok": true, "id": clean_id, "kind": k, "rev": rev}
	var lim_new := max_p32_slots if k == "p32" else MAX_S16_SLOTS
	if count_by_kind(k) >= lim_new:
		return {"ok": false, "reason": "slot_limit_reached"}
	var new_id := clean_id
	if new_id.is_empty():
		if _slot_by_id.size() != slots.size():
			_rebuild_slot_index()
		new_id = "des_%s_%d" % [k, _next_design_seq]
		_next_design_seq += 1
		while _slot_by_id.has(new_id):
			new_id = "des_%s_%d" % [k, _next_design_seq]
			_next_design_seq += 1
	else:
		var sid_seq := _extract_seq_from_id(new_id)
		if sid_seq >= 0:
			_next_design_seq = maxi(_next_design_seq, sid_seq + 1)
	slots.append({"id": new_id, "kind": k, "name": clean_name, "px": hex_s, "rev": 1})
	_slot_by_id[new_id] = slots.size() - 1
	_mark_dirty()
	return {"ok": true, "id": new_id, "kind": k, "rev": 1}


func delete_slot(design_id: String, closet: IsleClosetScript = null, tile_map: IsleTileMapScript = null, ugc_registry: Variant = null, residents: Variant = null) -> Dictionary:
	## Deletes a design slot and cascades cleanup across `ground` tiles, CUSTOM path tiles, `closet.worn_design`
	## (and all resident closets when `residents` is provided) AND `ugc_registry.exhibition["plaza_easel"]` (plus emits `slot_deleted`)!
	var clean_id := design_id.strip_edges()
	var idx := -1
	for i in range(slots.size()):
		if String(slots[i].get("id", "")) == clean_id:
			idx = i
			break
	if idx < 0:
		return {"ok": false, "reason": "not_found"}
	# Refuse deleting a slot painted on the main map while tile_map.write_fence is active (prevents orphaned CUSTOM tiles!)
	var ground_keys_to_clear: Array[String] = []
	for gk in ground.keys():
		if String(ground[gk]) == clean_id:
			ground_keys_to_clear.append(String(gk))
	if tile_map != null and tile_map.write_fence and not ground_keys_to_clear.is_empty():
		return {"ok": false, "reason": "map_write_fenced"}
	slots.remove_at(idx)
	_rebuild_slot_index()
	var cleared_ground := 0
	for gk in ground_keys_to_clear:
		ground.erase(gk)
		cleared_ground += 1
		if tile_map != null and not tile_map.write_fence:
			var parts := gk.split(",")
			if parts.size() == 2:
				var gcx := int(parts[0])
				var gcz := int(parts[1])
				if tile_map.in_bounds(gcx, gcz) and tile_map.get_path(gcx, gcz) == IsleTileMapScript.PathKind.CUSTOM:
					tile_map.set_path(gcx, gcz, IsleTileMapScript.PathKind.NONE)
	var cleared_closet := closet.clear_design_references(clean_id) if closet != null else 0
	if residents != null and residents.has_method("list_resident_ids"):
		for rcid in residents.call("list_resident_ids"):
			var rcl: Variant = residents.call("get_closet", String(rcid))
			if rcl != null and rcl != closet and rcl.has_method("clear_design_references"):
				cleared_closet += int(rcl.call("clear_design_references", clean_id))
	var cleared_exhibition := 0
	var reg_use: Variant = ugc_registry if ugc_registry != null else _ugc_registry_ref
	if reg_use != null:
		if reg_use.has_method("clear_exhibited_design"):
			cleared_exhibition = int(reg_use.call("clear_exhibited_design", clean_id))
		elif reg_use.get("exhibition") is Dictionary:
			var ex_d := reg_use.get("exhibition") as Dictionary
			if ex_d.get("slots") is Dictionary:
				var ex_slots := ex_d["slots"] as Dictionary
				var pe_v: Variant = ex_slots.get("plaza_easel", {})
				if pe_v is Dictionary and String((pe_v as Dictionary).get("kind", "")) == "design" and String((pe_v as Dictionary).get("design_id", "")) == clean_id:
					ex_slots["plaza_easel"] = {}
					cleared_exhibition = 1
	_mark_dirty()
	slot_deleted.emit(clean_id)
	return {
		"ok": true,
		"id": clean_id,
		"removed_idx": idx,
		"cleared_ground": cleared_ground,
		"cleared_closet": cleared_closet,
		"cleared_exhibition": cleared_exhibition,
	}


func apply_to_ground(tile_map: IsleTileMapScript, cx: int, cz: int, design_id: String) -> Dictionary:
	## Keep beach mats off the road layer.
	if tile_map == null:
		return {"ok": false, "reason": "no_tile_map"}
	if tile_map.write_fence:
		return {"ok": false, "reason": "map_write_fenced"}
	if get_slot_by_id(design_id).is_empty():
		return {"ok": false, "reason": "design_not_found"}
	if not tile_map.in_bounds(cx, cz):
		return {"ok": false, "reason": "out_of_bounds"}
	if tile_map.is_boundary_ridge(cx, cz) or tile_map.is_gatehouse_cell(cx, cz):
		return {"ok": false, "reason": "protected_cell"}
	var g := tile_map.get_ground(cx, cz)
	if g != IsleTileMapScript.Ground.GRASS and g != IsleTileMapScript.Ground.BEACH:
		return {"ok": false, "reason": "invalid_ground"}
	if tile_map.get_path(cx, cz) not in [IsleTileMapScript.PathKind.NONE, IsleTileMapScript.PathKind.CUSTOM]:
		return {"ok": false, "reason": "path_occupied"}
	if tile_map.is_bridge_cell(cx, cz) or not tile_map.get_ramp_at(cx, cz).is_empty():
		return {"ok": false, "reason": "structure_occupied"}
	if not tile_map.get_any_placement_at(cx, cz).is_empty():
		return {"ok": false, "reason": "cell_occupied"}
	var key := "%d,%d" % [cx, cz]
	ground[key] = design_id
	if g == IsleTileMapScript.Ground.GRASS:
		tile_map.set_path(cx, cz, IsleTileMapScript.PathKind.CUSTOM)
	_mark_dirty()
	return {"ok": true, "cell": [cx, cz], "design_id": design_id}


func erase_from_ground(cx: int, cz: int) -> bool:
	var key := "%d,%d" % [cx, cz]
	if ground.has(key):
		ground.erase(key)
		_mark_dirty()
		return true
	return false


func copy_to_island_flag(town_hall: IsleTownHallScript, design_id: String) -> Dictionary:
	## Copies a 16x16 (or 2x2-pooled 32x32) design directly onto the island flag (pixel-exact for 16x16!).
	if town_hall == null:
		return {"ok": false, "reason": "no_town_hall"}
	var sl := get_slot_by_id(design_id)
	if sl.is_empty():
		return {"ok": false, "reason": "design_not_found"}
	var k := String(sl.get("kind", "s16"))
	var px16: PackedInt32Array
	if k == "p32":
		px16 = downsample_32_to_16(hex_to_px_arr(String(sl.get("px", "")), 32))
	else:
		px16 = hex_to_px_arr(String(sl.get("px", "")), 16)
	return town_hall.set_flag_pixels(px16)


static func _ensure_palette_rgba_lut() -> PackedByteArray:
	if _palette_rgba_lut.is_empty():
		var pal := IsleTownHallScript.FLAG_PALETTE_HEX
		_palette_rgba_lut.resize(pal.size() * 4)
		for i in range(pal.size()):
			var c := Color(pal[i])
			_palette_rgba_lut[i * 4] = clampi(int(round(c.r * 255.0)), 0, 255)
			_palette_rgba_lut[i * 4 + 1] = clampi(int(round(c.g * 255.0)), 0, 255)
			_palette_rgba_lut[i * 4 + 2] = clampi(int(round(c.b * 255.0)), 0, 255)
			_palette_rgba_lut[i * 4 + 3] = 255
	return _palette_rgba_lut


func build_texture_image(design_id: String) -> Image:
	var sl := get_slot_by_id(design_id)
	if sl.is_empty():
		return null
	var k := String(sl.get("kind", "s16"))
	var dim := 32 if k == "p32" else 16
	var px := hex_to_px_arr(String(sl.get("px", "")), dim)
	var lut := _ensure_palette_rgba_lut()
	var pal_max := (lut.size() / 4) - 1
	var n := dim * dim
	var rgba := PackedByteArray()
	rgba.resize(n * 4)
	for i in range(n):
		var ci := clampi(int(px[i]), 0, pal_max) * 4
		var dst := i * 4
		rgba[dst] = lut[ci]
		rgba[dst + 1] = lut[ci + 1]
		rgba[dst + 2] = lut[ci + 2]
		rgba[dst + 3] = lut[ci + 3]
	return Image.create_from_data(dim, dim, false, Image.FORMAT_RGBA8, rgba)


static func _make_preset_wheat() -> String:
	var px := PackedInt32Array(); px.resize(256); px.fill(0)
	for y in range(16):
		for x in range(16):
			if x == 0 or y == 0 or x == 15 or y == 15:
				px[y * 16 + x] = 1
			elif y == 14:
				px[y * 16 + x] = 4
	for i in range(4, 13):
		px[i * 16 + (15 - i)] = 5
		if i % 2 == 0 and i > 4:
			px[(i - 1) * 16 + (15 - i)] = 4
			px[i * 16 + (14 - i)] = 4
	return _px_arr_to_hex(px, 16)


static func _make_preset_wave() -> String:
	# 7: 晴空浅蓝, 6: 碧海青绿, 8: 深海靛蓝, 0: 浪花暖白
	var px := PackedInt32Array(); px.resize(256); px.fill(7)
	for y in range(16):
		for x in range(16):
			if y >= 11:
				px[y * 16 + x] = 8
			elif y >= 7:
				px[y * 16 + x] = 6
			if y == 10 and (x % 4 == 0 or x % 4 == 1):
				px[y * 16 + x] = 0
			elif y == 6 and (x % 4 == 2 or x % 4 == 3):
				px[y * 16 + x] = 0
	return _px_arr_to_hex(px, 16)


static func _make_preset_apple() -> String:
	# 1: 奶油麦底, 2/3: 珊瑚红果, 12: 栗木果梗, 5/6: 橄榄嫩绿叶片
	var px := PackedInt32Array(); px.resize(256); px.fill(1)
	for x in range(16):
		px[14 * 16 + x] = 3
		px[15 * 16 + x] = 11
	for y in range(5, 13):
		for x in range(4, 12):
			var d2 := (x - 7.5) * (x - 7.5) + (y - 8.5) * (y - 8.5)
			if d2 <= 13.5:
				px[y * 16 + x] = 0 if (x == 5 and y == 7) else (3 if (x >= 8 or y >= 10) else 2)
	px[3 * 16 + 7] = 12; px[4 * 16 + 7] = 12
	px[3 * 16 + 8] = 5; px[3 * 16 + 9] = 5; px[4 * 16 + 9] = 6
	return _px_arr_to_hex(px, 16)


static func _make_preset_star_moon() -> String:
	# 8: 夜空靛蓝, 9: 星雾藤紫底边, 4: 暖金弯月与滚边, 1: 奶油星光
	var px := PackedInt32Array(); px.resize(256); px.fill(8)
	for x in range(16):
		px[13 * 16 + x] = 9
		px[14 * 16 + x] = 4
		px[15 * 16 + x] = 8
	for y in range(3, 12):
		for x in range(3, 12):
			var d1 := (x - 7.0) * (x - 7.0) + (y - 7.5) * (y - 7.5)
			var d2 := (x - 9.0) * (x - 9.0) + (y - 6.7) * (y - 6.7)
			if d1 <= 16.5 and d2 >= 10.5:
				px[y * 16 + x] = 4
	for pt in [Vector2i(11, 4), Vector2i(12, 9), Vector2i(3, 5), Vector2i(4, 11)]:
		px[pt.y * 16 + pt.x] = 1
	return _px_arr_to_hex(px, 16)


func validate_state() -> Array[String]:
	if not _dirty_validation and _validated_slots_size == slots.size() and _validated_ground_size == ground.size():
		return _cached_validation_errs.duplicate()
	var errs: Array[String] = _import_errors.duplicate()
	var ids: Dictionary = {}
	var n16 := 0
	var n32 := 0
	for s in slots:
		var sid := String(s.get("id", ""))
		var k := String(s.get("kind", "s16"))
		var px_s := String(s.get("px", ""))
		if sid.is_empty() or ids.has(sid):
			errs.append("bad_design_id")
		if k != "s16" and k != "p32":
			errs.append("bad_design_kind")
		if not is_valid_hex_px(px_s, k):
			errs.append("bad_design_pixels_%s" % sid)
		ids[sid] = true
		if k == "p32":
			n32 += 1
		else:
			n16 += 1
	if not (max_p32_slots in [MAX_P32_SLOTS, MAX_P32_SLOTS_EXPANDED]):
		errs.append("invalid_p32_cap")
	if n16 > MAX_S16_SLOTS or n32 > max_p32_slots:
		errs.append("slot_cap_exceeded")
	for gk in ground.keys():
		if not ids.has(String(ground[gk])):
			errs.append("dangling_ground_ref_%s" % String(gk))
	_cached_validation_errs = errs
	_validated_slots_size = slots.size()
	_validated_ground_size = ground.size()
	_dirty_validation = false
	return errs.duplicate()


func to_dict() -> Dictionary:
	var sl_out: Array = []
	for s in slots:
		sl_out.append(s.duplicate(true))
	var out := {
		"slots": sl_out,
		"ground": ground.duplicate(true),
		"next_design_seq": _next_design_seq,
	}
	if max_p32_slots != MAX_P32_SLOTS:
		out["max_p32_slots"] = max_p32_slots
	return out


func from_dict(d: Dictionary) -> void:
	reset_fresh()
	if d.is_empty():
		return
	if d.has("max_p32_slots"):
		var raw_cap: Variant = d["max_p32_slots"]
		var cap_ok: bool = (raw_cap is int) or (raw_cap is float and is_finite(float(raw_cap)) and float(raw_cap) == floor(float(raw_cap)))
		if not cap_ok:
			_import_errors.append("invalid_p32_cap_type")
		else:
			var cap_i := int(raw_cap)
			if cap_i in [MAX_P32_SLOTS, MAX_P32_SLOTS_EXPANDED]:
				max_p32_slots = cap_i
			else:
				_import_errors.append("invalid_p32_cap")
	var raw_seq: Variant = d.get("next_design_seq", 1)
	if raw_seq is int:
		_next_design_seq = maxi(1, int(raw_seq))
	elif raw_seq is float and is_finite(float(raw_seq)) and float(raw_seq) == floor(float(raw_seq)):
		_next_design_seq = maxi(1, int(raw_seq))
	var sl_v: Variant = d.get("slots", [])
	if sl_v is Array:
		for sv in (sl_v as Array):
			if not (sv is Dictionary):
				_import_errors.append("bad_design_slot_entry")
				continue
			var sd := sv as Dictionary
			var raw_k := String(sd.get("kind", "s16"))
			if raw_k != "s16" and raw_k != "p32":
				_import_errors.append("bad_design_kind")
				continue
			var px_s := String(sd.get("px", ""))
			var sid := String(sd.get("id", ""))
			if not is_valid_hex_px(px_s, raw_k):
				_import_errors.append("bad_design_pixels_%s" % sid)
				continue
			slots.append({
				"id": sid,
				"kind": raw_k,
				"name": String(sd.get("name", "自制图案")),
				"px": px_s.to_lower(),
				"rev": maxi(1, int(sd.get("rev", 1))),
			})
			_slot_by_id[sid] = slots.size() - 1
			var sid_seq := _extract_seq_from_id(sid)
			if sid_seq >= 0:
				_next_design_seq = maxi(_next_design_seq, sid_seq + 1)
	else:
		_import_errors.append("invalid_design_slots_type")
	var gr_v: Variant = d.get("ground", {})
	if gr_v is Dictionary:
		for gk in (gr_v as Dictionary).keys():
			var did := String((gr_v as Dictionary)[gk])
			if _slot_by_id.has(did):
				ground[String(gk)] = did
			else:
				_import_errors.append("dangling_ground_ref_%s" % String(gk))
	else:
		_import_errors.append("invalid_design_ground_type")
	_mark_dirty()
