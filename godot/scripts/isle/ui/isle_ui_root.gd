extends CanvasLayer
class_name IsleUiRoot
## Top-level UI coordinator for MaiValley Isle mode.
## Mounts lightweight HUD overlays at boot and lazy-loads all 34 modal controllers on first access
## with 100% signal/setup/layout parity.

const IsleHudScript = preload("res://scripts/isle/ui/isle_hud.gd")
const IsleWorldBubbleOverlayScript = preload("res://scripts/isle/ui/isle_world_bubble_overlay.gd")
const IsleDialogueBoxScript = preload("res://scripts/isle/ui/isle_dialogue_box.gd")
const IsleContextMenuScript = preload("res://scripts/isle/ui/isle_context_menu.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")

const ROOM_WIPE_IRIS_SHADER_CODE := """
shader_type canvas_item;
uniform float iris_radius = 1.2;
uniform float iris_mode = 0.0;
uniform float aspect = 1.6;
uniform float pixel_steps = 90.0;

void fragment() {
	if (iris_mode > 0.5) {
		vec2 grid = max(vec2(1.0), vec2(pixel_steps * aspect, pixel_steps));
		vec2 p = (floor(UV * grid) + 0.5) / grid;
		vec2 d = (p - vec2(0.5)) * vec2(aspect, 1.0);
		if (length(d) < iris_radius) {
			COLOR = vec4(COLOR.rgb, 0.0);
		}
	}
}
"""

const MODAL_DEFS: Dictionary = {
	"terraforming_bar": ["res://scripts/isle/ui/isle_terraforming_bar.gd", "IsleTerraformingBar"],
	"cabin_shelf_tray": ["res://scripts/isle/ui/isle_cabin_shelf_tray.gd", "IsleCabinShelfTray"],
	"cabin_ledger_modal": ["res://scripts/isle/ui/isle_cabin_ledger_modal.gd", "IsleCabinLedgerModal"],
	"decor_ui": ["res://scripts/isle/ui/isle_interior_decor_ui.gd", "IsleInteriorDecorUi"],
	"outdoor_decor_ui": ["res://scripts/isle/ui/isle_outdoor_decor_ui.gd", "IsleOutdoorDecorUi"],
	"pocket_modal": ["res://scripts/isle/ui/isle_pocket_modal.gd", "IslePocketModal"],
	"nook_phone": ["res://scripts/isle/ui/isle_nook_phone.gd", "IsleNookPhone"],
	"miles_modal": ["res://scripts/isle/ui/isle_nook_miles_modal.gd", "IsleNookMilesModal"],
	"map_modal": ["res://scripts/isle/ui/isle_map_modal.gd", "IsleMapModal"],
	"passport_modal": ["res://scripts/isle/ui/isle_passport_modal.gd", "IslePassportModal"],
	"onboarding_ui": ["res://scripts/isle/ui/isle_onboarding_ui.gd", "IsleOnboardingUi"],
	"tool_ring_ui": ["res://scripts/isle/ui/isle_tool_ring_ui.gd", "IsleToolRingUi"],
	"diy_modal": ["res://scripts/isle/ui/isle_diy_modal.gd", "IsleDiyModal"],
	"woodcraft_studio_modal": ["res://scripts/isle/ui/isle_woodcraft_studio_modal.gd", "IsleWoodcraftStudioModal"],
	"critterpedia_modal": ["res://scripts/isle/ui/isle_critterpedia_modal.gd", "IsleCritterpediaModal"],
	"nook_stop_modal": ["res://scripts/isle/ui/isle_nook_stop_modal.gd", "IsleNookStopModal"],
	"home_modal": ["res://scripts/isle/ui/isle_home_modal.gd", "IsleHomeModal"],
	"renovation_modal": ["res://scripts/isle/ui/isle_house_renovation_modal.gd", "IsleHouseRenovationModal"],
	"mailbox_modal": ["res://scripts/isle/ui/isle_mailbox_modal.gd", "IsleMailboxModal"],
	"camera_mode": ["res://scripts/isle/ui/isle_camera_mode.gd", "IsleCameraMode"],
	"town_hall_modal": ["res://scripts/isle/ui/isle_town_hall_modal.gd", "IsleTownHallModal"],
	"reactions_ui": ["res://scripts/isle/ui/isle_reactions_ui.gd", "IsleReactionsUi"],
	"villager_modal": ["res://scripts/isle/ui/isle_villager_modal.gd", "IsleVillagerModal"],
	"gift_picker_modal": ["res://scripts/isle/ui/isle_gift_picker_modal.gd", "IsleGiftPickerModal"],
	"airport_modal": ["res://scripts/isle/ui/isle_airport_modal.gd", "IsleAirportModal"],
	"tailor_modal": ["res://scripts/isle/ui/isle_tailor_modal.gd", "IsleTailorModal"],
	"design_modal": ["res://scripts/isle/ui/isle_design_modal.gd", "IsleDesignModal"],
	"event_modal": ["res://scripts/isle/ui/isle_event_modal.gd", "IsleEventModal"],
	"photo_album_modal": ["res://scripts/isle/ui/isle_photo_album_modal.gd", "IslePhotoAlbumModal"],
	"settings_modal": ["res://scripts/isle/ui/isle_settings_modal.gd", "IsleSettingsModal"],
	"save_manager_modal": ["res://scripts/isle/ui/isle_save_manager_modal.gd", "IsleSaveManagerModal"],
	"daily_book": ["res://scripts/isle/ui/isle_daily_book.gd", "IsleDailyBook"],
	"profile_editor": ["res://scripts/isle/ui/isle_profile_editor.gd", "IsleProfileEditor"],
	"companion_chat_modal": ["res://scripts/isle/ui/isle_companion_chat_modal.gd", "IsleCompanionChatModal"],
}

## 25 MODAL_DEFS surfaces safe to pause the unseen main-world 3D SubViewport behind
## (paired with `_character_studio` and `_tabletop_modal` = 27 total paused surfaces;
## live-world overlays such as camera_mode, onboarding_ui, title_screen, save_manager_modal,
## decor_ui, outdoor_decor_ui, terraforming_bar, tool_ring_ui, reactions_ui, cabin_shelf_tray,
## dialogue, context_menu, pentatonic_bar, and harbor_overlay stay strictly UPDATE_ALWAYS).
const MODAL_3D_PAUSE_WHITELIST: Array[String] = [
	"woodcraft_studio_modal",
	"diy_modal",
	"passport_modal",
	"renovation_modal",
	"pocket_modal",
	"nook_phone",
	"miles_modal",
	"map_modal",
	"critterpedia_modal",
	"nook_stop_modal",
	"home_modal",
	"mailbox_modal",
	"town_hall_modal",
	"villager_modal",
	"gift_picker_modal",
	"airport_modal",
	"tailor_modal",
	"design_modal",
	"event_modal",
	"photo_album_modal",
	"settings_modal",
	"daily_book",
	"profile_editor",
	"companion_chat_modal",
	"cabin_ledger_modal",
]

const MODAL_3D_LIVE_WORLD_GUARDS: Array[String] = [
	"camera_mode",
	"onboarding_ui",
	"save_manager_modal",
	"decor_ui",
	"outdoor_decor_ui",
	"tool_ring_ui",
	"reactions_ui",
	"cabin_shelf_tray",
]

signal interact_requested()
signal nearby_entry_selected(index: int, anchor_screen_pos: Vector2)
signal world_context_action_selected(action: Dictionary)
signal context_dining_action_selected(action_id: String, payload: Dictionary)
signal context_music_action_selected(action_id: String, payload: Dictionary)
signal context_custom_midi_pick_requested(payload: Dictionary)
signal context_habitat_action_selected(action_id: String, payload: Dictionary)
signal context_exhibition_action_selected(action_id: String, payload: Dictionary)
signal pentatonic_note_played(hz: float, actor_pos: Vector3)
signal pentatonic_bar_closed()
signal recenter_camera_requested()
signal overhead_view_requested()
signal roof_cutaway_requested()
signal offscreen_indicator_requested()
signal resident_follow_requested(vid: String, follow: bool)
signal resident_control_requested(vid: String, take: bool)
signal resident_move_home_requested(vid: String, target_home_id: String)
signal build_home_requested(move_resident_cid: String)
signal pocket_action_requested(action: String, slot_idx: int, extra: Dictionary)
signal phone_app_requested(app_id: String)
signal claim_plus_requested(slot_idx: int)
signal claim_arrival_requested(step_id: String)
signal reroll_plus_requested(slot_idx: int)
signal miles_pin_offer_requested(offer_id: String)
signal claim_milestone_requested(mid: String, tier_idx: int)
signal claim_all_miles_requested()
signal focus_start_requested(minutes: int)
signal focus_cancel_requested()
signal focus_preset_selected(minutes: int)
signal title_changed(prefix: String, suffix: String)
signal passport_profile_requested()
signal passport_peer_block_toggled(fp_id: String, blocked: bool)
signal passport_peer_say_to_requested(fp_id: String, peer_name: String)
signal harbor_say_submitted(text: String, target_fp: String)
signal harbor_player_typing()
signal harbor_channel_switch_requested(channel_id: int)
signal harbor_passcode_switch_requested(passcode: String)
signal harbor_auto_route_requested()
signal harbor_channels_refresh_requested()
signal harbor_copy_passcode_requested(passcode: String)
signal harbor_photo_cue_requested()
signal camera_harbor_sync_shutter_requested()
signal checkin_completed(player_name: String, preset_id: String, hemisphere: String, layout_idx: int)
signal checkin_opened()
signal checkin_closed()
signal checkin_hemisphere_changed(hemisphere: String)
signal checkin_region_changed(is_lake: bool, layout_idx: int)
signal checkin_step_changed(new_step: int)
signal checkin_preview_appearance_changed()
signal checkin_preview_yaw_changed(yaw_deg: float)
signal island_named(chosen_name: String)
signal tool_ring_slot_chosen(ring_idx: int)
signal tool_unequip_requested()
signal diy_craft_requested(recipe_id: String, batch_qty: int)
signal diy_customize_requested(pocket_slot: int, variant_id: String)
signal diy_custom_craft_requested(payload: Dictionary)
signal diy_open_design_requested()
signal diy_open_tabletop_requested()
signal tabletop_open_requested(params: Dictionary)
signal tabletop_join_requested(table_id: String, role: String)
signal tabletop_start_requested(table_id: String)
signal tabletop_action_requested(table_id: String, action: Dictionary)
signal tabletop_leave_requested(table_id: String)
signal tabletop_invite_requested(table_id: String, target_id: String, target_name: String)
signal tabletop_takeover_requested(table_id: String, seat_id: String)
signal tabletop_box_save_requested(save_mode: String, parent_box_id: String, draft_box: Dictionary)
signal tabletop_box_copy_requested(src_box_id: String)
signal tabletop_box_take_to_pocket_requested(box_id: String)
signal tabletop_ensure_starter_requested()
signal tabletop_modal_closed()
signal harbor_tabletop_reopen_requested()
signal harbor_tabletop_invite_response_requested(table_id: String, accept: bool, role: String)
signal woodcraft_sketch_save_requested(entry: Dictionary)
signal woodcraft_sketch_delete_requested(sketch_id: String)
signal stop_checkin_requested()
signal stop_deposit_requested(amount: int)
signal stop_withdraw_requested(amount: int)
signal stop_pay_loan_requested(amount: int)
signal stop_pay_relocation_requested(use_miles: bool)
signal stop_redeem_miles_requested(offer_id: String)
signal home_upgrade_requested()
signal home_storage_upgrade_requested()
signal home_deposit_requested(pocket_slot: int)
signal home_withdraw_requested(storage_idx: int)
signal home_fridge_deposit_requested(pocket_slot: int)
signal home_fridge_withdraw_requested(fridge_idx: int)
signal home_roof_color_requested(roof_color: String)
signal enter_interior_decor_requested()
signal exit_interior_requested()
signal interior_op_requested(op: Dictionary)
signal interior_room_switch_requested(room_id: String)
signal room_draft_apply_requested(draft_id: String, draft: Dictionary)
signal room_draft_discard_requested(draft_id: String)
signal mailbox_mark_read_requested(mail_id: String)
signal mailbox_claim_requested(mail_id: String)
signal camera_photo_saved(photo_path: String)
signal camera_polaroid_captured(photo_info: Dictionary)
signal photo_frame_requested(frame_item: Dictionary)
signal capture_bubbles_suppressed(suppressed: bool)
signal town_hall_save_tune_requested(notes: Array)
signal town_hall_save_flag_requested(pixels: PackedInt32Array)
signal town_hall_ordinance_requested(ord_id: String)
signal town_hall_buy_plot_requested()
signal reaction_triggered(reaction_id: String)
signal villager_gift_requested(vid: String, pocket_slot: int, auto_wrap: bool)
signal gift_picker_opened(vid: String)
signal gift_picker_closed(vid: String)
signal villager_recruit_requested(vid: String)
signal airport_depart_tour_requested()
signal airport_depart_route_requested(route: Dictionary)
signal airport_depart_harbor_requested()
signal airport_redeem_ticket_requested()
signal event_start_derby_requested(kind: String)
signal event_redeem_swag_requested(kind: String)
signal event_empty_box_requested(kind: String, mode: String)
signal event_draw_raffle_requested()
signal event_set_firework_queue_requested(slots: Array)
signal event_trade_pumpkin_requested(target_id: String, give_item_id: String)
signal event_submit_harvest_requested(course_id: String)
signal event_barter_feast_requested(villager_id: String)
signal event_claim_winter_sack_requested()
signal event_deliver_winter_gift_requested(villager_id: String)
signal event_claim_dec25_stocking_requested()
signal event_claim_nye_pack_requested()
signal event_buy_nye_hat_requested()
signal event_claim_nye_toast_requested()
signal event_claim_spring_envelope_requested()
signal event_greet_spring_villager_requested(villager_id: String)
signal event_draw_spring_fair_requested()
signal airport_return_home_requested()
signal wardrobe_apply_requested(equipped: Dictionary, equipped_variant: Dictionary, worn_design: Dictionary)
signal wardrobe_lock_toggled(scope: String, slot: String)
signal boutique_checkout_requested(cart: Array, equipped: Dictionary, equipped_variant: Dictionary, wear_now: bool)
signal design_saved(design_id: String, kind: String, design_name: String, pixels: PackedInt32Array)
signal design_wear_requested(design_id: String)
signal design_clear_wear_requested(slot_id: String)
signal design_ground_requested(design_id: String)
signal design_flag_requested(design_id: String)
signal build_command(command: String)
signal terraform_mode_selected(mode_id: String)
signal terraform_path_selected(path_kind: int, design_slot: int)
signal terraform_apply_requested()
signal terraform_exit_requested()
signal terraform_permit_locked(label: String)
signal studio_open_requested(from_source: String)
signal studio_applied(recipe: Dictionary, display_name: String)
signal camera_lighting_preview_requested(preset_idx: int)
signal camera_pose_requested()
signal mailbox_claim_all_requested()
signal outdoor_place_requested(slot_idx: int, cell: Vector2i, rot_deg: int)
signal outdoor_move_requested(pid: String, cell: Vector2i, rot_deg: int)
signal outdoor_stow_requested(pid: String)
signal decor_session_closed()
signal room_ceiling_light_toggle_requested()
signal settings_quality_changed(mode_id: String)
signal settings_audio_changed(ambience_level: String, sfx_level: String)
signal free_wardrobe_toggled(enabled: bool)
signal quick_wardrobe_requested()
signal gateway_token_issued(resident_id: String)
signal gateway_token_revoked(resident_id: String)
signal companion_chat_requested()
signal companion_settings_requested()
signal companion_desktop_pet_requested()
signal save_open_requested()
signal save_enter_slot_requested(slot_id: String)
signal save_create_new_slot_requested()
signal save_manual_save_requested()
signal save_return_to_startup_requested()
signal save_slot_recovered(source_slot: String, restored_slot: String)
signal save_preview_biome_changed(is_lake: bool, hemisphere: String)
signal save_preview_slot_changed(slot_info: Dictionary)
signal title_quit_requested()
signal onboarding_return_to_saves_requested()

var hud: IsleHudScript
var world_bubble_overlay: IsleWorldBubbleOverlayScript
var _pentatonic_bar: Control = null
var pentatonic_bar: Control:
	get: return _ensure_pentatonic_bar()
var _harbor_overlay: Control = null
var harbor_overlay: Control:
	get: return _ensure_harbor_overlay()
var context_menu: IsleContextMenuScript
var dialogue: IsleDialogueBoxScript
var _desktop_confirm_overlay: Control = null
var desktop_confirm_overlay: Control:
	get: return _ensure_desktop_confirm_overlay()
var _maibot_confirm_companion: Variant = null
var room_wipe_rect: ColorRect
var _room_wipe_mat: ShaderMaterial = null
var _room_wipe_tw: Tween = null
var _room_wipe_active: bool = false
var _room_wipe_swapped: bool = false
var _room_wipe_iris_radius: float = 1.2
var _room_wipe_iris_mode: float = 0.0
var _pending_room_swap_cb: Callable = Callable()

var _modals: Dictionary = {}
var _ctx: Dictionary = {}

var cabin_shelf_tray:
	get: return _ensure_modal("cabin_shelf_tray")
var cabin_ledger_modal:
	get: return _ensure_modal("cabin_ledger_modal")
var decor_ui:
	get: return _ensure_modal("decor_ui")
var pocket_modal:
	get: return _ensure_modal("pocket_modal")
var nook_phone:
	get: return _ensure_modal("nook_phone")
var miles_modal:
	get: return _ensure_modal("miles_modal")
var map_modal:
	get: return _ensure_modal("map_modal")
var passport_modal:
	get: return _ensure_modal("passport_modal")
var onboarding_ui:
	get: return _ensure_modal("onboarding_ui")
var tool_ring_ui:
	get: return _ensure_modal("tool_ring_ui")
var diy_modal:
	get: return _ensure_modal("diy_modal")
var woodcraft_studio_modal:
	get: return _ensure_modal("woodcraft_studio_modal")
var critterpedia_modal:
	get: return _ensure_modal("critterpedia_modal")
var nook_stop_modal:
	get: return _ensure_modal("nook_stop_modal")
var home_modal:
	get: return _ensure_modal("home_modal")
var renovation_modal:
	get: return _ensure_modal("renovation_modal")
var mailbox_modal:
	get: return _ensure_modal("mailbox_modal")
var camera_mode:
	get: return _ensure_modal("camera_mode")
var town_hall_modal:
	get: return _ensure_modal("town_hall_modal")
var reactions_ui:
	get: return _ensure_modal("reactions_ui")
var villager_modal:
	get: return _ensure_modal("villager_modal")
var gift_picker_modal:
	get: return _ensure_modal("gift_picker_modal")
var airport_modal:
	get: return _ensure_modal("airport_modal")
var tailor_modal:
	get: return _ensure_modal("tailor_modal")
var design_modal:
	get: return _ensure_modal("design_modal")
var terraforming_bar:
	get: return _ensure_modal("terraforming_bar")
var event_modal:
	get: return _ensure_modal("event_modal")
var outdoor_decor_ui:
	get: return _ensure_modal("outdoor_decor_ui")
var photo_album_modal:
	get: return _ensure_modal("photo_album_modal")
var settings_modal:
	get: return _ensure_modal("settings_modal")
var save_manager_modal:
	get: return _ensure_modal("save_manager_modal")
var profile_editor:
	get: return _ensure_modal("profile_editor")
var daily_book:
	get: return _ensure_modal("daily_book")
var companion_chat_modal:
	get: return _ensure_modal("companion_chat_modal")
var _character_studio: Control = null
var character_studio: Control:
	get:
		return _ensure_character_studio()
var _tabletop_modal: Control = null
var tabletop_modal: Control:
	get:
		return _ensure_tabletop_modal()
var _title_screen: Control = null
var title_screen: Control:
	get:
		return _ensure_title_screen()

var ui_sub_viewport: SubViewport = null
var _rs_ui_vp_is_always: bool = true
var _last_ui_hovered_ctrl: Control = null
var ui_blit_rect: TextureRect = null
var ui_pixel_scale: float = 1.0
var _ui_origin := Vector2.ZERO
var _touch_size := 1
const TOUCH_PREFS_PATH := "user://touch_ui.cfg"
var root_viewport_size: Vector2 = Vector2(1320.0, 828.0)
var ui_viewport_size: Vector2 = Vector2(1320.0, 828.0)

var _player_cell_getter: Callable = Callable()
var _woodcraft_return_diy_state: Dictionary = {}
var _last_vp_size: Vector2 = Vector2.ZERO
var _forwarding_input: bool = false
var _desktop_pet_suspended: bool = false
var _saved_ui_vp_size: Vector2i = Vector2i(660, 414)
var last_pet_trimmed_modal_count: int = 0
const PET_RESIDENT_MODALS: Array[String] = [
	"onboarding_ui",
	"terraforming_bar",
	"nook_phone",
	"settings_modal",
	"companion_chat_modal",
]
## R2-E: PURE OBSERVATION panels. Opening them (NookPhone is required to reach the Partner
## Panel app!) must NEVER interrupt an already-active reading / sitting / resting / walking.
const OBSERVATION_MODALS: Array[String] = [
	"nook_phone",
	"daily_book",
	"villager_modal",
	"companion_chat_modal",
	"passport_modal",
	"profile_editor",
	"critterpedia_modal",
	"map_modal",
]
var _was_hovering_ui: bool = false
var _hovering_blocking_ui: bool = false
var _vp_mouse_inside: bool = false
var _pan_wheel_accum: float = 0.0
var _last_pan_wheel_ms: int = 0
var _last_pan_step_ms: int = 0
var _last_magnify_ms: int = 0
const PAN_WHEEL_STEP: float = 0.85
const PAN_WHEEL_RESET_MS: int = 280
const PAN_WHEEL_COOLDOWN_MS: int = 85
const PAN_AFTER_MAGNIFY_GUARD_MS: int = 150


static func compute_ui_pixel_scale(root_sz: Vector2) -> int:
	if root_sz.x < 10.0 or root_sz.y < 10.0:
		return 1
	var sx := int(floorf(root_sz.x / 540.0))
	var sy := int(floorf(root_sz.y / 360.0))
	return clampi(mini(sx, sy), 1, 6)


# Scale only the UI. Camera zoom and terrain picking stay in root coordinates.
static func touch_pixel_scale(available: Vector2, root_scale: float, preset: int) -> float:
	var target_height := [384.0, 304.0, 278.0][clampi(preset, 0, 2)] as float
	var physical := available * root_scale
	var desired := physical.y / target_height
	# Prefer whole physical pixels for the bitmap font, especially on 1080p and 1216p.
	if absf(desired - roundf(desired)) < 0.12:
		desired = roundf(desired)
	var limit := minf(physical.x / 480.0, physical.y / 276.0)
	return maxf(1.0, minf(desired, limit) / root_scale)


func _apply_touch_size(preset: int) -> void:
	_touch_size = clampi(preset, 0, 2)
	var prefs := ConfigFile.new()
	prefs.set_value("display", "size", _touch_size)
	if prefs.save(TOUCH_PREFS_PATH) != OK:
		push_warning("无法保存界面大小")
	_sync_viewport_sizes()


func screen_to_ui(screen_pos: Vector2) -> Vector2:
	return (screen_pos - _ui_origin) / ui_pixel_scale


func ui_to_screen(ui_pos: Vector2) -> Vector2:
	return ui_pos * ui_pixel_scale + _ui_origin


func get_ui_viewport() -> Viewport:
	return ui_sub_viewport if ui_sub_viewport != null else get_viewport()


func has_modal_built(key: String) -> bool:
	return _modals.has(key) and is_instance_valid(_modals[key])


func peek_modal(key: String) -> Variant:
	## Non-materializing modal lookup (locked cross-module contract): returns an already-instantiated modal or null.
	return _peek_modal(key)


func _peek_modal(key: String) -> Variant:
	if _modals.has(key) and is_instance_valid(_modals[key]):
		return _modals[key]
	return null


func is_modal_open(key: String) -> bool:
	var m = _peek_modal(key)
	if m == null:
		return false
	if key in ["daily_book", "profile_editor", "onboarding_ui"]:
		return bool(m.visible)
	if key == "terraforming_bar":
		return bool(m.is_active)
	return bool(m.is_open)


func is_onboarding_checkin_open() -> bool:
	var ob = _peek_modal("onboarding_ui")
	return ob != null and bool(ob.visible) and String(ob.mode) == "checkin"


