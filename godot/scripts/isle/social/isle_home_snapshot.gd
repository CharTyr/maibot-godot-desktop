extends RefCounted
## Public wire model. Never serialize a save module or copy arbitrary metadata.
const Map = preload("res://scripts/isle/world/isle_tile_map.gd")
const VoxelBlocks = preload("res://scripts/isle/world/isle_voxel_blocks.gd")
const HouseBlueprint = preload("res://scripts/isle/facilities/isle_house_blueprint.gd")
const Schema = preload("res://scripts/isle/tabletop/isle_tabletop_schema.gd")
const Pockets = preload("res://scripts/isle/player/isle_pockets.gd")
const RoomLayout = preload("res://scripts/isle/world/isle_room_layout.gd")
const Trees = preload("res://scripts/isle/activities/isle_trees.gd")
const MAX_BLOB_BYTES := 24576
const ROOMS := ["main","left","right","back","upstairs","basement"]
const SECTIONS := ["terrain_chunk", "outdoor_world_chunk", "interiors_and_shop_chunk", "assets"]
const META := "dir style bridge_id incline_id span locked protected keepsake host_pid host_uid on_rooftop_pid slot surface_slot surface_x surface_z surface_y slot_idx open gate_open gate_mode is_open light_on lit on variant design_id pattern_id box_id tabletop_box_id bp_hash crop_type produce_id stage watered_today watered_days wet wilted dry_days yield_count flower_id color species genes gold_rose sterile sterile_gold gyroid_id family_id buried playing volume placed_by"
const FIELDS := "id uid def_id item_id npc_id kind cx cz x2 z2 w h bw bh rot variant blocks blocking growth_stage fruit_count fruit_id tree_type species stage color watered_today flower_id wall wall_side wall_u wall_v mount host_uid surface_slot house_stage roof_color siding_style door_style"


static var _placement_fields := FIELDS.split(" ")
static var _meta_fields := META.split(" ")


static func pick(d: Dictionary, fields: String) -> Dictionary:
	var out := {}
	var keys := _placement_fields if fields == FIELDS else (_meta_fields if fields == META else fields.split(" "))
	for key in keys:
		if d.has(key) and typeof(d[key]) in [TYPE_INT, TYPE_FLOAT, TYPE_STRING, TYPE_BOOL]:
			out[key] = d[key]
	return out


static func placement(p: Dictionary) -> Dictionary:
	var out := pick(p, FIELDS)
	if p.has("item_id"):
		out.def_id = out.get("item_id","")
	var md: Dictionary = p.get("meta", {}) if p.get("meta") is Dictionary else {}
	out.meta = pick(md, META)
	# Strip internal commerce accounting fields (defense-in-depth alongside META whitelist).
	out.meta.erase("sale")
	out.meta.erase("stall")
	out.meta.erase("for_sale")
	out.meta.erase("sale_price")
	out.meta.erase("seller_cid")
	if Pockets.is_harbor_gift_meta(md):
		out.meta.protected = true
	if md.get("local_offset") is Array and md.local_offset.size() == 3:
		out.meta.local_offset = [float(md.local_offset[0]),float(md.local_offset[1]),float(md.local_offset[2])]
	if md.get("cells") is Array:
		out.meta.cells = []
		for cell in md.cells:
			if cell is Array and cell.size() == 2:
				out.meta.cells.append([int(cell[0]),int(cell[1])])
	if md.get("tabletop_box_ref") is Dictionary and md.tabletop_box_ref.get("box_id") is String:
		out.meta.tabletop_box_id = md.tabletop_box_ref.box_id
	return out


static func rle(bytes: PackedByteArray) -> Array:
	var out := []
	for b in bytes:
		if out.is_empty() or out[-2] != b:
			out.append_array([b, 1])
		else:
			out[-1] += 1
	return out


static func expand(runs: Array) -> PackedByteArray:
	var out := PackedByteArray()
	if runs.size() % 2 or runs.size() > 21504:
		return out
	for i in range(0, runs.size(), 2):
		if typeof(runs[i]) not in [TYPE_INT,TYPE_FLOAT] or typeof(runs[i+1]) not in [TYPE_INT,TYPE_FLOAT] or runs[i] != floor(runs[i]) or runs[i+1] != floor(runs[i+1]):
			return PackedByteArray()
		var n := int(runs[i + 1])
		if n <= 0 or n + out.size() > 10752 or int(runs[i]) not in range(256):
			return PackedByteArray()
		var run := PackedByteArray()
		run.resize(n)
		run.fill(int(runs[i]))
		out.append_array(run)
	return out if out.size() == 10752 else PackedByteArray()


