extends Node
class_name ValleyGameplayRuntime
const ToyboxSfx = preload("res://scripts/valley_toybox_sfx.gd")
## Mai Valley Stage 2 · Unified Gameplay Runtime Assembly
## Wires all Stage 1 modules into world_session, drives 1:1 real-time clock,
## deterministic weather & 4 pixel world phenomena, visual lighting preview isolation,
## resident gateway lifecycle, living loops (fishing/foraging/garden/needs), and gift offers.

const EconomyScript = preload("res://scripts/valley_economy.gd")
const ShopCatalogScript = preload("res://scripts/valley_shop_catalog.gd")
const GardenServiceScript = preload("res://scripts/valley_garden_service.gd")
const FishEncyclopediaScript = preload("res://scripts/valley_fish_encyclopedia.gd")
const FishingActivityScript = preload("res://scripts/valley_fishing_activity.gd")
const ForagingActivityScript = preload("res://scripts/valley_foraging_activity.gd")
const CookingActivityScript = preload("res://scripts/valley_cooking_activity.gd")
const SharedActivityScript = preload("res://scripts/valley_shared_activity.gd")
const HouseholdServiceScript = preload("res://scripts/valley_household_service.gd")
const ResidentNeedsScript = preload("res://scripts/valley_resident_needs.gd")
const ResidentGatewayScript = preload("res://scripts/valley_resident_gateway.gd")
const ResidentEventsScript = preload("res://scripts/valley_resident_events.gd")
const PrivateChatStoreScript = preload("res://scripts/valley_private_chat_store.gd")
const WeatherModelScript = preload("res://scripts/valley_weather_model.gd")
const DailyCycleScript = preload("res://scripts/valley_daily_cycle.gd")
const LightingPreviewScript = preload("res://scripts/valley_lighting_preview.gd")
const ItemPolicyScript = preload("res://scripts/valley_item_policy.gd")
const FishGeneratorScript = preload("res://scripts/valley_fish_generator.gd")
const TradeServiceScript = preload("res://scripts/valley_trade_service.gd")
const WorldVisualsScript = preload("res://scripts/valley_world_visuals.gd")
const OnboardingStateScript = preload("res://scripts/valley_onboarding_state.gd")
const IslandLayoutsScript = preload("res://scripts/valley_island_layouts.gd")
const MilestonesScript = preload("res://scripts/valley_island_milestones.gd")
const MailboxServiceScript = preload("res://scripts/valley_mailbox_service.gd")
const ResidentWishesScript = preload("res://scripts/valley_resident_wishes.gd")
const IslandProjectsScript = preload("res://scripts/valley_island_projects.gd")
const ThemeUI = preload("res://scripts/valley_pocket_ui_theme.gd")

const COTTAGE_UPGRADE_COST: int = 800

signal clock_ticked(snapshot: Dictionary)
signal weather_updated(sample: Dictionary)
signal fishing_event_emitted(ev: Dictionary)
signal cooking_completed(dish_result: Dictionary)
signal private_chat_changed(char_id: String, message: Dictionary, unread_count: int)
signal pending_gift_changed(offers: Array)
signal onboarding_changed(phase: String, state: Dictionary)
signal settlement_upgraded(stage: String)
signal mailbox_updated()
signal wishes_updated()
signal island_projects_updated()

var game: Control = null
var scene_loader: ValleySceneLoader = null
var autonomy_director: ValleyAutonomousLifeDirector = null
var world_session = null

# --- Registered Stage 1 Gameplay Modules ---
var economy = null
var shop_catalog = null
var garden = null
var encyclopedia = null
var fishing = null
var foraging = null
var cooking = null
var shared_activity = null
var household = null
var resident_needs = null
var gateway: Node = null
var events = null
var private_chat = null
var _private_chat_adapter: PrivateChatModuleAdapter = null
var onboarding = null
var milestones = null
var mailbox = null
var wishes = null
var island_projects = null

# --- Supporting Pure Services ---
var weather_model = null
var daily_cycle = null
var lighting_preview = null
var item_policy = null
var fish_generator = null
var trade_service = null

# --- World Phenomenon Overlay & Timers ---
var phenomenon_overlay: PhenomenonOverlayControl = null
var world_visuals: Node3D = null
var last_clock_snapshot: Dictionary = {}
var last_weather_sample: Dictionary = {}
var active_guest_owner_meta: Dictionary = {}
var _pending_guest_return_postcards: Array[Dictionary] = []
var current_phenomenon: String = ""
var current_phenomenon_label: String = ""
var pending_resident_gifts: Array[Dictionary] = []

var _clock_accum: float = 0.0
var _needs_accum: float = 0.0
var _wish_eval_accum: float = 0.0
var _wish_bubble_cd_ms: Dictionary = {} # cid -> next allowed msec
var _meteor_gaze_accum: float = 0.0
var _is_ready_bound: bool = false


class PrivateChatModuleAdapter extends RefCounted:
	var store = null

	func _init(p_store) -> void:
		store = p_store

	func export_state() -> Dictionary:
		if store == null:
			return {}
		return {"slot": String(store.get_slot())}

	func import_state(raw: Dictionary) -> void:
		if store == null:
			return
		var s: String = String(raw.get("slot", "")).strip_edges()
		if not s.is_empty():
			store.set_slot(s)


class PhenomenonOverlayControl extends Control:
	const RAINBOW_BANDS: Array[Color] = [
		Color("#F3B5B5"),
		Color("#F6CCA8"),
		Color("#F6E9A8"),
		Color("#C5E5BA"),
		Color("#B2DCE8"),
		Color("#BCC4EA"),
		Color("#D8BCEB"),
	]
	const METEOR_CORE: Color = Color("#FFF9E4")
	const METEOR_TAIL: Color = Color("#F5D89B")
	const FIREFLY_GLOW: Color = Color("#EBF59A")
	const FIREFLY_CORE: Color = Color("#FFFCE0")
	const SNOW_FLAKE: Color = Color("#F6F4EE")
	const SNOW_SPARKLE: Color = Color("#FFFDF6")

	var active_phenomenon: String = ""
	var suppressed: bool = false
	var is_indoor: bool = false
	var sim_time: float = 0.0
	var _meteors: Array[Dictionary] = []
	var _fireflies: Array[Dictionary] = []
	var _snowflakes: Array[Dictionary] = []
	var _sparkles: Array[Dictionary] = []
	var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

	func _init() -> void:
		name = "WorldPhenomenonOverlay"
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		_rng.seed = 20260419
		for i in range(18):
			_fireflies.append({
				"nx": _rng.randf_range(0.08, 0.92),
				"ny": _rng.randf_range(0.56, 0.88),
				"phase": _rng.randf_range(0.0, TAU),
				"speed": _rng.randf_range(0.6, 1.3),
				"drift": _rng.randf_range(8.0, 22.0),
			})
		for j in range(28):
			_snowflakes.append({
				"nx": _rng.randf_range(0.02, 0.98),
				"ny": _rng.randf_range(0.0, 1.0),
				"vy": _rng.randf_range(0.045, 0.09),
				"vx": _rng.randf_range(-0.012, 0.018),
				"phase": _rng.randf_range(0.0, TAU),
				"sz": 2.0 if (j % 3 != 0) else 3.0,
			})

	func set_phenomenon_state(phenom: String, p_suppressed: bool, p_indoor: bool) -> void:
		var clean: String = phenom.strip_edges().to_lower()
		if clean != active_phenomenon or p_suppressed != suppressed or p_indoor != is_indoor:
			active_phenomenon = clean
			suppressed = p_suppressed
			is_indoor = p_indoor
			visible = (not active_phenomenon.is_empty()) and (not suppressed) and (not is_indoor)
			queue_redraw()

	func _process(delta: float) -> void:
		if not visible or active_phenomenon.is_empty() or suppressed or is_indoor:
			return
		var dt: float = minf(delta, 0.1)
		sim_time += dt
		if active_phenomenon == "meteor_shower":
			_step_meteors(dt)
		elif active_phenomenon == "first_snow":
			_step_first_snow(dt)
		queue_redraw()

	func _step_meteors(dt: float) -> void:
		if _meteors.size() < 4 and _rng.randf() < dt * 1.1:
			_meteors.append({
				"nx": _rng.randf_range(0.14, 0.92),
				"ny": _rng.randf_range(0.03, 0.16),
				"vx": _rng.randf_range(-0.34, -0.22),
				"vy": _rng.randf_range(0.11, 0.17),
				"age": 0.0,
				"life": _rng.randf_range(0.75, 1.25),
			})
		for i in range(_meteors.size() - 1, -1, -1):
			var m: Dictionary = _meteors[i]
			m["age"] = float(m["age"]) + dt
			m["nx"] = float(m["nx"]) + float(m["vx"]) * dt
			m["ny"] = float(m["ny"]) + float(m["vy"]) * dt
			if float(m["age"]) >= float(m["life"]):
				_meteors.remove_at(i)
			else:
				_meteors[i] = m

	func _step_first_snow(dt: float) -> void:
		for i in range(_snowflakes.size()):
			var fl: Dictionary = _snowflakes[i]
			fl["ny"] = float(fl["ny"]) + float(fl["vy"]) * dt
			fl["nx"] = fposmod(float(fl["nx"]) + (float(fl["vx"]) + sin(sim_time * 1.4 + float(fl["phase"])) * 0.006) * dt, 1.0)
			if float(fl["ny"]) >= 0.92:
				_sparkles.append({"nx": float(fl["nx"]), "ny": float(fl["ny"]), "age": 0.0, "life": 0.42})
				fl["ny"] = _rng.randf_range(0.0, 0.06)
				fl["nx"] = _rng.randf_range(0.02, 0.98)
			_snowflakes[i] = fl
		for j in range(_sparkles.size() - 1, -1, -1):
			var sp: Dictionary = _sparkles[j]
			sp["age"] = float(sp["age"]) + dt
			if float(sp["age"]) >= float(sp["life"]):
				_sparkles.remove_at(j)
			else:
				_sparkles[j] = sp

	func _draw() -> void:
		if not visible or active_phenomenon.is_empty() or suppressed or is_indoor:
			return
		var sz: Vector2 = size
		if sz.x < 64.0 or sz.y < 64.0:
			return
		match active_phenomenon:
			"rainbow":
				_draw_rainbow(sz)
			"meteor_shower":
				_draw_meteors(sz)
			"fireflies":
				_draw_fireflies(sz)
			"first_snow":
				_draw_first_snow(sz)

	func _draw_rainbow(sz: Vector2) -> void:
		# Soft atmospheric iridescent prism motes & subtle corner mist glow
		# (primary curved 7-band rainbow now lives in world-space water reflections in acnh_water.gdshader)
		var px_sz: float = 3.0 if sz.x >= 760.0 else 2.0
		for mi in range(10):
			var col: Color = RAINBOW_BANDS[mi % RAINBOW_BANDS.size()]
			var phase: float = float(mi) * 1.17
			var pulse: float = 0.45 + 0.55 * sin(sim_time * 1.35 + phase)
			var mx: float = roundf((fposmod(0.08 + float(mi) * 0.092 + sin(sim_time * 0.28 + phase) * 0.025, 0.92)) * sz.x / px_sz) * px_sz
			var my: float = roundf((0.28 + float(mi % 5) * 0.12 + cos(sim_time * 0.36 + phase) * 0.02) * sz.y / px_sz) * px_sz
			var halo: Color = col
			halo.a = 0.22 * pulse
			var core: Color = Color("#FFFDF4")
			core.a = 0.52 * pulse
			draw_rect(Rect2(mx - px_sz, my - px_sz, px_sz * 3.0, px_sz * 3.0), halo, true)
			draw_rect(Rect2(mx, my, px_sz, px_sz), core, true)

	func _draw_meteors(sz: Vector2) -> void:
		# Subtle drifting warm stardust glints over the meadow (crisp diagonal shooting-star streaks
		# now reflect in world-space pond water in acnh_water.gdshader)
		var px_sz: float = 3.0 if sz.x >= 760.0 else 2.0
		for m in _meteors:
			var t: float = clampf(float(m["age"]) / maxf(0.01, float(m["life"])), 0.0, 1.0)
			var alpha: float = sin(t * PI)
			var hx: float = roundf(float(m["nx"]) * sz.x / px_sz) * px_sz
			var hy: float = roundf((0.18 + float(m["ny"]) * 2.4) * sz.y / px_sz) * px_sz
			var core: Color = METEOR_CORE
			core.a = 0.82 * alpha
			var tail_c: Color = METEOR_TAIL
			tail_c.a = 0.42 * alpha
			draw_rect(Rect2(hx - px_sz, hy, px_sz * 3.0, px_sz), tail_c, true)
			draw_rect(Rect2(hx, hy - px_sz, px_sz, px_sz * 3.0), tail_c, true)
			draw_rect(Rect2(hx, hy, px_sz, px_sz), core, true)

	func _draw_fireflies(sz: Vector2) -> void:
		var px_sz: float = 3.0 if sz.x >= 760.0 else 2.0
		for ff in _fireflies:
			var pulse: float = 0.5 + 0.5 * sin(sim_time * float(ff["speed"]) * 2.2 + float(ff["phase"]))
			if pulse < 0.16:
				continue
			var x: float = roundf((float(ff["nx"]) * sz.x + sin(sim_time * 0.7 + float(ff["phase"])) * float(ff["drift"])) / px_sz) * px_sz
			var y: float = roundf((float(ff["ny"]) * sz.y + cos(sim_time * 0.9 + float(ff["phase"])) * 9.0) / px_sz) * px_sz
			var glow: Color = FIREFLY_GLOW
			glow.a = 0.34 * pulse
			var core: Color = FIREFLY_CORE
			core.a = 0.88 * pulse
			draw_rect(Rect2(x - px_sz, y - px_sz, px_sz * 3.0, px_sz * 3.0), glow, true)
			draw_rect(Rect2(x, y, px_sz, px_sz), core, true)

	func _draw_first_snow(sz: Vector2) -> void:
		for fl in _snowflakes:
			var s: float = float(fl["sz"])
			var x: float = roundf(float(fl["nx"]) * sz.x)
			var y: float = roundf(float(fl["ny"]) * sz.y)
			var c: Color = SNOW_FLAKE
			c.a = 0.76
			draw_rect(Rect2(x, y, s, s), c, true)
		for sp in _sparkles:
			var t: float = clampf(float(sp["age"]) / maxf(0.01, float(sp["life"])), 0.0, 1.0)
			var a: float = sin(t * PI) * 0.85
			var sc: Color = SNOW_SPARKLE
			sc.a = a
			var sx: float = roundf(float(sp["nx"]) * sz.x)
			var sy: float = roundf(float(sp["ny"]) * sz.y)
			draw_rect(Rect2(sx - 2.0, sy, 6.0, 2.0), sc, true)
			draw_rect(Rect2(sx, sy - 2.0, 2.0, 6.0), sc, true)


func setup(p_game: Control, p_loader: ValleySceneLoader, p_autonomy: ValleyAutonomousLifeDirector, p_session) -> void:
	game = p_game
	scene_loader = p_loader
	autonomy_director = p_autonomy
	world_session = p_session

	# Instantiate supporting pure services
	weather_model = WeatherModelScript.new()
	daily_cycle = DailyCycleScript.new()
	lighting_preview = LightingPreviewScript.new()
	item_policy = ItemPolicyScript.new()
	fish_generator = FishGeneratorScript.new()
	fish_generator.ensure_loaded()
	trade_service = TradeServiceScript.new()

	# Instantiate all Stage 1 stateful gameplay modules
	economy = EconomyScript.new()
	shop_catalog = ShopCatalogScript.new()
	shop_catalog.load_catalog()
	garden = GardenServiceScript.new()
	garden.ensure_loaded()
	encyclopedia = FishEncyclopediaScript.new()
	fishing = FishingActivityScript.new(fish_generator)
	foraging = ForagingActivityScript.new()
	foraging.ensure_loaded()
	cooking = CookingActivityScript.new()
	cooking.ensure_loaded()
	shared_activity = SharedActivityScript.new()
	household = HouseholdServiceScript.new()
	if autonomy_director != null and autonomy_director.get("resident_needs") != null:
		resident_needs = autonomy_director.resident_needs
	else:
		resident_needs = ResidentNeedsScript.new()
	events = ResidentEventsScript.new()
	private_chat = PrivateChatStoreScript.new()
	_private_chat_adapter = PrivateChatModuleAdapter.new(private_chat)
	onboarding = OnboardingStateScript.new()
	milestones = MilestonesScript.new()
	mailbox = MailboxServiceScript.new()
	wishes = ResidentWishesScript.new()
	island_projects = IslandProjectsScript.new()

	# Mount Resident Gateway immediately after autonomy_director.setup(...)
	gateway = ResidentGatewayScript.new()
	gateway.name = "ValleyResidentGateway"
	add_child(gateway)
	if autonomy_director != null:
		gateway.action_scheduler = autonomy_director.action_scheduler
	gateway.resident_needs = resident_needs
	gateway.private_chat = private_chat
	gateway.resident_events = events
	gateway.item_policy = item_policy
	gateway.world_session = world_session
	gateway.setup(game, scene_loader, autonomy_director, ResidentGatewayScript.DEFAULT_PORT, false)
	if gateway.has_signal("private_chat_updated"):
		gateway.connect("private_chat_updated", _on_gateway_private_chat_updated)

	# Mount world phenomenon overlay on game (below HUD)
	if game != null and phenomenon_overlay == null:
		phenomenon_overlay = PhenomenonOverlayControl.new()
		game.add_child(phenomenon_overlay)

	if scene_loader != null and world_visuals == null:
		world_visuals = WorldVisualsScript.new()
		world_visuals.setup(game, scene_loader, self)
		scene_loader.add_child(world_visuals)

	bind_world_session(world_session)
	_is_ready_bound = true


func bind_world_session(p_session) -> void:
	world_session = p_session
	if world_session == null:
		return
	if gateway != null:
		gateway.world_session = world_session
		if "world_epoch" in world_session:
			gateway.set_world_epoch(int(world_session.world_epoch))
	if private_chat != null:
		private_chat.set_slot(String(world_session.slot))

	# Register all 13 Stage 1 gameplay modules with world_session
	world_session.register_gameplay_module("economy", economy)
	world_session.register_gameplay_module("shop_catalog", shop_catalog)
	world_session.register_gameplay_module("garden", garden)
	world_session.register_gameplay_module("encyclopedia", encyclopedia)
	world_session.register_gameplay_module("fishing", fishing)
	world_session.register_gameplay_module("foraging", foraging)
	world_session.register_gameplay_module("cooking", cooking)
	world_session.register_gameplay_module("shared_activity", shared_activity)
	world_session.register_gameplay_module("household", household)
	world_session.register_gameplay_module("resident_needs", resident_needs)
	world_session.register_gameplay_module("gateway", gateway)
	world_session.register_gameplay_module("events", events)
	world_session.register_gameplay_module("private_chat", _private_chat_adapter)
	if onboarding != null:
		world_session.register_gameplay_module("onboarding", onboarding)
	if milestones != null:
		world_session.register_gameplay_module("milestones", milestones)
	if mailbox != null:
		world_session.register_gameplay_module("mailbox", mailbox)
	if wishes != null:
		world_session.register_gameplay_module("wishes", wishes)
	if island_projects != null:
		world_session.register_gameplay_module("island_projects", island_projects)

	# Register live scene reconciler
	if world_session.item_ledger != null:
		world_session.set_scene_reconciler(Callable(world_session.item_ledger, "reconcile_live_scene"))


func on_slot_changed(new_slot: String, p_session = null) -> void:
	if p_session != null:
		world_session = p_session
	if gateway != null:
		gateway.reset_for_slot_change(new_slot)
	if private_chat != null:
		private_chat.set_slot(new_slot)
	if world_session != null:
		bind_world_session(world_session)
	_ensure_starter_wallets_and_household()


func _ensure_starter_wallets_and_household() -> void:
	if economy != null:
		economy.ensure_wallet("player")
	var first_cid: String = ""
	if scene_loader != null:
		for act in scene_loader.resident_actors:
			if is_instance_valid(act):
				var cid: String = act.char_id
				if first_cid.is_empty():
					first_cid = cid
				if economy != null:
					economy.ensure_wallet(cid)
				if resident_needs != null:
					resident_needs.ensure_resident(cid)
	if world_session != null and world_session.residents is Dictionary:
		for r_key in (world_session.residents as Dictionary).keys():
			var cid_s: String = String(r_key).strip_edges().to_lower()
			if cid_s.is_empty():
				continue
			if first_cid.is_empty():
				first_cid = cid_s
			if economy != null:
				economy.ensure_wallet(cid_s)
			if resident_needs != null:
				resident_needs.ensure_resident(cid_s)
	if first_cid.is_empty():
		first_cid = "clover"
	if household != null and household.get_residents_on_island().is_empty():
		household.initialize_protagonist(first_cid, ValleyWorldTopology.FORMAL_STARTER_COTTAGE_KEY)


func on_world_started() -> void:
	if world_session != null:
		bind_world_session(world_session)
	_ensure_starter_wallets_and_household()
	on_scene_loaded()
	if _should_run_realtime_clock():
		if world_session != null:
			world_session.set_realtime_clock_enabled(true)
		advance_realtime_clock(int(Time.get_unix_time_from_system()))
	elif world_session != null:
		var is_formal: bool = game != null and game.has_method("is_formal_world") and bool(game.call("is_formal_world"))
		var is_dev: bool = game != null and game.has_method("_is_dev_mode_active") and bool(game.call("_is_dev_mode_active"))
		if not is_formal or is_dev:
			world_session.set_realtime_clock_enabled(false)


func on_scene_loaded() -> void:
	if lighting_preview != null:
		lighting_preview.clear_preview()
	_ensure_starter_wallets_and_household()
	_sync_scene_world_interactables()
	if world_visuals != null:
		world_visuals.sync_all()
	var is_formal: bool = game != null and game.has_method("is_formal_world") and bool(game.call("is_formal_world"))
	var is_dev: bool = game != null and game.has_method("_is_dev_mode_active") and bool(game.call("_is_dev_mode_active"))
	if world_session != null and (not is_formal or is_dev):
		world_session.set_realtime_clock_enabled(false)
	if game != null and game.get("nature") != null:
		var nat = game.get("nature")
		if nat.has_method("set_deterministic_model_enabled"):
			nat.set_deterministic_model_enabled(is_formal and not is_dev)
		else:
			nat.deterministic_model_enabled = (is_formal and not is_dev)
	sync_deterministic_weather_and_phenomena()
	if is_formal and not is_dev and mailbox != null and scene_loader != null and not scene_loader.current_scene_path.begins_with("guest://"):
		flush_pending_guest_return_postcards()
		var cur_d_mb: int = int(world_session.world_clock.day_serial) if (world_session != null and world_session.world_clock != null) else 1
		if int(mailbox.last_almanac_day) < cur_d_mb:
			ensure_morning_almanac(cur_d_mb)
		if world_visuals != null and world_visuals.has_method("sync_mailbox_flag"):
			world_visuals.call("sync_mailbox_flag")
	if is_formal and not is_dev and island_projects != null and scene_loader != null and not scene_loader.current_scene_path.begins_with("guest://"):
		sync_completed_island_projects_to_world()


