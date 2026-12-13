extends RefCounted
## One furnished space per scene. The topology owns all connecting doors.
const InteriorGen = preload("res://scripts/valley_interior_generator.gd")
const STYLES := {
	"bedroom": ["卧室", "blush_walnut"],
	"parlor": ["家庭起居室", "oak_warm"],
	"dressing": ["梳洗间", "sage_teal"],
	"tea": ["紫藤茶室", "lavender_conservatory"],
	"salon": ["钢琴沙龙", "blush_walnut"],
	"garden": ["花窗休息室", "butter_moss"],
	"office": ["会长办公室", "navy_library"],
	"archives": ["档案室", "slate_studio"],
	"atelier": ["画室", "slate_studio"],
	"tea_study": ["茶书房", "sage_teal"],
	"music": ["音乐室", "lavender_conservatory"],
}


static func generate(parent: Dictionary, plan: Dictionary) -> Dictionary:
	var kind: String = plan.kind
	var seed_value := ("%s/%s/%s" % [plan.key, parent.get("interior_seed", 0), kind]).sha256_text().left(8).hex_to_int()
	var spec: Dictionary = parent.room_spec
	var upper: bool = plan.get("landing", false)
	var width := clampf(snappedf(float(spec.width_m) * 0.72, 0.2), 11.4, 13.6)
	var depth := clampf(snappedf(float(spec.depth_m) * 0.85, 0.2), 9.0, 10.6)
	var room := {"width_m": width, "depth_m": depth, "wall_height_m": 5.1, "theme": STYLES[kind][1],
		"door_x": 0.0, "exit_portal_to": plan.parent, "exit_side": plan.get("return_side", "front")}
	if not upper and kind in ["garden", "tea_study", "music", "atelier", "archives", "bedroom"]:
		room["wall_zones"] = {"back_left": spec.get("theme", room.theme), "right": spec.get("theme", room.theme)}
	if upper:
		var center := clampf(float(spec.get("door_x", 0.0)), -width * 0.23, width * 0.23)
		var stair_side := signf(RoomShellBuilder.stair_rect(spec).get_center().x - RoomShellBuilder.entrance_x(spec))
		room["door_x"] = center
		room["front_wing"] = {"min_x": maxf(-width / 2, center - (5.8 if stair_side < 0 else 2.4)),
			"max_x": minf(width / 2, center + (5.8 if stair_side > 0 else 2.4)), "depth_m": 2.65}
	var ctx := InteriorGen.PlanCtx.new(plan.key, seed_value, room)
	var bounds := {"x0": -ctx.hx, "x1": ctx.hx, "z0": -ctx.hz, "z1": ctx.hz, "w": width, "d": depth}
	if upper:
		ctx.reserve_rect(Rect2(-ctx.hx, 1.0, width, 1.4), "side_doors")
	match kind:
		"bedroom": _bedroom(ctx, bounds, room.exit_side == "left")
		"parlor": _parlor(ctx, bounds)
		"dressing": _dressing(ctx, bounds)
		"tea": _tea(ctx, bounds)
		"salon": _salon(ctx, bounds)
		"garden": _garden(ctx, bounds)
		"office": _office(ctx, bounds)
		"archives": _archives(ctx, bounds)
		"atelier": _furnish_ugc_study_atelier(ctx, bounds)
		"tea_study": _furnish_ugc_tea_study(ctx, bounds)
		"music": _furnish_ugc_music_lounge(ctx, bounds)
	if not upper:
		var decor: String = ctx.pick(["wall_painting_landscape", "wall_banner_tapestry"], "wall_painting_landscape")
		ctx.place_wall("back", -ctx.hx * 0.72, decor, "room_art", {"variant": ctx.pick(InteriorGen.SHOWCASE_DECOR_VARIANTS[decor])})
	return {"scene_id": "%s_f%d_%s" % [plan.key, plan.floor_number, kind], "type": "indoor", "room_spec": room,
		"interior_key": plan.key, "interior_seed": seed_value, "floor_number": plan.floor_number,
		"room_name": STYLES[kind][0], "layout_version": 1, "blocks": ctx.blocks, "asset_links": ctx.links,
		"residents_ref": [], "camera": {"target": [0.0, 1.95, 0.0], "ortho_height_m": 13.1, "pitch": -31.0, "yaw": 0.0}}


static func _place_in_room(ctx, room: Dictionary, block_id: String, uid: String, rx: float, rz: float, yaw: float, opts: Dictionary) -> String:
	return ctx.place_floor(block_id, uid, lerpf(room.x0, room.x1, rx), lerpf(room.z0, room.z1, rz), yaw, opts)


static func _place_room_window(ctx, room: Dictionary, block_id: String, req_uid: String, x_ratio: float, variant: String, win_w: float = 2.0) -> String:
	var wx: float = lerpf(float(room["x0"]), float(room["x1"]), clampf(x_ratio, 0.18, 0.82))
	var opts: Dictionary = {"variant": variant}
	if block_id == "ugc_indoor_daylight_window":
		opts["ugc_params"] = {
			"width_m": InteriorGen._snap_step(win_w, 1.3, 3.1, 0.4),
			"height_m": 1.92,
			"has_curtains": true,
			"has_sill_pot": true
		}
	return ctx.place_wall("back", wx, block_id, req_uid, opts)


