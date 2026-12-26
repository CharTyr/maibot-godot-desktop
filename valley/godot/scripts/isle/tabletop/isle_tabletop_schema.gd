extends RefCounted
class_name IsleTabletopSchema
## Pure static data contract, validation, licensing, lineage, bundle packing/assembly,
## play-view stripping, and effective dice probability math for MaiValley UGC Tabletop Boxes.
##
## Parity invariants (100% aligned with Harbor Worker TS):
##   - SCHEMA_VERSION = 1, MAX_BLOB_BYTES = 24576 (manifest, sketch bundles, layout bundles)
##   - Four-layer identity: appearance_bp_hash != box_version_hash != item_uid != table_id
##   - Zero opaque pure black, zero forbidden currency terms, static DoS bounds, whitelisted rule AST.

const IsleSaveScript = preload("res://scripts/isle/core/isle_save.gd")

const SCHEMA_VERSION: int = 1
const MAX_BLOB_BYTES: int = 24576
const MAX_SKETCH_BUNDLES: int = 4
const MAX_LAYOUT_BUNDLES: int = 4
const MAX_LAYOUT_INSTANCES: int = 256
const MAX_GAMES_PER_BOX: int = 8
const MAX_STOPS: int = 64
const MAX_PIECE_TEMPLATES: int = 32
const MAX_CARD_TEMPLATES: int = 64
const MAX_DECK_CARDS: int = 120
const MAX_DICE_TEMPLATES: int = 12
const MAX_DIE_FACES: int = 24
const MAX_RULES_PER_GAME: int = 48
const MAX_CONDS_PER_RULE: int = 8
const MAX_ACTIONS_PER_RULE: int = 8
const MAX_VARS: int = 32
const MAX_PLAYERS: int = 8
const MAX_STEPS_PER_ACTION: int = 64
const MAX_ANCESTORS: int = 16
const MAX_JSON_DEPTH: int = 16
const MAX_JSON_NODES: int = 8192
const MAX_TEXT_LEN: int = 640
const MAX_SKETCH_RLE_LEN: int = 3600

const LICENSES: PackedStringArray = ["play_only", "allow_copy", "allow_remix"]
const PLAY_MODES: PackedStringArray = ["free", "rules"]
const BOARD_KINDS: PackedStringArray = ["flat", "voxel_3d"]
const TARGET_KINDS: PackedStringArray = ["none", "stop", "piece", "player", "card"]
const SKILL_TRIGGERS: PackedStringArray = ["active", "passive"]
const CMP_OPS: PackedStringArray = ["==", "!=", "<", "<=", ">", ">="]

const RULE_EVENTS: PackedStringArray = [
	"game_start",
	"turn_start",
	"turn_end",
	"piece_move",
	"piece_skill",
	"card_play",
	"card_draw",
	"dice_roll",
	"stop_enter",
	"stop_leave",
	"score_change",
	"var_change",
	"table_answer_submitted",
	"world_weather_changed",
	"world_time_phase",
	"world_tide_changed",
	"world_wind_changed",
	"world_actor_emote",
	"world_actor_action",
]

const WORLD_EVENTS: PackedStringArray = [
	"world_weather_changed",
	"world_time_phase",
	"world_tide_changed",
	"world_wind_changed",
	"world_actor_emote",
	"world_actor_action",
]

const RULE_COND_OPS: PackedStringArray = [
	"turn_is",
	"phase_is",
	"var_cmp",
	"score_cmp",
	"piece_attr_cmp",
	"piece_at",
	"stop_has_tag",
	"hand_count_cmp",
	"card_has_tag",
	"dice_face_is",
	"dice_tag_has",
	"answer_equals",
	"world_weather_is",
	"world_time_is",
	"world_tide_is",
	"world_wind_cmp",
	"player_count_cmp",
	"and",
	"or",
	"not",
]

const RULE_ACTION_OPS: PackedStringArray = [
	"move_piece",
	"spawn_piece",
	"remove_piece",
	"set_piece_attr",
	"add_piece_attr",
	"draw_card",
	"discard_card",
	"reveal_card",
	"shuffle_deck",
	"roll_dice",
	"add_stop_tag",
	"remove_stop_tag",
	"add_score",
	"set_var",
	"add_var",
	"set_dice_mod",
	"next_turn",
	"skip_next_turn",
	"set_phase",
	"emit_public_notice",
	"emit_private_notice",
	"declare_winner",
]

const RULES_MODE_PLAYER_OPS: PackedStringArray = [
	"move_piece",
	"use_skill",
	"play_card",
	"draw_card",
	"roll_dice",
	"submit_answer",
	"end_turn",
]

const FREE_MODE_PLAYER_OPS: PackedStringArray = [
	"free_move_piece",
	"free_spawn_piece",
	"free_remove_piece",
	"free_set_piece_attr",
	"free_draw_card",
	"free_play_card",
	"free_discard_card",
	"free_reveal_card",
	"free_shuffle_deck",
	"free_roll_dice",
	"free_toggle_stop_tag",
	"free_add_score",
	"free_set_var",
	"free_next_turn",
]

const RUNTIME_HELPER_KEYS: PackedStringArray = [
	"box_version_hash",
	"permissions",
	"can_edit",
	"can_copy",
	"can_remix",
	"play_view_only",
	"edit_source_stripped",
]


static func is_sha256_hex(s: String) -> bool:
	return IsleSaveScript._is_sha256_hex(s.strip_edges().to_lower())


static func canonical_json(val: Variant) -> String:
	return IsleSaveScript._canonical_str(val)


static func compute_hash(val: Variant) -> String:
	return canonical_json(val).sha256_text()


static func byte_size(val: Variant) -> int:
	return canonical_json(val).to_utf8_buffer().size()


static func strip_runtime_fields(box: Dictionary) -> Dictionary:
	var out := box.duplicate(true)
	for rk in RUNTIME_HELPER_KEYS:
		out.erase(rk)
	return out


static func compute_manifest_hash(box: Dictionary) -> String:
	var clean := strip_runtime_fields(box)
	if clean.get("board") is Dictionary:
		var b := (clean["board"] as Dictionary).duplicate(true)
		b.erase("inline_sketches")
		b.erase("inline_instances")
		clean["board"] = b
	return compute_hash(clean)


static func _forbidden_terms() -> PackedStringArray:
	var t_bell := String.chr(0x94C3) + String.chr(0x94B1)
	var t_li := String.chr(0x91CC) + String.chr(0x6570)
	var t_mile_plus := String.chr(0x91CC) + String.chr(0x7A0B) + "+"
	var t_mile_ex := String.chr(0x91CC) + String.chr(0x7A0B) + String.chr(0x5151) + String.chr(0x6362)
	return PackedStringArray([t_bell, t_li, t_mile_plus, t_mile_ex])


static func contains_forbidden_word(text: String) -> bool:
	if text.is_empty():
		return false
	for term in _forbidden_terms():
		if text.find(term) != -1:
			return true
	return false


static func is_pure_black_hex(raw: String) -> bool:
	var s := raw.strip_edges()
	if not s.begins_with("#"):
		return false
	var hex_part := s.substr(1).to_lower()
	var n := hex_part.length()
	if n != 3 and n != 6 and n != 8:
		return false
	for i in range(n):
		var c := hex_part.unicode_at(i)
		var is_hex := (c >= 48 and c <= 57) or (c >= 97 and c <= 102)
		if not is_hex:
			return false
	if n == 3:
		return hex_part.hex_to_int() == 0
	if n == 6:
		return hex_part.hex_to_int() == 0
	var rgb_val := hex_part.substr(0, 6).hex_to_int()
	var alpha_val := hex_part.substr(6, 2).hex_to_int()
	return rgb_val == 0 and alpha_val > 0


static func _is_valid_color_hex(raw: String) -> bool:
	var s := raw.strip_edges()
	if not s.begins_with("#"):
		return false
	var hex_part := s.substr(1)
	var n := hex_part.length()
	if n != 6 and n != 8:
		return false
	for i in range(n):
		var c := hex_part.unicode_at(i)
		var is_hex := (c >= 48 and c <= 57) or (c >= 65 and c <= 70) or (c >= 97 and c <= 102)
		if not is_hex:
			return false
	return not is_pure_black_hex(s)


static func _is_finite_number(v: Variant) -> bool:
	if v is int:
		return true
	if v is float:
		var fv := float(v)
		return is_finite(fv) and not is_nan(fv)
	return false


static func _is_int_like(v: Variant) -> bool:
	if v is int:
		return true
	if v is float:
		var fv := float(v)
		return is_finite(fv) and not is_nan(fv) and absf(fv - roundf(fv)) < 0.000001
	return false


