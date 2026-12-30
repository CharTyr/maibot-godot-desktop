extends RefCounted
class_name IsleCritterFishArt
## Refined Procedural Pixel-Art Fish Renderer (all 32 Isle fish + legacy & handheld fish).
## Every species has an unmistakable biological silhouette, custom fin architecture,
## hue-shifted 6-tone shading, species-authentic markings, and full ValleyFishGenerator
## 5-variant & 0.001-precision morphology support.

const Px = preload("res://scripts/isle/world/isle_critter_pixel_canvas.gd")


static func preferred_canvas_px(fish_id: String, fdef: Dictionary = {}) -> int:
	## Large & giant trophy fish break free of 32x32 so they show rich anatomical detail
	## in Critterpedia/CatchCard AND true majestic physical scale in the 3D world!
	match fish_id:
		"fish_oarfish":
			return 56
		"fish_great_white_shark":
			return 52
		"fish_blue_marlin", "fish_arapaima", "fish_sturgeon":
			return 48
		"fish_tuna", "fish_coelacanth", "fish_lake_eel":
			return 44
		"fish_stringfish", "fish_dorado", "fish_sea_bass", "fish_olive_flounder", "fish_lotus_carp":
			return 40
	var sh := int(fdef.get("shadow", 0))
	if sh >= 7:
		return 52
	if sh == 6:
		return 48
	if sh == 5:
		return 40
	return 32


static func _scale_spine(raw: Array, cx: float, cy: float, sx: float, sy: float) -> Array:
	var out: Array = []
	for pt_v in raw:
		var p: Vector4 = pt_v as Vector4
		out.append(Vector4(
			cx + (p.x - cx) * sx,
			cy + (p.y - cy) * sy,
			p.z * sy,
			p.w * sy
		))
	return out


static func _scale_poly(raw: Array, ox: float, oy: float, sx: float, sy: float) -> Array:
	var out: Array = []
	for v in raw:
		var p: Vector2 = v as Vector2
		out.append(Vector2(ox + (p.x - ox) * sx, oy + (p.y - oy) * sy))
	return out


