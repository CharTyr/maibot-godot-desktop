extends RefCounted
## Each capture renders one 3D frame. No desktop, root canvas, UI or arbitrary camera poses.
## Phase 4B: Supports on-stage shared captures AND off-stage isolated World3D captures for ANY
## playable resident without EVER moving `k.game.pixel_cam` or `k.camera_rig`!
const Scene = preload("res://scripts/isle/agents/isle_agent_scene.gd")
const IndoorWorld = preload("res://scripts/isle/core/isle_indoor_world.gd")
const InteriorSpecs = preload("res://scripts/isle/world/isle_interior_specs.gd")
const RoomShellBuilderScript = preload("res://scripts/room_shell_builder.gd")
const Forge = preload("res://scripts/isle/world/isle_item_model_forge.gd")
const RoomLayout = preload("res://scripts/isle/world/isle_room_layout.gd")

const SIZE := Vector2i(576, 360)
const CAM_DIST_M := 40.0
const WARM_BG_INDOOR := Color("#2C241E") # Warm espresso floor (M1 pure_black_floor compliant)
const WARM_BG_OUTDOOR := Color("#8AB8D8")
var _requests := {}
var _last_ms := {}
var _pool := {} # cid -> {"viewport": SubViewport, "cam": Camera3D}
var _crypto := Crypto.new()


func check_and_mark_cooldown(cid: String, now_ms: int = -1) -> Dictionary:
	var now := now_ms if now_ms >= 0 else Time.get_ticks_msec()
	var elapsed := now - int(_last_ms.get(cid, -1000))
	if elapsed < 700:
		return {"ok": false, "reason": "camera_cooling", "retry_ms": 700 - elapsed}
	_last_ms[cid] = now
	return {"ok": true}


func clear(cid: String) -> void:
	var job: Dictionary = _requests.get(cid, {})
	if is_instance_valid(job.get("terrain")):
		job.terrain.cancel_capture(job.ticket)
	var cap_root: Node = job.get("capture_root", null) as Node
	if cap_root != null and is_instance_valid(cap_root):
		if cap_root.get_parent() != null:
			cap_root.get_parent().remove_child(cap_root)
		cap_root.queue_free()
	if is_instance_valid(job.get("viewport")):
		var vp := job.viewport as SubViewport
		vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		if job.get("trim_after_capture", false):
			vp.size = Vector2i(2, 2)
		if vp.world_3d != null:
			vp.world_3d = null
		if vp.own_world_3d:
			vp.own_world_3d = false
	_requests.erase(cid)


func dispose(cid: String) -> void:
	clear(cid)
	var pooled: Dictionary = _pool.get(cid, {})
	if is_instance_valid(pooled.get("viewport")):
		(pooled["viewport"] as SubViewport).queue_free()
	_pool.erase(cid)


func dispose_all() -> void:
	for k in _pool.keys():
		dispose(String(k))
	for cid in _requests.keys():
		clear(String(cid))


func _ensure_pooled_viewport(k: Node, cid: String, source: Camera3D, isolated: bool = false) -> Dictionary:
	var pooled: Dictionary = _pool.get(cid, {})
	var vp: SubViewport = pooled.get("viewport", null) as SubViewport
	var cam: Camera3D = pooled.get("cam", null) as Camera3D
	if not is_instance_valid(vp) or not is_instance_valid(cam):
		if is_instance_valid(vp):
			vp.queue_free()
		vp = SubViewport.new()
		vp.size = SIZE
		vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		k.resident_gateway.add_child(vp)
		cam = Camera3D.new()
		cam.projection = Camera3D.PROJECTION_ORTHOGONAL
		vp.add_child(cam)
		pooled = {"viewport": vp, "cam": cam}
		_pool[cid] = pooled
	vp.size = SIZE
	if isolated:
		vp.own_world_3d = true
		vp.world_3d = World3D.new()
		cam.cull_mask = 0xFFFFFFFF
	else:
		vp.own_world_3d = false
		vp.world_3d = source.get_world_3d() if is_instance_valid(source) else null
		cam.cull_mask = source.cull_mask if is_instance_valid(source) else 0xFFFFFFFF
	return pooled


