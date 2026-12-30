extends RefCounted
class_name IsleCritterFaunaArt
## Refined Procedural Pixel-Art Ambient Songbird Renderer (2.5D side profile):
##   - 3 Ambient Songbirds (robin, bluebird, sparrow) with perched (frame 0) & swooping flight (frame 1).

const Px = preload("res://scripts/isle/world/isle_critter_pixel_canvas.gd")


static func _draw_songbird(c: Px, aid: String, frame1: bool) -> void:
	## Plump charming 2.5D side-profile pixel songbird (Robin / Bluebird / Sparrow):
	## Frame 0 = cozy perched pose with folded barred wing & twig legs;
	## Frame 1 = sweeping dynamic mid-flight swoop with fanned tail & curved wings!
	var back_r := Px.make_ramp_hex("#7D503A")
	var wing_r := Px.make_ramp_hex("#603D2E")
	var breast_r := Px.make_ramp_hex("#E46E42")
	var belly_r := Px.make_ramp_hex("#F8EDD4")
	var head_r := Px.make_ramp_hex("#6E4432")
	var beak_r := Px.make_ramp_hex("#F6B846")
	var foot_r := Px.make_ramp_hex("#C68E48", true)

	if aid == "ambient_songbird_bluebird":
		back_r = Px.make_ramp_hex("#5492CC")
		wing_r = Px.make_ramp_hex("#3C70AA")
		breast_r = Px.make_ramp_hex("#EA9464")
		belly_r = Px.make_ramp_hex("#FAF2E4")
		head_r = Px.make_ramp_hex("#4A86C4")
	elif aid == "ambient_songbird_sparrow":
		back_r = Px.make_ramp_hex("#9A6E4A")
		wing_r = Px.make_ramp_hex("#78523A")
		breast_r = Px.make_ramp_hex("#EFE4CE")
		belly_r = Px.make_ramp_hex("#FAF4E6")
		head_r = Px.make_ramp_hex("#84583A")

	if not frame1:
		# Frame 0: Perched cozy songbird!
		c.draw_limb(Vector2(14.0, 22.0), Vector2(13.6, 26.2), 0.55, 0.42, 1, foot_r, {"flat_tone": 1})
		c.draw_limb(Vector2(17.4, 22.0), Vector2(17.6, 26.2), 0.55, 0.42, 1, foot_r, {"flat_tone": 1})
		c.draw_limb(Vector2(12.2, 26.4), Vector2(15.6, 26.4), 0.45, 0.35, 1, foot_r, {"flat_tone": 1})
		c.draw_limb(Vector2(16.0, 26.4), Vector2(19.6, 26.4), 0.45, 0.35, 1, foot_r, {"flat_tone": 1})

		# Sculpted angled tail feathers sweeping lower-left
		c.fill_poly([
			Vector2(11.4, 18.0), Vector2(4.2, 21.8), Vector2(5.4, 24.4), Vector2(12.4, 21.2)
		], 2, wing_r, {"ribs": "h"})

		# Plump egg-shaped songbird body & warm breast!
		c.fill_ellipse_rot(15.4, 18.2, 6.4, 5.0, -0.26, 3, back_r, {
			"belly_ramp": belly_r,
			"belly_y": 0.34,
		})
		c.paint_spot_ramp_masked(18.6, 17.8, 3.8, 3.6, breast_r, 3)

		# Layered folded side wing with crisp feather bar highlights!
		c.fill_poly([
			Vector2(10.0, 17.8), Vector2(12.4, 14.6), Vector2(17.4, 15.4),
			Vector2(16.2, 19.6), Vector2(10.6, 20.4)
		], 5, wing_r, {"smooth": 1})
		c.paint_line_masked(Vector2(11.4, 16.4), Vector2(16.0, 16.8), belly_r["hi"] as Color, 5, 0.4)
		c.paint_line_masked(Vector2(11.0, 18.2), Vector2(15.4, 18.6), wing_r["lt"] as Color, 5, 0.35)

		# Round expressive head + crisp beak + sparkling eye!
		c.fill_ellipse_rot(20.6, 12.2, 4.3, 4.0, 0.0, 6, head_r, {})
		if aid == "ambient_songbird_sparrow":
			c.paint_spot_masked(20.2, 13.4, 2.2, 1.5, belly_r["hi"] as Color, 6)
			c.put_px_if_part(20.0, 13.8, Color("#563E36"), 6)
		c.fill_poly([Vector2(24.0, 10.8), Vector2(28.0, 12.0), Vector2(24.2, 13.6)], 7, beak_r, {})
		c.draw_eye(21.4, 11.4, "cute_2x2", Color("#FFFDF6"))
	else:
		# Frame 1: Sweeping dynamic mid-air flight swoop!
		c.fill_poly([
			Vector2(15.8, 15.2), Vector2(17.8, 9.2), Vector2(22.6, 8.6), Vector2(20.4, 14.8)
		], 1, wing_r, {"smooth": 1})

		# Fanned dynamic rudder tail feathers
		c.fill_poly([
			Vector2(10.6, 17.6), Vector2(3.6, 15.4), Vector2(3.4, 19.6), Vector2(6.0, 22.0), Vector2(11.4, 19.8)
		], 2, wing_r, {"ribs": "h"})

		# Streamlined horizontal swooping body
		c.fill_ellipse_rot(15.8, 17.8, 6.8, 3.8, -0.06, 3, back_r, {
			"belly_ramp": belly_r,
			"belly_y": 0.32,
		})
		c.paint_spot_ramp_masked(19.2, 18.2, 3.6, 2.8, breast_r, 3)

		# Bold swept-up near flight wing with primary feather highlights!
		c.fill_poly([
			Vector2(17.2, 16.4), Vector2(13.8, 7.6), Vector2(8.0, 6.8),
			Vector2(7.2, 10.6), Vector2(10.4, 14.4), Vector2(14.6, 17.2)
		], 5, back_r, {"smooth": 1})
		c.paint_line_masked(Vector2(9.0, 8.6), Vector2(15.0, 12.0), belly_r["hi"] as Color, 5, 0.42)
		c.paint_line_masked(Vector2(8.4, 11.0), Vector2(14.2, 14.6), wing_r["sh"] as Color, 5, 0.4)

		# Forward alert head, beak, eye & tucked feet
		c.fill_ellipse_rot(22.2, 14.4, 4.0, 3.5, 0.0, 6, head_r, {})
		if aid == "ambient_songbird_sparrow":
			c.paint_spot_masked(21.8, 15.4, 2.0, 1.3, belly_r["hi"] as Color, 6)
			c.put_px_if_part(21.6, 15.8, Color("#563E36"), 6)
		c.fill_poly([Vector2(25.4, 13.0), Vector2(29.2, 14.2), Vector2(25.4, 15.6)], 7, beak_r, {})
		c.draw_eye(22.8, 13.6, "cute_2x2", Color("#FFFDF6"))
		c.put_px(13.6, 21.8, foot_r["mid"] as Color, 4, foot_r)
		c.put_px(15.6, 21.8, foot_r["mid"] as Color, 4, foot_r)


