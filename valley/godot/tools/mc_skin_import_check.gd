extends "res://tools/isle_daily_life_check.gd"
## End-to-end verification for Minecraft Skin (64x64 Classic/Slim, 64x32 Legacy, 128x128 HD & Creature)
## direct import -> Chibi Voxel Character + IsleDesigns 16-color clothing patterns & IsleCloset.worn_design.

const McImporter = preload("res://scripts/voxel_character/voxel_mc_skin_importer.gd")
const PaintBook = preload("res://scripts/voxel_character/voxel_paint_book.gd")
const Patterns = preload("res://scripts/voxel_character/voxel_patterns.gd")
const Bridge = preload("res://scripts/voxel_character/voxel_recipe_bridge.gd")
const Baker = preload("res://scripts/voxel_character/voxel_portrait_baker.gd")
const Atlas = preload("res://scripts/voxel_character/voxel_clover_atlas.gd")
const Closet = preload("res://scripts/isle/player/isle_closet.gd")
const DesignModalScript = preload("res://scripts/isle/ui/isle_design_modal.gd")


static func _fill_mc_box(img: Image, ox: int, oy: int, w: int, h: int, d: int, col: Color) -> void:
	for s in range(6):
		var r := McImporter._mc_face_rect(ox, oy, w, h, d, s)
		img.fill_rect(r, col)


static func _make_classic_steve_skin() -> Image:
	## 64x64 Classic (4px arms): brown short hair, eyes at y=4, cyan short-sleeve tee, indigo jeans, grey sneakers.
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	img.fill(Color.TRANSPARENT)
	var skin_c := Color.html("#E5B492")
	var hair_c := Color.html("#5C3A24")
	var tee_c := Color.html("#3FA7B8")
	var pants_c := Color.html("#3E5496")
	var shoe_c := Color.html("#6E737D")

	_fill_mc_box(img, 0, 0, 8, 8, 8, skin_c)
	# Hair cap on top, back, upper sides, and 2-row forehead fringe
	img.fill_rect(McImporter._mc_face_rect(0, 0, 8, 8, 8, 4), hair_c)
	img.fill_rect(McImporter._mc_face_rect(0, 0, 8, 8, 8, 1), hair_c)
	img.fill_rect(Rect2i(0, 8, 8, 3), hair_c)
	img.fill_rect(Rect2i(16, 8, 8, 3), hair_c)
	img.fill_rect(Rect2i(8, 8, 8, 2), hair_c)
	# Eyes at y=4 (front 8..15, 8..15 => y=12)
	img.set_pixel(9, 12, Color.WHITE)
	img.set_pixel(10, 12, Color.html("#3B55B5"))
	img.set_pixel(13, 12, Color.html("#3B55B5"))
	img.set_pixel(14, 12, Color.WHITE)
	# Smile/mouth at y=6
	img.set_pixel(11, 14, Color.html("#9E5E4B"))
	img.set_pixel(12, 14, Color.html("#9E5E4B"))

	# Torso: cyan tee with golden center emblem
	_fill_mc_box(img, 16, 16, 8, 12, 4, tee_c)
	img.fill_rect(Rect2i(23, 23, 2, 4), Color.html("#F2C44E"))

	# Classic 4px arms: top 4 rows cyan short sleeve, bottom 8 rows bare skin
	for a_pos in [Vector2i(40, 16), Vector2i(32, 48)]:
		_fill_mc_box(img, a_pos.x, a_pos.y, 4, 12, 4, skin_c)
		for s in [0, 1, 2, 3]:
			var ar := McImporter._mc_face_rect(a_pos.x, a_pos.y, 4, 12, 4, s)
			img.fill_rect(Rect2i(ar.position.x, ar.position.y, ar.size.x, 4), tee_c)
		img.fill_rect(McImporter._mc_face_rect(a_pos.x, a_pos.y, 4, 12, 4, 4), tee_c)

	# Legs: indigo trousers + 2-row grey sneakers
	for l_pos in [Vector2i(0, 16), Vector2i(16, 48)]:
		_fill_mc_box(img, l_pos.x, l_pos.y, 4, 12, 4, pants_c)
		for s in [0, 1, 2, 3]:
			var lr := McImporter._mc_face_rect(l_pos.x, l_pos.y, 4, 12, 4, s)
			img.fill_rect(Rect2i(lr.position.x, lr.position.y + 10, lr.size.x, 2), shoe_c)
		img.fill_rect(McImporter._mc_face_rect(l_pos.x, l_pos.y, 4, 12, 4, 5), shoe_c)
	return img


