extends RefCounted
class_name IsleFrontendSfx
## The title keys and deck share the same plastic shell as the boot switch.

const Pcm = preload("res://scripts/isle/ui/isle_frontend_pcm.gd")
const HOVER_GAP_MS := 60
const GAIN_DB := {
	"title_hover": -13.0,
	"title_depart": -5.0,
	"title_panel_open": -8.0,
	"title_robin_chirp": -10.0,
	"save_deck_open": -7.0,
	"save_deck_close": -7.0,
	"cart_focus_occupied": -10.0,
	"cart_focus_empty": -10.0,
	"cart_insert_enter": -5.0,
	"cart_write_seal": -6.0,
	"cart_delete_arm": -7.0,
	"cart_delete_eject": -6.0,
}
static var _cache: Dictionary = {}
static var _last_hover_ms := -HOVER_GAP_MS


static func play_frontend_sfx(cue: String, ctx: Node) -> void:
	if not is_instance_valid(ctx) or not ctx.is_inside_tree() or not GAIN_DB.has(cue):
		return
	if ValleyPocketUiTheme.sfx_volume_level == "off" or not ValleyPocketUiTheme._is_audio_enabled(ctx):
		return
	if cue == "title_hover":
		var now := Time.get_ticks_msec()
		if now - _last_hover_ms < HOVER_GAP_MS:
			return
		_last_hover_ms = now
	# The existing UI player ring outlives the viewport being replaced on entry.
	ValleyPocketUiTheme.play_ui_stream(cue, ctx, get_cached_cue(cue), GAIN_DB[cue])


static func get_cached_cue(cue: String) -> AudioStreamWAV:
	if not _cache.has(cue) and GAIN_DB.has(cue):
		_cache[cue] = _synthesize(cue)
	return _cache.get(cue) as AudioStreamWAV


static func _synthesize(cue: String) -> AudioStreamWAV:
	var v: Pcm
	match cue:
		"title_hover":
			v = Pcm.new(0.034)
			v.strike(0.0, 625, 0.54, 0.004, 1.8)
			v.strike(0.006, 355, 0.25, 0.005)
			return v.finish(0.24, 1.2, 8, 3050)
		"title_robin_chirp":
			v = Pcm.new(0.16)
			v.robin(0.0, 1.0)
			return v.finish(0.35, 3, 9, 3350)
		"title_depart":
			v = Pcm.new(0.57)
			v.strike(0.0, 151, 1.0, 0.019)
			v.strike(0.013, 474, 0.44, 0.007)
			# G–D opens out into C–E–G, with the upper pair slightly behind the bass.
			v.tine(0.038, 196.00, 0.45, 0.127)
			v.tine(0.047, 293.66, 0.38, 0.117)
			v.tine(0.149, 261.63, 0.49, 0.162)
			v.tine(0.162, 329.63, 0.42, 0.145)
			v.tine(0.176, 392.00, 0.36, 0.157)
			return v.finish(0.58, 1, 88, 3350)
		"title_panel_open":
			v = Pcm.new(0.114)
			v.strike(0.0, 458, 0.85, 0.009)
			v.strike(0.009, 1090, 0.36, 0.005)
			v.strike(0.042, 306, 0.61, 0.012, 0.92)
			return v.finish(0.47, 0.8, 15, 3720)
		"save_deck_open":
			# Allow the title key to move before the bay spring releases.
			v = Pcm.new(0.235)
			v.strike(0.059, 204, 0.94, 0.017)
			v.glide(0.069, 0.085, 260, 430, 0.12)
			v.strike(0.142, 524, 0.55, 0.009)
			v.strike(0.151, 812, 0.26, 0.007)
			return v.finish(0.49, 1, 22, 3550)
		"save_deck_close":
			v = Pcm.new(0.18)
			v.strike(0.0, 396, 0.58, 0.009)
			v.glide(0.005, 0.068, 345, 200, 0.16)
			v.strike(0.064, 136, 1.0, 0.022, 0.36)
			v.strike(0.077, 483, 0.24, 0.006)
			return v.finish(0.48, 1.2, 30, 3000)
		"cart_focus_occupied":
			v = Pcm.new(0.087)
			v.strike(0.0, 340, 0.92, 0.010)
			v.strike(0.012, 807, 0.48, 0.006)
			v.tine(0.014, 1290, 0.16, 0.013, 0.001)
			return v.finish(0.44, 0.9, 13, 3650)
		"cart_focus_empty":
			v = Pcm.new(0.127)
			v.strike(0.0, 184, 0.90, 0.021, 0.44)
			v.strike(0.004, 417, 0.36, 0.014, 0.24)
			return v.finish(0.40, 1.5, 20, 3050)
		"cart_insert_enter":
			v = Pcm.new(0.418)
			v.strike(0.0, 128, 1.0, 0.024)
			v.strike(0.008, 355, 0.60, 0.012)
			v.strike(0.065, 622, 0.86, 0.009, 0.83)
			v.strike(0.076, 908, 0.38, 0.005)
			v.tine(0.094, 329.63, 0.47, 0.115)
			v.tine(0.113, 493.88, 0.39, 0.102)
			return v.finish(0.62, 1.2, 63, 3550)
		"cart_write_seal":
			v = Pcm.new(0.39)
			for j in range(5):
				v.strike(j * 0.017, 660 + 98 * j, 0.45 if j % 2 == 0 else 0.28, 0.004, 1.1)
			v.tine(0.086, 523.25, 0.55, 0.073)
			v.tine(0.158, 659.25, 0.48, 0.089)
			return v.finish(0.49, 0.8, 51, 3580)
		"cart_delete_arm":
			v = Pcm.new(0.197)
			v.strike(0.0, 297, 0.80, 0.014)
			v.strike(0.081, 218, 0.96, 0.018)
			v.strike(0.089, 497, 0.23, 0.009)
			return v.finish(0.47, 1, 21, 3120)
		"cart_delete_eject":
			v = Pcm.new(0.286)
			v.strike(0.0, 225, 0.88, 0.013)
			v.glide(0.012, 0.049, 244, 652, 0.49, 80)
			v.strike(0.058, 700, 0.63, 0.009)
			v.glide(0.079, 0.195, 856, 184, 0.23, -95)
			return v.finish(0.54, 1, 27, 3490)
	return null
