extends RefCounted
class_name ValleyPhysicsContract
## Mai Valley v3 (r18) · 全引擎统一 10 层物理碰撞掩码契约与 3D 空间几何查询/运动扫掠内核
## 设计目标:
##   彻底打通建筑、分层地形、程序化复合资产、3D 多层自动寻路网格 (ValleyNavGraph3D)、二头身角色运动与外部 Agent 空间推理
##   (LOS 视线 / 掩体 / 烟雾遮蔽 / 台阶攀爬 / 门缝穿行)，为战术沙盒、解谜关卡或日常社交提供零耦合底层物理基石。

const LAYER_WORLD_SOLID: int             = 1 << 0 # 1:   实体物理阻挡 (建筑墙体、悬崖立面、深水阻隔、木箱家具、双扇门门板)
const LAYER_WALL_MOUNT_HOST: int         = 1 << 1 # 2:   工作台墙挂法线吸附宿主
const LAYER_WALKABLE_SURFACE: int        = 1 << 2 # 4:   可行走与叠放表面 (地面、斜坡、阶梯、木桥桥面、可攀爬箱顶、平顶露台、桌面)
const LAYER_PASSABLE_DECOR: int          = 1 << 3 # 8:   可穿过扁平地表物 (地毯、石板贴花、A/B 包点喷漆标识 — 仅工作台拾取，零阻挡)
const LAYER_PORTAL_TRIGGER: int          = 1 << 4 # 16:  室内外传送门与门槛触发体
const LAYER_PARAMETRIC_BLDG_PICK: int    = 1 << 5 # 32:  参数化室外建筑整栋点选体
const LAYER_TERRAIN_CELL_GRID: int       = 1 << 6 # 64:  分层网格地形单元格查询体
const LAYER_ACTOR_HITBOX: int            = 1 << 7 # 128: 居民 / Agent 角色受击与点选体
const LAYER_INTERACTIVE_DEVICE: int      = 1 << 8 # 256: 具备主动功能契约的可交互资产拾取体
const LAYER_VISION_OCCLUDER_DYNAMIC: int = 1 << 9 # 512: 动态视线遮蔽体 (如战术烟雾弹 3D 像素烟云：阻断 AI 视线 LOS，但不阻挡角色穿行!)

const MASK_MOVEMENT_OBSTACLES: int = LAYER_WORLD_SOLID
const MASK_WALKABLE_GROUND: int    = LAYER_WALKABLE_SURFACE | LAYER_TERRAIN_CELL_GRID
const MASK_LOS_DEFAULT: int        = LAYER_WORLD_SOLID | LAYER_VISION_OCCLUDER_DYNAMIC


static func describe_layers() -> Dictionary:
	return {
		"1_WORLD_SOLID": LAYER_WORLD_SOLID,
		"2_WALL_MOUNT_HOST": LAYER_WALL_MOUNT_HOST,
		"4_WALKABLE_SURFACE": LAYER_WALKABLE_SURFACE,
		"8_PASSABLE_DECOR": LAYER_PASSABLE_DECOR,
		"16_PORTAL_TRIGGER": LAYER_PORTAL_TRIGGER,
		"32_PARAMETRIC_BLDG_PICK": LAYER_PARAMETRIC_BLDG_PICK,
		"64_TERRAIN_CELL_GRID": LAYER_TERRAIN_CELL_GRID,
		"128_ACTOR_HITBOX": LAYER_ACTOR_HITBOX,
		"256_INTERACTIVE_DEVICE": LAYER_INTERACTIVE_DEVICE,
		"512_VISION_OCCLUDER_DYNAMIC": LAYER_VISION_OCCLUDER_DYNAMIC
	}


