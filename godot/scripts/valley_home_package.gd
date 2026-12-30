extends RefCounted
class_name ValleyHomePackage
## Mai Valley v3 (HomeBundle v2) · 跨玩家家园串门 CAS 内容寻址协议、PaletteMeshBlob 量化网格打包器、全屋防炸房预算门禁与零丢失代理合成器
## 设计目标:
##   1. HomeBundle v2 内容指纹寻址 (mai_valley_home_bundle_v2, 100% 向下兼容 v1):
##      - 将所有非官方内置的自制程序化蓝图 (ugc_blueprint)、外部导入量化网格 (palette_mesh) 与自定义角色 (character_v2)
##        统一按规范化 SHA-256 映射为无冲突运行时别名 (cas_<12hex> / caschar_<12hex>)，彻底根除跨玩家同名资产覆盖与官方内置 ID 劫持!
##      - 支持单文件完整分享 (include_blobs = true) 与在线/切房差量同步 (include_blobs = false，配合 ValleyCasStore 0 流量秒命中)。
##   2. 全屋 5 维防炸房硬预算门禁:
##      - 单件网格 <= 1,500 三角面、全屋未合批独立自定义网格 <= 180,000 三角面、唯一程序化变体 <= 96 种 (保护 MultiMesh 合批池)、
##        全屋生成 OmniLight3D 节点 <= 64 盏 (超出仅保留灯罩暖光自发光)、单包 <= 128 KB / 整包 <= 2 MB 防压缩炸弹。
##   3. 0ms 礼盒代理占位与分帧无感热替换支持:
##      - 清单完整保留 surface_planes 与 sockets，第 0 帧礼盒代理即可精确承托桌面茶杯 (surface_binding 零脱落) 与居民落座，
##        随后交由 ValleySceneLoader 在后台线程解码并按每帧 <= 2.0ms 预算无感热替换为真实网格!

const SCHEMA_ID_V1: String = "mai_valley_home_bundle_v1"
const SCHEMA_ID_V2: String = "mai_valley_home_bundle_v2"
const SCHEMA_ID: String = SCHEMA_ID_V2
const SUPPORTED_SCHEMAS: Array[String] = [SCHEMA_ID_V1, SCHEMA_ID_V2]

const MAX_GUEST_BLOCKS: int = 2048
const MAX_GUEST_BUILDINGS: int = 32
const MAX_GUEST_LINKS: int = 512
const MAX_GUEST_RESIDENTS: int = 12
const MAX_LIGHTS_PER_BLUEPRINT: int = 3

# HomeBundle v2 全屋防炸房硬预算
const MAX_TRIS_PER_CUSTOM_MESH: int = 1500
const MAX_GUEST_ROOM_TOTAL_TRIS: int = 180000
const MAX_GUEST_UNIQUE_MESH_VARIANTS: int = 96
const MAX_GUEST_TOTAL_LIGHT_NODES: int = 64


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


static func _sanitize_surface_planes(raw_planes: Variant, sx: float, sy: float, sz: float, is_surface_host: bool) -> Array:
	var out: Array = []
	if raw_planes is Array:
		for pv in raw_planes:
			if out.size() >= 6:
				break
			if pv is Dictionary:
				var pd: Dictionary = pv
				var min_x: float = snappedf(_finite_f(pd.get("min_x", -sx * 0.46), -sx * 0.46, -8.0, 8.0), 0.005)
				var max_x: float = snappedf(_finite_f(pd.get("max_x", sx * 0.46), sx * 0.46, min_x + 0.02, 8.0), 0.005)
				var min_z: float = snappedf(_finite_f(pd.get("min_z", -sz * 0.46), -sz * 0.46, -8.0, 8.0), 0.005)
				var max_z: float = snappedf(_finite_f(pd.get("max_z", sz * 0.46), sz * 0.46, min_z + 0.02, 8.0), 0.005)
				out.append({
					"id": String(pd.get("id", "top" if out.is_empty() else ("plane_%d" % out.size()))),
					"y": snappedf(_finite_f(pd.get("y", sy), sy, -4.0, 12.0), 0.001),
					"min_x": min_x,
					"max_x": max_x,
					"min_z": min_z,
					"max_z": max_z
				})
	if out.is_empty() and is_surface_host:
		out.append({
			"id": "top",
			"y": snappedf(sy, 0.001),
			"min_x": snappedf(-sx * 0.48, 0.005),
			"max_x": snappedf(sx * 0.48, 0.005),
			"min_z": snappedf(-sz * 0.48, 0.005),
			"max_z": snappedf(sz * 0.48, 0.005)
		})
	return out


