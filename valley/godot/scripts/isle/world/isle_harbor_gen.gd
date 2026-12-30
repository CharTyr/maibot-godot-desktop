extends RefCounted
class_name IsleHarborGen
## Deterministic Fixed Public Harbor ("海港") Map Generator & Shared No-Place Mask.
## Builds a cohesive handcrafted 112x96 "harbor_bay" IsleTileMap:
##   - North & West: alpine pine-forested mountain backdrop + L2 spring tarn + waterfall + L1 freshwater pond & creek
##   - South & East: tidal ocean bay shoreline (swash + tide shaders) + Twin-Berth South Wooden Pier (双泊位栈桥)
##   - Central Stone/Wood Harbor Gathering Plaza (compact enough for 3-4 players without feeling empty)
##   - 5 Quiet Scenic Corners connected by cobblestone/plank footpaths & 2 bridges (supports 18-24 players spreading out)
##   - Explicit pure-coordinate No-Place Mask shared between client & server (pier berths, arrival choke, arterial paths).

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")

const HARBOR_DISPLAY_NAME: String = "海港"
const BAY_NORTH_SHORE_X: int = 86
const BAY_WEST_SHORE_Z: int = 76
const PIER_ORIGIN: Vector2i = Vector2i(56, 76)
const PIER_FISH_TILE: Vector2i = Vector2i(56, 79)
const SPAWN_CELL: Vector2i = Vector2i(56, 73)
const ATTENDANT_CELL: Vector2i = Vector2i(59, 73)
const PLAZA_ORIGIN: Vector2i = Vector2i(51, 56)
const PLAZA_SIZE: Vector2i = Vector2i(11, 9)

## Pure-coordinate rectangular No-Place Mask (shared 1:1 with Cloudflare harbor-worker RoomDO in Phase 4).
## Prevents players from blocking twin-berth pier exits, arrival choke points, plaza crossways, or main bridges/arteries.
const NO_PLACE_RECTS: Array[Dictionary] = [
	{"x0": 48, "z0": 74, "x1": 64, "z1": 82, "tag": "pier_berths"},
	{"x0": 53, "z0": 65, "x1": 59, "z1": 74, "tag": "arrival_promenade"},
	{"x0": 54, "z0": 56, "x1": 58, "z1": 64, "tag": "plaza_ns_artery"},
	{"x0": 51, "z0": 59, "x1": 61, "z1": 62, "tag": "plaza_ew_artery"},
	{"x0": 37, "z0": 59, "x1": 50, "z1": 62, "tag": "arterial_west"},
	{"x0": 62, "z0": 59, "x1": 72, "z1": 62, "tag": "arterial_east"},
	{"x0": 45, "z0": 40, "x1": 49, "z1": 57, "tag": "arterial_nw_bridge"},
	{"x0": 63, "z0": 38, "x1": 68, "z1": 57, "tag": "arterial_ne_bridge"},
	{"x0": 66, "z0": 37, "x1": 68, "z1": 40, "tag": "ne_stone_ramp"},
	{"x0": 0, "z0": 0, "x1": 111, "z1": 6, "tag": "north_ridge_margin"},
	{"x0": 0, "z0": 0, "x1": 6, "z1": 95, "tag": "west_ridge_margin"},
	{"x0": 51, "z0": 48, "x1": 61, "z1": 55, "tag": "harbor_cafe_plaza"},
	{"x0": 51, "z0": 67, "x1": 61, "z1": 71, "tag": "harbor_port_arch"},
	{"x0": 68, "z0": 28, "x1": 73, "z1": 33, "tag": "harbor_hill_pavilion"},
	{"x0": 75, "z0": 55, "x1": 78, "z1": 58, "tag": "harbor_grand_lighthouse"},
	{"x0": 50, "z0": 55, "x1": 62, "z1": 58, "tag": "harbor_photo_stage"},
]

const HARBOR_CAFE_CELL: Vector2i = Vector2i(54, 50)
const HARBOR_CAFE_DOOR_CELL: Vector2i = Vector2i(56, 54)
const HARBOR_CLOCK_TOWER_CELL: Vector2i = Vector2i(59, 49)

## Split-wing 3-tier open-air Harbor Group Photo Stage ("合影台", 2 wings x 3 tiers x 8 slots = 48 synced stand spots).
## World coordinates derived directly from IsleTileMap.ORIGIN_X (-112.0) & ORIGIN_Z (-96.0):
##   - Left wing ("w"): cx=51..54 (wx in [-10.0..-2.0]), Right wing ("e"): cx=58..61 (wx in [+4.0..+12.0])
##   - Central aisle cx=55..57 (wx in [-2.0..+4.0]) & NW/NE bridge approaches cx=46..50 / cx=62..65 remain 100% open!
const PHOTO_STAGE_WINGS: Array[String] = ["w", "e"]
const PHOTO_STAGE_TIERS: int = 3
const PHOTO_STAGE_SLOTS_PER_TIER: int = 8
const PHOTO_STAGE_TIER_RISES: Array[float] = [0.12, 0.62, 1.12]
const PHOTO_STAGE_TIER_Z_WORLD: Array[float] = [
	IsleTileMapScript.ORIGIN_Z + 115.65, # tier 0 (front/south)
	IsleTileMapScript.ORIGIN_Z + 114.45, # tier 1 (middle)
	IsleTileMapScript.ORIGIN_Z + 113.25, # tier 2 (back/north)
]
const PHOTO_STAGE_WING_CENTER_X: Dictionary = {
	"w": IsleTileMapScript.ORIGIN_X + 106.0, # -6.0 m (cx=51..54)
	"e": IsleTileMapScript.ORIGIN_X + 120.0, # +8.0 m (cx=58..61)
}
const PHOTO_STAGE_SLOT_SPACING_M: float = 0.98
const PHOTO_STAGE_MID_TIER_STAGGER_M: float = 0.245 # ±0.245m even/odd row shift -> 0.49m (exact 50% half-slot checkerboard!)
const PHOTO_STAGE_APPROACH_Z_WORLD: float = IsleTileMapScript.ORIGIN_Z + 117.05 # +21.05 m (clean walkable cz=58, clear of front step)

const HARBOR_BUILDINGS: Array[Dictionary] = [
	{
		"id": "harbor_cafe",
		"kind": "cafe_cabin",
		"name_zh": "潮音咖啡馆",
		"cell": [54, 50],
		"size": [4, 3],
		"door_cell": [56, 54],
		"stand_cell": [56, 54],
		"enterable": true,
	},
	{
		"id": "harbor_clock_tower",
		"kind": "harbor_clock_tower",
		"name_zh": "港务钟楼",
		"cell": [59, 49],
		"size": [2, 2],
		"stand_cell": [59, 51],
		"enterable": false,
	},
	{
		"id": "harbor_port_arch",
		"kind": "harbor_port_arch",
		"name_zh": "港务拱门门楼",
		"cell": [56, 69],
		"size": [1, 1],
		"stand_cell": [56, 69],
		"enterable": false,
	},
	{
		"id": "harbor_hill_pavilion",
		"kind": "harbor_hill_pavilion",
		"name_zh": "山坡木凉亭",
		"cell": [70, 31],
		"size": [1, 1],
		"stand_cell": [70, 31],
		"enterable": false,
	},
	{
		"id": "harbor_grand_lighthouse",
		"kind": "harbor_grand_lighthouse",
		"name_zh": "海港大灯塔",
		"cell": [76, 55],
		"size": [3, 3],
		"stand_cell": [75, 58],
		"enterable": false,
	},
]

