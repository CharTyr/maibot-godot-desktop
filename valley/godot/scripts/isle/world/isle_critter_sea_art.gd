extends RefCounted
class_name IsleCritterSeaArt
## Refined Procedural Pixel-Art Sea Creature Renderer (all 32 Isle diving creatures).
## EVERY species has its own biologically accurate silhouette, textures, and natural canvas tier:
##   - Giant species (Spider Crab, Red King Crab, Gigantic Clam) use 44px high-detail canvases
##   - Large species (Snow Crab, Spiny Lobster, Giant Isopod, Horseshoe Crab, Octopus) use 36..40px
##   - Standard species use crisp 32px canvases.

const Px = preload("res://scripts/isle/world/isle_critter_pixel_canvas.gd")


static func preferred_canvas_px(_sea_id: String, _sdef: Dictionary = {}) -> int:
	# Non-fish sea creatures render as 3D models (IsleCritterSea3D); 2D silhouette fallback stays 32x32.
	return 32


static func _draw_wakame_kelp(c: Px, main_r: Dictionary, acc_r: Dictionary) -> void:
	## Graceful swaying ruffled emerald Wakame seaweed fronds with crisp central midrib!
	# Back ruffled frond swaying left
	c.fill_poly([
		Vector2(14.0, 27.6), Vector2(10.0, 23.0), Vector2(7.0, 20.0), Vector2(9.2, 16.6),
		Vector2(6.2, 13.0), Vector2(9.6, 9.6), Vector2(11.6, 5.4), Vector2(14.8, 8.8),
		Vector2(13.4, 13.6), Vector2(16.0, 17.6), Vector2(15.2, 24.4)
	], 1, main_r, {"smooth": 1})
	# Main lush front ruffled frond swaying right
	c.fill_poly([
		Vector2(15.8, 28.0), Vector2(14.6, 22.0), Vector2(16.6, 17.6), Vector2(15.2, 12.6),
		Vector2(18.0, 7.6), Vector2(21.4, 4.6), Vector2(23.8, 8.4), Vector2(21.6, 12.2),
		Vector2(25.2, 15.6), Vector2(21.8, 19.6), Vector2(23.8, 23.0), Vector2(18.8, 27.4)
	], 3, acc_r, {"smooth": 1})
	# Midrib veins
	c.draw_polyline([Vector2(13.8, 27.0), Vector2(11.4, 17.4), Vector2(11.6, 7.6)], 0.55, 0.35, 2, main_r, {"flat_tone": 0})
	c.draw_polyline([Vector2(16.8, 27.4), Vector2(19.0, 17.2), Vector2(21.2, 6.8)], 0.60, 0.35, 4, main_r, {"flat_tone": 1})


static func _draw_sea_grapes(c: Px, main_r: Dictionary, acc_r: Dictionary) -> void:
	## Lush glistening green caviar Sea Grapes: 3 branching sprigs of tiny glossy emerald spheres!
	var stem_r := Px.make_ramp_hex("#3C7242")
	var sprigs := [
		[Vector2(15.4, 27.6), Vector2(10.6, 20.6), Vector2(8.8, 10.6)],
		[Vector2(16.0, 27.6), Vector2(16.0, 17.0), Vector2(16.2, 6.8)],
		[Vector2(16.6, 27.6), Vector2(21.6, 20.4), Vector2(23.4, 11.4)],
	]
	for sp in sprigs:
		c.draw_polyline(sp, 0.75, 0.45, 1, stem_r, {})
	# Dense glistening caviar grape clusters along each sprig!
	var clusters := [
		[Vector2(8.8, 10.2), Vector2(10.6, 19.8), 6],
		[Vector2(16.2, 6.8), Vector2(16.0, 18.6), 7],
		[Vector2(23.4, 11.0), Vector2(21.4, 19.8), 6],
	]
	for cl in clusters:
		var p_top: Vector2 = cl[0] as Vector2
		var p_bot: Vector2 = cl[1] as Vector2
		var cnt: int = int(cl[2])
		for bi in range(cnt):
			var u := float(bi) / float(cnt - 1)
			var ctr := p_top.lerp(p_bot, u)
			var off := -1.8 if bi % 2 == 0 else 1.8
			c.fill_ellipse_rot(ctr.x + off, ctr.y, 1.95, 1.95, 0.0, 3 + (bi % 2), acc_r if bi % 2 == 0 else main_r, {"gloss": true})
			c.put_px_if_part(ctr.x + off - 0.6, ctr.y - 0.6, Color("#EEFFD8"), 3 + (bi % 2))
		c.fill_ellipse_rot(p_top.x, p_top.y - 0.6, 1.9, 1.9, 0.0, 4, acc_r, {"gloss": true})


static func _draw_sea_anemone(c: Px, main_r: Dictionary, acc_r: Dictionary) -> void:
	## Adorable squishy coral-rose Sea Anemone: plump ribbed fleshy column topped with a blooming crown of soft waving cream-tipped tentacles!
	var col_r := Px.make_ramp_hex("#CC5C6C")
	var tip_r := Px.make_ramp_hex("#FFF2EC", true)
	# Plump basal anemone column
	c.fill_poly([
		Vector2(9.0, 26.8), Vector2(9.6, 18.4), Vector2(16.0, 17.2),
		Vector2(22.4, 18.4), Vector2(23.0, 26.8), Vector2(16.0, 28.0)
	], 2, col_r, {"smooth": 1, "ribs": "v"})
	# Back ring of swaying anemone tentacles
	var back_tips := [
		Vector2(6.6, 11.6), Vector2(10.2, 7.6), Vector2(14.4, 6.2),
		Vector2(18.6, 6.4), Vector2(22.6, 8.0), Vector2(25.8, 12.0),
	]
	for ti in range(back_tips.size()):
		var tip: Vector2 = back_tips[ti] as Vector2
		var base := Vector2(lerpf(11.0, 21.0, float(ti) / 5.0), 17.8)
		var mid := base.lerp(tip, 0.52) + Vector2(-0.8 if ti < 3 else 0.8, -1.0)
		c.draw_polyline([base, mid, tip], 1.45, 0.95, 3, main_r, {})
		c.fill_ellipse_rot(tip.x, tip.y, 1.05, 1.05, 0.0, 4, tip_r, {"gloss": true})
	# Oral disc center + front ring of lush tentacles
	c.fill_ellipse_rot(16.0, 17.4, 6.2, 2.6, 0.0, 4, col_r, {})
	var front_tips := [
		Vector2(5.6, 15.8), Vector2(9.4, 12.0), Vector2(13.6, 10.6),
		Vector2(18.4, 10.6), Vector2(22.6, 12.2), Vector2(26.4, 16.0),
	]
	for ti in range(front_tips.size()):
		var tip: Vector2 = front_tips[ti] as Vector2
		var base := Vector2(lerpf(11.2, 20.8, float(ti) / 5.0), 18.6)
		var mid := base.lerp(tip, 0.50) + Vector2(-0.9 if ti < 3 else 0.9, -1.2)
		c.draw_polyline([base, mid, tip], 1.35, 0.90, 5, main_r, {})
		c.fill_ellipse_rot(tip.x, tip.y, 1.0, 1.0, 0.0, 6, tip_r, {"gloss": true})


