extends RefCounted
class_name IslePartnerStroll
## Partner Guided Island Stroll ("带你走一走").
## Pure runtime coordinator (0 extra IsleSave v9 modules; one-time twig top-up flag
## persisted cleanly in tile_map.landmarks["partner_stroll_twig_topup_done"] = true).

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleTreesScript = preload("res://scripts/isle/activities/isle_trees.gd")
const IsleVillagersScript = preload("res://scripts/isle/social/isle_villagers.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")

const HERO := "clover"
const MANAGER := "starter_uchi"
const HOLD_ID := "partner_stroll"
const TWIG_TOPUP_LANDMARK := "partner_stroll_twig_topup_done"

const STEP_NONE := ""
const STEP_TRAIL := "trail_follow"
const STEP_TREE := "fruit_tree"
const STEP_WORKBENCH := "plaza_workbench"
const STEP_WATERSIDE := "waterside_cast"
const STEP_FINALE := "homestead_finale"

const ROD_IDS: Array[String] = ["tool_flimsy_rod", "tool_rod", "tool_golden_rod"]

# Exact verbatim authored copy lines (verified against M6 & bubble glyph atlas)
const CHOICE_STROLL_START := "带我四处走走"
const BUBBLE_START_INDOOR := "好呀，我们到门外顺着小路走走！"
const DLG_ACTIVE_INTRO := "走累了吗？前面还有好玩的地方，想接着逛还是先停在这儿？"
const CHOICE_STROLL_REMIND := "接下来去哪儿？"
const CHOICE_STROLL_STOP := "先逛到这儿吧"
const BUBBLE_STOP_CANCEL := "好呀，你先自在逛逛，想接着走随时叫我～"

const BUBBLE_TRAIL_START_ARRIVAL := "这边走，我先带你顺着小路逛一圈～"
const BUBBLE_TRAIL_START_REPLAY := "好呀，跟我顺着小路走一圈透透气～"
const BUBBLE_TRAIL_ARRIVED := "点我旁边的地面 [左键] 跟上来吧，按 [WASD] 或转 [滚轮] 也能挪镜头看风景～"
const BUBBLE_TRAIL_IDLE := "不着急，四处看看风景，点我旁边的地面 [左键] 走过来就行～"
const WHISPER_TRAIL := "点搭档身旁地面 [左键] 跟上，按 [WASD] 可自由挪镜头"

const BUBBLE_TREE_TRANSITION := "走，前面树上有好东西！"
const BUBBLE_TREE_RIPE_FMT := "这棵%s树熟啦，走近点 [左键] 摇两下试试！"
const BUBBLE_TREE_NONFRUIT := "走近点 [左键] 摇摇这棵树，掉下的树枝正好有用！"
const BUBBLE_TREE_SHAKEN := "掉下来啦！再点 [左键] 把地上的收获捡起来吧～"
const BUBBLE_TREE_NONE_FALLBACK := "今天树上的果子都收完啦，我们直接去红砖广场看看！"
const WHISPER_TREE_BEFORE := "走近果树点 [左键] 摇晃，捡起果子或树枝"
const WHISPER_TREE_AFTER := "点 [左键] 捡起地上掉落的果子或树枝"

const BUBBLE_WB_TRANSITION := "收获不错！跟我去前面的红砖广场～"
const BUBBLE_WB_TWIG_TOPUP := "我顺路也捡了几根树枝给你凑齐啦，点 [左键] 用木工台做根简陋钓竿吧！"
const BUBBLE_WB_NEED_ROD := "广场的木工台随时能用，点 [左键] 做根简陋钓竿试试吧！"
const BUBBLE_WB_HAS_ROD := "木工台平时随时能做新家伙～看你带着鱼竿啦，去水边试试！"
const WHISPER_WB_NEED_ROD := "点 [左键] 使用广场木工台，制作简陋钓竿"
const WHISPER_WB_HAS_ROD := "到红砖广场木工台旁找搭档"

const BUBBLE_WATER_TRANSITION := "手艺真利落！跟我去水边试试新家伙～"
const BUBBLE_WATER_EQUIP_ROD := "到水边啦，按 [T] 选出鱼竿拿在手里吧～"
const BUBBLE_WATER_HOLD_ROD := "对！朝水面按住 [左键] 蓄力，松手就能把浮标甩出去～"
const BUBBLE_WATER_FALLBACK_TOOL := "按 [T] 把刚做的工具拿在手里挥两下试试吧～"
const BUBBLE_WATER_FALLBACK_DONE := "拿在手里真顺手！走，我们回广场吧～"
const BUBBLE_WATER_CAST := "这一竿甩得真漂亮！等鱼影拉沉浮标，点 [左键] 就能收竿～"
const BUBBLE_WATER_CAUGHT := "哇，真钓上来啦！太厉害了！走，我们回广场吧～"
const BUBBLE_WATER_REEL_MISS := "手感已经摸熟啦，下次准能钓上大家伙！回广场吧～"
const WHISPER_WATER_EQUIP_ROD := "按 [T] 打开工具环，拿出鱼竿"
const WHISPER_WATER_HOLD_ROD := "朝水面按住 [左键] 蓄力，松手抛出一竿"
const WHISPER_WATER_CASTING := "等浮标沉水点 [左键] 收竿，或随时继续散步"
const WHISPER_WATER_FALLBACK := "按 [T] 打开工具环，拿出刚做的工具"

const WHISPER_FINALE := "跟搭档回到广场"
const DLG_FINALE_BOTH := "这一圈走下来就熟啦！按 [Tab] 打开口袋能帮我的小屋和你的帐篷挑地方安家；按 [P] 打开掌机能看生活印记，也能切到桌宠让我们在桌面上陪你忙别的事。"
const DLG_FINALE_CABIN := "这一圈走下来就熟啦！按 [Tab] 打开口袋随时能给我的小屋挑地方；按 [P] 打开掌机还能看生活印记，或切到桌宠在桌面上陪你。"
const DLG_FINALE_TENT := "这一圈走下来就熟啦！按 [Tab] 打开口袋挑块顺眼的草坪就能搭帐篷；按 [P] 打开掌机还能看生活印记，或切到桌宠在桌面上陪你。"
const DLG_FINALE_AGENT_INVITE := "对了，你也可以用常用的 Coding Agent（如 WorkBuddy、Claude Code、Codex）连上我或主角；点下面复制说明发给它就能连上，不连也没关系～"
const DLG_FINALE_SETTLED_AGENT_INVITE := "走一圈真惬意呀～你也可以用常用的 Coding Agent（如 WorkBuddy、Claude Code、Codex）连上我或主角，点下面复制说明发给它就能自动连上！"
const CHOICE_PLACE_CABIN := "现在帮小屋挑个地方"
const CHOICE_PITCH_TENT := "现在挑块草地搭帐篷"
const CHOICE_COPY_PARTNER_AGENT := "复制搭档接入说明"
const CHOICE_COPY_HERO_AGENT := "复制主角接入说明"
const CHOICE_FINISH_FREE := "好嘞，我自己慢慢逛"
const TOAST_COPIED_PARTNER_AGENT := "已复制搭档接入说明，发给你的 Agent 即可"
const TOAST_COPIED_HERO_AGENT := "已复制主角接入说明，发给你的 Agent 即可"
const BUBBLE_COPIED_AGENT := "接入说明复制好啦，直接发给你的 Agent 就行～"
const BUBBLE_FINALE_FREE := "好嘞，有事随时找我聊！"
const BUBBLE_FINALE_SETTLED := "沿着岛上走一圈真惬意呀～那我先去忙啦，想散步随时叫我！"

var _active: bool = false
var _step: String = STEP_NONE
var _from_arrival: bool = false
var _claim_gen: int = -1
var _plan: Dictionary = {}
var _hud_whisper: String = ""
var _hero_start_world: Vector3 = Vector3.ZERO

