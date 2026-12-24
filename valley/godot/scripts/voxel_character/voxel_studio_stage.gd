extends RefCounted
## Mai Valley Voxel Studio · Embedded Game-Pixel (16 px/m, -28.5 deg) & Fine-Detail 3D Stage Controller.
const PPM := 16.0
const PITCH := -28.5
const BASE := Vector2i(1320, 828)

var view: SubViewport = null
var cam: Camera3D = null
var display: TextureRect = null
var sun: DirectionalLight3D = null
var ground: MeshInstance3D = null
var post: MeshInstance3D = null
var upscale := ShaderMaterial.new()
var trim := Vector2.ZERO
var span := Vector2.ONE
var step_px := 4
var detail := false
var render_scale := Vector2.ONE
var corner := Vector2.ZERO

static var _cached_meadow_noise_lut: ImageTexture = null


func prepare(v: SubViewport, c: Camera3D, rect: TextureRect) -> void:
	view = v
	cam = c
	display = rect
	view.msaa_3d = Viewport.MSAA_DISABLED
	view.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	view.use_taa = false
	view.use_debanding = false
	view.transparent_bg = false
	cam.near = 0.5
	cam.far = 160.0
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	if DisplayServer.get_name() == "headless":
		return
	if sun != null and is_instance_valid(sun):
		sun.free()
		sun = null
	if ground != null and is_instance_valid(ground):
		ground.free()
		ground = null
	if post != null and is_instance_valid(post):
		post.free()
		post = null
	_setup_lighting()
	_setup_ground()
	if RenderingServer.get_current_rendering_method() in ["forward_plus", "gl_compatibility", "mobile"]:
		var outline_sh := load("res://shaders/outline_post.gdshader") as Shader
		if outline_sh != null:
			post = MeshInstance3D.new()
			var quad := QuadMesh.new()
			quad.size = Vector2(2.0, 2.0)
			post.mesh = quad
			post.extra_cull_margin = 16384.0
			post.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var ink := ShaderMaterial.new()
			ink.shader = outline_sh
			post.material_override = ink
			cam.add_child(post)
	var up_sh := load("res://shaders/subpixel_upscale.gdshader") as Shader
	if up_sh != null:
		upscale.shader = up_sh
		upscale.set_shader_parameter("sunbeam_strength", 0.0)
		display.material = upscale


func _setup_lighting() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("92b858")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_sky_contribution = 0.0
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.ambient_light_color = Color("6e7b90")
	env.ambient_light_energy = 0.52
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.glow_enabled = (RenderingServer.get_current_rendering_method() == "forward_plus")
	env.glow_intensity = 0.22
	env.glow_strength = 0.65
	env.glow_bloom = 0.03
	env.glow_hdr_threshold = 1.25
	cam.environment = env
	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48.0, -32.0, 0.0)
	sun.light_color = Color("fff4ea")
	sun.light_energy = 1.04
	sun.shadow_enabled = (not OS.has_feature("web"))
	sun.shadow_bias = 0.024
	sun.shadow_normal_bias = 0.92
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 68.0
	view.add_child(sun)


func _setup_ground() -> void:
	var grass_sh := load("res://shaders/meadow_grass.gdshader") as Shader
	if grass_sh == null:
		return
	ground = MeshInstance3D.new()
	var surface := ShaderMaterial.new()
	surface.shader = grass_sh
	surface.set_shader_parameter("meadow_noise_lut", _build_meadow_noise_lut())
	surface.set_shader_parameter("has_noise_lut", true)
	var colors := {
		"grass_lit": "92b858", "grass_mid": "6e9849", "grass_base": "588243",
		"grass_shade": "456b3c", "grass_deep": "315133", "flower_yellow": "edd464",
		"flower_cream": "f4f0de", "flower_pink": "e48db2",
	}
	for key: String in colors:
		surface.set_shader_parameter(key, Color(String(colors[key])))
	var contacts := PackedVector4Array()
	contacts.resize(16)
	contacts[0] = Vector4(0.0, 0.0, 0.0, 1.0)
	surface.set_shader_parameter("actor_contacts", contacts)
	surface.set_shader_parameter("actor_contact_count", 1)
	var plane := PlaneMesh.new()
	plane.size = Vector2(160.0, 160.0)
	ground.mesh = plane
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ground.material_override = surface
	view.add_child(ground)


static func native_step(root_size: Vector2i) -> int:
	var factor := maxi(1, mini(int(root_size.x / 1320), int(root_size.y / 828)))
	var h := float(root_size.y) / float(factor)
	if h <= 390.0:
		return 2 * factor
	if h <= 620.0:
		return 3 * factor
	if h <= 960.0:
		return 4 * factor
	if h <= 1240.0:
		return 5 * factor
	return 6 * factor


