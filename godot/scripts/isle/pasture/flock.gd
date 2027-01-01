extends RefCounted
const Eco=preload("bird_ecology.gd")
var touring=false
var decor_timer=0.
const Motion=preload("bird_motion.gd")
const A=preload("almanac.gd")
const S=preload("sculpt.gd")
const TM=preload("res://scripts/isle/world/isle_tile_map.gd")
const DIRS=[Vector2i.LEFT,Vector2i.UP,Vector2i.RIGHT,Vector2i.DOWN]
var k
var nodes={}
var chirp_timer=5.
const TREES=["tree","fruit_tree","hardwood_tree","cedar_tree","money_tree","palm_tree"]
var now=0.
var after_rain=false
var subtitle=""
var alert_time=0.
var encounter=preload("pelican_encounter.gd").new()

func clear():
	encounter.bird=null
	for n in nodes.values():
		if is_instance_valid(n): n.queue_free()
	nodes.clear()

static func pos_of(v):
	return Vector3(v.pos[0],v.pos[1],v.pos[2])


static func _pick_clear_offset(tm, base_p: Vector3, offsets: Array, ignore_pid: String = "") -> Vector3:
	for ov in offsets:
		var cand: Vector3 = base_p + (ov as Vector3)
		var cc := TM.world_to_cell(cand.x, cand.z)
		if not tm.in_bounds(cc.x, cc.y) or tm.is_water_cell(cc.x, cc.y):
			continue
		if not tm.is_creature_obstacle_world(cand, .34, ignore_pid):
			return cand
	return Vector3.INF

func choose_sites(focus,tm,s):
	var sites=[]
	var center=TM.world_to_cell(focus.x,focus.z)
	var hero=k.player_actor.current_anchor_pos
	for z in range(-7,8):
		for x in range(-8,9):
			var c=center+Vector2i(x,z)
			if not tm.in_bounds(c.x,c.y): continue
			var p=tm.cell_center_world(c.x,c.y)
			var item=tm.get_any_placement_at(c.x,c.y)
			var id=item.get("item_id","")
			var type=""
			var bias=0
			var feature="ground"
			if tm.get_ground(c.x,c.y)==TM.Ground.WATERFALL: continue
			if tm.is_water_cell(c.x,c.y) and not tm.is_bridge_cell(c.x,c.y):
				if tm.is_water_obstacle_cell(c.x,c.y) or tm.is_water_obstacle_world(p.x,p.z,.52): continue
				type="湖" if tm.is_freshwater_cell(c.x,c.y) else "海"
				if tm.is_lake() and type=="海": sites.append(["湖",p,"","",1,"water"])
				for d in DIRS:
					var adj_x: int = c.x+d.x
					var adj_z: int = c.y+d.y
					if tm.get_walkable_land(adj_x,adj_z) and tm.get_ground(adj_x,adj_z)!=TM.Ground.AIRPORT_DOCK:
						sites.append(["岸",p,"","",0,"shore"])
						break
			elif id in ["farm_feeder","farm_box","farm_bath"]:
				type="院"
				var fixture=tm.placements[item.id]
				p=tm.cell_center_world(fixture.cx,fixture.cz)
				p.y+={"farm_feeder":1.55,"farm_box":2.49,"farm_bath":1.20}[id]
				if tm.is_creature_obstacle_world(p,.32,item.id): continue
				feature=id
				if id=="farm_box": type="林"
				if id=="farm_box": bias=5
				if id=="farm_bath" and Eco.full(s,item.id,k.clock.get_current_day_key()): bias=6
				if id=="farm_feeder" and s.feeders.get(item.id,0)>0: bias=8
			elif item.get("kind") in ["player_house","villager_house","cafe_cabin"] or id in A.SHEDS:
				if c.y!=item.cz+item.h-1: continue
				type="院"
				feature="eave"
				p.y+=3.05 if id in A.SHEDS else 4.45
				if tm.is_creature_obstacle_world(p,.32,item.id): continue
				bias=2
			elif item.get("kind") in TREES:
				if int(item.get("stage",4))<3: continue
				type="果" if item.kind=="fruit_tree" or item.get("subtype","")=="fruit" else "林"
				feature="fruit" if type=="果" and item.get("fruit_count",3)>0 else "tree"
				p+=Vector3(.57,4.22,.71)
				if tm.is_creature_obstacle_world(p,.35,item.id): continue
				if type=="果": sites.append(["林",p,item.id,id,0,feature])
			elif item.get("kind")=="crop" and id=="start_wheat" and item.get("meta",{}).get("stage",0)>=3:
				type="院"
				feature="grain"
				bias=2
				var crop_off: Vector3 = _pick_clear_offset(tm,p,[Vector3(0.,0.,.76),Vector3(0.,0.,-.76),Vector3(.76,0.,0.),Vector3(-.76,0.,0.),Vector3.ZERO],item.id)
				if not crop_off.is_finite(): continue
				p=crop_off
			elif item.get("kind") in ["bush","shrub","flower"]:
				type="果"
				feature="bush"
				var bush_off: Vector3 = _pick_clear_offset(tm,p,[Vector3(0.,0.,.66),Vector3(0.,0.,-.66),Vector3(.66,0.,0.),Vector3(-.66,0.,0.),Vector3.ZERO],item.id)
				if not bush_off.is_finite(): continue
				p=bush_off
			elif item.get("kind")=="fence":
				type="院"
				feature="fence"
				p.y+=1.15
				if tm.is_creature_obstacle_world(p,.32,item.id): continue
			elif tm.get_walkable_land(c.x,c.y) and (x*7+z*3)%4==0:
				if tm.get_ground(c.x,c.y)==TM.Ground.AIRPORT_DOCK or not item.is_empty(): continue
				if tm.is_creature_obstacle_world(p,.45): continue
				type="院"
			if type=="" or hero.distance_to(p)<(1.8 if k.player_actor.is_seated_or_seating() else 3.6): continue
			sites.append([type,p,item.get("id",""),id,bias,feature])
	return sites