static func _make_slim_anime_jacket_skin() -> Image:
	## 64x64 Slim (3px arms): pastel pink long twin-tail hair draping onto back, dark charcoal jacket
	## with lighter charcoal lapel/buttons on 2nd layer, coral sleeves, pleated skirt + bare knees + tall boots.
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	img.fill(Color.TRANSPARENT)
	var skin_c := Color.html("#FFE2CC")
	var hair_c := Color.html("#F094B0")
	var shirt_c := Color.html("#FAF4E8")
	var jacket_dark := Color.html("#1B191E")
	var jacket_lapel := Color.html("#4A4854")
	var sleeve_c := Color.html("#D66260")
	var skirt_c := Color.html("#4E669E")
	var boot_c := Color.html("#4A2E2B")

	_fill_mc_box(img, 0, 0, 8, 8, 8, skin_c)
	img.fill_rect(McImporter._mc_face_rect(0, 0, 8, 8, 8, 4), hair_c)
	img.fill_rect(McImporter._mc_face_rect(0, 0, 8, 8, 8, 1), hair_c)
	img.fill_rect(Rect2i(0, 8, 8, 6), hair_c)
	img.fill_rect(Rect2i(16, 8, 8, 6), hair_c)
	# Center-parted bangs on Hat 2nd layer (32, 0) + hime side locks
	img.fill_rect(Rect2i(40, 8, 3, 3), hair_c)
	img.fill_rect(Rect2i(45, 8, 3, 3), hair_c)
	img.fill_rect(Rect2i(40, 11, 1, 5), hair_c)
	img.fill_rect(Rect2i(47, 11, 1, 5), hair_c)
	# Large anime emerald eyes at y=5..6 (front 8..15, 8..15 => y=13..14) + blush
	for ex in [9, 14]:
		img.set_pixel(ex, 13, Color.WHITE)
		img.set_pixel(ex, 14, Color.WHITE)
	for ix in [10, 13]:
		img.set_pixel(ix, 13, Color.html("#2E7D6B"))
		img.set_pixel(ix, 14, Color.html("#68D4B4"))
	img.set_pixel(8, 14, Color.html("#F7A49E"))
	img.set_pixel(15, 14, Color.html("#F7A49E"))

	# Torso Base: white inner blouse + twin-tail hair strands painted down torso back edges!
	_fill_mc_box(img, 16, 16, 8, 12, 4, shirt_c)
	var tb := McImporter._mc_face_rect(16, 16, 8, 12, 4, 1)
	for ty in range(8):
		img.fill_rect(Rect2i(tb.position.x, tb.position.y + ty, 2, 1), hair_c)
		img.fill_rect(Rect2i(tb.position.x + 6, tb.position.y + ty, 2, 1), hair_c)
	# Jacket 2nd layer (16, 32): dark charcoal open jacket with lighter charcoal lapels
	var jf := McImporter._mc_face_rect(16, 32, 8, 12, 4, 0)
	img.fill_rect(Rect2i(jf.position.x, jf.position.y, 3, 12), jacket_dark)
	img.fill_rect(Rect2i(jf.position.x + 5, jf.position.y, 3, 12), jacket_dark)
	img.fill_rect(Rect2i(jf.position.x + 2, jf.position.y + 1, 1, 9), jacket_lapel)
	img.fill_rect(Rect2i(jf.position.x + 5, jf.position.y + 1, 1, 9), jacket_lapel)

	# Slim 3px arms (w=3 -> column x=47 & x=54..55 left transparent!): full coral long sleeves + bare hands at y=10..11
	for a_pair in [[40, 16, 40, 32], [32, 48, 48, 48]]:
		_fill_mc_box(img, a_pair[0], a_pair[1], 3, 12, 4, sleeve_c)
		for s in [0, 1, 2, 3]:
			var ar := McImporter._mc_face_rect(a_pair[0], a_pair[1], 3, 12, 4, s)
			img.fill_rect(Rect2i(ar.position.x, ar.position.y + 10, ar.size.x, 2), skin_c)
		img.fill_rect(McImporter._mc_face_rect(a_pair[0], a_pair[1], 3, 12, 4, 5), skin_c)

	# Legs: top 3 rows skirt + Pants 2nd layer overskirt (y=0..4), mid rows y=4..7 bare knees, bottom y=8..11 boots!
	for l_pair in [[0, 16, 0, 32], [16, 48, 0, 48]]:
		_fill_mc_box(img, l_pair[0], l_pair[1], 4, 12, 4, skin_c)
		for s in [0, 1, 2, 3]:
			var lr := McImporter._mc_face_rect(l_pair[0], l_pair[1], 4, 12, 4, s)
			img.fill_rect(Rect2i(lr.position.x, lr.position.y, 4, 3), skirt_c)
			img.fill_rect(Rect2i(lr.position.x, lr.position.y + 8, 4, 4), boot_c)
			var pr := McImporter._mc_face_rect(l_pair[2], l_pair[3], 4, 12, 4, s)
			img.fill_rect(Rect2i(pr.position.x, pr.position.y, 4, 4), skirt_c)
		img.fill_rect(McImporter._mc_face_rect(l_pair[0], l_pair[1], 4, 12, 4, 5), boot_c)
	return img


