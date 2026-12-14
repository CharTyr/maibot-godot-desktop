extends SceneTree
## Mai Valley v3 · HomeBundle v2 全链路回归验收脚本 (home_bundle_v2_check.gd)
## 覆盖 6 大核心契约:
##   1. 官方内置资产写保护 (拒绝访客包篡改 wood_bridge_3m) + 跨玩家同名不同形资产 ("my_desk") CAS 指纹同屏零冲突
##   2. PaletteMeshBlob (mvpm_v1) 量化网格编解码往返、0 退化/0 翻转法线/0 描边黑带审计、超 1500 面硬门禁与 MultiMesh 合批
##   3. ValleyCasStore SHA-256 投毒拦截、防压缩炸弹、切房 0 字节 CAS 秒命中，以及冷缓存两阶段 (manifest -> cas.put_blobs) 热升级
##   4. 分帧渐进热替换 (0ms 礼盒占位 -> WorkerThreadPool 后台解码 -> 原位网格热替换) 期间桌面茶杯 surface_binding 零脱落、级联移动完好
##   5. 全屋防炸房硬预算: 110 盏自制台灯严格截断 <= 64 棵 OmniLight3D 节点且超出灯罩保持玻璃暖光自发光 + 130 随机种子变体收敛至 96 种
##   6. HomeBundle v1 向下兼容与退出串门返回本地世界后 guest 资产/角色/覆写 100% 零残留

var checks: int = 0
var failures: int = 0


func _init() -> void:
	call_deferred("_run")


func _expect(cond: bool, label: String) -> void:
	checks += 1
	if cond:
		print("PASS [HomeBundleV2] ", label)
	else:
		failures += 1
		push_error("FAIL [HomeBundleV2] " + label)
		print("FAIL [HomeBundleV2] ", label)


func _step(frames: int = 2) -> void:
	for _i in range(frames):
		await process_frame


static func _make_box_tris(sz: Vector3, ctr: Vector3, ramp_row: int, slot: int = 0) -> Array[Dictionary]:
	var h: Vector3 = sz * 0.5
	var corners: Array[Vector3] = [
		ctr + Vector3(-h.x, -h.y, -h.z),
		ctr + Vector3( h.x, -h.y, -h.z),
		ctr + Vector3( h.x,  h.y, -h.z),
		ctr + Vector3(-h.x,  h.y, -h.z),
		ctr + Vector3(-h.x, -h.y,  h.z),
		ctr + Vector3( h.x, -h.y,  h.z),
		ctr + Vector3( h.x,  h.y,  h.z),
		ctr + Vector3(-h.x,  h.y,  h.z)
	]
	var quads: Array = [
		[0, 1, 2, 3, Vector3(0, 0, -1)],
		[5, 4, 7, 6, Vector3(0, 0,  1)],
		[4, 0, 3, 7, Vector3(-1, 0, 0)],
		[1, 5, 6, 2, Vector3( 1, 0, 0)],
		[3, 2, 6, 7, Vector3(0,  1, 0)],
		[4, 5, 1, 0, Vector3(0, -1, 0)]
	]
	var out: Array[Dictionary] = []
	for q in quads:
		var p0: Vector3 = corners[q[0]]
		var p1: Vector3 = corners[q[1]]
		var p2: Vector3 = corners[q[2]]
		var p3: Vector3 = corners[q[3]]
		var n: Vector3 = q[4]
		out.append({"v0": p0, "v1": p2, "v2": p1, "normal": n, "ramp_row": ramp_row, "slot": slot, "step_col": 2})
		out.append({"v0": p0, "v1": p3, "v2": p2, "normal": n, "ramp_row": ramp_row, "slot": slot, "step_col": 2})
	return out


