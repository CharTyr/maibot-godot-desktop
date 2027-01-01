extends RefCounted
## Owned by the farming save module. Only the resident controller spends or awards items.
const A = preload("almanac.gd")
var data: Dictionary

func _init():
	reset()

func reset():
	data = {"next":1,"starter":false,"stock":{},"houses":{},"history":{},"offers":{},
		"plots":{},"feeders":{},"birds":{},"visits":{},"serial":0,"wait":0.0,"miss":0,
		"baths":{},"nests":{},"expedition":{},"auto_photo":false,"hints":false,"rewards":{},"day":-1}

static func fail(msg):
	return {"ok":false,"reason":msg}

static func door(p):
	var dir = Vector2.DOWN.rotated(-deg_to_rad(p.rot))
	var c = Vector2(p.cx+p.w*.5,p.cz+p.h*.5)
	return Vector2i((c+dir*Vector2(p.w*.5+.5,p.h*.5+.5)).floor())

static func valid_site(tm,id,cell,w,h,rot,ignore=""):
	if id == "farm_ramp":
		for d in [Vector2i.DOWN,Vector2i.RIGHT,Vector2i.UP,Vector2i.LEFT]:
			if tm.is_water_cell(cell.x+d.x,cell.y+d.y): return {"ok":true}
		return fail("浅水坡要紧贴水岸")
	if id not in A.SHEDS: return {"ok":true}
	if posmod(rot,90)!=0: return fail("棚舍需正对格线")
	var n = 0
	for p in tm.placements.values():
		if p.get("item_id")==id and p.id!=ignore: n+=1
	if n>=2: return fail("同类棚舍最多两座")
	var c = door({"cx":cell.x,"cz":cell.y,"w":w,"h":h,"rot":rot})
	# A move can put the new doorstep inside the shed's old footprint.
	var old_shed = ignore!="" and tm.get_placement_at(c.x,c.y).get("id")==ignore
	var clear = tm.get_walkable_land(c.x,c.y) or (old_shed and not tm.is_runtime_blocked_cell(c.x,c.y) and not tm.is_water_cell(c.x,c.y))
	if not clear or tm.walk_height(c.x,c.y)!=tm.walk_height(cell.x,cell.y):
		return fail("门前请留一格平地")
	return {"ok":true}

func house(pid,type):
	if not data.houses.has(pid):
		data.houses[pid] = {"id":pid,"type":type,"expanded":false,"basket":false,"silo":false,
			"mode":0,"range":4,"recall":-1,"dirty":0,"feed":0,"reserve":0,"turn":0,
			"feather":"","birth":{},"last":-1,"bounds":[]}
	return data.houses[pid]

func busy(pid):
	var h = data.houses.get(pid,{})
	return (not h.is_empty() and (used(h)>0 or h.feed+h.reserve>0 or h.feather!="")) or data.feeders.get(pid,0)>0

func sync(tm):
	for key in ["houses","plots","feeders","baths","nests"]:
		for pid in data[key].keys():
			if not tm.placements.has(pid) and not busy(pid): data[key].erase(pid)

func residents(h):
	var arr = []
	for a in data.stock.values():
		if a.home==h.id: arr.append(a)
	return arr

func capacity(h):
	return (4 if h.type=="farm_coop" else 3)*(2 if h.expanded else 1)

func used(h):
	return residents(h).size()+int(not h.birth.is_empty())

func food(h):
	return "farm_grain" if h.type=="farm_coop" else "farm_hay"

func adult(a):
	return a.age>=A.STOCK[a.kind][5]

func ration(a):
	return 2 if a.kind=="cow" and adult(a) else 1

func product(a):
	if a.kind=="sheep": return "farm_wool"+str(int(a.coat))
	return A.STOCK[a.kind][6] if a.female else ""

func candidate(kind,seed_value,female=true,young=false,source="购入"):
	var rng = RandomNumberGenerator.new()
	rng.seed = seed_value
	var r = rng.randi_range(1,100)
	var coat = 0 if r<=75 else (1 if r<=97 else 2)
	return {"id":"","kind":kind,"female":female,"age":0 if young else A.STOCK[kind][5],
		"coat":coat,"genes":[coat,rng.randi_range(0,2)],"pattern":rng.randi_range(0,2),
		"spots":rng.randi_range(0,999),"trait":rng.randi_range(0,4),"likes":rng.randi_range(0,3),
		"source":source,"parents":[],"home":"","name":"","fed":-1,"partial":0,"last":-1,"progress":0,
		"ready":false,"gift":false,"collected":0,"protect":0,"cool":-1,"born":-1}

