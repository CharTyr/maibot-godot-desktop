extends RefCounted
## Scores feasible activities. The journal and profile are inputs, never inferred traits.
const Gathering = preload("res://scripts/isle/agents/isle_resource_gathering.gd")
const House = preload("res://scripts/isle/agents/isle_housekeeping.gd")
const Rng = preload("res://scripts/isle/core/isle_rng.gd")
const WORDS := {
	"chop_tree": ["取木", "伐木", "手作"], "hit_rock": ["采矿", "敲矿"],
	"fish": ["钓鱼", "垂钓"], "read": ["读书", "阅读", "看书"], "sit": ["安静", "宅家", "品茶"],
	"shop": ["逛店", "逛街", "购物"], "cook": ["做饭", "烹饪", "料理", "下厨"],
	"plant": ["种菜", "园艺", "种植"], "harvest": ["果树", "摘果"],
	"view": ["风景", "看海", "看湖", "看星"], "stroll": ["散步", "漫步", "赏花"], "gather": ["采集", "捡贝壳"],
}
# Quiet time runs only in the active world. A player interruption cancels
# travel, but doesn't immediately replace it with another outing.
var quiet := 300.0
var last_choice := ""
var last_attempt := {}
var rng: RandomNumberGenerator


static var _neg_regex_cache: Dictionary = {} # kind -> RegEx
static var _pos_regex_cache: Dictionary = {} # kind -> RegEx


static func _compile_kind_regex(kind: String, is_neg: bool) -> RegEx:
	var cache: Dictionary = _neg_regex_cache if is_neg else _pos_regex_cache
	if cache.has(kind):
		return cache[kind] as RegEx
	var words: Array = WORDS.get(kind, [])
	if words.is_empty():
		return null
	var alt := "|".join(words)
	var pat := "(?:不[太怎么很算]*喜欢|不[太怎么很算]*爱|不[太怎么很算]*想|讨厌|反感|很少|不再)(?:%s)" % alt if is_neg \
		else "(?<![不没梦幻理猜回可])(?:喜欢|爱好|热衷于?|偏爱|享受|爱|想)(?:%s)" % alt
	var rx := RegEx.new()
	rx.compile(pat)
	cache[kind] = rx
	return rx


static func preference(text: String, kind: String) -> int:
	if text.is_empty() or not WORDS.has(kind):
		return 0
	# Pass 1: check ALL negations across ALL synonyms for this kind first (adverbial-tolerant).
	var neg_rx := _compile_kind_regex(kind, true)
	if neg_rx != null and neg_rx.search(text) != null:
		return -45
	# Pass 2: only after zero negations, check positive preferences (excluding compound nouns like 梦想看海).
	var pos_rx := _compile_kind_regex(kind, false)
	if pos_rx != null and pos_rx.search(text) != null:
		return 23
	return 0


func remember(k: Node, kind: String) -> void:
	last_choice = kind
	last_attempt[kind] = k.clock.get_effective_utc_sec()
	quiet = rng.randf_range(35.0, 55.0) * 60.0


func seed_for_today(k: Node) -> void:
	rng = Rng.stream(k.session.world_seed, "hero_routine", k.clock.get_effective_utc_sec(), str(k.villagers.life.serial))


