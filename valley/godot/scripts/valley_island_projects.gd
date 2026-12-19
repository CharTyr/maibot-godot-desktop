extends RefCounted
class_name ValleyIslandProjects
## Mai Valley · Stage 8 Pillar 3 (Wave G): 「家园事务册」 Multi-Installment Co-Build Island Projects
## Registered as gameplay module "island_projects" in world_session.
## Constitution:
##   - 4 no-deadline, zero-penalty co-build projects taking Windbell Coins + small island produce.
##   - Partial installments allowed at any pace from both the player and online Resident Agents
##     (draining residents' 60-coin daily stipends naturally back into the island!).
##   - Produce contributions strictly enforce full ownership & possession security
##     (rejects unowned, non-possessed, loaned, listed, non-empty container, or protected encyclopedia specimens).
##   - Bulletin board notes accept strictly objective system milestones, guest visit facts,
##     or authenticated online Resident Agent notes (zero fabricated offline prose!).

const MAX_BULLETIN_NOTES: int = 30
const MAX_NOTE_CHARS: int = 120

const PROJECT_ORDER: Array[String] = [
	"wooden_pier",
	"glass_greenhouse",
	"cottage_2f_loft",
	"seaside_bulletin_board",
]

const PROJECT_DEFS: Dictionary = {
	"wooden_pier": {
		"project_id": "wooden_pier",
		"title_zh": "木头小码头",
		"icon": "fish",
		"preview_block_id": "prop_low_lantern_wood",
		"desc_zh": "在溪池北岸建起探水木栈道与夜航提灯，解锁栈桥垂钓与稀有鱼加成。",
		"target_coins": 600,
		"coin_step": 150,
		"installments": 4,
		"target_produce": 3,
		"produce_label_zh": "岛上鲜鱼",
		"produce_kinds": ["fish"],
		"anchor_pos": [-10.20, 0.0, 2.80],
		"completed_journal_zh": "溪池北岸的木头小码头落成啦，夜航提灯照亮了水面",
	},
	"glass_greenhouse": {
		"project_id": "glass_greenhouse",
		"title_zh": "阳光玻璃花房",
		"icon": "leaf",
		"preview_block_id": "greenhouse_base_3m",
		"desc_zh": "在西北向阳草坡筑起奶油玻璃花房，解锁冬季照常培育春夏作物与育苗台。",
		"target_coins": 800,
		"coin_step": 200,
		"installments": 4,
		"target_produce": 4,
		"produce_label_zh": "岛上果蔬花草",
		"produce_kinds": ["fruit", "crop", "flower", "herb"],
		"anchor_pos": [-10.40, 0.0, -3.10],
		"completed_journal_zh": "阳光玻璃花房在西北向阳草坡落成，冬天也能闻到青草花香",
	},
	"cottage_2f_loft": {
		"project_id": "cottage_2f_loft",
		"title_zh": "晴窗二楼阁楼",
		"icon": "home",
		"preview_block_id": "window_shutters_flowerbox",
		"desc_zh": "将晴窗小屋原地加建为温馨二楼阁楼，室内解锁真实楼梯通往伙伴客房。",
		"target_coins": 1000,
		"coin_step": 250,
		"installments": 4,
		"target_produce": 3,
		"produce_label_zh": "岛上料理或果蔬",
		"produce_kinds": ["food", "dish", "tea", "drink", "fruit", "crop"],
		"anchor_pos": [-2.20, 0.0, -2.60],
		"completed_journal_zh": "晴窗小屋扩建出了二楼阁楼，推窗便能望见整片海风草甸",
	},
	"seaside_bulletin_board": {
		"project_id": "seaside_bulletin_board",
		"title_zh": "海边露营布告栏",
		"icon": "pin",
		"preview_block_id": "prop_garden_bench",
		"desc_zh": "在南岸海风草甸立起木瓦布告栏、暖串灯与长椅，开放伙伴贴条与访客留痕。",
		"target_coins": 500,
		"coin_step": 125,
		"installments": 4,
		"target_produce": 2,
		"produce_label_zh": "岛上茶点或鱼获",
		"produce_kinds": ["tea", "drink", "fish", "fruit", "food", "dish"],
		"anchor_pos": [0.15, 0.0, 6.45],
		"completed_journal_zh": "海边露营布告栏点亮了第一串暖灯泡，长椅正迎着晚风",
	},
}

