extends RefCounted
class_name IsleVoxelToolMotion
## Complete 3D Voxel Tool, Item Pickup & World/Indoor Interaction Choreography + Voxel Micro-VFX Engine for MaiValley.
##
## Drives full-body 3D voxel animations (torso twist/bow, neck-coupled head gaze/tilt, pelvis crouch/hop/twirl,
## active & off-hand shoulder/elbow poses, leg lunges, free-hand routing while holding umbrella/tools,
## and two-handed pocket-tuck) + palm-anchored 3D tool swing/pour/aim arcs + crisp V=0.0625m voxel micro-VFX.

const PaintShader = preload("res://shaders/voxel_character.gdshader")
const V: float = 0.0625

const ACTION_ALIASES: Dictionary = {
	"net": "swing_net",
	"swing_net": "swing_net",
	"axe": "chop_axe",
	"chop_axe": "chop_axe",
	"chop_tree": "chop_axe",
	"fell_tree": "chop_axe",
	"chop_stump": "chop_axe",
	"shovel": "dig_shovel",
	"dig_shovel": "dig_shovel",
	"shovel_cell": "dig_shovel",
	"dig_comm_part": "dig_shovel",
	"hit_rock": "hit_rock",
	"water": "water_can",
	"water_can": "water_can",
	"water_cell": "water_can",
	"watering_can": "water_can",
	"slingshot": "shoot_slingshot",
	"shoot_slingshot": "shoot_slingshot",
	"shoot_balloon": "shoot_slingshot",
	"vault": "vault_river",
	"vault_river": "vault_river",
	"vault_pole": "vault_river",
	"ladder": "climb_cliff",
	"climb_cliff": "climb_cliff",
	"wand": "star_wand",
	"star_wand": "star_wand",
	"pinwheel": "pinwheel",
	"uchiwa_fan": "uchiwa_fan",
	"fan": "uchiwa_fan",
	"glow_lightstick": "glow_lightstick",
	"lightstick": "glow_lightstick",
	"spring_lantern": "spring_lantern_hand",
	"spring_lantern_hand": "spring_lantern_hand",
	"gift_sack": "gift_sack",
	# --- Bare-hand pickup & world/indoor interaction actions ---
	"pickup": "pickup_ground",
	"pickup_ground": "pickup_ground",
	"pickup_item": "pickup_ground",
	"pickup_bottle": "pickup_ground",
	"gather": "pickup_ground",
	"pluck": "pluck_harvest",
	"pluck_harvest": "pluck_harvest",
	"harvest_crop": "pluck_harvest",
	"pluck_weed": "pluck_harvest",
	"pluck_flower": "pluck_harvest",
	"pickup_surface": "pickup_surface",
	"take_surface": "pickup_surface",
	"claim_mail": "pickup_surface",
	"buy_item": "pickup_surface",
	"place": "place_item",
	"place_item": "place_item",
	"place_furniture": "place_item",
	"stow_furniture": "place_item",
	"plant_seed": "place_item",
	"bury_item": "place_item",
	"drop": "drop_item",
	"drop_item": "drop_item",
	"scatter_bait": "drop_item",
	"shake_tree": "shake_tree",
	"tree": "shake_tree",
	"harvest": "shake_tree",
	"shake_money_tree": "shake_tree",
	"interact_touch": "interact_touch",
	"touch": "interact_touch",
	"toggle_switch": "interact_touch",
	"open_door": "interact_touch",
	"knock_door": "interact_touch",
	"tap_terminal": "interact_touch",
	"craft_work": "craft_work",
	"craft": "craft_work",
	"diy_craft": "craft_work",
	"customize_diy": "craft_work",
	"cook_stir": "cook_stir",
	"cook": "cook_stir",
	"cooking": "cook_stir",
	"present_item": "present_item",
	"give_item": "present_item",
	"trade_item": "present_item",
	"donate_item": "present_item",
	"eat_item": "eat_item",
	"eat": "eat_item",
	"eat_meal": "eat_item",
	# --- Nintendo-grade autonomous micro-life & vignette choreographies ---
	"stretch_yawn": "stretch_yawn",
	"stretch": "stretch_yawn",
	"yawn": "stretch_yawn",
	"sip_drink": "sip_drink",
	"sip": "sip_drink",
	"drink_tea": "sip_drink",
	"turn_page": "turn_page",
	"flip_page": "turn_page",
	"swing_legs": "swing_legs",
	"dangle_legs": "swing_legs",
	"doze_nod": "doze_nod",
	"nod_off": "doze_nod",
	"hum_sway": "hum_sway",
	"hum": "hum_sway",
	"sway_music": "hum_sway",
	"warm_hands": "warm_hands",
	"warm_fire": "warm_hands",
	"admire_mirror": "admire_mirror",
	"check_mirror": "admire_mirror",
	"sketch_paint": "sketch_paint",
	"paint_easel": "sketch_paint",
	"play_instrument": "play_instrument",
	"play_piano": "play_instrument",
	"sky_gaze_wish": "sky_gaze_wish",
	"star_wish": "sky_gaze_wish",
	# --- Tomodachi Life ("人森") signature quirks, camera reactions & duo mini-games ---
	"floor_roll": "floor_roll",
	"gorogoro": "floor_roll",
	"floor_sit_relax": "floor_sit_relax",
	"floor_sit": "floor_sit_relax",
	"fourth_wall_wave": "fourth_wall_wave",
	"screen_wave": "fourth_wall_wave",
	"camera_shy_blush": "camera_shy_blush",
	"shy_blush": "camera_shy_blush",
	"chin_think_eureka": "chin_think_eureka",
	"eureka": "chin_think_eureka",
	"food_bliss_spin": "food_bliss_spin",
	"favorite_food_spin": "food_bliss_spin",
	"cute_sneeze_hiccup": "cute_sneeze_hiccup",
	"sneeze": "cute_sneeze_hiccup",
	"window_peek": "window_peek",
	"peek_window": "window_peek",
	"rps_throw": "rps_throw",
	"rps_win": "rps_win",
	"rps_lose": "rps_lose",
	"sync_happy_dance": "sync_happy_dance",
	"happy_dance": "sync_happy_dance",
}

const ACTION_DURATIONS: Dictionary = {
	"swing_net": 0.44,
	"chop_axe": 0.48,
	"dig_shovel": 0.52,
	"hit_rock": 0.40,
	"water_can": 0.74,
	"shoot_slingshot": 0.50,
	"vault_river": 0.56,
	"climb_cliff": 0.58,
	"star_wand": 0.68,
	"pinwheel": 0.90,
	"uchiwa_fan": 0.60,
	"glow_lightstick": 0.64,
	"spring_lantern_hand": 0.58,
	"gift_sack": 0.54,
	"pickup_ground": 0.48,
	"pluck_harvest": 0.54,
	"pickup_surface": 0.44,
	"place_item": 0.48,
	"drop_item": 0.42,
	"shake_tree": 0.62,
	"interact_touch": 0.38,
	"craft_work": 0.72,
	"cook_stir": 0.74,
	"present_item": 0.52,
	"eat_item": 0.66,
	"stretch_yawn": 1.08,
	"sip_drink": 0.96,
	"turn_page": 0.74,
	"swing_legs": 1.24,
	"doze_nod": 1.48,
	"hum_sway": 1.36,
	"warm_hands": 1.16,
	"admire_mirror": 1.12,
	"sketch_paint": 1.26,
	"play_instrument": 1.30,
	"sky_gaze_wish": 1.18,
	"floor_roll": 2.32,
	"floor_sit_relax": 2.18,
	"fourth_wall_wave": 1.48,
	"camera_shy_blush": 1.54,
	"chin_think_eureka": 1.58,
	"food_bliss_spin": 1.66,
	"cute_sneeze_hiccup": 1.16,
	"window_peek": 1.72,
	"rps_throw": 1.14,
	"rps_win": 1.08,
	"rps_lose": 1.14,
	"sync_happy_dance": 1.86,
}

const ONE_HAND_INTERACT_KINDS: Array[String] = [
	"pickup_ground",
	"pickup_surface",
	"drop_item",
	"interact_touch",
	"admire_mirror",
	"sky_gaze_wish",
]

const MICRO_LIFE_PROP_KEEP_KINDS: Array[String] = [
	"sip_drink",
	"turn_page",
	"swing_legs",
	"doze_nod",
	"hum_sway",
	"sketch_paint",
]

const TWO_HAND_TUCK_KINDS: Array[String] = [
	"pluck_harvest",
	"place_item",
	"shake_tree",
	"craft_work",
	"cook_stir",
	"present_item",
	"eat_item",
	"stretch_yawn",
	"warm_hands",
	"play_instrument",
	"floor_roll",
	"floor_sit_relax",
	"fourth_wall_wave",
	"camera_shy_blush",
	"chin_think_eureka",
	"food_bliss_spin",
	"cute_sneeze_hiccup",
	"window_peek",
	"rps_throw",
	"rps_win",
	"rps_lose",
	"sync_happy_dance",
]


static func normalize_kind(raw_kind: String) -> String:
	var k := raw_kind.strip_edges().to_lower()
	return String(ACTION_ALIASES.get(k, ""))


static func duration_for(kind: String) -> float:
	var k := normalize_kind(kind)
	return float(ACTION_DURATIONS.get(k, 0.48))


static func is_bare_hand_action(kind: String) -> bool:
	var k := normalize_kind(kind)
	return ONE_HAND_INTERACT_KINDS.has(k) or TWO_HAND_TUCK_KINDS.has(k) or MICRO_LIFE_PROP_KEEP_KINDS.has(k)


static func is_two_hand_tuck_action(kind: String) -> bool:
	var k := normalize_kind(kind)
	return TWO_HAND_TUCK_KINDS.has(k)