static func raycast_los(
	world_3d: World3D,
	from_pos: Vector3,
	to_pos: Vector3,
	include_dynamic_occluders: bool = true,
	exclude_rids: Array[RID] = []
) -> Dictionary:
	if world_3d == null:
		return {"clear": true, "distance_m": from_pos.distance_to(to_pos) if (from_pos.is_finite() and to_pos.is_finite()) else 0.0}
	if not (from_pos.is_finite() and to_pos.is_finite()):
		return {"clear": false, "distance_m": 0.0, "blocked_by_kind": "invalid_coords", "blocked_by_uid": ""}
	var space: PhysicsDirectSpaceState3D = world_3d.direct_space_state
	var mask: int = MASK_LOS_DEFAULT if include_dynamic_occluders else LAYER_WORLD_SOLID
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from_pos, to_pos, mask)
	q.exclude = exclude_rids
	q.hit_from_inside = true
	var hit: Dictionary = space.intersect_ray(q)
	var total_d: float = snappedf(from_pos.distance_to(to_pos), 0.001)
	if hit.is_empty():
		return {
			"clear": true,
			"from": [snappedf(from_pos.x, 0.01), snappedf(from_pos.y, 0.01), snappedf(from_pos.z, 0.01)],
			"to": [snappedf(to_pos.x, 0.01), snappedf(to_pos.y, 0.01), snappedf(to_pos.z, 0.01)],
			"distance_m": total_d,
			"blocked_by_kind": "",
			"blocked_by_uid": ""
		}

	var col: Object = hit.get("collider", null)
	var hp: Vector3 = hit.get("position", to_pos)
	var hn: Vector3 = hit.get("normal", Vector3.UP)
	var b_kind: String = "world_solid"
	var b_uid: String = ""
	if col is CollisionObject3D:
		var co: CollisionObject3D = col as CollisionObject3D
		if (co.collision_layer & LAYER_VISION_OCCLUDER_DYNAMIC) != 0:
			b_kind = "vision_occluder"
		elif co.has_meta("is_cliff_wall"):
			b_kind = "terrain_cliff"
		elif co.has_meta("bldg_id"):
			b_kind = "parametric_building"
			b_uid = String(co.get_meta("bldg_id"))
		if co.has_meta("inst_uid"):
			b_uid = String(co.get_meta("inst_uid"))
		elif co.has_meta("occluder_id"):
			b_uid = String(co.get_meta("occluder_id"))
		elif b_uid.is_empty() and co.has_meta("block_id"):
			b_uid = String(co.get_meta("block_id"))

	return {
		"clear": false,
		"from": [snappedf(from_pos.x, 0.01), snappedf(from_pos.y, 0.01), snappedf(from_pos.z, 0.01)],
		"to": [snappedf(to_pos.x, 0.01), snappedf(to_pos.y, 0.01), snappedf(to_pos.z, 0.01)],
		"hit_pos": [snappedf(hp.x, 0.01), snappedf(hp.y, 0.01), snappedf(hp.z, 0.01)],
		"hit_normal": [snappedf(hn.x, 0.01), snappedf(hn.y, 0.01), snappedf(hn.z, 0.01)],
		"hit_distance_m": snappedf(from_pos.distance_to(hp), 0.001),
		"total_distance_m": total_d,
		"blocked_by_kind": b_kind,
		"blocked_by_uid": b_uid
	}


