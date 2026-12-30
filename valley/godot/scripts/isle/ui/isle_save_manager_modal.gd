extends Control
class_name IsleSaveManagerModal
## MaiValley Rounded Millennium Homestead Save Console (`家园存档` / `启动选档`):
## - Supports BOTH `"startup"` mode (Startup Save Selection over live 3D HD-2D Harbor/Lake Vista)
##   and `"ingame"` mode (Live Save Manager: manual save, hot slot switch, backup recovery, export/import).
## - Renders clothed 3D voxel character portraits directly from each slot's `player_recipe + closet + designs`,
##   alongside biome (`海岛` / `湖区`), season, days lived, total bells, UGC count & timestamp.
## - Enforces two-step inline delete confirmation, zero-overwrite backup recovery promotion (`一键恢复存档`),
##   and portable `.mvsave.json` bundle export/import (including all referenced `ugc/*.json` blueprints).
## - Strictly ONE Coral primary CTA per view (MV-06): with zero saves the single `新建家园` keycap is primary;
##   once any save exists the selected save's `继续` CTA owns Coral and `新建家园` drops to a neutral secondary
##   (locked when all 3 fixed slots are taken). Empty slot cards carry descriptive copy only, never a 2nd CTA label.
## - Strictly `<= 2` container layers (`Chassis -> Recessed LCD`), zero pure-black pixels, zero keycap shortcut clutter,
##   and zero overflow/overlap across `1320x828` (`660x414`), `1920x1080` (`640x360`), `800x500`, and `540x360`.

const FrontendSfx = preload("res://scripts/isle/ui/isle_frontend_sfx.gd")
const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleSaveScript = preload("res://scripts/isle/core/isle_save.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const IsleClosetScript = preload("res://scripts/isle/player/isle_closet.gd")
const IsleDesignsScript = preload("res://scripts/isle/activities/isle_designs.gd")
const Maker = preload("res://scripts/valley_character_maker.gd")

signal enter_slot_requested(slot_id: String)
signal create_new_slot_requested()
signal manual_save_requested()
signal return_to_startup_requested()
signal slot_recovered(source_slot: String, restored_slot: String)
signal slot_imported(new_slot: String, src_path: String)
signal slot_exported(slot_id: String, out_path: String)
signal slot_deleted(slot_id: String)
signal preview_biome_changed(is_lake: bool, hemisphere: String)
signal preview_slot_changed(slot_info: Dictionary)
signal web_persist_confirmed_background(slot_id: String)
signal closed()

const CARDS_PER_PAGE: int = 3
const BUNDLES_PER_PAGE: int = 3
const WEB_MAX_IMPORT_BYTES: int = 16 * 1024 * 1024
const WEB_EXPORT_CACHE_KEEP: int = 3
const _STAGED_SLOTS_META: StringName = &"_mv_staged_fixed_slots"

const SEASON_META: Dictionary = {
	"spring": {"label": "春季", "icon": "sakura", "bg": "#FBF0F4", "bd": "#E5BAC9", "fg": "#8E3D58"},
	"summer": {"label": "夏季", "icon": "leaf", "bg": "#ECF6EC", "bd": "#AED4B2", "fg": "#286B3E"},
	"autumn": {"label": "秋季", "icon": "maple", "bg": "#FCF1E3", "bd": "#E4BC8E", "fg": "#8A4D1E"},
	"winter": {"label": "冬季", "icon": "snowflake", "bg": "#EAF3FA", "bd": "#B2CEE4", "fg": "#315E82"},
}

var save_store: IsleSaveScript = null
var is_open: bool = false
var mode: String = "startup" # "startup" | "ingame"
var can_return_to_title: bool = false
var active_slot_id: String = ""
var active_read_only: bool = false
var active_recovered_backup: bool = false
var active_volatile: bool = false
var _live_world_getter: Callable = Callable()

var slots: Array[Dictionary] = []
var selected_index: int = 0
var page: int = 0

var _open_generation: int = 0
var _closing_confirmed_slot_id: String = ""
var _slot_transition_pending: bool = false
var _pending_transition_sfx: String = ""
var simulate_web_persist_for_test: bool = false
var force_missing_web_bridge_for_test: bool = false
var _last_import_per_page: int = BUNDLES_PER_PAGE
var _cached_fixed_slots: Array[Dictionary] = []
var _cached_fixed_slots_gen: int = -1
var _cached_fixed_slots_store_id: int = 0
var _summary_disk_reads: int = 0
var _summary_cache_hits: int = 0
var _summary_invalidations: int = 0

var _sub_mode: String = "slots" # "slots" | "import"
var _bundles: Array[Dictionary] = []
var _selected_bundle_idx: int = 0
var _bundle_page: int = 0

var _confirm_delete_slot: String = ""
var _feedback_text: String = ""
var _feedback_is_error: bool = false
var _tab_anim_s: float = 1.0
var _cursor_phase_s: float = 0.0
var _slot_seat_px: Array[float] = []
const CARTRIDGE_FOCUS_SEAT_PX: float = 3.0
const CARTRIDGE_INSERT_SEAT_PX: float = 7.0
const CARTRIDGE_FOCUS_DUR_S: float = 0.095
const CARTRIDGE_INSERT_DUR_S: float = 0.11
var _web_upload_cb: Variant = null
var _web_upload_owner_id: int = 0
var force_web_ui_for_test: bool = false

var _tier: int = M.TIER_DESKTOP
var _is_compact: bool = false
var _kstate: M.KeycapState = M.KeycapState.new()
var _maker: Maker = null
var _portrait_cache: Dictionary = {} # slot_id -> {look, texture}
var _portrait_renders: int = 0
var _layout_dirty: bool = true
var _layout_vp_size: Vector2 = Vector2(-1.0, -1.0)

var _panel_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
var _header_save_rect: Rect2 = Rect2()
var _header_title_return_rect: Rect2 = Rect2()
var _lcd_rect: Rect2 = Rect2()
var _card_rects: Array[Dictionary] = [] # [{rect, index}]
var _pag_prev_rect: Rect2 = Rect2()
var _pag_next_rect: Rect2 = Rect2()
var _btn_new_rect: Rect2 = Rect2()
var _btn_import_rect: Rect2 = Rect2()
var _btn_delete_rect: Rect2 = Rect2()
var _btn_export_rect: Rect2 = Rect2()
var _btn_primary_rect: Rect2 = Rect2()
var _btn_confirm_del_rect: Rect2 = Rect2()
var _btn_cancel_del_rect: Rect2 = Rect2()

var _btn_imp_back_rect: Rect2 = Rect2()
var _btn_imp_browse_rect: Rect2 = Rect2()
var _btn_imp_folder_rect: Rect2 = Rect2()
var _btn_imp_apply_rect: Rect2 = Rect2()


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_process(false)
	resized.connect(_on_resized)


func _exit_tree() -> void:
	invalidate_slot_cache()
	_cleanup_web_import()
	IsleSaveScript.detach_modal_from_pending_web_ops(get_instance_id())
	_portrait_cache.clear()


func _is_web_runtime() -> bool:
	return OS.has_feature("web") or force_web_ui_for_test


func _ensure_web_import_bridge() -> void:
	if not OS.has_feature("web") or DisplayServer.get_name() == "headless":
		return
	if _web_upload_cb == null:
		_web_upload_cb = JavaScriptBridge.create_callback(_on_web_bundle_uploaded)
	var win := JavaScriptBridge.get_interface("window")
	if win == null:
		return
	_web_upload_owner_id = get_instance_id()
	win._mvSaveImportCb = _web_upload_cb
	win._mvSaveImportOwner = _web_upload_owner_id
	JavaScriptBridge.eval("""
		(function(maxBytes){
			if (!window._mvReadSaveFile) {
				window._mvReadSaveFile = function(f){
					var cb = window._mvSaveImportCb;
					if (!cb) return;
					if (!f) { cb('__ERR__:invalid_file'); return; }
					if (typeof f.size === 'number' && f.size > maxBytes) { cb('__ERR__:file_too_large'); return; }
					if (typeof f.size === 'number' && f.size <= 0) { cb('__ERR__:empty_file'); return; }
					try {
						var r = new FileReader();
						r.onload = function(){
							if (window._mvSaveImportCb) window._mvSaveImportCb(String(r.result || ''));
						};
						r.onerror = function(){
							if (window._mvSaveImportCb) window._mvSaveImportCb('__ERR__:read_failed');
						};
						r.onabort = function(){
							if (window._mvSaveImportCb) window._mvSaveImportCb('__ERR__:read_failed');
						};
						r.readAsText(f, 'UTF-8');
					} catch (_e) {
						if (window._mvSaveImportCb) window._mvSaveImportCb('__ERR__:read_failed');
					}
				};
			}
			var inp = document.getElementById('_mv_save_file_input');
			if (!inp && document.body) {
				inp = document.createElement('input');
				inp.id = '_mv_save_file_input';
				inp.type = 'file';
				inp.accept = '.json,.mvsave.json,application/json';
				inp.style.display = 'none';
				inp.setAttribute('aria-hidden', 'true');
				inp.addEventListener('change', function(ev){
					var files = ev.target && ev.target.files;
					var f = files && files[0];
					if (f && window._mvReadSaveFile) window._mvReadSaveFile(f);
				});
				document.body.appendChild(inp);
			}
			if (!window._mvSaveDropBound) {
				window._mvSaveDropBound = true;
				window.addEventListener('dragover', function(ev){
					ev.preventDefault();
					if (!window._mvSaveDropEnabled) {
						if (ev.dataTransfer) ev.dataTransfer.dropEffect = 'none';
						return;
					}
					if (ev.dataTransfer) ev.dataTransfer.dropEffect = 'copy';
				});
				window.addEventListener('drop', function(ev){
					ev.preventDefault();
					if (!window._mvSaveDropEnabled) {
						if (ev.dataTransfer) ev.dataTransfer.dropEffect = 'none';
						return;
					}
					var files = ev.dataTransfer && ev.dataTransfer.files;
					var f = files && files[0];
					if (window._mvReadSaveFile) window._mvReadSaveFile(f || null);
				});
			}
		})(%d);
	""" % WEB_MAX_IMPORT_BYTES, true)


func _enable_web_drop_zone() -> void:
	if not OS.has_feature("web") or DisplayServer.get_name() == "headless":
		return
	_ensure_web_import_bridge()
	JavaScriptBridge.eval("""
		(function(){
			if (typeof window._mvSetSaveDropEnabled === 'function') {
				window._mvSetSaveDropEnabled(true);
			} else {
				window._mvSaveDropEnabled = true;
			}
		})();
	""", true)


func _cleanup_web_import() -> void:
	var prev_cb: Variant = _web_upload_cb
	var owner_id := _web_upload_owner_id
	_web_upload_cb = null
	_web_upload_owner_id = 0
	if OS.has_feature("web") and (prev_cb != null or owner_id != 0):
		var win := JavaScriptBridge.get_interface("window")
		if win != null:
			var cur_owner: Variant = win._mvSaveImportOwner
			var same_owner: bool = (owner_id != 0 and cur_owner != null and int(cur_owner) == owner_id)
			var same_cb: bool = (prev_cb != null and bool(win._mvSaveImportCb == prev_cb))
			if same_owner or same_cb:
				JavaScriptBridge.eval("""
					(function(){
						if (typeof window._mvSetSaveDropEnabled === 'function') {
							window._mvSetSaveDropEnabled(false);
						} else {
							window._mvSaveDropEnabled = false;
						}
					})();
				""", true)
				win._mvSaveImportCb = null
				win._mvSaveImportOwner = 0
	var tmp_path := "user://web_upload_bundle.mvsave.json"
	if FileAccess.file_exists(tmp_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp_path))


func _on_resized() -> void:
	if is_open:
		_layout_dirty = true
		_compute_layout()
		queue_redraw()


