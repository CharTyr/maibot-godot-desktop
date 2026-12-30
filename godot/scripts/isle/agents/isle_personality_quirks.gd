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
		"元气", "活泼", "开朗", "热闹", "热情", "冒险", "运动", "阳光", "欢快", "蹦跳",
		"爱笑", "话痨", "偶像", "跳舞", "energetic", "lively", "outgoing", "cheerful", "playful",
	],
	"dreamy": [
		"温柔", "悠闲", "慢热", "发呆", "害羞", "腼腆", "柔软", "治愈", "嗜睡", "爱睡",
		"喝茶", "品茶", "甜点", "赏花", "看花", "云朵", "做梦", "猫咪", "宅家", "安静",
		"cozy", "gentle", "shy", "dreamy", "soft",
	],
	"thinker": [
		"读书", "思考", "沉思", "研究", "好奇", "观察", "学者", "文艺", "写诗", "画画", "音乐",
		"哲学", "理性", "独立", "灵感", "笔记", "think", "book", "curious", "artist", "scholar",
	],
	"cool": [
		"可靠", "自信", "酷飒", "帅酷", "干练", "稳重", "守护", "直率", "潇洒", "敏锐", "傲娇",
		"店长", "领航", "cool", "confident", "calm", "reliable", "sharp",
	],
}


static func _extract_personality_section(raw_text: String) -> String:
	var marker := "## 性格与喜好"
	var idx := raw_text.find(marker)
	if idx >= 0:
		var rest := raw_text.substr(idx + marker.length())
		var next_h := rest.find("\n## ")
		if next_h >= 0:
			rest = rest.substr(0, next_h)
		return rest.strip_edges().to_lower()
	# If other section headings exist without "## 性格与喜好", do not scrape transient status/relation sections.
	if raw_text.find("## ") >= 0:
		return ""
	return raw_text.strip_edges().to_lower()


static func _has_positive_keyword(body: String, kw: String) -> bool:
	var pos := body.find(kw)
	while pos >= 0:
		var lookback_start := maxi(0, pos - 4)
		var ctx := body.substr(lookback_start, pos - lookback_start)
		var negated := ("不" in ctx) or ("没" in ctx) or ("非" in ctx) or ("讨厌" in ctx) or ("not " in ctx) or ("no " in ctx)
		if not negated:
			return true
		pos = body.find(kw, pos + kw.length())
	return false


static func resolve_temperament(villagers: Variant, cid: String) -> String:
	var clean_id := cid.strip_edges().to_lower()
	var raw_text := ""
	var preset := ""
	if villagers != null:
		var rs_q: Variant = villagers.get("_residents_store")
		var is_res_q: bool = clean_id in ["clover", "starter_uchi"] or (rs_q != null and rs_q.has_method("has_resident") and bool(rs_q.call("has_resident", clean_id)))
		if villagers.has_method("document") and is_res_q:
			var doc_v: Variant = villagers.call("document", clean_id)
			if doc_v is Dictionary:
				raw_text = String((doc_v as Dictionary).get("text", ""))
		if rs_q != null and rs_q.has_method("get_resident"):
			var st_q: Variant = rs_q.call("get_resident", clean_id)
			if st_q != null and String(st_q.get("role")) == "resident":
				preset = String(st_q.get("preset")).strip_edges().to_lower()
		if preset.is_empty():
			var p_v: Variant = villagers.get("partner_preset")
			if p_v is String:
				preset = String(p_v).strip_edges().to_lower()

	# Scope strictly to "## 性格与喜好" so "## 近况" / "## 关系与打算" never pollute temperament.
	var body := _extract_personality_section(raw_text)
	if not body.is_empty():
		var best_arch := ""
		var best_score := 0
		for arch in ARCHETYPES:
			var sc := 0
			for kw_v in KEYWORDS[arch]:
				var kw := String(kw_v)
				if _has_positive_keyword(body, kw):
					sc += 2 if kw.length() >= 2 else 1
			if sc > best_score:
				best_score = sc
				best_arch = arch
		if best_score > 0 and not best_arch.is_empty():
			return best_arch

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