var projects: Dictionary = {} # project_id -> state dict
var bulletin_notes: Array[Dictionary] = [] # oldest -> newest
var next_note_seq: int = 1


func _init() -> void:
	clear()


func clear() -> void:
	projects.clear()
	for pid in PROJECT_ORDER:
		projects[pid] = _make_default_state(pid)
	bulletin_notes.clear()
	next_note_seq = 1


static func _make_default_state(pid: String) -> Dictionary:
	return {
		"project_id": pid,
		"coins_paid": 0,
		"produce_paid": 0,
		"completed": false,
		"completed_day": 0,
		"contributors": [], # Array[String] unique contributor ids
		"last_updated_day": 0,
	}


func get_project_view(project_id: String) -> Dictionary:
	var pid := project_id.strip_edges().to_lower()
	if not PROJECT_DEFS.has(pid):
		return {}
	var def: Dictionary = PROJECT_DEFS[pid] as Dictionary
	var st: Dictionary = projects.get(pid, _make_default_state(pid)) as Dictionary
	var coins_paid: int = clampi(int(st.get("coins_paid", 0)), 0, int(def["target_coins"]))
	var prod_paid: int = clampi(int(st.get("produce_paid", 0)), 0, int(def["target_produce"]))
	var completed: bool = bool(st.get("completed", false)) or (coins_paid >= int(def["target_coins"]) and prod_paid >= int(def["target_produce"]))
	return {
		"project_id": pid,
		"title_zh": String(def["title_zh"]),
		"icon": String(def["icon"]),
		"preview_block_id": String(def["preview_block_id"]),
		"desc_zh": String(def["desc_zh"]),
		"target_coins": int(def["target_coins"]),
		"coin_step": int(def["coin_step"]),
		"installments": int(def["installments"]),
		"target_produce": int(def["target_produce"]),
		"produce_label_zh": String(def["produce_label_zh"]),
		"produce_kinds": (def["produce_kinds"] as Array).duplicate(),
		"anchor_pos": (def["anchor_pos"] as Array).duplicate(),
		"completed_journal_zh": String(def["completed_journal_zh"]),
		"coins_paid": coins_paid,
		"coins_remaining": maxi(0, int(def["target_coins"]) - coins_paid),
		"produce_paid": prod_paid,
		"produce_remaining": maxi(0, int(def["target_produce"]) - prod_paid),
		"completed": completed,
		"completed_day": int(st.get("completed_day", 0)),
		"contributors": (st.get("contributors", []) as Array).duplicate(),
	}


func list_projects() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for pid in PROJECT_ORDER:
		out.append(get_project_view(pid))
	return out


func is_completed(project_id: String) -> bool:
	var v: Dictionary = get_project_view(project_id)
	return bool(v.get("completed", false))


func get_completed_count() -> int:
	var c: int = 0
	for pid in PROJECT_ORDER:
		if is_completed(pid):
			c += 1
	return c


func get_fishing_rare_bonus() -> float:
	return 0.35 if is_completed("wooden_pier") else 0.0


func is_greenhouse_unlocked() -> bool:
	return is_completed("glass_greenhouse")


func is_cottage_2f_unlocked() -> bool:
	return is_completed("cottage_2f_loft")


func is_bulletin_unlocked() -> bool:
	return is_completed("seaside_bulletin_board")


