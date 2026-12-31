extends RefCounted
class_name IslePersonalityQuirks
## Local behavior uses the player's explicit choices. Prose stays for roleplay.

const Traits = preload("res://scripts/isle/core/isle_resident_traits.gd")

const ARCHETYPES: Array[String] = ["lively", "dreamy", "thinker", "cool"]
const INTERESTS := {
	"钓鱼": ["fish", "fish_bank", "fish_watch"],
	"捕虫": ["bug_watch", "bug_stalk"],
	"潜水": ["sea_shore", "fish_bank", "view"],
	"园艺": ["water", "water_garden", "plant"],
	"种植": ["plant", "harvest_crop", "water_garden"],
	"采集": ["harvest", "gather", "hit_rock"],
	"烹饪": ["cook", "dining"],
	"木工": ["workbench", "diy_tinker", "chop_tree", "crafting"],
	"建造": ["workbench", "diy_tinker", "hit_rock", "crafting"],
	"绘画": ["easel", "window_peek", "paint"],
	"阅读": ["read", "bookshelf_browse", "bulletin_read", "reading"],
	"音乐": ["music", "jukebox", "instrument", "music_listen", "hum_tune"],
	"游戏": ["tabletop", "guest_chat", "partner_visit", "duo_game"],
	"穿搭": ["mirror", "wardrobe", "shop", "boutique"],
	"装修": ["workbench", "diy_tinker", "tidy", "decor"],
	"购物": ["shop", "boutique", "commerce", "stall_browse"],
	"摄影": ["photo_spot", "view", "window_peek", "gaze_sky"],
	"散步": ["stroll", "stroll_plaza", "stroll_shore"],
	"观景": ["view", "photo_spot", "window_peek", "fish_bank", "gaze_sky"],
	"美食": ["cook", "dining", "sip_tea"],
}


static func settings(villagers: Variant, cid: String) -> Variant:
	var store: Variant = villagers.get("_residents_store") if villagers != null else null
	return store.get_resident(cid) if store != null else null


static func enjoys(state: Variant, kind: String) -> bool:
	if state != null and "hobbies" in state:
		for hobby in state.hobbies:
			if kind in INTERESTS.get(hobby, []):
				return true
	return false


static func traits_of(state: Variant) -> Array:
	return state.traits if state != null and "traits" in state else []


static func bedtime(state: Variant, default_hour: int = 22) -> int:
	if state != null and "chronotype" in state:
		match state.chronotype:
			"早起": return 21
			"夜猫子": return 0
	return default_hour


static func is_night(state: Variant, hour: int, default_hour: int = 22) -> bool:
	return posmod(hour - bedtime(state, default_hour), 24) < 8


static func learned_habits_of(state: Variant) -> Array:
	return state.learned_habits if state != null and "learned_habits" in state else []


static func has_habit_for_hour(state: Variant, hour: int, activity: String) -> bool:
	var hkey := Traits.make_habit_key(Traits.period_for_hour(hour), activity)
	if hkey.is_empty():
		return false
	return learned_habits_of(state).has(hkey)


static func matching_habits_for_hour(state: Variant, hour: int) -> Array[String]:
	var out: Array[String] = []
	var period := Traits.period_for_hour(hour)
	var prefix := period + "|"
	for hv in learned_habits_of(state):
		var hs := String(hv)
		if hs.begins_with(prefix):
			var act := hs.trim_prefix(prefix)
			if not act.is_empty() and not out.has(act):
				out.append(act)
	return out


# =============================================================================
# 16-Trait Observable Behavioral Modifiers (Pure, Zero Hidden Mood/Affinity)
# =============================================================================
static func walk_speed_scale(state: Variant) -> float:
	var traits := traits_of(state)
	var mult := 1.0
	if "活泼" in traits:
		mult *= 1.10
	if "勤快" in traits:
		mult *= 1.06
	if "悠闲" in traits:
		mult *= 0.88
	if "慵懒" in traits:
		mult *= 0.90
	return clampf(mult, 0.80, 1.16)


static func seat_duration_scale(state: Variant) -> float:
	var traits := traits_of(state)
	var mult := 1.0
	if "慵懒" in traits:
		mult *= 1.45
	if "悠闲" in traits:
		mult *= 1.30
	if "专注" in traits:
		mult *= 1.25
	if "勤快" in traits:
		mult *= 0.70
	if "活泼" in traits:
		mult *= 0.82
	return clampf(mult, 0.60, 1.75)


