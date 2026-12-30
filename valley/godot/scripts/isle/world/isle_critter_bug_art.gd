extends RefCounted
class_name IsleCritterBugArt
## Refined 2.5D Side / 3/4-Side Procedural Pixel-Art Bug Renderer (all 30 Isle bugs + ambient butterflies/skimmers).
## Designed specifically for MaiValley's single front-facing ~28.5° 2D-billboard camera:
##   - Flying insects (butterflies, moths, dragonflies, bees, wasps, fireflies) fly in graceful 3/4 side profile
##     with layered near/far wings and vivid 2-frame upstroke/downstroke flight cycles.
##   - Ground & tree insects (beetles, stags, dynastid, longhorned, ladybug, crickets, mantises, cicadas,
##     snail, pill bug, tarantula) stand grounded in expressive 2.5D side / 3/4-side profiles facing right,
##     showcasing upward-curving horns, arched legs, domed glossy shells, and lively 2-frame idle/walk poses!

const Px = preload("res://scripts/isle/world/isle_critter_pixel_canvas.gd")


static func preferred_canvas_px(_bug_id: String, _for_world: bool = false) -> int:
	# Non-fish bugs render as 3D models (IsleCritterBug3D); 2D silhouette fallback stays 32x32.
	return 32


static func _draw_butterfly_or_moth(c: Px, bug_id: String, main_r: Dictionary, acc_r: Dictionary, flap: bool) -> void:
	## Authentic 2.5D side-3/4 flying Butterfly & Atlas Moth facing right:
	##   - Frame 0 (upstroke): near forewing & hindwing swept high up-back in full patterned glory,
	##     with the shaded far wing peeking cleanly behind-right for genuine 3D depth!
	##   - Frame 1 (downstroke glide): body rises slightly as near wings sweep wide down-forward and
	##     far wing tilts upward behind — natural 2.5D mid-air flutter!
	var is_moth := (bug_id == "bug_atlas_moth")
	var is_birdwing := (bug_id == "bug_queen_alexandra")
	var is_swallow := (bug_id in ["bug_tiger_butterfly", "bug_peacock_butterfly"])
	var is_emperor := (bug_id == "bug_emperor_butterfly")
	var is_monarch := (bug_id == "bug_monarch_butterfly")
	var is_paper := (bug_id == "bug_paper_kite")
	var is_common := (bug_id == "bug_common_butterfly")
	var is_yellow := (bug_id == "bug_yellow_butterfly")

	var body_r := Px.make_ramp_hex("#6E4638") if is_moth else Px.make_ramp_hex("#4E3C40")
	var wing_r := main_r
	var far_r := Px.make_ramp(main_r["sh"] as Color)
	var border_r := acc_r
	if is_emperor:
		border_r = Px.make_ramp_hex("#323E66")
	elif bug_id == "bug_peacock_butterfly":
		border_r = Px.make_ramp_hex("#2C4E48")
	elif is_moth:
		border_r = Px.make_ramp_hex("#8E4230")

	var bdy := -1.8 if flap else 0.8

	# 1. Far wing peeking behind body (matching angled butterfly wing silhouette shifted up-right for crisp 3D depth!)
	var far_pts: Array = []
	if not flap:
		# Upstroke: far forewing rises parallel just behind-right of near forewing
		far_pts = [
			Vector2(19.2, 16.6 + bdy),
			Vector2(18.6, 8.0 + bdy),
			Vector2(13.4, 5.2 + bdy),
			Vector2(11.6, 8.4 + bdy),
			Vector2(18.0, 16.4 + bdy),
		]
	else:
		# Downstroke glide: far wing spreads gracefully up-back behind thorax
		far_pts = [
			Vector2(19.0, 16.0 + bdy),
			Vector2(21.4, 9.2 + bdy),
			Vector2(16.0, 7.6 + bdy),
			Vector2(13.6, 11.2 + bdy),
			Vector2(18.4, 16.4 + bdy),
		]
	c.fill_poly(far_pts, 1, far_r, {"smooth": 1, "shade_bias": -0.10})
	if is_emperor:
		c.paint_spot_masked(16.0, (8.6 if not flap else 10.6) + bdy, 2.0, 1.6, Color("#569CE8"), 1)
	elif is_monarch or is_moth:
		c.paint_spot_masked(14.6, (7.4 if not flap else 9.6) + bdy, 1.5, 1.5, border_r["deep"] as Color, 1)

	# 2. Slender curved 3/4 side-profile body (head right, slim thorax, tapering abdomen sweeping lower-left)
	var bw := 1.9 if is_moth else 1.15
	c.draw_spine([
		Vector4(13.8, 22.6 + bdy, bw * 0.50, bw * 0.50),
		Vector4(17.0, 20.2 + bdy, bw * 0.80, bw * 0.80),
		Vector4(20.0, 18.0 + bdy, bw * 1.10, bw * 1.05),
		Vector4(22.4, 16.8 + bdy, bw * 0.85, bw * 0.85),
	], 3, body_r, {})
	if is_moth:
		c.paint_spot_masked(19.6, 17.6 + bdy, 1.6, 1.3, Color("#EFE2C8"), 3)
	c.draw_eye(22.8, 16.4 + bdy, "dot_shine", Color("#FFF6E8"))

	# Delicate airy antennae (soft lit outline via delicate=true so they NEVER clump into a club!)
	if is_moth:
		c.draw_polyline([Vector2(23.2, 15.6 + bdy), Vector2(25.4, 12.6 + bdy), Vector2(26.8, 11.4 + bdy)], 0.72, 0.35, 4, acc_r, {"flat_tone": 2, "delicate": true})
		c.draw_polyline([Vector2(23.6, 17.0 + bdy), Vector2(26.6, 16.2 + bdy), Vector2(28.0, 15.8 + bdy)], 0.65, 0.32, 4, acc_r, {"flat_tone": 2, "delicate": true})
	else:
		c.draw_polyline([Vector2(23.2, 15.4 + bdy), Vector2(25.2, 12.2 + bdy), Vector2(26.8, 10.8 + bdy)], 0.32, 0.26, 4, Px.make_ramp_hex("#8E7274", true), {"flat_tone": 2, "delicate": true})
		c.draw_polyline([Vector2(23.6, 16.8 + bdy), Vector2(26.4, 15.8 + bdy), Vector2(28.2, 15.4 + bdy)], 0.32, 0.26, 4, Px.make_ramp_hex("#8E7274", true), {"flat_tone": 2, "delicate": true})

	# 3. Foreground Near Hindwing (part 5) & Near Forewing (part 6)!
	var hw_pts: Array = []
	var fw_pts: Array = []
	if not flap:
		# FRAME 0 — Full graceful upward-swept 3/4 side butterfly silhouette!
		if is_moth:
			hw_pts = [
				Vector2(17.8, 17.8 + bdy), Vector2(8.4, 15.2 + bdy), Vector2(5.4, 19.6 + bdy),
				Vector2(8.8, 24.4 + bdy), Vector2(14.6, 22.8 + bdy), Vector2(18.6, 19.4 + bdy),
			]
			fw_pts = [
				Vector2(19.6, 17.6 + bdy), Vector2(16.6, 7.2 + bdy), Vector2(8.4, 4.8 + bdy),
				Vector2(3.4, 7.0 + bdy), Vector2(4.4, 11.4 + bdy), Vector2(8.0, 15.4 + bdy),
				Vector2(18.4, 18.6 + bdy),
			]
		elif is_birdwing:
			hw_pts = [
				Vector2(18.0, 17.8 + bdy), Vector2(9.6, 16.4 + bdy), Vector2(7.8, 21.8 + bdy),
				Vector2(12.2, 24.4 + bdy), Vector2(17.8, 20.0 + bdy),
			]
			fw_pts = [
				Vector2(19.8, 17.4 + bdy), Vector2(15.2, 7.6 + bdy), Vector2(4.4, 5.6 + bdy),
				Vector2(3.6, 9.6 + bdy), Vector2(9.2, 15.6 + bdy), Vector2(18.8, 18.6 + bdy),
			]
		elif is_swallow:
			hw_pts = [
				Vector2(18.2, 17.6 + bdy), Vector2(9.2, 15.4 + bdy), Vector2(6.8, 20.4 + bdy),
				Vector2(4.4, 25.4 + bdy), # unmistakable swallowtail streamer!
				Vector2(9.2, 23.2 + bdy), Vector2(13.6, 23.4 + bdy), Vector2(18.4, 19.6 + bdy),
			]
			fw_pts = [
				Vector2(19.8, 17.4 + bdy), Vector2(16.8, 7.6 + bdy), Vector2(8.8, 5.8 + bdy),
				Vector2(5.2, 10.0 + bdy), Vector2(8.8, 15.8 + bdy), Vector2(18.6, 18.6 + bdy),
			]
		else:
			hw_pts = [
				Vector2(18.2, 17.6 + bdy), Vector2(9.2, 15.8 + bdy), Vector2(7.0, 20.8 + bdy),
				Vector2(11.4, 24.2 + bdy), Vector2(17.8, 20.0 + bdy),
			]
			fw_pts = [
				Vector2(19.8, 17.4 + bdy), Vector2(16.8, 7.4 + bdy), Vector2(8.8, 6.0 + bdy),
				Vector2(5.2, 10.6 + bdy), Vector2(9.0, 16.0 + bdy), Vector2(18.6, 18.6 + bdy),
			]
	else:
		# FRAME 1 — Sweeping downstroke glide! Near wings angle gracefully down-outward across flank!
		if is_moth:
			hw_pts = [
				Vector2(17.6, 18.2 + bdy), Vector2(9.4, 19.8 + bdy), Vector2(7.6, 25.4 + bdy),
				Vector2(13.8, 27.6 + bdy), Vector2(18.4, 22.8 + bdy),
			]
			fw_pts = [
				Vector2(19.8, 17.6 + bdy), Vector2(10.6, 14.0 + bdy), Vector2(3.6, 16.6 + bdy),
				Vector2(3.4, 20.6 + bdy), Vector2(9.2, 23.2 + bdy), Vector2(18.8, 20.4 + bdy),
			]
		elif is_swallow:
			hw_pts = [
				Vector2(17.8, 18.2 + bdy), Vector2(10.0, 20.0 + bdy), Vector2(8.6, 25.0 + bdy),
				Vector2(5.8, 28.4 + bdy), # trailing swallowtail!
				Vector2(11.4, 26.8 + bdy), Vector2(17.8, 22.2 + bdy),
			]
			fw_pts = [
				Vector2(19.8, 17.4 + bdy), Vector2(11.4, 14.2 + bdy), Vector2(4.6, 17.2 + bdy),
				Vector2(7.8, 22.6 + bdy), Vector2(18.6, 20.4 + bdy),
			]
		else:
			hw_pts = [
				Vector2(17.8, 18.2 + bdy), Vector2(10.2, 20.0 + bdy), Vector2(9.2, 25.4 + bdy),
				Vector2(14.8, 27.0 + bdy), Vector2(18.2, 21.8 + bdy),
			]
			fw_pts = [
				Vector2(19.8, 17.4 + bdy), Vector2(11.4, 14.2 + bdy), Vector2(4.8, 17.2 + bdy),
				Vector2(7.8, 22.4 + bdy), Vector2(18.8, 20.4 + bdy),
			]

	c.fill_poly(hw_pts, 5, wing_r, {"smooth": 1 if not is_swallow else 0, "shade_bias": -0.04})
	c.fill_poly(fw_pts, 6, wing_r, {"smooth": 1, "shade_bias": 0.08})

	# 4. Crisp species markings mapped inside near forewing (part 6) & near hindwing (part 5)!
	var fy_off := (7.6 if flap else 0.0) + bdy
	var hy_off := (4.8 if flap else 0.0) + bdy
	if is_common:
		c.paint_spot_masked(7.2, 8.6 + fy_off, 2.5, 2.2, border_r["deep"] as Color, 6)
		c.paint_spot_masked(11.8, 12.2 + fy_off, 1.3, 1.3, border_r["deep"] as Color, 6)
	elif is_yellow:
		c.paint_spot_masked(7.0, 9.6 + fy_off, 2.2, 3.6, border_r["sh"] as Color, 6)
		c.paint_spot_masked(12.2, 19.6 + hy_off, 1.5, 1.4, Color("#F49C42"), 5)
	elif bug_id == "bug_tiger_butterfly":
		for bx in [8.4, 11.6, 14.8]:
			c.paint_line_masked(Vector2(bx, 6.2 + fy_off), Vector2(bx + 1.8, 15.4 + fy_off), border_r["deep"] as Color, 6, 0.50)
		c.paint_spot_masked(11.2, 20.2 + hy_off, 1.5, 1.4, Color("#4E8ED8"), 5)
		c.put_px_if_part(9.2, 21.8 + hy_off, Color("#EA5C4E"), 5)
	elif bug_id == "bug_peacock_butterfly":
		var jade_r := Px.make_ramp_hex("#6AE0B8")
		c.paint_spot_ramp_masked(11.4, 11.4 + fy_off, 4.0, 2.6, jade_r, 6)
		c.paint_spot_ramp_masked(11.6, 19.6 + hy_off, 3.0, 2.2, jade_r, 5)
		c.put_px_if_part(9.4, 21.6 + hy_off, Color("#F078BE"), 5)
	elif is_emperor:
		var shine_r := Px.make_ramp_hex("#7CD0FF")
		c.paint_spot_ramp_masked(13.2, 12.2 + fy_off, 4.4, 3.0, shine_r, 6)
		c.paint_spot_masked(6.8, 9.6 + fy_off, 2.2, 4.4, border_r["deep"] as Color, 6)
		c.put_px_if_part(7.2, 8.6 + fy_off, Color("#F8FAFC"), 6)
		c.put_px_if_part(7.6, 11.8 + fy_off, Color("#F8FAFC"), 6)
		c.paint_spot_ramp_masked(12.2, 19.4 + hy_off, 3.2, 2.2, shine_r, 5)
	elif is_monarch:
		c.paint_line_masked(Vector2(18.0, 16.6 + bdy), Vector2(7.6, 8.0 + fy_off), border_r["deep"] as Color, 6, 0.42)
		c.paint_line_masked(Vector2(18.0, 17.6 + bdy), Vector2(6.8, 12.6 + fy_off), border_r["deep"] as Color, 6, 0.42)
		c.paint_line_masked(Vector2(16.8, 18.8 + bdy), Vector2(9.2, 21.4 + hy_off), border_r["deep"] as Color, 5, 0.40)
		c.paint_spot_masked(6.6, 9.6 + fy_off, 2.0, 4.2, border_r["deep"] as Color, 6)
		c.put_px_if_part(6.8, 8.4 + fy_off, Color("#FFF8EE"), 6)
		c.put_px_if_part(7.2, 11.2 + fy_off, Color("#FFF8EE"), 6)
	elif is_paper:
		c.paint_line_masked(Vector2(18.0, 16.6 + bdy), Vector2(7.8, 8.8 + fy_off), border_r["sh"] as Color, 6, 0.36)
		for pp in [[13.2, 11.4], [9.4, 9.2], [9.6, 13.6]]:
			c.paint_spot_masked(float(pp[0]), float(pp[1]) + fy_off, 1.0, 1.0, border_r["deep"] as Color, 6)
		c.paint_spot_masked(11.6, 20.0 + hy_off, 1.1, 1.1, border_r["deep"] as Color, 5)
	elif is_birdwing:
		var gold_r := Px.make_ramp_hex("#F4CE56")
		c.paint_line_masked(Vector2(18.4, 16.2 + bdy), Vector2(5.6, 7.6 + fy_off), Color("#38423C"), 6, 0.72)
		c.paint_spot_masked(11.6, 10.6 + fy_off, 3.2, 1.8, Color("#80EEC4"), 6)
		c.paint_spot_ramp_masked(12.2, 19.8 + hy_off, 3.2, 2.4, gold_r, 5)
	elif is_moth:
		var cream_c := Color("#FAF0D6")
		c.paint_line_masked(Vector2(14.8, 9.4 + fy_off), Vector2(8.0, 14.4 + fy_off), cream_c, 6, 0.65)
		c.paint_spot_masked(11.2, 11.4 + fy_off, 1.6, 1.3, Color("#E4F4F6"), 6)
		c.paint_spot_masked(11.4, 20.0 + hy_off, 1.5, 1.3, Color("#E4F4F6"), 5)
		c.paint_spot_masked(5.4, 7.8 + fy_off, 1.4, 1.3, Color("#4A2E2E"), 6)
	else:
		c.paint_spot_masked(11.6, 10.8 + fy_off, 2.2, 2.0, acc_r["mid"] as Color, 6)
		c.paint_spot_masked(12.2, 19.6 + hy_off, 1.8, 1.6, acc_r["sh"] as Color, 5)


