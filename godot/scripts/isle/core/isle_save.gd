extends RefCounted
class_name IsleSave
## Parameterized, isolated, corruption-safe world persistence for MaiValley ACNH baseline.
## Enforces:
##   - Independent schema ("mai_valley_isle") and root directory ("user://isles/")
##   - Explicit version migration chain (MIGRATIONS[v] -> v+1)
##   - Zero overwrite of corrupt primary saves (backup recovery opens read-only; explicit recovery copy)
##   - Atomic .tmp -> verify -> .bak -> rename -> readback with commit_unknown lock detection.

const SCHEMA := "mai_valley_isle"
const BUNDLE_SCHEMA := "mai_valley_save_bundle"
const BUNDLE_VERSION := 1
const INDEX_FILENAME := "_save_index.json"
const CURRENT_VERSION := 9
const MIN_SUPPORTED_VERSION := 1
const DEFAULT_ROOT_DIR := "user://isles"
const DEFAULT_RECOVERY_DIR := "user://recovered_isles"
const LEGACY_APP_DIR_NAME := "Mai Valley"
const CURRENT_APP_DIR_NAME := "MaiValley"
const FIXED_SLOT_IDS: Array[String] = ["slot_1", "slot_2", "slot_3"]

var root_dir: String = DEFAULT_ROOT_DIR
var recovery_dir: String = DEFAULT_RECOVERY_DIR
var migrations: Dictionary = {} # int from_ver -> Callable(world: Dictionary) -> Dictionary
var _slot_primary_cache: Dictionary = {} # sanitized_slot -> {gen: int, size: int, raw_sha256: String}
static var _legacy_user_dir_checked: Dictionary = {} # normalized root_abs -> true
static var _web_unconfirmed_slots: Dictionary = {} # normalized slot_dir -> {"slot_id", "origin", "source_slot", "token"}
static var _web_unconfirmed_token_seq: int = 0
static var _static_web_persist_ops: Dictionary = {} # op_id: int -> Dictionary (plain data + int IDs + in-flight js_cb)
static var _static_web_persist_seq: int = 0
static var _static_web_observer_ui_ids: Array[int] = [] # plain int instance IDs of live IsleUiRoot observers

## Fault-injection hooks strictly for automated verification tests (all false in production)
var _test_fail_before_rename: bool = false
var _test_fail_after_rename_readback: bool = false


func _init(p_root_dir: String = DEFAULT_ROOT_DIR, p_recovery_dir: String = DEFAULT_RECOVERY_DIR) -> void:
	if not p_root_dir.is_empty():
		root_dir = p_root_dir.trim_suffix("/")
	if not p_recovery_dir.is_empty():
		recovery_dir = p_recovery_dir.trim_suffix("/")
	# Built-in v1 (M1) -> v2 (M2) migration (run_migrations clones world_dict once up front)
	register_migration(1, func(w: Dictionary) -> Dictionary:
		var out := w
		if out.get("modules") is Dictionary:
			var mods: Dictionary = out["modules"] as Dictionary
			for k in ["tool_ring", "diy", "sky_gifts", "rocks_dig", "critterpedia"]:
				if not mods.has(k):
					mods[k] = {"_v": 1, "ring_slots": ["", "", "", "", "", "", "", ""]} if k == "tool_ring" else {}
			# Normalize early-M1 v1 pre-checkin saves that recorded days_visited=1 / legacy default name before pre-checkin rollover pause.
			var ob_v: Variant = mods.get("onboarding", null)
			var wl_v: Variant = mods.get("wallet", null)
			var nm_v: Variant = mods.get("nook_miles", null)
			if ob_v is Dictionary and String((ob_v as Dictionary).get("phase", "")) == "checkin":
				var ob_d := ob_v as Dictionary
				var tc: Variant = ob_d.get("player_tent_cell", [-1, -1])
				var tent_unset := (tc is Array and (tc as Array).size() == 2 and int((tc as Array)[0]) == -1 and int((tc as Array)[1]) == -1)
				var miles_zero := (not (wl_v is Dictionary)) or int((wl_v as Dictionary).get("miles", 0)) == 0
				if tent_unset and miles_zero:
					if String(ob_d.get("player_name", "")) == "四叶":
						ob_d["player_name"] = "麦麦"
					if nm_v is Dictionary and (nm_v as Dictionary).get("stats", null) is Dictionary:
						var st_d := (nm_v as Dictionary)["stats"] as Dictionary
						if int(st_d.get("days_visited", 0)) == 1:
							st_d["days_visited"] = 0
			out["modules"] = mods
		return out
	)
	# Built-in v2 (M2) -> v3 (M3) migration
	register_migration(2, func(w: Dictionary) -> Dictionary:
		var out := w
		if out.get("modules") is Dictionary:
			var mods: Dictionary = out["modules"] as Dictionary
			for k in ["mailbox", "home", "shop", "nook_stop"]:
				if not mods.has(k):
					if k == "home":
						mods[k] = {
							"_v": 2,
							"stage": 0,
							"loan_balance": 0,
							"storage_upgrade_tier": 0,
							"independent_storage_capacity": 0,
							"pending_upgrade_stage": -1,
							"roof_color": "terracotta",
							"siding_style": "cream_wood",
							"door_style": "arched_oak",
							"furn_seq": 0,
							"storage_items": [],
							"fridge_items": [],
							"migration_overflow": [],
							"rooms": {},
							"renovation": {},
						}
					else:
						mods[k] = {}
			out["modules"] = mods
		return out
	)
	# Built-in v3 (M3) -> v4 (M4) migration: AI-native UGC, Villagers, Town Hall, Construction, Mystery Tours, Gateway!
	register_migration(3, func(w: Dictionary) -> Dictionary:
		var out := w
		if out.get("modules") is Dictionary:
			var mods: Dictionary = out["modules"] as Dictionary
			for k in ["ugc_registry", "villagers", "town_hall", "construction", "mystery_tour", "resident_gateway"]:
				if not mods.has(k):
					mods[k] = {}
			var tm_v: Variant = mods.get("tile_map", null)
			if tm_v is Dictionary and (tm_v as Dictionary).get("bridges", null) is Dictionary:
				var brs := (tm_v as Dictionary)["bridges"] as Dictionary
				for bk in brs.keys():
					if brs[bk] is Dictionary:
						var bd := brs[bk] as Dictionary
						bd["span"] = clampi(int(bd.get("span", 3)), 2, 5)
						var d_raw := String(bd.get("dir", "east"))
						if d_raw == "west": bd["dir"] = "east"
						elif d_raw == "north": bd["dir"] = "south"
			out["modules"] = mods
		return out
	)
	# Built-in v4 (M4) -> v5 (M5) migration: Closet, Tailor, Designs, Diving, Weekly Visitors, Starlight & Shop T2 backfill!
	register_migration(4, func(w: Dictionary) -> Dictionary:
		var out := w
		if out.get("modules") is Dictionary:
			var mods: Dictionary = out["modules"] as Dictionary
			for k in ["closet", "tailor", "designs", "diving", "visitors", "starlight"]:
				if not mods.has(k):
					if k == "closet":
						mods[k] = {"owned": {}, "equipped": {}, "equipped_variant": {}, "worn_design": {}, "bootstrapped": false}
					else:
						mods[k] = {}
			var sh_raw: Variant = mods.get("shop", {})
			var sh: Dictionary = (sh_raw as Dictionary) if (sh_raw is Dictionary) else {}
			var ck_raw: Variant = mods.get("clock", {})
			var hw := int((ck_raw as Dictionary).get("high_water_day_key", -1)) if (ck_raw is Dictionary) else -1
			if not sh.has("t1_opened_day_key"):
				sh["t1_opened_day_key"] = hw if int(sh.get("stage", 0)) >= 1 else -1
			sh["t2_pending_day_key"] = int(sh.get("t2_pending_day_key", -1))
			mods["shop"] = sh
			var ob_v: Variant = mods.get("onboarding", null)
			if ob_v is Dictionary:
				var ob: Dictionary = ob_v as Dictionary
				if bool(ob.get("phone_unlocked", false)):
					var apps_raw: Variant = ob.get("unlocked_apps", [])
					var apps: Array = (apps_raw as Array) if (apps_raw is Array) else []
					if not apps.has("designs"):
						apps.append("designs")
						ob["unlocked_apps"] = apps
				mods["onboarding"] = ob
			out["modules"] = mods
		return out
	)
	# Built-in v5 (M5) -> v6 (M6) migration: 1-5 Star Island Eval, Plaza Acoustic Concert & Home Aesthetics Assoc!
	register_migration(5, func(w: Dictionary) -> Dictionary:
		var out := w
		if out.get("modules") is Dictionary:
			var mods: Dictionary = out["modules"] as Dictionary
			for k in ["island_eval", "concert", "home_eval"]:
				if not mods.has(k):
					mods[k] = {}
			out["modules"] = mods
		return out
	)
	# Built-in v6 (M6) -> v7 (M7) migration: Terraforming, Mendelian Flora, 2.0 Farming, Musical Gyroids & Seaside Cafe!
	register_migration(6, func(w: Dictionary) -> Dictionary:
		var out := w
		if out.get("modules") is Dictionary:
			var mods: Dictionary = out["modules"] as Dictionary
			for k in ["terraforming", "flora_genetics", "farming", "gyroids", "cafe"]:
				if not mods.has(k):
					mods[k] = {}
			out["modules"] = mods
		return out
	)
	# Built-in v7 (M7) -> v8 (M8) migration: Year-Round 8 Seasonal Events Calendar, Derbies, Fireworks, Feasts & Countdown!
	register_migration(7, func(w: Dictionary) -> Dictionary:
		var out := w
		if out.get("modules") is Dictionary:
			var mods: Dictionary = out["modules"] as Dictionary
			for k in ["seasonal_events"]:
				if not mods.has(k):
					mods[k] = {}
			out["modules"] = mods
		return out
	)
	# Built-in v8 -> v9 migration: Per-resident persistent state ("residents") & per-home registry ("homes") with zero dual-write!
	register_migration(8, func(w: Dictionary) -> Dictionary:
		var out := w
		if not (out.get("modules") is Dictionary):
			return {"__migration_error__": "corrupt_missing_modules_container"}
		var mods: Dictionary = out["modules"] as Dictionary
		var already_v9 := (
			mods.has("residents") and (mods["residents"] is Dictionary)
			and mods.has("homes") and (mods["homes"] is Dictionary)
			and not mods.has("wallet") and not mods.has("pockets")
			and not mods.has("stamina") and not mods.has("closet")
			and not mods.has("tool_ring") and not mods.has("home")
		)
		if already_v9:
			out["modules"] = mods
			return out

		# Fail closed: NEVER launder a corrupt v8 save missing any retired top-level module!
		for req_k in ["wallet", "pockets", "stamina", "closet", "tool_ring", "home"]:
			if not mods.has(req_k) or not (mods[req_k] is Dictionary):
				return {"__migration_error__": "corrupt_missing_module", "module": req_k}

		if mods.has("villagers") and not (mods["villagers"] is Dictionary):
			return {"__migration_error__": "corrupt_missing_module", "module": "villagers"}
		var vl: Dictionary = mods.get("villagers", {}) as Dictionary if (mods.get("villagers") is Dictionary) else {}
		var tm: Dictionary = mods.get("tile_map", {}) as Dictionary if (mods.get("tile_map") is Dictionary) else {}
		var wl_raw: Dictionary = (mods["wallet"] as Dictionary).duplicate(true)
		var pk_raw: Dictionary = (mods["pockets"] as Dictionary).duplicate(true)
		var st_raw: Dictionary = (mods["stamina"] as Dictionary).duplicate(true)
		var cl_raw: Dictionary = (mods["closet"] as Dictionary).duplicate(true)
		var tr_raw: Dictionary = (mods["tool_ring"] as Dictionary).duplicate(true)
		var hm_raw: Dictionary = (mods["home"] as Dictionary).duplicate(true)

		var is_mgr_only := bool(vl.get("manager_only", false))
		var ros: Dictionary = vl.get("roster", {}) as Dictionary if (vl.get("roster") is Dictionary) else {}
		var docs_raw: Dictionary = {}
		if vl.has("documents"):
			var docs_v: Variant = vl["documents"]
			if not (docs_v is Dictionary):
				return {"__migration_error__": "corrupt_documents"}
			docs_raw = docs_v as Dictionary
			if is_mgr_only or not docs_raw.is_empty():
				for dk_raw in docs_raw.keys():
					if not (dk_raw is String) or not (String(dk_raw) in ["clover", "starter_uchi"]):
						return {"__migration_error__": "corrupt_documents"}
					var doc_entry_v: Variant = docs_raw[dk_raw]
					if not (doc_entry_v is Dictionary):
						return {"__migration_error__": "corrupt_documents"}
					var doc_entry := doc_entry_v as Dictionary
					var dt_v: Variant = doc_entry.get("text", null)
					var dr_i := _v8_parse_whole_int(doc_entry.get("revision", null))
					if doc_entry.size() != 2 or not doc_entry.has("text") or not doc_entry.has("revision") \
						or not (dt_v is String) or String(dt_v).length() > 8192 or dr_i < 1:
						return {"__migration_error__": "corrupt_documents"}

		# Extract Clover's physical body out of villagers.life and keep villagers.life journal-only!
		# Fail closed (corrupt_life_body) on ANY malformed or out-of-range body/journal field — NEVER lossily coerce!
		var hero_body := {
			"fullness": 75.0,
			"energy": 90.0,
			"mode": "awake",
			"sleep_at": 0,
			"home_rest": false,
			"bed": {},
		}
		if vl.has("life"):
			var life_v: Variant = vl["life"]
			if not (life_v is Dictionary):
				return {"__migration_error__": "corrupt_life_body"}
			var life_d := life_v as Dictionary
			var has_body_keys := (
				life_d.has("fullness") or life_d.has("energy") or life_d.has("mode")
				or life_d.has("sleep_at") or life_d.has("home_rest") or life_d.has("bed")
			)
			if is_mgr_only and life_d.is_empty():
				return {"__migration_error__": "corrupt_life_body"}
			if has_body_keys or is_mgr_only:
				if not life_d.has("fullness") or not _v8_is_valid_percent(life_d["fullness"]):
					return {"__migration_error__": "corrupt_life_body"}
				if not life_d.has("energy") or not _v8_is_valid_percent(life_d["energy"]):
					return {"__migration_error__": "corrupt_life_body"}
				var m_v: Variant = life_d.get("mode", null)
				if not (m_v is String) or not (String(m_v) in ["awake", "sleep", "rest"]):
					return {"__migration_error__": "corrupt_life_body"}
				var m_str := String(m_v)
				var sa_i := _v8_parse_whole_int(life_d.get("sleep_at", null))
				if sa_i < 0:
					return {"__migration_error__": "corrupt_life_body"}
				var hr_v: Variant = life_d.get("home_rest", null)
				if not (hr_v is bool):
					return {"__migration_error__": "corrupt_life_body"}
				var hr_b := bool(hr_v)
				if (m_str == "sleep") != (sa_i > 0) or (m_str == "awake" and hr_b):
					return {"__migration_error__": "corrupt_life_body"}
				var bed_v: Variant = life_d.get("bed", {})
				if not (bed_v is Dictionary):
					return {"__migration_error__": "corrupt_life_body"}
				var bed_out := (bed_v as Dictionary).duplicate(true)
				if not bed_out.is_empty():
					var slot_i := _v8_parse_whole_int(bed_out.get("slot", null))
					if not hr_b or slot_i < 0:
						return {"__migration_error__": "corrupt_life_body"}
					for bkey in ["room", "uid"]:
						var bkv: Variant = bed_out.get(bkey, null)
						if not (bkv is String) or String(bkv).is_empty():
							return {"__migration_error__": "corrupt_life_body"}
					bed_out["slot"] = slot_i
				hero_body = {
					"fullness": float(life_d["fullness"]),
					"energy": float(life_d["energy"]),
					"mode": m_str,
					"sleep_at": sa_i,
					"home_rest": hr_b,
					"bed": bed_out,
				}
				if is_mgr_only:
					var ser_i := _v8_parse_whole_int(life_d.get("serial", null))
					var ent_v: Variant = life_d.get("entries", null)
					if ser_i < 0 or not (ent_v is Array):
						return {"__migration_error__": "corrupt_life_body"}
					vl["life"] = {
						"serial": ser_i,
						"entries": (ent_v as Array).duplicate(true),
					}

		var clover_doc: Dictionary = {}
		if docs_raw.has("clover"):
			var cd := docs_raw["clover"] as Dictionary
			clover_doc = {"text": String(cd["text"]), "revision": _v8_parse_whole_int(cd["revision"])}

		var res_order: Array = ["clover"]
		var res_by_id: Dictionary = {
			"clover": {
				"char_id": "clover",
				"role": "hero",
				"home_id": "home_clover",
				"wallet": wl_raw,
				"pockets": pk_raw,
				"stamina": st_raw,
				"closet": cl_raw,
				"tool_ring": tr_raw,
				"body": hero_body,
				"document": clover_doc,
			},
		}

		# Derive actual home placement IDs strictly from tile_map.placements (NEVER fabricate placed buildings!)
		var hero_pid := ""
		var partner_pid := ""
		var tm_pl_v: Variant = tm.get("placements", null)
		if tm_pl_v is Dictionary:
			for pk_k in (tm_pl_v as Dictionary).keys():
				var pv: Variant = (tm_pl_v as Dictionary)[pk_k]
				if not (pv is Dictionary):
					continue
				var pd := pv as Dictionary
				var pkind := String(pd.get("kind", ""))
				if pkind == "player_tent" or pkind == "player_house":
					hero_pid = String(pd.get("id", pk_k))
				elif (pkind == "villager_house" or pkind == "villager_tent") and String(pd.get("npc_id", "")) == "starter_uchi":
					partner_pid = String(pd.get("id", pk_k))

		var homes_order: Array = ["home_clover"]
		var homes_by_id: Dictionary = {
			"home_clover": {
				"id": "home_clover",
				"kind": "player_home",
				"placement_id": hero_pid,
				"home": hm_raw,
			},
		}

		# Only manager_only saves own a v9 Partner resident & home_partner_cabin;
		# legacy non-manager_only community saves NEVER fabricate a phantom manager or cabin!
		if is_mgr_only:
			var partner_slots: Array = []
			for _si in range(20):
				partner_slots.append({})
			if ros.has("starter_uchi") and ros["starter_uchi"] is Dictionary:
				var p_vr := ros["starter_uchi"] as Dictionary
				var leg_inv_v: Variant = p_vr.get("inventory", [])
				if leg_inv_v is Array:
					var dst_i := 0
					for li_v in (leg_inv_v as Array):
						if dst_i >= 20 or not (li_v is Dictionary):
							continue
						var li := li_v as Dictionary
						var li_id := String(li.get("id", "")).strip_edges()
						if li_id.is_empty():
							continue
						var li_meta: Dictionary = (li.get("meta", {}) as Dictionary).duplicate(true) if (li.get("meta") is Dictionary) else {}
						# Preserve top-level legacy gift/harbor fields if ever stored outside meta
						for extra_k in ["gift_from", "harbor_gift", "sell_price_override", "gift_from_fp", "gift_from_name", "gift_from_home"]:
							if li.has(extra_k) and not li_meta.has(extra_k):
								li_meta[extra_k] = li[extra_k]
						partner_slots[dst_i] = {
							"id": li_id,
							"qty": maxi(1, int(li.get("qty", 1))),
							"durability": maxi(0, int(li.get("durability", 0))),
							"variant": String(li.get("variant", "")),
							"meta": li_meta,
						}
						dst_i += 1
				# Clear legacy partner roster inventory in manager_only mode so items are NEVER double-counted!
				p_vr["inventory"] = []
				ros["starter_uchi"] = p_vr
				vl["roster"] = ros

			var partner_doc: Dictionary = {}
			if docs_raw.has("starter_uchi"):
				var pd_doc := docs_raw["starter_uchi"] as Dictionary
				partner_doc = {"text": String(pd_doc["text"]), "revision": _v8_parse_whole_int(pd_doc["revision"])}

			res_order.append("starter_uchi")
			res_by_id["starter_uchi"] = {
				"char_id": "starter_uchi",
				"role": "manager",
				"home_id": "home_partner_cabin",
				"wallet": {
					"pocket_bells": 0,
					"abd_bells": 0,
					"miles": 0,
					"total_bells_earned": 0,
					"total_miles_earned": 0,
					"total_miles_spent": 0,
				},
				"pockets": {
					"capacity": 20,
					"equipped_slot": -1,
					"slots": partner_slots,
				},
				"stamina": {"current": 0},
				"closet": {"owned": {}, "equipped": {}, "equipped_variant": {}, "worn_design": {}, "bootstrapped": false},
				"tool_ring": {"_v": 1, "ring_slots": ["", "", "", "", "", "", "", ""]},
				"body": {
					"fullness": 75.0,
					"energy": 90.0,
					"mode": "awake",
					"sleep_at": 0,
					"home_rest": false,
					"bed": {},
				},
				"document": partner_doc,
			}
			var cab_pend := bool(vl.get("cabin_pending", false))
			homes_order.append("home_partner_cabin")
			homes_by_id["home_partner_cabin"] = {
				"id": "home_partner_cabin",
				"kind": "partner_cabin",
				"placement_id": "" if cab_pend else partner_pid,
				"cabin_pending": cab_pend,
			}
			vl["documents"] = {}

		if mods.has("villagers"):
			mods["villagers"] = vl

		mods["residents"] = {
			"_v": 1,
			"order": res_order,
			"by_id": res_by_id,
		}
		mods["homes"] = {
			"_v": 1,
			"order": homes_order,
			"by_id": homes_by_id,
		}
		for retired_k in ["wallet", "pockets", "stamina", "closet", "tool_ring", "home"]:
			mods.erase(retired_k)
		out["modules"] = mods
		return out
	)