func is_terraforming_bar_hit(screen_pos: Vector2) -> bool:
	var tb = _peek_modal("terraforming_bar")
	return tb != null and bool(tb.hit_test_point(screen_to_ui(screen_pos)))


func handle_terraforming_bar_click(screen_pos: Vector2) -> bool:
	var tb = _peek_modal("terraforming_bar")
	return tb != null and bool(tb.handle_click(screen_to_ui(screen_pos)))


func open_pentatonic_bar(
	instrument_id: String,
	actor_pos: Vector3 = Vector3.INF,
	label: String = "",
	root_hz: float = -1.0,
	sequencer: Node = null
) -> void:
	_ensure_built()
	close_context_menu()
	var pb := _ensure_pentatonic_bar()
	if pb != null:
		pb.call("open_for_instrument", instrument_id, actor_pos, label, root_hz, sequencer)


func close_pentatonic_bar() -> void:
	if _pentatonic_bar != null and is_instance_valid(_pentatonic_bar) and bool(_pentatonic_bar.get("is_active")):
		_pentatonic_bar.call("close_bar")


func is_pentatonic_bar_open() -> bool:
	return _pentatonic_bar != null and is_instance_valid(_pentatonic_bar) and bool(_pentatonic_bar.get("is_active"))


func is_pentatonic_bar_hit(screen_pos: Vector2) -> bool:
	return _pentatonic_bar != null and is_instance_valid(_pentatonic_bar) and bool(_pentatonic_bar.call("hit_test_point", screen_to_ui(screen_pos)))


func has_harbor_overlay() -> bool:
	return _harbor_overlay != null and is_instance_valid(_harbor_overlay)


func is_harbor_chat_focused() -> bool:
	return _harbor_overlay != null and is_instance_valid(_harbor_overlay) and _harbor_overlay.visible and bool(_harbor_overlay.call("is_chat_input_focused"))


func is_harbor_overlay_hit(screen_pos: Vector2) -> bool:
	return _harbor_overlay != null and is_instance_valid(_harbor_overlay) and _harbor_overlay.visible and bool(_harbor_overlay.call("hit_test_point", screen_to_ui(screen_pos)))


func is_resident_rail_hit(screen_pos: Vector2) -> bool:
	return hud != null and hud.visible and hud.has_method("is_resident_rail_hit") and bool(hud.call("is_resident_rail_hit", screen_to_ui(screen_pos)))


func open_remote_peer_passport(peer_info: Dictionary) -> bool:
	if peer_info.is_empty():
		return false
	close_all_modals(true)
	_apply_modal_setup("passport_modal", passport_modal)
	if passport_modal != null and passport_modal.has_method("open_remote_peer_card"):
		passport_modal.home_visit = _ctx.kernel.home_visit if _ctx.get("kernel") != null else null
		passport_modal.call("open_remote_peer_card", peer_info)
		_animate_modal_open_if_idle(passport_modal)
		_sync_hud_modal_flags()
		return true
	# Graceful fallback when W2-A remote passport card method is absent: show gentle summary toast
	var p_nm := String(peer_info.get("name", "旅人"))
	var p_hm := String(peer_info.get("home_name", ""))
	var lbl := ("%s · %s" % [p_hm, p_nm]) if not p_hm.is_empty() else p_nm
	show_toast("旅人名片：%s" % lbl, 2.4)
	return false


func update_remote_peer_passport(peer_info: Dictionary) -> bool:
	## P3-1: Refreshes an already-open remote peer passport card (e.g. after unblock & re-hydration).
	if peer_info.is_empty() or not has_modal_built("passport_modal"):
		return false
	var pm: Variant = passport_modal
	if pm == null or not bool(pm.get("is_open")):
		return false
	if pm.has_method("update_remote_peer_card"):
		pm.call("update_remote_peer_card", peer_info)
		return true
	return false


func set_camera_capture_context(provider: Callable) -> void:
	_ctx["camera_capture_ctx_fn"] = provider
	var cm = _peek_modal("camera_mode")
	if cm != null and cm.has_method("bind_capture_context"):
		cm.call("bind_capture_context", provider)


func get_initial_quality_mode() -> String:
	var sm = _peek_modal("settings_modal")
	if sm != null:
		return String(sm.quality_mode)
	if FileAccess.file_exists("user://audio_settings.json"):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string("user://audio_settings.json"))
		if parsed is Dictionary:
			var qm := String((parsed as Dictionary).get("quality_mode", "quality"))
			if qm in ["quality", "turbo"]:
				return qm
	return "quality"


func set_pocket_allow_lock(allow: bool) -> void:
	_ctx["pocket_allow_lock"] = allow
	var pm = _peek_modal("pocket_modal")
	if pm != null:
		pm.allow_lock = allow


func set_nook_stop_residents(residents_ref: Variant) -> void:
	_ctx["nook_stop_residents"] = residents_ref
	var ns = _peek_modal("nook_stop_modal")
	if ns != null:
		ns.residents = residents_ref


func set_player_actor_ref(actor_ref: Variant) -> void:
	_ctx["actor"] = actor_ref
	if hud != null and actor_ref is Node3D:
		hud.player_actor_ref = actor_ref as Node3D
	var du = _peek_modal("decor_ui")
	if du != null:
		du.player_actor = actor_ref
	var odu = _peek_modal("outdoor_decor_ui")
	if odu != null:
		odu.player_actor = actor_ref
	var pm_a = _peek_modal("passport_modal")
	if pm_a != null and pm_a.has_method("setup_extended"):
		pm_a.call("setup_extended", null, null, null, null, actor_ref, null)
	var cm_a = _peek_modal("camera_mode")
	if cm_a != null and cm_a.has_method("bind_scene_refs"):
		cm_a.call("bind_scene_refs", actor_ref, _ctx.get("world_props"), _ctx.get("stage"))


func set_live_player_portrait(p_tex: Texture2D, base_rec: Dictionary) -> void:
	_ctx["live_portrait_tex"] = p_tex
	_ctx["player_base_recipe"] = base_rec
	if hud != null and hud.has_method("get_resident_rail"):
		var rr_lp: Variant = hud.call("get_resident_rail")
		if rr_lp != null and is_instance_valid(rr_lp) and rr_lp.has_method("invalidate_portraits"):
			rr_lp.call("invalidate_portraits", "clover")
	var pm = _peek_modal("passport_modal")
	if pm != null and pm.has_method("set_live_portrait_texture"):
		pm.call("set_live_portrait_texture", p_tex)
	var mm = _peek_modal("miles_modal")
	if mm != null and mm.has_method("set_live_portrait_texture"):
		mm.call("set_live_portrait_texture", p_tex)
	var np = _peek_modal("nook_phone")
	if np != null and np.has_method("set_live_portrait"):
		np.call("set_live_portrait", p_tex)
	var tm = _peek_modal("tailor_modal")
	if tm != null and tm.has_method("set_player_base_recipe"):
		tm.call("set_player_base_recipe", base_rec)


func set_almanac_context(almanac_d: Dictionary) -> void:
	_ctx["almanac_ctx"] = almanac_d
	var mb = _peek_modal("mailbox_modal")
	if mb != null and mb.has_method("set_almanac_context"):
		mb.call("set_almanac_context", almanac_d)


func set_free_wardrobe_enabled(enabled: bool, persisted_sync: bool = false) -> void:
	_ctx["dev_free_wardrobe"] = enabled
	var sm = _peek_modal("settings_modal")
	if sm != null and sm.has_method("sync_free_wardrobe_state"):
		sm.call("sync_free_wardrobe_state", enabled, persisted_sync)
	var tm = _peek_modal("tailor_modal")
	if tm != null and tm.has_method("set_free_wardrobe_mode"):
		tm.call("set_free_wardrobe_mode", enabled)
	var ob = _peek_modal("onboarding_ui")
	if ob != null and ob.has_method("set_free_wardrobe_enabled"):
		ob.call("set_free_wardrobe_enabled", enabled)


func _on_maibot_desktop_confirm_changed(pending: Dictionary) -> void:
	if _desktop_confirm_overlay != null and is_instance_valid(_desktop_confirm_overlay):
		return
	if pending.is_empty():
		return
	var ov := _ensure_desktop_confirm_overlay()
	if ov != null and ov.has_method("setup"):
		ov.call("setup", _ctx.get("maibot_companion"))


func set_maibot_companion(p_companion: Variant) -> void:
	if _maibot_confirm_companion != null and is_instance_valid(_maibot_confirm_companion):
		if _maibot_confirm_companion.has_signal("desktop_confirm_changed") and _maibot_confirm_companion.desktop_confirm_changed.is_connected(_on_maibot_desktop_confirm_changed):
			_maibot_confirm_companion.desktop_confirm_changed.disconnect(_on_maibot_desktop_confirm_changed)
	_maibot_confirm_companion = p_companion
	_ctx["maibot_companion"] = p_companion
	var np = _peek_modal("nook_phone")
	if np != null:
		np.maibot_companion = p_companion
	var sm = _peek_modal("settings_modal")
	if sm != null and sm.has_method("set_maibot_companion"):
		sm.call("set_maibot_companion", p_companion)
	var cm = _peek_modal("companion_chat_modal")
	if cm != null and cm.has_method("setup"):
		cm.call("setup", p_companion)
	if _desktop_confirm_overlay != null and is_instance_valid(_desktop_confirm_overlay) and _desktop_confirm_overlay.has_method("setup"):
		_desktop_confirm_overlay.call("setup", p_companion)
	elif p_companion != null and is_instance_valid(p_companion):
		if p_companion.has_signal("desktop_confirm_changed") and not p_companion.desktop_confirm_changed.is_connected(_on_maibot_desktop_confirm_changed):
			p_companion.desktop_confirm_changed.connect(_on_maibot_desktop_confirm_changed)
		if p_companion.has_method("get_pending_desktop_confirm"):
			var pending_dc: Dictionary = p_companion.call("get_pending_desktop_confirm") as Dictionary
			if not pending_dc.is_empty():
				var ov := _ensure_desktop_confirm_overlay()
				if ov != null and ov.has_method("setup"):
					ov.call("setup", p_companion)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_MOUSE_EXIT:
		_vp_mouse_inside = false
		if context_menu != null:
			context_menu.clear_hover_hint()
		if ui_sub_viewport != null:
			ui_sub_viewport.notification(Node.NOTIFICATION_VP_MOUSE_EXIT)
		if hud != null and hud.has_method("set_mouse_outside_window"):
			hud.call("set_mouse_outside_window", true)
	elif what == NOTIFICATION_WM_MOUSE_ENTER:
		_vp_mouse_inside = true
		if ui_sub_viewport != null:
			ui_sub_viewport.notification(Node.NOTIFICATION_VP_MOUSE_ENTER)
		if hud != null and hud.has_method("set_mouse_outside_window"):
			hud.call("set_mouse_outside_window", false)


func _process(_delta: float) -> void:
	if _desktop_pet_suspended:
		return
	if get_viewport() != null:
		var vs := get_viewport().get_visible_rect().size
		if vs != _last_vp_size and vs.x >= 10.0 and vs.y >= 10.0:
			_sync_viewport_sizes()
	_sync_ui_sub_viewport_render_budget()


static func _clear_studio_thumb_cache() -> void:
	const THUMBS_PATH := "res://scripts/isle/ui/isle_character_studio_thumbs.gd"
	if ResourceLoader.has_cached(THUMBS_PATH):
		var sc := load(THUMBS_PATH) as Script
		if sc != null and sc.has_method("clear_cache"):
			sc.call("clear_cache")


func trim_startup_and_onboarding_caches() -> int:
	## Losslessly releases closed startup/onboarding UI nodes and 3D character-studio thumbnail
	## textures after entering live island play. Every evicted surface rebuilds transparently on demand.
	var evicted := 0
	if _title_screen != null and is_instance_valid(_title_screen) and not is_title_screen_open():
		if _title_screen.get_parent() != null:
			_title_screen.get_parent().remove_child(_title_screen)
		_title_screen.queue_free()
		_title_screen = null
		evicted += 1
	var sm: Variant = _modals.get("save_manager_modal", null)
	if sm != null and is_instance_valid(sm) and not is_modal_open("save_manager_modal"):
		var sm_closing := String((sm as Node).get_meta("_isle_motion_dir", "")) == "close"
		var web_pending := false
		if ResourceLoader.has_cached("res://scripts/isle/core/isle_save.gd"):
			var save_sc := load("res://scripts/isle/core/isle_save.gd") as Script
			if save_sc != null:
				var ops: Variant = save_sc.get("_static_web_persist_ops")
				if ops is Dictionary and not (ops as Dictionary).is_empty():
					web_pending = true
		if not sm_closing and not web_pending:
			_modals.erase("save_manager_modal")
			if sm is Node:
				var smn := sm as Node
				if smn.get_parent() != null:
					smn.get_parent().remove_child(smn)
				smn.queue_free()
			evicted += 1
	if _character_studio != null and is_instance_valid(_character_studio) and not _character_studio.visible:
		if _character_studio.get_parent() != null:
			_character_studio.get_parent().remove_child(_character_studio)
		_character_studio.queue_free()
		_character_studio = null
		evicted += 1
	if _character_studio == null or not is_instance_valid(_character_studio) or not _character_studio.visible:
		_clear_studio_thumb_cache()
	if _pentatonic_bar != null and is_instance_valid(_pentatonic_bar) and not bool(_pentatonic_bar.get("is_active")):
		if _pentatonic_bar.get_parent() != null:
			_pentatonic_bar.get_parent().remove_child(_pentatonic_bar)
		_pentatonic_bar.queue_free()
		_pentatonic_bar = null
		evicted += 1
	return evicted


func trim_closed_modals_for_pet_mode() -> int:
	## Releases closed heavy lazy-loaded modals (3D fitting stages, photo album, woodcraft studio,
	## renovation preview, passport portrait, character studio, catalogs) while preserving lightweight
	## stateful core controllers. Every evicted modal rebuilds transparently via _ensure_modal() on demand.
	var evicted := 0
	var keys := _modals.keys()
	for k_v in keys:
		var k := String(k_v)
		if k in PET_RESIDENT_MODALS or is_modal_open(k):
			continue
		var m: Variant = _modals.get(k, null)
		_modals.erase(k)
		if m != null and is_instance_valid(m):
			if m is Node:
				var mn := m as Node
				if mn.get_parent() != null:
					mn.get_parent().remove_child(mn)
				mn.queue_free()
			evicted += 1
	if _character_studio != null and is_instance_valid(_character_studio) and not _character_studio.visible:
		if _character_studio.get_parent() != null:
			_character_studio.get_parent().remove_child(_character_studio)
		_character_studio.queue_free()
		_character_studio = null
		evicted += 1
	if _character_studio == null or not is_instance_valid(_character_studio) or not _character_studio.visible:
		_clear_studio_thumb_cache()
	if _title_screen != null and is_instance_valid(_title_screen) and not is_title_screen_open():
		if _title_screen.get_parent() != null:
			_title_screen.get_parent().remove_child(_title_screen)
		_title_screen.queue_free()
		_title_screen = null
		evicted += 1
	# Tabletop modal UI node is purely presentational: evicting it NEVER leaves or closes the active match!
	if _tabletop_modal != null and is_instance_valid(_tabletop_modal):
		var tb_ref: Variant = _ctx.get("tabletop_bridge", null)
		if tb_ref != null and tb_ref.has_method("set_ui_open"):
			tb_ref.call("set_ui_open", false)
		if _tabletop_modal.get_parent() != null:
			_tabletop_modal.get_parent().remove_child(_tabletop_modal)
		_tabletop_modal.queue_free()
		_tabletop_modal = null
		evicted += 1
	last_pet_trimmed_modal_count = evicted
	return evicted


func evict_non_resident_modals_for_desktop_pet() -> int:
	## Desktop pet eviction entry point: detaches non-resident UI nodes (including `_tabletop_modal`)
	## and notifies `tabletop_bridge.set_desktop_pet_collapsed(true)` WITHOUT leaving any active match.
	var tb_ref: Variant = _ctx.get("tabletop_bridge", null)
	if tb_ref != null and tb_ref.has_method("set_desktop_pet_collapsed"):
		tb_ref.call("set_desktop_pet_collapsed", true)
	return trim_closed_modals_for_pet_mode()


func set_desktop_pet_suspended(suspended: bool) -> void:
	if _desktop_pet_suspended == suspended:
		return
	_desktop_pet_suspended = suspended
	visible = not suspended
	set_process(not suspended)
	var tb_ref: Variant = _ctx.get("tabletop_bridge", null)
	if tb_ref != null and tb_ref.has_method("set_desktop_pet_collapsed"):
		tb_ref.call("set_desktop_pet_collapsed", suspended)
	if hud != null and is_instance_valid(hud):
		hud.set_process((not suspended) and hud.visible)
		var rr_pet: Variant = hud.call("get_resident_rail") if hud.has_method("get_resident_rail") else null
		if rr_pet != null and is_instance_valid(rr_pet):
			if suspended and rr_pet.has_method("close_popover"):
				rr_pet.call("close_popover")
			rr_pet.set_process((not suspended) and hud.visible)
	if world_bubble_overlay != null and is_instance_valid(world_bubble_overlay):
		world_bubble_overlay.set_process(not suspended)
	if ui_sub_viewport != null and is_instance_valid(ui_sub_viewport):
		ui_sub_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED if suspended else SubViewport.UPDATE_ALWAYS
		_rs_ui_vp_is_always = not suspended
		if suspended:
			if ui_sub_viewport.size.x >= 16 and ui_sub_viewport.size.y >= 16:
				_saved_ui_vp_size = ui_sub_viewport.size
			ui_sub_viewport.size = Vector2i(2, 2)
		elif _saved_ui_vp_size.x >= 16 and _saved_ui_vp_size.y >= 16:
			ui_sub_viewport.size = _saved_ui_vp_size
	if suspended:
		_was_hovering_ui = false
		_hovering_blocking_ui = false
		if context_menu != null:
			context_menu.clear_hover_hint()
		if _harbor_overlay != null and is_instance_valid(_harbor_overlay):
			_harbor_overlay.call("set_suppressed_by_ui", true)
		evict_non_resident_modals_for_desktop_pet()
	else:
		_last_vp_size = Vector2.ZERO
		_sync_viewport_sizes()
		_sync_hud_modal_flags()


func _apply_ctrl_rect(c: Variant, vis_sz: Vector2) -> void:
	if c != null and c is Control:
		var ctrl := c as Control
		ctrl.set_anchors_preset(Control.PRESET_TOP_LEFT)
		ctrl.position = Vector2.ZERO
		ctrl.size = vis_sz
		ctrl.queue_redraw()


func _draw_safe_margins() -> void:
	# Extend only the transparent/backdrop corner, never a button or its hit target.
	var span := ui_blit_rect.size
	var corner := Rect2(0, 0, 1, 1)
	var tex := ui_blit_rect.texture
	if _ui_origin.x > 0:
		var strip := Vector2(_ui_origin.x, span.y)
		ui_blit_rect.draw_texture_rect_region(tex, Rect2(Vector2(-strip.x, 0), strip), corner)
		ui_blit_rect.draw_texture_rect_region(tex, Rect2(Vector2(span.x, 0), strip), corner)
	if _ui_origin.y > 0:
		var band := Vector2(root_viewport_size.x, _ui_origin.y)
		ui_blit_rect.draw_texture_rect_region(tex, Rect2(-_ui_origin, band), corner)
		ui_blit_rect.draw_texture_rect_region(tex, Rect2(Vector2(-_ui_origin.x, span.y), band), corner)


func _sync_viewport_sizes() -> void:
	if _desktop_pet_suspended or get_viewport() == null:
		return
	var root_sz := get_viewport().get_visible_rect().size
	if root_sz.x < 10.0 or root_sz.y < 10.0:
		return
	_last_vp_size = root_sz
	root_viewport_size = root_sz
	var available := root_sz
	_ui_origin = Vector2.ZERO
	if OS.has_feature("android"):
		var root_scale := get_window().content_scale_factor
		var safe := Rect2(DisplayServer.get_display_safe_area())
		var window := Rect2(Vector2.ZERO, Vector2(get_window().size))
		# Keep the world full bleed. Mirror the inset so modal centers don't shift.
		if window.encloses(safe) and safe.has_area():
			var inset := safe.position.max(window.end - safe.end)
			if inset.x < window.size.x * 0.12 and inset.y < window.size.y * 0.12:
				_ui_origin = inset / root_scale
				available -= _ui_origin * 2.0
		ui_pixel_scale = touch_pixel_scale(available, root_scale, _touch_size)
	else:
		ui_pixel_scale = float(compute_ui_pixel_scale(root_sz))
	var vp_w := maxi(1, ceili(available.x / ui_pixel_scale))
	var vp_h := maxi(1, ceili(available.y / ui_pixel_scale))
	var vis_sz := Vector2(float(vp_w), float(vp_h))
	ui_viewport_size = vis_sz
	if ui_sub_viewport != null:
		var next_vp_sz := Vector2i(vp_w, vp_h)
		if ui_sub_viewport.size != next_vp_sz:
			ui_sub_viewport.size = next_vp_sz
			mark_ui_viewport_dirty()
	if ui_blit_rect != null:
		ui_blit_rect.position = _ui_origin
		ui_blit_rect.size = vis_sz * ui_pixel_scale
		if OS.has_feature("android"):
			ui_blit_rect.queue_redraw()
	for c in [world_bubble_overlay, hud, _title_screen, _pentatonic_bar, _harbor_overlay, context_menu, dialogue, _desktop_confirm_overlay, room_wipe_rect]:
		_apply_ctrl_rect(c, vis_sz)
	_sync_room_wipe_aspect()
	for k in _modals.keys():
		_apply_ctrl_rect(_modals[k], vis_sz)
	if _character_studio != null and _character_studio.has_method("adapt_to_viewport"):
		_character_studio.call("adapt_to_viewport", vis_sz)
	if _tabletop_modal != null and is_instance_valid(_tabletop_modal):
		if _tabletop_modal.has_method("adapt_to_viewport"):
			_tabletop_modal.call("adapt_to_viewport", vis_sz)
		else:
			_apply_ctrl_rect(_tabletop_modal, vis_sz)
	if hud != null:
		if hud.has_method("set_host_window_size"):
			hud.call("set_host_window_size", root_sz, ui_pixel_scale)
		hud._layout_controls()


func _input(event: InputEvent) -> void:
	if _desktop_pet_suspended or _forwarding_input or ui_sub_viewport == null or event == null:
		return
	if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT and event.pressed and not is_input_blocked() and has_modal_built("camera_mode") and camera_mode.preview_bird(screen_to_ui(event.position)):
		get_viewport().set_input_as_handled()
		return
	var ev_local: InputEvent = event
	if event is InputEventMouse or event is InputEventScreenTouch or event is InputEventScreenDrag or event is InputEventGesture:
		if not _vp_mouse_inside:
			_vp_mouse_inside = true
			ui_sub_viewport.notification(Node.NOTIFICATION_VP_MOUSE_ENTER)
		var inv_s := 1.0 / ui_pixel_scale
		ev_local = event.xformed_by(Transform2D(0.0, Vector2(inv_s, inv_s), 0.0, -_ui_origin * inv_s))
	if event is InputEventMagnifyGesture:
		_last_magnify_ms = Time.get_ticks_msec()
		_pan_wheel_accum = 0.0
	_forwarding_input = true
	ui_sub_viewport.push_input(ev_local, true)
	_forwarding_input = false
	if not (event is InputEventMouseMotion):
		mark_ui_viewport_dirty()
	var handled := ui_sub_viewport.is_input_handled()
	if event is InputEventPanGesture:
		if handled:
			_pan_wheel_accum = 0.0
		elif is_input_blocked():
			handled = true
			_handle_ui_pan_gesture_fallback(ev_local as InputEventPanGesture)
		else:
			_pan_wheel_accum = 0.0
	if event is InputEventMouseMotion:
		if _last_ui_hovered_ctrl != null and not is_instance_valid(_last_ui_hovered_ctrl):
			_last_ui_hovered_ctrl = null
		var hov := ui_sub_viewport.gui_get_hovered_control()
		if hov != _last_ui_hovered_ctrl or hov != null:
			_last_ui_hovered_ctrl = hov
			mark_ui_viewport_dirty()
		if hov != null:
			_was_hovering_ui = true
			_hovering_blocking_ui = (hov.mouse_filter == Control.MOUSE_FILTER_STOP)
			var cshape := hov.get_cursor_shape(hov.get_local_mouse_position())
			if context_menu != null and context_menu.has_method("_apply_cursor_shape"):
				context_menu._apply_cursor_shape(cshape as DisplayServer.CursorShape)
			else:
				DisplayServer.cursor_set_shape(cshape as DisplayServer.CursorShape)
			if context_menu != null and not is_input_blocked() and _hovering_blocking_ui:
				context_menu.clear_hover_hint()
		elif _was_hovering_ui:
			_was_hovering_ui = false
			_hovering_blocking_ui = false
			if context_menu == null or (not context_menu.is_open and String(context_menu.get("_hover_text")).is_empty()):
				if context_menu != null and context_menu.has_method("_apply_cursor_shape"):
					context_menu._apply_cursor_shape(DisplayServer.CURSOR_ARROW)
				else:
					DisplayServer.cursor_set_shape(DisplayServer.CURSOR_ARROW)
	if handled and get_viewport() != null:
		get_viewport().set_input_as_handled()