func offers(seed_value,day,h):
	var arr = []
	var kinds = ["hen","duck"] if h.type=="farm_coop" else ["cow","sheep"]
	for kind in kinds:
		var fixed = candidate(kind,hash([seed_value,day,kind]))
		fixed.coat=0
		fixed.genes[0]=0
		arr.append(fixed)
	for i in 2:
		var key = str(day)+h.type+str(i)
		if data.offers.has(key): continue
		var s = hash([seed_value,key])
		var a = candidate(kinds[s%2],s,s%3==0,s%5==0)
		a.offer=key
		arr.append(a)
	return arr

func external(kind,index):
	var a = candidate(kind,hash([kind,index]),false,false,"外来种源")
	a.id="stud_"+kind+str(index)
	a.coat=index
	a.genes=[index,index]
	a.name=["阿松","枫糖","星夜"][index]
	return a

func allocate(a,h):
	a.id="animal_"+str(int(data.next))
	data.next+=1
	a.home=h.id
	a.name=A.STOCK[a.kind][0]+str(int(data.next)-1)
	return a

func adopt(h,offer,free,wallet):
	if h.type!=A.STOCK[offer.kind][1] or used(h)>=capacity(h): return fail("没有合适的空床位")
	if free and (data.starter or h.type!="farm_coop" or not offer.female or not adult(offer) or offer.has("offer")): return fail("入住礼已领取或不适用")
	if data.offers.has(offer.get("offer","")): return fail("这只已被领走")
	if not free and not wallet.spend_pocket_bells(A.STOCK[offer.kind][2]): return fail("随身的钱不够")
	var a = allocate(offer.duplicate(true),h)
	if free:
		a.gift=true
		a.source="领养"
		h.reserve+=3
		data.starter=true
	if a.has("offer"): data.offers[a.offer]=true
	data.stock[a.id]=a
	return {"ok":true,"animal":a.id}

func distribute(h,day):
	var list = residents(h)
	if list.is_empty(): return 0
	var count = 0
	var start = int(h.turn)%list.size()
	for grown in [false,true]:
		for i in list.size():
			var a = list[(i+start)%list.size()]
			var need = ration(a)-a.partial
			if adult(a)!=grown or a.fed>=day or h.feed<need: continue
			h.feed-=need
			a.fed=day
			a.partial=0
			h.turn=(i+start+1)%list.size()
			count+=1
	return count

func demand(h,day):
	var amount = 0
	for a in residents(h):
		if a.fed<day: amount+=ration(a)-a.partial
	return amount

func settle(day):
	if data.day>=day: return
	data.day=day
	for offer in data.offers.keys():
		if not str(offer).begins_with(str(int(day))+"farm_"): data.offers.erase(offer)
	for h in data.houses.values():
		var ate = false
		for a in residents(h):
			a.partial=0
			if a.fed<0 or a.fed>=day or a.last>=a.fed: continue
			ate=true
			a.last=a.fed
			var v = A.STOCK[a.kind]
			if not adult(a):
				a.age+=1
				continue
			if a.ready or product(a)=="" or (a.kind=="cow" and h.birth.get("mother")==a.id): continue
			a.progress+=1
			if a.progress>=v[3]:
				a.progress=0
				if h.birth.get("mother")==a.id and h.birth.due<0:
					h.birth.due=a.fed+1+v[4]
				else: a.ready=true
			if h.type=="farm_coop" and h.feather=="" and hash([a.id,int(a.last)])%3==0:
				h.feather="farm_down" if a.coat==0 else "farm_plume"
		if ate and h.last<day:
			h.last=day
			h.dirty=mini(3,h.dirty+1)

func ancestry(a):
	var seen = {}
	var q = [[a.id,0]]
	while not q.is_empty():
		var pair = q.pop_front()
		if seen.has(pair[0]): continue
		seen[pair[0]]=pair[1]
		var rel = data.stock.get(pair[0],data.history.get(pair[0],{}))
		for parent in rel.get("parents",[]): q.append([parent,pair[1]+1])
	return seen

func related(a,b):
	var x = ancestry(a)
	var y = ancestry(b)
	if x.has(b.id) or y.has(a.id): return true
	for id in x:
		if x[id]<=2 and y.get(id,9)<=2: return true
	return false

func expecting(id):
	for h in data.houses.values():
		if h.birth.get("mother")==id or h.birth.get("father")==id: return true
	return false

