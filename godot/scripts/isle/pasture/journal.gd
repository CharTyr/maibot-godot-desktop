extends Control
## One modal, shared between the farm ledger, field guide and photo loupe.
const Flock=preload("flock.gd")
const A=preload("almanac.gd")
const S=preload("sculpt.gd")
const M=preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const Baker=preload("res://scripts/isle/world/isle_item_thumb_baker.gd")
const Album=preload("res://scripts/isle/ui/isle_photo_album_modal.gd")
const BirdPhoto=preload("bird_photo.gd")
const INK=M.COL_SCREEN_INK
const MOSS=M.COL_ACCENT_TEXT

class Key extends BaseButton:
	var label=""
	var icon=""
	var primary=false
	var thumb
	var lit=false
	func _ready():
		mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
		mouse_entered.connect(queue_redraw)
		mouse_exited.connect(queue_redraw)
		button_down.connect(queue_redraw)
		button_up.connect(queue_redraw)

	func _draw():
		var hovered=is_hovered() or has_focus()
		if thumb!=null:
			var face=M.draw_slot_keytile(self,Rect2(Vector2.ZERO,size),false,false,hovered,true)
			var edge=minf(face.size.y,face.size.x)-3
			var rect=Rect2((face.get_center()-Vector2.ONE*edge*.5).round(),Vector2.ONE*edge)
			draw_texture_rect(thumb,rect,false,Color.WHITE if lit else Color(.24,.22,.18,.51))
		else:
			M.draw_icon_keycap(self,Rect2(Vector2.ZERO,size),icon,label,"mint" if primary else "normal",button_pressed,hovered)

class Screen extends MarginContainer:
	func _draw():
		M.draw_lcd_screen(self,Rect2(Vector2.ZERO,size),false,true)

signal closed()
var is_open=false
var w
var k
var r
var page=""
var pid=""
var aid=""
var value
var list
var rail
var body
var preview
var portrait_time=0.
var a={}
var h={}
var edit
var zoom=1.
var center=Vector2(.5,.5)
var paper
var photo_rect
var drag=Vector2.ZERO
var font_size=12
var title=""
var atlas
var atlas_tiles={}
var tabs
var message=""
var scroll

func _ready():
	hide()
	mouse_filter=MOUSE_FILTER_STOP
	resized.connect(func():
		if is_open: rebuild.call_deferred()
	)

func open(controller,section,site="",id="",data=null):
	w=controller
	k=w.k
	r=w.r
	page=section
	pid=site
	aid=id
	value=ProjectSettings.globalize_path(data).simplify_path() if section=="photo" and data is String else data
	zoom=1.
	center=Vector2(.5,.5)
	message=""
	is_open=true
	show()
	rebuild()
	k.ui_root._sync_hud_modal_flags()

func close_modal():
	is_open=false
	atlas_tiles.clear()
	if is_instance_valid(atlas): atlas.queue_free()
	atlas=null
	hide()
	if is_instance_valid(body):
		remove_child(body)
		body.queue_free()
		body=null
	preview=null
	closed.emit()

func _gui_input(e):
	if e is InputEventMouseButton and e.pressed and (e.button_index==MOUSE_BUTTON_RIGHT or not body.get_rect().has_point(e.position)):
		close_modal()
		accept_event()

func _draw():
	draw_rect(Rect2(Vector2.ZERO,size),M.COL_BACKDROP)
	if not is_instance_valid(body): return
	M.draw_chassis(self,body.get_rect(),true,M.COL_PANEL)
	var p=body.position+Vector2(11,12)
	var emblem=M.draw_rainbow_emblem(self,p+Vector2(0,2),10)
	M.draw_text(self,M.get_body_font(),Vector2(p.x+emblem+6,M.text_baseline_y(p.y,19,12)),title,HORIZONTAL_ALIGNMENT_LEFT,-1,12,M.COL_INK_DEEP,true)

func screen(parent):
	var part=Screen.new()
	parent.add_child(part)
	for side in ["left","right","top","bottom"]: part.add_theme_constant_override("margin_"+side,9)
	return part

func row(parent=null):
	var line=HBoxContainer.new()
	(parent if parent!=null else list).add_child(line)
	line.add_theme_constant_override("separation",5)
	return line

func note(label,em=false,parent=null):
	var l=Label.new()
	l.size_flags_horizontal=SIZE_EXPAND_FILL
	l.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_override("font",M.get_bold_font() if em else M.get_body_font())
	l.add_theme_font_size_override("font_size",font_size)
	l.add_theme_color_override("font_color",MOSS if em else INK)
	l.text=label
	(parent if parent!=null else list).add_child(l)
	return l