static func _v8_parse_whole_int(raw: Variant) -> int:
	if raw is int:
		return int(raw) if int(raw) >= 0 else -1
	if raw is float:
		var fv := float(raw)
		if is_finite(fv) and fv >= 0.0 and fv == floor(fv):
			return int(fv)
	return -1


static func _v8_is_valid_percent(raw: Variant) -> bool:
	if raw is int or raw is float:
		var fv := float(raw)
		return is_finite(fv) and fv >= 0.0 and fv <= 100.0
	return false


func register_migration(from_version: int, fn: Callable) -> void:
	migrations[from_version] = fn


func slot_dir(slot_name: String) -> String:
	return "%s/%s" % [root_dir, _sanitize_slot(slot_name)]


func primary_path(slot_name: String) -> String:
	return "%s/isle.json" % slot_dir(slot_name)


func backup_path(slot_name: String) -> String:
	return "%s/isle.json.bak" % slot_dir(slot_name)


func temp_path(slot_name: String) -> String:
	return "%s/isle.json.tmp" % slot_dir(slot_name)


func ugc_dir(slot_name: String) -> String:
	return "%s/ugc" % slot_dir(slot_name)


func ugc_blob_path(slot_name: String, bp_hash: String) -> String:
	var clean_h := bp_hash.strip_edges().to_lower()
	if not _is_sha256_hex(clean_h):
		return ""
	return "%s/%s.json" % [ugc_dir(slot_name), clean_h]


static func _atomic_replace_file(abs_src: String, abs_dst: String) -> Error:
	## Crash-safe file replacement: prefers single atomic rename; if platform refuses overwrite,
	## stages existing dst to .prev and restores it if moving src into place fails.
	var err := DirAccess.rename_absolute(abs_src, abs_dst)
	if err == OK:
		return OK
	if FileAccess.file_exists(abs_dst):
		var abs_prev := "%s.prev" % abs_dst
		if FileAccess.file_exists(abs_prev):
			DirAccess.remove_absolute(abs_prev)
		if DirAccess.rename_absolute(abs_dst, abs_prev) == OK:
			err = DirAccess.rename_absolute(abs_src, abs_dst)
			if err == OK:
				DirAccess.remove_absolute(abs_prev)
				return OK
			DirAccess.rename_absolute(abs_prev, abs_dst)
	return err


func write_blob_atomic(slot_name: String, bp_hash: String, payload: Dictionary) -> Dictionary:
	## Content-addressed write-once side file for AI-crafted UGC blueprints (keeps isle.json small & .bak safe!).
	var clean_h := bp_hash.strip_edges().to_lower()
	if not _is_sha256_hex(clean_h):
		return {"ok": false, "reason": "bad_hash"}
	var dir_p := ugc_dir(slot_name)
	var mk_err := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir_p))
	if mk_err != OK:
		return {"ok": false, "reason": "mkdir_failed"}
	var dst := ugc_blob_path(slot_name, clean_h)
	if dst.is_empty():
		return {"ok": false, "reason": "bad_hash"}
	if FileAccess.file_exists(dst):
		var ex := read_blob_verified(slot_name, clean_h)
		if bool(ex.get("ok", false)):
			return {"ok": true, "already_exists": true, "path": dst}
	var canonical := _canonical_str(payload)
	if canonical.sha256_text() != clean_h:
		return {"ok": false, "reason": "hash_mismatch"}
	var expected_bytes := canonical.to_utf8_buffer()
	var tmp := "%s.tmp" % dst
	var abs_tmp := ProjectSettings.globalize_path(tmp)
	var abs_dst := ProjectSettings.globalize_path(dst)
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "reason": "open_failed"}
	f.store_buffer(expected_bytes)
	var w_err := f.get_error()
	f.flush()
	f.close()
	if w_err != OK or FileAccess.get_file_as_bytes(tmp) != expected_bytes:
		DirAccess.remove_absolute(abs_tmp)
		return {"ok": false, "reason": "tmp_verify_failed"}
	var ren := _atomic_replace_file(abs_tmp, abs_dst)
	if ren != OK:
		DirAccess.remove_absolute(abs_tmp)
		return {"ok": false, "reason": "rename_failed"}
	if FileAccess.get_file_as_bytes(dst) != expected_bytes:
		return {"ok": false, "reason": "readback_failed"}
	return {"ok": true, "path": dst}


func read_blob_verified(slot_name: String, bp_hash: String) -> Dictionary:
	var clean_h := bp_hash.strip_edges().to_lower()
	if not _is_sha256_hex(clean_h):
		return {"ok": false, "reason": "bad_hash"}
	var p := ugc_blob_path(slot_name, clean_h)
	if p.is_empty() or not FileAccess.file_exists(p):
		return {"ok": false, "reason": "missing"}
	var raw := FileAccess.get_file_as_string(p)
	var parser := JSON.new()
	var perr := parser.parse(raw)
	if perr != OK or not (parser.data is Dictionary):
		push_error("IsleSave: corrupt UGC blob JSON %s (line %d): %s" % [p, parser.get_error_line(), parser.get_error_message()])
		return {"ok": false, "reason": "corrupt_json"}
	var d := parser.data as Dictionary
	if _canonical_str(d).sha256_text() != clean_h:
		return {"ok": false, "reason": "hash_mismatch"}
	return {"ok": true, "data": d}


static func _collect_ugc_registry_hashes(ugc_m: Dictionary, out: Dictionary) -> void:
	## Unified blob hash collector for both UGC furniture defs AND tabletop box manifests/bundles.
	var defs_v: Variant = ugc_m.get("defs", {})
	if defs_v is Dictionary:
		for dk in (defs_v as Dictionary).keys():
			var dv: Variant = (defs_v as Dictionary)[dk]
			if dv is Dictionary:
				var h := String((dv as Dictionary).get("bp_hash", "")).strip_edges().to_lower()
				if _is_sha256_hex(h):
					out[h] = true
	var boxes_v: Variant = ugc_m.get("tabletop_boxes", {})
	if boxes_v is Dictionary:
		for bk in (boxes_v as Dictionary).keys():
			var bv: Variant = (boxes_v as Dictionary)[bk]
			if not (bv is Dictionary):
				continue
			var bd := bv as Dictionary
			for single_k in ["manifest_hash", "box_version_hash", "source_manifest_hash"]:
				var sh := String(bd.get(single_k, "")).strip_edges().to_lower()
				if _is_sha256_hex(sh):
					out[sh] = true
			var lin_v: Variant = bd.get("lineage", null)
			if lin_v is Dictionary:
				var ffh := String((lin_v as Dictionary).get("forked_from_hash", "")).strip_edges().to_lower()
				if _is_sha256_hex(ffh):
					out[ffh] = true
			if bool(bd.get("appearance_blob_stored", false)):
				var ah := String(bd.get("appearance_bp_hash", "")).strip_edges().to_lower()
				if _is_sha256_hex(ah):
					out[ah] = true
			for list_k in ["sketch_bundle_hashes", "layout_bundle_hashes"]:
				var lv: Variant = bd.get(list_k, [])
				if lv is Array:
					for hv in (lv as Array):
						var lh := String(hv).strip_edges().to_lower()
						if _is_sha256_hex(lh):
							out[lh] = true


static func _collect_nook_miles_pending_tabletop_hashes(nm_m: Dictionary, out: Dictionary) -> void:
	## Protects partially downloaded or pending recipient tabletop gift blobs from orphan sweep across restarts.
	var ptg_v: Variant = nm_m.get("pending_tabletop_gifts", {})
	if not (ptg_v is Dictionary):
		return
	for dk in (ptg_v as Dictionary).keys():
		var rec_v: Variant = (ptg_v as Dictionary)[dk]
		if not (rec_v is Dictionary):
			continue
		var bref_v: Variant = (rec_v as Dictionary).get("box_ref", null)
		if not (bref_v is Dictionary):
			continue
		var bref := bref_v as Dictionary
		for single_k in ["manifest_hash", "box_version_hash", "source_manifest_hash", "appearance_bp_hash"]:
			var sh := String(bref.get(single_k, "")).strip_edges().to_lower()
			if _is_sha256_hex(sh):
				out[sh] = true
		for list_k in ["sketch_bundle_hashes", "layout_bundle_hashes"]:
			var lv: Variant = bref.get(list_k, [])
			if lv is Array:
				for hv in (lv as Array):
					var lh := String(hv).strip_edges().to_lower()
					if _is_sha256_hex(lh):
						out[lh] = true


func collect_slot_ugc_hashes(slot_name: String) -> Dictionary:
	## Collects the UNION of bp_hashes & tabletop box bundle hashes referenced by BOTH valid primary AND valid backup saves so orphan sweep NEVER deletes backup/primary blueprints or tabletop bundles!
	var keep: Dictionary = {}
	for path_s in [primary_path(slot_name), backup_path(slot_name)]:
		if not FileAccess.file_exists(path_s):
			continue
		var chk := parse_and_validate_file(path_s)
		if not bool(chk.get("ok", false)):
			continue
		var w := chk.get("world", {}) as Dictionary
		var mods := w.get("modules", {}) as Dictionary
		var ugc_m := mods.get("ugc_registry", {}) as Dictionary
		_collect_ugc_registry_hashes(ugc_m, keep)
		var nm_m := mods.get("nook_miles", {}) as Dictionary if (mods.get("nook_miles") is Dictionary) else {}
		_collect_nook_miles_pending_tabletop_hashes(nm_m, keep)
	return keep