func breed(h,m,f,day,wallet):
	if not h.birth.is_empty() or used(h)>=capacity(h): return fail("育幼栏或床位不足")
	if m.home!=h.id or not m.female or f.female or f.kind!=m.kind or not adult(f) or not adult(m): return fail("需同种成年雌雄")
	if expecting(f.id) or related(m,f): return fail("亲缘太近或正在繁育")
	if day<m.cool or day<f.cool: return fail("还没到下次配对日")
	var poultry = h.type=="farm_coop"
	if poultry and (not h.basket or m.ready or m.gift): return fail("请先安装孵化篮并收走积蛋")
	var cost = A.STOCK[m.kind][2]/4 if f.source=="外来种源" else 0
	if cost>0 and not wallet.spend_pocket_bells(cost): return fail("随身的钱不够")
	var s = hash([m.id,f.id,int(data.next),day,int(m.spots)])
	var child = allocate(candidate(m.kind,s,s%2==0,true,"出生"),h)
	child.parents=[m.id,f.id]
	child.genes=[m.genes[(s>>1)%2],f.genes[(s>>2)%2]]
	child.coat=child.genes[(s>>3)%2]
	child.pattern=(m if s&16 else f).pattern
	if s&32: child.trait=(m if s&64 else f).trait
	if cost: data.history[f.id]=f.duplicate(true)
	h.birth={"mother":m.id,"father":f.id,"child":child,"due":-1 if poultry else day+A.STOCK[m.kind][4]}
	return {"ok":true}

func welcome(h,day):
	var b = h.birth
	if b.is_empty() or b.due<0 or day<b.due: return fail("还没到迎接日")
	var a = b.child
	a.born=day
	data.stock[a.id]=a
	for id in a.parents:
		if data.stock.has(id): data.stock[id].cool=day+A.STOCK[a.kind][4]
	h.birth={}
	return {"ok":true,"animal":a.id}

func move(a,dest):
	if expecting(a.id): return fail("请等新成员出生")
	if dest.is_empty():
		if not adult(a): return fail("幼体还没独立")
		data.history[a.id]=a.duplicate(true)
		data.stock.erase(a.id)
	elif dest.type!=A.STOCK[a.kind][1] or used(dest)>=capacity(dest):
		return fail("没有合适的床位")
	else: a.home=dest.id
	return {"ok":true}

func journey(index):
	if data.expedition.get("index",-1)!=index:
		data.expedition={"index":index,"visits":{},"wait":0.,"miss":0,"serial":0}
	return data.expedition

func discover(mark,day,path=""):
	var id = mark.kind
	var fresh = not data.birds.has(id)
	if fresh:
		data.birds[id]={"day":day,"first":mark.duplicate(true),"method":"点选" if path=="" else "照片指认","photos":{},"actions":{},"cover":""}
	var book = data.birds[id]
	if path!="":
		book.photos[path]=mark.duplicate(true)
		if book.cover=="": book.cover=path
		book.actions[mark.action]=true
	return {"ok":true,"fresh":fresh}

static func decode(v):
	if v is float and is_finite(v) and v==floor(v) and absf(v)<9007199254740992.0: return int(v)
	if v is Dictionary:
		for key in v: v[key]=decode(v[key])
	if v is Array:
		for i in v.size(): v[i]=decode(v[i])
	return v

func restore(raw):
	reset()
	if not raw is Dictionary: return false
	for key in data:
		var v = raw.get(key,data[key])
		if typeof(v)!=typeof(data[key]) and not (typeof(data[key]) in [TYPE_FLOAT,TYPE_INT] and typeof(v) in [TYPE_FLOAT,TYPE_INT] and is_finite(v) and (typeof(data[key])==TYPE_FLOAT or v==floor(v))): return false
	data.merge(decode(raw.duplicate(true)),true)
	if not valid():
		reset()
		return false
	return true

static func shape(d,template):
	if not d is Dictionary: return false
	for key in template:
		if not d.has(key): return false
		if template[key] is int:
			if not (d[key] is int or d[key] is float) or not is_finite(d[key]) or floor(d[key])!=d[key]: return false
		elif typeof(d[key])!=typeof(template[key]): return false
	return true

func valid_animal(a):
	if not shape(a,candidate("hen",1)) or not A.STOCK.has(a.kind) or a.id=="": return false
	if a.genes.size()!=2 or a.coat<0 or a.coat>2 or a.trait<0 or a.trait>4 or a.likes<0 or a.likes>3: return false
	if a.parents.size() not in [0,2] or a.spots<0 or a.spots>999 or a.pattern not in [0,1,2] or a.name.length()>10: return false
	if a.has("keepsake") and (not a.keepsake is String or a.keepsake.length()>131072): return false
	if a.has("farewell") and not a.farewell is int: return false
	for parent in a.parents:
		if not parent is String or parent==a.id or (not data.stock.has(parent) and not data.history.has(parent)): return false
	for g in a.genes:
		if g not in [0,1,2]: return false
	return a.age>=0 and a.age<=A.STOCK[a.kind][5] and a.protect in [0,1,2] and a.partial>=0 and a.partial<ration(a) and a.progress>=0 and a.progress<A.STOCK[a.kind][3]