static func _s01(x: float) -> float:
	var t := clampf(x, 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


static func _ease_out(x: float) -> float:
	var t := clampf(x, 0.0, 1.0)
	return 1.0 - pow(1.0 - t, 3.0)


static func _ease_in(x: float) -> float:
	var t := clampf(x, 0.0, 1.0)
	return t * t


static func eval_rig_pose(
	kind: String,
	u_raw: float,
	hold_k: int,
	has_equipped_prop: bool = false,
	holding_umbrella: bool = false
) -> Dictionary:
	## Evaluate 3D voxel rig joint targets for normalized action progress u in [0, 1].
	## Character local coords: +Z forward, +Y up, -X anatomical right (hold_k=0), +X anatomical left (hold_k=1).
	var k := normalize_kind(kind)
	if k.is_empty():
		return {}
	var u := clampf(u_raw, 0.0, 1.0)
	var sx := -1.0 if hold_k == 0 else 1.0 # anatomical X sign of holding arm (-1 right, +1 left)
	# For single-hand bare-hand interactions while holding a prop/umbrella in hold_k, route the reach to the free off-hand!
	var use_free_off_hand := ONE_HAND_INTERACT_KINDS.has(k) and has_equipped_prop
	var rsx := -sx if use_free_off_hand else sx # anatomical X sign of the active reaching hand

	var torso_rot := Vector3.ZERO
	var pelvis_x_v := 0.0
	var pelvis_y_v := 0.0
	var pelvis_z_v := 0.0
	var pelvis_spin_deg := 0.0
	var pelvis_pitch_deg := 0.0
	var pelvis_roll_deg := 0.0
	var head_pillow_z_u := 0.0
	var head_pitch := 0.0
	var head_yaw := 0.0
	var head_roll := 0.0
	var happy_blink := false
	var preserve_umbrella_hold := false
	var seated_ok := false
	var seated_leg_swing := false
	var reading_override := false
	var hold_arm := Vector3(-34.0, 0.0, sx * 18.0)
	var hold_elbow := Vector3(-18.0, 0.0, 0.0)
	var hold_lift := 0.0
	var use_off_arm := false
	var off_arm := Vector3.ZERO
	var off_elbow := Vector3.ZERO
	var off_lift := 0.0
	var use_legs := false
	var leg_hold_x := 0.0
	var leg_off_x := 0.0
	var leg_hold_z := 0.0
	var leg_off_z := 0.0

	match k:
		"swing_net":
			# High overhead anticipation -> explosive downward swoop-slap -> brief hold -> crisp recover!
			if u < 0.28:
				var w := _s01(u / 0.28)
				torso_rot = Vector3(lerpf(0.0, -10.0, w), lerpf(0.0, sx * 14.0, w), 0.0)
				pelvis_y_v = lerpf(0.0, 0.4, w)
				hold_arm = Vector3(lerpf(-56.0, -142.0, w), -sx * 10.0 * w, sx * lerpf(26.0, 22.0, w))
				hold_elbow = Vector3(lerpf(-26.0, -18.0, w), 0.0, 0.0)
				hold_lift = lerpf(0.42, 0.85, w)
			elif u < 0.52:
				var w := _ease_out((u - 0.28) / 0.24)
				torso_rot = Vector3(lerpf(-10.0, 18.0, w), lerpf(sx * 14.0, -sx * 16.0, w), 0.0)
				pelvis_y_v = lerpf(0.4, -0.7, w)
				hold_arm = Vector3(lerpf(-142.0, -18.0, w), -sx * lerpf(10.0, -14.0, w), sx * lerpf(22.0, 12.0, w))
				hold_elbow = Vector3(lerpf(-18.0, -10.0, w), 0.0, 0.0)
				hold_lift = lerpf(0.85, 0.15, w)
				use_off_arm = true
				off_arm = Vector3(lerpf(0.0, 28.0, w), 0.0, -sx * 24.0)
				off_elbow = Vector3(-14.0, 0.0, 0.0)
				use_legs = true
				leg_hold_x = lerpf(0.0, -24.0, w)
				leg_off_x = lerpf(0.0, 20.0, w)
			elif u < 0.72:
				var w := (u - 0.52) / 0.20
				var tremble := sin(w * PI * 2.0) * 3.0
				torso_rot = Vector3(18.0 + tremble * 0.4, -sx * 16.0, 0.0)
				pelvis_y_v = -0.7
				hold_arm = Vector3(-18.0 + tremble, sx * 14.0, sx * 12.0)
				hold_elbow = Vector3(-10.0, 0.0, 0.0)
				hold_lift = 0.15
				use_off_arm = true
				off_arm = Vector3(28.0, 0.0, -sx * 24.0)
				off_elbow = Vector3(-14.0, 0.0, 0.0)
				use_legs = true
				leg_hold_x = -24.0
				leg_off_x = 20.0
			else:
				var w := _s01((u - 0.72) / 0.28)
				torso_rot = Vector3(lerpf(18.0, 0.0, w), lerpf(-sx * 16.0, 0.0, w), 0.0)
				pelvis_y_v = lerpf(-0.7, 0.0, w)
				hold_arm = Vector3(lerpf(-18.0, -56.0, w), lerpf(sx * 14.0, -sx * 12.0, w), sx * lerpf(12.0, 26.0, w))
				hold_elbow = Vector3(lerpf(-10.0, -26.0, w), 0.0, 0.0)
				hold_lift = lerpf(0.15, 0.42, w)
				use_legs = true
				leg_hold_x = lerpf(-24.0, 0.0, w)
				leg_off_x = lerpf(20.0, 0.0, w)

		"chop_axe":
			# Coiled rear-outward backswing -> explosive diagonal cleave -> crisp hitstop -> spring recovery!
			if u < 0.32:
				var w := _s01(u / 0.32)
				torso_rot = Vector3(lerpf(0.0, -8.0, w), lerpf(0.0, sx * 30.0, w), -sx * 6.0 * w)
				pelvis_y_v = lerpf(0.0, -0.35, w)
				hold_arm = Vector3(lerpf(-34.0, -118.0, w), sx * 18.0 * w, sx * lerpf(18.0, 48.0, w))
				hold_elbow = Vector3(lerpf(-18.0, -34.0, w), 0.0, 0.0)
				hold_lift = lerpf(0.0, 0.75, w)
				use_off_arm = true
				off_arm = Vector3(lerpf(0.0, -32.0, w), sx * 18.0 * w, -sx * 16.0)
				off_elbow = Vector3(-28.0 * w, 0.0, 0.0)
			elif u < 0.52:
				var w := _ease_out((u - 0.32) / 0.20)
				torso_rot = Vector3(lerpf(-8.0, 16.0, w), lerpf(sx * 30.0, -sx * 28.0, w), sx * lerpf(-6.0, 8.0, w))
				pelvis_y_v = lerpf(-0.35, -0.8, w)
				hold_arm = Vector3(lerpf(-118.0, -26.0, w), lerpf(sx * 18.0, -sx * 34.0, w), sx * lerpf(48.0, -6.0, w))
				hold_elbow = Vector3(lerpf(-34.0, -14.0, w), 0.0, 0.0)
				hold_lift = lerpf(0.75, 0.15, w)
				use_off_arm = true
				off_arm = Vector3(lerpf(-32.0, 26.0, w), 0.0, -sx * 28.0)
				off_elbow = Vector3(-16.0, 0.0, 0.0)
				use_legs = true
				leg_hold_x = lerpf(0.0, -22.0, w)
				leg_off_x = lerpf(0.0, 22.0, w)
			elif u < 0.68:
				var w := (u - 0.52) / 0.16
				var shock := sin(w * PI * 3.0) * 3.5 * (1.0 - w)
				torso_rot = Vector3(16.0, -sx * 28.0 + shock, sx * 8.0)
				pelvis_y_v = -0.8
				hold_arm = Vector3(-26.0 + shock, -sx * 34.0, -sx * 6.0)
				hold_elbow = Vector3(-14.0, 0.0, 0.0)
				hold_lift = 0.15
				use_off_arm = true
				off_arm = Vector3(26.0, 0.0, -sx * 28.0)
				off_elbow = Vector3(-16.0, 0.0, 0.0)
				use_legs = true
				leg_hold_x = -22.0
				leg_off_x = 22.0
			else:
				var w := _s01((u - 0.68) / 0.32)
				torso_rot = Vector3(lerpf(16.0, 0.0, w), lerpf(-sx * 28.0, 0.0, w), lerpf(sx * 8.0, 0.0, w))
				pelvis_y_v = lerpf(-0.8, 0.0, w)
				hold_arm = Vector3(lerpf(-26.0, -34.0, w), lerpf(-sx * 34.0, 0.0, w), sx * lerpf(-6.0, 18.0, w))
				hold_elbow = Vector3(lerpf(-14.0, -18.0, w), 0.0, 0.0)
				hold_lift = lerpf(0.15, 0.0, w)
				use_legs = true
				leg_hold_x = lerpf(-22.0, 0.0, w)
				leg_off_x = lerpf(22.0, 0.0, w)

		"dig_shovel":
			# Raise shovel -> stab steeply into earth -> heave/scoop dirt upward -> settle!
			if u < 0.24:
				var w := _s01(u / 0.24)
				torso_rot = Vector3(lerpf(0.0, -8.0, w), sx * 10.0 * w, 0.0)
				head_pitch = 6.0 * w
				hold_arm = Vector3(lerpf(-34.0, -96.0, w), 0.0, sx * 22.0)
				hold_elbow = Vector3(lerpf(-18.0, -28.0, w), 0.0, 0.0)
				hold_lift = 0.55 * w
			elif u < 0.48:
				var w := _ease_out((u - 0.24) / 0.24)
				torso_rot = Vector3(lerpf(-8.0, 22.0, w), lerpf(sx * 10.0, -sx * 8.0, w), 0.0)
				pelvis_y_v = lerpf(0.0, -0.9, w)
				head_pitch = lerpf(6.0, 16.0, w)
				hold_arm = Vector3(lerpf(-96.0, -22.0, w), -sx * 10.0 * w, sx * 12.0)
				hold_elbow = Vector3(lerpf(-28.0, -8.0, w), 0.0, 0.0)
				hold_lift = lerpf(0.55, 0.10, w)
				use_off_arm = true
				off_arm = Vector3(lerpf(-10.0, -42.0, w), sx * 14.0 * w, -sx * 10.0)
				off_elbow = Vector3(-18.0, 0.0, 0.0)
				use_legs = true
				leg_hold_x = lerpf(0.0, -26.0, w)
				leg_off_x = lerpf(0.0, 18.0, w)
			elif u < 0.76:
				var w := _s01((u - 0.48) / 0.28)
				torso_rot = Vector3(lerpf(22.0, -6.0, w), lerpf(-sx * 8.0, sx * 10.0, w), 0.0)
				pelvis_y_v = lerpf(-0.9, 0.35, w)
				head_pitch = lerpf(16.0, 0.0, w)
				hold_arm = Vector3(lerpf(-22.0, -76.0, w), lerpf(-sx * 10.0, sx * 10.0, w), sx * 20.0)
				hold_elbow = Vector3(lerpf(-8.0, -30.0, w), 0.0, 0.0)
				hold_lift = lerpf(0.10, 0.48, w)
				use_legs = true
				leg_hold_x = lerpf(-26.0, 0.0, w)
				leg_off_x = lerpf(18.0, 0.0, w)
			else:
				var w := _s01((u - 0.76) / 0.24)
				torso_rot = Vector3(lerpf(-6.0, 0.0, w), lerpf(sx * 10.0, 0.0, w), 0.0)
				pelvis_y_v = lerpf(0.35, 0.0, w)
				hold_arm = Vector3(lerpf(-76.0, -34.0, w), lerpf(sx * 10.0, 0.0, w), sx * 18.0)
				hold_elbow = Vector3(lerpf(-30.0, -18.0, w), 0.0, 0.0)
				hold_lift = lerpf(0.48, 0.0, w)

		"hit_rock":
			# Brisk jab-smack into boulder -> punchy recoil hop back!
			if u < 0.24:
				var w := _s01(u / 0.24)
				torso_rot = Vector3(-6.0 * w, sx * 22.0 * w, 0.0)
				hold_arm = Vector3(lerpf(-34.0, -92.0, w), sx * 14.0 * w, sx * 32.0)
				hold_elbow = Vector3(-32.0, 0.0, 0.0)
				hold_lift = 0.5 * w
			elif u < 0.46:
				var w := _ease_out((u - 0.24) / 0.22)
				torso_rot = Vector3(lerpf(-6.0, 14.0, w), lerpf(sx * 22.0, -sx * 18.0, w), 0.0)
				pelvis_y_v = -0.5 * w
				hold_arm = Vector3(lerpf(-92.0, -44.0, w), lerpf(sx * 14.0, -sx * 16.0, w), sx * 12.0)
				hold_elbow = Vector3(lerpf(-32.0, -10.0, w), 0.0, 0.0)
				hold_lift = lerpf(0.5, 0.2, w)
			else:
				var w := _s01((u - 0.46) / 0.54)
				var kick := sin(w * PI) * 0.75
				torso_rot = Vector3(lerpf(14.0, 0.0, w) - kick * 12.0, lerpf(-sx * 18.0, 0.0, w), 0.0)
				pelvis_y_v = lerpf(-0.5, 0.0, w) + kick
				hold_arm = Vector3(lerpf(-44.0, -34.0, w) - kick * 14.0, lerpf(-sx * 16.0, 0.0, w), sx * 18.0)
				hold_elbow = Vector3(lerpf(-10.0, -18.0, w), 0.0, 0.0)
				hold_lift = lerpf(0.2, 0.0, w)

		"water_can":
			# Gentle lean forward + lift can + steady rocking pour -> gentle return!
			var env := 0.0
			if u < 0.18:
				env = _s01(u / 0.18)
			elif u < 0.82:
				env = 1.0
			else:
				env = 1.0 - _s01((u - 0.82) / 0.18)
			var rock := sin(clampf((u - 0.18) / 0.64, 0.0, 1.0) * TAU * 1.5) * env
			torso_rot = Vector3(12.0 * env, rock * 6.0, 0.0)
			pelvis_y_v = -0.35 * env
			head_pitch = 12.0 * env
			hold_arm = Vector3(lerpf(-34.0, -64.0, env) + rock * 5.0, -sx * 8.0 * env + rock * 8.0, sx * lerpf(18.0, 12.0, env))
			hold_elbow = Vector3(lerpf(-18.0, -28.0, env), 0.0, 0.0)
			hold_lift = 0.22 * env
			use_off_arm = true
			off_arm = Vector3(14.0 * env, 0.0, -sx * 20.0)
			off_elbow = Vector3(-12.0 * env, 0.0, 0.0)

		"shoot_slingshot":
			# Aim slingshot cleanly forward-up ahead of face + off-hand pulls pouch back -> snap release recoil!
			if u < 0.46:
				var w := _s01(u / 0.46)
				torso_rot = Vector3(-10.0 * w, -sx * 10.0 * w, 0.0)
				head_pitch = -18.0 * w
				hold_arm = Vector3(lerpf(-34.0, -82.0, w), -sx * 10.0 * w, sx * 14.0)
				hold_elbow = Vector3(lerpf(-18.0, -8.0, w), 0.0, 0.0)
				hold_lift = 0.35 * w
				use_off_arm = true
				off_arm = Vector3(lerpf(0.0, -68.0, w), sx * 22.0 * w, -sx * 6.0)
				off_elbow = Vector3(lerpf(0.0, -44.0, w), 0.0, 0.0)
				off_lift = 0.25 * w
			elif u < 0.66:
				var w := _ease_out((u - 0.46) / 0.20)
				var kick := sin(w * PI)
				torso_rot = Vector3(-10.0 - kick * 6.0, -sx * 10.0, 0.0)
				pelvis_y_v = kick * 0.45
				head_pitch = -18.0
				hold_arm = Vector3(-82.0 - kick * 14.0, -sx * 10.0, sx * 14.0)
				hold_elbow = Vector3(-8.0, 0.0, 0.0)
				hold_lift = 0.35
				use_off_arm = true
				off_arm = Vector3(lerpf(-68.0, -34.0, w), sx * 10.0, -sx * 24.0)
				off_elbow = Vector3(lerpf(-44.0, -14.0, w), 0.0, 0.0)
				off_lift = lerpf(0.25, 0.1, w)
			else:
				var w := _s01((u - 0.66) / 0.34)
				torso_rot = Vector3(lerpf(-10.0, 0.0, w), lerpf(-sx * 10.0, 0.0, w), 0.0)
				head_pitch = lerpf(-18.0, 0.0, w)
				hold_arm = Vector3(lerpf(-82.0, -34.0, w), lerpf(-sx * 10.0, 0.0, w), sx * 18.0)
				hold_elbow = Vector3(lerpf(-8.0, -18.0, w), 0.0, 0.0)
				hold_lift = lerpf(0.35, 0.0, w)

		"vault_river":
			# Plant pole -> soaring tucked parabolic vault -> cushioned superhero landing!
			var air := sin(clampf((u - 0.12) / 0.76, 0.0, 1.0) * PI) if (u > 0.12 and u < 0.88) else 0.0
			torso_rot = Vector3(lerpf(12.0, -10.0, u) * (0.4 + 0.6 * air), 0.0, 0.0)
			pelvis_y_v = -0.6 * (1.0 - air) * sin(u * PI)
			hold_arm = Vector3(lerpf(-58.0, -110.0, air), 0.0, sx * 14.0)
			hold_elbow = Vector3(-24.0, 0.0, 0.0)
			hold_lift = 0.65 * air
			use_off_arm = true
			off_arm = Vector3(lerpf(-48.0, -96.0, air), 0.0, -sx * 14.0)
			off_elbow = Vector3(-24.0, 0.0, 0.0)
			off_lift = 0.55 * air
			use_legs = true
			leg_hold_x = -46.0 * air
			leg_off_x = -26.0 * air

		"climb_cliff":
			# Alternating rhythmic ladder rung climb (arms & legs pumping in opposite phase!)
			var cyc := sin(u * TAU * 2.5)
			torso_rot = Vector3(8.0, cyc * 6.0, 0.0)
			head_pitch = -10.0
			hold_arm = Vector3(-86.0 + cyc * 32.0, 0.0, sx * 12.0)
			hold_elbow = Vector3(-28.0 - cyc * 14.0, 0.0, 0.0)
			hold_lift = 0.45 + 0.25 * maxf(0.0, cyc)
			use_off_arm = true
			off_arm = Vector3(-86.0 - cyc * 32.0, 0.0, -sx * 12.0)
			off_elbow = Vector3(-28.0 + cyc * 14.0, 0.0, 0.0)
			off_lift = 0.45 + 0.25 * maxf(0.0, -cyc)
			use_legs = true
			leg_hold_x = -cyc * 34.0
			leg_off_x = cyc * 34.0

		"star_wand":
			# Magical Girl 360° celebratory twirl + high radiant star wand flourish!
			var spin_w := _s01(clampf((u - 0.10) / 0.62, 0.0, 1.0))
			pelvis_spin_deg = spin_w * 360.0
			var lift_env := sin(u * PI)
			pelvis_y_v = lift_env * 1.4
			torso_rot = Vector3(-8.0 * lift_env, 0.0, 0.0)
			hold_arm = Vector3(lerpf(-56.0, -138.0, lift_env), -sx * 14.0 * lift_env, sx * lerpf(26.0, 42.0, lift_env))
			hold_elbow = Vector3(lerpf(-26.0, -14.0, lift_env), 0.0, 0.0)
			hold_lift = lerpf(0.42, 0.92, lift_env)
			use_off_arm = true
			off_arm = Vector3(-22.0 * lift_env, 0.0, -sx * (14.0 + 38.0 * lift_env))
			off_elbow = Vector3(-16.0 * lift_env, 0.0, 0.0)

		"pinwheel":
			var env := sin(u * PI)
			torso_rot = Vector3(-4.0 * env, -sx * 8.0 * env, 0.0)
			hold_arm = Vector3(lerpf(-34.0, -78.0, env), -sx * 14.0 * env, sx * 14.0)
			hold_elbow = Vector3(lerpf(-18.0, -42.0, env), 0.0, 0.0)
			hold_lift = 0.35 * env

		"uchiwa_fan":
			var env := sin(u * PI)
			var wave := sin(u * TAU * 3.0)
			torso_rot = Vector3(0.0, wave * 5.0 * env, 0.0)
			hold_arm = Vector3(-68.0 + wave * 12.0 * env, -sx * (16.0 + wave * 14.0 * env), sx * 18.0)
			hold_elbow = Vector3(-34.0 + wave * 16.0 * env, 0.0, 0.0)
			hold_lift = 0.32 * env

		"glow_lightstick":
			var env := sin(u * PI)
			var sway := sin(u * TAU * 2.0)
			pelvis_y_v = absf(sway) * 0.9 * env
			torso_rot = Vector3(-6.0 * env, 0.0, sway * 8.0 * env)
			hold_arm = Vector3(-118.0, 0.0, sx * (24.0 + sway * 34.0 * env))
			hold_elbow = Vector3(-18.0, 0.0, sx * sway * 16.0 * env)
			hold_lift = 0.78 * env

		"spring_lantern_hand":
			var env := sin(u * PI)
			torso_rot = Vector3(-4.0 * env, 0.0, 0.0)
			hold_arm = Vector3(lerpf(-56.0, -84.0, env), 0.0, sx * 18.0)
			hold_elbow = Vector3(-22.0, 0.0, 0.0)
			hold_lift = 0.55 * env

		"gift_sack":
			var bnc := absf(sin(u * PI * 2.0))
			pelvis_y_v = bnc * 1.1
			hold_arm = Vector3(-34.0 - bnc * 28.0, 0.0, sx * 22.0)
			hold_elbow = Vector3(-18.0 - bnc * 18.0, 0.0, 0.0)
			hold_lift = 0.35 * bnc

		# =====================================================================
		# Bare-Hand Pickup & World / Indoor Interaction Choreographies
		# =====================================================================
		"pickup_ground":
			# Staggered knee lunge + neck-coupled bow + downward gaze + ground scoop -> crisp pocket tuck bounce!
			var r_arm := Vector3.ZERO
			var r_elbow := Vector3.ZERO
			var r_lift := 0.0
			var c_env := 0.0
			if u < 0.34:
				var w := _ease_out(u / 0.34)
				c_env = w
				torso_rot = Vector3(27.0 * w, -rsx * 14.0 * w, rsx * 4.0 * w)
				pelvis_y_v = -1.10 * w
				pelvis_z_v = -0.36 * w
				head_pitch = 15.0 * w
				head_yaw = rsx * 6.0 * w
				r_arm = Vector3(lerpf(-10.0, -48.0, w), -rsx * 10.0 * w, lerpf(rsx * 14.0, -rsx * 10.0, w))
				r_elbow = Vector3(lerpf(-8.0, -14.0, w), 0.0, 0.0)
				r_lift = 0.14 * w
				use_legs = true
				var f_leg := -34.0 * w
				var b_leg := 24.0 * w
				leg_hold_x = b_leg if use_free_off_hand else f_leg
				leg_off_x = f_leg if use_free_off_hand else b_leg
			elif u < 0.72:
				var w := _s01((u - 0.34) / 0.38)
				c_env = 1.0 - w * 0.75
				var pop := sin(w * PI)
				torso_rot = Vector3(lerpf(27.0, -4.0, w), lerpf(-rsx * 14.0, rsx * 5.0, w), lerpf(rsx * 4.0, 0.0, w))
				pelvis_y_v = lerpf(-1.10, 0.34, w) + pop * 0.16
				pelvis_z_v = lerpf(-0.36, 0.0, w)
				head_pitch = lerpf(15.0, 4.0, w)
				head_yaw = lerpf(rsx * 6.0, 0.0, w)
				happy_blink = (u >= 0.50 and u <= 0.74)
				r_arm = Vector3(lerpf(-48.0, -54.0, w), lerpf(-rsx * 10.0, -rsx * 16.0, w), lerpf(-rsx * 10.0, -rsx * 16.0, w))
				r_elbow = Vector3(lerpf(-14.0, -48.0, w), 0.0, -rsx * 8.0 * w)
				r_lift = lerpf(0.14, 0.24, w)
				use_legs = true
				var f_leg2 := lerpf(-34.0, 0.0, w)
				var b_leg2 := lerpf(24.0, 0.0, w)
				leg_hold_x = b_leg2 if use_free_off_hand else f_leg2
				leg_off_x = f_leg2 if use_free_off_hand else b_leg2
			else:
				var w := _s01((u - 0.72) / 0.28)
				c_env = (1.0 - w) * 0.25
				torso_rot = Vector3(lerpf(-4.0, 0.0, w), lerpf(rsx * 5.0, 0.0, w), 0.0)
				pelvis_y_v = lerpf(0.34, 0.0, w)
				head_pitch = lerpf(4.0, 0.0, w)
				r_arm = Vector3(lerpf(-54.0, 0.0, w), lerpf(-rsx * 16.0, 0.0, w), lerpf(-rsx * 16.0, rsx * 14.0, w))
				r_elbow = Vector3(lerpf(-48.0, 0.0, w), 0.0, lerpf(-rsx * 8.0, 0.0, w))
				r_lift = lerpf(0.24, 0.0, w)
			use_off_arm = true
			if use_free_off_hand:
				off_arm = r_arm
				off_elbow = r_elbow
				off_lift = r_lift
				if holding_umbrella:
					preserve_umbrella_hold = true
				else:
					hold_arm = Vector3(lerpf(-34.0, 14.0, c_env), 0.0, sx * lerpf(18.0, 30.0, c_env))
					hold_elbow = Vector3(-18.0, 0.0, 0.0)
			else:
				hold_arm = r_arm
				hold_elbow = r_elbow
				hold_lift = r_lift
				off_arm = Vector3(22.0 * c_env, 0.0, -sx * (14.0 + 14.0 * c_env))
				off_elbow = Vector3(-14.0 * c_env, 0.0, 0.0)

		"pluck_harvest":
			# Two-handed stem grip crouch -> brief root-resistance tug -> joyful pop-free recoil hop!
			use_off_arm = true
			use_legs = true
			if u < 0.26:
				var w := _ease_out(u / 0.26)
				torso_rot = Vector3(25.0 * w, 0.0, 0.0)
				pelvis_y_v = -1.14 * w
				pelvis_z_v = -0.34 * w
				head_pitch = 15.0 * w
				hold_arm = Vector3(lerpf(-12.0, -50.0, w), -sx * 8.0 * w, lerpf(sx * 14.0, -sx * 12.0, w))
				hold_elbow = Vector3(-16.0 * w, 0.0, 0.0)
				off_arm = Vector3(lerpf(-12.0, -50.0, w), sx * 8.0 * w, lerpf(-sx * 14.0, sx * 12.0, w))
				off_elbow = Vector3(-16.0 * w, 0.0, 0.0)
				leg_hold_x = -32.0 * w
				leg_off_x = 22.0 * w
			elif u < 0.46:
				var w := (u - 0.26) / 0.20
				var strain := sin(w * TAU * 2.0) * 3.5
				torso_rot = Vector3(lerpf(25.0, 18.0, w) + strain * 0.5, strain * 0.8, 0.0)
				pelvis_y_v = lerpf(-1.14, -1.24, w)
				pelvis_z_v = -0.38
				head_pitch = 14.0
				hold_arm = Vector3(-50.0 + strain, -sx * 10.0, -sx * 13.0)
				hold_elbow = Vector3(-20.0, 0.0, 0.0)
				off_arm = Vector3(-50.0 + strain, sx * 10.0, sx * 13.0)
				off_elbow = Vector3(-20.0, 0.0, 0.0)
				leg_hold_x = -34.0
				leg_off_x = 24.0
			elif u < 0.76:
				var w := _ease_out((u - 0.46) / 0.30)
				var hop := sin(w * PI)
				torso_rot = Vector3(lerpf(18.0, -10.0, w), 0.0, 0.0)
				pelvis_y_v = lerpf(-1.24, 0.15, w) + hop * 0.85
				pelvis_z_v = lerpf(-0.38, 0.15, w)
				head_pitch = lerpf(14.0, -6.0, w)
				happy_blink = true
				hold_arm = Vector3(lerpf(-50.0, -72.0, w), -sx * 12.0, lerpf(-sx * 13.0, sx * 8.0, w))
				hold_elbow = Vector3(lerpf(-20.0, -44.0, w), 0.0, 0.0)
				hold_lift = 0.32 * w
				off_arm = Vector3(lerpf(-50.0, -72.0, w), sx * 12.0, lerpf(sx * 13.0, -sx * 8.0, w))
				off_elbow = Vector3(lerpf(-20.0, -44.0, w), 0.0, 0.0)
				off_lift = 0.32 * w
				leg_hold_x = lerpf(-34.0, -12.0 * hop, w)
				leg_off_x = lerpf(24.0, 8.0 * hop, w)
			else:
				var w := _s01((u - 0.76) / 0.24)
				torso_rot = Vector3(lerpf(-10.0, 0.0, w), 0.0, 0.0)
				pelvis_y_v = lerpf(0.15, 0.0, w)
				pelvis_z_v = lerpf(0.15, 0.0, w)
				head_pitch = lerpf(-6.0, 0.0, w)
				hold_arm = Vector3(lerpf(-72.0, 0.0, w), lerpf(-sx * 12.0, 0.0, w), lerpf(sx * 8.0, sx * 14.0, w))
				hold_elbow = Vector3(lerpf(-44.0, 0.0, w), 0.0, 0.0)
				hold_lift = lerpf(0.32, 0.0, w)
				off_arm = Vector3(lerpf(-72.0, 0.0, w), lerpf(sx * 12.0, 0.0, w), lerpf(-sx * 8.0, -sx * 14.0, w))
				off_elbow = Vector3(lerpf(-44.0, 0.0, w), 0.0, 0.0)
				off_lift = lerpf(0.32, 0.0, w)

		"pickup_surface":
			# Counter / display / mailbox / planter waist-height reach -> draw into chest!
			var r_arm_s := Vector3.ZERO
			var r_elb_s := Vector3.ZERO
			var r_lft_s := 0.0
			var env_s := 0.0
			if u < 0.36:
				var w := _ease_out(u / 0.36)
				env_s = w
				torso_rot = Vector3(12.0 * w, -rsx * 10.0 * w, 0.0)
				pelvis_y_v = -0.32 * w
				pelvis_z_v = 0.22 * w
				head_pitch = 6.0 * w
				r_arm_s = Vector3(lerpf(-14.0, -72.0, w), -rsx * 8.0 * w, lerpf(rsx * 14.0, -rsx * 6.0, w))
				r_elb_s = Vector3(lerpf(-10.0, -12.0, w), 0.0, 0.0)
				r_lft_s = 0.28 * w
			elif u < 0.72:
				var w := _s01((u - 0.36) / 0.36)
				env_s = 1.0 - w * 0.6
				torso_rot = Vector3(lerpf(12.0, -3.0, w), lerpf(-rsx * 10.0, 0.0, w), 0.0)
				pelvis_y_v = lerpf(-0.32, 0.26, w)
				pelvis_z_v = lerpf(0.22, 0.0, w)
				head_pitch = lerpf(6.0, 3.0, w)
				happy_blink = (u >= 0.50 and u <= 0.72)
				r_arm_s = Vector3(lerpf(-72.0, -52.0, w), lerpf(-rsx * 8.0, -rsx * 14.0, w), lerpf(-rsx * 6.0, -rsx * 14.0, w))
				r_elb_s = Vector3(lerpf(-12.0, -46.0, w), 0.0, 0.0)
				r_lft_s = lerpf(0.28, 0.22, w)
			else:
				var w := _s01((u - 0.72) / 0.28)
				env_s = (1.0 - w) * 0.4
				torso_rot = Vector3(lerpf(-3.0, 0.0, w), 0.0, 0.0)
				pelvis_y_v = lerpf(0.26, 0.0, w)
				head_pitch = lerpf(3.0, 0.0, w)
				r_arm_s = Vector3(lerpf(-52.0, 0.0, w), lerpf(-rsx * 14.0, 0.0, w), lerpf(-rsx * 14.0, rsx * 14.0, w))
				r_elb_s = Vector3(lerpf(-46.0, 0.0, w), 0.0, 0.0)
				r_lft_s = lerpf(0.22, 0.0, w)
			use_off_arm = true
			if use_free_off_hand:
				off_arm = r_arm_s
				off_elbow = r_elb_s
				off_lift = r_lft_s
				if holding_umbrella:
					preserve_umbrella_hold = true
				else:
					hold_arm = Vector3(lerpf(-34.0, 10.0, env_s), 0.0, sx * lerpf(18.0, 26.0, env_s))
					hold_elbow = Vector3(-18.0, 0.0, 0.0)
			else:
				hold_arm = r_arm_s
				hold_elbow = r_elb_s
				hold_lift = r_lft_s
				off_arm = Vector3(12.0 * env_s, 0.0, -sx * (14.0 + 8.0 * env_s))
				off_elbow = Vector3(-10.0 * env_s, 0.0, 0.0)

		"place_item":
			# Two-handed careful set-down / furniture placement / planting pat -> light step-back!
			use_off_arm = true
			use_legs = true
			if u < 0.42:
				var w := _ease_out(u / 0.42)
				torso_rot = Vector3(19.0 * w, 0.0, 0.0)
				pelvis_y_v = -0.76 * w
				pelvis_z_v = -0.20 * w
				head_pitch = 12.0 * w
				hold_arm = Vector3(lerpf(-28.0, -64.0, w), -sx * 8.0 * w, lerpf(sx * 14.0, -sx * 10.0, w))
				hold_elbow = Vector3(lerpf(-26.0, -16.0, w), 0.0, 0.0)
				hold_lift = 0.24 * w
				off_arm = Vector3(lerpf(-28.0, -64.0, w), sx * 8.0 * w, lerpf(-sx * 14.0, sx * 10.0, w))
				off_elbow = Vector3(lerpf(-26.0, -16.0, w), 0.0, 0.0)
				off_lift = 0.24 * w
				leg_hold_x = -24.0 * w
				leg_off_x = 18.0 * w
			elif u < 0.62:
				var w := (u - 0.42) / 0.20
				var pat := sin(w * PI)
				torso_rot = Vector3(19.0 - pat * 4.0, 0.0, 0.0)
				pelvis_y_v = -0.76 + pat * 0.22
				pelvis_z_v = -0.20
				head_pitch = 12.0
				hold_arm = Vector3(-64.0 - pat * 8.0, -sx * 6.0, sx * 6.0 * pat)
				hold_elbow = Vector3(-16.0, 0.0, 0.0)
				hold_lift = 0.24
				off_arm = Vector3(-64.0 - pat * 8.0, sx * 6.0, -sx * 6.0 * pat)
				off_elbow = Vector3(-16.0, 0.0, 0.0)
				off_lift = 0.24
				leg_hold_x = -24.0
				leg_off_x = 18.0
			else:
				var w := _s01((u - 0.62) / 0.38)
				torso_rot = Vector3(lerpf(19.0, 0.0, w), 0.0, 0.0)
				pelvis_y_v = lerpf(-0.76, 0.0, w)
				pelvis_z_v = lerpf(-0.20, 0.0, w)
				head_pitch = lerpf(12.0, 0.0, w)
				hold_arm = Vector3(lerpf(-64.0, 0.0, w), lerpf(-sx * 6.0, 0.0, w), lerpf(0.0, sx * 14.0, w))
				hold_elbow = Vector3(lerpf(-16.0, 0.0, w), 0.0, 0.0)
				hold_lift = lerpf(0.24, 0.0, w)
				off_arm = Vector3(lerpf(-64.0, 0.0, w), lerpf(sx * 6.0, 0.0, w), lerpf(0.0, -sx * 14.0, w))
				off_elbow = Vector3(lerpf(-16.0, 0.0, w), 0.0, 0.0)
				off_lift = lerpf(0.24, 0.0, w)
				leg_hold_x = lerpf(-24.0, 0.0, w)
				leg_off_x = lerpf(18.0, 0.0, w)

		"drop_item":
			# Crisp underhand forward toss / scatter!
			var r_arm_d := Vector3.ZERO
			var r_elb_d := Vector3.ZERO
			var r_lft_d := 0.0
			var env_d := 0.0
			if u < 0.22:
				var w := _s01(u / 0.22)
				env_d = w
				torso_rot = Vector3(-4.0 * w, rsx * 10.0 * w, 0.0)
				r_arm_d = Vector3(lerpf(-18.0, 16.0, w), 0.0, rsx * 18.0)
				r_elb_d = Vector3(-24.0 * w, 0.0, 0.0)
			elif u < 0.54:
				var w := _ease_out((u - 0.22) / 0.32)
				env_d = 1.0
				torso_rot = Vector3(lerpf(-4.0, 11.0, w), lerpf(rsx * 10.0, -rsx * 10.0, w), 0.0)
				pelvis_y_v = sin(w * PI) * 0.32
				head_pitch = 8.0 * w
				r_arm_d = Vector3(lerpf(16.0, -72.0, w), -rsx * 8.0 * w, rsx * lerpf(18.0, 10.0, w))
				r_elb_d = Vector3(lerpf(-24.0, -8.0, w), 0.0, 0.0)
				r_lft_d = 0.28 * w
			else:
				var w := _s01((u - 0.54) / 0.46)
				env_d = 1.0 - w
				torso_rot = Vector3(lerpf(11.0, 0.0, w), lerpf(-rsx * 10.0, 0.0, w), 0.0)
				head_pitch = lerpf(8.0, 0.0, w)
				r_arm_d = Vector3(lerpf(-72.0, 0.0, w), lerpf(-rsx * 8.0, 0.0, w), rsx * lerpf(10.0, 14.0, w))
				r_elb_d = Vector3(lerpf(-8.0, 0.0, w), 0.0, 0.0)
				r_lft_d = lerpf(0.28, 0.0, w)
			use_off_arm = true
			if use_free_off_hand:
				off_arm = r_arm_d
				off_elbow = r_elb_d
				off_lift = r_lft_d
				if holding_umbrella:
					preserve_umbrella_hold = true
				else:
					hold_arm = Vector3(lerpf(-34.0, 8.0, env_d), 0.0, sx * 22.0)
					hold_elbow = Vector3(-18.0, 0.0, 0.0)
			else:
				hold_arm = r_arm_d
				hold_elbow = r_elb_d
				hold_lift = r_lft_d
				off_arm = Vector3(12.0 * env_d, 0.0, -sx * 18.0)

		"shake_tree":
			# Step-in two-hand brace against tree trunk + upward canopy gaze + 3 rhythmic push-pull shakes!
			use_off_arm = true
			use_legs = true
			var env_t := 0.0
			if u < 0.16:
				env_t = _ease_out(u / 0.16)
			elif u < 0.78:
				env_t = 1.0
			else:
				env_t = 1.0 - _s01((u - 0.78) / 0.22)
			var sh_phase := clampf((u - 0.16) / 0.62, 0.0, 1.0)
			var shake := sin(sh_phase * TAU * 3.0) * env_t if (u >= 0.16 and u <= 0.78) else 0.0
			var pump := absf(shake)
			torso_rot = Vector3((11.0 + shake * 8.5) * env_t, shake * 10.0, shake * 4.5)
			pelvis_y_v = (-0.52 + pump * 0.42) * env_t
			pelvis_z_v = (0.28 + shake * 0.22) * env_t
			head_pitch = (-13.0 - pump * 4.0) * env_t
			head_yaw = -shake * 6.0
			hold_arm = Vector3((-76.0 - shake * 14.0) * env_t, -sx * 8.0 * env_t, lerpf(sx * 14.0, -sx * 9.0, env_t))
			hold_elbow = Vector3((-18.0 + shake * 8.0) * env_t, 0.0, 0.0)
			hold_lift = 0.36 * env_t
			off_arm = Vector3((-76.0 + shake * 14.0) * env_t, sx * 8.0 * env_t, lerpf(-sx * 14.0, sx * 9.0, env_t))
			off_elbow = Vector3((-18.0 - shake * 8.0) * env_t, 0.0, 0.0)
			off_lift = 0.36 * env_t
			leg_hold_x = (-20.0 - shake * 6.0) * env_t
			leg_off_x = (16.0 - shake * 6.0) * env_t

		"interact_touch":
			# Crisp forward reach & double-tap for lamps, curtains, radio, doors, mailbox, Nook terminal!
			var r_arm_i := Vector3.ZERO
			var r_elb_i := Vector3.ZERO
			var r_lft_i := 0.0
			var env_i := 0.0
			if u < 0.34:
				var w := _ease_out(u / 0.34)
				env_i = w
				torso_rot = Vector3(8.0 * w, -rsx * 11.0 * w, 0.0)
				pelvis_z_v = 0.18 * w
				head_pitch = 4.0 * w
				head_roll = rsx * 4.0 * w
				r_arm_i = Vector3(lerpf(-10.0, -76.0, w), -rsx * 6.0 * w, lerpf(rsx * 14.0, -rsx * 5.0, w))
				r_elb_i = Vector3(lerpf(-18.0, -6.0, w), 0.0, 0.0)
				r_lft_i = 0.34 * w
			elif u < 0.58:
				var w := (u - 0.34) / 0.24
				env_i = 1.0
				var tap := sin(w * PI * 2.0) * 7.0
				torso_rot = Vector3(8.0 + tap * 0.25, -rsx * 11.0, 0.0)
				pelvis_y_v = absf(sin(w * PI)) * 0.22
				pelvis_z_v = 0.18
				head_pitch = 4.0
				head_roll = rsx * 4.0
				r_arm_i = Vector3(-76.0 - tap, -rsx * 6.0, -rsx * 5.0)
				r_elb_i = Vector3(-6.0 - maxf(0.0, -tap), 0.0, 0.0)
				r_lft_i = 0.34
			else:
				var w := _s01((u - 0.58) / 0.42)
				env_i = 1.0 - w
				torso_rot = Vector3(lerpf(8.0, 0.0, w), lerpf(-rsx * 11.0, 0.0, w), 0.0)
				pelvis_z_v = lerpf(0.18, 0.0, w)
				head_pitch = lerpf(4.0, 0.0, w)
				head_roll = lerpf(rsx * 4.0, 0.0, w)
				r_arm_i = Vector3(lerpf(-76.0, 0.0, w), lerpf(-rsx * 6.0, 0.0, w), lerpf(-rsx * 5.0, rsx * 14.0, w))
				r_elb_i = Vector3(lerpf(-6.0, 0.0, w), 0.0, 0.0)
				r_lft_i = lerpf(0.34, 0.0, w)
			use_off_arm = true
			if use_free_off_hand:
				off_arm = r_arm_i
				off_elbow = r_elb_i
				off_lift = r_lft_i
				if holding_umbrella:
					preserve_umbrella_hold = true
				else:
					hold_arm = Vector3(lerpf(-34.0, 8.0, env_i), 0.0, sx * lerpf(18.0, 25.0, env_i))
					hold_elbow = Vector3(-18.0, 0.0, 0.0)
			else:
				hold_arm = r_arm_i
				hold_elbow = r_elb_i
				hold_lift = r_lft_i
				off_arm = Vector3(10.0 * env_i, 0.0, -sx * (14.0 + 6.0 * env_i))

		"craft_work":
			# DIY workbench tinkering: off-hand steadies workpiece while dominant hand delivers 3 brisk crafting beats!
			use_off_arm = true
			var env_c := _s01(u / 0.14) if u < 0.14 else (1.0 - _s01((u - 0.86) / 0.14) if u > 0.86 else 1.0)
			var beat_u := clampf((u - 0.12) / 0.74, 0.0, 1.0)
			var beat := absf(sin(beat_u * PI * 3.0)) * env_c
			torso_rot = Vector3((10.0 + beat * 8.0) * env_c, (sx * 8.0 - sx * 14.0 * beat) * env_c, 0.0)
			pelvis_y_v = (-0.25 - beat * 0.35) * env_c
			head_pitch = (10.0 + beat * 6.0) * env_c
			hold_arm = Vector3(lerpf(-98.0, -48.0, beat) * env_c, -sx * 8.0 * env_c, sx * lerpf(18.0, 6.0, beat))
			hold_elbow = Vector3(lerpf(-34.0, -14.0, beat) * env_c, 0.0, 0.0)
			hold_lift = (0.42 - 0.18 * beat) * env_c
			off_arm = Vector3(-58.0 * env_c, sx * 12.0 * env_c, lerpf(-sx * 14.0, sx * 10.0, env_c))
			off_elbow = Vector3(-28.0 * env_c, 0.0, 0.0)
			off_lift = 0.20 * env_c

		"cook_stir":
			# Cozy stove stirring: dominant arm traces circular pan stir + off-hand seasoning gesture + happy smile!
			use_off_arm = true
			var env_k := _s01(u / 0.15) if u < 0.15 else (1.0 - _s01((u - 0.85) / 0.15) if u > 0.85 else 1.0)
			var ang_k := u * TAU * 2.5
			var stir_s := sin(ang_k)
			var stir_c := cos(ang_k)
			torso_rot = Vector3(9.0 * env_k, stir_c * 7.0 * env_k, stir_s * 3.0 * env_k)
			pelvis_y_v = (-0.22 + absf(stir_s) * 0.25) * env_k
			head_pitch = 10.0 * env_k
			head_roll = stir_c * 4.0 * env_k
			happy_blink = (u >= 0.45 and u <= 0.82)
			hold_arm = Vector3((-64.0 + stir_s * 14.0) * env_k, (-sx * 8.0 + stir_c * 16.0) * env_k, sx * 10.0)
			hold_elbow = Vector3((-30.0 - stir_s * 10.0) * env_k, 0.0, 0.0)
			hold_lift = 0.26 * env_k
			off_arm = Vector3((-44.0 - stir_s * 6.0) * env_k, sx * 10.0 * env_k, -sx * 12.0)
			off_elbow = Vector3(-26.0 * env_k, 0.0, 0.0)
			off_lift = 0.16 * env_k

		"present_item":
			# Warm two-handed presentation bow for gifting, trading at Partner Cabin, or donating!
			use_off_arm = true
			var env_p := sin(u * PI)
			if u >= 0.22 and u <= 0.78:
				env_p = 1.0
			elif u < 0.22:
				env_p = _ease_out(u / 0.22)
			else:
				env_p = 1.0 - _s01((u - 0.78) / 0.22)
			torso_rot = Vector3(11.0 * env_p, 0.0, 0.0)
			pelvis_y_v = sin(clampf((u - 0.20) / 0.35, 0.0, 1.0) * PI) * 0.35
			head_pitch = 6.0 * env_p
			happy_blink = (u >= 0.30 and u <= 0.72)
			hold_arm = Vector3(-68.0 * env_p, -sx * 10.0 * env_p, lerpf(sx * 14.0, -sx * 10.0, env_p))
			hold_elbow = Vector3(-24.0 * env_p, 0.0, 0.0)
			hold_lift = 0.28 * env_p
			off_arm = Vector3(-68.0 * env_p, sx * 10.0 * env_p, lerpf(-sx * 14.0, sx * 10.0, env_p))
			off_elbow = Vector3(-24.0 * env_p, 0.0, 0.0)
			off_lift = 0.28 * env_p

		"eat_item":
			# Cupping fruit/dish near mouth with both hands + 3 cheerful chibi nibble bobs!
			use_off_arm = true
			var env_e := _ease_out(u / 0.18) if u < 0.18 else (1.0 - _s01((u - 0.84) / 0.16) if u > 0.84 else 1.0)
			var nib_u := clampf((u - 0.18) / 0.66, 0.0, 1.0)
			var nibble := absf(sin(nib_u * PI * 3.0)) * env_e if (u >= 0.18 and u <= 0.84) else 0.0
			torso_rot = Vector3((-3.0 + nibble * 5.0) * env_e, 0.0, sin(nib_u * TAU * 1.5) * 3.5 * env_e)
			pelvis_y_v = nibble * 0.48
			head_pitch = (6.0 + nibble * 7.0) * env_e
			happy_blink = (u >= 0.22 and u <= 0.84)
			hold_arm = Vector3((-78.0 - nibble * 8.0) * env_e, -sx * 14.0 * env_e, lerpf(sx * 14.0, -sx * 14.0, env_e))
			hold_elbow = Vector3((-52.0 - nibble * 8.0) * env_e, 0.0, 0.0)
			hold_lift = 0.36 * env_e
			off_arm = Vector3((-78.0 - nibble * 8.0) * env_e, sx * 14.0 * env_e, lerpf(-sx * 14.0, sx * 14.0, env_e))
			off_elbow = Vector3((-52.0 - nibble * 8.0) * env_e, 0.0, 0.0)
			off_lift = 0.36 * env_e

		"stretch_yawn":
			# Morning wake-up / post-reading full-body stretch: arms reach high overhead + gentle arch + happy closed eyes!
			use_off_arm = true
			seated_ok = true
			var env_sy := _s01(u / 0.28) if u < 0.28 else (1.0 - _s01((u - 0.76) / 0.24) if u > 0.76 else 1.0)
			var wig := sin(clampf((u - 0.24) / 0.52, 0.0, 1.0) * PI * 2.0) * env_sy
			torso_rot = Vector3(-11.0 * env_sy, wig * 5.0, wig * 3.5)
			pelvis_y_v = 0.55 * env_sy
			head_pitch = -10.0 * env_sy
			head_roll = wig * 4.5
			happy_blink = (u >= 0.18 and u <= 0.82)
			hold_arm = Vector3(lerpf(-34.0, -146.0, env_sy), -sx * 8.0 * env_sy, sx * (24.0 + wig * 6.0) * env_sy)
			hold_elbow = Vector3(-14.0 * env_sy, 0.0, 0.0)
			hold_lift = 0.88 * env_sy
			off_arm = Vector3(lerpf(0.0, -146.0, env_sy), sx * 8.0 * env_sy, -sx * (24.0 - wig * 6.0) * env_sy)
			off_elbow = Vector3(-14.0 * env_sy, 0.0, 0.0)
			off_lift = 0.88 * env_sy

		"sip_drink":
			# Cozy teacup / coffee / soup sip (seated or standing): raise cup smoothly to lips, close eyes happily, warm steam!
			seated_ok = true
			var env_sp := _s01(u / 0.26) if u < 0.26 else (1.0 - _s01((u - 0.74) / 0.26) if u > 0.74 else 1.0)
			var sip_pulse := sin(clampf((u - 0.28) / 0.44, 0.0, 1.0) * PI) * env_sp
			torso_rot = Vector3((-3.0 + sip_pulse * 4.0) * env_sp, 0.0, 0.0)
			head_pitch = (7.0 + sip_pulse * 5.0) * env_sp
			happy_blink = (u >= 0.28 and u <= 0.76)
			hold_arm = Vector3(lerpf(-32.0, -76.0 - sip_pulse * 6.0, env_sp), -sx * 16.0 * env_sp, lerpf(sx * 16.0, -sx * 8.0, env_sp))
			hold_elbow = Vector3(lerpf(-16.0, -52.0, env_sp), 0.0, 0.0)
			hold_lift = 0.36 * env_sp
			use_off_arm = true
			off_arm = Vector3(-28.0 * env_sp, sx * 8.0 * env_sp, -sx * 12.0)
			off_elbow = Vector3(-18.0 * env_sp, 0.0, 0.0)

		"turn_page":
			# Seated or standing book page-flip: dominant hand cradles open book while off-hand sweeps across spread + nod!
			use_off_arm = true
			seated_ok = true
			reading_override = true
			var env_tp := _s01(u / 0.20) if u < 0.20 else (1.0 - _s01((u - 0.80) / 0.20) if u > 0.80 else 1.0)
			var sweep := clampf((u - 0.16) / 0.56, 0.0, 1.0)
			var nod := sin(clampf((u - 0.58) / 0.34, 0.0, 1.0) * PI)
			head_yaw = lerpf(-9.0, 9.0, _s01(sweep)) * env_tp
			head_pitch = 8.0 * env_tp + nod * 7.0
			hold_arm = Vector3(-54.0, -sx * 10.0, sx * 4.0)
			hold_elbow = Vector3(-26.0, 0.0, 0.0)
			off_arm = Vector3(-56.0 - sin(sweep * PI) * 14.0 * env_tp, lerpf(sx * 18.0, -sx * 8.0, _s01(sweep)) * env_tp + sx * 10.0 * (1.0 - env_tp), -sx * 4.0)
			off_elbow = Vector3(-28.0 - sin(sweep * PI) * 12.0 * env_tp, 0.0, 0.0)
			off_lift = 0.18 * sin(sweep * PI) * env_tp

		"swing_legs":
			# Playful chibi seated leg-dangle on benches & sofas: alternating kicking feet + cheerful head tilt!
			seated_ok = true
			seated_leg_swing = true
			use_legs = true
			var env_sl := sin(u * PI)
			var kick := sin(u * TAU * 2.0) * env_sl
			torso_rot = Vector3(-2.0 * env_sl, 0.0, kick * 3.5)
			head_roll = kick * 5.5
			happy_blink = (u >= 0.36 and u <= 0.66)
			leg_hold_x = kick * 19.0
			leg_off_x = -kick * 19.0

		"doze_nod":
			# Classic Nintendo sleepy head-droop ("catching Zs") followed by a sudden cute startle-awake snap!
			seated_ok = true
			if u < 0.68:
				var w_d := _ease_in(u / 0.68)
				torso_rot = Vector3(10.0 * w_d, 0.0, 2.5 * w_d)
				head_pitch = 23.0 * w_d
				head_roll = 4.0 * w_d
				happy_blink = true
				hold_arm = Vector3(-24.0, 0.0, sx * 14.0)
				hold_elbow = Vector3(-12.0, 0.0, 0.0)
			elif u < 0.84:
				var w_s := _ease_out((u - 0.68) / 0.16)
				torso_rot = Vector3(lerpf(10.0, -4.0, w_s), 0.0, 0.0)
				pelvis_y_v = sin(w_s * PI) * 0.42
				head_pitch = lerpf(23.0, -6.0, w_s)
				head_yaw = sin(w_s * PI) * 9.0
				happy_blink = false
				hold_arm = Vector3(-38.0, 0.0, sx * 22.0)
				hold_elbow = Vector3(-20.0, 0.0, 0.0)
			else:
				var w_r := _s01((u - 0.84) / 0.16)
				torso_rot = Vector3(lerpf(-4.0, 0.0, w_r), 0.0, 0.0)
				head_pitch = lerpf(-6.0, 0.0, w_r)

		"hum_sway":
			# Cheerful musical body sway + floating pixel notes (seated or standing, preserves held prop/umbrella!)
			seated_ok = true
			var env_hm := sin(u * PI)
			var sw_h := sin(u * TAU * 2.0) * env_hm
			torso_rot = Vector3(0.0, sw_h * 5.0, sw_h * 8.5)
			pelvis_y_v = absf(sw_h) * 0.42
			head_roll = -sw_h * 6.5
			head_yaw = sw_h * 7.0
			happy_blink = (u >= 0.24 and u <= 0.78)
			if holding_umbrella:
				preserve_umbrella_hold = true
				use_off_arm = true
				off_arm = Vector3(-18.0 * env_hm, 0.0, -sx * (20.0 + absf(sw_h) * 14.0))
				off_elbow = Vector3(-16.0 * env_hm, 0.0, 0.0)
			else:
				hold_arm = Vector3(-30.0 - absf(sw_h) * 10.0, 0.0, sx * (20.0 + sw_h * 10.0))
				hold_elbow = Vector3(-20.0, 0.0, 0.0)
				use_off_arm = true
				off_arm = Vector3(-26.0 - absf(sw_h) * 10.0, 0.0, -sx * (20.0 - sw_h * 10.0))
				off_elbow = Vector3(-18.0, 0.0, 0.0)

		"warm_hands":
			# Cozy campfire / hearth hand-warming rub!
			use_off_arm = true
			var env_wh := _s01(u / 0.20) if u < 0.20 else (1.0 - _s01((u - 0.82) / 0.18) if u > 0.82 else 1.0)
			var rub := sin(u * TAU * 3.0) * env_wh
			torso_rot = Vector3(11.0 * env_wh, 0.0, rub * 2.0)
			pelvis_y_v = -0.25 * env_wh
			head_pitch = 8.0 * env_wh
			happy_blink = (u >= 0.26 and u <= 0.80)
			hold_arm = Vector3((-64.0 + rub * 7.0) * env_wh, -sx * 12.0 * env_wh, lerpf(sx * 14.0, -sx * 8.0, env_wh))
			hold_elbow = Vector3(-26.0 * env_wh, 0.0, 0.0)
			hold_lift = 0.26 * env_wh
			off_arm = Vector3((-64.0 - rub * 7.0) * env_wh, sx * 12.0 * env_wh, lerpf(-sx * 14.0, sx * 8.0, env_wh))
			off_elbow = Vector3(-26.0 * env_wh, 0.0, 0.0)
			off_lift = 0.26 * env_wh

		"admire_mirror":
			# Vanity mirror / wardrobe check: free hand touches cheek, tilts head left & right, happy bounce!
			var env_am := _s01(u / 0.18) if u < 0.18 else (1.0 - _s01((u - 0.84) / 0.16) if u > 0.84 else 1.0)
			var tilt_m := sin(clampf((u - 0.14) / 0.56, 0.0, 1.0) * TAU) * env_am
			var hop_m := sin(clampf((u - 0.66) / 0.22, 0.0, 1.0) * PI)
			torso_rot = Vector3(-3.0 * env_am, tilt_m * 9.0, tilt_m * 4.0)
			pelvis_y_v = hop_m * 0.52
			head_yaw = tilt_m * 14.0
			head_roll = tilt_m * 6.5
			happy_blink = (u >= 0.64 and u <= 0.90)
			var ch_arm := Vector3(-78.0 * env_am, -rsx * 16.0 * env_am, rsx * 12.0)
			var ch_elb := Vector3(-52.0 * env_am, 0.0, 0.0)
			if use_free_off_hand:
				use_off_arm = true
				off_arm = ch_arm
				off_elbow = ch_elb
				off_lift = 0.32 * env_am
				if holding_umbrella:
					preserve_umbrella_hold = true
			else:
				hold_arm = ch_arm
				hold_elbow = ch_elb
				hold_lift = 0.32 * env_am

		"sketch_paint":
			# Artist easel sketching: lean back to measure composition -> 3 expressive brush strokes!
			use_off_arm = true
			var env_sk := _s01(u / 0.16) if u < 0.16 else (1.0 - _s01((u - 0.86) / 0.14) if u > 0.86 else 1.0)
			if u < 0.34:
				var wm := _s01(u / 0.34)
				torso_rot = Vector3(-7.0 * wm, sx * 8.0 * wm, 0.0)
				head_roll = sx * 7.0 * wm
				head_pitch = -4.0 * wm
				hold_arm = Vector3(lerpf(-34.0, -82.0, wm), -sx * 8.0 * wm, sx * 16.0)
				hold_elbow = Vector3(-18.0, 0.0, 0.0)
				hold_lift = 0.36 * wm
			else:
				var dab_u := clampf((u - 0.34) / 0.52, 0.0, 1.0)
				var dab := sin(dab_u * TAU * 2.5) * env_sk
				torso_rot = Vector3(6.0 * env_sk, (-sx * 6.0 + dab * 6.0) * env_sk, 0.0)
				head_pitch = 4.0 * env_sk
				head_yaw = dab * 6.0
				happy_blink = (u >= 0.62 and u <= 0.88)
				hold_arm = Vector3((-70.0 + dab * 14.0) * env_sk, (-sx * 6.0 + cos(dab_u * TAU * 2.5) * 12.0) * env_sk, sx * 14.0)
				hold_elbow = Vector3((-24.0 - dab * 10.0) * env_sk, 0.0, 0.0)
				hold_lift = 0.32 * env_sk
			off_arm = Vector3(-46.0 * env_sk, sx * 12.0 * env_sk, -sx * 14.0)
			off_elbow = Vector3(-28.0 * env_sk, 0.0, 0.0)

		"play_instrument":
			# Upright piano / musical performance: alternating dancing hands + expressive body sway!
			use_off_arm = true
			var env_pi := _s01(u / 0.16) if u < 0.16 else (1.0 - _s01((u - 0.86) / 0.14) if u > 0.86 else 1.0)
			var key_beat := sin(u * TAU * 4.0) * env_pi
			var phrase_sw := sin(u * TAU * 1.5) * env_pi
			torso_rot = Vector3(5.0 * env_pi, phrase_sw * 7.0, phrase_sw * 5.0)
			pelvis_y_v = absf(phrase_sw) * 0.28
			head_pitch = 6.0 * env_pi - absf(phrase_sw) * 4.0
			head_roll = phrase_sw * 5.5
			happy_blink = (u >= 0.32 and u <= 0.78)
			hold_arm = Vector3((-60.0 + key_beat * 10.0) * env_pi, (-sx * 8.0 + phrase_sw * 10.0) * env_pi, sx * 10.0)
			hold_elbow = Vector3((-28.0 - key_beat * 8.0) * env_pi, 0.0, 0.0)
			hold_lift = 0.26 * env_pi
			off_arm = Vector3((-60.0 - key_beat * 10.0) * env_pi, (sx * 8.0 + phrase_sw * 10.0) * env_pi, -sx * 10.0)
			off_elbow = Vector3((-28.0 + key_beat * 8.0) * env_pi, 0.0, 0.0)
			off_lift = 0.26 * env_pi

		"sky_gaze_wish":
			# Gazing up at starry night / shooting star wish, OR reaching free hand out from under rain umbrella!
			var env_sg := _s01(u / 0.22) if u < 0.22 else (1.0 - _s01((u - 0.80) / 0.20) if u > 0.80 else 1.0)
			torso_rot = Vector3(-6.0 * env_sg, 0.0, 0.0)
			head_pitch = -18.0 * env_sg
			happy_blink = (u >= 0.34 and u <= 0.78)
			if holding_umbrella:
				preserve_umbrella_hold = true
				use_off_arm = true
				off_arm = Vector3(-64.0 * env_sg, sx * 8.0 * env_sg, -sx * 18.0)
				off_elbow = Vector3(-16.0 * env_sg, 0.0, 0.0)
				off_lift = 0.28 * env_sg
			else:
				use_off_arm = true
				hold_arm = Vector3(-66.0 * env_sg, -sx * 18.0 * env_sg, lerpf(sx * 14.0, -sx * 14.0, env_sg))
				hold_elbow = Vector3(-44.0 * env_sg, 0.0, 0.0)
				hold_lift = 0.30 * env_sg
				off_arm = Vector3(-66.0 * env_sg, sx * 18.0 * env_sg, lerpf(-sx * 14.0, sx * 14.0, env_sg))
				off_elbow = Vector3(-44.0 * env_sg, 0.0, 0.0)
				off_lift = 0.30 * env_sg

		# =====================================================================
		# Tomodachi Life ("人森") Signature Apartment Quirks, Camera & Mini-Games
		# =====================================================================
		"floor_roll":
			# Classic Tomodachi Life carefree rug rolling (ゴロゴロ):
			# Settle onto back with pillow lift (zero hat/hair ground clip!), roll left & right across carpet while kicking chibi legs!
			use_off_arm = true
			use_legs = true
			var env_fr := _s01(u / 0.17) if u < 0.17 else (1.0 - _s01((u - 0.83) / 0.17) if u > 0.83 else 1.0)
			var roll_u := clampf((u - 0.15) / 0.70, 0.0, 1.0)
			var roll_wave := sin(roll_u * TAU * 1.5) * env_fr
			var kick_wave := sin(roll_u * TAU * 3.0) * env_fr
			pelvis_pitch_deg = -79.0 * env_fr
			pelvis_roll_deg = roll_wave * 34.0
			# True cylindrical rolling: +spine roll moves body laterally without sliding!
			pelvis_x_v = roll_wave * 5.2
			pelvis_y_v = 11.4 * env_fr
			pelvis_z_v = 11.4 * env_fr
			head_pillow_z_u = 1.85 * env_fr
			torso_rot = Vector3(6.0 * env_fr, 0.0, -roll_wave * 4.0)
			head_pitch = 6.0 * env_fr
			head_roll = roll_wave * 8.0
			happy_blink = (u >= 0.20 and u <= 0.82)
			hold_arm = Vector3((-76.0 + kick_wave * 18.0) * env_fr, 0.0, sx * lerpf(16.0, 56.0, env_fr))
			hold_elbow = Vector3(-26.0 * env_fr, 0.0, 0.0)
			hold_lift = 0.45 * env_fr
			off_arm = Vector3((-76.0 - kick_wave * 18.0) * env_fr, 0.0, -sx * lerpf(16.0, 56.0, env_fr))
			off_elbow = Vector3(-26.0 * env_fr, 0.0, 0.0)
			off_lift = 0.45 * env_fr
			leg_hold_x = (-18.0 + kick_wave * 22.0) * env_fr
			leg_off_x = (-18.0 - kick_wave * 22.0) * env_fr
			leg_hold_z = sx * 8.0 * env_fr
			leg_off_z = -sx * 8.0 * env_fr

		"floor_sit_relax":
			# Cozy floor-sprawl sitting directly on room rug or sunny grass: V-splayed legs + hands propped behind + dreamy head sway!
			use_off_arm = true
			use_legs = true
			var env_fs := _s01(u / 0.18) if u < 0.18 else (1.0 - _s01((u - 0.82) / 0.18) if u > 0.82 else 1.0)
			var sway_fs := sin(clampf((u - 0.16) / 0.68, 0.0, 1.0) * TAU * 1.5) * env_fs
			pelvis_y_v = -3.85 * env_fs
			pelvis_z_v = -0.35 * env_fs
			torso_rot = Vector3(-9.0 * env_fs, sway_fs * 5.0, sway_fs * 4.5)
			head_pitch = -4.0 * env_fs
			head_roll = sway_fs * 7.5
			head_yaw = sway_fs * 8.0
			happy_blink = (u >= 0.30 and u <= 0.76)
			hold_arm = Vector3(22.0 * env_fs, 0.0, sx * lerpf(14.0, 22.0, env_fs))
			hold_elbow = Vector3(-10.0 * env_fs, 0.0, 0.0)
			off_arm = Vector3(22.0 * env_fs, 0.0, -sx * lerpf(14.0, 22.0, env_fs))
			off_elbow = Vector3(-10.0 * env_fs, 0.0, 0.0)
			leg_hold_x = (-82.0 + sway_fs * 8.0) * env_fs
			leg_off_x = (-82.0 - sway_fs * 8.0) * env_fs
			leg_hold_z = sx * 13.0 * env_fs
			leg_off_z = -sx * 13.0 * env_fs

		"fourth_wall_wave":
			# Fourth-Wall Camera Awareness: resident looks straight up into the player's screen lens & waves BOTH hands excitedly!
			seated_ok = true
			use_off_arm = true
			var env_fw := _s01(u / 0.16) if u < 0.16 else (1.0 - _s01((u - 0.84) / 0.16) if u > 0.84 else 1.0)
			var wv := sin(u * TAU * 3.0) * env_fw
			var hop_fw := absf(sin(u * PI * 3.0)) * env_fw
			pelvis_y_v = hop_fw * 0.82
			torso_rot = Vector3(-7.0 * env_fw, 0.0, wv * 6.5)
			head_pitch = -20.0 * env_fw
			head_roll = -wv * 6.0
			happy_blink = (u >= 0.22 and u <= 0.80)
			hold_arm = Vector3(-12.0 * env_fw, -sx * 26.0 * env_fw, sx * (lerpf(14.0, 104.0, env_fw) + wv * 18.0))
			hold_elbow = Vector3(0.0, 0.0, sx * (28.0 + wv * 16.0) * env_fw)
			hold_lift = 0.82 * env_fw
			off_arm = Vector3(-12.0 * env_fw, sx * 26.0 * env_fw, -sx * (lerpf(14.0, 104.0, env_fw) - wv * 18.0))
			off_elbow = Vector3(0.0, 0.0, -sx * (28.0 - wv * 16.0) * env_fw)
			off_lift = 0.82 * env_fw

		"camera_shy_blush":
			# Fourth-Wall Close-Up Bashful Blush: notices player zooming in, cups both cheeks & wiggles shyly!
			seated_ok = true
			use_off_arm = true
			var env_cb := _s01(u / 0.18) if u < 0.18 else (1.0 - _s01((u - 0.84) / 0.16) if u > 0.84 else 1.0)
			var wig := sin(u * TAU * 2.5) * env_cb
			pelvis_y_v = -0.28 * env_cb + absf(wig) * 0.20
			torso_rot = Vector3(5.0 * env_cb, wig * 11.0, wig * 5.5)
			head_pitch = -10.0 * env_cb
			head_yaw = wig * 13.0
			head_roll = wig * 8.0
			happy_blink = (u >= 0.16 and u <= 0.86)
			hold_arm = Vector3(-84.0 * env_cb, -sx * 20.0 * env_cb, lerpf(sx * 14.0, -sx * 8.0, env_cb))
			hold_elbow = Vector3(-54.0 * env_cb, 0.0, 0.0)
			hold_lift = 0.36 * env_cb
			off_arm = Vector3(-84.0 * env_cb, sx * 20.0 * env_cb, lerpf(-sx * 14.0, sx * 8.0, env_cb))
			off_elbow = Vector3(-54.0 * env_cb, 0.0, 0.0)
			off_lift = 0.36 * env_cb

		"chin_think_eureka":
			# Independent/Thinker Pose: chin-in-hand pondering -> sudden lightbulb Eureka jump!
			seated_ok = true
			use_off_arm = true
			if u < 0.58:
				var wt := _s01(u / 0.18)
				var nod_t := sin((u / 0.58) * TAU) * wt
				torso_rot = Vector3(4.0 * wt, sx * 6.0 * wt, sx * 3.5 * wt)
				head_pitch = (6.0 + nod_t * 4.0) * wt
				head_roll = sx * 8.5 * wt
				head_yaw = sx * 6.0 * wt
				hold_arm = Vector3(-78.0 * wt, -sx * 18.0 * wt, lerpf(sx * 14.0, -sx * 10.0, wt))
				hold_elbow = Vector3(-56.0 * wt, 0.0, 0.0)
				hold_lift = 0.30 * wt
				off_arm = Vector3(-44.0 * wt, sx * 24.0 * wt, lerpf(-sx * 14.0, sx * 14.0, wt))
				off_elbow = Vector3(-46.0 * wt, 0.0, 0.0)
			elif u < 0.84:
				var we := (u - 0.58) / 0.26
				var hop_e := sin(we * PI)
				pelvis_y_v = hop_e * 1.38
				torso_rot = Vector3(-9.0 * hop_e, 0.0, 0.0)
				head_pitch = -12.0 * hop_e
				happy_blink = (we >= 0.25)
				hold_arm = Vector3(lerpf(-78.0, -142.0, _ease_out(we)), 0.0, sx * 24.0)
				hold_elbow = Vector3(lerpf(-56.0, -10.0, _ease_out(we)), 0.0, 0.0)
				hold_lift = lerpf(0.30, 0.88, _ease_out(we))
				off_arm = Vector3(-24.0 * hop_e, 0.0, -sx * 28.0)
				off_elbow = Vector3(-16.0 * hop_e, 0.0, 0.0)
			else:
				var wr := _s01((u - 0.84) / 0.16)
				hold_arm = Vector3(lerpf(-142.0, 0.0, wr), 0.0, sx * lerpf(24.0, 14.0, wr))
				hold_elbow = Vector3(lerpf(-10.0, 0.0, wr), 0.0, 0.0)
				hold_lift = lerpf(0.88, 0.0, wr)
				off_arm = Vector3(0.0, 0.0, -sx * 14.0)

		"food_bliss_spin":
			# Tomodachi Life "Super All-Time Favorite" gourmet bliss: hands on cheeks savoring -> 360° ecstatic spin jump!
			use_off_arm = true
			use_legs = true
			if u < 0.34:
				var ws := _s01(u / 0.16)
				var trem := sin(u * TAU * 5.0) * ws
				pelvis_y_v = absf(trem) * 0.35
				torso_rot = Vector3(-4.0 * ws, trem * 6.0, trem * 5.0)
				head_roll = trem * 7.0
				happy_blink = true
				hold_arm = Vector3(-82.0 * ws, -sx * 20.0 * ws, -sx * 8.0 * ws)
				hold_elbow = Vector3(-54.0 * ws, 0.0, 0.0)
				hold_lift = 0.36 * ws
				off_arm = Vector3(-82.0 * ws, sx * 20.0 * ws, sx * 8.0 * ws)
				off_elbow = Vector3(-54.0 * ws, 0.0, 0.0)
				off_lift = 0.36 * ws
			elif u < 0.86:
				var wp := (u - 0.34) / 0.52
				var arc := sin(wp * PI)
				pelvis_spin_deg = _s01(wp) * 360.0
				pelvis_y_v = arc * 1.68
				torso_rot = Vector3(-10.0 * arc, 0.0, 0.0)
				head_pitch = -14.0 * arc
				happy_blink = true
				hold_arm = Vector3(lerpf(-82.0, -118.0, arc), 0.0, sx * lerpf(14.0, 66.0, arc))
				hold_elbow = Vector3(lerpf(-54.0, -16.0, arc), 0.0, 0.0)
				hold_lift = lerpf(0.36, 0.86, arc)
				off_arm = Vector3(lerpf(-82.0, -118.0, arc), 0.0, -sx * lerpf(14.0, 66.0, arc))
				off_elbow = Vector3(lerpf(-54.0, -16.0, arc), 0.0, 0.0)
				off_lift = lerpf(0.36, 0.86, arc)
				leg_hold_x = -24.0 * arc
				leg_off_x = 18.0 * arc
			else:
				var wd := _s01((u - 0.86) / 0.14)
				pelvis_spin_deg = 0.0
				hold_arm = Vector3(lerpf(-42.0, 0.0, wd), 0.0, sx * 14.0)
				off_arm = Vector3(lerpf(-42.0, 0.0, wd), 0.0, -sx * 14.0)

		"cute_sneeze_hiccup":
			# Rain/night slapstick sneeze: dramatic two-beat inhale tilt-back -> sudden snap bow "ACHOO!" -> sheepish nose rub!
			seated_ok = true
			use_off_arm = true
			if u < 0.48:
				var wi := _ease_in(u / 0.48)
				var hitch := sin((u / 0.48) * PI * 2.0) * 0.22
				torso_rot = Vector3((-17.0 - hitch * 8.0) * wi, 0.0, 0.0)
				pelvis_y_v = 0.32 * wi
				head_pitch = -22.0 * wi
				hold_arm = Vector3(-36.0 * wi, 0.0, sx * (18.0 + 18.0 * wi))
				off_arm = Vector3(-36.0 * wi, 0.0, -sx * (18.0 + 18.0 * wi))
			elif u < 0.68:
				var ws2 := _ease_out((u - 0.48) / 0.20)
				torso_rot = Vector3(lerpf(-17.0, 26.0, ws2), 0.0, 0.0)
				pelvis_y_v = sin(ws2 * PI) * 0.65 - 0.35 * ws2
				head_pitch = lerpf(-22.0, 18.0, ws2)
				happy_blink = true
				hold_arm = Vector3(lerpf(-36.0, -72.0, ws2), -sx * 16.0 * ws2, -sx * 8.0 * ws2)
				hold_elbow = Vector3(-44.0 * ws2, 0.0, 0.0)
				off_arm = Vector3(lerpf(-36.0, -72.0, ws2), sx * 16.0 * ws2, sx * 8.0 * ws2)
				off_elbow = Vector3(-44.0 * ws2, 0.0, 0.0)
			else:
				var wr2 := _s01((u - 0.68) / 0.32)
				torso_rot = Vector3(lerpf(26.0, 0.0, wr2), 0.0, 0.0)
				pelvis_y_v = lerpf(-0.35, 0.0, wr2)
				head_pitch = lerpf(18.0, 0.0, wr2)
				hold_arm = Vector3(lerpf(-72.0, 0.0, wr2), lerpf(-sx * 16.0, 0.0, wr2), sx * lerpf(-8.0, 14.0, wr2))
				hold_elbow = Vector3(lerpf(-44.0, 0.0, wr2), 0.0, 0.0)
				off_arm = Vector3(lerpf(-72.0, 0.0, wr2), lerpf(sx * 16.0, 0.0, wr2), -sx * lerpf(-8.0, 14.0, wr2))
				off_elbow = Vector3(lerpf(-44.0, 0.0, wr2), 0.0, 0.0)

		"window_peek":
			# Hands clasped neatly behind back, rising onto tiptoes to peer curiously out through window light shafts!
			use_off_arm = true
			var env_wp := _s01(u / 0.18) if u < 0.18 else (1.0 - _s01((u - 0.82) / 0.18) if u > 0.82 else 1.0)
			var peer := sin(clampf((u - 0.15) / 0.70, 0.0, 1.0) * TAU) * env_wp
			var tip := (0.5 + 0.5 * sin(u * PI)) * env_wp
			pelvis_y_v = tip * 0.62
			pelvis_z_v = 0.28 * env_wp
			torso_rot = Vector3(9.0 * env_wp, peer * 10.0, peer * 3.5)
			head_pitch = -8.0 * env_wp
			head_yaw = peer * 15.0
			head_roll = peer * 5.0
			happy_blink = (u >= 0.42 and u <= 0.74)
			hold_arm = Vector3(26.0 * env_wp, sx * 20.0 * env_wp, lerpf(sx * 14.0, -sx * 8.0, env_wp))
			hold_elbow = Vector3(-34.0 * env_wp, 0.0, 0.0)
			off_arm = Vector3(26.0 * env_wp, -sx * 20.0 * env_wp, lerpf(-sx * 14.0, sx * 8.0, env_wp))
			off_elbow = Vector3(-34.0 * env_wp, 0.0, 0.0)

		"rps_throw":
			# Two-Resident Rock-Paper-Scissors: 3 crisp rhythmic arm pumps ("Jan! Ken! Pon!") + final forward throw hold!
			use_off_arm = true
			if u < 0.68:
				var beat := absf(sin((u / 0.68) * PI * 3.0))
				pelvis_y_v = beat * 0.52
				torso_rot = Vector3(6.0 * beat, -sx * 6.0, 0.0)
				head_pitch = 4.0 * beat
				hold_arm = Vector3(-52.0 - beat * 38.0, -sx * 8.0, sx * 12.0)
				hold_elbow = Vector3(-38.0 + beat * 16.0, 0.0, 0.0)
				hold_lift = 0.28 + beat * 0.22
				off_arm = Vector3(-22.0, sx * 10.0, -sx * 20.0)
				off_elbow = Vector3(-24.0, 0.0, 0.0)
			else:
				var wf := _s01((u - 0.68) / 0.14) if u < 0.82 else (1.0 - _s01((u - 0.86) / 0.14) if u > 0.86 else 1.0)
				pelvis_y_v = -0.35 * wf
				torso_rot = Vector3(12.0 * wf, -sx * 12.0 * wf, 0.0)
				hold_arm = Vector3(-86.0 * wf, -sx * 6.0 * wf, sx * 8.0)
				hold_elbow = Vector3(-8.0 * wf, 0.0, 0.0)
				hold_lift = 0.46 * wf
				off_arm = Vector3(16.0 * wf, 0.0, -sx * 24.0)

		"rps_win":
			# RPS Winner: double-fist victorious sky-punch jump!
			use_off_arm = true
			use_legs = true
			var env_rw := sin(u * PI)
			var jmp := absf(sin(u * PI * 2.0)) * env_rw
			pelvis_y_v = jmp * 1.48
			torso_rot = Vector3(-10.0 * env_rw, 0.0, sin(u * TAU * 2.0) * 6.0 * env_rw)
			head_pitch = -12.0 * env_rw
			happy_blink = true
			hold_arm = Vector3(-136.0 * env_rw, 0.0, sx * lerpf(14.0, 34.0, env_rw))
			hold_elbow = Vector3(-14.0 * env_rw, 0.0, 0.0)
			hold_lift = 0.86 * env_rw
			off_arm = Vector3(-136.0 * env_rw, 0.0, -sx * lerpf(14.0, 34.0, env_rw))
			off_elbow = Vector3(-14.0 * env_rw, 0.0, 0.0)
			off_lift = 0.86 * env_rw
			leg_hold_x = -20.0 * jmp
			leg_off_x = 16.0 * jmp

		"rps_lose":
			# RPS Loser: classic Tomodachi Life comical dramatic shoulder-slump & head-droop sigh!
			use_off_arm = true
			var env_rl := _s01(u / 0.18) if u < 0.18 else (1.0 - _s01((u - 0.82) / 0.18) if u > 0.82 else 1.0)
			var shake_l := sin(u * TAU * 2.5) * env_rl
			pelvis_y_v = -0.62 * env_rl
			torso_rot = Vector3(24.0 * env_rl, shake_l * 5.0, 0.0)
			head_pitch = 22.0 * env_rl
			head_yaw = shake_l * 9.0
			happy_blink = true
			hold_arm = Vector3(-14.0 * env_rl, 0.0, sx * 10.0)
			off_arm = Vector3(-14.0 * env_rl, 0.0, -sx * 10.0)

		"sync_happy_dance":
			# Tomodachi Life goofy-adorable synchronized Mii dance: left-pump hop -> right-pump hop -> 360° spin V-pose!
			use_off_arm = true
			use_legs = true
			var env_sd := _s01(u / 0.10) if u < 0.10 else (1.0 - _s01((u - 0.90) / 0.10) if u > 0.90 else 1.0)
			if u < 0.64:
				var du := u / 0.64
				var sw_d := sin(du * TAU * 2.0)
				var bnc_d := absf(sin(du * PI * 4.0))
				pelvis_x_v = sw_d * 1.45 * env_sd
				pelvis_y_v = bnc_d * 1.15 * env_sd
				torso_rot = Vector3(-5.0 * env_sd, sw_d * 14.0, sw_d * 11.0)
				head_roll = -sw_d * 8.5
				happy_blink = (bnc_d > 0.55)
				var r_high := clampf(0.5 + 0.5 * sw_d, 0.0, 1.0)
				var l_high := 1.0 - r_high
				hold_arm = Vector3(lerpf(-32.0, -128.0, r_high) * env_sd, 0.0, sx * lerpf(22.0, 54.0, r_high))
				hold_elbow = Vector3(-24.0 * env_sd, 0.0, 0.0)
				hold_lift = (0.25 + 0.60 * r_high) * env_sd
				off_arm = Vector3(lerpf(-32.0, -128.0, l_high) * env_sd, 0.0, -sx * lerpf(22.0, 54.0, l_high))
				off_elbow = Vector3(-24.0 * env_sd, 0.0, 0.0)
				off_lift = (0.25 + 0.60 * l_high) * env_sd
				leg_hold_x = sw_d * 24.0 * env_sd
				leg_off_x = -sw_d * 24.0 * env_sd
			else:
				var su := (u - 0.64) / 0.36
				var s_arc := sin(su * PI)
				pelvis_spin_deg = _s01(clampf(su / 0.78, 0.0, 1.0)) * 360.0
				pelvis_y_v = s_arc * 1.42
				torso_rot = Vector3(-8.0 * env_sd, 0.0, 0.0)
				head_pitch = -10.0 * env_sd
				happy_blink = true
				hold_arm = Vector3(-124.0 * env_sd, 0.0, sx * 52.0 * env_sd)
				hold_lift = 0.84 * env_sd
				off_arm = Vector3(-124.0 * env_sd, 0.0, -sx * 52.0 * env_sd)
				off_lift = 0.84 * env_sd

	return {
		"torso_rot_deg": torso_rot,
		"pelvis_x_v": pelvis_x_v,
		"pelvis_y_v": pelvis_y_v,
		"pelvis_z_v": pelvis_z_v,
		"pelvis_spin_deg": pelvis_spin_deg,
		"pelvis_pitch_deg": pelvis_pitch_deg,
		"pelvis_roll_deg": pelvis_roll_deg,
		"head_pillow_z_u": head_pillow_z_u,
		"head_pitch_deg": head_pitch,
		"head_yaw_deg": head_yaw,
		"head_roll_deg": head_roll,
		"happy_blink": happy_blink,
		"preserve_umbrella_hold": preserve_umbrella_hold,
		"seated_ok": seated_ok,
		"seated_leg_swing": seated_leg_swing,
		"reading_override": reading_override,
		"hold_arm_deg": hold_arm,
		"hold_elbow_deg": hold_elbow,
		"hold_lift": hold_lift,
		"use_off_arm": use_off_arm,
		"off_arm_deg": off_arm,
		"off_elbow_deg": off_elbow,
		"off_lift": off_lift,
		"use_legs": use_legs,
		"leg_hold_x_deg": leg_hold_x,
		"leg_off_x_deg": leg_off_x,
		"leg_hold_z_deg": leg_hold_z,
		"leg_off_z_deg": leg_off_z,
	}


static func eval_tool_pose(kind: String, u_raw: float, arm_x_sign: float) -> Dictionary:
	## Evaluate 3D tool orientation in character space during active tool action (pivot locked at palm grip!).
	## For bare-hand pickup/interaction actions, returns active=false plus tuck_scale so one-handed actions keep
	## umbrellas/tools in their natural hold and two-handed actions briefly tuck handheld props into the pocket.
	var k := normalize_kind(kind)
	if k.is_empty():
		return {"active": false, "tuck_scale": 1.0}
	var u := clampf(u_raw, 0.0, 1.0)
	if TWO_HAND_TUCK_KINDS.has(k):
		var tuck_s := 0.0
		if u < 0.12:
			tuck_s = 1.0 - _s01(u / 0.12)
		elif u > 0.86:
			tuck_s = _s01((u - 0.86) / 0.14)
		return {"active": false, "tuck_scale": tuck_s}
	if ONE_HAND_INTERACT_KINDS.has(k) or MICRO_LIFE_PROP_KEEP_KINDS.has(k):
		return {"active": false, "tuck_scale": 1.0}

	var blend := 1.0
	if u < 0.12:
		blend = _s01(u / 0.12)
	elif u > 0.84:
		blend = 1.0 - _s01((u - 0.84) / 0.16)

	var pitch := 0.0
	var yaw := 0.0
	var roll := 0.0
	var nudge_v := Vector3.ZERO

	match k:
		"swing_net":
			if u < 0.28:
				pitch = lerpf(14.0, -46.0, _s01(u / 0.28))
			elif u < 0.52:
				pitch = lerpf(-46.0, 86.0, _ease_out((u - 0.28) / 0.24))
			elif u < 0.72:
				pitch = 86.0 + sin(((u - 0.52) / 0.20) * PI * 2.0) * 4.0
			else:
				pitch = lerpf(86.0, 14.0, _s01((u - 0.72) / 0.28))
			yaw = 0.0
			roll = -8.0 * arm_x_sign

		"chop_axe":
			if u < 0.32:
				var w := _s01(u / 0.32)
				pitch = lerpf(14.0, -34.0, w)
				yaw = lerpf(24.0, 62.0, w) * arm_x_sign
				roll = lerpf(-22.0, -64.0, w) * arm_x_sign
				nudge_v = Vector3(arm_x_sign * 2.4 * w, 1.8 * w, -0.6 * w)
			elif u < 0.52:
				var w := _ease_out((u - 0.32) / 0.20)
				pitch = lerpf(-34.0, 78.0, w)
				yaw = lerpf(62.0, -28.0, w) * arm_x_sign
				roll = lerpf(-64.0, 26.0, w) * arm_x_sign
				nudge_v = Vector3(lerpf(arm_x_sign * 2.4, 0.0, w), lerpf(1.8, -0.5, w), lerpf(-0.6, 2.8, w))
			elif u < 0.68:
				var sh := sin(((u - 0.52) / 0.16) * PI * 3.0) * 4.0
				pitch = 78.0 + sh
				yaw = -28.0 * arm_x_sign
				roll = 26.0 * arm_x_sign
				nudge_v = Vector3(0.0, -0.5, 2.8)
			else:
				var w := _s01((u - 0.68) / 0.32)
				pitch = lerpf(78.0, 14.0, w)
				yaw = lerpf(-28.0, 24.0, w) * arm_x_sign
				roll = lerpf(26.0, -22.0, w) * arm_x_sign
				nudge_v = Vector3(0.0, lerpf(-0.5, 0.0, w), lerpf(2.8, 0.0, w))

		"dig_shovel":
			if u < 0.24:
				var w := _s01(u / 0.24)
				pitch = lerpf(14.0, 78.0, w)
				roll = -10.0 * arm_x_sign
			elif u < 0.48:
				var w := _ease_out((u - 0.24) / 0.24)
				pitch = lerpf(78.0, 138.0, w)
				nudge_v = Vector3(0.0, -1.6 * w, 1.4 * w)
			elif u < 0.76:
				var w := _s01((u - 0.48) / 0.28)
				pitch = lerpf(138.0, 52.0, w)
				nudge_v = Vector3(0.0, lerpf(-1.6, 0.8, w), lerpf(1.4, 0.4, w))
			else:
				var w := _s01((u - 0.76) / 0.24)
				pitch = lerpf(52.0, 14.0, w)
				nudge_v = Vector3(0.0, lerpf(0.8, 0.0, w), lerpf(0.4, 0.0, w))

		"hit_rock":
			if u < 0.24:
				pitch = lerpf(14.0, -18.0, _s01(u / 0.24))
				roll = -30.0 * arm_x_sign
			elif u < 0.46:
				var w := _ease_out((u - 0.24) / 0.22)
				pitch = lerpf(-18.0, 82.0, w)
				roll = lerpf(-30.0, 14.0, w) * arm_x_sign
			else:
				var w := _s01((u - 0.46) / 0.54)
				pitch = lerpf(82.0, 14.0, w)
				roll = lerpf(14.0, -22.0, w) * arm_x_sign

		"water_can":
			var env := _s01(u / 0.18) if u < 0.18 else (1.0 - _s01((u - 0.82) / 0.18) if u > 0.82 else 1.0)
			var rock := sin(clampf((u - 0.18) / 0.64, 0.0, 1.0) * TAU * 1.5) * env
			pitch = 44.0 * env + rock * 7.0
			yaw = rock * 14.0
			roll = 0.0
			nudge_v = Vector3(0.0, 0.6 * env, 1.6 * env)

		"shoot_slingshot":
			var env := _s01(u / 0.24) if u < 0.24 else (1.0 - _s01((u - 0.72) / 0.28) if u > 0.72 else 1.0)
			var recoil := sin(clampf((u - 0.46) / 0.20, 0.0, 1.0) * PI) * 18.0 if (u >= 0.46 and u <= 0.66) else 0.0
			pitch = 26.0 * env - recoil
			yaw = 0.0
			roll = 0.0
			nudge_v = Vector3(0.0, 1.2 * env, 4.4 * env)

		"vault_river":
			pitch = lerpf(132.0, 38.0, _s01(u))
			yaw = 0.0
			roll = 0.0

		"climb_cliff":
			pitch = 8.0
			yaw = 0.0
			roll = 0.0
			nudge_v = Vector3(0.0, 0.0, 2.2)

		"star_wand":
			var env := sin(u * PI)
			pitch = lerpf(12.0, -18.0, env)
			roll = (-24.0 - 24.0 * env) * arm_x_sign

		"pinwheel":
			var env := sin(u * PI)
			pitch = lerpf(12.0, 22.0, env)
			yaw = -12.0 * arm_x_sign * env
			roll = -10.0 * arm_x_sign

		"uchiwa_fan":
			var wave := sin(u * TAU * 3.0) * sin(u * PI)
			pitch = 16.0 + wave * 34.0
			yaw = wave * 18.0
			roll = -14.0 * arm_x_sign

		"glow_lightstick":
			var sway := sin(u * TAU * 2.0) * sin(u * PI)
			pitch = -10.0
			roll = (-18.0 + sway * 42.0) * arm_x_sign

		"spring_lantern_hand":
			var env := sin(u * PI)
			pitch = -10.0 * env
			yaw = 14.0 * arm_x_sign

		"gift_sack":
			var bnc := sin(u * PI * 4.0) * sin(u * PI)
			pitch = bnc * 12.0
			roll = bnc * 10.0

	return {
		"active": true,
		"tuck_scale": 1.0,
		"blend": blend,
		"pitch_deg": pitch,
		"yaw_deg": yaw,
		"roll_deg": roll,
		"nudge_v": nudge_v,
	}


static func eval_vault_or_climb_offset(kind: String, u_raw: float, delta_world: Vector3) -> Vector3:
	## Visual offset from destination (end_pos) back toward start_pos while vaulting a river or climbing a cliff!
	var k := normalize_kind(kind)
	var u := clampf(u_raw, 0.0, 1.0)
	if k == "vault_river":
		var t := _s01(clampf((u - 0.10) / 0.80, 0.0, 1.0))
		var arc_h := sin(t * PI) * 1.55
		return delta_world * (1.0 - t) + Vector3(0.0, arc_h, 0.0)
	if k == "climb_cliff":
		var t := _s01(u)
		return delta_world * (1.0 - t)
	return Vector3.ZERO


static func _make_voxel_cube_mesh(size_v: float, col: Color) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h := size_v * 0.5 * V
	var sc := Color(maxf(col.r, 0.14), maxf(col.g, 0.10), maxf(col.b, 0.11), 1.0)
	var verts: Array[Vector3] = [
		Vector3(-h, -h,  h), Vector3( h, -h,  h), Vector3( h,  h,  h), Vector3(-h,  h,  h),
		Vector3(-h, -h, -h), Vector3( h, -h, -h), Vector3( h,  h, -h), Vector3(-h,  h, -h),
	]
	var quads: Array = [
		[3, 2, 1, 0, Vector3.BACK, sc],
		[6, 7, 4, 5, Vector3.FORWARD, sc.darkened(0.10)],
		[2, 6, 5, 1, Vector3.RIGHT, sc.darkened(0.07)],
		[7, 3, 0, 4, Vector3.LEFT, sc.darkened(0.07)],
		[7, 6, 2, 3, Vector3.UP, sc.lightened(0.10)],
		[0, 1, 5, 4, Vector3.DOWN, sc.darkened(0.16)],
	]
	for q_v in quads:
		var q: Array = q_v
		var n: Vector3 = q[4]
		var c: Color = q[5]
		var p0 := verts[int(q[0])]
		var p1 := verts[int(q[1])]
		var p2 := verts[int(q[2])]
		var p3 := verts[int(q[3])]
		for vp in [p0, p2, p1, p0, p3, p2]:
			st.set_normal(n)
			st.set_color(c)
			st.set_uv(Vector2.ZERO)
			st.add_vertex(vp)
	return st.commit()


static func make_fx_mat(night_floor: Color) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = PaintShader
	mat.set_shader_parameter("solid", true)
	mat.set_shader_parameter("snap_to_pixel_grid", false)
	mat.set_shader_parameter("night_ambient_floor", night_floor)
	return mat


static func spawn_micro_fx(
	fx_root: Node3D,
	fx_pool: Array[Dictionary],
	kind: String,
	origin_local: Vector3,
	fwd_xz: Vector3,
	night_floor: Color
) -> void:
	## Spawn crisp 3D V=0.0625m voxel micro-particles attached to actor's fx_root!
	if fx_root == null or not is_instance_valid(fx_root):
		return
	var k := normalize_kind(kind)
	var f := Vector3(fwd_xz.x, 0.0, fwd_xz.z)
	if f.length_squared() < 0.001:
		f = Vector3.BACK
	f = f.normalized()
	var r := Vector3.UP.cross(f).normalized()
	var mat := make_fx_mat(night_floor)

	match k:
		"water_can":
			var cols: Array[Color] = [Color("#72C8F0"), Color("#B8E8FA"), Color("#F4FBFF")]
			for i in range(6):
				var spread := (float(i % 3) - 1.0) * 0.42
				var mi := MeshInstance3D.new()
				mi.mesh = _make_voxel_cube_mesh(1.15 if (i % 2 == 0) else 0.85, cols[i % cols.size()])
				mi.material_override = mat
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				mi.position = origin_local + r * (spread * 0.14) + Vector3(0.0, 0.02 * float(i % 2), 0.0)
				fx_root.add_child(mi)
				fx_pool.append({
					"node": mi,
					"vel": f * (1.25 + float(i % 3) * 0.25) + r * spread + Vector3(0.0, 0.45 + float(i % 2) * 0.25, 0.0),
					"grav": -5.6,
					"age": 0.0,
					"life": 0.36 + float(i % 3) * 0.06,
				})
		"shoot_slingshot":
			var mi := MeshInstance3D.new()
			mi.mesh = _make_voxel_cube_mesh(2.4, Color("#FFC838"))
			mi.material_override = mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.position = origin_local
			fx_root.add_child(mi)
			fx_pool.append({
				"node": mi,
				"vel": f * 3.4 + Vector3(0.0, 6.2, 0.0),
				"grav": -1.5,
				"age": 0.0,
				"life": 0.46,
			})
			for i in range(3):
				var sp := MeshInstance3D.new()
				sp.mesh = _make_voxel_cube_mesh(0.9, Color("#FFF2A8"))
				sp.material_override = mat
				sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				sp.position = origin_local
				fx_root.add_child(sp)
				var ang := float(i) * TAU / 3.0
				fx_pool.append({
					"node": sp,
					"vel": r * cos(ang) * 1.2 + Vector3(0.0, 1.4 + sin(ang) * 0.5, 0.0),
					"grav": -1.5,
					"age": 0.0,
					"life": 0.22,
				})
		"star_wand":
			var scols: Array[Color] = [Color("#FFF4A2"), Color("#F2C03E"), Color("#9AD6F5"), Color("#C8B4F2")]
			for i in range(10):
				var ang := float(i) * TAU / 10.0
				var sp := MeshInstance3D.new()
				sp.mesh = _make_voxel_cube_mesh(1.3 if (i % 2 == 0) else 0.9, scols[i % scols.size()])
				sp.material_override = mat
				sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				sp.position = origin_local + Vector3(cos(ang) * 0.24, 0.0, sin(ang) * 0.24)
				fx_root.add_child(sp)
				fx_pool.append({
					"node": sp,
					"vel": Vector3(cos(ang) * 1.15, 1.45 + float(i % 3) * 0.45, sin(ang) * 1.15),
					"grav": -1.2,
					"age": 0.0,
					"life": 0.48 + float(i % 3) * 0.07,
				})
		"swing_net", "uchiwa_fan":
			var cnt := 5 if k == "swing_net" else 4
			var col := Color("#FAF6EC") if k == "swing_net" else Color("#C8EEFA")
			for i in range(cnt):
				var sp := MeshInstance3D.new()
				sp.mesh = _make_voxel_cube_mesh(1.05, col)
				sp.material_override = mat
				sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				var lat := (float(i) - float(cnt - 1) * 0.5) * 0.22
				sp.position = origin_local + r * lat + f * 0.25
				fx_root.add_child(sp)
				fx_pool.append({
					"node": sp,
					"vel": f * 1.85 + r * lat * 0.8 + Vector3(0.0, 0.35, 0.0),
					"grav": -0.8,
					"age": 0.0,
					"life": 0.26,
				})
		"chop_axe", "hit_rock", "dig_shovel":
			var pcol := Color("#D8B072") if k == "chop_axe" else (Color("#FFE284") if k == "hit_rock" else Color("#B48454"))
			for i in range(5):
				var ang := (float(i) - 2.0) * 0.55
				var sp := MeshInstance3D.new()
				sp.mesh = _make_voxel_cube_mesh(1.15, pcol if (i % 2 == 0) else pcol.lightened(0.16))
				sp.material_override = mat
				sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				sp.position = origin_local + f * 0.32
				fx_root.add_child(sp)
				fx_pool.append({
					"node": sp,
					"vel": f * 0.9 + r * sin(ang) * 1.6 + Vector3(0.0, 1.8 + float(i % 2) * 0.5, 0.0),
					"grav": -6.8,
					"age": 0.0,
					"life": 0.34,
				})
		"gift_sack":
			for i in range(5):
				var ang := float(i) * TAU / 5.0
				var sp := MeshInstance3D.new()
				sp.mesh = _make_voxel_cube_mesh(1.0, Color("#F8DA6C") if i % 2 == 0 else Color("#F47A6C"))
				sp.material_override = mat
				sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				sp.position = origin_local
				fx_root.add_child(sp)
				fx_pool.append({
					"node": sp,
					"vel": Vector3(cos(ang) * 0.9, 1.5, sin(ang) * 0.9),
					"grav": -3.2,
					"age": 0.0,
					"life": 0.38,
				})
		"pickup_ground", "place_item", "drop_item":
			var pcols: Array[Color] = [Color("#F7F1E2"), Color("#E6D8BE"), Color("#D2E2B2")]
			var cnt_p := 5 if k == "place_item" else 4
			var ground_p := Vector3(origin_local.x, 0.12, origin_local.z)
			for i in range(cnt_p):
				var ang := float(i) * TAU / float(cnt_p) + 0.35
				var sp := MeshInstance3D.new()
				sp.mesh = _make_voxel_cube_mesh(1.15 if (i % 2 == 0) else 0.90, pcols[i % pcols.size()])
				sp.material_override = mat
				sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				sp.position = ground_p + Vector3(cos(ang) * 0.14, 0.04, sin(ang) * 0.14)
				fx_root.add_child(sp)
				fx_pool.append({
					"node": sp,
					"vel": Vector3(cos(ang) * 0.72, 0.88 + float(i % 2) * 0.25, sin(ang) * 0.72),
					"grav": -2.8,
					"age": 0.0,
					"life": 0.30,
				})
		"pluck_harvest":
			var hcols: Array[Color] = [Color("#86C46A"), Color("#B6DC84"), Color("#A87A4E"), Color("#F6ECCE")]
			var ground_h := Vector3(origin_local.x, 0.16, origin_local.z)
			for i in range(6):
				var ang := float(i) * TAU / 6.0 + 0.2
				var sp := MeshInstance3D.new()
				sp.mesh = _make_voxel_cube_mesh(1.20 if (i % 2 == 0) else 0.92, hcols[i % hcols.size()])
				sp.material_override = mat
				sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				sp.position = ground_h + Vector3(cos(ang) * 0.12, 0.05, sin(ang) * 0.12)
				fx_root.add_child(sp)
				fx_pool.append({
					"node": sp,
					"vel": Vector3(cos(ang) * 1.05, 1.75 + float(i % 2) * 0.45, sin(ang) * 1.05),
					"grav": -5.8,
					"age": 0.0,
					"life": 0.38,
				})
		"shake_tree":
			var lcols: Array[Color] = [Color("#7AC05E"), Color("#A8D878"), Color("#D8B86A")]
			var canopy_p := origin_local + Vector3(0.0, 1.45, 0.0)
			for i in range(4):
				var lat := (float(i) - 1.5) * 0.28
				var sp := MeshInstance3D.new()
				sp.mesh = _make_voxel_cube_mesh(1.10, lcols[i % lcols.size()])
				sp.material_override = mat
				sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				sp.position = canopy_p + r * lat + f * 0.18
				fx_root.add_child(sp)
				fx_pool.append({
					"node": sp,
					"vel": r * (lat * 1.5) - f * 0.35 + Vector3(0.0, 0.35, 0.0),
					"grav": -2.4,
					"age": 0.0,
					"life": 0.46,
				})
		"interact_touch", "pickup_surface", "present_item":
			var tcols: Array[Color] = [Color("#FFF2B2"), Color("#F8D06A"), Color("#FAF6EC")]
			for i in range(3):
				var ang := float(i) * TAU / 3.0 + 0.4
				var sp := MeshInstance3D.new()
				sp.mesh = _make_voxel_cube_mesh(0.92, tcols[i % tcols.size()])
				sp.material_override = mat
				sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				sp.position = origin_local
				fx_root.add_child(sp)
				fx_pool.append({
					"node": sp,
					"vel": r * cos(ang) * 0.75 + Vector3(0.0, 0.95 + sin(ang) * 0.25, 0.0) + f * 0.25,
					"grav": -2.2,
					"age": 0.0,
					"life": 0.26,
				})
		"craft_work":
			var ccols: Array[Color] = [Color("#E2B878"), Color("#FFE694"), Color("#C89658")]
			for i in range(4):
				var spread := (float(i) - 1.5) * 0.45
				var sp := MeshInstance3D.new()
				sp.mesh = _make_voxel_cube_mesh(1.05 if (i % 2 == 0) else 0.85, ccols[i % ccols.size()])
				sp.material_override = mat
				sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				sp.position = origin_local + r * (spread * 0.16)
				fx_root.add_child(sp)
				fx_pool.append({
					"node": sp,
					"vel": r * spread * 1.4 - f * 0.35 + Vector3(0.0, 1.35 + float(i % 2) * 0.35, 0.0),
					"grav": -5.6,
					"age": 0.0,
					"life": 0.30,
				})
		"cook_stir":
			var kcols: Array[Color] = [Color("#FAF6EE"), Color("#FFF0C2"), Color("#F5D88A")]
			for i in range(3):
				var lat := (float(i) - 1.0) * 0.18
				var sp := MeshInstance3D.new()
				sp.mesh = _make_voxel_cube_mesh(1.10 if i == 1 else 0.88, kcols[i % kcols.size()])
				sp.material_override = mat
				sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				sp.position = origin_local + r * lat
				fx_root.add_child(sp)
				fx_pool.append({
					"node": sp,
					"vel": r * (lat * 0.7) + Vector3(0.0, 1.15 + float(i) * 0.18, 0.0),
					"grav": -0.35,
					"age": 0.0,
					"life": 0.44,
				})
		"eat_item":
			var ecols: Array[Color] = [Color("#FFF2B0"), Color("#F49A7E"), Color("#FAF4E4")]
			for i in range(3):
				var lat := (float(i) - 1.0) * 0.22
				var sp := MeshInstance3D.new()
				sp.mesh = _make_voxel_cube_mesh(0.85, ecols[i % ecols.size()])
				sp.material_override = mat
				sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				sp.position = origin_local + r * (lat * 0.5)
				fx_root.add_child(sp)
				fx_pool.append({
					"node": sp,
					"vel": r * lat * 1.2 + f * 0.45 + Vector3(0.0, 0.85, 0.0),
					"grav": -4.6,
					"age": 0.0,
					"life": 0.26,
				})
		"sip_drink":
			var st_cols: Array[Color] = [Color("#FAF4E6"), Color("#EFE4CE"), Color("#FFF7E4")]
			for i in range(3):
				var lat := (float(i) - 1.0) * 0.14
				var sp := MeshInstance3D.new()
				sp.mesh = _make_voxel_cube_mesh(0.82 if i != 1 else 1.0, st_cols[i % st_cols.size()])
				sp.material_override = mat
				sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				sp.position = origin_local + r * lat + Vector3(0.0, 0.08, 0.0)
				fx_root.add_child(sp)
				fx_pool.append({
					"node": sp,
					"vel": r * (lat * 0.45) + Vector3(0.0, 0.72 + float(i) * 0.14, 0.0),
					"grav": -0.18,
					"age": 0.0,
					"life": 0.48,
				})
		"hum_sway", "play_instrument":
			var mcols: Array[Color] = [Color("#E5816E"), Color("#EAC465"), Color("#68AEA8")]
			for i in range(3):
				var lat := (float(i) - 1.0) * 0.28
				var sp := MeshInstance3D.new()
				sp.mesh = _make_voxel_cube_mesh(1.05 if i == 1 else 0.88, mcols[i % mcols.size()])
				sp.material_override = mat
				sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				sp.position = origin_local + r * lat + Vector3(0.0, 0.55, 0.0)
				fx_root.add_child(sp)
				fx_pool.append({
					"node": sp,
					"vel": r * (lat * 0.8) + Vector3(0.0, 0.95 + float(i % 2) * 0.22, 0.0),
					"grav": -0.25,
					"age": 0.0,
					"life": 0.52,
				})
		"warm_hands":
			var wcols: Array[Color] = [Color("#FFD272"), Color("#FFA454"), Color("#FFF1B5")]
			for i in range(3):
				var lat := (float(i) - 1.0) * 0.18
				var sp := MeshInstance3D.new()
				sp.mesh = _make_voxel_cube_mesh(0.86, wcols[i % wcols.size()])
				sp.material_override = mat
				sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				sp.position = origin_local + r * lat + f * 0.18
				fx_root.add_child(sp)
				fx_pool.append({
					"node": sp,
					"vel": r * (lat * 0.5) + Vector3(0.0, 0.85 + float(i) * 0.12, 0.0),
					"grav": -0.30,
					"age": 0.0,
					"life": 0.44,
				})
		"camera_shy_blush":
			var bcols: Array[Color] = [Color("#F48B82"), Color("#FFB6AD"), Color("#FFE0D8")]
			for i in range(5):
				var ang_b := float(i) * TAU / 5.0 + 0.25
				var sp_b := MeshInstance3D.new()
				sp_b.mesh = _make_voxel_cube_mesh(0.95 if i % 2 == 0 else 0.78, bcols[i % bcols.size()])
				sp_b.material_override = mat
				sp_b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				sp_b.position = Vector3(cos(ang_b) * 0.32, 1.05, sin(ang_b) * 0.24)
				fx_root.add_child(sp_b)
				fx_pool.append({
					"node": sp_b,
					"vel": Vector3(cos(ang_b) * 0.55, 0.88 + float(i % 2) * 0.22, sin(ang_b) * 0.55),
					"grav": -0.45,
					"age": 0.0,
					"life": 0.46,
				})
		"food_bliss_spin", "sync_happy_dance", "rps_win":
			var fcols: Array[Color] = [Color("#FFE26A"), Color("#F28A76"), Color("#76C8B8"), Color("#FFF4C2")]
			for i in range(7):
				var ang_f := float(i) * TAU / 7.0
				var sp_f := MeshInstance3D.new()
				sp_f.mesh = _make_voxel_cube_mesh(1.12 if i % 2 == 0 else 0.86, fcols[i % fcols.size()])
				sp_f.material_override = mat
				sp_f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				sp_f.position = Vector3(cos(ang_f) * 0.28, 0.85, sin(ang_f) * 0.28)
				fx_root.add_child(sp_f)
				fx_pool.append({
					"node": sp_f,
					"vel": Vector3(cos(ang_f) * 1.05, 1.35 + float(i % 3) * 0.25, sin(ang_f) * 1.05),
					"grav": -1.35,
					"age": 0.0,
					"life": 0.48,
				})
		"chin_think_eureka":
			var lcols2: Array[Color] = [Color("#FFE866"), Color("#FFF8C8"), Color("#F5C042")]
			for i in range(5):
				var ang_e := float(i) * TAU / 5.0
				var sp_e := MeshInstance3D.new()
				sp_e.mesh = _make_voxel_cube_mesh(1.05, lcols2[i % lcols2.size()])
				sp_e.material_override = mat
				sp_e.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				sp_e.position = Vector3(cos(ang_e) * 0.18, 1.55, sin(ang_e) * 0.18)
				fx_root.add_child(sp_e)
				fx_pool.append({
					"node": sp_e,
					"vel": Vector3(cos(ang_e) * 0.85, 1.25, sin(ang_e) * 0.85),
					"grav": -0.90,
					"age": 0.0,
					"life": 0.40,
				})
		"cute_sneeze_hiccup":
			var scols2: Array[Color] = [Color("#E4F4FC"), Color("#B8E2F8"), Color("#FAFDFE")]
			for i in range(4):
				var lat_s := (float(i) - 1.5) * 0.22
				var sp_s := MeshInstance3D.new()
				sp_s.mesh = _make_voxel_cube_mesh(0.88, scols2[i % scols2.size()])
				sp_s.material_override = mat
				sp_s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				sp_s.position = f * 0.36 + r * (lat_s * 0.5) + Vector3(0.0, 0.92, 0.0)
				fx_root.add_child(sp_s)
				fx_pool.append({
					"node": sp_s,
					"vel": f * 1.45 + r * lat_s + Vector3(0.0, 0.45, 0.0),
					"grav": -2.4,
					"age": 0.0,
					"life": 0.32,
				})
		"floor_roll", "floor_sit_relax", "fourth_wall_wave", "window_peek", "stretch_yawn", "admire_mirror", "sky_gaze_wish", "sketch_paint":
			var acols: Array[Color] = [Color("#FFF1B5"), Color("#EAC465"), Color("#E5816E"), Color("#68AEA8")]
			for i in range(4):
				var ang := float(i) * TAU / 4.0 + 0.35
				var sp := MeshInstance3D.new()
				sp.mesh = _make_voxel_cube_mesh(0.92, acols[i % acols.size()])
				sp.material_override = mat
				sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				sp.position = origin_local + Vector3(cos(ang) * 0.18, 0.32, sin(ang) * 0.18)
				fx_root.add_child(sp)
				fx_pool.append({
					"node": sp,
					"vel": Vector3(cos(ang) * 0.55, 0.82 + float(i % 2) * 0.18, sin(ang) * 0.55),
					"grav": -0.95,
					"age": 0.0,
					"life": 0.42,
				})


static func tick_micro_fx(fx_pool: Array[Dictionary], delta: float) -> void:
	if fx_pool.is_empty():
		return
	var i := fx_pool.size() - 1
	while i >= 0:
		var item := fx_pool[i]
		var n := item.get("node", null) as Node3D
		var age := float(item.get("age", 0.0)) + delta
		var life := maxf(0.05, float(item.get("life", 0.3)))
		if n == null or not is_instance_valid(n) or age >= life:
			if n != null and is_instance_valid(n):
				n.queue_free()
			fx_pool.remove_at(i)
		else:
			var vel: Vector3 = item["vel"] as Vector3
			vel.y += float(item.get("grav", -4.0)) * delta
			item["vel"] = vel
			item["age"] = age
			n.position += vel * delta
			var sc := clampf(1.0 - (age / life) * 0.72, 0.22, 1.0)
			n.scale = Vector3.ONE * sc
		i -= 1