var _partner_goal_cell: Vector2i = Vector2i(-1, -1)
var _partner_goal_world: Vector3 = Vector3.ZERO
var _walking_to_goal: bool = false
var _walk_elapsed: float = 0.0
var _walk_retried: bool = false
var _step_arrived: bool = false

var _wait_timer: float = 0.0
var _reminded_idle: bool = false
var _tree_shaken: bool = false
var _wb_prompted: bool = false
var _wb_already_had_rod: bool = false
var _waterside_prompted_equip: bool = false
var _waterside_prompted_cast: bool = false
var _cast_happened: bool = false
var _cast_wait_t: float = 0.0
var _reel_done: bool = false

var _pending_next_step: String = STEP_NONE
var _transition_timer: float = 0.0


func is_active() -> bool:
	return _active


func get_step() -> String:
	return _step


func get_plan() -> Dictionary:
	return _plan.duplicate(true)


func get_hud_whisper_text() -> String:
	if not _active:
		return ""
	return _hud_whisper


func reset_runtime(k: Node = null) -> void:
	if _active and k != null:
		stop(k, "reset", false)
		return
	_clear_state()


func _clear_state() -> void:
	_active = false
	_step = STEP_NONE
	_from_arrival = false
	_claim_gen = -1
	_plan.clear()
	_hud_whisper = ""
	_hero_start_world = Vector3.ZERO
	_partner_goal_cell = Vector2i(-1, -1)
	_partner_goal_world = Vector3.ZERO
	_walking_to_goal = false
	_walk_elapsed = 0.0
	_walk_retried = false
	_step_arrived = false
	_wait_timer = 0.0
	_reminded_idle = false
	_tree_shaken = false
	_wb_prompted = false
	_wb_already_had_rod = false
	_waterside_prompted_equip = false
	_waterside_prompted_cast = false
	_cast_happened = false
	_cast_wait_t = 0.0
	_reel_done = false
	_pending_next_step = STEP_NONE
	_transition_timer = 0.0


static func _xz_dist(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


static func _cell_dist(a: Vector2i, b: Vector2i) -> float:
	return Vector2(float(a.x - b.x), float(a.y - b.y)).length()


static func _hero_owns_rod(k: Node) -> bool:
	if k == null or k.get("pockets") == null:
		return false
	var pk: Variant = k.pockets
	for rid in ROD_IDS:
		if int(pk.call("count_item", rid)) > 0:
			return true
	return false


static func _hero_holding_rod(k: Node) -> bool:
	if k == null or k.get("pockets") == null:
		return false
	var eq: Dictionary = k.pockets.call("get_equipped_item") as Dictionary
	var iid: String = String(eq.get("id", ""))
	return ROD_IDS.has(iid)


static func _has_any_agent_experience(k: Node) -> bool:
	if k == null:
		return false
	if k.has_method("is_resident_ai_online_fast"):
		if bool(k.call("is_resident_ai_online_fast", HERO)) or bool(k.call("is_resident_ai_online_fast", MANAGER)):
			return true
	var rg: Object = k.get("_resident_gateway") as Object
	if rg != null and is_instance_valid(rg):
		var rids: Array[String] = [HERO, MANAGER]
		for rid: String in rids:
			if (
				(rg.has_method("has_credential") and bool(rg.call("has_credential", rid)))
				or (rg.has_method("is_agent_online") and bool(rg.call("is_agent_online", rid)))
				or (rg.has_method("is_resident_ai_online") and bool(rg.call("is_resident_ai_online", rid)))
				or (rg.has_method("has_companion_credential") and bool(rg.call("has_companion_credential", rid)))
			):
				return true
	var mb: Object = k.get("_maibot_companion") as Object
	if mb != null and is_instance_valid(mb) and mb.has_method("is_ready") and bool(mb.call("is_ready")):
		return true
	return false


static func _get_partner_actor(k: Node) -> ValleyResidentActor:
	if k == null or k.get("world_props") == null:
		return null
	if k.world_props.has_method("get_npc_actor"):
		var a_v: Variant = k.world_props.call("get_npc_actor", MANAGER)
		if is_instance_valid(a_v) and a_v is ValleyResidentActor:
			return a_v as ValleyResidentActor
	return null


static func _has_other_adjacent_walkable(nav: Variant, focal_c: Vector2i, exclude_c: Vector2i, focal_w: int = 1, focal_h: int = 1) -> bool:
	for dz in range(-1, focal_h + 1):
		for dx in range(-1, focal_w + 1):
			if dx >= 0 and dx < focal_w and dz >= 0 and dz < focal_h:
				continue
			var cx: int = focal_c.x + dx
			var cz: int = focal_c.y + dz
			var c := Vector2i(cx, cz)
			if c == exclude_c:
				continue
			if not IsleTileMapScript.in_bounds(cx, cz):
				continue
			if bool(nav.call("is_walkable", cx, cz)):
				return true
	return false


static func _has_south_canopy_occlusion(tm: IsleTileMapScript, cx: int, cz: int) -> bool:
	for dz_s in [1, 2, 3, 4]:
		for dx_s in [-1, 0, 1]:
			if absi(dx_s) == 1 and dz_s >= 3:
				continue
			var p_s: Dictionary = tm.get_placement_at(cx + dx_s, cz + dz_s)
			if not p_s.is_empty() and IsleTreesScript.is_tree_kind(String(p_s.get("kind", ""))):
				return true
	return false


static func _pick_lateral_stand_cell(
	tm: IsleTileMapScript,
	nav: Variant,
	from_c: Vector2i,
	focal_c: Vector2i,
	forbidden: Dictionary = {},
	require_other_adj: bool = true,
	focal_w: int = 1,
	focal_h: int = 1
) -> Vector2i:
	var cands: Array[Dictionary] = []
	var base_h: int = tm.get_height(focal_c.x, focal_c.y)
	for dz in range(-3, focal_h + 3):
		for dx in range(-3, focal_w + 3):
			if dx >= 0 and dx < focal_w and dz >= 0 and dz < focal_h:
				continue
			var cx: int = focal_c.x + dx
			var cz: int = focal_c.y + dz
			var c := Vector2i(cx, cz)
			if not tm.in_bounds(cx, cz):
				continue
			if forbidden.has(c):
				continue
			if not bool(nav.call("is_walkable", cx, cz)):
				continue
			var dist_x: int = 0
			if cx < focal_c.x:
				dist_x = focal_c.x - cx
			elif cx >= focal_c.x + focal_w:
				dist_x = cx - (focal_c.x + focal_w - 1)
			var dist_z: int = 0
			if cz < focal_c.y:
				dist_z = focal_c.y - cz
			elif cz >= focal_c.y + focal_h:
				dist_z = cz - (focal_c.y + focal_h - 1)
			var cheb: int = maxi(dist_x, dist_z)
			if cheb < 1 or cheb > 3:
				continue
			if require_other_adj and not _has_other_adjacent_walkable(nav, focal_c, c, focal_w, focal_h):
				continue
			var lat_ok: bool = (absi(cx - focal_c.x) >= 1) and (cx < focal_c.x or cx >= focal_c.x + focal_w)
			var south_ok: bool = cz >= focal_c.y - 1
			var same_h: bool = tm.get_height(cx, cz) == base_h
			var front_pen: float = 0.0
			if focal_w >= 2 and cz == focal_c.y + focal_h and cx >= focal_c.x and cx < focal_c.x + focal_w:
				front_pen = 30.0
			var score: float = float(dist_x + dist_z) * 2.0 + front_pen
			if not lat_ok:
				score += 100.0
			if not south_ok:
				score += 18.0
			if not same_h:
				score += 12.0
			if cz == focal_c.y or cz == focal_c.y + focal_h:
				score -= 1.5
			if _has_south_canopy_occlusion(tm, cx, cz):
				score += 22.0
			cands.append({"cell": c, "score": score})
	cands.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["score"]) < float(b["score"])
	)
	for entry in cands:
		var cand_c: Vector2i = entry["cell"] as Vector2i
		var pr: Dictionary = nav.call("find_path_cells", from_c, cand_c) as Dictionary
		if bool(pr.get("ok", false)):
			return cand_c
	return Vector2i(-1, -1)


