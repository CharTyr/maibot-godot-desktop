extends RefCounted
class_name IsleVoxelToolMotion
## Complete 3D Voxel Tool & Handheld Action Choreography + Voxel Micro-VFX Engine for MaiValley.
##
## Drives full-body 3D voxel animations (torso twist/lean, pelvis dip/jump/twirl, active & off-hand
## shoulder/elbow poses, leg lunges, head look-up/down) + palm-anchored 3D tool swing/pour/aim
## arcs + crisp V=0.0625m voxel micro-VFX (water droplets, star sparkles, slingshot pellet,
## net breeze streak, wood/stone/dirt puffs).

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
}


static func normalize_kind(raw_kind: String) -> String:
	var k := raw_kind.strip_edges().to_lower()
	return String(ACTION_ALIASES.get(k, ""))


static func duration_for(kind: String) -> float:
	var k := normalize_kind(kind)
	return float(ACTION_DURATIONS.get(k, 0.48))


static func _s01(x: float) -> float:
	var t := clampf(x, 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


static func _ease_out(x: float) -> float:
	var t := clampf(x, 0.0, 1.0)
	return 1.0 - pow(1.0 - t, 3.0)


static func _ease_in(x: float) -> float:
	var t := clampf(x, 0.0, 1.0)
	return t * t


static func eval_rig_pose(kind: String, u_raw: float, hold_k: int) -> Dictionary:
	## Evaluate 3D voxel rig joint targets for normalized action progress u in [0, 1].
	## Character local coords: +Z forward, +Y up, -X anatomical right (hold_k=0), +X anatomical left (hold_k=1).
	var k := normalize_kind(kind)
	if k.is_empty():
		return {}
	var u := clampf(u_raw, 0.0, 1.0)
	var sx := -1.0 if hold_k == 0 else 1.0 # anatomical X sign of holding arm (-1 right, +1 left)

	var torso_rot := Vector3.ZERO
	var pelvis_y_v := 0.0
	var pelvis_spin_deg := 0.0
	var head_pitch := 0.0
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
				# Off-hand reaches forward-across & pulls elastic pouch back!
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
			# Hold pinwheel up near cheek and blow a cheerful gust!
			var env := sin(u * PI)
			torso_rot = Vector3(-4.0 * env, -sx * 8.0 * env, 0.0)
			hold_arm = Vector3(lerpf(-34.0, -78.0, env), -sx * 14.0 * env, sx * 14.0)
			hold_elbow = Vector3(lerpf(-18.0, -42.0, env), 0.0, 0.0)
			hold_lift = 0.35 * env

		"uchiwa_fan":
			# 3 brisk cool fanning flicks!
			var env := sin(u * PI)
			var wave := sin(u * TAU * 3.0)
			torso_rot = Vector3(0.0, wave * 5.0 * env, 0.0)
			hold_arm = Vector3(-68.0 + wave * 12.0 * env, -sx * (16.0 + wave * 14.0 * env), sx * 18.0)
			hold_elbow = Vector3(-34.0 + wave * 16.0 * env, 0.0, 0.0)
			hold_lift = 0.32 * env

		"glow_lightstick":
			# Energetic 2-beat overhead festival cheer wave!
			var env := sin(u * PI)
			var sway := sin(u * TAU * 2.0)
			pelvis_y_v = absf(sway) * 0.9 * env
			torso_rot = Vector3(-6.0 * env, 0.0, sway * 8.0 * env)
			hold_arm = Vector3(-118.0, 0.0, sx * (24.0 + sway * 34.0 * env))
			hold_elbow = Vector3(-18.0, 0.0, sx * sway * 16.0 * env)
			hold_lift = 0.78 * env

		"spring_lantern_hand":
			# Warm glowing lantern salute lifted high in front!
			var env := sin(u * PI)
			torso_rot = Vector3(-4.0 * env, 0.0, 0.0)
			hold_arm = Vector3(lerpf(-56.0, -84.0, env), 0.0, sx * 18.0)
			hold_elbow = Vector3(-22.0, 0.0, 0.0)
			hold_lift = 0.55 * env

		"gift_sack":
			# Cheerful jingle bounce lifting the gift sack!
			var bnc := absf(sin(u * PI * 2.0))
			pelvis_y_v = bnc * 1.1
			hold_arm = Vector3(-34.0 - bnc * 28.0, 0.0, sx * 22.0)
			hold_elbow = Vector3(-18.0 - bnc * 18.0, 0.0, 0.0)
			hold_lift = 0.35 * bnc

	return {
		"torso_rot_deg": torso_rot,
		"pelvis_y_v": pelvis_y_v,
		"pelvis_spin_deg": pelvis_spin_deg,
		"head_pitch_deg": head_pitch,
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
	}


static func eval_tool_pose(kind: String, u_raw: float, arm_x_sign: float) -> Dictionary:
	## Evaluate 3D tool orientation in character space during active tool action (pivot locked at palm grip!).
	## Returns:
	##   active: bool
	##   blend: 0..1 (blends from idle carry into crisp forward action frame and back!)
	##   pitch_deg, yaw_deg, roll_deg (Euler applied in character yaw frame: UP(yaw) * BACK(roll) * RIGHT(pitch))
	##   nudge_v: local offset in V units
	var k := normalize_kind(kind)
	if k.is_empty():
		return {"active": false}
	var u := clampf(u_raw, 0.0, 1.0)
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
			# Wind back overhead (-48 deg) -> snap forward-down (+86 deg flat over ground/bug!) -> recover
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
			# Coiled rear-outward backswing -> explosive diagonal cleave across front!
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
			# Flip spade tip downward to plunge into ground (+132 deg!), then scoop upward (+66 deg)!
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
			# Fast forward horizontal whack + bouncy rebound!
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
			# Tip watering can nose-down (+44 deg!) straight forward over flowers while gently rocking!
			var env := _s01(u / 0.18) if u < 0.18 else (1.0 - _s01((u - 0.82) / 0.18) if u > 0.82 else 1.0)
			var rock := sin(clampf((u - 0.18) / 0.64, 0.0, 1.0) * TAU * 1.5) * env
			pitch = 44.0 * env + rock * 7.0
			yaw = rock * 14.0
			roll = 0.0
			nudge_v = Vector3(0.0, 0.6 * env, 1.6 * env)

		"shoot_slingshot":
			# Hold Y-fork cleanly out ahead of face angled skyward (+26 deg forward)!
			var env := _s01(u / 0.24) if u < 0.24 else (1.0 - _s01((u - 0.72) / 0.28) if u > 0.72 else 1.0)
			var recoil := sin(clampf((u - 0.46) / 0.20, 0.0, 1.0) * PI) * 18.0 if (u >= 0.46 and u <= 0.66) else 0.0
			pitch = 26.0 * env - recoil
			yaw = 0.0
			roll = 0.0
			nudge_v = Vector3(0.0, 1.2 * env, 4.4 * env)

		"vault_river":
			# Plant pole steeply down-forward (+128 deg), then sweep smoothly beneath as character sails over!
			pitch = lerpf(132.0, 38.0, _s01(u))
			yaw = 0.0
			roll = 0.0

		"climb_cliff":
			# Brace ladder upright straight in front!
			pitch = 8.0
			yaw = 0.0
			roll = 0.0
			nudge_v = Vector3(0.0, 0.0, 2.2)

		"star_wand":
			# High overhead flourish twirl!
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
		"blend": blend,
		"pitch_deg": pitch,
		"yaw_deg": yaw,
		"roll_deg": roll,
		"nudge_v": nudge_v,
	}


static func eval_vault_or_climb_offset(kind: String, u_raw: float, delta_world: Vector3) -> Vector3:
	## Visual offset from destination (end_pos) back toward start_pos while vaulting a river or climbing a cliff!
	## Because backend teleports/commits to end_pos immediately, returning offset = (start - end) * (1 - progress) + arc_y
	## lets the 3D character visibly leap across the river or climb up/down the cliff smoothly without breaking nav!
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
