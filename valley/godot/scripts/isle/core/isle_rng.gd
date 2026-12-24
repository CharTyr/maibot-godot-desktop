extends RefCounted
class_name IsleRng
## Deterministic domain-scoped random streams for MaiValley ACNH baseline.
## Never uses global randi()/randf(); every stream derives cleanly via SHA-256.


static func hash_seed(world_seed: int, domain: String, day_key: int = 0, extra: String = "") -> int:
	var raw := "mai_valley_isle_rng_v1|%d|%s|%d|%s" % [world_seed, domain, day_key, extra]
	var hex_s: String = raw.sha256_text().left(15)
	var val: int = hex_s.hex_to_int()
	if val <= 0:
		val = 1
	return val


static func stream(world_seed: int, domain: String, day_key: int = 0, extra: String = "") -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash_seed(world_seed, domain, day_key, extra)
	return rng


class StreamHandle extends RefCounted:
	var _rng: RandomNumberGenerator
	func _init(p_rng: RandomNumberGenerator) -> void:
		_rng = p_rng
	func randi_range(a: int, b: int) -> int:
		return _rng.randi_range(a, b)
	func randf() -> float:
		return _rng.randf()
	func randf_range(a: float, b: float) -> float:
		return _rng.randf_range(a, b)
	func shuffle(arr: Array) -> void:
		var n := arr.size()
		for i in range(n - 1, 0, -1):
			var j := _rng.randi_range(0, i)
			var tmp: Variant = arr[i]
			arr[i] = arr[j]
			arr[j] = tmp


static func for_stream(world_seed: int, domain: String, day_key: int = 0, extra: String = "") -> StreamHandle:
	return StreamHandle.new(stream(world_seed, domain, day_key, extra))


static func pick_weighted(rng: RandomNumberGenerator, entries: Array, weight_key: String = "weight") -> Variant:
	if entries.is_empty():
		return null
	var total: float = 0.0
	for e in entries:
		var w: float = float((e as Dictionary).get(weight_key, 1.0)) if (e is Dictionary) else 1.0
		if w > 0.0:
			total += w
	if total <= 0.0:
		return entries[0]
	var roll: float = rng.randf() * total
	var acc: float = 0.0
	var last_positive: Variant = null
	for e in entries:
		var w: float = float((e as Dictionary).get(weight_key, 1.0)) if (e is Dictionary) else 1.0
		if w <= 0.0:
			continue
		last_positive = e
		acc += w
		if roll <= acc:
			return e
	return last_positive if last_positive != null else entries[0]


static func shuffle_deterministic(rng: RandomNumberGenerator, arr: Array) -> Array:
	var out: Array = arr.duplicate()
	var n: int = out.size()
	for i in range(n - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp: Variant = out[i]
		out[i] = out[j]
		out[j] = tmp
	return out