func populate(s,tm):
	var limit=3 if tm.is_lake() else 2
	var weather=k.get_live_weather_sample()
	if weather.get("rain_amount",0.)>.66 or weather.get("wind",0.)>.64: limit=1
	if s.visits.size()>=limit: return
	var focus=k.camera_rig.locked_target_pos if k.camera_rig!=null else k.player_actor.current_anchor_pos
	var sites=choose_sites(focus,tm,s)
	var hour=k.clock.get_hour_float()
	var night=hour<5.5 or hour>=19.
	var rng=RandomNumberGenerator.new()
	rng.seed=hash([k.session.world_seed,int(s.serial),k.clock.high_water_day_key,k.clock.get_season_id()])
	var pool={}
	var discovered=k.farming.ranch.data.birds if touring else s.birds
	var tailwind=touring or (s.serial%5==3 and not s.feeders.is_empty())
	var spaces=limit-s.visits.size()
	for existing in s.visits.values(): spaces-=existing.get("extra",0)
	for site in sites:
		if not pool.has(site[0]): pool[site[0]]=[]
		pool[site[0]].append(site)
	var present=[]
	for v in s.visits.values(): present.append(v.kind)
	for slot in maxi(0,spaces):
		if spaces<=0: break
		var best=-1000.
		var pick=""
		var anchor=[]
		for id in A.BIRDS:
			var b=A.BIRDS[id]
			var locations=pool.get(b[1],[]).duplicate()
			if id in Eco.TABLE_BIRDS+Eco.FRUIT or tailwind and id in ["bluebird","light","red"]:
				for option in pool.get("院",[]):
					if option[3]=="farm_bath" or option[3]=="farm_feeder" and (id in Eco.TABLE_BIRDS or tailwind): locations.append(option)
			if locations.is_empty() or (night and id not in ["night","owl"]) or (id=="owl" and not night): continue
			if b[2]=="早晚" and hour>10 and hour<15: continue
			if id=="light" and hour>16: continue
			if id=="night" and not night and hour<16 and s.serial>0 and rng.randf()>.18: continue
			var score=rng.randf_range(0,10)
			if not touring and s.serial==0 and id==("night" if night else "sparrow"): score+=60
			if s.miss>=3 and not discovered.has(id): score+=30
			if id in present: score-=16
			if id=="night" and hour>=16: score+=6
			if id=="bluebird" and not tm.is_lake(): score+=2
			if id=="swallow" and k.clock.get_season_id()=="spring": score+=4
			var site_score=-1000.
			var candidate=[]
			for site in locations:
				if site[3]=="farm_box":
					if id not in Eco.BOX_BIRDS: continue
					var nest=s.nests.get(site[2],{})
					if not nest.is_empty() and nest.kind!=id and nest.stage<3: continue
				if site[5]=="eave" and id not in ["swallow","spotted","sparrow","robin"]: continue
				var pt=site[1]
				var taken=false
				for other in s.visits.values():
					if pos_of(other).distance_to(pt)<2.1: taken=true
				if taken: continue
				if site[3]=="farm_feeder" and id not in Eco.TABLE_BIRDS and not (tailwind and id in ["bluebird","light","red"]): continue
				var w=rng.randf_range(0,3)+site[4]-pt.distance_to(focus)*.33
				if id=="sparrow" and site[5]=="fence": w+=3.
				if id=="swallow" and site[5]=="eave": w+=6.
				if s.serial==0: w-=pt.distance_to(focus)
				if w>site_score:
					candidate=site
					site_score=w
			if candidate.is_empty(): continue
			score+=site_score*.32+candidate[4]
			if touring and id in ["gull","tern","puffin","pelican","king","swan"]: score+=9.
			if tailwind and candidate[3]=="farm_feeder" and id in ["bluebird","light","red"]: score+=7.
			if score>best:
				best=score
				pick=id
				anchor=candidate
		if pick=="": break
		var p=anchor[1]
		present.append(pick)
		s.serial+=1
		var uid=str(int(s.serial))
		s.visits[uid]={"kind":pick,"feature":anchor[5],"pos":[p.x,p.y,p.z],"place":anchor[0],"pid":anchor[2],"item":anchor[3],
			"age":0.0,"length":rng.randi_range(48,120),"flush":0.0,"near":false,"ate":false,"wet":after_rain,"action":"停栖","auto":false}
		var visit=s.visits[uid]
		spaces-=1
		if spaces>0 and (pick in ["spotted","azure","wild","swan","pelican","light"] or visit.item=="farm_box"):
			visit.extra=1
			spaces-=1
		if visit.item=="farm_feeder" or pick in Eco.FRUIT or pick in ["swallow","magpie"]:
			var nearest=INF
			for site in sites:
				if visit.item=="farm_feeder":
					if site[5] not in ["tree","fruit","fence"]: continue
				elif pick in Eco.FRUIT and (site[0]!="果" or site[5] not in ["fruit","bush"]): continue
				if pick=="swallow" and site[0] not in ["湖","海","岸"]: continue
				if pick=="magpie" and (site[0]!="院" or site[5]!="ground"): continue
				var target=site[1]
				var dist=target.distance_to(p)
				if dist<1.2 or dist>11. or dist>=nearest: continue
				nearest=dist
				visit.target=[target.x,target.y,target.z]
				visit.target_pid=site[2]
		if spaces>0 and pick=="sparrow" and visit.item=="farm_feeder" and s.feeders.get(visit.pid,0)>0 and rng.randf()<.65:
			add_waiter(s,visit)
			spaces-=1
		s.miss=s.miss+1 if discovered.has(pick) else 0

