extends RefCounted

const A=preload("almanac.gd")
const R=preload("ranch.gd")
const Care=preload("care.gd")
const S=preload("sculpt.gd")
const BirdPhoto=preload("bird_photo.gd")
const SHUTTER_TIME=.8
const TM=preload("res://scripts/isle/world/isle_tile_map.gd")
const DUR={"pet":1.2,"brush":2.2,"collect":.9,"clean":1.8,"feed":1.5,"fill":1.5,"recall":.8,"release":.8,"mow":1.35,"bird_food":1.4,"feather":.9,"birth":1.9}
const MODES={"pet":"抚摸","brush":"刷毛","collect":"捡蛋","clean":"清扫","feed":"添料","fill":"添料","recall":"召回","release":"放牧","mow":"割草","bird_food":"撒谷","feather":"拾羽","birth":"迎接"}
var k
var r
var sight=preload("bird_sight.gd").new()
var guests=preload("visiting_herd.gd").new()
var location=""
var herd=preload("herd.gd").new()
var flock=preload("flock.gd").new()
var root
var job={}
var orders=[]
var prop
const Sound=preload("pasture_audio.gd")
var cooldown=8.
var social_at=31.
var autosave=15.
var pending={}
var _task_seq: int = 0
var time=0.
var previous_slot=""
var failed_auto={}
var route_age=0.

func setup(kernel):
	k=kernel
	r=k.farming.ranch
	herd.k=k
	flock.k=k

func day():
	return maxi(k.clock.get_current_day_key(),k.clock.high_water_day_key)

func outside():
	return k!=null and k.onboarding.phase=="active" and not k.is_interior_active() and not k.is_away_from_main_island() and not k._startup_select_mode

func tour():
	return k.mystery_tour!=null and k.mystery_tour.is_active and k.mystery_tour.tour_map!=null and not k.is_interior_active()

func observing():
	return outside() or tour()

func visits():
	return r.journey(k.mystery_tour.tours_taken).visits if tour() else r.data.visits

func panel():
	return k.ui_root.critterpedia_modal.get_journal()

func show(page,pid="",aid="",value=null):
	if k.is_visiting_home(): return
	k.ui_root.critterpedia_modal.show_journal(self,page,pid,aid,value)

func command(op,pid="",aid="",value=null,auto=false):
	var res=k.session.commit_op("clover" if auto else "player","pasture_"+op,func():
		return Care.apply(k,op,pid,aid,value,auto)
	,"",{},true)
	if not auto:
		if not res.ok: k.ui_root.show_toast(res.get("reason","操作失败"))
		else: k.ui_root.refresh_all_views()
	if res.ok and op in ["recall","release","range","feed","fill"]:
		for a in herd.units.values():
			if a.home==pid:
				for key in herd.lanes.keys():
					if key!=pid and herd.lanes[key]==herd.units.find_key(a): herd.lanes.erase(key)
				a.wait=randf_range(.1,.8)
				a.route=[]
	return res

func eligible(auto=false):
	var a=k.player_actor
	if a==null or not observing() or k._is_player_resting() or k.fishing.cast_state!="idle" or a.is_tool_action_active(): return false
	if auto:
		if not k.hero_life.local(k) or k.hero_life.busy(k) or k.hero_life.player_hold>0 or k.hero_life.walking or k.hero_life.activity!="": return false
		var life=k.villagers.life
		if life.fullness<=life.HUNGRY or life.energy<=life.TIRED: return false
	return not k.player_controller.is_moving()

func stop():
	guests.route={}
	if not job.is_empty() and is_instance_valid(k.player_actor): k.player_actor.pasture_pose={}
	if is_instance_valid(prop):
		prop.queue_free()
		if is_instance_valid(k.player_actor): k._sync_player_handheld_prop()
	prop=null
	job={}
	herd.job={}
	herd.caught.clear()
	pending.clear()
	orders.clear()

