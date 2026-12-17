extends RefCounted
class_name IsleMuseum
## ACNH Museum Tent & Curator Moyu (墨羽) Service.
## Flow:
##   1. Give 5 unique fish/bugs to Steward Mai -> unlocks Museum Tent (3D brown expedition tent + Curator Moyu).
##   2. Curator Moyu batch-assesses all unassessed fossils & batch-donates fish/bugs/fossils/art.
##   3. Reaching 15 total donations unlocks the Grand Museum Hall upgrade prerequisite (built in M5).

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleCritterpediaScript = preload("res://scripts/isle/meta/isle_critterpedia.gd")
const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")
const IsleRngScript = preload("res://scripts/isle/core/isle_rng.gd")

const STAGE_NONE := "none"
const STAGE_TENT := "tent"
const STAGE_HALL_READY := "hall_ready"
const STAGE_HALL := "hall"

const MAI_UNLOCK_TARGET: int = 5
const HALL_UPGRADE_TARGET: int = 15

var stage: String = STAGE_NONE
var tent_cell: Vector2i = Vector2i(-1, -1)
var donated_fish: Array[String] = []
var donated_bugs: Array[String] = []
var donated_fossils: Array[String] = []
var donated_sea: Array[String] = []
var donated_art: Array[String] = []
var fossils_assessed_total: int = 0


func reset_fresh(_seed: int = 0) -> void:
	stage = STAGE_NONE
	tent_cell = Vector2i(-1, -1)
	donated_fish.clear()
	donated_bugs.clear()
	donated_fossils.clear()
	donated_sea.clear()
	donated_art.clear()
	fossils_assessed_total = 0


func total_donations() -> int:
	return donated_fish.size() + donated_bugs.size() + donated_fossils.size() + donated_sea.size() + donated_art.size()


func is_donated(item_id: String) -> bool:
	return donated_fish.has(item_id) or donated_bugs.has(item_id) or donated_fossils.has(item_id) or donated_sea.has(item_id) or donated_art.has(item_id)


func can_donate_item(item_id: String, db: IsleContentDBScript) -> bool:
	if db == null or not db.item_has_tag(item_id, "donatable"):
		return false
	return not is_donated(item_id)


func donate_to_mai_for_unlock(
	slot_idx: int,
	pockets: IslePocketsScript,
	tile_map: IsleTileMapScript,
	critterpedia: IsleCritterpediaScript,
	db: IsleContentDBScript,
	nook_miles: IsleNookMilesScript
) -> Dictionary:
	if pockets == null or db == null:
		return {"ok": false, "reason": "missing_dep"}
	var sd := pockets.get_slot(slot_idx)
	if sd.is_empty():
		return {"ok": false, "reason": "empty_slot"}
	var iid := String(sd.get("id", ""))
	var cat := db.get_item_category(iid)
	if not (cat in ["fish", "bug", "sea"]):
		return {"ok": false, "reason": "need_critter"}
	if is_donated(iid):
		return {"ok": false, "reason": "already_donated"}
	pockets.remove_slot(slot_idx, 1)
	_record_donation(iid, cat, critterpedia)
	if nook_miles != null:
		nook_miles.record_stat("museum_donations", 1)
	var unlocked_tent := false
	if stage == STAGE_NONE and total_donations() >= MAI_UNLOCK_TARGET:
		unlocked_tent = place_museum_tent_auto(tile_map)
	return {
		"ok": true,
		"item_id": iid,
		"total": total_donations(),
		"remaining_for_tent": maxi(0, MAI_UNLOCK_TARGET - total_donations()),
		"unlocked_tent": unlocked_tent,
	}


func place_museum_tent_auto(tile_map: IsleTileMapScript) -> bool:
	if tile_map == null:
		return false
	if stage != STAGE_NONE and tent_cell.x >= 0:
		return true
	var po := tile_map.get_plaza_origin()
	var offsets := [
		Vector2i(10, -2), Vector2i(-8, -2), Vector2i(10, 4), Vector2i(-8, 4),
		Vector2i(12, 0), Vector2i(-10, 0), Vector2i(0, -8), Vector2i(6, -8),
	]
	for off: Vector2i in offsets:
		var cx: int = po.x + off.x
		var cz: int = po.y + off.y
		if _can_place_4x3(tile_map, cx, cz):
			return place_museum_tent_at(tile_map, cx, cz)
	# Scan fallback on Tier-0 grass
	for cz in range(28, IsleTileMapScript.HEIGHT - 22):
		for cx in range(16, IsleTileMapScript.WIDTH - 20):
			if _can_place_4x3(tile_map, cx, cz):
				return place_museum_tent_at(tile_map, cx, cz)
	return false