static func _scan_json_safety(v: Variant, depth: int, st: Dictionary, allow_long_rle_key: String = "") -> void:
	if not bool(st["ok"]):
		return
	if depth > MAX_JSON_DEPTH:
		st["ok"] = false
		st["error"] = "json_depth_exceeded"
		return
	st["nodes"] = int(st["nodes"]) + 1
	if int(st["nodes"]) > MAX_JSON_NODES:
		st["ok"] = false
		st["error"] = "json_nodes_exceeded"
		return
	match typeof(v):
		TYPE_FLOAT:
			var f := float(v)
			if is_nan(f) or is_inf(f):
				st["ok"] = false
				st["error"] = "non_finite_number"
		TYPE_STRING:
			var sv := String(v)
			var lim := MAX_SKETCH_RLE_LEN if allow_long_rle_key == "rle" else MAX_TEXT_LEN
			if sv.length() > lim:
				st["ok"] = false
				st["error"] = "string_too_long"
				return
			if contains_forbidden_word(sv):
				st["ok"] = false
				st["error"] = "forbidden_word"
				return
			if is_pure_black_hex(sv):
				st["ok"] = false
				st["error"] = "forbidden_pure_black"
				return
		TYPE_ARRAY:
			for it in (v as Array):
				_scan_json_safety(it, depth + 1, st, "")
				if not bool(st["ok"]):
					return
		TYPE_DICTIONARY:
			var d := v as Dictionary
			for k in d.keys():
				var ks := String(k)
				if ks.length() > 96:
					st["ok"] = false
					st["error"] = "key_too_long"
					return
				if contains_forbidden_word(ks):
					st["ok"] = false
					st["error"] = "forbidden_word"
					return
				_scan_json_safety(d[k], depth + 1, st, ks)
				if not bool(st["ok"]):
					return


static func _validate_cond(cond_v: Variant, depth: int) -> Dictionary:
	if depth > 4:
		return {"ok": false, "error": "cond_depth_exceeded"}
	if not (cond_v is Dictionary):
		return {"ok": false, "error": "invalid_cond_type"}
	var cd := cond_v as Dictionary
	var op := String(cd.get("op", "")).strip_edges()
	if not (op in RULE_COND_OPS):
		return {"ok": false, "error": "unknown_cond_op", "op": op}
	if op in ["var_cmp", "score_cmp", "piece_attr_cmp", "hand_count_cmp", "world_wind_cmp", "player_count_cmp"]:
		var cmp_s := String(cd.get("cmp", "==")).strip_edges()
		if not (cmp_s in CMP_OPS):
			return {"ok": false, "error": "invalid_cmp_op", "cmp": cmp_s}
	if op in ["and", "or"]:
		var subs: Variant = cd.get("conds", null)
		if not (subs is Array) or (subs as Array).is_empty() or (subs as Array).size() > MAX_CONDS_PER_RULE:
			return {"ok": false, "error": "invalid_compound_conds"}
		for sub in (subs as Array):
			var sr := _validate_cond(sub, depth + 1)
			if not bool(sr.get("ok", false)):
				return sr
	elif op == "not":
		var inner_v: Variant = cd.get("cond", null)
		var nr := _validate_cond(inner_v, depth + 1)
		if not bool(nr.get("ok", false)):
			return nr
	return {"ok": true}


static func _validate_cond_list(raw_v: Variant, ctx_name: String) -> Dictionary:
	if raw_v == null:
		return {"ok": true}
	if not (raw_v is Array):
		return {"ok": false, "error": "invalid_cond_list", "context": ctx_name}
	var arr := raw_v as Array
	if arr.size() > MAX_CONDS_PER_RULE:
		return {"ok": false, "error": "too_many_conds", "context": ctx_name}
	for cv in arr:
		var r := _validate_cond(cv, 0)
		if not bool(r.get("ok", false)):
			r["context"] = ctx_name
			return r
	return {"ok": true}


static func _validate_action_list(raw_v: Variant, ctx_name: String) -> Dictionary:
	if raw_v == null:
		return {"ok": true}
	if not (raw_v is Array):
		return {"ok": false, "error": "invalid_action_list", "context": ctx_name}
	var arr := raw_v as Array
	if arr.size() > MAX_ACTIONS_PER_RULE:
		return {"ok": false, "error": "too_many_actions", "context": ctx_name}
	for av in arr:
		if not (av is Dictionary):
			return {"ok": false, "error": "invalid_action_type", "context": ctx_name}
		var ad := av as Dictionary
		var op := String(ad.get("op", "")).strip_edges()
		if not (op in RULE_ACTION_OPS):
			return {"ok": false, "error": "unknown_action_op", "op": op, "context": ctx_name}
		if op == "set_dice_mod":
			var d_v: Variant = ad.get("delta", 0.0)
			if not _is_finite_number(d_v):
				return {"ok": false, "error": "invalid_dice_mod_delta", "context": ctx_name}
	return {"ok": true}


# ==============================================================================
# Effective Dice Weights & Normalized Probabilities (Advisor Red Line #2)
# Shared single source of truth for UI display, Agent observation, and sampling.
# ==============================================================================
static func compute_effective_dice(die_def: Dictionary, modifiers: Array = []) -> Dictionary:
	var die_id := String(die_def.get("id", "")).strip_edges()
	var faces_v: Variant = die_def.get("faces", null)
	if not (faces_v is Array) or (faces_v as Array).is_empty():
		return {"ok": false, "error": "invalid_dice_faces", "die_id": die_id, "total_weight": 0.0, "faces": []}
	var faces_in := faces_v as Array
	if faces_in.size() > MAX_DIE_FACES:
		return {"ok": false, "error": "too_many_die_faces", "die_id": die_id, "total_weight": 0.0, "faces": []}

	var interim: Array[Dictionary] = []
	var total_weight: float = 0.0
	for fv in faces_in:
		if not (fv is Dictionary):
			return {"ok": false, "error": "invalid_die_face", "die_id": die_id, "total_weight": 0.0, "faces": []}
		var fd := fv as Dictionary
		var fid := String(fd.get("id", "")).strip_edges()
		var base_w_v: Variant = fd.get("weight", 1.0)
		if fid.is_empty() or not _is_finite_number(base_w_v):
			return {"ok": false, "error": "invalid_die_face_weight", "die_id": die_id, "total_weight": 0.0, "faces": []}
		var base_w: float = float(base_w_v)
		if base_w < 0.0:
			return {"ok": false, "error": "negative_base_die_weight", "die_id": die_id, "total_weight": 0.0, "faces": []}
		var f_tags: Array[String] = []
		if fd.get("tags") is Array:
			for tv in (fd["tags"] as Array):
				var ts := String(tv).strip_edges()
				if not ts.is_empty() and not f_tags.has(ts):
					f_tags.append(ts)
		var eff_w: float = base_w
		for mod_v in modifiers:
			if not (mod_v is Dictionary):
				continue
			var md := mod_v as Dictionary
			var m_die := String(md.get("die_id", "")).strip_edges()
			if not m_die.is_empty() and m_die != "*" and m_die != die_id:
				continue
			var m_fid := String(md.get("face_id", "")).strip_edges()
			var m_tag := String(md.get("face_tag", "")).strip_edges()
			var matched := false
			if not m_fid.is_empty():
				matched = (m_fid == "*" or m_fid == fid)
			elif not m_tag.is_empty():
				matched = f_tags.has(m_tag)
			else:
				matched = true
			if matched:
				var delta_v: Variant = md.get("delta", 0.0)
				if _is_finite_number(delta_v):
					eff_w += float(delta_v)
		eff_w = maxf(0.0, eff_w)
		total_weight += eff_w
		interim.append({
			"id": fid,
			"label": String(fd.get("label", fid)),
			"icon": String(fd.get("icon", "dice")),
			"value": fd.get("value", 0),
			"tags": f_tags,
			"base_weight": base_w,
			"effective_weight": eff_w,
			"effects": (fd.get("effects", []) as Array).duplicate(true) if fd.get("effects") is Array else [],
		})

	if not is_finite(total_weight) or total_weight <= 0.0:
		return {
			"ok": false,
			"error": "invalid_dice_zero_weight",
			"die_id": die_id,
			"total_weight": 0.0,
			"faces": [],
		}

	var out_faces: Array[Dictionary] = []
	for item in interim:
		var ew := float(item["effective_weight"])
		var prob := ew / total_weight
		item["probability"] = prob
		item["probability_pct"] = round(prob * 10000.0) / 100.0
		out_faces.append(item)

	return {
		"ok": true,
		"die_id": die_id,
		"name": String(die_def.get("name", die_id)),
		"color_hex": String(die_def.get("color_hex", "#E6CA8A")),
		"total_weight": total_weight,
		"faces": out_faces,
	}