func btn(label,fn,parent=null,primary=false,icon=""):
	var b=Key.new()
	b.label=label
	b.primary=primary
	b.icon=icon
	b.custom_minimum_size.y=25 if size.y<480 else 29
	if parent==tabs: b.custom_minimum_size.x=maxf(26.,M.measure_text_px(label,12)+21)
	else: b.size_flags_horizontal=SIZE_EXPAND_FILL
	b.pressed.connect(func():
		ValleyPocketUiTheme.play_sfx("tab",self)
		fn.call()
	)
	(parent if parent!=null else list).add_child(b)
	return b

func go(section,site="",id="",data=null):
	open(w,section,site,id,data)

func rebuild():
	if not is_open: return
	preview=null
	paper=null
	if is_instance_valid(body):
		remove_child(body)
		body.queue_free()
	body=MarginContainer.new()
	add_child(body)
	var roomy=size.y>=500 and size.x>=800
	body.size=Vector2(minf(size.x-22,692 if roomy else 578),minf(size.y-22,432 if roomy else 344))
	body.position=((size-body.size)*.5).round()
	for side in ["left","right","bottom"]: body.add_theme_constant_override("margin_"+side,10)
	body.add_theme_constant_override("margin_top",7)
	var col=VBoxContainer.new()
	col.add_theme_constant_override("separation",7)
	body.add_child(col)
	tabs=row(col)
	var gap=Control.new()
	gap.size_flags_horizontal=SIZE_EXPAND_FILL
	tabs.add_child(gap)
	title={"farm":"牧场","shop":"领养与选购","house":"棚舍","manage":"管理","yard":"放牧范围","animal":"动物","pair":"选择种源","confirm":"确认配对","give":"送养","birds":"鸟类  %d / %d"%[r.data.birds.size(),A.BIRDS.size()],"bird":"鸟类","photo":"照片指认","choose":"选择来客","options":"观鸟设置","family":"家谱","stock":"备料","archive":"家谱档案"}.get(page,"牧场")
	if page in ["birds","bird","options"]:
		if page=="birds":
			btn("图鉴",back_book,tabs)
			btn("相册",album,tabs)
			btn("设置",go.bind("options"),tabs)
		else: btn("鸟类",go.bind("birds"),tabs)
	elif page=="photo":
		if aid!="": btn("鸟类",go.bind("bird","",aid),tabs)
	elif page in ["animal","manage","shop","stock"]: btn("棚舍",go.bind("house",pid),tabs)
	elif page in ["pair","family","confirm","give"]: btn("返回",go.bind("animal",pid,aid),tabs)
	elif page!="farm": btn("牧场",go.bind("farm"),tabs)
	elif page=="farm": btn("鸟类",go.bind("birds"),tabs)
	btn("",close_modal,tabs,false,"close")
	var mid=row(col)
	mid.add_theme_constant_override("separation",9)
	mid.size_flags_vertical=SIZE_EXPAND_FILL
	var left=screen(mid)
	rail=VBoxContainer.new()
	left.add_child(rail)
	rail.custom_minimum_size.x=roundf(body.size.x*(.276 if page=="birds" else .312))
	left.visible=page!="photo"
	var right=screen(mid)
	right.size_flags_horizontal=SIZE_EXPAND_FILL
	scroll=ScrollContainer.new()
	scroll.size_flags_horizontal=SIZE_EXPAND_FILL
	scroll.size_flags_vertical=SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(scroll)
	list=VBoxContainer.new()
	list.size_flags_horizontal=SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation",6)
	scroll.add_child(list)
	if message!="": note(message,true)
	var p=k.tile_map.placements.get(pid,{})
	a=r.data.stock.get(aid,{})
	h=r.house(pid,p.item_id) if p.get("item_id") in A.SHEDS else {}
	if page not in ["birds","bird","photo","choose","farm","options","archive"] and p.is_empty(): page="farm"
	if page in ["animal","give","pair","confirm","family"] and a.is_empty(): page="house"
	match page:
		"farm": farm()
		"shop": shop()
		"house": house(p)
		"animal","pair","confirm","give","family": animal()
		"manage","stock": manage()
		"yard": yard()
		"options": options()
		"archive":
			var selected=r.data.history.get(aid,{})
			if selected.is_empty() and not r.data.history.is_empty(): selected=r.data.history.values()[0]
			if not selected.is_empty():
				var memory=Image.new()
				if selected.has("keepsake") and memory.load_png_from_buffer(Marshalls.base64_to_raw(selected.keepsake))==OK:
					var pic=TextureRect.new()
					pic.texture=ImageTexture.create_from_image(memory)
					pic.texture_filter=TEXTURE_FILTER_NEAREST
					pic.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
					pic.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
					pic.size_flags_vertical=SIZE_EXPAND_FILL
					rail.add_child(pic)
				else: portrait(selected)
				note(selected.name,true,rail)
				if selected.has("farewell"): note(k.clock.get_date_key_string(selected.farewell),false,rail)
				for rel in selected.parents:
					var kin=r.data.stock.get(rel,r.data.history.get(rel,{}))
					note("亲本 · "+kin.get("name",""),false,rail)
			for past in r.data.history.values():
				btn(past.name+" · "+A.STOCK[past.kind][7][past.coat]+" · "+A.STOCK[past.kind][0],go.bind("archive","",past.id),null,past.id==selected.get("id"))
		"birds": birds()
		"bird": bird()
		"photo": photo()
		"choose":
			note("重叠的来客",true,rail)
			var choices=row()
			for option in value:
				var choice=btn("",choose.bind(option.mark),choices)
				choice.thumb=option.crop
				choice.lit=true
				choice.custom_minimum_size.y=92
				choice.texture_filter=TEXTURE_FILTER_NEAREST
	queue_redraw()

