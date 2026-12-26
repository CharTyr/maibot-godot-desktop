extends RefCounted
## The phone, full map and check-in cards share the same 112×96 rasterizer.
const Budget = preload("res://scripts/isle/world/isle_generation_budget.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const LANDMARKS := {"furn_plaza_stone_fountain": "石砌涌泉", "furn_south_wood_gazebo": "木敞亭", "furn_wisteria_pergola": "紫藤花廊", "furn_moss_stone_well": "古井", "furn_bamboo_water_spout": "竹筒石钵"}


static func paint_tiles(tm: IsleTileMapScript, buf: PackedByteArray, budget: Budget) -> void:
	var w := IsleTileMapScript.WIDTH
	var h := IsleTileMapScript.HEIGHT
	var want_len := w * h * 4
	if buf.size() != want_len:
		buf.resize(want_len)
	var is_lk := tm.is_lake()
	var col_sea := Color("#54968E") if is_lk else Color("#6CA8C8")
	var col_river := Color("#6CB4A8") if is_lk else Color("#7BBFD6")
	var col_beach := Color("#B8B8A4") if is_lk else Color("#E8D8A8")
	var col_rock := Color("#7E8E86") if is_lk else Color("#8E969C")
	var col_l1 := Color("#72A670") if is_lk else Color("#86BA6E")
	var col_l2 := Color("#5D9062") if is_lk else Color("#72A860")
	var col_l3 := Color("#4A7856") if is_lk else Color("#5E9454")
	var col_plaza := Color("#C9A688") if is_lk else Color("#D8A886")
	var col_dock := Color("#9E7B56") if is_lk else Color("#B89268")
	var col_path := Color("#D6C6A4") if is_lk else Color("#DFC9A0")
	var col_ridge3 := Color("#567465")
	var col_ridge2 := Color("#6B8976")
	var off := 0
	for z in range(h):
		if budget != null and not await budget.checkpoint():
			return
		for x in range(w):
			var g := tm.get_ground(x, z)
			var lv := tm.get_height(x, z)
			var c := col_sea
			match g:
				IsleTileMapScript.Ground.SEA: c = col_sea
				IsleTileMapScript.Ground.RIVER, IsleTileMapScript.Ground.POND, IsleTileMapScript.Ground.WATERFALL: c = col_river
				IsleTileMapScript.Ground.BEACH: c = col_beach
				IsleTileMapScript.Ground.ROCK_SHORE: c = col_rock
				IsleTileMapScript.Ground.PLAZA: c = col_plaza
				IsleTileMapScript.Ground.AIRPORT_DOCK: c = col_dock
				_:
					c = col_l3 if lv >= 3 else (col_l2 if lv == 2 else col_l1)
					if tm.get_path(x, z) != IsleTileMapScript.PathKind.NONE:
						c = col_path
			if tm.is_boundary_ridge(x, z):
				c = col_ridge3 if lv >= 3 else col_ridge2
			buf[off] = c.r8
			buf[off + 1] = c.g8
			buf[off + 2] = c.b8
			buf[off + 3] = 255
			off += 4
	var col_tree := Color("#548865")
	for p_v in tm.placements.values():
		var p := p_v as Dictionary
		var k := String(p.get("kind", ""))
		if is_lk and k.ends_with("_tree"):
			var tx_i := int(p.get("cx", 0))
			var tz_i := int(p.get("cz", 0))
			if tm.in_bounds(tx_i, tz_i):
				var toff := (tz_i * w + tx_i) * 4
				buf[toff] = col_tree.r8
				buf[toff + 1] = col_tree.g8
				buf[toff + 2] = col_tree.b8
				buf[toff + 3] = 255
		if LANDMARKS.has(p.get("item_id", "")):
			for dx in int(p.w):
				for dz in int(p.h):
					_pixel(buf, int(p.cx) + dx, int(p.cz) + dz, Color("#78D2DB") if p.item_id in ["furn_plaza_stone_fountain", "furn_bamboo_water_spout"] else Color("#AB7197"))
		if k in ["player_tent", "player_house", "villager_tent", "villager_house", "shop_t1", "shop_t2", "cabin", "tailor_shop", "cafe_cabin", "campsite"]:
			var px := int(p.get("cx", 0))
			var pz := int(p.get("cz", 0))
			var def_span := 4 if k in ["player_house", "shop_t1", "shop_t2", "cabin", "tailor_shop", "cafe_cabin"] else 3
			var bw := maxi(1, int(p.get("w", def_span)))
			var bh := maxi(1, int(p.get("h", def_span)))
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
			for dz in range(bh):
				for dx in range(bw):
					var bx := px + dx
					var bz := pz + dz
					if tm.in_bounds(bx, bz):
						var boff := (bz * w + bx) * 4
						buf[boff] = tc.r8
						buf[boff + 1] = tc.g8
						buf[boff + 2] = tc.b8
						buf[boff + 3] = 255
	for b in tm.bridges.values():
		var east: bool = b.dir in ["east", "west"]
		var deck := Color("#9EA4A8") if b.get("style", "") == "stone_bridge" else Color("#C89862")
		for i in clampi(int(b.span), 2, 5):
			for side in 2:
				var c := Vector2i(int(b.cx), int(b.cz)) + (Vector2i(i, side) if east else Vector2i(side, i))
				_pixel(buf, c.x, c.y, deck if side == 0 else deck.darkened(0.32))
	for r in tm.ramps.values():
		_pixel(buf, r.cx, r.cz, Color("#FFE3A3") if (int(r.cx) + int(r.cz)) % 2 == 0 else Color("#C59765"))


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
