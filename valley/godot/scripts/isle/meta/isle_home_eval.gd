extends RefCounted
class_name IsleHomeEval
## Sunday 05:00 Home Aesthetics Association (晴风美家评鉴会) Scoring & Progressive 7-Trophy Engine.
## Pure integer math across all unlocked house rooms:
## - Exact 0.5m x2/z2 4-subcell East-Red / West-Yellow / South-Green Feng Shui (+500/wall, max +1500/room;
##   basement STRICTLY excluded from Feng Shui!).
## - Floor item milestones (6/10/15/20 -> +1000 each), wall items (+400, max 3/room), Daily Necessities (+2500),
##   Series (>=4 -> +1000/item), Set completion (+800/item), Category (>=3 -> +500/item),
##   Color Uniformity (>=70% +200/item, >=90% +600/item for >=8 items), Lucky items (+777 per distinct ID).
## - Clutter / trash (-500), loose floor turnip (-100), front-blocked interactive furniture (-300).
## - Rollback-immune monotonic `last_scored_week_id` & 7 one-time progressive trophies (`awarded_tiers`).

const IsleClockScript = preload("res://scripts/isle/world/isle_clock.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleHomeScript = preload("res://scripts/isle/facilities/isle_home.gd")
const IsleInteriorSpecsScript = preload("res://scripts/isle/world/isle_interior_specs.gd")
const IsleRoomLayoutScript = preload("res://scripts/isle/world/isle_room_layout.gd")
const IsleMailboxScript = preload("res://scripts/isle/meta/isle_mailbox.gd")

const BAND2: int = 4 # 2.0m = 4 x 0.5m sub-cells along each Feng Shui wall!

const TROPHY_TIERS: Array[Dictionary] = [
	{"id": "tier_10k", "min_score": 10000, "item_id": "hha_pennant", "label": "三角旗", "short": "10k"},
	{"id": "tier_20k", "min_score": 20000, "item_id": "hha_plaque_bronze", "label": "铜挂匾", "short": "20k"},
	{"id": "tier_30k", "min_score": 30000, "item_id": "hha_plaque_silver", "label": "银挂匾", "short": "30k"},
	{"id": "tier_50k", "min_score": 50000, "item_id": "hha_plaque_gold", "label": "金挂匾", "short": "50k"},
	{"id": "tier_70k", "min_score": 70000, "item_id": "hha_trophy_bronze", "label": "铜奖杯", "short": "70k"},
	{"id": "tier_100k", "min_score": 100000, "item_id": "hha_trophy_silver", "label": "银奖杯", "short": "100k"},
	{"id": "tier_150k", "min_score": 150000, "item_id": "hha_trophy_gold", "label": "金奖杯", "short": "150k"},
]

const RANK_THRESHOLDS := {
	1: [15000, 23000],
	2: [23000, 35000],
	3: [35000, 52000],
	4: [48000, 67000],
	5: [60000, 78000],
	6: [72000, 90000],
}

const TRASH_IDS: Array[String] = ["turnip_spoiled", "weed_clump", "tree_branch", "wasp_nest", "rusty_part"]

# Persisted state
var last_scored_week_id: int = -1
var last_score: int = 0
var best_score: int = 0
var last_rank: String = "" # "" | "B" | "A" | "S"
var awarded_tiers: Array[String] = [] # subset of TROPHY_TIERS ids in award order

# Transient live evaluation report
var last_report: Dictionary = {}
var _import_errors: Array[String] = []


func reset_fresh() -> void:
	last_scored_week_id = -1
	last_score = 0
	best_score = 0
	last_rank = ""
	awarded_tiers.clear()
	last_report.clear()
	_import_errors.clear()


static func compute_rank(score: int, unlocked_room_count: int) -> String:
	var r := clampi(unlocked_room_count, 1, 6)
	var th: Array = RANK_THRESHOLDS[r] as Array
	if score >= int(th[1]):
		return "S"
	if score >= int(th[0]):
		return "A"
	return "B"


static func get_room_feng_shui_bands(stage: int, room_id: String, spec_override: Dictionary = {}) -> Dictionary:
	var spec: Dictionary = spec_override if not spec_override.is_empty() else IsleInteriorSpecsScript.site_room_spec("home:player", room_id, {"home_stage": stage})
	var hx := float(spec.get("width_m", 9.6)) * 0.5
	var hz := float(spec.get("depth_m", 7.2)) * 0.5
	var min_x2 := int(ceil((-hx + 0.35) / 0.5 - 0.5))
	var max_x2 := int(floor((hx - 0.35) / 0.5 - 0.5))
	var min_z2 := int(ceil((-hz + 0.35) / 0.5 - 0.5))
	var max_z2 := int(floor((hz - 0.35) / 0.5 - 0.5))
	var span_x := maxi(1, max_x2 - min_x2 + 1)
	var span_z := maxi(1, max_z2 - min_z2 + 1)
	return {
		"min_x2": min_x2,
		"max_x2": max_x2,
		"min_z2": min_z2,
		"max_z2": max_z2,
		"east": Rect2i(max_x2 - BAND2 + 1, min_z2, BAND2, span_z),
		"west": Rect2i(min_x2, min_z2, BAND2, span_z),
		"south": Rect2i(min_x2, max_z2 - BAND2 + 1, span_x, BAND2),
	}


static func _is_front_blocked(item_rect: Rect2i, rot: int, bands: Dictionary) -> bool:
	var r := posmod(rot, 360)
	var min_x2 := int(bands["min_x2"])
	var max_x2 := int(bands["max_x2"])
	var min_z2 := int(bands["min_z2"])
	var max_z2 := int(bands["max_z2"])
	# rot 0 faces +Z (South), 90 faces +X (East), 180 faces -Z (North), 270 faces -X (West)
	match r:
		0: return item_rect.end.y > max_z2
		90: return item_rect.end.x > max_x2
		180: return item_rect.position.y <= min_z2
		270: return item_rect.position.x <= min_x2
		_: return false


func evaluate_home(home: IsleHomeScript, db: IsleContentDBScript, _season_id: String = "summer") -> Dictionary:
	if home == null or db == null or home.stage < 1:
		var empty_rep := {
			"ok": true,
			"eligible": false,
			"total_score": 0,
			"rank": "",
			"unlocked_rooms": [],
			"rooms": {},
			"feng_shui_total": 0,
			"east_red_any": false,
			"west_yellow_any": false,
			"south_green_any": false,
			"daily_necessities": false,
			"daily_necessities_pts": 0,
			"harmony_bonus_total": 0,
			"lucky_pts": 0,
			"penalty_pts": 0,
			"tip": "将露营帐篷升级为正式小屋后，即可参与每周日 05:00 晴风美家评鉴！",
		}
		last_report = empty_rep
		return empty_rep

	var unlocked := home.get_unlocked_rooms()
	var rooms_out: Dictionary = {}
	var sum_rooms := 0
	var feng_shui_total := 0
	var harmony_bonus_total := 0
	var penalty_total := 0
	var east_red_any := false
	var west_yellow_any := false
	var south_green_any := false

	var has_bed := false
	var has_table := false
	var has_chair := false
	var has_wardrobe := false
	var lucky_distinct: Dictionary = {}
	var hha_sets: Array = db.m6_data.get("hha_sets", []) as Array

	for rid in unlocked:
		var rd: Dictionary = home.rooms.get(rid, {}) as Dictionary
		var items_arr: Array = rd.get("items", []) as Array
		var bands := get_room_feng_shui_bands(home.stage, rid, home.get_room_spec(rid))
		var east_band: Rect2i = bands["east"] as Rect2i
		var west_band: Rect2i = bands["west"] as Rect2i
		var south_band: Rect2i = bands["south"] as Rect2i

		var room_base := 0
		var n_floor := 0
		var n_wall := 0
		var east_red := false
		var west_yellow := false
		var south_green := false
		var room_penalties := 0
		var series_distinct: Dictionary = {} # series_name -> Dictionary(iid -> true)
		var cat_distinct: Dictionary = {} # hha_cat -> Dictionary(iid -> true)
		var color_counts: Dictionary = {} # color -> int
		var present_ids: Dictionary = {} # iid -> true
		var n_non_clutter := 0

		# Non-default wallpaper/floor styling bonus (+300)
		var def_th := String(IsleInteriorSpecsScript.DEFAULT_THEME_BY_ROOM.get(rid, "oak_warm"))
		var r_theme := String(rd.get("theme", def_th))
		if (not r_theme.is_empty() and r_theme != def_th) or int(rd.get("floor_pattern", -1)) >= 0:
			room_base += 300

		for it_v in items_arr:
			if not (it_v is Dictionary):
				continue
			var it := it_v as Dictionary
			var iid := String(it.get("id", ""))
			if iid.is_empty():
				continue
			var variant := String(it.get("variant", ""))
			# P1-02: Always derive authoritative place layer from ContentDB/RoomLayout (persisted home.rooms items omit "layer"!)
			var layer := IsleRoomLayoutScript.get_item_place_layer(iid, db)
			var x2 := int(it.get("x2", 0))
			var z2 := int(it.get("z2", 0))
			var rot := int(it.get("rot", 0))
			var fp := IsleRoomLayoutScript.get_item_footprint(iid, db, rot)
			var item_rect := Rect2i(x2, z2, fp.x, fp.y)

			# Clutter / trash checks
			if TRASH_IDS.has(iid):
				room_penalties += 500
				continue
			var item_cat := db.get_item_category(iid)
			if item_cat == "turnip" and layer == "floor":
				room_penalties += 100
				continue

			# Front-blocked interactive furniture check
			var interactive_front := db.item_has_tag(iid, "wardrobe") or db.item_has_tag(iid, "workbench") or db.item_has_tag(iid, "cooking") or db.item_has_tag(iid, "music")
			if interactive_front and layer == "floor" and _is_front_blocked(item_rect, rot, bands):
				room_penalties += 300

			# Daily Necessities house-wide check (supports both "seat" and "chair"!)
			if db.item_has_tag(iid, "bed"):
				has_bed = true
			if db.item_has_tag(iid, "table"):
				has_table = true
			if db.item_has_tag(iid, "seat") or db.item_has_tag(iid, "chair"):
				has_chair = true
			if db.item_has_tag(iid, "wardrobe") or db.item_has_tag(iid, "dresser") or iid == "furn_mermaid_vanity":
				has_wardrobe = true

			var hmeta: Dictionary = db.get_hha_meta(iid, variant)
			var b_pts := int(hmeta.get("hha_base", 151))
			room_base += b_pts
			n_non_clutter += 1
			present_ids[iid] = true
			if layer == "wall":
				n_wall += 1
			else:
				n_floor += 1

			# Feng Shui (STRICTLY excluded in basement!)
			var cols: Array = hmeta.get("hha_colors", []) as Array
			if rid != "basement":
				if cols.has("red") and item_rect.intersects(east_band):
					east_red = true
				if cols.has("yellow") and item_rect.intersects(west_band):
					west_yellow = true
				if cols.has("green") and item_rect.intersects(south_band):
					south_green = true

			for c_v in cols:
				var ck := String(c_v)
				if not ck.is_empty():
					color_counts[ck] = int(color_counts.get(ck, 0)) + 1

			var ser := String(hmeta.get("hha_series", ""))
			if not ser.is_empty():
				if not series_distinct.has(ser):
					series_distinct[ser] = {}
				(series_distinct[ser] as Dictionary)[iid] = true

			var hcat := String(hmeta.get("hha_category", ""))
			if hcat in ["musical", "plant", "lighting", "specimen", "nautical"]:
				if not cat_distinct.has(hcat):
					cat_distinct[hcat] = {}
				(cat_distinct[hcat] as Dictionary)[iid] = true

			if bool(hmeta.get("hha_lucky", false)) or iid.begins_with("photo_") or iid.begins_with("hha_") or iid == "flower_lily_of_valley":
				lucky_distinct[iid] = true

		# Room Floor Milestones & Wall Cap
		var milestone_pts := 0
		if n_floor >= 6: milestone_pts += 1000
		if n_floor >= 10: milestone_pts += 1000
		if n_floor >= 15: milestone_pts += 1000
		if n_floor >= 20: milestone_pts += 1000
		var wall_pts := mini(n_wall, 3) * 400

		# Feng Shui points (max +1,500 per room, 0 in basement)
		var fs_pts := 0
		if rid != "basement":
			if east_red:
				fs_pts += 500
				east_red_any = true
			if west_yellow:
				fs_pts += 500
				west_yellow_any = true
			if south_green:
				fs_pts += 500
				south_green_any = true

		# Series, Set, Category & Color Uniformity
		var series_pts := 0
		for ser_k in series_distinct.keys():
			var dcnt := (series_distinct[ser_k] as Dictionary).size()
			if dcnt >= 4:
				series_pts += dcnt * 1000

		var set_pts := 0
		for sdef_v in hha_sets:
			if sdef_v is Dictionary:
				var sdef := sdef_v as Dictionary
				var req_items: Array = sdef.get("items", []) as Array
				if not req_items.is_empty():
					var all_ok := true
					for ri_v in req_items:
						if not present_ids.has(String(ri_v)):
							all_ok = false
							break
					if all_ok:
						set_pts += req_items.size() * 800
		# Mermaid & Starlight 3-piece suites
		if series_distinct.has("mermaid") and (series_distinct["mermaid"] as Dictionary).size() >= 3:
			set_pts += 3 * 800
		if series_distinct.has("starlight") and (series_distinct["starlight"] as Dictionary).size() >= 3:
			set_pts += 3 * 800

		var cat_pts := 0
		for cat_k in cat_distinct.keys():
			var ccnt := (cat_distinct[cat_k] as Dictionary).size()
			if ccnt >= 3:
				cat_pts += ccnt * 500

		var color_pts := 0
		if n_non_clutter >= 8:
			var max_c := 0
			for cv in color_counts.values():
				if int(cv) > max_c:
					max_c = int(cv)
			if max_c * 10 >= n_non_clutter * 9:
				color_pts = n_non_clutter * 600
			elif max_c * 10 >= n_non_clutter * 7:
				color_pts = n_non_clutter * 200

		var room_harmony := series_pts + set_pts + cat_pts + color_pts
		var room_score := maxi(0, room_base + milestone_pts + wall_pts + fs_pts + room_harmony - room_penalties)

		feng_shui_total += fs_pts
		harmony_bonus_total += room_harmony
		penalty_total += room_penalties
		sum_rooms += room_score

		rooms_out[rid] = {
			"score": room_score,
			"n_floor": n_floor,
			"n_wall": n_wall,
			"wall_pts": wall_pts,
			"feng_shui_pts": fs_pts,
			"east_red": east_red,
			"west_yellow": west_yellow,
			"south_green": south_green,
			"harmony_pts": room_harmony,
			"penalties": room_penalties,
		}

	var daily_ok := has_bed and has_table and has_chair and has_wardrobe
	var daily_pts := 2500 if daily_ok else 0
	var lucky_pts := lucky_distinct.size() * 777
	var total_score := maxi(0, sum_rooms + daily_pts + lucky_pts)
	var rank := compute_rank(total_score, unlocked.size())

	var tip := ""
	if penalty_total > 0:
		tip = "室内有散落杂物或面向墙壁的家具，整理干净可立刻恢复评鉴分数！"
	elif not daily_ok:
		tip = "凑齐床、桌子、座椅与衣柜四件套即可获得 +2,500 基础生活加分！"
	elif not east_red_any or not west_yellow_any or not south_green_any:
		tip = "试试东墙摆红、西墙摆黄、南墙摆绿（每房最多 +1,500 风水加分）！"
	else:
		tip = "配色与风水布局极佳！多收集同系列家具与幸运摆件冲击更高纪念奖杯！"

	var out := {
		"ok": true,
		"eligible": true,
		"total_score": total_score,
		"rank": rank,
		"unlocked_rooms": unlocked,
		"rooms": rooms_out,
		"feng_shui_total": feng_shui_total,
		"east_red_any": east_red_any,
		"west_yellow_any": west_yellow_any,
		"south_green_any": south_green_any,
		"daily_necessities": daily_ok,
		"daily_necessities_pts": daily_pts,
		"harmony_bonus_total": harmony_bonus_total,
		"lucky_pts": lucky_pts,
		"penalty_pts": penalty_total,
		"tip": tip,
	}
	last_report = out
	return out


func next_unearned_trophy_for_score(score: int) -> Dictionary:
	## Authentic progressive ascending scan (10k -> 150k): NEVER skips lower unearned trophies!
	for t in TROPHY_TIERS:
		var tid := String(t["id"])
		if score >= int(t["min_score"]) and not awarded_tiers.has(tid):
			return t
	return {}


func settle_sunday_if_due(
	sunday_dk: int,
	cur_dk: int,
	hw_dk: int,
	home: IsleHomeScript,
	db: IsleContentDBScript,
	mailbox: IsleMailboxScript,
	season_id: String = "summer"
) -> Dictionary:
	## Rollback-immune Sunday 05:00 HHA settlement mailing score report & progressive one-time trophy!
	if sunday_dk < 0 or cur_dk < hw_dk or home == null or db == null or mailbox == null:
		return {"ok": true, "settled": false}
	if home.stage < 1:
		return {"ok": true, "settled": false, "reason": "still_tent"}
	var sun_wid := IsleClockScript.get_week_id_for_day_key(sunday_dk)
	if sun_wid <= last_scored_week_id:
		return {"ok": true, "settled": false, "reason": "already_scored_week"}

	var rep := evaluate_home(home, db, season_id)
	var score := int(rep.get("total_score", 0))
	var rank := String(rep.get("rank", "B"))
	last_scored_week_id = sun_wid
	last_score = score
	if score > best_score:
		best_score = score
	last_rank = rank

	var prize := next_unearned_trophy_for_score(score)
	var att: Dictionary = {}
	var prize_id := ""
	var prize_line := "继续打磨家具系列搭配与三墙风水，下周冲击下一座纪念奖杯吧！"
	if not prize.is_empty():
		var tid := String(prize["id"])
		prize_id = String(prize["item_id"])
		awarded_tiers.append(tid)
		att = {"item_id": prize_id, "qty": 1}
		prize_line = "随信附上「%s」，请收下这份美家荣誉！" % db.get_item_name(prize_id)

	var body := "本周晴风美家评鉴会得分：%d 分（%s 级评价，风水 +%d 分，四件套 +%d 分）。%s%s" % [
		score,
		rank,
		int(rep.get("feng_shui_total", 0)),
		int(rep.get("daily_necessities_pts", 0)),
		String(rep.get("tip", "")),
		" " + prize_line,
	]
	mailbox.deliver_letter("晴风美家评鉴会", "本周家装评鉴报告 · %s 级" % rank, body, cur_dk, att)
	return {
		"ok": true,
		"settled": true,
		"week_id": sun_wid,
		"score": score,
		"rank": rank,
		"trophy_id": prize_id,
	}


func validate_state() -> Array[String]:
	var errs: Array[String] = _import_errors.duplicate()
	if last_score < 0 or best_score < 0 or best_score < last_score:
		errs.append("invalid_hha_score")
	if not (last_rank in ["", "B", "A", "S"]):
		errs.append("invalid_hha_rank_%s" % last_rank)
	if awarded_tiers.size() > TROPHY_TIERS.size():
		errs.append("excess_trophy_tiers")
	else:
		# Strict progressive ascending prefix: awarded_tiers[i] MUST equal TROPHY_TIERS[i]["id"] (no skipped lower tiers!)
		for i in range(awarded_tiers.size()):
			var expected_tid := String(TROPHY_TIERS[i]["id"])
			if awarded_tiers[i] != expected_tid:
				errs.append("non_contiguous_trophy_tier_at_%d_got_%s_expected_%s" % [i, awarded_tiers[i], expected_tid])
				break
	return errs


func to_dict() -> Dictionary:
	return {
		"last_scored_week_id": last_scored_week_id,
		"last_score": last_score,
		"best_score": best_score,
		"last_rank": last_rank,
		"awarded_tiers": awarded_tiers.duplicate(),
	}


func from_dict(d: Dictionary) -> void:
	reset_fresh()
	if d.is_empty():
		return
	last_scored_week_id = int(d.get("last_scored_week_id", -1))
	last_score = int(d.get("last_score", 0))
	best_score = int(d.get("best_score", last_score))
	last_rank = String(d.get("last_rank", ""))
	var at_v: Variant = d.get("awarded_tiers", [])
	if at_v is Array:
		for tv in (at_v as Array):
			awarded_tiers.append(String(tv))
	else:
		_import_errors.append("invalid_awarded_tiers_type")