func back_book():
	close_modal()
	k.ui_root.open_critterpedia()

func choose(m):
	close_modal()
	w.select(m,k.ui_root.is_modal_open("camera_mode"))

func album():
	close_modal()
	k.ui_root.open_photo_album()

func op(action,param=null):
	var result=w.command(action,pid,aid,param)
	if result.get("animal","")!="": go("animal",pid,result.animal)
	elif result.ok and action=="move": go("animal",param,aid)
	elif result.ok and action=="rehome": go("house",pid)
	elif result.ok and action=="pair": go("house",pid)
	else:
		message="" if result.ok else result.get("reason","操作失败")
		rebuild()

func work(action):
	close_modal()
	w.stop()
	w.task(action,pid,aid)

func gather():
	w.stop()
	var todo=[]
	for animal_row in r.residents(h):
		if animal_row.ready or animal_row.gift: todo.append(animal_row.id)
	if todo.is_empty(): return
	var pos=k.player_actor.current_anchor_pos
	todo.sort_custom(func(x,y):
		if not w.herd.units.has(x) or not w.herd.units.has(y): return false
		return pos.distance_squared_to(w.herd.units[x].n.position)<pos.distance_squared_to(w.herd.units[y].n.position))
	close_modal()
	var first=todo.pop_front()
	w.orders=todo
	w.task("collect",pid,first)

func portrait(subject,silhouette=false):
	if k.world_props==null or k.world_props.catalog==null: return
	var vp=SubViewport.new()
	var cam=Baker.configure_studio(vp)
	vp.size=Vector2i(152,152)
	vp.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	var pic=TextureRect.new()
	pic.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	pic.texture_filter=TEXTURE_FILTER_NEAREST
	pic.custom_minimum_size.y=clampf(body.size.y*.34,83,176)
	pic.size_flags_vertical=SIZE_EXPAND_FILL
	rail.add_child(pic)
	pic.add_child(vp)
	pic.texture=vp.get_texture()
	if silhouette: pic.modulate=Color(.12,.2,.22,.8)
	var cat=k.world_props.catalog
	var y=.55
	if subject is Dictionary:
		preview=S.new().build(cat,subject)
		y=.84 if subject.kind in ["cow","sheep"] else .56
		cam.size=3.15 if subject.kind=="cow" else (2.3 if subject.kind=="sheep" else 1.68)
		if not r.adult(subject): cam.size*=.72
		y*=preview.scale.y
	elif A.BIRDS.has(subject):
		preview=S.new().bird(cat,subject)
		portrait_time=0.
		var bounds=preview.get_meta("profile")
		y=bounds.get_center().y*preview.scale.y
		cam.size=preview.scale.x*maxf(bounds.size.y*1.21,bounds.size.z*1.12)
	else:
		preview=S.new().prop(cat,subject)
		y=1.25
		cam.size=8. if subject=="farm_barn" else 5.85
	vp.add_child(preview)
	cam.rotation_degrees=Vector3(-18,0,0)
	cam.position=cam.basis.z*12+Vector3.UP*y
	preview.rotation.y=-.65

func _process(_dt):
	if not is_open or not is_instance_valid(preview): return
	var t=Time.get_ticks_msec()*.001
	preview.rotation.y=-.59+.41*sin(t)
	if preview.has_meta("profile"):
		portrait_time+=_dt
		var elapsed=portrait_time
		var species=preview.get_meta("species")
		var feature=page=="bird" and r.data.birds.has(species)
		var phase=fposmod(elapsed,6.)
		var mode=A.BIRDS[species][4].split(" ")[int(elapsed/6.)%3] if feature else "停栖"
		var fade=smoothstep(.63,1.21,phase)*(1.-smoothstep(5.1,5.75,phase))
		S.pose(preview,elapsed,mode,0.,fade)
		Flock.companions(preview,k.world_props.catalog,elapsed,mode,fade)
		preview.rotation.y=-1.03+.37*sin(elapsed*.74)
		if species=="owl": preview.rotation.y+=.69
		var bounds=preview.get_meta("profile")
		var room=smoothstep(.1,.85,phase)*(1.-smoothstep(5.63,6.,phase))
		var wide=mode in preload("bird_motion.gd").AIR or mode in ["展翅","扇翅"]
		var hanging=mode in ["倒挂","倒挂取果"]
		var extent=maxf(bounds.size.y*1.28,bounds.size.z*1.2)
		if wide:
			var span=preload("flight_feathers.gd").PAIRS[species][0]*.0027
			extent=lerpf(extent,maxf(extent,span),room)
		elif hanging: extent*=1.+.64*room
		elif mode in ["伸颈叼鱼","伸颈捕鱼","集体捕鱼","扎水","跳枝","翘尾跳步"]: extent*=1.+.36*room
		var formation=Vector3.ZERO
		if mode in Flock.PAIRS:
			var last=preview.get_node("Friend2" if mode=="幼鸭列队" else "Friend0")
			formation=last.position*.5*room
			extent+=last.position.length()*room
		var cam=preview.get_viewport().get_camera_3d()
		if cam:
			cam.size=preview.scale.x*extent
			var midpoint=bounds.get_center()
			if hanging: midpoint=midpoint.rotated(Vector3.BACK,PI*fade)
			if wide: midpoint=midpoint.lerp(preview.get_node("Body").get_aabb().get_center(),room)
			preview.position=Vector3.UP*cam.position.y-preview.basis*(midpoint+formation)
			preview.position.y-=cam.basis.z.y*12.
		return
	S.pose(preview,t,"停栖",1. if a.is_empty() or a.ready or not a.collected else a.progress/3.)