func describe_capture_mode(k: Node, cid: String) -> Dictionary:
	## Pure read-only classifier determining which capture mode `cid` uses (NEVER moves camera/stage!).
	var key := cid.strip_edges().to_lower()
	if k == null:
		return {"mode": "unavailable", "reason": "not_ready"}
	var stage: Variant = k.get("_interior_stage")
	var stage_active: bool = stage != null and is_instance_valid(stage) and bool(stage.get("is_active"))
	var stage_site: String = String(stage.get("site_id")) if stage_active else ""
	var stage_room: String = String(stage.get("room_id")) if stage_active else ""
	var on_harbor: bool = k.has_method("is_on_harbor") and bool(k.call("is_on_harbor"))
	var visiting_home: bool = k.has_method("is_visiting_home") and bool(k.call("is_visiting_home"))
	var on_tour: bool = k.get("mystery_tour") != null and bool(k.mystery_tour.is_active)
	var is_travel_away: bool = on_harbor or visiting_home
	var is_traveler: bool = is_travel_away and (bool(k.call("is_traveling_resident", key)) if k.has_method("is_traveling_resident") else (key == "clover"))
	var is_stay_behind: bool = is_travel_away and not is_traveler
	var away_main: bool = on_tour or is_travel_away
	var iw: Variant = k.get("indoor_world")

	# Phase 5B: Stay-behind resident on main island while another resident is at Harbor or Guest Island
	if is_stay_behind:
		if iw != null and bool(iw.is_indoors(key)):
			var sb_hid := String(iw.get_home_id(key))
			var sb_rid := String(iw.get_room_id(key))
			return {"mode": "offstage_indoor", "site": IndoorWorld.canonical_home_site_id(sb_hid), "room": sb_rid, "home_id": sb_hid}
		return {"mode": "unavailable", "reason": "outdoor_look_unavailable_during_travel", "active_site": "harbor" if on_harbor else "home_visit"}

	# Phase 5B: Active traveling resident (Clover OR non-hero) on Harbor or Guest Island
	if is_traveler:
		if stage_active:
			if is_instance_valid(k.player_actor) and k.player_actor.is_visible_in_tree():
				return {"mode": "indoor_stage_shared", "site": stage_site, "room": stage_room, "home_id": "", "actor": k.player_actor}
			return {"mode": "unavailable", "reason": "resident_not_in_scene", "active_site": stage_site}
		if is_instance_valid(k.player_actor) and k.player_actor.is_visible_in_tree():
			return {"mode": "outdoor_shared", "site": "harbor" if on_harbor else "outdoors", "room": "", "home_id": "", "actor": k.player_actor}
		return {"mode": "unavailable", "reason": "resident_not_in_scene", "active_site": "harbor" if on_harbor else "outdoors"}

	# Case A: Resident is inside ANY player_home tracked by IsleIndoorWorld!
	if (not away_main) and iw != null and bool(iw.is_indoors(key)):
		var hid := String(iw.get_home_id(key))
		var rid := String(iw.get_room_id(key))
		var site_s := IndoorWorld.canonical_home_site_id(hid)
		if stage_active and stage_site == site_s and stage_room == rid:
			var act_in: Node3D = k.player_actor if key == "clover" else (stage._indoor_npc_actors.get(key, null) as Node3D)
			if is_instance_valid(act_in) and act_in.is_visible_in_tree():
				return {"mode": "indoor_stage_shared", "site": site_s, "room": rid, "home_id": hid, "actor": act_in}
		return {"mode": "offstage_indoor", "site": site_s, "room": rid, "home_id": hid}

	# Case B: Clover in non-home interior (Cabin / Cafe / Tailor)
	if key == "clover" and stage_active:
		if is_instance_valid(k.player_actor) and k.player_actor.is_visible_in_tree():
			return {"mode": "indoor_stage_shared", "site": stage_site, "room": stage_room, "home_id": "", "actor": k.player_actor}

	# Case C: Non-hero resident currently on stage (e.g. Partner in Cabin or legacy home_visit)
	if key != "clover" and stage_active and not away_main:
		var stage_npc: Node3D = stage._indoor_npc_actors.get(key, null) as Node3D
		if is_instance_valid(stage_npc) and stage_npc.is_visible_in_tree():
			return {"mode": "indoor_stage_shared", "site": stage_site, "room": stage_room, "home_id": IndoorWorld.home_id_from_site_id(stage_site), "actor": stage_npc}

	# Case D: Resident is outdoors (either main island, tour, or harbor)
	if key != "clover" and away_main:
		var active_site_a := stage_site if stage_active else ("harbor" if on_harbor else "tour")
		return {"mode": "unavailable", "reason": "resident_not_in_scene", "active_site": active_site_a}
	var out_act: Node3D = k.player_actor if key == "clover" else (k.world_props.get_npc_actor(key) if (k.world_props != null and not on_harbor) else null)
	if not is_instance_valid(out_act):
		var active_site_u := stage_site if stage_active else ("harbor" if on_harbor else ("tour" if on_tour else "outdoors"))
		return {"mode": "unavailable", "reason": "resident_not_in_scene", "active_site": active_site_u}
	if not stage_active:
		if not out_act.is_visible_in_tree():
			return {"mode": "unavailable", "reason": "resident_not_in_scene", "active_site": "harbor" if on_harbor else ("tour" if on_tour else "outdoors")}
		var out_site := "harbor" if on_harbor else ("tour" if on_tour else "outdoors")
		return {"mode": "outdoor_shared", "site": out_site, "room": "", "home_id": "", "actor": out_act}
	# Player is indoors while `cid` is outdoors (e.g. Partner/C outdoors while Clover is in house, or Clover outdoors while viewing C's room!)
	# When Clover is outdoors while stage views another resident's home, player_actor.visible is hidden on stage
	# so Clover is never rendered inside that house, yet Clover remains outdoors.
	var clover_out_while_viewing_other: bool = (key == "clover" and not away_main and (iw == null or not bool(iw.is_indoors("clover"))) and IndoorWorld.is_player_home_site(stage_site))
	if out_act.visible or clover_out_while_viewing_other:
		return {"mode": "offstage_outdoor", "site": "outdoors", "room": "", "home_id": "", "actor": out_act}
	return {"mode": "unavailable", "reason": "resident_not_in_scene", "active_site": stage_site}


