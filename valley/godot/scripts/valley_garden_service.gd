extends RefCounted
## Mai Valley · 种植与庭院服务（preload 安全，不依赖全局 class_name）
## 管理菜地/花圃/花盆/种植箱与植株生命周期：
##   - advance_day_range(first_day, last_day, weather_by_day): 露天雨水自动浇水、缺水温和萎蔫（永不枯死）、浇水即刻恢复
##   - 精心照料与应季提升繁茂度与轻微产量加成，但严格保持生长天数周期不变
##   - display_only 植株允许自主浇水照料，绝不被自主采摘
##   - 居民自主播种仅限已有菜地/花盆/种植箱的空位，使用有权取用的真实种子并经 item_ledger.consume_item 扣除
##   - 收获前置检查背包足够空位并经 item_ledger.create_item 落账，满包干净失败绝不损耗作物
##   - 花卉程序化性状 + 相邻同种不同色花卉自然杂交（带 last_pollinated_day_serial 幂等保护，花盆/种植箱绝不蔓延）

const DEFAULT_PLANTS_PATH: String = "res://assets/gameplay/plants.json"
const VALID_PLOT_KINDS: PackedStringArray = ["bed", "pot", "planter", "ground"]
const AUTONOMY_PLOT_KINDS: PackedStringArray = ["bed", "pot", "planter"]

var plant_defs: Dictionary = {}
var flower_palette: Dictionary = {}
var plots: Dictionary = {} # plot_uid -> plot dict
var plants: Dictionary = {} # plant_id -> plant dict
var last_pollinated_day_serial: int = -999
var _plant_seq: int = 0
var _loaded: bool = false


func _init(auto_load: bool = true) -> void:
	if auto_load:
		load_plant_catalog(DEFAULT_PLANTS_PATH)


func clear() -> void:
	plots.clear()
	plants.clear()
	last_pollinated_day_serial = -999
	_plant_seq = 0


func load_plant_catalog(path: String = DEFAULT_PLANTS_PATH) -> Dictionary:
	plant_defs.clear()
	flower_palette.clear()
	_loaded = false
	if not FileAccess.file_exists(path):
		return {"ok": false, "reason": "plants_file_missing"}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (parsed is Dictionary):
		return {"ok": false, "reason": "plants_json_invalid"}
	var root_d: Dictionary = parsed
	var raw_fp: Variant = root_d.get("flower_palette", {})
	if raw_fp is Dictionary:
		flower_palette = (raw_fp as Dictionary).duplicate(true)
	var raw_arr: Variant = root_d.get("plants", [])
	if raw_arr is Array:
		for pv in (raw_arr as Array):
			if pv is Dictionary:
				var pd: Dictionary = (pv as Dictionary).duplicate(true)
				var pid: String = String(pd.get("id", "")).strip_edges()
				if not pid.is_empty():
					plant_defs[pid] = pd
	_loaded = not plant_defs.is_empty()
	return {"ok": _loaded, "count": plant_defs.size()}


func ensure_loaded() -> void:
	if not _loaded:
		load_plant_catalog(DEFAULT_PLANTS_PATH)


func get_species(species_id: String) -> Dictionary:
	ensure_loaded()
	if plant_defs.has(species_id):
		return (plant_defs[species_id] as Dictionary).duplicate(true)
	return {}


func list_species() -> Array[Dictionary]:
	ensure_loaded()
	var out: Array[Dictionary] = []
	var keys: Array = plant_defs.keys()
	keys.sort()
	for k in keys:
		out.append((plant_defs[k] as Dictionary).duplicate(true))
	return out


func find_species_by_seed_def(seed_def_id: String) -> String:
	ensure_loaded()
	var want: String = seed_def_id.strip_edges()
	for k in plant_defs.keys():
		var pd: Dictionary = plant_defs[k]
		if String(pd.get("seed_def_id", "")) == want:
			return String(k)
	if "tulip" in want and plant_defs.has("tulip"):
		return "tulip"
	if "mint" in want and plant_defs.has("herb_mint"):
		return "herb_mint"
	var trimmed: String = want.trim_prefix("seed_")
	if plant_defs.has(trimmed):
		return trimmed
	return ""


static func _stable_hash(tag: String, base_seed: int) -> int:
	var h: int = 2166136261
	h = int((h ^ (base_seed & 0x7FFFFFFF)) * 16777619) & 0x7FFFFFFF
	for i in range(tag.length()):
		h = int((h ^ tag.unicode_at(i)) * 16777619) & 0x7FFFFFFF
	if h == 0:
		h = 246813579
	return h


static func _is_rainy(weather_entry: Variant) -> bool:
	if weather_entry is String:
		var ws: String = String(weather_entry).strip_edges().to_lower()
		return ws in ["rain", "rain_shower", "rain_heavy", "storm", "drizzle"]
	if weather_entry is Dictionary:
		var wd: Dictionary = weather_entry
		if float(wd.get("rain", 0.0)) > 0.1:
			return true
		var wid: String = String(wd.get("weather_id", "")).to_lower()
		return "rain" in wid or "storm" in wid or "drizzle" in wid
	return false


