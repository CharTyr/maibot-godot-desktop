extends RefCounted
class_name IsleUgcValidator
## Pure static S0-S7 safety & craft validator for AI-agent procedural 3D item/furniture creation.
## Enforces Opus M4 architecture invariants:
##   - S0: Canonical JSON <= 8KB, depth <= 8, nodes <= 1024, strings <= 96 chars, finite numbers
##   - S1: Structural walk w/o geometry: whitelisted leaf/container kinds, nesting <= 4, visit bound V <= 2048, leaves <= 256
##   - S2: Literal ramp whitelist (39 ramps minus outline & skin_*; glass ramps only in glass slot)
##   - S3: Lights strictly gated by "light" tag, warm/non-black color floor >= 0x30, sanitized declarative_lights
##   - S4: _sanitize_blueprint_dict + _ugc_builder().lint_blueprint (<= 256 prims, <= 3000 tris, 0 subpixel warnings)
##   - S5: AABB bounds matching declared half-tile footprint [w2, d2] & place layer
##   - S6: Tag contracts (seat -> seat socket, table -> surface plane, light -> light, music -> built-in jingle)
##   - S7: CPU 32x32 isometric preview rasterizer: pure_black_px == 0 AND solid_px >= 24!

const IsleSaveScript = preload("res://scripts/isle/core/isle_save.gd")
static func _home_pkg(): return load("res://scripts/valley_home_package.gd")
static func _ugc_builder(): return load("res://scripts/ugc_procedural_asset_builder.gd")

const MAX_BYTES: int = 8192
const MAX_JSON_DEPTH: int = 12
const MAX_JSON_NODES: int = 1024
const MAX_STRING_LEN: int = 96
const MAX_NESTING_DEPTH: int = 4
const MAX_VISIT_BUDGET: int = 2048
const MAX_LEAF_ESTIMATE: int = 256
const MAX_TRIANGLES_MULTIPLAYER: int = 1500
const MAX_TRIANGLES: int = MAX_TRIANGLES_MULTIPLAYER
const MIN_SOLID_PX: int = 24

const VALID_PLACES: PackedStringArray = ["floor", "surface", "wall", "rug"]
const VALID_TAGS: PackedStringArray = ["light", "seat", "music", "table", "bed", "plant", "storage_decor", "arch", "sign"]
const CONTAINER_KINDS: PackedStringArray = ["group", "repeat_linear", "repeat_radial"]

# Exact parity with UgcDeclarativeV2._emit_single_leaf_primitive
const UGC_LEAF_KINDS: PackedStringArray = [
	"chamfer_box", "box", "limb", "tapered_limb", "cylinder",
	"puff", "foliage", "foliage_puff", "soft_cloud_puff", "cloud",
	"lathe", "revolve", "vessel", "arch",
	"curved_tube", "bent_tube", "bezier_tube",
	"wedge", "gable", "prism",
	"hollow_box", "niche", "container", "tray",
]

# 39 palette ramps minus outline & skin_* (strictly validated by lint M4b!)
const UGC_RAMP_WHITELIST: PackedStringArray = [
	"brass_gold", "fabric_coral", "fabric_cream", "fabric_navy", "fabric_ochre", "fabric_teal",
	"foliage_flower", "foliage_meadow", "foliage_pine", "grass_bounce", "iron_dark",
	"roof_berry_red", "roof_honey_thatch", "roof_lavender", "roof_moss_green", "roof_slate_blue", "roof_terracotta",
	"sky_water", "stone_field", "stone_slate", "stone_warm", "terracotta_pot",
	"wall_blush", "wall_butter", "wall_cream", "wall_lavender", "wall_sage", "wall_sky",
	"window_day", "window_night", "wood_cedar", "wood_dark", "wood_drift", "wood_oak",
]
const GLASS_ONLY_RAMPS: PackedStringArray = ["window_day", "window_night", "sky_water"]