func _sync_scene_world_interactables() -> void:
	if scene_loader == null or scene_loader.current_scene_path.begins_with("guest://"):
		return
	var sc_path: String = scene_loader.current_scene_path
	var day_ser: int = int(world_session.world_clock.day_serial) if (world_session != null and world_session.world_clock != null) else 1
	var w_seed: int = int(world_session.world_seed) if world_session != null else 20260401
	var found_trees: bool = false
	for rec in scene_loader.spawned_records:
		var rd: Dictionary = rec.get("data", {})
		var bid: String = String(rd.get("id", "")).to_lower()
		var uid: String = String(rd.get("inst_uid", ""))
		var node: Node3D = rec.get("node", null) as Node3D
		if uid.is_empty() or node == null or not is_instance_valid(node):
			continue
		if foraging != null and "tree_apple" in bid:
			foraging.register_tree(uid, "apple", sc_path, node.global_position, 2)
			found_trees = true
		if garden != null and ("planter" in bid or "flowerpot" in bid or "garden_bed" in bid):
			if garden.get_plot(uid).is_empty():
				garden.register_plot({
					"plot_uid": uid,
					"scene_path": sc_path,
					"kind": "planter" if ("planter" in bid or "flowerpot" in bid) else "garden_bed",
					"max_slots": 2 if "flowerpot" in bid else 4,
					"indoor": scene_loader.is_indoor_scene,
					"covered": scene_loader.is_indoor_scene,
				})
	if found_trees and foraging != null and foraging.list_fruits_in_scene(sc_path).is_empty():
		foraging.spawn_daily_fruits(day_ser, w_seed)


func _should_run_realtime_clock() -> bool:
	if game == null or world_session == null:
		return false
	if scene_loader != null and scene_loader.current_scene_path.begins_with("guest://"):
		return false
	var is_formal: bool = game.has_method("is_formal_world") and bool(game.call("is_formal_world"))
	var is_dev: bool = game.has_method("_is_dev_mode_active") and bool(game.call("_is_dev_mode_active"))
	if not is_formal or is_dev:
		return false
	if game.get("_dev_solar_pinned") == true:
		return false
	return true


func _build_daily_callbacks() -> Dictionary:
	var cbs: Dictionary = {}
	if garden != null:
		cbs["on_garden_range"] = func(first_d: int, last_d: int, weather_by_day: Dictionary) -> void:
			var season_by_day: Dictionary = {}
			var hemi: String = String(world_session.settings.get("hemisphere", "north")) if world_session != null else "north"
			var base_day_key: int = int(last_clock_snapshot.get("civil_day_key", 20000))
			if world_session != null and world_session.world_clock != null and int(world_session.world_clock.last_processed_day_key) > -999999000:
				base_day_key = int(world_session.world_clock.last_processed_day_key)
			var fallback_season: String = String(last_weather_sample.get("season", "spring"))
			for d in range(first_d, last_d + 1):
				var w_entry: Variant = weather_by_day.get(d, weather_by_day.get(String.num_int64(d), null))
				if w_entry is Dictionary and not String((w_entry as Dictionary).get("season", "")).is_empty():
					season_by_day[d] = String((w_entry as Dictionary)["season"])
				elif weather_model != null:
					var d_key: int = base_day_key - (last_d - d)
					var m_idx: int = WeatherModelScript.month_from_day_key(d_key)
					season_by_day[d] = WeatherModelScript.season_for_month(m_idx, hemi)
				else:
					season_by_day[d] = fallback_season
			garden.advance_day_range(first_d, last_d, weather_by_day, season_by_day)
	if foraging != null:
		cbs["on_forage_range"] = func(_first_d: int, last_d: int, weather_by_day: Dictionary) -> void:
			var w_seed: int = int(world_session.world_seed) if world_session != null else 20260401
			foraging.spawn_daily_fruits(last_d, w_seed, weather_by_day)
	if world_session != null and world_session.journal_ledger != null:
		cbs["on_day_crossed"] = func(day_s: int, _info: Dictionary) -> void:
			world_session.journal_ledger.archive_entries_before(day_s)
	if mailbox != null:
		cbs["on_mail_delivery"] = func(_first_d: int, last_d: int, weather_by_day: Dictionary, _seeds: Array, summaries: Array) -> void:
			var w_info: Dictionary = weather_by_day.get(last_d, {}) as Dictionary if weather_by_day.get(last_d, null) is Dictionary else {}
			ensure_morning_almanac(last_d, w_info, summaries)
			# Formal offline resident silent physical parcel across multi-day offline span (even days, max 3 per catchup, zero prose!)
			if household != null and not household.residents_on_island.is_empty():
				var res_ids: Array = household.residents_on_island.duplicate()
				res_ids.sort()
				var hud_m = game.get("pocket_hud") if game != null else null
				var gift_pool: Array[Dictionary] = [
					{"kind": "fruit", "definition_id": "harvest_apple", "title": "晨露红苹果", "block_id": "prop_bread_basket", "handheld_prop": "apple_fruit", "state": {"edible": true, "servings_left": 1, "species_id": "apple"}},
					{"kind": "tea", "definition_id": "dish_floral_tea", "title": "岛上花果茶", "block_id": "prop_teapot_cups", "handheld_prop": "tea_cup", "state": {"edible": true, "servings_left": 1, "temp_c": 52.0}},
				]
				var even_days: Array[int] = []
				for d_ev in range(maxi(2, _first_d), last_d + 1):
					if d_ev % 2 == 0:
						even_days.append(d_ev)
				if even_days.size() > 3:
					even_days = even_days.slice(even_days.size() - 3)
				for d_ev2 in even_days:
					var chosen_cid: String = String(res_ids[absi(d_ev2) % res_ids.size()])
					var chosen_nm: String = String(hud_m.call("_char_display_name", chosen_cid)) if (hud_m != null and hud_m.has_method("_char_display_name")) else chosen_cid
					var chosen_gift: Dictionary = gift_pool[absi(d_ev2 / 2) % gift_pool.size()]
					mailbox.deliver_offline_parcel(chosen_cid, chosen_nm, "heart", chosen_gift, d_ev2, "offline_day_%d_%s" % [d_ev2, chosen_cid])
	return cbs


func advance_realtime_clock(now_utc: int = -1) -> Dictionary:
	if world_session == null:
		return {}
	var ts: int = now_utc if now_utc > 0 else int(Time.get_unix_time_from_system())
	var res: Dictionary = world_session.advance_world_clock(ts, weather_model, _build_daily_callbacks())
	var clk_d: Dictionary = res.get("clock", {}) as Dictionary
	last_clock_snapshot = clk_d.get("snapshot", {}) as Dictionary
	if game != null and game.has_method("sync_authoritative_solar_hour"):
		game.call("sync_authoritative_solar_hour", float(world_session.solar_hour))
	sync_deterministic_weather_and_phenomena()
	clock_ticked.emit(last_clock_snapshot)
	return res


func sync_deterministic_weather_and_phenomena() -> Dictionary:
	if world_session == null or weather_model == null:
		return {}
	var now_utc: int = int(Time.get_unix_time_from_system())
	var snap: Dictionary = last_clock_snapshot
	if snap.is_empty() and world_session.world_clock != null:
		snap = world_session.world_clock.sample(now_utc)
		last_clock_snapshot = snap
	var day_key: int = int(snap.get("civil_day_key", 20000))
	var sec_of_day: int = int(snap.get("second_of_day", 37800))
	var month: int = int(snap.get("month", 6))
	var hemi: String = String(world_session.settings.get("hemisphere", "north"))
	var w_seed: int = int(world_session.world_seed)
	if scene_loader != null and scene_loader.current_scene_path.begins_with("guest://") and not active_guest_owner_meta.is_empty():
		var g_hemi := String(active_guest_owner_meta.get("hemisphere", "")).strip_edges().to_lower()
		if g_hemi in ["north", "south"]:
			hemi = g_hemi
		var g_seed := int(active_guest_owner_meta.get("world_seed", 0))
		if g_seed != 0:
			w_seed = g_seed
		if active_guest_owner_meta.has("fixed_offset_sec") and world_session.world_clock != null:
			var g_off := int(active_guest_owner_meta.get("fixed_offset_sec", 0))
			var local_off := int(world_session.world_clock.fixed_offset_sec)
			var adj_utc := now_utc + (g_off - local_off)
			var g_snap: Dictionary = world_session.world_clock.sample(adj_utc)
			day_key = int(g_snap.get("civil_day_key", day_key))
			sec_of_day = int(g_snap.get("second_of_day", sec_of_day))
			month = int(g_snap.get("month", month))
			if game != null:
				game.call("set_solar_hour", float(sec_of_day) / 3600.0)
	var suppress: bool = lighting_preview != null and lighting_preview.should_suppress_phenomena()

	var sample: Dictionary = {}
	if game != null and game.get("nature") != null and bool(game.get("nature").deterministic_model_enabled):
		sample = game.get("nature").apply_deterministic_weather(day_key, sec_of_day, hemi, w_seed, month, suppress)
	else:
		sample = weather_model.weather_at(day_key, sec_of_day, hemi, w_seed, month)

	last_weather_sample = sample
	if suppress:
		current_phenomenon = ""
		current_phenomenon_label = ""
	else:
		current_phenomenon = String(sample.get("phenomenon", ""))
		current_phenomenon_label = String(sample.get("phenomenon_label", ""))

	var is_in: bool = scene_loader != null and scene_loader.is_indoor_scene
	if phenomenon_overlay != null:
		phenomenon_overlay.set_phenomenon_state(current_phenomenon, suppress, is_in)
	if game != null and game.has_method("sync_atmosphere_uniforms"):
		game.call("sync_atmosphere_uniforms")
	weather_updated.emit(sample)
	return sample


func _process(delta: float) -> void:
	if not _is_ready_bound:
		return
	var dt: float = minf(delta, 0.1)

	# 1. Gateway TCP poll & lease expiry
	if gateway != null:
		gateway.poll_once()
		gateway.tick_leases()

	# 2. 1Hz real-time world clock & deterministic weather
	_clock_accum += dt
	if _clock_accum >= 1.0:
		_clock_accum = fmod(_clock_accum, 1.0)
		if _should_run_realtime_clock():
			advance_realtime_clock(int(Time.get_unix_time_from_system()))
		elif lighting_preview != null and phenomenon_overlay != null:
			var is_in: bool = scene_loader != null and scene_loader.is_indoor_scene
			phenomenon_overlay.set_phenomenon_state(current_phenomenon, lighting_preview.should_suppress_phenomena(), is_in)

	# 3. Fishing 4-beat tick
	if fishing != null and world_session != null:
		var now_u: int = int(Time.get_unix_time_from_system())
		var f_events: Array[Dictionary] = fishing.tick(dt, encyclopedia, world_session.item_ledger, now_u)
		for fev in f_events:
			_handle_fishing_event(fev)

	# 3b. Active cooking tick
	_tick_active_cooking(dt)

	# 4. Resident needs, tabletop dish cooling & two-stage shared meal driver (1Hz)
	_needs_accum += dt
	if _needs_accum >= 1.0:
		var step_s: float = _needs_accum
		_needs_accum = 0.0
		_tick_resident_needs(step_s)
		_cool_tabletop_dishes(step_s)
		_advance_shared_meals(step_s)

	# 4b. Affordance-driven resident wish evaluation & gentle icon-only cloud cues (~2.5s cadence)
	_wish_eval_accum += dt
	if _wish_eval_accum >= 2.5:
		_wish_eval_accum = 0.0
		evaluate_resident_wishes(false)
		_tick_wish_bubble_cues()

	# 5. Meteor shower gentle outdoor stargazing cue
	if current_phenomenon == "meteor_shower" and scene_loader != null and not scene_loader.is_indoor_scene:
		if lighting_preview == null or not lighting_preview.should_suppress_phenomena():
			_meteor_gaze_accum += dt
			if _meteor_gaze_accum >= 14.0:
				_meteor_gaze_accum = 0.0
				for act in scene_loader.resident_actors:
					if is_instance_valid(act) and act.state == ValleyResidentActor.State.STANDING and act.active_bubble_info.is_empty():
						act.show_pixel_bubble("sparkle", "", 3.0)


func _tick_resident_needs(step_s: float) -> void:
	if resident_needs == null or scene_loader == null or scene_loader.current_scene_path.begins_with("guest://"):
		return
	# Single ticker: autonomy_director already owns & ticks the shared resident_needs instance.
	if autonomy_director != null and autonomy_director.get("resident_needs") == resident_needs:
		return
	var is_raining: bool = (not scene_loader.is_indoor_scene) and scene_loader.scene_weather == "summer_rain"
	var is_cold: bool = (not scene_loader.is_indoor_scene) and scene_loader.scene_weather == "soft_snow"
	var env_info: Dictionary = {
		"is_indoor": scene_loader.is_indoor_scene,
		"is_raining": is_raining,
		"is_cold": is_cold,
		"solar_hour": float(game.get("solar_hour")) if game != null else 10.5,
	}
	for act in scene_loader.resident_actors:
		if is_instance_valid(act):
			resident_needs.tick_needs(act.char_id, step_s, env_info)
	if world_session != null and not world_session.residents.is_empty():
		var active_path: String = scene_loader.current_scene_path
		var has_offscene: bool = false
		for raw_cid in world_session.residents.keys():
			var info_v: Variant = world_session.residents[raw_cid]
			if info_v is Dictionary:
				var sc_path: String = String((info_v as Dictionary).get("scene_path", ""))
				if not sc_path.is_empty() and sc_path != active_path and not sc_path.begins_with("guest://"):
					has_offscene = true
					break
		if has_offscene:
			resident_needs.tick_offscene_residents(world_session.residents, active_path, step_s, env_info)


func _handle_fishing_event(ev: Dictionary) -> void:
	if autonomy_director != null and autonomy_director.has_method("on_fishing_activity_event"):
		autonomy_director.on_fishing_activity_event(ev)
	var kind: String = String(ev.get("event", ""))
	if kind == "reeling" or kind == "landed" or kind == "caught":
		ToyboxSfx.play("reel_splash", game if game != null else self, 0.05, -2.5)
	if (kind == "landed" or kind == "caught") and world_session != null:
		var actor_id: String = String(ev.get("actor_id", ""))
		var catch_d: Dictionary = ev.get("catch", ev) as Dictionary if ev.get("catch", null) is Dictionary else ev
		var spec: Dictionary = catch_d.get("specimen", {}) as Dictionary
		var enc_d: Dictionary = catch_d.get("encyclopedia", {}) as Dictionary
		var fish_name: String = String(spec.get("species_name", spec.get("name_zh", "小鱼")))
		var len_cm: float = float(spec.get("length_mm", 200)) / 10.0
		var is_rec: bool = bool(enc_d.get("is_new_record", catch_d.get("is_new_record", false)))
		world_session.record_journal_fact({
			"kind": "fishing",
			"icon": "sparkle" if is_rec else "leaf",
			"char_id": actor_id,
			"participants": [actor_id],
			"scene_path": scene_loader.current_scene_path if scene_loader != null else "",
			"source": "player" if bool(ev.get("player_participated", true)) else "autonomous",
			"outcome": "completed",
			"summary": "钓到一条 %.1fcm 的%s" % [len_cm, fish_name],
		})
		if is_rec and not actor_id.is_empty() and actor_id.to_lower() != "player":
			note_thwarted_affordance(actor_id, "show_catch", scene_loader.current_scene_path if scene_loader != null else "")
		if milestones != null and milestones.has_method("mark_completed"):
			if bool(milestones.call("mark_completed", "first_catch")) and game != null and game.get("pocket_hud") != null and game.get("pocket_hud").has_method("sync_top_bar"):
				game.get("pocket_hud").call("sync_top_bar")
		if game != null and game.get("pocket_hud") != null and game.get("pocket_hud").has_method("sync_top_bar"):
			game.get("pocket_hud").call("sync_top_bar")
		_trigger_nearby_bystander_celebration("sparkle" if (len_cm >= 26.0 or is_rec) else "heart", "", actor_id)
	fishing_event_emitted.emit(ev)


func find_possessed_creel(actor_id: String, include_player: bool = false) -> String:
	if world_session == null or world_session.item_ledger == null:
		return ""
	var ledger = world_session.item_ledger
	var want_holders: Array[String] = []
	var al: String = actor_id.strip_edges().to_lower()
	if not al.is_empty():
		want_holders.append(al)
	if include_player and not want_holders.has("player"):
		want_holders.append("player")
	var keys: Array = ledger.items.keys()
	keys.sort()
	for want_h in want_holders:
		for ik in keys:
			var it: Dictionary = ledger.items[ik] as Dictionary
			var st: Dictionary = it.get("state", {}) if it.get("state", null) is Dictionary else {}
			var def_l: String = String(it.get("definition_id", "")).strip_edges().to_lower()
			var role_l: String = String(st.get("container_role", "")).strip_edges().to_lower()
			if role_l != "fish_creel" and def_l != "fish_creel":
				continue
			var loc: Dictionary = it.get("location", {}) if it.get("location", null) is Dictionary else {}
			if String(loc.get("kind", "")) == "listed":
				continue
			if String(ledger.get_root_holder_id(String(ik))).strip_edges().to_lower() != want_h:
				continue
			var cap: int = mini(FishingActivityScript.CREEL_CAPACITY, maxi(1, int(it.get("container_capacity", st.get("container_capacity", FishingActivityScript.CREEL_CAPACITY)))))
			if ledger.get_container_children(String(ik)).size() < cap:
				return String(ik)
	return ""


func put_item_in_container_op(item_id: String, container_id: String, actor_id: String = "player") -> Dictionary:
	if world_session == null or world_session.item_ledger == null or scene_loader == null:
		return {"ok": false, "reason": "not_ready", "reason_zh": "物品系统尚未就绪"}
	if scene_loader.current_scene_path.begins_with("guest://"):
		return {"ok": false, "reason": "guest_world", "reason_zh": "访客小院仅可参观"}
	var ledger = world_session.item_ledger
	var src_it: Dictionary = ledger.get_item(item_id)
	var cont_it: Dictionary = ledger.get_item(container_id)
	if src_it.is_empty() or cont_it.is_empty():
		return {"ok": false, "reason": "item_not_found", "reason_zh": "找不到对应物品或容器"}
	# UI safety: keep consumer containers flat (1 level) — never pack a container inside a container via HUD.
	var src_st: Dictionary = src_it.get("state", {}) if src_it.get("state", null) is Dictionary else {}
	var src_is_cont: bool = bool(src_it.get("is_container", false)) or bool(src_it.get("is_tray", false)) or bool(src_st.get("is_container", false)) or bool(src_st.get("is_tray", false)) or (String(src_it.get("kind", "")).to_lower() in ["container", "tray", "creel", "basket"])
	if src_is_cont:
		return {"ok": false, "reason": "no_nested_container_ui", "reason_zh": "不能把容器再放进容器里"}
	var clean_actor: String = actor_id.strip_edges()
	if clean_actor.is_empty():
		clean_actor = "player"
	var res: Dictionary = world_session.commit_gameplay_op(scene_loader, float(world_session.solar_hour), func() -> Dictionary:
		var pr: Dictionary = ledger.put_in_container(item_id, container_id, clean_actor)
		if bool(pr.get("ok", false)):
			ledger.reconcile_live_scene(scene_loader)
		return pr
	)
	if not bool(res.get("ok", false)):
		var r_s: String = String(res.get("reason", "put_failed"))
		var zh: String = "容器已经放满啦" if r_s == "container_over_capacity" else ("暂时放不进去" if r_s != "not_owner" else "这件物品属于同伴")
		res["reason_zh"] = zh
	return res


func take_item_from_container_op(item_id: String, dest_holder_id: String = "player", actor_id: String = "player") -> Dictionary:
	if world_session == null or world_session.item_ledger == null or scene_loader == null:
		return {"ok": false, "reason": "not_ready", "reason_zh": "物品系统尚未就绪"}
	if scene_loader.current_scene_path.begins_with("guest://"):
		return {"ok": false, "reason": "guest_world", "reason_zh": "访客小院仅可参观"}
	var ledger = world_session.item_ledger
	var dst_h: String = dest_holder_id.strip_edges()
	if dst_h.is_empty():
		dst_h = "player"
	var clean_actor: String = actor_id.strip_edges()
	if clean_actor.is_empty():
		clean_actor = dst_h
	var free_slot: int = int(ledger.find_free_backpack_slot(dst_h))
	if free_slot < 0:
		return {"ok": false, "reason": "backpack_full", "reason_zh": "背包已满，先腾出一格吧"}
	var res: Dictionary = world_session.commit_gameplay_op(scene_loader, float(world_session.solar_hour), func() -> Dictionary:
		return ledger.take_from_container(item_id, {
			"kind": "backpack",
			"holder_id": dst_h,
			"slot_idx": free_slot,
		}, clean_actor)
	)
	if not bool(res.get("ok", false)):
		res["reason_zh"] = "暂时无法取出"
	return res


func place_item_on_carrier_op(item_id: String, tray_item_id: String, actor_id: String = "player") -> Dictionary:
	if world_session == null or world_session.item_ledger == null or scene_loader == null:
		return {"ok": false, "reason": "not_ready", "reason_zh": "托盘尚未就绪"}
	if scene_loader.current_scene_path.begins_with("guest://"):
		return {"ok": false, "reason": "guest_world", "reason_zh": "访客小院仅可参观"}
	var ledger = world_session.item_ledger
	var tray_it: Dictionary = ledger.get_item(tray_item_id)
	if tray_it.is_empty():
		return {"ok": false, "reason": "item_not_found", "reason_zh": "找不到托盘"}
	var tloc: Dictionary = tray_it.get("location", {}) if tray_it.get("location", null) is Dictionary else {}
	if String(tloc.get("kind", "")) == "world_surface":
		var host_uid_t: String = String(tloc.get("inst_uid", tray_item_id))
		var spot_t: Dictionary = {
			"scene_path": String(tloc.get("scene_path", scene_loader.current_scene_path)),
			"host_uid": host_uid_t,
			"plane_id": "tier_0",
			"local_x": 0.0,
			"local_z": 0.0,
			"rot_y_rel": 0.0,
		}
		var clean_a: String = actor_id.strip_edges() if not actor_id.strip_edges().is_empty() else "player"
		var r_surf: Dictionary = world_session.commit_gameplay_op(scene_loader, float(world_session.solar_hour), func() -> Dictionary:
			var pr: Dictionary = ledger.place_item_on_surface(scene_loader, clean_a, item_id, spot_t)
			if not bool(pr.get("ok", false)):
				return ledger.put_in_container(item_id, tray_item_id, clean_a)
			return pr
		)
		return r_surf
	return put_item_in_container_op(item_id, tray_item_id, actor_id)