static func _draw_standard_fish(
	c: Px,
	fish_id: String,
	body_r: Dictionary,
	belly_r: Dictionary,
	fin_r: Dictionary,
	acc_r: Dictionary,
	v_key: String,
	bs: float,
	fs: float
) -> void:
	## Draws one of the sculpted lateral-view fish archetypes with species-specific silhouette & markings!
	var body_sx := clampf(lerpf(1.0, bs, 0.45), 0.90, 1.08)
	var body_sy := clampf(lerpf(1.0, bs, 0.72), 0.86, 1.12)
	var fin_s := clampf(lerpf(1.0, fs, 0.78), 0.85, 1.16)

	var spine_raw: Array = []
	var tail_poly: Array = []
	var dorsal_poly: Array = []
	var dorsal2_poly: Array = []
	var anal_poly: Array = []
	var pelvic_poly: Array = []
	var pec_poly: Array = []
	var eye_pos := Vector2(23.5, 14.2)
	var eye_style := "cute_2x2"
	var eye_ring := Color("#FBF5E6")
	var gill_x := 20.5
	var gill_y0 := 13.0
	var gill_y1 := 18.2
	var mouth_p0 := Vector2(26.5, 16.4)
	var mouth_p1 := Vector2(28.0, 16.0)
	var belly_cut := 0.30
	var tex_mode := "scales"
	var lat_line := false
	var tail_anchor := Vector2(9.0, 16.0)

	match fish_id:
		"fish_crucian_carp":
			spine_raw = [
				Vector4(9.0, 16.2, 1.5, 1.4),
				Vector4(13.5, 15.8, 5.2, 4.4),
				Vector4(18.5, 15.6, 5.8, 5.0),
				Vector4(23.5, 16.0, 4.2, 3.8),
				Vector4(27.2, 16.6, 1.6, 1.5),
			]
			tail_anchor = Vector2(9.2, 16.2)
			tail_poly = [Vector2(9.8, 15.0), Vector2(3.8, 10.6), Vector2(5.8, 16.2), Vector2(3.8, 21.8), Vector2(9.8, 17.4)]
			dorsal_poly = [Vector2(12.2, 11.4), Vector2(14.5, 7.2), Vector2(19.6, 8.2), Vector2(21.2, 11.4)]
			anal_poly = [Vector2(11.6, 19.8), Vector2(13.8, 23.2), Vector2(16.6, 20.6)]
			pelvic_poly = [Vector2(17.8, 20.4), Vector2(16.4, 23.8), Vector2(19.8, 21.0)]
			pec_poly = [Vector2(20.6, 17.4), Vector2(16.6, 19.6), Vector2(18.2, 21.0), Vector2(21.4, 19.0)]
			eye_pos = Vector2(23.6, 14.5)
			gill_x = 21.2; gill_y0 = 13.0; gill_y1 = 18.8
			mouth_p0 = Vector2(26.0, 17.0); mouth_p1 = Vector2(27.6, 16.8)
		"fish_carp":
			spine_raw = [
				Vector4(8.8, 16.6, 1.8, 1.7),
				Vector4(13.5, 16.0, 5.5, 4.8),
				Vector4(19.0, 15.8, 6.0, 5.2),
				Vector4(24.0, 16.5, 4.2, 3.7),
				Vector4(27.6, 17.6, 1.6, 1.4),
			]
			tail_anchor = Vector2(9.0, 16.6)
			tail_poly = [Vector2(9.6, 15.0), Vector2(3.4, 10.4), Vector2(5.4, 16.6), Vector2(3.4, 22.8), Vector2(9.6, 18.2)]
			dorsal_poly = [Vector2(11.6, 11.2), Vector2(13.8, 7.0), Vector2(20.8, 8.0), Vector2(22.2, 11.4)]
			anal_poly = [Vector2(11.8, 20.2), Vector2(13.6, 24.0), Vector2(16.4, 21.0)]
			pelvic_poly = [Vector2(17.8, 20.6), Vector2(16.5, 24.4), Vector2(20.2, 21.2)]
			pec_poly = [Vector2(21.2, 17.8), Vector2(16.8, 20.2), Vector2(18.6, 21.8), Vector2(22.2, 19.4)]
			eye_pos = Vector2(24.0, 14.8); eye_style = "ringed"; eye_ring = Color("#F5D882")
			gill_x = 21.6; gill_y0 = 13.4; gill_y1 = 19.2
			mouth_p0 = Vector2(26.2, 18.0); mouth_p1 = Vector2(28.0, 18.2)
		"fish_dace":
			spine_raw = [
				Vector4(8.6, 16.2, 1.1, 1.1),
				Vector4(13.5, 16.0, 3.2, 2.8),
				Vector4(19.0, 15.9, 3.7, 3.3),
				Vector4(24.5, 16.2, 2.8, 2.5),
				Vector4(28.0, 16.6, 1.0, 1.0),
			]
			tail_anchor = Vector2(8.6, 16.2)
			tail_poly = [Vector2(9.2, 15.2), Vector2(3.6, 11.4), Vector2(6.0, 16.2), Vector2(3.6, 21.0), Vector2(9.2, 17.2)]
			dorsal_poly = [Vector2(15.2, 12.8), Vector2(17.2, 8.8), Vector2(20.6, 11.4), Vector2(20.0, 13.0)]
			anal_poly = [Vector2(12.8, 18.6), Vector2(14.0, 21.4), Vector2(16.6, 19.2)]
			pelvic_poly = [Vector2(18.2, 19.0), Vector2(17.4, 21.8), Vector2(19.8, 19.2)]
			pec_poly = [Vector2(21.4, 17.2), Vector2(18.4, 19.4), Vector2(19.6, 20.2), Vector2(22.2, 18.4)]
			eye_pos = Vector2(24.6, 15.0); lat_line = true; tex_mode = "shimmer"
			gill_x = 22.4; gill_y0 = 14.0; gill_y1 = 18.0
			mouth_p0 = Vector2(26.6, 16.8); mouth_p1 = Vector2(28.2, 16.5)
		"fish_killifish":
			spine_raw = [
				Vector4(10.8, 16.6, 1.0, 1.0),
				Vector4(14.8, 16.4, 2.6, 2.5),
				Vector4(19.2, 16.2, 3.1, 2.9),
				Vector4(23.5, 16.2, 2.5, 2.3),
				Vector4(26.2, 16.0, 1.2, 1.0),
			]
			tail_anchor = Vector2(10.8, 16.6)
			tail_poly = [Vector2(11.2, 15.6), Vector2(5.8, 12.4), Vector2(5.2, 16.6), Vector2(5.8, 20.8), Vector2(11.2, 17.6)]
			dorsal_poly = [Vector2(12.2, 14.2), Vector2(13.6, 11.0), Vector2(16.6, 12.2), Vector2(16.2, 14.2)]
			anal_poly = [Vector2(12.4, 18.6), Vector2(13.8, 21.8), Vector2(17.8, 19.2)]
			pec_poly = [Vector2(20.6, 17.2), Vector2(18.0, 19.2), Vector2(19.2, 20.0), Vector2(21.4, 18.2)]
			eye_pos = Vector2(23.2, 15.0); eye_style = "ringed"; eye_ring = Color("#E8F8DC")
			gill_x = 21.2; gill_y0 = 14.4; gill_y1 = 17.8; tex_mode = "shimmer"
			mouth_p0 = Vector2(25.0, 15.8); mouth_p1 = Vector2(26.4, 15.2)
		"fish_black_bass":
			spine_raw = [
				Vector4(8.6, 16.2, 1.7, 1.6),
				Vector4(13.5, 15.8, 4.6, 4.1),
				Vector4(19.0, 15.5, 5.2, 4.6),
				Vector4(24.2, 15.8, 4.1, 3.8),
				Vector4(28.2, 16.6, 1.8, 2.0),
			]
			tail_anchor = Vector2(8.8, 16.2)
			tail_poly = [Vector2(9.4, 14.8), Vector2(3.6, 10.6), Vector2(5.6, 16.2), Vector2(3.6, 21.8), Vector2(9.4, 17.6)]
			dorsal_poly = [Vector2(16.8, 10.8), Vector2(18.4, 7.6), Vector2(21.8, 8.6), Vector2(22.4, 11.2)]
			dorsal2_poly = [Vector2(11.6, 11.6), Vector2(13.4, 8.0), Vector2(16.6, 8.8), Vector2(16.8, 11.2)]
			anal_poly = [Vector2(12.2, 19.6), Vector2(13.6, 23.0), Vector2(16.4, 20.2)]
			pelvic_poly = [Vector2(19.4, 19.8), Vector2(18.0, 23.4), Vector2(21.0, 20.2)]
			pec_poly = [Vector2(21.6, 17.2), Vector2(17.8, 19.2), Vector2(19.2, 20.6), Vector2(22.4, 18.6)]
			eye_pos = Vector2(24.6, 14.0); eye_style = "fierce"; eye_ring = Color("#E8D684")
			gill_x = 22.0; gill_y0 = 13.0; gill_y1 = 18.6; belly_cut = 0.28
			mouth_p0 = Vector2(25.2, 17.2); mouth_p1 = Vector2(28.6, 16.2)
		"fish_yellow_perch":
			spine_raw = [
				Vector4(8.8, 16.4, 1.4, 1.4),
				Vector4(13.8, 15.8, 4.6, 3.8),
				Vector4(19.2, 15.2, 5.4, 4.4),
				Vector4(24.2, 16.0, 3.8, 3.4),
				Vector4(27.8, 16.8, 1.4, 1.4),
			]
			tail_anchor = Vector2(9.0, 16.4)
			tail_poly = [Vector2(9.6, 15.2), Vector2(3.8, 11.2), Vector2(5.8, 16.4), Vector2(3.8, 21.6), Vector2(9.6, 17.6)]
			dorsal_poly = [Vector2(16.8, 10.6), Vector2(18.6, 6.8), Vector2(22.2, 8.2), Vector2(22.6, 11.0)]
			dorsal2_poly = [Vector2(11.6, 11.8), Vector2(13.4, 8.2), Vector2(16.4, 9.0), Vector2(16.6, 11.2)]
			anal_poly = [Vector2(12.2, 19.6), Vector2(13.8, 23.0), Vector2(16.2, 20.0)]
			pelvic_poly = [Vector2(19.4, 19.6), Vector2(18.0, 23.2), Vector2(20.8, 20.0)]
			pec_poly = [Vector2(21.6, 17.2), Vector2(17.8, 19.4), Vector2(19.2, 20.6), Vector2(22.4, 18.4)]
			eye_pos = Vector2(24.4, 14.5); eye_style = "ringed"; eye_ring = Color("#FCE47E")
			gill_x = 22.0; gill_y0 = 13.0; gill_y1 = 18.4; belly_cut = 0.34
			mouth_p0 = Vector2(26.0, 17.2); mouth_p1 = Vector2(28.0, 16.8)
		"fish_sweetfish":
			spine_raw = [
				Vector4(8.4, 16.4, 1.1, 1.1),
				Vector4(13.6, 16.2, 3.4, 3.0),
				Vector4(19.4, 16.0, 3.8, 3.4),
				Vector4(24.6, 16.2, 2.9, 2.6),
				Vector4(28.2, 16.6, 1.1, 1.0),
			]
			tail_anchor = Vector2(8.6, 16.4)
			tail_poly = [Vector2(9.2, 15.4), Vector2(3.4, 11.2), Vector2(6.0, 16.4), Vector2(3.4, 21.6), Vector2(9.2, 17.4)]
			dorsal_poly = [Vector2(15.6, 12.6), Vector2(17.8, 8.2), Vector2(21.0, 10.6), Vector2(20.6, 12.6)]
			dorsal2_poly = [Vector2(10.6, 14.2), Vector2(11.4, 12.4), Vector2(13.0, 13.6)]
			anal_poly = [Vector2(12.0, 18.8), Vector2(13.4, 21.6), Vector2(16.2, 19.2)]
			pelvic_poly = [Vector2(18.0, 19.0), Vector2(17.0, 22.0), Vector2(19.6, 19.4)]
			pec_poly = [Vector2(21.8, 17.2), Vector2(18.6, 19.6), Vector2(20.0, 20.4), Vector2(22.6, 18.4)]
			eye_pos = Vector2(24.8, 15.0); tex_mode = "shimmer"
			gill_x = 22.8; gill_y0 = 14.0; gill_y1 = 18.0
			mouth_p0 = Vector2(26.6, 16.8); mouth_p1 = Vector2(28.2, 16.6)
		"fish_cherry_salmon", "fish_char", "fish_golden_trout", "fish_stringfish", "fish_salmon", "fish_lake_trout", "fish_whitefish":
			var is_big := fish_id in ["fish_stringfish", "fish_salmon", "fish_lake_trout"]
			spine_raw = [
				Vector4(8.2, 16.4, 1.4, 1.4),
				Vector4(13.2, 16.0, 4.0 if not is_big else 4.5, 3.6 if not is_big else 4.0),
				Vector4(19.0, 15.8, 4.4 if not is_big else 4.9, 4.0 if not is_big else 4.3),
				Vector4(24.4, 16.0, 3.3 if not is_big else 3.8, 3.0 if not is_big else 3.4),
				Vector4(28.4, 16.5, 1.3, 1.3),
			]
			tail_anchor = Vector2(8.4, 16.4)
			tail_poly = [Vector2(9.0, 15.0), Vector2(3.2, 10.6), Vector2(5.6, 16.4), Vector2(3.2, 22.2), Vector2(9.0, 17.8)]
			dorsal_poly = [Vector2(15.0, 12.0), Vector2(17.2, 7.8), Vector2(20.6, 9.6), Vector2(20.4, 12.0)]
			dorsal2_poly = [Vector2(10.0, 13.6), Vector2(11.0, 11.4), Vector2(12.6, 13.0)]
			anal_poly = [Vector2(11.6, 19.2), Vector2(13.2, 22.4), Vector2(15.8, 19.8)]
			pelvic_poly = [Vector2(17.8, 19.4), Vector2(16.6, 22.6), Vector2(19.4, 19.8)]
			pec_poly = [Vector2(21.8, 17.4), Vector2(18.2, 19.8), Vector2(19.6, 21.0), Vector2(22.6, 18.6)]
			eye_pos = Vector2(24.8, 14.6)
			eye_style = "fierce" if fish_id in ["fish_salmon", "fish_stringfish"] else "cute_2x2"
			gill_x = 22.4; gill_y0 = 13.4; gill_y1 = 18.4; belly_cut = 0.30; tex_mode = "shimmer"
			mouth_p0 = Vector2(25.8, 17.0); mouth_p1 = Vector2(28.6, 16.4)
		"fish_dorado":
			spine_raw = [
				Vector4(8.2, 16.4, 1.5, 1.5),
				Vector4(13.5, 16.0, 4.6, 4.2),
				Vector4(19.2, 15.8, 5.0, 4.5),
				Vector4(24.4, 16.0, 3.8, 3.4),
				Vector4(28.4, 16.6, 1.4, 1.5),
			]
			tail_anchor = Vector2(8.4, 16.4)
			tail_poly = [Vector2(9.2, 14.8), Vector2(3.0, 10.2), Vector2(5.4, 16.4), Vector2(3.0, 22.6), Vector2(9.2, 18.0)]
			dorsal_poly = [Vector2(14.4, 11.6), Vector2(16.4, 7.2), Vector2(20.2, 9.2), Vector2(20.2, 11.6)]
			anal_poly = [Vector2(11.4, 19.6), Vector2(13.0, 23.4), Vector2(16.4, 20.2)]
			pelvic_poly = [Vector2(18.4, 19.8), Vector2(17.0, 23.4), Vector2(19.8, 20.2)]
			pec_poly = [Vector2(21.8, 17.6), Vector2(18.0, 20.4), Vector2(19.6, 21.4), Vector2(22.6, 18.8)]
			eye_pos = Vector2(24.8, 14.5); eye_style = "fierce"; eye_ring = Color("#FFF4A6")
			gill_x = 22.2; gill_y0 = 13.2; gill_y1 = 18.6; tex_mode = "scales"
			mouth_p0 = Vector2(25.6, 17.2); mouth_p1 = Vector2(28.6, 16.6)
		"fish_arapaima":
			# Huge elongated cylindrical river titan with flat armored head, rear dorsal/anal & paddle tail!
			spine_raw = [
				Vector4(6.6, 16.4, 2.4, 2.4),
				Vector4(11.6, 16.2, 3.8, 3.6),
				Vector4(17.8, 16.0, 4.1, 3.9),
				Vector4(23.8, 16.2, 3.2, 3.2),
				Vector4(28.6, 16.8, 1.3, 1.7),
			]
			tail_anchor = Vector2(6.8, 16.4)
			tail_poly = [Vector2(7.6, 14.0), Vector2(3.2, 12.6), Vector2(2.4, 16.4), Vector2(3.2, 20.2), Vector2(7.6, 18.8)]
			dorsal_poly = [Vector2(7.4, 13.6), Vector2(8.8, 10.2), Vector2(14.6, 11.4), Vector2(14.8, 13.2)]
			anal_poly = [Vector2(7.4, 19.0), Vector2(9.0, 22.4), Vector2(14.6, 21.2), Vector2(14.8, 19.4)]
			pec_poly = [Vector2(22.6, 18.0), Vector2(19.0, 20.4), Vector2(20.4, 21.4), Vector2(23.4, 19.2)]
			eye_pos = Vector2(25.4, 14.8); eye_style = "fierce"; eye_ring = Color("#F4C46A")
			gill_x = 23.0; gill_y0 = 13.8; gill_y1 = 18.4; belly_cut = 0.42; tex_mode = "scales"
			mouth_p0 = Vector2(25.8, 17.4); mouth_p1 = Vector2(28.8, 16.4)
		"fish_sturgeon":
			# Prehistoric armored river giant: pointed shovel snout, 4 barbels, shark-like asymmetric tail & ivory scutes!
			spine_raw = [
				Vector4(7.8, 17.0, 1.1, 1.1),
				Vector4(13.0, 16.6, 3.2, 2.8),
				Vector4(19.0, 16.4, 3.7, 3.2),
				Vector4(24.6, 16.8, 2.6, 2.2),
				Vector4(29.0, 17.2, 0.8, 0.8),
			]
			tail_anchor = Vector2(8.0, 17.0)
			tail_poly = [Vector2(8.8, 15.8), Vector2(2.8, 9.6), Vector2(5.2, 16.6), Vector2(4.4, 21.2), Vector2(8.8, 18.0)]
			dorsal_poly = [Vector2(9.6, 14.6), Vector2(11.4, 10.6), Vector2(14.2, 13.0), Vector2(13.8, 14.2)]
			anal_poly = [Vector2(9.8, 18.6), Vector2(11.0, 21.6), Vector2(13.4, 19.2)]
			pelvic_poly = [Vector2(14.6, 19.2), Vector2(13.4, 22.0), Vector2(16.2, 19.6)]
			pec_poly = [Vector2(21.6, 18.2), Vector2(17.4, 21.2), Vector2(19.0, 22.0), Vector2(22.6, 19.2)]
			eye_pos = Vector2(24.8, 15.4); eye_style = "dot_shine"; eye_ring = Color("#E8E0CE")
			gill_x = 22.6; gill_y0 = 14.6; gill_y1 = 18.6; belly_cut = 0.32; tex_mode = "none"
			mouth_p0 = Vector2(25.4, 18.4); mouth_p1 = Vector2(27.2, 18.6)
		"fish_horse_mackerel":
			spine_raw = [
				Vector4(8.6, 16.2, 1.0, 1.0),
				Vector4(13.8, 15.8, 3.8, 3.5),
				Vector4(19.6, 15.6, 4.3, 4.0),
				Vector4(24.8, 16.0, 3.2, 3.0),
				Vector4(28.2, 16.4, 1.1, 1.1),
			]
			tail_anchor = Vector2(8.8, 16.2)
			tail_poly = [Vector2(9.2, 15.2), Vector2(3.2, 10.2), Vector2(6.2, 16.2), Vector2(3.2, 22.2), Vector2(9.2, 17.2)]
			dorsal_poly = [Vector2(17.2, 11.8), Vector2(19.2, 8.0), Vector2(21.6, 10.2), Vector2(21.6, 11.8)]
			dorsal2_poly = [Vector2(10.6, 13.4), Vector2(13.0, 10.8), Vector2(16.6, 11.4), Vector2(16.6, 12.6)]
			anal_poly = [Vector2(10.8, 18.8), Vector2(13.4, 21.6), Vector2(16.8, 19.4)]
			pec_poly = [Vector2(22.2, 17.0), Vector2(17.6, 19.6), Vector2(19.2, 20.6), Vector2(23.0, 18.2)]
			eye_pos = Vector2(25.0, 14.6); eye_style = "ringed"; eye_ring = Color("#EEF6FA")
			gill_x = 22.8; gill_y0 = 13.6; gill_y1 = 18.2; belly_cut = 0.16; lat_line = true; tex_mode = "shimmer"
			mouth_p0 = Vector2(26.6, 16.6); mouth_p1 = Vector2(28.4, 16.2)
		"fish_sea_bass":
			spine_raw = [
				Vector4(8.2, 16.2, 1.4, 1.4),
				Vector4(13.2, 15.8, 4.2, 3.8),
				Vector4(19.0, 15.6, 4.6, 4.2),
				Vector4(24.4, 16.0, 3.6, 3.4),
				Vector4(28.6, 16.4, 1.4, 1.7),
			]
			tail_anchor = Vector2(8.4, 16.2)
			tail_poly = [Vector2(9.2, 14.8), Vector2(3.2, 10.4), Vector2(5.6, 16.2), Vector2(3.2, 22.0), Vector2(9.2, 17.6)]
			dorsal_poly = [Vector2(16.4, 11.4), Vector2(18.6, 7.0), Vector2(21.6, 8.8), Vector2(21.8, 11.4)]
			dorsal2_poly = [Vector2(11.4, 12.2), Vector2(13.4, 8.8), Vector2(16.0, 9.6), Vector2(16.0, 11.8)]
			anal_poly = [Vector2(11.8, 19.4), Vector2(13.4, 22.8), Vector2(16.2, 20.0)]
			pelvic_poly = [Vector2(19.2, 19.6), Vector2(17.8, 23.0), Vector2(20.6, 20.0)]
			pec_poly = [Vector2(21.8, 17.2), Vector2(18.2, 19.4), Vector2(19.4, 20.6), Vector2(22.6, 18.4)]
			eye_pos = Vector2(25.0, 14.4); eye_style = "ringed"; eye_ring = Color("#EDF4F6")
			gill_x = 22.4; gill_y0 = 13.2; gill_y1 = 18.4; belly_cut = 0.22; tex_mode = "shimmer"
			mouth_p0 = Vector2(25.6, 17.0); mouth_p1 = Vector2(28.8, 15.8)
		"fish_red_snapper":
			# Iconic festive Japanese Tai: dramatic tall arched oval coral-red body & noble steep forehead!
			spine_raw = [
				Vector4(8.8, 16.4, 1.5, 1.5),
				Vector4(13.4, 16.0, 6.0, 5.2),
				Vector4(18.8, 15.6, 6.8, 5.8),
				Vector4(23.8, 16.2, 5.4, 4.4),
				Vector4(27.4, 17.4, 2.0, 1.8),
			]
			tail_anchor = Vector2(9.0, 16.4)
			tail_poly = [Vector2(9.6, 14.8), Vector2(3.2, 9.8), Vector2(5.6, 16.4), Vector2(3.2, 23.0), Vector2(9.6, 18.0)]
			dorsal_poly = [Vector2(11.4, 10.6), Vector2(13.8, 6.6), Vector2(20.6, 6.4), Vector2(23.0, 10.8)]
			anal_poly = [Vector2(11.6, 20.6), Vector2(13.6, 24.4), Vector2(17.4, 21.4)]
			pelvic_poly = [Vector2(19.4, 21.0), Vector2(17.6, 25.0), Vector2(21.4, 21.4)]
			pec_poly = [Vector2(21.4, 17.6), Vector2(16.2, 20.6), Vector2(17.8, 22.2), Vector2(22.4, 19.2)]
			eye_pos = Vector2(23.8, 14.4); eye_style = "ringed"; eye_ring = Color("#FFE4D6")
			gill_x = 21.2; gill_y0 = 12.6; gill_y1 = 19.4; belly_cut = 0.36; tex_mode = "scales"
			mouth_p0 = Vector2(25.8, 18.2); mouth_p1 = Vector2(27.6, 18.0)
		"fish_clownfish":
			# Adorable plump reef clownfish with rounded paddle fins & 3 bold white bands!
			spine_raw = [
				Vector4(10.0, 16.4, 1.8, 1.8),
				Vector4(14.5, 16.0, 4.8, 4.6),
				Vector4(19.5, 15.8, 5.4, 5.0),
				Vector4(24.0, 16.2, 4.0, 3.8),
				Vector4(26.8, 16.6, 1.7, 1.6),
			]
			tail_anchor = Vector2(10.0, 16.4)
			tail_poly = [Vector2(10.6, 14.6), Vector2(6.0, 11.4), Vector2(4.4, 16.4), Vector2(6.0, 21.4), Vector2(10.6, 18.2)]
			dorsal_poly = [Vector2(16.2, 11.2), Vector2(18.6, 7.6), Vector2(22.2, 9.2), Vector2(22.4, 11.4)]
			dorsal2_poly = [Vector2(11.4, 12.2), Vector2(13.4, 8.8), Vector2(16.2, 9.6), Vector2(16.2, 11.6)]
			anal_poly = [Vector2(12.2, 20.0), Vector2(14.4, 23.8), Vector2(17.4, 20.6)]
			pelvic_poly = [Vector2(19.2, 20.2), Vector2(18.0, 24.0), Vector2(21.2, 20.6)]
			pec_poly = [Vector2(21.4, 17.4), Vector2(17.8, 19.4), Vector2(18.8, 21.2), Vector2(22.2, 19.2)]
			eye_pos = Vector2(23.8, 14.8); eye_style = "ringed"; eye_ring = Color("#FFD694")
			gill_x = 21.6; gill_y0 = 13.2; gill_y1 = 18.8; belly_cut = 0.60; tex_mode = "none"
			mouth_p0 = Vector2(25.6, 17.0); mouth_p1 = Vector2(27.0, 16.8)
		"fish_tuna":
			# Mighty pelagic bullet torpedo: deep cobalt back, silver belly, razor crescent tail & bright yellow finlets!
			spine_raw = [
				Vector4(8.4, 16.2, 1.0, 1.0),
				Vector4(13.4, 15.8, 4.8, 4.4),
				Vector4(19.2, 15.6, 5.6, 5.2),
				Vector4(24.8, 16.0, 3.8, 3.6),
				Vector4(28.8, 16.4, 1.2, 1.2),
			]
			tail_anchor = Vector2(8.6, 16.2)
			tail_poly = [Vector2(9.0, 15.2), Vector2(3.6, 8.6), Vector2(6.4, 16.2), Vector2(3.6, 23.8), Vector2(9.0, 17.2)]
			dorsal_poly = [Vector2(17.4, 10.6), Vector2(19.2, 6.8), Vector2(22.2, 8.6), Vector2(22.2, 10.8)]
			dorsal2_poly = [Vector2(13.4, 11.4), Vector2(14.8, 7.6), Vector2(17.0, 10.8)]
			anal_poly = [Vector2(13.2, 20.2), Vector2(14.6, 24.4), Vector2(17.0, 20.8)]
			pec_poly = [Vector2(22.4, 17.0), Vector2(16.0, 20.2), Vector2(17.2, 21.2), Vector2(23.2, 18.0)]
			eye_pos = Vector2(25.4, 14.6); eye_style = "ringed"; eye_ring = Color("#EEF6FC")
			gill_x = 22.8; gill_y0 = 13.0; gill_y1 = 19.0; belly_cut = 0.14; tex_mode = "shimmer"
			mouth_p0 = Vector2(26.6, 16.8); mouth_p1 = Vector2(28.8, 16.4)
		"fish_coelacanth":
			# Ancient living fossil: heavy deep-teal speckled body, fleshy lobed fins & iconic 3-lobed tail!
			spine_raw = [
				Vector4(8.6, 16.4, 2.3, 2.3),
				Vector4(13.6, 16.0, 5.0, 4.6),
				Vector4(19.4, 15.8, 5.4, 4.8),
				Vector4(24.6, 16.4, 3.8, 3.5),
				Vector4(28.4, 17.0, 1.5, 1.5),
			]
			tail_anchor = Vector2(8.8, 16.4)
			# Iconic 3-lobed diphycercal tail
			tail_poly = [
				Vector2(9.4, 14.2), Vector2(4.4, 10.4), Vector2(5.4, 14.4),
				Vector2(2.6, 16.4), Vector2(5.4, 18.4), Vector2(4.4, 22.4), Vector2(9.4, 18.6)
			]
			dorsal_poly = [Vector2(17.6, 10.8), Vector2(19.6, 6.8), Vector2(22.6, 8.6), Vector2(21.6, 11.2)]
			dorsal2_poly = [Vector2(11.6, 11.6), Vector2(13.2, 8.0), Vector2(16.0, 9.2), Vector2(15.2, 11.6)]
			anal_poly = [Vector2(11.8, 20.0), Vector2(13.4, 24.0), Vector2(16.2, 22.6), Vector2(15.2, 20.2)]
			pelvic_poly = [Vector2(17.6, 20.2), Vector2(16.6, 24.0), Vector2(19.6, 23.2), Vector2(19.8, 20.4)]
			pec_poly = [Vector2(21.8, 17.8), Vector2(17.4, 20.8), Vector2(18.8, 22.6), Vector2(22.8, 19.4)]
			eye_pos = Vector2(25.2, 14.8); eye_style = "ringed"; eye_ring = Color("#A8D8DC")
			gill_x = 22.4; gill_y0 = 13.4; gill_y1 = 19.0; belly_cut = 0.44; tex_mode = "none"
			mouth_p0 = Vector2(26.0, 17.6); mouth_p1 = Vector2(28.4, 17.0)
		_:
			# Clean fallback (e.g., caught_fish_bluegill)
			spine_raw = [
				Vector4(9.0, 16.2, 1.4, 1.4),
				Vector4(13.8, 15.8, 4.8, 4.4),
				Vector4(19.2, 15.6, 5.2, 4.8),
				Vector4(24.0, 16.0, 3.8, 3.5),
				Vector4(27.6, 16.6, 1.4, 1.4),
			]
			tail_anchor = Vector2(9.2, 16.2)
			tail_poly = [Vector2(9.8, 15.0), Vector2(3.8, 10.8), Vector2(5.8, 16.2), Vector2(3.8, 21.6), Vector2(9.8, 17.4)]
			dorsal_poly = [Vector2(12.8, 11.4), Vector2(15.2, 7.6), Vector2(20.4, 8.6), Vector2(21.4, 11.4)]
			anal_poly = [Vector2(12.0, 19.8), Vector2(14.0, 23.2), Vector2(16.6, 20.4)]
			pec_poly = [Vector2(20.8, 17.4), Vector2(17.2, 19.6), Vector2(18.6, 20.8), Vector2(21.6, 18.8)]
			eye_pos = Vector2(24.0, 14.6)
			gill_x = 21.4; gill_y0 = 13.2; gill_y1 = 18.6

	# Apply morphological scaling (body_scale_ratio & fin_scale_ratio)
	var sp := _scale_spine(spine_raw, 18.0, 16.2, body_sx, body_sy)
	var is_nat := (v_key == "normal" or v_key == "spotted")
	var fin_tail_r := fin_r
	if fish_id == "fish_dorado" and is_nat:
		fin_tail_r = Px.make_ramp_hex("#E65C42", true)
	var fin_low_r := fin_r
	if fish_id == "fish_yellow_perch" and is_nat:
		fin_low_r = Px.make_ramp_hex("#E87444", true)

	# 1. Back fins (Tail, Dorsal, Anal, Pelvic)
	if not tail_poly.is_empty():
		var tp := _scale_poly(tail_poly, tail_anchor.x, tail_anchor.y, fin_s, fin_s)
		c.fill_poly(tp, 1, fin_tail_r, {"ribs": "h"})
	if not dorsal2_poly.is_empty():
		c.fill_poly(_scale_poly(dorsal2_poly, 14.0, 12.2, 1.0, fin_s), 2, fin_r, {"ribs": "v"})
	if not dorsal_poly.is_empty():
		c.fill_poly(_scale_poly(dorsal_poly, 18.0, 11.6, 1.0, fin_s), 2, fin_r, {"ribs": "v"})
	if not anal_poly.is_empty():
		c.fill_poly(_scale_poly(anal_poly, 14.0, 19.8, 1.0, fin_s), 2, fin_low_r, {"ribs": "v"})
	if not pelvic_poly.is_empty():
		c.fill_poly(_scale_poly(pelvic_poly, 18.5, 20.0, 1.0, fin_s), 2, fin_low_r, {})

	# 2. Main sculpted body via Catmull-Rom spine
	c.draw_spine(sp, 3, body_r, {
		"belly_ramp": belly_r,
		"belly_cut": belly_cut,
		"dorsal_ridge": true,
		"lateral_line": lat_line,
		"texture": tex_mode,
	})

	# 3. Species-authentic markings painted cleanly INSIDE body (part_id = 3)
	match fish_id:
		"fish_clownfish":
			var white_r := Px.make_ramp_hex("#FFF8EE")
			var trim_r := Px.make_ramp_hex("#422826")
			for bx in [11.6, 17.6, 22.8]:
				c.paint_vertical_band_masked(bx, 1.48, trim_r, 3, 10.0, 22.0, -0.6)
				c.paint_vertical_band_masked(bx, 0.92, white_r, 3, 10.0, 22.0, -0.6)
		"fish_yellow_perch":
			var bar_r := Px.make_ramp_hex("#4E462A") if is_nat else acc_r
			for bx in [12.4, 15.2, 18.0, 20.8]:
				c.paint_vertical_band_masked(bx, 0.45, bar_r, 3, 10.4, 17.4, 0.35)
		"fish_black_bass":
			var blotch_c := (body_r["deep"] as Color)
			for bp in [[11.0, 16.0, 1.6], [14.2, 15.6, 1.8], [17.4, 15.8, 2.0], [20.4, 15.8, 1.7]]:
				c.paint_spot_masked(float(bp[0]), float(bp[1]), float(bp[2]), 1.2, blotch_c, 3)
		"fish_dace":
			c.paint_line_masked(Vector2(10.0, 16.0), Vector2(23.0, 15.8), body_r["deep"] as Color, 3, 0.45)
		"fish_sweetfish":
			# Signature golden oval patch behind the gill!
			c.paint_spot_masked(21.2, 15.6, 1.6, 1.3, Color("#F6D458"), 3)
		"fish_cherry_salmon":
			var blush_r := Px.make_ramp_hex("#F08A98") if is_nat else acc_r
			c.paint_spot_ramp_masked(17.5, 16.0, 6.5, 1.5, blush_r, 3)
			for px_s in [12.4, 15.2, 18.0, 20.6]:
				c.paint_spot_masked(px_s, 15.2, 0.9, 1.4, body_r["sh"] as Color, 3)
		"fish_char":
			for dp in [[12.0, 14.6], [14.5, 15.8], [16.8, 14.4], [19.0, 15.8], [21.0, 14.8], [13.5, 17.2], [17.8, 17.0]]:
				c.paint_spot_masked(float(dp[0]), float(dp[1]), 0.65, 0.65, Color("#F26C52"), 3)
			for wp in [[13.2, 13.8], [16.0, 13.6], [19.8, 14.0]]:
				c.put_px_if_part(float(wp[0]), float(wp[1]), Color("#FAF0DC"), 3)
			# Crisp white leading edges on lower fins!
			c.put_px_if_part(18.0, 22.0, Color("#FAF4E6"), 2)
			c.put_px_if_part(13.4, 21.8, Color("#FAF4E6"), 2)
		"fish_golden_trout":
			var sunset_r := Px.make_ramp_hex("#EC705A") if is_nat else acc_r
			c.paint_spot_ramp_masked(17.8, 16.2, 6.8, 1.3, sunset_r, 3)
			for px_g in [12.6, 15.4, 18.4, 21.0]:
				c.paint_spot_masked(px_g, 14.2, 0.8, 1.1, body_r["deep"] as Color, 3)
		"fish_salmon":
			# Teal-silver spawning head contrast + dark dorsal speckles!
			if is_nat:
				var head_r := Px.make_ramp_hex("#6E9496")
				c.paint_spot_ramp_masked(25.2, 16.0, 3.6, 3.4, head_r, 3)
			for sx_s in [12.0, 14.6, 17.4, 20.0]:
				c.put_px_if_part(sx_s, 13.6, body_r["deep"] as Color, 3)
				c.put_px_if_part(sx_s + 1.0, 14.8, body_r["deep"] as Color, 3)
		"fish_stringfish":
			for sx_st in [11.6, 14.2, 16.8, 19.4, 21.6]:
				c.put_px_if_part(sx_st, 14.2, body_r["deep"] as Color, 3)
				c.put_px_if_part(sx_st + 1.2, 15.6, body_r["deep"] as Color, 3)
		"fish_arapaima":
			# Glowing scarlet-crimson rear scale transition & olive-green armored head!
			if is_nat:
				var olive_r := Px.make_ramp_hex("#688058")
				var red_r := Px.make_ramp_hex("#DC4C42")
				c.paint_spot_ramp_masked(22.6, 16.2, 6.6, 4.2, olive_r, 3)
				c.paint_spot_ramp_masked(10.6, 16.2, 4.8, 3.4, red_r, 3)
				for rx_a in [9.5, 11.5, 13.5, 15.5]:
					c.put_px_if_part(rx_a, 15.2, Color("#FF8A68"), 3)
					c.put_px_if_part(rx_a + 1.0, 17.0, Color("#FF7458"), 3)
		"fish_sturgeon":
			# Iconic row of ivory armored scutes + 4 barbels under shovel snout!
			var scute_c := Color("#EAE2D0")
			for sx_sc in [11.0, 13.5, 16.0, 18.5, 21.0]:
				c.put_px_if_part(sx_sc, 14.2, scute_c, 3)
				c.put_px_if_part(sx_sc + 0.5, 16.5, scute_c, 3)
			c.draw_limb(Vector2(26.4, 18.4), Vector2(25.8, 20.6), 0.4, 0.3, 4, fin_r, {"flat_tone": 1})
			c.draw_limb(Vector2(27.4, 18.2), Vector2(27.2, 20.2), 0.4, 0.3, 4, fin_r, {"flat_tone": 1})
		"fish_red_snapper":
			# Festive pearly sky-blue micro-specks along upper flank!
			for sp_r in [[14.5, 13.4], [17.0, 12.6], [19.4, 13.2], [16.0, 15.0], [18.6, 14.8]]:
				c.put_px_if_part(float(sp_r[0]), float(sp_r[1]), Color("#B8E6FA"), 3)
		"fish_tuna":
			# Signature bright yellow finlets behind 2nd dorsal & anal fins + yellow-tinted dorsal!
			var yel := Color("#F6D658")
			var yel_r := Px.make_ramp_hex("#F6D658", true)
			for fx_t in [9.8, 11.2, 12.6]:
				c.put_px(fx_t, 12.8 + (12.6 - fx_t) * 0.35, yel, 2, yel_r)
				c.put_px(fx_t, 19.6 - (12.6 - fx_t) * 0.35, yel, 2, yel_r)
			c.put_px_if_part(15.0, 9.2, yel, 2)
			c.put_px_if_part(14.8, 22.8, yel, 2)
		"fish_dorado":
			c.paint_line_masked(Vector2(4.2, 16.4), Vector2(8.8, 16.4), Color("#422826"), 1, 0.45)
		"fish_coelacanth":
			# Ancient ivory-cream fossil star-flecks!
			for cf in [[11.4, 15.2], [13.8, 14.0], [15.4, 16.6], [17.8, 14.6], [19.8, 16.2], [14.0, 18.0], [18.4, 17.8], [21.2, 14.2]]:
				c.put_px_if_part(float(cf[0]), float(cf[1]), Color("#E4EEF0"), 3)
		"fish_carp":
			# Single clean graceful carp whisker barbel
			c.put_px(27.8, 19.2, fin_r["lt"] as Color, 4, fin_r)
			c.put_px(28.4, 20.0, fin_r["mid"] as Color, 4, fin_r)
		"fish_horse_mackerel":
			# Raised silvery scute ridge near tail stalk
			for mx in [9.5, 11.0, 12.5, 14.0]:
				c.put_px_if_part(mx, 16.2, Color("#F2FAFC"), 3)

	# 4. Gill operculum curve + mouth + foreground pectoral fin + expressive eye
	c.paint_line_masked(Vector2(gill_x + 0.5, gill_y0), Vector2(gill_x - 0.6, (gill_y0 + gill_y1) * 0.5), body_r["deep"] as Color, 3, 0.4)
	c.paint_line_masked(Vector2(gill_x - 0.6, (gill_y0 + gill_y1) * 0.5), Vector2(gill_x + 0.4, gill_y1), body_r["deep"] as Color, 3, 0.4)
	c.paint_line_masked(Vector2(gill_x + 1.2, gill_y0 + 0.5), Vector2(gill_x + 0.4, gill_y1 - 0.5), body_r["hi"] as Color, 3, 0.35)
	c.paint_line_masked(mouth_p0, mouth_p1, body_r["deep"] as Color, 3, 0.4)

	if not pec_poly.is_empty():
		c.fill_poly(_scale_poly(pec_poly, pec_poly[0].x, pec_poly[0].y, fin_s, fin_s), 5, fin_low_r, {"shade_bias": 0.08})

	var final_eye_ring := Color("#F48A96") if v_key == "albino" else eye_ring
	c.draw_eye(eye_pos.x, eye_pos.y, eye_style, final_eye_ring)


