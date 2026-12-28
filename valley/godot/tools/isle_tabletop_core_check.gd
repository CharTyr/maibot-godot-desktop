extends SceneTree
## Headless Core Regression Suite for MaiValley UGC Tabletop System (Wave 1 · Worktree 1).
## Isolated temporary directories only; never touches default user:// saves.
##
## Coverage:
##   1. Schema & Bundle Budgets: real 《潮桥湾》 (17 sketches, 198 instances, 16 stops) <= 24576 B/blob,
##      4-layer identity separation, static DoS / pure-black / forbidden-word / zero-weight dice checks.
##   2. Licensing (play_only / allow_copy / allow_remix) & Immutable Remix Lineage + Gift Attribution.
##   3. Full Cross-Engine Golden Replay Fixtures (`valley/tools/tabletop_parity_fixtures.json`, 7 cases).
##   4. Built-in 《潮桥湾》 2 Games x 2 Modes (4 combos) + Headless `simulate_match` (zero box mutation).
##   5. `IsleTabletopWorldBridge` Independent Lifecycle (cafe pocket open, close UI / collapse pet
##      keeps match live, blocklist filtering, world-event earshot/whitelist, human takeover preemption).
##   6. Save Lifecycle Closure: Cross-slot gift -> save/reboot -> orphan sweep -> corrupt primary ->
##      backup recovery -> .mvsave.json export/import into fresh store -> reassemble 198 instances & play!

const Schema = preload("res://scripts/isle/tabletop/isle_tabletop_schema.gd")
const EngineScript = preload("res://scripts/isle/tabletop/isle_tabletop_engine.gd")
const Starter = preload("res://scripts/isle/tabletop/isle_tabletop_starter.gd")
const BridgeScript = preload("res://scripts/isle/tabletop/isle_tabletop_world_bridge.gd")
const IsleUgcRegistryScript = preload("res://scripts/isle/agents/isle_ugc_registry.gd")
const IsleSaveScript = preload("res://scripts/isle/core/isle_save.gd")
const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const IsleHarborIdentityScript = preload("res://scripts/isle/social/isle_harbor_identity.gd")

var _pass: int = 0
var _fail: int = 0
var _failures: Array[String] = []
var _tmp_dirs: Array[String] = []


func _assert(cond: bool, label: String, detail: Variant = "") -> void:
	if cond:
		_pass += 1
		print("  [OK] %s" % label)
	else:
		_fail += 1
		var msg := "%s (%s)" % [label, str(detail)] if not str(detail).is_empty() else label
		_failures.append(msg)
		printerr("  [FAIL] %s" % msg)


func _make_tmp_dir(tag: String) -> String:
	var stamp := "%d_%d_%d" % [int(Time.get_unix_time_from_system()), OS.get_process_id(), int(Time.get_ticks_usec() % 100000)]
	var p := "/tmp/mv_tabletop_%s_%s" % [tag, stamp]
	DirAccess.make_dir_recursive_absolute(p)
	_tmp_dirs.append(p)
	return p


static func _rm_tree(abs_dir: String) -> void:
	if abs_dir.is_empty() or not DirAccess.dir_exists_absolute(abs_dir):
		return
	var d := DirAccess.open(abs_dir)
	if d != null:
		d.list_dir_begin()
		var fn := d.get_next()
		while not fn.is_empty():
			if fn != "." and fn != "..":
				var child := "%s/%s" % [abs_dir.trim_suffix("/"), fn]
				if d.current_is_dir():
					_rm_tree(child)
				else:
					DirAccess.remove_absolute(child)
			fn = d.get_next()
		d.list_dir_end()
	DirAccess.remove_absolute(abs_dir)


func _cleanup_tmp() -> void:
	for p in _tmp_dirs:
		_rm_tree(p)
	_tmp_dirs.clear()


func _initialize() -> void:
	call_deferred("_run_all")


func _run_all() -> void:
	print("=== MaiValley UGC Tabletop Core Regression Suite (Wave 1) ===")
	_test_starter_readiness_perf()
	_test_schema_and_tidebridge_bundles()
	_test_incremental_packing_parity_and_boundaries()
	_test_licensing_remix_lineage_and_gifts()
	_test_blob_lifetime()
	_test_parity_fixtures()
	_test_tidebridge_four_combos_and_sim()
	_test_world_bridge_lifecycle()
	await _test_save_gift_sweep_recovery_export_import()
	await _test_remix_parent_v1_v2_orphan_sweep_and_export_import()

	_cleanup_tmp()

	if _fail > 0:
		printerr("ISLE_TABLETOP_CORE_CHECK_FAIL pass=%d fail=%d" % [_pass, _fail])
		for f_msg in _failures:
			printerr("  -> %s" % f_msg)
		quit(1)
		return
	print("ISLE_TABLETOP_CORE_CHECK_PASS pass=%d fail=0" % _pass)
	quit(0)


# ==============================================================================
# 0. Starter Read-Only Readiness & Cold/Warm Performance Gate
# ==============================================================================
func _test_starter_readiness_perf() -> void:
	print("-- 0. IsleTabletopStarter.is_tidebridge_starter_ready() cold & warm latency --")
	var t0 := Time.get_ticks_usec()
	var ready_first := Starter.is_tidebridge_starter_ready()
	var first_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	_assert(ready_first and first_ms < 40.0, "0.1 Cold is_tidebridge_starter_ready() succeeds under 40ms (%.2f ms)" % first_ms, first_ms)

	var repeat_max_ms := 0.0
	var repeat_sum_us := 0
	var all_ready := true
	const REPEAT_N := 16
	for _i in range(REPEAT_N):
		var tr0 := Time.get_ticks_usec()
		var ok_r := Starter.is_tidebridge_starter_ready()
		var dt_us := Time.get_ticks_usec() - tr0
		repeat_sum_us += dt_us
		repeat_max_ms = maxf(repeat_max_ms, float(dt_us) / 1000.0)
		if not ok_r:
			all_ready = false
	var repeat_avg_ms := float(repeat_sum_us) / float(REPEAT_N) / 1000.0
	_assert(
		all_ready and repeat_max_ms < 1.0,
		"0.2 Warm is_tidebridge_starter_ready() x%d stays under 1ms (avg=%.4f ms, max=%.4f ms)" % [REPEAT_N, repeat_avg_ms, repeat_max_ms],
		{"avg_ms": repeat_avg_ms, "max_ms": repeat_max_ms}
	)


# ==============================================================================
# 1. Schema, Bundle Packing/Assembly & Static Safety Gates
# ==============================================================================
func _test_schema_and_tidebridge_bundles() -> void:
	print("-- 1. Schema, Tidebridge 24KB bundle budgets & static safety --")
	var full_box := Starter.load_tidebridge_full_box()
	_assert(not full_box.is_empty(), "1.1 Starter Tidebridge JSON loads cleanly")
	var board_in := full_box.get("board", {}) as Dictionary
	var sk_in := board_in.get("inline_sketches", {}) as Dictionary
	var inst_in := board_in.get("inline_instances", []) as Array
	var stops_in := board_in.get("stops", []) as Array
	_assert(sk_in.size() == 17 and inst_in.size() == 198 and stops_in.size() == 16, "1.2 Tidebridge has 17 real sketches, 198 instances, 16 stops", [sk_in.size(), inst_in.size(), stops_in.size()])

	var packed := Schema.pack_box_to_bundles(full_box)
	_assert(bool(packed.get("ok", false)), "1.3 Tidebridge packs into bundles cleanly", packed.get("error", ""))
	var manifest := packed["manifest"] as Dictionary
	var blobs := packed["blobs"] as Dictionary
	var bundle_bytes := packed["bundle_bytes"] as Dictionary
	var all_under_budget := true
	for bh in bundle_bytes.keys():
		if int(bundle_bytes[bh]) > Schema.MAX_BLOB_BYTES:
			all_under_budget = false
	_assert(all_under_budget and int(packed["manifest_bytes"]) <= Schema.MAX_BLOB_BYTES, "1.4 Manifest & every sketch/layout bundle strictly <= 24576 B", bundle_bytes)
	_assert(int(packed["instance_count"]) == 198 and int(packed["instance_count"]) <= Schema.MAX_LAYOUT_INSTANCES, "1.5 Layout instance count 198 <= 256 cap", packed["instance_count"])
	_assert((manifest["board"]["sketch_bundle_hashes"] as Array).size() <= Schema.MAX_SKETCH_BUNDLES and (manifest["board"]["layout_bundle_hashes"] as Array).size() <= Schema.MAX_LAYOUT_BUNDLES, "1.6 Bundle counts within <= 4 sketch / <= 4 layout caps")

	# Four-layer identity: appearance_bp_hash != box_version_hash, and changing rules changes box_version_hash while keeping appearance_bp_hash
	var app_h := String(manifest["appearance_bp_hash"])
	var ver_h1 := String(packed["manifest_hash"])
	_assert(Schema.is_sha256_hex(app_h) and Schema.is_sha256_hex(ver_h1) and app_h != ver_h1, "1.7 Layer-1 appearance_bp_hash is independent from Layer-2 box_version_hash")
	var variant_manifest := manifest.duplicate(true)
	variant_manifest["summary"] = "同款外观不同规则版本"
	var ver_h2 := Schema.compute_manifest_hash(variant_manifest)
	_assert(String(variant_manifest["appearance_bp_hash"]) == app_h and ver_h2 != ver_h1, "1.8 Same appearance_bp_hash yields distinct box_version_hash on content change")

	# Re-assembly roundtrip & corruption checks
	var assembled := Schema.assemble_box_from_bundles(manifest, blobs)
	_assert(bool(assembled.get("ok", false)) and (assembled["sketches"] as Dictionary).size() == 17 and (assembled["instances"] as Array).size() == 198, "1.9 assemble_box_from_bundles restores all 17 sketches and 198 instances losslessly")
	var missing_blobs := blobs.duplicate(true)
	missing_blobs.erase(String((manifest["board"]["layout_bundle_hashes"] as Array)[0]))
	var asm_miss := Schema.assemble_box_from_bundles(manifest, missing_blobs)
	_assert(not bool(asm_miss.get("ok", true)) and String(asm_miss.get("error", "")) == "missing_layout_bundle", "1.10 Missing layout bundle rejected by assemble_box_from_bundles", asm_miss)

	# Static safety rejections: pure black, forbidden word, unknown rule op, zero-weight die, >256 instances
	var bad_black := manifest.duplicate(true)
	var pure_black_s := "#" + "00" + "00" + "00"
	((bad_black["shared_kit"]["piece_templates"] as Array)[0] as Dictionary)["color_hex"] = pure_black_s
	var v_blk := Schema.validate_box_manifest(bad_black)
	_assert(not bool(v_blk.get("ok", true)) and String(v_blk.get("error", "")) == "forbidden_pure_black", "1.11 Pure black hex rejected statically", v_blk)

	var bad_word := manifest.duplicate(true)
	bad_word["summary"] = "赠送" + String.chr(0x94C3) + String.chr(0x94B1)
	var v_word := Schema.validate_box_manifest(bad_word)
	_assert(not bool(v_word.get("ok", true)) and String(v_word.get("error", "")) == "forbidden_word", "1.12 Forbidden currency term rejected statically", v_word)

	var bad_op := manifest.duplicate(true)
	((bad_op["games"] as Array)[0]["rules"] as Array).append({"id": "bad", "event": "turn_start", "cond": [], "actions": [{"op": "exec_shell"}]})
	var v_op := Schema.validate_box_manifest(bad_op)
	_assert(not bool(v_op.get("ok", true)) and String(v_op.get("error", "")) == "unknown_action_op", "1.13 Non-whitelisted rule action op rejected statically", v_op)

	var zero_die_box := manifest.duplicate(true)
	for fv in (((zero_die_box["shared_kit"]["dice_templates"] as Array)[0] as Dictionary)["faces"] as Array):
		(fv as Dictionary)["weight"] = 0.0
	var v_zd := Schema.validate_box_manifest(zero_die_box)
	_assert(not bool(v_zd.get("ok", true)) and String(v_zd.get("error", "")) == "invalid_dice_zero_weight", "1.14 Static zero-weight die rejected", v_zd)

	var over_inst := full_box.duplicate(true)
	var inst_257: Array = (over_inst["board"]["inline_instances"] as Array).duplicate(true)
	while inst_257.size() < 257:
		inst_257.append({"id": "pin", "at": [1.0, 1.0, 1.0], "cell_size": 0.2, "yaw": 0.0})
	over_inst["board"]["inline_instances"] = inst_257
	var pk_over := Schema.pack_box_to_bundles(over_inst)
	_assert(not bool(pk_over.get("ok", true)) and String(pk_over.get("error", "")) == "layout_instances_exceed_cap", "1.15 >256 layout instances rejected", pk_over)


