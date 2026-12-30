extends RefCounted
class_name IsleInteriorSpecs
## Pure static RoomShellBuilder specification & 0.5m-mask generator for MaiValley ACNH 3D interiors.
## Scales cleanly across M3 (Tent + 6-Room House), M4 (10 Villager Houses), and M5 (Tailor/Store).

const Cabin = preload("res://scripts/isle/facilities/isle_cabin.gd")
const IsleRoomLayoutScript = preload("res://scripts/isle/world/isle_room_layout.gd")
static func _rsb() -> Script: return load("res://scripts/room_shell_builder.gd") as Script

const FLOOR_LAYING_KEYS: Array[String] = ["planks", "chevron", "basket", "stone", "check", "diamond"]

const DEFAULT_THEME_BY_ROOM := {
	"main": "oak_warm",
	"back": "butter_moss",
	"left": "blush_walnut",
	"right": "sage_teal",
	"upstairs": "lavender_conservatory",
	"upstairs_left": "blush_walnut",
	"upstairs_right": "sage_teal",
	"basement": "navy_library",
}

const ROOM_LABELS_ZH := {
	"main": "主厅",
	"back": "后室",
	"left": "左室",
	"right": "右室",
	"upstairs": "二楼",
	"upstairs_left": "二楼左室",
	"upstairs_right": "二楼右室",
	"basement": "地下室",
}


static func canonical_home_site_id(home_id: String) -> String:
	var hid := home_id.strip_edges()
	if hid.is_empty() or hid == "home_clover":
		return "home:player"
	return "home:" + hid


static func is_player_home_site(site_id: String) -> bool:
	var s := site_id.strip_edges()
	if s == "home:player":
		return true
	if s.begins_with("home:"):
		return not s.trim_prefix("home:").is_empty()
	return false


static func home_id_from_site_id(site_id: String) -> String:
	var s := site_id.strip_edges()
	if s == "home:player":
		return "home_clover"
	if s.begins_with("home:"):
		return s.trim_prefix("home:")
	return ""


static func resolve_room_party_wall_sides(
	site_id: String,
	room_id: String,
	bp_rooms: Dictionary,
	party_left: bool,
	party_right: bool
) -> Array[String]:
	## Maps building-level exterior party walls (`connect_left` / `connect_right`) to the exact
	## interior room wall(s) that physically share that boundary wall (basement is underground -> []).
	var out: Array[String] = []
	if not party_left and not party_right:
		return out
	if is_player_home_site(site_id):
		match room_id:
			"basement", "back":
				return out
			"left", "upstairs_left":
				if party_left:
					out.append("left")
			"right", "upstairs_right":
				if party_right:
					out.append("right")
			"main":
				if party_left and not bp_rooms.has("left"):
					out.append("left")
				if party_right and not bp_rooms.has("right"):
					out.append("right")
			"upstairs":
				if party_left and not bp_rooms.has("upstairs_left"):
					out.append("left")
				if party_right and not bp_rooms.has("upstairs_right"):
					out.append("right")
		return out
	if party_left:
		out.append("left")
	if party_right:
		out.append("right")
	return out


