extends RefCounted
## A shelf holds one real unit. A unit is either on display, in storage, or with its buyer.
const Rng = preload("res://scripts/isle/core/isle_rng.gd")
const Shop = preload("res://scripts/isle/facilities/isle_shop.gd")
const Closet = preload("res://scripts/isle/player/isle_closet.gd")
const SITE := "manager_cabin"
const TITLES := {
	"main": "一楼前厅",
	"left": "家具区",
	"clothes": "服装区",
	"right": "工具与杂货区",
	"upstairs": "二楼",
}
const CABINETS := {"clothes": "服装柜台", "accessories": "帽子与配饰", "garden": "花种柜", "tools": "工具柜", "crops": "果蔬种苗"}
# Back row, centre islands and the front row in the 26m x 20m furniture wing ("left").
# Each entry is the upper-left half-metre cell.
const SHOWROOM := {
	"furn_wardrobe": Vector2i(-24, -17), "furn_bed_wide": Vector2i(-18, -18),
	"furn_nightstand_wood": Vector2i(-9, -17), "furn_bookshelf": Vector2i(-4, -17),
	"furn_writing_desk": Vector2i(3, -17), "furn_kitchen_stove": Vector2i(10, -17),
	"furn_hutch_china_cabinet": Vector2i(16, -17),
	"furn_piano_upright": Vector2i(-24, -5), "furn_armchair_coral": Vector2i(-17, -5),
	"furn_record_player": Vector2i(-11, -5), "furn_plush_sofa": Vector2i(-8, -5),
	"furn_floor_lamp": Vector2i(0, -5), "furn_potted_plant": Vector2i(3, -5),
	"furn_dining_table": Vector2i(8, -5), "furn_kitchen_counter": Vector2i(14, -5),
	"furn_window_daybed_bench": Vector2i(-24, 9), "furn_wooden_trunk": Vector2i(-15, 9),
	"furn_artist_easel_canvas": Vector2i(-8, 9), "furn_wooden_table": Vector2i(2, 9),
	"furn_wooden_chair": Vector2i(10, 9),
}
# Curated boutique mannequin layout: 5-piece balanced showcase row (2 + center hero + 2) + 2 front window mannequins
const MANNEQUINS := [
	Vector2i(-15, -7), Vector2i(-9, -7), Vector2i(-1, -6),
	Vector2i(7, -7), Vector2i(13, -7),
	Vector2i(-15, 8), Vector2i(-9, 8),
]
const ACCESSORY_STANDS := [
	Vector2i(1, 2), Vector2i(6, 2), Vector2i(11, 2), Vector2i(16, 2),
	Vector2i(2, 10), Vector2i(8, 10), Vector2i(14, 10),
]
var rooms := {
	"furniture": SHOWROOM.keys(),
	"clothes": ["canvas_tee", "canvas_dress", "coat_check", "dress_whale", "coat_post", "coat_school", "skirt_whale_maid"],
	"accessories": ["beret_clover", "band_lace", "glasses_round", "pin_daisy", "pin_bow", "pin_leaf", "pin_star"],
	"tools": ["tool_flimsy_rod", "tool_flimsy_net", "tool_flimsy_axe", "tool_flimsy_shovel", "tool_flimsy_watering_can", "tool_shovel", "tool_rod", "tool_net"],
	"garden": ["seed_rose_red", "seed_tulip_yellow", "seed_cosmos_white", "seed_lily_red", "seed_hyacinth_red", "seed_pansy_red", "seed_mum_red", "seed_windflower_red"],
	"crops": ["start_tomato", "start_potato", "start_carrot", "start_sugarcane", "start_pumpkin", "start_wheat", "fruit_apple", "fruit_pear"],
}
const BOAT_CAPACITY := 24
const STORAGE_CAPACITY := 200
const LAYOUT_VERSION := 4
const THEME_MIN_DAYS := 3
const THEME_MAX_DAYS := 5
const THEME_DEFAULT_DAYS := 4
const THEME_COOLDOWN_DAYS := 3
const THEME_MIN_SKUS := 4
const THEME_MAX_SKUS := 12

const VALID_THEME_REQUEST_TAGS: Array[String] = [
	"study", "garden", "cozy_night", "autumn_wear", "music_lounge", "bakery", "evening_wear", "harbor",
]

# 8 biome- & season-aware curated Pop-Up Partner Themes (100% real 191-SKU supply, canonical fixed G pricing).
const CABIN_THEME_PRESETS: Array[Dictionary] = [
	{
		"id": "rainy_reading_nook",
		"title": "雨窗读诗角",
		"biome": "any",
		"mood_tag": "study",
		"featured_skus": ["furn_bookshelf", "furn_armchair_coral", "furn_floor_lamp", "furn_tea_set", "furn_desk_lamp", "coat_school", "glasses_round", "beret_clover", "music_song_03"],
	},
	{
		"id": "lakeside_botanical",
		"title": "湖岸花房集",
		"biome": "any",
		"preferred_biome": "lake",
		"mood_tag": "garden",
		"featured_skus": ["furn_potting_bench", "furn_garden_planter_box", "furn_hydrangea_bush", "furn_terracotta_flowerpot", "dress_sundress", "hat_straw", "pin_daisy", "seed_lily_red", "seed_hyacinth_red"],
	},
	{
		"id": "harbor_atelier",
		"title": "港湾晴蓝集",
		"biome": "island",
		"mood_tag": "harbor",
		"featured_skus": ["rug_harbor_mosaic", "furn_artist_easel_canvas", "wetsuit_stripe", "top_sailor", "coat_marina", "hat_straw", "fruit_coconut"],
	},
	{
		"id": "vinyl_tea_salon",
		"title": "暖夜黑胶馆",
		"biome": "any",
		"mood_tag": "music_lounge",
		"featured_skus": ["furn_record_player", "furn_piano_upright", "furn_plush_sofa", "furn_coffee_table_set", "music_song_01", "music_song_02", "dress_lady", "coat_check", "shoes_maryjane"],
	},
	{
		"id": "bakery_morning",
		"title": "黄油烘焙坊",
		"biome": "any",
		"mood_tag": "bakery",
		"featured_skus": ["furn_bakery_display_case", "furn_kitchen_island_bar", "furn_kitchen_stove", "furn_retro_fridge", "furn_dining_table", "dress_maid", "start_wheat", "start_pumpkin"],
	},
	{
		"id": "woodcraft_porch",
		"title": "原木门廊周",
		"biome": "any",
		"mood_tag": "cozy_night",
		"featured_skus": ["furn_window_daybed_bench", "furn_garden_bench", "furn_wooden_trunk", "furn_wood_streetlamp", "hoodie_casual", "pants_wide", "back_backpack", "sapling_hardwood", "sapling_cedar"],
	},
	{
		"id": "starlight_velvet",
		"title": "星夜礼服橱窗",
		"biome": "any",
		"mood_tag": "evening_wear",
		"featured_skus": ["furn_piano_bench_velvet", "furn_folding_screen_3panel", "furn_vanity_mirror_desk", "dress_starcat", "dress_silver_rose", "hat_starcat", "back_cape", "pin_star"],
	},
	{
		"id": "harvest_kitchen",
		"title": "丰收菜园季",
		"biome": "any",
		"mood_tag": "autumn_wear",
		"featured_skus": ["furn_hutch_china_cabinet", "furn_picnic_basket", "furn_wooden_table", "furn_ceramic_vase", "vest_shirt", "skirt_pleated", "start_tomato", "start_carrot", "start_potato"],
	},
]
# Each group fits every anchor in that group. Other fixtures keep their original range.
const FURNITURE_GROUPS := [
	["furn_writing_desk", "furn_piano_upright", "furn_hutch_china_cabinet", "furn_plush_sofa", "furn_clawfoot_bathtub", "furn_folding_screen_3panel",
		"furn_garden_bench", "furn_rug_woven", "rug_harbor_mosaic", "rug_garden_botanical",
		"furn_vine_wood_arch", "furn_stone_garden_arch", "furn_south_wood_gazebo", "furn_wisteria_pergola", "furn_plaza_stone_fountain", "furn_moss_stone_well", "furn_bamboo_water_spout", "furn_open_market_stall", "furn_wood_signpost", "furn_cafe_chalkboard_stand"],
	["furn_wooden_trunk", "furn_coffee_table_set", "furn_vanity_mirror_desk", "furn_potting_bench", "camp_cot",
		"furn_garden_planter_box", "rug_woven_kilim", "rug_amber_check"],
	["furn_window_daybed_bench", "furn_kitchen_counter", "furn_kitchen_island_bar", "furn_bakery_display_case",
		"furn_retro_fridge", "furn_wood_streetlamp", "furn_hydrangea_bush", "furn_plaza_flowerpots"],
	["furn_wooden_table", "furn_kitchen_stove", "furn_piano_bench_velvet",
		"furn_terracotta_flowerpot", "rug_welcome_stripe", "rug_clover_round",
		"music_song_01", "music_song_02", "music_song_03", "music_song_04", "music_song_05", "music_song_06"],
	["furn_wooden_chair", "furn_floor_lamp", "furn_record_player", "furn_camp_stool",
		"camp_radio", "camp_lantern", "furn_desk_lamp", "furn_ceramic_vase", "furn_picnic_basket", "furn_tea_set",
		"music_song_07", "music_song_08", "music_song_09", "music_song_10", "music_song_11", "music_song_12"],
]
# Full priced wardrobe & accessories share the seven mannequins / boutique trays and delivery queue.
const EXTRA_CLOTHES := [
	"wetsuit_stripe", "dress_starcat", "dress_scholar", "dress_dragon",
	"dress_lady", "dress_maid", "dress_whale_maid", "dress_silver_rose",
	"tee_stripe", "hoodie_casual", "vest_shirt", "dress_sundress",
	"canvas_coat", "coat_clover", "coat_asya", "coat_marina",
	"top_long_tee", "top_sailor", "top_puff_blouse", "top_trench", "top_halter",
	"top_poncho", "dress_overalls", "top_scarf_knit", "top_haori",
	"top_apron_shirt", "top_cropped_jacket", "top_off_shoulder", "top_asymmetric",
	"skirt_pleated", "pants_short", "pants_long", "skirt_midi",
	"skirt_cake", "pants_wide", "skirt_floor", "base_daily", "skirt_silver_rose",
	"skirt_starcat", "skirt_scholar", "skirt_dragon", "skirt_lady", "skirt_maid",
	"pants_cargo", "pants_flare", "pants_pumpkin", "pants_skort", "skirt_mermaid", "skirt_highlow",
]
const EXTRA_ACCESSORIES := [
	"canvas_cap", "shoes_canvas", "shoes_maryjane", "shoes_rain", "shoes_sandals",
	"shoes_boots", "shoes_mid_boots", "shoes_knee_socks", "shoes_starcat",
	"shoes_lace_boots", "shoes_heels", "shoes_whale_maid", "shoes_silver_rose",
	"shoes_geta", "shoes_snow_boots", "shoes_slippers", "shoes_lace_sandals",
	"cap_casual", "hat_straw", "hat_cat_basic", "hat_beanie", "hat_wizard",
	"hat_starcat", "hat_sunflower_bow", "hat_dragon_horns", "hat_lady_bonnet",
	"hat_maid_mask", "hat_whale_maid", "hat_silver_rose", "pin_clover",
	"hat_bucket", "hat_headphones", "hat_aviator", "hat_bunny_floppy", "hat_bamboo_cone", "hat_crown",
	"glasses_sunglasses", "glasses_half_rim", "glasses_monocle",
	"back_cat_tail", "back_dragon_wings", "back_dragon_set", "back_wolf_tail",
	"back_bow", "back_cape", "back_backpack", "back_whale_tail",
	"back_satchel", "back_windup_key", "back_guitar", "back_bunny_tail",
]
const FLOWER_SEED_GROUPS := [
	["seed_rose_red", "seed_rose_yellow", "seed_rose_white", "shrub_camellia", "shrub_azalea", "shrub_hydrangea", "shrub_osmanthus"],
	["seed_tulip_yellow", "seed_tulip_red", "seed_tulip_white"],
	["seed_cosmos_white", "seed_cosmos_red", "seed_cosmos_yellow"],
	["seed_lily_red", "seed_lily_yellow", "seed_lily_white"],
	["seed_hyacinth_red", "seed_hyacinth_yellow", "seed_hyacinth_white"],
	["seed_pansy_red", "seed_pansy_yellow", "seed_pansy_white"],
	["seed_mum_red", "seed_mum_yellow", "seed_mum_white"],
	["seed_windflower_red", "seed_windflower_orange", "seed_windflower_white"],
]
const FRUITS := [
	"fruit_apple", "fruit_pear", "fruit_peach", "fruit_cherry",
	"fruit_orange", "fruit_coconut", "sapling_hardwood", "sapling_cedar",
]
const ROTATE := {"furniture": 6, "clothes": 5, "accessories": 5, "garden": 3, "crops": 2}
var initial: Dictionary
var supply := {}
var upstairs_decor := []
var warehouse := {} # stock UID -> item id
var quantities := {} # one shipment per SKU, each unit occupies one boat and storage slot
var last_shown := {}
var pending_sales: Array = [] # sold slots awaiting an available manager
var last_rotation := 0
var last_procurement := 0
var stock: Dictionary = {}
var inbound: Dictionary = {}
var orders: Array = []
var known: Array = []
var serial := 0
var is_lake := false
var active_theme: Dictionary = {} # {id, title, tagline, author, start_day, end_day, featured_skus, banner_design_id, browsed_stamped}
var theme_request: Dictionary = {} # Non-binding player mood chip: {tag, note, day}
var last_theme_start_day: int = 0
var last_theme_end_day: int = 0
var themes_visited_count: int = 0


