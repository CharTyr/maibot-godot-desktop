extends RefCounted
class_name ValleyHomePackage
## Mai Valley v3 (r32 Phase 1) · 跨玩家家园串门 100% 兼容协议、自包含 UGC 家具+自定义角色内嵌打包器、不可信资产沙箱与像素代理合成器
## 设计目标:
##   1. 自包含家园包导出 (export_portable_home_bundle):
##      自动扫描场景内所有自制程序化家具、功能契约覆写以及登场的非内置自定义角色 (embedded_residents: spec + PNG Base64)，一键打包。
##   2. 串门无污染热挂载 (prepare_and_sanitize_guest_bundle):
##      前往他人家园时，在内存访客隔离层热注册内嵌家具蓝图与自定义角色 (绝不污染本地 user://characters/)，并对 46px 身高、纯黑像素、
##      文件字节上限、NaN 坐标执行严格安全清洗。
##   3. 100% 零丢失前向兼容代理 (synthesize_guest_proxy_blueprint + register_guest_proxy_character):
##      未知外部家具合成 3D 像素礼盒代理体；缺失或损坏的远端角色合成 34x46 暖色旅人斗篷像素代理角色，100% 保全落座、避让与气泡交互!

const SCHEMA_ID: String = "mai_valley_home_bundle_v1"
const MAX_GUEST_BLOCKS: int = 2048
const MAX_GUEST_BUILDINGS: int = 32
const MAX_GUEST_LINKS: int = 512
const MAX_GUEST_RESIDENTS: int = 12
const MAX_LIGHTS_PER_BLUEPRINT: int = 3


static func _finite_f(v: Variant, def_v: float, lo: float, hi: float) -> float:
	if not (v is float or v is int):
		return def_v
	var f: float = float(v)
	if is_nan(f) or is_inf(f):
		return def_v
	return clampf(f, lo, hi)


static func _sanitize_pos_arr(arr_v: Variant, limit_xz: float = 72.0) -> Array:
	if arr_v is Array and (arr_v as Array).size() >= 3:
		var a: Array = arr_v
		return [
			snappedf(_finite_f(a[0], 0.0, -limit_xz, limit_xz), 0.001),
			snappedf(_finite_f(a[1], 0.0, -8.0, 24.0), 0.001),
			snappedf(_finite_f(a[2], 0.0, -limit_xz, limit_xz), 0.001)
		]
	return [0.0, 0.0, 0.0]


static func _sanitize_remap_dict(raw_rm: Variant, catalog: ValleyCatalog) -> Dictionary:
	var clean: Dictionary = {}
	if not (raw_rm is Dictionary) or catalog == null:
		return clean
	var d: Dictionary = raw_rm
	var count: int = 0
	for k in d.keys():
		if count >= 4:
			break
		var sk: String = String(k)
		var dk: String = String(d[k])
		if catalog.ramp_rows.has(sk) and catalog.ramp_rows.has(dk) and sk != dk:
			clean[sk] = dk
			count += 1
	return clean


