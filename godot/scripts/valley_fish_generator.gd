extends RefCounted
## Mai Valley · 程序化个体鱼类生成器（preload 安全，不依赖全局 class_name）
## 根据 (species_id, fish_seed) 确定性生成个体体长、独立花纹变异、体型/鳍尾比例与售价，
## 保证读档、转交与展示时个体外观与参数完全一致。

const DEFAULT_SPECIES_PATH: String = "res://assets/gameplay/fish_species.json"
const VALID_VARIANTS: PackedStringArray = ["normal", "albino", "melanistic", "gold", "spotted"]
const DEFAULT_VARIANT_DEFS: Dictionary = {
	"normal": {"label_zh": "常见纹色", "price_mult": 1.0, "rare": false},
	"albino": {"label_zh": "月白变异", "price_mult": 1.35, "rare": true},
	"melanistic": {"label_zh": "墨影变异", "price_mult": 1.35, "rare": true},
	"gold": {"label_zh": "流金变异", "price_mult": 1.45, "rare": true},
	"spotted": {"label_zh": "星斑变异", "price_mult": 1.3, "rare": true},
}

var species_by_id: Dictionary = {}
var species_order: Array[String] = []
var variant_defs: Dictionary = DEFAULT_VARIANT_DEFS.duplicate(true)
var _loaded: bool = false
var _load_attempted: bool = false


func _init(auto_load: bool = true) -> void:
	if auto_load:
		load_species_catalog(DEFAULT_SPECIES_PATH)


func load_species_catalog(path: String = DEFAULT_SPECIES_PATH) -> Dictionary:
	species_by_id.clear()
	species_order.clear()
	variant_defs = DEFAULT_VARIANT_DEFS.duplicate(true)
	_loaded = false
	_load_attempted = true

	if not FileAccess.file_exists(path):
		return {"ok": false, "reason": "species_file_missing", "count": 0}
	var raw_txt: String = FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(raw_txt)
	if not (parsed is Dictionary):
		return {"ok": false, "reason": "species_json_invalid", "count": 0}
	var root_d: Dictionary = parsed

	var raw_vars: Variant = root_d.get("variants", {})
	if raw_vars is Dictionary and not (raw_vars as Dictionary).is_empty():
		variant_defs = (raw_vars as Dictionary).duplicate(true)

	var raw_list: Variant = root_d.get("species", [])
	if raw_list is Array:
		for entry_v in (raw_list as Array):
			if not (entry_v is Dictionary):
				continue
			var sp: Dictionary = (entry_v as Dictionary).duplicate(true)
			var sid: String = String(sp.get("id", "")).strip_edges()
			if sid.is_empty():
				continue
			species_by_id[sid] = sp
			species_order.append(sid)

	_loaded = not species_by_id.is_empty()
	return {"ok": _loaded, "reason": "" if _loaded else "empty_species_catalog", "count": species_order.size()}


func ensure_loaded() -> void:
	if not _loaded and not _load_attempted:
		load_species_catalog(DEFAULT_SPECIES_PATH)


func has_species(species_id: String) -> bool:
	ensure_loaded()
	return species_by_id.has(species_id)


func get_species(species_id: String) -> Dictionary:
	ensure_loaded()
	if species_by_id.has(species_id):
		return (species_by_id[species_id] as Dictionary).duplicate(true)
	return {}


func list_species() -> Array[Dictionary]:
	ensure_loaded()
	var out: Array[Dictionary] = []
	for sid in species_order:
		out.append((species_by_id[sid] as Dictionary).duplicate(true))
	return out


func get_species_count() -> int:
	ensure_loaded()
	return species_order.size()


static func _stable_stream_seed(tag: String, base_seed: int, stream_id: int) -> int:
	var h: int = 2166136261
	h = int((h ^ (base_seed & 0x7FFFFFFF)) * 16777619) & 0x7FFFFFFF
	h = int((h ^ ((base_seed >> 16) & 0x7FFFFFFF)) * 16777619) & 0x7FFFFFFF
	h = int((h ^ (stream_id * 2654435761)) * 16777619) & 0x7FFFFFFF
	for i in range(tag.length()):
		h = int((h ^ tag.unicode_at(i)) * 16777619) & 0x7FFFFFFF
	if h == 0:
		h = 135792468
	return h


static func _make_rng(tag: String, base_seed: int, stream_id: int) -> RandomNumberGenerator:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = _stable_stream_seed(tag, base_seed, stream_id)
	return rng