const ALLOWED_LIGHT_HEX := {
	"#FFE4B5": true, "#FFD59A": true, "#FFBF78": true, "#FFC882": true,
	"#FFF0D2": true, "#F5DFB0": true, "#CFE6F2": true, "#E8D4F4": true,
}


static func slugify_name(raw_name: String) -> String:
	var s := raw_name.strip_edges().to_lower()
	var out := ""
	for i in range(s.length()):
		var c := s.unicode_at(i)
		if (c >= 97 and c <= 122) or (c >= 48 and c <= 57) or c == 95:
			out += s.substr(i, 1)
			if out.length() >= 20:
				break
		elif c == 32 or c == 45:
			if not out.is_empty() and not out.ends_with("_"):
				out += "_"
				if out.length() >= 20:
					break
	out = out.strip_edges().trim_prefix("_").trim_suffix("_")
	return out if not out.is_empty() else "item"


static func validate(catalog: ValleyCatalog, args: Dictionary) -> Dictionary:
	if catalog == null:
		return {"ok": false, "reason": "catalog_missing"}
	# S0: Structural & byte budget BEFORE any heavy parsing or geometry
	var s0 := _stage_s0(args)
	if not bool(s0.get("ok", false)):
		return s0

	var disp_name := String(args.get("name", "")).strip_edges()
	if disp_name.is_empty() or disp_name.length() > 16:
		return {"ok": false, "reason": "ugc_bad_name"}
	var place := String(args.get("place", "floor")).strip_edges().to_lower()
	if not (place in VALID_PLACES):
		return {"ok": false, "reason": "ugc_bad_place"}

	var fp_raw: Variant = args.get("fp", [2, 2])
	if not (fp_raw is Array) or (fp_raw as Array).size() < 2:
		return {"ok": false, "reason": "ugc_bad_fp"}
	var w2 := int((fp_raw as Array)[0])
	var d2 := int((fp_raw as Array)[1])
	if w2 < 1 or w2 > 6 or d2 < 1 or d2 > 6:
		return {"ok": false, "reason": "ugc_bad_fp"}

	var tags_clean: Array[String] = []
	var tags_raw: Variant = args.get("tags", [])
	if tags_raw is Array:
		for tv in (tags_raw as Array):
			var ts := String(tv).strip_edges().to_lower()
			if not (ts in VALID_TAGS):
				return {"ok": false, "reason": "ugc_bad_tag", "tag": ts}
			if not tags_clean.has(ts):
				tags_clean.append(ts)

	var bp_raw: Variant = args.get("blueprint", null)
	if not (bp_raw is Dictionary):
		return {"ok": false, "reason": "ugc_missing_blueprint"}
	var bp_in := (bp_raw as Dictionary).duplicate(true)
	var prims_raw: Variant = bp_in.get("primitives", null)
	if not (prims_raw is Array) or (prims_raw as Array).is_empty():
		return {"ok": false, "reason": "ugc_empty_primitives"}

	# S1 + S2: Canonical AST normalization + structural visit budget + literal ramp whitelist (exact parity w/ ugc_declarative_v2!)
	var walk_res := _walk_and_canonicalize_prims(prims_raw as Array, 0)
	if not bool(walk_res.get("ok", false)):
		return walk_res
	if int(walk_res.get("visits", 0)) > MAX_VISIT_BUDGET or int(walk_res.get("leaves", 0)) > MAX_LEAF_ESTIMATE:
		return {"ok": false, "reason": "ugc_visit_budget", "visits": int(walk_res["visits"]), "leaves": int(walk_res["leaves"])}
	var canonical_prims: Array = walk_res.get("canonical", []) as Array
	var dominant_ramp := String(walk_res.get("dominant_ramp", "wood_oak"))

	# S3: Lights strictly gated by "light" tag + non-black floor >= 0x30 + clean declarative_lights!
	var s3 := _stage_s3_lights(bp_in, tags_clean)
	if not bool(s3.get("ok", false)):
		return s3
	var clean_lights: Array = s3["lights"] as Array
	var clean_decl_lights: Array = s3["declarative_lights"] as Array

	# Build server-controlled normalized blueprint dict (archetype locked to ugc_primitive_assembly!)
	var mount_str := "wall" if place == "wall" else ("surface" if place == "surface" else "ground")
	var gm_raw := String(bp_in.get("glass_mode", "warm")).strip_edges().to_lower()
	var gm_clean := gm_raw if gm_raw in ["warm", "greenhouse", "sky"] else "warm"
	var merged_decl_lights: Array = clean_decl_lights.duplicate(true)
	if merged_decl_lights.is_empty() and not clean_lights.is_empty():
		merged_decl_lights = clean_lights.duplicate(true)
	var raw_decl_sockets: Array = (bp_in.get("declarative_sockets", []) as Array).duplicate(true) if bp_in.get("declarative_sockets") is Array else []
	var raw_sockets_in: Array = (bp_in.get("sockets", []) as Array).duplicate(true) if bp_in.get("sockets") is Array else []
	var merged_decl_sockets: Array = raw_decl_sockets.duplicate(true)
	if merged_decl_sockets.is_empty() and not raw_sockets_in.is_empty():
		merged_decl_sockets = raw_sockets_in.duplicate(true)
	var raw_decl_planes: Array = (bp_in.get("declarative_surface_planes", []) as Array).duplicate(true) if bp_in.get("declarative_surface_planes") is Array else []
	var raw_planes_in: Array = (bp_in.get("surface_planes", []) as Array).duplicate(true) if bp_in.get("surface_planes") is Array else []
	var merged_surface_planes: Array = raw_decl_planes.duplicate(true)
	if merged_surface_planes.is_empty() and not raw_planes_in.is_empty():
		merged_surface_planes = raw_planes_in.duplicate(true)
	var clean_bp := {
		"name": disp_name,
		"category": "ugc_procedural",
		"archetype": "ugc_primitive_assembly",
		"source": "ugc_procedural",
		"mount": mount_str,
		"rotatable": place != "wall",
		"pixel_guard": true,
		"glass_mode": gm_clean,
		"default_seed": clampi(int(bp_in.get("default_seed", 101)), 1, 999999),
		"primitives": canonical_prims.duplicate(true),
		"params": (bp_in.get("params", {}) as Dictionary).duplicate(true) if bp_in.get("params") is Dictionary else {},
		"lights": clean_lights,
		"declarative_lights": merged_decl_lights,
		"declarative_sockets": merged_decl_sockets,
		"sockets": raw_sockets_in if not raw_sockets_in.is_empty() else merged_decl_sockets.duplicate(true),
		"surface_planes": merged_surface_planes,
		"declarative_surface_planes": merged_surface_planes.duplicate(true),
		"is_surface_host": tags_clean.has("table"),
		"place": place,
		"fp": [w2, d2],
		"tags": tags_clean.duplicate(),
	}
	# Compute deterministic content-addressed hash & catalog-legal ID (includes display name so distinct pure-Chinese names never collide)!
	var hash_input := {
		"name": disp_name,
		"bp": {
			"archetype": clean_bp["archetype"],
			"mount": clean_bp["mount"],
			"glass_mode": clean_bp["glass_mode"],
			"default_seed": clean_bp["default_seed"],
			"primitives": clean_bp["primitives"],
			"params": clean_bp["params"],
			"lights": clean_bp["lights"],
			"declarative_lights": clean_bp["declarative_lights"],
			"declarative_sockets": clean_bp["declarative_sockets"],
			"sockets": clean_bp["sockets"],
			"surface_planes": clean_bp["surface_planes"],
		},
		"place": place,
		"fp": [w2, d2],
		"tags": tags_clean,
	}
	var id_hash := IsleSaveScript.canonical_checksum(hash_input)
	var item_id := "ugc_%s_%s" % [slugify_name(disp_name), id_hash.substr(0, 10)]
	clean_bp["id"] = item_id
	clean_bp = _home_pkg()._sanitize_blueprint_dict(clean_bp, catalog)
	clean_bp["id"] = item_id
	clean_bp["archetype"] = "ugc_primitive_assembly"
	clean_bp["pixel_guard"] = true
	clean_bp["declarative_lights"] = merged_decl_lights
	clean_bp["declarative_sockets"] = merged_decl_sockets
	clean_bp["sockets"] = raw_sockets_in if not raw_sockets_in.is_empty() else merged_decl_sockets.duplicate(true)
	clean_bp["surface_planes"] = merged_surface_planes
	clean_bp["declarative_surface_planes"] = merged_surface_planes.duplicate(true)
	var bp_hash := IsleSaveScript.canonical_checksum(clean_bp)

	# S4: Native lint_blueprint (geometry expansion, triangles, subpixel warnings, unknown ramps)
	var lint_res: Dictionary = _ugc_builder().lint_blueprint(catalog, clean_bp, int(clean_bp["default_seed"]))
	if not bool(lint_res.get("ok", false)):
		return {"ok": false, "reason": "ugc_lint_failed", "lint": lint_res}
	var unk_ramps: Array = lint_res.get("unknown_ramps", []) as Array
	var sub_warns := int(lint_res.get("subpixel_warning_count", 0))
	var prim_exp := int(lint_res.get("primitive_count_expanded", 0))
	var tri_cnt := int(lint_res.get("triangle_count", 0))
	if not unk_ramps.is_empty() or sub_warns > 0 or prim_exp <= 0 or prim_exp > MAX_LEAF_ESTIMATE or tri_cnt <= 0 or tri_cnt > MAX_TRIANGLES:
		return {"ok": false, "reason": "ugc_lint_failed", "lint": lint_res}

	# S5: AABB bounds against half-tile footprint [w2, d2] (1 half-tile = 0.5m -> full tile 1m? Use Opus spec: ±(w2/2, d2/2) + 0.05!)
	var aabb_d: Dictionary = lint_res.get("aabb", {}) as Dictionary
	var mn_a: Array = aabb_d.get("min", [0.0, 0.0, 0.0]) as Array
	var mx_a: Array = aabb_d.get("max", [0.0, 0.0, 0.0]) as Array
	if mn_a.size() < 3 or mx_a.size() < 3:
		return {"ok": false, "reason": "ugc_out_of_bounds"}
	var min_v := Vector3(float(mn_a[0]), float(mn_a[1]), float(mn_a[2]))
	var max_v := Vector3(float(mx_a[0]), float(mx_a[1]), float(mx_a[2]))
	var sz_v := max_v - min_v
	var hx_lim := float(w2) * 0.5 + 0.05
	var hz_lim := float(d2) * 0.5 + 0.05
	if absf(min_v.x) > hx_lim or absf(max_v.x) > hx_lim or absf(min_v.z) > hz_lim or absf(max_v.z) > hz_lim:
		return {"ok": false, "reason": "ugc_out_of_bounds", "aabb": aabb_d}
	if min_v.y < -0.02:
		return {"ok": false, "reason": "ugc_out_of_bounds", "aabb": aabb_d}
	if place == "floor" and (sz_v.y > 2.6 or max_v.y > 2.62):
		return {"ok": false, "reason": "ugc_out_of_bounds", "aabb": aabb_d}
	if place == "surface" and (sz_v.y > 1.2 or max_v.y > 1.22):
		return {"ok": false, "reason": "ugc_out_of_bounds", "aabb": aabb_d}
	if place == "rug" and (sz_v.y > 0.12 or max_v.y > 0.12):
		return {"ok": false, "reason": "ugc_out_of_bounds", "aabb": aabb_d}
	if place == "wall" and (sz_v.z > 0.55 or sz_v.y > 2.2 or max_v.y > 2.22):
		return {"ok": false, "reason": "ugc_out_of_bounds", "aabb": aabb_d}

	# S6: Tag contracts strictly asserted against expanded build_ugc_package output!
	var pkg: Dictionary = _ugc_builder().build_ugc_package(catalog, clean_bp, int(clean_bp["default_seed"]))
	if tags_clean.has("arch"):
		if w2 not in [4, 6] or d2 != 2 or place != "floor" or sz_v.z > 1.5 or max_v.y < 2.15 or prim_exp > 72 or not arch_clear(pkg.get("mesh")):
			return {"ok": false, "reason": "ugc_tag_contract", "detail": "arch_requires_clear_passage"}
	if tags_clean.has("seat"):
		var has_seat := false
		var sk_pkg: Variant = pkg.get("sockets", [])
		if sk_pkg is Array:
			for sv in (sk_pkg as Array):
				if sv is Dictionary and String((sv as Dictionary).get("type", "")) == "seat":
					has_seat = true
					break
		if not has_seat:
			return {"ok": false, "reason": "ugc_tag_contract", "detail": "seat_requires_seat_socket"}
	if tags_clean.has("table"):
		var sp_pkg: Variant = pkg.get("surface_planes", [])
		if not (sp_pkg is Array) or (sp_pkg as Array).is_empty():
			return {"ok": false, "reason": "ugc_tag_contract", "detail": "table_requires_surface_plane"}
	if tags_clean.has("light"):
		var lt_pkg: Variant = pkg.get("lights", [])
		if not (lt_pkg is Array) or (lt_pkg as Array).is_empty():
			return {"ok": false, "reason": "ugc_tag_contract", "detail": "light_requires_light_def"}

	# S7: Pure CPU 32x32 isometric preview rasterizer — assert PRE-FINALIZE raw pixels (ZERO pure black & >= 24 solid pixels)!
	var prev: Dictionary = _ugc_builder().rasterize_32x32_preview(catalog, clean_bp, int(clean_bp["default_seed"]))
	var solid_px := int(prev.get("raw_solid_px", prev.get("solid_px", 0)))
	var pure_black_px := int(prev.get("raw_pure_black_px", _count_preview_pure_black(prev)))
	if pure_black_px > 0 or solid_px < MIN_SOLID_PX:
		return {"ok": false, "reason": "ugc_pure_black", "pure_black_px": pure_black_px, "solid_px": solid_px}

	var dom_col := _dominant_color_hex(catalog, dominant_ramp)
	return {
		"ok": true,
		"item_id": item_id,
		"bp_hash": bp_hash,
		"name": disp_name,
		"place": place,
		"fp": [w2, d2],
		"tags": tags_clean,
		"color": dom_col,
		"bp": clean_bp,
		"lint": lint_res,
		"aabb": aabb_d,
		"triangle_count": tri_cnt,
		"preview": {
			"png_base64": String(prev.get("png_base64", "")),
			"ascii_16x16": prev.get("ascii_16x16", []),
			"solid_px": solid_px,
			"pure_black_px": pure_black_px,
		},
		"warnings": lint_res.get("warnings", []),
	}