static func _default_iso_basis() -> Basis:
	return Basis(Vector3.RIGHT, deg_to_rad(-28.5)).orthonormalized()


func build_offstage_indoor_capture_scene(
	k: Node,
	cid: String,
	home_id: String,
	room_id: String,
	source_basis: Basis = Basis.IDENTITY
) -> Dictionary:
	## Builds a lightweight isolated off-stage indoor scene root (Environment + warm lights + RoomShellBuilder
	## + furniture meshes + resident actors) for `look` WITHOUT touching `k.interior_stage` or `k.camera_rig`!
	if k == null or not k.has_method("get_home_by_id"):
		return {"ok": false, "reason": "not_ready"}
	var target_home: Variant = k.call("get_home_by_id", home_id)
	if target_home == null or not target_home.rooms.has(room_id):
		return {"ok": false, "reason": "room_unavailable"}
	var iw: Variant = k.get("indoor_world")
	var prec: Dictionary = iw.get_presence(cid) as Dictionary if iw != null else {}
	var self_pos: Vector3 = prec.get("local_pos", Vector3.ZERO) as Vector3
	var spec: Dictionary = target_home.get_room_spec(room_id)
	var mask_info: Dictionary = InteriorSpecs.build_mask_info(spec)
	var room_items: Array = (target_home.rooms[room_id] as Dictionary).get("items", []) as Array
	var cat: ValleyCatalog = IndoorWorld._resolve_catalog(k)
	var loader: ValleySceneLoader = k.game.get("scene_loader") as ValleySceneLoader if k.get("game") != null else null
	var reg: ValleyCharacterRegistry = loader.character_registry if (loader != null and loader.character_registry != null) else (ValleyCharacterRegistry.get_shared(cat) if cat != null else null)

	var cap_root := Node3D.new()
	cap_root.name = "OffstageCapture_%s_%s_%s" % [cid, home_id, room_id]

	# Warm non-black Environment (strict M1 pure_black_floor == 0 compliance!)
	var w_env := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = WARM_BG_INDOOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#FFF0DC")
	env.ambient_light_energy = 0.72
	w_env.environment = env
	cap_root.add_child(w_env)

	var sun := DirectionalLight3D.new()
	sun.light_color = Color("#FFF4E0")
	sun.light_energy = 0.92
	sun.rotation_degrees = Vector3(-42.0, 28.0, 0.0)
	sun.shadow_enabled = false
	cap_root.add_child(sun)

	var fill := OmniLight3D.new()
	fill.light_color = Color("#FFE4C0")
	fill.light_energy = 0.56
	fill.position = Vector3(0.0, float(spec.get("wall_height_m", 5.2)) * 0.72, 0.25)
	fill.omni_range = maxf(float(spec.get("width_m", 10.4)), float(spec.get("depth_m", 8.0))) * 1.25
	fill.shadow_enabled = false
	cap_root.add_child(fill)

	if cat != null:
		var shell := RoomShellBuilderScript.build_room_node(spec, cat)
		if shell != null:
			cap_root.add_child(shell)

	# Placed furniture meshes in (home_id, room_id)
	var furn_nodes: Array[Dictionary] = []
	for it_v in room_items:
		if not (it_v is Dictionary):
			continue
		var it := it_v as Dictionary
		var uid := String(it.get("uid", ""))
		var iid := String(it.get("id", ""))
		var rot := int(it.get("rot", 0))
		var var_s := String(it.get("variant", ""))
		var imeta: Dictionary = (it.get("meta", {}) as Dictionary) if (it.get("meta") is Dictionary) else {}
		var pos := IndoorWorld.compute_item_local_pos(it, k.db, spec, room_items, cat)
		var layer := RoomLayout.get_item_place_layer(iid, k.db)
		var fnode: Node3D = Forge.build_item_model(iid, k.db, cat, var_s, imeta, false)
		if fnode == null:
			fnode = Node3D.new()
		fnode.name = "CapFurn_" + uid
		fnode.position = pos
		fnode.rotation_degrees.y = float(rot)
		if layer != "rug" and layer != "wall" and not fnode.has_meta("critter_2d_billboard"):
			fnode.scale = Vector3.ONE * IndoorWorld.INDOOR_FURN_SCALE
		cap_root.add_child(fnode)
		furn_nodes.append({"uid": uid, "item": it, "pos": pos})

	# Residents currently in (home_id, room_id)
	var resident_nodes: Array[Dictionary] = []
	var room_cids: Array[String] = iw.list_residents_in_room(home_id, room_id) if iw != null else [cid]
	if not room_cids.has(cid):
		room_cids.append(cid)
	for rcid in room_cids:
		var rprec: Dictionary = iw.get_presence(rcid) as Dictionary if iw != null else {}
		var rpos: Vector3 = rprec.get("local_pos", Vector3.ZERO) as Vector3
		var rface: Vector2 = rprec.get("facing_xz", Vector2(0.0, 1.0)) as Vector2
		var disp := Scene._resident_name(k, rcid)
		if reg != null:
			var ract := ValleyResidentActor.new()
			ract.name = "CapRes_" + rcid
			cap_root.add_child(ract)
			var char_rec: Dictionary = k.call("_bake_resident_indoor_record", rcid, reg) as Dictionary if k.has_method("_bake_resident_indoor_record") else {"id": rcid, "name": disp}
			ract.setup_resident_from_record(char_rec, rpos, {}, -28.5, 0.0, false)
			ract.begin_driven_control()
			var rseat: Dictionary = rprec.get("seat", {}) as Dictionary
			if not rseat.is_empty():
				ract.sit_at_socket(rseat, true)
			else:
				ract.apply_driven_motion(rpos, rface.normalized() if rface.length_squared() > 0.001 else Vector2(0.0, 1.0), 0.0, 0.0)
			var ract_k := String(rprec.get("activity", ""))
			if ract_k == "read":
				ract.set_activity_posture("reading")
				if cat != null:
					ract.equip_handheld_prop(cat, "book")
			elif ract_k in ["sleep", "rest"]:
				ract.set_activity_posture("napping")
		else:
			var proxy := Node3D.new()
			proxy.name = "CapResProxy_" + rcid
			proxy.position = rpos
			cap_root.add_child(proxy)
		resident_nodes.append({"cid": rcid, "name": disp, "pos": rpos})

	var bounds: Rect2 = mask_info.get("bounds_rect", Rect2(-5.2, -4.0, 10.4, 8.0)) as Rect2
	var cam_size := clampf(maxf(bounds.size.x / SIZE.aspect(), bounds.size.y * 0.65 + float(spec.get("wall_height_m", 5.0))), 10.0, 18.0)
	var basis := source_basis.orthonormalized() if source_basis != Basis.IDENTITY else _default_iso_basis()
	var focus := self_pos + Vector3.UP
	focus.x -= clampf(focus.x * 0.55, -cam_size * 0.4, cam_size * 0.4)
	focus.z -= clampf(focus.z * 0.55, -cam_size * 0.4, cam_size * 0.4)
	var cam_xf := Transform3D(basis, focus + basis.z * CAM_DIST_M)

	# Compute deterministic pixel markers without needing an active GPU frame!
	var markers := _project_ortho_markers(cam_xf, cam_size, self_pos, cid, furn_nodes, resident_nodes, k)

	return {
		"ok": true,
		"root": cap_root,
		"cam_transform": cam_xf,
		"cam_size": cam_size,
		"markers": markers,
		"spec": spec,
		"mask_info": mask_info,
		"focus": focus,
		"furn_count": furn_nodes.size(),
		"resident_count": resident_nodes.size(),
	}


