extends RefCounted

# Stable keys are also used by saved visits and photo sidecars.
const STOCK = {
	"hen":["鸡","farm_coop",800,1,2,3,"farm_egg",["雪白","赤褐","乌金"]],
	"duck":["鸭","farm_coop",1200,2,3,4,"farm_duck_egg",["野斑","奶白","青灰"]],
	"cow":["牛","farm_barn",4800,1,5,6,"farm_milk",["黑白","棕白","金白"]],
	"sheep":["羊","farm_barn",3200,3,4,5,"farm_wool",["奶白","棕褐","炭灰"]]
}
const TRAITS = ["好奇","胆小","爱跟群","活泼","悠闲"]
const LIKES = ["晒太阳","树荫","水边","门廊"]
const MODES = ["自己来","帮忙照看","帮忙收获"]
const CLEAN = ["干净","干净","有些杂乱","待清扫"]
const RESERVE = ["可以代收","留给我收","首次留给我"]
const SHEDS = ["farm_coop","farm_barn"]
# Habitat, hours, field mark, photographable behaviour, back, breast, cap, wing.
const BIRDS = {
	"night":["夜鹭","岸","黄昏和夜间，白天偶尔休息","黑冠黑背，红眼，白色披羽","缩颈守候 伸颈叼鱼 掠水飞离","outline","wall_cream","outline","stone_slate"],
	"spotted":["珠颈斑鸠","院","早晚","粉胸，颈侧一圈白珠","点头踱步 并排晒背 低头饮水","stone_warm","wall_blush","stone_warm","wood_cedar"],
	"turtle":["山斑鸠","林","白天","翼上鳞纹，颈侧黑白短条","林下拾籽 转身理羽 振翅穿林","wood_cedar","skin_tan","stone_field","wood_dark"],
	"magpie":["喜鹊","林","白天","白肩黑背，长尾","翘尾跳步 挑选树枝 衔枝上树","outline","wall_cream","outline","fabric_navy"],
	"azure":["灰喜鹊","果","早晚","黑帽灰身，浅蓝长尾","枝间接力 探头摘果 结伴飞越","stone_field","wall_cream","outline","sky_water"],
	"sparrow":["麻雀","院","白天","栗色头顶，脸颊黑斑","篱笆停栖 叼走谷粒 沙浴","wood_dark","wall_cream","roof_terracotta","wood_cedar"],
	"light":["白头鹎","果","清晨至午后","眼后白斑连到后枕，黑色须纹","枝头对鸣 探身啄果 浴后抖羽","grass_bounce","wall_cream","outline","roof_moss_green"],
	"red":["红耳鹎","果","白天","尖冠白脸，耳后红斑","竖冠鸣叫 倒挂取果 跃起捕虫","wood_dark","wall_cream","outline","wood_cedar"],
	"crow":["乌鸦","林","早晚","粗喙，宽大的蓝黑翅","歪头端详 地面踱步 暮色归林","outline","iron_dark","outline","outline"],
	"robin":["知更鸟","院","白天","橙红脸颊和胸脯","停栖 歪头听虫 落地啄食","wood_dark","roof_terracotta","wood_cedar","wood_dark"],
	"bluebird":["蓝鸟","林","白天","蓝背，胸前一抹橙红","理羽 展翅 空中捕虫","wall_sky","roof_terracotta","fabric_navy","wall_sky"],
	"swallow":["燕子","院","白天","剪刀尾和红喉","屋檐停留 衔泥 掠水","fabric_navy","wall_cream","iron_dark","outline"],
	"pecker":["啄木鸟","林","白天","红顶，黑白翅","攀树 敲树 滑翔","outline","wall_cream","roof_berry_red","outline"],
	"tit":["山雀","林","白天","白脸黄腹","探头 倒挂 跳枝","roof_moss_green","roof_honey_thatch","outline","roof_slate_blue"],
	"owl":["猫头鹰","林","夜间","圆脸，金色大眼","守望 转头 无声滑翔","wood_dark","wall_butter","wood_cedar","wood_dark"],
	"king":["翠鸟","岸","白天","翠蓝背和长喙","守候 俯冲捕鱼 衔鱼飞回","fabric_teal","roof_terracotta","fabric_teal","window_day"],
	"egret":["白鹭","岸","白天","白羽，细颈和长腿","浅水迈步 伸颈捕鱼 飞离","wall_cream","wall_cream","wall_cream","fabric_cream"],
	"wild":["野鸭","湖","白天","绿头黄嘴，白颈圈","漂游 扎水 幼鸭列队","stone_field","wood_cedar","fabric_teal","stone_warm"],
	"swan":["天鹅","湖","白天","雪白长颈，橙喙","游弋 交颈 展翅","fabric_cream","wall_cream","wall_cream","fabric_cream"],
	"gull":["海鸥","海","白天","银灰翅黑翼尖","迎风悬停 觅食 盘旋","stone_field","wall_cream","wall_cream","stone_field"],
	"puffin":["海鹦","海","白天","三色厚喙","张望 衔鱼回巢 扇翅","outline","wall_cream","outline","outline"],
	"pelican":["鹈鹕","海","白天","硕大喉囊","漂游 集体捕鱼 滑行","fabric_cream","wall_cream","wall_cream","stone_field"],
	"tern":["燕鸥","海","白天","黑帽红嘴，叉状尾","悬停 俯冲 入水","stone_field","wall_cream","outline","stone_field"]
}
const PLACES = {"院":"庭院和屋檐","果":"果树和灌木","林":"林缘树梢","岸":"池岸浅滩","湖":"淡水湖面","海":"海滩和海面"}
const STRUCTURES = {
	"farm_coop":["小禽舍",6,4,{"wood_normal":8,"wood_soft":4,"stone":2}],
	"farm_barn":["畜棚",8,6,{"wood_normal":14,"wood_soft":6,"stone":5}],
	"farm_grass":["牧草地",2,2,{"weed_clump":3}],
	"farm_ramp":["浅水坡",2,2,{"stone":3,"wood_normal":2}],
	"farm_feeder":["喂鸟台",2,2,{"wood_soft":3,"tree_branch":2}],
	"farm_bath":["鸟浴盆",2,2,{"stone":4}],
	"farm_box":["庭院巢箱",2,2,{"wood_normal":4}],
	"farm_bench":["观鸟长椅",4,2,{"wood_normal":5}],
	"farm_frame":["飞羽相框",2,2,{"wood_soft":2}],
	"farm_print":["飞羽印花屏风",4,2,{"wood_normal":2,"wood_soft":2}]
}
const GOODS = {
	"farm_grain":["谷粒",75,150,{"crop_wheat":1}],"farm_hay":["干草",50,100,{}],
	"farm_egg":["鸡蛋",260,0,{}],"farm_duck_egg":["鸭蛋",580,0,{}],"farm_milk":["鲜牛奶",620,0,{}],
	"farm_salt":["粗盐",30,60,{}],"farm_down":["白羽",60,0,{}],"farm_plume":["彩羽",60,0,{}],
	"farm_fan":["白羽扇饰",170,0,{"farm_down":2}],"farm_wreath":["彩羽花环",170,0,{"farm_plume":2}],
	"dish_farm_fried":["煎蛋",320,1,{"farm_egg":1}],"dish_farm_boiled":["水煮鸭蛋",630,1,{"farm_duck_egg":1}],
	"farm_cured":["咸鸭蛋",1220,2,{"farm_duck_egg":1,"farm_salt":1}],
	"dish_farm_cake":["奶香松饼",3020,4,{"farm_egg":1,"food_flour":1,"farm_milk":1}],
	"dish_farm_latte":["拿铁",1440,3,{"farm_milk":1,"cafe_takeout_coffee":1}],
	"farm_cheese":["奶酪",2480,3,{"farm_milk":2}],"farm_butter":["黄油",2480,2,{"farm_milk":2}]
}

