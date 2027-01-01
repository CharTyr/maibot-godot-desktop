extends RefCounted

const R=preload("ranch.gd")
const S=preload("sculpt.gd")
const A=preload("almanac.gd")
const TM=preload("res://scripts/isle/world/isle_tile_map.gd")
const DIR=[Vector2i.RIGHT,Vector2i.DOWN,Vector2i.UP,Vector2i.LEFT]
const Sound=preload("pasture_audio.gd")
var lanes={}
var next_call=4.
var k
var units={}
var yard={}
var revision=-1
var t=0.
var update_in=0.
var job={}
var caught={}
var weather=""
var hour=0.
var season=""
var day=0
var plots={}

func clear():
	for u in units.values():
		if is_instance_valid(u.n): u.n.queue_free()
	units.clear()
	lanes.clear()
	yard.clear()
	revision=-1

func point(c):
	return k.tile_map.cell_center_world(c.x,c.y)

func make_yard(h,p):
	var tm=k.tile_map
	var door=R.door(p)
	var cells={}
	var water={}
	var grass={}
	var bounds=h.get("bounds",[])
	var shade=[]
	var edge=[]
	var q=[door]
	if not tm.get_walkable_land(door.x,door.y): q.clear()
	else: cells[door]=0
	while not q.is_empty():
		var c=q.pop_front()
		var wet=tm.is_water_cell(c.x,c.y)
		var e=tm.get_any_placement_at(c.x,c.y)
		var ramp=e.get("item_id")=="farm_ramp"
		if ramp: edge.append(c)
		if e.get("item_id")=="farm_grass": grass[c]=e.id
		if wet: water[c]=true
		for d in DIR:
			var to=c+d
			if cells.has(to) or not tm.in_bounds(to.x,to.y): continue
			if bounds.is_empty():
				if door.distance_to(to)>h.range: continue
			elif to.x<door.x-bounds[0] or to.y<door.y-bounds[1] or to.x>door.x+bounds[2] or to.y>door.y+bounds[3]: continue
			var next=tm.get_any_placement_at(to.x,to.y)
			if next.get("kind")=="tree" or String(next.get("kind","")).ends_with("_tree"):
				shade.append(c)
				continue
			var swim=tm.is_water_cell(to.x,to.y)
			if swim and (not (wet or ramp) or tm.is_water_obstacle_cell(to.x,to.y) or tm.get_ground(to.x,to.y)==TM.Ground.WATERFALL or tm.get_height(to.x,to.y)!=tm.get_height(c.x,c.y)): continue
			if not swim and (wet or not tm.get_walkable_land(to.x,to.y) or tm.get_ground(to.x,to.y)==TM.Ground.AIRPORT_DOCK or tm.walk_height(c.x,c.y)!=tm.walk_height(to.x,to.y)): continue

			cells[to]=cells[c]+1
			q.append(to)
	return {"door":door,"cells":cells,"water":water,"grass":grass,"shade":shade,"edge":edge,"range":h.range,"bounds":bounds.duplicate()}

func path(y,from,to,duck):
	var q=[from]
	var prev={from:from}
	while not q.is_empty():
		var c=q.pop_front()
		if c==to:
			var list=[]
			while c!=from:
				list.push_front(c)
				c=prev[c]
			return list
		for d in DIR:
			var other=c+d
			if prev.has(other) or not y.cells.has(other): continue
			if y.water.has(other)!=y.water.has(c) and (not duck or not y.edge.has(c) and not y.edge.has(other)): continue
			prev[other]=c
			q.append(other)
	return []

func retreat(h):
	return h.recall==day or hour>=19. or hour<5.5 or weather in ["storm","thunderstorm","heavy_rain"]

func react(id,mode,seconds=1.8):
	if not units.has(id): return
	var u=units[id]
	u.response=mode
	u.until=t+seconds
	u.wait=seconds
	if not k.is_desktop_pet_active(): Sound.play(u.n,k.farming.ranch.data.stock[id].kind)