static func _make_legacy_64x32_opaque_matte_skin() -> Image:
	## Legacy 64x32 skin with opaque #000000 matte background in unused corners & asymmetric outer-right stripe on arm/leg.
	var full := _make_classic_steve_skin()
	var leg32 := Image.create(64, 32, false, Image.FORMAT_RGBA8)
	leg32.fill(Color(0.0, 0.0, 0.0, 1.0))
	for y in range(32):
		for x in range(64):
			var c := full.get_pixel(x, y)
			if c.a >= 0.5:
				leg32.set_pixel(x, y, c)
	# Paint a bright gold badge on Right Arm outer face (side=3 => x=40..43, y=20..23) to verify X-mirroring to Left Arm!
	leg32.fill_rect(Rect2i(40, 20, 4, 3), Color.html("#F5C542"))
	return leg32


static func _make_creeper_creature_skin() -> Image:
	## 64x64 Full-head non-humanoid creature skin (mottled 3-shade leaf-green head+body, iconic dark pixel face, zero hair).
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	img.fill(Color.TRANSPARENT)
	var green_hi := Color.html("#8AD46E")
	var green_mid := Color.html("#6CB359")
	var green_lo := Color.html("#3E7533")
	var dark_f := Color.html("#1E241E")
	_fill_mc_box(img, 0, 0, 8, 8, 8, green_mid)
	_fill_mc_box(img, 16, 16, 8, 12, 4, green_mid)
	_fill_mc_box(img, 40, 16, 4, 12, 4, green_mid)
	_fill_mc_box(img, 32, 48, 4, 12, 4, green_mid)
	_fill_mc_box(img, 0, 16, 4, 12, 4, green_mid)
	_fill_mc_box(img, 16, 48, 4, 12, 4, green_mid)
	# Mottled Creeper pixel noise across head, torso, arms & legs
	for y in range(64):
		for x in range(64):
			if img.get_pixel(x, y).a < 0.5:
				continue
			var h_noise := ((x * 73 + y * 37) % 11)
			if h_noise <= 2:
				img.set_pixel(x, y, green_hi)
			elif h_noise >= 8:
				img.set_pixel(x, y, green_lo)
	# Iconic creature eyes & mouth on front (8..15, 8..15)
	img.fill_rect(Rect2i(8, 8, 8, 8), green_mid)
	img.set_pixel(8, 8, green_hi)
	img.set_pixel(15, 9, green_lo)
	img.fill_rect(Rect2i(9, 10, 2, 2), dark_f)
	img.fill_rect(Rect2i(13, 10, 2, 2), dark_f)
	img.fill_rect(Rect2i(11, 12, 2, 3), dark_f)
	img.set_pixel(10, 14, dark_f)
	img.set_pixel(13, 14, dark_f)
	return img


