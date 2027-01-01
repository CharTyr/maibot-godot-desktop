extends Node
class_name IsleItemThumbBaker
## Offscreen isometric 3D micro-studio baker rendering REAL 3D models from IsleItemModelForge
## into crisp 32x32 pixel-art thumbnails with 1px #422A2D hand-drawn pixel outline (zero pure black!).
## Memory-optimized architecture:
##   - On-demand lazy baking + persistent disk tile cache (zero 2048x4480 FBO, zero boot-time 560-model load)
##   - Timed micro-batches with a 2-tile Web readback limit and idle SubViewport teardown
##   - 100% bit-identical 4x SSAA (128x128 -> 32x32) medoid downsampling & 1px #422A2D outline

const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleItemModelForgeScript = preload("res://scripts/isle/world/isle_item_model_forge.gd")
const IsleCritterSpriteForgeScript = preload("res://scripts/isle/world/isle_critter_sprite_forge.gd")
const IsleVoxelToolForgeScript = preload("res://scripts/isle/world/isle_voxel_tool_forge.gd")

signal thumbnails_ready()
signal bake_idle()

const RENDER_PX: int = 128
const TILE_PX: int = 32
const TILE_BYTES: int = TILE_PX * TILE_PX * 4
const MICRO_MAX_BATCH: int = 8
const WEB_MAX_BATCH := 2
const BAKE_BUDGET_US := 2500
const CELL_SPAN: float = 5.2
const FIT_HALF: float = 1.44
const OUTLINE_INK: Color = Color("#422A2D")
const DISK_CACHE_PATH: String = "user://isle_thumb_cache_v2.bin"
const DISK_CACHE_VER: int = 4
const DISK_FLUSH_DEBOUNCE_SEC: float = 5.0
const STUDIO_IDLE_TEARDOWN_SEC: float = 10.0
const MAX_MEM_TEXTURES: int = 320
# 2 MiB of 32×32 CPU tiles keeps a sequential 321-item view from rebaking on every pass.
const MAX_VOLATILE_TILES: int = 512

var db: IsleContentDBScript
var catalog: ValleyCatalog
var textures: Dictionary = {} # key -> Texture2D, either an ImageTexture or a region of the starter atlas
var is_ready: bool = false

var _vp: SubViewport = null
var _stage: Node3D = null
var _cam: Camera3D = null
var _cam_basis: Basis
var _baking: bool = false
var _generation := 0
var _batch_limit := 1
var _last_batch: Dictionary = {}
var _peak_build_us := 0
var _peak_draw_wait_us := 0
var _peak_readback_us := 0
var _peak_outline_us := 0
var _baked_count := 0
var _bake_queue: Array[Dictionary] = [] # FIFO queue [{id, variant}]
var _queued_keys: Dictionary = {}
var _tex_lru: Array[String] = []
var _volatile_tiles: Dictionary = {} # key -> PackedByteArray, never read back a GPU texture
var _external: Dictionary = {} # weak references to evicted textures still in use by controls
var _use_starter_atlas := OS.has_feature("web")
var _starter_index: Dictionary = {}
var _starter_atlas: Texture2D
var _notify_scheduled := false
var _disk_loaded: bool = false
var _disk_tiles: Dictionary = {} # key -> PackedByteArray (PNG bytes)
var _disk_dirty: bool = false
var _disk_flush_scheduled: bool = false
var _studio_teardown_token: int = 0
var _persist_enabled: bool = true
var _drain_scheduled: bool = false


func _exit_tree() -> void:
	_flush_disk_cache()
	_teardown_studio()


func trim_scene_textures() -> void:
	# Keep source tiles and pending work. Controls still displaying an icon retain its identity.
	for key in textures:
		_external[key] = weakref(textures[key])
	textures.clear()
	_tex_lru.clear()
	_prune_external()
	if not _baking and _bake_queue.is_empty():
		_teardown_studio()


func trim_for_low_memory() -> int:
	## Releases in-memory baked thumbnail ImageTextures and tears down the idle 3D micro-studio
	## SubViewport (e.g. when entering Desktop Pet Mode). Disk tiles remain intact and get_thumb()
	## restores or lazily re-bakes any requested icon transparently when UI reopens.
	_flush_disk_cache()
	var evicted := textures.size()
	textures.clear()
	_tex_lru.clear()
	_volatile_tiles.clear()
	_starter_atlas = null
	_generation += 1
	_bake_queue.clear()
	_queued_keys.clear()
	_teardown_studio()
	return evicted


func setup(p_db: IsleContentDBScript, p_catalog: ValleyCatalog) -> void:
	db = p_db
	catalog = p_catalog
	_cam_basis = studio_basis()
	var u_args := OS.get_cmdline_user_args()
	_persist_enabled = (DisplayServer.get_name() != "headless") and not OS.has_feature("web") and not ("--volatile-world" in u_args)


func mark_ready_lazy() -> void:
	is_ready = true
	_schedule_drain()


func _ensure_disk_cache_loaded() -> void:
	if _disk_loaded:
		return
	_disk_loaded = true
	if not _persist_enabled or not FileAccess.file_exists(DISK_CACHE_PATH):
		return
	var f := FileAccess.open(DISK_CACHE_PATH, FileAccess.READ)
	if f == null:
		return
	var payload: Variant = f.get_var(false)
	if payload is Dictionary:
		var pd := payload as Dictionary
		var ver := int(pd.get("ver", 0))
		if (ver == DISK_CACHE_VER or ver == 3) and pd.get("tiles") is Dictionary:
			_disk_tiles = (pd["tiles"] as Dictionary).duplicate()