static func _bedroom(ctx, r_bed: Dictionary, left_entry: bool) -> void:
	_place_in_room(ctx, r_bed, "in_rug_sage_large", "rug_bakery_bed_01", 0.50, 0.56, 0.0, {"variant": "coral_warm"})
	_place_in_room(ctx, r_bed, "in_bed_wide", "bed_bakery_01", 0.23, 0.26, 0.0, {
		"variant": "ochre_coral",
		"clearance": 0.14
	})
	var ns_uid: String = _place_in_room(ctx, r_bed, "in_nightstand_wood", "nightstand_bakery_01", 0.48, 0.19, 0.0, {
		"variant": "walnut",
		"clearance": 0.14
	})
	var bed_lamp_uid: String = ctx.place_on_host(ns_uid, "tier_0", 0.0, 0.0, "prop_table_lamp", "lamp_bedside_bakery_01", {
		"variant": "coral_lamp",
		"state": {"powered": true, "dim_level": 1.05}
	})
	_place_in_room(ctx, r_bed, "in_wardrobe_armoire", "wardrobe_bakery_01", 0.82, 0.18, 0.0, {
		"variant": "walnut_classic",
		"clearance": 0.16
	})
	var bed_arm_uid: String = _place_in_room(ctx, r_bed, "in_armchair_coral", "armchair_bakery_bed_01", 0.78 if left_entry else 0.22, 0.78, (-28.0 if left_entry else 28.0) + ctx.jitter(5.0), {
		"variant": "ochre",
		"clearance": 0.16,
		"required": true
	})
	var lamp_uid: String = _place_in_room(ctx, r_bed, "in_floor_lamp", "floor_lamp_01", 0.86 if left_entry else 0.14, 0.54, 0.0, {
		"state": {"powered": false, "dim_level": 1.18},
		"clearance": 0.14,
		"required": true
	})
	_place_room_window(ctx, r_bed, "ugc_indoor_daylight_window", "win_bakery_bed_01", 0.42, "blush_curtain", 2.0)
	ctx.place_wall("left", -ctx.hz * 0.42, "wall_painting_landscape", "painting_bakery_2f_01", {"variant": "sunset"})
	var bed_sconce: String = ctx.place_wall("back", lerpf(float(r_bed["x0"]), float(r_bed["x1"]), 0.78), "wall_sconce_double_candle", "sconce_bakery_bed_01", {
		"variant": "rose_copper",
		"state": {"powered": false, "dim_level": 1.12}
	})
	ctx.add_seat_link_pair("lnk_bakery2f_bed_lamp", bed_arm_uid, lamp_uid, "turn_on", "turn_off")
	ctx.add_seat_link_pair("lnk_bakery2f_bed_sconce", bed_arm_uid, bed_sconce, "turn_on", "turn_off")
	ctx.add_seat_link_pair("lnk_bakery2f_bedside", bed_arm_uid, bed_lamp_uid, "turn_on", "turn_off")


static func _parlor(ctx, r_par: Dictionary) -> void:
	_place_in_room(ctx, r_par, "in_rug_sage_large", "rug_bakery_parlor_01", 0.33, 0.45, 0.0, {"variant": "default"})
	var sofa_uid: String = _place_in_room(ctx, r_par, "in_sofa_plush", "sofa_bakery_2f_01", 0.32, 0.16, 0.0, {
		"variant": String(ctx.pick(["cream", "ochre"], "cream")),
		"clearance": 0.16,
		"required": true
	})
	_place_in_room(ctx, r_par, "in_coffee_table_set", "coffee_bakery_2f_01", 0.50, 0.44, 0.0, {
		"variant": "walnut",
		"clearance": 0.16
	})
	var trunk_uid: String = _place_in_room(ctx, r_par, "in_wooden_trunk", "trunk_bakery_2f_01", 0.22, 0.74, 0.0, {
		"variant": "default",
		"clearance": 0.16
	})
	var radio_uid: String = ctx.place_on_host(trunk_uid, "tier_0", -0.42, 0.0, "ext_vintage_radio", "radio_bakery_2f_01", {
		"variant": "alt_2_fabric_ochre",
		"state": {"playing": false},
		"rot_y_rel": 10.0
	})
	ctx.place_on_host(trunk_uid, "tier_0", 0.44, 0.0, "prop_bread_basket", "bread_bakery_2f_01", {
		"variant": "blueberry",
		"rot_y_rel": -10.0
	})
	var gram_uid: String = _place_in_room(ctx, r_par, "in_gramophone", "gramophone_bakery_2f_01", 0.84, 0.26, -24.0, {
		"state": {"playing": false},
		"clearance": 0.16
	})
	var alcove_uid: String = _place_in_room(ctx, r_par, "ugc_arched_curio_alcove", "alcove_bakery_2f_01", 0.13, 0.16, 0.0, {
		"variant": "cream_library",
		"ugc_params": {"width_m": 1.8, "height_m": 2.45, "tiers": 3, "has_keystone": true},
		"clearance": 0.16
	})
	ctx.place_on_host(alcove_uid, "tier_1", 0.0, 0.0, "ugc_ceramic_tea_service", "tea_bakery_alcove_01", {
		"variant": "rose_kiln",
		"ugc_params": {"width_m": 0.72, "tea_style": "terracotta", "has_teapot": true}
	})
	ctx.place_on_host(alcove_uid, "tier_2", 0.0, 0.0, "prop_book_stack", "books_bakery_alcove_01", {"variant": "pastel"})
	_place_room_window(ctx, r_par, "window_bay_oriel", "win_bakery_parlor_01", 0.63, "terracotta_roof")
	ctx.place_wall("back", lerpf(float(r_par["x0"]), float(r_par["x1"]), 0.22), "wall_clock_pendulum", "clock_bakery_2f_01", {"variant": "oak_light"})
	ctx.add_seat_link_pair("lnk_bakery2f_radio", sofa_uid, radio_uid, "start_playing", "stop_playing")
	ctx.add_seat_link_pair("lnk_bakery2f_gram", sofa_uid, gram_uid, "start_playing", "stop_playing")