static func _draw_starfish(c: Px, main_r: Dictionary, acc_r: Dictionary) -> void:
	## Plump 5-armed Starfish in gentle 3/4 tilt with sculpted tapered arms & cream bead ridges!
	var pts: Array = []
	for i in range(10):
		var ang := -PI * 0.5 + float(i) * TAU / 10.0 + 0.08
		var r := 12.4 if i % 2 == 0 else 4.9
		pts.append(Vector2(16.0 + cos(ang) * r, 16.8 + sin(ang) * r * 0.94))
	c.fill_poly(pts, 3, main_r, {"smooth": 1})
	# Center pentagon + cream ridge beads along all 5 arms!
	c.fill_ellipse_rot(16.0, 16.8, 2.4, 2.2, 0.0, 4, acc_r, {"gloss": true})
	for arm in range(5):
		var ang := -PI * 0.5 + float(arm) * TAU / 5.0 + 0.08
		for step_v in [4.2, 7.2, 9.6]:
			var step: float = float(step_v)
			var px: float = 16.0 + cos(ang) * step
			var py: float = 16.8 + sin(ang) * step * 0.94
			c.put_px_if_part(px, py, acc_r["hi"] as Color, 3)


static func _draw_urchin(c: Px, is_pencil: bool, main_r: Dictionary, acc_r: Dictionary) -> void:
	## Purple Sea Urchin (fine radiating spines) vs Slate Pencil Urchin (thick banded crayon spines)!
	var spine_n := 10 if is_pencil else 16
	var r_out := 13.0 if is_pencil else 12.6
	var r_th0 := 1.45 if is_pencil else 0.75
	var r_th1 := 1.15 if is_pencil else 0.35
	for i in range(spine_n):
		var ang := float(i) * TAU / float(spine_n) + 0.15
		var p0 := Vector2(16.0 + cos(ang) * 4.5, 16.2 + sin(ang) * 4.5)
		var p1 := Vector2(16.0 + cos(ang) * r_out, 16.2 + sin(ang) * r_out)
		c.draw_limb(p0, p1, r_th0, r_th1, 1, main_r if is_pencil else acc_r, {})
		if is_pencil:
			# Iconic cream-white crayon bands on slate pencil spines!
			var pm := p0.lerp(p1, 0.56)
			c.paint_spot_masked(pm.x, pm.y, 1.35, 1.35, acc_r["hi"] as Color, 1)
			c.put_px_if_part(p1.x, p1.y, acc_r["hi"] as Color, 1)
	# Velvety spherical central urchin test dome
	c.fill_ellipse_rot(16.0, 16.2, 6.2 if is_pencil else 6.6, 5.8 if is_pencil else 6.2, 0.0, 3, main_r, {"gloss": true})
	# Short forward spines projecting toward camera
	for fi in range(5):
		var fa := float(fi) * TAU / 5.0 - 0.3
		c.paint_spot_masked(16.0 + cos(fa) * 3.0, 16.2 + sin(fa) * 2.8, 0.9, 0.9, acc_r["hi"] as Color, 3)


static func _draw_sand_dollar(c: Px, main_r: Dictionary, acc_r: Dictionary) -> void:
	## FIXED Live Sand Dollar: flat velvety taupe-sand circular disc with unmistakable 5-petal ivory flower star!
	var petal_r := Px.make_ramp_hex("#FAF2E0")
	c.fill_ellipse_rot(16.0, 16.4, 11.4, 10.6, 0.0, 3, main_r, {})
	# Subtle bevelled rim
	for a_i in range(24):
		var ang := float(a_i) * TAU / 24.0
		c.put_px_if_part(16.0 + cos(ang) * 9.8, 16.4 + sin(ang) * 9.0, main_r["lt"] as Color, 3)
	# Iconic 5-petal star flower etched cleanly in center!
	for arm in range(5):
		var ang := -PI * 0.5 + float(arm) * TAU / 5.0
		var cx := 16.0 + cos(ang) * 4.6
		var cy := 16.4 + sin(ang) * 4.3
		c.fill_ellipse_rot(cx, cy, 3.0, 1.45, ang, 4, petal_r, {})
		c.paint_line_masked(Vector2(16.0 + cos(ang) * 2.2, 16.4 + sin(ang) * 2.0), Vector2(16.0 + cos(ang) * 6.4, 16.4 + sin(ang) * 6.0), acc_r["deep"] as Color, 4, 0.35)
	c.fill_ellipse_rot(16.0, 16.4, 1.6, 1.5, 0.0, 5, acc_r, {})