static func _stage_s0(args: Dictionary) -> Dictionary:
	var st := {"nodes": 0, "ok": true, "reason": ""}
	_check_json_tree(args, 0, st)
	if not bool(st["ok"]):
		return {"ok": false, "reason": String(st["reason"])}
	var canonical := IsleSaveScript._canonical_str(args)
	if canonical.to_utf8_buffer().size() > MAX_BYTES:
		return {"ok": false, "reason": "ugc_too_large"}
	return {"ok": true}


static func _check_json_tree(v: Variant, depth: int, st: Dictionary) -> void:
	if not bool(st["ok"]):
		return
	if depth > MAX_JSON_DEPTH:
		st["ok"] = false; st["reason"] = "ugc_too_large"; return
	st["nodes"] = int(st["nodes"]) + 1
	if int(st["nodes"]) > MAX_JSON_NODES:
		st["ok"] = false; st["reason"] = "ugc_too_large"; return
	match typeof(v):
		TYPE_FLOAT:
			var f := float(v)
			if is_nan(f) or is_inf(f):
				st["ok"] = false; st["reason"] = "ugc_too_large"
		TYPE_STRING:
			if String(v).length() > MAX_STRING_LEN:
				st["ok"] = false; st["reason"] = "ugc_too_large"
		TYPE_ARRAY:
			for it in (v as Array):
				_check_json_tree(it, depth + 1, st)
		TYPE_DICTIONARY:
			var d := v as Dictionary
			for k in d.keys():
				if String(k).length() > MAX_STRING_LEN:
					st["ok"] = false; st["reason"] = "ugc_too_large"; return
				_check_json_tree(d[k], depth + 1, st)


