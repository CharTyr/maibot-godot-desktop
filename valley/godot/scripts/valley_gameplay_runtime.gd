extends Node
class_name ValleyGameplayRuntime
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

signal clock_ticked(snapshot: Dictionary)
signal weather_updated(sample: Dictionary)
signal fishing_event_emitted(ev: Dictionary)
signal cooking_completed(dish_result: Dictionary)
signal private_chat_changed(char_id: String, message: Dictionary, unread_count: int)
signal pending_gift_changed(offers: Array)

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
var current_phenomenon: String = ""
var current_phenomenon_label: String = ""
var pending_resident_gifts: Array[Dictionary] = []

var _clock_accum: float = 0.0
var _needs_accum: float = 0.0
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
		var cx: float = roundf(sz.x * 0.52)
		var base_r: float = minf(sz.x * 0.42, sz.y * 0.62)
		var cy: float = roundf(sz.y * 0.48)
		var step_px: float = 3.0 if sz.x >= 760.0 else 2.0
		var segs: int = 38
		var band_gap: float = step_px + 1.0
		for bi in range(RAINBOW_BANDS.size()):
			var col: Color = RAINBOW_BANDS[bi]
			col.a = 0.34
			var r: float = base_r - float(bi) * band_gap
			for si in range(segs):
				var t0: float = lerpf(PI * 1.12, PI * 1.88, float(si) / float(segs))
				var px: float = roundf((cx + cos(t0) * r) / step_px) * step_px
				var py: float = roundf((cy + sin(t0) * r * 0.54) / step_px) * step_px
				if py >= 6.0 and py <= sz.y * 0.46:
					draw_rect(Rect2(px, py, step_px * 2.0, step_px), col, true)

	func _draw_meteors(sz: Vector2) -> void:
		var px_sz: float = 3.0 if sz.x >= 760.0 else 2.0
		for m in _meteors:
			var t: float = clampf(float(m["age"]) / maxf(0.01, float(m["life"])), 0.0, 1.0)
			var alpha: float = sin(t * PI)
			var hx: float = roundf(float(m["nx"]) * sz.x / px_sz) * px_sz
			var hy: float = roundf(float(m["ny"]) * sz.y / px_sz) * px_sz
			var core: Color = METEOR_CORE
			core.a = 0.92 * alpha
			draw_rect(Rect2(hx, hy, px_sz, px_sz), core, true)
			for k in range(1, 7):
				var tail_c: Color = METEOR_TAIL
				tail_c.a = (1.0 - float(k) / 7.0) * 0.68 * alpha
				var tx: float = roundf((hx - float(m["vx"]) * float(k) * 14.0) / px_sz) * px_sz
				var ty: float = roundf((hy - float(m["vy"]) * float(k) * 14.0) / px_sz) * px_sz
				draw_rect(Rect2(tx, ty, px_sz, px_sz), tail_c, true)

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
	resident_needs = ResidentNeedsScript.new()
	events = ResidentEventsScript.new()
	private_chat = PrivateChatStoreScript.new()
	_private_chat_adapter = PrivateChatModuleAdapter.new(private_chat)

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

	# 4. Resident needs lightweight tick (1Hz)
	_needs_accum += dt
	if _needs_accum >= 1.0:
		var step_s: float = _needs_accum
		_needs_accum = 0.0
		_tick_resident_needs(step_s)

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
	var kind: String = String(ev.get("event", ""))
	if (kind == "landed" or kind == "caught") and world_session != null:
		var actor_id: String = String(ev.get("actor_id", ""))
		var catch_d: Dictionary = ev.get("catch", ev) as Dictionary if ev.get("catch", null) is Dictionary else ev
		var spec: Dictionary = catch_d.get("specimen", {}) as Dictionary
		var enc_d: Dictionary = catch_d.get("encyclopedia", {}) as Dictionary
		var fish_name: String = String(spec.get("name_zh", "小鱼"))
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
		if game != null and game.get("pocket_hud") != null and game.get("pocket_hud").has_method("sync_top_bar"):
			game.get("pocket_hud").call("sync_top_bar")
	fishing_event_emitted.emit(ev)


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
		if String(d.get("status", "")) != "cooking":
			continue
		var cur_p: float = float(d.get("cooking_progress", 0.0))
		var total_s: float = maxf(0.1, float(d.get("total_cook_s", 10.0)))
		var will_finish: bool = (cur_p + dt / total_s) >= 0.9999
		if will_finish:
			var fin_res: Dictionary = world_session.commit_gameplay_op(scene_loader, float(world_session.solar_hour), func() -> Dictionary:
				return cooking.advance_cooking(did, dt, world_session.item_ledger, world_session.journal_ledger, now_u)
			)
			if bool(fin_res.get("completed", false)):
				var dish_name: String = String((fin_res.get("item", {}) as Dictionary).get("title", d.get("recipe_name", "料理")))
				if game != null and game.get("pocket_hud") != null:
					var hud = game.get("pocket_hud")
					if hud.has_method("show_toast"):
						hud.call("show_toast", "做好了%s" % dish_name)
					if hud.has_method("sync_top_bar"):
						hud.call("sync_top_bar")
				cooking_completed.emit(fin_res)
		else:
			cooking.advance_cooking(did, dt, world_session.item_ledger, world_session.journal_ledger, now_u)


func _on_gateway_private_chat_updated(char_id: String, msg: Dictionary, unread_count: int) -> void:
	private_chat_changed.emit(char_id, msg, unread_count)


# =============================================================================
# Gateway & Lifecycle Forwarding Helpers
# =============================================================================
func record_light_touch(actor: ValleyResidentActor, feedback: String = "") -> Dictionary:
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
