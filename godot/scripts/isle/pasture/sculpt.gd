extends RefCounted

const S=preload("res://scripts/isle/world/isle_critter_3d_sculpt.gd")
const A=preload("almanac.gd")
var cat:ValleyCatalog
var ctx
var actor:Node3D
var coat=0
var young=false
var female=true
var patch=0.0
var fur="fabric_cream"
var mask="outline"
var eyes_mesh
var eye_line=0.

func build(catalog,a):
	cat=catalog
	young=a.age<A.STOCK[a.kind][5]
	female=a.female
	coat=int(a.coat)
	patch=a.spots*.0002-.1+a.pattern*.015
	fur=[cream,toast,brown][coat] if a.kind!="sheep" else [cream,"wood_cedar","stone_slate"][coat]
	if young and a.kind in ["hen","duck"]: fur="wall_butter"
	mask=[ink,"wood_cedar",gold][coat]
	farm_model(a.kind)
	actor.set_meta("young",young)
	actor.scale=Vector3.ONE*(.54 if young else 1.0)
	return actor

func box(x,y,z,l,h,w,col,ang=0):
	var basis=Basis(Vector3.UP,deg_to_rad(ang))
	var ctr=Vector3(x,y,z)
	var size=Vector3(l,h,w)*.5
	for side in [Vector3.UP,Vector3.DOWN,Vector3.BACK,Vector3.FORWARD,Vector3.LEFT,Vector3.RIGHT]:
		var u=Vector3.RIGHT if side.x==0 else Vector3.UP
		var v=side.cross(u)
		var norm=basis*side
		var points=[]
		for uv in [u+v,u-v,-u-v,-u+v]:
			points.append(ctr+basis*(size*(side+uv)))
		ctx.emit_quad("palette",points[0],points[1],points[2],points[3],norm,norm,norm,norm,col)


func part(label,origin=Vector3.ZERO,yaw=0,pitch=0,roll=0):
	var mi=S.bind_mesh_instance(ctx.commit_mesh(),cat,label,"warm",true)
	if young and label.ends_with("Head"):
		mi.scale*=1.19
	if young and (label.begins_with("Leg") or label.begins_with("Foot")):
		mi.scale.y=.78
	mi.position=origin
	mi.rotation_degrees=Vector3(pitch,yaw,roll)
	if label.ends_with("Head") and eyes_mesh!=null:
		mi.add_child(eyes_mesh)
		eyes_mesh=null
	mi.set_meta("base",mi.transform)
	actor.add_child(mi)
	ctx=S.SculptCtx.new(cat)
	return mi

func o(x,y,z,rx,ry,rz,color,p=0,a=0,r=0,bt=1.0):
	S.add_ellipsoid(ctx,Vector3(x,y,z),Vector3(rx,ry,rz),color,Vector3(p,a,r),8,12,bt)

func t(pts,radii,color,curve=2,aspect=Vector2.ONE):
	var v=[]
	for pt in pts:v.append(Vector3(pt[0],pt[1],pt[2]))
	S.add_tube_path(ctx,v,radii,color,10,curve,true,true,aspect)

const cream="fabric_cream"
const egg="wall_cream"
const ink="outline"
const red="roof_berry_red"
const gold="fabric_ochre"
const toast="roof_terracotta"
const brown="wood_dark"
const pink="fabric_coral"
const teal="fabric_teal"
const blue="fabric_navy"
const honey="wood_oak"
const tan="skin_tan"
func eyes(x,y,z,rad,ang):
	var body_ctx=ctx
	ctx=S.SculptCtx.new(cat)
	eye_line=y
	for a in [-1,1]:
		var eye=Vector3(a*x,y,z)
		var norm=Vector3(a*sin(deg_to_rad(ang)),0,cos(deg_to_rad(ang)))
		o(eye.x,y,z,rad,rad*1.18,rad*.52,ink,0,a*ang)
		var spot=eye+norm*rad*.455+Vector3(-.18,.46,.09)*rad
		o(spot.x,spot.y,spot.z,rad*.34,rad*.34,rad*.34,cream)

	eyes_mesh=S.bind_mesh_instance(ctx.commit_mesh(),cat,"Eyes","warm",false)
	eyes_mesh.set_meta("line",eye_line)
	ctx=body_ctx