func compute_species_weight(species_id: String, context: Dictionary, player_controlled: bool = false, bait_bonus: float = 0.0) -> float:
	ensure_loaded()
	if not species_by_id.has(species_id):
		return 0.0
	var sp: Dictionary = species_by_id[species_id]
	var weights: Dictionary = sp.get("weights", {}) if sp.get("weights", null) is Dictionary else {}

	var terrain_k: String = String(context.get("terrain", "pond")).strip_edges().to_lower()
	var weather_k: String = String(context.get("weather", "clear")).strip_edges().to_lower()
	var time_k: String = String(context.get("time", "day")).strip_edges().to_lower()
	var season_k: String = String(context.get("season", "spring")).strip_edges().to_lower()

	var t_map: Dictionary = weights.get("terrain", {}) if weights.get("terrain", null) is Dictionary else {}
	var w_map: Dictionary = weights.get("weather", {}) if weights.get("weather", null) is Dictionary else {}
	var tm_map: Dictionary = weights.get("time", {}) if weights.get("time", null) is Dictionary else {}
	var s_map: Dictionary = weights.get("season", {}) if weights.get("season", null) is Dictionary else {}

	var wt: float = maxf(0.05, float(t_map.get(terrain_k, 1.0)))
	var ww: float = maxf(0.05, float(w_map.get(weather_k, 1.0)))
	var wtm: float = maxf(0.05, float(tm_map.get(time_k, 1.0)))
	var ws: float = maxf(0.05, float(s_map.get(season_k, 1.0)))

	var rarity: String = String(sp.get("rarity", "common")).to_lower()
	var rarity_mult: float = 1.0
	if rarity == "uncommon":
		rarity_mult = 0.62
	elif rarity == "rare":
		rarity_mult = 0.30

	# 居民自主可钓全部鱼种；玩家亲手操作或使用鱼饵略微提升稀有鱼概率
	if player_controlled:
		if rarity == "rare":
			rarity_mult *= 1.45
		elif rarity == "uncommon":
			rarity_mult *= 1.15
	if bait_bonus > 0.0:
		if rarity == "rare":
			rarity_mult *= (1.0 + clampf(bait_bonus, 0.0, 0.5))
		elif rarity == "uncommon":
			rarity_mult *= (1.0 + clampf(bait_bonus, 0.0, 0.5) * 0.5)

	return wt * ww * wtm * ws * rarity_mult


func roll_species_id(context: Dictionary, roll_seed: int, player_controlled: bool = false, bait_bonus: float = 0.0) -> String:
	ensure_loaded()
	if species_order.is_empty():
		return ""
	var total_w: float = 0.0
	var table: Array[Dictionary] = []
	for sid in species_order:
		var w: float = compute_species_weight(sid, context, player_controlled, bait_bonus)
		if w > 0.0:
			total_w += w
			table.append({"id": sid, "cum": total_w})
	if table.is_empty() or total_w <= 0.0:
		return species_order[0]
	var rng: RandomNumberGenerator = _make_rng("roll_species", roll_seed, 101)
	var pick: float = rng.randf() * total_w
	for row in table:
		if pick <= float(row["cum"]):
			return String(row["id"])
	return String(table[table.size() - 1]["id"])


static func _roll_bell_length(min_mm: int, common_mm: int, max_mm: int, rng: RandomNumberGenerator) -> int:
	# 3 次均匀采样均值形成以 0.5 为中心的钟形分布，分段映射到 [min_mm, common_mm] 与 [common_mm, max_mm]
	var u: float = (rng.randf() + rng.randf() + rng.randf()) / 3.0
	var raw_len: float = float(common_mm)
	if u <= 0.5:
		var t_lo: float = u * 2.0
		raw_len = lerpf(float(min_mm), float(common_mm), t_lo)
	else:
		var t_hi: float = (u - 0.5) * 2.0
		raw_len = lerpf(float(common_mm), float(max_mm), t_hi)
	return clampi(int(roundf(raw_len)), min_mm, max_mm)


static func _roll_pattern_variant(rng: RandomNumberGenerator, rare_odds_boost: float) -> String:
	# 独立随机流：与体长完全解耦
	var rare_chance: float = clampf(0.06 + maxf(0.0, rare_odds_boost), 0.0, 0.45)
	var p: float = rng.randf()
	if p >= rare_chance:
		return "normal"
	var sub: float = rng.randf()
	if sub < 0.28:
		return "spotted"
	if sub < 0.56:
		return "albino"
	if sub < 0.80:
		return "melanistic"
	return "gold"