static func _find_nearest_walkable(tm: IsleTileMapScript, nav: Variant, origin: Vector2i, max_r: int = 8) -> Vector2i:
	if tm.in_bounds(origin.x, origin.y) and bool(nav.call("is_walkable", origin.x, origin.y)):
		return origin
	for r in range(1, max_r + 1):
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if absi(dx) != r and absi(dz) != r:
					continue
				var cx: int = origin.x + dx
				var cz: int = origin.y + dz
				if tm.in_bounds(cx, cz) and bool(nav.call("is_walkable", cx, cz)):
					return Vector2i(cx, cz)
	return Vector2i(-1, -1)


static func _is_open_water_cell(tm: IsleTileMapScript, cx: int, cz: int) -> bool:
	if not tm.in_bounds(cx, cz):
		return false
	if tm.is_bridge_cell(cx, cz):
		return false
	var g: int = tm.get_ground(cx, cz)
	return g == IsleTileMapScript.Ground.RIVER or g == IsleTileMapScript.Ground.POND or g == IsleTileMapScript.Ground.SEA


static func resolve_route_plan(k: Node) -> Dictionary:
	var empty_res := {"ok": false}
	if k == null or k.get("tile_map") == null or k.get("tile_nav") == null:
		return empty_res
	var tm: IsleTileMapScript = k.tile_map as IsleTileMapScript
	var nav: Variant = k.tile_nav
	var trees: Variant = k.get("trees")
	var db: Variant = k.get("db")
	var po: Vector2i = tm.get_plaza_origin()
	var raw_hero_c: Vector2i = k.call("get_player_cell") as Vector2i if k.has_method("get_player_cell") else (po + Vector2i(2, 4))
	var hero_c: Vector2i = _find_nearest_walkable(tm, nav, raw_hero_c, 6)
	if hero_c.x < 0:
		hero_c = _find_nearest_walkable(tm, nav, po + Vector2i(2, 4), 10)
	if hero_c.x < 0:
		return empty_res

	# 1. Fruit / safe shakeable tree selection
	var tree_cands: Array[Dictionary] = []
	if trees != null:
		var wasp_map: Dictionary = trees.get("daily_wasp_trees") as Dictionary if (trees.get("daily_wasp_trees") is Dictionary) else {}
		for pid_k in tm.placements.keys():
			var pid: String = String(pid_k)
			var p: Dictionary = tm.placements[pid_k] as Dictionary
			var kind_s: String = String(p.get("kind", ""))
			if not IsleTreesScript.is_tree_kind(kind_s):
				continue
			if int(p.get("growth_stage", 4)) < 4:
				continue
			if int(trees.call("remaining_tree_shakes", pid)) <= 0:
				continue
			if wasp_map.has(pid):
				continue
			var tcx: int = int(p.get("cx", -1))
			var tcz: int = int(p.get("cz", -1))
			var drops: Array[Vector2i] = trees.call("find_free_drop_cells", tcx, tcz, 2) as Array[Vector2i]
			if drops.is_empty():
				continue
			var is_ripe_fruit: bool = IsleTreesScript.is_fruit_tree(p) and int(p.get("fruit_count", 0)) > 0
			var fid_s: String = String(p.get("fruit_id", "")) if is_ripe_fruit else ""
			var is_palm: bool = (kind_s == "palm_tree") or (fid_s == "fruit_coconut")
			var tc := Vector2i(tcx, tcz)
			var d_hero: float = _cell_dist(hero_c, tc)
			var score: float = d_hero + 0.65 * _cell_dist(po + Vector2i(3, 3), tc)
			if not is_ripe_fruit:
				score += 500.0
			if is_palm:
				score += 85.0
			if d_hero < 6.5:
				score += (6.5 - d_hero) * 8.0
			if _has_south_canopy_occlusion(tm, tcx, tcz + 1):
				score += 14.0
			tree_cands.append({
				"pid": pid,
				"cell": tc,
				"is_fruit": is_ripe_fruit,
				"fruit_id": fid_s,
				"drops": drops,
				"score": score,
			})
	tree_cands.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["score"]) < float(b["score"])
	)
	var chosen_tree_pid: String = ""
	var chosen_tree_cell := Vector2i(-1, -1)
	var chosen_tree_fruit_id: String = ""
	var chosen_tree_is_fruit: bool = false
	var chosen_tree_partner := Vector2i(-1, -1)
	var tried_trees: int = 0
	for tc_d in tree_cands:
		if tried_trees >= 18:
			break
		tried_trees += 1
		var t_cell: Vector2i = tc_d["cell"] as Vector2i
		var drops_arr: Array[Vector2i] = tc_d["drops"] as Array[Vector2i]
		var forb: Dictionary = {}
		if drops_arr.size() == 1:
			forb[drops_arr[0]] = true
		var p_stand: Vector2i = _pick_lateral_stand_cell(tm, nav, hero_c, t_cell, forb, true, 1, 1)
		if p_stand.x >= 0:
			chosen_tree_pid = String(tc_d["pid"])
			chosen_tree_cell = t_cell
			chosen_tree_fruit_id = String(tc_d["fruit_id"])
			chosen_tree_is_fruit = bool(tc_d["is_fruit"])
			chosen_tree_partner = p_stand
			break

	# 2. Plaza workbench target
	var wb_pid: String = ""
	var wb_cell: Vector2i = po + Vector2i(3, 3)
	var wb_w: int = 1
	var wb_h: int = 1
	if tm.placements.has("plaza_workbench"):
		var wbp: Dictionary = tm.placements["plaza_workbench"] as Dictionary
		wb_pid = "plaza_workbench"
		wb_cell = Vector2i(int(wbp.get("cx", po.x + 4)), int(wbp.get("cz", po.y + 2)))
		wb_w = maxi(1, int(wbp.get("w", 2)))
		wb_h = maxi(1, int(wbp.get("h", 1)))
	else:
		var best_wb_d: float = INF
		for pid_k in tm.placements.keys():
			var p: Dictionary = tm.placements[pid_k] as Dictionary
			var iid: String = String(p.get("item_id", ""))
			var is_wb: bool = (iid == "furn_diy_workbench") or (db != null and bool(db.call("item_has_tag", iid, "workbench")))
			if not is_wb:
				continue
			var wc := Vector2i(int(p.get("cx", -1)), int(p.get("cz", -1)))
			var dd: float = _cell_dist(po + Vector2i(3, 3), wc)
			if dd < best_wb_d:
				best_wb_d = dd
				wb_pid = String(pid_k)
				wb_cell = wc
				wb_w = maxi(1, int(p.get("w", 1)))
				wb_h = maxi(1, int(p.get("h", 1)))
	var wb_from: Vector2i = chosen_tree_partner if chosen_tree_partner.x >= 0 else hero_c
	var wb_partner: Vector2i = _pick_lateral_stand_cell(tm, nav, wb_from, wb_cell, {}, true, wb_w, wb_h)
	if wb_partner.x < 0:
		wb_partner = _pick_lateral_stand_cell(tm, nav, hero_c, wb_cell, {}, true, wb_w, wb_h)
	if wb_partner.x < 0:
		wb_partner = _find_nearest_walkable(tm, nav, po + Vector2i(2, 3), 8)

	# 3. Trail follow waypoint
	var trail_dest: Vector2i = chosen_tree_partner if chosen_tree_partner.x >= 0 else wb_partner
	var trail_cell := Vector2i(-1, -1)
	if trail_dest.x >= 0:
		var path_r: Dictionary = nav.call("find_path_cells", hero_c, trail_dest) as Dictionary
		var p_cells: Array = path_r.get("cells", []) as Array
		if bool(path_r.get("ok", false)) and p_cells.size() >= 8:
			var idx_t: int = clampi(int(round(float(p_cells.size()) * 0.48)), 6, mini(11, p_cells.size() - 2))
			var cand_t: Vector2i = p_cells[idx_t] as Vector2i
			if _cell_dist(hero_c, cand_t) < 5.2 and p_cells.size() - 2 > idx_t:
				idx_t = mini(p_cells.size() - 2, idx_t + 2)
				cand_t = p_cells[idx_t] as Vector2i
			if absi(cand_t.x - hero_c.x) < 1:
				for alt_dx in [1, -1, 2, -2]:
					var alt_c := Vector2i(cand_t.x + alt_dx, cand_t.y)
					if tm.in_bounds(alt_c.x, alt_c.y) and bool(nav.call("is_walkable", alt_c.x, alt_c.y)):
						var ar: Dictionary = nav.call("find_path_cells", hero_c, alt_c) as Dictionary
						if bool(ar.get("ok", false)):
							cand_t = alt_c
							break
			trail_cell = cand_t
	if trail_cell.x < 0:
		var scenic_cands: Array[Dictionary] = []
		for dz in range(-8, 9):
			for dx in range(-8, 9):
				var cx: int = hero_c.x + dx
				var cz: int = hero_c.y + dz
				if not tm.in_bounds(cx, cz):
					continue
				if not bool(nav.call("is_walkable", cx, cz)):
					continue
				var d_eu: float = Vector2(float(dx), float(dz)).length()
				if d_eu < 5.5 or d_eu > 9.0:
					continue
				var sc_s: float = absf(d_eu - 6.2) * 3.0
				if absi(dx) < 1:
					sc_s += 50.0
				if dz < -2:
					sc_s += 8.0
				if tm.get_path_kind(cx, cz) != IsleTileMapScript.PathKind.NONE or tm.get_ground(cx, cz) == IsleTileMapScript.Ground.PLAZA:
					sc_s -= 3.0
				scenic_cands.append({"cell": Vector2i(cx, cz), "score": sc_s})
		scenic_cands.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return float(a["score"]) < float(b["score"])
		)
		var tried_s: int = 0
		for sc_d in scenic_cands:
			if tried_s >= 16:
				break
			tried_s += 1
			var sc_c: Vector2i = sc_d["cell"] as Vector2i
			var sr: Dictionary = nav.call("find_path_cells", hero_c, sc_c) as Dictionary
			if bool(sr.get("ok", false)):
				trail_cell = sc_c
				break
	if trail_cell.x < 0:
		for off_v in [Vector2i(2, 0), Vector2i(-2, 0), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, 0), Vector2i(-1, 0)]:
			var off: Vector2i = off_v as Vector2i
			var fc: Vector2i = hero_c + off
			if tm.in_bounds(fc.x, fc.y) and bool(nav.call("is_walkable", fc.x, fc.y)):
				var fr: Dictionary = nav.call("find_path_cells", hero_c, fc) as Dictionary
				if bool(fr.get("ok", false)):
					trail_cell = fc
					break

	# 4. Waterside cast spot (Hero cast shore + adjacent/nearby Partner stand with |Δx| >= 1)
	var ws_hero := Vector2i(-1, -1)
	var ws_water := Vector2i(-1, -1)
	var ws_partner := Vector2i(-1, -1)
	var ws_from: Vector2i = wb_partner if wb_partner.x >= 0 else hero_c
	var ws_anchor: Vector2i = po + Vector2i(3, 3)
	var ws_dirs: Array[Vector2i] = [Vector2i(0, 1), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, -1)]
	var ws_cands: Array[Dictionary] = []
	for search_r in [32, 48]:
		ws_cands.clear()
		var x0: int = maxi(2, ws_anchor.x - search_r)
		var x1: int = mini(IsleTileMapScript.WIDTH - 3, ws_anchor.x + search_r)
		var z0: int = maxi(2, ws_anchor.y - search_r)
		var z1: int = mini(IsleTileMapScript.HEIGHT - 3, ws_anchor.y + search_r)
		for cz in range(z0, z1 + 1):
			for cx in range(x0, x1 + 1):
				var dc: float = _cell_dist(ws_anchor, Vector2i(cx, cz))
				if dc < 2.0 or dc > float(search_r):
					continue
				if not bool(nav.call("is_walkable", cx, cz)):
					continue
				if tm.is_bridge_cell(cx, cz):
					continue
				if not tm.get_any_placement_at(cx, cz).is_empty():
					continue
				var best_w := Vector2i(-1, -1)
				var best_dir_pen: float = 99.0
				for d in ws_dirs:
					var w1: Vector2i = Vector2i(cx, cz) + d
					var w2: Vector2i = w1 + d
					if _is_open_water_cell(tm, w1.x, w1.y) and _is_open_water_cell(tm, w2.x, w2.y):
						var pen: float = 0.0 if d == Vector2i(0, 1) else (2.0 if d.y == 0 else 6.0)
						var wg: int = tm.get_ground(w1.x, w1.y)
						if wg == IsleTileMapScript.Ground.SEA:
							pen += 4.0
						if pen < best_dir_pen:
							best_dir_pen = pen
							best_w = w1
				if best_w.x >= 0:
					var canopy_pen: float = 26.0 if _has_south_canopy_occlusion(tm, cx, cz) else 0.0
					ws_cands.append({
						"cell": Vector2i(cx, cz),
						"water": best_w,
						"score": dc + best_dir_pen + canopy_pen,
					})
		ws_cands.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return float(a["score"]) < float(b["score"])
		)
		var tried_ws: int = 0
		for wsc in ws_cands:
			if tried_ws >= 36:
				break
			tried_ws += 1
			var hc: Vector2i = wsc["cell"] as Vector2i
			var hpr: Dictionary = nav.call("find_path_cells", ws_from, hc) as Dictionary
			if not bool(hpr.get("ok", false)):
				continue
			# Find Partner stand cell 1..2 tiles from hc with |Δx| >= 1 preferred
			var pc_cands: Array[Dictionary] = []
			for pdz in range(-2, 3):
				for pdx in range(-2, 3):
					if pdx == 0 and pdz == 0:
						continue
					var pcx: int = hc.x + pdx
					var pcz: int = hc.y + pdz
					if not tm.in_bounds(pcx, pcz) or not bool(nav.call("is_walkable", pcx, pcz)):
						continue
					var md: int = absi(pdx) + absi(pdz)
					if md < 1 or md > 3:
						continue
					var psc: float = float(md) * 2.0
					if absi(pdx) < 1:
						psc += 80.0
					if pdz < -1:
						psc += 14.0
					if tm.get_height(pcx, pcz) != tm.get_height(hc.x, hc.y):
						psc += 12.0
					if _has_south_canopy_occlusion(tm, pcx, pcz):
						psc += 24.0
					pc_cands.append({"cell": Vector2i(pcx, pcz), "score": psc})
			pc_cands.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
				return float(a["score"]) < float(b["score"])
			)
			for pcd in pc_cands:
				var pcc: Vector2i = pcd["cell"] as Vector2i
				var ppr: Dictionary = nav.call("find_path_cells", ws_from, pcc) as Dictionary
				if bool(ppr.get("ok", false)):
					ws_hero = hc
					ws_water = wsc["water"] as Vector2i
					ws_partner = pcc
					break
			if ws_partner.x >= 0:
				break
		if ws_partner.x >= 0:
			break

	# 5. Homestead finale spot near plaza south/front (|Δx| >= 1 from plaza center po+(3,3))
	var finale_center: Vector2i = po + Vector2i(3, 3)
	var finale_from: Vector2i = ws_partner if ws_partner.x >= 0 else hero_c
	var finale_partner := Vector2i(-1, -1)
	var finale_prefs: Array[Vector2i] = [
		po + Vector2i(2, 3),
		po + Vector2i(1, 3),
		po + Vector2i(4, 3),
		po + Vector2i(5, 3),
		po + Vector2i(2, 4),
		po + Vector2i(1, 2),
		po + Vector2i(2, 2),
		po + Vector2i(4, 5),
		po + Vector2i(2, 5),
	]
	for fp in finale_prefs:
		if not tm.in_bounds(fp.x, fp.y) or not bool(nav.call("is_walkable", fp.x, fp.y)):
			continue
		if not tm.get_any_placement_at(fp.x, fp.y).is_empty():
			continue
		var fpr: Dictionary = nav.call("find_path_cells", finale_from, fp) as Dictionary
		if bool(fpr.get("ok", false)):
			finale_partner = fp
			break
	if finale_partner.x < 0:
		finale_partner = _pick_lateral_stand_cell(tm, nav, finale_from, finale_center, {}, false, 1, 1)
	if finale_partner.x < 0:
		finale_partner = wb_partner

	var ok_all: bool = (trail_cell.x >= 0) and (wb_partner.x >= 0) and (ws_hero.x >= 0) and (ws_partner.x >= 0) and (finale_partner.x >= 0)
	return {
		"ok": ok_all,
		"hero_start": hero_c,
		"trail_cell": trail_cell,
		"tree_pid": chosen_tree_pid,
		"tree_cell": chosen_tree_cell,
		"tree_fruit_id": chosen_tree_fruit_id,
		"tree_is_fruit": chosen_tree_is_fruit,
		"tree_partner_cell": chosen_tree_partner,
		"workbench_pid": wb_pid,
		"workbench_cell": wb_cell,
		"workbench_partner_cell": wb_partner,
		"waterside_hero_cell": ws_hero,
		"waterside_water_cell": ws_water,
		"waterside_partner_cell": ws_partner,
		"finale_partner_cell": finale_partner,
		"plaza_origin": po,
	}


