extends Control
class_name IsleVillagerModal
## Cozy Millennium Hardware Companion Card (`家园伙伴`):
## - In MaiValley's core Dual-Resident mode (`villagers.manager_only`), displays a focused full-body
##   3D Voxel Companion Profile Card (ZERO empty 9-slot ACNH roster void, ZERO legacy affinity hearts!).
## - In multi-resident mode, displays a crisp 3-tier 2x5 resident matrix + profile card.
## - Biome-neutral copy (Ocean Island & Lake District), M.KeycapState hover/press, exact integer 2x sprites.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleVillagersScript = preload("res://scripts/isle/social/isle_villagers.gd")
const IsleClockScript = preload("res://scripts/isle/world/isle_clock.gd")
const IsleResidentTraitsScript = preload("res://scripts/isle/core/isle_resident_traits.gd")
const IsleHomesStoreScript = preload("res://scripts/isle/core/isle_homes_store.gd")
const IsleResidentTraitsEditorScript = preload("res://scripts/isle/ui/isle_resident_traits_editor.gd")
const Maker = preload("res://scripts/valley_character_maker.gd")

signal gift_villager_requested(vid: String)
signal recruit_camper_requested(vid: String)
signal companion_chat_requested()
signal companion_settings_requested()
signal follow_resident_requested(vid: String, follow: bool)
signal control_resident_requested(vid: String, take: bool)
signal create_resident_requested()
signal move_home_requested(vid: String, target_home_id: String)
signal build_home_requested(move_resident_cid: String)
signal resident_traits_saved(vid: String)
signal closed()

const PERSONALITY_ZH := {
	"sisterly": "大姐姐",
	"jock": "运动",
	"normal": "普通",
	"peppy": "元气",
	"lazy": "悠闲",
	"snooty": "成熟",
	"cranky": "暴躁",
	"smug": "自恋",
}
const HOBBY_ZH := {
	"music": "音乐迷",
	"fitness": "健身派",
	"education": "阅读迷",
	"fashion": "时尚控",
	"nature": "自然派",
	"play": "手工派",
}

var db: IsleContentDBScript
var villagers: IsleVillagersScript
var clock: IsleClockScript
var autonomy: Variant = null
var resident_gateway: Variant = null
var thumb_baker: Variant = null
var catalog: ValleyCatalog = null
var onboarding: Variant = null
var kernel: Variant = null

var is_open: bool = false
var _ui_tier: int = M.TIER_DESKTOP
var _is_compact: bool = false
var _selected_vid: String = ""
var _selected_ugc_slot: int = 0
var _ugc_hits: Array[Dictionary] = []
var _panel_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
var _lcd_rect: Rect2 = Rect2()
var _left_w: float = 176.0
var _cta_rect: Rect2 = Rect2()
var _chat_rect: Rect2 = Rect2()
var _cfg_rect: Rect2 = Rect2()
var _follow_rect: Rect2 = Rect2()
var _control_rect: Rect2 = Rect2()
var _add_resident_rect: Rect2 = Rect2()
var _build_home_rect: Rect2 = Rect2()
var _move_home_rect: Rect2 = Rect2()
var _move_picker_open: bool = false
var _move_page: int = 0
var _move_prev_rect: Rect2 = Rect2()
var _move_next_rect: Rect2 = Rect2()
var _move_choice_hits: Array[Dictionary] = []
var _edit_traits_rect: Rect2 = Rect2()
var _traits_editor_open: bool = false
var _traits_back_rect: Rect2 = Rect2()
var _traits_save_rect: Rect2 = Rect2()
var _traits_editor: IsleResidentTraitsEditorScript = IsleResidentTraitsEditorScript.new()
var _selected_create_home_id: String = "home_clover"
var _page_prev_rect: Rect2 = Rect2()
var _page_next_rect: Rect2 = Rect2()
var _list_page: int = 0
var _tile_hits: Array[Dictionary] = []
var _kstate: M.KeycapState = M.KeycapState.new()
var _maker: Maker = null
var _manager_tex_key: String = ""
var _manager_body_tex: ImageTexture = null
var _hero_tex_key: String = ""
var _hero_body_tex: ImageTexture = null
var _resident_tex_cache: Dictionary = {} # vid -> {"key": String, "tex": ImageTexture}
var _layout_dirty: bool = true
var _layout_vp_size: Vector2 = Vector2(-1.0, -1.0)


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_process(false)
	resized.connect(func() -> void:
		_layout_dirty = true
		if is_open:
			_compute_layout()
			queue_redraw()
	)


func setup(p_db: IsleContentDBScript, p_vil: IsleVillagersScript, p_clock: IsleClockScript, p_auto: Variant, p_gw: Variant, p_baker: Variant = null, p_cat: ValleyCatalog = null, p_onboarding: Variant = null, p_kernel: Variant = null) -> void:
	db = p_db
	villagers = p_vil
	clock = p_clock
	autonomy = p_auto
	resident_gateway = p_gw
	thumb_baker = p_baker
	catalog = p_cat
	onboarding = p_onboarding
	kernel = p_kernel


func _dual_resident_ids() -> Array[String]:
	if kernel != null and is_instance_valid(kernel) and kernel.has_method("list_resident_ids"):
		var raw_ids: Array = kernel.call("list_resident_ids")
		var out: Array[String] = []
		for v in raw_ids:
			var s := String(v).strip_edges().to_lower()
			if not s.is_empty() and not out.has(s):
				out.append(s)
		if not out.is_empty():
			return out
	if villagers != null and villagers.get("_residents_store") != null:
		var rs: Variant = villagers.get("_residents_store")
		if rs.has_method("list_resident_ids"):
			var raw_rs: Array = rs.call("list_resident_ids")
			var out_rs: Array[String] = []
			for v in raw_rs:
				var s := String(v).strip_edges().to_lower()
				if not s.is_empty() and not out_rs.has(s):
					out_rs.append(s)
			if not out_rs.is_empty():
				return out_rs
	return ["clover", "starter_uchi"]


func _can_build_new_home() -> bool:
	if not _is_dual_resident_mode():
		return false
	if onboarding != null and String(onboarding.get("phase")) != "active":
		return false
	if kernel != null and is_instance_valid(kernel):
		var sess: Variant = kernel.get("session")
		if sess != null and (bool(sess.get("read_only")) or bool(sess.get("commit_unknown_locked"))):
			return false
		var ieval: Variant = kernel.get("island_eval")
		if ieval != null and not bool(ieval.get("island_designer_unlocked")):
			return false
		if kernel.has_method("list_player_home_ids"):
			var ph_ids: Array = kernel.call("list_player_home_ids") as Array
			if ph_ids.size() >= IsleHomesStoreScript.MAX_PLAYER_HOMES:
				return false
	return true


func _resident_home_id(vid: String) -> String:
	if kernel != null and is_instance_valid(kernel) and kernel.has_method("get_resident_home_id"):
		return String(kernel.call("get_resident_home_id", vid)).strip_edges()
	return "home_partner_cabin" if vid == "starter_uchi" else "home_clover"


func _resident_home_display_name(vid: String) -> String:
	var hid := _resident_home_id(vid)
	if kernel != null and is_instance_valid(kernel) and kernel.has_method("get_home_display_name"):
		var hn := String(kernel.call("get_home_display_name", hid)).strip_edges()
		if not hn.is_empty():
			return hn
	return "搭档小屋" if hid == "home_partner_cabin" else "主宅"


func _get_resident_state(vid: String) -> IsleResidentState:
	var key := vid.strip_edges().to_lower()
	if key.is_empty():
		return null
	if kernel != null and is_instance_valid(kernel):
		var rs: IsleResidentsStore = kernel.get("residents") as IsleResidentsStore
		if rs != null:
			return rs.get_resident(key)
	if villagers != null and villagers._residents_store != null:
		var vrs: IsleResidentsStore = villagers._residents_store as IsleResidentsStore
		if vrs != null:
			return vrs.get_resident(key)
	return null


func _get_session() -> IsleSession:
	if kernel != null and is_instance_valid(kernel):
		return kernel.get("session") as IsleSession
	return null


func open_traits_editor(vid: String = "") -> bool:
	if not _is_dual_resident_mode():
		return false
	if not vid.is_empty():
		var ids := _display_ids()
		if ids.has(vid):
			_selected_vid = vid
	var st := _get_resident_state(_selected_vid)
	if st == null:
		return false
	_traits_editor.load_from_state(st)
	_traits_editor_open = true
	_move_picker_open = false
	_move_page = 0
	_move_prev_rect = Rect2()
	_move_next_rect = Rect2()
	_move_choice_hits.clear()
	_kstate.reset(self)
	_layout_dirty = true
	_compute_layout()
	queue_redraw()
	return true


func close_traits_editor() -> void:
	if not _traits_editor_open:
		return
	_traits_editor_open = false
	_traits_back_rect = Rect2()
	_traits_save_rect = Rect2()
	_traits_editor.clear_layout()
	_kstate.reset(self)
	_layout_dirty = true
	_compute_layout()
	queue_redraw()