static func _dressing(ctx, r_bath: Dictionary) -> void:
	_place_in_room(ctx, r_bath, "in_clawfoot_bathtub", "bathtub_bakery_2f_01", 0.45, 0.18, 0.0, {
		"variant": "blush_tub",
		"clearance": 0.18
	})
	_place_in_room(ctx, r_bath, "in_folding_screen_3panel", "screen_bakery_2f_01", 0.72, 0.29, -62.0, {
		"variant": "coral_blossom",
		"clearance": 0.14
	})
	_place_in_room(ctx, r_bath, "in_vanity_mirror_desk", "vanity_bakery_2f_01", 0.85, 0.64, -18.0, {
		"variant": "walnut_gold",
		"clearance": 0.16
	})
	var bath_chair: String = _place_in_room(ctx, r_bath, "in_chair_wood", "chair_bakery_bath_01", 0.26, 0.58, 72.0, {
		"variant": "cream",
		"clearance": 0.16,
		"required": true
	})
	var bath_ns: String = _place_in_room(ctx, r_bath, "in_nightstand_wood", "stand_bakery_bath_01", 0.22, 0.18, 0.0, {
		"variant": "cream",
		"clearance": 0.14
	})
	var bath_tea: String = ctx.place_on_host(bath_ns, "tier_0", 0.0, 0.0, "prop_teapot_cups", "teapot_bakery_bath_01", {
		"variant": "coral_pot",
		"state": {"active_heat": false}
	})
	_place_in_room(ctx, r_bath, "in_planter_tall", "planter_bakery_bath_01", 0.15, 0.82, 22.0, {"variant": "cream_pot"})
	_place_room_window(ctx, r_bath, "window_arched_2f", "win_bakery_bath_01", 0.55, "oak_light")
	ctx.place_wall("right", -ctx.hz * 0.42, "wall_wisteria_vine", "vine_bakery_2f_01", {"variant": "climbing_rose"})
	ctx.add_seat_link_pair("lnk_bakery2f_bath_tea", bath_chair, bath_tea, "activate_heat", "deactivate_heat")


static func _tea(ctx, r_tea: Dictionary) -> void:
	_place_in_room(ctx, r_tea, "in_rug_sage_large", "rug_pat_tea_01", 0.50, 0.50, 0.0, {"variant": "lavender"})
	_place_in_room(ctx, r_tea, "in_folding_screen_3panel", "screen_pat_tea_01", 0.44, 0.16, 4.0, {
		"variant": "teal_crane",
		"clearance": 0.14
	})
	var chabudai_uid: String = _place_in_room(ctx, r_tea, "ugc_tea_low_chabudai", "chabudai_pat_2f_01", 0.48, 0.46, 0.0, {
		"variant": "lavender_zabuton",
		"clearance": 0.18,
		"required": true
	})
	var tea_alcove: String = _place_in_room(ctx, r_tea, "ugc_arched_curio_alcove", "alcove_pat_tea_01", 0.85, 0.34, -90.0, {
		"variant": "sage_museum",
		"ugc_params": {"width_m": 1.8, "height_m": 2.45, "tiers": 3, "has_keystone": true},
		"clearance": 0.14
	})
	ctx.place_on_host(tea_alcove, "tier_1", 0.0, 0.0, "ugc_ceramic_tea_service", "tea_service_pat_01", {
		"variant": "jade_walnut",
		"ugc_params": {"width_m": 0.72, "tea_style": "celadon", "has_teapot": true}
	})
	ctx.place_on_host(tea_alcove, "tier_2", 0.0, 0.0, "prop_potted_herb", "herb_pat_alcove_01", {"variant": "cream_pot"})
	var lamp_uid: String = _place_in_room(ctx, r_tea, "in_floor_lamp", "floor_lamp_01", 0.16, 0.74, 0.0, {
		"state": {"powered": false, "dim_level": 1.18},
		"clearance": 0.14,
		"required": true
	})
	_place_room_window(ctx, r_tea, "ugc_indoor_daylight_window", "win_pat_tea_01", 0.45, "lavender_curtain", 2.0)
	ctx.place_wall("left", -ctx.hz * 0.42, "wall_wisteria_vine", "vine_pat_2f_l01", {"variant": "default"})
	var tea_sconce: String = ctx.place_wall("back", lerpf(float(r_tea["x0"]), float(r_tea["x1"]), 0.78), "wall_sconce_double_candle", "sconce_pat_tea_01", {
		"variant": "rose_copper",
		"state": {"powered": false, "dim_level": 1.15}
	})
	ctx.add_seat_link_pair("lnk_pat2f_tea_lamp", chabudai_uid, lamp_uid, "turn_on", "turn_off")
	ctx.add_seat_link_pair("lnk_pat2f_tea_sconce", chabudai_uid, tea_sconce, "turn_on", "turn_off")