func _schedule_disk_flush() -> void:
	if not _disk_dirty or not _persist_enabled or _disk_flush_scheduled or not is_inside_tree():
		return
	_disk_flush_scheduled = true
	var tree := get_tree()
	if tree == null:
		_disk_flush_scheduled = false
		return
	tree.create_timer(DISK_FLUSH_DEBOUNCE_SEC).timeout.connect(func() -> void:
		_disk_flush_scheduled = false
		_flush_disk_cache()
	, CONNECT_ONE_SHOT)


func _schedule_studio_idle_teardown() -> void:
	if _vp == null or not is_inside_tree():
		return
	_studio_teardown_token += 1
	var tok := _studio_teardown_token
	var tree := get_tree()
	if tree == null:
		return
	tree.create_timer(STUDIO_IDLE_TEARDOWN_SEC).timeout.connect(func() -> void:
		if tok == _studio_teardown_token and not _baking and _bake_queue.is_empty():
			_teardown_studio()
	, CONNECT_ONE_SHOT)


func _flush_disk_cache() -> void:
	if not _disk_dirty or not _persist_enabled:
		_disk_dirty = false
		return
	_disk_dirty = false
	var f := FileAccess.open(DISK_CACHE_PATH, FileAccess.WRITE)
	if f == null:
		return
	f.store_var({"ver": DISK_CACHE_VER, "tiles": _disk_tiles}, false)


func _touch_texture(key: String) -> void:
	if _tex_lru.is_empty() or _tex_lru.back() != key:
		_tex_lru.erase(key)
		_tex_lru.append(key)


func _get_mem_texture(key: String) -> Texture2D:
	if textures.has(key):
		_touch_texture(key)
		return textures[key]
	if _external.has(key):
		var held := (_external[key] as WeakRef).get_ref() as Texture2D
		_external.erase(key)
		if held != null:
			_put_mem_texture(key, held)
			return held
	return null


func _prune_external() -> void:
	for key in _external.keys():
		if (_external[key] as WeakRef).get_ref() == null:
			_external.erase(key)


func cache_stats() -> Dictionary:
	_prune_external()
	return {"textures": textures.size(), "external_only": _external.size(),
		"volatile_tiles": _volatile_tiles.size(), "disk_tiles": _disk_tiles.size(),
		"baked": _baked_count, "queued": _bake_queue.size(), "batch_limit": _batch_limit,
		"peak_build_us": _peak_build_us, "peak_draw_wait_us": _peak_draw_wait_us,
		"last_batch": _last_batch.duplicate(), "peak_readback_us": _peak_readback_us, "peak_outline_us": _peak_outline_us}


func _put_mem_texture(key: String, tex: Texture2D) -> void:
	textures[key] = tex
	_external.erase(key)
	_touch_texture(key)
	while _tex_lru.size() > MAX_MEM_TEXTURES:
		var old_k: String = _tex_lru.pop_front()
		var ref: WeakRef = weakref(textures[old_k])
		textures.erase(old_k)
		if ref.get_ref() != null:
			_external[old_k] = ref
			if _external.size() % 32 == 0:
				_prune_external()


func _build_sprite(item_id: String, variant: String, key: String) -> ImageTexture:
	# The baker owns UI-only variants. The world sprite cache would keep them alive after eviction.
	var tex := IsleCritterSpriteForgeScript.build_critter_texture(item_id, db, variant, {}, 0, false)
	_put_mem_texture(key, tex)
	return tex


func _starter_tile(key: String) -> AtlasTexture:
	if not _use_starter_atlas or "|" in key:
		return null
	if _starter_index.is_empty():
		var ids: Array = JSON.parse_string(FileAccess.get_file_as_string("res://assets/ui/item_thumbs.json"))
		for i in ids.size():
			_starter_index[ids[i]] = i
	if not _starter_index.has(key):
		return null
	if _starter_atlas == null:
		_starter_atlas = load("res://assets/ui/item_thumbs.png") as Texture2D
	var i: int = _starter_index[key]
	var cols := _starter_atlas.get_width() / TILE_PX
	var tile := AtlasTexture.new()
	tile.atlas = _starter_atlas
	tile.region = Rect2((i % cols) * TILE_PX, (i / cols) * TILE_PX, TILE_PX, TILE_PX)
	tile.filter_clip = true
	_put_mem_texture(key, tile)
	return tile


func _restore_tile(key: String) -> Texture2D:
	var starter := _starter_tile(key)
	if starter != null:
		return starter
	if _volatile_tiles.has(key):
		var raw: PackedByteArray = _volatile_tiles[key]
		_volatile_tiles.erase(key)
		_volatile_tiles[key] = raw
		var restored := ImageTexture.create_from_image(Image.create_from_data(TILE_PX, TILE_PX, false, Image.FORMAT_RGBA8, raw))
		_put_mem_texture(key, restored)
		return restored
	_ensure_disk_cache_loaded()
	if not _disk_tiles.has(key):
		return null
	var raw_v: Variant = _disk_tiles.get(key)
	if not (raw_v is PackedByteArray):
		_disk_tiles.erase(key)
		return null
	var bytes := raw_v as PackedByteArray
	var img: Image = null
	if bytes.size() == TILE_BYTES:
		img = Image.create_from_data(TILE_PX, TILE_PX, false, Image.FORMAT_RGBA8, bytes)
		# Upgrade legacy raw tile to compact PNG in-place on next debounced flush
		var png_up := img.save_png_to_buffer()
		if not png_up.is_empty():
			_disk_tiles[key] = png_up
			_disk_dirty = true
	else:
		img = Image.new()
		if img.load_png_from_buffer(bytes) != OK or img.is_empty():
			_disk_tiles.erase(key)
			return null
	var tex := ImageTexture.create_from_image(img)
	_put_mem_texture(key, tex)
	return tex


