extends RefCounted
class_name IsleTabletopStarter
## Built-in 《潮桥湾》 Dual-Game 3D Tabletop Starter Box loader & bundle cache.
## Loads the real 17-sketch / 198-instance / 16-stop Tidebridge voxel woodcraft dataset
## from `res://assets/tabletop/starter_tidebridge.json` (strictly outside assets/isle_data/).

const Schema = preload("res://scripts/isle/tabletop/isle_tabletop_schema.gd")

const STARTER_TIDEBRIDGE_PATH: String = "res://assets/tabletop/starter_tidebridge.json"
const TIDEBRIDGE_BOX_ID: String = "box_tidebridge_v1"
const GAME_TIDE_BEACON_RACE: String = "tide_beacon_race"
const GAME_HARBOR_SECRET_CARDS: String = "harbor_secret_cards"

static var _cached_full_box: Dictionary = {}
static var _cached_packed: Dictionary = {}


static func load_tidebridge_full_box() -> Dictionary:
	if not _cached_full_box.is_empty():
		return _cached_full_box.duplicate(true)
	if not FileAccess.file_exists(STARTER_TIDEBRIDGE_PATH):
		push_error("IsleTabletopStarter: missing %s" % STARTER_TIDEBRIDGE_PATH)
		return {}
	var raw := FileAccess.get_file_as_string(STARTER_TIDEBRIDGE_PATH)
	var parser := JSON.new()
	if parser.parse(raw) != OK or not (parser.data is Dictionary):
		push_error("IsleTabletopStarter: failed to parse %s: %s" % [STARTER_TIDEBRIDGE_PATH, parser.get_error_message()])
		return {}
	_cached_full_box = (parser.data as Dictionary).duplicate(true)
	return _cached_full_box.duplicate(true)


static func _ensure_tidebridge_packed_cached() -> Dictionary:
	if not _cached_packed.is_empty():
		return _cached_packed
	var full_box := load_tidebridge_full_box()
	if full_box.is_empty():
		return {"ok": false, "error": "starter_missing"}
	var packed := Schema.pack_box_to_bundles(full_box)
	if not bool(packed.get("ok", false)):
		push_error("IsleTabletopStarter: pack_box_to_bundles failed: %s" % str(packed))
		return packed
	_cached_packed = packed
	return _cached_packed


static func is_tidebridge_starter_ready() -> bool:
	## Read-only readiness check: runs real starter load + bundle pack/validation once to warm cache,
	## then returns cached readiness without deep-copying the 198-instance bundle dictionary.
	if not _cached_packed.is_empty():
		return bool(_cached_packed.get("ok", false))
	var packed := _ensure_tidebridge_packed_cached()
	return bool(packed.get("ok", false))


static func load_tidebridge_packed() -> Dictionary:
	var packed := _ensure_tidebridge_packed_cached()
	if not bool(packed.get("ok", false)):
		return packed
	return _cached_packed.duplicate(true)


static func build_tidebridge_appearance_blueprint() -> Dictionary:
	## Procedural 3D tabletop box shell appearance blueprint (Layer 1 identity != box_version_hash).
	return {
		"archetype": "ugc_primitive_assembly",
		"default_seed": 101,
		"fp": [2, 2],
		"glass_mode": "warm",
		"mount": "surface",
		"name": "潮桥湾木盒",
		"place": "surface",
		"primitives": [
			{"kind": "chamfer_box", "pos": [0.0, 0.08, 0.0], "ramp": "wood_dark", "size": [0.46, 0.14, 0.38]},
			{"kind": "chamfer_box", "pos": [0.0, 0.16, 0.0], "ramp": "brass_gold", "size": [0.48, 0.03, 0.40]},
			{"kind": "chamfer_box", "pos": [0.0, 0.19, 0.0], "ramp": "fabric_teal", "size": [0.40, 0.03, 0.32]},
		],
	}