func is_item_eligible_for_project(project_id: String, item_dict: Dictionary, contributor_id: String, item_ledger) -> Dictionary:
	var pid := project_id.strip_edges().to_lower()
	if not PROJECT_DEFS.has(pid):
		return {"ok": false, "reason": "unknown_project", "reason_zh": "找不到这个岛务项目"}
	if item_dict.is_empty():
		return {"ok": false, "reason": "item_not_found", "reason_zh": "找不到这件物品"}
	var iid: String = String(item_dict.get("item_id", "")).strip_edges()
	var actor_l: String = contributor_id.strip_edges().to_lower()
	if actor_l.is_empty():
		return {"ok": false, "reason": "invalid_actor", "reason_zh": "交付人无效"}
	var def: Dictionary = PROJECT_DEFS[pid] as Dictionary
	var ik: String = String(item_dict.get("kind", "")).strip_edges().to_lower()
	if not (def["produce_kinds"] as Array).has(ik):
		return {"ok": false, "reason": "wrong_produce_kind", "reason_zh": "该项目需要%s" % String(def["produce_label_zh"])}
	var st_i: Dictionary = item_dict.get("state", {}) as Dictionary if item_dict.get("state", null) is Dictionary else {}
	if bool(st_i.get("protected", false)):
		return {"ok": false, "reason": "protected_specimen", "reason_zh": "已设保护的图鉴标本不能交出"}
	var loc_i: Dictionary = item_dict.get("location", {}) as Dictionary if item_dict.get("location", null) is Dictionary else {}
	if String(loc_i.get("kind", "")) == "listed":
		return {"ok": false, "reason": "item_listed", "reason_zh": "摊位待售物品不能交付"}
	if String(loc_i.get("kind", "")) == "storage" and String(loc_i.get("owner_id", "")) == "__mailbox__":
		return {"ok": false, "reason": "item_in_mailbox", "reason_zh": "信箱在途物品不能交付"}
	var loan_d: Dictionary = item_dict.get("loan", {}) as Dictionary if item_dict.get("loan", null) is Dictionary else {}
	if not loan_d.is_empty() and not String(loan_d.get("borrower_id", "")).strip_edges().is_empty():
		return {"ok": false, "reason": "cannot_contribute_loaned_item", "reason_zh": "借用中的物品不能交付"}
	var owner_l: String = String(item_dict.get("owner_id", "")).strip_edges().to_lower()
	if owner_l.is_empty():
		return {"ok": false, "reason": "unowned_item", "reason_zh": "无主公共物品不能交付"}
	if owner_l != actor_l:
		return {"ok": false, "reason": "not_owner", "reason_zh": "只能交付自己的物品"}
	if item_ledger != null:
		var root_h: String = String(item_ledger.get_root_holder_id(iid)).strip_edges().to_lower()
		if root_h != actor_l:
			return {"ok": false, "reason": "not_possessed", "reason_zh": "物品需要放在随身行囊中才能交付"}
		if not item_ledger.get_surface_carried_items(iid).is_empty() or not item_ledger.get_container_children(iid).is_empty():
			return {"ok": false, "reason": "container_not_empty", "reason_zh": "非空容器不能直接交付"}
	return {"ok": true}


func find_eligible_produce_items(project_id: String, holder_id: String, item_ledger) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if item_ledger == null:
		return out
	for it in item_ledger.get_backpack_items_for(holder_id):
		if bool(is_item_eligible_for_project(project_id, it, holder_id, item_ledger).get("ok", false)):
			out.append(it)
	return out


func _record_contributor(st: Dictionary, contributor_id: String, day_serial: int) -> void:
	var cid := contributor_id.strip_edges().to_lower()
	var contribs: Array = st.get("contributors", []) as Array
	if not cid.is_empty() and not contribs.has(cid):
		contribs.append(cid)
	st["contributors"] = contribs
	st["last_updated_day"] = maxi(1, day_serial)


func _check_completion(pid: String, st: Dictionary, day_serial: int) -> bool:
	if bool(st.get("completed", false)):
		return false
	var def: Dictionary = PROJECT_DEFS[pid] as Dictionary
	if int(st.get("coins_paid", 0)) >= int(def["target_coins"]) and int(st.get("produce_paid", 0)) >= int(def["target_produce"]):
		st["completed"] = true
		st["completed_day"] = maxi(1, day_serial)
		add_bulletin_note("island", "服务处", "「%s」已在小岛落成！" % String(def["title_zh"]), "milestone", day_serial)
		return true
	return false