# ==============================================================================
# 1B. Incremental Bundle Packing Parity, Escapes, Cross-Bundle & Budget Edges
# ==============================================================================
static func _ref_pack_bundles_full_reserialize(inline_sketches: Dictionary, inline_instances: Array) -> Dictionary:
	## Reference O(n^2) full-bundle byte_size packing used strictly as a byte-for-byte oracle.
	var sketch_bundles: Dictionary = {}
	var sketch_bundle_hashes: Array[String] = []
	var bundle_bytes: Dictionary = {}
	var sketch_keys: Array[String] = []
	for sk_k in inline_sketches.keys():
		sketch_keys.append(String(sk_k))
	sketch_keys.sort()

	if not sketch_keys.is_empty():
		var cur_sk_map: Dictionary = {}
		for sk_id in sketch_keys:
			var candidate := cur_sk_map.duplicate(true)
			candidate[sk_id] = inline_sketches[sk_id]
			var sz := Schema.byte_size({"schema_version": Schema.SCHEMA_VERSION, "bundle_kind": "sketches", "sketches": candidate})
			if sz <= Schema.MAX_BLOB_BYTES:
				cur_sk_map = candidate
			else:
				if cur_sk_map.is_empty():
					return {"ok": false, "error": "single_sketch_exceeds_blob_budget", "sketch_id": sk_id, "bytes": sz}
				var flush_b := {"schema_version": Schema.SCHEMA_VERSION, "bundle_kind": "sketches", "sketches": cur_sk_map}
				var fh := Schema.compute_hash(flush_b)
				sketch_bundles[fh] = flush_b
				sketch_bundle_hashes.append(fh)
				bundle_bytes[fh] = Schema.byte_size(flush_b)
				if sketch_bundle_hashes.size() >= Schema.MAX_SKETCH_BUNDLES:
					return {"ok": false, "error": "sketch_bundles_exceed_cap"}
				cur_sk_map = {sk_id: inline_sketches[sk_id]}
				var single_sz := Schema.byte_size({"schema_version": Schema.SCHEMA_VERSION, "bundle_kind": "sketches", "sketches": cur_sk_map})
				if single_sz > Schema.MAX_BLOB_BYTES:
					return {"ok": false, "error": "single_sketch_exceeds_blob_budget", "sketch_id": sk_id, "bytes": single_sz}
		if not cur_sk_map.is_empty():
			if sketch_bundle_hashes.size() >= Schema.MAX_SKETCH_BUNDLES:
				return {"ok": false, "error": "sketch_bundles_exceed_cap"}
			var last_b := {"schema_version": Schema.SCHEMA_VERSION, "bundle_kind": "sketches", "sketches": cur_sk_map}
			var lh := Schema.compute_hash(last_b)
			sketch_bundles[lh] = last_b
			sketch_bundle_hashes.append(lh)
			bundle_bytes[lh] = Schema.byte_size(last_b)

	var layout_bundles: Dictionary = {}
	var layout_bundle_hashes: Array[String] = []
	if not inline_instances.is_empty():
		var cur_insts: Array = []
		for inst_v in inline_instances:
			var cand_arr := cur_insts.duplicate(true)
			cand_arr.append(inst_v)
			var sz_l := Schema.byte_size({"schema_version": Schema.SCHEMA_VERSION, "bundle_kind": "layout", "instances": cand_arr})
			if sz_l <= Schema.MAX_BLOB_BYTES:
				cur_insts = cand_arr
			else:
				if cur_insts.is_empty():
					return {"ok": false, "error": "single_instance_exceeds_blob_budget", "bytes": sz_l}
				var flush_lb := {"schema_version": Schema.SCHEMA_VERSION, "bundle_kind": "layout", "instances": cur_insts}
				var flh := Schema.compute_hash(flush_lb)
				layout_bundles[flh] = flush_lb
				layout_bundle_hashes.append(flh)
				bundle_bytes[flh] = Schema.byte_size(flush_lb)
				if layout_bundle_hashes.size() >= Schema.MAX_LAYOUT_BUNDLES:
					return {"ok": false, "error": "layout_bundles_exceed_cap"}
				cur_insts = [inst_v]
				var single_lsz := Schema.byte_size({"schema_version": Schema.SCHEMA_VERSION, "bundle_kind": "layout", "instances": cur_insts})
				if single_lsz > Schema.MAX_BLOB_BYTES:
					return {"ok": false, "error": "single_instance_exceeds_blob_budget", "bytes": single_lsz}
		if not cur_insts.is_empty():
			if layout_bundle_hashes.size() >= Schema.MAX_LAYOUT_BUNDLES:
				return {"ok": false, "error": "layout_bundles_exceed_cap"}
			var last_lb := {"schema_version": Schema.SCHEMA_VERSION, "bundle_kind": "layout", "instances": cur_insts}
			var llh := Schema.compute_hash(last_lb)
			layout_bundles[llh] = last_lb
			layout_bundle_hashes.append(llh)
			bundle_bytes[llh] = Schema.byte_size(last_lb)

	return {
		"ok": true,
		"sketch_bundle_hashes": sketch_bundle_hashes,
		"layout_bundle_hashes": layout_bundle_hashes,
		"sketch_bundles": sketch_bundles,
		"layout_bundles": layout_bundles,
		"bundle_bytes": bundle_bytes,
	}