func fowl(duck):
	for a in [-1,1]:
		var x=a*(.117 if duck else .112)
		var z=a*.016
		t([[x,.32,z],[x,.14,z-.02],[x,.052,z+.008]],[.044,.031,.033],gold)
		if duck:
			o(x,.038,z+.049,.082,.035,.130,toast,0,11*a)
			for j in [-1,0,1]:
				o(x+j*.052+a*.018,.036,z+.124,.043,.032,.067,toast,0,18*j+11*a)
		else:
			for j in [-1,0,1]:
				t([[x,.054,z],[x+j*.041,.035,z+.088],[x+j*.076+a*.012,.025,z+.163-.024*abs(j)]],[.031,.023,.014],gold)
			t([[x,.05,z],[x,.023,z-.078]],[.023,.012],toast)
		part("Foot"+str(a))
	if duck:
		o(0,.346,-.036,.28,.233,.423,fur if young or coat else "stone_warm",5)
		o(0,.372,.19,.265,.249,.269,"wood_cedar",-14)
		o(0,.247,-.015,.255,.152,.363,"wall_cream",4)
		o(0,.535,.237,.19,.20,.19,"wood_cedar",-13)
		part("Drake")
		o(0,.394,-.38,.173,.102,.245,"iron_dark",21)
		t([[0,.44,-.44],[0,.51,-.56],[0,.573,-.57],[0,.58,-.524]],[.036,.025,.014,.004],ink)
		part("Tail")
		for a in [-1,1]:
			o(a*.23,.387,-.138,.092,.143,.299,"stone_field",11,-a*8)
			o(a*.268,.379,-.203,.054,.089,.21,cream,14,-a*13)
			o(a*.278,.386,-.21,.05,.064,.173,blue,18,-a*16)
			o(a*.265,.435,-.064,.073,.094,.166,"stone_warm",15)
			if female:
				for i in 4: o(a*.309,.414,.021-i*.089,.017,.06,.034,honey if i%2 else brown,23)
			part("Wing"+str(a))
		o(0,-.135,0,.202,.118,.181,cream)
		o(0,.022,.013,.249,.249,.247,("wall_butter" if young else ([brown,cream,"stone_slate"][coat] if female else teal)))
		if female:
			for a in [-1,1]:
				o(a*.191,.046,.094,.027,.036,.143,honey,0,23*a)
		for a in [-1,1]:
			o(a*.18,-.013,.146,.054,.026,.022,"wall_butter",0,42*a)
		o(0,-.048,.298,.155,.036,.11 if young else .17,toast,2)
		o(0,-.026,.296,.162,.041,.11 if young else .179,gold,5)
		o(0,.005,.236,.114,.061,.088,gold,7)
		for a in [-1,1]:
			o(a*.052,.042,.289,.012,.009,.021,"wood_cedar",10)
		eyes(.151,.073,.2,.041,37)
		part("DuckHead",Vector3(0,.721,.253),16,-4,-3)
	else:
		o(0,.431,-.043,.333,.298,.388,fur,6)
		o(0,.482,.137,.271,.284,.244,fur,-16)
		if young:
			for i in 6: o(.247*sin(i),.493,.296*cos(i),.105,.121,.113,fur)
		part("Hen")
		for i in [-1,0,1]:
			o(i*.089,.645,-.329,.085,.092,.285 if i==0 else .25,(fur if female else teal),55-abs(i)*23,-i*26)
		part("Tail")
		for a in [-1,1]:
			o(a*.298,.449,-.07,.106,.162,.233,fur,13,-a*5)
			for i in [0,1,2]:
				o(a*(.355-i*.009),.38+.064*i,-.129-.028*i,.047,.06,.134,egg,13+5*i,-a*6)
			part("Wing"+str(a))
		o(0,-.127,-.033,.225,.21,.2,cream)
		o(0,.01,.007,.258,.245,.248,fur)
		for i in ([] if young else [-1,0,1]):
			o(0,.287 if i==0 else .246,.11*i,.067,(.117 if female else .18) if i==0 else .099,.066,red,-i*27)
		for a in [-1,1]:
			o(a*.034,-.117,.215,.042,.083,.047,red,13,0,a*8)
			o(a*.194,-.03,.16,.048,.026,.016,"skin_tan",0,42*a)
		t([[0,-.02,.191],[0,-.021,.267],[0,-.045,.36]],[.086,.066,.008],gold,2,Vector2(1,.81))
		eyes(.156,.053,.199,.039,37)
		part("HenHead",Vector3(0,.787,.192),-13,-3,4)