const AUX_RAMP_KEYS: Array[String] = [
	"ramp", "trim_ramp", "accent_ramp", "frame_ramp", "cap_ramp",
	"groove_ramp", "roof_ramp", "secondary_ramp", "band_ramp", "inner_ramp", "outer_ramp", "keystone_ramp",
]


static func _estimate_repeat_count(pd: Dictionary) -> int:
	if pd.has("count"):
		var raw_cnt: Variant = pd.get("count", 1)
		if raw_cnt is int or raw_cnt is float:
			return clampi(int(round(float(raw_cnt))), 1, 32)
		return 32 # Conservative cap for expression count
	if pd.has("spacing_m") and pd.has("span"):
		var raw_sp: Variant = pd.get("spacing_m", 0.5)
		var raw_span: Variant = pd.get("span", 1.0)
		if (raw_sp is int or raw_sp is float) and (raw_span is int or raw_span is float):
			var sp_m := maxf(0.05, float(raw_sp))
			return clampi(int(ceil(absf(float(raw_span)) / sp_m)) + 1, 1, 32)
		return 32
	return 4 if String(pd.get("kind", "")).strip_edges().to_lower() == "repeat_radial" else 1


static func _validate_single_ramp(rmp_v: Variant, slot_s: String) -> Dictionary:
	if typeof(rmp_v) != TYPE_STRING:
		return {"ok": false, "reason": "ugc_bad_ramp"}
	var rmp := String(rmp_v).strip_edges()
	if rmp.is_empty() or rmp.begins_with("$") or rmp == "outline" or not (rmp in UGC_RAMP_WHITELIST):
		return {"ok": false, "reason": "ugc_bad_ramp", "ramp": rmp}
	if (rmp in GLASS_ONLY_RAMPS) and slot_s != "glass":
		return {"ok": false, "reason": "ugc_bad_ramp", "ramp": rmp}
	return {"ok": true, "ramp": rmp}