func start(k: Node, from_arrival: bool = false) -> Dictionary:
	if k == null or k.get("tile_map") == null or k.get("onboarding") == null:
		return {"ok": false, "reason": "not_ready"}
	if String(k.onboarding.phase) != IsleOnboardingScript.PHASE_ACTIVE:
		return {"ok": false, "reason": "onboarding_inactive"}
	if bool(k.call("is_away_from_main_island")) or bool(k.call("is_visiting_home")):
		return {"ok": false, "reason": "away_from_main_island"}
	if String(k.get("controlled_cid")) != HERO:
		return {"ok": false, "reason": "not_controlling_hero"}
	if _active:
		stop(k, "restarted", false)

	var started_indoors: bool = bool(k.call("is_interior_active"))
	if started_indoors:
		k.call("exit_interior")
	if k.get("autonomy") != null:
		if bool(k.autonomy.call("is_partner_visiting_home", MANAGER)) and k.has_method("_end_partner_home_visit_to_porch"):
			k.call("_end_partner_home_visit_to_porch", MANAGER)
		k.autonomy.call("emerge_partner_from_cabin", MANAGER, k.world_props, 240.0)
	if k.has_method("_sync_main_island_npcs"):
		if _get_partner_actor(k) == null:
			k.call("_sync_main_island_npcs")

	var p_act: ValleyResidentActor = _get_partner_actor(k)
	if p_act == null:
		return {"ok": false, "reason": "partner_actor_missing"}
	p_act.visible = true
	if p_act.is_seated_or_seating() and k.get("autonomy") != null:
		k.autonomy.call("stand_up_resident_if_seated", MANAGER, p_act, k.world_props, k.tile_map)

	var plan: Dictionary = resolve_route_plan(k)
	if not bool(plan.get("ok", false)):
		return {"ok": false, "reason": "route_plan_failed"}

	_clear_state()
	_active = true
	_from_arrival = from_arrival
	_plan = plan
	var hero_start_c: Vector2i = plan.get("hero_start", Vector2i(-1, -1)) as Vector2i
	var hero_act_s: Variant = k.get("player_actor")
	if is_instance_valid(hero_act_s) and hero_act_s.get("current_anchor_pos") != null:
		_hero_start_world = hero_act_s.current_anchor_pos as Vector3
	elif hero_start_c.x >= 0:
		_hero_start_world = (k.tile_map as IsleTileMapScript).cell_center_world(hero_start_c.x, hero_start_c.y)
	if k.has_method("claim_villager_for_player"):
		_claim_gen = int(k.call("claim_villager_for_player", MANAGER, HOLD_ID))

	var open_line: String = BUBBLE_START_INDOOR if started_indoors else (BUBBLE_TRAIL_START_ARRIVAL if from_arrival else BUBBLE_TRAIL_START_REPLAY)
	_speak(p_act, open_line, 4.2, true)
	_enter_step(k, STEP_TRAIL, false)
	return {"ok": true, "step": _step, "started_indoors": started_indoors, "plan": _plan.duplicate(true)}


