extends RefCounted
## Room-local finish overrides. Persist stable IDs, never translated labels or GPU indices.

const LABELS := {"paper": "墙纸底色", "motif": "墙纸花纹", "dado": "护墙板", "trim": "木线与踢脚线", "floor": "地板配色", "laying": "铺设方式"}
const PAPER := {
	"wall_cream": "亚麻白", "wall_butter": "奶油黄", "wall_blush": "浅樱粉",
	"wall_sage": "鼠尾草绿", "wall_sky": "晴空蓝", "wall_lavender": "淡紫藤",
}
const JOINERY := {
	"wood_oak": "暖橡木", "wood_cedar": "赤杉", "wood_dark": "深胡桃木",
	"wood_drift": "浅灰木", "wall_cream": "象牙白", "fabric_teal": "孔雀绿",
	"fabric_navy": "藏蓝", "stone_slate": "青石灰",
}
# Ordered to match the pattern dispatch in the two shaders.
const MOTIFS := {"plain": "素面", "stripe": "细条纹", "diamond": "菱格", "sprig": "枝叶", "flower": "小花"}
const LAYING := {"planks": "错缝木板", "chevron": "人字拼花", "basket": "席纹拼花", "stone": "倒角石砖", "check": "双色棋盘", "diamond": "菱形嵌花"}


static var _cached_room_themes: Array = []
static var _cached_floor_choices: Dictionary = {}


static func _room_themes() -> Array:
	if _cached_room_themes.is_empty():
		var rsb: Variant = load("res://scripts/room_shell_builder.gd")
		if rsb != null:
			_cached_room_themes = rsb.ROOM_THEMES
	return _cached_room_themes


static func choices(field: String) -> Dictionary:
	match field:
		"paper": return PAPER
		"motif": return MOTIFS
		"dado", "trim": return JOINERY
		"laying": return LAYING
		"floor":
			if _cached_floor_choices.is_empty():
				var floors := {}
				for th in _room_themes():
					floors[th.id] = th.label
				floors.make_read_only()
				_cached_floor_choices = floors
			return _cached_floor_choices
	return {}


static func generate(seed_value: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var r_themes2: Array = _room_themes()
	var th: Dictionary = r_themes2[rng.randi_range(0, r_themes2.size() - 1)]
	var papers := ["wall_cream", "wall_butter", "wall_blush"] if th.floor_a in ["wood_cedar", "wood_oak"] else ["wall_sage", "wall_sky", "wall_lavender"]
	var patterns := ["check", "stone", "diamond"] if th.floor_pattern == 3 else ["basket", "chevron", "planks"]
	return {
		"seed": seed_value, "paper": papers[rng.randi_range(0, papers.size() - 1)],
		"motif": MOTIFS.keys()[rng.randi_range(1, MOTIFS.size() - 1)],
		"dado": th.dado if JOINERY.has(th.dado) else "wood_drift",
		"trim": th.trim if JOINERY.has(th.trim) else "wood_dark",
		"floor": th.id, "laying": patterns[rng.randi_range(0, patterns.size() - 1)],
	}


static func valid_seed(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(value) and absf(value) <= 2147483647 and int(value) == value


static func read(spec: Dictionary) -> Dictionary:
	var raw = spec.get("finishes", {})
	var result := {}
	if raw is Dictionary:
		if valid_seed(raw.get("seed")):
			result = generate(int(raw.seed))
		for field in LABELS:
			if raw.get(field) is String:
				if choices(field).has(raw[field]):
					result[field] = raw[field]
				elif raw[field] == "":
					result.erase("seed")
					result.erase(field)
	return result


static func patch(spec: Dictionary, edits: Dictionary) -> Dictionary:
	var next := read(spec)
	if edits.has("seed"):
		var s = edits.seed
		if not valid_seed(s):
			return {"ok": false, "reason": "invalid_seed"}
		next = generate(int(s))
	elif edits.is_empty():
		next.clear()
	for key in edits:
		if key == "seed":
			continue
		if not LABELS.has(key) or not edits[key] is String or (edits[key] != "" and not choices(key).has(edits[key])):
			return {"ok": false, "reason": "invalid_finish", "field": key}
		if edits[key] == "":
			next.erase("seed")
			next.erase(key)
		else:
			next[key] = edits[key]
	var updated := spec.duplicate(true)
	if next.is_empty():
		updated.erase("finishes")
	else:
		updated["finishes"] = next
	return {"ok": true, "spec": updated, "finishes": next}