static func _validate_all_node_ramps(pd: Dictionary, slot_s: String, ramp_counts: Dictionary) -> Dictionary:
	var primary := _validate_single_ramp(pd.get("ramp", "wood_oak"), slot_s)
	if not bool(primary.get("ok", false)):
		return primary
	var p_rmp := String(primary["ramp"])
	ramp_counts[p_rmp] = int(ramp_counts.get(p_rmp, 0)) + 1
	for rk in AUX_RAMP_KEYS:
		if rk != "ramp" and pd.has(rk):
			var chk := _validate_single_ramp(pd[rk], slot_s)
			if not bool(chk.get("ok", false)):
				return chk
	for sub_k in ["plank_grooves", "trim", "bevel_trim"]:
		if pd.has(sub_k) and pd[sub_k] is Dictionary:
			var sd := pd[sub_k] as Dictionary
			for rk in AUX_RAMP_KEYS:
				if sd.has(rk):
					var chk2 := _validate_single_ramp(sd[rk], slot_s)
					if not bool(chk2.get("ok", false)):
						return chk2
	return {"ok": true}


static func _walk_and_canonicalize_prims(prims: Array, depth: int) -> Dictionary:
	if depth > MAX_NESTING_DEPTH:
		return {"ok": false, "reason": "ugc_visit_budget"}
	var total_visits := 0
	var total_leaves := 0
	var ramp_counts: Dictionary = {}
	var canonical_out: Array = []
	for pv in prims:
		if not (pv is Dictionary):
			return {"ok": false, "reason": "ugc_bad_kind"}
		var pd := (pv as Dictionary).duplicate(true)

		# Support inline repeat_linear / repeat_radial syntax sugar (same semantics as ugc_declarative_v2!)
		for inline_k in ["repeat_linear", "repeat_radial"]:
			if pd.has(inline_k):
				var rk_val: Variant = pd[inline_k]
				if not (rk_val is Dictionary):
					return {"ok": false, "reason": "ugc_bad_kind"}
				var stripped := pd.duplicate(true)
				stripped.erase(inline_k)
				var wrap := (rk_val as Dictionary).duplicate(true)
				wrap["kind"] = inline_k
				wrap["items"] = [stripped]
				pd = wrap
				break

		var kind_v: Variant = pd.get("kind", pd.get("type", ""))
		if typeof(kind_v) != TYPE_STRING:
			return {"ok": false, "reason": "ugc_bad_kind"}
		var kind := String(kind_v).strip_edges().to_lower()
		pd["kind"] = kind
		pd.erase("type")

		if kind in CONTAINER_KINDS:
			# Accept items / children / primitives and canonicalize strictly to `items` (matches ugc_declarative_v2!)
			var ch_v: Variant = null
			var list_keys := 0
			for ck in ["items", "children", "primitives"]:
				if pd.has(ck):
					list_keys += 1
					ch_v = pd[ck]
			if list_keys > 1 or not (ch_v is Array):
				return {"ok": false, "reason": "ugc_bad_kind"}
			var cnt_max := 1
			if kind == "repeat_linear" or kind == "repeat_radial":
				cnt_max = _estimate_repeat_count(pd)
			var sub := _walk_and_canonicalize_prims(ch_v as Array, depth + 1)
			if not bool(sub.get("ok", false)):
				return sub
			pd.erase("children")
			pd.erase("primitives")
			pd["items"] = sub["canonical"]
			total_visits += 1 + cnt_max * maxi(1, int(sub["visits"]))
			total_leaves += cnt_max * int(sub["leaves"])
			if total_visits > MAX_VISIT_BUDGET or total_leaves > MAX_LEAF_ESTIMATE:
				return {"ok": false, "reason": "ugc_visit_budget", "visits": total_visits, "leaves": total_leaves}
			var sub_rc: Dictionary = sub.get("ramp_counts", {}) as Dictionary
			for rk in sub_rc.keys():
				ramp_counts[rk] = int(ramp_counts.get(rk, 0)) + int(sub_rc[rk]) * cnt_max
			canonical_out.append(pd)
		elif kind in UGC_LEAF_KINDS:
			total_visits += 1
			total_leaves += 1
			if total_visits > MAX_VISIT_BUDGET or total_leaves > MAX_LEAF_ESTIMATE:
				return {"ok": false, "reason": "ugc_visit_budget", "visits": total_visits, "leaves": total_leaves}
			var slot_s := String(pd.get("slot", "palette")).strip_edges().to_lower()
			pd["slot"] = slot_s
			var rchk := _validate_all_node_ramps(pd, slot_s, ramp_counts)
			if not bool(rchk.get("ok", false)):
				return rchk
			canonical_out.append(pd)
		else:
			return {"ok": false, "reason": "ugc_bad_kind", "kind": kind}
	var dom := "wood_oak"
	var best_c := -1
	for rk in ramp_counts.keys():
		var c := int(ramp_counts[rk])
		if c > best_c:
			best_c = c; dom = String(rk)
	return {"ok": true, "visits": total_visits, "leaves": total_leaves, "dominant_ramp": dom, "ramp_counts": ramp_counts, "canonical": canonical_out}


