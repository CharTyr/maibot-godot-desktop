extends RefCounted
class_name ValleyIslandLayouts
## Mai Valley Stage 5B · 4 Original Wild Island Layouts & Tent Site Validator
## Builds undeveloped starter outdoor islands (18x16, no cottage, no garden, calm Clover stand)
## and provides pixel minimap descriptors + strict tent footprint validation.

const TERRAIN_COLS: int = 18
const TERRAIN_ROWS: int = 16
const CELL_SIZE_M: float = 2.0
const LAYER_HEIGHT_M: float = 1.32
const ORIGIN_X: float = -18.0
const ORIGIN_Z: float = -14.0

const LAYOUT_ORDER: Array[String] = [
	"meadow_pond",
	"east_cove",
	"twin_bank",
	"forest_lake",
]

const LAYOUT_META: Dictionary = {
	"meadow_pond": {
		"id": "meadow_pond",
		"name_zh": "溪谷水池",
		"tagline_zh": "西侧柔波溪池，南岸宽阔草坪",
	},
	"east_cove": {
		"id": "east_cove",
		"name_zh": "东湾花丘",
		"tagline_zh": "东岸弯月浅湾，北坡花丘环抱",
	},
	"twin_bank": {
		"id": "twin_bank",
		"name_zh": "双岸清溪",
		"tagline_zh": "穿岛清溪分流，中庭平地向阳",
	},
	"forest_lake": {
		"id": "forest_lake",
		"name_zh": "林间静湖",
		"tagline_zh": "南麓静湖映树，林荫开阔营地",
	},
}


static func _cell_world_center(cx: int, cz: int, h_lv: int) -> Array[float]:
	var wx: float = ORIGIN_X + (float(cx) + 0.5) * CELL_SIZE_M
	var wz: float = ORIGIN_Z + (float(cz) + 0.5) * CELL_SIZE_M
	var wy: float = float(maxi(1, h_lv) - 1) * LAYER_HEIGHT_M
	return [snappedf(wx, 0.05), snappedf(wy, 0.01), snappedf(wz, 0.05)]


static func _build_grid_spec(layout_id: String) -> Dictionary:
	var heights: Array[int] = []
	var waters: Array[int] = []
	var surfaces: Array[int] = []
	var chamfers: Array[int] = []
	heights.resize(TERRAIN_COLS * TERRAIN_ROWS)
	waters.resize(TERRAIN_COLS * TERRAIN_ROWS)
	surfaces.resize(TERRAIN_COLS * TERRAIN_ROWS)
	chamfers.resize(TERRAIN_COLS * TERRAIN_ROWS)
	for i in range(heights.size()):
		heights[i] = 1
		waters[i] = -1
		surfaces[i] = 0
		chamfers[i] = -1

	var ramps: Array[Dictionary] = []
	var clean_id: String = layout_id if LAYOUT_META.has(layout_id) else "meadow_pond"

	for cz in range(TERRAIN_ROWS):
		for cx in range(TERRAIN_COLS):
			var idx: int = cz * TERRAIN_COLS + cx
			var h: int = 1
			var w: int = -1
			match clean_id:
				"meadow_pond":
					if cz <= 2:
						h = 3 if (cx <= 5 or cx >= 14) else 2
					elif cz == 3 and (cx <= 3 or cx >= 13):
						h = 2
					if cx >= 2 and cx <= 5 and cz >= 8 and cz <= 12:
						if not (cx == 2 and cz == 12) and not (cx == 5 and cz == 8):
							w = 1
					elif cx >= 1 and cx <= 3 and cz >= 6 and cz <= 8:
						if not (cx == 1 and cz == 6):
							w = 1
				"east_cove":
					if cz <= 2:
						h = 3 if (cz <= 1 and cx <= 6) else 2
					elif cz == 3 and cx <= 4:
						h = 2
					if cx >= 12 and cx <= 16 and cz >= 7 and cz <= 12:
						if not (cx == 16 and cz == 7) and not (cx == 12 and cz == 12):
							w = 1
				"twin_bank":
					if cz <= 2:
						h = 3 if cx <= 3 else 2
					elif cz == 3 and cx <= 3:
						h = 2
					# Stream curving along east/south cells while keeping central meadow dry
					if (cx == 13 and cz >= 4 and cz <= 11) or (cx >= 10 and cx <= 13 and cz >= 11 and cz <= 13):
						w = 1
					elif cx == 14 and cz >= 5 and cz <= 9:
						w = 1
				"forest_lake":
					if cz <= 2:
						h = 3 if (cx <= 4 or cx >= 13) else 2
					elif cz == 3 and (cx <= 2 or cx >= 15):
						h = 2
					if cx >= 5 and cx <= 9 and cz >= 10 and cz <= 13:
						if not (cx == 5 and cz == 10) and not (cx == 5 and cz == 13):
							w = 1
					elif cx >= 10 and cx <= 11 and cz >= 11 and cz <= 12:
						w = 1
			heights[idx] = h
			waters[idx] = w
			if w > 0:
				heights[idx] = 1

	match clean_id:
		"meadow_pond":
			ramps.append({"cx": 10, "cz": 3, "dir": "north", "style": "stone"})
			ramps.append({"cx": 4, "cz": 3, "dir": "north", "style": "stone"})
		"east_cove":
			ramps.append({"cx": 13, "cz": 3, "dir": "north", "style": "stone"})
			ramps.append({"cx": 4, "cz": 4, "dir": "north", "style": "stone"})
		"twin_bank":
			ramps.append({"cx": 7, "cz": 3, "dir": "north", "style": "stone"})
			ramps.append({"cx": 2, "cz": 4, "dir": "north", "style": "stone"})
		"forest_lake":
			ramps.append({"cx": 9, "cz": 3, "dir": "north", "style": "stone"})
			ramps.append({"cx": 4, "cz": 3, "dir": "north", "style": "stone"})

	return {
		"cols": TERRAIN_COLS,
		"rows": TERRAIN_ROWS,
		"cell_size_m": CELL_SIZE_M,
		"layer_height_m": LAYER_HEIGHT_M,
		"origin": [ORIGIN_X, ORIGIN_Z],
		"heights": heights,
		"waters": waters,
		"surfaces": surfaces,
		"chamfers": chamfers,
		"ramps": ramps,
	}


