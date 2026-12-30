extends Node3D
## World metres. The indoor forge, outdoor stage and ghost use the same geometry.

const WOOD := "#985C3C"
const TRIM := "#E4AE6B"
const STONE := "#888E92"
const WATER := "#68C7CE"
const LEAF := "#679258"
const DIRS := [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]
var wings: Array[Node3D] = []
var gate_mode := ""
var opened := false
var pivot: Node3D
var effect := ""
var time := 0.0
var observer: Node
var sound: AudioStreamPlayer3D

static func connections(tm, c: Vector2i, iid: String) -> int:
	var mask := 0
	for i in 4:
		var n: Vector2i = c + DIRS[i]
		var p: Dictionary = tm.get_any_placement_at(n.x, n.y)
		if p.get("kind") != "fence":
			continue
		var other := String(p.get("item_id", ""))
		if iid == other or iid.begins_with("fence_gate_") or other.begins_with("fence_gate_"):
			mask |= 1 << i
	return mask

static func box(parent: Node3D, at: Vector3, size: Vector3, tint: String, round_shape := false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(tint)
	if round_shape:
		var cyl := CylinderMesh.new()
		cyl.radial_segments = 16
		cyl.top_radius = size.x / 2
		cyl.bottom_radius = size.x / 2
		cyl.height = size.y
		mi.mesh = cyl
	else:
		var cube := BoxMesh.new()
		cube.size = size
		mi.mesh = cube
	mi.material_override = mat
	mi.position = at
	parent.add_child(mi)
	return mi

static func solid(parent: Node3D, at: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var bounds := BoxShape3D.new()
	bounds.size = size
	shape.shape = bounds
	shape.position = at
	body.add_child(shape)
	parent.add_child(body)

static func arch_collision(parent: Node3D, half: float, depth: float, top: float) -> void:
	for side in [-1, 1]:
		var width := half - 0.65
		solid(parent, Vector3(side * (half - width / 2), top / 2, 0), Vector3(width, top, depth))
	solid(parent, Vector3(0, top + 0.1, 0), Vector3(half * 2, 0.2, depth))

func fence(iid: String, mask: int, season: String, mode: String, physics: bool) -> void:
	var iron := iid.contains("iron")
	var masonry := iid.contains("stone")
	var hedge := iid == "fence_hedge_bush"
	var bamboo := iid == "fence_bamboo_lattice"
	var color := "#495665" if iron else (STONE if masonry else WOOD)
	if bamboo:
		color = "#BFAA67"
	if iid == "fence_harbor_white":
		color = "#F4E7CE"
	if hedge:
		color = {"spring": "#A2C971", "summer": "#478657", "autumn": "#C7A346", "winter": "#668B7A"}.get(season, LEAF)
	if iid.begins_with("fence_gate_"):
		if mask & 5 and not mask & 10:
			rotation_degrees.y = 90
		gate_mode = mode
		for side in [-1, 1]:
			var pos := Vector3(side * 0.89, 0.66, 0)
			box(self, pos, Vector3(0.22, 1.32, 0.26), color)
			box(self, pos + Vector3.UP * 0.7, Vector3(0.26, 0.12, 0.3), TRIM)
			if physics:
				solid(self, pos, Vector3(0.22, 1.32, 0.26))
			var wing := Node3D.new()
			wing.position.x = side * 0.78
			add_child(wing)
			wings.append(wing)
			for i in 4:
				box(wing, Vector3(-side * (0.1 + i * 0.19), 0.58, 0), Vector3(0.07 if iron else 0.16, 1.0 + i * 0.04, 0.09), color)
			for y in [0.27, 0.92]:
				box(wing, Vector3(-side * 0.39, y, 0), Vector3(0.78, 0.09, 0.13), TRIM)
		if physics and mode == "bolted":
			solid(self, Vector3.UP * 0.5, Vector3(1.6, 1, 0.15))
		return
	var thick := 0.65 if hedge else (0.48 if masonry else 0.22)
	box(self, Vector3.UP * 0.49, Vector3(thick, 0.98, thick), color)
	box(self, Vector3.UP * 1.02, Vector3.ONE * (thick + 0.06) * Vector3(1, 0.34, 1), "#EFF6F6" if hedge and season == "winter" else (LEAF if iid == "fence_moss_stone" else color))
	if physics:
		solid(self, Vector3.UP * 0.5, Vector3(thick, 1, thick))
	for i in 4:
		if not mask & (1 << i):
			continue
		var arm := Node3D.new()
		add_child(arm)
		arm.rotation.y = -i * PI / 2
		if physics:
			solid(arm, Vector3(0, 0.48, -0.5), Vector3(thick, 0.96, 1))
		if masonry or hedge:
			for y in [0.21, 0.64]:
				box(arm, Vector3(0, y, -0.5), Vector3(thick * 0.93, 0.41, 1), color)
			if iid == "fence_moss_stone" or hedge:
				box(arm, Vector3(0, 0.9, -0.5), Vector3(thick, 0.12, 1), "#F5F1E6" if hedge and season == "winter" else (color if hedge else LEAF))
			if hedge and season == "spring":
				box(arm, Vector3(0.3, 0.74, -0.54), Vector3.ONE * 0.14, "#FFF8EF")
		else:
			for y in [0.32, 0.8]:
				box(arm, Vector3(0, y, -0.5), Vector3(0.12, 0.12, 1), color)
			for j in 3:
				var bar := box(arm, Vector3(0, 0.55, -0.3 - j * 0.29), Vector3(0.09, 0.96, 0.07 if iron else 0.15), color)
				if bamboo:
					bar.rotation.x = 0.55 if j % 2 else -0.55
				if iron:
					box(arm, bar.position + Vector3.UP * 0.48, Vector3.ONE * 0.12, TRIM).rotation.x = PI / 4

func shrub(iid: String, season: String, adult: bool) -> void:
	var bloom: Array = {"shrub_camellia": ["winter", "#DE5951"], "shrub_azalea": ["spring", "#F69DB5"], "shrub_hydrangea": ["summer", "#8988DA"], "shrub_osmanthus": ["autumn", "#FFBD4F"]}.get(iid, [])
	for i in 7:
		var off := Vector3(0.43, 0.36 + (i % 3) * 0.08, 0).rotated(Vector3.UP, i * TAU / 7)
		box(self, off, Vector3(0.73, 0.71, 0.73), LEAF if i % 2 else "#477A49", true)
		if adult and not bloom.is_empty() and season == bloom[0]:
			box(self, off + Vector3.UP * 0.39, Vector3.ONE * (0.29 if iid == "shrub_hydrangea" else 0.16), bloom[1], true)
	box(self, Vector3.UP * 0.6, Vector3(0.9, 0.75, 0.9), LEAF, true)

func build(iid: String, physics := false) -> void:
	match iid:
		"furn_vine_wood_arch", "furn_stone_garden_arch":
			var stone := iid.contains("stone")
			var col := STONE if stone else WOOD
			var depth := 1.34 if stone else 1.28
			# Keep the lintel above the projected hat at the north approach, even at ±18° yaw.
			const POST_HEIGHT := 3.42
			if physics:
				arch_collision(self, 1.65, depth, POST_HEIGHT + 0.08)
			for s in [-1, 1]:
				box(self, Vector3(s * 1.42, POST_HEIGHT / 2, 0), Vector3(0.42, POST_HEIGHT, 0.54), col)
				for y in [0.22, POST_HEIGHT - 0.11]:
					box(self, Vector3(s * 1.42, y, 0), Vector3(0.69, 0.42, depth), col)
				if stone:
					box(self, Vector3(s * 1.42, 1.65, 0.32), Vector3(0.24, 0.38, 0.16), "#FFCA7C")
					var lamp := OmniLight3D.new()
					lamp.position = Vector3(s * 1.42, 1.65, 0.55)
					lamp.light_color = Color("#FFBB74")
					lamp.omni_range = 2.4
					add_child(lamp)
			for i in range(-5, 6):
				var x := i * 0.29
				box(self, Vector3(x, POST_HEIGHT + 0.59 - x*x*0.22, 0), Vector3(0.33, 0.41, 0.65), col).rotation.z = -atan(x*0.44)
			if not stone:
				effect = "vine"
				pivot = Node3D.new()
				pivot.position.y = POST_HEIGHT + 0.68
				add_child(pivot)
				for i in range(-6, 7):
					var pos := Vector3(i * 0.25, -0.014 * i*i, 0.32)
					box(pivot, pos, Vector3(0.36, 0.29, 0.26), LEAF)
					box(pivot, pos + Vector3(0, -0.21, 0.09), Vector3.ONE * 0.17, "#FAC4A7")
		"furn_arcade_breezeway":
			# Cross-alley covered timber & bluestone breezeway bridge (depth <= 1.34m, clear headroom >= 2.55m,
			# compound 3-part pier+lintel collision so characters & IsleTileNav walk straight through!)
			const CLEAR_H := 3.04
			const DARK_WOOD := "#6A4833"
			const STONE_BASE := "#7F868C"
			const STONE_CAP := "#A8A59A"
			const ROOF_TILE := "#B96248"
			const ROOF_RIDGE := "#8F4734"
			if physics:
				arch_collision(self, 1.68, 1.24, CLEAR_H - 0.04)
			# Twin bluestone plinth piers + dark timber columns + angled knee braces
			for s_v in [-1, 1]:
				var sf: float = float(s_v)
				var px: float = sf * 1.44
				box(self, Vector3(px, 0.39, 0.0), Vector3(0.54, 0.78, 0.72), STONE_BASE)
				box(self, Vector3(px, 0.81, 0.0), Vector3(0.62, 0.10, 0.80), STONE_CAP)
				box(self, Vector3(px, 0.86 + (CLEAR_H - 0.86) * 0.5, 0.0), Vector3(0.32, CLEAR_H - 0.86, 0.36), DARK_WOOD)
				box(self, Vector3(px, CLEAR_H - 0.06, 0.0), Vector3(0.44, 0.16, 0.52), TRIM)
				# Curved knee-brace corbel & bluestone springer arch brackets
				var br := box(self, Vector3(px - sf * 0.32, CLEAR_H - 0.36, 0.0), Vector3(0.14, 0.76, 0.20), WOOD)
				br.rotation.z = -sf * 0.72
				box(self, Vector3(px - sf * 0.24, CLEAR_H - 0.18, 0.0), Vector3(0.28, 0.26, 0.44), STONE_CAP)
			# Heavy lintel beams & covered gallery bridge deck + carved side balustrades
			box(self, Vector3(0.0, CLEAR_H + 0.10, 0.0), Vector3(3.72, 0.22, 0.94), DARK_WOOD)
			box(self, Vector3(0.0, CLEAR_H + 0.24, 0.0), Vector3(3.80, 0.10, 1.02), TRIM)
			for fz_v in [-1.0, 1.0]:
				var fz: float = float(fz_v)
				box(self, Vector3(0.0, CLEAR_H + 0.74, fz * 0.45), Vector3(3.64, 0.11, 0.11), DARK_WOOD)
				box(self, Vector3(0.0, CLEAR_H + 0.36, fz * 0.45), Vector3(3.64, 0.09, 0.10), WOOD)
				for bi in range(-5, 6):
					box(self, Vector3(float(bi) * 0.33, CLEAR_H + 0.55, fz * 0.45), Vector3(0.09, 0.38, 0.08), TRIM)
				# Pitched small-tile terracotta eave slopes (total depth strictly <= 1.34m!)
				var r_sl := box(self, Vector3(0.0, CLEAR_H + 1.04, fz * 0.29), Vector3(3.86, 0.13, 0.66), ROOF_TILE)
				r_sl.rotation.x = fz * 0.40
				box(self, Vector3(0.0, CLEAR_H + 0.88, fz * 0.59), Vector3(3.90, 0.09, 0.09), DARK_WOOD)
			# Ridge cap beam & terracotta finial tiles
			box(self, Vector3(0.0, CLEAR_H + 1.20, 0.0), Vector3(3.92, 0.16, 0.20), ROOF_RIDGE)
			for ri in range(-4, 5):
				box(self, Vector3(float(ri) * 0.44, CLEAR_H + 1.30, 0.0), Vector3(0.18, 0.08, 0.24), STONE_CAP)
			# Suspended warm amber hanging lantern under arch center (bottom at y=2.62m >= 2.55m clearance!)
			box(self, Vector3(0.0, CLEAR_H - 0.06, 0.0), Vector3(0.05, 0.16, 0.05), "#545C66")
			box(self, Vector3(0.0, CLEAR_H - 0.16, 0.0), Vector3(0.24, 0.06, 0.24), DARK_WOOD)
			var core_mi := box(self, Vector3(0.0, CLEAR_H - 0.28, 0.0), Vector3(0.18, 0.20, 0.18), "#FFCA7C")
			if core_mi.material_override is StandardMaterial3D:
				var lm := core_mi.material_override as StandardMaterial3D
				lm.emission_enabled = true
				lm.emission = Color("#FFBA62")
				lm.emission_energy_multiplier = 1.25
			box(self, Vector3(0.0, CLEAR_H - 0.39, 0.0), Vector3(0.22, 0.05, 0.22), DARK_WOOD)
			var b_lamp := OmniLight3D.new()
			b_lamp.position = Vector3(0.0, CLEAR_H - 0.34, 0.0)
			b_lamp.light_color = Color("#FFBB68")
			b_lamp.light_energy = 0.44
			b_lamp.omni_range = 3.8
			b_lamp.omni_attenuation = 1.75
			add_child(b_lamp)
		"furn_south_wood_gazebo":
			for s in [-1, 1]:
				box(self, Vector3(s * 2.15, 1.51, -1.3), Vector3(0.28, 3.02, 0.28), WOOD)
				box(self, Vector3(s * 0.8, 0.47, 0.6), Vector3(1.35, 0.16, 0.83), TRIM)
				box(self, Vector3(s * 0.8, 0.2, 0.6), Vector3(0.95, 0.4, 0.54), WOOD)
			for i in range(-8, 9):
				box(self, Vector3(i * 0.25, 1.26, -2), Vector3(0.11, 2.52, 0.12), WOOD)
			for y in [0.24, 1.55, 2.85]:
				box(self, Vector3(0, y, -1.94), Vector3(4.6, 0.18, 0.27), TRIM)
			for j in 5:
				box(self, Vector3(0, 3.05 + j * 0.17, -1.58), Vector3(5.45 - j * 0.86, 0.19, 2.56 - j * 0.44), "#42666A" if j % 2 else "#54817C")
			if physics:
				solid(self, Vector3(0, 1.4, -2), Vector3(5.1, 2.8, 2))
		"furn_wisteria_pergola":
			for x in [-2.46, 2.46]:
				for z in [-1.48, 1.48]:
					box(self, Vector3(x, 1.55, z), Vector3(0.23, 3.1, 0.23), WOOD)
					if physics:
						solid(self, Vector3(x, 1.55, z), Vector3(0.28, 3.1, 0.28))
				box(self, Vector3(x, 3.1, 0), Vector3(0.25, 0.23, 3.8), TRIM)
			for i in range(-4, 5):
				box(self, Vector3(i * 0.58, 3.3, 0), Vector3(0.22, 0.18, 3.8), WOOD)
				for z in [-1.51, -0.72, 0.42]:
					box(self, Vector3(i * 0.58, 3.09, z), Vector3(0.25, 0.28, 0.25), "#BC8BD0" if i % 2 else "#896EBC", true)
		"furn_open_market_stall":
			box(self, Vector3(0, 0.47, 0), Vector3(3.4, 0.94, 1.43), WOOD)
			box(self, Vector3.UP * 0.94, Vector3(3.64, 0.12, 1.55), TRIM)
			for s in [-1, 1]:
				box(self, Vector3(s * 1.55, 1.74, -0.64), Vector3(0.14, 1.6, 0.14), WOOD)
			for i in range(-5, 6):
				box(self, Vector3(i * 0.34, 2.58, -0.45), Vector3(0.34, 0.17, 0.95), "#CA6350" if i % 2 else "#FFF1CF").rotation.x = 0.15
		"furn_wood_signpost", "furn_cafe_chalkboard_stand":
			if iid == "furn_wood_signpost":
				box(self, Vector3.UP * 0.78, Vector3(0.16, 1.56, 0.16), WOOD)
				box(self, Vector3(0.18, 0.66, 0), Vector3(0.11, 0.66, 0.12), TRIM).rotation.z = -0.68
			else:
				for s in [-1, 1]:
					for z in [-1, 1]:
						box(self, Vector3(s * 0.52, 0.76, z * 0.21), Vector3(0.11, 1.56, 0.09), WOOD).rotation.x = -z * 0.26
			box(self, Vector3.UP * 1.15, Vector3(1.28, 1.24, 0.18), TRIM)
			box(self, Vector3(0, 1.15, 0.1), Vector3(1.11, 1.11, 0.04), "#385854")
		"furn_plaza_stone_fountain", "furn_moss_stone_well", "furn_bamboo_water_spout":
			var fountain := iid.contains("fountain")
			var well := iid.contains("well")
			var d := 3.5 if fountain else (2.35 if well else 1.42)
			box(self, Vector3.UP * 0.275, Vector3(d, 0.55, d), STONE, true)
			box(self, Vector3.UP * 0.558, Vector3(d - 0.49, 0.03, d), WATER, true)
			if fountain:
				box(self, Vector3.UP * 1.03, Vector3(0.44, 1.06, 0.44), STONE, true)
				box(self, Vector3.UP * 1.5, Vector3(1.52, 0.19, 1.52), STONE, true)
				effect = "fountain"
				if observer != null:
					var brook := AudioStreamPlayer3D.new()
					brook.stream = load("res://assets/ambience/brook.ogg")
					brook.bus = "Ambience"
					brook.volume_db = -14.0
					brook.max_distance = 10.0
					brook.autoplay = true
					add_child(brook)
				pivot = box(self, Vector3.UP * 1.83, Vector3(0.16, 0.57, 0.16), WATER, true)
				for i in 12:
					box(self, Vector3(0.69, 1.03, 0).rotated(Vector3.UP, i * PI / 6), Vector3(0.06, 0.94, 0.06), WATER)
			elif well:
				for s in [-1, 1]:
					box(self, Vector3(s * 0.94, 1.5, 0), Vector3(0.16, 2.11, 0.16), WOOD)
					box(self, Vector3(0, 2.6, s * 0.36), Vector3(2.5, 0.16, 0.84), LEAF).rotation.x = s * 0.43
				box(self, Vector3.UP * 2.05, Vector3(2.4, 0.12, 0.12), TRIM)
				box(self, Vector3.UP * 1.42, Vector3(0.04, 1.24, 0.04), WOOD)
				box(self, Vector3.UP * 0.72, Vector3(0.41, 0.42, 0.41), WOOD, true).name = "WellBucket"
			else:
				effect = "spout"
				box(self, Vector3(-0.28, 0.77, 0), Vector3(0.13, 0.89, 0.16), WOOD)
				pivot = box(self, Vector3(-0.16, 1.14, 0), Vector3(1.12, 0.18, 0.19), "#A9AE5F")
	if physics and iid not in ["furn_south_wood_gazebo", "furn_wisteria_pergola", "furn_arcade_breezeway"] and not iid.ends_with("_arch"):
		var width := 3.5 if iid.contains("fountain") or iid.contains("market") else (2.35 if iid.contains("well") else 1.25)
		solid(self, Vector3.UP * 0.53, Vector3(width, 1.06, width if not iid.contains("market") else 1.46))

func _ready() -> void:
	set_process(observer != null and (not gate_mode.is_empty() or not effect.is_empty()))

func _process(delta: float) -> void:
	if not is_visible_in_tree() or observer._desktop_pet_paused:
		return
	time += delta
	if effect == "vine":
		pivot.rotation.z = 0.032 * sin(time * 1.7)
	elif effect == "spout":
		var tipped := fmod(time, 5.0) > 4.4
		pivot.rotation.z = move_toward(pivot.rotation.z, -0.52 if tipped else 0.22, delta * 3)
		if tipped and not opened:
			_click()
		opened = tipped
	elif effect == "fountain":
		pivot.scale.y = 1.0 + sin(time * 5) * 0.23
	if gate_mode.is_empty():
		return
	var near := false
	if is_instance_valid(observer.hero):
		near = global_position.distance_to(observer.hero.current_anchor_pos) < 1.4
	for a in observer._npc_actors.values():
		if is_instance_valid(a) and a.visible and global_position.distance_to(a.current_anchor_pos) < 1.4:
			near = true
	var target := gate_mode == "open" or (gate_mode == "auto" and near)
	if target != opened:
		_click()
		opened = target
	for i in wings.size():
		wings[i].rotation.y = move_toward(wings[i].rotation.y, (1 - 2*i) * deg_to_rad(85.0) if opened else 0.0, delta * 6)

func _click() -> void:
	if sound == null:
		sound = AudioStreamPlayer3D.new()
		var wav := AudioStreamWAV.new()
		var bytes := PackedByteArray()
		for i in 1400:
			bytes.append(int(85 * exp(-i / 245.0) * (sin(i * 0.3) + 0.34 * sin(i * 0.72))) & 255)
		wav.format = AudioStreamWAV.FORMAT_8_BITS
		wav.mix_rate = 22050
		wav.data = bytes
		sound.stream = wav
		sound.bus = "SFX"
		sound.max_distance = 8.0
		add_child(sound)
	sound.play()

static func sign_face(root: Node3D, iid: String, md: Dictionary, designs, def: Dictionary) -> void:
	if designs == null or not md.has("design_id"):
		return
	var img: Image = designs.build_texture_image(md.design_id)
	if img == null or img.is_empty():
		return
	var face := root.get_node_or_null("SignCanvas") as MeshInstance3D
	if face == null:
		face = MeshInstance3D.new()
		face.name = "SignCanvas"
		root.add_child(face)
		var quad := QuadMesh.new()
		quad.size = Vector2(1.09, 1.09)
		face.position = Vector3(0, 1.15, 0.125)
		if iid == "furn_open_market_stall":
			quad.size = Vector2(3.74, 0.95)
			face.position = Vector3(0, 2.68, -0.45)
			face.rotation.x = -PI / 2 + 0.15
		elif not def.get("tags", []).has("landscape"):
			var aabb: Dictionary = def.get("aabb", {})
			var mx: Array = aabb.get("max", [0.4, 1, 0.08])
			quad.size = Vector2(mx[0] * 1.8, mx[1] * 0.88)
			face.position = Vector3(0, mx[1] / 2, mx[2] + 0.01)
		face.mesh = quad
	var mat := StandardMaterial3D.new()
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	mat.albedo_texture = ImageTexture.create_from_image(img)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	face.material_override = mat
