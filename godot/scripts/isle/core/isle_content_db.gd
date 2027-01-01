extends RefCounted
class_name IsleContentDB
## Authoritative read-only content catalog for MaiValley dual-resident world.
## Loads localization, items_core, nook_miles, recipes_diy, critters_fish, and critters_bugs.
## Auto-registers fish and bugs into `items` so pockets, sales, and 3D thumb baker
## share ONE unified authoritative ID space.

const PATH_L10N := "res://assets/isle_data/localization_zh.json"
const PATH_ITEMS := "res://assets/isle_data/items_core.json"
const PATH_MILES := "res://assets/isle_data/nook_miles.json"
const PATH_DIY := "res://assets/isle_data/recipes_diy.json"
const PATH_FISH := "res://assets/isle_data/critters_fish.json"
const PATH_BUGS := "res://assets/isle_data/critters_bugs.json"
const PATH_VILLAGERS := "res://assets/isle_data/villagers_pool.json"
const PATH_TOWN_HALL := "res://assets/isle_data/town_hall.json"
const PATH_CONSTRUCTION := "res://assets/isle_data/construction.json"
const PATH_MYSTERY := "res://assets/isle_data/mystery_islands.json"
const PATH_SEA := "res://assets/isle_data/critters_sea.json"
const PATH_CLOTHING_M5 := "res://assets/isle_data/clothing_m5.json"
const PATH_VISITORS := "res://assets/isle_data/visitors.json"
const PATH_M6 := "res://assets/isle_data/m6_eval_concert.json"
const PATH_M7 := "res://assets/isle_data/m7_flora_farm_cafe.json"
const PATH_M8 := "res://assets/isle_data/m8_seasonal_events.json"

const GARMENT_COLORS := {
	"canvas_tee": "#74ADA4", "canvas_dress": "#CE868C", "canvas_coat": "#D8C2AE", "canvas_cap": "#E8DEC8",
	"dress_starcat": "#525694", "dress_scholar": "#D87A44", "dress_dragon": "#E4E0F4", "dress_lady": "#545A9A", "dress_maid": "#4E506A",
	"hat_starcat": "#6C8CE0", "hat_sunflower_bow": "#EE9638", "hat_dragon_horns": "#D8CECE", "hat_lady_bonnet": "#585EA2", "hat_maid_mask": "#525470",
	"coat_check": "#B78455", "dress_whale": "#708BCB",
	"coat_post": "#B79050", "coat_school": "#CFAE84", "base_daily": "#FFF4DF",
	"skirt_pleated": "#985469", "pants_short": "#59607A", "pants_long": "#59607A",
	"skirt_starcat": "#525694", "skirt_scholar": "#D87A44", "skirt_dragon": "#D8D2EE", "skirt_lady": "#545A9A", "skirt_maid": "#4E506A",
	"skirt_whale_maid": "#4F6EA8", "skirt_silver_rose": "#8C9ECE",
	"shoes_boots": "#93572D", "shoes_canvas": "#5882B0", "shoes_maryjane": "#A23842",
	"shoes_rain": "#F09B59", "shoes_sandals": "#C89B62",
	"beret_clover": "#87574B", "band_lace": "#D6D2E5", "glasses_round": "#735541",
	"glasses_sunglasses": "#3A3E5E", "glasses_half_rim": "#6E3E2C", "glasses_monocle": "#E4BE62",
	"top_poncho": "#D4B896", "dress_overalls": "#4E6D96", "top_scarf_knit": "#A83E48",
	"top_haori": "#364A78", "top_apron_shirt": "#5C7A5B", "top_cropped_jacket": "#546850",
	"top_off_shoulder": "#E8B2BE", "top_asymmetric": "#6D6896",
	"pants_cargo": "#5E6E54", "pants_flare": "#4C6B94", "pants_pumpkin": "#CF7E56",
	"pants_skort": "#485570", "skirt_mermaid": "#3C6E78", "skirt_highlow": "#9C3C52",
	"hat_bucket": "#E8DAC2", "hat_headphones": "#D86854", "hat_aviator": "#7C4B32",
	"hat_bunny_floppy": "#F6F1EB", "hat_bamboo_cone": "#D8B874", "hat_crown": "#F0C85C",
	"shoes_geta": "#D6AC78", "shoes_snow_boots": "#B88254", "shoes_slippers": "#E8A8B2", "shoes_lace_sandals": "#9C5C3A",
	"back_satchel": "#965C3A", "back_windup_key": "#E2B658",
	"back_guitar": "#D49A5E", "back_bunny_tail": "#F6F2EC",
	"pin_daisy": "#E4BC5C", "pin_bow": "#CA4A67", "pin_leaf": "#6DA44D", "pin_star": "#FFB846",
}

static var _static_cache: Dictionary = {}
static var _shared_instance: IsleContentDB = null

var load_errors: Array[String] = []
var _cached_furniture_drop_pool: Array[String] = []
var _cached_shell_pool: Array[String] = []
var _cached_lake_forage_pool: Array[String] = []
var _cached_native_fruit_candidates: Array[String] = []
var _cached_starter_recipe_ids: Array[String] = []

var l10n: Dictionary = {}
var npcs: Dictionary = {}
var items: Dictionary = {}
var _static_item_ids: Dictionary = {} # item_id -> true (immutable static IDs!)
var milestones: Array = []
var milestones_by_id: Dictionary = {}
var miles_plus_pool: Array = []
var arrival_guide_steps: Array = []
var arrival_steps_by_id: Dictionary = {}
var recipes: Array = []
var recipes_by_id: Dictionary = {}
var fish: Array = []
var fish_by_id: Dictionary = {}
var bugs: Array = []
var bugs_by_id: Dictionary = {}
var villagers_pool: Array = []
var villagers_by_id: Dictionary = {}
var personalities: Dictionary = {}
var hobbies: Dictionary = {}
var town_hall_data: Dictionary = {}
var reactions: Array = []
var reactions_by_id: Dictionary = {}
var construction_data: Dictionary = {}
var bridges_by_id: Dictionary = {}
var inclines_by_id: Dictionary = {}
var mystery_archetypes: Array = []
var sea_creatures: Array = []
var sea_by_id: Dictionary = {}
var clothing_m5: Dictionary = {}
var garments_by_id: Dictionary = {}
var visitors_data: Dictionary = {}
var m6_data: Dictionary = {}
var songs_m6: Array = []
var songs_by_id: Dictionary = {}
var hha_overrides: Dictionary = {}
var m7_data: Dictionary = {}
var flower_species: Dictionary = {}
var crops_by_id: Dictionary = {}
var gyroids_by_id: Dictionary = {}
var cafe_brews: Array = []
var cafe_milestones: Array = []
var m8_data: Dictionary = {}
var seasonal_events_by_id: Dictionary = {}
var loaded: bool = false