static func _layout_props(layout_id: String) -> Dictionary:
	var clean_id: String = layout_id if LAYOUT_META.has(layout_id) else "meadow_pond"
	match clean_id:
		"east_cove":
			return {
				"stall_pos": [3.2, 0.0, 0.6],
				"lantern_pos": [0.8, 0.0, 2.2],
				"clover_pos": [1.6, 0.0, 2.6],
				"cam_target": [-0.4, 1.45, 1.2],
				"apple_trees": [
					[-12.4, 0.0, 1.6],
					[-4.4, 0.0, 4.8],
					[5.4, 0.0, -3.2],
				],
				"trees": [
					{"id": "tree_pine_lowpoly", "pos": [-11.5, 2.64, -10.4], "rot_y": 14.0},
					{"id": "tree_birch_lowpoly", "pos": [-3.0, 1.32, -8.8], "rot_y": -18.0},
					{"id": "tree_oak_lowpoly", "pos": [11.2, 1.32, -9.2], "rot_y": 22.0},
					{"id": "tree_birch_lowpoly", "pos": [-11.2, 0.0, 4.8], "rot_y": 8.0},
				],
				"boulders": [
					{"pos": [6.8, 0.0, 5.2], "rot_y": 24.0},
					{"pos": [1.8, 1.32, -8.6], "rot_y": -12.0},
				],
				"reeds": [
					{"pos": [6.2, 0.0, 6.4], "rot_y": 12.0},
					{"pos": [8.4, 0.0, 8.2], "rot_y": -20.0},
				],
				"flowers": [
					{"pos": [-1.8, 0.0, -3.4], "variant": "lavender_field"},
					{"pos": [2.2, 0.0, 5.8], "variant": "default"},
					{"pos": [4.4, 1.32, -7.2], "variant": "coral_poppies"},
				],
			}
		"twin_bank":
			return {
				"stall_pos": [4.6, 0.0, -0.8],
				"lantern_pos": [1.8, 0.0, 0.8],
				"clover_pos": [2.7, 0.0, 1.6],
				"cam_target": [-0.2, 1.45, 1.0],
				"apple_trees": [
					[-9.4, 0.0, 0.4],
					[-5.4, 0.0, 5.6],
					[-0.8, 0.0, 7.2],
				],
				"trees": [
					{"id": "tree_pine_lowpoly", "pos": [-12.0, 2.64, -10.2], "rot_y": -8.0},
					{"id": "tree_oak_lowpoly", "pos": [-2.2, 1.32, -9.6], "rot_y": 16.0},
					{"id": "tree_birch_lowpoly", "pos": [10.4, 1.32, -9.2], "rot_y": -14.0},
					{"id": "tree_birch_lowpoly", "pos": [-15.2, 0.0, 2.2], "rot_y": 26.0},
				],
				"boulders": [
					{"pos": [6.2, 0.0, 4.2], "rot_y": -16.0},
					{"pos": [-5.4, 1.32, -9.2], "rot_y": 18.0},
				],
				"reeds": [
					{"pos": [7.2, 0.0, 2.4], "rot_y": 8.0},
					{"pos": [6.6, 0.0, 6.2], "rot_y": -14.0},
				],
				"flowers": [
					{"pos": [-2.6, 0.0, -4.6], "variant": "default"},
					{"pos": [-0.8, 0.0, 5.4], "variant": "lavender_field"},
				],
			}
		"forest_lake":
			return {
				"stall_pos": [5.2, 0.0, -0.8],
				"lantern_pos": [2.6, 0.0, 0.8],
				"clover_pos": [3.4, 0.0, 1.6],
				"cam_target": [-0.4, 1.45, 0.8],
				"apple_trees": [
					[-9.2, 0.0, 0.8],
					[-6.8, 0.0, -4.4],
					[9.8, 0.0, 2.6],
				],
				"trees": [
					{"id": "tree_pine_lowpoly", "pos": [-11.8, 2.64, -10.4], "rot_y": 10.0},
					{"id": "tree_birch_lowpoly", "pos": [-3.6, 1.32, -9.8], "rot_y": -20.0},
					{"id": "tree_pine_lowpoly", "pos": [11.0, 2.64, -10.0], "rot_y": 12.0},
					{"id": "tree_oak_lowpoly", "pos": [11.4, 0.0, 5.6], "rot_y": -16.0},
				],
				"boulders": [
					{"pos": [-8.8, 0.0, 5.8], "rot_y": 20.0},
					{"pos": [3.2, 1.32, -9.6], "rot_y": -12.0},
				],
				"reeds": [
					{"pos": [-7.4, 0.0, 7.6], "rot_y": 14.0},
					{"pos": [4.4, 0.0, 7.4], "rot_y": -22.0},
				],
				"flowers": [
					{"pos": [-1.4, 0.0, -4.4], "variant": "coral_poppies"},
					{"pos": [2.4, 0.0, 4.4], "variant": "default"},
				],
			}
		_:
			# "meadow_pond"
			return {
				"stall_pos": [4.8, 0.0, -0.6],
				"lantern_pos": [2.0, 0.0, 0.6],
				"clover_pos": [2.6, 0.0, 1.6],
				"cam_target": [-0.2, 1.45, 0.85],
				"apple_trees": [
					[-12.2, 0.0, -1.6],
					[-0.2, 0.0, 6.4],
					[8.6, 0.0, 2.6],
				],
				"trees": [
					{"id": "tree_pine_lowpoly", "pos": [-9.2, 2.64, -10.8], "rot_y": 8.0},
					{"id": "tree_birch_lowpoly", "pos": [-3.0, 1.32, -10.0], "rot_y": -15.0},
					{"id": "tree_pine_lowpoly", "pos": [10.4, 1.32, -9.6], "rot_y": -10.0},
					{"id": "tree_oak_lowpoly", "pos": [9.8, 0.0, -3.2], "rot_y": 14.0},
				],
				"boulders": [
					{"pos": [-5.2, 0.0, 3.6], "rot_y": 28.0},
					{"pos": [2.95, 1.32, -9.6], "rot_y": -12.0},
				],
				"reeds": [
					{"pos": [-5.8, 0.0, 6.2], "rot_y": 14.0},
					{"pos": [-5.6, 0.0, 8.8], "rot_y": -20.0},
				],
				"flowers": [
					{"pos": [-2.0, 0.0, -4.8], "variant": "default"},
					{"pos": [4.95, 0.0, 2.1], "variant": "lavender_field"},
				],
			}