static func _classify_size(length_mm: int, min_mm: int, common_mm: int, max_mm: int) -> String:
	var lo_span: float = maxf(1.0, float(common_mm - min_mm))
	var hi_span: float = maxf(1.0, float(max_mm - common_mm))
	if float(length_mm) <= float(min_mm) + lo_span * 0.25:
		return "tiny"
	if float(length_mm) < float(common_mm) - lo_span * 0.25:
		return "small"
	if float(length_mm) >= float(common_mm) + hi_span * 0.72:
		return "record_class"
	if float(length_mm) > float(common_mm) + hi_span * 0.28:
		return "large"
	return "common"


static func _resolve_fish_bounds(sp: Dictionary) -> Dictionary:
	var min_mm: int = maxi(10, int(sp.get("min_mm", int(roundf(float(sp.get("cm_min", 15.0)) * 10.0)))))
	var max_mm: int = maxi(min_mm + 20, int(sp.get("max_mm", int(roundf(float(sp.get("cm_max", 35.0)) * 10.0)))))
	var default_common: int = clampi(int(roundf(lerpf(float(min_mm), float(max_mm), 0.42))), min_mm, max_mm)
	var common_mm: int = clampi(int(sp.get("common_mm", default_common)), min_mm, max_mm)
	var base_p: int = maxi(1, int(sp.get("base_price", int(sp.get("price", 200)))))
	return {"min_mm": min_mm, "common_mm": common_mm, "max_mm": max_mm, "base_p": base_p}


func _get_variant_info(pattern_variant: String) -> Dictionary:
	if variant_defs.has(pattern_variant) and variant_defs[pattern_variant] is Dictionary:
		return variant_defs[pattern_variant] as Dictionary
	if DEFAULT_VARIANT_DEFS.has(pattern_variant):
		return DEFAULT_VARIANT_DEFS[pattern_variant] as Dictionary
	return {}


func _compute_sell_price_for_bounds(base_p: int, length_mm: int, min_mm: int, common_mm: int, max_mm: int, pattern_variant: String) -> int:
	# 售价以鱼种为主，体长仅带来小幅浮动（约 -10% ~ +16%）
	var size_ratio: float = 0.0
	if length_mm >= common_mm:
		size_ratio = clampf(float(length_mm - common_mm) / maxf(1.0, float(max_mm - common_mm)), 0.0, 1.0)
	else:
		size_ratio = -clampf(float(common_mm - length_mm) / maxf(1.0, float(common_mm - min_mm)), 0.0, 1.0)
	var size_mult: float = 1.0 + (size_ratio * 0.16 if size_ratio >= 0.0 else size_ratio * 0.10)
	var v_info: Dictionary = _get_variant_info(pattern_variant)
	var var_mult: float = float(v_info.get("price_mult", 1.0))
	return maxi(1, int(roundf(float(base_p) * size_mult * var_mult)))


func compute_sell_price(species_id: String, length_mm: int, pattern_variant: String) -> int:
	ensure_loaded()
	if not species_by_id.has(species_id):
		return 10
	var sp: Dictionary = species_by_id[species_id]
	var base_p: int = maxi(1, int(sp.get("base_price", 20)))
	var min_mm: int = maxi(1, int(sp.get("min_mm", 100)))
	var common_mm: int = maxi(min_mm, int(sp.get("common_mm", 200)))
	var max_mm: int = maxi(common_mm + 1, int(sp.get("max_mm", 350)))
	return _compute_sell_price_for_bounds(base_p, length_mm, min_mm, common_mm, max_mm, pattern_variant)


func generate_fish(
	species_id: String,
	fish_seed: int,
	player_controlled: bool = false,
	variant_override: String = ""
) -> Dictionary:
	ensure_loaded()
	if not species_by_id.has(species_id):
		return {}
	return generate_specimen_from_spec(species_by_id[species_id] as Dictionary, fish_seed, player_controlled, variant_override)