func farm_model(name):
	actor=Node3D.new()
	actor.name=name
	actor.set_meta("species",name)
	ctx=S.SculptCtx.new(cat)
	match name:
		"hen","duck":fowl(name=="duck")
		"cow":cow()
		"sheep":sheep()
	return actor


func cow_pelt():
	var ctr=Vector3(0,.802,-.08)
	var radii=Vector3(.495,.482,.804)
	var lat=48
	var lon=80
	var normals=[]
	var points=[]
	for i in range(lat+1):
		var phi=PI*i/lat
		for j in range(lon):
			var a=TAU*j/lon
			var u=Vector3(sin(phi)*cos(a),cos(phi),sin(phi)*sin(a))
			var p=Vector3(signf(u.x)*pow(abs(u.x),.9),signf(u.y)*pow(abs(u.y),.91),signf(u.z)*pow(abs(u.z),.78))
			points.append(ctr+radii*p)
			normals.append((u/radii).normalized())
	for i in range(lat):
		for j in range(lon):
			var q=i*lon+j
			var q1=i*lon+(j+1)%lon
			var v=(points[q]+points[q1+lon])*.5-ctr
			var d=sin(v.z*17.0+v.x*8.)*.032+sin(v.y*20+v.z*12)*.033
			v.z+=patch
			var spot=(pow((v.z+.49)/.296,2)+pow((v.y-.24+v.x*.25)/.43,2)<1+d*3) or (pow((v.z-.32+v.y*.36)/.255,2)+pow((v.y-.38)/.38,2)<1+d*4) or (pow((v.z-.019)/.141,2)+pow((v.y+.166+v.x*.11)/.113,2)<1+d*4) or (v.z<-.716+d)
			var col=mask if spot else cream
			ctx.emit_quad("palette",points[q],points[q+lon],points[q1+lon],points[q1],normals[q],normals[q+lon],normals[q1+lon],normals[q1],col)

func hoofs(small):
	for a in [-1,1]:
		for j in [-1,1]:
			var x=a*(.255 if small else .291)
			var z=j*(.295 if small else .452)-.065+a*j*.022
			var r=.086 if small else .106
			var h=.52 if small else .72
			t([[x,h,z],[x,.32,z-.028*j],[x,.14,z],[x,.089,z+.01]],[r*1.44,r*1.07,r*.8,r*.87],brown if small else cream)
			t([[x,.146,z],[x,.09,z+.009],[x,.018,z+.035]],[r*.89,r,1.05*r],ink)
			o(x,.052,z+.06,r*1.02,.06,r*1.15,ink,0,0,0,.72)
			part("Leg"+str(a)+str(j))