static func query_sphere_entities(
	world_3d: World3D,
	center: Vector3,
	radius_m: float,
	collision_mask: int = LAYER_WORLD_SOLID | LAYER_ACTOR_HITBOX | LAYER_INTERACTIVE_DEVICE | LAYER_VISION_OCCLUDER_DYNAMIC,
	max_results: int = 32
) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if world_3d == null or max_results <= 0 or not center.is_finite() or not is_finite(radius_m):
		return out
	var space: PhysicsDirectSpaceState3D = world_3d.direct_space_state
	var sph: SphereShape3D = SphereShape3D.new()
	sph.radius = maxf(radius_m, 0.1)
	var qp: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	qp.shape = sph
	qp.transform = Transform3D(Basis.IDENTITY, center)
	var dyn_mask: int = collision_mask & (~LAYER_WORLD_SOLID)
	var solid_part: int = collision_mask & LAYER_WORLD_SOLID
	var hits: Array[Dictionary] = []
	if dyn_mask != 0 and solid_part != 0:
		# Prioritize dynamic entities so compound terrain solid bodies cannot crowd out residents/devices.
		qp.collision_mask = dyn_mask
		hits.append_array(space.intersect_shape(qp, max_results))
		var rem: int = max_results - hits.size()
		if rem > 0:
			qp.collision_mask = solid_part
			hits.append_array(space.intersect_shape(qp, rem))
	else:
		qp.collision_mask = collision_mask
		hits = space.intersect_shape(qp, max_results)
	var seen: Dictionary = {}
	for hd in hits:
		var col: Object = hd.get("collider", null)
		if not (col is Node):
			continue
		var cn: Node = col as Node
		var key_s: String = str(cn.get_instance_id())
		var label_uid: String = cn.name
		var kind_s: String = "solid"
		if cn.has_meta("resident_actor"):
			var act: Variant = cn.get_meta("resident_actor")
			if act is Node:
				label_uid = String(act.get("char_id"))
				key_s = "actor_" + label_uid
				kind_s = "resident"
		elif cn.has_meta("inst_uid"):
			label_uid = String(cn.get_meta("inst_uid"))
			key_s = "asset_" + label_uid
			kind_s = "asset"
		elif cn.has_meta("bldg_id"):
			label_uid = String(cn.get_meta("bldg_id"))
			key_s = "bldg_" + label_uid
			kind_s = "building"
		elif cn.has_meta("occluder_id"):
			label_uid = String(cn.get_meta("occluder_id"))
			key_s = "occ_" + label_uid
			kind_s = "vision_occluder"
		if seen.has(key_s):
			continue
		seen[key_s] = true
		var wp: Vector3 = (cn as Node3D).global_position if cn is Node3D else center
		out.append({
			"kind": kind_s,
			"uid": label_uid,
			"distance_m": snappedf(center.distance_to(wp), 0.01),
			"pos": [snappedf(wp.x, 0.01), snappedf(wp.y, 0.01), snappedf(wp.z, 0.01)]
		})
	return out


static func query_walkable_height(
	world_3d: World3D,
	wx: float,
	wz: float,
	ref_y: float = 2.0,
	max_climb: float = 2.4,
	max_drop: float = 4.0,
	allow_flat_fallback: bool = true
) -> Dictionary:
	if world_3d == null:
		return {"valid": true, "y": 0.0, "is_water": false}
	if not (is_finite(wx) and is_finite(wz) and is_finite(ref_y) and is_finite(max_climb) and is_finite(max_drop)):
		return {"valid": false, "y": 0.0, "is_water": false, "surface": "invalid_coords"}
	var space: PhysicsDirectSpaceState3D = world_3d.direct_space_state
	var excluded: Array[RID] = []
	var cur_top: float = ref_y + max_climb
	var bot_y: float = ref_y - max_drop

	var on_main: bool = (OS.get_thread_caller_id() == OS.get_main_thread_id())
	var q: PhysicsRayQueryParameters3D
	if on_main:
		if _main_height_rq == null:
			_main_height_rq = PhysicsRayQueryParameters3D.new()
			_main_height_rq.collision_mask = MASK_WALKABLE_GROUND
		q = _main_height_rq
	else:
		q = PhysicsRayQueryParameters3D.new()
		q.collision_mask = MASK_WALKABLE_GROUND

	for _try_i in range(3):
		q.from = Vector3(wx, cur_top, wz)
		q.to = Vector3(wx, bot_y, wz)
		q.exclude = excluded
		var hit: Dictionary = space.intersect_ray(q)
		if hit.is_empty():
			break
		var col: Object = hit.get("collider", null)
		var hp: Vector3 = hit.get("position", Vector3(wx, 0.0, wz))
		if col is CollisionObject3D:
			excluded.append((col as CollisionObject3D).get_rid())
		if col is Node:
			var cn_chk: Node = col as Node
			if bool(cn_chk.get_meta("non_walkable_surface_host", false)):
				cur_top = hp.y - 0.08
				continue
			if (cn_chk.name == "RoofSurface" or cn_chk.name == "WingRoofSurface") and hp.y > ref_y + 1.15:
				cur_top = hp.y - 0.08
				continue
		var is_w: bool = false
		var surf_k: String = "walkable"
		if col is Node:
			var cn: Node = col as Node
			is_w = bool(cn.get_meta("is_water_cell", false))
			if cn.has_meta("block_id"):
				surf_k = String(cn.get_meta("block_id"))
			elif cn.has_meta("is_terrain_grid"):
				surf_k = "water" if is_w else "terrain_grid"
		return {
			"valid": not is_w,
			"y": snappedf(hp.y, 0.001),
			"is_water": is_w,
			"surface": surf_k
		}

	# Legacy position queries can assume a floor. Movement needs real support.
	return {"valid": allow_flat_fallback, "y": 0.0, "is_water": false, "surface": "flat_ground"}