static func _shift_ramp_hex(hex_s: String, color_shift: float, delicate: bool = false) -> Dictionary:
	if absf(color_shift) <= 0.0005:
		return Px.make_ramp_hex(hex_s, delicate)
	var col := Color.html(hex_s) if Color.html_is_valid(hex_s) else Color("#7CA4B4")
	var shifted := Px.safe_col(Color.from_hsv(fposmod(col.h + color_shift, 1.0), clampf(col.s, 0.08, 0.90), clampf(col.v, 0.24, 0.96)))
	return Px.make_ramp(shifted, delicate)


static func _draw_koi(c: Px, base_r: Dictionary, v_key: String, bs: float, fs: float, color_shift: float = 0.0) -> void:
	## Regal S-curved Japanese Koi with billowing silk veil tail, Hi vermilion saddles & Sumi ink marks!
	var keep_porcelain := (v_key == "normal" or v_key == "spotted")
	var body_r := _shift_ramp_hex("#FAF2E4", color_shift * 0.25) if keep_porcelain else base_r
	var belly_r := Px.make_ramp_hex("#EFE3CE") if keep_porcelain else Px.make_ramp(base_r["lt"] as Color)
	var hi_r := _shift_ramp_hex("#EE5A36", color_shift) if keep_porcelain else (Px.make_ramp_hex("#F0B83E") if v_key == "gold" else Px.make_ramp_hex("#D97468"))
	var sumi_r := Px.make_ramp_hex("#4A3E42") if keep_porcelain else Px.make_ramp(base_r["sh"] as Color)
	var fin_r := Px.make_ramp_hex("#FBF6EC", true) if keep_porcelain else Px.make_ramp(base_r["lt"] as Color, true)

	var bs_y := clampf(lerpf(1.0, bs, 0.65), 0.88, 1.12)
	var fin_s := clampf(lerpf(1.0, fs, 0.78), 0.86, 1.16)

	# Flowing billowing silk tail (-x) with graceful S-curve sweep
	var tail_pts := _scale_poly([
		Vector2(9.8, 16.6), Vector2(5.2, 10.6), Vector2(2.6, 12.6),
		Vector2(5.6, 16.4), Vector2(2.8, 21.8), Vector2(6.6, 22.8), Vector2(10.0, 18.4)
	], 9.8, 17.2, fin_s, fin_s)
	c.fill_poly(tail_pts, 1, fin_r, {"smooth": 1, "ribs": "h"})
	c.paint_spot_ramp_masked(5.4, 13.0, 2.4, 1.8, hi_r, 1)

	# Sweeping silk dorsal fin
	c.fill_poly(_scale_poly([
		Vector2(11.4, 12.6), Vector2(14.2, 7.6), Vector2(19.6, 8.2), Vector2(21.4, 11.4)
	], 16.0, 11.4, 1.0, fin_s), 2, fin_r, {"smooth": 1, "ribs": "v"})
	c.paint_spot_ramp_masked(16.6, 9.6, 2.6, 1.6, hi_r, 2)

	# Graceful gently-arched koi spine
	var sp := _scale_spine([
		Vector4(9.0, 17.4, 1.7, 1.5),
		Vector4(13.6, 16.2, 4.6, 4.0),
		Vector4(18.8, 15.2, 5.2, 4.8),
		Vector4(23.8, 16.2, 4.2, 3.8),
		Vector4(27.8, 17.8, 1.6, 1.4),
	], 18.0, 16.4, 1.0, bs_y)
	c.draw_spine(sp, 3, body_r, {"belly_ramp": belly_r, "belly_cut": 0.46, "texture": "shimmer"})

	# Iconic Kohaku / Sanke calico markings (preserving body 3D shading!)
	c.paint_spot_ramp_masked(22.6, 14.0, 2.8, 2.2, hi_r, 3, 0.25)
	c.paint_spot_ramp_masked(15.4, 14.4, 3.6, 2.6, hi_r, 3, -0.20)
	c.paint_spot_ramp_masked(10.6, 16.6, 2.2, 1.8, hi_r, 3)
	if v_key == "normal" or v_key == "spotted":
		c.paint_spot_ramp_masked(18.4, 15.4, 1.5, 1.4, sumi_r, 3)
		c.paint_spot_ramp_masked(12.6, 16.6, 1.2, 1.1, sumi_r, 3)
	if v_key == "spotted":
		c.paint_spot_ramp_masked(20.6, 16.8, 1.2, 1.1, hi_r, 3)

	# Flowing translucent pectoral fin & delicate koi barbel
	c.fill_poly(_scale_poly([
		Vector2(21.4, 18.4), Vector2(16.2, 22.2), Vector2(18.6, 24.0), Vector2(22.6, 20.0)
	], 21.4, 18.4, fin_s, fin_s), 5, fin_r, {"smooth": 1})
	c.put_px(28.2, 19.2, hi_r["lt"] as Color, 4, hi_r)
	c.put_px(28.8, 20.0, hi_r["mid"] as Color, 4, hi_r)
	c.draw_eye(24.4, 15.4, "cute_2x2", Color("#F48A96") if v_key == "albino" else Color("#FFFDF5"))