static func get_layout_cards() -> Array[Dictionary]:
	var cards: Array[Dictionary] = []
	for lid in LAYOUT_ORDER:
		var meta: Dictionary = LAYOUT_META[lid]
		var tg: Dictionary = _build_grid_spec(lid)
		var props: Dictionary = _layout_props(lid)
		var heights: Array = tg["heights"]
		var waters: Array = tg["waters"]
		var m_grid: Array = []
		for cz in range(TERRAIN_ROWS):
			var row_arr: Array[int] = []
			for cx in range(TERRAIN_COLS):
				var idx: int = cz * TERRAIN_COLS + cx
				if int(waters[idx]) > 0:
					row_arr.append(0)
				else:
					row_arr.append(clampi(int(heights[idx]), 1, 3))
			m_grid.append(row_arr)
		for ap_v in (props.get("apple_trees", []) as Array):
			var ap: Array = ap_v as Array
			var tcx: int = clampi(int(floorf((float(ap[0]) - ORIGIN_X) / CELL_SIZE_M)), 0, TERRAIN_COLS - 1)
			var tcz: int = clampi(int(floorf((float(ap[2]) - ORIGIN_Z) / CELL_SIZE_M)), 0, TERRAIN_ROWS - 1)
			var row_t: Array = m_grid[tcz]
			if int(row_t[tcx]) != 0:
				row_t[tcx] = 4
		var st_p: Array = props.get("stall_pos", [4.6, 0.0, -2.2]) as Array
		var scx: int = clampi(int(floorf((float(st_p[0]) - ORIGIN_X) / CELL_SIZE_M)), 0, TERRAIN_COLS - 1)
		var scz: int = clampi(int(floorf((float(st_p[2]) - ORIGIN_Z) / CELL_SIZE_M)), 0, TERRAIN_ROWS - 1)
		(m_grid[scz] as Array)[scx] = 5

		cards.append({
			"id": String(meta["id"]),
			"name_zh": String(meta["name_zh"]),
			"tagline_zh": String(meta["tagline_zh"]),
			"minimap_grid": m_grid,
		})
	return cards


