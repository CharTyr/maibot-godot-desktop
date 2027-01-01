extends SceneTree

const Baker = preload("res://scripts/isle/world/isle_item_thumb_baker.gd")
const Forge = preload("res://scripts/isle/world/isle_critter_sprite_forge.gd")
var failures := 0


func _check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", label)


func _initialize() -> void:
	var db := IsleContentDB.new()
	_check(db.load_all(), "item database")
	var b := Baker.new()
	b.setup(db, null)
	var img := Image.create_empty(32, 32, false, Image.FORMAT_RGBA8)
	img.fill(Color("#532622"))
	var held: Texture2D
	var released: WeakRef
	for i in 1000:
		b._store_baked_tile("tile%d" % i, img)
		if i == 0:
			held = b.get_thumb("tile0")
		elif i == 1:
			released = weakref(b.get_thumb("tile1"))
		elif i == 319:
			_check(b.get_thumb("tile0") == held, "cache hit")
		elif i == 320:
			_check(b.textures.has("tile0") and not b.textures.has("tile1"), "hits protect visible items")
		if i in [319, 320, 999]:
			print("tiles=", i + 1, " cache=", b.textures.size(), " disk=", b._disk_tiles.size())
			_check(b.textures.size() == 320 and b._disk_tiles.is_empty(), "bounded RAM-only cache")
	_check(released.get_ref() == null, "eviction drops last reference")
	_check(b.cache_stats().external_only == 1 and b.cache_stats().volatile_tiles == b.MAX_VOLATILE_TILES, "separate external and CPU counts")
	_check(b.get_thumb("tile0") == held, "retained external texture reused")
	var dropped: WeakRef = weakref(b.get_thumb("tile999"))
	b.trim_scene_textures()
	_check(b.textures.is_empty() and dropped.get_ref() == null, "scene change releases unused textures")
	_check(b.get_thumb("tile0") == held, "scene change reuses a displayed icon")
	_check(b.get_thumb("tile999") != null, "scene change restores source tiles without baking")
	held = null
	var misses := 0
	for lap in 4:
		for i in range(679, 1000):
			if b.get_thumb("tile%d" % i) == null:
				misses += 1
	_check(misses == 0 and b.textures.size() == 320, "321-item working set without rebaking")
	var before := Forge._tex_cache.size()
	for i in 330:
		b.queue_bake_item("hat_test", str(i))
	_check(b.textures.size() == 320 and Forge._tex_cache.size() == before, "2D queue has one bounded owner")
	_check(b.get_thumb("fish_koi") != null and b.get_thumb("tool_rod") != null and b.textures.size() == 320, "2D and headless tool hits")
	_check(b.trim_for_low_memory() == 320 and b.textures.is_empty() and b.get_thumb("tile999") == null, "trim releases CPU and GPU cache")
	b._use_starter_atlas = true
	var ids := preload("res://tools/bake_item_thumbs.gd").starter_ids(db)
	for id in ids:
		b.queue_bake_item(id)
		var tex := b.get_thumb(id)
		_check(tex is AtlasTexture and tex.get_size() == Vector2(32, 32), "starter tile " + id)
	_check(b._starter_index.keys() == ids and b._bake_queue.is_empty(), "starter items bypass 3D queue")
	_check(b._starter_tile("tool_rod|red") == null and b._starter_tile("ugc_foo") == null, "dynamic variants stay dynamic")
	_check(b.trim_for_low_memory() == ids.size() and b._starter_atlas == null, "release atlas after trim")
	_check(b._batch_limit == 1, "one cold tile")
	b._record_batch_cost(1, 300, 16700, 400, 300)
	_check(b._batch_limit == 2, "cheap work permits a larger batch")
	b._record_batch_cost(2, 100, 16700, 12000, 100)
	_check(b._batch_limit == 1 and b.cache_stats().peak_readback_us == 12000, "slow readback shrinks batch")
	b.queue_bake_item("tool_golden_rod", "mint")
	b.queue_bake_item("tool_golden_axe", "sky")
	var batch := b._pop_micro_batch()
	b.queue_bake_item("tool_golden_rod", "mint")
	_check(batch.size() == 1 and b._bake_queue.size() == 1, "deduplicate in-flight tiles")
	b.trim_for_low_memory()
	_check(b._queued_keys.is_empty() and b._bake_queue.is_empty(), "trim cancels both pending and in-flight requests")
	b.free()
	print("ISLE_THUMB_CACHE_CHECK failures=", failures, " misses=", misses)
	quit(1 if failures else 0)