static func idle_pause_scale(state: Variant) -> float:
	var traits := traits_of(state)
	var mult := 1.0
	if "慵懒" in traits:
		mult *= 1.35
	if "悠闲" in traits:
		mult *= 1.25
	if "专注" in traits:
		mult *= 1.20
	if "勤快" in traits:
		mult *= 0.75
	if "活泼" in traits:
		mult *= 0.85
	return clampf(mult, 0.65, 1.65)


static func duty_cooldown_scale(state: Variant) -> float:
	var traits := traits_of(state)
	var mult := 1.0
	if "勤快" in traits:
		mult *= 0.65
	if "规律" in traits:
		mult *= 0.85
	if "慵懒" in traits:
		mult *= 1.45
	if "随性" in traits:
		mult *= 1.15
	return clampf(mult, 0.55, 1.65)


static func social_cooldown_scale(state: Variant) -> float:
	var traits := traits_of(state)
	var mult := 1.0
	if "外向" in traits:
		mult *= 0.60
	if "活泼" in traits:
		mult *= 0.82
	if "体贴" in traits:
		mult *= 0.82
	if "内向" in traits:
		mult *= 1.75
	return clampf(mult, 0.50, 2.0)


static func roam_radius_scale(state: Variant) -> float:
	var traits := traits_of(state)
	var mult := 1.0
	if "好奇" in traits:
		mult *= 1.35
	if "活泼" in traits:
		mult *= 1.15
	if "恋家" in traits:
		mult *= 0.65
	if "慵懒" in traits:
		mult *= 0.78
	return clampf(mult, 0.55, 1.50)


static func curiosity_weight_mult(state: Variant) -> float:
	var traits := traits_of(state)
	if "好奇" in traits:
		return 2.4
	if "专注" in traits:
		return 1.3
	return 1.0


static func hungry_seek_threshold(state: Variant) -> float:
	var traits := traits_of(state)
	if "贪吃" in traits:
		return 48.0
	return 42.0


static func deposit_free_slots_threshold(state: Variant) -> int:
	var traits := traits_of(state)
	if "细心" in traits:
		return 6
	if "勤快" in traits:
		return 5
	return 4


static func share_food_recipient_fullness(state: Variant) -> float:
	var traits := traits_of(state)
	if "体贴" in traits:
		return 78.0
	if "外向" in traits:
		return 70.0
	return 65.0


static func share_food_cooldown_scale(state: Variant) -> float:
	var traits := traits_of(state)
	if "体贴" in traits:
		return 0.65
	if "内向" in traits:
		return 1.35
	return 1.0


static func bedtime_energy_threshold(state: Variant) -> float:
	var traits := traits_of(state)
	if "规律" in traits:
		return 96.0
	if "随性" in traits:
		return 74.0
	return 86.0


static func focus_duration_scale(state: Variant) -> float:
	var traits := traits_of(state)
	var mult := 1.0
	if "专注" in traits:
		mult *= 1.40
	if "细心" in traits:
		mult *= 1.20
	if "随性" in traits:
		mult *= 0.85
	return clampf(mult, 0.75, 1.65)


static func prefers_home_stay(state: Variant) -> bool:
	var traits := traits_of(state)
	return ("恋家" in traits) or ("内向" in traits)


static func prefers_duo_play(state: Variant) -> bool:
	var traits := traits_of(state)
	return ("爱玩" in traits) or ("活泼" in traits) or ("外向" in traits)


static func resolve_temperament(villagers: Variant, cid: String) -> String:
	var clean_id := cid.strip_edges().to_lower()
	var state: Variant = settings(villagers, clean_id)
	var traits := traits_of(state)
	if "活泼" in traits or "外向" in traits or "爱玩" in traits:
		return "lively"
	if "好奇" in traits or "专注" in traits or "细心" in traits:
		return "thinker"
	if "内向" in traits or "悠闲" in traits or "慵懒" in traits or "恋家" in traits:
		return "dreamy"
	if "勤快" in traits or "规律" in traits:
		return "cool"
	var preset := String(villagers.get("partner_preset")) if villagers != null else ""
	if clean_id == "clover":
		return "dreamy"
	if clean_id == "starter_uchi":
		if preset in ["scholar", "whale_maid"] or preset.find("whale") >= 0:
			return "thinker"
		if preset in ["starcat", "star_orchid"] or preset.find("marina") >= 0:
			return "lively"
		# dragon, night_wolf, silver_rose and default
		return "cool"
	var h := absi(clean_id.hash()) % ARCHETYPES.size()
	return ARCHETYPES[h]