func cow():
	hoofs(false)
	cow_pelt()
	if female and not young:
		o(0,.405,-.383,.214,.134,.24,"wall_blush")
		for a in [-1,1]:
			o(a*.097,.286,-.342,.034,.062,.04,pink)
	part("Heifer")
	t([[0,1.07,-.756],[-.073,.947,-.896],[-.107,.687,-.907],[-.172,.487,-.929],[-.23,.442,-.94]],[.052,.041,.034,.034,.031],egg)
	o(-.262,.413,-.943,.082,.125,.062,ink,0,0,-46)
	part("Tail")
	o(0,.9,.513,.36,.352,.35,cream)
	o(0,.902,.556,.387,.378,.321,red,-25)
	part("Collar")
	o(0,.696,.778,.065,.079,.066,brown)
	t([[0,.699,.818],[0,.598,.842],[0,.539,.861]],[.073,.098,.123],"brass_gold",1)
	o(0,.532,.86,.129,.029,.122,honey)
	o(0,.5,.866,.044,.047,.051,ink)
	part("Bell")
	o(0,0,0,.457,.421,.404,cream)
	for a in [-1,1]:
		t([[a*.212,.32,-.086],[a*.28,.401,-.096],[a*.311,.491,-.076],[a*.304,.43 if young else .548,-.042]],[.094,.076,.044,.009],"wall_butter",3)
		o(a*.459,.186,-.037,.203,.108,.097,ink,0,-a*20,a*16)
		o(a*.493,.192,.03,.146,.062,.051,"skin_tan",0,-a*18,a*16)
		o(a*.279,.204,.11,.187,.159,.176,ink,6,a*38,-a*19)
		o(a*.333,-.066,.264,.064,.035,.023,"skin_tan",0,a*40)
		o(a*.255,.188,.238,.132,.107,.056,ink,15,a*38,-a*17)
	eyes(.235,.044,.352,.060,37)
	o(0,-.158,.31,.324,.183,.213,"skin_tan")
	o(0,-.182,.347,.296,.141,.193,"wall_blush")
	for a in [-1,1]:
		o(a*.132,-.137,.517,.039,.04,.022,"wood_dark",2,27*a,a*14)
	t([[-.055,-.23,.527],[0,-.245,.529],[.055,-.23,.528]],[.008,.01,.008],"skin_deep")
	for i in [-1,0,1]:
		o(.078*i,.346-abs(i)*.022,.166,.092,.093,.147,egg,30,0,-21)
	var skull=part("CowHead",Vector3(0,1.165,.767),-19,-2,-4)
	if young:
		for i in range(-1,2):
			t([[0,-.23,.522],[.065*i,-.18,.605],[.105*i,-.23+i*.06,.68]],[.023,.016,.007],"grass_bounce")
		var leaf=part("Grass")
		leaf.reparent(skull,false)
		leaf.hide()

func sheep():
	hoofs(true)
	o(0,.72,-.064,.474,.435,.599,fur)
	part("Body")
	for a in [-1,1]:
		for i in range(4):
			var z=-.48+i*.253
			for j in range(3):
				var y=.489+.234*j+.04*sin(i*4.+j)
				var x=a*(.389-.069*abs(j-1)-.095*abs(i-1.5))
				o(x,y,z,.178,.162,.181,egg if j==0 else fur,7*i)
			part("Tuft"+str(a)+"_"+str(i))
		for i in range(3):
			o(a*.126,1.012+.052*sin(i*1.5),-.335+i*.25,.194,.176,.196,fur)
	o(0,.74,-.545,.318,.322,.198,fur)
	o(0,.78,-.739,.14,.143,.135,egg,-17)
	part("Fleece")
	for a in [-1,1]:
		o(a*.314,.037,.049,.194,.079,.105,brown,0,-a*18,-a*29)
		o(a*.361,.011,.126,.128,.044,.04,"skin_tan",0,-a*20,-a*29)
		var path=[]
		var rad=[]
		for j in range(17):
			var ratio=j/16.0
			var phi=ratio*PI*1.78
			var rr=.199-.111*ratio
			path.append([a*(.296+.212*ratio),.175+rr*cos(phi),-.038-rr*sin(phi)])
			rad.append(.086-.042*ratio)
		if not young: t(path,rad,honey)
	o(0,-.014,.101,.325,.347,.297,"wood_cedar")
	o(0,-.138,.202,.269,.215,.243,brown)
	o(0,-.175,.342,.193,.124,.131,tan)
	for a in [-1,1]:
		o(a*.102,-.102,.364,.068,.051,.031,"skin_tan",0,25*a)
		t([[0,-.181,.478],[a*.046,-.201,.469],[a*.088,-.176,.456]],[.011,.011,.005],ink)
	o(0,-.138,.467,.052,.033,.026,ink)
	eyes(.175,.005,.36,.051,32)
	for i in [-2,-1,0,1,2]:
		o(i*.129,.281-.022*i*i,.167-.018*i*i,.149,.139,.158,fur)
	o(-.044,.233,.297,.124,.118,.099,cream)
	o(0,.313,-.015,.291,.142,.228,egg)
	part("LambHead",Vector3(0,.95,.452),13,1,5)