func farm():
	portrait("farm_coop")

	note("%d G  ·  %d 只"%[k.wallet.pocket_bells,r.data.stock.size()],false,rail)
	if not r.data.history.is_empty(): btn("家谱档案",go.bind("archive"),rail)
	note("我的棚舍",true)
	var count=0
	for p in k.tile_map.placements.values():
		if p.get("item_id") not in A.SHEDS: continue
		var house_state=r.house(p.id,p.item_id)
		count+=1
		var line=row()
		btn("%s  %d/%d  ·  %s"%[k.db.get_item_name(p.item_id),r.used(house_state),r.capacity(house_state),A.CLEAN[house_state.dirty]],go.bind("house",p.id),line)
		btn("领养 / 选购",go.bind("shop",p.id),line,true)
	if count==0:
		note("先去工作台做小禽舍，用 8 木材、4 软木材和 2 石头。在户外放好，门前留一格，再回来领一只母鸡或母鸭。")
	if not r.data.starter: note("首次领养免费，附 3 份谷粒和 1 枚普通蛋。")
	note("补给",true)
	for id in ["farm_grain","farm_hay","farm_salt"]:
		btn("%s × 3     %d G      已有 %d"%[A.GOODS[id][0],3*A.GOODS[id][2],k.pockets.count_unlocked_item(id)],op.bind("buy",id))


func desc(b):
	var v=A.STOCK[b.kind]
	return ("母" if b.female else "公")+v[0]+" · "+v[7][b.coat]+" · "+("成年" if r.adult(b) else "幼年")+" · "+A.TRAITS[b.trait]

func shop():
	portrait(h.type)
	note("搭档小屋",true,rail)
	note("%d G"%k.wallet.pocket_bells,false,rail)

	note("每只占 1 床   ·   余 %d 床"%(r.capacity(h)-r.used(h)),true)
	for b in r.offers(k.session.world_seed,w.day(),h):
		var free=not r.data.starter and h.type=="farm_coop" and not b.has("offer")
		var item=r.product(b)
		note(("今日  " if b.has("offer") else "")+desc(b)+"  ·  "+("无产出" if item=="" else k.db.get_item_name(item)))
		btn("免费领养" if free else "选购  %d G"%A.STOCK[b.kind][2],op.bind("adopt" if free else "purchase",b),null,free)


func house(p):
	var id=p.item_id
	title=k.db.get_item_name(id)
	if h.is_empty():
		match id:
			"farm_feeder":
				var full=r.data.feeders.get(pid,0)>0
				note("食台还有谷粒" if full else "食台空了",true)
				if full: btn("取回谷粒",op.bind("refund"))
				else: btn("放 1 份谷粒",work.bind("bird_food"))
			"farm_grass":
				if k.clock.get_season_id()=="winter": note("冬季休眠",true)
				elif r.data.plots.get(pid,0)>w.day(): note("还需 %d 天"%(r.data.plots[pid]-w.day()))
				else: btn("收割干草",work.bind("mow"))
			"farm_ramp": note("在放牧范围内靠近水岸，鸭群会沿坡道下水。")
			"farm_bath": note("已蓄水" if preload("bird_ecology.gd").full(r.data,pid,w.day()) else "等雨水蓄满")
			"farm_box": note("等待来客" if not r.data.nests.has(pid) else preload("bird_ecology.gd").NEST[r.data.nests[pid].stage])
		return
	portrait(h.type)
	title+="   %d / %d"%[r.used(h),r.capacity(h)]
	btn("领养",go.bind("shop",pid),rail)
	btn("管理",go.bind("manage",pid),rail)
	var line=row()
	var missing=r.demand(h,w.day())
	var feed_text="暂无动物" if r.residents(h).is_empty() else ("已吃饱" if not missing else "缺 %d 份"%missing)
	note("喂食  ·  "+feed_text,false,line)
	if missing: btn("添料",work.bind("feed"),line,true)
	line=row()
	note("环境  ·  "+A.CLEAN[h.dirty],false,line)
	if h.dirty: btn("清扫",work.bind("clean"),line,h.dirty>=3)
	if not h.birth.is_empty():
		var b=h.birth
		if b.due<0: note("已预订下一枚种蛋")
		elif b.due>w.day(): note("预留 1 床  ·  %s 迎接"%k.clock.get_date_key_string(b.due))
		else: btn("迎接新成员",work.bind("birth"),null,true)
	var available=[]
	for b in r.residents(h):
		var ready=b.ready or b.gift
		if ready: available.append(b.id)
		var label="入住礼" if b.gift else (k.db.get_item_name(r.product(b)) if ready else ("已喂" if b.fed==w.day() else "待喂"))
		btn("%s   ·   %s"%[b.name,label],go.bind("animal",pid,b.id))
	if not available.is_empty(): btn("收取  × %d"%available.size(),gather,null,true)
	if h.feather!="": btn("拾取"+k.db.get_item_name(h.feather),work.bind("feather"))