func _handle_ui_pan_gesture_fallback(pg_local: InputEventPanGesture) -> void:
	if pg_local == null or ui_sub_viewport == null:
		return
	var now_ms := Time.get_ticks_msec()
	if _last_magnify_ms > 0 and now_ms - _last_magnify_ms < PAN_AFTER_MAGNIFY_GUARD_MS:
		_pan_wheel_accum = 0.0
		return
	var dy := pg_local.delta.y
	if absf(dy) <= 0.0005 or absf(dy) < absf(pg_local.delta.x) * 0.35:
		return
	if _last_pan_wheel_ms > 0 and now_ms - _last_pan_wheel_ms > PAN_WHEEL_RESET_MS:
		_pan_wheel_accum = 0.0
	elif (_pan_wheel_accum > 0.0 and dy < 0.0) or (_pan_wheel_accum < 0.0 and dy > 0.0):
		_pan_wheel_accum = 0.0
	_last_pan_wheel_ms = now_ms
	_pan_wheel_accum += dy
	if absf(_pan_wheel_accum) < PAN_WHEEL_STEP:
		return
	if _last_pan_step_ms > 0 and now_ms - _last_pan_step_ms < PAN_WHEEL_COOLDOWN_MS:
		_pan_wheel_accum = clampf(_pan_wheel_accum, -PAN_WHEEL_STEP * 0.55, PAN_WHEEL_STEP * 0.55)
		return
	var step_dir := 1 if _pan_wheel_accum > 0.0 else -1
	_pan_wheel_accum = clampf(_pan_wheel_accum - float(step_dir) * PAN_WHEEL_STEP, -PAN_WHEEL_STEP * 0.45, PAN_WHEEL_STEP * 0.45)
	_last_pan_step_ms = now_ms
	var wb := InputEventMouseButton.new()
	wb.button_index = MOUSE_BUTTON_WHEEL_DOWN if step_dir > 0 else MOUSE_BUTTON_WHEEL_UP
	wb.pressed = true
	wb.factor = 1.0
	wb.position = pg_local.position
	wb.global_position = pg_local.position
	wb.shift_pressed = pg_local.shift_pressed
	wb.ctrl_pressed = pg_local.ctrl_pressed
	wb.alt_pressed = pg_local.alt_pressed
	wb.meta_pressed = pg_local.meta_pressed
	_forwarding_input = true
	ui_sub_viewport.push_input(wb, true)
	_forwarding_input = false


func _ready() -> void:
	_ensure_built()
	IsleSave.register_web_persist_observer(get_instance_id())


func _exit_tree() -> void:
	IsleSave.unregister_web_persist_observer(get_instance_id())
	var game_host := _resolve_game_host()
	if game_host != null:
		game_host.call("set_modal_3d_paused", false)


func _on_background_web_persist_confirmed(p_root_dir: String, _slot_id: String) -> void:
	var st_ref: Variant = get_startup_save_store()
	if st_ref == null and _ctx.get("kernel") != null and is_instance_valid(_ctx.get("kernel")):
		st_ref = (_ctx.get("kernel") as Object).get("save_store")
	if st_ref == null:
		return
	var norm_in := ProjectSettings.globalize_path(p_root_dir).trim_suffix("/")
	var norm_cur := ProjectSettings.globalize_path(String(st_ref.get("root_dir"))).trim_suffix("/")
	if norm_in != norm_cur:
		return
	var fresh_slots: Array[Dictionary] = st_ref.call("list_fixed_slots")
	var sm_open := is_modal_open("save_manager_modal")
	if has_modal_built("save_manager_modal"):
		var sm = _peek_modal("save_manager_modal")
		if sm != null and sm.has_method("apply_external_fresh_slots"):
			sm.call("apply_external_fresh_slots", fresh_slots)
	if is_title_screen_open():
		var prev_focus := String(_title_screen.get("focused_slot_id"))
		_title_screen.call("sync_slots", fresh_slots, prev_focus)
		var next_focus := String(_title_screen.get("focused_slot_id"))
		if not sm_open and next_focus != prev_focus:
			var pref_s: Variant = _title_screen.call("get_preferred_slot")
			var pref_d: Dictionary = (pref_s as Dictionary).duplicate(true) if (pref_s is Dictionary and bool((pref_s as Dictionary).get("exists", false)) and String((pref_s as Dictionary).get("status", "corrupt")) != "corrupt") else {}
			save_preview_slot_changed.emit(pref_d)


func _bind_idle_process_gate(ci_m: CanvasItem, wake_on_show: bool = false) -> void:
	if ci_m == null:
		return
	ci_m.visibility_changed.connect(func() -> void:
		if not is_instance_valid(ci_m):
			return
		if not ci_m.visible:
			ci_m.set_process(false)
		elif wake_on_show and not _desktop_pet_suspended:
			ci_m.set_process(true)
		_sync_modal_3d_pause_state()
	)
	if not ci_m.visible:
		ci_m.set_process(false)
	elif wake_on_show and not _desktop_pet_suspended:
		ci_m.set_process(true)


func _ensure_built() -> void:
	if hud != null:
		return
	layer = 20
	if OS.has_feature("android"):
		var prefs := ConfigFile.new()
		if prefs.load(TOUCH_PREFS_PATH) == OK:
			_touch_size = clampi(int(prefs.get_value("display", "size", 1)), 0, 2)

	ui_sub_viewport = SubViewport.new()
	ui_sub_viewport.name = "IsleUiPixelViewport"
	ui_sub_viewport.transparent_bg = true
	ui_sub_viewport.handle_input_locally = true
	ui_sub_viewport.gui_embed_subwindows = true
	ui_sub_viewport.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	ui_sub_viewport.msaa_2d = Viewport.MSAA_DISABLED
	ui_sub_viewport.snap_2d_transforms_to_pixel = true
	ui_sub_viewport.snap_2d_vertices_to_pixel = true
	ui_sub_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	ui_sub_viewport.size = Vector2i(660, 414)
	add_child(ui_sub_viewport)
	ui_sub_viewport.notification(Node.NOTIFICATION_VP_MOUSE_ENTER)
	_vp_mouse_inside = true

	ui_blit_rect = TextureRect.new()
	ui_blit_rect.name = "IsleUiPixelBlit"
	ui_blit_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_blit_rect.texture = ui_sub_viewport.get_texture()
	ui_blit_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	ui_blit_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ui_blit_rect.stretch_mode = TextureRect.STRETCH_SCALE
	ui_blit_rect.position = Vector2.ZERO
	ui_blit_rect.size = Vector2(1320.0, 828.0)
	if OS.has_feature("android"):
		ui_blit_rect.draw.connect(_draw_safe_margins)
	add_child(ui_blit_rect)

	world_bubble_overlay = IsleWorldBubbleOverlayScript.new()
	world_bubble_overlay.name = "IsleWorldBubbleOverlay"
	ui_sub_viewport.add_child(world_bubble_overlay)

	hud = IsleHudScript.new()
	hud.name = "IsleHud"
	ui_sub_viewport.add_child(hud)
	_bind_idle_process_gate(hud, true)

	context_menu = IsleContextMenuScript.new()
	context_menu.name = "IsleContextMenu"
	context_menu.dining_action_selected.connect(func(aid: String, payload: Dictionary) -> void: context_dining_action_selected.emit(aid, payload))
	context_menu.music_action_selected.connect(func(aid: String, payload: Dictionary) -> void: context_music_action_selected.emit(aid, payload))
	context_menu.custom_midi_pick_requested.connect(func(payload: Dictionary) -> void: context_custom_midi_pick_requested.emit(payload))
	context_menu.habitat_action_selected.connect(func(aid: String, payload: Dictionary) -> void: context_habitat_action_selected.emit(aid, payload))
	context_menu.exhibition_action_selected.connect(func(aid: String, payload: Dictionary) -> void: context_exhibition_action_selected.emit(aid, payload))
	context_menu.action_selected.connect(func(act: Dictionary) -> void:
		var grp := String(act.get("pill_group", ""))
		if grp in ["g1_dining", "g1_show_and_tell", "g3_gyroid", "g3_jukebox", "g3_instrument", "g5_habitat", "g10_exhibition"]:
			return
		world_context_action_selected.emit(act)
	)
	ui_sub_viewport.add_child(context_menu)

	dialogue = IsleDialogueBoxScript.new()
	dialogue.name = "IsleDialogueBox"
	dialogue.dialogue_finished.connect(func(_c: String) -> void: _sync_hud_modal_flags())
	ui_sub_viewport.add_child(dialogue)
	_bind_idle_process_gate(dialogue)

	room_wipe_rect = ColorRect.new()
	room_wipe_rect.name = "WarmInkRoomWipe"
	room_wipe_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	room_wipe_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	room_wipe_rect.color = Color(0.18, 0.14, 0.12, 0.0)
	room_wipe_rect.visible = false
	var wipe_sh := Shader.new()
	wipe_sh.code = ROOM_WIPE_IRIS_SHADER_CODE
	_room_wipe_mat = ShaderMaterial.new()
	_room_wipe_mat.shader = wipe_sh
	_room_wipe_mat.set_shader_parameter("iris_radius", 1.2)
	_room_wipe_mat.set_shader_parameter("iris_mode", 0.0)
	_room_wipe_mat.set_shader_parameter("aspect", 1.6)
	_room_wipe_mat.set_shader_parameter("pixel_steps", 90.0)
	room_wipe_rect.material = _room_wipe_mat
	ui_sub_viewport.add_child(room_wipe_rect)
	_bind_idle_process_gate(room_wipe_rect)
	_reorder_ui_layers()

	_sync_viewport_sizes()
	if get_viewport() != null:
		get_viewport().size_changed.connect(_sync_viewport_sizes)

	hud.phone_pressed.connect(func() -> void: toggle_phone())
	hud.pockets_pressed.connect(func() -> void: toggle_pockets())
	hud.tools_pressed.connect(func() -> void: toggle_tool_ring())
	hud.map_pressed.connect(func() -> void: open_map())
	hud.context_action_pressed.connect(func() -> void: interact_requested.emit())
	hud.nearby_entry_pressed.connect(func(idx: int, anchor_ui: Vector2) -> void: nearby_entry_selected.emit(idx, ui_to_screen(anchor_ui)))
	hud.decor_mode_pressed.connect(func() -> void: open_decor_mode())
	hud.home_storage_pressed.connect(func() -> void: open_home("storage"))
	hud.room_light_toggle_pressed.connect(func() -> void: room_ceiling_light_toggle_requested.emit())
	hud.exit_interior_pressed.connect(func() -> void: exit_interior_requested.emit())
	hud.recenter_camera_pressed.connect(func() -> void: recenter_camera_requested.emit())
	hud.overhead_view_pressed.connect(func() -> void: overhead_view_requested.emit())
	hud.roof_cutaway_pressed.connect(func() -> void: roof_cutaway_requested.emit())
	hud.offscreen_indicator_pressed.connect(func() -> void: offscreen_indicator_requested.emit())
	hud.settings_pressed.connect(func() -> void: open_settings())
	hud.saves_pressed.connect(func() -> void: save_open_requested.emit())
	_install_ui_sub_viewport_dirty_hooks()


func _reorder_ui_layers() -> void:
	## Deterministic Z-order inside ui_sub_viewport so lazy modals never occlude dialogue or context_menu:
	## world_bubble_overlay < hud < terraforming_bar < modals < character_studio < dialogue < context_menu < room_wipe_rect
	if ui_sub_viewport == null:
		return
	var ordered: Array[Node] = []
	if world_bubble_overlay != null and world_bubble_overlay.get_parent() == ui_sub_viewport:
		ordered.append(world_bubble_overlay)
	if hud != null and hud.get_parent() == ui_sub_viewport:
		ordered.append(hud)
	if _title_screen != null and is_instance_valid(_title_screen) and _title_screen.get_parent() == ui_sub_viewport:
		ordered.append(_title_screen)
	var tb = _peek_modal("terraforming_bar")
	if tb != null and tb.get_parent() == ui_sub_viewport:
		ordered.append(tb)
	if _pentatonic_bar != null and is_instance_valid(_pentatonic_bar) and _pentatonic_bar.get_parent() == ui_sub_viewport:
		ordered.append(_pentatonic_bar)
	if _harbor_overlay != null and is_instance_valid(_harbor_overlay) and _harbor_overlay.get_parent() == ui_sub_viewport:
		ordered.append(_harbor_overlay)
	for k in _modals.keys():
		if k == "terraforming_bar":
			continue
		var m = _modals[k]
		if is_instance_valid(m) and m.get_parent() == ui_sub_viewport:
			ordered.append(m)
	if _character_studio != null and is_instance_valid(_character_studio) and _character_studio.get_parent() == ui_sub_viewport:
		ordered.append(_character_studio)
	if _tabletop_modal != null and is_instance_valid(_tabletop_modal) and _tabletop_modal.get_parent() == ui_sub_viewport:
		ordered.append(_tabletop_modal)
	if dialogue != null and dialogue.get_parent() == ui_sub_viewport:
		ordered.append(dialogue)
	if context_menu != null and context_menu.get_parent() == ui_sub_viewport:
		ordered.append(context_menu)
	if _desktop_confirm_overlay != null and is_instance_valid(_desktop_confirm_overlay) and _desktop_confirm_overlay.get_parent() == ui_sub_viewport:
		ordered.append(_desktop_confirm_overlay)
	if room_wipe_rect != null and room_wipe_rect.get_parent() == ui_sub_viewport:
		ordered.append(room_wipe_rect)
	for idx in range(ordered.size()):
		if ordered[idx].get_index() != idx:
			ui_sub_viewport.move_child(ordered[idx], idx)


func _ensure_pentatonic_bar() -> Control:
	_ensure_built()
	if _pentatonic_bar != null and is_instance_valid(_pentatonic_bar):
		return _pentatonic_bar
	var sc := load("res://scripts/isle/ui/isle_pentatonic_bar.gd") as Script
	if sc == null:
		return null
	_pentatonic_bar = sc.new() as Control
	_pentatonic_bar.name = "IslePentatonicBar"
	_pentatonic_bar.connect("note_played", func(hz: float, actor_pos: Vector3) -> void: pentatonic_note_played.emit(hz, actor_pos))
	_pentatonic_bar.connect("closed", func() -> void: pentatonic_bar_closed.emit())
	if ui_sub_viewport != null:
		ui_sub_viewport.add_child(_pentatonic_bar)
		_reorder_ui_layers()
	_apply_ctrl_rect(_pentatonic_bar, ui_viewport_size)
	return _pentatonic_bar


func _ensure_harbor_overlay() -> Control:
	_ensure_built()
	if _harbor_overlay != null and is_instance_valid(_harbor_overlay):
		return _harbor_overlay
	var sc := load("res://scripts/isle/ui/isle_harbor_overlay.gd") as Script
	if sc == null:
		return null
	_harbor_overlay = sc.new() as Control
	_harbor_overlay.name = "IsleHarborOverlay"
	_harbor_overlay.set("hud_ref", hud)
	_harbor_overlay.connect("say_submitted", func(txt: String, tfp: String) -> void: harbor_say_submitted.emit(txt, tfp))
	_harbor_overlay.connect("player_typing_started", func() -> void: harbor_player_typing.emit())
	_harbor_overlay.connect("channel_switch_requested", func(ch_id: int) -> void: harbor_channel_switch_requested.emit(ch_id))
	_harbor_overlay.connect("passcode_switch_requested", func(code: String) -> void: harbor_passcode_switch_requested.emit(code))
	_harbor_overlay.connect("auto_route_requested", func() -> void: harbor_auto_route_requested.emit())
	_harbor_overlay.connect("channels_refresh_requested", func() -> void: harbor_channels_refresh_requested.emit())
	_harbor_overlay.connect("copy_passcode_requested", func(code: String) -> void: harbor_copy_passcode_requested.emit(code))
	_harbor_overlay.connect("photo_cue_requested", func() -> void: harbor_photo_cue_requested.emit())
	if _harbor_overlay.has_signal("tabletop_reopen_requested"):
		_harbor_overlay.connect("tabletop_reopen_requested", func() -> void: harbor_tabletop_reopen_requested.emit())
	if _harbor_overlay.has_signal("tabletop_invite_response_requested"):
		_harbor_overlay.connect("tabletop_invite_response_requested", func(tid: String, acc: bool, role_s: String) -> void: harbor_tabletop_invite_response_requested.emit(tid, acc, role_s))
	if ui_sub_viewport != null:
		ui_sub_viewport.add_child(_harbor_overlay)
		_reorder_ui_layers()
	_apply_ctrl_rect(_harbor_overlay, ui_viewport_size)
	return _harbor_overlay


func _ensure_desktop_confirm_overlay() -> Control:
	_ensure_built()
	if _desktop_confirm_overlay != null and is_instance_valid(_desktop_confirm_overlay):
		return _desktop_confirm_overlay
	var sc := load("res://scripts/isle/ui/isle_desktop_confirm_overlay.gd") as Script
	if sc == null:
		return null
	_desktop_confirm_overlay = sc.new() as Control
	_desktop_confirm_overlay.name = "IsleDesktopConfirmOverlay"
	if ui_sub_viewport != null:
		ui_sub_viewport.add_child(_desktop_confirm_overlay)
		_reorder_ui_layers()
	_apply_ctrl_rect(_desktop_confirm_overlay, ui_viewport_size)
	_bind_idle_process_gate(_desktop_confirm_overlay)
	if _ctx.has("maibot_companion") and _desktop_confirm_overlay.has_method("setup"):
		_desktop_confirm_overlay.call("setup", _ctx.get("maibot_companion"))
	return _desktop_confirm_overlay


func _ensure_modal(key: String) -> Variant:
	_ensure_built()
	if _modals.has(key) and is_instance_valid(_modals[key]):
		return _modals[key]
	if not MODAL_DEFS.has(key):
		return null
	var def_arr: Array = MODAL_DEFS[key]
	var sc: Script = load(String(def_arr[0])) as Script
	if sc == null:
		return null
	var m = sc.new()
	m.name = String(def_arr[1])
	if key == "onboarding_ui":
		m.use_live_3d_backdrop = true
	_modals[key] = m
	if ui_sub_viewport != null:
		ui_sub_viewport.add_child(m)
		_reorder_ui_layers()
	if m is CanvasItem:
		_bind_idle_process_gate(m as CanvasItem)
	_apply_ctrl_rect(m, ui_viewport_size)
	_wire_modal_signals(key, m)
	_apply_modal_setup(key, m)
	return m


