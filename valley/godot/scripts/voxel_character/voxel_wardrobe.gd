extends RefCounted
## Mai Valley Voxel Character · Parametric Wardrobe & Accessory Cuboid Catalog.
const EMPTY := {"top": 22, "bottom": 14, "shoes": 12, "hat": 0, "back": 0}


static func _default_metrics() -> Dictionary:
	return {
		"ratio": 1.0, "t": 0.0, "body_h": 8.0, "leg_h": 3.50, "torso_h": 4.50,
		"leg_s": 1.0, "torso_s": 4.50 / 4.80, "arm_s": 1.0,
		"shoulder_y": 4.50 * (4.08 / 4.80), "upper_arm_h": 1.95, "elbow_y": -1.76, "lower_arm_h": 2.43
	}


static func _headwear(id: int) -> Array:
	match id:
		1:
			# Rounded octagonal painter beret hugging back-top crown (matches original clover_front/back crescent silhouette!)
			return [
				["hat", "帽檐", Vector3(8.0, 0.75, 7.8), Vector3(0.0, 0.18, 0.0)],
				["hat", "帽身", Vector3(9.9, 1.40, 7.1), Vector3(0.18, 0.98, 0.0)],
				["hat", "帽身", Vector3(7.2, 1.40, 9.5), Vector3(0.18, 0.98, 0.0)],
				["hat", "帽顶", Vector3(7.9, 0.85, 5.8), Vector3(0.18, 1.78, 0.0)],
				["hat", "帽顶", Vector3(5.8, 0.85, 7.4), Vector3(0.18, 1.78, 0.0)],
				["hat", "帽钮", Vector3(0.95, 0.80, 0.95), Vector3(0.45, 2.38, -0.15), Vector3(-6.0, 0.0, -18.0)],
				["hat", "叶饰", Vector3(1.90, 0.85, 0.92), Vector3(-3.35, 0.45, 3.95), Vector3(10.0, 12.0, 45.0)],
				["hat", "叶饰", Vector3(0.85, 1.90, 0.92), Vector3(-3.35, 0.45, 3.95), Vector3(10.0, 12.0, 45.0)]
			]
		2:
			# Rounded 2-tier baseball cap with stepped curved visor & clean single front crest panel
			return [
				["hat", "帽身", Vector3(8.6, 1.25, 7.0), Vector3(0.0, 0.55, -0.10)],
				["hat", "帽身", Vector3(7.0, 1.25, 8.6), Vector3(0.0, 0.55, -0.10)],
				["hat", "帽顶", Vector3(6.8, 0.85, 6.8), Vector3(0.0, 1.45, -0.10)],
				["hat", "帽檐", Vector3(7.0, 0.55, 2.4), Vector3(0.0, 0.08, 4.75), Vector3(7, 0, 0)],
				["hat", "帽檐", Vector3(5.4, 0.50, 1.3), Vector3(0.0, -0.02, 5.95), Vector3(10, 0, 0)]
			]
		3:
			# Rounded octagonal straw sun hat with woven band & cute side ribbon bow
			return [
				["hat", "帽檐", Vector3(11.6, 0.55, 8.6), Vector3(0.0, 0.20, 0.0)],
				["hat", "帽檐", Vector3(8.6, 0.55, 11.4), Vector3(0.0, 0.20, 0.0)],
				["hat", "帽带", Vector3(8.2, 0.78, 7.0), Vector3(0.0, 0.76, 0.0)],
				["hat", "帽带", Vector3(7.0, 0.78, 8.2), Vector3(0.0, 0.76, 0.0)],
				["hat", "饰件", Vector3(1.15, 1.15, 2.35), Vector3(4.18, 0.82, 1.05), Vector3(0.0, -18.0, 12.0)],
				["hat", "帽身", Vector3(7.6, 0.95, 6.4), Vector3(0.0, 1.45, 0.0)],
				["hat", "帽身", Vector3(6.4, 0.95, 7.6), Vector3(0.0, 1.45, 0.0)],
				["hat", "帽身", Vector3(5.6, 0.55, 5.6), Vector3(0.0, 2.05, 0.0)]
			]
		4:
			var p: Array = []
			for sx: float in [-1.0, 1.0]:
				p.append(["hat", "猫耳", Vector3(2.2, 2.4, 1.3), Vector3(sx * 2.85, 1.15, 0.45), Vector3(-6, -sx * 10, -sx * 14)])
				p.append(["hat", "猫耳", Vector3(1.4, 1.45, 1.05), Vector3(sx * 3.08, 2.55, 0.38), Vector3(-8, -sx * 10, -sx * 16)])
				p.append(["hat", "内耳", Vector3(1.25, 1.75, 0.45), Vector3(sx * 2.82, 1.15, 0.98), Vector3(-6, -sx * 10, -sx * 14)])
			return p
		5:
			return [
				["hat", "角饰", Vector3(8.6, 0.65, 1.15), Vector3(0, 0.52, 0.55)],
				["hat", "角饰", Vector3(0.75, 4.2, 1.1), Vector3(-4.25, -1.25, 0.55), Vector3(0, 0, -4)],
				["hat", "角饰", Vector3(0.75, 4.2, 1.1), Vector3(4.25, -1.25, 0.55), Vector3(0, 0, 4)],
				["hat", "眼罩", Vector3(2.35, 1.65, 0.95), Vector3(-1.55, 1.55, 1.15), Vector3(-8, 12, 18)],
				["hat", "眼罩", Vector3(2.35, 1.65, 0.95), Vector3(1.55, 1.55, 1.15), Vector3(-8, -12, -18)],
				["hat", "饰件", Vector3(1.05, 1.05, 1.15), Vector3(0, 1.35, 1.25)]
			]
		6:
			# Cozy snug cuffed knit beanie with rounded tapered dome & fluffy pom-pom
			return [
				["hat", "帽檐", Vector3(8.8, 0.95, 7.2), Vector3(0.0, 0.30, 0.0)],
				["hat", "帽檐", Vector3(7.2, 0.95, 8.8), Vector3(0.0, 0.30, 0.0)],
				["hat", "帽身", Vector3(7.6, 1.05, 6.4), Vector3(0.0, 1.22, -0.08)],
				["hat", "帽身", Vector3(6.4, 1.05, 7.6), Vector3(0.0, 1.22, -0.08)],
				["hat", "帽身", Vector3(5.8, 0.85, 5.0), Vector3(0.0, 2.00, -0.14)],
				["hat", "帽身", Vector3(4.6, 0.65, 4.6), Vector3(0.0, 2.55, -0.18)],
				["hat", "帽钮", Vector3(2.2, 2.00, 2.2), Vector3(0.0, 3.25, -0.22)]
			]
		7:
			# Octagonal wide-brim wizard hat with tapered curved spire
			return [
				["hat", "帽檐", Vector3(11.8, 0.55, 8.8), Vector3(0.0, 0.25, 0.0)],
				["hat", "帽檐", Vector3(8.8, 0.55, 11.8), Vector3(0.0, 0.25, 0.0)],
				["hat", "帽带", Vector3(8.0, 0.85, 6.8), Vector3(0.0, 0.80, 0.0)],
				["hat", "帽带", Vector3(6.8, 0.85, 8.0), Vector3(0.0, 0.80, 0.0)],
				["hat", "帽身", Vector3(6.8, 1.90, 6.8), Vector3(0.0, 1.95, -0.15), Vector3(-4, 0, 0)],
				["hat", "眼罩", Vector3(4.8, 2.05, 4.8), Vector3(0.0, 3.55, -0.55), Vector3(-10, 0, 4)],
				["hat", "眼罩", Vector3(2.8, 2.15, 2.8), Vector3(0.35, 5.15, -1.15), Vector3(-18, 0, 10)]
			]
		8:
			var p: Array = []
			for sx: float in [-1.0, 1.0]:
				p.append(["hat", "猫耳", Vector3(2.65, 2.75, 1.45), Vector3(sx * 2.95, 1.25, 0.45), Vector3(-6, -sx * 12, -sx * 18)])
				p.append(["hat", "猫耳", Vector3(1.65, 1.75, 1.15), Vector3(sx * 3.38, 2.85, 0.32), Vector3(-8, -sx * 12, -sx * 20)])
				p.append(["hat", "内耳", Vector3(1.55, 2.10, 0.52), Vector3(sx * 2.90, 1.25, 1.04), Vector3(-6, -sx * 12, -sx * 18)])
			p.append(["hat", "饰件", Vector3(2.65, 0.85, 0.65), Vector3(3.95, 0.35, 2.45), Vector3(-8, -26, -16)])
			p.append(["hat", "饰件", Vector3(0.85, 2.85, 0.65), Vector3(3.95, 0.35, 2.45), Vector3(-8, -26, -16)])
			p.append(["hat", "角饰", Vector3(1.25, 1.25, 0.75), Vector3(3.95, 0.35, 2.52), Vector3(-8, -26, 29)])
			return p
		9:
			return [
				["hat", "饰件", Vector3(2.45, 2.45, 0.88), Vector3(3.92, -0.35, 2.28), Vector3(-6, -28, -16)],
				["hat", "饰件", Vector3(1.75, 1.75, 0.98), Vector3(3.92, -0.35, 2.36), Vector3(-6, -28, 29)],
				["hat", "眼罩", Vector3(2.25, 1.35, 0.85), Vector3(4.55, -1.55, 1.55), Vector3(4, -16, -24)],
				["hat", "眼罩", Vector3(0.95, 3.25, 0.62), Vector3(4.72, -3.25, 1.05), Vector3(8, -12, -12)],
				["hat", "角饰", Vector3(0.85, 2.85, 0.58), Vector3(4.35, -2.95, 1.88), Vector3(6, -16, -8)]
			]
		10:
			var p: Array = []
			for sx: float in [-1.0, 1.0]:
				# >= 1.25-voxel horn tips prevent outline_post is_thin_1px from turning white horns into dark ink sticks
				p.append(["hat", "角饰", Vector3(1.80, 2.00, 1.80), Vector3(sx * 2.85, 1.15, 0.55), Vector3(-8, 0, -sx * 24)])
				p.append(["hat", "角饰", Vector3(1.50, 2.00, 1.50), Vector3(sx * 3.65, 2.75, 0.25), Vector3(-12, 0, -sx * 10)])
				p.append(["hat", "眼罩", Vector3(1.25, 1.75, 1.25), Vector3(sx * 3.75, 4.25, -0.15), Vector3(-6, 0, sx * 10)])
			p.append(["hat", "饰件", Vector3(1.50, 1.50, 0.85), Vector3(4.25, -1.50, 1.65), Vector3(0, -16, 45)])
			p.append(["hat", "眼罩", Vector3(0.85, 1.65, 0.65), Vector3(4.35, -2.75, 1.55), Vector3(0, -16, -6)])
			return p
		11:
			return [
				["hat", "帽带", Vector3(6.8, 1.15, 1.35), Vector3(0, 1.25, 1.35), Vector3(-18, 0, 0)],
				["hat", "眼罩", Vector3(7.6, 0.75, 0.95), Vector3(0, 1.85, 1.05), Vector3(-20, 0, 0)],
				["hat", "饰件", Vector3(1.45, 1.45, 0.75), Vector3(0, 1.55, 1.85), Vector3(-18, 0, 45)],
				["hat", "帽带", Vector3(1.15, 2.85, 1.15), Vector3(-3.85, -0.15, 1.25), Vector3(-8, 12, 18)],
				["hat", "帽带", Vector3(1.15, 2.85, 1.15), Vector3(3.85, -0.15, 1.25), Vector3(-8, -12, -18)],
				["hat", "角饰", Vector3(0.65, 2.15, 0.65), Vector3(-4.45, -2.15, 1.35), Vector3(0, 0, 8)],
				["hat", "角饰", Vector3(0.65, 2.15, 0.65), Vector3(4.45, -2.15, 1.35), Vector3(0, 0, -8)],
				["hat", "饰件", Vector3(1.25, 1.25, 0.95), Vector3(0, -2.05, -6.05)],
				["hat", "眼罩", Vector3(2.35, 1.55, 0.85), Vector3(-1.65, -1.95, -6.12), Vector3(6, 14, -12)],
				["hat", "眼罩", Vector3(2.35, 1.55, 0.85), Vector3(1.65, -1.95, -6.12), Vector3(6, -14, 12)],
				["hat", "角饰", Vector3(0.95, 3.25, 0.62), Vector3(-0.92, -4.05, -6.28), Vector3(12, 0, -14)],
				["hat", "角饰", Vector3(0.95, 3.25, 0.62), Vector3(0.92, -4.05, -6.28), Vector3(12, 0, 14)]
			]
		12:
			var p: Array = []
			for sx: float in [-1.0, 1.0]:
				p.append(["hat", "猫耳", Vector3(3.25, 2.15, 1.45), Vector3(sx * 3.85, 0.65, -0.05), Vector3(-6, -sx * 10, -sx * 44)])
				p.append(["hat", "猫耳", Vector3(2.05, 1.35, 1.10), Vector3(sx * 5.35, 1.35, -0.25), Vector3(-8, -sx * 10, -sx * 52)])
				p.append(["hat", "内耳", Vector3(2.15, 1.35, 0.52), Vector3(sx * 3.75, 0.62, 0.56), Vector3(-6, -sx * 10, -sx * 44)])
			p.append(["hat", "帽带", Vector3(6.4, 0.85, 1.25), Vector3(0, 1.35, 2.35), Vector3(-24, 0, 0)])
			p.append(["hat", "眼罩", Vector3(5.6, 1.65, 1.05), Vector3(0, 0.75, 3.25), Vector3(-28, 0, 0)])
			p.append(["hat", "角饰", Vector3(1.15, 1.15, 0.75), Vector3(3.45, 0.15, 2.85), Vector3(-8, -22, -12)])
			p.append(["hat", "饰件", Vector3(0.95, 0.95, 0.95), Vector3(3.85, -1.55, 2.45)])
			p.append(["hat", "饰件", Vector3(0.88, 0.88, 0.88), Vector3(4.55, -1.25, 1.95)])
			return p
		13, 14: # 星芒 / 暖心发光发箍
			var p: Array = [
				["hat", "角饰", Vector3(8.5, 0.65, 1.0), Vector3(0, 0.50, 0.50)],
			]
			for sx: float in [-1.0, 1.0]:
				p.append(["hat", "角饰", Vector3(0.45, 2.15, 0.45), Vector3(sx * 2.15, 1.65, 0.55), Vector3(0, 0, -sx * 14)])
				p.append(["hat", "饰件", Vector3(1.75, 1.75, 0.75), Vector3(sx * 2.55, 3.15, 0.55), Vector3(0, 0, 45 if id == 13 else 0)])
				p.append(["hat", "眼罩", Vector3(1.15, 1.15, 0.88), Vector3(sx * 2.55, 3.15, 0.62)])
			return p
		15: # 跨年丝绸礼帽 (rounded octagonal brim & cylinder)
			return [
				["hat", "帽檐", Vector3(10.6, 0.55, 8.0), Vector3(0, 0.25, 0)],
				["hat", "帽檐", Vector3(8.0, 0.55, 10.6), Vector3(0, 0.25, 0)],
				["hat", "帽带", Vector3(7.6, 0.85, 6.6), Vector3(0, 0.85, 0)],
				["hat", "帽带", Vector3(6.6, 0.85, 7.6), Vector3(0, 0.85, 0)],
				["hat", "帽身", Vector3(7.2, 2.85, 6.2), Vector3(0, 2.45, 0)],
				["hat", "帽身", Vector3(6.2, 2.85, 7.2), Vector3(0, 2.45, 0)],
				["hat", "饰件", Vector3(1.50, 1.50, 0.65), Vector3(2.15, 1.05, 3.85), Vector3(0, 0, 45)]
			]
		16: # 祥瑞醒狮头饰 (rounded festive lion dome)
			var p: Array = [
				["hat", "帽身", Vector3(9.2, 2.10, 7.6), Vector3(0, 1.15, 0)],
				["hat", "帽身", Vector3(7.6, 2.10, 9.0), Vector3(0, 1.15, 0)],
				["hat", "帽身", Vector3(7.0, 0.85, 7.0), Vector3(0, 2.35, 0)],
				["hat", "帽檐", Vector3(9.6, 0.90, 8.2), Vector3(0, 0.25, 0.1)],
				["hat", "帽檐", Vector3(8.2, 0.90, 9.6), Vector3(0, 0.25, 0.1)],
				["hat", "帽钮", Vector3(2.0, 1.55, 2.0), Vector3(0, 3.05, 0.35)],
				["hat", "饰件", Vector3(1.75, 1.75, 0.75), Vector3(-2.35, 1.45, 4.45)],
				["hat", "饰件", Vector3(1.75, 1.75, 0.75), Vector3(2.35, 1.45, 4.45)],
				["hat", "眼罩", Vector3(0.95, 0.95, 0.85), Vector3(-2.35, 1.45, 4.58)],
				["hat", "眼罩", Vector3(0.95, 0.95, 0.85), Vector3(2.35, 1.45, 4.58)]
			]
			for sx: float in [-1.0, 1.0]:
				p.append(["hat", "帽身", Vector3(2.25, 2.05, 1.45), Vector3(sx * 4.55, 1.95, 0.25), Vector3(0, 0, -sx * 24)])
			return p
		17: # 蓝鲸蕾丝女仆箍（白蕾丝荷叶发带 + 双侧饱满三角弧线鲸胸鳍耳 + 左鳍根天蓝蝴蝶结）
			var p: Array = [
				# Arched white ruffled maid headband across crown + temple curves
				["hat", "帽带", Vector3(8.5, 1.30, 1.45), Vector3(0.0, 0.82, 0.62), Vector3(-12.0, 0.0, 0.0)],
				["hat", "角饰", Vector3(3.6, 1.25, 1.28), Vector3(0.0, 1.58, 0.72), Vector3(-14.0, 0.0, 0.0)],
			]
			for sx: float in [-1.0, 1.0]:
				p.append(["hat", "帽带", Vector3(1.42, 3.65, 1.38), Vector3(sx * 4.28, -0.72, 0.56), Vector3(-10.0, 0.0, sx * 12.0)])
				p.append(["hat", "角饰", Vector3(2.85, 1.18, 1.22), Vector3(sx * 2.85, 1.22, 0.72), Vector3(-14.0, 0.0, -sx * 16.0)])
				p.append(["hat", "角饰", Vector3(1.55, 1.75, 1.16), Vector3(sx * 4.48, 0.22, 0.66), Vector3(-10.0, 0.0, -sx * 28.0)])
				# Large, expressive plump triangular whale pectoral-fin ears (~4.8 vox span) sweeping cleanly past wavy hair
				p.append(["hat", "猫耳", Vector3(3.05, 2.95, 1.72), Vector3(sx * 4.65, -2.55, 0.52), Vector3(-4.0, -sx * 12.0, -sx * 36.0)])
				p.append(["hat", "猫耳", Vector3(2.65, 2.05, 1.52), Vector3(sx * 6.45, -3.55, 0.35), Vector3(-4.0, -sx * 16.0, -sx * 26.0)])
				p.append(["hat", "猫耳", Vector3(2.05, 1.25, 1.30), Vector3(sx * 7.85, -4.12, 0.22), Vector3(-4.0, -sx * 20.0, -sx * 16.0)])
				# Broad pale ice-white scalloped ventral belly forming a bold closed triangular whale flipper
				p.append(["hat", "内耳", Vector3(3.15, 1.42, 1.58), Vector3(sx * 4.88, -3.88, 0.58), Vector3(-4.0, -sx * 12.0, -sx * 10.0)])
				p.append(["hat", "内耳", Vector3(2.65, 1.12, 1.40), Vector3(sx * 6.55, -4.32, 0.40), Vector3(-4.0, -sx * 16.0, -sx * 6.0)])
				p.append(["hat", "内耳", Vector3(1.85, 0.78, 1.22), Vector3(sx * 7.82, -4.55, 0.26), Vector3(-4.0, -sx * 20.0, -sx * 2.0)])
			# Cute sky-blue satin bow proportionally scaled at upper root of character's left fin-ear (+X, viewer's right)
			p.append(["hat", "饰件", Vector3(1.56, 1.38, 0.96), Vector3(4.35, -1.10, 1.56), Vector3(-8.0, -18.0, 22.0)])
			p.append(["hat", "饰件", Vector3(1.56, 1.38, 0.96), Vector3(5.62, -1.02, 1.40), Vector3(-8.0, -24.0, -18.0)])
			p.append(["hat", "叶饰", Vector3(1.06, 1.06, 1.08), Vector3(4.98, -1.06, 1.62), Vector3(-8.0, -20.0, 0.0)])
			return p
		18: # 霜蔷发花（不对称双马尾蓝粉蔷薇发花 + 深灰垂坠缎带 + 左侧珍珠串饰，留空发顶完整露出银发呆毛）
			var p: Array = [
				# Viewer's left (-X, character's right): larger lush periwinkle-blue rose + pink blossom + charcoal ribbon + pearl drop
				["hat", "饰件", Vector3(2.35, 2.35, 1.32), Vector3(-4.82, -0.52, 1.08), Vector3(-6.0, 22.0, 14.0)],
				["hat", "饰件", Vector3(1.74, 1.74, 1.46), Vector3(-4.84, -0.50, 1.22), Vector3(-6.0, 22.0, 58.0)],
				["hat", "叶饰", Vector3(1.42, 1.16, 0.96), Vector3(-4.05, 0.52, 0.68), Vector3(-8.0, 18.0, 32.0)],
				["hat", "眼罩", Vector3(1.48, 1.48, 1.18), Vector3(-5.18, -1.86, 1.34), Vector3(-4.0, 24.0, 28.0)],
				["hat", "角饰", Vector3(1.02, 2.65, 0.92), Vector3(-5.18, -3.45, 0.68), Vector3(4.0, 18.0, 8.0)],
				["hat", "帽带", Vector3(0.95, 2.85, 0.92), Vector3(-5.88, -3.52, 1.16), Vector3(2.0, 18.0, 4.0)],
				# Viewer's right (+X, character's left): smaller asymmetric matching blue + pink rose cluster + dark ribbon tail
				["hat", "饰件", Vector3(1.82, 1.82, 1.26), Vector3(4.84, -0.78, 1.04), Vector3(-6.0, -22.0, -14.0)],
				["hat", "饰件", Vector3(1.36, 1.36, 1.38), Vector3(4.86, -0.76, 1.16), Vector3(-6.0, -22.0, 32.0)],
				["hat", "眼罩", Vector3(1.26, 1.26, 1.10), Vector3(5.20, -1.84, 1.26), Vector3(-4.0, -22.0, -24.0)],
				["hat", "角饰", Vector3(1.02, 2.55, 0.92), Vector3(5.22, -3.35, 0.70), Vector3(4.0, -18.0, -8.0)],
			]
			return p
	return []