func stop(k: Node, reason: String = "stopped", speak_goodbye: bool = false) -> void:
	if not _active:
		return
	var saved_gen: int = _claim_gen
	var p_act: ValleyResidentActor = _get_partner_actor(k)
	_clear_state()
	if k != null and k.has_method("cancel_resident_activity"):
		k.call("cancel_resident_activity", MANAGER, "stroll_stop")
	if k != null and k.has_method("release_villager_for_player"):
		k.call("release_villager_for_player", MANAGER, saved_gen, HOLD_ID)
	if speak_goodbye and p_act != null:
		var hero_act: Variant = k.get("player_actor") if k != null else null
		if is_instance_valid(hero_act) and hero_act is Node3D:
			p_act.face_towards_world_pos((hero_act as Node3D).global_position)
		_speak(p_act, BUBBLE_STOP_CANCEL, 4.2, true)
	var _r_unused: String = reason


func remind_current_step(k: Node) -> void:
	if not _active or k == null:
		return
	var p_act: ValleyResidentActor = _get_partner_actor(k)
	if p_act == null:
		return
	var hero_act: Variant = k.get("player_actor")
	if is_instance_valid(hero_act) and hero_act is Node3D:
		p_act.face_towards_world_pos((hero_act as Node3D).global_position)
	match _step:
		STEP_TRAIL:
			_speak(p_act, BUBBLE_TRAIL_ARRIVED, 6.0, true)
		STEP_TREE:
			if _tree_shaken:
				_speak(p_act, BUBBLE_TREE_SHAKEN, 5.5, true)
			elif bool(_plan.get("tree_is_fruit", false)) and not String(_plan.get("tree_fruit_id", "")).is_empty():
				var fname: String = String(k.db.call("get_item_name", String(_plan.get("tree_fruit_id", ""))))
				_speak(p_act, BUBBLE_TREE_RIPE_FMT % fname, 6.0, true)
			else:
				_speak(p_act, BUBBLE_TREE_NONFRUIT, 6.0, true)
		STEP_WORKBENCH:
			if _hero_owns_rod(k):
				_speak(p_act, BUBBLE_WB_HAS_ROD, 5.5, true)
			else:
				_speak(p_act, BUBBLE_WB_NEED_ROD, 6.0, true)
		STEP_WATERSIDE:
			if _cast_happened and not _reel_done:
				_speak(p_act, BUBBLE_WATER_CAST, 6.0, true)
			elif _hero_holding_rod(k):
				_speak(p_act, BUBBLE_WATER_HOLD_ROD, 6.0, true)
			elif _hero_owns_rod(k):
				_speak(p_act, BUBBLE_WATER_EQUIP_ROD, 6.0, true)
			else:
				_speak(p_act, BUBBLE_WATER_FALLBACK_TOOL, 6.0, true)
		STEP_FINALE:
			_speak(p_act, BUBBLE_WB_TRANSITION, 4.5, true)