func task(op,pid,aid="",auto=false):
	if not outside() or k._is_player_resting() or k.is_home_multiplayer():
		if not auto: k.ui_root.show_toast("请在自己家园的户外操作")
		return false
	var p=k.tile_map.placements.get(pid,{})
	if p.is_empty(): return false
	if not auto:
		k.hero_life.interrupt(k,true)
		k._stand_up_if_seated(false)
	var stand=R.door(p) if p.item_id in A.SHEDS else k._find_adjacent_walkable_cell(Vector2i(p.cx,p.cz),k.player_actor.current_anchor_pos)
	var face=k.tile_map.cell_center_world(p.cx,p.cz)
	if p.item_id in A.SHEDS:
		face=k.tile_map.cell_center_world(stand.x,stand.y)-Vector3.BACK.rotated(Vector3.UP,deg_to_rad(p.rot))*1.16
	var at_nest=op=="collect" and p.item_id=="farm_coop"
	if herd.units.has(aid) and op in ["pet","brush","collect"] and not at_nest:
		var u=herd.units[aid]
		if not k.tile_map.is_water_cell(u.cell.x,u.cell.y):
			stand=u.cell
			if u.room==0 and r.data.stock[aid].kind in ["sheep","cow"]:
				var edge=Vector3.RIGHT.rotated(Vector3.UP,u.n.rotation.y)
				var pair=[edge,-edge]
				pair.sort_custom(func(l,rhs): return (u.n.position+l).distance_squared_to(k.player_actor.current_anchor_pos)<(u.n.position+rhs).distance_squared_to(k.player_actor.current_anchor_pos))
				for direction in pair:
					var pos=u.n.position+direction*1.48
					var cell=TM.world_to_cell(pos.x,pos.z)
					if k.tile_map.get_walkable_land(cell.x,cell.y) and k.tile_map.walk_height(cell.x,cell.y)==k.tile_map.walk_height(u.cell.x,u.cell.y) and k.tile_nav.are_cells_connected(k.get_player_cell(),cell):
						stand=cell
						break
			face=u.n.position if u.room==0 else face
			herd.caught[aid]=true
		else:
			if not auto: k.ui_root.show_toast("先摇铃叫它上岸")
			return false
	if not k.tile_map.get_walkable_land(stand.x,stand.y):
		stop()
		if not auto: k.ui_root.show_toast("门前需要留出通道")
		return false
	var dst=k.tile_map.cell_center_world(stand.x,stand.y)
	if herd.caught.has(aid):
		var side=k.player_actor.current_anchor_pos-face
		side.y=0
		var near=face+side.normalized()*.88
		if TM.world_to_cell(near.x,near.z)==stand: dst=near
	_task_seq += 1
	var action={"kind":"pasture_work","op":op,"pid":pid,"aid":aid,"auto":auto,"face_pos":face,"stand_pos":dst,"site":[p.cx,p.cz,p.rot],"task_token":_task_seq}
	pending=action
	route_age=0.
	if k.player_actor.current_anchor_pos.distance_to(dst)<1.05:
		arrive(action)
	elif not k.player_controller.walk_and_interact(dst,face,action,Vector3.ZERO,.69,not auto):
		stop()
		if not auto: k.ui_root.show_toast("走不过去")
		return false
	return true

func arrive(act):
	if act.get("op")=="visitor_pet":
		if k.is_visiting_home(): guests.arrive(act)
		return
	if pending.is_empty() or int(pending.get("task_token",-1))!=int(act.get("task_token",-2)) or not outside(): return
	pending={}
	var op=act.op
	var a=r.data.stock.get(act.aid,{})
	var duration=DUR[op]
	var mode=MODES[op]
	var tool={"brush":"brush","clean":"broom","recall":"bell","release":"bell","fill":"bowl","feed":"bowl","mow":"shear","bird_food":"bowl","collect":"farm_egg"}.get(op,"")
	if op=="collect" and not a.is_empty():
		match a.kind:
			"cow":
				mode="挤奶"
				tool="bucket"
				duration=3.2
			"sheep":
				mode="剪毛"
				tool="shear"
				duration=3.5
			"duck": tool="farm_duck_egg"
	job=act.duplicate()
	job.merge({"duration":duration,"time":0.,"mode":mode,"fraction":0.,"stage":-1})
	herd.job=job
	k.player_actor.face_towards_world_pos(act.face_pos)
	equip(tool)
	if op in ["recall","release"]:
		var ducks=false
		for resident in r.residents(r.data.houses[act.pid]):
			if resident.kind=="duck": ducks=true
		Sound.play(k.player_actor,"whistle" if ducks and op=="recall" else "bell")

func equip(tool):
	if tool=="" or not is_instance_valid(root): return
	k.player_actor.equip_handheld_prop(k.world_props.catalog,"")
	prop=S.new().prop(k.world_props.catalog,tool)
	root.add_child(prop)
	prop.hide()