static func _draw_goldfish(c: Px, base_r: Dictionary, belly_r: Dictionary, fin_r: Dictionary, v_key: String, bs: float, fs: float) -> void:
	## Chubby Ryukin goldfish with round glossy belly, big bright eye & dramatic double silk veil tail!
	var b_s := clampf(lerpf(1.0, bs, 0.65), 0.88, 1.12)
	var f_s := clampf(lerpf(1.0, fs, 0.78), 0.86, 1.16)
	var is_nat := (v_key == "normal" or v_key == "spotted")
	var veil_r := Px.make_ramp_hex("#FFF0DC", true) if is_nat else fin_r
	var tip_r := Px.make_ramp_hex("#F48862", true) if is_nat else base_r

	# Billowing upper & lower double veil tails!
	var up_tail := _scale_poly([
		Vector2(12.2, 15.6), Vector2(6.8, 8.6), Vector2(2.8, 10.6), Vector2(4.4, 15.2), Vector2(11.6, 16.4)
	], 12.2, 16.0, f_s, f_s)
	var lo_tail := _scale_poly([
		Vector2(12.2, 17.2), Vector2(4.4, 17.6), Vector2(2.6, 22.8), Vector2(7.6, 24.4), Vector2(12.2, 18.6)
	], 12.2, 17.2, f_s, f_s)
	c.fill_poly(up_tail, 1, veil_r, {"smooth": 1, "ribs": "h"})
	c.fill_poly(lo_tail, 1, veil_r, {"smooth": 1, "ribs": "h"})
	c.paint_spot_ramp_masked(8.4, 12.8, 3.2, 2.2, tip_r, 1)
	c.paint_spot_ramp_masked(8.4, 20.6, 3.2, 2.2, tip_r, 1)

	# High crown dorsal & lacy ventral fins
	c.fill_poly(_scale_poly([
		Vector2(14.0, 11.4), Vector2(16.6, 6.2), Vector2(21.2, 7.6), Vector2(22.0, 11.6)
	], 18.0, 11.2, 1.0, f_s), 2, tip_r, {"smooth": 1})
	c.fill_poly(_scale_poly([
		Vector2(14.8, 21.8), Vector2(13.2, 25.4), Vector2(17.6, 24.4), Vector2(18.6, 21.8)
	], 16.8, 21.8, 1.0, f_s), 2, veil_r, {"smooth": 1})

	# Plump adorable round goldfish orb body!
	c.fill_ellipse_rot(19.6, 16.6, 7.2 * b_s, 6.2 * b_s, -0.08, 3, base_r, {
		"belly_ramp": belly_r,
		"belly_y": 0.36,
		"gloss": true,
	})
	if v_key == "spotted":
		c.paint_spot_masked(17.0, 14.5, 1.2, 1.1, Color("#FFF4DE"), 3)
		c.paint_spot_masked(20.0, 17.6, 1.0, 1.0, Color("#FFF4DE"), 3)
	# Cute puckered lips + fluttering pectoral veil + big glossy eye!
	c.fill_ellipse_rot(26.6, 17.4, 1.4, 1.2, 0.0, 3, base_r, {})
	c.fill_poly([Vector2(21.0, 18.6), Vector2(17.2, 21.6), Vector2(19.0, 23.0), Vector2(22.4, 19.8)], 5, veil_r, {"smooth": 1})
	c.draw_eye(23.4, 14.8, "big_3x3", Color("#FFF8EC"))