# ==============================================================================
# Manifest Validation (Static DoS, Budgets, Forbidden Words, Whitelist AST)
# ==============================================================================
static func validate_box_manifest(box: Dictionary, check_byte_budget: bool = true) -> Dictionary:
	var clean := strip_runtime_fields(box)
	var scan_st := {"ok": true, "nodes": 0, "error": ""}
	_scan_json_safety(clean, 0, scan_st)
	if not bool(scan_st["ok"]):
		return {"ok": false, "error": String(scan_st["error"])}

	if not _is_int_like(clean.get("schema_version", 0)) or int(clean.get("schema_version", 0)) != SCHEMA_VERSION:
		return {"ok": false, "error": "unsupported_schema_version"}

	var box_id := String(clean.get("box_id", "")).strip_edges()
	if box_id.is_empty() or box_id.length() > 64:
		return {"ok": false, "error": "invalid_box_id"}
	var title := String(clean.get("title", "")).strip_edges()
	if title.is_empty() or title.length() > 48:
		return {"ok": false, "error": "invalid_title"}
	var summary := String(clean.get("summary", "")).strip_edges()
	if summary.length() > 240:
		return {"ok": false, "error": "summary_too_long"}
	if not _is_int_like(clean.get("box_version", 0)) or int(clean.get("box_version", 0)) < 1:
		return {"ok": false, "error": "invalid_box_version"}
	var app_hash := String(clean.get("appearance_bp_hash", "")).strip_edges()
	if not app_hash.is_empty() and app_hash.length() > 64:
		return {"ok": false, "error": "invalid_appearance_bp_hash"}

	var lic := String(clean.get("license", "")).strip_edges()
	if not (lic in LICENSES):
		return {"ok": false, "error": "invalid_license", "license": lic}

	# Lineage validation
	var lin_v: Variant = clean.get("lineage", null)
	if not (lin_v is Dictionary):
		return {"ok": false, "error": "missing_lineage"}
	var lin := lin_v as Dictionary
	var orig_fp := String(lin.get("original_author_fp", "")).strip_edges()
	var orig_name := String(lin.get("original_author_name", "")).strip_edges()
	var cur_fp := String(lin.get("current_author_fp", "")).strip_edges()
	var cur_name := String(lin.get("current_author_name", "")).strip_edges()
	if orig_fp.is_empty() or orig_name.is_empty() or cur_fp.is_empty() or cur_name.is_empty():
		return {"ok": false, "error": "incomplete_lineage_author"}
	var orig_hash := String(lin.get("original_box_hash", "")).strip_edges()
	if not orig_hash.is_empty() and not is_sha256_hex(orig_hash):
		return {"ok": false, "error": "invalid_original_box_hash"}
	var forked_hash := String(lin.get("forked_from_hash", "")).strip_edges()
	if not forked_hash.is_empty() and not is_sha256_hex(forked_hash):
		return {"ok": false, "error": "invalid_forked_from_hash"}
	var anc_v: Variant = lin.get("ancestors", [])
	if not (anc_v is Array):
		return {"ok": false, "error": "invalid_ancestors_type"}
	var anc_arr := anc_v as Array
	if anc_arr.size() > MAX_ANCESTORS:
		return {"ok": false, "error": "ancestors_exceed_cap"}
	for av in anc_arr:
		if not (av is Dictionary):
			return {"ok": false, "error": "invalid_ancestor_entry"}
		var ad := av as Dictionary
		if String(ad.get("author_fp", "")).strip_edges().is_empty() or not is_sha256_hex(String(ad.get("box_hash", ""))):
			return {"ok": false, "error": "invalid_ancestor_fields"}

	# Board validation
	var board_v: Variant = clean.get("board", null)
	if not (board_v is Dictionary):
		return {"ok": false, "error": "missing_board"}
	var board := board_v as Dictionary
	var bkind := String(board.get("kind", "flat")).strip_edges()
	if not (bkind in BOARD_KINDS):
		return {"ok": false, "error": "invalid_board_kind"}
	var gw := int(board.get("grid_w", 0))
	var gh := int(board.get("grid_h", 0))
	if gw < 1 or gw > 32 or gh < 1 or gh > 32:
		return {"ok": false, "error": "invalid_board_grid_size"}

	var stops_v: Variant = board.get("stops", null)
	if not (stops_v is Array) or (stops_v as Array).is_empty() or (stops_v as Array).size() > MAX_STOPS:
		return {"ok": false, "error": "invalid_stops_count"}
	var stop_ids: Dictionary = {}
	var stops_arr := stops_v as Array
	for sv in stops_arr:
		if not (sv is Dictionary):
			return {"ok": false, "error": "invalid_stop_entry"}
		var sd := sv as Dictionary
		var sid := String(sd.get("id", "")).strip_edges()
		if sid.is_empty() or stop_ids.has(sid):
			return {"ok": false, "error": "duplicate_or_empty_stop_id", "stop_id": sid}
		var pos_v: Variant = sd.get("pos", null)
		if not (pos_v is Array) or (pos_v as Array).size() != 3:
			return {"ok": false, "error": "invalid_stop_pos", "stop_id": sid}
		for pv in (pos_v as Array):
			if not _is_finite_number(pv):
				return {"ok": false, "error": "invalid_stop_pos_num", "stop_id": sid}
		stop_ids[sid] = true
	for sv2 in stops_arr:
		var sd2 := sv2 as Dictionary
		var nbs_v: Variant = sd2.get("neighbours", [])
		if not (nbs_v is Array):
			return {"ok": false, "error": "invalid_stop_neighbours"}
		for nb in (nbs_v as Array):
			var nbs := String(nb).strip_edges()
			if not stop_ids.has(nbs):
				return {"ok": false, "error": "unknown_stop_neighbour", "neighbour": nbs}

	var sk_hashes_v: Variant = board.get("sketch_bundle_hashes", [])
	if not (sk_hashes_v is Array) or (sk_hashes_v as Array).size() > MAX_SKETCH_BUNDLES:
		return {"ok": false, "error": "invalid_sketch_bundle_hashes"}
	for sh in (sk_hashes_v as Array):
		if not is_sha256_hex(String(sh)):
			return {"ok": false, "error": "invalid_sketch_bundle_hash"}

	var ly_hashes_v: Variant = board.get("layout_bundle_hashes", [])
	if not (ly_hashes_v is Array) or (ly_hashes_v as Array).size() > MAX_LAYOUT_BUNDLES:
		return {"ok": false, "error": "invalid_layout_bundle_hashes"}
	for lh in (ly_hashes_v as Array):
		if not is_sha256_hex(String(lh)):
			return {"ok": false, "error": "invalid_layout_bundle_hash"}

	if board.has("inline_instances"):
		var ii_v: Variant = board.get("inline_instances")
		if not (ii_v is Array) or (ii_v as Array).size() > MAX_LAYOUT_INSTANCES:
			return {"ok": false, "error": "layout_instances_exceed_cap"}

	# Shared kit validation
	var kit_v: Variant = clean.get("shared_kit", null)
	if not (kit_v is Dictionary):
		return {"ok": false, "error": "missing_shared_kit"}
	var kit := kit_v as Dictionary

	var piece_ids: Dictionary = {}
	var pt_v: Variant = kit.get("piece_templates", [])
	if not (pt_v is Array) or (pt_v as Array).size() > MAX_PIECE_TEMPLATES:
		return {"ok": false, "error": "invalid_piece_templates"}
	for ptv in (pt_v as Array):
		if not (ptv is Dictionary):
			return {"ok": false, "error": "invalid_piece_template_entry"}
		var ptd := ptv as Dictionary
		var pid := String(ptd.get("id", "")).strip_edges()
		if pid.is_empty() or piece_ids.has(pid):
			return {"ok": false, "error": "duplicate_or_empty_piece_id", "piece_id": pid}
		var col_h := String(ptd.get("color_hex", "#E6CA8A")).strip_edges()
		if not _is_valid_color_hex(col_h):
			return {"ok": false, "error": "invalid_piece_color", "piece_id": pid}
		if ptd.has("skills"):
			var sk_v: Variant = ptd.get("skills")
			if not (sk_v is Array):
				return {"ok": false, "error": "invalid_piece_skills", "piece_id": pid}
			for skv in (sk_v as Array):
				if not (skv is Dictionary):
					return {"ok": false, "error": "invalid_skill_entry", "piece_id": pid}
				var skd := skv as Dictionary
				if String(skd.get("id", "")).strip_edges().is_empty():
					return {"ok": false, "error": "empty_skill_id", "piece_id": pid}
				var trig := String(skd.get("trigger", "active")).strip_edges()
				if not (trig in SKILL_TRIGGERS):
					return {"ok": false, "error": "invalid_skill_trigger", "trigger": trig}
				var sc := _validate_cond_list(skd.get("cond", []), "skill:" + pid)
				if not bool(sc.get("ok", false)):
					return sc
				var se := _validate_action_list(skd.get("effects", []), "skill:" + pid)
				if not bool(se.get("ok", false)):
					return se
		piece_ids[pid] = true

	var card_ids: Dictionary = {}
	var ct_v: Variant = kit.get("card_templates", [])
	if not (ct_v is Array) or (ct_v as Array).size() > MAX_CARD_TEMPLATES:
		return {"ok": false, "error": "invalid_card_templates"}
	for ctv in (ct_v as Array):
		if not (ctv is Dictionary):
			return {"ok": false, "error": "invalid_card_template_entry"}
		var ctd := ctv as Dictionary
		var cid := String(ctd.get("id", "")).strip_edges()
		if cid.is_empty() or card_ids.has(cid):
			return {"ok": false, "error": "duplicate_or_empty_card_id", "card_id": cid}
		var ccol := String(ctd.get("color_hex", "#EFE7D6")).strip_edges()
		if not _is_valid_color_hex(ccol):
			return {"ok": false, "error": "invalid_card_color", "card_id": cid}
		var tk := String(ctd.get("target_kind", "none")).strip_edges()
		if not (tk in TARGET_KINDS):
			return {"ok": false, "error": "invalid_card_target_kind", "card_id": cid, "target_kind": tk}
		var cc := _validate_cond_list(ctd.get("cond", []), "card:" + cid)
		if not bool(cc.get("ok", false)):
			return cc
		var ce := _validate_action_list(ctd.get("effects", []), "card:" + cid)
		if not bool(ce.get("ok", false)):
			return ce
		card_ids[cid] = true

	var dice_ids: Dictionary = {}
	var dt_v: Variant = kit.get("dice_templates", [])
	if not (dt_v is Array) or (dt_v as Array).size() > MAX_DICE_TEMPLATES:
		return {"ok": false, "error": "invalid_dice_templates"}
	for dtv in (dt_v as Array):
		if not (dtv is Dictionary):
			return {"ok": false, "error": "invalid_dice_template_entry"}
		var dtd := dtv as Dictionary
		var did := String(dtd.get("id", "")).strip_edges()
		if did.is_empty() or dice_ids.has(did):
			return {"ok": false, "error": "duplicate_or_empty_die_id", "die_id": did}
		var dcol := String(dtd.get("color_hex", "#E6CA8A")).strip_edges()
		if not _is_valid_color_hex(dcol):
			return {"ok": false, "error": "invalid_die_color", "die_id": did}
		var eff_chk := compute_effective_dice(dtd, [])
		if not bool(eff_chk.get("ok", false)):
			return eff_chk
		var seen_fids: Dictionary = {}
		for fv in (dtd.get("faces", []) as Array):
			var fd := fv as Dictionary
			var fid := String(fd.get("id", "")).strip_edges()
			if seen_fids.has(fid):
				return {"ok": false, "error": "duplicate_die_face_id", "die_id": did, "face_id": fid}
			seen_fids[fid] = true
			var fe := _validate_action_list(fd.get("effects", []), "die:" + did + ":" + fid)
			if not bool(fe.get("ok", false)):
				return fe
		dice_ids[did] = true

	# Games validation
	var games_v: Variant = clean.get("games", null)
	if not (games_v is Array) or (games_v as Array).is_empty() or (games_v as Array).size() > MAX_GAMES_PER_BOX:
		return {"ok": false, "error": "invalid_games_count"}
	var game_ids: Dictionary = {}
	for gv in (games_v as Array):
		if not (gv is Dictionary):
			return {"ok": false, "error": "invalid_game_entry"}
		var gd := gv as Dictionary
		var gid := String(gd.get("game_id", "")).strip_edges()
		if gid.is_empty() or game_ids.has(gid):
			return {"ok": false, "error": "duplicate_or_empty_game_id", "game_id": gid}
		var min_p := int(gd.get("min_players", 1))
		var max_p := int(gd.get("max_players", 4))
		if min_p < 1 or max_p < min_p or max_p > MAX_PLAYERS:
			return {"ok": false, "error": "invalid_player_bounds", "game_id": gid}

		if gd.has("terrain_defs"):
			var td_v: Variant = gd.get("terrain_defs")
			if not (td_v is Dictionary):
				return {"ok": false, "error": "invalid_terrain_defs", "game_id": gid}
			for tkey in (td_v as Dictionary).keys():
				var tv_e: Variant = (td_v as Dictionary)[tkey]
				if not (tv_e is Dictionary):
					return {"ok": false, "error": "invalid_terrain_def_entry", "terrain": String(tkey)}
				var te_chk := _validate_action_list((tv_e as Dictionary).get("on_enter_effects", []), "terrain:" + String(tkey))
				if not bool(te_chk.get("ok", false)):
					return te_chk

		var setup_v: Variant = gd.get("initial_setup", {})
		if not (setup_v is Dictionary):
			return {"ok": false, "error": "invalid_initial_setup", "game_id": gid}
		var setup := setup_v as Dictionary
		if setup.get("vars") is Dictionary and (setup["vars"] as Dictionary).size() > MAX_VARS:
			return {"ok": false, "error": "too_many_vars", "game_id": gid}
		if setup.get("pieces") is Array:
			for spv in (setup["pieces"] as Array):
				if not (spv is Dictionary):
					return {"ok": false, "error": "invalid_setup_piece", "game_id": gid}
				var spd := spv as Dictionary
				if not piece_ids.has(String(spd.get("template_id", ""))):
					return {"ok": false, "error": "unknown_setup_piece_template", "game_id": gid}
				if not stop_ids.has(String(spd.get("stop_id", ""))):
					return {"ok": false, "error": "unknown_setup_piece_stop", "game_id": gid}
		var total_deck_cards := 0
		if setup.get("decks") is Array:
			for dkv in (setup["decks"] as Array):
				if not (dkv is Dictionary):
					return {"ok": false, "error": "invalid_setup_deck", "game_id": gid}
				var dkd := dkv as Dictionary
				if String(dkd.get("deck_id", "")).strip_edges().is_empty():
					return {"ok": false, "error": "empty_deck_id", "game_id": gid}
				if dkd.get("cards") is Array:
					for ckv in (dkd["cards"] as Array):
						if not (ckv is Dictionary):
							return {"ok": false, "error": "invalid_deck_card_spec", "game_id": gid}
						var ckd := ckv as Dictionary
						var tid := String(ckd.get("template_id", ""))
						var qty := int(ckd.get("qty", 1))
						if not card_ids.has(tid) or qty < 1:
							return {"ok": false, "error": "invalid_deck_card_ref", "game_id": gid, "template_id": tid}
						total_deck_cards += qty
						if total_deck_cards > MAX_DECK_CARDS:
							return {"ok": false, "error": "deck_cards_exceed_cap", "game_id": gid}

		var rules_v: Variant = gd.get("rules", [])
		if not (rules_v is Array) or (rules_v as Array).size() > MAX_RULES_PER_GAME:
			return {"ok": false, "error": "invalid_rules_count", "game_id": gid}
		for rv in (rules_v as Array):
			if not (rv is Dictionary):
				return {"ok": false, "error": "invalid_rule_entry", "game_id": gid}
			var rd := rv as Dictionary
			var ev := String(rd.get("event", "")).strip_edges()
			if not (ev in RULE_EVENTS):
				return {"ok": false, "error": "unknown_rule_event", "event": ev, "game_id": gid}
			var rc := _validate_cond_list(rd.get("cond", []), "rule:" + String(rd.get("id", "")))
			if not bool(rc.get("ok", false)):
				return rc
			var ra := _validate_action_list(rd.get("actions", []), "rule:" + String(rd.get("id", "")))
			if not bool(ra.get("ok", false)):
				return ra

		var win_v: Variant = gd.get("win_rules", [])
		if not (win_v is Array) or (win_v as Array).size() > MAX_RULES_PER_GAME:
			return {"ok": false, "error": "invalid_win_rules", "game_id": gid}
		for wv in (win_v as Array):
			if not (wv is Dictionary):
				return {"ok": false, "error": "invalid_win_rule_entry", "game_id": gid}
			var wd := wv as Dictionary
			var wc := _validate_cond_list(wd.get("cond", []), "win:" + String(wd.get("id", "")))
			if not bool(wc.get("ok", false)):
				return wc

		game_ids[gid] = true

	var manifest_bytes := byte_size(clean)
	if check_byte_budget and not board.has("inline_sketches") and not board.has("inline_instances"):
		if manifest_bytes > MAX_BLOB_BYTES:
			return {"ok": false, "error": "manifest_exceeds_blob_budget", "bytes": manifest_bytes, "max_bytes": MAX_BLOB_BYTES}

	return {
		"ok": true,
		"manifest_hash": compute_manifest_hash(clean),
		"bytes": manifest_bytes,
	}