func _issue() -> String:
	serial += 1
	return "cabin_%d" % serial


func _init() -> void:
	initial = rooms.duplicate(true)
	for department in initial:
		for i in initial[department].size():
			for id in choices(department, i):
				supply[id] = department
	for room in rooms:
		for id in rooms[room]:
			stock[id] = _issue()


func _is_allowed_supply(id: String) -> bool:
	return supply.has(id) and not (is_lake and id == "wetsuit_stripe")


func choices(department: String, index: int) -> Array:
	var base: String = initial[department][index]
	match department:
		"furniture":
			for group in FURNITURE_GROUPS:
				if base in group:
					return group
		"clothes":
			var all_c: Array = initial.clothes + EXTRA_CLOTHES
			if is_lake:
				return all_c.filter(func(cid: Variant) -> bool: return String(cid) != "wetsuit_stripe")
			return all_c
		"accessories":
			return initial.accessories + EXTRA_ACCESSORIES
		"garden":
			for sgroup in FLOWER_SEED_GROUPS:
				if base in sgroup:
					return sgroup
		"crops":
			if base in FRUITS:
				return FRUITS
	return [base]


func open_for_business(day: int, p_is_lake: bool = false) -> void:
	is_lake = p_is_lake
	last_rotation = day
	active_theme = {}
	theme_request = {}
	last_theme_start_day = 0
	last_theme_end_day = 0
	themes_visited_count = 0
	# Starter stock is issued only when founding a new settlement.
	for id in ["furn_clawfoot_bathtub", "furn_potting_bench", "furn_kitchen_island_bar", "furn_piano_bench_velvet",
			"furn_camp_stool", "wetsuit_stripe", "shoes_canvas", "canvas_cap", "fruit_peach"]:
		warehouse[_issue()] = ("dress_scholar" if (is_lake and id == "wetsuit_stripe") else id)


static func _sanitize_theme_text(raw: String, max_len: int) -> String:
	var s := raw.strip_edges()
	var out := ""
	for i in range(s.length()):
		var code := s.unicode_at(i)
		if code < 32 or code == 127:
			continue
		if (code >= 0x202A and code <= 0x202E) or (code >= 0x2066 and code <= 0x2069):
			continue
		out += s.substr(i, 1)
		if out.length() >= max_len:
			break
	return out.strip_edges()


func sync_biome(p_is_lake: bool) -> void:
	is_lake = p_is_lake
	if is_lake and not active_theme.is_empty():
		var skus_v: Variant = active_theme.get("featured_skus", [])
		if skus_v is Array:
			var filtered: Array = []
			for sv in (skus_v as Array):
				var sid := String(sv)
				if sid != "wetsuit_stripe" and supply.has(sid):
					filtered.append(sid)
			if filtered.size() < THEME_MIN_SKUS or String(active_theme.get("id", "")) == "harbor_atelier":
				active_theme = {}
			else:
				active_theme["featured_skus"] = filtered
	if is_lake and String(theme_request.get("tag", "")) == "harbor":
		theme_request = {}


func get_available_theme_presets() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for p in CABIN_THEME_PRESETS:
		if is_lake and String(p.get("biome", "any")) == "island":
			continue
		out.append(p.duplicate(true))
	return out


func is_theme_active_on(day: int) -> bool:
	if active_theme.is_empty():
		return false
	var sd := int(active_theme.get("start_day", 0))
	var ed := int(active_theme.get("end_day", -1))
	return sd > 0 and day >= sd and day <= ed


func is_featured_sku(item_id: String, day: int = -1) -> bool:
	if active_theme.is_empty():
		return false
	if day >= 0 and not is_theme_active_on(day):
		return false
	if is_lake and item_id == "wetsuit_stripe":
		return false
	var skus_v: Variant = active_theme.get("featured_skus", [])
	return skus_v is Array and (skus_v as Array).has(item_id)


func _active_theme_featured_set(day: int) -> Dictionary:
	var out: Dictionary = {}
	if not is_theme_active_on(day):
		return out
	var skus_v: Variant = active_theme.get("featured_skus", [])
	if skus_v is Array:
		for sv in (skus_v as Array):
			var sid := String(sv)
			if _is_allowed_supply(sid):
				out[sid] = true
	return out


func set_theme_request(tag: String, note: String = "", day: int = 0) -> Dictionary:
	## Non-binding player mood chip for Partner Cabin Pop-Up curation (NEVER directly mutates stock/theme!).
	var clean_tag := tag.strip_edges().to_lower()
	if not VALID_THEME_REQUEST_TAGS.has(clean_tag):
		return {"ok": false, "reason": "invalid_theme_tag"}
	if is_lake and clean_tag == "harbor":
		return {"ok": false, "reason": "biome_unavailable"}
	var clean_note := _sanitize_theme_text(note, 60)
	theme_request = {
		"tag": clean_tag,
		"note": clean_note,
		"day": maxi(0, day),
	}
	return {"ok": true, "theme_request": theme_request.duplicate(true)}