static func build_wild_scene_dict(layout_id: String) -> Dictionary:
	var clean_id: String = layout_id.strip_edges().to_lower()
	if not LAYOUT_META.has(clean_id):
		clean_id = "meadow_pond"
	var tg: Dictionary = _build_grid_spec(clean_id)
	var props: Dictionary = _layout_props(clean_id)
	var blocks: Array = []

	# 1. Landing camp supply stall & warm pole lantern
	var st_pos: Array = props.get("stall_pos", [4.6, 0.0, -2.2]) as Array
	blocks.append({
		"id": "ugc_market_stall",
		"pos": [float(st_pos[0]), float(st_pos[1]), float(st_pos[2])],
		"rot_y": 0.0,
		"variant": "default",
		"ugc_seed": 307,
		"ugc_params": {"width_m": 2.75, "goods_mode": "mixed"},
		"inst_uid": "starter_shop_01",
	})
	var lan_pos: Array = props.get("lantern_pos", [1.8, 0.0, -0.2]) as Array
	blocks.append({
		"id": "lantern_pole_wood",
		"pos": [float(lan_pos[0]), float(lan_pos[1]), float(lan_pos[2])],
		"rot_y": 0.0,
		"inst_uid": "starter_camp_lantern_01",
		"state": {"powered": true, "dim_level": 1.15},
	})

	# 2. Fruit apple trees
	var apple_list: Array = props.get("apple_trees", []) as Array
	for ai in range(apple_list.size()):
		var ap: Array = apple_list[ai] as Array
		blocks.append({
			"id": "tree_apple_lowpoly",
			"pos": [float(ap[0]), float(ap[1]), float(ap[2])],
			"rot_y": 14.0 if (ai % 2 == 0) else -16.0,
			"inst_uid": "starter_tree_apple_%02d" % (ai + 1),
		})

	# 3. Scenic shade trees
	var tree_list: Array = props.get("trees", []) as Array
	for ti in range(tree_list.size()):
		var td: Dictionary = tree_list[ti] as Dictionary
		var tp: Array = td.get("pos", [0.0, 0.0, 0.0]) as Array
		blocks.append({
			"id": String(td.get("id", "tree_birch_lowpoly")),
			"pos": [float(tp[0]), float(tp[1]), float(tp[2])],
			"rot_y": float(td.get("rot_y", 0.0)),
			"inst_uid": "starter_wild_tree_%02d" % (ti + 1),
		})

	# 4. Boulders, reeds, wildflowers & bushes
	var b_list: Array = props.get("boulders", []) as Array
	for bi in range(b_list.size()):
		var bd: Dictionary = b_list[bi] as Dictionary
		var bp: Array = bd.get("pos", [0.0, 0.0, 0.0]) as Array
		blocks.append({
			"id": "env_mossy_boulders",
			"pos": [float(bp[0]), float(bp[1]), float(bp[2])],
			"rot_y": float(bd.get("rot_y", 0.0)),
			"inst_uid": "starter_wild_boulder_%02d" % (bi + 1),
		})

	var r_list: Array = props.get("reeds", []) as Array
	for ri in range(r_list.size()):
		var rd: Dictionary = r_list[ri] as Dictionary
		var rp: Array = rd.get("pos", [0.0, 0.0, 0.0]) as Array
		blocks.append({
			"id": "env_waterside_reeds",
			"pos": [float(rp[0]), float(rp[1]), float(rp[2])],
			"rot_y": float(rd.get("rot_y", 0.0)),
			"inst_uid": "starter_wild_reeds_%02d" % (ri + 1),
		})

	var f_list: Array = props.get("flowers", []) as Array
	for fi in range(f_list.size()):
		var fd: Dictionary = f_list[fi] as Dictionary
		var fp: Array = fd.get("pos", [0.0, 0.0, 0.0]) as Array
		blocks.append({
			"id": "env_wildflower_patch",
			"pos": [float(fp[0]), float(fp[1]), float(fp[2])],
			"rot_y": 15.0 if (fi % 2 == 0) else -18.0,
			"variant": String(fd.get("variant", "default")),
			"inst_uid": "starter_wild_flowers_%02d" % (fi + 1),
		})

	var cl_pos: Array = props.get("clover_pos", [2.4, 0.0, 1.2]) as Array
	var cam_t: Array = props.get("cam_target", [-0.2, 1.45, 0.85]) as Array
	return {
		"scene_id": "starter_island",
		"type": "outdoor",
		"biome": "meadow_summer",
		"weather": "clear_pollen",
		"wild_layout_id": clean_id,
		"camera": {
			"target": [float(cam_t[0]), float(cam_t[1]), float(cam_t[2])],
			"ortho_height_m": 16.5,
			"pitch": -28.0,
			"yaw": 0.0,
			"max_peek_yaw_deg": 18.0,
			"pan_limit_xz": [10.0, 7.0],
		},
		"terrain_grid": tg,
		"residents_ref": [
			{
				"char_id": "clover",
				"sprite": "clover_front.png",
				"pos": [float(cl_pos[0]), float(cl_pos[1]), float(cl_pos[2])],
			}
		],
		"buildings": [],
		"blocks": blocks,
		"asset_links": [],
	}