func valid(tm=null):
	if data.next<1 or data.stock.size()>28 or data.visits.size()>3 or data.serial<0 or data.miss<0: return false
	for q in [data.plots,data.feeders]:
		for uid in q:
			if not uid is String or not q[uid] is int or q[uid]<0: return false
	for uid in data.feeders:
		if data.feeders[uid]>1: return false
		if tm!=null and tm.placements.get(uid,{}).get("item_id")!="farm_feeder": return false
	for id in data.stock:
		var a = data.stock[id]
		if not valid_animal(a) or a.id!=id or not data.houses.has(a.home): return false
	for id in data.history:
		if not valid_animal(data.history[id]) or data.stock.has(id) or data.history[id].id!=id: return false
	for pid in data.houses:
		var h = data.houses[pid]
		if not shape(h,{"id":"","type":"","expanded":false,"basket":false,"silo":false,"mode":0,"range":0,"recall":0,"dirty":0,"feed":0,"reserve":0,"turn":0,"feather":"","birth":{},"last":0}): return false
		if h.type not in A.SHEDS or h.id!=pid or h.mode not in [0,1,2] or h.dirty not in [0,1,2,3] or h.feed<0 or h.reserve<0 or used(h)>capacity(h): return false
		if not h.get("bounds",[]) is Array or h.get("bounds",[]).size() not in [0,4]: return false
		for edge in h.get("bounds",[]):
			if not edge is int or edge<0 or edge>8: return false
		if h.range not in [2,4,6,8] or h.feather not in ["","farm_down","farm_plume"]: return false
		if tm!=null and busy(pid) and tm.placements.get(pid,{}).get("item_id")!=h.type: return false
		for a in residents(h):
			if A.STOCK[a.kind][1]!=h.type: return false
		if not h.birth.is_empty():
			var b = h.birth
			if not shape(b,{"child":{},"mother":"","father":"","due":0}) or not valid_animal(b.child) or not data.stock.has(b.mother) or data.stock.has(b.child.id) or b.child.home!=pid: return false
			if b.child.parents!=[b.mother,b.father] or data.stock[b.mother].home!=pid or b.child.kind!=data.stock[b.mother].kind: return false
	for id in data.birds:
		if not A.BIRDS.has(id) or not shape(data.birds[id],{"day":0,"first":{},"method":"","photos":{},"actions":{},"cover":""}): return false
		var book=data.birds[id]
		if not book.first.get("place") is String: return false
		for photo in book.photos:
			if not photo is String or not shape(book.photos[photo],{"date":"","time":"","action":""}): return false
	for key in ["baths","nests"]:
		for pid in data[key]:
			var record=data[key][pid]
			if not pid is String or not record is Dictionary: return false
			if key=="baths":
				if not shape(record,{"rain":0}): return false
			elif not shape(record,{"kind":"","stage":0,"day":0}) or not A.BIRDS.has(record.kind) or record.stage<0 or record.stage>3: return false
	if not data.expedition.is_empty():
		if not shape(data.expedition,{"index":0,"visits":{},"miss":0,"serial":0}) or typeof(data.expedition.get("wait")) not in [TYPE_FLOAT,TYPE_INT]: return false
		if not valid_visits(data.expedition.visits): return false
	return valid_visits(data.visits)

static func valid_visits(visits):
	if visits.size()>3: return false
	for uid in visits:
		var v=visits[uid]
		if not uid is String or not uid.is_valid_int() or not shape(v,{"pos":[],"kind":"","place":"","pid":"","item":"","near":false,"ate":false,"auto":false,"wet":false,"action":""}): return false
		if not A.BIRDS.has(v.kind) or not A.PLACES.has(v.place) or v.pos.size()!=3: return false
		for val in v.pos+[v.get("age"),v.get("length"),v.get("flush")]:
			if typeof(val) not in [TYPE_FLOAT,TYPE_INT] or not is_finite(val): return false
		for flag in ["branch","tried_meal"]:
			if v.has(flag) and not v[flag] is bool: return false
		for key in ["last_distance","elapsed","peck","carry","escape_yaw"]:
			if v.has(key) and (typeof(v[key]) not in [TYPE_FLOAT,TYPE_INT] or not is_finite(v[key])): return false
		if v.get("extra",0) not in [0,1] or not v.get("intent","") is String or not v.get("target_pid","") is String: return false
		if v.has("feature") and not v.feature is String: return false
		if v.has("target") and (not v.target is Array or v.target.size()!=3): return false
		for num in v.get("target",[]):
			if typeof(num) not in [TYPE_FLOAT,TYPE_INT] or not is_finite(num): return false
		if v.length<0 or v.length>121. or v.age<0: return false
	return true