func contribute_coins(
	project_id: String,
	contributor_id: String,
	requested_amount: int,
	economy,
	day_serial: int = 1
) -> Dictionary:
	var pid := project_id.strip_edges().to_lower()
	if not PROJECT_DEFS.has(pid):
		return {"ok": false, "reason": "unknown_project", "reason_zh": "找不到这个岛务项目"}
	if economy == null:
		return {"ok": false, "reason": "economy_unavailable", "reason_zh": "风铃币账本暂不可用"}
	var st: Dictionary = projects.get(pid, _make_default_state(pid)) as Dictionary
	var def: Dictionary = PROJECT_DEFS[pid] as Dictionary
	if bool(st.get("completed", false)):
		return {"ok": false, "reason": "already_completed", "reason_zh": "该项目已经在岛上落成啦"}
	var rem_coins: int = maxi(0, int(def["target_coins"]) - int(st.get("coins_paid", 0)))
	if rem_coins <= 0:
		return {"ok": false, "reason": "coins_already_full", "reason_zh": "风铃币已经筹齐，只差岛产材料啦"}
	var req: int = requested_amount if requested_amount > 0 else int(def["coin_step"])
	var actual_amt: int = mini(req, rem_coins)
	if actual_amt <= 0:
		return {"ok": false, "reason": "invalid_amount", "reason_zh": "投入金额必须大于 0"}
	var cid := contributor_id.strip_edges().to_lower()
	if cid.is_empty():
		return {"ok": false, "reason": "invalid_actor", "reason_zh": "出资人无效"}
	var deb: Dictionary = economy.debit(cid, actual_amt, "island_project:" + pid)
	if not bool(deb.get("ok", false)):
		return {"ok": false, "reason": String(deb.get("reason", "insufficient_funds")), "reason_zh": "风铃币还不够这一期（需要 %d 币）" % actual_amt}

	st["coins_paid"] = int(st.get("coins_paid", 0)) + actual_amt
	_record_contributor(st, cid, day_serial)
	var just_done: bool = _check_completion(pid, st, day_serial)
	projects[pid] = st
	return {
		"ok": true,
		"project_id": pid,
		"contributor_id": cid,
		"coins_contributed": actual_amt,
		"just_completed": just_done,
		"project": get_project_view(pid),
	}


func contribute_produce_item(
	project_id: String,
	contributor_id: String,
	item_id: String,
	item_ledger,
	day_serial: int = 1
) -> Dictionary:
	var pid := project_id.strip_edges().to_lower()
	if not PROJECT_DEFS.has(pid):
		return {"ok": false, "reason": "unknown_project", "reason_zh": "找不到这个岛务项目"}
	if item_ledger == null:
		return {"ok": false, "reason": "ledger_unavailable", "reason_zh": "物品账本暂不可用"}
	var st: Dictionary = projects.get(pid, _make_default_state(pid)) as Dictionary
	var def: Dictionary = PROJECT_DEFS[pid] as Dictionary
	if bool(st.get("completed", false)):
		return {"ok": false, "reason": "already_completed", "reason_zh": "该项目已经在岛上落成啦"}
	var rem_prod: int = maxi(0, int(def["target_produce"]) - int(st.get("produce_paid", 0)))
	if rem_prod <= 0:
		return {"ok": false, "reason": "produce_already_full", "reason_zh": "岛产材料已经齐备，只差风铃币啦"}
	var clean_iid := item_id.strip_edges()
	var it: Dictionary = item_ledger.get_item(clean_iid)
	var chk: Dictionary = is_item_eligible_for_project(pid, it, contributor_id, item_ledger)
	if not bool(chk.get("ok", false)):
		return chk
	var item_title: String = String(it.get("title", "岛产"))
	var cons: Dictionary = item_ledger.consume_item(clean_iid, contributor_id)
	if not bool(cons.get("ok", false)):
		return {"ok": false, "reason": String(cons.get("reason", "consume_failed")), "reason_zh": "交付失败，请稍后重试"}

	st["produce_paid"] = int(st.get("produce_paid", 0)) + 1
	_record_contributor(st, contributor_id, day_serial)
	var just_done: bool = _check_completion(pid, st, day_serial)
	projects[pid] = st
	return {
		"ok": true,
		"project_id": pid,
		"contributor_id": contributor_id.strip_edges().to_lower(),
		"item_id": clean_iid,
		"item_title": item_title,
		"just_completed": just_done,
		"project": get_project_view(pid),
	}