func serve_tray_onto_table_op(tray_item_id: String, actor_id: String = "player", preferred_table_uid: String = "") -> Dictionary:
	if world_session == null or world_session.item_ledger == null or scene_loader == null:
		return {"ok": false, "reason": "not_ready", "reason_zh": "托盘尚未就绪"}
	if scene_loader.current_scene_path.begins_with("guest://"):
		return {"ok": false, "reason": "guest_world", "reason_zh": "访客小院仅可参观"}
	var ledger = world_session.item_ledger
	var tray_it: Dictionary = ledger.get_item(tray_item_id)
	if tray_it.is_empty():
		return {"ok": false, "reason": "item_not_found", "reason_zh": "找不到托盘"}
	var clean_a: String = actor_id.strip_edges() if not actor_id.strip_edges().is_empty() else "player"
	if String(tray_it.get("block_id", "")) in ["", "prop_teapot_cups"] and scene_loader.catalog != null and scene_loader.catalog.has_block("prop_serving_tray"):
		if (ledger.items as Dictionary).has(tray_item_id):
			((ledger.items as Dictionary)[tray_item_id] as Dictionary)["block_id"] = "prop_serving_tray"
			tray_it = ledger.get_item(tray_item_id)
	var blk_id: String = String(tray_it.get("block_id", "prop_serving_tray"))
	var spot: Dictionary = {}
	if not preferred_table_uid.is_empty():
		spot = ledger.find_available_surface_spot(scene_loader, blk_id, preferred_table_uid)
	if spot.is_empty():
		spot = _pick_dining_table_spot_for_dish(blk_id)
	if spot.is_empty():
		return {"ok": false, "reason": "no_table_surface", "reason_zh": "附近没有可端放托盘的空桌面"}
	var res: Dictionary = world_session.commit_gameplay_op(scene_loader, float(world_session.solar_hour), func() -> Dictionary:
		var pl_r: Dictionary = ledger.place_item_on_surface(scene_loader, clean_a, tray_item_id, spot)
		if not bool(pl_r.get("ok", false)):
			return pl_r
		var tray_live: Dictionary = ledger.get_item(tray_item_id)
		var tray_loc: Dictionary = tray_live.get("location", {}) as Dictionary
		var tray_uid: String = String(tray_loc.get("inst_uid", tray_item_id))
		var tray_children: Array[Dictionary] = ledger.get_container_children(tray_item_id)
		var offsets: Array[Vector2] = [Vector2(-0.13, -0.05), Vector2(0.13, -0.05), Vector2(-0.13, 0.06), Vector2(0.13, 0.06)]
		var unpacked: int = 0
		for idx_c in range(mini(tray_children.size(), offsets.size())):
			var ch_d: Dictionary = tray_children[idx_c]
			var ch_id: String = String(ch_d.get("item_id", ""))
			if ch_id.is_empty() or not (ledger.items as Dictionary).has(ch_id):
				continue
			var off_v: Vector2 = offsets[idx_c]
			var ch_it: Dictionary = (ledger.items as Dictionary)[ch_id]
			ch_it["location"] = {
				"kind": "world_surface",
				"scene_path": scene_loader.current_scene_path,
				"inst_uid": ch_id,
				"host_uid": tray_uid,
				"plane_id": "tier_0",
				"local_x": off_v.x,
				"local_z": off_v.y,
				"rot_y_rel": 0.0,
				"mirror_rel": false,
			}
			ch_it["revision"] = int(ch_it.get("revision", 0)) + 1
			unpacked += 1
		if unpacked > 0:
			ledger.reconcile_live_surface_items(scene_loader)
		pl_r["unpacked_children"] = unpacked
		return pl_r
	)
	if bool(res.get("ok", false)):
		ToyboxSfx.play("cook_chime", game if game != null else self)
	return res


func stow_tray_with_contents_op(tray_item_id: String, actor_id: String = "player") -> Dictionary:
	if world_session == null or world_session.item_ledger == null or scene_loader == null:
		return {"ok": false, "reason": "not_ready", "reason_zh": "托盘尚未就绪"}
	if scene_loader.current_scene_path.begins_with("guest://"):
		return {"ok": false, "reason": "guest_world", "reason_zh": "访客小院仅可参观"}
	var ledger = world_session.item_ledger
	var clean_a: String = actor_id.strip_edges() if not actor_id.strip_edges().is_empty() else "player"
	var res: Dictionary = world_session.commit_gameplay_op(scene_loader, float(world_session.solar_hour), func() -> Dictionary:
		return ledger.stow_tray_to_backpack(scene_loader, clean_a, tray_item_id)
	)
	if not bool(res.get("ok", false)):
		res["reason_zh"] = "背包空间不足或托盘内物品正在使用中"
	return res


# =============================================================================
# Tool Preconditions & Live Cooking Helpers
# =============================================================================
func _is_item_matching_tool(it: Dictionary, tool_type: String) -> bool:
	var want: String = tool_type.strip_edges().to_lower()
	if want.is_empty():
		return false
	var def_id: String = String(it.get("definition_id", "")).strip_edges().to_lower()
	var prop_id: String = String(it.get("handheld_prop", "")).strip_edges().to_lower()
	var st: Dictionary = it.get("state", {}) if it.get("state", null) is Dictionary else {}
	var st_tool: String = String(st.get("tool_type", "")).strip_edges().to_lower()
	return def_id == want or prop_id == want or st_tool == want


func find_accessible_tool(actor_id: String, tool_type: String) -> Dictionary:
	var clean_tool: String = tool_type.strip_edges().to_lower()
	var missing_msg: String = "需要鱼竿才能钓鱼，去杂货摊看看吧" if clean_tool == "fishing_rod" else ("需要洒水壶才能浇水，去杂货摊看看吧" if clean_tool == "watering_can" else "需要对应工具才能完成")
	if world_session == null or world_session.item_ledger == null:
		return {"ok": false, "reason": "missing_tool_" + clean_tool, "reason_zh": missing_msg}
	var ledger = world_session.item_ledger
	var actor_l: String = actor_id.strip_edges().to_lower()
	var keys: Array = ledger.items.keys()
	keys.sort()
	for ik in keys:
		var it: Dictionary = ledger.items[ik] as Dictionary
		if not _is_item_matching_tool(it, clean_tool):
			continue
		var loc: Dictionary = it.get("location", {}) if it.get("location", null) is Dictionary else {}
		var lk: String = String(loc.get("kind", ""))
		if lk == "listed":
			continue
		var loan_d: Dictionary = it.get("loan", {}) if it.get("loan", null) is Dictionary else {}
		var borrower: String = String(loan_d.get("borrower_id", "")).strip_edges().to_lower()
		var root_h: String = String(ledger.get_root_holder_id(String(ik))).strip_edges().to_lower()
		if root_h == actor_l or root_h == "player" or borrower == actor_l:
			return {"ok": true, "reason": "", "item": it.duplicate(true)}
		if lk in ["world_surface", "world_ground"] and borrower.is_empty():
			var scope: String = String(it.get("owner_scope", "private")).strip_edges().to_lower()
			var oid: String = String(it.get("owner_id", "")).strip_edges().to_lower()
			if scope in ["public", "household"] or oid in [actor_l, "player", ""]:
				return {"ok": true, "reason": "", "item": it.duplicate(true)}
	return {"ok": false, "reason": "missing_tool_" + clean_tool, "reason_zh": missing_msg}


func has_accessible_tool(actor_id: String, tool_type: String) -> bool:
	return bool(find_accessible_tool(actor_id, tool_type).get("ok", false))


func start_player_cooking(recipe_id: String, station_uid: String, actor_id: String = "") -> Dictionary:
	if cooking == null or world_session == null or world_session.item_ledger == null:
		return {"ok": false, "reason": "not_ready", "reason_zh": "灶火尚未就绪"}
	var rec: Dictionary = cooking.get_recipe(recipe_id)
	if rec.is_empty():
		return {"ok": false, "reason": "unknown_recipe", "reason_zh": "找不到这道菜谱"}
	var chef_cid: String = actor_id.strip_edges().to_lower()
	if chef_cid.is_empty() and game != null:
		chef_cid = String(game.get("command_resident_id")).strip_edges().to_lower()
	if chef_cid.is_empty() and scene_loader != null and not scene_loader.resident_actors.is_empty():
		chef_cid = scene_loader.resident_actors[0].char_id.to_lower()
	if chef_cid.is_empty():
		chef_cid = "clover"

	var ledger = world_session.item_ledger
	var holders: Array[String] = ["player"]
	if not holders.has(chef_cid):
		holders.append(chef_cid)

	# Gather accessible candidate items and choose matching holder cleanly
	var cand_player: Array[Dictionary] = ledger.get_backpack_items_for("player")
	var cand_chef: Array[Dictionary] = ledger.get_backpack_items_for(chef_cid)
	var cook_owner: String = "player"
	var chosen_ids: Array[String] = []
	var v_player: Dictionary = cooking.validate_ingredients(recipe_id, "player", cand_player, ledger)
	if bool(v_player.get("ok", false)):
		cook_owner = "player"
		for sit in (v_player.get("selected_items", []) as Array):
			chosen_ids.append(String((sit as Dictionary).get("item_id", "")))
	else:
		var v_chef: Dictionary = cooking.validate_ingredients(recipe_id, chef_cid, cand_chef, ledger)
		if bool(v_chef.get("ok", false)):
			cook_owner = chef_cid
			for sit2 in (v_chef.get("selected_items", []) as Array):
				chosen_ids.append(String((sit2 as Dictionary).get("item_id", "")))
		else:
			# Try unifying mixed pool under "player" (since player owns the island pantry)
			var combined: Array[Dictionary] = []
			for it_p in cand_player:
				combined.append(it_p)
			for it_c in cand_chef:
				combined.append(it_c)
			var v_mix: Dictionary = cooking.validate_ingredients(recipe_id, "player", combined, null)
			if not bool(v_mix.get("ok", false)):
				return {"ok": false, "reason": String(v_mix.get("reason", "missing_ingredients")), "reason_zh": "材料还不够，去采集或逛摊看看吧"}
			cook_owner = "player"
			for sit3 in (v_mix.get("selected_items", []) as Array):
				chosen_ids.append(String((sit3 as Dictionary).get("item_id", "")))

	var sc_path: String = scene_loader.current_scene_path if scene_loader != null else ""
	var day_s: int = int(world_session.world_clock.day_serial) if world_session.world_clock != null else 1
	var solar_h: float = float(world_session.solar_hour)
	var cook_s: float = maxf(2.0, float(rec.get("cook_time_s", 6.0)))
	var start_res: Dictionary = world_session.commit_gameplay_op(scene_loader, solar_h, func() -> Dictionary:
		# Move any mixed resident-held items to player pocket safely before reserving
		for iid in chosen_ids:
			if String(ledger.get_root_holder_id(iid)).to_lower() != cook_owner:
				var fslot: int = int(ledger.find_free_backpack_slot(cook_owner))
				if fslot >= 0:
					ledger.move_to_backpack(iid, cook_owner, fslot)
		return cooking.start_cooking({
			"actor_id": cook_owner,
			"recipe_id": recipe_id,
			"station_uid": station_uid,
			"scene_path": sc_path,
			"ingredient_ids": chosen_ids,
			"day_serial": day_s,
			"solar_hour": solar_h,
			"cook_time_s": cook_s,
		}, ledger)
	)
	if not bool(start_res.get("ok", false)):
		return {"ok": false, "reason": String(start_res.get("reason", "cook_failed")), "reason_zh": "炉灶正在使用中或食材不足"}

	if autonomy_director != null:
		autonomy_director.execute_player_command(chef_cid, {
			"verb": "cook",
			"target_uid": station_uid,
			"duration_s": cook_s,
		}, "replace", "player")
	if game != null and game.get("pocket_hud") != null and game.get("pocket_hud").has_method("show_toast"):
		game.get("pocket_hud").call("show_toast", "开始制作%s" % String(rec.get("name_zh", "料理")))
	return start_res


func _tick_active_cooking(dt: float) -> void:
	if cooking == null or world_session == null or cooking.active_dishes.is_empty():
		return
	var dish_ids: Array = cooking.active_dishes.keys()
	dish_ids.sort()
	var now_u: int = int(Time.get_unix_time_from_system())
	for did_v in dish_ids:
		var did: String = String(did_v)
		var d: Dictionary = cooking.get_semi_finished_dish(did)
		var st_s: String = String(d.get("status", ""))
		if st_s == "paused":
			if String(d.get("pause_reason", "")) == "bag_full":
				var chef_owner: String = String(d.get("owner_id", d.get("creator_id", "player")))
				if world_session.item_ledger != null and world_session.item_ledger.find_free_backpack_slot(chef_owner) >= 0:
					var res_fin: Dictionary = world_session.commit_gameplay_op(scene_loader, float(world_session.solar_hour), func() -> Dictionary:
						var rr: Dictionary = cooking.resume_cooking(did, chef_owner, true, true)
						if not bool(rr.get("ok", false)):
							return rr
						return cooking.advance_cooking(did, maxf(dt, 0.25), world_session.item_ledger, world_session.journal_ledger, now_u)
					)
					if bool(res_fin.get("ok", false)) and bool(res_fin.get("completed", false)):
						_on_dish_cooked_finished(res_fin, d)
			continue
		if st_s != "cooking":
			continue
		var cur_p: float = float(d.get("cooking_progress", 0.0))
		var total_s: float = maxf(0.1, float(d.get("total_cook_s", 10.0)))
		var will_finish: bool = (cur_p + dt / total_s) >= 0.9999
		if will_finish:
			var fin_res: Dictionary = world_session.commit_gameplay_op(scene_loader, float(world_session.solar_hour), func() -> Dictionary:
				return cooking.advance_cooking(did, dt, world_session.item_ledger, world_session.journal_ledger, now_u)
			)
			if not bool(fin_res.get("ok", false)):
				var pause_d: Dictionary = cooking.active_dishes.get(did, {})
				if not pause_d.is_empty():
					var already_warned: bool = String(pause_d.get("pause_reason", "")) == "bag_full"
					pause_d["status"] = "paused"
					pause_d["pause_reason"] = "bag_full"
					if not already_warned and game != null and game.get("pocket_hud") != null and game.get("pocket_hud").has_method("show_toast"):
						game.get("pocket_hud").call("show_toast", "口袋已满，腾出一格就会自动盛出料理")
			elif bool(fin_res.get("completed", false)):
				_on_dish_cooked_finished(fin_res, d)
		else:
			cooking.advance_cooking(did, dt, world_session.item_ledger, world_session.journal_ledger, now_u)


func _on_dish_cooked_finished(fin_res: Dictionary, d: Dictionary) -> void:
	if milestones != null and milestones.has_method("mark_completed"):
		milestones.call("mark_completed", "first_cook")
	var dish_name: String = String((fin_res.get("item", {}) as Dictionary).get("title", d.get("recipe_name", "料理")))
	if game != null and game.get("pocket_hud") != null:
		var hud = game.get("pocket_hud")
		if hud.has_method("show_toast"):
			hud.call("show_toast", "做好了%s" % dish_name)
		if hud.has_method("sync_top_bar"):
			hud.call("sync_top_bar")
	ToyboxSfx.play("cook_chime", game if game != null else self)
	_trigger_nearby_bystander_celebration("heart", "")
	cooking_completed.emit(fin_res)


func _on_gateway_private_chat_updated(char_id: String, msg: Dictionary, unread_count: int) -> void:
	private_chat_changed.emit(char_id, msg, unread_count)


# =============================================================================
# Gateway & Lifecycle Forwarding Helpers
# =============================================================================
func record_light_touch(actor: ValleyResidentActor, feedback: String = "") -> Dictionary:
	if actor != null and is_instance_valid(actor) and wishes != null and scene_loader != null and not scene_loader.current_scene_path.begins_with("guest://"):
		var cid_lt: String = actor.char_id.to_lower()
		if wishes.has_active_wish(cid_lt, "show_catch"):
			_complete_resident_wish(actor, "show_catch", {"trigger": "light_touch"})
		elif wishes.has_active_wish(cid_lt, "stargaze") and (not current_phenomenon.is_empty() or (game != null and float(game.get("solar_hour")) >= 17.5)):
			_complete_resident_wish(actor, "stargaze", {"trigger": "light_touch"})
	if gateway == null or actor == null or not is_instance_valid(actor):
		return {}
	return gateway.record_light_touch(actor.char_id, {
		"feedback": feedback,
		"scene_path": scene_loader.current_scene_path if scene_loader != null else "",
	})


func push_player_private_chat(char_id: String, text: String, meta: Dictionary = {}) -> Dictionary:
	if gateway == null:
		return {"ok": false, "reason": "gateway_not_ready"}
	return gateway.push_player_private_chat(char_id, text, meta)


func on_resident_removed(cid: String) -> void:
	var clean: String = cid.strip_edges().to_lower()
	if clean.is_empty():
		return
	if gateway != null:
		gateway.revoke_resident(clean, "resident_removed")
	if events != null:
		events.clear_resident(clean)


func on_resident_renamed(old_cid: String, new_cid: String) -> void:
	var old_l: String = old_cid.strip_edges().to_lower()
	var new_l: String = new_cid.strip_edges().to_lower()
	if old_l.is_empty() or new_l.is_empty() or old_l == new_l:
		return
	if gateway != null:
		gateway.revoke_resident(old_l, "resident_renamed")
	if events != null:
		events.clear_resident(old_l)
	if economy != null:
		economy.rename_resident(old_l, new_l)
	if shop_catalog != null:
		shop_catalog.rename_buyer(old_l, new_l)


func is_agent_online(char_id: String) -> bool:
	if gateway == null:
		return false
	return bool(gateway.is_agent_online(char_id))


func get_unread_chat_count(char_id: String) -> int:
	if private_chat == null:
		return 0
	return int(private_chat.get_unread_count(char_id, "player"))


func has_pending_gift_from(char_id: String) -> bool:
	var cid_l: String = char_id.strip_edges().to_lower()
	for o in pending_resident_gifts:
		if String(o.get("from_id", "")).to_lower() == cid_l and String(o.get("status", "pending")) == "pending":
			return true
	return false


func create_resident_gift_offer(from_cid: String, to_id: String, item_id: String, note: String = "") -> Dictionary:
	if item_policy == null or world_session == null or world_session.item_ledger == null:
		return {"ok": false, "reason": "not_ready"}
	var res: Dictionary = item_policy.offer_item(world_session.item_ledger, from_cid, to_id, item_id, "give", note)
	if bool(res.get("ok", false)):
		var offer: Dictionary = (res.get("offer", {}) as Dictionary).duplicate(true)
		pending_resident_gifts.append(offer)
		pending_gift_changed.emit(pending_resident_gifts.duplicate(true))
	return res


func resolve_resident_gift_offer(offer_id: String, accept: bool) -> Dictionary:
	if item_policy == null or world_session == null or world_session.item_ledger == null:
		return {"ok": false, "reason": "not_ready"}
	var found_idx: int = -1
	for i in range(pending_resident_gifts.size()):
		if String(pending_resident_gifts[i].get("offer_id", "")) == offer_id:
			found_idx = i
			break
	if found_idx < 0:
		return {"ok": false, "reason": "offer_not_found"}
	var offer: Dictionary = pending_resident_gifts[found_idx]
	var target_holder: String = String(offer.get("to_id", "player"))
	var op := func() -> Dictionary:
		return item_policy.resolve_offer(world_session.item_ledger, offer, accept, target_holder)
	var commit_res: Dictionary = world_session.commit_item_op(scene_loader, float(world_session.solar_hour), op)
	if bool(commit_res.get("ok", false)):
		pending_resident_gifts.remove_at(found_idx)
		pending_gift_changed.emit(pending_resident_gifts.duplicate(true))
		if accept and scene_loader != null:
			var from_cid: String = String(offer.get("from_id", ""))
			for act in scene_loader.resident_actors:
				if is_instance_valid(act) and act.char_id.to_lower() == from_cid.to_lower():
					act.trigger_greet_hop()
					act.show_pixel_bubble("heart", "", 3.0)
					break
	return commit_res


func gift_or_show_item_to_resident(from_id: String, to_cid: String, item_id: String, mode: String = "give") -> Dictionary:
	if item_policy == null or world_session == null or world_session.item_ledger == null:
		return {"ok": false, "reason": "not_ready"}
	var op := func() -> Dictionary:
		var offer_res: Dictionary = item_policy.offer_item(world_session.item_ledger, from_id, to_cid, item_id, mode, "")
		if not bool(offer_res.get("ok", false)):
			return offer_res
		var offer: Dictionary = offer_res.get("offer", {}) as Dictionary
		return item_policy.resolve_offer(world_session.item_ledger, offer, true, to_cid)
	var res: Dictionary = world_session.commit_item_op(scene_loader, float(world_session.solar_hour), op)
	if bool(res.get("ok", false)):
		if gateway != null:
			gateway.notify_resident_event(to_cid, "item_offered", {
				"from_id": from_id,
				"item_id": item_id,
				"mode": mode,
			}, "high")
		if scene_loader != null:
			for act in scene_loader.resident_actors:
				if is_instance_valid(act) and act.char_id.to_lower() == to_cid.to_lower():
					if act.state == ValleyResidentActor.State.STANDING:
						act.trigger_greet_hop()
					act.show_pixel_bubble("heart" if mode == "give" else "sparkle", "", 3.2)
					break
	return res


func get_resident_queue_length(cid: String) -> int:
	if autonomy_director == null or autonomy_director.action_scheduler == null:
		return 0
	var q: Array[Dictionary] = autonomy_director.action_scheduler.get_queue(cid)
	var active: Dictionary = autonomy_director.action_scheduler.get_active_command(cid)
	return q.size() + (0 if active.is_empty() else 1)


func get_clock_display_info() -> Dictionary:
	var hr: float = float(world_session.solar_hour) if world_session != null else (float(game.get("solar_hour")) if game != null else 10.5)
	var h_i: int = int(floorf(fposmod(hr, 24.0)))
	var m_i: int = int(floorf((fposmod(hr, 24.0) - float(h_i)) * 60.0)) % 60
	var day_ser: int = int(world_session.world_clock.day_serial) if (world_session != null and world_session.world_clock != null) else 1
	var month: int = int(last_clock_snapshot.get("month", 6))
	var day_m: int = int(last_clock_snapshot.get("day", 1))
	var w_id: String = String(last_weather_sample.get("weather_id", scene_loader.scene_weather if scene_loader != null else "clear_pollen"))
	var w_icon: String = "sun"
	if w_id == "summer_rain":
		w_icon = "rain"
	elif w_id == "soft_snow":
		w_icon = "snow"
	elif hr >= 19.2 or hr < 5.8:
		w_icon = "moon"
	elif (hr >= 16.0 and hr < 19.2) or (hr >= 5.8 and hr < 7.2):
		w_icon = "dusk"
	return {
		"time_str": "%02d:%02d" % [h_i, m_i],
		"date_str": "%d月%d日" % [month, day_m],
		"day_serial": day_ser,
		"weather_id": w_id,
		"weather_icon": w_icon,
		"phenomenon": current_phenomenon,
		"phenomenon_label": current_phenomenon_label,
		"player_coins": economy.get_balance("player") if economy != null else 0,
	}


# =============================================================================
# Stage 5B · Wild Arrival, Tent Pitching & Atomic Tent-to-Cottage Upgrade
# =============================================================================
func begin_fresh_wild_arrival() -> void:
	if onboarding == null:
		onboarding = OnboardingStateScript.new()
	onboarding.begin_fresh_wild()
	if economy != null:
		economy.set_balance("player", 0, "fresh_wild_arrival")
	if milestones != null:
		milestones.reset()
	if world_session != null:
		if world_session.get_gameplay_module("onboarding") == null:
			world_session.register_gameplay_module("onboarding", onboarding)
		world_session.gameplay["onboarding"] = onboarding.export_state()
		if milestones != null:
			if world_session.get_gameplay_module("milestones") == null:
				world_session.register_gameplay_module("milestones", milestones)
			world_session.gameplay["milestones"] = milestones.export_state()
		if economy != null:
			world_session.gameplay["economy"] = economy.export_state()
		world_session.ensure_formal_items_bootstrapped()
		if world_session.item_ledger != null:
			world_session.item_ledger.relocate_item_to_surface(
				"item_book_starter_01",
				ValleyWorldTopology.FORMAL_STARTER_TENT_PATH,
				"tent_crate_table",
				"tier_0",
				0.22,
				0.08,
				10.0
			)
	onboarding_changed.emit(onboarding.phase, onboarding.export_state())