static func add_waiter(s,visit):
	s.serial+=1
	var second=visit.duplicate(true)
	second.length=18.
	s.visits[str(int(s.serial))]=second

func tick(dt,root,cat):
	var tm=k._active_outdoor_map()
	var s=k.farming.ranch.journey(k.mystery_tour.tours_taken) if touring else k.farming.ranch.data
	var today=maxi(k.clock.get_current_day_key(),k.clock.high_water_day_key)
	var raining=k.is_currently_raining()
	decor_timer-=dt
	if not touring and decor_timer<=0.:
		decor_timer=1.
		for pid in (tm.placements if raining else k.world_props._prop_nodes):
			var item=tm.placements.get(pid,{}).get("item_id","")
			if item not in ["farm_bath","farm_feeder","farm_box"]: continue
			if item=="farm_bath" and raining: Eco.rain(s,pid,today)
			var fixture=k.world_props._prop_nodes[pid]
			if is_instance_valid(fixture): Eco.fixture(fixture,s,item,pid,today,cat)
	now+=dt
	s.wait-=dt
	if s.wait<=0:
		populate(s,tm)
		s.wait=60.
		after_rain=raining
	var space=maxi(0,(3 if tm.is_lake() else 2)-s.visits.size())
	var tables={}
	for uid in s.visits.keys():
		var v=s.visits[uid]
		v.age+=dt
		var base=pos_of(v)
		var c=TM.world_to_cell(base.x,base.z)
		var water=v.place in ["海","湖","岸"]
		if (v.pid!="" and (not tm.placements.has(v.pid) or tm.get_any_placement_at(c.x,c.y).get("id")!=v.pid)) or water!=tm.is_water_cell(c.x,c.y) or (water and tm.is_water_obstacle_cell(c.x,c.y)) or (v.pid=="" and not water and (not tm.get_walkable_land(c.x,c.y) or tm.is_creature_obstacle_world(base,.35))):
			v.length=minf(v.length,v.age+1.4)
		if v.age>=v.length:
			s.visits.erase(uid)
			continue
		var initial=not nodes.has(uid)
		if initial:
			var model=S.new().bird(cat,v.kind)
			root.add_child(model)
			nodes[uid]=model
		var n=nodes[uid]
		var curious=v.kind=="pelican" and water
		if curious and encounter.update(k,tm,n,v,base,dt):
			companions(n,cat,v.age,"",0.)
			continue
		var dist=k.player_actor.current_anchor_pos.distance_to(base)
		var radius=6.2 if k.player_controller.is_running() else 3.5
		if k.player_actor.is_seated_or_seating(): radius=1.55
		if dist<radius and k.player_controller.is_moving():
			var slow_approach=curious and not v.get("tried_meal",false) and not k.player_controller.is_running()
			if not slow_approach and v.near and dist<v.get("last_distance",dist) and dist<radius*.85 and v.flush<=0.:
				var away_from_player=base-k.player_actor.current_anchor_pos
				v.escape_yaw=atan2(away_from_player.x,away_from_player.z)
				v.flush=Motion.ESCAPE_SECONDS
			v.near=true
		elif dist>radius: v.near=false
		v.last_distance=dist
		v.flush=maxf(0.,v.flush-dt)
		var t=v.age
		var fly=maxf(0.,maxf(1.-t*.5,1.-(v.length-t)*.5))
		var offset=Vector3.ZERO
		var queue=v.item=="farm_feeder" and tables.has(v.pid)
		if v.item=="farm_feeder" and (not v.ate or t-v.get("carry",0.)<.45): tables[v.pid]=true
		if v.get("feature")=="grain" and tm.placements.get(v.pid,{}).get("meta",{}).get("stage",0)<3: v.feature="ground"
		if v.get("feature")=="fruit" and tm.placements.get(v.pid,{}).get("fruit_count",0)==0: v.feature="tree"
		if v.has("target"):
			var dest=TM.world_to_cell(v.target[0],v.target[2])
			if not tm.in_bounds(dest.x,dest.y) or (v.kind=="swallow" and not tm.is_water_cell(dest.x,dest.y)) or (v.get("target_pid","")!="" and tm.get_any_placement_at(dest.x,dest.y).get("id")!=v.target_pid):
				v.erase("target")
		if queue or v.near or v.flush>0.: v.erase("peck")
		var timing={}
		var mode="张望" if queue or v.near or fly>0. or v.flush>0. else Eco.activity(s,v,today,k.clock.get_hour_float(),raining,space,timing)
		var remaining_air=minf(timing.get("remaining",0.),v.length-t-2.)
		if mode in Motion.AIR and mode!=v.get("intent","") and remaining_air<.85: mode="停栖"
		if queue:
			mode="停栖"
			var yaw=-deg_to_rad(tm.placements.get(v.pid,{}).get("rot",0))
			offset=Vector3(.54,.068,.31).rotated(Vector3.UP,yaw)
		if v.ate:
			var carrying=t-v.get("carry",0.)
			if v.has("target"):
				var away=smoothstep(0.,1.,carrying)
				var perch=Vector3(v.target[0],v.target[1],v.target[2])-base
				offset=perch*away+Vector3.UP*sin(PI*away)*.7
			else:
				# No branch to land on: carry the food straight into departure.
				offset=Vector3(-1.54*carrying,1.8*(1.-exp(-carrying)),1.15*(cos(carrying)-1.))
			mode="叼走谷粒" if carrying<3.2 or not v.has("target") else "理羽"
			v.length=minf(v.length,v.get("carry",t)+5.4)
		if fly>0. or v.flush>0.: mode="飞行"
		if mode!=v.get("intent",""):
			v.intent=mode
			v.elapsed=0.
		v.elapsed=v.get("elapsed",0.)+dt
		if not queue and v.item=="farm_feeder" and not v.ate and n.has_meta("yield_until"):
			var remaining=clampf((n.get_meta("yield_until")-t)/.55,0.,1.)
			offset=n.get_meta("rim",Vector3.ZERO)*smoothstep(0.,1.,remaining)+Vector3.UP*.24*sin(PI*remaining)
			if remaining>0.:
				mode="飞行"
				v.erase("peck")
			else: n.remove_meta("yield_until")
		if queue:
			n.set_meta("yield_until",t+.55)
			n.set_meta("rim",offset)
		# Include only the part of the action left after an interruption. This
		# also handles longer nest visits and a bird leaving partway through.
		var span=maxf(.001,v.elapsed+remaining_air)
		var phase=clampf(v.elapsed/span,0.,1.)
		var blend=smoothstep(0.,.34,v.elapsed)
		if v.kind=="magpie" and mode=="衔枝上树": v.branch=true
		if v.kind=="magpie" and mode=="挑选树枝": v.branch=false
		if not water and v.get("feature","") in ["tree","fruit","bush"] and not v.has("target"):
			var descent=0.
			if mode in ["林下拾籽","地面踱步","挑选树枝","落地啄食"]:
				descent=smoothstep(0.,1.1,v.elapsed)*(1.-smoothstep(3.23,4.25,v.elapsed))
				if descent>0. and descent<.99:
					mode="飞行"
					blend=smoothstep(0.,.28,1.-descent)
			if descent>0. and tm.get_walkable_land(c.x,c.y+1):
				var land_pt: Vector3 = tm.cell_center_world(c.x,c.y+1)
				if not tm.is_creature_obstacle_world(land_pt,.38):
					offset=(land_pt-base)*descent
		if fly>0 or v.flush>0:
			mode="飞行"
			blend=smoothstep(0.,.23,fly)
			offset=offset*(1.-fly)+Vector3((1 if t<3 else -1)*fly*11.,fly*5.,-fly*4.)
			if queue: offset+=Vector3(1.3,.55,.25)*fly
			if v.flush>0:
				var escape=Motion.escape(v.flush,v.get("escape_yaw",2.06))
				var departing=fly if t>2. else 0.
				offset=escape.lerp(offset,departing)
				blend=maxf(blend,smoothstep(0.,.32,minf(Motion.ESCAPE_SECONDS-v.flush,v.flush)))
		elif v.has("target") and v.item!="farm_feeder" and mode in ["挑选树枝","衔枝上树","掠水","跳枝","枝间接力","探身啄果","倒挂取果","探头摘果"]:
			offset=Eco.transit(v,mode,base,span)
			if mode=="衔枝上树" and v.elapsed>=1.37: mode="衔枝"
			if (mode=="挑选树枝" and v.elapsed<1.36) or (v.kind in Eco.FRUIT and (v.elapsed<1. or v.elapsed>3. and v.elapsed<4.26)):
				mode="飞行"
		elif queue or v.ate or n.has_meta("yield_until"): pass
		elif mode in Motion.AIR:
			offset=Motion.circuit(mode,phase,water,t)
			if mode in ["悬停","迎风悬停"] and absf(phase-.5)*span>.76: mode="飞行"
		elif water:
			offset.x=.37*sin(t*1.3)*blend
			if k.terrain_chunks!=null and int(t*.85)!=int((t-dt)*.85): k.terrain_chunks.push_water_ripple(Vector2(base.x,base.z),.53)
		elif mode in Motion.HOPS:
			offset.x=.29*sin(t*PI/.92)*blend
		elif mode in Motion.WADING:
			offset.x=.35*sin(t*1.58)*blend
		if v.kind=="magpie" and v.has("target") and v.get("intent","") in ["停栖","张望","理羽","探头"] and v.has("branch") and not v.branch and fly<=0. and v.flush<=0.:
			offset=Vector3(v.target[0],v.target[1],v.target[2])-base
		v.action=mode
		if mode in ["倒挂取果","倒挂"]: offset.y+=.23*blend
		if mode=="掠水" and v.has("target") and (phase<.31 or phase>.65): v.action="飞行"
		if mode in ["伸颈叼鱼","伸颈捕鱼","集体捕鱼"] and (fmod(t,3.5)<.69 or fmod(t,3.5)>2.08): v.action="守候"
		if mode.begins_with("俯冲") and (fmod(t,3.5)<.53 or fmod(t,3.5)>2.): v.action="飞行"
		if mode=="叼走谷粒" and not v.ate and fmod(t,2.18)<.47: v.action="啄食"
		var airborne=mode in Motion.AIR or (v.ate and mode=="叼走谷粒" and (not v.has("target") or t-v.get("carry",0.)<1.))
		var rest_yaw=sin(t*.7)*.66+(-.68 if int(uid)%2 else .68)
		if initial and fly>0.: rest_yaw=atan2(-11.,4. if t<3. else -4.)
		var feat_s: String = String(v.get("feature",""))
		var host_pid: String = String(v.get("pid",""))
		var final_pos: Vector3 = base + offset
		var fc_w: Vector2i = TM.world_to_cell(final_pos.x, final_pos.z)
		if airborne:
			# Keep ignoring host perch structure while launching/landing close to it so birds never snap sideways at touchdown;
			# always avoid every non-host building, dock boat, seaplane, furniture piece & voxel wall.
			var keep_host_ignore: bool = not host_pid.is_empty() and (offset.length() < 1.55 or (fly > 0. and fly < .28))
			var air_ignore: String = host_pid if keep_host_ignore else ""
			final_pos = tm.resolve_creature_world_pos(final_pos, .42, true, false, air_ignore)
		elif water:
			if tm.is_water_obstacle_world(final_pos.x, final_pos.z, .44) or not tm.in_bounds(fc_w.x, fc_w.y) or not tm.is_water_cell(fc_w.x, fc_w.y):
				final_pos = tm.resolve_creature_world_pos(final_pos, .44, false, true, "")
				var fc_w2: Vector2i = TM.world_to_cell(final_pos.x, final_pos.z)
				if tm.is_water_obstacle_world(final_pos.x, final_pos.z, .40) or not tm.in_bounds(fc_w2.x, fc_w2.y) or not tm.is_water_cell(fc_w2.x, fc_w2.y):
					final_pos = base
		elif feat_s in ["ground", "grain", "bush"]:
			final_pos = tm.resolve_creature_world_pos(final_pos, .38, false, false, host_pid)
		Motion.place(n,final_pos,airborne,rest_yaw,dt,initial)
		S.pose(n,t,mode,0.,blend)
		if mode=="叼走谷粒" and v.ate:
			n.get_node("Catch").visible=true
			if airborne:
				S.pose(n,t,"飞行",0.,blend)
				n.get_node("Catch").visible=true
		var grouping=mode in PAIRS and space>0
		v.extra=int(grouping or v.kind in ["spotted","azure","wild","swan","pelican","light"] or v.item=="farm_box")
		space-=int(grouping)
		companions(n,cat,t,mode if grouping else "",blend,v.item=="farm_box",dt,tm,water,host_pid)
		if not k.is_desktop_pet_active() and mode=="洗浴" and int(t*4)!=int((t-dt)*4): k.world_props.spawn_action_puff(n.position,"water")
	for uid in nodes.keys():
		if not s.visits.has(uid):
			nodes[uid].queue_free()
			nodes.erase(uid)
	chirp_timer-=dt
	if chirp_timer<=0 and not nodes.is_empty():
		chirp_timer=randf_range(9.,19.)
		var uid=nodes.keys().pick_random()
		var pos=nodes[uid].global_position
		if pos.distance_to(k.camera_rig.locked_target_pos)<22. and not k.is_desktop_pet_active():
			preload("pasture_audio.gd").play(nodes[uid],s.visits[uid].kind)
			if k.farming.ranch.data.hints:
				subtitle="‹  鸟鸣" if pos.x<k.camera_rig.locked_target_pos.x else "鸟鸣  ›"
				alert_time=now+2.
			if k.hero_life.local(k) and not k.hero_life.busy(k) and k.hero_life.activity=="" and not k.player_controller.is_moving():
				k.player_actor.look_at_curiosity(pos,1.6)