const SCENIC_CORNERS: Array[Dictionary] = [
	{"id": "east_lighthouse_outlook", "name_zh": "东岸灯塔观海角", "cell": [75, 60]},
	{"id": "west_campfire_meadow", "name_zh": "西畔林间篝火草坪", "cell": [32, 62]},
	{"id": "nw_waterfall_pond_deck", "name_zh": "西北松瀑溪潭钓台", "cell": [31, 36]},
	{"id": "ne_terraced_tea_garden", "name_zh": "东北山坡花庭茶座", "cell": [70, 34]},
	{"id": "se_tidal_beach_cove", "name_zh": "东南潮汐沙滩湾", "cell": [73, 70]},
]


static func is_photo_stage_seat_uid(seat_uid: String) -> bool:
	return not resolve_photo_stage_slot(seat_uid).is_empty()


static func get_all_photo_stage_slot_ids() -> Array[String]:
	var out: Array[String] = []
	for w_id in PHOTO_STAGE_WINGS:
		for tier_i in range(PHOTO_STAGE_TIERS):
			for slot_i in range(PHOTO_STAGE_SLOTS_PER_TIER):
				out.append("stage:%s:%d:%d" % [w_id, tier_i, slot_i])
	return out


static func resolve_photo_stage_slot(seat_uid: String) -> Dictionary:
	## Parses & resolves `"stage:<w|e>:<0..2>:<0..7>"` into exact upright riser stand world_pos & approach_pos.
	var parts := seat_uid.strip_edges().split(":")
	if parts.size() != 4 or parts[0] != "stage":
		return {}
	var wing := parts[1]
	if not PHOTO_STAGE_WING_CENTER_X.has(wing):
		return {}
	if not parts[2].is_valid_int() or not parts[3].is_valid_int():
		return {}
	var tier := int(parts[2])
	var slot := int(parts[3])
	if tier < 0 or tier >= PHOTO_STAGE_TIERS or slot < 0 or slot >= PHOTO_STAGE_SLOTS_PER_TIER:
		return {}
	var center_x := float(PHOTO_STAGE_WING_CENTER_X[wing])
	var row_sign := 1.0 if (tier % 2 == 1) else -1.0
	var wing_sign := 1.0 if wing == "w" else -1.0
	var stagger := PHOTO_STAGE_MID_TIER_STAGGER_M * row_sign * wing_sign
	var wx := center_x + (float(slot) - 3.5) * PHOTO_STAGE_SLOT_SPACING_M + stagger
	var wz := PHOTO_STAGE_TIER_Z_WORLD[tier]
	var rise_y := PHOTO_STAGE_TIER_RISES[tier]
	var base_y := IsleTileMapScript.tier_y(1)
	var stand_wp := Vector3(wx, base_y + rise_y, wz)
	var approach_wp := Vector3(wx, base_y, PHOTO_STAGE_APPROACH_Z_WORLD)
	return {
		"seat_uid": "stage:%s:%d:%d" % [wing, tier, slot],
		"wing": wing,
		"tier": tier,
		"slot": slot,
		"rise_y": rise_y,
		"world_pos": stand_wp,
		"anchor_pos": stand_wp,
		"approach_pos": approach_wp,
		"facing_deg": 0.0,
		"is_stage_stand": true,
	}


static func find_nearest_free_photo_stage_slot(world_hint: Vector3, is_occupied_fn: Callable = Callable(), preferred_wing: String = "") -> Dictionary:
	var wings_order: Array[String] = []
	if preferred_wing == "w":
		wings_order = ["w", "e"]
	elif preferred_wing == "e":
		wings_order = ["e", "w"]
	else:
		wings_order = ["w", "e"]
	for pass_idx in range(wings_order.size()):
		var w_id := wings_order[pass_idx]
		var best: Dictionary = {}
		var best_d2 := INF
		for tier_i in range(PHOTO_STAGE_TIERS):
			for slot_i in range(PHOTO_STAGE_SLOTS_PER_TIER):
				var suid := "stage:%s:%d:%d" % [w_id, tier_i, slot_i]
				if is_occupied_fn.is_valid() and bool(is_occupied_fn.call(suid)):
					continue
				var info := resolve_photo_stage_slot(suid)
				var wp: Vector3 = info["world_pos"] as Vector3
				var dx := wp.x - world_hint.x
				var dz := wp.z - world_hint.z
				var d2 := dx * dx + dz * dz
				if d2 < best_d2:
					best_d2 = d2
					best = info
		if not best.is_empty():
			return best
	return {}


static func is_harbor_ocean_cell(cx: int, cz: int) -> bool:
	if not IsleTileMapScript.in_bounds(cx, cz):
		return true
	var ex := _east_coast_x(cz)
	var sz := _south_coast_z(cx)
	var se_dx := maxf(0.0, float(cx - (ex - 7)))
	var se_dz := maxf(0.0, float(cz - (sz - 7)))
	var in_se_water := (se_dx * se_dx + se_dz * se_dz) > 62.0 and cx > ex - 7 and cz > sz - 7
	return cx >= ex or cz >= sz or in_se_water


static func is_harbor_no_place_cell(cx: int, cz: int) -> bool:
	if not IsleTileMapScript.in_bounds(cx, cz):
		return true
	if is_harbor_ocean_cell(cx, cz):
		return true
	for r_d in NO_PLACE_RECTS:
		if cx >= int(r_d["x0"]) and cx <= int(r_d["x1"]) and cz >= int(r_d["z0"]) and cz <= int(r_d["z1"]):
			return true
	return false


static func export_no_place_rules_dict() -> Dictionary:
	var rects_copy: Array[Dictionary] = []
	for r_d in NO_PLACE_RECTS:
		rects_copy.append({
			"x0": int(r_d["x0"]),
			"z0": int(r_d["z0"]),
			"x1": int(r_d["x1"]),
			"z1": int(r_d["z1"]),
			"tag": String(r_d["tag"]),
		})
	return {
		"version": 2,
		"map_width": IsleTileMapScript.WIDTH,
		"map_height": IsleTileMapScript.HEIGHT,
		"includes_ocean_mask": true,
		"rects": rects_copy,
	}


static func _east_coast_x(cz: int) -> int:
	var fz := float(cz)
	if cz <= 8:
		return int(round(lerpf(float(BAY_NORTH_SHORE_X), 84.0, clampf(fz / 8.0, 0.0, 1.0))))
	# Organic East bay shoreline with scenic East Coastal Lighthouse headland (cz~58) and SE sandy cove (cz~69)
	var headland := exp(-pow((fz - 58.0) / 7.5, 2.0)) * 3.8
	var se_cove := -exp(-pow((fz - 69.0) / 5.5, 2.0)) * 2.4
	var ne_bay := -exp(-pow((fz - 22.0) / 8.0, 2.0)) * 2.5
	var wave := sin(fz * 0.14 + 0.5) * 1.4
	return clampi(int(round(81.5 + headland + se_cove + ne_bay + wave)), 76, 87)