func _test_incremental_packing_parity_and_boundaries() -> void:
	print("-- 1B. Incremental packing byte-for-byte parity (1/32/64/128/198/256/257, escapes, caps) --")
	var full_box := Starter.load_tidebridge_full_box()
	var base_sketches: Dictionary = full_box["board"]["inline_sketches"] as Dictionary
	var base_insts: Array = full_box["board"]["inline_instances"] as Array

	var crossed_layout_boundary := false
	for n_v in [1, 32, 64, 128, 198, 256, 257]:
		var n := int(n_v)
		var sample := full_box.duplicate(true)
		var entries: Array = []
		if n == 198:
			entries = base_insts.duplicate(true)
		else:
			for i in range(n):
				var ins: Dictionary = (base_insts[i % base_insts.size()] as Dictionary).duplicate(true)
				# Multi-byte UTF-8 Chinese + emoji + JSON escapes (\", \\, \n, \t) + variable padding
				ins["note"] = "潮桥湾🌊\"\\\n\t,3.14]" + "x".repeat(i % 41)
				entries.append(ins)
		sample["board"]["inline_instances"] = entries

		var t_pack0 := Time.get_ticks_usec()
		var packed := Schema.pack_box_to_bundles(sample)
		var pack_ms := float(Time.get_ticks_usec() - t_pack0) / 1000.0

		if n == 257:
			_assert(
				not bool(packed.get("ok", true)) and String(packed.get("error", "")) == "layout_instances_exceed_cap",
				"1B.sample[257] exceeds 256 cap and is rejected",
				packed
			)
			continue

		var ref_res := _ref_pack_bundles_full_reserialize(base_sketches, entries)
		var got_sk_hashes: Array = packed["manifest"]["board"]["sketch_bundle_hashes"] as Array
		var got_ly_hashes: Array = packed["manifest"]["board"]["layout_bundle_hashes"] as Array
		var hashes_match := (
			Schema.canonical_json(got_sk_hashes) == Schema.canonical_json(ref_res["sketch_bundle_hashes"])
			and Schema.canonical_json(got_ly_hashes) == Schema.canonical_json(ref_res["layout_bundle_hashes"])
		)
		var blobs_match := true
		if hashes_match:
			for sh in got_sk_hashes:
				var sh_s := String(sh)
				var got_b: Variant = (packed["sketch_bundles"] as Dictionary).get(sh_s, {})
				var ref_b: Variant = (ref_res["sketch_bundles"] as Dictionary).get(sh_s, {})
				if Schema.canonical_json(got_b) != Schema.canonical_json(ref_b) or int((packed["bundle_bytes"] as Dictionary).get(sh_s, -1)) != int((ref_res["bundle_bytes"] as Dictionary).get(sh_s, -2)):
					blobs_match = false
			for lh in got_ly_hashes:
				var lh_s := String(lh)
				var got_l: Variant = (packed["layout_bundles"] as Dictionary).get(lh_s, {})
				var ref_l: Variant = (ref_res["layout_bundles"] as Dictionary).get(lh_s, {})
				if Schema.canonical_json(got_l) != Schema.canonical_json(ref_l) or int((packed["bundle_bytes"] as Dictionary).get(lh_s, -1)) != int((ref_res["bundle_bytes"] as Dictionary).get(lh_s, -2)):
					blobs_match = false
		if got_ly_hashes.size() >= 2:
			crossed_layout_boundary = true
		_assert(
			bool(packed.get("ok", false)) and hashes_match and blobs_match,
			"1B.sample[%d] matches full-reserialize oracle byte-for-byte (%d layout bundles, %.2f ms)" % [n, got_ly_hashes.size(), pack_ms],
			{"hashes_match": hashes_match, "blobs_match": blobs_match, "ly_count": got_ly_hashes.size()}
		)
	_assert(crossed_layout_boundary, "1B.cross_layout_bundle sample suite crossed >= 2 layout bundles")

	# Sketch cross-bundle parity with UTF-8 + escaped sketch keys
	var sk_stress := full_box.duplicate(true)
	var sk_map_s: Dictionary = (sk_stress["board"]["inline_sketches"] as Dictionary).duplicate(true)
	var template_sk: Dictionary = (sk_map_s[sk_map_s.keys()[0]] as Dictionary).duplicate(true)
	var long_rle := "1A2B3C4D".repeat(380) # 3040 chars <= 3600 MAX_SKETCH_RLE_LEN
	for si in range(10):
		var sk_key := "草图_%02d_\"\\\t" % si
		var sk_copy := template_sk.duplicate(true)
		sk_copy["rle"] = long_rle
		sk_map_s[sk_key] = sk_copy
	sk_stress["board"]["inline_sketches"] = sk_map_s
	sk_stress["board"]["inline_instances"] = [base_insts[0]]
	var pk_sk := Schema.pack_box_to_bundles(sk_stress)
	var ref_sk := _ref_pack_bundles_full_reserialize(sk_map_s, [base_insts[0]])
	var sk_hashes_got: Array = pk_sk["manifest"]["board"]["sketch_bundle_hashes"] as Array
	var sk_parity_ok := (
		bool(pk_sk.get("ok", false))
		and sk_hashes_got.size() >= 2
		and Schema.canonical_json(sk_hashes_got) == Schema.canonical_json(ref_sk["sketch_bundle_hashes"])
	)
	if sk_parity_ok:
		for sh2 in sk_hashes_got:
			var sh2_s := String(sh2)
			if Schema.canonical_json((pk_sk["sketch_bundles"] as Dictionary)[sh2_s]) != Schema.canonical_json((ref_sk["sketch_bundles"] as Dictionary)[sh2_s]):
				sk_parity_ok = false
	_assert(sk_parity_ok, "1B.sketch_cross_bundle UTF-8/escaped keys match oracle byte-for-byte (%d sketch bundles)" % sk_hashes_got.size(), pk_sk.get("error", ""))

	# Single instance exceeding 24576 B (both as first item and after a normal item)
	var huge_inst: Dictionary = (base_insts[0] as Dictionary).duplicate(true)
	huge_inst["payload"] = "超预算🌊\"\\\n\t".repeat(2600)
	var single_over_box := full_box.duplicate(true)
	single_over_box["board"]["inline_instances"] = [huge_inst]
	var pk_s_over := Schema.pack_box_to_bundles(single_over_box)
	var expected_huge_bytes := Schema.byte_size({"schema_version": Schema.SCHEMA_VERSION, "bundle_kind": "layout", "instances": [huge_inst]})
	_assert(
		not bool(pk_s_over.get("ok", true))
		and String(pk_s_over.get("error", "")) == "single_instance_exceeds_blob_budget"
		and int(pk_s_over.get("bytes", -1)) == expected_huge_bytes,
		"1B.single_instance_over_24kb (first item) rejected with exact byte count",
		{"res": pk_s_over, "expected_bytes": expected_huge_bytes}
	)

	var second_over_box := full_box.duplicate(true)
	second_over_box["board"]["inline_instances"] = [base_insts[0], huge_inst]
	var pk_s_over2 := Schema.pack_box_to_bundles(second_over_box)
	_assert(
		not bool(pk_s_over2.get("ok", true))
		and String(pk_s_over2.get("error", "")) == "single_instance_exceeds_blob_budget"
		and int(pk_s_over2.get("bytes", -1)) == expected_huge_bytes,
		"1B.single_instance_over_24kb (after flush) rejected with exact byte count",
		{"res": pk_s_over2, "expected_bytes": expected_huge_bytes}
	)

	# Exceeding 4 layout bundles cap (5 medium ~13KB instances -> 1 per bundle -> 5 bundles > 4 cap)
	var med_inst: Dictionary = (base_insts[0] as Dictionary).duplicate(true)
	med_inst["pad"] = "中包边界\"\\\n".repeat(1200)
	var over_4_box := full_box.duplicate(true)
	over_4_box["board"]["inline_instances"] = [med_inst, med_inst, med_inst, med_inst, med_inst]
	var pk_over4 := Schema.pack_box_to_bundles(over_4_box)
	_assert(
		not bool(pk_over4.get("ok", true)) and String(pk_over4.get("error", "")) == "layout_bundles_exceed_cap",
		"1B.over_4_layout_bundles rejected with layout_bundles_exceed_cap",
		pk_over4
	)


# ==============================================================================
# 2. Three-Tier Licensing, Author-Only Update, Remix Lineage & Gift Guards
# ==============================================================================
func _test_licensing_remix_lineage_and_gifts() -> void:
	print("-- 2. Licensing (3 tiers), remix lineage & gift attribution guards --")
	var packed := Starter.load_tidebridge_packed()
	var base_manifest := (packed["manifest"] as Dictionary).duplicate(true)
	var base_blobs := (packed["blobs"] as Dictionary).duplicate(true)

	var author_a := "hb_aaaa111111111111"
	var author_b := "hb_bbbb222222222222"
	var author_c := "hb_cccc333333333333"

	var reg := IsleUgcRegistryScript.new()
	reg.setup(null, null, null, "mem_lic", true)

	# 2.1 play_only work: play view strips edit source, copy & remix forbidden, non-author update forbidden
	var po_box := base_manifest.duplicate(true)
	po_box["box_id"] = "box_play_only"
	po_box["license"] = "play_only"
	po_box["lineage"] = {
		"original_author_fp": author_a,
		"original_author_name": "作者甲",
		"original_box_hash": "",
		"current_author_fp": author_a,
		"current_author_name": "作者甲",
		"forked_from_hash": "",
		"ancestors": [],
	}
	var r_po := reg.register_tabletop_box(po_box, author_a, "作者甲", 1, base_blobs)
	_assert(bool(r_po.get("ok", false)), "2.1 Register play_only box succeeds", r_po)

	var pv_non_author := Schema.strip_edit_source_for_play(po_box, author_b)
	_assert(
		not bool(pv_non_author.get("can_edit", true))
		and not bool(pv_non_author.get("can_copy", true))
		and not bool(pv_non_author.get("can_remix", true))
		and bool(pv_non_author.get("edit_source_stripped", false))
		and not ((pv_non_author["games"] as Array)[0] as Dictionary).has("rules"),
		"2.2 strip_edit_source_for_play marks play_only non-author can_edit/copy/remix=false & strips rule AST"
	)

	var copy_po := reg.copy_tabletop_box("box_play_only", "box_play_only_copy", author_b, 1)
	_assert(not bool(copy_po.get("ok", true)) and String(copy_po.get("reason", "")) == "license_forbids_copy", "2.3 play_only rejects copy", copy_po)

	var upd_non_auth := reg.update_tabletop_box("box_play_only", po_box, author_b, 2)
	_assert(not bool(upd_non_auth.get("ok", true)) and String(upd_non_auth.get("reason", "")) == "not_box_author", "2.4 Non-author update_tabletop_box rejected", upd_non_auth)

	# 2.5 allow_copy work: copy succeeds keeping original license & author, remix still rejected
	var ac_box := po_box.duplicate(true)
	ac_box["box_id"] = "box_allow_copy"
	ac_box["license"] = "allow_copy"
	var r_ac := reg.register_tabletop_box(ac_box, author_a, "作者甲", 1, base_blobs)
	_assert(bool(r_ac.get("ok", false)), "2.5 Register allow_copy box succeeds")
	var cp_ok := reg.copy_tabletop_box("box_allow_copy", "box_allow_copy_dup", author_b, 1)
	_assert(bool(cp_ok.get("ok", false)) and String(cp_ok.get("license", "")) == "allow_copy" and not bool(cp_ok.get("can_edit", true)), "2.6 allow_copy copy preserves license & does not grant edit rights to copier", cp_ok)
	var rm_ac_attempt := Schema.build_remix_manifest(ac_box, {"box_id": "box_illegal_remix"}, author_b, "二创乙")
	_assert(not bool(rm_ac_attempt.get("ok", true)) and String(rm_ac_attempt.get("error", "")) == "parent_license_forbids_remix", "2.7 allow_copy parent rejects remix", rm_ac_attempt)

	# 2.8 allow_remix work: remix enforces allow_remix inheritance & immutable attribution across 2 generations
	var ar_box := po_box.duplicate(true)
	ar_box["box_id"] = "box_allow_remix"
	ar_box["license"] = "allow_remix"
	var r_ar := reg.register_tabletop_box(ar_box, author_a, "作者甲", 1, base_blobs)
	_assert(bool(r_ar.get("ok", false)), "2.8 Register allow_remix parent box succeeds")

	var rm1_build := Schema.build_remix_manifest(ar_box, {"box_id": "box_remix_gen1", "title": "潮桥湾·星夜版"}, author_b, "二创乙")
	_assert(bool(rm1_build.get("ok", false)), "2.9 build_remix_manifest builds compliant gen-1 remix", rm1_build)
	var rm1_manifest := rm1_build["manifest"] as Dictionary

	# Tamper checks: downgrading license, altering original author, altering ancestors
	var rm_bad_lic := rm1_manifest.duplicate(true)
	rm_bad_lic["license"] = "play_only"
	var chk_bad_lic := Schema.validate_remix_lineage(ar_box, rm_bad_lic, author_b, "二创乙")
	_assert(not bool(chk_bad_lic.get("ok", true)) and String(chk_bad_lic.get("error", "")) == "remix_must_inherit_allow_remix", "2.10 Remix cannot downgrade license from allow_remix", chk_bad_lic)

	var rm_bad_orig := rm1_manifest.duplicate(true)
	(rm_bad_orig["lineage"] as Dictionary)["original_author_fp"] = author_b
	var chk_bad_orig := Schema.validate_remix_lineage(ar_box, rm_bad_orig, author_b, "二创乙")
	_assert(not bool(chk_bad_orig.get("ok", true)) and String(chk_bad_orig.get("error", "")) == "lineage_original_author_fp_tampered", "2.11 Remix cannot erase original_author_fp", chk_bad_orig)

	var rm_bad_anc := rm1_manifest.duplicate(true)
	(rm_bad_anc["lineage"] as Dictionary)["ancestors"] = []
	var chk_bad_anc := Schema.validate_remix_lineage(ar_box, rm_bad_anc, author_b, "二创乙")
	_assert(not bool(chk_bad_anc.get("ok", true)) and String(chk_bad_anc.get("error", "")) == "lineage_ancestors_tampered", "2.12 Remix cannot truncate ancestors chain", chk_bad_anc)

	var rm1_reg := reg.remix_tabletop_box("box_allow_remix", rm1_manifest, author_b, "二创乙", 2)
	_assert(bool(rm1_reg.get("ok", false)) and int(rm1_reg.get("ancestor_depth", 0)) == 1, "2.13 Gen-1 remix registers with ancestor_depth=1", rm1_reg)

	# Gen-2 remix preserves original author A and chains both A and B in ancestors!
	var rm2_build := Schema.build_remix_manifest(rm1_manifest, {"box_id": "box_remix_gen2", "title": "潮桥湾·星夜极速版"}, author_c, "二创丙")
	var rm2_reg := reg.remix_tabletop_box("box_remix_gen1", rm2_build["manifest"] as Dictionary, author_c, "二创丙", 3)
	var rm2_meta := reg.get_tabletop_box_meta("box_remix_gen2")
	var rm2_lin := rm2_meta.get("lineage", {}) as Dictionary
	_assert(
		bool(rm2_reg.get("ok", false))
		and int(rm2_reg.get("ancestor_depth", 0)) == 2
		and String(rm2_lin.get("original_author_fp", "")) == author_a
		and String(rm2_lin.get("current_author_fp", "")) == author_c
		and (rm2_lin.get("ancestors", []) as Array).size() == 2,
		"2.14 Gen-2 remix preserves original author A and full 2-hop ancestors chain",
		rm2_lin
	)

	# 2.15 Gifted box preserves original author/license/version, NEVER makes giver author, NEVER grants edit!
	var receiver_reg := IsleUgcRegistryScript.new()
	receiver_reg.setup(null, null, null, "mem_recv", true)
	var po_set := reg.get_tabletop_box_bundle_set("box_play_only")
	var gift_r := receiver_reg.receive_gifted_tabletop_box(
		po_set["manifest"] as Dictionary,
		po_set["blobs"] as Dictionary,
		author_b, # giver is B (a third party, NOT original author A!)
		"热心赠礼人乙",
		"",
		4
	)
	var g_meta := receiver_reg.get_tabletop_box_meta(String(gift_r.get("box_id", "")))
	var g_lin := g_meta.get("lineage", {}) as Dictionary
	_assert(
		bool(gift_r.get("ok", false))
		and not bool(g_meta.get("can_edit", true))
		and String(g_meta.get("license", "")) == "play_only"
		and String(g_lin.get("original_author_fp", "")) == author_a
		and String(g_lin.get("current_author_fp", "")) == author_a
		and String(g_meta.get("gifted_by_fp", "")) == author_b,
		"2.15 Gifted box preserves original author A & license, never sets giver B as author, never grants can_edit",
		g_meta
	)
	var upd_gift := receiver_reg.update_tabletop_box(String(gift_r["box_id"]), po_set["manifest"] as Dictionary, author_c, 5)
	_assert(not bool(upd_gift.get("ok", true)) and String(upd_gift.get("reason", "")) == "not_box_author", "2.16 Recipient cannot update gifted box", upd_gift)