static func _sanitize_blueprint_dict(bp_in: Dictionary, catalog: ValleyCatalog) -> Dictionary:
	var bp: Dictionary = bp_in.duplicate(true)
	var bid: String = String(bp.get("id", "")).strip_edges()
	bp["id"] = bid
	bp["source"] = "ugc_procedural"
	var mount_s: String = String(bp.get("mount", "ground"))
	bp["mount"] = mount_s if mount_s in ["ground", "wall", "surface"] else "ground"
	var gm_s: String = String(bp.get("glass_mode", "warm"))
	bp["glass_mode"] = gm_s if gm_s in ["warm", "greenhouse", "sky"] else "warm"

	if bp.has("primitives") and bp["primitives"] is Array:
		var prims: Array = bp["primitives"]
		if prims.size() > UgcProceduralAssetBuilder.MAX_PRIMITIVES_PER_BLUEPRINT:
			bp["primitives"] = prims.slice(0, UgcProceduralAssetBuilder.MAX_PRIMITIVES_PER_BLUEPRINT)

	if bp.has("lights") and bp["lights"] is Array:
		var clean_lights: Array = []
		for lv in bp["lights"]:
			if clean_lights.size() >= MAX_LIGHTS_PER_BLUEPRINT:
				break
			if lv is Dictionary:
				var ld: Dictionary = (lv as Dictionary).duplicate(true)
				if not (ld.get("energy", null) is String):
					ld["energy"] = _finite_f(ld.get("energy", 1.0), 1.0, 0.05, 2.2)
				if not (ld.get("range", null) is String):
					ld["range"] = _finite_f(ld.get("range", 4.8), 4.8, 0.8, 9.5)
				var raw_off: Variant = ld.get("offset", [0.0, 1.0, 0.3])
				if raw_off is Array and (raw_off as Array).size() >= 3:
					var oa: Array = raw_off
					var has_expr_c: bool = (oa[0] is String) or (oa[1] is String) or (oa[2] is String)
					ld["offset"] = [oa[0], oa[1], oa[2]] if has_expr_c else _sanitize_pos_arr(oa, 8.0)
				else:
					ld["offset"] = [0.0, 1.0, 0.3]
				clean_lights.append(ld)
		bp["lights"] = clean_lights

	if bp.has("variants") and bp["variants"] is Dictionary:
		var v_out: Dictionary = {"default": {}}
		var vd: Dictionary = bp["variants"]
		for vk in vd.keys():
			if vd[vk] is Dictionary:
				v_out[String(vk)] = _sanitize_remap_dict(vd[vk], catalog)
		bp["variants"] = v_out

	bp.erase("aabb")
	bp.erase("used_ramps")
	return bp


static func synthesize_guest_proxy_blueprint(
	missing_id: String,
	hint_meta: Dictionary,
	sample_entry: Dictionary,
	catalog: ValleyCatalog
) -> Dictionary:
	## 为本地缺失的未知外部资产动态合成等比例 39x5 色板 3D 像素代理积木，确保 0 丢失、0 断连线、0 退化三角面!
	var sz_arr: Array = hint_meta.get("size", [0.92, 0.96, 0.86])
	var sx: float = _finite_f(sz_arr[0] if sz_arr.size() > 0 else 0.92, 0.92, 0.24, 6.0)
	var sy: float = _finite_f(sz_arr[1] if sz_arr.size() > 1 else 0.96, 0.96, 0.20, 5.2)
	var sz: float = _finite_f(sz_arr[2] if sz_arr.size() > 2 else 0.86, 0.86, 0.24, 6.0)
	var mount_m: String = String(hint_meta.get("mount", "ground"))
	if not (mount_m in ["ground", "wall", "surface"]):
		mount_m = "ground"

	var custom_cap: Dictionary = sample_entry.get("custom_capabilities", {}) if sample_entry.get("custom_capabilities", null) is Dictionary else {}
	var tags: Array = hint_meta.get("tags", custom_cap.get("tags", []))
	var is_seat: bool = tags.has("seating") or ("chair" in missing_id) or ("bench" in missing_id) or ("sofa" in missing_id)
	var is_lamp: bool = tags.has("lighting") or ("lamp" in missing_id) or ("lantern" in missing_id)

	var body_ramp: String = "fabric_teal" if is_seat else ("wall_cream" if is_lamp else "wood_oak")
	var trim_ramp: String = "brass_gold" if is_lamp else "wood_dark"
	if catalog != null and not catalog.ramp_rows.has(body_ramp):
		body_ramp = "wood_oak"

	var prims: Array = []
	if is_seat:
		var seat_h: float = clampf(sy * 0.46, 0.34, 0.68)
		prims.append({"kind": "chamfer_box", "size": [sx, seat_h, sz], "pos": [0.0, seat_h * 0.5, 0.0], "ramp": body_ramp, "bevel": 0.03})
		prims.append({"kind": "chamfer_box", "size": [sx * 0.94, maxf(sy - seat_h, 0.28), sz * 0.26], "pos": [0.0, seat_h + maxf(sy - seat_h, 0.28) * 0.5, -sz * 0.35], "ramp": trim_ramp, "bevel": 0.025})
	elif is_lamp:
		prims.append({"kind": "chamfer_box", "size": [sx * 0.56, sy * 0.58, sz * 0.56], "pos": [0.0, sy * 0.29, 0.0], "ramp": trim_ramp, "bevel": 0.02})
		prims.append({"kind": "chamfer_box", "size": [sx * 0.82, sy * 0.40, sz * 0.82], "pos": [0.0, sy * 0.76, 0.0], "ramp": "window_night", "slot": "glass", "step_col": 0, "bevel": 0.03})
	else:
		# 精致木框黄铜包角旅人礼盒箱 (Keepsake Chest Proxy)
		prims.append({"kind": "chamfer_box", "size": [sx, sy * 0.86, sz], "pos": [0.0, sy * 0.43, 0.0], "ramp": body_ramp, "bevel": 0.03})
		prims.append({"kind": "chamfer_box", "size": [sx + 0.04, sy * 0.16, sz + 0.04], "pos": [0.0, sy * 0.90, 0.0], "ramp": trim_ramp, "bevel": 0.025})
		prims.append({"kind": "chamfer_box", "size": [minf(sx * 0.28, 0.24), minf(sy * 0.22, 0.18), 0.06], "pos": [0.0, sy * 0.78, sz * 0.5 + 0.02], "ramp": "brass_gold", "bevel": 0.01})

	var sockets: Array = hint_meta.get("sockets", [])
	if sockets.is_empty() and is_seat:
		sockets = [{"type": "seat", "offset": [0.0, clampf(sy * 0.48, 0.36, 0.72), 0.06], "facing_deg": 0.0}]

	var lights: Array = []
	if is_lamp:
		lights.append({"mode": "night", "color": "#FFCA70", "energy": 1.05, "range": 5.0, "offset": [0.0, sy * 0.78, 0.0]})

	return {
		"id": missing_id,
		"label": String(hint_meta.get("label", "访客造物·" + missing_id.substr(0, mini(10, missing_id.length())))),
		"category": "ugc_procedural",
		"mount": mount_m,
		"glass_mode": "warm",
		"is_surface_host": bool(hint_meta.get("is_surface_host", sy >= 0.65 and sy <= 1.15 and sx >= 0.75)),
		"hidden_in_drawer": true,
		"is_guest_proxy": true,
		"primitives": prims,
		"sockets": sockets,
		"lights": lights
	}