static func _sanitize_lights_array(raw_lights: Variant) -> Array:
	var clean_lights: Array = []
	if not (raw_lights is Array):
		return clean_lights
	for lv in raw_lights:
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
	return clean_lights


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

	if bp.has("lights"):
		bp["lights"] = _sanitize_lights_array(bp["lights"])
	if bp.has("declarative_lights"):
		bp["declarative_lights"] = _sanitize_lights_array(bp["declarative_lights"])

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
	## 为本地缺失或后台加载中的外部资产动态合成等比例 39x5 色板 3D 像素代理积木，完整保留 surface_planes 与 sockets!
	var sz_arr: Array = hint_meta.get("size", [0.92, 0.96, 0.86])
	var sx: float = _finite_f(sz_arr[0] if sz_arr.size() > 0 else 0.92, 0.92, 0.24, 6.0)
	var sy: float = _finite_f(sz_arr[1] if sz_arr.size() > 1 else 0.96, 0.96, 0.20, 5.2)
	var sz: float = _finite_f(sz_arr[2] if sz_arr.size() > 2 else 0.86, 0.86, 0.24, 6.0)
	var mount_m: String = String(hint_meta.get("mount", "ground"))
	if not (mount_m in ["ground", "wall", "surface"]):
		mount_m = "ground"

	var custom_cap: Dictionary = sample_entry.get("custom_capabilities", {}) if sample_entry.get("custom_capabilities", null) is Dictionary else {}
	var tags: Array = hint_meta.get("tags", custom_cap.get("tags", []))
	var origin_hint: String = String(hint_meta.get("origin_id", missing_id)).to_lower()
	var is_seat: bool = tags.has("seating") or ("chair" in origin_hint) or ("bench" in origin_hint) or ("sofa" in origin_hint)
	var is_lamp: bool = tags.has("lighting") or ("lamp" in origin_hint) or ("lantern" in origin_hint) or (hint_meta.get("lights", []) is Array and not (hint_meta.get("lights", []) as Array).is_empty())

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
		prims.append({"kind": "chamfer_box", "size": [sx, sy * 0.86, sz], "pos": [0.0, sy * 0.43, 0.0], "ramp": body_ramp, "bevel": 0.03})
		prims.append({"kind": "chamfer_box", "size": [sx + 0.04, sy * 0.16, sz + 0.04], "pos": [0.0, sy * 0.90, 0.0], "ramp": trim_ramp, "bevel": 0.025})
		prims.append({"kind": "chamfer_box", "size": [minf(sx * 0.28, 0.24), minf(sy * 0.22, 0.18), 0.06], "pos": [0.0, sy * 0.78, sz * 0.5 + 0.02], "ramp": "brass_gold", "bevel": 0.01})

	var sockets: Array = (hint_meta.get("sockets", []) as Array).duplicate(true) if hint_meta.get("sockets", null) is Array else []
	if sockets.is_empty() and is_seat:
		sockets = [{"type": "seat", "offset": [0.0, clampf(sy * 0.48, 0.36, 0.72), 0.06], "facing_deg": 0.0}]

	var lights: Array = _sanitize_lights_array(hint_meta.get("lights", []))
	if lights.is_empty() and is_lamp:
		lights.append({"mode": "night", "color": "#FFCA70", "energy": 1.05, "range": 5.0, "offset": [0.0, sy * 0.78, 0.0]})

	var is_surf_host: bool = bool(hint_meta.get("is_surface_host", (hint_meta.get("surface_planes", []) is Array and not (hint_meta.get("surface_planes", []) as Array).is_empty()) or (sy >= 0.55 and sy <= 1.25 and sx >= 0.65)))
	var surf_planes: Array = _sanitize_surface_planes(hint_meta.get("surface_planes", []), sx, sy, sz, is_surf_host)

	return {
		"id": missing_id,
		"label": String(hint_meta.get("label", "访客造物·" + missing_id.substr(0, mini(10, missing_id.length())))),
		"category": "wall_mount" if mount_m == "wall" else "ugc_procedural",
		"mount": mount_m,
		"glass_mode": String(hint_meta.get("glass_mode", "warm")),
		"is_surface_host": is_surf_host,
		"surface_planes": surf_planes,
		"hidden_in_drawer": true,
		"is_guest_proxy": true,
		"primitives": prims,
		"sockets": sockets,
		"lights": lights
	}