# The resident's normal rig blends these angles with the current direction and seat.
func gesture(u):
	var wave=sin(u*PI)
	var reach=smoothstep(.05,.38,u)*(1.-smoothstep(.78,1.,u))
	var phase=sin(u*TAU*3.)
	var pitch=32.*wave
	var elbow=-23.*wave
	var hand=-41.*wave
	var off=hand
	var head=wave*12.
	var crouch=-1.05*wave
	match job.mode:
		"拍照":
			reach=job.lift
			var recoil=exp(-pow((u-.585)*39.,2))
			var side=1. if k.player_actor.prop_hand_side>=0 else -1.
			if job.shoulder!=0:
				var outside=Vector3(-18.*reach,0,job.shoulder*lerpf(12.,108.,reach))
				var inside=Vector3(-27.*reach,0,-job.shoulder*13.)
				var primary=job.shoulder==-side
				return {"aim_camera":true,"use_off_arm":true,"head_pitch_deg":job.pitch*reach,
					"torso_rot_deg":Vector3(2.*reach-3.*recoil,0,0),
					"hold_arm_deg":outside if primary else inside,"off_arm_deg":inside if primary else outside,
					"hold_elbow_deg":Vector3(-18.*reach,0,0),"off_elbow_deg":Vector3(-18.*reach,0,0)}
			var arm=Vector3(-92.*reach,16.*reach*side,-6.*side)
			var bend=Vector3(-51.*reach,0,0)
			return {"aim_camera":true,"use_off_arm":true,"torso_rot_deg":Vector3(3.*reach-3.*recoil,0,0),
				"head_pitch_deg":job.pitch*reach,"hold_lift":1.5*reach,"off_lift":1.5*reach,
				"hold_arm_deg":arm,"off_arm_deg":Vector3(arm.x,-arm.y,-arm.z),
				"hold_elbow_deg":bend,"off_elbow_deg":bend}
		"挤奶":
			crouch=-3.7*reach
			pitch=24.*reach
			hand=(-39.+17.*phase)*reach
			off=(-39.-17.*phase)*reach
		"剪毛","刷毛","抚摸","清扫":
			pitch=24.*reach
			hand=(-53.+19.*phase)*reach
			off=-22.*reach
			elbow=(-18.+13.*phase)*reach
		"召回","放牧":
			hand=-72.*reach
			off=-12.*reach
			elbow=(-50.+28.*phase)*reach
			pitch=3.*wave
	return {"seated_ok":true,"use_off_arm":true,"torso_rot_deg":Vector3(pitch,phase*reach*5.,0.),
		"head_pitch_deg":head,"pelvis_y_v":crouch,"hold_arm_deg":Vector3(hand,reach*14.,-8.),
		"off_arm_deg":Vector3(off,-reach*14.,8.),"hold_elbow_deg":Vector3(elbow,0,0),"off_elbow_deg":Vector3(elbow,0,0)}

func bird_model(uid,member):
	var leader=flock.nodes.get(uid)
	if not is_instance_valid(leader): return null
	return leader if member==0 else leader.get_node_or_null("Friend"+str(member-1))

func bird_focus(model):
	var body=model.get_node("Body")
	return body.to_global(body.get_aabb().get_center()).lerp(model.get_node("Head").global_position,.29)

func photo_shoulder(target):
	# Choose the outside hand once per shot, so a crossing bird cannot swap hands.
	var heading=target-k.player_actor.current_anchor_pos
	heading.y=0.
	var right=k.game.pixel_cam.global_basis.x
	if heading.normalized().dot(Vector3(right.z,0,-right.x))<.32: return 0
	return -1 if heading.dot(right)>=0. else 1

