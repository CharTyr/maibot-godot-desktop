extends SceneTree
## godot --headless --path valley/godot -s tools/isle_frontend_sfx_export.gd

const Boot = preload("res://scripts/isle/ui/isle_boot_audio.gd")
const Sfx = preload("res://scripts/isle/ui/isle_frontend_sfx.gd")
const OUTPUT := "/tmp/maivalley_astra_sfx"
const TITLE := ["title_hover", "title_hover", "title_robin_chirp", "title_panel_open", "title_depart"]
const DECK := [
	"save_deck_open", "cart_focus_occupied", "cart_focus_empty", "cart_write_seal",
	"cart_delete_arm", "cart_delete_eject", "cart_insert_enter", "save_deck_close",
]


static func showcase(cues: Array) -> PackedByteArray:
	var acc := PackedFloat32Array()
	var cursor := roundi(0.10 * Boot.SAMPLE_RATE)
	for cue in cues:
		var wav := Sfx.get_cached_cue(cue)
		var start := float(cursor) / Boot.SAMPLE_RATE
		cursor += wav.data.size() / 2 + roundi(0.28 * Boot.SAMPLE_RATE)
		acc.resize(cursor)
		Boot.mix_wav_into(acc, wav, start, Sfx.GAIN_DB[cue])
	return Boot.encode_mix(acc)


func _initialize() -> void:
	if DirAccess.make_dir_recursive_absolute(OUTPUT) != OK:
		push_error("Cannot create " + OUTPUT)
		quit(1)
		return
	var mixes := {
		"01_boot_sequence_4s.wav": Boot.render_boot_sequence_wav_bytes(),
		"02_title_ui_showcase.wav": showcase(TITLE),
		"03_cartridge_save_showcase.wav": showcase(DECK),
	}
	for filename in mixes:
		var path := OUTPUT.path_join(filename)
		var file := FileAccess.open(path, FileAccess.WRITE)
		var data: PackedByteArray = mixes[filename]
		if file == null or data.size() <= 44 or not file.store_buffer(data):
			push_error("Cannot write " + path)
			quit(1)
			return
		file.close()
		print(path, "  ", data.size(), " bytes")
	quit(0)