func build_offstage_outdoor_capture_scene(
	k: Node,
	cid: String,
	out_actor: Node3D,
	source_basis: Basis = Basis.IDENTITY
) -> Dictionary:
	var self_pos := out_actor.global_position if is_instance_valid(out_actor) else Vector3.ZERO
	var cat: ValleyCatalog = IndoorWorld._resolve_catalog(k)
	var loader: ValleySceneLoader = k.game.get("scene_loader") as ValleySceneLoader if k.get("game") != null else null
	var reg: ValleyCharacterRegistry = loader.character_registry if (loader != null and loader.character_registry != null) else (ValleyCharacterRegistry.get_shared(cat) if cat != null else null)

	var cap_root := Node3D.new()
	cap_root.name = "OffstageOutdoorCapture_%s" % cid

	var w_env := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = WARM_BG_OUTDOOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#FFF4E0")
	env.ambient_light_energy = 0.78
	w_env.environment = env
	cap_root.add_child(w_env)

	var sun := DirectionalLight3D.new()
	sun.light_color = Color("#FFF5E2")
	sun.light_energy = 1.05
	sun.rotation_degrees = Vector3(-45.0, 26.0, 0.0)
	sun.shadow_enabled = false
	cap_root.add_child(sun)

	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(36.0, 36.0)
	ground.mesh = pm
	ground.position = Vector3(self_pos.x, self_pos.y - 0.02, self_pos.z)
	var gmat := StandardMaterial3D.new()
	gmat.albedo_color = Color("#88B86A")
	gmat.roughness = 0.92
	ground.material_override = gmat
	cap_root.add_child(ground)

	var resident_nodes: Array[Dictionary] = []
	var iw: Variant = k.get("indoor_world")
	var out_cids: Array[String] = [cid]
	if k.has_method("list_resident_ids"):
		for r_id in k.call("list_resident_ids"):
			var rs := String(r_id)
			if rs == cid or (iw != null and bool(iw.is_indoors(rs))):
				continue
			var oa: Node3D = k.player_actor if rs == "clover" else (k.world_props.get_npc_actor(rs) if k.world_props != null else null)
			if is_instance_valid(oa) and oa.visible and oa.global_position.distance_to(self_pos) <= Scene.VIEW_HEIGHT * 1.4:
				out_cids.append(rs)
	for rcid in out_cids:
		var oa: Node3D = k.player_actor if rcid == "clover" else (k.world_props.get_npc_actor(rcid) if k.world_props != null else null)
		var rpos := oa.global_position if is_instance_valid(oa) else self_pos
		var disp := Scene._resident_name(k, rcid)
		if reg != null:
			var ract := ValleyResidentActor.new()
			ract.name = "CapOutRes_" + rcid
			cap_root.add_child(ract)
			var char_rec: Dictionary = k.call("_bake_resident_indoor_record", rcid, reg) as Dictionary if k.has_method("_bake_resident_indoor_record") else {"id": rcid, "name": disp}
			ract.setup_resident_from_record(char_rec, rpos, {}, -28.5, 0.0, false)
			ract.begin_driven_control()
		resident_nodes.append({"cid": rcid, "name": disp, "pos": rpos})

	var cam_size := Scene.VIEW_HEIGHT
	var basis := source_basis.orthonormalized() if source_basis != Basis.IDENTITY else _default_iso_basis()
	var focus := self_pos + Vector3.UP
	var cam_xf := Transform3D(basis, focus + basis.z * CAM_DIST_M)
	var markers := _project_ortho_markers(cam_xf, cam_size, self_pos, cid, [], resident_nodes, k)
	return {
		"ok": true,
		"root": cap_root,
		"cam_transform": cam_xf,
		"cam_size": cam_size,
		"markers": markers,
		"focus": focus,
	}