# ==============================================================================
# 3. Cross-Engine Golden Replay Fixtures (7 Cases)
# ==============================================================================
func _test_blob_lifetime() -> void:
	var pack := Starter.load_tidebridge_packed()
	var draft := (pack.manifest as Dictionary).duplicate(true)
	draft.erase("lineage")
	draft.box_id = "box_ram"
	draft.license = "play_only"
	var author := "hb_aaaa111111111111"
	var reg := IsleUgcRegistryScript.new()
	reg.setup(null, null, null, "mem_lic", true)
	var registered := reg.register_tabletop_box(draft, author, "作者", 1, pack.blobs)
	_assert(registered.ok, "2B Register in-memory box")
	var exported := reg.get_tabletop_box_bundle_set("box_ram")
	var sizes := []
	var peak := 0
	for i in 101:
		if i > 0:
			var result := reg.update_tabletop_box("box_ram", draft, author, i)
			if not result.ok:
				_assert(false, "2B Unexpected update rejection", result)
				return
		peak = maxi(peak, reg._mem_blobs.size())
		if i in [0, 1, 10, 50, 100]:
			sizes.append([i, reg._mem_blobs.size(), JSON.stringify(reg._mem_blobs).to_utf8_buffer().size()])
	print("  [PERF] tabletop updates, blobs, JSON bytes ", sizes)
	_assert(peak == reg.collect_all_referenced_blob_hashes().size(), "2B 100 updates retain only live blobs", sizes)
	_assert(Schema.assemble_box_from_bundles(exported.manifest, exported.blobs).ok, "2B Export retains independent old version")
	var session := IsleSession.new(null, IsleEventBus.new())
	session.volatile_mode = true
	var miles := IsleNookMiles.new()
	miles.setup(IsleContentDB.new())
	var k := IsleKernelScript.new()
	session.register_module("ugc_registry", k._wrap_module(reg))
	session.register_module("nook_miles", k._wrap_module(miles))
	reg.bind_blob_lifetime(session, miles)
	var current := reg.get_tabletop_box_bundle_set("box_ram")
	var pending_hash := String(current.manifest_hash)
	miles.upsert_pending_tabletop_gift("drop_a", {"box_ref": current.meta})
	var update := func() -> Dictionary:
		return reg.update_tabletop_box("box_ram", draft, author, 102)
	var changed := session.commit_op("player", "update", update)
	_assert(changed.ok and reg._mem_blobs.has(pending_hash), "2B Pending gift pins retired manifest", changed)
	if not changed.ok:
		k.free()
		return
	var snapshot := reg.to_dict()
	var failed := session.commit_op("player", "reject_outer", func() -> Dictionary:
		miles.remove_pending_tabletop_gift("drop_a")
		var nested := session.commit_op("player", "inner_update", update)
		_assert(nested.ok and reg._mem_blobs.has(changed.manifest_hash), "2B Rollback version retained until root commit")
		return {"ok": false, "reason": "injected_failure"}
	)
	_assert(failed.status == "rolled_back" and reg.to_dict() == snapshot and reg._mem_blobs.size() == peak + 1
		and reg._mem_blobs.has(pending_hash) and not miles.get_pending_tabletop_gift("drop_a").is_empty()
		and reg.get_tabletop_box_bundle_set("box_ram").ok, "2B Rollback restores current and pending versions only")
	var done := session.commit_op("player", "finish_gift", func() -> Dictionary:
		miles.remove_pending_tabletop_gift("drop_a")
		return {"ok": true}
	)
	_assert(done.ok and not reg._mem_blobs.has(pending_hash) and reg._mem_blobs.size() == peak, "2B Gift completion releases last reference")
	k.free()


