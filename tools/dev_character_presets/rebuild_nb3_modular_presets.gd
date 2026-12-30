extends SceneTree
## Rebuilds the 5 isolated dev preset characters (`jiqimao`, `claude`, `chatgpt`, `qwen`, `glm`)
## directly from our unified upright 48x46 Nano Banana 3 split-part modular character pipeline!
## Keeps them strictly isolated in `res://assets/characters/dev_presets/` (`gameplayHidden: true`).

const Maker = preload("res://scripts/valley_character_maker.gd")
const Limbs = preload("res://scripts/valley_character_limbs.gd")

const PRESET_SPECS := [
	{
		"id": "jiqimao",
		"name": "极其猫",
		"shortLabel": "极其猫",
		"hand_side": 1,
		"umbrella_ramp": "roof_lavender",
		"recipe": {
			"hair": 12, "bangs": 13, "hair_color": "6a78e2", "tips": "f08ad8", "dye": 0,
			"eye_shape": 1, "eyes": "e2487c", "left_eye": "f2ac34", "face": 2, "brows": 0,
			"outfit": 10, "hat": 8, "shoes": 2, "boots": "524e9a", "bottom": 0,
		},
	},
	{
		"id": "claude",
		"name": "Claude",
		"shortLabel": "Claude",
		"hand_side": 1,
		"umbrella_ramp": "fabric_amber",
		"recipe": {
			"hair": 13, "bangs": 14, "hair_color": "de7236", "tips": 0, "dye": 0,
			"eye_shape": 0, "eyes": "b85832", "left_eye": 0, "face": 0, "brows": 0,
			"outfit": 11, "hat": 9, "shoes": 0, "boots": "dfd0bc", "bottom": 0,
		},
	},
	{
		"id": "chatgpt",
		"name": "ChatGPT龙娘",
		"shortLabel": "龙娘",
		"hand_side": 1,
		"umbrella_ramp": "roof_lavender",
		"recipe": {
			"hair": 14, "bangs": 15, "hair_color": "eceaf8", "tips": 0, "dye": 0,
			"eye_shape": 3, "eyes": "9c8cc8", "left_eye": 0, "face": 0, "brows": 0,
			"outfit": 12, "hat": 10, "shoes": 2, "boots": "e8e4f6", "bottom": 0,
		},
	},
	{
		"id": "qwen",
		"name": "Qwen千问大小姐",
		"shortLabel": "千问",
		"hand_side": -1,
		"umbrella_ramp": "roof_lavender",
		"recipe": {
			"hair": 15, "bangs": 16, "hair_color": "6e7edc", "tips": 0, "dye": 0,
			"eye_shape": 2, "eyes": "5c6cc4", "left_eye": 0, "face": 2, "brows": 0,
			"outfit": 13, "hat": 11, "shoes": 2, "boots": "3b427a", "bottom": 0,
		},
	},
	{
		"id": "glm",
		"name": "GLM智谱娘",
		"shortLabel": "智谱娘",
		"hand_side": -1,
		"umbrella_ramp": "fabric_navy",
		"recipe": {
			"hair": 16, "bangs": 17, "hair_color": "32364a", "tips": "526e9c", "dye": 0,
			"eye_shape": 6, "eyes": "687ca6", "left_eye": 0, "face": 0, "brows": 1,
			"outfit": 14, "hat": 12, "shoes": 0, "boots": "303246", "bottom": 0,
		},
	},
]

const SLOTS_13 := [
	"front", "front_blink", "back", "sit", "sit_blink",
	"side", "side_blink", "side_left", "side_left_blink",
	"diag", "diag_blink", "diag_left", "diag_left_blink",
]