static func _strip_party_wall_windows(raw_wins: Array, party_sides: Array[String]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for wv in raw_wins:
		if not (wv is Dictionary):
			continue
		var wd := (wv as Dictionary).duplicate(true)
		var wall_s := String(wd.get("wall", "back")).strip_edges().to_lower()
		if party_sides.has(wall_s):
			continue
		out.append(wd)
	return out


static func room_spec_from_blueprint(
	bp_raw: Dictionary,
	room_id: String,
	room_runtime_data: Dictionary = {},
	title_override: String = "",
	party_walls: Dictionary = {},
	site_id_override: String = "home:player"
) -> Dictionary:
	## Authoritative blueprint -> RoomShellBuilder spec generator for Player Home.
	## Drives BOTH live indoor rendering AND renovation conflict preview so Preview == Built == Reloaded!
	var eff_site_id := site_id_override.strip_edges()
	if eff_site_id.is_empty():
		eff_site_id = "home:player"
	var is_tent := bool(bp_raw.get("is_tent", false))
	if is_tent:
		return {
			"site_id": eff_site_id,
			"room_id": "main",
			"style": "camp_tent",
			"title_zh": title_override if not title_override.is_empty() else "我的露营帐篷",
			"width_m": 10.4,
			"depth_m": 8.0,
			"wall_height_m": 5.0,
			"door_x": 0.0,
			"front_exit": true,
			"exit_side": "front",
			"theme": "oak_warm",
			"camera_ortho_h": 12.2,
			"camera_zoom": 1.0,
			"camera_peek_limit": 12.0,
			"editable": true,
			"windows": [],
			"links": [],
		}

	var bp_rooms: Dictionary = bp_raw.get("rooms", {}) as Dictionary if bp_raw.get("rooms") is Dictionary else {}
	var rid := room_id if bp_rooms.has(room_id) else "main"
	var r_bp: Dictionary = bp_rooms.get(rid, {}) as Dictionary if bp_rooms.get(rid) is Dictionary else {}
	var w_m := clampf(float(r_bp.get("width_m", 13.2)), 8.0, 24.0)
	var d_m := clampf(float(r_bp.get("depth_m", 9.8)), 6.5, 17.0)
	var def_wh_s := 6.3 if w_m >= 20.0 else (6.1 if w_m >= 18.0 else (5.9 if w_m >= 15.0 else 5.6))
	var wh_m := clampf(float(r_bp.get("wall_height_m", def_wh_s)), 5.0, 6.6)
	var stair_side := String(bp_raw.get("stair_side", "right"))
	if stair_side not in ["left", "right"]:
		stair_side = "right"

	# Theme / floor pattern: prefer live room runtime overrides when present, else blueprint default
	var theme_id := String(room_runtime_data.get("theme", r_bp.get("theme", "")))
	if theme_id.is_empty() or not _rsb().has_theme_id(theme_id):
		theme_id = String(DEFAULT_THEME_BY_ROOM.get(rid, "oak_warm"))
	var floor_pat := int(room_runtime_data.get("floor_pattern", r_bp.get("floor_pattern", -1)))

	var finishes: Dictionary = {}
	if r_bp.get("finishes") is Dictionary:
		finishes = (r_bp["finishes"] as Dictionary).duplicate(true)
	if floor_pat >= 0 and floor_pat < FLOOR_LAYING_KEYS.size():
		finishes["laying"] = FLOOR_LAYING_KEYS[floor_pat]

	var garden_door := (rid in ["left", "right"]) and bool(r_bp.get("garden_door", false))
	var has_outdoor_exit := (rid == "main") or garden_door
	var front_wing: Dictionary = {"min_x": -2.2, "max_x": 2.2, "depth_m": 1.4} if rid == "main" else {}

	# Build real carved room_doors + links from blueprint connections graph!
	var conns: Array = bp_raw.get("connections", []) as Array if bp_raw.get("connections") is Array else []
	var links: Array[Dictionary] = []
	var room_doors: Array[Dictionary] = []
	var used_door_sides := {}

	var base_spec_for_door := {"width_m": w_m, "depth_m": d_m}

	for cv in conns:
		if not (cv is Dictionary):
			continue
		var cd := cv as Dictionary
		var a := String(cd.get("a", ""))
		var b := String(cd.get("b", ""))
		if a != rid and b != rid:
			continue
		var other := b if a == rid else a
		if not bp_rooms.has(other):
			continue
		var ckind := String(cd.get("kind", "door"))
		var my_side := String(cd.get("side_a", "")) if a == rid else String(cd.get("side_b", ""))
		var other_side := String(cd.get("side_b", "")) if a == rid else String(cd.get("side_a", ""))
		var lbl := String(ROOM_LABELS_ZH.get(other, other))

		if ckind == "stairs":
			var is_up_edge := (rid == "main" and other == "upstairs") or (rid == "upstairs" and other == "main")
			var on_right := (stair_side == "right") if is_up_edge else (stair_side == "left")
			var sx := (w_m * 0.5 - 2.0) if on_right else (-w_m * 0.5 + 0.2)
			var entry_k := "stairs"
			if rid == "upstairs" and other == "main":
				entry_k = "upstairs"
			elif (rid == "basement" and other == "main") or other == "basement":
				entry_k = "basement"
			links.append({
				"target_room": other,
				"label": lbl,
				"rect": Rect2(sx, -d_m * 0.5, 1.8, 1.2),
				"entry": entry_k,
				"stair_side": "right" if on_right else "left",
			})
		else:
			if my_side.is_empty():
				if other == "back":
					my_side = "back"
				elif other in ["left", "upstairs_left"]:
					my_side = "left"
				elif other in ["right", "upstairs_right"]:
					my_side = "right"
				elif rid == "back" and other == "main":
					my_side = "front"
				elif rid in ["left", "upstairs_left"]:
					my_side = "right"
				else:
					my_side = "left"
			var entry_dir := "front"
			match other_side:
				"back": entry_dir = "north"
				"front": entry_dir = "south"
				"left": entry_dir = "west"
				"right": entry_dir = "east"
				_:
					if my_side == "back":
						entry_dir = "south"
					elif my_side == "front":
						entry_dir = "north"
					elif my_side == "left":
						entry_dir = "east"
					else:
						entry_dir = "west"

			if my_side == "front":
				links.append({
					"target_room": other,
					"label": lbl,
					"rect": Rect2(-1.2, d_m * 0.5 - 1.1, 2.4, 1.1),
					"entry": entry_dir,
				})
			elif my_side in ["left", "right", "back"]:
				if not used_door_sides.has(my_side):
					used_door_sides[my_side] = true
					room_doors.append({"side": my_side, "target": other})
				var center: Vector3 = _rsb().room_door_center(base_spec_for_door, my_side)
				var foot: Vector3 = _rsb().room_door_foot(base_spec_for_door, my_side)
				var lrect: Rect2
				if my_side == "back":
					lrect = Rect2(-1.1, -d_m * 0.5, 2.2, 1.15)
				elif my_side == "left":
					lrect = Rect2(-w_m * 0.5, foot.z - 1.0, 1.05, 2.0)
				else:
					lrect = Rect2(w_m * 0.5 - 1.05, foot.z - 1.0, 1.05, 2.0)
				links.append({
					"target_room": other,
					"label": lbl,
					"rect": lrect,
					"entry": entry_dir,
					"door_box": AABB(center + Vector3(-1.3, 0.0, -0.2), Vector3(2.6, 3.7, 2.2)),
				})

	# Party-wall sides for this room: suppress exterior windows on shared walls & expose alcove hints!
	var party_sides := resolve_room_party_wall_sides(
		eff_site_id,
		rid,
		bp_rooms,
		bool(party_walls.get("left", false)),
		bool(party_walls.get("right", false))
	)

	# Windows: omit any window on an exterior party wall or overlapping a room_door opening!
	var wins_clean: Array[Dictionary] = []
	var raw_wins: Array = r_bp.get("windows", []) as Array if r_bp.get("windows") is Array else []
	for wv in raw_wins:
		if not (wv is Dictionary):
			continue
		var wd := (wv as Dictionary).duplicate(true)
		var wall_s := String(wd.get("wall", "back")).strip_edges().to_lower()
		if party_sides.has(wall_s):
			continue
		var off := float(wd.get("offset", 0.0))
		if wall_s == "back" and used_door_sides.has("back") and absf(off) < 1.9:
			continue
		if wall_s in ["left", "right"] and used_door_sides.has(wall_s) and absf(off - 1.0) < 1.8:
			continue
		wins_clean.append(wd)

	var ortho_h := clampf(maxf(w_m * 0.92, d_m * 1.38) + 2.2, 12.6, 21.5)
	var lbl_room := String(ROOM_LABELS_ZH.get(rid, rid))
	var spec := {
		"site_id": eff_site_id,
		"room_id": rid,
		"style": "house_room",
		"title_zh": title_override if not title_override.is_empty() else ("我的家 · " + lbl_room),
		"width_m": w_m,
		"depth_m": d_m,
		"wall_height_m": wh_m,
		"door_x": 0.0,
		"front_exit": has_outdoor_exit or (rid == "back"),
		"garden_exit": garden_door,
		"exit_side": "front" if has_outdoor_exit else "none",
		"theme": theme_id,
		"camera_ortho_h": ortho_h,
		"camera_zoom": 1.0,
		"camera_peek_limit": 14.0,
		"editable": true,
		"windows": wins_clean,
		"links": links,
		"stair_side": stair_side,
	}
	if not front_wing.is_empty():
		spec["front_wing"] = front_wing
	if not room_doors.is_empty():
		spec["room_doors"] = room_doors
	if not party_sides.is_empty():
		spec["party_wall_sides"] = party_sides
	if not finishes.is_empty():
		spec["finishes"] = finishes
	var part_v: Variant = r_bp.get("partition", {})
	if part_v is Dictionary and bool((part_v as Dictionary).get("enabled", false)):
		spec["partition"] = {
			"x": float((part_v as Dictionary).get("x", 0.0)),
			"end_z": float((part_v as Dictionary).get("end_z", -1.0)),
			"return_m": float((part_v as Dictionary).get("return_m", 0.0)),
		}
	return spec


static func site_room_spec(site_id: String, room_id: String, ctx: Dictionary = {}) -> Dictionary:
	## Builds a RoomShellBuilder-compatible spec dictionary for the requested site & room.
	var home_stage := int(ctx.get("home_stage", 0))
	var rooms_dict: Dictionary = ctx.get("rooms", {}) as Dictionary
	var room_data: Dictionary = rooms_dict.get(room_id, {}) as Dictionary
	var unlocked: Array = ctx.get("unlocked_rooms", ["main"]) as Array

	var theme_id := String(room_data.get("theme", ""))
	if theme_id.is_empty() or not _rsb().has_theme_id(theme_id):
		theme_id = String(DEFAULT_THEME_BY_ROOM.get(room_id, "oak_warm"))
	var floor_pat := int(room_data.get("floor_pattern", -1))

	# Blueprint-driven Player Home (supports custom room sizes, partitions, carved room_doors & 2F annexes!)
	var pw_ctx: Dictionary = ctx.get("party_walls", {}) as Dictionary if ctx.get("party_walls") is Dictionary else {}
	var party_l := bool(ctx.get("party_wall_left", pw_ctx.get("left", false)))
	var party_r := bool(ctx.get("party_wall_right", pw_ctx.get("right", false)))
	if is_player_home_site(site_id) and ctx.get("blueprint") is Dictionary and not (ctx["blueprint"] as Dictionary).is_empty():
		var bp_dict := ctx["blueprint"] as Dictionary
		return room_spec_from_blueprint(bp_dict, room_id, room_data, String(ctx.get("title_zh", "")), {"left": party_l, "right": party_r}, site_id)

	# Player Camping Tent (Stage 0): Spacious A-Frame Canvas Interior comfortably scaled to 2.875m residents!
	if is_player_home_site(site_id) and home_stage <= 0:
		return {
			"site_id": site_id,
			"room_id": "main",
			"style": "camp_tent",
			"title_zh": String(ctx.get("title_zh", "我的露营帐篷")),
			"width_m": 10.4,
			"depth_m": 8.0,
			"wall_height_m": 5.0,
			"door_x": 0.0,
			"front_exit": true,
			"theme": "oak_warm",
			"camera_ortho_h": 12.2,
			"camera_zoom": 1.0,
			"camera_peek_limit": 12.0,
			"editable": true,
			"windows": [],
			"links": [],
		}

	# Unified Partner Cabin (搭档小屋):
	# - main: 前厅柜台 (16m x 14m) with left door -> 家具出售区, right 1st door -> 服装出售区,
	#   right 2nd door -> 工具与杂货出售区, and back-center staircase -> 二楼 搭档生活区.
	# - left / clothes / right: equal spacious 26m x 20m sales wings.
	# - upstairs: 14m x 10m partner living quarters.
	if site_id == Cabin.SITE:
		var rid := room_id if Cabin.TITLES.has(room_id) else "main"
		var w_m := 16.0
		var d_m := 14.0
		var wh_m := 6.0
		var ortho_h := 16.8
		var c_theme := "oak_warm"
		var front_exit := (rid == "main")
		var front_wing: Dictionary = {"min_x": -2.2, "max_x": 2.2, "depth_m": 1.4} if rid == "main" else {}
		var windows: Array[Dictionary] = []
		var room_doors: Array[Dictionary] = []
		var links: Array[Dictionary] = []

		match rid:
			"main":
				w_m = 16.0; d_m = 18.0; wh_m = 6.0; ortho_h = 18.2; c_theme = "oak_warm"
				room_doors = [
					{"side": "left", "target": "left", "z": -1.80},
					{"side": "right", "target": "clothes", "z": 2.55},
					{"side": "right", "target": "right", "z": -6.65},
				]
			"left":
				w_m = 26.0; d_m = 20.0; wh_m = 6.2; ortho_h = 20.5; c_theme = "oak_warm"
				windows = [{"wall": "back", "offset": -5.5, "y": 2.82}, {"wall": "back", "offset": 5.5, "y": 2.82}]
				room_doors = [{"side": "right", "target": "main", "z": 0.35}]
			"clothes":
				w_m = 26.0; d_m = 20.0; wh_m = 6.2; ortho_h = 20.5; c_theme = "blush_walnut"
				windows = [{"wall": "back", "offset": -5.5, "y": 2.82}, {"wall": "back", "offset": 5.5, "y": 2.82}]
				room_doors = [{"side": "left", "target": "main", "z": 0.35}]
			"right":
				w_m = 26.0; d_m = 20.0; wh_m = 6.2; ortho_h = 20.5; c_theme = "sage_teal"
				windows = [{"wall": "back", "offset": -5.5, "y": 2.82}, {"wall": "back", "offset": 5.5, "y": 2.82}]
				room_doors = [{"side": "left", "target": "main", "z": 0.35}]
			"upstairs":
				w_m = 14.0; d_m = 10.0; wh_m = 5.6; ortho_h = 15.2; c_theme = "lavender_conservatory"
				windows = [{"wall": "back", "offset": -4.2, "y": 2.82}, {"wall": "back", "offset": 4.2, "y": 2.82}]

		var c_spec := {
			"site_id": Cabin.SITE,
			"room_id": rid,
			"style": "house_room",
			"title_zh": String(Cabin.TITLES[rid]),
			"width_m": w_m,
			"depth_m": d_m,
			"wall_height_m": wh_m,
			"door_x": 0.0,
			"front_exit": front_exit,
			"exit_side": "front" if front_exit else "none",
			"theme": c_theme,
			"camera_ortho_h": ortho_h,
			"camera_zoom": 1.0,
			"camera_peek_limit": 14.0,
			"editable": false,
			"windows": windows,
			"room_doors": room_doors,
			"stair_side": "center",
			"links": links,
		}
		if not front_wing.is_empty():
			c_spec["front_wing"] = front_wing

		for d_item in room_doors:
			var d_side := String(d_item["side"])
			var d_target := String(d_item["target"])
			var center = _rsb().room_door_center_for(c_spec, d_item)
			var foot = _rsb().room_door_foot_for(c_spec, d_item)
			var entry_k := "west"
			if rid == "main":
				entry_k = "east" if d_side == "left" else "west"
			elif rid == "left":
				entry_k = "west_cabin"
			elif rid == "clothes":
				entry_k = "east_front"
			elif rid == "right":
				entry_k = "east_back"
			var lrect := Rect2(-w_m * 0.5, foot.z - 1.0, 1.15, 2.0) if d_side == "left" else Rect2(w_m * 0.5 - 1.15, foot.z - 1.0, 1.15, 2.0)
			links.append({
				"target_room": d_target,
				"label": "进入：%s" % String(Cabin.TITLES[d_target]),
				"rect": lrect,
				"entry": entry_k,
				"door_box": AABB(center + Vector3(-1.3, 0.0, -0.2), Vector3(2.6, 3.7, 2.2)),
			})

		if rid == "main":
			var st_r := Rect2(-2.15, -d_m * 0.5 + 0.15, 4.30, 1.70)
			c_spec["stairs"] = {"target": "upstairs", "down": false, "dir": 1.0, "rect": st_r}
			links.append({
				"target_room": "upstairs",
				"label": "上楼",
				"rect": Rect2(st_r.position.x + 0.15, -d_m * 0.5, st_r.size.x - 0.30, st_r.size.y - 0.05),
				"entry": "stairs",
				"stair_side": "center",
				"door_box": AABB(Vector3(st_r.position.x, 0.0, st_r.position.y), Vector3(st_r.size.x, 2.85, st_r.size.y + 0.15)),
			})
		elif rid == "upstairs":
			var st_u := Rect2(-1.95, -d_m * 0.5 + 0.15, 3.90, 1.60)
			c_spec["stairs"] = {"target": "main", "down": true, "dir": 1.0, "rect": st_u}
			links.append({
				"target_room": "main",
				"label": "下楼",
				"rect": Rect2(st_u.position.x + 0.20, -d_m * 0.5, st_u.size.x - 0.40, st_u.size.y - 0.10),
				"entry": "upstairs",
				"stair_side": "center",
				"door_box": AABB(Vector3(st_u.position.x, 0.0, st_u.position.y), Vector3(st_u.size.x, 2.35, st_u.size.y + 0.10)),
			})
		return c_spec

	# Player House (Stages 1..7) — 6 Spacious Enterable Rooms!
	if is_player_home_site(site_id):
		var w_m := 13.0
		var d_m := 9.6
		var wh_m := 5.7
		var ortho_h := 14.6
		var cam_zoom := 1.0
		var links: Array[Dictionary] = []
		var front_exit := (room_id == "main")
		var front_wing: Dictionary = {}
		var side_doors: Dictionary = {}
		var windows: Array[Dictionary] = []

		if room_id == "main":
			if home_stage >= 2:
				w_m = 16.0; d_m = 11.6; wh_m = 6.0; ortho_h = 16.8; cam_zoom = 1.0
			front_wing = {"min_x": -2.2, "max_x": 2.2, "depth_m": 1.4}
			windows = [
				{"wall": "back", "offset": -w_m * 0.28, "y": 2.82},
				{"wall": "back", "offset": w_m * 0.28, "y": 2.82},
			]
			if unlocked.has("back"):
				links.append({"target_room": "back", "label": "后室", "rect": Rect2(-1.1, -d_m * 0.5, 2.2, 1.0), "entry": "south"})
			if unlocked.has("left"):
				side_doors["left"] = {"target": "left"}
				links.append({"target_room": "left", "label": "左室", "rect": Rect2(-w_m * 0.5, -0.6, 1.0, 2.0), "entry": "east"})
			if unlocked.has("right"):
				side_doors["right"] = {"target": "right"}
				links.append({"target_room": "right", "label": "右室", "rect": Rect2(w_m * 0.5 - 1.0, -0.6, 1.0, 2.0), "entry": "west"})
			if unlocked.has("upstairs"):
				links.append({"target_room": "upstairs", "label": "二楼", "rect": Rect2(w_m * 0.5 - 2.0, -d_m * 0.5, 1.8, 1.2), "entry": "stairs"})
			if unlocked.has("basement"):
				links.append({"target_room": "basement", "label": "地下室", "rect": Rect2(-w_m * 0.5 + 0.2, -d_m * 0.5, 1.8, 1.2), "entry": "basement"})
		elif room_id == "back":
			w_m = 12.6; d_m = 9.4; wh_m = 5.6; ortho_h = 14.2; cam_zoom = 1.0
			front_exit = true
			windows = [{"wall": "back", "offset": 0.0, "y": 2.82}]
			links.append({"target_room": "main", "label": "主厅", "rect": Rect2(-1.2, d_m * 0.5 - 1.1, 2.4, 1.1), "entry": "north"})
		elif room_id == "left":
			w_m = 12.6
			d_m = 9.4
			wh_m = 5.6
			ortho_h = 14.2
			cam_zoom = 1.0
			side_doors["right"] = {"target": "main"}
			windows = [{"wall": "back", "offset": -2.4, "y": 2.82}, {"wall": "back", "offset": 2.4, "y": 2.82}]
			links.append({"target_room": "main", "label": "主厅", "rect": Rect2(w_m * 0.5 - 1.0, -0.6, 1.0, 2.0), "entry": "west"})
		elif room_id == "right":
			w_m = 12.6
			d_m = 9.4
			wh_m = 5.6
			ortho_h = 14.2
			cam_zoom = 1.0
			side_doors["left"] = {"target": "main"}
			windows = [{"wall": "back", "offset": -2.4, "y": 2.82}, {"wall": "back", "offset": 2.4, "y": 2.82}]
			links.append({"target_room": "main", "label": "主厅", "rect": Rect2(-w_m * 0.5, -0.6, 1.0, 2.0), "entry": "east"})
		elif room_id == "upstairs":
			w_m = 16.0; d_m = 10.8; wh_m = 5.9; ortho_h = 16.2; cam_zoom = 1.0
			windows = [{"wall": "back", "offset": -3.8, "y": 2.90}, {"wall": "back", "offset": 3.8, "y": 2.90}]
			links.append({"target_room": "main", "label": "主厅", "rect": Rect2(w_m * 0.5 - 2.0, -d_m * 0.5, 1.8, 1.2), "entry": "upstairs"})
		elif room_id == "basement":
			w_m = 16.0; d_m = 10.8; wh_m = 5.6; ortho_h = 16.2; cam_zoom = 1.0
			windows = [] # Cozy candle-lit cellar!
			links.append({"target_room": "main", "label": "主厅", "rect": Rect2(-w_m * 0.5 + 0.2, -d_m * 0.5, 1.8, 1.2), "entry": "basement"})

		var leg_rooms_map := {}
		for u_r in unlocked:
			leg_rooms_map[String(u_r)] = true
		var leg_party_sides := resolve_room_party_wall_sides(site_id, room_id, leg_rooms_map, party_l, party_r)
		windows = _strip_party_wall_windows(windows, leg_party_sides)
		var spec := {
			"site_id": site_id,
			"room_id": room_id,
			"style": "house_room",
			"title_zh": String(ctx.get("title_zh", "我的家")),
			"width_m": w_m,
			"depth_m": d_m,
			"wall_height_m": wh_m,
			"door_x": 0.0,
			"front_exit": front_exit,
			"theme": theme_id,
			"camera_ortho_h": ortho_h,
			"camera_zoom": cam_zoom,
			"camera_peek_limit": 14.0,
			"editable": true,
			"windows": windows,
			"links": links,
		}
		if not leg_party_sides.is_empty():
			spec["party_wall_sides"] = leg_party_sides
		if not front_wing.is_empty():
			spec["front_wing"] = front_wing
		if not side_doors.is_empty():
			spec["side_doors"] = side_doors
		if floor_pat >= 0 and floor_pat < FLOOR_LAYING_KEYS.size():
			spec["finishes"] = {"laying": FLOOR_LAYING_KEYS[floor_pat]}
		return spec

	# M5 云锦衣坊 3D Interior (`tailor_shop`, spacious 13.2m x 9.2m x 5.1m)
	if site_id == "tailor_shop":
		return {
			"site_id": "tailor_shop",
			"room_id": "main",
			"style": "house_room",
			"title_zh": "云锦衣坊",
			"width_m": 13.2,
			"depth_m": 9.2,
			"wall_height_m": 5.1,
			"door_x": 0.0,
			"front_exit": true,
			"theme": "blush_walnut",
			"floor_zones": [{"theme": "lavender_conservatory", "rect": [-3.0, -1.8, 6.0, 3.8]}],
			"camera_ortho_h": 13.8,
			"camera_zoom": 1.0,
			"camera_peek_limit": 14.0,
			"editable": false,
			"windows": [
				{"wall": "back", "offset": -3.4, "y": 2.55},
				{"wall": "back", "offset": 3.4, "y": 2.55},
			],
			"links": [],
		}

	# M5 杂货铺 T2 3D Interior (`shop_t2`, spacious 14.8m x 10.2m x 5.2m)
	if site_id == "shop_t2":
		return {
			"site_id": "shop_t2",
			"room_id": "main",
			"style": "house_room",
			"title_zh": "杂货铺",
			"width_m": 14.8,
			"depth_m": 10.2,
			"wall_height_m": 5.2,
			"door_x": 0.0,
			"front_exit": true,
			"theme": "terracotta_bakery",
			"floor_zones": [{"theme": "oak_warm", "rect": [-5.2, -4.0, 10.4, 3.8]}],
			"camera_ortho_h": 15.2,
			"camera_zoom": 1.0,
			"camera_peek_limit": 14.0,
			"editable": false,
			"windows": [
				{"wall": "back", "offset": -3.8, "y": 2.65},
				{"wall": "back", "offset": 3.8, "y": 2.65},
			],
			"links": [],
		}

	# M7 / Harbor Phase 5 潮音咖啡馆 3D Interior (`cafe_shop`)
	if site_id == "cafe_shop":
		var cw_m := maxf(13.2, float(ctx.get("width_m", 13.2)))
		var cd_m := maxf(9.2, float(ctx.get("depth_m", 9.2)))
		var ch_m := maxf(5.1, float(ctx.get("wall_height_m", 5.1)))
		var ctitle := String(ctx.get("title_zh", "潮音咖啡角")).strip_edges()
		if ctitle.is_empty():
			ctitle = "潮音咖啡角"
		var raw_theme := String(ctx.get("theme", "oak_warm")).strip_edges()
		var is_spacious_harbor := cw_m >= 18.0 or raw_theme == "walnut_cafe"
		var base_theme := raw_theme
		if base_theme.is_empty() or not _rsb().has_theme_id(base_theme):
			base_theme = "oak_warm"
		if is_spacious_harbor:
			var is_grand_harbor := cw_m >= 24.0
			var ortho_h := 20.5 if is_grand_harbor else clampf(maxf(cw_m * 0.92, cd_m * 1.38) + 2.0, 13.8, 21.2)
			var harbor_floor_zones: Array = [
				{"theme": "terracotta_bakery", "rect": [-5.2, -cd_m * 0.5 + 0.3, 10.4, 4.4]},
				{"theme": "terracotta_bakery", "rect": [5.8, -cd_m * 0.5 + 0.5, 6.8, 7.6]},
			] if is_grand_harbor else [
				{"theme": "terracotta_bakery", "rect": [-4.4, -cd_m * 0.5 + 0.3, 8.8, 3.6]},
				{"theme": "terracotta_bakery", "rect": [4.2, -cd_m * 0.5 + 0.5, 4.9, 5.2]},
			]
			var harbor_windows: Array = [
				{"wall": "back", "offset": -10.8, "y": 2.75},
				{"wall": "back", "offset": -7.4, "y": 2.75},
				{"wall": "back", "offset": 7.4, "y": 2.75},
				{"wall": "back", "offset": 10.8, "y": 2.75},
				{"wall": "left", "offset": -5.6, "y": 2.75},
				{"wall": "left", "offset": 0.0, "y": 2.75},
				{"wall": "left", "offset": 5.6, "y": 2.75},
				{"wall": "right", "offset": -5.6, "y": 2.75},
				{"wall": "right", "offset": 0.0, "y": 2.75},
				{"wall": "right", "offset": 5.6, "y": 2.75},
			] if is_grand_harbor else [
				{"wall": "back", "offset": -5.8, "y": 2.65},
				{"wall": "back", "offset": 5.8, "y": 2.65},
				{"wall": "left", "offset": -2.0, "y": 2.65},
				{"wall": "left", "offset": 2.2, "y": 2.65},
				{"wall": "right", "offset": -2.0, "y": 2.65},
				{"wall": "right", "offset": 2.2, "y": 2.65},
			]
			return {
				"site_id": "cafe_shop",
				"room_id": "main",
				"style": "house_room",
				"title_zh": ctitle,
				"width_m": cw_m,
				"depth_m": cd_m,
				"wall_height_m": ch_m,
				"door_x": 0.0,
				"front_exit": true,
				"theme": base_theme,
				"cafe_theme": raw_theme if not raw_theme.is_empty() else "walnut_cafe",
				"wall_zones": {
					"back_left": "blush_walnut",
					"back_center": "blush_walnut",
					"back_right": "blush_walnut",
					"left": "butter_moss",
					"right": "butter_moss",
				},
				"floor_zones": harbor_floor_zones,
				"finishes": {
					"paper": "wall_cream",
					"dado": "wood_dark",
					"trim": "wood_dark",
					"floor": "blush_walnut",
					"laying": "chevron",
				},
				"camera_ortho_h": ortho_h,
				"camera_zoom": 1.0,
				"camera_peek_limit": 16.0,
				"editable": false,
				"windows": harbor_windows,
				"links": [],
			}
		return {
			"site_id": "cafe_shop",
			"room_id": "main",
			"style": "house_room",
			"title_zh": ctitle,
			"width_m": cw_m,
			"depth_m": cd_m,
			"wall_height_m": ch_m,
			"door_x": 0.0,
			"front_exit": true,
			"theme": base_theme,
			"wall_zones": {
				"back_left": "butter_moss",
				"back_center": "butter_moss",
				"back_right": "butter_moss",
				"left": "butter_moss",
			},
			"floor_zones": [
				{"theme": "terracotta_bakery", "rect": [-4.8, -4.1, 9.6, 3.2]},
			],
			"finishes": {"laying": "chevron"},
			"camera_ortho_h": 13.8,
			"camera_zoom": 1.0,
			"camera_peek_limit": 14.0,
			"editable": false,
			"windows": [
				{"wall": "back", "offset": -3.8, "y": 2.55},
				{"wall": "back", "offset": 3.8, "y": 2.55},
			],
			"links": [],
		}

	# Generic Villager / Facility room fallback (spacious 12.4m x 9.0m x 5.5m!)
	var fw_m := maxf(12.4, float(ctx.get("width_m", 12.4)))
	var fd_m := maxf(9.0, float(ctx.get("depth_m", 9.0)))
	var gen_party_sides := resolve_room_party_wall_sides(site_id, room_id, {}, party_l, party_r)
	var gen_wins_raw: Array = ctx.get("windows", [{"wall": "back", "offset": 0.0, "y": 2.82}]) as Array if ctx.get("windows") is Array else [{"wall": "back", "offset": 0.0, "y": 2.82}]
	var gen_wins := _strip_party_wall_windows(gen_wins_raw, gen_party_sides)
	var gen_spec := {
		"site_id": site_id,
		"room_id": room_id,
		"style": "house_room",
		"title_zh": String(ctx.get("title_zh", "岛屿室内")),
		"width_m": fw_m,
		"depth_m": fd_m,
		"wall_height_m": maxf(5.5, float(ctx.get("wall_height_m", 5.5))),
		"door_x": 0.0,
		"front_exit": true,
		"theme": String(ctx.get("theme", "oak_warm")),
		"camera_ortho_h": 13.8,
		"camera_zoom": 1.0,
		"camera_peek_limit": 14.0,
		"editable": bool(ctx.get("editable", false)),
		"windows": gen_wins,
		"links": [],
	}
	if not gen_party_sides.is_empty():
		gen_spec["party_wall_sides"] = gen_party_sides
	return gen_spec


static func build_mask_info(spec: Dictionary) -> Dictionary:
	## Computes 0.5m cell walkable_mask, placeable_mask, wall_mask, exit_rect, links & spawn points.
	var w_m := float(spec.get("width_m", 9.6))
	var d_m := float(spec.get("depth_m", 7.2))
	var hx := w_m * 0.5
	var hz := d_m * 0.5
	var fz: float = _rsb().front_z(spec)
	var dx: float = _rsb().entrance_x(spec)
	var has_front_exit := bool(spec.get("front_exit", true)) and (String(spec.get("room_id", "main")) == "main" or bool(spec.get("garden_exit", false)))

	var ox := int(floor(-hx / IsleRoomLayoutScript.CELL_M))
	var oz := int(floor(-hz / IsleRoomLayoutScript.CELL_M))
	var x1 := int(ceil(hx / IsleRoomLayoutScript.CELL_M))
	var z1 := int(ceil(fz / IsleRoomLayoutScript.CELL_M))
	var mw := maxi(4, x1 - ox)
	var mh := maxi(4, z1 - oz)

	var walk_mask := PackedByteArray()
	walk_mask.resize(mw * mh)
	walk_mask.fill(0)
	var place_mask := PackedByteArray()
	place_mask.resize(mw * mh)
	place_mask.fill(0)
	var wall_mask := PackedByteArray()
	wall_mask.resize(mw * mh)
	wall_mask.fill(0)

	var exit_rect := Rect2(dx - 1.15, fz - 0.95, 2.30, 1.05) if has_front_exit else Rect2()
	var fw: Rect2 = _rsb().front_wing(spec)
	var links: Array = spec.get("links", []) as Array
	var part_rects: Array[Rect2] = []
	if spec.get("partition") is Dictionary and not (spec["partition"] as Dictionary).is_empty():
		var p_wall := spec["partition"] as Dictionary
		var px := clampf(float(p_wall.get("x", 0.0)), -hx + 1.0, hx - 1.0)
		var pend_z := clampf(float(p_wall.get("end_z", -1.5)), -hz + 0.8, hz - 1.5)
		var pturn := clampf(float(p_wall.get("return_m", 0.0)), -hx - px, hx - px)
		part_rects.append(Rect2(px - 0.34, -hz, 0.68, maxf(0.4, pend_z + hz + 0.25)))
		if absf(pturn) >= 0.25:
			var rx0 := minf(px, px + pturn)
			part_rects.append(Rect2(rx0 - 0.20, pend_z - 0.34, absf(pturn) + 0.40, 0.68))

	for iz in range(mh):
		for ix in range(mw):
			var cx2 := ox + ix
			var cz2 := oz + iz
			var wx := (float(cx2) + 0.5) * IsleRoomLayoutScript.CELL_M
			var wz := (float(cz2) + 0.5) * IsleRoomLayoutScript.CELL_M
			var in_main := (wx >= -hx + 0.35 and wx <= hx - 0.35 and wz >= -hz + 0.35 and wz <= hz - 0.35)
			var in_wing := fw.has_area() and (wx >= fw.position.x + 0.35 and wx <= fw.end.x - 0.35 and wz >= hz - 0.35 and wz <= fz - 0.35)
			if not in_main and not in_wing:
				continue
			var blocked_part := false
			for pr in part_rects:
				if pr.has_point(Vector2(wx, wz)):
					blocked_part = true
					break
			if blocked_part:
				continue
			var idx := iz * mw + ix
			walk_mask[idx] = 1
			# Back / left / right wall-mount band (shared single source of truth with renderer!)
			if in_main and IsleRoomLayoutScript.is_in_wall_band(wx, wz, hx, hz):
				wall_mask[idx] = 1
			# Keep exit mat & doorway corridors clear of blocking furniture!
			var in_door_zone := false
			if exit_rect.has_area() and exit_rect.grow(0.35).has_point(Vector2(wx, wz)):
				in_door_zone = true
			for lk_v in links:
				var lr: Rect2 = (lk_v as Dictionary).get("rect", Rect2()) as Rect2
				if lr.has_area() and lr.grow(0.35).has_point(Vector2(wx, wz)):
					in_door_zone = true
					break
			if not in_door_zone:
				place_mask[idx] = 1

	var conn_cells: Array[Vector2i] = []
	var spawn_front := Vector3(dx, 0.0, fz - 1.45) if has_front_exit else Vector3(0.0, 0.0, 0.0)
	if has_front_exit:
		conn_cells.append(IsleRoomLayoutScript.world_to_cell2(spawn_front.x, spawn_front.z))
	for lk_v in links:
		var lr: Rect2 = (lk_v as Dictionary).get("rect", Rect2()) as Rect2
		if lr.has_area():
			var c := lr.get_center()
			conn_cells.append(IsleRoomLayoutScript.world_to_cell2(c.x, c.y))
	if conn_cells.is_empty():
		conn_cells.append(IsleRoomLayoutScript.world_to_cell2(0.0, 0.0))

	return {
		"w": mw,
		"h": mh,
		"ox": ox,
		"oz": oz,
		"hx": hx,
		"hz": hz,
		"fz": fz,
		"walkable_mask": walk_mask,
		"placeable_mask": place_mask,
		"wall_mask": wall_mask,
		"exit_rect": exit_rect,
		"links": links,
		"connectivity_cells": conn_cells,
		"spawn_front": spawn_front,
		"bounds_rect": Rect2(-hx, -hz, w_m, fz + hz),
	}


static func get_spawn_pos(spec: Dictionary, mask_info: Dictionary, entry: String = "front") -> Vector3:
	var hx := float(mask_info.get("hx", 4.8))
	var hz := float(mask_info.get("hz", 3.6))
	var fz := float(mask_info.get("fz", 3.6))
	var stair_side := String(spec.get("stair_side", "right"))
	match entry:
		"north": return Vector3(0.0, 0.0, -hz + 1.35)
		"south": return Vector3(0.0, 0.0, hz - 1.35)
		"west": return Vector3(-hx + 1.35, 0.0, 0.95)
		"west_cabin": return Vector3(-hx + 1.35, 0.0, -1.04)
		"east": return Vector3(hx - 1.35, 0.0, 0.95)
		"east_front": return Vector3(hx - 1.35, 0.0, 3.31)
		"east_back": return Vector3(hx - 1.35, 0.0, -5.89)
		"upstairs", "stairs":
			if spec.get("stairs") is Dictionary and (spec["stairs"] as Dictionary).get("rect") is Rect2:
				if stair_side == "center":
					var sr_c: Rect2 = (spec["stairs"] as Dictionary)["rect"] as Rect2
					return Vector3(sr_c.get_center().x, 0.0, sr_c.end.y + 0.85)
				return _rsb().stair_foot(spec)
			if stair_side == "center":
				return Vector3(0.0, 0.0, -hz + 2.55)
			return Vector3((hx - 1.6) if stair_side == "right" else (-hx + 1.6), 0.0, -hz + 1.55)
		"basement":
			return Vector3((-hx + 1.6) if stair_side == "right" else (hx - 1.6), 0.0, -hz + 1.55)
		_:
			if bool(spec.get("front_exit", true)):
				return Vector3(_rsb().entrance_x(spec), 0.0, fz - 1.45)
			return Vector3(0.0, 0.0, 0.4)


static func theme_label_zh(theme_id: String) -> String:
	var th: Dictionary = _rsb().get_theme_by_id(theme_id)
	return String(th.get("label", "暖橡木客厅"))