static func _is_sha256_hex(s: String) -> bool:
	if s.length() != 64:
		return false
	for i in range(64):
		var c := s.unicode_at(i)
		var is_d := (c >= 48 and c <= 57)
		var is_a := (c >= 97 and c <= 102)
		if not (is_d or is_a):
			return false
	return true


func sweep_orphan_ugc_blobs(slot_name: String, keep_hashes: Dictionary) -> int:
	var dir_abs := ProjectSettings.globalize_path(ugc_dir(slot_name))
	var d := DirAccess.open(dir_abs)
	if d == null:
		return 0
	var union_keep := collect_slot_ugc_hashes(slot_name)
	for hk in keep_hashes.keys():
		var ch := String(hk).strip_edges().to_lower()
		if _is_sha256_hex(ch):
			union_keep[ch] = true
	var removed := 0
	d.list_dir_begin()
	var fn := d.get_next()
	while not fn.is_empty():
		if not d.current_is_dir() and fn.ends_with(".json"):
			var h := fn.trim_suffix(".json")
			if _is_sha256_hex(h) and not union_keep.has(h):
				if d.remove(fn) == OK:
					removed += 1
		fn = d.get_next()
	d.list_dir_end()
	return removed


static func _sanitize_slot(slot_name: String) -> String:
	var s := slot_name.strip_edges().to_lower()
	var out := ""
	for i in range(s.length()):
		var c := s.unicode_at(i)
		var ok := (c >= 97 and c <= 122) or (c >= 48 and c <= 57) or c == 95 or c == 45
		if ok:
			out += s.substr(i, 1)
	return out if not out.is_empty() else "default"


static func _sha256_bytes(buf: PackedByteArray) -> String:
	var hc := HashingContext.new()
	hc.start(HashingContext.HASH_SHA256)
	if not buf.is_empty():
		hc.update(buf)
	return hc.finish().hex_encode()


static func _fmt_canon_float(fv: float) -> String:
	if is_nan(fv) or is_inf(fv):
		return "0"
	if absf(fv - roundf(fv)) < 0.000001 and absf(fv) < 9007199254740992.0:
		return str(int(round(fv)))
	return "%.6f" % fv


static func _canonical_str(v: Variant) -> String:
	var t := typeof(v)
	match t:
		TYPE_NIL:
			return "null"
		TYPE_BOOL:
			return "true" if bool(v) else "false"
		TYPE_INT:
			return str(int(v))
		TYPE_FLOAT:
			return _fmt_canon_float(float(v))
		TYPE_STRING:
			return JSON.stringify(String(v))
		TYPE_ARRAY, TYPE_DICTIONARY:
			## S1-P0-11: Use C++ JSON.stringify(..., "", true) for deterministic sorted-key serialization,
			## then jump directly across '.' characters via C++ String.find() (zero PCRE2 RegEx scans or
			## RegExMatch allocations; Godot's JSON.stringify emits decimal '.' on all finite floats) to
			## normalize only out-of-string JSON floats for byte-exact parity across int/float round-trips.
			var raw := JSON.stringify(v, "", true)
			var pos := raw.find(".", 0)
			if pos < 0:
				return raw
			var n := raw.length()
			var has_bs := raw.find("\\", 0) != -1
			var has_double_bs := has_bs and (raw.find("\\\\", 0) != -1)
			var parts := PackedStringArray()
			var cursor := 0
			var in_str := false
			var scan_pos := 0
			while pos >= 0:
				var next_pos := raw.find(".", pos + 1)
				if pos > 0 and pos + 1 < n:
					var c_prev := raw.unicode_at(pos - 1)
					var c_next := raw.unicode_at(pos + 1)
					if c_prev >= 48 and c_prev <= 57 and c_next >= 48 and c_next <= 57:
						var num_start := pos - 1
						while num_start > 0:
							var cp := raw.unicode_at(num_start - 1)
							if cp >= 48 and cp <= 57:
								num_start -= 1
							else:
								break
						if num_start > 0 and raw.unicode_at(num_start - 1) == 45:
							num_start -= 1
						var ok_before := (num_start == 0)
						if not ok_before:
							var cb := raw.unicode_at(num_start - 1)
							ok_before = (cb == 58 or cb == 44 or cb == 91)
						if ok_before:
							var num_end := pos + 2
							while num_end < n:
								var cd := raw.unicode_at(num_end)
								if cd >= 48 and cd <= 57:
									num_end += 1
								else:
									break
							if num_end < n:
								var ce := raw.unicode_at(num_end)
								if ce == 101 or ce == 69:
									var ei := num_end + 1
									if ei < n and (raw.unicode_at(ei) == 43 or raw.unicode_at(ei) == 45):
										ei += 1
									var d0 := ei
									while ei < n and raw.unicode_at(ei) >= 48 and raw.unicode_at(ei) <= 57:
										ei += 1
									if ei > d0:
										num_end = ei
							var ok_after := (num_end == n)
							if not ok_after:
								var ca := raw.unicode_at(num_end)
								ok_after = (ca == 44 or ca == 93 or ca == 125)
							if ok_after:
								if not has_bs:
									if num_start > scan_pos and (raw.count("\"", scan_pos, num_start) & 1) == 1:
										in_str = not in_str
									scan_pos = num_end
								elif not has_double_bs:
									if num_start > scan_pos:
										var q_cnt := raw.count("\"", scan_pos, num_start) - raw.count("\\\"", scan_pos, num_start)
										if (q_cnt & 1) == 1:
											in_str = not in_str
									scan_pos = num_end
								else:
									while scan_pos < num_start:
										var q := raw.find("\"", scan_pos)
										if q == -1 or q >= num_start:
											scan_pos = num_start
											break
										var bs := 0
										var bi := q - 1
										while bi >= 0 and raw.unicode_at(bi) == 92:
											bs += 1
											bi -= 1
										if (bs & 1) == 0:
											in_str = not in_str
										scan_pos = q + 1
									scan_pos = num_end
								if not in_str:
									# Fast-path common ".0" whole floats (e.g. 75.0, 0.0) without to_float/sprintf
									var repl: String
									var int_len := pos - num_start
									if num_end == pos + 2 and c_next == 48 and int_len <= 15 and not (int_len == 2 and raw.unicode_at(num_start) == 45 and c_prev == 48):
										repl = raw.substr(num_start, int_len)
									else:
										var num_s := raw.substr(num_start, num_end - num_start)
										repl = _fmt_canon_float(num_s.to_float())
										if repl == num_s:
											pos = next_pos
											continue
									parts.append(raw.substr(cursor, num_start - cursor))
									parts.append(repl)
									cursor = num_end
				pos = next_pos
			if parts.is_empty():
				return raw
			parts.append(raw.substr(cursor))
			return "".join(parts)
		_:
			return JSON.stringify(str(v))


static func canonical_checksum(world_dict: Dictionary) -> String:
	return _canonical_str(world_dict).sha256_text()


static func build_envelope(world_dict: Dictionary, generation: int, version_num: int = CURRENT_VERSION) -> Dictionary:
	return {
		"schema": SCHEMA,
		"version": version_num,
		"saved_at_unix": int(Time.get_unix_time_from_system()),
		"generation": generation,
		"payload_checksum": canonical_checksum(world_dict),
		"world": world_dict,
	}


func parse_and_validate_envelope(env: Dictionary) -> Dictionary:
	var sc: String = String(env.get("schema", ""))
	if sc != SCHEMA:
		return {"ok": false, "reason": "foreign_schema", "found_schema": sc}
	var raw_ver: Variant = env.get("version", null)
	if not (raw_ver is int or (raw_ver is float and is_finite(float(raw_ver)) and float(raw_ver) == floor(float(raw_ver)) and absf(float(raw_ver)) <= 9007199254740992.0)):
		return {"ok": false, "reason": "unsupported_version", "version": raw_ver}
	var ver: int = int(raw_ver)
	if ver > CURRENT_VERSION:
		return {"ok": false, "reason": "future_version", "version": ver}
	if ver < MIN_SUPPORTED_VERSION:
		return {"ok": false, "reason": "unsupported_version", "version": ver}
	var world_v: Variant = env.get("world", null)
	if not (world_v is Dictionary):
		return {"ok": false, "reason": "missing_world"}
	var world_d: Dictionary = world_v as Dictionary
	var stored_cs: String = String(env.get("payload_checksum", ""))
	if stored_cs.is_empty():
		return {"ok": false, "reason": "missing_checksum"}
	var raw_gen: Variant = env.get("generation", null)
	if not (raw_gen is int or raw_gen is float):
		return {"ok": false, "reason": "invalid_generation"}
	var gen_f: float = float(raw_gen)
	if not is_finite(gen_f) or gen_f < 1.0 or gen_f != floor(gen_f) or gen_f > 9007199254740992.0:
		return {"ok": false, "reason": "invalid_generation"}
	var gen_v: int = int(gen_f)
	var actual_cs: String = canonical_checksum(world_d)
	if actual_cs != stored_cs:
		return {"ok": false, "reason": "checksum_mismatch"}
	return {
		"ok": true,
		"version": ver,
		"generation": gen_v,
		"saved_at_unix": int(env.get("saved_at_unix", 0)),
		"world": world_d,
		"envelope": env,
	}


func _parse_and_validate_bytes(raw_bytes: PackedByteArray) -> Dictionary:
	if raw_bytes.is_empty():
		return {"ok": false, "reason": "empty_file"}
	var raw_txt: String = raw_bytes.get_string_from_utf8()
	if raw_txt.strip_edges().is_empty():
		return {"ok": false, "reason": "empty_file"}
	var parser := JSON.new()
	if parser.parse(raw_txt) != OK or not (parser.data is Dictionary):
		return {"ok": false, "reason": "corrupt_json"}
	return parse_and_validate_envelope(parser.data as Dictionary)


func parse_and_validate_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"ok": false, "reason": "missing"}
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {"ok": false, "reason": "open_failed"}
	var raw_bytes: PackedByteArray = f.get_buffer(f.get_length())
	f.close()
	return _parse_and_validate_bytes(raw_bytes)


func run_migrations(world_dict: Dictionary, from_version: int) -> Dictionary:
	var cur_ver: int = from_version
	var cur_world: Dictionary = world_dict.duplicate(true)
	while cur_ver < CURRENT_VERSION:
		if not migrations.has(cur_ver):
			return {"ok": false, "reason": "missing_migration_step", "from_version": cur_ver}
		var fn: Callable = migrations[cur_ver]
		var next_v: Variant = fn.call(cur_world)
		if not (next_v is Dictionary):
			return {"ok": false, "reason": "migration_failed", "from_version": cur_ver}
		var next_d := next_v as Dictionary
		if next_d.has("__migration_error__"):
			var err_out := {
				"ok": false,
				"reason": String(next_d["__migration_error__"]),
				"from_version": cur_ver,
			}
			if next_d.has("module"):
				err_out["module"] = String(next_d["module"])
			return err_out
		cur_world = next_d
		cur_ver += 1
	return {"ok": true, "version": cur_ver, "world": cur_world}


func open_slot(slot_name: String) -> Dictionary:
	## Follows Astra's zero-overwrite load decision table strictly:
	##   - Primary valid -> normal writable open
	##   - Primary corrupt/missing & backup valid -> read-only recovery (NEVER overwrites corrupt primary!)
	##   - Both corrupt / future version / foreign schema -> refuse load & lock writes
	##   - Both missing -> ok=true, is_new=true
	_ensure_legacy_user_dir_migrated()
	var slot_key := _sanitize_slot(slot_name)
	var p_path := primary_path(slot_name)
	var b_path := backup_path(slot_name)
	var p_exists := FileAccess.file_exists(p_path)
	var b_exists := FileAccess.file_exists(b_path)

	if not p_exists and not b_exists:
		_slot_primary_cache.erase(slot_key)
		return {"ok": true, "is_new": true, "read_only": false, "generation": 0, "world": {}}

	var p_bytes := FileAccess.get_file_as_bytes(p_path) if p_exists else PackedByteArray()
	var p_res: Dictionary = _parse_and_validate_bytes(p_bytes) if p_exists else {"ok": false, "reason": "missing"}
	var p_mig_err_mod := ""
	if bool(p_res.get("ok", false)):
		var mig: Dictionary = run_migrations(p_res["world"] as Dictionary, int(p_res["version"]))
		if bool(mig.get("ok", false)):
			_slot_primary_cache[slot_key] = {
				"gen": int(p_res["generation"]),
				"size": p_bytes.size(),
				"raw_sha256": _sha256_bytes(p_bytes),
			}
			return {
				"ok": true,
				"is_new": false,
				"read_only": false,
				"recovered_from_backup": false,
				"migrated_from": int(p_res["version"]),
				"generation": int(p_res["generation"]),
				"saved_at_unix": int(p_res.get("saved_at_unix", 0)),
				"world": mig["world"],
			}
		p_mig_err_mod = String(mig.get("module", ""))
		p_res = {"ok": false, "reason": String(mig.get("reason", "migration_failed"))}
	_slot_primary_cache.erase(slot_key)

	var p_reason: String = String(p_res.get("reason", "corrupt"))
	if p_reason in ["future_version", "foreign_schema", "unsupported_version"]:
		return {"ok": false, "read_only": true, "reason": p_reason, "detail": p_res}

	# Primary is missing or corrupt (including failed migration): inspect backup in strict READ-ONLY mode!
	if b_exists:
		var b_res: Dictionary = parse_and_validate_file(b_path)
		if bool(b_res.get("ok", false)):
			var mig_b: Dictionary = run_migrations(b_res["world"] as Dictionary, int(b_res["version"]))
			if bool(mig_b.get("ok", false)):
				return {
					"ok": true,
					"is_new": false,
					"read_only": true,
					"recovered_from_backup": true,
					"primary_error": p_reason,
					"generation": int(b_res["generation"]),
					"saved_at_unix": int(b_res.get("saved_at_unix", 0)),
					"world": mig_b["world"],
				}

	var fail_res := {
		"ok": false,
		"read_only": true,
		"reason": p_reason,
		"backup_checked": b_exists,
	}
	if not p_mig_err_mod.is_empty():
		fail_res["module"] = p_mig_err_mod
	return fail_res


static func _slot_owner_alive(pid: int) -> bool:
	if pid == OS.get_process_id():
		return true
	if OS.get_name() in ["macOS", "Linux"]:
		# On Unix OS.is_process_running can only inspect children of this game.
		# ps returns 1 for an absent PID. Fail closed if the query cannot run.
		return OS.execute("/bin/ps", ["-p", str(pid), "-o", "pid="]) != 1
	if OS.get_name() == "Windows":
		return OS.is_process_running(pid)
	return true