func stall(a,h,r,y):
	var small=h.type=="farm_coop"
	var residents=r.residents(h)
	var rank=residents.find(a)
	var direction=Vector3.BACK.rotated(Vector3.UP,deg_to_rad(k.tile_map.placements[h.id].rot))
	var lateral=direction.cross(Vector3.UP)
	var columns=4 if small else 3
	var row=rank/columns
	var side=(rank%columns-(columns-1)*.5)*(.84 if small else 1.69)
	if a.kind=="sheep" and rank>0: side-=.29
	var site=k.tile_map.placements[h.id]
	var center=(k.tile_map.cell_center_world(site.cx,site.cz)+k.tile_map.cell_center_world(site.cx+site.w-1,site.cz+site.h-1))*.5
	var pos=center+lateral*side+direction*((-.81 if small else -.89)+row*(.67 if small else 1.63))
	var perch=a.kind=="hen" and r.adult(a)
	pos.y+=.58 if perch else .26
	if h.dirty>=2: pos+=direction*.13
	return pos

func lodging(u,a,h,y,r,dt):
	var back=retreat(h)
	var doorway=point(y.door)
	var dir=Vector3.BACK.rotated(Vector3.UP,deg_to_rad(k.tile_map.placements[h.id].rot))
	var threshold=doorway-dir*2.1+Vector3.UP*.24
	if not back and u.room==0: return false
	if u.room==0:
		if u.cell!=y.door: return false
		# Youngsters enter before adults. Only a single body crosses the threshold.
		if t<u.queue_at or lanes.get(h.id,a.id)!=a.id:
			u.mode="等候"
			return true
		lanes[h.id]=a.id
		u.room=1
		u.route=[]
	var target=threshold
	match u.room:
		1: u.mode="归舍"
		2:
			u.mode="走动"
			target=stall(a,h,r,y)
		3:
			if not back and t>=u.queue_at and lanes.get(h.id,a.id)==a.id:
				lanes[h.id]=a.id
				u.room=4
			else:
				var dark=hour>=19. or hour<5.5
				u.mode="睡觉" if dark else ("理羽" if h.type=="farm_coop" else "反刍")
				target=stall(a,h,r,y)
				if dark and a.kind=="hen" and r.adult(a): u.mode="栖木"
				if dark and a.kind=="sheep": u.mode="依偎"
				if a.kind=="hen" and not r.adult(a) and a.parents.size()>0:
					var parent=units.get(a.parents[0])
					if parent!=null and parent.home==h.id and parent.room==3:
						target=parent.n.position+parent.n.basis.x.normalized()*.29-Vector3.UP*.09
						u.mode="钻翅"
						parent.response="护雏"
						parent.until=t+.3
				u.n.position=u.n.position.move_toward(target,dt*1.8)
				u.n.rotation.y=lerp_angle(u.n.rotation.y,atan2(dir.x,dir.z),minf(1.,dt*5.))
				return true
		4: u.mode="走动"
		5:
			target=doorway
			u.mode="探头"
	var diff=target-u.n.position
	if diff.length()>.02: u.n.rotation.y=lerp_angle(u.n.rotation.y,atan2(diff.x,diff.z),minf(1.,dt*7.))
	u.n.position=u.n.position.move_toward(target,dt*2.07)
	if u.n.position.distance_to(target)<.025:
		u.room=(u.room+1)%6
		if u.room in [0,3]:
			lanes.erase(h.id)
			u.wait=.35
	return true