func apply_wild_island_layout(layout_id: String) -> Dictionary:
	if game == null or scene_loader == null or world_session == null:
		return {"ok": false, "reason": "not_ready"}
	var clean_id: String = layout_id.strip_edges().to_lower()
	var wild_dict: Dictionary = IslandLayoutsScript.build_wild_scene_dict(clean_id)
	var eff_id: String = String(wild_dict.get("wild_layout_id", "meadow_pond"))
	if not scene_loader.resident_actors.is_empty() and is_instance_valid(scene_loader.resident_actors[0]):
		var live_cid: String = String(scene_loader.resident_actors[0].char_id).strip_edges()
		if not live_cid.is_empty():
			var w_refs: Array = wild_dict.get("residents_ref", []) as Array
			if not w_refs.is_empty() and w_refs[0] is Dictionary:
				var ref0: Dictionary = w_refs[0] as Dictionary
				ref0["char_id"] = live_cid
				ref0["sprite"] = live_cid + "_front.png"
				w_refs[0] = ref0
				wild_dict["residents_ref"] = w_refs
	if onboarding != null:
		onboarding.island_layout_id = eff_id
		if onboarding.settlement_stage == "cottage":
			onboarding.settlement_stage = "wild"
	world_session.ensure_formal_items_bootstrapped()
	if world_session.item_ledger != null:
		var book_it: Dictionary = world_session.item_ledger.get_item("item_book_starter_01")
		if not book_it.is_empty():
			var bloc: Dictionary = book_it.get("location", {}) as Dictionary
			if String(bloc.get("kind", "")) == "world_surface" and String(bloc.get("scene_path", "")) == ValleyWorldTopology.FORMAL_STARTER_COTTAGE_PATH:
				world_session.item_ledger.relocate_item_to_surface(
					"item_book_starter_01",
					ValleyWorldTopology.FORMAL_STARTER_TENT_PATH,
					"tent_crate_table",
					"tier_0",
					0.22,
					0.08,
					10.0
				)
	if foraging != null:
		foraging.clear_scene_trees_and_fruits(ValleyWorldTopology.FORMAL_STARTER_OUTDOOR_PATH)
	world_session.scenes[ValleyWorldTopology.FORMAL_STARTER_OUTDOOR_PATH] = wild_dict.duplicate(true)
	world_session.histories.erase(ValleyWorldTopology.FORMAL_STARTER_OUTDOOR_PATH)
	if game.has_method("_apply_camera_header_from_scene_dict"):
		game.call("_apply_camera_header_from_scene_dict", wild_dict)
	scene_loader.load_scene_from_dict(
		wild_dict,
		ValleyWorldTopology.FORMAL_STARTER_OUTDOOR_PATH,
		float(game.get("cam_pitch_deg")),
		float(game.get("cam_yaw_deg"))
	)
	if game.has_method("_post_scene_loaded_sync"):
		game.call("_post_scene_loaded_sync")
	world_session.capture(scene_loader, float(world_session.solar_hour))
	return {"ok": true, "layout_id": eff_id}


func pitch_camp_tent(world_pos: Vector3) -> Dictionary:
	if game == null or scene_loader == null or world_session == null or onboarding == null:
		return {"ok": false, "reason": "not_ready"}
	if scene_loader.current_scene_path != ValleyWorldTopology.FORMAL_STARTER_OUTDOOR_PATH or scene_loader.is_indoor_scene:
		return {"ok": false, "reason": "must_be_outdoor", "reason_zh": "需要站在户外空地上才能搭帐篷"}
	if onboarding.settlement_stage != "wild":
		return {"ok": false, "reason": "already_settled", "reason_zh": "营地已经搭好啦"}

	var tg = game.get("terrain_grid")
	var site: Dictionary = IslandLayoutsScript.validate_tent_site(world_pos, tg, scene_loader.spawned_records)
	if not bool(site.get("ok", false)):
		return site

	var snapped_pos: Vector3 = site["snapped_pos"] as Vector3
	var camp_pos: Vector3 = site["campfire_pos"] as Vector3
	var op := func() -> Dictionary:
		var tent_node: Node3D = scene_loader.spawn_block_from_entry({
			"id": "prop_camp_tent",
			"inst_uid": "starter_camp_tent_01",
			"pos": [snappedf(snapped_pos.x, 0.01), snappedf(snapped_pos.y, 0.01), snappedf(snapped_pos.z, 0.01)],
			"rot_y": 0.0,
			"variant": "default",
			"portal_to": ValleyWorldTopology.FORMAL_STARTER_TENT_PATH,
		}, true)
		if tent_node == null:
			return {"ok": false, "reason": "tent_spawn_failed"}
		var fire_node: Node3D = scene_loader.spawn_block_from_entry({
			"id": "prop_campfire_warm",
			"inst_uid": "starter_campfire_01",
			"pos": [snappedf(camp_pos.x, 0.01), snappedf(camp_pos.y, 0.01), snappedf(camp_pos.z, 0.01)],
			"rot_y": 0.0,
			"variant": "default",
			"state": {"active_heat": true},
		}, true)
		if fire_node == null:
			scene_loader.remove_block_node(tent_node)
			return {"ok": false, "reason": "campfire_spawn_failed"}
		var planter_pos: Vector3 = snapped_pos + Vector3(-1.85, 0.0, 1.95)
		if tg != null and not IslandLayoutsScript.is_flat_dry_level1(Vector2(planter_pos.x, planter_pos.z), tg):
			planter_pos = camp_pos + Vector3(-1.35, 0.0, 0.0)
		scene_loader.spawn_block_from_entry({
			"id": "prop_flowerpots",
			"inst_uid": "starter_camp_planter_01",
			"pos": [snappedf(planter_pos.x, 0.01), 0.0, snappedf(planter_pos.z, 0.01)],
			"rot_y": 12.0,
			"variant": "default",
		}, true)
		if garden != null and garden.get_plot("starter_camp_planter_01").is_empty():
			garden.register_plot({
				"plot_uid": "starter_camp_planter_01",
				"scene_path": ValleyWorldTopology.FORMAL_STARTER_OUTDOOR_PATH,
				"kind": "planter",
				"max_slots": 2,
				"indoor": false,
				"covered": false,
			})
		onboarding.mark_tent_pitched(snapped_pos, camp_pos)
		if milestones != null and milestones.has_method("mark_completed"):
			milestones.call("mark_completed", "pitch_tent")
		return {"ok": true, "tent_pos": snapped_pos, "campfire_pos": camp_pos}

	var tx_res: Dictionary = world_session.commit_gameplay_op(scene_loader, float(world_session.solar_hour), op)
	if bool(tx_res.get("ok", false)):
		if game.has_method("mark_nav_graph_dirty"):
			game.call("mark_nav_graph_dirty")
		if game.has_method("_refresh_outdoor_flora"):
			game.call("_refresh_outdoor_flora")
		if world_visuals != null and world_visuals.has_method("sync_all"):
			world_visuals.call("sync_all")
		if game.get("command_input") != null and game.get("command_input").has_method("clear_hover_hint"):
			game.get("command_input").call("clear_hover_hint")
		onboarding_changed.emit(onboarding.phase, onboarding.export_state())
		settlement_upgraded.emit("tent")
	return tx_res


func upgrade_tent_to_cottage() -> Dictionary:
	if game == null or scene_loader == null or world_session == null or onboarding == null or economy == null:
		return {"ok": false, "reason": "not_ready"}
	if onboarding.settlement_stage != "tent":
		return {"ok": false, "reason": "not_in_tent_stage", "reason_zh": "目前不在帐篷阶段"}
	var cur_bal: int = int(economy.get_balance("player"))
	if cur_bal < COTTAGE_UPGRADE_COST:
		return {
			"ok": false,
			"reason": "insufficient_funds",
			"reason_zh": "风铃币还不够 %d" % COTTAGE_UPGRADE_COST,
			"balance": cur_bal,
			"required": COTTAGE_UPGRADE_COST,
		}
	if scene_loader.current_scene_path != ValleyWorldTopology.FORMAL_STARTER_OUTDOOR_PATH:
		if not game.has_method("load_scene_by_path") or not bool(game.call("load_scene_by_path", ValleyWorldTopology.FORMAL_STARTER_OUTDOOR_PATH)):
			return {"ok": false, "reason": "must_be_outdoor", "reason_zh": "先走出帐篷到主岛再申请建屋吧"}

	var tent_origin: Vector3 = onboarding.get_tent_pos_vec3(Vector3(-2.2, 0.0, -2.6))
	var tg = game.get("terrain_grid")
	# Validate future garden bed spot near the cottage with generous porch clearance before mutating anything
	var garden_pos: Vector3 = tent_origin + Vector3(0.0, 0.0, 6.2)
	var garden_cands: Array[Vector2] = [
		Vector2(0.0, 6.2),
		Vector2(-2.2, 5.8),
		Vector2(2.6, 5.4),
		Vector2(0.4, 4.8),
		Vector2(4.6, 2.6),
	]
	for gc in garden_cands:
		var cand_xz := Vector2(tent_origin.x + gc.x, tent_origin.z + gc.y)
		if IslandLayoutsScript.is_flat_dry_level1(cand_xz, tg):
			garden_pos = Vector3(snappedf(cand_xz.x, 0.25), 0.0, snappedf(cand_xz.y, 0.25))
			break

	var op := func() -> Dictionary:
		var pay: Dictionary = economy.debit("player", COTTAGE_UPGRADE_COST, "build_cottage")
		if not bool(pay.get("ok", false)):
			return pay

		var tent_rec: Dictionary = scene_loader.find_record_by_uid("starter_camp_tent_01")
		if not tent_rec.is_empty() and tent_rec.get("node", null) is Node3D and is_instance_valid(tent_rec["node"]):
			scene_loader.remove_block_node(tent_rec["node"] as Node3D)
		var fire_rec: Dictionary = scene_loader.find_record_by_uid("starter_campfire_01")
		if not fire_rec.is_empty() and fire_rec.get("node", null) is Node3D and is_instance_valid(fire_rec["node"]):
			scene_loader.remove_block_node(fire_rec["node"] as Node3D)

		scene_loader.add_outdoor_building_from_spec({
			"id": ValleyWorldTopology.FORMAL_STARTER_COTTAGE_KEY,
			"pos": [snappedf(tent_origin.x, 0.01), snappedf(tent_origin.y, 0.01), snappedf(tent_origin.z, 0.01)],
			"rot_y": 0.0,
			"width_m": 4.8,
			"depth_m": 3.4,
			"floors": 1,
			"floor_height_m": 3.55,
			"plinth_height_m": 0.64,
			"roof_type": "gable",
			"roof_height_m": 1.95,
			"theme": "timber_cream",
			"jetty_2f": false,
			"portal_to": ValleyWorldTopology.FORMAL_STARTER_COTTAGE_PATH,
		}, true)

		var cottage_props: Array[Dictionary] = [
			{"id": "door_oak_entry", "uid": "door_oak_entry_01", "off": Vector3(0.0, 0.64, 1.76), "portal_to": ValleyWorldTopology.FORMAL_STARTER_COTTAGE_PATH, "face": "front"},
			{"id": "porch_awning_2m", "uid": "starter_porch_awning_01", "off": Vector3(0.0, 0.64, 1.78), "variant": "moss_green", "face": "front"},
			{"id": "window_shutters_flowerbox", "uid": "starter_win_left_01", "off": Vector3(-1.58, 2.38, 1.74), "variant": "blue_shutter", "face": "front"},
			{"id": "window_shutters_flowerbox", "uid": "starter_win_right_01", "off": Vector3(1.58, 2.38, 1.74), "variant": "blue_shutter", "face": "front"},
			{"id": "lantern_wall_iron", "uid": "starter_wall_lantern_01", "off": Vector3(1.24, 2.48, 1.78), "face": "front"},
			{"id": "wall_wisteria_vine", "uid": "starter_wall_vine_01", "off": Vector3(2.02, 3.82, 1.78), "face": "front"},
			{"id": "chimney_stone", "uid": "starter_chimney_01", "off": Vector3(-1.45, 5.12, -0.45)},
			{"id": "prop_flowerpots", "uid": "starter_porch_pots_01", "off": Vector3(-2.05, 0.0, 2.25), "rot_y": 14.0},
			{"id": "prop_potted_herb", "uid": "starter_door_herb_01", "off": Vector3(1.35, 0.0, 2.15), "rot_y": -15.0, "variant": "cream_pot"},
			{"id": "prop_mailbox", "uid": "starter_path_mailbox_01", "off": Vector3(1.65, 0.0, 3.45), "rot_y": 16.0},
		]
		for cp in cottage_props:
			var p_vec: Vector3 = tent_origin + (cp["off"] as Vector3)
			var b_entry: Dictionary = {
				"id": String(cp["id"]),
				"inst_uid": String(cp["uid"]),
				"pos": [snappedf(p_vec.x, 0.01), snappedf(p_vec.y, 0.01), snappedf(p_vec.z, 0.01)],
				"rot_y": float(cp.get("rot_y", 0.0)),
				"attached_bldg": ValleyWorldTopology.FORMAL_STARTER_COTTAGE_KEY,
			}
			if cp.has("face"):
				b_entry["attached_face"] = String(cp["face"])
			if cp.has("variant"):
				b_entry["variant"] = String(cp["variant"])
			if cp.has("portal_to"):
				b_entry["portal_to"] = String(cp["portal_to"])
			scene_loader.spawn_block_from_entry(b_entry, false)

		if scene_loader.find_record_by_uid("starter_garden_01").is_empty():
			scene_loader.spawn_block_from_entry({
				"id": "prop_garden_bed",
				"inst_uid": "starter_garden_01",
				"pos": [snappedf(garden_pos.x, 0.01), 0.0, snappedf(garden_pos.z, 0.01)],
				"rot_y": 0.0,
				"variant": "default",
			}, true)

		if garden != null and garden.get_plot("starter_garden_01").is_empty():
			garden.register_plot({
				"plot_uid": "starter_garden_01",
				"scene_path": ValleyWorldTopology.FORMAL_STARTER_OUTDOOR_PATH,
				"kind": "garden_bed",
				"max_slots": 4,
				"indoor": false,
				"covered": false,
			})

		if scene_loader.find_record_by_uid("cottage_yard_campfire_01").is_empty():
			var yard_fire_p: Vector3 = garden_pos + Vector3(2.4, 0.0, -0.8)
			if tg != null and not IslandLayoutsScript.is_flat_dry_level1(Vector2(yard_fire_p.x, yard_fire_p.z), tg):
				yard_fire_p = tent_origin + Vector3(3.1, 0.0, 2.4)
			scene_loader.spawn_block_from_entry({
				"id": "prop_campfire_warm",
				"inst_uid": "cottage_yard_campfire_01",
				"pos": [snappedf(yard_fire_p.x, 0.01), 0.0, snappedf(yard_fire_p.z, 0.01)],
				"rot_y": 0.0,
				"variant": "default",
				"state": {"active_heat": true},
			}, true)

		if scene_loader.find_record_by_uid("starter_yard_table_01").is_empty():
			var nook_cands: Array[Vector2] = [
				Vector2(tent_origin.x + 5.4, tent_origin.z + 5.8),
				Vector2(garden_pos.x + 4.0, garden_pos.z + 0.8),
				Vector2(tent_origin.x - 5.2, tent_origin.z + 4.4),
				Vector2(tent_origin.x + 5.8, tent_origin.z + 3.8),
				Vector2(tent_origin.x - 4.8, tent_origin.z + 1.8),
			]
			var nook_pos := Vector3.ZERO
			var nook_ok := false
			for nc in nook_cands:
				var c_clear: bool = (
					IslandLayoutsScript.is_flat_dry_level1(nc, tg)
					and IslandLayoutsScript.is_flat_dry_level1(nc + Vector2(-1.6, 0.0), tg)
					and IslandLayoutsScript.is_flat_dry_level1(nc + Vector2(1.6, 0.0), tg)
					and IslandLayoutsScript._is_clear_of_props(nc, scene_loader.spawned_records, 2.75)
					and IslandLayoutsScript._is_clear_of_props(nc + Vector2(-1.55, 0.0), scene_loader.spawned_records, 1.55)
					and IslandLayoutsScript._is_clear_of_props(nc + Vector2(1.55, 0.0), scene_loader.spawned_records, 1.55)
				)
				if c_clear and nc.distance_to(Vector2(garden_pos.x, garden_pos.z)) >= 2.5:
					nook_pos = Vector3(snappedf(nc.x, 0.25), 0.0, snappedf(nc.y, 0.25))
					nook_ok = true
					break
			if not nook_ok:
				for nc2 in nook_cands:
					var c2_clear: bool = (
						IslandLayoutsScript.is_flat_dry_level1(nc2, tg)
						and IslandLayoutsScript.is_flat_dry_level1(nc2 + Vector2(-1.45, 0.0), tg)
						and IslandLayoutsScript.is_flat_dry_level1(nc2 + Vector2(1.45, 0.0), tg)
						and IslandLayoutsScript._is_clear_of_props(nc2, scene_loader.spawned_records, 2.05)
					)
					if c2_clear and nc2.distance_to(Vector2(garden_pos.x, garden_pos.z)) >= 2.1:
						nook_pos = Vector3(snappedf(nc2.x, 0.25), 0.0, snappedf(nc2.y, 0.25))
						nook_ok = true
						break
			if nook_ok:
				scene_loader.spawn_block_from_entry({
					"id": "prop_tea_table",
					"inst_uid": "starter_yard_table_01",
					"pos": [snappedf(nook_pos.x, 0.01), 0.0, snappedf(nook_pos.z, 0.01)],
					"rot_y": 0.0,
					"variant": "default",
				}, true)
				scene_loader.spawn_block_from_entry({
					"id": "in_chair_wood",
					"inst_uid": "starter_yard_chair_01",
					"pos": [snappedf(nook_pos.x + 1.68, 0.01), 0.0, snappedf(nook_pos.z, 0.01)],
					"rot_y": -90.0,
					"variant": "default",
				}, true)
				scene_loader.spawn_block_from_entry({
					"id": "in_chair_wood",
					"inst_uid": "starter_yard_chair_02",
					"pos": [snappedf(nook_pos.x - 1.68, 0.01), 0.0, snappedf(nook_pos.z, 0.01)],
					"rot_y": 90.0,
					"variant": "sage",
				}, true)
			elif world_session.item_ledger != null:
				world_session.item_ledger.create_item({
					"kind": "furniture",
					"title": "庭院原木茶桌",
					"block_id": "prop_tea_table",
					"variant": "default",
					"owner_scope": "private",
					"owner_id": "player",
					"location": {"kind": "storage", "owner_id": "player"},
				})
				for ch_var in ["default", "sage"]:
					world_session.item_ledger.create_item({
						"kind": "furniture",
						"title": "高靠背实木椅",
						"block_id": "in_chair_wood",
						"variant": ch_var,
						"owner_scope": "private",
						"owner_id": "player",
						"location": {"kind": "storage", "owner_id": "player"},
					})

		if world_session.residents is Dictionary:
			for r_cid_k in world_session.residents.keys():
				var r_info_v: Variant = world_session.residents[r_cid_k]
				if r_info_v is Dictionary and String((r_info_v as Dictionary).get("scene_path", "")) == ValleyWorldTopology.FORMAL_STARTER_TENT_PATH:
					(r_info_v as Dictionary)["scene_path"] = ValleyWorldTopology.FORMAL_STARTER_COTTAGE_PATH

		var migrated: int = 0
		if world_session.item_ledger != null:
			migrated = world_session.item_ledger.migrate_scene_items(
				ValleyWorldTopology.FORMAL_STARTER_TENT_PATH,
				ValleyWorldTopology.FORMAL_STARTER_COTTAGE_PATH,
				{"tent_crate_table": "cottage_reading_desk"},
				"cottage_reading_desk"
			)

		var now_u: int = int(Time.get_unix_time_from_system())
		onboarding.mark_cottage_built(now_u)
		world_session.record_journal_fact({
			"kind": "settlement",
			"icon": "home",
			"char_id": "island",
			"participants": ["player"],
			"scene_path": ValleyWorldTopology.FORMAL_STARTER_OUTDOOR_PATH,
			"source": "player",
			"outcome": "completed",
			"summary": "晴窗小屋落成",
		})
		if milestones != null and milestones.has_method("mark_completed"):
			milestones.call("mark_completed", "build_cottage")
		return {"ok": true, "migrated_items": migrated, "balance": int(pay.get("balance", 0))}

	var res: Dictionary = world_session.commit_gameplay_op(scene_loader, float(world_session.solar_hour), op)
	if bool(res.get("ok", false)):
		if game.has_method("mark_nav_graph_dirty"):
			game.call("mark_nav_graph_dirty")
		if game.has_method("_refresh_outdoor_flora"):
			game.call("_refresh_outdoor_flora")
		_sync_scene_world_interactables()
		if world_visuals != null and world_visuals.has_method("sync_all"):
			world_visuals.call("sync_all")
		if game.get("command_input") != null and game.get("command_input").has_method("clear_hover_hint"):
			game.get("command_input").call("clear_hover_hint")
		if DisplayServer.get_name() == "headless":
			ToyboxSfx.play("cottage_fanfare", game)
			_trigger_nearby_bystander_celebration("sparkle", "")
			if game.get("pocket_hud") != null:
				var hud_h = game.get("pocket_hud")
				if hud_h.has_method("show_toast"):
					hud_h.call("show_toast", "晴窗小屋落成了")
				if hud_h.has_method("sync_top_bar"):
					hud_h.call("sync_top_bar")
		else:
			_play_cottage_inauguration_ceremony(tent_origin)
		onboarding_changed.emit(onboarding.phase, onboarding.export_state())
		settlement_upgraded.emit("cottage")
	return res