func clear_theme_request() -> void:
	theme_request = {}


func set_active_theme(params: Dictionary, day: int, shop_occupied: bool = false, author: String = "starter_uchi") -> Dictionary:
	## Sets a 3-5 day Pop-Up Partner Theme (enforces shop_occupied lock, biome wetsuit filter,
	## 191-SKU supply membership, cooldown >= 3 days, offline zero-prose tagline, and 100% canonical fixed G pricing).
	if shop_occupied:
		return {"ok": false, "reason": "shop_occupied"}
	if day <= 0:
		return {"ok": false, "reason": "invalid_day"}
	var clean_author := "local" if author == "local" else "starter_uchi"
	if last_theme_start_day > 0 and day < last_theme_start_day + THEME_COOLDOWN_DAYS:
		return {"ok": false, "reason": "theme_cooldown", "next_day": last_theme_start_day + THEME_COOLDOWN_DAYS}

	var preset_id := String(params.get("theme_id", "")).strip_edges()
	var preset_match: Dictionary = {}
	if not preset_id.is_empty():
		for p in CABIN_THEME_PRESETS:
			if String(p["id"]) == preset_id:
				if is_lake and String(p.get("biome", "any")) == "island":
					return {"ok": false, "reason": "biome_unavailable"}
				preset_match = p
				break

	var duration := int(params.get("duration_days", THEME_DEFAULT_DAYS))
	if duration < THEME_MIN_DAYS or duration > THEME_MAX_DAYS:
		return {"ok": false, "reason": "invalid_duration"}

	var raw_skus: Variant = params.get("featured_skus", preset_match.get("featured_skus", []))
	if not (raw_skus is Array):
		return {"ok": false, "reason": "invalid_featured_skus"}
	var clean_skus: Array[String] = []
	for sv in (raw_skus as Array):
		var sid := String(sv).strip_edges()
		if sid.is_empty():
			continue
		if is_lake and sid == "wetsuit_stripe":
			return {"ok": false, "reason": "lake_wetsuit_forbidden", "item_id": sid}
		if not supply.has(sid):
			return {"ok": false, "reason": "invalid_supply", "item_id": sid}
		if not clean_skus.has(sid):
			clean_skus.append(sid)
	if clean_skus.size() < THEME_MIN_SKUS or clean_skus.size() > THEME_MAX_SKUS:
		return {"ok": false, "reason": "invalid_featured_sku_count"}

	var raw_title := String(params.get("title", preset_match.get("title", "")))
	var clean_title := _sanitize_theme_text(raw_title, 14)
	if clean_title.is_empty():
		return {"ok": false, "reason": "empty_theme_title"}
	var clean_tagline := "" if clean_author == "local" else _sanitize_theme_text(String(params.get("tagline", "")), 36)
	var clean_id := _sanitize_theme_text(preset_id if not preset_id.is_empty() else ("custom_%d" % day), 32)
	if clean_id.is_empty():
		clean_id = "custom_%d" % day
	var banner_did := _sanitize_theme_text(String(params.get("banner_design_id", "")), 32)

	active_theme = {
		"id": clean_id,
		"title": clean_title,
		"tagline": clean_tagline,
		"author": clean_author,
		"start_day": day,
		"end_day": day + duration - 1,
		"featured_skus": clean_skus,
		"banner_design_id": banner_did,
		"browsed_stamped": false,
	}
	last_theme_start_day = day
	return {"ok": true, "active_theme": active_theme.duplicate(true)}


func mark_theme_browsed(day: int, nook_miles: Variant = null) -> Dictionary:
	## Records first browse of an active Pop-Up Theme (increments `cabin_themes_visited` stamp stat; ZERO G!).
	if not is_theme_active_on(day):
		return {"ok": false, "reason": "no_active_theme", "stamped": false, "themes_visited_count": themes_visited_count}
	if bool(active_theme.get("browsed_stamped", false)):
		return {"ok": true, "stamped": false, "theme_id": String(active_theme.get("id", "")), "themes_visited_count": themes_visited_count}
	active_theme["browsed_stamped"] = true
	themes_visited_count += 1
	if nook_miles != null and nook_miles.has_method("record_stat"):
		nook_miles.call("record_stat", "cabin_themes_visited", 1)
	return {
		"ok": true,
		"stamped": true,
		"theme_id": String(active_theme.get("id", "")),
		"themes_visited_count": themes_visited_count,
	}


func _maybe_advance_offline_theme(day: int, seed_value: int) -> void:
	## Deterministic offline 4-day Pop-Up Theme cadence (with 3-day breather, zero prose, biome-filtered).
	if not active_theme.is_empty():
		var ed := int(active_theme.get("end_day", 0))
		if day > ed:
			last_theme_end_day = maxi(last_theme_end_day, ed)
			active_theme = {}
		else:
			return
	if last_theme_end_day > 0 and day < last_theme_end_day + THEME_COOLDOWN_DAYS:
		return
	var presets := get_available_theme_presets()
	if presets.is_empty():
		return
	var chosen: Dictionary = {}
	var req_tag := String(theme_request.get("tag", ""))
	if not req_tag.is_empty():
		for p in presets:
			if String(p.get("mood_tag", "")) == req_tag:
				chosen = p
				break
	if chosen.is_empty():
		var idx: int = posmod(Rng.hash_seed(seed_value, "cabin_popup_theme", day, "lake" if is_lake else "island"), presets.size())
		chosen = presets[idx]
	set_active_theme({
		"theme_id": String(chosen["id"]),
		"title": String(chosen["title"]),
		"tagline": "",
		"featured_skus": (chosen["featured_skus"] as Array).duplicate(),
		"duration_days": THEME_DEFAULT_DAYS,
	}, day, false, "local")


func sales_room(id: String) -> String:
	match supply.get(id, ""):
		"furniture":
			return "left"
		"clothes", "accessories":
			return "clothes"
		"tools", "garden", "crops":
			return "right"
	return ""


