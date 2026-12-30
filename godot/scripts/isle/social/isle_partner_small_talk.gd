extends RefCounted
class_name IslePartnerSmallTalk
## Offline Partner ("搭档", starter_uchi) player-initiated contextual small-talk
## & gameplay tips ("随便聊聊"). Pure runtime deduplication (0 save modules).

const CHOICE_SMALL_TALK_ID: String = "small_talk"
const CHOICE_SMALL_TALK_LABEL: String = "随便聊聊"
const CHOICE_MORE_ID: String = "more_talk"
const CHOICE_MORE_LABEL: String = "再聊两句"
const CHOICE_END_ID: String = "end_talk"
const CHOICE_END_LABEL: String = "先聊到这"

const MAX_RECENT_HISTORY: int = 16

const TIPS: Array[Dictionary] = [
	{
		"id": "tip_rain",
		"when": "rain",
		"text": "听这雨声淅沥沥的多舒服呀。下雨天户外的菜苗自己就能喝饱水，不用再拿洒水壶浇啦，水里说不定还会冒出平时少见的鱼影呢。",
	},
	{
		"id": "tip_snow",
		"when": "snow",
		"text": "外头飘着雪，踩在雪地上的脚步声都软绵绵的。天冷也别光闷在屋里，摇摇松树或者去水边转转，冬天的风物和暖季可不一样。",
	},
	{
		"id": "tip_morning",
		"when": "morning",
		"text": "早呀，清晨的空气真精神！每天早上的运输船会把订好的包裹送到家门口，顺手按 [P] 翻开掌机看看今天新刷出的三张风物笺也不错。",
	},
	{
		"id": "tip_night",
		"when": "night",
		"text": "天暗下来以后，林子里和水岸边就换夜行鱼虫出来散步啦。要是今天的生活印记忘了亲手盖章也没关系，睡一觉到第二天会自动帮你归档入账。",
	},
	{
		"id": "tip_meteor",
		"when": "meteor",
		"text": "今晚的夜空特别透亮，说不定会有流星划过去呢！散步时要是在天边瞥见亮光，记得空手抬头许个愿，明早岸边也许会有惊喜。",
	},
	{
		"id": "tip_island_sea",
		"when": "island_sea",
		"text": "海风带着点咸味真好闻～换上潜水服就能直接下海游泳捞海产，每天海浪还会往沙滩上冲来新的贝壳和漂流瓶，路过时可以留神看看。",
	},
	{
		"id": "tip_lake_region",
		"when": "lake_region",
		"text": "湖湾这边的松林特别清幽，摇树时除了树枝，偶尔还会掉下松果和橡子。要是哪天想看大海了，带上远行券去码头坐船，也有机会去海岛兜风。",
	},
	{
		"id": "tip_double_click",
		"when": "general",
		"text": "跟你说个省力的小窍门：对着果树、果子或家具快速连点两下 [左键] 就能直接交互；拿斧头取完三次木头也不用担心连点会把树误砍倒。",
	},
	{
		"id": "tip_free_camera",
		"when": "general",
		"text": "平时按 [WASD] 把镜头挪远去看风景时，画面边上会浮起暖色的小方向标，点它一下或者点左上角的定位键，镜头就立刻回到身边继续跟着走啦。",
	},
	{
		"id": "tip_cliff_and_pole",
		"when": "general",
		"text": "岛上那种只相差一层的小土崖，不用翻包找工具，走过去直接就能跳上跳下；遇到两三格宽的河道，拿上撑杆往水对面一点就能轻巧撑过去。",
	},
	{
		"id": "tip_shovel_flora",
		"when": "general",
		"text": "拿着铲子对长了野花草叶的地面铲第一下，会先把花草干净收起来，再铲第二下才会挖坑；平时所有工具都不会磨损用坏，放心使就行。",
	},
	{
		"id": "tip_pocket_drop_lock",
		"when": "general",
		"text": "按 [Tab] 打开口袋整理东西时，把小物件直接拖到面板外头松手就能放到地上；要是哪件宝贝或摆设舍不得卖掉，给它扣上小锁标就会稳稳留住。",
	},
	{
		"id": "tip_rock_stamina",
		"when": "general",
		"text": "敲石头得先把铲子拿在手里，平时连敲几下会蹦出矿石和黏土，不会把石头敲碎；要是哪块石头挡了路，吃颗果子攒点力气，就能一铲子把它凿碎挪窝啦。",
	},
	{
		"id": "tip_cabin_fitting",
		"when": "cabin_open",
		"text": "我小屋左边摆家具，右边两间是服装和杂货。看中哪件直接在实物前点价签就能买，去红帘试衣间还能混搭好一身再结账，直接收进衣柜不占口袋。",
	},
	{
		"id": "tip_wardrobe_vanity",
		"when": "general",
		"text": "木工台开局就能做原木衣柜和镜面梳妆台：日常换衣贴印花去衣柜，改发型五官去梳妆台，按 [P] 打开掌机的设计画板还能自己画衣服纹样和地砖。",
	},
	{
		"id": "tip_skin_import",
		"when": "general",
		"text": "对了，如果你手头有平时攒的标准方块角色皮肤图片，直接拖进衣柜、梳妆台或者设计画板就能一键换上，连衣服上的花纹都会自动拆成印花存好呢。",
	},
	{
		"id": "tip_woodcraft_ugc",
		"when": "general",
		"text": "在木工台顶栏点进自由木雕工坊，就能拿几十块立体木料自己拼桌椅、拱门或者画板摆件，拼好上色保存下来，摆在院子里独一份。",
	},
	{
		"id": "tip_catalog_reorder",
		"when": "cabin_open",
		"text": "以前买过或者解锁过的家具衣服，就算今天展厅没摆出来，也能来前厅账本的订购目录里翻到；仓库有现货当场就能拿，缺货订下明早船一靠岸就送到家。",
	},
	{
		"id": "tip_voxel_masonry",
		"when": "general",
		"text": "在户外按 [B] 就能铺路、改水系，还能切到砌筑模式用一米方块搭石墙、拱桥、台阶和石凳；对不准格子时开一下顶上的垂直俯视，摆起来特别顺手。",
	},
	{
		"id": "tip_roof_cutaway",
		"when": "general",
		"text": "自己砌了带顶的凉亭或高檐房子，点一下左上角的透视屋顶就能看清屋檐下的摆设；要是改建成平顶女儿墙的房子，还能顺着舱口爬上天台摆茶座呢。",
	},
	{
		"id": "tip_rowhouse_facade",
		"when": "has_house",
		"text": "建好的住宅和街坊店铺要是东西向紧挨着摆，石砌街基会自动连成一片，还能在改建里开启联排共墙；去别人屋前点 [右键] 也能顺手调整街坊外立面的风貌。",
	},
	{
		"id": "tip_free_relocate",
		"when": "tent_or_cabin_pending",
		"text": "还没想好房子永远安在哪儿也不用纠结，以后随时都能找我免费搬迁住宅和小屋，连院子里的摆设都会一起跟着搬过去，挑块眼下看着顺心的草地先住下就好。",
	},
	{
		"id": "tip_renovation_reserve",
		"when": "in_tent_stage",
		"text": "以后想把帐篷换成宽敞房子或添侧室二楼，去「家园管理」看图纸就行；可以往工程储备金慢慢攒钱备料，也能付三成首付办无息贷款，没有还款期限。",
	},
	{
		"id": "tip_freeform_cooking",
		"when": "general",
		"text": "家里摆上灶台就能自由创菜，炖、煎、烤、拌、冲泡随便试，口袋、冰箱和储物箱的食材会自动凑齐；像水果熬果酱、面粉烤酥饼，放多久都不会坏。",
	},
	{
		"id": "tip_desktop_pet_rest",
		"when": "general",
		"text": "平时忙工作或看书时，按 [P] 翻到掌机第二页就能开桌宠在桌面一角陪你；把游戏关掉休息也不用挂念，关机期间大家不会饿肚子，食物也不会变质。",
	},
	{
		"id": "tip_pomodoro_focus",
		"when": "general",
		"text": "想静下心忙一阵手头的事时，可以打开掌机第二页的「专注」定个番茄钟，计时走完会自动攒下一笔生活印记，我们在这边也会安安静静陪着不吵你。",
	},
	{
		"id": "tip_harbor_pass",
		"when": "general",
		"text": "生活印记攒够一千五百点就能在印记本兑永久海港通行证，随时去码头免费坐船去公共海港，在潮音咖啡馆点手冲、和旅人并排钓鱼或拍跨年合影。",
	},
	{
		"id": "tip_tabletop_box",
		"when": "general",
		"text": "岛上和海港咖啡馆都能摆开桌游盒下棋打牌，《潮桥湾》既有走格也有暗牌；选自由模式还能像真棋盘一样随便挪棋子定规矩，甚至自己做新桌游盒送朋友。",
	},
	{
		"id": "tip_coding_agent",
		"when": "general",
		"text": "想试试新鲜玩法的话，也能用常用的 Coding Agent（如 WorkBuddy、Claude Code、Codex）连上我或主角；按 [P] 到「伙伴接入」签发令牌就能体验。",
	},
]