static func get_shared() -> IsleContentDB:
	if _shared_instance == null:
		_shared_instance = IsleContentDB.new()
		_shared_instance.load_all()
	return _shared_instance


static func clear_static_cache() -> void:
	_static_cache.clear()
	_shared_instance = null


static func _build_static_cache(out_errors: Array[String]) -> Dictionary:
	## Parses all 16 authoritative JSON tables ONCE without redundant .duplicate(true) copies.
	var c_l10n := _load_json_checked(PATH_L10N, out_errors)
	var items_doc := _load_json_checked(PATH_ITEMS, out_errors)
	var miles_doc := _load_json_checked(PATH_MILES, out_errors)
	var diy_doc := _load_json_checked(PATH_DIY, out_errors)
	var fish_doc := _load_json_checked(PATH_FISH, out_errors)
	var bugs_doc := _load_json_checked(PATH_BUGS, out_errors)
	var vil_doc := _load_json_checked(PATH_VILLAGERS, out_errors)
	var th_doc := _load_json_checked(PATH_TOWN_HALL, out_errors)
	var con_doc := _load_json_checked(PATH_CONSTRUCTION, out_errors)
	var mys_doc := _load_json_checked(PATH_MYSTERY, out_errors)
	var sea_doc := _load_json_checked(PATH_SEA, out_errors)
	var clo_doc := _load_json_checked(PATH_CLOTHING_M5, out_errors)
	var vis_doc := _load_json_checked(PATH_VISITORS, out_errors)
	var m6_doc := _load_json_checked(PATH_M6, out_errors)
	var m7_doc := _load_json_checked(PATH_M7, out_errors)
	var m8_doc := _load_json_checked(PATH_M8, out_errors)

	if not out_errors.is_empty():
		return {}

	var c_npcs: Dictionary = c_l10n.get("npcs", {}) as Dictionary if (c_l10n.get("npcs") is Dictionary) else {}
	var c_items: Dictionary = items_doc.get("items", {}) as Dictionary if (items_doc.get("items") is Dictionary) else {}
	# Normalize wearable_slot on clothing items (e.g. wetsuits declaring "slot" in items_core.json)
	for ik in c_items.keys():
		if c_items[ik] is Dictionary:
			var id_d: Dictionary = c_items[ik] as Dictionary
			if String(id_d.get("category", "")) == "clothing" and not id_d.has("wearable_slot") and id_d.has("slot"):
				id_d["wearable_slot"] = String(id_d.get("slot", "outfit"))

	var c_milestones: Array = miles_doc.get("milestones", []) as Array if (miles_doc.get("milestones") is Array) else []
	var c_milestones_by_id: Dictionary = {}
	for m in c_milestones:
		if m is Dictionary:
			var mid := String((m as Dictionary).get("id", ""))
			if mid != "":
				c_milestones_by_id[mid] = m
	var c_miles_plus_pool: Array = miles_doc.get("miles_plus_pool", []) as Array if (miles_doc.get("miles_plus_pool") is Array) else []
	var c_arrival_guide_steps: Array = miles_doc.get("arrival_guide_steps", []) as Array if (miles_doc.get("arrival_guide_steps") is Array) else []
	var c_arrival_steps_by_id: Dictionary = {}
	for ag in c_arrival_guide_steps:
		if ag is Dictionary:
			var ag_id := String((ag as Dictionary).get("id", ""))
			if ag_id != "":
				c_arrival_steps_by_id[ag_id] = ag

	var c_recipes: Array = diy_doc.get("recipes", []) as Array if (diy_doc.get("recipes") is Array) else []
	preload("res://scripts/isle/pasture/almanac.gd").register(c_items,c_recipes)
	var c_recipes_by_id: Dictionary = {}
	for r in c_recipes:
		if r is Dictionary:
			var rid := String((r as Dictionary).get("id", ""))
			if rid != "":
				c_recipes_by_id[rid] = r

	var c_fish: Array = fish_doc.get("fish", []) as Array if (fish_doc.get("fish") is Array) else []
	var c_fish_by_id: Dictionary = {}
	for f in c_fish:
		if f is Dictionary:
			var fd := f as Dictionary
			var fid := String(fd.get("id", ""))
			if fid != "":
				c_fish_by_id[fid] = fd
				if not c_items.has(fid):
					var f_item: Dictionary = {
						"name": String(fd.get("name", fid)),
						"category": "fish",
						"stack_limit": 1,
						"durability_max": 0,
						"sell_price": int(fd.get("price", 150)),
						"buy_price": 0,
						"icon": "fish",
						"color": String(fd.get("color", "#7CA4B4")),
						"habitat": String(fd.get("habitat", "river")),
						"biome": String(fd.get("biome", "both")),
						"shadow": int(fd.get("shadow", 2)),
						"tags": ["critter", "fish", "donatable"],
					}
					var f_bf := get_def_biome_filter(fd)
					if not f_bf.is_empty():
						f_item["biome_filter"] = f_bf
					c_items[fid] = f_item

	var c_bugs: Array = bugs_doc.get("bugs", []) as Array if (bugs_doc.get("bugs") is Array) else []
	var c_bugs_by_id: Dictionary = {}
	for b in c_bugs:
		if b is Dictionary:
			var bd := b as Dictionary
			var bid := String(bd.get("id", ""))
			if bid != "":
				c_bugs_by_id[bid] = bd
				if not c_items.has(bid):
					var b_item: Dictionary = {
						"name": String(bd.get("name", bid)),
						"category": "bug",
						"stack_limit": 1,
						"durability_max": 0,
						"sell_price": int(bd.get("price", 160)),
						"buy_price": 0,
						"icon": "butterfly",
						"color": String(bd.get("color", "#EED264")),
						"accent": String(bd.get("accent", "#422A2D")),
						"mesh_kind": String(bd.get("mesh_kind", "butterfly")),
						"habitat": String(bd.get("habitat", "flying")),
						"biome": String(bd.get("biome", "both")),
						"tags": ["critter", "bug", "donatable"],
					}
					var b_bf := get_def_biome_filter(bd)
					if not b_bf.is_empty():
						b_item["biome_filter"] = b_bf
					c_items[bid] = b_item

	# M4 Villagers Pool + auto-registered Framed Villager Photos!
	var c_personalities: Dictionary = vil_doc.get("personalities", {}) as Dictionary if (vil_doc.get("personalities") is Dictionary) else {}
	var c_hobbies: Dictionary = vil_doc.get("hobbies", {}) as Dictionary if (vil_doc.get("hobbies") is Dictionary) else {}
	var c_villagers_pool: Array = vil_doc.get("villagers", []) as Array if (vil_doc.get("villagers") is Array) else []
	var c_villagers_by_id: Dictionary = {}
	for v_it in c_villagers_pool:
		if v_it is Dictionary:
			var vd := v_it as Dictionary
			var vid := String(vd.get("id", ""))
			if vid != "":
				c_villagers_by_id[vid] = vd
				if not c_npcs.has(vid):
					c_npcs[vid] = {
						"id": vid,
						"name": String(vd.get("name", vid)),
						"role": "海岛居民",
						"personality": String(vd.get("personality", "normal")),
						"hobby": String(vd.get("hobby", "nature")),
						"nameplate_bg": String(vd.get("nameplate_bg", "#E7A37B")),
						"nameplate_fg": String(vd.get("nameplate_fg", "#231918")),
						"voice_pitch": float(vd.get("voice_pitch", 1.0)),
						"appearance_seed": String(vd.get("sprite_id", "clover")),
					}
				var photo_id := "photo_%s" % vid
				if not c_items.has(photo_id):
					c_items[photo_id] = {
						"name": "%s的相框照片" % String(vd.get("name", vid)),
						"category": "furniture",
						"stack_limit": 1,
						"sell_price": 10,
						"buy_price": 0,
						"icon": "star",
						"color": String(vd.get("nameplate_bg", "#E7A37B")),
						"fp": [1, 1],
						"place": "surface",
						"villager_id": vid,
						"tags": ["furniture", "photo", "villager_photo"],
					}

	# M4 Town Hall (Ordinances, Tunes, Reactions)
	var c_reactions: Array = th_doc.get("reactions", []) as Array if (th_doc.get("reactions") is Array) else []
	var c_reactions_by_id: Dictionary = {}
	for r_it in c_reactions:
		if r_it is Dictionary:
			var rcd := r_it as Dictionary
			var rcid := String(rcd.get("id", ""))
			if rcid != "":
				c_reactions_by_id[rcid] = rcd

	# M4 Construction (5 Bridges & 4 Inclines)
	var c_bridges_by_id: Dictionary = {}
	for br in (con_doc.get("bridges", []) as Array if (con_doc.get("bridges") is Array) else []):
		if br is Dictionary:
			var brd := br as Dictionary
			var brid := String(brd.get("id", ""))
			if brid != "":
				c_bridges_by_id[brid] = brd
	var c_inclines_by_id: Dictionary = {}
	for inc in (con_doc.get("inclines", []) as Array if (con_doc.get("inclines") is Array) else []):
		if inc is Dictionary:
			var incd := inc as Dictionary
			var incid := String(incd.get("id", ""))
			if incid != "":
				c_inclines_by_id[incid] = incd

	# M4 Mystery Island Archetypes
	var c_mystery_archetypes: Array = mys_doc.get("archetypes", []) as Array if (mys_doc.get("archetypes") is Array) else []

	# M5 Deep-Sea Creatures (32 species; zero donatable tags — museum module removed)
	var c_sea_creatures: Array = sea_doc.get("sea_creatures", []) as Array if (sea_doc.get("sea_creatures") is Array) else []
	var c_sea_by_id: Dictionary = {}
	for sc_v in c_sea_creatures:
		if sc_v is Dictionary:
			var scd := sc_v as Dictionary
			var scid := String(scd.get("id", ""))
			if scid != "":
				c_sea_by_id[scid] = scd
				if not c_items.has(scid):
					var s_item: Dictionary = {
						"name": String(scd.get("name", scid)),
						"category": "sea",
						"stack_limit": 1,
						"durability_max": 0,
						"sell_price": int(scd.get("price", 500)),
						"buy_price": 0,
						"icon": "snorkel",
						"color": String(scd.get("color", "#68B4C4")),
						"accent": String(scd.get("accent", "#FAF4E6")),
						"mesh_kind": String(scd.get("mesh_kind", "bivalve_fan")),
						"shadow": int(scd.get("shadow", 2)),
						"speed": int(scd.get("speed", 1)),
						"bubble": String(scd.get("bubble", "pulse")),
						"habitat": "deep_sea",
						"biome": String(scd.get("biome", "island")),
						"tags": ["critter", "sea"],
					}
					var s_bf := get_def_biome_filter(scd)
					if not s_bf.is_empty():
						s_item["biome_filter"] = s_bf
					c_items[scid] = s_item

	# M5 Tailor Clothing & Wetsuit Catalog + Visitor Data
	# S1-P1-15: Skip synthesizing items for `seasonal_event: true` garments so M8 registers their full metadata (sell_price, place, fp, tags)!
	var c_garments_by_id: Dictionary = {}
	for gv in (clo_doc.get("garments", []) as Array if (clo_doc.get("garments") is Array) else []):
		if gv is Dictionary:
			var gd := gv as Dictionary
			var gid := String(gd.get("id", ""))
			if gid != "":
				c_garments_by_id[gid] = gd
				if not c_items.has(gid) and not bool(gd.get("seasonal_event", false)):
					var slot_s := String(gd.get("slot", "outfit"))
					var ic_s := "shoes" if slot_s == "shoes" else ("hat" if slot_s == "hat" else ("pants" if slot_s == "bottom" else "shirt"))
					var g_price := int(gd.get("price", 0))
					c_items[gid] = {
						"name": String(gd.get("name", gid)),
						"short": String(gd.get("short", "")),
						"category": "clothing",
						"stack_limit": 1,
						"buy_price": g_price,
						"sell_price": int(g_price / 4),
						"wearable_slot": slot_s,
						"garment_id": gid,
						"icon": ic_s,
						"color": GARMENT_COLORS.get(gid, "#927568"),
					}

	# M5 Auto-registered 3D Specimen Trophy Furniture for Visitor Bug/Fish Commissions!
	for f_v in c_fish:
		if f_v is Dictionary:
			var fd2 := f_v as Dictionary
			var fid2 := String(fd2.get("id", ""))
			var mfid := "model_%s" % fid2
			if not fid2.is_empty() and not c_items.has(mfid):
				var sh_m: int = int(fd2.get("shadow", 2))
				var fp_m: Array = [4, 2] if sh_m >= 2 else [2, 2]
				var pl_m: String = "floor" if sh_m >= 5 else "surface"
				c_items[mfid] = {
					"name": "%s标本模型" % String(fd2.get("name", fid2)),
					"category": "furniture",
					"stack_limit": 1,
					"sell_price": int(fd2.get("price", 150)) * 3,
					"buy_price": 0,
					"icon": "fish",
					"color": String(fd2.get("color", "#7CA4B4")),
					"fp": fp_m,
					"place": pl_m,
					"specimen_critter_id": fid2,
					"specimen_kind": "fish",
					"tags": ["furniture", "specimen_model"],
				}
	for b_v in c_bugs:
		if b_v is Dictionary:
			var bd2 := b_v as Dictionary
			var bid2 := String(bd2.get("id", ""))
			var mbid := "model_%s" % bid2
			if not bid2.is_empty() and not c_items.has(mbid):
				c_items[mbid] = {
					"name": "%s标本模型" % String(bd2.get("name", bid2)),
					"category": "furniture",
					"stack_limit": 1,
					"sell_price": int(bd2.get("price", 160)) * 3,
					"buy_price": 0,
					"icon": "butterfly",
					"color": String(bd2.get("color", "#EED264")),
					"accent": String(bd2.get("accent", "#422A2D")),
					"fp": [2, 2],
					"place": "surface",
					"specimen_critter_id": bid2,
					"specimen_kind": "bug",
					"tags": ["furniture", "specimen_model"],
				}

	# M6: 12 Acoustic Songs, Vinyl Records, 7 Home Aesthetics Awards, Cliff Lily-of-the-Valley & Scoring Metadata!
	var c_songs_m6: Array = m6_doc.get("songs", []) as Array if (m6_doc.get("songs") is Array) else []
	var c_songs_by_id: Dictionary = {}
	for s_v in c_songs_m6:
		if s_v is Dictionary:
			var sid_m6 := String((s_v as Dictionary).get("id", ""))
			if not sid_m6.is_empty():
				c_songs_by_id[sid_m6] = s_v
	var c_hha_overrides: Dictionary = m6_doc.get("hha_overrides", {}) as Dictionary if (m6_doc.get("hha_overrides") is Dictionary) else {}
	var m6_items: Array = m6_doc.get("items", []) as Array if (m6_doc.get("items") is Array) else []
	for mi_v in m6_items:
		if mi_v is Dictionary:
			var mid_d := mi_v as Dictionary
			var mid_k := String(mid_d.get("id", ""))
			if not mid_k.is_empty() and not c_items.has(mid_k):
				c_items[mid_k] = mid_d

	# M7: Terraforming Permits, 8-Species Mendelian Flowers, 6 Crops & 16 Cooking Recipes, 9 Musical Gyroids & Seaside Cafe!
	var c_flower_species: Dictionary = m7_doc.get("flower_species", {}) as Dictionary if (m7_doc.get("flower_species") is Dictionary) else {}
	var c_crops_by_id: Dictionary = m7_doc.get("crops", {}) as Dictionary if (m7_doc.get("crops") is Dictionary) else {}
	var c_gyroids_by_id: Dictionary = {}
	var gyr_d: Dictionary = m7_doc.get("gyroids", {}) as Dictionary if (m7_doc.get("gyroids") is Dictionary) else {}
	for gf_v in (gyr_d.get("families", []) as Array if (gyr_d.get("families") is Array) else []):
		if gf_v is Dictionary:
			var gfd := gf_v as Dictionary
			var gfid := String(gfd.get("id", ""))
			if not gfid.is_empty():
				c_gyroids_by_id[gfid] = gfd
	var c_cafe_brews: Array = m7_doc.get("cafe_brews", []) as Array if (m7_doc.get("cafe_brews") is Array) else []
	var c_cafe_milestones: Array = m7_doc.get("cafe_milestones", []) as Array if (m7_doc.get("cafe_milestones") is Array) else []
	for cr_v in (m7_doc.get("cooking_recipes", []) as Array if (m7_doc.get("cooking_recipes") is Array) else []):
		if cr_v is Dictionary:
			var crd := cr_v as Dictionary
			var crid := String(crd.get("id", ""))
			if not crid.is_empty() and not c_recipes_by_id.has(crid):
				c_recipes.append(crd)
				c_recipes_by_id[crid] = crd
	var m7_items: Dictionary = m7_doc.get("items", {}) as Dictionary if (m7_doc.get("items") is Dictionary) else {}
	for m7k in m7_items.keys():
		var k_s := String(m7k)
		if m7_items[m7k] is Dictionary:
			var m7_d := m7_items[m7k] as Dictionary
			if not c_items.has(k_s):
				c_items[k_s] = m7_d
			else:
				# S1-P1-15: Preserve M7 flower seed `species`/`flower_color` metadata on the 8 seeds shadowed by items_core.json!
				var ex_d := c_items[k_s] as Dictionary
				for mk_sub in m7_d.keys():
					if mk_sub == "species" or mk_sub == "flower_color" or not ex_d.has(mk_sub):
						ex_d[mk_sub] = m7_d[mk_sub]

	# M8: Year-Round 8 Seasonal Events, 4 Festival Hosts, 3 Reactions, 11 Seasonal DIYs & ~62 Items!
	var c_seasonal_events_by_id: Dictionary = {}
	for ev_v in (m8_doc.get("events", []) as Array if (m8_doc.get("events") is Array) else []):
		if ev_v is Dictionary:
			var evd := ev_v as Dictionary
			var evid := String(evd.get("id", ""))
			if not evid.is_empty():
				c_seasonal_events_by_id[evid] = evd
	var m8_npcs: Dictionary = m8_doc.get("npcs", {}) as Dictionary if (m8_doc.get("npcs") is Dictionary) else {}
	for nk in m8_npcs.keys():
		var nks := String(nk)
		if not c_npcs.has(nks) and m8_npcs[nk] is Dictionary:
			c_npcs[nks] = m8_npcs[nk] as Dictionary
	for rx_v in (m8_doc.get("reactions", []) as Array if (m8_doc.get("reactions") is Array) else []):
		if rx_v is Dictionary:
			var rxd := rx_v as Dictionary
			var rxid := String(rxd.get("id", ""))
			if not rxid.is_empty() and not c_reactions_by_id.has(rxid):
				c_reactions.append(rxd)
				c_reactions_by_id[rxid] = rxd
	for m8r_v in (m8_doc.get("diy_recipes", []) as Array if (m8_doc.get("diy_recipes") is Array) else []):
		if m8r_v is Dictionary:
			var m8rd := m8r_v as Dictionary
			var m8rid := String(m8rd.get("id", ""))
			if not m8rid.is_empty() and not c_recipes_by_id.has(m8rid):
				c_recipes.append(m8rd)
				c_recipes_by_id[m8rid] = m8rd
	var m8_items: Dictionary = m8_doc.get("items", {}) as Dictionary if (m8_doc.get("items") is Dictionary) else {}
	for m8k in m8_items.keys():
		var m8ks := String(m8k)
		if not c_items.has(m8ks) and m8_items[m8k] is Dictionary:
			c_items[m8ks] = m8_items[m8k] as Dictionary

	# Snapshot immutable static IDs + precompute sorted pools once!
	var c_static_item_ids: Dictionary = {}
	var c_furn_pool: Array[String] = []
	var c_shell_pool: Array[String] = []
	var c_forage_pool: Array[String] = []
	var c_native_fruits: Array[String] = []
	for sk in c_items.keys():
		var k_id := String(sk)
		c_static_item_ids[k_id] = true
		if c_items[sk] is Dictionary:
			var d: Dictionary = c_items[sk] as Dictionary
			var cat := String(d.get("category", ""))
			var tags: Array = d.get("tags", []) as Array if (d.get("tags") is Array) else []
			if cat == "furniture":
				# S1-P1-15: Exclude unsellable/no_sell/keepsake/exhibition/creel + AI UGC + M5-M8 exclusives from ordinary furniture drop pool!
				if not (tags.has("ranch") or tags.has("unsellable") or tags.has("no_sell") or tags.has("keepsake") or tags.has("exhibition") or tags.has("creel") or tags.has("ugc") or tags.has("villager_photo") or tags.has("visitor_rug") or tags.has("mystery_decor") or tags.has("starlight") or tags.has("mermaid") or tags.has("nautical") or tags.has("specimen_model") or tags.has("music_record") or tags.has("hha_trophy") or tags.has("dish") or tags.has("gyroid") or tags.has("cafe_reward") or tags.has("seasonal_event")):
					c_furn_pool.append(k_id)
			elif cat == "shell":
				c_shell_pool.append(k_id)
			elif cat == "forage":
				c_forage_pool.append(k_id)
			if tags.has("native_candidate"):
				c_native_fruits.append(k_id)
	c_furn_pool.sort()
	c_shell_pool.sort()
	c_forage_pool.sort()
	c_native_fruits.sort()

	var c_starter_recipes: Array[String] = []
	for r_st in c_recipes:
		if r_st is Dictionary and bool((r_st as Dictionary).get("starter", false)):
			c_starter_recipes.append(String((r_st as Dictionary).get("id", "")))

	return {
		"l10n": c_l10n,
		"npcs": c_npcs,
		"items": c_items,
		"static_item_ids": c_static_item_ids,
		"milestones": c_milestones,
		"milestones_by_id": c_milestones_by_id,
		"miles_plus_pool": c_miles_plus_pool,
		"arrival_guide_steps": c_arrival_guide_steps,
		"arrival_steps_by_id": c_arrival_steps_by_id,
		"recipes": c_recipes,
		"recipes_by_id": c_recipes_by_id,
		"fish": c_fish,
		"fish_by_id": c_fish_by_id,
		"bugs": c_bugs,
		"bugs_by_id": c_bugs_by_id,
		"villagers_pool": c_villagers_pool,
		"villagers_by_id": c_villagers_by_id,
		"personalities": c_personalities,
		"hobbies": c_hobbies,
		"town_hall_data": th_doc,
		"reactions": c_reactions,
		"reactions_by_id": c_reactions_by_id,
		"construction_data": con_doc,
		"bridges_by_id": c_bridges_by_id,
		"inclines_by_id": c_inclines_by_id,
		"mystery_archetypes": c_mystery_archetypes,
		"sea_creatures": c_sea_creatures,
		"sea_by_id": c_sea_by_id,
		"clothing_m5": clo_doc,
		"garments_by_id": c_garments_by_id,
		"visitors_data": vis_doc,
		"m6_data": m6_doc,
		"songs_m6": c_songs_m6,
		"songs_by_id": c_songs_by_id,
		"hha_overrides": c_hha_overrides,
		"m7_data": m7_doc,
		"flower_species": c_flower_species,
		"crops_by_id": c_crops_by_id,
		"gyroids_by_id": c_gyroids_by_id,
		"cafe_brews": c_cafe_brews,
		"cafe_milestones": c_cafe_milestones,
		"m8_data": m8_doc,
		"seasonal_events_by_id": c_seasonal_events_by_id,
		"furniture_drop_pool": c_furn_pool,
		"shell_pool": c_shell_pool,
		"lake_forage_pool": c_forage_pool,
		"native_fruit_candidates": c_native_fruits,
		"starter_recipe_ids": c_starter_recipes,
	}