static func _salon(ctx, r_sal: Dictionary) -> void:
	_place_in_room(ctx, r_sal, "in_rug_sage_large", "salon_rug", 0.36, 0.44, 0.0, {"variant": "lavender"})
	_place_in_room(ctx, r_sal, "in_planter_tall", "salon_plant", 0.11, 0.19, 15.0, {"variant": "cream_pot"})
	_place_room_window(ctx, r_sal, "ugc_indoor_daylight_window", "salon_window", 0.20, "blush_curtain", 2.30)
	var piano_uid: String = _place_in_room(ctx, r_sal, "in_piano_upright", "piano_pat_2f_01", 0.34, 0.14, 0.0, {
		"variant": "cream_conservatory",
		"state": {"playing": false},
		"clearance": 0.14
	})
	var piano_lamp: String = ctx.place_on_host(piano_uid, "tier_0", -0.68, 0.0, "prop_table_lamp", "lamp_piano_pat_01", {
		"variant": "coral_lamp",
		"state": {"powered": false, "dim_level": 1.10}
	})
	ctx.place_on_host(piano_uid, "tier_0", 0.68, 0.0, "prop_potted_herb", "herb_piano_pat_01", {"variant": "cream_pot"})
	var pbench_uid: String = _place_in_room(ctx, r_sal, "in_piano_bench_velvet", "bench_piano_pat_01", 0.34, 0.38, 0.0, {
		"variant": "lavender_velvet",
		"clearance": 0.14,
		"required": true
	})

	var dessert_w: float = InteriorGen._snap_step(float(r_sal["w"]) * 0.36, 1.7, 2.6, 0.45)
	var tbl_uid: String = _place_in_room(ctx, r_sal, "ugc_long_feast_table", "table_pat_dessert_01", 0.74, 0.56, 0.0, {
		"variant": "lavender_tea",
		"ugc_params": {"width_m": dessert_w, "depth_m": 1.12, "height_m": 1.18, "auto_tableware": false},
		"clearance": 0.16
	})
	ctx.place_on_host(tbl_uid, "tier_0", -0.46, 0.0, "prop_espresso_cake_stand", "cake_pat_2f_01", {"variant": "default", "rot_y_rel": 8.0})
	var sal_tea: String = ctx.place_on_host(tbl_uid, "tier_0", 0.46, 0.0, "prop_teapot_cups", "teapot_pat_2f_01", {
		"variant": "coral_pot",
		"state": {"active_heat": false}
	})
	var settee_uid: String = _place_in_room(ctx, r_sal, "ugc_bentwood_bistro_settee", "settee_pat_2f_01", 0.76, 0.24, 0.0, {
		"variant": "coral_rattan",
		"ugc_params": {"width_m": 1.50},
		"clearance": 0.16,
		"required": true
	})
	_place_room_window(ctx, r_sal, "window_round_rose", "win_rose_pat_2f_01", 0.52, "default")
	var sal_sconce: String = ctx.place_wall("back", lerpf(float(r_sal["x0"]), float(r_sal["x1"]), 0.80), "wall_sconce_double_candle", "sconce_pat_sal_01", {
		"variant": "rose_copper",
		"state": {"powered": false, "dim_level": 1.15}
	})
	ctx.add_seat_link_pair("lnk_pat2f_piano", pbench_uid, piano_uid, "start_playing", "stop_playing")
	ctx.add_seat_link_pair("lnk_pat2f_piano_lamp", pbench_uid, piano_lamp, "turn_on", "turn_off")
	ctx.add_seat_link_pair("lnk_pat2f_settee_tea", settee_uid, sal_tea, "activate_heat", "deactivate_heat")
	ctx.add_seat_link_pair("lnk_pat2f_settee_sconce", settee_uid, sal_sconce, "turn_on", "turn_off")


static func _garden(ctx, r_gdn: Dictionary) -> void:
	_place_in_room(ctx, r_gdn, "in_rug_sage_large", "rug_pat_gdn_01", 0.50, 0.52, 0.0, {"variant": "coral_warm"})
	var daybed_uid: String = _place_in_room(ctx, r_gdn, "in_window_daybed_bench", "daybed_pat_2f_01", 0.48, 0.16, 0.0, {
		"variant": "sage_linen",
		"clearance": 0.16,
		"required": true
	})
	var bar_w: float = InteriorGen._snap_step(float(r_gdn["w"]) * 0.34, 1.4, 2.4, 0.5)
	var bar_uid: String = _place_in_room(ctx, r_gdn, "ugc_partition_half_counter", "bar_pat_2f_01", 0.72, 0.56, 0.0, {
		"variant": "terracotta_bistro",
		"ugc_params": {"width_m": bar_w, "height_m": 1.12, "depth_m": 0.48},
		"clearance": 0.18
	})
	ctx.place_on_host(bar_uid, "tier_0", -0.38, 0.0, "prop_espresso_cake_stand", "cake_pat_gdn_01", {"variant": "matcha_tea"})

	var arm_gdn: String = _place_in_room(ctx, r_gdn, "in_armchair_coral", "armchair_pat_gdn_01", 0.24, 0.56, 26.0, {
		"variant": "lavender",
		"clearance": 0.16,
		"required": true
	})
	_place_in_room(ctx, r_gdn, "ugc_planter_trellis", "trellis_pat_2f_01", 0.84, 0.26, -90.0, {
		"variant": "stone_lavender",
		"ugc_params": {"width_m": 1.65, "has_trellis": true},
		"clearance": 0.16
	})
	_place_room_window(ctx, r_gdn, "ugc_indoor_daylight_window", "win_pat_gdn_01", 0.48, "blush_curtain", 2.0)
	ctx.place_wall("right", -ctx.hz * 0.42, "wall_painting_landscape", "painting_pat_2f_01", {"variant": "lavender_hills"})
	var lamp_uid: String = _place_in_room(ctx, r_gdn, "in_floor_lamp", "floor_lamp_01", 0.12, 0.22, 0, {"state": {"powered": true}})
	var sal_tea: String = ctx.place_on_host(bar_uid, "tier_0", 0.44, 0.0, "prop_teapot_cups", "tea_garden", {"state": {"active_heat": false}})
	ctx.add_seat_link_pair("lnk_pat2f_gdn_lamp", daybed_uid, lamp_uid, "turn_on", "turn_off")
	ctx.add_seat_link_pair("lnk_pat2f_gdn_tea", arm_gdn, sal_tea, "activate_heat", "deactivate_heat")


