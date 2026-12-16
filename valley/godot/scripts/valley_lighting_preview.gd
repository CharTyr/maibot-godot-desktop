extends RefCounted
## Mai Valley · Pure Visual-Only Lighting / Time-of-Day Preview (Camera & Decorate Modes)
## Strictly isolated from world_session.solar_hour, world clock, saves, journal, resident AI,
## natural phenomena, and Agent perception.

const PRESETS: Dictionary = {
	"dawn": 6.5,
	"day": 10.5,
	"dusk": 17.65,
	"night": 21.5,
}

const PRESET_ORDER: PackedStringArray = ["dawn", "day", "dusk", "night"]
const PRESET_LABELS: Dictionary = {
	"dawn": "晨",
	"day": "昼",
	"dusk": "昏",
	"night": "夜",
}
const PRESET_LABELS_LIST: PackedStringArray = ["晨", "昼", "昏", "夜"]

var _active: bool = false
var _preset: String = ""
var _preview_hour: float = -1.0


func is_active() -> bool:
	return _active


func set_preview_preset(p: String) -> bool:
	var key: String = p.strip_edges().to_lower()
	if key.is_empty() or key == "real" or key == "none" or key == "off":
		clear_preview()
		return false
	if not PRESETS.has(key):
		return false
	_active = true
	_preset = key
	_preview_hour = float(PRESETS[key])
	return true


func cycle_preview_preset() -> String:
	if not _active or _preset.is_empty() or not (PRESET_ORDER.has(_preset)):
		set_preview_preset(PRESET_ORDER[0])
		return PRESET_ORDER[0]
	var idx: int = PRESET_ORDER.find(_preset)
	var next_key: String = PRESET_ORDER[(idx + 1) % PRESET_ORDER.size()]
	set_preview_preset(next_key)
	return next_key


func set_preview_hour(h: float) -> void:
	if not is_finite(h):
		return
	_active = true
	_preview_hour = fposmod(h, 24.0)
	_preset = ""
	for k in PRESET_ORDER:
		if absf(_preview_hour - float(PRESETS[k])) < 0.01:
			_preset = k
			break


func clear_preview() -> void:
	_active = false
	_preset = ""
	_preview_hour = -1.0


func effective_render_hour(real_hour: float) -> float:
	if _active and is_finite(_preview_hour) and _preview_hour >= 0.0:
		return _preview_hour
	if is_finite(real_hour):
		return fposmod(real_hour, 24.0)
	return 10.5


func get_preset_label() -> String:
	if not _active:
		return ""
	if PRESET_LABELS.has(_preset):
		return String(PRESET_LABELS[_preset])
	if _preview_hour >= 5.0 and _preview_hour < 8.5:
		return "晨"
	if _preview_hour >= 8.5 and _preview_hour < 16.5:
		return "昼"
	if _preview_hour >= 16.5 and _preview_hour < 19.5:
		return "昏"
	return "夜"


func get_active_preset() -> String:
	return _preset if _active else ""


func should_suppress_phenomena() -> bool:
	return _active


func get_snapshot() -> Dictionary:
	return {
		"active": _active,
		"preset": get_active_preset(),
		"label": get_preset_label(),
		"preview_hour": _preview_hour if _active else -1.0,
	}