func room_items(room: String) -> Array:
	var items := []
	match room:
		"main":
			# Reception lobby (16m x 18m): centered front counter in front of the RoomShellBuilder timber staircase.
			items.append({"id": "furn_kitchen_counter", "uid": "counter", "fixture": "counter", "x2": -5, "z2": -3})
			items.append({"id": "furn_potted_plant", "uid": "lobby_plant_l", "decor": true, "x2": -15, "z2": -17})
			items.append({"id": "furn_bookshelf", "uid": "lobby_shelf_l", "decor": true, "x2": -12, "z2": -17})
			items.append({"id": "furn_bookshelf", "uid": "lobby_shelf_r", "decor": true, "x2": 6, "z2": -17})
			items.append({"id": "furn_potted_plant", "uid": "lobby_plant_r", "decor": true, "x2": 12, "z2": -17})
			items.append({"id": "furn_floor_lamp", "uid": "lobby_lamp_l", "decor": true, "x2": -14, "z2": 11})
			items.append({"id": "furn_armchair_coral", "uid": "lobby_chair_l", "decor": true, "x2": -11, "z2": 11})
			items.append({"id": "furn_floor_lamp", "uid": "lobby_lamp_r", "decor": true, "x2": 12, "z2": 12})
		"left":
			for i in rooms.furniture.size():
				var id: String = rooms.furniture[i]
				if stock.has(id):
					var cell: Vector2i = SHOWROOM[initial.furniture[i]]
					items.append({"id": id, "uid": stock[id], "display": true, "x2": cell.x, "z2": cell.y})
		"clothes":
			# Nintendo Able-Sisters-style 100% physical 3D boutique:
			# Zone A: 7 Wooden Couture Mannequins (Tops / Bottoms / Dresses)
			for i in MANNEQUINS.size():
				var id: String = rooms.clothes[i]
				if stock.has(id):
					var cell: Vector2i = MANNEQUINS[i]
					items.append({"id": id, "uid": stock[id], "fixture": "mannequin", "x2": cell.x, "z2": cell.y})
			# Zone B: 7 Sculpted 3D Accessory Plinths (Hats / Shoes / Glasses / Hairpins / Backpacks)
			for j in ACCESSORY_STANDS.size():
				var aid: String = rooms.accessories[j]
				if stock.has(aid):
					var acell: Vector2i = ACCESSORY_STANDS[j]
					items.append({"id": aid, "uid": stock[aid], "fixture": "accessory_stand", "x2": acell.x, "z2": acell.y})
			# Zone C: Red-Curtain Full-Body Fitting Room Alcove
			items.append({"id": "furn_tailor_booth", "uid": "booth", "fitting_room": true, "x2": 19, "z2": -17})
			# Pure boutique atelier & lounge atmosphere props (zero redundant popup menus, zero window obstruction)
			items.append({"id": "furn_tailor_sewing", "uid": "cl_sewing", "decor": true, "x2": -23, "z2": -17})
			items.append({"id": "furn_tailor_rack", "uid": "cl_rack", "decor": true, "x2": -18, "z2": -17})
			items.append({"id": "furn_folding_screen_3panel", "uid": "cl_screen", "decor": true, "x2": -3, "z2": -18})
			items.append({"id": "furn_piano_bench_velvet", "uid": "cl_bench", "decor": true, "x2": 19, "z2": -10})
			items.append({"id": "furn_floor_lamp", "uid": "cl_lamp_r", "decor": true, "x2": 23, "z2": -16})
			items.append({"id": "furn_armchair_coral", "uid": "cl_lounge", "decor": true, "x2": -23, "z2": 10})
			items.append({"id": "furn_potted_plant", "uid": "cl_plant_fl", "decor": true, "x2": -23, "z2": -11})
			items.append({"id": "furn_potted_plant", "uid": "cl_plant_fr", "decor": true, "x2": 21, "z2": 10})
		"right":
			# Neat 3-bay village hardware, gardening & produce general store (Left: Tools, Center: Garden, Right: Crops).
			var cab_xs := [-22, -3, 16]
			for i in 3:
				var department: String = ["tools", "garden", "crops"][i]
				items.append({"id": "furn_bookshelf", "uid": "cabinet" if i == 1 else department, "fixture": department,
					"department": department, "x2": cab_xs[i], "z2": -16})
			# Upper display row aligned cleanly with the three department bays
			items.append({"id": "furn_wooden_table", "uid": "workbench", "fixture": "tools_table", "department": "tools", "x2": -20, "z2": -6})
			items.append({"id": "furn_wooden_table", "uid": "flowers", "fixture": "flowers", "department": "garden", "x2": -2, "z2": -6})
			items.append({"id": "furn_wooden_table", "uid": "seed_trays", "fixture": "seed_trays", "department": "crops", "x2": 16, "z2": -6})
			# Symmetrical back benches beneath the two sunlit windows + paired bay chests
			items.append({"id": "furn_potting_bench", "uid": "sup_potting_l", "decor": true, "x2": -13, "z2": -16})
			items.append({"id": "furn_potting_bench", "uid": "sup_potting_r", "decor": true, "x2": 8, "z2": -16})
			items.append({"id": "furn_wooden_trunk", "uid": "sup_trunk_ul", "decor": true, "x2": -13, "z2": -6})
			items.append({"id": "furn_wooden_trunk", "uid": "sup_trunk_ur", "decor": true, "x2": 8, "z2": -6})
			# Clean front merchandising row mirroring the 3 bays
			items.append({"id": "furn_firewood_rack", "uid": "sup_firewood", "decor": true, "x2": -20, "z2": 10})
			items.append({"id": "furn_wooden_table", "uid": "sup_table_l", "decor": true, "x2": -14, "z2": 10})
			items.append({"id": "camp_lantern", "uid": "sup_lantern_l", "decor": true, "x2": -13, "z2": 11})
			items.append({"id": "furn_garden_planter_box", "uid": "sup_planter_l", "decor": true, "x2": -6, "z2": 10})
			items.append({"id": "furn_wooden_table", "uid": "sup_table_c", "decor": true, "x2": -2, "z2": 10})
			items.append({"id": "furn_picnic_basket", "uid": "sup_basket_c", "decor": true, "x2": -1, "z2": 11})
			items.append({"id": "furn_garden_planter_box", "uid": "sup_planter_r", "decor": true, "x2": 3, "z2": 10})
			items.append({"id": "furn_wooden_table", "uid": "sup_table_r", "decor": true, "x2": 10, "z2": 10})
			items.append({"id": "furn_picnic_basket", "uid": "sup_basket_r", "decor": true, "x2": 11, "z2": 11})
			items.append({"id": "furn_wooden_trunk", "uid": "sup_trunk_fr", "decor": true, "x2": 16, "z2": 10})
			# Symmetrical corner greenery framing the front aisle
			items.append({"id": "furn_potted_plant", "uid": "sup_plant_fl", "decor": true, "x2": -24, "z2": 13})
			items.append({"id": "furn_potted_plant", "uid": "sup_plant_fr", "decor": true, "x2": 21, "z2": 13})
		"upstairs":
			items.append_array(upstairs_decor.duplicate(true))
			# Partner's private 2F living quarters above the front lobby counter (tall bookcase behind desk so nothing occludes!).
			items.append({"id": "furn_bed_wide", "uid": "partner_bed", "decor": true, "x2": -13, "z2": -9})
			items.append({"id": "furn_nightstand_wood", "uid": "partner_nightstand", "decor": true, "x2": -13, "z2": 0})
			items.append({"id": "furn_floor_lamp", "uid": "partner_lamp", "decor": true, "x2": -9, "z2": 4})
			items.append({"id": "furn_plush_sofa", "uid": "partner_sofa", "decor": true, "x2": -6, "z2": 4})
			items.append({"id": "furn_record_player", "uid": "partner_record", "decor": true, "x2": 1, "z2": 4})
			items.append({"id": "furn_bookshelf", "uid": "partner_shelf", "decor": true, "x2": 7, "z2": -9})
			items.append({"id": "furn_writing_desk", "uid": "partner_desk", "decor": true, "x2": 6, "z2": -1})
			items.append({"id": "furn_potted_plant", "uid": "partner_plant", "decor": true, "x2": 10, "z2": 5})
	return items


func incoming_units() -> int:
	var total := 0
	for qty in quantities.values():
		total += int(qty)
	return total


func storage_free() -> int:
	return STORAGE_CAPACITY - warehouse.size() - incoming_units()


func boat_free() -> int:
	return BOAT_CAPACITY - orders.size() - incoming_units()


func catalog_uid(id: String) -> String:
	if stock.has(id):
		return stock[id]
	var uid: Variant = warehouse.find_key(id)
	return uid if uid != null else ""


func request_stock(id: String, day: int, qty := 1) -> Dictionary:
	if not _is_allowed_supply(id) or qty < 1 or qty > BOAT_CAPACITY:
		return {"ok": false, "reason": "invalid_supply"}
	if inbound.has(id):
		return {"ok": false, "reason": "already_ordered"}
	if qty > boat_free():
		return {"ok": false, "reason": "boat_full"}
	if qty > storage_free():
		return {"ok": false, "reason": "warehouse_full"}
	inbound[id] = day + 1
	quantities[id] = qty
	return {"ok": true, "due": day + 1, "quantity": qty}


func manager_view() -> Dictionary:
	var fixtures := {}
	for dept in rooms:
		fixtures[dept] = []
		for i in rooms[dept].size():
			var id: String = rooms[dept][i]
			fixtures[dept].append({"slot": i, "item_id": id, "stock_id": stock.get(id, ""),
				"accepts": choices(dept, i).duplicate()})
	return {"fixtures": fixtures, "warehouse": warehouse.duplicate(), "capacity": STORAGE_CAPACITY,
		"storage_free": storage_free(), "boat_free": boat_free(), "quantities": quantities.duplicate(),
		"active_theme": active_theme.duplicate(true), "theme_request": theme_request.duplicate(true),
		"themes_visited_count": themes_visited_count}


# expected_uid protects a freshly changed display from commands based on stale observations.
func arrange(dept: String, slot: int, expected_uid: String, uid: String, day: int) -> Dictionary:
	if not rooms.has(dept) or slot < 0 or slot >= rooms[dept].size():
		return {"ok": false, "reason": "invalid_slot"}
	var row: Array = rooms[dept]
	var old: String = row[slot]
	if stock.get(old, "") != expected_uid:
		return {"ok": false, "reason": "display_changed"}
	if uid == expected_uid:
		return {"ok": false, "reason": "unchanged"}
	if uid.is_empty():
		if storage_free() <= 0:
			return {"ok": false, "reason": "warehouse_full"}
		warehouse[expected_uid] = old
		stock.erase(old)
	else:
		var id: Variant = warehouse.get(uid) if warehouse.has(uid) else stock.find_key(uid)
		if id == null or id not in choices(dept, slot):
			return {"ok": false, "reason": "incompatible_display"}
		var source := row.find(id)
		if source >= 0 and source != slot:
			if old not in choices(dept, source):
				return {"ok": false, "reason": "incompatible_display"}
			if stock.has(id):
				# Swapping the two slot labels also swaps the physical units.
				if stock[id] != uid:
					return {"ok": false, "reason": "already_displayed"}
				row[source] = old
				row[slot] = id
				return {"ok": true, "stock_id": uid}
			row[source] = old
		warehouse.erase(uid)
		if not expected_uid.is_empty():
			warehouse[expected_uid] = old
			stock.erase(old)
		row[slot] = id
		stock[id] = uid
		last_shown[id] = day
	last_shown[old] = day
	return {"ok": true, "stock_id": uid}


static func locally_managed(k: Node) -> bool:
	var ai_online: bool = bool(k.call("is_resident_ai_online_fast", "starter_uchi")) if k.has_method("is_resident_ai_online_fast") else (k.resident_gateway != null and bool(k.resident_gateway.is_resident_ai_online("starter_uchi")))
	return k.autonomy.get_owner("starter_uchi") == "autonomy" and not ai_online