func aim_camera(a,u):
	var model=bird_model(job.uid,job.member)
	if is_instance_valid(model) and model.is_visible_in_tree():
		job.face_pos=bird_focus(model)
	var target=job.face_pos
	var to_bird=target-a.current_anchor_pos
	var distance=Vector2(to_bird.x,to_bird.z).length()
	job.pitch=clampf(rad_to_deg(atan2(1.42-to_bird.y,distance))*.34,-13.,11.)
	job.lift=smoothstep(.09,.49,u)*(1.-smoothstep(.65,.96,u))
	a.pasture_pose=gesture(u)
	# The player is motor-driven. A standing NPC's facing is ignored here.
	k.player_controller.face_world_point(target)
	if job.time>=SHUTTER_TIME and not job.snapped:
		a._sync_voxel_rig(0.,true)
	if not is_instance_valid(prop): return
	var rig=a.voxel_rig
	var facing=k.player_controller.motor.facing_xz
	var forward=Vector3(facing.x,0,facing.y)
	var lift=job.lift
	var low=a.current_anchor_pos+Vector3.UP*.68+forward*.40
	var high=a.current_anchor_pos+Vector3.UP*1.42+forward*.76
	if rig!=null:
		# Follow the turning head. Keep the camera back in front of the glasses
		# even for short arms and a lens tilted down at a nearby bird.
		forward=rig.global_basis.z.normalized()
		if job.shoulder!=0:
			var hand=rig.get_hand_grip_transform(-job.shoulder).origin
			low=a.to_global(hand)+forward*.11+Vector3.UP*.10
			high=low+rig.global_basis.x.normalized()*job.shoulder*.12
		else:
			var palms=(rig.get_hand_grip_transform(1).origin+rig.get_hand_grip_transform(-1).origin)*.5
			low=a.to_global(palms)+forward*.14+Vector3.UP*.065
			high=rig.glasses_socket.global_position+forward*.22-Vector3.UP*.10
			lift=smoothstep(.68,1.,lift)
	prop.show()
	prop.global_position=low.lerp(high,lift)
	var aim=target-prop.global_position
	var tilt=clampf(atan2(-aim.y,Vector2(aim.x,aim.z).length()),-.82,.82)
	var yaw=atan2(forward.x,forward.z)
	yaw=lerp_angle(yaw,atan2(aim.x,aim.z),lift)
	prop.global_rotation=Vector3(lerpf(.18,tilt,lift),yaw,0.)

func progress_photo(a,u):
	aim_camera(a,u)
	if job.time>=SHUTTER_TIME and not job.snapped:
		job.snapped=true
		if not job.framed:
			for m in marks():
				if m.uid==job.uid and m.member==job.member:
					k.ui_root.camera_mode.trigger_auto_group_photo({"silent_auto":true,"use_group_cam":false,"trigger_source":"bird_auto" if job.auto else "bird_click","bird_uid":job.uid,"bird_member":job.member})
					break
	if u>=1.: stop()

func progress(dt):
	if job.is_empty(): return
	var a=k.player_actor
	var camera=job.op=="camera"
	if not observing() or (tour() and not camera) or k.player_controller.is_moving() or k._is_player_resting() or (job.auto and not k.hero_life.local(k)):
		stop()
		return
	job.time+=dt
	var u=minf(1.,job.time/job.duration)
	job.fraction=u
	if camera:
		progress_photo(a,u)
		return
	a.pasture_pose=gesture(u)
	var target=job.face_pos
	var d=target-a.current_anchor_pos
	d.y=0
	d=d.normalized() if d.length()>.01 else Vector3.BACK
	var stage=int(u*(3 if job.mode=="剪毛" else (2 if job.mode in ["刷毛","挤奶","清扫"] else 1)))
	if job.stage!=stage and u<1:
		job.stage=stage
		if job.mode in ["刷毛","清扫","剪毛"]: k.world_props.spawn_action_puff(target,"dust")
	if is_instance_valid(prop):
		prop.show()
		var lift=clampf(minf(u*2.3,(1-u)*4.),0.,1.)
		var height=.78-.37*sin(u*PI)
		prop.position=a.current_anchor_pos+d*(.28+.36*lift)+Vector3.UP*height
		prop.rotation=Vector3(sin(u*TAU)*.52,atan2(d.x,d.z),0.)
		if job.op in ["feed","fill","bird_food"]: prop.rotation.x+=sin(u*PI)*1.2
		if job.mode=="剪毛":
			prop.rotation.z=sin(u*TAU*9.)*.43
		if a.voxel_rig!=null:
			var right=a.voxel_rig.get_hand_grip_transform(1).origin
			var left=a.voxel_rig.get_hand_grip_transform(-1).origin
			var grip=right.lerp(left,.5) if job.mode in ["添料","撒谷","挤奶","捡蛋"] else right
			prop.position=a.to_global(grip)+d*.08
			if job.mode in ["剪毛","刷毛"]:
				var side=Vector3(-d.z,0,d.x)
				prop.position+=side*lerpf(-.44,.44,u)+Vector3.UP*.14*sin(u*PI)
		if job.mode=="挤奶": prop.position.y=lerpf(prop.position.y,a.current_anchor_pos.y+.24,smoothstep(.05,.25,u)*(1.-smoothstep(.8,1.,u)))
	if u<1: return
	var old=job
	var upcoming=orders.duplicate()
	stop()
	var p=k.tile_map.placements.get(old.pid,{})
	if p.is_empty() or [p.cx,p.cz,p.rot]!=old.site or old.stand_pos.distance_to(a.current_anchor_pos)>2.1: return
	var res=command(old.op,old.pid,old.aid,null,old.auto and old.op!="pet")
	if res.ok:
		k._play_world_foley("furniture_pop")
		if old.auto: cooldown=1.2
		if old.op in ["feed","fill","bird_food"]:
			var source=k.world_props._prop_nodes.get(old.pid)
			if is_instance_valid(source):
				var spill=S.new().prop(k.world_props.catalog,"loose_grain")
				root.add_child(spill)
				var pos=source.to_global(herd.fixture(r.data.houses[old.pid],-1)) if r.data.houses.has(old.pid) else source.global_position+Vector3.UP*1.61
				spill.position=pos+Vector3.UP*.6
				var pour=spill.create_tween()
				pour.tween_property(spill,"position",pos,.24).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
				pour.tween_interval(.46)
				pour.tween_callback(spill.queue_free)
		if old.mode in ["挤奶","剪毛","刷毛","抚摸"]: herd.react(old.aid,{"挤奶":"看桶","剪毛":"抖毛","刷毛":"张望","抚摸":"歪头端详"}[old.mode])
		if res.has("animal"): show("animal",old.pid,res.animal)
		elif not old.auto and k.ui_root!=null: k.ui_root.show_toast(old.mode+"完成")
		if not upcoming.is_empty():
			var next=upcoming.pop_front()
			orders=upcoming
			task("collect",old.pid,next,old.auto)