static func _draw_bee_or_wasp(c: Px, bug_id: String, main_r: Dictionary, acc_r: Dictionary, flap: bool) -> void:
	## Pure 2.5D hovering side-profile Honeybee & Wasp facing right!
	var is_wasp := (bug_id == "bug_wasp")
	var wing_r := Px.make_ramp_hex("#ECF8FC", true)
	var far_w := Px.make_ramp_hex("#C4DCE6", true)
	var dy_b := -1.1 if flap else 0.7

	# Far wing peeking behind thorax
	var fwy := (8.4 if flap else 11.8) + dy_b
	c.fill_ellipse_rot(19.6, fwy, 4.4 if is_wasp else 3.8, 1.9 if is_wasp else 2.2, -0.35 if flap else 0.16, 1, far_w, {})

	# Dangling insect legs underneath thorax
	var leg_y := 22.8 + dy_b
	if is_wasp:
		c.draw_polyline([Vector2(17.8, 18.6 + dy_b), Vector2(15.2, 22.6 + dy_b), Vector2(11.6, 25.4 + dy_b)], 0.55, 0.35, 2, main_r, {})
		c.draw_polyline([Vector2(20.0, 18.6 + dy_b), Vector2(19.2, 22.6 + dy_b), Vector2(18.0, 24.8 + dy_b)], 0.50, 0.35, 2, acc_r, {})
		c.draw_polyline([Vector2(22.0, 18.4 + dy_b), Vector2(23.0, 21.8 + dy_b)], 0.48, 0.35, 2, acc_r, {})
	else:
		c.draw_limb(Vector2(16.6, 20.0 + dy_b), Vector2(15.2, leg_y), 0.55, 0.38, 2, acc_r, {})
		c.draw_limb(Vector2(19.2, 20.2 + dy_b), Vector2(18.8, leg_y + 0.4), 0.55, 0.38, 2, acc_r, {})
		c.draw_limb(Vector2(21.4, 19.6 + dy_b), Vector2(22.2, leg_y - 0.6), 0.50, 0.35, 2, acc_r, {})

	if is_wasp:
		# Sleek pointed wasp stinger & curved striped abdomen + pinched thread-waist!
		c.fill_poly([Vector2(6.6, 20.6 + dy_b), Vector2(3.6, 23.0 + dy_b), Vector2(7.6, 21.8 + dy_b)], 2, acc_r, {})
		c.draw_spine([
			Vector4(6.0, 20.6 + dy_b, 1.4, 1.3),
			Vector4(9.8, 17.8 + dy_b, 3.2, 3.0),
			Vector4(13.8, 17.2 + dy_b, 2.8, 2.6),
			Vector4(16.2, 17.4 + dy_b, 1.1, 1.1),
		], 3, main_r, {})
		for sx in [8.4, 11.2, 13.8]:
			c.paint_vertical_band_masked(sx, 0.65, acc_r, 3)
		c.fill_ellipse_rot(19.8, 16.4 + dy_b, 3.4, 2.8, -0.1, 4, acc_r, {})
		c.paint_spot_masked(19.6, 15.6 + dy_b, 1.6, 1.1, main_r["lt"] as Color, 4)
		c.fill_ellipse_rot(24.4, 16.6 + dy_b, 2.6, 2.8, 0.15, 5, main_r, {})
		c.draw_eye(25.2, 16.0 + dy_b, "fierce", Color("#FFF0B8"))
		c.draw_polyline([Vector2(25.6, 14.6 + dy_b), Vector2(27.8, 12.2 + dy_b), Vector2(29.4, 13.4 + dy_b)], 0.45, 0.32, 6, acc_r, {})
	else:
		# Adorable plump fuzzy striped Honeybee!
		c.fill_poly([Vector2(7.4, 18.2 + dy_b), Vector2(4.6, 19.0 + dy_b), Vector2(7.6, 19.6 + dy_b)], 2, acc_r, {})
		c.fill_ellipse_rot(12.6, 18.2 + dy_b, 5.6, 4.4, -0.06, 3, main_r, {})
		for sx in [9.4, 12.4, 15.2]:
			c.paint_vertical_band_masked(sx, 0.72, acc_r, 3)
		# Fuzzy golden-brown thorax & round cute head!
		var fuzz_r := Px.make_ramp_hex("#8E5C32")
		c.fill_ellipse_rot(19.4, 17.2 + dy_b, 3.6, 3.6, 0.0, 4, fuzz_r, {})
		c.fill_ellipse_rot(23.8, 17.4 + dy_b, 2.8, 2.7, 0.0, 5, acc_r, {})
		c.draw_eye(24.6, 16.8 + dy_b, "cute_2x2", Color("#FFF6E6"))
		c.draw_polyline([Vector2(25.0, 15.2 + dy_b), Vector2(27.0, 12.8 + dy_b), Vector2(28.4, 13.4 + dy_b)], 0.42, 0.30, 6, acc_r, {})

	# Near translucent fluttering wing mounted on top of thorax!
	var nwy := (9.2 if flap else 13.2) + dy_b
	var nwa := (-0.52 if flap else 0.14)
	c.fill_ellipse_rot(16.6 if flap else 15.0, nwy, 5.6 if is_wasp else 4.8, 2.1 if is_wasp else 2.6, nwa, 7, wing_r, {"gloss": true})
	c.paint_line_masked(Vector2(18.6, 14.4 + dy_b), Vector2(13.2, nwy - 0.4), wing_r["sh"] as Color, 7, 0.32)