static func _south_coast_z(cx: int) -> int:
	var fx := float(cx)
	if cx <= 8:
		return int(round(lerpf(float(BAY_WEST_SHORE_Z), 75.0, clampf(fx / 8.0, 0.0, 1.0))))
	var raw_z := 74.5 + sin(fx * 0.13 + 0.8) * 1.3 - exp(-pow((fx - 38.0) / 9.0, 2.0)) * 1.2 + exp(-pow((fx - 73.0) / 7.5, 2.0)) * 1.2
	# Keep twin-berth south pier landing zone (cx=48..64) cleanly aligned at z=75
	var pier_blend := exp(-pow((fx - float(PIER_ORIGIN.x)) / 7.5, 2.0))
	return clampi(int(round(lerpf(raw_z, 75.0, pier_blend * 0.92))), 71, 77)


static var _cached_harbor_state: Dictionary = {}
static var _cached_harbor_db_sig: String = ""


static func clear_harbor_map_cache() -> void:
	_cached_harbor_state.clear()
	_cached_harbor_db_sig = ""


static func generate_harbor_map(db: Variant = null) -> Dictionary:
	var db_sig := "none"
	if db != null and db.has_method("get_item"):
		var items_v: Variant = db.get("items")
		db_sig = "db:%d" % ((items_v as Dictionary).size() if items_v is Dictionary else -1)
	if not _cached_harbor_state.is_empty() and _cached_harbor_db_sig == db_sig:
		var tm_cached := IsleTileMapScript.new()
		tm_cached.import_state(_cached_harbor_state)
		return {
			"tile_map": tm_cached,
			"archetype_id": "harbor_bay",
			"name": HARBOR_DISPLAY_NAME,
			"spawn_cell": SPAWN_CELL,
			"attendant_cell": ATTENDANT_CELL,
			"plaza_origin": PLAZA_ORIGIN,
			"pier_origin": PIER_ORIGIN,
			"corners": SCENIC_CORNERS.duplicate(true),
			"no_place_rules": export_no_place_rules_dict(),
		}

	var tm := IsleTileMapScript.new()
	tm.clear()
	tm.begin_bulk_edit()
	tm.layout_id = 99
	tm.island_name = HARBOR_DISPLAY_NAME
	tm.hemisphere = "north"
	tm.native_fruit = "orange"
	tm.native_flower = "hyacinth"

	var W := IsleTileMapScript.WIDTH
	var H := IsleTileMapScript.HEIGHT

	# 1. Base Bay Topography: North & West alpine mountains, South & East tidal ocean + sandy beaches
	for cz in range(H):
		var ex := _east_coast_x(cz)
		for cx in range(W):
			var sz := _south_coast_z(cx)
			if is_harbor_ocean_cell(cx, cz):
				tm.set_ground(cx, cz, IsleTileMapScript.Ground.SEA)
				tm.set_height(cx, cz, 0)
				continue

			# North & West alpine mountain ridges (stepped L3 -> L2 -> L1 with natural organic spurs!)
			var dist_n := cz
			var dist_w := cx
			var dist_nw := mini(dist_n, dist_w)
			var spur := int(round(sin(float(cx) * 0.16 + float(cz) * 0.14) * 1.9 + cos(float(cx) * 0.09 - float(cz) * 0.12) * 1.2))
			var l3_band := maxi(7, 9 + spur)
			var l2_band := l3_band + 5 + int(round(sin(float(cx) * 0.12 - float(cz) * 0.11) * 1.3))
			# Taper mountain ridges cleanly down before meeting the East and South seas
			var near_east_sea := (ex - cx) <= 9
			var near_south_sea := (sz - cz) <= 9

			if dist_nw < l3_band and not near_east_sea and not near_south_sea:
				tm.set_ground(cx, cz, IsleTileMapScript.Ground.GRASS)
				tm.set_height(cx, cz, 3)
				continue
			if dist_nw < l2_band and (ex - cx) > 6 and (sz - cz) > 6:
				tm.set_ground(cx, cz, IsleTileMapScript.Ground.GRASS)
				tm.set_height(cx, cz, 2)
				continue

			# South & East curved sandy beaches (wider warm golden sand along South & SE cove; rocky headland accents on far W/NE flanks)
			var d_east := ex - cx
			var d_south := sz - cz
			var beach_w_east := 4 if (cz >= 25 and cz <= 36) else (5 if (cz >= 54 and cz <= 63) else 6)
			var beach_w_south := 5 if absi(cx - PIER_ORIGIN.x) <= 8 else 6
			if d_east <= beach_w_east or d_south <= beach_w_south:
				var is_rock_flank := (cx < 14 and cz >= sz - 4) or (cz < 14 and cx >= ex - 5) or (cx >= ex - 2 and cz >= 54 and cz <= 61)
				tm.set_ground(cx, cz, IsleTileMapScript.Ground.ROCK_SHORE if is_rock_flank else IsleTileMapScript.Ground.BEACH)
				tm.set_height(cx, cz, 0)
			else:
				tm.set_ground(cx, cz, IsleTileMapScript.Ground.GRASS)
				tm.set_height(cx, cz, 1)

	# 2. Raise NW Waterfall L2 Bluff (around cx=20..36, cz=14..24) & NE Terraced Tea Garden L2 Plateau (cx=63..76, cz=26..38)
	for cz in range(14, 25):
		for cx in range(17, 37):
			if tm.get_ground(cx, cz) == IsleTileMapScript.Ground.GRASS and tm.get_height(cx, cz) < 2:
				var d_nw_b := Vector2((float(cx) - 27.0) / 9.5, (float(cz) - 19.5) / 5.2).length()
				if d_nw_b <= 1.05:
					tm.set_height(cx, cz, 2)

	for cz in range(26, 39):
		for cx in range(62, 76):
			if tm.get_ground(cx, cz) == IsleTileMapScript.Ground.GRASS and tm.get_height(cx, cz) == 1:
				var d_ne_p := Vector2((float(cx) - 69.0) / 7.2, (float(cz) - 32.5) / 6.2).length()
				if d_ne_p <= 1.06:
					tm.set_height(cx, cz, 2)
	# Guarantee the full NE Hill Pavilion L2 terrace pad (cx=67..72, cz=27..35) stays uniformly L2 after cliff smoothing
	for cz in range(27, 36):
		for cx in range(67, 73):
			if tm.get_ground(cx, cz) == IsleTileMapScript.Ground.GRASS and tm.get_height(cx, cz) < 2:
				tm.set_height(cx, cz, 2)

	# Smooth all cliff tiers BEFORE carving waters so |dh| <= 1 holds everywhere!
	_smooth_cliff_tiers(tm)

	# 3. Carve NW Mountain Spring Tarn (L2) -> Waterfall -> L1 Freshwater Pond -> Meandering Creek -> East River Mouth
	# 3a. Upper L2 alpine spring tarn (cx=23..30, cz=18..22)
	for cz in range(18, 23):
		for cx in range(23, 31):
			if tm.get_height(cx, cz) == 2 and tm.get_ground(cx, cz) == IsleTileMapScript.Ground.GRASS:
				var d_t := Vector2((float(cx) - 26.5) / 3.6, (float(cz) - 20.0) / 2.2).length()
				if d_t <= 1.05:
					tm.set_ground(cx, cz, IsleTileMapScript.Ground.POND)

	# 3b. Waterfall drop channel from L2 tarn south into L1 pond (cx=26..28, cz=22..25)
	for cz in range(22, 26):
		for cx in range(26, 29):
			if tm.get_height(cx, cz) >= 2:
				var drops := (tm.get_height(cx, cz + 1) < tm.get_height(cx, cz))
				tm.set_ground(cx, cz, IsleTileMapScript.Ground.WATERFALL if drops else IsleTileMapScript.Ground.RIVER)
			else:
				tm.set_ground(cx, cz, IsleTileMapScript.Ground.POND)
				tm.set_height(cx, cz, 1)

	# 3c. Scenic L1 Freshwater Waterfall Pool (cx=23..34, cz=26..34)
	for cz in range(26, 35):
		for cx in range(23, 35):
			if tm.get_height(cx, cz) == 1 and tm.get_ground(cx, cz) == IsleTileMapScript.Ground.GRASS:
				var d_p := Vector2((float(cx) - 28.5) / 5.4, (float(cz) - 30.0) / 4.2).length()
				if d_p <= 1.02:
					tm.set_ground(cx, cz, IsleTileMapScript.Ground.POND)

	# 3d. Meandering Freshwater Creek flowing from Pond (34, 31) -> East-Southeast -> East Bay River Mouth (83, 46)
	var creek_pts: Array[Vector2] = [
		Vector2(34.0, 31.0),
		Vector2(40.0, 36.0),
		Vector2(45.0, 44.0),
		Vector2(54.0, 45.0),
		Vector2(65.0, 45.0),
		Vector2(74.0, 46.0),
		Vector2(84.0, 46.0),
	]
	for si in range(creek_pts.size() - 1):
		_carve_creek_segment(tm, creek_pts[si], creek_pts[si + 1], 1.12)

	# Normalize exact 2-tile-wide clean river banks at the two wooden bridge crossings!
	# Bridge 1 (NW): cx=46..47, cz=43..46 (banks at cz=43 & cz=46, river at cz=44..45)
	# Bridge 2 (NE): cx=64..65, cz=43..46 (banks at cz=43 & cz=46, river at cz=44..45)
	for br_x0: int in [46, 64]:
		for bx in range(br_x0 - 1, br_x0 + 3):
			for bz in range(42, 48):
				if bz == 44 or bz == 45:
					tm.set_ground(bx, bz, IsleTileMapScript.Ground.RIVER)
					tm.set_height(bx, bz, 1)
				else:
					tm.set_ground(bx, bz, IsleTileMapScript.Ground.GRASS)
					tm.set_height(bx, bz, 1)
	tm.add_bridge("harbor_bridge_nw", 46, 43, "south", 4, "wood_bridge")
	tm.add_bridge("harbor_bridge_ne", 64, 43, "south", 4, "wood_bridge")

	# 4. Stone Incline Ramp onto NE Terraced Tea Garden (cx=67, cz=39 -> climbs north to L2 at cz=38!)
	for rx in range(66, 69):
		tm.set_ground(rx, 40, IsleTileMapScript.Ground.GRASS)
		tm.set_height(rx, 40, 1)
		tm.set_ground(rx, 39, IsleTileMapScript.Ground.GRASS)
		tm.set_height(rx, 39, 1)
		tm.set_ground(rx, 38, IsleTileMapScript.Ground.GRASS)
		tm.set_height(rx, 38, 2)
		tm.set_ground(rx, 37, IsleTileMapScript.Ground.GRASS)
		tm.set_height(rx, 37, 2)
	tm.set_ramp(67, 39, "north", "stone")

	# 5. Stamp Central Harbor Gathering Plaza (11x9 tiles: cx=51..61, cz=56..64)
	for cz in range(PLAZA_ORIGIN.y, PLAZA_ORIGIN.y + PLAZA_SIZE.y):
		for cx in range(PLAZA_ORIGIN.x, PLAZA_ORIGIN.x + PLAZA_SIZE.x):
			tm.set_ground(cx, cz, IsleTileMapScript.Ground.PLAZA)
			tm.set_height(cx, cz, 1)
			var is_rim := (cx == PLAZA_ORIGIN.x or cx == PLAZA_ORIGIN.x + PLAZA_SIZE.x - 1 or cz == PLAZA_ORIGIN.y or cz == PLAZA_ORIGIN.y + PLAZA_SIZE.y - 1)
			tm.set_path(cx, cz, IsleTileMapScript.PathKind.STONE if is_rim else IsleTileMapScript.PathKind.TERRACOTTA)

	# 6. Stamp Twin-Berth South Wooden Pier (双泊位栈桥) + Open Water Mooring Apron
	# Open sea apron guaranteeing both Seaplane (West Berth) and Lake Ferry (East Berth) float cleanly
	for cz in range(PIER_ORIGIN.y, PIER_ORIGIN.y + 11):
		for cx in range(PIER_ORIGIN.x - 11, PIER_ORIGIN.x + 12):
			if IsleTileMapScript.in_bounds(cx, cz):
				tm.set_ground(cx, cz, IsleTileMapScript.Ground.SEA)
				tm.set_height(cx, cz, 0)
	# Smooth dry sandy threshold directly north of the wide pier
	for cz in range(PIER_ORIGIN.y - 4, PIER_ORIGIN.y):
		for cx in range(PIER_ORIGIN.x - 6, PIER_ORIGIN.x + 7):
			if IsleTileMapScript.in_bounds(cx, cz):
				tm.set_ground(cx, cz, IsleTileMapScript.Ground.BEACH if cz >= PIER_ORIGIN.y - 2 else IsleTileMapScript.Ground.GRASS)
				tm.set_height(cx, cz, 0 if cz >= PIER_ORIGIN.y - 2 else 1)
	# Main central timber boardwalk stem (5 tiles wide: cx=54..58, cz=75..79)
	for cz in range(PIER_ORIGIN.y - 1, PIER_ORIGIN.y + 4):
		for cx in range(PIER_ORIGIN.x - 2, PIER_ORIGIN.x + 3):
			tm.set_ground(cx, cz, IsleTileMapScript.Ground.AIRPORT_DOCK)
			tm.set_height(cx, cz, 0)
			tm.set_path(cx, cz, IsleTileMapScript.PathKind.WOOD)
	# West Berth finger (cx=50..53, cz=77..78) & East Berth finger (cx=59..62, cz=77..78)
	for cz in range(PIER_ORIGIN.y + 1, PIER_ORIGIN.y + 3):
		for cx in range(PIER_ORIGIN.x - 6, PIER_ORIGIN.x - 2):
			tm.set_ground(cx, cz, IsleTileMapScript.Ground.AIRPORT_DOCK)
			tm.set_height(cx, cz, 0)
			tm.set_path(cx, cz, IsleTileMapScript.PathKind.WOOD)
		for cx in range(PIER_ORIGIN.x + 3, PIER_ORIGIN.x + 7):
			tm.set_ground(cx, cz, IsleTileMapScript.Ground.AIRPORT_DOCK)
			tm.set_height(cx, cz, 0)
			tm.set_path(cx, cz, IsleTileMapScript.PathKind.WOOD)

	# 7. Paint Welcoming Cobblestone & Wooden Plank Arterial Footpaths to all 5 Scenic Corners
	# 7a. South Promenade (Pier -> Central Plaza, 3 tiles wide)
	_paint_walkway_rect(tm, 55, 65, 57, 74, IsleTileMapScript.PathKind.STONE)
	# 7b. West Artery (Central Plaza -> West Campfire Meadow)
	_paint_walkway_rect(tm, 36, 60, 50, 61, IsleTileMapScript.PathKind.STONE)
	# 7c. East Artery (Central Plaza -> East Coastal Lighthouse Outlook)
	_paint_walkway_rect(tm, 62, 60, 74, 61, IsleTileMapScript.PathKind.STONE)
	# 7d. NW Artery (Central Plaza -> NW Bridge -> Waterfall Pond Wooden Fishing Deck)
	_paint_walkway_rect(tm, 46, 47, 47, 57, IsleTileMapScript.PathKind.STONE)
	_paint_walkway_rect(tm, 46, 56, 50, 57, IsleTileMapScript.PathKind.STONE)
	_paint_walkway_rect(tm, 46, 37, 47, 42, IsleTileMapScript.PathKind.DIRT)
	_paint_walkway_rect(tm, 35, 37, 46, 38, IsleTileMapScript.PathKind.DIRT)
	# Wooden fishing deck hugging the south shore of the NW waterfall pond!
	for cz in range(35, 39):
		for cx in range(25, 35):
			if tm.get_ground(cx, cz) == IsleTileMapScript.Ground.GRASS and tm.get_height(cx, cz) == 1:
				tm.set_path(cx, cz, IsleTileMapScript.PathKind.WOOD)
	# 7e. NE Artery (Central Plaza -> NE Bridge -> Stone Ramp -> NE Terraced Tea Garden)
	_paint_walkway_rect(tm, 64, 47, 65, 57, IsleTileMapScript.PathKind.STONE)
	_paint_walkway_rect(tm, 62, 56, 65, 57, IsleTileMapScript.PathKind.STONE)
	_paint_walkway_rect(tm, 64, 40, 67, 42, IsleTileMapScript.PathKind.STONE)
	_paint_walkway_rect(tm, 67, 34, 71, 37, IsleTileMapScript.PathKind.TERRACOTTA)
	# 7f. SE Beach Cove Boardwalk Trail (East Plaza -> SE Tidal Beach Cove)
	_paint_walkway_rect(tm, 63, 62, 65, 68, IsleTileMapScript.PathKind.WOOD)
	_paint_walkway_rect(tm, 65, 67, 72, 68, IsleTileMapScript.PathKind.WOOD)
	# 7g. North Plaza "潮音咖啡馆" Warm Cobblestone Forecourt connecting open-air bistro & porch into Central Plaza
	_paint_walkway_rect(tm, 51, 53, 61, 55, IsleTileMapScript.PathKind.STONE)

	# 8. Populate Phase 5 Architectural Landmarks (1 Enterable Cafe + 3 Pure-Outdoor Landmarks) & Interactive Props
	_populate_harbor_buildings(tm)
	_populate_harbor_furniture(tm, db)

	# 9. Populate Coastal & Alpine Flora (Pines on N/W, Broadleaf in Meadows, Palms on S/E Coves, Wildflowers)
	_populate_harbor_flora(tm)

	# 10. Assign Harbor Bay Landmarks (region = "harbor_bay" -> is_harbor_bay() == true, is_lake() == false!)
	tm.landmarks = {
		"region": "harbor_bay",
		"archetype": "harbor_bay",
		"biome": "bay",
		"harbor_name": HARBOR_DISPLAY_NAME,
		"plaza_origin": [PLAZA_ORIGIN.x, PLAZA_ORIGIN.y],
		"plaza_size": [PLAZA_SIZE.x, PLAZA_SIZE.y],
		"plaza_props_movable": true,
		"airport_tile": [PIER_ORIGIN.x, PIER_ORIGIN.y],
		"pier_tile": [PIER_FISH_TILE.x, PIER_FISH_TILE.y],
		"spawn_tile": [SPAWN_CELL.x, SPAWN_CELL.y],
		"attendant_cell": [ATTENDANT_CELL.x, ATTENDANT_CELL.y],
		"bay_north_shore_x": BAY_NORTH_SHORE_X,
		"bay_west_shore_z": BAY_WEST_SHORE_Z,
		"berth_cells": {
			"west_seaplane": [PIER_ORIGIN.x - 4, PIER_ORIGIN.y + 1],
			"east_ferry": [PIER_ORIGIN.x + 4, PIER_ORIGIN.y + 1],
		},
		"cafe_cell": [HARBOR_CAFE_CELL.x, HARBOR_CAFE_CELL.y],
		"harbor_buildings": HARBOR_BUILDINGS.duplicate(true),
		"corners": SCENIC_CORNERS.duplicate(true),
		"no_place_rules": export_no_place_rules_dict(),
	}
	tm.end_bulk_edit()
	_cached_harbor_state = tm.export_state()
	_cached_harbor_db_sig = db_sig

	return {
		"tile_map": tm,
		"archetype_id": "harbor_bay",
		"name": HARBOR_DISPLAY_NAME,
		"spawn_cell": SPAWN_CELL,
		"attendant_cell": ATTENDANT_CELL,
		"plaza_origin": PLAZA_ORIGIN,
		"pier_origin": PIER_ORIGIN,
		"corners": SCENIC_CORNERS.duplicate(true),
		"no_place_rules": export_no_place_rules_dict(),
	}


