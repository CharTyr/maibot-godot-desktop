extends RefCounted
class_name IsleContentDB
## Authoritative read-only content catalog for MaiValley ACNH Isle mode.
## Loads localization, items_core, nook_miles, recipes_diy, critters_fish, critters_bugs, and fossils.
## Auto-registers fish, bugs, and assessed fossils into `items` so pockets, sales, museum, and 3D thumb baker
## share ONE unified authoritative ID space.

const PATH_L10N := "res://assets/isle_data/localization_zh.json"
const PATH_ITEMS := "res://assets/isle_data/items_core.json"
const PATH_MILES := "res://assets/isle_data/nook_miles.json"
const PATH_DIY := "res://assets/isle_data/recipes_diy.json"
const PATH_FISH := "res://assets/isle_data/critters_fish.json"
const PATH_BUGS := "res://assets/isle_data/critters_bugs.json"
const PATH_FOSSILS := "res://assets/isle_data/fossils.json"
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
var fossils: Array = []
var fossils_by_id: Dictionary = {}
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
var permits_by_id: Dictionary = {}
var flower_species: Dictionary = {}
var crops_by_id: Dictionary = {}
var gyroids_by_id: Dictionary = {}
var cafe_brews: Array = []
var cafe_milestones: Array = []
var m8_data: Dictionary = {}
var seasonal_events_by_id: Dictionary = {}
var loaded: bool = false