func _play_cottage_inauguration_ceremony(tent_origin: Vector3) -> void:
	## 2.2s warm carpentry curtain + bounce-in + chimney smoke + dedicated cottage fanfare.
	## State has already committed atomically before this runs, so saving/reloading is always safe.
	if game == null:
		return
	var hud = game.get("pocket_hud")
	if hud != null:
		if hud.has_method("open_modal"):
			hud.call("open_modal", "")
		if hud.has_method("sync_top_bar"):
			hud.call("sync_top_bar")
	var bldg_node: Node3D = null
	if scene_loader != null and scene_loader.get("buildings_root") is Node3D:
		var broot: Node3D = scene_loader.get("buildings_root") as Node3D
		for ch in broot.get_children():
			if ch is Node3D and String(ch.name).begins_with("Bldg_" + ValleyWorldTopology.FORMAL_STARTER_COTTAGE_KEY):
				bldg_node = ch as Node3D
				break
			if ch is Node3D and ValleyWorldTopology.FORMAL_STARTER_COTTAGE_KEY in String(ch.name):
				bldg_node = ch as Node3D
				break
	if bldg_node != null:
		bldg_node.scale = Vector3(0.86, 0.72, 0.86)

	# Focus camera gently onto the new cottage
	game.set("cam_desired_target_pos", tent_origin + Vector3(0.0, 1.35, 0.45))

	# Warm umber curtain (pure_black_px == 0: #2B1E1D)
	var curtain := ColorRect.new()
	curtain.name = "CottageInaugurationCurtain"
	curtain.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	curtain.color = Color("#2B1E1D", 0.0)
	curtain.mouse_filter = Control.MOUSE_FILTER_STOP
	game.add_child(curtain)

	var badge := ValleyPocketUiTheme.PocketShellPanel.new(false, 10, 14, 8)
	badge.anchor_left = 0.5
	badge.anchor_right = 0.5
	badge.anchor_top = 0.5
	badge.anchor_bottom = 0.5
	badge.grow_horizontal = Control.GROW_DIRECTION_BOTH
	badge.grow_vertical = Control.GROW_DIRECTION_BOTH
	badge.modulate.a = 0.0
	var b_lbl := ValleyPocketUiTheme.make_label("正在落成晴窗小屋…", ValleyPocketUiTheme.COL_LIGHT_TEXT, 12)
	badge.add_child(b_lbl)
	curtain.add_child(badge)

	var tw: Tween = game.create_tween()
	tw.tween_property(curtain, "color:a", 0.92, 0.28).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(badge, "modulate:a", 1.0, 0.22)
	# 3 carpentry mallet taps behind warm curtain
	tw.tween_callback(func() -> void: ToyboxSfx.play("wood_tap", game, 0.04, 1.0))
	tw.tween_interval(0.20)
	tw.tween_callback(func() -> void: ToyboxSfx.play("wood_tap", game, 0.04, 1.5))
	tw.tween_interval(0.20)
	tw.tween_callback(func() -> void: ToyboxSfx.play("wood_tap", game, 0.04, 2.0))
	tw.tween_interval(0.16)
	# Lift curtain, bounce-in cottage, play dedicated warm chord + spawn dust & chimney smoke
	tw.tween_property(badge, "modulate:a", 0.0, 0.16)
	tw.parallel().tween_property(curtain, "color:a", 0.0, 0.34).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_callback(func() -> void:
		ToyboxSfx.play("cottage_fanfare", game, 0.0, 2.0)
		if world_visuals != null and world_visuals.has_method("spawn_cottage_inauguration_fx"):
			world_visuals.call("spawn_cottage_inauguration_fx", tent_origin)
		if bldg_node != null and is_instance_valid(bldg_node):
			var btw: Tween = game.create_tween()
			btw.tween_property(bldg_node, "scale", Vector3(1.04, 1.06, 1.04), 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			btw.tween_property(bldg_node, "scale", Vector3.ONE, 0.20).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		_trigger_nearby_bystander_celebration("sparkle", "")
		if hud != null and hud.has_method("show_toast"):
			hud.call("show_toast", "晴窗小屋落成了")
	)
	tw.tween_interval(0.40)
	tw.tween_callback(func() -> void:
		if is_instance_valid(curtain):
			curtain.queue_free()
	)


# =============================================================================
# Stage 5C · Forage/Plant Milestone Hooks & Camp Naming Ceremony
# =============================================================================
func _trigger_nearby_bystander_celebration(emote_id: String, phrase: String, exclude_cid: String = "") -> void:
	if scene_loader == null:
		return
	var skip_l: String = exclude_cid.strip_edges().to_lower()
	for act in scene_loader.resident_actors:
		if not is_instance_valid(act):
			continue
		if not skip_l.is_empty() and act.char_id.to_lower() == skip_l:
			continue
		if act.active_bubble_info.is_empty():
			if act.state == ValleyResidentActor.State.STANDING:
				act.trigger_greet_hop()
			# Offline residents use icon-only bubbles (zero hardcoded dialogue lines)
			act.show_pixel_bubble(emote_id, "", 2.8)
			break


func notify_fruit_picked_up() -> void:
	if onboarding != null and onboarding.phase == "gather_fruit":
		onboarding.record_foraged_fruit(1)
		onboarding_changed.emit(onboarding.phase, onboarding.export_state())
	if milestones != null and milestones.has_method("mark_completed"):
		if bool(milestones.call("mark_completed", "first_forage")):
			if game != null and game.get("pocket_hud") != null and game.get("pocket_hud").has_method("sync_top_bar"):
				game.get("pocket_hud").call("sync_top_bar")


func notify_garden_planted() -> void:
	if milestones != null and milestones.has_method("mark_completed"):
		if bool(milestones.call("mark_completed", "first_plant")):
			if game != null and game.get("pocket_hud") != null and game.get("pocket_hud").has_method("sync_top_bar"):
				game.get("pocket_hud").call("sync_top_bar")


func notify_tool_purchased(def_id: String) -> void:
	var clean: String = def_id.strip_edges().to_lower()
	if clean in ["fishing_rod", "watering_can"]:
		if milestones != null and milestones.has_method("mark_completed"):
			if bool(milestones.call("mark_completed", "buy_first_tool")):
				if game != null and game.get("pocket_hud") != null and game.get("pocket_hud").has_method("sync_top_bar"):
					game.get("pocket_hud").call("sync_top_bar")


func notify_decor_placed() -> void:
	if milestones != null and milestones.has_method("mark_completed"):
		if bool(milestones.call("mark_completed", "first_decor")):
			if game != null and game.get("pocket_hud") != null and game.get("pocket_hud").has_method("sync_top_bar"):
				game.get("pocket_hud").call("sync_top_bar")


func _is_resident_busy_for_follow(cid: String) -> bool:
	var cl: String = cid.strip_edges().to_lower()
	if world_session != null and world_session.activities.has(cl):
		return true
	if fishing != null and not fishing.get_active_cast_for(cid).is_empty():
		return true
	if cooking != null and not cooking.active_dishes.is_empty():
		for dk in cooking.active_dishes.keys():
			var d_d: Dictionary = cooking.active_dishes[dk] as Dictionary
			if String(d_d.get("owner_id", d_d.get("creator_id", ""))).to_lower() == cl and String(d_d.get("status", "")) == "cooking":
				return true
	if autonomy_director != null and autonomy_director.action_scheduler != null:
		var acmd: Dictionary = autonomy_director.action_scheduler.get_active_command(cid)
		if not acmd.is_empty():
			var v: String = String(acmd.get("verb", "")).strip_edges().to_lower()
			if v in ["read", "fish", "cook"]:
				return true
	return false


func maybe_companion_follow_into_interior(dest_path: String, allow_unselected: bool = false) -> String:
	## Only called by interactive player portal clicks and map "前往这里" clicks —
	## never by programmatic load_scene_by_path() calls, keeping off-scene camera-away tests intact.
	## Peeking into the cottage with no selected resident preserves camera-independent viewing;
	## entering the camping tent, clicking via Map, or having a selected companion brings them along.
	if scene_loader == null or world_session == null or game == null:
		return ""
	if world_session.world_mode != "formal" or dest_path.is_empty() or dest_path.begins_with("guest://"):
		return ""
	var entering_tent: bool = (not scene_loader.is_indoor_scene) and dest_path == ValleyWorldTopology.FORMAL_STARTER_TENT_PATH
	var entering_cottage: bool = (not scene_loader.is_indoor_scene) and dest_path == ValleyWorldTopology.FORMAL_STARTER_COTTAGE_PATH
	var exiting_home: bool = scene_loader.is_indoor_scene and dest_path == ValleyWorldTopology.FORMAL_STARTER_OUTDOOR_PATH
	if not entering_tent and not entering_cottage and not exiting_home:
		return ""
	# If destination already has any tracked resident, do not pull another companion over.
	if world_session.residents is Dictionary:
		for raw_cid in world_session.residents.keys():
			var info_v: Variant = world_session.residents[raw_cid]
			if info_v is Dictionary and String((info_v as Dictionary).get("scene_path", "")) == dest_path:
				return ""
	if world_session.scenes.has(dest_path):
		var dst_sc: Dictionary = world_session.scenes[dest_path] as Dictionary
		var dst_refs: Array = dst_sc.get("residents_ref", []) as Array
		if not dst_refs.is_empty():
			return ""

	var lead: ValleyResidentActor = game.call("get_command_resident") as ValleyResidentActor if game.has_method("get_command_resident") else null
	if (lead == null or not is_instance_valid(lead)) and (entering_tent or allow_unselected):
		for cand in scene_loader.resident_actors:
			if is_instance_valid(cand) and not cand.is_queued_for_deletion():
				lead = cand
				break
	if lead == null or not is_instance_valid(lead):
		return ""
	if _is_resident_busy_for_follow(lead.char_id):
		return ""
	# When exiting indoors, only follow back outside if standing idle (keep seated/resting residents indoors).
	if exiting_home and lead.state != ValleyResidentActor.State.STANDING:
		return ""

	var cid: String = lead.char_id
	if autonomy_director != null and autonomy_director.action_scheduler != null:
		if autonomy_director.action_scheduler.get_active_priority(cid) <= 10:
			autonomy_director.action_scheduler.cancel(cid, "follow_companion")
	world_session.transfer(cid, dest_path)
	return cid


func complete_companion_follow_after_load(follow_cid: String, dest_path: String) -> void:
	if follow_cid.is_empty() or scene_loader == null or game == null or world_session == null:
		return
	if scene_loader.current_scene_path != dest_path:
		return
	for existing in scene_loader.resident_actors:
		if is_instance_valid(existing) and existing.char_id.to_lower() == follow_cid.to_lower():
			return
	var spawn_pos := Vector3(0.0, 0.0, 1.35)
	if dest_path == ValleyWorldTopology.FORMAL_STARTER_COTTAGE_PATH:
		spawn_pos = Vector3(0.0, 0.0, 2.35)
	elif dest_path == ValleyWorldTopology.FORMAL_STARTER_OUTDOOR_PATH:
		var tent_p: Vector3 = onboarding.get_tent_pos_vec3(Vector3(-2.0, 0.0, -2.0)) if onboarding != null else Vector3(-2.0, 0.0, -2.0)
		spawn_pos = Vector3(tent_p.x, 0.0, tent_p.z + 3.4)
	var sp_res: Dictionary = scene_loader.spawn_or_replace_resident(
		follow_cid,
		spawn_pos,
		float(game.get("cam_pitch_deg")),
		float(game.get("cam_yaw_deg")),
		""
	)
	if bool(sp_res.get("ok", false)):
		var act: ValleyResidentActor = sp_res.get("actor", null) as ValleyResidentActor
		if act != null and is_instance_valid(act):
			if game.has_method("select_command_resident"):
				game.call("select_command_resident", act)
			act.trigger_greet_hop()
		world_session.capture(scene_loader, float(world_session.solar_hour))
		var hud = game.get("pocket_hud")
		if hud != null and hud.has_method("sync_top_bar"):
			hud.call("sync_top_bar")


func complete_arrival_naming(island_name_input: String) -> Dictionary:
	if world_session == null or onboarding == null or economy == null:
		return {"ok": false, "reason": "not_ready"}
	var clean_name: String = island_name_input.strip_edges().left(16)
	if clean_name.is_empty():
		clean_name = "MaiValley"
	var now_u: int = int(Time.get_unix_time_from_system())
	var op := func() -> Dictionary:
		world_session.island_name = clean_name
		world_session.set_setting("onboarded", true)
		onboarding.complete_naming(now_u)
		var pay: Dictionary = economy.credit("player", 220, "arrival_allowance")
		world_session.record_journal_fact({
			"kind": "arrival",
			"icon": "flag",
			"char_id": "island",
			"participants": ["player"],
			"scene_path": ValleyWorldTopology.FORMAL_STARTER_OUTDOOR_PATH,
			"source": "player",
			"outcome": "completed",
			"summary": "登岛纪念日 · 在%s搭起了第一顶帐篷" % clean_name,
		})
		return {"ok": true, "island_name": clean_name, "balance": int(pay.get("balance", economy.get_balance("player")))}

	var res: Dictionary = world_session.commit_gameplay_op(scene_loader, float(world_session.solar_hour), op)
	if bool(res.get("ok", false)):
		ThemeUI.play_sfx("success", game)
		onboarding_changed.emit(onboarding.phase, onboarding.export_state())
	return res


func claim_island_milestone(milestone_id: String) -> Dictionary:
	if world_session == null or milestones == null or economy == null:
		return {"ok": false, "reason": "not_ready"}
	var res: Dictionary = world_session.commit_gameplay_op(scene_loader, float(world_session.solar_hour), func() -> Dictionary:
		return milestones.claim(milestone_id, economy)
	)
	if bool(res.get("ok", false)):
		ThemeUI.play_sfx("coin", game)
		if game != null and game.get("pocket_hud") != null and game.get("pocket_hud").has_method("sync_top_bar"):
			game.get("pocket_hud").call("sync_top_bar")
	return res


# =============================================================================
# Pond Fish Stocking & Tabletop Shared Dining Loop
# =============================================================================
func _cool_tabletop_dishes(step_s: float) -> void:
	if cooking == null or world_session == null or world_session.item_ledger == null or scene_loader == null:
		return
	if scene_loader.current_scene_path.begins_with("guest://"):
		return
	var surf_items: Array[Dictionary] = world_session.item_ledger.get_surface_items_in_scene(scene_loader.current_scene_path)
	for sit in surf_items:
		var ikind: String = String(sit.get("kind", "")).to_lower()
		var st: Dictionary = sit.get("state", {}) if sit.get("state", null) is Dictionary else {}
		var left: int = int(st.get("servings_left", st.get("servings_remaining", 0)))
		if not (ikind in ["food", "tea", "dish", "drink"]) and left <= 0:
			continue
		var cur_t: float = float(st.get("temp_c", 22.0))
		if cur_t > 22.5:
			cooking.cool_drink(sit, step_s, 22.0, world_session.item_ledger)


func _apply_meal_satisfaction(cid: String, fullness_b: float, warmth_b: float, is_drink: bool) -> void:
	var clean_cid: String = cid.strip_edges().to_lower()
	if clean_cid.is_empty() or clean_cid == "player":
		return
	if resident_needs != null and resident_needs.has_method("satisfy_meal"):
		resident_needs.satisfy_meal(clean_cid, fullness_b, warmth_b, is_drink)


func has_nearby_heat_station(max_dist_m: float = 6.5) -> bool:
	if scene_loader == null:
		return false
	var ref_pos: Vector3 = Vector3.ZERO
	var has_ref: bool = false
	for act in scene_loader.resident_actors:
		if is_instance_valid(act):
			ref_pos = act.current_anchor_pos
			has_ref = true
			break
	for rec in scene_loader.spawned_records:
		var bid: String = String((rec.get("data", {}) as Dictionary).get("id", "")).to_lower()
		if "campfire" in bid or "stove" in bid or "cook_counter" in bid:
			var rn: Node3D = rec.get("node", null) as Node3D
			if scene_loader.is_indoor_scene or not has_ref or (rn != null and is_instance_valid(rn) and rn.global_position.distance_to(ref_pos) <= max_dist_m):
				return true
	return false


func reheat_dish_item(item_id: String) -> Dictionary:
	if cooking == null or world_session == null or world_session.item_ledger == null:
		return {"ok": false, "reason": "not_ready", "reason_zh": "灶火尚未就绪"}
	if not has_nearby_heat_station():
		return {"ok": false, "reason": "no_heat_station", "reason_zh": "靠近篝火或灶台就能温热啦"}
	var ledger = world_session.item_ledger
	var it: Dictionary = ledger.get_item(item_id)
	if it.is_empty():
		return {"ok": false, "reason": "item_not_found", "reason_zh": "找不到这份料理"}
	var st: Dictionary = it.get("state", {}) if it.get("state", null) is Dictionary else {}
	var is_drink: bool = bool(st.get("is_drink", String(it.get("kind", "")).to_lower() in ["tea", "drink"]))
	var target_t: float = 76.0 if is_drink else 64.0
	var now_u: int = int(Time.get_unix_time_from_system())
	var res: Dictionary = world_session.commit_gameplay_op(scene_loader, float(world_session.solar_hour), func() -> Dictionary:
		return cooking.reheat_drink(it, target_t, now_u, ledger)
	)
	if bool(res.get("ok", false)):
		ToyboxSfx.play("cook_chime", game if game != null else self)
	return res


func taste_dish_item(item_id: String, eater_cid: String = "") -> Dictionary:
	if world_session == null or world_session.item_ledger == null:
		return {"ok": false, "reason": "not_ready"}
	var ledger = world_session.item_ledger
	var it: Dictionary = ledger.get_item(item_id)
	if it.is_empty():
		return {"ok": false, "reason": "item_not_found"}
	var eff_eater: String = eater_cid.strip_edges()
	if eff_eater.is_empty() and scene_loader != null and not scene_loader.resident_actors.is_empty():
		eff_eater = scene_loader.resident_actors[0].char_id
	var ikind: String = String(it.get("kind", "")).to_lower()
	var st: Dictionary = it.get("state", {}) if it.get("state", null) is Dictionary else {}
	var is_drink: bool = bool(st.get("is_drink", ikind in ["tea", "drink"]))
	var res: Dictionary = {"ok": false}
	if cooking != null and (ikind in ["food", "tea", "dish", "drink"] or st.has("servings_left") or st.has("servings_remaining")):
		res = world_session.commit_gameplay_op(scene_loader, float(world_session.solar_hour), func() -> Dictionary:
			var sr: Dictionary = cooking.take_serving(it, eff_eater if not eff_eater.is_empty() else "player", ledger)
			if not bool(sr.get("ok", false)):
				return sr
			if int(sr.get("servings_left", 0)) <= 0:
				ledger.consume_item(item_id, "")
				if scene_loader != null:
					ledger.reconcile_live_scene(scene_loader)
			return sr
		)
	elif ikind == "fruit":
		res = world_session.commit_gameplay_op(scene_loader, float(world_session.solar_hour), func() -> Dictionary:
			var cr: Dictionary = ledger.consume_item(item_id, "")
			if bool(cr.get("ok", false)) and scene_loader != null:
				ledger.reconcile_live_scene(scene_loader)
			return cr
		)
	if bool(res.get("ok", false)):
		var fb: float = float(res.get("fullness_boost", st.get("fullness_boost", 0.28)))
		var wb: float = float(res.get("warmth_boost", st.get("warmth_boost", 0.22 if ikind != "fruit" else 0.04)))
		_apply_meal_satisfaction(eff_eater, fb, wb, is_drink)
		ToyboxSfx.play("cook_chime", game if game != null else self)
		if scene_loader != null and not eff_eater.is_empty():
			for act in scene_loader.resident_actors:
				if is_instance_valid(act) and act.char_id.to_lower() == eff_eater.to_lower():
					if act.state == ValleyResidentActor.State.STANDING:
						act.trigger_greet_hop()
					act.show_pixel_bubble("heart", "", 2.4)
					break
	return res


func stock_caught_fish_to_pond(item_id: String, preferred_water_cell: Vector2i = Vector2i(-999, -999)) -> Dictionary:
	if fishing == null or world_session == null or world_session.item_ledger == null or scene_loader == null:
		return {"ok": false, "reason": "not_ready", "reason_zh": "鱼塘尚未就绪"}
	if scene_loader.is_indoor_scene or scene_loader.current_scene_path.begins_with("guest://"):
		return {"ok": false, "reason": "must_be_outdoor", "reason_zh": "走到户外池塘边才能放养"}
	var ledger = world_session.item_ledger
	var fish_it: Dictionary = ledger.get_item(item_id)
	if fish_it.is_empty() or String(fish_it.get("kind", "")).to_lower() != "fish":
		return {"ok": false, "reason": "fish_not_found", "reason_zh": "找不到这条鱼"}

	var tg = game.get("terrain_grid") if game != null else null
	var chosen_cell: Vector2i = preferred_water_cell
	if tg != null and bool(tg.get("is_active")):
		if not tg.is_in_bounds(chosen_cell.x, chosen_cell.y) or not tg.is_water(chosen_cell.x, chosen_cell.y):
			chosen_cell = Vector2i(-999, -999)
			for cid_k in fishing.casts.keys():
				var cd: Dictionary = fishing.casts[cid_k] as Dictionary
				if String(cd.get("scene_path", "")) == scene_loader.current_scene_path:
					var wc_v: Variant = cd.get("water_cell", Vector2i(-999, -999))
					if wc_v is Vector2i and tg.is_in_bounds((wc_v as Vector2i).x, (wc_v as Vector2i).y) and tg.is_water((wc_v as Vector2i).x, (wc_v as Vector2i).y):
						chosen_cell = wc_v as Vector2i
						break
			if chosen_cell.x < 0:
				var ref_p: Vector3 = Vector3.ZERO
				if not scene_loader.resident_actors.is_empty() and is_instance_valid(scene_loader.resident_actors[0]):
					ref_p = scene_loader.resident_actors[0].global_position
				var best_d: float = 1.0e9
				for rz in range(int(tg.rows)):
					for cx in range(int(tg.cols)):
						if tg.is_water(cx, rz):
							var wp: Vector3 = tg.cell_center_world(cx, rz)
							var d: float = wp.distance_to(ref_p)
							if d < best_d:
								best_d = d
								chosen_cell = Vector2i(cx, rz)
	if chosen_cell.x < 0:
		if tg != null and bool(tg.get("is_active")):
			return {"ok": false, "reason": "no_water", "reason_zh": "附近没有可放养的池塘"}
		chosen_cell = Vector2i(0, 0)

	var fst: Dictionary = fish_it.get("state", {}) if fish_it.get("state", null) is Dictionary else {}
	var fish_title: String = String(fish_it.get("title", fst.get("species_name", "小鱼")))
	var saved_fish_snap: Dictionary = fish_it.duplicate(true)
	var spec: Dictionary = {
		"species_id": String(fst.get("species_id", String(fish_it.get("definition_id", "fish")).trim_prefix("fish_"))),
		"species_name": fish_title,
		"pattern_variant": String(fst.get("pattern_variant", fish_it.get("variant", "default"))),
		"length_mm": int(fst.get("length_mm", 220)),
		"is_rare_variant": bool(fst.get("is_rare_variant", false)),
		"saved_item": saved_fish_snap,
	}
	var sc_path: String = scene_loader.current_scene_path
	var tx: Dictionary = world_session.commit_gameplay_op(scene_loader, float(world_session.solar_hour), func() -> Dictionary:
		var cons: Dictionary = ledger.consume_item(item_id, "")
		if not bool(cons.get("ok", false)):
			return cons
		var st_res: Dictionary = fishing.stock_fish(item_id, "player", sc_path, chosen_cell, spec, tg if (tg != null and bool(tg.get("is_active"))) else null)
		if not bool(st_res.get("ok", false)):
			ledger.create_item(cons["item"] as Dictionary)
			return st_res
		world_session.record_journal_fact({
			"kind": "fishing",
			"icon": "leaf",
			"char_id": "player",
			"participants": ["player"],
			"scene_path": sc_path,
			"source": "player",
			"outcome": "completed",
			"summary": "把%s放养进了岛上池塘" % fish_title,
		})
		return st_res
	)
	if bool(tx.get("ok", false)):
		ToyboxSfx.play("water_plop", game if game != null else self)
		if world_visuals != null and world_visuals.has_method("sync_stocked_fish"):
			world_visuals.call("sync_stocked_fish")
		if milestones != null and milestones.has_method("mark_completed"):
			if bool(milestones.call("mark_completed", "stock_first_fish")) and game != null and game.get("pocket_hud") != null and game.get("pocket_hud").has_method("sync_top_bar"):
				game.get("pocket_hud").call("sync_top_bar")
		_trigger_nearby_bystander_celebration("sparkle", "")
	return tx


func scoop_nearest_stocked_fish_to_bag(water_cell: Vector2i = Vector2i(-999, -999)) -> Dictionary:
	if world_session == null or world_session.item_ledger == null or scene_loader == null or fishing == null:
		return {"ok": false, "reason": "runtime_not_ready"}
	if scene_loader.current_scene_path.begins_with("guest://"):
		return {"ok": false, "reason": "guest_world"}
	var sc_path: String = scene_loader.current_scene_path
	var list_s: Array[Dictionary] = fishing.get_stocked_fish_in_scene(sc_path)
	if list_s.is_empty():
		return {"ok": false, "reason": "no_stocked_fish"}
	var best_id: String = String(list_s[0].get("item_id", ""))
	var best_d: float = 999999.0
	if water_cell.x > -900:
		for ent in list_s:
			var wc_v: Variant = ent.get("water_cell", Vector2i.ZERO)
			var wc: Vector2i = wc_v if wc_v is Vector2i else Vector2i.ZERO
			if wc_v is Array and (wc_v as Array).size() >= 2:
				wc = Vector2i(int((wc_v as Array)[0]), int((wc_v as Array)[1]))
			var d: float = Vector2(wc - water_cell).length()
			if d < best_d:
				best_d = d
				best_id = String(ent.get("item_id", ""))
	var ledger = world_session.item_ledger
	var tx_sc: Dictionary = world_session.commit_gameplay_op(scene_loader, float(world_session.solar_hour), func() -> Dictionary:
		var free_slot: int = ledger.find_free_backpack_slot("player")
		if free_slot < 0:
			return {"ok": false, "reason": "backpack_full", "reason_zh": "小岛行囊已经装满啦"}
		var sc_res: Dictionary = fishing.scoop_stocked_fish(best_id, "player")
		if not bool(sc_res.get("ok", false)):
			return sc_res
		var entry_d: Dictionary = sc_res.get("entry", {}) as Dictionary
		var spec_d: Dictionary = entry_d.get("specimen", {}) as Dictionary
		var restore_it: Dictionary = (spec_d.get("saved_item", {}) as Dictionary).duplicate(true) if spec_d.get("saved_item", null) is Dictionary else {}
		if restore_it.is_empty():
			restore_it = {
				"item_id": best_id,
				"kind": "fish",
				"title": String(spec_d.get("species_name", "池塘小鱼")),
				"block_id": "prop_fish_basket",
				"variant": String(spec_d.get("pattern_variant", "default")),
				"owner_scope": "private",
				"owner_id": "player",
				"state": spec_d.duplicate(true),
			}
		restore_it["item_id"] = best_id if not ledger.items.has(best_id) else ""
		restore_it["location"] = {"kind": "backpack", "holder_id": "player", "slot_idx": free_slot}
		var cr: Dictionary = ledger.create_item(restore_it)
		if not bool(cr.get("ok", false)):
			return cr
		return {"ok": true, "item_id": String((cr["item"] as Dictionary).get("item_id", best_id)), "title": String(restore_it.get("title", "小鱼"))}
	)
	if bool(tx_sc.get("ok", false)):
		ToyboxSfx.play("water_plop", game if game != null else self)
		if world_visuals != null and world_visuals.has_method("sync_stocked_fish"):
			world_visuals.call("sync_stocked_fish")
	return tx_sc


func _pick_dining_table_spot_for_dish(block_id: String) -> Dictionary:
	if scene_loader == null or world_session == null or world_session.item_ledger == null:
		return {}
	var ledger = world_session.item_ledger
	var seat_positions: Array[Vector3] = []
	if autonomy_director != null:
		for aff in autonomy_director.discover_scene_affordances(null, true):
			if String(aff.get("role", "")) == "rest_seat":
				seat_positions.append(aff.get("focus_pos", aff.get("approach_pos", Vector3.ZERO)) as Vector3)
	var best_host_uid: String = ""
	var best_seat_cnt: int = -1
	for rec in scene_loader.spawned_records:
		var planes: Array[Dictionary] = scene_loader.get_record_local_surface_planes(rec)
		if planes.is_empty():
			continue
		var uid: String = String((rec.get("data", {}) as Dictionary).get("inst_uid", ""))
		var rn: Node3D = rec.get("node", null) as Node3D
		if uid.is_empty() or rn == null or not is_instance_valid(rn):
			continue
		var near_seats: int = 0
		for sp in seat_positions:
			if sp.distance_to(rn.global_position) <= 3.6:
				near_seats += 1
		if near_seats > best_seat_cnt:
			var try_spot: Dictionary = ledger.find_available_surface_spot(scene_loader, block_id, uid)
			if not try_spot.is_empty() and String(try_spot.get("host_uid", "")) == uid:
				best_seat_cnt = near_seats
				best_host_uid = uid
	if not best_host_uid.is_empty():
		return ledger.find_available_surface_spot(scene_loader, block_id, best_host_uid)
	return ledger.find_available_surface_spot(scene_loader, block_id)


func _resolve_meal_handheld_prop(dish_it: Dictionary, is_drink: bool) -> String:
	var hp: String = String(dish_it.get("handheld_prop", "")).strip_edges().to_lower()
	if hp in ["soup_bowl", "tea_cup", "coffee_cup", "croissant"]:
		return hp
	var def_l: String = String(dish_it.get("definition_id", "")).to_lower()
	var title_l: String = String(dish_it.get("title", "")).to_lower()
	if "soup" in def_l or "stew" in def_l or "汤" in title_l or "锅" in title_l:
		return "soup_bowl"
	return "tea_cup" if is_drink else "croissant"


static func _collect_collision_rids(node: Node, out: Array[RID]) -> void:
	if node == null or not is_instance_valid(node):
		return
	if node is CollisionObject3D:
		out.append((node as CollisionObject3D).get_rid())
	for ch in node.get_children():
		_collect_collision_rids(ch, out)


func _find_valid_dining_seats_for_table(table_pos: Vector3, table_uid: String) -> Array[Dictionary]:
	var seat_rows: Array[Dictionary] = []
	if autonomy_director == null or scene_loader == null:
		return seat_rows
	var w3d: World3D = scene_loader.get_world_3d()
	var table_rids: Array[RID] = []
	var table_bound_uids: Dictionary = {table_uid: true}
	var tbl_rec: Dictionary = scene_loader.find_record_by_uid(table_uid)
	if not tbl_rec.is_empty() and is_instance_valid(tbl_rec.get("node", null)):
		_collect_collision_rids(tbl_rec["node"] as Node, table_rids)
	for rec_sb in scene_loader.spawned_records:
		var d_sb: Dictionary = rec_sb.get("data", {}) if rec_sb.get("data", null) is Dictionary else {}
		var sb_d: Variant = d_sb.get("surface_binding", null)
		if sb_d is Dictionary and String((sb_d as Dictionary).get("host_uid", "")) == table_uid:
			var sb_uid: String = String(d_sb.get("inst_uid", ""))
			if not sb_uid.is_empty():
				table_bound_uids[sb_uid] = true
			if is_instance_valid(rec_sb.get("node", null)):
				_collect_collision_rids(rec_sb["node"] as Node, table_rids)
	for aff in autonomy_director.discover_scene_affordances(null, true):
		if String(aff.get("role", "")) != "rest_seat":
			continue
		var s_info: Dictionary = aff.get("seat_info", {}) as Dictionary
		var sock_uid: String = String(s_info.get("socket_uid", ""))
		var block_uid: String = String(aff.get("inst_uid", ""))
		if sock_uid.is_empty() or block_uid.is_empty():
			continue
		if shared_activity != null and shared_activity.is_seat_occupied(sock_uid):
			continue
		var seat_pos: Vector3 = s_info.get("anchor_pos", aff.get("focus_pos", aff.get("approach_pos", table_pos))) as Vector3
		var seat_floor_y: float = float((aff.get("approach_pos", seat_pos) as Vector3).y)
		if absf(seat_floor_y - table_pos.y) >= 0.50:
			continue
		var delta_xz := Vector2(table_pos.x - seat_pos.x, table_pos.z - seat_pos.z)
		var dist_xz: float = delta_xz.length()
		if dist_xz < 0.35 or dist_xz > 1.85:
			continue
		var to_table_xz: Vector2 = delta_xz / maxf(0.001, dist_xz)
		var yaw_rad: float = deg_to_rad(float(s_info.get("facing_deg", 0.0)))
		var seat_fwd_xz := Vector2(sin(yaw_rad), cos(yaw_rad))
		if seat_fwd_xz.dot(to_table_xz) < 0.50:
			continue
		if w3d != null and block_uid != table_uid:
			var ex_rids: Array[RID] = table_rids.duplicate()
			var s_node: Variant = s_info.get("seat_node", null)
			if s_node is Node and is_instance_valid(s_node):
				_collect_collision_rids(s_node as Node, ex_rids)
			var eye_y: float = maxf(seat_pos.y, table_pos.y) + 0.95
			var eye_seat := Vector3(seat_pos.x, eye_y, seat_pos.z)
			var eye_table := Vector3(table_pos.x, eye_y, table_pos.z)
			var los: Dictionary = ValleyPhysicsContract.raycast_los(w3d, eye_seat, eye_table, false, ex_rids)
			if not bool(los.get("clear", true)):
				var blk_u: String = String(los.get("blocked_by_uid", ""))
				if not table_bound_uids.has(blk_u) and blk_u != block_uid:
					continue
		var ng_d = game.get("nav_graph") if game != null else null
		if ng_d != null and bool(ng_d.get("is_baked")) and ng_d.has_method("find_nearest_walkable_index"):
			var app_p: Vector3 = aff.get("approach_pos", seat_pos) as Vector3
			var w_idx_d: int = int(ng_d.call("find_nearest_walkable_index", app_p, 0.55))
			if w_idx_d < 0:
				continue
		seat_rows.append({
			"sock_uid": sock_uid,
			"block_uid": block_uid,
			"dist": dist_xz,
		})
	seat_rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["dist"]) < float(b["dist"]))
	return seat_rows