static func _export_legacy_v1_bundle(
	scene_loader: Node,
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
				"surface_planes": (b_meta.get("surface_planes", []) as Array).duplicate(true),
				"sockets": (b_meta.get("sockets", []) as Array).duplicate(true),
				"tags": (cap_spec.get("tags", []) as Array).duplicate()
			}
		if not catalog.is_builtin_block(bid) and catalog.is_ugc_procedural(bid) and not embedded_bps.has(bid):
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
		"schema": SCHEMA_ID_V1,
		"engine": "Mai Valley v3 (%s)" % ProjectSettings.get_setting("application/config/version"),
		"owner": {
			"author_id": String(owner_meta.get("author_id", "local_creator")),
			"home_title": String(owner_meta.get("home_title", scene_dict.get("title", "未命名家园"))),
			"hemisphere": String(owner_meta.get("hemisphere", "")),
			"fixed_offset_sec": int(owner_meta.get("fixed_offset_sec", 0)),
			"world_seed": int(owner_meta.get("world_seed", 0)),
			"stocked_fish": (owner_meta.get("stocked_fish", []) as Array).duplicate(true) if owner_meta.get("stocked_fish", null) is Array else []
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


static func export_portable_home_bundle(
	scene_loader: Node,
	catalog: ValleyCatalog,
	owner_meta: Dictionary = {},
	version: int = 2,
	include_blobs: bool = true
) -> Dictionary:
	if version == 1:
		return _export_legacy_v1_bundle(scene_loader, catalog, owner_meta)
	return export_portable_home_bundle_v2(scene_loader, catalog, owner_meta, include_blobs)


static func export_portable_home_bundle_v2(
	scene_loader: Node,
	catalog: ValleyCatalog,
	owner_meta: Dictionary = {},
	include_blobs: bool = true,
	cas_store: ValleyCasStore = null
) -> Dictionary:
	var cas: ValleyCasStore = cas_store if cas_store != null else ValleyCasStore.get_shared()
	var scene_dict: Dictionary = scene_loader.serialize_scene_dict()
	var asset_manifest: Dictionary = {}
	var resident_manifest: Dictionary = {}
	var cas_blobs: Dictionary = {}
	var embedded_caps: Dictionary = {}
	var required_cas_hashes: Array[String] = []
	var id_to_alias: Dictionary = {}

	var blocks_arr: Array = scene_dict.get("blocks", [])
	for bv in blocks_arr:
		if not (bv is Dictionary):
			continue
		var bd: Dictionary = bv
		var orig_bid: String = String(bd.get("id", ""))
		if orig_bid.is_empty() or not catalog.has_block(orig_bid):
			continue
		var b_meta: Dictionary = catalog.get_block(orig_bid)
		var sz_v: Vector3 = catalog.get_block_size_vec(orig_bid)
		var cap_spec: Dictionary = scene_loader.capability_bus.resolve_base_capability_spec(orig_bid) if scene_loader.capability_bus != null else {}
		var is_builtin_b: bool = catalog.is_builtin_block(orig_bid) and not bool(b_meta.get("force_cas_export", false))

		var effective_id: String = orig_bid
		if not is_builtin_b:
			if id_to_alias.has(orig_bid):
				effective_id = String(id_to_alias[orig_bid])
			elif catalog.is_ugc_procedural(orig_bid):
				var bp_env: Dictionary = ValleyCasStore.pack_blueprint_envelope(b_meta)
				var bp_hash: String = String(bp_env["cas_hash"])
				effective_id = ValleyCasStore.alias_for_hash(bp_hash, "cas_")
				id_to_alias[orig_bid] = effective_id
				cas.put_blob(bp_hash, bp_env, true)
				if not required_cas_hashes.has(bp_hash):
					required_cas_hashes.append(bp_hash)
				if include_blobs:
					cas_blobs[bp_hash] = bp_env
				asset_manifest[effective_id] = {
					"cas_hash": bp_hash,
					"kind": "ugc_blueprint",
					"origin_id": String(b_meta.get("origin_id", orig_bid)),
					"label": String(b_meta.get("label", orig_bid)),
					"mount": String(b_meta.get("mount", "ground")),
					"glass_mode": String(b_meta.get("glass_mode", "warm")),
					"size": [snappedf(sz_v.x, 0.01), snappedf(sz_v.y, 0.01), snappedf(sz_v.z, 0.01)],
					"is_surface_host": bool(b_meta.get("is_surface_host", false)),
					"surface_planes": (b_meta.get("surface_planes", []) as Array).duplicate(true),
					"sockets": (b_meta.get("sockets", []) as Array).duplicate(true),
					"lights": (b_meta.get("lights", []) as Array).duplicate(true),
					"tags": (cap_spec.get("tags", []) as Array).duplicate()
				}
			else:
				var mvpm_bytes: PackedByteArray = catalog.export_block_mvpm_bytes(orig_bid)
				if not mvpm_bytes.is_empty():
					var pm_env: Dictionary = ValleyCasStore.pack_palette_mesh_envelope(mvpm_bytes)
					var pm_hash: String = String(pm_env["cas_hash"])
					effective_id = ValleyCasStore.alias_for_hash(pm_hash, "cas_")
					id_to_alias[orig_bid] = effective_id
					cas.put_blob(pm_hash, pm_env, true)
					if not required_cas_hashes.has(pm_hash):
						required_cas_hashes.append(pm_hash)
					if include_blobs:
						cas_blobs[pm_hash] = pm_env
					asset_manifest[effective_id] = {
						"cas_hash": pm_hash,
						"kind": "palette_mesh",
						"origin_id": String(b_meta.get("origin_id", orig_bid)),
						"label": String(b_meta.get("label", orig_bid)),
						"mount": String(b_meta.get("mount", "ground")),
						"glass_mode": String(b_meta.get("glass_mode", "warm")),
						"size": [snappedf(sz_v.x, 0.01), snappedf(sz_v.y, 0.01), snappedf(sz_v.z, 0.01)],
						"tri_count": int(b_meta.get("tri_count", 0)),
						"is_surface_host": bool(b_meta.get("is_surface_host", false)),
						"is_wall_host": bool(b_meta.get("is_wall_host", false)),
						"is_flat_floor": bool(b_meta.get("is_flat_floor", false)),
						"surface_planes": (b_meta.get("surface_planes", []) as Array).duplicate(true),
						"sockets": (b_meta.get("sockets", []) as Array).duplicate(true),
						"lights": (b_meta.get("lights", []) as Array).duplicate(true),
						"variants": (b_meta.get("variants", {"default": {}}) as Dictionary).duplicate(true),
						"tags": (cap_spec.get("tags", []) as Array).duplicate()
					}

		bd["id"] = effective_id
		if is_builtin_b and not asset_manifest.has(effective_id):
			asset_manifest[effective_id] = {
				"kind": "builtin",
				"label": String(b_meta.get("label", effective_id)),
				"source": String(b_meta.get("source", "glb")),
				"mount": String(b_meta.get("mount", "ground")),
				"size": [snappedf(sz_v.x, 0.01), snappedf(sz_v.y, 0.01), snappedf(sz_v.z, 0.01)],
				"is_surface_host": bool(b_meta.get("is_surface_host", false)),
				"surface_planes": (b_meta.get("surface_planes", []) as Array).duplicate(true),
				"sockets": (b_meta.get("sockets", []) as Array).duplicate(true),
				"tags": (cap_spec.get("tags", []) as Array).duplicate()
			}

		if scene_loader.capability_bus != null and not embedded_caps.has(effective_id):
			if scene_loader.capability_bus.guest_catalog_overrides.has(orig_bid):
				embedded_caps[effective_id] = (scene_loader.capability_bus.guest_catalog_overrides[orig_bid] as Dictionary).duplicate(true)
			elif scene_loader.capability_bus.runtime_catalog_overrides.has(orig_bid):
				embedded_caps[effective_id] = (scene_loader.capability_bus.runtime_catalog_overrides[orig_bid] as Dictionary).duplicate(true)

	var char_reg: ValleyCharacterRegistry = scene_loader.character_registry if scene_loader.get("character_registry") != null else ValleyCharacterRegistry.get_shared(catalog)
	if char_reg != null and scene_dict.get("residents_ref", null) is Array:
		var char_id_to_alias: Dictionary = {}
		for ref_v in scene_dict["residents_ref"]:
			if not (ref_v is Dictionary):
				continue
			var rd: Dictionary = ref_v
			var cid: String = char_reg.resolve_char_id_from_ref(rd)
			if cid.is_empty() or char_reg.is_builtin(cid):
				continue
			var c_alias: String = ""
			if char_id_to_alias.has(cid):
				c_alias = String(char_id_to_alias[cid])
			else:
				var exported_char: Dictionary = char_reg.export_character_for_bundle(cid)
				if exported_char.is_empty():
					continue
				var c_env: Dictionary = ValleyCasStore.pack_character_envelope(exported_char)
				var c_hash: String = String(c_env["cas_hash"])
				c_alias = ValleyCasStore.alias_for_hash(c_hash, "caschar_")
				char_id_to_alias[cid] = c_alias
				cas.put_blob(c_hash, c_env, true)
				if not required_cas_hashes.has(c_hash):
					required_cas_hashes.append(c_hash)
				if include_blobs:
					cas_blobs[c_hash] = c_env
				var sp_meta: Dictionary = exported_char.get("spec", {}) if exported_char.get("spec", null) is Dictionary else {}
				resident_manifest[c_alias] = {
					"cas_hash": c_hash,
					"kind": "character_v2",
					"origin_id": cid,
					"name": String(sp_meta.get("name", cid))
				}
			rd["char_id"] = c_alias
			rd.erase("sprite")

	var content_sig: String = ValleyCasStore.sha256_string(ValleyCasStore.canonicalize_variant(scene_dict, {}))
	var owner_out: Dictionary = {
		"author_id": String(owner_meta.get("author_id", "local_creator")),
		"home_title": String(owner_meta.get("home_title", scene_dict.get("title", "未命名家园"))),
	}
	if owner_meta.has("hemisphere") and not String(owner_meta.get("hemisphere", "")).is_empty():
		owner_out["hemisphere"] = String(owner_meta["hemisphere"])
	if owner_meta.has("fixed_offset_sec"):
		owner_out["fixed_offset_sec"] = int(owner_meta["fixed_offset_sec"])
	if owner_meta.has("world_seed"):
		owner_out["world_seed"] = int(owner_meta["world_seed"])
	if owner_meta.has("stocked_fish") and owner_meta["stocked_fish"] is Array:
		owner_out["stocked_fish"] = (owner_meta["stocked_fish"] as Array).duplicate(true)
	var out_bundle: Dictionary = {
		"schema": SCHEMA_ID_V2,
		"engine": "Mai Valley v3 (%s)" % ProjectSettings.get_setting("application/config/version"),
		"owner": owner_out,
		"stats": {
			"block_count": blocks_arr.size(),
			"building_count": (scene_dict.get("buildings", []) as Array).size(),
			"link_count": (scene_dict.get("asset_links", []) as Array).size(),
			"embedded_blueprint_count": id_to_alias.size(),
			"embedded_resident_count": resident_manifest.size(),
			"cas_asset_count": id_to_alias.size(),
			"cas_resident_count": resident_manifest.size(),
			"required_cas_count": required_cas_hashes.size(),
			"cas_blob_count": cas_blobs.size(),
			"include_blobs": include_blobs,
			"manifest_asset_types": asset_manifest.size(),
			"content_hash": content_sig
		},
		"required_cas_hashes": required_cas_hashes,
		"asset_manifest": asset_manifest,
		"resident_manifest": resident_manifest,
		"embedded_catalog_capabilities": embedded_caps,
		"scene": scene_dict
	}
	if include_blobs:
		out_bundle["cas_blobs"] = cas_blobs
	return out_bundle


static func _estimate_blueprint_tris(bp: Dictionary, catalog: ValleyCatalog = null) -> int:
	var lint_res: Dictionary = UgcProceduralAssetBuilder.lint_blueprint(catalog, bp)
	if not bool(lint_res.get("ok", false)):
		return MAX_TRIS_PER_CUSTOM_MESH + 1
	var tri_cnt: int = int(lint_res.get("triangle_count", 0))
	if tri_cnt <= 0:
		return MAX_TRIS_PER_CUSTOM_MESH + 1
	return tri_cnt


static func _sanitize_char_id(raw_id: String) -> String:
	var s: String = raw_id.strip_edges().to_lower()
	var out: String = ""
	for i in range(s.length()):
		var ch: String = s.substr(i, 1)
		var code: int = ch.unicode_at(0)
		var is_az: bool = (code >= 97 and code <= 122)
		var is_09: bool = (code >= 48 and code <= 57)
		if is_az or is_09 or ch == "_":
			out += ch
		elif ch == "-" or ch == " ":
			out += "_"
	while "__" in out:
		out = out.replace("__", "_")
	out = out.trim_prefix("_").trim_suffix("_")
	if out.length() > 36:
		out = out.substr(0, 36)
	return out


static func _authoritative_bp_light_count(clean_bp: Dictionary) -> int:
	var dl_v: Variant = clean_bp.get("declarative_lights", null)
	if dl_v is Array and not (dl_v as Array).is_empty():
		return (dl_v as Array).size()
	var l_v: Variant = clean_bp.get("lights", null)
	if l_v is Array:
		return (l_v as Array).size()
	return 0


static func prepare_and_sanitize_guest_bundle(
	payload: Dictionary,
	catalog: ValleyCatalog,
	capability_bus: Variant = null,
	persist_custom_bps: bool = false,
	character_registry: ValleyCharacterRegistry = null,
	defer_heavy_hydration: bool = false,
	cas_store: ValleyCasStore = null
) -> Dictionary:
	if catalog == null:
		return {"ok": false, "msg": "Catalog missing"}

	var cas: ValleyCasStore = cas_store if cas_store != null else ValleyCasStore.get_shared()
	var char_reg: ValleyCharacterRegistry = character_registry if character_registry != null else ValleyCharacterRegistry.get_shared(catalog)

	# Security (S1-P0-49): NEVER let untrusted remote payload["progressive_hydration"] force deferred hydration!
	var is_wrapped: bool = payload.has("scene") and (payload["scene"] is Dictionary)
	var schema_str: String = String(payload.get("schema", SCHEMA_ID_V1)) if is_wrapped else "raw_scene"
	var raw_scene: Dictionary = (payload["scene"] as Dictionary).duplicate(true) if is_wrapped else payload.duplicate(true)
	var embedded_bps: Dictionary = payload.get("embedded_blueprints", {}) if (is_wrapped and payload.get("embedded_blueprints", null) is Dictionary) else {}
	var embedded_caps: Dictionary = payload.get("embedded_catalog_capabilities", {}) if (is_wrapped and payload.get("embedded_catalog_capabilities", null) is Dictionary) else {}
	var embedded_res: Dictionary = payload.get("embedded_residents", {}) if (is_wrapped and payload.get("embedded_residents", null) is Dictionary) else {}
	var manifest: Dictionary = payload.get("asset_manifest", {}) if (is_wrapped and payload.get("asset_manifest", null) is Dictionary) else {}
	var res_manifest: Dictionary = payload.get("resident_manifest", {}) if (is_wrapped and payload.get("resident_manifest", null) is Dictionary) else {}
	var cas_blobs: Dictionary = payload.get("cas_blobs", {}) if (is_wrapped and payload.get("cas_blobs", null) is Dictionary) else {}

	var registered_bps: Array[String] = []
	var registered_palette_meshes: Array[String] = []
	var proxy_bps: Array[String] = []
	var deferred_hydrations: Array[Dictionary] = []
	var pending_cas_aliases: Dictionary = {} # cas_hash -> {"alias": String, "meta": Dictionary, "kind": String}
	var registered_residents: Array[String] = []
	var proxy_residents: Array[String] = []
	var sanitized_fixes: int = 0
	var blocked_builtin_overrides: int = 0
	var cas_hits: int = 0
	var cas_misses: int = 0
	var rejected_cas_blobs: Dictionary = {}
	var room_custom_tris_used: int = 0
	var authoritative_light_counts: Dictionary = {} # block_id -> int (hydrated light count)
	var budget_downgraded_meshes: int = 0
	var budget_clamped_variants: int = 0
	var budget_downgraded_lights: int = 0

	# 0. 清空上一次访客会话隔离层，确保零交叉污染!
	if capability_bus != null:
		capability_bus.clear_guest_overrides()
	if not persist_custom_bps:
		catalog.clear_guest_assets()
	if char_reg != null:
		char_reg.clear_guest_characters()

	# 1. 先记录进入本次包之前本地 CAS 已经拥有的指纹，从而精准统计真缓存命中 (cas_hits) 与新写入/缺失 (cas_misses)
	var pre_cached_hashes: Dictionary = {}
	for aid_k in manifest.keys():
		if manifest[aid_k] is Dictionary:
			var ch: String = String((manifest[aid_k] as Dictionary).get("cas_hash", "")).strip_edges().to_lower()
			if not ch.is_empty() and cas.has_blob(ch, false):
				pre_cached_hashes[ch] = true
	for r_alias_k in res_manifest.keys():
		if res_manifest[r_alias_k] is Dictionary:
			var rch: String = String((res_manifest[r_alias_k] as Dictionary).get("cas_hash", "")).strip_edges().to_lower()
			if not rch.is_empty() and cas.has_blob(rch, false):
				pre_cached_hashes[rch] = true

	if not cas_blobs.is_empty():
		var batch_put: Dictionary = cas.put_blobs_batch(cas_blobs, persist_custom_bps)
		if batch_put.get("rejected", null) is Dictionary:
			rejected_cas_blobs = (batch_put["rejected"] as Dictionary).duplicate()
			sanitized_fixes += rejected_cas_blobs.size()
		elif not bool(batch_put.get("ok", false)):
			# 整包超过 2MB 总预算时拒绝内嵌 cas_blobs，全部安全退回等尺寸像素礼盒代理
			rejected_cas_blobs["_bundle"] = String(batch_put.get("reason", "bundle_rejected"))
			sanitized_fixes += 1

	# 1A. 处理 HomeBundle v2 CAS 资产清单 (ugc_blueprint + palette_mesh)
	for aid_k in manifest.keys():
		var aid: String = String(aid_k).strip_edges()
		if aid.is_empty() or not (manifest[aid_k] is Dictionary):
			continue
		var m_entry: Dictionary = manifest[aid_k]
		var kind_s: String = String(m_entry.get("kind", ""))
		var cas_hash: String = String(m_entry.get("cas_hash", "")).strip_edges().to_lower()
		if kind_s == "builtin" or cas_hash.is_empty():
			continue
		if catalog.is_builtin_block(aid):
			blocked_builtin_overrides += 1
			sanitized_fixes += 1
			continue

		if pre_cached_hashes.has(cas_hash):
			cas_hits += 1
		else:
			cas_misses += 1

		var unpacked: Dictionary = cas.get_unpacked(cas_hash, true)
		if not bool(unpacked.get("ok", false)):
			var miss_proxy: Dictionary = synthesize_guest_proxy_blueprint(aid, m_entry, {}, catalog)
			var pid_miss: String = catalog.register_guest_blueprint(miss_proxy)
			if not pid_miss.is_empty():
				proxy_bps.append(pid_miss)
				pending_cas_aliases[cas_hash] = {"alias": aid, "meta": m_entry.duplicate(true), "kind": kind_s}
			sanitized_fixes += 1
			continue

		var u_kind: String = String(unpacked.get("kind", kind_s))
		if u_kind == "ugc_blueprint":
			var bp_raw: Dictionary = (unpacked.get("blueprint", {}) as Dictionary).duplicate(true)
			bp_raw["id"] = aid
			bp_raw["origin_id"] = String(m_entry.get("origin_id", aid))
			bp_raw["cas_hash"] = cas_hash
			bp_raw["hidden_in_drawer"] = not persist_custom_bps
			var clean_bp_v2: Dictionary = _sanitize_blueprint_dict(bp_raw, catalog)
			var est_tris: int = _estimate_blueprint_tris(clean_bp_v2, catalog)
			if est_tris > MAX_TRIS_PER_CUSTOM_MESH or room_custom_tris_used + est_tris > MAX_GUEST_ROOM_TOTAL_TRIS:
				budget_downgraded_meshes += 1
				sanitized_fixes += 1
				var bgt_proxy: Dictionary = synthesize_guest_proxy_blueprint(aid, m_entry, {}, catalog)
				var pid_bgt: String = catalog.register_guest_blueprint(bgt_proxy)
				if not pid_bgt.is_empty():
					proxy_bps.append(pid_bgt)
				continue
			room_custom_tris_used += est_tris
			authoritative_light_counts[aid] = _authoritative_bp_light_count(clean_bp_v2)

			if defer_heavy_hydration and not persist_custom_bps:
				var stage0_proxy: Dictionary = synthesize_guest_proxy_blueprint(aid, m_entry, {}, catalog)
				catalog.register_guest_blueprint(stage0_proxy)
				deferred_hydrations.append({
					"alias": aid,
					"cas_hash": cas_hash,
					"kind": "ugc_blueprint",
					"blueprint": clean_bp_v2,
					"meta": m_entry.duplicate(true),
					"persist": false
				})
				registered_bps.append(aid)
			else:
				var reg_id_v2: String = catalog.register_ugc_blueprint(clean_bp_v2, true) if persist_custom_bps else catalog.register_guest_blueprint(clean_bp_v2)
				if not reg_id_v2.is_empty():
					registered_bps.append(reg_id_v2)

		elif u_kind == "palette_mesh":
			var mvpm_bytes: PackedByteArray = unpacked.get("mvpm_bytes", PackedByteArray())
			var meta_ov: Dictionary = m_entry.duplicate(true)
			meta_ov["cas_hash"] = cas_hash
			meta_ov["lights"] = _sanitize_lights_array(meta_ov.get("lights", []))
			if meta_ov.has("variants") and meta_ov["variants"] is Dictionary:
				var v_clean: Dictionary = {"default": {}}
				for vk in (meta_ov["variants"] as Dictionary).keys():
					if (meta_ov["variants"] as Dictionary)[vk] is Dictionary:
						v_clean[String(vk)] = _sanitize_remap_dict((meta_ov["variants"] as Dictionary)[vk], catalog)
				meta_ov["variants"] = v_clean

			# Security (S1-P0-49): NEVER trust attacker-supplied m_entry.tri_count — decode mvpm_bytes authoritatively!
			var decoded_pm: Dictionary = ValleyPaletteMesh.decode_surface_arrays(mvpm_bytes, catalog.ramp_row_to_name)
			var actual_tris: int = int(decoded_pm.get("tri_count", 0)) if bool(decoded_pm.get("ok", false)) else (MAX_TRIS_PER_CUSTOM_MESH + 1)
			if not bool(decoded_pm.get("ok", false)) or actual_tris <= 0 or actual_tris > MAX_TRIS_PER_CUSTOM_MESH or room_custom_tris_used + actual_tris > MAX_GUEST_ROOM_TOTAL_TRIS:
				budget_downgraded_meshes += 1
				sanitized_fixes += 1
				var pm_bgt_proxy: Dictionary = synthesize_guest_proxy_blueprint(aid, m_entry, {}, catalog)
				var pid_pmb: String = catalog.register_guest_blueprint(pm_bgt_proxy)
				if not pid_pmb.is_empty():
					proxy_bps.append(pid_pmb)
				continue

			room_custom_tris_used += actual_tris
			authoritative_light_counts[aid] = (meta_ov["lights"] as Array).size()

			if defer_heavy_hydration and not persist_custom_bps and not catalog._cas_mesh_cache.has(cas_hash):
				var pm_stage0_proxy: Dictionary = synthesize_guest_proxy_blueprint(aid, m_entry, {}, catalog)
				catalog.register_guest_blueprint(pm_stage0_proxy)
				deferred_hydrations.append({
					"alias": aid,
					"cas_hash": cas_hash,
					"kind": "palette_mesh",
					"mvpm_bytes": mvpm_bytes,
					"meta": meta_ov,
					"persist": false
				})
				registered_palette_meshes.append(aid)
			else:
				var reg_pm: String = catalog.register_palette_mesh_from_decoded(
					aid, decoded_pm, mvpm_bytes, meta_ov, not persist_custom_bps, persist_custom_bps
				)
				if not reg_pm.is_empty():
					registered_palette_meshes.append(reg_pm)
					registered_bps.append(reg_pm)

	# 1B. 向下兼容 HomeBundle v1 内嵌自制 UGC 蓝图 (同样受内置写保护与三角面总预算约束!)
	for bid_k in embedded_bps.keys():
		var bid_v1: String = String(bid_k).strip_edges()
		if catalog.is_builtin_block(bid_v1):
			blocked_builtin_overrides += 1
			sanitized_fixes += 1
			continue
		var bp_v: Variant = embedded_bps[bid_k]
		if bp_v is Dictionary:
			var bp_d: Dictionary = (bp_v as Dictionary).duplicate(true)
			bp_d["id"] = bid_v1
			var clean_bp: Dictionary = _sanitize_blueprint_dict(bp_d, catalog)
			var est_t1: int = _estimate_blueprint_tris(clean_bp, catalog)
			if est_t1 > MAX_TRIS_PER_CUSTOM_MESH or room_custom_tris_used + est_t1 > MAX_GUEST_ROOM_TOTAL_TRIS:
				budget_downgraded_meshes += 1
				sanitized_fixes += 1
				var hint_v1: Dictionary = manifest.get(bid_v1, {}) if manifest.get(bid_v1, null) is Dictionary else {}
				var v1_proxy: Dictionary = synthesize_guest_proxy_blueprint(bid_v1, hint_v1, {}, catalog)
				var pid_v1_p: String = catalog.register_guest_blueprint(v1_proxy)
				if not pid_v1_p.is_empty():
					proxy_bps.append(pid_v1_p)
				continue
			room_custom_tris_used += est_t1
			authoritative_light_counts[bid_v1] = _authoritative_bp_light_count(clean_bp)
			var reg_id: String = catalog.register_ugc_blueprint(clean_bp, true) if persist_custom_bps else catalog.register_guest_blueprint(clean_bp)
			if not reg_id.is_empty():
				registered_bps.append(reg_id)

	# 1C. 处理 HomeBundle v2 CAS 角色包与 v1 内嵌自定义角色包
	if char_reg != null:
		var guest_char_cnt: int = 0
		for c_alias_k in res_manifest.keys():
			if guest_char_cnt >= MAX_GUEST_RESIDENTS:
				sanitized_fixes += 1
				break
			var c_alias: String = _sanitize_char_id(String(c_alias_k))
			if c_alias.is_empty() or not (res_manifest[c_alias_k] is Dictionary):
				sanitized_fixes += 1
				continue
			if char_reg.is_builtin(c_alias):
				blocked_builtin_overrides += 1
				sanitized_fixes += 1
				continue
			var rm_entry: Dictionary = res_manifest[c_alias_k]
			var r_hash: String = String(rm_entry.get("cas_hash", "")).strip_edges().to_lower()
			if pre_cached_hashes.has(r_hash):
				cas_hits += 1
			else:
				cas_misses += 1
			var unpacked_c: Dictionary = cas.get_unpacked(r_hash, true)
			if not bool(unpacked_c.get("ok", false)) or String(unpacked_c.get("kind", "")) != "character_v2":
				var prox_c0: String = char_reg.register_guest_proxy_character(c_alias, rm_entry)
				proxy_residents.append(prox_c0)
				pending_cas_aliases[r_hash] = {"alias": c_alias, "meta": rm_entry.duplicate(true), "kind": "character_v2"}
				sanitized_fixes += 1
				continue
			var char_payload: Dictionary = unpacked_c.get("character", {})
			var sp_c2: Dictionary = (char_payload.get("spec", {}) as Dictionary).duplicate(true) if char_payload.get("spec", null) is Dictionary else {}
			sp_c2["id"] = c_alias
			var tex_c2: Dictionary = char_payload.get("textures_b64", {}) if char_payload.get("textures_b64", null) is Dictionary else {}
			var reg_c2: Dictionary = char_reg.register_custom_from_b64_payload(
				sp_c2, tex_c2, persist_custom_bps, not persist_custom_bps, true
			)
			if bool(reg_c2.get("ok", false)):
				registered_residents.append(String(reg_c2["char_id"]))
				sanitized_fixes += int(reg_c2.get("pure_black_sanitized", 0))
				guest_char_cnt += 1
			else:
				var prox_c2: String = char_reg.register_guest_proxy_character(c_alias, sp_c2)
				proxy_residents.append(prox_c2)
				sanitized_fixes += 1

		for cid_k in embedded_res.keys():
			if guest_char_cnt >= MAX_GUEST_RESIDENTS:
				sanitized_fixes += 1
				break
			var cid_v1: String = _sanitize_char_id(String(cid_k))
			if char_reg.is_builtin(cid_v1):
				blocked_builtin_overrides += 1
				sanitized_fixes += 1
				continue
			var pack_v: Variant = embedded_res[cid_k]
			if pack_v is Dictionary:
				var pd: Dictionary = pack_v
				var sp_in: Dictionary = (pd.get("spec", {}) as Dictionary).duplicate(true) if pd.get("spec", null) is Dictionary else {}
				sp_in["id"] = cid_v1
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

	# 2. 挂载访客会话级功能契约覆写
	if capability_bus != null:
		for cap_bid in embedded_caps.keys():
			var cap_id_s: String = String(cap_bid)
			if embedded_caps[cap_bid] is Dictionary and not catalog.is_builtin_block(cap_id_s):
				capability_bus.guest_catalog_overrides[cap_id_s] = (embedded_caps[cap_bid] as Dictionary).duplicate(true)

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

	# 4. 逐件校验家具与自制物品 + 执行全屋唯一变体预算 (96 种) 与全屋点光源节点预算 (64 盏)
	var cam_focus: Vector3 = Vector3.ZERO
	if raw_scene.get("camera", null) is Dictionary and (raw_scene["camera"] as Dictionary).get("target", null) is Array:
		var ct: Array = (raw_scene["camera"] as Dictionary)["target"]
		if ct.size() >= 3:
			cam_focus = Vector3(_finite_f(ct[0], 0.0, -64.0, 64.0), _finite_f(ct[1], 0.0, -8.0, 24.0), _finite_f(ct[2], 0.0, -64.0, 64.0))

	var in_blocks: Array = raw_scene.get("blocks", []) if raw_scene.get("blocks", null) is Array else []
	var clean_blocks: Array = []
	var seen_mesh_variants: Dictionary = {}
	var light_candidates: Array = [] # [dist_sq, block_idx, light_cnt]

	for ev in in_blocks:
		if clean_blocks.size() >= MAX_GUEST_BLOCKS:
			sanitized_fixes += 1
			break
		if not (ev is Dictionary):
			continue
		var ed: Dictionary = (ev as Dictionary).duplicate(true)
		ed.erase("_suppress_omni_lights")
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

		if catalog.is_ugc_procedural(bid) and (ed.has("ugc_seed") or ed.has("ugc_params")):
			var b_def: Dictionary = catalog.get_block(bid)
			var def_seed: int = int(b_def.get("default_seed", 101))
			var cur_seed: int = int(ed.get("ugc_seed", def_seed))
			var cur_params_s: String = ValleyCasStore.canonicalize_variant(ed.get("ugc_params", {}), {})
			var var_sig: String = "%s|%d|%s" % [bid, cur_seed, cur_params_s]
			if not seen_mesh_variants.has(var_sig):
				if seen_mesh_variants.size() >= MAX_GUEST_UNIQUE_MESH_VARIANTS:
					ed["ugc_seed"] = def_seed
					ed.erase("ugc_params")
					budget_clamped_variants += 1
					sanitized_fixes += 1
				else:
					seen_mesh_variants[var_sig] = true

		if ed.has("custom_remap"):
			var safe_rm: Dictionary = _sanitize_remap_dict(ed["custom_remap"], catalog)
			if safe_rm.size() != (ed["custom_remap"] as Dictionary).size() if ed["custom_remap"] is Dictionary else true:
				sanitized_fixes += 1
			if safe_rm.is_empty():
				ed.erase("custom_remap")
			else:
				ed["custom_remap"] = safe_rm

		var b_info: Dictionary = catalog.get_block(bid)
		var l_cnt: int = _authoritative_bp_light_count(b_info)
		if authoritative_light_counts.has(bid):
			l_cnt = maxi(l_cnt, int(authoritative_light_counts[bid]))
		if bid in ["porch_awning_2m", "awning_striped_cafe_3m", "in_window_curtains_large", "window_bay_oriel", "window_round_rose", "ugc_indoor_daylight_window"]:
			l_cnt = maxi(l_cnt, 1)
		if l_cnt > 0:
			var p_vec: Vector3 = Vector3(float(safe_p[0]), float(safe_p[1]), float(safe_p[2]))
			light_candidates.append([p_vec.distance_squared_to(cam_focus), clean_blocks.size(), l_cnt])

		clean_blocks.append(ed)

	# 按离镜头焦点由近到远分配 MAX_GUEST_TOTAL_LIGHT_NODES (64 盏) 点光源节点预算
	if not light_candidates.is_empty():
		light_candidates.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
		var omni_budget_used: int = 0
		for item_l in light_candidates:
			var b_idx: int = int(item_l[1])
			var need_l: int = int(item_l[2])
			if omni_budget_used + need_l <= MAX_GUEST_TOTAL_LIGHT_NODES:
				omni_budget_used += need_l
			else:
				(clean_blocks[b_idx] as Dictionary)["_suppress_omni_lights"] = true
				budget_downgraded_lights += need_l

	raw_scene["blocks"] = clean_blocks

	# 5. 逐位校验登场居民引用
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
		"schema": schema_str,
		"scene_dict": raw_scene,
		"registered_blueprints": registered_bps,
		"registered_palette_meshes": registered_palette_meshes,
		"synthesized_proxies": proxy_bps,
		"deferred_hydrations": deferred_hydrations,
		"pending_cas_aliases": pending_cas_aliases,
		"registered_residents": registered_residents,
		"synthesized_resident_proxies": proxy_residents,
		"sanitized_fixes": sanitized_fixes,
		"blocked_builtin_overrides": blocked_builtin_overrides,
		"cas_hits": cas_hits,
		"cas_misses": cas_misses,
		"rejected_cas_blobs": rejected_cas_blobs,
		"budget_downgraded_meshes": budget_downgraded_meshes,
		"budget_clamped_variants": budget_clamped_variants,
		"budget_downgraded_lights": budget_downgraded_lights,
		"room_custom_tris_used": room_custom_tris_used
	}