func generate_specimen_from_spec(
	sp: Dictionary,
	fish_seed: int,
	player_controlled: bool = false,
	variant_override: String = ""
) -> Dictionary:
	## Reusable procedural fish specimen generator for ANY species catalog (legacy OR ACNH Isle!).
	## Deterministic 3-stream RNG: (1) bell-curve length_mm, (2) decoupled 5-variant pattern, (3) morph ratios & price.
	if sp.is_empty():
		return {}
	var species_id: String = String(sp.get("id", sp.get("species_id", "fish_unknown"))).strip_edges()
	var bnd: Dictionary = _resolve_fish_bounds(sp)
	var min_mm: int = int(bnd["min_mm"])
	var common_mm: int = int(bnd["common_mm"])
	var max_mm: int = int(bnd["max_mm"])
	var base_p: int = int(bnd["base_p"])

	# 相互独立的随机流：流 1 体长，流 2 变异花纹，流 3 形态微调比例
	var rng_len: RandomNumberGenerator = _make_rng(species_id + ":length", fish_seed, 11)
	var rng_var: RandomNumberGenerator = _make_rng(species_id + ":variant", fish_seed, 29)
	var rng_morph: RandomNumberGenerator = _make_rng(species_id + ":morph", fish_seed, 47)

	var length_mm: int = _roll_bell_length(min_mm, common_mm, max_mm, rng_len)
	var rare_boost: float = 0.05 if player_controlled else 0.0
	var variant: String = variant_override.strip_edges().to_lower()
	if variant.is_empty() or not (variant in VALID_VARIANTS):
		variant = _roll_pattern_variant(rng_var, rare_boost)

	var len_norm: float = clampf(float(length_mm - min_mm) / maxf(1.0, float(max_mm - min_mm)), 0.0, 1.0)
	var body_scale_ratio: float = snappedf(clampf(0.90 + len_norm * 0.16 + rng_morph.randf_range(-0.05, 0.05), 0.84, 1.18), 0.001)
	var fin_scale_ratio: float = snappedf(clampf(0.88 + rng_morph.randf_range(0.0, 0.28) + (0.04 if variant != "normal" else 0.0), 0.84, 1.24), 0.001)
	var pattern_density: float = snappedf(rng_morph.randf_range(0.25, 0.95), 0.001)
	var color_shift: float = snappedf(rng_morph.randf_range(-0.08, 0.08), 0.001)

	var sell_price: int = _compute_sell_price_for_bounds(base_p, length_mm, min_mm, common_mm, max_mm, variant)
	var v_info: Dictionary = _get_variant_info(variant)
	var variant_label: String = String(v_info.get("label_zh", "常见纹色"))
	var is_rare_var: bool = (variant != "normal")

	return {
		"species_id": species_id,
		"species_name": String(sp.get("name_zh", sp.get("name", species_id))),
		"seed": fish_seed,
		"length_mm": length_mm,
		"length_cm": snappedf(float(length_mm) / 10.0, 0.1),
		"size_class": _classify_size(length_mm, min_mm, common_mm, max_mm),
		"pattern_variant": variant,
		"pattern_variant_label": variant_label,
		"is_rare_variant": is_rare_var,
		"body_profile": String(sp.get("body_profile", "plump")),
		"fin_style": String(sp.get("fin_style", "fan")),
		"pattern_type": String(sp.get("pattern_type", "shimmer")),
		"palette_ramp": String(sp.get("palette_ramp", "wall_butter")),
		"accent_ramp": String(sp.get("accent_ramp", "wood_oak")),
		"body_scale_ratio": body_scale_ratio,
		"fin_scale_ratio": fin_scale_ratio,
		"pattern_density": pattern_density,
		"color_shift": color_shift,
		"edible": bool(sp.get("edible", true)),
		"rarity": String(sp.get("rarity", "common")),
		"fight_tier": int(sp.get("fight_tier", 1)),
		"sell_price": sell_price,
		"player_caught": player_controlled,
	}