func load_all() -> bool:
	if loaded:
		return true
	l10n = _load_json(PATH_L10N)
	var items_doc := _load_json(PATH_ITEMS)
	var miles_doc := _load_json(PATH_MILES)
	var diy_doc := _load_json(PATH_DIY)
	var fish_doc := _load_json(PATH_FISH)
	var bugs_doc := _load_json(PATH_BUGS)
	var fossils_doc := _load_json(PATH_FOSSILS)
	var vil_doc := _load_json(PATH_VILLAGERS)
	var th_doc := _load_json(PATH_TOWN_HALL)
	var con_doc := _load_json(PATH_CONSTRUCTION)
	var mys_doc := _load_json(PATH_MYSTERY)
	var sea_doc := _load_json(PATH_SEA)
	var clo_doc := _load_json(PATH_CLOTHING_M5)
	var vis_doc := _load_json(PATH_VISITORS)
	var m6_doc := _load_json(PATH_M6)
	var m7_doc := _load_json(PATH_M7)
	var m8_doc := _load_json(PATH_M8)

	npcs = (l10n.get("npcs", {}) as Dictionary).duplicate(true)
	items = (items_doc.get("items", {}) as Dictionary).duplicate(true)
	milestones = miles_doc.get("milestones", []) as Array
	milestones_by_id.clear()
	for m in milestones:
		if m is Dictionary:
			var mid := String((m as Dictionary).get("id", ""))
			if mid != "":
				milestones_by_id[mid] = m
	miles_plus_pool = miles_doc.get("miles_plus_pool", []) as Array
	arrival_guide_steps = miles_doc.get("arrival_guide_steps", []) as Array
	arrival_steps_by_id.clear()
	for ag in arrival_guide_steps:
		if ag is Dictionary:
			var ag_id := String((ag as Dictionary).get("id", ""))
			if ag_id != "":
				arrival_steps_by_id[ag_id] = ag

	recipes = diy_doc.get("recipes", []) as Array
	recipes_by_id.clear()
	for r in recipes:
		if r is Dictionary:
			var rid := String((r as Dictionary).get("id", ""))
			if rid != "":
				recipes_by_id[rid] = r

	fish = fish_doc.get("fish", []) as Array
	fish_by_id.clear()
	for f in fish:
		if f is Dictionary:
			var fd := f as Dictionary
			var fid := String(fd.get("id", ""))
			if fid != "":
				fish_by_id[fid] = fd
				if not items.has(fid):
					items[fid] = {
						"name": String(fd.get("name", fid)),
						"category": "fish",
						"stack_limit": 1,
						"sell_price": int(fd.get("price", 150)),
						"buy_price": 0,
						"icon": "fish",
						"color": String(fd.get("color", "#7CA4B4")),
						"habitat": String(fd.get("habitat", "river")),
						"shadow": int(fd.get("shadow", 2)),
						"tags": ["critter", "fish", "donatable"],
					}

	bugs = bugs_doc.get("bugs", []) as Array
	bugs_by_id.clear()
	for b in bugs:
		if b is Dictionary:
			var bd := b as Dictionary
			var bid := String(bd.get("id", ""))
			if bid != "":
				bugs_by_id[bid] = bd
				if not items.has(bid):
					items[bid] = {
						"name": String(bd.get("name", bid)),
						"category": "bug",
						"stack_limit": 1,
						"sell_price": int(bd.get("price", 160)),
						"buy_price": 0,
						"icon": "butterfly",
						"color": String(bd.get("color", "#EED264")),
						"accent": String(bd.get("accent", "#422A2D")),
						"mesh_kind": String(bd.get("mesh_kind", "butterfly")),
						"habitat": String(bd.get("habitat", "flying")),
						"tags": ["critter", "bug", "donatable"],
					}

	fossils = fossils_doc.get("fossils", []) as Array
	fossils_by_id.clear()
	for fs in fossils:
		if fs is Dictionary:
			var fsd := fs as Dictionary
			var fsid := String(fsd.get("id", ""))
			if fsid != "":
				fossils_by_id[fsid] = fsd
				if not items.has(fsid):
					items[fsid] = {
						"name": String(fsd.get("name", fsid)),
						"category": "fossil",
						"stack_limit": 1,
						"sell_price": int(fsd.get("price", 1500)),
						"buy_price": 0,
						"icon": "star",
						"color": "#DFCBB0",
						"fossil_set": String(fsd.get("set", "standalone")),
						"blurb": String(fsd.get("blurb", "")),
						"tags": ["fossil", "assessed", "donatable"],
					}

	# M4 Villagers Pool + auto-registered Framed Villager Photos!
	personalities = (vil_doc.get("personalities", {}) as Dictionary).duplicate(true)
	hobbies = (vil_doc.get("hobbies", {}) as Dictionary).duplicate(true)
	villagers_pool = (vil_doc.get("villagers", []) as Array).duplicate(true)
	villagers_by_id.clear()
	for v_it in villagers_pool:
		if v_it is Dictionary:
			var vd := v_it as Dictionary
			var vid := String(vd.get("id", ""))
			if vid != "":
				villagers_by_id[vid] = vd
				if not npcs.has(vid):
					npcs[vid] = {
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
				if not items.has(photo_id):
					items[photo_id] = {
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
	town_hall_data = th_doc.duplicate(true)
	reactions = (th_doc.get("reactions", []) as Array).duplicate(true)
	reactions_by_id.clear()
	for r_it in reactions:
		if r_it is Dictionary:
			var rcd := r_it as Dictionary
			var rcid := String(rcd.get("id", ""))
			if rcid != "":
				reactions_by_id[rcid] = rcd

	# M4 Construction (5 Bridges & 4 Inclines)
	construction_data = con_doc.duplicate(true)
	bridges_by_id.clear()
	for br in (con_doc.get("bridges", []) as Array):
		if br is Dictionary:
			var brd := br as Dictionary
			var brid := String(brd.get("id", ""))
			if brid != "":
				bridges_by_id[brid] = brd
	inclines_by_id.clear()
	for inc in (con_doc.get("inclines", []) as Array):
		if inc is Dictionary:
			var incd := inc as Dictionary
			var incid := String(incd.get("id", ""))
			if incid != "":
				inclines_by_id[incid] = incd

	# M4 Mystery Island Archetypes
	mystery_archetypes = (mys_doc.get("archetypes", []) as Array).duplicate(true)

	# M5 Deep-Sea Creatures (32 species; NEVER marked donatable while MUSEUM_ENABLED=false!)
	sea_creatures = (sea_doc.get("sea_creatures", []) as Array).duplicate(true)
	sea_by_id.clear()
	for sc_v in sea_creatures:
		if sc_v is Dictionary:
			var scd := sc_v as Dictionary
			var scid := String(scd.get("id", ""))
			if scid != "":
				sea_by_id[scid] = scd
				if not items.has(scid):
					items[scid] = {
						"name": String(scd.get("name", scid)),
						"category": "sea",
						"stack_limit": 1,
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
						"tags": ["critter", "sea"],
					}

	# M5 Tailor Clothing & Wetsuit Catalog + Visitor Data
	clothing_m5 = clo_doc.duplicate(true)
	garments_by_id.clear()
	for gv in (clo_doc.get("garments", []) as Array):
		if gv is Dictionary:
			var gd := gv as Dictionary
			var gid := String(gd.get("id", ""))
			if gid != "":
				garments_by_id[gid] = gd
				var colors := {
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
					"pin_daisy": "#E4BC5C", "pin_bow": "#CA4A67", "pin_leaf": "#6DA44D", "pin_star": "#FFB846",
				}
				if not items.has(gid):
					var slot_s := String(gd.get("slot", "outfit"))
					var ic_s := "shoes" if slot_s == "shoes" else ("hat" if slot_s == "hat" else ("pants" if slot_s == "bottom" else "shirt"))
					items[gid] = {"name": gd.name, "category": "clothing", "stack_limit": 1, "buy_price": gd.price,
						"sell_price": int(gd.price / 4), "wearable_slot": slot_s, "garment_id": gid, "icon": ic_s, "color": colors.get(gid, "#927568")}
	visitors_data = vis_doc.duplicate(true)

	# M5 Auto-registered 3D Specimen Trophy Furniture for Visitor Bug/Fish Commissions!
	for f_v in fish:
		if f_v is Dictionary:
			var fd2 := f_v as Dictionary
			var fid2 := String(fd2.get("id", ""))
			var mfid := "model_%s" % fid2
			if not fid2.is_empty() and not items.has(mfid):
				var sh_m: int = int(fd2.get("shadow", 2))
				var fp_m: Array = [4, 2] if sh_m >= 2 else [2, 2]
				var pl_m: String = "floor" if sh_m >= 5 else "surface"
				items[mfid] = {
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
	for b_v in bugs:
		if b_v is Dictionary:
			var bd2 := b_v as Dictionary
			var bid2 := String(bd2.get("id", ""))
			var mbid := "model_%s" % bid2
			if not bid2.is_empty() and not items.has(mbid):
				items[mbid] = {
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
	m6_data = m6_doc.duplicate(true)
	songs_m6 = m6_doc.get("songs", []) as Array
	songs_by_id.clear()
	for s_v in songs_m6:
		if s_v is Dictionary:
			var sid_m6 := String((s_v as Dictionary).get("id", ""))
			if not sid_m6.is_empty():
				songs_by_id[sid_m6] = s_v
	hha_overrides = (m6_doc.get("hha_overrides", {}) as Dictionary).duplicate(true)
	var m6_items: Array = m6_doc.get("items", []) as Array
	for mi_v in m6_items:
		if mi_v is Dictionary:
			var mid_d := (mi_v as Dictionary).duplicate(true)
			var mid_k := String(mid_d.get("id", ""))
			if not mid_k.is_empty() and not items.has(mid_k):
				items[mid_k] = mid_d

	# M7: Terraforming Permits, 8-Species Mendelian Flowers, 6 Crops & 16 Cooking Recipes, 9 Musical Gyroids & Seaside Cafe!
	m7_data = m7_doc.duplicate(true)
	permits_by_id.clear()
	for pm_v in (m7_doc.get("terraforming_permits", []) as Array):
		if pm_v is Dictionary:
			var pmd := pm_v as Dictionary
			var pid_m7 := String(pmd.get("id", ""))
			if not pid_m7.is_empty():
				permits_by_id[pid_m7] = pmd
	flower_species = (m7_doc.get("flower_species", {}) as Dictionary).duplicate(true)
	crops_by_id = (m7_doc.get("crops", {}) as Dictionary).duplicate(true)
	gyroids_by_id.clear()
	var gyr_d: Dictionary = m7_doc.get("gyroids", {}) as Dictionary
	for gf_v in (gyr_d.get("families", []) as Array):
		if gf_v is Dictionary:
			var gfd := gf_v as Dictionary
			var gfid := String(gfd.get("id", ""))
			if not gfid.is_empty():
				gyroids_by_id[gfid] = gfd
	cafe_brews = (m7_doc.get("cafe_brews", []) as Array).duplicate(true)
	cafe_milestones = (m7_doc.get("cafe_milestones", []) as Array).duplicate(true)
	for cr_v in (m7_doc.get("cooking_recipes", []) as Array):
		if cr_v is Dictionary:
			var crd := (cr_v as Dictionary).duplicate(true)
			var crid := String(crd.get("id", ""))
			if not crid.is_empty() and not recipes_by_id.has(crid):
				recipes.append(crd)
				recipes_by_id[crid] = crd
	var m7_items: Dictionary = m7_doc.get("items", {}) as Dictionary
	for m7k in m7_items.keys():
		var k_s := String(m7k)
		if not items.has(k_s) and m7_items[m7k] is Dictionary:
			items[k_s] = (m7_items[m7k] as Dictionary).duplicate(true)

	# M8: Year-Round 8 Seasonal Events, 4 Festival Hosts, 3 Reactions, 11 Seasonal DIYs & ~62 Items!
	m8_data = m8_doc.duplicate(true)
	seasonal_events_by_id.clear()
	for ev_v in (m8_doc.get("events", []) as Array):
		if ev_v is Dictionary:
			var evd := (ev_v as Dictionary).duplicate(true)
			var evid := String(evd.get("id", ""))
			if not evid.is_empty():
				seasonal_events_by_id[evid] = evd
	var m8_npcs: Dictionary = m8_doc.get("npcs", {}) as Dictionary
	for nk in m8_npcs.keys():
		var nks := String(nk)
		if not npcs.has(nks) and m8_npcs[nk] is Dictionary:
			npcs[nks] = (m8_npcs[nk] as Dictionary).duplicate(true)
	for rx_v in (m8_doc.get("reactions", []) as Array):
		if rx_v is Dictionary:
			var rxd := (rx_v as Dictionary).duplicate(true)
			var rxid := String(rxd.get("id", ""))
			if not rxid.is_empty() and not reactions_by_id.has(rxid):
				reactions.append(rxd)
				reactions_by_id[rxid] = rxd
	for m8r_v in (m8_doc.get("diy_recipes", []) as Array):
		if m8r_v is Dictionary:
			var m8rd := (m8r_v as Dictionary).duplicate(true)
			var m8rid := String(m8rd.get("id", ""))
			if not m8rid.is_empty() and not recipes_by_id.has(m8rid):
				recipes.append(m8rd)
				recipes_by_id[m8rid] = m8rd
	var m8_items: Dictionary = m8_doc.get("items", {}) as Dictionary
	for m8k in m8_items.keys():
		var m8ks := String(m8k)
		if not items.has(m8ks) and m8_items[m8k] is Dictionary:
			items[m8ks] = (m8_items[m8k] as Dictionary).duplicate(true)

	# Snapshot immutable static IDs so runtime AI UGC can NEVER overwrite a static item!
	_static_item_ids.clear()
	for sk in items.keys():
		_static_item_ids[String(sk)] = true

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


func _load_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var txt := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(txt)
	if parsed is Dictionary:
		return parsed as Dictionary
	return {}


func has_item(item_id: String) -> bool:
	return items.has(item_id)


func get_item(item_id: String) -> Dictionary:
	return items.get(item_id, {}) as Dictionary


func get_item_name(item_id: String) -> String:
	var def := get_item(item_id)
	return String(def.get("name", item_id))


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
	var base := int(def.get("sell_price", 0))
	if String(def.get("category", "")) == "fruit":
		var tags: Array = def.get("tags", []) as Array
		if tags.has("native_candidate"):
			return 100 if item_id == native_fruit else 500
	return base


func get_edible_stamina(item_id: String) -> int:
	var def := get_item(item_id)
	return maxi(0, int(def.get("edible_stamina", 0)))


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


func get_fossil(fid: String) -> Dictionary:
	return fossils_by_id.get(fid, {}) as Dictionary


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


static func is_critter_active(def: Dictionary, hemisphere: String, month: int, hour: int, is_raining: bool = false) -> bool:
	if bool(def.get("rain_only", false)) and not is_raining:
		return false
	if bool(def.get("no_rain", false)) and is_raining:
		return false
	var ms := effective_months(def, hemisphere)
	if not ms.has(month):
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
	var out: Array[String] = []
	for k in items.keys():
		var d: Dictionary = items[k] as Dictionary
		if String(d.get("category", "")) == "furniture":
			var tags: Array = d.get("tags", []) as Array
			# Opus G5: exclude AI UGC, Villager Photos, M5/M6 exclusives, M7 dishes/gyroids/cafe rewards & M8 seasonal events so M1-M7 drop pools stay bit-exact!
			if tags.has("ugc") or tags.has("villager_photo") or tags.has("visitor_rug") or tags.has("mystery_decor") or tags.has("starlight") or tags.has("mermaid") or tags.has("nautical") or tags.has("specimen_model") or tags.has("music_record") or tags.has("hha_trophy") or tags.has("dish") or tags.has("gyroid") or tags.has("cafe_reward") or tags.has("seasonal_event"):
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
	var out: Array[String] = []
	for k in items.keys():
		var d: Dictionary = items[k] as Dictionary
		if String(d.get("category", "")) == "shell":
			out.append(String(k))
	out.sort()
	return out


func get_lake_forage_pool() -> Array[String]:
	var out: Array[String] = []
	for k in items.keys():
		var d: Dictionary = items[k] as Dictionary
		if String(d.get("category", "")) == "forage":
			out.append(String(k))
	out.sort()
	return out


func get_native_fruit_candidates() -> Array[String]:
	var out: Array[String] = []
	for k in items.keys():
		if item_has_tag(String(k), "native_candidate"):
			out.append(String(k))
	out.sort()
	return out