func _test_parity_fixtures() -> void:
	print("-- 3. Golden parity fixtures (valley/tools/tabletop_parity_fixtures.json) --")
	var proj_abs := ProjectSettings.globalize_path("res://").trim_suffix("/")
	var fix_path := proj_abs.get_base_dir().path_join("tools/tabletop_parity_fixtures.json")
	_assert(FileAccess.file_exists(fix_path), "3.0 Fixture file exists", fix_path)
	if not FileAccess.file_exists(fix_path):
		return
	var raw := FileAccess.get_file_as_string(fix_path)
	var parsed: Variant = JSON.parse_string(raw)
	_assert(parsed is Dictionary, "3.1 Fixture JSON parses cleanly")
	var doc := parsed as Dictionary
	var boxes := doc["boxes"] as Dictionary
	var cases := doc["cases"] as Array
	_assert(cases.size() >= 7, "3.2 Fixture suite has >= 7 replay cases", cases.size())

	for ci in range(cases.size()):
		var c := cases[ci] as Dictionary
		var cid := String(c["id"])
		var box := (boxes[String(c["box_ref"])] as Dictionary).duplicate(true)
		var orig_box_hash := Schema.compute_manifest_hash(box)

		var eng := EngineScript.new()
		var st_r := eng.start_session(
			box,
			String(c["game_id"]),
			String(c["play_mode"]),
			c["seats"] as Array,
			int(c.get("rng_seed", 0))
		)
		_assert(bool(st_r.get("ok", false)), "3.%d [%s] start_session succeeds" % [ci + 3, cid], st_r)
		if c.get("spectators") is Array:
			for spv in (c["spectators"] as Array):
				var spd := spv as Dictionary
				eng.add_spectator(String(spd["viewer_id"]), String(spd.get("display_name", "")))

		var steps := c["steps"] as Array
		var case_ok := true
		for si in range(steps.size()):
			var step := steps[si] as Dictionary
			var kind := String(step["kind"])
			var step_tag := "%s#%d(%s)" % [cid, si, kind]
			match kind:
				"inject_rng":
					eng.inject_rng_floats(step["floats"] as Array)
				"bump_control_gen":
					var br := eng.bump_seat_control_gen(String(step["seat_id"]))
					var exp_g := int((step.get("expect", {}) as Dictionary).get("control_gen", 1))
					if not bool(br.get("ok", false)) or int(br.get("control_gen", -1)) != exp_g:
						case_ok = false
						_assert(false, step_tag + " bump_control_gen mismatch", br)
				"recycle_cards":
					_test_recycle_cards(eng, int(step["count"]), String(step["target_id"]), step["final_hand"])
				"check_views":
					if not _verify_fixture_view_step(eng, step, step_tag):
						case_ok = false
				"action", "world_event":
					var hash_before := eng.get_canonical_state_hash()
					var res: Dictionary = eng.apply_action(step["action"] as Dictionary) if kind == "action" else eng.apply_world_event(String(step["event_type"]), step.get("payload", {}) as Dictionary)
					var exp := step.get("expect", {}) as Dictionary
					if bool(res.get("ok", false)) != bool(exp.get("ok", true)):
						case_ok = false
						_assert(false, step_tag + " ok mismatch", {"res": res, "exp": exp})
						continue
					if exp.has("error") and String(res.get("error", "")) != String(exp["error"]):
						case_ok = false
						_assert(false, step_tag + " error code mismatch", {"res": res, "exp": exp})
					if exp.has("state_rev") and int(res.get("state_rev", -1)) != int(exp["state_rev"]):
						case_ok = false
						_assert(false, step_tag + " state_rev mismatch", {"res": res, "exp": exp})
					if exp.has("replayed") and bool(res.get("replayed", false)) != bool(exp["replayed"]):
						case_ok = false
						_assert(false, step_tag + " replayed mismatch", {"res": res, "exp": exp})
					if bool(exp.get("assert_state_unchanged", false)):
						var hash_after := eng.get_canonical_state_hash()
						if hash_before != hash_after:
							case_ok = false
							_assert(false, step_tag + " state mutated on rollback/replay!", [hash_before, hash_after])
					var v0 := eng.build_view_for("seat_0")
					if exp.has("roll_face_id") and String((v0["last_roll"] as Dictionary).get("face_id", "")) != String(exp["roll_face_id"]):
						case_ok = false
						_assert(false, step_tag + " roll_face_id mismatch", v0["last_roll"])
					if exp.has("turn_seat") and String(v0.get("turn_seat", "")) != String(exp["turn_seat"]):
						case_ok = false
						_assert(false, step_tag + " turn_seat mismatch", v0.get("turn_seat"))
					if exp.has("ended") and bool(v0.get("ended", false)) != bool(exp["ended"]):
						case_ok = false
						_assert(false, step_tag + " ended mismatch", v0.get("ended"))
					if exp.has("winner") and String(v0.get("winner", "")) != String(exp["winner"]):
						case_ok = false
						_assert(false, step_tag + " winner mismatch", v0.get("winner"))
					if exp.has("scores"):
						var exp_sc := exp["scores"] as Dictionary
						var act_sc := v0["scores"] as Dictionary
						for sk in exp_sc.keys():
							if int(act_sc.get(sk, -999)) != int(exp_sc[sk]):
								case_ok = false
								_assert(false, step_tag + " score mismatch for " + String(sk), {"act": act_sc, "exp": exp_sc})
					if exp.has("vars"):
						var exp_v := exp["vars"] as Dictionary
						var act_v := v0["vars"] as Dictionary
						for vk in exp_v.keys():
							var av_v: Variant = act_v.get(vk, null)
							var ev_v: Variant = exp_v[vk]
							var eq_v := false
							if (av_v is int or av_v is float) and (ev_v is int or ev_v is float):
								eq_v = absf(float(av_v) - float(ev_v)) < 0.000001
							else:
								eq_v = (str(av_v) == str(ev_v))
							if not eq_v:
								case_ok = false
								_assert(false, step_tag + " var mismatch for " + String(vk), {"act": act_v, "exp": exp_v})
					if exp.has("piece_stop"):
						var ps := exp["piece_stop"] as Dictionary
						var found_st := ""
						for pv in (v0["pieces"] as Array):
							if String((pv as Dictionary)["uid"]) == String(ps["piece_uid"]):
								found_st = String((pv as Dictionary)["stop_id"])
						if found_st != String(ps["stop_id"]):
							case_ok = false
							_assert(false, step_tag + " piece_stop mismatch", {"found": found_st, "exp": ps})
					if exp.has("stop_has_tag"):
						var sht := exp["stop_has_tag"] as Dictionary
						if not _view_stop_has_tag(v0, String(sht["stop_id"]), String(sht["tag"])):
							case_ok = false
							_assert(false, step_tag + " stop missing expected tag", sht)
					if exp.has("stop_missing_tag"):
						var smt := exp["stop_missing_tag"] as Dictionary
						if _view_stop_has_tag(v0, String(smt["stop_id"]), String(smt["tag"])):
							case_ok = false
							_assert(false, step_tag + " stop still has tag expected removed", smt)
					if exp.has("dice_prob"):
						if not _verify_dice_prob(v0, exp["dice_prob"] as Dictionary, step_tag):
							case_ok = false

		var post_box_hash := Schema.compute_manifest_hash(box)
		_assert(case_ok and orig_box_hash == post_box_hash, "3.%d [%s] all steps pass & original box untouched" % [ci + 3, cid])


func _test_recycle_cards(eng: EngineScript, count: int, target_id: String, final_hand: Array) -> void:
	var baseline := 0
	for i in range(1, count + 1):
		var uid := String(eng.build_view_for("seat_0").my_hand[0].card_uid)
		var play := eng.apply_action({"op": "play_card", "seat_id": "seat_0", "card_uid": uid, "target_id": target_id})
		var draw := eng.apply_action({"op": "draw_card", "seat_id": "seat_0"})
		if not play.ok or not draw.ok:
			_assert(false, "Recycling card at play %d" % i, [play, draw])
			return
		if i != 32 and i != count:
			continue
		var state := eng.get_state_snapshot()
		var view := eng.build_view_for("spectator")
		var size := JSON.stringify(view).to_utf8_buffer().size()
		print("LONG_GAME plays=%d cards_on_table=%d bytes=%d" % [i, view.table_cards.size(), size])
		var ids: Array = state.hands.seat_0 + state.hands.seat_1 + state.decks.d_cycle + state.discard
		for card in state.table_cards:
			ids.append(card.card_uid)
		ids.sort()
		_assert(ids == ["c_1", "c_2", "c_3", "c_4", "c_5", "c_6"], "Each physical card occupies exactly one zone")
		_assert(view.table_cards.size() == 1 and view.table_cards[0].card_uid == target_id, "The revealed target remains on the table")
		_assert(view.public_log.size() == EngineScript.MAX_PUBLIC_LOG and view.public_log[-2].text.contains("循环卡"), "Recent plays remain in the bounded log")
		if i == 32:
			baseline = size
		else:
			_assert(size <= baseline + 256, "Spectator view stays bounded after repeated shuffles", [baseline, size])
			_assert(state.hands.seat_0 == final_hand, "Final hand matches the seeded replay")


func _view_stop_has_tag(view: Dictionary, stop_id: String, tag: String) -> bool:
	for sv in (view["board_stops"] as Array):
		var sd := sv as Dictionary
		if String(sd["id"]) == stop_id:
			return (sd["terrain_tags"] as Array).has(tag)
	return false


func _verify_dice_prob(view: Dictionary, dp: Dictionary, tag: String) -> bool:
	var die_id := String(dp["die_id"])
	var face_id := String(dp["face_id"])
	var dice_d := view["dice"] as Dictionary
	if not dice_d.has(die_id):
		_assert(false, tag + " missing die in view", die_id)
		return false
	var eff := dice_d[die_id] as Dictionary
	if absf(float(eff.get("total_weight", -1.0)) - float(dp["total_weight"])) > 0.0001:
		_assert(false, tag + " total_weight mismatch", eff)
		return false
	for fv in (eff["faces"] as Array):
		var fd := fv as Dictionary
		if String(fd["id"]) == face_id:
			if absf(float(fd["probability"]) - float(dp["probability"])) > 0.0001:
				_assert(false, tag + " probability mismatch", fd)
				return false
			return true
	_assert(false, tag + " face not found in die view", face_id)
	return false


func _verify_fixture_view_step(eng: EngineScript, step: Dictionary, tag: String) -> bool:
	var ok_all := true
	var v0 := eng.build_view_for("seat_0")
	var v1 := eng.build_view_for("seat_1")
	if step.has("expect_dice_prob"):
		if not _verify_dice_prob(v0, step["expect_dice_prob"] as Dictionary, tag):
			ok_all = false
	if step.has("expect_hand_counts"):
		var ehc := step["expect_hand_counts"] as Dictionary
		if (v0["my_hand"] as Array).size() != int(ehc["seat_0"]) or (v1["my_hand"] as Array).size() != int(ehc["seat_1"]):
			ok_all = false
			_assert(false, tag + " hand_count mismatch", [(v0["my_hand"] as Array).size(), (v1["my_hand"] as Array).size(), ehc])
	if step.has("expect_deck_counts"):
		var edc := step["expect_deck_counts"] as Dictionary
		for dk in edc.keys():
			var val: Variant = (v0["decks"] as Dictionary).get(dk, -1)
			if typeof(val) != TYPE_INT or int(val) != int(edc[dk]):
				ok_all = false
				_assert(false, tag + " deck count-only check failed", v0["decks"])
	if bool(step.get("assert_isolation", false)):
		var h0_uids: Array[String] = []
		for c0 in (v0["my_hand"] as Array):
			h0_uids.append(String((c0 as Dictionary)["card_uid"]))
		var h1_uids: Array[String] = []
		for c1 in (v1["my_hand"] as Array):
			h1_uids.append(String((c1 as Dictionary)["card_uid"]))
		var v0_json := JSON.stringify(v0)
		var v1_json := JSON.stringify(v1)
		for u1 in h1_uids:
			if v0_json.find("\"%s\"" % u1) != -1:
				ok_all = false
				_assert(false, tag + " seat_0 view leaked seat_1 card_uid " + u1)
		for u0 in h0_uids:
			if v1_json.find("\"%s\"" % u0) != -1:
				ok_all = false
				_assert(false, tag + " seat_1 view leaked seat_0 card_uid " + u0)
		var spec_id := String(step.get("spectator_id", ""))
		if not spec_id.is_empty():
			var vs := eng.build_view_for(spec_id)
			var vs_json := JSON.stringify(vs)
			if String(vs.get("my_seat_id", "x")) != "" or not (vs["my_hand"] as Array).is_empty() or not (vs["private_notices"] as Array).is_empty() or not (vs["legal_actions"] as Array).is_empty():
				ok_all = false
				_assert(false, tag + " spectator view leaked private fields", vs)
			for u_any in h0_uids + h1_uids:
				if vs_json.find("\"%s\"" % u_any) != -1:
					ok_all = false
					_assert(false, tag + " spectator view leaked hidden hand card_uid " + u_any)
	return ok_all