static func _draw_dragonfly(c: Px, bug_id: String, main_r: Dictionary, acc_r: Dictionary, flap: bool) -> void:
	## 2.5D Horizontal Side-3/4 Hovering Dragonfly facing right!
	## Long slender segmented horizontal abdomen trailing left, plump thorax, huge glistening compound eyes on right,
	## and twin pairs of glossy translucent veined wings stroking cleanly up/down between frames!
	var is_banded := (bug_id == "bug_banded_dragonfly")
	var is_red := (bug_id == "bug_red_dragonfly")
	var wing_r := Px.make_ramp_hex("#E6F6FC", true)
	var far_w := Px.make_ramp_hex("#B8DCEB", true)
	var body_r := main_r
	var eye_r := Px.make_ramp_hex("#60CC86") if is_banded else (Px.make_ramp_hex("#E87454") if is_red else Px.make_ramp_hex("#64C6D8"))
	var bdy := -0.9 if flap else 0.7

	# 1. Far pair of translucent wings peeking behind-right (part 1)
	if not flap:
		c.fill_ellipse_rot(21.4, 9.8 + bdy, 6.2, 1.8, -0.62, 1, far_w, {})
		c.fill_ellipse_rot(18.6, 10.6 + bdy, 5.4, 1.6, -0.78, 1, far_w, {})
	else:
		c.fill_ellipse_rot(23.8, 12.2 + bdy, 6.0, 1.6, -0.22, 1, far_w, {})
		c.fill_ellipse_rot(20.6, 13.0 + bdy, 5.2, 1.5, -0.30, 1, far_w, {})

	# 2. Tiny tucked dragonfly legs underneath thorax
	c.draw_limb(Vector2(21.0, 19.0 + bdy), Vector2(22.2, 22.0 + bdy), 0.45, 0.30, 2, acc_r, {})
	c.draw_limb(Vector2(22.6, 18.8 + bdy), Vector2(24.4, 21.6 + bdy), 0.45, 0.30, 2, acc_r, {})

	# 3. Long slender horizontal segmented abdomen stretching left to x=3.2!
	var tail_r := Px.make_ramp_hex("#443634") if is_banded else body_r
	c.draw_spine([
		Vector4(3.4, 18.2 + bdy, 0.9, 0.9),
		Vector4(8.4, 17.8 + bdy, 1.25, 1.15),
		Vector4(13.6, 17.4 + bdy, 1.45, 1.35),
		Vector4(18.6, 17.0 + bdy, 1.75, 1.60),
	], 3, tail_r, {})
	if is_banded:
		# Unmistakable bold golden-yellow tiger bands on Banded Dragonfly!
		for rx in [5.4, 8.6, 11.8, 15.0, 17.6]:
			c.paint_vertical_band_masked(rx, 0.65, main_r, 3)
	elif bug_id == "bug_darner_dragonfly":
		for rx in [6.2, 9.8, 13.4, 16.6]:
			c.paint_vertical_band_masked(rx, 0.58, acc_r, 3)
	else:
		for rx in [6.8, 10.6, 14.4]:
			c.paint_vertical_band_masked(rx, 0.40, acc_r, 3)

	# 4. Compact muscular thorax & huge shimmering compound-eye head on right!
	c.fill_ellipse_rot(21.4, 16.8 + bdy, 3.2, 2.7, -0.15, 4, acc_r if is_banded else body_r, {})
	if is_banded:
		c.paint_line_masked(Vector2(20.2, 14.8 + bdy), Vector2(21.8, 18.6 + bdy), main_r["hi"] as Color, 4, 0.65)
	c.fill_ellipse_rot(25.6, 16.4 + bdy, 2.8, 2.9, 0.1, 5, eye_r, {"gloss": true})
	c.put_px_if_part(26.4, 15.2 + bdy, Color("#FFFDF8"), 5)

	# 5. Foreground near pair of translucent veined wings (dramatic upstroke vs horizontal blur!)
	if not flap:
		c.fill_ellipse_rot(16.6, 10.2 + bdy, 7.6, 2.0, 0.56, 6, wing_r, {"gloss": true})
		c.fill_ellipse_rot(13.2, 12.0 + bdy, 6.6, 1.9, 0.42, 6, wing_r, {"gloss": true})
		c.paint_line_masked(Vector2(20.8, 14.6 + bdy), Vector2(11.2, 6.8 + bdy), wing_r["sh"] as Color, 6, 0.35)
	else:
		c.fill_ellipse_rot(15.2, 14.6 + bdy, 7.8, 1.9, 0.14, 6, wing_r, {"gloss": true})
		c.fill_ellipse_rot(12.2, 16.2 + bdy, 6.8, 1.8, 0.04, 6, wing_r, {"gloss": true})
		c.paint_line_masked(Vector2(20.8, 15.6 + bdy), Vector2(8.8, 14.4 + bdy), wing_r["sh"] as Color, 6, 0.35)


