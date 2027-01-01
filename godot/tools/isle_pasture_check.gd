extends SceneTree

const K=preload("res://scripts/isle/core/isle_kernel.gd")
const A=preload("res://scripts/isle/pasture/almanac.gd")
const R=preload("res://scripts/isle/pasture/ranch.gd")
const S=preload("res://scripts/isle/pasture/sculpt.gd")
var bad=0
const Map=preload("res://scripts/isle/world/isle_tile_map.gd")
const Generator=preload("res://scripts/isle/world/isle_island_gen.gd")

class Observer:
	var current_anchor_pos=Vector3(-300,0,-300)
	func is_seated_or_seating(): return false

class Survey:
	var player_actor=Observer.new()
	var camera_rig={"locked_target_pos":Vector3.ZERO}
	var session={"world_seed":20260404}
	var clock
	func get_live_weather_sample(): return {}

func survey(k,lake):
	var tm=Map.new()
	Generator.generate_island(tm,20260404,0,"north","湖畔" if lake else "海岛",lake)
	var flock=preload("res://scripts/isle/pasture/flock.gd").new()
	flock.k=Survey.new()
	flock.k.clock=k.clock
	var ranch=R.new()
	var s=ranch.data
	var now=k.clock.get_now_utc_sec()
	var hour=k.clock.get_hour_float()
	var missing=A.BIRDS.keys()
	for at in [8,20,16,9]:
		k.clock.sim_now_utc_override=now+int(3600.*(at-hour))
		for x in range(8,108,12):
			for z in range(8,95,12):
				if missing.is_empty(): break
				flock.k.camera_rig.locked_target_pos=tm.cell_center_world(x,z)
				s.visits.clear()
				flock.populate(s,tm)
				check(s.visits.size()<=(3 if lake else 2),"visit cap")
				for v in s.visits.values():
					missing.erase(v.kind)
					s.birds[v.kind]={}
	print("Lake ",lake," absent ",missing)
	check(missing.is_empty(),"all birds available "+str(missing))

func check(ok,label):
	if not ok:
		bad+=1
		push_error(label)

func _initialize():
	work.call_deferred()