# ==============================================================================
# 4. Built-in 《潮桥湾》 2 Games x 2 Modes (4 Combos) + simulate_match
# ==============================================================================
func _test_tidebridge_four_combos_and_sim() -> void:
	print("-- 4. Tidebridge 2 games x 2 modes + headless simulate_match --")
	var packed := Starter.load_tidebridge_packed()
	var asm := Schema.assemble_box_from_bundles(packed["manifest"] as Dictionary, packed["blobs"] as Dictionary)
	var full_box := asm["box"] as Dictionary
	var hash_before := Schema.compute_manifest_hash(full_box)

	var combos := [
		[Starter.GAME_TIDE_BEACON_RACE, "rules"],
		[Starter.GAME_TIDE_BEACON_RACE, "free"],
		[Starter.GAME_HARBOR_SECRET_CARDS, "rules"],
		[Starter.GAME_HARBOR_SECRET_CARDS, "free"],
	]
	for idx in range(combos.size()):
		var gid := String((combos[idx] as Array)[0])
		var mode := String((combos[idx] as Array)[1])
		var sim := EngineScript.simulate_match(full_box, gid, mode, 2, 24, 100 + idx * 17)
		_assert(
			bool(sim.get("ok", false))
			and not bool(sim.get("deadlocked", true))
			and int(sim.get("actions_executed", 0)) > 0
			and int(sim.get("max_steps_in_action", 999)) <= Schema.MAX_STEPS_PER_ACTION,
			"4.%d simulate_match(%s, %s) runs cleanly without deadlock" % [idx + 1, gid, mode],
			sim
		)

	var hash_after := Schema.compute_manifest_hash(full_box)
	_assert(hash_before == hash_after, "4.5 simulate_match leaves original Tidebridge box 100% untouched")


# ==============================================================================
# 5. IsleTabletopWorldBridge Independent Lifecycle
# ==============================================================================
func _test_world_bridge_lifecycle() -> void:
	print("-- 5. IsleTabletopWorldBridge independent lifecycle --")
	var packed := Starter.load_tidebridge_packed()
	var id_local := IsleHarborIdentityScript.new()
	var blocked_fp := "hb_dead000000000099"
	var host_fp := "hb_aaaa000000000001"
	var friend_fp := "hb_bbbb000000000002"
	id_local.set_blocked(blocked_fp, true)

	var bridge := BridgeScript.new()
	bridge.setup(null, id_local, host_fp, "小满")

	# 5.1 Open directly from harbor_cafe_pocket with ZERO furniture node and UI closed!
	var open_r := bridge.open_table({
		"manifest": packed["manifest"],
		"game_id": Starter.GAME_TIDE_BEACON_RACE,
		"play_mode": "rules",
		"venue": "harbor_cafe_pocket",
		"host_id": host_fp,
		"host_name": "小满",
		"rng_seed": 777,
	})
	var tid := String(open_r.get("table_id", ""))
	_assert(bool(open_r.get("ok", false)) and String(open_r.get("venue", "")) == "harbor_cafe_pocket" and not bridge.is_ui_open(), "5.1 Cafe pocket direct open succeeds with zero furniture & closed UI", open_r)

	# 5.2 Blocklist filtering on send_invite, receive_invite, join_seat, push_world_event
	var inv_blk := bridge.send_invite(tid, host_fp, blocked_fp, "拉黑者")
	_assert(not bool(inv_blk.get("ok", true)) and String(inv_blk.get("error", "")) == "blocked_peer", "5.2 Outgoing invite to blocked peer rejected", inv_blk)
	var rx_blk := bridge.receive_invite({"table_id": "tbl_ext", "from_id": blocked_fp, "to_id": host_fp})
	_assert(not bool(rx_blk.get("ok", true)) and String(rx_blk.get("error", "")) == "blocked_sender", "5.3 Incoming invite from blocked sender dropped", rx_blk)
	var join_blk := bridge.join_seat(tid, blocked_fp, "拉黑者")
	_assert(not bool(join_blk.get("ok", true)) and String(join_blk.get("error", "")) == "blocked_peer", "5.4 Blocked peer cannot join seat", join_blk)

	# 5.5 Invite friend -> accept -> start match
	var inv_ok := bridge.send_invite(tid, host_fp, friend_fp, "阿麦")
	var acc_ok := bridge.respond_invite(String(inv_ok.get("invite_id", "")), friend_fp, true, "seat", "阿麦", true)
	var st_ok := bridge.start_match(tid, host_fp, 777)
	_assert(bool(inv_ok.get("ok", false)) and bool(acc_ok.get("ok", false)) and bool(st_ok.get("ok", false)), "5.5 Friend invite -> accept -> start_match succeeds")

	_assert(bridge._invites.is_empty() and bridge.respond_invite(inv_ok.invite_id, friend_fp, true).error == "invite_not_pending", "Accepted invites release their payload and reject replays")
	var outstanding := bridge.send_invite(tid, host_fp, "visitor")
	var last_id := ""
	for i in range(512):
		last_id = bridge.send_invite(tid, host_fp, friend_fp).invite_id
		if not bridge.respond_invite(last_id, friend_fp, false).ok:
			_assert(false, "Decline invite %d" % i)
			break
	_assert(bridge._invites.keys() == [outstanding.invite_id] and bridge._finished_invite_ids.size() == BridgeScript.MAX_FINISHED_INVITE_IDS, "512 declines preserve only pending invites and bounded recent ids")
	_assert(bridge.receive_invite({"invite_id": last_id, "from_id": host_fp}).error == "invite_not_pending", "Recent replay cannot reopen a finished invite")
	_assert(bridge.respond_invite(outstanding.invite_id, "visitor", true).error == "match_already_started" and bridge.list_pending_invites("visitor").size() == 1, "A failed join leaves the invite pending")
	var remote := bridge.receive_invite({"table_id": "elsewhere", "from_id": friend_fp, "to_id": host_fp})

	# 5.6 Close modal UI & collapse desktop pet -> match stays alive and playable!
	bridge.set_ui_open(true)
	bridge.set_ui_open(false)
	bridge.set_desktop_pet_collapsed(true)
	_assert(bridge.has_active_table() and String(bridge.get_table_summary(tid).get("status", "")) == "playing", "5.6 Closing UI and collapsing desktop pet NEVER terminates tabletop match")

	# 5.7 World events: whitelist, earshot, blocklist, and live dispatch
	var we_bad := bridge.push_world_event("global_chat_keyword", {"text": "灯塔"})
	_assert(not bool(we_bad.get("ok", true)) and String(we_bad.get("error", "")) == "world_event_not_allowed", "5.7 Global chat keyword rejected by push_world_event", we_bad)
	var we_far := bridge.push_world_event("world_tide_changed", {"tide": "high", "distance_m": 25.0})
	_assert(not bool(we_far.get("ok", true)) and String(we_far.get("error", "")) == "out_of_earshot", "5.8 Out-of-earshot world event rejected", we_far)
	var we_blk := bridge.push_world_event("world_actor_emote", {"emote": "wave", "actor_fp": blocked_fp, "distance_m": 2.0})
	_assert(not bool(we_blk.get("ok", true)) and String(we_blk.get("error", "")) == "blocked_world_actor", "5.9 Blocked actor world event rejected", we_blk)
	var we_ok := bridge.push_world_event("world_tide_changed", {"tide": "high", "venue": "harbor_cafe_pocket", "distance_m": 4.0})
	var v_after_we := bridge.get_view(tid, host_fp)
	_assert(bool(we_ok.get("ok", false)) and int(we_ok.get("delivered_count", 0)) == 1 and String((v_after_we["vars"] as Dictionary).get("tide_state", "")) == "high", "5.10 Valid in-zone world tide event dispatches to active match", we_ok)

	# 5.11 Human takeover bumps control_gen -> stale Agent action rejected with preempted_by_player!
	var take_r := bridge.player_takeover_seat(tid, "seat_0")
	_assert(bool(take_r.get("ok", false)) and int(take_r.get("control_gen", 0)) == 1, "5.11 player_takeover_seat increments control_gen to 1", take_r)
	var cur_rev := int(v_after_we["state_rev"])
	var stale_agent := bridge.submit_action(tid, {"op": "end_turn", "seat_id": "seat_0", "req_id": "br_a1", "expected_rev": cur_rev, "control_gen": 0})
	_assert(not bool(stale_agent.get("ok", true)) and String(stale_agent.get("error", "")) == "preempted_by_player", "5.12 Stale Agent action fails with preempted_by_player", stale_agent)
	var human_act := bridge.submit_action(tid, {"op": "end_turn", "seat_id": "seat_0", "req_id": "br_h1", "expected_rev": cur_rev, "control_gen": 1})
	_assert(bool(human_act.get("ok", false)), "5.13 Human action with updated control_gen=1 succeeds", human_act)

	# 5.14 Host leaving cleanly winds down table
	var close_signals: Array[String] = []
	bridge.table_closed.connect(func(_id: String, rsn: String) -> void: close_signals.append(rsn))
	var leave_r := bridge.leave_table(tid, host_fp)
	_assert(bridge._invites.keys() == [remote.invite_id] and bridge.respond_invite(remote.invite_id, host_fp, true).error == "unknown_table" and bridge._invites.is_empty(), "Closing a table retires its own invites and a missing table expires on acceptance")
	_assert(bool(leave_r.get("ok", false)) and bool(leave_r.get("table_closed", false)) and not bridge.has_active_table() and close_signals == ["host_left"], "5.14 Host leaving gracefully closes active table", [leave_r, close_signals])