static func _draw_firefly(c: Px, main_r: Dictionary, acc_r: Dictionary, flap: bool) -> void:
	## 2.5D Side-Profile Glowing Firefly facing right with parted dark elytra, translucent flight wings & pulsing lantern tail!
	var body_r := Px.make_ramp_hex("#463E46")
	var collar_r := Px.make_ramp_hex("#DE6A5C")
	var glow_r := Px.make_ramp_hex("#F4FF8C", true)
	var wing_r := Px.make_ramp_hex("#DCEEF4", true)
	var dy := -1.0 if flap else 0.6

	# Soft pulsing lantern glow aura on tail (drawn behind tail!)
	if flap:
		c.fill_ellipse_rot(9.0, 19.6 + dy, 5.2, 4.4, 0.0, 0, Px.make_ramp_hex("#C8E874", true), {"flat_tone": 2})

	# Far lifted dark wing cover
	c.fill_ellipse_rot(19.2, (11.2 if flap else 13.6) + dy, 4.4, 1.7, -0.45 if flap else -0.15, 1, body_r, {})

	# Translucent fluttering hindwings!
	c.fill_ellipse_rot(14.8, (10.6 if flap else 14.0) + dy, 5.6, 2.0, 0.42 if flap else 0.08, 2, wing_r, {"gloss": true})

	# Firefly body + glowing chartreuse lantern abdomen on left!
	c.draw_spine([
		Vector4(8.0, 19.8 + dy, 2.4, 2.2),
		Vector4(12.8, 18.8 + dy, 2.7, 2.4),
		Vector4(17.8, 17.6 + dy, 2.6, 2.3),
		Vector4(21.8, 16.8 + dy, 2.3, 2.1),
	], 3, body_r, {})
	# Vivid glowing lantern segments at tail end!
	c.fill_ellipse_rot(9.4, 19.6 + dy, 3.6, 2.6, -0.2, 4, glow_r, {"gloss": true})
	c.put_px_if_part(8.4, 18.8 + dy, Color("#FFFFFF"), 4)
	# Rosy-coral pronotum collar & cute dark head + antennae!
	c.fill_ellipse_rot(21.0, 16.4 + dy, 2.5, 2.2, 0.0, 5, collar_r, {})
	c.fill_ellipse_rot(24.0, 16.8 + dy, 1.9, 1.8, 0.0, 6, body_r, {})
	c.draw_eye(24.6, 16.4 + dy, "dot_shine", Color("#FFF8E0"))
	c.draw_polyline([Vector2(24.8, 15.4 + dy), Vector2(27.2, 12.8 + dy)], 0.42, 0.30, 6, body_r, {})

	# Near raised wing cover angling up-back
	c.fill_ellipse_rot(16.0, (12.4 if flap else 15.0) + dy, 5.2, 2.0, 0.48 if flap else 0.18, 7, body_r, {})


static func _draw_cicada(c: Px, bug_id: String, main_r: Dictionary, acc_r: Dictionary, flap: bool) -> void:
	## 2.5D Side-3/4 Perched Cicada facing right:
	## broad hunched head with big gleaming compound eye, gripping tree legs,
	## and iconic long translucent veined roof-wings sloping backward over the body!
	var is_evening := (bug_id == "bug_evening_cicada")
	var wing_r := Px.make_ramp_hex("#D2EAE4", true) if is_evening else Px.make_ramp_hex("#C6AA86")
	var thor_r := Px.make_ramp_hex("#54886A") if is_evening else main_r
	var buzz := 0.8 if flap else 0.0

	# Grounded gripping legs along bottom (y=24.8)
	for lx in [15.4, 19.2, 22.8]:
		c.draw_polyline([Vector2(lx, 19.4), Vector2(lx + 0.6, 22.6), Vector2(lx + 1.6, 24.8)], 0.58, 0.38, 1, acc_r, {})

	# Stout tapered abdomen peeking beneath sloped roof-wings
	c.fill_ellipse_rot(13.2, 18.8 + buzz * 0.4, 5.4, 3.0, -0.10, 2, main_r, {})

	# Muscular hunched thorax & broad blunt head on right
	c.fill_ellipse_rot(19.8, 16.4, 4.4, 3.8, -0.18, 3, thor_r, {})
	c.fill_ellipse_rot(24.6, 16.2, 2.8, 3.2, 0.12, 4, main_r, {})
	if is_evening:
		c.paint_spot_masked(19.6, 15.0, 2.2, 1.4, acc_r["lt"] as Color, 3)
	else:
		c.paint_spot_masked(19.6, 15.0, 2.0, 1.4, acc_r["deep"] as Color, 3)
	# Iconic bulging side compound eye!
	c.draw_eye(25.2, 15.4, "ringed", Color("#E8F2B0") if is_evening else Color("#F6C296"))

	# Iconic long roof-like folded cicada wing sweeping diagonally back-left past abdomen!
	c.fill_poly([
		Vector2(20.6, 14.2 - buzz * 0.5),
		Vector2(14.0, 13.6 - buzz * 0.4),
		Vector2(5.2, 18.0 - buzz * 0.3),
		Vector2(3.6, 22.0),
		Vector2(9.2, 22.8),
		Vector2(17.8, 19.2),
		Vector2(21.4, 16.6),
	], 5, wing_r, {"smooth": 1, "gloss": is_evening})
	# Crisp cicada wing venation!
	var vein_c: Color = Color("#548872") if is_evening else (acc_r["deep"] as Color)
	c.paint_line_masked(Vector2(19.6, 15.4 - buzz * 0.4), Vector2(5.4, 20.6), vein_c, 5, 0.38)
	c.paint_line_masked(Vector2(17.6, 17.6), Vector2(8.6, 21.8), vein_c, 5, 0.35)
	if not is_evening:
		# Warm mottled amber patches on Oil Cicada (油蝉) opaque wings!
		c.paint_spot_masked(13.4, 16.6, 2.2, 1.5, main_r["sh"] as Color, 5)
		c.paint_spot_masked(8.4, 19.6, 1.8, 1.3, main_r["deep"] as Color, 5)