func work():
	var k=K.new()
	root.add_child(k)
	var boot=k.boot(null,PackedStringArray(["--isle","--volatile-world","--isle-layout=0"]))
	check(boot.get("ok",false),"boot "+str(boot.get("reason","")))
	var cat=ValleyCatalog.new()
	cat.load_all()
	k.wallet.add_pocket_bells(80000,false)
	for kind in A.STOCK:
		var r=R.new()
		var v=A.STOCK[kind]
		var h=r.house("one",v[1])
		h.basket=true
		var a=r.candidate(kind,43)
		check(r.adopt(h,a,v[1]=="farm_coop",k.wallet).ok,"adopt "+kind)
		a=r.residents(h)[0]
		if a.gift:
			check(not r.adopt(h,a,true,k.wallet).ok,"one starter")
			a.gift=false
		h.feed=10
		check(r.distribute(h,1)==1 and r.distribute(h,1)==0,"single ration")
		r.settle(8)
		check(h.dirty==1 and h.feed==10-r.ration(a) and a.progress==1%v[3],"offline "+kind)
		a.ready=false
		a.progress=0
		check(r.breed(h,a,r.external(kind,1),8,k.wallet).ok,"breed "+kind)
		check(not r.breed(h,a,r.external(kind,2),8,k.wallet).ok,"only one birth")
		for d in range(8,8+v[3]):
			r.distribute(h,d)
			r.settle(d+1)
		check(h.birth.due==8+v[4]+(v[3] if h.type=="farm_coop" else 0),"due")
		var reload=R.new()
		check(reload.restore(JSON.parse_string(JSON.stringify(r.data))),"restore "+kind)
		check(not r.welcome(h,8).ok,"too early")
		check(r.welcome(h,21).ok and not r.welcome(h,21).ok,"welcome exactly once")
		var child=r.residents(h)[1]
		check(r.related(child,a) and not r.move(child,{}).ok,"family")
		for d in range(21,21+v[5]):
			h.feed=6
			r.distribute(h,d)
			r.settle(d+1)
		check(r.adult(child) and h.dirty==3 and r.valid(),"growth "+kind)
		for age in [0,v[5]]:
			a.age=age
			var body=S.new().build(cat,a)
			S.pose(body,1.1,"吃草",1)
			body.free()
	for id in A.BIRDS:
		var n=S.new().bird(cat,id)
		check_heading(n,id)
		var profile=n.get_meta("profile")
		var tail=n.get_node("Tail")
		check(profile.size.y>0.3 and profile.size.z>0.5,"valid profile "+id)
		check(n.get_node("Body").get_aabb().intersects(tail.transform*tail.get_aabb()),"attached tail "+id)
		var tail_shape=tail.get_aabb()
		check(absf(tail_shape.get_center().x)<.002,"paired tail feathers "+id)
		if id in ["swallow","tern"]:
			check(tail_shape.size.x>.30,"fork span "+id)
		if id in ["magpie","azure"]:
			check(tail_shape.size.z>.62,"graduated tail "+id)
		for foot in ["Foot-1","Foot1"]:
			if n.has_node(foot):
				check(n.get_node(foot).get_aabb().position.z>-.13,"feet do not contain tail "+id)
		for pose in ["走动","飞行","理羽"]+Array(A.BIRDS[id][4].split(" ")):
			S.pose(n,1.1,pose)
			for part in n.get_children():
				check(part.transform.is_finite(),"pose "+id+" "+pose)
			var body=n.get_node("Body")
			var local_tail=body.transform.affine_inverse()*tail.transform
			check(body.get_aabb().intersects(local_tail*tail_shape),"tail in motion "+id+" "+pose)
		var arm=n.get_node("Arm1")
		var wrist=arm.get_node("Wrist")
		var folded=n.get_node("Wing1")
		check(n.has_node("Head/Eyes") and n.has_node("Head/Jaw"),"face joints "+id)
		S.pose(n,0.,"飞行")
		var first=wrist.transform
		S.pose(n,.04,"飞行")
		check(arm.visible and not folded.visible and not first.is_equal_approx(wrist.transform),"flight "+id)
		S.pose(n,.23,"停栖")
		check(not arm.visible and folded.visible,"fold wings "+id)
		var resting=n.get_node("Head").transform
		S.pose(n,1.18,"理羽")
		S.pose(n,.23,"停栖")
		check(resting.is_equal_approx(n.get_node("Head").transform),"reset pose "+id)
		if id=="wild":
			var flock=preload("res://scripts/isle/pasture/flock.gd")
			flock.companions(n,cat,.82,"幼鸭列队",1.)
			check(n.get_node("Friend2").visible and n.get_node("Friend0").scale.x<1.,"ducklings")
			flock.companions(n,cat,1.1,"飞行",1.)
			check(not n.get_node("Friend0").visible,"leave formation")
		n.free()
	for id in k.db.items:
		if k.db.item_has_tag(id,"ranch") and id!="farm_frame":
			var n=S.new().prop(cat,id)
			n.free()
	for recipe in k.db.recipes:
		if k.db.item_has_tag(recipe.output,"ranch"):
			for id in recipe.ingredients: check(k.db.has_item(id),"ingredient "+id)
	var full=R.new()
	var old=preload("res://scripts/isle/activities/isle_farming.gd").new()
	old.from_dict({"total_harvested":0,"harvested_by_crop":{}})
	check(old.ranch.data.stock.is_empty() and old.validate_state().is_empty(),"old farming save")
	for i in 4:
		var kind="hen" if i<2 else "sheep"
		var h=full.house(str(i),A.STOCK[kind][1])
		h.expanded=true
		for j in full.capacity(h):
			var animal=full.allocate(full.candidate(kind,i*10+j),h)
			full.data.stock[animal.id]=animal
		var balance=k.wallet.pocket_bells
		check(not full.adopt(h,full.candidate(kind,10),false,k.wallet).ok and balance==k.wallet.pocket_bells,"no cost if full")
		h.feed=12
		full.distribute(h,1)
		for person in full.residents(h): check(person.fed==1,"full house fed")
	full.settle(16)
	var loaded=R.new()
	check(loaded.restore(JSON.parse_string(JSON.stringify(full.data))) and loaded.data.stock.size()==28,"28 beds")
	var broken=full.data.duplicate(true)
	broken.stock.animal_1.home="missing"
	check(not loaded.restore(broken),"invalid owner rejected")
	var mark={"kind":"night","place":"岸边","date":"2026-12-27","time":"18:00","action":"缩颈守候"}
	check(full.discover(mark,17).fresh and not full.discover(mark,17).fresh,"one discovery")
	full.discover(mark,18,"photo_test.png")
	full.discover(mark,19,"photo_test.png")
	check(full.data.birds.night.photos.size()==1 and full.data.birds.night.actions.size()==1,"photo deduplication")
	var missing=full.data.duplicate(true)
	missing.visits["1"]={"kind":"sparrow","pos":[0,0,0]}
	check(not loaded.restore(missing),"broken visitor rejected")
	check_ecology()
	await check_walk_pasture_and_agent_loop(k)
	survey(k,false)
	survey(k,true)
	k.queue_free()
	await process_frame
	print("PASTURE failures=",bad)
	quit(1 if bad else 0)