static func _draw_calico_cat(c: Px, frame1: bool) -> void:
	## Cozy curled sleeping/napping calico cat (scales cleanly to any px_size).
	var cream_r := Px.make_ramp_hex("#FAF4E6")
	var ginger_r := Px.make_ramp_hex("#DF8648")
	var ink_r := Px.make_ramp_hex("#544244")
	var ear_pink := Color("#F0A4AA")
	var nose_pink := Color("#E68E96")
	var by := -0.8 if frame1 else 0.0

	c.fill_ellipse_rot(14.5, 19.0 + by, 8.2, 5.4, 0.0, 2, cream_r, {})
	c.paint_spot_ramp_masked(11.5, 16.5 + by, 4.0, 3.0, ginger_r, 2)
	c.paint_spot_ramp_masked(16.5, 16.0 + by, 3.2, 2.5, ink_r, 2)
	c.fill_ellipse_rot(13.0, 23.5, 6.2, 2.0, 0.0, 3, cream_r, {})
	c.fill_ellipse_rot(8.5 - (1.0 if frame1 else 0.0), 22.8, 2.6, 1.8, -0.1, 4, ginger_r, {})
	c.fill_ellipse_rot(20.8, 18.2, 4.6, 4.0, 0.0, 5, cream_r, {})
	c.fill_poly([Vector2(17.0, 15.8), Vector2(18.0, 12.6), Vector2(20.0, 15.2)], 6, ginger_r, {})
	c.put_px_if_part(18.2, 14.2, ear_pink, 6)
	c.fill_poly([Vector2(21.8, 15.2), Vector2(23.6, 12.6), Vector2(24.8, 15.8)], 6, ink_r, {})
	c.put_px_if_part(23.4, 14.2, ear_pink, 6)
	c.paint_spot_ramp_masked(22.2, 16.0, 2.0, 1.4, ink_r, 5)
	c.fill_ellipse_rot(19.2, 22.2, 2.2, 1.4, 0.0, 7, cream_r, {})
	c.fill_ellipse_rot(23.2, 22.2, 2.0, 1.4, 0.0, 7, cream_r, {})
	c.draw_eye(19.5, 18.0, "sleep", Color("#FFFDF6"))
	c.draw_eye(22.5, 18.0, "sleep", Color("#FFFDF6"))
	c.put_px_if_part(21.0, 20.0, nose_pink, 5)


static func render(ambient_id: String, flap_frame: int = 0, px_size: int = 32) -> Image:
	var aid := ambient_id.strip_edges().to_lower()
	var frame1 := (flap_frame % 2 == 1)
	var use_px := px_size if px_size > 0 else 32
	var c := Px.new(use_px, use_px, 32.0, 32.0)
	if aid == "ambient_calico_cat":
		_draw_calico_cat(c, frame1)
	else:
		_draw_songbird(c, aid, frame1)
	return c.finalize({"crease_parts": true})