func _save_traits_editor() -> bool:
	var st := _get_resident_state(_selected_vid)
	if st == null:
		_traits_editor.set_feedback("居民数据不可用", true)
		ValleyPocketUiTheme.play_sfx("deny", self)
		queue_redraw()
		return false
	if not _traits_editor.is_dirty():
		ValleyPocketUiTheme.play_sfx("confirm", self)
		close_traits_editor()
		return true
	var sess := _get_session()
	var habits_dirty := _traits_editor.is_habits_dirty()
	var habit_arg: Variant = null
	var count_arg: Variant = null
	if habits_dirty:
		habit_arg = _traits_editor.draft_learned_habits
		count_arg = _traits_editor.draft_habit_counts
	var res := IsleResidentTraitsScript.commit_resident_profile_tags(
		sess,
		st,
		_traits_editor.draft_traits,
		_traits_editor.draft_hobbies,
		_traits_editor.draft_chronotype,
		"player",
		_traits_editor.draft_duties,
		habit_arg,
		count_arg
	)
	if bool(res.get("ok", false)):
		_traits_editor.mark_saved()
		ValleyPocketUiTheme.play_sfx("confirm", self)
		resident_traits_saved.emit(_selected_vid)
		close_traits_editor()
		return true
	var reason := String(res.get("reason", ""))
	var err_msg := "只读存档无法保存" if reason in ["read_only_session", "ephemeral_scene_read_only", "commit_unknown_write_locked"] else "保存失败"
	_traits_editor.set_feedback(err_msg, true)
	ValleyPocketUiTheme.play_sfx("deny", self)
	queue_redraw()
	return false


func _eligible_move_homes(vid: String) -> Array[String]:
	var out: Array[String] = []
	if kernel == null or not is_instance_valid(kernel):
		return out
	var hs: Variant = kernel.get("homes")
	var tm: Variant = kernel.get("tile_map")
	if hs == null or tm == null:
		return out
	var cur_hid := _resident_home_id(vid)
	var is_mgr := (vid == "starter_uchi")
	var ord_v: Variant = hs.get("order")
	if not (ord_v is Array):
		return out
	for hid_v in (ord_v as Array):
		var hid := String(hid_v).strip_edges()
		if hid.is_empty() or hid == cur_hid:
			continue
		var hent: Dictionary = hs.call("get_home_entry", hid) as Dictionary
		var hkind := String(hent.get("kind", ""))
		var hpid := String(hent.get("placement_id", "")).strip_edges()
		if hpid.is_empty() or not (tm.placements as Dictionary).has(hpid):
			continue
		if hkind == "partner_cabin":
			if not is_mgr or bool(hent.get("cabin_pending", false)):
				continue
			out.append(hid)
		elif hkind == "player_home":
			out.append(hid)
	return out


func get_selected_create_home_id() -> String:
	if kernel != null and is_instance_valid(kernel) and kernel.get("homes") != null:
		var hs: Variant = kernel.get("homes")
		if not _selected_create_home_id.is_empty() and bool(hs.call("has_home", _selected_create_home_id)):
			var ent: Dictionary = hs.call("get_home_entry", _selected_create_home_id) as Dictionary
			if String(ent.get("kind", "")) == "player_home" and not String(ent.get("placement_id", "")).is_empty():
				return _selected_create_home_id
		var sel_hid := _resident_home_id(_selected_vid)
		if not sel_hid.is_empty() and bool(hs.call("has_home", sel_hid)):
			var sent: Dictionary = hs.call("get_home_entry", sel_hid) as Dictionary
			if String(sent.get("kind", "")) == "player_home" and not String(sent.get("placement_id", "")).is_empty():
				return sel_hid
	return "home_clover"


func set_selected_create_home_id(home_id: String) -> void:
	_selected_create_home_id = home_id.strip_edges()


func _can_create_resident() -> bool:
	if not _is_dual_resident_mode():
		return false
	if onboarding != null and String(onboarding.get("phase")) != "active":
		return false
	if kernel != null and is_instance_valid(kernel):
		var sess: Variant = kernel.get("session")
		if sess != null and (bool(sess.get("read_only")) or bool(sess.get("commit_unknown_locked"))):
			return false
	var max_res := 8
	if kernel != null and is_instance_valid(kernel) and kernel.get("MAX_PLAYABLE_RESIDENTS") != null:
		max_res = int(kernel.get("MAX_PLAYABLE_RESIDENTS"))
	return _dual_resident_ids().size() < max_res


func _resident_display_name(vid: String) -> String:
	if kernel != null and is_instance_valid(kernel) and kernel.has_method("get_resident_display_name"):
		var knm := String(kernel.call("get_resident_display_name", vid)).strip_edges()
		if not knm.is_empty():
			return knm
	if vid == "clover":
		if onboarding != null:
			var nm := String(onboarding.get("player_name")).strip_edges()
			if not nm.is_empty():
				return nm
		return "麦麦"
	if villagers != null and villagers.get("_residents_store") != null:
		var st: Variant = villagers.get("_residents_store").call("get_resident", vid)
		if st != null and String(st.get("role")) == "resident":
			var rnm := String(st.get("display_name")).strip_edges()
			if not rnm.is_empty():
				return rnm
	return db.get_npc_name(vid) if db != null else vid


func _resident_role_label(vid: String) -> String:
	if vid == "clover":
		return "主角"
	if kernel != null and is_instance_valid(kernel) and kernel.has_method("is_shop_manager"):
		return "搭档" if bool(kernel.call("is_shop_manager", vid)) else "居民"
	return "搭档" if vid == "starter_uchi" else "居民"


func _resident_owner(vid: String) -> String:
	if kernel != null and kernel.has_method("get_resident_owner"):
		return String(kernel.call("get_resident_owner", vid))
	if autonomy != null and autonomy.has_method("get_owner"):
		return String(autonomy.call("get_owner", vid))
	return "autonomy"


func _resident_control_badge(vid: String) -> String:
	## R2-I / Live-1: ONE source of truth shared with the CTA keycap, reflecting REAL authority
	## while staying <= 48 px at the 12px pixel font so compact 540x360 tiles never truncate.
	## `"玩家操控"` <-> 「放手」; `"AI 在线"` / `"自主生活"` <-> 「操控」.
	if _is_controlling_resident(vid):
		return "玩家操控"
	if _resident_owner(vid) == "agent":
		return "AI 在线"
	return "自主生活"


const BODY_FS: int = 12


func _resident_activity_label(vid: String) -> String:
	## Real per-resident activity (hero from hero_life / mover, partner from autonomy) - never
	## a partner label on Clover's card.
	if kernel != null and kernel.has_method("get_resident_activity_label"):
		return String(kernel.call("get_resident_activity_label", vid))
	if autonomy != null and autonomy.has_method("get_activity_label"):
		return String(autonomy.call("get_activity_label", vid, false))
	return "家园广场附近"


func _is_viewing_resident(vid: String) -> bool:
	if kernel != null and kernel.has_method("get_view_cid"):
		return String(kernel.call("get_view_cid")) == vid
	return vid == "clover"


func _is_controlling_resident(vid: String) -> bool:
	## R2-I: HONEST authority - an explicit player hold or a live manual player command.
	## `controlled_cid` alone (the boot default click target) is NOT authority.
	if kernel != null and kernel.has_method("has_explicit_player_control"):
		return bool(kernel.call("has_explicit_player_control", vid))
	if kernel != null and kernel.has_method("get_controlled_cid"):
		return String(kernel.call("get_controlled_cid")) == vid
	return false


func is_camera_following_resident(vid: String) -> bool:
	## True when the camera currently follows `vid` (not merely framing them).
	if kernel == null or not kernel.has_method("get_resident_actor"):
		return false
	var cam: Variant = kernel.get("camera_rig")
	if cam == null or not bool(cam.get("follow_actor")):
		return false
	var tgt: Variant = cam.get("target_actor")
	if tgt == null:
		return false
	return tgt == kernel.call("get_resident_actor", vid)


func open_modal(focus_vid: String = "") -> void:
	is_open = true
	visible = true
	_kstate.reset(self)
	var ids := _display_ids()
	if not focus_vid.is_empty() and ids.has(focus_vid):
		_selected_vid = focus_vid
	elif not ids.is_empty():
		_selected_vid = ids[0]
	else:
		_selected_vid = ""
	_list_page = 0
	var sel_i := ids.find(_selected_vid)
	if sel_i >= 4:
		_list_page = sel_i / 4
	_selected_ugc_slot = 0
	_move_picker_open = false
	_move_page = 0
	_move_prev_rect = Rect2()
	_move_next_rect = Rect2()
	_move_choice_hits.clear()
	_edit_traits_rect = Rect2()
	_traits_editor_open = false
	_traits_back_rect = Rect2()
	_traits_save_rect = Rect2()
	_traits_editor.clear_layout()
	_layout_dirty = true
	_compute_layout()
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func close_modal(immediate: bool = false) -> void:
	if not is_open:
		return
	is_open = false
	_tile_hits.clear()
	_ugc_hits.clear()
	_move_choice_hits.clear()
	_move_picker_open = false
	_move_page = 0
	_move_prev_rect = Rect2()
	_move_next_rect = Rect2()
	_edit_traits_rect = Rect2()
	_traits_editor_open = false
	_traits_back_rect = Rect2()
	_traits_save_rect = Rect2()
	_traits_editor.clear_layout()
	_kstate.reset(self)
	if immediate:
		IsleMotionScript.cancel_motion(self, true, false)
		visible = false
		closed.emit()
		return
	IsleMotionScript.animate_modal_close(self, func() -> void:
		closed.emit()
	)


