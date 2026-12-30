extends RefCounted
class_name IslePersonalityQuirks
## Local behavior uses the player's explicit choices. Prose stays for roleplay.

const ARCHETYPES: Array[String] = ["lively", "dreamy", "thinker", "cool"]
const INTERESTS := {
	"钓鱼": ["fish", "fish_bank"], "捕虫": ["stroll", "water_garden"],
	"潜水": ["fish_bank", "view"], "园艺": ["water", "water_garden", "plant"],
	"种植": ["plant", "harvest_crop", "water_garden"], "采集": ["harvest", "gather", "hit_rock"],
	"烹饪": ["cook"], "木工": ["workbench", "diy_tinker", "chop_tree"],
	"建造": ["workbench", "diy_tinker", "hit_rock"], "绘画": ["easel", "window_peek"],
	"阅读": ["read", "bookshelf_browse", "bulletin_read"], "音乐": ["music", "jukebox", "instrument", "music_listen", "hum_tune"],
	"游戏": ["guest_chat", "partner_visit"], "穿搭": ["mirror", "wardrobe", "shop"],
	"装修": ["workbench", "diy_tinker", "tidy"], "购物": ["shop"],
	"摄影": ["view", "window_peek", "gaze_sky"], "散步": ["stroll", "stroll_plaza"],
	"观景": ["view", "window_peek", "fish_bank", "gaze_sky"], "美食": ["cook", "sip_tea"],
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
			return kind in ["partner_visit", "music", "guest_chat", "rug_roll", "jukebox", "instrument"]
		"dreamy":
			return kind in ["tree", "flower", "bench", "floor_sit", "window_peek"]
		"thinker":
			return kind in ["bug_watch", "fish_watch", "bulletin", "bookshelf_browse", "easel", "critter"]
		"cool":
			return kind in ["campfire", "workbench", "mirror", "hearth"]
	return false


static func fourth_wall_reaction_for(temperament: String, rng_roll: float = 0.35) -> Dictionary:
	match temperament:
		"dreamy":
			if rng_roll < 0.68:
				return {"action": "camera_shy_blush", "emote": "heart"}
			return {"action": "fourth_wall_wave", "emote": "happy"}
		"thinker":
			if rng_roll < 0.58:
				return {"action": "chin_think_eureka", "emote": "lamp"}
			return {"action": "fourth_wall_wave", "emote": "sparkle"}
		"cool":
			if rng_roll < 0.55:
				return {"action": "fourth_wall_wave", "emote": "music"}
			return {"action": "chin_think_eureka", "emote": "sparkle"}
		_:
			return {"action": "fourth_wall_wave", "emote": "happy"}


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
		return {"action": "cute_sneeze_hiccup", "emote": "sweat"}
	match temperament:
		"thinker":
			if rng_roll < 0.52:
				return {"action": "chin_think_eureka", "emote": "lamp"}
			return {"action": "hum_sway", "emote": "music"}
		"lively":
			if rng_roll < 0.45:
				return {"action": "sync_happy_dance", "emote": "music"}
			return {"action": "hum_sway", "emote": "happy"}
		"cool":
			if rng_roll < 0.38:
				return {"action": "chin_think_eureka", "emote": "sparkle"}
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