func _wire_modal_signals(key: String, m: Variant) -> void:
	match key:
		"outdoor_decor_ui":
			m.terrain_requested.connect(func() -> void: build_command.emit("toggle"))
			m.commit_place_requested.connect(func(sl: int, c: Vector2i, r: int) -> void: outdoor_place_requested.emit(sl, c, r))
			m.commit_move_requested.connect(func(pid: String, c: Vector2i, r: int) -> void: outdoor_move_requested.emit(pid, c, r))
			m.stow_existing_requested.connect(func(pid: String) -> void: outdoor_stow_requested.emit(pid))
			m.lighting_preview_requested.connect(func(pi: int) -> void: camera_lighting_preview_requested.emit(pi))
			m.mode_closed.connect(func() -> void:
				_sync_hud_modal_flags()
				decor_session_closed.emit()
			)
		"decor_ui":
			m.interior_op_requested.connect(func(op: Dictionary) -> void: interior_op_requested.emit(op))
			m.room_switch_requested.connect(func(rid: String) -> void: interior_room_switch_requested.emit(rid))
			if m.has_signal("room_draft_apply_requested"):
				m.room_draft_apply_requested.connect(func(did: String, dr: Dictionary) -> void: room_draft_apply_requested.emit(did, dr))
			if m.has_signal("room_draft_discard_requested"):
				m.room_draft_discard_requested.connect(func(did: String) -> void: room_draft_discard_requested.emit(did))
			m.closed.connect(func() -> void:
				_sync_hud_modal_flags()
				decor_session_closed.emit()
			)
		"tool_ring_ui":
			m.ring_slot_chosen.connect(func(ri: int) -> void: tool_ring_slot_chosen.emit(ri))
			m.unequip_requested.connect(func() -> void: tool_unequip_requested.emit())
			m.closed.connect(_sync_hud_modal_flags)
		"diy_modal":
			m.craft_requested.connect(func(rid: String, bq: int) -> void: diy_craft_requested.emit(rid, bq))
			m.customize_requested.connect(func(s: int, v: String) -> void: diy_customize_requested.emit(s, v))
			m.custom_craft_requested.connect(func(pl: Dictionary) -> void: diy_custom_craft_requested.emit(pl))
			m.open_design_requested.connect(func() -> void: diy_open_design_requested.emit())
			if m.has_signal("open_tabletop_requested"):
				m.connect("open_tabletop_requested", func() -> void: diy_open_tabletop_requested.emit())
			m.closed.connect(_sync_hud_modal_flags)
			m.open_woodcraft_studio_requested.connect(func(aw: bool, sm: String) -> void:
				var ret_st: Dictionary = m.export_view_state() if (m.is_open and m.has_method("export_view_state")) else {}
				open_woodcraft_studio(aw, sm, ret_st)
			)
		"woodcraft_studio_modal":
			m.custom_craft_requested.connect(func(pl: Dictionary) -> void: diy_custom_craft_requested.emit(pl))
			m.back_to_recipes_requested.connect(func() -> void:
				var ret_st := _woodcraft_return_diy_state.duplicate(true)
				_woodcraft_return_diy_state.clear()
				if not ret_st.is_empty():
					close_all_modals(true)
					diy_modal.restore_view_state(ret_st)
					_sync_hud_modal_flags()
				else:
					open_diy(bool(m.at_workbench), "all", String(m.station_mode))
			)
			if m.has_signal("sketch_save_requested"):
				m.connect("sketch_save_requested", func(entry: Dictionary) -> void: woodcraft_sketch_save_requested.emit(entry))
			if m.has_signal("sketch_delete_requested"):
				m.connect("sketch_delete_requested", func(sid: String) -> void: woodcraft_sketch_delete_requested.emit(sid))
			m.closed.connect(func() -> void:
				if not _woodcraft_return_diy_state.is_empty():
					var ret_st := _woodcraft_return_diy_state.duplicate(true)
					_woodcraft_return_diy_state.clear()
					diy_modal.restore_view_state(ret_st)
				_sync_hud_modal_flags()
			)
		"critterpedia_modal":
			m.closed.connect(_sync_hud_modal_flags)
			m.birds_requested.connect(func():
				if _ctx.get("kernel")!=null:
					_ctx.kernel.wildlife.show("birds")
			)
		"cabin_shelf_tray", "cabin_ledger_modal", "renovation_modal":
			m.closed.connect(_sync_hud_modal_flags)
		"photo_album_modal":
			m.photo_deleted.connect(func(path):
				if _ctx.get("kernel")!=null: _ctx.kernel.wildlife.forget_photo(path)
			)
			m.bird_photo = func(path, uv, zoom):
				if _ctx.get("kernel") == null: return false
				var wild = _ctx.kernel.wildlife
				if wild.photo(path).is_empty(): return false
				if zoom or wild.identify(path, uv) == "":
					wild.show("photo", "", "", path)
					if zoom and wild.panel().is_open:
						wild.panel().center = uv
						wild.panel().magnify(1.5)
				return true
			m.closed.connect(_sync_hud_modal_flags)
			if m.has_signal("photo_frame_requested"):
				m.photo_frame_requested.connect(func(fi: Dictionary) -> void: photo_frame_requested.emit(fi))
			if m.has_signal("photo_exported"):
				m.photo_exported.connect(func(ep: String, ok: bool) -> void:
					if ok:
						show_toast("已导出照片：%s" % ep.get_file())
					else:
						show_toast("照片导出失败")
				)
		"daily_book", "profile_editor":
			m.hidden.connect(_sync_hud_modal_flags)
		"nook_stop_modal":
			m.daily_checkin_requested.connect(func() -> void: stop_checkin_requested.emit())
			m.abd_deposit_requested.connect(func(a: int) -> void: stop_deposit_requested.emit(a))
			m.abd_withdraw_requested.connect(func(a: int) -> void: stop_withdraw_requested.emit(a))
			m.pay_loan_requested.connect(func(a: int) -> void: stop_pay_loan_requested.emit(a))
			m.pay_relocation_requested.connect(func(u: bool) -> void: stop_pay_relocation_requested.emit(u))
			m.redeem_miles_requested.connect(func(o: String) -> void: stop_redeem_miles_requested.emit(o))
			m.closed.connect(_sync_hud_modal_flags)
		"home_modal":
			m.upgrade_home_requested.connect(func() -> void: home_upgrade_requested.emit())
			m.upgrade_storage_requested.connect(func() -> void: home_storage_upgrade_requested.emit())
			m.deposit_slot_requested.connect(func(s: int) -> void: home_deposit_requested.emit(s))
			m.withdraw_storage_requested.connect(func(i: int) -> void: home_withdraw_requested.emit(i))
			m.deposit_fridge_requested.connect(func(s: int) -> void: home_fridge_deposit_requested.emit(s))
			m.withdraw_fridge_requested.connect(func(i: int) -> void: home_fridge_withdraw_requested.emit(i))
			m.enter_interior_decor_requested.connect(func() -> void: enter_interior_decor_requested.emit())
			m.set_roof_color_requested.connect(func(rc: String) -> void: home_roof_color_requested.emit(rc))
			m.open_renovation_requested.connect(func(tab_s: String) -> void:
				var hm_hid := ""
				if m.get("home") != null and m.home.get("bound_home_id") != null:
					hm_hid = String(m.home.get("bound_home_id")).strip_edges()
				open_renovation(tab_s, hm_hid)
			)
			m.closed.connect(_sync_hud_modal_flags)
		"mailbox_modal":
			m.mark_read_requested.connect(func(id: String) -> void: mailbox_mark_read_requested.emit(id))
			m.claim_attachment_requested.connect(func(id: String) -> void: mailbox_claim_requested.emit(id))
			m.claim_all_requested.connect(func() -> void: mailbox_claim_all_requested.emit())
			m.closed.connect(_sync_hud_modal_flags)
		"camera_mode":
			m.print_host = ui_blit_rect
			m.bird_aim=func(opts):
				if _ctx.get("kernel")!=null: _ctx.kernel.wildlife.aim_framed_photo(opts)
			m.bird_click=func(pos):
				return _ctx.get("kernel")!=null and _ctx.kernel.wildlife.click(ui_to_screen(pos),true)
			m.bird_preview=func(path,uv):
				if _ctx.get("kernel")!=null:
					var wild=_ctx.kernel.wildlife
					if wild.identify(path,uv,.05)=="" and not wild.photo(path).is_empty():
						wild.show("photo","","",path)
			m.capture_failed.connect(func(): show_toast("照片没有保存，发现记录仍然保留"))
			m.photo_saved.connect(func(pp: String) -> void: camera_photo_saved.emit(pp))
			if m.has_signal("polaroid_captured"):
				m.polaroid_captured.connect(func(pi: Dictionary) -> void: camera_polaroid_captured.emit(pi))
			m.lighting_preview_requested.connect(func(pi: int) -> void: camera_lighting_preview_requested.emit(pi))
			m.pose_requested.connect(func() -> void: camera_pose_requested.emit())
			m.open_album_requested.connect(func() -> void: open_photo_album())
			if m.has_signal("capture_bubbles_suppressed"):
				m.capture_bubbles_suppressed.connect(func(s: bool) -> void: capture_bubbles_suppressed.emit(s))
			if m.has_signal("harbor_sync_shutter_requested"):
				m.harbor_sync_shutter_requested.connect(func() -> void: camera_harbor_sync_shutter_requested.emit())
			m.mode_closed.connect(_sync_hud_modal_flags)
		"settings_modal":
			m.return_to_startup_requested.connect(func() -> void: save_return_to_startup_requested.emit())
			if OS.has_feature("android"):
				m.touch_size = _touch_size
				m.touch_size_changed.connect(_apply_touch_size, CONNECT_DEFERRED)
			m.quality_mode_changed.connect(func(mid: String) -> void: settings_quality_changed.emit(mid))
			m.audio_settings_changed.connect(func(amb: String, sfx: String) -> void: settings_audio_changed.emit(amb, sfx))
			m.free_wardrobe_toggled.connect(func(en: bool) -> void: free_wardrobe_toggled.emit(en))
			m.quick_wardrobe_requested.connect(func() -> void: quick_wardrobe_requested.emit())
			m.gateway_token_issued.connect(func(rid: String) -> void: gateway_token_issued.emit(rid))
			m.gateway_token_revoked.connect(func(rid: String) -> void: gateway_token_revoked.emit(rid))
			m.companion_chat_requested.connect(func() -> void: companion_chat_requested.emit())
			m.companion_desktop_pet_requested.connect(func() -> void: companion_desktop_pet_requested.emit())
			m.closed.connect(func() -> void:
				if is_title_screen_open():
					_title_screen.call("set_overlay_covered", false)
				_sync_hud_modal_flags()
			)
		"companion_chat_modal":
			m.open_settings_requested.connect(func() -> void: companion_settings_requested.emit())
			m.enter_desktop_pet_requested.connect(func() -> void: companion_desktop_pet_requested.emit())
			m.closed.connect(_sync_hud_modal_flags)
		"save_manager_modal":
			m.enter_slot_requested.connect(func(sid: String) -> void: save_enter_slot_requested.emit(sid))
			m.create_new_slot_requested.connect(func() -> void: save_create_new_slot_requested.emit())
			m.manual_save_requested.connect(func() -> void: save_manual_save_requested.emit())
			m.return_to_startup_requested.connect(func() -> void: save_return_to_startup_requested.emit())
			m.slot_recovered.connect(func(src: String, dst: String) -> void:
				if is_title_screen_open():
					_title_screen.call("sync_slots", m.slots, m.get_selected_slot_id())
				save_slot_recovered.emit(src, dst)
			)
			m.slot_imported.connect(func(_ns: String, _sp: String) -> void:
				if is_title_screen_open():
					_title_screen.call("sync_slots", m.slots, m.get_selected_slot_id())
			)
			m.slot_deleted.connect(func(_ds: String) -> void:
				if is_title_screen_open():
					_title_screen.call("sync_slots", m.slots, m.get_selected_slot_id())
			)
			m.preview_biome_changed.connect(func(lk: bool, hm: String) -> void: save_preview_biome_changed.emit(lk, hm))
			m.preview_slot_changed.connect(func(s_info: Dictionary) -> void: save_preview_slot_changed.emit(s_info))
			m.closed.connect(func() -> void:
				if is_title_screen_open():
					var fresh_slots: Array[Dictionary] = m.save_store.list_fixed_slots() if m.save_store != null else m.slots
					var prev_focus := String(_title_screen.get("focused_slot_id"))
					var latched_id := String(m.call("get_closing_confirmed_slot_id")) if m.has_method("get_closing_confirmed_slot_id") else ""
					var latched_confirmed := false
					if not latched_id.is_empty():
						for fs in fresh_slots:
							if String(fs.get("slot_id", "")) == latched_id and bool(fs.get("exists", false)) and not bool(fs.get("web_unconfirmed", false)) and String(fs.get("status", "ok")) != "web_unconfirmed":
								latched_confirmed = true
								break
					var focus_for_title := latched_id if latched_confirmed else prev_focus
					_title_screen.call("sync_slots", fresh_slots, focus_for_title)
					_title_screen.call("set_overlay_covered", false)
					var pref_s: Variant = _title_screen.call("get_preferred_slot")
					var pref_d: Dictionary = (pref_s as Dictionary).duplicate(true) if (pref_s is Dictionary and bool((pref_s as Dictionary).get("exists", false)) and String((pref_s as Dictionary).get("status", "corrupt")) != "corrupt") else {}
					save_preview_slot_changed.emit(pref_d)
				_sync_hud_modal_flags()
			)
		"town_hall_modal":
			m.save_tune_requested.connect(func(n: Array) -> void: town_hall_save_tune_requested.emit(n))
			m.save_flag_requested.connect(func(p: PackedInt32Array) -> void: town_hall_save_flag_requested.emit(p))
			m.enact_ordinance_requested.connect(func(o: String) -> void: town_hall_ordinance_requested.emit(o))
			m.buy_plot_requested.connect(func() -> void: town_hall_buy_plot_requested.emit())
			m.closed.connect(_sync_hud_modal_flags)
		"reactions_ui":
			m.reaction_triggered.connect(func(rid: String) -> void: reaction_triggered.emit(rid))
			m.closed.connect(_sync_hud_modal_flags)
		"villager_modal":
			m.gift_villager_requested.connect(func(vid: String) -> void:
				var nm: String = String(m.call("_resident_display_name", vid)) if m.has_method("_resident_display_name") else (m.db.get_npc_name(vid) if m.db != null else vid)
				open_gift_picker(vid, nm)
			)
			m.recruit_camper_requested.connect(func(vid: String) -> void: villager_recruit_requested.emit(vid))
			m.companion_chat_requested.connect(func() -> void: companion_chat_requested.emit())
			m.companion_settings_requested.connect(func() -> void: companion_settings_requested.emit())
			m.follow_resident_requested.connect(func(vid: String, p_follow: bool) -> void: resident_follow_requested.emit(vid, p_follow))
			m.control_resident_requested.connect(func(vid: String, p_take: bool) -> void: resident_control_requested.emit(vid, p_take))
			m.create_resident_requested.connect(func() -> void: studio_open_requested.emit("create_resident"))
			if m.has_signal("move_home_requested"):
				m.move_home_requested.connect(func(vid: String, hid: String) -> void: resident_move_home_requested.emit(vid, hid))
			if m.has_signal("build_home_requested"):
				m.build_home_requested.connect(func(move_cid: String) -> void: build_home_requested.emit(move_cid))
			m.closed.connect(_sync_hud_modal_flags)
		"gift_picker_modal":
			m.gift_confirmed.connect(func(vid: String, sl: int, aw: bool) -> void: villager_gift_requested.emit(vid, sl, aw))
			m.closed.connect(func() -> void:
				_sync_hud_modal_flags()
				gift_picker_closed.emit(m.target_vid)
			)
		"airport_modal":
			m.depart_tour_requested.connect(func() -> void: airport_depart_tour_requested.emit())
			if m.has_signal("depart_route_requested"):
				m.depart_route_requested.connect(func(rt: Dictionary) -> void: airport_depart_route_requested.emit(rt))
			if m.has_signal("depart_harbor_requested"):
				m.depart_harbor_requested.connect(func() -> void: airport_depart_harbor_requested.emit())
			if m.has_signal("redeem_ticket_requested"):
				m.redeem_ticket_requested.connect(func() -> void: airport_redeem_ticket_requested.emit())
			m.return_home_requested.connect(func() -> void: airport_return_home_requested.emit())
			m.closed.connect(_sync_hud_modal_flags)
		"tailor_modal":
			m.wardrobe_apply_requested.connect(func(eq: Dictionary, ev: Dictionary, wd: Dictionary = {}) -> void: wardrobe_apply_requested.emit(eq, ev, wd))
			m.wardrobe_lock_toggled.connect(func(scope: String, slot: String) -> void: wardrobe_lock_toggled.emit(scope, slot))
			m.boutique_checkout_requested.connect(func(cart: Array, eq: Dictionary, ev: Dictionary, wear_now: bool) -> void: boutique_checkout_requested.emit(cart, eq, ev, wear_now))
			m.closed.connect(_sync_hud_modal_flags)
		"design_modal":
			m.design_saved.connect(func(did: String, k: String, nm: String, px: PackedInt32Array) -> void: design_saved.emit(did, k, nm, px))
			m.design_wear_requested.connect(func(did: String) -> void: design_wear_requested.emit(did))
			m.design_clear_wear_requested.connect(func(sl: String) -> void: design_clear_wear_requested.emit(sl))
			m.design_ground_requested.connect(func(did: String) -> void: design_ground_requested.emit(did))
			m.design_flag_requested.connect(func(did: String) -> void: design_flag_requested.emit(did))
			m.closed.connect(_sync_hud_modal_flags)
		"terraforming_bar":
			m.build_command.connect(func(cmd: String) -> void: build_command.emit(cmd))
			m.mode_selected.connect(func(md: String) -> void: terraform_mode_selected.emit(md))
			m.path_kind_selected.connect(func(pk: int, ds: int) -> void: terraform_path_selected.emit(pk, ds))
			m.voxel_options_changed.connect(func() -> void: build_command.emit("voxel_options"))
			m.roof_cutaway_toggled.connect(func() -> void: roof_cutaway_requested.emit())
			m.apply_requested.connect(func() -> void: terraform_apply_requested.emit())
			m.exit_requested.connect(func() -> void: terraform_exit_requested.emit())
			m.permit_locked_clicked.connect(func(lbl: String) -> void: terraform_permit_locked.emit(lbl))
		"event_modal":
			m.start_derby_requested.connect(func(k: String) -> void: event_start_derby_requested.emit(k))
			m.redeem_swag_requested.connect(func(k: String) -> void: event_redeem_swag_requested.emit(k))
			m.empty_derby_box_requested.connect(func(k: String, md: String) -> void: event_empty_box_requested.emit(k, md))
			m.draw_raffle_requested.connect(func() -> void: event_draw_raffle_requested.emit())
			m.set_firework_queue_requested.connect(func(sl: Array) -> void: event_set_firework_queue_requested.emit(sl))
			m.trade_pumpkin_requested.connect(func(t: String, gi: String) -> void: event_trade_pumpkin_requested.emit(t, gi))
			m.submit_harvest_course_requested.connect(func(cid: String) -> void: event_submit_harvest_requested.emit(cid))
			m.barter_feast_requested.connect(func(vid: String) -> void: event_barter_feast_requested.emit(vid))
			m.claim_winter_sack_requested.connect(func() -> void: event_claim_winter_sack_requested.emit())
			m.deliver_winter_gift_requested.connect(func(vid: String) -> void: event_deliver_winter_gift_requested.emit(vid))
			m.claim_dec25_stocking_requested.connect(func() -> void: event_claim_dec25_stocking_requested.emit())
			m.claim_nye_pack_requested.connect(func() -> void: event_claim_nye_pack_requested.emit())
			m.buy_nye_hat_requested.connect(func() -> void: event_buy_nye_hat_requested.emit())
			m.claim_nye_toast_requested.connect(func() -> void: event_claim_nye_toast_requested.emit())
			m.claim_spring_envelope_requested.connect(func() -> void: event_claim_spring_envelope_requested.emit())
			m.greet_spring_villager_requested.connect(func(vid: String) -> void: event_greet_spring_villager_requested.emit(vid))
			m.draw_spring_fair_requested.connect(func() -> void: event_draw_spring_fair_requested.emit())
			m.closed.connect(_sync_hud_modal_flags)
		"pocket_modal":
			m.action_requested.connect(func(a: String, s: int, e: Dictionary) -> void: pocket_action_requested.emit(a, s, e))
			m.closed.connect(_sync_hud_modal_flags)
		"nook_phone":
			m.app_selected.connect(func(aid: String) -> void:
				_sync_hud_modal_flags()
				phone_app_requested.emit(aid)
			)
			m.companion_chat_requested.connect(func() -> void:
				_sync_hud_modal_flags()
				companion_chat_requested.emit()
			)
			m.companion_settings_requested.connect(func() -> void:
				_sync_hud_modal_flags()
				companion_settings_requested.emit()
			)
			m.closed.connect(_sync_hud_modal_flags)
		"miles_modal":
			m.claim_plus_requested.connect(func(s: int) -> void: claim_plus_requested.emit(s))
			m.claim_arrival_requested.connect(func(sid: String) -> void: claim_arrival_requested.emit(sid))
			m.reroll_plus_requested.connect(func(s: int) -> void: reroll_plus_requested.emit(s))
			m.claim_milestone_requested.connect(func(mid: String, t: int) -> void: claim_milestone_requested.emit(mid, t))
			m.claim_all_requested.connect(func() -> void: claim_all_miles_requested.emit())
			m.redeem_miles_requested.connect(func(o: String) -> void: stop_redeem_miles_requested.emit(o))
			m.pin_offer_requested.connect(func(o: String) -> void: miles_pin_offer_requested.emit(o))
			if m.has_signal("focus_start_requested"):
				m.focus_start_requested.connect(func(mins: int) -> void: focus_start_requested.emit(mins))
			if m.has_signal("focus_cancel_requested"):
				m.focus_cancel_requested.connect(func() -> void: focus_cancel_requested.emit())
			if m.has_signal("focus_preset_selected"):
				m.focus_preset_selected.connect(func(mins: int) -> void: focus_preset_selected.emit(mins))
			m.closed.connect(_sync_hud_modal_flags)
		"map_modal":
			m.minimap_mode_changed.connect(func(mode_i: int) -> void:
				hud.minimap_mode = mode_i
				hud.queue_redraw()
			)
			m.closed.connect(_sync_hud_modal_flags)
		"passport_modal":
			m.title_changed.connect(func(p: String, s: String) -> void: title_changed.emit(p, s))
			if m.has_signal("profile_requested"):
				m.profile_requested.connect(func() -> void: passport_profile_requested.emit())
			if m.has_signal("peer_block_toggled"):
				m.connect("peer_block_toggled", func(fp_id: String, blocked: bool) -> void: passport_peer_block_toggled.emit(fp_id, blocked))
			if m.has_signal("peer_say_to_requested"):
				m.connect("peer_say_to_requested", func(fp_id: String, peer_name: String) -> void: passport_peer_say_to_requested.emit(fp_id, peer_name))
			m.closed.connect(_sync_hud_modal_flags)
		"onboarding_ui":
			m.checkin_completed.connect(func(pn: String, pr: String, hm: String, li: int) -> void:
				_sync_hud_modal_flags()
				checkin_completed.emit(pn, pr, hm, li)
			)
			m.checkin_opened.connect(func() -> void:
				_sync_hud_modal_flags()
				checkin_opened.emit()
			)
			m.checkin_closed.connect(func() -> void:
				_sync_hud_modal_flags()
				checkin_closed.emit()
			)
			m.naming_opened.connect(func() -> void: _sync_hud_modal_flags())
			m.hemisphere_preview_changed.connect(func(hm: String) -> void: checkin_hemisphere_changed.emit(hm))
			m.region_preview_changed.connect(func(is_lk: bool, l_idx: int) -> void: checkin_region_changed.emit(is_lk, l_idx))
			if m.has_signal("step_changed"):
				m.step_changed.connect(func(st_i: int) -> void: checkin_step_changed.emit(st_i))
			if m.has_signal("preview_appearance_changed"):
				m.preview_appearance_changed.connect(func() -> void: checkin_preview_appearance_changed.emit())
			if m.has_signal("preview_yaw_changed"):
				m.preview_yaw_changed.connect(func(deg: float) -> void: checkin_preview_yaw_changed.emit(deg))
			m.island_named.connect(func(nm: String) -> void:
				_sync_hud_modal_flags()
				island_named.emit(nm)
			)
			m.open_studio_requested.connect(func() -> void: studio_open_requested.emit("onboarding"))
			m.open_partner_studio_requested.connect(func() -> void: studio_open_requested.emit("onboarding_partner"))
			m.return_to_saves_requested.connect(func() -> void: onboarding_return_to_saves_requested.emit())
			m.free_wardrobe_toggled.connect(func(en: bool) -> void: free_wardrobe_toggled.emit(en))


func _ctx_valid_obj(ctx_key: String) -> Variant:
	var v: Variant = _ctx.get(ctx_key, null)
	if v == null:
		return null
	if v is Object and not is_instance_valid(v):
		_ctx[ctx_key] = null
		return null
	return v


func _resolve_ctx_lazy(ctx_key: String, kernel_prop: String) -> Variant:
	var cur: Variant = _ctx_valid_obj(ctx_key)
	if cur != null:
		return cur
	var k_ref: Variant = _ctx_valid_obj("kernel")
	if k_ref != null and not bool(k_ref.get("_shutdown_done")) and not (k_ref is Node and (k_ref as Node).is_queued_for_deletion()):
		cur = k_ref.get(kernel_prop)
		if cur != null and (not (cur is Object) or is_instance_valid(cur)):
			_ctx[ctx_key] = cur
			return cur
	return null