static func register(items, recipes):
	for id in STRUCTURES:
		var v = STRUCTURES[id]
		var tags = ["furniture","ranch"]
		if id in ["farm_grass","farm_ramp"]: tags.append("mat")
		if id == "farm_bench": tags.append("seat")
		items[id] = furniture(v[0],v[1],v[2],tags)
		recipe(recipes,id,v[3],id not in ["farm_frame","farm_print"])
	for bird in BIRDS:
		var id = "farm_carving_"+bird
		items[id] = furniture(BIRDS[bird][0]+"木雕",2,2,["ranch","furniture"])
		recipe(recipes,id,{"wood_soft":3},false)
	var goods = GOODS.duplicate(true)
	for i in 3:
		var c = STOCK.sheep[7][i]
		var wool = "farm_wool"+str(i)
		var yarn = "farm_yarn"+str(i)
		goods[wool] = [c+"羊毛",1260,0,{}]
		goods[yarn] = [c+"毛线",1350,0,{wool:1}]
		for type in ["rug","pillow","scarf"]:
			goods["farm_"+type+str(i)] = [c+{"rug":"羊毛毯","pillow":"软垫","scarf":"围巾"}[type],1600,0,{yarn:1}]
	for id in goods:
		var v = goods[id]
		var food = v[2] in [1,2,3,4]
		var raw = id in ["farm_egg","farm_duck_egg","farm_milk"]
		var def = {"name":v[0],"category":"material","sell_price":v[1],"buy_price":0 if food else v[2],"stack_limit":20,"tags":["ranch"],"color":"#EAA453","icon":"leaf_item"}
		if raw: def.tags.append("fresh_raw")
		if id.begins_with("dish_") or id in ["farm_fan","farm_wreath"] or id.begins_with("farm_pillow") or id.begins_with("farm_rug"):
			def = furniture(v[0],2,2,["furniture","ranch"])
			def.sell_price = v[1]
			if food:
				def.place = "surface"
				def.tags.append("dish")
		if id.begins_with("farm_scarf"):
			def.merge({"wearable_slot":"outfit","slot":"outfit","garment_id":"top_scarf_knit","wool_dye":[8,2,1][int(id.right(1))],"stack_limit":1,"category":"clothing","color":["#FEF4D8","#A77655","#4E4958"][int(id.right(1))]},true)
		if food or id == "farm_milk":
			def.edible_stamina = v[2] if food else 1
			def.tags.append("edible")
		items[id] = def
		if not v[3].is_empty():
			recipe(recipes,id,v[3],true,food and id not in ["dish_farm_fried","dish_farm_boiled"])

static func furniture(label,w,h,tags):
	return {"name":label,"category":"furniture","stack_limit":1,"sell_price":180,"buy_price":0,"fp":[w,h],"place":"floor","icon":"leaf_item","color":"#BC7652","tags":tags}

static func recipe(list,id,req,start,cook=false):
	list.append({"id":"diy_"+id,"output":id,"qty":3 if id=="farm_grain" else 1,"category":"cooking" if cook else "furniture","workbench_kind":"cooking" if cook else "craft","starter":start,"progression_locked":not start,"ingredients":req})