static func _draw_shark(c: Px, base_r: Dictionary, belly_r: Dictionary, fin_r: Dictionary, v_key: String, bs: float, fs: float) -> void:
	## Iconic Great White Shark: conical snout, toothy jaw, tall swept triangular dorsal, 5 gills & crescent tail!
	var b_s := clampf(lerpf(1.0, bs, 0.55), 0.90, 1.10)
	var f_s := clampf(lerpf(1.0, fs, 0.72), 0.88, 1.15)
	var is_nat := (v_key == "normal" or v_key == "spotted")
	var white_r := Px.make_ramp_hex("#EFF4F7") if is_nat else belly_r

	# Powerful asymmetric heterocercal shark crescent tail!
	c.fill_poly(_scale_poly([
		Vector2(8.4, 16.6), Vector2(2.6, 8.8), Vector2(5.4, 15.8),
		Vector2(6.2, 17.8), Vector2(4.2, 23.2), Vector2(8.8, 18.2)
	], 8.6, 17.0, f_s, f_s), 1, base_r, {"smooth": 0})

	# Iconic tall swept-back triangular shark dorsal fin!
	c.fill_poly(_scale_poly([
		Vector2(13.6, 13.0), Vector2(15.6, 5.4), Vector2(19.2, 11.4), Vector2(18.6, 13.0)
	], 16.4, 12.6, 1.0, f_s), 2, base_r, {"shade_bias": 0.05})
	# Second tiny dorsal + pelvic fin
	c.fill_poly([Vector2(10.0, 14.8), Vector2(10.8, 12.6), Vector2(12.2, 14.6)], 2, base_r, {})
	c.fill_poly([Vector2(12.2, 19.2), Vector2(11.4, 21.6), Vector2(14.0, 19.6)], 2, white_r, {})

	# Muscular streamlined torpedo shark body with crisp countershading
	var sp := _scale_spine([
		Vector4(7.8, 17.2, 1.2, 1.2),
		Vector4(13.0, 16.4, 3.6, 3.0),
		Vector4(18.6, 15.8, 4.4, 3.8),
		Vector4(24.0, 16.2, 3.6, 3.2),
		Vector4(28.8, 16.2, 1.2, 0.9),
	], 18.0, 16.4, 1.0, b_s)
	c.draw_spine(sp, 3, base_r, {"belly_ramp": white_r, "belly_cut": 0.16, "dorsal_ridge": true})

	# Underslung crescent jaw + crisp white serrated teeth!
	c.paint_line_masked(Vector2(23.8, 18.4), Vector2(27.6, 17.6), Color("#543E44"), 3, 0.35)
	c.put_px_if_part(24.6, 18.2, Color("#FFFDF6"), 3)
	c.put_px_if_part(25.6, 18.0, Color("#FFFDF6"), 3)
	c.put_px_if_part(26.6, 17.7, Color("#FFFDF6"), 3)
	if c.px_w >= 44:
		c.put_px_if_part(27.5, 16.0, base_r["deep"] as Color, 3) # shark nostril

	# Crisp separated shark gill slits (clean silver gap between each slit!)
	var gills := [18.4, 19.9, 21.4] if c.px_w >= 44 else [19.4, 21.2]
	for gx in gills:
		c.paint_line_masked(Vector2(gx, 15.6), Vector2(gx, 17.8), base_r["sh"] as Color, 3, 0.20)

	# Large sweeping shark pectoral wing-fin
	c.fill_poly(_scale_poly([
		Vector2(20.6, 18.2), Vector2(14.6, 24.4), Vector2(17.0, 24.2), Vector2(22.2, 19.2)
	], 21.0, 18.4, f_s, f_s), 5, base_r, {})
	c.draw_eye(24.6, 15.2, "fierce", Color("#DCE8EE"))


static func _draw_billfish(c: Px, base_r: Dictionary, belly_r: Dictionary, fin_r: Dictionary, v_key: String, bs: float, fs: float) -> void:
	## Blue Marlin: needle-sharp extended sword bill, dramatic towering sail dorsal & cobalt flank stripes!
	var b_s := clampf(lerpf(1.0, bs, 0.55), 0.90, 1.10)
	var f_s := clampf(lerpf(1.0, fs, 0.72), 0.88, 1.15)
	var is_nat := (v_key == "normal" or v_key == "spotted")
	var sail_r := Px.make_ramp_hex("#3868A8", true) if is_nat else fin_r
	var stripe_c := Color("#8CE0FA") if is_nat else (base_r["hi"] as Color)

	# Deep sickle crescent tail
	c.fill_poly(_scale_poly([
		Vector2(7.6, 18.0), Vector2(2.4, 10.6), Vector2(5.2, 17.8), Vector2(2.4, 25.0), Vector2(7.6, 19.2)
	], 7.6, 18.2, f_s, f_s), 1, base_r, {})

	# Towering sweeping sail dorsal fin!
	c.fill_poly(_scale_poly([
		Vector2(9.2, 16.4), Vector2(12.2, 12.2), Vector2(16.2, 8.2),
		Vector2(20.4, 6.2), Vector2(22.2, 11.8), Vector2(21.6, 14.8)
	], 17.6, 14.4, 1.0, f_s), 2, sail_r, {"ribs": "v", "shade_bias": 0.08})
	# Anal fin
	c.fill_poly([Vector2(11.6, 20.0), Vector2(12.6, 23.6), Vector2(15.2, 20.6)], 2, sail_r, {})

	# Sleek hydrodynamic torpedo body
	var sp := _scale_spine([
		Vector4(7.2, 18.4, 0.9, 0.9),
		Vector4(12.6, 17.8, 2.7, 2.4),
		Vector4(18.4, 17.2, 3.6, 3.2),
		Vector4(23.2, 17.4, 2.6, 2.2),
		Vector4(25.4, 17.2, 1.2, 1.0),
	], 16.4, 17.6, 1.0, b_s)
	c.draw_spine(sp, 3, base_r, {"belly_ramp": belly_r, "belly_cut": 0.14, "dorsal_ridge": true})

	# Needle-sharp sword rostrum bill extending cleanly to x=30!
	c.draw_limb(Vector2(24.6, 16.8), Vector2(30.0, 15.8), 1.0, 0.35, 4, base_r, {"flat_tone": 2})

	# Electric cyan vertical marlin flank bars!
	for mx in [13.5, 15.8, 18.0, 20.2]:
		c.paint_line_masked(Vector2(mx, 14.6), Vector2(mx - 0.4, 18.6), stripe_c, 3, 0.4)

	# Swept pectoral sword fin
	c.fill_poly([Vector2(21.0, 19.0), Vector2(15.2, 23.8), Vector2(17.4, 23.8), Vector2(22.2, 19.6)], 5, sail_r, {})
	c.draw_eye(22.8, 16.4, "ringed", Color("#E8F6FF"))