func _apply_modal_setup(key: String, m: Variant) -> void:
	if m == null or not is_instance_valid(m):
		return
	match key:
		"cabin_shelf_tray", "cabin_ledger_modal":
			if _ctx.has("db"):
				m.setup(_ctx.get("db"), _ctx.get("thumb_baker"))
		"pocket_modal":
			if _ctx.has("db"):
				m.setup(_ctx.get("db"), _ctx.get("pockets"), _ctx.get("wallet"), _ctx.get("onboarding"), _ctx.get("thumb_baker"))
			if _ctx.has("pocket_allow_lock"):
				m.allow_lock = bool(_ctx["pocket_allow_lock"])
			_sync_pocket_modal_context(m)
		"nook_phone":
			if _ctx.has("clock"):
				m.setup(_ctx.get("clock"), _ctx.get("nook_miles"), _ctx.get("onboarding"), _ctx.get("wallet"), _ctx.get("active_tile_map", _ctx.get("tile_map")))
			if _ctx.get("live_portrait_tex") != null and m.has_method("set_live_portrait"):
				m.call("set_live_portrait", _ctx.get("live_portrait_tex"))
			if _ctx.has("maibot_companion"):
				m.maibot_companion = _ctx_valid_obj("maibot_companion")
			m.kernel_ref = _ctx_valid_obj("kernel")
			m.harbor_excursion = _ctx.get("harbor_excursion", null)
		"miles_modal":
			if _ctx.has("db"):
				m.setup(_ctx.get("db"), _ctx.get("nook_miles"), _ctx.get("wallet"))
			if m.has_method("setup_extended"):
				m.setup_extended(
					_ctx.get("nook_stop"),
					_ctx.get("pockets"),
					_ctx.get("diy"),
					_ctx.get("terraforming"),
					_ctx.get("island_eval"),
					_ctx.get("tile_map"),
					_ctx.get("clock"),
					_ctx.get("onboarding"),
					_ctx.get("thumb_baker"),
					_ctx.get("villagers")
				)
			if _ctx.get("live_portrait_tex") != null and m.has_method("set_live_portrait_texture"):
				m.call("set_live_portrait_texture", _ctx.get("live_portrait_tex"))
		"map_modal":
			if _ctx.has("tile_map"):
				var active_tm: Variant = _ctx.get("active_tile_map", _ctx.get("tile_map"))
				m.setup(active_tm, _ctx.get("onboarding"), bool(_ctx.get("is_tour_map", false)), String(_ctx.get("tour_island_name", "")))
		"passport_modal":
			if _ctx.has("db"):
				m.setup(_ctx.get("db"), _ctx.get("onboarding"), _ctx.get("nook_miles"), _ctx.get("wallet"))
			if m.has_method("setup_extended"):
				m.call("setup_extended", _ctx.get("tile_map"), _ctx.get("clock"), _ctx.get("town_hall"), _ctx.get("villagers"), _ctx_valid_obj("actor"), _ctx.get("thumb_baker"))
			if _ctx.get("live_portrait_tex") != null and m.has_method("set_live_portrait_texture"):
				m.call("set_live_portrait_texture", _ctx.get("live_portrait_tex"))
		"onboarding_ui":
			if _ctx.has("db"):
				m.setup(_ctx.get("db"), int(_ctx.get("world_seed", 20260501)))
			if _ctx.has("dev_free_wardrobe") and m.has_method("set_free_wardrobe_enabled"):
				m.call("set_free_wardrobe_enabled", bool(_ctx["dev_free_wardrobe"]))
		"tool_ring_ui":
			if _ctx.has("tool_ring"):
				m.setup(_ctx.get("db"), _ctx.get("pockets"), _ctx.get("tool_ring"), _ctx.get("thumb_baker"))
		"diy_modal":
			if _ctx.has("diy"):
				m.setup(_ctx.get("db"), _ctx.get("pockets"), _ctx.get("diy"), _ctx.get("thumb_baker"), _ctx.get("catalog"))
			m.setup_custom_studio(_ctx.get("onboarding"), _ctx.get("ugc_registry"), _ctx.get("catalog"), _ctx.get("designs"))
		"woodcraft_studio_modal":
			if _ctx.has("db"):
				m.setup(_ctx.get("db"), _ctx.get("pockets"), _ctx.get("onboarding"), _ctx.get("ugc_registry"), _ctx.get("catalog"), _ctx.get("thumb_baker"), _ctx.get("clock"))
		"critterpedia_modal":
			if _ctx.has("critterpedia"):
				m.setup(_ctx.get("db"), _ctx.get("critterpedia"), _ctx.get("clock"), _ctx.get("thumb_baker"))
		"nook_stop_modal":
			if _ctx.has("nook_stop"):
				m.setup(_ctx.get("db"), _ctx.get("wallet"), _ctx.get("nook_stop"), _ctx.get("home"), _ctx.get("onboarding"), _ctx.get("clock"), _ctx.get("thumb_baker"))
			if _ctx.has("nook_stop_residents"):
				m.residents = _ctx.get("nook_stop_residents")
			if _ctx.has("island_eval"):
				m.island_eval = _ctx.get("island_eval")
		"home_modal":
			if _ctx.has("home"):
				m.setup(_ctx.get("db"), _ctx.get("pockets"), _ctx.get("wallet"), _ctx.get("home"), _ctx.get("onboarding"), _ctx.get("thumb_baker"))
			if _ctx.has("home_eval"):
				m.setup_m6(_ctx.get("home_eval"))
		"mailbox_modal":
			if _ctx.has("mailbox"):
				m.setup(_ctx.get("db"), _ctx.get("mailbox"), _ctx.get("thumb_baker"))
			if _ctx.has("almanac_ctx") and m.has_method("set_almanac_context"):
				m.call("set_almanac_context", _ctx.get("almanac_ctx"))
		"town_hall_modal":
			if _ctx.has("town_hall"):
				m.setup(_ctx.get("db"), _ctx.get("town_hall"), _ctx.get("construction"), _ctx.get("wallet"), _ctx.get("villagers"), _ctx.get("thumb_baker"))
				m.tile_map = hud.tile_map if hud != null else _ctx.get("tile_map")
			if _ctx.has("island_eval"):
				m.setup_m6(_ctx.get("island_eval"), _ctx.get("concert"), _ctx.get("diy"))
		"reactions_ui":
			if _ctx.has("villagers"):
				m.setup(_ctx.get("db"), _ctx.get("villagers"))
		"villager_modal":
			if _ctx.has("villagers"):
				var k_vm: Variant = _ctx_valid_obj("kernel")
				var gw_v: Variant = _ctx_valid_obj("gateway")
				if gw_v == null and k_vm != null:
					var raw_gw: Variant = k_vm.get("_resident_gateway")
					if raw_gw != null and is_instance_valid(raw_gw):
						gw_v = raw_gw
				m.setup(_ctx.get("db"), _ctx.get("villagers"), _ctx.get("clock"), _ctx.get("autonomy"), gw_v, _ctx.get("thumb_baker"), _ctx.get("catalog"), _ctx.get("onboarding"), k_vm)
		"gift_picker_modal":
			if _ctx.has("pockets") and _ctx.has("db"):
				m.setup(_ctx.get("db"), _ctx.get("pockets"), _ctx.get("thumb_baker"))
		"airport_modal":
			if _ctx.has("mystery_tour"):
				m.setup(_ctx.get("pockets"), _ctx.get("mystery_tour"), _ctx.get("villagers"), _ctx.get("tile_map"), _ctx.get("clock"), int(_ctx.get("world_seed", 0)))
			if m.has_method("set_harbor_context"):
				m.call("set_harbor_context", _ctx.get("nook_stop"), _resolve_ctx_lazy("harbor_excursion", "harbor_excursion"), _ctx.get("home"), _ctx.get("wallet"))
		"settings_modal":
			var k_ref_s: Variant = _ctx_valid_obj("kernel")
			var in_startup_s: bool = startup_mode or (k_ref_s != null and bool(k_ref_s.get("_startup_select_mode"))) or is_title_screen_open()
			if m.has_method("set_startup_preview_mode"):
				m.call("set_startup_preview_mode", in_startup_s)
			if in_startup_s:
				m.setup(null, _ctx.get("villagers"), _ctx.get("db"), hud.onboarding if hud != null else _ctx.get("onboarding"), null, k_ref_s)
			elif _ctx.has("villagers"):
				m.setup(_resolve_ctx_lazy("gateway", "resident_gateway"), _ctx.get("villagers"), _ctx.get("db"), hud.onboarding if hud != null else _ctx.get("onboarding"), _resolve_ctx_lazy("maibot_companion", "maibot_companion"), k_ref_s)
			elif _resolve_ctx_lazy("maibot_companion", "maibot_companion") != null and m.has_method("set_maibot_companion"):
				m.call("set_maibot_companion", _ctx_valid_obj("maibot_companion"))
			if _ctx.has("dev_free_wardrobe") and m.has_method("sync_free_wardrobe_state"):
				m.call("sync_free_wardrobe_state", bool(_ctx["dev_free_wardrobe"]))
		"companion_chat_modal":
			var mc_cc: Variant = _resolve_ctx_lazy("maibot_companion", "maibot_companion")
			if mc_cc != null:
				m.setup(mc_cc)
		"tailor_modal":
			if _ctx.has("tailor"):
				m.setup(_ctx.get("db"), _ctx.get("closet"), _ctx.get("tailor"), _ctx.get("wallet"), _ctx.get("town_hall"), _ctx.get("designs"))
			if _ctx.has("player_base_recipe") and m.has_method("set_player_base_recipe"):
				m.call("set_player_base_recipe", _ctx.get("player_base_recipe"))
			if _ctx.has("dev_free_wardrobe") and m.has_method("set_free_wardrobe_mode"):
				m.call("set_free_wardrobe_mode", bool(_ctx["dev_free_wardrobe"]))
		"design_modal":
			if _ctx.has("designs"):
				m.setup(_ctx.get("designs"), _ctx.get("closet"))
		"terraforming_bar":
			if _ctx.has("terraforming"):
				m.setup(_ctx.get("terraforming"), _ctx.get("designs"))
		"event_modal":
			if _ctx.has("seasonal_events"):
				m.setup(_ctx.get("db"), _ctx.get("seasonal_events"), _ctx.get("clock"), _ctx.get("wallet"), _ctx.get("pockets"), _ctx.get("designs"), _ctx.get("villagers"), _ctx.get("thumb_baker"))
		"decor_ui":
			var stg_du: Variant = _resolve_ctx_lazy("stage", "interior_stage")
			var game_du: Variant = _ctx_valid_obj("game")
			var ctrl_du: Variant = _ctx_valid_obj("ctrl")
			var actor_du: Variant = _ctx_valid_obj("actor")
			if stg_du != null and is_instance_valid(stg_du) and actor_du != null and is_instance_valid(actor_du):
				m.setup(game_du, _ctx.get("catalog"), _ctx.get("db"), _ctx.get("pockets"), _ctx.get("home"), stg_du, ctrl_du, actor_du, _ctx.get("thumb_baker"))
		"outdoor_decor_ui":
			var k_od: Variant = _ctx_valid_obj("kernel")
			if k_od != null and not m.has_node("YardDraftBar"):
				var ydb_sc := load("res://scripts/isle/ui/isle_yard_draft_bar.gd") as Script
				if ydb_sc != null:
					var bar: Node = ydb_sc.new()
					bar.name = "YardDraftBar"
					m.add_child(bar)
					bar.call("setup", k_od)
			var oroot_od: Variant = _ctx_valid_obj("outdoor_root")
			var actor_od: Variant = _ctx_valid_obj("actor")
			if oroot_od != null and actor_od != null:
				m.kernel = k_od
				m.home = _ctx.get("home")
				m.setup(_ctx_valid_obj("game"), _ctx.get("catalog"), _ctx.get("db"), _ctx.get("tile_map"), oroot_od, _ctx_valid_obj("ctrl"), actor_od, _ctx.get("autonomy"), _ctx.get("pockets"), _ctx.get("thumb_baker"), _ctx_valid_obj("world_props"))
				_bind_outdoor_decor_context(m)
		"camera_mode":
			var cam_cm: Variant = _ctx_valid_obj("cam_rig")
			if cam_cm != null and hud != null and is_instance_valid(hud):
				m.setup(cam_cm, _ctx.get("onboarding"), _ctx.get("clock"), hud)
			m.kernel_ref = _ctx_valid_obj("kernel")
			m.harbor_excursion = _ctx.get("harbor_excursion", null)
			if m.has_method("bind_scene_refs"):
				m.call("bind_scene_refs", _ctx_valid_obj("actor"), _ctx_valid_obj("world_props"), _ctx_valid_obj("stage"))
			if _ctx.has("camera_capture_ctx_fn") and m.has_method("bind_capture_context"):
				var ccb: Variant = _ctx.get("camera_capture_ctx_fn")
				if ccb is Callable and (ccb as Callable).is_valid():
					m.call("bind_capture_context", ccb)
		"renovation_modal":
			var k_rm: Variant = _ctx_valid_obj("kernel")
			if k_rm != null:
				m.setup(k_rm, _ctx.get("catalog"))


func _refresh_built_modal_setup(keys: Array[String]) -> void:
	for k in keys:
		var m = _peek_modal(k)
		if m != null and is_instance_valid(m):
			_apply_modal_setup(k, m)


func setup_all(db: Variant, tile_map: Variant, clock: Variant, stamina: Variant, nook_miles: Variant, onboarding: Variant, pockets: Variant, wallet: Variant, world_seed: int, cell_getter: Callable, thumb_baker: Variant = null) -> void:
	_ensure_built()
	_player_cell_getter = cell_getter
	_ctx["db"] = db
	_ctx["tile_map"] = tile_map
	_ctx["active_tile_map"] = tile_map
	_ctx["is_tour_map"] = false
	_ctx["tour_island_name"] = ""
	_ctx["clock"] = clock
	_ctx["stamina"] = stamina
	_ctx["nook_miles"] = nook_miles
	_ctx["onboarding"] = onboarding
	_ctx["pockets"] = pockets
	_ctx["wallet"] = wallet
	_ctx["world_seed"] = world_seed
	_ctx["thumb_baker"] = thumb_baker
	hud.setup(db, tile_map, clock, stamina, nook_miles, onboarding, pockets)
	dialogue.setup(db)
	_refresh_built_modal_setup(["cabin_shelf_tray", "cabin_ledger_modal", "pocket_modal", "nook_phone", "miles_modal", "map_modal", "passport_modal", "onboarding_ui"])
	_sync_hud_modal_flags()


func setup_m2(db: Variant, pockets: Variant, clock: Variant, tool_ring: Variant, diy: Variant, critterpedia: Variant, thumb_baker: Variant = null, catalog: ValleyCatalog = null) -> void:
	_ctx["db"] = db
	_ctx["pockets"] = pockets
	_ctx["clock"] = clock
	_ctx["tool_ring"] = tool_ring
	_ctx["diy"] = diy
	_ctx["critterpedia"] = critterpedia
	_ctx["thumb_baker"] = thumb_baker
	if catalog != null:
		_ctx["catalog"] = catalog
	_refresh_built_modal_setup(["tool_ring_ui", "diy_modal", "woodcraft_studio_modal", "critterpedia_modal", "miles_modal"])


func setup_m3(db: Variant, pockets: Variant, wallet: Variant, clock: Variant, onboarding: Variant, _shop: Variant, nook_stop: Variant, home: Variant, mailbox: Variant, thumb_baker: Variant = null) -> void:
	_ctx["db"] = db
	_ctx["pockets"] = pockets
	_ctx["wallet"] = wallet
	_ctx["clock"] = clock
	_ctx["onboarding"] = onboarding
	_ctx["nook_stop"] = nook_stop
	_ctx["home"] = home
	_ctx["mailbox"] = mailbox
	_ctx["thumb_baker"] = thumb_baker
	_refresh_built_modal_setup(["cabin_shelf_tray", "cabin_ledger_modal", "nook_stop_modal", "home_modal", "mailbox_modal", "miles_modal", "diy_modal", "woodcraft_studio_modal"])


func setup_m4(db: Variant, pockets: Variant, wallet: Variant, clock: Variant, town_hall: Variant, construction: Variant, villagers: Variant, mystery_tour: Variant, autonomy: Variant, gateway: Variant, thumb_baker: Variant = null, catalog: ValleyCatalog = null) -> void:
	_ctx["db"] = db
	_ctx["pockets"] = pockets
	_ctx["wallet"] = wallet
	_ctx["clock"] = clock
	_ctx["town_hall"] = town_hall
	_ctx["construction"] = construction
	_ctx["villagers"] = villagers
	_ctx["mystery_tour"] = mystery_tour
	_ctx["autonomy"] = autonomy
	_ctx["gateway"] = gateway
	_ctx["thumb_baker"] = thumb_baker
	if catalog != null:
		_ctx["catalog"] = catalog
	_refresh_built_modal_setup(["town_hall_modal", "reactions_ui", "villager_modal", "gift_picker_modal", "airport_modal", "settings_modal", "passport_modal", "miles_modal"])


func setup_m5(db: Variant, closet: Variant, tailor: Variant, designs: Variant, _visitors: Variant, _pockets: Variant, wallet: Variant, _clock: Variant, _thumb_baker: Variant = null, town_hall: Variant = null) -> void:
	_ctx["db"] = db
	_ctx["closet"] = closet
	_ctx["tailor"] = tailor
	_ctx["designs"] = designs
	_ctx["wallet"] = wallet
	if town_hall != null:
		_ctx["town_hall"] = town_hall
	_refresh_built_modal_setup(["tailor_modal", "design_modal", "passport_modal", "diy_modal", "woodcraft_studio_modal"])


func setup_m6(_db: Variant, island_eval: Variant, concert: Variant, home_eval: Variant, _pockets: Variant, diy: Variant = null) -> void:
	_ctx["island_eval"] = island_eval
	_ctx["concert"] = concert
	_ctx["home_eval"] = home_eval
	if diy != null:
		_ctx["diy"] = diy
	_refresh_built_modal_setup(["town_hall_modal", "home_modal", "miles_modal"])


func setup_m7(_db: Variant, terraforming: Variant, _cafe: Variant, _wallet: Variant, _pockets: Variant, _thumb_baker: Variant = null, island_eval: Variant = null, _world_seed: int = 20260501, _native_flower: String = "rose", designs: Variant = null) -> void:
	_ctx["terraforming"] = terraforming
	if island_eval != null:
		_ctx["island_eval"] = island_eval
	if designs != null:
		_ctx["designs"] = designs
	_refresh_built_modal_setup(["terraforming_bar", "nook_stop_modal", "miles_modal"])


func setup_m8(db: Variant, seasonal_events: Variant, clock: Variant, wallet: Variant, pockets: Variant, designs: Variant, villagers: Variant, thumb_baker: Variant = null) -> void:
	_ctx["db"] = db
	_ctx["seasonal_events"] = seasonal_events
	_ctx["clock"] = clock
	_ctx["wallet"] = wallet
	_ctx["pockets"] = pockets
	_ctx["designs"] = designs
	_ctx["villagers"] = villagers
	_ctx["thumb_baker"] = thumb_baker
	if hud != null:
		hud.seasonal_events = seasonal_events
	_refresh_built_modal_setup(["event_modal"])


func set_event_feedback(ok: bool, text: String, item_id: String = "", delivered_to: String = "") -> void:
	var em = _peek_modal("event_modal")
	if em != null and em.is_open and em.has_method("set_feedback"):
		em.call("set_feedback", ok, text, item_id, delivered_to)
	else:
		show_toast(text)


func setup_interior(game: Node, catalog: ValleyCatalog, db: Variant, pockets: Variant, home: Variant, stage: Variant, ctrl: Node, actor: ValleyResidentActor, thumb_baker: Variant = null) -> void:
	_ctx["game"] = game
	_ctx["catalog"] = catalog
	_ctx["db"] = db
	_ctx["pockets"] = pockets
	_ctx["home"] = home
	_ctx["stage"] = stage
	_ctx["ctrl"] = ctrl
	_ctx["actor"] = actor
	_ctx["thumb_baker"] = thumb_baker
	_refresh_built_modal_setup(["decor_ui"])


func setup_outdoor_decor(game: Node, catalog: ValleyCatalog, db: Variant, tile_map: Variant, outdoor_root: Node3D, ctrl: Node, actor: ValleyResidentActor, autonomy: Variant = null, pockets: Variant = null, thumb_baker: Variant = null, world_props: Variant = null) -> void:
	_ctx["game"] = game
	_ctx["catalog"] = catalog
	_ctx["db"] = db
	_ctx["tile_map"] = tile_map
	_ctx["active_tile_map"] = tile_map
	_ctx["is_tour_map"] = false
	_ctx["tour_island_name"] = ""
	_ctx["outdoor_root"] = outdoor_root
	_ctx["ctrl"] = ctrl
	_ctx["actor"] = actor
	_ctx["autonomy"] = autonomy
	_ctx["pockets"] = pockets
	_ctx["thumb_baker"] = thumb_baker
	_ctx["world_props"] = world_props
	_refresh_built_modal_setup(["outdoor_decor_ui"])


func is_camera_framing_mode() -> bool:
	return (
		is_modal_open("camera_mode")
		and not is_modal_open("photo_album_modal")
		and (_character_studio == null or not _character_studio.visible)
	)


func setup_camera_mode(cam_rig: Variant, onboarding: Variant, clock: Variant) -> void:
	_ctx["cam_rig"] = cam_rig
	_ctx["onboarding"] = onboarding
	_ctx["clock"] = clock
	_refresh_built_modal_setup(["camera_mode"])


var startup_mode: bool = false


func set_startup_mode(enabled: bool) -> void:
	startup_mode = enabled
	var sm = _peek_modal("settings_modal")
	if sm != null and sm.has_method("set_startup_preview_mode"):
		sm.call("set_startup_preview_mode", enabled)
	_sync_modal_3d_pause_state()


func set_startup_save_store(store: Variant) -> void:
	if store == null:
		return
	_ctx["title_save_store"] = store
	if has_modal_built("save_manager_modal"):
		var sm_m = _peek_modal("save_manager_modal")
		if sm_m != null and sm_m.save_store != store:
			sm_m.setup(store)


func get_startup_save_store() -> Variant:
	var st_t: Variant = _ctx.get("title_save_store", null)
	if st_t != null:
		return st_t
	if has_modal_built("save_manager_modal"):
		var sm_m = _peek_modal("save_manager_modal")
		if sm_m != null and sm_m.save_store != null:
			return sm_m.save_store
	return null


func setup_renovation(p_kernel: Node, p_catalog: ValleyCatalog = null) -> void:
	_ctx["kernel"] = p_kernel
	if p_catalog != null:
		_ctx["catalog"] = p_catalog
	_refresh_built_modal_setup(["renovation_modal", "nook_phone", "camera_mode", "settings_modal"])


func is_tabletop_modal_open() -> bool:
	return _tabletop_modal != null and is_instance_valid(_tabletop_modal) and bool(_tabletop_modal.get("is_open"))


func is_title_screen_open() -> bool:
	return _title_screen != null and is_instance_valid(_title_screen) and bool(_title_screen.get("is_open"))


func is_any_modal_open() -> bool:
	if is_title_screen_open():
		return true
	if _character_studio != null and _character_studio.visible:
		return true
	if is_tabletop_modal_open():
		return true
	for k in _modals.keys():
		if k == "terraforming_bar":
			continue
		if is_modal_open(k):
			return true
	return false


func is_modal_blocking() -> bool:
	return is_any_modal_open()


func is_input_blocked() -> bool:
	return (context_menu != null and context_menu.is_open) or _has_blocking_overlay()


func _has_blocking_overlay() -> bool:
	return _room_wipe_active or is_any_modal_open() or (dialogue != null and dialogue.is_open) or (_desktop_confirm_overlay != null and is_instance_valid(_desktop_confirm_overlay) and bool(_desktop_confirm_overlay.get("is_open")))


func can_pan_with_context_menu() -> bool:
	return context_menu != null and context_menu.is_action_menu_open() and not _has_blocking_overlay()


func is_autonomy_interrupting() -> bool:
	## R2-E: PURE OBSERVATION panels (NookPhone, Daily Book, Partner Panel, companion chat,
	## passport, profile editor, critterpedia, map) must NEVER interrupt an ALREADY-ACTIVE
	## hero_life activity (reading / sitting / resting / walking). `is_autonomy_blocked()` still
	## blocks STARTING a new autonomous activity and `is_input_blocked()` still blocks world input.
	if (dialogue != null and dialogue.is_open) or (context_menu != null and context_menu.is_open):
		return true
	if _character_studio != null and _character_studio.visible:
		return true
	if is_tabletop_modal_open():
		return true
	for k in _modals.keys():
		if k in OBSERVATION_MODALS or k == "terraforming_bar":
			continue
		if is_modal_open(k):
			return true
	return false


func is_autonomy_blocked() -> bool:
	## Companion chat is a pure observation/conversation overlay: it blocks world clicks
	## while intentionally allowing hero_life autonomous life to continue uninterrupted.
	if (dialogue != null and dialogue.is_open) or (context_menu != null and context_menu.is_open):
		return true
	if _character_studio != null and _character_studio.visible:
		return true
	if is_tabletop_modal_open():
		return true
	for k in _modals.keys():
		if k=="critterpedia_modal" and _modals[k].reading_journal():
			continue
		## Pure observation panels never block autonomous life: opening them must NEVER interrupt
		## an ongoing reading / sitting / resting / walking activity or stand anyone up.
		if k in ["terraforming_bar", "companion_chat_modal", "villager_modal"]:
			continue
		if is_modal_open(k):
			return true
	return false


func cancel_hero_pointer_gestures() -> void:
	## Called on a control switch: any hovering / mid-gesture world pointer context is dropped.
	if context_menu != null:
		context_menu.clear_hover_hint()
	if hud != null and hud.has_method("close_resident_rail_popover"):
		hud.call("close_resident_rail_popover")


func open_context_menu(screen_pos: Vector2, actions: Array[Dictionary], ticket: Dictionary = {}, world_pos: Vector3 = Vector3.INF) -> void:
	if hud != null and hud.has_method("close_resident_rail_popover"):
		hud.call("close_resident_rail_popover")
	if context_menu == null:
		return
	var project := Callable()
	var game: Node = _ctx.get("game")
	if ticket.is_empty() and world_pos.is_finite() and game != null and game.has_method("_world_to_screen"):
		project = func() -> Vector2: return screen_to_ui(game.call("_world_to_screen", world_pos) as Vector2)
	context_menu.open_at(screen_to_ui(screen_pos), actions, ticket, project)


func close_context_menu() -> void:
	if context_menu != null:
		context_menu.close_menu()


func set_world_hover(screen_pos: Vector2, label: String, icon_name: String = "") -> void:
	if context_menu != null:
		if is_input_blocked() or _hovering_blocking_ui or (hud != null and hud.has_method("is_offscreen_pill_hovered") and bool(hud.call("is_offscreen_pill_hovered"))) or (hud != null and hud.has_method("is_resident_rail_hovered") and bool(hud.call("is_resident_rail_hovered"))):
			context_menu.clear_hover_hint()
		else:
			context_menu.set_hover_hint(screen_to_ui(screen_pos), label, icon_name)


