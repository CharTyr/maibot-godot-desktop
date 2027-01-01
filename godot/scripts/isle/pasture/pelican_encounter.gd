extends RefCounted
## A single curious visitor at a time. Only the fact that it tried survives
## a reload. The actor stays in control of their own movement throughout.
const TM=preload("res://scripts/isle/world/isle_tile_map.gd")
const Motion=preload("bird_motion.gd")
const REACH=2.72
const RANGE_M=5.4
const END=5.95
var bird:Node3D
var time=0.
var target=Vector3.ZERO
var approach=Vector3.ZERO
var retreat=Vector3.ZERO
var backing=false

static func shore_clear(tm,base,hero):
	if absf(hero.y-base.y)>.55: return false
	var end=TM.world_to_cell(hero.x,hero.z)
	if not tm.get_walkable_land(end.x,end.y) or tm.is_bridge_cell(end.x,end.y) or tm.is_water_cell(end.x,end.y) or tm.get_ground(end.x,end.y)==TM.Ground.AIRPORT_DOCK: return false
	var distance=Vector2(hero.x-base.x,hero.z-base.z).length()
	if distance<1.32 or distance>RANGE_M: return false
	# A bird already beside the beach needs a little room to open its bill.
	# Check the water behind it as well as the route towards the player.
	var far=base.lerp(hero,minf(0.,1.-REACH/distance))
	var dry=false
	var span=maxf(REACH,distance)
	for i in range(0,ceili(span*4.)):
		var p=far.lerp(hero,i*.25/span)
		var c=TM.world_to_cell(p.x,p.z)
		if tm.is_bridge_cell(c.x,c.y) or tm.get_ground(c.x,c.y)==TM.Ground.WATERFALL: return false
		if tm.is_water_cell(c.x,c.y):
			if dry or absf(tm.cell_surface_y(c.x,c.y)-base.y)>.25 or tm.is_water_obstacle_world(p.x,p.z,.48): return false
		else:
			if span-i*.25>1.95 or not tm.get_walkable_land(c.x,c.y) or tm.get_ground(c.x,c.y)==TM.Ground.AIRPORT_DOCK or tm.is_creature_obstacle_world(p,.36): return false
			dry=true
	return true

func update(k,tm,n,v,base,dt):
	if is_instance_valid(bird) and bird!=n: return false
	var hero=k.player_actor.current_anchor_pos
	var unavailable=k.player_controller.is_moving() or k.is_desktop_pet_active() or k._is_player_resting() or not k.player_actor.is_visible_in_tree()
	if not is_instance_valid(bird):
		if unavailable or v.get("tried_meal",false) or v.age<2.4 or v.length-v.age<END+2.6 or v.flush>0. or v.action in Motion.AIR or v.action=="集体捕鱼" or not shore_clear(tm,base,hero):
			n.remove_meta("shore_wait")
			return false
		var linger=n.get_meta("shore_wait",0.)+dt
		n.set_meta("shore_wait",linger)
		if linger<.45: return false
		bird=n
		v.tried_meal=true
		time=0.
		backing=false
		target=hero
		var horizontal=Vector3(hero.x-base.x,0.,hero.z-base.z)
		approach=horizontal-horizontal.normalized()*REACH
		if not k.player_actor.is_tool_action_active():
			k.player_actor.look_at_curiosity(base+Vector3.UP*1.45,3.5)
	time+=dt
	if not backing and (time>=4.52 or unavailable or target.distance_to(hero)>.45 or v.length-v.age<2. or not shore_clear(tm,base,target)):
		backing=true
		retreat=n.position-base
		time=4.52
	if time>=END or v.length-v.age<1.5:
		bird=null
		v.intent=""
		return false
	var direction=target-base
	var angle=atan2(direction.x,direction.z)
	var glide=smoothstep(.15,1.48,time)
	var position=base+approach*glide
	if backing:
		position=base+retreat*(1.-smoothstep(4.92,END,time))
		if retreat.dot(direction)>0.: angle+=PI*smoothstep(4.52,4.98,time)
	var moving=position.distance_squared_to(n.position)>.000001
	Motion.place(n,position,false,angle,dt)
	Motion.pose(n,time,"吃不下" if not backing else "漂游")
	v.action="吃不下" if time>=1.22 and not backing else "漂游"
	v.intent=v.action
	v.near=false
	if moving and k.terrain_chunks!=null and int(time*4.)!=int((time-dt)*4.):
		k.terrain_chunks.push_water_ripple(Vector2(position.x,position.z),.58)
	return true