static func _stage_s3_lights(bp_in: Dictionary, tags: Array[String]) -> Dictionary:
	var has_light_tag := tags.has("light")
	var raw_l: Array = bp_in.get("lights", []) as Array if bp_in.get("lights") is Array else []
	var raw_dl: Array = bp_in.get("declarative_lights", []) as Array if bp_in.get("declarative_lights") is Array else []
	var total_l := raw_l.size() + raw_dl.size()
	if not has_light_tag:
		if total_l > 0:
			return {"ok": false, "reason": "ugc_tag_contract", "detail": "lights_require_light_tag"}
		return {"ok": true, "lights": [], "declarative_lights": []}
	if total_l < 1 or total_l > 2:
		return {"ok": false, "reason": "ugc_tag_contract", "detail": "light_tag_needs_1_to_2_lights"}
	for arr in [raw_l, raw_dl]:
		for lv in arr:
			if not (lv is Dictionary):
				return {"ok": false, "reason": "ugc_pure_black"}
			var col_s := String((lv as Dictionary).get("color", "#FFE4B5")).strip_edges().to_upper()
			if not _is_safe_light_hex(col_s):
				return {"ok": false, "reason": "ugc_pure_black", "color": col_s}
	var norm_l: Array = []
	for lv in raw_l:
		var d1 := (lv as Dictionary).duplicate(true)
		if not d1.has("offset") and d1.has("pos"):
			d1["offset"] = d1["pos"]
		norm_l.append(d1)
	var norm_dl: Array = []
	for lv2 in raw_dl:
		var d2 := (lv2 as Dictionary).duplicate(true)
		if not d2.has("offset") and d2.has("pos"):
			d2["offset"] = d2["pos"]
		norm_dl.append(d2)
	var clean_l = _home_pkg()._sanitize_lights_array(norm_l)
	var clean_dl = _home_pkg()._sanitize_lights_array(norm_dl)
	return {"ok": true, "lights": clean_l, "declarative_lights": clean_dl}