static func _tops(id: int, m: Dictionary) -> Array:
	var th: float = m.torso_h
	var ts: float = m.torso_s
	var arm_s: float = m.arm_s
	var uh: float = m.upper_arm_h
	var lh: float = m.lower_arm_h
	var parts: Array = []
	match id:
		0:
			parts.append(["body", "衣身", Vector3(5.60, 4.90 * ts, 3.62), Vector3(0, 2.45 * ts, 0)])
			parts.append(["body", "领饰", Vector3(5.82, 0.82, 2.25), Vector3(0, th - 0.38, -0.78)])
			for side: String in ["右", "左"]:
				parts.append([side + "臂", side + "袖", Vector3(2.75, 1.94 * arm_s, 2.75), Vector3(0, -0.90 * arm_s, 0)])
				parts.append([side + "手", side + "袖口", Vector3(2.68, 1.56 * arm_s, 2.68), Vector3(0, -0.84 * arm_s, 0)])
		1: # 条纹短衫 (tee_stripe): crisp French breton boatneck tee with ribbed collar & contrast short sleeves
			parts.append(["body", "衣身", Vector3(5.22, 4.82 * ts, 3.28), Vector3(0, 2.41 * ts, 0)])
			parts.append(["body", "领饰", Vector3(3.72, 0.44, 3.12), Vector3(0, th - 0.16, 0.02)])
			for side: String in ["右", "左"]:
				parts.append([side + "臂", side + "袖", Vector3(2.34, 1.92 * arm_s, 2.34), Vector3(0, -0.88 * arm_s, 0)])
		2: # 连帽卫衣 (hoodie_casual): plush oversized pullover hoodie with folded 3D hood, cowl neck & kangaroo pocket
			parts.append(["body", "衣身", Vector3(5.72, 4.96 * ts, 3.78), Vector3(0, 2.44 * ts, 0)])
			parts.append(["body", "领饰", Vector3(5.40, 2.25, 1.65), Vector3(0, th - 0.72, -1.96), Vector3(-16, 0, 0)])
			parts.append(["body", "领饰", Vector3(5.58, 0.84, 3.68), Vector3(0, th - 0.34, -0.04)])
			parts.append(["body", "衣摆", Vector3(3.85, 1.68 * ts, 0.46), Vector3(0, 1.18 * ts, 1.96)])
			for side: String in ["右", "左"]:
				parts.append([side + "臂", side + "袖", Vector3(2.68, 1.96 * arm_s, 2.68), Vector3(0, -0.90 * arm_s, 0)])
				parts.append([side + "手", side + "袖口", Vector3(2.56, 1.56 * arm_s, 2.56), Vector3(0, -0.64 * arm_s, 0)])
		3: # 翻领外套 (coat_post): tailored postal field jacket with spread corduroy collar, hem trim & cuffed sleeves
			parts.append(["body", "衣身", Vector3(5.56, 4.92 * ts, 3.56), Vector3(0, 2.44 * ts, 0)])
			parts.append(["body", "领饰", Vector3(5.76, 0.96, 3.84), Vector3(0, th - 0.36, 0.06)])
			parts.append(["body", "衣摆", Vector3(5.68, 0.74, 3.66), Vector3(0, 0.34, 0.02)])
			for side: String in ["右", "左"]:
				parts.append([side + "臂", side + "袖", Vector3(2.46, 1.96 * arm_s, 2.46), Vector3(0, -0.90 * arm_s, 0)])
				parts.append([side + "手", side + "袖口", Vector3(2.38, 1.44 * arm_s, 2.38), Vector3(0, -0.60 * arm_s, 0)])
		4: # 甜心连衣裙 (dress_sundress): cottagecore linen pinafore jumper dress over cream puff-sleeve blouse
			parts.append(["body", "衣身", Vector3(5.28, 4.84 * ts, 3.32), Vector3(0, 2.42 * ts, 0)])
			parts.append(["body", "领饰", Vector3(5.52, 0.72, 3.56), Vector3(0, th - 0.30, 0.04)])
			var sun_h := clampf(m.leg_h * 0.64 + 0.56, 2.52, 3.40)
			parts.append_array(_flared_skirt("衣摆", sun_h, 0.62, 5.88, 3.88, 16.5, 1.02))
			for side: String in ["右", "左"]:
				parts.append([side + "臂", side + "袖", Vector3(2.74, 1.90 * arm_s, 2.74), Vector3(0, -0.86 * arm_s, 0)])
		5: # 无袖背心 (vest_shirt): preppy academy V-neck knit vest over crisp collared shirt neckline & ribbed hem
			parts.append(["body", "衣身", Vector3(5.26, 4.84 * ts, 3.30), Vector3(0, 2.42 * ts, 0)])
			parts.append(["body", "领饰", Vector3(4.65, 0.78, 3.42), Vector3(0, th - 0.28, 0.04)])
			parts.append(["body", "衣摆", Vector3(5.52, 0.64, 3.54), Vector3(0, 0.34, 0.0)])
		6: # 长袖圆领衫 (top_long_tee): soft oatmeal waffle-knit pullover with layered white undershirt hem & ribbed collar
			parts.append(["body", "衣身", Vector3(5.32, 4.86 * ts, 3.34), Vector3(0, 2.42 * ts, 0)])
			parts.append(["body", "领饰", Vector3(3.65, 0.48, 3.22), Vector3(0, th - 0.18, 0.02)])
			parts.append(["body", "衣摆", Vector3(5.52, 0.66, 3.54), Vector3(0, 0.12, 0.0)])
			for side: String in ["右", "左"]:
				parts.append([side + "臂", side + "袖", Vector3(2.34, uh * 1.02, 2.34), Vector3(0, -uh * 0.48, 0)])
				parts.append([side + "手", side + "袖口", Vector3(2.26, lh * 0.78, 2.26), Vector3(0, -lh * 0.37, 0)])
		7: # 水手学院衫 (top_sailor): crisp academy sailor blouse with wide square back flap, striped collar & 3D knotted ribbon bow
			parts.append(["body", "衣身", Vector3(5.30, 4.84 * ts, 3.32), Vector3(0, 2.42 * ts, 0)])
			parts.append(["body", "领饰", Vector3(5.88, 2.15, 0.68), Vector3(0, th - 1.06, -1.84), Vector3(8, 0, 0)])
			parts.append(["body", "领饰", Vector3(5.78, 0.76, 3.68), Vector3(0, th - 0.30, 0.02)])
			parts.append(["body", "衣摆", Vector3(1.62, 1.48, 0.54), Vector3(0, th - 1.56, 1.80), Vector3(-6, 0, 0)])
			for side: String in ["右", "左"]:
				parts.append([side + "臂", side + "袖", Vector3(2.36, uh * 1.02, 2.36), Vector3(0, -uh * 0.48, 0)])
				parts.append([side + "手", side + "袖口", Vector3(2.28, lh * 0.76, 2.28), Vector3(0, -lh * 0.36, 0)])
		8: # 泡泡袖衬衫 (top_puff_blouse): romantic vintage cream puff-sleeve blouse with lace collar & sculpted chest bow
			parts.append(["body", "衣身", Vector3(5.26, 4.84 * ts, 3.30), Vector3(0, 2.42 * ts, 0)])
			parts.append(["body", "领饰", Vector3(5.66, 0.76, 3.62), Vector3(0, th - 0.30, 0.04)])
			parts.append(["body", "衣摆", Vector3(2.55, 1.02, 0.56), Vector3(0, th - 0.94, 1.82)])
			for side: String in ["右", "左"]:
				parts.append([side + "臂", side + "袖", Vector3(2.96, uh * 1.05, 2.96), Vector3(0, -uh * 0.46, 0)])
				parts.append([side + "手", side + "袖口", Vector3(2.26, lh * 0.74, 2.26), Vector3(0, -lh * 0.35, 0)])
		9: # 宽松风衣 (top_trench): classic belted double-breasted khaki trench coat with broad lapel, shoulder epaulettes & flared coat skirt
			parts.append(["body", "衣身", Vector3(5.68, 4.96 * ts, 3.72), Vector3(0, 2.44 * ts, 0)])
			parts.append(["body", "领饰", Vector3(5.96, 1.16, 3.94), Vector3(0, th - 0.46, 0.08)])
			var coat_drop := clampf(m.leg_h * 0.58, 1.85, 2.75)
			parts.append_array(_flared_skirt("衣摆", coat_drop, 0.42, 6.08, 4.02, 10.5, 0.98))
			for side: String in ["右", "左"]:
				parts.append([side + "臂", side + "袖", Vector3(2.62, uh * 1.02, 2.62), Vector3(0, -uh * 0.48, 0)])
				parts.append([side + "手", side + "袖口", Vector3(2.52, lh * 0.76, 2.52), Vector3(0, -lh * 0.36, 0)])
		10: # 挂脖露肩衫 (top_halter): breezy coastal sky-blue smocked halter top with sculpted neckband & ruffled waist peplum
			parts.append(["body", "衣身", Vector3(5.16, 4.68 * ts, 3.22), Vector3(0, 2.34 * ts, 0)])
			parts.append(["body", "领饰", Vector3(3.12, 0.78, 3.05), Vector3(0, th - 0.24, 0.02)])
			parts.append_array(_flared_skirt("衣摆", 1.38, 0.52, 5.56, 3.58, 19.0, 0.84))
		11:
			parts.append(["body", "衣身", Vector3(5.12, 3.65 * ts, 3.18), Vector3(0, 2.92 * ts, 0)])
			parts.append(["body", "领饰", Vector3(3.15, 0.82, 3.15), Vector3(0, th - 0.28, 0)])
			for side: String in ["右", "左"]:
				var sx: float = -1.0 if side == "右" else 1.0
				parts.append([side + "臂", side + "袖", Vector3(2.45, 1.25 * arm_s, 2.45), Vector3(0, -uh * 0.72, 0)])
				parts.append([side + "手", side + "袖口", Vector3(2.75, lh * 1.08, 3.45), Vector3(sx * 0.25, -lh * 0.46, -0.25), Vector3(6, 0, sx * 6)])
		12:
			parts.append(["body", "衣身", Vector3(5.26, 4.85 * ts, 3.30), Vector3(0, 2.42 * ts, 0)])
			parts.append(["body", "领饰", Vector3(6.45, 1.65, 4.15), Vector3(0, th - 0.95, -0.05)])
			parts.append(["body", "衣摆", Vector3(5.58, 1.15, 3.58), Vector3(0, 0.48, 0)])
			for side: String in ["右", "左"]:
				parts.append([side + "臂", side + "袖", Vector3(2.82, uh * 1.04, 2.82), Vector3(0, -uh * 0.48, 0)])
				parts.append([side + "手", side + "袖口", Vector3(2.26, lh * 0.78, 2.26), Vector3(0, -lh * 0.38, 0)])
		13:
			parts.append(["body", "衣身", Vector3(5.06, 4.76 * ts, 3.14), Vector3(0, 2.38 * ts, 0)])
			parts.append(["body", "领饰", Vector3(2.75, 0.80, 2.88), Vector3(0, th - 0.26, 0)])
			for side: String in ["右", "左"]:
				var sx: float = -1.0 if side == "右" else 1.0
				parts.append([side + "臂", side + "袖", Vector3(2.38, 0.95 * arm_s, 2.38), Vector3(0, -uh * 0.78, 0)])
				parts.append([side + "手", side + "袖口", Vector3(2.78, lh * 1.45, 3.35), Vector3(sx * 0.32, -lh * 0.64, -0.32), Vector3(8, 0, sx * 10)])
		14:
			parts.append(["body", "衣身", Vector3(5.48, 4.90 * ts, 3.52), Vector3(0, 2.44 * ts, 0)])
			parts.append(["body", "领饰", Vector3(3.35, 0.88, 3.25), Vector3(0, th - 0.25, 0)])
			parts.append(["body", "衣摆", Vector3(5.92, 1.65, 3.82), Vector3(0, 0.18, -0.08)])
			for side: String in ["右", "左"]:
				var sx: float = -1.0 if side == "右" else 1.0
				parts.append([side + "臂", side + "袖", Vector3(2.75, uh * 1.06, 2.85), Vector3(0, -uh * 0.48, 0)])
				parts.append([side + "手", side + "袖口", Vector3(3.05, lh * 1.32, 3.85), Vector3(sx * 0.30, -lh * 0.58, -0.35), Vector3(8, 0, sx * 8)])
		15:
			parts.append(["body", "衣身", Vector3(5.26, 4.86 * ts, 3.32), Vector3(0, 2.42 * ts, 0)])
			parts.append(["body", "领饰", Vector3(3.15, 1.25, 3.35), Vector3(0, th - 0.55, 0.12)])
			for side: String in ["右", "左"]:
				parts.append([side + "臂", side + "袖", Vector3(2.88, uh * 1.05, 2.88), Vector3(0, -uh * 0.48, 0)])
				parts.append([side + "手", side + "袖口", Vector3(2.72, lh * 0.78, 2.72), Vector3(0, -lh * 0.34, 0)])
		16, 17: # 潜水服（贴身连体短袖短裤）
			parts.append(["body", "衣身", Vector3(5.14, 4.80 * ts, 3.20), Vector3(0, 2.40 * ts, 0)])
			parts.append(["body", "领饰", Vector3(2.95, 0.65, 2.95), Vector3(0, th - 0.24, 0)])
			parts.append(["body", "衣摆", Vector3(5.20, 1.35, 3.22), Vector3(0, -0.15, 0)])
			var leg_cov := clampf(m.leg_h * 0.45, 1.25, 1.95)
			for side: String in ["右", "左"]:
				parts.append([side + "臂", side + "袖", Vector3(2.14, uh * 0.96, 2.14), Vector3(0, -uh * 0.46, 0)])
				parts.append([side + "腿", "衣摆", Vector3(2.26, leg_cov, 2.32), Vector3(0, -leg_cov * 0.46, 0)])
		18: # 蓝鲸女仆衫（深海海军蓝泡泡长袖 + 白色荷叶肩饰 + 褶皱白围兜与束腰扣）
			parts.append(["body", "衣身", Vector3(5.30, 4.86 * ts, 3.36), Vector3(0, 2.43 * ts, 0)])
			parts.append(["body", "领饰", Vector3(3.15, 0.72, 3.26), Vector3(0, th - 0.28, 0.04)])
			for sx_f: float in [-1.0, 1.0]:
				parts.append(["body", "领饰", Vector3(1.18, 2.35 * ts, 3.56), Vector3(sx_f * 2.22, th - 1.22 * ts, 0.04), Vector3(0.0, 0.0, -sx_f * 8.0)])
			for side: String in ["右", "左"]:
				parts.append([side + "臂", side + "袖", Vector3(2.86, uh * 1.04, 2.86), Vector3(0, -uh * 0.47, 0)])
				parts.append([side + "手", side + "袖口", Vector3(2.44, lh * 0.80, 2.44), Vector3(0, -lh * 0.37, 0)])
		19: # 日常打底 (base_daily / canvas_tee): clean oatmeal cotton crewneck tee with ribbed neckline & neat short sleeves
			parts.append(["body", "衣身", Vector3(5.20, 4.80 * ts, 3.26), Vector3(0, 2.40 * ts, 0)])
			parts.append(["body", "领饰", Vector3(3.45, 0.42, 3.06), Vector3(0, th - 0.16, 0.02)])
			for side: String in ["右", "左"]:
				parts.append([side + "臂", side + "袖", Vector3(2.28, 1.88 * arm_s, 2.28), Vector3(0, -0.86 * arm_s, 0)])
		20: # 格纹大衣 (coat_check): mid-length double-breasted tartan coat with notched collar & flared lower hem
			parts.append(["body", "衣身", Vector3(5.62, 4.94 * ts, 3.64), Vector3(0, 2.44 * ts, 0)])
			parts.append(["body", "领饰", Vector3(5.86, 1.08, 3.88), Vector3(0, th - 0.44, 0.08)])
			var chk_drop := clampf(m.leg_h * 0.44, 1.45, 2.15)
			parts.append(["body", "衣摆", Vector3(6.08, chk_drop, 4.00), Vector3(0, -chk_drop * 0.40, 0)])
			for side: String in ["右", "左"]:
				parts.append([side + "臂", side + "袖", Vector3(2.54, uh * 1.02, 2.54), Vector3(0, -uh * 0.48, 0)])
				parts.append([side + "手", side + "袖口", Vector3(2.46, lh * 0.72, 2.46), Vector3(0, -lh * 0.36, 0)])
		21: # 霜蔷旗袍衫（新中式纯白立领旗袍上衣 + 雾蓝短盖肩袖 + 露上臂分体深灰竖条纹长袖套/露指手套）
			parts.append(["body", "衣身", Vector3(5.24, 4.86 * ts, 3.30), Vector3(0.0, 2.43 * ts, 0.0)])
			parts.append(["body", "领饰", Vector3(3.15, 0.96, 3.18), Vector3(0.0, th - 0.22, 0.04)])
			for side: String in ["右", "左"]:
				# Short periwinkle cap shoulder sleeves leaving bare upper-arm skin cleanly exposed above arm warmers!
				parts.append([side + "臂", side + "袖", Vector3(2.44, uh * 0.42, 2.44), Vector3(0.0, -uh * 0.14, 0.0)])
				# Detached dark charcoal vertically-pinstriped forearm warmers / fingerless cuffs exposing fingertips
				parts.append([side + "手", side + "袖口", Vector3(2.36, lh * 0.78, 2.36), Vector3(0.0, -lh * 0.40, 0.0)])
	return parts


