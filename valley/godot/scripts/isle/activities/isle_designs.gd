extends RefCounted
class_name IsleDesigns
## Custom Pixel Pattern Studio (我的设计 · 16x16 & 32x32) (Opus M5 §1.3 & Carbon §4.2).
## - Up to 50 `s16` (16x16) + 10 `p32` (32x32) slots stored as compact hex 4-bit palette index strings (0..15).
## - Strict zero-black palette (reuses `IsleTownHall.FLAG_PALETTE_HEX` 16 warm shades).
## - Ground mats live in `ground` overlay dict ("cx,cz" -> design_id) WITHOUT mutating `tile_map.path_arr`!
## - Deleting a slot cascades cleanly to clear ALL `ground` & `closet.worn_design` references.
## - Op return dicts NEVER include pixel payloads (keeps persistent receipts compact!).

const IsleTownHallScript = preload("res://scripts/isle/facilities/isle_town_hall.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleClosetScript = preload("res://scripts/isle/player/isle_closet.gd")

const MAX_S16_SLOTS: int = 50
const MAX_P32_SLOTS: int = 10
const HEX_CHARS := "0123456789abcdef"

var slots: Array[Dictionary] = [] # [{id, kind:"s16"|"p32", name, px, rev}]
var ground: Dictionary = {} # "cx,cz" -> design_id


func reset_fresh() -> void:
	slots.clear()
	ground.clear()


func ensure_presets() -> void:
	if not slots.is_empty():
		return
	slots.append({"id": "des_preset_0", "kind": "s16", "name": "晴风麦穗", "px": _make_preset_wheat(), "rev": 1})
	slots.append({"id": "des_preset_1", "kind": "s16", "name": "碧海波纹", "px": _make_preset_wave(), "rev": 1})
	slots.append({"id": "des_preset_2", "kind": "s16", "name": "红果田园", "px": _make_preset_apple(), "rev": 1})
	slots.append({"id": "des_preset_3", "kind": "s16", "name": "星月夜曲", "px": _make_preset_star_moon(), "rev": 1})


static func _px_arr_to_hex(pixels: PackedInt32Array, dim: int) -> String:
	var n := dim * dim
	var buf := PackedByteArray()
	buf.resize(n)
	for i in range(n):
		var ci := clampi(int(pixels[i]) if i < pixels.size() else 0, 0, 15)
		buf[i] = HEX_CHARS.unicode_at(ci)
	return buf.get_string_from_ascii()


static func hex_to_px_arr(hex_s: String, dim: int) -> PackedInt32Array:
	var n := dim * dim
	var out := PackedInt32Array()
	out.resize(n)
	var clean := hex_s.to_lower()
	for i in range(n):
		if i < clean.length():
			var idx := HEX_CHARS.find(clean.substr(i, 1))
			out[i] = clampi(idx if idx >= 0 else 0, 0, 15)
		else:
			out[i] = 0
	return out


static func is_valid_hex_px(hex_s: String, kind: String) -> bool:
	var dim := 32 if kind == "p32" else 16
	if hex_s.length() != dim * dim:
		return false
	var low := hex_s.to_lower()
	for i in range(low.length()):
		if HEX_CHARS.find(low.substr(i, 1)) < 0:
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
	## 2x2 mode pooling so 32x32 designs cleanly pool down to 16x16 (also used when setting island flag!).
	var out := PackedInt32Array()
	out.resize(256)
	for y in range(16):
		for x in range(16):
			var counts: Dictionary = {}
			var best_c := 0
			var best_n := -1
			for dy in range(2):
				for dx in range(2):
					var si := (y * 2 + dy) * 32 + (x * 2 + dx)
					var ci := clampi(int(px32[si]) if si < px32.size() else 0, 0, 15)
					var cn := int(counts.get(ci, 0)) + 1
					counts[ci] = cn
					if cn > best_n:
						best_n = cn
						best_c = ci
			out[y * 16 + x] = best_c
	return out


func get_slot_by_id(design_id: String) -> Dictionary:
	for s in slots:
		if String(s.get("id", "")) == design_id:
			return s
	return {}


func count_by_kind(kind: String) -> int:
	var n := 0
	for s in slots:
		if String(s.get("kind", "s16")) == kind:
			n += 1
	return n


func save_slot(design_id: String, kind: String, design_name: String, pixels: PackedInt32Array) -> Dictionary:
	## Saves or updates a 16x16 or 32x32 design slot. Return dict strips raw pixels (Opus §5 #8).
	var k := "p32" if kind == "p32" else "s16"
	var dim := 32 if k == "p32" else 16
	var hex_s := _px_arr_to_hex(pixels, dim)
	var clean_name := design_name.strip_edges().left(16)
	if clean_name.is_empty():
		clean_name = "晴风自制图案"
	for i in range(slots.size()):
		if String(slots[i].get("id", "")) == design_id:
			var old_k := String(slots[i].get("kind", "s16"))
			if old_k != k:
				var lim := MAX_P32_SLOTS if k == "p32" else MAX_S16_SLOTS
				if count_by_kind(k) >= lim:
					return {"ok": false, "reason": "slot_limit_reached"}
			var rev := int(slots[i].get("rev", 1)) + 1
			slots[i] = {"id": design_id, "kind": k, "name": clean_name, "px": hex_s, "rev": rev}
			return {"ok": true, "id": design_id, "kind": k, "rev": rev}
	var lim_new := MAX_P32_SLOTS if k == "p32" else MAX_S16_SLOTS
	if count_by_kind(k) >= lim_new:
		return {"ok": false, "reason": "slot_limit_reached"}
	var new_id := design_id.strip_edges()
	if new_id.is_empty():
		new_id = "des_%s_%d" % [k, slots.size() + 1]
	slots.append({"id": new_id, "kind": k, "name": clean_name, "px": hex_s, "rev": 1})
	return {"ok": true, "id": new_id, "kind": k, "rev": 1}


func delete_slot(design_id: String, closet: IsleClosetScript = null, tile_map: IsleTileMapScript = null) -> Dictionary:
	## Deletes a design slot and cascades cleanup across `ground` tiles, CUSTOM path tiles AND `closet.worn_design`!
	var idx := -1
	for i in range(slots.size()):
		if String(slots[i].get("id", "")) == design_id:
			idx = i
			break
	if idx < 0:
		return {"ok": false, "reason": "not_found"}
	slots.remove_at(idx)
	var cleared_ground := 0
	for gk in ground.keys():
		if String(ground[gk]) == design_id:
			ground.erase(gk)
			cleared_ground += 1
			if tile_map != null and not tile_map.write_fence:
				var parts := String(gk).split(",")
				if parts.size() == 2:
					var gcx := int(parts[0])
					var gcz := int(parts[1])
					if tile_map.in_bounds(gcx, gcz) and tile_map.get_path(gcx, gcz) == IsleTileMapScript.PathKind.CUSTOM:
						tile_map.set_path(gcx, gcz, IsleTileMapScript.PathKind.NONE)
	var cleared_closet := closet.clear_design_references(design_id) if closet != null else 0
	return {"ok": true, "id": design_id, "removed_idx": idx, "cleared_ground": cleared_ground, "cleared_closet": cleared_closet}


func apply_to_ground(tile_map: IsleTileMapScript, cx: int, cz: int, design_id: String) -> Dictionary:
	## Places a custom design mat on grass/beach overlay WITHOUT touching `tile_map.path_arr` (Opus §5 #11)!
	if tile_map == null:
		return {"ok": false, "reason": "no_tile_map"}
	if get_slot_by_id(design_id).is_empty():
		return {"ok": false, "reason": "design_not_found"}
	if not tile_map.in_bounds(cx, cz):
		return {"ok": false, "reason": "out_of_bounds"}
	var g := tile_map.get_ground(cx, cz)
	if g != IsleTileMapScript.Ground.GRASS and g != IsleTileMapScript.Ground.BEACH:
		return {"ok": false, "reason": "invalid_ground"}
	if tile_map.get_path(cx, cz) != IsleTileMapScript.PathKind.NONE:
		return {"ok": false, "reason": "path_occupied"}
	if tile_map.is_bridge_cell(cx, cz) or not tile_map.get_ramp_at(cx, cz).is_empty():
		return {"ok": false, "reason": "structure_occupied"}
	var key := "%d,%d" % [cx, cz]
	ground[key] = design_id
	return {"ok": true, "cell": [cx, cz], "design_id": design_id}


func erase_from_ground(cx: int, cz: int) -> bool:
	var key := "%d,%d" % [cx, cz]
	if ground.has(key):
		ground.erase(key)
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


func build_texture_image(design_id: String) -> Image:
	var sl := get_slot_by_id(design_id)
	if sl.is_empty():
		return null
	var k := String(sl.get("kind", "s16"))
	var dim := 32 if k == "p32" else 16
	var px := hex_to_px_arr(String(sl.get("px", "")), dim)
	var pal := IsleTownHallScript.FLAG_PALETTE_HEX
	var img := Image.create(dim, dim, false, Image.FORMAT_RGBA8)
	for y in range(dim):
		for x in range(dim):
			var ci := clampi(int(px[y * dim + x]), 0, pal.size() - 1)
			img.set_pixel(x, y, Color(pal[ci]))
	return img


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
	var errs: Array[String] = []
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
	if n16 > MAX_S16_SLOTS or n32 > MAX_P32_SLOTS:
		errs.append("slot_cap_exceeded")
	for gk in ground.keys():
		if not ids.has(String(ground[gk])):
			errs.append("dangling_ground_ref_%s" % String(gk))
	return errs


func to_dict() -> Dictionary:
	var sl_out: Array = []
	for s in slots:
		sl_out.append(s.duplicate(true))
	return {
		"slots": sl_out,
		"ground": ground.duplicate(true),
	}


func from_dict(d: Dictionary) -> void:
	reset_fresh()
	if d.is_empty():
		return
	var sl_v: Variant = d.get("slots", [])
	if sl_v is Array:
		for sv in (sl_v as Array):
			if sv is Dictionary:
				var sd := sv as Dictionary
				var k := "p32" if String(sd.get("kind", "s16")) == "p32" else "s16"
				var px_s := String(sd.get("px", ""))
				if is_valid_hex_px(px_s, k):
					slots.append({
						"id": String(sd.get("id", "")),
						"kind": k,
						"name": String(sd.get("name", "自制图案")),
						"px": px_s.to_lower(),
						"rev": maxi(1, int(sd.get("rev", 1))),
					})
	var gr_v: Variant = d.get("ground", {})
	if gr_v is Dictionary:
		for gk in (gr_v as Dictionary).keys():
			var did := String((gr_v as Dictionary)[gk])
			if not get_slot_by_id(did).is_empty():
				ground[String(gk)] = did
