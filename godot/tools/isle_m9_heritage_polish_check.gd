extends SceneTree
## MaiValley Archive Heritage Polish (Wave 1 + Wave 2) Comprehensive Headless Verification Suite.
## Exercises real IsleKernel mounted with real ValleyCatalog, ValleySceneLoader, ValleyWeatherSystem,
## ValleyNature, Camera3D & SubViewport on an isolated TMPDIR save root cleaned up on exit.

const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleClosetScript = preload("res://scripts/isle/player/isle_closet.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const IsleRoomLayoutScript = preload("res://scripts/isle/world/isle_room_layout.gd")
const IsleItemModelForgeScript = preload("res://scripts/isle/world/isle_item_model_forge.gd")
const IsleCritterSpriteForgeScript = preload("res://scripts/isle/world/isle_critter_sprite_forge.gd")
const IsleNookPhoneScript = preload("res://scripts/isle/ui/isle_nook_phone.gd")
const IsleHudScript = preload("res://scripts/isle/ui/isle_hud.gd")
const IsleOnboardingUiScript = preload("res://scripts/isle/ui/isle_onboarding_ui.gd")
const IslePassportModalScript = preload("res://scripts/isle/ui/isle_passport_modal.gd")
const IsleTailorModalScript = preload("res://scripts/isle/ui/isle_tailor_modal.gd")
const IsleCameraModeScript = preload("res://scripts/isle/ui/isle_camera_mode.gd")
const IslePhotoAlbumModalScript = preload("res://scripts/isle/ui/isle_photo_album_modal.gd")
const IsleSettingsModalScript = preload("res://scripts/isle/ui/isle_settings_modal.gd")
const IsleCustomWoodcraftScript = preload("res://scripts/isle/activities/isle_custom_woodcraft.gd")
const ValleyCharacterMakerScript = preload("res://scripts/valley_character_maker.gd")
const ValleyCharacterWardrobeScript = preload("res://scripts/valley_character_wardrobe.gd")
const ValleyCharacterInkScript = preload("res://scripts/valley_character_ink.gd")
const ValleyFaunaScript = preload("res://scripts/valley_fauna.gd")
const ValleyNatureScript = preload("res://scripts/valley_nature.gd")
const ValleyPropForgeScript = preload("res://scripts/valley_prop_forge.gd")
const ValleyToyboxSfxScript = preload("res://scripts/valley_toybox_sfx.gd")
const ValleyLightingPreviewScript = preload("res://scripts/valley_lighting_preview.gd")
const ValleyCurtainsScript = preload("res://scripts/valley_curtains.gd")

const TRI_RES: Array[Vector2i] = [
	Vector2i(1320, 828),
	Vector2i(800, 500),
	Vector2i(540, 360),
]

var _pass: int = 0
var _fail: int = 0
var _failures: Array[String] = []
var _tmp_root: String = ""


class DummyWorkbench extends RefCounted:
	var is_open: bool = false


class HeritageGameHost extends Control:
	## Lightweight real-subsystem host matching MainValleyV3's IsleKernel contract without touching user://isles.
	var catalog: ValleyCatalog = null
	var scene_loader: ValleySceneLoader = null
	var weather_system: ValleyWeatherSystem = null
	var nature: Node3D = null
	var sub_viewport: SubViewport = null
	var pixel_cam: Camera3D = null
	var sun_light: DirectionalLight3D = null
	var world_env: WorldEnvironment = null
	var mat_ground_shared: ShaderMaterial = null
	var terrain_grid: Node = null
	var flora_scatter: Node = null
	var upscaler_mat: ShaderMaterial = null
	var flat_ground_root: Node = null
	var isle_kernel: Node = null
	var workbench: DummyWorkbench = DummyWorkbench.new()
	var isle_mode_active: bool = true

	var cam_pitch_deg: float = -28.5
	var cam_yaw_deg: float = 0.0
	var cam_base_yaw_deg: float = 0.0
	var cam_desired_target_pos: Vector3 = Vector3.ZERO
	var cam_target_pos: Vector3 = Vector3.ZERO
	var solar_hour: float = 11.5
	var last_visual_render_hour: float = 11.5
	var perf_tier: String = "quality"

	func setup_host() -> void:
		size = Vector2(1320.0, 828.0)
		catalog = ValleyCatalog.new()
		catalog.load_all()

		sub_viewport = SubViewport.new()
		sub_viewport.name = "HeritageSubViewport"
		sub_viewport.size = Vector2i(442, 278)
		sub_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		add_child(sub_viewport)

		pixel_cam = Camera3D.new()
		pixel_cam.name = "HeritagePixelCam"
		pixel_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
		pixel_cam.size = 17.375
		pixel_cam.position = Vector3(0.0, 14.0, 24.0)
		pixel_cam.rotation_degrees = Vector3(cam_pitch_deg, cam_yaw_deg, 0.0)
		pixel_cam.current = true
		sub_viewport.add_child(pixel_cam)

		sun_light = DirectionalLight3D.new()
		sun_light.name = "HeritageSun"
		sun_light.rotation_degrees = Vector3(-42.0, 28.0, 0.0)
		sub_viewport.add_child(sun_light)

		scene_loader = ValleySceneLoader.new()
		scene_loader.name = "HeritageSceneLoader"
		scene_loader.setup(catalog)
		sub_viewport.add_child(scene_loader)

		weather_system = ValleyWeatherSystem.new()
		weather_system.name = "HeritageWeather"
		weather_system.setup()
		sub_viewport.add_child(weather_system)

		nature = ValleyNatureScript.new()
		nature.name = "HeritageNature"
		sub_viewport.add_child(nature)
		nature.setup(self)

	func set_solar_hour(h: float) -> void:
		solar_hour = fposmod(h, 24.0)
		last_visual_render_hour = solar_hour

	func apply_visual_render_hour(h: float) -> void:
		last_visual_render_hour = fposmod(h, 24.0)

	func get_effective_render_hour() -> float:
		return last_visual_render_hour

	func set_performance_tier(mode_id: String) -> void:
		perf_tier = mode_id

	func effective_ortho_size(zoom_scale: float) -> float:
		return 17.375 * zoom_scale

	func _snap_camera_to_texel_grid() -> void:
		cam_target_pos = cam_desired_target_pos
		if pixel_cam != null:
			var yaw_r := deg_to_rad(cam_yaw_deg)
			var pitch_r := deg_to_rad(cam_pitch_deg)
			var dist := 28.0
			var back := Vector3(sin(yaw_r) * cos(pitch_r), -sin(pitch_r), cos(yaw_r) * cos(pitch_r))
			pixel_cam.position = cam_target_pos + back * dist
			pixel_cam.rotation_degrees = Vector3(cam_pitch_deg, cam_yaw_deg, 0.0)

	func sub_vp_to_screen(p: Vector2) -> Vector2:
		var sx := size.x / 442.0
		var sy := size.y / 278.0
		return Vector2(p.x * sx, p.y * sy)

	func screen_to_sub_vp(p: Vector2) -> Vector2:
		var sx := 442.0 / maxf(1.0, size.x)
		var sy := 278.0 / maxf(1.0, size.y)
		return Vector2(p.x * sx, p.y * sy)

	func _world_to_screen(wp: Vector3) -> Vector2:
		if pixel_cam != null:
			return sub_vp_to_screen(pixel_cam.unproject_position(wp))
		return size * 0.5

	func _sync_weather_and_lighting() -> void:
		pass

	func sync_atmosphere_uniforms(_override_hour: float = -1.0) -> void:
		pass

	func cleanup_host() -> void:
		if scene_loader != null and is_instance_valid(scene_loader):
			if scene_loader.has_method("_cancel_and_drain_hydration_tasks"):
				scene_loader.call("_cancel_and_drain_hydration_tasks")
			if scene_loader.has_method("_layout_bubbles"):
				var lb := Callable(scene_loader, "_layout_bubbles")
				if RenderingServer.frame_pre_draw.is_connected(lb):
					RenderingServer.frame_pre_draw.disconnect(lb)
			if scene_loader.has_method("clear_multimesh_batches"):
				scene_loader.call("clear_multimesh_batches", false)


func _assert(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		_failures.append(msg)
		printerr("  [FAIL] %s" % msg)


func _img_hash(tex: Texture2D) -> String:
	if tex == null:
		return ""
	var img := tex.get_image()
	if img == null or img.is_empty():
		return ""
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	return img.get_data().hex_encode().sha256_text()


func _count_pure_black_px(img: Image) -> int:
	if img == null or img.is_empty():
		return -1
	var copy := img.duplicate() as Image
	if copy.get_format() != Image.FORMAT_RGBA8:
		copy.convert(Image.FORMAT_RGBA8)
	var raw := copy.get_data()
	var n := raw.size()
	var cnt := 0
	var i := 0
	while i + 3 < n:
		if raw[i + 3] > 0 and raw[i] == 0 and raw[i + 1] == 0 and raw[i + 2] == 0:
			cnt += 1
		i += 4
	return cnt


func _count_opaque_px(img: Image) -> int:
	if img == null or img.is_empty():
		return 0
	var copy := img.duplicate() as Image
	if copy.get_format() != Image.FORMAT_RGBA8:
		copy.convert(Image.FORMAT_RGBA8)
	var raw := copy.get_data()
	var n := raw.size()
	var cnt := 0
	var i := 0
	while i + 3 < n:
		if raw[i + 3] > 0:
			cnt += 1
		i += 4
	return cnt


func _assert_all_7_poses_zero_black(kernel: Node, label: String) -> void:
	# Runtime recipes initially register only the front portrait. Resolve the other
	# directions on a copy so the audit never populates the live actor's cache.
	var registry: ValleyCharacterRegistry = kernel.game.scene_loader.character_registry
	var record := registry.get_character_record("isle_player_live", false)
	var actor: ValleyResidentActor = kernel.player_actor
	var live: Dictionary = record.get("textures", {})
	_assert(actor.tex_front != null and actor.tex_front == live.get("front"), "%s: live portrait matches registered player" % label)
	var resolved := registry.ensure_record_poses(record.duplicate(false))
	var pose_map: Dictionary = resolved.get("textures", {})
	_assert(_img_hash(actor.tex_front) == _img_hash(pose_map.get("front")), "%s: baked poses match current appearance" % label)
	var bad_poses: Array[String] = []
	for pk in ["front", "back", "sit", "side_right", "side_left", "diag_right", "diag_left"]:
		# Check the resident's bound textures too, including any eagerly loaded directions.
		var bound := actor.get("tex_" + pk) as Texture2D
		if bound == null and (pk in ["front", "back", "sit"] or live.has(pk) and live[pk] != null):
			bad_poses.append("actor.%s=null" % pk)
		elif bound != null and _count_pure_black_px(bound.get_image()) != 0:
			bad_poses.append("actor.%s=black" % pk)
		var t: Texture2D = pose_map.get(pk) as Texture2D
		if t == null:
			bad_poses.append("%s=null" % pk)
			continue
		var img := t.get_image()
		var pb := _count_pure_black_px(img)
		if pb != 0:
			bad_poses.append("%s=%d_black" % [pk, pb])
	_assert(bad_poses.is_empty(), "%s: all 7 pose textures non-null & 0 pure-black px (issues=%s)" % [label, str(bad_poses)])


func _wav_has_audible_pcm(wav: AudioStreamWAV) -> bool:
	if wav == null:
		return false
	var data := wav.data
	if data.size() < 64:
		return false
	var peak := 0
	var i := 0
	while i + 1 < data.size():
		var lo := int(data[i])
		var hi := int(data[i + 1])
		var sample := lo | (hi << 8)
		if sample >= 32768:
			sample -= 65536
		var mag := absi(sample)
		if mag > peak:
			peak = mag
		i += 2
	return peak > 16


func _has_box_mesh_recursive(node: Node) -> bool:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh is BoxMesh:
			return true
	for ch in node.get_children():
		if _has_box_mesh_recursive(ch):
			return true
	return false


func _count_mesh_instances(node: Node) -> int:
	if node == null:
		return 0
	var c := 1 if (node is MeshInstance3D and (node as MeshInstance3D).mesh != null) else 0
	for ch in node.get_children():
		c += _count_mesh_instances(ch)
	return c


func _find_slot_with_item(pockets: Variant, item_id: String) -> int:
	for i in range(int(pockets.capacity)):
		var sd: Dictionary = pockets.get_slot(i) as Dictionary
		if String(sd.get("id", "")) == item_id:
			return i
	return -1


func _find_clean_grass_patch(tile_map: IsleTileMapScript, near_cell: Vector2i, need_w: int, need_h: int, avoid_cell: Vector2i, world_props: Variant = null) -> Vector2i:
	for rad in range(2, 26):
		for dz in range(-rad, rad + 1):
			for dx in range(-rad, rad + 1):
				if absi(dx) != rad and absi(dz) != rad:
					continue
				var cx := near_cell.x + dx
				var cz := near_cell.y + dz
				if not tile_map.in_bounds(cx, cz) or not tile_map.in_bounds(cx + need_w - 1, cz + need_h - 1):
					continue
				if Rect2i(cx, cz, need_w, need_h).has_point(avoid_cell):
					continue
				if not tile_map.can_place_footprint(cx, cz, need_w, need_h, true, false):
					continue
				var all_grass_l1 := true
				for oz in range(need_h):
					for ox in range(need_w):
						if tile_map.get_ground(cx + ox, cz + oz) != IsleTileMapScript.Ground.GRASS or tile_map.get_height(cx + ox, cz + oz) != 1:
							all_grass_l1 = false
							break
					if not all_grass_l1:
						break
				if not all_grass_l1:
					continue
				if world_props != null and world_props.has_method("get_nearest_npc"):
					var wp_c := tile_map.cell_center_world(cx, cz)
					var near_npc: Dictionary = world_props.call("get_nearest_npc", wp_c, 3.0) as Dictionary
					if not near_npc.is_empty():
						continue
				# Also require at least 1 walkable adjacent tile around the patch for interaction resolution
				var has_adj := false
				for ad in [Vector2i(0, need_h), Vector2i(0, -1), Vector2i(-1, 0), Vector2i(need_w, 0)]:
					var ac := Vector2i(cx + ad.x, cz + ad.y)
					if tile_map.in_bounds(ac.x, ac.y) and tile_map.get_walkable_land(ac.x, ac.y) and tile_map.get_height(ac.x, ac.y) == 1:
						has_adj = true
						break
				if has_adj:
					return Vector2i(cx, cz)
	return Vector2i(-1, -1)


func _write_warm_png(path: String, col_a: Color, col_b: Color) -> bool:
	var img := Image.create(64, 40, false, Image.FORMAT_RGBA8)
	for y in range(40):
		for x in range(64):
			var c := col_a.lerp(col_b, float(x + y) / 104.0)
			img.set_pixel(x, y, c)
	return img.save_png(path) == OK


func _rm_tree(dir_path: String) -> void:
	if dir_path.is_empty():
		return
	var da := DirAccess.open(dir_path)
	if da == null:
		return
	da.list_dir_begin()
	var fn := da.get_next()
	while not fn.is_empty():
		if fn != "." and fn != "..":
			var full := dir_path.path_join(fn)
			if da.current_is_dir():
				_rm_tree(full)
			else:
				DirAccess.remove_absolute(full)
		fn = da.get_next()
	da.list_dir_end()
	DirAccess.remove_absolute(dir_path)


func _set_ctrl_res(ctrl: Control, res: Vector2i) -> void:
	ctrl.set_anchors_preset(Control.PRESET_TOP_LEFT)
	ctrl.position = Vector2.ZERO
	ctrl.size = Vector2(float(res.x), float(res.y))


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	print("=== MaiValley M9 Archive Heritage Polish (Wave 1 + Wave 2) Verification Suite ===")
	var base_tmp := OS.get_environment("TMPDIR")
	if base_tmp.is_empty():
		base_tmp = "/tmp"
	_tmp_root = base_tmp.trim_suffix("/").path_join("maivalley_m9_heritage_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	var mk_err := DirAccess.make_dir_recursive_absolute(_tmp_root)
	_assert(mk_err == OK, "Created isolated TMPDIR save directory cleanly")

	var host := HeritageGameHost.new()
	host.name = "HeritageGameHost"
	root.add_child(host)
	host.setup_host()

	var kernel := IsleKernelScript.new()
	kernel.name = "IsleKernelMain"
	host.add_child(kernel)
	host.isle_kernel = kernel
	var fixed_utc := 1781494200
	var boot_res: Dictionary = kernel.boot(
		host,
		PackedStringArray(["--isle", "--isle-slot=m9_main", "--isle-seed=20260909", "--isle-skip-onboarding", "--isle-sim-utc=%d" % fixed_utc, "--no-resident-gateway"]),
		_tmp_root
	)
	_assert(bool(boot_res.get("ok", false)), "Main IsleKernel booted cleanly on isolated TMPDIR with real ValleyCatalog")
	if not bool(boot_res.get("ok", false)):
		_finish(host)
		return

	# Ensure deterministic midday clock (2026-06-15 11:30 local UTC+8) so clock invariance assertions are exact
	kernel.clock.timezone_offset_sec = 28800
	kernel.clock.sim_now_utc_override = fixed_utc
	await process_frame

	# Run all 6 verification suites
	await _test_section_1_live_outfit_hats_designs(kernel)
	await _test_section_2_studio_and_onboarding(host, kernel)
	await _test_section_3_camera_lighting_pose_album(kernel)
	await _test_section_4_atmosphere_shaders_fauna_water_audio_rugs(host, kernel)
	await _test_section_5_curtains_models_outdoor_decor_villagers(host, kernel)
	await _test_section_6_almanac_critterpedia_phone_tri_res(kernel)

	_finish(host)


# ==============================================================================
# 1. Live Player Outfit, Festival Hat & Custom Design Baking
# ==============================================================================
func _test_section_1_live_outfit_hats_designs(kernel: Node) -> void:
	print("-- [1/6] Live Player Outfit, Festival Hats & Custom Design Baking --")
	_assert(kernel.player_actor != null and kernel.player_actor.tex_front != null, "1.1 Player actor booted with non-null tex_front")
	_assert(kernel.ui_root.passport_modal.live_portrait_tex == kernel.player_actor.tex_front, "1.2 Initial passport_modal.live_portrait_tex synced to player_actor.tex_front")
	_assert(kernel.ui_root.nook_phone.live_portrait_tex == kernel.player_actor.tex_front, "1.3 Initial nook_phone.live_portrait_tex synced to player_actor.tex_front")
	_assert_all_7_poses_zero_black(kernel, "1.4 Initial player avatar")

	# Equip a different wardrobe outfit via _on_wardrobe_apply
	var h_before_wardrobe := _img_hash(kernel.player_actor.tex_front)
	var cur_outfit := String(kernel.closet.equipped.get("outfit", ""))
	var next_outfit := "coat_post" if cur_outfit != "coat_post" else "tee_stripe"
	kernel._on_wardrobe_apply({"outfit": next_outfit, "hat": "cap_casual"}, {"outfit": 0, "hat": 0})
	var h_after_wardrobe := _img_hash(kernel.player_actor.tex_front)
	_assert(not h_before_wardrobe.is_empty() and not h_after_wardrobe.is_empty() and h_before_wardrobe != h_after_wardrobe, "1.5 _on_wardrobe_apply measurably changed player_actor.tex_front pixel bytes")
	_assert(kernel.ui_root.passport_modal.live_portrait_tex == kernel.player_actor.tex_front, "1.6 After wardrobe apply: passport_modal.live_portrait_tex == player_actor.tex_front")
	_assert(kernel.ui_root.nook_phone.live_portrait_tex == kernel.player_actor.tex_front, "1.7 After wardrobe apply: nook_phone.live_portrait_tex == player_actor.tex_front")
	_assert_all_7_poses_zero_black(kernel, "1.8 After wardrobe apply")

	# M8 Festival Hats: hat_bopper_star, hat_nye_silk_top, hat_lion_dance_hood
	var prev_hat_hash := _img_hash(kernel.player_actor.tex_front)
	for hat_id in ["hat_bopper_star", "hat_nye_silk_top", "hat_lion_dance_hood"]:
		var add_r: Dictionary = kernel.pockets.add_item(hat_id, 1) as Dictionary
		_assert(bool(add_r.get("ok", false)), "1.9 Added festival hat '%s' into pockets" % hat_id)
		var slot_idx := _find_slot_with_item(kernel.pockets, hat_id)
		_assert(slot_idx >= 0, "1.10 Located pocket slot for '%s'" % hat_id)
		kernel._on_pocket_action("wear_garment", slot_idx, {})
		var after_hat_hash := _img_hash(kernel.player_actor.tex_front)
		_assert(String(kernel.closet.equipped.get("hat", "")) == hat_id, "1.11 Festival hat '%s' equipped into closet" % hat_id)
		_assert(kernel.closet.owns(hat_id, 0), "1.12 Festival hat '%s' registered as owned in closet" % hat_id)
		_assert(kernel.pockets.count_item(hat_id) == 0, "1.13 Festival hat '%s' consumed from pockets upon wearing" % hat_id)
		_assert(after_hat_hash != prev_hat_hash and not after_hat_hash.is_empty(), "1.14 Festival hat '%s' measurably changed player_actor.tex_front bytes" % hat_id)
		_assert(kernel.ui_root.passport_modal.live_portrait_tex == kernel.player_actor.tex_front, "1.15 Festival hat '%s' synced passport live portrait" % hat_id)
		_assert_all_7_poses_zero_black(kernel, "1.16 Festival hat '%s'" % hat_id)
		prev_hat_hash = after_hat_hash

	# Custom Pixel Design baking onto chest emblem
	var des_px := PackedInt32Array()
	des_px.resize(256)
	for py in range(16):
		for px in range(16):
			var idx_c := 10 if ((px + py) % 2 == 0) else 6
			if px >= 5 and px <= 10 and py >= 5 and py <= 10:
				idx_c = 2
			des_px[py * 16 + px] = idx_c
	kernel._on_design_saved("m9_chest_emblem", "s16", "山谷星徽", des_px)
	_assert(not kernel.designs.get_slot_by_id("m9_chest_emblem").is_empty(), "1.17 Saved custom 16x16 pixel design 'm9_chest_emblem'")

	# First bake plain canvas_tee (no worn design) to prove chest emblem pixels truly change tex_front
	kernel.closet.grant_garment("canvas_tee", 0)
	kernel._on_wardrobe_apply({"outfit": "canvas_tee"}, {"outfit": 0})
	kernel.ui_root.design_modal.setup(kernel.designs, kernel.closet)
	var h_plain_tee := _img_hash(kernel.player_actor.tex_front)

	kernel._on_design_wear("m9_chest_emblem")
	var h_design_tee := _img_hash(kernel.player_actor.tex_front)
	_assert(String(kernel.closet.worn_design.get("outfit", "")) == "m9_chest_emblem", "1.18 _on_design_wear recorded worn_design['outfit'] == 'm9_chest_emblem'")
	_assert(h_design_tee != h_plain_tee and not h_design_tee.is_empty(), "1.19 Wearing custom design measurably baked chest emblem pixels onto player_actor.tex_front")
	_assert_all_7_poses_zero_black(kernel, "1.20 Custom design chest emblem")

	# Validate BOTH (a) default fast-path 3D voxel styles[out_id].ugc AND (b) opt-in legacy 2D styles[out_id].pixels
	var composed_fast: Dictionary = kernel.closet.apply_to_recipe(kernel._get_player_base_recipe(), kernel.designs)
	var out_id := ValleyCharacterWardrobeScript.item(composed_fast, "outfit")
	var fast_styles: Dictionary = composed_fast.get("styles", {}) as Dictionary
	var st_fast: Dictionary = fast_styles.get(out_id, {}) as Dictionary
	var ugc_d: Variant = st_fast.get("ugc", null)
	_assert(
		out_id == "canvas_tee"
		and ugc_d is Dictionary
		and String((ugc_d as Dictionary).get("kind", "")) == "s16"
		and String((ugc_d as Dictionary).get("px", "")).length() == 256
		and not st_fast.has("pixels"),
		"1.20b Default apply_to_recipe fast path populates styles['%s'].ugc on live canvas_tee and skips legacy pixels" % out_id
	)
	var composed: Dictionary = kernel.closet.apply_to_recipe(kernel._get_player_base_recipe(), kernel.designs, true)
	var styles_d: Dictionary = composed.get("styles", {}) as Dictionary
	var st_out: Dictionary = styles_d.get(out_id, {}) as Dictionary
	var px_poses: Variant = st_out.get("pixels", null)
	_assert(px_poses is Dictionary and (px_poses as Dictionary).has("front"), "1.21 Composed recipe styles['%s'].pixels is a Dictionary with 'front' pose" % out_id)
	var valid_px_entries := true
	var front_px_count := 0
	if px_poses is Dictionary:
		var front_map: Variant = (px_poses as Dictionary).get("front", null)
		if front_map is Dictionary:
			front_px_count = (front_map as Dictionary).size()
			for k_v in (front_map as Dictionary).keys():
				var ks := String(k_v)
				var hv := String((front_map as Dictionary)[k_v])
				if not ks.is_valid_int():
					valid_px_entries = false
					break
				var flat_i := int(ks)
				var fx := flat_i % ValleyCharacterInkScript.SIZE.x
				var fy := flat_i / ValleyCharacterInkScript.SIZE.x
				if fx < 0 or fx >= ValleyCharacterInkScript.SIZE.x or fy < 0 or fy >= ValleyCharacterInkScript.SIZE.y:
					valid_px_entries = false
					break
				if not ValleyCharacterInkScript.is_rgb(hv):
					valid_px_entries = false
					break
		else:
			valid_px_entries = false
	_assert(valid_px_entries and front_px_count >= 48, "1.22 styles['%s'].pixels['front'] contains %d valid {str(x + y*48): hex} entries" % [out_id, front_px_count])


# ==============================================================================
# 2. ValleyCharacterStudio + Boarding-Pass Onboarding
# ==============================================================================
func _test_section_2_studio_and_onboarding(host: HeritageGameHost, kernel: Node) -> void:
	print("-- [2/6] ValleyCharacterStudio & Boarding-Pass Onboarding --")
	_assert(kernel.ui_root.character_studio != null, "2.1 IsleUiRoot mounted ValleyCharacterStudio")
	kernel.ui_root.studio_open_requested.emit("tailor")
	_assert(kernel.ui_root.character_studio.visible == true, "2.2 studio_open_requested('tailor') opens character_studio")

	var h_pre_studio := _img_hash(kernel.player_actor.tex_front)
	_assert(kernel.db.get_player_presets().size() == 1 and String((kernel.db.get_player_presets()[0] as Dictionary).get("name", "")) == "麦麦", "2.2b Only single starter character 麦麦 exists in player_presets (zero dev showcase presets)")
	var mod_recipe := IsleOnboardingScript.get_preset_base_recipe("clover")
	mod_recipe["hair"] = 4
	mod_recipe["hair_color"] = 3
	mod_recipe["eyes"] = 2
	mod_recipe["skin"] = 1
	mod_recipe["mouth"] = 1
	kernel.ui_root.studio_applied.emit(mod_recipe, "星禾")
	var h_post_studio := _img_hash(kernel.player_actor.tex_front)

	_assert(kernel.onboarding.player_name == "星禾", "2.3 studio_applied persisted onboarding.player_name == '星禾'")
	_assert(not kernel.onboarding.player_recipe.is_empty() and int(kernel.onboarding.player_recipe.get("hair", -1)) == 4 and int(kernel.onboarding.player_recipe.get("hair_color", -1)) == 3, "2.4 studio_applied persisted modified onboarding.player_recipe")
	_assert(h_post_studio != h_pre_studio and not h_post_studio.is_empty(), "2.5 studio_applied updated player_actor.tex_front pixels")
	_assert(kernel.ui_root.passport_modal.live_portrait_tex == kernel.player_actor.tex_front, "2.6 studio_applied synced passport live portrait")
	_assert_all_7_poses_zero_black(kernel, "2.7 After character studio apply")
	kernel.ui_root.close_all_modals()

	# Cold save/reload proof: clone persisted m9_main/isle.json to m9_main_reload so main kernel keeps exclusive generation ownership!
	var src_save := _tmp_root.path_join("m9_main").path_join("isle.json")
	var rel_dir := _tmp_root.path_join("m9_main_reload")
	DirAccess.make_dir_recursive_absolute(rel_dir)
	var dst_save := rel_dir.path_join("isle.json")
	var raw_save := FileAccess.get_file_as_string(src_save)
	var fa_copy := FileAccess.open(dst_save, FileAccess.WRITE)
	if fa_copy != null:
		fa_copy.store_string(raw_save)
		fa_copy.close()
	var k_reload := IsleKernelScript.new()
	k_reload.name = "IsleKernelReload"
	root.add_child(k_reload)
	var br_rel: Dictionary = k_reload.boot(
		null,
		PackedStringArray(["--isle", "--isle-slot=m9_main_reload", "--isle-sim-utc=1781494200", "--no-resident-gateway"]),
		_tmp_root
	)
	_assert(bool(br_rel.get("ok", false)), "2.8 Cold reload of m9_main slot succeeded")
	_assert(k_reload.onboarding.player_name == "星禾", "2.9 Cold reload preserved onboarding.player_name == '星禾'")
	_assert(int(k_reload.onboarding.player_recipe.get("hair", -1)) == 4 and int(k_reload.onboarding.player_recipe.get("hair_color", -1)) == 3, "2.10 Cold reload preserved onboarding.player_recipe hair/hair_color")
	var h_reload := _img_hash(k_reload.player_actor.tex_front)
	_assert(h_reload == h_post_studio and not h_reload.is_empty(), "2.11 Cold reload reproduced identical player_actor.tex_front pixels")
	k_reload.queue_free()
	await process_frame

	# Fresh checkin save test (without --isle-skip-onboarding)
	var k_chk := IsleKernelScript.new()
	k_chk.name = "IsleKernelCheckin"
	root.add_child(k_chk)
	var br_chk: Dictionary = k_chk.boot(
		null,
		PackedStringArray(["--isle", "--isle-slot=m9_fresh_checkin", "--isle-seed=20261024", "--no-resident-gateway"]),
		_tmp_root
	)
	_assert(bool(br_chk.get("ok", false)) and k_chk.onboarding.phase == IsleOnboardingScript.PHASE_CHECKIN, "2.12 Fresh checkin save boots in PHASE_CHECKIN")
	_assert(k_chk.ui_root.onboarding_ui.visible == true, "2.13 Fresh checkin automatically opens onboarding_ui")

	k_chk.ui_root.onboarding_ui.chosen_birth_month = 10
	k_chk.ui_root.onboarding_ui.chosen_birth_day = 24
	k_chk.ui_root.studio_open_requested.emit("onboarding")
	_assert(k_chk.ui_root.character_studio.visible == true, "2.14 studio_open_requested('onboarding') opens studio during checkin")
	var custom_chk_rec := IsleOnboardingScript.get_preset_base_recipe("clover")
	custom_chk_rec["hair"] = 5
	custom_chk_rec["hair_color"] = 4
	custom_chk_rec["eyes"] = 1
	k_chk.ui_root.studio_applied.emit(custom_chk_rec, "林溪")
	_assert(k_chk.ui_root.onboarding_ui.custom_player_preview_tex != null, "2.15 Onboarding studio apply populated custom_player_preview_tex")
	_assert(int(k_chk.ui_root.onboarding_ui.custom_player_recipe.get("hair", -1)) == 5, "2.16 Onboarding studio apply stored custom_player_recipe")

	k_chk._on_checkin_completed("林溪", "clover", "south", 2)
	_assert(k_chk.onboarding.phase == IsleOnboardingScript.PHASE_LANDED_DOCK, "2.17 _on_checkin_completed transitioned to PHASE_LANDED_DOCK")
	_assert(k_chk.onboarding.birth_month == 10 and k_chk.onboarding.birth_day == 24, "2.18 _on_checkin_completed persisted birth_month=10, birth_day=24")
	_assert(k_chk.onboarding.player_name == "林溪" and k_chk.onboarding.hemisphere == "south" and k_chk.onboarding.layout_index == 2, "2.19 _on_checkin_completed persisted name, hemisphere & layout")
	_assert(int(k_chk.onboarding.player_recipe.get("hair", -1)) == 5 and int(k_chk.onboarding.player_recipe.get("hair_color", -1)) == 4, "2.20 _on_checkin_completed preserved custom studio player_recipe")
	k_chk.queue_free()
	await process_frame

	# Cold reload fresh checkin slot to confirm disk persistence of birthday & recipe
	var k_chk_rel := IsleKernelScript.new()
	k_chk_rel.name = "IsleKernelCheckinReload"
	root.add_child(k_chk_rel)
	var br_cr: Dictionary = k_chk_rel.boot(
		null,
		PackedStringArray(["--isle", "--isle-slot=m9_fresh_checkin", "--no-resident-gateway"]),
		_tmp_root
	)
	_assert(bool(br_cr.get("ok", false)) and k_chk_rel.onboarding.birth_month == 10 and k_chk_rel.onboarding.birth_day == 24, "2.21 Cold reload of checkin save preserved birth_month=10, birth_day=24")
	_assert(int(k_chk_rel.onboarding.player_recipe.get("hair", -1)) == 5, "2.22 Cold reload of checkin save preserved custom player_recipe")
	k_chk_rel.queue_free()
	await process_frame
	_assert(is_instance_valid(host), "2.23 Main host remained valid after sub-kernel reload tests")

	# P1-1 Regression: malformed player_recipe & Feb 31 date rejected by validate_state(), and begin_isle_player never crashes!
	var bad_onb := IsleOnboardingScript.new()
	bad_onb.from_dict({"phase": "checkin", "player_name": "麦麦", "player_recipe": {"version": 99}, "birth_month": 2, "birth_day": 31})
	var bad_errs := bad_onb.validate_state()
	_assert(bad_errs.has("invalid_onboarding_player_recipe") and bad_errs.has("invalid_onboarding_birth_date"), "2.24 Malformed player_recipe and Feb 31 rejected by IsleOnboarding.validate_state() (%s)" % str(bad_errs))
	kernel.ui_root.character_studio.begin_isle_player(null, {"version": 99}, "")
	_assert(not kernel.ui_root.character_studio.recipe.is_empty() and kernel.ui_root.character_studio.original_name == "麦麦", "2.25 CharacterStudio.begin_isle_player safely falls back on malformed recipe & empty name")
	kernel.ui_root.close_character_studio()


# ==============================================================================
# 3. Camera Studio Framing Unlock, Non-Mutating 3D Lighting Preview, Pose & Album
# ==============================================================================
func _test_section_3_camera_lighting_pose_album(kernel: Node) -> void:
	print("-- [3/6] Camera Framing Unlock, Non-Mutating 3D Lighting Preview, Pose & Photo Album --")
	kernel.ui_root.close_all_modals()
	kernel._process(0.05)
	_assert(not kernel.player_controller.input_blocked and not kernel.player_controller.camera_framing_only, "3.1 Resting state: input_blocked=false & camera_framing_only=false")

	kernel.ui_root.open_camera_mode()
	kernel._process(0.05)
	_assert(kernel.ui_root.camera_mode.is_open == true, "3.2 open_camera_mode() opened Camera Studio")
	_assert(kernel.player_controller.input_blocked == true and kernel.player_controller.camera_framing_only == true, "3.3 Camera Studio sets input_blocked=true AND camera_framing_only=true")

	# Non-mutating 3D lighting preview across presets 0..3
	var real_hour_before: float = kernel.clock.get_hour_float()
	var real_unix_before: int = kernel.clock.get_local_unix_sec()
	var expected_hours: Array[float] = [
		float(ValleyLightingPreviewScript.PRESETS["dawn"]),
		float(ValleyLightingPreviewScript.PRESETS["day"]),
		float(ValleyLightingPreviewScript.PRESETS["dusk"]),
		float(ValleyLightingPreviewScript.PRESETS["night"]),
	]
	for pi in range(4):
		kernel.ui_root.camera_lighting_preview_requested.emit(pi)
		_assert(bool(kernel.lighting_preview.is_active()) == true, "3.4.%d Preset %d activates kernel.lighting_preview" % [pi, pi])
		var eff_h: float = kernel._get_effective_isle_render_hour()
		_assert(absf(eff_h - expected_hours[pi]) < 0.01, "3.5.%d Preset %d effective render hour %.2f matches expected %.2f" % [pi, pi, eff_h, expected_hours[pi]])
		_assert(is_equal_approx(kernel.clock.get_hour_float(), real_hour_before) and kernel.clock.get_local_unix_sec() == real_unix_before, "3.6.%d Preset %d does NOT mutate IsleClock" % [pi, pi])

	# Close camera mode -> lighting preview clears & real hour restored
	kernel.ui_root.camera_mode.close_mode()
	kernel._process(0.05)
	_assert(not bool(kernel.lighting_preview.is_active()), "3.7 Closing camera mode clears lighting_preview")
	_assert(absf(kernel._get_effective_isle_render_hour() - real_hour_before) < 0.01, "3.8 Closing camera mode restores real solar render hour")
	_assert(not kernel.player_controller.camera_framing_only and not kernel.player_controller.input_blocked, "3.9 Closing camera mode clears camera_framing_only & input_blocked")

	# Camera pose near plaza NPCs
	var po: Vector2i = kernel.tile_map.get_plaza_origin()
	kernel.teleport_player_to_cell(Vector2i(po.x + 3, po.y + 4))
	kernel.world_props.sync_active_props(IsleTileMapScript.cell_to_acre(po.x + 3, po.y + 4), 1, true)
	kernel.player_actor.clear_pixel_bubble()
	var nearby_npcs: Array[ValleyResidentActor] = []
	var ppos: Vector3 = kernel.player_actor.current_anchor_pos
	for nid_k in kernel.world_props._npc_actors.keys():
		var na: ValleyResidentActor = kernel.world_props._npc_actors[nid_k] as ValleyResidentActor
		if na != null and is_instance_valid(na):
			na.clear_pixel_bubble()
			if Vector2(na.current_anchor_pos.x - ppos.x, na.current_anchor_pos.z - ppos.z).length() <= 11.5:
				nearby_npcs.append(na)
	_assert(not nearby_npcs.is_empty(), "3.10 Found %d plaza NPC(s) within 11.5m pose radius" % nearby_npcs.size())

	kernel.ui_root.open_camera_mode()
	kernel.ui_root.camera_pose_requested.emit()
	_assert(kernel.player_actor.bubble_mi != null and kernel.player_actor.bubble_mi.visible, "3.11 camera_pose_requested displays player happy bubble")
	var all_npcs_posed := true
	for na in nearby_npcs:
		if na.bubble_mi == null or not na.bubble_mi.visible:
			all_npcs_posed = false
			break
		var ttl_v: Variant = na.get("_standing_facing_ttl")
		if ttl_v == null or float(ttl_v) <= 0.0:
			all_npcs_posed = false
			break
	_assert(all_npcs_posed and not nearby_npcs.is_empty(), "3.12 camera_pose_requested turned nearby plaza NPCs toward camera with active sparkle bubbles")
	kernel.ui_root.camera_mode.close_mode()

	# Corkboard Photo Album: 3 synthetic warm-palette PNGs, pagination, lightbox, delete, tri-res audit
	var photos_dir := _tmp_root.path_join("album_photos")
	DirAccess.make_dir_recursive_absolute(photos_dir)
	var p1 := photos_dir.path_join("photo_1760000100_100001.png")
	var p2 := photos_dir.path_join("photo_1760000200_100002.png")
	var p3 := photos_dir.path_join("photo_1760000300_100003.png")
	_assert(_write_warm_png(p1, Color("#F2DEC0"), Color("#8AC6C2")), "3.13 Wrote synthetic warm PNG #1")
	_assert(_write_warm_png(p2, Color("#F5C8A8"), Color("#D98258")), "3.14 Wrote synthetic warm PNG #2")
	_assert(_write_warm_png(p3, Color("#E8DFC8"), Color("#8EB892")), "3.15 Wrote synthetic warm PNG #3")

	var album: IslePhotoAlbumModalScript = kernel.ui_root.photo_album_modal
	album.photos_dir_override = photos_dir
	kernel.ui_root.open_photo_album()
	_assert(album.is_open and album._photos.size() == 3, "3.16 Photo album loaded all 3 synthetic PNGs")
	_assert(String(album._photos[0]["filename"]) == "photo_1760000300_100003.png", "3.17 Photo album sorted photos newest-first")

	# Responsive thumbnail grid pagination test at compact 540x360 (3x2 = 6 cards per page)
	_set_ctrl_res(album, Vector2i(540, 360))
	album._compute_layout()
	_assert(album._total_pages == 1 and album._card_entries.size() == 3, "3.18 Compact 540x360 3x2 grid fits 3 photos on 1 page (cards=%d)" % album._card_entries.size())
	var extra_paths: Array[String] = []
	for ei in range(4):
		var ep := photos_dir.path_join("photo_17600000%02d_10000%d.png" % [ei + 1, ei + 4])
		_write_warm_png(ep, Color("#E8DFC8"), Color("#8AC6C2"))
		extra_paths.append(ep)
	album.refresh_photos()
	album._compute_layout()
	var pg0_ok := (album._total_pages == 2 and album._card_entries.size() == 6)
	album._page = 1
	album._compute_layout()
	var pg1_ok := (album._card_entries.size() == 1)
	_assert(pg0_ok and pg1_ok, "3.19 Compact 540x360 grid paginates 7 photos into 2 pages (6 on page 0, 1 on page 1)")
	for ep in extra_paths:
		DirAccess.remove_absolute(ep)
	album._page = 0
	album.refresh_photos()
	album._compute_layout()

	# Tri-res audit in BOTH grid mode and lightbox mode
	for res in TRI_RES:
		_set_ctrl_res(album, res)
		album._selected_idx = -1
		var g_aud: Dictionary = album.get_layout_audit()
		_assert(int(g_aud.get("overflow", -1)) == 0 and int(g_aud.get("internal_overlaps", -1)) == 0, "3.20 Photo album grid layout audit clean at %dx%d (%s)" % [res.x, res.y, str(g_aud)])
		album._selected_idx = 0
		var lb_aud: Dictionary = album.get_layout_audit()
		_assert(bool(lb_aud.get("lightbox", false)) and int(lb_aud.get("overflow", -1)) == 0 and int(lb_aud.get("internal_overlaps", -1)) == 0, "3.21 Photo album lightbox layout audit clean at %dx%d (%s)" % [res.x, res.y, str(lb_aud)])

	# Delete 1 photo from lightbox
	album._selected_idx = 0
	album._delete_selected_photo()
	_assert(album._photos.size() == 2 and not FileAccess.file_exists(p3), "3.22 Lightbox delete removed 1 photo from list and disk (remaining=2)")
	album.close_modal()
	await process_frame


# ==============================================================================
# 4. World Atmosphere, Shaders, 2D Fauna, Water FX & Audio Synthesis
# ==============================================================================
func _test_section_4_atmosphere_shaders_fauna_water_audio_rugs(host: HeritageGameHost, kernel: Node) -> void:
	print("-- [4/6] World Atmosphere, Shaders, 2D Fauna, Water FX, Audio & Rugs --")
	# Far-acre weather focus_origin tracking
	var far_pos := Vector3(68.0, 0.0, -52.0)
	kernel.camera_rig.desired_target_pos = far_pos
	kernel.camera_rig.locked_target_pos = far_pos
	kernel._process(0.1)
	var air_focus_v: Variant = host.weather_system.air_mat.get_shader_parameter("focus_origin")
	var air_focus := air_focus_v as Vector3 if air_focus_v is Vector3 else Vector3.ZERO
	_assert(air_focus.distance_to(far_pos) < 0.05 and air_focus.length() > 30.0, "4.1 weather_system.air_mat focus_origin followed far camera target %s (got %s)" % [str(far_pos), str(air_focus)])

	# dive_splash_ring shader parameter contract (inactive -> z=1,w=0; active _splash_ring_t=0.75 -> z=0.25,w=1.0)
	kernel._splash_ring_t = 0.0
	kernel._sync_m5_shaders(false)
	var sr0: Vector4 = kernel.terrain_chunks.mat_water.get_shader_parameter("dive_splash_ring") as Vector4
	_assert(is_equal_approx(sr0.z, 1.0) and is_equal_approx(sr0.w, 0.0), "4.2 dive_splash_ring at _splash_ring_t==0.0 has z==1.0, w==0.0 (got %s)" % str(sr0))

	kernel._splash_ring_pos = Vector3(14.0, -0.22, 22.0)
	kernel._splash_ring_t = 0.75
	kernel._sync_m5_shaders(false)
	var sr1: Vector4 = kernel.terrain_chunks.mat_water.get_shader_parameter("dive_splash_ring") as Vector4
	_assert(is_equal_approx(sr1.z, 0.25) and is_equal_approx(sr1.w, 1.0), "4.3 dive_splash_ring at _splash_ring_t==0.75 has z==0.25, w==1.0 (got %s)" % str(sr1))

	# Also verify real enter_water() sets _splash_ring_t=1.0 and expands monotonically 0 -> 1
	var entry_c := Vector2i(-1, -1)
	for cz in range(IsleTileMapScript.HEIGHT):
		for cx in range(IsleTileMapScript.WIDTH):
			if kernel.sea_field.is_entry_cell(Vector2i(cx, cz)) and kernel.tile_nav.is_walkable(cx, cz):
				entry_c = Vector2i(cx, cz)
				break
		if entry_c.x >= 0:
			break
	if entry_c.x >= 0:
		kernel.closet.grant_garment("wetsuit_stripe", 0)
		kernel.closet.equip_garment("outfit", "wetsuit_stripe", 0)
		kernel.teleport_player_to_cell(entry_c)
		var ew_res: Dictionary = kernel.enter_water()
		_assert(bool(ew_res.get("ok", false)) and is_equal_approx(kernel._splash_ring_t, 1.0), "4.4 Real enter_water() triggered _splash_ring_t == 1.0")
		var sr_start: Vector4 = kernel.terrain_chunks.mat_water.get_shader_parameter("dive_splash_ring") as Vector4
		kernel._tick_m5_outdoor_runtime(0.20, kernel.get_player_cell(), kernel.clock.get_datetime(), false)
		var sr_mid: Vector4 = kernel.terrain_chunks.mat_water.get_shader_parameter("dive_splash_ring") as Vector4
		_assert(sr_start.z < sr_mid.z and is_equal_approx(sr_mid.w, 1.0), "4.5 dive_splash_ring expands monotonically 0 -> 1 (%.3f -> %.3f)" % [sr_start.z, sr_mid.z])
		kernel.force_land_from_swim()
		kernel.closet.equip_garment("outfit", "coat_school", 0)
	else:
		_assert(false, "4.4 Expected at least one walkable beach entry cell for enter_water()")

	# Water ripple ring buffer
	kernel.terrain_chunks._water_ripples.clear()
	kernel.terrain_chunks.push_water_ripple(Vector2(10.0, 12.0), 1.4)
	var rc0 := int(kernel.terrain_chunks.mat_water.get_shader_parameter("player_ripple_count"))
	var rips0: PackedVector4Array = kernel.terrain_chunks.mat_water.get_shader_parameter("player_ripples") as PackedVector4Array
	_assert(rc0 == 1 and rips0.size() >= 1 and is_equal_approx(rips0[0].x, 10.0) and is_equal_approx(rips0[0].y, 12.0) and is_equal_approx(rips0[0].z, 0.0) and is_equal_approx(rips0[0].w, 1.4), "4.6 push_water_ripple activated mat_water player_ripples slot 0 at (10,12) r=1.4")
	kernel.terrain_chunks.tick_water_fx(0.1)
	var rips1: PackedVector4Array = kernel.terrain_chunks.mat_water.get_shader_parameter("player_ripples") as PackedVector4Array
	_assert(rips1[0].z > 0.04 and rips1[0].z < 0.25, "4.7 tick_water_fx(0.1) smoothly aged ripple progress to %.3f" % rips1[0].z)
	kernel.terrain_chunks.tick_water_fx(2.0)
	_assert(int(kernel.terrain_chunks.mat_water.get_shader_parameter("player_ripple_count")) == 0, "4.8 Expired ripple cleared cleanly from player_ripple_count")

	# Fauna & water anchors + 2D sprite ValleyFauna (zero BoxMesh) + 18 fireflies
	var po: Vector2i = kernel.tile_map.get_plaza_origin()
	var center_acre := IsleTileMapScript.cell_to_acre(po.x, po.y)
	var anchors: Dictionary = kernel.world_props.collect_fauna_and_water_anchors(center_acre, 1)
	var blossoms := anchors.get("blossoms", PackedVector3Array()) as PackedVector3Array
	var perches := anchors.get("perches", PackedVector3Array()) as PackedVector3Array
	var bank := anchors.get("bank", PackedVector3Array()) as PackedVector3Array
	var water_pts := anchors.get("water", PackedVector3Array()) as PackedVector3Array
	var crowns := anchors.get("crowns", []) as Array
	var fish_lanes := anchors.get("fish_lanes", []) as Array
	_assert(blossoms.size() > 0 and perches.size() > 0 and water_pts.size() > 0, "4.9 collect_fauna_and_water_anchors returned non-empty blossoms=%d, perches=%d, water=%d" % [blossoms.size(), perches.size(), water_pts.size()])
	_assert(crowns.size() > 0 and fish_lanes.size() > 0, "4.10 collect_fauna_and_water_anchors returned crowns=%d and fish_lanes=%d" % [crowns.size(), fish_lanes.size()])

	# Ensure >= 9 light anchors so ValleyFauna spawns full 18 fireflies, and test ValleyFauna directly
	var fauna_probe := ValleyFaunaScript.new()
	host.sub_viewport.add_child(fauna_probe)
	var test_blossoms := blossoms.duplicate()
	while test_blossoms.size() < 9:
		test_blossoms.append(Vector3(float(test_blossoms.size()) * 2.0, 0.4, 2.0))
	fauna_probe.populate(test_blossoms, perches, bank, water_pts)
	fauna_probe.animate(1.5, 0.0, 0.0, 0.1, false)
	_assert(fauna_probe.butterflies.size() > 0 and fauna_probe.skimmers.size() > 0 and fauna_probe.birds.size() > 0, "4.11 ValleyFauna populated butterflies=%d, skimmers=%d, birds=%d" % [fauna_probe.butterflies.size(), fauna_probe.skimmers.size(), fauna_probe.birds.size()])
	_assert(fauna_probe.sparks.size() == 18, "4.12 ValleyFauna spawned exactly 18 night fireflies (got %d)" % fauna_probe.sparks.size())
	var any_box_mesh := false
	for grp in [fauna_probe.butterflies, fauna_probe.skimmers, fauna_probe.birds]:
		for pair_v in grp:
			var rn := (pair_v as Array)[0] as Node
			if _has_box_mesh_recursive(rn):
				any_box_mesh = true
				break
	_assert(not any_box_mesh, "4.13 ValleyFauna uses 2D sprite billboards with ZERO BoxMesh for butterflies/skimmers/birds")
	fauna_probe.queue_free()

	# All 4 ambient fauna 2-frame sprites (robin, bluebird, sparrow, calico cat, frames 0 & 1) -> 0 pure-black px
	for aid in ["ambient_songbird_robin", "ambient_songbird_bluebird", "ambient_songbird_sparrow", "ambient_calico_cat"]:
		var img0 := IsleCritterSpriteForgeScript.render_ambient_fauna_image(aid, 0)
		var img1 := IsleCritterSpriteForgeScript.render_ambient_fauna_image(aid, 1)
		_assert(img0 != null and img0.get_width() == 32 and img0.get_height() == 32 and _count_opaque_px(img0) > 20, "4.14.%s frame 0 rendered valid 32x32 sprite" % aid)
		_assert(img1 != null and img1.get_width() == 32 and img1.get_height() == 32 and _count_opaque_px(img1) > 20, "4.15.%s frame 1 rendered valid 32x32 sprite" % aid)
		_assert(_count_pure_black_px(img0) == 0 and _count_pure_black_px(img1) == 0, "4.16.%s frames 0 & 1 have 0 opaque pure-black pixels" % aid)
		_assert(img0.get_data() != img1.get_data(), "4.17.%s frames 0 & 1 have distinct 2-frame animation pixels" % aid)

	# Audio synthesis checks
	for ui_sfx in ["confirm", "open", "cancel", "deny"]:
		var wav := ValleyPocketUiTheme._build_sfx_wav(ui_sfx)
		_assert(_wav_has_audible_pcm(wav), "4.18 ValleyPocketUiTheme._build_sfx_wav('%s') produces non-empty audible PCM" % ui_sfx)
	for tb_sfx in ["step_sand", "tool_whoosh"]:
		var twav := ValleyToyboxSfxScript._build_toybox_wav(tb_sfx)
		_assert(_wav_has_audible_pcm(twav), "4.19 ValleyToyboxSfx._build_toybox_wav('%s') produces non-empty audible PCM" % tb_sfx)

	# Verify all rugs in items_core.json map to existing block_catalog.json blocks (0 'in_rug_woven' refs)
	var items_txt := FileAccess.get_file_as_string("res://assets/isle_data/items_core.json")
	_assert(items_txt.find("in_rug_woven") < 0, "4.20 items_core.json has ZERO 'in_rug_woven' references")
	var items_json: Dictionary = JSON.parse_string(items_txt) as Dictionary
	var cat_json: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/catalog/block_catalog.json")) as Dictionary
	var cat_blocks: Dictionary = cat_json.get("blocks", {}) as Dictionary
	var items_dict: Dictionary = items_json.get("items", {}) as Dictionary
	var rug_ids: Array[String] = []
	var missing_rug_blocks: Array[String] = []
	for iid_k in items_dict.keys():
		var iid := String(iid_k)
		var idef := items_dict[iid_k] as Dictionary
		if String(idef.get("place", "")) == "rug" or (idef.get("tags", []) as Array).has("rug"):
			rug_ids.append(iid)
			var bid := String(idef.get("block_id", ""))
			if bid.is_empty() or not cat_blocks.has(bid):
				missing_rug_blocks.append("%s->%s" % [iid, bid])
	_assert(rug_ids.size() >= 6, "4.21 Found %d rug items in items_core.json (>= 6)" % rug_ids.size())
	_assert(missing_rug_blocks.is_empty(), "4.22 All rugs in items_core.json map to existing block_catalog.json blocks (missing=%s)" % str(missing_rug_blocks))
	await process_frame


# ==============================================================================
# 5. Interactive Indoor Curtains, .glb/UGC Models, Outdoor 3D Decor & Villagers
# ==============================================================================
func _seat_villager_via_real_autonomy(kernel: Node, host: HeritageGameHost, test_vid: String, placed_pid: String) -> bool:
	## Drives real IsleVillagerAutonomy.tick() seating (walk_to_seat -> sit_at_socket -> seated)
	## without writing _occupied_seats / _villager_seat directly.
	var placed_ent: Dictionary = kernel.tile_map.placements.get(placed_pid, {}) as Dictionary
	if placed_ent.is_empty():
		return false
	var v_actor: ValleyResidentActor = kernel.world_props.get_npc_actor(test_vid) as ValleyResidentActor
	if v_actor == null or not is_instance_valid(v_actor):
		return false
	var scx := int(placed_ent.get("cx", 0))
	var scz := int(placed_ent.get("cz", 0))
	var seat_center: Vector3 = kernel.tile_map.cell_center_world(scx, scz)
	var seat_info: Dictionary = kernel.autonomy.resolve_free_outdoor_seat(kernel.db, host.catalog, kernel.tile_map, placed_ent, seat_center, test_vid)
	if seat_info.is_empty():
		return false
	var stand_pos: Vector3 = seat_info.get("stand_front_pos", seat_center) as Vector3
	var stand_c := IsleTileMapScript.world_to_cell(stand_pos.x, stand_pos.z)
	if not kernel.tile_nav.is_walkable(stand_c.x, stand_c.y):
		for off in [Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 2), Vector2i(2, 0)]:
			var cand := Vector2i(scx + off.x, scz + off.y)
			if kernel.tile_nav.is_walkable(cand.x, cand.y):
				stand_c = cand
				break
	var start_wp: Vector3 = kernel.tile_map.cell_center_world(stand_c.x, stand_c.y)
	# Keep player clear of the villager during autonomous seating so greeting social mode doesn't interrupt.
	var saved_player_pos: Vector3 = kernel.player_actor.current_anchor_pos
	var po_s: Vector2i = kernel.tile_map.get_plaza_origin()
	var away_c := Vector2i(po_s.x + 10, po_s.y + 10)
	if not kernel.tile_nav.is_walkable(away_c.x, away_c.y) or away_c.distance_to(stand_c) < 6.0:
		away_c = Vector2i(po_s.x - 8, po_s.y - 6)
	if kernel.tile_nav.is_walkable(away_c.x, away_c.y):
		kernel.teleport_player_to_cell(away_c)
	kernel.autonomy.sync_weather_and_time_props(false, 11.5, host.catalog, kernel.world_props, kernel.villagers)
	kernel.autonomy.defer_cabin_duty(test_vid, 180.0)
	if kernel.autonomy.is_partner_in_cabin(test_vid):
		kernel.autonomy.emerge_partner_from_cabin(test_vid, kernel.world_props, 180.0)
	v_actor.end_driven_control()
	v_actor.current_anchor_pos = start_wp
	v_actor.position = start_wp
	var dt_now: Dictionary = kernel.clock.get_datetime()
	var hr_now := int(dt_now.get("hour", 11))
	var dk_now: int = kernel.clock.get_current_day_key()
	# Trigger clean public replan at start_wp so path_wps starts from start_wp (not stale pre-move plaza/cabin path).
	var cl_r: Dictionary = kernel.autonomy.claim(test_vid, "player") as Dictionary
	if bool(cl_r.get("ok", false)):
		kernel.autonomy.release(test_vid, "player", int(cl_r.get("gen", 0)), hr_now, dk_now, kernel.session.world_seed, kernel.tile_map)
	var seated_ok := false
	for _step in range(8000):
		var cur_p: Dictionary = kernel.autonomy.plans.get(test_vid, {}) as Dictionary
		var cur_mode := String(cur_p.get("mode", ""))
		var cur_spid := String(cur_p.get("seat_pid", ""))
		if cur_mode == "seated" and cur_spid == placed_pid and kernel.autonomy.is_furniture_occupied(placed_pid) and v_actor.is_seated_or_seating():
			seated_ok = true
			break
		if cur_mode == "in_cabin":
			kernel.autonomy.emerge_partner_from_cabin(test_vid, kernel.world_props, 180.0)
			v_actor.end_driven_control()
			v_actor.current_anchor_pos = start_wp
			v_actor.position = start_wp
			continue
		if cur_mode in ["seated", "walk_to_seat"] and not cur_spid.is_empty() and cur_spid != placed_pid:
			kernel.autonomy.evict_seat(cur_spid, kernel.world_props, kernel.tile_map)
			v_actor.end_driven_control()
			v_actor.current_anchor_pos = start_wp
			v_actor.position = start_wp
			continue
		if cur_mode == "idle":
			v_actor.end_driven_control()
			v_actor.current_anchor_pos = start_wp
			v_actor.position = start_wp
			kernel.autonomy.tick(1.0, kernel.villagers, kernel.world_props, kernel.tile_map, hr_now, dk_now, kernel.session.world_seed, kernel.tile_nav, kernel.player_actor, kernel.db, host.catalog)
		elif cur_mode == "social":
			kernel.autonomy.tick(1.0, kernel.villagers, kernel.world_props, kernel.tile_map, hr_now, dk_now, kernel.session.world_seed, kernel.tile_nav, kernel.player_actor, kernel.db, host.catalog)
		elif cur_mode == "walk_to_seat":
			kernel.autonomy.tick(0.08, kernel.villagers, kernel.world_props, kernel.tile_map, hr_now, dk_now, kernel.session.world_seed, kernel.tile_nav, kernel.player_actor, kernel.db, host.catalog)
		else:
			kernel.autonomy.tick(0.20, kernel.villagers, kernel.world_props, kernel.tile_map, hr_now, dk_now, kernel.session.world_seed, kernel.tile_nav, kernel.player_actor, kernel.db, host.catalog)
	kernel.player_actor.current_anchor_pos = saved_player_pos
	kernel.player_actor.position = saved_player_pos
	return seated_ok


func _test_section_5_curtains_models_outdoor_decor_villagers(host: HeritageGameHost, kernel: Node) -> void:
	print("-- [5/6] Indoor Curtains, .glb/UGC Models, Outdoor 3D Decor & Living Villagers --")
	# Upgrade player home to stage >= 1 cleanly through session.commit_op
	kernel.wallet.add_miles(10000)
	var upg_res: Dictionary = kernel.session.commit_op("player", "m9_upgrade_home_s1", func() -> Dictionary:
		if not kernel.onboarding.relocation_paid:
			var pr: Dictionary = kernel.home.pay_relocation_fee(kernel.onboarding, kernel.wallet, true, kernel.nook_miles)
			if not bool(pr.get("ok", false)):
				return pr
		if kernel.home.stage < 1:
			return kernel.home.request_house_upgrade(kernel.onboarding, true, kernel.tile_map)
		return {"ok": true}
	)
	_assert(bool(upg_res.get("ok", false)) and kernel.home.stage >= 1, "5.1 Upgraded player home to stage=%d (>= 1, res=%s)" % [kernel.home.stage, str(upg_res)])

	# Verify curated .glb and builtin UGC blueprint 3D models forge with valid meshes
	for model_iid in ["furn_wooden_table", "furn_plush_sofa", "rug_amber_check", "furn_harvest_feast_table", "furn_mermaid_shelf"]:
		var mn := IsleItemModelForgeScript.build_item_model(model_iid, kernel.db, host.catalog, "")
		_assert(mn != null and _count_mesh_instances(mn) > 0, "5.2.%s Built real .glb/UGC 3D model with >=1 mesh" % model_iid)
		if mn != null:
			mn.free()

	# Enter player home main room & verify interactive ValleyCurtains
	var ent_r: Dictionary = kernel.enter_player_home("main")
	_assert(bool(ent_r.get("ok", false)) and kernel.interior_stage.is_active, "5.3 Entered player home main room cleanly")
	_assert(kernel.interior_stage._window_records.size() > 0, "5.4 Main room spawned %d window(s)" % kernel.interior_stage._window_records.size())

	var all_have_curtains := true
	for wr in kernel.interior_stage._window_records:
		var curt: Variant = wr.get("curtains", null)
		if curt == null or not (curt is ValleyCurtainsScript):
			all_have_curtains = false
			break
	_assert(all_have_curtains, "5.5 Every mounted room window has a ValleyCurtains instance")

	# Raycast pick_window_hit_by_ray + resolve_world_actions + toggle + persist
	if not kernel.interior_stage._window_records.is_empty():
		var w0: Dictionary = kernel.interior_stage._window_records[0] as Dictionary
		var wpos: Vector3 = w0["pos"] as Vector3
		var wnorm: Vector3 = w0["normal"] as Vector3
		var ro := wpos + wnorm * 2.4
		var rd := -wnorm.normalized()
		var whit: Dictionary = kernel.interior_stage.pick_window_hit_by_ray(ro, rd)
		_assert(not whit.is_empty() and int(whit.get("win_idx", -1)) == 0, "5.6 pick_window_hit_by_ray hit window 0 cleanly (%s)" % str(whit))

		var w_acts: Array[Dictionary] = kernel.resolve_world_actions({
			"ok": true,
			"indoor": true,
			"pos": wpos,
			"ray_origin": ro,
			"ray_dir": rd,
		})
		_assert(not w_acts.is_empty() and String(w_acts[0].get("kind", "")) == "toggle_window_curtain", "5.7 resolve_world_actions returned 'toggle_window_curtain' for window hit")
		if not w_acts.is_empty():
			kernel._dispatch_rimworld_action(w_acts[0])
		_assert(bool((kernel.interior_stage._window_records[0] as Dictionary).get("closed", false)) == true, "5.8 Executing toggle_window_curtain closed window 0 curtains")
		_assert(kernel.home.is_window_curtain_closed("main", 0) == true, "5.9 Curtain closed state persisted to home.is_window_curtain_closed('main', 0) == true")
	else:
		_assert(false, "5.6 Skipped window raycast: _window_records is empty")

	# Place table + surface item in home, then move table -> surface item moves atomically!
	kernel.pockets.add_item("furn_wooden_table", 1)
	kernel.pockets.add_item("furn_desk_lamp", 1)
	var tbl_slot := _find_slot_with_item(kernel.pockets, "furn_wooden_table")
	var lamp_slot := _find_slot_with_item(kernel.pockets, "furn_desk_lamp")
	_assert(tbl_slot >= 0 and lamp_slot >= 0, "5.10 Added furn_wooden_table and furn_desk_lamp to pockets")

	# Find a valid cell for table that also has room to shift by (+2, +1)
	var mask_info: Dictionary = kernel.home.get_room_mask_info("main")
	var pc2 := IsleRoomLayoutScript.world_to_cell2(kernel.player_actor.current_anchor_pos.x, kernel.player_actor.current_anchor_pos.z)
	var r_items_cur: Array = (kernel.home.rooms["main"] as Dictionary).get("items", []) as Array
	var tbl_x2 := -999
	var tbl_z2 := -999
	var ox_m := int(mask_info.get("ox", -6))
	var oz_m := int(mask_info.get("oz", -6))
	var w_m := int(mask_info.get("w", 12))
	var h_m := int(mask_info.get("h", 12))
	for zc in range(oz_m, oz_m + h_m):
		for xc in range(ox_m, ox_m + w_m):
			var c1 := IsleRoomLayoutScript.can_place(r_items_cur, mask_info, "furn_wooden_table", xc, zc, 0, kernel.db, "", pc2)
			var c2 := IsleRoomLayoutScript.can_place(r_items_cur, mask_info, "furn_wooden_table", xc + 2, zc + 1, 0, kernel.db, "", pc2)
			if bool(c1.get("ok", false)) and bool(c2.get("ok", false)):
				tbl_x2 = xc
				tbl_z2 = zc
				break
		if tbl_x2 > -900:
			break
	_assert(tbl_x2 > -900, "5.11 Found valid indoor placement & move destination for furn_wooden_table")

	kernel._on_interior_op({"kind": "place", "room_id": "main", "source": "pocket", "source_idx": tbl_slot, "x2": tbl_x2, "z2": tbl_z2, "rot": 0})
	lamp_slot = _find_slot_with_item(kernel.pockets, "furn_desk_lamp")
	kernel._on_interior_op({"kind": "place", "room_id": "main", "source": "pocket", "source_idx": lamp_slot, "x2": tbl_x2 + 1, "z2": tbl_z2 + 1, "rot": 0})

	var tbl_uid := ""
	var lamp_uid := ""
	for it_v in ((kernel.home.rooms["main"] as Dictionary).get("items", []) as Array):
		var it := it_v as Dictionary
		if String(it.get("id", "")) == "furn_wooden_table":
			tbl_uid = String(it.get("uid", ""))
		elif String(it.get("id", "")) == "furn_desk_lamp":
			lamp_uid = String(it.get("uid", ""))
	_assert(not tbl_uid.is_empty() and not lamp_uid.is_empty(), "5.12 Placed table (%s) and surface lamp (%s) inside main room" % [tbl_uid, lamp_uid])

	kernel._on_interior_op({"kind": "move", "room_id": "main", "uid": tbl_uid, "x2": tbl_x2 + 2, "z2": tbl_z2 + 1, "rot": 0})
	var moved_tbl := {}
	var moved_lamp := {}
	for it_v in ((kernel.home.rooms["main"] as Dictionary).get("items", []) as Array):
		var it := it_v as Dictionary
		if String(it.get("uid", "")) == tbl_uid:
			moved_tbl = it
		elif String(it.get("uid", "")) == lamp_uid:
			moved_lamp = it
	_assert(int(moved_tbl.get("x2", -999)) == tbl_x2 + 2 and int(moved_tbl.get("z2", -999)) == tbl_z2 + 1, "5.13 Table moved cleanly to (%d, %d)" % [tbl_x2 + 2, tbl_z2 + 1])
	_assert(int(moved_lamp.get("x2", -999)) == tbl_x2 + 3 and int(moved_lamp.get("z2", -999)) == tbl_z2 + 2, "5.14 Surface item (furn_desk_lamp) moved atomically with host table to (%d, %d)" % [tbl_x2 + 3, tbl_z2 + 2])

	# Exit interior -> verify catalog indoor_gi_active reset to false
	var ex_r: Dictionary = kernel.exit_interior()
	_assert(bool(ex_r.get("ok", false)) and not kernel.interior_stage.is_active, "5.15 Exited player home cleanly")
	_assert(host.catalog._indoor_gi_active == false, "5.16 exit_interior() reset catalog._indoor_gi_active == false")
	var any_mat_gi := false
	for mk in host.catalog._mat_pool.keys():
		var sm: ShaderMaterial = host.catalog._mat_pool[mk] as ShaderMaterial
		if sm != null and bool(sm.get_shader_parameter("indoor_gi_active")):
			any_mat_gi = true
			break
	_assert(not any_mat_gi, "5.17 All catalog ShaderMaterials have indoor_gi_active == false after exit_interior()")

	# Outdoors: Rectangular seat (furn_crescent_chair fp=[4,2] -> 2x1 tiles, tagged seat!)
	var po: Vector2i = kernel.tile_map.get_plaza_origin()
	var pc_out := Vector2i(po.x + 3, po.y + 6)
	kernel.teleport_player_to_cell(pc_out)
	var seat_item := "furn_crescent_chair"
	kernel.pockets.add_item(seat_item, 1)
	var seat_slot := _find_slot_with_item(kernel.pockets, seat_item)
	_assert(seat_slot >= 0, "5.18 Added rectangular seat '%s' (fp=[4,2]) to pockets" % seat_item)

	var place_cell := _find_clean_grass_patch(kernel.tile_map, pc_out, 3, 3, pc_out, kernel.world_props)
	_assert(place_cell.x >= 0, "5.19 Found clean 3x3 grass patch at %s for outdoor decor workbench test" % str(place_cell))

	kernel.ui_root.open_outdoor_decor_place(seat_slot, seat_item, "")
	_assert(kernel.ui_root.outdoor_decor_ui.is_open and kernel.ui_root.outdoor_decor_ui._ghost_node != null, "5.20 open_outdoor_decor_place opened 3D outdoor workbench with ghost node")
	kernel._tick_live_atmosphere_and_shaders(0.0)
	_assert(host.catalog._xray_active and host.catalog._xray_focus_world.is_equal_approx(kernel.ui_root.outdoor_decor_ui.get_xray_focus_world()), "5.20a Cutaway follows the furniture preview")

	kernel.ui_root.outdoor_place_requested.emit(seat_slot, place_cell, 90)
	kernel._tick_live_atmosphere_and_shaders(0.0)
	_assert(kernel.ui_root.outdoor_decor_ui.is_open and not host.catalog._xray_active, "5.20b Browsing the shelf leaves the unobstructed resident fully outlined")
	var placed_pid := ""
	var placed_ent: Dictionary = {}
	for pk in kernel.tile_map.placements.keys():
		var ent := kernel.tile_map.placements[pk] as Dictionary
		if String(ent.get("item_id", "")) == seat_item and int(ent.get("cx", -1)) == place_cell.x and int(ent.get("cz", -1)) == place_cell.y:
			placed_pid = String(pk)
			placed_ent = ent
			break
	_assert(not placed_pid.is_empty(), "5.21 outdoor_place_requested committed placement '%s' into tile_map" % placed_pid)
	_assert(int(placed_ent.get("rot", -1)) == 90, "5.22 Outdoor placement saved rot == 90")
	_assert(int(placed_ent.get("w", -1)) == 1 and int(placed_ent.get("h", -1)) == 2, "5.23 Rectangular seat rotated 90 deg swapped tile footprint 2x1 -> 1x2 (got %dx%d)" % [int(placed_ent.get("w", 0)), int(placed_ent.get("h", 0))])

	# resolve_world_actions on placed outdoor seat -> exposes 坐下, 3D 挪动, 收回口袋
	var o_acts: Array[Dictionary] = kernel.resolve_world_actions({
		"ok": true,
		"indoor": false,
		"pos": kernel.tile_map.cell_center_world(place_cell.x, place_cell.y),
		"cell": place_cell,
	})
	var act_labels: Array[String] = []
	for oa in o_acts:
		act_labels.append(String(oa.get("label", "")))
	_assert(act_labels.has("坐下") and act_labels.has("挪动") and act_labels.has("收回口袋"), "5.24 Outdoor seat resolve_world_actions exposes 坐下, 挪动, 收回口袋 (got %s)" % str(act_labels))

	# Simulate autonomous villager seated on placed_pid, then move & stow -> verify clean eviction!
	var dt_now: Dictionary = kernel.clock.get_datetime()
	kernel.autonomy.tick(0.05, kernel.villagers, kernel.world_props, kernel.tile_map, int(dt_now.get("hour", 11)), kernel.clock.get_current_day_key(), kernel.session.world_seed, kernel.tile_nav, kernel.player_actor, kernel.db, host.catalog)
	var test_vid := ""
	for vid_k in kernel.villagers.roster.keys():
		var cid := String(vid_k).strip_edges().to_lower()
		var v_act: Variant = kernel.world_props.get_npc_actor(cid)
		if v_act != null and is_instance_valid(v_act):
			test_vid = cid
			break
	_assert(not test_vid.is_empty(), "5.25 Located active outdoor villager '%s' for seat-eviction & weather prop tests" % test_vid)

	if not test_vid.is_empty():
		var v_actor: ValleyResidentActor = kernel.world_props.get_npc_actor(test_vid) as ValleyResidentActor
		# Drive real autonomous seating flow (walk_to_seat -> sit_at_socket -> seated) without mutating _occupied_seats!
		var seated_1 := _seat_villager_via_real_autonomy(kernel, host, test_vid, placed_pid)
		_assert(seated_1 and kernel.autonomy.is_furniture_occupied(placed_pid) and v_actor.is_seated_or_seating(), "5.26 Villager '%s' seated on outdoor seat '%s' via real autonomy flow" % [test_vid, placed_pid])

		var move_cell := Vector2i(place_cell.x + 1, place_cell.y)
		kernel.ui_root.outdoor_move_requested.emit(placed_pid, move_cell, 0)
		_assert(not kernel.autonomy.is_furniture_occupied(placed_pid) and not v_actor.is_seated_or_seating(), "5.27 outdoor_move_requested cleanly evicted seated villager")
		var moved_out := kernel.tile_map.placements.get(placed_pid, {}) as Dictionary
		_assert(int(moved_out.get("cx", -1)) == move_cell.x and int(moved_out.get("rot", -1)) == 0 and int(moved_out.get("w", -1)) == 2 and int(moved_out.get("h", -1)) == 1, "5.28 Outdoor move updated cell, rot=0 & swapped footprint back to 2x1")

		# Re-seat villager via real autonomy flow & test outdoor stow -> evicts villager & returns item to pockets!
		var seated_2 := _seat_villager_via_real_autonomy(kernel, host, test_vid, placed_pid)
		_assert(seated_2 and kernel.autonomy.is_furniture_occupied(placed_pid) and v_actor.is_seated_or_seating(), "5.28b Villager '%s' re-seated on moved seat '%s' via real autonomy flow" % [test_vid, placed_pid])
		var cnt_before_stow: int = kernel.pockets.count_item(seat_item)
		kernel.ui_root.outdoor_stow_requested.emit(placed_pid)
		_assert(not kernel.autonomy.is_furniture_occupied(placed_pid) and not v_actor.is_seated_or_seating(), "5.29 outdoor_stow_requested cleanly evicted seated villager")
		_assert(not kernel.tile_map.placements.has(placed_pid), "5.30 outdoor_stow_requested removed placement from tile_map")
		_assert(kernel.pockets.count_item(seat_item) == cnt_before_stow + 1, "5.31 outdoor_stow_requested returned '%s' to pockets" % seat_item)

		# Living Villagers: Rain umbrella & night hand lantern props
		kernel.autonomy.sync_weather_and_time_props(true, 14.0, host.catalog, kernel.world_props, kernel.villagers)
		_assert(v_actor.equipped_prop_id == "umbrella", "5.32 sync_weather_and_time_props(rain=true, 14.0) equipped rain umbrella (got '%s')" % v_actor.equipped_prop_id)
		kernel.autonomy.sync_weather_and_time_props(false, 20.5, host.catalog, kernel.world_props, kernel.villagers)
		_assert(v_actor.equipped_prop_id == "hand_lantern", "5.33 sync_weather_and_time_props(rain=false, 20.5) equipped night hand_lantern (got '%s')" % v_actor.equipped_prop_id)
		kernel.autonomy.sync_weather_and_time_props(false, 12.0, host.catalog, kernel.world_props, kernel.villagers)
		_assert(v_actor.equipped_prop_id == "", "5.34 sync_weather_and_time_props(rain=false, 12.0) unequipped weather/night prop cleanly")

	# Stepped daydream wish cloud texture via ValleyPropForge.build_bubble_texture("wish:fish", "")
	var wb: Dictionary = ValleyPropForgeScript.build_bubble_texture("wish:fish", "")
	var wb_tex: Texture2D = wb.get("texture", null) as Texture2D
	_assert(wb_tex != null, "5.35 ValleyPropForge.build_bubble_texture('wish:fish', '') returned non-null texture")
	if wb_tex != null:
		var wb_img := wb_tex.get_image()
		_assert(wb_img != null and wb_img.get_width() >= 26 and wb_img.get_height() >= 28 and _count_opaque_px(wb_img) > 100, "5.36 Wish cloud texture has valid stepped cloud dimensions & opaque pixels")
		_assert(_count_pure_black_px(wb_img) == 0, "5.37 Wish cloud texture has 0 opaque pure-black pixels")
	await process_frame


# ==============================================================================
# 6. Morning Almanac, Living Critterpedia, NookPhone 14 Apps & Tri-Res Audits
# ==============================================================================
func _test_section_6_almanac_critterpedia_phone_tri_res(kernel: Node) -> void:
	print("-- [6/6] Morning Almanac, Living Critterpedia, 15 Core Phone Apps & Tri-Res Layout Audits --")
	_assert(IsleNookPhoneScript.APPS.size() == 16 and IsleNookPhoneScript.APPS.any(func(a): return String(a.get("id", "")) == "focus") and IsleNookPhoneScript.APPS.any(func(a): return String(a.get("id", "")) == "saves") and IsleNookPhoneScript.APPS.any(func(a): return String(a.get("id", "")) == "desktop_pet") and not IsleNookPhoneScript.APPS.any(func(a): return String(a.get("id", "")) == "guide") and not IsleNookPhoneScript.APPS.any(func(a): return String(a.get("id", "")) == "shopping"), "6.1 Island Phone exposes 16 core apps including 'focus', 'saves' & 'desktop_pet' with retired 'guide' & pure-UI 'shopping' apps removed (got %d)" % IsleNookPhoneScript.APPS.size())

	# Phone app routing: journal, album, settings
	kernel.ui_root.phone_app_requested.emit("journal")
	_assert(kernel.ui_root.mailbox_modal.is_open and kernel.ui_root.mailbox_modal._active_tab == 1, "6.2 phone_app_requested('journal') opens mailbox_modal on Tab 1 (每日晨报)")

	kernel.ui_root.phone_app_requested.emit("album")
	_assert(kernel.ui_root.photo_album_modal.is_open, "6.4 phone_app_requested('album') opens photo_album_modal")

	kernel.ui_root.phone_app_requested.emit("settings")
	_assert(kernel.ui_root.settings_modal.is_open, "6.5 phone_app_requested('settings') opens settings_modal")
	kernel.ui_root.close_all_modals()

	# Mailbox "一键全收" (_on_mailbox_claim_all) claims multiple unread parcel attachments atomically
	# Clear any pre-existing unclaimed letters first so count is exact
	var dk_mail: int = kernel.clock.get_current_day_key()
	kernel.mailbox.letters.clear()
	kernel.mailbox.deliver_letter("麦叔", "鲜果礼篮", "送上新鲜蜜桃！", dk_mail, {"item_id": "fruit_peach", "qty": 2})
	kernel.mailbox.deliver_letter("山谷银行", "存款利息", "请查收今日红利。", dk_mail, {"bells": 1234})
	var peach_before: int = kernel.pockets.count_item("fruit_peach")
	var bells_before: int = kernel.wallet.pocket_bells
	_assert(kernel.mailbox.unclaimed_count() == 2, "6.6 Delivered 2 unread parcel letters into mailbox (unclaimed=2)")
	kernel.ui_root.mailbox_claim_all_requested.emit()
	_assert(kernel.mailbox.unclaimed_count() == 0, "6.7 _on_mailbox_claim_all claimed all unread parcel letters (unclaimed==0, got %d)" % kernel.mailbox.unclaimed_count())
	_assert(kernel.pockets.count_item("fruit_peach") == peach_before + 2, "6.8 _on_mailbox_claim_all delivered item attachment (+2 fruit_peach, delta=%d)" % (kernel.pockets.count_item("fruit_peach") - peach_before))
	_assert(kernel.wallet.pocket_bells == bells_before + 1234, "6.9 _on_mailbox_claim_all delivered bells attachment (+1234 bells, delta=%d)" % (kernel.wallet.pocket_bells - bells_before))

	# Living Critterpedia: real species silhouette textures for undiscovered fish, bugs & sea critters
	var sample_fish := String((kernel.db.fish[0] as Dictionary)["id"])
	var sample_bug := String((kernel.db.bugs[0] as Dictionary)["id"])
	var sample_sea := String((kernel.db.sea_creatures[0] as Dictionary)["id"])
	for scid in [sample_fish, sample_bug, sample_sea]:
		_assert(not kernel.critterpedia.has_caught(scid), "6.10.%s Species is undiscovered in fresh critterpedia" % scid)
		var stex: Texture2D = IsleCritterSpriteForgeScript.build_critter_texture(scid, kernel.db)
		_assert(stex != null and stex.get_width() == 32 and stex.get_height() == 32, "6.11.%s Built real 32x32 species silhouette texture" % scid)
		if stex != null:
			var simg := stex.get_image()
			_assert(_count_opaque_px(simg) > 16 and _count_pure_black_px(simg) == 0, "6.12.%s Silhouette sprite has opaque pixels & 0 pure-black px" % scid)

	for ctab in ["fish", "bug", "sea"]:
		kernel.ui_root.open_critterpedia(ctab)
		_assert(kernel.ui_root.critterpedia_modal.is_open and kernel.ui_root.critterpedia_modal._tab_id == ctab, "6.13.%s Critterpedia opened cleanly on '%s' tab" % [ctab, ctab])
	kernel.ui_root.close_all_modals()

	# Tri-resolution (1320x828, 800x500, 540x360) layout audits across all 7 surfaces!
	kernel.stamina.current = 5
	var hud: IsleHudScript = kernel.ui_root.hud
	var ob_ui: IsleOnboardingUiScript = kernel.ui_root.onboarding_ui
	var pass_m: IslePassportModalScript = kernel.ui_root.passport_modal
	var tailor_m: IsleTailorModalScript = kernel.ui_root.tailor_modal
	var cam_m: IsleCameraModeScript = kernel.ui_root.camera_mode
	var alb_m: IslePhotoAlbumModalScript = kernel.ui_root.photo_album_modal
	var set_m: IsleSettingsModalScript = kernel.ui_root.settings_modal

	for res in TRI_RES:
		var rtag := "%dx%d" % [res.x, res.y]

		# 1. IsleHud top-left audit (stamina > 0, BOTH outdoor AND indoor editable!)
		_set_ctrl_res(hud, res)
		hud.dialogue_open = false
		hud.modal_blocking = false
		hud.in_interior = false
		hud.interior_editable = false
		var ha_out: Dictionary = hud.get_top_left_layout_audit()
		_assert(int(ha_out.get("overflows", -1)) == 0 and int(ha_out.get("overlaps", -1)) == 0, "6.14 HUD outdoor top-left audit clean at %s (%s)" % [rtag, str(ha_out)])

		hud.in_interior = true
		hud.interior_editable = true
		hud.home_stage = 1
		var ha_in: Dictionary = hud.get_top_left_layout_audit()
		_assert(int(ha_in.get("overflows", -1)) == 0 and int(ha_in.get("overlaps", -1)) == 0, "6.15 HUD indoor top-left audit clean at %s (%s)" % [rtag, str(ha_in)])
		hud.in_interior = false

		# 2. IsleOnboardingUi (all 5 checkin steps incl. partner presets + naming mode)
		_set_ctrl_res(ob_ui, res)
		ob_ui.open_checkin()
		for st in range(IsleOnboardingUiScript.CHECKIN_STEP_COUNT):
			ob_ui.step = st
			var oa: Dictionary = ob_ui.get_layout_audit()
			_assert(int(oa.get("overflow", -1)) == 0 and int(oa.get("internal_overlaps", -1)) == 0, "6.16 Onboarding step %d audit clean at %s (%s)" % [st, rtag, str(oa)])
		ob_ui.open_naming("MaiValley")
		var on_a: Dictionary = ob_ui.get_layout_audit()
		_assert(int(on_a.get("overflow", -1)) == 0 and int(on_a.get("internal_overlaps", -1)) == 0, "6.17 Onboarding naming audit clean at %s (%s)" % [rtag, str(on_a)])
		ob_ui.close_ui()

		# 3. IslePassportModal
		_set_ctrl_res(pass_m, res)
		pass_m.open_modal()
		var pa: Dictionary = pass_m.get_layout_audit()
		_assert(int(pa.get("overflow", -1)) == 0 and int(pa.get("internal_overlaps", -1)) == 0, "6.18 Passport modal audit clean at %s (%s)" % [rtag, str(pa)])
		pass_m.close_modal()

		# 4. IsleTailorModal (pure wardrobe mode) + Cabin Shelf Tray & Counter Ledger Drawer
		_set_ctrl_res(tailor_m, res)
		tailor_m.open_modal("wardrobe", kernel._get_player_base_recipe())
		var ta_w: Dictionary = tailor_m.get_layout_audit()
		_assert(int(ta_w.get("overflow", -1)) == 0 and int(ta_w.get("internal_overlaps", -1)) == 0, "6.19 Tailor wardrobe audit clean at %s (%s)" % [rtag, str(ta_w)])
		tailor_m.close_modal()

		var tray_m: Control = kernel.ui_root.cabin_shelf_tray
		var ledg_m: Control = kernel.ui_root.cabin_ledger_modal
		var tray_test_entries: Array[Dictionary] = [{"id": "seed_rose_red", "uid": "u1", "price": 240, "sold": false, "badge": "新到"}]
		_set_ctrl_res(tray_m, res)
		tray_m.call("open_tray", "园艺花种柜", "garden", tray_test_entries, tray_m.size * 0.5, 5000)
		var tr_rect: Rect2 = tray_m.call("get_panel_rect") as Rect2
		_set_ctrl_res(ledg_m, res)
		ledg_m.call("open_modal", "ledger", {"wallet_total": 5000, "ledger_entries": [{"id": "seed_rose_red", "stored": 2, "incoming": 1}], "stored_count": 2, "storage_capacity": 24, "incoming_count": 1, "free_slots": 23})
		var ld_rect: Rect2 = ledg_m.call("get_panel_rect") as Rect2
		var vp_box := Rect2(Vector2.ZERO, tray_m.size)
		_assert(vp_box.encloses(tr_rect) and vp_box.encloses(ld_rect), "6.20 Cabin shelf tray & ledger drawer fit cleanly at %s (tray=%s ledger=%s vp=%s)" % [rtag, str(tr_rect), str(ld_rect), str(tray_m.size)])
		tray_m.call("close_tray")
		ledg_m.call("close_modal")

		# 5. IsleCameraMode
		_set_ctrl_res(cam_m, res)
		cam_m.open_mode()
		var ca: Dictionary = cam_m.get_layout_audit()
		_assert(int(ca.get("overflow", -1)) == 0 and int(ca.get("internal_overlaps", -1)) == 0, "6.21 Camera mode audit clean at %s (%s)" % [rtag, str(ca)])
		cam_m.close_mode()

		# 6. IslePhotoAlbumModal
		_set_ctrl_res(alb_m, res)
		alb_m.open_modal()
		var aa: Dictionary = alb_m.get_layout_audit()
		_assert(int(aa.get("overflow", -1)) == 0 and int(aa.get("internal_overlaps", -1)) == 0, "6.22 Photo album audit clean at %s (%s)" % [rtag, str(aa)])
		alb_m.close_modal()

		# 7. IsleSettingsModal (both overflow_count == 0 AND pairwise interactive overlap check)
		_set_ctrl_res(set_m, res)
		set_m.open_modal()
		var sa: Dictionary = set_m.get_layout_audit()
		var s_ov := 0
		var s_btns: Array[Rect2] = [set_m._close_rect]
		for a_d in set_m._amb_rects:
			s_btns.append(a_d["rect"] as Rect2)
		for s_d in set_m._sfx_rects:
			s_btns.append(s_d["rect"] as Rect2)
		s_btns.append_array([set_m._quality_rect, set_m._motion_rect, set_m._wardrobe_rect])
		if set_m._quick_wardrobe_rect.has_area():
			s_btns.append(set_m._quick_wardrobe_rect)
		for si in range(s_btns.size()):
			if not s_btns[si].has_area():
				continue
			for sj in range(si + 1, s_btns.size()):
				if not s_btns[sj].has_area():
					continue
				if s_btns[si].grow(-0.5).intersects(s_btns[sj].grow(-0.5)):
					s_ov += 1
		set_m.set_active_tab(1)
		var sa1: Dictionary = set_m.get_layout_audit()
		_assert(bool(sa.get("ok", false)) and bool(sa1.get("ok", false)) and int(sa.get("overflow_count", -1)) == 0 and s_ov == 0, "6.23 Settings modal audit clean at %s (overflow=%s, overlaps=%d, issues=%s, tab1=%s)" % [rtag, str(sa.get("overflow_count", -1)), s_ov, str(sa.get("issues", [])), str(sa1.get("issues", []))])
		set_m.close_modal()

		var sv_m = kernel.ui_root.save_manager_modal
		_assert(sv_m != null, "6.23b setup: save_manager_modal is mounted on ui_root")
		if sv_m != null:
			_set_ctrl_res(sv_m, res)
			sv_m.setup(kernel.save_store)
			sv_m.open_ingame(kernel.session.slot_name, false, false, Callable(), kernel.session.volatile_mode)
			var sva_in: Dictionary = sv_m.get_layout_audit()
			_assert(int(sva_in.get("overflow", -1)) == 0 and int(sva_in.get("internal_overlaps", -1)) == 0, "6.23b Save manager ingame audit clean at %s (%s)" % [rtag, str(sva_in)])
			sv_m.close_modal()

	# P1-2 & P1-3 Regression checks: Outdoor NPC overlap rejection + Camera F3 hotkey & JSON sidecar lifecycle
	# Section 6's synthetic ob_ui.open_checkin() tri-res audit triggers checkin pier preview which calls
	# world_props.clear_all_npcs(); restore main-island NPC actors cleanly before checking live occupancy.
	if kernel.has_method("_sync_main_island_npcs"):
		kernel.call("_sync_main_island_npcs")
	if kernel.autonomy != null and kernel.autonomy.is_partner_in_cabin("starter_uchi"):
		kernel.autonomy.emerge_partner_from_cabin("starter_uchi", kernel.world_props, 180.0)
	var npc_cells: Array[Vector2i] = kernel.world_props.get_occupied_npc_cells()
	_assert(not npc_cells.is_empty(), "6.24 world_props.get_occupied_npc_cells() reports live NPC tile positions")
	if not npc_cells.is_empty():
		var add_cot_r: Dictionary = kernel.pockets.add_item("camp_cot", 1) as Dictionary
		var cot_slot := -1
		for si_c in range(kernel.pockets.slots.size()):
			if String((kernel.pockets.slots[si_c] as Dictionary).get("id", "")) == "camp_cot":
				cot_slot = si_c
				break
		_assert(bool(add_cot_r.get("ok", false)) and cot_slot >= 0, "6.24b Added camp_cot into pockets for outdoor NPC overlap check (slot=%d res=%s)" % [cot_slot, str(add_cot_r)])
		if cot_slot >= 0:
			var grass_npc_c := Vector2i(-1, -1)
			var pc_now: Vector2i = kernel.get_player_cell()
			for cand_nc in npc_cells:
				if cand_nc != pc_now and kernel.tile_map.can_place_footprint(cand_nc.x, cand_nc.y, 1, 1, true, false):
					grass_npc_c = cand_nc
					break
			if grass_npc_c.x < 0:
				for dz_g in range(-12, 13):
					for dx_g in range(-12, 13):
						var try_c := Vector2i(pc_now.x + dx_g, pc_now.y + dz_g)
						if try_c != pc_now and kernel.tile_map.can_place_footprint(try_c.x, try_c.y, 1, 1, true, false):
							grass_npc_c = try_c
							break
					if grass_npc_c.x >= 0:
						break
				for nid_k in kernel.world_props._npc_actors.keys():
					var act_n = kernel.world_props._npc_actors[nid_k]
					if act_n != null and is_instance_valid(act_n):
						var gw: Vector3 = kernel.tile_map.cell_center_world(grass_npc_c.x, grass_npc_c.y)
						act_n.current_anchor_pos = gw
						act_n.position = gw
						break
				npc_cells = kernel.world_props.get_occupied_npc_cells()
			var rej_npc: Dictionary = kernel.trees.place_furniture_from_pocket(cot_slot, pc_now, Vector2i.ZERO, 0, grass_npc_c, npc_cells)
			_assert(not bool(rej_npc.get("ok", true)) and String(rej_npc.get("reason", "")) == "overlaps_npc", "6.25 Outdoor place_furniture_from_pocket rejects overlapping NPC cell (%s)" % str(rej_npc))
			kernel.ui_root.outdoor_decor_ui.begin_place_from_pocket(cot_slot, "camp_cot")
			var ui_npc_chk: Dictionary = kernel.ui_root.outdoor_decor_ui._validate_cell(grass_npc_c, 0)
			_assert(not bool(ui_npc_chk.get("ok", true)) and String(ui_npc_chk.get("reason", "")) == "overlaps_npc", "6.26 IsleOutdoorDecorUi._validate_cell rejects NPC cell with overlaps_npc (%s)" % str(ui_npc_chk))
			kernel.ui_root.outdoor_decor_ui.close_mode()
			kernel.pockets.remove_slot(cot_slot, 1)

	cam_m.open_mode()
	var li_before: int = cam_m._light_slot
	var f3_ev := InputEventKey.new()
	f3_ev.keycode = KEY_F3
	f3_ev.physical_keycode = KEY_F3
	f3_ev.pressed = true
	cam_m._unhandled_input(f3_ev)
	_assert(cam_m._light_slot != li_before, "6.27 IsleCameraMode KEY_F3 cycles lighting preview")
	cam_m.close_mode()

	# MV-10 Regression: DIY crafting & DIY modal MUST protect currently equipped tool alongside locked slots!
	kernel.pockets.unequip()
	for si_clr in range(kernel.pockets.slots.size()):
		kernel.pockets.slots[si_clr] = {}
	kernel.diy.learn_recipe("diy_stone_axe")
	kernel.pockets.add_item("tool_flimsy_axe", 1)
	kernel.pockets.add_item("wood_normal", 6)
	var eq_axe_slot := -1
	for si_ax in range(kernel.pockets.slots.size()):
		if String((kernel.pockets.slots[si_ax] as Dictionary).get("id", "")) == "tool_flimsy_axe":
			eq_axe_slot = si_ax
			break
	_assert(eq_axe_slot >= 0 and kernel.pockets.equip_slot(eq_axe_slot), "6.28 Equipped tool_flimsy_axe at slot %d for MV-10 DIY protection check" % eq_axe_slot)
	var chk_eq: Dictionary = kernel.diy.can_craft_on("diy_stone_axe", kernel.pockets, "craft", 1)
	_assert(not bool(chk_eq.get("ok", true)) and String(chk_eq.get("reason", "")) == "materials_locked", "6.29 DIY can_craft_on rejects consuming equipped tool_flimsy_axe with materials_locked (%s)" % str(chk_eq))
	var cr_eq: Dictionary = kernel.diy.craft_on("diy_stone_axe", kernel.pockets, "craft", kernel.nook_miles, 1)
	_assert(not bool(cr_eq.get("ok", true)) and kernel.pockets.equipped_slot == eq_axe_slot and String(kernel.pockets.get_equipped_item().get("id", "")) == "tool_flimsy_axe", "6.30 DIY craft_on refuses to consume equipped tool_flimsy_axe and keeps it equipped")
	var diy_m: Control = kernel.ui_root.diy_modal
	diy_m.call("open_modal", true, "tools", "workbench")
	_assert(int(diy_m.get("_cached_unlocked_counts").get("tool_flimsy_axe", 0)) == 0 and int(diy_m.get("_cached_pocket_counts").get("tool_flimsy_axe", -1)) == 1 and not bool(diy_m.get("_cached_can_craft").get("diy_stone_axe", true)), "6.31 IsleDiyModal excludes equipped tool_flimsy_axe from unlocked counts and marks diy_stone_axe non-craftable")
	diy_m.call("close_modal")
	# Adding a second unequipped flimsy axe allows crafting while keeping the equipped slot intact!
	kernel.pockets.add_item("tool_flimsy_axe", 1)
	var cr_spare: Dictionary = kernel.diy.craft_on("diy_stone_axe", kernel.pockets, "craft", kernel.nook_miles, 1)
	_assert(bool(cr_spare.get("ok", false)) and kernel.pockets.equipped_slot == eq_axe_slot and String(kernel.pockets.get_equipped_item().get("id", "")) == "tool_flimsy_axe" and kernel.pockets.count_item("tool_stone_axe") == 1, "6.32 DIY craft_on consumes unequipped spare tool_flimsy_axe while preserving equipped slot %d" % eq_axe_slot)
	# Unequipping the remaining flimsy axe unlocks crafting immediately!
	kernel.pockets.unequip()
	var cr_uneq: Dictionary = kernel.diy.craft_on("diy_stone_axe", kernel.pockets, "craft", kernel.nook_miles, 1)
	_assert(bool(cr_uneq.get("ok", false)) and kernel.pockets.count_item("tool_flimsy_axe") == 0 and kernel.pockets.count_item("tool_stone_axe") == 2, "6.33 DIY craft_on succeeds cleanly once tool_flimsy_axe is unequipped")

	# P2-3 Regression: IsleDiyModal.restore_view_state() invalidates & refreshes cached counts after woodcraft material consumption!
	kernel.pockets.add_item("tool_flimsy_axe", 1)
	kernel.pockets.add_item("wood_normal", 3)
	diy_m.call("open_modal", true, "tools", "workbench")
	var saved_diy_st: Dictionary = diy_m.call("export_view_state") as Dictionary
	_assert(bool(diy_m.get("_cached_can_craft").get("diy_stone_axe", false)) and int(diy_m.get("_cached_unlocked_counts").get("wood_normal", 0)) >= 3, "6.34 Pre-woodcraft IsleDiyModal sees craftable diy_stone_axe with >=3 wood_normal")
	diy_m.call("close_modal")
	# Simulate consuming wood_normal inside WoodcraftStudioModal, then returning via restore_view_state()
	kernel.pockets.consume_items({"wood_normal": 3})
	diy_m.call("restore_view_state", saved_diy_st)
	_assert(not bool(diy_m.get("_cached_can_craft").get("diy_stone_axe", true)) and int(diy_m.get("_cached_unlocked_counts").get("wood_normal", 0)) == 0, "6.35 IsleDiyModal.restore_view_state() invalidates recipe cache and reflects updated woodcraft material counts")
	diy_m.call("close_modal")

	# P3-1 Regression: IsleCustomWoodcraft.scan_pocket_flowers() skips locked and equipped flowers while keeping unprotected ones!
	kernel.pockets.unequip()
	for si_fl in range(kernel.pockets.slots.size()):
		kernel.pockets.slots[si_fl] = {}
	kernel.pockets.add_item("flower_rose_red", 1, -1, "", {"locked": true})
	kernel.pockets.add_item("flower_rose_yellow", 1)
	kernel.pockets.add_item("flower_rose_blue", 1)
	var red_s := -1
	var yel_s := -1
	for si_f2 in range(kernel.pockets.slots.size()):
		var fid_s := String((kernel.pockets.slots[si_f2] as Dictionary).get("id", ""))
		if fid_s == "flower_rose_red":
			red_s = si_f2
		elif fid_s == "flower_rose_yellow":
			yel_s = si_f2
	_assert(red_s >= 0 and yel_s >= 0 and kernel.pockets.is_slot_locked(red_s), "6.36 Added locked red, yellow, and blue roses to pockets for flower scanner protection check")
	kernel.pockets.equipped_slot = yel_s
	var fl_opts: Array[Dictionary] = IsleCustomWoodcraftScript.scan_pocket_flowers(kernel.pockets, kernel.db)
	var fl_ids: Array[String] = []
	for fo in fl_opts:
		fl_ids.append(String(fo.get("id", "")))
	_assert(not fl_ids.has("flower_rose_red") and not fl_ids.has("flower_rose_yellow") and fl_ids.has("flower_rose_blue"), "6.37 IsleCustomWoodcraft.scan_pocket_flowers() skips locked & equipped flowers and returns only unprotected flower_rose_blue (%s)" % str(fl_ids))
	kernel.pockets.unequip()
	await process_frame


func _finish(host: HeritageGameHost) -> void:
	if host != null and is_instance_valid(host):
		host.cleanup_host()
		host.queue_free()
	await process_frame
	_rm_tree(_tmp_root)
	var cleaned := not DirAccess.dir_exists_absolute(_tmp_root)
	_assert(cleaned, "Cleaned up isolated TMPDIR directory on exit")
	if _fail == 0:
		print("ISLE_M9_HERITAGE_POLISH_PASS pass=%d fail=0" % _pass)
		quit(0)
	else:
		print("ISLE_M9_HERITAGE_POLISH_FAIL pass=%d fail=%d" % [_pass, _fail])
		for f_msg in _failures:
			printerr("  SUMMARY_FAIL: %s" % f_msg)
		quit(1)