func place_museum_tent_at(tile_map: IsleTileMapScript, cx: int, cz: int) -> bool:
	if tile_map == null or not _can_place_4x3(tile_map, cx, cz):
		return false
	tile_map.add_placement({
		"id": "museum_tent",
		"kind": "museum_tent",
		"cx": cx,
		"cz": cz,
		"w": 4,
		"h": 3,
		"blocking": true,
	})
	tent_cell = Vector2i(cx, cz)
	stage = STAGE_HALL_READY if total_donations() >= HALL_UPGRADE_TARGET else STAGE_TENT
	tile_map.landmarks["museum_cell"] = [cx, cz]
	return true


func assess_all_fossils(
	pockets: IslePocketsScript,
	db: IsleContentDBScript,
	world_seed: int,
	nook_miles: IsleNookMilesScript = null
) -> Dictionary:
	if pockets == null or db == null or db.fossils.is_empty():
		return {"ok": false, "reason": "missing_dep", "assessed": []}
	var unassessed_slots: Array[int] = []
	for i in range(pockets.slots.size()):
		var sd := pockets.slots[i] as Dictionary
		if String(sd.get("id", "")) == "fossil_unassessed":
			unassessed_slots.append(i)
	if unassessed_slots.is_empty():
		return {"ok": false, "reason": "no_unassessed_fossils", "assessed": []}

	var assessed_list: Array[Dictionary] = []
	for slot_i in unassessed_slots:
		fossils_assessed_total += 1
		var rng := IsleRngScript.for_stream(world_seed, "fossil_assess", fossils_assessed_total * 37 + slot_i)
		# Weight un-donated fossils 2.5x so completing collections feels authentic & rewarding!
		var missing: Array[String] = []
		var all_ids: Array[String] = []
		for fs in db.fossils:
			var fid := String((fs as Dictionary).get("id", ""))
			all_ids.append(fid)
			if not donated_fossils.has(fid):
				missing.append(fid)
		var pick_id := ""
		if not missing.is_empty() and rng.randf() < 0.72:
			pick_id = missing[rng.randi_range(0, missing.size() - 1)]
		else:
			pick_id = all_ids[rng.randi_range(0, all_ids.size() - 1)]
		pockets.slots[slot_i] = {
			"id": pick_id,
			"qty": 1,
			"durability": 0,
			"variant": "",
			"meta": {},
		}
		var fdef := db.get_fossil(pick_id)
		assessed_list.append({
			"slot": slot_i,
			"id": pick_id,
			"name": String(fdef.get("name", pick_id)),
			"blurb": String(fdef.get("blurb", "")),
			"is_new_for_museum": not donated_fossils.has(pick_id),
		})
	if nook_miles != null:
		nook_miles.record_stat("fossils_assessed", assessed_list.size())
	return {"ok": true, "count": assessed_list.size(), "assessed": assessed_list}


func batch_donate(
	slot_indices: Array,
	pockets: IslePocketsScript,
	critterpedia: IsleCritterpediaScript,
	db: IsleContentDBScript,
	nook_miles: IsleNookMilesScript
) -> Dictionary:
	if pockets == null or db == null:
		return {"ok": false, "reason": "missing_dep"}
	var donated_now: Array[String] = []
	var seen_ids: Dictionary = {}
	# Validate first so duplicate species inside same batch don't double-donate!
	var valid_slots: Array[int] = []
	for sv in slot_indices:
		var idx := int(sv)
		var sd := pockets.get_slot(idx)
		if sd.is_empty():
			continue
		var iid := String(sd.get("id", ""))
		if seen_ids.has(iid) or not can_donate_item(iid, db):
			continue
		seen_ids[iid] = true
		valid_slots.append(idx)
	if valid_slots.is_empty():
		return {"ok": false, "reason": "nothing_donatable"}

	for idx in valid_slots:
		var sd := pockets.get_slot(idx)
		var iid := String(sd.get("id", ""))
		var cat := db.get_item_category(iid)
		pockets.remove_slot(idx, 1)
		_record_donation(iid, cat, critterpedia)
		donated_now.append(iid)

	if nook_miles != null:
		nook_miles.record_stat("museum_donations", donated_now.size())

	var hall_unlocked := false
	if stage == STAGE_TENT and total_donations() >= HALL_UPGRADE_TARGET:
		stage = STAGE_HALL_READY
		hall_unlocked = true

	return {
		"ok": true,
		"donated": donated_now,
		"count": donated_now.size(),
		"total_donations": total_donations(),
		"hall_upgrade_ready": hall_unlocked or stage == STAGE_HALL_READY or stage == STAGE_HALL,
	}