const MAX_POOLED_CAPSULES: int = 16
static var _pooled_capsules: Dictionary = {}
static var _main_shape_qp: PhysicsShapeQueryParameters3D = null
static var _main_height_rq: PhysicsRayQueryParameters3D = null
static var _main_step_rq: PhysicsRayQueryParameters3D = null


static func clear_pools() -> void:
	_pooled_capsules.clear()
	_main_shape_qp = null
	_main_height_rq = null
	_main_step_rq = null


static func _get_pooled_capsule(radius: float, body_h: float) -> CylinderShape3D:
	var key := Vector2i(int(round(radius * 1000.0)), int(round(body_h * 1000.0)))
	if _pooled_capsules.has(key):
		return _pooled_capsules[key]
	if _pooled_capsules.size() >= MAX_POOLED_CAPSULES:
		_pooled_capsules.clear()
	var cap := CylinderShape3D.new()
	cap.radius = radius
	cap.height = body_h
	_pooled_capsules[key] = cap
	return cap

static func _is_capsule_free_at(space: PhysicsDirectSpaceState3D, foot_pos: Vector3, radius: float, height: float) -> bool:
	var body_h: float = maxf(height - 0.44, 0.65)
	var on_main: bool = (OS.get_thread_caller_id() == OS.get_main_thread_id())
	var cap: CylinderShape3D
	var qp: PhysicsShapeQueryParameters3D
	if on_main:
		cap = _get_pooled_capsule(radius, body_h)
		if _main_shape_qp == null:
			_main_shape_qp = PhysicsShapeQueryParameters3D.new()
		qp = _main_shape_qp
		qp.exclude = []
	else:
		cap = CylinderShape3D.new()
		cap.radius = radius
		cap.height = body_h
		qp = PhysicsShapeQueryParameters3D.new()
	qp.shape = cap
	qp.transform = Transform3D(Basis.IDENTITY, foot_pos + Vector3(0.0, 0.38 + body_h * 0.5, 0.0))
	qp.collision_mask = MASK_MOVEMENT_OBSTACLES
	var hits: Array[Dictionary] = space.intersect_shape(qp, 1)
	return hits.is_empty()


static func _is_waist_segment_clear(space: PhysicsDirectSpaceState3D, from_foot: Vector3, to_foot: Vector3) -> bool:
	var waist_y: float = maxf(from_foot.y, to_foot.y) + 0.85
	var p0 := Vector3(from_foot.x, waist_y, from_foot.z)
	var p1 := Vector3(to_foot.x, waist_y, to_foot.z)
	if p0.distance_squared_to(p1) < 1e-6:
		return true
	var on_main: bool = (OS.get_thread_caller_id() == OS.get_main_thread_id())
	var rq: PhysicsRayQueryParameters3D
	if on_main:
		if _main_step_rq == null:
			_main_step_rq = PhysicsRayQueryParameters3D.new()
			_main_step_rq.collision_mask = MASK_MOVEMENT_OBSTACLES
			_main_step_rq.hit_from_inside = true
		rq = _main_step_rq
	else:
		rq = PhysicsRayQueryParameters3D.new()
		rq.collision_mask = MASK_MOVEMENT_OBSTACLES
		rq.hit_from_inside = true
	rq.from = p0
	rq.to = p1
	return space.intersect_ray(rq).is_empty()


