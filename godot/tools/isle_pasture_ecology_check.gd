extends "res://tools/isle_pasture_live_check.gd"
const GuestHerd=preload("res://scripts/isle/pasture/visiting_herd.gd")
const Snapshot=preload("res://scripts/isle/social/isle_home_snapshot.gd")

func fill(kern,site,from,kind):
	var index=-1
	kern.pockets.add_item(kind)
	for i in kern.pockets.slots.size():
		if kern.pockets.peek_slot(i).get("id")==kind: index=i
	var placed=kern.trees.place_furniture_from_pocket(index,from,Vector2i.ZERO,0,site,[],kern.home,kern.game.catalog)
	check(placed.ok,"place "+str(placed))
	if not placed.ok: return
	var r=kern.farming.ranch
	var h=r.house(placed.entry.id,kind)
	h.expanded=true
	var species=["hen","duck"] if kind=="farm_coop" else ["cow","sheep"]
	for i in r.capacity(h):
		var a=r.allocate(r.candidate(species[i%2],i*37,true,i>=4),h)
		if i>=4: a.parents=[r.residents(h)[i%2].id,r.residents(h)[2+i%2].id]
		r.data.stock[a.id]=a

func work():
	var game=load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await frames(16)
	k=game.isle_kernel
	if not k.session.volatile_mode:
		quit(2)
		return
	k.clock.sim_now_utc_override=k.clock.get_now_utc_sec()+int(3600.*(10.-k.clock.get_hour_float()))
	var w=k.wildlife
	var tm=k.tile_map
	var r=k.farming.ranch
	k.hero_life.interrupt(k,true)
	k.hero_life.player_hold=240.
	k.pockets.upgrade_capacity(40)
	var pairs=0
	var first
	for radius in range(0,40):
		for x in range(55-radius,56+radius):
			for z in range(50-radius,51+radius):
				if not tm.can_place_footprint(x,z,8,6,true,false,"",true): continue
				var site=Vector2i(x,z)
				var pc=site+Vector2i(3,4)
				if pairs==0: first=pc
				k.teleport_player_to_cell(pc)
				fill(k,site+Vector2i(0,1),pc,"farm_coop")
				fill(k,site+Vector2i(4,0),pc,"farm_barn")
				pairs+=1
				break
			if pairs>=2: break
		if pairs>=2: break
	check(r.data.stock.size()==28,"full house")
	if r.data.stock.size()!=28: quit(1);return
	k.teleport_player_to_cell(first)
	k.world_props.sync_active_props(TM.cell_to_acre(first.x,first.y),1,true)
	k.camera_rig.snap_immediate(tm.cell_center_world(first.x,first.y-1))
	k.camera_rig.set_zoom_target(1.1,true)
	await frames(14)
	for h in r.data.houses.values(): h.recall=w.day()
	var start=Time.get_ticks_msec()
	for i in 360: w.herd.tick(.15,w.root,game.catalog)
	var housed=0
	for u in w.herd.units.values():
		if u.room==3: housed+=1
		else: print("not in stall ",u.home,u.cell,u.room,u.mode,u.route)
	print("Housed ",housed," time ",Time.get_ticks_msec()-start)
	check(housed==28,"all behind door")
	await shot("stalls")
	for h in r.data.houses.values(): h.recall=-1
	for i in 400: w.herd.tick(.15,w.root,game.catalog)
	for u in w.herd.units.values(): check(u.room==0 and u.n.transform.is_finite(),"returned to pasture")
	await shot("outdoors")
	# Exercise the background tick without changing the desktop window.
	var prior=k._desktop_pet_mode
	var fake=Pet.new()
	k._desktop_pet_mode=fake
	var before=r.data.birds.duplicate(true)
	for season in ["spring","summer","autumn","winter"]:
		for h in r.data.houses.values(): h.recall=-1
		for cycle in 120:
			w.herd.update_in=2.
			w.herd.hour=cycle*.2
			w.herd.season=season
			w.herd.weather="storm" if cycle in range(60,80) else "clear"
			w.herd.tick(.5,w.root,game.catalog)
			w.flock.tick(.5,w.root,game.catalog)
		check(r.data.birds==before and r.valid(tm),"background "+season)
	k._desktop_pet_mode=prior
	fake.free()
	w.herd.update_in=0.
	var first_id=r.data.stock.keys()[3]
	var animal=r.data.stock[first_id]
	w.show("give",animal.home,animal.id)
	await frames(9)
	w.panel().farewell()
	await frames(5)
	check(r.data.history.get(first_id,{}).has("keepsake"),"archived picture")
	w.show("archive","",first_id)
	await shot("keepsake")
	w.panel().close_modal()
	var guest=GuestHerd.new()
	guest.k=k
	var resident=r.data.stock.values()[0]
	var old_name=resident.name
	resident.name="私密昵称"
	var packet=Snapshot.pack(k)
	resident.name=old_name
	check(not packet.is_empty(),"pack herd")
	if packet.is_empty(): quit(1);return
	var decoded=Snapshot.decode(packet.manifest,packet.blobs)
	var shared=decoded.get("interiors_and_shop_chunk",{}).get("herd",[])
	check(shared.size()==r.data.stock.size() and not JSON.stringify(packet).contains("私密昵称"),"public appearance only")
	for row in shared: check(row.size()==8,"limited guest fields")
	if shared.is_empty(): quit(1);return
	var invalid=shared[0].duplicate()
	invalid[4]=1.5
	shared.append(invalid)
	k.session.set_meta("visiting_herd",shared)
	guest.tick(k,.1)
	check(guest.visitors.size()==r.data.stock.size(),"visiting herd")
	if guest.visitors.is_empty(): quit(1);return
	var sat=guest.visitors[0]
	k.teleport_player_to_cell(sat.cell)
	guest.route={"kind":"pasture_work","op":"visitor_pet","index":0}
	guest.arrive(guest.route)
	check(not guest.pet.is_empty(),"visitor interaction")
	guest.tick(k,1.35)
	guest.clear()
	k.session.remove_meta("visiting_herd")
	check(r.valid(tm),"valid after interactions")
	var home_visits=r.data.visits.duplicate(true)
	var trip=k.mystery_tour
	var departed=trip.activate_tour_runtime(tm,{"ok":true,"tour_seed":377,"force_biome":"island"})
	check(departed.ok and trip.tour_map!=tm,"generate excursion")
	var cell=trip.tour_info.get("spawn_cell",Vector2i(56,68))
	k.camera_rig.snap_immediate(trip.tour_map.cell_center_world(cell.x,cell.y))
	w.tick(.1)
	w.tick(.1)
	check(w.flock.touring and r.data.visits==home_visits and not r.data.expedition.visits.is_empty(),"separate trip")
	check(trip.return_to_main_island().ok,"return")
	w.tick(.1)
	w.tick(.1)
	test_feeder(first,w,r,tm,game)
	test_pelican(w,r,tm,game)
	game.queue_free()
	await frames(4)
	print("ECOLOGY failures=",bad)
	quit(1 if bad else 0)

