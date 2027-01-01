extends RefCounted
## Decisions are pure functions of visit age and the actual site. Only a completed
## visit to the feeding dish or nest changes its persistent state.
const A=preload("almanac.gd")
const S=preload("sculpt.gd")
const NEST=["选址","衔枝","喂雏","离巢"]
const BOX_BIRDS=["tit","sparrow","bluebird","robin"]
const TABLE_BIRDS=["sparrow","spotted","turtle","robin","tit"]
const FRUIT=["light","red","azure"]
const FAMILY=["交颈","集体捕鱼","并排晒背","结伴飞越","幼鸭列队","枝头对鸣"]
const GROUND=["林下拾籽","地面踱步","挑选树枝","落地啄食","沙浴"]

static func rain(s,pid,day):
	s.baths[pid]={"rain":day}

static func full(s,pid,day):
	return s.get("baths",{}).get(pid,{}).get("rain",day-3)>=day-1

static func nest(s,pid,kind,day):
	var state=s.nests.get(pid,{})
	if state.is_empty():
		state={"stage":0,"kind":kind,"day":day}
	elif day>state.day:
		state={"stage":(state.stage+1)%4,"kind":kind,"day":day}
	s.nests[pid]=state
	return NEST[state.stage]

static func activity(s,v,day,hour,raining,available,timing=null):
	var t=v.age
	var feature=v.get("feature","")
	var pair=available>0
	var at_table=v.item=="farm_feeder"
	var eligible=not v.near and v.flush<=0. and v.length-t>2.
	if at_table and not v.ate and s.feeders.get(v.pid,0)>0 and eligible and t>3.:
		if not v.has("peck"): v.peck=t
		if t-v.peck<1.12: return "啄食"
		s.feeders.erase(v.pid)
		v.ate=true
		v.carry=t
	elif not v.ate: v.erase("peck")
	if at_table and v.ate and t-v.get("carry",0.)<3.2: return "叼走谷粒"
	if v.item=="farm_box" and t>2. and eligible:
		var stage=nest(s,v.pid,v.kind,day)
		if fmod(t,20.)<12. and (pair or stage not in ["喂雏","离巢"]):
			if timing!=null: timing.remaining=12.-fmod(t,20.)
			return stage
	if v.item=="farm_bath" and full(s,v.pid,day):
		var bath=fmod(t,25.)
		if bath<5.: return "低头饮水"
		if bath<9.: return "洗浴"
		if bath<12.: return "浴后抖羽"
		if bath<17. and not raining: return "晒羽"
	if v.wet and t<6.: return "浴后抖羽"
	if v.kind=="night" and hour>=5.5 and hour<16.: return "打盹" if fmod(t,17.)<10. else "缩颈守候"
	# Irregular pauses and activity lengths stay identical across scene reloads.
	var seed_value=absi(hash([v.kind,v.pos,v.length]))
	var pause=1.3+(seed_value%13)*.13
	var work=4.3+((seed_value>>4)%20)*.12
	var cycle=pause+work
	var elapsed=maxf(0.,t-2.)
	var phase=fmod(elapsed,cycle)
	if timing!=null: timing.remaining=cycle-phase
	var index=floori(elapsed/cycle)
	var actions=A.BIRDS[v.kind][4].split(" ")
	var mode=actions[(index+(0 if v.kind=="magpie" else seed_value%3))%3]
	if phase<pause:
		if mode in ["俯冲","俯冲捕鱼","掠水","伸颈叼鱼","伸颈捕鱼"]: return "锁定"
		return ["停栖","张望","理羽","探头"][(index+seed_value)%4]
	if mode in FAMILY and not pair: return "晒羽" if mode=="并排晒背" else "张望"
	if mode=="并排晒背" and (raining or hour<6. or hour>18.): return "理羽"
	if mode=="叼走谷粒" and feature!="grain": return "啄食"
	if mode=="篱笆停栖" and feature not in ["fence","farm_feeder"]: return "停栖"
	if mode=="沙浴" and (raining or feature not in ["ground","sand"]): return "理羽"
	if mode=="浴后抖羽" and not (v.wet or raining): return "理羽"
	if mode in ["探头摘果","探身啄果","倒挂取果"] and feature not in ["fruit","bush"]: return "跳枝"
	if mode=="屋檐停留" and feature!="eave": return "停栖"
	if mode=="掠水" and not v.has("target"): return "空中捕虫"
	if mode in ["挑选树枝","衔枝上树"] and not v.has("target"): return "翘尾跳步"
	if mode=="暮色归林" and hour<15.: return "理羽"
	return mode

static func transit(v,mode,base,span=4.2):
	if not v.has("target"): return Vector3.ZERO
	var pt=v.target
	var delta=Vector3(pt[0],pt[1],pt[2])-base
	var u=v.get("elapsed",0.)
	if mode in ["挑选树枝","衔枝上树"]:
		var a=smoothstep(0.,1.37,u)
		return delta*(a if mode=="挑选树枝" else 1.-a)+Vector3.UP*sin(PI*a)*.42
	if mode=="掠水":
		# Approach and leave on opposite sides of the flight line. The apex
		# passes exactly through the selected water cell at full lateral speed.
		var phase=TAU*clampf(u/span,0.,1.)
		var side=Vector3(delta.z,0.,-delta.x)
		var reach=.5-.5*cos(phase)
		var arc=delta*reach+side.normalized()*minf(1.8,side.length()*.35)*sin(phase)
		arc.y=delta.y*smoothstep(0.,.87,reach)+.12*reach
		return arc
	if mode in ["跳枝","枝间接力","探身啄果","倒挂取果","探头摘果"]:
		var a=smoothstep(0.,.99,u)*(1.-smoothstep(3.,4.26,u))
		return delta*a+Vector3.UP*absf(sin(PI*a))*.52
	return Vector3.ZERO

static func fixture(node,s,id,pid,day,cat):
	var amount=0
	match id:
		"farm_bath": amount=int(full(s,pid,day))
		"farm_feeder": amount=s.feeders.get(pid,0)
		"farm_box": amount=s.nests.get(pid,{}).get("stage",0)
	if node.get_meta("bird_stage",-1)==amount: return
	node.set_meta("bird_stage",amount)
	var old=node.get_node_or_null("BirdSupplies")
	if old: old.free()
	if amount==0: return
	var model=S.new().prop(cat,{"farm_box":"twig_nest","farm_bath":"rain_pool","farm_feeder":"loose_grain"}[id])
	model.name="BirdSupplies"
	node.add_child(model)
	model.position=Vector3(0,1.78,.58) if id=="farm_box" else Vector3.UP*(1.53 if id=="farm_feeder" else 1.124)