# Local formation in the lead bird's coordinates. Reuse the same companions
# when an action repeats, and clear their visibility on takeoff or interruption.
const PAIRS=["幼鸭列队","交颈","集体捕鱼","并排晒背","结伴飞越","喂雏","离巢","枝头对鸣"]
static func companions(n,cat,t,mode,blend,nest=false,dt=0.,tm=null,water=false,ignore_pid=""):
	var total=(3 if mode=="幼鸭列队" else 1) if mode in PAIRS else 0
	if total==0 and not n.has_node("Friend0"): return
	var in_air: bool = mode in Motion.AIR
	for i in 3:
		var friend=n.get_node_or_null("Friend"+str(i))
		if i>=total:
			if friend: friend.hide()
			continue
		if not friend:
			friend=S.new().bird(cat,n.get_meta("species"),total>1)
			friend.name="Friend"+str(i)
			n.add_child(friend)
		var tracking=dt>0. and in_air
		var previous=friend.global_position if tracking and friend.visible else Vector3.INF
		friend.visible=blend>.01
		var size=.43 if total>1 or nest else 1.
		friend.scale=Vector3.ONE*maxf(.001,size*smoothstep(0.,.43,blend))
		friend.position=Vector3(.57,0,-.38)
		friend.rotation.y=-.09
		match mode:
			"喂雏":
				friend.position=Vector3(.08,-.05,.53)
				friend.rotation.y=PI
			"离巢":
				var fledging=smoothstep(0.,4.,fmod(t,6.))
				friend.position=Vector3(.25+.51*fledging,.09+.54*sin(PI*fledging),.58+1.26*fledging)
			"枝头对鸣":
				friend.position=Vector3(.58,.14,.74)
				friend.rotation.y=PI
			"幼鸭列队":
				friend.position=Vector3(.11*sin(2.*t-i),0,-.87-.61*i)
				friend.rotation.y=.14*sin(t*1.6+i)
			"交颈":
				friend.position=Vector3(-.30,0,1.04+.085*cos(t*1.3))
				friend.rotation.y=PI+.1*sin(t)
			"结伴飞越":
				friend.position=Vector3(1.57,.33,-.63)
			"集体捕鱼":
				friend.position=Vector3(.82,0,-.63)
		if tm!=null and friend.visible and n.is_inside_tree():
			var gp: Vector3 = n.to_global(friend.position)
			if in_air:
				var safe_gp: Vector3 = tm.resolve_creature_world_pos(gp, .36, true, false, ignore_pid)
				if not safe_gp.is_equal_approx(gp):
					friend.position = n.to_local(safe_gp)
			elif water:
				var fc_c: Vector2i = TM.world_to_cell(gp.x, gp.z)
				if tm.is_water_obstacle_world(gp.x, gp.z, .36) or not tm.in_bounds(fc_c.x, fc_c.y) or not tm.is_water_cell(fc_c.x, fc_c.y):
					if mode == "幼鸭列队":
						# Keep ducklings trailing behind mother duck (never flip ahead!); compact trail or hide if blocked
						var compact: Vector3 = Vector3(friend.position.x * .5, friend.position.y, friend.position.z * .62)
						var cgp: Vector3 = n.to_global(compact)
						var c_c: Vector2i = TM.world_to_cell(cgp.x, cgp.z)
						if tm.in_bounds(c_c.x, c_c.y) and tm.is_water_cell(c_c.x, c_c.y) and not tm.is_water_obstacle_world(cgp.x, cgp.z, .34):
							friend.position = compact
						else:
							friend.visible = false
					else:
						friend.visible = false
			else:
				var fc_l: Vector2i = TM.world_to_cell(gp.x, gp.z)
				if not tm.in_bounds(fc_l.x, fc_l.y) or tm.is_water_cell(fc_l.x, fc_l.y) or tm.is_creature_obstacle_world(gp, .34, ignore_pid):
					friend.visible = false
		if previous.is_finite():
			var delta=friend.global_position-previous
			if delta.x*delta.x+delta.z*delta.z>1e-10:
				var forward=n.global_basis.inverse()*Vector3(delta.x,0.,delta.z)
				friend.rotation.y=atan2(forward.x,forward.z)
		S.pose(friend,t+.23+i*.42,"竖冠鸣叫" if mode=="喂雏" else mode,0.,blend)
