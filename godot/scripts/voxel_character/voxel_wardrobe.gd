extends RefCounted
## Mai Valley Voxel Character · Parametric Wardrobe & Accessory Cuboid Catalog.
const EMPTY := {"top": 37, "bottom": 20, "shoes": 16, "hat": 0, "back": 0}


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
		19: # 垂檐纯棉渔夫帽 (hat_bucket): taller rounded octagonal crown + seamless 8-sided downward-sloped bell brim (4 cardinal + 4 mitered diagonal panels!)
			return [
				["hat", "帽身", Vector3(8.2, 1.58, 6.8), Vector3(0.0, 1.14, 0.0)],
				["hat", "帽身", Vector3(6.8, 1.58, 8.2), Vector3(0.0, 1.14, 0.0)],
				["hat", "帽顶", Vector3(6.6, 0.64, 6.6), Vector3(0.0, 2.12, 0.0)],
				["hat", "帽带", Vector3(8.38, 0.58, 6.98), Vector3(0.0, 0.44, 0.0)],
				["hat", "帽带", Vector3(6.98, 0.58, 8.38), Vector3(0.0, 0.44, 0.0)],
				# Smooth octagonal shoulder ring + 8-panel downward bell brim (zero sharp square corners!)
				["hat", "帽檐", Vector3(9.3, 0.52, 7.6), Vector3(0.0, 0.06, 0.0)],
				["hat", "帽檐", Vector3(7.6, 0.52, 9.3), Vector3(0.0, 0.06, 0.0)],
				["hat", "帽檐", Vector3(5.3, 0.54, 1.88), Vector3(0.0, -0.34, 4.68), Vector3(28.0, 0.0, 0.0)],
				["hat", "帽檐", Vector3(5.3, 0.54, 1.88), Vector3(0.0, -0.34, -4.68), Vector3(-28.0, 0.0, 0.0)],
				["hat", "帽檐", Vector3(1.88, 0.54, 5.3), Vector3(-4.68, -0.34, 0.0), Vector3(0.0, 0.0, 28.0)],
				["hat", "帽檐", Vector3(1.88, 0.54, 5.3), Vector3(4.68, -0.34, 0.0), Vector3(0.0, 0.0, -28.0)],
				["hat", "帽檐", Vector3(3.65, 0.52, 1.82), Vector3(3.32, -0.34, 3.32), Vector3(28.0, 45.0, 0.0)],
				["hat", "帽檐", Vector3(3.65, 0.52, 1.82), Vector3(-3.32, -0.34, 3.32), Vector3(28.0, -45.0, 0.0)],
				["hat", "帽檐", Vector3(3.65, 0.52, 1.82), Vector3(3.32, -0.34, -3.32), Vector3(28.0, 135.0, 0.0)],
				["hat", "帽檐", Vector3(3.65, 0.52, 1.82), Vector3(-3.32, -0.34, -3.32), Vector3(28.0, -135.0, 0.0)],
			]
		20: # 头戴大耳罩耳机 (hat_headphones): cushioned crown arch + metallic slider forks + rounded octagonal studio earcups & plush coral cushions
			var p: Array = [
				["hat", "帽带", Vector3(10.0, 0.90, 1.88), Vector3(0.0, 0.82, 0.14)],
				["hat", "饰件", Vector3(6.6, 0.52, 1.56), Vector3(0.0, 0.36, 0.14)],
			]
			for sx: float in [-1.0, 1.0]:
				# Metallic adjustable slider + curved temple arms clearing fluffy side curls cleanly!
				p.append(["hat", "帽带", Vector3(0.88, 2.55, 1.38), Vector3(sx * 5.20, -0.58, 0.14), Vector3(0.0, 0.0, sx * 6.0)])
				p.append(["hat", "饰件", Vector3(0.78, 1.95, 1.12), Vector3(sx * 5.44, -2.05, 0.18), Vector3(0.0, 0.0, sx * 2.0)])
				# Visibly peeking plush coral cushion ring (octagonal crossed slabs)
				p.append(["hat", "帽檐", Vector3(1.06, 3.16, 2.22), Vector3(sx * 5.04, -3.65, 0.20)])
				p.append(["hat", "帽檐", Vector3(1.06, 2.22, 3.16), Vector3(sx * 5.04, -3.65, 0.20)])
				# Rounded octagonal matte-ivory outer earcup shells + metallic hub disc
				p.append(["hat", "帽身", Vector3(1.36, 3.36, 2.34), Vector3(sx * 5.76, -3.65, 0.20)])
				p.append(["hat", "帽身", Vector3(1.36, 2.34, 3.36), Vector3(sx * 5.76, -3.65, 0.20)])
				p.append(["hat", "饰件", Vector3(0.76, 1.82, 1.82), Vector3(sx * 6.38, -3.65, 0.20)])
			return p
		21: # 护目镜飞行员帽 (hat_aviator): 3-tier rounded leather dome + plush sheepskin brow cuff & earflaps + dual 3D brass goggles
			var p: Array = [
				["hat", "帽身", Vector3(8.7, 1.34, 7.1), Vector3(0.0, 0.68, -0.06)],
				["hat", "帽身", Vector3(7.1, 1.34, 8.7), Vector3(0.0, 0.68, -0.06)],
				["hat", "帽顶", Vector3(7.2, 0.76, 6.0), Vector3(0.0, 1.54, -0.06)],
				["hat", "帽顶", Vector3(6.0, 0.76, 7.2), Vector3(0.0, 1.54, -0.06)],
				["hat", "帽顶", Vector3(5.2, 0.48, 5.2), Vector3(0.0, 2.04, -0.06)],
				["hat", "帽带", Vector3(8.85, 0.72, 8.85), Vector3(0.0, 0.56, 0.04)],
				# Plush sheepskin front brow cuff peeking right under the goggles
				["hat", "内耳", Vector3(7.6, 0.74, 1.12), Vector3(0.0, -0.06, 4.18), Vector3(-4.0, 0.0, 0.0)],
				# Forehead aviator goggle bridge & twin brass-framed sky-glass lenses
				["hat", "饰件", Vector3(1.28, 0.76, 0.88), Vector3(0.0, 0.66, 4.48)],
			]
			for sx: float in [-1.0, 1.0]:
				# Plush sheepskin-lined dangling earflaps clearing fluffy side hair cleanly!
				p.append(["hat", "猫耳", Vector3(1.26, 3.72, 2.78), Vector3(sx * 5.18, -1.78, 0.14), Vector3(0.0, 0.0, -sx * 12.0)])
				p.append(["hat", "内耳", Vector3(0.76, 3.12, 2.94), Vector3(sx * 4.86, -1.86, 0.16), Vector3(0.0, 0.0, -sx * 12.0)])
				p.append(["hat", "内耳", Vector3(1.20, 1.32, 3.00), Vector3(sx * 5.56, -3.52, 0.16), Vector3(0.0, 0.0, -sx * 14.0)])
				# Twin 3D goggle rims & glossy lenses
				p.append(["hat", "饰件", Vector3(2.58, 2.18, 0.94), Vector3(sx * 2.00, 0.70, 4.44), Vector3(-6.0, -sx * 8.0, 0.0)])
				p.append(["hat", "眼罩", Vector3(1.88, 1.50, 0.58), Vector3(sx * 2.00, 0.70, 4.80), Vector3(-6.0, -sx * 8.0, 0.0)])
			return p
		22: # 软萌垂耳兔耳箍 (hat_bunny_floppy): smooth 3-segment curved drooping left bunny ear clearing both puffy & long wavy hair + sculpted 3-piece bow
			return [
				["hat", "帽带", Vector3(8.8, 0.68, 1.18), Vector3(0.0, 0.45, 0.42)],
				# Character's right ear (-X): tall perky upright base + soft forward-flopped ear tip
				["hat", "猫耳", Vector3(1.96, 3.32, 1.26), Vector3(-2.42, 1.92, 0.36), Vector3(-4.0, 8.0, 12.0)],
				["hat", "内耳", Vector3(1.12, 2.52, 0.48), Vector3(-2.38, 1.88, 0.88), Vector3(-4.0, 8.0, 12.0)],
				["hat", "猫耳", Vector3(1.86, 2.48, 1.16), Vector3(-3.04, 3.92, 1.12), Vector3(40.0, 10.0, 22.0)],
				["hat", "内耳", Vector3(1.04, 1.86, 0.44), Vector3(-3.02, 3.66, 1.44), Vector3(40.0, 10.0, 22.0)],
				# Character's left ear (+X): smooth 3-segment flowing lop curve sweeping boldly clear of puffy & long wavy hair!
				["hat", "猫耳", Vector3(2.38, 1.82, 1.28), Vector3(3.52, 1.14, 0.48), Vector3(-4.0, -8.0, -40.0)],
				["hat", "猫耳", Vector3(2.06, 2.42, 1.28), Vector3(5.26, -0.02, 0.58), Vector3(-4.0, -10.0, -24.0)],
				["hat", "内耳", Vector3(1.18, 1.88, 0.50), Vector3(5.14, -0.06, 1.10), Vector3(-4.0, -10.0, -24.0)],
				["hat", "猫耳", Vector3(1.94, 2.72, 1.26), Vector3(6.24, -2.02, 0.72), Vector3(-4.0, -10.0, -8.0)],
				["hat", "内耳", Vector3(1.12, 2.16, 0.50), Vector3(6.10, -2.06, 1.24), Vector3(-4.0, -10.0, -8.0)],
				# Sculpted 3-piece pastel sky-blue ribbon bow tucked neatly at left ear root
				["hat", "饰件", Vector3(1.36, 1.12, 0.82), Vector3(2.58, 1.32, 1.28), Vector3(-6.0, -12.0, 18.0)],
				["hat", "饰件", Vector3(1.36, 1.12, 0.82), Vector3(3.72, 1.20, 1.22), Vector3(-6.0, -16.0, -24.0)],
				["hat", "饰件", Vector3(0.88, 0.88, 0.96), Vector3(3.15, 1.26, 1.34), Vector3(-6.0, -14.0, 0.0)],
			]
		23: # 竹编旅人圆锥斗笠 (hat_bamboo_cone): clean wide-span 4-tier conical bamboo hat (zero vertical cylinder crown!)
			return [
				["hat", "帽檐", Vector3(13.6, 0.54, 10.2), Vector3(0.0, -0.08, 0.0)],
				["hat", "帽檐", Vector3(10.2, 0.54, 13.6), Vector3(0.0, -0.08, 0.0)],
				["hat", "帽身", Vector3(10.8, 0.82, 8.2), Vector3(0.0, 0.58, 0.0)],
				["hat", "帽身", Vector3(8.2, 0.82, 10.8), Vector3(0.0, 0.58, 0.0)],
				["hat", "帽身", Vector3(7.8, 0.86, 6.0), Vector3(0.0, 1.38, 0.0)],
				["hat", "帽身", Vector3(6.0, 0.86, 7.8), Vector3(0.0, 1.38, 0.0)],
				["hat", "帽顶", Vector3(4.6, 0.88, 4.6), Vector3(0.0, 2.20, 0.0)],
				["hat", "帽钮", Vector3(2.15, 0.92, 2.15), Vector3(0.0, 2.98, 0.0)],
				["hat", "帽带", Vector3(1.10, 0.65, 1.10), Vector3(0.0, 3.60, 0.0)],
			]
		24: # 迷你金丝小皇冠 (hat_crown): perched tilted mini royal gold crown with 5 crisp points, royal velvet cushion, pearl finial & ruby gem
			return [
				["hat", "帽带", Vector3(4.38, 0.96, 4.38), Vector3(-1.35, 0.52, 0.45), Vector3(-8.0, 8.0, 16.0)],
				["hat", "帽顶", Vector3(3.48, 1.30, 3.48), Vector3(-1.52, 1.08, 0.36), Vector3(-8.0, 8.0, 16.0)],
				["hat", "帽钮", Vector3(1.10, 1.10, 1.10), Vector3(-1.74, 1.88, 0.24), Vector3(-8.0, 8.0, 16.0)],
				# 5 crisp >=1.08-vox gold prongs so outline shader stays razor clean
				["hat", "角饰", Vector3(1.14, 1.62, 1.08), Vector3(-1.70, 1.78, 2.16), Vector3(-14.0, 8.0, 16.0)],
				["hat", "角饰", Vector3(1.12, 1.44, 1.08), Vector3(-3.40, 1.24, 0.72), Vector3(-8.0, 8.0, 24.0)],
				["hat", "角饰", Vector3(1.12, 1.44, 1.08), Vector3(0.36, 2.16, 0.48), Vector3(-8.0, 8.0, 8.0)],
				["hat", "角饰", Vector3(1.10, 1.36, 1.08), Vector3(-2.68, 1.44, -1.26), Vector3(6.0, 8.0, 18.0)],
				["hat", "角饰", Vector3(1.10, 1.36, 1.08), Vector3(-0.34, 1.98, -1.36), Vector3(6.0, 8.0, 12.0)],
				["hat", "饰件", Vector3(1.16, 1.16, 0.74), Vector3(-1.62, 1.10, 2.50), Vector3(-8.0, 8.0, 61.0)],
			]
		25: # 自制织纹便帽 (canvas_cap): rounded 3-tier forward-draped woven newsboy baker-boy cap with top button & short tucked peak
			return [
				["hat", "帽带", Vector3(8.5, 0.58, 7.0), Vector3(0.0, 0.20, 0.04)],
				["hat", "帽带", Vector3(7.0, 0.58, 8.5), Vector3(0.0, 0.20, 0.04)],
				["hat", "帽身", Vector3(9.1, 1.14, 7.4), Vector3(0.0, 0.80, 0.18), Vector3(5.0, 0.0, 0.0)],
				["hat", "帽身", Vector3(7.4, 1.14, 9.0), Vector3(0.0, 0.80, 0.18), Vector3(5.0, 0.0, 0.0)],
				["hat", "帽顶", Vector3(7.3, 0.70, 5.8), Vector3(0.0, 1.50, 0.12), Vector3(4.0, 0.0, 0.0)],
				["hat", "帽顶", Vector3(5.8, 0.70, 7.2), Vector3(0.0, 1.50, 0.12), Vector3(4.0, 0.0, 0.0)],
				["hat", "帽顶", Vector3(5.0, 0.44, 5.0), Vector3(0.0, 1.92, 0.06), Vector3(3.0, 0.0, 0.0)],
				["hat", "帽钮", Vector3(1.42, 0.58, 1.42), Vector3(0.0, 2.26, 0.04)],
				["hat", "帽檐", Vector3(6.2, 0.50, 1.52), Vector3(0.0, 0.06, 4.44), Vector3(12.0, 0.0, 0.0)],
				["hat", "帽檐", Vector3(4.4, 0.44, 0.82), Vector3(0.0, -0.04, 5.10), Vector3(16.0, 0.0, 0.0)],
			]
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
			parts.append(["body", "衣摆", Vector3(3.85, 1.48 * ts, 0.46), Vector3(0, 1.56 * ts, 1.96)])
			for side: String in ["右", "左"]:
				parts.append([side + "臂", side + "袖", Vector3(2.68, 1.96 * arm_s, 2.68), Vector3(0, -0.90 * arm_s, 0)])
				parts.append([side + "手", side + "袖口", Vector3(2.56, 1.56 * arm_s, 2.56), Vector3(0, -0.64 * arm_s, 0)])
		3: # 翻领外套 (coat_post): tailored postal field jacket with spread corduroy collar, hem trim & cuffed sleeves
			parts.append(["body", "衣身", Vector3(5.56, 4.92 * ts, 3.56), Vector3(0, 2.44 * ts, 0)])
			parts.append(["body", "领饰", Vector3(5.82, 0.96, 3.88), Vector3(0, th - 0.62, 0.14)])
			parts.append(["body", "衣摆", Vector3(5.72, 0.76, 3.74), Vector3(0, 0.38, 0.04)])
			for side: String in ["右", "左"]:
				parts.append([side + "臂", side + "袖", Vector3(2.46, 1.96 * arm_s, 2.46), Vector3(0, -0.90 * arm_s, 0)])
				parts.append([side + "手", side + "袖口", Vector3(2.38, 1.44 * arm_s, 2.38), Vector3(0, -0.60 * arm_s, 0)])
		4: # 甜心连衣裙 (dress_sundress): cottagecore linen pinafore jumper dress over cream puff-sleeve blouse
			parts.append(["body", "衣身", Vector3(5.28, 4.84 * ts, 3.32), Vector3(0, 2.42 * ts, 0)])
			parts.append(["body", "领饰", Vector3(5.56, 0.74, 3.60), Vector3(0, th - 0.56, 0.08)])
			var sun_h := clampf(m.leg_h * 0.64 + 0.56, 2.52, 3.40)
			parts.append_array(_flared_skirt("衣摆", sun_h, 0.56, 5.76, 3.82, 15.0, 0.96))
			for side: String in ["右", "左"]:
				parts.append([side + "臂", side + "袖", Vector3(2.74, 1.90 * arm_s, 2.74), Vector3(0, -0.86 * arm_s, 0)])
		5: # 无袖背心 (vest_shirt): preppy academy V-neck knit vest over crisp collared shirt neckline & ribbed hem
			parts.append(["body", "衣身", Vector3(5.26, 4.84 * ts, 3.30), Vector3(0, 2.42 * ts, 0)])
			parts.append(["body", "领饰", Vector3(4.85, 0.78, 3.52), Vector3(0, th - 0.56, 0.12)])
			parts.append(["body", "衣摆", Vector3(5.52, 0.64, 3.54), Vector3(0, 0.34, 0.0)])
		6: # 长袖圆领衫 (top_long_tee): soft oatmeal waffle-knit pullover with layered white undershirt hem & ribbed collar
			parts.append(["body", "衣身", Vector3(5.32, 4.86 * ts, 3.34), Vector3(0, 2.42 * ts, 0)])
			parts.append(["body", "领饰", Vector3(3.65, 0.48, 3.22), Vector3(0, th - 0.24, 0.04)])
			parts.append(["body", "衣摆", Vector3(5.52, 0.66, 3.54), Vector3(0, 0.12, 0.0)])
			for side: String in ["右", "左"]:
				parts.append([side + "臂", side + "袖", Vector3(2.34, uh * 1.02, 2.34), Vector3(0, -uh * 0.48, 0)])
				parts.append([side + "手", side + "袖口", Vector3(2.26, lh * 0.78, 2.26), Vector3(0, -lh * 0.37, 0)])
		7: # 水手学院衫 (top_sailor): crisp academy sailor blouse with wide square back flap, striped collar & 3D knotted ribbon bow
			parts.append(["body", "衣身", Vector3(5.30, 4.84 * ts, 3.32), Vector3(0, 2.42 * ts, 0)])
			parts.append(["body", "领饰", Vector3(5.88, 2.15, 0.68), Vector3(0, th - 1.12, -1.84), Vector3(8, 0, 0)])
			parts.append(["body", "领饰", Vector3(5.84, 0.86, 3.78), Vector3(0, th - 0.68, 0.10)])
			parts.append(["body", "衣摆", Vector3(1.75, 1.48, 0.54), Vector3(0, th - 1.78, 1.84), Vector3(-6, 0, 0)])
			for side: String in ["右", "左"]:
				parts.append([side + "臂", side + "袖", Vector3(2.36, uh * 1.02, 2.36), Vector3(0, -uh * 0.48, 0)])
				parts.append([side + "手", side + "袖口", Vector3(2.28, lh * 0.76, 2.28), Vector3(0, -lh * 0.36, 0)])
		8: # 泡泡袖衬衫 (top_puff_blouse): romantic vintage cream puff-sleeve blouse with lace collar & sculpted chest bow
			parts.append(["body", "衣身", Vector3(5.26, 4.84 * ts, 3.30), Vector3(0, 2.42 * ts, 0)])
			parts.append(["body", "领饰", Vector3(5.74, 0.82, 3.72), Vector3(0, th - 0.62, 0.12)])
			parts.append(["body", "衣摆", Vector3(2.45, 0.98, 0.56), Vector3(0, th - 1.38, 1.84)])
			for side: String in ["右", "左"]:
				parts.append([side + "臂", side + "袖", Vector3(2.96, uh * 1.05, 2.96), Vector3(0, -uh * 0.46, 0)])
				parts.append([side + "手", side + "袖口", Vector3(2.26, lh * 0.74, 2.26), Vector3(0, -lh * 0.35, 0)])
		9: # 宽松风衣 (top_trench): classic belted double-breasted khaki trench coat with broad lapel, shoulder epaulettes & flared coat skirt
			parts.append(["body", "衣身", Vector3(5.68, 4.96 * ts, 3.72), Vector3(0, 2.44 * ts, 0)])
			parts.append(["body", "领饰", Vector3(6.02, 1.18, 4.00), Vector3(0, th - 0.68, 0.16)])
			var coat_drop := clampf(m.leg_h * 0.56, 1.80, 2.65)
			parts.append_array(_flared_skirt("衣摆", coat_drop, 0.54, 6.24, 4.24, 15.0, 0.96))
			for side: String in ["右", "左"]:
				parts.append([side + "臂", side + "袖", Vector3(2.62, uh * 1.02, 2.62), Vector3(0, -uh * 0.48, 0)])
				parts.append([side + "手", side + "袖口", Vector3(2.52, lh * 0.76, 2.52), Vector3(0, -lh * 0.36, 0)])
		10: # 挂脖露肩衫 (top_halter): breezy coastal sky-blue smocked halter top with sculpted neckband & ruffled waist peplum
			parts.append(["body", "衣身", Vector3(5.16, 4.68 * ts, 3.22), Vector3(0, 2.34 * ts, 0)])
			parts.append(["body", "领饰", Vector3(3.38, 0.74, 3.36), Vector3(0, th - 0.52, 0.14)])
			parts.append_array(_flared_skirt("衣摆", 1.24, 0.64, 5.64, 3.68, 18.0, 0.80))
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
		19: # 日常打底 (base_daily): clean oatmeal cotton crewneck tee with ribbed neckline & neat short sleeves
			parts.append(["body", "衣身", Vector3(5.20, 4.80 * ts, 3.26), Vector3(0, 2.40 * ts, 0)])
			parts.append(["body", "领饰", Vector3(3.45, 0.42, 3.06), Vector3(0, th - 0.16, 0.02)])
			for side: String in ["右", "左"]:
				parts.append([side + "臂", side + "袖", Vector3(2.28, 1.88 * arm_s, 2.28), Vector3(0, -0.86 * arm_s, 0)])
		20: # 格纹大衣 (coat_check): mid-length double-breasted tartan coat with notched collar & flared lower hem draping cleanly over skirts/pants
			parts.append(["body", "衣身", Vector3(5.62, 4.94 * ts, 3.64), Vector3(0, 2.44 * ts, 0)])
			parts.append(["body", "领饰", Vector3(5.92, 1.12, 3.96), Vector3(0, th - 0.66, 0.14)])
			var chk_drop := clampf(m.leg_h * 0.46, 1.55, 2.25)
			parts.append_array(_flared_skirt("衣摆", chk_drop, 0.56, 6.22, 4.24, 17.5, 0.96))
			for side: String in ["右", "左"]:
				parts.append([side + "臂", side + "袖", Vector3(2.54, uh * 1.02, 2.54), Vector3(0, -uh * 0.48, 0)])
				parts.append([side + "手", side + "袖口", Vector3(2.46, lh * 0.72, 2.46), Vector3(0, -lh * 0.36, 0)])
		21: # 霜蔷旗袍衫（新中式纯白立领旗袍上衣 + 雾蓝短盖肩袖 + 露上臂分体深灰竖条纹长袖套/露指手套）
			parts.append(["body", "衣身", Vector3(5.24, 4.86 * ts, 3.30), Vector3(0.0, 2.43 * ts, 0.0)])
			parts.append(["body", "领饰", Vector3(3.45, 0.96, 3.42), Vector3(0.0, th - 0.44, 0.10)])
			for side: String in ["右", "左"]:
				# Short periwinkle cap shoulder sleeves leaving bare upper-arm skin cleanly exposed above arm warmers!
				parts.append([side + "臂", side + "袖", Vector3(2.44, uh * 0.42, 2.44), Vector3(0.0, -uh * 0.14, 0.0)])
				# Detached dark charcoal vertically-pinstriped forearm warmers / fingerless cuffs exposing fingertips
				parts.append([side + "手", side + "袖口", Vector3(2.36, lh * 0.78, 2.36), Vector3(0.0, -lh * 0.40, 0.0)])
		22: # 旅人斗篷披肩 (top_poncho): flared 19.5-deg draped poncho on high-res 12x10 衣身 UV + compact central V-point hem tips clearing seated thighs cleanly!
			parts.append(["body", "衣身", Vector3(5.88, 4.78 * ts, 3.86), Vector3(0.0, 2.46 * ts, 0.0)])
			parts.append(["body", "领饰", Vector3(5.84, 1.12, 3.96), Vector3(0.0, th - 0.38, 0.0)])
			var poncho_h := clampf(th * 0.66 + 0.72, 3.60, 4.45)
			var poncho_top := th - 0.90
			var poncho_rad := deg_to_rad(19.5)
			parts.append_array(_flared_skirt("衣身", poncho_h, poncho_top, 6.22, 4.20, 19.5, 0.94))
			# Compact central V-point poncho drop on BOTH front & back tucked neatly at hem (zero seated knee clip!)
			var p_bot_y := poncho_top - poncho_h * 0.92 * cos(poncho_rad)
			var p_bot_z := 4.20 * 0.46 + poncho_h * 0.92 * sin(poncho_rad)
			for sz_p: float in [1.0, -1.0]:
				parts.append(["body", "衣摆", Vector3(2.56, 0.74, 0.78), Vector3(0.0, p_bot_y - 0.16 * cos(poncho_rad), sz_p * (p_bot_z + 0.16 * sin(poncho_rad))), Vector3(-19.5 * sz_p, 0.0, 0.0)])
			for side: String in ["右", "左"]:
				var sx_p := -1.0 if side == "右" else 1.0
				# Wide draped cape-shoulder wings moving cleanly with arms while leaving bare forearms/hands free!
				parts.append([side + "臂", side + "袖", Vector3(3.22, uh * 1.20, 3.46), Vector3(sx_p * 0.18, -uh * 0.48, 0.0), Vector3(0.0, 0.0, -sx_p * 7.0)])
		23: # 工装背带长裤 (dress_overalls, FULL_DRESS_TOPS): short-sleeve tee + protruding 3D front denim bib/pocket + front & back suspender straps + straight cuffed denim legs
			parts.append(["body", "衣身", Vector3(5.22, 4.82 * ts, 3.28), Vector3(0.0, 2.41 * ts, 0.0)])
			# Protruding 3D denim chest bib, front utility pocket, shoulder bridges & full twin back suspender straps!
			parts.append(["body", "领饰", Vector3(4.12, 2.55 * ts, 0.62), Vector3(0.0, 2.15 * ts, 1.66)])
			parts.append(["body", "领饰", Vector3(2.38, 1.18 * ts, 0.44), Vector3(0.0, 2.18 * ts, 1.96)])
			for sx_o: float in [-1.0, 1.0]:
				parts.append(["body", "领饰", Vector3(0.92, 1.88 * ts, 3.66), Vector3(sx_o * 1.48, th - 0.94 * ts, 0.04)])
				parts.append(["body", "领饰", Vector3(0.92, 2.52 * ts, 0.52), Vector3(sx_o * 1.48, th - 2.08 * ts, -1.64)])
			# Pelvis trouser seat & full cuffed denim trouser legs bound to leg bones
			parts.append(["body", "衣摆", Vector3(5.38, 1.32, 3.44), Vector3(0.0, 0.22, 0.0)])
			var ov_leg := maxf(2.78, m.leg_h - 0.26)
			for side: String in ["右", "左"]:
				parts.append([side + "臂", side + "袖", Vector3(2.32, 1.88 * arm_s, 2.32), Vector3(0.0, -0.86 * arm_s, 0.0)])
				parts.append([side + "腿", "衣摆", Vector3(2.46, ov_leg, 2.52), Vector3(0.0, -ov_leg * 0.48, 0.0)])
		24: # 暖绒围巾毛衣 (top_scarf_knit): chunky knit pullover + 2-tier plush wrapped 3D scarf collar + dual asymmetric front tails + back shoulder drape tail
			parts.append(["body", "衣身", Vector3(5.54, 4.92 * ts, 3.58), Vector3(0.0, 2.44 * ts, 0.0)])
			# 2-tier plush 3D wrapped scarf cowl around neck & shoulders
			parts.append(["body", "领饰", Vector3(6.24, 1.14, 4.30), Vector3(0.0, th - 0.68, 0.06)])
			parts.append(["body", "领饰", Vector3(5.32, 0.78, 3.84), Vector3(0.0, th - 0.14, 0.04)])
			# Dual asymmetric front hanging scarf tails + short tossed back-shoulder tail
			parts.append(["body", "衣摆", Vector3(1.86, 3.24 * ts, 0.74), Vector3(1.38, th - 2.48 * ts, 2.02), Vector3(-6.0, 0.0, -6.0)])
			parts.append(["body", "衣摆", Vector3(1.54, 2.12 * ts, 0.66), Vector3(0.42, th - 1.96 * ts, 1.96), Vector3(-5.0, 0.0, 10.0)])
			parts.append(["body", "衣摆", Vector3(1.66, 2.05 * ts, 0.66), Vector3(-1.26, th - 1.84 * ts, -2.00), Vector3(8.0, 0.0, 6.0)])
			for side: String in ["右", "左"]:
				parts.append([side + "臂", side + "袖", Vector3(2.64, uh * 1.04, 2.64), Vector3(0.0, -uh * 0.48, 0.0)])
				parts.append([side + "手", side + "袖口", Vector3(2.54, lh * 0.78, 2.54), Vector3(0.0, -lh * 0.36, 0.0)])
		25: # 敞襟和风羽织 (top_haori): inner cream juban on 领饰 + open 3D indigo haori coat on 12x10 衣身 UV + deep authentic square hanging kimono sleeves!
			parts.append(["body", "领饰", Vector3(5.12, 4.80 * ts, 3.18), Vector3(0.0, 2.40 * ts, 0.0)])
			var haori_h := clampf(4.88 * ts + m.leg_h * 0.38, 5.32, 6.80)
			var haori_y := th - haori_h * 0.5 - 0.12
			for sx_h: float in [-1.0, 1.0]:
				parts.append(["body", "衣身", Vector3(1.94, haori_h, 0.74), Vector3(sx_h * 1.98, haori_y, 1.64), Vector3(-3.5, 0.0, sx_h * 3.0)])
				parts.append(["body", "衣身", Vector3(0.76, haori_h, 3.68), Vector3(sx_h * 2.86, haori_y, -0.05), Vector3(0.0, 0.0, sx_h * 4.5)])
			parts.append(["body", "衣身", Vector3(5.86, haori_h, 0.76), Vector3(0.0, haori_y, -1.78), Vector3(5.0, 0.0, 0.0)])
			# Braided haori-himo front cord tie bridging the open lapels
			parts.append(["body", "衣摆", Vector3(2.28, 0.64, 0.48), Vector3(0.0, th - 2.08 * ts, 1.88)])
			for side: String in ["右", "左"]:
				var sx_s := -1.0 if side == "右" else 1.0
				parts.append([side + "臂", side + "袖", Vector3(2.76, uh * 1.08, 3.38), Vector3(sx_s * 0.14, -uh * 0.48, -0.22)])
				# Deep authentic square hanging kimono 3/4 sleeve panel exposing wrists & hands cleanly!
				parts.append([side + "手", side + "袖口", Vector3(2.68, lh * 0.76, 4.24), Vector3(sx_s * 0.18, -lh * 0.36, -0.64)])
		26: # 工匠围裙衬衫 (top_apron_shirt): crisp white shirt torso (衣身) exposing clean white shoulders & flanks around sculpted 3D olive apron bib (领饰) & lower skirt (衣摆)!
			parts.append(["body", "衣身", Vector3(5.26, 4.84 * ts, 3.30), Vector3(0.0, 2.42 * ts, 0.0)])
			parts.append(["body", "衣身", Vector3(4.36, 0.48, 3.42), Vector3(0.0, th - 0.18, 0.02)])
			# Narrower sculpted 3D olive apron bib (领饰) framed cleanly by crisp white shirt shoulders & sides!
			parts.append(["body", "领饰", Vector3(3.86, 3.64 * ts, 0.56), Vector3(0.0, 1.88 * ts, 1.76)])
			parts.append(["body", "衣摆", Vector3(4.38, 1.66, 0.56), Vector3(0.0, -0.58, 1.96), Vector3(-12.5, 0.0, 0.0)])
			parts.append(["body", "衣摆", Vector3(3.38, 1.14, 0.42), Vector3(0.0, 0.60, 2.06), Vector3(-4.0, 0.0, 0.0)])
			parts.append(["body", "衣摆", Vector3(2.24, 0.96, 0.68), Vector3(0.0, 0.88, -1.84)])
			for side: String in ["右", "左"]:
				parts.append([side + "臂", side + "袖", Vector3(2.36, uh * 1.02, 2.36), Vector3(0.0, -uh * 0.48, 0.0)])
				# Rolled 3/4 cuff ring exposing bare forearms for crafting/cooking!
				parts.append([side + "手", side + "袖口", Vector3(2.44, lh * 0.34, 2.44), Vector3(0.0, -lh * 0.16, 0.0)])
		27: # 短款露腰夹克 (top_cropped_jacket): high-waisted cropped boxy bomber shell (衣身) layered cleanly over crisp fitted white crop tee peek (衣摆)!
			parts.append(["body", "衣身", Vector3(5.72, 3.00 * ts, 3.74), Vector3(0.0, 3.32 * ts, 0.0)])
			parts.append(["body", "领饰", Vector3(4.56, 0.90, 3.64), Vector3(0.0, th - 0.24, 0.04)])
			# Fitted crisp white tucked inner tee peeking unmistakably below the high-cropped bomber hem!
			parts.append(["body", "衣摆", Vector3(5.06, 1.48 * ts, 3.08), Vector3(0.0, 1.14 * ts, 0.0)])
			for side: String in ["右", "左"]:
				parts.append([side + "臂", side + "袖", Vector3(2.76, uh * 1.04, 2.76), Vector3(0.0, -uh * 0.48, 0.0)])
				parts.append([side + "手", side + "袖口", Vector3(2.38, lh * 0.76, 2.38), Vector3(0.0, -lh * 0.36, 0.0)])
		28: # 一字露肩荷叶衫 (top_off_shoulder): lower bardot neckline exposing crisp bare shoulders & collarbone + wide 3D chest ruffle + low-set sleeves!
			parts.append(["body", "衣身", Vector3(5.18, 3.44 * ts, 3.24), Vector3(0.0, 1.72 * ts, 0.0)])
			parts.append(["body", "领饰", Vector3(6.32, 1.18, 4.06), Vector3(0.0, 3.04 * ts, 0.02)])
			parts.append(["body", "衣摆", Vector3(5.36, 0.62, 3.42), Vector3(0.0, 0.24, 0.0)])
			for side: String in ["右", "左"]:
				# Low-set sleeves starting below bare shoulders!
				parts.append([side + "臂", side + "袖", Vector3(2.74, uh * 0.52, 2.74), Vector3(0.0, -uh * 0.78, 0.0)])
				parts.append([side + "手", side + "袖口", Vector3(2.68, lh * 0.78, 2.68), Vector3(0.0, -lh * 0.36, 0.0)])
		29: # 斜肩单袖披衫 (top_asymmetric): true asymmetric silhouette — bare right shoulder/arm, snug diagonal shawl & stepped 2-tier left-hip drape!
			parts.append(["body", "衣身", Vector3(5.24, 4.80 * ts, 3.28), Vector3(0.0, 2.40 * ts, 0.0)])
			# Snug sculpted diagonal one-shoulder shawl sloping from left shoulder (+X) down toward right side (-X)
			parts.append(["body", "领饰", Vector3(5.20, 1.04, 3.54), Vector3(0.24, th - 0.76, 0.04), Vector3(0.0, 0.0, 16.0)])
			# Fluid 2-tier stepped diagonal hem drape cascading over left (+X) hip only!
			parts.append(["body", "衣摆", Vector3(3.26, 1.56, 3.64), Vector3(1.36, -0.06, 0.0), Vector3(0.0, 0.0, 12.0)])
			parts.append(["body", "衣摆", Vector3(1.88, 1.84, 3.52), Vector3(2.14, -0.92, -0.06), Vector3(0.0, 0.0, 14.0)])
			# Left arm ONLY gets a flowing flared sleeve; right arm stays completely bare!
			parts.append(["左臂", "左袖", Vector3(2.62, uh * 1.04, 2.62), Vector3(0.0, -uh * 0.48, 0.0)])
			parts.append(["左手", "左袖口", Vector3(2.98, lh * 0.90, 3.28), Vector3(0.18, -lh * 0.40, -0.14), Vector3(4.0, 0.0, 6.0)])
		30: # 自制织纹短衫 (canvas_tee): boxy handwoven linen drop-shoulder Henley tunic tee with 3D wood-button placket, split stepped hem & relaxed half-sleeves
			parts.append(["body", "衣身", Vector3(5.52, 4.86 * ts, 3.48), Vector3(0.0, 2.43 * ts, 0.0)])
			parts.append(["body", "领饰", Vector3(4.56, 0.62, 3.46), Vector3(0.0, th - 0.24, 0.04)])
			parts.append(["body", "领饰", Vector3(1.18, 1.78 * ts, 0.34), Vector3(0.0, th - 1.15 * ts, 1.74)])
			# Stepped split-vent woven artisan hem border (front & slightly longer rear shirt tail)
			parts.append(["body", "衣摆", Vector3(5.40, 0.78, 0.56), Vector3(0.0, 0.20, 1.56)])
			parts.append(["body", "衣摆", Vector3(5.40, 0.90, 0.56), Vector3(0.0, 0.14, -1.56)])
			for side: String in ["右", "左"]:
				var sx30 := -1.0 if side == "右" else 1.0
				parts.append([side + "臂", side + "袖", Vector3(2.68, uh * 1.16, 2.72), Vector3(sx30 * 0.10, -uh * 0.52, 0.0)])
		31: # 自制织纹卫衣 (canvas_coat): coarse-spun oat-linen duffle toggle-button open-front hooded cardigan with rounded cape-hood, twin patch pockets & wide folded cuffs
			parts.append(["body", "衣身", Vector3(5.68, 4.94 * ts, 3.70), Vector3(0.0, 2.44 * ts, 0.0)])
			parts.append(["body", "领饰", Vector3(6.28, 1.04, 4.24), Vector3(0.0, th - 0.56, -0.06)])
			parts.append(["body", "领饰", Vector3(5.86, 1.98, 1.88), Vector3(0.0, th - 0.78, -2.02), Vector3(-12.0, 0.0, 0.0)])
			# 3D center toggle placket + twin symmetric front patch pockets (distinct from kangaroo pullover hoodie)
			parts.append(["body", "衣摆", Vector3(1.26, 4.10 * ts, 0.36), Vector3(0.0, 2.15 * ts, 1.88)])
			for sx31: float in [-1.0, 1.0]:
				parts.append(["body", "衣摆", Vector3(1.62, 1.56 * ts, 0.44), Vector3(sx31 * 1.72, 1.38 * ts, 1.90)])
			for side: String in ["右", "左"]:
				parts.append([side + "臂", side + "袖", Vector3(2.64, uh * 1.04, 2.64), Vector3(0.0, -uh * 0.48, 0.0)])
				parts.append([side + "手", side + "袖口", Vector3(2.86, lh * 0.76, 2.86), Vector3(0.0, -lh * 0.36, 0.0)])
		32: # 自制织纹连衣裙 (canvas_dress, FULL_DRESS_TOPS): cottage square-neck brocade long dress with 3/4 flared lantern sleeves, waist sash bow & 2-tier 17-deg long skirt
			parts.append(["body", "衣身", Vector3(5.32, 4.86 * ts, 3.36), Vector3(0.0, 2.43 * ts, 0.0)])
			parts.append(["body", "领饰", Vector3(5.20, 0.62, 3.44), Vector3(0.0, th - 0.34, 0.04)])
			parts.append(["body", "领饰", Vector3(5.58, 0.78, 3.58), Vector3(0.0, 1.32 * ts, 0.02)])
			parts.append(["body", "领饰", Vector3(1.62, 0.84, 0.50), Vector3(0.0, 1.24 * ts, 1.88)])
			var up_h32 := clampf(m.leg_h * 0.58 + 0.52, 2.24, 3.04)
			var lo_h32 := clampf(m.leg_h * 0.54 + 0.32, 2.02, 2.78)
			parts.append_array(_flared_skirt("衣摆", up_h32, 0.74, 5.76, 3.78, 17.0, 0.96))
			parts.append_array(_flared_skirt("衣摆", lo_h32, 0.74 - up_h32 * 0.66, 6.24, 4.22, 18.5, 0.96))
			for side: String in ["右", "左"]:
				parts.append([side + "臂", side + "袖", Vector3(2.84, uh * 1.06, 2.84), Vector3(0.0, -uh * 0.46, 0.0)])
				parts.append([side + "手", side + "袖口", Vector3(2.96, lh * 0.56, 2.96), Vector3(0.0, -lh * 0.28, 0.0)])
		33: # 四叶草学院开衫 (coat_clover): soft deep V-neck knit academy cardigan with ribbed V-placket, cinched ribbed waist band & slouchy balloon-into-ribbed cuffs
			parts.append(["body", "衣身", Vector3(5.52, 4.90 * ts, 3.54), Vector3(0.0, 2.45 * ts, 0.0)])
			parts.append(["body", "领饰", Vector3(4.36, 0.56, 3.44), Vector3(0.0, th - 0.22, -0.02)])
			for sx33: float in [-1.0, 1.0]:
				parts.append(["body", "领饰", Vector3(0.92, 2.32 * ts, 0.32), Vector3(sx33 * 1.18, th - 1.30 * ts, 1.78), Vector3(0.0, 0.0, sx33 * 16.0)])
			parts.append(["body", "衣摆", Vector3(5.74, 0.86, 3.74), Vector3(0.0, 0.38, 0.0)])
			for side: String in ["右", "左"]:
				parts.append([side + "臂", side + "袖", Vector3(2.68, uh * 1.04, 2.68), Vector3(0.0, -uh * 0.48, 0.0)])
				parts.append([side + "手", side + "袖口", Vector3(2.96, lh * 0.56, 2.96), Vector3(0.0, -lh * 0.26, 0.0)])
				parts.append([side + "手", side + "袖口", Vector3(2.34, lh * 0.32, 2.34), Vector3(0.0, -lh * 0.68, 0.0)])
		34: # 旅人条纹围巾猎装 (coat_asya): tailored olive safari field coat with 3D striped ring scarf & hanging chest tail, shoulder epaulettes, twin flap pockets & belted mid-length hem
			parts.append(["body", "衣身", Vector3(5.52, 4.92 * ts, 3.54), Vector3(0.0, 2.44 * ts, 0.0)])
			for sx34: float in [-1.0, 1.0]:
				parts.append(["body", "衣身", Vector3(1.26, 0.36, 1.68), Vector3(sx34 * 2.42, th - 0.14, 0.0)])
			# 3D ring-neck striped traveler scarf + front hanging chest tail + tossed back tail
			parts.append(["body", "领饰", Vector3(6.14, 1.06, 4.24), Vector3(0.0, th - 0.52, 0.04)])
			parts.append(["body", "领饰", Vector3(5.26, 0.66, 3.78), Vector3(0.0, th - 0.08, 0.04)])
			parts.append(["body", "领饰", Vector3(1.74, 2.86 * ts, 0.64), Vector3(-1.24, th - 2.18 * ts, 1.98), Vector3(-5.0, 0.0, 8.0)])
			parts.append(["body", "领饰", Vector3(1.52, 1.76 * ts, 0.60), Vector3(1.32, th - 1.66 * ts, -1.94), Vector3(8.0, 0.0, -8.0)])
			# Belted mid-length safari coat hem + twin 3D flap hunting pockets
			var asya_drop := clampf(m.leg_h * 0.44, 1.48, 2.12)
			parts.append_array(_flared_skirt("衣摆", asya_drop, 0.52, 5.96, 3.96, 13.0, 0.94))
			for sx34p: float in [-1.0, 1.0]:
				parts.append(["body", "衣摆", Vector3(1.56, 1.42 * ts, 0.44), Vector3(sx34p * 1.68, 1.24 * ts, 1.88)])
			for side: String in ["右", "左"]:
				parts.append([side + "臂", side + "袖", Vector3(2.50, uh * 1.02, 2.50), Vector3(0.0, -uh * 0.48, 0.0)])
				parts.append([side + "手", side + "袖口", Vector3(2.44, lh * 0.76, 2.44), Vector3(0.0, -lh * 0.36, 0.0)])
		35: # 烟紫围巾格纹风衣 (coat_marina): smoky-plum thick 3D scarf with twin front tails + sculpted storm-cape shoulder yoke + flared plaid trench skirt
			parts.append(["body", "衣身", Vector3(5.60, 4.94 * ts, 3.64), Vector3(0.0, 2.44 * ts, 0.0)])
			# Plush smoky-plum 3D neck scarf + symmetric twin draped front tails
			parts.append(["body", "领饰", Vector3(6.20, 1.12, 4.30), Vector3(0.0, th - 0.50, 0.06)])
			parts.append(["body", "领饰", Vector3(5.36, 0.72, 3.88), Vector3(0.0, th - 0.06, 0.04)])
			parts.append(["body", "领饰", Vector3(1.38, 2.94 * ts, 0.58), Vector3(-1.32, th - 2.22 * ts, 1.98), Vector3(-5.0, 0.0, 3.0)])
			parts.append(["body", "领饰", Vector3(1.38, 2.46 * ts, 0.58), Vector3(1.32, th - 1.98 * ts, 1.98), Vector3(-5.0, 0.0, -3.0)])
			# 3D draped storm-cape shoulder yoke (back + shoulders + front gun-flaps) + flared plaid trench skirt
			parts.append(["body", "衣摆", Vector3(6.48, 1.92 * ts, 0.72), Vector3(0.0, th - 1.38 * ts, -2.02), Vector3(13.0, 0.0, 0.0)])
			for sx35: float in [-1.0, 1.0]:
				parts.append(["body", "衣摆", Vector3(0.82, 1.72 * ts, 4.18), Vector3(sx35 * 3.10, th - 1.30 * ts, -0.04), Vector3(0.0, 0.0, sx35 * 14.0)])
				parts.append(["body", "衣摆", Vector3(2.08, 1.56 * ts, 0.64), Vector3(sx35 * 1.96, th - 1.24 * ts, 1.88), Vector3(-10.0, 0.0, 0.0)])
			var mar_drop := clampf(m.leg_h * 0.60, 1.92, 2.82)
			parts.append_array(_flared_skirt("衣摆", mar_drop, 0.54, 6.22, 4.22, 16.0, 0.96))
			for side: String in ["右", "左"]:
				parts.append([side + "臂", side + "袖", Vector3(2.58, uh * 1.02, 2.58), Vector3(0.0, -uh * 0.48, 0.0)])
				parts.append([side + "手", side + "袖口", Vector3(2.54, lh * 0.76, 2.54), Vector3(0.0, -lh * 0.36, 0.0)])
		36: # 鲸浪水手女仆衫 (dress_whale): breezy short-puff-sleeve white sailor maid blouse with wide square ocean-blue sailor shawl collar, 3D whale-tail chest bow & ruffled waist peplum
			parts.append(["body", "衣身", Vector3(5.26, 4.84 * ts, 3.30), Vector3(0.0, 2.42 * ts, 0.0)])
			parts.append(["body", "领饰", Vector3(6.24, 2.48, 0.72), Vector3(0.0, th - 1.24, -1.88), Vector3(10.0, 0.0, 0.0)])
			parts.append(["body", "领饰", Vector3(6.16, 0.96, 3.92), Vector3(0.0, th - 0.62, 0.08)])
			for sx36: float in [-1.0, 1.0]:
				parts.append(["body", "领饰", Vector3(1.42, 0.98, 0.56), Vector3(sx36 * 0.96, th - 1.56, 1.88), Vector3(-6.0, -sx36 * 10.0, sx36 * 16.0)])
				parts.append(["body", "领饰", Vector3(0.76, 1.62, 0.44), Vector3(sx36 * 0.56, th - 2.38, 1.92), Vector3(-8.0, 0.0, -sx36 * 16.0)])
			parts.append_array(_flared_skirt("衣摆", 1.26, 0.76, 5.74, 3.74, 22.0, 0.86))
			for side: String in ["右", "左"]:
				parts.append([side + "臂", side + "袖", Vector3(2.96, uh * 0.96, 2.96), Vector3(0.0, -uh * 0.44, 0.0)])
	return parts