static func _clone_slot_summaries(src: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for item_v in src:
		if item_v is Dictionary:
			out.append((item_v as Dictionary).duplicate(true))
	return out


static func stage_preloaded_fixed_slots(store: IsleSaveScript, fixed_slots: Array) -> void:
	## One-shot handoff of already-validated `list_fixed_slots()` summaries for the upcoming startup open.
	if store == null:
		return
	var cloned := _clone_slot_summaries(fixed_slots)
	if cloned.is_empty():
		if store.has_meta(_STAGED_SLOTS_META):
			store.remove_meta(_STAGED_SLOTS_META)
		return
	store.set_meta(_STAGED_SLOTS_META, cloned)


static func clear_staged_fixed_slots(store: IsleSaveScript) -> void:
	if store != null and store.has_meta(_STAGED_SLOTS_META):
		store.remove_meta(_STAGED_SLOTS_META)


static func pick_preview_slot(slot_list: Array) -> Dictionary:
	## Mirrors `IsleSave.list_slots()` priority (confirmed > unconfirmed -> last_active -> newest saved_at_unix -> slot_id asc).
	var best: Dictionary = {}
	for item_v in slot_list:
		if not (item_v is Dictionary):
			continue
		var item := item_v as Dictionary
		if not bool(item.get("exists", false)):
			continue
		if best.is_empty():
			best = item
			continue
		var a_conf := not bool(item.get("web_unconfirmed", false)) and String(item.get("status", "ok")) != "web_unconfirmed"
		var b_conf := not bool(best.get("web_unconfirmed", false)) and String(best.get("status", "ok")) != "web_unconfirmed"
		if a_conf != b_conf:
			if a_conf:
				best = item
			continue
		var a_last := bool(item.get("is_last_active", false))
		var b_last := bool(best.get("is_last_active", false))
		if a_last != b_last:
			if a_last:
				best = item
			continue
		var ta := int(item.get("saved_at_unix", 0))
		var tb := int(best.get("saved_at_unix", 0))
		if ta != tb:
			if ta > tb:
				best = item
			continue
		if String(item.get("slot_id", "")) < String(best.get("slot_id", "")):
			best = item
	return best


func _consume_staged_fixed_slots() -> Array[Dictionary]:
	if save_store == null or not save_store.has_meta(_STAGED_SLOTS_META):
		return []
	var raw_v: Variant = save_store.get_meta(_STAGED_SLOTS_META)
	save_store.remove_meta(_STAGED_SLOTS_META)
	if raw_v is Array:
		return _clone_slot_summaries(raw_v as Array)
	return []


func _store_slot_cache(summaries: Array[Dictionary]) -> void:
	_cached_fixed_slots = _clone_slot_summaries(summaries)
	_cached_fixed_slots_gen = _open_generation
	_cached_fixed_slots_store_id = save_store.get_instance_id() if save_store != null else 0


func _has_valid_slot_cache() -> bool:
	return (
		not _cached_fixed_slots.is_empty()
		and _cached_fixed_slots_gen == _open_generation
		and save_store != null
		and _cached_fixed_slots_store_id == save_store.get_instance_id()
	)


func invalidate_slot_cache() -> void:
	var had_any := (
		not _cached_fixed_slots.is_empty()
		or _cached_fixed_slots_gen >= 0
		or (save_store != null and save_store.has_meta(_STAGED_SLOTS_META))
	)
	_cached_fixed_slots.clear()
	_cached_fixed_slots_gen = -1
	_cached_fixed_slots_store_id = 0
	clear_staged_fixed_slots(save_store)
	if had_any:
		_summary_invalidations += 1


func get_slot_cache_stats() -> Dictionary:
	return {
		"open_generation": _open_generation,
		"has_cache": _has_valid_slot_cache(),
		"cache_hits": _summary_cache_hits,
		"disk_reads": _summary_disk_reads,
		"invalidations": _summary_invalidations,
		"portrait_slots": _portrait_cache.size(),
		"portrait_renders": _portrait_renders,
	}


func setup(p_store: IsleSaveScript) -> void:
	var next_store := p_store if p_store != null else IsleSaveScript.new()
	if save_store != next_store:
		_cached_fixed_slots.clear()
		_cached_fixed_slots_gen = -1
		_cached_fixed_slots_store_id = 0
	save_store = next_store


func _has_free_slot() -> bool:
	if slots.size() < CARDS_PER_PAGE:
		return true
	for s in slots:
		if not bool(s.get("exists", false)):
			return true
	return false


func open_startup(focus_slot_id: String = "", preloaded_slots: Array = [], p_can_return_to_title: bool = false, initial_sub_mode: String = "slots") -> void:
	if save_store == null:
		save_store = IsleSaveScript.new()
	var seeded: Array[Dictionary] = []
	if not preloaded_slots.is_empty():
		seeded = _clone_slot_summaries(preloaded_slots)
	else:
		seeded = _consume_staged_fixed_slots()
	_open_generation += 1
	_closing_confirmed_slot_id = ""
	_slot_transition_pending = false
	invalidate_slot_cache()
	if not seeded.is_empty():
		_store_slot_cache(seeded)
	mode = "startup"
	can_return_to_title = p_can_return_to_title
	active_slot_id = ""
	active_read_only = false
	active_recovered_backup = false
	active_volatile = false
	_live_world_getter = Callable()
	_sub_mode = "import" if initial_sub_mode == "import" else "slots"
	_confirm_delete_slot = ""
	_feedback_text = ""
	_feedback_is_error = false
	_tab_anim_s = 1.0
	is_open = true
	visible = true
	_kstate.reset(self)
	refresh_slots(focus_slot_id, false)
	if _sub_mode == "import":
		refresh_bundles()
	_layout_dirty = true
	_compute_layout()
	_enable_web_drop_zone()
	set_process(DisplayServer.get_name() != "headless")
	IsleMotionScript.animate_modal_open(self, IsleMotionScript.MODAL_OPEN_DUR_S)
	FrontendSfx.play_frontend_sfx("save_deck_open", self)
	_emit_selected_biome_preview()
	queue_redraw()


func open_ingame(p_active_slot: String, p_read_only: bool = false, p_recovered_backup: bool = false, p_live_world_getter: Callable = Callable(), p_volatile: bool = false, preloaded_slots: Array = []) -> void:
	if save_store == null:
		save_store = IsleSaveScript.new()
	var seeded: Array[Dictionary] = []
	if not preloaded_slots.is_empty():
		seeded = _clone_slot_summaries(preloaded_slots)
	_open_generation += 1
	_closing_confirmed_slot_id = ""
	_slot_transition_pending = false
	invalidate_slot_cache()
	if not seeded.is_empty():
		_store_slot_cache(seeded)
	mode = "ingame"
	can_return_to_title = false
	active_slot_id = p_active_slot
	active_read_only = p_read_only
	active_recovered_backup = p_recovered_backup
	active_volatile = p_volatile
	_live_world_getter = p_live_world_getter
	_sub_mode = "slots"
	_confirm_delete_slot = ""
	_feedback_text = ""
	_feedback_is_error = false
	if active_recovered_backup:
		_feedback_text = "备份只读预览 ·「另存可写档」可恢复保存"
	elif active_read_only and not active_volatile:
		_feedback_text = "当前会话处于只读保护模式"
	_tab_anim_s = 1.0
	is_open = true
	visible = true
	_kstate.reset(self)
	refresh_slots(p_active_slot, false)
	_layout_dirty = true
	_compute_layout()
	_enable_web_drop_zone()
	set_process(DisplayServer.get_name() != "headless")
	IsleMotionScript.animate_modal_open(self, IsleMotionScript.MODAL_COMPACT_OPEN_DUR_S)
	FrontendSfx.play_frontend_sfx("save_deck_open", self)
	queue_redraw()


func get_closing_confirmed_slot_id() -> String:
	return _closing_confirmed_slot_id


func close_modal() -> void:
	if not is_open:
		return
	if mode == "startup" and not can_return_to_title:
		return
	var sel_at_close := get_selected_slot()
	if not sel_at_close.is_empty() and bool(sel_at_close.get("exists", false)) and not bool(sel_at_close.get("web_unconfirmed", false)) and String(sel_at_close.get("status", "ok")) != "web_unconfirmed":
		_closing_confirmed_slot_id = String(sel_at_close.get("slot_id", ""))
	else:
		_closing_confirmed_slot_id = ""
	is_open = false
	_open_generation += 1
	_slot_transition_pending = false
	_pending_transition_sfx = ""
	can_return_to_title = false
	set_process(false)
	_confirm_delete_slot = ""
	invalidate_slot_cache()
	_cleanup_web_import()
	_portrait_cache.clear()
	_kstate.reset(self)
	FrontendSfx.play_frontend_sfx("save_deck_close", self)
	IsleMotionScript.animate_modal_close(self, func() -> void:
		closed.emit()
	)


func set_feedback(msg: String, is_err: bool = false) -> void:
	_feedback_text = msg
	_feedback_is_error = is_err
	if is_open:
		_compute_layout()
		queue_redraw()


func refresh_slots(prefer_slot_id: String = "", force_disk: bool = true) -> void:
	if save_store == null:
		save_store = IsleSaveScript.new()
	var prev_id := prefer_slot_id
	if prev_id.is_empty() and selected_index >= 0 and selected_index < slots.size():
		prev_id = String(slots[selected_index].get("slot_id", ""))
	if force_disk:
		invalidate_slot_cache()
	if not force_disk and _has_valid_slot_cache():
		_summary_cache_hits += 1
		slots = _clone_slot_summaries(_cached_fixed_slots)
	else:
		_summary_disk_reads += 1
		var fresh := save_store.list_fixed_slots()
		if is_open:
			_store_slot_cache(fresh)
		slots = _clone_slot_summaries(fresh)

	# Overlay live in-memory session state onto active_slot_id card if currently playing it
	if mode == "ingame" and not active_slot_id.is_empty() and not active_volatile and _live_world_getter.is_valid():
		var live_v: Variant = _live_world_getter.call()
		if live_v is Dictionary and not (live_v as Dictionary).is_empty():
			var live_d := live_v as Dictionary
			var w_v: Variant = live_d.get("world", null)
			if w_v is Dictionary and not (w_v as Dictionary).is_empty():
				var ts_live := int(live_d.get("saved_at_unix", int(Time.get_unix_time_from_system())))
				var gen_live := int(live_d.get("generation", 1))
				var sum_live := IsleSaveScript.summarize_world_dict(w_v as Dictionary, ts_live)
				sum_live["exists"] = true
				sum_live["slot_id"] = active_slot_id
				sum_live["status"] = "backup_recoverable" if active_recovered_backup else "ok"
				sum_live["read_only"] = active_read_only
				sum_live["saved_at_unix"] = ts_live
				sum_live["generation"] = gen_live
				var replaced := false
				for i in range(slots.size()):
					if String(slots[i].get("slot_id", "")) == active_slot_id:
						sum_live["has_backup"] = bool(slots[i].get("has_backup", false))
						sum_live["primary_error"] = String(slots[i].get("primary_error", ""))
						slots[i] = sum_live
						replaced = true
						break
				if not replaced:
					slots.push_front(sum_live)

	_refresh_portrait_cache()
	selected_index = _preferred_slot_index()
	if not prev_id.is_empty():
		for i in range(slots.size()):
			if String(slots[i].get("slot_id", "")) == prev_id:
				selected_index = i
				break
	selected_index = clampi(selected_index, 0, slots.size() - 1) if not slots.is_empty() else -1
	if not is_open or _slot_seat_px.size() != slots.size() or DisplayServer.get_name() == "headless" or IsleMotionScript.is_reduced_motion():
		_seed_slot_seating()
	_confirm_delete_slot = ""
	if is_open:
		_compute_layout()
		queue_redraw()


func _target_slot_seat_px(idx: int) -> float:
	if idx != selected_index:
		return 0.0
	return CARTRIDGE_INSERT_SEAT_PX if _slot_transition_pending else CARTRIDGE_FOCUS_SEAT_PX


func _seed_slot_seating() -> void:
	_slot_seat_px.resize(slots.size())
	for i in range(slots.size()):
		_slot_seat_px[i] = _target_slot_seat_px(i)


func refresh_bundles() -> void:
	if save_store == null:
		save_store = IsleSaveScript.new()
	_bundles = save_store.list_exported_bundles()
	if _bundles.is_empty():
		_selected_bundle_idx = -1
		_bundle_page = 0
	else:
		_selected_bundle_idx = clampi(_selected_bundle_idx if _selected_bundle_idx >= 0 else 0, 0, _bundles.size() - 1)
		_bundle_page = _selected_bundle_idx / _effective_bundles_per_page()
	if is_open:
		_compute_layout()
		queue_redraw()


func get_selected_slot() -> Dictionary:
	if selected_index < 0 or selected_index >= slots.size():
		return {}
	return slots[selected_index]


func get_selected_slot_id() -> String:
	var s := get_selected_slot()
	return String(s.get("slot_id", ""))


func _play_slot_focus() -> void:
	var occupied := bool(get_selected_slot().get("exists", false))
	FrontendSfx.play_frontend_sfx("cart_focus_occupied" if occupied else "cart_focus_empty", self)


func play_write_seal() -> void:
	FrontendSfx.play_frontend_sfx("cart_write_seal", self)


func _select_slot_index(index: int) -> void:
	var changed := selected_index != index
	selected_index = index
	if changed and is_open:
		_play_slot_focus()
	page = index / CARDS_PER_PAGE
	_confirm_delete_slot = ""
	_compute_layout()
	_emit_selected_biome_preview()
	queue_redraw()


func select_slot_by_id(slot_id: String) -> bool:
	for i in range(slots.size()):
		if String(slots[i].get("slot_id", "")) == slot_id:
			_select_slot_index(i)
			return true
	return false


func get_effective_preview_slot(allow_fallback: bool = false) -> Dictionary:
	var s := get_selected_slot()
	if not s.is_empty() and bool(s.get("exists", false)) and String(s.get("status", "corrupt")) != "corrupt":
		return s.duplicate(true)
	if allow_fallback:
		var best := pick_preview_slot(slots)
		if not best.is_empty() and String(best.get("status", "corrupt")) != "corrupt":
			return best.duplicate(true)
	return {}


func _emit_selected_biome_preview() -> void:
	if mode != "startup":
		return
	var eff := get_effective_preview_slot(false)
	preview_slot_changed.emit(eff)
	if not eff.is_empty():
		preview_biome_changed.emit(bool(eff.get("is_lake", false)), String(eff.get("hemisphere", "north")))
	else:
		preview_biome_changed.emit(false, "north")


func _process(delta: float) -> void:
	if not is_open:
		set_process(false)
		return
	var dirty := false
	var rm := IsleMotionScript.is_reduced_motion()
	if _tab_anim_s < IsleMotionScript.TAB_SWITCH_DUR_S:
		_tab_anim_s = IsleMotionScript.TAB_SWITCH_DUR_S if rm else minf(IsleMotionScript.TAB_SWITCH_DUR_S, _tab_anim_s + delta)
		dirty = true
	if DisplayServer.get_name() == "headless" or rm:
		if _slot_seat_px.size() != slots.size():
			_seed_slot_seating()
		else:
			for si in range(_slot_seat_px.size()):
				var snap_s := _target_slot_seat_px(si)
				if _slot_seat_px[si] != snap_s:
					_slot_seat_px[si] = snap_s
					dirty = true
	else:
		if _slot_seat_px.size() != slots.size():
			_seed_slot_seating()
		for si in range(_slot_seat_px.size()):
			var tgt_seat := _target_slot_seat_px(si)
			var cur_seat := _slot_seat_px[si]
			if absf(cur_seat - tgt_seat) > 0.01:
				var step_spd := (4.0 / CARTRIDGE_INSERT_DUR_S) if tgt_seat > CARTRIDGE_FOCUS_SEAT_PX + 0.1 else (3.0 / CARTRIDGE_FOCUS_DUR_S)
				var next_seat := move_toward(cur_seat, tgt_seat, delta * step_spd)
				if roundf(next_seat) != roundf(cur_seat):
					dirty = true
				_slot_seat_px[si] = next_seat
			elif cur_seat != tgt_seat:
				_slot_seat_px[si] = tgt_seat
	if DisplayServer.get_name() != "headless" and not rm:
		var prev_pulse := sin(_cursor_phase_s * TAU * 2.1) > 0.15
		_cursor_phase_s += delta
		var next_pulse := sin(_cursor_phase_s * TAU * 2.1) > 0.15
		if prev_pulse != next_pulse:
			dirty = true
	elif _cursor_phase_s != 0.0:
		_cursor_phase_s = 0.0
		dirty = true
	if dirty:
		queue_redraw()
	if (DisplayServer.get_name() == "headless" or rm) and _tab_anim_s >= IsleMotionScript.TAB_SWITCH_DUR_S:
		set_process(false)


func _refresh_portrait_cache() -> void:
	# Live summaries can change clothes before the save generation advances.
	# Compare the isolated snapshots once here, then draw by slot ID.
	var next := {}
	for slot in slots:
		if not bool(slot.get("exists", false)) or slot.get("status") == "corrupt":
			continue
		var sid := String(slot["slot_id"])
		var look := [slot.get("player_preset"), slot.get("player_recipe"), slot.get("closet"), slot.get("designs")]
		var prev: Dictionary = _portrait_cache.get(sid, {})
		next[sid] = {"look": look, "texture": prev["texture"] if prev.get("look") == look else null}
	_portrait_cache = next


func _get_slot_portrait(slot_info: Dictionary) -> ImageTexture:
	var entry: Dictionary = _portrait_cache[slot_info["slot_id"]]
	if entry["texture"] != null:
		return entry["texture"] as ImageTexture
	var raw_rec_v: Variant = slot_info.get("player_recipe", {})
	var cl_v: Variant = slot_info.get("closet", {})
	var ds_v: Variant = slot_info.get("designs", {})
	if _maker == null:
		_maker = Maker.new()
	var base_rec: Dictionary = {}
	if raw_rec_v is Dictionary and not (raw_rec_v as Dictionary).is_empty():
		base_rec = Maker.read_recipe(raw_rec_v as Dictionary)
	if base_rec.is_empty():
		base_rec = IsleOnboardingScript.get_preset_base_recipe(String(slot_info.get("player_preset", "clover")))
	var look: Dictionary = IsleClosetScript.render_recipe(base_rec)
	if cl_v is Dictionary and not (cl_v as Dictionary).is_empty():
		var cl_inst := IsleClosetScript.new()
		cl_inst.from_dict(cl_v as Dictionary)
		if cl_inst.bootstrapped:
			var ds_inst := IsleDesignsScript.new()
			if ds_v is Dictionary and not (ds_v as Dictionary).is_empty():
				ds_inst.from_dict(ds_v as Dictionary)
			look = cl_inst.apply_to_recipe(base_rec, ds_inst)
	_portrait_renders += 1
	var img: Image = _maker.render(look, 0, false)
	if img == null or img.is_empty():
		return null
	var tex := ImageTexture.create_from_image(img)
	entry["texture"] = tex
	return tex


static func _format_bells(amount: int) -> String:
	var s := str(maxi(0, amount))
	var out := ""
	var cnt := 0
	for i in range(s.length() - 1, -1, -1):
		if cnt > 0 and (cnt % 3) == 0:
			out = "," + out
		out = s.substr(i, 1) + out
		cnt += 1
	return "%s G" % out


static func _format_saved_time(unix_sec: int) -> String:
	if unix_sec <= 0:
		return "尚未落盘"
	var now_s := int(Time.get_unix_time_from_system())
	var diff := now_s - unix_sec
	if diff >= 0 and diff < 45:
		return "刚刚"
	var dt := Time.get_datetime_dict_from_unix_time(unix_sec)
	return "%02d-%02d %02d:%02d" % [
		int(dt.get("month", 1)),
		int(dt.get("day", 1)),
		int(dt.get("hour", 0)),
		int(dt.get("minute", 0)),
	]


func get_panel_rect() -> Rect2:
	_compute_layout()
	return _panel_rect


func _clear_action_rects() -> void:
	_close_rect = Rect2()
	_header_save_rect = Rect2()
	_header_title_return_rect = Rect2()
	_card_rects.clear()
	_pag_prev_rect = Rect2()
	_pag_next_rect = Rect2()
	_btn_new_rect = Rect2()
	_btn_import_rect = Rect2()
	_btn_delete_rect = Rect2()
	_btn_export_rect = Rect2()
	_btn_primary_rect = Rect2()
	_btn_confirm_del_rect = Rect2()
	_btn_cancel_del_rect = Rect2()
	_btn_imp_back_rect = Rect2()
	_btn_imp_browse_rect = Rect2()
	_btn_imp_folder_rect = Rect2()
	_btn_imp_apply_rect = Rect2()


func _compute_layout() -> void:
	_clear_action_rects()
	var vp := size
	if vp.x < 32.0 or vp.y < 32.0:
		return
	_tier = M.ui_tier(vp)
	_is_compact = (_tier != M.TIER_DESKTOP)

	var margin_x := 12.0 if _tier == M.TIER_TINY else 20.0
	var margin_y := 10.0 if _is_compact else 18.0
	var pw := minf(vp.x - margin_x * 2.0, 588.0 if not _is_compact else 564.0)
	var ph := minf(vp.y - margin_y * 2.0, 382.0 if not _is_compact else 340.0)
	_panel_rect = Rect2(roundf((vp.x - pw) * 0.5), roundf((vp.y - ph) * 0.5), roundf(pw), roundf(ph))

	var pad := M.SP_12 if _is_compact else M.SP_16
	var header_h := 36.0 if _is_compact else M.SP_48
	var h_btn_h := M.H_KEY_SM if _is_compact else M.H_KEY_MD
	var hy := roundf(_panel_rect.position.y + (header_h - h_btn_h) * 0.5)

	if mode == "ingame":
		var close_sz := M.H_KEY_SM if _is_compact else M.H_KEY_MD
		_close_rect = Rect2(roundf(_panel_rect.end.x - pad - close_sz), roundf(_panel_rect.position.y + (header_h - close_sz) * 0.5), close_sz, close_sz)
		var ret_w := 80.0 if _tier == M.TIER_TINY else 88.0
		_header_title_return_rect = Rect2(roundf(_close_rect.position.x - M.SP_12 - ret_w), hy, ret_w, h_btn_h)
		if _sub_mode == "slots":
			var sv_w := h_btn_h + M.SP_4
			_header_save_rect = Rect2(roundf(_header_title_return_rect.position.x - M.SP_8 - sv_w), hy, sv_w, h_btn_h)
	elif mode == "startup" and can_return_to_title:
		var close_sz_st := M.H_KEY_SM if _is_compact else M.H_KEY_MD
		_close_rect = Rect2(roundf(_panel_rect.end.x - pad - close_sz_st), roundf(_panel_rect.position.y + (header_h - close_sz_st) * 0.5), close_sz_st, close_sz_st)

	var groove_y := roundf(_panel_rect.position.y + header_h)
	var footer_h := M.H_KEY_MD if _is_compact else M.SP_32
	var footer_y := roundf(_panel_rect.end.y - pad - footer_h)
	var fb_strip_h := 20.0 if not _feedback_text.is_empty() else 0.0
	var lcd_top := groove_y + (M.SP_8 if _is_compact else 10.0)
	var lcd_bot := footer_y - M.SP_8 - (fb_strip_h + M.SP_4 if fb_strip_h > 0.0 else 0.0)
	_lcd_rect = Rect2(roundf(_panel_rect.position.x + pad), lcd_top, roundf(_panel_rect.size.x - pad * 2.0), maxf(80.0, roundf(lcd_bot - lcd_top)))

	var vp_changed := (_layout_vp_size != vp)
	if _sub_mode == "slots":
		_layout_slots_subview(footer_y, footer_h, pad)
	else:
		_layout_import_subview(footer_y, footer_h, pad, vp_changed)
	_layout_dirty = false
	_layout_vp_size = vp


func _layout_slots_subview(footer_y: float, footer_h: float, pad: float) -> void:
	var total_pages := maxi(1, int(ceilf(float(slots.size()) / float(CARDS_PER_PAGE))))
	page = clampi(page, 0, total_pages - 1)
	var pag_h := 22.0 if total_pages > 1 else 0.0
	var inner_pad_x := 8.0 if _tier == M.TIER_TINY else 12.0
	var inner_pad_y := 6.0 if _is_compact else 8.0
	var gap_x := 8.0 if _tier == M.TIER_TINY else 12.0
	var bay_h := maxf(88.0, roundf(_lcd_rect.size.y - inner_pad_y * 2.0 - (pag_h + M.SP_4 if pag_h > 0.0 else 0.0)))
	var bay_w := floorf((_lcd_rect.size.x - inner_pad_x * 2.0 - gap_x * float(CARDS_PER_PAGE - 1)) / float(CARDS_PER_PAGE))
	var start_idx := page * CARDS_PER_PAGE
	var end_idx := mini(slots.size(), start_idx + CARDS_PER_PAGE)
	var bx := roundf(_lcd_rect.position.x + inner_pad_x)
	var by := roundf(_lcd_rect.position.y + inner_pad_y)
	for idx in range(start_idx, end_idx):
		_card_rects.append({"rect": Rect2(bx, by, bay_w, bay_h), "index": idx})
		bx = roundf(bx + bay_w + gap_x)

	if total_pages > 1:
		var pag_y := roundf(_lcd_rect.end.y - inner_pad_y - pag_h)
		var btn_w := 24.0 if _is_compact else 28.0
		var mid_w := 48.0 if _is_compact else 56.0
		var tot_w := btn_w * 2.0 + mid_w + 8.0
		var px0 := roundf(_lcd_rect.position.x + (_lcd_rect.size.x - tot_w) * 0.5)
		_pag_prev_rect = Rect2(px0, pag_y, btn_w, pag_h)
		_pag_next_rect = Rect2(px0 + btn_w + 4.0 + mid_w + 4.0, pag_y, btn_w, pag_h)

	var left_x := roundf(_panel_rect.position.x + pad)
	var right_x := roundf(_panel_rect.end.x - pad)
	var sel := get_selected_slot()
	var sel_id := String(sel.get("slot_id", ""))

	if not _confirm_delete_slot.is_empty() and _confirm_delete_slot == sel_id:
		var cancel_w := footer_h
		var conf_w := 96.0 if _tier == M.TIER_TINY else 102.0
		_btn_cancel_del_rect = Rect2(roundf(right_x - cancel_w), footer_y, cancel_w, footer_h)
		_btn_confirm_del_rect = Rect2(roundf(_btn_cancel_del_rect.position.x - 6.0 - conf_w), footer_y, conf_w, footer_h)
		return

	var new_w := 92.0 if _tier == M.TIER_TINY else 100.0
	var imp_w := 92.0 if _tier == M.TIER_TINY else 100.0
	var pri_w := 120.0 if _tier == M.TIER_TINY else 128.0
	var exp_w := 64.0 if _tier == M.TIER_TINY else 72.0
	var del_w := 64.0 if _tier == M.TIER_TINY else 72.0
	var left_gap := M.SP_8
	var del_detent := M.SP_12
	var has_pri := not sel.is_empty() and bool(sel.get("exists", false))
	var need_w := new_w + left_gap + imp_w + (M.SP_8 + del_w + del_detent + exp_w + M.SP_8 + pri_w if has_pri else 0.0)
	if need_w > right_x - left_x:
		# Narrow windows: tighten footer keycaps so the 5-key footer never overlaps.
		new_w = 78.0
		imp_w = 78.0
		pri_w = 100.0
		exp_w = 54.0
		del_w = 54.0
		left_gap = 6.0
		del_detent = M.SP_8
		var need_w2 := new_w + left_gap + imp_w + (6.0 + del_w + del_detent + exp_w + 6.0 + pri_w if has_pri else 0.0)
		if need_w2 > right_x - left_x:
			new_w = 70.0
			imp_w = 70.0
			pri_w = 92.0
			exp_w = 46.0
			del_w = 46.0
			left_gap = 4.0
			del_detent = 6.0
	_btn_new_rect = Rect2(left_x, footer_y, new_w, footer_h)
	_btn_import_rect = Rect2(roundf(_btn_new_rect.end.x + left_gap), footer_y, imp_w, footer_h)

	if has_pri:
		var right_cursor := right_x
		# MV-06: the right-side Coral CTA, Export, and Delete controls exist ONLY for a real save.
		# An empty selected slot omits Delete/Export and elevates the left `新建家园` keycap to the single Coral CTA.
		_btn_primary_rect = Rect2(roundf(right_cursor - pri_w), footer_y, pri_w, footer_h)
		right_cursor = _btn_primary_rect.position.x - (6.0 if new_w <= 72.0 else M.SP_8)
		_btn_export_rect = Rect2(roundf(right_cursor - exp_w), footer_y, exp_w, footer_h)
		# Destructive Action Quarantine: spatial detent separating [删除] from [导出 / 继续游戏]
		_btn_delete_rect = Rect2(roundf(_btn_export_rect.position.x - del_detent - del_w), footer_y, del_w, footer_h)


func _effective_bundles_per_page() -> int:
	if _lcd_rect.size.y < 1.0:
		return 2 if size.y < 300.0 else BUNDLES_PER_PAGE
	var inner_pad := 6.0 if _is_compact else 9.0
	var header_note_h := 18.0 if _is_compact else 20.0
	var pag_h := 22.0 if _bundles.size() > 2 else 0.0
	var avail_h := _lcd_rect.size.y - inner_pad * 2.0 - header_note_h - (pag_h + 8.0 if pag_h > 0.0 else 0.0)
	if avail_h < 132.0:
		return 2
	return BUNDLES_PER_PAGE


func _calc_import_y_off(raw_y_off: float) -> float:
	if _pag_prev_rect.has_area() and not _card_rects.is_empty():
		var max_row_end_y := 0.0
		for ce_lim in _card_rects:
			max_row_end_y = maxf(max_row_end_y, (ce_lim["rect"] as Rect2).end.y)
		# Reserve +3px for pulsed focus-bracket halo + 2px visible gap above pagination.
		var max_allowed := maxf(0.0, (_pag_prev_rect.position.y - 5.0) - max_row_end_y)
		return minf(raw_y_off, max_allowed)
	return raw_y_off


func get_import_drawn_card_rects(tab_anim_s_override: float = -1.0) -> Array[Rect2]:
	var raw_off := 0.0
	if tab_anim_s_override >= 0.0:
		if tab_anim_s_override < IsleMotionScript.TAB_SWITCH_DUR_S:
			var k := IsleMotionScript.ease_out_ui(clampf(tab_anim_s_override / IsleMotionScript.TAB_SWITCH_DUR_S, 0.0, 1.0))
			raw_off = roundf(7.0 * (1.0 - k))
	else:
		raw_off = IsleMotionScript.calc_tab_switch_offset_y(_tab_anim_s)
	var eff_off := _calc_import_y_off(raw_off)
	var out: Array[Rect2] = []
	for c_entry in _card_rects:
		var r_base: Rect2 = c_entry["rect"] as Rect2
		out.append(Rect2(r_base.position.x, roundf(r_base.position.y + eff_off), r_base.size.x, r_base.size.y))
	return out


func _layout_import_subview(footer_y: float, footer_h: float, pad: float, vp_changed: bool = false) -> void:
	var per_page := _effective_bundles_per_page()
	var total_pages := maxi(1, int(ceilf(float(_bundles.size()) / float(per_page))))
	if not _bundles.is_empty():
		_selected_bundle_idx = clampi(_selected_bundle_idx if _selected_bundle_idx >= 0 else 0, 0, _bundles.size() - 1)
		if per_page != _last_import_per_page or vp_changed:
			_bundle_page = _selected_bundle_idx / per_page
	_last_import_per_page = per_page
	_bundle_page = clampi(_bundle_page, 0, total_pages - 1)
	var pag_h := 22.0 if total_pages > 1 else 0.0
	var inner_pad := 6.0 if _is_compact else 9.0
	var header_note_h := 18.0 if _is_compact else 20.0
	var pag_reserve := (pag_h + 8.0) if pag_h > 0.0 else 0.0
	var avail_h := maxf(32.0, _lcd_rect.size.y - inner_pad * 2.0 - header_note_h - pag_reserve)
	var gap_y := 4.0 if _is_compact else 5.0
	var max_row_h := floorf((avail_h - gap_y * float(maxi(0, per_page - 1))) / float(per_page))
	var row_h := clampf(max_row_h, 28.0, 60.0)
	var start_idx := _bundle_page * per_page
	var end_idx := mini(_bundles.size(), start_idx + per_page)
	var cx := roundf(_lcd_rect.position.x + inner_pad)
	var cw := roundf(_lcd_rect.size.x - inner_pad * 2.0)
	var cy := roundf(_lcd_rect.position.y + inner_pad + header_note_h)
	for idx in range(start_idx, end_idx):
		_card_rects.append({"rect": Rect2(cx, cy, cw, row_h), "index": idx})
		cy = roundf(cy + row_h + gap_y)

	if total_pages > 1:
		var pag_y := roundf(_lcd_rect.end.y - inner_pad - pag_h)
		var btn_w := 24.0 if _is_compact else 28.0
		var mid_w := 48.0 if _is_compact else 56.0
		var tot_w := btn_w * 2.0 + mid_w + 8.0
		var px0 := roundf(_lcd_rect.position.x + (_lcd_rect.size.x - tot_w) * 0.5)
		_pag_prev_rect = Rect2(px0, pag_y, btn_w, pag_h)
		_pag_next_rect = Rect2(px0 + btn_w + 4.0 + mid_w + 4.0, pag_y, btn_w, pag_h)

	var left_x := roundf(_panel_rect.position.x + pad)
	var right_x := roundf(_panel_rect.end.x - pad)
	var is_web_ui := _is_web_runtime()
	var back_w := 70.0 if _tier == M.TIER_TINY else 76.0
	var browse_w := (112.0 if _tier == M.TIER_TINY else 128.0) if is_web_ui else (96.0 if _tier == M.TIER_TINY else 102.0)
	var folder_w := 96.0 if _tier == M.TIER_TINY else 102.0
	var apply_w := 104.0 if _tier == M.TIER_TINY else 116.0
	_btn_imp_back_rect = Rect2(left_x, footer_y, back_w, footer_h)
	_btn_imp_browse_rect = Rect2(roundf(_btn_imp_back_rect.end.x + 6.0), footer_y, browse_w, footer_h)
	if not is_web_ui and right_x - (_btn_imp_browse_rect.end.x + 6.0) >= apply_w + folder_w + 8.0:
		_btn_imp_folder_rect = Rect2(roundf(_btn_imp_browse_rect.end.x + 6.0), footer_y, folder_w, footer_h)
	_btn_imp_apply_rect = Rect2(roundf(right_x - apply_w), footer_y, apply_w, footer_h)


static func _rects_overlap(a: Rect2, b: Rect2) -> bool:
	if a.size.x <= 0.5 or a.size.y <= 0.5 or b.size.x <= 0.5 or b.size.y <= 0.5:
		return false
	return a.grow(-0.5).intersects(b.grow(-0.5))


func get_layout_audit() -> Dictionary:
	_compute_layout()
	var vp := Rect2(Vector2.ZERO, size)
	var all_rects: Array[Rect2] = [_panel_rect, _lcd_rect]
	var interactive: Array[Rect2] = []
	for r in [
		_close_rect, _header_save_rect, _header_title_return_rect,
		_pag_prev_rect, _pag_next_rect,
		_btn_new_rect, _btn_import_rect, _btn_delete_rect, _btn_export_rect, _btn_primary_rect,
		_btn_confirm_del_rect, _btn_cancel_del_rect,
		_btn_imp_back_rect, _btn_imp_browse_rect, _btn_imp_folder_rect, _btn_imp_apply_rect,
	]:
		if r.size.x > 0.5 and r.size.y > 0.5:
			all_rects.append(r)
			interactive.append(r)
	for c_entry in _card_rects:
		var cr: Rect2 = c_entry["rect"] as Rect2
		all_rects.append(cr)
		interactive.append(cr)
	var overflow := 0
	for r_chk in all_rects:
		if r_chk.position.x < -0.5 or r_chk.position.y < -0.5 or r_chk.end.x > vp.end.x + 0.5 or r_chk.end.y > vp.end.y + 0.5:
			overflow += 1
	var overlaps := 0
	for i in range(interactive.size()):
		for j in range(i + 1, interactive.size()):
			if _rects_overlap(interactive[i], interactive[j]):
				overlaps += 1
	return {
		"tier": _tier,
		"sub_mode": _sub_mode,
		"overflow": overflow,
		"internal_overlaps": overlaps,
		"panel_rect": _panel_rect,
		"interactive_count": interactive.size(),
	}


func _saved_slot_count() -> int:
	var n := 0
	for s in slots:
		if bool(s.get("exists", false)):
			n += 1
	return n


func _has_saved_slot() -> bool:
	return _saved_slot_count() > 0


func _preferred_slot_index() -> int:
	## MV-06: default selection lands on a REAL confirmed save (last active first), so `继续` is the single
	## primary CTA the moment any confirmed save exists; falls back to first existing / first fixed slot.
	if slots.is_empty():
		return -1
	for i in range(slots.size()):
		if bool(slots[i].get("exists", false)) and bool(slots[i].get("is_last_active", false)) and not bool(slots[i].get("web_unconfirmed", false)) and String(slots[i].get("status", "ok")) != "web_unconfirmed":
			return i
	for i in range(slots.size()):
		if bool(slots[i].get("exists", false)) and not bool(slots[i].get("web_unconfirmed", false)) and String(slots[i].get("status", "ok")) != "web_unconfirmed":
			return i
	for i in range(slots.size()):
		if bool(slots[i].get("exists", false)):
			return i
	return 0


func is_new_slot_primary_cta() -> bool:
	var can_create := _has_free_slot()
	var sel := get_selected_slot()
	var sel_exists := not sel.is_empty() and bool(sel.get("exists", false))
	return can_create and (not _has_saved_slot() or not sel_exists)


func _primary_cta_spec(sel: Dictionary) -> Dictionary:
	if sel.is_empty():
		return {"label": "进入家园", "icon": "check", "tone": "locked", "enabled": false, "action": "none"}
	if not bool(sel.get("exists", false)):
		var can_new := _has_free_slot()
		return {"label": "新建家园", "icon": "sparkle", "tone": "coral" if can_new else "locked", "enabled": can_new, "action": "create_slot"}
	var st := String(sel.get("status", "ok"))
	var sid := String(sel.get("slot_id", ""))
	if st == "web_unconfirmed" or bool(sel.get("web_unconfirmed", false)):
		return {"label": "待同步保存", "icon": "alert", "tone": "locked", "enabled": false, "action": "none"}
	if st == "backup_recoverable":
		return {"label": "一键恢复", "icon": "lifebuoy", "tone": "coral", "enabled": true, "action": "recover"}
	if st == "corrupt":
		return {"label": "存档损坏", "icon": "alert", "tone": "locked", "enabled": false, "action": "none"}
	if mode == "startup":
		var lbl_s := "继续登记" if String(sel.get("phase", "")) == "checkin" else "继续游戏"
		return {"label": lbl_s, "icon": "plane" if lbl_s == "继续登记" else "home", "tone": "coral", "enabled": true, "action": "enter"}
	if sid == active_slot_id and not active_volatile:
		if active_recovered_backup:
			return {"label": "另存可写档", "icon": "lifebuoy", "tone": "coral", "enabled": true, "action": "recover"}
		if active_read_only:
			return {"label": "只读模式", "icon": "save_card", "tone": "locked", "enabled": false, "action": "none"}
		return {"label": "立即保存", "icon": "save_card", "tone": "mint", "enabled": true, "action": "save"}
	return {"label": "切换至此档", "icon": "home", "tone": "coral", "enabled": true, "action": "switch"}


func _can_delete_slot(sel: Dictionary) -> bool:
	if sel.is_empty() or not bool(sel.get("exists", false)):
		return false
	if not bool(sel.get("exists", false)):
		return false
	var sid := String(sel.get("slot_id", ""))
	if mode == "ingame" and not active_volatile and sid == active_slot_id:
		return false
	return not sid.is_empty()


func _can_export_slot(sel: Dictionary) -> bool:
	if sel.is_empty() or not bool(sel.get("exists", false)):
		return false
	return String(sel.get("status", "corrupt")) in ["ok", "backup_recoverable"]


func trigger_export_selected(dest_path: String = "") -> Dictionary:
	if save_store == null:
		save_store = IsleSaveScript.new()
	invalidate_slot_cache()
	var sel := get_selected_slot()
	if not _can_export_slot(sel):
		set_feedback("损坏且无可用备份的存档无法导出", true)
		return {"ok": false, "reason": "unexportable"}
	var sid := String(sel.get("slot_id", ""))
	var live_w: Dictionary = {}
	var live_g: int = -1
	if mode == "ingame" and sid == active_slot_id and not active_volatile and _live_world_getter.is_valid():
		var lv: Variant = _live_world_getter.call()
		if lv is Dictionary:
			var ld := lv as Dictionary
			if ld.get("world") is Dictionary:
				live_w = ld["world"] as Dictionary
				live_g = int(ld.get("generation", 1))
	var res := save_store.export_slot_bundle(sid, dest_path, live_w, live_g)
	if bool(res.get("ok", false)):
		play_write_seal()
		var fn := String(res.get("filename", res.get("path", "")))
		var out_p := String(res.get("path", ""))
		if OS.has_feature("web") and not out_p.is_empty() and FileAccess.file_exists(out_p):
			var dl_bytes := FileAccess.get_file_as_bytes(out_p)
			if not dl_bytes.is_empty():
				JavaScriptBridge.download_buffer(dl_bytes, fn.get_file() if not fn.is_empty() else ("%s.mvsave.json" % sid), "application/json")
			save_store.prune_exported_bundles(WEB_EXPORT_CACHE_KEEP)
			IsleSaveScript.sync_web_idbfs("slot_export")
		var ugc_n := int(res.get("ugc_count", 0))
		var ugc_tag := "（含 %d 件自制物）" % ugc_n if ugc_n > 0 else ""
		set_feedback("已导出存档包：%s%s" % [fn, ugc_tag], false)
		slot_exported.emit(sid, String(res.get("abs_path", out_p)))
	else:
		ValleyPocketUiTheme.play_sfx("cancel", self)
		set_feedback("导出失败：%s" % String(res.get("reason", "unknown")), true)
	return res


func _is_web_async_persist() -> bool:
	return OS.has_feature("web") or simulate_web_persist_for_test or force_missing_web_bridge_for_test


func has_pending_web_persist() -> bool:
	return IsleSaveScript.has_pending_web_persist_ops(get_instance_id())


func get_last_pending_web_persist_op_id() -> int:
	return IsleSaveScript.get_last_pending_web_persist_op_id(get_instance_id())


func apply_external_fresh_slots(fresh_slots: Array[Dictionary]) -> void:
	invalidate_slot_cache()
	var prev_id := get_selected_slot_id()
	var keep_fb := _feedback_text
	var keep_err := _feedback_is_error
	slots = _clone_slot_summaries(fresh_slots)
	_store_slot_cache(slots)
	if not prev_id.is_empty():
		var found := false
		for i in range(slots.size()):
			if String(slots[i].get("slot_id", "")) == prev_id:
				selected_index = i
				page = selected_index / CARDS_PER_PAGE
				found = true
				break
		if not found:
			selected_index = _preferred_slot_index()
			page = maxi(0, selected_index) / CARDS_PER_PAGE
	_feedback_text = keep_fb
	_feedback_is_error = keep_err
	if is_inside_tree() and is_open:
		_layout_dirty = true
		_compute_layout()
		queue_redraw()


func _dispatch_persist_completion(
	cue: String,
	reason: String,
	ok_msg: String,
	fail_msg: String,
	on_ok: Callable = Callable(),
	on_err: Callable = Callable(),
	has_storage_confirm: bool = false,
	storage_slot_id: String = "",
	write_token: int = -1
) -> void:
	if not _is_web_async_persist():
		FrontendSfx.play_frontend_sfx(cue, self)
		set_feedback(ok_msg, false)
		if on_ok.is_valid():
			on_ok.call()
		return
	set_feedback("正在保存到浏览器…", false)
	var st := save_store if save_store != null else IsleSaveScript.new()
	IsleSaveScript.register_static_web_persist_op({
		"root_dir": st.root_dir,
		"recovery_dir": st.recovery_dir,
		"storage_slot_id": storage_slot_id,
		"write_token": write_token,
		"has_storage_confirm": has_storage_confirm,
		"modal_id": get_instance_id(),
		"open_gen": _open_generation,
		"cue": cue,
		"reason": reason,
		"ok_msg": ok_msg,
		"fail_msg": fail_msg,
		"on_ok": on_ok,
		"on_err": on_err,
	}, OS.has_feature("web"), force_missing_web_bridge_for_test)


func _handle_foreground_web_persist_settled(entry: Dictionary, ok: bool, err_msg: String = "") -> void:
	if ok:
		var host_ctx: Node = get_tree().root if get_tree() != null else self
		FrontendSfx.play_frontend_sfx(String(entry.get("cue", "cart_write_seal")), host_ctx)
		set_feedback(String(entry.get("ok_msg", "")), false)
		var ok_cb: Variant = entry.get("on_ok", Callable())
		if ok_cb is Callable and (ok_cb as Callable).is_valid():
			(ok_cb as Callable).call()
	else:
		ValleyPocketUiTheme.play_sfx("cancel", self)
		var fm := String(entry.get("fail_msg", "浏览器保存失败，请重试"))
		if not err_msg.is_empty():
			fm = "%s（%s）" % [fm, err_msg]
		set_feedback(fm, true)
		var err_cb: Variant = entry.get("on_err", Callable())
		if err_cb is Callable and (err_cb as Callable).is_valid():
			(err_cb as Callable).call(err_msg)


func _handle_background_web_persist_confirmed(slot_id: String) -> void:
	invalidate_slot_cache()
	if save_store != null:
		apply_external_fresh_slots(save_store.list_fixed_slots())
	if is_inside_tree():
		web_persist_confirmed_background.emit(slot_id)


func _settle_web_persist_op(op_id: int, ok: bool, err_msg: String = "") -> void:
	IsleSaveScript._settle_static_web_persist_op(op_id, ok, err_msg)


func resolve_web_persist_for_test(ok: bool, err_msg: String = "", target_op_id: int = -1) -> bool:
	return IsleSaveScript.resolve_next_web_persist_for_test(ok, err_msg, target_op_id, get_instance_id())


func _finish_import_result(res: Dictionary, src_label: String) -> Dictionary:
	invalidate_slot_cache()
	if bool(res.get("ok", false)):
		var new_id := String(res.get("slot_id", ""))
		var write_tok := int(res.get("web_confirm_token", -1))
		_sub_mode = "slots"
		_tab_anim_s = 0.0
		var sum_d: Dictionary = res.get("summary", {}) as Dictionary
		var ok_msg := "已导入「%s · %s」为独立新档" % [String(sum_d.get("player_name", "麦麦")), String(sum_d.get("island_name", new_id))]
		if _is_web_async_persist():
			refresh_slots(new_id, true)
			_dispatch_persist_completion(
				"cart_write_seal",
				"import_slot",
				ok_msg,
				"浏览器保存导入存档失败，请重试",
				func() -> void:
					invalidate_slot_cache()
					refresh_slots(new_id, true)
					_emit_selected_biome_preview()
					slot_imported.emit(new_id, src_label),
				func(_err_s: String) -> void:
					invalidate_slot_cache()
					refresh_slots(new_id, true)
					_emit_selected_biome_preview(),
				true,
				new_id,
				write_tok
			)
		else:
			refresh_slots(new_id, true)
			_dispatch_persist_completion("cart_write_seal", "import_slot", ok_msg, "浏览器保存导入存档失败，请重试")
			_emit_selected_biome_preview()
			slot_imported.emit(new_id, src_label)
	else:
		ValleyPocketUiTheme.play_sfx("cancel", self)
		var imp_reason := String(res.get("reason", "invalid_bundle"))
		set_feedback("3 个存档槽已满，请先删除一个空位" if imp_reason == "slots_full" else ("导入校验未通过：%s" % imp_reason), true)
	return res


func trigger_import_path(src_path: String) -> Dictionary:
	if save_store == null:
		save_store = IsleSaveScript.new()
	invalidate_slot_cache()
	var res := save_store.import_slot_bundle(src_path, "", _is_web_async_persist())
	return _finish_import_result(res, src_path)


func trigger_recover_selected() -> Dictionary:
	if save_store == null:
		save_store = IsleSaveScript.new()
	var sel := get_selected_slot()
	if sel.is_empty():
		return {"ok": false, "reason": "no_selection"}
	invalidate_slot_cache()
	var sid := String(sel.get("slot_id", ""))
	var defer_web := _is_web_async_persist()
	var res := save_store.recover_slot_from_backup(sid, "", defer_web)
	if bool(res.get("ok", false)):
		var new_id := String(res.get("restored_slot", ""))
		var write_tok := int(res.get("web_confirm_token", -1))
		if defer_web:
			_slot_transition_pending = true
			_kstate.reset(self)
			_dispatch_persist_completion(
				"cart_write_seal",
				"recover_slot",
				"已从备份恢复为可写新档（原异常档已保留未覆盖）",
				"浏览器保存恢复档失败，请重试",
				func() -> void:
					_slot_transition_pending = false
					invalidate_slot_cache()
					refresh_slots(new_id, true)
					_emit_selected_biome_preview()
					slot_recovered.emit(sid, new_id),
				func(_err_s: String) -> void:
					_slot_transition_pending = false
					invalidate_slot_cache()
					refresh_slots(sid, true)
					_emit_selected_biome_preview(),
				true,
				new_id,
				write_tok
			)
		else:
			refresh_slots(new_id, true)
			_dispatch_persist_completion("cart_write_seal", "recover_slot", "已从备份恢复为可写新档（原异常档已保留未覆盖）", "浏览器保存恢复档失败，请重试")
			_emit_selected_biome_preview()
			slot_recovered.emit(sid, new_id)
	else:
		ValleyPocketUiTheme.play_sfx("cancel", self)
		var rec_reason := String(res.get("reason", "recover_failed"))
		set_feedback("3 个存档槽已满，请先删除一个空位" if rec_reason == "slots_full" else ("备份恢复失败：%s" % rec_reason), true)
	return res


func request_delete_selected() -> bool:
	var sel := get_selected_slot()
	if not _can_delete_slot(sel):
		if mode == "ingame" and not active_volatile and String(sel.get("slot_id", "")) == active_slot_id:
			set_feedback("正在游玩的当前家园不可直接删除，请先切换或返回选档页", true)
		return false
	_confirm_delete_slot = String(sel.get("slot_id", ""))
	FrontendSfx.play_frontend_sfx("cart_delete_arm", self)
	_compute_layout()
	queue_redraw()
	return true


func cancel_delete_confirm() -> void:
	_confirm_delete_slot = ""
	ValleyPocketUiTheme.play_sfx("cancel", self)
	_compute_layout()
	queue_redraw()


func confirm_delete_selected() -> Dictionary:
	if save_store == null:
		save_store = IsleSaveScript.new()
	var sel := get_selected_slot()
	var sid := String(sel.get("slot_id", ""))
	if sid.is_empty() or _confirm_delete_slot != sid or not _can_delete_slot(sel):
		_confirm_delete_slot = ""
		_compute_layout()
		queue_redraw()
		return {"ok": false, "reason": "delete_not_armed"}
	var isl_nm := String(sel.get("island_name", sid))
	invalidate_slot_cache()
	var res := save_store.delete_slot(sid)
	_confirm_delete_slot = ""
	if bool(res.get("ok", false)):
		refresh_slots("", true)
		_dispatch_persist_completion("cart_delete_eject", "delete_slot", "已删除存档「%s」" % isl_nm, "浏览器同步删除失败，请重试")
		_emit_selected_biome_preview()
		slot_deleted.emit(sid)
	else:
		ValleyPocketUiTheme.play_sfx("cancel", self)
		set_feedback("删除失败：%s" % String(res.get("reason", "delete_failed")), true)
	return res


func import_web_bundle_json(raw_json: String) -> Dictionary:
	## Parses and imports a `.mvsave.json` payload delivered by browser file-picker or drag-and-drop.
	if raw_json == "__ERR__:file_too_large":
		set_feedback("存档文件超过 16 MB 上限，无法导入", true)
		return {"ok": false, "reason": "file_too_large"}
	if raw_json == "__ERR__:read_failed":
		set_feedback("读取存档文件失败，请重新选择", true)
		return {"ok": false, "reason": "read_failed"}
	if raw_json == "__ERR__:invalid_file":
		set_feedback("请拖入有效的 .mvsave.json 存档文件", true)
		return {"ok": false, "reason": "invalid_file"}
	if raw_json == "__ERR__:empty_file" or raw_json.strip_edges().is_empty():
		set_feedback("读取存档文件为空", true)
		return {"ok": false, "reason": "empty_file"}
	var raw_bytes := raw_json.to_utf8_buffer()
	if raw_bytes.size() > WEB_MAX_IMPORT_BYTES:
		set_feedback("存档文件超过 16 MB 上限，无法导入", true)
		return {"ok": false, "reason": "file_too_large"}
	if save_store == null:
		save_store = IsleSaveScript.new()
	invalidate_slot_cache()
	var res := save_store.import_slot_bundle_json(raw_json, "", _is_web_async_persist())
	return _finish_import_result(res, "memory://web_upload.mvsave.json")


func _on_web_bundle_uploaded(args: Array) -> void:
	if args.is_empty():
		return
	import_web_bundle_json(String(args[0]))


func _open_native_import_dialog() -> void:
	if DisplayServer.get_name() == "headless":
		return
	if save_store == null:
		save_store = IsleSaveScript.new()
	if OS.has_feature("web"):
		_ensure_web_import_bridge()
		JavaScriptBridge.eval("""
			(function(){
				var inp = document.getElementById('_mv_save_file_input');
				if (!inp) return;
				inp.value = '';
				inp.click();
			})();
		""", true)
		return
	var start_dir := ProjectSettings.globalize_path(save_store.default_export_dir())
	DirAccess.make_dir_recursive_absolute(start_dir)
	var filters := PackedStringArray(["*.json ; MaiValley Save Bundle"])
	DisplayServer.file_dialog_show(
		"选择要导入的家园存档包 (.mvsave.json)",
		start_dir,
		"",
		false,
		DisplayServer.FILE_DIALOG_MODE_OPEN_FILE,
		filters,
		func(status: bool, selected_paths: PackedStringArray, _filter_idx: int) -> void:
			if status and not selected_paths.is_empty():
				trigger_import_path(String(selected_paths[0]))
	)


func _hit_id_at(pt: Vector2) -> String:
	if _close_rect.has_point(pt):
		return "close"
	if _header_save_rect.has_point(pt):
		return "hdr_save"
	if _header_title_return_rect.has_point(pt):
		return "hdr_return"
	if _pag_prev_rect.has_point(pt):
		return "pag_prev"
	if _pag_next_rect.has_point(pt):
		return "pag_next"
	for c_entry in _card_rects:
		var cr: Rect2 = c_entry["rect"] as Rect2
		if cr.has_point(pt):
			return "card_%d" % int(c_entry["index"])
	if _sub_mode == "slots":
		if _btn_confirm_del_rect.has_point(pt):
			return "confirm_del"
		if _btn_cancel_del_rect.has_point(pt):
			return "cancel_del"
		if _btn_new_rect.has_point(pt):
			return "new_slot"
		if _btn_import_rect.has_point(pt):
			return "open_import"
		if _btn_delete_rect.has_point(pt):
			return "delete_slot"
		if _btn_export_rect.has_point(pt):
			return "export_slot"
		if _btn_primary_rect.has_point(pt):
			return "primary_cta"
	else:
		if _btn_imp_back_rect.has_point(pt):
			return "imp_back"
		if _btn_imp_browse_rect.has_point(pt):
			return "imp_browse"
		if _btn_imp_folder_rect.has_point(pt):
			return "imp_folder"
		if _btn_imp_apply_rect.has_point(pt):
			return "imp_apply"
	return ""


func creation_target() -> String:
	var selected := get_selected_slot()
	if not selected.get("exists", true):
		return get_selected_slot_id()
	for slot in slots:
		if not slot.get("exists", true):
			return String(slot.slot_id)
	return ""


func begin_slot_transition(sfx_on_ok: String = "") -> bool:
	if _slot_transition_pending or not is_open:
		return false
	_slot_transition_pending = true
	_pending_transition_sfx = sfx_on_ok
	_kstate.reset(self)
	set_feedback("正在切换家园…")
	return true


func queue_slot_transition(request: Callable, sfx_on_ok: String = "") -> void:
	if begin_slot_transition(sfx_on_ok):
		_dispatch_slot_transition.call_deferred(request, _open_generation, sfx_on_ok)


func _dispatch_slot_transition(request: Callable, generation: int, sfx_on_ok: String = "") -> void:
	# Let the SubViewport finish dispatching input before removing the active scene.
	if OS.has_feature("web"):
		await RenderingServer.frame_post_draw
		if not is_inside_tree():
			return
		await get_tree().process_frame
	if not is_inside_tree() or not is_open or generation != _open_generation:
		return
	var host_ctx: Node = get_tree().root if get_tree() != null else self
	var result: Dictionary = request.call()
	var ok := bool(result.get("ok", false))
	if ok and not bool(result.get("noop", false)) and not sfx_on_ok.is_empty():
		_pending_transition_sfx = ""
		if host_ctx != null and is_instance_valid(host_ctx):
			FrontendSfx.play_frontend_sfx(sfx_on_ok, host_ctx)
	if is_inside_tree():
		finish_slot_transition(result)
	elif not ok and host_ctx != null and is_instance_valid(host_ctx):
		ValleyPocketUiTheme.play_sfx("cancel", host_ctx)


func finish_slot_transition(result: Dictionary) -> void:
	var sfx_to_play := _pending_transition_sfx
	_pending_transition_sfx = ""
	if not is_inside_tree():
		return
	_slot_transition_pending = false
	if bool(result.get("ok", false)):
		if not bool(result.get("noop", false)) and not sfx_to_play.is_empty():
			FrontendSfx.play_frontend_sfx(sfx_to_play, self)
		return
	var reason := String(result.get("reason", "slot_transition_failed"))
	push_warning("Slot transition stopped reason=%s" % reason)
	ValleyPocketUiTheme.play_sfx("cancel", self)
	refresh_slots(get_selected_slot_id())
	_emit_selected_biome_preview()
	set_feedback("切换家园失败，%s" % reason, true)


func _activate_hit(hit_id: String) -> void:
	if _slot_transition_pending or hit_id.is_empty():
		return
	if hit_id.begins_with("card_"):
		var idx := int(hit_id.substr(5))
		if _sub_mode == "slots":
			if idx >= 0 and idx < slots.size():
				var changed := (selected_index != idx)
				selected_index = idx
				_confirm_delete_slot = ""
				if not bool(slots[idx].get("exists", false)):
					invalidate_slot_cache()
					_compute_layout()
					queue_redraw()
					create_new_slot_requested.emit()
					return
				if changed:
					_play_slot_focus()
					_emit_selected_biome_preview()
				_compute_layout()
				queue_redraw()
		else:
			if idx >= 0 and idx < _bundles.size():
				_selected_bundle_idx = idx
				ValleyPocketUiTheme.play_sfx("cursor", self)
				queue_redraw()
		return

	match hit_id:
		"close":
			close_modal()
		"hdr_save":
			if not active_read_only and not active_volatile:
				invalidate_slot_cache()
				manual_save_requested.emit()
			else:
				set_feedback("当前会话为只读模式，无法直接覆盖原档", true)
		"hdr_return":
			invalidate_slot_cache()
			ValleyPocketUiTheme.play_sfx("confirm", self)
			return_to_startup_requested.emit()
		"pag_prev":
			if _sub_mode == "slots" and page > 0:
				page -= 1
				selected_index = page * CARDS_PER_PAGE
				_confirm_delete_slot = ""
				_play_slot_focus()
				_compute_layout()
				_emit_selected_biome_preview()
				queue_redraw()
			elif _sub_mode == "import" and _bundle_page > 0:
				var per_pb := _effective_bundles_per_page()
				_bundle_page -= 1
				_selected_bundle_idx = _bundle_page * per_pb
				ValleyPocketUiTheme.play_sfx("tab", self)
				_compute_layout()
				queue_redraw()
		"pag_next":
			if _sub_mode == "slots":
				var tp := maxi(1, int(ceilf(float(slots.size()) / float(CARDS_PER_PAGE))))
				if page + 1 < tp:
					page += 1
					selected_index = mini(slots.size() - 1, page * CARDS_PER_PAGE)
					_confirm_delete_slot = ""
					_play_slot_focus()
					_compute_layout()
					_emit_selected_biome_preview()
					queue_redraw()
			else:
				var per_pn := _effective_bundles_per_page()
				var tpb := maxi(1, int(ceilf(float(_bundles.size()) / float(per_pn))))
				if _bundle_page + 1 < tpb:
					_bundle_page += 1
					_selected_bundle_idx = mini(_bundles.size() - 1, _bundle_page * per_pn)
					ValleyPocketUiTheme.play_sfx("tab", self)
					_compute_layout()
					queue_redraw()
		"new_slot":
			if not _has_free_slot():
				ValleyPocketUiTheme.play_sfx("deny", self)
				set_feedback("3 个存档槽已满，请先删除一个空位再新建", true)
				return
			invalidate_slot_cache()
			create_new_slot_requested.emit()
		"open_import":
			_sub_mode = "import"
			_confirm_delete_slot = ""
			_tab_anim_s = 0.0
			ValleyPocketUiTheme.play_sfx("tab", self)
			refresh_bundles()
			if OS.has_feature("web") and _bundles.is_empty():
				_open_native_import_dialog()
		"delete_slot":
			request_delete_selected()
		"confirm_del":
			confirm_delete_selected()
		"cancel_del":
			cancel_delete_confirm()
		"export_slot":
			trigger_export_selected()
		"primary_cta":
			var sel := get_selected_slot()
			var spec := _primary_cta_spec(sel)
			if not bool(spec.get("enabled", false)):
				ValleyPocketUiTheme.play_sfx("cancel", self)
				return
			var act := String(spec.get("action", "none"))
			if act == "recover":
				trigger_recover_selected()
			elif act == "save":
				invalidate_slot_cache()
				manual_save_requested.emit()
			elif act in ["enter", "switch"]:
				var sid := String(sel.get("slot_id", ""))
				if not sid.is_empty():
					invalidate_slot_cache()
					enter_slot_requested.emit(sid)
			elif act == "create_slot":
				invalidate_slot_cache()
				create_new_slot_requested.emit()
		"imp_back":
			_sub_mode = "slots"
			_tab_anim_s = 0.0
			ValleyPocketUiTheme.play_sfx("tab", self)
			_compute_layout()
			queue_redraw()
		"imp_browse":
			ValleyPocketUiTheme.play_sfx("open", self)
			_open_native_import_dialog()
		"imp_folder":
			if OS.has_feature("web"):
				set_feedback("网页端存档保存在浏览器本地库，可通过「浏览文件」直接上传", false)
			elif save_store != null and DisplayServer.get_name() != "headless":
				var exp_abs := ProjectSettings.globalize_path(save_store.default_export_dir())
				DirAccess.make_dir_recursive_absolute(exp_abs)
				OS.shell_open(exp_abs)
				set_feedback("已在系统中打开存档备份目录", false)
		"imp_apply":
			if _selected_bundle_idx >= 0 and _selected_bundle_idx < _bundles.size():
				var bp := String(_bundles[_selected_bundle_idx].get("abs_path", ""))
				trigger_import_path(bp)


func _collect_hit_rects() -> Dictionary:
	var out: Dictionary = {}
	if _close_rect.has_area():
		out["close"] = _close_rect
	if _header_save_rect.has_area():
		out["hdr_save"] = _header_save_rect
	if _header_title_return_rect.has_area():
		out["hdr_return"] = _header_title_return_rect
	if _pag_prev_rect.has_area():
		out["pag_prev"] = _pag_prev_rect
	if _pag_next_rect.has_area():
		out["pag_next"] = _pag_next_rect
	for c_entry in _card_rects:
		var cr: Rect2 = c_entry["rect"] as Rect2
		if cr.has_area():
			out["card_%d" % int(c_entry["index"])] = cr
	if _sub_mode == "slots":
		if _btn_confirm_del_rect.has_area():
			out["confirm_del"] = _btn_confirm_del_rect
		if _btn_cancel_del_rect.has_area():
			out["cancel_del"] = _btn_cancel_del_rect
		if _btn_new_rect.has_area():
			out["new_slot"] = _btn_new_rect
		if _btn_import_rect.has_area():
			out["open_import"] = _btn_import_rect
		if _btn_delete_rect.has_area():
			out["delete_slot"] = _btn_delete_rect
		if _btn_export_rect.has_area():
			out["export_slot"] = _btn_export_rect
		if _btn_primary_rect.has_area():
			out["primary_cta"] = _btn_primary_rect
	else:
		if _btn_imp_back_rect.has_area():
			out["imp_back"] = _btn_imp_back_rect
		if _btn_imp_browse_rect.has_area():
			out["imp_browse"] = _btn_imp_browse_rect
		if _btn_imp_folder_rect.has_area():
			out["imp_folder"] = _btn_imp_folder_rect
		if _btn_imp_apply_rect.has_area():
			out["imp_apply"] = _btn_imp_apply_rect
	return out


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	if _slot_transition_pending:
		accept_event()
		return
	var hit_map := _collect_hit_rects()
	if event is InputEventMouseMotion:
		_kstate.update(self, event, hit_map)
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_activate_hit("pag_prev")
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_activate_hit("pag_next")
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			if not _confirm_delete_slot.is_empty():
				cancel_delete_confirm()
				accept_event()
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		var hid := _hit_id_at(mb.position)
		if mb.pressed:
			if not _panel_rect.has_point(mb.position):
				if not _confirm_delete_slot.is_empty():
					cancel_delete_confirm()
					accept_event()
					return
				if mode == "ingame" or can_return_to_title:
					close_modal()
					accept_event()
					return
			_kstate.update(self, event, hit_map)
			# Double-click on a healthy slot card enters/switches directly!
			if mb.double_click and hid.begins_with("card_") and _sub_mode == "slots":
				_activate_hit(hid)
				var sel := get_selected_slot()
				var spec := _primary_cta_spec(sel)
				if String(spec.get("action", "")) in ["enter", "switch"]:
					_activate_hit("primary_cta")
			accept_event()
		else:
			var prev_p := _kstate.pressed_id
			_kstate.update(self, event, hit_map)
			if not prev_p.is_empty() and prev_p == hid:
				_activate_hit(hid)
			accept_event()


func _unhandled_input(event: InputEvent) -> void:
	if not is_open or not visible or not (event is InputEventKey):
		return
	var vp := get_viewport()
	if _slot_transition_pending:
		vp.set_input_as_handled()
		return
	if vp != null:
		var fo := vp.gui_get_focus_owner()
		if fo is LineEdit or fo is TextEdit:
			return
	var ke := event as InputEventKey
	if not ke.pressed or ke.echo:
		return
	match ke.keycode:
		KEY_ESCAPE:
			if not _confirm_delete_slot.is_empty():
				cancel_delete_confirm()
				get_viewport().set_input_as_handled()
			elif _sub_mode == "import":
				_activate_hit("imp_back")
				get_viewport().set_input_as_handled()
			elif mode == "ingame" or can_return_to_title:
				close_modal()
				get_viewport().set_input_as_handled()
		KEY_LEFT, KEY_UP:
			if _sub_mode == "slots" and slots.size() > 1:
				_select_slot_index(maxi(0, selected_index - 1))
				get_viewport().set_input_as_handled()
			elif _sub_mode == "import" and _bundles.size() > 1:
				var per_up := _effective_bundles_per_page()
				_selected_bundle_idx = maxi(0, _selected_bundle_idx - 1)
				_bundle_page = _selected_bundle_idx / per_up
				ValleyPocketUiTheme.play_sfx("cursor", self)
				_compute_layout()
				queue_redraw()
				get_viewport().set_input_as_handled()
		KEY_RIGHT, KEY_DOWN:
			if _sub_mode == "slots" and slots.size() > 1:
				_select_slot_index(mini(slots.size() - 1, selected_index + 1))
				get_viewport().set_input_as_handled()
			elif _sub_mode == "import" and _bundles.size() > 1:
				var per_dn := _effective_bundles_per_page()
				_selected_bundle_idx = mini(_bundles.size() - 1, _selected_bundle_idx + 1)
				_bundle_page = _selected_bundle_idx / per_dn
				ValleyPocketUiTheme.play_sfx("cursor", self)
				_compute_layout()
				queue_redraw()
				get_viewport().set_input_as_handled()
		KEY_ENTER, KEY_KP_ENTER:
			if _sub_mode == "slots" and _confirm_delete_slot.is_empty():
				var vp_e := get_viewport()
				if vp_e != null:
					vp_e.set_input_as_handled()
				var sel_e := get_selected_slot()
				if sel_e.is_empty() or not bool(sel_e.get("exists", false)):
					_activate_hit("new_slot")
				else:
					_activate_hit("primary_cta")
			elif _sub_mode == "import" and _selected_bundle_idx >= 0:
				var vp_i := get_viewport()
				if vp_i != null:
					vp_i.set_input_as_handled()
				_activate_hit("imp_apply")


func _draw() -> void:
	if not is_open:
		return
	if _layout_dirty or _layout_vp_size != size:
		_compute_layout()
	var f := M.get_body_font()
	if f == null:
		return

	# Warm translucent backdrop (lighter in startup mode so the live 3D HD-2D Harbor/Lake vista breathes behind!)
	var bd_col := Color(0.16, 0.14, 0.12, 0.24) if mode == "startup" else M.COL_BACKDROP
	draw_rect(Rect2(Vector2.ZERO, size), bd_col, true)

	# Layer 1: Tactile Molded Beige Millennium Hardware Chassis
	M.draw_chassis(self, _panel_rect, true, M.COL_PANEL)

	var header_title := "导入家园存档包" if _sub_mode == "import" else ("选择家园存档" if mode == "startup" else "家园存档管理")
	var right_lim := _panel_rect.end.x - 16.0
	if _header_save_rect.size.x > 0.0:
		right_lim = _header_save_rect.position.x - 6.0
	elif _header_title_return_rect.size.x > 0.0:
		right_lim = _header_title_return_rect.position.x - 6.0
	elif _close_rect.size.x > 0.0:
		right_lim = _close_rect.position.x - 6.0
	M.draw_module_header(self, _panel_rect, header_title, f, _is_compact, right_lim, true, mode == "ingame" and not _is_compact and _header_save_rect.size.x <= 0.0)

	# Top-right controls (zero redundant slot-count pill over 3 visible bays)
	if mode == "startup":
		if _close_rect.size.x > 0.0:
			M.draw_icon_keycap(
				self,
				_close_rect,
				"close",
				"",
				"normal",
				_kstate.is_pressed("close"),
				_kstate.is_hovered("close")
			)
	else:
		if _header_save_rect.size.x > 0.0:
			var sv_ok := not active_read_only and not active_volatile
			M.draw_icon_keycap(
				self,
				_header_save_rect,
				"save_card",
				"",
				"mint" if sv_ok else "locked",
				sv_ok and _kstate.is_pressed("hdr_save"),
				sv_ok and _kstate.is_hovered("hdr_save")
			)
		if _header_title_return_rect.size.x > 0.0:
			M.draw_icon_keycap(
				self,
				_header_title_return_rect,
				"logout",
				"主界面",
				"normal",
				_kstate.is_pressed("hdr_return"),
				_kstate.is_hovered("hdr_return")
			)
		if _close_rect.size.x > 0.0:
			M.draw_icon_keycap(
				self,
				_close_rect,
				"close",
				"",
				"normal",
				_kstate.is_pressed("close"),
				_kstate.is_hovered("close")
			)

	# Layer 2: Warm Molded Putty 3-Bay Cartridge Deck (slots) or Recessed Cream LCD (import)
	if _sub_mode == "slots":
		_draw_warm_bay_deck(_lcd_rect)
	else:
		M.draw_lcd_screen(self, _lcd_rect, false, true)

	var y_off := IsleMotionScript.calc_tab_switch_offset_y(_tab_anim_s)
	if _sub_mode == "slots":
		_draw_slots_lcd(f, y_off)
	else:
		_draw_import_lcd(f, y_off)

	# Feedback strip above footer (when present)
	if not _feedback_text.is_empty():
		var fb_y := roundf(_lcd_rect.end.y + 3.0)
		var fb_r := Rect2(_lcd_rect.position.x, fb_y, _lcd_rect.size.x, 18.0)
		var fb_bg := Color("#FCEAE5") if _feedback_is_error else Color("#E9F6EC")
		var fb_bd := Color("#E2A496") if _feedback_is_error else Color("#A6D4B2")
		var fb_fg := Color("#9A3220") if _feedback_is_error else Color("#21653A")
		var fb_ic := "alert" if _feedback_is_error else "check"
		M.draw_badge_pill(self, fb_r, fb_ic, _feedback_text, fb_bg, fb_bd, fb_fg, false)

	# Footer Mechanical Keycaps
	if _sub_mode == "slots":
		_draw_slots_footer(f)
	else:
		_draw_import_footer()
	if _kstate.is_hovered("hdr_save") and _header_save_rect.has_area():
		M.draw_key_hint(self, _header_save_rect, "立即保存")


func _draw_warm_bay_deck(r: Rect2) -> void:
	## Warm molded putty recessed hardware deck well (#DDD4BF) with subtle molded ribs — zero dark slab!
	var x := roundf(r.position.x)
	var y := roundf(r.position.y)
	var w := roundf(r.size.x)
	var h := roundf(r.size.y)
	draw_rect(Rect2(x + 1.0, y, w - 2.0, h), Color("#8E8571"), true)
	draw_rect(Rect2(x, y + 1.0, w, h - 2.0), Color("#8E8571"), true)
	draw_rect(Rect2(x + 1.0, y + 1.0, w - 2.0, h - 2.0), Color("#DDD4BF"), true)
	var ry := y + 26.0
	while ry < y + h - 8.0:
		draw_rect(Rect2(x + 4.0, ry, w - 8.0, 1.0), Color("#D2C8B2"), true)
		ry += 12.0
	draw_rect(Rect2(x + 1.0, y + 1.0, w - 2.0, 2.0), Color("#C4B9A2"), true)
	draw_rect(Rect2(x + 1.0, y + h - 1.0, w - 2.0, 1.0), Color("#F6F1E3"), true)


func _draw_empty_cartridge_socket(f: Font, r: Rect2, is_sel: bool, is_hov: bool) -> void:
	var sx := roundf(r.position.x)
	var sy := roundf(r.position.y + 3.0)
	var cw := roundf(r.size.x)
	var ch := maxf(56.0, roundf(r.size.y - 5.0))
	var cavity := Color("#D8D0BC") if (is_sel or is_hov) else Color("#CFC6B0")
	draw_rect(Rect2(sx, sy, cw, ch), Color("#B5AA92"), true)
	draw_rect(Rect2(sx + 2.0, sy + 2.0, cw - 4.0, ch - 4.0), cavity, true)
	draw_rect(Rect2(sx + 2.0, sy + 2.0, cw - 4.0, 2.0), Color("#BEB49D"), true)
	# Side vertical guide rails
	draw_rect(Rect2(sx + 4.0, sy + 8.0, 3.0, maxf(16.0, ch - 24.0)), Color("#BDB39C"), true)
	draw_rect(Rect2(sx + cw - 7.0, sy + 8.0, 3.0, maxf(16.0, ch - 24.0)), Color("#BDB39C"), true)
	# Bottom warm brass connector socket
	var sock_w := maxf(24.0, cw - 28.0)
	var sock_x := roundf(sx + (cw - sock_w) * 0.5)
	var sock_y := roundf(sy + ch - 12.0)
	draw_rect(Rect2(sock_x, sock_y, sock_w, 8.0), Color("#8F8572"), true)
	var px := sock_x + 5.0
	while px + 3.0 <= sock_x + sock_w - 5.0:
		draw_rect(Rect2(px, sock_y + 2.0, 3.0, 4.0), Color("#C9A65B"), true)
		px += 7.0

	var text_w := maxf(40.0, cw - 16.0)
	var mid_y := roundf(sy + (ch - 14.0) * 0.5)
	M.draw_text(self, f, Vector2(sx + 8.0, M.text_baseline_y(mid_y - 8.0, 16.0, 12)), M.fit_text_px("空存档位", text_w, 12), HORIZONTAL_ALIGNMENT_CENTER, text_w, 12, Color("#4A443A"))
	if is_sel or is_hov:
		M.draw_focus_brackets(self, Rect2(sx, sy, cw, ch), _cursor_phase_s, M.COL_HOT)


func _draw_warm_cartridge(f: Font, r: Rect2, s: Dictionary, is_sel: bool, is_hov: bool, is_active_live: bool, seat_offset_px: float = -1.0) -> void:
	var x := roundf(r.position.x)
	var y := roundf(r.position.y)
	var w := roundf(r.size.x)
	var h := roundf(r.size.y)
	var default_seat := (CARTRIDGE_INSERT_SEAT_PX if (_slot_transition_pending and is_sel) else (CARTRIDGE_FOCUS_SEAT_PX if is_sel else 0.0))
	var eff_seat := default_seat if (seat_offset_px < 0.0 or DisplayServer.get_name() == "headless" or IsleMotionScript.is_reduced_motion()) else roundf(clampf(seat_offset_px, 0.0, CARTRIDGE_INSERT_SEAT_PX))
	var cy := y + eff_seat
	var st := String(s.get("status", "ok"))
	var is_lk := bool(s.get("is_lake", false))

	# Warm recessed hardware socket mouth at bottom
	draw_rect(Rect2(x - 2.0, y + h - 13.0, w + 4.0, 13.0), Color("#A89E87"), true)
	draw_rect(Rect2(x - 1.0, y + h - 12.0, w + 2.0, 11.0), Color("#7A715F"), true)

	# Molded plastic cartridge shell with top-right Poka-Yoke chamfer
	var shell := Color("#F8F3E6") if is_sel else (Color("#F2EBDA") if is_hov else Color("#EAE2CF"))
	if st == "corrupt":
		shell = Color("#F8ECE8") if is_sel else Color("#EFE1DC")
	var shell_hi := Color("#FFFDF8")
	var bd := M.COL_DANGER if (st == "corrupt" and is_sel) else Color("#5A544A")
	var body_h := minf(maxf(54.0, h - 6.0), maxf(50.0, (y + h - 2.0) - cy))

	draw_rect(Rect2(x + 2.0, cy, w - 8.0, body_h), bd, true)
	draw_rect(Rect2(x, cy + 2.0, w - 2.0, body_h - 2.0), bd, true)
	draw_rect(Rect2(x + w - 6.0, cy + 4.0, 6.0, body_h - 4.0), bd, true)
	draw_rect(Rect2(x + 2.0, cy + 2.0, w - 9.0, body_h - 3.0), shell, true)
	draw_rect(Rect2(x + w - 7.0, cy + 5.0, 5.0, body_h - 6.0), shell, true)
	draw_rect(Rect2(x + 3.0, cy + 2.0, maxf(10.0, w - 11.0), 2.0), shell_hi, true)
	draw_rect(Rect2(x + 2.0, cy + 3.0, 2.0, maxf(10.0, body_h - 6.0)), shell_hi, true)
	draw_rect(Rect2(x + 3.0, cy + body_h - 3.0, w - 6.0, 2.0), Color("#C2B8A1"), true)

	# Top horizontal thumb-grip ridges + tactile status slider
	var grip_w := maxf(16.0, w - 36.0)
	for g in range(3):
		draw_rect(Rect2(x + 9.0, cy + 5.0 + float(g) * 4.0, grip_w, 1.0), Color("#C5BBA4"), true)
		draw_rect(Rect2(x + 9.0, cy + 6.0 + float(g) * 4.0, grip_w, 1.0), shell_hi, true)
	draw_rect(Rect2(x + w - 21.0, cy + 6.0, 10.0, 7.0), Color("#5A544A"), true)
	var tab_c := Color("#C94B38") if st == "corrupt" else (Color("#4FD07A") if (is_active_live or bool(s.get("is_last_active", false))) else Color("#F2885A"))
	draw_rect(Rect2(x + w - 20.0, cy + 7.0, 5.0, 5.0), tab_c, true)

	# Bottom brass connector pins seated into socket mouth
	var pin_w := maxf(24.0, w - 24.0)
	var pin_x := roundf(x + (w - pin_w) * 0.5)
	var pin_y := minf(roundf(cy + body_h - 1.0), y + h - 5.0)
	draw_rect(Rect2(pin_x, pin_y, pin_w, 5.0), Color("#574E42"), true)
	var pxi := pin_x + 4.0
	while pxi + 3.0 <= pin_x + pin_w - 4.0:
		draw_rect(Rect2(pxi, pin_y + 1.0, 3.0, 3.0), Color("#DFB553"), true)
		pxi += 6.0
	if eff_seat > CARTRIDGE_FOCUS_SEAT_PX + 0.5:
		draw_rect(Rect2(x - 2.0, y + h - 2.0, w + 4.0, 2.0), Color("#A89E87"), true)

	# Crisp White Sticker Label on Cartridge Belly
	var lx := x + 7.0
	var ly := cy + 20.0
	var lw := maxf(54.0, w - 14.0)
	var lh := maxf(40.0, body_h - 27.0)
	draw_rect(Rect2(lx - 1.0, ly - 1.0, lw + 2.0, lh + 2.0), Color("#B7AD96"), true)
	draw_rect(Rect2(lx, ly, lw, lh), Color("#FFFDF8"), true)

	# Top Season & Biome pastel band
	var band_h := 16.0 if lh < 102.0 else 18.0
	var band_bg := Color("#ECF6EC")
	var band_bd := Color("#AED4B2")
	var band_fg := Color("#286B3E")
	var band_txt := ""
	if st == "corrupt":
		band_bg = Color("#FCE8E4"); band_bd = Color("#DF9E92"); band_fg = Color("#9B2E1E")
		band_txt = "存档损坏"
	elif st == "web_unconfirmed" or bool(s.get("web_unconfirmed", false)):
		band_bg = Color("#FFF2DE"); band_bd = Color("#E2B678"); band_fg = Color("#8C4D16")
		band_txt = "待同步保存"
	elif st == "backup_recoverable":
		band_bg = Color("#FFF2DE"); band_bd = Color("#E2B678"); band_fg = Color("#8C4D16")
		band_txt = "备份可恢复"
	elif String(s.get("phase", "")) == "checkin":
		band_bg = Color("#EAF2FA"); band_bd = Color("#ACC8E2"); band_fg = Color("#2E5C84")
		band_txt = "登记中 · %s" % ("湖区" if is_lk else "海岛")
	else:
		var s_meta: Dictionary = SEASON_META.get(String(s.get("season_id", "summer")), SEASON_META["summer"]) as Dictionary
		band_bg = Color(String(s_meta.get("bg", "#ECF6EC")))
		band_bd = Color(String(s_meta.get("bd", "#AED4B2")))
		band_fg = Color(String(s_meta.get("fg", "#286B3E")))
		band_txt = "%s · %s" % [String(s_meta.get("label", "夏季")), "湖区" if is_lk else "海岛"]

	draw_rect(Rect2(lx, ly, lw, band_h), band_bg, true)
	draw_rect(Rect2(lx, ly + band_h, lw, 1.0), band_bd, true)
	M.draw_text(self, f, Vector2(lx + 5.0, M.text_baseline_y(ly, band_h, 12)), M.fit_text_px(band_txt, lw - 10.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, band_fg)

	# Clothed 3D Voxel Resident Portrait Well + Island & Player Names
	var p_sz := 38.0 if (lw >= 140.0 and lh >= 116.0) else (32.0 if (lw >= 122.0 and lh >= 96.0) else 26.0)
	var px0 := roundf(lx + 5.0)
	var py0 := roundf(ly + band_h + (5.0 if lh >= 98.0 else 4.0))
	var port_r := Rect2(px0, py0, p_sz, p_sz)
	var port_bg := Color("#EFE3DF") if st == "corrupt" else (Color("#E8F3EE") if is_lk else Color("#F3EEE1"))
	var port_bd := Color("#CFA89E") if st == "corrupt" else Color("#CFC5AE")
	draw_rect(port_r, port_bd, true)
	draw_rect(port_r.grow(-1.0), port_bg, true)
	if st == "corrupt":
		var err_ic := M.get_duotone_icon("alert", 12, false)
		if err_ic != null:
			draw_texture(err_ic, Vector2(roundf(port_r.position.x + (p_sz - 12.0) * 0.5), roundf(port_r.position.y + (p_sz - 12.0) * 0.5)))
	else:
		var p_tex := _get_slot_portrait(s)
		if p_tex != null:
			draw_texture_rect(p_tex, port_r.grow(-2.0), false)

	var tx := roundf(port_r.end.x + 6.0)
	var tw := maxf(32.0, roundf(lx + lw - 5.0 - tx))
	var isl_nm := String(s.get("island_name", "MaiValley")).strip_edges()
	if isl_nm.is_empty():
		isl_nm = "MaiValley"
	var ply_nm := String(s.get("player_name", "麦麦")).strip_edges()
	if ply_nm.is_empty():
		ply_nm = "麦麦"
	var top_line_h := roundf(p_sz * 0.5)
	M.draw_text(self, f, Vector2(tx, M.text_baseline_y(py0, top_line_h, 12)), M.fit_text_px(isl_nm, tw, 12), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_INK_DEEP, true)
	M.draw_text(self, f, Vector2(tx, M.text_baseline_y(py0 + top_line_h, top_line_h, 12)), M.fit_text_px(ply_nm, tw, 12), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_SCREEN_DIM)

	# Bottom Metadata Area inside Sticker Label
	var div_y := roundf(port_r.end.y + (5.0 if lh >= 104.0 else 3.0))
	var rem_h := (ly + lh) - (div_y + 2.0)
	if rem_h >= 14.0:
		draw_rect(Rect2(lx + 5.0, div_y, lw - 10.0, 1.0), Color("#E5DEC9"), true)
		var meta_w := maxf(40.0, lw - 10.0)
		var row_a_y := div_y + (3.0 if rem_h >= 34.0 else 1.0)
		var row_a_txt := ""
		var row_b_txt := ""
		if st == "corrupt":
			row_a_txt = "主档异常已保留"
			row_b_txt = "无可用自动备份"
		else:
			var res_arr: Variant = s.get("preview_residents", [])
			var res_n := (res_arr as Array).size() if (res_arr is Array) else 0
			var days_n := int(s.get("days_played", 0))
			var day_s := "启程前" if days_n <= 0 else ("第 %d 天" % days_n)
			if res_n > 0:
				if meta_w >= 126.0:
					row_a_txt = "常驻居民 %d 位" % res_n
					row_b_txt = "%s · %s" % [day_s, _format_bells(int(s.get("total_bells", 0)))]
				elif meta_w >= 106.0:
					row_a_txt = "居民 %d 位 · %s" % [res_n, "启程前" if days_n <= 0 else ("第%d天" % days_n)]
					row_b_txt = _format_bells(int(s.get("total_bells", 0)))
				else:
					row_a_txt = "%d位 · %s" % [res_n, "启程前" if days_n <= 0 else ("第%d天" % days_n)]
					row_b_txt = _format_bells(int(s.get("total_bells", 0)))
			else:
				row_a_txt = day_s
				row_b_txt = _format_bells(int(s.get("total_bells", 0)))
		M.draw_text(self, f, Vector2(lx + 5.0, M.text_baseline_y(row_a_y, 15.0, 12)), M.fit_text_px(row_a_txt, meta_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_DANGER if st == "corrupt" else Color("#4A443A"))
		if rem_h >= 33.0:
			var row_b_y := row_a_y + 16.0
			M.draw_text(self, f, Vector2(lx + 5.0, M.text_baseline_y(row_b_y, 15.0, 12)), M.fit_text_px(row_b_txt, meta_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, Color("#7B7263"))
		if rem_h >= 52.0 and st != "corrupt":
			var row_c_y := row_a_y + 32.0
			var ts_s := _format_saved_time(int(s.get("saved_at_unix", 0)))
			M.draw_text(self, f, Vector2(lx + 5.0, M.text_baseline_y(row_c_y, 15.0, 12)), M.fit_text_px(ts_s, meta_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, Color("#8D8474"))

	if is_sel:
		M.draw_focus_brackets(self, Rect2(x, cy, w, body_h + 2.0), _cursor_phase_s, M.COL_HOT)


func _draw_slots_lcd(f: Font, y_off: float) -> void:
	if slots.is_empty():
		M.draw_empty_state(
			self,
			_lcd_rect,
			"save_card",
			"暂无家园存档",
			""
		)
		return

	var rail_h := 16.0 if _is_compact else 18.0
	for c_entry in _card_rects:
		var idx: int = int(c_entry["index"])
		if idx < 0 or idx >= slots.size():
			continue
		var s: Dictionary = slots[idx]
		var r_base: Rect2 = c_entry["rect"] as Rect2
		var r := Rect2(r_base.position.x, roundf(r_base.position.y + y_off), r_base.size.x, r_base.size.y)
		var is_sel := (idx == selected_index)
		var hit_id := "card_%d" % idx
		var is_hov := _kstate.is_hovered(hit_id)
		var sid := String(s.get("slot_id", ""))
		var st := String(s.get("status", "ok"))
		var exists := bool(s.get("exists", false))
		var is_active_live := (mode == "ingame" and not active_volatile and sid == active_slot_id)
		var is_recent := exists and bool(s.get("is_last_active", false))

		# Bay Top Rail: LED + "存档 N" + optional status marker
		M.draw_led(self, Vector2(r.position.x + 2.0, roundf(r.position.y + (rail_h - 6.0) * 0.5)), is_sel or is_active_live or is_recent)
		var tag_txt := ""
		var tag_col := Color("#26754B")
		if exists:
			if is_active_live:
				tag_txt = "当前"
			elif st == "corrupt":
				tag_txt = "损坏"
				tag_col = M.COL_DANGER
			elif st == "web_unconfirmed" or bool(s.get("web_unconfirmed", false)):
				tag_txt = "待同步"
				tag_col = Color("#8C4D16")
			elif st == "backup_recoverable":
				tag_txt = "可恢复"
				tag_col = Color("#8C4D16")
			elif is_recent:
				tag_txt = "最近"
		var tag_w := M.measure_text_px(tag_txt, 12) if not tag_txt.is_empty() else 0.0
		var slot_lbl := "存档 %d" % (idx + 1)
		var slot_lbl_x := roundf(r.position.x + 13.0)
		var slot_lbl_avail := maxf(36.0, r.end.x - 4.0 - (tag_w + 6.0 if tag_w > 0.0 else 0.0) - slot_lbl_x)
		M.draw_text(self, f, Vector2(slot_lbl_x, M.text_baseline_y(r.position.y, rail_h, 12)), M.fit_text_px(slot_lbl, slot_lbl_avail, 12), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_INK_DEEP if is_sel else Color("#5F5849"))
		if not tag_txt.is_empty():
			M.draw_text(self, f, Vector2(roundf(r.end.x - 3.0 - tag_w), M.text_baseline_y(r.position.y, rail_h, 12)), tag_txt, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, tag_col)

		var cart_r := Rect2(r.position.x, roundf(r.position.y + rail_h + 2.0), r.size.x, maxf(64.0, r.size.y - rail_h - 2.0))
		if not exists:
			_draw_empty_cartridge_socket(f, cart_r, is_sel, is_hov)
		else:
			var seat_v := _slot_seat_px[idx] if idx < _slot_seat_px.size() else -1.0
			_draw_warm_cartridge(f, cart_r, s, is_sel, is_hov, is_active_live, seat_v)

	var total_pages := maxi(1, int(ceilf(float(slots.size()) / float(CARDS_PER_PAGE))))
	if total_pages > 1:
		var pag_r := Rect2(_lcd_rect.position.x, _pag_prev_rect.position.y, _lcd_rect.size.x, _pag_prev_rect.size.y)
		M.draw_pagination_bar(self, pag_r, page, total_pages, _is_compact, _kstate)


func _draw_slots_footer(f: Font) -> void:
	var sel := get_selected_slot()
	var sel_id := String(sel.get("slot_id", ""))
	if not _confirm_delete_slot.is_empty() and _confirm_delete_slot == sel_id:
		var warn_s := "确认永久删除「%s」？" % String(sel.get("island_name", sel_id))
		var wx := _panel_rect.position.x + (12.0 if _tier == M.TIER_TINY else 14.0)
		var max_w := maxf(60.0, _btn_confirm_del_rect.position.x - wx - 8.0)
		M.draw_text(
			self,
			f,
			Vector2(wx, M.text_baseline_y(_btn_confirm_del_rect.position.y, _btn_confirm_del_rect.size.y, 12)),
			M.fit_text_px(warn_s, max_w, 12),
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			12,
			M.COL_DANGER,
			true
		)
		M.draw_icon_keycap(
			self,
			_btn_confirm_del_rect,
			"trash",
			"确认删除",
			"danger",
			_kstate.is_pressed("confirm_del"),
			_kstate.is_hovered("confirm_del")
		)
		M.draw_icon_keycap(
			self,
			_btn_cancel_del_rect,
			"close",
			"",
			"normal",
			_kstate.is_pressed("cancel_del"),
			_kstate.is_hovered("cancel_del")
		)
		return

	# MV-06: strictly ONE Coral primary CTA per view.
	# - No saves at all, OR focused on an empty bay (startup or ingame) -> `新建家园` is the single Coral primary,
	#   and Delete/Export are omitted since an empty slot has nothing to delete or export.
	# - Occupied save selected -> `新建家园` drops to neutral secondary (locked when 3/3 full)
	#   and the selected save's right-side CTA owns the Coral role.
	var can_create := _has_free_slot()
	var sel_exists := not sel.is_empty() and bool(sel.get("exists", false))
	var create_is_primary := is_new_slot_primary_cta()
	M.draw_icon_keycap(
		self,
		_btn_new_rect,
		"" if _btn_new_rect.size.x < 86.0 else "sparkle",
		"新建家园",
		"coral" if create_is_primary else ("normal" if can_create else "locked"),
		can_create and _kstate.is_pressed("new_slot"),
		can_create and _kstate.is_hovered("new_slot")
	)
	M.draw_icon_keycap(
		self,
		_btn_import_rect,
		"" if _btn_import_rect.size.x < 86.0 else "folder",
		"导入存档",
		"normal",
		_kstate.is_pressed("open_import"),
		_kstate.is_hovered("open_import")
	)

	if sel_exists:
		var can_del := _can_delete_slot(sel)
		if _btn_delete_rect.has_area():
			M.draw_icon_keycap(
				self,
				_btn_delete_rect,
				"" if _btn_delete_rect.size.x < 60.0 else "trash",
				"删除",
				"normal" if can_del else "locked",
				can_del and _kstate.is_pressed("delete_slot"),
				can_del and _kstate.is_hovered("delete_slot")
			)
		var can_exp := _can_export_slot(sel)
		if _btn_export_rect.has_area():
			M.draw_icon_keycap(
				self,
				_btn_export_rect,
				"" if _btn_export_rect.size.x < 60.0 else "package",
				"导出",
				"normal" if can_exp else "locked",
				can_exp and _kstate.is_pressed("export_slot"),
				can_exp and _kstate.is_hovered("export_slot")
			)
		if _btn_primary_rect.has_area():
			var cta := _primary_cta_spec(sel)
			var cta_ok := bool(cta.get("enabled", false))
			M.draw_icon_keycap(
				self,
				_btn_primary_rect,
				"" if _btn_primary_rect.size.x < 104.0 else String(cta.get("icon", "home")),
				String(cta.get("label", "继续游戏")),
				String(cta.get("tone", "coral")),
				cta_ok and _kstate.is_pressed("primary_cta"),
				cta_ok and _kstate.is_hovered("primary_cta")
			)


func _draw_import_lcd(f: Font, y_off: float) -> void:
	var inner_pad := 6.0 if _is_compact else 9.0
	var note_y := roundf(_lcd_rect.position.y + inner_pad)
	var is_web_ui := _is_web_runtime()
	var note_s := "选择存档文件，或直接将 .mvsave.json 拖入窗口" if is_web_ui else "本地存档包 · 导入后生成独立新档"
	M.draw_text(
		self,
		f,
		Vector2(_lcd_rect.position.x + inner_pad + 2.0, M.text_baseline_y(note_y, 16.0, 12)),
		M.fit_text_px(note_s, _lcd_rect.size.x - inner_pad * 2.0 - 4.0, 12),
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		12,
		M.COL_SCREEN_DIM
	)

	if _bundles.is_empty():
		var emp_r := Rect2(_lcd_rect.position.x, note_y + 18.0, _lcd_rect.size.x, _lcd_rect.size.y - 24.0)
		var emp_title := "拖入或选择 .mvsave.json 存档包" if is_web_ui else "备份目录中暂无 .mvsave.json 存档包"
		var emp_sub := "支持 .mvsave.json 家园存档包"
		M.draw_empty_state(
			self,
			emp_r,
			"folder",
			emp_title,
			emp_sub
		)
		return

	var eff_y_off := _calc_import_y_off(y_off)
	for c_entry in _card_rects:
		var idx: int = int(c_entry["index"])
		if idx < 0 or idx >= _bundles.size():
			continue
		var b: Dictionary = _bundles[idx]
		var r_base: Rect2 = c_entry["rect"] as Rect2
		var r := Rect2(r_base.position.x, roundf(r_base.position.y + eff_y_off), r_base.size.x, r_base.size.y)
		var is_sel := (idx == _selected_bundle_idx)
		var hit_id := "card_%d" % idx
		var is_hov := _kstate.is_hovered(hit_id)

		M._draw_round_box(self, r, Color("#FFFDF7") if is_sel else (Color("#FBF7EC") if is_hov else Color("#F5EFE1")), M.COL_HOT if is_sel else Color("#D6CCB8"), 1, 8)
		if is_sel:
			M.draw_focus_brackets(self, r, _cursor_phase_s, M.COL_HOT)

		var ic := M.get_duotone_icon("save_card", 24, false)
		if ic != null:
			draw_texture(ic, Vector2(roundf(r.position.x + 10.0), roundf(r.position.y + (r.size.y - 24.0) * 0.5)))

		var tx := roundf(r.position.x + 42.0)
		var right_x := roundf(r.end.x - 10.0)
		var biome_s := "湖区" if bool(b.get("is_lake", false)) else "海岛"
		var ugc_n := int(b.get("ugc_count", 0))
		var ugc_s := " · 自制 %d" % ugc_n if ugc_n > 0 else ""
		var top_s := "%s · %s（%s · 第 %d 天 · %s%s）" % [
			String(b.get("player_name", "麦麦")),
			String(b.get("island_name", "MaiValley")),
			biome_s,
			int(b.get("days_played", 0)),
			_format_bells(int(b.get("total_bells", 0))),
			ugc_s,
		]
		var top_y_off := 2.0 if r.size.y < 38.0 else 4.0
		var top_box_h := 14.0 if r.size.y < 38.0 else 18.0
		var sub_bot_off := 15.0 if r.size.y < 38.0 else 21.0
		var sub_box_h := 14.0 if r.size.y < 38.0 else 16.0
		M.draw_text(self, f, Vector2(tx, M.text_baseline_y(r.position.y + top_y_off, top_box_h, 12)), M.fit_text_px(top_s, right_x - tx, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
		var sub_s := "%s · 导出于 %s" % [String(b.get("filename", "")), _format_saved_time(int(b.get("exported_at_unix", 0)))]
		M.draw_text(self, f, Vector2(tx, M.text_baseline_y(r.end.y - sub_bot_off, sub_box_h, 12)), M.fit_text_px(sub_s, right_x - tx, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)

	var per_page_draw := _effective_bundles_per_page()
	var total_pages := maxi(1, int(ceilf(float(_bundles.size()) / float(per_page_draw))))
	if total_pages > 1:
		var pag_r := Rect2(_lcd_rect.position.x, _pag_prev_rect.position.y, _lcd_rect.size.x, _pag_prev_rect.size.y)
		M.draw_pagination_bar(self, pag_r, _bundle_page, total_pages, _is_compact, _kstate)


func _draw_import_footer() -> void:
	var is_web_ui := _is_web_runtime()
	var can_imp := (_selected_bundle_idx >= 0 and _selected_bundle_idx < _bundles.size())
	var browse_is_primary := is_web_ui and not can_imp
	M.draw_icon_keycap(
		self,
		_btn_imp_back_rect,
		"chevron_left",
		"返回",
		"normal",
		_kstate.is_pressed("imp_back"),
		_kstate.is_hovered("imp_back")
	)
	M.draw_icon_keycap(
		self,
		_btn_imp_browse_rect,
		"folder",
		"选择存档文件" if is_web_ui else "选择文件",
		"coral" if browse_is_primary else "normal",
		_kstate.is_pressed("imp_browse"),
		_kstate.is_hovered("imp_browse")
	)
	if _btn_imp_folder_rect.size.x > 0.0:
		M.draw_icon_keycap(
			self,
			_btn_imp_folder_rect,
			"package",
			"备份目录",
			"normal",
			_kstate.is_pressed("imp_folder"),
			_kstate.is_hovered("imp_folder")
		)
	M.draw_icon_keycap(
		self,
		_btn_imp_apply_rect,
		"check",
		"导入所选",
		"coral" if can_imp else "locked",
		can_imp and _kstate.is_pressed("imp_apply"),
		can_imp and _kstate.is_hovered("imp_apply")
	)
