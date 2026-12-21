extends RefCounted
class_name IsleHomeEval
## Legacy v6-v8 Save Compatibility Container for `home_eval`.
## Home grading (HHA / 家装评鉴) has been intentionally retired so players and AI partners can
## decorate freely without scores, Feng Shui rules, or Sunday evaluation letters.
## Preserves strict lossless `from_dict` / `to_dict` / `validate_state` round-tripping for existing saves.

const TROPHY_TIERS: Array[Dictionary] = [
	{"id": "tier_10k", "min_score": 10000, "item_id": "hha_pennant"},
	{"id": "tier_20k", "min_score": 20000, "item_id": "hha_plaque_bronze"},
	{"id": "tier_30k", "min_score": 30000, "item_id": "hha_plaque_silver"},
	{"id": "tier_50k", "min_score": 50000, "item_id": "hha_plaque_gold"},
	{"id": "tier_70k", "min_score": 70000, "item_id": "hha_trophy_bronze"},
	{"id": "tier_100k", "min_score": 100000, "item_id": "hha_trophy_silver"},
	{"id": "tier_150k", "min_score": 150000, "item_id": "hha_trophy_gold"},
]

var last_scored_week_id: int = -1
var last_score: int = 0
var best_score: int = 0
var last_rank: String = ""
var awarded_tiers: Array[String] = []
var last_report: Dictionary = {}
var _import_errors: Array[String] = []


func reset_fresh() -> void:
	last_scored_week_id = -1
	last_score = 0
	best_score = 0
	last_rank = ""
	awarded_tiers.clear()
	last_report.clear()
	_import_errors.clear()


func evaluate_home(_home: Variant = null, _db: Variant = null, _season_id: String = "summer") -> Dictionary:
	var out := {
		"ok": true,
		"eligible": false,
		"disabled": true,
		"total_score": 0,
		"rank": "",
		"unlocked_rooms": [],
		"rooms": {},
	}
	last_report = out
	return out


func settle_sunday_if_due(
	_sunday_dk: int,
	_cur_dk: int,
	_hw_dk: int,
	_home: Variant = null,
	_db: Variant = null,
	_mailbox: Variant = null,
	_season_id: String = "summer"
) -> Dictionary:
	return {"ok": true, "settled": false, "disabled": true}


func validate_state() -> Array[String]:
	var errs: Array[String] = _import_errors.duplicate()
	if last_score < 0 or best_score < 0 or best_score < last_score:
		errs.append("invalid_hha_score")
	if not (last_rank in ["", "B", "A", "S"]):
		errs.append("invalid_hha_rank_%s" % last_rank)
	if awarded_tiers.size() > TROPHY_TIERS.size():
		errs.append("excess_trophy_tiers")
	else:
		for i in range(awarded_tiers.size()):
			var expected_tid := String(TROPHY_TIERS[i]["id"])
			if awarded_tiers[i] != expected_tid:
				errs.append("non_contiguous_trophy_tier_at_%d_got_%s_expected_%s" % [i, awarded_tiers[i], expected_tid])
				break
	return errs


func to_dict() -> Dictionary:
	return {
		"last_scored_week_id": last_scored_week_id,
		"last_score": last_score,
		"best_score": best_score,
		"last_rank": last_rank,
		"awarded_tiers": awarded_tiers.duplicate(),
	}


func from_dict(d: Dictionary) -> void:
	reset_fresh()
	if d.is_empty():
		return
	last_scored_week_id = int(d.get("last_scored_week_id", -1))
	last_score = int(d.get("last_score", 0))
	best_score = int(d.get("best_score", last_score))
	last_rank = String(d.get("last_rank", ""))
	var at_v: Variant = d.get("awarded_tiers", [])
	if at_v is Array:
		for tv in (at_v as Array):
			awarded_tiers.append(String(tv))
	else:
		_import_errors.append("invalid_awarded_tiers_type")