static func _build_sample_custom_mvpm_table() -> PackedByteArray:
	var tris: Array[Dictionary] = []
	# 桌面 (wood_oak row 2) + 镶嵌发光玻璃灯带 (window_night slot 1) + 故意传入 row 0 测试自动抬升防死黑!
	tris.append_array(_make_box_tris(Vector3(1.30, 0.08, 0.80), Vector3(0.0, 0.82, 0.0), 2, 0))
	tris.append_array(_make_box_tris(Vector3(0.36, 0.04, 0.24), Vector3(0.0, 0.85, 0.0), 14, 1))
	tris.append_array(_make_box_tris(Vector3(0.10, 0.78, 0.10), Vector3(-0.54, 0.39, -0.30), 0, 0))
	tris.append_array(_make_box_tris(Vector3(0.10, 0.78, 0.10), Vector3( 0.54, 0.39, -0.30), 3, 0))
	tris.append_array(_make_box_tris(Vector3(0.10, 0.78, 0.10), Vector3(-0.54, 0.39,  0.30), 3, 0))
	tris.append_array(_make_box_tris(Vector3(0.10, 0.78, 0.10), Vector3( 0.54, 0.39,  0.30), 3, 0))
	var meta: Dictionary = {
		"mount": "ground",
		"glass_mode": "warm",
		"is_surface_host": true,
		"surface_planes": [
			{"id": "top", "y": 0.86, "min_x": -0.60, "max_x": 0.60, "min_z": -0.36, "max_z": 0.36}
		]
	}
	return ValleyPaletteMesh.encode_from_triangles(tris, Vector3(-0.66, 0.0, -0.41), Vector3(0.66, 0.87, 0.41), meta)


static func _audit_array_mesh_clean(mesh: ArrayMesh) -> Dictionary:
	var deg: int = 0
	var inv: int = 0
	var row0_uvs: int = 0
	var tris: int = 0
	if mesh == null:
		return {"tris": 0, "deg": 1, "inv": 0, "row0_uvs": 0}
	for s_idx in range(mesh.get_surface_count()):
		var arr: Array = mesh.surface_get_arrays(s_idx)
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var norms: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var uvs: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
		var t_cnt: int = int(verts.size() / 3)
		for ti in range(t_cnt):
			tris += 1
			var v0: Vector3 = verts[ti * 3]
			var v1: Vector3 = verts[ti * 3 + 1]
			var v2: Vector3 = verts[ti * 3 + 2]
			var fc: Vector3 = (v2 - v0).cross(v1 - v0)
			if fc.length() <= 1e-7:
				deg += 1
				continue
			var avg_n: Vector3 = (norms[ti * 3] + norms[ti * 3 + 1] + norms[ti * 3 + 2]).normalized()
			if fc.normalized().dot(avg_n) < -0.15:
				inv += 1
			for ui in range(3):
				if int(floorf(uvs[ti * 3 + ui].y * 64.0)) == 0:
					row0_uvs += 1
	return {"tris": tris, "deg": deg, "inv": inv, "row0_uvs": row0_uvs}