# Hold one native slot lock across validation, backup, replacement and readback.
# Keep it outside the slot so deleting an unstarted draft cannot release it early.
func _with_slot_lock(slot_name: String, operation: Callable) -> Dictionary:
	if OS.has_feature("web"):
		return operation.call()
	var root := ProjectSettings.globalize_path(root_dir)
	if DirAccess.make_dir_recursive_absolute(root) != OK:
		return {"ok": false, "reason": "mkdir_failed"}
	var lock := root.path_join(".write-" + _sanitize_slot(slot_name))
	var busy := {"ok": false, "status": "rolled_back", "reason": "slot_busy"}
	if DirAccess.make_dir_absolute(lock) != OK:
		# Only reclaim a marker whose owning process has exited. A concurrent
		# contender must remove that exact marker before it can replace the lock.
		var parent := DirAccess.open(root)
		if parent == null or parent.is_link(lock.get_file()) or not DirAccess.dir_exists_absolute(lock):
			return busy
		var owners := DirAccess.get_files_at(lock)
		if owners.size() != 1 or not owners[0].is_valid_int() or int(owners[0]) <= 0:
			return busy
		if _slot_owner_alive(int(owners[0])) or DirAccess.remove_absolute(lock.path_join(owners[0])) != OK:
			return busy
		if DirAccess.remove_absolute(lock) != OK or DirAccess.make_dir_absolute(lock) != OK:
			return busy
	var owner := lock.path_join(str(OS.get_process_id()))
	var marker := FileAccess.open(owner, FileAccess.WRITE)
	if marker == null:
		DirAccess.remove_absolute(lock)
		return busy
	marker.close()
	var result: Dictionary = operation.call()
	DirAccess.remove_absolute(owner)
	DirAccess.remove_absolute(lock)
	return result


func save_slot_atomic(slot_name: String, world_dict: Dictionary, next_generation: int, expected_prev_generation: int = -1) -> Dictionary:
	return _with_slot_lock(slot_name, _save_slot_locked.bind(slot_name, world_dict, next_generation, expected_prev_generation))


func _save_slot_locked(slot_name: String, world_dict: Dictionary, next_generation: int, expected_prev_generation: int) -> Dictionary:
	var dir_p := slot_dir(slot_name)
	var mk_err := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir_p))
	if mk_err != OK:
		return {"ok": false, "status": "rolled_back", "reason": "mkdir_failed"}

	var slot_key := _sanitize_slot(slot_name)
	var p_path := primary_path(slot_name)
	var b_path := backup_path(slot_name)
	var t_path := temp_path(slot_name)

	# P0-02 Runtime primary protection: NEVER overwrite a missing/corrupted/diverged primary on disk!
	# S1-P0-11: Cache (slot -> {gen, size, raw_sha256}) so steady-state commits skip redundant disk reads & JSON re-parses.
	var p_exists := FileAccess.file_exists(p_path)
	var old_bytes := PackedByteArray()
	if expected_prev_generation > 0 and not p_exists:
		_slot_primary_cache.erase(slot_key)
		return {"ok": false, "status": "rolled_back", "reason": "primary_missing_on_disk_refuse_overwrite"}
	if p_exists:
		if expected_prev_generation == 0:
			return {"ok": false, "status": "rolled_back", "reason": "unexpected_existing_primary_on_new_slot"}
		old_bytes = FileAccess.get_file_as_bytes(p_path)
		var old_sha := _sha256_bytes(old_bytes)
		var cached_v: Variant = _slot_primary_cache.get(slot_key, null)
		var cache_hit := (
			cached_v is Dictionary
			and not old_bytes.is_empty()
			and int((cached_v as Dictionary).get("size", -1)) == old_bytes.size()
			and String((cached_v as Dictionary).get("raw_sha256", "")) == old_sha
		)
		if cache_hit:
			var cached_gen := int((cached_v as Dictionary).get("gen", -1))
			if expected_prev_generation > 0 and cached_gen != expected_prev_generation:
				return {"ok": false, "status": "rolled_back", "reason": "primary_generation_mismatch_on_disk"}
		else:
			var old_chk: Dictionary = _parse_and_validate_bytes(old_bytes)
			if not bool(old_chk.get("ok", false)):
				_slot_primary_cache.erase(slot_key)
				return {"ok": false, "status": "rolled_back", "reason": "primary_corrupted_on_disk_refuse_overwrite", "primary_error": String(old_chk.get("reason", "corrupt"))}
			var actual_gen := int(old_chk.get("generation", -1))
			if expected_prev_generation > 0 and actual_gen != expected_prev_generation:
				return {"ok": false, "status": "rolled_back", "reason": "primary_generation_mismatch_on_disk"}
			if expected_prev_generation > 0 and cached_v is Dictionary and cached_v.get("gen") == expected_prev_generation:
				return {"ok": false, "status": "rolled_back", "reason": "primary_changed_on_disk"}
			_slot_primary_cache[slot_key] = {"gen": actual_gen, "size": old_bytes.size(), "raw_sha256": old_sha}
			if old_bytes.is_empty():
				return {"ok": false, "status": "rolled_back", "reason": "backup_read_failed"}

	# S1-P0-02 & S1-P0-11: Serialize canonical world once, embed directly in envelope JSON, and verify .tmp by exact bytes BEFORE touching .bak!
	var saved_at := int(Time.get_unix_time_from_system())
	var world_canonical := _canonical_str(world_dict)
	var expected_cs := world_canonical.sha256_text()
	var encoded := "{\"generation\":%d,\"payload_checksum\":\"%s\",\"saved_at_unix\":%d,\"schema\":\"%s\",\"version\":%d,\"world\":%s}" % [
		next_generation,
		expected_cs,
		saved_at,
		SCHEMA,
		CURRENT_VERSION,
		world_canonical,
	]
	var expected_bytes: PackedByteArray = encoded.to_utf8_buffer()
	var abs_t := ProjectSettings.globalize_path(t_path)
	var abs_p := ProjectSettings.globalize_path(p_path)

	var tf: FileAccess = FileAccess.open(t_path, FileAccess.WRITE)
	if tf == null:
		return {"ok": false, "status": "rolled_back", "reason": "tmp_open_failed"}
	tf.store_buffer(expected_bytes)
	var tf_err := tf.get_error()
	tf.flush()
	tf.close()

	# Pre-rename verification of .tmp file via exact byte equality (0 JSON re-parse!)
	var tmp_bytes: PackedByteArray = FileAccess.get_file_as_bytes(t_path)
	if _test_fail_before_rename or tf_err != OK or tmp_bytes != expected_bytes:
		DirAccess.remove_absolute(abs_t)
		return {"ok": false, "status": "rolled_back", "reason": "tmp_verify_failed"}

	# S1-P0-02: Atomically rotate backup via .bak.tmp -> flush -> byte-verify -> rename (.bak is never truncated in-place!)
	if p_exists:
		var b_tmp_path := "%s.tmp" % b_path
		var abs_b_tmp := ProjectSettings.globalize_path(b_tmp_path)
		var abs_b := ProjectSettings.globalize_path(b_path)
		var btf: FileAccess = FileAccess.open(b_tmp_path, FileAccess.WRITE)
		if btf == null:
			DirAccess.remove_absolute(abs_t)
			return {"ok": false, "status": "rolled_back", "reason": "backup_open_failed"}
		btf.store_buffer(old_bytes)
		var btf_err := btf.get_error()
		btf.flush()
		btf.close()
		var bak_tmp_bytes: PackedByteArray = FileAccess.get_file_as_bytes(b_tmp_path)
		if btf_err != OK or bak_tmp_bytes != old_bytes:
			DirAccess.remove_absolute(abs_b_tmp)
			DirAccess.remove_absolute(abs_t)
			return {"ok": false, "status": "rolled_back", "reason": "backup_verify_failed"}
		var ren_bak := _atomic_replace_file(abs_b_tmp, abs_b)
		if ren_bak != OK:
			DirAccess.remove_absolute(abs_b_tmp)
			DirAccess.remove_absolute(abs_t)
			return {"ok": false, "status": "rolled_back", "reason": "backup_rename_failed", "err": ren_bak}

	var ren_err := _atomic_replace_file(abs_t, abs_p)
	if ren_err != OK:
		DirAccess.remove_absolute(abs_t)
		return {"ok": false, "status": "rolled_back", "reason": "rename_failed", "err": ren_err}

	# Post-rename readback confirmation via exact byte equality (0 JSON re-parse -> else commit_unknown!)
	var rb_bytes: PackedByteArray = FileAccess.get_file_as_bytes(p_path)
	if _test_fail_after_rename_readback or rb_bytes != expected_bytes:
		_slot_primary_cache.erase(slot_key)
		return {"ok": false, "status": "commit_unknown", "reason": "readback_failed_after_replace"}

	_slot_primary_cache[slot_key] = {
		"gen": next_generation,
		"size": expected_bytes.size(),
		"raw_sha256": _sha256_bytes(expected_bytes),
	}
	sync_web_idbfs("save_slot")
	return {"ok": true, "status": "committed", "generation": next_generation, "saved_at_unix": saved_at, "path": p_path}


static func sync_web_idbfs(reason: String = "") -> void:
	## Flushes Emscripten MEMFS -> IndexedDB on Godot Web exports (no-op on desktop/headless).
	if not OS.has_feature("web"):
		return
	var reason_js := JSON.stringify(reason)
	JavaScriptBridge.eval("""
		(function(rsn){
			try {
				if (typeof window._mvPersistSave === 'function') {
					window._mvPersistSave(rsn);
					return;
				}
				if (typeof window._mvSyncIdbfs === 'function') {
					window._mvSyncIdbfs(rsn);
					return;
				}
				var fs = (window.Module && window.Module.FS) || window.FS || (typeof FS !== 'undefined' ? FS : null);
				if (fs && typeof fs.syncfs === 'function') {
					if (window._mvFallbackSyncing) {
						window._mvFallbackQueued = true;
						return;
					}
					var runFallback = function() {
						window._mvFallbackSyncing = true;
						try {
							fs.syncfs(false, function(_err){
								if (window._mvFallbackQueued) {
									window._mvFallbackQueued = false;
									runFallback();
								} else {
									window._mvFallbackSyncing = false;
								}
							});
						} catch (_e2) {
							window._mvFallbackSyncing = false;
							window._mvFallbackQueued = false;
						}
					};
					runFallback();
				}
			} catch (_e) {
				window._mvFallbackSyncing = false;
				window._mvFallbackQueued = false;
			}
		})(%s);
	""" % reason_js, true)


func create_recovery_copy(source_slot: String, world_dict: Dictionary, recovery_id: String = "") -> Dictionary:
	var rid := recovery_id if not recovery_id.is_empty() else ("%s_%d" % [_sanitize_slot(source_slot), int(Time.get_unix_time_from_system())])
	var rec_store: Variant = get_script().new(recovery_dir, recovery_dir)
	return rec_store.save_slot_atomic(rid, world_dict, 1)


func index_path() -> String:
	return "%s/%s" % [root_dir, INDEX_FILENAME]


func default_export_dir() -> String:
	if root_dir == DEFAULT_ROOT_DIR:
		return "user://save_exports"
	return "%s/_exports" % root_dir


func read_index() -> Dictionary:
	var p := index_path()
	if not FileAccess.file_exists(p):
		return {"last_active_slot": "", "slot_order": []}
	var raw := FileAccess.get_file_as_string(p)
	if raw.strip_edges().is_empty():
		return {"last_active_slot": "", "slot_order": []}
	var parser := JSON.new()
	var perr := parser.parse(raw)
	if perr != OK or not (parser.data is Dictionary):
		push_error("IsleSave: corrupt save index JSON %s (line %d): %s" % [p, parser.get_error_line(), parser.get_error_message()])
		return {"last_active_slot": "", "slot_order": []}
	var d := parser.data as Dictionary
	var last_s := String(d.get("last_active_slot", "")).strip_edges().to_lower()
	if not last_s.is_empty() and _sanitize_slot(last_s) != last_s:
		last_s = ""
	var ord_out: Array[String] = []
	var ord_v: Variant = d.get("slot_order", [])
	if ord_v is Array:
		for item in (ord_v as Array):
			var cs := String(item).strip_edges().to_lower()
			if not cs.is_empty() and _sanitize_slot(cs) == cs and not ord_out.has(cs):
				ord_out.append(cs)
	return {"last_active_slot": last_s, "slot_order": ord_out}


func write_index(data: Dictionary) -> bool:
	var mk_err := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(root_dir))
	if mk_err != OK:
		return false
	var p := index_path()
	var tmp := "%s.tmp" % p
	var payload := {
		"last_active_slot": String(data.get("last_active_slot", "")).strip_edges().to_lower(),
		"slot_order": data.get("slot_order", []),
		"updated_at_unix": int(Time.get_unix_time_from_system()),
	}
	var expected_bytes := JSON.stringify(payload, "\t", true).to_utf8_buffer()
	var abs_tmp := ProjectSettings.globalize_path(tmp)
	var abs_p := ProjectSettings.globalize_path(p)
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return false
	f.store_buffer(expected_bytes)
	var w_err := f.get_error()
	f.flush()
	f.close()
	if w_err != OK or FileAccess.get_file_as_bytes(tmp) != expected_bytes:
		DirAccess.remove_absolute(abs_tmp)
		return false
	var rn_err := _atomic_replace_file(abs_tmp, abs_p)
	if rn_err != OK:
		DirAccess.remove_absolute(abs_tmp)
		return false
	sync_web_idbfs("save_index")
	return true


func get_last_active_slot() -> String:
	var idx := read_index()
	var s := String(idx.get("last_active_slot", ""))
	if s.is_empty() or not slot_exists(s):
		return ""
	return s


func set_last_active_slot(slot_name: String) -> void:
	var clean := slot_name.strip_edges().to_lower()
	if not clean.is_empty():
		clean = _sanitize_slot(clean)
	var idx := read_index()
	idx["last_active_slot"] = clean
	var ord: Array = (idx.get("slot_order", []) as Array).duplicate()
	if not clean.is_empty() and not ord.has(clean):
		ord.append(clean)
	idx["slot_order"] = ord
	write_index(idx)


func slot_exists(slot_name: String) -> bool:
	_ensure_legacy_user_dir_migrated()
	var clean := slot_name.strip_edges().to_lower()
	if clean.is_empty() or _sanitize_slot(clean) != clean:
		return false
	return FileAccess.file_exists(primary_path(clean)) or FileAccess.file_exists(backup_path(clean))


func alloc_new_slot_id(prefix: String = "homestead") -> String:
	for fixed_id in FIXED_SLOT_IDS:
		if not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(slot_dir(fixed_id))):
			return fixed_id
	return ""


static func _season_for_unix_and_hemi(unix_sec: int, hemi: String) -> String:
	var ts := unix_sec if unix_sec > 0 else int(Time.get_unix_time_from_system())
	var dt := Time.get_datetime_dict_from_unix_time(ts)
	var m := clampi(int(dt.get("month", 6)), 1, 12)
	var south := (hemi == "south")
	if m in [3, 4, 5]:
		return "autumn" if south else "spring"
	if m in [6, 7, 8]:
		return "winter" if south else "summer"
	if m in [9, 10, 11]:
		return "spring" if south else "autumn"
	return "summer" if south else "winter"


static func _is_valid_resident_char_id(cid: String) -> bool:
	if cid.is_empty() or cid.length() > 64:
		return false
	for idx in range(cid.length()):
		var ch := cid.unicode_at(idx)
		var is_lo := ch >= 97 and ch <= 122
		var is_dig := ch >= 48 and ch <= 57
		if not (is_lo or is_dig or ch == 95 or ch == 45):
			return false
	return true


