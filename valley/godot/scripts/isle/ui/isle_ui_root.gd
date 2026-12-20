extends CanvasLayer
class_name IsleUiRoot
## Top-level UI coordinator for MaiValley ACNH Isle mode.
## Mounts IsleHud, IsleDialogueBox, IslePocketModal, IsleNookPhone, IsleNookMilesModal,
## IsleMapModal, IslePassportModal, and IsleOnboardingUi, enforcing modal exclusivity
## and silent keyboard shortcuts (zero on-screen keycap clutter).

const IsleHudScript = preload("res://scripts/isle/ui/isle_hud.gd")
const IsleWorldBubbleOverlayScript = preload("res://scripts/isle/ui/isle_world_bubble_overlay.gd")
const IsleDialogueBoxScript = preload("res://scripts/isle/ui/isle_dialogue_box.gd")
const IslePocketModalScript = preload("res://scripts/isle/ui/isle_pocket_modal.gd")
const IsleNookPhoneScript = preload("res://scripts/isle/ui/isle_nook_phone.gd")
const IsleNookMilesModalScript = preload("res://scripts/isle/ui/isle_nook_miles_modal.gd")
const IsleMapModalScript = preload("res://scripts/isle/ui/isle_map_modal.gd")
const IslePassportModalScript = preload("res://scripts/isle/ui/isle_passport_modal.gd")
const IsleOnboardingUiScript = preload("res://scripts/isle/ui/isle_onboarding_ui.gd")
const IsleToolRingUiScript = preload("res://scripts/isle/ui/isle_tool_ring_ui.gd")
const IsleDiyModalScript = preload("res://scripts/isle/ui/isle_diy_modal.gd")
const IsleCritterpediaModalScript = preload("res://scripts/isle/ui/isle_critterpedia_modal.gd")
const IsleMuseumModalScript = preload("res://scripts/isle/ui/isle_museum_modal.gd")
const IsleShopModalScript = preload("res://scripts/isle/ui/isle_shop_modal.gd")
const IsleNookStopModalScript = preload("res://scripts/isle/ui/isle_nook_stop_modal.gd")
const IsleHomeModalScript = preload("res://scripts/isle/ui/isle_home_modal.gd")
const IsleHouseRenovationModalScript = preload("res://scripts/isle/ui/isle_house_renovation_modal.gd")
const IsleMailboxModalScript = preload("res://scripts/isle/ui/isle_mailbox_modal.gd")
const IsleCameraModeScript = preload("res://scripts/isle/ui/isle_camera_mode.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleInteriorDecorUiScript = preload("res://scripts/isle/ui/isle_interior_decor_ui.gd")
const IsleContextMenuScript = preload("res://scripts/isle/ui/isle_context_menu.gd")
const IsleCabinShelfTrayScript = preload("res://scripts/isle/ui/isle_cabin_shelf_tray.gd")
const IsleCabinLedgerModalScript = preload("res://scripts/isle/ui/isle_cabin_ledger_modal.gd")
const IsleTownHallModalScript = preload("res://scripts/isle/ui/isle_town_hall_modal.gd")
const IsleReactionsUiScript = preload("res://scripts/isle/ui/isle_reactions_ui.gd")
const IsleVillagerModalScript = preload("res://scripts/isle/ui/isle_villager_modal.gd")
const IsleGiftPickerModalScript = preload("res://scripts/isle/ui/isle_gift_picker_modal.gd")
const IsleAirportModalScript = preload("res://scripts/isle/ui/isle_airport_modal.gd")
const IsleTailorModalScript = preload("res://scripts/isle/ui/isle_tailor_modal.gd")
const IsleDesignModalScript = preload("res://scripts/isle/ui/isle_design_modal.gd")
const IsleVisitorModalScript = preload("res://scripts/isle/ui/isle_visitor_modal.gd")
const IsleConcertModalScript = preload("res://scripts/isle/ui/isle_concert_modal.gd")
const IsleTerraformingBarScript = preload("res://scripts/isle/ui/isle_terraforming_bar.gd")
const IsleCafeModalScript = preload("res://scripts/isle/ui/isle_cafe_modal.gd")
const IsleEventModalScript = preload("res://scripts/isle/ui/isle_event_modal.gd")
const IsleOutdoorDecorUiScript = preload("res://scripts/isle/ui/isle_outdoor_decor_ui.gd")
const IslePhotoAlbumModalScript = preload("res://scripts/isle/ui/isle_photo_album_modal.gd")
const IsleSettingsModalScript = preload("res://scripts/isle/ui/isle_settings_modal.gd")
const IsleSaveManagerModalScript = preload("res://scripts/isle/ui/isle_save_manager_modal.gd")
const ValleyCharacterStudioScript = preload("res://scripts/valley_character_studio.gd")

signal interact_requested()
signal world_context_action_selected(action: Dictionary)
signal recenter_camera_requested()
signal pocket_action_requested(action: String, slot_idx: int, extra: Dictionary)
signal phone_app_requested(app_id: String)
signal claim_plus_requested(slot_idx: int)
signal claim_milestone_requested(mid: String, tier_idx: int)
signal claim_all_miles_requested()
signal title_changed(prefix: String, suffix: String)
signal checkin_completed(player_name: String, preset_id: String, hemisphere: String, layout_idx: int)
signal checkin_opened()
signal checkin_closed()
signal checkin_hemisphere_changed(hemisphere: String)
signal checkin_region_changed(is_lake: bool, layout_idx: int)
signal island_named(chosen_name: String)
signal tool_ring_slot_chosen(ring_idx: int)
signal tool_unequip_requested()
signal diy_craft_requested(recipe_id: String, batch_qty: int)
signal diy_customize_requested(pocket_slot: int, variant_id: String)
signal museum_assess_requested()
signal museum_donate_requested(slot_indices: Array)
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
signal mailbox_mark_read_requested(mail_id: String)
signal mailbox_claim_requested(mail_id: String)
signal camera_photo_saved(photo_path: String)
signal town_hall_save_tune_requested(notes: Array)
signal town_hall_save_flag_requested(pixels: PackedInt32Array)
signal town_hall_ordinance_requested(ord_id: String)
signal town_hall_start_bridge_requested(style_id: String)
signal town_hall_start_incline_requested(style_id: String)
signal town_hall_donate_project_requested(amount: int)
signal town_hall_cancel_project_requested()
signal town_hall_buy_plot_requested()
signal reaction_triggered(reaction_id: String)
signal villager_gift_requested(vid: String, pocket_slot: int, auto_wrap: bool)
signal gift_picker_opened(vid: String)
signal gift_picker_closed(vid: String)
signal villager_recruit_requested(vid: String)
signal airport_depart_tour_requested()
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
signal wardrobe_apply_requested(equipped: Dictionary, equipped_variant: Dictionary)
signal design_saved(design_id: String, kind: String, design_name: String, pixels: PackedInt32Array)
signal design_wear_requested(design_id: String)
signal design_clear_wear_requested(slot_id: String)
signal design_ground_requested(design_id: String)
signal design_flag_requested(design_id: String)
signal town_hall_refresh_rating_requested()
signal town_hall_claim_golden_can_requested()
signal home_simulate_hha_requested()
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
signal settings_quality_changed(mode_id: String)
signal save_open_requested()
signal save_enter_slot_requested(slot_id: String)
signal save_create_new_slot_requested()
signal save_manual_save_requested()
signal save_return_to_startup_requested()
signal save_slot_recovered(source_slot: String, restored_slot: String)
signal save_preview_biome_changed(is_lake: bool, hemisphere: String)
signal onboarding_return_to_saves_requested()

var hud: IsleHudScript
var world_bubble_overlay: IsleWorldBubbleOverlayScript
var cabin_shelf_tray: IsleCabinShelfTrayScript
var context_menu: IsleContextMenuScript
var cabin_ledger_modal: IsleCabinLedgerModalScript
var decor_ui: IsleInteriorDecorUiScript
var dialogue: IsleDialogueBoxScript
var pocket_modal: IslePocketModalScript
var nook_phone: IsleNookPhoneScript
var miles_modal: IsleNookMilesModalScript
var map_modal: IsleMapModalScript
var passport_modal: IslePassportModalScript
var onboarding_ui: IsleOnboardingUiScript
var tool_ring_ui: IsleToolRingUiScript
var diy_modal: IsleDiyModalScript
var critterpedia_modal: IsleCritterpediaModalScript
var museum_modal: IsleMuseumModalScript
var shop_modal: IsleShopModalScript
var nook_stop_modal: IsleNookStopModalScript
var home_modal: IsleHomeModalScript
var renovation_modal: IsleHouseRenovationModalScript
var mailbox_modal: IsleMailboxModalScript
var camera_mode: IsleCameraModeScript
var town_hall_modal: IsleTownHallModalScript
var reactions_ui: IsleReactionsUiScript
var villager_modal: IsleVillagerModalScript
var gift_picker_modal: IsleGiftPickerModalScript
var airport_modal: IsleAirportModalScript
var tailor_modal: IsleTailorModalScript
var design_modal: IsleDesignModalScript
var visitor_modal: IsleVisitorModalScript
var concert_modal: IsleConcertModalScript
var room_wipe_rect: ColorRect
var _room_wipe_tw: Tween = null
var _room_wipe_active: bool = false
var terraforming_bar: IsleTerraformingBarScript
var cafe_modal: IsleCafeModalScript
var event_modal: IsleEventModalScript
var outdoor_decor_ui: IsleOutdoorDecorUiScript
var photo_album_modal: IslePhotoAlbumModalScript
var settings_modal: IsleSettingsModalScript
var save_manager_modal: IsleSaveManagerModalScript
const ProfileEditor = preload("res://scripts/isle/ui/isle_profile_editor.gd")
var profile_editor: ProfileEditor
const DailyBook = preload("res://scripts/isle/ui/isle_daily_book.gd")
var daily_book: DailyBook
var character_studio: Control

var ui_sub_viewport: SubViewport = null
var ui_blit_rect: TextureRect = null
var ui_pixel_scale: int = 1
var root_viewport_size: Vector2 = Vector2(1320.0, 828.0)
var ui_viewport_size: Vector2 = Vector2(1320.0, 828.0)

var _player_cell_getter: Callable = Callable()
var _last_vp_size: Vector2 = Vector2.ZERO
var _forwarding_input: bool = false
var _was_hovering_ui: bool = false
var _hovering_blocking_ui: bool = false
var _vp_mouse_inside: bool = false


static func compute_ui_pixel_scale(root_sz: Vector2) -> int:
	## Strict integer pixel-grid UI scale locked to host viewport so every UI pixel matches the world's pixel craft:
	##   - 540x360 -> 1x (540x360)   - 1320x828 -> 2x (660x414, exact 2:1 harmonic w/ 4x scene)
	##   - 1920x1080 -> 3x (640x360) - 2560x1440 -> 4x (640x360)
	if root_sz.x < 10.0 or root_sz.y < 10.0:
		return 1
	var sx := int(floorf(root_sz.x / 540.0))
	var sy := int(floorf(root_sz.y / 360.0))
	return clampi(mini(sx, sy), 1, 6)


func screen_to_ui(screen_pos: Vector2) -> Vector2:
	return screen_pos / float(maxi(1, ui_pixel_scale))


func ui_to_screen(ui_pos: Vector2) -> Vector2:
	return ui_pos * float(maxi(1, ui_pixel_scale))


func get_ui_viewport() -> Viewport:
	return ui_sub_viewport if ui_sub_viewport != null else get_viewport()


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
	if get_viewport() != null:
		var vs := get_viewport().get_visible_rect().size
		if vs != _last_vp_size and vs.x >= 10.0 and vs.y >= 10.0:
			_sync_viewport_sizes()


func _sync_viewport_sizes() -> void:
	if get_viewport() == null:
		return
	var root_sz := get_viewport().get_visible_rect().size
	if root_sz.x < 10.0 or root_sz.y < 10.0:
		return
	_last_vp_size = root_sz
	root_viewport_size = root_sz
	ui_pixel_scale = compute_ui_pixel_scale(root_sz)
	var s_f := float(ui_pixel_scale)
	var vp_w := maxi(1, int(ceilf(root_sz.x / s_f)))
	var vp_h := maxi(1, int(ceilf(root_sz.y / s_f)))
	var vis_sz := Vector2(float(vp_w), float(vp_h))
	ui_viewport_size = vis_sz
	if ui_sub_viewport != null:
		var next_vp_sz := Vector2i(vp_w, vp_h)
		if ui_sub_viewport.size != next_vp_sz:
			ui_sub_viewport.size = next_vp_sz
	if ui_blit_rect != null:
		ui_blit_rect.position = Vector2.ZERO
		ui_blit_rect.size = Vector2(float(vp_w * ui_pixel_scale), float(vp_h * ui_pixel_scale))
	for c in [world_bubble_overlay, hud, terraforming_bar, cabin_shelf_tray, context_menu, cabin_ledger_modal, decor_ui, outdoor_decor_ui, dialogue, pocket_modal, nook_phone, miles_modal, map_modal, passport_modal, onboarding_ui, tool_ring_ui, diy_modal, critterpedia_modal, museum_modal, nook_stop_modal, home_modal, renovation_modal, mailbox_modal, camera_mode, photo_album_modal, settings_modal, save_manager_modal, town_hall_modal, reactions_ui, villager_modal, gift_picker_modal, airport_modal, tailor_modal, design_modal, concert_modal, event_modal, daily_book, profile_editor, room_wipe_rect]:
		if c != null and c is Control:
			var ctrl := c as Control
			ctrl.set_anchors_preset(Control.PRESET_TOP_LEFT)
			ctrl.position = Vector2.ZERO
			ctrl.size = vis_sz
			ctrl.queue_redraw()
	if character_studio != null and character_studio.has_method("adapt_to_viewport"):
		character_studio.call("adapt_to_viewport", vis_sz)
	if hud != null:
		if hud.has_method("set_host_window_size"):
			hud.call("set_host_window_size", root_sz, ui_pixel_scale)
		hud._layout_controls()


func _input(event: InputEvent) -> void:
	if _forwarding_input or ui_sub_viewport == null or event == null:
		return
	var ev_local: InputEvent = event
	if event is InputEventMouse or event is InputEventScreenTouch or event is InputEventScreenDrag or event is InputEventGesture:
		if not _vp_mouse_inside:
			_vp_mouse_inside = true
			ui_sub_viewport.notification(Node.NOTIFICATION_VP_MOUSE_ENTER)
		var inv_s := 1.0 / float(maxi(1, ui_pixel_scale))
		ev_local = event.xformed_by(Transform2D(0.0, Vector2(inv_s, inv_s), 0.0, Vector2.ZERO))
	_forwarding_input = true
	ui_sub_viewport.push_input(ev_local, true)
	_forwarding_input = false
	var handled := ui_sub_viewport.is_input_handled()
	if event is InputEventMouseMotion:
		var hov := ui_sub_viewport.gui_get_hovered_control()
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


func _ready() -> void:
	_ensure_built()


func _ensure_built() -> void:
	if hud != null:
		return
	layer = 20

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
	add_child(ui_blit_rect)

	world_bubble_overlay = IsleWorldBubbleOverlayScript.new()
	world_bubble_overlay.name = "IsleWorldBubbleOverlay"
	ui_sub_viewport.add_child(world_bubble_overlay)

	hud = IsleHudScript.new()
	hud.name = "IsleHud"
	ui_sub_viewport.add_child(hud)

	terraforming_bar = IsleTerraformingBarScript.new()
	terraforming_bar.name = "IsleTerraformingBar"
	ui_sub_viewport.add_child(terraforming_bar)

	cabin_shelf_tray = IsleCabinShelfTrayScript.new()
	cabin_shelf_tray.name = "IsleCabinShelfTray"
	ui_sub_viewport.add_child(cabin_shelf_tray)

	context_menu = IsleContextMenuScript.new()
	context_menu.name = "IsleContextMenu"
	context_menu.action_selected.connect(func(act: Dictionary) -> void: world_context_action_selected.emit(act))
	ui_sub_viewport.add_child(context_menu)

	cabin_ledger_modal = IsleCabinLedgerModalScript.new()
	cabin_ledger_modal.name = "IsleCabinLedgerModal"
	ui_sub_viewport.add_child(cabin_ledger_modal)

	decor_ui = IsleInteriorDecorUiScript.new()
	decor_ui.name = "IsleInteriorDecorUi"
	ui_sub_viewport.add_child(decor_ui)

	outdoor_decor_ui = IsleOutdoorDecorUiScript.new()
	outdoor_decor_ui.name = "IsleOutdoorDecorUi"
	ui_sub_viewport.add_child(outdoor_decor_ui)

	dialogue = IsleDialogueBoxScript.new()
	dialogue.name = "IsleDialogueBox"
	ui_sub_viewport.add_child(dialogue)

	pocket_modal = IslePocketModalScript.new()
	pocket_modal.name = "IslePocketModal"
	ui_sub_viewport.add_child(pocket_modal)

	nook_phone = IsleNookPhoneScript.new()
	nook_phone.name = "IsleNookPhone"
	ui_sub_viewport.add_child(nook_phone)

	miles_modal = IsleNookMilesModalScript.new()
	miles_modal.name = "IsleNookMilesModal"
	ui_sub_viewport.add_child(miles_modal)

	map_modal = IsleMapModalScript.new()
	map_modal.name = "IsleMapModal"
	ui_sub_viewport.add_child(map_modal)

	passport_modal = IslePassportModalScript.new()
	passport_modal.name = "IslePassportModal"
	ui_sub_viewport.add_child(passport_modal)

	onboarding_ui = IsleOnboardingUiScript.new()
	onboarding_ui.name = "IsleOnboardingUi"
	onboarding_ui.use_live_3d_backdrop = true
	ui_sub_viewport.add_child(onboarding_ui)

	tool_ring_ui = IsleToolRingUiScript.new()
	tool_ring_ui.name = "IsleToolRingUi"
	ui_sub_viewport.add_child(tool_ring_ui)

	diy_modal = IsleDiyModalScript.new()
	diy_modal.name = "IsleDiyModal"
	ui_sub_viewport.add_child(diy_modal)

	critterpedia_modal = IsleCritterpediaModalScript.new()
	critterpedia_modal.name = "IsleCritterpediaModal"
	ui_sub_viewport.add_child(critterpedia_modal)

	museum_modal = IsleMuseumModalScript.new()
	museum_modal.name = "IsleMuseumModal"
	ui_sub_viewport.add_child(museum_modal)

	# Pure-UI shop_modal removed from core gameplay tree (Management Cabin uses physical displays + shelf tray + ledger).
	shop_modal = null

	nook_stop_modal = IsleNookStopModalScript.new()
	nook_stop_modal.name = "IsleNookStopModal"
	ui_sub_viewport.add_child(nook_stop_modal)

	home_modal = IsleHomeModalScript.new()
	home_modal.name = "IsleHomeModal"
	ui_sub_viewport.add_child(home_modal)

	renovation_modal = IsleHouseRenovationModalScript.new()
	renovation_modal.name = "IsleHouseRenovationModal"
	ui_sub_viewport.add_child(renovation_modal)

	mailbox_modal = IsleMailboxModalScript.new()
	mailbox_modal.name = "IsleMailboxModal"
	ui_sub_viewport.add_child(mailbox_modal)

	camera_mode = IsleCameraModeScript.new()
	camera_mode.name = "IsleCameraMode"
	ui_sub_viewport.add_child(camera_mode)

	town_hall_modal = IsleTownHallModalScript.new()
	town_hall_modal.name = "IsleTownHallModal"
	ui_sub_viewport.add_child(town_hall_modal)

	reactions_ui = IsleReactionsUiScript.new()
	reactions_ui.name = "IsleReactionsUi"
	ui_sub_viewport.add_child(reactions_ui)

	villager_modal = IsleVillagerModalScript.new()
	villager_modal.name = "IsleVillagerModal"
	ui_sub_viewport.add_child(villager_modal)

	gift_picker_modal = IsleGiftPickerModalScript.new()
	gift_picker_modal.name = "IsleGiftPickerModal"
	ui_sub_viewport.add_child(gift_picker_modal)

	airport_modal = IsleAirportModalScript.new()
	airport_modal.name = "IsleAirportModal"
	ui_sub_viewport.add_child(airport_modal)

	tailor_modal = IsleTailorModalScript.new()
	tailor_modal.name = "IsleTailorModal"
	ui_sub_viewport.add_child(tailor_modal)

	design_modal = IsleDesignModalScript.new()
	design_modal.name = "IsleDesignModal"
	ui_sub_viewport.add_child(design_modal)

	# Non-core ACNH visitor_modal, concert_modal & cafe_modal stripped from active gameplay tree.
	visitor_modal = null
	concert_modal = null
	cafe_modal = null

	event_modal = IsleEventModalScript.new()
	event_modal.name = "IsleEventModal"
	ui_sub_viewport.add_child(event_modal)

	photo_album_modal = IslePhotoAlbumModalScript.new()
	photo_album_modal.name = "IslePhotoAlbumModal"
	ui_sub_viewport.add_child(photo_album_modal)

	settings_modal = IsleSettingsModalScript.new()
	settings_modal.name = "IsleSettingsModal"
	ui_sub_viewport.add_child(settings_modal)

	save_manager_modal = IsleSaveManagerModalScript.new()
	save_manager_modal.name = "IsleSaveManagerModal"
	ui_sub_viewport.add_child(save_manager_modal)

	character_studio = ValleyCharacterStudioScript.new()
	character_studio.name = "IsleCharacterStudio"
	ui_sub_viewport.add_child(character_studio)
	daily_book = DailyBook.new()
	ui_sub_viewport.add_child(daily_book)
	daily_book.hidden.connect(_sync_hud_modal_flags)
	profile_editor = ProfileEditor.new()
	ui_sub_viewport.add_child(profile_editor)
	profile_editor.hidden.connect(_sync_hud_modal_flags)

	room_wipe_rect = ColorRect.new()
	room_wipe_rect.name = "WarmInkRoomWipe"
	room_wipe_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	room_wipe_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	room_wipe_rect.color = Color(0.18, 0.14, 0.12, 0.0) # Warm dark ink (#2E241E), zero pure black
	room_wipe_rect.visible = false
	ui_sub_viewport.add_child(room_wipe_rect)

	for modal_n in ui_sub_viewport.get_children():
		if modal_n == hud or modal_n == world_bubble_overlay or not (modal_n is CanvasItem):
			continue
		var ci_m := modal_n as CanvasItem
		ci_m.visibility_changed.connect(func() -> void:
			if is_instance_valid(ci_m):
				ci_m.set_process(ci_m.visible)
		)
		ci_m.set_process(ci_m.visible)

	_sync_viewport_sizes()
	if get_viewport() != null:
		get_viewport().size_changed.connect(_sync_viewport_sizes)

	hud.phone_pressed.connect(func() -> void: toggle_phone())
	hud.pockets_pressed.connect(func() -> void: toggle_pockets())
	hud.tools_pressed.connect(func() -> void: toggle_tool_ring())
	hud.map_pressed.connect(func() -> void: open_map())
	hud.context_action_pressed.connect(func() -> void: interact_requested.emit())
	hud.decor_mode_pressed.connect(func() -> void: open_decor_mode())
	hud.home_storage_pressed.connect(func() -> void: open_home("storage"))
	hud.exit_interior_pressed.connect(func() -> void: exit_interior_requested.emit())
	hud.recenter_camera_pressed.connect(func() -> void: recenter_camera_requested.emit())
	hud.settings_pressed.connect(func() -> void: open_settings())
	hud.saves_pressed.connect(func() -> void: save_open_requested.emit())

	outdoor_decor_ui.commit_place_requested.connect(func(sl: int, c: Vector2i, r: int) -> void: outdoor_place_requested.emit(sl, c, r))
	outdoor_decor_ui.commit_move_requested.connect(func(pid: String, c: Vector2i, r: int) -> void: outdoor_move_requested.emit(pid, c, r))
	outdoor_decor_ui.stow_existing_requested.connect(func(pid: String) -> void: outdoor_stow_requested.emit(pid))
	outdoor_decor_ui.lighting_preview_requested.connect(func(pi: int) -> void: camera_lighting_preview_requested.emit(pi))
	outdoor_decor_ui.mode_closed.connect(_sync_hud_modal_flags)

	decor_ui.interior_op_requested.connect(func(op: Dictionary) -> void: interior_op_requested.emit(op))
	decor_ui.room_switch_requested.connect(func(rid: String) -> void: interior_room_switch_requested.emit(rid))
	decor_ui.closed.connect(_sync_hud_modal_flags)

	tool_ring_ui.ring_slot_chosen.connect(func(ri: int) -> void: tool_ring_slot_chosen.emit(ri))
	tool_ring_ui.unequip_requested.connect(func() -> void: tool_unequip_requested.emit())
	tool_ring_ui.closed.connect(_sync_hud_modal_flags)

	diy_modal.craft_requested.connect(func(rid: String, bq: int) -> void: diy_craft_requested.emit(rid, bq))
	diy_modal.customize_requested.connect(func(s: int, v: String) -> void: diy_customize_requested.emit(s, v))
	diy_modal.closed.connect(_sync_hud_modal_flags)

	critterpedia_modal.closed.connect(_sync_hud_modal_flags)

	museum_modal.assess_requested.connect(func() -> void: museum_assess_requested.emit())
	museum_modal.batch_donate_requested.connect(func(slots: Array) -> void: museum_donate_requested.emit(slots))
	museum_modal.closed.connect(_sync_hud_modal_flags)

	cabin_shelf_tray.closed.connect(_sync_hud_modal_flags)
	cabin_ledger_modal.closed.connect(_sync_hud_modal_flags)

	nook_stop_modal.daily_checkin_requested.connect(func() -> void: stop_checkin_requested.emit())
	nook_stop_modal.abd_deposit_requested.connect(func(a: int) -> void: stop_deposit_requested.emit(a))
	nook_stop_modal.abd_withdraw_requested.connect(func(a: int) -> void: stop_withdraw_requested.emit(a))
	nook_stop_modal.pay_loan_requested.connect(func(a: int) -> void: stop_pay_loan_requested.emit(a))
	nook_stop_modal.pay_relocation_requested.connect(func(m: bool) -> void: stop_pay_relocation_requested.emit(m))
	nook_stop_modal.redeem_miles_requested.connect(func(o: String) -> void: stop_redeem_miles_requested.emit(o))
	nook_stop_modal.closed.connect(_sync_hud_modal_flags)

	home_modal.upgrade_home_requested.connect(func() -> void: home_upgrade_requested.emit())
	home_modal.upgrade_storage_requested.connect(func() -> void: home_storage_upgrade_requested.emit())
	home_modal.deposit_slot_requested.connect(func(s: int) -> void: home_deposit_requested.emit(s))
	home_modal.withdraw_storage_requested.connect(func(i: int) -> void: home_withdraw_requested.emit(i))
	home_modal.deposit_fridge_requested.connect(func(s: int) -> void: home_fridge_deposit_requested.emit(s))
	home_modal.withdraw_fridge_requested.connect(func(i: int) -> void: home_fridge_withdraw_requested.emit(i))
	home_modal.enter_interior_decor_requested.connect(func() -> void: enter_interior_decor_requested.emit())
	home_modal.set_roof_color_requested.connect(func(rc: String) -> void: home_roof_color_requested.emit(rc))
	home_modal.simulate_hha_requested.connect(func() -> void: home_simulate_hha_requested.emit())
	home_modal.closed.connect(_sync_hud_modal_flags)

	mailbox_modal.mark_read_requested.connect(func(id: String) -> void: mailbox_mark_read_requested.emit(id))
	mailbox_modal.claim_attachment_requested.connect(func(id: String) -> void: mailbox_claim_requested.emit(id))
	mailbox_modal.claim_all_requested.connect(func() -> void: mailbox_claim_all_requested.emit())
	mailbox_modal.closed.connect(_sync_hud_modal_flags)

	camera_mode.photo_saved.connect(func(pp: String) -> void: camera_photo_saved.emit(pp))
	camera_mode.lighting_preview_requested.connect(func(pi: int) -> void: camera_lighting_preview_requested.emit(pi))
	camera_mode.pose_requested.connect(func() -> void: camera_pose_requested.emit())
	camera_mode.open_album_requested.connect(func() -> void: open_photo_album())
	camera_mode.mode_closed.connect(_sync_hud_modal_flags)

	photo_album_modal.closed.connect(_sync_hud_modal_flags)
	settings_modal.quality_mode_changed.connect(func(mid: String) -> void: settings_quality_changed.emit(mid))
	settings_modal.closed.connect(_sync_hud_modal_flags)
	save_manager_modal.enter_slot_requested.connect(func(sid: String) -> void: save_enter_slot_requested.emit(sid))
	save_manager_modal.create_new_slot_requested.connect(func() -> void: save_create_new_slot_requested.emit())
	save_manager_modal.manual_save_requested.connect(func() -> void: save_manual_save_requested.emit())
	save_manager_modal.return_to_startup_requested.connect(func() -> void: save_return_to_startup_requested.emit())
	save_manager_modal.slot_recovered.connect(func(src: String, dst: String) -> void: save_slot_recovered.emit(src, dst))
	save_manager_modal.preview_biome_changed.connect(func(lk: bool, hm: String) -> void: save_preview_biome_changed.emit(lk, hm))
	save_manager_modal.closed.connect(_sync_hud_modal_flags)
	renovation_modal.closed.connect(_sync_hud_modal_flags)
	home_modal.open_renovation_requested.connect(func(tab_s: String) -> void: open_renovation(tab_s))

	town_hall_modal.save_tune_requested.connect(func(n: Array) -> void: town_hall_save_tune_requested.emit(n))
	town_hall_modal.save_flag_requested.connect(func(p: PackedInt32Array) -> void: town_hall_save_flag_requested.emit(p))
	town_hall_modal.enact_ordinance_requested.connect(func(o: String) -> void: town_hall_ordinance_requested.emit(o))
	town_hall_modal.start_bridge_requested.connect(func(s: String) -> void: town_hall_start_bridge_requested.emit(s))
	town_hall_modal.start_incline_requested.connect(func(s: String) -> void: town_hall_start_incline_requested.emit(s))
	town_hall_modal.donate_project_requested.connect(func(a: int) -> void: town_hall_donate_project_requested.emit(a))
	town_hall_modal.cancel_project_requested.connect(func() -> void: town_hall_cancel_project_requested.emit())
	town_hall_modal.buy_plot_requested.connect(func() -> void: town_hall_buy_plot_requested.emit())
	town_hall_modal.refresh_rating_requested.connect(func() -> void: town_hall_refresh_rating_requested.emit())
	town_hall_modal.claim_golden_can_requested.connect(func() -> void: town_hall_claim_golden_can_requested.emit())
	town_hall_modal.closed.connect(_sync_hud_modal_flags)

	reactions_ui.reaction_triggered.connect(func(rid: String) -> void: reaction_triggered.emit(rid))
	reactions_ui.closed.connect(_sync_hud_modal_flags)

	villager_modal.gift_villager_requested.connect(func(vid: String) -> void:
		var nm := villager_modal.db.get_npc_name(vid) if villager_modal.db != null else vid
		open_gift_picker(vid, nm)
	)
	villager_modal.recruit_camper_requested.connect(func(vid: String) -> void: villager_recruit_requested.emit(vid))
	villager_modal.closed.connect(_sync_hud_modal_flags)

	gift_picker_modal.gift_confirmed.connect(func(vid: String, sl: int, aw: bool) -> void: villager_gift_requested.emit(vid, sl, aw))
	gift_picker_modal.closed.connect(func() -> void:
		_sync_hud_modal_flags()
		gift_picker_closed.emit(gift_picker_modal.target_vid)
	)

	airport_modal.depart_tour_requested.connect(func() -> void: airport_depart_tour_requested.emit())
	airport_modal.return_home_requested.connect(func() -> void: airport_return_home_requested.emit())
	airport_modal.closed.connect(_sync_hud_modal_flags)

	tailor_modal.wardrobe_apply_requested.connect(func(eq: Dictionary, ev: Dictionary) -> void: wardrobe_apply_requested.emit(eq, ev))
	tailor_modal.open_studio_requested.connect(func() -> void: studio_open_requested.emit("tailor"))
	tailor_modal.closed.connect(_sync_hud_modal_flags)

	design_modal.design_saved.connect(func(did: String, k: String, nm: String, px: PackedInt32Array) -> void: design_saved.emit(did, k, nm, px))
	design_modal.design_wear_requested.connect(func(did: String) -> void: design_wear_requested.emit(did))
	design_modal.design_clear_wear_requested.connect(func(sl: String) -> void: design_clear_wear_requested.emit(sl))
	design_modal.design_ground_requested.connect(func(did: String) -> void: design_ground_requested.emit(did))
	design_modal.design_flag_requested.connect(func(did: String) -> void: design_flag_requested.emit(did))
	design_modal.closed.connect(_sync_hud_modal_flags)

	terraforming_bar.mode_selected.connect(func(m: String) -> void: terraform_mode_selected.emit(m))
	terraforming_bar.path_kind_selected.connect(func(pk: int, ds: int) -> void: terraform_path_selected.emit(pk, ds))
	terraforming_bar.apply_requested.connect(func() -> void: terraform_apply_requested.emit())
	terraforming_bar.exit_requested.connect(func() -> void: terraform_exit_requested.emit())
	terraforming_bar.permit_locked_clicked.connect(func(lbl: String) -> void: terraform_permit_locked.emit(lbl))

	event_modal.start_derby_requested.connect(func(k: String) -> void: event_start_derby_requested.emit(k))
	event_modal.redeem_swag_requested.connect(func(k: String) -> void: event_redeem_swag_requested.emit(k))
	event_modal.empty_derby_box_requested.connect(func(k: String, md: String) -> void: event_empty_box_requested.emit(k, md))
	event_modal.draw_raffle_requested.connect(func() -> void: event_draw_raffle_requested.emit())
	event_modal.set_firework_queue_requested.connect(func(sl: Array) -> void: event_set_firework_queue_requested.emit(sl))
	event_modal.trade_pumpkin_requested.connect(func(t: String, gi: String) -> void: event_trade_pumpkin_requested.emit(t, gi))
	event_modal.submit_harvest_course_requested.connect(func(cid: String) -> void: event_submit_harvest_requested.emit(cid))
	event_modal.barter_feast_requested.connect(func(vid: String) -> void: event_barter_feast_requested.emit(vid))
	event_modal.claim_winter_sack_requested.connect(func() -> void: event_claim_winter_sack_requested.emit())
	event_modal.deliver_winter_gift_requested.connect(func(vid: String) -> void: event_deliver_winter_gift_requested.emit(vid))
	event_modal.claim_dec25_stocking_requested.connect(func() -> void: event_claim_dec25_stocking_requested.emit())
	event_modal.claim_nye_pack_requested.connect(func() -> void: event_claim_nye_pack_requested.emit())
	event_modal.buy_nye_hat_requested.connect(func() -> void: event_buy_nye_hat_requested.emit())
	event_modal.claim_nye_toast_requested.connect(func() -> void: event_claim_nye_toast_requested.emit())
	event_modal.claim_spring_envelope_requested.connect(func() -> void: event_claim_spring_envelope_requested.emit())
	event_modal.greet_spring_villager_requested.connect(func(vid: String) -> void: event_greet_spring_villager_requested.emit(vid))
	event_modal.draw_spring_fair_requested.connect(func() -> void: event_draw_spring_fair_requested.emit())
	event_modal.closed.connect(_sync_hud_modal_flags)

	pocket_modal.action_requested.connect(func(a: String, s: int, e: Dictionary) -> void: pocket_action_requested.emit(a, s, e))
	pocket_modal.closed.connect(_sync_hud_modal_flags)

	nook_phone.app_selected.connect(func(aid: String) -> void:
		_sync_hud_modal_flags()
		phone_app_requested.emit(aid)
	)
	nook_phone.closed.connect(_sync_hud_modal_flags)

	miles_modal.claim_plus_requested.connect(func(s: int) -> void: claim_plus_requested.emit(s))
	miles_modal.claim_milestone_requested.connect(func(m: String, t: int) -> void: claim_milestone_requested.emit(m, t))
	miles_modal.claim_all_requested.connect(func() -> void: claim_all_miles_requested.emit())
	miles_modal.closed.connect(_sync_hud_modal_flags)

	map_modal.minimap_mode_changed.connect(func(mode_i: int) -> void:
		hud.minimap_mode = mode_i
		hud.queue_redraw()
	)
	map_modal.closed.connect(_sync_hud_modal_flags)

	passport_modal.title_changed.connect(func(p: String, s: String) -> void: title_changed.emit(p, s))
	passport_modal.closed.connect(_sync_hud_modal_flags)

	dialogue.dialogue_finished.connect(func(_c: String) -> void: _sync_hud_modal_flags())
	onboarding_ui.checkin_completed.connect(func(pn: String, pr: String, hm: String, li: int) -> void:
		_sync_hud_modal_flags()
		checkin_completed.emit(pn, pr, hm, li)
	)
	onboarding_ui.checkin_opened.connect(func() -> void:
		_sync_hud_modal_flags()
		checkin_opened.emit()
	)
	onboarding_ui.checkin_closed.connect(func() -> void:
		_sync_hud_modal_flags()
		checkin_closed.emit()
	)
	onboarding_ui.naming_opened.connect(func() -> void:
		_sync_hud_modal_flags()
	)
	onboarding_ui.hemisphere_preview_changed.connect(func(hm: String) -> void:
		checkin_hemisphere_changed.emit(hm)
	)
	onboarding_ui.region_preview_changed.connect(func(is_lk: bool, l_idx: int) -> void:
		checkin_region_changed.emit(is_lk, l_idx)
	)
	onboarding_ui.island_named.connect(func(nm: String) -> void:
		_sync_hud_modal_flags()
		island_named.emit(nm)
	)
	onboarding_ui.open_studio_requested.connect(func() -> void: studio_open_requested.emit("onboarding"))
	onboarding_ui.open_partner_studio_requested.connect(func() -> void: studio_open_requested.emit("onboarding_partner"))
	onboarding_ui.return_to_saves_requested.connect(func() -> void: onboarding_return_to_saves_requested.emit())
	character_studio.canceled.connect(func() -> void: close_character_studio())
	character_studio.applied.connect(func(rec_d: Dictionary, disp_nm: String, _mk_copy: bool) -> void:
		close_character_studio()
		studio_applied.emit(rec_d, disp_nm)
	)


func setup_all(db: Variant, tile_map: Variant, clock: Variant, stamina: Variant, nook_miles: Variant, onboarding: Variant, pockets: Variant, wallet: Variant, world_seed: int, cell_getter: Callable, thumb_baker: Variant = null) -> void:
	_ensure_built()
	_player_cell_getter = cell_getter
	if cabin_shelf_tray != null:
		cabin_shelf_tray.setup(db, thumb_baker)
	if cabin_ledger_modal != null:
		cabin_ledger_modal.setup(db, thumb_baker)
	hud.setup(db, tile_map, clock, stamina, nook_miles, onboarding, pockets)
	dialogue.setup(db)
	pocket_modal.setup(db, pockets, wallet, onboarding, thumb_baker)
	nook_phone.setup(clock, nook_miles, onboarding, wallet, tile_map)
	miles_modal.setup(db, nook_miles, wallet)
	map_modal.setup(tile_map, onboarding)
	passport_modal.setup(db, onboarding, nook_miles, wallet)
	onboarding_ui.setup(db, world_seed)
	_sync_hud_modal_flags()


func setup_m2(db: Variant, pockets: Variant, clock: Variant, tool_ring: Variant, diy: Variant, critterpedia: Variant, museum: Variant, thumb_baker: Variant = null, catalog: ValleyCatalog = null) -> void:
	tool_ring_ui.setup(db, pockets, tool_ring, thumb_baker)
	diy_modal.setup(db, pockets, diy, thumb_baker, catalog)
	critterpedia_modal.setup(db, critterpedia, clock, thumb_baker)
	museum_modal.setup(db, pockets, museum, thumb_baker)


func setup_m3(db: Variant, pockets: Variant, wallet: Variant, clock: Variant, onboarding: Variant, _shop: Variant, nook_stop: Variant, home: Variant, _turnips: Variant, mailbox: Variant, thumb_baker: Variant = null) -> void:
	if cabin_shelf_tray != null:
		cabin_shelf_tray.setup(db, thumb_baker)
	if cabin_ledger_modal != null:
		cabin_ledger_modal.setup(db, thumb_baker)
	nook_stop_modal.setup(db, wallet, nook_stop, home, onboarding, clock, thumb_baker)
	home_modal.setup(db, pockets, wallet, home, onboarding, thumb_baker)
	mailbox_modal.setup(db, mailbox, thumb_baker)


func setup_m4(db: Variant, pockets: Variant, wallet: Variant, clock: Variant, town_hall: Variant, construction: Variant, villagers: Variant, mystery_tour: Variant, autonomy: Variant, gateway: Variant, thumb_baker: Variant = null, catalog: ValleyCatalog = null) -> void:
	town_hall_modal.setup(db, town_hall, construction, wallet, villagers, thumb_baker)
	town_hall_modal.tile_map = hud.tile_map
	reactions_ui.setup(db, villagers)
	villager_modal.setup(db, villagers, clock, autonomy, gateway, thumb_baker, catalog)
	gift_picker_modal.setup(db, pockets, thumb_baker)
	airport_modal.setup(pockets, mystery_tour, villagers)
	if settings_modal != null:
		settings_modal.setup(gateway, villagers, db, hud.onboarding)


func setup_m5(db: Variant, closet: Variant, tailor: Variant, designs: Variant, _visitors: Variant, _pockets: Variant, wallet: Variant, _clock: Variant, _thumb_baker: Variant = null, town_hall: Variant = null) -> void:
	tailor_modal.setup(db, closet, tailor, wallet, town_hall)
	design_modal.setup(designs, closet)


func setup_m6(_db: Variant, island_eval: Variant, concert: Variant, home_eval: Variant, _pockets: Variant, diy: Variant = null) -> void:
	town_hall_modal.setup_m6(island_eval, concert, diy)
	home_modal.setup_m6(home_eval)


func setup_m7(_db: Variant, terraforming: Variant, _cafe: Variant, _wallet: Variant, _pockets: Variant, _thumb_baker: Variant = null, island_eval: Variant = null, _world_seed: int = 20260501, _native_flower: String = "rose", designs: Variant = null) -> void:
	terraforming_bar.setup(terraforming, designs)
	if nook_stop_modal != null:
		nook_stop_modal.island_eval = island_eval


func setup_m8(db: Variant, seasonal_events: Variant, clock: Variant, wallet: Variant, pockets: Variant, designs: Variant, villagers: Variant, thumb_baker: Variant = null) -> void:
	if hud != null:
		hud.seasonal_events = seasonal_events
	if shop_modal != null:
		shop_modal.seasonal_events = seasonal_events
	if event_modal != null:
		event_modal.setup(db, seasonal_events, clock, wallet, pockets, designs, villagers, thumb_baker)


func set_event_feedback(ok: bool, text: String, item_id: String = "", delivered_to: String = "") -> void:
	if event_modal != null and event_modal.is_open and event_modal.has_method("set_feedback"):
		event_modal.call("set_feedback", ok, text, item_id, delivered_to)
	else:
		show_toast(text)


func setup_interior(game: Node, catalog: ValleyCatalog, db: Variant, pockets: Variant, home: Variant, stage: Variant, ctrl: Node, actor: ValleyResidentActor, thumb_baker: Variant = null) -> void:
	decor_ui.setup(game, catalog, db, pockets, home, stage, ctrl, actor, thumb_baker)


func setup_outdoor_decor(game: Node, catalog: ValleyCatalog, db: Variant, tile_map: Variant, outdoor_root: Node3D, ctrl: Node, actor: ValleyResidentActor, autonomy: Variant = null, pockets: Variant = null, thumb_baker: Variant = null, world_props: Variant = null) -> void:
	if outdoor_decor_ui != null:
		outdoor_decor_ui.setup(game, catalog, db, tile_map, outdoor_root, ctrl, actor, autonomy, pockets, thumb_baker, world_props)


func is_camera_framing_mode() -> bool:
	return (
		camera_mode != null and camera_mode.is_open
		and (photo_album_modal == null or not photo_album_modal.is_open)
		and (character_studio == null or not character_studio.visible)
	)


func setup_camera_mode(cam_rig: Variant, onboarding: Variant, clock: Variant) -> void:
	camera_mode.setup(cam_rig, onboarding, clock, hud)


func setup_renovation(p_kernel: Node, p_catalog: ValleyCatalog = null) -> void:
	if renovation_modal != null:
		renovation_modal.setup(p_kernel, p_catalog)


func is_any_modal_open() -> bool:
	return daily_book.visible or profile_editor.visible or pocket_modal.is_open or nook_phone.is_open or miles_modal.is_open \
		or map_modal.is_open or passport_modal.is_open or onboarding_ui.visible \
		or tool_ring_ui.is_open or diy_modal.is_open or critterpedia_modal.is_open or museum_modal.is_open \
		or (cabin_shelf_tray != null and cabin_shelf_tray.is_open) or (cabin_ledger_modal != null and cabin_ledger_modal.is_open) \
		or nook_stop_modal.is_open or home_modal.is_open or (renovation_modal != null and renovation_modal.is_open) or mailbox_modal.is_open \
		or camera_mode.is_open or decor_ui.is_open or (outdoor_decor_ui != null and outdoor_decor_ui.is_open) \
		or (photo_album_modal != null and photo_album_modal.is_open) or (settings_modal != null and settings_modal.is_open) \
		or (save_manager_modal != null and save_manager_modal.is_open) \
		or (character_studio != null and character_studio.visible) \
		or town_hall_modal.is_open or reactions_ui.is_open or villager_modal.is_open or gift_picker_modal.is_open or airport_modal.is_open \
		or tailor_modal.is_open or design_modal.is_open or (concert_modal != null and concert_modal.is_open) or (event_modal != null and event_modal.is_open)


func is_input_blocked() -> bool:
	return is_any_modal_open() or dialogue.is_open or (context_menu != null and context_menu.is_open)


func open_context_menu(screen_pos: Vector2, actions: Array[Dictionary], ticket: Dictionary = {}) -> void:
	if context_menu != null:
		context_menu.open_at(screen_to_ui(screen_pos), actions, ticket)


func close_context_menu() -> void:
	if context_menu != null:
		context_menu.close_menu()


func set_world_hover(screen_pos: Vector2, label: String, icon_name: String = "") -> void:
	if context_menu != null:
		if is_input_blocked() or _hovering_blocking_ui:
			context_menu.clear_hover_hint()
		else:
			context_menu.set_hover_hint(screen_to_ui(screen_pos), label, icon_name)


func close_all_modals(immediate: bool = false) -> void:
	var prev_imm := IsleMotionScript.force_immediate_close
	if immediate:
		IsleMotionScript.force_immediate_close = true
	daily_book.hide()
	profile_editor.hide()
	if context_menu != null: context_menu.close_menu(); context_menu.clear_hover_hint()
	if cabin_shelf_tray != null and cabin_shelf_tray.is_open: cabin_shelf_tray.close_tray()
	if cabin_ledger_modal != null and cabin_ledger_modal.is_open: cabin_ledger_modal.close_modal()
	if pocket_modal.is_open: pocket_modal.close_modal()
	if nook_phone.is_open: nook_phone.close_phone()
	if miles_modal.is_open: miles_modal.close_modal()
	if map_modal.is_open: map_modal.close_modal()
	if passport_modal.is_open: passport_modal.close_modal()
	if tool_ring_ui.is_open: tool_ring_ui.close_ring()
	if diy_modal.is_open: diy_modal.close_modal()
	if critterpedia_modal.is_open: critterpedia_modal.close_modal()
	if museum_modal.is_open: museum_modal.close_modal()
	if nook_stop_modal.is_open: nook_stop_modal.close_modal()
	if home_modal.is_open: home_modal.close_modal()
	if renovation_modal != null and renovation_modal.is_open: renovation_modal.close_modal()
	if mailbox_modal.is_open: mailbox_modal.close_modal()
	if camera_mode.is_open: camera_mode.close_mode()
	if decor_ui.is_open: decor_ui.close_mode()
	if town_hall_modal.is_open: town_hall_modal.close_modal()
	if reactions_ui.is_open: reactions_ui.close_wheel()
	if villager_modal.is_open: villager_modal.close_modal()
	if gift_picker_modal.is_open: gift_picker_modal.close_modal()
	if airport_modal.is_open: airport_modal.close_modal()
	if tailor_modal.is_open: tailor_modal.close_modal()
	if design_modal.is_open: design_modal.close_modal()
	if concert_modal != null and concert_modal.is_open: concert_modal.close_modal()
	if event_modal != null and event_modal.is_open: event_modal.close_modal()
	if outdoor_decor_ui != null and outdoor_decor_ui.is_open: outdoor_decor_ui.close_mode()
	if photo_album_modal != null and photo_album_modal.is_open: photo_album_modal.close_modal()
	if settings_modal != null and settings_modal.is_open: settings_modal.close_modal()
	if save_manager_modal != null and save_manager_modal.is_open and save_manager_modal.mode != "startup": save_manager_modal.close_modal()
	if character_studio != null and character_studio.visible: character_studio.hide()
	IsleMotionScript.force_immediate_close = prev_imm
	_sync_hud_modal_flags()


func open_cabin_shelf_tray(p_title: String, p_department: String, p_entries: Array[Dictionary], p_anchor_ui: Vector2, p_wallet_total: int, p_on_buy: Callable = Callable()) -> void:
	close_all_modals(true)
	if cabin_shelf_tray != null:
		cabin_shelf_tray.open_tray(p_title, p_department, p_entries, p_anchor_ui, p_wallet_total, p_on_buy)
	_sync_hud_modal_flags()


func open_cabin_ledger(initial_tab: String, data: Dictionary, callbacks: Dictionary = {}) -> void:
	close_all_modals(true)
	if cabin_ledger_modal != null:
		cabin_ledger_modal.open_modal(initial_tab, data, callbacks)
	_sync_hud_modal_flags()


func open_photo_album() -> void:
	close_all_modals(true)
	if photo_album_modal != null:
		photo_album_modal.open_modal()
	_sync_hud_modal_flags()


func open_almanac() -> void:
	close_all_modals(true)
	if mailbox_modal != null:
		mailbox_modal.open_almanac()
		IsleMotionScript.animate_modal_open(mailbox_modal)
	_sync_hud_modal_flags()


func open_settings() -> void:
	close_all_modals(true)
	if settings_modal != null:
		settings_modal.open_modal()
		IsleMotionScript.animate_modal_open(settings_modal, 0.165)
	_sync_hud_modal_flags()


func open_save_manager_startup(store: Variant, focus_slot_id: String = "") -> void:
	close_all_modals(true)
	if onboarding_ui != null and onboarding_ui.visible:
		onboarding_ui.close_ui()
	if save_manager_modal != null:
		save_manager_modal.setup(store)
		save_manager_modal.open_startup(focus_slot_id)
	_sync_hud_modal_flags()


func open_save_manager_ingame(store: Variant, active_slot: String, read_only: bool, recovered_backup: bool, live_world_getter: Callable = Callable(), is_volatile: bool = false) -> void:
	close_all_modals(true)
	if save_manager_modal != null:
		save_manager_modal.setup(store)
		save_manager_modal.open_ingame(active_slot, read_only, recovered_backup, live_world_getter, is_volatile)
	_sync_hud_modal_flags()


func open_outdoor_decor_place(slot_idx: int, item_id: String, variant: String = "") -> void:
	close_all_modals(true)
	if outdoor_decor_ui != null:
		outdoor_decor_ui.begin_place_from_pocket(slot_idx, item_id, variant)
	_sync_hud_modal_flags()


func open_outdoor_decor_edit(pid: String) -> void:
	close_all_modals(true)
	if outdoor_decor_ui != null:
		outdoor_decor_ui.begin_edit_existing(pid)
	_sync_hud_modal_flags()


func open_character_studio(maker: Variant, initial_recipe: Dictionary, display_name: String, keep_onboarding_open: bool = false, wardrobe_access: Variant = null, source_tag: String = "") -> void:
	if not keep_onboarding_open:
		close_all_modals(true)
	if character_studio != null and character_studio.has_method("begin_isle_player"):
		var vs := ui_viewport_size if (ui_viewport_size.x >= 10.0 and ui_viewport_size.y >= 10.0) else (get_ui_viewport().get_visible_rect().size if get_ui_viewport() != null else Vector2(660.0, 414.0))
		if vs.x >= 10.0 and vs.y >= 10.0 and character_studio.has_method("adapt_to_viewport"):
			character_studio.call("adapt_to_viewport", vs)
		character_studio.call("begin_isle_player", maker, initial_recipe, display_name, wardrobe_access != null, wardrobe_access if wardrobe_access != null else {}, source_tag)
	_sync_hud_modal_flags()


func close_character_studio() -> void:
	if character_studio != null and character_studio.visible:
		character_studio.hide()
	_sync_hud_modal_flags()


func open_event_modal(p_event_id: String = "", p_subtab: int = 0) -> void:
	close_all_modals(true)
	event_modal.open_modal(p_event_id, p_subtab)
	_sync_hud_modal_flags()


func open_cafe(_initial_mode: String = "dine_in") -> void:
	# Cafe modal stripped from core gameplay UX.
	pass


func sync_terraforming_bar(active: bool, target_ok: bool = true) -> void:
	if terraforming_bar != null:
		terraforming_bar.target_valid = target_ok
		terraforming_bar.set_bar_active(active and not is_any_modal_open() and not dialogue.is_open)


func open_concert(_p_mode: String = "live_concert") -> void:
	# Concert / jukebox modal stripped from core gameplay UX.
	pass


func open_tailor(p_mode: String = "wardrobe", p_base_recipe: Dictionary = {}) -> void:
	if p_mode == "shop":
		# Pure-UI tailor shop stripped; clothing is purchased physically in Management Cabin.
		return
	close_all_modals(true)
	tailor_modal.open_modal("wardrobe", p_base_recipe)
	_sync_hud_modal_flags()


func open_design_studio(p_base_recipe: Dictionary = {}) -> void:
	close_all_modals(true)
	design_modal.open_modal(p_base_recipe)
	_sync_hud_modal_flags()


func open_visitor(_p_visitor_id: String, _p_native_fruit: String = "fruit_apple") -> void:
	# Plaza stall visitor modal stripped from core gameplay UX.
	pass


func open_town_hall(tab: String = "tune") -> void:
	close_all_modals(true)
	town_hall_modal.open_modal(tab)
	IsleMotionScript.animate_modal_open(town_hall_modal, 0.185)
	_sync_hud_modal_flags()


func toggle_reactions() -> void:
	if onboarding_ui.visible or dialogue.is_open:
		return
	if reactions_ui.is_open:
		reactions_ui.close_wheel()
	else:
		close_all_modals(true)
		reactions_ui.open_wheel()
	_sync_hud_modal_flags()


func open_villagers(focus_vid: String = "") -> void:
	close_all_modals(true)
	villager_modal.open_modal(focus_vid)
	IsleMotionScript.animate_modal_open(villager_modal, 0.185)
	_sync_hud_modal_flags()


func open_gift_picker(vid: String, disp_name: String) -> void:
	close_all_modals(true)
	gift_picker_modal.open_for_villager(vid, disp_name)
	gift_picker_opened.emit(vid)
	if gift_picker_modal.is_open:
		IsleMotionScript.animate_modal_open(gift_picker_modal, 0.165)
	_sync_hud_modal_flags()


func open_airport() -> void:
	close_all_modals(true)
	airport_modal.open_modal()
	IsleMotionScript.animate_modal_open(airport_modal, 0.185)
	_sync_hud_modal_flags()


func open_decor_mode() -> void:
	close_all_modals(true)
	decor_ui.open_mode()
	_sync_hud_modal_flags()


func open_camera_mode() -> void:
	close_all_modals(true)
	camera_mode.open_mode()
	_sync_hud_modal_flags()


func open_shop(_tab: String = "buy", _dropoff: bool = false, _nat_fruit: String = "fruit_apple", _cabinet: Dictionary = {}) -> void:
	# Pure-UI shop modal removed; Management Cabin uses physical displays + shelf tray + ledger.
	pass


func open_nook_stop(tab: String = "abd") -> void:
	close_all_modals(true)
	nook_stop_modal.open_modal(tab)
	IsleMotionScript.animate_modal_open(nook_stop_modal)
	_sync_hud_modal_flags()


func open_home(tab: String = "storage") -> void:
	close_all_modals(true)
	home_modal.open_modal(tab)
	IsleMotionScript.animate_modal_open(home_modal)
	_sync_hud_modal_flags()


func open_renovation(tab: String = "structure") -> void:
	close_all_modals(true)
	if renovation_modal != null:
		renovation_modal.open_modal(tab)
		IsleMotionScript.animate_modal_open(renovation_modal)
	_sync_hud_modal_flags()


func open_mailbox() -> void:
	close_all_modals(true)
	mailbox_modal.open_modal()
	IsleMotionScript.animate_modal_open(mailbox_modal)
	_sync_hud_modal_flags()


func toggle_tool_ring() -> void:
	if onboarding_ui.visible or dialogue.is_open:
		return
	if tool_ring_ui.is_open:
		tool_ring_ui.close_ring()
	else:
		close_all_modals(true)
		tool_ring_ui.open_ring()
		IsleMotionScript.animate_modal_open(tool_ring_ui, 0.15)
	_sync_hud_modal_flags()


func open_diy(at_workbench: bool = true, initial_tab: String = "", station_mode: String = "") -> void:
	close_all_modals(true)
	diy_modal.open_modal(at_workbench, initial_tab, station_mode)
	IsleMotionScript.animate_modal_open(diy_modal)
	_sync_hud_modal_flags()


func open_critterpedia(tab_id: String = "fish") -> void:
	close_all_modals(true)
	critterpedia_modal.open_modal(tab_id)
	IsleMotionScript.animate_modal_open(critterpedia_modal)
	_sync_hud_modal_flags()


func open_museum(blurb: String = "") -> void:
	close_all_modals(true)
	museum_modal.open_modal(blurb)
	IsleMotionScript.animate_modal_open(museum_modal)
	_sync_hud_modal_flags()


func toggle_pockets() -> void:
	if onboarding_ui.visible or dialogue.is_open:
		return
	if pocket_modal.is_open:
		pocket_modal.close_modal()
	else:
		close_all_modals(true)
		pocket_modal.open_modal()
		IsleMotionScript.animate_modal_open(pocket_modal, 0.165)
	_sync_hud_modal_flags()


func toggle_phone() -> void:
	if onboarding_ui.visible or dialogue.is_open:
		return
	if nook_phone.is_open:
		nook_phone.close_phone()
	else:
		close_all_modals(true)
		nook_phone.open_phone()
	_sync_hud_modal_flags()


func open_miles() -> void:
	close_all_modals(true)
	miles_modal.open_modal()
	IsleMotionScript.animate_modal_open(miles_modal)
	_sync_hud_modal_flags()


func open_map() -> void:
	close_all_modals(true)
	var pc: Vector2i = _player_cell_getter.call() if _player_cell_getter.is_valid() else Vector2i(56, 60)
	map_modal.open_modal(pc)
	IsleMotionScript.animate_modal_open(map_modal)
	_sync_hud_modal_flags()


func open_passport() -> void:
	close_all_modals(true)
	passport_modal.open_modal()
	IsleMotionScript.animate_modal_open(passport_modal)
	_sync_hud_modal_flags()


func open_dialogue(pages: Array, on_done: Callable = Callable()) -> void:
	close_all_modals(true)
	dialogue.open_pages(pages, on_done)
	_sync_hud_modal_flags()


func show_toast(msg: String) -> void:
	hud.show_toast(msg)


func refresh_all_views() -> void:
	hud.rebuild_minimap_texture()
	pocket_modal.refresh()
	miles_modal.refresh()
	if map_modal.is_open:
		map_modal.rebuild_texture()
		map_modal.queue_redraw()
	if passport_modal.is_open:
		passport_modal.queue_redraw()
	if nook_phone.is_open:
		nook_phone.queue_redraw()
	if tool_ring_ui.is_open:
		tool_ring_ui.queue_redraw()
	if diy_modal.is_open:
		diy_modal.refresh()
	if critterpedia_modal.is_open:
		critterpedia_modal.queue_redraw()
	if museum_modal.is_open:
		museum_modal.queue_redraw()
	if cabin_shelf_tray != null and cabin_shelf_tray.is_open:
		cabin_shelf_tray.queue_redraw()
	if cabin_ledger_modal != null and cabin_ledger_modal.is_open:
		cabin_ledger_modal.queue_redraw()
	if nook_stop_modal.is_open:
		nook_stop_modal.queue_redraw()
	if home_modal.is_open:
		home_modal.queue_redraw()
	if renovation_modal != null and renovation_modal.is_open:
		renovation_modal.refresh()
	if mailbox_modal.is_open:
		mailbox_modal.queue_redraw()
	if decor_ui.is_open:
		decor_ui.refresh()
	if outdoor_decor_ui != null and outdoor_decor_ui.is_open:
		outdoor_decor_ui.refresh()
	if town_hall_modal.is_open:
		town_hall_modal.queue_redraw()
	if reactions_ui.is_open:
		reactions_ui.queue_redraw()
	if villager_modal.is_open:
		villager_modal.queue_redraw()
	if gift_picker_modal.is_open:
		gift_picker_modal.queue_redraw()
	if airport_modal.is_open:
		airport_modal.queue_redraw()
	if tailor_modal.is_open:
		tailor_modal.queue_redraw()
	if design_modal.is_open:
		design_modal.queue_redraw()
	if concert_modal != null and concert_modal.is_open:
		concert_modal.queue_redraw()
	if event_modal != null and event_modal.is_open:
		event_modal.queue_redraw()
	if photo_album_modal != null and photo_album_modal.is_open:
		photo_album_modal.refresh_photos()
		photo_album_modal.queue_redraw()
	if settings_modal != null and settings_modal.is_open:
		settings_modal.queue_redraw()
	if save_manager_modal != null and save_manager_modal.is_open:
		save_manager_modal.queue_redraw()
	if terraforming_bar != null and terraforming_bar.is_active:
		terraforming_bar.queue_redraw()


func run_room_transition(swap_cb: Callable) -> void:
	## Authentic 90ms warm-ink fade-in -> swap -> 150ms fade-out (synchronous & zero-frame in headless/tests).
	if not swap_cb.is_valid():
		return
	if room_wipe_rect == null or DisplayServer.get_name() == "headless" or not is_inside_tree():
		swap_cb.call()
		return
	if _room_wipe_active:
		swap_cb.call()
		return
	_room_wipe_active = true
	if is_instance_valid(_room_wipe_tw):
		_room_wipe_tw.kill()
	room_wipe_rect.visible = true
	room_wipe_rect.color = Color(0.18, 0.14, 0.12, 0.0)
	_room_wipe_tw = create_tween()
	_room_wipe_tw.tween_property(room_wipe_rect, "color:a", 0.90, 0.09).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_room_wipe_tw.tween_callback(func() -> void:
		if swap_cb.is_valid():
			swap_cb.call()
	)
	_room_wipe_tw.tween_property(room_wipe_rect, "color:a", 0.0, 0.15).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	_room_wipe_tw.tween_callback(func() -> void:
		room_wipe_rect.visible = false
		_room_wipe_active = false
	)


func pulse_room_reveal() -> void:
	## Soft warm-ink reveal veil for direct synchronous interior entries/exits in live GUI mode.
	if room_wipe_rect == null or DisplayServer.get_name() == "headless" or not is_inside_tree() or _room_wipe_active:
		return
	if is_instance_valid(_room_wipe_tw):
		_room_wipe_tw.kill()
	room_wipe_rect.visible = true
	room_wipe_rect.color = Color(0.18, 0.14, 0.12, 0.88)
	_room_wipe_tw = create_tween()
	_room_wipe_tw.tween_property(room_wipe_rect, "color:a", 0.0, 0.17).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_room_wipe_tw.tween_callback(func() -> void:
		room_wipe_rect.visible = false
	)


func _sync_hud_modal_flags() -> void:
	hud.modal_blocking = is_any_modal_open()
	hud.dialogue_open = dialogue.is_open
	hud.visible = (not camera_mode.is_open) and (not decor_ui.is_open) and (outdoor_decor_ui == null or not outdoor_decor_ui.is_open) and (character_studio == null or not character_studio.visible)
	hud._layout_controls()
	hud.queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var ke := event as InputEventKey
	if not ke.pressed or ke.echo:
		return
	if daily_book.visible:
		if ke.keycode == KEY_ESCAPE:
			daily_book.hide()
			get_viewport().set_input_as_handled()
		return
	if profile_editor.visible:
		if ke.keycode == KEY_ESCAPE:
			profile_editor.hide()
			ValleyPocketUiTheme.play_sfx("close", self)
			get_viewport().set_input_as_handled()
		return
	var ui_vp := get_ui_viewport()
	var focus_ctrl := ui_vp.gui_get_focus_owner() if ui_vp != null else null
	if focus_ctrl == null and get_viewport() != null:
		focus_ctrl = get_viewport().gui_get_focus_owner()
	if focus_ctrl is LineEdit or focus_ctrl is TextEdit:
		return
	if onboarding_ui.visible or dialogue.is_open or (character_studio != null and character_studio.visible) or (save_manager_modal != null and save_manager_modal.is_open):
		if ke.keycode == KEY_ESCAPE and character_studio != null and character_studio.visible:
			close_character_studio()
			get_viewport().set_input_as_handled()
		return
	var decor_blocking := decor_ui.is_open or (outdoor_decor_ui != null and outdoor_decor_ui.is_open) or camera_mode.is_open
	if decor_blocking:
		return
	if context_menu != null and context_menu.is_open:
		return
	var any_modal := is_any_modal_open()
	match ke.keycode:
		KEY_ESCAPE:
			if any_modal:
				close_all_modals()
				ValleyPocketUiTheme.play_sfx("close", self)
				get_viewport().set_input_as_handled()
			elif terraforming_bar != null and terraforming_bar.is_active:
				terraform_exit_requested.emit()
				ValleyPocketUiTheme.play_sfx("close", self)
				get_viewport().set_input_as_handled()
		KEY_TAB, KEY_I:
			if not any_modal or pocket_modal.is_open:
				toggle_pockets()
				get_viewport().set_input_as_handled()
		KEY_P:
			if (not any_modal or nook_phone.is_open) and (hud.onboarding == null or hud.onboarding.phone_unlocked):
				toggle_phone()
				get_viewport().set_input_as_handled()
		KEY_M:
			if (not any_modal or map_modal.is_open) and (hud.onboarding == null or hud.onboarding.phone_unlocked):
				if map_modal.is_open:
					map_modal.close_modal()
				else:
					open_map()
				get_viewport().set_input_as_handled()
		KEY_T, KEY_R:
			if not any_modal or tool_ring_ui.is_open:
				toggle_tool_ring()
				get_viewport().set_input_as_handled()
		KEY_Z:
			if not any_modal or reactions_ui.is_open:
				toggle_reactions()
				get_viewport().set_input_as_handled()
		KEY_H:
			if hud.in_interior and hud.interior_editable and not any_modal:
				open_decor_mode()
				get_viewport().set_input_as_handled()
		KEY_F, KEY_SPACE:
			if not any_modal:
				interact_requested.emit()
				get_viewport().set_input_as_handled()