static func _smooth_cliff_tiers(tm: IsleTileMapScript) -> void:
	for _pass in range(6):
		var dem3: Array[Vector2i] = []
		for cz in range(0, IsleTileMapScript.HEIGHT):
			for cx in range(0, IsleTileMapScript.WIDTH):
				if tm.get_height(cx, cz) < 3:
					continue
				for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					var nx := cx + d.x
					var nz := cz + d.y
					if IsleTileMapScript.in_bounds(nx, nz) and tm.get_height(nx, nz) <= 1:
						dem3.append(Vector2i(cx, cz))
						break
		for c3 in dem3:
			tm.set_height(c3.x, c3.y, 2)
		var dem2: Array[Vector2i] = []
		for cz in range(0, IsleTileMapScript.HEIGHT):
			for cx in range(0, IsleTileMapScript.WIDTH):
				if tm.get_height(cx, cz) != 2:
					continue
				for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					var nx := cx + d.x
					var nz := cz + d.y
					if IsleTileMapScript.in_bounds(nx, nz) and tm.get_height(nx, nz) == 0:
						dem2.append(Vector2i(cx, cz))
						break
		for c2 in dem2:
			tm.set_height(c2.x, c2.y, 1)
		if dem3.is_empty() and dem2.is_empty():
			break


