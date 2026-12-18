extends RefCounted
class_name IsleInteriorSpecs
## Pure static RoomShellBuilder specification & 0.5m-mask generator for MaiValley ACNH 3D interiors.
## Scales cleanly across M3 (Tent + 6-Room House), M4 (10 Villager Houses), and M5 (Museum/Tailor/Store).

const IsleRoomLayoutScript = preload("res://scripts/isle/world/isle_room_layout.gd")

const FLOOR_LAYING_KEYS: Array[String] = ["planks", "chevron", "basket", "stone"]

const DEFAULT_THEME_BY_ROOM := {
	"main": "oak_warm",
	"back": "butter_moss",
	"left": "blush_walnut",
	"right": "sage_teal",
	"upstairs": "lavender_conservatory",
	"basement": "navy_library",
}


static func site_room_spec(site_id: String, room_id: String, ctx: Dictionary = {}) -> Dictionary:
	## Builds a RoomShellBuilder-compatible spec dictionary for the requested site & room.
	var home_stage := int(ctx.get("home_stage", 0))
	var rooms_dict: Dictionary = ctx.get("rooms", {}) as Dictionary
	var room_data: Dictionary = rooms_dict.get(room_id, {}) as Dictionary
	var unlocked: Array = ctx.get("unlocked_rooms", ["main"]) as Array

	var theme_id := String(room_data.get("theme", ""))
	if theme_id.is_empty() or not RoomShellBuilder.has_theme_id(theme_id):
		theme_id = String(DEFAULT_THEME_BY_ROOM.get(room_id, "oak_warm"))
	var floor_pat := int(room_data.get("floor_pattern", -1))

	# Player Camping Tent (Stage 0): True A-Frame Canvas Interior via RoomShellBuilder.build_camp_tent_node!
	if site_id == "home:player" and home_stage <= 0:
		return {
			"site_id": site_id,
			"room_id": "main",
			"style": "camp_tent",
			"title_zh": "我的露营帐篷",
			"width_m": 5.4,
			"depth_m": 4.6,
			"wall_height_m": 3.15,
			"door_x": 0.0,
			"front_exit": true,
			"theme": "oak_warm",
			"camera_ortho_h": 7.6,
			"camera_zoom": 0.66,
			"camera_peek_limit": 12.0,
			"editable": true,
			"windows": [],
			"links": [],
		}

	# Player House (Stages 1..7) — 6 Distinct Enterable Rooms!
	if site_id == "home:player":
		var w_m := 9.6
		var d_m := 7.2
		var wh_m := 4.8
		var ortho_h := 11.2
		var cam_zoom := 0.72
		var links: Array[Dictionary] = []
		var front_exit := (room_id == "main")
		var front_wing: Dictionary = {}
		var side_doors: Dictionary = {}
		var windows: Array[Dictionary] = []

		if room_id == "main":
			if home_stage >= 2:
				w_m = 13.6; d_m = 9.6; wh_m = 5.2; ortho_h = 14.4; cam_zoom = 0.94
			front_wing = {"min_x": -2.2, "max_x": 2.2, "depth_m": 1.4}
			windows = [
				{"wall": "back", "offset": -w_m * 0.28, "y": 2.55},
				{"wall": "back", "offset": w_m * 0.28, "y": 2.55},
			]
			if unlocked.has("back"):
				links.append({"target_room": "back", "label": "前往后室", "rect": Rect2(-1.1, -d_m * 0.5, 2.2, 1.0), "entry": "south"})
			if unlocked.has("left"):
				side_doors["left"] = {"target": "left"}
				links.append({"target_room": "left", "label": "前往左室", "rect": Rect2(-w_m * 0.5, -0.6, 1.0, 2.0), "entry": "east"})
			if unlocked.has("right"):
				side_doors["right"] = {"target": "right"}
				links.append({"target_room": "right", "label": "前往右室", "rect": Rect2(w_m * 0.5 - 1.0, -0.6, 1.0, 2.0), "entry": "west"})
			if unlocked.has("upstairs"):
				links.append({"target_room": "upstairs", "label": "上二楼", "rect": Rect2(w_m * 0.5 - 2.0, -d_m * 0.5, 1.8, 1.2), "entry": "stairs"})
			if unlocked.has("basement"):
				links.append({"target_room": "basement", "label": "下地下室", "rect": Rect2(-w_m * 0.5 + 0.2, -d_m * 0.5, 1.8, 1.2), "entry": "stairs"})
		elif room_id == "back":
			w_m = 9.6; d_m = 7.2; wh_m = 4.8; ortho_h = 11.2; cam_zoom = 0.72
			front_exit = true
			windows = [{"wall": "back", "offset": 0.0, "y": 2.55}]
			links.append({"target_room": "main", "label": "返回主厅", "rect": Rect2(-1.2, d_m * 0.5 - 1.1, 2.4, 1.1), "entry": "north"})
		elif room_id == "left":
			w_m = 9.6; d_m = 7.2; wh_m = 4.8; ortho_h = 11.2; cam_zoom = 0.72
			side_doors["right"] = {"target": "main"}
			windows = [{"wall": "back", "offset": -1.8, "y": 2.55}, {"wall": "back", "offset": 1.8, "y": 2.55}]
			links.append({"target_room": "main", "label": "返回主厅", "rect": Rect2(w_m * 0.5 - 1.0, -0.6, 1.0, 2.0), "entry": "west"})
		elif room_id == "right":
			w_m = 9.6; d_m = 7.2; wh_m = 4.8; ortho_h = 11.2; cam_zoom = 0.72
			side_doors["left"] = {"target": "main"}
			windows = [{"wall": "back", "offset": -1.8, "y": 2.55}, {"wall": "back", "offset": 1.8, "y": 2.55}]
			links.append({"target_room": "main", "label": "返回主厅", "rect": Rect2(-w_m * 0.5, -0.6, 1.0, 2.0), "entry": "east"})
		elif room_id == "upstairs":
			w_m = 13.6; d_m = 8.4; wh_m = 5.2; ortho_h = 12.8; cam_zoom = 0.82
			windows = [{"wall": "back", "offset": -3.4, "y": 2.65}, {"wall": "back", "offset": 3.4, "y": 2.65}]
			links.append({"target_room": "main", "label": "下回主厅", "rect": Rect2(w_m * 0.5 - 2.0, -d_m * 0.5, 1.8, 1.2), "entry": "upstairs"})
		elif room_id == "basement":
			w_m = 13.6; d_m = 9.0; wh_m = 5.0; ortho_h = 13.0; cam_zoom = 0.82
			windows = [] # Cozy candle-lit cellar!
			links.append({"target_room": "main", "label": "上回主厅", "rect": Rect2(-w_m * 0.5 + 0.2, -d_m * 0.5, 1.8, 1.2), "entry": "basement"})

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
		if not front_wing.is_empty():
			spec["front_wing"] = front_wing
		if not side_doors.is_empty():
			spec["side_doors"] = side_doors
		if floor_pat >= 0 and floor_pat < FLOOR_LAYING_KEYS.size():
			spec["finishes"] = {"laying": FLOOR_LAYING_KEYS[floor_pat]}
		return spec

	# M5 云锦衣坊 3D Interior (`tailor_shop`, Carbon §1.2: 11.2m x 8.0m x 4.9m, blush_walnut + lavender_conservatory center)
	if site_id == "tailor_shop":
		return {
			"site_id": "tailor_shop",
			"room_id": "main",
			"style": "house_room",
			"title_zh": "云锦衣坊",
			"width_m": 11.2,
			"depth_m": 8.0,
			"wall_height_m": 4.9,
			"door_x": 0.0,
			"front_exit": true,
			"theme": "blush_walnut",
			"floor_zones": [{"theme": "lavender_conservatory", "rect": [-2.6, -1.6, 5.2, 3.4]}],
			"camera_ortho_h": 11.6,
			"camera_zoom": 0.78,
			"camera_peek_limit": 14.0,
			"editable": false,
			"windows": [
				{"wall": "back", "offset": -3.0, "y": 2.55},
				{"wall": "back", "offset": 3.0, "y": 2.55},
			],
			"links": [],
		}

	# M5 晴风杂货铺 T2 3D Interior (`shop_t2`, Carbon §1.3: 12.8m x 8.8m x 5.0m, terracotta_bakery + oak_warm gallery)
	if site_id == "shop_t2":
		return {
			"site_id": "shop_t2",
			"room_id": "main",
			"style": "house_room",
			"title_zh": "晴风杂货铺 · 二代店",
			"width_m": 12.8,
			"depth_m": 8.8,
			"wall_height_m": 5.0,
			"door_x": 0.0,
			"front_exit": true,
			"theme": "terracotta_bakery",
			"floor_zones": [{"theme": "oak_warm", "rect": [-4.8, -3.6, 9.6, 3.4]}],
			"camera_ortho_h": 12.6,
			"camera_zoom": 0.84,
			"camera_peek_limit": 14.0,
			"editable": false,
			"windows": [
				{"wall": "back", "offset": -3.4, "y": 2.65},
				{"wall": "back", "offset": 3.4, "y": 2.65},
			],
			"links": [],
		}

	# M7 潮音咖啡角 3D Interior (`cafe_shop`, Carbon §3.2A: 11.6m x 8.2m x 4.9m, oak_warm chevron + butter_moss walls + terracotta_bakery bar floor)
	if site_id == "cafe_shop":
		return {
			"site_id": "cafe_shop",
			"room_id": "main",
			"style": "house_room",
			"title_zh": "潮音咖啡角",
			"width_m": 11.6,
			"depth_m": 8.2,
			"wall_height_m": 4.9,
			"door_x": 0.0,
			"front_exit": true,
			"theme": "oak_warm",
			"wall_zones": {
				"back_left": "butter_moss",
				"back_center": "butter_moss",
				"back_right": "butter_moss",
				"left": "butter_moss",
			},
			"floor_zones": [
				{"theme": "terracotta_bakery", "rect": [-4.4, -3.7, 8.8, 2.9]},
			],
			"finishes": {"laying": "chevron"},
			"camera_ortho_h": 11.8,
			"camera_zoom": 0.78,
			"camera_peek_limit": 14.0,
			"editable": false,
			"windows": [
				{"wall": "back", "offset": -3.6, "y": 2.55},
				{"wall": "back", "offset": 3.6, "y": 2.55},
			],
			"links": [],
		}

	# Generic Villager / Facility room fallback (ready for M4 Villager Houses & M5 Museum/Tailor!)
	return {
		"site_id": site_id,
		"room_id": room_id,
		"style": "house_room",
		"title_zh": String(ctx.get("title_zh", "岛屿室内")),
		"width_m": float(ctx.get("width_m", 9.6)),
		"depth_m": float(ctx.get("depth_m", 7.2)),
		"wall_height_m": float(ctx.get("wall_height_m", 4.8)),
		"door_x": 0.0,
		"front_exit": true,
		"theme": String(ctx.get("theme", "oak_warm")),
		"camera_ortho_h": 11.2,
		"camera_zoom": 0.72,
		"camera_peek_limit": 14.0,
		"editable": bool(ctx.get("editable", false)),
		"windows": [{"wall": "back", "offset": 0.0, "y": 2.55}],
		"links": [],
	}