func host_tabletop_shared_meal(
	dish_item_id: String,
	preferred_table_uid: String = "",
	explicit_actor_ids: Array[String] = [],
	cmd_source: String = "player"
) -> Dictionary:
	if cooking == null or shared_activity == null or world_session == null or world_session.item_ledger == null or scene_loader == null:
		return {"ok": false, "reason": "not_ready", "reason_zh": "餐桌尚未就绪"}
	if scene_loader.current_scene_path.begins_with("guest://"):
		return {"ok": false, "reason": "guest_world", "reason_zh": "访客小院仅可参观"}
	var ledger = world_session.item_ledger
	var dish_it: Dictionary = ledger.get_item(dish_item_id)
	if dish_it.is_empty():
		return {"ok": false, "reason": "dish_not_found", "reason_zh": "找不到这道料理"}
	var dst: Dictionary = dish_it.get("state", {}) if dish_it.get("state", null) is Dictionary else {}
	var servings_left: int = int(dst.get("servings_left", dst.get("servings_remaining", 0)))
	if servings_left <= 0:
		return {"ok": false, "reason": "no_servings_left", "reason_zh": "这道料理已经享用完啦"}

	var dloc: Dictionary = dish_it.get("location", {}) if dish_it.get("location", null) is Dictionary else {}
	var lkind: String = String(dloc.get("kind", ""))
	if lkind in ["backpack", "held"]:
		var holder_id: String = String(dloc.get("holder_id", "player"))
		var spot: Dictionary = {}
		var blk_id_s: String = String(dish_it.get("block_id", "prop_dish_baked_carp"))
		if not preferred_table_uid.is_empty():
			spot = ledger.find_available_surface_spot(scene_loader, blk_id_s, preferred_table_uid)
		if spot.is_empty():
			spot = _pick_dining_table_spot_for_dish(blk_id_s)
		if spot.is_empty():
			return {"ok": false, "reason": "no_table_surface", "reason_zh": "附近没有可摆餐的空桌面"}
		var place_tx: Dictionary = world_session.commit_gameplay_op(scene_loader, float(world_session.solar_hour), func() -> Dictionary:
			return ledger.place_item_on_surface(scene_loader, holder_id, dish_item_id, spot)
		)
		if not bool(place_tx.get("ok", false)):
			return {"ok": false, "reason": String(place_tx.get("reason", "place_failed")), "reason_zh": "桌面暂时放不下"}
		dish_it = ledger.get_item(dish_item_id)
		dloc = dish_it.get("location", {}) as Dictionary
		lkind = String(dloc.get("kind", ""))

	if lkind != "world_surface" or String(dloc.get("scene_path", "")) != scene_loader.current_scene_path:
		return {"ok": false, "reason": "dish_not_on_table", "reason_zh": "先把料理端上当前场景的桌面吧"}

	var host_table_uid: String = String(dloc.get("host_uid", ""))
	var table_rec: Dictionary = scene_loader.find_record_by_uid(host_table_uid)
	var table_pos: Vector3 = (table_rec["node"] as Node3D).global_position if (not table_rec.is_empty() and is_instance_valid(table_rec.get("node", null))) else Vector3.ZERO

	var diner_actors: Array[ValleyResidentActor] = []
	var cmd_cid: String = String(game.get("command_resident_id")).to_lower() if game != null else ""
	var want_filter: Dictionary = {}
	for ec in explicit_actor_ids:
		want_filter[ec.strip_edges().to_lower()] = true
	for act in scene_loader.resident_actors:
		if is_instance_valid(act) and not act.is_queued_for_deletion():
			if not want_filter.is_empty() and not want_filter.has(act.char_id.to_lower()):
				continue
			if not cmd_cid.is_empty() and act.char_id.to_lower() == cmd_cid:
				diner_actors.push_front(act)
			else:
				diner_actors.append(act)
	if diner_actors.is_empty():
		return {"ok": false, "reason": "no_residents_here", "reason_zh": "屋里或附近还没有同住伙伴"}

	var seat_rows: Array[Dictionary] = _find_valid_dining_seats_for_table(table_pos, host_table_uid)
	var avail_seat_uids: Array[String] = []
	var sock_to_block: Dictionary = {}
	for sr in seat_rows:
		var su: String = String(sr["sock_uid"])
		if not avail_seat_uids.has(su):
			avail_seat_uids.append(su)
			sock_to_block[su] = String(sr["block_uid"])

	if avail_seat_uids.is_empty():
		return {"ok": false, "reason": "no_free_seat", "reason_zh": "桌旁还没有面向餐桌的空椅子，放把椅子就能围坐啦"}

	var max_diners: int = mini(avail_seat_uids.size(), mini(servings_left, mini(6, diner_actors.size())))
	var chosen_actors: Array[ValleyResidentActor] = diner_actors.slice(0, max_diners)

	var is_drink: bool = bool(dst.get("is_drink", String(dish_it.get("kind", "")).to_lower() in ["tea", "drink"]))
	var act_kind: String = "tea_time" if is_drink else "shared_meal"
	var dish_title: String = String(dish_it.get("title", "热菜"))
	var sc_path: String = scene_loader.current_scene_path
	var now_t: float = float(Time.get_ticks_msec()) / 1000.0
	var fb_boost: float = float(dst.get("fullness_boost", 0.34))
	var wb_boost: float = float(dst.get("warmth_boost", 0.24))
	var prop_eat: String = _resolve_meal_handheld_prop(dish_it, is_drink)

	# Stage 1: Reserve seats & create activity WITHOUT deducting servings yet (dish stays intact steaming on table!)
	var tx_res: Dictionary = world_session.commit_gameplay_op(scene_loader, float(world_session.solar_hour), func() -> Dictionary:
		for da in chosen_actors:
			shared_activity.leave_all_for_actor(da.char_id, now_t)
		var host_cid: String = chosen_actors[0].char_id
		var cr_act: Dictionary = shared_activity.create_activity({
			"kind": act_kind,
			"host_id": host_cid,
			"scene_path": sc_path,
			"target_uid": host_table_uid,
			"dish_item_id": dish_item_id,
			"available_seats": avail_seat_uids,
			"max_slots": maxi(2, chosen_actors.size()),
			"open_slots": maxi(0, chosen_actors.size() - 1),
			"host_takes_serving": false,
			"start_t": now_t,
		}, dish_it, cooking, ledger)
		if not bool(cr_act.get("ok", false)):
			return cr_act
		var aid: String = String(cr_act.get("activity_id", ""))
		var joined_cids: Array[String] = [host_cid]
		var seat_by_cid: Dictionary = {}
		if not String(cr_act.get("seat_uid", "")).is_empty():
			seat_by_cid[host_cid] = String(cr_act["seat_uid"])
		for idx in range(1, chosen_actors.size()):
			var guest_cid: String = chosen_actors[idx].char_id
			var jr: Dictionary = shared_activity.join_activity(aid, guest_cid, now_t, "participant", dish_it, cooking, ledger, true)
			if bool(jr.get("ok", false)):
				joined_cids.append(guest_cid)
				if not String(jr.get("seat_uid", "")).is_empty():
					seat_by_cid[guest_cid] = String(jr["seat_uid"])

		for jc in joined_cids:
			var s_uid: String = String(seat_by_cid.get(jc, ""))
			var blk_u: String = String(sock_to_block.get(s_uid, s_uid.split(":")[0] if ":" in s_uid else ""))
			shared_activity.set_diner_state(aid, jc, {
				"state": "WALKING",
				"seat_uid": s_uid,
				"seat_block_uid": blk_u,
				"elapsed_s": 0.0,
				"eat_duration_s": 10.0,
				"fullness_boost": fb_boost,
				"warmth_boost": wb_boost,
				"is_drink": is_drink,
				"handheld_prop": prop_eat,
				"dish_title": dish_title,
				"table_uid": host_table_uid,
				"source": cmd_source,
			})
		return {
			"ok": true,
			"activity_id": aid,
			"participants": joined_cids,
			"seat_by_cid": seat_by_cid,
			"reserved_seats": seat_by_cid.size(),
			"servings_left": servings_left,
			"dish_title": dish_title,
		}
	)
	if not bool(tx_res.get("ok", false)):
		var fail_r: String = String(tx_res.get("reason", "meal_failed"))
		var fail_zh: String = "桌旁还没有面向餐桌的空椅子，放把椅子就能围坐啦"
		match fail_r:
			"no_servings_left":
				fail_zh = "这道料理已经分完啦"
			"no_residents_here":
				fail_zh = "附近暂时没有同住伙伴"
			"dish_not_found":
				fail_zh = "桌上的料理已经收起啦"
		return {"ok": false, "reason": fail_r, "reason_zh": fail_zh}

	var joined_list: Array = tx_res.get("participants", []) as Array
	var seat_map_out: Dictionary = tx_res.get("seat_by_cid", {}) as Dictionary
	for idx_d in range(chosen_actors.size()):
		var da2: ValleyResidentActor = chosen_actors[idx_d]
		if not joined_list.has(da2.char_id):
			continue
		var assigned_sock: String = String(seat_map_out.get(da2.char_id, ""))
		var seat_blk_uid: String = String(sock_to_block.get(assigned_sock, assigned_sock.split(":")[0] if ":" in assigned_sock else ""))
		if autonomy_director != null and not seat_blk_uid.is_empty():
			autonomy_director.execute_player_command(da2.char_id, {
				"verb": "sit",
				"target_uid": seat_blk_uid,
				"seat_uid": assigned_sock,
				"meta": {"seat_uid": assigned_sock},
				"duration_s": 11.2,
			}, "replace", cmd_source)
		da2.show_pixel_bubble("tea" if is_drink else "heart", "", 2.8)

	if cmd_source == "player":
		ToyboxSfx.play("cook_chime", game if game != null else self)
	if world_visuals != null and world_visuals.has_method("sync_all"):
		world_visuals.call("sync_all")
	var hud_out = game.get("pocket_hud") if game != null else null
	if hud_out != null and cmd_source == "player":
		if hud_out.has_method("show_toast"):
			hud_out.call("show_toast", ("招呼伙伴围坐享用%s" % dish_title) if joined_list.size() >= 2 else ("端上桌享用%s" % dish_title))
		if hud_out.has_method("sync_top_bar"):
			hud_out.call("sync_top_bar")
	return tx_res


func _find_live_actor(cid: String) -> ValleyResidentActor:
	if scene_loader == null:
		return null
	var low: String = cid.strip_edges().to_lower()
	for act in scene_loader.resident_actors:
		if is_instance_valid(act) and not act.is_queued_for_deletion() and act.char_id.to_lower() == low:
			return act
	return null