# ==============================================================================
# Bundle Packing & Assembly (<= 24 KB per blob, <= 4 sketch / <= 4 layout, <= 256 inst)
# ==============================================================================
static func pack_box_to_bundles(full_box: Dictionary) -> Dictionary:
	var work := strip_runtime_fields(full_box)
	if not (work.get("board") is Dictionary):
		return {"ok": false, "error": "missing_board"}
	var board: Dictionary = (work["board"] as Dictionary).duplicate(true)

	var inline_sketches: Dictionary = {}
	if board.get("inline_sketches") is Dictionary:
		inline_sketches = (board["inline_sketches"] as Dictionary).duplicate(true)
	elif work.get("sketches") is Dictionary:
		inline_sketches = (work["sketches"] as Dictionary).duplicate(true)
	work.erase("sketches")

	var inline_instances: Array = []
	if board.get("inline_instances") is Array:
		inline_instances = (board["inline_instances"] as Array).duplicate(true)
	elif work.get("instances") is Array:
		inline_instances = (work["instances"] as Array).duplicate(true)
	work.erase("instances")

	if inline_instances.size() > MAX_LAYOUT_INSTANCES:
		return {
			"ok": false,
			"error": "layout_instances_exceed_cap",
			"instance_count": inline_instances.size(),
			"max_instances": MAX_LAYOUT_INSTANCES,
		}

	# Validate sketches and greedy-pack into <= 4 sketch bundles each <= 24576 B
	var sketch_bundles: Dictionary = {}
	var sketch_bundle_hashes: Array[String] = []
	var bundle_bytes: Dictionary = {}
	var sketch_keys: Array[String] = []
	for sk_k in inline_sketches.keys():
		sketch_keys.append(String(sk_k))
	sketch_keys.sort()

	for sk_id in sketch_keys:
		var sk_v: Variant = inline_sketches[sk_id]
		if not (sk_v is Dictionary):
			return {"ok": false, "error": "invalid_sketch_entry", "sketch_id": sk_id}
		var sk_d := sk_v as Dictionary
		var rle_s := String(sk_d.get("rle", "")).strip_edges()
		var dim_i := int(sk_d.get("dim", 0))
		if rle_s.is_empty() or rle_s.length() > MAX_SKETCH_RLE_LEN or not (dim_i in [8, 12]):
			return {"ok": false, "error": "invalid_sketch_geometry", "sketch_id": sk_id}
		var scan_sk := {"ok": true, "nodes": 0, "error": ""}
		_scan_json_safety(sk_d, 0, scan_sk)
		if not bool(scan_sk["ok"]):
			return {"ok": false, "error": String(scan_sk["error"]), "sketch_id": sk_id}

	if not sketch_keys.is_empty():
		var cur_sk_map: Dictionary = {}
		# Canonical JSON is compact. Count the empty envelope once, plus `"key":val` and one comma per additional entry.
		var sk_base := byte_size({"schema_version": SCHEMA_VERSION, "bundle_kind": "sketches", "sketches": {}})
		var sk_bytes := sk_base
		for sk_id in sketch_keys:
			var sk_val: Variant = inline_sketches[sk_id]
			var entry_bytes := byte_size(sk_id) + 1 + byte_size(sk_val)
			var sz := sk_bytes + entry_bytes + (0 if cur_sk_map.is_empty() else 1)
			if sz <= MAX_BLOB_BYTES:
				cur_sk_map[sk_id] = sk_val
				sk_bytes = sz
			else:
				if cur_sk_map.is_empty():
					return {"ok": false, "error": "single_sketch_exceeds_blob_budget", "sketch_id": sk_id, "bytes": sz}
				var flush_b := {
					"schema_version": SCHEMA_VERSION,
					"bundle_kind": "sketches",
					"sketches": cur_sk_map,
				}
				var fh := compute_hash(flush_b)
				var fsz := byte_size(flush_b)
				sketch_bundles[fh] = flush_b
				sketch_bundle_hashes.append(fh)
				bundle_bytes[fh] = fsz
				if sketch_bundle_hashes.size() >= MAX_SKETCH_BUNDLES:
					return {"ok": false, "error": "sketch_bundles_exceed_cap"}
				cur_sk_map = {sk_id: sk_val}
				sk_bytes = sk_base + entry_bytes
				if sk_bytes > MAX_BLOB_BYTES:
					return {"ok": false, "error": "single_sketch_exceeds_blob_budget", "sketch_id": sk_id, "bytes": sk_bytes}
		if not cur_sk_map.is_empty():
			if sketch_bundle_hashes.size() >= MAX_SKETCH_BUNDLES:
				return {"ok": false, "error": "sketch_bundles_exceed_cap"}
			var last_b := {
				"schema_version": SCHEMA_VERSION,
				"bundle_kind": "sketches",
				"sketches": cur_sk_map,
			}
			var lh := compute_hash(last_b)
			var lsz := byte_size(last_b)
			sketch_bundles[lh] = last_b
			sketch_bundle_hashes.append(lh)
			bundle_bytes[lh] = lsz

	# Validate instances and greedy-pack into <= 4 layout bundles each <= 24576 B
	var layout_bundles: Dictionary = {}
	var layout_bundle_hashes: Array[String] = []
	for inst_v in inline_instances:
		if not (inst_v is Dictionary):
			return {"ok": false, "error": "invalid_layout_instance"}
		var inst_d := inst_v as Dictionary
		var ref_id := String(inst_d.get("id", "")).strip_edges()
		if ref_id.is_empty() or (not inline_sketches.is_empty() and not inline_sketches.has(ref_id)):
			return {"ok": false, "error": "layout_instance_unknown_sketch", "sketch_id": ref_id}

	if not inline_instances.is_empty():
		var cur_insts: Array = []
		# Canonical JSON is compact. Count the empty envelope once and one comma per additional entry.
		var layout_base := byte_size({"schema_version": SCHEMA_VERSION, "bundle_kind": "layout", "instances": []})
		var layout_bytes := layout_base
		for inst_v in inline_instances:
			var inst_bytes := byte_size(inst_v)
			var sz_l := layout_bytes + inst_bytes + (0 if cur_insts.is_empty() else 1)
			if sz_l <= MAX_BLOB_BYTES:
				cur_insts.append(inst_v)
				layout_bytes = sz_l
			else:
				if cur_insts.is_empty():
					return {"ok": false, "error": "single_instance_exceeds_blob_budget", "bytes": sz_l}
				var flush_lb := {
					"schema_version": SCHEMA_VERSION,
					"bundle_kind": "layout",
					"instances": cur_insts,
				}
				var flh := compute_hash(flush_lb)
				var flsz := byte_size(flush_lb)
				layout_bundles[flh] = flush_lb
				layout_bundle_hashes.append(flh)
				bundle_bytes[flh] = flsz
				if layout_bundle_hashes.size() >= MAX_LAYOUT_BUNDLES:
					return {"ok": false, "error": "layout_bundles_exceed_cap"}
				cur_insts = [inst_v]
				layout_bytes = layout_base + inst_bytes
				if layout_bytes > MAX_BLOB_BYTES:
					return {"ok": false, "error": "single_instance_exceeds_blob_budget", "bytes": layout_bytes}
		if not cur_insts.is_empty():
			if layout_bundle_hashes.size() >= MAX_LAYOUT_BUNDLES:
				return {"ok": false, "error": "layout_bundles_exceed_cap"}
			var last_lb := {
				"schema_version": SCHEMA_VERSION,
				"bundle_kind": "layout",
				"instances": cur_insts,
			}
			var llh := compute_hash(last_lb)
			var llsz := byte_size(last_lb)
			layout_bundles[llh] = last_lb
			layout_bundle_hashes.append(llh)
			bundle_bytes[llh] = llsz

	board.erase("inline_sketches")
	board.erase("inline_instances")
	if not sketch_bundle_hashes.is_empty():
		board["sketch_bundle_hashes"] = sketch_bundle_hashes
	elif not (board.get("sketch_bundle_hashes") is Array):
		board["sketch_bundle_hashes"] = []
	if not layout_bundle_hashes.is_empty():
		board["layout_bundle_hashes"] = layout_bundle_hashes
	elif not (board.get("layout_bundle_hashes") is Array):
		board["layout_bundle_hashes"] = []
	work["board"] = board

	var val_res := validate_box_manifest(work, true)
	if not bool(val_res.get("ok", false)):
		return val_res

	var manifest_hash := String(val_res["manifest_hash"])
	var manifest_bytes := int(val_res["bytes"])
	var all_blobs: Dictionary = {}
	all_blobs[manifest_hash] = work.duplicate(true)
	bundle_bytes[manifest_hash] = manifest_bytes
	for kh in sketch_bundles.keys():
		all_blobs[String(kh)] = (sketch_bundles[kh] as Dictionary).duplicate(true)
	for lh2 in layout_bundles.keys():
		all_blobs[String(lh2)] = (layout_bundles[lh2] as Dictionary).duplicate(true)

	return {
		"ok": true,
		"manifest": work,
		"manifest_hash": manifest_hash,
		"manifest_bytes": manifest_bytes,
		"sketch_bundles": sketch_bundles,
		"layout_bundles": layout_bundles,
		"blobs": all_blobs,
		"bundle_bytes": bundle_bytes,
		"sketch_count": sketch_keys.size(),
		"instance_count": inline_instances.size(),
	}


