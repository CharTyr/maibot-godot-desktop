extends HBoxContainer

const Actions = preload("res://scripts/isle/agents/isle_yard_actions.gd")
const ButtonKey = preload("res://scripts/isle/ui/isle_millennium_button.gd")
## Discard stays one click; this fixed window is the only safety net for a multi-piece layout.
const UNDO_SEC := 30.0
var k: Node
var bench: Control
var ghosts: Node3D
var current := {}
var author := ""
var views := {}
var adopt: ButtonKey
var close_preview: ButtonKey
var dismiss: ButtonKey
var undo: ButtonKey
var undo_timer: Timer
var _undo := {}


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
	undo = ButtonKey.new("", "", "normal", Vector2(92, 26), false, "撤销放弃")
	undo_timer = Timer.new()
	undo_timer.one_shot = true
	undo_timer.wait_time = UNDO_SEC
	add_child(adopt)
	add_child(close_preview)
	add_child(dismiss)
	add_child(undo)
	add_child(undo_timer)
	adopt.pressed.connect(decide.bind(true))
	close_preview.pressed.connect(reset)
	dismiss.pressed.connect(decide.bind(false))
	undo.pressed.connect(undo_discard)
	undo_timer.timeout.connect(_on_undo_expired)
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
	if adopt != null:
		adopt.hide()
	if close_preview != null:
		close_preview.hide()
	if dismiss != null:
		dismiss.hide()
	_sync_undo()
	var can_show_views := k != null and k.tile_map != null and (not k.has_method("is_visiting_home") or not bool(k.call("is_visiting_home")))
	var yard_drafts: Dictionary = (k.tile_map.landmarks.get("yard_drafts", {}) as Dictionary) if can_show_views else {}
	for cid in views:
		views[cid].visible = can_show_views and yard_drafts.has(Actions.OWNERS[cid])


func _pending_cid() -> String:
	if k == null or k.tile_map == null:
		return ""
	var drafts: Dictionary = k.tile_map.landmarks.get("yard_drafts", {}) as Dictionary
	for cid in Actions.OWNERS:
		if drafts.has(Actions.OWNERS[cid]):
			continue # a newer draft already occupies this yard; restore() would refuse anyway
		if not Actions.dismissed(k, cid).is_empty():
			return cid
	return ""


func _sync_undo() -> void:
	## The buffer itself lives in the save; only the countdown is per-session, and it restarts
	## after a reload so a quit-and-reopen still offers the undo.
	var cid := "" if author != "" or k == null else _pending_cid()
	if cid.is_empty() or (k.has_method("is_visiting_home") and bool(k.call("is_visiting_home"))):
		_undo = {}
		if undo_timer != null:
			undo_timer.stop()
		if undo != null:
			undo.visible = false
		return
	if String(_undo.get("cid", "")) != cid:
		_undo = {"cid": cid}
		if undo_timer != null:
			undo_timer.start(UNDO_SEC)
	if undo != null:
		undo.visible = true


func _on_undo_expired() -> void:
	## Expiry is final: the buffer leaves the save too, so it cannot come back after a reload.
	var cid := String(_undo.get("cid", ""))
	_undo = {}
	if is_instance_valid(undo):
		undo.visible = false
	if not cid.is_empty():
		Actions.drop_dismissed(k, cid)


func undo_discard() -> void:
	var cid := String(_undo.get("cid", ""))
	_undo = {}
	undo_timer.stop()
	if cid.is_empty():
		reset()
		return
	var result := Actions.restore(k, cid)
	if not result.ok:
		k.ui_root.show_toast("无法撤销：" + String(result.get("reason", "")))
		reset()
		return
	k.ui_root.show_toast("已恢复该庭院草案")
	reset()
	preview(cid)


func preview(cid: String) -> void:
	reset()
	author = cid
	undo.hide()
	current = k.tile_map.landmarks.get("yard_drafts", {}).get(Actions.OWNERS[cid], {}).duplicate(true)
	var result := Actions.plan(k, cid, current.get("ops", []), true)
	for btn in views.values():
		btn.hide()
	close_preview.show()
	dismiss.show()
	if not result.ok:
		k.ui_root.show_toast("方案已失效：" + result.reason)
		return
	if bench == null or bench.outdoor_root == null or not is_instance_valid(bench.outdoor_root):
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
	if k != null and k.camera_rig != null and is_instance_valid(k.camera_rig):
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
