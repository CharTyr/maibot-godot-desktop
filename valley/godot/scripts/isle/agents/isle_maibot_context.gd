extends RefCounted
class_name IsleMaiBotContext
## Pure read-only island game fact builder and proactive-moment evaluator for MaiBot Companion.
## - Strictly read-only: NEVER acquires a resident lease, NEVER interrupts hero_life or autonomy,
##   and NEVER mutates world state or consumes RNG.
## - Produces concise, truthful Chinese context facts (time, weather, location, activity, feelings,
##   today's harvest/pocket highlights, recent events, partner presence) scoped to one bound resident.
## - Cleanly strips the `[山谷实况]` context header when rendering chat history back to the player.

const IsleWeatherScript = preload("res://scripts/isle/world/isle_weather.gd")
const IsleCabinScript = preload("res://scripts/isle/facilities/isle_cabin.gd")
const IsleAgentLivingScript = preload("res://scripts/isle/agents/isle_agent_living.gd")
const IsleDailyLifeScript = preload("res://scripts/isle/social/isle_daily_life.gd")

const CONTEXT_TAG_PREFIX := "[山谷实况]"
const DESKTOP_APPS_TAG_PREFIX := "[桌面应用]"

const WEATHER_ZH := {
	"clear": "晴朗",
	"partly_cloudy": "少云",
	"overcast": "多云",
	"light_rain": "小雨",
	"rain": "中雨",
	"heavy_rain": "大雨",
	"storm": "雷阵雨",
	"light_snow": "小雪",
	"snow": "降雪",
	"heavy_snow": "大雪",
}

const ACTIVITY_ZH := {
	"read": "在家看书",
	"sit": "坐着歇息",
	"rest": "小憩休息",
	"sleep": "正在睡觉",
	"view": "在水边看风景",
	"stroll": "出门散步",
	"shop": "逛搭档小屋",
	"decorate": "整理布置房间",
	"cook": "在厨房做饭",
	"tidy": "收拾物品",
	"take_book": "去书架拿书",
	"put_book": "把书放回书架",
	"walk": "正在赶路",
	"fish": "正在钓鱼",
}

const PROACTIVE_KINDS := [
	"fish", "catch", "harvest", "diy", "cooking", "ugc_create",
	"buy", "wear", "wear_design", "decorate", "gift", "talk",
	"water_crop", "water_flower", "mail", "life_marks", "awake",
]


static func _period_label(hour: int) -> String:
	if hour >= 5 and hour < 8:
		return "清晨"
	if hour >= 8 and hour < 12:
		return "上午"
	if hour >= 12 and hour < 14:
		return "中午"
	if hour >= 14 and hour < 18:
		return "午后"
	if hour >= 18 and hour < 21:
		return "傍晚"
	return "夜晚"


static func _weather_label(winfo: Dictionary) -> String:
	var precip := String(winfo.get("precipitation", "none"))
	var sky := String(winfo.get("sky", "clear"))
	var is_precip := bool(winfo.get("is_precipitating", false)) or bool(winfo.get("is_precipitating_now", false))
	var base := String(WEATHER_ZH.get(precip if is_precip else sky, "微风晴朗"))
	if int(winfo.get("meteor", 0)) > 0:
		return base + "（今晚有流星雨）"
	return base