static func _draw_bivalve(c: Px, sea_id: String, main_r: Dictionary, acc_r: Dictionary) -> void:
	## 5 completely distinct Bivalves: Mussel, Pearl Oyster (open w/ gleaming pearl!), Scallop (fluted fan w/ ears!),
	## Venus Clam (glossy banded clam), and Gigantic Clam (massive wavy turquoise mantle lip!).
	match sea_id:
		"sea_mussel":
			# Pair of sleek glossy midnight-indigo teardrop mussel shells slightly fanned!
			var back_pts := [
				Vector2(7.0, 23.8), Vector2(8.0, 16.0), Vector2(14.0, 8.2),
				Vector2(21.4, 6.0), Vector2(23.8, 11.6), Vector2(18.6, 20.6), Vector2(10.6, 25.0)
			]
			c.fill_poly(back_pts, 1, acc_r, {"smooth": 1})
			var front_pts := [
				Vector2(8.4, 25.0), Vector2(11.4, 16.4), Vector2(18.2, 9.8),
				Vector2(25.4, 8.8), Vector2(27.0, 15.0), Vector2(21.6, 23.0), Vector2(12.2, 26.8)
			]
			c.fill_poly(front_pts, 3, main_r, {"smooth": 1})
			# Iridescent sapphire concentric growth arcs
			c.paint_line_masked(Vector2(14.6, 21.8), Vector2(22.6, 13.6), acc_r["hi"] as Color, 3, 0.45)
			c.paint_line_masked(Vector2(18.4, 22.8), Vector2(24.6, 16.6), main_r["lt"] as Color, 3, 0.4)
		"sea_pearl_oyster":
			# Rugged dark oyster hinged open to reveal luminous pink-lavender interior & GLEAMING WHITE PEARL!
			var inner_r := Px.make_ramp_hex("#EEDAE6")
			var pearl_r := Px.make_ramp_hex("#FFFDF8")
			# Upper open shell lid tilted back
			c.fill_poly([
				Vector2(6.0, 17.6), Vector2(7.0, 9.6), Vector2(12.8, 6.0),
				Vector2(20.6, 6.4), Vector2(25.8, 10.6), Vector2(25.2, 17.6)
			], 1, main_r, {"smooth": 1, "ribs": "radial"})
			c.fill_poly([
				Vector2(8.4, 17.0), Vector2(9.6, 11.0), Vector2(16.0, 8.8),
				Vector2(22.4, 11.0), Vector2(23.2, 17.0)
			], 2, inner_r, {"smooth": 1})
			# Lower cupped shell base
			c.fill_poly([
				Vector2(5.2, 18.6), Vector2(9.2, 25.2), Vector2(16.0, 26.8),
				Vector2(22.8, 25.2), Vector2(26.8, 18.6), Vector2(16.0, 16.8)
			], 3, main_r, {"smooth": 1, "ribs": "v"})
			c.fill_ellipse_rot(16.0, 19.2, 8.6, 3.6, 0.0, 4, inner_r, {})
			# Gleaming luminous pearl nestled in center!
			c.fill_ellipse_rot(16.0, 17.4, 4.2, 4.2, 0.0, 5, pearl_r, {"gloss": true})
			c.put_px(14.4, 15.6, Color("#FFFFFF"), 5, pearl_r)
		"sea_scallop":
			# Iconic wide coral-rose fan Scallop with scalloped wavy edge, deep radial flutes & twin base ears!
			c.fill_poly([
				Vector2(10.0, 23.6), Vector2(9.2, 26.8), Vector2(22.8, 26.8), Vector2(22.0, 23.6)
			], 1, acc_r, {})
			# Scalloped fluted fan edge!
			var fan_pts := [Vector2(12.4, 24.4)]
			for fi in range(9):
				var u := float(fi) / 8.0
				var ang := lerpf(PI * 1.12, -PI * 0.12, u)
				var r := 12.2 if fi % 2 == 0 else 10.6
				fan_pts.append(Vector2(16.0 + cos(ang) * r, 19.6 - sin(ang) * r * 1.10))
			fan_pts.append(Vector2(19.6, 24.4))
			c.fill_poly(fan_pts, 3, main_r, {"smooth": 1})
			# Crisp radial shell flutes converging on hinge!
			for ri in range(5):
				var ang := lerpf(PI * 0.92, PI * 0.08, float(ri) / 4.0)
				c.paint_line_masked(Vector2(16.0, 24.4), Vector2(16.0 + cos(ang) * 11.4, 19.4 - sin(ang) * 11.6), acc_r["hi"] as Color, 3, 0.42)
				c.paint_line_masked(Vector2(16.6, 24.4), Vector2(16.6 + cos(ang) * 11.4, 19.4 - sin(ang) * 11.6), main_r["sh"] as Color, 3, 0.35)
		"sea_venus_clam":
			# Smooth plump glossy cream-tan Venus Clam with graceful chestnut concentric chevron bands!
			c.fill_poly([
				Vector2(5.4, 19.0), Vector2(6.8, 12.2), Vector2(13.2, 8.2), Vector2(20.6, 9.0),
				Vector2(26.6, 14.4), Vector2(26.4, 21.0), Vector2(20.6, 25.0), Vector2(11.4, 24.8)
			], 3, main_r, {"smooth": 1})
			# Concentric glossy growth rings & chestnut mottling
			for rr in [4.6, 7.6, 10.4]:
				for ai in range(14):
					var a := lerpf(0.3, PI - 0.3, float(ai) / 13.0)
					c.put_px_if_part(15.6 + cos(a) * rr, 10.6 + sin(a) * rr * 1.15, acc_r["mid"] as Color, 3)
			c.paint_spot_masked(13.0, 12.4, 2.6, 1.6, main_r["hi"] as Color, 3)
		_:
			# sea_gigantic_clam: Massive heavy fluted ivory giant clam parted to show VIVID UNDULATING TURQUOISE MANTLE LIP!
			var shell_r := Px.make_ramp_hex("#E4EAE6")
			var mantle_r := Px.make_ramp_hex("#2E9AC8")
			var glow_c := Color("#88F4EE")
			# Upper heavy fluted arched shell half
			c.fill_poly([
				Vector2(4.6, 16.0), Vector2(6.4, 9.6), Vector2(11.0, 6.2), Vector2(16.0, 5.4),
				Vector2(21.0, 6.2), Vector2(25.6, 9.6), Vector2(27.4, 16.0)
			], 1, shell_r, {"smooth": 1, "ribs": "v"})
			for rx_g in [10.0, 14.0, 18.0, 22.0]:
				c.paint_line_masked(Vector2(rx_g, 6.8), Vector2(rx_g + (rx_g - 16.0) * 0.15, 14.2), shell_r["sh"] as Color, 1, 0.4)
			# Lower massive fluted arched shell cradle
			c.fill_poly([
				Vector2(4.4, 18.0), Vector2(7.0, 24.4), Vector2(11.6, 27.0), Vector2(16.0, 27.6),
				Vector2(20.4, 27.0), Vector2(25.0, 24.4), Vector2(27.6, 18.0), Vector2(16.0, 15.2)
			], 2, shell_r, {"smooth": 1, "ribs": "v"})
			for rx_g2 in [10.0, 14.0, 18.0, 22.0]:
				c.paint_line_masked(Vector2(rx_g2, 18.6), Vector2(rx_g2 - (rx_g2 - 16.0) * 0.12, 26.6), shell_r["sh"] as Color, 2, 0.4)
			# Vivid undulating cobalt-turquoise ruffled mantle protruding between the giant fluted lips!
			var lip_pts: Array = []
			for li in range(13):
				var u := float(li) / 12.0
				var x := lerpf(5.2, 26.8, u)
				var y := 15.2 + sin(u * TAU * 2.5) * 1.6
				lip_pts.append(Vector2(x, y - 2.2))
			for li in range(12, -1, -1):
				var u := float(li) / 12.0
				var x := lerpf(5.2, 26.8, u)
				var y := 15.2 + sin(u * TAU * 2.5) * 1.6
				lip_pts.append(Vector2(x, y + 2.4))
			c.fill_poly(lip_pts, 4, mantle_r, {"smooth": 1})
			for mx in [8.0, 12.0, 16.0, 20.0, 24.0]:
				c.put_px_if_part(mx, 15.2 + sin(mx * 0.6) * 1.0, glow_c, 4)


static func _draw_spiral_mollusk(c: Px, sea_id: String, main_r: Dictionary, acc_r: Dictionary) -> void:
	## 3 completely distinct Spiral Mollusks (ZERO Pokeballs!):
	## Whelk (tall pointed conch spire!), Abalone (iridescent nacre ear shell w/ pores!),
	## Chambered Nautilus (true golden tiger-striped spiral w/ peeking tentacles!).
	match sea_id:
		"sea_whelk":
			# Tall diagonal pointed spiral conch/whelk shell with stepped tiered whorls & open cream aperture!
			var mouth_r := Px.make_ramp_hex("#F8E6CE")
			# Pointed spiral spire rising to upper-left
			c.fill_poly([Vector2(6.6, 6.2), Vector2(12.2, 8.0), Vector2(9.2, 12.8)], 1, main_r, {})
			c.fill_ellipse_rot(11.4, 11.2, 4.4, 3.2, -0.55, 2, main_r, {})
			c.fill_ellipse_rot(14.8, 14.6, 6.0, 4.6, -0.55, 3, main_r, {})
			c.fill_ellipse_rot(19.2, 19.6, 7.2, 5.8, -0.55, 4, main_r, {"gloss": true})
			# Warm caramel spiral banding across whorls
			c.paint_line_masked(Vector2(10.0, 13.0), Vector2(15.6, 9.8), acc_r["deep"] as Color, 2, 0.45)
			c.paint_line_masked(Vector2(12.2, 17.6), Vector2(19.4, 13.0), acc_r["deep"] as Color, 3, 0.5)
			c.paint_line_masked(Vector2(14.8, 22.4), Vector2(23.6, 16.8), acc_r["deep"] as Color, 4, 0.5)
			# Smooth oval warm-peach shell opening at lower-right!
			c.fill_ellipse_rot(20.6, 21.6, 3.6, 4.8, -0.42, 5, mouth_r, {})
			c.paint_spot_masked(20.8, 22.0, 1.8, 2.6, acc_r["sh"] as Color, 5)
		"sea_abalone":
			# Tilted ear-shaped oval Abalone showcasing dazzling iridescent turquoise-violet mother-of-pearl!
			var nacre_r := Px.make_ramp_hex("#76D8CA")
			var viol_r := Px.make_ramp_hex("#B898E0")
			c.fill_ellipse_rot(16.0, 16.6, 11.4, 8.2, -0.25, 2, main_r, {})
			# Gleaming iridescent nacre interior!
			c.fill_ellipse_rot(15.8, 16.8, 8.8, 6.0, -0.25, 3, nacre_r, {"gloss": true})
			c.paint_spot_ramp_masked(18.6, 15.2, 4.2, 3.0, viol_r, 3)
			c.paint_spot_masked(12.6, 17.8, 2.8, 2.0, Color("#D8FFF4"), 3)
			# Iconic curved row of tiny Abalone respiratory pores along rim!
			for pi in range(5):
				var u := float(pi) / 4.0
				var px := lerpf(9.8, 20.6, u)
				var py := 11.2 + u * 2.2 - sin(u * PI) * 1.4
				c.put_px_if_part(px, py, main_r["deep"] as Color, 2)
		_:
			# sea_chambered_nautilus: Iconic cream-and-terracotta striped golden spiral + peeking hood & tentacles!
			var tent_r := Px.make_ramp_hex("#F0B89C", true)
			# Peeking cute fleshy tentacles & eye at lower-right aperture!
			for ti in range(4):
				var ty := 19.6 + float(ti) * 1.7
				c.draw_limb(Vector2(21.4, ty), Vector2(27.2 - float(ti % 2) * 1.4, ty + 1.4), 0.7, 0.38, 1, tent_r, {})
			c.fill_ellipse_rot(22.2, 18.0, 3.6, 3.0, 0.1, 2, acc_r, {})
			c.draw_eye(23.4, 18.0, "ringed", Color("#FFF8EE"))
			# Main sculpted golden-spiral nautilus shell!
			c.fill_ellipse_rot(14.8, 15.0, 9.6, 9.2, -0.1, 3, main_r, {"gloss": true})
			# Authentic terracotta flame-tiger stripes radiating from spiral center!
			for si in range(7):
				var ang := -PI * 0.95 + float(si) * 0.42
				var p0 := Vector2(15.6 + cos(ang) * 2.2, 16.0 + sin(ang) * 2.2)
				var p1 := Vector2(15.6 + cos(ang) * 9.0, 16.0 + sin(ang) * 8.6)
				var pm := p0.lerp(p1, 0.5) + Vector2(-sin(ang) * 1.1, cos(ang) * 1.1)
				c.paint_line_masked(p0, pm, acc_r["mid"] as Color, 3, 0.55)
				c.paint_line_masked(pm, p1, acc_r["sh"] as Color, 3, 0.55)
			# Dark deep umbilical spiral center
			c.fill_ellipse_rot(15.8, 16.2, 2.2, 2.0, 0.0, 4, Px.make_ramp_hex("#54322C"), {})