func _advance_shared_meals(step_s: float) -> void:
	if shared_activity == null or world_session == null or world_session.item_ledger == null or scene_loader == null:
		return
	if scene_loader.current_scene_path.begins_with("guest://"):
		return
	var ledger = world_session.item_ledger
	var cur_sc: String = scene_loader.current_scene_path
	var now_t: float = float(Time.get_ticks_msec()) / 1000.0
	var active_acts: Array[Dictionary] = shared_activity.list_active_activities(cur_sc)
	for act_copy in active_acts:
		var aid: String = String(act_copy.get("activity_id", ""))
		var akind: String = String(act_copy.get("kind", ""))
		if not (akind in ["shared_meal", "tea_time"]):
			continue
		var ds_map: Dictionary = shared_activity.get_diner_states(aid)
		if ds_map.is_empty():
			continue
		var dish_id: String = String(act_copy.get("dish_item_id", ""))
		var all_settled: bool = true
		var ate_cids: Array[String] = []
		var sample_title: String = "料理"
		var sample_table: String = String(act_copy.get("target_uid", ""))
		var sample_is_drink: bool = (akind == "tea_time")
		var sample_source: String = "player"

		for d_cid_v in ds_map.keys():
			var d_cid: String = String(d_cid_v)
			var dst_i: Dictionary = (ds_map[d_cid] as Dictionary).duplicate(true)
			var phase_s: String = String(dst_i.get("state", "DONE"))
			sample_title = String(dst_i.get("dish_title", sample_title))
			sample_is_drink = bool(dst_i.get("is_drink", sample_is_drink))
			sample_source = String(dst_i.get("source", sample_source))
			if phase_s == "DONE" or phase_s == "ABANDONED":
				if phase_s == "DONE":
					ate_cids.append(d_cid)
				continue

			all_settled = false
			var actor: ValleyResidentActor = _find_live_actor(d_cid)
			var elapsed: float = float(dst_i.get("elapsed_s", 0.0)) + step_s
			dst_i["elapsed_s"] = elapsed

			if phase_s == "WALKING":
				var preempted: bool = false
				if autonomy_director != null and autonomy_director.action_scheduler != null:
					var acmd: Dictionary = autonomy_director.action_scheduler.get_active_command(d_cid)
					if not acmd.is_empty() and String(acmd.get("verb", "")).to_lower() != "sit":
						preempted = true
				var seat_uid: String = String(dst_i.get("seat_uid", ""))
				var seat_blk: String = String(dst_i.get("seat_block_uid", ""))
				var arrived_seated: bool = false
				if actor != null and actor.is_seated_or_seating():
					if not seat_uid.is_empty() and actor.occupied_socket_uid == seat_uid:
						arrived_seated = true
					elif not seat_blk.is_empty() and actor.occupied_socket_uid.begins_with(seat_blk + ":"):
						arrived_seated = true
				if arrived_seated:
					# Stage 2: Actually seated at dining table -> take serving, apply needs, equip bowl/cup, show icon bubble!
					var dish_live: Dictionary = ledger.get_item(dish_id)
					var sr_tx: Dictionary = world_session.commit_gameplay_op(scene_loader, float(world_session.solar_hour), func() -> Dictionary:
						return shared_activity.take_serving(aid, d_cid, dish_live, cooking, ledger)
					)
					if bool(sr_tx.get("ok", false)):
						_apply_meal_satisfaction(d_cid, float(dst_i.get("fullness_boost", 0.34)), float(dst_i.get("warmth_boost", 0.24)), bool(dst_i.get("is_drink", false)))
						var h_prop: String = String(dst_i.get("handheld_prop", "croissant"))
						if actor.held_item_id.is_empty() and scene_loader.catalog != null:
							actor.equip_handheld_prop(scene_loader.catalog, h_prop)
							actor.set_meta("auto_activity_prop", true)
						actor.show_pixel_bubble("tea" if bool(dst_i.get("is_drink", false)) else "heart", "", 3.0)
						dst_i["state"] = "EATING"
						dst_i["elapsed_s"] = 0.0
						shared_activity.set_diner_state(aid, d_cid, dst_i)
					else:
						dst_i["state"] = "ABANDONED"
						shared_activity.set_diner_state(aid, d_cid, dst_i)
						shared_activity.leave_activity(aid, d_cid, now_t, "no_servings")
				elif actor == null or preempted or elapsed > 20.0:
					dst_i["state"] = "ABANDONED"
					shared_activity.set_diner_state(aid, d_cid, dst_i)
					shared_activity.leave_activity(aid, d_cid, now_t, "abandoned")
				else:
					shared_activity.set_diner_state(aid, d_cid, dst_i)
			elif phase_s == "EATING":
				var eat_dur: float = maxf(2.0, float(dst_i.get("eat_duration_s", 10.0)))
				var left_seat: bool = (actor == null) or (not actor.is_seated_or_seating())
				if elapsed >= eat_dur or left_seat:
					if actor != null and bool(actor.get_meta("auto_activity_prop", false)):
						actor.unequip_handheld_prop()
						actor.set_meta("auto_activity_prop", false)
					dst_i["state"] = "DONE"
					shared_activity.set_diner_state(aid, d_cid, dst_i)
					shared_activity.leave_activity(aid, d_cid, now_t, "finished_meal")
					ate_cids.append(d_cid)
				else:
					shared_activity.set_diner_state(aid, d_cid, dst_i)

		# Re-check whether all diners are now settled
		var final_ds: Dictionary = shared_activity.get_diner_states(aid)
		all_settled = true
		ate_cids.clear()
		for fc_v in final_ds.keys():
			var st_f: String = String((final_ds[fc_v] as Dictionary).get("state", "DONE"))
			if st_f == "DONE":
				ate_cids.append(String(fc_v))
			elif st_f != "ABANDONED":
				all_settled = false

		if all_settled:
			world_session.commit_gameplay_op(scene_loader, float(world_session.solar_hour), func() -> Dictionary:
				shared_activity.end_activity(aid, now_t)
				var rem_it: Dictionary = ledger.get_item(dish_id)
				if not rem_it.is_empty():
					var rem_st: Dictionary = rem_it.get("state", {}) if rem_it.get("state", null) is Dictionary else {}
					if int(rem_st.get("servings_left", rem_st.get("servings_remaining", 0))) <= 0:
						ledger.consume_item(dish_id, "")
						ledger.reconcile_live_scene(scene_loader)
				if not ate_cids.is_empty():
					var hud_ref = game.get("pocket_hud") if game != null else null
					var names_zh: PackedStringArray = []
					for jc in ate_cids:
						if hud_ref != null and hud_ref.has_method("_char_display_name"):
							names_zh.append(String(hud_ref.call("_char_display_name", jc)))
						else:
							names_zh.append(jc)
					var sum_s: String = ("与%s围坐桌旁共品了%s" % ["、".join(names_zh.slice(1)), sample_title]) if names_zh.size() >= 2 else ("在桌旁享用了%s" % sample_title)
					world_session.record_journal_fact({
						"kind": "shared_meal",
						"icon": "tea" if sample_is_drink else "heart",
						"char_id": ate_cids[0],
						"participants": ate_cids,
						"target_uid": sample_table,
						"item_title": sample_title,
						"scene_path": cur_sc,
						"source": sample_source if sample_source in ["player", "autonomous", "agent"] else "player",
						"outcome": "completed",
						"summary": sum_s,
					})
				return {"ok": true}
			)
			if not ate_cids.is_empty() and milestones != null and milestones.has_method("mark_completed"):
				milestones.call("mark_completed", "shared_meal")
			if game != null and game.get("pocket_hud") != null and game.get("pocket_hud").has_method("sync_top_bar"):
				game.get("pocket_hud").call("sync_top_bar")


# =============================================================================
# Stage 8 Pillar 1 · Morning Mailbox, Island Almanac & Postcard Return Loop
# =============================================================================
func _sample_authoritative_clock_snapshot() -> Dictionary:
	if world_session != null and world_session.world_clock != null:
		var utc_ref: int = int(world_session.world_clock.utc_high_water)
		if utc_ref <= 0:
			utc_ref = int(Time.get_unix_time_from_system())
		return world_session.world_clock.sample(utc_ref)
	return last_clock_snapshot


func get_tonight_forecast_summary() -> Dictionary:
	if weather_model == null or world_session == null:
		return {}
	var snap: Dictionary = _sample_authoritative_clock_snapshot()
	var day_key: int = int(snap.get("civil_day_key", 20000))
	var month: int = int(snap.get("month", WeatherModelScript.month_from_day_key(day_key)))
	var hemi: String = String(world_session.settings.get("hemisphere", "north"))
	var w_seed: int = int(world_session.world_seed)
	var today_plan: Dictionary = weather_model.get_day_plan(day_key, hemi, w_seed, month)
	var fc_arr: Array[Dictionary] = weather_model.get_forecast(day_key, hemi, w_seed, month, 1)
	var tomorrow_d: Dictionary = fc_arr[0] if not fc_arr.is_empty() else {}
	var phenom_id: String = String(today_plan.get("primary_phenomenon", "")).strip_edges().to_lower()
	var w_id: String = WeatherModelScript.WEATHER_SNOW if bool(today_plan.get("is_snow", false)) else (WeatherModelScript.WEATHER_RAIN if bool(today_plan.get("is_rain", false)) else String(today_plan.get("base_weather", "clear")))
	return {
		"season": String(today_plan.get("season", "spring")),
		"weather_id": w_id,
		"weather_label": String(WeatherModelScript.WEATHER_LABELS.get(w_id, "晴朗")),
		"tonight_phenomenon": phenom_id,
		"tonight_phenomenon_label": String(WeatherModelScript.PHENOMENON_LABELS.get(phenom_id, "")),
		"tonight_forecast_zh": MailboxServiceScript.build_phenomenon_forecast_zh(phenom_id, w_id),
		"tomorrow_weather_label": String(tomorrow_d.get("summary_label", tomorrow_d.get("weather_label", ""))),
		"tomorrow_rained": bool(tomorrow_d.get("will_rain", tomorrow_d.get("rained", false))),
		"tomorrow_phenomenon_label": String(tomorrow_d.get("phenomenon_label", "")),
	}


func ensure_morning_almanac(day_serial: int = -1, weather_info: Dictionary = {}, offline_summaries: Array = []) -> Dictionary:
	if mailbox == null or world_session == null:
		return {"ok": false, "reason": "mailbox_unavailable"}
	var cur_day: int = day_serial if day_serial > 0 else (int(world_session.world_clock.day_serial) if world_session.world_clock != null else 1)
	var fc: Dictionary = get_tonight_forecast_summary()
	var snap: Dictionary = _sample_authoritative_clock_snapshot()
	var m_i: int = int(snap.get("month", 6))
	var d_i: int = int(snap.get("day", cur_day))
	var date_lbl: String = "%d月%d日" % [m_i, d_i] if (m_i >= 1 and m_i <= 12 and d_i >= 1 and d_i <= 31) else ("第%d日" % cur_day)
	var island_nm: String = String(world_session.island_name).strip_edges()
	if island_nm.is_empty():
		island_nm = "MaiValley"

	# Gather 2-3 real yesterday highlights from journal_ledger (strictly cur_day > 1 so Day 1 never leaks today's facts!)
	var highlights: Array[String] = []
	var hud_ref = game.get("pocket_hud") if game != null else null
	if cur_day > 1 and world_session.journal_ledger != null:
		var all_j: Array[Dictionary] = world_session.journal_ledger.query_by_day_range(cur_day - 1, cur_day - 1, "", "", true)
		for i in range(all_j.size() - 1, -1, -1):
			var je: Dictionary = all_j[i]
			var jkind: String = String(je.get("kind", "")).to_lower()
			if jkind in ["day_summary", "daily_summary", "offline_summary", "offline_day"]:
				continue
			var jsum: String = String(je.get("summary", "")).strip_edges()
			if jsum.is_empty():
				continue
			var jcid: String = String(je.get("char_id", "")).strip_edges()
			var who_zh: String = String(hud_ref.call("_char_display_name", jcid)) if (hud_ref != null and hud_ref.has_method("_char_display_name") and not jcid.is_empty()) else jcid
			var line_s: String = ("%s · %s" % [who_zh, jsum]) if (not who_zh.is_empty() and not jsum.begins_with(who_zh)) else jsum
			if not highlights.has(line_s):
				highlights.append(line_s)
			if highlights.size() >= 3:
				break
	if highlights.size() < 3 and cur_day > 1:
		var src_off: Array = offline_summaries if not offline_summaries.is_empty() else (world_session.last_offline_catchup as Array)
		for idx_o in range(src_off.size() - 1, -1, -1):
			var ov: Variant = src_off[idx_o]
			if ov is Dictionary:
				var od: Dictionary = ov as Dictionary
				# P1-2: strictly only include yesterday's (cur_day - 1) summary, never today's!
				if int(od.get("day_serial", -1)) != cur_day - 1:
					continue
				var osum: String = String(od.get("summary_zh", od.get("summary", ""))).strip_edges()
				if not osum.is_empty() and not highlights.has(osum):
					highlights.append(osum)
			if highlights.size() >= 3:
				break

	# Pick today's featured daily-rotation shop item (furniture/seed)
	var feat_shop: Dictionary = {}
	if shop_catalog != null:
		var season_s: String = String(weather_info.get("season", fc.get("season", "spring")))
		var stock: Array[Dictionary] = shop_catalog.get_daily_stock(cur_day, season_s, int(world_session.world_seed))
		var rot_picks: Array[Dictionary] = []
		for sd in stock:
			var grp: String = String(sd.get("stock_group", ""))
			if grp == "daily_rotation" or String(sd.get("kind", "")) == "furniture":
				rot_picks.append(sd)
		var pick_src: Array[Dictionary] = rot_picks if not rot_picks.is_empty() else stock
		if not pick_src.is_empty():
			var chosen: Dictionary = pick_src[absi(cur_day * 17 + int(world_session.world_seed)) % pick_src.size()]
			var p_val: int = int(chosen.get("buy_price", chosen.get("price", 0)))
			feat_shop = {
				"definition_id": String(chosen.get("definition_id", "")),
				"title": String(chosen.get("title", "")),
				"kind": String(chosen.get("kind", "")),
				"block_id": String(chosen.get("block_id", "prop_book_stack")),
				"variant": String(chosen.get("variant", "default")),
				"price": p_val,
				"buy_price": p_val,
			}

	var res: Dictionary = mailbox.compose_morning_almanac({
		"day_serial": cur_day,
		"date_label": date_lbl,
		"island_name": island_nm,
		"season": String(weather_info.get("season", fc.get("season", "spring"))),
		"weather_id": String(weather_info.get("weather_id", fc.get("weather_id", "clear"))),
		"weather_label": String(weather_info.get("weather_label", fc.get("weather_label", "晴朗"))),
		"tonight_phenomenon": String(weather_info.get("phenomenon", fc.get("tonight_phenomenon", ""))),
		"tonight_forecast_zh": String(fc.get("tonight_forecast_zh", "")),
		"tomorrow_weather_label": String(fc.get("tomorrow_weather_label", "")),
		"tomorrow_rained": bool(fc.get("tomorrow_rained", false)),
		"tomorrow_phenomenon_label": String(fc.get("tomorrow_phenomenon_label", "")),
		"yesterday_highlights": highlights,
		"featured_shop": feat_shop,
	})
	if bool(res.get("ok", false)):
		mailbox_updated.emit()
		if world_visuals != null and world_visuals.has_method("sync_mailbox_flag"):
			world_visuals.call("sync_mailbox_flag")
	return res


func mark_mailbox_read_op(mail_id: String = "") -> Dictionary:
	if mailbox == null or world_session == null:
		return {"ok": false, "reason": "mailbox_unavailable"}
	if scene_loader != null and scene_loader.current_scene_path.begins_with("guest://"):
		return {"ok": false, "reason": "guest_read_only"}
	var res: Dictionary = world_session.commit_gameplay_op(scene_loader, float(world_session.solar_hour), func() -> Dictionary:
		if mail_id.strip_edges().is_empty():
			mailbox.mark_almanac_read()
		else:
			mailbox.mark_entry_read(mail_id)
		return {"ok": true, "unread": mailbox.get_unread_count()}
	)
	if bool(res.get("ok", false)):
		mailbox_updated.emit()
		if world_visuals != null and world_visuals.has_method("sync_mailbox_flag"):
			world_visuals.call("sync_mailbox_flag")
	return res


func claim_mailbox_attachment_op(mail_id: String, holder_id: String = "player") -> Dictionary:
	if mailbox == null or world_session == null or world_session.item_ledger == null:
		return {"ok": false, "reason": "mailbox_unavailable", "reason_zh": "信箱暂时无法使用"}
	if scene_loader != null and scene_loader.current_scene_path.begins_with("guest://"):
		return {"ok": false, "reason": "guest_read_only", "reason_zh": "串门时无法拆取本岛包裹"}
	var res: Dictionary = world_session.commit_gameplay_op(scene_loader, float(world_session.solar_hour), func() -> Dictionary:
		return mailbox.claim_attachment(mail_id, world_session.item_ledger, holder_id)
	)
	if bool(res.get("ok", false)):
		mailbox_updated.emit()
		if world_visuals != null and world_visuals.has_method("sync_mailbox_flag"):
			world_visuals.call("sync_mailbox_flag")
		if game != null and game.get("pocket_hud") != null and game.get("pocket_hud").has_method("sync_top_bar"):
			game.get("pocket_hud").call("sync_top_bar")
	return res


func deliver_offline_parcel_op(sender_id: String, icon_id: String, item_spec: Dictionary) -> Dictionary:
	if mailbox == null or world_session == null:
		return {"ok": false, "reason": "mailbox_unavailable"}
	if scene_loader != null and scene_loader.current_scene_path.begins_with("guest://"):
		return {"ok": false, "reason": "guest_read_only"}
	var cur_day: int = int(world_session.world_clock.day_serial) if world_session.world_clock != null else 1
	var hud_ref = game.get("pocket_hud") if game != null else null
	var sender_nm: String = String(hud_ref.call("_char_display_name", sender_id)) if (hud_ref != null and hud_ref.has_method("_char_display_name")) else sender_id
	var res: Dictionary = world_session.commit_gameplay_op(scene_loader, float(world_session.solar_hour), func() -> Dictionary:
		return mailbox.deliver_offline_parcel(sender_id, sender_nm, icon_id, item_spec, cur_day)
	)
	if bool(res.get("ok", false)):
		mailbox_updated.emit()
		if world_visuals != null and world_visuals.has_method("sync_mailbox_flag"):
			world_visuals.call("sync_mailbox_flag")
	return res


func deliver_agent_letter_op(sender_id: String, title_zh: String, body_text: String, attach_item_id: String = "") -> Dictionary:
	if mailbox == null or world_session == null:
		return {"ok": false, "reason": "mailbox_unavailable"}
	if scene_loader != null and scene_loader.current_scene_path.begins_with("guest://"):
		return {"ok": false, "reason": "guest_read_only"}
	var clean_cid := sender_id.strip_edges().to_lower()
	var clean_attach := attach_item_id.strip_edges()
	var cur_day: int = int(world_session.world_clock.day_serial) if world_session.world_clock != null else 1
	var hud_ref = game.get("pocket_hud") if game != null else null
	var sender_nm: String = String(hud_ref.call("_char_display_name", clean_cid)) if (hud_ref != null and hud_ref.has_method("_char_display_name")) else clean_cid
	var res: Dictionary = world_session.commit_gameplay_op(scene_loader, float(world_session.solar_hour), func() -> Dictionary:
		var attach_spec: Dictionary = {}
		var reserved_mid: String = mailbox.reserve_mail_id("letter", cur_day)
		if not clean_attach.is_empty():
			var ledger = world_session.item_ledger
			if ledger == null:
				return {"ok": false, "reason": "ledger_unavailable"}
			var it: Dictionary = ledger.get_item(clean_attach)
			if it.is_empty():
				return {"ok": false, "reason": "item_not_found"}
			# P0-1: enforce full gift-transfer policy (must own AND physically possess; no listed/loaned/in-escrow/surface-carrying items)
			var loc_cur: Dictionary = it.get("location", {}) as Dictionary if it.get("location", null) is Dictionary else {}
			if String(loc_cur.get("kind", "")) == "listed":
				return {"ok": false, "reason": "item_listed"}
			if String(loc_cur.get("kind", "")) == "storage" and String(loc_cur.get("owner_id", "")) == MailboxServiceScript.MAILBOX_ESCROW_OWNER:
				return {"ok": false, "reason": "already_in_mailbox"}
			var loan_d: Dictionary = it.get("loan", {}) as Dictionary if it.get("loan", null) is Dictionary else {}
			if not loan_d.is_empty() and not String(loan_d.get("borrower_id", "")).strip_edges().is_empty():
				return {"ok": false, "reason": "cannot_give_loaned_item"}
			var owner_s: String = String(it.get("owner_id", "")).strip_edges().to_lower()
			var holder_s: String = String(ledger.get_root_holder_id(clean_attach)).strip_edges().to_lower()
			if owner_s.is_empty():
				return {"ok": false, "reason": "unowned_item"}
			if owner_s != clean_cid:
				return {"ok": false, "reason": "not_owner"}
			if holder_s != clean_cid:
				return {"ok": false, "reason": "not_possessed"}
			if not ledger.get_surface_carried_items(clean_attach).is_empty():
				return {"ok": false, "reason": "surface_not_empty"}
			if not ledger.get_container_children(clean_attach).is_empty():
				return {"ok": false, "reason": "container_not_empty"}
			# Move into exclusive mailbox escrow bound to this exact mail_id
			var mv_r: Dictionary = ledger.move_item_location(
				clean_attach,
				{"kind": "storage", "owner_id": MailboxServiceScript.MAILBOX_ESCROW_OWNER, "mail_id": reserved_mid},
				clean_cid
			)
			if not bool(mv_r.get("ok", false)):
				return mv_r
			attach_spec = {
				"existing_item_id": clean_attach,
				"definition_id": String(it.get("definition_id", "")),
				"title": String(it.get("title", "随信礼物")),
				"kind": String(it.get("kind", "item")),
				"block_id": String(it.get("block_id", "prop_book_stack")),
				"variant": String(it.get("variant", "default")),
				"handheld_prop": String(it.get("handheld_prop", "")),
				"state": (it.get("state", {}) as Dictionary).duplicate(true) if it.get("state", null) is Dictionary else {},
			}
		var d_res: Dictionary = mailbox.deliver_agent_letter(clean_cid, sender_nm, title_zh, body_text, attach_spec, cur_day, reserved_mid)
		if not bool(d_res.get("ok", false)):
			return d_res
		if events != null and events.has_method("push_event"):
			var entry_d: Dictionary = d_res.get("entry", {}) as Dictionary
			events.push_event(clean_cid, "mail.delivered", {
				"mail_id": String(entry_d.get("mail_id", "")),
				"kind": "letter",
				"title_zh": String(entry_d.get("title_zh", "")),
				"has_attachment": not attach_spec.is_empty(),
			})
		return d_res
	)
	if bool(res.get("ok", false)):
		mailbox_updated.emit()
		if world_visuals != null and world_visuals.has_method("sync_mailbox_flag"):
			world_visuals.call("sync_mailbox_flag")
	return res


func record_guest_visit_return_postcard(guest_meta: Dictionary) -> Dictionary:
	if mailbox == null or world_session == null or guest_meta.is_empty():
		return {"ok": false, "reason": "no_guest_meta"}
	if scene_loader != null and scene_loader.current_scene_path.begins_with("guest://"):
		return {"ok": false, "reason": "still_in_guest"}
	var meta_copy: Dictionary = guest_meta.duplicate(true)
	if String(meta_copy.get("visit_id", "")).strip_edges().is_empty():
		meta_copy["visit_id"] = "visit_%d_%s" % [int(Time.get_unix_time_from_system()), String(meta_copy.get("author_id", "guest")).strip_edges()]
	if String(meta_copy.get("weather_label", "")).strip_edges().is_empty():
		var wid_m: String = String(meta_copy.get("weather_id", last_weather_sample.get("weather_id", ""))).strip_edges()
		if not wid_m.is_empty():
			meta_copy["weather_label"] = String(WeatherModelScript.WEATHER_LABELS.get(wid_m, ""))
	var cur_day: int = int(world_session.world_clock.day_serial) if world_session.world_clock != null else 1
	var host_title: String = String(meta_copy.get("home_title", meta_copy.get("island_name", "朋友的小岛"))).strip_edges()
	if host_title.is_empty():
		host_title = "朋友的小岛"
	var souvenir: Dictionary = {
		"definition_id": "tea_leaves_starter",
		"title": "%s茶礼" % host_title.left(5),
		"kind": "tea",
		"block_id": "prop_teapot_cups",
		"variant": "default",
		"handheld_prop": "tea_cup",
		"state": {"species_id": "tea", "servings_left": 2, "temp_c": 62.0, "temp_label": "温热"},
	}
	var res: Dictionary = world_session.commit_gameplay_op(scene_loader, float(world_session.solar_hour), func() -> Dictionary:
		var pc_r: Dictionary = mailbox.deliver_visit_postcard(meta_copy, cur_day, souvenir)
		if bool(pc_r.get("ok", false)) and bool(pc_r.get("created", true)) and world_session.journal_ledger != null:
			var lead_cid: String = household.follow_resident_id if (household != null and not String(household.follow_resident_id).is_empty()) else "clover"
			world_session.record_journal_fact({
				"kind": "visit",
				"icon": "map",
				"char_id": lead_cid,
				"participants": [lead_cid],
				"scene_path": scene_loader.current_scene_path if scene_loader != null else ValleyWorldTopology.FORMAL_STARTER_OUTDOOR_PATH,
				"source": "guest_sim",
				"outcome": "completed",
				"summary": "从「%s」串门归来，信箱收到了纪念明信片" % host_title,
			})
			if island_projects != null and island_projects.is_bulletin_unlocked():
				island_projects.add_bulletin_note("visitor", host_title, "串门归来留念：拜访了「%s」" % host_title, "guest_sim", cur_day)
		return pc_r
	)
	if bool(res.get("ok", false)):
		mailbox_updated.emit()
		if world_visuals != null and world_visuals.has_method("sync_mailbox_flag"):
			world_visuals.call("sync_mailbox_flag")
	else:
		var vid_q: String = String(meta_copy.get("visit_id", ""))
		var dup_q: bool = false
		for pm in _pending_guest_return_postcards:
			if String(pm.get("visit_id", "")) == vid_q:
				dup_q = true
				break
		if not dup_q:
			_pending_guest_return_postcards.append(meta_copy)
	return res


func flush_pending_guest_return_postcards() -> void:
	if _pending_guest_return_postcards.is_empty():
		return
	if scene_loader != null and scene_loader.current_scene_path.begins_with("guest://"):
		return
	var batch: Array[Dictionary] = _pending_guest_return_postcards.duplicate(true)
	_pending_guest_return_postcards.clear()
	for meta in batch:
		record_guest_visit_return_postcard(meta)