static func _draw_mantis(c: Px, is_orchid: bool, main_r: Dictionary, acc_r: Dictionary, flap: bool) -> void:
	## 2.5D Side-3/4 Poised Hunting Mantis & Orchid Mantis facing right!
	var petal_r := Px.make_ramp_hex("#FCE4EC") if is_orchid else main_r
	var leg_r := acc_r if not is_orchid else Px.make_ramp_hex("#EA9AB6")
	var sway := -1.0 if flap else 0.6

	# Far grounded middle & hind walking legs (depth-shaded!)
	c.draw_polyline([Vector2(14.4, 18.6), Vector2(11.0, 21.8), Vector2(8.8, 25.4)], 0.58, 0.38, 1, leg_r, {})
	c.draw_polyline([Vector2(17.2, 18.2), Vector2(16.6, 22.0), Vector2(15.4, 25.4)], 0.55, 0.38, 1, leg_r, {})

	# Leafy/blossom abdomen angling back-left (upturned orchid-petal curl on Orchid Mantis!)
	if is_orchid:
		c.fill_poly([
			Vector2(16.0, 18.6), Vector2(10.8, 19.4), Vector2(5.4, 16.2),
			Vector2(4.4, 12.4), Vector2(9.2, 12.6), Vector2(14.8, 16.2)
		], 3, petal_r, {"smooth": 1})
		c.paint_spot_masked(9.0, 15.8, 2.6, 1.8, acc_r["mid"] as Color, 3)
	else:
		c.fill_poly([
			Vector2(16.4, 18.6), Vector2(11.4, 16.4), Vector2(5.2, 18.4),
			Vector2(6.4, 21.6), Vector2(12.8, 21.2), Vector2(16.6, 19.6)
		], 3, main_r, {"smooth": 1})
		c.paint_line_masked(Vector2(14.8, 18.2), Vector2(6.8, 19.6), acc_r["hi"] as Color, 3, 0.38)

	# Near grounded walking legs (with wide pink-white orchid-petal leg lobes on Orchid Mantis!)
	c.draw_polyline([Vector2(13.6, 19.4), Vector2(9.6, 21.2), Vector2(6.8, 25.6)], 0.65, 0.42, 4, main_r, {})
	c.draw_polyline([Vector2(16.8, 19.0), Vector2(15.2, 22.4), Vector2(13.4, 25.6)], 0.62, 0.42, 4, main_r, {})
	if is_orchid:
		c.fill_ellipse_rot(10.0, 21.6, 2.4, 1.5, -0.5, 4, petal_r, {})
		c.fill_ellipse_rot(15.2, 22.4, 2.2, 1.4, -0.3, 4, petal_r, {})

	# Tall upright slender prothorax leaning forward-right!
	c.draw_limb(Vector2(16.4, 18.2), Vector2(21.2 + sway * 0.4, 10.6 + sway * 0.3), 1.45, 1.15, 5, main_r, {})

	# Folded praying raptorial scythe forearms raised in front!
	var elbow := Vector2(25.4 + sway * 0.5, 15.6 + sway * 0.4)
	var wrist := Vector2(27.6 + sway * 0.4, 12.2 - (1.4 if flap else 0.0))
	var tip := Vector2(28.6 + sway * 0.4, 16.4 - (1.0 if flap else 0.0))
	c.draw_limb(Vector2(20.6 + sway * 0.4, 12.2 + sway * 0.3), elbow, 1.15, 0.95, 6, petal_r if is_orchid else main_r, {})
	c.draw_limb(elbow, wrist, 1.10, 0.85, 6, petal_r if is_orchid else main_r, {})
	c.draw_limb(wrist, tip, 0.72, 0.38, 6, acc_r, {})
	if is_orchid:
		c.fill_ellipse_rot(elbow.x - 0.6, elbow.y - 0.6, 2.1, 1.4, 0.4, 6, petal_r, {})

	# Expressive tilted triangular mantis head + big bright eyes + widely spaced antennae!
	var hx := 22.0 + sway * 0.5
	var hy := 9.2 + sway * 0.3
	c.fill_poly([
		Vector2(hx - 2.2, hy - 1.6), Vector2(hx + 2.6, hy - 1.4), Vector2(hx + 0.6, hy + 2.4)
	], 7, petal_r if is_orchid else main_r, {})
	c.draw_eye(hx + 1.6, hy - 0.6, "ringed", Color("#FFF2F6") if is_orchid else Color("#EEF8C8"))
	c.draw_polyline([Vector2(hx - 0.6, hy - 1.8), Vector2(hx - 3.6, hy - 4.4)], 0.38, 0.28, 7, acc_r, {"flat_tone": 2})
	c.draw_polyline([Vector2(hx + 1.4, hy - 1.8), Vector2(hx + 4.8, hy - 4.0)], 0.38, 0.28, 7, acc_r, {"flat_tone": 2})


static func _draw_ladybug(c: Px, main_r: Dictionary, acc_r: Dictionary, flap: bool) -> void:
	## Adorable 2.5D Side-3/4 Standing Ladybug facing right on grounded tiny legs!
	## Glossy crimson dome with classic dark spots, white-cheeked black pronotum, and subtle wing-peek on Frame 1!
	var dark_r := Px.make_ramp_hex("#443438")
	var wing_r := Px.make_ramp_hex("#E8F4F8", true)
	var step := 0.8 if flap else -0.4

	# 6 tiny grounded legs walking along y=25.4
	for li in range(3):
		var lx := 11.4 + float(li) * 4.0
		var dx := step if li % 2 == 0 else -step
		c.draw_polyline([Vector2(lx, 21.8), Vector2(lx + dx, 25.2)], 0.55, 0.38, 1, dark_r, {})

	# Cute dark head & pronotum facing right with classic white cheek spots!
	c.fill_ellipse_rot(23.2, 19.6, 3.2, 3.6, 0.15, 2, dark_r, {})
	c.paint_spot_masked(22.6, 18.2, 1.3, 1.1, Color("#FAF4E8"), 2)
	c.fill_ellipse_rot(26.0, 20.6, 2.0, 1.9, 0.0, 3, dark_r, {})
	c.draw_eye(26.4, 19.8, "dot_shine", Color("#FFF6E8"))
	c.draw_polyline([Vector2(27.2, 19.4), Vector2(28.8, 17.6)], 0.42, 0.30, 3, dark_r, {})

	# Subtle dark under-belly
	c.fill_ellipse_rot(15.2, 22.0, 7.6, 2.4, 0.0, 2, dark_r, {})

	# Frame 1: clear translucent aqua-cream flight wing peeking out under lifted crimson shell!
	if flap:
		c.fill_ellipse_rot(10.2, 19.6, 5.4, 2.4, 0.18, 3, Px.make_ramp_hex("#E6F8FC", true), {"gloss": true, "delicate": true})

	# Iconic glossy hemispherical crimson elytra dome!
	var lift_y := -1.6 if flap else 0.0
	var lift_a := -0.14 if flap else 0.0
	c.fill_poly([
		Vector2(6.8, 22.0 + lift_y * 0.5),
		Vector2(7.4, 15.8 + lift_y),
		Vector2(12.2, 11.6 + lift_y),
		Vector2(18.4, 11.8 + lift_y * 0.6),
		Vector2(22.4, 16.0 + lift_y * 0.3),
		Vector2(22.4, 21.6),
		Vector2(14.6, 22.2 + lift_y * 0.2),
	], 5, main_r, {"smooth": 1, "gloss": true})
	# Classic black ladybug spots curved across the 3D dome!
	for sp in [[10.4, 18.4, 1.5], [13.2, 14.4, 1.6], [17.4, 14.8, 1.5], [16.0, 19.2, 1.6], [20.2, 18.4, 1.3]]:
		c.paint_spot_masked(float(sp[0]), float(sp[1]) + lift_y * 0.7, float(sp[2]), float(sp[2]) * 0.9, dark_r["deep"] as Color, 5)
	# Bright glossy shell highlight
	c.paint_spot_masked(13.2, 13.0 + lift_y, 2.2, 1.0, Color("#FFB8AE"), 5)
	var _unused_a := lift_a


static func _draw_cricket(c: Px, is_bell: bool, main_r: Dictionary, acc_r: Dictionary, flap: bool) -> void:
	## Pure 2.5D Side-Profile Field Cricket & Bell Cricket (铃虫) facing right!
	var body_r := Px.make_ramp_hex("#4E4246") if is_bell else main_r
	var wing_r := Px.make_ramp_hex("#BEA07C") if is_bell else Px.make_ramp(main_r["lt"] as Color)
	var leg_r := Px.make_ramp(body_r["sh"] as Color)
	var chirp := -1.6 if flap else 0.0

	# Sweeping long delicate antennae angling gracefully up-back (soft delicate stroke, never scorpion-like!)
	var ant_r := Px.make_ramp_hex("#A68C76", true) if not is_bell else Px.make_ramp_hex("#C4AC8E", true)
	c.draw_polyline([Vector2(24.2, 16.6), Vector2(20.6, 11.6), Vector2(14.8, 8.8)], 0.34, 0.25, 1, ant_r, {"flat_tone": 2, "delicate": true})
	c.draw_polyline([Vector2(25.6, 17.6), Vector2(28.8, 15.2)], 0.34, 0.25, 1, ant_r, {"flat_tone": 2, "delicate": true})

	# Twin rear sensory cerci extending left
	c.draw_limb(Vector2(8.0, 19.4), Vector2(4.2, 18.0), 0.45, 0.28, 1, acc_r, {})
	c.draw_limb(Vector2(8.0, 20.4), Vector2(4.6, 21.8), 0.45, 0.28, 1, acc_r, {})

	# Fore & mid grounded legs at y=25.6
	var st := 0.8 if flap else 0.0
	c.draw_polyline([Vector2(21.2, 20.6), Vector2(23.4 + st, 22.8), Vector2(25.0 + st, 25.6)], 0.55, 0.36, 2, leg_r, {})
	c.draw_polyline([Vector2(17.8, 20.8), Vector2(18.6 - st, 23.2), Vector2(19.6 - st, 25.6)], 0.55, 0.36, 2, leg_r, {})

	# Plump horizontal side-profile cricket body & round head!
	c.draw_spine([
		Vector4(8.0, 20.0, 2.0, 1.8),
		Vector4(13.2, 19.4, 3.0, 2.7),
		Vector4(19.0, 18.8, 3.1, 2.8),
		Vector4(23.6, 18.2, 2.5, 2.4),
	], 3, body_r, {})
	c.draw_eye(24.6, 17.6, "dot_shine", Color("#F8EED8"))

	# Singing dorsal wing cover (Bell Cricket has iconic broad pale-honey violin harp wing!)
	if is_bell:
		c.fill_poly([
			Vector2(19.6, 16.6), Vector2(15.4, 12.6 + chirp), Vector2(8.6, 13.8 + chirp),
			Vector2(7.2, 18.0 + chirp * 0.5), Vector2(15.2, 18.8), Vector2(19.8, 17.8),
		], 4, Px.make_ramp_hex("#DEC49A"), {"smooth": 1})
		c.paint_line_masked(Vector2(17.8, 15.4 + chirp * 0.4), Vector2(9.6, 15.8 + chirp * 0.7), body_r["deep"] as Color, 4, 0.35)
		c.paint_line_masked(Vector2(15.6, 13.8 + chirp * 0.7), Vector2(11.8, 17.8 + chirp * 0.4), body_r["sh"] as Color, 4, 0.32)
	else:
		c.fill_poly([
			Vector2(19.6, 16.8), Vector2(15.0, 15.2 + chirp * 0.8), Vector2(8.6, 16.8 + chirp * 0.6),
			Vector2(9.2, 19.2), Vector2(19.4, 18.4),
		], 4, wing_r, {"smooth": 1})

	# Iconic powerful Z-bent jumping hind leg in foreground!
	var knee := Vector2(11.0, 12.2 + (0.6 if flap else 0.0))
	c.draw_limb(Vector2(16.2, 20.2), knee, 1.55, 0.95, 5, body_r, {})
	c.draw_limb(knee, Vector2(6.6, 25.4), 0.85, 0.45, 5, leg_r, {})
	c.draw_limb(Vector2(6.6, 25.4), Vector2(8.8, 25.8), 0.45, 0.35, 5, leg_r, {})