static func _project_ortho_point(cam_xf: Transform3D, ortho_h: float, world_pos: Vector3) -> Vector2:
	var local := cam_xf.affine_inverse() * world_pos
	var ortho_w := ortho_h * (float(SIZE.x) / float(SIZE.y))
	var nx := local.x / maxf(ortho_w * 0.5, 0.001)
	var ny := local.y / maxf(ortho_h * 0.5, 0.001)
	return Vector2((nx * 0.5 + 0.5) * float(SIZE.x), (0.5 - ny * 0.5) * float(SIZE.y)).round()


static func _project_ortho_markers(
	cam_xf: Transform3D,
	ortho_h: float,
	self_pos: Vector3,
	cid: String,
	furn_nodes: Array[Dictionary],
	resident_nodes: Array[Dictionary],
	k: Node
) -> Array:
	var markers := []
	var rect := Rect2(Vector2.ZERO, Vector2(SIZE))
	var sp := _project_ortho_point(cam_xf, ortho_h, self_pos + Vector3.UP)
	if rect.has_point(sp):
		markers.append({"uid": cid, "x": int(sp.x), "y": int(sp.y)})
	for fn in furn_nodes:
		var fp := _project_ortho_point(cam_xf, ortho_h, (fn["pos"] as Vector3) + Vector3.UP * 0.6)
		if rect.has_point(fp):
			markers.append({"uid": String(fn["uid"]), "x": int(fp.x), "y": int(fp.y), "name": Scene.label(k, fn["item"] as Dictionary)})
	for rn in resident_nodes:
		var rcid := String(rn["cid"])
		if rcid == cid:
			continue
		var rp := _project_ortho_point(cam_xf, ortho_h, (rn["pos"] as Vector3) + Vector3.UP)
		if rect.has_point(rp):
			markers.append({"uid": rcid, "x": int(rp.x), "y": int(rp.y), "name": String(rn["name"])})
	return markers