func info():
	var result=[]
	for h in r.data.houses.values():
		var site=k.tile_map.placements.get(h.id,{})
		if site.is_empty(): continue
		var c=R.door(site)
		var residents=[]
		for a in r.residents(h):
			var u=herd.units.get(a.id,{})
			var here=u.get("cell",c)
			residents.append({"pid":a.id,"name":a.name,"species":a.kind,"cx":here.x,"cz":here.y,
				"collect":h.mode==2 and (a.gift or a.ready) and (a.protect==0 or a.protect==2 and a.collected>0)})
		result.append({"pid":h.id,"cx":c.x,"cz":c.y,"mode":A.MODES[h.mode],"feed_needed":r.demand(h,day()),"reserve":h.reserve,"dirty":h.dirty,"animals":residents})
	return result

func agent_tend(id,op):
	if op not in ["feed","clean","collect","recall","release","pet","brush"]: return R.fail("invalid_task")
	if k.is_home_multiplayer() or not outside() or not job.is_empty() or not pending.is_empty(): return R.fail("busy")
	var individual=op in ["collect","pet","brush"]
	var animal=r.data.stock.get(id,{})
	var home=animal.get("home","") if individual else id
	var site=k.tile_map.placements.get(home,{})
	if site.is_empty() or not r.data.houses.has(home): return R.fail("not_found")
	var target=R.door(site)
	if individual:
		if not herd.units.has(id): return R.fail("not_found")
		target=herd.units[id].cell
	if k.get_player_cell().distance_to(target)>1.1: return R.fail("too_far")
	var result=Care.apply(k,op,home,id if individual else "",null,op not in ["pet","brush"])
	if result.ok:
		result.pasture=true
		result.target=[target.x,target.y]
	return result

func auto_task(h,op,aid=""):
	var sig=str([h.id,op,aid,day(),h.reserve,h.dirty,k.home.get_storage_used_count(),k.home.get_fridge_used_count(),k.tile_map.nav_revision])
	if failed_auto.get(sig,0.)>time: return false
	failed_auto[sig]=time+240.
	return task(op,h.id,aid,true)

func assist():
	var hour=k.clock.get_hour_float()
	if hour<6 or hour>=19 or not eligible(true) or k.is_home_multiplayer() or not k.hero_life.plan.is_empty(): return false
	var work=[]
	var origin=k.player_actor.current_anchor_pos
	for h in r.data.houses.values():
		if h.mode==0 or not herd.yard.has(h.id) or r.residents(h).is_empty(): continue
		var y=herd.yard[h.id]
		var distance=origin.distance_to(herd.point(y.door))
		if r.demand(h,day())>h.feed and h.reserve>0: work.append([distance,h,"feed",""])
		if hour>=18.35 and h.recall!=day(): work.append([distance+20.,h,"recall",""])
		elif hour<9. and h.recall>=0 and h.recall<day(): work.append([distance+36.,h,"release",""])
		if h.dirty>=3: work.append([distance+70.,h,"clean",""])
		if h.mode==2 and hour<18.6:
			for a in r.residents(h):
				if (a.gift or a.ready) and a.protect!=1 and (a.protect==0 or a.collected>0):
					var d=distance
					if h.type=="farm_barn" and herd.units.has(a.id): d=origin.distance_to(herd.units[a.id].n.position)
					work.append([d+150.,h,"collect",a.id])
	work.sort_custom(func(x,y):return x[0]<y[0])
	for step in work:
		if auto_task(step[1],step[2],step[3]): return true
	if time>=social_at and not k.is_currently_raining() and not k.is_desktop_pet_active():
		social_at=time+randf_range(85.,165.)
		for animal_id in herd.units:
			var u=herd.units[animal_id]
			if u.room!=0 or u.n.position.distance_to(origin)>7. or k.tile_map.is_water_cell(u.cell.x,u.cell.y): continue
			k.player_actor.look_at_curiosity(u.n.position,2.1)
			if randf()<.38: return task("pet",u.home,animal_id,true)
			break
	if r.data.auto_photo:
		for m in marks():
			var v=r.data.visits[m.uid]
			if not v.auto:
				snap(m,true)
				if job.get("op")=="camera": v.auto=true
				break
	return false