func manage():
	portrait(h.type)
	if page=="stock":
		note(k.db.get_item_name(r.food(h)),true)
		note("食槽 %d     专用库存 %d     口袋 %d"%[h.feed,h.reserve,k.pockets.count_unlocked_item(r.food(h))])
		btn("填满三天",work.bind("fill"))
		btn("存入 3 份",op.bind("reserve"))
		if h.reserve+h.feed: btn("取回余料",op.bind("withdraw"))
		note("1 金麦穗可碾 3 份谷粒。牧草两天再生，冬季休眠。")
		return
	btn("备料",go.bind("stock",pid),rail)
	var line=row()
	btn("放牧" if h.recall==w.day() else "摇铃召回",work.bind("release" if h.recall==w.day() else "recall"),line)
	btn("放牧范围",go.bind("yard",pid),line)
	btn("托管  ·  "+A.MODES[h.mode],op.bind("mode"))
	note(["只观察，不用库存。","只用专用库存添料、清扫。","再代收至冰箱或仓库。可为每只动物单独保留。"][h.mode])
	if not h.expanded: btn("扩建至 %d 床  ·  1800 G"%(r.capacity(h)*2),op.bind("expanded"))
	if h.type=="farm_coop" and not h.basket: btn("安装孵化篮  ·  500 G",op.bind("basket"))
	if not h.silo: btn("安装自动料仓  ·  800 G",op.bind("silo"))

func yard():
	note("以舍门为中心",true,rail)
	note("拖出一块牧场。围栏会挡住动物。",false,rail)
	btn("恢复默认",op.bind("bounds",[4,4,4,4]),rail)
	var grid=Control.new()
	grid.custom_minimum_size.y=minf(306.,body.size.y-99.)
	list.add_child(grid)
	var span=floorf(grid.custom_minimum_size.y/17.)
	var pen={"first":null,"extent":h.get("bounds",[])}
	var door=w.r.door(k.tile_map.placements[pid])
	grid.draw.connect(func():
		var origin=(grid.size*.5).floor()-Vector2.ONE*span*.5
		for x in range(-8,9):
			for y in range(-8,9):
				var b=pen.extent
				var inside=Vector2(x,y).length()<=h.range if b.is_empty() else (x>=-b[0] and y>=-b[1] and x<=b[2] and y<=b[3])
				var color=M.COL_ON if inside else M.COL_RULE
				if not k.tile_map.get_walkable_land(door.x+x,door.y+y): color=M.COL_LO
				if k.tile_map.is_water_cell(door.x+x,door.y+y): color=Color("85bad0")
				if x==0 and y==0: color=M.COL_HOT
				grid.draw_rect(Rect2((origin+Vector2(x,y)*span).floor(),Vector2.ONE*(span-1)),color)
	)
	grid.gui_input.connect(func(e):
		if not (e is InputEventMouseButton or e is InputEventMouseMotion): return
		var c=Vector2i(((e.position-grid.size*.5)/span).round()).clamp(Vector2i(-8,-8),Vector2i(8,8))
		if e is InputEventMouseButton and e.button_index==MOUSE_BUTTON_LEFT and e.pressed: pen.first=c
		if pen.first==null: return
		pen.extent=[maxi(0,-mini(c.x,pen.first.x)),maxi(0,-mini(c.y,pen.first.y)),maxi(0,maxi(c.x,pen.first.x)),maxi(0,maxi(c.y,pen.first.y))]
		grid.queue_redraw()
		if e is InputEventMouseButton and not e.pressed:
			pen.first=null
			w.command("bounds",pid,"",pen.extent)
		grid.accept_event()
	)

