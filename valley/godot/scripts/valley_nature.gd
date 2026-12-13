extends Node3D
## Transient environment. U and RPC pin the current scene. No simulated state in saves.
const Fauna = preload("res://scripts/valley_fauna.gd")
const RAIN = "summer_rain"
const AUTUMN = "falling_leaves"
const CLEAR = "clear_pollen"
const PERIOD = 360.0
const WATER_TRIM_DB := -8.0
const LOOPS = ["canopy", "brook", "rain", "roof", "songbirds", "crickets"]

var game
var scene
var fauna = Fauna.new()
var players := {}
var muted := false
var playback := true
var dirty := false
var automatic := false
var preview := false
var base_weather := CLEAR
var phase := 0.0
var rain := 0.0
var wet := 0.0
var cover := 0.0
var wind := 0.0
var roof := 0.0
var roof_hold := 0.0
var clock := 0.0
var water := PackedVector3Array()
var falls := PackedVector3Array()
var timer := 0.0
var water_gain := 0.0
var notice: Label
var remaining := 0.0

func _exit_tree() -> void:
	for p_v in players.values():
		if is_instance_valid(p_v):
			(p_v as AudioStreamPlayer).stop()

func setup(owner_game) -> void:
	game = owner_game
	scene = game.scene_loader
	add_child(fauna)
	# A renderer without audio output has no mixer to drain looping voices
	# during shutdown. MovieWriter supplies its own mix even in Dummy mode.
	var silent := DisplayServer.get_name() == "headless"
	if AudioServer.has_method("get_driver_name"):
		silent = silent or str(AudioServer.call("get_driver_name")) == "Dummy"
	var cmd_args := OS.get_cmdline_args()
	var ad_idx := cmd_args.find("--audio-driver")
	if ad_idx >= 0 and ad_idx + 1 < cmd_args.size() and cmd_args[ad_idx + 1] == "Dummy":
		silent = true
	playback = not silent or not Engine.get_write_movie_path().is_empty()
	for key in LOOPS:
		var player := AudioStreamPlayer.new()
		player.name = "Ambient_" + key
		var stream := load("res://assets/ambience/%s.ogg" % key) as AudioStreamOggVorbis
		stream.loop = true
		player.stream = stream
		player.volume_db = -70.0
		add_child(player)
		players[key] = player
		if playback: player.play()
	notice = Label.new()
	notice.position = Vector2(20, 24)
	var px_font: FontFile = load("res://assets/fonts/fusion-pixel-12px-zh_hans.ttf")
	if px_font != null:
		px_font.antialiasing = TextServer.FONT_ANTIALIASING_NONE
		px_font.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
		px_font.hinting = TextServer.HINTING_NONE
		notice.add_theme_font_override("font", px_font)
		notice.add_theme_font_size_override("font_size", 12)
	notice.add_theme_color_override("font_color", Color("#FAF4E6"))
	notice.add_theme_constant_override("outline_size", 4)
	notice.add_theme_color_override("font_outline_color", Color("#422A2D"))
	notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
	game.add_child(notice)

func temperate() -> bool:
	return not scene.is_indoor_scene and scene.outdoor_biome != "arid_sandstone"

func animating_sky() -> bool:
	return automatic and temperate() and scene.scene_weather in [CLEAR, AUTUMN, RAIN]

func pin_weather() -> void:
	automatic = false
	preview = false
	phase = 0.0
	scene.transient_weather_base = ""
	game.weather_system.air_mat.set_shader_parameter("intensity", 1.0)
	game.weather_system.ripple_mat.set_shader_parameter("intensity", 1.0)

func on_scene() -> void:
	if scene.is_indoor_scene:
		for key in LOOPS:
			if key != "roof":
				players[key].volume_db = -100.0
		roof = maxf(roof, rain)
		if rain > 0.0: roof_hold = 40.0
	else:
		roof = 0.0
	pin_weather()
	base_weather = scene.scene_weather
	automatic = temperate() and scene.current_scene_path.begins_with("res://scenes_data/") and base_weather in [CLEAR,AUTUMN]
	_rebuild()
	advance(0.0)