static func _draw_cephalopod(c: Px, sea_id: String, main_r: Dictionary, acc_r: Dictionary) -> void:
	## 4 completely distinct Cephalopods: Octopus (curled waving arms w/ suckers), Umbrella Octopus (cute pink Dumbo bell!),
	## Firefly Squid (glowing cobalt miniature squid!), Vampire Squid (deep burgundy cloaked bell w/ glowing blue eyes!).
	match sea_id:
		"sea_umbrella_octopus":
			# Super-cute squishy peach-pink Dumbo/Umbrella Octopus with floppy round ear-fins & scalloped webbed skirt!
			# Floppy ear fins
			c.fill_ellipse_rot(7.8, 11.4, 4.2, 2.4, -0.45, 1, main_r, {})
			c.fill_ellipse_rot(24.2, 11.4, 4.2, 2.4, 0.45, 1, main_r, {})
			# Scalloped webbed umbrella skirt flaring gracefully outward!
			var skirt_pts := [Vector2(5.2, 21.8)]
			for si in range(7):
				var u := float(si) / 6.0
				var x := lerpf(5.2, 26.8, u)
				var y := 24.4 if si % 2 == 0 else 22.0
				skirt_pts.append(Vector2(x, y))
			skirt_pts.append(Vector2(26.8, 21.8))
			skirt_pts.append(Vector2(23.0, 14.0))
			skirt_pts.append(Vector2(9.0, 14.0))
			c.fill_poly(skirt_pts, 2, main_r, {"smooth": 1})
			# Round soft dome head
			c.fill_ellipse_rot(16.0, 13.8, 7.6, 6.2, 0.0, 3, main_r, {"gloss": true})
			c.paint_spot_masked(16.0, 21.2, 6.8, 2.0, acc_r["lt"] as Color, 2)
			# Sweet adorable big dark eyes & tiny rosy cheeks!
			c.draw_eye(12.2, 15.0, "cute_2x2")
			c.draw_eye(18.8, 15.0, "cute_2x2")
			c.put_px_if_part(10.2, 17.0, Color("#FF8E9C"), 3)
			c.put_px_if_part(21.6, 17.0, Color("#FF8E9C"), 3)
		"sea_firefly_squid":
			# Sleek deep-cobalt glowing Firefly Squid with diamond fins & electric cyan bioluminescent stars!
			var glow_r := Px.make_ramp_hex("#76F2FF", true)
			# Pointed diamond fins at upper-left
			c.fill_poly([Vector2(5.6, 6.2), Vector2(14.8, 7.6), Vector2(11.6, 14.4), Vector2(6.6, 13.6)], 1, main_r, {"smooth": 1})
			# Sleek diagonal squid mantle (top-left -> center)
			var sp := [
				Vector4(6.4, 7.0, 1.0, 1.0),
				Vector4(10.8, 11.4, 3.6, 3.4),
				Vector4(15.6, 16.0, 4.0, 3.8),
				Vector4(19.0, 19.2, 3.0, 2.8),
			]
			c.draw_spine(sp, 3, main_r, {"texture": "shimmer"})
			# Flowing tentacles trailing bottom-right with GLOWING CYAN bioluminescent tips!
			var t_tips := [Vector2(26.8, 19.8), Vector2(27.8, 23.2), Vector2(25.2, 26.8), Vector2(21.4, 27.6)]
			for ti in range(t_tips.size()):
				var tip: Vector2 = t_tips[ti] as Vector2
				c.draw_polyline([Vector2(18.6, 18.8), Vector2(21.8, 21.6), tip], 1.1, 0.55, 2, main_r, {})
				c.fill_ellipse_rot(tip.x, tip.y, 1.3, 1.3, 0.0, 5, glow_r, {"gloss": true})
			# Bioluminescent cyan photophores sparkling along cobalt mantle!
			for gp in [[10.6, 11.2], [13.4, 13.8], [12.0, 15.2], [15.6, 15.4], [14.2, 17.4]]:
				c.put_px_if_part(float(gp[0]), float(gp[1]), Color("#9CF8FF"), 3)
			c.draw_eye(18.6, 17.6, "ringed", Color("#9CF8FF"))
		"sea_vampire_squid":
			# Dramatic deep-burgundy Vampire Squid with twin ear-fins, glowing ice-blue eyes & webbed vampire cloak!
			var cloak_r := Px.make_ramp_hex("#5E2836")
			c.fill_ellipse_rot(8.2, 10.0, 3.8, 1.8, -0.5, 1, main_r, {})
			c.fill_ellipse_rot(23.8, 10.0, 3.8, 1.8, 0.5, 1, main_r, {})
			# Dramatic billowing flared vampire cloak skirt with pale cirri spikes!
			var cloak_pts := [
				Vector2(10.0, 14.6), Vector2(4.4, 24.4), Vector2(8.6, 23.0), Vector2(12.0, 26.6),
				Vector2(16.0, 24.2), Vector2(20.0, 26.6), Vector2(23.4, 23.0), Vector2(27.6, 24.4),
				Vector2(22.0, 14.6)
			]
			c.fill_poly(cloak_pts, 2, cloak_r, {"smooth": 0, "ribs": "v"})
			for sx in [8.4, 12.2, 16.0, 19.8, 23.6]:
				c.put_px_if_part(sx, 22.8, acc_r["hi"] as Color, 2)
			# Pointed gothic squid hood
			c.fill_poly([
				Vector2(16.0, 5.2), Vector2(21.8, 10.2), Vector2(22.4, 16.8),
				Vector2(16.0, 18.6), Vector2(9.6, 16.8), Vector2(10.2, 10.2)
			], 3, main_r, {"smooth": 1})
			# Glowing mysterious ice-cyan deep-sea eyes!
			c.draw_eye(12.2, 13.6, "ringed", Color("#8EE6FA"))
			c.draw_eye(19.0, 13.6, "ringed", Color("#8EE6FA"))
		_:
			# sea_octopus: Expressive coral-red Octopus with tilted bulbous head & gracefully curled waving arms + suckers!
			var arms := [
				[Vector2(11.6, 18.2), Vector2(7.0, 19.6), Vector2(4.4, 23.2), Vector2(6.8, 25.4)],
				[Vector2(13.4, 19.2), Vector2(10.6, 23.8), Vector2(9.6, 27.0), Vector2(12.0, 27.6)],
				[Vector2(16.6, 19.4), Vector2(16.4, 24.4), Vector2(18.6, 27.4), Vector2(20.6, 26.2)],
				[Vector2(19.6, 18.6), Vector2(24.0, 20.6), Vector2(26.8, 23.8), Vector2(24.6, 26.0)],
				[Vector2(20.4, 17.2), Vector2(25.4, 16.4), Vector2(27.8, 18.4), Vector2(26.4, 20.4)],
			]
			for ai in range(arms.size()):
				var pts: Array = arms[ai]
				c.draw_polyline(pts, 1.85, 0.78, 2, main_r, {})
				var p_mid: Vector2 = pts[1] as Vector2
				var p_end: Vector2 = pts[2] as Vector2
				c.put_px_if_part(p_mid.x, p_mid.y + 0.8, acc_r["hi"] as Color, 2)
				c.put_px_if_part(p_end.x, p_end.y + 0.6, acc_r["hi"] as Color, 2)
			# Bulbous tilted octopus mantle head + expressive eyes!
			c.fill_ellipse_rot(15.2, 11.8, 6.8, 6.4, -0.22, 3, main_r, {"gloss": true})
			c.fill_ellipse_rot(16.0, 17.6, 5.2, 3.0, 0.0, 3, main_r, {})
			c.draw_eye(13.2, 15.8, "ringed", Color("#FFF4D8"))
			c.draw_eye(18.2, 15.8, "ringed", Color("#FFF4D8"))