static func _flared_skirt(part_name: String, height: float, top_y: float, w_front: float, d_side: float, angle_deg: float, thickness: float = 0.95) -> Array:
	var out: Array = []
	var shift := Vector3(0, -height * 0.44, 0)
	for sign_x: float in [-1.0, 1.0]:
		var tilt := Vector3(0, 0, angle_deg * sign_x)
		var pitch := Vector3(-angle_deg * sign_x, 0, 0)
		var flared := Vector3((w_front * 0.44) * sign_x, top_y, 0) + shift.rotated(Vector3.BACK, deg_to_rad(tilt.z))
		var fore := Vector3(0, top_y, (d_side * 0.46) * sign_x) + shift.rotated(Vector3.RIGHT, deg_to_rad(pitch.x))
		out.append(["body", part_name, Vector3(thickness, height, d_side), flared, tilt])
		out.append(["body", part_name, Vector3(w_front, height, thickness), fore, pitch])
	return out


static func _bottoms(id: int, m: Dictionary) -> Array:
	var leg_h: float = m.leg_h
	var parts: Array = []
	match id:
		0:
			for sign_x: float in [-1.0, 1.0]:
				var tilt := Vector3(0, 0, 16 * sign_x)
				var pitch := Vector3(-16 * sign_x, 0, 0)
				var shift := Vector3(0, -0.95, 0)
				var flared := Vector3(2.35 * sign_x, 0.8, 0) + shift.rotated(Vector3.BACK, deg_to_rad(tilt.z))
				var fore := Vector3(0, 0.8, 1.45 * sign_x) + shift.rotated(Vector3.RIGHT, deg_to_rad(pitch.x))
				parts.append(["body", "下摆", Vector3(1.05, 2.3, 3.2), flared, tilt])
				parts.append(["body", "下摆", Vector3(5.4, 2.3, 1.05), fore, pitch])
		1: # 休闲短裤 (pants_short): tailored belted denim/linen shorts with rolled cuff legs
			parts.append(["body", "腰饰", Vector3(5.44, 0.72, 3.46), Vector3(0, 0.48, 0)])
			parts.append(["body", "下摆", Vector3(5.22, 1.18, 3.22), Vector3(0, 0.16, 0)])
			var sh := clampf(leg_h * 0.42, 1.25, 1.85)
			for side: String in ["右", "左"]:
				parts.append([side + "腿", side + "裤脚", Vector3(2.44, sh, 2.50), Vector3(0, -sh * 0.46, 0)])
		2: # 直筒长裤 (pants_long): straight canvas trousers with leather waist belt & cuffed ankles
			parts.append(["body", "腰饰", Vector3(5.44, 0.72, 3.46), Vector3(0, 0.48, 0)])
			parts.append(["body", "下摆", Vector3(5.22, 1.18, 3.22), Vector3(0, 0.16, 0)])
			var lh := maxf(2.78, leg_h - 0.26)
			for side: String in ["右", "左"]:
				parts.append([side + "腿", side + "裤脚", Vector3(2.42, lh, 2.48), Vector3(0, -lh * 0.48, 0)])
		3: # 及膝A字裙 (skirt_midi): belted high-waist A-line midi skirt with front button placket
			var kh := clampf(leg_h * 0.74 + 0.68, 2.82, 3.92)
			parts.append(["body", "腰饰", Vector3(5.44, 0.80, 3.46), Vector3(0, 0.52, 0)])
			parts.append_array(_flared_skirt("下摆", kh, 0.68, 5.62, 3.52, 13.0, 1.02))
		4: # 蓬蓬蛋糕裙 (skirt_cake): 2-tier scalloped lace blush cake skirt with satin waist bow
			var h1 := clampf(leg_h * 0.60 + 0.58, 2.42, 3.22)
			parts.append(["body", "腰饰", Vector3(5.44, 0.78, 3.46), Vector3(0, 0.56, 0)])
			parts.append(["body", "腰饰", Vector3(1.55, 0.92, 0.58), Vector3(0.0, 0.54, 1.88)])
			parts.append_array(_flared_skirt("下摆", h1, 0.62, 5.72, 3.66, 18.5, 1.05))
			parts.append_array(_flared_skirt("外裙", h1 * 0.58, 0.76, 6.02, 3.92, 22.5, 0.94))
		5: # 宽松阔腿裤 (pants_wide): high-waist pleated draped wide-leg linen trousers with leather belt
			parts.append(["body", "腰饰", Vector3(5.46, 0.74, 3.48), Vector3(0, 0.50, 0)])
			parts.append(["body", "下摆", Vector3(5.36, 1.24, 3.34), Vector3(0, 0.18, 0)])
			var wh := maxf(2.88, leg_h - 0.20)
			for side: String in ["右", "左"]:
				parts.append([side + "腿", side + "裤脚", Vector3(2.74, wh, 2.82), Vector3(0, -wh * 0.48, 0)])
		6: # 曳地长裙 (skirt_floor): graceful flowing high-waist sashed maxi skirt with woven border
			var full_h := leg_h + 0.44
			parts.append(["body", "腰饰", Vector3(5.44, 0.82, 3.46), Vector3(0, 0.54, 0)])
			parts.append_array(_flared_skirt("下摆", full_h, 0.70, 5.88, 3.92, 11.5, 1.12))
		7:
			var sh2 := clampf(leg_h * 0.56 + 0.55, 2.30, 3.05)
			var tail_h := leg_h + 0.15
			parts.append(["body", "腰饰", Vector3(5.45, 0.78, 3.48), Vector3(0, 0.65, 0)])
			parts.append_array(_flared_skirt("下摆", sh2, 0.58, 5.60, 3.65, 19.0, 1.02))
			parts.append(["body", "外裙", Vector3(3.15, sh2 * 0.86, 0.85), Vector3(-0.75, 0.58 - sh2 * 0.38, 1.88), Vector3(-18, 0, -6)])
			parts.append(["body", "外裙", Vector3(5.75, sh2 * 0.92, 0.95), Vector3(0, 0.58 - sh2 * 0.40, -1.88), Vector3(20, 0, 0)])
			for sx: float in [-1.0, 1.0]:
				parts.append(["body", "外裙", Vector3(1.15, tail_h, 2.25), Vector3(sx * 3.25, 0.45 - tail_h * 0.42, -0.35), Vector3(8, 0, sx * 24)])
		8:
			var full_h := leg_h + 0.48
			parts.append(["body", "腰饰", Vector3(5.52, 0.90, 3.52), Vector3(0, 0.68, 0)])
			parts.append(["body", "腰饰", Vector3(1.15, full_h * 0.58, 0.68), Vector3(0.25, 0.55 - full_h * 0.28, 2.15), Vector3(-15, 0, 5)])
			parts.append_array(_flared_skirt("下摆", full_h, 0.72, 6.05, 4.15, 15.5, 1.18))
			for sx: float in [-1.0, 1.0]:
				parts.append(["body", "外裙", Vector3(1.15, full_h * 0.92, 3.85), Vector3(sx * 3.25, 0.68 - full_h * 0.42, -0.15), Vector3(0, 0, sx * 20)])
			parts.append(["body", "外裙", Vector3(6.25, full_h * 0.94, 1.15), Vector3(0, 0.68 - full_h * 0.42, -2.25), Vector3(17, 0, 0)])
		9:
			var full_h := leg_h + 0.48
			parts.append(["body", "腰饰", Vector3(5.32, 0.78, 3.34), Vector3(0, 0.58, 0)])
			parts.append(["body", "下摆", Vector3(2.85, full_h * 0.92, 0.95), Vector3(1.45, 0.62 - full_h * 0.44, 1.82), Vector3(-12, 0, 8)])
			parts.append(["body", "下摆", Vector3(2.15, full_h * 0.56, 0.95), Vector3(-1.85, 0.62 - full_h * 0.26, 1.72), Vector3(-12, 0, -10)])
			for sx: float in [-1.0, 1.0]:
				parts.append(["body", "外裙", Vector3(1.15, full_h * 0.98, 4.15), Vector3(sx * 3.10, 0.65 - full_h * 0.45, -0.25), Vector3(0, 0, sx * 17)])
			parts.append(["body", "下摆", Vector3(6.25, full_h * 1.02, 1.25), Vector3(0, 0.65 - full_h * 0.46, -2.25), Vector3(18, 0, 0)])
		10:
			var full_h := leg_h + 0.44
			parts.append(["body", "腰饰", Vector3(5.55, 0.88, 3.55), Vector3(0, 0.65, 0)])
			parts.append_array(_flared_skirt("下摆", full_h, 0.70, 5.80, 3.90, 11.5, 1.10))
			for sx: float in [-1.0, 1.0]:
				parts.append(["body", "外裙", Vector3(1.10, full_h * 0.88, 3.95), Vector3(sx * 3.05, 0.65 - full_h * 0.40, -0.08), Vector3(0, 0, sx * 14.5)])
			parts.append(["body", "外裙", Vector3(6.05, full_h * 0.90, 1.10), Vector3(0, 0.65 - full_h * 0.40, -2.08), Vector3(13, 0, 0)])
		11:
			var full_h := leg_h + 0.46
			parts.append(["body", "腰饰", Vector3(5.52, 0.88, 3.50), Vector3(0, 0.66, 0)])
			parts.append(["body", "腰饰", Vector3(0.95, full_h * 0.64, 0.65), Vector3(0.95, 0.58 - full_h * 0.30, 2.08), Vector3(-13, 0, 4)])
			parts.append_array(_flared_skirt("下摆", full_h, 0.70, 5.88, 3.95, 13.0, 1.12))
			for sx: float in [-1.0, 1.0]:
				parts.append(["body", "外裙", Vector3(1.65, full_h * 0.82, 1.10), Vector3(sx * 2.15, 0.65 - full_h * 0.36, 1.88), Vector3(-14, 0, sx * 14)])
				parts.append(["body", "外裙", Vector3(1.15, full_h * 0.92, 4.05), Vector3(sx * 3.18, 0.65 - full_h * 0.42, -0.15), Vector3(0, 0, sx * 17)])
			parts.append(["body", "外裙", Vector3(6.15, full_h * 0.94, 1.15), Vector3(0, 0.65 - full_h * 0.42, -2.18), Vector3(15, 0, 0)])
		12: # 蓝鲸围裙裙（深海海军蓝蓬蓬A字裙 + 金纹白蕾丝裙边 + 蓝鲸刺绣白围裙 + 后腰白蝴蝶结系带）
			var kh := clampf(leg_h * 0.44 + 0.64, 2.15, 2.78)
			parts.append(["body", "腰饰", Vector3(5.48, 0.80, 3.52), Vector3(0.0, 0.64, 0.0)])
			parts.append(["body", "腰饰", Vector3(1.35, 1.25, 0.95), Vector3(0.0, 0.50, -2.12)])
			for sx_w: float in [-1.0, 1.0]:
				parts.append(["body", "腰饰", Vector3(2.55, 1.55, 0.88), Vector3(sx_w * 1.95, 0.42, -2.22), Vector3(8.0, -sx_w * 16.0, sx_w * 12.0)])
				parts.append(["body", "腰饰", Vector3(1.60, 2.15, 0.82), Vector3(sx_w * 3.12, -0.42, -1.18), Vector3(12.0, -sx_w * 24.0, sx_w * 24.0)])
			parts.append_array(_flared_skirt("下摆", kh, 0.62, 5.95, 3.95, 19.5, 1.12))
			parts.append(["body", "外裙", Vector3(3.85, kh * 0.88, 0.92), Vector3(0.0, 0.62 - kh * 0.39, 2.18 + kh * 0.14), Vector3(-19.5, 0.0, 0.0)])
		13: # 霜蔷开衩裙（深灰百褶短裙 + 雾蓝波浪花边裙脚 + 纯白黑边梯形旗袍前摆/后摆 + 双腰珍珠流苏结与右下角蓝蔷薇印花）
			var kh := clampf(leg_h * 0.34 + 0.42, 1.80, 2.12)
			parts.append(["body", "腰饰", Vector3(5.36, 0.72, 3.38), Vector3(0.0, 0.70, 0.0)])
			parts.append_array(_flared_skirt("下摆", kh, 0.76, 5.92, 3.88, 19.5, 1.08))
			parts.append(["body", "外裙", Vector3(4.15, kh * 0.90, 0.90), Vector3(0.0, 0.76 - kh * 0.40, 2.08 + kh * 0.14), Vector3(-19.5, 0.0, 0.0)])
			parts.append(["body", "外裙", Vector3(4.05, kh * 0.88, 0.88), Vector3(0.0, 0.76 - kh * 0.40, -(2.06 + kh * 0.14)), Vector3(19.5, 0.0, 0.0)])
	return parts