static func export_portable_home_bundle(
	scene_loader: ValleySceneLoader,
	catalog: ValleyCatalog,
	owner_meta: Dictionary = {}
) -> Dictionary:
	var scene_dict: Dictionary = scene_loader.serialize_scene_dict()
	var embedded_bps: Dictionary = {}
	var embedded_caps: Dictionary = {}
	var embedded_residents: Dictionary = {}
	var asset_manifest: Dictionary = {}

	var blocks_arr: Array = scene_dict.get("blocks", [])
	for bv in blocks_arr:
		if not (bv is Dictionary):
			continue
		var bd: Dictionary = bv
		var bid: String = String(bd.get("id", ""))
		if bid.is_empty() or not catalog.has_block(bid):
			continue
		var b_meta: Dictionary = catalog.get_block(bid)
		if not asset_manifest.has(bid):
			var sz_v: Vector3 = catalog.get_block_size_vec(bid)
			var cap_spec: Dictionary = scene_loader.capability_bus.resolve_base_capability_spec(bid) if scene_loader.capability_bus != null else {}
			asset_manifest[bid] = {
				"label": String(b_meta.get("label", bid)),
				"source": String(b_meta.get("source", "glb")),
				"mount": String(b_meta.get("mount", "ground")),
				"size": [snappedf(sz_v.x, 0.01), snappedf(sz_v.y, 0.01), snappedf(sz_v.z, 0.01)],
				"is_surface_host": bool(b_meta.get("is_surface_host", false)),
				"sockets": (b_meta.get("sockets", []) as Array).duplicate(true),
				"tags": (cap_spec.get("tags", []) as Array).duplicate()
			}
		if catalog.is_ugc_procedural(bid) and not embedded_bps.has(bid):
			var bp_clean: Dictionary = b_meta.duplicate(true)
			bp_clean.erase("aabb")
			bp_clean.erase("used_ramps")
			bp_clean.erase("_bp_rev")
			embedded_bps[bid] = bp_clean
		if scene_loader.capability_bus != null:
			if scene_loader.capability_bus.guest_catalog_overrides.has(bid):
				embedded_caps[bid] = (scene_loader.capability_bus.guest_catalog_overrides[bid] as Dictionary).duplicate(true)
			elif scene_loader.capability_bus.runtime_catalog_overrides.has(bid):
				embedded_caps[bid] = (scene_loader.capability_bus.runtime_catalog_overrides[bid] as Dictionary).duplicate(true)

	# 内嵌当前场景中所有非内置自定义角色包 (spec + PNG Base64)
	var char_reg: ValleyCharacterRegistry = scene_loader.character_registry if scene_loader.get("character_registry") != null else ValleyCharacterRegistry.get_shared(catalog)
	if char_reg != null:
		for ref_v in scene_dict.get("residents_ref", []):
			if ref_v is Dictionary:
				var cid: String = char_reg.resolve_char_id_from_ref(ref_v)
				if not cid.is_empty() and not embedded_residents.has(cid) and not char_reg.is_builtin(cid):
					var exported_char: Dictionary = char_reg.export_character_for_bundle(cid)
					if not exported_char.is_empty():
						embedded_residents[cid] = exported_char

	var bundle_json_preview: String = JSON.stringify(scene_dict)
	return {
		"schema": SCHEMA_ID,
		"engine": "Mai Valley v3 (%s)" % ProjectSettings.get_setting("application/config/version"),
		"owner": {
			"author_id": String(owner_meta.get("author_id", "local_creator")),
			"home_title": String(owner_meta.get("home_title", scene_dict.get("title", "未命名家园")))
		},
		"stats": {
			"block_count": blocks_arr.size(),
			"building_count": (scene_dict.get("buildings", []) as Array).size(),
			"link_count": (scene_dict.get("asset_links", []) as Array).size(),
			"embedded_blueprint_count": embedded_bps.size(),
			"embedded_resident_count": embedded_residents.size(),
			"manifest_asset_types": asset_manifest.size(),
			"content_hash": str(bundle_json_preview.hash())
		},
		"embedded_blueprints": embedded_bps,
		"embedded_catalog_capabilities": embedded_caps,
		"embedded_residents": embedded_residents,
		"asset_manifest": asset_manifest,
		"scene": scene_dict
	}


