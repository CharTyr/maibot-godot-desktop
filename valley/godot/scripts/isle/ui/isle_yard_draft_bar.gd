extends HBoxContainer

const Actions = preload("res://scripts/isle/agents/isle_yard_actions.gd")
const ButtonKey = preload("res://scripts/isle/ui/isle_millennium_button.gd")
var k: Node
var bench: Control
var ghosts: Node3D
var current := {}
var author := ""
var views := {}
var adopt: ButtonKey
var close_preview: ButtonKey
var dismiss: ButtonKey


func setup(kernel: Node) -> void:
	k = kernel
	bench = get_parent()
	bench.resized.connect(_layout)
	_layout()
	for cid in Actions.OWNERS:
		var btn := ButtonKey.new("", "", "mint", Vector2(98, 26), false, "主角庭院方案" if cid == "clover" else "搭档庭院方案")
		btn.pressed.connect(preview.bind(cid))
		views[cid] = btn
		add_child(btn)
	adopt = ButtonKey.new("check", "", "mint", Vector2(92, 26), false, "采纳落位")
	close_preview = ButtonKey.new("close", "", "normal", Vector2(92, 26), false, "退出预览")
	dismiss = ButtonKey.new("trash", "", "danger", Vector2(92, 26), false, "放弃草案")
	add_child(adopt)
	add_child(close_preview)
	add_child(dismiss)
	adopt.pressed.connect(decide.bind(true))
	close_preview.pressed.connect(reset)
	dismiss.pressed.connect(decide.bind(false))
	bench.visibility_changed.connect(reset)
	reset()


func _layout() -> void:
	position = Vector2(8, 48 if bench.size.x < 720 else 10)


func is_previewing() -> bool:
	return not author.is_empty()


func reset() -> void:
	if is_instance_valid(ghosts):
		ghosts.queue_free()
	ghosts = null
	current = {}
	author = ""
	adopt.hide()
	close_preview.hide()
	dismiss.hide()
	for cid in views:
		views[cid].visible = (k == null or not k.has_method("is_visiting_home") or not bool(k.call("is_visiting_home"))) and k.tile_map.landmarks.get("yard_drafts", {}).has(Actions.OWNERS[cid])


func preview(cid: String) -> void:
	reset()
	author = cid
	current = k.tile_map.landmarks.get("yard_drafts", {}).get(Actions.OWNERS[cid], {}).duplicate(true)
	var result := Actions.plan(k, cid, current.get("ops", []), true)
	for btn in views.values():
		btn.hide()
	close_preview.show()
	dismiss.show()
	if not result.ok:
		k.ui_root.show_toast("方案已失效：" + result.reason)
		return
	bench._clear_selection(true)
	adopt.show()
	ghosts = Node3D.new()
	bench.outdoor_root.add_child(ghosts)
	var hosts := {}
	for p in result.add:
		var model: Node3D = bench.IsleItemModelForgeScript.build_item_model(p.item_id, k.db, bench.catalog, p.get("variant", ""), p.get("meta", {}))
		bench._apply_preview_alpha_088(model)
		ghosts.add_child(model)
		hosts[p.id] = p
		var host: Dictionary = hosts.get(p.meta.get("host_pid", ""), k.tile_map.placements.get(p.meta.get("host_pid", ""), p))
		var scale_m: float = 1.0 if k.db.item_has_tag(p.item_id, "landscape") else bench.IsleWorldPropsScript.WORLD_OUTDOOR_FURN_SCALE
		model.scale = Vector3.ONE * scale_m
		model.rotation_degrees.y = p.get("rot", 0)
		var center: Vector3 = bench.Layout.position(k.tile_map, host, p.meta) if p.meta.has("host_pid") else k._placement_center_world(k.tile_map, p)
		model.position = center + Vector3.UP * 0.04
	k.camera_rig.set_follow_actor(false)
	if ghosts.get_child_count() > 0:
		k.camera_rig.focus_world_pos(ghosts.get_child(0).position, false)
	var note := String(current.get("note", "")).strip_edges()
	if not note.is_empty():
		k.ui_root.show_toast(note)


func decide(accept: bool) -> void:
	var result := Actions.review(k, author, current, accept)
	if not result.ok:
		k.ui_root.show_toast(("无法采纳：" if accept else "无法放弃：") + String(result.get("reason", "")))
	elif not accept:
		k.ui_root.show_toast("已放弃该庭院草案")
	reset()


func _exit_tree() -> void:
	if is_instance_valid(ghosts):
		ghosts.queue_free()