static func _flared_skirt(part_name: String, height: float, top_y: float, w_front: float, d_side: float, angle_deg: float, thickness: float = 0.95) -> Array:
	var out: Array = []
	var rad := deg_to_rad(angle_deg)
	var drop := height * 0.44
	var mid_y := top_y - drop * cos(rad)
	var flare_out := drop * sin(rad)
	# Expand front/side spans slightly to close diagonal corner gaps cleanly without miter-slicing!
	var w_span := w_front + flare_out * 0.42
	var d_span := d_side + flare_out * 0.42
	for sign_x: float in [-1.0, 1.0]:
		var tilt := Vector3(0.0, 0.0, angle_deg * sign_x)
		var pitch := Vector3(-angle_deg * sign_x, 0.0, 0.0)
		var flared := Vector3((w_front * 0.44 + flare_out) * sign_x, mid_y, 0.0)
		var fore := Vector3(0.0, mid_y, (d_side * 0.46 + flare_out) * sign_x)
		out.append(["body", part_name, Vector3(thickness, height, d_span), flared, tilt])
		out.append(["body", part_name, Vector3(w_span, height, thickness), fore, pitch])
	return out


static func _skirt_panel_fore(part_name: String, width: float, height: float, top_y: float, d_side: float, angle_deg: float, thickness: float, z_extra: float, x_off: float = 0.0, roll_deg: float = 0.0, sign_z: float = 1.0) -> Array:
	# Places an overskirt/apron/sash mathematically outside _flared_skirt at the exact matching pitch so it NEVER clips or gets buried!
	var rad := deg_to_rad(angle_deg)
	var drop := height * 0.44
	var mid_y := top_y - drop * cos(rad)
	var z_pos := (d_side * 0.46 + drop * sin(rad) + z_extra) * sign_z
	return ["body", part_name, Vector3(width, height, thickness), Vector3(x_off, mid_y, z_pos), Vector3(-angle_deg * sign_z, 0.0, roll_deg)]