func shortcut(key: int) -> void:
	var msg := ""
	if key == KEY_F7:
		muted = not muted
		msg = "Ambience  OFF" if muted else "Ambience  ON"
	elif not temperate() or scene.scene_weather == "soft_snow":
		msg = "Weather  FIXED"
	elif key == KEY_U and automatic:
		pin_weather()
		game._sync_weather_and_lighting()
		msg = "Weather  HOLD"
	else:
		if scene.scene_weather != RAIN:
			base_weather = scene.scene_weather
		elif base_weather not in [CLEAR,AUTUMN]:
			base_weather = AUTUMN if scene.outdoor_biome == "autumn_ochre" else CLEAR
		automatic = true
		preview = key == KEY_F6
		phase = 0.59 if scene.scene_weather == RAIN else (0.34 if preview else 0.0)
		game._sync_weather_and_lighting()
		msg = "Weather  PREVIEW" if preview else "Weather  AUTO"
	notice.text = msg
	remaining = 1.8

func _process(delta: float) -> void:
	if game == null: return
	if dirty: _rebuild()
	remaining = maxf(0.0, remaining - delta)
	notice.modulate.a = smoothstep(0.0, 0.4, remaining)
	clock = fmod(clock + delta, 4096.0)
	advance(delta)
	_mix(delta)

func advance(dt: float) -> void:
	if scene.is_indoor_scene:
		roof_hold = maxf(0.0, roof_hold-dt)
		if roof_hold == 0.0: roof = move_toward(roof, 0.0, dt/12.0)
	if automatic and not animating_sky():
		pin_weather()
		game._sync_weather_and_lighting()
	if automatic:
		if not game.workbench.is_open:
			phase += dt / (42.0 if preview else PERIOD)
		if phase >= 1.0:
			phase = fmod(phase, 1.0)
			preview = false
		cover = smoothstep(0.36,0.51,phase) * (1.0-smoothstep(0.71,0.92,phase))
		wind = smoothstep(0.42,0.51,phase) * (1.0-smoothstep(0.59,0.78,phase))
		rain = smoothstep(0.51,0.56,phase) * (1.0-smoothstep(0.66,0.73,phase))
		wet = smoothstep(0.51,0.60,phase) * (1.0-smoothstep(0.73,0.95,phase))
		var wanted := RAIN if rain > 0.0 else base_weather
		if wanted != scene.scene_weather:
			scene.transient_weather_base = base_weather if wanted == RAIN else ""
			scene.scene_weather = wanted
			game._sync_weather_and_lighting()
			game.rpc_daemon.broadcast_event("environment_changed", {"weather":wanted, "biome":scene.outdoor_biome,"solar_hour":game.solar_hour,"time_preset":scene.last_time_preset})
		game.mat_ground_shared.set_shader_parameter("rain_amount",wet)
		if game.terrain_grid.mat_water != null:
			game.terrain_grid.mat_water.set_shader_parameter("rain_amount",rain)
		game.upscaler_mat.set_shader_parameter("rain_mix",rain)
		var dusk := smoothstep(15.35,17.45,game.solar_hour) * (1.0-smoothstep(18.45,19.75,game.solar_hour))
		game.upscaler_mat.set_shader_parameter("sunbeam_strength",lerpf(0.25,0.38,dusk)*(1.0-cover)*(1.0-_night()))
	else:
		rain = 1.0 if scene.scene_weather == RAIN and not scene.is_indoor_scene else 0.0
		wet = rain
		cover = rain * 0.35
		wind = rain * 0.68
	var night := _night()
	var daylight := 0.0 if scene.is_indoor_scene else 1.0-night
	var air := 0.0 if scene.is_indoor_scene else 1.0
	if scene.scene_weather == CLEAR and not scene.is_indoor_scene:
		air = 1.0 - 0.84*night
	elif scene.scene_weather == RAIN and not scene.is_indoor_scene:
		air = rain
	game.weather_system.air_mat.set_shader_parameter("intensity", air)
	game.weather_system.ripple_mat.set_shader_parameter("intensity", rain)
	RenderingServer.global_shader_parameter_set("mv_climate",Vector4(roof if scene.is_indoor_scene else cover,wind,daylight,clock))
	if game.has_method("sync_atmosphere_uniforms"):
		game.sync_atmosphere_uniforms()
	fauna.visible = temperate() and scene.scene_weather != "soft_snow" and not game.workbench.is_open
	if fauna.visible:
		fauna.animate(clock, night, rain, wind)