static func _draw_crab_or_horseshoe(c: Px, sea_id: String, main_r: Dictionary, acc_r: Dictionary) -> void:
	## 6 completely distinct species: Horseshoe Crab (armored dome + spiked tail!), Spider Crab (giant stilt legs!),
	## Red King Crab (spiky crimson heart shell!), Snow Crab (long graceful legs!), Gazami Crab (spindle paddle legs!),
	## Dungeness Crab (classic plump round oval crab!).
	if sea_id == "sea_horseshoe_crab":
		# FIXED! Authentic ancient Horseshoe Crab: smooth bronze horseshoe prosoma dome + notched abdomen + sharp spiked tail!
		# Long sharp tapered spiked tail telson sweeping to bottom-left!
		c.draw_limb(Vector2(13.0, 19.0), Vector2(4.2, 27.6), 1.3, 0.42, 1, acc_r, {})
		# Notched rear opisthosoma shield
		c.fill_poly([
			Vector2(10.0, 16.0), Vector2(16.2, 22.0), Vector2(21.4, 18.8),
			Vector2(17.8, 13.8), Vector2(13.2, 12.4)
		], 2, main_r, {"smooth": 0})
		# Iconic smooth domed horseshoe-shaped armored front shield (facing top-right!)
		c.fill_poly([
			Vector2(9.2, 16.4), Vector2(10.0, 10.6), Vector2(14.6, 5.8), Vector2(21.6, 5.4),
			Vector2(26.4, 9.6), Vector2(26.8, 16.2), Vector2(22.6, 20.6), Vector2(19.6, 17.0),
			Vector2(14.8, 13.6)
		], 3, main_r, {"smooth": 1})
		# Central dorsal ridge + twin tiny compound lateral eyes!
		c.paint_line_masked(Vector2(12.2, 18.6), Vector2(22.2, 9.2), main_r["hi"] as Color, 3, 0.45)
		c.put_px_if_part(16.0, 8.6, main_r["deep"] as Color, 3)
		c.put_px_if_part(22.6, 13.8, main_r["deep"] as Color, 3)
		return

	if sea_id == "sea_spider_crab":
		# Japanese Giant Spider Crab: small orange-vermilion pear-shaped body perched HIGH on EXTRAORDINARILY LONG spindly cream-banded stilt legs!
		for side in [-1.0, 1.0]:
			# 4 extraordinarily long arching stilt legs spanning the entire 46px canvas!
			var leg_specs := [
				[Vector2(16.0 + side * 3.0, 13.6), Vector2(16.0 + side * 9.6, 5.2), Vector2(16.0 + side * 13.8, 12.6)],
				[Vector2(16.0 + side * 3.4, 15.0), Vector2(16.0 + side * 10.6, 9.0), Vector2(16.0 + side * 14.4, 19.6)],
				[Vector2(16.0 + side * 3.2, 16.4), Vector2(16.0 + side * 9.8, 14.0), Vector2(16.0 + side * 13.0, 26.0)],
				[Vector2(16.0 + side * 2.6, 17.4), Vector2(16.0 + side * 7.6, 18.4), Vector2(16.0 + side * 9.4, 28.6)],
			]
			for ls in leg_specs:
				c.draw_limb(ls[0] as Vector2, ls[1] as Vector2, 0.85, 0.65, 1, main_r, {})
				c.draw_limb(ls[1] as Vector2, ls[2] as Vector2, 0.65, 0.38, 1, main_r, {})
				# Cream banded leg joints!
				var kn: Vector2 = ls[1] as Vector2
				c.paint_spot_masked(kn.x, kn.y, 1.0, 1.0, acc_r["hi"] as Color, 1)
			# Long spindly slender claws hanging front-bottom
			c.draw_polyline([Vector2(16.0 + side * 2.2, 12.6), Vector2(16.0 + side * 4.4, 8.6), Vector2(16.0 + side * 2.8, 5.4)], 0.8, 0.45, 2, acc_r, {})
		# Compact textured pear-shaped spider crab carapace
		c.fill_poly([
			Vector2(16.0, 10.6), Vector2(19.6, 13.2), Vector2(20.0, 17.6),
			Vector2(16.0, 19.6), Vector2(12.0, 17.6), Vector2(12.4, 13.2)
		], 3, main_r, {"smooth": 1})
		c.paint_spot_masked(16.0, 15.0, 1.8, 2.0, acc_r["lt"] as Color, 3)
		c.draw_eye(14.2, 11.4, "dot")
		c.draw_eye(17.8, 11.4, "dot")
		return

	var is_gazami := (sea_id == "sea_gazami_crab")
	var is_king := (sea_id == "sea_red_king_crab")
	var is_snow := (sea_id == "sea_snow_crab")

	# Legs tailored per species!
	for side in [-1.0, 1.0]:
		var leg_reach := 11.8 if is_snow else (11.2 if is_king else 10.6)
		for li in range(3):
			var ly := 15.6 + float(li) * 2.6
			var knee := Vector2(16.0 + side * (leg_reach * 0.72), ly - 1.2 + float(li) * 1.4)
			var foot := Vector2(16.0 + side * leg_reach, ly + 2.8 + float(li) * 2.4)
			c.draw_limb(Vector2(16.0 + side * 5.2, ly), knee, 1.05 if is_king else 0.85, 0.80 if is_king else 0.65, 1, main_r, {})
			c.draw_limb(knee, foot, 0.78 if is_king else 0.65, 0.42, 1, main_r, {})
			if is_snow or is_king:
				c.paint_spot_masked(knee.x, knee.y, 0.9, 0.9, acc_r["hi"] as Color, 1)
		if is_gazami:
			# Iconic flat oval swimming paddle legs at rear of Gazami crab!
			c.draw_limb(Vector2(16.0 + side * 4.8, 21.6), Vector2(16.0 + side * 8.6, 24.4), 0.8, 0.6, 1, main_r, {})
			c.fill_ellipse_rot(16.0 + side * 9.8, 25.0, 2.4, 1.4, side * 0.4, 2, acc_r, {})

		# Articulated pincer arms & claws!
		var claw_scale := 1.25 if (is_king and side > 0.0) else 1.0
		var elbow := Vector2(16.0 + side * 8.4, 11.6)
		var claw_c := Vector2(16.0 + side * 6.4, 7.6)
		c.draw_limb(Vector2(16.0 + side * 4.6, 13.8), elbow, 1.1, 0.95, 2, main_r, {})
		c.fill_poly([
			elbow,
			Vector2(claw_c.x + side * 2.2 * claw_scale, claw_c.y - 1.4 * claw_scale),
			Vector2(claw_c.x - side * 1.6 * claw_scale, claw_c.y - 2.2 * claw_scale),
			Vector2(claw_c.x + side * 0.2, claw_c.y + 0.2),
			Vector2(claw_c.x - side * 1.4 * claw_scale, claw_c.y + 1.8 * claw_scale),
			Vector2(claw_c.x + side * 1.6 * claw_scale, claw_c.y + 1.6 * claw_scale),
		], 4, acc_r if is_gazami else main_r, {})
		c.put_px_if_part(claw_c.x - side * 0.8, claw_c.y - 0.8, acc_r["hi"] as Color, 4)

	# Species-distinctive carapace silhouette!
	if is_gazami:
		# Wide sharp diamond/spindle shell with pointed lateral spikes!
		c.fill_poly([
			Vector2(5.2, 16.8), Vector2(10.6, 12.2), Vector2(16.0, 11.4), Vector2(21.4, 12.2),
			Vector2(26.8, 16.8), Vector2(21.4, 22.0), Vector2(16.0, 22.8), Vector2(10.6, 22.0)
		], 3, main_r, {"smooth": 0})
		c.paint_spot_masked(12.2, 16.8, 1.8, 1.4, acc_r["lt"] as Color, 3)
		c.paint_spot_masked(19.8, 16.8, 1.8, 1.4, acc_r["lt"] as Color, 3)
	elif is_king:
		# Spiky crimson heart-shaped armored King Crab carapace studded with pale knobby spines!
		c.fill_poly([
			Vector2(16.0, 11.2), Vector2(22.2, 13.6), Vector2(23.0, 19.4),
			Vector2(19.6, 23.6), Vector2(16.0, 22.2), Vector2(12.4, 23.6),
			Vector2(9.0, 19.4), Vector2(9.8, 13.6)
		], 3, main_r, {"smooth": 1})
		for sp_k in [[13.2, 15.6], [18.8, 15.6], [16.0, 18.0], [12.4, 19.8], [19.6, 19.8], [16.0, 14.2]]:
			c.put_px_if_part(float(sp_k[0]), float(sp_k[1]), acc_r["hi"] as Color, 3)
	elif is_snow:
		# Compact smooth pear-round Snow Crab carapace
		c.fill_ellipse_rot(16.0, 17.6, 6.2, 5.4, 0.0, 3, main_r, {"gloss": true})
	else:
		# Classic plump Dungeness Crab wide oval carapace
		c.fill_ellipse_rot(16.0, 17.4, 8.2, 5.6, 0.0, 3, main_r, {"gloss": true})
		c.paint_spot_masked(16.0, 17.8, 4.4, 2.2, acc_r["lt"] as Color, 3)

	# Perched stalked crab eyes!
	c.draw_eye(13.0, 12.6, "dot_shine", Color("#FFF8EC"))
	c.draw_eye(18.6, 12.6, "dot_shine", Color("#FFF8EC"))