func set_active_world_map(p_tile_map: Variant, is_tour: bool = false, tour_name: String = "") -> void:
	_ctx["active_tile_map"] = p_tile_map
	_ctx["is_tour_map"] = is_tour
	_ctx["tour_island_name"] = tour_name
	if hud != null:
		hud.tile_map = p_tile_map
		hud.rebuild_minimap_texture()
	var mm = _peek_modal("map_modal")
	if mm != null and mm.has_method("set_active_map"):
		mm.call("set_active_map", p_tile_map, is_tour, tour_name)
	var np = _peek_modal("nook_phone")
	if np != null:
		np.tile_map = p_tile_map
		np.harbor_excursion = _ctx.get("harbor_excursion", null)
		np.kernel_ref = _ctx.get("kernel", null)
	var pm = _peek_modal("pocket_modal")
	if pm != null:
		pm.on_harbor_mode = (p_tile_map != null and p_tile_map.has_method("is_harbor_bay") and bool(p_tile_map.call("is_harbor_bay")))
		pm.in_harbor_interior = bool(_ctx.get("in_harbor_interior", false)) and pm.on_harbor_mode
	var cm = _peek_modal("camera_mode")
	if cm != null:
		cm.harbor_excursion = _ctx.get("harbor_excursion", null)
		cm.kernel_ref = _ctx.get("kernel", null)
	_sync_modal_3d_pause_state()


func _sync_pocket_modal_context(pm: Variant) -> void:
	if pm == null or not is_instance_valid(pm):
		return
	var atm_p: Variant = _ctx.get("active_tile_map", _ctx.get("tile_map"))
	pm.on_harbor_mode = (atm_p != null and atm_p.has_method("is_harbor_bay") and bool(atm_p.call("is_harbor_bay")))
	var k_ref: Variant = _ctx.get("kernel", null)
	var is_in := false
	var is_sw := false
	if k_ref != null and is_instance_valid(k_ref):
		var stg: Variant = k_ref.get("_interior_stage")
		is_in = (stg != null and is_instance_valid(stg) and bool(stg.get("is_active")))
		var sws: Variant = k_ref.get("swim_state")
		is_sw = (sws != null and sws.has_method("is_in_water") and bool(sws.call("is_in_water")))
	pm.in_interior = is_in
	pm.is_swimming = is_sw
	pm.in_harbor_interior = (bool(_ctx.get("in_harbor_interior", false)) or is_in) and pm.on_harbor_mode
	if k_ref != null and is_instance_valid(k_ref) and k_ref.has_method("get_resident_pockets") and k_ref.has_method("get_resident_wallet"):
		var bcid := String(pm.get("bound_cid")) if not String(pm.get("bound_cid")).is_empty() else "clover"
		var bpk: Variant = k_ref.call("get_resident_pockets", bcid)
		var bwl: Variant = k_ref.call("get_resident_wallet", bcid)
		if bpk != null:
			pm.pockets = bpk
		if bwl != null:
			pm.wallet = bwl


func set_harbor_interior_active(active: bool) -> void:
	_ctx["in_harbor_interior"] = active
	var pm = _peek_modal("pocket_modal")
	if pm != null:
		_sync_pocket_modal_context(pm)
		if pm.is_open:
			pm.queue_redraw()


func close_all_modals(immediate: bool = false) -> void:
	_woodcraft_return_diy_state.clear()
	var prev_imm := IsleMotionScript.force_immediate_close
	if immediate:
		IsleMotionScript.force_immediate_close = true
	if context_menu != null:
		context_menu.close_menu()
		context_menu.clear_hover_hint()
	if _pentatonic_bar != null and is_instance_valid(_pentatonic_bar) and bool(_pentatonic_bar.get("is_active")):
		_pentatonic_bar.call("close_bar")
	if dialogue != null and dialogue.is_open:
		dialogue.close_dialogue("")
	for k in _modals.keys():
		var m = _modals[k]
		if not is_instance_valid(m) or k in ["terraforming_bar", "onboarding_ui"]:
			continue
		if k in ["daily_book", "profile_editor"]:
			if m.visible:
				IsleMotionScript.cancel_motion(m)
				m.hide()
		elif k == "cabin_shelf_tray":
			if m.is_open:
				m.close_tray()
		elif k == "nook_phone":
			if m.is_open:
				m.close_phone(immediate or IsleMotionScript.force_immediate_close)
		elif k == "tool_ring_ui":
			if m.is_open:
				m.close_ring()
		elif k == "camera_mode":
			if m.is_open:
				m.close_mode()
			elif m.has_method("cancel_pending_auto_capture"):
				m.call("cancel_pending_auto_capture", true)
		elif k in ["decor_ui", "outdoor_decor_ui"]:
			if m.is_open:
				m.close_mode()
		elif k == "reactions_ui":
			if m.is_open:
				m.close_wheel()
		elif k == "save_manager_modal":
			if m.is_open and (m.mode != "startup" or bool(m.can_return_to_title)):
				m.close_modal()
		else:
			if m.is_open:
				m.close_modal()
	if _character_studio != null and _character_studio.visible:
		close_character_studio(immediate)
	if is_tabletop_modal_open():
		close_tabletop_modal(immediate)
	IsleMotionScript.force_immediate_close = prev_imm
	_sync_hud_modal_flags()


func _animate_modal_open_if_idle(ctrl: Control, duration_s: float = IsleMotionScript.MODAL_OPEN_DUR_S) -> void:
	if ctrl == null or not is_instance_valid(ctrl):
		return
	if IsleMotionScript.force_immediate_open:
		IsleMotionScript.cancel_motion(ctrl, true, false)
		return
	if IsleMotionScript.is_opening(ctrl):
		var cur_dur := float(ctrl.get_meta("_isle_motion_dur", IsleMotionScript.MODAL_OPEN_DUR_S))
		if is_equal_approx(cur_dur, duration_s):
			return
		IsleMotionScript.cancel_motion(ctrl, true, false)
	IsleMotionScript.animate_modal_open(ctrl, duration_s)


func open_cabin_shelf_tray(
	p_title: String,
	p_department: String,
	p_entries: Array[Dictionary],
	p_anchor_ui: Vector2,
	p_wallet_total: int,
	p_on_buy: Callable = Callable(),
	p_bound_cid: String = "clover",
	p_bound_control_seq: int = -1
) -> void:
	close_all_modals(true)
	cabin_shelf_tray.open_tray(p_title, p_department, p_entries, p_anchor_ui, p_wallet_total, p_on_buy, p_bound_cid, p_bound_control_seq)
	_sync_hud_modal_flags()


func open_commerce_pricing_tray(ctx: Dictionary) -> void:
	close_all_modals(true)
	cabin_shelf_tray.open_commerce_pricing_tray(ctx)
	_sync_hud_modal_flags()


func open_stall_config_tray(ctx: Dictionary) -> void:
	close_all_modals(true)
	cabin_shelf_tray.open_stall_config_tray(ctx)
	_sync_hud_modal_flags()


func open_cabin_ledger(initial_tab: String, data: Dictionary, callbacks: Dictionary = {}) -> void:
	close_all_modals(true)
	cabin_ledger_modal.open_modal(initial_tab, data, callbacks)
	_sync_hud_modal_flags()


func open_photo_album() -> void:
	close_all_modals(true)
	photo_album_modal.open_modal()
	_sync_hud_modal_flags()


func open_almanac() -> void:
	if _ctx.get("kernel") != null and _ctx.kernel.is_visiting_home():
		return
	close_all_modals(true)
	mailbox_modal.open_almanac()
	_animate_modal_open_if_idle(mailbox_modal)
	_sync_hud_modal_flags()


func open_settings(initial_tab: String = "") -> void:
	close_all_modals(true)
	settings_modal.open_modal(initial_tab, not is_title_screen_open())
	_animate_modal_open_if_idle(settings_modal, IsleMotionScript.MODAL_COMPACT_OPEN_DUR_S)
	_sync_hud_modal_flags()


func open_companion_chat() -> void:
	close_all_modals(true)
	var mc_oc: Variant = _resolve_ctx_lazy("maibot_companion", "maibot_companion")
	if mc_oc != null:
		companion_chat_modal.setup(mc_oc)
	companion_chat_modal.open_modal()
	_animate_modal_open_if_idle(companion_chat_modal, IsleMotionScript.MODAL_COMPACT_OPEN_DUR_S)
	_sync_hud_modal_flags()


func open_save_manager_startup(store: Variant, focus_slot_id: String = "", preloaded_slots: Array = [], can_return_to_title: bool = false, initial_sub_mode: String = "slots") -> void:
	close_all_modals(true)
	var ob = _peek_modal("onboarding_ui")
	if ob != null and ob.visible:
		ob.close_ui()
	set_startup_mode(true)
	set_startup_save_store(store)
	if not can_return_to_title:
		close_title_screen()
	elif is_title_screen_open():
		_title_screen.call("set_overlay_covered", true)
	save_manager_modal.setup(store)
	save_manager_modal.open_startup(focus_slot_id, preloaded_slots, can_return_to_title, initial_sub_mode)
	_sync_hud_modal_flags()


func open_title_screen(store: Variant, focus_slot_id: String = "", skip_boot: bool = false, preloaded_slots: Array = [], world_ready: bool = true) -> void:
	_ensure_built()
	close_all_modals(true)
	var ob = _peek_modal("onboarding_ui")
	if ob != null and ob.visible:
		ob.close_ui()
	set_startup_mode(true)
	set_startup_save_store(store)
	var fixed_slots: Array = []
	if not preloaded_slots.is_empty():
		fixed_slots = preloaded_slots
	elif store != null and store.has_meta(&"_mv_staged_fixed_slots"):
		var raw_st: Variant = store.get_meta(&"_mv_staged_fixed_slots")
		store.remove_meta(&"_mv_staged_fixed_slots")
		if raw_st is Array:
			fixed_slots = raw_st as Array
	if fixed_slots.is_empty() and store != null and store.has_method("list_fixed_slots"):
		fixed_slots = store.call("list_fixed_slots") as Array
	var ts := title_screen
	if ts != null:
		ts.call("open_title", fixed_slots, focus_slot_id, skip_boot, world_ready)
	_sync_hud_modal_flags()


func close_title_screen() -> void:
	if _title_screen != null and is_instance_valid(_title_screen) and bool(_title_screen.get("is_open")):
		_title_screen.call("close_title")
	_sync_hud_modal_flags()


func _ensure_title_screen() -> Control:
	_ensure_built()
	if _title_screen != null and is_instance_valid(_title_screen):
		return _title_screen
	var sc: Script = load("res://scripts/isle/ui/isle_title_screen.gd") as Script
	if sc == null:
		return null
	_title_screen = sc.new() as Control
	_title_screen.name = "IsleTitleScreen"
	if ui_sub_viewport != null:
		ui_sub_viewport.add_child(_title_screen)
		_reorder_ui_layers()
	_apply_ctrl_rect(_title_screen, ui_viewport_size)
	_title_screen.continue_slot_requested.connect(func(sid: String) -> void: save_enter_slot_requested.emit(sid))
	_title_screen.recover_slot_requested.connect(func(sid: String) -> void:
		var st_ref: Variant = _ctx.get("title_save_store", null)
		open_save_manager_startup(st_ref, sid, _title_screen.get("slots") as Array, true, "slots")
	)
	_title_screen.new_homestead_requested.connect(func() -> void: save_create_new_slot_requested.emit())
	_title_screen.open_saves_requested.connect(func(focus_sid: String, init_sub: String) -> void:
		var st_ref: Variant = _ctx.get("title_save_store", null)
		open_save_manager_startup(st_ref, focus_sid, _title_screen.get("slots") as Array, true, init_sub)
	)
	_title_screen.open_settings_requested.connect(func() -> void:
		if is_title_screen_open():
			_title_screen.call("set_overlay_covered", true)
		open_settings()
	)
	_title_screen.quit_requested.connect(func() -> void: title_quit_requested.emit())
	return _title_screen


func open_save_manager_ingame(store: Variant, active_slot: String, read_only: bool, recovered_backup: bool, live_world_getter: Callable = Callable(), is_volatile: bool = false) -> void:
	close_all_modals(true)
	save_manager_modal.setup(store)
	save_manager_modal.open_ingame(active_slot, read_only, recovered_backup, live_world_getter, is_volatile)
	_sync_hud_modal_flags()


func _is_player_resting() -> bool:
	var k_ref: Variant = _ctx.get("kernel", null)
	if k_ref != null and is_instance_valid(k_ref):
		var ctl := String(k_ref.get("controlled_cid")).strip_edges().to_lower()
		if not ctl.is_empty() and ctl != "clover" and k_ref.has_method("get_resident_body"):
			var bd: Variant = k_ref.call("get_resident_body", ctl)
			return bd != null and String(bd.mode) != "awake"
	return hud != null and hud.villagers != null and bool(hud.villagers.get("manager_only")) and hud.villagers.life != null and String(hud.villagers.life.mode) != "awake"


func _bind_outdoor_decor_context(target_odu: Variant = null) -> void:
	var odu: Variant = target_odu if target_odu != null else outdoor_decor_ui
	if odu == null:
		return
	var k_ref: Variant = _ctx.get("kernel", null)
	odu.kernel = k_ref
	if k_ref == null or not is_instance_valid(k_ref):
		odu.home = _ctx.get("home")
		return
	var on_away: bool = (k_ref.has_method("is_on_harbor") and bool(k_ref.call("is_on_harbor"))) or (k_ref.has_method("is_visiting_home") and bool(k_ref.call("is_visiting_home")))
	var visiting: bool = k_ref.has_method("is_visiting_home") and bool(k_ref.call("is_visiting_home"))
	var eff_cid := "clover"
	if on_away and k_ref.has_method("get_traveler_cid"):
		eff_cid = String(k_ref.call("get_traveler_cid")).strip_edges().to_lower()
	else:
		var ctl_od := String(k_ref.get("controlled_cid")).strip_edges().to_lower()
		if not ctl_od.is_empty() and k_ref.has_method("is_playable_resident") and bool(k_ref.call("is_playable_resident", ctl_od)):
			eff_cid = ctl_od
	if eff_cid.is_empty():
		eff_cid = "clover"
	if k_ref.has_method("get_resident_pockets"):
		var pk_od: Variant = k_ref.call("get_resident_pockets", eff_cid)
		if pk_od != null:
			odu.pockets = pk_od
	if visiting:
		odu.home = k_ref.get("home")
	elif k_ref.has_method("get_resident_home"):
		var h_od: Variant = k_ref.call("get_resident_home", eff_cid)
		odu.home = h_od if h_od != null else k_ref.get("home")
	else:
		odu.home = k_ref.get("home")
	if k_ref.has_method("get_resident_actor"):
		var act_od: Variant = k_ref.call("get_resident_actor", eff_cid)
		if act_od != null and is_instance_valid(act_od):
			odu.player_actor = act_od


func open_outdoor_workbench() -> void:
	var kernel = _ctx_valid_obj("kernel")
	var guest_full: bool = kernel != null and kernel.has_method("is_visiting_home") and bool(kernel.call("is_visiting_home")) and kernel.home_visit != null and String(kernel.home_visit.tier) == "full" and bool(kernel.home_visit.ready)
	var in_interior: bool = kernel != null and kernel.has_method("is_interior_active") and bool(kernel.call("is_interior_active"))
	if kernel == null or (kernel.is_away_from_main_island() and not guest_full) or _is_player_resting() or in_interior:
		return
	close_all_modals(true)
	_bind_outdoor_decor_context()
	outdoor_decor_ui.open_workbench()
	_sync_hud_modal_flags()


func open_outdoor_decor_place(slot_idx: int, item_id: String, variant: String = "") -> void:
	if _is_player_resting():
		show_toast("需先起身")
		return
	close_all_modals(true)
	_bind_outdoor_decor_context()
	outdoor_decor_ui.begin_place_from_pocket(slot_idx, item_id, variant)
	_sync_hud_modal_flags()


func open_outdoor_decor_edit(pid: String) -> void:
	if _is_player_resting():
		show_toast("需先起身")
		return
	close_all_modals(true)
	_bind_outdoor_decor_context()
	outdoor_decor_ui.begin_edit_existing(pid)
	_sync_hud_modal_flags()


func open_character_studio(maker: Variant, initial_recipe: Dictionary, display_name: String, keep_onboarding_open: bool = false, wardrobe_access: Variant = null, source_tag: String = "", allow_full_wardrobe: bool = false) -> void:
	if not keep_onboarding_open:
		close_all_modals(true)
	if character_studio != null and character_studio.has_method("begin_isle_player"):
		var vs := ui_viewport_size if (ui_viewport_size.x >= 10.0 and ui_viewport_size.y >= 10.0) else (get_ui_viewport().get_visible_rect().size if get_ui_viewport() != null else Vector2(660.0, 414.0))
		if vs.x >= 10.0 and vs.y >= 10.0 and character_studio.has_method("adapt_to_viewport"):
			character_studio.call("adapt_to_viewport", vs)
		character_studio.call("begin_isle_player", maker, initial_recipe, display_name, wardrobe_access != null, wardrobe_access if wardrobe_access != null else {}, source_tag, allow_full_wardrobe)
		IsleMotionScript.animate_modal_open(character_studio, IsleMotionScript.MODAL_OPEN_DUR_S)
	_sync_hud_modal_flags()


func close_character_studio(immediate: bool = false) -> void:
	if _character_studio != null and _character_studio.visible:
		if immediate or IsleMotionScript.force_immediate_close:
			IsleMotionScript.cancel_motion(_character_studio, true)
			_character_studio.hide()
			_clear_studio_thumb_cache()
			_sync_hud_modal_flags()
		else:
			if String(_character_studio.get_meta("_isle_motion_dir", "")) == "close":
				return
			IsleMotionScript.animate_modal_close(_character_studio, func() -> void:
				_clear_studio_thumb_cache()
				_sync_hud_modal_flags()
			)
			_sync_modal_3d_pause_state()
		return
	if _character_studio != null and is_instance_valid(_character_studio):
		IsleMotionScript.cancel_motion(_character_studio, true, false)
	_clear_studio_thumb_cache()
	_sync_hud_modal_flags()


func open_event_modal(p_event_id: String = "", p_subtab: int = 0) -> void:
	close_all_modals(true)
	event_modal.open_modal(p_event_id, p_subtab)
	_sync_hud_modal_flags()


func open_cafe(_initial_mode: String = "dine_in") -> void:
	pass


var _terraform_toggle_immediate: bool = false


func sync_terraforming_bar(active: bool, target_ok: bool = true) -> void:
	var use_imm := _terraform_toggle_immediate
	_terraform_toggle_immediate = false
	if not active and not has_modal_built("terraforming_bar"):
		return
	var want_active := active and not is_any_modal_open() and (dialogue == null or not dialogue.is_open)
	if hud != null:
		terraforming_bar.set_roof_cutaway_active(hud.roof_cutaway_active)
	terraforming_bar.set_bar_state(want_active, target_ok, use_imm)


func open_concert(_p_mode: String = "live_concert") -> void:
	pass


func open_tailor(p_mode: String = "wardrobe", p_base_recipe: Dictionary = {}) -> void:
	if p_mode == "shop":
		return
	close_all_modals(true)
	_apply_modal_setup("tailor_modal", tailor_modal)
	var k_ref_t: Variant = _ctx.get("kernel", null)
	if k_ref_t != null and is_instance_valid(k_ref_t) and k_ref_t.has_method("get_resident_closet"):
		var ctl_t := String(k_ref_t.get("controlled_cid")).strip_edges().to_lower()
		if not ctl_t.is_empty():
			var cl_t: Variant = k_ref_t.call("get_resident_closet", ctl_t)
			if cl_t != null:
				tailor_modal.closet = cl_t
	tailor_modal.open_modal("wardrobe", p_base_recipe)
	_sync_hud_modal_flags()


func open_boutique_fitting(p_base_recipe: Dictionary, p_stock_map: Dictionary, p_wallet_total: int = -1, p_initial_garment: String = "", p_initial_dye: int = -1) -> void:
	close_all_modals(true)
	_apply_modal_setup("tailor_modal", tailor_modal)
	tailor_modal.open_boutique_fitting(p_base_recipe, p_stock_map, p_wallet_total, p_initial_garment, p_initial_dye)
	_sync_hud_modal_flags()


func open_design_studio(p_base_recipe: Dictionary = {}) -> void:
	close_all_modals(true)
	design_modal.open_modal(p_base_recipe)
	_sync_hud_modal_flags()


func open_visitor(_p_visitor_id: String, _p_native_fruit: String = "fruit_apple") -> void:
	pass


func open_town_hall(tab: String = "tune") -> void:
	close_all_modals(true)
	town_hall_modal.open_modal(tab)
	_animate_modal_open_if_idle(town_hall_modal, IsleMotionScript.MODAL_OPEN_DUR_S)
	_sync_hud_modal_flags()


func toggle_reactions(instant_close_only: bool = false) -> void:
	if is_modal_open("onboarding_ui") or dialogue.is_open:
		return
	if _is_player_resting():
		show_toast("需先起身")
		return
	if is_modal_open("reactions_ui"):
		reactions_ui.close_wheel(instant_close_only)
	else:
		close_all_modals(true)
		reactions_ui.open_wheel(false)
	_sync_hud_modal_flags()


func open_villagers(focus_vid: String = "") -> void:
	close_all_modals(true)
	villager_modal.open_modal(focus_vid)
	_animate_modal_open_if_idle(villager_modal, IsleMotionScript.MODAL_OPEN_DUR_S)
	_sync_hud_modal_flags()


func open_gift_picker(vid: String, disp_name: String) -> void:
	## R3-12: opening the gift picker is a HERO-PERSONAL player UI entry point. Refuse it UPFRONT
	## (never open-then-immediately-close) unless the player currently controls Clover.
	var k_ref: Variant = _ctx.get("kernel", null)
	if k_ref != null and is_instance_valid(k_ref) and k_ref.has_method("get_controlled_cid"):
		if String(k_ref.call("get_controlled_cid")) != "clover":
			show_toast("请先切回操控主角")
			return
	close_all_modals(true)
	gift_picker_modal.open_for_villager(vid, disp_name)
	gift_picker_opened.emit(vid)
	if gift_picker_modal.is_open:
		_animate_modal_open_if_idle(gift_picker_modal, IsleMotionScript.MODAL_COMPACT_OPEN_DUR_S)
	_sync_hud_modal_flags()


func set_harbor_excursion(p_harbor: Variant) -> void:
	_ctx["harbor_excursion"] = p_harbor
	_refresh_built_modal_setup(["airport_modal", "nook_phone", "camera_mode", "pocket_modal"])


func open_airport() -> void:
	close_all_modals(true)
	if airport_modal.has_method("set_expedition_context"):
		airport_modal.call("set_expedition_context", _ctx.get("tile_map"), _ctx.get("clock"), int(_ctx.get("world_seed", 0)))
	if airport_modal.has_method("set_harbor_context"):
		airport_modal.call("set_harbor_context", _ctx.get("nook_stop"), _resolve_ctx_lazy("harbor_excursion", "harbor_excursion"), _ctx.get("home"), _ctx.get("wallet"))
	airport_modal.home_visit = _ctx.kernel.home_visit if _ctx.get("kernel") != null else null
	airport_modal.open_modal()
	_animate_modal_open_if_idle(airport_modal, IsleMotionScript.MODAL_OPEN_DUR_S)
	_sync_hud_modal_flags()


func _resolve_active_home_for_ui() -> Variant:
	var k_ref: Variant = _ctx.get("kernel", null)
	if k_ref != null:
		if k_ref.has_method("is_interior_active") and bool(k_ref.call("is_interior_active")) and k_ref.has_method("get_active_stage_home"):
			var stg_h: Variant = k_ref.call("get_active_stage_home")
			if stg_h != null:
				return stg_h
		if k_ref.has_method("get_resident_home"):
			var eff_cid := String(k_ref.get("controlled_cid")).strip_edges().to_lower()
			if eff_cid.is_empty():
				eff_cid = "clover"
			var rh: Variant = k_ref.call("get_resident_home", eff_cid)
			if rh != null:
				return rh
	return _ctx.get("home")