func check_heading(n,id):
	var motion=preload("res://scripts/isle/pasture/bird_motion.gd")
	var eco=preload("res://scripts/isle/pasture/bird_ecology.gd")
	var last=Vector3.ZERO
	for frame in range(1,241):
		var at=motion.escape(motion.ESCAPE_SECONDS-frame/30.,1.2)
		check(at.distance_to(last)>.024,"continuous escape "+id)
		motion.place(n,at,true,0.,1./30.)
		check(n.basis.z.dot(at-last)>0.,"escape direction "+id)
		last=at
	check(last.length()<.001,"escape lands "+id)
	var path={"target":[-4.,-2.,5.]}
	for frame in 127:
		path.elapsed=frame/30.
		var at=eco.transit(path,"掠水",Vector3.ZERO)
		var step=at-n.position
		step.y=0
		motion.place(n,at,true,0.,1./30.,frame==0)
		S.pose(n,path.elapsed,"飞行")
		if step.length()>.001:
			var beak=n.get_node("Head").transform*n.get_node("Head/Jaw").position
			var axis=n.basis*(beak-n.get_node("Tail").position)
			check(axis.dot(step)>0. and n.basis.z.normalized().dot(step.normalized())>.99,"forward flight "+id)
		if frame==63: check(at.distance_to(Vector3(-4.,-1.88,5.))<.01,"reach water")
	check(n.position.length()<.001,"return to perch "+id)

