extends RefCounted
const A=preload("almanac.gd")
const R=preload("ranch.gd")
const Food=preload("res://scripts/isle/activities/isle_food_ecology.gd")

static func deliver(k,id,qty=1,auto=false):
	if id=="" or qty<=0: return R.fail("暂无产出")
	var md=Food.make_fresh_meta(id,qty,k.db) if Food.is_perishable(id,k.db) else {}
	if auto:
		var home=k.home
		if Food.is_perishable(id,k.db) and home.has_placed_fridge(k.db,k.tile_map) and home.get_fridge_used_count()+home.calc_fridge_slots_needed(id,qty,"",md,k.db)<=home.FRIDGE_CAPACITY:
			home._append_or_merge_fridge(id,qty,-1,"",md,k.db)
			return {"ok":true}
		if home.get_storage_used_count()+home.calc_storage_slots_needed(id,qty,"",md,k.db)<=home.get_storage_capacity():
			home._append_or_merge_storage(id,qty,-1,"",md,k.db)
			return {"ok":true}
		return R.fail("仓库没有空位")
	if not k.pockets.can_add(id,qty,"",md): return R.fail("口袋满了，物品留在原处")
	return k.pockets.add_item(id,qty,-1,"",md)

static func take(k,id,q):
	if q<=0 or k.pockets.count_unlocked_item(id)<q: return false
	return k.pockets.consume_items({id:q},k.pockets.get_protected_slot_set(),true).ok

static func complete_set(s,id):
	if not A.BIRDS.has(id): return false
	var actions=s.birds.get(id,{}).get("actions",{})
	for label in A.BIRDS[id][4].split(" "):
		if not actions.has(label): return false
	return true