func _store_baked_tile(key: String, outlined: Image) -> void:
	if outlined == null or outlined.is_empty():
		return
	_put_mem_texture(key, ImageTexture.create_from_image(outlined))
	if not _persist_enabled:
		_volatile_tiles.erase(key)
		_volatile_tiles[key] = outlined.get_data()
		if _volatile_tiles.size() > MAX_VOLATILE_TILES:
			_volatile_tiles.erase(_volatile_tiles.keys()[0])
	else:
		_ensure_disk_cache_loaded()
		var png_bytes := outlined.save_png_to_buffer()
		if not png_bytes.is_empty():
			_disk_tiles[key] = png_bytes
			_disk_dirty = true
			_schedule_disk_flush()


func get_thumb(item_id: String, variant: String = "") -> Texture2D:
	if item_id.is_empty():
		return null
	var clean_v := variant.strip_edges()
	var key := ("%s|%s" % [item_id, clean_v]) if not clean_v.is_empty() else item_id
	var hit := _get_mem_texture(key)
	if hit != null:
		return hit
	if IsleCritterSpriteForgeScript.is_2d_character_asset(item_id, db):
		return _build_sprite(item_id, clean_v, key)
	var cached_tex := _restore_tile(key)
	if cached_tex != null:
		return cached_tex
	if DisplayServer.get_name() == "headless":
		var hpid := IsleItemModelForgeScript.resolve_handheld_prop_id(item_id, db)
		if not hpid.is_empty() and IsleVoxelToolForgeScript.has_voxel_tool(hpid):
			var paint_r := IsleItemModelForgeScript.tool_paint_ramp_for_variant(clean_v)
			var img_h := IsleCritterSpriteForgeScript.render_handheld_tool_image(hpid, paint_r)
			if img_h != null and not img_h.is_empty():
				var th := ImageTexture.create_from_image(img_h)
				_put_mem_texture(key, th)
				return th
		return null
	if db != null:
		queue_bake_item(item_id, clean_v)
	return null


func queue_bake_item(item_id: String, variant: String = "") -> void:
	## Safe FIFO queue for on-demand UI slots, runtime UGC items & customized/rare variants.
	_enqueue_bake(item_id, variant, false)


func prewarm_thumb(item_id: String, variant: String = "") -> void:
	## Priority UI request used by visible modal slots (shelf / catalog / ledger / DIY):
	## - returns immediately when the tile is already baked or restored from the disk cache
	## - otherwise FRONT-queues (or promotes) the request so on-screen slots bake first,
	##   even while a long full-catalog bake is still running.
	if db == null or item_id.is_empty():
		return
	if DisplayServer.get_name() == "headless":
		return
	_enqueue_bake(item_id, variant, true)


func _schedule_ready_notification() -> void:
	# One visible page can restore dozens of tiles synchronously.
	if not _notify_scheduled and is_inside_tree():
		_notify_scheduled = true
		_notify_ready.call_deferred()


func _notify_ready() -> void:
	if is_inside_tree() and not textures.is_empty():
		thumbnails_ready.emit()
	_notify_scheduled = false


func _enqueue_bake(item_id: String, variant: String, front: bool) -> void:
	if db == null or item_id.is_empty():
		return
	var clean_v := variant.strip_edges()
	var key := ("%s|%s" % [item_id, clean_v]) if not clean_v.is_empty() else item_id
	if _get_mem_texture(key) != null:
		return
	if IsleCritterSpriteForgeScript.is_2d_character_asset(item_id, db):
		_build_sprite(item_id, clean_v, key)
		_schedule_ready_notification()
		return
	if _restore_tile(key) != null:
		_schedule_ready_notification()
		return
	if _queued_keys.has(key):
		if front:
			_promote_queued_key(key)
		return
	_queued_keys[key] = true
	var req := {"id": item_id, "variant": clean_v, "key": key}
	if front:
		_bake_queue.push_front(req)
	else:
		_bake_queue.append(req)
	_schedule_drain()


func _promote_queued_key(key: String) -> void:
	for i in range(_bake_queue.size()):
		if String(_bake_queue[i].get("key", "")) == key:
			if i > 0:
				var req := _bake_queue[i]
				_bake_queue.remove_at(i)
				_bake_queue.push_front(req)
			return


func _schedule_drain() -> void:
	## Starts the async baker on the next idle frame: queueing is normally triggered from inside a
	## Control._draw() (get_thumb), so we never create SubViewport / model nodes mid-draw.
	if _baking or _drain_scheduled or not is_ready or _bake_queue.is_empty():
		return
	_drain_scheduled = true
	_begin_drain_deferred.call_deferred()


func _begin_drain_deferred() -> void:
	_drain_scheduled = false
	if _baking or not is_inside_tree():
		return
	_drain_bake_queue_async()


func _pop_micro_batch() -> Array[Dictionary]:
	var batch: Array[Dictionary] = []
	var restored_any := false
	while batch.size() < _batch_limit and not _bake_queue.is_empty():
		var req := _bake_queue.pop_front() as Dictionary
		var rk := String(req.get("key", ""))
		if not rk.is_empty() and not textures.has(rk):
			if _restore_tile(rk) == null:
				batch.append(req)
				continue
			restored_any = true
		_queued_keys.erase(rk)
	if restored_any:
		thumbnails_ready.emit()
	return batch