func frame(pitch_deg: float, zoom_in: bool, center: Vector3, detail_height: float) -> void:
	if view == null or cam == null or display == null:
		return
	var disp_sz := display.size
	if disp_sz.x < 16.0 or disp_sz.y < 16.0:
		disp_sz = Vector2(320.0, 320.0)
	var host_vp: Viewport = display.get_viewport() if display.is_inside_tree() else null
	var win := BASE
	if host_vp is SubViewport:
		var hv_sz := (host_vp as SubViewport).size
		if hv_sz.x > 64 and hv_sz.y > 64:
			win = hv_sz
	elif DisplayServer.get_name() != "headless" and display.is_inside_tree() and display.get_window() != null:
		var wsz := display.get_window().size
		if wsz.x > 64 and wsz.y > 64:
			win = wsz
	render_scale = Vector2.ONE
	corner = Vector2.ZERO
	if DisplayServer.get_name() != "headless" and host_vp != null:
		var to_pixels := host_vp.get_final_transform() * display.get_global_transform_with_canvas()
		var sc := to_pixels.get_scale()
		if sc.x > 0.05 and sc.y > 0.05:
			render_scale = sc
			corner = to_pixels.origin
	var screen_size := disp_sz * render_scale
	var native := native_step(win)
	if detail:
		step_px = maxi(1, roundi(2.0 * render_scale.y))
	elif zoom_in:
		step_px = mini(native * 2, maxi(native, floori(screen_size.y / 53.0)))
	else:
		step_px = native
	var vp := Vector2i((screen_size / float(step_px)).ceil()) + Vector2i(2, 2)
	if not detail:
		vp += Vector2i(vp.x % 2, vp.y % 2)
	vp = Vector2i(maxi(vp.x, 16), maxi(vp.y, 16))
	if view.size != vp:
		view.size = vp
	cam.rotation_degrees.x = pitch_deg
	cam.size = detail_height * float(vp.y) * float(step_px) / maxf(1.0, screen_size.y) if detail else float(vp.y) / PPM
	var anchor := cam.basis.inverse() * center + Vector3(0.0, 0.0, 34.0)
	var shift := Vector2.ZERO
	if not detail:
		var snapped_a := (anchor * PPM).round() / PPM
		var diff := (anchor - snapped_a) * PPM
		shift = (Vector2(diff.x, -diff.y) * float(step_px)).round() / float(step_px)
		anchor = snapped_a
	cam.position = cam.basis * anchor
	if ground != null:
		ground.visible = pitch_deg < -5.0
	var capacity := Vector2(vp) * float(step_px)
	var offset := (capacity - screen_size) * 0.5
	if zoom_in and not detail:
		offset.y -= roundf(10.0 * render_scale.y)
	trim = ((offset - corner).round() + corner) / capacity + shift / Vector2(vp)
	span = screen_size / capacity
	if upscale.shader != null:
		upscale.set_shader_parameter("trim_margin_uv", trim)
		upscale.set_shader_parameter("active_span_uv", span)
		upscale.set_shader_parameter("vp_res", Vector2(vp))
		upscale.set_shader_parameter("cam_pan_px", Vector2(anchor.x, -anchor.y) * PPM)
		upscale.set_shader_parameter("cam_zoom_scale", 1.0)


func pixel_at(stage_local_pos: Vector2) -> Vector2:
	if display == null or view == null or display.size.x < 1.0 or display.size.y < 1.0:
		return Vector2.ZERO
	var px := (stage_local_pos * render_scale + corner).floor() + Vector2(0.5, 0.5)
	var uv_p := (px - corner) / (display.size * render_scale)
	return ((trim + uv_p * span) * Vector2(view.size)).floor() + Vector2(0.5, 0.5)


static func _lut_hash(ix: int, iy: int, seed_off: int) -> float:
	var x: int = (ix & 255) + seed_off * 131
	var y: int = (iy & 255) + seed_off * 977
	var n: int = (x * 374761393 + y * 668265263) & 0x7FFFFFFF
	n = ((n ^ (n >> 13)) * 1274126177) & 0x7FFFFFFF
	return float((n ^ (n >> 16)) & 0xFFFF) / 65535.0


static func _lut_tile_vnoise(px: float, py: float, period: int, seed_off: int) -> float:
	var ix: int = int(floorf(px))
	var iy: int = int(floorf(py))
	var fx: float = px - float(ix)
	var fy: float = py - float(iy)
	fx = fx * fx * (3.0 - 2.0 * fx)
	fy = fy * fy * (3.0 - 2.0 * fy)
	var x0: int = posmod(ix, period)
	var y0: int = posmod(iy, period)
	var x1: int = (x0 + 1) % period
	var y1: int = (y0 + 1) % period
	var a: float = _lut_hash(x0, y0, seed_off)
	var b: float = _lut_hash(x1, y0, seed_off)
	var c: float = _lut_hash(x0, y1, seed_off)
	var d: float = _lut_hash(x1, y1, seed_off)
	return lerpf(lerpf(a, b, fx), lerpf(c, d, fx), fy)


static func _build_meadow_noise_lut() -> ImageTexture:
	if _cached_meadow_noise_lut != null:
		return _cached_meadow_noise_lut
	var sz: int = 256
	var inv_sz: float = 1.0 / float(sz)
	var bytes := PackedByteArray()
	bytes.resize(sz * sz * 4)
	var idx: int = 0
	for y in range(sz):
		var uy: float = float(y) * inv_sz
		for x in range(sz):
			var ux: float = float(x) * inv_sz
			var macro_n: float = 0.67 * _lut_tile_vnoise(ux * 5.0, uy * 5.0, 5, 1) + 0.33 * _lut_tile_vnoise(ux * 10.0, uy * 10.0, 10, 2)
			var mid_n: float = _lut_tile_vnoise(ux * 22.0, uy * 22.0, 22, 3)
			var clump_n: float = 0.67 * _lut_tile_vnoise(ux * 9.0, uy * 9.0, 9, 4) + 0.33 * _lut_tile_vnoise(ux * 18.0, uy * 18.0, 18, 5)
			var grain_n: float = _lut_hash(x, y, 7)
			bytes[idx] = clampi(int(roundf(macro_n * 255.0)), 0, 255)
			bytes[idx + 1] = clampi(int(roundf(mid_n * 255.0)), 0, 255)
			bytes[idx + 2] = clampi(int(roundf(clump_n * 255.0)), 0, 255)
			bytes[idx + 3] = clampi(int(roundf(grain_n * 255.0)), 0, 255)
			idx += 4
	var img: Image = Image.create_from_data(sz, sz, false, Image.FORMAT_RGBA8, bytes)
	_cached_meadow_noise_lut = ImageTexture.create_from_image(img)
	return _cached_meadow_noise_lut