func look(k: Node, cid: String, lease: String, params: Dictionary) -> Dictionary:
	if k == null or k.game == null:
		return {"ok": false, "reason": "render_unavailable"}
	var pre_cap := describe_capture_mode(k, cid)
	if String(pre_cap.get("mode", "")) == "unavailable" and String(pre_cap.get("reason", "")) == "outdoor_look_unavailable_during_travel":
		clear(cid)
		return {"ok": false, "reason": "outdoor_look_unavailable_during_travel", "active_site": String(pre_cap.get("active_site", "outdoors"))}
	if DisplayServer.get_name() == "headless":
		return {"ok": false, "reason": "render_unavailable"}
	var playable_ok: bool = bool(k.call("is_playable_resident", cid)) if k.has_method("is_playable_resident") else (cid in ["clover", "starter_uchi"])
	if not k.villagers.manager_only or k.onboarding.phase != "active" or not playable_ok:
		return {"ok": false, "reason": "not_resident"}

	var cap_info := describe_capture_mode(k, cid)
	var mode := String(cap_info.get("mode", "unavailable"))
	var source: Camera3D = k.game.pixel_cam
	if mode == "unavailable" or not is_instance_valid(source):
		clear(cid)
		return {"ok": false, "reason": String(cap_info.get("reason", "resident_not_in_scene")), "active_site": String(cap_info.get("active_site", "outdoors"))}

	var site := String(cap_info.get("site", "outdoors"))
	var room := String(cap_info.get("room", ""))
	var home_id := String(cap_info.get("home_id", ""))
	var now := Time.get_ticks_msec()
	var job: Dictionary = _requests.get(cid, {})
	if params.has("ticket"):
		if job.is_empty() or job.ticket != params.ticket or job.lease != lease:
			return {"ok": false, "reason": "invalid_ticket"}
		if site != job.site or room != job.room or now - job.started > 4000:
			clear(cid)
			return {"ok": false, "reason": "frame_expired"}
		if job.has("terrain") and (
			not is_instance_valid(job.terrain) or job.terrain != k.terrain_chunks
			or job.terrain.tile_map == null or job.terrain.tile_map.get_instance_id() != job.map_id
			or job.terrain.tile_map.reset_epoch != job.epoch
		):
			clear(cid)
			return {"ok": false, "reason": "frame_expired"}
		if job.has("viewport"):
			if not job.ready:
				return {"ok": false, "reason": "frame_pending", "ticket": job.ticket}
			var vp_done: SubViewport = job.get("viewport", null) as SubViewport
			var tex: ViewportTexture = vp_done.get_texture() if is_instance_valid(vp_done) else null
			var frame: Image = tex.get_image() if tex != null else null
			clear(cid)
			if frame == null or frame.is_empty():
				return {"ok": false, "reason": "render_unavailable"}
			frame.convert(Image.FORMAT_RGB8)
			return {"ok": true, "char_id": cid, "site": site, "room": room, "width": SIZE.x, "height": SIZE.y,
				"markers": job.markers, "mimeType": "image/png", "data": Marshalls.raw_to_base64(frame.save_png_to_buffer())}
	else:
		var cd_chk := check_and_mark_cooldown(cid, now)
		if not bool(cd_chk.get("ok", false)):
			return cd_chk
		clear(cid)
		job = {"ticket": _crypto.generate_random_bytes(12).hex_encode(), "started": now,
			"site": site, "room": room, "lease": lease, "ready": false, "isolated_world": mode in ["offstage_indoor", "offstage_outdoor"]}
		job.trim_after_capture = k.game.get("performance_tier") == "turbo"
		if mode == "outdoor_shared" and k.get("terrain_chunks") != null:
			job.terrain = k.terrain_chunks
			if job.terrain.tile_map == null:
				return {"ok": false, "reason": "render_unavailable"}
			job.map_id = job.terrain.tile_map.get_instance_id()
			job.epoch = job.terrain.tile_map.reset_epoch
		_requests[cid] = job
		k.get_tree().create_timer(4.5).timeout.connect(_expire.bind(cid, job.ticket), CONNECT_ONE_SHOT)

	var basis := source.global_basis.orthonormalized()

	# Case 3a/3b: Isolated World3D off-stage capture (ZERO player camera / interior_stage change!)
	if mode == "offstage_indoor" or mode == "offstage_outdoor":
		var built: Dictionary = build_offstage_indoor_capture_scene(k, cid, home_id, room, basis) if mode == "offstage_indoor" else build_offstage_outdoor_capture_scene(k, cid, cap_info.get("actor", null) as Node3D, basis)
		if not bool(built.get("ok", false)):
			clear(cid)
			return {"ok": false, "reason": String(built.get("reason", "render_unavailable"))}
		var pooled_iso := _ensure_pooled_viewport(k, cid, source, true)
		var vp_iso: SubViewport = pooled_iso["viewport"] as SubViewport
		var cam_iso: Camera3D = pooled_iso["cam"] as Camera3D
		var cap_root: Node3D = built["root"] as Node3D
		vp_iso.add_child(cap_root)
		cam_iso.size = float(built["cam_size"])
		cam_iso.global_transform = built["cam_transform"] as Transform3D
		cam_iso.make_current()
		vp_iso.render_target_update_mode = SubViewport.UPDATE_ONCE
		job.viewport = vp_iso
		job.capture_root = cap_root
		job.markers = built["markers"]
		RenderingServer.frame_post_draw.connect(func(): job.ready = true, CONNECT_ONE_SHOT)
		return {"ok": false, "reason": "frame_pending", "ticket": job.ticket}

	# Case 1 & 2: Shared World3D capture (outdoor_shared or indoor_stage_shared)
	var actor: Node3D = cap_info.get("actor", null) as Node3D
	var stage: Variant = k.get("_interior_stage")
	var stage_active: bool = (mode == "indoor_stage_shared") and stage != null and is_instance_valid(stage)
	var on_harbor: bool = k.has_method("is_on_harbor") and bool(k.call("is_on_harbor"))
	var away_main: bool = k.mystery_tour.is_active or on_harbor
	var focus := actor.global_position + Vector3.UP
	if job.has("terrain") and not job.terrain.show_capture_ground(focus, job.ticket):
		return {"ok": false, "reason": "frame_pending", "ticket": job.ticket}
	var pooled := _ensure_pooled_viewport(k, cid, source, false)
	var viewport: SubViewport = pooled["viewport"] as SubViewport
	var cam: Camera3D = pooled["cam"] as Camera3D
	cam.size = Scene.VIEW_HEIGHT
	if stage_active:
		var bounds: Rect2 = stage.current_mask_info.bounds_rect
		cam.size = clampf(maxf(bounds.size.x / SIZE.aspect(), bounds.size.y * 0.65 + float(stage.current_spec.get("wall_height_m", 5))), 10.0, 18.0)
	var base_yaw_b := Basis(Vector3.UP, basis.get_euler().y)
	if stage_active:
		focus.x -= clampf(focus.x * 0.55, -cam.size * 0.4, cam.size * 0.4)
		focus.z -= clampf(focus.z * 0.55, -cam.size * 0.4, cam.size * 0.4)
	elif not away_main:
		for pitch in [-42, -52, -60]:
			if not _blocked(k.world_props, focus, focus + basis.z * CAM_DIST_M):
				break
			basis = base_yaw_b * Basis(Vector3.RIGHT, deg_to_rad(pitch))
	cam.global_transform = Transform3D(basis, focus + basis.z * CAM_DIST_M)
	cam.make_current()
	if not stage_active and is_instance_valid(k.world_props):
		k.world_props.refresh_capture_decorations(cam)
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	var markers := []
	_mark(cam, markers, actor.global_position + Vector3.UP, cid)
	if stage_active:
		for item in stage.get_room_items():
			var node: Node3D = stage.get_furniture_node(item.uid)
			if is_instance_valid(node) and node.is_visible_in_tree():
				_mark(cam, markers, node.global_position + Vector3.UP * 0.6, item.uid, {"name": Scene.label(k, item)})
		if cid != "clover" and is_instance_valid(k.player_actor) and k.player_actor.is_visible_in_tree():
			_mark(cam, markers, k.player_actor.global_position + Vector3.UP, "clover", {"name": Scene._resident_name(k, "clover")})
		for other_in in stage._indoor_npc_actors.keys():
			if other_in == cid:
				continue
			var oact: Node3D = stage._indoor_npc_actors[other_in] as Node3D
			if is_instance_valid(oact) and oact.is_visible_in_tree():
				_mark(cam, markers, oact.global_position + Vector3.UP, String(other_in), {"name": Scene._resident_name(k, String(other_in))})
	else:
		if not away_main:
			if cid == "clover":
				for target in k.hero_life.targets(k):
					var pos: Vector3 = k.tile_map.cell_center_world(target.x, target.z)
					_mark(cam, markers, pos, target.pid, {"task": target.task})
		if not k.mystery_tour.is_active:
			var fish_tm = k._active_outdoor_map() if (on_harbor and k.has_method("_active_outdoor_map")) else k.tile_map
			for uid in k.fishing.active_shadows:
				var fish: Dictionary = k.fishing.active_shadows[uid]
				var c: Vector2i = fish_tm.world_to_cell(fish.world_pos.x, fish.world_pos.z)
				_mark(cam, markers, fish.world_pos, uid, {"kind": "fish_shadow", "water": [c.x, c.y]})
		if k.world_props != null:
			var iw_o: Variant = k.get("indoor_world")
			for other in k.world_props._npc_actors.keys() + ["clover"]:
				if iw_o != null and bool(iw_o.is_indoors(String(other))):
					continue
				var person: Node3D = k.player_actor if other == "clover" else k.world_props.get_npc_actor(other)
				if cid != other and is_instance_valid(person) and person.is_visible_in_tree():
					var other_nm: String = String(k.call("get_resident_display_name", other)) if k.has_method("get_resident_display_name") else (k.onboarding.player_name if other == "clover" else k.db.get_npc_name(other))
					_mark(cam, markers, person.global_position + Vector3.UP, other, {"name": other_nm})
	job.viewport = viewport
	job.markers = markers
	RenderingServer.frame_post_draw.connect(func(): job.ready = true, CONNECT_ONE_SHOT)
	return {"ok": false, "reason": "frame_pending", "ticket": job.ticket}