static func is_flat_dry_level1(pos_xz: Vector2, terrain_grid) -> bool:
	if terrain_grid == null:
		return absf(pos_xz.x) <= 13.0 and absf(pos_xz.y) <= 11.0
	var cell: Vector2i = terrain_grid.world_to_cell(pos_xz.x, pos_xz.y)
	if not terrain_grid.is_in_bounds(cell.x, cell.y):
		return false
	if int(terrain_grid.get_level(cell.x, cell.y)) != 1:
		return false
	if bool(terrain_grid.is_water(cell.x, cell.y)):
		return false
	if not (terrain_grid.get_ramp_at(cell.x, cell.y) as Dictionary).is_empty():
		return false
	return true


static func _is_clear_of_props(pos_xz: Vector2, spawned_records: Array, min_dist: float) -> bool:
	for rec_v in spawned_records:
		if not (rec_v is Dictionary):
			continue
		var rec: Dictionary = rec_v
		var d: Dictionary = rec.get("data", {}) if rec.get("data", null) is Dictionary else {}
		var bid: String = String(d.get("id", "")).to_lower()
		var uid: String = String(d.get("inst_uid", ""))
		if uid in ["starter_camp_tent_01", "starter_campfire_01"]:
			continue
		var req_d: float = min_dist
		if bid in ["env_wildflower_patch", "env_waterside_reeds", "env_tall_grass_tuft"]:
			req_d = minf(min_dist, 1.35)
		var rp: Vector3 = Vector3.ZERO
		if rec.get("node", null) is Node3D and is_instance_valid(rec["node"]):
			rp = (rec["node"] as Node3D).global_position
		elif d.get("pos", null) is Array and (d["pos"] as Array).size() >= 3:
			var arr: Array = d["pos"]
			rp = Vector3(float(arr[0]), float(arr[1]), float(arr[2]))
		var dist_xz: float = Vector2(rp.x - pos_xz.x, rp.z - pos_xz.y).length()
		if dist_xz < req_d:
			return false
	return true