static func _carve_creek_segment(tm: IsleTileMapScript, p0: Vector2, p1: Vector2, half_w: float) -> void:
	var steps := maxi(16, int(p0.distance_to(p1) * 3.0))
	for i in range(steps + 1):
		var t := float(i) / float(steps)
		var pt := p0.lerp(p1, t)
		var cx0 := int(round(pt.x))
		var cz0 := int(round(pt.y))
		var ri := int(ceil(half_w))
		for dz in range(-ri, ri + 1):
			for dx in range(-ri, ri + 1):
				if Vector2(dx, dz).length() <= half_w:
					var tx := cx0 + dx
					var tz := cz0 + dz
					if not IsleTileMapScript.in_bounds(tx, tz):
						continue
					if tm.get_ground(tx, tz) != IsleTileMapScript.Ground.SEA:
						tm.set_ground(tx, tz, IsleTileMapScript.Ground.RIVER)
						tm.set_height(tx, tz, 1)


static func _paint_walkway_rect(tm: IsleTileMapScript, x0: int, z0: int, x1: int, z1: int, pk: int) -> void:
	for cz in range(z0, z1 + 1):
		for cx in range(x0, x1 + 1):
			if not IsleTileMapScript.in_bounds(cx, cz):
				continue
			var g := tm.get_ground(cx, cz)
			if g == IsleTileMapScript.Ground.GRASS or g == IsleTileMapScript.Ground.BEACH or g == IsleTileMapScript.Ground.PLAZA:
				tm.set_path(cx, cz, pk)