func check_ecology():
	var motion=preload("res://scripts/isle/pasture/bird_motion.gd")
	for mode in motion.AIR:
		for duration in [4.3,6.58,10.]:
			var previous=Vector3.ZERO
			var frames=roundi(duration*30.)
			for i in range(1,frames+1):
				var at=motion.circuit(mode,float(i)/frames,true,i/30.)
				check(previous.distance_to(at)>.002,"continuous "+mode)
				previous=at
			check(previous.length()<.001,"return "+mode)
	var photo=preload("res://scripts/isle/pasture/bird_photo.gd")
	var marks=[{"uid":"a","member":0,"x":.51,"y":.45},{"uid":"a","member":1,"x":.99,"y":.02}]
	check(photo.subject(marks,{})==marks[0],"manual shutter targets centered bird")
	check(photo.subject(marks,{"bird_uid":"a","bird_member":1})==marks[1],"clicked companion")
	var corner=photo.crop(Vector2i(440,276),marks[1])
	check(Rect2i(0,0,440,276).encloses(corner) and corner.has_point(Vector2i(436,6)),"edge crop")
	for paper in [Vector2i(136,84),Vector2i(194,126)]:
		var box=photo.print_crop(Vector2i(440,276),marks[1],paper)
		check(Rect2i(0,0,440,276).encloses(box) and box.has_point(Vector2i(436,6)),"print edges")
		# A distant companion needs extra sampling even on the compact print.
		var tiny=photo.print_crop(Vector2i(440,276),{"x":.99,"y":.02,"radius":.012},paper)
		var resolution=photo.detail_size(tiny,paper)
		var detail=photo.detail_crop(Vector2i(440,276),tiny,resolution)
		check(detail.has_area() and detail.has_point(Vector2(436,6)) and Rect2(0,0,440,276).encloses(detail),"small bird detail at frame edge")
		check(is_equal_approx(detail.size.aspect(),Vector2(resolution).aspect()),"square detail texels")
		check(photo.detail_size(Rect2i(Vector2i.ZERO,paper/2),paper)==Vector2i.ZERO,"native print for large subject")
		check(photo.detail_size(Rect2i(Vector2i.ZERO,paper/3),paper)==Vector2i.ZERO,"keep native three-pixel grain")
		check(photo.detail_size(Rect2i(Vector2i.ZERO,paper/5),paper)==paper/3,"limit small bird enlargement to three HUD pixels")
	var eco=preload("res://scripts/isle/pasture/bird_ecology.gd")
	var r=R.new()
	var s=r.data
	var visit={"kind":"sparrow","item":"farm_feeder","feature":"farm_feeder","place":"院","pid":"table","pos":[1,2,3],
		"age":4.,"length":84,"flush":0.,"near":false,"ate":false,"wet":false,"auto":false,"action":"停栖"}
	s.feeders.table=1
	check(eco.activity(s,visit,3,10.,false,1)=="啄食" and s.feeders.table==1,"first peck")
	visit.flush=4.
	visit.age=6.
	eco.activity(s,visit,3,10.,false,1)
	check(s.feeders.table==1,"interrupted peck")
	visit.flush=0.
	eco.activity(s,visit,3,10.,false,1)
	visit.age=8.
	check(eco.activity(s,visit,3,10.,false,1)=="叼走谷粒" and not s.feeders.has("table"),"take one grain")
	s.feeders.table=1
	eco.activity(s,visit,3,10.,false,1)
	check(s.feeders.table==1,"never take twice")
	visit.item=""
	visit.ate=false
	for step in 82:
		visit.age=step
		check(eco.activity(s,visit,3,10.,false,1)!="叼走谷粒","no phantom food")
	visit.kind="night"
	visit.age=7
	check(eco.activity(s,visit,3,11.,false,1)=="打盹","resting heron")
	visit.kind="light"
	visit.item="farm_bath"
	check(eco.activity(s,visit,3,11.,false,1)!="洗浴","dry bath")
	eco.rain(s,"table",3)
	check(eco.activity(s,visit,4,11.,false,1)=="洗浴" and not eco.full(s,"table",5),"rain pool")
	for stage in 4:
		for repeat in 3: check(eco.nest(s,"box","tit",10+stage)==eco.NEST[stage],"nest once each day")
	s.visits["4"]=visit
	var away=r.journey(11)
	away.visits["9"]=visit.duplicate(true)
	var copy=R.new()
	check(copy.restore(JSON.parse_string(JSON.stringify(s))) and copy.data.nests.box.stage==3,"nest persistence")
	check(copy.journey(11).visits.size()==1 and copy.journey(12).visits.is_empty() and copy.data.visits.has("4"),"separate habitats")
	var sound=preload("res://scripts/isle/pasture/pasture_audio.gd")
	for kind in A.STOCK.keys()+A.BIRDS.keys(): check(sound.clip(kind).get_length()>.05,"sound "+kind)

func _collect_label_texts(node: Node, out: Array[String]) -> void:
	if node is Label:
		out.append((node as Label).text)
	for ch in node.get_children():
		_collect_label_texts(ch, out)