static func _draw_beetle(c: Px, bug_id: String, main_r: Dictionary, acc_r: Dictionary, flap: bool) -> void:
	## 2.5D Side / 3/4-Side Grounded Beetles facing right:
	##   - Horned Dynastid (独角仙): dramatic UPWARD-CURVING Y-forked rhinoceros horn + thorax horn!
	##   - Rainbow & Golden Stags (彩虹/黄金锹甲): glistening metallic side dome + curved serrated mandibles!
	##   - Citrus Longhorned (星天牛): glossy navy-black white-starred shell + huge arched white-banded antennae!
	##   - Jewel Beetle (吉丁虫): sleek streamlined emerald-gold iridescent torpedo profile!
	var is_dynastid := (bug_id == "bug_horned_dynastid")
	var is_rainbow := (bug_id == "bug_rainbow_stag")
	var is_golden := (bug_id == "bug_golden_stag")
	var is_stag := (is_rainbow or is_golden)
	var is_longhorn := (bug_id == "bug_citrus_longhorned")
	var is_jewel := (bug_id == "bug_jewel_beetle")

	var body_r := main_r
	var leg_r := Px.make_ramp(main_r["deep"] as Color)
	var horn_r := Px.make_ramp_hex("#54322B") if is_dynastid else (Px.make_ramp_hex("#E6B83E") if is_golden else Px.make_ramp_hex("#508A78"))
	if is_longhorn:
		body_r = Px.make_ramp_hex("#3C485C")
		leg_r = Px.make_ramp_hex("#323A4A")
	elif is_golden:
		body_r = Px.make_ramp_hex("#F2C848")
		leg_r = Px.make_ramp_hex("#9E7428")

	var st := 1.0 if flap else -0.4
	var head_lift := -1.2 if flap else 0.0

	# 1. Far legs (slim recessed background legs leaving airy daylight gaps under belly!)
	for li in range(3):
		var lx := 11.4 + float(li) * 4.4
		var dx := -st * 0.7 if li % 2 == 0 else st * 0.7
		c.draw_polyline([Vector2(lx, 20.0), Vector2(lx + 0.5 + dx * 0.5, 22.8), Vector2(lx + 1.2 + dx, 25.0)], 0.42, 0.30, 1, leg_r, {"delicate": true})

	# 2. Iconic species-specific HEADGEAR / ANTENNAE in dramatic side profile!
	if is_dynastid:
		# Unmistakable UPWARD-CURVING J-shaped rhinoceros horn with Y-forked tip!
		c.draw_polyline([
			Vector2(21.4, 19.6 + head_lift * 0.4),
			Vector2(25.2, 18.0 + head_lift * 0.6),
			Vector2(27.8, 13.6 + head_lift),
			Vector2(28.0, 8.6 + head_lift),
		], 1.55, 0.85, 4, horn_r, {"gloss": true})
		# Iconic Y-fork crown prongs at horn tip!
		c.draw_limb(Vector2(27.8, 9.6 + head_lift), Vector2(25.6, 6.8 + head_lift), 0.70, 0.38, 4, horn_r, {})
		c.draw_limb(Vector2(28.0, 9.6 + head_lift), Vector2(29.8, 7.2 + head_lift), 0.70, 0.38, 4, horn_r, {})
		# Secondary smaller forward thorax horn!
		c.draw_polyline([Vector2(19.6, 13.4), Vector2(22.4, 11.4), Vector2(24.0, 11.8)], 0.95, 0.45, 4, horn_r, {})
	elif is_stag:
		# Far stag mandible peeking slightly higher behind (3/4 depth!)
		var jaw_open := 1.2 if flap else 0.0
		var reach := 1.2 if is_golden else 0.0
		c.draw_polyline([
			Vector2(21.2, 16.2 + head_lift * 0.5),
			Vector2(25.6 + reach * 0.5, 13.0 - jaw_open + head_lift),
			Vector2(29.2 + reach, 13.8 - jaw_open + head_lift),
		], 1.05, 0.52, 2, Px.make_ramp(horn_r["sh"] as Color), {})
		# Bold foreground near stag mandible curving forward with inner serrated tooth!
		c.draw_polyline([
			Vector2(21.6, 19.0 + head_lift * 0.4),
			Vector2(26.4 + reach * 0.5, 18.2 + jaw_open * 0.5 + head_lift * 0.6),
			Vector2(29.8 + reach * 0.8, 16.0 + head_lift * 0.6),
		], 1.25, 0.55, 6, horn_r, {"gloss": true})
		c.put_px(26.2 + reach * 0.4, 17.0 + head_lift * 0.5, horn_r["lt"] as Color, 6, horn_r)
	elif is_longhorn:
		# Iconic sweeping LONG WHITE-BANDED ANTENNAE arching over entire back to the left!
		var ant_sw := -1.2 if flap else 0.6
		var ant1 := [Vector2(23.8, 15.6), Vector2(24.8, 10.6 + ant_sw), Vector2(18.0, 7.6 + ant_sw), Vector2(9.2, 8.6 + ant_sw * 0.5), Vector2(4.0, 11.4)]
		var ant2 := [Vector2(24.8, 16.8), Vector2(28.0, 13.2 + ant_sw * 0.6), Vector2(29.8, 11.2 + ant_sw * 0.5)]
		c.draw_polyline(ant1, 0.65, 0.38, 2, body_r, {})
		c.draw_polyline(ant2, 0.58, 0.35, 2, body_r, {})
		# Crisp bright ivory-white banding rings along the sweeping antennae!
		for bp in [Vector2(23.4, 9.6 + ant_sw), Vector2(18.4, 7.8 + ant_sw), Vector2(13.4, 8.0 + ant_sw * 0.7), Vector2(8.2, 9.2 + ant_sw * 0.4), Vector2(27.8, 13.0 + ant_sw * 0.6)]:
			c.paint_spot_masked(bp.x, bp.y, 1.0, 1.0, Color("#F6F2E8"), 2)

	# 3. Sculpted 2.5D Domed Side-Profile Beetle Shell (Elytra + Pronotum + Head)!
	if is_jewel:
		# Sleek streamlined emerald-gold Jewel Beetle torpedo profile!
		c.fill_poly([
			Vector2(4.4, 19.4), Vector2(9.6, 14.8), Vector2(17.8, 14.4),
			Vector2(23.8, 16.0), Vector2(26.4, 18.4), Vector2(22.8, 21.4),
			Vector2(13.6, 21.8), Vector2(6.2, 21.2),
		], 3, body_r, {"smooth": 1, "gloss": true})
		# Iridescent golden-crimson racing stripe gleaming along flank!
		c.paint_line_masked(Vector2(6.6, 18.6), Vector2(22.0, 17.0), Color("#F2C450"), 3, 0.75)
		c.paint_line_masked(Vector2(8.0, 16.4), Vector2(21.4, 15.4), Color("#E66E88"), 3, 0.55)
		c.paint_line_masked(Vector2(19.6, 14.8), Vector2(19.2, 21.2), body_r["deep"] as Color, 3, 0.42)
		c.draw_eye(24.6, 17.6, "dot_shine", Color("#FFF6C8"))
	elif is_longhorn:
		# Sleek elongated starry obsidian-blue longhorned body!
		c.fill_poly([
			Vector2(5.4, 19.8), Vector2(7.6, 15.2), Vector2(14.8, 14.4),
			Vector2(20.6, 15.2), Vector2(24.4, 17.2), Vector2(24.2, 21.2),
			Vector2(15.6, 21.8), Vector2(7.4, 21.6),
		], 3, body_r, {"smooth": 1, "gloss": true})
		c.paint_line_masked(Vector2(19.6, 15.0), Vector2(19.2, 21.4), body_r["deep"] as Color, 3, 0.45)
		# Crisp ivory star speckles across wing cover!
		for st_p in [[9.4, 17.4], [12.4, 16.0], [15.4, 18.4], [12.6, 19.6], [17.4, 16.4], [18.0, 19.6]]:
			c.paint_spot_masked(float(st_p[0]), float(st_p[1]), 1.0, 0.9, Color("#FAF6EE"), 3)
		c.draw_eye(23.2, 17.6, "dot_shine", Color("#E8EEF6"))
	else:
		# Heavy glossy domed Elytra (rear shell) + sculpted Pronotum (thorax shield) + Head!
		var dome_top := 12.2 if is_dynastid else 13.6
		c.fill_poly([
			Vector2(4.6, 20.6), Vector2(5.6, 14.8), Vector2(11.4, dome_top),
			Vector2(17.4, dome_top + 1.0), Vector2(18.0, 21.4), Vector2(10.2, 22.4),
		], 3, body_r, {"smooth": 1, "gloss": true})
		# Pronotum neck shield
		c.fill_ellipse_rot(19.4, 17.4, 3.6, 4.0 if is_dynastid else 3.4, 0.15, 5, body_r, {"gloss": true})
		# Armored head
		c.fill_ellipse_rot(22.4, 18.8 + head_lift * 0.3, 2.2, 2.2, 0.0, 5, body_r, {})
		if is_rainbow:
			# Iconic iridescent Rainbow Stag sheen: emerald -> copper-rose -> golden-violet!
			c.paint_spot_ramp_masked(10.6, 15.6, 4.2, 2.4, Px.make_ramp_hex("#E67A5A"), 3)
			c.paint_spot_ramp_masked(14.8, 17.8, 3.6, 2.2, Px.make_ramp_hex("#64C6A4"), 3)
			c.paint_spot_masked(19.2, 16.4, 2.2, 2.0, Color("#F0B85A"), 5)
		elif is_golden:
			# Brilliant liquid-gold specular gleams across rounded elytra & pronotum!
			c.paint_spot_masked(11.2, 14.8, 3.4, 1.3, Color("#FFF8CE"), 3)
			c.paint_spot_masked(19.0, 15.6, 1.8, 1.1, Color("#FFF8CE"), 5)
		else:
			c.paint_spot_masked(11.2, 14.4, 3.2, 1.3, body_r["hi"] as Color, 3)
		c.draw_eye(22.8, 18.0 + head_lift * 0.3, "dot_shine", Color("#FFEED8"))

	# 4. Foreground grounded sturdy beetle legs with crisp daylight spacing along y=25.8!
	for li in range(3):
		var lx := 8.2 + float(li) * 5.6
		var dx := st if li % 2 == 0 else -st
		var knee_x := lx + (-1.6 if li == 0 else (0.2 if li == 1 else 2.2)) + dx * 0.5
		c.draw_polyline([
			Vector2(lx, 20.2), Vector2(knee_x, 22.6), Vector2(knee_x + (-1.2 if li == 0 else 1.4) + dx * 0.5, 25.8)
		], 0.65, 0.42, 7, body_r if is_golden else leg_r, {})