func get_panel_rect() -> Rect2:
	_compute_layout()
	return _panel_rect


func _is_dual_resident_mode() -> bool:
	return villagers != null and villagers.manager_only


func _display_ids() -> Array[String]:
	var out: Array[String] = []
	if villagers == null:
		return out
	if _is_dual_resident_mode():
		return _dual_resident_ids()
	for k in villagers.roster.keys():
		out.append(String(k))
	out.sort()
	if not _is_dual_resident_mode():
		var cv := String(villagers.campsite.get("visitor_id", ""))
		if not cv.is_empty() and not out.has(cv):
			out.append(cv)
	return out


func _is_ai_online(vid: String) -> bool:
	if resident_gateway != null and resident_gateway.has_method("is_resident_ai_online"):
		return bool(resident_gateway.call("is_resident_ai_online", vid))
	return false


func _get_full_body_tex(reg: ValleyCharacterRegistry, vid: String) -> Texture2D:
	## Clover renders HER OWN live full-body sprite (`isle_player_live`); the partner renders the
	## partner's. The two were previously swapped for both cards in dual mode.
	if vid == "clover":
		if reg != null:
			var crec: Dictionary = reg.get_character_record("isle_player_live", true)
			var ctexs: Variant = crec.get("textures", null)
			if ctexs is Dictionary and (ctexs as Dictionary).get("front", null) is Texture2D:
				return (ctexs as Dictionary)["front"] as Texture2D
		var base_r := _hero_recipe()
		if not base_r.is_empty():
			var hk := "hero_%d" % hash(base_r)
			if hk != _hero_tex_key or _hero_body_tex == null:
				_hero_tex_key = hk
				if _maker == null:
					_maker = Maker.new()
				var him: Image = _maker.render(base_r, 0)
				if him != null and not him.is_empty():
					_hero_body_tex = ImageTexture.create_from_image(him)
			if _hero_body_tex != null:
				return _hero_body_tex
		return ValleyPocketUiTheme.get_character_face_icon(reg, "isle_player_live")
	if vid != "starter_uchi":
		if reg != null:
			var res_rec: Dictionary = reg.get_character_record("isle_resident_%s" % vid, true)
			var res_texs: Variant = res_rec.get("textures", null)
			if res_texs is Dictionary and (res_texs as Dictionary).get("front", null) is Texture2D:
				return (res_texs as Dictionary)["front"] as Texture2D
		var r_recipe: Dictionary = {}
		if kernel != null and is_instance_valid(kernel) and kernel.has_method("get_resident_recipe"):
			var rr: Variant = kernel.call("get_resident_recipe", vid)
			if rr is Dictionary:
				r_recipe = rr as Dictionary
		if not r_recipe.is_empty():
			var rkey := "%s_%d" % [vid, hash(r_recipe)]
			var cached_e: Dictionary = _resident_tex_cache.get(vid, {}) as Dictionary
			if String(cached_e.get("key", "")) != rkey or cached_e.get("tex", null) == null:
				if _maker == null:
					_maker = Maker.new()
				var rim: Image = _maker.render(r_recipe, 0)
				if rim != null and not rim.is_empty():
					var rtex := ImageTexture.create_from_image(rim)
					_resident_tex_cache[vid] = {"key": rkey, "tex": rtex}
					return rtex
			else:
				return cached_e["tex"] as Texture2D
	var partner_live := _is_dual_resident_mode() and vid == "starter_uchi" and villagers != null and not villagers.manager_recipe.is_empty()
	if reg != null:
		var cid := "isle_manager_live" if partner_live else ("isle_npc_%s" % vid)
		var rec: Dictionary = reg.get_character_record(cid, true)
		var texs: Variant = rec.get("textures", null)
		if texs is Dictionary and (texs as Dictionary).get("front", null) is Texture2D:
			return (texs as Dictionary)["front"] as Texture2D
	if partner_live:
		var rk := str(villagers.manager_recipe.hash())
		if rk != _manager_tex_key or _manager_body_tex == null:
			_manager_tex_key = rk
			if _maker == null:
				_maker = Maker.new()
			var im: Image = _maker.render(villagers.manager_recipe, 0)
			if im != null and not im.is_empty():
				_manager_body_tex = ImageTexture.create_from_image(im)
		if _manager_body_tex != null:
			return _manager_body_tex
	return ValleyPocketUiTheme.get_character_face_icon(reg, "isle_npc_%s" % vid)


func _hero_recipe() -> Dictionary:
	if kernel != null and is_instance_valid(kernel) and kernel.has_method("_get_player_base_recipe"):
		var r: Variant = kernel.call("_get_player_base_recipe")
		if r is Dictionary:
			return r as Dictionary
	if onboarding != null and onboarding.has_method("get_effective_player_recipe"):
		var r2: Variant = onboarding.call("get_effective_player_recipe")
		if r2 is Dictionary:
			return r2 as Dictionary
	return {}


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_ui_tier = M.ui_tier(vs)
	_is_compact = (_ui_tier != M.TIER_DESKTOP)
	var is_desk := (_ui_tier == M.TIER_DESKTOP)
	var is_tiny := (_ui_tier == M.TIER_TINY)
	var dual := _is_dual_resident_mode()

	var pw: float
	var ph: float
	var multi_n := dual and (_dual_resident_ids().size() > 2 or _traits_editor_open)
	if dual:
		if multi_n:
			pw = minf(vs.x - 16.0, 496.0 if is_tiny else (508.0 if not is_desk else 536.0))
			ph = minf(vs.y - 16.0, 324.0 if is_tiny else (336.0 if not is_desk else 356.0))
		else:
			pw = minf(vs.x - 16.0, 412.0 if is_tiny else (436.0 if not is_desk else 468.0))
			ph = minf(vs.y - 16.0, 268.0 if not is_desk else 294.0)
	else:
		pw = minf(vs.x - 16.0, 516.0 if is_tiny else (596.0 if not is_desk else (760.0 if vs.x >= 800.0 else 616.0)))
		ph = minf(vs.y - 16.0, 336.0 if not is_desk else (456.0 if vs.y >= 490.0 else 380.0))

	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)
	var pad := 10.0 if not is_desk else 14.0
	var hdr_h := 36.0 if not is_desk else 40.0
	var cw := 26.0 if not is_desk else 28.0
	var ch := 24.0 if not is_desk else 26.0
	_close_rect = Rect2(roundf(px + pw - pad - cw), roundf(py + (hdr_h - ch) * 0.5), cw, ch)
	var hdr_right_x := _close_rect.position.x
	var hdr_gap := 8.0 if is_desk else 6.0
	if dual and _can_create_resident():
		var add_w := 92.0 if is_desk else 86.0
		_add_resident_rect = Rect2(roundf(hdr_right_x - hdr_gap - add_w), roundf(py + (hdr_h - ch) * 0.5), add_w, ch)
		hdr_right_x = _add_resident_rect.position.x
	else:
		_add_resident_rect = Rect2()
	if dual and _can_build_new_home():
		var bh_w := 78.0 if is_desk else 74.0
		_build_home_rect = Rect2(roundf(hdr_right_x - hdr_gap - bh_w), roundf(py + (hdr_h - ch) * 0.5), bh_w, ch)
	else:
		_build_home_rect = Rect2()
	_move_home_rect = Rect2()
	_move_prev_rect = Rect2()
	_move_next_rect = Rect2()
	_page_prev_rect = Rect2()
	_page_next_rect = Rect2()
	_lcd_rect = Rect2(roundf(px + pad), roundf(py + hdr_h + 8.0), roundf(pw - pad * 2.0), roundf(ph - hdr_h - pad - 8.0))

	if dual:
		## R2-I / R2-X / P2-05 / R2-P2-03: 3-8 resident single-column wide rows fit 10 pure CJK chars + 4-char badge + follow LED at >= 12px.
		_left_w = (230.0 if multi_n else 164.0) if not is_desk else (244.0 if multi_n else 180.0)
	else:
		_left_w = minf(224.0 if vs.x >= 800.0 else 174.0, roundf(_lcd_rect.size.x * 0.34))

	var r_pad := 10.0 if not is_desk else 14.0
	var rx0 := _lcd_rect.position.x + _left_w + r_pad
	var rw := _lcd_rect.end.x - rx0 - r_pad
	var btn_h := 28.0 if not is_desk else 30.0
	var by := _lcd_rect.end.y - btn_h - (10.0 if not is_desk else 12.0)
	var cta_w := minf(110.0 if is_desk else 96.0, rw)
	_cta_rect = Rect2(roundf(rx0 + rw - cta_w), roundf(by), cta_w, btn_h)
	if dual:
		# Two crisp action rows on the right card: [follow | control] above [chat | settings | gift].
		var gap_b := 6.0
		var by2 := _lcd_rect.end.y - btn_h - (8.0 if not is_desk else 10.0)
		var by1 := by2 - btn_h - gap_b
		var half_w := floorf((rw - gap_b) * 0.5)
		_follow_rect = Rect2(roundf(rx0), roundf(by1), half_w, btn_h)
		_control_rect = Rect2(roundf(rx0 + half_w + gap_b), roundf(by1), rw - half_w - gap_b, btn_h)
		var side_w := floorf((rw - gap_b * 2.0) * 0.30)
		_chat_rect = Rect2(roundf(rx0), roundf(by2), side_w, btn_h)
		_cfg_rect = Rect2(roundf(rx0 + side_w + gap_b), roundf(by2), side_w, btn_h)
		_cta_rect = Rect2(roundf(rx0 + (side_w + gap_b) * 2.0), roundf(by2), rw - (side_w + gap_b) * 2.0, btn_h)
	else:
		## Legacy roster mode draws NO chat / settings keycaps. The rects must therefore be empty,
		## otherwise invisible hitboxes would silently fire companion_chat / companion_settings.
		_chat_rect = Rect2()
		_cfg_rect = Rect2()
		_follow_rect = Rect2()
		_control_rect = Rect2()
	_layout_dirty = false
	_layout_vp_size = vs