func test_pelican(w,r,tm,game):
	var shore=preload("res://scripts/isle/pasture/pelican_encounter.gd")
	var cell=Vector2i.ZERO
	var pt=Vector3.ZERO
	for z in range(5,tm.HEIGHT-5):
		for x in range(5,tm.WIDTH-5):
			if not tm.get_walkable_land(x,z) or not tm.is_water_cell(x+2,z): continue
			pt=tm.cell_center_world(x+2,z)
			if not shore.shore_clear(tm,pt,tm.cell_center_world(x,z)): continue
			cell=Vector2i(x,z)
			break
		if cell!=Vector2i.ZERO: break
	check(cell!=Vector2i.ZERO,"clear shore")
	if cell==Vector2i.ZERO: return
	w.flock.clear()
	k.teleport_player_to_cell(cell)
	var start=k.player_actor.current_anchor_pos
	var s=r.data
	s.visits.clear()
	s.wait=60.
	var v={"kind":"pelican","place":"海","item":"","pid":"","pos":[pt.x,pt.y,pt.z],"age":8.,"length":110,
		"flush":0.,"near":true,"ate":false,"wet":false,"auto":false,"action":"停栖"}
	s.serial+=1
	var uid=str(int(s.serial))
	s.visits[uid]=v
	var gape=false
	var embarrassed=false
	for i in 90:
		w.flock.tick(.1,w.root,game.catalog)
		var n=w.flock.nodes[uid]
		if v.action=="吃不下" and n.get_node("Head/Jaw").rotation.x>1.: gape=true
		if n.get_node("Sweat").visible: embarrassed=true
	check(gape and embarrassed and v.get("tried_meal",false),"pelican gag")
	check(not is_instance_valid(w.flock.encounter.bird) and not w.flock.nodes[uid].get_node("Sweat").visible,"return to normal")
	check(k.player_actor.current_anchor_pos.is_equal_approx(start) and r.valid(tm),"no movement or invalid state")
	v.erase("tried_meal")
	v.near=true
	v.action="张望"
	for i in 23: w.flock.tick(.1,w.root,game.catalog)
	check(w.flock.encounter.bird==w.flock.nodes[uid],"second visit")
	k.teleport_player_to_cell(cell+Vector2i.LEFT)
	w.flock.tick(.1,w.root,game.catalog)
	check(w.flock.encounter.backing and v.action!="吃不下","leaving interrupts")
	test_airborne(w,s,pt,game)