func decide(u,a,h,y,r):
	var c=u.cell
	var near=u.n.position.distance_to(k.player_actor.current_anchor_pos)
	var goal=c
	var mode="理羽" if h.type=="farm_coop" else "反刍"
	var duck=a.kind=="duck"
	var follow=a.parents[0] if not a.parents.is_empty() else ""
	var group=units.get(follow,{})
	if group.is_empty() or r.adult(a):
		for friend in r.residents(h):
			if friend.id!=a.id and friend.kind==a.kind and units.has(friend.id):
				group=units[friend.id]
				break
	var shelter=retreat(h)
	var hungry=a.fed<day
	var meadow=null
	if hungry and h.type=="farm_barn" and season!="winter":
		var best=INF
		for tile in y.grass:
			if r.data.plots.get(y.grass[tile],0)>day: continue
			var taken=false
			for peer in units.values():
				if peer.n!=u.n and not peer.route.is_empty() and peer.route.back()==tile:
					taken=true
					break
			if not taken and tile.distance_squared_to(c)<best:
				meadow=tile
				best=tile.distance_squared_to(c)
	if shelter:
		goal=y.door
		mode="睡觉" if hour>=19. or hour<5.5 else "归舍"
	elif u.laying:
		goal=y.door
		mode="产蛋"
	elif a.fed==day and u.meal!=day:
		u.meal=day
		goal=y.door
		mode="啄食" if h.type=="farm_coop" else "吃草"
	elif meadow!=null:
		goal=meadow
		mode="吃草"
	elif not r.adult(a) and not group.is_empty() and group.home==a.home and y.cells.has(group.cell):
		goal=group.cell
		mode=group.mode
		if duck and y.water.has(goal):
			var leader=group
			for other in r.residents(h):
				if other.id==a.id: break
				if other.kind=="duck" and other.parents==a.parents and units.has(other.id): leader=units[other.id]
			goal=leader.previous if y.cells.has(leader.previous) else leader.cell
			mode="游水" if y.water.has(goal) else "理羽"
		if a.kind=="cow" and group.mode=="吃草": mode="学吃草"
		if a.kind=="hen" and goal==c and randf()<.42:
			group.response="护雏"
			group.until=t+2.
			mode="钻翅"
	elif near<3. and k.player_controller.is_running():
		mode="奔跑"
		if a.trait==1 and not group.is_empty(): goal=group.cell
		elif a.trait==0: mode="探头"
		else: goal=y.door
	elif duck and not y.water.is_empty() and randf()<(.84 if a.likes==2 or k.is_currently_raining() else .53):
		goal=y.water.keys().pick_random()
		mode="扎水"
	elif (a.likes==1 or a.kind=="cow" and season=="summer") and not y.shade.is_empty() and randf()<.46:
		goal=y.shade.pick_random()
		mode="反刍"
	elif a.kind=="sheep" and not group.is_empty() and c.distance_to(group.cell)>3.:
		goal=group.cell
		react(a.id,"呼唤",1.25)
	elif (a.kind=="sheep" or a.trait==2) and not group.is_empty() and randf()<.45:
		goal=group.cell
	elif randf()<(.24 if a.trait==4 else .77):
		goal=y.cells.keys().pick_random()
		if a.likes==3 and randf()<.45: goal=y.door
		if y.water.has(goal) and not duck: goal=y.door
		mode={"duck":["理羽","甩水"],"hen":["沙浴","刨土","啄食"],"cow":["反刍","吃草"],"sheep":["吃草","蹭痒"]}[a.kind].pick_random()
	if mode=="沙浴" and k.is_currently_raining(): mode="理羽"
	if mode=="蹭痒": goal=y.door
	if not duck and y.water.has(goal): goal=y.door
	u.route=path(y,c,goal,duck)
	if mode=="产蛋" and goal==c: u.laying=false
	u.mode=mode
	u.wait=randf_range(2.,6.)*(.67 if a.trait==3 else 1.)
	if not r.adult(a): u.wait*=.33
	if mode=="睡觉": u.wait+=5.

func refresh_decor(r):
	for pid in plots:
		var prop=k.world_props._prop_nodes.get(pid)
		if not is_instance_valid(prop): continue
		prop.scale.y=.24 if season=="winter" or r.data.plots.get(pid,0)>day else 1.
	for h in r.data.houses.values():
		var prop=k.world_props._prop_nodes.get(h.id)
		if not is_instance_valid(prop): continue
		var canopy=prop.find_child("Canopy",true,false)
		if canopy: canopy.visible=not retreat(h) or r.residents(h).is_empty() or prop.global_position.distance_squared_to(k.camera_rig.locked_target_pos)>180.
		var eggs=[]
		for a in r.residents(h):
			if a.gift: eggs.append(r.product(a))
			if a.ready: eggs.append(r.product(a))
		var signature=str([h.feed,h.dirty,h.birth.get("due",-2),eggs,h.feather,day])
		if prop.get_meta("yard_state","")==signature: continue
		prop.set_meta("yard_state",signature)
		var decor=prop.get_node_or_null("Produce")
		if decor: decor.free()
		decor=Node3D.new()
		decor.name="Produce"
		prop.add_child(decor)
		var nest=fixture(h,1)
		var z=nest.z
		var x=nest.x
		var cat=k.world_props.catalog
		if h.feed:
			var feed=S.new().prop(cat,r.food(h))
			decor.add_child(feed)
			feed.position=Vector3(-x,.68,z)
			feed.scale=Vector3(1.4,minf(.9,h.feed*.15),.8)
		if h.type=="farm_coop":
			for i in mini(4,eggs.size()):
				var egg=S.new().prop(cat,eggs[i])
				decor.add_child(egg)
				egg.position=Vector3(x+.22*(i-1),.54,z+.07*(i%2))
			if h.feather!="":
				var f=S.new().prop(cat,h.feather)
				decor.add_child(f)
				f.position=Vector3(.81,.32,z)
		for i in h.dirty:
			var hay=S.new().prop(cat,"farm_hay")
			decor.add_child(hay)
			hay.position=Vector3((i-1)*.45,.32,z-.12)
			hay.scale=Vector3(1,.22,1)
			hay.rotation.y=i*1.7
		if h.birth.get("due",-1)>=0 and h.birth.due<=day:
			var ready=S.new().prop(cat,"farm_duck_egg" if h.type=="farm_coop" else "bell")
			decor.add_child(ready)
			ready.position=Vector3(0,.75,z)
			ready.create_tween().set_loops().tween_property(ready,"rotation:z",.3,.6).from(-.3)