static func assemble_box_from_bundles(manifest: Dictionary, blob_lookup: Dictionary) -> Dictionary:
	var clean_manifest := strip_runtime_fields(manifest)
	var val_res := validate_box_manifest(clean_manifest, true)
	if not bool(val_res.get("ok", false)):
		return val_res

	var board := (clean_manifest["board"] as Dictionary).duplicate(true)
	var sk_hashes: Array = board.get("sketch_bundle_hashes", []) as Array
	var ly_hashes: Array = board.get("layout_bundle_hashes", []) as Array

	var merged_sketches: Dictionary = {}
	for hv in sk_hashes:
		var h := String(hv).strip_edges().to_lower()
		if not blob_lookup.has(h) or not (blob_lookup[h] is Dictionary):
			return {"ok": false, "error": "missing_sketch_bundle", "hash": h}
		var b_dict := blob_lookup[h] as Dictionary
		if byte_size(b_dict) > MAX_BLOB_BYTES:
			return {"ok": false, "error": "bundle_exceeds_budget", "hash": h}
		if compute_hash(b_dict) != h:
			return {"ok": false, "error": "bundle_hash_mismatch", "hash": h}
		if String(b_dict.get("bundle_kind", "")) != "sketches" or not (b_dict.get("sketches") is Dictionary):
			return {"ok": false, "error": "invalid_sketch_bundle_kind", "hash": h}
		var sk_map := b_dict["sketches"] as Dictionary
		for sk_k in sk_map.keys():
			var sk_s := String(sk_k)
			if merged_sketches.has(sk_s):
				return {"ok": false, "error": "duplicate_sketch_across_bundles", "sketch_id": sk_s}
			merged_sketches[sk_s] = (sk_map[sk_k] as Dictionary).duplicate(true) if sk_map[sk_k] is Dictionary else sk_map[sk_k]

	var merged_instances: Array = []
	for lv in ly_hashes:
		var lh := String(lv).strip_edges().to_lower()
		if not blob_lookup.has(lh) or not (blob_lookup[lh] is Dictionary):
			return {"ok": false, "error": "missing_layout_bundle", "hash": lh}
		var l_dict := blob_lookup[lh] as Dictionary
		if byte_size(l_dict) > MAX_BLOB_BYTES:
			return {"ok": false, "error": "bundle_exceeds_budget", "hash": lh}
		if compute_hash(l_dict) != lh:
			return {"ok": false, "error": "bundle_hash_mismatch", "hash": lh}
		if String(l_dict.get("bundle_kind", "")) != "layout" or not (l_dict.get("instances") is Array):
			return {"ok": false, "error": "invalid_layout_bundle_kind", "hash": lh}
		for inst_v in (l_dict["instances"] as Array):
			if not (inst_v is Dictionary):
				return {"ok": false, "error": "invalid_layout_instance", "hash": lh}
			var ref_id := String((inst_v as Dictionary).get("id", ""))
			if not merged_sketches.is_empty() and not merged_sketches.has(ref_id):
				return {"ok": false, "error": "layout_instance_unknown_sketch", "sketch_id": ref_id}
			merged_instances.append((inst_v as Dictionary).duplicate(true))
			if merged_instances.size() > MAX_LAYOUT_INSTANCES:
				return {"ok": false, "error": "layout_instances_exceed_cap"}

	var assembled := clean_manifest.duplicate(true)
	var aboard := assembled["board"] as Dictionary
	if not merged_sketches.is_empty():
		aboard["inline_sketches"] = merged_sketches
	if not merged_instances.is_empty():
		aboard["inline_instances"] = merged_instances
	assembled["board"] = aboard

	return {
		"ok": true,
		"box": assembled,
		"manifest_hash": String(val_res["manifest_hash"]),
		"sketches": merged_sketches,
		"instances": merged_instances,
	}