func _rotate(day: int, seed_value: int) -> void:
	# Fill vacancies first. Only rotate goods that were already in storage this morning.
	var ready := warehouse.duplicate()
	var changed := {}
	for dept in rooms:
		for i in rooms[dept].size():
			var id: String = rooms[dept][i]
			if stock.has(id):
				continue
			var uid := catalog_uid(id)
			if not uid.is_empty() and arrange(dept, i, "", uid, day).ok:
				ready.erase(uid)
				changed[id] = true
	var featured := _active_theme_featured_set(day)
	var theme_start := int(active_theme.get("start_day", 0)) if not featured.is_empty() else 0
	for dept in ROTATE:
		var candidates := []
		for uid in ready:
			var id: String = ready[uid]
			if is_lake and id == "wetsuit_stripe":
				continue
			if supply[id] == dept and not stock.has(id):
				var last_d := int(last_shown.get(id, 0))
				var theme_boost := featured.has(id) and last_d < theme_start
				candidates.append({"id": id, "uid": uid, "last": last_d, "boost": theme_boost,
					"tie": Rng.hash_seed(seed_value, "cabin_goods", day, uid)})
		candidates.sort_custom(func(a, b):
			if a.boost != b.boost:
				return a.boost
			return a.last < b.last if a.last != b.last else a.tie < b.tie
		)
		var remaining: int = ROTATE[dept]
		for candidate in candidates:
			if remaining == 0:
				break
			if stock.has(candidate.id):
				continue
			var best := -1
			var priority := INF
			for i in rooms[dept].size():
				var old: String = rooms[dept][i]
				if changed.has(old) or candidate.id not in choices(dept, i):
					continue
				var rank := -1.0 if not stock.has(old) else float(last_shown.get(old, 0))
				rank += float(Rng.hash_seed(seed_value, "cabin_slot", day, old) % 10000) / 10000.0
				if rank < priority:
					priority = rank
					best = i
			if best >= 0:
				var old: String = rooms[dept][best]
				if arrange(dept, best, stock.get(old, ""), candidate.uid, day).ok:
					changed[candidate.id] = true
					remaining -= 1
	last_rotation = day


func _procure(day: int, seed_value: int) -> void:
	# Restock necessities before featured lines. Leave room for the customer's own parcels.
	for dept in ["tools", "garden", "crops", "clothes", "furniture", "accessories"]:
		for id in rooms[dept]:
			if catalog_uid(id).is_empty() and not inbound.has(id):
				request_stock(id, day)
	var featured := _active_theme_featured_set(day)
	var missing := []
	for id in supply:
		if is_lake and id == "wetsuit_stripe":
			continue
		if catalog_uid(id).is_empty() and not inbound.has(id):
			missing.append({"id": id, "feat": featured.has(id), "rank": Rng.hash_seed(seed_value, "cabin_buy", day, id)})
	missing.sort_custom(func(a, b):
		if a.feat != b.feat:
			return a.feat
		return a.rank < b.rank
	)
	var batch_cap := 5 if last_procurement == 0 else 10
	for entry in missing.slice(0, batch_cap):
		if boat_free() <= 6 or storage_free() <= 6:
			break
		request_stock(entry.id, day)
	last_procurement = day


func manage(day: int, seed_value: int, shop_occupied: bool = false) -> Dictionary:
	if shop_occupied:
		return {"ok": false, "reason": "shop_occupied"}
	# A handoff can happen after the daily assortment was chosen. Service only sold slots.
	if day == last_rotation:
		for id in pending_sales:
			var dept: String = supply[id]
			var index: int = rooms[dept].find(id)
			if index < 0 or stock.has(id):
				continue
			var uid := catalog_uid(id)
			if uid.is_empty():
				request_stock(id, day)
			else:
				arrange(dept, index, "", uid, day)
	pending_sales.clear()
	# Advance offline Pop-Up Partner Theme strictly on forward rotation days (preserves deterministic opening day & rollback immunity).
	if day > last_rotation:
		_maybe_advance_offline_theme(day, seed_value)
	# Order sold-through lines before a rotating display can replace their shelf labels.
	if day > last_procurement:
		_procure(day, seed_value)
	if day > last_rotation:
		_rotate(day, seed_value)
	return {"ok": true}


func buy(
	k: Node,
	id: String,
	uid: String,
	customer_order: bool = false,
	from_catalog: bool = false,
	actor_cid: String = "clover",
	actor_pockets: Variant = null,
	actor_wallet: Variant = null
) -> Dictionary:
	if k.has_method("is_visiting_home") and k.is_visiting_home():
		return {"ok": false, "reason": "requires_host_receipt"}
	var cid := actor_cid.strip_edges().to_lower()
	if cid.is_empty():
		cid = "clover"
	if customer_order and cid != "clover":
		return {"ok": false, "reason": "wrong_role"}
	var pk: Variant = actor_pockets if actor_pockets != null else (k.call("get_resident_pockets", cid) if k.has_method("get_resident_pockets") else k.pockets)
	var wl: Variant = actor_wallet if actor_wallet != null else (k.call("get_resident_wallet", cid) if k.has_method("get_resident_wallet") else k.wallet)
	if pk == null or wl == null:
		return {"ok": false, "reason": "unknown_resident"}
	var day := maxi(k.clock.high_water_day_key, k.clock.get_current_day_key())
	var price := int(k.db.get_item(id).get("buy_price", 0))
	if price <= 0:
		return {"ok": false, "reason": "unknown_item"}
	var stored: bool = from_catalog and known.has(id) and warehouse.get(uid) == id
	if customer_order:
		if not known.has(id) or not catalog_uid(id).is_empty():
			return {"ok": false, "reason": "catalog_changed"}
		if boat_free() <= 0:
			return {"ok": false, "reason": "boat_full"}
	else:
		if uid.is_empty() or (stock.get(id) != uid and not stored):
			return {"ok": false, "reason": "sold"}
		if not pk.can_add(id, 1, "", {"stock_id": uid}):
			return {"ok": false, "reason": "pocket_full"}
	if not wl.spend_any(price):
		return {"ok": false, "reason": "insufficient_funds"}
	if customer_order:
		uid = _issue()
		orders.append({"id": id, "uid": uid, "due": day + 1})
	else:
		var added: Dictionary = pk.add_item(id, 1, -1, "", {"stock_id": uid})
		if not bool(added.get("ok", false)):
			wl.credit_bells(price, false)
			return added
		if stored:
			warehouse.erase(uid)
		else:
			stock.erase(id)
		if not known.has(id):
			known.append(id)
		if locally_managed(k) and catalog_uid(id).is_empty():
			request_stock(id, day)
		elif not stored and not pending_sales.has(id):
			pending_sales.append(id)
	if cid == "clover" and k.nook_miles != null:
		k.nook_miles.record_stat("bells_spent", price)
		if not customer_order and (k.db.get_item_category(id) == "tool" or id.begins_with("tool_")):
			k.nook_miles.record_stat("tools_acquired", 1)
	var verb := "订购" if customer_order else "买下"
	k.villagers.life.record(k, "order" if customer_order else "buy", verb + k.db.get_item_name(id) + "  -%d G" % price,
		{"item_id": id, "stock_id": uid, "cost": price}, [cid])
	return {"ok": true, "item_id": id, "stock_id": uid, "price": price, "ordered": customer_order, "actor_cid": cid}


static func legal_dyes_for_item(db: Variant, id: String) -> Array[int]:
	var out: Array[int] = []
	if db != null and db.has_method("get_garment_def"):
		var gdef: Dictionary = db.call("get_garment_def", id) as Dictionary
		for dv in (gdef.get("dyes", []) as Array):
			var di := clampi(int(dv), 0, Closet.Maker.DYES.size() - 1)
			if not out.has(di):
				out.append(di)
	if out.is_empty():
		out.append(0)
	out.sort()
	return out