func _collect_hit_rects() -> Dictionary:
	var hits: Dictionary = {"close": _close_rect}
	for i in range(_tile_hits.size()):
		hits["tile_%d" % i] = _tile_hits[i]["rect"]
	for i in range(_ugc_hits.size()):
		hits["ugc_%d" % i] = _ugc_hits[i]["rect"]
	## R2-X: the gift keycap is only hit-tested when it actually has area AND is really drawn.
	## In dual-resident mode Clover never gets a gift keycap, so an invisible rectangle must not
	## swallow hover / press state.
	var picker_hides_actions := _is_dual_resident_mode() and (_move_picker_open or _traits_editor_open)
	if _is_dual_resident_mode() and _traits_editor_open:
		if _traits_back_rect.has_area():
			hits["traits_back"] = _traits_back_rect
		if _traits_save_rect.has_area():
			hits["traits_save"] = _traits_save_rect
		var te_hits := _traits_editor.get_hit_rects()
		for tk in te_hits.keys():
			hits[String(tk)] = te_hits[tk]
	if not picker_hides_actions and not _selected_vid.is_empty() and _cta_rect.has_area() and not (_is_dual_resident_mode() and _selected_vid == "clover"):
		hits["cta"] = _cta_rect
	if not picker_hides_actions and _chat_rect.has_area():
		hits["chat"] = _chat_rect
	if not picker_hides_actions and _cfg_rect.has_area():
		hits["cfg"] = _cfg_rect
	if not picker_hides_actions and _follow_rect.has_area():
		hits["follow"] = _follow_rect
	if not picker_hides_actions and _control_rect.has_area():
		hits["control"] = _control_rect
	if not picker_hides_actions and _edit_traits_rect.has_area():
		hits["edit_traits"] = _edit_traits_rect
	if _add_resident_rect.has_area():
		hits["add_res"] = _add_resident_rect
	if _build_home_rect.has_area():
		hits["build_home"] = _build_home_rect
	if _move_home_rect.has_area():
		hits["move_home"] = _move_home_rect
	for i in range(_move_choice_hits.size()):
		hits["mv_choice_%d" % i] = _move_choice_hits[i]["rect"]
	if _move_prev_rect.has_area():
		hits["mv_prev"] = _move_prev_rect
	if _move_next_rect.has_area():
		hits["mv_next"] = _move_next_rect
	if _page_prev_rect.has_area():
		hits["page_prev"] = _page_prev_rect
	if _page_next_rect.has_area():
		hits["page_next"] = _page_next_rect
	return hits


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	_kstate.update(self, event, _collect_hit_rects())
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN or mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			var mp_w := mb.position
			if _is_dual_resident_mode() and _move_picker_open and _lcd_rect.has_point(mp_w):
				var elig_w := _eligible_move_homes(_selected_vid)
				var per_mv := _move_picker_per_page()
				var mv_pages := maxi(1, ceili(float(elig_w.size()) / float(maxi(1, per_mv))))
				if mv_pages > 1:
					_move_page = clampi(_move_page + (1 if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1), 0, mv_pages - 1)
					queue_redraw()
					accept_event()
					return
			var ids_w := _dual_resident_ids()
			if _is_dual_resident_mode() and ids_w.size() > 4:
				var pages_w := ceili(float(ids_w.size()) / 4.0)
				_list_page = clampi(_list_page + (1 if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1), 0, maxi(0, pages_w - 1))
				queue_redraw()
				accept_event()
				return
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			if _is_dual_resident_mode() and _traits_editor_open:
				ValleyPocketUiTheme.play_sfx("close", self)
				close_traits_editor()
				accept_event()
				return
			ValleyPocketUiTheme.play_sfx("close", self)
			close_modal()
			accept_event()
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		var mp := mb.position
		if _close_rect.has_point(mp) or not _panel_rect.has_point(mp):
			ValleyPocketUiTheme.play_sfx("close", self)
			close_modal()
			accept_event()
			return
		if _add_resident_rect.has_area() and _add_resident_rect.has_point(mp):
			ValleyPocketUiTheme.play_sfx("confirm", self)
			close_modal(true)
			create_resident_requested.emit()
			accept_event()
			return
		if _build_home_rect.has_area() and _build_home_rect.has_point(mp):
			ValleyPocketUiTheme.play_sfx("confirm", self)
			close_modal(true)
			build_home_requested.emit("")
			accept_event()
			return
		if _is_dual_resident_mode() and _traits_editor_open:
			if _traits_back_rect.has_area() and _traits_back_rect.has_point(mp):
				ValleyPocketUiTheme.play_sfx("tab", self)
				close_traits_editor()
				accept_event()
				return
			if _traits_save_rect.has_area() and _traits_save_rect.has_point(mp):
				_save_traits_editor()
				accept_event()
				return
			var hres := _traits_editor.handle_click(mp, self)
			if bool(hres.get("handled", false)):
				queue_redraw()
			accept_event()
			return
		if _move_prev_rect.has_area() and _move_prev_rect.has_point(mp):
			_move_page = maxi(0, _move_page - 1)
			ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw()
			accept_event()
			return
		if _move_next_rect.has_area() and _move_next_rect.has_point(mp):
			var elig_np := _eligible_move_homes(_selected_vid)
			var mv_pages_n := maxi(1, ceili(float(elig_np.size()) / float(maxi(1, _move_picker_per_page()))))
			_move_page = mini(mv_pages_n - 1, _move_page + 1)
			ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw()
			accept_event()
			return
		for mch in _move_choice_hits:
			if (mch["rect"] as Rect2).has_point(mp):
				var chosen_hid := String(mch["home_id"])
				_move_picker_open = false
				_move_page = 0
				ValleyPocketUiTheme.play_sfx("confirm", self)
				move_home_requested.emit(_selected_vid, chosen_hid)
				queue_redraw()
				accept_event()
				return
		if _move_home_rect.has_area() and _move_home_rect.has_point(mp):
			var elig := _eligible_move_homes(_selected_vid)
			if elig.size() == 1:
				_move_picker_open = false
				_move_page = 0
				ValleyPocketUiTheme.play_sfx("confirm", self)
				move_home_requested.emit(_selected_vid, elig[0])
			elif elig.size() >= 2:
				_move_picker_open = not _move_picker_open
				_move_page = 0
				ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw()
			accept_event()
			return
		if not _move_picker_open and _edit_traits_rect.has_area() and _edit_traits_rect.has_point(mp):
			ValleyPocketUiTheme.play_sfx("tab", self)
			open_traits_editor(_selected_vid)
			accept_event()
			return
		if _page_prev_rect.has_area() and _page_prev_rect.has_point(mp):
			_list_page = maxi(0, _list_page - 1)
			ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw()
			accept_event()
			return
		if _page_next_rect.has_area() and _page_next_rect.has_point(mp):
			var pages_n := ceili(float(_dual_resident_ids().size()) / 4.0)
			_list_page = mini(maxi(0, pages_n - 1), _list_page + 1)
			ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw()
			accept_event()
			return
		for th in _tile_hits:
			if (th["rect"] as Rect2).has_point(mp):
				_selected_vid = String(th["vid"])
				_selected_ugc_slot = 0
				_move_picker_open = false
				_move_page = 0
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw()
				accept_event()
				return
		for uh in _ugc_hits:
			if (uh["rect"] as Rect2).has_point(mp):
				_selected_ugc_slot = int(uh["idx"])
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw()
				accept_event()
				return
		var picker_blocks := _is_dual_resident_mode() and _move_picker_open
		if not picker_blocks and _chat_rect.has_area() and _chat_rect.has_point(mp):
			ValleyPocketUiTheme.play_sfx("confirm", self)
			close_modal()
			companion_chat_requested.emit()
			accept_event()
			return
		if not picker_blocks and _cfg_rect.has_area() and _cfg_rect.has_point(mp):
			ValleyPocketUiTheme.play_sfx("tab", self)
			close_modal()
			companion_settings_requested.emit()
			accept_event()
			return
		if not picker_blocks and _follow_rect.has_area() and _follow_rect.has_point(mp):
			ValleyPocketUiTheme.play_sfx("confirm", self)
			follow_resident_requested.emit(_selected_vid, not is_camera_following_resident(_selected_vid))
			queue_redraw()
			accept_event()
			return
		if not picker_blocks and _control_rect.has_area() and _control_rect.has_point(mp):
			ValleyPocketUiTheme.play_sfx("confirm", self)
			control_resident_requested.emit(_selected_vid, not _is_controlling_resident(_selected_vid))
			queue_redraw()
			accept_event()
			return
		if not picker_blocks and not _selected_vid.is_empty():
			var is_camper := (not _is_dual_resident_mode()) and (villagers != null and not villagers.roster.has(_selected_vid))
			var self_gift_blocked := _is_dual_resident_mode() and _selected_vid == "clover"
			if _cta_rect.has_area() and _cta_rect.has_point(mp) and not self_gift_blocked:
				ValleyPocketUiTheme.play_sfx("confirm", self)
				var cv := _selected_vid
				if is_camper:
					close_modal(true)
					recruit_camper_requested.emit(cv)
				else:
					close_modal(true)
					gift_villager_requested.emit(cv)
				accept_event()
				return