# ==============================================================================
# Play View vs Edit Source Separation & Licensing / Remix Lineage Guards
# ==============================================================================
static func compute_box_permissions(box: Dictionary, viewer_fp: String = "") -> Dictionary:
	var lin: Dictionary = box.get("lineage", {}) as Dictionary if box.get("lineage") is Dictionary else {}
	var cur_fp := String(lin.get("current_author_fp", "")).strip_edges()
	var lic := String(box.get("license", "play_only")).strip_edges()
	var clean_v := viewer_fp.strip_edges()
	var is_author := (not clean_v.is_empty()) and (clean_v == cur_fp)
	return {
		"can_edit": is_author,
		"can_copy": is_author or lic == "allow_copy" or lic == "allow_remix",
		"can_remix": is_author or lic == "allow_remix",
		"license": lic,
		"is_author": is_author,
	}


static func strip_edit_source_for_play(box: Dictionary, viewer_fp: String = "") -> Dictionary:
	## Separates playable view from editable source (Advisor Red Line #4):
	## For `play_only` works viewed by non-authors, strips editable rule/effect AST source
	## and explicitly marks `can_edit: false, can_copy: false, can_remix: false`.
	var perms := compute_box_permissions(box, viewer_fp)
	var can_edit := bool(perms["can_edit"])
	var can_copy := bool(perms["can_copy"])
	var can_remix := bool(perms["can_remix"])
	var redact_source := (not can_edit) and (not can_copy) and (not can_remix)

	var out := strip_runtime_fields(box)
	out["box_version_hash"] = compute_manifest_hash(box)
	out["can_edit"] = can_edit
	out["can_copy"] = can_copy
	out["can_remix"] = can_remix
	out["permissions"] = perms
	out["play_view_only"] = not can_edit
	out["edit_source_stripped"] = redact_source

	if not redact_source:
		return out

	# Strip raw rule/effect AST source while retaining everything needed to display manual & render board/kit
	out.erase("editor_notes")
	out.erase("author_draft")
	if out.get("shared_kit") is Dictionary:
		var kit := (out["shared_kit"] as Dictionary).duplicate(true)
		if kit.get("piece_templates") is Array:
			var p_out: Array = []
			for pv in (kit["piece_templates"] as Array):
				if pv is Dictionary:
					var pd := (pv as Dictionary).duplicate(true)
					if pd.get("skills") is Array:
						var s_out: Array = []
						for sv in (pd["skills"] as Array):
							if sv is Dictionary:
								var sd := (sv as Dictionary).duplicate(true)
								sd.erase("cond")
								sd.erase("effects")
								s_out.append(sd)
						pd["skills"] = s_out
					p_out.append(pd)
			kit["piece_templates"] = p_out
		if kit.get("card_templates") is Array:
			var c_out: Array = []
			for cv in (kit["card_templates"] as Array):
				if cv is Dictionary:
					var cd := (cv as Dictionary).duplicate(true)
					cd.erase("cond")
					cd.erase("effects")
					c_out.append(cd)
			kit["card_templates"] = c_out
		if kit.get("dice_templates") is Array:
			var d_out: Array = []
			for dv in (kit["dice_templates"] as Array):
				if dv is Dictionary:
					var dd := (dv as Dictionary).duplicate(true)
					if dd.get("faces") is Array:
						var f_out: Array = []
						for fv in (dd["faces"] as Array):
							if fv is Dictionary:
								var fd := (fv as Dictionary).duplicate(true)
								fd.erase("effects")
								f_out.append(fd)
						dd["faces"] = f_out
					d_out.append(dd)
			kit["dice_templates"] = d_out
		out["shared_kit"] = kit

	if out.get("games") is Array:
		var g_out: Array = []
		for gv in (out["games"] as Array):
			if gv is Dictionary:
				var gd := (gv as Dictionary).duplicate(true)
				var r_arr: Array = gd.get("rules", []) as Array if gd.get("rules") is Array else []
				var w_arr: Array = gd.get("win_rules", []) as Array if gd.get("win_rules") is Array else []
				gd["rule_count"] = r_arr.size()
				gd["win_rule_count"] = w_arr.size()
				gd["rules_redacted"] = true
				gd.erase("rules")
				gd.erase("win_rules")
				if gd.get("terrain_defs") is Dictionary:
					var td_clean: Dictionary = {}
					for tk in (gd["terrain_defs"] as Dictionary).keys():
						var te_v: Variant = (gd["terrain_defs"] as Dictionary)[tk]
						if te_v is Dictionary:
							var ted := (te_v as Dictionary).duplicate(true)
							ted.erase("on_enter_effects")
							td_clean[tk] = ted
					gd["terrain_defs"] = td_clean
				g_out.append(gd)
		out["games"] = g_out

	return out