static func build_mask_info(spec: Dictionary) -> Dictionary:
	## Computes 0.5m cell walkable_mask, placeable_mask, wall_mask, exit_rect, links & spawn points.
	var w_m := float(spec.get("width_m", 9.6))
	var d_m := float(spec.get("depth_m", 7.2))
	var hx := w_m * 0.5
	var hz := d_m * 0.5
	var fz := RoomShellBuilder.front_z(spec)
	var dx := RoomShellBuilder.entrance_x(spec)
	var has_front_exit := bool(spec.get("front_exit", true)) and String(spec.get("room_id", "main")) == "main"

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

	var exit_rect := Rect2(dx - 1.15, fz - 1.15, 2.30, 1.25) if has_front_exit else Rect2()
	var fw := RoomShellBuilder.front_wing(spec)
	var links: Array = spec.get("links", []) as Array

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
			var idx := iz * mw + ix
			walk_mask[idx] = 1
			# Back / left / right wall-mount band
			if in_main and (wz <= -hz + 1.0 or wx <= -hx + 1.0 or wx >= hx - 1.0):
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
	match entry:
		"north": return Vector3(0.0, 0.0, -hz + 1.35)
		"south": return Vector3(0.0, 0.0, hz - 1.35)
		"west": return Vector3(-hx + 1.35, 0.0, 0.4)
		"east": return Vector3(hx - 1.35, 0.0, 0.4)
		"upstairs", "stairs": return Vector3(hx - 1.6, 0.0, -hz + 1.55)
		"basement": return Vector3(-hx + 1.6, 0.0, -hz + 1.55)
		_:
			if bool(spec.get("front_exit", true)):
				return Vector3(RoomShellBuilder.entrance_x(spec), 0.0, fz - 1.45)
			return Vector3(0.0, 0.0, 0.4)


static func theme_label_zh(theme_id: String) -> String:
	var th := RoomShellBuilder.get_theme_by_id(theme_id)
	return String(th.get("label", "暖橡木客厅"))