static func _blob(blobs: Dictionary, value: Dictionary) -> String:
	var encoded := JSON.stringify(value)
	if encoded.to_utf8_buffer().size() > MAX_BLOB_BYTES:
		return ""
	var hash_id := encoded.sha256_text()
	blobs[hash_id] = value
	return hash_id


static func _section(blobs: Dictionary, bands: Array, index := {}, previous := {}) -> String:
	index.parts = []
	for i in bands.size():
		if not previous.has(i) or previous[i].value != bands[i]:
			var parts := {}
			var raw := JSON.stringify(bands[i]).to_utf8_buffer()
			for start in range(0, raw.size(), 18000):
				var part := {"band":i, "seq":start / 18000, "data":Marshalls.raw_to_base64(raw.slice(start, start + 18000))}
				if _blob(parts,part).is_empty():
					return ""
			previous[i] = {"value":bands[i],"parts":parts}
		blobs.merge(previous[i].parts)
		index.parts.append_array(previous[i].parts.keys())
	return _blob(blobs, index)


static func _sanitize_voxel_blocks(raw: Variant) -> Dictionary:
	## Strict structural whitelist for live visit multiplayer snapshots (`landmarks["voxel_blocks_v1"]`).
	var clean: Dictionary = {}
	if not (raw is Dictionary):
		return clean
	var src := raw as Dictionary
	var total := 0
	for ck_v in src.keys():
		var ck := String(ck_v)
		if ck == VoxelBlocks.META_KEY:
			continue
		var cp := ck.split(",")
		if cp.size() != 2 or not cp[0].is_valid_int() or not cp[1].is_valid_int():
			continue
		var ax := int(cp[0])
		var az := int(cp[1])
		if ax < 0 or ax >= Map.ACRES_X or az < 0 or az >= Map.ACRES_Z:
			continue
		var ch_v: Variant = src[ck_v]
		if not (ch_v is Dictionary):
			continue
		var ch_clean: Dictionary = {}
		for lk_v in (ch_v as Dictionary).keys():
			if total >= VoxelBlocks.MAX_ISLAND_VOXEL_BLOCKS:
				break
			var lk := String(lk_v)
			var lp := lk.split(",")
			if lp.size() != 3 or not lp[0].is_valid_int() or not lp[1].is_valid_int() or not lp[2].is_valid_int():
				continue
			var lx := int(lp[0])
			var vy := int(lp[1])
			var lz := int(lp[2])
			if lx < 0 or lx >= VoxelBlocks.CHUNK_VOXELS or vy < 0 or vy >= VoxelBlocks.MAX_VY or lz < 0 or lz >= VoxelBlocks.CHUNK_VOXELS:
				continue
			var raw_p := int((ch_v as Dictionary)[lk_v])
			if raw_p <= 0:
				continue
			var unp := VoxelBlocks.unpack_block(raw_p)
			var mid := int(unp["mat_id"])
			var sid := int(unp["shape_id"])
			var rq := int(unp["rot_q"])
			if mid < 1 or mid > VoxelBlocks.MAT_COUNT or sid < 0 or sid >= VoxelBlocks.SHAPE_COUNT:
				continue
			ch_clean["%d,%d,%d" % [lx, vy, lz]] = VoxelBlocks.pack_block(mid, sid, rq)
			total += 1
		if not ch_clean.is_empty():
			clean["%d,%d" % [ax, az]] = ch_clean
		if total >= VoxelBlocks.MAX_ISLAND_VOXEL_BLOCKS:
			break
	var raw_meta: Variant = src.get(VoxelBlocks.META_KEY, null)
	if raw_meta is Dictionary:
		var clean_meta: Dictionary = {}
		for mk_v in (raw_meta as Dictionary).keys():
			var mk := String(mk_v)
			var mp := mk.split(",")
			if mp.size() != 3 or not mp[0].is_valid_int() or not mp[1].is_valid_int() or not mp[2].is_valid_int():
				continue
			var mvx := int(mp[0])
			var mvy := int(mp[1])
			var mvz := int(mp[2])
			if not VoxelBlocks.in_bounds(mvx, mvy, mvz):
				continue
			var rec_v: Variant = (raw_meta as Dictionary)[mk_v]
			if not (rec_v is Dictionary):
				continue
			var rec := rec_v as Dictionary
			var cm: Dictionary = {}
			if rec.has("bolted") and rec["bolted"] is bool:
				cm["bolted"] = bool(rec["bolted"])
			if rec.has("design_id") and rec["design_id"] is String:
				var did := String(rec["design_id"]).strip_edges()
				if not did.is_empty() and did.length() <= 64:
					cm["design_id"] = did
			if not cm.is_empty():
				clean_meta["%d,%d,%d" % [mvx, mvy, mvz]] = cm
		if not clean_meta.is_empty():
			clean[VoxelBlocks.META_KEY] = clean_meta
	return clean