func bird(catalog,id,juvenile=false):
	cat=catalog
	young=false
	actor=Node3D.new()
	actor.name=id
	ctx=S.SculptCtx.new(cat)
	preload("plumage.gd").new().sculpt(self,id,juvenile)
	return actor

static func pose(n,t,mode,amount=0.0,weight=1.):
	if n.has_meta("profile"):
		preload("bird_motion.gd").pose(n,t,mode,weight)
		return
	var bird_id=n.get_meta("species",String(n.name))
	var walking=mode in ["走动","奔跑","归舍","游水","蹭痒"]
	var sleeping=mode in ["睡觉","反刍","孵蛋","依偎","栖木","钻翅"]
	var dive=pow(.5+.5*sin(t*3.4),1.4) if mode=="扎水" else 0.
	var shake=mode in ["甩水","沙浴","浴后抖羽","蹭痒","抖毛"]
	var eat=mode in ["啄食","刨土","饮水","低头饮水","吃草"]
	var cycle=t*(14 if mode=="奔跑" or n.get_meta("young",false) else 8)
	var gait=sin(cycle) if walking else 0.
	var bob=(abs(gait)*.057 if walking else .009*sin(t*3))
	var dip=(.55+.45*sin(t*(3 if bird_id=="cow" else 7))) if eat else 0.
	var low=.116 if sleeping else (.069 if mode=="抚摸" else 0.)
	for m in n.get_children():
		if not m.has_meta("base"): continue
		m.transform=m.get_meta("base")
		var key=String(m.name)
		var sign_x=-1 if key.contains("-1") else 1
		if key.begins_with("Leg") or key.begins_with("Foot"):
			var phase=-1 if key in ["Leg-11","Leg1-1","Foot-1"] else 1
			m.position.z+=gait*.118*phase
			m.position.y+=maxf(0,gait*phase)*.077
			if mode=="刨土": m.position.z+=sin(t*14)*phase*.103
			if sleeping or mode=="游水" or dive>0.: m.scale.y*=.45
			if mode=="游水": m.rotation.x+=.53+gait*phase*.46
			continue
		m.position.y+=bob-low
		if key.ends_with("Head"):
			var pupils=m.get_node_or_null("Eyes")
			if pupils!=null:
				var shut=1. if sleeping else smoothstep(.06,.0,absf(fmod(t,4.76)-2.3))
				pupils.scale.y=1.-.9*shut
				pupils.position.y=pupils.get_meta("line")*(1.-pupils.scale.y)
			m.rotation.x+=dip*.92+(.48 if sleeping else 0.)+gait*.117
			m.rotation.y+=sin(t*1.98)*.23
			if mode in ["理羽","转身理羽","转头"] or (sleeping and bird_id=="duck"): m.rotation.y+=1.93
			if mode=="刷毛": m.rotation.x-=.4
			if bird_id in ["cow","sheep"] and mode in ["吃草","反刍"]: m.rotation.x+=.055*sin(t*9.)
			if dive>0.:
				m.position.y-=.57*dive
				m.position.z+=.16*dive
				m.rotation.x+=1.23*dive
			if mode=="看桶": m.rotation.y+=1.21+.18*sin(t*3.)
			if mode=="呼唤": m.rotation.x-=.48*abs(sin(t*6.))
			if mode=="刷毛": m.position.z+=.124*abs(sin(t*2.))
			if m.has_node("Grass"): m.get_node("Grass").visible=mode=="学吃草" or mode=="吃草" and dip<.46
			if mode in ["歪头听虫","歪头端详","探头","抚摸","交颈"]: m.rotation.z+=.42
			if mode in ["枝头对鸣","竖冠鸣叫"]: m.rotation.x-=abs(sin(t*12))*.45
			m.position.y-=dip*m.position.y*.51
			m.position.z+=dip*.116
		elif key.begins_with("Wing"):
			if mode=="护雏":
				var hinge=Vector3(.265*sign_x,.43,-.07)
				m.rotation.z=-sign_x*(.82+.08*sin(t*4.))
				m.position+=hinge-m.basis*hinge+Vector3.RIGHT*sign_x*.09
			elif shake or mode=="奔跑" or mode=="扇翅":
				m.rotation.z=sign_x*(.91+sin(t*18)*.91)
				if bird_id in ["hen","duck"]:
					m.rotation.z*=-.6
					var pivot=Vector3(.265*sign_x,.43,-.07)
					m.position+=pivot-m.basis*pivot
		elif key=="Tail":
			if bird_id=="cow":
				var root=Vector3(0,1.07,-.756)
				m.rotation.z=sin(t*7.5)*(.15+.78*maxf(0.,sin(t*1.55)))
				m.position+=root-m.basis*root
			else: m.rotation.y+=sin(t*4)*.29
			if dive>0.: m.position.y+=.29*dive
			if mode=="翘尾跳步": m.rotation.x+=.4
		elif key=="Bell":
			var knot=Vector3(0,.699,.818)
			m.rotation.x=sin(cycle-.83)*(.13 if walking else .025)
			m.position+=knot-m.basis*knot
		elif key=="Drake" and dive>0.:
			var waist=Vector3(0,.32,0)
			m.rotation.x=.71*dive
			m.position+=waist-m.basis*waist
		elif key.begins_with("Tuft") or key=="Fleece":
			m.visible=amount>(.05 if key=="Fleece" else [.12,.38,.65,.65][int(key.right(1))])
			m.position.y+=sin(t*8)*.018
		if bird_id=="duck": m.rotation.z+=gait*.107
		if shake: m.rotation.y+=sin(t*22)*.19