func load_all() -> bool:
	if loaded:
		return true
	load_errors.clear()
	if _static_cache.is_empty():
		var built := _build_static_cache(load_errors)
		if not load_errors.is_empty() or built.is_empty():
			loaded = false
			return false
		_static_cache = built

	l10n = _static_cache["l10n"] as Dictionary
	# Per-instance shallow copies for mutable top-level `items` (runtime ugc_*) and `npcs` (custom manager_name)
	items = (_static_cache["items"] as Dictionary).duplicate(false)
	var base_npcs: Dictionary = _static_cache["npcs"] as Dictionary
	npcs = {}
	for nk in base_npcs.keys():
		var nv: Variant = base_npcs[nk]
		npcs[nk] = (nv as Dictionary).duplicate(false) if (nv is Dictionary) else nv
	_static_item_ids = _static_cache["static_item_ids"] as Dictionary
	milestones = _static_cache["milestones"] as Array
	milestones_by_id = _static_cache["milestones_by_id"] as Dictionary
	miles_plus_pool = _static_cache["miles_plus_pool"] as Array
	arrival_guide_steps = _static_cache["arrival_guide_steps"] as Array
	arrival_steps_by_id = _static_cache["arrival_steps_by_id"] as Dictionary
	recipes = _static_cache["recipes"] as Array
	recipes_by_id = _static_cache["recipes_by_id"] as Dictionary
	fish = _static_cache["fish"] as Array
	fish_by_id = _static_cache["fish_by_id"] as Dictionary
	bugs = _static_cache["bugs"] as Array
	bugs_by_id = _static_cache["bugs_by_id"] as Dictionary
	villagers_pool = _static_cache["villagers_pool"] as Array
	villagers_by_id = _static_cache["villagers_by_id"] as Dictionary
	personalities = _static_cache["personalities"] as Dictionary
	hobbies = _static_cache["hobbies"] as Dictionary
	town_hall_data = _static_cache["town_hall_data"] as Dictionary
	reactions = _static_cache["reactions"] as Array
	reactions_by_id = _static_cache["reactions_by_id"] as Dictionary
	construction_data = _static_cache["construction_data"] as Dictionary
	bridges_by_id = _static_cache["bridges_by_id"] as Dictionary
	inclines_by_id = _static_cache["inclines_by_id"] as Dictionary
	mystery_archetypes = _static_cache["mystery_archetypes"] as Array
	sea_creatures = _static_cache["sea_creatures"] as Array
	sea_by_id = _static_cache["sea_by_id"] as Dictionary
	clothing_m5 = _static_cache["clothing_m5"] as Dictionary
	garments_by_id = _static_cache["garments_by_id"] as Dictionary
	visitors_data = _static_cache["visitors_data"] as Dictionary
	m6_data = _static_cache["m6_data"] as Dictionary
	songs_m6 = _static_cache["songs_m6"] as Array
	songs_by_id = _static_cache["songs_by_id"] as Dictionary
	hha_overrides = _static_cache["hha_overrides"] as Dictionary
	m7_data = _static_cache["m7_data"] as Dictionary
	flower_species = _static_cache["flower_species"] as Dictionary
	crops_by_id = _static_cache["crops_by_id"] as Dictionary
	gyroids_by_id = _static_cache["gyroids_by_id"] as Dictionary
	cafe_brews = _static_cache["cafe_brews"] as Array
	cafe_milestones = _static_cache["cafe_milestones"] as Array
	m8_data = _static_cache["m8_data"] as Dictionary
	seasonal_events_by_id = _static_cache["seasonal_events_by_id"] as Dictionary
	_cached_furniture_drop_pool = _static_cache["furniture_drop_pool"] as Array[String]
	_cached_shell_pool = _static_cache["shell_pool"] as Array[String]
	_cached_lake_forage_pool = _static_cache["lake_forage_pool"] as Array[String]
	_cached_native_fruit_candidates = _static_cache["native_fruit_candidates"] as Array[String]
	_cached_starter_recipe_ids = _static_cache["starter_recipe_ids"] as Array[String]

	loaded = not items.is_empty() and not npcs.is_empty()
	return loaded