static func _sanitize_street_facades(raw: Variant) -> Dictionary:
	var clean: Dictionary = {}
	if not (raw is Dictionary):
		return clean
	var src := raw as Dictionary
	var count := 0
	for pid_v in src.keys():
		if count >= 64:
			break
		var pid := String(pid_v).strip_edges()
		if pid.is_empty() or pid.length() > 64:
			continue
		var entry_v: Variant = src[pid_v]
		if not (entry_v is Dictionary):
			continue
		var ent := entry_v as Dictionary
		var cm: Dictionary = {}
		if ent.has("rowhouse_join") and ent["rowhouse_join"] is bool:
			cm["rowhouse_join"] = bool(ent["rowhouse_join"])
		var th := String(ent.get("theme", "")).strip_edges()
		if not th.is_empty() and HouseBlueprint.EXTERIOR_THEME_OPTIONS.has(th):
			cm["theme"] = th
		var rt := String(ent.get("roof_type", "")).strip_edges()
		if not rt.is_empty() and HouseBlueprint.ROOF_TYPE_OPTIONS.has(rt):
			cm["roof_type"] = rt
		var rc := String(ent.get("roof_color", "")).strip_edges()
		if not rc.is_empty() and HouseBlueprint.ROOF_COLOR_TO_RAMP.has(rc):
			cm["roof_color"] = rc
		var crn := String(ent.get("crown_style", "")).strip_edges()
		if not crn.is_empty() and HouseBlueprint._has_opt(HouseBlueprint.CROWN_OPTIONS, crn):
			cm["crown_style"] = crn
		var awn := String(ent.get("awning_style", "")).strip_edges()
		if not awn.is_empty() and HouseBlueprint._has_opt(HouseBlueprint.AWNING_OPTIONS, awn):
			cm["awning_style"] = awn
		if not cm.is_empty():
			clean[pid] = cm
			count += 1
	return clean


static func _terrain(tm) -> Dictionary:
	var land := pick(tm.landmarks, "layout_name region lake_gen_v2 pier_side plaza_props_movable open_plaza_center")
	for key in ["plaza_origin","plaza_size","airport_tile","pier_tile","lake_jetty_tile","secret_beach_tile","spawn_tile","shop_cell","tailor_cell","cafe_cell"]:
		var pos = tm.landmarks.get(key)
		if pos is Array and pos.size() >= 2:
			land[key] = [int(pos[0]), int(pos[1])]
	land.gen_params = pick(tm.landmarks.get("gen_params", {}), "region layout_idx land_scale relief water_density")
	land.river_mouths = []
	for v in tm.landmarks.get("river_mouths", []):
		if v is Array and v.size() >= 2:
			land.river_mouths.append([int(v[0]),int(v[1])])
		elif v is Dictionary:
			land.river_mouths.append(pick(v, "cx cz side dir x z width"))
	var vox_clean := _sanitize_voxel_blocks(tm.landmarks.get(VoxelBlocks.LANDMARK_KEY, null))
	if not vox_clean.is_empty():
		land[VoxelBlocks.LANDMARK_KEY] = vox_clean
	var sf_clean := _sanitize_street_facades(tm.landmarks.get(HouseBlueprint.STREET_FACADE_LANDMARK_KEY, null))
	if not sf_clean.is_empty():
		land[HouseBlueprint.STREET_FACADE_LANDMARK_KEY] = sf_clean
	land.erase("commerce_v1")
	var t := {"island_name":tm.island_name,"layout_id":tm.layout_id,"hemisphere":tm.hemisphere,"native_fruit":tm.native_fruit,"native_flower":tm.native_flower,"landmarks":land,"bridges":{},"ramps":{}}
	for key in ["ground","height","path","chamfer"]:
		t[key] = tm.get(key + "_arr").duplicate()
	for field in ["bridges","ramps"]:
		for key in tm.get(field):
			t[field][key] = pick(tm.get(field)[key], "id cx cz dir span style w h pid")
	return t


