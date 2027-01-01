extends SceneTree
## Run with -- --volatile-world --isle-layout=0 --isle-skip-onboarding --no-resident-gateway --out-dir=...
const TM=preload("res://scripts/isle/world/isle_tile_map.gd")
var out=""
var k
var photos=[]
var bad=0

func _initialize():
	for opt in OS.get_cmdline_user_args():
		if opt.begins_with("--out-dir="): out=opt.trim_prefix("--out-dir=")
	if not "--volatile-world" in OS.get_cmdline_user_args():
		quit(2)
		return
	work.call_deferred()

func check(ok,label):
	if not ok:
		bad+=1
		push_error(label)

func frames(n):
	for i in n: await process_frame

func shot(label):
	await frames(6)
	if out!="" and DisplayServer.get_name()!="headless":
		root.get_texture().get_image().save_png(out.path_join(label+".png"))
	print("Captured ",label)

func check_print_ink(view):
	var img=root.get_texture().get_image()
	var shade={}
	# Scan the caption inside the lower margin, clear of both angled borders.
	var px=view._display_scale
	var center=view.get_transform()*(Vector2(0,view._photo.end.y+13)*px)
	for y in range(-7*px,7*px):
		for x in range(-45*px,45*px):
			shade[img.get_pixelv(Vector2i(center)+Vector2i(x,y)).to_rgba32()]=true
	check(shade.size()==2,"caption has only solid pixel ink and paper colors")

func check_camera_aim(w,model):
	var actor=k.player_actor
	var rig=actor.voxel_rig
	check(w.job.get("op")=="camera" and is_instance_valid(w.prop),"holding camera")
	if not is_instance_valid(w.prop): return
	var target=w.bird_focus(model)
	var bearing=target-actor.current_anchor_pos
	bearing.y=0.
	var forward=rig.global_basis.z.normalized()
	check(forward.dot(bearing.normalized())>.995,"actor faces selected bird")
	if w.job.shoulder==0:
		check((w.prop.global_position-rig.glasses_socket.global_position).dot(forward)>.18,"camera clear of face")
	else:
		var lateral=w.prop.global_position-rig.head_pivot.global_position
		check(absf(lateral.dot(k.game.pixel_cam.global_basis.x))>.79,"camera visible beside hair")
	check(w.prop.global_basis.z.normalized().dot(w.prop.global_position.direction_to(target))>.99,"lens points at subject")

func pointer(pos,button):
	var vp=k.ui_root.ui_sub_viewport
	vp.notification(Node.NOTIFICATION_VP_MOUSE_ENTER)
	var motion=InputEventMouseMotion.new()
	motion.position=pos
	vp.push_input(motion,true)
	for down in [true,false]:
		var e=InputEventMouseButton.new()
		e.position=pos
		e.button_index=button
		e.pressed=down
		vp.push_input(e,true)

func camera_key(ctrl=false):
	for pressed in [true,false]:
		var ev=InputEventKey.new()
		ev.keycode=KEY_C
		ev.ctrl_pressed=ctrl
		ev.pressed=pressed
		root.push_input(ev)
	await frames(2)