# ==============================================================================
# 6. Full Save Lifecycle Closure: Gift -> Reboot -> Sweep -> Recovery -> Export/Import
# ==============================================================================
func _test_save_gift_sweep_recovery_export_import() -> void:
	print("-- 6. Save lifecycle: v8/38 invariant, cross-slot gift, sweep, backup recovery & .mvsave.json --")
	# 6.0 Verify IsleSave v8 invariant and empty tabletop_boxes zero-diff
	_assert(IsleSaveScript.CURRENT_VERSION == 9, "6.0 IsleSave.CURRENT_VERSION == 9", IsleSaveScript.CURRENT_VERSION)
	var empty_reg := IsleUgcRegistryScript.new()
	_assert(not empty_reg.to_dict().has("tabletop_boxes"), "6.1 Empty IsleUgcRegistry.to_dict() omits tabletop_boxes for zero old-save diff")

	var root_main := _make_tmp_dir("save_main")
	var root_imp := _make_tmp_dir("save_imp")

	# 6.2 Boot Slot A (giver), ensure starter 《潮桥湾》 box, verify 38 persistent modules!
	var k_a := IsleKernelScript.new()
	root.add_child(k_a)
	var boot_a: Dictionary = k_a.boot(null, PackedStringArray(["--isle-slot=slot_1", "--isle-seed=20260601", "--no-resident-gateway"]), root_main)
	_assert(bool(boot_a.get("ok", false)) and k_a.session._module_order.size() == 34, "6.2 Kernel Slot A boots with exact 34 persistent modules (v9 residents+homes)", k_a.session._module_order.size())
	k_a.set_process(false)
	k_a.player_controller.set_process(false)
	var ens_a: Dictionary = k_a.session.commit_op("player", "install_tidebridge", func() -> Dictionary:
		return k_a.ugc_registry.ensure_starter_tidebridge_box(1)
	)
	_assert(bool(ens_a.get("ok", false)), "6.3 Slot A installs starter Tidebridge box & bundles atomically", ens_a)
	var gift_pkg := k_a.ugc_registry.get_tabletop_box_bundle_set(Starter.TIDEBRIDGE_BOX_ID)
	_assert(bool(gift_pkg.get("ok", false)) and (gift_pkg["blobs"] as Dictionary).size() >= 3, "6.4 Slot A exports full Tidebridge bundle set for gifting", gift_pkg.get("reason", ""))
	k_a.shutdown_kernel()
	root.remove_child(k_a)
	k_a.free()
	await process_frame

	# 6.5 Boot Slot B (receiver), receive gifted 《潮桥湾》, save gen=1 and gen=2 (creates .bak!), drop orphan blob
	var k_b := IsleKernelScript.new()
	root.add_child(k_b)
	var boot_b: Dictionary = k_b.boot(null, PackedStringArray(["--isle-slot=slot_2", "--isle-seed=20260602", "--no-resident-gateway"]), root_main)
	_assert(bool(boot_b.get("ok", false)), "6.5 Kernel Slot B boots cleanly")
	k_b.set_process(false)
	k_b.player_controller.set_process(false)
	var recv_r: Dictionary = k_b.session.commit_op("player", "receive_gifted_tidebridge", func() -> Dictionary:
		return k_b.ugc_registry.receive_gifted_tabletop_box(
			gift_pkg["manifest"] as Dictionary,
			gift_pkg["blobs"] as Dictionary,
			"hb_aaaa000000000001",
			"赠礼好友小满",
			"",
			2
		)
	)
	var gifted_box_id := String(recv_r.get("box_id", ""))
	_assert(bool(recv_r.get("ok", false)) and not bool(recv_r.get("can_edit", true)), "6.6 Slot B receives gifted Tidebridge box (can_edit=false)", recv_r)

	# Second commit -> rotates primary into .bak so Slot B has BOTH primary AND .bak!
	var save2_r: Dictionary = k_b.manual_save_now()
	_assert(bool(save2_r.get("ok", false)) and FileAccess.file_exists(k_b.save_store.backup_path("slot_2")), "6.7 Slot B creates valid .bak checkpoint", save2_r)

	# Plant a genuine orphan blob in slot_2/ugc/ so sweep must delete ONLY the orphan and keep ALL tabletop blobs!
	var orphan_payload := {"orphan": true, "note": "should_be_swept"}
	var orphan_hash := IsleSaveScript.canonical_checksum(orphan_payload)
	var orph_wr := k_b.save_store.write_blob_atomic("slot_2", orphan_hash, orphan_payload)
	_assert(bool(orph_wr.get("ok", false)), "6.8 Orphan blob planted in slot_2/ugc/")
	k_b.shutdown_kernel()
	root.remove_child(k_b)
	k_b.free()
	await process_frame

	# 6.9 Reboot Slot B & run orphan sweep!
	var k_b2 := IsleKernelScript.new()
	root.add_child(k_b2)
	var boot_b2: Dictionary = k_b2.boot(null, PackedStringArray(["--isle-slot=slot_2", "--isle-seed=20260602", "--no-resident-gateway"]), root_main)
	_assert(bool(boot_b2.get("ok", false)), "6.9 Slot B reboots cleanly from disk")
	k_b2.set_process(false)
	k_b2.player_controller.set_process(false)
	k_b2.ugc_registry.sync_all_to_runtime(true)
	var orphan_gone := not FileAccess.file_exists(k_b2.save_store.ugc_blob_path("slot_2", orphan_hash))
	var b2_set := k_b2.ugc_registry.get_tabletop_box_bundle_set(gifted_box_id)
	_assert(
		orphan_gone
		and bool(b2_set.get("ok", false))
		and (b2_set["sketches"] as Dictionary).size() == 17
		and (b2_set["instances"] as Array).size() == 198,
		"6.10 Orphan sweep deletes dummy blob while preserving 100% of gifted Tidebridge manifest + 17 sketches + 198 instances",
		[orphan_gone, b2_set.get("reason", "")]
	)
	var pri_b_path := k_b2.save_store.primary_path("slot_2")
	k_b2.shutdown_kernel()
	root.remove_child(k_b2)
	k_b2.free()
	await process_frame

	# 6.11 Corrupt Slot B primary -> recover_slot_from_backup into Slot C -> verify all tabletop blobs copied!
	var cf := FileAccess.open(pri_b_path, FileAccess.WRITE)
	cf.store_string("{corrupted_primary_for_tabletop_recovery")
	cf.close()
	var store_main := IsleSaveScript.new(root_main, root_main + "/_rec")
	var rec_r := store_main.recover_slot_from_backup("slot_2", "slot_3")
	_assert(bool(rec_r.get("ok", false)) and (rec_r.get("missing_ugc_hashes", []) as Array).is_empty(), "6.11 Backup recovery promotes Slot B -> Slot C with zero missing tabletop blobs", rec_r)

	# 6.12 Export Slot C to .mvsave.json -> Import into separate store (Slot D) -> Boot & Play BOTH games!
	var bundle_path := root_main + "/slot3_tabletop.mvsave.json"
	var exp_r := store_main.export_slot_bundle("slot_3", bundle_path)
	_assert(
		bool(exp_r.get("ok", false))
		and int(exp_r.get("ugc_count", 0)) >= 3
		and (exp_r.get("missing_ugc_hashes", []) as Array).is_empty(),
		"6.12 .mvsave.json export packages all Tidebridge manifest + sketch/layout blobs with 0 missing",
		exp_r
	)
	var store_imp := IsleSaveScript.new(root_imp, root_imp + "/_rec")
	var imp_r := store_imp.import_slot_bundle(bundle_path, "slot_1")
	_assert(
		bool(imp_r.get("ok", false))
		and int(imp_r.get("ugc_count", 0)) >= 3
		and (imp_r.get("missing_ugc_hashes", []) as Array).is_empty(),
		"6.13 .mvsave.json imports into isolated fresh store with all tabletop blobs SHA-256 verified",
		imp_r
	)

	var k_d := IsleKernelScript.new()
	root.add_child(k_d)
	var boot_d: Dictionary = k_d.boot(null, PackedStringArray(["--isle-slot=slot_1", "--no-resident-gateway"]), root_imp)
	_assert(bool(boot_d.get("ok", false)), "6.14 Imported Slot D boots cleanly")
	k_d.set_process(false)
	k_d.player_controller.set_process(false)
	var d_set := k_d.ugc_registry.get_tabletop_box_bundle_set(gifted_box_id)
	var d_meta := k_d.ugc_registry.get_tabletop_box_meta(gifted_box_id)
	_assert(
		bool(d_set.get("ok", false))
		and (d_set["sketches"] as Dictionary).size() == 17
		and (d_set["instances"] as Array).size() == 198
		and not bool(d_meta.get("can_edit", true))
		and String((d_meta.get("lineage", {}) as Dictionary).get("original_author_fp", "")) == "hb_7469646562726964",
		"6.15 Imported Slot D reassembles full 17 sketches / 198 instances with intact attribution & can_edit=false",
		d_set.get("reason", "")
	)

	# Play BOTH games from the imported Slot D box via IsleTabletopWorldBridge!
	var br_d := BridgeScript.new()
	br_d.setup(k_d.ugc_registry, k_d.harbor_identity, "hb_dddd000000000004", "新岛旅人")
	var o1 := br_d.open_table({
		"box_id": gifted_box_id,
		"game_id": Starter.GAME_TIDE_BEACON_RACE,
		"play_mode": "rules",
		"venue": "home_indoor",
		"seats": [
			{"seat_id": "seat_0", "player_id": "hb_dddd000000000004", "display_name": "新岛旅人"},
			{"seat_id": "seat_1", "player_id": "hb_eeee000000000005", "display_name": "来访友邻"},
		],
		"auto_start": true,
		"rng_seed": 999,
	})
	var act1 := br_d.submit_action(String(o1.get("table_id", "")), {"op": "roll_dice", "seat_id": "seat_0", "die_id": "tide_weather_die", "req_id": "imp_1", "expected_rev": 1})
	var o2 := br_d.open_table({
		"box_id": gifted_box_id,
		"game_id": Starter.GAME_HARBOR_SECRET_CARDS,
		"play_mode": "rules",
		"venue": "harbor_cafe_pocket",
		"seats": [
			{"seat_id": "seat_0", "player_id": "hb_dddd000000000004", "display_name": "新岛旅人"},
			{"seat_id": "seat_1", "player_id": "hb_eeee000000000005", "display_name": "来访友邻"},
		],
		"auto_start": true,
		"rng_seed": 999,
	})
	var v2 := br_d.get_view(String(o2.get("table_id", "")), "hb_dddd000000000004")
	_assert(
		bool(o1.get("ok", false))
		and bool(act1.get("ok", false))
		and bool(o2.get("ok", false))
		and (v2["my_hand"] as Array).size() == 3,
		"6.16 Imported Slot D opens & plays BOTH tide_beacon_race and harbor_secret_cards cleanly!",
		[o1, act1, o2]
	)

	k_d.shutdown_kernel()
	root.remove_child(k_d)
	k_d.free()
	await process_frame