static func _place_harbor_prop(tm: IsleTileMapScript, pid: String, item_id: String, cx: int, cz: int, rot_deg: int = 0, w: int = 1, h: int = 1, db: Variant = null) -> bool:
	if not IsleTileMapScript.in_bounds(cx, cz):
		return false
	var g := tm.get_ground(cx, cz)
	if g in [IsleTileMapScript.Ground.SEA, IsleTileMapScript.Ground.RIVER, IsleTileMapScript.Ground.POND, IsleTileMapScript.Ground.WATERFALL, IsleTileMapScript.Ground.AIRPORT_DOCK]:
		return false
	var meta: Dictionary = {"harbor_builtin": true}
	var variant := ""
	if db != null and db.has_method("get_item"):
		var idef: Dictionary = db.call("get_item", item_id) as Dictionary
		variant = String(idef.get("default_variant", ""))
	return tm.add_placement({
		"id": pid,
		"kind": "furniture",
		"item_id": item_id,
		"def_id": item_id,
		"cx": cx,
		"cz": cz,
		"w": w,
		"h": h,
		"rot": rot_deg,
		"variant": variant,
		"blocking": true,
		"meta": meta,
	})


static func _populate_harbor_buildings(tm: IsleTileMapScript) -> void:
	# 1. Enterable Core Building: North Plaza "潮音咖啡馆" (cx=54..57, cz=50..52, front door facing south onto cx=55..56, cz=53..55)
	tm.add_placement({
		"id": "harbor_cafe",
		"kind": "cafe_cabin",
		"interior_site": "cafe_shop",
		"cx": HARBOR_CAFE_CELL.x,
		"cz": HARBOR_CAFE_CELL.y,
		"w": 4,
		"h": 3,
		"blocking": true,
		"meta": {"harbor_builtin": true, "harbor_cafe": true, "title_zh": "潮音咖啡馆"},
	})

	# 2. Landmark A: Shallow Walk-Through South Pier "港务拱门门楼" (depth <= 1.5m on cz=69; cx=55..57 stay 100% walkable!)
	tm.add_placement({
		"id": "harbor_port_arch",
		"kind": "harbor_port_arch",
		"cx": 56,
		"cz": 69,
		"w": 1,
		"h": 1,
		"blocking": false,
		"meta": {"harbor_builtin": true, "title_zh": "港务拱门门楼"},
	})
	tm.add_placement({
		"id": "harbor_port_arch_wing_w",
		"kind": "harbor_arch_wing",
		"cx": 53,
		"cz": 69,
		"w": 2,
		"h": 1,
		"blocking": true,
		"meta": {"harbor_builtin": true, "parent_landmark": "harbor_port_arch"},
	})
	tm.add_placement({
		"id": "harbor_port_arch_wing_e",
		"kind": "harbor_arch_wing",
		"cx": 58,
		"cz": 69,
		"w": 2,
		"h": 1,
		"blocking": true,
		"meta": {"harbor_builtin": true, "parent_landmark": "harbor_port_arch"},
	})

	# 3. Landmark B: NE L2 South-Facing Open Stage "山坡木凉亭" (面南敞亭):
	#    - North half (cx=68..72, cz=28..30) is STRICTLY BLOCKED scenic tea backdrop under shallow hip roof!
	#    - South eave verandah (cz=31..33, incl. center standing aisle (70,31)) is 100% unoccluded & walkable!
	tm.add_placement({
		"id": "harbor_hill_pavilion",
		"kind": "harbor_hill_pavilion",
		"cx": 70,
		"cz": 31,
		"w": 1,
		"h": 1,
		"blocking": false,
		"meta": {"harbor_builtin": true, "title_zh": "山坡木凉亭"},
	})
	tm.add_placement({
		"id": "harbor_hill_pavilion_backdrop",
		"kind": "harbor_pavilion_backdrop",
		"cx": 68,
		"cz": 28,
		"w": 5,
		"h": 3,
		"blocking": true,
		"meta": {"harbor_builtin": true, "parent_landmark": "harbor_hill_pavilion"},
	})

	# 4. Landmark C: East Coastal Headland Stone-Plinth "海港大灯塔" (replaces 1x1 miniature lighthouse; keeps hb_east_bench at 74,58..59 clear!)
	tm.add_placement({
		"id": "harbor_grand_lighthouse",
		"kind": "harbor_grand_lighthouse",
		"cx": 76,
		"cz": 55,
		"w": 3,
		"h": 3,
		"blocking": true,
		"meta": {"harbor_builtin": true, "title_zh": "海港大灯塔"},
	})

	# 5. Landmark D: East-of-Cafe Stone & Timber Harbor Clock Tower ("港务钟楼", cx=59..60, cz=49..50, ~9.8m tall!)
	tm.add_placement({
		"id": "harbor_clock_tower",
		"kind": "harbor_clock_tower",
		"cx": HARBOR_CLOCK_TOWER_CELL.x,
		"cz": HARBOR_CLOCK_TOWER_CELL.y,
		"w": 2,
		"h": 2,
		"blocking": true,
		"meta": {"harbor_builtin": true, "title_zh": "港务钟楼"},
	})

	# 6. Phase 6 Split-Wing 3-Tier Open-Air Group Photo Stage ("合影台", 48 synced stand spots, cx=55..57 & cx=50/62 100% open!)
	tm.add_placement({
		"id": "harbor_photo_stage_w",
		"kind": "harbor_photo_stage_wing",
		"cx": 51,
		"cz": 56,
		"w": 4,
		"h": 2,
		"blocking": true,
		"meta": {"harbor_builtin": true, "wing": "w", "title_zh": "合影台"},
	})
	tm.add_placement({
		"id": "harbor_photo_stage_e",
		"kind": "harbor_photo_stage_wing",
		"cx": 58,
		"cz": 56,
		"w": 4,
		"h": 2,
		"blocking": true,
		"meta": {"harbor_builtin": true, "wing": "e", "title_zh": "合影台"},
	})