static func _shoes(id: int, m: Dictionary) -> Array:
	var leg_h: float = m.leg_h
	var parts: Array = []
	for side: String in ["右", "左"]:
		match id:
			0:
				var bh := clampf(leg_h * 0.54, 1.85, 2.35)
				var sock_h := clampf(leg_h * 0.44, 1.30, 1.95)
				parts.append([side + "腿", side + "鞋", Vector3(2.42, bh, 2.76), Vector3(0, -leg_h + bh * 0.5 - 0.04, 0.14)])
				parts.append([side + "腿", side + "袜", Vector3(2.30, sock_h, 2.38), Vector3(0, -leg_h + bh + sock_h * 0.44, 0.0)])
			1: # 帆布鞋 (shoes_canvas): sea-breeze low-top canvas sneakers with cream rubber toe & short ankle crew socks
				var h := 1.28
				var sock_h := 0.72
				parts.append([side + "腿", side + "鞋", Vector3(2.44, h, 2.86), Vector3(0, -leg_h + h * 0.5 - 0.05, 0.18)])
				parts.append([side + "腿", side + "袜", Vector3(2.26, sock_h, 2.32), Vector3(0, -leg_h + h + sock_h * 0.42, 0.0)])
			2: # 凉鞋 (shoes_sandals): open coastal cork-sole sandals with braided front & ankle straps (character's real skin peeks through!)
				parts.append([side + "腿", side + "鞋", Vector3(2.42, 0.34, 2.82), Vector3(0, -leg_h + 0.14, 0.16)])
				parts.append([side + "腿", side + "鞋", Vector3(2.46, 0.36, 0.92), Vector3(0, -leg_h + 0.46, 0.68)])
				parts.append([side + "腿", side + "袜", Vector3(2.38, 0.34, 2.34), Vector3(0, -leg_h + 0.94, 0.02)])
			3:
				var sh := 0.92
				var sock_h := clampf(leg_h * 0.42, 1.15, 1.75)
				parts.append([side + "腿", side + "鞋", Vector3(2.38, sh, 2.78), Vector3(0, -leg_h + sh * 0.5 - 0.05, 0.16)])
				parts.append([side + "腿", side + "袜", Vector3(2.24, sock_h, 2.30), Vector3(0, -leg_h + sh + sock_h * 0.46, 0)])
			4:
				var sh := 1.15
				var shaft := clampf(leg_h * 0.64, 1.65, 2.65)
				parts.append([side + "腿", side + "鞋", Vector3(2.42, sh, 2.82), Vector3(0, -leg_h + sh * 0.5 - 0.05, 0.18)])
				parts.append([side + "腿", side + "袜", Vector3(2.34, shaft, 2.42), Vector3(0, -leg_h + sh + shaft * 0.44, 0.02)])
			5:
				var sh := 0.95
				var sock_h := maxf(1.85, leg_h - sh - 0.18)
				parts.append([side + "腿", side + "鞋", Vector3(2.38, sh, 2.78), Vector3(0, -leg_h + sh * 0.5 - 0.05, 0.16)])
				parts.append([side + "腿", side + "袜", Vector3(2.22, sock_h, 2.28), Vector3(0, -leg_h + sh + sock_h * 0.48, 0)])
			6:
				var sh := 1.22
				var sock_h := clampf(leg_h * 0.52, 1.45, 2.25)
				parts.append([side + "腿", side + "鞋", Vector3(2.46, sh, 2.88), Vector3(0, -leg_h + sh * 0.5 - 0.05, 0.20)])
				parts.append([side + "腿", side + "袜", Vector3(2.68, sock_h, 2.68), Vector3(0, -leg_h + sh + sock_h * 0.42, 0.02)])
			7:
				var sh := 1.08
				var shaft := clampf(leg_h * 0.54, 1.45, 2.25)
				parts.append([side + "腿", side + "鞋", Vector3(2.44, sh, 2.86), Vector3(0, -leg_h + sh * 0.5 - 0.05, 0.19)])
				parts.append([side + "腿", side + "袜", Vector3(2.32, shaft, 2.40), Vector3(0, -leg_h + sh + shaft * 0.44, 0.02)])
			8:
				var sh := 0.95
				parts.append([side + "腿", side + "鞋", Vector3(2.32, sh, 2.76), Vector3(0, -leg_h + sh * 0.5 - 0.05, 0.18)])
				parts.append([side + "腿", side + "袜", Vector3(2.24, 0.42, 2.28), Vector3(0, -leg_h + sh + 0.35, 0)])
			9: # 蓝鲸荷叶袜玛丽珍（深海海军蓝扣带玛丽珍鞋 + 纯白蕾丝荷叶边短袜）
				var sh := 0.95
				var sock_h := clampf(leg_h * 0.36, 1.05, 1.55)
				parts.append([side + "腿", side + "鞋", Vector3(2.38, sh, 2.82), Vector3(0, -leg_h + sh * 0.5 - 0.05, 0.18)])
				parts.append([side + "腿", side + "袜", Vector3(2.26, sock_h, 2.32), Vector3(0, -leg_h + sh + sock_h * 0.46, 0.0)])
				parts.append([side + "腿", side + "袜", Vector3(2.58, 0.48, 2.62), Vector3(0, -leg_h + sh + sock_h - 0.14, 0.0)])
			10: # 雨靴 (shoes_rain): glossy tall waterproof rain boots with flared cuff
				var sh := 1.18
				var shaft := clampf(leg_h * 0.66, 1.72, 2.68)
				parts.append([side + "腿", side + "鞋", Vector3(2.48, sh, 2.88), Vector3(0, -leg_h + sh * 0.5 - 0.05, 0.20)])
				parts.append([side + "腿", side + "袜", Vector3(2.48, shaft, 2.56), Vector3(0, -leg_h + sh + shaft * 0.44, 0.04)])
			11: # 条纹袜白短靴（纯白黑系带蝴蝶结马丁短靴 + 深灰银竖条纹过膝袜 + 袜口外侧黑结珍珠流苏饰）
				var sx_s := -1.0 if side == "右" else 1.0
				var sh := clampf(leg_h * 0.28, 1.04, 1.42)
				var sock_h := clampf(leg_h * 0.27, 1.04, 1.38)
				parts.append([side + "腿", side + "鞋", Vector3(2.44, sh, 2.84), Vector3(0.0, -leg_h + sh * 0.5 - 0.05, 0.18)])
				parts.append([side + "腿", side + "袜", Vector3(2.26, sock_h, 2.32), Vector3(0.0, -leg_h + sh + sock_h * 0.48, 0.0)])
				parts.append([side + "腿", side + "袜", Vector3(0.72, 1.02, 0.72), Vector3(sx_s * 1.18, -leg_h + sh + sock_h - 0.56, 0.12), Vector3(0.0, 0.0, -sx_s * 12.0)])
	return parts