func _drain_priority_batch_once() -> void:
	## Bakes ONE micro-batch of on-demand UI requests without touching the _baking guard,
	## so visible modal slots pop in immediately even while bake_all_async() is still running.
	if _bake_queue.is_empty() or not is_inside_tree() or DisplayServer.get_name() == "headless":
		return
	var batch := _pop_micro_batch()
	if batch.is_empty():
		return
	var generation := _generation
	var cols := 4 if batch.size() >= 5 else (2 if batch.size() >= 2 else 1)
	await _bake_grid_internal(batch, cols)
	_schedule_disk_flush()
	if generation == _generation and is_inside_tree():
		thumbnails_ready.emit()


func _drain_bake_queue_async() -> void:
	if _baking or _bake_queue.is_empty():
		return
	if DisplayServer.get_name() == "headless":
		_bake_queue.clear()
		_queued_keys.clear()
		return
	_baking = true
	_studio_teardown_token += 1
	var generation := _generation
	while generation == _generation and not _bake_queue.is_empty() and is_inside_tree():
		var batch := _pop_micro_batch()
		if not batch.is_empty():
			var cols := 4 if batch.size() >= 5 else (2 if batch.size() >= 2 else 1)
			await _bake_grid_internal(batch, cols)
			if generation == _generation and is_inside_tree() and not _bake_queue.is_empty():
				thumbnails_ready.emit()
	_baking = false
	_schedule_disk_flush()
	_schedule_studio_idle_teardown()
	if is_inside_tree():
		if generation == _generation:
			thumbnails_ready.emit()
		bake_idle.emit()
	if not _bake_queue.is_empty():
		_schedule_drain()


func bake_variant_async(item_id: String, variant: String) -> void:
	if db == null or variant.is_empty() or DisplayServer.get_name() == "headless":
		return
	var clean_v := variant.strip_edges()
	var vk := "%s|%s" % [item_id, clean_v]
	if _get_mem_texture(vk) != null or _restore_tile(vk) != null:
		return
	if _baking:
		queue_bake_item(item_id, clean_v)
		while _baking and is_inside_tree():
			await bake_idle
		return
	_baking = true
	_studio_teardown_token += 1
	var generation := _generation
	await _bake_grid_internal([{"id": item_id, "variant": clean_v, "key": vk}], 1)
	_baking = false
	_schedule_disk_flush()
	if _bake_queue.is_empty():
		_schedule_studio_idle_teardown()
	if is_inside_tree():
		if generation == _generation:
			thumbnails_ready.emit()
		bake_idle.emit()
	if not _bake_queue.is_empty():
		_drain_bake_queue_async()


func _record_batch_cost(count: int, build_us: int, draw_wait_us: int, readback_us: int, outline_us: int) -> void:
	_baked_count += count
	_last_batch = {"count": count, "build_us": build_us, "draw_wait_us": draw_wait_us, "readback_us": readback_us, "outline_us": outline_us}
	_peak_build_us = maxi(_peak_build_us, build_us)
	_peak_draw_wait_us = maxi(_peak_draw_wait_us, draw_wait_us)
	_peak_readback_us = maxi(_peak_readback_us, readback_us)
	_peak_outline_us = maxi(_peak_outline_us, outline_us)
	var cost := build_us + readback_us + outline_us
	var cap := WEB_MAX_BATCH if OS.has_feature("web") else MICRO_MAX_BATCH
	if cost > BAKE_BUDGET_US:
		_batch_limit = maxi(1, count / 2)
	elif cost * (count + 1) <= BAKE_BUDGET_US * count:
		_batch_limit = mini(cap, _batch_limit + 1)


func _bake_grid_internal(batch: Array[Dictionary], cols: int) -> void:
	if batch.is_empty() or not is_inside_tree():
		return
	var generation := _generation
	var slice_start := Time.get_ticks_usec()
	var build_us := 0
	for req in batch:
		_queued_keys[req.key] = true
	var cnt := batch.size()
	var rows := maxi(1, int(ceil(float(cnt) / float(cols))))

	_ensure_studio()
	_vp.size = Vector2i(cols * RENDER_PX, rows * RENDER_PX)
	_cam.size = float(rows) * CELL_SPAN
	_cam.global_transform = Transform3D(_cam_basis, _cam_basis.z * 42.0)

	for ch in _stage.get_children():
		ch.free()

	for idx in range(cnt):
		if idx > 0 and Time.get_ticks_usec() - slice_start >= BAKE_BUDGET_US:
			build_us += Time.get_ticks_usec() - slice_start
			await get_tree().process_frame
			if generation != _generation or not is_inside_tree():
				return
			slice_start = Time.get_ticks_usec()
		var req := batch[idx]
		var iid := String(req.get("id", ""))
		var var_s := String(req.get("variant", ""))
		var col := idx % cols
		var row := idx / cols
		var cx := (float(col) - (float(cols) - 1.0) * 0.5) * CELL_SPAN
		var cy := ((float(rows) - 1.0) * 0.5 - float(row)) * CELL_SPAN
		var anchor := _cam_basis.x * cx + _cam_basis.y * cy

		var model := IsleItemModelForgeScript.build_item_model(iid, db, catalog, var_s, {}, false)
		apply_thumb_showcase_pose(model, iid)
		var aabb := compute_model_bounds(model)
		var center := aabb.position + aabb.size * 0.5
		var half_m := _compute_ortho_half_extent(aabb)
		var fit := FIT_HALF / half_m

		var holder := Node3D.new()
		holder.position = anchor
		holder.scale = Vector3.ONE * fit
		model.position = -center
		holder.add_child(model)
		_stage.add_child(holder)

	_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	build_us += Time.get_ticks_usec() - slice_start
	var submitted := Time.get_ticks_usec()
	await RenderingServer.frame_post_draw
	var draw_wait_us := Time.get_ticks_usec() - submitted
	if generation != _generation or not is_inside_tree():
		return
	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	if OS.has_feature("web"):
		# Let the browser submit the draw before the synchronous WebGL readback.
		await get_tree().process_frame
		if generation != _generation or not is_inside_tree():
			return
	slice_start = Time.get_ticks_usec()
	var atlas := _vp.get_texture().get_image()
	var readback_us := Time.get_ticks_usec() - slice_start
	var outline_us := 0
	if atlas == null or atlas.is_empty():
		push_error("Thumbnail viewport readback failed for %s" % [batch])
	else:
		for idx in range(cnt):
			if Time.get_ticks_usec() - slice_start >= BAKE_BUDGET_US:
				await get_tree().process_frame
				if generation != _generation or not is_inside_tree():
					return
				slice_start = Time.get_ticks_usec()
			var start := Time.get_ticks_usec()
			var region := Rect2i((idx % cols) * RENDER_PX, (idx / cols) * RENDER_PX, RENDER_PX, RENDER_PX)
			var outlined := _finalize_pixel_outline(atlas.get_region(region))
			_store_baked_tile(batch[idx].key, outlined)
			outline_us += Time.get_ticks_usec() - start
		_record_batch_cost(cnt, build_us, draw_wait_us, readback_us, outline_us)
	for req in batch:
		_queued_keys.erase(req.key)
	for ch in _stage.get_children():
		ch.free()
	if _baking and Time.get_ticks_usec() - slice_start >= BAKE_BUDGET_US:
		await get_tree().process_frame


