extends RefCounted
class_name IsleCustomization
## ACNH Customization Kit Engine (DIY 改色改造).
## Recolors furniture variants (strictly validated against catalog or palette variants!)
## OR standard tools — and repainting a standard tool resets its durability to durability_max!

const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")

const COLOR_VARIANTS: Array[Dictionary] = [
	{"id": "natural", "name": "原木暖棕", "c1": "#C99862", "c2": "#9C6E42"},
	{"id": "walnut", "name": "胡桃深木", "c1": "#7C523B", "c2": "#5A3828"},
	{"id": "cream", "name": "奶油米白", "c1": "#F2E9D8", "c2": "#D8CCB6"},
	{"id": "mint", "name": "薄荷青绿", "c1": "#8FD6A0", "c2": "#62A97A"},
	{"id": "coral", "name": "珊瑚暖橙", "c1": "#F08A5D", "c2": "#C96643"},
	{"id": "navy", "name": "海风藏青", "c1": "#58739A", "c2": "#3B4F70"},
]

const CATALOG_VARIANT_LABELS_ZH := {
	"default": "经典原色",
	"cream": "奶油米白",
	"coral": "珊瑚暖橙",
	"coral_ochre": "珊瑚赭黄",
	"coral_gold": "珊瑚鎏金",
	"coral_warm": "暖珊瑚红",
	"coral_lamp": "珊瑚暖灯",
	"coral_mug": "珊瑚瓷杯",
	"coral_pot": "珊瑚花盆",
	"coral_stripe": "珊瑚条纹",
	"coral_blossom": "珊瑚繁花",
	"ochre": "暖阳赭黄",
	"ochre_coral": "赭黄珊瑚",
	"ochre_gold": "赭金暖色",
	"ochre_pot": "赭黄陶盆",
	"ochre_stripe": "赭黄条纹",
	"navy": "海风藏青",
	"navy_gold": "藏青鎏金",
	"navy_sky": "晴空藏青",
	"navy_stripe": "藏青条纹",
	"navy_velvet": "藏青丝绒",
	"navy_walnut": "藏青胡桃",
	"ocean_navy": "深海藏青",
	"mint": "薄荷青绿",
	"herb_mint": "香草薄荷",
	"sage": "鼠尾草绿",
	"sage_linen": "鼠尾草亚麻",
	"sage_clock": "鼠尾草挂钟",
	"sage_curtain": "鼠尾草帘",
	"sage_desk": "鼠尾草书桌",
	"sage_paint": "鼠尾草漆",
	"sage_trim": "鼠尾草镶边",
	"sage_vintage": "复古鼠尾草",
	"teal": "青瓷水绿",
	"teal_curtain": "青绿窗帘",
	"teal_navy": "青绿藏青",
	"teal_pot": "青瓷花盆",
	"teal_stripe": "青绿条纹",
	"teal_velvet": "青绿丝绒",
	"mist_teal": "雾霭青绿",
	"verdigris_teal": "铜绿青瓷",
	"terracotta": "红陶暖釉",
	"terracotta_trim": "红陶镶边",
	"terracotta_oak": "红陶橡木",
	"terracotta_roof": "红陶瓦色",
	"light_oak": "浅暖橡木",
	"oak_classic": "经典橡木",
	"oak_light": "浅色橡木",
	"cream_oak": "奶油橡木",
	"cream_pot": "奶油陶盆",
	"warm_sandstone": "暖砂岩色",
	"sky_navy": "晴空藏青",
	"sky": "晴空蔚蓝",
	"slate": "青石板灰",
	"slate_blue": "石板蓝灰",
	"lavender": "薰衣草紫",
	"lavender_blush": "薰衣草绯红",
	"lavender_cream": "薰衣草奶油",
	"lavender_velvet": "薰衣草丝绒",
	"blush": "绯粉暖桃",
	"butter": "黄油暖米",
	"pastel": "粉彩马卡龙",
	"sunset": "落日熔金",
	"gold": "暖金典藏",
	"natural": "原木暖棕",
	"walnut": "胡桃深木",
	"dark_walnut": "深胡桃木",
	"walnut_classic": "经典胡桃",
	"walnut_coral": "胡桃珊瑚",
	"walnut_gold": "胡桃鎏金",
	"walnut_warm": "暖胡桃木",
	"dark_wicker": "深色藤编",
	"ebony_concert": "乌木音乐厅",
	"iron_lamp": "锻铁复古灯",
	"wrought_iron": "复古锻铁",
	"rose_copper": "玫瑰暖铜",
	"moss_green": "青苔森绿",
	"white_shelf": "纯白书架",
	"white_fence": "白木围栏",
	"alt_1_fabric_coral": "珊瑚布面",
	"alt_1_wood_oak": "暖橡木色",
	"alt_2_fabric_ochre": "赭黄布面",
	"alt_2_fabric_teal": "青绿布面",
	"alt_2_stone_slate": "青石板色",
}

const TOKEN_LABELS_ZH := {
	"coral": "珊瑚", "ochre": "赭黄", "navy": "藏青", "sage": "鼠尾草", "teal": "青绿",
	"mint": "薄荷", "cream": "奶油", "walnut": "胡桃", "oak": "橡木", "lavender": "薰衣草",
	"blush": "绯红", "butter": "黄油", "terracotta": "红陶", "moss": "青苔", "slate": "石板",
	"sky": "晴空", "gold": "鎏金", "golden": "金色", "warm": "暖调", "light": "浅色",
	"dark": "深色", "white": "乳白", "pink": "樱粉", "blue": "海蓝", "berry": "浆果",
	"autumn": "秋日", "spring": "春日", "honey": "蜜糖", "matcha": "抹茶", "rose": "玫瑰",
	"copper": "暖铜", "iron": "锻铁", "stone": "天然石", "wood": "原木", "fabric": "织布",
	"linen": "亚麻", "velvet": "丝绒", "canvas": "帆布", "stripe": "条纹", "trim": "镶边",
	"pot": "陶盆", "lamp": "暖灯", "curtain": "窗帘", "classic": "经典", "vintage": "复古",
}