func add_bulletin_note(
	author_id: String,
	author_name: String,
	text_zh: String,
	source: String = "agent",
	day_serial: int = 1
) -> Dictionary:
	# Strictly allow only "milestone", "guest_sim", "agent", or "player" notes (never offline fabricated resident prose!)
	var src_l := source.strip_edges().to_lower()
	if not (src_l in ["milestone", "guest_sim", "agent", "player"]):
		return {"ok": false, "reason": "invalid_note_source"}
	var clean_txt := text_zh.strip_edges().replace("\r", " ").replace("\n", " ")
	if clean_txt.is_empty():
		return {"ok": false, "reason": "empty_note"}
	if clean_txt.length() > MAX_NOTE_CHARS:
		clean_txt = clean_txt.substr(0, MAX_NOTE_CHARS)
	var nid := "note_d%d_%04d" % [maxi(1, day_serial), next_note_seq]
	next_note_seq += 1
	var entry: Dictionary = {
		"note_id": nid,
		"author_id": author_id.strip_edges().to_lower(),
		"author_name": author_name.strip_edges().left(14),
		"text": clean_txt,
		"source": src_l,
		"day_serial": maxi(1, day_serial),
		"timestamp_unix": int(Time.get_unix_time_from_system()),
	}
	bulletin_notes.append(entry)
	while bulletin_notes.size() > MAX_BULLETIN_NOTES:
		bulletin_notes.remove_at(0)
	return {"ok": true, "note": entry.duplicate(true)}


func list_bulletin_notes(limit: int = 12) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in range(bulletin_notes.size() - 1, -1, -1):
		out.append((bulletin_notes[i] as Dictionary).duplicate(true))
		if limit > 0 and out.size() >= limit:
			break
	return out


func export_state() -> Dictionary:
	var out_p: Dictionary = {}
	for pid in PROJECT_ORDER:
		out_p[pid] = (projects.get(pid, _make_default_state(pid)) as Dictionary).duplicate(true)
	var out_n: Array[Dictionary] = []
	for n in bulletin_notes:
		out_n.append((n as Dictionary).duplicate(true))
	return {
		"schema": "mai_valley_island_projects_v1",
		"next_note_seq": next_note_seq,
		"projects": out_p,
		"bulletin_notes": out_n,
	}


func import_state(raw: Dictionary) -> void:
	clear()
	if raw.is_empty():
		return
	next_note_seq = maxi(1, int(raw.get("next_note_seq", 1)))
	var raw_p: Variant = raw.get("projects", {})
	if raw_p is Dictionary:
		for pid in PROJECT_ORDER:
			var pv: Variant = (raw_p as Dictionary).get(pid, null)
			if pv is Dictionary:
				var pd: Dictionary = (pv as Dictionary).duplicate(true)
				var def: Dictionary = PROJECT_DEFS[pid] as Dictionary
				var cp: int = clampi(int(pd.get("coins_paid", 0)), 0, int(def["target_coins"]))
				var pp: int = clampi(int(pd.get("produce_paid", 0)), 0, int(def["target_produce"]))
				var done: bool = bool(pd.get("completed", false)) or (cp >= int(def["target_coins"]) and pp >= int(def["target_produce"]))
				projects[pid] = {
					"project_id": pid,
					"coins_paid": cp,
					"produce_paid": pp,
					"completed": done,
					"completed_day": maxi(0, int(pd.get("completed_day", 0))),
					"contributors": (pd.get("contributors", []) as Array).duplicate() if pd.get("contributors", null) is Array else [],
					"last_updated_day": maxi(0, int(pd.get("last_updated_day", 0))),
				}
	var raw_n: Variant = raw.get("bulletin_notes", [])
	if raw_n is Array:
		for nv in (raw_n as Array):
			if nv is Dictionary:
				var nd: Dictionary = (nv as Dictionary).duplicate(true)
				if String(nd.get("source", "")).to_lower() in ["milestone", "guest_sim", "agent", "player"]:
					bulletin_notes.append(nd)
		while bulletin_notes.size() > MAX_BULLETIN_NOTES:
			bulletin_notes.remove_at(0)