func tick(dt):
	if k.game==null or k.world_props==null or k.player_actor==null or k.camera_rig==null: return
	var next_location="tour"+str(k.mystery_tour.tours_taken) if tour() else "home"
	if k.is_visiting_home() and not k.is_interior_active():
		guests.tick(k,dt)
	elif is_instance_valid(guests.root): guests.clear()
	if not observing() or location!=next_location or k.session.read_only or k.session.commit_unknown_locked or k.session.is_ephemeral_scene or previous_slot!=k.session.slot_name:
		previous_slot=k.session.slot_name
		location=next_location
		flock.touring=tour()
		if is_instance_valid(root):
			stop()
			herd.clear()
			flock.clear()
			root.queue_free()
			root=null
		if k._host_fauna!=null: k._host_fauna.set_meta("birdwatch",false)
		return
	if not is_instance_valid(root):
		root=Node3D.new()
		root.name="Wildlife"
		k.player_actor.get_parent().add_child(root)
		if k._host_fauna!=null: k._host_fauna.set_meta("birdwatch",true)
	if k.get_tree().paused or dt<=0.: return
	time+=dt
	autosave-=dt
	if autosave<=0:
		autosave=20
		k.session.mark_dirty()
	route_age+=dt
	if pending.size() and (k.player_controller._pending_action.get("kind")!="pasture_work" or route_age>60. or (pending.auto and not k.hero_life.local(k))):
		if k.player_controller._pending_action.get("kind")=="pasture_work": k.player_controller.cancel_click_walk()
		stop()
	if failed_auto.size()>128: failed_auto.clear()
	if not tour(): herd.tick(dt,root,k.world_props.catalog)
	flock.tick(dt,root,k.world_props.catalog)
	progress(dt)
	if not job.is_empty() or not pending.is_empty():
		k.hero_life.player_hold=maxf(k.hero_life.player_hold,.45)
	else:
		cooldown-=dt
		if cooldown<=0:
			cooldown=14
			if not tour(): assist()
	if flock.alert_time>flock.now and not k.ui_root.is_input_blocked():
		k.ui_root.show_toast(flock.subtitle,1.5)
		flock.alert_time=0.

func project(pt,own_prop=""):
	if not observing() or k.game==null: return Vector2.INF
	var cam=k.game.pixel_cam
	if cam==null or cam.is_position_behind(pt): return Vector2.INF
	var pos=cam.unproject_position(pt)-Vector2.ONE
	var sz=Vector2(k.game.sub_viewport.size)-Vector2(2,2)
	if not Rect2(Vector2.ONE,sz-Vector2(2,2)).has_point(pos): return Vector2.INF
	if sight.blocked(k,pt,cam.global_basis.z,own_prop): return Vector2.INF
	return pos/sz

func slot_key():
	return str(k.session.slot_name)+"_"+str(k.session.world_seed)