func test_airborne(w,s,pt,game):
	w.flock.clear()
	s.visits.clear()
	s.wait=60.
	var v={"kind":"gull","place":"海","item":"","pid":"","pos":[pt.x,pt.y,pt.z],"age":2.,"length":120,
		"flush":0.,"near":false,"ate":false,"wet":false,"auto":false,"action":"停栖"}
	# Force a long circuit, which used to stall at second five.
	for length in range(48,121):
		var seed_value=absi(hash([v.kind,v.pos,length]))
		if seed_value%3==2 and (seed_value>>4)%20>=14:
			v.length=length
			break
	s.serial+=1
	var uid=str(int(s.serial))
	s.visits[uid]=v
	var last=pt
	var longest=0.
	var stalled=false
	for i in 105:
		w.flock.tick(.1,w.root,game.catalog)
		var pos=w.flock.nodes[uid].position
		if v.action=="盘旋":
			longest=maxf(longest,v.elapsed)
			if pos.distance_to(last)<.02: stalled=true
		last=pos
	check(longest>5.8 and not stalled,"long flight reaches the end without hovering")
	v.flush=8.
	v.escape_yaw=1.35
	for i in 79:
		w.flock.tick(.1,w.root,game.catalog)
		var pos=w.flock.nodes[uid].position
		if i>0: check(pos.distance_to(last)>.08,"moving while startled")
		last=pos

func test_feeder(first,w,r,tm,game):
	k.teleport_player_to_cell(first)
	k.pockets.add_item("farm_feeder")
	var index=-1
	for i in k.pockets.slots.size():
		if k.pockets.peek_slot(i).get("id")=="farm_feeder": index=i
	var cell=first+Vector2i(-2,1)
	var placed=k.trees.place_furniture_from_pocket(index,first,Vector2i.ZERO,0,cell,[],k.home,game.catalog)
	check(placed.ok,"place feeder "+str(placed))
	if not placed.ok: return
	w.flock.clear()
	var s=r.data
	s.visits.clear()
	s.wait=60.
	var pid=placed.entry.id
	s.feeders[pid]=1
	var pt=tm.cell_center_world(cell.x,cell.y)+Vector3.UP*1.55
	s.serial+=1
	var leader={"kind":"sparrow","feature":"farm_feeder","place":"院","pid":pid,"item":"farm_feeder",
		"pos":[pt.x,pt.y,pt.z],"age":0.,"length":50.,"flush":0.,"near":false,"ate":false,"wet":false,"auto":false,"action":"停栖"}
	s.visits[str(int(s.serial))]=leader
	w.flock.add_waiter(s,leader)
	var second=s.visits[str(int(s.serial))]
	for i in 35: w.flock.tick(.1,w.root,game.catalog)
	var waiting=w.flock.nodes[str(int(s.serial))]
	check(leader.action=="啄食" and second.action=="停栖" and s.feeders.has(pid),"sparrows take turns")
	check(absf(waiting.position.y-pt.y-.068)<.01 and not waiting.get_node("Arm1").visible,"wait on rim with folded wings")
	for i in 42: w.flock.tick(.1,w.root,game.catalog)
	check(leader.ate and not second.ate and not s.feeders.has(pid),"only one bird gets grain")
	s.feeders[pid]=1
	for i in 18: w.flock.tick(.1,w.root,game.catalog)
	check(second.ate and not s.feeders.has(pid),"waiting bird uses refill")

class Pet extends Node:
	var is_active=true