static func _describe_location(k: Node, cid: String) -> String:
	var tm: Variant = k.get("tile_map")
	var region_zh := "湖区家园" if (tm != null and bool(tm.call("is_lake"))) else "海岛家园"
	var stage: Variant = k.get("interior_stage")
	var onb: Variant = k.get("onboarding")
	var island_nm := String(onb.get("island_name")).strip_edges() if onb != null else ""
	if island_nm.is_empty():
		island_nm = region_zh
	var iw: Variant = k.get("indoor_world")
	if iw != null and bool(iw.is_indoors(cid)):
		var iw_hid := String(iw.get_home_id(cid))
		var iw_rid := String(iw.get_room_id(cid))
		var h_nm := String(k.call("get_home_display_name", iw_hid)) if k.has_method("get_home_display_name") else "家中"
		var r_zh := "主屋" if iw_rid == "main" else iw_rid
		return "%s·%s（%s）" % [island_nm, h_nm, r_zh]
	if cid == "clover":
		if stage != null and bool(stage.get("is_active")):
			var site_v: Variant = stage.get("site_id")
			var room_v: Variant = stage.get("room_id")
			var site := String(site_v) if site_v != null else ""
			var room := String(room_v) if room_v != null else "main"
			if site == "home:player":
				var r_zh := "主屋" if room == "main" else room
				return "%s·家中（%s）" % [island_nm, r_zh]
			if site == IsleCabinScript.SITE:
				var c_zh := String(IsleCabinScript.TITLES.get(room, "大厅"))
				return "%s·搭档小屋（%s）" % [island_nm, c_zh]
			if site == "cafe_shop":
				if k.has_method("is_on_harbor") and bool(k.call("is_on_harbor")):
					return "海港 · 潮音咖啡馆"
				return "%s·潮音咖啡角" % island_nm
			return "%s·室内" % island_nm
		var tour: Variant = k.get("mystery_tour")
		if tour != null and bool(tour.get("is_active")):
			return "素材离岛"
		if k.has_method("is_on_harbor") and bool(k.call("is_on_harbor")):
			return "海港"
		var cell: Vector2i = k.call("get_player_cell") as Vector2i if k.has_method("get_player_cell") else Vector2i(56, 60)
		if tm != null:
			var po: Vector2i = tm.call("get_plaza_origin") as Vector2i
			if cell.distance_to(po + Vector2i(3, 3)) <= 6.0:
				return "%s·广场附近" % island_nm
			if onb != null:
				var hc: Vector2i = onb.get("player_tent_cell") as Vector2i
				if hc.x >= 0 and cell.distance_to(hc) <= 6.0:
					return "%s·家门前" % island_nm
			var g := int(tm.call("get_ground", cell.x, cell.y))
			if g == 2: # BEACH
				return "%s·水岸沙滩" % island_nm
		return "%s·户外" % island_nm
	# Non-hero resident (Partner manager or created resident)
	var tour_p: Variant = k.get("mystery_tour")
	if tour_p != null and bool(tour_p.get("is_active")):
		return "素材离岛"
	var is_mgr_loc: bool = bool(k.call("is_shop_manager", cid)) if k.has_method("is_shop_manager") else (cid == "starter_uchi")
	var aut: Variant = k.get("autonomy")
	if is_mgr_loc and aut != null and aut.has_method("is_partner_visiting_home") and bool(aut.call("is_partner_visiting_home", cid)):
		return "%s·家中（主屋）" % island_nm
	if is_mgr_loc and aut != null and aut.has_method("is_partner_in_cabin") and bool(aut.call("is_partner_in_cabin", cid)):
		var pr := String(aut.call("get_partner_cabin_room", cid)) if aut.has_method("get_partner_cabin_room") else "main"
		return "%s·搭档小屋（%s）" % [island_nm, String(IsleCabinScript.TITLES.get(pr, "前厅"))]
	return "%s·户外" % island_nm


static func _describe_activity(k: Node, cid: String) -> String:
	var vil: Variant = k.get("villagers")
	if cid != "clover":
		var iw_a: Variant = k.get("indoor_world")
		if iw_a != null and bool(iw_a.is_indoors(cid)):
			var prec_a: Dictionary = iw_a.get_presence(cid) as Dictionary
			var act_a := String(prec_a.get("activity", ""))
			if not act_a.is_empty():
				return String(ACTIVITY_ZH.get(act_a, "正在%s" % act_a))
			return "在屋里待着"
	if cid == "clover":
		if vil != null and vil.get("life") != null:
			var lmode := String(vil.life.mode)
			if lmode == "sleep":
				return "正在床上睡觉" if bool(vil.life.home_rest) else "正在睡觉"
			if lmode == "rest":
				return "正在家中休息" if bool(vil.life.home_rest) else "正在歇息"
		var fish: Variant = k.get("fishing")
		if fish != null and String(fish.get("cast_state")) != "idle":
			return "正在水边钓鱼"
		var swim: Variant = k.get("swim_state")
		if swim != null and bool(swim.call("is_in_water")):
			return "正在水里游泳潜水"
		var hl: Variant = k.get("hero_life")
		if hl != null:
			if bool(hl.get("angling")):
				return "正在水边钓鱼"
			var act_v: Variant = hl.get("activity")
			var act_s := String(act_v) if act_v != null else ""
			if not act_s.is_empty():
				return String(ACTIVITY_ZH.get(act_s, "正在%s" % act_s))
			var pl_v: Variant = hl.get("plan")
			var pl: Dictionary = (pl_v as Dictionary) if pl_v is Dictionary else {}
			if not pl.is_empty():
				var pk := String(pl.get("kind", ""))
				return String(ACTIVITY_ZH.get(pk, "正在前往%s" % pk))
		var pc: Variant = k.get("player_controller")
		if pc != null and bool(pc.call("is_moving")):
			return "正在漫步"
		var pa: Variant = k.get("player_actor")
		if k.has_method("is_on_harbor_photo_stage") and bool(k.call("is_on_harbor_photo_stage")):
			return "正站在海港合影台上准备拍照"
		if pa != null and bool(pa.call("is_seated_or_seating")):
			return "正坐着发呆"
		return "悠闲待机中"
	var aut: Variant = k.get("autonomy")
	if aut != null and aut.has_method("get_activity_label"):
		var lbl := String(aut.call("get_activity_label", cid, false)).strip_edges()
		if not lbl.is_empty():
			return lbl.replace("海岛", "家园")
	var is_mgr_act: bool = bool(k.call("is_shop_manager", cid)) if k.has_method("is_shop_manager") else (cid == "starter_uchi")
	return "在搭档小屋照看店面" if is_mgr_act else "悠闲漫步中"