func register_plot(plot_spec: Dictionary) -> Dictionary:
	var puid: String = String(plot_spec.get("plot_uid", "")).strip_edges()
	if puid.is_empty():
		return {"ok": false, "reason": "missing_plot_uid"}
	var kind: String = String(plot_spec.get("kind", "bed")).strip_edges().to_lower()
	if not (kind in VALID_PLOT_KINDS):
		kind = "bed"
	var default_spread: bool = (kind in ["bed", "ground"])
	var allow_spread: bool = bool(plot_spec.get("allow_spread", default_spread))
	if kind in ["pot", "planter"]:
		allow_spread = false
	var adj: Array[String] = []
	var raw_adj: Variant = plot_spec.get("adjacent_plot_uids", [])
	if raw_adj is Array:
		for av in (raw_adj as Array):
			var as_str: String = String(av).strip_edges()
			if not as_str.is_empty() and as_str != puid and not adj.has(as_str):
				adj.append(as_str)

	var entry: Dictionary = {
		"plot_uid": puid,
		"scene_path": String(plot_spec.get("scene_path", "res://starter_world/01_starter_island.json")),
		"kind": kind,
		"max_slots": clampi(int(plot_spec.get("max_slots", 1 if kind == "pot" else 4)), 1, 16),
		"outdoor": bool(plot_spec.get("outdoor", true)),
		"covered": bool(plot_spec.get("covered", false)),
		"allow_spread": allow_spread,
		"adjacent_plot_uids": adj,
	}
	plots[puid] = entry
	return {"ok": true, "plot": entry.duplicate(true)}


func get_plot(plot_uid: String) -> Dictionary:
	if plots.has(plot_uid):
		return (plots[plot_uid] as Dictionary).duplicate(true)
	return {}


func get_plant(plant_id: String) -> Dictionary:
	if plants.has(plant_id):
		return (plants[plant_id] as Dictionary).duplicate(true)
	return {}


func get_plant_at(plot_uid: String, slot_idx: int) -> Dictionary:
	for pv in plants.values():
		var p: Dictionary = pv
		if String(p.get("plot_uid", "")) == plot_uid and int(p.get("slot", -1)) == slot_idx:
			return p.duplicate(true)
	return {}