static func _skirt_panel_side(part_name: String, depth: float, height: float, top_y: float, w_front: float, angle_deg: float, thickness: float, x_extra: float, sign_x: float, z_off: float = 0.0) -> Array:
	var rad := deg_to_rad(angle_deg)
	var drop := height * 0.44
	var mid_y := top_y - drop * cos(rad)
	var x_pos := (w_front * 0.44 + drop * sin(rad) + x_extra) * sign_x
	return ["body", part_name, Vector3(thickness, height, depth), Vector3(x_pos, mid_y, z_off), Vector3(0.0, 0.0, angle_deg * sign_x)]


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
		1: # 休闲短裤 (pants_short): tailored belted denim/linen shorts with rolled cuff legs (belt snug under coats, visible on tees!)
			parts.append(["body", "腰饰", Vector3(5.36, 0.68, 3.40), Vector3(0, 0.46, 0)])
			parts.append(["body", "下摆", Vector3(5.22, 1.18, 3.22), Vector3(0, 0.16, 0)])
			var sh := clampf(leg_h * 0.42, 1.25, 1.85)
			for side: String in ["右", "左"]:
				parts.append([side + "腿", side + "裤脚", Vector3(2.44, sh, 2.50), Vector3(0, -sh * 0.46, 0)])
		2: # 直筒长裤 (pants_long): straight canvas trousers with leather waist belt & cuffed ankles
			parts.append(["body", "腰饰", Vector3(5.36, 0.68, 3.40), Vector3(0, 0.46, 0)])
			parts.append(["body", "下摆", Vector3(5.22, 1.18, 3.22), Vector3(0, 0.16, 0)])
			var lh := maxf(2.78, leg_h - 0.26)
			for side: String in ["右", "左"]:
				parts.append([side + "腿", side + "裤脚", Vector3(2.42, lh, 2.48), Vector3(0, -lh * 0.48, 0)])
		3: # 及膝A字裙 (skirt_midi): belted high-waist A-line midi skirt with front button placket
			var kh := clampf(leg_h * 0.74 + 0.62, 2.75, 3.82)
			parts.append(["body", "腰饰", Vector3(5.38, 0.76, 3.42), Vector3(0, 0.50, 0)])
			parts.append_array(_flared_skirt("下摆", kh, 0.58, 5.56, 3.48, 12.5, 0.96))
		4: # 蓬蓬蛋糕裙 (skirt_cake): 2-tier scalloped lace blush cake skirt with satin waist bow
			var h1 := clampf(leg_h * 0.60 + 0.54, 2.38, 3.16)
			parts.append(["body", "腰饰", Vector3(5.38, 0.74, 3.42), Vector3(0, 0.54, 0)])
			parts.append(["body", "腰饰", Vector3(1.55, 0.88, 0.56), Vector3(0.0, 0.52, 1.86)])
			parts.append_array(_flared_skirt("下摆", h1, 0.58, 5.66, 3.62, 17.5, 0.98))
			parts.append_array(_flared_skirt("外裙", h1 * 0.58, 0.68, 6.00, 3.92, 21.5, 0.88))
		5: # 宽松阔腿裤 (pants_wide): high-waist pleated draped wide-leg linen trousers with leather belt
			parts.append(["body", "腰饰", Vector3(5.38, 0.70, 3.42), Vector3(0, 0.48, 0)])
			parts.append(["body", "下摆", Vector3(5.34, 1.24, 3.32), Vector3(0, 0.18, 0)])
			var wh := maxf(2.88, leg_h - 0.20)
			for side: String in ["右", "左"]:
				parts.append([side + "腿", side + "裤脚", Vector3(2.74, wh, 2.82), Vector3(0, -wh * 0.48, 0)])
		6: # 曳地长裙 (skirt_floor): graceful flowing high-waist sashed maxi skirt with woven border
			var full_h := leg_h + 0.42
			parts.append(["body", "腰饰", Vector3(5.38, 0.78, 3.42), Vector3(0, 0.52, 0)])
			parts.append_array(_flared_skirt("下摆", full_h, 0.62, 5.80, 3.86, 11.0, 1.02))
		7: # 星夜飘带裙（星夜猫娘：淡紫褶皱星纱里裙 + 不对称金边午夜靛蓝外裙前幅/侧尾摆/后摆，精准贴合外层零穿模）
			var sh2 := clampf(leg_h * 0.56 + 0.55, 2.30, 3.05)
			var tail_h := leg_h + 0.12
			parts.append(["body", "腰饰", Vector3(5.45, 0.78, 3.48), Vector3(0, 0.64, 0)])
			parts.append_array(_flared_skirt("下摆", sh2, 0.58, 5.60, 3.65, 18.5, 0.96))
			# Asymmetric indigo front overskirt panels cleanly proud of inner ruffled lavender skirt!
			parts.append(_skirt_panel_fore("外裙", 3.65, sh2 * 0.84, 0.62, 3.65, 18.5, 0.78, 0.34, -0.95, -5.0, 1.0))
			parts.append(_skirt_panel_fore("外裙", 2.05, sh2 * 0.58, 0.64, 3.65, 18.5, 0.74, 0.32, 1.85, 8.0, 1.0))
			parts.append(_skirt_panel_fore("外裙", 5.85, sh2 * 0.90, 0.62, 3.65, 18.5, 0.82, 0.34, 0.0, 0.0, -1.0))
			for sx: float in [-1.0, 1.0]:
				parts.append(_skirt_panel_side("外裙", 2.55, tail_h, 0.56, 5.60, 20.5, 0.88, 0.36, sx, -0.35))
		8: # 宫廷多层裙（暖阳学者：暖杏褶皱里裙 + 巧克力棕橘边对开前外裙 + 两侧及后摆 + 橘色垂坠前腰带，完全不穿模）
			var full_h := leg_h + 0.44
			parts.append(["body", "腰饰", Vector3(5.52, 0.88, 3.52), Vector3(0, 0.68, 0)])
			parts.append_array(_flared_skirt("下摆", full_h, 0.66, 5.95, 4.05, 14.5, 1.02))
			# Twin parted dark-espresso front Victorian overskirt curtains framing the warm pleated ivory underskirt!
			for sx: float in [-1.0, 1.0]:
				parts.append(_skirt_panel_fore("外裙", 2.15, full_h * 0.88, 0.68, 4.05, 14.5, 0.80, 0.36, sx * 2.05, sx * 6.0, 1.0))
				parts.append(_skirt_panel_side("外裙", 4.15, full_h * 0.92, 0.68, 5.95, 14.5, 0.86, 0.34, sx, -0.10))
			parts.append(_skirt_panel_fore("外裙", 6.25, full_h * 0.94, 0.68, 4.05, 14.5, 0.86, 0.36, 0.0, 0.0, -1.0))
			# Hanging warm-amber scholar waist ribbon cleanly outside the front skirt!
			parts.append(_skirt_panel_fore("腰饰", 1.18, full_h * 0.62, 0.66, 4.05, 14.5, 0.62, 0.52, 0.15, 3.0, 1.0))
		9: # 高开叉长裙（白龙圣女：霜银冰蓝褶皱内礼裙 + 冰紫金边垂坠对开前摆/侧裙 + 龙纹冰蓝垂坠前腰带）
			var full_h := leg_h + 0.44
			parts.append(["body", "腰饰", Vector3(5.38, 0.84, 3.42), Vector3(0, 0.62, 0)])
			parts.append_array(_flared_skirt("下摆", full_h, 0.62, 5.75, 3.85, 13.0, 0.98))
			# Asymmetric high-slit celestial frost-lavender overskirt drapes cleanly proud of pleated inner gown!
			parts.append(_skirt_panel_fore("外裙", 2.75, full_h * 0.92, 0.64, 3.85, 13.0, 0.80, 0.34, 1.65, 5.0, 1.0))
			parts.append(_skirt_panel_fore("外裙", 2.25, full_h * 0.56, 0.66, 3.85, 13.0, 0.78, 0.34, -1.85, -8.0, 1.0))
			for sx: float in [-1.0, 1.0]:
				parts.append(_skirt_panel_side("外裙", 4.05, full_h * 0.95, 0.64, 5.75, 13.0, 0.84, 0.32, sx, -0.15))
			parts.append(_skirt_panel_fore("外裙", 6.05, full_h * 0.96, 0.64, 3.85, 13.0, 0.84, 0.34, 0.0, 0.0, -1.0))
			parts.append(_skirt_panel_fore("腰饰", 1.12, full_h * 0.58, 0.64, 3.85, 13.0, 0.58, 0.48, -0.25, -4.0, 1.0))
		10: # 国风百褶裙（星兰广袖：淡藤紫细褶马面里裙 + 皇家星蓝金边对开汉服外裙 + 兰紫玉佩垂带）
			var full_h := leg_h + 0.42
			parts.append(["body", "腰饰", Vector3(5.55, 0.88, 3.55), Vector3(0, 0.66, 0)])
			parts.append_array(_flared_skirt("下摆", full_h, 0.64, 5.80, 3.90, 11.5, 1.00))
			# Twin royal-indigo Hanfu front wrap panels framing the pleated wisteria horse-face center panel!
			for sx: float in [-1.0, 1.0]:
				parts.append(_skirt_panel_fore("外裙", 1.95, full_h * 0.88, 0.66, 3.90, 11.5, 0.78, 0.34, sx * 2.02, sx * 4.0, 1.0))
				parts.append(_skirt_panel_side("外裙", 4.00, full_h * 0.90, 0.66, 5.80, 11.5, 0.84, 0.32, sx, -0.08))
			parts.append(_skirt_panel_fore("外裙", 6.05, full_h * 0.92, 0.66, 3.90, 11.5, 0.84, 0.34, 0.0, 0.0, -1.0))
			parts.append(_skirt_panel_fore("腰饰", 1.05, full_h * 0.56, 0.66, 3.90, 11.5, 0.56, 0.46, 0.0, 0.0, 1.0))
		11: # 双层燕尾裙（夜狼学徒：银白荷叶百褶衬裙 + 墨夜炭黑蓝边双开燕尾前摆/侧裙/后摆 + 靛蓝前垂丝带）
			var full_h := leg_h + 0.44
			parts.append(["body", "腰饰", Vector3(5.52, 0.88, 3.50), Vector3(0, 0.66, 0)])
			parts.append_array(_flared_skirt("下摆", full_h, 0.64, 5.85, 3.92, 13.0, 1.00))
			# Twin dark gothic charcoal-navy front split panels cleanly proud of the pleated ivory petticoat!
			for sx: float in [-1.0, 1.0]:
				parts.append(_skirt_panel_fore("外裙", 2.05, full_h * 0.84, 0.66, 3.92, 13.0, 0.80, 0.34, sx * 2.02, sx * 7.0, 1.0))
				parts.append(_skirt_panel_side("外裙", 4.05, full_h * 0.92, 0.66, 5.85, 13.0, 0.86, 0.34, sx, -0.12))
			parts.append(_skirt_panel_fore("外裙", 6.15, full_h * 0.94, 0.66, 3.92, 13.0, 0.86, 0.34, 0.0, 0.0, -1.0))
			parts.append(_skirt_panel_fore("腰饰", 0.96, full_h * 0.62, 0.66, 3.92, 13.0, 0.58, 0.48, 0.72, 4.0, 1.0))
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
		14: # 束脚工装哈伦裤 (pants_cargo): fuller cargo thighs + chunky protruding outer cargo pockets + snug tapered ankle cuffs
			parts.append(["body", "腰饰", Vector3(5.38, 0.72, 3.44), Vector3(0.0, 0.48, 0.0)])
			parts.append(["body", "下摆", Vector3(5.36, 1.24, 3.36), Vector3(0.0, 0.18, 0.0)])
			var c_full := maxf(2.86, leg_h - 0.22)
			var c_up := c_full * 0.66
			var c_lo := c_full * 0.38
			for side: String in ["右", "左"]:
				var sx_c := -1.0 if side == "右" else 1.0
				parts.append([side + "腿", side + "裤脚", Vector3(2.80, c_up, 2.92), Vector3(sx_c * 0.08, -c_up * 0.48, 0.0)])
				parts.append([side + "腿", "外裙", Vector3(0.76, c_up * 0.58, 1.68), Vector3(sx_c * 1.54, -c_up * 0.54, 0.06)])
				parts.append([side + "腿", side + "裤脚", Vector3(2.26, c_lo, 2.30), Vector3(0.0, -c_up - c_lo * 0.40, 0.0)])
		15: # 微喇喇叭长裤 (pants_flare): fitted thigh clearing boot socks + bold outward-sweeping bell-bottom lower calf!
			parts.append(["body", "腰饰", Vector3(5.36, 0.70, 3.40), Vector3(0.0, 0.46, 0.0)])
			parts.append(["body", "下摆", Vector3(5.22, 1.18, 3.24), Vector3(0.0, 0.16, 0.0)])
			var f_full := maxf(2.86, leg_h - 0.22)
			var f_up := f_full * 0.54
			var f_lo := f_full * 0.50
			for side: String in ["右", "左"]:
				var sx_f := -1.0 if side == "右" else 1.0
				parts.append([side + "腿", side + "裤脚", Vector3(2.42, f_up, 2.48), Vector3(0.0, -f_up * 0.48, 0.0)])
				# Bold outward-sweeping bell flare encloses socks cleanly while giving unmistakable retro flare!
				parts.append([side + "腿", "外裙", Vector3(3.10, f_lo, 3.24), Vector3(sx_f * 0.25, -f_up - f_lo * 0.42, 0.0), Vector3(0.0, 0.0, sx_f * 10.5)])
		16: # 蓬蓬南瓜灯笼短裤 (pants_pumpkin): plump ballooning cinnamon-apricot pumpkin bloomers with ivory scalloped lace cuffs
			parts.append(["body", "腰饰", Vector3(5.42, 0.74, 3.46), Vector3(0.0, 0.50, 0.0)])
			parts.append(["body", "下摆", Vector3(5.74, 1.42, 3.78), Vector3(0.0, 0.12, 0.0)])
			var pk_h := clampf(leg_h * 0.47, 1.42, 2.02)
			for side: String in ["右", "左"]:
				var sx_pk := -1.0 if side == "右" else 1.0
				parts.append([side + "腿", side + "裤脚", Vector3(2.90, pk_h, 3.06), Vector3(sx_pk * 0.12, -pk_h * 0.42, 0.0)])
				parts.append([side + "腿", "外裙", Vector3(2.40, 0.52, 2.46), Vector3(sx_pk * 0.05, -pk_h * 0.90, 0.0)])
		17: # 不对称斜片裙裤 (pants_skort): tailored shorts base + crisp 2-step overlapping wrap overskirt exposing right shorts leg (zero awkward corner!)
			parts.append(["body", "腰饰", Vector3(5.38, 0.74, 3.44), Vector3(0.0, 0.50, 0.0)])
			parts.append(["body", "下摆", Vector3(5.24, 1.22, 3.24), Vector3(0.0, 0.16, 0.0)])
			var sk_sh := clampf(leg_h * 0.46, 1.36, 1.98)
			for side: String in ["右", "左"]:
				parts.append([side + "腿", side + "裤脚", Vector3(2.42, sk_sh, 2.48), Vector3(0.0, -sk_sh * 0.46, 0.0)])
			# Clean 2-step asymmetric wrap overskirt: full left panel + stepped higher front-center overlap flap exposing right shorts!
			var wrap_h := clampf(leg_h * 0.74 + 0.56, 2.68, 3.66)
			parts.append(_skirt_panel_fore("外裙", 2.75, wrap_h, 0.58, 3.66, 15.0, 0.84, 0.34, 1.52, 0.0, 1.0))
			parts.append(_skirt_panel_fore("外裙", 2.45, wrap_h * 0.66, 0.58, 3.66, 15.0, 0.80, 0.38, -0.22, 0.0, 1.0))
			parts.append(_skirt_panel_side("外裙", 4.05, wrap_h * 0.96, 0.58, 5.66, 15.0, 0.86, 0.32, 1.0, -0.06))
			parts.append(_skirt_panel_fore("外裙", 5.88, wrap_h * 0.88, 0.58, 3.66, 15.0, 0.86, 0.32, 0.0, 0.0, -1.0))
		18: # 鱼尾修身长裙 (skirt_mermaid): slim straight fitted upper skirt + dramatic wide outward-flaring lower mermaid flounce
			parts.append(["body", "腰饰", Vector3(5.38, 0.78, 3.42), Vector3(0.0, 0.54, 0.0)])
			var m_up := clampf(leg_h * 0.58 + 0.38, 2.18, 3.05)
			var m_fl := clampf(leg_h * 0.48 + 0.34, 1.88, 2.65)
			parts.append_array(_flared_skirt("下摆", m_up, 0.56, 5.26, 3.32, 3.5, 0.94))
			parts.append_array(_flared_skirt("外裙", m_fl, 0.56 - m_up * 0.80, 5.44, 3.52, 26.5, 0.96))
		19: # 前短后长燕尾裙 (skirt_highlow): knee-short front + seamlessly bridged sweeping side curtains + dramatic trailing back train!
			parts.append(["body", "腰饰", Vector3(5.42, 0.82, 3.46), Vector3(0.0, 0.56, 0.0)])
			var hl_front := clampf(leg_h * 0.46 + 0.36, 1.88, 2.52)
			var hl_side := clampf(leg_h * 0.84 + 0.42, 3.12, 4.32)
			var hl_back := leg_h + 0.68
			# Short front hem + wider forward-bridged sweeping side curtains (closing hip V-gap cleanly) + dramatic trailing back train
			parts.append(_skirt_panel_fore("下摆", 5.66, hl_front, 0.58, 3.64, 15.0, 0.96, 0.0, 0.0, 0.0, 1.0))
			for sx_hl: float in [-1.0, 1.0]:
				parts.append(["body", "外裙", Vector3(0.96, hl_side, 4.24), Vector3(sx_hl * (2.82 + hl_side * 0.14), 0.58 - hl_side * 0.44, -0.22), Vector3(13.0, 0.0, sx_hl * 16.0)])
			parts.append(_skirt_panel_fore("外裙", 6.32, hl_back, 0.60, 3.72, 23.0, 1.00, 0.08, 0.0, 0.0, -1.0))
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
			12: # 双齿日式木屐 (shoes_geta): elevated wooden platform + TWO spaced wooden teeth (clear hollow gap underneath!) + white tabi socks
				var sock_h := clampf(leg_h * 0.42, 1.25, 1.75)
				# Two elevated front/rear wooden geta teeth (ha) leaving unmistakable hollow center arch!
				parts.append([side + "腿", side + "鞋", Vector3(2.26, 0.54, 0.56), Vector3(0.0, -leg_h + 0.24, 0.88)])
				parts.append([side + "腿", side + "鞋", Vector3(2.26, 0.54, 0.56), Vector3(0.0, -leg_h + 0.24, -0.58)])
				# Thick wooden geta deck resting atop the two teeth + front hanao strap block
				parts.append([side + "腿", side + "鞋", Vector3(2.48, 0.42, 2.94), Vector3(0.0, -leg_h + 0.70, 0.16)])
				parts.append([side + "腿", side + "鞋", Vector3(2.38, 0.34, 0.92), Vector3(0.0, -leg_h + 1.02, 0.68)])
				parts.append([side + "腿", side + "袜", Vector3(2.24, sock_h, 2.30), Vector3(0.0, -leg_h + 0.92 + sock_h * 0.46, 0.0)])
			13: # 厚毛领雪地靴 (shoes_snow_boots): chunky rounded suede snow boots + wide plush fur-trimmed collar cuff
				var sh := 1.28
				var cuff_h := 0.94
				parts.append([side + "腿", side + "鞋", Vector3(2.58, sh, 2.96), Vector3(0.0, -leg_h + sh * 0.5 - 0.04, 0.18)])
				parts.append([side + "腿", side + "袜", Vector3(2.86, cuff_h, 2.94), Vector3(0.0, -leg_h + sh + cuff_h * 0.42, 0.04)])
			14: # 毛绒露跟室内拖 (shoes_slippers): open-heel plush house slippers with puffy closed toe vamp & adorable twin plush bear-ear puffs
				parts.append([side + "腿", side + "鞋", Vector3(2.48, 0.34, 2.86), Vector3(0.0, -leg_h + 0.14, 0.14)])
				parts.append([side + "腿", side + "鞋", Vector3(2.60, 0.80, 1.84), Vector3(0.0, -leg_h + 0.55, 0.68)])
				parts.append([side + "腿", side + "袜", Vector3(0.78, 0.68, 0.72), Vector3(-0.74, -leg_h + 0.94, 0.88), Vector3(0.0, 0.0, 12.0)])
				parts.append([side + "腿", side + "袜", Vector3(0.78, 0.68, 0.72), Vector3(0.74, -leg_h + 0.94, 0.88), Vector3(0.0, 0.0, -12.0)])
			15: # 小腿镂空绑带鞋 (shoes_lace_sandals): low delicate sandal base + 3 spaced crisscrossed calf lace straps (skin peeks cleanly between straps!)
				parts.append([side + "腿", side + "鞋", Vector3(2.40, 0.36, 2.82), Vector3(0.0, -leg_h + 0.14, 0.16)])
				parts.append([side + "腿", side + "鞋", Vector3(2.42, 0.36, 0.88), Vector3(0.0, -leg_h + 0.46, 0.72)])
				parts.append([side + "腿", side + "袜", Vector3(2.36, 0.30, 2.38), Vector3(0.0, -leg_h + 0.96, 0.02), Vector3(0.0, 0.0, 9.0)])
				parts.append([side + "腿", side + "袜", Vector3(2.36, 0.30, 2.38), Vector3(0.0, -leg_h + 1.58, 0.02), Vector3(0.0, 0.0, -9.0)])
				parts.append([side + "腿", side + "袜", Vector3(2.36, 0.30, 2.38), Vector3(0.0, -leg_h + 2.20, 0.02), Vector3(0.0, 0.0, 9.0)])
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
		9: # 复古斜挎邮差包 (back_satchel): crossbody front+back leather strap + side-rear hip messenger bag with twin brass-buckled postman flap straps
			# Diagonal crossbody strap over left shoulder (+X) down to right hip (-X) — clearly visible from FRONT & BACK!
			parts.append(["body", "饰结", Vector3(0.84, th * 1.12, 0.44), Vector3(-0.18, th * 0.54, 1.94), Vector3(0.0, 0.0, -34.0)])
			parts.append(["body", "饰结", Vector3(0.84, th * 1.12, 0.44), Vector3(-0.18, th * 0.54, -1.94), Vector3(0.0, 0.0, -34.0)])
			parts.append(["body", "饰结", Vector3(1.12, 0.56, 4.18), Vector3(1.62, th - 0.14, 0.0)])
			# Messenger satchel body seated cleanly at right side-rear hip (zero swing collision with right arm!)
			parts.append(["body", "主体", Vector3(1.88, 2.98, 2.90), Vector3(-2.92, 0.25, -1.68), Vector3(4.0, 24.0, -6.0)])
			parts.append(["body", "副翼", Vector3(2.06, 1.48, 3.08), Vector3(-2.96, 1.06, -1.72), Vector3(4.0, 24.0, -6.0)])
			# Twin vertical brass-buckled postman flap straps on satchel outer face
			parts.append(["body", "饰结", Vector3(0.46, 1.48, 0.46), Vector3(-3.66, 0.76, -1.04), Vector3(4.0, 24.0, -6.0)])
			parts.append(["body", "饰结", Vector3(0.46, 1.48, 0.46), Vector3(-4.18, 0.76, -2.28), Vector3(4.0, 24.0, -6.0)])
		10: # 童话人偶大发条 (back_windup_key): wide antique brass figure-8 doll wind-up key clearing even long wavy hair cleanly with huge open keyholes!
			parts.append(["body", "饰结", Vector3(1.88, 1.88, 0.72), Vector3(0.0, th * 0.54, -1.92)])
			parts.append(["body", "尾身", Vector3(1.22, 1.22, 3.12), Vector3(0.0, th * 0.54, -3.28)])
			# Wide vertical figure-8 key loops clearing long rear hair (all bars >= 1.12 vox thick so outline shader stays gleaming gold!)
			parts.append(["body", "副翼", Vector3(4.92, 1.12, 1.12), Vector3(0.0, th * 0.54, -4.88)])
			for sy_wk: float in [-1.0, 1.0]:
				parts.append(["body", "副翼", Vector3(4.92, 1.14, 1.12), Vector3(0.0, th * 0.54 + sy_wk * 2.94, -4.88)])
				parts.append(["body", "主体", Vector3(1.16, 2.75, 1.12), Vector3(-2.02, th * 0.54 + sy_wk * 1.52, -4.88)])
				parts.append(["body", "主体", Vector3(1.16, 2.75, 1.12), Vector3(2.02, th * 0.54 + sy_wk * 1.52, -4.88)])
		11: # 旅人斜背木吉他 (back_guitar): diagonal acoustic guitar with hourglass spruce body, proud neck/headstock & ivory tuning pegs clearing long wavy hair!
			# Front chest strap matching guitar tilt
			parts.append(["body", "饰结", Vector3(0.76, th * 1.08, 0.42), Vector3(0.12, th * 0.54, 1.92), Vector3(0.0, 0.0, 36.0)])
			# Acoustic hourglass body tilted diagonally across back
			parts.append(["body", "主体", Vector3(4.58, 3.68, 1.46), Vector3(-1.12, th * 0.22, -2.92), Vector3(10.0, 0.0, -42.0)])
			parts.append(["body", "副翼", Vector3(3.48, 2.68, 1.42), Vector3(0.72, th * 0.68, -3.12), Vector3(10.0, 0.0, -42.0)])
			# Protruding rosewood neck, headstock & tuning-peg ear bar sweeping unmistakably past long wavy hair!
			parts.append(["body", "尾身", Vector3(1.22, 5.72, 0.88), Vector3(3.52, th * 1.32, -3.56), Vector3(10.0, 0.0, -42.0)])
			parts.append(["body", "尾尖", Vector3(1.78, 1.76, 0.92), Vector3(6.02, th * 1.92, -3.96), Vector3(10.0, 0.0, -42.0)])
			parts.append(["body", "饰结", Vector3(2.42, 0.64, 0.56), Vector3(6.14, th * 1.96, -3.96), Vector3(10.0, 0.0, -42.0)])
		12: # 圆球毛绒小兔尾 (back_bunny_tail): plump round faceted cottontail puff tucked neatly at lower back waist
			parts.append(["body", "尾身", Vector3(2.72, 2.48, 2.52), Vector3(0.0, 0.58, -2.48)])
			parts.append(["body", "尾尖", Vector3(2.15, 2.92, 2.02), Vector3(0.0, 0.58, -2.52)])
			parts.append(["body", "尾尖", Vector3(3.04, 1.98, 2.02), Vector3(0.0, 0.58, -2.52)])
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