static func _reference(k, p: Dictionary, zone: String, assets: Dictionary, index: Dictionary) -> void:
	var item := String(p.get("item_id",p.get("def_id", p.get("id", ""))))
	var md: Dictionary = p.meta
	var box := String(k._resolve_tabletop_box_id_from_placement(item,md))
	if k.ugc_registry.tabletop_boxes.has(box):
		md.tabletop_box_id = box
		var info: Dictionary = k.ugc_registry.tabletop_boxes[box]
		assets.boxes[box] = pick(info, "box_id title summary manifest_hash box_version_hash license appearance_bp_hash")
		index.tables.append({"zone":zone,"furn_uid":p.get("uid",p.get("id","")),"manifest_hash":info.manifest_hash})
	if k.ugc_registry.defs.has(item):
		assets.blueprints[item] = k.ugc_registry.defs[item].get("bp_hash","")
	for key in ["design_id","pattern_id"]:
		if md.has(key):
			assets.patterns[md[key]] = {}


static func add_play_view(bundle: Dictionary, blobs: Dictionary) -> String:
	# Only explicitly referenced rendering assets may accompany a play-only view.
	var view := Schema.strip_edit_source_for_play(bundle.manifest)
	if not view.get("edit_source_stripped",false):
		return ""
	view.erase("box_version_hash")
	for field in ["sketch_bundle_hashes","layout_bundle_hashes"]:
		for h in bundle.manifest.board.get(field,[]):
			blobs[h] = bundle.blobs[h]
	return _blob(blobs,view)


static func _store_patterns(blobs: Dictionary, refs: Dictionary, group: Array) -> bool:
	if group.is_empty():
		return true
	var key := _blob(blobs, group[0] if group.size() == 1 else {"patterns":group})
	if key.is_empty():
		return false
	for art in group:
		refs[art.id] = key
	return true


static func _pack_patterns(blobs: Dictionary, refs: Dictionary, slots: Array) -> bool:
	# Count the exact UTF-8 envelope, separators and escaped names once per design.
	var overhead := JSON.stringify({"patterns":[]}).to_utf8_buffer().size()
	var used := overhead
	var group := []
	for design in slots:
		if not refs.has(design.id):
			continue
		var art := pick(design,"id name kind rev px")
		var bytes := JSON.stringify(art).to_utf8_buffer().size()
		if not group.is_empty() and used + 1 + bytes > MAX_BLOB_BYTES:
			if not _store_patterns(blobs,refs,group):
				return false
			group = []
			used = overhead
		used += bytes + (0 if group.is_empty() else 1)
		group.append(art)
	if not _store_patterns(blobs,refs,group):
		return false
	for key in refs.keys():
		if not refs[key] is String:
			refs.erase(key)
	return true


static func resolve_patterns(refs: Dictionary, cache: Dictionary) -> Dictionary:
	var seen := {}
	var designs := {}
	for key in refs.values():
		if seen.has(key):
			continue
		seen[key] = true
		var blob = cache.get(key)
		if not blob is Dictionary:
			return {}
		var group = blob.get("patterns",[blob])
		if not group is Array or group.is_empty() or group.size() > refs.size():
			return {}
		for art in group:
			if not art is Dictionary or not art.get("id") is String or refs.get(art.id) != key or designs.has(art.id):
				return {}
			if art.get("kind") not in ["s16","p32"] or not art.get("px") is String or not IsleDesigns.is_valid_hex_px(art.px,art.kind):
				return {}
			designs[art.id] = art
	return designs if designs.size() == refs.size() else {}