static func _collect_pocket_highlights(k: Node, cid: String, max_items: int = 5) -> Array[String]:
	var db: Variant = k.get("db")
	var out: Array[String] = []
	var counts: Dictionary = {}
	var order: Array[String] = []
	var pk: Variant = k.call("get_resident_pockets", cid) if k.has_method("get_resident_pockets") else (k.get("pockets") if cid == "clover" else null)
	if pk != null and pk.get("slots") is Array:
		for sv in (pk.slots as Array):
			if not (sv is Dictionary) or (sv as Dictionary).is_empty():
				continue
			var sd := sv as Dictionary
			var iid := String(sd.get("id", ""))
			if iid.is_empty() or iid.begins_with("tool_"):
				continue
			var nm := String(db.call("get_item_name", iid)) if (db != null and db.has_method("get_item_name")) else iid
			var qty := maxi(1, int(sd.get("qty", 1)))
			if not counts.has(nm):
				order.append(nm)
				counts[nm] = 0
			counts[nm] = int(counts[nm]) + qty
	else:
		var vil: Variant = k.get("villagers")
		if vil != null and vil.get("roster") is Dictionary and (vil.roster as Dictionary).has(cid):
			var inv: Array = ((vil.roster as Dictionary)[cid] as Dictionary).get("inventory", []) as Array
			for iv in inv:
				var iid := String((iv as Dictionary).get("id", "")) if (iv is Dictionary) else String(iv)
				if iid.is_empty():
					continue
				var nm := String(db.call("get_item_name", iid)) if (db != null and db.has_method("get_item_name")) else iid
				if not counts.has(nm):
					order.append(nm)
					counts[nm] = 0
				counts[nm] = int(counts[nm]) + 1
	for i in range(mini(max_items, order.size())):
		var nm := order[i]
		var q := int(counts[nm])
		out.append("%s×%d" % [nm, q] if q > 1 else nm)
	return out