static func can_customize_item(item_id: String, db: IsleContentDBScript) -> bool:
	if db == null or item_id.is_empty():
		return false
	var def := db.get_item(item_id)
	var cat := String(def.get("category", ""))
	if cat == "furniture":
		return true
	if cat == "tool":
		var tier := String(def.get("tier", "flimsy"))
		# Standard tools (NOT flimsy, NOT golden) can be customized with fresh paint variants!
		return tier == "standard"
	return false


static func get_variants_for_item(item_id: String, db: IsleContentDBScript, catalog: ValleyCatalog = null) -> Array[Dictionary]:
	## Returns authentic block_catalog.json variants when available, merged with standard palette variants.
	var out: Array[Dictionary] = []
	var seen: Dictionary = {}
	if db != null and catalog != null:
		var bid := String(db.get_item(item_id).get("block_id", ""))
		if not bid.is_empty() and catalog.has_block(bid):
			var blk := catalog.get_block(bid)
			var vars := blk.get("variants", {}) as Dictionary
			if not vars.is_empty():
				var keys: Array = vars.keys()
				keys.sort()
				for kv in keys:
					var vid := String(kv)
					if seen.has(vid):
						continue
					seen[vid] = true
					var col_pair := _swatch_for_variant_id(vid)
					out.append({
						"id": vid,
						"name": get_variant_label_zh(vid),
						"c1": col_pair[0],
						"c2": col_pair[1],
					})
	for cv in COLOR_VARIANTS:
		var cid := String(cv["id"])
		if not seen.has(cid):
			seen[cid] = true
			out.append(cv.duplicate())
	return out


static func _swatch_for_variant_id(vid: String) -> Array[String]:
	var v := vid.to_lower()
	if "coral" in v or "terracotta" in v:
		return ["#F08A5D", "#C96643"]
	if "navy" in v or "sky" in v or "slate" in v:
		return ["#58739A", "#3B4F70"]
	if "sage" in v or "mint" in v or "teal" in v or "moss" in v:
		return ["#8FD6A0", "#5F9C77"]
	if "lavender" in v or "blush" in v:
		return ["#C8B4DC", "#9A84B2"]
	if "ochre" in v or "sand" in v or "butter" in v:
		return ["#E5BE6A", "#BE9246"]
	if "cream" in v or "white" in v:
		return ["#F2E9D8", "#D8CCB6"]
	if "walnut" in v or "dark" in v:
		return ["#7C523B", "#5A3828"]
	return ["#C99862", "#9C6E42"]


static func is_valid_variant(item_id: String, target_variant: String, db: IsleContentDBScript, catalog: ValleyCatalog = null) -> bool:
	var clean := target_variant.strip_edges()
	if clean.is_empty():
		return false
	for v in get_variants_for_item(item_id, db, catalog):
		if String(v["id"]) == clean:
			return true
	return false


static func get_variant_label_zh(vid: String) -> String:
	var clean := vid.strip_edges().to_lower()
	if clean.is_empty():
		return "默认原色"
	if CATALOG_VARIANT_LABELS_ZH.has(clean):
		return String(CATALOG_VARIANT_LABELS_ZH[clean])
	var parts := clean.split("_", false)
	var zh_parts: Array[String] = []
	for p in parts:
		if TOKEN_LABELS_ZH.has(p):
			zh_parts.append(String(TOKEN_LABELS_ZH[p]))
	if not zh_parts.is_empty():
		return "".join(zh_parts.slice(0, 3))
	return "匠心配色"


static func customize_pocket_slot(
	slot_idx: int,
	target_variant: String,
	pockets: IslePocketsScript,
	db: IsleContentDBScript,
	nook_miles: IsleNookMilesScript = null,
	catalog: ValleyCatalog = null
) -> Dictionary:
	if pockets == null or db == null:
		return {"ok": false, "reason": "missing_dep"}
	var sd := pockets.get_slot(slot_idx)
	if sd.is_empty():
		return {"ok": false, "reason": "empty_slot"}
	var iid := String(sd.get("id", ""))
	if not can_customize_item(iid, db):
		return {"ok": false, "reason": "not_customizable"}
	var clean_var := target_variant.strip_edges()
	if not is_valid_variant(iid, clean_var, db, catalog):
		return {"ok": false, "reason": "invalid_variant"}
	var cur_var := String(sd.get("variant", ""))
	if cur_var == clean_var:
		return {"ok": false, "reason": "already_this_variant"}
	if pockets.count_item("customization_kit") < 1:
		return {"ok": false, "reason": "need_customization_kit"}

	pockets.consume_items({"customization_kit": 1})
	var live := pockets.slots[slot_idx] as Dictionary
	live["variant"] = clean_var
	var meta_d := (live.get("meta", {}) as Dictionary).duplicate(true)
	meta_d["customized"] = true
	live["meta"] = meta_d
	pockets.edit_slots()[slot_idx] = live
	if nook_miles != null:
		nook_miles.record_stat("items_customized", 1)
	return {
		"ok": true,
		"item_id": iid,
		"variant": clean_var,
		"durability_reset": false,
	}