static func _draw_shrimp_or_isopod(c: Px, sea_id: String, main_r: Dictionary, acc_r: Dictionary) -> void:
	## 5 completely distinct Crustaceans: Giant Isopod (deep-sea armored trilobite pill-knight!),
	## Mantis Shrimp (iridescent emerald/coral peacock smasher!), Spiny Lobster (regal crimson/gold w/ huge whip antennae!),
	## Tiger Prawn (bold dark tiger-striped arched prawn!), Sweet Shrimp (delicate curved translucent pink shrimp!).
	if sea_id == "sea_giant_isopod":
		# FIXED! Unmistakable deep-sea armored Giant Isopod: broad silver-lavender plated segments & big dark compound visor eyes!
		for side in [-1.0, 1.0]:
			for li in range(5):
				var ly := 10.6 + float(li) * 3.0
				c.draw_limb(Vector2(16.0 + side * 6.8, ly), Vector2(16.0 + side * 9.6, ly + 1.8), 0.7, 0.4, 1, acc_r, {})
			c.draw_polyline([Vector2(16.0 + side * 2.2, 6.4), Vector2(16.0 + side * 6.2, 3.8), Vector2(16.0 + side * 9.8, 5.4)], 0.5, 0.32, 1, acc_r, {})
		# Rounded armored trilobite body
		c.fill_poly([
			Vector2(16.0, 5.2), Vector2(22.0, 7.6), Vector2(23.6, 15.8),
			Vector2(22.2, 23.8), Vector2(16.0, 27.6), Vector2(9.8, 23.8),
			Vector2(8.4, 15.8), Vector2(10.0, 7.6)
		], 3, main_r, {"smooth": 1})
		# 7 crisp curved dorsal armor plates!
		for py in [9.6, 12.4, 15.2, 18.0, 20.8, 23.4]:
			c.paint_line_masked(Vector2(8.6, py), Vector2(16.0, py - 1.0), acc_r["deep"] as Color, 3, 0.4)
			c.paint_line_masked(Vector2(16.0, py - 1.0), Vector2(23.4, py), acc_r["deep"] as Color, 3, 0.4)
			c.paint_line_masked(Vector2(10.6, py + 1.0), Vector2(21.4, py + 1.0), main_r["hi"] as Color, 3, 0.25)
		# Broad deep-sea compound dark eyes tucked under armored visor!
		c.paint_spot_masked(12.2, 7.6, 1.6, 1.1, Color("#34242A"), 3)
		c.paint_spot_masked(19.8, 7.6, 1.6, 1.1, Color("#34242A"), 3)
		c.put_px_if_part(11.8, 7.2, Color("#FFFDF6"), 3)
		c.put_px_if_part(19.4, 7.2, Color("#FFFDF6"), 3)
		return

	if sea_id == "sea_mantis_shrimp":
		# Electrifying Peacock Mantis Shrimp: emerald armored body, coral-red smashers, sapphire/coral tail fan & stalked eyes!
		var blue_r := Px.make_ramp_hex("#3E84D6")
		# Fanned dazzling coral-and-sapphire tail paddles on left!
		c.fill_poly([
			Vector2(8.6, 18.8), Vector2(3.2, 15.2), Vector2(2.6, 19.6), Vector2(5.2, 24.0), Vector2(9.6, 21.4)
		], 1, acc_r, {"smooth": 1})
		c.paint_spot_ramp_masked(5.4, 19.6, 2.2, 2.2, blue_r, 1)
		# Coral-red fringed walking swimmerets
		for lx in [12.0, 15.0, 18.0]:
			c.draw_limb(Vector2(lx, 20.4), Vector2(lx - 1.6, 24.4), 0.75, 0.4, 2, acc_r, {})
		# Segmented emerald-jade elongated armored body
		var sp_mantis := [
			Vector4(7.8, 19.6, 2.0, 1.8),
			Vector4(12.8, 18.2, 3.0, 2.6),
			Vector4(18.2, 16.6, 3.4, 3.0),
			Vector4(23.0, 15.6, 2.8, 2.4),
			Vector4(25.6, 15.0, 1.4, 1.2),
		]
		c.draw_spine(sp_mantis, 3, main_r, {"dorsal_ridge": true})
		for sx in [10.6, 13.4, 16.2, 19.0]:
			c.paint_line_masked(Vector2(sx, 13.4), Vector2(sx + 0.8, 22.0), main_r["deep"] as Color, 3, 0.38)
		# Folded bright coral-orange & sky-blue raptorial smasher clubs in front!
		c.draw_polyline([Vector2(22.4, 17.6), Vector2(26.2, 20.4), Vector2(23.8, 22.6)], 1.35, 0.95, 5, acc_r, {})
		c.paint_spot_masked(25.8, 20.4, 1.1, 1.1, Color("#76DCFF"), 5)
		# Sweeping antennae & unmistakable raised stalked eyes!
		c.draw_polyline([Vector2(24.8, 14.2), Vector2(28.0, 10.6), Vector2(30.0, 9.2)], 0.45, 0.3, 4, acc_r, {})
		c.draw_limb(Vector2(24.6, 14.0), Vector2(26.4, 10.8), 0.75, 0.65, 5, blue_r, {})
		c.draw_eye(26.4, 10.6, "ringed", Color("#F8E874"))
		return

	if sea_id == "sea_spiny_lobster":
		# Regal Crimson-and-Gold Spiny Lobster with TWO DRAMATIC LONG GOLDEN WHIP ANTENNAE!
		var gold_r := acc_r
		# Massive dramatic sweeping golden whip-antennae arching all the way across the top!
		c.draw_polyline([Vector2(23.6, 13.4), Vector2(27.8, 7.6), Vector2(20.6, 4.4), Vector2(11.0, 5.2)], 0.85, 0.38, 1, gold_r, {})
		c.draw_polyline([Vector2(24.2, 15.0), Vector2(29.4, 11.4), Vector2(26.4, 8.0)], 0.75, 0.35, 1, gold_r, {})
		# Fanned banded tail paddles on left
		c.fill_poly([
			Vector2(8.0, 19.6), Vector2(2.8, 16.2), Vector2(2.4, 21.0), Vector2(5.4, 25.2), Vector2(9.4, 22.4)
		], 1, main_r, {"smooth": 1})
		c.paint_spot_masked(5.0, 20.6, 1.6, 2.2, gold_r["hi"] as Color, 1)
		# 4 stout golden-striped walking legs!
		for li in range(4):
			var lx := 14.4 + float(li) * 2.5
			c.draw_polyline([Vector2(lx, 20.0), Vector2(lx + 0.6, 24.4), Vector2(lx + 2.2, 26.8)], 0.9, 0.48, 2, main_r, {})
			c.put_px_if_part(lx + 0.6, 24.2, gold_r["hi"] as Color, 2)
		# Heavy armored spiny lobster body
		var sp_lob := [
			Vector4(7.8, 20.4, 2.1, 1.8),
			Vector4(12.4, 18.8, 3.2, 2.8),
			Vector4(17.8, 17.0, 4.0, 3.5),
			Vector4(22.6, 15.8, 3.6, 3.0),
			Vector4(25.6, 15.2, 1.6, 1.4),
		]
		c.draw_spine(sp_lob, 3, main_r, {"dorsal_ridge": true})
		# Gold carapace armor bands & twin supraorbital horns!
		for sx in [10.4, 13.4, 16.4]:
			c.paint_line_masked(Vector2(sx, 14.8), Vector2(sx + 0.8, 22.8), gold_r["hi"] as Color, 3, 0.45)
		c.draw_limb(Vector2(23.6, 13.2), Vector2(26.4, 11.4), 0.7, 0.35, 4, gold_r, {})
		c.draw_eye(23.4, 14.8, "ringed", Color("#FFF0A4"))
		return

	# Sweet Shrimp & Tiger Prawn: Iconic graceful C-CURVED arched shrimp silhouette!
	var is_tiger := (sea_id == "sea_tiger_prawn")
	var feel_r := Px.make_ramp(acc_r["hi"] as Color if not is_tiger else main_r["lt"] as Color, true)
	# Sweeping delicate long shrimp whiskers arcing forward & back!
	c.draw_polyline([Vector2(24.0, 14.6), Vector2(28.0, 9.2), Vector2(22.2, 6.2)], 0.42, 0.28, 1, feel_r, {"flat_tone": 2})
	c.draw_polyline([Vector2(24.8, 16.4), Vector2(29.2, 14.4), Vector2(29.8, 17.2)], 0.40, 0.25, 1, feel_r, {"flat_tone": 2})
	# Fanned curled tail flukes at bottom-left!
	var tail_r := Px.make_ramp_hex("#5A82B8", true) if is_tiger else main_r
	c.fill_poly([
		Vector2(8.8, 22.2), Vector2(4.4, 21.8), Vector2(5.4, 25.8), Vector2(9.6, 26.8), Vector2(10.8, 23.4)
	], 1, tail_r, {"smooth": 1})
	# Delicate tucked shrimp swimmeret legs under curve
	for li in range(4):
		var lx := 14.8 + float(li) * 2.2
		c.draw_limb(Vector2(lx, 19.0 + float(li) * 0.2), Vector2(lx - 0.8, 23.0), 0.48, 0.3, 2, main_r, {})
	# Graceful arched C-curved prawn/shrimp body!
	var sp := [
		Vector4(9.0, 22.6, 1.5, 1.3),
		Vector4(8.6, 17.6, 2.6, 2.2),
		Vector4(12.6, 13.4, 3.3, 2.8),
		Vector4(18.2, 13.4, 3.6, 3.0),
		Vector4(23.2, 15.6, 3.0, 2.6),
		Vector4(26.6, 16.4, 1.1, 1.0),
	]
	c.draw_spine(sp, 3, main_r, {"texture": "shimmer"})
	if is_tiger:
		# Crisp dark espresso tiger bands across arched prawn back!
		for tp in [[9.4, 16.4, 11.4, 18.0], [12.4, 11.2, 13.4, 16.0], [16.0, 10.8, 16.2, 16.4], [19.6, 11.6, 18.8, 17.0]]:
			c.paint_line_masked(Vector2(float(tp[0]), float(tp[1])), Vector2(float(tp[2]), float(tp[3])), acc_r["deep"] as Color, 3, 0.72)
	else:
		# Translucent glowing sweet-shrimp pearl sheen along curve!
		for sp_s in [[11.0, 14.8], [14.4, 12.6], [17.8, 12.6], [20.6, 14.2]]:
			c.put_px_if_part(float(sp_s[0]), float(sp_s[1]), Color("#FFF2EE"), 3)
	c.draw_eye(23.6, 14.8, "cute_2x2", Color("#FFF8EE"))