static func _draw_snail(c: Px, main_r: Dictionary, acc_r: Dictionary, flap: bool) -> void:
	## Pure 2.5D Side-Profile Garden Snail gliding gently right with coiled chestnut spiral shell & twin eye stalks!
	var body_r := Px.make_ramp_hex("#DCD2A8")
	var stretch := 1.0 if flap else 0.0

	# Soft extended gliding snail foot & tail on ground (y=25.6)
	c.draw_spine([
		Vector4(4.8 - stretch * 0.6, 24.4, 1.1, 1.0),
		Vector4(10.8, 24.0, 2.0, 1.6),
		Vector4(18.6, 23.4, 2.4, 2.0),
		Vector4(23.8 + stretch * 0.5, 21.8, 2.2, 2.0),
	], 2, body_r, {})

	# Cute twin upturned eye stalks + lower feeler!
	var stalk_dx := 0.8 if flap else -0.4
	c.draw_limb(Vector2(23.8 + stretch * 0.4, 20.6), Vector2(25.6 + stalk_dx, 14.4), 0.60, 0.42, 3, body_r, {})
	c.draw_limb(Vector2(25.0 + stretch * 0.4, 21.0), Vector2(27.8 + stalk_dx, 15.8), 0.58, 0.42, 3, body_r, {})
	c.fill_ellipse_rot(25.6 + stalk_dx, 14.0, 1.1, 1.1, 0.0, 4, body_r, {})
	c.fill_ellipse_rot(27.8 + stalk_dx, 15.4, 1.1, 1.1, 0.0, 4, body_r, {})
	c.put_px(25.8 + stalk_dx, 13.8, Color("#2E1F24"), 4, body_r)
	c.put_px(28.0 + stalk_dx, 15.2, Color("#2E1F24"), 4, body_r)
	c.draw_limb(Vector2(25.4 + stretch * 0.5, 22.8), Vector2(27.4 + stretch * 0.5, 24.0), 0.42, 0.30, 3, body_r, {})

	# Sculpted coiled golden-chestnut spiral shell perched on snail's back!
	c.fill_ellipse_rot(13.8, 16.6, 7.6, 7.0, -0.18, 5, main_r, {"gloss": true})
	# Crisp logarithmic spiral groove drawn inside shell!
	var spiral_pts: Array = []
	for si in range(22):
		var u := float(si) / 21.0
		var ang := u * TAU * 1.65 + 0.4
		var rad := lerpf(0.8, 6.2, u)
		spiral_pts.append(Vector2(13.4 + cos(ang) * rad, 16.4 + sin(ang) * rad * 0.92))
	for si in range(spiral_pts.size() - 1):
		c.paint_line_masked(spiral_pts[si] as Vector2, spiral_pts[si + 1] as Vector2, acc_r["deep"] as Color, 5, 0.46)
	c.paint_spot_masked(11.6, 12.6, 2.2, 1.2, main_r["hi"] as Color, 5)


static func _draw_pill_bug(c: Px, main_r: Dictionary, acc_r: Dictionary, flap: bool) -> void:
	## 2.5D Side-3/4 Armored Pill Bug (鼠妇) facing right:
	## Frame 0 = elongated grounded crawler showing 7 arched slate plates & tiny row of legs;
	## Frame 1 = curled tighter into a cute protective hunched semi-ball!
	var leg_r := Px.make_ramp_hex("#9AA2AE")
	var dark_r := Px.make_ramp(main_r["deep"] as Color)

	if not flap:
		# Tiny nimble marching legs peeking along ground (y=25.4)
		for lx in [9.4, 12.2, 15.0, 17.8, 20.6, 23.0]:
			c.draw_limb(Vector2(lx, 22.8), Vector2(lx + 0.4, 25.4), 0.48, 0.35, 1, leg_r, {})
		# Cute little head & tiny antennae facing right
		c.draw_polyline([Vector2(25.0, 21.8), Vector2(27.8, 20.6), Vector2(29.0, 22.0)], 0.42, 0.30, 2, leg_r, {})
		# Arched armored dome (side profile!)
		c.fill_poly([
			Vector2(5.2, 23.2), Vector2(6.6, 17.6), Vector2(11.8, 14.2),
			Vector2(18.6, 14.2), Vector2(24.0, 17.2), Vector2(26.2, 22.4),
			Vector2(23.6, 23.8), Vector2(8.0, 23.8),
		], 3, main_r, {"smooth": 1})
		# 7 crisp curved overlapping tergite armor plate ribs!
		for rx in [9.2, 11.8, 14.4, 17.0, 19.6, 22.2]:
			c.paint_line_masked(Vector2(rx, 14.4), Vector2(rx + 0.8, 23.2), dark_r["deep"] as Color, 3, 0.44)
			c.paint_line_masked(Vector2(rx - 0.8, 15.0), Vector2(rx, 22.4), acc_r["hi"] as Color, 3, 0.32)
		# Pale scalloped skirt edge & cute tiny bead eye
		c.paint_line_masked(Vector2(6.6, 22.8), Vector2(24.8, 22.6), acc_r["hi"] as Color, 3, 0.48)
		c.draw_eye(24.4, 20.2, "dot_shine", Color("#EEF4FA"))
	else:
		# Curled tighter in cute defensive pill arch!
		for lx in [11.6, 14.4, 17.2, 20.0]:
			c.draw_limb(Vector2(lx, 23.2), Vector2(lx, 25.2), 0.45, 0.32, 1, leg_r, {})
		c.fill_ellipse_rot(16.0, 19.2, 8.8, 7.2, 0.0, 3, main_r, {"gloss": true})
		# Curved concentric pill armor bands radiating around the curled ball!
		for ang_i in range(6):
			var a := lerpf(-2.4, -0.5, float(ang_i) / 5.0)
			c.paint_line_masked(Vector2(16.0, 24.0), Vector2(16.0 + cos(a) * 9.0, 19.4 + sin(a) * 7.6), dark_r["deep"] as Color, 3, 0.46)
		c.paint_spot_masked(14.0, 14.4, 3.2, 1.4, acc_r["hi"] as Color, 3)