func marks(framing=false):
	var result=[]
	if not observing() or not is_instance_valid(root) or k.game==null: return result
	var cam=k.game.pixel_cam
	if cam==null: return result
	var sample=k.get_live_weather_sample()
	for uid in flock.nodes:
		var n=flock.nodes[uid]
		var v=visits().get(uid,{})
		if v.is_empty() or not n.is_visible_in_tree(): continue
		var group={0:n}
		for i in 3:
			var companion=n.get_node_or_null("Friend"+str(i))
			if companion and companion.visible: group[i+1]=companion
		for idx in group:
			n=group[idx]
			var focus=bird_focus(n)
			var pos=project(focus)
			if not pos.is_finite():
				var torso=n.get_node("Body")
				var visible_head=project(n.get_node("Head").global_position)
				var visible_body=project(torso.to_global(torso.get_aabb().get_center()))
				if not visible_head.is_finite() and not visible_body.is_finite(): continue
				pos=visible_head if visible_head.is_finite() else visible_body
			var px=cam.unproject_position(focus).distance_to(cam.unproject_position(focus+cam.global_basis.x*.59*n.global_basis.x.length()))
			if not pos.is_finite() or px<2.6: continue
			result.append({"uid":uid,"member":idx,"aspect":float(k.game.sub_viewport.size.x-2)/maxf(1.,k.game.sub_viewport.size.y-2),"kind":v.kind,"action":v.action,"x":pos.x,"y":pos.y,"radius":px/k.game.sub_viewport.size.x*.72,
				"day":day(),"date":k.clock.get_date_key_string(),"time":k.clock.get_time_hm_string(),"place":(str(k.mystery_tour.tour_info.get("name","远行"))+" · " if tour() else "")+A.PLACES[v.place],"weather":sample.get("weather_id","clear")})
			if framing:
				result.back().frame=BirdPhoto.measure(n,cam,pos,Vector2(k.game.sub_viewport.size)-Vector2(2,2))
	return result

func record(mark,path=""):
	if not A.BIRDS.has(mark.get("kind")) or k.is_visiting_home(): return
	if path!="": path=ProjectSettings.globalize_path(path).simplify_path()
	var res=k.session.commit_op("player","bird_discover",func(): return r.discover(mark,day(),path),"",{},true)
	if not res.ok: return
	var b=A.BIRDS[mark.kind]
	if res.fresh or path!="":
		k.ui_root.show_toast(("初见 · " if res.fresh else "收录 · ")+b[0]+(" · "+b[3] if res.fresh and path!="" else ""),1.6)

func aim_framed_photo(opts):
	var m=BirdPhoto.subject(marks(),opts)
	if m.is_empty(): return
	if job.get("op")=="camera" and job.snapped: stop()
	snap(m,false,true)

func snap(m,auto=false,framed=false):
	if not job.is_empty() or not pending.is_empty() or not eligible(auto) or not is_instance_valid(root) or k.is_desktop_pet_active(): return
	var hero=k.player_actor
	if not auto and not tour() and (not k.hero_life.local(k) or k.hero_life.activity!="" or not k.hero_life.plan.is_empty()): return
	if not hero.is_visible_in_tree() or not project(hero.current_anchor_pos+Vector3.UP).is_finite(): return
	var model=bird_model(m.uid,m.member)
	if not is_instance_valid(model): return
	var target=bird_focus(model)
	job={"op":"camera","mode":"拍照","duration":1.4,"time":SHUTTER_TIME if framed else 0.,
		"face_pos":target,"uid":m.uid,"member":m.member,"auto":auto,"snapped":false,
		"framed":framed,"shoulder":photo_shoulder(target),"pitch":0.,"lift":0.}
	equip("camera")
	# In the viewfinder the shutter is immediate, including on fast flybys.
	if framed: progress(0.)

func select(m,framing=false):
	record(m)
	if k.ui_root.ui_sub_viewport!=null:
		var marker=preload("viewfinder.gd").new()
		marker.mouse_filter=Control.MOUSE_FILTER_IGNORE
		marker.position=(k.ui_root.ui_viewport_size*Vector2(m.x,m.y)).round()
		k.ui_root.ui_sub_viewport.add_child(marker)
	if framing:
		k.ui_root.camera_mode.trigger_auto_group_photo({"use_group_cam":false,"trigger_source":"bird_click","bird_uid":m.uid,"bird_member":m.member})
	else: snap(m)