func buy_wearable_to_closet(
	k: Node,
	id: String,
	uid: String,
	dye_idx: int = 0,
	wear_now: bool = false,
	customer_order: bool = false,
	from_catalog: bool = false,
	actor_cid: String = "clover",
	actor_closet: Variant = null,
	actor_wallet: Variant = null
) -> Dictionary:
	var cid := actor_cid.strip_edges().to_lower()
	if cid.is_empty():
		cid = "clover"
	if customer_order and cid != "clover":
		return {"ok": false, "reason": "wrong_role"}
	var cl: Variant = actor_closet if actor_closet != null else (k.call("get_resident_closet", cid) if k.has_method("get_resident_closet") else k.closet)
	var wl: Variant = actor_wallet if actor_wallet != null else (k.call("get_resident_wallet", cid) if k.has_method("get_resident_wallet") else k.wallet)
	if cl == null or wl == null:
		return {"ok": false, "reason": "unknown_resident"}
	var visiting := k.has_method("is_visiting_home") and bool(k.is_visiting_home())
	if visiting and (customer_order or from_catalog):
		return {"ok": false, "reason": "forbidden"}
	if visiting and (k.multiplayer_zone() != "cabin:clothes" or not k.home_visit.ops.store_open()):
		return {"ok": false, "reason": "shop_closed"}
	var slot := Closet.slot_for_garment(id)
	if slot.is_empty():
		return buy(k, id, uid, customer_order, from_catalog, cid, null, wl)
	if is_lake and id == "wetsuit_stripe":
		return {"ok": false, "reason": "invalid_supply"}
	var legal := legal_dyes_for_item(k.db, id)
	var dv := clampi(dye_idx, 0, Closet.Maker.DYES.size() - 1)
	if not legal.has(dv):
		return {"ok": false, "reason": "illegal_dye"}
	# Catalog entries without an explicit dye picker pass dye_idx=0; auto-advance to first unowned legal dye instead of deadlocking.
	if from_catalog and dye_idx == 0 and cl.owns(id, dv):
		for cand_d in legal:
			if not cl.owns(id, cand_d):
				dv = cand_d
				break
	if cl.owns(id, dv):
		return {"ok": false, "reason": "already_owned"}
	var day := maxi(k.clock.high_water_day_key, k.clock.get_current_day_key())
	var price := int(k.db.get_item(id).get("buy_price", 0))
	if price <= 0:
		return {"ok": false, "reason": "unknown_item"}
	if customer_order:
		if not known.has(id) or not catalog_uid(id).is_empty():
			return {"ok": false, "reason": "catalog_changed"}
		if boat_free() <= 0:
			return {"ok": false, "reason": "boat_full"}
		if not wl.spend_any(price):
			return {"ok": false, "reason": "insufficient_funds"}
		var order_uid := _issue()
		orders.append({"id": id, "uid": order_uid, "due": day + 1, "dye": dv})
		if cid == "clover" and k.nook_miles != null:
			k.nook_miles.record_stat("bells_spent", price)
		k.villagers.life.record(k, "order", "订购" + k.db.get_item_name(id) + "  -%d G" % price,
			{"item_id": id, "stock_id": order_uid, "dye": dv, "cost": price, "to_closet": true}, [cid])
		return {"ok": true, "item_id": id, "stock_id": order_uid, "dye": dv, "price": price, "ordered": true, "to_closet": true, "actor_cid": cid}
	var stored: bool = from_catalog and known.has(id) and warehouse.get(uid) == id
	if uid.is_empty() or (stock.get(id) != uid and not stored):
		return {"ok": false, "reason": "sold"}
	if not wl.spend_any(price):
		return {"ok": false, "reason": "insufficient_funds"}
	if not visiting:
		if stored:
			warehouse.erase(uid)
		else:
			stock.erase(id)
		if not known.has(id):
			known.append(id)
		if locally_managed(k) and catalog_uid(id).is_empty():
			request_stock(id, day)
		elif not stored and not pending_sales.has(id):
			pending_sales.append(id)
	if not bool(cl.bootstrapped) and cl.has_method("ensure_equipped_owned"):
		cl.ensure_equipped_owned()
	cl.grant_garment(id, dv)
	var did_wear := false
	if wear_now and (cid != "clover" or k.swim_state == null or not k.swim_state.is_in_water()):
		if not (cl.is_wearing_wetsuit() and id not in Closet.WETSUIT_IDS):
			did_wear = bool(cl.equip_garment_smart(slot, id, dv).get("ok", false))
	if cid == "clover" and k.nook_miles != null:
		k.nook_miles.record_stat("bells_spent", price)
	if not visiting:
		k.villagers.life.record(k, "buy", "买下" + k.db.get_item_name(id) + "  -%d G" % price,
			{"item_id": id, "stock_id": uid, "dye": dv, "cost": price, "to_closet": true}, [cid])
	return {"ok": true, "item_id": id, "stock_id": uid, "dye": dv, "price": price, "wore": did_wear, "to_closet": true, "actor_cid": cid}


func buy_fitting_room_cart(
	k: Node,
	cart: Array,
	draft_eq: Dictionary,
	draft_var: Dictionary,
	wear_now: bool = true,
	actor_cid: String = ""
) -> Dictionary:
	var visiting := k.has_method("is_visiting_home") and bool(k.is_visiting_home())
	if visiting and (k.multiplayer_zone() != "cabin:clothes" or not k.home_visit.ops.store_open()):
		return {"ok":false,"reason":"shop_closed"}
	var cid := actor_cid.strip_edges().to_lower()
	if cid.is_empty():
		if visiting and k.has_method("get_traveler_cid"):
			cid = String(k.call("get_traveler_cid")).strip_edges().to_lower()
		else:
			cid = "clover"
	var cl: Variant = k.call("get_resident_closet", cid) if k.has_method("get_resident_closet") else k.closet
	var wl: Variant = k.call("get_resident_wallet", cid) if k.has_method("get_resident_wallet") else k.wallet
	if cl == null or wl == null:
		return {"ok": false, "reason": "not_resident"}
	var is_swim: bool = bool(k.call("is_resident_swimming", cid)) if k.has_method("is_resident_swimming") else (k.swim_state != null and k.swim_state.is_in_water())
	if is_swim:
		return {"ok": false, "reason": "swimming_forbidden"}
	if cl.is_wearing_wetsuit():
		return {"ok": false, "reason": "wetsuit_forbidden"}
	if cart.is_empty():
		return {"ok": false, "reason": "empty_cart"}
	var day := maxi(k.clock.high_water_day_key, k.clock.get_current_day_key())
	var validated: Array[Dictionary] = []
	var seen_ids: Dictionary = {}
	var total_cost := 0
	for raw in cart:
		if not (raw is Dictionary):
			return {"ok": false, "reason": "invalid_cart_entry"}
		var ed := raw as Dictionary
		var gid := String(ed.get("id", "")).strip_edges()
		var dv := clampi(int(ed.get("dye", 0)), 0, Closet.Maker.DYES.size() - 1)
		var slot := Closet.slot_for_garment(gid)
		if gid.is_empty() or slot.is_empty():
			return {"ok": false, "reason": "unknown_garment"}
		if is_lake and gid == "wetsuit_stripe":
			return {"ok": false, "reason": "invalid_supply", "garment_id": gid}
		if seen_ids.has(gid):
			continue
		var uid := String(stock.get(gid, ""))
		if uid.is_empty():
			return {"ok": false, "reason": "sold", "garment_id": gid}
		if not legal_dyes_for_item(k.db, gid).has(dv):
			return {"ok": false, "reason": "illegal_dye", "garment_id": gid}
		if cl.owns(gid, dv):
			return {"ok": false, "reason": "already_owned", "garment_id": gid}
		var price := int(k.db.get_item(gid).get("buy_price", 0))
		if price <= 0:
			return {"ok": false, "reason": "unknown_item", "garment_id": gid}
		seen_ids[gid] = true
		total_cost += price
		validated.append({"id": gid, "uid": uid, "dye": dv, "slot": slot, "price": price})
	if validated.is_empty():
		return {"ok": false, "reason": "empty_cart"}
	if not wl.spend_any(total_cost):
		return {"ok": false, "reason": "insufficient_funds", "required": total_cost}
	for it in validated:
		var gid := String(it["id"])
		var uid := String(it["uid"])
		var dv := int(it["dye"])
		var pr := int(it["price"])
		if not visiting:
			stock.erase(gid)
			if not known.has(gid):
				known.append(gid)
			if locally_managed(k) and catalog_uid(gid).is_empty():
				request_stock(gid, day)
			elif not pending_sales.has(gid):
				pending_sales.append(gid)
		cl.grant_garment(gid, dv)
		if not visiting:
			k.villagers.life.record(k, "buy", "试衣间买下" + k.db.get_item_name(gid) + "  -%d G" % pr,
				{"item_id": gid, "stock_id": uid, "dye": dv, "cost": pr, "to_closet": true}, [cid])
	if wear_now:
		# Equip "bottom" BEFORE "outfit" via equip_garment_smart, skip bottom when wearing a full dress,
		# and forbid equipping wetsuits inside the fitting room.
		var raw_outfit := String(draft_eq.get("outfit", ""))
		var next_is_wetsuit := raw_outfit in Closet.WETSUIT_IDS
		var eff_outfit := String(cl.equipped.get("outfit", "")) if (raw_outfit.is_empty() or next_is_wetsuit) else raw_outfit
		var next_is_dress := Closet.is_full_dress(eff_outfit)
		const WEAR_ORDER: Array[String] = ["bottom", "outfit", "shoes", "hat", "glasses", "clip", "back"]
		for sk in WEAR_ORDER:
			if not draft_eq.has(sk):
				continue
			if sk == "bottom" and next_is_dress:
				continue
			var eg := String(draft_eq[sk])
			var edv := int(draft_var.get(sk, 0))
			if sk == "outfit" and eg in Closet.WETSUIT_IDS:
				continue
			if cl.owns(eg, edv):
				cl.equip_garment_smart(sk, eg, edv)
	if k.nook_miles != null:
		k.nook_miles.record_stat("bells_spent", total_cost)
	return {"ok": true, "count": validated.size(), "total_cost": total_cost, "wear_now": wear_now, "actor_cid": cid}


func deliver(day: int, mailbox, db) -> void:
	var arrivals := inbound.keys()
	arrivals.sort()
	for id in arrivals:
		if day >= int(inbound[id]):
			for i in int(quantities[id]):
				warehouse[_issue()] = id
			inbound.erase(id)
			quantities.erase(id)
	for order in orders.duplicate():
		if day >= int(order.due):
			var att_meta: Dictionary = {"stock_id": order.uid}
			if order.has("dye"):
				att_meta["dye"] = int(order["dye"])
			mailbox.deliver_letter("搭档小屋", "订购到货", db.get_item_name(order.id), day,
				{"item_id": order.id, "qty": 1, "meta": att_meta})
			orders.erase(order)