static func _public_fields(k) -> Dictionary:
	var tm = k.tile_map
	var root := {"v":1,"home_rooms":{},"cafe_shop":k.cafe.is_open,"doors":{}}
	var index := {"tables":[],"bulletin":false,"notes":[]}
	var assets := {"patterns":{},"ground":{},"blueprints":{},"boxes":{},"people":{}}
	var bands := []
	for i in 6:
		bands.append({})
	for id in tm.placements:
		if tm.placements[id].get("kind") in ["ground_item","buried_item","money_spot"]:
			continue
		var raw_p: Dictionary = tm.placements[id]
		var p := placement(raw_p)
		if String(p.get("kind", "")) in ["player_house", "player_tent"]:
			# Phase 5B: export ONLY public visible exterior appearance keys from k.homes (NEVER private homes/storage/residents/renovation state!)
			var h_ext: Variant = null
			if k.get("homes") != null and k.homes.has_method("get_home"):
				var phid := String(raw_p.get("home_id", "")).strip_edges()
				if phid.is_empty() and k.homes.has_method("find_home_id_by_placement"):
					phid = String(k.homes.call("find_home_id_by_placement", id))
				if not phid.is_empty():
					h_ext = k.homes.call("get_home", phid)
			if h_ext != null:
				p["house_stage"] = clampi(int(h_ext.get("stage")), 0, 7)
				p["roof_color"] = String(h_ext.get("roof_color"))
				p["siding_style"] = String(h_ext.get("siding_style"))
				p["door_style"] = String(h_ext.get("door_style"))
		var out_iid := String(p.get("item_id", p.get("def_id", "")))
		if not out_iid.is_empty() and k.db != null and k.db.has_item(out_iid) and String(p.get("kind", "")) in ["furniture", "fence"]:
			var base_out: Vector2i = Trees.compute_outdoor_tile_footprint(out_iid, k.db, 0)
			p.bw = base_out.x
			p.bh = base_out.y
		bands[clampi(int(p.cz) / 16,0,5)][id] = p
		if p.get("item_id",p.get("def_id")) == "furn_bulletin_board":
			index.bulletin = true
		var door := String({"player_house":"home","player_tent":"home","villager_house":"cabin","villager_tent":"cabin","cafe_cabin":"cafe_shop"}.get(p.get("kind"),""))
		if door != "":
			var is_primary_home: bool = (door != "home") or (id in ["player_tent", "player_house_main", "player_tent_main"]) or (not root.doors.has("home"))
			if is_primary_home:
				root.doors[door] = {"cx":int(p.cx) + int(p.get("w",1)) / 2,"cz":int(p.cz) + int(p.get("h",1))}
		_reference(k,p,"outdoors",assets,index)
	var home := {"stage":k.home.stage,"roof_color":k.home.roof_color,"siding_style":k.home.siding_style,"door_style":k.home.door_style,"rooms":{}}
	var bp: Dictionary = k.home.get_effective_blueprint()
	home.blueprint = pick(bp, "version is_tent footprint_w footprint_h floors stair_side")
	home.blueprint.exterior = pick(bp.get("exterior",{}), "style_family theme wall_ramp trim_ramp roof_type roof_color roof_alt_color wing_mode recessed_porch jetty_2f door_style window_style awning_style crown_style lantern_style yard_decor flowerboxes seed")
	home.blueprint.rooms = {}
	home.blueprint.connections = []
	for link in bp.get("connections",[]):
		if link.get("a") in ROOMS and link.get("b") in ROOMS:
			home.blueprint.connections.append(pick(link,"a b kind side_a side_b offset"))
	for rid in k.home.get_unlocked_rooms():
		if rid not in ROOMS:
			continue
		var spec: Dictionary = k.home.get_room_spec(rid)
		root.home_rooms[rid] = {"w":spec.width_m,"d":spec.depth_m}
		var br: Dictionary = bp.rooms[rid]
		var shape := pick(br,"id floor width_m depth_m wall_height_m theme floor_pattern garden_door")
		shape.windows = []
		for win in br.get("windows",[]):
			shape.windows.append(pick(win,"id side wall x z u v w h offset width_m height_m sill_m style"))
		home.blueprint.rooms[rid] = shape
		var room: Dictionary = k.home.rooms.get(rid,{})
		var pub := pick(room, "theme floor_pattern wallpaper flooring ceiling_light_on")
		for key in ["window_curtains","lamp_states","hearth_states"]:
			pub[key] = {}
			for uid in room.get(key,{}):
				pub[key][uid] = bool(room[key][uid])
		pub.items = []
		for entry in room.get("items",[]):
			var p := placement(entry)
			var iid_in := String(entry.get("id", ""))
			var fp_in: Vector2i = RoomLayout.get_item_footprint(iid_in, k.db, int(entry.get("rot", 0)))
			var base_in: Vector2i = RoomLayout.get_item_footprint(iid_in, k.db, 0)
			p.w = fp_in.x
			p.h = fp_in.y
			p.bw = base_in.x
			p.bh = base_in.y
			pub.items.append(p)
			_reference(k,p,"home:"+rid,assets,index)
		for i in pub.items.size():
			for child in k.home.surface_indices(room.items,i,k.db):
				pub.items[child].host_uid = pub.items[i].uid
		home.rooms[rid] = pub
	var c = k.villagers.cabin
	var cabin := {"rooms":{},"stock":{},"prices":{},"upstairs_decor":[]}
	for key in ["furniture","clothes","accessories","tools","garden","crops"]:
		cabin.rooms[key] = []
		for id in c.rooms.get(key,[]):
			if id is String:
				cabin.rooms[key].append(id)
				cabin.prices[id] = int(k.db.get_item(id).get("buy_price",0))
				if c.stock.get(id) is String:
					cabin.stock[id] = c.stock[id]
	for entry in c.upstairs_decor:
		if entry is Dictionary:
			cabin.upstairs_decor.append(placement(entry))
	var notes := []
	for n in k.mailbox.bulletin_notes:
		notes.append(pick(n,"note_id author_fp author_name author_home utc_ms game_date_label text"))
		index.notes.append(pick(n,"note_id author_fp"))
	var hall := {"stage":k.town_hall.stage,"active_ordinance":k.town_hall.active_ordinance,"tune":Array(k.town_hall.tune),"flag_hex":k.town_hall.encode_flag_hex()}
	var inside := {"home":home,"cabin":cabin,"town_hall":hall,"bulletin_notes":notes,"weather_seed":k.session.world_seed,"timezone_offset_sec":k.clock.timezone_offset_sec,"fixed_offset_sec":k.clock.fixed_offset_sec,"cleared":k.rocks_dig.cleared_ambient_flora.keys()}
	if k.farming!=null and not k.farming.ranch.data.stock.is_empty():
		inside.herd=preload("res://scripts/isle/pasture/visiting_herd.gd").public_herd(k.farming.ranch)
	for pos in k.designs.ground:
		var did = k.designs.ground[pos]
		if did is String:
			assets.ground[pos] = did
			assets.patterns[did] = {}
	var art := []
	for design in k.designs.slots:
		if assets.patterns.has(design.id):
			art.append(pick(design,"id name kind rev px"))
	var looks := {}
	for cid in ["clover","starter_uchi"]:
		var actor = k.player_actor if cid == "clover" else k.home_visit.partner_actor()
		var card := {"name":k.onboarding.player_name if cid == "clover" else k.villagers.manager_name}
		if actor != null and actor.voxel_book != null:
			looks[cid] = actor.voxel_book.to_voxel_dict(false)
		assets.people[cid] = card
	return {"root":root,"terrain":_terrain(tm),"bands":bands,"inside":inside,"index":index,
		"resources":{"assets":assets,"art":art,"looks":looks,"tables":index.tables}}


