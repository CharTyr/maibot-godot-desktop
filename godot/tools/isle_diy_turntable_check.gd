extends SceneTree
## Run with a graphics driver to verify live tiles and with --headless for the static fallback.

const Modal = preload("res://scripts/isle/ui/isle_diy_modal.gd")
const Motion = preload("res://scripts/isle/ui/isle_motion.gd")
const Baker = preload("res://scripts/isle/world/isle_item_thumb_baker.gd")
var failures := 0


func _check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var db := IsleContentDB.new()
	db.load_all()
	var pockets := Modal.IslePocketsScript.new()
	pockets.setup(db)
	var diy := Modal.IsleDiyScript.new()
	diy.setup(db)
	var catalog := ValleyCatalog.new()
	catalog.load_all()
	var baker := Baker.new()
	root.add_child(baker)
	baker.setup(db, catalog)
	baker.mark_ready_lazy()
	var vp := SubViewport.new()
	vp.size = Vector2i(660, 414)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var ui := Modal.new()
	vp.add_child(ui)
	ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui.setup(db, pockets, diy, baker, catalog)
	ui._selected_recipe_id = "diy_flimsy_axe"
	Motion.reduced_motion = false
	ui.open_modal()
	await process_frame
	if DisplayServer.get_name() != "headless":
		var stage := ui._turntable
		_check(stage != null, "The workbench opens a live preview")
		if stage != null:
			for i in 20:
				await process_frame
				if stage._pending.is_empty():
					break
			_check(stage._models.size() == ui._card_rects.size() + 2, "Selected recipe reuses its tile alongside two materials")
			var id := "tool_flimsy_axe"
			var axe := stage._models[id]
			var angle := axe.basis
			var start := stage._elapsed
			await create_timer(0.35).timeout
			_check(not angle.is_equal_approx(axe.basis) and stage._elapsed > start, "Preview advances independently of crafting")
			var atlas := stage.get_texture().get_image()
			for key in [id, "stone", "tree_branch"]:
				var rect := Rect2i(stage.thumbnail(key).region)
				var tile := atlas.get_region(rect)
				_check(tile.get_used_rect().has_area(), "Rendered tile " + key)
			ui._page = 1
			ui.refresh()
			await process_frame
			_check(stage._models[id] == axe and not stage._models.has("tool_flimsy_rod"), "Paging retains the selection and releases hidden models")
			ui.close_modal()
			await create_timer(0.25).timeout
			_check(not is_instance_valid(stage), "Closing releases both viewports")
	else:
		_check(ui._turntable == null, "Headless mode keeps static thumbnails")
	Motion.reduced_motion = true
	ui.open_modal()
	await process_frame
	_check(ui._turntable == null, "Reduced motion uses the static thumbnail baker")
	for i in 60:
		if ui._thumbnail("tool_flimsy_axe") != null:
			break
		await process_frame
	_check(ui._thumbnail("tool_flimsy_axe") != null, "Reduced motion displays the static axe")
	ui.close_modal()
	await create_timer(0.25).timeout
	print("ISLE_DIY_TURNTABLE_CHECK failures=", failures)
	quit(1 if failures else 0)