func open_decor_mode() -> void:
	if _is_player_resting():
		show_toast("需先起身")
		return
	var k_ref: Variant = _ctx.get("kernel", null)
	var target_h: Variant = _resolve_active_home_for_ui()
	var actor_cid := "clover"
	if k_ref != null and target_h != null:
		var is_guest_vis: bool = k_ref.has_method("is_visiting_home") and bool(k_ref.call("is_visiting_home"))
		if k_ref.has_method("get_controlled_cid"):
			actor_cid = String(k_ref.call("get_controlled_cid")).strip_edges().to_lower()
		if actor_cid.is_empty():
			show_toast("当前无人受控")
			return
		if not is_guest_vis and k_ref.has_method("is_controlled_resident_on_active_stage") and not bool(k_ref.call("is_controlled_resident_on_active_stage")):
			show_toast("当前仅在观望他人房间")
			return
		if not is_guest_vis and k_ref.has_method("can_actor_manage_home"):
			var thid := String(target_h.get("bound_home_id")) if target_h.get("bound_home_id") != null else "home_clover"
			if not bool(k_ref.call("can_actor_manage_home", actor_cid, thid)):
				show_toast("非本屋居民，无法布置他人住宅")
				return
	close_all_modals(true)
	decor_ui.kernel = k_ref
	decor_ui.home = target_h
	if k_ref != null and k_ref.has_method("get_resident_pockets"):
		var pk_d: Variant = k_ref.call("get_resident_pockets", actor_cid)
		if pk_d != null:
			decor_ui.pockets = pk_d
	if k_ref != null and k_ref.has_method("get_resident_actor"):
		var act_d: Variant = k_ref.call("get_resident_actor", actor_cid)
		if act_d != null:
			decor_ui.player_actor = act_d
	decor_ui.open_mode()
	_sync_hud_modal_flags()


func prepare_camera_mode_for_auto_capture(on_harbor_outdoors: bool, on_stage: bool, cue_cooldown_s: float = 0.0) -> Variant:
	var cm = camera_mode
	if cm == null:
		return null
	if cm.has_method("bind_scene_refs"):
		cm.call("bind_scene_refs", _ctx.get("actor"), _ctx.get("world_props"), _ctx.get("stage"))
	if _ctx.has("camera_capture_ctx_fn") and cm.has_method("bind_capture_context"):
		var ccb_a: Variant = _ctx.get("camera_capture_ctx_fn")
		if ccb_a is Callable and (ccb_a as Callable).is_valid():
			cm.call("bind_capture_context", ccb_a)
	if cm.has_method("set_harbor_photo_context"):
		cm.call("set_harbor_photo_context", on_harbor_outdoors, on_stage, cue_cooldown_s)
	return cm


func open_camera_mode() -> void:
	close_all_modals(true)
	if camera_mode.has_method("bind_scene_refs"):
		camera_mode.call("bind_scene_refs", _ctx.get("actor"), _ctx.get("world_props"), _ctx.get("stage"))
	if _ctx.has("camera_capture_ctx_fn") and camera_mode.has_method("bind_capture_context"):
		var ccb_o: Variant = _ctx.get("camera_capture_ctx_fn")
		if ccb_o is Callable and (ccb_o as Callable).is_valid():
			camera_mode.call("bind_capture_context", ccb_o)
	var k_ref: Variant = _ctx.get("kernel", null)
	if k_ref != null and camera_mode.has_method("set_harbor_photo_context"):
		var on_hb_out: bool = (k_ref.has_method("is_on_harbor") and bool(k_ref.call("is_on_harbor"))) and not (k_ref.has_method("is_in_harbor_cafe") and bool(k_ref.call("is_in_harbor_cafe")))
		var on_stg: bool = on_hb_out and k_ref.has_method("is_on_harbor_photo_stage") and bool(k_ref.call("is_on_harbor_photo_stage"))
		var cd_s: float = float(k_ref.get("_harbor_photo_cue_cooldown_s")) if k_ref.get("_harbor_photo_cue_cooldown_s") != null else 0.0
		camera_mode.call("set_harbor_photo_context", on_hb_out, on_stg, cd_s)
	camera_mode.open_mode()
	_sync_hud_modal_flags()


func open_shop(_tab: String = "buy", _dropoff: bool = false, _nat_fruit: String = "fruit_apple", _cabinet: Dictionary = {}) -> void:
	pass


func open_nook_stop(tab: String = "abd") -> void:
	close_all_modals(true)
	nook_stop_modal.open_modal(tab)
	_animate_modal_open_if_idle(nook_stop_modal)
	_sync_hud_modal_flags()


func open_home(tab: String = "storage", home_id: String = "") -> void:
	var k_ref: Variant = _ctx.get("kernel", null)
	var target_h: Variant = null
	var req_hid := home_id.strip_edges()
	if not req_hid.is_empty() and k_ref != null and k_ref.has_method("get_home_by_id"):
		target_h = k_ref.call("get_home_by_id", req_hid)
	if target_h == null:
		target_h = _resolve_active_home_for_ui()
	var want_tab := tab if tab in ["storage", "fridge", "upgrade"] else "storage"
	var actor_cid := "clover"
	if k_ref != null:
		if k_ref.has_method("get_controlled_cid"):
			actor_cid = String(k_ref.call("get_controlled_cid")).strip_edges().to_lower()
		if actor_cid.is_empty():
			show_toast("当前无人受控")
			return
		if want_tab in ["storage", "fridge"]:
			if k_ref.has_method("can_actor_access_shared_storage"):
				if not bool(k_ref.call("can_actor_access_shared_storage", actor_cid)):
					show_toast("当前无法使用家园共享储物")
					return
		else:
			if target_h != null and k_ref.has_method("can_actor_manage_home"):
				var thid := String(target_h.get("bound_home_id")) if target_h.get("bound_home_id") != null else "home_clover"
				if not bool(k_ref.call("can_actor_manage_home", actor_cid, thid)):
					show_toast("非本屋居民，无法改建他人住宅")
					return
	close_all_modals(true)
	if target_h != null:
		home_modal.home = target_h
	if home_modal.has_method("set_shared_context"):
		home_modal.call("set_shared_context", k_ref, k_ref.get("homes") if k_ref != null else null, k_ref.get("residents") if k_ref != null else null, actor_cid)
	if k_ref != null and k_ref.has_method("get_resident_pockets"):
		var pk_h: Variant = k_ref.call("get_resident_pockets", actor_cid)
		if pk_h != null:
			home_modal.pockets = pk_h
	if k_ref != null and k_ref.has_method("get_resident_wallet"):
		var wl_h: Variant = k_ref.call("get_resident_wallet", actor_cid)
		if wl_h != null:
			home_modal.wallet = wl_h
	home_modal.open_modal(want_tab)
	_animate_modal_open_if_idle(home_modal)
	_sync_hud_modal_flags()


func open_renovation(tab: String = "structure", home_id: String = "") -> void:
	var k_ref: Variant = _ctx.get("kernel", null)
	var eff_hid := home_id.strip_edges()
	if eff_hid.is_empty():
		var target_h: Variant = _resolve_active_home_for_ui()
		if target_h != null and target_h.get("bound_home_id") != null:
			eff_hid = String(target_h.get("bound_home_id")).strip_edges()
	if eff_hid.is_empty():
		eff_hid = "home_clover"
	if k_ref != null:
		var actor_cid := String(k_ref.call("get_controlled_cid")).strip_edges().to_lower() if k_ref.has_method("get_controlled_cid") else "clover"
		if actor_cid.is_empty():
			show_toast("当前无人受控")
			return
		if k_ref.has_method("can_actor_manage_home") and not bool(k_ref.call("can_actor_manage_home", actor_cid, eff_hid)):
			show_toast("非本屋居民，无法改建他人住宅")
			return
	close_all_modals(true)
	renovation_modal.open_modal(tab, eff_hid)
	_animate_modal_open_if_idle(renovation_modal)
	_sync_hud_modal_flags()


func open_renovation_modal(tab: String = "structure", home_id: String = "") -> void:
	open_renovation(tab, home_id)


func open_street_facade_remodel(placement_id: String) -> void:
	close_all_modals(true)
	renovation_modal.open_for_street_building(_ctx.get("kernel"), placement_id)
	if renovation_modal.is_open:
		_animate_modal_open_if_idle(renovation_modal)
	_sync_hud_modal_flags()


func open_bulletin() -> void:
	close_all_modals(true)
	mailbox_modal.open_bulletin(_ctx.kernel.home_visit)
	_animate_modal_open_if_idle(mailbox_modal)
	_sync_hud_modal_flags()


func open_mailbox() -> void:
	if _ctx.get("kernel") != null and _ctx.kernel.is_visiting_home():
		return
	close_all_modals(true)
	mailbox_modal.open_modal()
	_animate_modal_open_if_idle(mailbox_modal)
	_sync_hud_modal_flags()


func toggle_tool_ring(instant_close_only: bool = false) -> void:
	if is_modal_open("onboarding_ui") or dialogue.is_open:
		return
	if _is_player_resting() and not is_modal_open("tool_ring_ui"):
		show_toast("需先起身")
		return
	if is_modal_open("tool_ring_ui"):
		tool_ring_ui.close_ring(instant_close_only)
	else:
		close_all_modals(true)
		var ik: Variant = _ctx.get("kernel", null)
		if ik != null and is_instance_valid(ik) and ik.has_method("get_resident_pockets") and ik.has_method("get_resident_tool_ring"):
			var tr_cid := "clover"
			if (ik.has_method("is_on_harbor") and bool(ik.call("is_on_harbor"))) or (ik.has_method("is_visiting_home") and bool(ik.call("is_visiting_home"))):
				tr_cid = String(ik.call("get_traveler_cid")) if ik.has_method("get_traveler_cid") else "clover"
			elif ik.has_method("is_playable_resident"):
				var ctl_tr := String(ik.get("controlled_cid")).strip_edges().to_lower()
				if bool(ik.call("is_playable_resident", ctl_tr)):
					tr_cid = ctl_tr
			tool_ring_ui.setup(_ctx.get("db"), ik.call("get_resident_pockets", tr_cid), ik.call("get_resident_tool_ring", tr_cid), _ctx.get("thumb_baker"))
		tool_ring_ui.open_ring(false)
	_sync_hud_modal_flags()


func open_diy(at_workbench: bool = true, initial_tab: String = "", station_mode: String = "") -> void:
	var k_ref: Variant = _ctx.get("kernel", null)
	var ctl := "clover"
	if k_ref != null and is_instance_valid(k_ref):
		ctl = String(k_ref.get("controlled_cid")).strip_edges().to_lower()
		if ctl.is_empty():
			return
		var diy_blk := ""
		if k_ref.has_method("get_resident_diy_block_reason"):
			diy_blk = String(k_ref.call("get_resident_diy_block_reason", ctl))
		elif ctl == "clover" and _is_player_resting():
			diy_blk = "需先起身"
		if not diy_blk.is_empty():
			show_toast(diy_blk)
			ValleyPocketUiTheme.play_sfx("deny", self)
			return
	var eff_st := station_mode if not station_mode.is_empty() else ("workbench" if at_workbench else "book")
	if not ctl.is_empty() and initial_tab.strip_edges() in ["custom", "customize", "woodcraft"] and eff_st != "stove":
		open_woodcraft_studio(at_workbench, eff_st)
		return
	close_all_modals(true)
	var pk_bind: Variant = k_ref.call("get_resident_pockets", ctl) if (k_ref != null and is_instance_valid(k_ref) and k_ref.has_method("get_resident_pockets")) else _ctx.get("pockets", null)
	var r_name := ""
	var ctl_seq := -1
	var h_bind: Variant = _ctx.get("home", null)
	if k_ref != null and is_instance_valid(k_ref):
		if k_ref.get("control_switch_seq") != null:
			ctl_seq = int(k_ref.get("control_switch_seq"))
		if k_ref.has_method("get_resident_display_name"):
			r_name = String(k_ref.call("get_resident_display_name", ctl))
		if k_ref.has_method("get_shared_homes_for_materials"):
			h_bind = k_ref.call("get_shared_homes_for_materials", ctl)
		elif k_ref.has_method("get_resident_home"):
			h_bind = k_ref.call("get_resident_home", ctl)
		elif k_ref.has_method("get_resident_home_id"):
			var hid := String(k_ref.call("get_resident_home_id", ctl))
			h_bind = k_ref.get("home") if hid == "home_clover" else null
	if pk_bind != null and diy_modal.has_method("open_modal_for"):
		diy_modal.open_modal_for(ctl, pk_bind, r_name, ctl_seq, h_bind, at_workbench, initial_tab, station_mode)
	else:
		diy_modal.open_modal(at_workbench, initial_tab, station_mode)
	_animate_modal_open_if_idle(diy_modal)
	_sync_hud_modal_flags()


func open_woodcraft_studio(at_workbench: bool = true, station_mode: String = "workbench", return_diy_state: Dictionary = {}) -> void:
	close_all_modals(true)
	_woodcraft_return_diy_state = return_diy_state.duplicate(true)
	_apply_modal_setup("woodcraft_studio_modal", woodcraft_studio_modal)
	var k_ref_w: Variant = _ctx.get("kernel", null)
	if k_ref_w != null and is_instance_valid(k_ref_w) and k_ref_w.has_method("get_resident_pockets"):
		var ctl_w := String(k_ref_w.get("controlled_cid")).strip_edges().to_lower()
		if not ctl_w.is_empty():
			var pk_w: Variant = k_ref_w.call("get_resident_pockets", ctl_w)
			if pk_w != null:
				woodcraft_studio_modal.pockets = pk_w
	woodcraft_studio_modal.open_modal(at_workbench, station_mode)
	_sync_hud_modal_flags()


func open_critterpedia(tab_id: String = "fish") -> void:
	close_all_modals(true)
	critterpedia_modal.open_modal(tab_id)
	_animate_modal_open_if_idle(critterpedia_modal)
	_sync_hud_modal_flags()


func toggle_pockets(via_keyboard: bool = false) -> void:
	if is_modal_open("onboarding_ui") or dialogue.is_open:
		return
	if is_modal_open("pocket_modal"):
		var prev_imm_c := IsleMotionScript.force_immediate_close
		if via_keyboard:
			IsleMotionScript.force_immediate_close = true
		pocket_modal.close_modal()
		IsleMotionScript.force_immediate_close = prev_imm_c
	else:
		var k_ref: Variant = _ctx.get("kernel", null)
		var ctl := "clover"
		if k_ref != null and is_instance_valid(k_ref):
			ctl = String(k_ref.get("controlled_cid")).strip_edges().to_lower()
			if ctl.is_empty():
				return
		close_all_modals(true)
		var pk_bind: Variant = k_ref.call("get_resident_pockets", ctl) if (k_ref != null and is_instance_valid(k_ref) and k_ref.has_method("get_resident_pockets")) else _ctx.get("pockets", null)
		var wl_bind: Variant = k_ref.call("get_resident_wallet", ctl) if (k_ref != null and is_instance_valid(k_ref) and k_ref.has_method("get_resident_wallet")) else _ctx.get("wallet", null)
		var r_name := ""
		var ctl_seq := -1
		if k_ref != null and is_instance_valid(k_ref):
			if k_ref.get("control_switch_seq") != null:
				ctl_seq = int(k_ref.get("control_switch_seq"))
			if k_ref.has_method("get_resident_display_name"):
				r_name = String(k_ref.call("get_resident_display_name", ctl))
			elif ctl == "clover" and k_ref.get("onboarding") != null:
				r_name = String(k_ref.onboarding.player_name)
			elif k_ref.get("db") != null and k_ref.db.has_method("get_npc_name"):
				r_name = String(k_ref.db.call("get_npc_name", ctl))
		var prev_imm_o := IsleMotionScript.force_immediate_open
		if via_keyboard:
			IsleMotionScript.force_immediate_open = true
		if pk_bind != null and wl_bind != null and pocket_modal.has_method("open_modal_for"):
			pocket_modal.bound_cid = ctl
			_sync_pocket_modal_context(pocket_modal)
			pocket_modal.open_modal_for(ctl, pk_bind, wl_bind, r_name, ctl_seq)
		else:
			_sync_pocket_modal_context(pocket_modal)
			pocket_modal.open_modal()
		_animate_modal_open_if_idle(pocket_modal, IsleMotionScript.MODAL_COMPACT_OPEN_DUR_S)
		IsleMotionScript.force_immediate_open = prev_imm_o
	_sync_hud_modal_flags()


func toggle_phone() -> void:
	if is_modal_open("onboarding_ui") or dialogue.is_open:
		return
	if is_modal_open("nook_phone"):
		nook_phone.close_phone()
	else:
		close_all_modals(true)
		nook_phone.open_phone()
	_sync_hud_modal_flags()


func open_miles(initial_tab: String = "") -> void:
	close_all_modals(true)
	miles_modal.open_modal(initial_tab)
	_animate_modal_open_if_idle(miles_modal)
	_sync_hud_modal_flags()


func open_map(via_keyboard: bool = false) -> void:
	if not is_modal_open("outdoor_decor_ui"):
		close_all_modals(true)
	map_modal.kernel_ref = _ctx.get("kernel")
	map_modal.move_to_front()
	var active_tm: Variant = _ctx.get("active_tile_map", _ctx.get("tile_map"))
	if active_tm != null and map_modal.has_method("set_active_map"):
		map_modal.call("set_active_map", active_tm, bool(_ctx.get("is_tour_map", false)), String(_ctx.get("tour_island_name", "")))
	var pc: Vector2i = _player_cell_getter.call() if _player_cell_getter.is_valid() else Vector2i(56, 60)
	var prev_imm_o := IsleMotionScript.force_immediate_open
	if via_keyboard:
		IsleMotionScript.force_immediate_open = true
	map_modal.open_modal(pc)
	_animate_modal_open_if_idle(map_modal)
	IsleMotionScript.force_immediate_open = prev_imm_o
	_sync_hud_modal_flags()


func open_passport() -> void:
	close_all_modals(true)
	_apply_modal_setup("passport_modal", passport_modal)
	passport_modal.open_modal()
	_animate_modal_open_if_idle(passport_modal)
	_sync_hud_modal_flags()


func open_dialogue(pages: Array, on_done: Callable = Callable()) -> void:
	close_all_modals(true)
	dialogue.open_pages(pages, on_done)
	_sync_hud_modal_flags()


func show_toast(msg: String, duration: float = 2.6) -> void:
	hud.show_toast(msg, duration)
	if _harbor_overlay != null and is_instance_valid(_harbor_overlay) and _harbor_overlay.visible:
		_harbor_overlay.queue_redraw()


func clear_toast() -> void:
	if hud != null and hud.has_method("clear_toast"):
		hud.clear_toast()
	if _harbor_overlay != null and is_instance_valid(_harbor_overlay) and _harbor_overlay.visible:
		_harbor_overlay.queue_redraw()


func refresh_all_views() -> void:
	if hud != null:
		hud.rebuild_minimap_texture()
		if hud.has_method("refresh_resident_rail"):
			hud.call("refresh_resident_rail", false)
	for k in _modals.keys():
		var m = _modals[k]
		if not is_instance_valid(m):
			continue
		if k in ["pocket_modal", "miles_modal"]:
			if k == "pocket_modal":
				_sync_pocket_modal_context(m)
			m.refresh()
		elif k == "map_modal":
			if m.is_open:
				m.rebuild_texture()
				m.queue_redraw()
		elif k in ["diy_modal", "woodcraft_studio_modal", "renovation_modal", "decor_ui", "outdoor_decor_ui"]:
			if m.is_open:
				m.refresh()
		elif k == "photo_album_modal":
			if m.is_open:
				m.refresh_photos()
				m.queue_redraw()
		elif k == "terraforming_bar":
			if m.is_active:
				m.queue_redraw()
		elif k in ["daily_book", "profile_editor", "onboarding_ui"]:
			if m.visible:
				m.queue_redraw()
		else:
			if m.is_open:
				m.queue_redraw()
	if is_tabletop_modal_open() and _tabletop_modal.has_method("refresh"):
		_tabletop_modal.call("refresh")


static func _is_reduced_motion() -> bool:
	var ms: Script = IsleMotionScript
	if ms.has_method("is_reduced_motion"):
		return bool(ms.call("is_reduced_motion"))
	return bool(ms.get("reduced_motion"))


func _room_wipe_aspect() -> float:
	var sz := ui_viewport_size
	if (sz.x < 10.0 or sz.y < 10.0) and room_wipe_rect != null and room_wipe_rect.size.x >= 10.0 and room_wipe_rect.size.y >= 10.0:
		sz = room_wipe_rect.size
	return maxf(0.25, sz.x / maxf(1.0, sz.y))


func _sync_room_wipe_aspect() -> float:
	var asp := _room_wipe_aspect()
	if _room_wipe_mat != null:
		_room_wipe_mat.set_shader_parameter("aspect", asp)
	return asp


func _set_room_wipe_iris_mode(mode_v: float) -> void:
	_room_wipe_iris_mode = mode_v
	if _room_wipe_mat != null:
		_room_wipe_mat.set_shader_parameter("iris_mode", mode_v)


func _set_room_wipe_iris_radius(radius_v: float) -> void:
	_room_wipe_iris_radius = radius_v
	if _room_wipe_mat != null:
		_room_wipe_mat.set_shader_parameter("iris_radius", radius_v)


func run_room_transition(swap_cb: Callable) -> void:
	if not swap_cb.is_valid():
		return
	if _desktop_pet_suspended or room_wipe_rect == null or DisplayServer.get_name() == "headless" or not is_inside_tree():
		swap_cb.call()
		return
	if _room_wipe_active and not _room_wipe_swapped:
		# Replace queued swap cleanly instead of running out-of-order synchronously before midpoint!
		_pending_room_swap_cb = swap_cb
		return
	var was_visible := room_wipe_rect.visible
	var prev_mode := _room_wipe_iris_mode
	_room_wipe_active = true
	_room_wipe_swapped = false
	_pending_room_swap_cb = swap_cb
	if is_instance_valid(_room_wipe_tw):
		_room_wipe_tw.kill()
	room_wipe_rect.visible = true
	room_wipe_rect.mouse_filter = Control.MOUSE_FILTER_STOP
	_sync_modal_3d_pause_state()
	var reduced := _is_reduced_motion()
	if not reduced and _room_wipe_mat != null:
		var asp := _sync_room_wipe_aspect()
		var open_r := maxf(1.15, 0.5 * sqrt(asp * asp + 1.0) + 0.06)
		var start_r := clampf(_room_wipe_iris_radius, 0.0, open_r) if (was_visible and prev_mode > 0.5) else open_r
		_set_room_wipe_iris_mode(1.0)
		_set_room_wipe_iris_radius(start_r)
		room_wipe_rect.color = Color(0.18, 0.14, 0.12, 0.95)
		_room_wipe_tw = create_tween()
		_room_wipe_tw.tween_method(_set_room_wipe_iris_radius, start_r, 0.0, 0.15).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)
		_room_wipe_tw.tween_callback(func() -> void:
			_room_wipe_swapped = true
			var cb := _pending_room_swap_cb
			_pending_room_swap_cb = Callable()
			if cb.is_valid():
				cb.call()
		)
		_room_wipe_tw.tween_interval(0.025)
		_room_wipe_tw.tween_method(_set_room_wipe_iris_radius, 0.0, open_r, 0.22).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)
		_room_wipe_tw.tween_callback(func() -> void:
			room_wipe_rect.visible = false
			room_wipe_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
			room_wipe_rect.color.a = 0.0
			_set_room_wipe_iris_radius(open_r)
			_room_wipe_active = false
			_room_wipe_swapped = false
			_sync_modal_3d_pause_state()
		)
	else:
		_set_room_wipe_iris_mode(0.0)
		_set_room_wipe_iris_radius(1.2)
		if (not was_visible) or prev_mode > 0.5 or room_wipe_rect.color.a <= 0.01:
			room_wipe_rect.color = Color(0.18, 0.14, 0.12, 0.0)
		_room_wipe_tw = create_tween()
		_room_wipe_tw.tween_property(room_wipe_rect, "color:a", 0.90, 0.09).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)
		_room_wipe_tw.tween_callback(func() -> void:
			_room_wipe_swapped = true
			var cb := _pending_room_swap_cb
			_pending_room_swap_cb = Callable()
			if cb.is_valid():
				cb.call()
		)
		_room_wipe_tw.tween_property(room_wipe_rect, "color:a", 0.0, 0.15).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)
		_room_wipe_tw.tween_callback(func() -> void:
			room_wipe_rect.visible = false
			room_wipe_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_room_wipe_active = false
			_room_wipe_swapped = false
			_sync_modal_3d_pause_state()
		)


