extends RefCounted
## Deterministic pose sampling. Individual timings keep mixed flocks from
## moving in lockstep and let the journal sample the same joints as the island.
# Wingbeats/s, step cadence, forward lean in flight, rest tempo, tail excursion.
const RHYTHM = {
	"night":[2.3,4.2,.72,1.5,.07],"spotted":[4.3,7.2,.33,2.6,.12],
	"turtle":[4.8,7.5,.28,2.3,.14],"magpie":[3.2,6.4,.34,2.2,.23],
	"azure":[3.7,7.7,.32,2.7,.25],"sparrow":[6.5,11.,.35,3.8,.22],
	"light":[5.1,9.,.57,2.9,.16],"red":[5.6,9.2,.58,3.2,.21],
	"crow":[2.8,5.3,.36,1.8,.09],"robin":[5.8,9.9,.43,3.6,.29],
	"bluebird":[5.2,8.5,.47,3.,.19],"swallow":[5.6,10.,.15,3.9,.13],
	"pecker":[4.5,8.1,.85,3.1,.11],"tit":[6.8,11.5,.45,4.1,.24],
	"owl":[2.6,4.4,.72,1.4,.05],"king":[6.7,9.1,.67,3.3,.18],
	"egret":[2.1,3.8,.14,1.6,.05],"wild":[4.7,6.,.17,2.,.13],
	"swan":[1.65,3.7,.12,1.3,.07],"gull":[2.35,5.1,.27,1.9,.11],
	"puffin":[6.1,8.8,.66,2.8,.14],"pelican":[1.72,3.6,.17,1.2,.05],
	"tern":[3.9,8.,.20,2.5,.19]
}
const AIR = ["飞行","跃起捕虫","离巢","暮色归林","衔枝上树","振翅穿林","掠水飞离",
	"空中捕虫","结伴飞越","盘旋","悬停","迎风悬停","俯冲","俯冲捕鱼","无声滑翔",
	"滑翔","掠水","飞离","滑行","衔鱼飞回","衔鱼回巢"]
const SOAR = ["滑翔","盘旋","无声滑翔","滑行","掠水"]
const ESCAPE_SECONDS=8.

# From takeoff to landing the sideways and outward velocities never vanish
# together. The turn at maximum height carries the bird across the sky.
static func escape(remaining:float,heading:float) -> Vector3:
	var u=clampf(1.-remaining/ESCAPE_SECONDS,0.,1.)
	var arc=sin(PI*u)
	return Vector3(2.15*sin(TAU*u),3.55*arc,5.2*arc).rotated(Vector3.UP,heading)

static func circuit(mode:String,phase:float,water:bool,t:float) -> Vector3:
	var u=phase
	if mode in ["悬停","迎风悬停"]:
		# A brief check into the wind between the approach and the return.
		# Keep moving through the turn, with no oscillating heading in place.
		u+=.84*sin(TAU*u)/TAU
	var arc=sin(PI*u)
	var height=(1.25 if water else 2.6)*arc
	if mode.begins_with("俯冲"):
		height=arc*(1.58-1.8*pulse(t,3.5,.43,1.46,2.21))
	return Vector3(2.14*sin(u*TAU),height,1.25*(cos(u*TAU)-1.))

# The rig's bill points along local +Z. Use the displacement of the rendered
# pose so a returning bird, a startled bird and a diving bird all face forward.
static func place(n:Node3D, at:Vector3, airborne:bool, rest_yaw:float, dt:float, initial=false):
	var step=at-n.position
	n.position=at
	var yaw=n.rotation.y
	var bank=0.
	if initial:
		yaw=rest_yaw
	elif airborne:
		if step.x*step.x+step.z*step.z>1e-10:
			var heading=atan2(step.x,step.z)
			var rate=angle_difference(yaw,heading)/maxf(.001,dt)
			bank=clampf(-rate*.11,-.34,.34)
			yaw=heading
	else:
		yaw=lerp_angle(yaw,rest_yaw,1.-exp(-6.*dt))
	n.rotation=Vector3(0.,yaw,lerpf(n.rotation.z,bank,1.-exp(-9.*dt)))