static func _office(ctx, r_off: Dictionary) -> void:
	_place_in_room(ctx, r_off, "in_rug_parlor_large", "rug_guild_office_01", 0.48, 0.52, 0.0, {"variant": "ocean_navy"})
	_place_in_room(ctx, r_off, "in_writing_desk", "desk_guild_2f_01", 0.34, 0.24, 0.0, {
		"variant": "walnut",
		"clearance": 0.18
	})
	var exec_chair: String = _place_in_room(ctx, r_off, "in_chair_wood", "chair_guild_exec_01", 0.34, 0.44, 180.0, {
		"variant": "walnut",
		"clearance": 0.16,
		"required": true
	})
	var guest_arm: String = _place_in_room(ctx, r_off, "in_armchair_coral", "armchair_guild_2f_01", 0.78, 0.64, -28.0 + ctx.jitter(5.0), {
		"variant": "ochre",
		"clearance": 0.18,
		"required": true
	})
	var brief_w: float = InteriorGen._snap_step(float(r_off["w"]) * 0.28, 1.7, 2.6, 0.45)
	var brief_tbl: String = _place_in_room(ctx, r_off, "ugc_long_feast_table", "table_guild_brief_01", 0.76, 0.34, 0.0, {
		"variant": "walnut_coral",
		"ugc_params": {"width_m": brief_w, "depth_m": 1.18, "height_m": 1.18, "auto_tableware": false},
		"clearance": 0.18
	})
	var off_tea: String = ctx.place_on_host(brief_tbl, "tier_0", -0.48, 0.0, "prop_teapot_cups", "teapot_guild_2f_01", {
		"variant": "ochre_pot",
		"state": {"active_heat": false}
	})
	ctx.place_on_host(brief_tbl, "tier_0", 0.48, 0.0, "prop_book_stack", "charter_guild_2f_01", {"variant": "default", "rot_y_rel": -10.0})

	var trunk_uid: String = _place_in_room(ctx, r_off, "in_wooden_trunk", "trunk_guild_2f_01", 0.18, 0.72, 0.0, {
		"variant": "navy_trunk",
		"clearance": 0.16
	})
	var off_lamp: String = ctx.place_on_host(trunk_uid, "tier_0", -0.44, 0.0, "prop_table_lamp", "lamp_guild_desk_01", {
		"variant": "iron_lamp",
		"state": {"powered": true, "dim_level": 1.10}
	})
	var off_radio: String = ctx.place_on_host(trunk_uid, "tier_0", 0.42, 0.0, "ext_vintage_radio", "radio_guild_2f_01", {
		"variant": "alt_2_fabric_ochre",
		"state": {"playing": false}
	})
	var lamp_uid: String = _place_in_room(ctx, r_off, "in_floor_lamp", "floor_lamp_01", 0.12, 0.22, 0.0, {
		"state": {"powered": false, "dim_level": 1.20},
		"clearance": 0.16,
		"required": true
	})
	var alcove_uid: String = _place_in_room(ctx, r_off, "ugc_arched_curio_alcove", "alcove_guild_2f_01", 0.78, 0.10, 0.0, {
		"variant": "cream_library",
		"ugc_params": {"width_m": 2.25, "height_m": 2.45, "tiers": 3, "has_keystone": true},
		"clearance": 0.16
	})
	ctx.place_on_host(alcove_uid, "tier_1", 0.0, 0.0, "ugc_ceramic_tea_service", "trophy_tea_guild_2f_01", {
		"variant": "default",
		"ugc_params": {"width_m": 0.72, "tea_style": "porcelain", "has_teapot": true}
	})
	ctx.place_on_host(alcove_uid, "tier_2", 0.0, 0.0, "prop_book_stack", "annals_guild_2f_01", {"variant": "pastel"})

	_place_room_window(ctx, r_off, "window_round_rose", "win_rose_guild_2f_01", 0.36, "slate_ring")
	ctx.place_wall("left", -ctx.hz * 0.44, "wall_banner_tapestry", "banner_guild_2f_01", {"variant": "coral_gold"})
	ctx.place_wall("back", lerpf(float(r_off["x0"]), float(r_off["x1"]), 0.56), "wall_clock_pendulum", "clock_guild_2f_01", {"variant": "default"})
	var off_sconce: String = ctx.place_wall("back", lerpf(float(r_off["x0"]), float(r_off["x1"]), 0.18), "wall_sconce_double_candle", "sconce_guild_2f_01", {
		"variant": "wrought_iron",
		"state": {"powered": false, "dim_level": 1.18}
	})
	ctx.add_seat_link_pair("lnk_guild2f_exec_lamp", exec_chair, off_lamp, "turn_on", "turn_off")
	ctx.add_seat_link_pair("lnk_guild2f_exec_sconce", exec_chair, off_sconce, "turn_on", "turn_off")
	ctx.add_seat_link_pair("lnk_guild2f_guest_lamp", guest_arm, lamp_uid, "turn_on", "turn_off")
	ctx.add_seat_link_pair("lnk_guild2f_guest_radio", guest_arm, off_radio, "start_playing", "stop_playing")
	ctx.add_seat_link_pair("lnk_guild2f_guest_tea", guest_arm, off_tea, "activate_heat", "deactivate_heat")