static func _populate_harbor_furniture(tm: IsleTileMapScript, db: Variant = null) -> void:
	# Central Gathering Plaza (north half cz=56..58 reserved cleanly for split-wing 48-slot photo stage & central cafe aisle!)
	_place_harbor_prop(tm, "hb_plaza_lamp_nw", "furn_wood_streetlamp", 50, 59, 0, 1, 1, db)
	_place_harbor_prop(tm, "hb_plaza_lamp_ne", "furn_wood_streetlamp", 62, 59, 0, 1, 1, db)
	_place_harbor_prop(tm, "hb_plaza_lamp_sw", "furn_wood_streetlamp", 51, 64, 0, 1, 1, db)
	_place_harbor_prop(tm, "hb_plaza_lamp_se", "furn_wood_streetlamp", 61, 64, 0, 1, 1, db)
	_place_harbor_prop(tm, "hb_plaza_bench_w", "furn_garden_bench", 52, 63, 0, 2, 1, db)
	_place_harbor_prop(tm, "hb_plaza_bench_e", "furn_garden_bench", 58, 63, 0, 2, 1, db)
	_place_harbor_prop(tm, "hb_plaza_pots_sw", "furn_plaza_flowerpots", 51, 63, 0, 1, 1, db)
	_place_harbor_prop(tm, "hb_plaza_pots_se", "furn_plaza_flowerpots", 61, 63, 0, 1, 1, db)
	_place_harbor_prop(tm, "hb_plaza_bush_w", "furn_hydrangea_bush", 50, 62, 0, 1, 1, db)
	_place_harbor_prop(tm, "hb_plaza_bush_e", "furn_hydrangea_bush", 62, 62, 0, 1, 1, db)

	# North Plaza "潮音咖啡馆" Sunny Open-Air Bistro Patio SOUTH of awning (no parasols, central doorway cx=55..57 100% open!)
	_place_harbor_prop(tm, "hb_cafe_lamp_w", "furn_wood_streetlamp", 51, 53, 0, 1, 1, db)
	_place_harbor_prop(tm, "hb_cafe_lamp_e", "furn_wood_streetlamp", 61, 53, 0, 1, 1, db)
	_place_harbor_prop(tm, "hb_cafe_bush_w", "furn_hydrangea_bush", 52, 51, 0, 1, 1, db)
	_place_harbor_prop(tm, "hb_cafe_bush_e", "furn_hydrangea_bush", 61, 51, 0, 1, 1, db)
	_place_harbor_prop(tm, "hb_cafe_patio_chair_wl", "furn_wooden_chair", 52, 54, 90, 1, 1, db)
	_place_harbor_prop(tm, "hb_cafe_patio_table_w", "furn_stone_table", 53, 54, 0, 1, 1, db)
	_place_harbor_prop(tm, "hb_cafe_patio_chair_wr", "furn_wooden_chair", 54, 54, 270, 1, 1, db)
	_place_harbor_prop(tm, "hb_cafe_patio_chair_el", "furn_wooden_chair", 58, 54, 90, 1, 1, db)
	_place_harbor_prop(tm, "hb_cafe_patio_table_e", "furn_stone_table", 59, 54, 0, 1, 1, db)
	_place_harbor_prop(tm, "hb_cafe_patio_chair_er", "furn_wooden_chair", 60, 54, 270, 1, 1, db)

	# Corner 1: East Coastal Outlook & Grand Lighthouse Nook (东岸灯塔观海角)
	_place_harbor_prop(tm, "hb_east_bench", "furn_garden_bench", 74, 58, 90, 1, 2, db)
	_place_harbor_prop(tm, "hb_east_stool", "furn_camp_stool", 75, 62, 90, 1, 1, db)
	_place_harbor_prop(tm, "hb_east_lamp", "furn_wood_streetlamp", 72, 57, 0, 1, 1, db)

	# Corner 2: West Campfire Meadow Clearing (西畔林间篝火草坪)
	_place_harbor_prop(tm, "hb_west_campfire", "furn_campfire", 32, 60, 0, 1, 1, db)
	_place_harbor_prop(tm, "hb_west_bench_n", "furn_driftwood_bench", 31, 58, 0, 2, 1, db)
	_place_harbor_prop(tm, "hb_west_stool_w", "furn_camp_stool", 30, 61, 90, 1, 1, db)
	_place_harbor_prop(tm, "hb_west_stool_e", "furn_camp_stool", 34, 61, 270, 1, 1, db)
	_place_harbor_prop(tm, "hb_west_woodrack", "furn_firewood_rack", 28, 58, 0, 1, 1, db)
	_place_harbor_prop(tm, "hb_west_lamp", "furn_wood_streetlamp", 35, 57, 0, 1, 1, db)

	# Corner 3: NW Pine Waterfall Freshwater Pond Fishing Deck (西北松瀑溪潭钓台)
	_place_harbor_prop(tm, "hb_nw_deck_bench", "furn_driftwood_bench", 26, 37, 180, 2, 1, db)
	_place_harbor_prop(tm, "hb_nw_deck_creel", "furn_lakeside_creel", 34, 37, 0, 1, 1, db)
	_place_harbor_prop(tm, "hb_nw_deck_lamp", "furn_wood_streetlamp", 24, 36, 0, 1, 1, db)

	# Corner 4: NE Terraced Garden & South-Facing Open Stage Pavilion (面南敞亭, L2)
	# All seatable spots sit in the unobstructed south-eave visible strip (cz=31..33), facing South toward camera!
	_place_harbor_prop(tm, "hb_ne_tea_bench", "furn_garden_bench", 68, 31, 0, 2, 1, db)
	_place_harbor_prop(tm, "hb_ne_tea_bench_e", "furn_garden_bench", 71, 31, 0, 2, 1, db)
	_place_harbor_prop(tm, "hb_ne_stone_table", "furn_stone_table", 70, 33, 0, 1, 1, db)
	_place_harbor_prop(tm, "hb_ne_stool_w", "furn_stone_stool", 68, 33, 0, 1, 1, db)
	_place_harbor_prop(tm, "hb_ne_stool_e", "furn_stone_stool", 72, 33, 0, 1, 1, db)
	_place_harbor_prop(tm, "hb_ne_lamp", "furn_wood_streetlamp", 65, 34, 0, 1, 1, db)
	_place_harbor_prop(tm, "hb_ne_bush_1", "furn_hydrangea_bush", 66, 30, 0, 1, 1, db)
	_place_harbor_prop(tm, "hb_ne_bush_2", "furn_hydrangea_bush", 74, 30, 0, 1, 1, db)

	# Corner 5: SE Tidal Beach Cove (东南潮汐沙滩湾)
	_place_harbor_prop(tm, "hb_se_beach_bench", "furn_driftwood_bench", 71, 69, 0, 2, 1, db)
	_place_harbor_prop(tm, "hb_se_beach_stool", "furn_camp_stool", 74, 69, 0, 1, 1, db)
	_place_harbor_prop(tm, "hb_se_cove_lamp", "furn_wood_streetlamp", 69, 67, 0, 1, 1, db)

	# South Port Arch Flanking Waiting Benches & Promenade Entrance Lanterns
	_place_harbor_prop(tm, "hb_arch_bench_w", "furn_garden_bench", 51, 70, 0, 2, 1, db)
	_place_harbor_prop(tm, "hb_arch_bench_e", "furn_garden_bench", 60, 70, 0, 2, 1, db)
	_place_harbor_prop(tm, "hb_prom_lamp_w", "furn_wood_streetlamp", 53, 71, 0, 1, 1, db)
	_place_harbor_prop(tm, "hb_prom_lamp_e", "furn_wood_streetlamp", 59, 71, 0, 1, 1, db)


