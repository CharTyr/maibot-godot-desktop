extends RefCounted
## Only the appearance and home placement cross the wire. The guest simulates
## a local display herd, with no references to the host's inventory or lineage.
const A=preload("almanac.gd")
const R=preload("ranch.gd")
const S=preload("sculpt.gd")
const Sound=preload("pasture_audio.gd")
var root
var visitors=[]
var revision=[]
var elapsed=0.
var pet={}
var route={}
var _route_seq: int = 0
var k

static func public_herd(r):
	var rows=[]
	for a in r.data.stock.values():
		rows.append([a.home,a.kind,a.female,r.adult(a),a.coat,a.pattern,a.spots,
			3 if a.kind!="sheep" or a.ready or a.collected==0 else a.progress])
	return rows

static func valid_index(value,maximum):
	# JSON restores integral numbers as floats on the receiving client.
	return typeof(value) in [TYPE_INT,TYPE_FLOAT] and is_finite(value) and value>=0 and value<=maximum and value==floor(value)

func clear():
	if is_instance_valid(root): root.queue_free()
	if not pet.is_empty() and k!=null and is_instance_valid(k.player_actor): k.player_actor.pasture_pose={}
	root=null
	visitors.clear()
	revision=[]
	pet={}
	route={}

func populate(rows):
	clear()
	revision=rows.duplicate(true)
	root=Node3D.new()
	root.name="VisitingHerd"
	k.player_actor.get_parent().add_child(root)
	var counts={}
	for row in rows.slice(0,28):
		if not row is Array or row.size()!=8 or not row[0] is String or not row[1] is String or not A.STOCK.has(row[1]): continue
		var home=k.tile_map.placements.get(row[0],{})
		if home.get("item_id")!=A.STOCK[row[1]][1] or not row[2] is bool or not row[3] is bool: continue
		if not valid_index(row[4],2) or not valid_index(row[5],2) or not valid_index(row[6],999) or not valid_index(row[7],3): continue
		var look={"kind":row[1],"female":row[2],"age":A.STOCK[row[1]][5] if row[3] else 0,"coat":int(row[4]),"pattern":int(row[5]),"spots":int(row[6])}
		var door=R.door(home)
		var index=counts.get(home.id,0)
		counts[home.id]=index+1
		var cell=door
		for i in range(index,-1,-1):
			var c=door+Vector2i(Vector2((i+1)/2*(1 if i%2 else -1),0).rotated(-deg_to_rad(home.rot)).round())
			if k.tile_map.get_walkable_land(c.x,c.y) and k.tile_map.get_ground(c.x,c.y)!=k.tile_map.Ground.AIRPORT_DOCK and k.tile_map.walk_height(c.x,c.y)==k.tile_map.walk_height(door.x,door.y) and not k.tile_map.is_creature_obstacle_world(k.tile_map.cell_center_world(c.x,c.y),.32,home.id):
				cell=c
				break
		var model=S.new().build(k.world_props.catalog,look)
		root.add_child(model)
		model.position=k.tile_map.cell_center_world(cell.x,cell.y)
		visitors.append({"n":model,"home":home.id,"cell":cell,"kind":row[1],"amount":row[7]/3.})

func tick(kernel,dt):
	k=kernel
	var rows=k.session.get_meta("visiting_herd",[])
	if not is_instance_valid(root) or revision!=rows: populate(rows)
	elapsed+=dt
	for i in visitors.size():
		var u=visitors[i]
		u.n.rotation.y=sin(elapsed*.65+i)*.86
		S.pose(u.n,elapsed+i*.6,"抚摸" if pet.get("n")==u.n else ("理羽" if u.kind in ["hen","duck"] else "吃草"),u.amount)
	if not route.is_empty() and k.player_controller._pending_action.get("kind")!="pasture_work": route={}
	if pet.is_empty(): return
	pet.time+=dt
	var reach=sin(PI*minf(1.,pet.time/1.2))
	k.player_actor.pasture_pose={"torso_rot_deg":Vector3(32.*reach,0,0),"hold_arm_deg":Vector3(-61.*reach,0.,9.*reach),"pelvis_y_v":-1.2*reach}
	if pet.time>=1.2 or k.player_controller.is_moving():
		pet={}
		k.player_actor.pasture_pose={}

func click(screen):
	if not is_instance_valid(root) or not pet.is_empty() or not route.is_empty(): return false
	var pos=k.player_controller._screen_to_subvp_exact(screen)
	var cam=k.game.pixel_cam
	for i in visitors.size():
		var u=visitors[i]
		var at=u.n.global_position
		var center=cam.unproject_position(at+Vector3.UP*(.6*u.n.scale.x))
		if pos.distance_to(center)>maxf(5.,.76*u.n.scale.x*k.game.sub_viewport.size.y/cam.size): continue
		var dest=k._find_adjacent_walkable_cell(u.cell,k.player_actor.current_anchor_pos)
		if not k.tile_map.get_walkable_land(dest.x,dest.y): return false
		var stand=k.tile_map.cell_center_world(dest.x,dest.y)
		_route_seq += 1
		route={"kind":"pasture_work","op":"visitor_pet","index":i,"face_pos":at,"stand_pos":stand,"pet_token":_route_seq}
		if k.player_actor.current_anchor_pos.distance_to(at)<2.25: arrive(route)
		elif not k.player_controller.walk_and_interact(stand,at,route,Vector3.ZERO,.69,true): route={}
		return true
	return false

func arrive(action):
	if route.is_empty() or int(route.get("pet_token",-1))!=int(action.get("pet_token",-2)) or not is_instance_valid(root): return
	route={}
	var u=visitors[action.index]
	if k.player_actor.current_anchor_pos.distance_to(u.n.position)>2.75: return
	k.player_actor.face_towards_world_pos(u.n.position)
	pet={"n":u.n,"time":0.}
	Sound.play(u.n,u.kind)