func bake_all_async() -> void:
	if db == null or _baking:
		return
	var ids: Array[String] = []
	for k in db.items.keys():
		var ks := String(k)
		if textures.has(ks):
			continue
		if IsleCritterSpriteForgeScript.is_2d_character_asset(ks, db):
			_build_sprite(ks, "", ks)
		elif _restore_tile(ks) == null:
			ids.append(ks)
	for extra_cafe_id in [
		"cafe_blend_tide",
		"cafe_oat_latte",
		"cafe_citrus_brew",
		"cafe_cane_mocha",
		"cafe_takeout_tide",
		"cafe_takeout_oat",
		"cafe_takeout_citrus",
		"cafe_takeout_mocha",
	]:
		if not textures.has(extra_cafe_id) and _restore_tile(extra_cafe_id) == null and not ids.has(extra_cafe_id):
			ids.append(extra_cafe_id)
	if DisplayServer.get_name() == "headless":
		is_ready = true
		if is_inside_tree():
			thumbnails_ready.emit()
			bake_idle.emit()
		return
	_baking = true
	_studio_teardown_token += 1
	ids.sort()
	var generation := _generation
	var offset := 0
	while generation == _generation and offset < ids.size() and is_inside_tree():
		var batch: Array[Dictionary] = []
		var end_i := mini(offset + _batch_limit, ids.size())
		for i in range(offset, end_i):
			var iid := ids[i]
			if not textures.has(iid):
				batch.append({"id": iid, "variant": "", "key": iid})
		offset = end_i
		if not batch.is_empty():
			var cols := 4 if batch.size() >= 5 else (2 if batch.size() >= 2 else 1)
			await _bake_grid_internal(batch, cols)
		# Visible modal slots (prewarm_thumb) jump the queue between full-catalog chunks!
		if generation == _generation:
			await _drain_priority_batch_once()
	_baking = false
	is_ready = true
	_schedule_disk_flush()
	_schedule_studio_idle_teardown()
	if is_inside_tree():
		if generation == _generation:
			thumbnails_ready.emit()
		bake_idle.emit()
	if not _bake_queue.is_empty():
		_drain_bake_queue_async()


func _ensure_studio() -> void:
	if _vp != null and is_instance_valid(_vp):
		return
	_vp = SubViewport.new()
	_vp.name = "IsleThumbStudioVP"
	_cam = configure_studio(_vp)
	add_child(_vp)
	_stage = Node3D.new()
	_vp.add_child(_stage)


static func studio_basis() -> Basis:
	# 2:1 isometric view shared by static icons and the workbench turntable.
	return Basis.from_euler(Vector3(deg_to_rad(-30.0), deg_to_rad(45.0), 0.0))


static func configure_studio(vp: SubViewport) -> Camera3D:
	vp.own_world_3d = true
	vp.transparent_bg = true
	vp.msaa_3d = Viewport.MSAA_DISABLED
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	vp.use_taa = false
	vp.positional_shadow_atlas_size = 0
	vp.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.2, 0.2, 0.2, 0.0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#E5DDD0")
	env.ambient_light_energy = 0.66
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-38.0, -34.0, 0.0)
	sun.light_color = Color("#FFF4E2")
	sun.light_energy = 0.94
	sun.shadow_enabled = false
	vp.add_child(sun)

	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.near = 0.5
	cam.far = 120.0
	vp.add_child(cam)
	return cam


func _teardown_studio() -> void:
	if _vp != null and is_instance_valid(_vp):
		if _vp.get_parent() == self:
			remove_child(_vp)
		_vp.free()
	_vp = null
	_stage = null
	_cam = null


func ensure_baked() -> void:
	if not _baking:
		await bake_all_async()
		return
	while _baking and is_inside_tree():
		await bake_idle