func register_runtime_item(item_id: String, def: Dictionary) -> bool:
	## Registers an AI-crafted procedural UGC item into the live item DB.
	## Strictly refuses non-ugc_* IDs or collisions with immutable static items, and enforces sell_price == 0!
	var cid := item_id.strip_edges()
	if not cid.begins_with("ugc_") or _static_item_ids.has(cid):
		return false
	var clean := def.duplicate(true)
	clean["category"] = "furniture"
	clean["stack_limit"] = 1
	clean["durability_max"] = 0
	clean["sell_price"] = 0
	clean["buy_price"] = 0
	clean["block_id"] = cid
	var tags_in: Array = clean.get("tags", []) as Array
	var tags_out: Array = []
	for tv in tags_in:
		var ts := String(tv)
		if ts != "unsellable" and not tags_out.has(ts):
			tags_out.append(ts)
	if not tags_out.has("furniture"):
		tags_out.append("furniture")
	if not tags_out.has("ugc"):
		tags_out.append("ugc")
	if not tags_out.has("no_sell"):
		tags_out.append("no_sell")
	clean["tags"] = tags_out
	items[cid] = clean
	return true


func unregister_runtime_item(item_id: String) -> bool:
	var cid := item_id.strip_edges()
	if cid.is_empty() or _static_item_ids.has(cid) or not cid.begins_with("ugc_"):
		return false
	if items.has(cid):
		items.erase(cid)
		return true
	return false


