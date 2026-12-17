extends CanvasLayer
class_name IsleUiRoot
## Top-level UI coordinator for MaiValley ACNH Isle mode.
## Mounts IsleHud, IsleDialogueBox, IslePocketModal, IsleNookPhone, IsleNookMilesModal,
## IsleMapModal, IslePassportModal, and IsleOnboardingUi, enforcing modal exclusivity
## and silent keyboard shortcuts (zero on-screen keycap clutter).

const IsleHudScript = preload("res://scripts/isle/ui/isle_hud.gd")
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

signal interact_requested()
signal pocket_action_requested(action: String, slot_idx: int, extra: Dictionary)
signal phone_app_requested(app_id: String)
signal claim_plus_requested(slot_idx: int)
signal claim_milestone_requested(mid: String, tier_idx: int)
signal claim_all_miles_requested()
signal title_changed(prefix: String, suffix: String)
signal checkin_completed(player_name: String, preset_id: String, hemisphere: String, layout_idx: int)
signal island_named(chosen_name: String)
signal tool_ring_slot_chosen(ring_idx: int)
signal tool_unequip_requested()
signal diy_craft_requested(recipe_id: String, batch_qty: int)
signal museum_assess_requested()
signal museum_donate_requested(slot_indices: Array)

var hud: IsleHudScript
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

var _player_cell_getter: Callable = Callable()
var _last_vp_size: Vector2 = Vector2.ZERO


func _process(_delta: float) -> void:
	if get_viewport() != null:
		var vs := get_viewport().get_visible_rect().size
		if vs != _last_vp_size and vs.x >= 10.0 and vs.y >= 10.0:
			_sync_viewport_sizes()


func _sync_viewport_sizes() -> void:
	if get_viewport() == null:
		return
	var vs := get_viewport().get_visible_rect().size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_last_vp_size = vs
	for c in [hud, dialogue, pocket_modal, nook_phone, miles_modal, map_modal, passport_modal, onboarding_ui, tool_ring_ui, diy_modal, critterpedia_modal, museum_modal]:
		if c != null and c is Control:
			var ctrl := c as Control
			ctrl.set_anchors_preset(Control.PRESET_TOP_LEFT)
			ctrl.position = Vector2.ZERO
			ctrl.size = vs
			ctrl.queue_redraw()
	if hud != null:
		hud._layout_controls()


func _ready() -> void:
	layer = 20

	hud = IsleHudScript.new()
	hud.name = "IsleHud"
	add_child(hud)

	dialogue = IsleDialogueBoxScript.new()
	dialogue.name = "IsleDialogueBox"
	add_child(dialogue)

	pocket_modal = IslePocketModalScript.new()
	pocket_modal.name = "IslePocketModal"
	add_child(pocket_modal)

	nook_phone = IsleNookPhoneScript.new()
	nook_phone.name = "IsleNookPhone"
	add_child(nook_phone)

	miles_modal = IsleNookMilesModalScript.new()
	miles_modal.name = "IsleNookMilesModal"
	add_child(miles_modal)

	map_modal = IsleMapModalScript.new()
	map_modal.name = "IsleMapModal"
	add_child(map_modal)

	passport_modal = IslePassportModalScript.new()
	passport_modal.name = "IslePassportModal"
	add_child(passport_modal)

	onboarding_ui = IsleOnboardingUiScript.new()
	onboarding_ui.name = "IsleOnboardingUi"
	add_child(onboarding_ui)

	tool_ring_ui = IsleToolRingUiScript.new()
	tool_ring_ui.name = "IsleToolRingUi"
	add_child(tool_ring_ui)

	diy_modal = IsleDiyModalScript.new()
	diy_modal.name = "IsleDiyModal"
	add_child(diy_modal)

	critterpedia_modal = IsleCritterpediaModalScript.new()
	critterpedia_modal.name = "IsleCritterpediaModal"
	add_child(critterpedia_modal)

	museum_modal = IsleMuseumModalScript.new()
	museum_modal.name = "IsleMuseumModal"
	add_child(museum_modal)

	_sync_viewport_sizes()
	if get_viewport() != null:
		get_viewport().size_changed.connect(_sync_viewport_sizes)

	hud.phone_pressed.connect(func() -> void: toggle_phone())
	hud.pockets_pressed.connect(func() -> void: toggle_pockets())
	hud.tools_pressed.connect(func() -> void: toggle_tool_ring())
	hud.map_pressed.connect(func() -> void: open_map())
	hud.context_action_pressed.connect(func() -> void: interact_requested.emit())

	tool_ring_ui.ring_slot_chosen.connect(func(ri: int) -> void: tool_ring_slot_chosen.emit(ri))
	tool_ring_ui.unequip_requested.connect(func() -> void: tool_unequip_requested.emit())
	tool_ring_ui.closed.connect(_sync_hud_modal_flags)

	diy_modal.craft_requested.connect(func(rid: String, bq: int) -> void: diy_craft_requested.emit(rid, bq))
	diy_modal.closed.connect(_sync_hud_modal_flags)

	critterpedia_modal.closed.connect(_sync_hud_modal_flags)

	museum_modal.assess_requested.connect(func() -> void: museum_assess_requested.emit())
	museum_modal.batch_donate_requested.connect(func(slots: Array) -> void: museum_donate_requested.emit(slots))
	museum_modal.closed.connect(_sync_hud_modal_flags)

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
	onboarding_ui.island_named.connect(func(nm: String) -> void:
		_sync_hud_modal_flags()
		island_named.emit(nm)
	)