static func _sweep_actor_single_step(
	world_3d: World3D,
	space: PhysicsDirectSpaceState3D,
	from_pos: Vector3,
	delta_xz: Vector2,
	actor_radius: float,
	actor_height: float,
	max_step_up: float,
	max_drop_down: float,
	planned_y: float
) -> Dictionary:
	for cand_i in range(3):
		var dv: Vector2 = delta_xz if cand_i == 0 else (Vector2(delta_xz.x, 0.0) if cand_i == 1 else Vector2(0.0, delta_xz.y))
		if dv.length_squared() < 0.000001:
			continue
		var try_x: float = from_pos.x + dv.x
		var try_z: float = from_pos.z + dv.y
		var gh: Dictionary = query_walkable_height(world_3d, try_x, try_z, from_pos.y, max_step_up + 0.18, max_drop_down + 0.28, false)
		if not bool(gh.get("valid", false)):
			continue
		var target_y: float = float(gh.get("y", from_pos.y))
		var dy: float = target_y - from_pos.y
		if dy > max_step_up or dy < -max_drop_down:
			continue
		# Sliding along an edge must not silently change floors.
		var leaves_level := absf(dy) > 0.24 and absf(planned_y - from_pos.y) < 0.16 and absf(planned_y - target_y) > 0.22
		var cand_foot: Vector3 = Vector3(try_x, target_y, try_z)
		var seg_ok: bool = _is_waist_segment_clear(space, from_pos, cand_foot)
		if leaves_level or not seg_ok or not _is_capsule_free_at(space, cand_foot, actor_radius, actor_height):
			# At a solid step the cylinder touches the riser before its centre
			# reaches the tread. Require actual toe/heel support at the planned
			# height, and recheck the full body there. Never climb a plain wall.
			if not is_finite(planned_y):
				continue
			var stepping_up := planned_y - target_y > 0.10
			if not stepping_up and from_pos.y - target_y <= 0.10:
				continue
			var offset := dv.normalized() * (actor_radius + 0.01) * (1.0 if stepping_up else -1.0)
			var support := query_walkable_height(world_3d, try_x + offset.x, try_z + offset.y,
				from_pos.y, max_step_up + 0.18, max_drop_down + 0.28, false)
			var top := float(support.y)
			if not support.valid or top <= target_y or top - from_pos.y > max_step_up or top - from_pos.y < -max_drop_down:
				continue
			if absf(top - (planned_y if stepping_up else from_pos.y)) > 0.10:
				continue
			cand_foot.y = top
			if not _is_waist_segment_clear(space, from_pos, cand_foot) or not _is_capsule_free_at(space, cand_foot, actor_radius, actor_height):
				continue
			dy = top - from_pos.y
		return {
			"pos": cand_foot,
			"blocked": cand_i > 0,
			"stepped_up": dy > 0.08
		}

	return {"pos": from_pos, "blocked": true, "stepped_up": false}


static func sweep_actor_step_move(
	world_3d: World3D,
	from_pos: Vector3,
	delta_xz: Vector2,
	actor_radius: float = 0.25,
	actor_height: float = 1.76,
	max_step_up: float = 0.72,
	max_drop_down: float = 0.96,
	planned_y: float = INF
) -> Dictionary:
	if not from_pos.is_finite():
		return {"pos": Vector3.ZERO, "blocked": true, "stepped_up": false}
	if not (is_finite(delta_xz.x) and is_finite(delta_xz.y)):
		return {"pos": from_pos, "blocked": true, "stepped_up": false}
	if world_3d == null or delta_xz.length_squared() < 0.000001:
		return {"pos": from_pos, "blocked": false, "stepped_up": false}
	var space: PhysicsDirectSpaceState3D = world_3d.direct_space_state
	var dist: float = delta_xz.length()
	var step_lim: float = maxf(actor_radius * 0.85, 0.15)
	if dist <= step_lim:
		return _sweep_actor_single_step(world_3d, space, from_pos, delta_xz, actor_radius, actor_height, max_step_up, max_drop_down, planned_y)

	var sub_steps: int = clampi(int(ceilf(dist / step_lim)), 2, 8)
	var sub_delta: Vector2 = delta_xz / float(sub_steps)
	var cur_pos: Vector3 = from_pos
	var any_blocked: bool = false
	var any_stepped_up: bool = false
	for _si in range(sub_steps):
		var sr: Dictionary = _sweep_actor_single_step(world_3d, space, cur_pos, sub_delta, actor_radius, actor_height, max_step_up, max_drop_down, planned_y)
		var next_p: Vector3 = sr["pos"] as Vector3
		if bool(sr.get("stepped_up", false)):
			any_stepped_up = true
		if bool(sr.get("blocked", false)):
			any_blocked = true
		if next_p.distance_squared_to(cur_pos) < 1e-8:
			any_blocked = true
			break
		cur_pos = next_p
	return {"pos": cur_pos, "blocked": any_blocked, "stepped_up": any_stepped_up}