static func _populate_harbor_flora(tm: IsleTileMapScript) -> void:
	# Curated Alpine Pines on North/West foothills & waterfall banks
	var pine_spots: Array[Vector2i] = [
		Vector2i(19, 25), Vector2i(21, 29), Vector2i(20, 35), Vector2i(22, 41),
		Vector2i(19, 48), Vector2i(22, 53), Vector2i(24, 61), Vector2i(23, 66),
		Vector2i(36, 22), Vector2i(41, 20), Vector2i(46, 23), Vector2i(52, 21),
		Vector2i(58, 22), Vector2i(64, 21), Vector2i(71, 22), Vector2i(38, 27),
		Vector2i(51, 28), Vector2i(57, 29), Vector2i(27, 45), Vector2i(32, 49),
	]
	for i in range(pine_spots.size()):
		var c := pine_spots[i]
		if _can_place_flora_tree(tm, c):
			tm.add_placement({
				"id": "hb_pine_%02d" % i,
				"kind": "cedar_tree",
				"def_id": "cedar_tree",
				"cx": c.x,
				"cz": c.y,
				"w": 1,
				"h": 1,
				"blocking": true,
				"meta": {"stage": 4, "harbor_builtin": true},
			})

	# Warm Broadleaf Oaks framing the meadow clearings & NE garden
	var oak_spots: Array[Vector2i] = [
		Vector2i(40, 52), Vector2i(44, 65), Vector2i(38, 67), Vector2i(29, 66),
		Vector2i(48, 67), Vector2i(66, 63), Vector2i(69, 53), Vector2i(50, 50),
		Vector2i(74, 38), Vector2i(64, 29), Vector2i(55, 36), Vector2i(40, 46),
	]
	for i in range(oak_spots.size()):
		var c := oak_spots[i]
		if _can_place_flora_tree(tm, c):
			tm.add_placement({
				"id": "hb_oak_%02d" % i,
				"kind": "hardwood_tree",
				"def_id": "hardwood_tree",
				"cx": c.x,
				"cz": c.y,
				"w": 1,
				"h": 1,
				"blocking": true,
				"meta": {"stage": 4, "harbor_builtin": true},
			})

	# Coastal Palm Trees along South & East sandy beaches
	var palm_spots: Array[Vector2i] = [
		Vector2i(26, 71), Vector2i(34, 72), Vector2i(43, 72),
		Vector2i(67, 72), Vector2i(76, 68), Vector2i(78, 52), Vector2i(77, 40),
	]
	for i in range(palm_spots.size()):
		var c := palm_spots[i]
		if IsleTileMapScript.in_bounds(c.x, c.y) and tm.get_ground(c.x, c.y) == IsleTileMapScript.Ground.BEACH \
			and not is_harbor_no_place_cell(c.x, c.y) and tm.get_any_placement_at(c.x, c.y).is_empty():
			tm.add_placement({
				"id": "hb_palm_%02d" % i,
				"kind": "palm_tree",
				"def_id": "palm_tree",
				"cx": c.x,
				"cz": c.y,
				"w": 1,
				"h": 1,
				"blocking": true,
				"meta": {"stage": 4, "harbor_builtin": true},
			})

	# Curated Wildflower Clusters bordering the Plaza, Campfire Meadow, NE Tea Garden & East Outlook
	var flower_specs: Array[Array] = [
		[49, 56, "hyacinth", "blue"], [49, 57, "hyacinth", "white"], [50, 55, "cosmos", "yellow"],
		[62, 56, "hyacinth", "blue"], [63, 57, "lily", "white"], [62, 63, "cosmos", "pink"],
		[49, 64, "tulip", "yellow"], [50, 65, "cosmos", "white"],
		[34, 56, "cosmos", "yellow"], [36, 63, "tulip", "red"], [33, 64, "cosmos", "white"],
		[71, 56, "lily", "white"], [73, 63, "hyacinth", "blue"], [76, 61, "cosmos", "yellow"],
		[67, 31, "rose", "pink"], [73, 31, "lily", "white"], [72, 35, "hyacinth", "purple"],
		[28, 39, "hyacinth", "blue"], [33, 39, "lily", "white"],
	]
	for i in range(flower_specs.size()):
		var fs: Array = flower_specs[i]
		var fx := int(fs[0])
		var fz := int(fs[1])
		if IsleTileMapScript.in_bounds(fx, fz) and tm.get_ground(fx, fz) == IsleTileMapScript.Ground.GRASS \
			and tm.get_path(fx, fz) == IsleTileMapScript.PathKind.NONE \
			and not is_harbor_no_place_cell(fx, fz) and tm.get_any_placement_at(fx, fz).is_empty():
			tm.add_placement({
				"id": "hb_flower_%02d" % i,
				"kind": "flower",
				"def_id": "flower_%s_%s" % [String(fs[2]), String(fs[3])],
				"species": String(fs[2]),
				"color": String(fs[3]),
				"cx": fx,
				"cz": fz,
				"w": 1,
				"h": 1,
				"blocking": false,
				"meta": {"stage": 3, "harbor_builtin": true},
			})


static func _can_place_flora_tree(tm: IsleTileMapScript, c: Vector2i) -> bool:
	if not IsleTileMapScript.in_bounds(c.x, c.y):
		return false
	if is_harbor_no_place_cell(c.x, c.y):
		return false
	if tm.get_ground(c.x, c.y) != IsleTileMapScript.Ground.GRASS:
		return false
	if tm.get_path(c.x, c.y) != IsleTileMapScript.PathKind.NONE:
		return false
	if not tm.get_any_placement_at(c.x, c.y).is_empty():
		return false
	if tm.is_bridge_or_abutment_cell(c.x, c.y) or tm.is_ramp_or_approach_cell(c.x, c.y):
		return false
	return true