func _speak(p_act: ValleyResidentActor, text: String, duration_s: float = 5.0, hop: bool = false) -> void:
	if p_act == null or not is_instance_valid(p_act):
		return
	if hop:
		p_act.trigger_greet_hop()
	p_act.show_dialogue_bubble(text, duration_s)


func _sync_whisper(k: Node) -> void:
	if not _active:
		_hud_whisper = ""
		return
	match _step:
		STEP_TRAIL:
			_hud_whisper = WHISPER_TRAIL
		STEP_TREE:
			_hud_whisper = WHISPER_TREE_AFTER if _tree_shaken else WHISPER_TREE_BEFORE
		STEP_WORKBENCH:
			_hud_whisper = WHISPER_WB_HAS_ROD if _hero_owns_rod(k) else WHISPER_WB_NEED_ROD
		STEP_WATERSIDE:
			if _cast_happened and not _reel_done:
				_hud_whisper = WHISPER_WATER_CASTING
			elif _hero_holding_rod(k):
				_hud_whisper = WHISPER_WATER_HOLD_ROD
			elif _hero_owns_rod(k):
				_hud_whisper = WHISPER_WATER_EQUIP_ROD
			else:
				_hud_whisper = WHISPER_WATER_FALLBACK
		STEP_FINALE:
			_hud_whisper = WHISPER_FINALE
		_:
			_hud_whisper = ""


func _issue_partner_walk(k: Node, p_act: ValleyResidentActor, target_cell: Vector2i) -> void:
	var tm: IsleTileMapScript = k.tile_map as IsleTileMapScript
	_partner_goal_cell = target_cell
	_partner_goal_world = tm.cell_center_world(target_cell.x, target_cell.y)
	_walk_elapsed = 0.0
	if _xz_dist(p_act.current_anchor_pos, _partner_goal_world) <= 0.85:
		_walking_to_goal = false
		_on_partner_arrived_at_step(k, p_act)
		return
	if k.get("player_controller") == null:
		p_act.current_anchor_pos = _partner_goal_world
		p_act.position = _partner_goal_world
		_walking_to_goal = false
		_on_partner_arrived_at_step(k, p_act)
		return
	var wr: Dictionary = k.call("command_resident_walk", MANAGER, _partner_goal_world, true, "player") as Dictionary
	if bool(wr.get("ok", false)):
		_walking_to_goal = true
	else:
		p_act.current_anchor_pos = _partner_goal_world
		p_act.position = _partner_goal_world
		_walking_to_goal = false
		_on_partner_arrived_at_step(k, p_act)


func _enter_step(k: Node, next_step: String, allow_transition_speech: bool = true) -> void:
	_step = next_step
	_step_arrived = false
	_walk_retried = false
	_wait_timer = 0.0
	_reminded_idle = false
	_pending_next_step = STEP_NONE
	_transition_timer = 0.0
	var p_act: ValleyResidentActor = _get_partner_actor(k)
	var target_cell := Vector2i(-1, -1)
	match next_step:
		STEP_TRAIL:
			target_cell = _plan.get("trail_cell", Vector2i(-1, -1)) as Vector2i
		STEP_TREE:
			_tree_shaken = false
			target_cell = _plan.get("tree_partner_cell", Vector2i(-1, -1)) as Vector2i
			if allow_transition_speech and p_act != null:
				_speak(p_act, BUBBLE_TREE_TRANSITION, 3.8, true)
		STEP_WORKBENCH:
			_wb_prompted = false
			_wb_already_had_rod = _hero_owns_rod(k)
			target_cell = _plan.get("workbench_partner_cell", Vector2i(-1, -1)) as Vector2i
		STEP_WATERSIDE:
			_waterside_prompted_equip = false
			_waterside_prompted_cast = false
			_cast_happened = false
			_cast_wait_t = 0.0
			_reel_done = false
			target_cell = _plan.get("waterside_partner_cell", Vector2i(-1, -1)) as Vector2i
			if k.get("fishing") != null and k.has_method("_trigger_critter_refresh"):
				k.call("_trigger_critter_refresh", false)
		STEP_FINALE:
			target_cell = _plan.get("finale_partner_cell", Vector2i(-1, -1)) as Vector2i
	_sync_whisper(k)
	if p_act != null and target_cell.x >= 0:
		_issue_partner_walk(k, p_act, target_cell)


func _on_partner_arrived_at_step(k: Node, p_act: ValleyResidentActor) -> void:
	if not _active or _step_arrived:
		return
	_step_arrived = true
	var tm: IsleTileMapScript = k.tile_map as IsleTileMapScript
	var hero_act: Variant = k.get("player_actor")
	if is_instance_valid(hero_act) and hero_act is Node3D:
		p_act.face_towards_world_pos((hero_act as Node3D).global_position)
	match _step:
		STEP_TRAIL:
			_speak(p_act, BUBBLE_TRAIL_ARRIVED, 6.5, true)
		STEP_TREE:
			var t_cell: Vector2i = _plan.get("tree_cell", Vector2i(-1, -1)) as Vector2i
			if t_cell.x >= 0:
				var tw_p: Vector3 = tm.cell_center_world(t_cell.x, t_cell.y)
				p_act.face_towards_world_pos(tw_p)
				p_act.look_at_curiosity(tw_p + Vector3(0.0, 1.85, 0.0), 5.5, true)
			if bool(_plan.get("tree_is_fruit", false)) and not String(_plan.get("tree_fruit_id", "")).is_empty():
				var fname: String = String(k.db.call("get_item_name", String(_plan.get("tree_fruit_id", ""))))
				_speak(p_act, BUBBLE_TREE_RIPE_FMT % fname, 6.5, true)
			else:
				_speak(p_act, BUBBLE_TREE_NONFRUIT, 6.5, true)
		STEP_WORKBENCH:
			var wb_c: Vector2i = _plan.get("workbench_cell", Vector2i(-1, -1)) as Vector2i
			if wb_c.x >= 0:
				p_act.face_towards_world_pos(tm.cell_center_world(wb_c.x, wb_c.y))
			_wb_already_had_rod = _hero_owns_rod(k)
			if not _wb_already_had_rod and is_instance_valid(hero_act) and hero_act is Node3D:
				var hp_w: Vector3 = hero_act.current_anchor_pos if hero_act.get("current_anchor_pos") != null else (hero_act as Node3D).global_position
				if _xz_dist(hp_w, p_act.current_anchor_pos) <= 5.2:
					_trigger_workbench_prompt_and_topup(k, p_act)
		STEP_WATERSIDE:
			var ws_w: Vector2i = _plan.get("waterside_water_cell", Vector2i(-1, -1)) as Vector2i
			if ws_w.x >= 0:
				var ww_p: Vector3 = tm.cell_center_world(ws_w.x, ws_w.y)
				p_act.face_towards_world_pos(ww_p)
				p_act.look_at_curiosity(ww_p, 6.0, true)
			if _hero_holding_rod(k):
				_waterside_prompted_cast = true
				_speak(p_act, BUBBLE_WATER_HOLD_ROD, 6.5, true)
			elif _hero_owns_rod(k):
				_waterside_prompted_equip = true
				_speak(p_act, BUBBLE_WATER_EQUIP_ROD, 6.5, true)
			else:
				_waterside_prompted_equip = true
				_speak(p_act, BUBBLE_WATER_FALLBACK_TOOL, 6.5, true)
		STEP_FINALE:
			pass
	_sync_whisper(k)