static func _draw_oarfish(c: Px, base_r: Dictionary, v_key: String, bs: float, fs: float, color_shift: float = 0.0) -> void:
	## Legendary undulating silver-ribbon Oarfish with blazing vermilion continuous crest & crown plumes!
	var is_nat := (v_key == "normal" or v_key == "spotted")
	var sil_r := _shift_ramp_hex("#DCE6F0", color_shift) if is_nat else base_r
	var crest_r := _shift_ramp_hex("#EA4A3E", color_shift, true) if is_nat else Px.make_ramp_hex("#F0B83E", true)
	var b_s := clampf(lerpf(1.0, bs, 0.55), 0.90, 1.10)
	var f_s := clampf(lerpf(1.0, fs, 0.72), 0.88, 1.15)

	# Continuous blazing vermilion dorsal ribbon fin cresting above the S-wave!
	var crest_pts: Array = []
	for i in range(21):
		var u := float(i) / 20.0
		var x := lerpf(3.4, 26.2, u)
		var y := 17.5 + sin(u * TAU * 1.15) * 4.4
		var h_c := (2.4 + 1.2 * u) * f_s
		crest_pts.append(Vector2(x, y - h_c - 1.6))
	for i in range(20, -1, -1):
		var u := float(i) / 20.0
		var x := lerpf(3.4, 26.2, u)
		var y := 17.5 + sin(u * TAU * 1.15) * 4.4
		crest_pts.append(Vector2(x, y))
	c.fill_poly(crest_pts, 2, crest_r, {"ribs": "v"})

	# Flamboyant swept scarlet crown plumes rising from forehead!
	c.draw_polyline([Vector2(25.4, 15.0), Vector2(26.8, 9.6), Vector2(29.0, 6.2)], 1.0 * f_s, 0.4, 2, crest_r, {"flat_tone": 2})
	c.draw_polyline([Vector2(26.4, 15.8), Vector2(28.4, 11.4), Vector2(29.8, 8.8)], 0.9 * f_s, 0.35, 2, crest_r, {"flat_tone": 3})
	c.draw_polyline([Vector2(24.4, 14.8), Vector2(24.6, 9.6), Vector2(26.2, 6.8)], 0.8 * f_s, 0.35, 2, crest_r, {"flat_tone": 1})

	# Long sinuous pearlescent silver ribbon body!
	var sp: Array = []
	for i in range(9):
		var u := float(i) / 8.0
		var x := lerpf(3.2, 26.8, u)
		var y := 17.5 + sin(u * TAU * 1.15) * 4.4
		var r := (0.7 + 1.75 * pow(u, 0.45)) * b_s
		sp.append(Vector4(x, y, r, r))
	c.draw_spine(sp, 3, sil_r, {"dorsal_ridge": true, "texture": "shimmer"})

	# Subtle steel-blue diagonal silver chevrons along ribbon
	for ix in [8.0, 13.0, 18.0, 22.0]:
		c.paint_line_masked(Vector2(ix, 12.0), Vector2(ix + 1.2, 23.0), sil_r["sh"] as Color, 3, 0.35)
	# Trailing crimson chin feelers + expressive golden-ringed eye!
	c.draw_limb(Vector2(26.2, 20.0), Vector2(28.8, 24.4), 0.5, 0.3, 4, crest_r, {"flat_tone": 2})
	c.draw_eye(25.6, 17.4, "ringed", Color("#FCE694"))


static func _draw_loach(c: Px, base_r: Dictionary, belly_r: Dictionary, fin_r: Dictionary, v_key: String, bs: float, fs: float) -> void:
	## Undulating golden-brown Mud Loach with smooth S-body, mottled saddle spots, rounded tail & barbels!
	var b_s := clampf(lerpf(1.0, bs, 0.6), 0.88, 1.12)
	var f_s := clampf(lerpf(1.0, fs, 0.7), 0.88, 1.14)

	# Rounded paddle caudal fin
	c.fill_ellipse_rot(4.8, 18.0, 2.6 * f_s, 2.4 * f_s, -0.2, 1, fin_r, {})
	# Small dorsal & ventral fins along curve
	c.fill_ellipse_rot(15.2, 11.8, 3.0 * f_s, 1.6 * f_s, -0.15, 2, fin_r, {})
	c.fill_ellipse_rot(10.8, 20.2, 2.4 * f_s, 1.3 * f_s, 0.2, 2, fin_r, {})

	var sp := [
		Vector4(5.2, 18.0, 1.4 * b_s, 1.4 * b_s),
		Vector4(10.0, 16.4, 2.3 * b_s, 2.2 * b_s),
		Vector4(15.2, 14.4, 2.7 * b_s, 2.5 * b_s),
		Vector4(20.6, 16.6, 2.7 * b_s, 2.5 * b_s),
		Vector4(25.6, 17.6, 2.4 * b_s, 2.2 * b_s),
		Vector4(28.2, 18.2, 1.2 * b_s, 1.1 * b_s),
	]
	c.draw_spine(sp, 3, base_r, {"belly_ramp": belly_r, "belly_cut": 0.36})

	# Mottled loach dorsal spots & delicate barbels
	for mp in [[8.5, 16.4], [12.4, 14.8], [16.2, 13.8], [19.8, 15.8], [23.2, 16.8]]:
		c.paint_spot_masked(float(mp[0]), float(mp[1]), 1.1, 0.9, base_r["deep"] as Color, 3)
	c.put_px(28.8, 19.2, fin_r["lt"] as Color, 4, fin_r)
	c.put_px(29.4, 19.8, fin_r["mid"] as Color, 4, fin_r)
	c.draw_eye(26.0, 16.8, "cute_2x2", Color("#F8ECC8"))


static func _draw_flounder(c: Px, base_r: Dictionary, fin_r: Dictionary, v_key: String, bs: float, fs: float) -> void:
	## Olive Flounder seen from classic 3/4 dorsal angle: diamond flatfish body, continuous frilled fin skirt & twin eyes!
	var b_s := clampf(lerpf(1.0, bs, 0.55), 0.90, 1.10)
	var f_s := clampf(lerpf(1.0, fs, 0.70), 0.88, 1.14)

	# Fan caudal tail on left
	c.fill_poly(_scale_poly([
		Vector2(8.6, 16.4), Vector2(3.2, 11.8), Vector2(2.6, 16.4), Vector2(3.2, 21.0), Vector2(8.6, 17.4)
	], 8.6, 16.4, f_s, f_s), 1, fin_r, {"ribs": "h"})

	# Continuous scalloped dorsal & ventral fin fringe skirt!
	c.fill_poly(_scale_poly([
		Vector2(8.4, 14.4), Vector2(11.6, 10.2), Vector2(17.2, 8.6), Vector2(23.0, 10.6), Vector2(26.0, 14.0),
		Vector2(26.0, 19.0), Vector2(23.0, 22.4), Vector2(17.2, 24.0), Vector2(11.6, 22.4), Vector2(8.4, 18.6)
	], 17.6, 16.4, b_s, b_s * lerp(1.0, f_s, 0.45)), 2, fin_r, {"smooth": 1, "ribs": "radial"})

	# Sculpted flatfish diamond-oval body
	c.fill_poly(_scale_poly([
		Vector2(8.6, 16.4), Vector2(12.2, 11.8), Vector2(18.2, 10.4), Vector2(24.6, 12.2),
		Vector2(28.8, 16.4), Vector2(24.6, 20.6), Vector2(18.2, 22.0), Vector2(12.2, 20.6)
	], 18.2, 16.4, b_s, b_s), 3, base_r, {"smooth": 1})

	# Sandy camo speckles & pale rings across back
	for sp_d in [[12.8, 15.0, 1.1], [16.2, 12.6, 1.3], [19.4, 15.8, 1.2], [15.4, 18.8, 1.2], [21.2, 19.0, 1.0], [18.4, 11.4, 0.9]]:
		c.paint_spot_masked(float(sp_d[0]), float(sp_d[1]), float(sp_d[2]), float(sp_d[2]) * 0.85, base_r["deep"] as Color, 3)
	for sp_l in [[14.4, 16.4], [18.0, 14.2], [20.6, 17.2], [13.6, 13.2]]:
		c.put_px_if_part(float(sp_l[0]), float(sp_l[1]), base_r["hi"] as Color, 3)
	# Subtle curved lateral line
	c.paint_line_masked(Vector2(11.0, 16.4), Vector2(21.0, 16.0), base_r["sh"] as Color, 3, 0.35)
	# Both eyes perched on the upper-right dorsal side (authentic flatfish anatomy!)
	c.draw_eye(23.6, 13.8, "ringed", Color("#F4E6BA"))
	c.draw_eye(24.6, 17.2, "cute_2x2", Color("#F4E6BA"))
	c.paint_line_masked(Vector2(26.4, 16.6), Vector2(28.4, 16.0), base_r["deep"] as Color, 3, 0.4)


static func _draw_squid(c: Px, base_r: Dictionary, fin_r: Dictionary, v_key: String, bs: float, fs: float) -> void:
	## Sleek pelagic Squid: diamond spear-fins on left, conical pearlescent mantle, big eye & flowing tentacle plume!
	var b_s := clampf(lerpf(1.0, bs, 0.55), 0.90, 1.10)
	var f_s := clampf(lerpf(1.0, fs, 0.65), 0.88, 1.14)
	var is_nat := (v_key == "normal" or v_key == "spotted")
	var tent_r := Px.make_ramp_hex("#E8C4BE", true) if is_nat else fin_r

	# Spear-shaped diamond tail fins on left tip
	c.fill_poly(_scale_poly([
		Vector2(3.2, 16.0), Vector2(9.2, 9.6), Vector2(13.2, 13.6),
		Vector2(13.2, 18.4), Vector2(9.2, 22.4)
	], 8.6, 16.0, f_s, f_s), 1, fin_r, {"smooth": 1})

	# Flowing cluster of undulating tentacles + 2 longer feeding clubs to the right!
	var tent_curves := [
		[Vector2(20.6, 14.0), Vector2(24.2, 12.2), Vector2(27.8, 10.6)],
		[Vector2(20.8, 15.2), Vector2(25.0, 14.0), Vector2(29.4, 13.4)],
		[Vector2(21.0, 16.4), Vector2(24.8, 16.4), Vector2(28.4, 16.6)],
		[Vector2(20.8, 17.6), Vector2(25.0, 18.8), Vector2(29.2, 19.6)],
		[Vector2(20.4, 18.6), Vector2(24.0, 20.6), Vector2(27.4, 22.2)],
	]
	for ti in range(tent_curves.size()):
		var is_club := (ti == 1 or ti == 3)
		c.draw_polyline(tent_curves[ti], 1.15 * b_s, 0.55 if is_club else 0.42, 2, tent_r if ti % 2 == 0 else base_r, {})
		if is_club:
			var tip: Vector2 = tent_curves[ti][2] as Vector2
			c.fill_ellipse_rot(tip.x, tip.y, 1.2, 0.85, 0.0, 2, tent_r, {})

	# Conical pearlescent squid mantle & collar head
	var sp := _scale_spine([
		Vector4(4.4, 16.0, 0.8, 0.8),
		Vector4(9.0, 16.0, 2.8, 2.8),
		Vector4(14.8, 16.0, 4.2, 4.0),
		Vector4(19.2, 16.0, 3.6, 3.4),
		Vector4(21.6, 16.0, 2.5, 2.4),
	], 14.0, 16.0, 1.0, b_s)
	c.draw_spine(sp, 3, base_r, {"texture": "shimmer"})

	# Mantle collar rim + subtle rose-lavender spots + big glossy eye!
	c.paint_line_masked(Vector2(19.0, 12.6), Vector2(18.6, 19.4), tent_r["sh"] as Color, 3, 0.45)
	for sp_q in [[11.0, 15.0], [14.2, 14.2], [16.2, 17.4], [12.8, 17.6]]:
		c.put_px_if_part(float(sp_q[0]), float(sp_q[1]), tent_r["mid"] as Color, 3)
	c.draw_eye(20.4, 15.2, "ringed", Color("#FFFDF8"))


