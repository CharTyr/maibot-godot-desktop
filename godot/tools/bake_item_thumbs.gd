extends SceneTree
## Run with Godot --rendering-method gl_compatibility --script res://tools/bake_item_thumbs.gd.
## Rebuild after changes to starter recipes, arrival supplies, models, or the thumbnail studio.

const Baker = preload("res://scripts/isle/world/isle_item_thumb_baker.gd")
const Forge2D = preload("res://scripts/isle/world/isle_critter_sprite_forge.gd")
const COLS := 8


static func starter_ids(db: IsleContentDB) -> Array:
	var seen := {"partner_cabin_kit": true, "camp_tent_kit": true, "camp_cot": true, "camp_lantern": true}
	for id in db.items:
		if db.get_item_category(id) == "fruit":
			seen[id] = true
	for rid in db.get_starter_recipe_ids():
		var recipe := db.get_recipe(rid)
		seen[recipe.output] = true
		for id in recipe.ingredients:
			seen[id] = true
	var ids: Array = []
	for id in seen.keys():
		if not Forge2D.is_2d_character_asset(String(id), db):
			ids.append(id)
	ids.sort()
	return ids


static func generate(parent: Node) -> Dictionary:
	var db := IsleContentDB.new()
	if not db.load_all() or DisplayServer.get_name() == "headless":
		push_error("Thumbnail baking needs the content database and a rendering device.")
		return {}
	var catalog := ValleyCatalog.new()
	catalog.load_all()
	var b := Baker.new()
	parent.add_child(b)
	b.setup(db, catalog)
	b._persist_enabled = false
	var ids := starter_ids(db)
	var out := Image.create_empty(COLS * b.TILE_PX, ceili(float(ids.size()) / COLS) * b.TILE_PX, false, Image.FORMAT_RGBA8)
	for i in ids.size():
		var id: String = ids[i]
		var start := Time.get_ticks_usec()
		await b._bake_grid_internal([{"id": id, "variant": "", "key": id}], 1)
		print("baked ", id, " usec=", Time.get_ticks_usec() - start)
		if not b._volatile_tiles.has(id):
			push_error("Missing baked thumbnail for " + id)
			b.free()
			return {}
		var tile := Image.create_from_data(b.TILE_PX, b.TILE_PX, false, Image.FORMAT_RGBA8, b._volatile_tiles[id])
		if tile.get_used_rect().has_area() == false:
			push_error("Empty thumbnail for " + id)
			b.free()
			return {}
		out.blit_rect(tile, Rect2i(Vector2i.ZERO, tile.get_size()), Vector2i(i % COLS, i / COLS) * b.TILE_PX)
	b.free()
	return {"ids": ids, "image": out}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var result := await generate(root)
	if result.is_empty() or result.image.save_png("res://assets/ui/item_thumbs.png") != OK:
		quit(1)
		return
	var file := FileAccess.open("res://assets/ui/item_thumbs.json", FileAccess.WRITE)
	if file == null or not file.store_line(JSON.stringify(result.ids)):
		quit(1)
		return
	quit(0)