static func _build_valid_tier0_oc_bundle(char_id: String, display_name: String, body_hex: String) -> Dictionary:
	var img: Image = Image.create(34, 46, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var outline_c: Color = Color("#422A2D")
	var fill_c: Color = Color(body_hex)
	for y in range(6, 46):
		for x in range(10, 24):
			var is_border: bool = (x == 10 or x == 23 or y == 6 or y == 45)
			img.set_pixel(x, y, outline_c if is_border else fill_c)
	var png_b64: String = Marshalls.raw_to_base64(img.save_png_to_buffer())
	return {
		"spec": {
			"id": char_id,
			"name": display_name,
			"shortLabel": "访客",
			"umbrella_ramp": "fabric_teal"
		},
		"textures_b64": {
			"front": png_b64
		}
	}


func _run() -> void:
	var cas: ValleyCasStore = ValleyCasStore.get_shared()
	cas.clear_all(true)
	cas.reset_session_counters()

	var main_packed: PackedScene = load("res://scenes/main.tscn")
	var game: Node = main_packed.instantiate()
	game.set("cli_volatile_world", true)
	root.add_child(game)
	await _step(4)

	var sl: ValleySceneLoader = game.get("scene_loader")
	var cat: ValleyCatalog = game.get("catalog")
	var reg: ValleyCharacterRegistry = sl.character_registry

	#切入室内 02 场景作为干净基线
	game.call("load_standalone_scene", 1)
	await _step(3)
	var baseline_block_ids_cnt: int = cat.blocks.size()

	# =========================================================================
	# 1. CAS 投毒防护与压缩炸弹门禁
	# =========================================================================
	var fake_hash: String = "sha256:" + "a".repeat(64)
	var poison_res: Dictionary = cas.put_blob(fake_hash, {
		"kind": "ugc_blueprint",
		"encoding": "json",
		"data": {"label": "篡改内容", "primitives": []}
	}, false)
	_expect(not bool(poison_res.get("ok", true)) and String(poison_res.get("reason", "")) == "cas_hash_mismatch",
		"ValleyCasStore rejects SHA-256 hash mismatch poisoning")

	var bomb_res: Dictionary = cas.put_blob(fake_hash, {
		"kind": "palette_mesh",
		"encoding": "mvpm_zstd_b64",
		"raw_size": 9000000,
		"data": "AAAA"
	}, false)
	_expect(not bool(bomb_res.get("ok", true)) and String(bomb_res.get("reason", "")) == "uncompressed_size_out_of_bounds",
		"ValleyCasStore blocks decompression bomb before allocating buffer")

	# =========================================================================
	# 2. 官方内置 ID 写保护 + 两名玩家同名 ("my_desk") 不同形家具同屏零冲突
	# =========================================================================
	var orig_bridge_sz: Vector3 = cat.get_block_size_vec("wood_bridge_3m")
	var desk_alice: Dictionary = {
		"id": "my_desk",
		"label": "阿狸的小圆几",
		"mount": "ground",
		"primitives": [
			{"kind": "chamfer_box", "size": [0.90, 0.72, 0.90], "pos": [0.0, 0.36, 0.0], "ramp": "fabric_coral"}
		]
	}
	var desk_bob: Dictionary = {
		"id": "my_desk",
		"label": "大壮的长书案",
		"mount": "ground",
		"primitives": [
			{"kind": "chamfer_box", "size": [2.20, 0.84, 0.80], "pos": [0.0, 0.42, 0.0], "ramp": "fabric_navy"}
		]
	}
	var env_alice: Dictionary = ValleyCasStore.pack_blueprint_envelope(desk_alice)
	var env_bob: Dictionary = ValleyCasStore.pack_blueprint_envelope(desk_bob)
	var alias_alice: String = ValleyCasStore.alias_for_hash(String(env_alice["cas_hash"]), "cas_")
	var alias_bob: String = ValleyCasStore.alias_for_hash(String(env_bob["cas_hash"]), "cas_")
	_expect(alias_alice != alias_bob, "same origin_id 'my_desk' with distinct geometry produces distinct CAS aliases")

	var hijack_bundle: Dictionary = {
		"schema": ValleyHomePackage.SCHEMA_ID_V2,
		"owner": {"author_id": "mallory", "home_title": "重名与内置保护测试"},
		"asset_manifest": {
			"wood_bridge_3m": {
				"cas_hash": env_alice["cas_hash"],
				"kind": "ugc_blueprint",
				"origin_id": "wood_bridge_3m",
				"size": [0.2, 0.2, 0.2]
			},
			alias_alice: {
				"cas_hash": env_alice["cas_hash"],
				"kind": "ugc_blueprint",
				"origin_id": "my_desk",
				"label": "阿狸的小圆几",
				"size": [0.90, 0.72, 0.90]
			},
			alias_bob: {
				"cas_hash": env_bob["cas_hash"],
				"kind": "ugc_blueprint",
				"origin_id": "my_desk",
				"label": "大壮的长书案",
				"size": [2.20, 0.84, 0.80]
			}
		},
		"cas_blobs": {
			env_alice["cas_hash"]: env_alice,
			env_bob["cas_hash"]: env_bob
		},
		"embedded_blueprints": {
			"wood_bridge_3m": desk_alice
		},
		"scene": {
			"type": "indoor",
			"room_spec": {"width_m": 12.0, "depth_m": 8.0, "theme": "oak_warm"},
			"blocks": [
				{"id": "wood_bridge_3m", "inst_uid": "bridge_01", "pos": [-3.0, 0.0, 0.0], "rot_y": 0.0},
				{"id": alias_alice, "inst_uid": "desk_a", "pos": [0.0, 0.0, 0.0], "rot_y": 0.0},
				{"id": alias_bob, "inst_uid": "desk_b", "pos": [2.5, 0.0, 0.0], "rot_y": 0.0}
			]
		}
	}
	var rep_hijack: Dictionary = game.call("visit_home_bundle_dict", hijack_bundle, false)
	await _step(3)
	_expect(bool(rep_hijack.get("ok", false)) and int(rep_hijack.get("blocked_builtin_overrides", 0)) >= 2
		and cat.get_block_size_vec("wood_bridge_3m").is_equal_approx(orig_bridge_sz),
		"built-in wood_bridge_3m is write-protected against both v1 and v2 guest hijack attempts")
	var sz_a: Vector3 = cat.get_block_size_vec(alias_alice)
	var sz_b: Vector3 = cat.get_block_size_vec(alias_bob)
	_expect(absf(sz_a.x - 0.90) < 0.12 and absf(sz_b.x - 2.20) < 0.12,
		"two players' same-named 'my_desk' blueprints coexist side-by-side with intact geometry")

	# =========================================================================
	# 3. PaletteMeshBlob (mvpm_v1) 导出、网格审计、MultiMesh 合批、分帧热替换保茶杯 & CAS 二次进房 0 字节命中
	# =========================================================================
	game.call("load_standalone_scene", 1)
	await _step(2)

	var mvpm_table_bytes: PackedByteArray = _build_sample_custom_mvpm_table()
	var pm_env_probe: Dictionary = ValleyCasStore.pack_palette_mesh_envelope(mvpm_table_bytes)
	_expect(mvpm_table_bytes.size() > 0 and int(pm_env_probe.get("compressed_size", 999999)) < 4096,
		"PaletteMeshBlob table encodes under 4 KB Zstd compressed (%d B)" % int(pm_env_probe.get("compressed_size", 0)))

	# 在主人本地注册一件自制外部 PaletteMesh 书桌，并在上面通过 surface_binding 摆一套茶壶茶杯，再摆 8 件同款摆件验证合批
	var host_table_id: String = cat.register_palette_mesh_from_bytes(
		"user_ext_inlay_table",
		mvpm_table_bytes,
		{
			"label": "自制嵌灯茶台",
			"mount": "ground",
			"glass_mode": "warm",
			"is_surface_host": true,
			"surface_planes": [{"id": "top", "y": 0.86, "min_x": -0.60, "max_x": 0.60, "min_z": -0.36, "max_z": 0.36}]
		},
		false,
		false
	)
	_expect(host_table_id == "user_ext_inlay_table" and cat.is_palette_mesh(host_table_id),
		"registered custom palette_mesh table in local user catalog")

	var custom_oc_pack: Dictionary = _build_valid_tier0_oc_bundle("cas_friend_oc", "串门麦友", "#68AEA8")
	var reg_oc: Dictionary = reg.register_custom_from_b64_payload(custom_oc_pack["spec"], custom_oc_pack["textures_b64"], false, false, true)
	_expect(bool(reg_oc.get("ok", false)), "registered custom OC in local user registry")

	sl.clear_scene()
	var host_scene: Dictionary = {
		"type": "indoor",
		"title": "自制茶台测试房",
		"room_spec": {"width_m": 12.0, "depth_m": 8.5, "theme": "sage_teal"},
		"blocks": [
			{"id": "user_ext_inlay_table", "inst_uid": "pm_table_main", "pos": [0.0, 0.0, 0.0], "rot_y": 0.0},
			{
				"id": "prop_teapot_cups",
				"inst_uid": "tea_on_pm_table",
				"pos": [0.10, 0.86, 0.05],
				"rot_y": 45.0,
				"surface_binding": {
					"host_uid": "pm_table_main",
					"plane_id": "top",
					"local_x": 0.10,
					"local_z": 0.05,
					"rot_y_rel": 45.0,
					"mirror_rel": false
				}
			}
		],
		"residents_ref": [
			{"char_id": "cas_friend_oc", "pos": [-1.8, 0.0, 1.2]}
		]
	}
	for extra_i in range(6):
		(host_scene["blocks"] as Array).append({
			"id": "user_ext_inlay_table",
			"inst_uid": "pm_table_dup_%d" % extra_i,
			"pos": [-3.6 + float(extra_i) * 1.35, 0.0, -2.2],
			"rot_y": 0.0
		})
	sl.load_scene_from_dict(host_scene, "res://scenes_data/02_indoor_parlor_kitchen.json", -30.0, 0.0)
	await _step(2)

	var exported_full_v2: Dictionary = ValleyHomePackage.export_portable_home_bundle_v2(
		sl, cat, {"author_id": "host_alice", "home_title": "茶台一楼"}, true
	)
	var exported_manifest_only_v2: Dictionary = ValleyHomePackage.export_portable_home_bundle_v2(
		sl, cat, {"author_id": "host_alice", "home_title": "茶台二楼无Blob差量包"}, false
	)
	_expect(String(exported_full_v2.get("schema", "")) == ValleyHomePackage.SCHEMA_ID_V2
		and exported_full_v2.has("cas_blobs")
		and not exported_manifest_only_v2.has("cas_blobs"),
		"HomeBundle v2 exports both self-contained (include_blobs=true) and manifest-only diff (include_blobs=false) packages")

	# 模拟全新访客客户端: 清空刚才主人的本地 user 图鉴、角色与 CAS 缓存!
	game.call("load_standalone_scene", 0)
	await _step(2)
	cat.blocks.erase("user_ext_inlay_table")
	cat._palette_mesh_cache.erase("user_ext_inlay_table")
	cat._palette_mesh_raw_blobs.erase("user_ext_inlay_table")
	cat._cas_mesh_cache.clear()
	reg.reload_all()
	cas.clear_all(true)
	cas.reset_session_counters()

	# 3A. 开启 progressive_hydration = true 进入一楼: 第 0 帧必须是等尺寸礼盒代理且茶壶 surface_binding 稳稳悬在 y=0.86!
	var exported_prog_v2: Dictionary = exported_full_v2.duplicate(false)
	exported_prog_v2["progressive_hydration"] = true
	var visit_prog: Dictionary = game.call("visit_home_bundle_dict", exported_prog_v2, false)
	var table_rec_f0: Dictionary = sl.find_record_by_uid("pm_table_main")
	var tea_rec_f0: Dictionary = sl.find_record_by_uid("tea_on_pm_table")
	var table_node_f0: Node3D = table_rec_f0.get("node", null)
	var tea_node_f0: Node3D = tea_rec_f0.get("node", null)
	var pm_alias: String = String((table_rec_f0.get("data", {}) as Dictionary).get("id", ""))
	var f0_is_proxy: bool = bool(cat.get_block(pm_alias).get("is_guest_proxy", false))
	var f0_tea_bound: bool = not ((tea_rec_f0.get("data", {}) as Dictionary).get("surface_binding", {}) as Dictionary).is_empty()
	var f0_tea_y: float = tea_node_f0.position.y if tea_node_f0 != null else -1.0
	_expect(bool(visit_prog.get("ok", false)) and int(visit_prog.get("queued_hydrations", 0)) >= 1
		and f0_is_proxy and f0_tea_bound and absf(f0_tea_y - 0.86) < 0.03,
		"Frame-0 progressive proxy holds tabletop teapot at y=%.2fm with intact surface_binding before worker thread finishes" % f0_tea_y)

	# 推进帧让 WorkerThreadPool 完成解码并按 <=2ms/帧预算原位热替换 + MultiMesh 重聚合
	for _w in range(12):
		sl.pump_guest_hydrations(2.0, true)
		await process_frame

	var hydrated_mesh: ArrayMesh = cat.get_palette_array_mesh(pm_alias)
	var audit_pm: Dictionary = _audit_array_mesh_clean(hydrated_mesh)
	_expect(cat.is_palette_mesh(pm_alias) and hydrated_mesh != null
		and int(audit_pm["tris"]) == 72 and int(audit_pm["deg"]) == 0
		and int(audit_pm["inv"]) == 0 and int(audit_pm["row0_uvs"]) == 0,
		"hydrated PaletteMesh passes mesh audit (72 tris, 0 degenerate, 0 inverted normals, row-0 clamped away from black)")

	var table_rec_after: Dictionary = sl.find_record_by_uid("pm_table_main")
	var tea_rec_after: Dictionary = sl.find_record_by_uid("tea_on_pm_table")
	_expect(table_rec_after.get("node", null) == table_node_f0,
		"in-place hydration preserves exact Node3D object identity on spawned records")

	# 平移热替换后的自制茶台，验证茶壶仍然级联跟随平移!
	var move_res: Dictionary = sl.transform_placed_block(table_node_f0, Vector3(1.5, 0.0, 0.5), 0.0, false, "", "", false, true)
	var tea_pos_moved: Vector3 = (tea_rec_after["node"] as Node3D).position
	_expect(bool(move_res.get("ok", false)) and absf(tea_pos_moved.x - 1.60) < 0.04 and absf(tea_pos_moved.y - 0.86) < 0.03,
		"tabletop teapot cascades smoothly with hydrated PaletteMesh table transform")

	await _step(3)
	var perf_after_mm: Dictionary = sl.get_perf_metrics()
	_expect(int(perf_after_mm.get("batched_mesh_instances", 0)) >= 6,
		"duplicate custom PaletteMesh instances coalesce into MultiMeshInstance3D (%d batched)" % int(perf_after_mm.get("batched_mesh_instances", 0)))

	# 3B. 切换到二楼 (exported_manifest_only_v2, 0 字节 cas_blobs!): 必须 100% 命中本地 CAS 缓存!
	var visit_room2: Dictionary = game.call("visit_home_bundle_dict", exported_manifest_only_v2, false)
	await _step(2)
	_expect(bool(visit_room2.get("ok", false))
		and int(visit_room2.get("cas_hits", 0)) == 2
		and int(visit_room2.get("cas_misses", 0)) == 0
		and (visit_room2.get("synthesized_proxies", []) as Array).is_empty(),
		"second room with include_blobs=false achieves 100% 0-byte local CAS cache hit (hits=2, misses=0)")

	# 3C. 冷缓存两阶段流式串门: 清空 CAS 后先发无 Blob 清单 (0ms 礼盒+斗篷占位)，再通过 notify_cas_blobs_arrived 补齐真身!
	game.call("load_standalone_scene", 0)
	await _step(2)
	cat._cas_mesh_cache.clear()
	cas.clear_all(true)

	var visit_cold: Dictionary = game.call("visit_home_bundle_dict", exported_manifest_only_v2, false)
	var req_hashes: Array = exported_manifest_only_v2.get("required_cas_hashes", [])
	var missing_before: Array[String] = cas.find_missing(req_hashes)
	_expect(int(visit_cold.get("pending_cas_count", 0)) == 2 and missing_before.size() == 2,
		"cold-cache manifest-only visit spawns instant proxies and reports exact 2 missing CAS hashes")

	var put_stream: Dictionary = cas.put_blobs_batch(exported_full_v2["cas_blobs"], true)
	var stream_hyd: Dictionary = sl.notify_cas_blobs_arrived(put_stream.get("accepted", []), false)
	await _step(2)
	_expect(bool(put_stream.get("ok", false))
		and int(stream_hyd.get("enqueued_assets", 0)) == 1
		and int(stream_hyd.get("upgraded_residents", 0)) == 1
		and cat.is_palette_mesh(pm_alias),
		"streaming cas.put_blobs upgrades keepsake proxy and traveler cloak character in-place")

	# =========================================================================
	# 4. 单件超 1,500 三角面硬门禁 + 全屋防炸房预算 (110 盏台灯 -> <=64 棵 OmniLight3D 且保留暖光灯罩 + 130 随机种子收敛)
	# =========================================================================
	var over_tri_buf: StreamPeerBuffer = StreamPeerBuffer.new()
	over_tri_buf.big_endian = false
	over_tri_buf.put_data([0x4D, 0x56, 0x50, 0x4D])
	over_tri_buf.put_u16(1)
	over_tri_buf.put_u16(0)
	over_tri_buf.put_u16(1600) # 超出 MAX_TRIS = 1500
	over_tri_buf.put_u8(0)
	over_tri_buf.put_u8(0)
	for _fi in range(6):
		over_tri_buf.put_float(1.0)
	var over_dec: Dictionary = ValleyPaletteMesh.decode_surface_arrays(over_tri_buf.data_array)
	_expect(not bool(over_dec.get("ok", true)) and String(over_dec.get("reason", "")) == "mvpm_tri_count_out_of_budget",
		"PaletteMesh decoder rejects >1,500 triangle mesh blob")

	var custom_lamp_bp: Dictionary = {
		"id": "grief_lamp",
		"label": "高密暖光灯",
		"mount": "ground",
		"glass_mode": "warm",
		"primitives": [
			{"kind": "chamfer_box", "size": [0.32, 0.50, 0.32], "pos": [0.0, 0.25, 0.0], "ramp": "wood_dark"},
			{"kind": "chamfer_box", "size": [0.40, 0.34, 0.40], "pos": [0.0, 0.64, 0.0], "ramp": "window_night", "slot": "glass", "step_col": 0}
		],
		"lights": [
			{"mode": "night", "color": "#FFCA70", "energy": 1.2, "range": 4.8, "offset": [0.0, 0.65, 0.0]}
		]
	}
	var lamp_env: Dictionary = ValleyCasStore.pack_blueprint_envelope(custom_lamp_bp)
	var lamp_alias: String = ValleyCasStore.alias_for_hash(String(lamp_env["cas_hash"]), "cas_")

	var stress_blocks: Array = []
	for li in range(110):
		stress_blocks.append({
			"id": lamp_alias,
			"inst_uid": "stress_lamp_%03d" % li,
			"pos": [float(li % 11) * 1.1 - 5.5, 0.0, float(int(li / 11)) * 0.9 - 4.5],
			"rot_y": 0.0
		})
	for vi in range(130):
		stress_blocks.append({
			"id": "ugc_cushioned_bench",
			"inst_uid": "stress_bench_%03d" % vi,
			"pos": [float(vi % 13) * 1.0 - 6.0, 0.0, 5.5 + float(int(vi / 13)) * 0.8],
			"rot_y": 0.0,
			"ugc_seed": 1000 + vi
		})

	var grief_bundle: Dictionary = {
		"schema": ValleyHomePackage.SCHEMA_ID_V2,
		"owner": {"author_id": "stress_tester", "home_title": "防炸房预算测试"},
		"asset_manifest": {
			lamp_alias: {
				"cas_hash": lamp_env["cas_hash"],
				"kind": "ugc_blueprint",
				"origin_id": "grief_lamp",
				"label": "高密暖光灯",
				"size": [0.40, 0.82, 0.40],
				"lights": custom_lamp_bp["lights"]
			}
		},
		"cas_blobs": {
			lamp_env["cas_hash"]: lamp_env
		},
		"scene": {
			"type": "outdoor",
			"biome": "meadow_summer",
			"blocks": stress_blocks
		}
	}
	var rep_grief: Dictionary = game.call("visit_home_bundle_dict", grief_bundle, false)
	await _step(3)
	var omni_nodes_in_tree: int = sl.lights_root.get_child_count()
	# 检查第 109 号最远被裁剪 OmniLight3D 的灯具依然保有 glass 暖光自发光表面材质!
	var far_lamp_rec: Dictionary = sl.find_record_by_uid("stress_lamp_109")
	var far_has_glass_mat: bool = false
	if not far_lamp_rec.is_empty():
		var far_node: Node3D = far_lamp_rec.get("node", null)
		for ch_l in far_node.get_children():
			if ch_l is MeshInstance3D and (ch_l as MeshInstance3D).mesh != null:
				var m_l: Mesh = (ch_l as MeshInstance3D).mesh
				for s_i in range(m_l.get_surface_count()):
					var om: Material = m_l.surface_get_material(s_i)
					var ov: Material = (ch_l as MeshInstance3D).get_surface_override_material(s_i)
					if (om != null and "glass" in om.resource_name) or (ov is ShaderMaterial and float((ov as ShaderMaterial).get_shader_parameter("emissive_strength")) > 0.05):
						far_has_glass_mat = true
	_expect(bool(rep_grief.get("ok", false))
		and omni_nodes_in_tree <= ValleyHomePackage.MAX_GUEST_TOTAL_LIGHT_NODES
		and int(rep_grief.get("budget_downgraded_lights", 0)) == (110 - ValleyHomePackage.MAX_GUEST_TOTAL_LIGHT_NODES)
		and far_has_glass_mat
		and int(rep_grief.get("budget_clamped_variants", 0)) == (130 - ValleyHomePackage.MAX_GUEST_UNIQUE_MESH_VARIANTS),
		"room budgets cap OmniLight3D nodes at %d (keeping emissive glass shades) & clamp unique variants at %d" % [omni_nodes_in_tree, ValleyHomePackage.MAX_GUEST_UNIQUE_MESH_VARIANTS])

	# =========================================================================
	# 5. Legacy v1 包兼容与退出串门返回本地世界 100% 零残留
	# =========================================================================
	var v1_legacy: Dictionary = {
		"schema": ValleyHomePackage.SCHEMA_ID_V1,
		"owner": {"author_id": "legacy_v1_user", "home_title": "旧版v1家园包"},
		"embedded_blueprints": {
			"v1_custom_stool": {
				"id": "v1_custom_stool",
				"label": "旧版小木凳",
				"mount": "ground",
				"primitives": [{"kind": "chamfer_box", "size": [0.5, 0.45, 0.5], "pos": [0.0, 0.225, 0.0], "ramp": "wood_oak"}]
			}
		},
		"scene": {
			"type": "indoor",
			"room_spec": {"width_m": 10.0, "depth_m": 7.5, "theme": "oak_warm"},
			"blocks": [
				{"id": "v1_custom_stool", "inst_uid": "stool_v1_01", "pos": [0.0, 0.0, 0.0], "rot_y": 0.0}
			]
		}
	}
	var rep_v1: Dictionary = game.call("visit_home_bundle_dict", v1_legacy, false)
	await _step(2)
	_expect(bool(rep_v1.get("ok", false)) and bool(rep_v1.get("zero_dropped", false)) and cat.has_block("v1_custom_stool"),
		"legacy mai_valley_home_bundle_v1 loads seamlessly in v2 runtime")

	# 切回本地场景 01 -> 所有访客期 cas_*、v1_custom_stool、访客角色与功能覆写必须 100% 卸载!
	game.call("load_standalone_scene", 0)
	await _step(2)
	_expect(not cat.has_block(pm_alias)
		and not cat.has_block(alias_alice)
		and not cat.has_block(lamp_alias)
		and not cat.has_block("v1_custom_stool")
		and cat._guest_added_ids.is_empty()
		and cat.blocks.size() == baseline_block_ids_cnt
		and sl.capability_bus.guest_catalog_overrides.is_empty(),
		"returning to local world unloads 100% of guest CAS assets, PaletteMeshes, v1 blueprints, and overrides")

	cas.clear_all(true)
	print("HOME_BUNDLE_V2_CHECK checks=%d failures=%d" % [checks, failures])
	game.queue_free()
	await process_frame
	quit(1 if failures > 0 else 0)