func get_villager_def(vid: String) -> Dictionary:
	return villagers_by_id.get(vid, {}) as Dictionary


func get_bridge_def(style_id: String) -> Dictionary:
	return bridges_by_id.get(style_id, {}) as Dictionary


func get_incline_def(style_id: String) -> Dictionary:
	return inclines_by_id.get(style_id, {}) as Dictionary


func get_reaction_def(rid: String) -> Dictionary:
	if reactions_by_id.has(rid):
		return reactions_by_id[rid] as Dictionary
	for rv in (town_hall_data.get("reactions", []) as Array):
		if rv is Dictionary and String((rv as Dictionary).get("id", "")) == rid:
			return rv as Dictionary
	return {"id": rid, "name": rid, "icon": "sparkle", "bubble": "sparkle"}


static func _load_json_checked(path: String, out_errors: Array[String]) -> Dictionary:
	if not FileAccess.file_exists(path):
		var m_miss := "IsleContentDB: missing JSON asset: %s" % path
		push_error(m_miss)
		out_errors.append(m_miss)
		return {}
	var txt := FileAccess.get_file_as_string(path)
	var parser := JSON.new()
	var perr := parser.parse(txt)
	if perr != OK:
		var m_corrupt := "IsleContentDB: corrupt JSON in %s (line %d): %s" % [path, parser.get_error_line(), parser.get_error_message()]
		push_error(m_corrupt)
		out_errors.append(m_corrupt)
		return {}
	if not (parser.data is Dictionary):
		var m_root := "IsleContentDB: expected JSON Object root in %s" % path
		push_error(m_root)
		out_errors.append(m_root)
		return {}
	return parser.data as Dictionary