static func _blocked(props: Node, focus: Vector3, eye: Vector3) -> bool:
	if props == null or not is_instance_valid(props):
		return false
	if is_instance_valid(props._landmarks_root) and _hits_mesh(props._landmarks_root, focus, eye):
		return true
	var max_dist_sq := CAM_DIST_M * CAM_DIST_M
	for node in props._prop_nodes.values():
		if is_instance_valid(node) and node.global_position.distance_squared_to(focus) < max_dist_sq and _hits_mesh(node, focus, eye):
			return true
	return false


static func _hits_mesh(node: Node, start: Vector3, end: Vector3) -> bool:
	if node is Node3D and not node.is_visible_in_tree():
		return false
	if node is MeshInstance3D and node.mesh != null:
		var box: AABB = node.global_transform * node.get_aabb()
		return box.intersects_segment(start, end) != null
	if node is MultiMeshInstance3D:
		var mmi := node as MultiMeshInstance3D
		var mm := mmi.multimesh
		if mm != null and mm.mesh != null and mm.instance_count > 0:
			var outer_box: AABB = mmi.global_transform * mmi.get_aabb()
			if outer_box.intersects_segment(start, end) == null:
				return false
			var mesh_aabb := mm.mesh.get_aabb()
			var g_xf := mmi.global_transform
			for idx in range(mm.instance_count):
				var ibox: AABB = (g_xf * mm.get_instance_transform(idx)) * mesh_aabb
				if ibox.intersects_segment(start, end) != null:
					return true
		return false
	for child in node.get_children():
		if _hits_mesh(child, start, end):
			return true
	return false


func _expire(cid: String, ticket: String) -> void:
	if _requests.get(cid, {}).get("ticket") == ticket:
		clear(cid)


static func _mark(camera: Camera3D, markers: Array, pos: Vector3, uid: String, details := {}) -> void:
	var pixel := camera.unproject_position(pos).round()
	if Rect2(Vector2.ZERO, Vector2(SIZE)).has_point(pixel):
		markers.append({"uid": uid, "x": int(pixel.x), "y": int(pixel.y)}.merged(details))