func prop(catalog,id):
	cat=catalog
	ctx=S.SculptCtx.new(cat)
	actor=Node3D.new()
	var pale="wood_drift"
	var green="roof_moss_green"
	var hue=[cream,"wood_cedar","stone_slate"][int(id.right(1))%3]
	if id.begins_with("farm_carving_"):
		actor.free()
		var model=bird(cat,id.trim_prefix("farm_carving_"))
		var mount=Node3D.new()
		mount.add_child(model)
		model.position.y=.14
		model.scale*=.69
		model.rotation.y=-.42
		# Keep large bird carvings comfortably inside their 1x1 tile (2.0m x 2.0m) footprint.
		var c_min := Vector3(INF, INF, INF)
		var c_max := Vector3(-INF, -INF, -INF)
		var c_stack: Array[Array] = [[model, model.transform]]
		while not c_stack.is_empty():
			var c_pair: Array = c_stack.pop_back()
			var c_node: Node = c_pair[0]
			var c_xf: Transform3D = c_pair[1]
			if c_node is MeshInstance3D and (c_node as MeshInstance3D).mesh != null:
				var c_ab: AABB = (c_node as MeshInstance3D).mesh.get_aabb()
				for ci in range(8):
					var c_pt: Vector3 = c_xf * c_ab.get_endpoint(ci)
					c_min = c_min.min(c_pt)
					c_max = c_max.max(c_pt)
			for c_ch in c_node.get_children():
				var c_ch_xf: Transform3D = c_xf * (c_ch as Node3D).transform if c_ch is Node3D else c_xf
				c_stack.append([c_ch, c_ch_xf])
		if c_min.x < INF:
			var span_xz: float = maxf(c_max.x - c_min.x, c_max.z - c_min.z)
			if span_xz > 1.62:
				model.scale *= 1.62 / span_xz
		actor=mount
		o(0,.075,0,.38,.09,.38,honey,0,0,0,.25)
		actor.set_script(preload("carving.gd"))
	elif id in A.SHEDS:
		var small=id=="farm_coop"
		var w=4.61 if small else 6.2
		var d=2.84 if small else 4.16
		var h=2.02 if small else 2.42
		var roof=red if small else green
		box(0,.12,0,w,.24,d,pale)
		for i in 12:
			var x=(i-5.5)*w/12
			box(x,h*.5,-d*.45,w/12-.016,h,.14,honey if i%2==0 else "wood_cedar")
		for s in [-1,1]:
			for z in [-d*.45,d*.26]:
				box(s*w*.478,h*.5,z,.18,h+.13,.23,cream)
			box(s*w*.477,h*.42,-d*.088,.135,h*.84,d*.74,honey)
		if small:
			for z_row in [-.81,-.14]:
				box(0,.52,z_row,3.73,.14,.18,brown)
				for post in [-1,1]: box(1.69*post,.31,z_row,.12,.58,.14,honey)
		else:
			for side in [-1,1]: box(side*2.48,.41,-.81,.14,.71,1.24,honey)
		for side in [-1,1]:
			for i in 5: o(side*(w*.39-.13*i),.26,-d*.27+.011*(i%2),.134,.08,.24,"roof_honey_thatch",0,i*23.)
		part("Stalls")
		for i in 12:
			var x=(i-5.5)*w/12
			if abs(i-5.5)>2: box(x,h*.5,d*.26,w/12-.014,h,.14,toast if small else honey)
		for s in [-1,1]:
			box(s*w*.176,h*.5,d*.275,.15,h,.17,cream)
			box(s*w*.325,h*.62,d*.29,.75,.69,.13,brown)
			box(s*w*.325,h*.62,d*.31,.63,.56,.12,"window_day")
			box(s*w*.325,h*.62,d*.327,.064,.62,.085,egg)
		box(0,h,d*.28,w+.16,.21,.24,cream)
		for i in 16:
			var z=(i-8)*d*.061
			box(0,h+.17+(.48-abs(i-7)*.062),z,w+.29,.196,d*.084,roof if i%3 else ("roof_terracotta" if small else "foliage_pine"))
		box(0,h+.732,-.06*d,w+.38,.16,.226,brown)
		box(0,h*.8,d*.316,.92,.45,.14,brown)
		o(0,h*.8,d*.35,.164,.18,.065,cream)
		if small: o(0,h*.87,d*.36,.07,.09,.037,red)
		else:
			for s in [-1,1]: o(s*.136,h*.842,d*.355,.062,.117,.046,cream,0,0,-s*36)
		part("Canopy")
		box(-w*.282,.33,d*.438,1.27,.36,.42,brown)
		box(-w*.282,.51,d*.438,1.3,.075,.484,honey)
		o(w*.282,.32,d*.438,.61,.178,.287,"roof_honey_thatch")
	elif id in ["farm_feeder","farm_box","farm_bath","farm_bench","farm_print"]:
		if id=="farm_bench":
			for s in [-1,1]: box(s*.97,.34,0,.17,.68,.79,brown)
			for i in 4: box(0,.64,i*.245-.36,2.85,.136,.22,honey)
			box(0,1.06,-.45,2.81,.53,.13,honey)
		elif id=="farm_print":
			box(0,.99,0,2.92,1.98,.13,honey)
			for i in [-1,0,1]:
				box(i*.94,1,.075,.87,1.78,.07,cream)
				for s in [-1,1]: o(i*.94+s*.138,1+i*.21,.127,.21,.086,.04,teal,0,0,s*37)
		elif id=="farm_bath":
			o(0,.1,0,.53,.13,.53,"stone_field")
			o(0,.51,0,.232,.56,.232,egg)
			o(0,1,0,.69,.213,.69,"stone_warm")
			for i in 16: o(.57*cos(i*TAU/16),1.12,.57*sin(i*TAU/16),.144,.09,.144,"stone_warm")
		else:
			box(0,.741,0,.194,1.48,.194,honey)
			box(0,1.47,0,1.21,.12,1.03,brown)
			if id=="farm_box":
				box(0,1.94,0,.92,.86,.87,honey)
				o(0,2,.438,.196,.196,.02,ink)
				box(0,1.72,.57,.12,.09,.31,brown)
				box(0,2.422,0,1.21,.128,1.1,red)
			else:
				for s in [-1,1]: box(s*.54,1.56,0,.1,.116,1,toast)
	elif id=="rain_pool":
		o(0,0,0,.586,.062,.586,"sky_water")
		o(-.23,.049,.08,.14,.016,.04,cream)
	elif id=="loose_grain":
		for i in 24: o(.31*cos(i*7),.034+(i%3)*.018,.26*sin(i*3),.052,.036,.039,gold if i%3 else cream)
	elif id=="twig_nest":
		for i in 12: o(.22*cos(i*PI/6),.02,.22*sin(i*PI/6),.043,.043,.19,honey if i%3 else brown,8,-30*i)
	elif id=="farm_grass":
		for i in 39: o(.71*sin(i*17),.119,.7*cos(i*3),.096,.166,.059,green,0,0,i%30-15)
	elif id=="farm_ramp":
		for i in 6: box(0,.071+i*.027,.239*i-.69,1.56,.127,.221,pale)
	elif id=="camera":
		box(0,0,0,.62,.36,.22,ink)
		box(0,.125,0,.63,.105,.235,cream)
		box(0,.201,0,.19,.075,.16,"iron_dark")
		box(.035,-.039,-.119,.337,.195,.032,teal)
		box(.071,.014,-.138,.18,.036,.01,"sky_water")
		o(-.214,-.01,-.124,.04,.04,.022,cream)
		box(-.229,-.023,.104,.105,.218,.084,brown)
		o(-.213,.199,0,.053,.034,.055,red)
		o(0,-.018,.152,.174,.174,.135,"iron_dark")
		o(0,-.018,.225,.15,.15,.092,pale)
		o(0,-.018,.276,.125,.125,.063,blue)
		o(0,-.018,.313,.087,.087,.039,teal)
		o(-.035,.023,.345,.031,.032,.014,cream)
	elif id in ["brush","shear","bell","bucket","bowl","broom"]:
		match id:
			"brush","broom":
				box(0,.19,0,.073,.6,.072,honey)
				box(0,-.139,0,.347,.14,.135,gold)
			"shear":
				for s in [-1,1]:
					o(.069*s,0,0,.078,.086,.04,red)
					o(.068*s,0,.21,.034,.033,.245,"stone_field",0,16*s)
			"bell": o(0,0,0,.16,.21,.16,"brass_gold")
			_:
				o(0,0,0,.275,.248 if id=="bucket" else .14,.26,"iron_dark" if id=="bucket" else honey)
				o(0,.104,0,.244,.061,.244,gold)
	elif id in ["farm_egg","farm_duck_egg"]:
		o(0,.206,0,.159,.22,.159,egg if id=="farm_egg" else "wall_sky")
	elif id=="farm_milk":
		o(0,.285,0,.179,.298,.179,cream,0,0,0,.52)
		o(0,.546,0,.125,.124,.125,cream)
		o(0,.659,0,.134,.043,.134,red)
	elif id.begins_with("dish_"):
		o(0,.059,0,.46,.072,.46,"wall_sky")
		o(0,.117,0,.348,.065,.345,cream)
		o(0,.16,0,.169,.082,.169,gold)
	elif id.begins_with("farm_wool") or id.begins_with("farm_yarn"):
		for i in 7: o(.166*sin(i),.23,.166*cos(i),.18,.228,.18,hue)
	elif id.begins_with("farm_rug") or id.begins_with("farm_pillow") or id.begins_with("farm_scarf"):
		o(0,.12,0,.712,.079 if id.contains("rug") else .208,.54,hue,0,0,0,.43)
		for x in [-.48,.48]: box(x,.166,0,.06,.134,.83,red)
	elif id in ["farm_down","farm_plume","farm_fan","farm_wreath"]:
		for i in 7:
			o(.24*sin(i*.77),.296,.17*cos(i*.77),.109,.31,.065,cream if id in ["farm_down","farm_fan"] else teal,0,0,i*21)
	else:
		box(0,.193,0,.596,.358,.422,green if id=="farm_hay" else gold)
		for i in [-1,1]: box(i*.168,.2,0,.051,.383,.452,cream)
	part("Craft")
	return actor