static func build_snapshot(k: Node, resident_id: String = "clover") -> Dictionary:
	if k == null or not is_instance_valid(k):
		return {}
	var cid := resident_id.strip_edges().to_lower()
	if cid.is_empty():
		cid = "clover"
	var clk: Variant = k.get("clock")
	var sess: Variant = k.get("session")
	var vil: Variant = k.get("villagers")
	var onb: Variant = k.get("onboarding")
	var db: Variant = k.get("db")
	var wl: Variant = k.get("wallet")

	var clover_on_harbor := (cid == "clover") and k.has_method("is_on_harbor") and bool(k.call("is_on_harbor")) and k.get("harbor_excursion") != null
	var hb_exc: Variant = k.get("harbor_excursion") if clover_on_harbor else null
	var home_dt: Dictionary = clk.call("get_datetime") as Dictionary if clk != null else {"month": 6, "day": 15, "hour": 10, "minute": 0}
	var dt: Dictionary = (hb_exc.call("get_harbor_datetime") as Dictionary) if hb_exc != null else home_dt
	var dk := int(hb_exc.call("get_harbor_day_key")) if hb_exc != null else (int(clk.call("get_current_day_key")) if clk != null else 0)
	var hemi := String(clk.get("hemisphere")) if clk != null else "north"
	var wseed := int(sess.get("world_seed")) if sess != null else 101
	var winfo: Dictionary = (hb_exc.call("sample_harbor_weather") as Dictionary) if hb_exc != null else IsleWeatherScript.day(wseed, dk, hemi)
	var hr := int(dt.get("hour", 10))
	var time_zh := "%d月%d日 %s%02d:%02d" % [int(dt.get("month", 1)), int(dt.get("day", 1)), _period_label(hr), hr, int(dt.get("minute", 0))]
	var weather_zh := _weather_label(winfo)
	var loc_zh := _describe_location(k, cid)
	var act_zh := _describe_activity(k, cid)

	var resident_name := "麦麦"
	if k.has_method("get_resident_display_name"):
		resident_name = String(k.call("get_resident_display_name", cid)).strip_edges()
		if resident_name.is_empty():
			resident_name = "麦麦" if cid == "clover" else cid
	elif cid == "clover":
		var pn := String(onb.get("player_name")).strip_edges() if onb != null else ""
		resident_name = pn if not pn.is_empty() else "麦麦"
	elif db != null and db.has_method("get_npc_name"):
		resident_name = String(db.call("get_npc_name", cid))

	var body_zh := "状态舒适"
	if cid == "clover" and vil != null and vil.get("life") != null:
		var life: Variant = vil.life
		var hun := "很饿" if float(life.fullness) <= 15.0 else ("有点饿" if float(life.fullness) <= IsleDailyLifeScript.HUNGRY else "不饿")
		var ene := "很困" if float(life.energy) <= IsleDailyLifeScript.TIRED else ("有些累" if float(life.energy) < 55.0 else "精力不错")
		body_zh = "%s、%s" % [ene, hun]

	var recent_events: Array[String] = []
	var today_harvest: Array[String] = []
	if clover_on_harbor and hb_exc != null and hb_exc.has_method("get_recent_group_photo_fact_lines"):
		var hb_photo_lines: Array = hb_exc.call("get_recent_group_photo_fact_lines", 2) as Array
		for hpl_v in hb_photo_lines:
			var hpl := String(hpl_v).strip_edges()
			if not hpl.is_empty() and recent_events.size() < 4:
				recent_events.append(hpl)
	if vil != null and vil.get("life") != null:
		var rec_list: Array = vil.life.recent(cid, 8)
		var today_stamp := "%02d/%02d" % [int(home_dt.get("month", 1)), int(home_dt.get("day", 1))]
		for ev_v in rec_list:
			if not (ev_v is Dictionary):
				continue
			var ev := ev_v as Dictionary
			var sm := String(ev.get("summary", "")).strip_edges()
			var kind := String(ev.get("kind", ""))
			if not sm.is_empty() and recent_events.size() < 4:
				recent_events.append(sm)
			if String(ev.get("stamp", "")).begins_with(today_stamp) and kind in ["fish", "catch", "harvest", "pickup", "diy", "cooking", "ugc_create", "gift", "buy"]:
				if today_harvest.size() < 4:
					today_harvest.append(sm)

	var pocket_hl := _collect_pocket_highlights(k, cid, 5)
	var partner_nm := String(db.call("get_npc_name", "starter_uchi")) if (db != null and db.has_method("get_npc_name")) else "搭档"
	var can_talk_partner := bool(IsleAgentLivingScript.can_talk(k, cid)) if (vil != null and bool(vil.get("manager_only"))) else false
	var bells_n := int(wl.get("pocket_bells")) if (cid == "clover" and wl != null) else 0
	var miles_n := int(wl.get("miles")) if (cid == "clover" and wl != null) else 0

	return {
		"resident_id": cid,
		"resident_name": resident_name,
		"day_key": dk,
		"time": time_zh,
		"weather": weather_zh,
		"location": loc_zh,
		"activity": act_zh,
		"body": body_zh,
		"recent_events": recent_events,
		"today_harvest": today_harvest,
		"pocket_highlights": pocket_hl,
		"bells": bells_n,
		"life_marks": miles_n,
		"partner_name": partner_nm,
		"partner_nearby": can_talk_partner,
	}