static func _pack_assets(k, resources: Dictionary) -> Dictionary:
	var blobs := {}
	var assets: Dictionary = resources.assets.duplicate(true)
	var tables: Array = resources.tables.duplicate(true)
	if not _pack_patterns(blobs,assets.patterns,resources.art):
		return {}
	for cid in resources.looks:
		var appearance := _blob(blobs,resources.looks[cid])
		if appearance.is_empty():
			return {}
		assets.people[cid].appearance_hash = appearance
	for box in assets.boxes:
		var bundle: Dictionary = k.ugc_registry.get_tabletop_box_bundle_set(box)
		if not bundle.get("ok",false):
			return {}
		var info: Dictionary = assets.boxes[box]
		info.games = []
		for game in bundle.manifest.get("games",[]):
			info.games.append(pick(game,"game_id id title name"))
		if info.get("license","play_only") == "play_only":
			# Keep executable rules in the authenticated room, never in public CAS.
			var public_hash := add_play_view(bundle,blobs)
			if public_hash.is_empty():
				return {}
			for table in tables:
				if table.manifest_hash == info.manifest_hash:
					table.manifest_hash = public_hash
			info.manifest_hash = public_hash
			info.box_version_hash = public_hash
		else:
			for field in ["sketch_bundle_hashes","layout_bundle_hashes"]:
				info[field] = bundle.manifest.board.get(field,[])
			blobs.merge(bundle.blobs)
	for hash_id in assets.blueprints.values():
		var obj: Dictionary = k.ugc_registry._read_blob_local(hash_id).get("data",{})
		if obj.is_empty() or JSON.stringify(obj).to_utf8_buffer().size() > 8192:
			return {}
		blobs[hash_id] = obj
	var section := _section(blobs,[assets])
	return {"assets":assets,"tables":tables,"blobs":blobs,"section":section}