var _recent_ids: Array[String] = []
var _last_id: String = ""
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _init() -> void:
	_rng.randomize()


func seed_for_test(seed_val: int) -> void:
	_rng.seed = seed_val


func reset_runtime() -> void:
	_recent_ids.clear()
	_last_id = ""


func is_tip_eligible(entry: Dictionary, kernel: Node) -> bool:
	var when_s: String = String(entry.get("when", "general"))
	if when_s == "general":
		return true
	if kernel == null:
		return false
	var tm: Object = kernel.get("tile_map") as Object
	var is_lake_map: bool = tm != null and tm.has_method("is_lake") and bool(tm.call("is_lake"))
	var clk: Object = kernel.get("clock") as Object
	var dt: Dictionary = (clk.call("get_datetime") as Dictionary) if (clk != null and clk.has_method("get_datetime")) else {}
	var hr: int = int(dt.get("hour", 10))
	var is_night: bool = (hr >= 19 or hr < 5)
	var raining: bool = kernel.has_method("is_currently_raining_liquid") and bool(kernel.call("is_currently_raining_liquid"))
	var snowing: bool = kernel.has_method("is_currently_snowing") and bool(kernel.call("is_currently_snowing"))
	var sample: Dictionary = (kernel.call("get_live_weather_sample") as Dictionary) if kernel.has_method("get_live_weather_sample") else {}
	var meteor_night: bool = is_night and (not raining) and (not snowing) and int(sample.get("meteor", 0)) > 0
	var onb: Object = kernel.get("onboarding") as Object
	var tent_pending: bool = onb != null and bool(onb.get("tent_pending"))
	var vil: Object = kernel.get("villagers") as Object
	var cabin_pending: bool = vil != null and bool(vil.get("cabin_pending"))
	var hm: Object = kernel.get("home") as Object
	var home_stage: int = int(hm.get("stage")) if hm != null else 0
	match when_s:
		"rain":
			return raining
		"snow":
			return snowing
		"morning":
			return hr >= 5 and hr < 10
		"night":
			return is_night
		"meteor":
			return meteor_night
		"island_sea":
			return not is_lake_map
		"lake_region":
			return is_lake_map
		"cabin_open":
			return not cabin_pending
		"has_house":
			return (not tent_pending) and home_stage >= 1
		"tent_or_cabin_pending":
			return tent_pending or cabin_pending
		"in_tent_stage":
			return (not tent_pending) and home_stage <= 0
	return false