func _initialize() -> void:
	var maker := Maker.new()
	var base_dir := ProjectSettings.globalize_path("res://assets/characters/dev_presets")
	var brain_scratch := "/Users/char/.t3/userdata/providers/antigravity/ac0a3dfd6dddb20962cecff6ee5fe65e19d3923be20e52c5ab52ff877f7e4c32/antigravity-acp/brain/13731c74-2abd-40ff-942d-7a86a40b8837/scratch"

	var cw := 52
	var ch := 52
	var sheet := Image.create(15 * cw + 20, 5 * ch + 20, false, Image.FORMAT_RGBA8)
	sheet.fill(Color("#1A2220"))

	for row_i in PRESET_SPECS.size():
		var ps: Dictionary = PRESET_SPECS[row_i]
		var cid: String = ps["id"]
		var cdir := base_dir + "/" + cid
		DirAccess.make_dir_recursive_absolute(cdir)

		# Preserve existing persona/vfx/anim metadata from character.json if present
		var old_meta := {}
		var json_path := cdir + "/character.json"
		if FileAccess.file_exists(json_path):
			var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(json_path))
			if parsed is Dictionary:
				old_meta = parsed

		var r := Maker.new_recipe().merged(ps["recipe"], true)
		var pack := maker.generate(r, cid, ps["name"])
		if pack.is_empty():
			push_error("Failed to generate preset: " + cid)
			quit(1)
			return

		var images: Dictionary = pack["images"]
		var spec: Dictionary = pack["spec"]
		spec["schema"] = "mai_valley_character_v2"
		spec["shortLabel"] = ps["shortLabel"]
		spec["gameplayHidden"] = true
		spec["devPreset"] = true
		spec["hand_side"] = ps["hand_side"]
		spec["umbrella_ramp"] = ps["umbrella_ramp"]
		for keep_k in ["anim", "persona", "vfx"]:
			if old_meta.has(keep_k):
				spec[keep_k] = old_meta[keep_k]

		var textures_dict := {}
		for s_k in SLOTS_13:
			var fname := "%s_%s.png" % [cid, s_k]
			textures_dict[s_k] = fname
			var img: Image = images[s_k]
			img.save_png(cdir + "/" + fname)
		spec["textures"] = textures_dict

		var val := ValleyCharacterValidator.validate_pack_images(spec, images)
		if not val.ok or not val.warnings.is_empty():
			push_error("Validation failed for %s: errors=%s warnings=%s" % [cid, str(val.errors), str(val.warnings)])
			quit(1)
			return

		var jf := FileAccess.open(json_path, FileAccess.WRITE)
		jf.store_string(JSON.stringify(spec, "\t") + "\n")
		jf.close()
		print("Rebuilt clean NB3 modular dev_preset: ", cid, " (48x46 x 13 slots, 0 errors, 0 warnings)")

		# Draw 13 slots + Walk Diag + Walk Side onto 4x QA overview sheet!
		for col_i in SLOTS_13.size():
			var im_slot: Image = images[SLOTS_13[col_i]]
			sheet.blend_rect(im_slot, Rect2i(0, 0, 48, 46), Vector2i(10 + col_i * cw + 2, 10 + row_i * ch + 3))
		var walk_d := Limbs.compose_articulated_walk(Maker.build_pose_parts(pack["part_recipe"], 1), 1, 4, false)
		var walk_s := Limbs.compose_articulated_walk(Maker.build_pose_parts(pack["part_recipe"], 2), 2, 4, false)
		sheet.blend_rect(walk_d, Rect2i(0, 0, 48, 46), Vector2i(10 + 13 * cw + 2, 10 + row_i * ch + 3))
		sheet.blend_rect(walk_s, Rect2i(0, 0, 48, 46), Vector2i(10 + 14 * cw + 2, 10 + row_i * ch + 3))

	sheet.resize(sheet.get_width() * 3, sheet.get_height() * 3, Image.INTERPOLATE_NEAREST)
	sheet.save_png(brain_scratch + "/qa_nb3_rebuilt_5_presets_15cols.png")
	print("Saved 3x overview: ", brain_scratch + "/qa_nb3_rebuilt_5_presets_15cols.png")
	quit(0)