static func summarize_world_dict(world_d: Dictionary, saved_at_unix: int = 0) -> Dictionary:
	var mods: Dictionary = world_d.get("modules", {}) as Dictionary if (world_d.get("modules") is Dictionary) else {}
	var ob: Dictionary = mods.get("onboarding", {}) as Dictionary if (mods.get("onboarding") is Dictionary) else {}
	var tm: Dictionary = mods.get("tile_map", {}) as Dictionary if (mods.get("tile_map") is Dictionary) else {}
	var res_m: Dictionary = mods.get("residents", {}) as Dictionary if (mods.get("residents") is Dictionary) else {}
	var res_by: Dictionary = res_m.get("by_id", {}) as Dictionary if (res_m.get("by_id") is Dictionary) else {}
	var clover_m: Dictionary = res_by.get("clover", {}) as Dictionary if (res_by.get("clover") is Dictionary) else {}
	var homes_m: Dictionary = mods.get("homes", {}) as Dictionary if (mods.get("homes") is Dictionary) else {}
	var homes_by: Dictionary = homes_m.get("by_id", {}) as Dictionary if (homes_m.get("by_id") is Dictionary) else {}
	var hero_home_entry: Dictionary = homes_by.get("home_clover", {}) as Dictionary if (homes_by.get("home_clover") is Dictionary) else {}

	var wl: Dictionary = clover_m.get("wallet", {}) as Dictionary if (clover_m.get("wallet") is Dictionary and not (clover_m.get("wallet") as Dictionary).is_empty()) else (mods.get("wallet", {}) as Dictionary if (mods.get("wallet") is Dictionary) else {})
	var ck: Dictionary = mods.get("clock", {}) as Dictionary if (mods.get("clock") is Dictionary) else {}
	var nm: Dictionary = mods.get("nook_miles", {}) as Dictionary if (mods.get("nook_miles") is Dictionary) else {}
	var hm: Dictionary = hero_home_entry.get("home", {}) as Dictionary if (hero_home_entry.get("home") is Dictionary and not (hero_home_entry.get("home") as Dictionary).is_empty()) else (mods.get("home", {}) as Dictionary if (mods.get("home") is Dictionary) else {})
	var cl: Dictionary = clover_m.get("closet", {}) as Dictionary if (clover_m.get("closet") is Dictionary and not (clover_m.get("closet") as Dictionary).is_empty()) else (mods.get("closet", {}) as Dictionary if (mods.get("closet") is Dictionary) else {})
	var ds: Dictionary = mods.get("designs", {}) as Dictionary if (mods.get("designs") is Dictionary) else {}
	var ug: Dictionary = mods.get("ugc_registry", {}) as Dictionary if (mods.get("ugc_registry") is Dictionary) else {}
	var vl: Dictionary = mods.get("villagers", {}) as Dictionary if (mods.get("villagers") is Dictionary) else {}

	var phase := String(ob.get("phase", "checkin")).strip_edges()
	if phase.is_empty():
		phase = "checkin"
	var player_name := String(ob.get("player_name", "麦麦")).strip_edges()
	if player_name.is_empty():
		player_name = "麦麦"
	var island_name := String(ob.get("island_name", String(tm.get("island_name", "MaiValley")))).strip_edges()
	if island_name.is_empty():
		island_name = "MaiValley"
	var landmarks: Dictionary = tm.get("landmarks", {}) as Dictionary if (tm.get("landmarks") is Dictionary) else {}
	var is_lake := (String(landmarks.get("region", "")) == "lake")
	var layout_id := int(tm.get("layout_id", int(ob.get("layout_index", 0))))
	var hemi := "south" if String(ck.get("hemisphere", String(ob.get("hemisphere", "north")))) == "south" else "north"
	var pocket_bells := maxi(0, int(wl.get("pocket_bells", 0)))
	var abd_bells := maxi(0, int(wl.get("abd_bells", 0)))
	var total_bells := pocket_bells + abd_bells
	var miles := maxi(0, int(wl.get("miles", 0)))
	var nm_stats: Dictionary = nm.get("stats", {}) as Dictionary if (nm.get("stats") is Dictionary) else {}
	var days_visited := maxi(0, int(nm_stats.get("days_visited", 0)))
	var days_elapsed := maxi(0, int(ck.get("days_elapsed", 0)))
	# IsleClock.days_elapsed is already 1-based on Day 1 (`1`), so never add +1 again on active saves.
	var days_played := 0 if phase == "checkin" else maxi(1, maxi(days_visited, days_elapsed))
	var home_stage := maxi(0, int(hm.get("stage", 0)))
	var local_sec := int(ck.get("last_seen_local_sec", saved_at_unix))
	var season_id := _season_for_unix_and_hemi(local_sec if local_sec > 0 else saved_at_unix, hemi)
	var ugc_defs: Dictionary = ug.get("defs", {}) as Dictionary if (ug.get("defs") is Dictionary) else {}
	var p_rec: Dictionary = (ob.get("player_recipe", {}) as Dictionary).duplicate(true) if (ob.get("player_recipe") is Dictionary) else {}
	var gen_params: Dictionary = (landmarks.get("gen_params", {}) as Dictionary).duplicate(true) if (landmarks.get("gen_params") is Dictionary) else {}
	var partner_preset := String(vl.get("partner_preset", String(ob.get("partner_preset", ""))))
	var partner_name := String(vl.get("manager_name", "")).strip_edges()
	var preview_residents: Array[Dictionary] = []
	if phase != "checkin":
		preview_residents.append({
			"char_id": "clover",
			"role": "hero",
			"display_name": player_name,
			"preset": String(ob.get("player_preset", "clover")),
			"recipe": p_rec.duplicate(true),
			"closet": cl.duplicate(true),
		})
		var vl_roster: Dictionary = vl.get("roster", {}) as Dictionary if (vl.get("roster") is Dictionary) else {}
		var has_partner := (
			res_by.has("starter_uchi")
			or bool(vl.get("manager_only", false))
			or vl_roster.has("starter_uchi")
		)
		if has_partner:
			var p_entry: Dictionary = res_by.get("starter_uchi", {}) as Dictionary if (res_by.get("starter_uchi") is Dictionary) else {}
			var p_cl: Dictionary = p_entry.get("closet", {}) as Dictionary if (p_entry.get("closet") is Dictionary) else {}
			var mgr_rec: Dictionary = (vl.get("manager_recipe", {}) as Dictionary).duplicate(true) if (vl.get("manager_recipe") is Dictionary) else {}
			preview_residents.append({
				"char_id": "starter_uchi",
				"role": "manager",
				"display_name": partner_name if not partner_name.is_empty() else "搭档",
				"preset": partner_preset,
				"recipe": mgr_rec,
				"closet": p_cl.duplicate(true),
			})
		var res_order: Array = res_m.get("order", []) as Array if (res_m.get("order") is Array) else []
		var seen_extra: Dictionary = {"clover": true, "starter_uchi": true}
		for cid_v in res_order:
			if preview_residents.size() >= 8:
				break
			if not (cid_v is String):
				continue
			var cid := String(cid_v)
			if not _is_valid_resident_char_id(cid) or seen_extra.has(cid):
				continue
			seen_extra[cid] = true
			var r_ent_v: Variant = res_by.get(cid, null)
			if not (r_ent_v is Dictionary):
				continue
			var r_ent := r_ent_v as Dictionary
			var r_rec: Dictionary = (r_ent.get("recipe", {}) as Dictionary).duplicate(true) if (r_ent.get("recipe") is Dictionary) else {}
			var r_cl: Dictionary = (r_ent.get("closet", {}) as Dictionary).duplicate(true) if (r_ent.get("closet") is Dictionary) else {}
			preview_residents.append({
				"char_id": cid,
				"role": String(r_ent.get("role", "resident")),
				"display_name": String(r_ent.get("display_name", cid)).strip_edges(),
				"preset": String(r_ent.get("preset", "")),
				"recipe": r_rec,
				"closet": r_cl,
			})

	return {
		"phase": phase,
		"player_name": player_name,
		"player_preset": String(ob.get("player_preset", "clover")),
		"partner_preset": partner_preset,
		"partner_name": partner_name,
		"player_recipe": p_rec,
		"closet": cl.duplicate(true),
		"designs": ds.duplicate(true),
		"preview_residents": preview_residents,
		"gen_params": gen_params,
		"island_name": island_name,
		"is_lake": is_lake,
		"layout_id": layout_id,
		"hemisphere": hemi,
		"season_id": season_id,
		"pocket_bells": pocket_bells,
		"abd_bells": abd_bells,
		"total_bells": total_bells,
		"miles": miles,
		"days_played": days_played,
		"home_stage": home_stage,
		"arrival_date": String(ob.get("arrival_date", "")),
		"ugc_count": ugc_defs.size(),
		"world_seed": int(world_d.get("world_seed", 20260501)),
		"world_revision": int(world_d.get("world_revision", 0)),
	}


func _web_unconfirmed_key(slot_name: String) -> String:
	var clean := slot_name.strip_edges().to_lower()
	if clean.is_empty() or _sanitize_slot(clean) != clean:
		return ""
	return ProjectSettings.globalize_path(slot_dir(clean)).trim_suffix("/")


func mark_slot_web_unconfirmed(slot_name: String, origin: String, source_slot: String = "") -> int:
	var k := _web_unconfirmed_key(slot_name)
	if k.is_empty():
		return -1
	_web_unconfirmed_token_seq += 1
	var tok := _web_unconfirmed_token_seq
	_web_unconfirmed_slots[k] = {
		"slot_id": slot_name.strip_edges().to_lower(),
		"origin": origin.strip_edges(),
		"source_slot": source_slot.strip_edges().to_lower(),
		"token": tok,
	}
	return tok


func rebind_slot_web_unconfirmed_token(slot_name: String) -> int:
	var k := _web_unconfirmed_key(slot_name)
	if k.is_empty() or not _web_unconfirmed_slots.has(k):
		return -1
	_web_unconfirmed_token_seq += 1
	var tok := _web_unconfirmed_token_seq
	var meta: Dictionary = (_web_unconfirmed_slots[k] as Dictionary).duplicate()
	meta["token"] = tok
	_web_unconfirmed_slots[k] = meta
	return tok


func is_slot_web_unconfirmed(slot_name: String) -> bool:
	var k := _web_unconfirmed_key(slot_name)
	return not k.is_empty() and _web_unconfirmed_slots.has(k)


func clear_slot_web_unconfirmed(slot_name: String) -> void:
	var k := _web_unconfirmed_key(slot_name)
	if not k.is_empty():
		_web_unconfirmed_slots.erase(k)


func confirm_slot_web_persisted(slot_name: String, expected_token: int = -1, update_last_active: bool = true) -> bool:
	var clean := slot_name.strip_edges().to_lower()
	var k := _web_unconfirmed_key(clean)
	if k.is_empty() or not _web_unconfirmed_slots.has(k):
		return false
	var meta: Dictionary = _web_unconfirmed_slots[k] as Dictionary
	var cur_tok := int(meta.get("token", -1))
	if expected_token > 0 and cur_tok != expected_token:
		return false
	_web_unconfirmed_slots.erase(k)
	if _sanitize_slot(clean) != clean or not slot_exists(clean):
		return false
	if update_last_active:
		set_last_active_slot(clean)
	else:
		var cur_last := get_last_active_slot()
		if cur_last.is_empty() or not slot_exists(cur_last) or is_slot_web_unconfirmed(cur_last):
			set_last_active_slot(clean)
	sync_web_idbfs("confirm_slot")
	return true


static func register_web_persist_observer(ui_root_id: int) -> void:
	if ui_root_id == 0:
		return
	if not _static_web_observer_ui_ids.has(ui_root_id):
		_static_web_observer_ui_ids.append(ui_root_id)


static func unregister_web_persist_observer(ui_root_id: int) -> void:
	_static_web_observer_ui_ids.erase(ui_root_id)


static func register_static_web_persist_op(spec: Dictionary, use_real_web_bridge: bool = false, force_missing_bridge: bool = false) -> int:
	_static_web_persist_seq += 1
	var op_id := _static_web_persist_seq
	var entry: Dictionary = {
		"id": op_id,
		"root_dir": String(spec.get("root_dir", DEFAULT_ROOT_DIR)),
		"recovery_dir": String(spec.get("recovery_dir", DEFAULT_RECOVERY_DIR)),
		"storage_slot_id": String(spec.get("storage_slot_id", "")),
		"write_token": int(spec.get("write_token", -1)),
		"has_storage_confirm": bool(spec.get("has_storage_confirm", false)),
		"modal_id": int(spec.get("modal_id", 0)),
		"open_gen": int(spec.get("open_gen", -1)),
		"cue": String(spec.get("cue", "cart_write_seal")),
		"reason": String(spec.get("reason", "save")),
		"ok_msg": String(spec.get("ok_msg", "")),
		"fail_msg": String(spec.get("fail_msg", "浏览器保存失败，请重试")),
		"on_ok": spec.get("on_ok", Callable()),
		"on_err": spec.get("on_err", Callable()),
		"js_cb": null,
	}
	_static_web_persist_ops[op_id] = entry
	if use_real_web_bridge or force_missing_bridge:
		var win: Variant = JavaScriptBridge.get_interface("window") if (use_real_web_bridge and OS.has_feature("web")) else null
		var has_bridge := (not force_missing_bridge) and win != null and bool(JavaScriptBridge.eval("typeof window._mvSyncIdbfs === 'function'", true))
		if has_bridge:
			var cb := JavaScriptBridge.create_callback(func(args: Array) -> void:
				var ok_v := (not args.is_empty()) and bool(args[0])
				var err_s := String(args[1]) if args.size() >= 2 and args[1] != null else ""
				_settle_static_web_persist_op(op_id, ok_v, err_s)
			)
			entry["js_cb"] = cb
			win._mvSyncIdbfs(String(entry["reason"]), cb)
		else:
			_settle_static_web_persist_op.call_deferred(op_id, false, "idbfs_bridge_unavailable")
	return op_id


static func detach_modal_from_pending_web_ops(modal_id: int) -> void:
	if modal_id == 0:
		return
	for k in _static_web_persist_ops.keys():
		var entry: Dictionary = _static_web_persist_ops[k] as Dictionary
		if int(entry.get("modal_id", 0)) == modal_id:
			entry["modal_id"] = 0
			entry["on_ok"] = Callable()
			entry["on_err"] = Callable()


static func has_pending_web_persist_ops(modal_id: int = 0) -> bool:
	if modal_id == 0:
		return not _static_web_persist_ops.is_empty()
	for k in _static_web_persist_ops.keys():
		var entry: Dictionary = _static_web_persist_ops[k] as Dictionary
		if int(entry.get("modal_id", 0)) == modal_id:
			return true
	return false


static func get_last_pending_web_persist_op_id(modal_id: int = 0) -> int:
	var best := -1
	for k in _static_web_persist_ops.keys():
		var oid := int(k)
		var entry: Dictionary = _static_web_persist_ops[k] as Dictionary
		if modal_id != 0 and int(entry.get("modal_id", 0)) != modal_id:
			continue
		if oid > best:
			best = oid
	return best


static func clear_pending_web_persist_ops_for_test(modal_id: int = 0) -> void:
	var rm_ids: Array[int] = []
	for k in _static_web_persist_ops.keys():
		var entry: Dictionary = _static_web_persist_ops[k] as Dictionary
		if modal_id != 0 and int(entry.get("modal_id", 0)) != modal_id:
			continue
		entry["js_cb"] = null
		entry["on_ok"] = Callable()
		entry["on_err"] = Callable()
		rm_ids.append(int(k))
	for oid in rm_ids:
		_static_web_persist_ops.erase(oid)