static func make_copy_manifest(src_box: Dictionary) -> Dictionary:
	var clean_src := strip_runtime_fields(src_box)
	var val := validate_box_manifest(clean_src, false)
	if not bool(val.get("ok", false)):
		return val
	var lic := String(clean_src.get("license", "play_only"))
	if lic == "play_only":
		return {"ok": false, "error": "license_forbids_copy"}
	var copy_manifest := clean_src.duplicate(true)
	return {
		"ok": true,
		"manifest": copy_manifest,
		"manifest_hash": compute_manifest_hash(copy_manifest),
		"license": lic,
	}


static func build_remix_manifest(
	parent_box: Dictionary,
	patch: Dictionary,
	remixer_fp: String,
	remixer_name: String
) -> Dictionary:
	var clean_parent := strip_runtime_fields(parent_box)
	var p_val := validate_box_manifest(clean_parent, false)
	if not bool(p_val.get("ok", false)):
		return p_val
	if String(clean_parent.get("license", "play_only")) != "allow_remix":
		return {"ok": false, "error": "parent_license_forbids_remix"}
	if remixer_fp.strip_edges().is_empty() or remixer_name.strip_edges().is_empty():
		return {"ok": false, "error": "invalid_remixer_identity"}

	var parent_hash := compute_manifest_hash(clean_parent)
	var p_lin := clean_parent["lineage"] as Dictionary
	var p_anc: Array = (p_lin.get("ancestors", []) as Array).duplicate(true)
	if p_anc.size() >= MAX_ANCESTORS:
		return {"ok": false, "error": "lineage_too_deep"}
	p_anc.append({
		"author_fp": String(p_lin.get("current_author_fp", "")),
		"author_name": String(p_lin.get("current_author_name", "")),
		"box_hash": parent_hash,
		"title": String(clean_parent.get("title", "")),
		"box_version": int(clean_parent.get("box_version", 1)),
	})
	var root_hash := String(p_lin.get("original_box_hash", "")).strip_edges()
	if root_hash.is_empty():
		root_hash = parent_hash

	var child := clean_parent.duplicate(true)
	for pk in ["box_id", "title", "summary", "appearance_bp_hash", "board", "shared_kit", "games"]:
		if patch.has(pk):
			child[pk] = patch[pk].duplicate(true) if (patch[pk] is Dictionary or patch[pk] is Array) else patch[pk]
	child["schema_version"] = SCHEMA_VERSION
	child["box_version"] = maxi(1, int(patch.get("box_version", 1)))
	child["license"] = "allow_remix"
	child["lineage"] = {
		"original_author_fp": String(p_lin.get("original_author_fp", "")),
		"original_author_name": String(p_lin.get("original_author_name", "")),
		"original_box_hash": root_hash,
		"current_author_fp": remixer_fp.strip_edges(),
		"current_author_name": remixer_name.strip_edges(),
		"forked_from_hash": parent_hash,
		"ancestors": p_anc,
	}
	var chk := validate_remix_lineage(clean_parent, child, remixer_fp, remixer_name)
	if not bool(chk.get("ok", false)):
		return chk
	return {
		"ok": true,
		"manifest": child,
		"manifest_hash": compute_manifest_hash(child),
		"parent_hash": parent_hash,
	}


static func validate_remix_lineage(
	parent_box: Dictionary,
	child_box: Dictionary,
	remixer_fp: String,
	remixer_name: String
) -> Dictionary:
	var clean_parent := strip_runtime_fields(parent_box)
	var clean_child := strip_runtime_fields(child_box)
	var p_val := validate_box_manifest(clean_parent, false)
	if not bool(p_val.get("ok", false)):
		return {"ok": false, "error": "invalid_parent_manifest", "detail": p_val}
	var c_val := validate_box_manifest(clean_child, false)
	if not bool(c_val.get("ok", false)):
		return {"ok": false, "error": "invalid_child_manifest", "detail": c_val}

	if String(clean_parent.get("license", "")) != "allow_remix":
		return {"ok": false, "error": "parent_license_forbids_remix"}
	if String(clean_child.get("license", "")) != "allow_remix":
		return {"ok": false, "error": "remix_must_inherit_allow_remix"}

	var clean_rfp := remixer_fp.strip_edges()
	var clean_rname := remixer_name.strip_edges()
	if clean_rfp.is_empty() or clean_rname.is_empty():
		return {"ok": false, "error": "invalid_remixer_identity"}

	var parent_hash := compute_manifest_hash(clean_parent)
	var p_lin := clean_parent["lineage"] as Dictionary
	var c_lin := clean_child["lineage"] as Dictionary

	var expected_orig_fp := String(p_lin.get("original_author_fp", ""))
	var expected_orig_name := String(p_lin.get("original_author_name", ""))
	var expected_orig_hash := String(p_lin.get("original_box_hash", "")).strip_edges()
	if expected_orig_hash.is_empty():
		expected_orig_hash = parent_hash

	if String(c_lin.get("original_author_fp", "")) != expected_orig_fp:
		return {"ok": false, "error": "lineage_original_author_fp_tampered"}
	if String(c_lin.get("original_author_name", "")) != expected_orig_name:
		return {"ok": false, "error": "lineage_original_author_name_tampered"}
	if String(c_lin.get("original_box_hash", "")) != expected_orig_hash:
		return {"ok": false, "error": "lineage_original_box_hash_tampered"}
	if String(c_lin.get("forked_from_hash", "")) != parent_hash:
		return {"ok": false, "error": "lineage_forked_from_hash_mismatch"}
	if String(c_lin.get("current_author_fp", "")) != clean_rfp:
		return {"ok": false, "error": "lineage_current_author_fp_mismatch"}
	if String(c_lin.get("current_author_name", "")) != clean_rname:
		return {"ok": false, "error": "lineage_current_author_name_mismatch"}

	var p_anc: Array = p_lin.get("ancestors", []) as Array
	var c_anc: Array = c_lin.get("ancestors", []) as Array
	if p_anc.size() >= MAX_ANCESTORS:
		return {"ok": false, "error": "lineage_too_deep"}
	var expected_anc: Array = p_anc.duplicate(true)
	expected_anc.append({
		"author_fp": String(p_lin.get("current_author_fp", "")),
		"author_name": String(p_lin.get("current_author_name", "")),
		"box_hash": parent_hash,
		"title": String(clean_parent.get("title", "")),
		"box_version": int(clean_parent.get("box_version", 1)),
	})
	if canonical_json(c_anc) != canonical_json(expected_anc):
		return {"ok": false, "error": "lineage_ancestors_tampered"}

	return {
		"ok": true,
		"parent_hash": parent_hash,
		"child_hash": compute_manifest_hash(clean_child),
		"ancestor_depth": c_anc.size(),
	}


static func get_game_def(box: Dictionary, game_id: String) -> Dictionary:
	var games_v: Variant = box.get("games", [])
	if not (games_v is Array):
		return {}
	for gv in (games_v as Array):
		if gv is Dictionary and String((gv as Dictionary).get("game_id", "")) == game_id:
			return (gv as Dictionary).duplicate(true)
	return {}


# ==============================================================================
# Type-Safe Seat Key & Wire View Normalization (Godot <-> Harbor Worker TS)
# Never calls `String(num)` on int/float/null!
# ==============================================================================
static func _safe_str(v: Variant, fallback: String = "") -> String:
	if v == null:
		return fallback
	if v is String:
		return (v as String)
	return str(v)


static func normalize_seat_key(raw_v: Variant, fallback_idx: int = -1) -> String:
	if raw_v == null:
		return ("seat_%d" % fallback_idx) if fallback_idx >= 0 else ""
	if raw_v is String:
		var s := (raw_v as String).strip_edges()
		if s.is_empty():
			return ("seat_%d" % fallback_idx) if fallback_idx >= 0 else ""
		if s == "draw":
			return "draw"
		if s.is_valid_int():
			var iv := int(s)
			return ("seat_%d" % iv) if iv >= 0 else (("seat_%d" % fallback_idx) if fallback_idx >= 0 else "")
		if s.is_valid_float():
			var fv := float(s)
			if is_finite(fv) and not is_nan(fv) and absf(fv - roundf(fv)) < 0.000001 and fv >= 0.0:
				return "seat_%d" % int(roundf(fv))
		return s
	if raw_v is int:
		var iv2 := int(raw_v)
		return ("seat_%d" % iv2) if iv2 >= 0 else (("seat_%d" % fallback_idx) if fallback_idx >= 0 else "")
	if raw_v is float:
		var fv2 := float(raw_v)
		if is_finite(fv2) and not is_nan(fv2) and fv2 >= 0.0:
			return "seat_%d" % int(roundf(fv2))
		return ("seat_%d" % fallback_idx) if fallback_idx >= 0 else ""
	var s_any := str(raw_v).strip_edges()
	if s_any.is_empty() and fallback_idx >= 0:
		return "seat_%d" % fallback_idx
	return s_any