func setup_all(db: Variant, tile_map: Variant, clock: Variant, stamina: Variant, nook_miles: Variant, onboarding: Variant, pockets: Variant, wallet: Variant, world_seed: int, cell_getter: Callable, thumb_baker: Variant = null) -> void:
	_player_cell_getter = cell_getter
	hud.setup(db, tile_map, clock, stamina, nook_miles, onboarding, pockets)
	dialogue.setup(db)
	pocket_modal.setup(db, pockets, wallet, onboarding, thumb_baker)
	nook_phone.setup(clock, nook_miles, onboarding, wallet, tile_map)
	miles_modal.setup(db, nook_miles, wallet)
	map_modal.setup(tile_map, onboarding)
	passport_modal.setup(db, onboarding, nook_miles, wallet)
	onboarding_ui.setup(db, world_seed)
	_sync_hud_modal_flags()


func setup_m2(db: Variant, pockets: Variant, clock: Variant, tool_ring: Variant, diy: Variant, critterpedia: Variant, museum: Variant, thumb_baker: Variant = null) -> void:
	tool_ring_ui.setup(db, pockets, tool_ring, thumb_baker)
	diy_modal.setup(db, pockets, diy, thumb_baker)
	critterpedia_modal.setup(db, critterpedia, clock, thumb_baker)
	museum_modal.setup(db, pockets, museum, thumb_baker)


func is_any_modal_open() -> bool:
	return pocket_modal.is_open or nook_phone.is_open or miles_modal.is_open \
		or map_modal.is_open or passport_modal.is_open or onboarding_ui.visible \
		or tool_ring_ui.is_open or diy_modal.is_open or critterpedia_modal.is_open or museum_modal.is_open


func is_input_blocked() -> bool:
	return is_any_modal_open() or dialogue.is_open


func close_all_modals() -> void:
	if pocket_modal.is_open: pocket_modal.close_modal()
	if nook_phone.is_open: nook_phone.close_phone()
	if miles_modal.is_open: miles_modal.close_modal()
	if map_modal.is_open: map_modal.close_modal()
	if passport_modal.is_open: passport_modal.close_modal()
	if tool_ring_ui.is_open: tool_ring_ui.close_ring()
	if diy_modal.is_open: diy_modal.close_modal()
	if critterpedia_modal.is_open: critterpedia_modal.close_modal()
	if museum_modal.is_open: museum_modal.close_modal()
	_sync_hud_modal_flags()


func toggle_tool_ring() -> void:
	if onboarding_ui.visible or dialogue.is_open:
		return
	if tool_ring_ui.is_open:
		tool_ring_ui.close_ring()
	else:
		close_all_modals()
		tool_ring_ui.open_ring()
	_sync_hud_modal_flags()


func open_diy(at_workbench: bool = true) -> void:
	close_all_modals()
	diy_modal.open_modal(at_workbench)
	_sync_hud_modal_flags()


func open_critterpedia(tab_id: String = "fish") -> void:
	close_all_modals()
	critterpedia_modal.open_modal(tab_id)
	_sync_hud_modal_flags()


func open_museum(blurb: String = "") -> void:
	close_all_modals()
	museum_modal.open_modal(blurb)
	_sync_hud_modal_flags()


func toggle_pockets() -> void:
	if onboarding_ui.visible or dialogue.is_open:
		return
	if pocket_modal.is_open:
		pocket_modal.close_modal()
	else:
		close_all_modals()
		pocket_modal.open_modal()
	_sync_hud_modal_flags()


func toggle_phone() -> void:
	if onboarding_ui.visible or dialogue.is_open:
		return
	if nook_phone.is_open:
		nook_phone.close_phone()
	else:
		close_all_modals()
		nook_phone.open_phone()
	_sync_hud_modal_flags()


func open_miles() -> void:
	close_all_modals()
	miles_modal.open_modal()
	_sync_hud_modal_flags()


func open_map() -> void:
	close_all_modals()
	var pc: Vector2i = _player_cell_getter.call() if _player_cell_getter.is_valid() else Vector2i(56, 60)
	map_modal.open_modal(pc)
	_sync_hud_modal_flags()


func open_passport() -> void:
	close_all_modals()
	passport_modal.open_modal()
	_sync_hud_modal_flags()


func open_dialogue(pages: Array, on_done: Callable = Callable()) -> void:
	close_all_modals()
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


func _sync_hud_modal_flags() -> void:
	hud.modal_blocking = is_any_modal_open()
	hud.dialogue_open = dialogue.is_open
	hud.queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var ke := event as InputEventKey
	if not ke.pressed or ke.echo:
		return
	if onboarding_ui.visible or dialogue.is_open:
		return
	match ke.keycode:
		KEY_ESCAPE:
			if is_any_modal_open():
				close_all_modals()
				get_viewport().set_input_as_handled()
		KEY_TAB, KEY_I:
			toggle_pockets()
			get_viewport().set_input_as_handled()
		KEY_P:
			if hud.onboarding == null or hud.onboarding.phone_unlocked:
				toggle_phone()
				get_viewport().set_input_as_handled()
		KEY_M:
			if hud.onboarding == null or hud.onboarding.phone_unlocked:
				open_map()
				get_viewport().set_input_as_handled()
		KEY_T, KEY_R:
			toggle_tool_ring()
			get_viewport().set_input_as_handled()
		KEY_E, KEY_SPACE:
			if not is_any_modal_open():
				interact_requested.emit()
				get_viewport().set_input_as_handled()