func _trigger_workbench_prompt_and_topup(k: Node, p_act: ValleyResidentActor) -> void:
	if _wb_prompted:
		return
	_wb_prompted = true
	var tm: IsleTileMapScript = k.tile_map as IsleTileMapScript
	var already_done: bool = bool(tm.landmarks.get(TWIG_TOPUP_LANDMARK, false))
	var cur_twigs: int = int(k.pockets.call("count_item", "tree_branch"))
	var did_topup: bool = false
	if not already_done and cur_twigs < 5:
		var need: int = 5 - cur_twigs
		if bool(k.pockets.call("can_add", "tree_branch", need)):
			var tx: Dictionary = k.session.commit_op("player", "partner_stroll_twig_topup", func() -> Dictionary:
				var ar: Dictionary = k.pockets.add_item("tree_branch", need)
				if bool(ar.get("ok", false)):
					tm.landmarks[TWIG_TOPUP_LANDMARK] = true
					return {"ok": true, "added": need}
				return {"ok": false, "reason": "pocket_full"}
			)
			if bool(tx.get("ok", false)):
				did_topup = true
				if k.get("ui_root") != null:
					k.ui_root.refresh_all_views()
	if did_topup:
		_speak(p_act, BUBBLE_WB_TWIG_TOPUP, 6.5, true)
	else:
		_speak(p_act, BUBBLE_WB_NEED_ROD, 6.5, true)
	_sync_whisper(k)


func _complete_finale(k: Node, p_act: ValleyResidentActor) -> void:
	var cabin_p: bool = (k.get("villagers") != null and bool(k.villagers.cabin_pending))
	var tent_p: bool = (k.get("onboarding") != null and bool(k.onboarding.tent_pending))
	var saved_gen: int = _claim_gen
	_clear_state()
	if k.has_method("cancel_resident_activity"):
		k.call("cancel_resident_activity", MANAGER, "stroll_complete")
	if k.has_method("release_villager_for_player"):
		k.call("release_villager_for_player", MANAGER, saved_gen, HOLD_ID)
	var hero_act: Variant = k.get("player_actor")
	if p_act != null and is_instance_valid(hero_act) and hero_act is Node3D:
		p_act.face_towards_world_pos((hero_act as Node3D).global_position)
	var has_agent_exp: bool = _has_any_agent_experience(k)
	var on_finale_choice: Callable = func(choice_id: String) -> void:
		if choice_id == "place_cabin_now":
			k.call("_open_partner_cabin_placement", false, false)
		elif choice_id == "pitch_tent_now":
			k.call("_activate_pending_kit_from_prompt", "camp_tent_kit")
		elif choice_id == "copy_partner_agent" or choice_id == "copy_hero_agent":
			var target_rid: String = MANAGER if choice_id == "copy_partner_agent" else HERO
			var cres: Dictionary = (k.call("copy_coding_agent_connect_prompt", target_rid) as Dictionary) if k.has_method("copy_coding_agent_connect_prompt") else {}
			if bool(cres.get("ok", false)):
				if k.get("ui_root") != null and k.ui_root.has_method("show_toast"):
					k.ui_root.call("show_toast", TOAST_COPIED_PARTNER_AGENT if target_rid == MANAGER else TOAST_COPIED_HERO_AGENT)
				var pa_c: ValleyResidentActor = _get_partner_actor(k)
				if pa_c != null:
					_speak(pa_c, BUBBLE_COPIED_AGENT, 4.8, true)
		else:
			var pa_cb: ValleyResidentActor = _get_partner_actor(k)
			if pa_cb != null:
				_speak(pa_cb, BUBBLE_FINALE_FREE, 4.2, true)
	if not cabin_p and not tent_p:
		if has_agent_exp:
			_speak(p_act, BUBBLE_FINALE_SETTLED, 5.5, true)
			return
		if p_act != null:
			p_act.show_pixel_bubble("heart", "", 2.0)
		if k.get("autonomy") != null and p_act != null and is_instance_valid(hero_act):
			k.autonomy.call("pause_for_conversation", MANAGER, p_act, hero_act)
		var settled_pages: Array[Dictionary] = [{
			"speaker_id": IsleVillagersScript.MANAGER_ID,
			"speaker_name": k.db.get_npc_name(IsleVillagersScript.MANAGER_ID),
			"text": DLG_FINALE_SETTLED_AGENT_INVITE,
			"choices": [
				{"id": "copy_partner_agent", "label": CHOICE_COPY_PARTNER_AGENT},
				{"id": "copy_hero_agent", "label": CHOICE_COPY_HERO_AGENT},
				{"id": "finish_free", "label": CHOICE_FINISH_FREE},
			],
		}]
		if k.get("ui_root") != null:
			k.ui_root.open_dialogue(settled_pages, on_finale_choice)
		return
	if p_act != null:
		p_act.show_pixel_bubble("heart", "", 2.0)
	if k.get("autonomy") != null and p_act != null and is_instance_valid(hero_act):
		k.autonomy.call("pause_for_conversation", MANAGER, p_act, hero_act)
	var msg: String = DLG_FINALE_BOTH if (cabin_p and tent_p) else (DLG_FINALE_CABIN if cabin_p else DLG_FINALE_TENT)
	var settle_choice: Dictionary = {"id": "place_cabin_now", "label": CHOICE_PLACE_CABIN} if cabin_p else {"id": "pitch_tent_now", "label": CHOICE_PITCH_TENT}
	var speaker_name: String = String(k.db.get_npc_name(IsleVillagersScript.MANAGER_ID))
	var pages: Array[Dictionary] = []
	if not has_agent_exp:
		pages.append({
			"speaker_id": IsleVillagersScript.MANAGER_ID,
			"speaker_name": speaker_name,
			"text": msg,
		})
		pages.append({
			"speaker_id": IsleVillagersScript.MANAGER_ID,
			"speaker_name": speaker_name,
			"text": DLG_FINALE_AGENT_INVITE,
			"choices": [
				settle_choice,
				{"id": "copy_partner_agent", "label": CHOICE_COPY_PARTNER_AGENT},
				{"id": "copy_hero_agent", "label": CHOICE_COPY_HERO_AGENT},
				{"id": "finish_free", "label": CHOICE_FINISH_FREE},
			],
		})
	else:
		pages.append({
			"speaker_id": IsleVillagersScript.MANAGER_ID,
			"speaker_name": speaker_name,
			"text": msg,
			"choices": [
				settle_choice,
				{"id": "finish_free", "label": CHOICE_FINISH_FREE},
			],
		})
	if k.get("ui_root") != null:
		k.ui_root.open_dialogue(pages, on_finale_choice)