func _record_donation(item_id: String, category: String, critterpedia: IsleCritterpediaScript) -> void:
	match category:
		"fish":
			if not donated_fish.has(item_id): donated_fish.append(item_id)
		"bug":
			if not donated_bugs.has(item_id): donated_bugs.append(item_id)
		"fossil":
			if not donated_fossils.has(item_id): donated_fossils.append(item_id)
		"sea":
			if not donated_sea.has(item_id): donated_sea.append(item_id)
		"art":
			if not donated_art.has(item_id): donated_art.append(item_id)
	if critterpedia != null and category in ["fish", "bug", "sea"]:
		critterpedia.mark_donated(item_id, category)


func _can_place_4x3(tile_map: IsleTileMapScript, cx: int, cz: int) -> bool:
	if cx < 10 or cz < 10 or cx + 4 >= IsleTileMapScript.WIDTH - 10 or cz + 4 >= IsleTileMapScript.HEIGHT - 10:
		return false
	var el: int = tile_map.get_height(cx, cz)
	for dz in range(3):
		for dx in range(4):
			if tile_map.get_ground(cx + dx, cz + dz) != IsleTileMapScript.Ground.GRASS:
				return false
			if tile_map.get_height(cx + dx, cz + dz) != el:
				return false
			if tile_map.get_path(cx + dx, cz + dz) != IsleTileMapScript.PathKind.NONE:
				return false
			if not tile_map.get_any_placement_at(cx + dx, cz + dz).is_empty():
				return false
	# Ensure entrance row in front is clear
	return tile_map.get_walkable_land(cx + 1, cz + 3) and tile_map.get_walkable_land(cx + 2, cz + 3)


func to_dict() -> Dictionary:
	return {
		"_v": 1,
		"stage": stage,
		"tent_cell": [tent_cell.x, tent_cell.y],
		"donated_fish": donated_fish.duplicate(),
		"donated_bugs": donated_bugs.duplicate(),
		"donated_fossils": donated_fossils.duplicate(),
		"donated_sea": donated_sea.duplicate(),
		"donated_art": donated_art.duplicate(),
		"fossils_assessed_total": fossils_assessed_total,
	}


func from_dict(d: Dictionary) -> void:
	reset_fresh(0)
	var st := String(d.get("stage", STAGE_NONE))
	stage = st if st in [STAGE_NONE, STAGE_TENT, STAGE_HALL_READY, STAGE_HALL] else STAGE_NONE
	var tc := d.get("tent_cell", [-1, -1]) as Array
	if tc.size() >= 2:
		tent_cell = Vector2i(int(tc[0]), int(tc[1]))
	for x in (d.get("donated_fish", []) as Array): donated_fish.append(String(x))
	for x in (d.get("donated_bugs", []) as Array): donated_bugs.append(String(x))
	for x in (d.get("donated_fossils", []) as Array): donated_fossils.append(String(x))
	for x in (d.get("donated_sea", []) as Array): donated_sea.append(String(x))
	for x in (d.get("donated_art", []) as Array): donated_art.append(String(x))
	fossils_assessed_total = maxi(0, int(d.get("fossils_assessed_total", 0)))


func validate_state() -> Array[String]:
	var errs: Array[String] = []
	if not (stage in [STAGE_NONE, STAGE_TENT, STAGE_HALL_READY, STAGE_HALL]):
		errs.append("invalid_museum_stage")
	return errs