func click(screen,framing=false):
	if k.is_visiting_home(): return not framing and guests.click(screen)
	if not observing() or k.game==null or not is_instance_valid(root): return false
	var pixel=k.player_controller._screen_to_subvp_exact(screen)-Vector2.ONE
	var sz=Vector2(k.game.sub_viewport.size)-Vector2(2,2)
	var choices=[]
	var exact=[]
	for m in marks():
		var center=Vector2(m.x,m.y)*sz
		var model=bird_model(m.uid,m.member)
		if sight.exact(model,k.game.pixel_cam,pixel+Vector2.ONE):
			exact.append(m)
		elif center.distance_to(pixel)<=maxf(4.,m.radius*sz.x):
			choices.append(m)
	if not exact.is_empty(): choices=exact
	var unique={}
	for option in choices:
		if not unique.has(option.kind): unique[option.kind]=option
	choices=unique.values()
	if choices.size()>1:
		var picture=k.game.sub_viewport.get_texture().get_image()
		var crops=[]
		for mark in choices:
			var xy=Vector2i(Vector2(mark.x,mark.y)*sz)+Vector2i.ONE
			var box=Rect2i(xy-Vector2i(16,16),Vector2i(32,32)).intersection(Rect2i(Vector2i.ZERO,picture.get_size()))
			crops.append({"mark":mark,"crop":ImageTexture.create_from_image(picture.get_region(box))})
		show("choose","","",crops)
		return true
	if choices.size()==1:
		select(choices[0],framing)
		return true
	if framing or tour(): return false
	for id in herd.units:
		var u=herd.units[id]
		var a=r.data.stock.get(id,{})
		if a.is_empty() or not u.n.visible: continue
		var h=(.58 if a.kind in ["duck","hen"] else .86)*u.n.scale.x
		var pos=project(u.n.global_position+Vector3.UP*h)
		if pos.is_finite() and (pos*sz).distance_to(pixel)<maxf(5.,h*sz.y/k.game.pixel_cam.size):
			show("animal",a.home,id)
			return true
	if not job.is_empty() or not pending.is_empty() or k.is_home_multiplayer() or k.is_desktop_pet_active() or k._is_player_resting() or k.fishing.cast_state!="idle": return false
	for h in r.data.houses.values():
		var prop_node=k.world_props._prop_nodes.get(h.id)
		if not is_instance_valid(prop_node) or not prop_node.is_visible_in_tree(): continue
		for side in [-1,1]:
			if side==1 and h.type!="farm_coop": continue
			var pos=project(prop_node.to_global(herd.fixture(h,side)),h.id)
			if not pos.is_finite() or (pos*sz).distance_to(pixel)>maxf(4.,.55*sz.y/k.game.pixel_cam.size): continue
			if side==-1 and r.demand(h,day())>0 and h.reserve+h.feed+k.pockets.count_unlocked_item(r.food(h))>0:
				task("feed",h.id)
				return true
			if side==1:
				for a in r.residents(h):
					if a.gift or a.ready:
						task("collect",h.id,a.id)
						return true
			show("house",h.id)
			return true
	return false

func forget_photo(path):
	var removed=ProjectSettings.globalize_path(path).simplify_path()
	for entry in r.data.birds.values():
		for key in entry.photos.keys():
			if ProjectSettings.globalize_path(key).simplify_path()==removed:
				entry.photos.erase(key)
				if key==entry.cover: entry.cover=""
				k.session.mark_dirty()

func photo(path):
	var dir=ProjectSettings.globalize_path("user://isles/photos").simplify_path()
	path=ProjectSettings.globalize_path(path).simplify_path()
	if path.get_base_dir()!=dir or not FileAccess.file_exists(path): return []
	var meta=path.get_basename()+".json"
	if not FileAccess.file_exists(meta): return []
	var doc=JSON.parse_string(FileAccess.get_file_as_string(meta))
	if not doc is Dictionary or doc.get("bird_slot")!=slot_key() or doc.get("png")!=path.get_file() or not doc.get("birds") is Array: return []
	var valid=[]
	for m in doc.get("birds",[]):
		if R.shape(m,{"uid":"","kind":"","action":"","day":0,"date":"","time":"","place":"","weather":""}) and A.BIRDS.has(m.kind) and m.get("x") is float and m.get("y") is float and m.get("radius") is float and typeof(m.get("aspect",1.55)) in [TYPE_FLOAT,TYPE_INT] and m.x>=0 and m.y>=0 and m.x<=1 and m.y<=1: valid.append(m)
	return valid

func identify(path,uv,threshold=.025):
	if not Rect2(0,0,1,1).has_point(uv): return ""
	var nearest={}
	var best=INF
	for m in photo(path):
		var aspect=m.get("aspect",1.55)
		var dist=Vector2((uv.x-m.x)*aspect,uv.y-m.y).length()
		if dist<maxf(threshold,m.radius*aspect) and dist<best:
			nearest=m
			best=dist
	if not nearest.is_empty():
		record(nearest,path)
		return nearest.kind
	return ""

func saved(info):
	if info.get("trigger_source")=="bird_click":
		for m in info.get("birds",[]):
			if m.uid==info.get("bird_uid") and m.get("member",0)==info.get("bird_member",0) and not photo(info.path).is_empty():
				record(m,info.path)
				return