static func apply_thumb_showcase_pose(model: Node3D, item_id: String) -> void:
	## Iconic 3/4 diagonal showcase poses for 3D voxel tools & critters in the 128x128 -> 32x32 studio baker
	## so every silhouette fills the 32x32 pixel icon boldly and unmistakably!
	if model != null and model.has_meta("voxel_tool_mat"):
		var vmat := model.get_meta("voxel_tool_mat") as ShaderMaterial
		if vmat != null:
			vmat.set_shader_parameter("night_ambient_floor", Color(0.56, 0.55, 0.58, 1.0))
			vmat.set_shader_parameter("snap_to_pixel_grid", false)
	if item_id in ["tool_flimsy_rod", "tool_rod", "tool_golden_rod"]:
		model.rotation_degrees = Vector3(6.0, -56.0, -10.0)
	elif item_id in ["tool_flimsy_net", "tool_net", "tool_golden_net"]:
		model.rotation_degrees = Vector3(10.0, -24.0, -30.0)
	elif item_id in ["tool_flimsy_axe", "tool_stone_axe", "tool_iron_axe", "tool_golden_axe"]:
		model.rotation_degrees = Vector3(6.0, -52.0, -28.0)
	elif item_id in ["tool_flimsy_shovel", "tool_shovel", "tool_golden_shovel"]:
		model.rotation_degrees = Vector3(8.0, 44.0, -34.0)
	elif item_id in ["tool_flimsy_watering_can", "tool_watering_can", "tool_golden_watering_can"]:
		model.rotation_degrees = Vector3(6.0, -56.0, 0.0)
	elif item_id == "tool_vault_pole":
		model.rotation_degrees = Vector3(0.0, -18.0, -38.0)
	elif item_id == "tool_star_wand":
		model.rotation_degrees = Vector3(6.0, 26.0, -28.0)
	elif item_id == "item_spring_lantern_hand":
		model.rotation_degrees = Vector3(4.0, -54.0, 0.0)
	elif item_id == "item_glow_lightstick":
		model.rotation_degrees = Vector3(4.0, 16.0, -30.0)
	elif item_id == "toy_pinwheel":
		model.rotation_degrees = Vector3(6.0, 26.0, -20.0)
	elif item_id == "toy_uchiwa_fan":
		model.rotation_degrees = Vector3(8.0, 28.0, -18.0)
	elif item_id == "item_magic_gift_sack":
		model.rotation_degrees = Vector3(4.0, -20.0, 0.0)
	elif item_id.begins_with("bug_"):
		if "butterfly" in item_id or "moth" in item_id or "alexandra" in item_id or "kite" in item_id:
			model.rotation_degrees = Vector3(14.0, 14.0, 0.0)
		else:
			model.rotation_degrees = Vector3(4.0, 12.0, 0.0)
	elif item_id in ["sea_starfish", "sea_sand_dollar_live", "sea_abalone", "sea_scallop", "sea_venus_clam", "sea_horseshoe_crab", "zodiac_star_fragment", "manila_clam"]:
		model.rotation_degrees = Vector3(24.0, -14.0, 0.0)
	elif item_id in ["furn_fish_print", "furn_fish_doorplate", "furn_harvest_wheat_decor", "furn_butterfly_wall_art", "furn_spider_doorplate", "furn_festive_wreath", "furn_festive_stocking", "photo_xueling", "furn_spring_couplet_screen"]:
		model.rotation_degrees = Vector3(0.0, 20.0, 0.0)
	elif item_id in ["rug_fish_medallion", "rug_harvest_hearth", "rug_ladybug_meadow", "rug_clover_round", "furn_sakura_petal_pile"]:
		model.rotation_degrees = Vector3(26.0, -12.0, 0.0)
	elif item_id in ["furn_harvest_cornucopia", "furn_spooky_carriage", "furn_festive_sleigh", "furn_toy_centipede", "furn_toy_cockroach"]:
		model.rotation_degrees = Vector3(6.0, -16.0, 0.0)
	elif item_id in ["furn_spooky_arch", "furn_new_year_arch", "furn_spring_lion_arch", "furn_spooky_scarecrow", "furn_spooky_tower", "furn_spooky_lantern_set", "furn_mermaid_lamp"]:
		model.rotation_degrees = Vector3(0.0, 14.0, 0.0)
	elif item_id in ["furn_nye_noodles", "furn_spring_dumpling_platter", "furn_spring_rice_cake_box"]:
		model.rotation_degrees = Vector3(16.0, -24.0, 0.0)
	elif item_id.begins_with("trophy_fish_") or item_id.begins_with("trophy_bug_"):
		model.rotation_degrees = Vector3(0.0, 14.0, 0.0)
	elif item_id == "furn_harvest_hearth":
		model.rotation_degrees = Vector3(0.0, 12.0, 0.0)
	elif item_id.begins_with("sea_"):
		model.rotation_degrees = Vector3(6.0, 10.0, 0.0)
	elif item_id.begins_with("music_song_"):
		model.rotation_degrees = Vector3(-18.0, 24.0, 0.0)
	elif item_id.begins_with("dish_") or item_id.begins_with("food_"):
		model.rotation_degrees = Vector3(16.0, -24.0, 0.0)
	elif item_id.begins_with("cafe_"):
		model.rotation_degrees = Vector3(12.0, -22.0, 0.0)
	elif item_id.begins_with("gyroid_"):
		model.rotation_degrees = Vector3(-4.0, -16.0, 0.0)
	elif item_id.begins_with("hha_") or item_id.begins_with("flower_"):
		model.rotation_degrees = Vector3(-6.0, -14.0, 0.0)