static func _is_safe_light_hex(col_s: String) -> bool:
	if ALLOWED_LIGHT_HEX.has(col_s):
		return true
	if not col_s.begins_with("#") or col_s.length() != 7:
		return false
	if not Color.html_is_valid(col_s):
		return false
	var c := Color.html(col_s)
	return c.r8 >= 0x30 and c.g8 >= 0x30 and c.b8 >= 0x30


static func _count_preview_pure_black(prev: Dictionary) -> int:
	var img_v: Variant = prev.get("image", null)
	var img: Image = img_v as Image if img_v is Image else null
	if img == null:
		var b64 := String(prev.get("png_base64", ""))
		if not b64.is_empty():
			var tmp := Image.new()
			if tmp.load_png_from_buffer(Marshalls.base64_to_raw(b64)) == OK:
				img = tmp
	if img == null or img.is_empty():
		return 0
	var blacks := 0
	for y in range(img.get_height()):
		for x in range(img.get_width()):
			var px := img.get_pixel(x, y)
			if px.a > 0.05 and px.r8 == 0 and px.g8 == 0 and px.b8 == 0:
				blacks += 1
	return blacks


static func _dominant_color_hex(catalog: ValleyCatalog, ramp_name: String) -> String:
	if catalog != null and catalog.ramp_base_colors.has(ramp_name):
		var c: Color = catalog.ramp_base_colors[ramp_name] as Color
		return "#" + c.to_html(false).to_upper()
	return "#C99862"


static func arch_clear(mesh: Mesh) -> bool:
	if mesh == null:
		return false
	var faces := mesh.get_faces()
	var supports := 0
	var lintel := false
	for i in range(0, faces.size(), 3):
		var a := faces[i]
		var b := faces[i + 1]
		var c := faces[i + 2]
		var lo := a.min(b).min(c)
		var hi := a.max(b).max(c)
		if hi.x > -0.55 and lo.x < 0.55:
			if lo.y < 2.15:
				return false
			lintel = true
		elif lo.y < 0.1:
			supports |= 1 if hi.x < 0 else 2
	return supports == 3 and lintel