func reconstruct_from_state(state_d: Dictionary, species_spec_override: Dictionary = {}) -> Dictionary:
	var sid: String = String(state_d.get("species_id", "")).strip_edges()
	if sid.is_empty() and not species_spec_override.is_empty():
		sid = String(species_spec_override.get("id", species_spec_override.get("species_id", ""))).strip_edges()
	if sid.is_empty():
		return {}
	var f_seed: int = int(state_d.get("seed", 0))
	var saved_var: String = String(state_d.get("pattern_variant", ""))
	var p_caught: bool = bool(state_d.get("player_caught", false))
	var src_sp: Dictionary = species_spec_override
	var spec: Dictionary = {}
	if not src_sp.is_empty():
		spec = generate_specimen_from_spec(src_sp, f_seed, p_caught, saved_var)
	else:
		ensure_loaded()
		if species_by_id.has(sid):
			src_sp = species_by_id[sid] as Dictionary
			spec = generate_specimen_from_spec(src_sp, f_seed, p_caught, saved_var)
	if spec.is_empty():
		return {}
	if state_d.has("length_mm"):
		var ov_len: int = int(state_d["length_mm"])
		spec["length_mm"] = ov_len
		spec["length_cm"] = snappedf(float(ov_len) / 10.0, 0.1)
		var bnd: Dictionary = _resolve_fish_bounds(src_sp)
		spec["size_class"] = _classify_size(ov_len, int(bnd["min_mm"]), int(bnd["common_mm"]), int(bnd["max_mm"]))
	if state_d.has("sell_price"):
		spec["sell_price"] = int(state_d["sell_price"])
	return spec


static func _handheld_prop_for_fish(specimen: Dictionary) -> String:
	var var_s: String = String(specimen.get("pattern_variant", "normal")).strip_edges().to_lower()
	var pal: String = String(specimen.get("palette_ramp", "")).strip_edges().to_lower()
	if var_s == "gold" or pal in ["brass_gold", "wall_butter", "roof_honey_thatch", "fabric_ochre"]:
		return "caught_fish_gold"
	if pal in ["fabric_coral", "roof_berry_red", "roof_terracotta", "wall_blush"]:
		return "caught_fish_coral"
	return "caught_fish_teal"


func build_fish_item_spec(
	specimen: Dictionary,
	owner_id: String,
	actor_id: String,
	scene_path: String = "",
	day_serial: int = 1,
	timestamp_unix: int = 0,
	protected_flag: bool = false
) -> Dictionary:
	var sid: String = String(specimen.get("species_id", "sunny_crucian"))
	var sp_name: String = String(specimen.get("species_name", sid))
	var length_cm: float = float(specimen.get("length_cm", snappedf(float(specimen.get("length_mm", 200)) / 10.0, 0.1)))
	var var_s: String = String(specimen.get("pattern_variant", "normal"))
	var title_s: String = "%s（%.1fcm）" % [sp_name, length_cm]
	if var_s != "normal":
		title_s = "%s·%s（%.1fcm）" % [sp_name, String(specimen.get("pattern_variant_label", var_s)), length_cm]
	return {
		"kind": "fish",
		"definition_id": "fish_" + sid,
		"title": title_s,
		"block_id": "prop_bread_basket",
		"variant": "default",
		"handheld_prop": _handheld_prop_for_fish(specimen),
		"owner_scope": "private",
		"owner_id": owner_id,
		"creator_id": actor_id,
		"reorderable": false,
		"origin": {
			"kind": "fishing",
			"actor_id": actor_id,
			"scene_path": scene_path,
			"day_serial": day_serial,
			"timestamp_unix": timestamp_unix,
		},
		"state": {
			"species_id": sid,
			"species_name": sp_name,
			"seed": int(specimen.get("seed", 0)),
			"length_mm": int(specimen.get("length_mm", 200)),
			"length_cm": length_cm,
			"size_class": String(specimen.get("size_class", "common")),
			"pattern_variant": var_s,
			"pattern_variant_label": String(specimen.get("pattern_variant_label", "常见纹色")),
			"is_rare_variant": bool(specimen.get("is_rare_variant", false)),
			"body_profile": String(specimen.get("body_profile", "plump")),
			"fin_style": String(specimen.get("fin_style", "fan")),
			"pattern_type": String(specimen.get("pattern_type", "shimmer")),
			"palette_ramp": String(specimen.get("palette_ramp", "wall_butter")),
			"accent_ramp": String(specimen.get("accent_ramp", "wood_oak")),
			"body_scale_ratio": float(specimen.get("body_scale_ratio", 1.0)),
			"fin_scale_ratio": float(specimen.get("fin_scale_ratio", 1.0)),
			"pattern_density": float(specimen.get("pattern_density", 0.5)),
			"color_shift": float(specimen.get("color_shift", 0.0)),
			"edible": bool(specimen.get("edible", true)),
			"sell_price": int(specimen.get("sell_price", 20)),
			"player_caught": bool(specimen.get("player_caught", false)),
			"protected": protected_flag,
			"protection_reasons": [],
			"stocked": false,
		},
	}