func work():
	var game=load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await frames(16)
	k=game.isle_kernel
	if not k.session.volatile_mode:
		quit(2)
		return
	k.clock.sim_now_utc_override=k.clock.get_now_utc_sec()+int(3600.*(10.-k.clock.get_hour_float()))
	var tm=k.tile_map
	var w=k.wildlife
	var r=k.farming.ranch
	var site=Vector2i.ZERO
	for radius in range(0,38):
		for x in range(55-radius,56+radius):
			for z in range(50-radius,51+radius):
				if tm.can_place_footprint(x,z,8,6,true,false,"",true):
					site=Vector2i(x,z)
					break
			if site!=Vector2i.ZERO: break
		if site!=Vector2i.ZERO: break
	if site==Vector2i.ZERO:
		site=Vector2i(52,48)
		for x in range(52,60):
			for z in range(48,54):
				var p=tm.get_any_placement_at(x,z)
				if p.get("kind") in ["tree","weed","rock","flower","bush"]: tm.remove_placement(p.id)
	var pc=site+Vector2i(3,4)
	k.teleport_player_to_cell(pc)
	k.hero_life.interrupt(k,true)
	k.hero_life.player_hold=120
	k.wallet.add_pocket_bells(24000,false)
	k.pockets.upgrade_capacity(40)
	var ids=[]
	for type in ["farm_coop","farm_barn"]:
		k.pockets.add_item(type)
		var index=-1
		for i in k.pockets.slots.size():
			if k.pockets.peek_slot(i).get("id")==type: index=i
		var cell=site+Vector2i(0,1) if type=="farm_coop" else site+Vector2i(4,0)
		var placed=k.trees.place_furniture_from_pocket(index,pc,Vector2i.ZERO,0,cell,[],k.home,game.catalog)
		print("Place ",placed)
		if not placed.ok:
			quit(3)
			return
		var h=r.house(placed.entry.id,type)
		ids.append(h.id)
		var offers=r.offers(k.session.world_seed,w.day(),h)
		for i in 2:
			var res=w.command("adopt" if type=="farm_coop" and i==0 else "purchase",h.id,"",offers[i])
			check(res.ok,"adopt "+str(res))
		check(not k.trees.pickup_placed_furniture(h.id).ok,"occupied pickup")
	k.tile_nav.patch_acres([TM.cell_to_acre(pc.x,pc.y)])
	k.world_props.sync_active_props(TM.cell_to_acre(pc.x,pc.y),1,true)
	k.camera_rig.snap_immediate(tm.cell_center_world(pc.x,pc.y-1))
	k.camera_rig.set_zoom_target(.81,true)
	await frames(16)
	check(w.herd.units.size()==4,"four models")
	var id=r.data.stock.keys()[0]
	k.ui_root.open_critterpedia()
	await shot("book")
	k.ui_root.critterpedia_modal.birds_requested.emit()
	check(w.panel().is_open,"guide tab")
	w.show("farm")
	await shot("ledger")
	w.show("house",ids[0])
	await shot("coop")
	w.show("animal",ids[0],id)
	await shot("hen")
	w.show("yard",ids[0])
	await shot("yard")
	w.show("manage",ids[0])
	await shot("manage")
	w.show("shop",ids[0])
	await shot("shop")
	w.show("pair",ids[0],id)
	w.show("confirm",ids[0],id,1)
	w.show("birds")
	await shot("guide")
	await camera_key()
	check(not k.ui_root.is_modal_open("camera_mode"),"C ignored in guide")
	w.panel().close_modal()
	await camera_key(true)
	check(not k.ui_root.is_modal_open("camera_mode"),"Ctrl+C ignored")
	await camera_key()
	check(k.ui_root.is_modal_open("camera_mode"),"C opens camera")
	await camera_key()
	check(not k.ui_root.is_modal_open("camera_mode"),"C closes camera")
	k.ui_root.camera_mode.photo_saved.connect(func(path): photos.append(path))
	w.flock.clear()
	r.data.visits.clear()
	for i in 2:
		var pt=tm.cell_center_world(pc.x+(-2 if i==0 else 2),pc.y+1)
		r.data.visits[str(1000+i)]={"kind":"sparrow" if i==0 else "magpie","place":"院","item":"","pid":"","pos":[pt.x,pt.y,pt.z],"age":8.,"length":120,"flush":0.,"near":false,"ate":false,"wet":false,"auto":false,"action":"停栖"}
	r.data.wait=60
	await shot("pasture")
	var marks=w.marks()
	print("Marks ",marks)
	check(marks.size()==2,"visible marks")
	if marks.size()==2:
		var m=marks[0]
		var leader=w.flock.nodes[m.uid]
		w.flock.companions(leader,k.world_props.catalog,0.,"结伴飞越",1.)
		var friend=leader.get_node("Friend0")
		friend.global_position=k.player_actor.current_anchor_pos+Vector3(2.,2.5,1.)
		var companion=m.duplicate()
		companion.member=1
		w.snap(companion,false,true)
		check_camera_aim(w,friend)
		w.stop()
		for side in [-1,1]:
			friend.global_position=k.player_actor.current_anchor_pos+Vector3(side*.6,1.7,-3.)
			w.snap(companion,false,true)
			check_camera_aim(w,friend)
			check(w.job.get("shoulder",0)==-side,"rear view outside hand")
			w.stop()
		w.flock.companions(leader,k.world_props.catalog,0.,"",0.)
		var screen=Vector2(m.x,m.y)*Vector2(root.size)
		check(w.click(screen),"projected click")
		check(r.data.birds.has(m.kind),"screen click recorded")
		if not w.job.is_empty() and w.job.op=="camera":
			w.progress(.49)
		await shot("camera")
		check(k.player_controller.motor.facing_xz.x<0.,"turn back toward clicked sparrow")
		check(r.data.birds.size()==1,"instant discovery")
		if DisplayServer.get_name()!="headless":
			for i in 160:
				if not photos.is_empty(): break
				await process_frame
			check(not photos.is_empty(),"snapshot")
			if not photos.is_empty():
				var path=photos[0]
				var tagged=w.photo(path)
				print("Saved marks ",tagged)
				check(tagged.size()==2,"both tagged")
				if tagged.size()==2:
					var camera=k.ui_root.camera_mode
					var uv=Vector2(tagged[0].x,tagged[0].y)
					var crop=camera.bird_preview_uv
					var grid=camera._print_grid
					var pitch=camera.bird_preview_rect.size/Vector2(grid.source.get_size())
					check(pitch.x==pitch.y and pitch==pitch.round() and pitch.x>=1.,"whole uniform pixels")
					check(pitch==Vector2(3,3),"three HUD pixels per sparrow sample")
					check(crop.has_point(uv) and crop.size.x<.45,"closeup selected bird")
					check(not crop.has_point(Vector2(tagged[1].x,tagged[1].y)),"do not frame bystander")
					var png=Image.load_from_file(path)
					check(png.get_size()==game.sub_viewport.size-Vector2i(2,2),"full size album original")
					check(grid.source.get_width()>crop.size.x*png.get_width()*1.5,"small bird re-rendered at higher density")
					for i in 160:
						if camera._polaroid_elapsed>1.1: break
						await process_frame
					await shot("closeup")
					check(is_equal_approx(camera.bird_preview_transform.get_rotation(),deg_to_rad(-2.4)),"tilted bird print")
					var view=camera._print_view
					check(view.get_parent()==k.ui_root.ui_blit_rect and view._display_scale==k.ui_root.ui_pixel_scale,"draw tilted edges at window resolution")
					check(view.texture_filter==CanvasItem.TEXTURE_FILTER_NEAREST and view._caption==camera._polaroid_caption,"pixel print and caption")
					check_print_ink(view)
					check(view.position.is_equal_approx(camera.bird_preview_transform.origin*k.ui_root.ui_pixel_scale),"paper at display resolution")
					check(grid.origin==grid.origin.round() and grid.pitch==pitch.x,"print pixel grid")
					var at=camera.bird_preview_rect.position+camera.bird_preview_rect.size*(uv-crop.position)/crop.size
					var clicked=grid.source_uv(camera.bird_preview_transform*at)
					check(((clicked-(uv-crop.position)/crop.size)*Vector2(grid.source.get_size())).length()<1.5,"rotated lookup")
					check(camera.preview_bird(camera.bird_preview_transform*at) and not w.panel().is_open and r.data.birds.size()==1,"print click maps to original")
					k.ui_root.open_photo_album()
					check(not is_instance_valid(view) or not view.visible,"no paper over album")
					var album=k.ui_root.photo_album_modal
					for i in album._photos.size():
						if album._photos[i].path.get_file()==path.get_file(): album._set_selected_idx(i)
					await frames(48)
					check(album._selected_idx>=0,"album file")
					var bird_uv=Vector2(tagged[1].x,tagged[1].y)
					var box=album._bird_image
					var pos=box.position+box.size*bird_uv
					var tex=album._get_or_request_photo_texture(ProjectSettings.globalize_path(path))
					if tex!=null:
						var album_crop=album._compute_aspect_crop_src(tex,box)
						pos=box.position+box.size*(tex.get_size()*bird_uv-album_crop.position)/album_crop.size
					pointer(album.get_global_transform()*pos,MOUSE_BUTTON_WHEEL_UP)
					await frames(5)
					check(w.panel().is_open and w.panel().page=="photo" and w.panel().zoom>1. and r.data.birds.size()==1,"album zoom without discovery")
					if w.panel().is_open:
						var j=w.panel()
						pointer(j.paper.get_global_transform()*(j.photo_rect.position+j.photo_rect.size*bird_uv),MOUSE_BUTTON_LEFT)
						await frames(2)
						check(r.data.birds.size()==2,"loupe discovery")
						j.close_modal()
					pointer(album.get_global_transform()*pos,MOUSE_BUTTON_LEFT)
					check(r.data.birds.size()==2 and r.data.birds.magpie.photos.size()==1,"album discovery")
					album.close_modal()
					await frames(15)
					w.show("bird","","sparrow")
					await shot("sparrow")
					w.show("photo","","sparrow",path)
					await shot("loupe")
					check(w.panel().zoom>1. and w.panel().photo_rect.has_area(),"guide opens focused")
					w.panel().close_modal()
					await camera_key()
					await frames(4)
					var count=photos.size()
					camera.trigger_shutter()
					for i in 100:
						if photos.size()>count: break
						await process_frame
					check(photos.size()>count and camera.bird_preview_uv.size.x<1.,"manual shutter preview")
					if w.job.get("op")=="camera":
						check_camera_aim(w,w.bird_model(w.job.uid,w.job.member))
					else: check(false,"manual bird shutter aims")
					await camera_key()
		else: w.stop()
	root.size=Vector2i(540,360)
	root.content_scale_size=Vector2i(540,360)
	await frames(4)
	w.show("house",ids[0])
	await shot("small")
	w.panel().close_modal()
	w.stop()
	var start_time=w.time
	var prop=k.world_props._prop_nodes[ids[0]]
	var h0=r.data.houses[ids[0]]
	var trough=w.project(prop.to_global(w.herd.fixture(h0,-1)),ids[0])
	check(trough.is_finite() and w.click(trough*Vector2(root.size)),"click trough")
	for i in 1200:
		await process_frame
		if w.pending.is_empty() and w.job.is_empty(): break
	print("Feed elapsed ",w.time-start_time," pending ",w.pending," job ",w.job," pos ",k.get_player_cell()," fed ",r.data.stock[id].fed," day ",w.day())
	check(r.data.stock[id].fed==w.day(),"walk + feed")
	var nest=w.project(prop.to_global(w.herd.fixture(h0,1)),ids[0])
	check(nest.is_finite() and w.click(nest*Vector2(root.size)),"click nest")
	for i in 400:
		await process_frame
		if w.pending.is_empty() and w.job.is_empty(): break
	check(not r.data.stock[id].gift,"starter egg")
	check(not w.command("collect",ids[0],id).ok,"no duplicate egg")
	check(k.pockets.count_item("farm_egg")==1,"egg in inventory")
	check(k.diy.craft("diy_dish_farm_fried",k.pockets).ok,"breakfast")
	r.settle(w.day()+1)
	check(r.data.stock[id].ready,"regular egg")
	print("Live stock ",r.data.stock.size())
	var coop=k.tile_map.placements[ids[0]]
	var moved=k.trees.move_placed_furniture(ids[0],Vector2i(coop.cx,coop.cz-1),0)
	check(moved.ok and r.data.stock[id].home==ids[0],"move with residents "+str(moved))
	check(w.command("bounds",ids[0],"",[1,1,2,2]).ok,"draw grazing area")
	w.herd.tick(1.2,w.root,game.catalog)
	check(w.herd.yard[ids[0]].bounds==[1,1,2,2],"rebuild changed yard")
	check(not w.command("collect",ids[0],id,null,true).ok,"no manual auto")
	w.command("mode",ids[0])
	w.command("mode",ids[0])
	w.command("protect",ids[0],id)
	check(not w.command("collect",ids[0],id,null,true).ok,"protect")
	check(r.data.stock[id].ready,"egg preserved")
	for i in k.pockets.capacity:
		if k.pockets.peek_slot(i).is_empty(): k.pockets.add_item("farm_coop")
	check(not w.command("collect",ids[0],id).ok and r.data.stock[id].ready,"full inventory keeps product")
	check(r.valid(tm),"valid full household")
	var reload=preload("res://scripts/isle/pasture/ranch.gd").new()
	check(reload.restore(JSON.parse_string(JSON.stringify(r.data))) and reload.valid(tm),"save roundtrip")
	check(w.command("protect",ids[0],id).ok,"switch to first only")
	check(w.command("collect",ids[0],id,null,true).ok,"send to storage")
	check(not w.command("collect",ids[0],id,null,true).ok,"only once")
	for path in photos:
		if path.get_file().begins_with("photo_"):
			DirAccess.remove_absolute(path)
			DirAccess.remove_absolute(path.get_basename()+".json")
	game.queue_free()
	await frames(3)
	print("LIVE PASTURE failures=",bad)
	quit(1 if bad else 0)