static func favors_pastime(temperament: String, kind: String) -> bool:
	match temperament:
		"lively":
			return kind in ["partner_visit", "music", "guest_chat", "jukebox", "instrument"]
		"dreamy":
			return kind in ["tree", "flower", "bench", "floor_sit", "window_peek"]
		"thinker":
			return kind in ["bug_watch", "fish_watch", "bulletin", "bookshelf_browse", "easel", "critter"]
		"cool":
			return kind in ["campfire", "workbench", "mirror", "hearth"]
	return false


static func pick_sleep_dream_wish(temperament: String, is_raining: bool, has_rod: bool, roll_idx: int) -> String:
	var pool: Array[String] = ["wish:soup", "wish:star", "wish:flower", "wish:fish"]
	if is_raining:
		pool = ["wish:soup", "wish:fire", "wish:lamp", "wish:seat"]
	elif temperament == "lively":
		pool = ["wish:soup", "wish:fish", "wish:star", "wish:fire"]
	elif temperament == "thinker":
		pool = ["wish:star", "wish:lamp", "wish:flower", "wish:fish"]
	elif temperament == "cool":
		pool = ["wish:fire", "wish:star", "wish:soup", "wish:seat"]
	elif has_rod:
		pool = ["wish:fish", "wish:soup", "wish:star", "wish:flower"]
	return pool[posmod(roll_idx, pool.size())]


static func pick_signature_idle_quirk(temperament: String, is_chilly_or_wet: bool, rng_roll: float) -> Dictionary:
	if is_chilly_or_wet and rng_roll < 0.22:
		return {"action": "stretch_yawn", "emote": ""}
	match temperament:
		"thinker":
			if rng_roll < 0.52:
				return {"action": "sky_gaze_wish", "emote": ""}
			return {"action": "hum_sway", "emote": "music"}
		"lively":
			if rng_roll < 0.45:
				return {"action": "hum_sway", "emote": "music"}
			return {"action": "stretch_yawn", "emote": ""}
		"cool":
			if rng_roll < 0.38:
				return {"action": "sky_gaze_wish", "emote": ""}
			return {"action": "stretch_yawn", "emote": ""}
		_:
			if rng_roll < 0.48:
				return {"action": "hum_sway", "emote": "music"}
			return {"action": "stretch_yawn", "emote": ""}


static func pick_co_focus_style(temperament: String = "dreamy") -> Dictionary:
	## Maps read-only temperament archetype onto a serene Pomodoro Co-Focus ambient style (G2).
	match temperament.strip_edges().to_lower():
		"thinker":
			return {
				"style_id": "book_desk",
				"temperament": "thinker",
				"preferred_vignettes": ["bookshelf_browse", "read", "workbench", "window_peek"],
				"preferred_furniture_tags": ["desk", "bookshelf", "seat"],
				"prop": "book",
				"action": "turn_page",
				"posture": "reading",
				"emote": "book",
				"outdoor_context": "bench",
			}
		"lively":
			return {
				"style_id": "easel_sketch",
				"temperament": "lively",
				"preferred_vignettes": ["easel", "workbench", "floor_sit", "window_peek"],
				"preferred_furniture_tags": ["easel", "workbench", "seat"],
				"prop": "paintbrush",
				"action": "sketch_paint",
				"posture": "",
				"emote": "star",
				"outdoor_context": "flower",
			}
		"cool":
			return {
				"style_id": "coffee_fireside",
				"temperament": "cool",
				"preferred_vignettes": ["hearth", "sit", "window_peek", "floor_sit"],
				"preferred_furniture_tags": ["hearth", "seat"],
				"prop": "coffee_cup",
				"action": "sip_drink",
				"posture": "",
				"emote": "coffee",
				"outdoor_context": "campfire",
			}
		_:
			return {
				"style_id": "window_tea",
				"temperament": "dreamy",
				"preferred_vignettes": ["window_peek", "sit", "floor_sit", "bookshelf_browse"],
				"preferred_furniture_tags": ["window", "seat"],
				"prop": "tea_cup",
				"action": "window_peek",
				"posture": "",
				"emote": "tea",
				"outdoor_context": "bench",
			}


static func pick_co_focus_style_for(villagers: Variant, cid: String = "clover") -> Dictionary:
	return pick_co_focus_style(resolve_temperament(villagers, cid))