static func _archives(ctx, r_arc: Dictionary) -> void:
	_place_in_room(ctx, r_arc, "in_rug_sage_large", "rug_guild_archive_01", 0.50, 0.54, 0.0, {"variant": "default"})
	_place_in_room(ctx, r_arc, "in_bookcase_double", "bookcase_archive_01", 0.32, 0.10, 0.0, {
		"variant": "default",
		"clearance": 0.14
	})
	var shelf_w: float = InteriorGen._snap_step(float(r_arc["w"]) * 0.28, 1.85, 2.75, 0.45)
	var shelf_uid: String = _place_in_room(ctx, r_arc, "ugc_bookshelf_curio", "shelf_archive_01", 0.78, 0.12, 0.0, {
		"variant": "sage_library",
		"ugc_params": {"width_m": shelf_w, "height_m": 3.85, "depth_m": 0.72, "tiers": 4},
		"clearance": 0.14
	})
	ctx.place_on_host(shelf_uid, "tier_1", -0.38, 0.04, "prop_book_stack", "ledger_archive_01", {"variant": "default"})
	ctx.place_on_host(shelf_uid, "tier_2", 0.36, 0.04, "prop_potted_herb", "herb_archive_01", {"variant": "teal_pot"})

	var cab_uid: String = _place_in_room(ctx, r_arc, "ext_apothecary_cabinet", "cabinet_archive_01", 0.88, 0.52, -90.0, {
		"variant": "alt_2_stone_slate",
		"clearance": 0.16
	})
	var arc_lamp: String = ctx.place_on_host(cab_uid, "tier_0", -0.68, 0.0, "prop_table_lamp", "lamp_archive_01", {
		"variant": "iron_lamp",
		"state": {"powered": false, "dim_level": 1.12}
	})
	ctx.place_on_host(cab_uid, "tier_0", 0.56, 0.0, "prop_book_stack", "codex_archive_01", {"variant": "pastel"})

	var rd_w: float = InteriorGen._snap_step(float(r_arc["w"]) * 0.28, 1.7, 2.6, 0.45)
	var rd_tbl: String = _place_in_room(ctx, r_arc, "ugc_long_feast_table", "table_archive_read_01", 0.42, 0.46, 0.0, {
		"variant": "default",
		"ugc_params": {"width_m": rd_w, "depth_m": 1.18, "height_m": 1.18, "auto_tableware": false},
		"clearance": 0.18
	})
	ctx.place_on_host(rd_tbl, "tier_0", -0.42, 0.0, "prop_book_stack", "minutes_archive_01", {"variant": "default"})
	ctx.place_on_host(rd_tbl, "tier_0", 0.44, 0.0, "prop_espresso_cake_stand", "coffee_archive_01", {"variant": "navy_gold"})

	var arc_chair: String = _place_in_room(ctx, r_arc, "in_chair_wood", "chair_archive_01", 0.18, 0.46, 86.0, {
		"variant": "walnut",
		"clearance": 0.16,
		"required": true
	})
	_place_in_room(ctx, r_arc, "in_chair_wood", "chair_archive_02", 0.66, 0.46, -86.0, {
		"variant": "sage",
		"clearance": 0.16
	})
	var vinyl_uid: String = _place_in_room(ctx, r_arc, "ugc_vinyl_record_stand", "vinyl_archive_01", 0.18, 0.76, 0.0, {
		"variant": "walnut_retro",
		"state": {"playing": false},
		"clearance": 0.16
	})
	var arc_tea: String = ctx.place_on_host(vinyl_uid, "tier_1", 0.28, 0.0, "prop_teapot_cups", "teapot_archive_01", {
		"variant": "cream_pot",
		"state": {"active_heat": false}
	})

	_place_room_window(ctx, r_arc, "ugc_indoor_daylight_window", "win_archive_01", 0.56, "teal_cottage", 2.0)
	ctx.place_wall("right", -ctx.hz * 0.42, "wall_painting_landscape", "painting_archive_01", {"variant": "sunset"})
	var arc_sconce: String = ctx.place_wall("back", lerpf(float(r_arc["x0"]), float(r_arc["x1"]), 0.16), "wall_sconce_double_candle", "sconce_archive_01", {
		"variant": "wrought_iron",
		"state": {"powered": false, "dim_level": 1.15}
	})
	ctx.add_seat_link_pair("lnk_guild2f_arc_lamp", arc_chair, arc_lamp, "turn_on", "turn_off")
	ctx.add_seat_link_pair("lnk_guild2f_arc_vinyl", arc_chair, vinyl_uid, "start_playing", "stop_playing")
	ctx.add_seat_link_pair("lnk_guild2f_arc_tea", arc_chair, arc_tea, "activate_heat", "deactivate_heat")
	ctx.add_seat_link_pair("lnk_guild2f_arc_sconce", arc_chair, arc_sconce, "turn_on", "turn_off")