func _load_json(path: String) -> Dictionary:
	return _load_json_checked(path, load_errors)


func has_item(item_id: String) -> bool:
	return items.has(item_id)


func get_item(item_id: String) -> Dictionary:
	return items.get(item_id, {}) as Dictionary


func get_item_name(item_id: String) -> String:
	var def := get_item(item_id)
	return String(def.get("name", item_id))


func get_slot_display_name(slot: Dictionary) -> String:
	if slot.is_empty():
		return ""
	var iid := String(slot.get("id", slot.get("item_id", "")))
	var md: Dictionary = (slot.get("meta", {}) as Dictionary) if (slot.get("meta") is Dictionary) else {}
	var custom_nm := String(md.get("dish_name", "")).strip_edges()
	if not custom_nm.is_empty():
		return custom_nm
	var var_s := String(slot.get("variant", ""))
	if iid == "dish_custom" or var_s.begins_with("pc1|") or md.has("cook_dna"):
		var proc_script = load("res://scripts/isle/activities/isle_procedural_cooking.gd")
		if proc_script != null:
			return String(proc_script.resolve_display_name(iid, var_s, md, self))
	return get_item_name(iid)


func get_stack_limit(item_id: String) -> int:
	var def := get_item(item_id)
	return maxi(1, int(def.get("stack_limit", 1)))


func get_durability_max(item_id: String) -> int:
	var def := get_item(item_id)
	return maxi(0, int(def.get("durability_max", 0)))


func get_sell_price(item_id: String, native_fruit: String = "fruit_apple") -> int:
	var def := get_item(item_id)
	if def.is_empty():
		return 0
	var tags: Array = def.get("tags", []) as Array if (def.get("tags") is Array) else []
	if tags.has("unsellable") or tags.has("no_sell") or tags.has("keepsake") or tags.has("ugc"):
		return 0
	var base := int(def.get("sell_price", 0))
	if String(def.get("category", "")) == "fruit":
		if tags.has("native_candidate"):
			return 100 if item_id == native_fruit else 500
	return maxi(0, base)


func is_key_item(item_id: String) -> bool:
	## Decouples progression/quest/fixture key items from "unsellable" so 0G "no_sell"/"keepsake"/"exhibition"/"ugc"
	## placeable furniture stays storable & placeable while remaining blocked from selling.
	if item_id.is_empty() or not items.has(item_id):
		return false
	var def := get_item(item_id)
	var tags: Array = def.get("tags", []) as Array if (def.get("tags") is Array) else []
	if tags.has("key_item"):
		return true
	if tags.has("keepsake") or tags.has("no_sell") or tags.has("exhibition") or tags.has("ugc"):
		return false
	if tags.has("onboarding") or tags.has("quest") or tags.has("kit") \
		or tags.has("tent_kit") or tags.has("cabin_kit") \
		or tags.has("terminal") or tags.has("bulletin") or tags.has("flagpole") \
		or tags.has("nmt") or (tags.has("tree") and tags.has("plantable")):
		return true
	return false