const GROUND = ["啄食","林下拾籽","落地啄食","叼走谷粒","挑选树枝","低头饮水","觅食","衔泥","喂雏"]
const WADING = ["走动","浅水迈步","地面踱步","点头踱步","攀树"]
const HOPS = ["跳枝","翘尾跳步","枝间接力"]
const FISH = ["伸颈叼鱼","伸颈捕鱼","集体捕鱼"]
const CARRY = ["衔枝上树","衔鱼飞回","衔鱼回巢","衔枝"]
const FLOATING = ["漂游","游弋","交颈","幼鸭列队","集体捕鱼","扎水"]

static func pulse(t,period,start,peak,end):
	var p=fposmod(t,period)
	return smoothstep(start,peak,p)*(1.-smoothstep(peak,end,p))

static func around(pivot,basis):
	return Transform3D(basis,pivot-basis*pivot)

static func base(part):
	return part.get_meta("base")

static func pose(n,t,mode,weight=1.):
	var id=n.get_meta("species")
	var rhythm=RHYTHM[id]
	var body=n.get_node("Body")
	var head=n.get_node("Head")
	var tail=n.get_node("Tail")
	var pick=n.get_node("Catch")
	var rest=t*rhythm[3]
	var breath=sin(rest*1.37)*.5+.5
	var scan=pulse(rest,10.,.32,.68,2.9)-pulse(rest,10.,4.4,4.87,7.98)
	var air=weight if mode in AIR else 0.
	var gait=weight*sin(t*rhythm[1]) if mode in WADING else 0.
	var hop=weight*pulse(t,.92,.1,.32,.56) if mode in HOPS else 0.
	var splash=weight*pulse(t,2.4,.17,.55,1.42) if mode in ["浴后抖羽","沙浴","甩水","洗浴"] else 0.
	var sing=weight*pulse(t,1.84,.08,.43,1.11) if mode in ["枝头对鸣","竖冠鸣叫"] else 0.
	var peck=0.
	var lunge=0.
	var tilt=0.
	var yaw=scan*(.42 if id=="owl" else .32)+sin(rest*.56)*.10
	var pitch=.05*sin(rest)+gait*.085
	var roll=.041*sin(rest*.78)
	var bill_open=0.
	var tuck=0.
	var lift=.012*breath+.019*absf(gait)
	var sway=0.
	var reach=0.
	var nod=0.
	var tail_lift=pulse(rest,5.,.17,.41,1.3)*rhythm[4]
	var flight_phase=t*TAU*rhythm[0]
	var amplitude=.85
	var too_big=id=="pelican" and mode=="吃不下"
	var strain=0.
	var awkward=0.
	if too_big:
		# Measure the snack, gape, try a second time and freeze in disbelief.
		var study=pulse(t,6.,.16,.69,1.28)
		var gape=smoothstep(1.08,1.64,t)*(1.-smoothstep(2.84,3.13,t))
		var first=pulse(t,6.,1.46,1.86,2.17)
		var second=smoothstep(2.12,2.41,t)*(1.-smoothstep(2.76,3.06,t))
		strain=first+.97*second
		awkward=smoothstep(3.,3.31,t)*(1.-smoothstep(4.14,4.52,t))
		var tremble=second*sin(39.*t)
		var flinch=pulse(t,6.,2.84,3.11,3.49)
		yaw=.1*study+awkward*(.68-.99*smoothstep(3.69,3.92,t))
		roll=.46*study+.045*tremble-.28*awkward
		pitch=-1.04*gape-.17*flinch+.25*awkward
		bill_open=gape*(1.32+.18*strain-.21*pulse(t,6.,1.85,2.05,2.31)+.033*tremble)
		tilt=.12*strain-.08*flinch
		lunge=.52*strain
		lift+=.13*gape+.034*strain-.059*awkward
		tuck=.36*awkward
		tail_lift+=.17*strain
	if mode in SOAR:
		amplitude=.073+.52*pulse(t,4.3,.35,.83,1.45)
	if mode in ["俯冲","俯冲捕鱼"]:
		var dive=pulse(t,3.5,.42,1.38,2.04)
		tilt+=weight*dive*.98
		amplitude*=1.-.88*dive
	if mode in ["悬停","迎风悬停"]:
		tilt-=weight*.21
		pitch+=weight*.49
	if mode in GROUND:
		peck=weight*(pulse(t,2.18,.1,.44,.80)+pulse(t,2.18,.85,1.07,1.59))
		if mode=="低头饮水":
			peck=weight*pulse(t,3.,.14,.84,1.68)
			pitch-=weight*pulse(t,3.,1.53,2.04,2.77)*.48
		tilt+=peck*.67
		pitch+=peck*.65
		tuck+=peck*.32
		bill_open+=peck*.19
	if mode in ["探身啄果","探头摘果","倒挂取果","探头"]:
		nod=weight*pulse(t,2.,.15,.57,1.27)
		tilt+=nod*.32
		reach+=nod*.066
		pitch+=nod*.16
		bill_open+=nod*.31
	if mode in FISH:
		lunge=weight*pulse(t,3.5,.69,1.05,2.05)
		tilt+=lunge*(.64 if id=="night" else .44)
		pitch+=lunge*.47
		reach+=lunge*.074
		tuck+=lunge*.31
		bill_open+=lunge*.25*(1.-smoothstep(.98,1.12,fposmod(t,3.5)))
	if mode in ["扎水","入水"]:
		lunge=weight*pulse(t,3.5,.39,1.04,2.15)
		tilt+=lunge*1.12
		lift-=lunge*.18
		pitch+=lunge*.39
	if mode in FLOATING:
		lift+=weight*sin(t*2.13)*.029
		roll+=weight*sin(t*2.13-.7)*.083
		tilt+=weight*sin(t*2.13-.44)*.048
	if mode=="交颈": sway=weight*(.33+.17*sin(rest))
	if mode=="点头踱步":
		reach+=gait*.063
		pitch+=gait*.12
	if mode=="攀树":
		tilt-=weight*.21
		lift+=weight*(.035+.044*abs(gait))
	if mode=="敲树":
		var burst=pulse(t,2.,.08,.24,1.21)
		var hit=burst*weight*pow(.5+.5*sin(45.*t),2)
		tilt+=hit*.23
		reach+=hit*.073
		pitch+=hit*.13
		yaw*=1.-.96*weight
	if mode in ["歪头听虫","歪头端详","张望","守望","选址"]:
		roll+=weight*scan*(.25 if mode=="守望" else .49)
		pitch+=weight*.18*absf(scan)
		yaw+=weight*.36*scan
	if mode=="转头":
		yaw+=weight*2.37*(pulse(t,6.6,.2,1.28,3.05)-pulse(t,6.6,3.5,4.68,6.31))
	if mode in ["转身理羽","理羽"]:
		var groom=weight*pulse(t,3.3,.05,.84,3.21)
		yaw+=groom*2.14
		pitch+=groom*(.49+sin(t*14.)*.17)
		roll+=groom*.34
		bill_open+=groom*.12
	if mode in ["并排晒背","缩颈守候","守候","篱笆停栖","屋檐停留"]:
		tuck+=weight*.22
		pitch+=weight*(.18 if mode in ["守候","缩颈守候"] else -.11)
	if mode=="缩颈守候": pitch+=.045*weight
	if mode=="翘尾跳步": tail_lift+=weight*.29
	if mode=="打盹":
		tuck+=weight*.39
		yaw+=1.41*weight
		pitch+=.24*weight
	if mode=="锁定":
		yaw*=.1
		pitch+=.34*weight
		tuck+=.18*weight
	if mode=="洗浴": lift-=.058*weight
	if id=="owl": yaw+=.19*sin(t*1.1)
	if id=="robin": roll+=scan*.13
	if id=="king": pitch+=.16
	if id=="swallow": tail_lift-=.08
	tilt+=air*rhythm[2]-.12*sing+.14*hop
	lift+=.157*hop-.052*splash+.017*air*sin(flight_phase-.72)
	pitch-=air*rhythm[2]*.81+sing*.47
	roll+=sin(t*35.)*.24*splash
	yaw=yaw*(1.-.86*air)+splash*sin(29.*t)*.21
	bill_open+=sing*(.21+.17*sin(36.*t))
	if mode=="屋檐停留": tail_lift-=weight*.16*sin(rest*2.4)
	if mode=="篱笆停栖": pitch+=.19*weight*pulse(t,2.,.12,.32,.72)
	if mode=="停栖" and id=="robin": tail_lift+=.12*breath
	if mode=="幼鸭列队": yaw+=weight*.24*sin(rest*1.4)
	if mode=="振翅穿林": roll+=.16*sin(5.*t)*air
	if mode=="掠水": pitch+=.29*air*pulse(t,2.,.36,.78,1.41)
	if mode=="跃起捕虫" or mode=="空中捕虫":
		bill_open+=air*.4*pulse(t,1.75,.12,.64,.95)
		pitch-=air*.34*pulse(t,1.75,.07,.54,1.13)
	var pivot=body.get_aabb().get_center()
	var lean=Basis(Vector3.RIGHT,tilt)*Basis(Vector3.BACK,.07*gait+.09*air*sin(t*3.)+.16*splash*sin(t*27.))
	var root=around(pivot,lean)
	root.origin.y+=lift-tuck*.225
	if mode in ["倒挂","倒挂取果"]:
		root=Transform3D(Basis(Vector3.BACK,weight*(PI+.11*sin(rest))),Vector3.ZERO)*root
	body.transform=root*base(body)
	tail.transform=root*base(tail)
	tail.basis*=Basis(Vector3.RIGHT,tail_lift+sin(rest*1.9)*.043+air*(.11*sin(flight_phase-.65)-.16))
	tail.basis*=Basis(Vector3.UP,.092*sin(rest*1.17)-.19*gait+.13*air*sin(t*2.9))
	tail.scale.x*=1.+.57*air+.22*hop
	var neck_frame=root
	if n.has_node("Neck"):
		var neck=n.get_node("Neck")
		var nape=n.get_node("Nape")
		var bend=.075*sin(rest)+lunge*.99+air*(1.15 if id=="swan" else 1.41)
		var curl=.095*cos(rest*1.2)+lunge*.44-air*(.18 if id=="swan" else 1.73)
		var arc=Basis(Vector3.RIGHT,bend)*Basis(Vector3.BACK,sway)
		if id!="swan":
			arc=arc.scaled(Vector3(1.,1.-.48*air,1.-.48*air))
		neck_frame=root*around(base(neck).origin,arc)
		neck.transform=neck_frame*base(neck)
		var lower_joint=base(nape).origin
		var tip=neck_frame*lower_joint
		var upper=neck_frame.basis.orthonormalized()*Basis(Vector3.RIGHT,curl)*Basis(Vector3.BACK,-sway*1.29)
		neck_frame=Transform3D(upper,tip-upper*lower_joint)
		nape.transform=neck_frame*base(nape)
		pitch-=.81*(bend+curl)
	head.transform=neck_frame*base(head)
	head.position+=neck_frame.basis*Vector3(0,-tuck*.13-.029*peck,reach)
	head.basis*=Basis(Vector3.UP,yaw)*Basis(Vector3.RIGHT,pitch)*Basis(Vector3.BACK,roll)
	var eyes=head.get_node("Eyes")
	var blink=1.-smoothstep(.013,.083,absf(fposmod(t+rhythm[0]*.31,3.91)-2.11))
	if too_big:
		blink=maxf(pulse(t,6.,3.18,3.27,3.37),pulse(t,6.,3.47,3.56,3.68))
	eyes.scale.y=1.-.94*(maxf(blink,weight) if mode=="打盹" else blink)
	eyes.position.y=eyes.get_meta("line")*(1.-eyes.scale.y)
	var jaw=head.get_node_or_null("Jaw")
	if jaw:
		jaw.rotation.x=bill_open+.038*breath if id=="pelican" else bill_open
	if id=="pelican":
		var drop=n.get_node("Sweat")
		drop.visible=awkward>.01
		if drop.visible:
			drop.position=head.position+Vector3(0,.45-.16*smoothstep(3.29,4.14,t),-.18)
			drop.scale=Vector3.ONE*awkward*1.34
	if head.has_node("Crest"):
		head.get_node("Crest").rotation.x=.28*sing+.07*sin(rest*1.7)
	pick.visible=weight>.34 and (mode in CARRY or (mode in FISH and fposmod(t,3.5)>1.06)
		or (mode in ["探头摘果","倒挂取果","叼走谷粒","衔泥","喂雏"] and fposmod(t,2.18)>.47))
	pick.transform=head.transform*base(head).affine_inverse()*base(pick)
	if pick.visible and jaw:
		# Close the mandibles on the catch, with a small gap at the tip.
		jaw.rotation.x=minf(jaw.rotation.x,.069)
	var open=air
	if mode in ["展翅","扇翅"]: open=weight*smoothstep(.08,.65,fposmod(t,3.5))*(1.-smoothstep(2.86,3.32,fposmod(t,3.5)))
	for side in [-1,1]:
		var foot=n.get_node_or_null("Foot"+str(side))
		if foot:
			var joint=foot.get_meta("hip")
			var stride=side*gait
			var toes=foot.get_node_or_null("Toes")
			if toes:
				var tip=toes.get_meta("joint")
				toes.transform=around(tip,Basis(Vector3.RIGHT,1.22*air+.37*hop+.34*maxf(0.,stride)))
			var long_leg=id in ["egret","night"]
			var step=Basis(Vector3.RIGHT,-stride*.38+air*((1.52 if long_leg else 1.27)-rhythm[2]))
			var fold=.18*maxf(0,stride)+.25*hop+(.03 if long_leg else .43)*air
			step=step.scaled(Vector3(1,maxf(.35,1.-fold),1))
			foot.transform=around(joint,step)*base(foot)
			if air>0. or hop>0. or mode in ["倒挂","倒挂取果"]:
				foot.transform=root*foot.transform
			else:
				# Keep the toes planted under the hips as the breast drops.
				var hip=root*joint
				foot.position+=hip-joint
				foot.scale.y*=maxf(.14,hip.y/joint.y)
				foot.position.y=hip.y-(foot.basis*joint).y
		var wing=n.get_node("Wing"+str(side))
		var arm=n.get_node("Arm"+str(side))
		wing.visible=open<.48
		arm.visible=not wing.visible
		var fluff=splash*(.58+.31*sin(38.*t))+.03*breath+.14*hop+strain*(.25+.11*sin(31.*t))
		if mode in ["并排晒背","晒羽"]: fluff+=.31*weight
		wing.transform=root*base(wing)
		wing.basis=root.basis*Basis(Vector3.UP,-side*(fluff+open*1.45))*base(wing).basis
		if arm.visible:
			var extension=smoothstep(.25,.97,open)
			var beat=sin(flight_phase)*amplitude
			var sweep=1.16*extension+.24+.18*cos(flight_phase)*amplitude
			var flap=.16+beat*.87*extension
			arm.transform=root*base(arm)
			arm.basis=Basis(Vector3.BACK,side*flap+.09*sin(t*2.9)*air)*Basis(Vector3.UP,-side*sweep)
			arm.scale.z=.58+.42*extension
			var wrist=arm.get_node("Wrist")
			var flex=sin(flight_phase-.78)*amplitude
			wrist.basis=Basis(Vector3.UP,side*(.19+.38*maxf(0.,flex)))*Basis(Vector3.RIGHT,-.48*flex)