func fixture(h,side):
	if h.type=="farm_coop": return Vector3(side*1.54,.58,1.47)
	return Vector3(side*2.04,.58,2.14)

func tick(dt,root,cat):
	t+=dt
	update_in-=dt
	var r=k.farming.ranch
	var tm=k.tile_map
	if revision!=tm.semantic_revision+tm.nav_revision+tm.terrain_revision:
		yard.clear()
		revision=tm.semantic_revision+tm.nav_revision+tm.terrain_revision
		plots.clear()
		r.sync(tm)
		for p in tm.placements.values():
			if p.get("item_id")=="farm_grass": plots[p.id]=true
			if p.get("item_id") in A.SHEDS: r.house(p.id,p.item_id)
		lanes.clear()
		for u in units.values():
			u.route=[]
			if u.room!=0: u.n.position=point(u.cell)
			u.room=0
			u.wait=0.
		update_in=0
	if update_in<=0:
		day=maxi(k.clock.high_water_day_key,k.clock.get_current_day_key())
		hour=k.clock.get_hour_float()
		season=k.clock.get_season_id()
		var sample=k.get_live_weather_sample()
		weather="storm" if sample.get("rain_amount",0.)>.67 else sample.get("weather_id","")
		r.settle(day)
		refresh_decor(r)
		for h in r.data.houses.values():
			if not tm.placements.has(h.id): continue
			if not yard.has(h.id) or yard[h.id].range!=h.range or yard[h.id].bounds!=h.get("bounds",[]): yard[h.id]=make_yard(h,tm.placements[h.id])
			if h.feed>0: r.distribute(h,day)
			if h.silo and h.reserve>0 and hour>=6 and hour<19 and r.demand(h,day)>0:
				var qty=mini(h.reserve,r.demand(h,day))
				h.reserve-=qty
				h.feed+=qty
				r.distribute(h,day)
		update_in=1.
	for id in units.keys():
		if not r.data.stock.has(id) or r.adult(r.data.stock[id])==units[id].n.get_meta("young") or r.data.stock[id].home!=units[id].home:
			for key in lanes.keys():
				if lanes[key]==id: lanes.erase(key)
			units[id].n.queue_free()
			units.erase(id)
	for a in r.data.stock.values():
		if not yard.has(a.home): continue
		var y=yard[a.home]
		var h=r.data.houses[a.home]
		if not units.has(a.id):
			var animal=S.new().build(cat,a)
			root.add_child(animal)
			animal.position=point(y.door)
			units[a.id]={"n":animal,"cell":y.door,"route":[],"home":a.home,"mode":"探头","wait":.4+(1.5 if a.trait==1 else .1),"meal":a.fed,"spawn":t,"shaking":0.,"previous":y.door,"response":"","until":0.,"room":0,"back":false,"queue_at":0.,"laying":false,"laid":a.last}
		var u=units[a.id]
		var n=u.n
		if not y.cells.has(u.cell) or (not u.route.is_empty() and not y.cells.has(u.route[0])):
			for key in lanes.keys():
				if lanes[key]==a.id: lanes.erase(key)
			u.room=0
			u.cell=y.door
			n.position=point(y.door)
			u.route=[]
		n.visible=not y.cells.is_empty()
		if not n.visible: continue
		var back=retreat(h)
		if back!=u.back:
			for key in lanes.keys():
				if key!=h.id and lanes[key]==a.id: lanes.erase(key)
			u.back=back
			u.queue_at=t+.13*(a.spots%5)+(1.25 if back==r.adult(a) else 0.)+(.8 if not back and a.trait==1 else 0.)
			u.route=[]
			u.wait=0.
		if u.laid!=a.last:
			u.laid=a.last
			u.laying=h.type=="farm_coop" and a.female and (a.ready or h.birth.get("mother")==a.id)
			if u.laying: u.wait=0.
		var mode=u.mode
		if mode=="归舍" and u.route.is_empty(): mode="反刍" if h.type=="farm_barn" else "理羽"
		var active=job.get("aid")==a.id
		var still=active or caught.has(a.id)
		if still:
			mode=job.get("mode","张望") if active else "张望"
			u.wait=.35
		elif lodging(u,a,h,y,r,dt):
			mode=u.mode
		elif not u.route.is_empty():
			var step=u.route.front()
			var ramp_key=""
			if y.water.has(step)!=y.water.has(u.cell):
				ramp_key=str(step if y.edge.has(step) else u.cell)
				if lanes.get(ramp_key,a.id)!=a.id:
					S.pose(n,t,"张望")
					continue
				lanes[ramp_key]=a.id
			if not back and step!=y.door and step!=u.cell:
				for peer in units.values():
					if peer.n==n or peer.room!=0 or peer.home!=h.id: continue
					if peer.cell==step and peer.route.is_empty() and peer.wait>.5:
						u.wait=minf(u.wait,.65)
						u.route.clear()
						break
				if u.route.is_empty(): continue
			var target=point(step)
			var diff=target-n.position
			var wet=y.water.has(step)
			var running=u.mode in ["奔跑","睡觉","归舍"] or (u.meal==day and u.mode=="啄食")
			mode="游水" if wet else ("奔跑" if running else "走动")
			n.rotation.y=lerp_angle(n.rotation.y,atan2(diff.x,diff.z),minf(1.,dt*7.))
			n.position=n.position.move_toward(target,dt*(2.46 if running else 1.31))
			if n.position.distance_to(target)<.04:
				if y.water.has(u.cell) and not wet: u.shaking=1.
				u.previous=u.cell
				if ramp_key!="": lanes.erase(ramp_key)
				u.cell=step
				u.route.pop_front()
				if wet and k.terrain_chunks!=null: k.terrain_chunks.push_water_ripple(Vector2(target.x,target.z),.5)
		else:
			if u.mode=="吃草" and y.grass.has(u.cell) and a.fed<day and h.type=="farm_barn" and season!="winter":
				var pid=y.grass[u.cell]
				if r.data.plots.get(pid,0)<=day:
					r.data.plots[pid]=day+2
					a.partial+=1
					if a.partial==r.ration(a):
						a.partial=0
						a.fed=day
						u.meal=day
			u.wait-=dt
			if u.wait<=0: decide(u,a,h,y,r)
		if u.shaking>0:
			mode="甩水"
			u.shaking-=dt
		var body_pad: float = .42 if a.kind in ["cow","sheep"] else .28
		for neighbor in units.values():
			if neighbor.n==n or u.room!=0 or neighbor.room!=0: continue
			var diff=n.position-neighbor.n.position
			if diff.length_squared()<.72:
				var side=diff.normalized() if diff.length()>.02 else Vector3.RIGHT.rotated(Vector3.UP,a.spots)
				var dst=n.position+side*dt*.55
				if TM.world_to_cell(dst.x,dst.z)==u.cell and not still and not tm.is_creature_obstacle_world(dst,body_pad,a.home): n.position=dst
		if u.room==0 and h.dirty>=2 and mode in ["睡觉","反刍"] and u.cell==y.door:
			var dirty_x: float = move_toward(n.position.x,point(u.cell).x+(.62 if a.spots%2 else -.62),dt*.4)
			var dirty_p: Vector3 = Vector3(dirty_x,n.position.y,n.position.z)
			if not tm.is_creature_obstacle_world(dirty_p,body_pad,a.home):
				n.position.x=dirty_x
		var age=t-u.spawn
		if u.room==0 and not r.adult(a) and age<1.2 and a.parents.size() and units.has(a.parents[0]):
			var mother=units[a.parents[0]]
			var birth_p: Vector3 = mother.n.position+Vector3.RIGHT*.7*smoothstep(0.,1.2,age)
			var birth_c: Vector2i = TM.world_to_cell(birth_p.x,birth_p.z)
			if not tm.get_walkable_land(birth_c.x,birth_c.y) or tm.is_water_cell(birth_c.x,birth_c.y) or tm.walk_height(birth_c.x,birth_c.y)!=tm.walk_height(mother.cell.x,mother.cell.y) or tm.is_creature_obstacle_world(birth_p,.26,a.home):
				birth_p=mother.n.position-Vector3.RIGHT*.7*smoothstep(0.,1.2,age)
				birth_c=TM.world_to_cell(birth_p.x,birth_p.z)
				if not tm.get_walkable_land(birth_c.x,birth_c.y) or tm.is_water_cell(birth_c.x,birth_c.y) or tm.walk_height(birth_c.x,birth_c.y)!=tm.walk_height(mother.cell.x,mother.cell.y) or tm.is_creature_obstacle_world(birth_p,.26,a.home):
					birth_p=mother.n.position
			n.position=birth_p
			u.cell=mother.cell
			u.route=[]
			u.wait=.3
			if a.kind in ["hen","duck"]: S.pose(mother.n,t,"奔跑")
		n.scale=Vector3.ONE*(1. if r.adult(a) else .54)
		if age<1.2:
			n.scale.y*=.42+.58*smoothstep(0.,1.2,age)
			n.rotation.z=.24*sin(age*11.)*(1.-age/1.2)
		else: n.rotation.z=0.
		if u.room==0 and mode=="走动" and a.kind=="sheep" and not r.adult(a): n.position.y=point(u.cell).y+.17*absf(sin(t*7.))
		if not still and u.until>t: mode=u.response
		if mode=="钻翅" and u.room==0 and not a.parents.is_empty() and units.has(a.parents[0]):
			var parent=units[a.parents[0]]
			if parent.cell==u.cell: n.position=n.position.move_toward(parent.n.position+parent.n.basis.x*.32,dt*1.6)
		if mode in ["啄食","吃草"] and u.cell==y.door and u.meal==day:
			var bin_node=k.world_props._prop_nodes.get(h.id)
			if is_instance_valid(bin_node):
				var trough=bin_node.to_global(fixture(h,-1))
				var target=Vector3(trough.x,n.position.y,trough.z)
				var delta=target-n.position
				n.rotation.y=lerp_angle(n.rotation.y,atan2(delta.x,delta.z),minf(1.,dt*6.))
		if mode=="产蛋" and u.cell==y.door:
			var prop=k.world_props._prop_nodes.get(h.id)
			if is_instance_valid(prop):
				var nest=prop.to_global(fixture(h,1))
				n.position=n.position.move_toward(nest,dt*1.63)
				u.laying=false
				if u.wait<.94: n.position=n.position.move_toward(point(y.door),dt*4.6)
		u.display=mode
		var wool=1. if a.ready or a.collected==0 else a.progress/3.
		if mode=="剪毛": wool=1.-job.get("fraction",0.)
		if n.position.distance_squared_to(k.camera_rig.locked_target_pos)<2800.:
			if not k.is_desktop_pet_active(): S.pose(n,t+a.spots*.01,mode,wool)
	if not k.is_desktop_pet_active() and hour>=5.5 and hour<19. and t>=next_call:
		next_call=t+randf_range(10.,23.)
		var nearby=[]
		for u in units.values():
			if u.room==0 and u.n.visible and u.n.position.distance_to(k.camera_rig.locked_target_pos)<18.: nearby.append(u)
		if not nearby.is_empty():
			var singer=nearby.pick_random()
			Sound.play(singer.n,singer.n.get_meta("species"),1.34 if singer.n.get_meta("young") else randf_range(.93,1.06))