func collect_eligible_tips(kernel: Node) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry: Dictionary in TIPS:
		if is_tip_eligible(entry, kernel):
			out.append(entry)
	return out


func pick_next_tip(kernel: Node, prefer_contextual: bool = true) -> Dictionary:
	var eligible: Array[Dictionary] = collect_eligible_tips(kernel)
	if eligible.is_empty():
		return {}
	var unseen: Array[Dictionary] = []
	for entry: Dictionary in eligible:
		if not _recent_ids.has(String(entry.get("id", ""))):
			unseen.append(entry)
	if unseen.is_empty():
		var keep_n: int = mini(3, maxi(0, eligible.size() - 1))
		var trimmed: Array[String] = []
		if keep_n > 0:
			var start_i: int = maxi(0, _recent_ids.size() - keep_n)
			for idx: int in range(start_i, _recent_ids.size()):
				trimmed.append(_recent_ids[idx])
			if (not _last_id.is_empty()) and (not trimmed.has(_last_id)):
				if trimmed.size() >= keep_n:
					trimmed.remove_at(0)
				trimmed.append(_last_id)
		_recent_ids = trimmed
		for entry2: Dictionary in eligible:
			if not _recent_ids.has(String(entry2.get("id", ""))):
				unseen.append(entry2)
		if unseen.is_empty():
			for entry3: Dictionary in eligible:
				if eligible.size() == 1 or String(entry3.get("id", "")) != _last_id:
					unseen.append(entry3)
			if unseen.is_empty():
				unseen.append(eligible[0])
	var pool: Array[Dictionary] = unseen
	if prefer_contextual:
		var high_ctx: Array[Dictionary] = []
		var sec_ctx: Array[Dictionary] = []
		for ue: Dictionary in unseen:
			var w: String = String(ue.get("when", "general"))
			if w == "meteor" or w == "rain" or w == "snow" or w == "tent_or_cabin_pending":
				high_ctx.append(ue)
			elif w != "general":
				sec_ctx.append(ue)
		if not high_ctx.is_empty():
			pool = high_ctx
		elif not sec_ctx.is_empty():
			pool = sec_ctx
	var pick_idx: int = _rng.randi_range(0, pool.size() - 1)
	var chosen: Dictionary = pool[pick_idx]
	var chosen_id: String = String(chosen.get("id", ""))
	_recent_ids.append(chosen_id)
	while _recent_ids.size() > MAX_RECENT_HISTORY:
		_recent_ids.remove_at(0)
	_last_id = chosen_id
	return chosen.duplicate()