func farewell():
	if not is_instance_valid(preview) or not is_open or page!="give": return
	var image=preview.get_viewport().get_texture().get_image()
	if image==null or image.is_empty():
		k.ui_root.show_toast("纪念照还没准备好")
		return
	op("rehome",Marshalls.raw_to_base64(image.save_png_to_buffer()))

func animal():
	portrait(a)
	title=A.STOCK[a.kind][0]+" · "+("成年" if r.adult(a) else "幼年") if page=="animal" else a.name
	note(("母" if a.female else "公")+A.STOCK[a.kind][0]+" · "+A.STOCK[a.kind][7][a.coat]+" · "+("成年" if r.adult(a) else "幼年"),false,rail)
	note(A.TRAITS[a.trait]+" · 喜欢"+A.LIKES[a.likes],false,rail)
	var v=A.STOCK[a.kind]
	if page=="family":
		note("家谱  ·  "+a.source,true)
		for id in a.parents:
			var relative=r.data.stock.get(id,r.data.history.get(id,{}))
			note("亲本  ·  "+relative.get("name",id))
		for child in r.data.stock.values()+r.data.history.values():
			if aid in child.parents: note("后代  ·  "+child.name)
		if r.adult(a) and a.female:
			if a.cool>w.day(): note("下次配对  "+k.clock.get_date_key_string(a.cool))
			elif not r.expecting(aid): btn("选择配对",go.bind("pair",pid,aid),null,true)
		for other in r.data.houses.values():
			if other.id!=pid and other.type==h.type and k.tile_map.placements.has(other.id):
				var dest=k.tile_map.placements[other.id]
				btn("迁至%s  (%d, %d)"%[k.db.get_item_name(other.type),dest.cx,dest.cz],op.bind("move",other.id))
		btn("联系新家",go.bind("give",pid,aid))
		return
	if page=="give":
		note("确定送养「"+a.name+"」？",true)
		note("送养后无法带回。家谱和纪念照会保留。")
		btn("再想想",go.bind("animal",pid,aid))
		btn("确认送养",farewell)
		return
	if page=="confirm":
		var f=r.data.stock.get(value,{}) if value is String else r.external(a.kind,value)
		if f.is_empty(): return
		note(a.name+" × "+f.name,true)
		var colors=[]
		for i in a.genes+f.genes:
			if v[7][i] not in colors: colors.append(v[7][i])
		note("可能花色  "+" / ".join(colors))
		note("预留 1 床，余 %d 床。最快 %s 迎接。"%[maxi(0,r.capacity(h)-r.used(h)-1),k.clock.get_date_key_string(w.day()+v[4]+(v[3]-a.progress if h.type=="farm_coop" else 0))])
		note("下一枚新蛋入篮孵化，其后正常产蛋。" if h.type=="farm_coop" else ("孕期暂停新产奶。" if a.kind=="cow" else "孕期照常长毛。"))
		btn("确认配对  ·  %d G"%(0 if value is String else v[2]/4),op.bind("pair",value),null,true)
		btn("返回",go.bind("pair",pid,aid))
		return
	if page=="pair":
		note("选择种源",true)
		for f in r.data.stock.values():
			if f.kind==a.kind and not f.female and r.adult(f):
				btn(f.name+" · "+desc(f),go.bind("confirm",pid,aid,f.id))
		for i in 3:
			var male=r.external(a.kind,i)
			btn("外来  "+male.name+" · "+v[7][i]+" · %d G"%(v[2]/4),go.bind("confirm",pid,aid,i))
		return
	var line=row()
	edit=LineEdit.new()
	edit.max_length=10
	edit.size_flags_horizontal=SIZE_EXPAND_FILL
	edit.text=a.name
	edit.add_theme_font_size_override("font_size",12)
	edit.add_theme_color_override("font_color",INK)
	edit.add_theme_stylebox_override("normal",StyleBoxEmpty.new())
	edit.add_theme_font_override("font",M.get_body_font())
	line.add_child(edit)
	btn("改名",func(): op("rename",edit.text),line)
	note("喂食  ·  "+("已吃饱" if a.fed>=w.day() else "需要 %d 份"%(r.ration(a)-a.partial))+"     环境  ·  "+A.CLEAN[h.dirty],true)
	note("正在"+w.herd.units.get(aid,{}).get("display","休息"))
	if not r.adult(a): note("长成还需 %d 个喂饱日"%(v[5]-a.age))
	elif a.ready or a.gift:
		btn(("入住礼  ·  " if a.gift else "")+{"cow":"挤奶","sheep":"剪毛","hen":"捡鸡蛋","duck":"捡鸭蛋"}[a.kind],work.bind("collect"),null,true)
	elif r.product(a)!="": note("下一份"+k.db.get_item_name(r.product(a))+"  ·  %d / %d"%[a.progress,v[3]])
	line=row()
	btn("抚摸",work.bind("pet"),line)
	if h.type=="farm_barn": btn("刷毛",work.bind("brush"),line)
	if h.mode==2: btn(A.RESERVE[a.protect],op.bind("protect"),line)
	btn("家谱与繁育",go.bind("family",pid,aid))