static func _draw_moon_jellyfish(c: Px, main_r: Dictionary, acc_r: Dictionary) -> void:
	## Ethereal translucent ice-blue Moon Jellyfish with iconic 4-leaf pink clover gonads & gossamer waving oral arms!
	var bell_r := Px.make_ramp(main_r["lt"] as Color, true)
	var frill_r := Px.make_ramp_hex("#E4F4FC", true)
	var clover_r := Px.make_ramp(acc_r["mid"] as Color, true)

	# Delicate gossamer trailing outer tentacles (part 1)
	var t_xs := [8.2, 11.4, 14.4, 17.6, 20.6, 23.8]
	for ti in range(t_xs.size()):
		var tx: float = float(t_xs[ti])
		var sw := 1.4 if ti % 2 == 0 else -1.4
		c.draw_polyline([
			Vector2(tx, 16.4),
			Vector2(tx + sw, 21.0),
			Vector2(tx - sw * 0.8, 25.4 + float(ti % 2) * 1.8),
		], 0.65 if (ti == 2 or ti == 3) else 0.42, 0.3, 1, frill_r if ti % 2 == 0 else clover_r, {"flat_tone": 2})

	# Soft billowing inner frilled oral ribbon arms!
	c.draw_polyline([Vector2(13.8, 16.0), Vector2(12.2, 20.8), Vector2(14.0, 25.6)], 1.25, 0.55, 2, clover_r, {})
	c.draw_polyline([Vector2(18.2, 16.0), Vector2(19.8, 20.8), Vector2(18.0, 25.6)], 1.25, 0.55, 2, clover_r, {})

	# Translucent scalloped umbrella bell dome!
	c.fill_poly([
		Vector2(5.4, 15.8), Vector2(6.6, 10.4), Vector2(11.0, 6.6), Vector2(16.0, 5.8),
		Vector2(21.0, 6.6), Vector2(25.4, 10.4), Vector2(26.6, 15.8),
		Vector2(22.4, 17.2), Vector2(16.0, 16.4), Vector2(9.6, 17.2)
	], 3, bell_r, {"smooth": 1})
	# Luminous top glass highlight
	c.paint_spot_masked(13.2, 9.2, 3.0, 1.4, Color("#FFFFFF"), 3, -0.3)

	# Iconic 4-leaf rose-pink horseshoe clover pattern glowing inside the translucent bell!
	for cl_off in [Vector2(-2.2, -1.2), Vector2(2.2, -1.2), Vector2(-1.8, 1.4), Vector2(1.8, 1.4)]:
		c.paint_spot_masked(16.0 + cl_off.x, 12.2 + cl_off.y, 1.35, 1.15, acc_r["mid"] as Color, 3)
		c.put_px_if_part(16.0 + cl_off.x, 12.2 + cl_off.y, Color("#FFE8F4"), 3)