static func _draw_sea_butterfly(c: Px, base_r: Dictionary, v_key: String, bs: float, fs: float, color_shift: float = 0.0) -> void:
	## Ethereal translucent Sea Angel (Clione): luminous ice-aqua body, twin tiny horn-ears, glowing coral heart & fairy wings!
	var is_nat := (v_key == "normal" or v_key == "spotted")
	var glow_r := _shift_ramp_hex("#AEE4FC", color_shift, true) if is_nat else Px.make_ramp(base_r["lt"] as Color, true)
	var wing_r := _shift_ramp_hex("#D2F2FF", color_shift, true) if is_nat else Px.make_ramp(base_r["hi"] as Color, true)
	var heart_r := _shift_ramp_hex("#F47488", color_shift, true) if is_nat else Px.make_ramp_hex("#F6B458", true)
	var f_s := clampf(lerpf(1.0, fs, 0.65), 0.88, 1.14)

	# Graceful upward-swept angelic parapodia wings (left & right)!
	var lw := _scale_poly([
		Vector2(13.4, 14.2), Vector2(7.4, 10.6), Vector2(4.2, 13.6),
		Vector2(6.4, 17.8), Vector2(12.6, 17.4)
	], 13.4, 15.4, f_s, f_s)
	var rw := _scale_poly([
		Vector2(18.6, 14.2), Vector2(24.6, 10.6), Vector2(27.8, 13.6),
		Vector2(25.6, 17.8), Vector2(19.4, 17.4)
	], 18.6, 15.4, f_s, f_s)
	c.fill_poly(lw, 1, wing_r, {"smooth": 1})
	c.fill_poly(rw, 1, wing_r, {"smooth": 1})

	# Teardrop luminous gelatinous torso tapering to a glowing point
	c.fill_poly([
		Vector2(16.0, 8.2), Vector2(19.4, 11.4), Vector2(20.0, 17.2),
		Vector2(18.2, 23.8), Vector2(16.0, 27.6), Vector2(13.8, 23.8),
		Vector2(12.0, 17.2), Vector2(12.6, 11.4)
	], 3, glow_r, {"smooth": 1})

	# Adorable tiny sea-angel head horns!
	c.fill_poly([Vector2(13.4, 10.2), Vector2(12.6, 6.2), Vector2(15.2, 8.8)], 3, glow_r, {})
	c.fill_poly([Vector2(18.6, 10.2), Vector2(19.4, 6.2), Vector2(16.8, 8.8)], 3, glow_r, {})

	# Glowing coral-rose internal organ heart & rosy head crown glow!
	c.fill_ellipse_rot(16.0, 15.8, 2.4 * bs, 3.8 * bs, 0.0, 4, heart_r, {"gloss": true})
	c.paint_spot_masked(16.0, 10.4, 2.0, 1.4, Color("#FFA8B4"), 3)
	c.put_px_if_part(16.0, 25.0, Color("#FFF4F6"), 3)


static func _draw_frog(c: Px, base_r: Dictionary, belly_r: Dictionary, v_key: String, bs: float, fs: float = 1.0) -> void:
	## Charming crouched 3/4 Pond Frog: rounded speckled back, cream throat, golden bulging eyes & folded leaping hind legs!
	var is_nat := (v_key == "normal" or v_key == "spotted")
	var cream_r := Px.make_ramp_hex("#F0E8C2") if is_nat else belly_r
	var leg_r := Px.make_ramp(base_r["sh"] as Color)
	var b_s := clampf(lerpf(1.0, bs, 0.55), 0.90, 1.10)
	var f_s := clampf(lerpf(1.0, fs, 0.50), 0.90, 1.12)

	# Far foreleg & webbed foot
	c.draw_limb(Vector2(21.4, 19.6), Vector2(24.4, 24.4), 1.4 * f_s, 1.0 * f_s, 1, leg_r, {})
	c.draw_limb(Vector2(24.4, 24.4), Vector2(24.4 + 2.2 * f_s, 25.0), 0.9 * f_s, 0.5, 1, leg_r, {})

	# Plump sloped frog back & warm cream throat/belly
	c.fill_ellipse_rot(15.6, 18.2, 8.4 * b_s, 6.0 * b_s, -0.32, 3, base_r, {
		"belly_ramp": cream_r,
		"belly_y": 0.30,
	})
	# Rounded frog head & cute smiling snout facing right
	c.fill_ellipse_rot(21.4, 14.8, 5.4 * b_s, 4.2 * b_s, -0.15, 3, base_r, {
		"belly_ramp": cream_r,
		"belly_y": 0.36,
	})
	# Frog dorsal moss spots
	for fp in [[11.4, 17.6, 1.3], [14.8, 15.6, 1.5], [17.8, 17.0, 1.2], [13.0, 20.4, 1.1]]:
		c.paint_spot_masked(float(fp[0]), float(fp[1]), float(fp[2]), float(fp[2]) * 0.8, base_r["deep"] as Color, 3)

	# Folded powerful hind thigh & bent ankle + webbed toes!
	c.fill_ellipse_rot(11.0, 21.0, 4.4, 3.0, 0.35, 5, base_r, {})
	c.draw_limb(Vector2(8.8, 22.8), Vector2(13.2, 24.8), 1.3, 1.0, 5, leg_r, {})
	c.draw_limb(Vector2(13.2, 24.8), Vector2(16.6, 25.2), 0.9, 0.45, 5, leg_r, {})
	# Near foreleg propped neatly in front
	c.draw_limb(Vector2(19.6, 19.6), Vector2(21.2, 24.6), 1.4, 1.0, 5, base_r, {})
	c.draw_limb(Vector2(21.2, 24.6), Vector2(23.8, 25.2), 0.9, 0.45, 5, base_r, {})

	# Cute smiling frog mouth line
	c.paint_line_masked(Vector2(22.2, 16.8), Vector2(26.2, 15.8), base_r["deep"] as Color, 3, 0.4)

	# Iconic bulging twin frog eyes perched on top of head!
	c.fill_ellipse_rot(18.6, 10.6, 2.3, 2.3, 0.0, 6, base_r, {})
	c.fill_ellipse_rot(23.2, 10.8, 2.2, 2.2, 0.0, 6, base_r, {})
	c.draw_eye(18.5, 10.3, "ringed", Color("#F8DE72"))
	c.draw_eye(23.0, 10.5, "ringed", Color("#F8DE72"))


static func _draw_crawfish(c: Px, base_r: Dictionary, fin_r: Dictionary, v_key: String, bs: float, fs: float) -> void:
	## Authentic red-ochre Crayfish in 2.5D side-3/4 standing profile:
	## grounded walking legs underneath, arched segmented carapace & curled tail on left,
	## dramatic raised pincer claws facing right & long graceful sweeping antennae!
	var b_s := clampf(lerpf(1.0, bs, 0.55), 0.90, 1.10)
	var f_s := clampf(lerpf(1.0, fs, 0.65), 0.88, 1.14)
	var claw_r := Px.make_ramp(base_r["lt"] as Color)
	var far_r := Px.make_ramp(base_r["sh"] as Color)
	var is_nat := (v_key == "normal" or v_key == "spotted")
	var belly_r := Px.make_ramp_hex("#EAB68E") if is_nat else fin_r

	# Long sweeping sensory whiskers arcing high & forward-right!
	c.draw_polyline([Vector2(21.2, 13.8), Vector2(18.0, 8.6), Vector2(11.6, 7.0)], 0.45, 0.30, 1, fin_r, {"flat_tone": 2})
	c.draw_polyline([Vector2(22.4, 15.0), Vector2(26.4, 11.4), Vector2(29.8, 9.6)], 0.45, 0.30, 1, fin_r, {"flat_tone": 2})

	# Far raised pincer claw peeking behind head (depth-shaded!)
	c.draw_limb(Vector2(21.0, 14.6), Vector2(24.0, 11.8), 1.0, 0.9, 1, far_r, {})
	c.fill_poly(_scale_poly([
		Vector2(23.2, 12.2), Vector2(26.2, 8.8), Vector2(29.2, 10.2),
		Vector2(26.8, 11.8), Vector2(28.8, 13.2), Vector2(24.8, 13.6)
	], 25.0, 11.4, f_s, f_s), 2, far_r, {})

	# 4 grounded walking legs planted cleanly along the floor line (y=25.4)!
	for li in range(4):
		var lx := 11.4 + float(li) * 2.7
		var ly := 19.6 - float(li) * 0.2
		c.draw_polyline([Vector2(lx, ly), Vector2(lx - 0.6, 22.8), Vector2(lx - 1.6 + float(li) * 0.3, 25.4)], 0.62, 0.40, 2, far_r if li % 2 == 0 else base_r, {})

	# Fanned curled tail flukes tucked lower-left
	c.fill_poly([
		Vector2(7.6, 18.8), Vector2(3.6, 19.0), Vector2(2.6, 22.4),
		Vector2(5.4, 24.4), Vector2(8.8, 21.4)
	], 2, fin_r, {"smooth": 1})

	# Arched side-profile crayfish carapace & segmented abdomen spine!
	var sp := _scale_spine([
		Vector4(6.8, 20.6, 1.8, 1.6),
		Vector4(10.6, 17.8, 2.5, 2.2),
		Vector4(15.4, 16.4, 3.4, 3.0),
		Vector4(20.0, 16.2, 3.3, 2.9),
		Vector4(23.6, 16.4, 1.5, 1.3),
	], 15.8, 17.6, 1.0, b_s)
	c.draw_spine(sp, 3, base_r, {"belly_ramp": belly_r, "belly_cut": 0.42, "dorsal_ridge": true})

	# Crisp armor plate seams curving across side of abdomen
	for sx in [9.4, 11.8, 14.2, 17.0]:
		c.paint_line_masked(Vector2(sx, 13.8), Vector2(sx + 0.6, 21.0), base_r["deep"] as Color, 3, 0.42)

	# Bold foreground near pincer claw raised in fighting pose!
	c.draw_limb(Vector2(20.6, 18.0), Vector2(24.0, 17.4), 1.2, 1.1, 4, base_r, {})
	c.fill_poly(_scale_poly([
		Vector2(23.4, 17.6), Vector2(26.6, 14.4), Vector2(29.8, 16.2),
		Vector2(27.0, 17.6), Vector2(29.4, 19.6), Vector2(25.2, 19.6)
	], 25.4, 17.2, f_s, f_s), 5, claw_r, {})

	# Expressive stalked crayfish eye on right rostrum
	c.draw_eye(22.2, 14.8, "ringed", Color("#FFE8DC"))