static func format_context_header(snap: Dictionary) -> String:
	if snap.is_empty():
		return ""
	var segs: PackedStringArray = PackedStringArray()
	segs.append("角色：%s" % String(snap.get("resident_name", "麦麦")))
	segs.append("时间：%s" % String(snap.get("time", "")))
	segs.append("天气：%s" % String(snap.get("weather", "")))
	segs.append("位置：%s" % String(snap.get("location", "")))
	segs.append("状态：%s（%s）" % [String(snap.get("activity", "")), String(snap.get("body", ""))])
	var harvest: Array = snap.get("today_harvest", []) as Array
	if not harvest.is_empty():
		segs.append("今日收获：%s" % "、".join(PackedStringArray(harvest)))
	var recent: Array = snap.get("recent_events", []) as Array
	if not recent.is_empty():
		segs.append("近期动态：%s" % "、".join(PackedStringArray(recent)))
	var p_hl: Array = snap.get("pocket_highlights", []) as Array
	if not p_hl.is_empty():
		segs.append("随身物品：%s" % "、".join(PackedStringArray(p_hl)))
	if String(snap.get("resident_id", "")) == "clover":
		segs.append("持有：%dG / %d印记" % [int(snap.get("bells", 0)), int(snap.get("life_marks", 0))])
	if bool(snap.get("partner_nearby", false)):
		segs.append("搭档%s就在身边" % String(snap.get("partner_name", "搭档")))
	return "%s %s" % [CONTEXT_TAG_PREFIX, "｜".join(segs)]


static func format_desktop_apps_header(summary_text: String, total_count: int = 0) -> String:
	var clean := summary_text.strip_edges()
	if clean.is_empty():
		return ""
	if total_count > 0:
		return "%s 当前运行应用：%s（共 %d 个进程）" % [DESKTOP_APPS_TAG_PREFIX, clean, total_count]
	return "%s 当前运行应用：%s" % [DESKTOP_APPS_TAG_PREFIX, clean]


static func attach_context_to_wire_text(user_text: String, snap: Dictionary, extra_headers: PackedStringArray = PackedStringArray()) -> String:
	var clean := user_text.strip_edges()
	var lines: PackedStringArray = PackedStringArray()
	var hdr := format_context_header(snap)
	if not hdr.is_empty():
		lines.append(hdr)
	for eh in extra_headers:
		var eh_clean := eh.strip_edges()
		if not eh_clean.is_empty():
			lines.append(eh_clean)
	if lines.is_empty():
		return clean
	lines.append(clean)
	return "\n".join(lines)


static func strip_context_from_display_text(raw_text: String) -> String:
	## Removes leading `[山谷实况] ...` / `[桌面应用] ...` header lines when displaying user messages or synced history.
	var s := raw_text.strip_edges()
	while s.begins_with(CONTEXT_TAG_PREFIX) or s.begins_with(DESKTOP_APPS_TAG_PREFIX):
		var nl := s.find("\n")
		if nl < 0:
			return ""
		s = s.substr(nl + 1).strip_edges()
	return s


static func format_proactive_moment(entry: Dictionary, resident_name: String = "麦麦") -> Dictionary:
	var kind := String(entry.get("kind", "")).strip_edges().to_lower()
	var summary := String(entry.get("summary", "")).strip_edges()
	if summary.is_empty() or not (kind in PROACTIVE_KINDS):
		return {}
	var emote := "sparkle"
	var text := ""
	match kind:
		"fish", "catch":
			emote = "fish"
			text = "刚才在水边%s～" % summary
		"harvest":
			emote = "leaf"
			text = "刚在岛上%s，收成不错！" % summary
		"diy", "cooking", "ugc_create":
			emote = "sparkle"
			text = "刚忙完手工，%s！" % summary
		"buy", "wear", "wear_design":
			emote = "heart"
			text = "悄悄告诉你，我刚才%s～" % summary
		"decorate":
			emote = "sparkle"
			text = "把屋里整理了一下，%s。" % summary
		"gift", "talk":
			emote = "chat"
			text = "刚刚和搭档互动啦：%s。" % summary
		"water_crop", "water_flower":
			emote = "water"
			text = "刚去照看了植物，%s。" % summary
		"mail":
			emote = "gift"
			text = "刚才查了信箱，%s！" % summary
		"awake":
			emote = "happy"
			text = "%s睡饱醒来啦，准备看看今天的岛屿。" % resident_name
		_:
			emote = "sparkle"
			text = "岛上近况：%s。" % summary
	return {
		"entry_id": int(entry.get("id", 0)),
		"kind": kind,
		"summary": summary,
		"emote": emote,
		"text": text,
	}