func _night() -> float:
	var h: float = game.solar_hour
	return maxf(1.0-smoothstep(5.05,6.65,h),smoothstep(18.25,20.10,h))

func _mix(dt: float) -> void:
	timer -= dt
	if timer <= 0.0:
		timer = 0.24
		water_gain = db_to_linear(WATER_TRIM_DB) * maxf(_proximity(water) * 0.36, _proximity(falls) * 0.67)
	var night := _night()
	var outdoors := 0.0 if scene.is_indoor_scene else 1.0
	var wild := 1.0 if temperate() and scene.scene_weather != "soft_snow" else 0.0
	var p: Vector3 = game.cam_target_pos
	var gust := smoothstep(0.08,0.98,sin(clock*1.04-p.x*0.48-p.z*0.19+0.25*sin(p.z*0.93)))
	_gain("canopy", (0.13 + gust*0.105 + wind*0.23) * outdoors, dt)
	_gain("brook",water_gain*outdoors,dt)
	_gain("rain",rain*0.58,dt)
	_gain("roof",roof*0.43,dt)
	_gain("songbirds",wild*(1.0-night)*(1.0-rain)*0.36,dt)
	_gain("crickets",wild*night*(1.0-rain*0.93)*0.19,dt)

func _proximity(points: PackedVector3Array) -> float:
	var d := 1000.0
	for pos in points:
		d = minf(d, pos.distance_squared_to(game.cam_target_pos))
	return 1.0-smoothstep(2.5,15.0,sqrt(d))

func _gain(key: String, gain: float, dt: float) -> void:
	var track: AudioStreamPlayer = players[key]
	var current := db_to_linear(track.volume_db)
	var value := lerpf(current,0.0 if muted else gain,1.0-exp(-dt*(16.0 if muted else 2.9)))
	track.volume_db = linear_to_db(maxf(0.00001,value))

func _rebuild() -> void:
	dirty = false
	timer = 0.0
	water.clear()
	falls.clear()
	var blossoms := PackedVector3Array()
	var perches := PackedVector3Array()
	var bank := PackedVector3Array()
	var trees := PackedVector4Array()
	var paths := PackedVector4Array()
	var lanes := PackedVector4Array()
	var grid = game.terrain_grid
	if temperate():
		for i in mini(1024,scene.spawned_records.size()):
			var data: Dictionary = scene.spawned_records[i]["data"]
			var id := String(data.get("id",""))
			var xyz: Array = data.get("pos",[0.0,0.0,0.0])
			var pos := Vector3(xyz[0],xyz[1],xyz[2])
			if id.begins_with("tree_"):
				var sz: Vector3 = game.catalog.get_block_size_vec(id)
				perches.append(pos+Vector3.UP*sz.y)
				trees.append(Vector4(pos.x,pos.z,sz.y*0.94,sz.x*0.51))
			elif id in ["env_bush_hydrangea","env_wildflower_patch","prop_flowerpots"]:
				blossoms.append(pos+Vector3.UP*game.catalog.get_block_size_vec(id).y)
			elif id == "env_waterside_reeds":
				bank.append(pos)
		if grid.is_active:
			for z in grid.rows:
				for x in grid.cols:
					if not grid.is_water(x,z): continue
					var here: Vector3 = grid.cell_center_world(x,z)
					water.append(here)
					for step in [Vector2i.RIGHT,Vector2i.DOWN]:
						var n: Vector2i = Vector2i(x,z)+step
						if n.x>=grid.cols or n.y>=grid.rows or not grid.is_water(n.x,n.y): continue
						var other: Vector3 = grid.cell_center_world(n.x,n.y)
						if is_equal_approx(here.y,other.y):
							paths.append(Vector4(here.x,here.z,other.x,other.z))
						else:
							falls.append((here+other)*0.5)
	# Prefer separated lanes near the camera centre, never crossing weirs.
	var candidates := Array(paths)
	candidates.sort_custom(func(a,b): return Vector2(a.x,a.y).length_squared()<Vector2(b.x,b.y).length_squared())
	for path in candidates:
		var free := true
		for other in lanes:
			if Vector2(path.x+path.z,path.y+path.w).distance_to(Vector2(other.x+other.z,other.y+other.w)) < 7.0:
				free = false
		if free: lanes.append(path)
		if lanes.size()==4: break
	if grid.mat_water != null:
		grid.mat_water.set_shader_parameter("lane_count",lanes.size())
		grid.mat_water.set_shader_parameter("crown_count",mini(trees.size(),8))
		lanes.resize(4)
		trees.resize(8)
		grid.mat_water.set_shader_parameter("fish_lanes",lanes)
		grid.mat_water.set_shader_parameter("crowns",trees)
	fauna.populate(blossoms,perches,bank,water)


