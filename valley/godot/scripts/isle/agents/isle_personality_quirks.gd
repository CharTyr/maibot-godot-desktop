extends RefCounted
class_name IslePersonalityQuirks
## Read-Only Tomodachi-Life ("人森") Temperament & Quirk Derivation from Resident Markdown Profiles.
##
## STRICT INVARIANT:
##   - Reads `villagers.document(cid).text` as read-only input ONLY.
##   - NEVER mutates or writes to `villagers.documents`.
##   - Maps player-authored OC descriptions (or deterministic resident defaults when empty)
##     onto 4 Nintendo life-sim temperament archetypes:
##       * "lively"  (元气开朗型: bouncy dances, double-hand screen waves, rug rolling)
##       * "dreamy"  (温柔悠闲型: camera-shy cheek blush, floor sitting, rug rolling, rich sleep dreams)
##       * "thinker" (文艺沉思型: chin-thinking -> Eureka hop, window gazing, books & instruments)
##       * "cool"    (酷飒可靠型: confident screen wave, RPS challenges, humming & porch tea)

const ARCHETYPES: Array[String] = ["lively", "dreamy", "thinker", "cool"]

const KEYWORDS: Dictionary = {
	"lively": [
		"元气", "活泼", "开朗", "热闹", "热情", "冒险", "运动", "阳光", "欢快", "蹦", "跳",
		"爱笑", "话痨", "偶像", "跳舞", "energetic", "lively", "outgoing", "cheerful", "playful",
	],
	"dreamy": [
		"温柔", "悠闲", "慢热", "发呆", "害羞", "缅甸", "腼腆", "柔软", "治愈", "嗜睡", "爱睡",
		"茶", "甜点", "花", "云", "梦", "猫", "宅", "安静", "cozy", "gentle", "shy", "dreamy", "soft",
	],
	"thinker": [
		"读书", "思考", "沉思", "研究", "好奇", "观察", "学者", "文艺", "诗", "画", "音乐",
		"哲学", "理性", "独立", "灵感", "笔记", "think", "book", "curious", "artist", "scholar",
	],
	"cool": [
		"可靠", "自信", "酷", "飒", "干练", "稳重", "守护", "直率", "潇洒", "敏锐", "傲娇",
		"店长", "领航", "cool", "confident", "calm", "reliable", "sharp",
	],
}


static func resolve_temperament(villagers: Variant, cid: String) -> String:
	var clean_id := cid.strip_edges().to_lower()
	var raw_text := ""
	var preset := ""
	if villagers != null:
		if villagers.has_method("document") and clean_id in ["clover", "starter_uchi"]:
			var doc_v: Variant = villagers.call("document", clean_id)
			if doc_v is Dictionary:
				raw_text = String((doc_v as Dictionary).get("text", ""))
		var p_v: Variant = villagers.get("partner_preset")
		if p_v is String:
			preset = String(p_v).strip_edges().to_lower()

	# Strip stock empty headings so blank templates fall back cleanly to natural character defaults.
	var body := raw_text.replace("## 性格与喜好", "").replace("## 近况", "").replace("## 关系与打算", "").strip_edges().to_lower()
	if not body.is_empty():
		var best_arch := ""
		var best_score := 0
		for arch in ARCHETYPES:
			var sc := 0
			for kw_v in KEYWORDS[arch]:
				var kw := String(kw_v)
				if body.find(kw) >= 0:
					sc += 2 if kw.length() >= 2 else 1
			if sc > best_score:
				best_score = sc
				best_arch = arch
		if best_score > 0 and not best_arch.is_empty():
			return best_arch

	if clean_id == "clover":
		return "dreamy"
	if clean_id == "starter_uchi":
		if preset.find("whale") >= 0:
			return "thinker"
		if preset.find("marina") >= 0:
			return "lively"
		return "cool"
	var h := absi(clean_id.hash()) % ARCHETYPES.size()
	return ARCHETYPES[h]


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