static func resolve_next_web_persist_for_test(ok: bool, err_msg: String = "", target_op_id: int = -1, modal_id: int = 0) -> bool:
	if target_op_id > 0:
		return _settle_static_web_persist_op(target_op_id, ok, err_msg)
	var oldest := -1
	for k in _static_web_persist_ops.keys():
		var oid := int(k)
		var entry: Dictionary = _static_web_persist_ops[k] as Dictionary
		if modal_id != 0 and int(entry.get("modal_id", 0)) != modal_id:
			continue
		if oldest < 0 or oid < oldest:
			oldest = oid
	if oldest < 0:
		return false
	return _settle_static_web_persist_op(oldest, ok, err_msg)


static func _notify_web_persist_observers(p_root_dir: String, slot_id: String) -> void:
	var alive: Array[int] = []
	for uid in _static_web_observer_ui_ids:
		var obj: Object = instance_from_id(uid)
		if obj != null and is_instance_valid(obj):
			alive.append(uid)
	_static_web_observer_ui_ids = alive
	for uid in alive:
		var obj: Object = instance_from_id(uid)
		if obj != null and is_instance_valid(obj) and obj.has_method("_on_background_web_persist_confirmed"):
			obj.call("_on_background_web_persist_confirmed", p_root_dir, slot_id)


static func _settle_static_web_persist_op(op_id: int, ok: bool, err_msg: String = "") -> bool:
	if not _static_web_persist_ops.has(op_id):
		return false
	var entry: Dictionary = _static_web_persist_ops[op_id] as Dictionary
	_static_web_persist_ops.erase(op_id)
	entry["js_cb"] = null

	var modal_id := int(entry.get("modal_id", 0))
	var modal_obj: Object = instance_from_id(modal_id) if modal_id != 0 else null
	var modal_valid := modal_obj != null and is_instance_valid(modal_obj) and (modal_obj is Node)
	var same_open_gen := modal_valid and (modal_obj as Node).is_inside_tree() and bool(modal_obj.get("is_open")) and int(entry.get("open_gen", -1)) == int(modal_obj.get("_open_generation"))

	var slot_id := String(entry.get("storage_slot_id", ""))
	var write_tok := int(entry.get("write_token", -1))
	var has_storage_confirm := bool(entry.get("has_storage_confirm", false))
	var root_d := String(entry.get("root_dir", DEFAULT_ROOT_DIR))
	var rec_d := String(entry.get("recovery_dir", DEFAULT_RECOVERY_DIR))

	var storage_applied := true
	if ok and has_storage_confirm and not slot_id.is_empty():
		var st := IsleSave.new(root_d, rec_d)
		if write_tok > 0:
			storage_applied = st.confirm_slot_web_persisted(slot_id, write_tok, same_open_gen)
		elif st.is_slot_web_unconfirmed(slot_id):
			storage_applied = st.confirm_slot_web_persisted(slot_id, -1, same_open_gen)
		else:
			storage_applied = true
		if not storage_applied:
			if modal_valid and String(entry.get("reason", "")) == "recover_slot" and not has_pending_web_persist_ops(modal_id):
				modal_obj.set("_slot_transition_pending", false)
			return true

	if same_open_gen and modal_valid and modal_obj.has_method("_handle_foreground_web_persist_settled"):
		modal_obj.call("_handle_foreground_web_persist_settled", entry, ok, err_msg)
		return true

	if ok and has_storage_confirm and storage_applied:
		if modal_valid and modal_obj.has_method("_handle_background_web_persist_confirmed"):
			modal_obj.call("_handle_background_web_persist_confirmed", slot_id)
		_notify_web_persist_observers(root_d, slot_id)
	return true


func find_unconfirmed_recovery_slot(source_slot: String) -> String:
	var clean_src := source_slot.strip_edges().to_lower()
	if clean_src.is_empty():
		return ""
	for fid in FIXED_SLOT_IDS:
		var k := _web_unconfirmed_key(fid)
		if k.is_empty() or not _web_unconfirmed_slots.has(k):
			continue
		var meta: Dictionary = _web_unconfirmed_slots[k] as Dictionary
		if String(meta.get("origin", "")) == "recover_slot" and String(meta.get("source_slot", "")) == clean_src:
			if slot_exists(fid) and bool(parse_and_validate_file(primary_path(fid)).get("ok", false)):
				return fid
			_web_unconfirmed_slots.erase(k)
	return ""


func find_unconfirmed_import_slot(bundle_checksum: String) -> String:
	var clean_cs := bundle_checksum.strip_edges().to_lower()
	if clean_cs.is_empty():
		return ""
	for fid in FIXED_SLOT_IDS:
		var k := _web_unconfirmed_key(fid)
		if k.is_empty() or not _web_unconfirmed_slots.has(k):
			continue
		var meta: Dictionary = _web_unconfirmed_slots[k] as Dictionary
		if String(meta.get("origin", "")) == "import_slot" and String(meta.get("source_slot", "")) == clean_cs:
			if slot_exists(fid) and bool(parse_and_validate_file(primary_path(fid)).get("ok", false)):
				return fid
			_web_unconfirmed_slots.erase(k)
	return ""


func inspect_slot_summary(slot_name: String) -> Dictionary:
	var clean := slot_name.strip_edges().to_lower()
	if clean.is_empty() or _sanitize_slot(clean) != clean:
		return {"exists": false, "slot_id": clean, "status": "invalid"}
	var p_path := primary_path(clean)
	var b_path := backup_path(clean)
	var p_exists := FileAccess.file_exists(p_path)
	var b_exists := FileAccess.file_exists(b_path)
	if not p_exists and not b_exists:
		clear_slot_web_unconfirmed(clean)
		return {"exists": false, "slot_id": clean, "status": "missing"}

	var p_res: Dictionary = parse_and_validate_file(p_path) if p_exists else {"ok": false, "reason": "missing"}
	if bool(p_res.get("ok", false)):
		var mig: Dictionary = run_migrations(p_res["world"] as Dictionary, int(p_res["version"]))
		if bool(mig.get("ok", false)):
			var saved_ts := int(p_res.get("saved_at_unix", 0))
			if saved_ts <= 0:
				saved_ts = int(FileAccess.get_modified_time(p_path))
			var summary := summarize_world_dict(mig["world"] as Dictionary, saved_ts)
			var is_unconf := is_slot_web_unconfirmed(clean)
			summary["exists"] = true
			summary["slot_id"] = clean
			summary["web_unconfirmed"] = is_unconf
			summary["status"] = "web_unconfirmed" if is_unconf else "ok"
			summary["read_only"] = is_unconf
			summary["has_backup"] = b_exists
			summary["primary_error"] = ""
			summary["saved_at_unix"] = saved_ts
			summary["generation"] = int(p_res["generation"])
			summary["version"] = int(p_res["version"])
			return summary

	var p_reason := String(p_res.get("reason", "corrupt"))
	if b_exists and not (p_reason in ["future_version", "foreign_schema", "unsupported_version"]):
		var b_res := parse_and_validate_file(b_path)
		if bool(b_res.get("ok", false)):
			var mig_b := run_migrations(b_res["world"] as Dictionary, int(b_res["version"]))
			if bool(mig_b.get("ok", false)):
				var b_ts := int(b_res.get("saved_at_unix", 0))
				if b_ts <= 0:
					b_ts = int(FileAccess.get_modified_time(b_path))
				var b_sum := summarize_world_dict(mig_b["world"] as Dictionary, b_ts)
				b_sum["exists"] = true
				b_sum["slot_id"] = clean
				b_sum["status"] = "backup_recoverable"
				b_sum["read_only"] = true
				b_sum["has_backup"] = true
				b_sum["primary_error"] = p_reason
				b_sum["saved_at_unix"] = b_ts
				b_sum["generation"] = int(b_res["generation"])
				b_sum["version"] = int(b_res["version"])
				return b_sum

	var c_ts := int(FileAccess.get_modified_time(p_path)) if p_exists else (int(FileAccess.get_modified_time(b_path)) if b_exists else 0)
	return {
		"exists": true,
		"slot_id": clean,
		"status": "corrupt",
		"read_only": true,
		"has_backup": b_exists,
		"primary_error": p_reason,
		"saved_at_unix": c_ts,
		"generation": 0,
		"version": 0,
		"phase": "corrupt",
		"player_name": "未知旅人",
		"player_preset": "clover",
		"player_recipe": {},
		"closet": {},
		"designs": {},
		"preview_residents": [],
		"gen_params": {},
		"island_name": "损坏的存档 (%s)" % clean,
		"is_lake": false,
		"layout_id": 0,
		"hemisphere": "north",
		"season_id": "summer",
		"pocket_bells": 0,
		"abd_bells": 0,
		"total_bells": 0,
		"miles": 0,
		"days_played": 0,
		"home_stage": 0,
		"ugc_count": 0,
	}


func list_slots() -> Array[Dictionary]:
	_ensure_legacy_user_dir_migrated()
	var out: Array[Dictionary] = []
	var root_abs := ProjectSettings.globalize_path(root_dir)
	var d := DirAccess.open(root_abs)
	if d == null:
		return out
	var last_active := get_last_active_slot()
	var slot_ids: Array[String] = []
	d.list_dir_begin()
	var fn := d.get_next()
	while not fn.is_empty():
		if d.current_is_dir() and not fn.begins_with(".") and not fn.begins_with("_"):
			var clean := fn.strip_edges().to_lower()
			if _sanitize_slot(clean) == clean and slot_exists(clean) and not slot_ids.has(clean):
				slot_ids.append(clean)
		fn = d.get_next()
	d.list_dir_end()

	for sid in slot_ids:
		var info := inspect_slot_summary(sid)
		if bool(info.get("exists", false)):
			info["is_last_active"] = (sid == last_active) and not bool(info.get("web_unconfirmed", false))
			out.append(info)

	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var a_conf := not bool(a.get("web_unconfirmed", false)) and String(a.get("status", "ok")) != "web_unconfirmed"
		var b_conf := not bool(b.get("web_unconfirmed", false)) and String(b.get("status", "ok")) != "web_unconfirmed"
		if a_conf != b_conf:
			return a_conf
		var a_last := bool(a.get("is_last_active", false))
		var b_last := bool(b.get("is_last_active", false))
		if a_last != b_last:
			return a_last
		var ta := int(a.get("saved_at_unix", 0))
		var tb := int(b.get("saved_at_unix", 0))
		if ta != tb:
			return ta > tb
		return String(a.get("slot_id", "")) < String(b.get("slot_id", ""))
	)
	return out


func list_fixed_slots() -> Array[Dictionary]:
	## Returns the stable three-slot selection model, including empty slots.
	_ensure_legacy_user_dir_migrated()
	_migrate_legacy_slots()
	var out: Array[Dictionary] = []
	var last_active := get_last_active_slot()
	for sid in FIXED_SLOT_IDS:
		var info := inspect_slot_summary(sid)
		if not bool(info.get("exists", false)):
			info = {"exists": false, "slot_id": sid, "status": "empty", "read_only": false,
				"player_name": "", "island_name": "", "phase": "empty", "is_lake": false,
				"hemisphere": "north", "season_id": "summer", "saved_at_unix": 0,
				"generation": 0, "version": CURRENT_VERSION, "total_bells": 0,
				"days_played": 0, "home_stage": 0, "ugc_count": 0, "player_recipe": {},
				"closet": {}, "designs": {}, "preview_residents": [], "gen_params": {}, "is_last_active": false}
		else:
			info["is_last_active"] = (sid == last_active) and not bool(info.get("web_unconfirmed", false))
		out.append(info)
	return out


func _move_legacy_slot_into(src_id: String, dst_id: String) -> bool:
	if src_id.is_empty() or dst_id.is_empty() or src_id == dst_id or slot_exists(dst_id) or not slot_exists(src_id):
		return false
	var src := ProjectSettings.globalize_path(slot_dir(src_id))
	var dst := ProjectSettings.globalize_path(slot_dir(dst_id))
	if DirAccess.dir_exists_absolute(dst):
		return false
	if DirAccess.rename_absolute(src, dst) != OK:
		return false
	var idx := read_index()
	var changed := false
	if String(idx.get("last_active_slot", "")).strip_edges().to_lower() == src_id:
		idx["last_active_slot"] = dst_id
		changed = true
	var ord: Array = (idx.get("slot_order", []) as Array).duplicate()
	var pos := ord.find(src_id)
	if pos >= 0:
		if not ord.has(dst_id):
			ord[pos] = dst_id
		else:
			ord.remove_at(pos)
		idx["slot_order"] = ord
		changed = true
	if changed:
		write_index(idx)
	return true


func _migrate_legacy_slots() -> void:
	## Preserve pre-fixed-slot saves (`default` and 85ffddc-era `homestead_N`) into free fixed slots `slot_1`..`slot_3`.
	if not slot_exists("slot_1") and slot_exists("default"):
		_move_legacy_slot_into("default", "slot_1")
	var free_slots: Array[String] = []
	for fid in FIXED_SLOT_IDS:
		if not slot_exists(fid) and not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(slot_dir(fid))):
			free_slots.append(fid)
	if free_slots.is_empty():
		return
	var root_abs := ProjectSettings.globalize_path(root_dir)
	var d := DirAccess.open(root_abs)
	if d == null:
		return
	var last_active := String(read_index().get("last_active_slot", "")).strip_edges().to_lower()
	var legacy_entries: Array[Dictionary] = []
	d.list_dir_begin()
	var fn := d.get_next()
	while not fn.is_empty():
		if d.current_is_dir() and not fn.begins_with(".") and not fn.begins_with("_"):
			var clean := fn.strip_edges().to_lower()
			if clean.begins_with("homestead_") and _sanitize_slot(clean) == clean and slot_exists(clean):
				var info := inspect_slot_summary(clean)
				legacy_entries.append({
					"id": clean,
					"is_last": clean == last_active,
					"ts": int(info.get("saved_at_unix", 0)),
				})
		fn = d.get_next()
	d.list_dir_end()
	if legacy_entries.is_empty():
		return
	legacy_entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if bool(a["is_last"]) != bool(b["is_last"]):
			return bool(a["is_last"])
		var ta := int(a["ts"])
		var tb := int(b["ts"])
		if ta != tb:
			return ta > tb
		return String(a["id"]) < String(b["id"])
	)
	var fi := 0
	for ent in legacy_entries:
		if fi >= free_slots.size():
			break
		if _move_legacy_slot_into(String(ent["id"]), free_slots[fi]):
			fi += 1


static func _dir_has_any_save_slot(abs_dir: String) -> bool:
	if abs_dir.is_empty() or not DirAccess.dir_exists_absolute(abs_dir):
		return false
	var d := DirAccess.open(abs_dir)
	if d == null:
		return false
	d.include_hidden = false
	d.include_navigational = false
	d.list_dir_begin()
	var fn := d.get_next()
	var found := false
	while not fn.is_empty():
		if d.current_is_dir() and not fn.begins_with(".") and not fn.begins_with("_") and fn.to_lower() != "photos":
			var sub := "%s/%s" % [abs_dir, fn]
			if FileAccess.file_exists("%s/isle.json" % sub) or FileAccess.file_exists("%s/isle.json.bak" % sub):
				found = true
				break
		fn = d.get_next()
	d.list_dir_end()
	return found


static func _is_empty_save_index_file(abs_index_path: String) -> bool:
	if not FileAccess.file_exists(abs_index_path):
		return true
	var raw := FileAccess.get_file_as_string(abs_index_path)
	var jp := JSON.new()
	if jp.parse(raw) != OK or not (jp.data is Dictionary):
		return false
	var d := jp.data as Dictionary
	var last_s := String(d.get("last_active_slot", "")).strip_edges()
	var ord: Variant = d.get("slot_order", [])
	return last_s.is_empty() and (not (ord is Array) or (ord as Array).is_empty())