func check_walk_pasture_and_agent_loop(k) -> void:
	var tm = k.tile_map
	var r = k.farming.ranch
	var Care = preload("res://scripts/isle/pasture/care.gd")
	var pc_start: Vector2i = k.get_player_cell()
	var coop_cell := Vector2i(-1, -1)
	var door_cell := Vector2i(-1, -1)
	var far_cell := Vector2i(-1, -1)
	for dz in range(-18, 19):
		for dx in range(-18, 19):
			var c := pc_start + Vector2i(dx, dz)
			if not tm.can_place_footprint(c.x, c.y, 3, 2, false, false):
				continue
			var dc := Vector2i(c.x + 1, c.y + 2)
			if not tm.get_walkable_land(dc.x, dc.y):
				continue
			if not k.tile_nav.are_cells_connected(pc_start, dc):
				continue
			# Find a connected start cell >= 4.0m away from door_cell on same height
			var found_far := Vector2i(-1, -1)
			for fdz in range(3, 8):
				for fdx in range(-4, 5):
					var fc := dc + Vector2i(fdx, fdz)
					if not tm.get_walkable_land(fc.x, fc.y):
						continue
					if tm.walk_height(fc.x, fc.y) != tm.walk_height(dc.x, dc.y):
						continue
					if tm.cell_center_world(fc.x, fc.y).distance_to(tm.cell_center_world(dc.x, dc.y)) < 4.0:
						continue
					if k.tile_nav.are_cells_connected(fc, dc):
						found_far = fc
						break
				if found_far.x >= 0:
					break
			if found_far.x >= 0:
				coop_cell = c
				door_cell = dc
				far_cell = found_far
				break
		if coop_cell.x >= 0:
			break
	check(coop_cell.x >= 0, "found walkable farm_coop site + far start cell")
	if coop_cell.x < 0:
		return

	var pid := "pf_test_coop_walk"
	tm.add_placement({"id": pid, "kind": "furniture", "item_id": "farm_coop", "cx": coop_cell.x, "cz": coop_cell.y, "w": 3, "h": 2, "rot": 0, "blocking": true, "meta": {}})
	k.tile_nav.setup(tm)
	var h: Dictionary = r.house(pid, "farm_coop")
	r.sync(tm)
	check(r.data.houses.has(pid), "ranch synced placed farm_coop")

	# 1. Empty coop journal label must show "喂食  ·  暂无动物" (not "已吃饱")
	var JournalScript = preload("res://scripts/isle/pasture/journal.gd")
	var journal = JournalScript.new()
	root.add_child(journal)
	journal.w = k.wildlife
	journal.k = k
	journal.r = r
	journal.pid = pid
	journal.h = h
	journal.page = "house"
	journal.list = VBoxContainer.new()
	journal.rail = HBoxContainer.new()
	journal.add_child(journal.list)
	journal.add_child(journal.rail)
	journal.house(tm.placements[pid])
	var lbls: Array[String] = []
	_collect_label_texts(journal, lbls)
	var joined := " | ".join(lbls)
	check(joined.contains("暂无动物") and not joined.contains("已吃饱"), "empty coop shows 暂无动物 instead of 已吃饱: " + joined)
	journal.free()

	# 2. Adopt free starter hen -> starter gift egg + reserve=3 + demand=1
	var offers: Array = r.offers(k.session.world_seed, k.wildlife.day(), h)
	var starter_offer: Dictionary = {}
	for off_v in offers:
		var off: Dictionary = off_v as Dictionary
		if String(off.get("kind", "")) == "hen" and bool(off.get("female", false)) and not off.has("offer"):
			starter_offer = off
			break
	check(not starter_offer.is_empty(), "found free starter hen offer")
	var ad: Dictionary = Care.apply(k, "adopt", pid, "", starter_offer)
	check(bool(ad.get("ok", false)), "adopted free starter hen: " + str(ad))
	var hens: Array = r.residents(h)
	check(hens.size() == 1 and int(h.reserve) == 3 and r.demand(h, k.wildlife.day()) == 1, "starter hen gift/reserve/demand initialized")
	var hen_id := String(hens[0].id)

	# 3. Walk from >=4m away to collect starter gift egg (real mover stamping + arrival + progress!)
	var far_wp: Vector3 = tm.cell_center_world(far_cell.x, far_cell.y)
	k.player_actor.current_anchor_pos = far_wp
	k.player_actor.position = far_wp
	k.player_controller.cancel_click_walk(true)
	var eggs_before: int = k.pockets.count_item("farm_egg")
	var started_collect: bool = k.wildlife.task("collect", pid, hen_id, false)
	check(started_collect and k.player_controller.is_moving() and int(k.wildlife.pending.get("task_token", 0)) > 0, "far collect started real click-walk with task_token")

	# Verify wildlife-vs-hero_life race guard: even if player_hold decayed to 0.0, busy/walk_to must block!
	k.hero_life.player_hold = 0.0
	check(k.hero_life.blocked(k), "hero_life.blocked() stays true while wildlife.pending active even at player_hold=0")
	var race_walk: Dictionary = k.hero_life.walk_to(k, {"cell": door_cell})
	check(not bool(race_walk.get("ok", true)) and String(race_walk.get("reason", "")) == "player_priority_active", "hero_life.walk_to refuses agent walk while wildlife work active")

	for _step in range(260):
		k.player_controller._process(0.05)
		k.wildlife.progress(0.05)
		if k.wildlife.pending.is_empty() and k.wildlife.job.is_empty():
			break
	check(k.pockets.count_item("farm_egg") == eggs_before + 1, "far walking collect delivered exactly 1 farm_egg into pockets")
	check(not bool(r.data.stock[hen_id].gift) and int(r.data.stock[hen_id].collected) == 1, "starter hen gift marked consumed after walking collect")

	# 4. Walk from >=4m away to feed hen (reserve 3 -> 2, demand 1 -> 0)
	k.player_actor.current_anchor_pos = far_wp
	k.player_actor.position = far_wp
	k.player_controller.cancel_click_walk(true)
	var started_feed: bool = k.wildlife.task("feed", pid, "", false)
	check(started_feed and k.player_controller.is_moving(), "far feed started real click-walk")
	for _step in range(260):
		k.player_controller._process(0.05)
		k.wildlife.progress(0.05)
		if k.wildlife.pending.is_empty() and k.wildlife.job.is_empty():
			break
	check(int(h.reserve) == 2 and r.demand(h, k.wildlife.day()) == 0, "far walking feed decremented reserve 3->2 and cleared demand 1->0")

	# 5. VisitingHerd mover-stamped token matching
	var vh = preload("res://scripts/isle/pasture/visiting_herd.gd").new()
	vh.k = k
	vh.root = Node3D.new()
	k.player_actor.get_parent().add_child(vh.root)
	var vn := Node3D.new()
	vn.position = k.player_actor.current_anchor_pos
	vh.root.add_child(vn)
	vh.visitors = [{"n": vn, "kind": "hen", "cell": far_cell, "amount": 1.0}]
	vh._route_seq = 9
	vh.route = {"kind": "pasture_work", "op": "visitor_pet", "index": 0, "pet_token": 9}
	vh.arrive({"kind": "pasture_work", "op": "visitor_pet", "index": 0, "pet_token": 999, "actor_cid": "clover", "execution_id": 1})
	check(vh.pet.is_empty() and not vh.route.is_empty(), "visiting_herd rejects mismatched pet_token")
	vh.arrive({"kind": "pasture_work", "op": "visitor_pet", "index": 0, "pet_token": 9, "actor_cid": "clover", "execution_id": 2})
	check(not vh.pet.is_empty() and vh.route.is_empty(), "visiting_herd accepts mover-stamped action with matching pet_token")
	vh.clear()

	# 6. Agent walk_to truthful source == "agent" + slow-frame (0.45s) completion without spurious interrupt
	k.player_actor.current_anchor_pos = far_wp
	k.player_actor.position = far_wp
	k.player_controller.cancel_click_walk(true)
	k.wildlife.stop()
	k.hero_life.player_hold = 0.0
	k.autonomy.on_agent_lease_acquired("clover", "pasture_regression_agent")
	var ag_w: Dictionary = k.hero_life.walk_to(k, {"cell": door_cell})
	check(bool(ag_w.get("ok", false)) and String(ag_w.get("state", "")) == "running", "agent walk_to accepted cleanly after wildlife idle")
	check(String(k.player_controller._clover().source) == "agent", "agent walk_to stamps truthful execution source == agent")
	for _step in range(80):
		k.player_controller._process(0.45)
		k.hero_life.tick(k, 0.45)
		if k.hero_life.plan.is_empty():
			break
	var last_out: Dictionary = k.hero_life.outcomes.front() if not k.hero_life.outcomes.is_empty() else {}
	check(String(last_out.get("state", "")) == "done", "agent walk_to completed cleanly under 0.45s slow frames without spurious interrupt: " + str(last_out))
	k.autonomy.on_agent_lease_ended("clover", 12, k.wildlife.day(), k.session.world_seed, tm, "pasture_regression_agent")
	k.wildlife.stop()
	tm.remove_placement(pid)
	k.tile_nav.setup(tm)
	r.sync(tm)
