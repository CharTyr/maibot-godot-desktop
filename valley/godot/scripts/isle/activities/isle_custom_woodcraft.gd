extends RefCounted
class_name IsleCustomWoodcraft
## DIY Workbench 3-Station Tactile 3D Craft Studio Authority:
##   1. "voxel"   (立体木雕台) : 8x8x8 layer+3D voxel sculpting with 3D X-Z-Y greedy chamfer merging,
##                              X-symmetry, glowing lamp cores, wind-swaying foliage puffs & 1-click
##                              functional roles (摆件 / 坐具 / 桌几 / 壁挂).
##   2. "pottery" (陶轮插花窑) : Direct mouse-sculpted 10-ring hollow lathe pottery wheel, 8 ceramic glazes,
##                              curved-tube handles / teapot spout+lid / mushroom lamp dome, and live
##                              bouquet arrangement using real harvested hybrid flowers from pockets.
##   3. "design"  (像素3D立牌) : Extrudes player '我的设计' 16x16/32x32 pixel drawings via 2D greedy
##                              rectangle merging into 3D wooden standees, glowing acrylic lightboxes,
##                              framed wall reliefs, or patchwork cushions.

const IsleSaveScript = preload("res://scripts/isle/core/isle_save.gd")
const IsleUgcValidatorScript = preload("res://scripts/isle/agents/isle_ugc_validator.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleDesignsScript = preload("res://scripts/isle/activities/isle_designs.gd")
const IsleTownHallScript = preload("res://scripts/isle/facilities/isle_town_hall.gd")
const UgcBuilder = preload("res://scripts/ugc_procedural_asset_builder.gd")

const VOX_DIM: int = 8
const POTTERY_RINGS: int = 10

const STATION_MODES: Array[Dictionary] = [
	{"id": "voxel", "label": "木雕", "icon": "cube_plus"},
	{"id": "pottery", "label": "陶轮", "icon": "tea"},
	{"id": "design", "label": "立牌", "icon": "palette"},
]

# 8 Voxel Sculpt Brushes (1..6 solid palette ramps, 7 glowing night-lamp glass, 8 wind-swaying foliage)
const VOXEL_BRUSHES: Array[Dictionary] = [
	{"id": 1, "label": "橡木", "ramp": "wood_oak", "hex": "#C8965E", "slot": "palette", "mat": "wood_normal"},
	{"id": 2, "label": "胡桃", "ramp": "wood_dark", "hex": "#6C4633", "slot": "palette", "mat": "wood_hard"},
	{"id": 3, "label": "奶白", "ramp": "wall_cream", "hex": "#EFE7D6", "slot": "palette", "mat": "clay"},
	{"id": 4, "label": "珊瑚", "ramp": "fabric_coral", "hex": "#DE6C5A", "slot": "palette", "mat": "wood_soft"},
	{"id": 5, "label": "青瓷", "ramp": "fabric_teal", "hex": "#4D9A8E", "slot": "palette", "mat": "clay"},
	{"id": 6, "label": "暖石", "ramp": "stone_warm", "hex": "#BEB09A", "slot": "palette", "mat": "stone"},
	{"id": 7, "label": "暖灯", "ramp": "window_night", "hex": "#FFD47E", "slot": "glass", "mat": "iron_nugget"},
	{"id": 8, "label": "花叶", "ramp": "foliage_meadow", "hex": "#75A958", "slot": "foliage", "mat": "weed_clump"},
]

const VOXEL_ROLES: Array[Dictionary] = [
	{"id": "decor", "label": "摆件"},
	{"id": "seat", "label": "坐具"},
	{"id": "table", "label": "桌几"},
	{"id": "wall", "label": "壁挂"},
]

const VOXEL_PRESETS: Array[Dictionary] = [
	{"id": "chair", "label": "椅胚", "default_name": "手作木雕椅", "role": "seat"},
	{"id": "table", "label": "桌胚", "default_name": "手作木方桌", "role": "table"},
	{"id": "lamp", "label": "灯胚", "default_name": "手作小夜灯", "role": "decor"},
	{"id": "cat", "label": "猫雕", "default_name": "木雕招财猫", "role": "decor"},
]

# Pottery Wheel Glazes, Attachments, Size Tiers & Curve Presets
const POTTERY_GLAZES: Array[Dictionary] = [
	{"id": "wall_sage", "label": "青瓷", "hex": "#9DB69B"},
	{"id": "terracotta_pot", "label": "红陶", "hex": "#C66C49"},
	{"id": "wall_cream", "label": "白瓷", "hex": "#EFE7D6"},
	{"id": "fabric_navy", "label": "钴蓝", "hex": "#3C5378"},
	{"id": "wood_dark", "label": "紫砂", "hex": "#6C4633"},
	{"id": "fabric_coral", "label": "珊瑚", "hex": "#DE6C5A"},
	{"id": "fabric_ochre", "label": "琥珀", "hex": "#D89C4A"},
	{"id": "roof_lavender", "label": "薰衣", "hex": "#9E86BC"},
]

const POTTERY_ATTACHMENTS: Array[Dictionary] = [
	{"id": "plain", "label": "素器"},
	{"id": "ears", "label": "双耳"},
	{"id": "teapot", "label": "茶壶"},
	{"id": "lamp", "label": "蘑菇灯"},
]

const POTTERY_SIZES: Array[Dictionary] = [
	{"id": "low", "label": "矮钵", "height_m": 0.40, "scale_r": 0.85, "place": "surface"},
	{"id": "mid", "label": "中瓶", "height_m": 0.68, "scale_r": 1.00, "place": "surface"},
	{"id": "tall", "label": "高瓶", "height_m": 1.12, "scale_r": 1.24, "place": "floor"},
]

const POTTERY_PRESETS: Array[Dictionary] = [
	{"id": "vase", "label": "梅瓶", "name": "手作青瓷梅瓶", "radii": [0.14, 0.17, 0.23, 0.28, 0.30, 0.27, 0.19, 0.12, 0.11, 0.15]},
	{"id": "jar", "label": "胖罐", "name": "手作圆肚陶罐", "radii": [0.17, 0.24, 0.31, 0.33, 0.32, 0.28, 0.22, 0.18, 0.19, 0.21]},
	{"id": "bowl", "label": "敞钵", "name": "手作敞口花钵", "radii": [0.15, 0.18, 0.22, 0.26, 0.29, 0.32, 0.34, 0.36, 0.37, 0.38]},
	{"id": "gourd", "label": "葫芦", "name": "手作葫芦花器", "radii": [0.15, 0.24, 0.29, 0.24, 0.15, 0.19, 0.23, 0.18, 0.11, 0.13]},
]

# 2D->3D Design Extrusion Forms & Frame Ramps
const DESIGN_FORMS: Array[Dictionary] = [
	{"id": "standee", "label": "木立牌", "place": "floor"},
	{"id": "lightbox", "label": "发光灯", "place": "surface"},
	{"id": "wall_frame", "label": "壁挂画", "place": "wall"},
	{"id": "cushion", "label": "软抱枕", "place": "surface"},
]

const DESIGN_FRAMES: Array[Dictionary] = [
	{"ramp": "wood_oak", "label": "橡木", "hex": "#C8965E", "mat": "wood_normal"},
	{"ramp": "wood_dark", "label": "胡桃", "hex": "#6C4633", "mat": "wood_hard"},
	{"ramp": "wall_cream", "label": "奶白", "hex": "#EFE7D6", "mat": "clay"},
	{"ramp": "iron_dark", "label": "铸铁", "hex": "#464D58", "mat": "iron_nugget"},
	{"ramp": "wall_sage", "label": "鼠尾草", "hex": "#9DB69B", "mat": "wood_soft"},
	{"ramp": "fabric_coral", "label": "珊瑚", "hex": "#DE6C5A", "mat": "wood_soft"},
]

# 1-to-1 mapping from IsleTownHall.FLAG_PALETTE_HEX[0..15] to UGC_RAMP_WHITELIST
const FLAG_IDX_TO_RAMP: Array[String] = [
	"wall_cream",       # 0  #FAF4E6
	"wall_butter",      # 1  #F2DFAB
	"fabric_coral",     # 2  #E5816E
	"roof_berry_red",   # 3  #D26563
	"brass_gold",       # 4  #DFB553
	"foliage_meadow",   # 5  #95B04C
	"fabric_teal",      # 6  #68AEA8
	"wall_sky",         # 7  #9CCEE8
	"roof_slate_blue",  # 8  #5E7EB2
	"roof_lavender",    # 9  #A199B9
	"wall_blush",       # 10 #EED1C6
	"wood_oak",         # 11 #C99862
	"wood_cedar",       # 12 #876652
	"stone_slate",      # 13 #94A0B0
	"wood_dark",        # 14 #583733
	"iron_dark",        # 15 #422A2D
]

const ALLOWED_LIGHT_COLORS: Array[String] = [
	"#FFE4B5", "#FFD59A", "#FFBF78", "#FFC882", "#FFF0D2", "#CFE6F2", "#E8D4F4",
]


static func _home_pkg():
	return load("res://scripts/valley_home_package.gd")


static func place_label_zh(place_mode: String) -> String:
	match place_mode.strip_edges().to_lower():
		"wall": return "壁挂"
		"surface": return "桌面"
		_: return "地面"


static func sanitize_custom_name(raw_name: String, fallback_name: String) -> String:
	var s := raw_name.strip_edges()
	var out := ""
	for i in range(s.length()):
		var ch := s.substr(i, 1)
		var code := s.unicode_at(i)
		if code < 32 or ch in ["\n", "\r", "\t"]:
			continue
		out += ch
		if out.length() >= 16:
			break
	out = out.strip_edges()
	return out if not out.is_empty() else fallback_name.substr(0, 16)


static func get_brush_def(brush_id: int) -> Dictionary:
	for b in VOXEL_BRUSHES:
		if int(b["id"]) == brush_id:
			return b
	return VOXEL_BRUSHES[0]


static func vox_idx(x: int, y: int, z: int) -> int:
	return y * VOX_DIM * VOX_DIM + z * VOX_DIM + x


static func make_empty_voxel_grid() -> PackedByteArray:
	var g := PackedByteArray()
	g.resize(VOX_DIM * VOX_DIM * VOX_DIM)
	g.fill(0)
	return g


static func make_voxel_preset(preset_id: String) -> PackedByteArray:
	var g := make_empty_voxel_grid()
	match preset_id:
		"chair":
			# 4 walnut legs (y: 0..2), warm oak seat (y: 3), coral cushion center, oak slatted backrest (y: 4..6)
			for y in range(3):
				for lx in [1, 6]:
					for lz in [1, 6]:
						g[vox_idx(lx, y, lz)] = 2
			for x in range(1, 7):
				for z in range(1, 7):
					g[vox_idx(x, 3, z)] = 4 if (x >= 2 and x <= 5 and z >= 2 and z <= 5) else 1
			for y in range(4, 7):
				for x in [1, 3, 4, 6]:
					g[vox_idx(x, y, 1)] = 1
			for x in range(1, 7):
				g[vox_idx(x, 6, 1)] = 2
		"table":
			# 4 sturdy corner legs (y: 0..4) + broad 8x6 oak tabletop with cream runner (y: 5)
			for y in range(5):
				for lx in [1, 6]:
					for lz in [1, 6]:
						g[vox_idx(lx, y, lz)] = 2
			for x in range(0, 8):
				for z in range(1, 7):
					g[vox_idx(x, 5, z)] = 3 if (z == 3 or z == 4) else 1
		"lamp":
			# Stone plinth + walnut post + glowing lantern core + peaked teal roof cap
			for x in range(2, 6):
				for z in range(2, 6):
					g[vox_idx(x, 0, z)] = 6
			for y in [1, 2]:
				for x in range(3, 5):
					for z in range(3, 5):
						g[vox_idx(x, y, z)] = 2
			for y in [3, 4]:
				for x in range(2, 6):
					for z in range(2, 6):
						g[vox_idx(x, y, z)] = 7
			for x in range(1, 7):
				for z in range(1, 7):
					g[vox_idx(x, 5, z)] = 5
			for x in range(2, 6):
				for z in range(2, 6):
					g[vox_idx(x, 6, z)] = 5
		"cat":
			# Cream wood chubby lucky cat with coral collar, oak paws, pointed ears & foliage base
			for x in range(2, 6):
				for z in range(2, 6):
					g[vox_idx(x, 0, z)] = 1
			for y in [1, 2]:
				for x in range(2, 6):
					for z in range(2, 6):
						g[vox_idx(x, y, z)] = 3
			for x in range(2, 6):
				for z in range(2, 6):
					g[vox_idx(x, 3, z)] = 4
			for y in [4, 5]:
				for x in range(2, 6):
					for z in range(2, 6):
						g[vox_idx(x, y, z)] = 3
			g[vox_idx(2, 6, 3)] = 2
			g[vox_idx(5, 6, 3)] = 2
			g[vox_idx(1, 2, 5)] = 8
			g[vox_idx(6, 2, 5)] = 8
	return g


static func count_filled_voxels(grid: PackedByteArray) -> int:
	var n := 0
	for i in range(grid.size()):
		if int(grid[i]) > 0:
			n += 1
	return n


# ==============================================================================
# 1. Station 1 Compiler: 3D Greedy-Merged Voxel Chamfer Woodcraft
# ==============================================================================
static func compile_voxel_woodcraft(
	catalog: ValleyCatalog,
	grid: PackedByteArray,
	role_id: String,
	raw_name: String,
	raw_author: String
) -> Dictionary:
	if catalog == null:
		return {"ok": false, "reason": "catalog_missing"}
	if grid.size() != VOX_DIM * VOX_DIM * VOX_DIM or count_filled_voxels(grid) <= 0:
		return {"ok": false, "reason": "voxel_empty"}

	# Measure active voxel bounding box so sculpture auto-centers on origin & grounds at Y = 0!
	var min_ix := VOX_DIM; var max_ix := -1
	var min_iy := VOX_DIM; var max_iy := -1
	var min_iz := VOX_DIM; var max_iz := -1
	var mat_counts: Dictionary = {}
	var lamp_sum := Vector3.ZERO
	var lamp_n := 0

	for y in range(VOX_DIM):
		for z in range(VOX_DIM):
			for x in range(VOX_DIM):
				var b := int(grid[vox_idx(x, y, z)])
				if b <= 0:
					continue
				min_ix = mini(min_ix, x); max_ix = maxi(max_ix, x)
				min_iy = mini(min_iy, y); max_iy = maxi(max_iy, y)
				min_iz = mini(min_iz, z); max_iz = maxi(max_iz, z)
				var bdef := get_brush_def(b)
				var mk := String(bdef.get("mat", "wood_normal"))
				mat_counts[mk] = int(mat_counts.get(mk, 0)) + 1

	var cell_m := 0.16 if role_id == "table" else (0.12 if role_id == "wall" else 0.14)
	var mid_x := float(min_ix + max_ix + 1) * 0.5
	var mid_z := float(min_iz + max_iz + 1) * 0.5
	var is_wall := (role_id == "wall")
	var span_y_cells := float(max_iy - min_iy + 1)

	# 3D X-Z-Y Greedy Box Merging across identical brushes -> smooth bevelled carpenter timbers!
	var visited := PackedByteArray()
	visited.resize(VOX_DIM * VOX_DIM * VOX_DIM)
	visited.fill(0)
	var prims: Array[Dictionary] = []
	var dominant_hex := "#C8965E"
	var best_brush_cnt := -1
	var brush_hist: Dictionary = {}

	for y0 in range(min_iy, max_iy + 1):
		for z0 in range(min_iz, max_iz + 1):
			for x0 in range(min_ix, max_ix + 1):
				var idx0 := vox_idx(x0, y0, z0)
				if int(visited[idx0]) != 0:
					continue
				var b0 := int(grid[idx0])
				if b0 <= 0:
					continue
				brush_hist[b0] = int(brush_hist.get(b0, 0)) + 1
				if int(brush_hist[b0]) > best_brush_cnt:
					best_brush_cnt = int(brush_hist[b0])
					dominant_hex = String(get_brush_def(b0).get("hex", "#C8965E"))

				var x1 := x0
				while x1 + 1 <= max_ix and int(visited[vox_idx(x1 + 1, y0, z0)]) == 0 and int(grid[vox_idx(x1 + 1, y0, z0)]) == b0:
					x1 += 1
				var z1 := z0
				var can_z := true
				while can_z and z1 + 1 <= max_iz:
					for tx in range(x0, x1 + 1):
						if int(visited[vox_idx(tx, y0, z1 + 1)]) != 0 or int(grid[vox_idx(tx, y0, z1 + 1)]) != b0:
							can_z = false
							break
					if can_z:
						z1 += 1
				var y1 := y0
				var can_y := true
				while can_y and y1 + 1 <= max_iy:
					for tz in range(z0, z1 + 1):
						for tx in range(x0, x1 + 1):
							if int(visited[vox_idx(tx, y1 + 1, tz)]) != 0 or int(grid[vox_idx(tx, y1 + 1, tz)]) != b0:
								can_y = false
								break
						if not can_y:
							break
					if can_y:
						y1 += 1

				for ty in range(y0, y1 + 1):
					for tz in range(z0, z1 + 1):
						for tx in range(x0, x1 + 1):
							visited[vox_idx(tx, ty, tz)] = 1

				var sx := float(x1 - x0 + 1) * cell_m
				var sy := float(y1 - y0 + 1) * cell_m
				var sz := float(z1 - z0 + 1) * cell_m
				var cx := (float(x0 + x1 + 1) * 0.5 - mid_x) * cell_m
				var cy := (float(y0 + y1 + 1) * 0.5 - float(min_iy)) * cell_m
				var cz := (float(z0 + z1 + 1) * 0.5 - mid_z) * cell_m
				if is_wall:
					cy = (float(y0 + y1 + 1) * 0.5 - float(min_iy) - span_y_cells * 0.5) * cell_m
					cz = (float(z0 + z1 + 1) * 0.5 - float(min_iz)) * cell_m + 0.02

				var bdef := get_brush_def(b0)
				var rmp := String(bdef["ramp"])
				var slot_s := String(bdef["slot"])
				if b0 == 8:
					prims.append({
						"kind": "foliage_puff",
						"radii": [snappedf(sx * 0.58, 0.005), snappedf(sy * 0.56, 0.005), snappedf(sz * 0.58, 0.005)],
						"pos": [snappedf(cx, 0.005), snappedf(cy, 0.005), snappedf(cz, 0.005)],
						"ramp": rmp,
						"slot": "foliage",
					})
				elif b0 == 7:
					prims.append({
						"kind": "chamfer_box",
						"size": [snappedf(sx, 0.005), snappedf(sy, 0.005), snappedf(sz, 0.005)],
						"pos": [snappedf(cx, 0.005), snappedf(cy, 0.005), snappedf(cz, 0.005)],
						"ramp": rmp,
						"slot": "glass",
						"step_col": 0,
						"bevel": 0.016,
					})
					var vol_l := (x1 - x0 + 1) * (y1 - y0 + 1) * (z1 - z0 + 1)
					lamp_sum += Vector3(cx, cy, cz) * float(vol_l)
					lamp_n += vol_l
				else:
					prims.append({
						"kind": "chamfer_box",
						"size": [snappedf(sx, 0.005), snappedf(sy, 0.005), snappedf(sz, 0.005)],
						"pos": [snappedf(cx, 0.005), snappedf(cy, 0.005), snappedf(cz, 0.005)],
						"ramp": rmp,
						"slot": slot_s,
						"bevel": 0.020,
					})

	var top_y := span_y_cells * cell_m
	var sockets: Array[Dictionary] = []
	var surface_planes: Array[Dictionary] = []
	var lights: Array[Dictionary] = []
	var tags_out: Array[String] = []

	if lamp_n > 0:
		var lc := lamp_sum / float(lamp_n)
		lights.append({
			"mode": "night",
			"color": "#FFD59A",
			"energy": 0.90,
			"range": 4.0,
			"offset": [snappedf(lc.x, 0.01), snappedf(maxf(0.18, lc.y), 0.01), snappedf(lc.z, 0.01)],
		})
		tags_out.append("light")

	if role_id == "seat":
		# Scan exposed upward-facing horizontal terrace voxels (cell filled at y, empty at y+1 & y+2)
		var best_seat_y := clampf(top_y, 0.25, 1.15)
		var best_score := -999.0
		var seat_cx := 0.0
		var seat_cz := 0.0
		for y in range(min_iy, max_iy + 1):
			var exposed_n := 0
			var sx_acc := 0.0
			var sz_acc := 0.0
			for z in range(min_iz, max_iz + 1):
				for x in range(min_ix, max_ix + 1):
					if int(grid[vox_idx(x, y, z)]) <= 0:
						continue
					var above1 := int(grid[vox_idx(x, y + 1, z)]) if y + 1 < VOX_DIM else 0
					var above2 := int(grid[vox_idx(x, y + 2, z)]) if y + 2 < VOX_DIM else 0
					if above1 == 0 and above2 == 0:
						exposed_n += 1
						sx_acc += (float(x) + 0.5 - mid_x) * cell_m
						sz_acc += (float(z) + 0.5 - mid_z) * cell_m
			if exposed_n >= 2:
				var cand_y := float(y - min_iy + 1) * cell_m
				var ergo_bonus := 12.0 - absf(cand_y - 0.52) * 16.0
				var sc := float(exposed_n) + ergo_bonus
				if sc > best_score:
					best_score = sc
					best_seat_y = clampf(cand_y, 0.22, 1.15)
					seat_cx = sx_acc / float(exposed_n)
					seat_cz = sz_acc / float(exposed_n)
		sockets.append({
			"type": "seat",
			"offset": [snappedf(seat_cx, 0.01), snappedf(best_seat_y, 0.01), snappedf(seat_cz, 0.01)],
			"facing_deg": 0.0,
		})
		tags_out.append("seat")

	var is_tbl := (role_id == "table")
	var surface_y := 0.0
	if is_tbl:
		var hx_t := maxf(0.22, float(max_ix - min_ix + 1) * cell_m * 0.46)
		var hz_t := maxf(0.22, float(max_iz - min_iz + 1) * cell_m * 0.46)
		surface_y = clampf(top_y, 0.36, 1.45)
		surface_planes.append({
			"id": "tabletop",
			"y": snappedf(surface_y, 0.005),
			"min_x": snappedf(-hx_t, 0.005),
			"max_x": snappedf(hx_t, 0.005),
			"min_z": snappedf(-hz_t, 0.005),
			"max_z": snappedf(hz_t, 0.005),
		})
		tags_out.append("table")

	var ext_x := float(max_ix - min_ix + 1) * cell_m
	var ext_z := float(max_iz - min_iz + 1) * cell_m
	var place := "wall" if is_wall else ("surface" if (role_id == "decor" and maxf(ext_x, ext_z) <= 0.76 and top_y <= 0.84) else "floor")
	var mount_mode := "wall" if place == "wall" else ("surface" if place == "surface" else "ground")

	# Compute material cost directly from actual voxel counts by material family!
	var cost: Dictionary = {}
	for mk in mat_counts.keys():
		var vcnt := int(mat_counts[mk])
		var units := clampi(int(ceil(float(vcnt) / 14.0)), 1, 8)
		cost[String(mk)] = units
	if cost.is_empty():
		cost["wood_normal"] = 2

	return _finalize_ugc_payload(
		catalog,
		"vox",
		sanitize_custom_name(raw_name, "手作木雕"),
		sanitize_custom_name(raw_author, "麦麦"),
		mount_mode,
		place,
		is_tbl,
		surface_y,
		prims,
		sockets,
		surface_planes,
		lights,
		tags_out,
		dominant_hex,
		cost
	)


# ==============================================================================
# 2. Station 2 Compiler: Tactile Pottery Wheel & Pocket Flower Kiln
# ==============================================================================
static func scan_pocket_flowers(pockets: IslePocketsScript, db: IsleContentDBScript) -> Array[Dictionary]:
	var out: Array[Dictionary] = [{"id": "", "name": "不插花", "ramp": "", "hex": "#D9CEB8"}]
	if pockets == null or db == null:
		return out
	var seen: Dictionary = {}
	for si in range(pockets.slots.size()):
		var sd := pockets.get_slot(si)
		if sd.is_empty():
			continue
		var iid := String(sd.get("id", ""))
		if seen.has(iid):
			continue
		var idef := db.get_item(iid)
		var tags_a: Array = idef.get("tags", []) as Array
		if String(idef.get("category", "")) == "flower" or tags_a.has("flower") or iid == "flower_lily_of_valley":
			seen[iid] = true
			var fcol := String(idef.get("flower_color", ""))
			var hex_s := String(idef.get("color", "#DE6C5A"))
			out.append({
				"id": iid,
				"name": db.get_item_name(iid),
				"ramp": _flower_color_to_ramp(fcol, hex_s),
				"hex": hex_s,
			})
	return out


static func _flower_color_to_ramp(flower_color: String, hex_fallback: String) -> String:
	match flower_color.strip_edges().to_lower():
		"red", "pink": return "fabric_coral"
		"yellow", "gold", "orange": return "fabric_ochre"
		"white", "cream": return "wall_cream"
		"purple": return "roof_lavender"
		"blue": return "wall_sky"
		"black": return "roof_berry_red"
		"green": return "foliage_meadow"
	if "D8" in hex_fallback or "E5" in hex_fallback:
		return "fabric_coral"
	return "foliage_flower"


static func compile_pottery_wheel(
	catalog: ValleyCatalog,
	radii_raw: Array,
	size_id: String,
	glaze_ramp: String,
	attach_id: String,
	flower_item_id: String,
	db: IsleContentDBScript,
	raw_name: String,
	raw_author: String
) -> Dictionary:
	if catalog == null:
		return {"ok": false, "reason": "catalog_missing"}
	var sz_spec := POTTERY_SIZES[1]
	for s in POTTERY_SIZES:
		if String(s["id"]) == size_id:
			sz_spec = s
			break
	var h_m := float(sz_spec["height_m"])
	var sc_r := float(sz_spec["scale_r"])
	var place := String(sz_spec["place"])
	var mount_mode := "surface" if place == "surface" else "ground"
	var glaze := glaze_ramp if IsleUgcValidatorScript.UGC_RAMP_WHITELIST.has(glaze_ramp) else "wall_sage"

	var radii: Array[float] = []
	for i in range(POTTERY_RINGS):
		var rv := float(radii_raw[i]) if i < radii_raw.size() else 0.22
		radii.append(clampf(rv * sc_r, 0.065, 0.46))

	var profile: Array = []
	for i in range(POTTERY_RINGS):
		var ty := float(i) / float(POTTERY_RINGS - 1) * h_m
		profile.append([snappedf(radii[i], 0.005), snappedf(ty, 0.005)])

	var prims: Array[Dictionary] = []
	# Foot ring + hollow lathe ceramic vessel
	prims.append({
		"kind": "limb",
		"r_bot": snappedf(radii[0] * 0.96, 0.005),
		"r_top": snappedf(radii[0] * 1.02, 0.005),
		"p0": [0.0, 0.0, 0.0],
		"p1": [0.0, 0.045, 0.0],
		"ramp": "terracotta_pot" if glaze != "terracotta_pot" else "stone_warm",
		"sides": 12,
	})
	prims.append({
		"kind": "lathe",
		"pos": [0.0, 0.02, 0.0],
		"sides": 12,
		"wall_t": 0.024,
		"profile": profile,
		"ramp": glaze,
	})

	var lights: Array[Dictionary] = []
	var tags_out: Array[String] = []
	var y_mid := h_m * 0.48
	var y_hi := h_m * 0.78
	var r_mid := radii[4]
	var r_hi := radii[7]
	var r_top := radii[9]

	if attach_id == "ears":
		for sgn in [-1.0, 1.0]:
			var ear_out := maxf(r_mid, r_hi) + 0.11 * sc_r
			prims.append({
				"kind": "curved_tube",
				"p0": [snappedf(sgn * (r_mid - 0.01), 0.005), snappedf(y_mid, 0.005), 0.0],
				"p_ctrl": [snappedf(sgn * ear_out, 0.005), snappedf((y_mid + y_hi) * 0.5 + 0.04, 0.005), 0.0],
				"p1": [snappedf(sgn * (r_hi - 0.01), 0.005), snappedf(y_hi, 0.005), 0.0],
				"radius": snappedf(0.026 * sc_r, 0.004),
				"sides": 6,
				"segments": 8,
				"ramp": glaze,
			})
	elif attach_id == "teapot":
		# Ceramic spout on +X, bentwood overhead handle across X, fitted lid + brass finial
		prims.append({
			"kind": "curved_tube",
			"p0": [snappedf(r_mid - 0.02, 0.005), snappedf(y_mid, 0.005), 0.0],
			"p_ctrl": [snappedf(r_mid + 0.15 * sc_r, 0.005), snappedf(y_mid + 0.06, 0.005), 0.0],
			"p1": [snappedf(maxf(r_mid, r_top) + 0.18 * sc_r, 0.005), snappedf(h_m * 0.90, 0.005), 0.0],
			"radius": snappedf(0.032 * sc_r, 0.004),
			"sides": 7,
			"segments": 8,
			"ramp": glaze,
		})
		prims.append({
			"kind": "curved_tube",
			"p0": [snappedf(-r_top * 0.85, 0.005), snappedf(h_m + 0.01, 0.005), 0.0],
			"p_ctrl": [0.0, snappedf(h_m + 0.28 * sc_r, 0.005), 0.0],
			"p1": [snappedf(r_top * 0.85, 0.005), snappedf(h_m + 0.01, 0.005), 0.0],
			"radius": snappedf(0.024 * sc_r, 0.004),
			"sides": 6,
			"segments": 10,
			"ramp": "wood_dark",
		})
		prims.append({
			"kind": "limb",
			"r_bot": snappedf(r_top * 0.94, 0.005),
			"r_top": snappedf(r_top * 0.42, 0.005),
			"p0": [0.0, snappedf(h_m, 0.005), 0.0],
			"p1": [0.0, snappedf(h_m + 0.055, 0.005), 0.0],
			"ramp": glaze,
			"sides": 10,
		})
		prims.append({
			"kind": "limb",
			"r_bot": 0.036,
			"r_top": 0.024,
			"p0": [0.0, snappedf(h_m + 0.05, 0.005), 0.0],
			"p1": [0.0, snappedf(h_m + 0.10, 0.005), 0.0],
			"ramp": "brass_gold",
			"sides": 8,
		})
	elif attach_id == "lamp":
		# Glowing glass bulb neck + domed ceramic mushroom shade + real OmniLight3D!
		var bulb_r := clampf(r_top * 0.78, 0.08, 0.22)
		prims.append({
			"kind": "limb",
			"r_bot": snappedf(bulb_r, 0.005),
			"r_top": snappedf(bulb_r * 1.05, 0.005),
			"p0": [0.0, snappedf(h_m - 0.02, 0.005), 0.0],
			"p1": [0.0, snappedf(h_m + 0.15 * sc_r, 0.005), 0.0],
			"ramp": "window_night",
			"slot": "glass",
			"step_col": 0,
			"sides": 10,
		})
		var cap_r := clampf(maxf(r_top * 1.55, 0.24 * sc_r), 0.20, 0.52)
		prims.append({
			"kind": "lathe",
			"pos": [0.0, snappedf(h_m + 0.11 * sc_r, 0.005), 0.0],
			"sides": 12,
			"profile": [
				[snappedf(cap_r, 0.005), 0.0],
				[snappedf(cap_r * 0.88, 0.005), snappedf(0.08 * sc_r, 0.005)],
				[snappedf(cap_r * 0.48, 0.005), snappedf(0.16 * sc_r, 0.005)],
				[0.02, snappedf(0.20 * sc_r, 0.005)],
			],
			"ramp": glaze,
		})
		lights.append({
			"mode": "night",
			"color": "#FFD59A",
			"energy": 0.88,
			"range": 3.8,
			"offset": [0.0, snappedf(h_m + 0.10 * sc_r, 0.01), 0.0],
		})
		tags_out.append("light")

	var use_flower := (not flower_item_id.is_empty() and attach_id != "lamp" and attach_id != "teapot")
	if use_flower:
		var f_ramp := "fabric_coral"
		if db != null and db.has_item(flower_item_id):
			var fdef := db.get_item(flower_item_id)
			f_ramp = _flower_color_to_ramp(String(fdef.get("flower_color", "")), String(fdef.get("color", "")))
		var stem_spread := clampf(r_top * 0.52, 0.05, 0.18)
		var blossoms := [
			Vector3(-stem_spread, h_m + 0.20 * sc_r, 0.03),
			Vector3(stem_spread * 0.85, h_m + 0.25 * sc_r, -0.04),
			Vector3(0.02, h_m + 0.17 * sc_r, stem_spread * 0.80),
		]
		for bp_pt in blossoms:
			prims.append({
				"kind": "limb",
				"r_bot": 0.018,
				"r_top": 0.016,
				"p0": [0.0, snappedf(h_m * 0.72, 0.005), 0.0],
				"p1": [snappedf(bp_pt.x, 0.005), snappedf(bp_pt.y - 0.03, 0.005), snappedf(bp_pt.z, 0.005)],
				"ramp": "foliage_meadow",
				"sides": 6,
			})
			prims.append({
				"kind": "foliage_puff",
				"radii": [snappedf(0.095 * sc_r, 0.005), snappedf(0.078 * sc_r, 0.005), snappedf(0.095 * sc_r, 0.005)],
				"pos": [snappedf(bp_pt.x, 0.005), snappedf(bp_pt.y, 0.005), snappedf(bp_pt.z, 0.005)],
				"ramp": f_ramp,
				"slot": "foliage",
			})
		prims.append({
			"kind": "foliage_puff",
			"radii": [snappedf(r_top * 0.85 + 0.05, 0.005), 0.055, snappedf(r_top * 0.85 + 0.05, 0.005)],
			"pos": [0.0, snappedf(h_m + 0.05, 0.005), 0.0],
			"ramp": "foliage_meadow",
			"slot": "foliage",
		})
		tags_out.append("plant")

	var cost: Dictionary = {"clay": 2 if size_id == "low" else (3 if size_id == "mid" else 5)}
	if attach_id == "teapot":
		cost["wood_soft"] = 1
	elif attach_id == "lamp":
		cost["iron_nugget"] = 1
	if use_flower:
		cost[flower_item_id] = 1

	var dom_hex := "#9DB69B"
	for g_d in POTTERY_GLAZES:
		if String(g_d["id"]) == glaze:
			dom_hex = String(g_d["hex"])
			break

	return _finalize_ugc_payload(
		catalog,
		"pot",
		sanitize_custom_name(raw_name, "手拉坯陶器"),
		sanitize_custom_name(raw_author, "麦麦"),
		mount_mode,
		place,
		false,
		0.0,
		prims,
		[],
		[],
		lights,
		tags_out,
		dom_hex,
		cost
	)


# ==============================================================================
# 3. Station 3 Compiler: 2D Pixel Art -> 3D Extruded Standee / Lightbox / Frame / Cushion
# ==============================================================================
static func extract_design_16x16(design_slot: Dictionary) -> PackedInt32Array:
	var kind := String(design_slot.get("kind", "s16"))
	var hex_s := String(design_slot.get("px", ""))
	if kind == "p32":
		return IsleDesignsScript.downsample_32_to_16(IsleDesignsScript.hex_to_px_arr(hex_s, 32))
	return IsleDesignsScript.hex_to_px_arr(hex_s, 16)


static func compile_design_extrusion(
	catalog: ValleyCatalog,
	design_slot: Dictionary,
	form_id: String,
	frame_ramp: String,
	cutout_bg: bool,
	raw_name: String,
	raw_author: String
) -> Dictionary:
	if catalog == null:
		return {"ok": false, "reason": "catalog_missing"}
	if design_slot.is_empty():
		return {"ok": false, "reason": "missing_design"}
	var px16 := extract_design_16x16(design_slot)
	if px16.size() < 256:
		return {"ok": false, "reason": "bad_design_pixels"}

	var bg_idx := int(px16[0]) if cutout_bg else -1
	# Guard against completely blank cutout if every single pixel equals px16[0]
	if bg_idx >= 0:
		var non_bg := 0
		for i in range(256):
			if int(px16[i]) != bg_idx:
				non_bg += 1
		if non_bg < 4:
			bg_idx = -1

	# 2D Greedy Rectangle Merging across 16x16 pixel grid (compresses 256 px -> ~25..70 chamfer boxes!)
	var used := PackedByteArray()
	used.resize(256)
	used.fill(0)
	var rects: Array[Dictionary] = []
	var min_px := 16; var max_px := -1
	var min_py := 16; var max_py := -1
	var color_hist: Dictionary = {}

	for py in range(16):
		for px in range(16):
			var idx := py * 16 + px
			if int(used[idx]) != 0:
				continue
			var c := clampi(int(px16[idx]), 0, 15)
			if c == bg_idx:
				used[idx] = 1
				continue
			color_hist[c] = int(color_hist.get(c, 0)) + 1
			var x1 := px
			while x1 + 1 < 16 and int(used[py * 16 + x1 + 1]) == 0 and clampi(int(px16[py * 16 + x1 + 1]), 0, 15) == c:
				x1 += 1
			var y1 := py
			var can_y := true
			while can_y and y1 + 1 < 16:
				for tx in range(px, x1 + 1):
					if int(used[(y1 + 1) * 16 + tx]) != 0 or clampi(int(px16[(y1 + 1) * 16 + tx]), 0, 15) != c:
						can_y = false
						break
				if can_y:
					y1 += 1
			for ty in range(py, y1 + 1):
				for tx in range(px, x1 + 1):
					used[ty * 16 + tx] = 1
			min_px = mini(min_px, px); max_px = maxi(max_px, x1)
			min_py = mini(min_py, py); max_py = maxi(max_py, y1)
			rects.append({"x0": px, "y0": py, "x1": x1, "y1": y1, "c": c})

	if rects.is_empty():
		return {"ok": false, "reason": "empty_design"}

	var fr_ramp := frame_ramp if IsleUgcValidatorScript.UGC_RAMP_WHITELIST.has(frame_ramp) else "wood_oak"
	var fr_mat := "wood_normal"
	for fd in DESIGN_FRAMES:
		if String(fd["ramp"]) == fr_ramp:
			fr_mat = String(fd["mat"])
			break

	var dominant_c := 2
	var best_cn := -1
	for ck in color_hist.keys():
		if int(color_hist[ck]) > best_cn:
			best_cn = int(color_hist[ck])
			dominant_c = int(ck)
	var dom_hex := String(IsleTownHallScript.FLAG_PALETTE_HEX[clampi(dominant_c, 0, 15)])

	var prims: Array[Dictionary] = []
	var lights: Array[Dictionary] = []
	var tags_out: Array[String] = []
	var place := "floor"
	var mount_mode := "ground"
	var cost: Dictionary = {}

	if form_id == "wall_frame":
		place = "wall"
		mount_mode = "wall"
		var u := 0.064
		var art_w := 16.0 * u
		var art_h := 16.0 * u
		# Backing board + 4 chamfered gallery frame bars + extruded 3D relief pixels!
		prims.append({"kind": "chamfer_box", "size": [snappedf(art_w + 0.06, 0.005), snappedf(art_h + 0.06, 0.005), 0.05], "pos": [0.0, 0.0, 0.035], "ramp": "wall_cream", "bevel": 0.008})
		prims.append({"kind": "chamfer_box", "size": [snappedf(art_w + 0.18, 0.005), 0.08, 0.09], "pos": [0.0, snappedf(art_h * 0.5 + 0.05, 0.005), 0.05], "ramp": fr_ramp, "bevel": 0.014})
		prims.append({"kind": "chamfer_box", "size": [snappedf(art_w + 0.18, 0.005), 0.08, 0.09], "pos": [0.0, snappedf(-art_h * 0.5 - 0.05, 0.005), 0.05], "ramp": fr_ramp, "bevel": 0.014})
		prims.append({"kind": "chamfer_box", "size": [0.08, snappedf(art_h + 0.04, 0.005), 0.09], "pos": [snappedf(-art_w * 0.5 - 0.05, 0.005), 0.0, 0.05], "ramp": fr_ramp, "bevel": 0.014})
		prims.append({"kind": "chamfer_box", "size": [0.08, snappedf(art_h + 0.04, 0.005), 0.09], "pos": [snappedf(art_w * 0.5 + 0.05, 0.005), 0.0, 0.05], "ramp": fr_ramp, "bevel": 0.014})
		for r in rects:
			var rw_p := float(int(r["x1"]) - int(r["x0"]) + 1) * u
			var rh_p := float(int(r["y1"]) - int(r["y0"]) + 1) * u
			var rx_p := (float(int(r["x0"]) + int(r["x1"]) + 1) * 0.5 - 8.0) * u
			var ry_p := (8.0 - float(int(r["y0"]) + int(r["y1"]) + 1) * 0.5) * u
			var rmp := FLAG_IDX_TO_RAMP[int(r["c"])]
			prims.append({
				"kind": "chamfer_box",
				"size": [snappedf(rw_p, 0.005), snappedf(rh_p, 0.005), 0.055],
				"pos": [snappedf(rx_p, 0.005), snappedf(ry_p, 0.005), 0.075],
				"ramp": rmp,
				"bevel": 0.008,
			})
		cost = {fr_mat: 2, "clay": 1}

	elif form_id == "cushion":
		place = "surface"
		mount_mode = "surface"
		var u_c := 0.042
		var cw := 16.0 * u_c
		prims.append({"kind": "chamfer_box", "size": [snappedf(cw + 0.08, 0.005), 0.14, snappedf(cw + 0.08, 0.005)], "pos": [0.0, 0.07, 0.0], "ramp": fr_ramp, "bevel": 0.042})
		for r in rects:
			var rw_c := float(int(r["x1"]) - int(r["x0"]) + 1) * u_c
			var rz_c := float(int(r["y1"]) - int(r["y0"]) + 1) * u_c
			var rx_c := (float(int(r["x0"]) + int(r["x1"]) + 1) * 0.5 - 8.0) * u_c
			var pz_c := (float(int(r["y0"]) + int(r["y1"]) + 1) * 0.5 - 8.0) * u_c
			var rmp_c := FLAG_IDX_TO_RAMP[int(r["c"])]
			prims.append({
				"kind": "chamfer_box",
				"size": [snappedf(rw_c, 0.005), 0.048, snappedf(rz_c, 0.005)],
				"pos": [snappedf(rx_c, 0.005), 0.145, snappedf(pz_c, 0.005)],
				"ramp": rmp_c,
				"bevel": 0.010,
			})
		cost = {"weed_clump": 3, "wood_soft": 1}

	elif form_id == "lightbox":
		place = "surface"
		mount_mode = "surface"
		var u_l := 0.046
		var mid_x_l := float(min_px + max_px + 1) * 0.5
		var span_w_l := maxf(0.36, float(max_px - min_px + 1) * u_l)
		var base_h := 0.075
		prims.append({"kind": "chamfer_box", "size": [snappedf(span_w_l + 0.12, 0.005), base_h, 0.22], "pos": [0.0, base_h * 0.5, 0.0], "ramp": fr_ramp, "bevel": 0.014})
		for r in rects:
			var rw_l := float(int(r["x1"]) - int(r["x0"]) + 1) * u_l
			var rh_l := float(int(r["y1"]) - int(r["y0"]) + 1) * u_l
			var rx_l := (float(int(r["x0"]) + int(r["x1"]) + 1) * 0.5 - mid_x_l) * u_l
			var ry_l := base_h + (float(max_py + 1) - float(int(r["y0"]) + int(r["y1"]) + 1) * 0.5) * u_l
			var rmp_l := FLAG_IDX_TO_RAMP[int(r["c"])]
			prims.append({
				"kind": "chamfer_box",
				"size": [snappedf(rw_l, 0.005), snappedf(rh_l, 0.005), 0.072],
				"pos": [snappedf(rx_l, 0.005), snappedf(ry_l, 0.005), 0.0],
				"ramp": rmp_l,
				"slot": "glass",
				"step_col": 0,
				"bevel": 0.010,
			})
		var l_col := "#FFD59A"
		if dominant_c in [6, 7, 8]:
			l_col = "#CFE6F2"
		elif dominant_c in [9, 10]:
			l_col = "#E8D4F4"
		lights.append({
			"mode": "night",
			"color": l_col,
			"energy": 0.92,
			"range": 3.6,
			"offset": [0.0, snappedf(base_h + float(max_py - min_py + 1) * u_l * 0.5, 0.01), 0.08],
		})
		tags_out.append("light")
		cost = {"iron_nugget": 2, fr_mat: 1}

	else:
		# Default "standee": Crisp 3D wooden cutout standee on slotted timber plinth + rear gussets!
		place = "floor"
		mount_mode = "ground"
		var u_s := 0.076
		var mid_x_s := float(min_px + max_px + 1) * 0.5
		var span_w_s := maxf(0.48, float(max_px - min_px + 1) * u_s)
		var plinth_h := 0.085
		prims.append({"kind": "chamfer_box", "size": [snappedf(span_w_s + 0.16, 0.005), plinth_h, 0.36], "pos": [0.0, plinth_h * 0.5, 0.0], "ramp": fr_ramp, "bevel": 0.018})
		for sgn_g in [-1.0, 1.0]:
			var gx := clampf(sgn_g * span_w_s * 0.32, -0.46, 0.46)
			prims.append({"kind": "wedge", "size": [0.08, 0.24, 0.14], "pos": [snappedf(gx, 0.005), plinth_h + 0.11, -0.10], "slope_dir": "-z", "top_ratio": 0.15, "ramp": fr_ramp})
		for r in rects:
			var rw_s := float(int(r["x1"]) - int(r["x0"]) + 1) * u_s
			var rh_s := float(int(r["y1"]) - int(r["y0"]) + 1) * u_s
			var rx_s := (float(int(r["x0"]) + int(r["x1"]) + 1) * 0.5 - mid_x_s) * u_s
			var ry_s := plinth_h + (float(max_py + 1) - float(int(r["y0"]) + int(r["y1"]) + 1) * 0.5) * u_s
			var rmp_s := FLAG_IDX_TO_RAMP[int(r["c"])]
			prims.append({
				"kind": "chamfer_box",
				"size": [snappedf(rw_s, 0.005), snappedf(rh_s, 0.005), 0.10],
				"pos": [snappedf(rx_s, 0.005), snappedf(ry_s, 0.005), 0.0],
				"ramp": rmp_s,
				"bevel": 0.012,
			})
		cost = {fr_mat: 3, "wood_soft": 1}

	var fallback_nm := "%s立牌" % String(design_slot.get("name", "像素"))
	return _finalize_ugc_payload(
		catalog,
		"des",
		sanitize_custom_name(raw_name, fallback_nm),
		sanitize_custom_name(raw_author, "麦麦"),
		mount_mode,
		place,
		false,
		0.0,
		prims,
		[],
		[],
		lights,
		tags_out,
		dom_hex,
		cost
	)


# ==============================================================================
# Shared Finalizer & Craft Pre-flight Validator
# ==============================================================================
static func compute_half_cell_footprint(aabb_dict: Dictionary, place: String) -> Array[int]:
	var sz_a: Array = aabb_dict.get("size", [1.0, 1.0, 1.0]) as Array
	var sx := float(sz_a[0]) if sz_a.size() >= 1 else 1.0
	var sz := float(sz_a[2]) if sz_a.size() >= 3 else 1.0
	var w2 := clampi(int(ceil(maxf(sx - 0.10, 0.45) / 0.5)), 1, 10)
	var d2 := clampi(int(ceil(maxf(sz - 0.10, 0.45) / 0.5)), 1, 10)
	if place == "wall":
		d2 = clampi(d2, 1, 2)
	elif place == "surface":
		w2 = clampi(w2, 1, 4)
		d2 = clampi(d2, 1, 4)
	return [w2, d2]


static func _finalize_ugc_payload(
	catalog: ValleyCatalog,
	kind_prefix: String,
	disp_name: String,
	author_name: String,
	mount_mode: String,
	place: String,
	is_tbl: bool,
	surface_y: float,
	prims: Array,
	sockets: Array,
	surface_planes: Array,
	lights: Array,
	tags_out: Array[String],
	dom_hex: String,
	cost: Dictionary
) -> Dictionary:
	var bp := {
		"name": disp_name,
		"label": disp_name,
		"category": "ugc_procedural",
		"archetype": "ugc_primitive_assembly",
		"source": "ugc_procedural",
		"mount": mount_mode,
		"rotatable": (place != "wall"),
		"glass_mode": "warm",
		"pixel_guard": true,
		"default_seed": 101,
		"primitives": prims.duplicate(true),
		"sockets": sockets.duplicate(true),
		"declarative_sockets": sockets.duplicate(true),
		"surface_planes": surface_planes.duplicate(true),
		"lights": lights.duplicate(true),
		"declarative_lights": lights.duplicate(true),
		"is_surface_host": is_tbl,
		"variants": {"default": {}},
	}

	var pkg: Dictionary = UgcBuilder.build_ugc_package(catalog, bp, 101, {})
	var aabb_d: Dictionary = pkg.get("aabb", {}) as Dictionary
	var fp_arr := compute_half_cell_footprint(aabb_d, place)

	var hash_input := {
		"kind": kind_prefix,
		"name": disp_name,
		"author": author_name,
		"mount": mount_mode,
		"place": place,
		"fp": fp_arr,
		"tags": tags_out,
		"prims": prims,
		"sockets": sockets,
		"surfaces": surface_planes,
		"lights": lights,
	}
	var id_hash := IsleSaveScript.canonical_checksum(hash_input)
	var item_id := "ugc_%s_%s" % [kind_prefix, id_hash.substr(0, 10)]
	bp["id"] = item_id
	var clean_bp: Dictionary = _home_pkg()._sanitize_blueprint_dict(bp, catalog)
	clean_bp["id"] = item_id
	clean_bp["name"] = disp_name
	clean_bp["label"] = disp_name
	clean_bp["place"] = place
	clean_bp["fp"] = fp_arr.duplicate()
	clean_bp["tags"] = tags_out.duplicate()
	clean_bp["is_surface_host"] = is_tbl
	clean_bp["sockets"] = sockets.duplicate(true)
	clean_bp["declarative_sockets"] = sockets.duplicate(true)
	clean_bp["surface_planes"] = surface_planes.duplicate(true)
	clean_bp["lights"] = lights.duplicate(true)
	clean_bp["declarative_lights"] = lights.duplicate(true)
	clean_bp["author_name"] = author_name
	if surface_y > 0.15:
		clean_bp["surface_y"] = snappedf(surface_y, 0.01)
	var bp_hash := IsleSaveScript.canonical_checksum(clean_bp)

	return {
		"ok": true,
		"item_id": item_id,
		"bp_hash": bp_hash,
		"name": disp_name,
		"author_name": author_name,
		"place": place,
		"fp": fp_arr,
		"tags": tags_out,
		"surface_y": surface_y,
		"color": dom_hex,
		"bp": clean_bp,
		"aabb": aabb_d,
		"cost": cost,
	}


static func can_craft_custom(
	payload: Dictionary,
	pockets: IslePocketsScript,
	ugc_registry: Variant,
	at_workbench: bool,
	station_mode: String
) -> Dictionary:
	if not bool(payload.get("ok", false)):
		var r0 := String(payload.get("reason", "invalid_payload"))
		return {"ok": false, "reason": r0}
	if not at_workbench or station_mode == "stove":
		return {"ok": false, "reason": "wrong_station"}
	if pockets == null:
		return {"ok": false, "reason": "missing_pockets"}
	var cost: Dictionary = payload.get("cost", {}) as Dictionary
	for mat_id in cost.keys():
		if pockets.count_item(String(mat_id)) < int(cost[mat_id]):
			return {"ok": false, "reason": "missing_materials"}
	if ugc_registry != null:
		var defs_d: Dictionary = ugc_registry.get("defs") as Dictionary
		var iid := String(payload.get("item_id", ""))
		if not defs_d.has(iid) and defs_d.size() >= 256:
			return {"ok": false, "reason": "island_ugc_cap_reached"}
	if not pockets.can_replace_items(cost, [{"id": "furn_wooden_chair", "qty": 1}]):
		return {"ok": false, "reason": "pocket_full"}
	return {"ok": true}