static func prepare_and_sanitize_guest_bundle(
	payload: Dictionary,
	catalog: ValleyCatalog,
	capability_bus: ValleyCapabilityBus,
	persist_custom_bps: bool = false,
	character_registry: ValleyCharacterRegistry = null
) -> Dictionary:
	if catalog == null:
		return {"ok": false, "msg": "Catalog missing"}

	var char_reg: ValleyCharacterRegistry = character_registry if character_registry != null else ValleyCharacterRegistry.get_shared(catalog)

	var is_wrapped: bool = payload.has("scene") and (payload["scene"] is Dictionary)
	var raw_scene: Dictionary = (payload["scene"] as Dictionary).duplicate(true) if is_wrapped else payload.duplicate(true)
	var embedded_bps: Dictionary = payload.get("embedded_blueprints", {}) if (is_wrapped and payload.get("embedded_blueprints", null) is Dictionary) else {}
	var embedded_caps: Dictionary = payload.get("embedded_catalog_capabilities", {}) if (is_wrapped and payload.get("embedded_catalog_capabilities", null) is Dictionary) else {}
	var embedded_res: Dictionary = payload.get("embedded_residents", {}) if (is_wrapped and payload.get("embedded_residents", null) is Dictionary) else {}
	var manifest: Dictionary = payload.get("asset_manifest", {}) if (is_wrapped and payload.get("asset_manifest", null) is Dictionary) else {}

	var registered_bps: Array[String] = []
	var proxy_bps: Array[String] = []
	var registered_residents: Array[String] = []
	var proxy_residents: Array[String] = []
	var sanitized_fixes: int = 0

	# A5: 访客会话隔离层——进入新访客家园前先清空上一次访客覆写、临时蓝图与临时角色，绝不污染本地全局目录!
	if capability_bus != null:
		capability_bus.clear_guest_overrides()
	if not persist_custom_bps:
		catalog.clear_guest_blueprints()
	if char_reg != null:
		char_reg.clear_guest_characters()

	# 1. 热注册内嵌自制 UGC 家具/建筑蓝图 (默认挂载到访客隔离层，返回本地家园即自动卸载!)
	for bid_k in embedded_bps.keys():
		var bp_v: Variant = embedded_bps[bid_k]
		if bp_v is Dictionary:
			var bp_d: Dictionary = (bp_v as Dictionary).duplicate(true)
			if not bp_d.has("id"):
				bp_d["id"] = String(bid_k)
			var clean_bp: Dictionary = _sanitize_blueprint_dict(bp_d, catalog)
			var reg_id: String = catalog.register_ugc_blueprint(clean_bp, true) if persist_custom_bps else catalog.register_guest_blueprint(clean_bp)
			if not reg_id.is_empty():
				registered_bps.append(reg_id)

	# 1B. 热注册内嵌自定义角色包 (46px 严锁校验 + #000000 纯黑安全抬升 + 访客会话隔离)
	if char_reg != null:
		var guest_char_cnt: int = 0
		for cid_k in embedded_res.keys():
			if guest_char_cnt >= MAX_GUEST_RESIDENTS:
				sanitized_fixes += 1
				break
			var pack_v: Variant = embedded_res[cid_k]
			if pack_v is Dictionary:
				var pd: Dictionary = pack_v
				var sp_in: Dictionary = (pd.get("spec", {}) as Dictionary).duplicate(true) if pd.get("spec", null) is Dictionary else {}
				if not sp_in.has("id"):
					sp_in["id"] = ValleyCharacterValidator.sanitize_char_id(String(cid_k))
				var tex_b64: Dictionary = pd.get("textures_b64", {}) if pd.get("textures_b64", null) is Dictionary else {}
				var reg_c: Dictionary = char_reg.register_custom_from_b64_payload(
					sp_in, tex_b64, persist_custom_bps, not persist_custom_bps, true
				)
				if bool(reg_c.get("ok", false)):
					registered_residents.append(String(reg_c["char_id"]))
					sanitized_fixes += int(reg_c.get("pure_black_sanitized", 0))
					guest_char_cnt += 1
				else:
					var prox_id: String = char_reg.register_guest_proxy_character(String(cid_k), sp_in)
					proxy_residents.append(prox_id)
					sanitized_fixes += 1

	# 2. 挂载访客会话级功能契约覆写 (写入 guest_catalog_overrides，绝不覆盖本地 runtime_catalog_overrides!)
	if capability_bus != null:
		for cap_bid in embedded_caps.keys():
			if embedded_caps[cap_bid] is Dictionary:
				capability_bus.guest_catalog_overrides[String(cap_bid)] = (embedded_caps[cap_bid] as Dictionary).duplicate(true)

	# 3. 净化房间壳体与参数化建筑列表
	if raw_scene.get("room_spec", null) is Dictionary:
		var rs: Dictionary = (raw_scene["room_spec"] as Dictionary).duplicate(true)
		rs["width_m"] = _finite_f(rs.get("width_m", 16.0), 16.0, 6.0, 32.0)
		rs["depth_m"] = _finite_f(rs.get("depth_m", 10.5), 10.5, 5.0, 24.0)
		raw_scene["room_spec"] = rs

	if raw_scene.get("buildings", null) is Array:
		var clean_bldgs: Array = []
		for bv in raw_scene["buildings"]:
			if clean_bldgs.size() >= MAX_GUEST_BUILDINGS:
				sanitized_fixes += 1
				break
			if bv is Dictionary:
				var bd: Dictionary = (bv as Dictionary).duplicate(true)
				bd["pos"] = _sanitize_pos_arr(bd.get("pos", [0.0, 0.0, 0.0]))
				bd["width_m"] = _finite_f(bd.get("width_m", 4.4), 4.4, 2.2, 16.0)
				bd["depth_m"] = _finite_f(bd.get("depth_m", 3.4), 3.4, 2.2, 14.0)
				bd["floors"] = clampi(int(bd.get("floors", 1)), 1, 3)
				var wm_s: String = String(bd.get("wing_mode", "none"))
				bd["wing_mode"] = wm_s if wm_s in ["none", "left_l", "right_l", "rear_t"] else "none"
				clean_bldgs.append(bd)
		raw_scene["buildings"] = clean_bldgs

	# 4. 逐件校验家具与自制物品: 自动合成缺失代理体，确保 100% 兼容、零丢失、零断连线!
	var in_blocks: Array = raw_scene.get("blocks", []) if raw_scene.get("blocks", null) is Array else []
	var clean_blocks: Array = []
	for ev in in_blocks:
		if clean_blocks.size() >= MAX_GUEST_BLOCKS:
			sanitized_fixes += 1
			break
		if not (ev is Dictionary):
			continue
		var ed: Dictionary = (ev as Dictionary).duplicate(true)
		var bid: String = String(ed.get("id", "")).strip_edges()
		if bid.is_empty():
			sanitized_fixes += 1
			continue

		if not catalog.has_block(bid):
			var hint_d: Dictionary = manifest.get(bid, {}) if manifest.get(bid, null) is Dictionary else {}
			var proxy_bp: Dictionary = synthesize_guest_proxy_blueprint(bid, hint_d, ed, catalog)
			var pid_reg: String = catalog.register_guest_blueprint(proxy_bp)
			if not pid_reg.is_empty():
				proxy_bps.append(pid_reg)
				sanitized_fixes += 1

		var raw_p: Variant = ed.get("pos", [0.0, 0.0, 0.0])
		var safe_p: Array = _sanitize_pos_arr(raw_p)
		if raw_p != safe_p:
			sanitized_fixes += 1
		ed["pos"] = safe_p
		ed["rot_y"] = fposmod(_finite_f(ed.get("rot_y", 0.0), 0.0, -3600.0, 3600.0), 360.0)

		if ed.has("custom_remap"):
			var safe_rm: Dictionary = _sanitize_remap_dict(ed["custom_remap"], catalog)
			if safe_rm.size() != (ed["custom_remap"] as Dictionary).size() if ed["custom_remap"] is Dictionary else true:
				sanitized_fixes += 1
			if safe_rm.is_empty():
				ed.erase("custom_remap")
			else:
				ed["custom_remap"] = safe_rm

		clean_blocks.append(ed)
	raw_scene["blocks"] = clean_blocks

	# 5. 逐位校验登场居民引用: 钳位坐标并为缺失未知角色自动合成 46px 旅人斗篷像素代理角色!
	if raw_scene.get("residents_ref", null) is Array and char_reg != null:
		var clean_refs: Array = []
		for rv in raw_scene["residents_ref"]:
			if clean_refs.size() >= MAX_GUEST_RESIDENTS:
				sanitized_fixes += 1
				break
			if not (rv is Dictionary):
				continue
			var rd: Dictionary = (rv as Dictionary).duplicate(true)
			rd["pos"] = _sanitize_pos_arr(rd.get("pos", [0.0, 0.0, 0.0]))
			var cid_ref: String = char_reg.resolve_char_id_from_ref(rd)
			if not cid_ref.is_empty() and not char_reg.has_character(cid_ref):
				var prox_cid: String = char_reg.register_guest_proxy_character(cid_ref, rd)
				if not proxy_residents.has(prox_cid):
					proxy_residents.append(prox_cid)
				sanitized_fixes += 1
			clean_refs.append(rd)
		raw_scene["residents_ref"] = clean_refs

	if raw_scene.get("asset_links", null) is Array:
		var in_links: Array = raw_scene["asset_links"]
		if in_links.size() > MAX_GUEST_LINKS:
			raw_scene["asset_links"] = in_links.slice(0, MAX_GUEST_LINKS)
			sanitized_fixes += 1

	return {
		"ok": true,
		"scene_dict": raw_scene,
		"registered_blueprints": registered_bps,
		"synthesized_proxies": proxy_bps,
		"registered_residents": registered_residents,
		"synthesized_resident_proxies": proxy_residents,
		"sanitized_fixes": sanitized_fixes
	}