func list_plants_in_plot(plot_uid: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var keys: Array = plants.keys()
	keys.sort()
	for k in keys:
		var p: Dictionary = plants[k]
		if String(p.get("plot_uid", "")) == plot_uid:
			out.append(p.duplicate(true))
	return out


func find_empty_slot(plot_uid: String) -> int:
	if not plots.has(plot_uid):
		return -1
	var max_s: int = int((plots[plot_uid] as Dictionary).get("max_slots", 1))
	for s in range(max_s):
		if get_plant_at(plot_uid, s).is_empty():
			return s
	return -1


func generate_flower_traits(species_id: String, trait_seed: int, color_override: String = "") -> Dictionary:
	ensure_loaded()
	var pdef: Dictionary = plant_defs.get(species_id, {})
	if String(pdef.get("category", "")) != "flower":
		return {}
	var genes: Dictionary = pdef.get("flower_genes", {}) if pdef.get("flower_genes", null) is Dictionary else {}
	var colors: Array = genes.get("colors", ["cream", "butter", "blush"])
	var shapes: Array = genes.get("petal_shapes", ["rounded", "slender"])
	var patterns: Array = genes.get("patterns", ["solid", "gradient"])
	var stamens: Array = genes.get("stamen_colors", ["butter", "ochre"])

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = _stable_hash("flower:" + species_id, trait_seed)

	var primary_c: String = color_override.strip_edges().to_lower()
	if primary_c.is_empty():
		primary_c = String(colors[rng.randi_range(0, maxi(0, colors.size() - 1))])
	var secondary_c: String = String(colors[rng.randi_range(0, maxi(0, colors.size() - 1))])
	var petal_s: String = String(shapes[rng.randi_range(0, maxi(0, shapes.size() - 1))])
	var pat_s: String = String(patterns[rng.randi_range(0, maxi(0, patterns.size() - 1))])
	var stam_c: String = String(stamens[rng.randi_range(0, maxi(0, stamens.size() - 1))])
	var primary_ramp: String = String(flower_palette.get(primary_c, String(pdef.get("palette_ramp", "wall_cream"))))
	var secondary_ramp: String = String(flower_palette.get(secondary_c, primary_ramp))

	return {
		"primary_color": primary_c,
		"secondary_color": secondary_c,
		"primary_ramp": primary_ramp,
		"secondary_ramp": secondary_ramp,
		"petal_shape": petal_s,
		"pattern": pat_s,
		"stamen_color": stam_c,
		"stem_height_scale": snappedf(rng.randf_range(0.90, 1.12), 0.001),
		"bloom_size_scale": snappedf(rng.randf_range(0.92, 1.15), 0.001),
		"hybrid": false,
		"mutated": false,
		"parents": [],
	}


func breed_flower_traits(species_id: String, traits_a: Dictionary, traits_b: Dictionary, breed_seed: int, parent_ids: Array[String] = []) -> Dictionary:
	ensure_loaded()
	var pdef: Dictionary = plant_defs.get(species_id, {})
	var genes: Dictionary = pdef.get("flower_genes", {}) if pdef.get("flower_genes", null) is Dictionary else {}
	var mut_colors: Array = genes.get("mutation_colors", ["lavender", "coral"])
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = _stable_hash("cross:" + species_id, breed_seed)

	var col_a: String = String(traits_a.get("primary_color", "cream"))
	var col_b: String = String(traits_b.get("primary_color", "butter"))
	var mutated: bool = (not mut_colors.is_empty()) and (rng.randf() < 0.18)
	var primary_c: String = col_a if rng.randf() < 0.5 else col_b
	var secondary_c: String = col_b if primary_c == col_a else col_a
	if mutated:
		primary_c = String(mut_colors[rng.randi_range(0, mut_colors.size() - 1)])

	var petal_s: String = String(traits_a.get("petal_shape", "rounded")) if rng.randf() < 0.5 else String(traits_b.get("petal_shape", "rounded"))
	var pat_s: String = "gradient" if col_a != col_b else String(traits_a.get("pattern", "solid"))
	var stam_c: String = String(traits_a.get("stamen_color", "butter")) if rng.randf() < 0.5 else String(traits_b.get("stamen_color", "butter"))
	var h_scale: float = snappedf((float(traits_a.get("stem_height_scale", 1.0)) + float(traits_b.get("stem_height_scale", 1.0))) * 0.5 + rng.randf_range(-0.03, 0.03), 0.001)
	var b_scale: float = snappedf((float(traits_a.get("bloom_size_scale", 1.0)) + float(traits_b.get("bloom_size_scale", 1.0))) * 0.5 + rng.randf_range(-0.03, 0.03), 0.001)

	return {
		"primary_color": primary_c,
		"secondary_color": secondary_c,
		"primary_ramp": String(flower_palette.get(primary_c, String(pdef.get("palette_ramp", "wall_cream")))),
		"secondary_ramp": String(flower_palette.get(secondary_c, String(pdef.get("palette_ramp", "wall_cream")))),
		"petal_shape": petal_s,
		"pattern": pat_s,
		"stamen_color": stam_c,
		"stem_height_scale": clampf(h_scale, 0.85, 1.18),
		"bloom_size_scale": clampf(b_scale, 0.88, 1.20),
		"hybrid": true,
		"mutated": mutated,
		"parents": parent_ids.duplicate(),
	}


func plant_seed(params: Dictionary) -> Dictionary:
	ensure_loaded()
	var sid: String = String(params.get("species_id", "")).strip_edges()
	if not plant_defs.has(sid):
		return {"ok": false, "reason": "unknown_species"}
	var puid: String = String(params.get("plot_uid", "")).strip_edges()
	if not plots.has(puid):
		return {"ok": false, "reason": "plot_not_found"}
	var plot_d: Dictionary = plots[puid]
	var max_s: int = int(plot_d.get("max_slots", 1))
	var slot_idx: int = int(params.get("slot", -1))
	if slot_idx < 0:
		slot_idx = find_empty_slot(puid)
	if slot_idx < 0 or slot_idx >= max_s:
		return {"ok": false, "reason": "no_empty_slot"}
	if not get_plant_at(puid, slot_idx).is_empty():
		return {"ok": false, "reason": "slot_occupied"}

	var seed_item_id: String = String(params.get("seed_item_id", "")).strip_edges()
	var item_ledger_ref: Variant = params.get("item_ledger", null)
	var owner_id_resolved: String = String(params.get("owner_id", params.get("actor_id", "")))
	if not seed_item_id.is_empty() and item_ledger_ref != null and item_ledger_ref.has_method("consume_item"):
		var cons_res: Dictionary = item_ledger_ref.call("consume_item", seed_item_id, owner_id_resolved if not owner_id_resolved.is_empty() else "player")
		if not bool(cons_res.get("ok", false)):
			return cons_res

	_plant_seq += 1
	var plant_id: String = String(params.get("plant_id", "plant_%s_%03d" % [sid, _plant_seq]))
	var planted_day: int = int(params.get("planted_day", params.get("day_serial", 1)))
	var plant_seed_val: int = int(params.get("seed", _stable_hash(plant_id, planted_day * 37 + slot_idx)))
	var pdef: Dictionary = plant_defs[sid]
	var traits: Dictionary = {}
	if params.get("flower_traits", null) is Dictionary and not (params["flower_traits"] as Dictionary).is_empty():
		traits = (params["flower_traits"] as Dictionary).duplicate(true)
	elif String(pdef.get("category", "")) == "flower":
		traits = generate_flower_traits(sid, plant_seed_val, String(params.get("color_override", "")))

	var initial_watered: bool = bool(params.get("watered_on_plant", true))
	var plant_d: Dictionary = {
		"plant_id": plant_id,
		"species_id": sid,
		"scene_path": String(params.get("scene_path", plot_d.get("scene_path", ""))),
		"plot_uid": puid,
		"slot": slot_idx,
		"planted_day": planted_day,
		"growth_days": maxi(0, int(params.get("growth_days", 0))),
		"last_watered_day": planted_day if initial_watered else (planted_day - 1),
		"last_processed_day": planted_day,
		"yield_remaining": maxi(0, int(params.get("yield_remaining", 0))),
		"regrow_progress_days": 0,
		"display_only": bool(params.get("display_only", false)),
		"tended_days": 1 if initial_watered else 0,
		"wilted": false,
		"lushness": 1.0,
		"flower_traits": traits,
		"seed": plant_seed_val,
		"owner_id": owner_id_resolved,
	}
	plants[plant_id] = plant_d
	return {"ok": true, "plant_id": plant_id, "plant": plant_d.duplicate(true)}


static func _is_seed_authorized_for(seed_item: Dictionary, actor_id: String) -> bool:
	var scope: String = String(seed_item.get("owner_scope", "private")).strip_edges().to_lower()
	if scope in ["household", "public"]:
		return true
	var owner_id: String = String(seed_item.get("owner_id", "")).strip_edges().to_lower()
	if owner_id.is_empty():
		return false
	return owner_id == actor_id.strip_edges().to_lower()


func autonomous_plant_in_existing_plot(
	actor_id: String,
	scene_path: String,
	seed_items: Array[Dictionary],
	day_serial: int,
	rng_seed: int = 101,
	item_ledger = null
) -> Dictionary:
	ensure_loaded()
	var clean_actor: String = actor_id.strip_edges()
	if clean_actor.is_empty():
		return {"ok": false, "reason": "missing_actor_id"}

	var candidate_pool: Array[Dictionary] = []
	if item_ledger != null:
		if not seed_items.is_empty():
			# 强制以账本实存物品为真源，绝不轻信伪造的种子字典
			for raw_si in seed_items:
				var sid_id: String = String(raw_si.get("item_id", "")).strip_edges()
				if sid_id.is_empty():
					continue
				var real_it: Dictionary = item_ledger.get_item(sid_id)
				if not real_it.is_empty():
					candidate_pool.append(real_it)
		else:
			candidate_pool = item_ledger.get_backpack_items_for(clean_actor)
	else:
		candidate_pool = seed_items

	var auth_seeds: Array[Dictionary] = []
	for si in candidate_pool:
		if not _is_seed_authorized_for(si, clean_actor):
			continue
		var st_si: Dictionary = si.get("state", {}) if si.get("state", null) is Dictionary else {}
		if not String(st_si.get("reserved_by_dish", "")).strip_edges().is_empty():
			continue
		var def_id: String = String(si.get("definition_id", si.get("seed_def_id", st_si.get("seed_def_id", "")))).strip_edges()
		var sp_id: String = String(si.get("species_id", st_si.get("species_id", ""))).strip_edges()
		if sp_id.is_empty() and not def_id.is_empty():
			sp_id = find_species_by_seed_def(def_id)
		if not sp_id.is_empty() and plant_defs.has(sp_id):
			auth_seeds.append({"item": si, "species_id": sp_id})
	if auth_seeds.is_empty():
		return {"ok": false, "reason": "no_authorized_seeds"}

	# 仅允许在已有菜地/花盆/种植箱的空位播种，严禁占用普通户外空地（ground）或覆盖已有植株
	var candidate_plots: Array[String] = []
	var pkeys: Array = plots.keys()
	pkeys.sort()
	for pk in pkeys:
		var pd: Dictionary = plots[pk]
		if String(pd.get("scene_path", "")) != scene_path:
			continue
		if not (String(pd.get("kind", "")) in AUTONOMY_PLOT_KINDS):
			continue
		if find_empty_slot(String(pk)) >= 0:
			candidate_plots.append(String(pk))
	if candidate_plots.is_empty():
		return {"ok": false, "reason": "no_empty_planter_slot"}

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = _stable_hash("auto_plant:%s:%d" % [clean_actor, day_serial], rng_seed)
	var chosen_plot: String = candidate_plots[rng.randi_range(0, candidate_plots.size() - 1)]
	var chosen_slot: int = find_empty_slot(chosen_plot)
	var chosen_seed: Dictionary = auth_seeds[rng.randi_range(0, auth_seeds.size() - 1)]
	var seed_item: Dictionary = chosen_seed["item"]
	var seed_item_id: String = String(seed_item.get("item_id", "")).strip_edges()

	var consumed_backup: Dictionary = {}
	if item_ledger != null:
		if seed_item_id.is_empty():
			return {"ok": false, "reason": "missing_seed_item_id"}
		var cons_res: Dictionary = item_ledger.consume_item(seed_item_id, clean_actor)
		if not bool(cons_res.get("ok", false)):
			return {"ok": false, "reason": String(cons_res.get("reason", "consume_seed_failed"))}
		consumed_backup = (cons_res.get("item", {}) as Dictionary).duplicate(true)

	var res: Dictionary = plant_seed({
		"species_id": String(chosen_seed["species_id"]),
		"scene_path": scene_path,
		"plot_uid": chosen_plot,
		"slot": chosen_slot,
		"planted_day": day_serial,
		"owner_id": clean_actor,
		"seed": _stable_hash("auto_seed:%s:%s:%d" % [chosen_plot, String(chosen_seed["species_id"]), day_serial], rng_seed),
	})
	if not bool(res.get("ok", false)):
		# 若播种失败，立即退还已扣减的种子
		if item_ledger != null and not consumed_backup.is_empty():
			item_ledger.create_item(consumed_backup)
		return res

	res["consumed_seed_item_id"] = seed_item_id
	return res


func water_plant(plant_id: String, day_serial: int, _actor_id: String = "") -> Dictionary:
	if not plants.has(plant_id):
		return {"ok": false, "reason": "plant_not_found"}
	var p: Dictionary = plants[plant_id]
	var was_wilted: bool = bool(p.get("wilted", false))
	var prev_w: int = int(p.get("last_watered_day", -999))
	p["last_watered_day"] = maxi(prev_w, day_serial)
	p["wilted"] = false
	if prev_w < day_serial:
		p["tended_days"] = int(p.get("tended_days", 0)) + 1
	p["lushness"] = maxf(float(p.get("lushness", 1.0)), 1.05)
	return {
		"ok": true,
		"plant_id": plant_id,
		"recovered_from_wilt": was_wilted,
		"plant": p.duplicate(true),
	}


func clear_plot_plants(plot_uid: String) -> Dictionary:
	var puid: String = plot_uid.strip_edges()
	if puid.is_empty() or not plots.has(puid):
		return {"ok": false, "reason": "plot_not_found"}
	var removed_ids: Array[String] = []
	for pid_k in plants.keys():
		var p_d: Dictionary = plants[pid_k]
		if String(p_d.get("plot_uid", "")) == puid:
			removed_ids.append(String(pid_k))
	if removed_ids.is_empty():
		return {"ok": false, "reason": "plot_already_empty"}
	for rid in removed_ids:
		plants.erase(rid)
	return {"ok": true, "plot_uid": puid, "removed_count": removed_ids.size(), "removed_ids": removed_ids}


func set_display_only(plant_id: String, enabled: bool) -> Dictionary:
	if not plants.has(plant_id):
		return {"ok": false, "reason": "plant_not_found"}
	var p: Dictionary = plants[plant_id]
	p["display_only"] = enabled
	return {"ok": true, "plant_id": plant_id, "display_only": enabled, "plant": p.duplicate(true)}


func transplant_plant(plant_id: String, target_plot_uid: String, target_slot: int = -1) -> Dictionary:
	if not plants.has(plant_id):
		return {"ok": false, "reason": "plant_not_found"}
	if not plots.has(target_plot_uid):
		return {"ok": false, "reason": "target_plot_not_found"}
	var slot_use: int = target_slot if target_slot >= 0 else find_empty_slot(target_plot_uid)
	var max_s: int = int((plots[target_plot_uid] as Dictionary).get("max_slots", 1))
	if slot_use < 0 or slot_use >= max_s:
		return {"ok": false, "reason": "no_empty_slot"}
	if not get_plant_at(target_plot_uid, slot_use).is_empty():
		return {"ok": false, "reason": "slot_occupied"}
	var p: Dictionary = plants[plant_id]
	p["plot_uid"] = target_plot_uid
	p["slot"] = slot_use
	p["scene_path"] = String((plots[target_plot_uid] as Dictionary).get("scene_path", p.get("scene_path", "")))
	return {"ok": true, "plant_id": plant_id, "plant": p.duplicate(true)}


func divide_flower(plant_id: String, target_plot_uid: String, target_slot: int = -1, day_serial: int = 1) -> Dictionary:
	ensure_loaded()
	if not plants.has(plant_id):
		return {"ok": false, "reason": "plant_not_found"}
	var src: Dictionary = plants[plant_id]
	var sid: String = String(src.get("species_id", ""))
	var pdef: Dictionary = plant_defs.get(sid, {})
	if String(pdef.get("category", "")) != "flower":
		return {"ok": false, "reason": "not_a_flower"}
	return plant_seed({
		"species_id": sid,
		"plot_uid": target_plot_uid,
		"slot": target_slot,
		"planted_day": day_serial,
		"owner_id": String(src.get("owner_id", "")),
		"flower_traits": (src.get("flower_traits", {}) as Dictionary).duplicate(true),
		"seed": int(src.get("seed", 101)),
		"display_only": bool(src.get("display_only", false)),
	})


func _compute_yield_and_lushness(p: Dictionary, pdef: Dictionary, season_name: String) -> Dictionary:
	var base_y: int = maxi(1, int(pdef.get("base_yield", 1)))
	var pref_s: String = String(pdef.get("preferred_season", "")).to_lower()
	var in_season: bool = (not pref_s.is_empty()) and (pref_s == season_name.strip_edges().to_lower())
	var well_tended: bool = (int(p.get("tended_days", 0)) >= 2) and (not bool(p.get("wilted", false)))
	var bonus_y: int = 0
	if in_season and well_tended:
		bonus_y = 1
	elif in_season or well_tended:
		bonus_y = 1 if base_y >= 2 else 0
	var lush: float = 1.0
	if bool(p.get("wilted", false)):
		lush = 0.72
	else:
		if well_tended:
			lush += 0.18
		if in_season:
			lush += 0.17
	return {"yield": base_y + bonus_y, "lushness": snappedf(lush, 0.01)}


func _are_plants_adjacent_for_pollination(p_a: Dictionary, p_b: Dictionary) -> bool:
	var plot_a_uid: String = String(p_a.get("plot_uid", ""))
	var plot_b_uid: String = String(p_b.get("plot_uid", ""))
	if not plots.has(plot_a_uid) or not plots.has(plot_b_uid):
		return false
	var plot_a: Dictionary = plots[plot_a_uid]
	var plot_b: Dictionary = plots[plot_b_uid]
	if not bool(plot_a.get("allow_spread", false)) or not bool(plot_b.get("allow_spread", false)):
		return false
	if plot_a_uid == plot_b_uid:
		return absi(int(p_a.get("slot", 0)) - int(p_b.get("slot", 0))) == 1
	var adj_a: Array = plot_a.get("adjacent_plot_uids", [])
	var adj_b: Array = plot_b.get("adjacent_plot_uids", [])
	return adj_a.has(plot_b_uid) or adj_b.has(plot_a_uid)


func _try_cross_pollinate_day(day_serial: int) -> Array[Dictionary]:
	var hybrids_created: Array[Dictionary] = []
	var bloom_ids: Array[String] = []
	var all_ids: Array = plants.keys()
	all_ids.sort()
	for pid_v in all_ids:
		var pid: String = String(pid_v)
		var p: Dictionary = plants[pid]
		var sid: String = String(p.get("species_id", ""))
		var pdef: Dictionary = plant_defs.get(sid, {})
		if not bool(pdef.get("can_cross_pollinate", false)):
			continue
		if int(p.get("growth_days", 0)) < int(pdef.get("growth_days", 3)):
			continue
		if bool(p.get("wilted", false)):
			continue
		bloom_ids.append(pid)

	var used_plots_today: Dictionary = {}
	for i in range(bloom_ids.size()):
		for j in range(i + 1, bloom_ids.size()):
			var pa: Dictionary = plants[bloom_ids[i]]
			var pb: Dictionary = plants[bloom_ids[j]]
			if String(pa["species_id"]) != String(pb["species_id"]):
				continue
			var ta: Dictionary = pa.get("flower_traits", {})
			var tb: Dictionary = pb.get("flower_traits", {})
			if String(ta.get("primary_color", "")) == String(tb.get("primary_color", "")):
				continue
			if not _are_plants_adjacent_for_pollination(pa, pb):
				continue

			var candidate_plot_uids: Array[String] = [String(pa["plot_uid"]), String(pb["plot_uid"])]
			var plot_a_adj: Array = (plots[String(pa["plot_uid"])] as Dictionary).get("adjacent_plot_uids", [])
			for av in plot_a_adj:
				var as_s: String = String(av)
				if plots.has(as_s) and bool((plots[as_s] as Dictionary).get("allow_spread", false)) and not candidate_plot_uids.has(as_s):
					candidate_plot_uids.append(as_s)

			var target_plot: String = ""
			var target_slot: int = -1
			for cp in candidate_plot_uids:
				if used_plots_today.has(cp):
					continue
				if not bool((plots[cp] as Dictionary).get("allow_spread", false)):
					continue
				var fs: int = find_empty_slot(cp)
				if fs >= 0:
					target_plot = cp
					target_slot = fs
					break

			if target_plot.is_empty():
				continue

			var breed_seed: int = _stable_hash("breed:%s:%s:%d" % [String(pa["plant_id"]), String(pb["plant_id"]), day_serial], int(pa["seed"]) ^ int(pb["seed"]))
			var child_traits: Dictionary = breed_flower_traits(
				String(pa["species_id"]),
				ta,
				tb,
				breed_seed,
				[String(pa["plant_id"]), String(pb["plant_id"])]
			)
			var child_res: Dictionary = plant_seed({
				"species_id": String(pa["species_id"]),
				"plot_uid": target_plot,
				"slot": target_slot,
				"planted_day": day_serial,
				"owner_id": String(pa.get("owner_id", "")),
				"flower_traits": child_traits,
				"seed": breed_seed,
				"watered_on_plant": true,
			})
			if bool(child_res.get("ok", false)):
				used_plots_today[target_plot] = true
				hybrids_created.append(child_res["plant"] as Dictionary)

	return hybrids_created


func advance_day_range(
	first_day: int,
	last_day: int,
	weather_by_day: Dictionary = {},
	season_by_day: Dictionary = {}
) -> Dictionary:
	ensure_loaded()
	if last_day < first_day:
		return {"ok": true, "days_processed": 0, "rain_watered": 0, "wilted_count": 0, "hybrids": []}

	var rain_watered_total: int = 0
	var hybrids_all: Array[Dictionary] = []
	var days_processed: int = 0

	for d in range(first_day, last_day + 1):
		days_processed += 1
		var w_entry: Variant = weather_by_day.get(d, weather_by_day.get(String.num_int64(d), "clear"))
		var rainy: bool = _is_rainy(w_entry)
		var season_s: String = String(season_by_day.get(d, season_by_day.get(String.num_int64(d), "spring")))
		if w_entry is Dictionary and (w_entry as Dictionary).has("season"):
			season_s = String((w_entry as Dictionary)["season"])

		var pids: Array = plants.keys()
		pids.sort()
		for pid_v in pids:
			var p: Dictionary = plants[String(pid_v)]
			var last_proc: int = int(p.get("last_processed_day", int(p.get("planted_day", d))))
			if d <= last_proc:
				continue

			var puid: String = String(p.get("plot_uid", ""))
			var plot_d: Dictionary = plots.get(puid, {})
			var is_outdoor_uncovered: bool = bool(plot_d.get("outdoor", true)) and (not bool(plot_d.get("covered", false)))
			var sid: String = String(p.get("species_id", ""))
			var pdef: Dictionary = plant_defs.get(sid, {})
			var req_growth: int = maxi(1, int(pdef.get("growth_days", 3)))
			var regrow_d: int = maxi(0, int(pdef.get("regrow_days", 0)))

			if rainy and is_outdoor_uncovered:
				if int(p.get("last_watered_day", -999)) < d:
					p["tended_days"] = int(p.get("tended_days", 0)) + 1
				p["last_watered_day"] = d
				p["wilted"] = false
				rain_watered_total += 1
			else:
				if int(p.get("last_watered_day", -999)) < d - 1:
					p["wilted"] = true

			var prev_g: int = int(p.get("growth_days", 0))
			var next_g: int = prev_g + 1
			p["growth_days"] = next_g
			p["last_processed_day"] = d

			var yl: Dictionary = _compute_yield_and_lushness(p, pdef, season_s)
			p["lushness"] = float(yl["lushness"])

			if prev_g < req_growth and next_g >= req_growth:
				p["yield_remaining"] = int(yl["yield"])
				p["regrow_progress_days"] = 0
			elif next_g > req_growth and int(p.get("yield_remaining", 0)) <= 0 and regrow_d > 0:
				var rp: int = int(p.get("regrow_progress_days", 0)) + 1
				if rp >= regrow_d:
					p["yield_remaining"] = int(yl["yield"])
					p["regrow_progress_days"] = 0
				else:
					p["regrow_progress_days"] = rp

		# 幂等杂交保护：同一游戏日绝不因重复跨日调用而二次杂交！
		if d > last_pollinated_day_serial:
			var day_hybrids: Array[Dictionary] = _try_cross_pollinate_day(d)
			for h in day_hybrids:
				hybrids_all.append(h)
			last_pollinated_day_serial = d

	var wilted_cnt: int = 0
	for pv in plants.values():
		if bool((pv as Dictionary).get("wilted", false)):
			wilted_cnt += 1

	return {
		"ok": true,
		"days_processed": days_processed,
		"rain_watered": rain_watered_total,
		"wilted_count": wilted_cnt,
		"hybrids": hybrids_all,
	}


func can_harvest(plant_id: String, is_autonomy: bool = false) -> Dictionary:
	if not plants.has(plant_id):
		return {"ok": false, "reason": "plant_not_found"}
	var p: Dictionary = plants[plant_id]
	if is_autonomy and bool(p.get("display_only", false)):
		return {"ok": false, "reason": "display_only_protected"}
	if int(p.get("yield_remaining", 0)) <= 0:
		return {"ok": false, "reason": "not_ready"}
	return {"ok": true, "reason": ""}


static func _find_free_backpack_slots(item_ledger, holder_id: String, needed: int) -> Array[int]:
	var free_slots: Array[int] = []
	if item_ledger == null or needed <= 0:
		return free_slots
	var used: Dictionary = {}
	var bag: Array[Dictionary] = item_ledger.get_backpack_items_for(holder_id)
	for it in bag:
		var loc: Dictionary = it.get("location", {}) if it.get("location", null) is Dictionary else {}
		used[int(loc.get("slot_idx", -1))] = true
	var cap: int = int(item_ledger.BACKPACK_CAPACITY)
	for slot_i in range(cap):
		if not used.has(slot_i):
			free_slots.append(slot_i)
			if free_slots.size() >= needed:
				break
	return free_slots


func harvest_plant(
	plant_id: String,
	actor_id: String,
	is_autonomy: bool = false,
	item_ledger = null,
	day_serial: int = 1,
	timestamp_unix: int = 0
) -> Dictionary:
	ensure_loaded()
	var chk: Dictionary = can_harvest(plant_id, is_autonomy)
	if not bool(chk.get("ok", false)):
		return chk
	var clean_actor: String = actor_id.strip_edges()
	if clean_actor.is_empty():
		return {"ok": false, "reason": "missing_actor_id"}

	var p: Dictionary = plants[plant_id]
	var sid: String = String(p.get("species_id", ""))
	var pdef: Dictionary = plant_defs.get(sid, {})
	var harvest_mode: String = String(pdef.get("harvest_mode", "multi"))
	var yield_cnt: int = maxi(1, int(p.get("yield_remaining", 1)))
	var ts: int = timestamp_unix if timestamp_unix > 0 else int(Time.get_unix_time_from_system())

	var free_slots: Array[int] = []
	if item_ledger != null:
		# 前置空位检查：必须有足够容纳全部 yield_cnt 的背包空位，否则干净失败且不损作物！
		free_slots = _find_free_backpack_slots(item_ledger, clean_actor, yield_cnt)
		if free_slots.size() < yield_cnt:
			return {
				"ok": false,
				"reason": "backpack_full",
				"required_slots": yield_cnt,
				"available_slots": free_slots.size(),
			}

	var produced_items: Array[Dictionary] = []
	var created_ids: Array[String] = []
	for idx in range(yield_cnt):
		var item_kind: String = String(pdef.get("harvest_item_kind", "ingredient"))
		var st_d: Dictionary = {
			"species_id": sid,
			"sell_price": int(pdef.get("sell_price", 16)),
			"lushness": float(p.get("lushness", 1.0)),
		}
		if not (p.get("flower_traits", {}) as Dictionary).is_empty():
			st_d["flower_traits"] = (p["flower_traits"] as Dictionary).duplicate(true)
		var it: Dictionary = {
			"kind": item_kind,
			"definition_id": "harvest_" + sid,
			"title": String(pdef.get("harvest_title_zh", sid)),
			"block_id": String(pdef.get("block_id", "prop_potted_herb")),
			"variant": "default",
			"handheld_prop": String(pdef.get("handheld_prop", "croissant")),
			"owner_scope": "private",
			"owner_id": clean_actor,
			"creator_id": clean_actor,
			"reorderable": false,
			"origin": {
				"kind": "gardening",
				"actor_id": clean_actor,
				"plant_id": plant_id,
				"plot_uid": String(p.get("plot_uid", "")),
				"scene_path": String(p.get("scene_path", "")),
				"day_serial": day_serial,
				"timestamp_unix": ts,
			},
			"state": st_d,
		}
		if item_ledger != null:
			it["location"] = {
				"kind": "backpack",
				"holder_id": clean_actor,
				"slot_idx": free_slots[idx],
			}
			var cr_res: Dictionary = item_ledger.create_item(it)
			if not bool(cr_res.get("ok", false)):
				# 任一写入失败即整步回滚已创建的产出，且植株保持完好
				for rollback_id in created_ids:
					item_ledger.consume_item(rollback_id, clean_actor)
				return {"ok": false, "reason": String(cr_res.get("reason", "create_item_failed"))}
			var new_id: String = String(cr_res["item_id"])
			created_ids.append(new_id)
			produced_items.append((cr_res["item"] as Dictionary).duplicate(true))
		else:
			it["item_id"] = "item_%s_%s_%d" % [sid, plant_id, idx]
			produced_items.append(it)

	var plant_removed: bool = false
	if harvest_mode == "single":
		plants.erase(plant_id)
		plant_removed = true
	else:
		p["yield_remaining"] = 0
		p["regrow_progress_days"] = 0

	return {
		"ok": true,
		"plant_id": plant_id,
		"harvest_mode": harvest_mode,
		"plant_removed": plant_removed,
		"yield_count": yield_cnt,
		"items": produced_items,
	}


func list_autonomy_water_targets(scene_path: String, day_serial: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var pids: Array = plants.keys()
	pids.sort()
	for pid_v in pids:
		var p: Dictionary = plants[String(pid_v)]
		if String(p.get("scene_path", "")) != scene_path:
			continue
		if bool(p.get("wilted", false)) or int(p.get("last_watered_day", -999)) < day_serial:
			out.append(p.duplicate(true))
	return out


func list_autonomy_harvest_targets(scene_path: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var pids: Array = plants.keys()
	pids.sort()
	for pid_v in pids:
		var p: Dictionary = plants[String(pid_v)]
		if String(p.get("scene_path", "")) != scene_path:
			continue
		if bool(p.get("display_only", false)):
			continue
		if int(p.get("yield_remaining", 0)) > 0:
			out.append(p.duplicate(true))
	return out


func export_state() -> Dictionary:
	return {
		"schema": "mai_valley_garden_v1",
		"plots": plots.duplicate(true),
		"plants": plants.duplicate(true),
		"last_pollinated_day_serial": last_pollinated_day_serial,
		"plant_seq": _plant_seq,
	}


func import_state(raw: Dictionary) -> void:
	clear()
	if raw.is_empty():
		return
	_plant_seq = maxi(0, int(raw.get("plant_seq", 0)))
	last_pollinated_day_serial = int(raw.get("last_pollinated_day_serial", -999))
	var raw_plots: Variant = raw.get("plots", {})
	if raw_plots is Dictionary:
		plots = (raw_plots as Dictionary).duplicate(true)
	var raw_plants: Variant = raw.get("plants", {})
	if raw_plants is Dictionary:
		plants = (raw_plants as Dictionary).duplicate(true)