func is_sellable_item(item_id: String, native_fruit: String = "fruit_apple") -> bool:
	if item_id.is_empty() or not items.has(item_id):
		return false
	if is_key_item(item_id):
		return false
	var def := get_item(item_id)
	if String(def.get("category", "misc")) == "bells_bag":
		return false
	var tags: Array = def.get("tags", []) as Array if (def.get("tags") is Array) else []
	if tags.has("unsellable") or tags.has("no_sell") or tags.has("keepsake") or tags.has("ugc"):
		return false
	return get_sell_price(item_id, native_fruit) > 0


func is_decoratable_item(item_id: String) -> bool:
	if item_id.is_empty() or not items.has(item_id):
		return false
	if is_key_item(item_id):
		return false
	var cat := get_item_category(item_id)
	return cat in ["furniture", "fish", "bug", "sea", "flower"]


func get_habitat_kind(item_id: String) -> String:
	var def := get_item(item_id)
	return String(def.get("habitat_kind", "")).strip_edges().to_lower()


func get_habitat_cap(item_id: String) -> int:
	var def := get_item(item_id)
	return maxi(0, int(def.get("habitat_cap", 0)))


func is_habitat_furniture(item_id: String) -> bool:
	return not get_habitat_kind(item_id).is_empty() and get_habitat_cap(item_id) > 0


func get_habitat_spec(item_id: String) -> Dictionary:
	var kind := get_habitat_kind(item_id)
	var cap := get_habitat_cap(item_id)
	if kind.is_empty() or cap <= 0:
		return {}
	return {"habitat_kind": kind, "habitat_cap": cap}


func get_all_habitat_item_ids() -> Array[String]:
	var out: Array[String] = []
	for k in items.keys():
		var k_s := String(k)
		if is_habitat_furniture(k_s):
			out.append(k_s)
	out.sort()
	return out


static func get_def_biome_filter(def: Dictionary) -> String:
	## Normalizes explicit "biome_filter" ("lake"|"island") or legacy "*_only" biome tags into "lake" | "island" | "".
	var bf := String(def.get("biome_filter", "")).strip_edges().to_lower()
	if bf == "lake" or bf == "island":
		return bf
	var b := String(def.get("biome", "")).strip_edges().to_lower()
	if b == "lake_only":
		return "lake"
	if b == "island_only":
		return "island"
	return ""


static func matches_biome_filter(def: Dictionary, is_lake: bool) -> bool:
	var bf := get_def_biome_filter(def)
	if bf.is_empty():
		return true
	return (bf == "lake") if is_lake else (bf == "island")


func get_biome_filter(item_id: String) -> String:
	if bugs_by_id.has(item_id):
		return get_def_biome_filter(bugs_by_id[item_id] as Dictionary)
	if fish_by_id.has(item_id):
		return get_def_biome_filter(fish_by_id[item_id] as Dictionary)
	if sea_by_id.has(item_id):
		return get_def_biome_filter(sea_by_id[item_id] as Dictionary)
	return get_def_biome_filter(get_item(item_id))


func item_matches_biome(item_id: String, is_lake: bool) -> bool:
	var bf := get_biome_filter(item_id)
	if bf.is_empty():
		return true
	return (bf == "lake") if is_lake else (bf == "island")


func get_bugs_for_biome(is_lake: bool) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for b in bugs:
		if b is Dictionary and matches_biome_filter(b as Dictionary, is_lake):
			out.append(b as Dictionary)
	return out


func get_edible_stamina(item_id: String) -> int:
	var def := get_item(item_id)
	return maxi(0, int(def.get("edible_stamina", 0)))


func get_slot_edible_stamina(slot: Dictionary) -> int:
	if slot.is_empty():
		return 0
	var iid := String(slot.get("id", slot.get("item_id", "")))
	var var_s := String(slot.get("variant", ""))
	var md: Dictionary = (slot.get("meta", {}) as Dictionary) if (slot.get("meta") is Dictionary) else {}
	if iid == "dish_custom" or var_s.begins_with("pc1|") or md.has("cook_dna"):
		var proc_script = load("res://scripts/isle/activities/isle_procedural_cooking.gd")
		if proc_script != null:
			return int(proc_script.get_slot_edible_stamina(slot, self))
	return get_edible_stamina(iid)


func get_item_category(item_id: String) -> String:
	var def := get_item(item_id)
	return String(def.get("category", "misc"))


func item_has_tag(item_id: String, tag: String) -> bool:
	var def := get_item(item_id)
	var tags: Array = def.get("tags", []) as Array
	return tags.has(tag)


func get_npc(npc_id: String) -> Dictionary:
	return npcs.get(npc_id, {}) as Dictionary


func get_npc_name(npc_id: String) -> String:
	var d := get_npc(npc_id)
	return String(d.get("name", npc_id))


func get_player_presets() -> Array:
	return l10n.get("player_presets", []) as Array


func get_island_layouts() -> Array:
	return l10n.get("island_layouts", []) as Array


func get_milestone(mid: String) -> Dictionary:
	return milestones_by_id.get(mid, {}) as Dictionary


func get_arrival_step(step_id: String) -> Dictionary:
	return arrival_steps_by_id.get(step_id, {}) as Dictionary


func get_recipe(rid: String) -> Dictionary:
	return recipes_by_id.get(rid, {}) as Dictionary


func get_starter_recipe_ids() -> Array[String]:
	if not _cached_starter_recipe_ids.is_empty():
		return _cached_starter_recipe_ids.duplicate()
	var out: Array[String] = []
	for r in recipes:
		var rd := r as Dictionary
		if bool(rd.get("starter", false)):
			out.append(String(rd.get("id", "")))
	return out


func get_fish(fid: String) -> Dictionary:
	return fish_by_id.get(fid, {}) as Dictionary


func get_bug(bid: String) -> Dictionary:
	return bugs_by_id.get(bid, {}) as Dictionary


func get_sea_creature(sid: String) -> Dictionary:
	return sea_by_id.get(sid, {}) as Dictionary


func get_garment_def(gid: String) -> Dictionary:
	return garments_by_id.get(gid, {}) as Dictionary


func get_zodiac_for_month(month: int) -> Dictionary:
	var zm: Dictionary = visitors_data.get("zodiac_months", {}) as Dictionary
	return zm.get(str(clampi(month, 1, 12)), {}) as Dictionary


static func effective_months(def: Dictionary, hemisphere: String) -> Array[int]:
	## Shifts northern-hemisphere active months by +6 mod 12 for southern hemisphere (authentic ACNH rule!).
	var raw: Array = def.get("months_n", []) as Array
	var out: Array[int] = []
	var shift := 6 if hemisphere == "south" else 0
	for mv in raw:
		var m := ((int(mv) - 1 + shift) % 12) + 1
		out.append(m)
	out.sort()
	return out