static func _copy_legacy_tree_verified(
	src_abs: String,
	dst_abs: String,
	copied: Array[String],
	errors: Array[String],
	is_root_level: bool = true
) -> void:
	if DirAccess.make_dir_recursive_absolute(dst_abs) != OK:
		errors.append("mkdir_failed:%s" % dst_abs)
		return
	var d := DirAccess.open(src_abs)
	if d == null:
		errors.append("open_dir_failed:%s" % src_abs)
		return
	d.include_hidden = false
	d.include_navigational = false
	d.list_dir_begin()
	var fn := d.get_next()
	while not fn.is_empty():
		if fn != "." and fn != "..":
			var src_child := "%s/%s" % [src_abs, fn]
			var dst_child := "%s/%s" % [dst_abs, fn]
			if d.current_is_dir():
				_copy_legacy_tree_verified(src_child, dst_child, copied, errors, false)
			else:
				var low := fn.to_lower()
				if low.ends_with(".tmp") or low.ends_with(".lock") or low.ends_with(".prev"):
					fn = d.get_next()
					continue
				var can_write := not FileAccess.file_exists(dst_child)
				if not can_write and is_root_level and fn == INDEX_FILENAME and _is_empty_save_index_file(dst_child):
					can_write = true
				if can_write:
					var src_bytes := FileAccess.get_file_as_bytes(src_child)
					if FileAccess.get_open_error() != OK:
						errors.append("read_failed:%s" % src_child)
					else:
						var tmp_dst := "%s.migrate.tmp" % dst_child
						var wf := FileAccess.open(tmp_dst, FileAccess.WRITE)
						if wf == null:
							errors.append("open_tmp_failed:%s" % dst_child)
						else:
							wf.store_buffer(src_bytes)
							var w_err := wf.get_error()
							wf.flush()
							wf.close()
							if w_err != OK or FileAccess.get_file_as_bytes(tmp_dst) != src_bytes:
								DirAccess.remove_absolute(tmp_dst)
								errors.append("verify_tmp_failed:%s" % dst_child)
							elif _atomic_replace_file(tmp_dst, dst_child) != OK:
								DirAccess.remove_absolute(tmp_dst)
								errors.append("rename_failed:%s" % dst_child)
							elif FileAccess.get_file_as_bytes(dst_child) != src_bytes:
								errors.append("readback_failed:%s" % dst_child)
							else:
								copied.append(dst_child)
		fn = d.get_next()
	d.list_dir_end()


func _ensure_legacy_user_dir_migrated() -> void:
	if OS.has_feature("web") or root_dir != DEFAULT_ROOT_DIR:
		return
	var root_abs := ProjectSettings.globalize_path(root_dir).replace("\\", "/").trim_suffix("/")
	if root_abs.is_empty() or _legacy_user_dir_checked.has(root_abs):
		return
	_legacy_user_dir_checked[root_abs] = true
	migrate_legacy_user_dir_if_needed()


func migrate_legacy_user_dir_if_needed(override_legacy_root_abs: String = "") -> Dictionary:
	## One-way, non-destructive copy-migration from pre-rename native `Mai Valley/isles`
	## into `MaiValley/isles` strictly when the new directory contains 0 save slots.
	## Never overwrites existing slots and never modifies or deletes legacy source files.
	var root_abs := ProjectSettings.globalize_path(root_dir).replace("\\", "/").trim_suffix("/")
	var legacy_abs := override_legacy_root_abs.replace("\\", "/").trim_suffix("/")
	if legacy_abs.is_empty():
		if OS.has_feature("web") or root_dir != DEFAULT_ROOT_DIR:
			return {"migrated": false, "reason": "not_default_native_root", "copied": 0}
		var cur_user_dir := OS.get_user_data_dir().replace("\\", "/").trim_suffix("/")
		if cur_user_dir.get_file() != CURRENT_APP_DIR_NAME:
			return {"migrated": false, "reason": "non_default_app_dir", "copied": 0}
		legacy_abs = cur_user_dir.get_base_dir().path_join(LEGACY_APP_DIR_NAME).path_join("isles").replace("\\", "/").trim_suffix("/")
	if legacy_abs.is_empty() or legacy_abs == root_abs or not DirAccess.dir_exists_absolute(legacy_abs):
		return {"migrated": false, "reason": "no_legacy_dir", "copied": 0}
	if _dir_has_any_save_slot(root_abs):
		return {"migrated": false, "reason": "target_has_slots", "copied": 0}
	if not _dir_has_any_save_slot(legacy_abs):
		return {"migrated": false, "reason": "legacy_has_no_slots", "copied": 0}
	var copied: Array[String] = []
	var errors: Array[String] = []
	_copy_legacy_tree_verified(legacy_abs, root_abs, copied, errors, true)
	return {
		"migrated": not copied.is_empty() and errors.is_empty(),
		"reason": "ok" if errors.is_empty() else "partial_error",
		"copied": copied.size(),
		"errors": errors,
		"source": legacy_abs,
		"target": root_abs,
	}


static func _remove_dir_recursive_within(target_abs: String, root_abs: String) -> Error:
	var clean_target := target_abs.trim_suffix("/")
	var clean_root := root_abs.trim_suffix("/")
	if clean_target.is_empty() or not clean_target.begins_with(clean_root + "/"):
		return ERR_UNAUTHORIZED
	if not DirAccess.dir_exists_absolute(clean_target):
		return OK
	var d := DirAccess.open(clean_target)
	if d != null:
		d.include_hidden = true
		d.include_navigational = false
		d.list_dir_begin()
		var fn := d.get_next()
		while not fn.is_empty():
			if fn != "." and fn != "..":
				var child_abs := "%s/%s" % [clean_target, fn]
				if d.current_is_dir():
					_remove_dir_recursive_within(child_abs, clean_root)
				else:
					DirAccess.remove_absolute(child_abs)
			fn = d.get_next()
		d.list_dir_end()
	return DirAccess.remove_absolute(clean_target)


func delete_unstarted_slot(slot_name: String, generation: int) -> Dictionary:
	return _with_slot_lock(slot_name, _delete_unstarted_locked.bind(slot_name, generation))


func _delete_unstarted_locked(slot_name: String, generation: int) -> Dictionary:
	var cached: Dictionary = _slot_primary_cache.get(_sanitize_slot(slot_name), {})
	if cached.get("gen") != generation or generation < 1 or generation > 2:
		return {"ok": false, "reason": "draft_changed"}
	var bytes := FileAccess.get_file_as_bytes(primary_path(slot_name))
	if bytes.is_empty() or _sha256_bytes(bytes) != cached.get("raw_sha256"):
		return {"ok": false, "reason": "draft_changed"}
	return _delete_slot_locked(slot_name)


func delete_slot(slot_name: String) -> Dictionary:
	return _with_slot_lock(slot_name, _delete_slot_locked.bind(slot_name))


func _delete_slot_locked(slot_name: String) -> Dictionary:
	var raw_clean := slot_name.strip_edges().to_lower()
	if raw_clean.is_empty() or _sanitize_slot(raw_clean) != raw_clean:
		return {"ok": false, "reason": "invalid_slot_name"}
	var root_abs := ProjectSettings.globalize_path(root_dir).trim_suffix("/")
	var dir_abs := ProjectSettings.globalize_path(slot_dir(raw_clean)).trim_suffix("/")
	if not dir_abs.begins_with(root_abs + "/"):
		return {"ok": false, "reason": "path_outside_root"}
	if not DirAccess.dir_exists_absolute(dir_abs):
		return {"ok": false, "reason": "missing_slot"}

	var rm_err := _remove_dir_recursive_within(dir_abs, root_abs)
	var still_exists := DirAccess.dir_exists_absolute(dir_abs)
	_slot_primary_cache.erase(raw_clean)
	clear_slot_web_unconfirmed(raw_clean)

	# Keep _save_index.json consistent whenever saves are gone (even if a locked OS file prevented rmdir)
	if not still_exists or not slot_exists(raw_clean):
		var idx := read_index()
		var ord: Array = (idx.get("slot_order", []) as Array).duplicate()
		ord.erase(raw_clean)
		idx["slot_order"] = ord
		if String(idx.get("last_active_slot", "")) == raw_clean:
			var remain := list_slots()
			var next_last := ""
			for r_ent in remain:
				if not bool(r_ent.get("web_unconfirmed", false)) and String(r_ent.get("status", "ok")) != "web_unconfirmed":
					next_last = String(r_ent.get("slot_id", ""))
					break
			idx["last_active_slot"] = next_last
		write_index(idx)

	if rm_err != OK and still_exists:
		return {"ok": false, "reason": "rmdir_failed", "err": rm_err}
	sync_web_idbfs("delete_slot")
	return {"ok": true, "deleted_slot": raw_clean}


static func _extract_world_ugc_hashes(world_d: Dictionary) -> Array[String]:
	var keep: Dictionary = {}
	var mods: Dictionary = world_d.get("modules", {}) as Dictionary if (world_d.get("modules") is Dictionary) else {}
	var ugc_m: Dictionary = mods.get("ugc_registry", {}) as Dictionary if (mods.get("ugc_registry") is Dictionary) else {}
	_collect_ugc_registry_hashes(ugc_m, keep)
	var nm_m: Dictionary = mods.get("nook_miles", {}) as Dictionary if (mods.get("nook_miles") is Dictionary) else {}
	_collect_nook_miles_pending_tabletop_hashes(nm_m, keep)
	var out: Array[String] = []
	for hk in keep.keys():
		out.append(String(hk))
	out.sort()
	return out


# Import and recovery must claim the directory before writing even the first sidecar.
# A failed claim or an ambiguous rename never gives us permission to delete a slot.
func _publish_new_slot(dst: String, world: Dictionary, blobs: Dictionary, origin: String, defer_web_confirm: bool = false, source_slot: String = "") -> Dictionary:
	return _with_slot_lock(dst, _publish_new_slot_locked.bind(dst, world, blobs, origin, defer_web_confirm, source_slot))


func _publish_new_slot_locked(dst: String, world: Dictionary, blobs: Dictionary, origin: String, defer_web_confirm: bool = false, source_slot: String = "") -> Dictionary:
	var root_abs := ProjectSettings.globalize_path(root_dir)
	var dst_abs := ProjectSettings.globalize_path(slot_dir(dst))
	if DirAccess.make_dir_recursive_absolute(root_abs) != OK:
		return {"ok": false, "reason": "mkdir_failed"}
	var claim := DirAccess.make_dir_absolute(dst_abs)
	if claim != OK:
		var conflict := DirAccess.dir_exists_absolute(dst_abs)
		return {"ok": false, "status": "rolled_back", "reason": "slot_busy" if conflict else "mkdir_failed", "slot": dst, "err": claim}
	var result: Dictionary = {}
	for h in blobs:
		var written := write_blob_atomic(dst, h, blobs[h])
		if not written.ok:
			result = {"ok": false, "reason": "ugc_copy_failed" if origin == "recover_slot" else "import_ugc_write_failed", "hash": h, "detail": written}
			break
	if result.is_empty():
		world["world_id"] = "isle_%s_%d" % [dst, int(world.get("world_seed", 20260501))]
		result = _save_slot_locked(dst, world, 1, 0)
	if result.ok:
		if defer_web_confirm:
			result["web_confirm_token"] = mark_slot_web_unconfirmed(dst, origin, source_slot)
		else:
			set_last_active_slot(dst)
			sync_web_idbfs(origin)
		return result
	result["slot"] = dst
	result["operation"] = origin
	if result.get("status", "") == "commit_unknown" or slot_exists(dst):
		push_error("IsleSave %s %s retained after publication: %s" % [origin, dst, result])
		return result

	# Only the new directory and its unpublished files belong to this operation.
	# Never recurse into an unexpected child or touch the slot index on failure.
	for h in blobs:
		var path := ugc_blob_path(dst, h)
		if not path.is_empty() and FileAccess.file_exists(path):
			var err := DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
			if err != OK:
				result["cleanup_error"] = err
	for folder in [ProjectSettings.globalize_path(ugc_dir(dst)), dst_abs]:
		if DirAccess.dir_exists_absolute(folder):
			var err := DirAccess.remove_absolute(folder)
			if err != OK:
				result["cleanup_error"] = err
	if result.has("cleanup_error"):
		push_error("IsleSave unpublished files retained: %s" % result)
	return result


func recover_slot_from_backup(slot_name: String, target_slot: String = "", defer_web_confirm: bool = false) -> Dictionary:
	## Promotes a backup-recoverable slot into a brand-new writable homestead slot WITHOUT touching or overwriting
	## the corrupted primary file on disk (preserving forensic zero-overwrite safety + copying all UGC blueprints!).
	var src := slot_name.strip_edges().to_lower()
	if src.is_empty() or _sanitize_slot(src) != src:
		return {"ok": false, "reason": "invalid_slot_name"}
	if defer_web_confirm:
		var existing_dst := find_unconfirmed_recovery_slot(src)
		if not existing_dst.is_empty():
			var reuse_tok := rebind_slot_web_unconfirmed_token(existing_dst)
			return {
				"ok": true,
				"reused_unconfirmed": true,
				"source_slot": src,
				"restored_slot": existing_dst,
				"web_confirm_token": reuse_tok,
				"generation": 1,
				"summary": inspect_slot_summary(existing_dst),
			}
	var b_path := backup_path(src)
	if not FileAccess.file_exists(b_path):
		return {"ok": false, "reason": "missing_backup"}
	var b_res := parse_and_validate_file(b_path)
	if not bool(b_res.get("ok", false)):
		return {"ok": false, "reason": String(b_res.get("reason", "backup_corrupt"))}
	var mig := run_migrations(b_res["world"] as Dictionary, int(b_res["version"]))
	if not bool(mig.get("ok", false)):
		return {"ok": false, "reason": String(mig.get("reason", "migration_failed"))}
	var world_d: Dictionary = (mig["world"] as Dictionary).duplicate(true)

	var dst := target_slot.strip_edges().to_lower()
	if dst.is_empty() or _sanitize_slot(dst) != dst or slot_exists(dst):
		dst = alloc_new_slot_id("%s_restored" % src)
	if dst.is_empty():
		return {"ok": false, "reason": "slots_full"}

	var ugc_hashes := _extract_world_ugc_hashes(world_d)
	var copied_blobs: Dictionary = {}
	var missing_ugc_hashes: Array[String] = []
	for h in ugc_hashes:
		var blob_r := read_blob_verified(src, h)
		if not bool(blob_r.get("ok", false)):
			push_warning("IsleSave.recover_slot_from_backup: missing/corrupt non-critical UGC blob %s in %s (%s); continuing recovery" % [h, src, String(blob_r.get("reason", ""))])
			missing_ugc_hashes.append(h)
			continue
		copied_blobs[h] = blob_r["data"]

	# Preserve the source world ID in the forensic copy before publishing the new ID.
	var rec_id := "%s_%d_%d" % [src, int(Time.get_unix_time_from_system()), Time.get_ticks_usec()]
	var rec_store := IsleSave.new(recovery_dir, recovery_dir)
	for rec_h in copied_blobs:
		var archived := rec_store.write_blob_atomic(rec_id, rec_h, copied_blobs[rec_h])
		if not archived.ok:
			return {"ok": false, "reason": "recovery_archive_blob_failed", "detail": archived}
	var archive := rec_store.save_slot_atomic(rec_id, world_d, 1, 0)
	if not archive.ok:
		return {"ok": false, "reason": "recovery_archive_failed", "detail": archive}

	var s_res := _publish_new_slot(dst, world_d, copied_blobs, "recover_slot", defer_web_confirm, src)
	if not s_res.ok:
		return s_res
	return {
		"ok": true,
		"source_slot": src,
		"restored_slot": dst,
		"web_confirm_token": int(s_res.get("web_confirm_token", -1)),
		"generation": 1,
		"ugc_count": copied_blobs.size(),
		"missing_ugc_hashes": missing_ugc_hashes,
		"summary": inspect_slot_summary(dst),
	}