static func normalize_wire_view(raw_view: Dictionary) -> Dictionary:
	## Normalizes both Godot IsleTabletopEngine.build_view_for(...) and Harbor Worker TS
	## `table_view` payloads into one strictly type-safe Dictionary where every seat reference
	## (`seats[*].seat_id`, `turn_seat`, `winner`, `pieces[*].owner_seat`, `legal_actions[*].targets`)
	## is a clean `"seat_N"` String (preserving `my_seat_id = null` for spectators!).
	if raw_view.is_empty():
		return {}
	var v := raw_view.duplicate(true)

	# 1. Normalize board_stops / stops
	if not v.has("board_stops") and v.get("stops") is Array:
		var bs: Array = []
		for sv in (v["stops"] as Array):
			if sv is Dictionary:
				var sd := sv as Dictionary
				var st_id := _safe_str(sd.get("id", "")).strip_edges()
				var nbs_out: Array[String] = []
				var raw_nbs: Variant = sd.get("next", sd.get("neighbours", []))
				if raw_nbs is Array:
					for nv in (raw_nbs as Array):
						nbs_out.append(_safe_str(nv).strip_edges())
				var tags_out: Array[String] = []
				var raw_tags: Variant = sd.get("tags", sd.get("terrain_tags", []))
				if raw_tags is Array:
					for tv in (raw_tags as Array):
						tags_out.append(_safe_str(tv).strip_edges())
				bs.append({
					"id": st_id,
					"name": _safe_str(sd.get("label", sd.get("name", st_id))),
					"pos": [float(sd.get("x", 0.0)), float(sd.get("y", 0.3)), float(sd.get("z", 0.0))],
					"neighbours": nbs_out,
					"terrain_tags": tags_out,
				})
		v["board_stops"] = bs

	# 2. Basic scalar fields
	if not v.has("state_rev") and v.has("rev"):
		v["state_rev"] = int(v["rev"])
	if not v.has("turn_number") and v.has("round"):
		v["turn_number"] = int(v["round"])
	if not v.has("game_name") and v.has("game_title"):
		v["game_name"] = _safe_str(v["game_title"])
	if not v.has("dice") and v.get("dice_odds") is Dictionary:
		v["dice"] = (v["dice_odds"] as Dictionary).duplicate(true)
	if not v.has("last_roll") and v.get("last_dice") is Dictionary:
		v["last_roll"] = (v["last_dice"] as Dictionary).duplicate(true)

	# 3. Normalize seats[*] and build canonical scores map
	var norm_scores: Dictionary = {}
	if v.get("scores") is Dictionary:
		var raw_sc := v["scores"] as Dictionary
		for sc_k in raw_sc.keys():
			var sc_sk := normalize_seat_key(sc_k)
			if not sc_sk.is_empty():
				norm_scores[sc_sk] = int(raw_sc[sc_k])
	if v.get("seats") is Array:
		var raw_seats := v["seats"] as Array
		var out_seats: Array = []
		for si in range(raw_seats.size()):
			var sv2: Variant = raw_seats[si]
			if not (sv2 is Dictionary):
				continue
			var sd2 := (sv2 as Dictionary).duplicate(true)
			var raw_sid: Variant = sd2.get("seat_id", null)
			var slot_i := int(sd2.get("slot_index", int(raw_sid) if (raw_sid is int or raw_sid is float) else si))
			var sk := normalize_seat_key(sd2.get("seat_key", raw_sid), slot_i)
			sd2["seat_key"] = sk
			sd2["seat_id"] = sk
			sd2["slot_index"] = slot_i
			if sd2.has("player_id"):
				sd2["player_id"] = _safe_str(sd2["player_id"]).strip_edges()
			if sd2.has("fp_id"):
				sd2["fp_id"] = _safe_str(sd2["fp_id"]).strip_edges()
			var dnm := _safe_str(sd2.get("display_name", sd2.get("name", sk))).strip_edges()
			sd2["display_name"] = dnm
			sd2["name"] = _safe_str(sd2.get("name", dnm)).strip_edges()
			if not norm_scores.has(sk):
				norm_scores[sk] = int(sd2.get("score", 0))
			out_seats.append(sd2)
		v["seats"] = out_seats
	v["scores"] = norm_scores

	# 4. Normalize viewer seat (`my_seat_id` remains null for spectators!)
	var viewer_role := _safe_str(v.get("viewer_role", "")).strip_edges().to_lower()
	var my_sk := normalize_seat_key(v.get("my_seat_key", v.get("my_seat_id", null)))
	if viewer_role == "spectator" or my_sk.is_empty():
		v["my_seat_id"] = null
		v["my_seat_key"] = ""
	else:
		v["my_seat_id"] = my_sk
		v["my_seat_key"] = my_sk

	# 5. Normalize turn_seat & winner
	var turn_raw: Variant = v.get("turn_seat_key", v.get("turn_seat", v.get("turn_seat_id", null)))
	var turn_sk := normalize_seat_key(turn_raw)
	v["turn_seat"] = turn_sk
	v["turn_seat_key"] = turn_sk
	if v.has("turn_seat_id") and v["turn_seat_id"] != null:
		v["turn_seat_id"] = turn_sk

	if v.has("winner"):
		var win_v: Variant = v["winner"]
		if win_v == null:
			v["winner"] = ""
		else:
			v["winner"] = normalize_seat_key(win_v)

	if not v.has("is_my_turn"):
		v["is_my_turn"] = (not my_sk.is_empty()) and (viewer_role != "spectator") and (my_sk == turn_sk)
	elif viewer_role == "spectator":
		v["is_my_turn"] = false

	# 6. Normalize pieces[*].owner_seat
	if v.get("pieces") is Array:
		var out_pieces: Array = []
		for pv in (v["pieces"] as Array):
			if not (pv is Dictionary):
				continue
			var pd := (pv as Dictionary).duplicate(true)
			var owner_raw: Variant = pd.get("owner_seat", pd.get("owner_seat_key", pd.get("owner_seat_id", null)))
			var owner_sk := normalize_seat_key(owner_raw)
			pd["owner_seat"] = owner_sk
			pd["owner_seat_id"] = owner_sk
			var puid := _safe_str(pd.get("uid", pd.get("id", ""))).strip_edges()
			if not puid.is_empty():
				pd["uid"] = puid
			out_pieces.append(pd)
		v["pieces"] = out_pieces

	# 7. Normalize legal_actions[*].targets & seat_id
	if v.get("legal_actions") is Array:
		var out_la: Array = []
		for lav in (v["legal_actions"] as Array):
			if not (lav is Dictionary):
				continue
			var lad := (lav as Dictionary).duplicate(true)
			if lad.has("seat_id") and lad["seat_id"] != null:
				lad["seat_id"] = normalize_seat_key(lad["seat_id"])
			if lad.get("targets") is Array:
				var tk_s := _safe_str(lad.get("target_kind", "")).strip_edges().to_lower()
				var out_t: Array[String] = []
				for tv2 in (lad["targets"] as Array):
					if tk_s == "player" or tv2 is int or tv2 is float:
						var t_sk := normalize_seat_key(tv2)
						if not t_sk.is_empty():
							out_t.append(t_sk)
					else:
						var t_s := _safe_str(tv2).strip_edges()
						if not t_s.is_empty():
							out_t.append(t_s)
				lad["targets"] = out_t
			out_la.append(lad)
		v["legal_actions"] = out_la

	# 8. Normalize table_cards[*].played_by & last_roll.seat_id
	if v.get("table_cards") is Array:
		var out_tc: Array = []
		for tcv in (v["table_cards"] as Array):
			if tcv is Dictionary:
				var tcd := (tcv as Dictionary).duplicate(true)
				if tcd.has("played_by") and tcd["played_by"] != null:
					tcd["played_by"] = normalize_seat_key(tcd["played_by"])
				out_tc.append(tcd)
		v["table_cards"] = out_tc
	if v.get("last_roll") is Dictionary and (v["last_roll"] as Dictionary).has("seat_id"):
		var lr := (v["last_roll"] as Dictionary).duplicate(true)
		if lr["seat_id"] != null:
			lr["seat_id"] = normalize_seat_key(lr["seat_id"])
		v["last_roll"] = lr

	return v