func tick(k: Node, delta: float) -> void:
	if not _active:
		return
	if k == null or k.get("tile_map") == null or k.get("onboarding") == null:
		stop(k, "missing_kernel", false)
		return
	if String(k.onboarding.phase) != IsleOnboardingScript.PHASE_ACTIVE or bool(k.call("is_away_from_main_island")) or bool(k.call("is_visiting_home")) or String(k.get("controlled_cid")) != HERO:
		stop(k, "context_changed", false)
		return
	if bool(k.call("is_interior_active")):
		return

	var p_act: ValleyResidentActor = _get_partner_actor(k)
	if p_act == null:
		return
	var hero_act: Variant = k.get("player_actor")
	if not is_instance_valid(hero_act) or not (hero_act is Node3D):
		return
	var hero_pos: Vector3 = hero_act.current_anchor_pos if hero_act.get("current_anchor_pos") != null else (hero_act as Node3D).global_position

	# Watchdog for Partner walking toward current step goal
	if _walking_to_goal:
		_walk_elapsed += delta
		var dist_goal: float = _xz_dist(p_act.current_anchor_pos, _partner_goal_world)
		if dist_goal <= 0.85:
			_walking_to_goal = false
			_on_partner_arrived_at_step(k, p_act)
		elif _walk_elapsed >= 8.5:
			if not _walk_retried:
				_walk_retried = true
				_issue_partner_walk(k, p_act, _partner_goal_cell)
			else:
				p_act.current_anchor_pos = _partner_goal_world
				p_act.position = _partner_goal_world
				_walking_to_goal = false
				_on_partner_arrived_at_step(k, p_act)
		elif k.get("player_controller") != null and not bool(k.call("is_resident_moving", MANAGER)) and _walk_elapsed >= 1.2:
			if dist_goal <= 1.65:
				_walking_to_goal = false
				_on_partner_arrived_at_step(k, p_act)
			elif not _walk_retried:
				_walk_retried = true
				_issue_partner_walk(k, p_act, _partner_goal_cell)
			else:
				p_act.current_anchor_pos = _partner_goal_world
				p_act.position = _partner_goal_world
				_walking_to_goal = false
				_on_partner_arrived_at_step(k, p_act)

	# Handle timed celebratory transition pauses
	if not _pending_next_step.is_empty():
		_transition_timer -= delta
		if _transition_timer <= 0.0:
			var nxt: String = _pending_next_step
			_pending_next_step = STEP_NONE
			_transition_timer = 0.0
			_enter_step(k, nxt, true)
		return

	_sync_whisper(k)
	var hero_dist: float = _xz_dist(hero_pos, p_act.current_anchor_pos)

	match _step:
		STEP_TRAIL:
			if _step_arrived:
				var moved_from_start: bool = _xz_dist(hero_pos, _hero_start_world) >= 1.8 or _xz_dist(_partner_goal_world, _hero_start_world) <= 3.6
				if hero_dist <= 3.8 and moved_from_start:
					var t_pid: String = String(_plan.get("tree_pid", ""))
					if t_pid.is_empty():
						_speak(p_act, BUBBLE_TREE_NONE_FALLBACK, 4.5, true)
						_enter_step(k, STEP_WORKBENCH, false)
					else:
						_enter_step(k, STEP_TREE, true)
				else:
					_wait_timer += delta
					if not _reminded_idle and _wait_timer >= 12.0:
						_reminded_idle = true
						p_act.face_towards_world_pos(hero_pos)
						_speak(p_act, BUBBLE_TRAIL_IDLE, 5.5, true)
		STEP_WORKBENCH:
			if not _wb_already_had_rod and _hero_owns_rod(k):
				_speak(p_act, BUBBLE_WATER_TRANSITION, 4.2, true)
				_enter_step(k, STEP_WATERSIDE, false)
			elif _step_arrived and not _wb_prompted:
				if _wb_already_had_rod:
					if hero_dist <= 4.6:
						_wb_prompted = true
						p_act.face_towards_world_pos(hero_pos)
						_speak(p_act, BUBBLE_WB_HAS_ROD, 4.5, true)
						_pending_next_step = STEP_WATERSIDE
						_transition_timer = 2.2
				elif hero_dist <= 5.2:
					p_act.face_towards_world_pos(hero_pos)
					_trigger_workbench_prompt_and_topup(k, p_act)
		STEP_WATERSIDE:
			if not _cast_happened and not _reel_done:
				if _hero_owns_rod(k):
					if _hero_holding_rod(k) and not _waterside_prompted_cast:
						_waterside_prompted_cast = true
						p_act.face_towards_world_pos(hero_pos)
						_speak(p_act, BUBBLE_WATER_HOLD_ROD, 6.5, true)
						_sync_whisper(k)
				elif _step_arrived and hero_dist <= 4.8:
					_wait_timer += delta
					var eq_fb: Dictionary = k.pockets.call("get_equipped_item") as Dictionary
					if not String(eq_fb.get("id", "")).is_empty() or _wait_timer >= 6.0:
						_reel_done = true
						p_act.face_towards_world_pos(hero_pos)
						_speak(p_act, BUBBLE_WATER_FALLBACK_DONE, 4.5, true)
						_pending_next_step = STEP_FINALE
						_transition_timer = 1.6
						_sync_whisper(k)
			elif _cast_happened and not _reel_done:
				_cast_wait_t += delta
				var still_cast: bool = k.get("fishing") != null and bool(k.fishing.call("is_resident_casting", HERO))
				if (not still_cast) or _cast_wait_t >= 10.0:
					_reel_done = true
					_speak(p_act, BUBBLE_WATER_REEL_MISS, 4.5, true)
					_pending_next_step = STEP_FINALE
					_transition_timer = 1.4
		STEP_FINALE:
			if _step_arrived and hero_dist <= 4.8:
				var ui_busy: bool = k.get("ui_root") != null and bool(k.ui_root.call("is_input_blocked"))
				if not ui_busy:
					_complete_finale(k, p_act)


func notify_tree_shaken(k: Node, _cell: Vector2i, res: Dictionary) -> void:
	if not _active or _step != STEP_TREE:
		return
	var out_s: String = String(res.get("outcome", ""))
	if out_s == "wasp" or out_s == "blocked_drop" or out_s == "wallet_full":
		return
	var p_act: ValleyResidentActor = _get_partner_actor(k)
	var spawned: Array = res.get("spawned", []) as Array
	if not spawned.is_empty():
		_tree_shaken = true
		_speak(p_act, BUBBLE_TREE_SHAKEN, 5.5, true)
		_sync_whisper(k)
	elif out_s == "bells":
		_tree_shaken = true
		_speak(p_act, BUBBLE_WB_TRANSITION, 4.0, true)
		_enter_step(k, STEP_WORKBENCH, false)


func notify_item_picked(k: Node, cid: String, item_id: String, _qty: int) -> void:
	if not _active or _step != STEP_TREE:
		return
	if cid != HERO:
		return
	if _tree_shaken or item_id == "tree_branch" or item_id.begins_with("fruit_"):
		var p_act: ValleyResidentActor = _get_partner_actor(k)
		_speak(p_act, BUBBLE_WB_TRANSITION, 4.0, true)
		_enter_step(k, STEP_WORKBENCH, false)


func notify_diy_crafted(k: Node, cid: String, _recipe_id: String, _out_iid: String) -> void:
	if not _active or _step != STEP_WORKBENCH:
		return
	if cid != HERO:
		return
	var p_act: ValleyResidentActor = _get_partner_actor(k)
	_speak(p_act, BUBBLE_WATER_TRANSITION, 4.2, true)
	_enter_step(k, STEP_WATERSIDE, false)


func notify_rod_cast(k: Node, cid: String, bobber_pos: Vector3) -> void:
	if not _active or _step != STEP_WATERSIDE or _reel_done:
		return
	if cid != HERO:
		return
	_cast_happened = true
	_cast_wait_t = 0.0
	var p_act: ValleyResidentActor = _get_partner_actor(k)
	if p_act != null:
		p_act.face_towards_world_pos(bobber_pos)
		_speak(p_act, BUBBLE_WATER_CAST, 6.0, true)
	_sync_whisper(k)


func notify_rod_reel(k: Node, cid: String, caught: bool, _fish_name: String) -> void:
	if not _active or _step != STEP_WATERSIDE or _reel_done:
		return
	if cid != HERO:
		return
	_reel_done = true
	var p_act: ValleyResidentActor = _get_partner_actor(k)
	if caught:
		_speak(p_act, BUBBLE_WATER_CAUGHT, 4.5, true)
	else:
		_speak(p_act, BUBBLE_WATER_REEL_MISS, 4.5, true)
	_pending_next_step = STEP_FINALE
	_transition_timer = 1.6
	_sync_whisper(k)