func pulse_room_reveal() -> void:
	if _desktop_pet_suspended or room_wipe_rect == null or DisplayServer.get_name() == "headless" or not is_inside_tree() or _room_wipe_active:
		return
	if is_instance_valid(_room_wipe_tw):
		_room_wipe_tw.kill()
	room_wipe_rect.visible = true
	room_wipe_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sync_modal_3d_pause_state()
	var reduced := _is_reduced_motion()
	if not reduced and _room_wipe_mat != null:
		var asp := _sync_room_wipe_aspect()
		var open_r := maxf(1.15, 0.5 * sqrt(asp * asp + 1.0) + 0.06)
		_set_room_wipe_iris_mode(1.0)
		_set_room_wipe_iris_radius(0.0)
		room_wipe_rect.color = Color(0.18, 0.14, 0.12, 0.94)
		_room_wipe_tw = create_tween()
		_room_wipe_tw.tween_method(_set_room_wipe_iris_radius, 0.0, open_r, 0.22).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)
		_room_wipe_tw.tween_callback(func() -> void:
			room_wipe_rect.visible = false
			room_wipe_rect.color.a = 0.0
			_set_room_wipe_iris_radius(open_r)
			_sync_modal_3d_pause_state()
		)
	else:
		_set_room_wipe_iris_mode(0.0)
		_set_room_wipe_iris_radius(1.2)
		room_wipe_rect.color = Color(0.18, 0.14, 0.12, 0.88)
		_room_wipe_tw = create_tween()
		_room_wipe_tw.tween_property(room_wipe_rect, "color:a", 0.0, 0.16).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)
		_room_wipe_tw.tween_callback(func() -> void:
			room_wipe_rect.visible = false
			_sync_modal_3d_pause_state()
		)


func _resolve_game_host() -> Node:
	var k_v: Variant = _ctx.get("kernel", null)
	if k_v is Node and is_instance_valid(k_v):
		var g_v: Variant = (k_v as Node).get("game")
		if g_v is Node and is_instance_valid(g_v) and (g_v as Node).has_method("set_modal_3d_paused"):
			return g_v as Node
	var p := get_parent()
	if p != null and is_instance_valid(p) and p.has_method("set_modal_3d_paused"):
		return p
	return null


func _should_pause_main_3d_viewport() -> bool:
	if _desktop_pet_suspended or startup_mode or _room_wipe_active:
		return false
	if room_wipe_rect != null and is_instance_valid(room_wipe_rect) and room_wipe_rect.visible:
		return false
	if is_title_screen_open() or is_onboarding_checkin_open():
		return false
	if dialogue != null and is_instance_valid(dialogue) and dialogue.is_open:
		return false
	var k_v: Variant = _ctx.get("kernel", null)
	if k_v is Node and is_instance_valid(k_v):
		if (k_v as Node).has_method("is_multiplayer_active") and bool((k_v as Node).call("is_multiplayer_active")):
			return false
		if bool((k_v as Node).get("_startup_select_mode")):
			return false
	var atm_v: Variant = _ctx.get("active_tile_map", null)
	if atm_v != null and atm_v.has_method("is_harbor_bay") and bool(atm_v.call("is_harbor_bay")):
		return false
	for live_k in MODAL_3D_LIVE_WORLD_GUARDS:
		if is_modal_open(live_k):
			return false
	if is_tabletop_modal_open() and _tabletop_modal.visible and String(_tabletop_modal.get_meta("_isle_motion_dir", "")) != "close":
		return true
	if _character_studio != null and is_instance_valid(_character_studio) and _character_studio.visible and String(_character_studio.get_meta("_isle_motion_dir", "")) != "close":
		return true
	for pk in MODAL_3D_PAUSE_WHITELIST:
		if is_modal_open(pk):
			var pm = _peek_modal(pk)
			if pm is CanvasItem and (pm as CanvasItem).visible and String((pm as Object).get_meta("_isle_motion_dir", "")) != "close":
				return true
	return false


func _sync_modal_3d_pause_state() -> void:
	var game_host := _resolve_game_host()
	if game_host == null:
		return
	game_host.call("set_modal_3d_paused", _should_pause_main_3d_viewport())


func _sync_hud_modal_flags() -> void:
	if hud == null:
		_sync_modal_3d_pause_state()
		return
	var cm_p = _peek_modal("camera_mode")
	var cm_capturing := cm_p != null and bool(cm_p.get("_is_capturing"))
	var cm_polaroid_reveal := cm_p != null and bool(cm_p.get("_polaroid_visible")) and bool(cm_p.get("_polaroid_only_mode"))
	var title_active := is_title_screen_open()
	var startup_sm := is_modal_open("save_manager_modal") and String(save_manager_modal.mode) == "startup"
	hud.modal_blocking = is_any_modal_open()
	hud.dialogue_open = dialogue != null and dialogue.is_open
	hud.visible = (not title_active) and (not startup_sm) and (not cm_capturing) and (not is_modal_open("camera_mode")) and (not is_modal_open("decor_ui")) and (not is_modal_open("outdoor_decor_ui")) and (_character_studio == null or not _character_studio.visible)
	if world_bubble_overlay != null:
		world_bubble_overlay.visible = (not title_active) and (not startup_sm)
	if _harbor_overlay != null and is_instance_valid(_harbor_overlay):
		var sup_hb := cm_capturing or is_any_modal_open() or (dialogue != null and dialogue.is_open) or is_modal_open("camera_mode") or is_modal_open("decor_ui") or is_modal_open("outdoor_decor_ui") or (_character_studio != null and _character_studio.visible) or _desktop_pet_suspended
		_harbor_overlay.call("set_suppressed_by_ui", sup_hb)
		if _harbor_overlay.has_method("set_polaroid_reveal_active"):
			_harbor_overlay.call("set_polaroid_reveal_active", cm_polaroid_reveal)
	hud._layout_controls()
	if hud.has_method("refresh_resident_rail"):
		hud.call("refresh_resident_rail", false)
	hud.queue_redraw()
	_sync_modal_3d_pause_state()


func _play_close_sfx() -> void:
	var ui_theme = load("res://scripts/valley_pocket_ui_theme.gd")
	if ui_theme != null:
		ui_theme.play_sfx("close", self)


func _unhandled_input(event: InputEvent) -> void:
	if _room_wipe_active:
		if get_viewport() != null:
			get_viewport().set_input_as_handled()
		return
	if is_modal_open("critterpedia_modal") and critterpedia_modal.reading_journal() and event is InputEventKey and event.pressed and event.keycode==KEY_ESCAPE:
		critterpedia_modal.close_modal()
		get_viewport().set_input_as_handled()
		return
	if _desktop_pet_suspended or not (event is InputEventKey):
		return
	var ke := event as InputEventKey
	if not ke.pressed or ke.echo:
		return
	if _desktop_confirm_overlay != null and is_instance_valid(_desktop_confirm_overlay) and bool(_desktop_confirm_overlay.get("is_open")):
		if ke.keycode == KEY_ESCAPE:
			_desktop_confirm_overlay.call("reject")
			get_viewport().set_input_as_handled()
		elif ke.keycode == KEY_ENTER or ke.keycode == KEY_KP_ENTER:
			_desktop_confirm_overlay.call("approve")
			get_viewport().set_input_as_handled()
		return
	if is_modal_open("daily_book"):
		if ke.keycode == KEY_ESCAPE:
			IsleMotionScript.cancel_motion(daily_book)
			daily_book.hide()
			get_viewport().set_input_as_handled()
		return
	if is_modal_open("profile_editor"):
		if ke.keycode == KEY_ESCAPE:
			if profile_editor.has_method("close_editor"):
				profile_editor.call("close_editor")
			else:
				IsleMotionScript.cancel_motion(profile_editor)
				profile_editor.hide()
				_play_close_sfx()
			get_viewport().set_input_as_handled()
		return
	if is_harbor_chat_focused() or (_harbor_overlay != null and is_instance_valid(_harbor_overlay) and _harbor_overlay.visible and _harbor_overlay.has_method("is_chat_expanded") and _harbor_overlay.call("is_chat_expanded") == true):
		if ke.keycode == KEY_ESCAPE and _harbor_overlay != null and is_instance_valid(_harbor_overlay):
			_harbor_overlay.call("release_chat_focus")
			get_viewport().set_input_as_handled()
		return
	var ui_vp := get_ui_viewport()
	var focus_ctrl := ui_vp.gui_get_focus_owner() if ui_vp != null else null
	if focus_ctrl == null and get_viewport() != null:
		focus_ctrl = get_viewport().gui_get_focus_owner()
	if focus_ctrl is LineEdit or focus_ctrl is TextEdit:
		if ke.keycode == KEY_ESCAPE and (is_modal_open("companion_chat_modal") or is_modal_open("settings_modal")):
			focus_ctrl.release_focus()
			close_all_modals(true)
			_play_close_sfx()
			get_viewport().set_input_as_handled()
		return
	if is_modal_open("onboarding_ui") or (dialogue != null and dialogue.is_open) or (_character_studio != null and _character_studio.visible) or is_modal_open("save_manager_modal"):
		if ke.keycode == KEY_ESCAPE and _character_studio != null and _character_studio.visible:
			close_character_studio(true)
			get_viewport().set_input_as_handled()
		return
	if is_modal_open("outdoor_decor_ui") and ke.keycode in [KEY_M, KEY_ESCAPE] and (ke.keycode == KEY_M or is_modal_open("map_modal")):
		if is_modal_open("map_modal"):
			var prev_imm_od := IsleMotionScript.force_immediate_close
			IsleMotionScript.force_immediate_close = true
			map_modal.close_modal()
			IsleMotionScript.force_immediate_close = prev_imm_od
		else:
			open_map(true)
		get_viewport().set_input_as_handled()
		return
	var decor_blocking := is_modal_open("decor_ui") or is_modal_open("outdoor_decor_ui") or is_modal_open("camera_mode")
	if decor_blocking:
		return
	if context_menu != null and context_menu.is_open:
		return
	var any_modal := is_any_modal_open()
	if not any_modal and is_modal_open("terraforming_bar") and ke.is_command_or_control_pressed() and ke.keycode in [KEY_Y, KEY_Z]:
		build_command.emit("redo" if ke.keycode == KEY_Y or ke.shift_pressed else "undo")
		get_viewport().set_input_as_handled()
		return
	match ke.keycode:
		KEY_ESCAPE:
			if any_modal:
				var modal_plays_close := is_modal_open("settings_modal")
				close_all_modals(true)
				if not modal_plays_close:
					_play_close_sfx()
				get_viewport().set_input_as_handled()
			elif hud != null and hud.has_method("is_building_place_active") and bool(hud.call("is_building_place_active")):
				hud.cancel_building_place_requested.emit()
				_play_close_sfx()
				get_viewport().set_input_as_handled()
			elif is_modal_open("terraforming_bar"):
				_terraform_toggle_immediate = true
				terraform_exit_requested.emit()
				_terraform_toggle_immediate = false
				_play_close_sfx()
				get_viewport().set_input_as_handled()
			elif is_pentatonic_bar_open():
				close_pentatonic_bar()
				_play_close_sfx()
				get_viewport().set_input_as_handled()
		KEY_B:
			if not any_modal and not hud.in_interior and not ke.is_command_or_control_pressed():
				_terraform_toggle_immediate = true
				build_command.emit("toggle")
				_terraform_toggle_immediate = false
				get_viewport().set_input_as_handled()
		KEY_V:
			if not any_modal and not ke.is_command_or_control_pressed():
				overhead_view_requested.emit()
				get_viewport().set_input_as_handled()
		KEY_U:
			if not any_modal and not hud.in_interior and not ke.is_command_or_control_pressed():
				roof_cutaway_requested.emit()
				get_viewport().set_input_as_handled()
		KEY_TAB, KEY_I:
			if ke.keycode == KEY_TAB and is_modal_open("terraforming_bar") and not any_modal:
				build_command.emit("decor")
				get_viewport().set_input_as_handled()
				return
			if not any_modal or is_modal_open("pocket_modal"):
				toggle_pockets(true)
				get_viewport().set_input_as_handled()
		KEY_C:
			if not any_modal and not ke.is_command_or_control_pressed() and not ke.alt_pressed and not ke.shift_pressed and (hud.onboarding == null or hud.onboarding.phone_unlocked):
				phone_app_requested.emit("camera")
				get_viewport().set_input_as_handled()
		KEY_P:
			if (not any_modal or is_modal_open("nook_phone")) and (hud.onboarding == null or hud.onboarding.phone_unlocked):
				toggle_phone()
				get_viewport().set_input_as_handled()
		KEY_M:
			if (not any_modal or is_modal_open("map_modal")) and (hud.onboarding == null or hud.onboarding.phone_unlocked):
				if is_modal_open("map_modal"):
					var prev_imm_m := IsleMotionScript.force_immediate_close
					IsleMotionScript.force_immediate_close = true
					map_modal.close_modal()
					IsleMotionScript.force_immediate_close = prev_imm_m
				else:
					open_map(true)
				get_viewport().set_input_as_handled()
		KEY_T, KEY_R:
			if ke.keycode == KEY_R and not any_modal and is_modal_open("terraforming_bar"):
				var tb_r: Variant = _peek_modal("terraforming_bar")
				if tb_r != null and tb_r.get("terraforming") != null and String(tb_r.get("terraforming").get("active_mode")) == "voxel":
					build_command.emit("voxel_rotate")
					get_viewport().set_input_as_handled()
					return
			if not any_modal or is_modal_open("tool_ring_ui"):
				toggle_tool_ring(true)
				get_viewport().set_input_as_handled()
		KEY_Z:
			## R2-G.3: a hands-off session (nobody controlled) never opens the reaction picker.
			if not _is_any_resident_controlled():
				return
			if not any_modal or is_modal_open("reactions_ui"):
				toggle_reactions(true)
				get_viewport().set_input_as_handled()
		KEY_H:
			if hud.in_interior and hud.interior_editable and not any_modal and _is_controlled_resident_on_active_stage():
				open_decor_mode()
				get_viewport().set_input_as_handled()
		KEY_L:
			if hud.in_interior and hud.interior_editable and not any_modal and _is_controlled_resident_on_active_stage():
				room_ceiling_light_toggle_requested.emit()
				get_viewport().set_input_as_handled()
		KEY_F, KEY_SPACE:
			if not any_modal and _is_hero_interaction_allowed():
				interact_requested.emit()
			if not any_modal:
				get_viewport().set_input_as_handled()


func _is_hero_interaction_allowed() -> bool:
	## Mirrors the kernel control guard so a keyboard interact never reaches Clover unless the
	## player actually controls her.
	var k: Variant = _ctx.get("kernel")
	if k == null or not is_instance_valid(k):
		return true
	var ctl: Variant = k.get("controlled_cid")
	if ctl == null:
		return true
	return String(ctl) == "clover"


func _is_any_resident_controlled() -> bool:
	## R2-G.3: reactions belong to the CONTROLLED resident; a hands-off session has none.
	var k: Variant = _ctx.get("kernel")
	if k == null or not is_instance_valid(k):
		return true
	var ctl: Variant = k.get("controlled_cid")
	if ctl == null:
		return true
	return not String(ctl).is_empty()


func _is_controlled_resident_on_active_stage() -> bool:
	var k: Variant = _ctx.get("kernel")
	if k == null or not is_instance_valid(k):
		return true
	if k.has_method("is_controlled_resident_on_active_stage"):
		return bool(k.call("is_controlled_resident_on_active_stage"))
	return _is_hero_interaction_allowed()


func _ensure_character_studio() -> Control:
	_ensure_built()
	if _character_studio != null and is_instance_valid(_character_studio):
		return _character_studio
	var sc: Script = load("res://scripts/valley_character_studio.gd") as Script
	if sc == null:
		return null
	var cs_inst: Control = sc.new() as Control
	_character_studio = cs_inst
	cs_inst.name = "IsleCharacterStudio"
	if ui_sub_viewport != null:
		ui_sub_viewport.add_child(cs_inst)
		_reorder_ui_layers()
	_bind_idle_process_gate(cs_inst, true)
	cs_inst.canceled.connect(func() -> void:
		if cs_inst != _character_studio:
			return
		close_character_studio()
	)
	cs_inst.applied.connect(func(rec_d: Dictionary, disp_nm: String, _mk_copy: bool) -> void:
		if cs_inst != _character_studio:
			return
		close_character_studio()
		studio_applied.emit(rec_d, disp_nm)
	)
	if ui_viewport_size.x >= 10.0 and ui_viewport_size.y >= 10.0 and cs_inst.has_method("adapt_to_viewport"):
		cs_inst.call("adapt_to_viewport", ui_viewport_size)
	return cs_inst


func setup_tabletop(p_bridge: Variant, p_player_id: String = "local_player", p_display_name: String = "旅人") -> void:
	_ctx["tabletop_bridge"] = p_bridge
	_ctx["tabletop_player_id"] = p_player_id
	_ctx["tabletop_display_name"] = p_display_name
	if _tabletop_modal != null and is_instance_valid(_tabletop_modal) and _tabletop_modal.has_method("setup"):
		_tabletop_modal.call("setup", _ctx.get("ugc_registry"), p_bridge, _ctx.get("catalog"), _ctx.get("db"), p_player_id, p_display_name)


func _ensure_tabletop_modal() -> Control:
	_ensure_built()
	if _tabletop_modal != null and is_instance_valid(_tabletop_modal):
		return _tabletop_modal
	var sc: Script = load("res://scripts/isle/ui/isle_tabletop_modal.gd") as Script
	if sc == null:
		return null
	_tabletop_modal = sc.new() as Control
	_tabletop_modal.name = "IsleTabletopModal"
	if ui_sub_viewport != null:
		ui_sub_viewport.add_child(_tabletop_modal)
		_reorder_ui_layers()
	_bind_idle_process_gate(_tabletop_modal)
	_tabletop_modal.open_table_requested.connect(func(params: Dictionary) -> void: tabletop_open_requested.emit(params))
	_tabletop_modal.join_table_requested.connect(func(tid: String, role_s: String) -> void: tabletop_join_requested.emit(tid, role_s))
	_tabletop_modal.start_match_requested.connect(func(tid: String) -> void: tabletop_start_requested.emit(tid))
	_tabletop_modal.action_submitted.connect(func(tid: String, act: Dictionary) -> void: tabletop_action_requested.emit(tid, act))
	_tabletop_modal.leave_table_requested.connect(func(tid: String) -> void: tabletop_leave_requested.emit(tid))
	_tabletop_modal.invite_peer_requested.connect(func(tid: String, t_id: String, t_nm: String) -> void: tabletop_invite_requested.emit(tid, t_id, t_nm))
	_tabletop_modal.takeover_requested.connect(func(tid: String, sid: String) -> void: tabletop_takeover_requested.emit(tid, sid))
	_tabletop_modal.box_save_requested.connect(func(sm: String, pbid: String, dbox: Dictionary) -> void: tabletop_box_save_requested.emit(sm, pbid, dbox))
	_tabletop_modal.box_copy_requested.connect(func(sbid: String) -> void: tabletop_box_copy_requested.emit(sbid))
	_tabletop_modal.box_take_to_pocket_requested.connect(func(bid: String) -> void: tabletop_box_take_to_pocket_requested.emit(bid))
	_tabletop_modal.ensure_starter_requested.connect(func() -> void: tabletop_ensure_starter_requested.emit())
	_tabletop_modal.closed.connect(func() -> void:
		_sync_hud_modal_flags()
		tabletop_modal_closed.emit()
	)
	if _tabletop_modal.has_method("setup"):
		_tabletop_modal.call(
			"setup",
			_ctx.get("ugc_registry"),
			_resolve_ctx_lazy("tabletop_bridge", "tabletop_bridge"),
			_ctx.get("catalog"),
			_ctx.get("db"),
			String(_ctx.get("tabletop_player_id", "local_player")),
			String(_ctx.get("tabletop_display_name", "旅人"))
		)
	var vs := ui_viewport_size if (ui_viewport_size.x >= 10.0 and ui_viewport_size.y >= 10.0) else Vector2(660.0, 414.0)
	if _tabletop_modal.has_method("adapt_to_viewport"):
		_tabletop_modal.call("adapt_to_viewport", vs)
	return _tabletop_modal


func open_tabletop_lobby(focus_box_id: String = "") -> void:
	close_all_modals(true)
	var tm := tabletop_modal
	if tm != null and tm.has_method("open_lobby"):
		tm.call("open_lobby", focus_box_id)
	_sync_hud_modal_flags()


func open_tabletop_play(table_id: String, view: Dictionary, assembled_box: Dictionary = {}, remote_harbor: bool = false) -> void:
	close_all_modals(true)
	var tm := tabletop_modal
	if tm != null and tm.has_method("open_play_table"):
		tm.call("open_play_table", table_id, view, assembled_box, remote_harbor)
	_sync_hud_modal_flags()


func open_tabletop_studio(mode: String = "new", source_box_id: String = "") -> Dictionary:
	close_all_modals(true)
	var tm := tabletop_modal
	if tm != null and tm.has_method("open_studio"):
		var res: Dictionary = tm.call("open_studio", mode, source_box_id) as Dictionary
		_sync_hud_modal_flags()
		return res
	return {"ok": false, "error": "tabletop_modal_missing"}


func close_tabletop_modal(immediate: bool = false) -> void:
	if _tabletop_modal != null and is_instance_valid(_tabletop_modal) and _tabletop_modal.has_method("close_modal"):
		_tabletop_modal.call("close_modal", immediate)
	_sync_hud_modal_flags()


func mark_ui_viewport_dirty() -> void:
	if _desktop_pet_suspended or ui_sub_viewport == null or not is_instance_valid(ui_sub_viewport):
		return
	if not _rs_ui_vp_is_always:
		RenderingServer.viewport_set_update_mode(ui_sub_viewport.get_viewport_rid(), RenderingServer.VIEWPORT_UPDATE_ONCE)


func _needs_continuous_ui_viewport() -> bool:
	if startup_mode or _room_wipe_active:
		return true
	if room_wipe_rect != null and is_instance_valid(room_wipe_rect) and room_wipe_rect.visible:
		return true
	if is_title_screen_open() or is_onboarding_checkin_open() or is_any_modal_open() or is_modal_open("terraforming_bar"):
		return true
	if (dialogue != null and dialogue.visible) or (context_menu != null and context_menu.is_active_for_render_budget()):
		return true
	if (_desktop_confirm_overlay != null and is_instance_valid(_desktop_confirm_overlay) and _desktop_confirm_overlay.visible) or (_pentatonic_bar != null and is_instance_valid(_pentatonic_bar) and _pentatonic_bar.visible):
		return true
	if (_character_studio != null and _character_studio.visible) or is_tabletop_modal_open():
		return true
	if _harbor_overlay != null and is_instance_valid(_harbor_overlay) and _harbor_overlay.visible:
		return true
	if hud != null and is_instance_valid(hud) and hud.is_hud_modulate_animating():
		return true
	return false


func _sync_ui_sub_viewport_render_budget() -> void:
	if _desktop_pet_suspended or ui_sub_viewport == null or not is_instance_valid(ui_sub_viewport):
		return
	var want_always := _needs_continuous_ui_viewport()
	if want_always:
		if not _rs_ui_vp_is_always:
			_rs_ui_vp_is_always = true
			RenderingServer.viewport_set_update_mode(ui_sub_viewport.get_viewport_rid(), RenderingServer.VIEWPORT_UPDATE_ALWAYS)
	else:
		if _rs_ui_vp_is_always:
			_rs_ui_vp_is_always = false
			RenderingServer.viewport_set_update_mode(ui_sub_viewport.get_viewport_rid(), RenderingServer.VIEWPORT_UPDATE_ONCE)


func _bind_ui_vp_canvas_item_hooks(ci: CanvasItem) -> void:
	if ci == null or ci.has_meta(&"_mv_ui_vp_hooked"):
		return
	ci.set_meta(&"_mv_ui_vp_hooked", true)
	ci.draw.connect(mark_ui_viewport_dirty)
	ci.visibility_changed.connect(mark_ui_viewport_dirty)
	ci.item_rect_changed.connect(mark_ui_viewport_dirty)
	ci.tree_exiting.connect(mark_ui_viewport_dirty)


func _on_tree_node_added_for_ui_vp(n: Node) -> void:
	if ui_sub_viewport == null or not is_instance_valid(ui_sub_viewport):
		return
	if n is CanvasItem and ui_sub_viewport.is_ancestor_of(n):
		_bind_ui_vp_canvas_item_hooks(n as CanvasItem)


func _install_ui_sub_viewport_dirty_hooks() -> void:
	if ui_sub_viewport == null:
		return
	for ch in ui_sub_viewport.find_children("*", "CanvasItem", true, false):
		if ch is CanvasItem:
			_bind_ui_vp_canvas_item_hooks(ch as CanvasItem)
	if get_tree() != null and not get_tree().node_added.is_connected(_on_tree_node_added_for_ui_vp):
		get_tree().node_added.connect(_on_tree_node_added_for_ui_vp)