static func pack(k) -> Dictionary:
	return update_packet(k,{})


static func update_packet(k, memo: Dictionary) -> Dictionary:
	# A private transaction cannot change the wire root just because time advanced.
	# Retain one immutable projection and its referenced blobs for reassertion after reconnect.
	var fields := _public_fields(k)
	var prior: Dictionary = memo.get("fields",{})
	if fields == prior:
		return memo.packet
	if fields.resources != prior.get("resources"):
		memo.resources = _pack_assets(k,fields.resources)
		if memo.resources.is_empty():
			return {}
	if fields.terrain != prior.get("terrain"):
		var terrain: Dictionary = fields.terrain.duplicate()
		for key in ["ground","height","path","chamfer"]:
			terrain[key] = rle(terrain[key])
		var parts := {}
		memo.terrain = {"section":_section(parts,[terrain]),"parts":parts}
	var root: Dictionary = fields.root.duplicate()
	var blobs: Dictionary = memo.resources.blobs.duplicate()
	blobs.merge(memo.terrain.parts)
	var index: Dictionary = fields.index.duplicate()
	index.tables = memo.resources.tables
	var inside: Dictionary = fields.inside.duplicate()
	inside.table_world = {"weather":k._normalize_tabletop_weather(k._resolve_live_weather_id()),"time_phase":k._resolve_tabletop_time_phase(),"tide":k._resolve_tabletop_tide_phase(),"wind":k.get_live_weather_sample().get("wind",0)}
	if not memo.has("bands"):
		memo.bands = {}
		memo.inside = {}
	root.terrain_chunk = memo.terrain.section
	root.outdoor_world_chunk = _section(blobs,fields.bands,{},memo.bands)
	root.interiors_and_shop_chunk = _section(blobs,[inside],index,memo.inside)
	root.assets = memo.resources.section
	if "" in root.values() or JSON.stringify(root).to_utf8_buffer().size() >= 2048:
		return {}
	var hash_id := _blob(blobs,root)
	memo.fields = fields
	memo.packet = {"hash":hash_id,"blobs":blobs,"manifest":root,"assets":memo.resources.assets}
	return memo.packet