static func compute_model_bounds(node: Node3D) -> AABB:
	var state := {"has_any": false, "acc": AABB(Vector3(-0.25, 0.0, -0.25), Vector3(0.5, 0.5, 0.5))}
	_accumulate_aabb(node, Transform3D.IDENTITY, state)
	return state["acc"] as AABB


static func _accumulate_aabb(cur: Node, parent_xf: Transform3D, state: Dictionary) -> void:
	var xf := parent_xf
	if cur is Node3D:
		var n3 := cur as Node3D
		if not n3.visible:
			return
		xf = parent_xf * n3.transform
		if n3 is MeshInstance3D:
			var mi := n3 as MeshInstance3D
			if mi.mesh != null:
				var a := mi.mesh.get_aabb()
				if a.size.length() > 0.001:
					var b := xf * a
					if not bool(state["has_any"]):
						state["acc"] = b
						state["has_any"] = true
					else:
						state["acc"] = (state["acc"] as AABB).merge(b)
	for ch in cur.get_children():
		_accumulate_aabb(ch, xf, state)


static var _empty_tile_template: PackedByteArray = PackedByteArray()

static func _finalize_pixel_outline(src: Image) -> Image:
	## Fast C++-assisted SSAA (128x128 -> 2x cropped -> 32x32) coverage-preserving palette-medoid
	## downsampler + 1px #422A2D pixel-art outline (~15-25x faster than pure-GDScript 128x128 loops).
	var img := src
	if img.get_format() != Image.FORMAT_RGBA8:
		img = src.duplicate() as Image
		img.convert(Image.FORMAT_RGBA8)

	if _empty_tile_template.size() != TILE_BYTES:
		_empty_tile_template.resize(TILE_BYTES)
		for bi in range(0, TILE_BYTES, 4):
			_empty_tile_template[bi] = 51
			_empty_tile_template[bi + 1] = 51
			_empty_tile_template[bi + 2] = 51
			_empty_tile_template[bi + 3] = 0
	var out_bytes := _empty_tile_template.duplicate()

	# C++ get_used_rect() skips empty border space in ~0.01ms instead of 16,384 GDScript iterations!
	var used := img.get_used_rect()
	if not used.has_area():
		return Image.create_from_data(TILE_PX, TILE_PX, false, Image.FORMAT_RGBA8, out_bytes)

	var sw := img.get_width()
	var raw: PackedByteArray = img.get_data()
	var ux0 := used.position.x
	var uy0 := used.position.y
	var ux1 := used.end.x - 1
	var uy1 := used.end.y - 1

	# Tighten to alpha >= 115 by scanning inward from the 4 C++ bounding edges (typically 0-2 rows/cols!)
	var min_y := -1
	for y in range(uy0, uy1 + 1):
		var ro := y * sw * 4
		for x in range(ux0, ux1 + 1):
			if raw[ro + x * 4 + 3] >= 115:
				min_y = y
				break
		if min_y >= 0:
			break
	if min_y < 0:
		return Image.create_from_data(TILE_PX, TILE_PX, false, Image.FORMAT_RGBA8, out_bytes)

	var max_y := min_y
	for y in range(uy1, min_y - 1, -1):
		var ro := y * sw * 4
		var hit := false
		for x in range(ux0, ux1 + 1):
			if raw[ro + x * 4 + 3] >= 115:
				max_y = y
				hit = true
				break
		if hit:
			break

	var min_x := ux1
	for x in range(ux0, ux1 + 1):
		var hit := false
		var x4 := x * 4 + 3
		for y in range(min_y, max_y + 1):
			if raw[y * sw * 4 + x4] >= 115:
				min_x = x
				hit = true
				break
		if hit:
			break

	var max_x := min_x
	for x in range(ux1, min_x - 1, -1):
		var hit := false
		var x4 := x * 4 + 3
		for y in range(min_y, max_y + 1):
			if raw[y * sw * 4 + x4] >= 115:
				max_x = x
				hit = true
				break
		if hit:
			break

	var crop_w := max_x - min_x + 1
	var crop_h := max_y - min_y + 1
	var max_inner := TILE_PX - 4
	var span := maxi(crop_w, crop_h)
	var dw := clampi(int(roundf(float(crop_w) * float(max_inner) / float(span))), 4, max_inner)
	var dh := clampi(int(roundf(float(crop_h) * float(max_inner) / float(span))), 4, max_inner)
	var ox := (TILE_PX - dw) / 2
	var oy := (TILE_PX - dh) / 2

	# C++ crop + 2x nearest SSAA resample -> every output texel maps to an exact 2x2 block (4 unrolled samples!)
	var cropped := img.get_region(Rect2i(min_x, min_y, crop_w, crop_h))
	var w2 := dw * 2
	var h2 := dh * 2
	cropped.resize(w2, h2, Image.INTERPOLATE_NEAREST)
	var sraw: PackedByteArray = cropped.get_data()
	var row_stride := w2 * 4

	var solid := PackedByteArray()
	solid.resize(TILE_PX * TILE_PX)
	solid.fill(0)

	for dy in range(dh):
		var ty := oy + dy
		if ty < 1 or ty >= TILE_PX - 1:
			continue
		var r0 := (dy * 2) * row_stride
		var r1 := r0 + row_stride
		var dst_row := ty * TILE_PX
		for dx in range(dw):
			var tx := ox + dx
			if tx < 1 or tx >= TILE_PX - 1:
				continue
			var x8 := dx * 8
			var p0 := r0 + x8
			var p1 := p0 + 4
			var p2 := r1 + x8
			var p3 := p2 + 4
			var a0 := sraw[p0 + 3] >= 115
			var a1 := sraw[p1 + 3] >= 115
			var a2 := sraw[p2 + 3] >= 115
			var a3 := sraw[p3 + 3] >= 115
			var occ := int(a0) + int(a1) + int(a2) + int(a3)
			if occ == 0:
				continue
			var best_p := p0
			if occ == 1:
				best_p = p0 if a0 else (p1 if a1 else (p2 if a2 else p3))
			elif occ == 2:
				best_p = p0 if a0 else (p1 if a1 else p2)
			else:
				# 3 or 4 covered texels: fast uniform-color short-circuit, else integer medoid among 3-4 samples!
				var sr := (sraw[p0] if a0 else 0) + (sraw[p1] if a1 else 0) + (sraw[p2] if a2 else 0) + (sraw[p3] if a3 else 0)
				var sg := (sraw[p0 + 1] if a0 else 0) + (sraw[p1 + 1] if a1 else 0) + (sraw[p2 + 1] if a2 else 0) + (sraw[p3 + 1] if a3 else 0)
				var sb := (sraw[p0 + 2] if a0 else 0) + (sraw[p1 + 2] if a1 else 0) + (sraw[p2 + 2] if a2 else 0) + (sraw[p3 + 2] if a3 else 0)
				var mr := sr / occ
				var mg := sg / occ
				var mb := sb / occ
				var best_d := 2147483647
				if a0:
					var dr := sraw[p0] - mr; var dg := sraw[p0 + 1] - mg; var dbv := sraw[p0 + 2] - mb
					var d2 := dr * dr + dg * dg + dbv * dbv
					best_d = d2; best_p = p0
				if a1 and best_d > 0:
					var dr := sraw[p1] - mr; var dg := sraw[p1 + 1] - mg; var dbv := sraw[p1 + 2] - mb
					var d2 := dr * dr + dg * dg + dbv * dbv
					if d2 < best_d: best_d = d2; best_p = p1
				if a2 and best_d > 0:
					var dr := sraw[p2] - mr; var dg := sraw[p2 + 1] - mg; var dbv := sraw[p2 + 2] - mb
					var d2 := dr * dr + dg * dg + dbv * dbv
					if d2 < best_d: best_d = d2; best_p = p2
				if a3 and best_d > 0:
					var dr := sraw[p3] - mr; var dg := sraw[p3 + 1] - mg; var dbv := sraw[p3 + 2] - mb
					var d2 := dr * dr + dg * dg + dbv * dbv
					if d2 < best_d: best_p = p3
			var pidx := dst_row + tx
			solid[pidx] = 1
			var bo := pidx * 4
			out_bytes[bo] = maxi(sraw[best_p], 41)
			out_bytes[bo + 1] = maxi(sraw[best_p + 1], 31)
			out_bytes[bo + 2] = maxi(sraw[best_p + 2], 31)
			out_bytes[bo + 3] = 255

	# Tight-bbox orphan pixel despeckle & 1px #422A2D pixel outline
	var y_lo := maxi(1, oy)
	var y_hi := mini(TILE_PX - 1, oy + dh)
	var x_lo := maxi(1, ox)
	var x_hi := mini(TILE_PX - 1, ox + dw)
	for y in range(y_lo, y_hi):
		var row_i := y * TILE_PX
		for x in range(x_lo, x_hi):
			var pidx := row_i + x
			if solid[pidx] == 0:
				continue
			if solid[pidx - 1] == 0 and solid[pidx + 1] == 0 and solid[pidx - TILE_PX] == 0 and solid[pidx + TILE_PX] == 0:
				var nd := int(solid[pidx - TILE_PX - 1]) + int(solid[pidx - TILE_PX + 1]) + int(solid[pidx + TILE_PX - 1]) + int(solid[pidx + TILE_PX + 1])
				if nd <= 1:
					solid[pidx] = 0
					out_bytes[pidx * 4 + 3] = 0

	var ink_r := 66  # #422A2D
	var ink_g := 42
	var ink_b := 45
	var oy_lo := maxi(0, oy - 1)
	var oy_hi := mini(TILE_PX, oy + dh + 1)
	var ox_lo := maxi(0, ox - 1)
	var ox_hi := mini(TILE_PX, ox + dw + 1)
	for y in range(oy_lo, oy_hi):
		var row_i := y * TILE_PX
		for x in range(ox_lo, ox_hi):
			var pidx := row_i + x
			if solid[pidx] == 1:
				continue
			if (x > 0 and solid[pidx - 1] == 1) or (x < TILE_PX - 1 and solid[pidx + 1] == 1) or (y > 0 and solid[pidx - TILE_PX] == 1) or (y < TILE_PX - 1 and solid[pidx + TILE_PX] == 1):
				var bo := pidx * 4
				out_bytes[bo] = ink_r
				out_bytes[bo + 1] = ink_g
				out_bytes[bo + 2] = ink_b
				out_bytes[bo + 3] = 255
	return Image.create_from_data(TILE_PX, TILE_PX, false, Image.FORMAT_RGBA8, out_bytes)


func _compute_ortho_half_extent(aabb: AABB) -> float:
	var hx := aabb.size.x * 0.5
	var hy := aabb.size.y * 0.5
	var hz := aabb.size.z * 0.5
	var max_proj_x := hx * absf(_cam_basis.x.x) + hy * absf(_cam_basis.x.y) + hz * absf(_cam_basis.x.z)
	var max_proj_y := hx * absf(_cam_basis.y.x) + hy * absf(_cam_basis.y.y) + hz * absf(_cam_basis.y.z)
	return maxf(0.18, maxf(max_proj_x, max_proj_y) * 1.10)