static func _backs(id: int, m: Dictionary) -> Array:
	var th: float = m.torso_h
	var parts: Array = []
	match id:
		1:
			parts.append(["body", "尾身", Vector3(1.65, 1.65, 2.75), Vector3(-0.65, 0.75, -2.55), Vector3(-12, -24, 0)])
			parts.append(["body", "尾身", Vector3(1.95, 1.95, 2.85), Vector3(-2.65, 0.55, -4.25), Vector3(4, -48, 0)])
			parts.append(["body", "尾尖", Vector3(2.05, 2.25, 2.75), Vector3(-4.55, 1.85, -4.85), Vector3(38, -62, 0)])
		2:
			for sx: float in [-1.0, 1.0]:
				parts.append(["body", "副翼", Vector3(4.15, 0.88, 0.88), Vector3(sx * 3.65, th * 0.78, -1.85), Vector3(8, -sx * 18, sx * 22)])
				parts.append(["body", "主体", Vector3(4.85, 3.35, 0.58), Vector3(sx * 4.25, th * 0.54, -2.25), Vector3(8, -sx * 20, sx * 18)])
				parts.append(["body", "副翼", Vector3(4.05, 0.78, 0.78), Vector3(sx * 6.95, th * 0.86, -2.85), Vector3(10, -sx * 26, -sx * 16)])
				parts.append(["body", "主体", Vector3(4.25, 3.05, 0.52), Vector3(sx * 7.35, th * 0.56, -3.18), Vector3(10, -sx * 28, -sx * 14)])
		3:
			parts.append_array(_backs(2, m))
			parts.append(["body", "尾身", Vector3(2.55, 2.25, 3.35), Vector3(0.35, 0.65, -2.75), Vector3(-22, 14, 0)])
			parts.append(["body", "尾身", Vector3(2.25, 1.95, 3.55), Vector3(1.95, -0.55, -4.85), Vector3(-12, 38, 0)])
			parts.append(["body", "尾尖", Vector3(1.65, 1.55, 3.25), Vector3(4.15, -0.85, -5.85), Vector3(8, 64, 0)])
		4:
			parts.append(["body", "尾身", Vector3(2.55, 2.55, 3.35), Vector3(0.85, 0.75, -2.75), Vector3(-22, 26, 0)])
			parts.append(["body", "尾身", Vector3(3.15, 3.05, 3.55), Vector3(2.95, -0.15, -4.45), Vector3(-12, 48, 0)])
			parts.append(["body", "尾尖", Vector3(2.65, 2.55, 3.15), Vector3(5.05, -0.45, -5.15), Vector3(6, 62, 0)])
		5:
			parts.append(["body", "饰结", Vector3(1.25, 1.25, 1.05), Vector3(0, th * 0.26, -2.05)])
			for sx: float in [-1.0, 1.0]:
				parts.append(["body", "主体", Vector3(2.65, 1.85, 0.85), Vector3(sx * 1.85, th * 0.30, -2.18), Vector3(6, -sx * 14, sx * 14)])
				parts.append(["body", "副翼", Vector3(1.15, 3.35, 0.65), Vector3(sx * 1.15, th * 0.20 - 1.95, -2.35), Vector3(14, 0, sx * 16)])
		6:
			parts.append(["body", "饰结", Vector3(5.65, 0.85, 3.75), Vector3(0, th - 0.32, -0.15)])
			parts.append(["body", "主体", Vector3(6.25, th * 0.92, 0.85), Vector3(0, th * 0.50, -2.15), Vector3(14, 0, 0)])
			parts.append(["body", "主体", Vector3(6.85, th * 0.52, 0.80), Vector3(0, th * 0.02, -2.72), Vector3(18, 0, 0)])
		7: # 双肩小书包 (back_backpack): stitched leather satchel backpack with folded top flap, front pouch, brass buckle & shoulder straps
			parts.append(["body", "主体", Vector3(4.25, 3.85, 2.02), Vector3(0, th * 0.50, -2.48)])
			parts.append(["body", "副翼", Vector3(4.42, 1.38, 2.22), Vector3(0, th * 0.82, -2.52), Vector3(4.0, 0.0, 0.0)])
			parts.append(["body", "副翼", Vector3(3.38, 1.62, 0.68), Vector3(0, th * 0.32, -3.56)])
			parts.append(["body", "饰结", Vector3(1.18, 0.88, 0.58), Vector3(0, th * 0.62, -3.60)])
			parts.append(["body", "饰结", Vector3(1.55, 0.62, 0.58), Vector3(0, th * 1.00, -2.18)])
			for sx_bp: float in [-1.0, 1.0]:
				parts.append(["body", "饰结", Vector3(0.72, th * 0.86, 0.42), Vector3(sx_bp * 1.65, th * 0.56, 1.68)])
		8: # 蓝鲸摆尾（低位浅蓝鲸腹弧线 -> 收窄尾柄绕出衣袖与头发外侧 -> 两片月牙尾鳍全部舒展于开阔空间、撑开清晰 84° 大V型鲸尾凹口）
			# Curved muscular tail root & sweeping lower arc hugging beneath skirt hem
			parts.append(["body", "尾身", Vector3(2.25, 1.72, 2.85), Vector3(1.15, -1.08, -2.50), Vector3(-14.0, 28.0, 0.0)])
			parts.append(["body", "尾身", Vector3(2.05, 1.52, 3.35), Vector3(3.85, -1.78, -3.20), Vector3(-4.0, 68.0, 12.0)])
			# Bright pale periwinkle-blue whale belly along the entire lower swept curve
			parts.append(["body", "主体", Vector3(2.12, 0.90, 3.20), Vector3(3.92, -2.36, -3.12), Vector3(-4.0, 68.0, 12.0)])
			parts.append(["body", "主体", Vector3(1.38, 1.02, 2.15), Vector3(6.18, -1.68, -2.75), Vector3(6.0, 38.0, -36.0)])
			# Slender narrow whale tail peduncle curving out & forward-up completely clear of hair & sleeves
			parts.append(["body", "尾身", Vector3(1.26, 2.45, 1.26), Vector3(6.95, -0.58, -2.35), Vector3(6.0, 18.0, -34.0)])
			# Iconic wide twin-wing crescent whale fluke — BOTH blades fully in open air with crisp 84 deg V-notch!
			# Blade 1 (Upper-Inner Fluke Wing): sweeps cleanly UP & gently inward above hair curve
			parts.append(["body", "尾尖", Vector3(1.65, 2.35, 0.92), Vector3(7.15, 1.38, -2.05), Vector3(6.0, 8.0, 16.0)])
			parts.append(["body", "尾尖", Vector3(1.12, 1.78, 0.84), Vector3(6.48, 3.05, -1.98), Vector3(6.0, 8.0, 34.0)])
			# Blade 2 (Outer-Right Fluke Wing): sweeps boldly OUTWARD-RIGHT & UP forming unmistakable whale tail V-fork!
			parts.append(["body", "副翼", Vector3(2.45, 1.62, 0.92), Vector3(8.78, 0.72, -2.10), Vector3(6.0, 10.0, 24.0)])
			parts.append(["body", "副翼", Vector3(1.85, 1.12, 0.84), Vector3(10.35, 1.58, -2.15), Vector3(6.0, 10.0, 40.0)])
	return parts


static func pieces(layer: String, id: int, metrics: Dictionary = {}) -> Array:
	if id == EMPTY.get(layer, -1):
		return []
	var m: Dictionary = metrics if not metrics.is_empty() else _default_metrics()
	match layer:
		"hat": return _headwear(id)
		"top": return _tops(id, m)
		"bottom": return _bottoms(id, m)
		"shoes": return _shoes(id, m)
		"back": return _backs(id, m)
	return []
