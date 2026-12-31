extends RefCounted
## The phone, full map and check-in cards share the same 112×96 rasterizer.
const Budget = preload("res://scripts/isle/world/isle_generation_budget.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const LANDMARKS := {"furn_plaza_stone_fountain": "石砌涌泉", "furn_south_wood_gazebo": "木敞亭", "furn_wisteria_pergola": "紫藤花廊", "furn_moss_stone_well": "古井", "furn_bamboo_water_spout": "竹筒石钵"}


static func _build_palette_lut(is_lk: bool, season_id: String = "") -> PackedByteArray:
	## Packed 12-entry RGBA8 LUT indexed by tile visual class (0..11) — zero per-cell Color/r8 conversions.
	## 0=sea, 1=river/pond/fall, 2=beach, 3=rock, 4=l1, 5=l2, 6=l3, 7=plaza, 8=dock, 9=path, 10=ridge3, 11=ridge2
	## Seasonal ground tints mirror the HUD minimap (`IsleHud.rebuild_minimap_texture`) so both maps agree.
	var cols: Array[Color] = [
		Color("#54968E") if is_lk else Color("#6CA8C8"),
		Color("#6CB4A8") if is_lk else Color("#7BBFD6"),
		Color("#B8B8A4") if is_lk else Color("#E8D8A8"),
		Color("#7E8E86") if is_lk else Color("#8E969C"),
		Color("#72A670") if is_lk else Color("#86BA6E"),
		Color("#5D9062") if is_lk else Color("#72A860"),
		Color("#4A7856") if is_lk else Color("#5E9454"),
		Color("#C9A688") if is_lk else Color("#D8A886"),
		Color("#9E7B56") if is_lk else Color("#B89268"),
		Color("#D6C6A4") if is_lk else Color("#DFC9A0"),
		Color("#567465"),
		Color("#6B8976"),
	]
	if season_id == "winter":
		cols[0] = Color("#588A9E") if is_lk else Color("#6B9BB2")
		cols[1] = Color("#669EB0") if is_lk else Color("#6FA4BA")
		cols[2] = Color("#CFCBC0") if is_lk else Color("#DFD8C6")
		cols[4] = Color("#D6E0EC") if is_lk else Color("#E2E9F2")
		cols[5] = Color("#C2D0E0") if is_lk else Color("#CEDAE8")
		cols[6] = Color("#ABBCCF") if is_lk else Color("#B8C8DC")
		cols[9] = Color("#CDBFA4")
	elif season_id == "autumn":
		cols[4] = Color("#C5A46A") if is_lk else Color("#D8B87A")
		cols[5] = Color("#B08C52") if is_lk else Color("#C49D5E")
		cols[6] = Color("#987440") if is_lk else Color("#AD8246")
	elif season_id == "spring":
		cols[4] = Color("#86BC7C") if is_lk else Color("#C4DE9F")
		cols[5] = Color("#6FA36B") if is_lk else Color("#AACA84")
		cols[6] = Color("#598A5B") if is_lk else Color("#8FB46A")
	var lut := PackedByteArray()
	lut.resize(cols.size() * 4)
	for i in range(cols.size()):
		var ci := cols[i]
		var o := i * 4
		lut[o] = ci.r8
		lut[o + 1] = ci.g8
		lut[o + 2] = ci.b8
		lut[o + 3] = 255
	return lut


static func _paint_base_region(tm: IsleTileMapScript, buf: PackedByteArray, x0: int, z0: int, x1: int, z1: int, is_lk: bool, lut: PackedByteArray) -> void:
	var w := IsleTileMapScript.WIDTH
	var h := IsleTileMapScript.HEIGHT
	var g_arr := tm.ground_arr
	var h_arr := tm.height_arr
	var p_arr := tm.path_arr
	var has_ridge := is_lk or tm.is_harbor_bay()
	var w_m1 := w - 1
	var ridge_z_max := h - 12
	for z in range(z0, z1):
		var row_ci := z * w
		var off := (row_ci + x0) * 4
		var z_in_ridge := has_ridge and z < ridge_z_max
		for x in range(x0, x1):
			var ci := row_ci + x
			var g := g_arr[ci]
			var lv := h_arr[ci]
			var slot: int
			if g == 3: # Ground.GRASS (most common cell — fast path first)
				if p_arr[ci] != 0:
					slot = 9
				else:
					slot = 6 if lv >= 3 else (5 if lv == 2 else 4)
			elif g == 0: # SEA
				slot = 0
			elif g == 4 or g == 5 or g == 6: # RIVER / POND / WATERFALL
				slot = 1
			elif g == 1: # BEACH
				slot = 2
			elif g == 2: # ROCK_SHORE
				slot = 3
			elif g == 7: # PLAZA
				slot = 7
			elif g == 8: # AIRPORT_DOCK
				slot = 8
			else:
				slot = 4
			if z_in_ridge and lv >= 2:
				var edge_d := z if z < x else x
				var rx := w_m1 - x
				if rx < edge_d:
					edge_d = rx
				if edge_d < 9:
					slot = 10 if lv >= 3 else 11
			var lo := slot * 4
			buf[off] = lut[lo]
			buf[off + 1] = lut[lo + 1]
			buf[off + 2] = lut[lo + 2]
			buf[off + 3] = 255
			off += 4


static func _paint_overlays(tm: IsleTileMapScript, buf: PackedByteArray, is_lk: bool, clip_valid: bool, x0: int, z0: int, x1: int, z1: int) -> void:
	var w := IsleTileMapScript.WIDTH
	var tr_r := 84
	var tr_g := 136
	var tr_b := 101
	for p_v in tm.placements.values():
		var p := p_v as Dictionary
		var k := String(p.get("kind", ""))
		var px := int(p.get("cx", 0))
		var pz := int(p.get("cz", 0))
		if is_lk and k.ends_with("_tree"):
			if (not clip_valid or (px >= x0 and px < x1 and pz >= z0 and pz < z1)) and tm.in_bounds(px, pz):
				var toff := (pz * w + px) * 4
				buf[toff] = tr_r
				buf[toff + 1] = tr_g
				buf[toff + 2] = tr_b
				buf[toff + 3] = 255
		var iid := String(p.get("item_id", ""))
		if not iid.is_empty() and LANDMARKS.has(iid):
			var lw := int(p.get("w", 1))
			var lh := int(p.get("h", 1))
			if not clip_valid or (px + lw > x0 and px < x1 and pz + lh > z0 and pz < z1):
				var lcol := Color("#78D2DB") if (iid == "furn_plaza_stone_fountain" or iid == "furn_bamboo_water_spout") else Color("#AB7197")
				for dx in range(lw):
					for dz in range(lh):
						var lx := px + dx
						var lz := pz + dz
						if not clip_valid or (lx >= x0 and lx < x1 and lz >= z0 and lz < z1):
							_pixel(buf, lx, lz, lcol)
		if k in ["player_tent", "player_house", "villager_tent", "villager_house", "shop_t1", "shop_t2", "cabin", "tailor_shop", "cafe_cabin", "campsite"]:
			var def_span := 4 if k in ["player_house", "shop_t1", "shop_t2", "cabin", "tailor_shop", "cafe_cabin"] else 3
			var bw := maxi(1, int(p.get("w", def_span)))
			var bh := maxi(1, int(p.get("h", def_span)))
			if clip_valid and (px + bw <= x0 or px >= x1 or pz + bh <= z0 or pz >= z1):
				continue
			var tc := Color("#E4A876")
			if k == "player_tent" or k == "player_house":
				tc = Color("#F08A5D")
			elif k in ["shop_t1", "shop_t2", "cabin"] or (is_lk and k in ["villager_house", "villager_tent"]):
				tc = Color("#5F8EA8")
			elif k == "tailor_shop":
				tc = Color("#6E9B87")
			elif k == "cafe_cabin":
				tc = Color("#9E7652")
			elif k == "campsite":
				tc = Color("#D8A866")
			var br := tc.r8
			var bg := tc.g8
			var bb := tc.b8
			var dz0 := maxi(0, z0 - pz) if clip_valid else 0
			var dz1 := mini(bh, z1 - pz) if clip_valid else bh
			var dx0 := maxi(0, x0 - px) if clip_valid else 0
			var dx1 := mini(bw, x1 - px) if clip_valid else bw
			for dz in range(dz0, dz1):
				var bz := pz + dz
				if bz < 0 or bz >= IsleTileMapScript.HEIGHT:
					continue
				for dx in range(dx0, dx1):
					var bx := px + dx
					if bx >= 0 and bx < w:
						var boff := (bz * w + bx) * 4
						buf[boff] = br
						buf[boff + 1] = bg
						buf[boff + 2] = bb
						buf[boff + 3] = 255
	for b in tm.bridges.values():
		var east: bool = b.dir in ["east", "west"]
		var deck := Color("#9EA4A8") if b.get("style", "") == "stone_bridge" else Color("#C89862")
		var deck_d := deck.darkened(0.32)
		var span := clampi(int(b.span), 2, 5)
		var bcx := int(b.cx)
		var bcz := int(b.cz)
		for i in range(span):
			for side in range(2):
				var cx_b := bcx + (i if east else side)
				var cz_b := bcz + (side if east else i)
				if not clip_valid or (cx_b >= x0 and cx_b < x1 and cz_b >= z0 and cz_b < z1):
					_pixel(buf, cx_b, cz_b, deck if side == 0 else deck_d)
	for r in tm.ramps.values():
		var rcx := int(r.cx)
		var rcz := int(r.cz)
		if not clip_valid or (rcx >= x0 and rcx < x1 and rcz >= z0 and rcz < z1):
			_pixel(buf, rcx, rcz, Color("#FFE3A3") if (rcx + rcz) % 2 == 0 else Color("#C59765"))


static func paint_tiles(tm: IsleTileMapScript, buf: PackedByteArray, budget: Budget, season_id: String = "") -> void:
	var w := IsleTileMapScript.WIDTH
	var h := IsleTileMapScript.HEIGHT
	var want_len := w * h * 4
	if buf.size() != want_len:
		buf.resize(want_len)
	var is_lk := tm.is_lake()
	var lut := _build_palette_lut(is_lk, season_id)
	if budget == null:
		_paint_base_region(tm, buf, 0, 0, w, h, is_lk, lut)
	else:
		# Yield cleanly on chunked row bands when running under a frame budget
		var step_z := 16
		for z0 in range(0, h, step_z):
			if not await budget.checkpoint():
				return
			_paint_base_region(tm, buf, 0, z0, w, mini(h, z0 + step_z), is_lk, lut)
	_paint_overlays(tm, buf, is_lk, false, 0, 0, w, h)


static func patch_rect(tm: IsleTileMapScript, buf: PackedByteArray, dirty_rect: Rect2i, season_id: String = "") -> bool:
	## Incremental dirty-rect minimap/map repaint (~40x faster than full paint_tiles on single-acre terraform edits).
	var w := IsleTileMapScript.WIDTH
	var h := IsleTileMapScript.HEIGHT
	if buf.size() != w * h * 4:
		return false
	var x0 := clampi(dirty_rect.position.x, 0, w)
	var z0 := clampi(dirty_rect.position.y, 0, h)
	var x1 := clampi(dirty_rect.end.x, x0, w)
	var z1 := clampi(dirty_rect.end.y, z0, h)
	if x1 <= x0 or z1 <= z0:
		return true
	var is_lk := tm.is_lake()
	var lut := _build_palette_lut(is_lk, season_id)
	_paint_base_region(tm, buf, x0, z0, x1, z1, is_lk, lut)
	_paint_overlays(tm, buf, is_lk, true, x0, z0, x1, z1)
	return true


static func _pixel(buf: PackedByteArray, x: int, z: int, color: Color) -> void:
	if IsleTileMapScript.in_bounds(x, z):
		var i := IsleTileMapScript.idx(x, z) * 4
		buf[i] = color.r8
		buf[i + 1] = color.g8
		buf[i + 2] = color.b8


static func render_candidate(tm: IsleTileMapScript, budget: Budget) -> ImageTexture:
	var bytes := PackedByteArray()
	await paint_tiles(tm, bytes, budget)
	if budget.cancelled:
		return null
	return tile_texture(bytes)


static func tile_texture(bytes: PackedByteArray) -> ImageTexture:
	var w := IsleTileMapScript.WIDTH
	var h := IsleTileMapScript.HEIGHT
	var img := Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, bytes)
	return ImageTexture.create_from_image(img)