func bake_birds():
	if is_instance_valid(atlas) or k.world_props==null or k.world_props.catalog==null: return
	atlas=SubViewport.new()
	var cam=Baker.configure_studio(atlas)
	atlas.size=Vector2i(576,384)
	cam.rotation_degrees=Vector3(-19,0,0)
	cam.size=8.
	cam.position=cam.basis.z*20.
	add_child(atlas)
	for i in A.BIRDS.size():
		var bird_id=A.BIRDS.keys()[i]
		var n=S.new().bird(k.world_props.catalog,bird_id)
		atlas.add_child(n)
		n.rotation.y=-.97
		var bounds=n.get_meta("profile")
		var scale_by=1.66/(maxf(bounds.size.z,bounds.size.y)*n.scale.x)
		n.scale*=scale_by
		var center=Vector3((i%6-2.5)*2.,(1.5-floorf(i/6.))*2.,0)
		n.position=cam.basis*center-n.basis*bounds.get_center()
		var tex=AtlasTexture.new()
		tex.atlas=atlas.get_texture()
		tex.region=Rect2((i%6)*96,floorf(i/6.)*96,96,96)
		atlas_tiles[bird_id]=tex
	atlas.render_target_update_mode=SubViewport.UPDATE_ONCE

func birds():
	bake_birds()
	note("观鸟手记",true,rail)
	var selected=aid if aid in A.BIRDS else ("sparrow" if not r.data.birds.has("sparrow") else r.data.birds.keys()[0])
	portrait(selected,not r.data.birds.has(selected))
	note("点野鸟，或从照片里指认。",false,rail)
	var count=r.data.birds.size()
	if count>0 and (not r.data.rewards.has("stamp") or not r.data.rewards.has("frame") or count>=3 and not r.data.rewards.has("print")):
		btn("领取奖励",go.bind("options"),rail,true)
	var grid=GridContainer.new()
	grid.columns=6
	grid.add_theme_constant_override("h_separation",4)
	grid.add_theme_constant_override("v_separation",4)
	list.add_child(grid)
	for id in A.BIRDS:
		var b=A.BIRDS[id]
		var known=r.data.birds.has(id)
		var blip=btn(b[0] if known else "?",go.bind("bird","",id),grid)
		blip.thumb=atlas_tiles.get(id)
		blip.lit=known
		blip.custom_minimum_size.y=floorf((body.size.y-88.)/4.)
		blip.texture_filter=TEXTURE_FILTER_NEAREST
		blip.tooltip_text=b[0] if known else A.PLACES[b[1]]

func options():
	portrait("sparrow")
	btn("鸟鸣提示   "+("开" if r.data.hints else "关"),op.bind("hints"))
	btn("麦麦抓拍   "+("开" if r.data.auto_photo else "关"),op.bind("auto_photo"))
	var count=r.data.birds.size()
	for key in ["frame","stamp","print"]:
		if count>=(3 if key=="print" else 1):
			var label={"frame":"相框图纸","stamp":"100 印记","print":"印花图纸"}[key]
			var claimed=r.data.rewards.has(key)
			var b=btn(("已领取 · " if claimed else "领取")+label,op.bind("reward",key),null,not claimed)
			b.disabled=claimed

func bird():
	var b=A.BIRDS[aid]
	var entry=r.data.birds.get(aid,{})
	portrait(aid,entry.is_empty())

	note("来访线索" if entry.is_empty() else b[0],true)
	note(A.PLACES[b[1]]+"   ·   "+b[2])
	if aid=="sparrow" and not entry.get("actions",{}).has("叼走谷粒"): note("篱笆、成熟麦田或有谷粒的食台")
	elif aid=="light": note("雨停后留意灌丛和鸟浴盆")
	elif aid=="night": note("黄昏后到浅滩等它出击")
	elif aid=="swallow": note("找一处靠水的屋檐")
	if entry.is_empty(): return
	note(b[3])
	note("初见  "+k.clock.get_date_key_string(entry.day)+" · "+entry.first.place+" · "+entry.method)
	if entry.method=="照片指认" and entry.first.get("day",entry.day)!=entry.day: note("摄于 "+entry.first.get("date","")+" "+entry.first.get("time",""))
	var complete=true
	var strip=row()
	for label in b[4].split(" "):
		var has=entry.actions.has(label)
		complete=complete and has
		var column=VBoxContainer.new()
		column.size_flags_horizontal=SIZE_EXPAND_FILL
		strip.add_child(column)
		var tile=btn("",func(): pass,column)
		tile.disabled=true
		tile.custom_minimum_size.y=53
		tile.label="●" if has else "○"
		if has:
			for path in entry.photos:
				var point=entry.photos[path]
				if point.action!=label or w.photo(path).is_empty(): continue
				var img=Image.load_from_file(path)
				if img==null: continue
				tile.thumb=ImageTexture.create_from_image(img.get_region(BirdPhoto.crop(img.get_size(),point,1.)))
				tile.lit=true
				tile.texture_filter=TEXTURE_FILTER_NEAREST
				tile.disabled=false
				tile.pressed.connect(go.bind("photo","",aid,path))
				break
		var caption=note(label,has,column)
		caption.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	if complete and not r.data.rewards.has("carving_"+aid):
		btn("领取动态木雕图纸",op.bind("reward","carving_"+aid))
	var photos=[]
	for path in entry.photos:
		if not w.photo(path).is_empty(): photos.append(path)
	if photos.is_empty():
		note("照片已移除" if not entry.actions.is_empty() else "还没拍到",true)
		return
	var cover=entry.cover if entry.cover in photos else photos[0]
	var tex=TextureRect.new()
	var original=Image.load_from_file(cover)
	if original!=null:
		tex.texture=ImageTexture.create_from_image(original.get_region(BirdPhoto.crop(original.get_size(),entry.photos[cover])))
	tex.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	tex.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tex.custom_minimum_size.y=84
	tex.texture_filter=TEXTURE_FILTER_NEAREST
	list.add_child(tex)
	for path in photos:
		var m=entry.photos[path]
		var line=row()
		btn(m.date+" "+m.time+" · "+m.action,go.bind("photo","",aid,path),line)
		btn("封面" if path==cover else "设封面",set_cover.bind(path),line,path==cover)