# ==============================================================================
# 7. Regression B: Parent Box V1 -> V2 Upgrade + .bak Rotation + Orphan Sweep
#    Protection & .mvsave.json Export/Import for Remixed Child's Parent Blob
# ==============================================================================
func _test_remix_parent_v1_v2_orphan_sweep_and_export_import() -> void:
	print("-- 7. Regression B: Parent V1->V2 upgrade + .bak rotation + orphan sweep + export/import --")
	var root_b := _make_tmp_dir("remix_v1v2_main")
	var root_b_imp := _make_tmp_dir("remix_v1v2_imp")

	var k := IsleKernelScript.new()
	root.add_child(k)
	var boot_r: Dictionary = k.boot(null, PackedStringArray(["--isle-slot=slot_1", "--isle-seed=20260615", "--no-resident-gateway"]), root_b)
	_assert(bool(boot_r.get("ok", false)), "7.1 Regression B kernel boots cleanly")
	k.set_process(false)
	if k.player_controller != null:
		k.player_controller.set_process(false)

	var author_a := "hb_aaaa111111111111"
	var remixer_b := "hb_bbbb222222222222"
	var packed_st := Starter.load_tidebridge_packed()
	var parent_v1 := (packed_st["manifest"] as Dictionary).duplicate(true)
	parent_v1["box_id"] = "box_parent_evo"
	parent_v1["title"] = "潮桥原型 V1"
	parent_v1["summary"] = "父版第一代"
	parent_v1["license"] = "allow_remix"
	parent_v1["box_version"] = 1
	parent_v1["lineage"] = {
		"original_author_fp": author_a,
		"original_author_name": "原作者甲",
		"original_box_hash": "",
		"current_author_fp": author_a,
		"current_author_name": "原作者甲",
		"forked_from_hash": "",
		"ancestors": [],
	}
	var reg_p1: Dictionary = k.session.commit_op("player", "reg_parent_v1", func() -> Dictionary:
		return k.ugc_registry.register_tabletop_box(parent_v1, author_a, "原作者甲", 1, packed_st["blobs"] as Dictionary)
	)
	var h_v1 := String(reg_p1.get("manifest_hash", ""))
	_assert(bool(reg_p1.get("ok", false)) and Schema.is_sha256_hex(h_v1), "7.2 Registered allow_remix parent box V1", reg_p1)

	# Remix V1 -> child box
	var p1_set := k.ugc_registry.get_tabletop_box_bundle_set("box_parent_evo")
	var child_build := Schema.build_remix_manifest(p1_set["manifest"] as Dictionary, {
		"box_id": "box_child_from_v1",
		"title": "潮桥二创子版",
		"summary": "基于 V1 二创",
	}, remixer_b, "二创者乙")
	_assert(bool(child_build.get("ok", false)), "7.3 Built remix child manifest from V1", child_build)
	var reg_child: Dictionary = k.session.commit_op("player", "reg_child_v1", func() -> Dictionary:
		return k.ugc_registry.remix_tabletop_box("box_parent_evo", child_build["manifest"] as Dictionary, remixer_b, "二创者乙", 2)
	)
	var child_meta := k.ugc_registry.get_tabletop_box_meta("box_child_from_v1")
	var child_bset := k.ugc_registry.get_tabletop_box_bundle_set("box_child_from_v1")
	var v1_blob_path := k.save_store.ugc_blob_path("slot_1", h_v1)
	_assert(
		bool(reg_child.get("ok", false))
		and String(child_meta.get("source_manifest_hash", "")) == h_v1
		and String(child_bset.get("source_manifest_hash", "")) == h_v1
		and (child_bset.get("blobs", {}) as Dictionary).has(h_v1)
		and FileAccess.file_exists(v1_blob_path),
		"7.4 Remix persists source_manifest_hash=H_v1, writes ugc/<H_v1>.json, and includes parent blob in bundle set",
		[reg_child, child_meta.get("source_manifest_hash", ""), FileAccess.file_exists(v1_blob_path)]
	)

	# Update remixed child box & copy it -> BOTH must preserve source_manifest_hash=H_v1!
	var child_v2_draft := (child_bset["manifest"] as Dictionary).duplicate(true)
	child_v2_draft["summary"] = "基于 V1 二创（迭代优化）"
	var upd_child: Dictionary = k.session.commit_op("player", "upd_child", func() -> Dictionary:
		return k.ugc_registry.update_tabletop_box("box_child_from_v1", child_v2_draft, remixer_b, 3)
	)
	var copy_child: Dictionary = k.session.commit_op("player", "copy_child", func() -> Dictionary:
		return k.ugc_registry.copy_tabletop_box("box_child_from_v1", "box_child_copy", remixer_b, 3)
	)
	_assert(
		bool(upd_child.get("ok", false))
		and bool(copy_child.get("ok", false))
		and String(k.ugc_registry.get_tabletop_box_meta("box_child_from_v1").get("source_manifest_hash", "")) == h_v1
		and String(k.ugc_registry.get_tabletop_box_meta("box_child_copy").get("source_manifest_hash", "")) == h_v1,
		"7.5 update_tabletop_box and copy_tabletop_box both preserve source_manifest_hash=H_v1",
		[upd_child, copy_child]
	)

	# Upgrade parent box V1 -> V2, then rotate save + .bak TWICE so parent no longer references H_v1 in primary OR .bak!
	var parent_v2 := (p1_set["manifest"] as Dictionary).duplicate(true)
	parent_v2["title"] = "潮桥原型 V2"
	parent_v2["summary"] = "父版第二代（已替换 V1）"
	var upd_p2: Dictionary = k.session.commit_op("player", "upgrade_parent_v2", func() -> Dictionary:
		return k.ugc_registry.update_tabletop_box("box_parent_evo", parent_v2, author_a, 4)
	)
	var h_v2 := String(upd_p2.get("manifest_hash", ""))
	_assert(bool(upd_p2.get("ok", false)) and h_v2 != h_v1, "7.6 Parent box upgraded from V1 to V2 (new hash)", [h_v1, h_v2])

	k.save_store._test_fail_before_rename = true
	var rejected: Dictionary = k.session.commit_op("player", "fail_parent_v3", func() -> Dictionary:
		return k.ugc_registry.update_tabletop_box("box_parent_evo", parent_v2, author_a, 5)
	)
	k.save_store._test_fail_before_rename = false
	var restored := k.ugc_registry.get_tabletop_box_bundle_set("box_parent_evo")
	_assert(rejected.status == "rolled_back" and restored.ok and restored.manifest_hash == h_v2,
		"7.6b Failed disk write restores the prior box and its verified bundles", rejected)
	# Two full save rotations so BOTH primary AND .bak have parent at V2!
	var sv_rot1: Dictionary = k.manual_save_now()
	var sv_rot2: Dictionary = k.manual_save_now()
	_assert(bool(sv_rot1.get("ok", false)) and bool(sv_rot2.get("ok", false)) and FileAccess.file_exists(k.save_store.backup_path("slot_1")), "7.7 Two save rounds rotated primary and .bak both to V2")

	# Plant an unrelated orphan blob and run sync_all_to_runtime(true) orphan sweep!
	var dummy_orph := {"dummy_v1v2_orphan": true}
	var dummy_orph_h := IsleSaveScript.canonical_checksum(dummy_orph)
	k.save_store.write_blob_atomic("slot_1", dummy_orph_h, dummy_orph)
	k.ugc_registry.sync_all_to_runtime(true)

	var v1_still_on_disk := FileAccess.file_exists(v1_blob_path)
	var dummy_swept := not FileAccess.file_exists(k.save_store.ugc_blob_path("slot_1", dummy_orph_h))
	var child_after_sweep := k.ugc_registry.get_tabletop_box_bundle_set("box_child_from_v1")
	_assert(
		v1_still_on_disk
		and dummy_swept
		and bool(child_after_sweep.get("ok", false))
		and (child_after_sweep.get("blobs", {}) as Dictionary).has(h_v1),
		"7.8 After parent V1->V2 + .bak rotation + orphan sweep, ugc/<H_v1>.json stays 100% intact on disk while dummy orphan is swept",
		[v1_still_on_disk, dummy_swept, (child_after_sweep.get("blobs", {}) as Dictionary).has(h_v1)]
	)

	k.shutdown_kernel()
	root.remove_child(k)
	k.free()
	await process_frame

	# Export to .mvsave.json & import into fresh store -> child STILL carries V1 parent blob!
	var store_src := IsleSaveScript.new(root_b, root_b + "/_rec")
	var mvsave_p := root_b + "/remix_v1v2.mvsave.json"
	var exp_r := store_src.export_slot_bundle("slot_1", mvsave_p)
	var store_dst := IsleSaveScript.new(root_b_imp, root_b_imp + "/_rec")
	var imp_r := store_dst.import_slot_bundle(mvsave_p, "slot_1")
	_assert(
		bool(exp_r.get("ok", false))
		and (exp_r.get("missing_ugc_hashes", []) as Array).is_empty()
		and bool(imp_r.get("ok", false))
		and (imp_r.get("missing_ugc_hashes", []) as Array).is_empty(),
		"7.9 .mvsave.json export/import carries remixed child and V1 parent blob with 0 missing hashes",
		[exp_r, imp_r]
	)

	var k_imp := IsleKernelScript.new()
	root.add_child(k_imp)
	var boot_imp: Dictionary = k_imp.boot(null, PackedStringArray(["--isle-slot=slot_1", "--no-resident-gateway"]), root_b_imp)
	k_imp.set_process(false)
	if k_imp.player_controller != null:
		k_imp.player_controller.set_process(false)
	var imp_v1_path := k_imp.save_store.ugc_blob_path("slot_1", h_v1)
	var imp_child_set := k_imp.ugc_registry.get_tabletop_box_bundle_set("box_child_from_v1")
	_assert(
		bool(boot_imp.get("ok", false))
		and FileAccess.file_exists(imp_v1_path)
		and bool(imp_child_set.get("ok", false))
		and String(imp_child_set.get("source_manifest_hash", "")) == h_v1
		and (imp_child_set.get("blobs", {}) as Dictionary).has(h_v1),
		"7.10 Imported slot has ugc/<H_v1>.json on disk and child bundle set includes intact V1 parent manifest blob",
		[FileAccess.file_exists(imp_v1_path), imp_child_set.get("source_manifest_hash", "")]
	)

	k_imp.shutdown_kernel()
	root.remove_child(k_imp)
	k_imp.free()
	await process_frame