func options(k: Node, targets: Array) -> Array:
	var life = k.villagers.life
	var now: int = k.clock.get_effective_utc_sec()
	seed_for_today(k)
	var hour: int = k.clock.get_datetime().hour
	var evening := hour >= 18 or hour < 7
	var rain: bool = k.is_currently_raining()
	var food := House.food_count(k)
	var pressure := clampf(1.0 - float(House.funds(k)) / House.CASH_BUFFER, 0.0, 1.0)
	var work := 28.0 * pressure - (12.0 if life.energy < 45 else 0.0)
	var shelter := (18 if rain else 0) + (12 if evening else 0)
	var home: bool = k.onboarding.player_tent_cell.x >= 0
	var choices := []
	var sort_plan := House.sorting_plan(k)
	if not sort_plan.is_empty():
		choices.append({"kind": "tidy", "value": 150 if k.pockets.count_free_slots() <= 3 else 78, "home": not sort_plan.store.is_empty()})
	var garden := House.plot(k)
	if not garden.is_empty():
		choices.append({"kind": "plant", "value": 72 if garden.seed.slot >= 0 else 56, "plot": garden})
	var by_task := {}
	for target in targets:
		var kind: String = target.task
		if kind == "hit_rock" and target.remaining < 8:
			continue
		if not by_task.has(kind):
			by_task[kind] = []
		by_task[kind].append(target)
	for kind in by_task:
		if kind in Gathering.TASKS:
			if food > 0 and life.energy >= 45 and Gathering.local_need(k, kind):
				choices.append({"kind": kind, "value": 66 if k.home.renovation.is_preparing() else 51, "targets": by_task[kind]})
			continue
		var base: float = {"water": 80, "harvest_crop": 100, "harvest": 24, "gather": 18}[kind]
		if kind in ["harvest", "harvest_crop"]:
			base += work + (55 if food == 0 else 0)
			if life.fullness <= 36:
				base += 90
		elif kind == "gather":
			base += work * 0.6
		choices.append({"kind": kind, "value": base, "targets": by_task[kind]})
	if k.pockets.count_free_slots() > 0 and not k.seasonal_events.is_derby_running_for("fish"):
		choices.append({"kind": "fish", "value": 32 + work + (7 if rain else 0)})
	if home:
		var seat := {}
		var seat_room := "main"
		var shelf := {}
		var shelf_room := "main"
		var stove := {}
		var stove_room := "main"
		var scan_rooms: Array[String] = ["main"]
		for rid_v in k.home.get_unlocked_rooms():
			var rid_s := String(rid_v)
			if rid_s != "main" and not scan_rooms.has(rid_s):
				scan_rooms.append(rid_s)
		for rid in scan_rooms:
			var r_dict: Dictionary = k.home.rooms.get(rid, {}) as Dictionary
			var r_items: Array = r_dict.get("items", []) as Array
			for item_v in r_items:
				var item: Dictionary = item_v as Dictionary
				var iid := String(item.get("id", ""))
				if k.db.item_has_tag(iid, "seat") and (seat.is_empty() or rid == "main"):
					seat = item
					seat_room = rid
				if iid == "furn_bookshelf" and (shelf.is_empty() or rid == "main"):
					shelf = item
					shelf_room = rid
				if k.db.item_has_tag(iid, "cooking") and (stove.is_empty() or rid == "main"):
					stove = item
					stove_room = rid
		if not stove.is_empty():
			var recipe := House.recipe(k)
			if not recipe.is_empty():
				choices.append({"kind": "cook", "value": 86 + shelter, "uid": stove.uid, "room": stove_room, "recipe": recipe})
		if not seat.is_empty():
			choices.append({"kind": "sit", "value": 30 + shelter + (10 if life.energy < 55 else 0), "uid": seat.uid, "room": seat_room})
		if not shelf.is_empty() or not seat.is_empty():
			var use_shelf := not shelf.is_empty()
			choices.append({"kind": "read", "value": 37 + shelter, "uid": shelf.uid if use_shelf else seat.uid, "room": shelf_room if use_shelf else seat_room})
	var shop := 46 + (8 if rain else 0)
	if hour >= 8 and hour < 20 and not bool(k.villagers.get("cabin_pending")):
		choices.append({"kind": "shop", "value": shop})
	choices.append({"kind": "view", "value": 45 + (10 if evening else 0) - (22 if rain else 0)})
	choices.append({"kind": "stroll", "value": 34 - (16 if rain else 0)})
	var last := last_attempt.duplicate()
	for fact in k.villagers.life.recent("clover", 48):
		var fk := String(fact.kind)
		if fk == "cooking":
			fk = "cook"
		elif fk == "pickup":
			last["harvest"] = maxi(last.get("harvest", 0), fact.time)
		last[fk] = maxi(last.get(fk, 0), fact.time)
	var profile: String = k.villagers.document("clover").text
	var result := []
	for option in choices:
		var kind: String = option.kind
		if kind == "shop" and last.has(kind) and now - last[kind] < 86400:
			continue
		if (kind == "plant" or kind in Gathering.TASKS) and last.has(kind) and now - last[kind] < 86400:
			continue
		if kind in ["fish", "gather"] and last.has(kind) and now - last[kind] < (14400 if pressure == 0.0 else 7200):
			continue
		if kind in ["sit", "read"] and last.has(kind) and now - last[kind] < 9000:
			continue
		if kind == "harvest" and food >= 2 and pressure < 0.6:
			continue
		var penalty := 35 if kind == last_choice else 0
		option.score = float(option.value) + preference(profile, kind) - penalty + rng.randf_range(-9, 9)
		if option.score >= 25:
			result.append(option)
	choices = result
	choices.sort_custom(func(a, b): return a.score > b.score)
	return choices