static func _normalize_json_value(v: Variant) -> Variant:
	if v is int or v is float:
		return float(v)
	if v is Dictionary:
		var out_d: Dictionary = {}
		var src_d := v as Dictionary
		for k in src_d.keys():
			out_d[String(k)] = _normalize_json_value(src_d[k])
		return out_d
	if v is Array:
		var out_a: Array = []
		var src_a := v as Array
		out_a.resize(src_a.size())
		for i in range(src_a.size()):
			out_a[i] = _normalize_json_value(src_a[i])
		return out_a
	return v


static func _normalize_sell_snapshot(d: Dictionary) -> Dictionary:
	if d.is_empty():
		return {}
	var out: Dictionary = _normalize_json_value(d) as Dictionary
	if out.get("meta") is Dictionary:
		var m := out["meta"] as Dictionary
		# Running 15s food freshness ticks decrement `fresh_u` continuously while browsing the sell drawer;
		# still strictly compare `fresh_state` (e.g. fresh -> spoiled), `id`, `qty`, `variant`, `durability` & all other meta!
		m.erase("fresh_u")
		out["meta"] = m
	return out


static func sell_quote(k: Node, item: Dictionary) -> int:
	if not k.has_method("is_visiting_home") or not k.is_visiting_home():
		return Shop.quote_single_unit_sell(item,k.db,k.onboarding.native_fruit)
	var md: Dictionary = item.get("meta",{})
	var iid := String(item.get("id",""))
	if k.multiplayer_zone() != "cabin:main" or not k.home_visit.ops.store_open() or md.get("locked",false) or md.get("keepsake",false) or md.get("protected",false) or md.get("harbor_gift",false) or md.get("sell_price_override",-1) == 0:
		return 0
	if iid.ends_with("_kit") or iid.ends_with("_pass") or "ticket" in iid or "voucher" in iid:
		return 0
	return k.town_hall.apply_sell_unit_price(Shop.quote_single_unit_sell(item,k.db,k.tile_map.native_fruit))


static func sell(
	k: Node,
	slot: int,
	expected: Dictionary,
	automatic: bool,
	harvest := false,
	qty: int = 1,
	actor_cid: String = "clover",
	actor_pockets: Variant = null,
	actor_wallet: Variant = null
) -> Dictionary:
	var cid := actor_cid.strip_edges().to_lower()
	if cid.is_empty():
		cid = "clover"
	var pk: Variant = actor_pockets if actor_pockets != null else (k.call("get_resident_pockets", cid) if k.has_method("get_resident_pockets") else k.pockets)
	var wl: Variant = actor_wallet if actor_wallet != null else (k.call("get_resident_wallet", cid) if k.has_method("get_resident_wallet") else k.wallet)
	if pk == null or wl == null:
		return {"ok": false, "reason": "unknown_resident"}
	var item: Dictionary = pk.get_slot(slot)
	# JSON-RPC turns integer quantities into floats; also tolerate volatile fresh_u timer ticks on the exact same slot item.
	if item.is_empty() or (item != expected and _normalize_sell_snapshot(item) != _normalize_sell_snapshot(expected)):
		return {"ok": false, "reason": "item_changed"}
	var meta: Dictionary = item.get("meta", {}) if (item.get("meta") is Dictionary) else {}
	var is_locked_meta := bool(meta.get("protected", false)) or bool(meta.get("locked", false)) or bool(meta.get("keepsake", false))
	if slot == pk.equipped_slot or is_locked_meta or (automatic and meta.has("gift_from")):
		return {"ok": false, "reason": "protected"}
	var unit_price := sell_quote(k, item)
	var have_qty := maxi(1, int(item.get("qty", 1)))
	if qty <= 0 or qty > have_qty:
		return {"ok": false, "reason": "invalid_qty"}
	var sell_qty := qty
	var price := unit_price * sell_qty
	if unit_price <= 0 or price <= 0 or not wl.can_credit_bells(price):
		return {"ok": false, "reason": "cannot_sell"}
	var removed: Dictionary = pk.remove_slot(slot, sell_qty)
	if not removed.ok:
		return removed
	var payment: Dictionary = wl.credit_bells(price)
	if payment.ok:
		if cid == "clover" and k.nook_miles != null:
			k.nook_miles.record_stat("bells_earned", price)
		var visiting := k.has_method("is_visiting_home") and bool(k.is_visiting_home())
		if not visiting and not harvest:
			var qty_suffix := (" ×%d" % sell_qty) if sell_qty > 1 else ""
			k.villagers.life.record(k, "sell", "卖出%s%s  +%d G" % [k.db.get_item_name(item.id), qty_suffix, price],
				{"item_id": item.id, "qty": sell_qty, "earned": price, "stock_id": meta.get("stock_id", "")}, [cid])
	payment["price"] = price
	payment["qty"] = sell_qty
	payment["actor_cid"] = cid
	return payment


func to_dict() -> Dictionary:
	return {"upstairs_decor": upstairs_decor, "layout_version": LAYOUT_VERSION, "stock": stock, "inbound": inbound, "quantities": quantities,
		"orders": orders, "known": known, "serial": serial, "rooms": rooms, "warehouse": warehouse,
		"last_rotation": last_rotation, "last_procurement": last_procurement, "last_shown": last_shown,
		"pending_sales": pending_sales, "is_lake": is_lake,
		"active_theme": active_theme, "theme_request": theme_request,
		"last_theme_start_day": last_theme_start_day, "last_theme_end_day": last_theme_end_day,
		"themes_visited_count": themes_visited_count}.duplicate(true)


func from_dict(d: Dictionary) -> void:
	upstairs_decor = d.get("upstairs_decor", []).duplicate(true) if d.get("upstairs_decor") is Array else []
	serial = -1
	is_lake = false
	active_theme = {}
	theme_request = {}
	last_theme_start_day = 0
	last_theme_end_day = 0
	themes_visited_count = 0
	if not (_positive_int(d.get("serial")) and _positive_int(d.get("layout_version", 1))
			and d.get("stock") is Dictionary and d.get("orders") is Array
			and d.get("known") is Array and d.get("inbound") is Dictionary):
		return
	stock = d.stock.duplicate()
	inbound = d.inbound.duplicate()
	orders = d.orders.duplicate(true)
	known = d.known.duplicate()
	pending_sales = []
	serial = int(d.serial)
	var version := int(d.get("layout_version", 1))
	rooms = initial.duplicate(true)
	warehouse = {}
	quantities = {}
	last_shown = {}
	last_rotation = 0
	last_procurement = 0
	if version in [3, 4]:
		if not (d.get("rooms") is Dictionary and d.get("warehouse") is Dictionary and d.get("quantities") is Dictionary and d.get("last_shown") is Dictionary
				and d.get("pending_sales", []) is Array and _nonnegative_int(d.get("last_rotation")) and _nonnegative_int(d.get("last_procurement"))):
			serial = -1
			return
		pending_sales = d.get("pending_sales", []).duplicate()
		rooms = d.rooms.duplicate(true)
		warehouse = d.warehouse.duplicate()
		quantities = d.quantities.duplicate()
		last_shown = d.last_shown.duplicate()
		last_rotation = int(d.get("last_rotation", -1))
		last_procurement = int(d.get("last_procurement", -1))
		is_lake = bool(d.get("is_lake", false))
		# Normalize JSON floats in integer-valued maps so to_dict() roundtrips cleanly.
		for k_in in inbound.keys():
			if _positive_int(inbound[k_in]):
				inbound[k_in] = int(inbound[k_in])
		for k_q in quantities.keys():
			if _positive_int(quantities[k_q]):
				quantities[k_q] = int(quantities[k_q])
		for k_ls in last_shown.keys():
			if _positive_int(last_shown[k_ls]):
				last_shown[k_ls] = int(last_shown[k_ls])
		if version == 4:
			var at_v: Variant = d.get("active_theme", {})
			var tr_v: Variant = d.get("theme_request", {})
			if not (at_v is Dictionary and tr_v is Dictionary
					and _nonnegative_int(d.get("last_theme_start_day", 0))
					and _nonnegative_int(d.get("last_theme_end_day", 0))
					and _nonnegative_int(d.get("themes_visited_count", 0))):
				serial = -1
				return
			last_theme_start_day = int(d.get("last_theme_start_day", 0))
			last_theme_end_day = int(d.get("last_theme_end_day", 0))
			themes_visited_count = int(d.get("themes_visited_count", 0))
			var at_d := at_v as Dictionary
			if not at_d.is_empty():
				if not (_positive_int(at_d.get("start_day")) and _positive_int(at_d.get("end_day")) and at_d.get("featured_skus") is Array):
					serial = -1
					return
				var skus_norm: Array[String] = []
				for sv in (at_d["featured_skus"] as Array):
					if not (sv is String):
						serial = -1
						return
					skus_norm.append(String(sv))
				active_theme = {
					"id": String(at_d.get("id", "")),
					"title": String(at_d.get("title", "")),
					"tagline": String(at_d.get("tagline", "")),
					"author": String(at_d.get("author", "local")),
					"start_day": int(at_d["start_day"]),
					"end_day": int(at_d["end_day"]),
					"featured_skus": skus_norm,
					"banner_design_id": String(at_d.get("banner_design_id", "")),
					"browsed_stamped": bool(at_d.get("browsed_stamped", false)),
				}
			var tr_d := tr_v as Dictionary
			if not tr_d.is_empty():
				if not (tr_d.get("tag") is String and _nonnegative_int(tr_d.get("day", 0))):
					serial = -1
					return
				theme_request = {
					"tag": String(tr_d["tag"]),
					"note": String(tr_d.get("note", "")),
					"day": int(tr_d.get("day", 0)),
				}

	elif version in [1, 2]:
		for id in inbound:
			quantities[id] = 1
	else:
		serial = -1
	# First release had 18 slots. Only issue ids for newly introduced product lines.
	if version == 1 and serial >= 18:
		var original := ["furn_bookshelf", "furn_plush_sofa", "furn_wooden_table", "furn_wooden_chair", "furn_potted_plant", "furn_record_player",
			"canvas_tee", "canvas_dress", "coat_check", "dress_whale", "tool_flimsy_rod", "tool_flimsy_net", "tool_flimsy_axe",
			"tool_flimsy_shovel", "tool_flimsy_watering_can", "seed_rose_red", "start_tomato", "fruit_apple"]
		for products in rooms.values():
			for id in products:
				if id not in original and not stock.has(id) and not known.has(id):
					stock[id] = _issue()

	if version in [1, 2]:
		for products in initial.values():
			for id in products:
				if not stock.has(id) and not known.has(id):
					serial = -1
					return
	_migrate_retired_items()