func _draw() -> void:
	if not is_open:
		return
	if _layout_dirty or _layout_vp_size != size:
		_compute_layout()
	_tile_hits.clear()
	_ugc_hits.clear()
	_move_choice_hits.clear()
	_move_home_rect = Rect2()
	_move_prev_rect = Rect2()
	_move_next_rect = Rect2()
	_edit_traits_rect = Rect2()
	_traits_back_rect = Rect2()
	_traits_save_rect = Rect2()
	var f := M.get_body_font()
	if f == null:
		return

	var is_desk := (_ui_tier == M.TIER_DESKTOP)
	var dual := _is_dual_resident_mode()
	var pad := 10.0 if not is_desk else 14.0
	var hdr_h := 36.0 if not is_desk else 40.0

	draw_rect(Rect2(Vector2.ZERO, size), M.COL_BACKDROP, true)
	M.draw_chassis(self, _panel_rect, true, M.COL_PANEL)

	# Header: Rainbow emblem + title + groove + close keycap
	var cnt := villagers.get_villager_count() if villagers != null else 0
	var hdr := "家园伙伴" if dual else ("伙伴名录 %d/10" % cnt)
	var hx := roundf(_panel_rect.position.x + pad)
	var y_mid := roundf(_panel_rect.position.y + hdr_h * 0.5)
	var eh := 12.0 if is_desk else 10.0
	var ew := M.draw_rainbow_emblem(self, Vector2(hx, roundf(y_mid - (eh + 2.0) * 0.5)), eh)
	hx += ew + 7.0
	M.draw_text(self, f, Vector2(hx, M.text_baseline_y(_panel_rect.position.y, hdr_h, 12)), hdr, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
	if is_desk:
		var vent_anchor_x := _build_home_rect.position.x if _build_home_rect.has_area() else (_add_resident_rect.position.x if _add_resident_rect.has_area() else _close_rect.position.x)
		M.draw_vent_louvers(self, vent_anchor_x - 10.0, roundf(y_mid - 5.0), 5, 10.0)
	M.draw_engraved_groove(self, _panel_rect.position.x + 10.0, roundf(_panel_rect.position.y + hdr_h), _panel_rect.size.x - 20.0)
	if _build_home_rect.has_area():
		var face_bh := M.draw_keycap(self, _build_home_rect, "normal", _kstate.is_pressed("build_home"), _kstate.is_hovered("build_home"))
		M.draw_text(self, f, Vector2(face_bh.position.x, M.text_baseline_y(face_bh.position.y, face_bh.size.y, 12)), M.fit_text_px("+ 建新屋", face_bh.size.x - 4.0, 12), HORIZONTAL_ALIGNMENT_CENTER, face_bh.size.x, 12, M.COL_INK_DEEP)
	if _add_resident_rect.has_area():
		var face_add := M.draw_keycap(self, _add_resident_rect, "mint", _kstate.is_pressed("add_res"), _kstate.is_hovered("add_res"))
		var add_lbl := "+ 新增居民"
		var add_fs := 12
		M.draw_text(self, f, Vector2(face_add.position.x, M.text_baseline_y(face_add.position.y, face_add.size.y, add_fs)), M.fit_text_px(add_lbl, face_add.size.x - 4.0, add_fs), HORIZONTAL_ALIGNMENT_CENTER, face_add.size.x, add_fs, M.COL_ON_INK)
	M.draw_icon_keycap(self, _close_rect, "close", "", "normal", _kstate.is_pressed("close"), _kstate.is_hovered("close"))

	# Single Recessed LCD split by 1px vertical hairline (hidden while full-width subview is open)
	M.draw_lcd_screen(self, _lcd_rect, false, true)
	var div_x := _lcd_rect.position.x + _left_w
	if not (dual and (_move_picker_open or _traits_editor_open)):
		M.draw_hairline(self, div_x, _lcd_rect.position.y + 8.0, _lcd_rect.size.y - 16.0, true)

	var reg: ValleyCharacterRegistry = ValleyCharacterRegistry.get_shared(catalog)
	if dual:
		_draw_dual_resident_card(f, reg, div_x, is_desk)
	else:
		_draw_legacy_roster_card(f, reg, div_x, is_desk)


func _move_picker_per_page() -> int:
	var is_desk := (_ui_tier == M.TIER_DESKTOP)
	var pad_p := 12.0 if is_desk else 8.0
	var hdr_h := 24.0 if is_desk else 22.0
	var y_pick := _lcd_rect.position.y + pad_p + hdr_h + 8.0
	var avail_h := _lcd_rect.end.y - pad_p - y_pick
	var row_h := 26.0 if is_desk else 24.0
	var row_gap := 5.0 if is_desk else 4.0
	var nav_h := (22.0 if is_desk else 20.0) + 6.0
	return maxi(2, int(floor((avail_h - nav_h + row_gap) / (row_h + row_gap))))


func _draw_dual_resident_card(f: Font, reg: ValleyCharacterRegistry, div_x: float, is_desk: bool) -> void:
	if _selected_vid.is_empty():
		M.draw_empty_state(self, _lcd_rect, "users", "暂无同行伙伴", "")
		return

	var vdef := db.get_villager_def(_selected_vid) if db != null else {}
	var disp_name := _resident_display_name(_selected_vid)
	if _traits_editor_open:
		_page_prev_rect = Rect2()
		_page_next_rect = Rect2()
		var pad_t := 10.0 if is_desk else (6.0 if _lcd_rect.size.y < 215.0 else 8.0)
		var px0_t := _lcd_rect.position.x + pad_t
		var pw_t := _lcd_rect.size.x - pad_t * 2.0
		var py0_t := _lcd_rect.position.y + pad_t
		var hdr_h_t := 26.0 if is_desk else 24.0
		var save_w := 56.0
		var back_w := 50.0
		_traits_save_rect = Rect2(roundf(px0_t + pw_t - save_w), roundf(py0_t), save_w, hdr_h_t)
		_traits_back_rect = Rect2(roundf(_traits_save_rect.position.x - 6.0 - back_w), roundf(py0_t), back_w, hdr_h_t)
		var face_bk := M.draw_keycap(self, _traits_back_rect, "normal", _kstate.is_pressed("traits_back"), _kstate.is_hovered("traits_back"))
		M.draw_text(self, f, Vector2(face_bk.position.x, M.text_baseline_y(face_bk.position.y, face_bk.size.y, 12)), "返回", HORIZONTAL_ALIGNMENT_CENTER, face_bk.size.x, 12, M.COL_INK_DEEP)
		var face_sv := M.draw_keycap(self, _traits_save_rect, "coral", _kstate.is_pressed("traits_save"), _kstate.is_hovered("traits_save"))
		M.draw_text(self, f, Vector2(face_sv.position.x, M.text_baseline_y(face_sv.position.y, face_sv.size.y, 12)), "保存", HORIZONTAL_ALIGNMENT_CENTER, face_sv.size.x, 12, M.COL_HOT_INK)
		var title_tr := "%s · 特质" % disp_name
		M.draw_text(self, f, Vector2(px0_t, M.text_baseline_y(py0_t, hdr_h_t, 12)), M.fit_text_px(title_tr, maxf(60.0, _traits_back_rect.position.x - px0_t - 8.0), 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
		M.draw_hairline(self, px0_t, py0_t + hdr_h_t + 3.0, pw_t)
		var body_y_t := py0_t + hdr_h_t + (7.0 if is_desk else 5.0)
		var body_r_t := Rect2(px0_t, body_y_t, pw_t, maxf(96.0, _lcd_rect.end.y - pad_t - body_y_t))
		_traits_editor.draw_into(self, f, body_r_t, is_desk, _kstate)
		return
	var elig_top := _eligible_move_homes(_selected_vid)
	if elig_top.size() < 2:
		_move_picker_open = false
		_move_page = 0
	if _move_picker_open and elig_top.size() >= 2:
		# R2-P3-2: Full-LCD-width single-column move-home picker with pagination so even max-length
		# 24-CJK-char home names render with 0 truncation and 0 overlap at both 1320x828 and 540x360!
		_page_prev_rect = Rect2()
		_page_next_rect = Rect2()
		var pad_p := 12.0 if is_desk else 8.0
		var px0 := _lcd_rect.position.x + pad_p
		var pw_p := _lcd_rect.size.x - pad_p * 2.0
		var py0 := _lcd_rect.position.y + pad_p
		var hdr_h := 24.0 if is_desk else 22.0
		var mv_w := 52.0
		_move_home_rect = Rect2(roundf(px0 + pw_p - mv_w), roundf(py0), mv_w, hdr_h)
		var face_mv := M.draw_keycap(self, _move_home_rect, "mint", _kstate.is_pressed("move_home"), _kstate.is_hovered("move_home") or true)
		M.draw_text(self, f, Vector2(face_mv.position.x, M.text_baseline_y(face_mv.position.y, face_mv.size.y, 12)), "收起", HORIZONTAL_ALIGNMENT_CENTER, face_mv.size.x, 12, M.COL_ON_INK)
		var title_mv := "选择新住所 · %s" % disp_name
		M.draw_text(self, f, Vector2(px0, M.text_baseline_y(py0, hdr_h, 12)), M.fit_text_px(title_mv, maxf(80.0, pw_p - mv_w - 8.0), 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
		M.draw_hairline(self, px0, py0 + hdr_h + 3.0, pw_p)

		var y_pick := py0 + hdr_h + 8.0
		var bot_lim := _lcd_rect.end.y - pad_p
		var avail_h := bot_lim - y_pick
		var row_h := 26.0 if is_desk else 24.0
		var row_gap := 5.0 if is_desk else 4.0
		var nav_h := 22.0 if is_desk else 20.0
		var fits_all := float(elig_top.size()) * row_h + float(maxi(0, elig_top.size() - 1)) * row_gap <= avail_h
		var per_pg := elig_top.size() if fits_all else maxi(2, int(floor((avail_h - nav_h - 6.0 + row_gap) / (row_h + row_gap))))
		var mv_pages := maxi(1, ceili(float(elig_top.size()) / float(per_pg)))
		_move_page = clampi(_move_page, 0, mv_pages - 1)
		var start_m := _move_page * per_pg
		var end_m := mini(elig_top.size(), start_m + per_pg)
		for ci in range(end_m - start_m):
			var ch_hid := elig_top[start_m + ci]
			var ch_rect := Rect2(roundf(px0), roundf(y_pick + float(ci) * (row_h + row_gap)), pw_p, row_h)
			var ch_key := "mv_choice_%d" % ci
			var ch_face := M.draw_keycap(self, ch_rect, "normal", _kstate.is_pressed(ch_key), _kstate.is_hovered(ch_key))
			var ch_nm := String(kernel.call("get_home_display_name", ch_hid)) if (kernel != null and kernel.has_method("get_home_display_name")) else "住宅"
			M.draw_text(self, f, Vector2(ch_face.position.x + 8.0, M.text_baseline_y(ch_face.position.y, ch_face.size.y, 12)), M.fit_text_px(ch_nm, ch_face.size.x - 16.0, 12), HORIZONTAL_ALIGNMENT_LEFT, ch_face.size.x - 16.0, 12, M.COL_INK_DEEP)
			_move_choice_hits.append({"rect": ch_rect, "home_id": ch_hid})
		if mv_pages > 1:
			var rows_m := end_m - start_m
			var nav_y := y_pick + float(rows_m) * row_h + float(maxi(0, rows_m - 1)) * row_gap + 6.0
			var nav_w := 28.0
			_move_prev_rect = Rect2(roundf(px0), roundf(nav_y), nav_w, nav_h)
			_move_next_rect = Rect2(roundf(px0 + pw_p - nav_w), roundf(nav_y), nav_w, nav_h)
			M.draw_icon_keycap(self, _move_prev_rect, "chevron_left", "", "normal", _kstate.is_pressed("mv_prev"), _kstate.is_hovered("mv_prev"))
			M.draw_icon_keycap(self, _move_next_rect, "chevron_right", "", "normal", _kstate.is_pressed("mv_next"), _kstate.is_hovered("mv_next"))
			var mv_pg_lbl := "%d/%d" % [_move_page + 1, mv_pages]
			M.draw_text(self, f, Vector2(px0 + nav_w, M.text_baseline_y(nav_y, nav_h, 12)), mv_pg_lbl, HORIZONTAL_ALIGNMENT_CENTER, pw_p - nav_w * 2.0, 12, M.COL_SCREEN_DIM)
		return
	var ai_live := _is_ai_online(_selected_vid)
	var loc_lbl := "在线协作" if ai_live else _resident_activity_label(_selected_vid)
	loc_lbl = loc_lbl.replace("海岛", "家园")

	# Left Showcase Bay: resident tiles (pure view switch, NEVER a control claim) + full-body sprite
	var ids := _dual_resident_ids()
	var multi_n := ids.size() > 2
	var lx0 := _lcd_rect.position.x + (8.0 if multi_n else 10.0)
	var lw := _left_w - (16.0 if multi_n else 20.0)
	var tile_gap := 6.0
	var tw := floorf((lw - tile_gap) * 0.5)
	var ty := _lcd_rect.position.y + (6.0 if multi_n else 8.0)
	var tiles_bottom := ty
	_page_prev_rect = Rect2()
	_page_next_rect = Rect2()
	if not multi_n:
		var tile_h := 56.0 if is_desk else 50.0
		for ti in range(ids.size()):
			var vid := ids[ti]
			var tr := Rect2(roundf(lx0 + float(ti) * (tw + tile_gap)), roundf(ty), tw, tile_h)
			var is_sel := (vid == _selected_vid)
			var tk := "tile_%d" % ti
			var face_t := M.draw_keycap(self, tr, "mint" if is_sel else "normal", _kstate.is_pressed(tk), _kstate.is_hovered(tk) or is_sel)
			if is_sel:
				M.draw_focus_brackets(self, tr, 0.0, M.COL_HOT)
			var tx := face_t.position.x + 4.0
			var avail_w := face_t.size.x - 8.0
			var nm_s := _resident_display_name(vid)
			M.draw_text(self, f, Vector2(tx, M.text_baseline_y(face_t.position.y + 3.0, 14.0, BODY_FS)), M.fit_text_px(nm_s, avail_w, BODY_FS), HORIZONTAL_ALIGNMENT_LEFT, -1, BODY_FS, M.COL_ON_INK if is_sel else M.COL_INK_DEEP)
			var bd_s := _resident_control_badge(vid)
			M.draw_text(self, f, Vector2(tx, M.text_baseline_y(face_t.position.y + 17.0, 14.0, BODY_FS)), M.fit_text_px(bd_s, avail_w, BODY_FS), HORIZONTAL_ALIGNMENT_LEFT, -1, BODY_FS, M.COL_INK_DEEP if is_sel else M.COL_SCREEN_DIM)
			var follow_lbl := "跟随中" if is_camera_following_resident(vid) else "未跟随"
			M.draw_text(self, f, Vector2(tx, M.text_baseline_y(face_t.position.y + 31.0, 14.0, BODY_FS)), M.fit_text_px(follow_lbl, avail_w, BODY_FS), HORIZONTAL_ALIGNMENT_LEFT, -1, BODY_FS, M.COL_ACCENT_TEXT if is_camera_following_resident(vid) else M.COL_SCREEN_DIM)
			_tile_hits.append({"rect": tr, "vid": vid})
		tiles_bottom = ty + tile_h
	else:
		# P2-05: single-column wide row list (4 rows/page) at strict >= 12px Zpix font floor
		# so 10-char names + 4-char authority badges NEVER truncate or overlap at 1320x828 or 540x360!
		var per_pg := 4
		var pages := maxi(1, ceili(float(ids.size()) / float(per_pg)))
		_list_page = clampi(_list_page, 0, pages - 1)
		var start_idx := _list_page * per_pg
		var end_idx := mini(ids.size(), start_idx + per_pg)
		var tile_h := 28.0 if is_desk else 26.0
		var row_gap := 5.0 if is_desk else 4.0
		for slot_i in range(end_idx - start_idx):
			var vid := ids[start_idx + slot_i]
			var tr := Rect2(roundf(lx0), roundf(ty + float(slot_i) * (tile_h + row_gap)), lw, tile_h)
			var is_sel := (vid == _selected_vid)
			var tk := "tile_%d" % slot_i
			var face_t := M.draw_keycap(self, tr, "mint" if is_sel else "normal", _kstate.is_pressed(tk), _kstate.is_hovered(tk) or is_sel)
			if is_sel:
				M.draw_focus_brackets(self, tr, 0.0, M.COL_HOT)
			var tx := face_t.position.x + 5.0
			var is_fol_t := is_camera_following_resident(vid)
			var led_space := 10.0 if is_fol_t else 0.0
			var bd_s := _resident_control_badge(vid)
			var bd_px := M.measure_text_px(bd_s, 12)
			var bd_x := roundf(face_t.end.x - 5.0 - led_space - bd_px)
			var nm_avail_w := maxf(24.0, bd_x - tx - 6.0)
			var nm_s := _resident_display_name(vid)
			var row_by := M.text_baseline_y(face_t.position.y, face_t.size.y, 12)
			M.draw_text(self, f, Vector2(tx, row_by), M.fit_text_px(nm_s, nm_avail_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ON_INK if is_sel else M.COL_INK_DEEP)
			M.draw_text(self, f, Vector2(bd_x, row_by), bd_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP if is_sel else M.COL_SCREEN_DIM)
			if is_fol_t:
				M.draw_led(self, Vector2(face_t.end.x - 9.0, roundf(face_t.position.y + (face_t.size.y - 6.0) * 0.5)), true)
			_tile_hits.append({"rect": tr, "vid": vid})
		var rows_drawn := end_idx - start_idx
		tiles_bottom = ty + float(rows_drawn) * tile_h + float(maxi(0, rows_drawn - 1)) * row_gap
		if pages > 1:
			var pg_y := tiles_bottom + (5.0 if is_desk else 4.0)
			var pg_h := 22.0 if is_desk else 20.0
			var nav_w := 24.0
			_page_prev_rect = Rect2(roundf(lx0), roundf(pg_y), nav_w, pg_h)
			_page_next_rect = Rect2(roundf(lx0 + lw - nav_w), roundf(pg_y), nav_w, pg_h)
			M.draw_icon_keycap(self, _page_prev_rect, "chevron_left", "", "normal", _kstate.is_pressed("page_prev"), _kstate.is_hovered("page_prev"))
			M.draw_icon_keycap(self, _page_next_rect, "chevron_right", "", "normal", _kstate.is_pressed("page_next"), _kstate.is_hovered("page_next"))
			var pg_lbl := "%d/%d" % [_list_page + 1, pages]
			M.draw_text(self, f, Vector2(lx0 + nav_w, M.text_baseline_y(pg_y, pg_h, 12)), pg_lbl, HORIZONTAL_ALIGNMENT_CENTER, lw - nav_w * 2.0, 12, M.COL_SCREEN_DIM)
			tiles_bottom = pg_y + pg_h

	var port_top := tiles_bottom + (6.0 if multi_n else 8.0)
	var port_h := _lcd_rect.end.y - port_top - 8.0
	var port_sz := maxf(24.0, minf(lw, port_h))
	var port_r := Rect2(roundf(lx0 + (lw - port_sz) * 0.5), roundf(port_top + (port_h - port_sz) * 0.5), port_sz, port_sz)
	var p_bg := Color.html(String(vdef.get("nameplate_bg", "#EADAC6"))).lerp(Color("#FCF9F1"), 0.78)
	M.draw_cozy_card(self, port_r, p_bg, Color("#CFC4AE"), Color("#E2DAC7"), 4.0)
	var ped_w := roundf(port_sz * 0.58)
	M._draw_round_box(self, Rect2(roundf(port_r.position.x + (port_sz - ped_w) * 0.5), port_r.end.y - 16.0, ped_w, 8.0), Color("#E3D9C4"), Color(0, 0, 0, 0), 0, 4)
	var body_tex := _get_full_body_tex(reg, _selected_vid)
	if body_tex != null:
		M.draw_pixel_thumb(self, body_tex, Rect2(port_r.position + Vector2(6.0, 6.0), port_r.size - Vector2(12.0, 12.0)))

	# Right Bay: Clean Name + Role + Current Location + Follow / Control / Chat / Settings / Gift
	var r_pad := 14.0 if is_desk else 10.0
	var rx := div_x + r_pad
	var rw := _lcd_rect.end.x - rx - r_pad
	var ry := _lcd_rect.position.y + (10.0 if is_desk else 8.0)

	var ctl_raw := _resident_control_badge(_selected_vid)
	var ctl_fs := 12
	var ctl_badge := M.fit_text_px(ctl_raw, 64.0, ctl_fs)
	var ctl_px := M.measure_text_px(ctl_badge, ctl_fs)
	M.draw_text(self, f, Vector2(rx, M.text_baseline_y(ry, 18.0, 12)), M.fit_text_px(disp_name, rw - ctl_px - 8.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
	M.draw_text(self, f, Vector2(rx, M.text_baseline_y(ry + 20.0, 14.0, 12)), _resident_role_label(_selected_vid), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
	var ctl_badge_x := rx + rw - ctl_px
	M.draw_text(self, f, Vector2(ctl_badge_x, M.text_baseline_y(ry, 18.0, ctl_fs)), ctl_badge, HORIZONTAL_ALIGNMENT_LEFT, -1, ctl_fs, M.COL_ACCENT_TEXT)

	var y_loc := ry + (40.0 if is_desk else 36.0)
	M.draw_hairline(self, rx, y_loc - 6.0, rw)

	var pill_h := 24.0 if is_desk else 22.0
	var pill_y := y_loc + 2.0
	var st_r := Rect2(rx, pill_y, rw, pill_h)
	M._draw_round_box(self, st_r, Color("#EDF6EE") if ai_live else Color("#FAF3DF"), M.COL_METER if ai_live else M.COL_GOLD, 1, 8)
	if ai_live:
		M.draw_led(self, Vector2(st_r.position.x + 9.0, roundf(st_r.position.y + (pill_h - 6.0) * 0.5)), true)
	else:
		M.draw_colored_led(self, Vector2(st_r.position.x + 9.0, roundf(st_r.position.y + (pill_h - 6.0) * 0.5)), true, M.COL_GOLD, Color("#FFF7CC"))
	M.draw_text(self, f, Vector2(st_r.position.x + 21.0, M.text_baseline_y(st_r.position.y, pill_h, 12)), M.fit_text_px(loc_lbl, rw - 28.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT if ai_live else Color("#6C4F1A"))

	# Housing row: displays resident's current home name + crisp "搬家" action when other built homes exist
	var y_home := pill_y + pill_h + (6.0 if is_desk else 5.0)
	var home_row_h := 24.0 if is_desk else 22.0
	var elig_homes := elig_top
	var home_lbl := "住所·" + _resident_home_display_name(_selected_vid)
	var home_lbl_w := rw
	if not elig_homes.is_empty():
		var mv_w := 46.0
		_move_home_rect = Rect2(roundf(rx + rw - mv_w), roundf(y_home), mv_w, home_row_h)
		home_lbl_w = maxf(48.0, rw - mv_w - 4.0)
		var face_mv := M.draw_keycap(self, _move_home_rect, "normal", _kstate.is_pressed("move_home"), _kstate.is_hovered("move_home"))
		M.draw_text(self, f, Vector2(face_mv.position.x, M.text_baseline_y(face_mv.position.y, face_mv.size.y, 12)), "搬家", HORIZONTAL_ALIGNMENT_CENTER, face_mv.size.x, 12, M.COL_INK_DEEP)
	M.draw_text(self, f, Vector2(rx, M.text_baseline_y(y_home, home_row_h, 12)), M.fit_text_px(home_lbl, home_lbl_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)

	# Traits / hobbies / chronotype summary row + direct edit keycap
	var tr_st := _get_resident_state(_selected_vid)
	if tr_st != null:
		var y_traits := y_home + home_row_h + (5.0 if is_desk else 4.0)
		var traits_row_h := 24.0 if is_desk else 22.0
		var tr_btn_w := 46.0
		_edit_traits_rect = Rect2(roundf(rx + rw - tr_btn_w), roundf(y_traits), tr_btn_w, traits_row_h)
		var tr_lbl_w := maxf(48.0, rw - tr_btn_w - 6.0)
		var face_tr := M.draw_keycap(self, _edit_traits_rect, "normal", _kstate.is_pressed("edit_traits"), _kstate.is_hovered("edit_traits"))
		M.draw_text(self, f, Vector2(face_tr.position.x, M.text_baseline_y(face_tr.position.y, face_tr.size.y, 12)), "特质", HORIZONTAL_ALIGNMENT_CENTER, face_tr.size.x, 12, M.COL_INK_DEEP)
		var tr_sum := IsleResidentTraitsScript.format_summary_for_width(
			tr_st.traits,
			tr_st.hobbies,
			tr_st.chronotype,
			tr_lbl_w,
			func(s: String) -> float: return M.measure_text_px(s, 12),
			tr_st.duties
		)
		var has_custom_tr := not IsleResidentTraitsScript.is_default_empty(tr_st.traits, tr_st.hobbies, tr_st.chronotype, tr_st.duties)
		M.draw_text(self, f, Vector2(rx, M.text_baseline_y(y_traits, traits_row_h, 12)), tr_sum, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP if has_custom_tr else M.COL_SCREEN_DIM)

	# Row 1: camera follow / player control (both are explicit intent; a tile click is only a view).
	if _follow_rect.has_area():
		var is_fol := is_camera_following_resident(_selected_vid)
		M.draw_icon_keycap(self, _follow_rect, "pin", "取消跟随" if is_fol else "跟随", "mint" if is_fol else "normal", _kstate.is_pressed("follow"), _kstate.is_hovered("follow"))
	if _control_rect.has_area():
		var is_ctl := _is_controlling_resident(_selected_vid)
		M.draw_icon_keycap(self, _control_rect, "hand", "放手" if is_ctl else "操控", "coral" if is_ctl else "normal", _kstate.is_pressed("control"), _kstate.is_hovered("control"))
	# Row 2: Island Chat + Companion Settings + Gift (self-gift is never offered).
	if _chat_rect.has_area():
		M.draw_icon_keycap(self, _chat_rect, "chat", "聊天", "mint", _kstate.is_pressed("chat"), _kstate.is_hovered("chat"))
	if _cfg_rect.has_area():
		M.draw_icon_keycap(self, _cfg_rect, "gear", "接入", "normal", _kstate.is_pressed("cfg"), _kstate.is_hovered("cfg"))
	if _cta_rect.has_area() and _selected_vid != "clover":
		M.draw_icon_keycap(self, _cta_rect, "gift", "赠送礼物", "coral", _kstate.is_pressed("cta"), _kstate.is_hovered("cta"))


func _draw_legacy_roster_card(f: Font, reg: ValleyCharacterRegistry, div_x: float, is_desk: bool) -> void:
	var ids := _display_ids()
	var pad := 6.0 if not is_desk else 8.0
	var gap := 5.0 if not is_desk else 6.0
	var tw := floorf((_left_w - pad * 2.0 - gap) * 0.5)
	var th := floorf((_lcd_rect.size.y - pad * 2.0 - gap * 4.0) / 5.0)
	for i in range(mini(10, ids.size())):
		var vid := ids[i]
		var col := i % 2
		var row := i / 2
		var tr := Rect2(_lcd_rect.position.x + pad + float(col) * (tw + gap), _lcd_rect.position.y + pad + float(row) * (th + gap), tw, th)
		var is_sel := (vid == _selected_vid)
		var is_camper := (villagers != null and not villagers.roster.has(vid))
		var tk := "tile_%d" % i
		var face_t := M.draw_keycap(self, tr, "mint" if is_sel else "normal", _kstate.is_pressed(tk), _kstate.is_hovered(tk) or is_sel)
		if is_sel:
			M.draw_focus_brackets(self, tr, 0.0, M.COL_HOT)
		var face := ValleyPocketUiTheme.get_character_face_icon(reg, "isle_npc_%s" % vid)
		var disp := db.get_npc_name(vid) if db != null else vid
		var fsz := 24.0 if not is_desk else 28.0
		var name_px := M.measure_text_px(disp, 12)
		# Narrow tiles: shrink the face before the two-character name collapses to one glyph.
		if face_t.size.x - fsz - 14.0 < name_px:
			fsz = clampf(floorf(face_t.size.x - name_px - 14.0), 16.0, fsz)
		if face != null:
			M.draw_pixel_thumb(self, face, Rect2(roundf(face_t.position.x + 3.0), roundf(face_t.position.y + (face_t.size.y - fsz) * 0.5), fsz, fsz))
		var tx_n := face_t.position.x + fsz + (4.0 if fsz < 24.0 else 5.0)
		var name_w := face_t.end.x - tx_n - (5.0 if fsz < 24.0 else 10.0)
		M.draw_text(self, f, Vector2(tx_n, M.text_baseline_y(face_t.position.y, face_t.size.y, 12)), M.fit_text_px(disp, name_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ON_INK if is_sel else M.COL_INK_DEEP)
		var ai_on := _is_ai_online(vid)
		var led_pos := Vector2(face_t.end.x - 8.0, face_t.position.y + 3.0)
		if ai_on:
			M.draw_led(self, led_pos, true)
		elif not is_camper:
			M.draw_colored_led(self, led_pos, true, M.COL_GOLD, Color("#FFF7CC"))
		_tile_hits.append({"rect": tr, "vid": vid})

	if _selected_vid.is_empty():
		return
	var rx := div_x + (10.0 if not is_desk else 14.0)
	var rw := _lcd_rect.end.x - rx - (10.0 if not is_desk else 14.0)
	var ry := _lcd_rect.position.y + (10.0 if not is_desk else 14.0)
	var vdef := db.get_villager_def(_selected_vid) if db != null else {}
	var is_camper_sel := (villagers != null and not villagers.roster.has(_selected_vid))
	var vrec: Dictionary = villagers.roster.get(_selected_vid, {}) as Dictionary if villagers != null else {}
	var disp_name := db.get_npc_name(_selected_vid) if db != null else String(vdef.get("name", _selected_vid))
	var p_zh := String(PERSONALITY_ZH.get(String(vdef.get("personality", "normal")), "友善"))
	var h_zh := String(HOBBY_ZH.get(String(vdef.get("hobby", "nature")), "自然派"))
	var bday := String(vdef.get("birthday", "5月12日"))

	var p_sz := 48.0 if not is_desk else 56.0
	var p_bg := Color.html(String(vdef.get("nameplate_bg", "#EADAC6"))).lerp(Color("#FAF6EA"), 0.72)
	M._draw_round_box(self, Rect2(rx, ry, p_sz, p_sz), p_bg, Color("#CFC4AE"), 1, 9)
	var sel_face := ValleyPocketUiTheme.get_character_face_icon(reg, "isle_npc_%s" % _selected_vid)
	if sel_face != null:
		M.draw_pixel_thumb(self, sel_face, Rect2(rx + 2.0, ry + 2.0, p_sz - 4.0, p_sz - 4.0))

	var ix := rx + p_sz + 10.0
	var info_w := rx + rw - ix
	M.draw_text(self, f, Vector2(ix, ry + 14.0), disp_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
	M.draw_text(self, f, Vector2(ix, ry + 28.0), M.fit_text_px("%s · %s · %s" % [p_zh, h_zh, bday], info_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
	var ai_live := _is_ai_online(_selected_vid)
	var st_lbl := "露营访客" if is_camper_sel else ("在线" if ai_live else (String(autonomy.call("get_activity_label", _selected_vid, not is_desk)) if (autonomy != null and autonomy.has_method("get_activity_label")) else "家园漫步"))
	st_lbl = st_lbl.replace("海岛", "家园")
	var st_w := minf(info_w, maxf(84.0, M.measure_text_px(st_lbl, 12) + 44.0))
	M.draw_badge_pill(self, Rect2(ix, ry + 34.0, st_w, 20.0), "tent" if is_camper_sel else ("sparkle" if ai_live else "sun"), st_lbl, Color("#EDF6EE") if ai_live else Color("#FAF3DF"), M.COL_METER if ai_live else M.COL_GOLD, M.COL_ACCENT_TEXT if ai_live else Color("#5F4820"))

	var y2 := ry + p_sz + 14.0
	M.draw_hairline(self, rx, y2 - 6.0, rw)
	var f_pts := int(vrec.get("friendship", 25))
	var tier := IsleVillagersScript.get_friendship_tier(f_pts) if not is_camper_sel else 0
	var tier_lbl := IsleVillagersScript.get_friendship_label(f_pts) if not is_camper_sel else "访客"
	M.draw_text(self, f, Vector2(rx, y2 + 12.0), tier_lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
	var hy := y2 + 18.0
	for hi in range(6):
		var hic := M.get_duotone_icon("heart", 12, not (hi < tier))
		if hic != null:
			draw_texture(hic, Vector2(rx + float(hi) * 15.0, hy))
	if bool(vrec.get("photo_given", false)):
		M.draw_badge_pill(self, Rect2(rx + 96.0, hy - 4.0, 68.0, 20.0), "star", "相框", Color("#FAF0CE"), M.COL_GOLD, Color("#5F4820"))

	var y3 := hy + 24.0
	M.draw_hairline(self, rx, y3 - 6.0, rw)
	var ugc_ids: Array = vrec.get("ugc_crafted", []) as Array
	var show_ids: Array = ugc_ids if not ugc_ids.is_empty() else (vdef.get("house_items", []) as Array)
	var ws_lbl := ("工作台 %d 件" % ugc_ids.size()) if not ugc_ids.is_empty() else "钟爱陈设"
	var ws_w := minf(rw, maxf(96.0, M.measure_text_px(ws_lbl, 12) + 42.0))
	M.draw_badge_pill(self, Rect2(rx, y3, ws_w, 20.0), "cube_plus", ws_lbl, Color("#FAF0CE"), M.COL_GOLD, Color("#5F4820"))
	var slot_sz := 42.0 if not is_desk else 48.0
	var slot_y := y3 + 26.0
	var sel_si := clampi(_selected_ugc_slot, 0, maxi(0, mini(3, show_ids.size()) - 1))
	for si in range(3):
		var sr := Rect2(rx + float(si) * (slot_sz + 10.0), slot_y, slot_sz, slot_sz)
		var has_u := si < show_ids.size()
		var is_sel_u := (has_u and si == sel_si)
		var sf := M.draw_slot_keytile(self, sr, is_sel_u, false, has_u and _kstate.is_hovered("ugc_%d" % si), has_u)
		if has_u:
			var iid := String(show_ids[si])
			var tex: Texture2D = thumb_baker.call("get_thumb", iid, "") as Texture2D if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
			if tex != null:
				M.draw_pixel_thumb(self, tex, sf)
			_ugc_hits.append({"rect": sr, "idx": si})
	if not show_ids.is_empty():
		var sel_iid := String(show_ids[sel_si])
		var sel_nm := db.get_item_name(sel_iid) if db != null else sel_iid
		M.draw_text(self, f, Vector2(rx, slot_y + slot_sz + 14.0), M.fit_text_px("「%s」" % sel_nm, rw, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)

	if is_camper_sel:
		M.draw_icon_keycap(self, _cta_rect, "tent", "邀请移居", "coral", _kstate.is_pressed("cta"), _kstate.is_hovered("cta"))
	else:
		M.draw_icon_keycap(self, _cta_rect, "gift", "赠礼", "coral", _kstate.is_pressed("cta"), _kstate.is_hovered("cta"))