func set_cover(path):
	k.session.commit_op("player","bird_cover",func():
		r.data.birds[aid].cover=path
		return {"ok":true}
	,"",{},true)
	rebuild()

func photo():
	var marks=w.photo(value)
	if marks.is_empty():
		note("照片已移除或没有本家园的鸟类记录。")
		return
	var line=row()
	btn("找找鸟",hint_bird,line)
	btn("＋",magnify.bind(1.5),line)
	btn("－",magnify.bind(.67),line)
	btn("装裱",frame,line)

	var text=note("点鸟指认  ·  滚轮缩放，拖动查看")
	text.name="Hint"
	paper=Control.new()
	paper.custom_minimum_size.y=maxf(112.,body.size.y-140)
	paper.clip_contents=true
	paper.gui_input.connect(photo_input)
	list.add_child(paper)
	var image=Image.load_from_file(value)
	if image==null: return
	var point=r.data.birds.get(aid,{}).get("photos",{}).get(value,{})
	if not point.is_empty() and zoom==1.:
		var crop=BirdPhoto.crop(image.get_size(),point)
		center=Vector2(crop.get_center())/Vector2(image.get_size())
		magnify(float(image.get_width())/crop.size.x)
	var tex=ImageTexture.create_from_image(image)
	paper.texture_filter=TEXTURE_FILTER_NEAREST
	paper.draw.connect(func():
		var dims=Vector2(tex.get_size())
		var draw_size=dims*minf(paper.size.x/dims.x,paper.size.y/dims.y)*zoom
		photo_rect=Rect2(paper.size*.5-center*draw_size,draw_size)
		paper.draw_texture_rect(tex,photo_rect,false)
	)

func magnify(factor):
	zoom=clampf(zoom*factor,1.,6.)
	var margin=.5/zoom
	center=center.clamp(Vector2.ONE*margin,Vector2.ONE*(1.-margin))
	paper.queue_redraw()

func hint_bird():
	var marks=w.photo(value)
	if marks.is_empty(): return
	var m=marks[0]
	for mark in marks:
		if not r.data.birds.get(mark.kind,{}).get("photos",{}).has(value):
			m=mark
			break
	list.get_node("Hint").text="看看画面"+["左","中","右"][clampi(int(m.x*3),0,2)]+["上方","部","下方"][clampi(int(m.y*3),0,2)]

func photo_input(e):
	if photo_rect==null: return
	if e is InputEventMagnifyGesture: magnify(e.factor)
	elif e is InputEventMouseMotion and e.button_mask&MOUSE_BUTTON_MASK_LEFT:
		center-=e.relative/photo_rect.size
		magnify(1.)
	elif e is InputEventMouseButton:
		var uv=(e.position-photo_rect.position)/photo_rect.size
		if e.button_index==MOUSE_BUTTON_LEFT:
			if e.pressed: drag=e.position
			elif drag.distance_to(e.position)<5:
				var id=w.identify(value,uv,.033/zoom)
				if id!="":
					aid=id
					list.get_node("Hint").text="已收录 · "+A.BIRDS[id][0]+"　"+A.BIRDS[id][3]
		elif e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			center=uv
			magnify(1.38 if e.button_index==MOUSE_BUTTON_WHEEL_UP else .72)
		paper.accept_event()

func frame():
	var item=Album.build_keepsake_frame_item(Album._parse_photo_meta(value,value.get_file()))
	k._on_photo_frame_requested(item)