static func _draw_garden_eel(c: Px, main_r: Dictionary, acc_r: Dictionary) -> void:
	## Adorable Question-Mark Spotted Garden Eel peeking out of a cozy golden sand burrow mound!
	var sand_r := Px.make_ramp_hex("#E2CC9E")
	# Cozy sandy sea-floor burrow mound at base
	c.fill_ellipse_rot(15.2, 26.2, 8.6, 3.0, 0.0, 1, sand_r, {})
	c.paint_spot_masked(15.2, 24.8, 3.4, 1.2, sand_r["deep"] as Color, 1)

	# Graceful question-mark curving cream-ivory eel body rising & turning curiously right!
	var sp := [
		Vector4(15.2, 25.4, 2.0, 2.0),
		Vector4(14.8, 21.0, 2.1, 2.1),
		Vector4(13.4, 15.6, 2.1, 2.1),
		Vector4(14.6, 10.2, 2.1, 2.0),
		Vector4(18.6, 8.0, 2.2, 2.0),
		Vector4(22.4, 9.2, 1.9, 1.7),
	]
	c.draw_spine(sp, 3, main_r, {})

	# Crisp dark-espresso Dalmatian garden eel spots along body!
	for ep in [[14.8, 23.0], [14.2, 19.6], [13.2, 16.4], [13.6, 13.0], [15.4, 9.8], [18.4, 7.6], [15.6, 21.2], [14.6, 14.8]]:
		c.paint_spot_masked(float(ep[0]), float(ep[1]), 0.72, 0.72, acc_r["deep"] as Color, 3)
	# Cute inquisitive big eye & tiny smile!
	c.draw_eye(20.6, 8.6, "ringed", Color("#F8DE88"))
	c.paint_line_masked(Vector2(22.0, 10.4), Vector2(23.8, 10.0), acc_r["deep"] as Color, 3, 0.35)


static func render(sea_id: String, sdef: Dictionary, px_size: int = 0) -> Image:
	var sid := sea_id.strip_edges().to_lower()
	var use_px := px_size if px_size > 0 else preferred_canvas_px(sid, sdef)
	var c := Px.new(use_px, use_px, 32.0, 32.0)
	var main_hex := String(sdef.get("color", "#6CA6CD"))
	var acc_hex := String(sdef.get("accent", "#FAF0E4"))
	var main_r := Px.make_ramp(Color.html(main_hex) if Color.html_is_valid(main_hex) else Color("#6CA6CD"))
	var acc_r := Px.make_ramp(Color.html(acc_hex) if Color.html_is_valid(acc_hex) else Color("#FAF0E4"))
	var kind := String(sdef.get("mesh_kind", "")).strip_edges().to_lower()

	# Direct exact-ID dispatch across all 32 sea species (prevents empty sdef misrouting to sea_gigantic_clam!)
	match sid:
		"sea_wakame_kelp":
			_draw_wakame_kelp(c, main_r, acc_r)
		"sea_grapes":
			_draw_sea_grapes(c, main_r, acc_r)
		"sea_anemone":
			_draw_sea_anemone(c, main_r, acc_r)
		"sea_starfish":
			_draw_starfish(c, main_r, acc_r)
		"sea_sea_urchin":
			_draw_urchin(c, false, main_r, acc_r)
		"sea_slate_pencil_urchin":
			_draw_urchin(c, true, main_r, acc_r)
		"sea_sand_dollar_live":
			_draw_sand_dollar(c, main_r, acc_r)
		"sea_moon_jellyfish":
			_draw_moon_jellyfish(c, main_r, acc_r)
		"sea_spotted_garden_eel":
			_draw_garden_eel(c, main_r, acc_r)
		"sea_mussel", "sea_pearl_oyster", "sea_scallop", "sea_venus_clam", "sea_gigantic_clam":
			_draw_bivalve(c, sid, main_r, acc_r)
		"sea_whelk", "sea_abalone", "sea_chambered_nautilus":
			_draw_spiral_mollusk(c, sid, main_r, acc_r)
		"sea_octopus", "sea_umbrella_octopus", "sea_firefly_squid", "sea_vampire_squid":
			_draw_cephalopod(c, sid, main_r, acc_r)
		"sea_gazami_crab", "sea_dungeness_crab", "sea_snow_crab", "sea_red_king_crab", "sea_spider_crab", "sea_horseshoe_crab":
			_draw_crab_or_horseshoe(c, sid, main_r, acc_r)
		"sea_sweet_shrimp", "sea_tiger_prawn", "sea_spiny_lobster", "sea_mantis_shrimp", "sea_giant_isopod":
			_draw_shrimp_or_isopod(c, sid, main_r, acc_r)
		_:
			match kind:
				"bivalve_fan": _draw_bivalve(c, sid, main_r, acc_r)
				"nautilus_spiral": _draw_spiral_mollusk(c, sid, main_r, acc_r)
				"cephalopod": _draw_cephalopod(c, sid, main_r, acc_r)
				"crustacean_crab": _draw_crab_or_horseshoe(c, sid, main_r, acc_r)
				"shrimp_isopod": _draw_shrimp_or_isopod(c, sid, main_r, acc_r)
				"flora_grape_kelp": _draw_wakame_kelp(c, main_r, acc_r)
				"star_echino": _draw_starfish(c, main_r, acc_r)
				_: _draw_moon_jellyfish(c, main_r, acc_r)

	return c.finalize({"crease_parts": true})