# =============================================================================
# Stage 8 Pillar 2 · Affordance-Driven Resident Wishes & Auto-Fulfillment Loop
# =============================================================================
func note_thwarted_affordance(char_id: String, kind: String, scene_path: String = "", context: Dictionary = {}) -> Dictionary:
	if wishes == null or world_session == null:
		return {"ok": false, "reason": "wishes_unavailable"}
	if scene_loader != null and scene_loader.current_scene_path.begins_with("guest://"):
		return {"ok": false, "reason": "guest_read_only"}
	var cur_d: int = int(world_session.world_clock.day_serial) if world_session.world_clock != null else 1
	var sp: String = scene_path if not scene_path.is_empty() else (scene_loader.current_scene_path if scene_loader != null else "")
	var res: Dictionary = wishes.note_wish(char_id, kind, cur_d, sp, context)
	if bool(res.get("ok", false)) and bool(res.get("created", false)):
		wishes_updated.emit()
	return res


func _scene_has_lit_lamp_record() -> Dictionary:
	if scene_loader == null:
		return {}
	for rec in scene_loader.spawned_records:
		if not (rec is Dictionary):
			continue
		var d: Dictionary = rec.get("data", {}) if rec.get("data", null) is Dictionary else {}
		var bid: String = String(d.get("id", "")).to_lower()
		if ("lamp" in bid) or ("lantern" in bid) or ("sconce" in bid) or ("chandelier" in bid) or ("candle" in bid):
			var caps: Dictionary = rec.get("capabilities", {}) if rec.get("capabilities", null) is Dictionary else {}
			var st: Dictionary = caps.get("state", {}) if caps.get("state", null) is Dictionary else {}
			if st.has("lit") and not bool(st.get("lit", true)):
				continue
			if st.has("on") and not bool(st.get("on", true)):
				continue
			return rec
	return {}


func _scene_has_hearth_record() -> Dictionary:
	if scene_loader == null:
		return {}
	for rec in scene_loader.spawned_records:
		if not (rec is Dictionary):
			continue
		var d: Dictionary = rec.get("data", {}) if rec.get("data", null) is Dictionary else {}
		var bid: String = String(d.get("id", "")).to_lower()
		if ("campfire" in bid) or ("fireplace" in bid) or ("stove" in bid) or ("hearth" in bid):
			return rec
	return {}


func _scene_find_hot_tabletop_dish_id() -> String:
	if scene_loader == null or world_session == null or world_session.item_ledger == null:
		return ""
	for it in world_session.item_ledger.get_surface_items_in_scene(scene_loader.current_scene_path):
		var ik: String = String(it.get("kind", "")).to_lower()
		var st: Dictionary = it.get("state", {}) if it.get("state", null) is Dictionary else {}
		if (ik in ["food", "dish", "tea", "drink"]) and int(st.get("servings_left", st.get("servings_remaining", 0))) > 0 and float(st.get("temp_c", 22.0)) >= 40.0:
			return String(it.get("item_id", ""))
	return ""


func _scene_find_free_seat_uid() -> String:
	if scene_loader == null or not scene_loader.has_method("find_nearest_seat_anchor"):
		return ""
	var seat_d: Dictionary = scene_loader.find_nearest_seat_anchor(Vector3.ZERO, INF, true)
	if bool(seat_d.get("found", false)):
		return String(seat_d.get("socket_uid", ""))
	return ""


func _can_autonomy_react_for_wish(act: ValleyResidentActor) -> bool:
	if act == null or not is_instance_valid(act) or autonomy_director == null:
		return false
	var cid: String = act.char_id.to_lower()
	if world_session != null and world_session.activities.has(cid):
		return false
	if autonomy_director.action_scheduler != null and int(autonomy_director.action_scheduler.get_active_priority(cid)) > 10:
		return false
	return true


func _complete_resident_wish(act: ValleyResidentActor, kind: String, detail: Dictionary = {}) -> Dictionary:
	if wishes == null or world_session == null or act == null or not is_instance_valid(act):
		return {"ok": false, "reason": "unavailable"}
	var cid: String = act.char_id.to_lower()
	var cur_d: int = int(world_session.world_clock.day_serial) if world_session.world_clock != null else 1
	var sc_path: String = scene_loader.current_scene_path if scene_loader != null else ""
	var ful: Dictionary = world_session.commit_gameplay_op(scene_loader, float(world_session.solar_hour), func() -> Dictionary:
		var fr: Dictionary = wishes.fulfill_wish(cid, kind, cur_d, detail)
		if bool(fr.get("ok", false)) and world_session.journal_ledger != null:
			world_session.record_journal_fact({
				"kind": "wish_fulfilled",
				"icon": String(fr.get("icon_id", "sparkle")),
				"char_id": cid,
				"participants": [cid],
				"scene_path": sc_path,
				"source": "autonomous",
				"outcome": "completed",
				"summary": String(fr.get("journal_summary", "完成了心里的小念头")),
			})
		return fr
	)
	if not bool(ful.get("ok", false)):
		return ful

	# Visible joyful reaction (strictly icon-only, zero fabricated prose!)
	var react_icon: String = "sparkle" if (kind in ["fishing_rod", "stargaze", "show_catch"]) else "heart"
	if act.state == ValleyResidentActor.State.STANDING:
		act.trigger_greet_hop()
	act.show_pixel_bubble(react_icon, "", 3.6)

	# Resident immediately enjoys the newly fulfilled object/dish when not busy with player/agent commands
	if _can_autonomy_react_for_wish(act):
		match kind:
			"hot_meal":
				var dish_id: String = String(detail.get("dish_item_id", ""))
				if not dish_id.is_empty():
					var solo_d: Array[String] = [act.char_id]
					host_tabletop_shared_meal(dish_id, "", solo_d, "autonomy")
			"cozy_seat":
				var seat_u: String = String(detail.get("seat_uid", ""))
				if not seat_u.is_empty():
					autonomy_director.execute_player_command(act.char_id, {"verb": "sit", "target_uid": seat_u}, "replace", "autonomy")
			"warm_lamp", "warm_hearth":
				var obj_u: String = String(detail.get("target_uid", ""))
				if not obj_u.is_empty():
					autonomy_director.execute_player_command(act.char_id, {"verb": "approach", "target_uid": obj_u}, "replace", "autonomy")

	# Non-guaranteed (~33%) small physical gift offer — strictly avoids vending-machine feel!
	if bool(ful.get("should_consider_gift", false)) and world_session.item_ledger != null and not has_pending_gift_from(act.char_id):
		for bi in world_session.item_ledger.get_backpack_items_for(act.char_id):
			var bk: String = String(bi.get("kind", "")).to_lower()
			var bst: Dictionary = bi.get("state", {}) if bi.get("state", null) is Dictionary else {}
			if (bk in ["fruit", "flower", "herb"]) and not bool(bst.get("protected", false)):
				create_resident_gift_offer(act.char_id, "player", String(bi.get("item_id", "")), "")
				break

	wishes_updated.emit()
	return ful


func evaluate_resident_wishes(_force_now: bool = false) -> Array[Dictionary]:
	var fulfilled_list: Array[Dictionary] = []
	if wishes == null or scene_loader == null or world_session == null:
		return fulfilled_list
	if scene_loader.current_scene_path.begins_with("guest://"):
		return fulfilled_list
	var lamp_rec: Dictionary = _scene_has_lit_lamp_record() if scene_loader.is_indoor_scene else {}
	var hearth_rec: Dictionary = _scene_has_hearth_record()
	var hot_dish_id: String = _scene_find_hot_tabletop_dish_id()
	var free_seat_uid: String = _scene_find_free_seat_uid()
	var live_phenom: String = current_phenomenon if (lighting_preview == null or not lighting_preview.should_suppress_phenomena()) else ""

	for act in scene_loader.resident_actors:
		if not is_instance_valid(act):
			continue
		var cid: String = act.char_id.to_lower()
		var active_ws: Array[Dictionary] = wishes.get_active_wishes(cid)
		for w in active_ws:
			var wk: String = String(w.get("kind", ""))
			var met: bool = false
			var detail: Dictionary = {}
			match wk:
				"warm_lamp":
					if scene_loader.is_indoor_scene and not lamp_rec.is_empty():
						met = true
						detail["target_uid"] = String(lamp_rec.get("uid", ""))
				"hot_meal":
					if not hot_dish_id.is_empty():
						met = true
						detail["dish_item_id"] = hot_dish_id
				"warm_hearth":
					if not hearth_rec.is_empty():
						met = true
						detail["target_uid"] = String(hearth_rec.get("uid", ""))
				"cozy_seat":
					if not free_seat_uid.is_empty():
						met = true
						detail["seat_uid"] = free_seat_uid
				"fishing_rod":
					if has_accessible_tool(act.char_id, "fishing_rod"):
						met = true
				"stargaze":
					if not scene_loader.is_indoor_scene and not live_phenom.is_empty():
						met = true
						detail["phenomenon"] = live_phenom
			if met:
				var fres: Dictionary = _complete_resident_wish(act, wk, detail)
				if bool(fres.get("ok", false)):
					fulfilled_list.append(fres)
					break # fulfill at most 1 wish per resident per tick so reactions read cleanly
	return fulfilled_list


func _tick_wish_bubble_cues() -> void:
	if wishes == null or scene_loader == null or world_session == null:
		return
	if scene_loader.current_scene_path.begins_with("guest://"):
		return
	if autonomy_director != null and not autonomy_director.enabled:
		return
	var now_ms: int = Time.get_ticks_msec()
	for act in scene_loader.resident_actors:
		if not is_instance_valid(act):
			continue
		var cid: String = act.char_id.to_lower()
		# Never interrupt reading or existing speech/action bubbles
		if world_session.activities.has(cid):
			continue
		if not act.active_bubble_info.is_empty():
			continue
		if now_ms < int(_wish_bubble_cd_ms.get(cid, 0)):
			continue
		var pw: Dictionary = wishes.get_primary_wish(cid)
		if pw.is_empty():
			continue
		var ic_id: String = String(pw.get("icon_id", "sparkle"))
		act.show_pixel_bubble("wish:" + ic_id, "", 4.8)
		_wish_bubble_cd_ms[cid] = now_ms + 24000


# =============================================================================
# Stage 8 Pillar 3 · 「家园事务册」 Multi-Installment Co-Build Island Projects
# =============================================================================
func contribute_to_island_project_op(
	project_id: String,
	contributor_id: String = "player",
	coins_amount: int = 0,
	item_id: String = "",
	note_text: String = ""
) -> Dictionary:
	if island_projects == null or world_session == null:
		return {"ok": false, "reason": "projects_unavailable", "reason_zh": "家园事务册暂不可用"}
	if scene_loader != null and scene_loader.current_scene_path.begins_with("guest://"):
		return {"ok": false, "reason": "guest_read_only", "reason_zh": "做客参观中无法投入本岛项目"}
	var clean_pid := project_id.strip_edges().to_lower()
	var clean_cid := contributor_id.strip_edges().to_lower()
	if clean_cid.is_empty():
		clean_cid = "player"
	var cur_d: int = int(world_session.world_clock.day_serial) if world_session.world_clock != null else 1
	var hud_ref = game.get("pocket_hud") if game != null else null
	var who_zh: String = "谷主" if clean_cid == "player" else (String(hud_ref.call("_char_display_name", clean_cid)) if (hud_ref != null and hud_ref.has_method("_char_display_name")) else clean_cid)

	var res: Dictionary = world_session.commit_gameplay_op(scene_loader, float(world_session.solar_hour), func() -> Dictionary:
		var clean_note := note_text.strip_edges()
		if not clean_note.is_empty() and clean_pid == "seaside_bulletin_board" and coins_amount <= 0 and item_id.strip_edges().is_empty():
			if not island_projects.is_bulletin_unlocked():
				return {"ok": false, "reason": "bulletin_not_built", "reason_zh": "海边布告栏尚未落成"}
			var n_src: String = "player" if clean_cid == "player" else "agent"
			return island_projects.add_bulletin_note(clean_cid, who_zh, clean_note, n_src, cur_d)

		var out_d: Dictionary = {"ok": false, "reason": "nothing_contributed", "reason_zh": "请先选择要投入的风铃币或岛产"}
		var did_any: bool = false
		var just_completed: bool = false
		var coins_done: int = 0
		var item_done_title: String = ""

		if coins_amount > 0:
			var cr: Dictionary = island_projects.contribute_coins(clean_pid, clean_cid, coins_amount, economy, cur_d)
			if not bool(cr.get("ok", false)):
				return cr
			did_any = true
			coins_done = int(cr.get("coins_contributed", 0))
			just_completed = just_completed or bool(cr.get("just_completed", false))
			out_d = cr

		if not item_id.strip_edges().is_empty():
			var ir: Dictionary = island_projects.contribute_produce_item(clean_pid, clean_cid, item_id, world_session.item_ledger, cur_d)
			if not bool(ir.get("ok", false)):
				return ir
			did_any = true
			item_done_title = String(ir.get("item_title", "岛产"))
			just_completed = just_completed or bool(ir.get("just_completed", false))
			out_d = ir

		if not did_any:
			return out_d

		var pv: Dictionary = island_projects.get_project_view(clean_pid)
		var p_title: String = String(pv.get("title_zh", clean_pid))
		if world_session.journal_ledger != null:
			if just_completed:
				world_session.record_journal_fact({
					"kind": "project_completed",
					"icon": String(pv.get("icon", "sparkle")),
					"char_id": clean_cid if clean_cid != "player" else (household.follow_resident_id if (household != null and not String(household.follow_resident_id).is_empty()) else "clover"),
					"participants": [clean_cid] if clean_cid != "player" else ["player"],
					"scene_path": scene_loader.current_scene_path if scene_loader != null else ValleyWorldTopology.FORMAL_STARTER_OUTDOOR_PATH,
					"source": "player" if clean_cid == "player" else "agent",
					"outcome": "completed",
					"summary": String(pv.get("completed_journal_zh", "「%s」在岛上落成了" % p_title)),
				})
			elif clean_cid != "player":
				var c_part := ("投入了 %d 枚风铃币" % coins_done) if coins_done > 0 else ("交来了%s" % item_done_title)
				world_session.record_journal_fact({
					"kind": "project_contribution",
					"icon": "coin" if coins_done > 0 else "package",
					"char_id": clean_cid,
					"participants": [clean_cid],
					"scene_path": scene_loader.current_scene_path if scene_loader != null else ValleyWorldTopology.FORMAL_STARTER_OUTDOOR_PATH,
					"source": "agent",
					"outcome": "completed",
					"summary": "为「%s」%s" % [p_title, c_part],
				})

		if just_completed and events != null and events.has_method("push_event"):
			events.push_event(clean_cid, "island.project_completed", {
				"project_id": clean_pid,
				"title_zh": p_title,
			})

		out_d["coins_contributed"] = coins_done
		out_d["item_title"] = item_done_title
		out_d["just_completed"] = just_completed
		out_d["project"] = pv
		return out_d
	)

	if bool(res.get("ok", false)):
		island_projects_updated.emit()
		if bool(res.get("just_completed", false)):
			sync_completed_island_projects_to_world()
			_play_project_completion_ceremony(clean_pid)
		if hud_ref != null and hud_ref.has_method("sync_top_bar"):
			hud_ref.call("sync_top_bar")
	return res


func _play_project_completion_ceremony(project_id: String) -> void:
	var pv: Dictionary = island_projects.get_project_view(project_id) if island_projects != null else {}
	if pv.is_empty():
		return
	var a_arr: Array = pv.get("anchor_pos", [0.0, 0.0, 0.0]) as Array
	var anchor := Vector3(float(a_arr[0]), float(a_arr[1]), float(a_arr[2])) if a_arr.size() >= 3 else Vector3.ZERO
	if world_visuals != null and scene_loader != null and not scene_loader.is_indoor_scene:
		world_visuals.spawn_cottage_inauguration_fx(anchor)
	ToyboxSfx.play("inauguration_chord", game if game != null else self, 0.0, -1.0)
	_trigger_nearby_bystander_celebration("sparkle", "")
	if game != null and game.get("pocket_hud") != null and game.get("pocket_hud").has_method("show_toast"):
		game.get("pocket_hud").call("show_toast", "「%s」已在小岛落成！" % String(pv.get("title_zh", "新设施")))


func sync_completed_island_projects_to_world() -> void:
	if island_projects == null or scene_loader == null:
		return
	var cur_sc: String = scene_loader.current_scene_path
	if cur_sc.begins_with("guest://"):
		return
	# 1. Wooden Pier rare-fish bonus + 3D pier visuals
	if fishing != null:
		fishing.island_pier_bonus = island_projects.get_fishing_rare_bonus()
	if world_visuals != null and world_visuals.has_method("sync_island_projects"):
		world_visuals.call("sync_island_projects")

	# 2. Cottage 2F Loft topology unlock (both outdoor and indoor)
	if island_projects.is_cottage_2f_unlocked() and game != null and game.get("world_topology") != null:
		var topo = game.get("world_topology")
		if topo.has_method("unlock_starter_cottage_2f"):
			topo.call("unlock_starter_cottage_2f")
		if cur_sc == ValleyWorldTopology.FORMAL_STARTER_COTTAGE_PATH and scene_loader.is_indoor_scene and not scene_loader.room_spec.has("stairs"):
			var tmp_sc: Dictionary = {"room_spec": scene_loader.room_spec.duplicate(true)}
			topo.call("configure_floor", cur_sc, tmp_sc)
			if (tmp_sc.get("room_spec", {}) as Dictionary).has("stairs"):
				scene_loader.update_room_spec(tmp_sc["room_spec"] as Dictionary)

	if scene_loader.is_indoor_scene:
		return

	# 3. Outdoor physical structures on starter island
	var tg = game.get("terrain_grid") if game != null else null
	if island_projects.is_greenhouse_unlocked():
		if scene_loader.find_record_by_uid("island_greenhouse_base_01").is_empty():
			var gh_pos := Vector3(-10.40, 0.0, -3.10)
			if tg != null and bool(tg.get("is_active")) and not IslandLayoutsScript.is_flat_dry_level1(Vector2(gh_pos.x, gh_pos.z), tg):
				for alt_v in [Vector2(10.60, -0.40), Vector2(-11.20, -1.60), Vector2(3.10, -5.65)]:
					if IslandLayoutsScript.is_flat_dry_level1(alt_v, tg):
						gh_pos = Vector3(alt_v.x, 0.0, alt_v.y)
						break
			scene_loader.spawn_block_from_entry({
				"id": "greenhouse_base_3m",
				"inst_uid": "island_greenhouse_base_01",
				"pos": [gh_pos.x, 0.0, gh_pos.z],
				"rot_y": 0.0,
				"variant": "cream",
			}, true)
			scene_loader.spawn_block_from_entry({
				"id": "greenhouse_roof_3m",
				"inst_uid": "island_greenhouse_roof_01",
				"pos": [gh_pos.x, 0.0, gh_pos.z],
				"rot_y": 0.0,
			}, true)
			scene_loader.spawn_block_from_entry({
				"id": "in_potting_bench",
				"inst_uid": "island_greenhouse_bench_01",
				"pos": [gh_pos.x, 0.0, gh_pos.z - 0.55],
				"rot_y": 0.0,
			}, true)
			scene_loader.spawn_block_from_entry({
				"id": "prop_potted_herb",
				"inst_uid": "island_greenhouse_herb_01",
				"pos": [gh_pos.x - 1.65, 0.0, gh_pos.z + 1.93],
				"rot_y": 0.0,
				"variant": "cream_pot",
			}, true)
			scene_loader.spawn_block_from_entry({
				"id": "prop_low_lantern_wood",
				"inst_uid": "island_greenhouse_lantern_01",
				"pos": [gh_pos.x + 1.65, 0.0, gh_pos.z + 1.90],
				"rot_y": 0.0,
			}, true)
		if garden != null and garden.get_plot("island_greenhouse_bench_01").is_empty():
			garden.register_plot({
				"plot_uid": "island_greenhouse_bench_01",
				"scene_path": cur_sc,
				"kind": "planter",
				"max_slots": 4,
				"outdoor": false,
				"covered": true,
			})

	if island_projects.is_bulletin_unlocked():
		if scene_loader.find_record_by_uid("island_bulletin_bench_01").is_empty():
			scene_loader.spawn_block_from_entry({
				"id": "prop_garden_bench",
				"inst_uid": "island_bulletin_bench_01",
				"pos": [3.15, 0.0, 6.55],
				"rot_y": -6.0,
				"variant": "sage_bench",
			}, true)

	if island_projects.is_cottage_2f_unlocked():
		var upgraded_bldg: Dictionary = {}
		for b_spec in scene_loader.outdoor_buildings:
			if String(b_spec.get("id", "")) == ValleyWorldTopology.FORMAL_STARTER_COTTAGE_KEY:
				if int(b_spec.get("floors", 1)) < 2:
					b_spec["floors"] = 2
					b_spec["jetty_2f"] = true
					upgraded_bldg = b_spec
				break
		if not upgraded_bldg.is_empty():
			scene_loader._rebuild_all_outdoor_buildings()
			scene_loader.emit_signal("structure_changed")
			var bp: Array = upgraded_bldg.get("pos", [-2.2, 0.0, -2.6]) as Array
			var bx: float = float(bp[0]) if bp.size() >= 3 else -2.2
			var by: float = float(bp[1]) if bp.size() >= 3 else 0.0
			var bz: float = float(bp[2]) if bp.size() >= 3 else -2.6
			var floor_h: float = float(upgraded_bldg.get("floor_height_m", 3.55))
			var depth_z: float = float(upgraded_bldg.get("depth_m", 3.4))
			var front_z_2f: float = bz + (depth_z + 0.28) * 0.5 + 0.02
			var win_y_2f: float = snappedf(by + 2.38 + floor_h, 0.01)
			# Raise cottage chimney cleanly for 2F roof
			var ch_rec: Dictionary = scene_loader.find_record_by_uid("starter_chimney_01")
			if not ch_rec.is_empty():
				var ch_d: Dictionary = (ch_rec.get("data", {}) as Dictionary).duplicate(true)
				var ch_p: Array = ch_d.get("pos", [bx - 1.45, by + 5.12, bz - 0.45]) as Array
				if ch_p.size() >= 3 and float(ch_p[1]) < by + 7.5:
					ch_d["pos"] = [float(ch_p[0]), snappedf(float(ch_p[1]) + floor_h, 0.01), float(ch_p[2])]
					var old_ch: Node3D = ch_rec.get("node", null) as Node3D
					if old_ch != null and is_instance_valid(old_ch):
						scene_loader.remove_block_node_bundle(old_ch, false, true)
						scene_loader.spawn_block_from_entry(ch_d, true)
			# Add matching 2F blue-shutter flowerbox windows on jettied upper facade
			for w_pair in [
				{"uid": "starter_win_2f_left_01", "dx": -1.58},
				{"uid": "starter_win_2f_right_01", "dx": 1.58},
			]:
				if scene_loader.find_record_by_uid(String(w_pair["uid"])).is_empty():
					scene_loader.spawn_block_from_entry({
						"id": "window_shutters_flowerbox",
						"inst_uid": String(w_pair["uid"]),
						"pos": [snappedf(bx + float(w_pair["dx"]), 0.01), win_y_2f, snappedf(front_z_2f, 0.01)],
						"rot_y": 0.0,
						"variant": "blue_shutter",
						"attached_bldg": ValleyWorldTopology.FORMAL_STARTER_COTTAGE_KEY,
						"attached_face": "front",
					}, true)