func export_slot_bundle(slot_name: String, dest_path: String = "", live_world_override: Dictionary = {}, live_generation: int = -1) -> Dictionary:
	## Packages a validated world envelope + all referenced UGC sidecar blueprints into a single portable .mvsave.json bundle.
	var src := _sanitize_slot(slot_name)
	var world_d: Dictionary = {}
	var gen_v: int = 1
	if not live_world_override.is_empty():
		world_d = live_world_override.duplicate(true)
		gen_v = maxi(1, live_generation if live_generation > 0 else 1)
	else:
		var open_r := open_slot(src)
		if not bool(open_r.get("ok", false)) or bool(open_r.get("is_new", false)):
			return {"ok": false, "reason": String(open_r.get("reason", "slot_unreadable"))}
		world_d = (open_r["world"] as Dictionary).duplicate(true)
		gen_v = maxi(1, int(open_r.get("generation", 1)))

	var ugc_hashes := _extract_world_ugc_hashes(world_d)
	var ugc_blobs: Dictionary = {}
	var missing_ugc_hashes: Array[String] = []
	for h in ugc_hashes:
		var blob_r := read_blob_verified(src, h)
		if not bool(blob_r.get("ok", false)):
			push_warning("IsleSave.export_slot_bundle: missing/corrupt non-critical UGC blob %s in %s (%s); continuing export" % [h, src, String(blob_r.get("reason", ""))])
			missing_ugc_hashes.append(h)
			continue
		ugc_blobs[h] = blob_r["data"] as Dictionary

	var env := build_envelope(world_d, gen_v, CURRENT_VERSION)
	var now_ts := int(Time.get_unix_time_from_system())
	var payload := {
		"source_slot": src,
		"envelope": env,
		"ugc_blobs": ugc_blobs,
	}
	if not missing_ugc_hashes.is_empty():
		payload["missing_ugc_hashes"] = missing_ugc_hashes
	var bundle_cs := canonical_checksum(payload)
	var bundle := {
		"schema": BUNDLE_SCHEMA,
		"bundle_version": BUNDLE_VERSION,
		"exported_at_unix": now_ts,
		"bundle_checksum": bundle_cs,
		"payload": payload,
	}

	var out_path := dest_path.strip_edges()
	if out_path.is_empty():
		var dt := Time.get_datetime_dict_from_unix_time(now_ts)
		var stamp := "%04d%02d%02d_%02d%02d%02d" % [
			int(dt.get("year", 2026)), int(dt.get("month", 1)), int(dt.get("day", 1)),
			int(dt.get("hour", 0)), int(dt.get("minute", 0)), int(dt.get("second", 0)),
		]
		out_path = "%s/%s_%s.mvsave.json" % [default_export_dir(), src, stamp]

	var abs_out := ProjectSettings.globalize_path(out_path)
	var parent_abs := abs_out.get_base_dir()
	var mk_err := DirAccess.make_dir_recursive_absolute(parent_abs)
	if mk_err != OK:
		return {"ok": false, "reason": "export_mkdir_failed", "err": mk_err}

	var expected_bytes := JSON.stringify(bundle, "\t", true).to_utf8_buffer()
	var abs_tmp := "%s.tmp" % abs_out
	var f := FileAccess.open(abs_tmp, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "reason": "export_open_failed"}
	f.store_buffer(expected_bytes)
	var w_err := f.get_error()
	f.flush()
	f.close()

	# Verify written temporary bundle byte-for-byte before atomic replacement
	if w_err != OK or FileAccess.get_file_as_bytes(abs_tmp) != expected_bytes:
		DirAccess.remove_absolute(abs_tmp)
		return {"ok": false, "reason": "export_verify_failed"}

	# S1-P0-02: NEVER pre-delete abs_out before atomic replacement!
	var ren_err := _atomic_replace_file(abs_tmp, abs_out)
	if ren_err != OK:
		DirAccess.remove_absolute(abs_tmp)
		return {"ok": false, "reason": "export_rename_failed", "err": ren_err}

	return {
		"ok": true,
		"path": out_path,
		"abs_path": abs_out,
		"filename": abs_out.get_file(),
		"ugc_count": ugc_blobs.size(),
		"missing_ugc_hashes": missing_ugc_hashes,
		"bundle_checksum": bundle_cs,
	}


func inspect_bundle_text(raw: String, clean_p: String = "", abs_p: String = "") -> Dictionary:
	if raw.strip_edges().is_empty():
		return {"ok": false, "reason": "empty_file"}
	var parser := JSON.new()
	if parser.parse(raw) != OK or not (parser.data is Dictionary):
		return {"ok": false, "reason": "corrupt_json"}
	var bundle := parser.data as Dictionary
	if String(bundle.get("schema", "")) != BUNDLE_SCHEMA:
		return {"ok": false, "reason": "foreign_bundle_schema"}
	if int(bundle.get("bundle_version", 0)) != BUNDLE_VERSION:
		return {"ok": false, "reason": "unsupported_bundle_version"}
	var payload_v: Variant = bundle.get("payload", null)
	if not (payload_v is Dictionary):
		return {"ok": false, "reason": "missing_payload"}
	var payload := payload_v as Dictionary
	var expected_bcs := String(bundle.get("bundle_checksum", ""))
	if expected_bcs.is_empty() or canonical_checksum(payload) != expected_bcs:
		return {"ok": false, "reason": "bundle_checksum_mismatch"}
	var env_v: Variant = payload.get("envelope", null)
	if not (env_v is Dictionary):
		return {"ok": false, "reason": "missing_envelope"}
	var env_chk := parse_and_validate_envelope(env_v as Dictionary)
	if not bool(env_chk.get("ok", false)):
		return env_chk
	var mig := run_migrations(env_chk["world"] as Dictionary, int(env_chk["version"]))
	if not bool(mig.get("ok", false)):
		return mig
	var world_d := mig["world"] as Dictionary
	var blobs_v: Variant = payload.get("ugc_blobs", {})
	if not (blobs_v is Dictionary):
		return {"ok": false, "reason": "invalid_ugc_blobs"}
	var blobs := blobs_v as Dictionary
	for hk in blobs.keys():
		var ch := String(hk).strip_edges().to_lower()
		if not _is_sha256_hex(ch) or not (blobs[hk] is Dictionary):
			return {"ok": false, "reason": "corrupt_ugc_blob_entry", "hash": ch}
		if _canonical_str(blobs[hk] as Dictionary).sha256_text() != ch:
			return {"ok": false, "reason": "ugc_blob_hash_mismatch", "hash": ch}
	var req_hashes := _extract_world_ugc_hashes(world_d)
	var missing_declared: Array = payload.get("missing_ugc_hashes", []) as Array if (payload.get("missing_ugc_hashes") is Array) else []
	var missing_ugc_hashes: Array[String] = []
	for rh in req_hashes:
		if not blobs.has(rh):
			if missing_declared.has(rh):
				missing_ugc_hashes.append(rh)
			else:
				return {"ok": false, "reason": "missing_referenced_ugc_blob", "hash": rh}
	var exp_ts := int(bundle.get("exported_at_unix", int(env_chk.get("saved_at_unix", 0))))
	var summary := summarize_world_dict(world_d, exp_ts)
	return {
		"ok": true,
		"path": clean_p,
		"abs_path": abs_p,
		"filename": abs_p.get_file() if not abs_p.is_empty() else "web_upload.mvsave.json",
		"exported_at_unix": exp_ts,
		"bundle_checksum": expected_bcs,
		"source_slot": String(payload.get("source_slot", "imported")),
		"world": world_d,
		"ugc_blobs": blobs,
		"missing_ugc_hashes": missing_ugc_hashes,
		"summary": summary,
	}


func inspect_bundle_file(src_path: String) -> Dictionary:
	var clean_p := src_path.strip_edges()
	if clean_p.is_empty():
		return {"ok": false, "reason": "empty_path"}
	var abs_p := ProjectSettings.globalize_path(clean_p) if clean_p.begins_with("user://") or clean_p.begins_with("res://") else clean_p
	if not FileAccess.file_exists(abs_p):
		return {"ok": false, "reason": "missing"}
	var f := FileAccess.open(abs_p, FileAccess.READ)
	if f == null:
		return {"ok": false, "reason": "open_failed"}
	var raw := f.get_as_text()
	f.close()
	return inspect_bundle_text(raw, clean_p, abs_p)


func _import_validated_bundle(chk: Dictionary, target_slot: String = "", defer_web_confirm: bool = false) -> Dictionary:
	if not bool(chk.get("ok", false)):
		return chk
	var bundle_cs := String(chk.get("bundle_checksum", "")).strip_edges().to_lower()
	var req_dst := target_slot.strip_edges().to_lower()
	if defer_web_confirm and not bundle_cs.is_empty():
		var existing_imp := find_unconfirmed_import_slot(bundle_cs)
		if not existing_imp.is_empty() and (req_dst.is_empty() or req_dst == existing_imp):
			var reuse_tok := rebind_slot_web_unconfirmed_token(existing_imp)
			return {
				"ok": true,
				"reused_unconfirmed": true,
				"slot_id": existing_imp,
				"web_confirm_token": reuse_tok,
				"ugc_count": (chk["ugc_blobs"] as Dictionary).size(),
				"missing_ugc_hashes": chk.get("missing_ugc_hashes", []),
				"summary": inspect_slot_summary(existing_imp),
			}
	var dst := req_dst
	if dst.is_empty() or _sanitize_slot(dst) != dst or slot_exists(dst) or DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(slot_dir(dst))):
		var base_hint := _sanitize_slot(String(chk.get("source_slot", "imported")))
		dst = alloc_new_slot_id(base_hint if not base_hint.is_empty() else "imported")
	if dst.is_empty():
		return {"ok": false, "reason": "slots_full"}

	var blobs: Dictionary = chk["ugc_blobs"] as Dictionary
	var world_d: Dictionary = (chk["world"] as Dictionary).duplicate(true)
	var s_res := _publish_new_slot(dst, world_d, blobs, "import_slot", defer_web_confirm, bundle_cs)
	if not s_res.ok:
		return s_res
	return {
		"ok": true,
		"slot_id": dst,
		"web_confirm_token": int(s_res.get("web_confirm_token", -1)),
		"ugc_count": blobs.size(),
		"missing_ugc_hashes": chk.get("missing_ugc_hashes", []),
		"summary": inspect_slot_summary(dst),
	}


func import_slot_bundle(src_path: String, target_slot: String = "", defer_web_confirm: bool = false) -> Dictionary:
	## Verifies a .mvsave.json bundle (outer bundle checksum + inner world envelope checksum + all UGC SHA-256 blobs)
	## and imports it into a fresh isolated writable homestead slot without overwriting any existing save!
	return _import_validated_bundle(inspect_bundle_file(src_path), target_slot, defer_web_confirm)


func import_slot_bundle_json(raw_json: String, target_slot: String = "", defer_web_confirm: bool = false) -> Dictionary:
	## Verifies & imports an in-memory .mvsave.json string directly without writing transient temp files into user://.
	return _import_validated_bundle(inspect_bundle_text(raw_json, "memory://web_upload.mvsave.json", ""), target_slot, defer_web_confirm)


func prune_exported_bundles(keep_latest: int = 3, dir_path: String = "", force_non_web: bool = false) -> int:
	## Keeps only the newest `keep_latest` validated `.mvsave.json` bundles in `dir_path` (default `user://save_exports/`)
	## so browser IndexedDB storage is never exhausted by repeated exports.
	## Desktop backup directories are protected by default unless `force_non_web` is explicitly true.
	if not OS.has_feature("web") and not force_non_web:
		return 0
	var limit := maxi(0, keep_latest)
	var scan_p := dir_path.strip_edges() if not dir_path.strip_edges().is_empty() else default_export_dir()
	var abs_dir := ProjectSettings.globalize_path(scan_p) if (scan_p.begins_with("user://") or scan_p.begins_with("res://")) else scan_p
	var d := DirAccess.open(abs_dir)
	if d == null:
		return 0
	var entries: Array[Dictionary] = []
	d.list_dir_begin()
	var fn := d.get_next()
	while not fn.is_empty():
		if not d.current_is_dir() and not fn.begins_with(".") and fn.to_lower().ends_with(".mvsave.json"):
			var full_p := "%s/%s" % [abs_dir.trim_suffix("/"), fn]
			var info := inspect_bundle_file(full_p)
			if bool(info.get("ok", false)):
				var mtime := int(FileAccess.get_modified_time(full_p))
				var exp_ts := int(info.get("exported_at_unix", mtime))
				entries.append({
					"abs_path": full_p,
					"filename": fn,
					"exported_at_unix": exp_ts,
					"mtime": mtime,
				})
		fn = d.get_next()
	d.list_dir_end()
	if entries.size() <= limit:
		return 0
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ta := int(a.get("exported_at_unix", 0))
		var tb := int(b.get("exported_at_unix", 0))
		if ta != tb:
			return ta > tb
		var ma := int(a.get("mtime", 0))
		var mb := int(b.get("mtime", 0))
		if ma != mb:
			return ma > mb
		return String(a.get("filename", "")) > String(b.get("filename", ""))
	)
	var removed := 0
	for i in range(limit, entries.size()):
		var p_rm := String(entries[i].get("abs_path", ""))
		if not p_rm.is_empty() and DirAccess.remove_absolute(p_rm) == OK:
			removed += 1
	return removed


func list_exported_bundles(dir_path: String = "") -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var scan_p := dir_path.strip_edges() if not dir_path.strip_edges().is_empty() else default_export_dir()
	var abs_dir := ProjectSettings.globalize_path(scan_p) if (scan_p.begins_with("user://") or scan_p.begins_with("res://")) else scan_p
	var d := DirAccess.open(abs_dir)
	if d == null:
		return out
	d.list_dir_begin()
	var fn := d.get_next()
	while not fn.is_empty():
		if not d.current_is_dir() and not fn.begins_with(".") and fn.ends_with(".json"):
			var full_p := "%s/%s" % [abs_dir.trim_suffix("/"), fn]
			var info := inspect_bundle_file(full_p)
			if bool(info.get("ok", false)):
				var sum_d: Dictionary = info.get("summary", {}) as Dictionary
				out.append({
					"path": full_p,
					"abs_path": full_p,
					"filename": fn,
					"exported_at_unix": int(info.get("exported_at_unix", 0)),
					"source_slot": String(info.get("source_slot", "")),
					"player_name": String(sum_d.get("player_name", "麦麦")),
					"island_name": String(sum_d.get("island_name", "MaiValley")),
					"is_lake": bool(sum_d.get("is_lake", false)),
					"days_played": int(sum_d.get("days_played", 0)),
					"total_bells": int(sum_d.get("total_bells", 0)),
					"ugc_count": int(sum_d.get("ugc_count", 0)),
				})
		fn = d.get_next()
	d.list_dir_end()
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ta := int(a.get("exported_at_unix", 0))
		var tb := int(b.get("exported_at_unix", 0))
		if ta != tb:
			return ta > tb
		return String(a.get("filename", "")) > String(b.get("filename", ""))
	)
	return out