static func is_hour_in_window(hour: int, hours_pair: Array) -> bool:
	if hours_pair.size() < 2:
		return true
	var h0 := int(hours_pair[0])
	var h1 := int(hours_pair[1])
	if h0 == 0 and h1 >= 24:
		return true
	var h := posmod(hour, 24)
	if h0 < h1:
		return h >= h0 and h < h1
	# Overnight wrap (e.g. 16..9 or 19..4)
	return h >= h0 or h < h1


static func is_critter_active(def: Dictionary, hemisphere: String, month: int, hour: int, is_raining: bool = false, biome: String = "") -> bool:
	var b_low := biome.strip_edges().to_lower()
	if (b_low == "lake" or b_low == "island") and not matches_biome_filter(def, b_low == "lake"):
		return false
	if bool(def.get("rain_only", false)) and not is_raining:
		return false
	if bool(def.get("no_rain", false)) and is_raining:
		return false
	var raw_v: Variant = def.get("months_n", [])
	if not (raw_v is Array):
		return false
	var shift := 6 if hemisphere == "south" else 0
	var target_n := posmod(month - 1 - shift, 12) + 1
	var month_ok := false
	for mv in (raw_v as Array):
		if int(mv) == target_n:
			month_ok = true
			break
	if not month_ok:
		return false
	return is_hour_in_window(hour, def.get("hours", [0, 24]) as Array)


func get_season_zh(season_id: String) -> String:
	var m := l10n.get("seasons_zh", {}) as Dictionary
	return String(m.get(season_id, "夏"))


func get_weekday_zh(weekday_idx: int) -> String:
	var arr := l10n.get("weekdays_zh", ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]) as Array
	if arr.is_empty():
		return ""
	return String(arr[posmod(weekday_idx, arr.size())])


func get_furniture_drop_pool() -> Array[String]:
	if not _cached_furniture_drop_pool.is_empty():
		return _cached_furniture_drop_pool.duplicate()
	var out: Array[String] = []
	for k in items.keys():
		var d: Dictionary = items[k] as Dictionary
		if String(d.get("category", "")) == "furniture":
			var tags: Array = d.get("tags", []) as Array
			# Opus G5 + S1-P1-15: exclude unsellable/no_sell/keepsake/exhibition/creel, AI UGC, Villager Photos, M5/M6 exclusives, M7 dishes/gyroids/cafe rewards & M8 seasonal events!
			if tags.has("unsellable") or tags.has("no_sell") or tags.has("keepsake") or tags.has("exhibition") or tags.has("creel") or tags.has("ugc") or tags.has("villager_photo") or tags.has("visitor_rug") or tags.has("mystery_decor") or tags.has("starlight") or tags.has("mermaid") or tags.has("nautical") or tags.has("specimen_model") or tags.has("music_record") or tags.has("hha_trophy") or tags.has("dish") or tags.has("gyroid") or tags.has("cafe_reward") or tags.has("seasonal_event"):
				continue
			out.append(String(k))
	out.sort()
	return out


func get_all_songs() -> Array:
	return songs_m6


func get_seasonal_event(ev_id: String) -> Dictionary:
	return seasonal_events_by_id.get(ev_id, {}) as Dictionary


func get_song_def(song_id: String) -> Dictionary:
	return (songs_by_id.get(song_id, {}) as Dictionary)


func get_hha_meta(item_id: String, variant: String = "") -> Dictionary:
	if hha_overrides.has(item_id):
		var ov := (hha_overrides[item_id] as Dictionary).duplicate(true)
		var cols: Array = (ov.get("hha_colors", []) as Array).duplicate()
		var v_low := variant.strip_edges().to_lower()
		if v_low in ["red", "coral", "crimson", "berry", "rose"] and not cols.has("red"):
			cols.append("red")
		elif v_low in ["yellow", "gold", "honey", "amber", "ochre"] and not cols.has("yellow"):
			cols.append("yellow")
		elif v_low in ["green", "mint", "sage", "moss", "leaf"] and not cols.has("green"):
			cols.append("green")
		ov["hha_colors"] = cols
		return ov
	var idef := get_item(item_id)
	var base_p := 151
	var tags: Array = idef.get("tags", []) as Array
	if tags.has("hha_trophy") or item_id.begins_with("photo_"):
		base_p = 500
	elif tags.has("specimen_model") or tags.has("starlight") or tags.has("mermaid") or tags.has("nautical") or tags.has("visitor_rug") or tags.has("mystery_decor"):
		base_p = 351
	elif tags.has("diy") or tags.has("ugc") or tags.has("music_record"):
		base_p = 251
	var hcat := ""
	if tags.has("specimen_model"): hcat = "specimen"
	elif tags.has("music") or tags.has("music_record"): hcat = "musical"
	elif tags.has("light"): hcat = "lighting"
	elif tags.has("plant") or tags.has("flower"): hcat = "plant"
	elif tags.has("nautical"): hcat = "nautical"
	var hser := ""
	if tags.has("mermaid"): hser = "mermaid"
	elif tags.has("starlight"): hser = "starlight"
	var cols_fb: Array = []
	var v_l := variant.strip_edges().to_lower()
	if v_l in ["red", "coral", "crimson", "berry", "rose"]: cols_fb.append("red")
	elif v_l in ["yellow", "gold", "honey", "amber", "ochre"]: cols_fb.append("yellow")
	elif v_l in ["green", "mint", "sage", "moss", "leaf"]: cols_fb.append("green")
	elif tags.has("plant") or tags.has("flower"): cols_fb.append("green")
	elif tags.has("light") or tags.has("starlight"): cols_fb.append("yellow")
	else: cols_fb.append("brown")
	return {
		"hha_base": base_p,
		"hha_colors": cols_fb,
		"hha_series": hser,
		"hha_category": hcat,
		"hha_lucky": tags.has("lucky") or item_id.begins_with("photo_") or item_id.begins_with("hha_"),
	}


func get_shell_pool() -> Array[String]:
	if not _cached_shell_pool.is_empty():
		return _cached_shell_pool.duplicate()
	var out: Array[String] = []
	for k in items.keys():
		var d: Dictionary = items[k] as Dictionary
		if String(d.get("category", "")) == "shell":
			out.append(String(k))
	out.sort()
	return out


func get_lake_forage_pool() -> Array[String]:
	if not _cached_lake_forage_pool.is_empty():
		return _cached_lake_forage_pool.duplicate()
	var out: Array[String] = []
	for k in items.keys():
		var d: Dictionary = items[k] as Dictionary
		if String(d.get("category", "")) == "forage":
			out.append(String(k))
	out.sort()
	return out


func get_native_fruit_candidates() -> Array[String]:
	if not _cached_native_fruit_candidates.is_empty():
		return _cached_native_fruit_candidates.duplicate()
	var out: Array[String] = []
	for k in items.keys():
		if item_has_tag(String(k), "native_candidate"):
			out.append(String(k))
	out.sort()
	return out