static func _furnish_ugc_study_atelier(ctx, r_sec: Dictionary) -> void:
	_place_in_room(ctx, r_sec, "in_rug_sage_large", "rug_ugc_sec_01", 0.50, 0.52, 0.0, {"variant": "default"})
	_place_in_room(ctx, r_sec, "in_writing_desk", "desk_ugc_2f_01", 0.36, 0.20, 0.0, {"variant": "walnut", "clearance": 0.16})
	var desk_chair: String = _place_in_room(ctx, r_sec, "in_chair_wood", "chair_ugc_desk_01", 0.36, 0.42, 180.0, {
		"variant": "walnut",
		"clearance": 0.16,
		"required": true
	})
	var shelf_w: float = InteriorGen._snap_step(float(r_sec["w"]) * 0.28, 1.85, 2.75, 0.45)
	var shelf_uid: String = _place_in_room(ctx, r_sec, "ugc_bookshelf_curio", "shelf_ugc_2f_01", 0.80, 0.12, 0.0, {
		"variant": "sage_library",
		"ugc_params": {"width_m": shelf_w, "height_m": 3.85, "depth_m": 0.72, "tiers": 4},
		"clearance": 0.14
	})
	ctx.place_on_host(shelf_uid, "tier_1", -0.34, 0.04, "prop_book_stack", "books_ugc_shelf_01", {"variant": "default"})
	ctx.place_on_host(shelf_uid, "tier_2", 0.32, 0.04, "prop_potted_herb", "herb_ugc_shelf_01", {"variant": "teal_pot"})

	var vinyl_uid: String = _place_in_room(ctx, r_sec, "ugc_vinyl_record_stand", "vinyl_ugc_2f_01", 0.84, 0.46, -90.0, {
		"variant": "walnut_retro",
		"state": {"playing": false},
		"clearance": 0.16
	})
	var sec_tea: String = ctx.place_on_host(vinyl_uid, "tier_1", 0.28, 0.0, "prop_teapot_cups", "teapot_ugc_sec_01", {
		"variant": "cream_pot",
		"state": {"active_heat": false}
	})
	_place_in_room(ctx, r_sec, "in_artist_easel_canvas", "easel_ugc_2f_01", 0.80, 0.78, -32.0, {
		"variant": String(ctx.pick(["default", "sunset_canvas"], "sunset_canvas")),
		"clearance": 0.18
	})
	var sec_arm: String = _place_in_room(ctx, r_sec, "in_armchair_coral", "armchair_ugc_sec_01", 0.20, 0.74, 24.0, {
		"variant": "teal",
		"clearance": 0.16
	})
	_place_room_window(ctx, r_sec, "window_arched_2f", "win_ugc_sec_01", 0.42, "sage_trim")
	ctx.place_wall("right", -ctx.hz * 0.42, "wall_coat_rack", "coat_ugc_2f_01", {"variant": "teal_scarf"})
	var sec_sconce: String = ctx.place_wall("back", lerpf(float(r_sec["x0"]), float(r_sec["x1"]), 0.18), "wall_sconce_double_candle", "sconce_ugc_sec_01", {
		"variant": "wrought_iron",
		"state": {"powered": false, "dim_level": 1.15}
	})
	var seat_main: String = desk_chair if not desk_chair.is_empty() else sec_arm
	ctx.add_seat_link_pair("lnk_ugc2f_sec_vinyl", seat_main, vinyl_uid, "start_playing", "stop_playing")
	ctx.add_seat_link_pair("lnk_ugc2f_sec_tea", seat_main, sec_tea, "activate_heat", "deactivate_heat")
	ctx.add_seat_link_pair("lnk_ugc2f_sec_sconce", seat_main, sec_sconce, "turn_on", "turn_off")


static func _furnish_ugc_tea_study(ctx, r_sec: Dictionary) -> void:
	_place_in_room(ctx, r_sec, "in_rug_sage_large", "rug_ugc_tea_01", 0.50, 0.50, 0.0, {"variant": "default"})
	var chabudai_uid: String = _place_in_room(ctx, r_sec, "ugc_tea_low_chabudai", "chabudai_ugc_2f_01", 0.46, 0.44, 0.0, {
		"variant": String(ctx.pick(["default", "lavender_zabuton"], "default")),
		"clearance": 0.18,
		"required": true
	})
	var cab_uid: String = _place_in_room(ctx, r_sec, "ext_apothecary_cabinet", "cabinet_ugc_2f_01", 0.42, 0.12, 0.0, {
		"variant": "alt_1_wood_oak",
		"clearance": 0.14
	})
	var cab_lamp: String = ctx.place_on_host(cab_uid, "tier_0", -0.68, 0.0, "prop_table_lamp", "lamp_ugc_tea_01", {
		"variant": "default",
		"state": {"powered": false, "dim_level": 1.10}
	})
	var cab_tea: String = ctx.place_on_host(cab_uid, "tier_0", 0.58, 0.0, "prop_teapot_cups", "teapot_ugc_tea_01", {
		"variant": "ochre_pot",
		"state": {"active_heat": false}
	})
	var alcove_uid: String = _place_in_room(ctx, r_sec, "ugc_arched_curio_alcove", "alcove_ugc_tea_01", 0.86, 0.42, -90.0, {
		"variant": "sage_museum",
		"ugc_params": {"width_m": 1.8, "height_m": 2.45, "tiers": 3, "has_keystone": true},
		"clearance": 0.16
	})
	ctx.place_on_host(alcove_uid, "tier_1", 0.0, 0.0, "ugc_ceramic_tea_service", "tea_ugc_alcove_01", {
		"variant": "jade_walnut",
		"ugc_params": {"width_m": 0.72, "tea_style": "celadon", "has_teapot": true}
	})
	ctx.place_on_host(alcove_uid, "tier_2", 0.0, 0.0, "prop_potted_herb", "herb_ugc_alcove_01", {"variant": "cream_pot"})
	_place_in_room(ctx, r_sec, "in_planter_tall", "planter_ugc_tea_01", 0.84, 0.82, -20.0, {"variant": "teal_pot"})
	_place_room_window(ctx, r_sec, "window_round_rose", "win_ugc_tea_01", 0.50, "terracotta_ring")
	ctx.place_wall("right", -ctx.hz * 0.40, "wall_wisteria_vine", "vine_ugc_tea_01", {"variant": "white_jasmine"})
	var tea_sconce: String = ctx.place_wall("back", lerpf(float(r_sec["x0"]), float(r_sec["x1"]), 0.22), "wall_sconce_double_candle", "sconce_ugc_tea_01", {
		"variant": "rose_copper",
		"state": {"powered": false, "dim_level": 1.15}
	})
	ctx.add_seat_link_pair("lnk_ugc2f_tea_lamp", chabudai_uid, cab_lamp, "turn_on", "turn_off")
	ctx.add_seat_link_pair("lnk_ugc2f_tea_pot", chabudai_uid, cab_tea, "activate_heat", "deactivate_heat")
	ctx.add_seat_link_pair("lnk_ugc2f_tea_sconce", chabudai_uid, tea_sconce, "turn_on", "turn_off")