func get_status_snapshot() -> Dictionary:
	var vis_butterflies := 0
	var vis_skimmers := 0
	var vis_birds := 0
	var vis_fireflies := 0
	if fauna != null and fauna.visible:
		for b in fauna.butterflies:
			if b[0].visible:
				vis_butterflies += 1
		for sk in fauna.skimmers:
			if sk[0].visible:
				vis_skimmers += 1
		for bd in fauna.birds:
			if bd[0].visible:
				vis_birds += 1
		for sp in fauna.sparks:
			if sp.visible:
				vis_fireflies += 1
	var fish_lanes := 0
	if game != null and game.terrain_grid != null and game.terrain_grid.mat_water != null:
		fish_lanes = int(game.terrain_grid.mat_water.get_shader_parameter("lane_count"))
	return {
		"ok": true,
		"temperate": temperate() if scene != null else false,
		"automatic": automatic,
		"preview": preview,
		"base_weather": base_weather,
		"active_weather": scene.scene_weather if scene != null else CLEAR,
		"phase": snappedf(phase, 0.001),
		"rain": snappedf(rain, 0.001),
		"wet": snappedf(wet, 0.001),
		"cover": snappedf(cover, 0.001),
		"wind": snappedf(wind, 0.001),
		"mist_far": snappedf(float(game.last_mist_far) if game != null and ("last_mist_far" in game) else 0.0, 0.001),
		"mist_basin": snappedf(float(game.last_mist_basin) if game != null and ("last_mist_basin" in game) else 0.0, 0.001),
		"roof_rain": snappedf(roof, 0.001),
		"roof_hold_s": snappedf(roof_hold, 0.01),
		"ambience_muted": muted,
		"water_gain": snappedf(water_gain, 0.001),
		"water_cells": water.size(),
		"waterfall_cells": falls.size(),
		"fish_lanes": fish_lanes,
		"fauna_visible": fauna.visible if fauna != null else false,
		"fauna": {
			"butterflies": vis_butterflies,
			"dragonflies": vis_skimmers,
			"songbirds": vis_birds,
			"fireflies": vis_fireflies
		}
	}


func apply_rpc_mode(params: Dictionary) -> Dictionary:
	if params.has("ambience_muted"):
		muted = bool(params["ambience_muted"])
	if params.has("preview_shower") and bool(params["preview_shower"]):
		if temperate() and scene.scene_weather != "soft_snow":
			if scene.scene_weather != RAIN:
				base_weather = scene.scene_weather
			elif base_weather not in [CLEAR, AUTUMN]:
				base_weather = AUTUMN if scene.outdoor_biome == "autumn_ochre" else CLEAR
			automatic = true
			preview = true
			phase = 0.59 if scene.scene_weather == RAIN else 0.34
			game._sync_weather_and_lighting()
	elif params.has("automatic"):
		var want_auto := bool(params["automatic"])
		if not want_auto:
			pin_weather()
			game._sync_weather_and_lighting()
		elif temperate() and scene.scene_weather != "soft_snow":
			if scene.scene_weather != RAIN:
				base_weather = scene.scene_weather
			elif base_weather not in [CLEAR, AUTUMN]:
				base_weather = AUTUMN if scene.outdoor_biome == "autumn_ochre" else CLEAR
			automatic = true
			preview = false
			if params.has("phase"):
				phase = fposmod(float(params["phase"]), 1.0)
			game._sync_weather_and_lighting()
	elif params.has("phase") and automatic:
		phase = fposmod(float(params["phase"]), 1.0)
	advance(0.0)
	return get_status_snapshot()