static func decode(root: Dictionary, cache: Dictionary, previous := {}) -> Dictionary:
	if root.get("v") != 1 or JSON.stringify(root).to_utf8_buffer().size() >= 2048:
		return {}
	var out := {}
	var prior: Dictionary = previous.get("manifest", {})
	for section in SECTIONS:
		if prior.has(section) and prior[section] == root.get(section):
			out[section] = previous[section]
			continue
		var idx: Dictionary = cache.get(root.get(section,""),{})
		var parts = idx.get("parts",[])
		if not parts is Array or parts.is_empty() or parts.size() > 360:
			return {}
		var merged := {}
		var next := {}
		for hash_id in parts:
			var p: Dictionary = cache.get(hash_id,{})
			var band := int(p.get("band",-1))
			if band < 0 or band > (5 if section == "outdoor_world_chunk" else 0) or int(p.get("seq",-1)) != next.get(band,0) or not p.get("data") is String:
				return {}
			next[band] = int(p.seq) + 1
			var buf: PackedByteArray = merged.get(band,PackedByteArray())
			buf.append_array(Marshalls.base64_to_raw(p.data))
			merged[band] = buf
		if merged.size() != (6 if section == "outdoor_world_chunk" else 1):
			return {}
		out[section] = {}
		for band in merged:
			var data = JSON.parse_string(merged[band].get_string_from_utf8())
			if not data is Dictionary:
				return {}
			out[section].merge(data)
	var t: Dictionary = out.terrain_chunk.duplicate()
	out.terrain_chunk = t
	if prior.get("terrain_chunk") != root.terrain_chunk:
		for key in ["ground","height","path","chamfer"]:
			if not t.get(key) is Array:
				return {}
			var bytes := expand(t[key])
			if bytes.is_empty():
				return {}
			t[key+"_b64"] = Marshalls.raw_to_base64(bytes)
	t.placements = out.outdoor_world_chunk
	if prior.get("outdoor_world_chunk") != root.outdoor_world_chunk:
		for pid in t.placements:
			var p = t.placements[pid]
			if not p is Dictionary or not p.get("kind") is String or not p.get("meta") is Dictionary or p.get("id") != pid or not Map.in_bounds(int(p.get("cx",-1)),int(p.get("cz",-1))) or int(p.get("w",1)) not in range(1,25) or int(p.get("h",1)) not in range(1,25):
				return {}
			if p.has("house_stage") and (typeof(p["house_stage"]) not in [TYPE_INT, TYPE_FLOAT] or int(p["house_stage"]) < 0 or int(p["house_stage"]) > 7):
				return {}
			for ext_k in ["roof_color", "siding_style", "door_style"]:
				if p.has(ext_k) and not (p[ext_k] is String):
					return {}
	if not t.get("landmarks") is Dictionary or not t.get("bridges") is Dictionary or not t.get("ramps") is Dictionary:
		return {}
	var dec_land: Dictionary = t["landmarks"] as Dictionary
	if dec_land.has(VoxelBlocks.LANDMARK_KEY):
		var dec_vox := _sanitize_voxel_blocks(dec_land[VoxelBlocks.LANDMARK_KEY])
		if dec_vox.is_empty():
			dec_land.erase(VoxelBlocks.LANDMARK_KEY)
		else:
			dec_land[VoxelBlocks.LANDMARK_KEY] = dec_vox
	if dec_land.has(HouseBlueprint.STREET_FACADE_LANDMARK_KEY):
		var dec_sf := _sanitize_street_facades(dec_land[HouseBlueprint.STREET_FACADE_LANDMARK_KEY])
		if dec_sf.is_empty():
			dec_land.erase(HouseBlueprint.STREET_FACADE_LANDMARK_KEY)
		else:
			dec_land[HouseBlueprint.STREET_FACADE_LANDMARK_KEY] = dec_sf
	dec_land.erase("commerce_v1")
	var inside: Dictionary = out.interiors_and_shop_chunk
	var assets: Dictionary = out.assets
	for key in ["boxes","patterns","blueprints","ground","people"]:
		if not assets.get(key) is Dictionary:
			return {}
	for cid in ["clover","starter_uchi"]:
		if not assets.people.get(cid) is Dictionary or not assets.people[cid].get("name") is String:
			return {}
	for key in ["home","town_hall","cabin"]:
		if not inside.get(key) is Dictionary:
			return {}
	if not inside.get("bulletin_notes") is Array or inside.bulletin_notes.size() > 32 or not inside.get("cleared") is Array:
		return {}
	if not inside.home.get("rooms") is Dictionary or not inside.home.get("blueprint") is Dictionary or not inside.home.rooms.has("main"):
		return {}
	for rid in inside.home.rooms:
		var room = inside.home.rooms[rid]
		if rid not in ROOMS or not room is Dictionary or not room.get("items") is Array or not root.get("home_rooms",{}).has(rid):
			return {}
		for item in room.items:
			if not item is Dictionary or not item.get("id") is String or not item.get("uid") is String:
				return {}
	if not inside.cabin.get("stock") is Dictionary or not inside.cabin.get("rooms") is Dictionary or not inside.cabin.get("upstairs_decor") is Array:
		return {}
	for key in ["stage","door_style","siding_style","roof_color"]:
		if not inside.home.has(key):
			return {}
	for key in ["timezone_offset_sec","fixed_offset_sec","weather_seed"]:
		if typeof(inside.get(key)) not in [TYPE_INT,TYPE_FLOAT]:
			return {}
	out.manifest = root
	return out