static func validate_tent_site(world_pos: Vector3, terrain_grid, spawned_records: Array) -> Dictionary:
	var sx: float = snappedf(world_pos.x, 0.25)
	var sz: float = snappedf(world_pos.z, 0.25)
	var snapped := Vector3(sx, 0.0, sz)

	# Future cottage (4.8 x 3.4) + roof overhang + doorway apron must fit cleanly with generous north cliff clearance
	var sample_offsets: Array[Vector2] = [
		Vector2(0.0, 0.0),
		Vector2(-2.35, -2.35),
		Vector2(0.0, -2.35),
		Vector2(2.35, -2.35),
		Vector2(-2.35, 1.75),
		Vector2(2.35, 1.75),
		Vector2(0.0, 2.35),
	]
	for off in sample_offsets:
		if not is_flat_dry_level1(Vector2(sx + off.x, sz + off.y), terrain_grid):
			return {
				"ok": false,
				"reason": "uneven_or_water",
				"reason_zh": "这里离水边或高坡太近，换片平坦草地吧",
				"snapped_pos": snapped,
			}

	# Prevent placing tents/future cottages across or directly blocking any stone terrace ramp
	if terrain_grid != null and bool(terrain_grid.get("is_active")):
		var r_list: Variant = terrain_grid.get("ramps")
		if r_list is Array:
			for rv in r_list:
				if rv is Dictionary:
					var rcx: int = int((rv as Dictionary).get("cx", -99))
					var rcz: int = int((rv as Dictionary).get("cz", -99))
					var rctr: Vector3 = terrain_grid.cell_center_world(rcx, rcz)
					if absf(sx - rctr.x) < 2.8 and sz >= rctr.z - 1.2 and sz <= rctr.z + 2.8:
						return {
							"ok": false,
							"reason": "blocks_stairs",
							"reason_zh": "这里紧挨北侧石阶，留出过道换块平地吧",
							"snapped_pos": snapped,
						}

	if not _is_clear_of_props(Vector2(sx, sz), spawned_records, 2.65):
		return {
			"ok": false,
			"reason": "blocked_by_prop",
			"reason_zh": "这里离树木或小摊太近，换个开阔地方吧",
			"snapped_pos": snapped,
		}

	# Choose clear adjacent campfire & future garden spots on flat dry ground
	var camp_pos: Vector3 = snapped + Vector3(1.8, 0.0, 2.2)
	var camp_offsets: Array[Vector2] = [
		Vector2(1.8, 2.2),
		Vector2(-1.8, 2.2),
		Vector2(2.6, 1.2),
		Vector2(0.0, 3.0),
		Vector2(-2.6, 1.2),
	]
	for co in camp_offsets:
		var cand := Vector2(sx + co.x, sz + co.y)
		if is_flat_dry_level1(cand, terrain_grid) and _is_clear_of_props(cand, spawned_records, 1.65):
			camp_pos = Vector3(snappedf(cand.x, 0.25), 0.0, snappedf(cand.y, 0.25))
			break

	var garden_pos: Vector3 = snapped + Vector3(0.2, 0.0, 4.4)
	var garden_offsets: Array[Vector2] = [
		Vector2(0.4, 4.6),
		Vector2(-2.6, 4.2),
		Vector2(2.8, 4.0),
		Vector2(-4.4, 1.8),
		Vector2(4.4, 1.8),
	]
	for go in garden_offsets:
		var gcand := Vector2(sx + go.x, sz + go.y)
		if is_flat_dry_level1(gcand, terrain_grid) and _is_clear_of_props(gcand, spawned_records, 1.85):
			garden_pos = Vector3(snappedf(gcand.x, 0.25), 0.0, snappedf(gcand.y, 0.25))
			break

	return {
		"ok": true,
		"reason": "",
		"snapped_pos": snapped,
		"campfire_pos": camp_pos,
		"garden_pos": garden_pos,
	}