static func apply(k,op,pid="",aid="",value=null,auto=false):
	var r=k.farming.ranch
	var s=r.data
	var day=maxi(k.clock.get_current_day_key(),k.clock.high_water_day_key)
	if k.is_visiting_home() or k.is_away_from_main_island() or k.tile_map.write_fence: return R.fail("请回到自己的家园")
	var p=k.tile_map.placements.get(pid,{})
	var a=s.stock.get(aid,{})
	if auto and op not in ["feed","clean","collect","recall","release"]: return R.fail("需要你决定")
	match op:
		"buy":
			if not A.GOODS.has(value) or value not in ["farm_grain","farm_hay","farm_salt"]: return R.fail("无此商品")
			if not k.wallet.spend_pocket_bells(A.GOODS[value][2]*3): return R.fail("随身的钱不够")
			return deliver(k,value,3)
		"bird_food","refund":
			if p.get("item_id")!="farm_feeder": return R.fail("需要喂鸟台")
			if op=="refund":
				if s.feeders.get(pid,0)<=0: return R.fail("食台空了")
				s.feeders.erase(pid)
				return deliver(k,"farm_grain")
			if s.feeders.get(pid,0)>0 or not take(k,"farm_grain",1): return R.fail("检查食台和谷粒")
			s.feeders[pid]=1
			return {"ok":true}
		"mow":
			if p.get("item_id")!="farm_grass" or k.clock.get_season_id()=="winter" or s.plots.get(pid,0)>day: return R.fail("牧草还没长好")
			s.plots[pid]=day+2
			return deliver(k,"farm_hay")
		"hints","auto_photo":
			s[op]=not s[op]
			return {"ok":true}
		"reward":
			if s.rewards.has(value): return R.fail("已经领取")
			var count=s.birds.size()
			if value=="stamp" and count>0: k.wallet.add_miles(100)
			elif (value=="frame" and count>0) or (value=="print" and count>=3) or (value.begins_with("carving_") and complete_set(s,value.trim_prefix("carving_"))):
				k.diy.learn_recipe("diy_farm_"+value,k.nook_miles)
			else: return R.fail("还没达成")
			s.rewards[value]=true
			return {"ok":true}
	if p.get("item_id") not in A.SHEDS: return R.fail("棚舍已移动")
	var h=r.house(pid,p.item_id)
	if aid!="" and (a.is_empty() or a.home!=pid): return R.fail("动物已经转舍")
	if op=="collect" and a.is_empty(): return R.fail("找不到动物")
	if auto and (h.mode==0 or (op=="collect" and (h.mode!=2 or a.protect==1 or (a.protect==2 and a.collected==0)))): return R.fail("留给玩家")
	match op:
		"adopt","purchase":
			var c=R.door(p)
			if not k.tile_map.get_walkable_land(c.x,c.y): return R.fail("请先疏通舍门")
			var options=r.offers(k.session.world_seed,day,h)
			for offer in options:
				if offer==value: return r.adopt(h,offer,op=="adopt",k.wallet)
			return R.fail("今天的供应有变")
		"rename":
			var label=String(value).strip_edges().left(10)
			if label=="": return R.fail("请填写名字")
			a.name=label
		"rehome":
			if a.gift or a.ready: return R.fail("先收下产出吧")
			var moved=r.move(a,{})
			if moved.ok:
				s.history[aid].farewell=day
				if value is String and value.length()<131072: s.history[aid].keepsake=value
			return moved
		"move":
			if not s.houses.has(value) or not k.tile_map.placements.has(value): return R.fail("需要另一座同类棚舍")
			var door=R.door(k.tile_map.placements[value])
			if not k.tile_map.get_walkable_land(door.x,door.y): return R.fail("请先疏通舍门")
			return r.move(a,s.houses[value])
		"pair":
			var f=s.stock.get(value,{}) if value is String else r.external(a.kind,value)
			if f.is_empty(): return R.fail("找不到种源")
			return r.breed(h,a,f,day,k.wallet)
		"birth": return r.welcome(h,day)
		"mode": h.mode=(int(h.mode)+1)%3
		"range":
			h.range=2+int(h.range)%8
			h.bounds=[]
		"bounds":
			if not value is Array or value.size()!=4: return R.fail("无效范围")
			for edge in value:
				if not edge is int or edge<0 or edge>8: return R.fail("超出活动范围")
			h.bounds=value.duplicate()
		"protect": a.protect=(int(a.protect)+1)%3
		"recall": h.recall=day
		"release": h.recall=-1
		"expanded","basket","silo":
			if h[op]: return R.fail("已经安装")
			if not k.wallet.spend_pocket_bells({"expanded":1800,"basket":500,"silo":800}[op]): return R.fail("随身的钱不够")
			h[op]=true
		"reserve":
			if not take(k,r.food(h),3): return R.fail("需要 3 份未锁定的饲料")
			h.reserve+=3
		"withdraw":
			var res=deliver(k,r.food(h),h.reserve+h.feed)
			if res.ok:
				h.reserve=0
				h.feed=0
			return res
		"feed","fill":
			var limit=0
			for b in r.residents(h): limit+=r.ration(b)*3
			var want=limit if op=="fill" else r.demand(h,day)
			var qty=mini(maxi(0,want-h.feed),h.reserve+(0 if auto else k.pockets.count_unlocked_item(r.food(h))))
			var stored=mini(qty,h.reserve)
			if qty>stored and not take(k,r.food(h),qty-stored): return R.fail("饲料不足")
			h.reserve-=stored
			h.feed+=qty
			var fed=r.distribute(h,day)
			if fed==0 and qty==0: return R.fail("已吃饱或没有足够饲料")
		"clean":
			if h.dirty==0: return R.fail("环境已经干净")
			if h.dirty==3:
				var res=deliver(k,"compost_mulch",1,auto)
				if not res.ok: return res
			h.dirty=0
		"feather":
			var res=deliver(k,h.feather)
			if res.ok: h.feather=""
			return res
		"collect":
			if not a.ready and not a.gift: return R.fail("还没有产出")
			var res=deliver(k,r.product(a),1,auto)
			if not res.ok: return res
			if a.gift: a.gift=false
			else: a.ready=false
			a.collected+=1
		"pet","brush": pass
		_: return R.fail("未知操作")
	return {"ok":true}