static func _draw_tarantula(c: Px, main_r: Dictionary, acc_r: Dictionary, flap: bool) -> void:
	## 2.5D Side-3/4 Crouching Threat Tarantula facing right:
	## Plump fuzzy velvety abdomen + cephalothorax, twin gleaming eyes, and 8 arched fuzzy russet-banded legs
	## firmly planted in 2.5D space — Frame 1 rears its front legs & pedipalps in classic threat display!
	var fur_r := Px.make_ramp_hex("#4E3C3A")
	var far_r := Px.make_ramp_hex("#3A2C2C")
	var band_r := Px.make_ramp_hex("#D27E54")
	var rear := -2.6 if flap else 0.0

	# 1. Four far background legs peeking cleanly behind body (slim depth-shaded legs with crisp air gaps!)
	var far_legs := [
		[Vector2(14.0, 18.2), Vector2(9.2, 12.6), Vector2(4.6, 23.0)],
		[Vector2(16.2, 17.8), Vector2(14.4, 11.4), Vector2(11.4, 23.2)],
		[Vector2(18.6, 17.8), Vector2(21.4, 11.8), Vector2(24.4, 23.2)],
		[Vector2(20.4, 17.8 + rear * 0.4), Vector2(24.8, 12.0 + rear), Vector2(28.4, 18.2 + rear * 1.4)],
	]
	for fl in far_legs:
		c.draw_polyline(fl, 0.72, 0.45, 1, far_r, {"delicate": true})

	# 2. Plump velvety abdomen on left & armored cephalothorax on right!
	c.fill_ellipse_rot(11.4, 17.2, 5.2, 4.2, -0.18, 3, fur_r, {})
	c.paint_spot_masked(10.6, 15.0, 2.8, 1.5, acc_r["mid"] as Color, 3)
	c.fill_ellipse_rot(18.6, 18.4 + rear * 0.35, 4.0, 3.1, 0.14 if flap else 0.0, 4, fur_r, {})
	c.paint_spot_masked(18.4, 16.8 + rear * 0.35, 2.0, 1.2, acc_r["lt"] as Color, 4)

	# Fuzzy pedipalps & gleaming twin eyes facing right!
	c.draw_polyline([
		Vector2(21.4, 18.8 + rear * 0.4),
		Vector2(24.8, 17.6 + rear * 0.8),
		Vector2(26.8, 20.2 + rear * 1.0),
	], 0.85, 0.55, 5, fur_r, {})
	c.draw_eye(21.4, 17.2 + rear * 0.35, "dot_shine", Color("#FF8E72"))
	c.put_px(20.2, 17.4 + rear * 0.35, Color("#FF9C80"), 4, fur_r)

	# 3. Four bold foreground arched legs spread wide with crisp russet-orange knee bands & daylight gaps!
	var near_legs := [
		[Vector2(14.4, 19.2), Vector2(7.6, 13.8), Vector2(3.2, 25.8)],
		[Vector2(16.6, 19.6), Vector2(12.6, 14.8), Vector2(9.8, 26.2)],
		[Vector2(19.0, 19.6), Vector2(21.0, 15.0), Vector2(22.8, 26.2)],
		[Vector2(20.8, 19.0 + rear * 0.5), Vector2(26.0, 13.6 + rear * 1.1), Vector2(29.4, (25.2 if not flap else 16.2))],
	]
	for nl in near_legs:
		c.draw_polyline(nl, 1.00, 0.56, 6, fur_r, {})
		var knee: Vector2 = nl[1] as Vector2
		c.paint_spot_masked(knee.x, knee.y, 1.25, 1.15, band_r["lt"] as Color, 6)
		var foot: Vector2 = nl[2] as Vector2
		c.paint_spot_masked(foot.x, foot.y - 0.5, 0.9, 0.8, band_r["mid"] as Color, 6)


static func render(bug_id: String, bdef: Dictionary, flap_frame: int = 0, px_size: int = 0) -> Image:
	var bid := bug_id.strip_edges().to_lower()
	var use_px := px_size if px_size > 0 else preferred_canvas_px(bid, false)
	var c := Px.new(use_px, use_px, 32.0, 32.0)
	var main_hex := String(bdef.get("color", "#7EB884"))
	var acc_hex := String(bdef.get("accent", "#422A2D"))
	var main_c := Px.safe_col(Color.html(main_hex) if Color.html_is_valid(main_hex) else Color("#7EB884"))
	var acc_c := Px.safe_col(Color.html(acc_hex) if Color.html_is_valid(acc_hex) else Color("#422A2D"))
	var main_r := Px.make_ramp(main_c)
	var acc_r := Px.make_ramp(acc_c)
	var flap := (flap_frame % 2 == 1)

	# Direct exact-ID routing across all 30 insect species (fixes "bee" in "bug_jewel_beetle" misroute!)
	match bid:
		"bug_common_butterfly", "bug_yellow_butterfly", "bug_tiger_butterfly", "bug_peacock_butterfly", "bug_emperor_butterfly", "bug_monarch_butterfly", "bug_paper_kite", "bug_queen_alexandra", "bug_atlas_moth":
			_draw_butterfly_or_moth(c, bid, main_r, acc_r, flap)
		"bug_honeybee", "bug_wasp":
			_draw_bee_or_wasp(c, bid, main_r, acc_r, flap)
		"bug_darner_dragonfly", "bug_red_dragonfly", "bug_banded_dragonfly":
			_draw_dragonfly(c, bid, main_r, acc_r, flap)
		"bug_firefly":
			_draw_firefly(c, main_r, acc_r, flap)
		"bug_brown_cicada", "bug_evening_cicada":
			_draw_cicada(c, bid, main_r, acc_r, flap)
		"bug_mantis", "bug_orchid_mantis":
			_draw_mantis(c, bid == "bug_orchid_mantis", main_r, acc_r, flap)
		"bug_tarantula":
			_draw_tarantula(c, main_r, acc_r, flap)
		"bug_ladybug":
			_draw_ladybug(c, main_r, acc_r, flap)
		"bug_cricket", "bug_bell_cricket":
			_draw_cricket(c, bid == "bug_bell_cricket", main_r, acc_r, flap)
		"bug_snail":
			_draw_snail(c, main_r, acc_r, flap)
		"bug_pill_bug":
			_draw_pill_bug(c, main_r, acc_r, flap)
		"bug_citrus_longhorned", "bug_jewel_beetle", "bug_horned_dynastid", "bug_rainbow_stag", "bug_golden_stag":
			_draw_beetle(c, bid, main_r, acc_r, flap)
		_:
			var kind := String(bdef.get("mesh_kind", "")).strip_edges().to_lower()
			match kind:
				"butterfly": _draw_butterfly_or_moth(c, bid, main_r, acc_r, flap)
				"bee": _draw_bee_or_wasp(c, bid, main_r, acc_r, flap)
				"dragonfly": _draw_dragonfly(c, bid, main_r, acc_r, flap)
				"firefly": _draw_firefly(c, main_r, acc_r, flap)
				"cicada": _draw_cicada(c, bid, main_r, acc_r, flap)
				"mantis": _draw_mantis(c, "orchid" in bid, main_r, acc_r, flap)
				"spider": _draw_tarantula(c, main_r, acc_r, flap)
				_: _draw_beetle(c, bid, main_r, acc_r, flap)

	return c.finalize({"crease_parts": true})