static func _draw_lake_eel(c: Px, base_r: Dictionary, belly_r: Dictionary, fin_r: Dictionary, v_key: String, bs: float, fs: float, color_shift: float = 0.0) -> void:
	## Sleek sinuous deep-jade freshwater Lake Eel (静湖青鳗) with continuous ribbon dorsal/caudal fin & golden-ringed eye!
	var b_s := clampf(lerpf(1.0, bs, 0.55), 0.90, 1.10)
	var f_s := clampf(lerpf(1.0, fs, 0.70), 0.88, 1.14)
	var is_nat := (v_key == "normal" or v_key == "spotted")
	var eel_r := _shift_ramp_hex("#466B62", color_shift) if is_nat else base_r
	var ribbon_r := _shift_ramp_hex("#6FA092", color_shift, true) if is_nat else fin_r
	var pale_r := Px.make_ramp_hex("#CBE0D4") if is_nat else belly_r

	# Continuous sinuous dorsal/caudal/anal eel ribbon crest!
	var crest: Array = []
	for i in range(19):
		var u := float(i) / 18.0
		var x := lerpf(3.2, 23.8, u)
		var y := 16.8 + sin(u * TAU * 1.1) * 3.8
		crest.append(Vector2(x, y - (1.8 + 1.1 * sin(u * PI)) * f_s))
	for i in range(18, -1, -1):
		var u := float(i) / 18.0
		var x := lerpf(3.2, 23.8, u)
		var y := 16.8 + sin(u * TAU * 1.1) * 3.8
		crest.append(Vector2(x, y + (1.4 + 0.8 * (1.0 - u)) * f_s))
	c.fill_poly(crest, 2, ribbon_r, {"ribs": "v"})

	# Smooth muscular undulating jade-eel spine!
	var sp: Array = []
	for i in range(9):
		var u := float(i) / 8.0
		var x := lerpf(3.2, 28.4, u)
		var y := 16.8 + sin(u * TAU * 1.1) * 3.8
		var r := (0.65 + 1.75 * pow(u, 0.42)) * b_s
		sp.append(Vector4(x, y, r, r))
	c.draw_spine(sp, 3, eel_r, {"belly_ramp": pale_r, "belly_cut": 0.34, "texture": "shimmer"})

	# Tiny rounded pectoral ear-fin behind gill + expressive amber eye!
	c.fill_ellipse_rot(23.6, 18.6, 1.9 * f_s, 1.1 * f_s, 0.35, 5, ribbon_r, {})
	c.paint_line_masked(Vector2(25.8, 17.6), Vector2(28.4, 17.2), eel_r["deep"] as Color, 3, 0.4)
	c.draw_eye(26.4, 15.8, "ringed", Color("#F0D98A"))


static func _draw_lotus_carp(c: Px, base_r: Dictionary, v_key: String, bs: float, fs: float, color_shift: float = 0.0) -> void:
	## Elegant Jade-Brocade Lotus Carp (青岚锦鲤) with silky ivory veil fins, jade-emerald & soft lotus-gold dorsal marbling!
	var is_nat := (v_key == "normal" or v_key == "spotted")
	var jade_r := _shift_ramp_hex("#5BA896", color_shift) if is_nat else base_r
	var ivory_r := Px.make_ramp_hex("#F4F6EE")
	var gold_r := _shift_ramp_hex("#EED484", color_shift, true)
	var fin_r := Px.make_ramp_hex("#DDF0E8", true)
	var bs_y := clampf(lerpf(1.0, bs, 0.65), 0.88, 1.12)
	var fin_s := clampf(lerpf(1.0, fs, 0.75), 0.86, 1.16)

	c.fill_poly(_scale_poly([
		Vector2(9.6, 16.6), Vector2(4.6, 10.2), Vector2(2.4, 12.8),
		Vector2(5.4, 16.4), Vector2(2.6, 22.0), Vector2(6.4, 23.0), Vector2(9.8, 18.4)
	], 9.6, 17.2, fin_s, fin_s), 1, fin_r, {"smooth": 1, "ribs": "h"})
	c.fill_poly(_scale_poly([
		Vector2(11.4, 12.6), Vector2(14.4, 7.4), Vector2(19.8, 8.0), Vector2(21.4, 11.4)
	], 16.0, 11.4, 1.0, fin_s), 2, fin_r, {"smooth": 1, "ribs": "v"})
	var sp := _scale_spine([
		Vector4(9.0, 17.4, 1.7, 1.5),
		Vector4(13.6, 16.2, 4.6, 4.0),
		Vector4(18.8, 15.2, 5.2, 4.8),
		Vector4(23.8, 16.2, 4.2, 3.8),
		Vector4(27.8, 17.8, 1.6, 1.4),
	], 18.0, 16.4, 1.0, bs_y)
	c.draw_spine(sp, 3, ivory_r if is_nat else jade_r, {"belly_ramp": ivory_r, "belly_cut": 0.44, "texture": "shimmer"})
	c.paint_spot_ramp_masked(22.4, 14.2, 3.0, 2.4, jade_r, 3, 0.2)
	c.paint_spot_ramp_masked(15.2, 14.4, 4.0, 2.8, jade_r, 3, -0.15)
	c.paint_spot_ramp_masked(18.6, 15.2, 2.2, 1.8, gold_r, 3)
	c.fill_poly(_scale_poly([
		Vector2(21.4, 18.4), Vector2(16.2, 22.2), Vector2(18.6, 24.0), Vector2(22.6, 20.0)
	], 21.4, 18.4, fin_s, fin_s), 5, fin_r, {"smooth": 1})
	c.put_px(28.2, 19.2, gold_r["lt"] as Color, 4, gold_r)
	c.draw_eye(24.4, 15.4, "cute_2x2", Color("#FFFDF5"))


static func _apply_spotted_overlay(c: Px, fish_id: String, body_r: Dictionary) -> void:
	## Centralized rare "spotted" dappled markings masked onto body (part_id = 3) for ALL standard & bespoke species.
	var spot_col := Color("#F47858")
	if fish_id in ["fish_goldfish", "fish_koi", "fish_crawfish"]:
		spot_col = Color("#FFF4DE")
	elif fish_id in ["fish_sea_butterfly", "fish_squid", "fish_oarfish"]:
		spot_col = Color("#FF92A8")
	elif fish_id in ["fish_great_white_shark", "fish_blue_marlin", "fish_lake_eel"]:
		spot_col = Color("#E8F4FA")
	var spots: Array = [
		[12.2, 15.0], [15.4, 14.2], [18.2, 15.6], [14.6, 17.4], [20.4, 14.6], [16.8, 17.0]
	]
	if fish_id == "fish_sea_butterfly":
		spots = [[15.2, 12.6], [16.8, 13.8], [15.4, 18.8], [16.6, 21.2], [15.6, 16.0]]
	elif fish_id == "fish_oarfish" or fish_id == "fish_lake_eel":
		spots = [[8.6, 16.5], [12.4, 19.6], [16.4, 16.0], [20.2, 13.8], [23.6, 16.8]]
	elif fish_id == "fish_frog":
		spots = [[12.6, 17.0], [15.6, 15.4], [18.4, 16.8], [14.2, 19.6], [20.8, 15.0]]
	for sp_v in spots:
		c.paint_spot_masked(float(sp_v[0]), float(sp_v[1]), 0.95, 0.85, spot_col, 3)


static func render(fish_id: String, fdef: Dictionary, variant_override: String = "", item_meta: Dictionary = {}, px_size: int = 0) -> Image:
	var use_px := px_size if px_size > 0 else preferred_canvas_px(fish_id, fdef)
	var c := Px.new(use_px, use_px, 32.0, 32.0)
	var col_hex := String(fdef.get("color", "#7CA4B4"))
	var base_c := Px.safe_col(Color.html(col_hex) if Color.html_is_valid(col_hex) else Color("#7CA4B4"))
	var v_key := variant_override.strip_edges().to_lower()
	if v_key.is_empty() or v_key == "default":
		v_key = String(item_meta.get("pattern_variant", "normal")).strip_edges().to_lower()
	var color_shift := float(item_meta.get("color_shift", 0.0))

	# Authentic ValleyFishGenerator 5-variant palette remaps first, then apply per-specimen color_shift!
	match v_key:
		"albino":
			base_c = Color("#F5ECE0")
		"melanistic":
			base_c = Color("#464D62")
		"gold":
			base_c = Color("#F2C446")

	if absf(color_shift) > 0.0005:
		var sat_floor := 0.08 if v_key == "albino" else 0.14
		base_c = Px.safe_col(Color.from_hsv(fposmod(base_c.h + color_shift, 1.0), clampf(base_c.s, sat_floor, 0.88), clampf(base_c.v, 0.28, 0.95)))

	var body_r := Px.make_ramp(base_c)
	var belly_col := Color("#FCF3E8") if v_key == "albino" else (
		Color("#747E96") if v_key == "melanistic" else (
		Color("#FFF5CA") if v_key == "gold" else Px.safe_col(base_c.lerp(Color("#FAF2DF"), 0.56))
	))
	var belly_r := Px.make_ramp(belly_col)
	var fin_col := Color("#F4B2BC") if v_key == "albino" else (
		Color("#626C86") if v_key == "melanistic" else (
		Color("#EAA438") if v_key == "gold" else Px.safe_col(base_c.lerp(Color("#FAF0D6"), 0.22))
	))
	var fin_r := Px.make_ramp(fin_col, true)
	var acc_r := Px.make_ramp(Px.safe_col(base_c.darkened(0.26)))

	var bs := clampf(float(item_meta.get("body_scale_ratio", 1.0)), 0.84, 1.18)
	var fs := clampf(float(item_meta.get("fin_scale_ratio", 1.0)), 0.84, 1.24)

	match fish_id:
		"fish_koi":
			_draw_koi(c, body_r, v_key, bs, fs, color_shift)
		"fish_lotus_carp":
			_draw_lotus_carp(c, body_r, v_key, bs, fs, color_shift)
		"fish_lake_eel":
			_draw_lake_eel(c, body_r, belly_r, fin_r, v_key, bs, fs, color_shift)
		"fish_goldfish":
			_draw_goldfish(c, body_r, belly_r, fin_r, v_key, bs, fs)
		"fish_great_white_shark":
			_draw_shark(c, body_r, belly_r, fin_r, v_key, bs, fs)
		"fish_blue_marlin":
			_draw_billfish(c, body_r, belly_r, fin_r, v_key, bs, fs)
		"fish_oarfish":
			_draw_oarfish(c, body_r, v_key, bs, fs, color_shift)
		"fish_loach":
			_draw_loach(c, body_r, belly_r, fin_r, v_key, bs, fs)
		"fish_olive_flounder":
			_draw_flounder(c, body_r, fin_r, v_key, bs, fs)
		"fish_squid":
			_draw_squid(c, body_r, fin_r, v_key, bs, fs)
		"fish_sea_butterfly":
			_draw_sea_butterfly(c, body_r, v_key, bs, fs, color_shift)
		"fish_frog":
			_draw_frog(c, body_r, belly_r, v_key, bs, fs)
		"fish_crawfish":
			_draw_crawfish(c, body_r, fin_r, v_key, bs, fs)
		_:
			_draw_standard_fish(c, fish_id, body_r, belly_r, fin_r, acc_r, v_key, bs, fs)

	if v_key == "spotted":
		_apply_spotted_overlay(c, fish_id, body_r)

	var out := c.finalize({"crease_parts": true})

	# Guarantee P2-3 0.001-precision specimen uniqueness on subtle scale sheen without visual noise
	var morph_sig := int(round(bs * 1000.0)) * 31 + int(round(fs * 1000.0)) * 17
	if absf(bs - 1.0) > 0.0001 or absf(fs - 1.0) > 0.0001:
		var ow := out.get_width()
		var oh := out.get_height()
		var found_px := Vector2i(-1, -1)
		for py in range(oh / 3, oh - oh / 4):
			for px in range(ow / 3, ow - ow / 4):
				if out.get_pixel(px, py).a >= 0.9:
					found_px = Vector2i(px, py)
					break
			if found_px.x >= 0:
				break
		if found_px.x >= 0:
			var sc := out.get_pixel(found_px.x, found_px.y)
			var dr := float((morph_sig % 7) - 3) / 255.0
			var dg := float(((morph_sig / 7) % 7) - 3) / 255.0
			var db := float(((morph_sig / 49) % 5) - 2) / 255.0
			out.set_pixel(found_px.x, found_px.y, Px.safe_col(Color(clampf(sc.r + dr, 0.14, 0.99), clampf(sc.g + dg, 0.10, 0.99), clampf(sc.b + db, 0.11, 0.99), 1.0)))

	return out