static func _furnish_ugc_music_lounge(ctx, r_sec: Dictionary) -> void:
	_place_in_room(ctx, r_sec, "in_rug_sage_large", "rug_ugc_music_01", 0.50, 0.54, 0.0, {"variant": "lavender"})
	var piano_uid: String = _place_in_room(ctx, r_sec, "in_piano_upright", "piano_ugc_2f_01", 0.36, 0.14, 0.0, {
		"variant": String(ctx.pick(["cream_conservatory", "default", "sage_vintage"], "cream_conservatory")),
		"state": {"playing": false},
		"clearance": 0.14
	})
	var p_lamp: String = ctx.place_on_host(piano_uid, "tier_0", -0.66, 0.0, "prop_table_lamp", "lamp_ugc_piano_01", {
		"variant": "coral_lamp",
		"state": {"powered": false, "dim_level": 1.10}
	})
	ctx.place_on_host(piano_uid, "tier_0", 0.66, 0.0, "prop_potted_herb", "herb_ugc_piano_01", {"variant": "cream_pot"})
	var pbench_uid: String = _place_in_room(ctx, r_sec, "in_piano_bench_velvet", "bench_ugc_piano_01", 0.36, 0.38, 0.0, {
		"variant": String(ctx.pick(["lavender_velvet", "teal_velvet", "default"], "lavender_velvet")),
		"clearance": 0.14,
		"required": true
	})

	_place_in_room(ctx, r_sec, "in_hutch_china_cabinet", "hutch_ugc_2f_01", 0.80, 0.14, 0.0, {
		"variant": String(ctx.pick(["walnut_classic", "lavender_tea"], "walnut_classic")),
		"clearance": 0.14
	})
	var tbl_w: float = InteriorGen._snap_step(float(r_sec["w"]) * 0.28, 1.7, 2.4, 0.45)
	var tbl_uid: String = _place_in_room(ctx, r_sec, "ugc_long_feast_table", "table_ugc_tea_01", 0.76, 0.56, 0.0, {
		"variant": "default",
		"ugc_params": {"width_m": tbl_w, "depth_m": 1.12, "height_m": 1.18, "auto_tableware": false},
		"clearance": 0.16
	})
	var sec_tea: String = ctx.place_on_host(tbl_uid, "tier_0", -0.42, 0.0, "prop_teapot_cups", "teapot_ugc_music_01", {
		"variant": "coral_pot",
		"state": {"active_heat": false}
	})
	ctx.place_on_host(tbl_uid, "tier_0", 0.44, 0.0, "prop_bread_basket", "bread_ugc_music_01", {"variant": "default"})
	var sec_chair: String = _place_in_room(ctx, r_sec, "in_chair_wood", "chair_ugc_music_01", 0.78, 0.80, 180.0, {
		"variant": "cream",
		"clearance": 0.16,
		"required": true
	})
	_place_room_window(ctx, r_sec, "ugc_indoor_daylight_window", "win_ugc_music_01", 0.52, "blush_curtain", 2.0)
	ctx.place_wall("right", -ctx.hz * 0.42, "wall_banner_tapestry", "tapestry_ugc_2f_01", {"variant": "lavender"})
	var sec_sconce: String = ctx.place_wall("back", lerpf(float(r_sec["x0"]), float(r_sec["x1"]), 0.16), "wall_sconce_double_candle", "sconce_ugc_music_01", {
		"variant": "rose_copper",
		"state": {"powered": false, "dim_level": 1.15}
	})
	ctx.add_seat_link_pair("lnk_ugc2f_piano", pbench_uid, piano_uid, "start_playing", "stop_playing")
	ctx.add_seat_link_pair("lnk_ugc2f_piano_lamp", pbench_uid, p_lamp, "turn_on", "turn_off")
	ctx.add_seat_link_pair("lnk_ugc2f_music_tea", sec_chair, sec_tea, "activate_heat", "deactivate_heat")
	ctx.add_seat_link_pair("lnk_ugc2f_music_sconce", sec_chair, sec_sconce, "turn_on", "turn_off")