func _migrate_retired_items() -> void:
	## Seamlessly migrate retired slingshot / ladder shelf entries in existing saves to standard shovel.
	const RETIRED_IDS: Array[String] = ["tool_slingshot", "tool_ladder"]
	const NEW_ID := "tool_shovel"
	for old_id in RETIRED_IDS:
		if rooms.get("tools") is Array:
			var t_arr: Array = rooms["tools"]
			var idx := t_arr.find(old_id)
			if idx >= 0:
				if t_arr.has(NEW_ID):
					var replacement := ""
					var default_tools: Array = initial["tools"] as Array
					if idx < default_tools.size() and not t_arr.has(default_tools[idx]):
						replacement = String(default_tools[idx])
					else:
						for dt_v in default_tools:
							var dt_s := String(dt_v)
							if not t_arr.has(dt_s):
								replacement = dt_s
								break
					t_arr[idx] = replacement if not replacement.is_empty() else NEW_ID
				else:
					t_arr[idx] = NEW_ID
			# Ensure each tool slot matches its fixed initial tool slot when a duplicate migration occurred.
			var def_t: Array = initial["tools"] as Array
			if t_arr.size() == def_t.size() and t_arr.has(NEW_ID):
				for ti in range(t_arr.size()):
					var cur_t := String(t_arr[ti])
					if cur_t != String(def_t[ti]) and cur_t == NEW_ID and String(def_t[ti]) not in t_arr:
						t_arr[ti] = def_t[ti]
		if stock.has(old_id):
			var uid_old: Variant = stock[old_id]
			stock.erase(old_id)
			if not stock.has(NEW_ID):
				stock[NEW_ID] = uid_old
			elif storage_free() > 0:
				warehouse[String(uid_old)] = NEW_ID
		for w_uid in warehouse.keys():
			if String(warehouse[w_uid]) == old_id:
				warehouse[w_uid] = NEW_ID
		var k_idx := known.find(old_id)
		if k_idx >= 0:
			known.remove_at(k_idx)
			if not known.has(NEW_ID):
				known.append(NEW_ID)
		var ps_idx := pending_sales.find(old_id)
		if ps_idx >= 0:
			pending_sales.remove_at(ps_idx)
			if not pending_sales.has(NEW_ID):
				pending_sales.append(NEW_ID)
		if inbound.has(old_id):
			var in_due := int(inbound[old_id])
			inbound.erase(old_id)
			if not inbound.has(NEW_ID):
				inbound[NEW_ID] = in_due
			else:
				inbound[NEW_ID] = mini(int(inbound[NEW_ID]), in_due)
		if quantities.has(old_id):
			var q_old := int(quantities[old_id])
			quantities.erase(old_id)
			if inbound.has(NEW_ID):
				if not quantities.has(NEW_ID):
					quantities[NEW_ID] = clampi(q_old, 1, BOAT_CAPACITY)
				else:
					var cur_q := int(quantities[NEW_ID])
					var max_add := mini(BOAT_CAPACITY - cur_q, mini(boat_free(), storage_free()))
					quantities[NEW_ID] = cur_q + maxi(0, mini(q_old, max_add))
		if last_shown.has(old_id):
			var ls_old: Variant = last_shown[old_id]
			last_shown.erase(old_id)
			if not last_shown.has(NEW_ID):
				last_shown[NEW_ID] = ls_old
		for ord_v in orders:
			if ord_v is Dictionary and String((ord_v as Dictionary).get("id", "")) == old_id:
				(ord_v as Dictionary)["id"] = NEW_ID


func valid() -> bool:
	if serial < 58 or rooms.size() != initial.size() or last_rotation < 0 or last_procurement < 0:
		return false
	var slots := {}
	for dept in initial:
		if not rooms.get(dept) is Array or rooms[dept].size() != initial[dept].size():
			return false
		for i in rooms[dept].size():
			var id: Variant = rooms[dept][i]
			if not id is String or slots.has(id) or id not in choices(dept, i):
				return false
			slots[id] = true
	var seen := {}
	for id in known:
		if not id is String or not supply.has(id) or seen.has(id):
			return false
		seen[id] = true
	for id in pending_sales:
		if not seen.erase(id):
			return false
	var uids := {}
	for id in stock:
		if not slots.has(id) or not _valid_uid(stock[id], uids):
			return false
	for uid in warehouse:
		if not supply.has(warehouse[uid]) or not _valid_uid(uid, uids):
			return false
	if quantities.size() != inbound.size():
		return false
	for id in inbound:
		if not supply.has(id) or not _positive_int(inbound[id]) or not _positive_int(quantities.get(id)) or quantities[id] > BOAT_CAPACITY:
			return false
	if boat_free() < 0 or storage_free() < 0:
		return false
	for id in last_shown:
		if not supply.has(id) or not _positive_int(last_shown[id]):
			return false
	for order in orders:
		if not order is Dictionary or not known.has(order.get("id")) or not _positive_int(order.get("due")) or not _valid_uid(order.get("uid"), uids):
			return false
		if order.has("dye") and (not _nonnegative_int(order.get("dye")) or int(order.get("dye")) >= Closet.Maker.DYES.size()):
			return false
	if not (_nonnegative_int(last_theme_start_day) and _nonnegative_int(last_theme_end_day) and _nonnegative_int(themes_visited_count)):
		return false
	if not active_theme.is_empty():
		var t_title: Variant = active_theme.get("title", "")
		var t_tag: Variant = active_theme.get("tagline", "")
		var t_auth: Variant = active_theme.get("author", "")
		var t_sd: Variant = active_theme.get("start_day", 0)
		var t_ed: Variant = active_theme.get("end_day", 0)
		var t_skus: Variant = active_theme.get("featured_skus", null)
		if not (t_title is String and t_tag is String and t_auth is String and _positive_int(t_sd) and _positive_int(t_ed) and t_skus is Array):
			return false
		var title_s := String(t_title)
		var tag_s := String(t_tag)
		var auth_s := String(t_auth)
		if title_s.is_empty() or title_s.length() > 14 or tag_s.length() > 36:
			return false
		if not (auth_s in ["local", "starter_uchi"]):
			return false
		if auth_s == "local" and not tag_s.is_empty():
			return false
		var dur_d := int(t_ed) - int(t_sd) + 1
		if dur_d < THEME_MIN_DAYS or dur_d > THEME_MAX_DAYS:
			return false
		var skus_a := t_skus as Array
		if skus_a.size() < THEME_MIN_SKUS or skus_a.size() > THEME_MAX_SKUS:
			return false
		var seen_f: Dictionary = {}
		for fv in skus_a:
			if not (fv is String):
				return false
			var fs := String(fv)
			if seen_f.has(fs) or not _is_allowed_supply(fs):
				return false
			seen_f[fs] = true
	if not theme_request.is_empty():
		var r_tag: Variant = theme_request.get("tag", "")
		var r_note: Variant = theme_request.get("note", "")
		var r_day: Variant = theme_request.get("day", -1)
		if not (r_tag is String and r_note is String and _nonnegative_int(r_day)):
			return false
		var r_tag_s := String(r_tag)
		if not VALID_THEME_REQUEST_TAGS.has(r_tag_s) or String(r_note).length() > 60:
			return false
		if is_lake and r_tag_s == "harbor":
			return false
	return true


static func _nonnegative_int(value: Variant) -> bool:
	return (value is int or value is float) and value >= 0 and value == int(value)


static func _positive_int(value: Variant) -> bool:
	return _nonnegative_int(value) and value > 0


func _valid_uid(uid: Variant, seen: Dictionary) -> bool:
	if not uid is String or seen.has(uid):
		return false
	var n := int(uid.trim_prefix("cabin_"))
	seen[uid] = true
	return n > 0 and n <= serial and uid == "cabin_%d" % n