static func _make_shaded_streetwear_skin() -> Image:
	## 64x64 Slim skin with multi-tone ombre/highlighted hair, 2nd-layer gamer headphones,
	## shaded navy-violet hoodie (with folded back hood & white outer-sleeve stripe), skirt + bare knees + white knee-high socks!
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	img.fill(Color.TRANSPARENT)
	var skin_c := Color.html("#FFE4CF")
	var hair_crown := Color.html("#52488C")
	var hair_hi := Color.html("#9E94E6")
	var hair_tip := Color.html("#E69AC8")
	var hp_c := Color.html("#E56B6F")
	var hoodie_a := Color.html("#3A4F8A")
	var hoodie_b := Color.html("#273663")
	var stripe_c := Color.html("#FAF4E6")
	var skirt_c := Color.html("#343952")
	var sock_c := Color.html("#FAF4E6")
	var shoe_c := Color.html("#4A3034")

	_fill_mc_box(img, 0, 0, 8, 8, 8, skin_c)
	img.fill_rect(McImporter._mc_face_rect(0, 0, 8, 8, 8, 4), hair_crown)
	var hb := McImporter._mc_face_rect(0, 0, 8, 8, 8, 1)
	img.fill_rect(hb, hair_crown)
	img.fill_rect(Rect2i(hb.position.x, hb.position.y + 2, 8, 2), hair_hi)
	img.fill_rect(Rect2i(hb.position.x, hb.position.y + 6, 8, 2), hair_tip)
	img.fill_rect(Rect2i(0, 8, 8, 5), hair_crown)
	img.fill_rect(Rect2i(16, 8, 8, 5), hair_crown)
	img.fill_rect(Rect2i(8, 8, 8, 2), hair_crown)
	# Anime violet eyes at y=4..5 + blush
	for ex in [9, 14]:
		img.set_pixel(ex, 12, Color.WHITE)
		img.set_pixel(ex, 13, Color.WHITE)
	for ix in [10, 13]:
		img.set_pixel(ix, 12, Color.html("#5B4E9E"))
		img.set_pixel(ix, 13, Color.html("#9E8CE8"))
	# 2nd-layer Headphones on Hat Right (32..39, 8..15) & Hat Left (48..55, 8..15) + narrow top band
	img.fill_rect(Rect2i(34, 11, 4, 4), hp_c)
	img.fill_rect(Rect2i(50, 11, 4, 4), hp_c)
	img.fill_rect(Rect2i(40, 3, 8, 2), hp_c)

	# Shaded hoodie torso + long ombre hair tips on upper back + folded hood on 2nd-layer Jacket Back
	_fill_mc_box(img, 16, 16, 8, 12, 4, hoodie_a)
	var tf := McImporter._mc_face_rect(16, 16, 8, 12, 4, 0)
	img.fill_rect(Rect2i(tf.position.x + 1, tf.position.y + 7, 6, 4), hoodie_b) # Kangaroo pocket shadow
	img.fill_rect(Rect2i(tf.position.x + 2, tf.position.y + 2, 1, 4), stripe_c) # Hoodie drawstrings
	img.fill_rect(Rect2i(tf.position.x + 5, tf.position.y + 2, 1, 4), stripe_c)
	var tb := McImporter._mc_face_rect(16, 16, 8, 12, 4, 1)
	img.fill_rect(Rect2i(tb.position.x + 1, tb.position.y, 6, 5), hair_tip)
	var jb := McImporter._mc_face_rect(16, 32, 8, 12, 4, 1)
	img.fill_rect(Rect2i(jb.position.x + 1, jb.position.y, 6, 3), hoodie_b) # Folded back hood!

	# Slim 3px arms with white athletic stripe ONLY on Outer arm faces (side=3 right, side=2 left)!
	for a_pair in [[40, 16, 3], [32, 48, 2]]:
		_fill_mc_box(img, int(a_pair[0]), int(a_pair[1]), 3, 12, 4, hoodie_a)
		var out_r := McImporter._mc_face_rect(int(a_pair[0]), int(a_pair[1]), 3, 12, 4, int(a_pair[2]))
		img.fill_rect(Rect2i(out_r.position.x + 1, out_r.position.y + 1, 2, 8), stripe_c)
		for s in [0, 1, 2, 3]:
			var ar := McImporter._mc_face_rect(int(a_pair[0]), int(a_pair[1]), 3, 12, 4, s)
			img.fill_rect(Rect2i(ar.position.x, ar.position.y + 10, ar.size.x, 2), skin_c)
		img.fill_rect(McImporter._mc_face_rect(int(a_pair[0]), int(a_pair[1]), 3, 12, 4, 5), skin_c)

	# Legs: y=0..2 mini-skirt, y=3..4 bare knees, y=5..9 white knee-high stockings, y=10..11 dark loafers!
	for l_pos in [Vector2i(0, 16), Vector2i(16, 48)]:
		_fill_mc_box(img, l_pos.x, l_pos.y, 4, 12, 4, skin_c)
		for s in [0, 1, 2, 3]:
			var lr := McImporter._mc_face_rect(l_pos.x, l_pos.y, 4, 12, 4, s)
			img.fill_rect(Rect2i(lr.position.x, lr.position.y, 4, 3), skirt_c)
			img.fill_rect(Rect2i(lr.position.x, lr.position.y + 5, 4, 5), sock_c)
			img.fill_rect(Rect2i(lr.position.x, lr.position.y + 10, 4, 2), shoe_c)
		img.fill_rect(McImporter._mc_face_rect(l_pos.x, l_pos.y, 4, 12, 4, 5), shoe_c)
	return img


static func _make_masked_glasses_backpack_skin() -> Image:
	## 64x64 Classic skin with dark surgical face mask wrapping onto head sides, distinct eyebrows,
	## 2nd-layer dark sunglasses over blinking eyes, and 2nd-layer leather backpack on Jacket Back!
	var img := _make_classic_steve_skin()
	var mask_c := Color.html("#262830")
	var brow_c := Color.html("#3A2418")
	var glass_c := Color.html("#1F222B")
	var pack_c := Color.html("#B8733E")
	var buckle_c := Color.html("#F2D16B")
	# 1-row forehead skin at y=1 (row 9) so distinct eyebrows at y=2 (row 10) sit cleanly below hairline above eyes at y=4 (row 12)
	img.fill_rect(Rect2i(8, 9, 8, 1), Color.html("#E5B492"))
	img.fill_rect(Rect2i(9, 10, 2, 1), brow_c)
	img.fill_rect(Rect2i(13, 10, 2, 1), brow_c)
	# Dark surgical mask covering lower face fy=5..7 (rows 13..15) + chin bottom + head left/right lower straps!
	img.fill_rect(Rect2i(9, 13, 6, 3), mask_c)
	img.fill_rect(McImporter._mc_face_rect(0, 0, 8, 8, 8, 5), mask_c)
	img.fill_rect(Rect2i(2, 13, 5, 2), mask_c)
	img.fill_rect(Rect2i(17, 13, 5, 2), mask_c)
	# 2nd-layer Sunglasses on Hat Front (40..47, 8..15) across y=3..4 (rows 11..12)
	img.fill_rect(Rect2i(41, 11, 2, 2), glass_c)
	img.fill_rect(Rect2i(45, 11, 2, 2), glass_c)
	img.fill_rect(Rect2i(43, 11, 2, 1), glass_c)
	# 2nd-layer Backpack on Jacket Back (side=1 of 16,32 => 32..39, 36..47)
	var jb := McImporter._mc_face_rect(16, 32, 8, 12, 4, 1)
	img.fill_rect(Rect2i(jb.position.x + 1, jb.position.y + 2, 6, 7), pack_c)
	img.set_pixel(jb.position.x + 2, jb.position.y + 5, buckle_c)
	img.set_pixel(jb.position.x + 5, jb.position.y + 5, buckle_c)
	return img


static func _count_pure_black(img: Image) -> int:
	var n := 0
	for y in range(img.get_height()):
		for x in range(img.get_width()):
			var c := img.get_pixel(x, y)
			if c.a > 0.5 and c.r8 == 0 and c.g8 == 0 and c.b8 == 0:
				n += 1
	return n


func _run() -> void:
	var steve := _make_classic_steve_skin()
	var anime := _make_slim_anime_jacket_skin()
	var leg32 := _make_legacy_64x32_opaque_matte_skin()
	var creeper := _make_creeper_creature_skin()
	var hd128 := steve.duplicate() as Image
	hd128.resize(128, 128, Image.INTERPOLATE_NEAREST)

	# 1. Detection & Security Guards
	check(McImporter.is_minecraft_skin(steve), "64x64 Classic MC skin recognized")
	check(McImporter.is_minecraft_skin(anime), "64x64 Slim MC skin recognized")
	check(McImporter.is_minecraft_skin(leg32), "64x32 Legacy opaque-matte MC skin recognized")
	check(McImporter.is_minecraft_skin(creeper), "64x64 Creature MC skin recognized")
	check(McImporter.is_minecraft_skin(hd128), "128x128 HD MC skin recognized")

	var mv_book := PaintBook.new()
	check(not McImporter.is_minecraft_skin(mv_book.export_layer("skin")), "MaiValley exported 64x64 skin layer not hijacked")
	check(not McImporter.is_minecraft_skin(mv_book.export_layer("top")), "MaiValley exported 64x32 top layer not hijacked")
	check(not McImporter.is_minecraft_skin(mv_book.images["skin"] as Image), "MaiValley unwatermarked 64x64 bare skin not hijacked")
	check(not McImporter.is_minecraft_skin(mv_book.images["top"] as Image), "MaiValley unwatermarked 64x32 top texture not hijacked")
	check(not McImporter.is_minecraft_skin(Atlas.build_clover_preset_skin()), "Clover 64x64 reference atlas not hijacked")

	var bomb_ihdr := PackedByteArray([
		137, 80, 78, 71, 13, 10, 26, 10,
		0, 0, 0, 13, 73, 72, 68, 82,
		0, 0, 64, 0, 0, 0, 64, 0,
		8, 6, 0, 0, 0, 0, 0, 0, 0
	])
	check(McImporter.decode_png_buffer_safe(bomb_ihdr) == null, "16384x16384 PNG bomb rejected before decode")

	# 2. Classic 64x64 vs Slim 64x64 vs Legacy 64x32 vs Creature Head Mapping
	var b_steve := PaintBook.new()
	var res_steve := McImporter.apply_mc_skin_to_book_and_styles(b_steve, steve, true)
	check(
		bool(res_steve.get("ok", false))
		and not bool(res_steve.get("is_slim", true))
		and String((res_steve["garment_by_slot"] as Dictionary).get("outfit", "")) == "base_daily"
		and String((res_steve["garment_by_slot"] as Dictionary).get("bottom", "")) == "pants_long",
		"Classic Steve selects short-sleeve base_daily + pants_long",
		res_steve
	)
	var face_steve: Image = b_steve.images["face"] as Image
	check(
		face_steve.get_region(Rect2i(0, 0, 16, 16)).get_data() != face_steve.get_region(Rect2i(16, 0, 16, 16)).get_data(),
		"Imported MC face synthesizes distinct open vs closed blink frames"
	)
	var steve_lash_c := face_steve.get_pixel(16 + 4, 8)
	check(
		steve_lash_c.a > 0.5 and steve_lash_c.b <= steve_lash_c.r + 0.08,
		"Closed eyelash color uses natural warm lid tone rather than bright blue iris pigment",
		steve_lash_c
	)

	var b_anime := PaintBook.new()
	var res_anime := McImporter.apply_mc_skin_to_book_and_styles(b_anime, anime, true)
	check(
		bool(res_anime.get("ok", false))
		and bool(res_anime.get("is_slim", false))
		and int(b_anime.settings["rear"]) == 6
		and int(b_anime.settings["locks"]) == 1
		and String((res_anime["garment_by_slot"] as Dictionary).get("outfit", "")) == "coat_post"
		and String((res_anime["garment_by_slot"] as Dictionary).get("bottom", "")) == "skirt_pleated"
		and String((res_anime["garment_by_slot"] as Dictionary).get("shoes", "")) == "shoes_boots",
		"Slim anime skin detects 3px arms, long twin-tails, 2nd-layer jacket, pleated skirt & tall boots",
		[res_anime, b_anime.settings]
	)
	# Verify p32 outfit UV separation: coral sleeves (x=0..7, 24..31) do NOT bleed onto white/dark jacket torso!
	var anime_top_im: Image = b_anime.images["top"] as Image
	var torso_front_r := Patterns.rect("top", "衣身", 0)
	var r_slv_r := Patterns.rect("top", "右袖", 0)
	var chest_center_c := anime_top_im.get_pixel(torso_front_r.position.x + 6, torso_front_r.position.y + 5)
	var chest_edge_c := anime_top_im.get_pixel(torso_front_r.position.x + 1, torso_front_r.position.y + 5)
	var sleeve_c_out := anime_top_im.get_pixel(r_slv_r.position.x + 1, r_slv_r.position.y + 1)
	check(
		sleeve_c_out.r > sleeve_c_out.b + 0.15 and chest_edge_c.get_luminance() < 0.35 and chest_center_c.get_luminance() > 0.65,
		"p32 top UV keeps coral sleeves, dark jacket flanks & white inner blouse cleanly separated"
	)

	# Legacy 64x32 opaque matte + Right->Left cuboid X-mirroring
	var norm32 := McImporter.normalize_mc_skin(leg32)
	var norm32_im: Image = norm32["img"] as Image
	# Right Arm outer face (side=3 => 40..43, 20..22) had gold #F5C542 -> Left Arm outer face is side=2 of (32,48,4,12,4) => (40..43, 52..54)!
	check(
		bool(norm32.get("was_legacy", false))
		and norm32_im.get_pixel(40, 8).a < 0.05
		and norm32_im.get_pixel(41, 53).r > 0.85 and norm32_im.get_pixel(41, 53).g > 0.70,
		"Legacy 64x32 clears solid matte hat box and mirrors outer-right arm badge to outer-left arm face"
	)

	# Creature full-head preservation + zero pure black across all poses
	var b_creep := PaintBook.new()
	var res_creep := McImporter.apply_mc_skin_to_book_and_styles(b_creep, creeper, true)
	check(
		bool(res_creep.get("is_full_head_skin", false))
		and int(b_creep.settings["bangs"]) == (Patterns.OPTIONS["bangs"] as Array).size() - 1
		and int(b_creep.settings["rear"]) == (Patterns.OPTIONS["rear"] as Array).size() - 1,
		"Creature MC skin disables 3D hair and preserves full 6-face head pixel art"
	)
	var creep_px_hex := String(((res_creep["ugc_by_slot"] as Dictionary)["outfit"]["ugc"] as Dictionary)["px"])
	var creep_unique := {}
	for ci_ch in range(creep_px_hex.length()):
		creep_unique[creep_px_hex.substr(ci_ch, 1)] = true
	check(
		creep_unique.size() >= 2,
		"Bayer 2x2 dithering + within-cluster shade relief preserves mottled Creeper pixel camouflage instead of flat fill",
		creep_unique.keys()
	)

	# 2b. Shaded Streetwear Skin (ombre hair overlay, headphones, hoodie, outer-arm stripe, skirt + knee-high socks)
	var street := _make_shaded_streetwear_skin()
	var b_street := PaintBook.new()
	var res_street := McImporter.apply_mc_skin_to_book_and_styles(b_street, street, true)
	var street_g := res_street.get("garment_by_slot", {}) as Dictionary
	var street_slv_out := (b_street.images["top"] as Image).get_pixelv(Patterns.rect("top", "右袖", 3).position + Vector2i(1, 0))
	var street_slv_fr := (b_street.images["top"] as Image).get_pixelv(Patterns.rect("top", "右袖", 0).position + Vector2i(1, 0))
	check(
		String(street_g.get("outfit", "")) == "hoodie_casual"
		and String(street_g.get("bottom", "")) == "skirt_pleated"
		and String(street_g.get("shoes", "")) == "shoes_knee_socks"
		and String(street_g.get("hat", "")) == "hat_headphones"
		and not (b_street.overlays["hair"] as Image).is_invisible()
		and street_slv_out.get_luminance() > street_slv_fr.get_luminance() + 0.20,
		"Shaded streetwear skin detects ombre hair overlay, headphones, hoodie, outer-sleeve stripe & knee-high socks",
		[street_g, street_slv_out, street_slv_fr]
	)

	# 2c. Masked + 2nd-Layer Sunglasses + Eyebrows + Backpack Skin
	var masked := _make_masked_glasses_backpack_skin()
	var b_masked := PaintBook.new()
	var res_masked := McImporter.apply_mc_skin_to_book_and_styles(b_masked, masked, true)
	var masked_g := res_masked.get("garment_by_slot", {}) as Dictionary
	var masked_face := b_masked.images["face"] as Image
	var masked_head_side := (b_masked.images["skin"] as Image).get_pixelv(Patterns.rect("skin", "头部", 3).position + Vector2i(6, 10))
	check(
		b_masked.tone.r > 0.72
		and String(masked_g.get("glasses", "")) == "glasses_sunglasses"
		and String(masked_g.get("back", "")) == "back_backpack"
		and masked_face.get_pixel(16 + 2, 4).a > 0.5
		and masked_head_side.get_luminance() < 0.30,
		"Masked sunglasses backpack skin preserves peach skin tone, blinking eyes under 3D sunglasses, static brows, 3D side mask & 3D backpack",
		[b_masked.tone, masked_g, masked_head_side]
	)

	for b_chk in [b_steve, b_anime, b_creep, b_street, b_masked]:
		for pose_i in [0, 1, 2, 3, 6]:
			var pim := Baker.render_book_pose(b_chk, pose_i, pose_i == 0)
			check(_count_pure_black(pim) == 0, "Zero pure-black (#000000) pixels on baked pose %d" % pose_i)

	# 3. Full IsleKernel E2E: Onboarding Studio MC Import + Undo/Redo -> Check-in -> IsleDesigns & IsleCloset.worn_design!
	path = OS.get_user_data_dir().path_join("mc_skin_import_%d" % Time.get_ticks_usec())
	_open()

	k._on_studio_open_requested("onboarding")
	var studio = k.ui_root.character_studio
	var orig_top_idx := int(studio.book.settings["top"])
	var anime_png := anime.save_png_to_buffer()
	check(studio.import_png_buffer(anime_png) == "mc_skin", "Onboarding Studio imports Slim Anime MC skin PNG buffer")
	check(Closet.permits_studio_outfit(studio.recipe, Closet.starter_access()), "MC-imported recipe uses 100% owned starter garments valid for Day-1 check-in")
	check((studio.recipe.get("styles", {}) as Dictionary).has("coat_post"), "MC-imported Studio recipe carries ugc pattern on coat_post")

	# Undo & Redo atomic restoration of both PaintBook & recipe.styles["ugc"]
	studio._history(false)
	check(int(studio.book.settings["top"]) == orig_top_idx and (studio.recipe.get("styles", {}) as Dictionary).is_empty(), "Studio Undo cleanly reverts MC skin & clears ugc styles")
	studio._history(true)
	check((studio.recipe.get("styles", {}) as Dictionary).has("coat_post"), "Studio Redo cleanly restores MC skin & ugc styles")

	studio.name_input.text = "小樱MC"
	studio._on_apply(false)

	# Also drop Steve MC skin directly onto Onboarding Step 1 (Partner) helper!
	k.ui_root.onboarding_ui.step = 1
	check(k.ui_root.onboarding_ui.import_mc_skin_for_checkin_step(steve, true), "Onboarding Step 1 direct MC skin import for Partner succeeds")

	k._on_checkin_completed("小樱MC", "clover", "north", 0)
	k.ui_root.dialogue.close_dialogue()
	check(k.onboarding.phase != "checkin", "Check-in completes cleanly with MC-imported Hero & Partner")
	check(
		not k.designs.get_slot_by_id("des_preset_0").is_empty()
		and k.designs.count_by_kind("p32") >= 4
		and not String(k.closet.worn_design.get("outfit", "")).is_empty()
		and not String(k.closet.worn_design.get("bottom", "")).is_empty()
		and not String(k.closet.worn_design.get("shoes", "")).is_empty(),
		"Check-in preserves 4 built-in presets, promotes Hero+Partner MC clothes into IsleDesigns, and equips Hero worn_design",
		[k.designs.slots.size(), k.closet.worn_design]
	)
	check(not IsleKernel._recipe_has_any_ugc_styles(k.onboarding.player_recipe), "Promoted ugc styles stripped from persisted onboarding.player_recipe")
	check(k._validate_cross_module_consistency() == "", "Cross-module save consistency clean after MC check-in")

	# Clearing decal in closet must NOT leave ghosted voxel.overlays behind!
	var saved_out_did := String(k.closet.worn_design.get("outfit", ""))
	var tex_with_decal := (k.player_actor.voxel_book.images["top"] as Image).get_data()
	k.closet.set_worn_design("", "", "outfit")
	k._refresh_player_closet_appearance()
	var tex_cleared := (k.player_actor.voxel_book.images["top"] as Image).get_data()
	check(tex_with_decal != tex_cleared, "Clearing worn_design in closet removes MC top pattern with zero voxel.overlays ghosting")
	k.closet.set_worn_design(saved_out_did, "coat_post", "outfit")
	k._refresh_player_closet_appearance()
	check((k.player_actor.voxel_book.images["top"] as Image).get_data() == tex_with_decal, "Re-applying MC pattern from IsleDesigns reproduces exact 3D garment texture")

	# Harbor <= 24 KB appearance blob budget check
	var harbor_blob_bytes := JSON.stringify(k.player_actor.voxel_book.to_voxel_dict(false)).to_utf8_buffer().size()
	check(harbor_blob_bytes > 100 and harbor_blob_bytes <= 24576, "Harbor VoxelPaintBook blob (%d B) fits comfortably inside 24 KB limit" % harbor_blob_bytes)

	# Save & cold reload parity
	var pre_reload_top := (k.player_actor.voxel_book.images["top"] as Image).get_data()
	var pre_reload_wd := k.closet.worn_design.duplicate(true)
	k.queue_free()
	await process_frame
	_open()
	check(
		k.closet.worn_design == pre_reload_wd
		and (k.player_actor.voxel_book.images["top"] as Image).get_data() == pre_reload_top,
		"Cold save reload preserves exact MC worn_design and 3D garment pixels"
	)

	# 4. Vanity mid-game MC skin import + deduplication
	k._on_studio_open_requested("vanity")
	var v_studio = k.ui_root.character_studio
	var steve_png := steve.save_png_to_buffer()
	check(v_studio.import_png_buffer(steve_png) == "mc_skin", "Vanity Studio accepts full MC skin PNG")
	v_studio._on_apply(false)
	var slots_after_first := k.designs.slots.size()
	check(k.closet.equipped.get("outfit", "") == "base_daily" and not String(k.closet.worn_design.get("outfit", "")).is_empty(), "Vanity MC import updates Hero to Steve's tee + IsleDesigns pattern")

	k._on_studio_open_requested("vanity")
	k.ui_root.character_studio.import_png_buffer(steve_png)
	k.ui_root.character_studio._on_apply(false)
	check(k.designs.slots.size() == slots_after_first, "Re-importing identical MC skin deduplicates IsleDesigns slots (0 bloat)")

	# 5. IsleDesignModal per-slot extraction, preset non-clobber protection & multi-resolution layout audit (incl. 440x276!)
	var dm := DesignModalScript.new()
	root.add_child(dm)
	dm.set_anchors_preset(Control.PRESET_TOP_LEFT)
	dm.setup(k.designs, k.closet)
	dm.open_modal(k._get_player_base_recipe())
	check(dm._selected_design_id == "des_preset_0", "IsleDesignModal opens on preset 0 initially")
	check(dm.import_mc_skin_buffer(anime_png) and dm._selected_design_id.is_empty(), "IsleDesignModal MC import auto-advances to empty slot instead of overwriting built-in preset 0")
	for ci in range(dm.SLOT_TABS.size()):
		dm._select_category_tab(ci)
		check(dm.import_mc_skin_buffer(anime_png), "IsleDesignModal extracts MC pattern for tab %s" % String(dm.SLOT_TABS[ci]["slot"]))
	for vp_sz in [Vector2(440, 276), Vector2(540, 360), Vector2(660, 414), Vector2(1320, 828)]:
		dm.size = vp_sz
		var aud := dm.get_layout_audit()
		check(
			int(aud.get("overflow", 1)) == 0
			and int(aud.get("internal_overlaps", 1)) == 0
			and dm._tool_rects.size() == 10
			and dm._import_mc_rect.has_area(),
			"IsleDesignModal zero overflow/overlap with import_mc keycap at %s" % str(vp_sz),
			aud
		)
	dm.queue_free()

	# 6. Home Wardrobe (IsleTailorModal) Clothing-Only MC Skin Import (preserves Hero's face/skin/hair!)
	var face_before_wardrobe := (k.player_actor.voxel_book.images["face"] as Image).get_data()
	var hair_rear_before := int(k.player_actor.voxel_book.settings["rear"])
	k.open_home_wardrobe()
	var tm = k.ui_root.tailor_modal
	check(tm.import_mc_outfit_buffer(street.save_png_to_buffer()), "Home Wardrobe imports MC outfit + decals without touching face/hair")
	tm._decal_popup_open = true
	for vp_sz2 in [Vector2(440, 276), Vector2(540, 360), Vector2(660, 414), Vector2(1320, 828)]:
		tm.size = vp_sz2
		var t_aud: Dictionary = tm.get_layout_audit()
		check(
			int(t_aud.get("overflow", 1)) == 0
			and int(t_aud.get("internal_overlaps", 1)) == 0
			and tm._decal_mc_import_rect.has_area(),
			"Home Wardrobe decal popup with import_mc keycap has zero overflow/overlap at %s" % str(vp_sz2),
			t_aud
		)
	tm._decal_popup_open = false
	var wd_apply: Dictionary = {}
	for dsk_w in Closet.DESIGNABLE_SLOTS:
		wd_apply[dsk_w] = String(tm._draft_design.get(dsk_w, ""))
	k._on_wardrobe_apply(tm._draft_eq.duplicate(true), tm._draft_var.duplicate(true), wd_apply)
	tm.close_modal()
	check(
		String(k.closet.equipped.get("outfit", "")) == "hoodie_casual"
		and String(k.closet.equipped.get("shoes", "")) == "shoes_knee_socks"
		and String(k.closet.equipped.get("hat", "")) == "hat_headphones"
		and (k.player_actor.voxel_book.images["face"] as Image).get_data() == face_before_wardrobe
		and int(k.player_actor.voxel_book.settings["rear"]) == hair_rear_before,
		"Applying MC outfit in Home Wardrobe equips hoodie, knee socks & headphones while preserving Hero's face & hair",
		k.closet.equipped
	)

	k.queue_free()
	await process_frame
	print("[SUMMARY] mc skin import passed=%d failed=%d" % [passed, failed])
	quit(1 if failed else 0)
