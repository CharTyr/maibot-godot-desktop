extends Control
class_name IsleVisitorModal
## Cozy Rounded MaiBot Millennium Unified Weekly Visitor Modal (Carbon M5 §4.3).
## Handles ALL 6 M5 visiting specialists in one crisp zero-overflow chassis (784x488 / 508x332):
##   - `visitor_chanming` (蝉鸣 · 1.5x bug premium buyer + 3-specimen commission)
##   - `visitor_langhua` (浪花 · 1.5x fish premium buyer + 3-specimen commission)
##   - `visitor_rongsha` (绒砂 · S/M/L rug merchant + 5-ticket LED progress + mystery wall/floor exchange)
##   - `visitor_xingyu` (星语 · dark-scope monthly zodiac constellation chart + Starlight DIY)
##   - `visitor_ouming` (鸥鸣 · 5 sunken hardware communicator gear slots)
##   - `tailor_fangsha` (纺纱 · plaza clothing pop-up stall before 云锦衣坊 opens!)
## Strictly <= 2 container layers, pure close icon, and SINGLE Coral CTA per view!

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleVisitorsScript = preload("res://scripts/isle/facilities/isle_visitors.gd")
const IsleTailorScript = preload("res://scripts/isle/facilities/isle_tailor.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleClockScript = preload("res://scripts/isle/world/isle_clock.gd")

signal sell_premium_requested(visitor_id: String, slot_indices: Array)
signal commission_requested(visitor_id: String, critter_id: String)
signal buy_rug_requested(size_key: String)
signal redeem_rug_tickets_requested()
signal claim_star_diy_requested()
signal turn_in_gull_parts_requested()
signal buy_stall_item_requested(stock_idx: int)
signal closed()

var db: IsleContentDBScript
var visitors: IsleVisitorsScript
var tailor: IsleTailorScript
var pockets: IslePocketsScript
var wallet: IsleWalletScript
var clock: IsleClockScript
var thumb_baker: Variant = null
var town_hall: Variant = null
var closet: Variant = null
var native_fruit: String = "fruit_apple"

var is_open: bool = false
var visitor_id: String = "visitor_rongsha"
var _sub_tab: int = 0 # 0=sell / 1=commission (for chanming/langhua)
var _selected_slots: Array[int] = []
var _selected_comm_id: String = ""
var _selected_rug_key: String = "S" # "S" | "M" | "L" | "REDEEM"
var _selected_stall_idx: int = 0
var _status_msg: String = ""
var _is_compact: bool = false

var _panel_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
var _body_rect: Rect2 = Rect2()
var _tab0_rect: Rect2 = Rect2()
var _tab1_rect: Rect2 = Rect2()
var _item_rects: Array[Dictionary] = []
var _cta_rect: Rect2 = Rect2()


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)


func setup(p_db: IsleContentDBScript, p_visitors: IsleVisitorsScript, p_tailor: IsleTailorScript, p_pockets: IslePocketsScript, p_wallet: IsleWalletScript, p_clock: IsleClockScript, p_baker: Variant = null, p_town_hall: Variant = null, p_closet: Variant = null) -> void:
	db = p_db
	visitors = p_visitors
	tailor = p_tailor
	pockets = p_pockets
	wallet = p_wallet
	clock = p_clock
	thumb_baker = p_baker
	town_hall = p_town_hall
	closet = p_closet


func open_modal(p_visitor_id: String, p_native_fruit: String = "fruit_apple") -> void:
	visitor_id = p_visitor_id
	native_fruit = p_native_fruit
	_sub_tab = 0
	_selected_slots.clear()
	_selected_comm_id = ""
	_selected_rug_key = "S"
	_selected_stall_idx = 0
	_status_msg = ""
	is_open = true
	visible = true
	_compute_layout()
	IsleMotionScript.animate_modal_open(self)
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	visible = false
	closed.emit()


func set_status(msg: String) -> void:
	_status_msg = msg
	queue_redraw()


func get_panel_rect() -> Rect2:
	_compute_layout()
	return _panel_rect


func _eligible_sell_slots() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if pockets == null or db == null:
		return out
	var req_cat := "bug" if visitor_id == "visitor_chanming" else "fish"
	for i in range(pockets.slots.size()):
		var sd := pockets.get_slot(i)
		var u := IsleVisitorsScript.quote_premium_unit(sd, db, native_fruit, req_cat)
		if u > 0:
			out.append({"slot": i, "id": String(sd["id"]), "price": u})
	return out


func _commission_candidates() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if pockets == null or db == null:
		return out
	var req_cat := "bug" if visitor_id == "visitor_chanming" else "fish"
	var counts: Dictionary = {}
	for sd in pockets.slots:
		var iid := String(sd.get("id", ""))
		if not iid.is_empty() and db.get_item_category(iid) == req_cat:
			counts[iid] = int(counts.get(iid, 0)) + maxi(1, int(sd.get("qty", 1)))
	for cid in counts.keys():
		if int(counts[cid]) >= 3:
			out.append({"id": String(cid), "count": int(counts[cid])})
	return out


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_is_compact = (vs.x <= 760.0 or vs.y <= 480.0)
	var pw := 508.0 if _is_compact else 784.0
	var ph := 332.0 if _is_compact else 488.0
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)

	var pad := 10.0 if _is_compact else 16.0
	var hdr_h := 24.0 if _is_compact else 30.0
	var close_w := 26.0 if _is_compact else 32.0
	_close_rect = Rect2(px + pw - pad - close_w, py + pad, close_w, hdr_h)

	var banner_h := 22.0 if _is_compact else 28.0
	var banner_y := py + pad + hdr_h + 4.0
	var foot_h := 28.0 if _is_compact else 36.0
	var body_y := banner_y + banner_h + (6.0 if _is_compact else 8.0)

	_tab0_rect = Rect2()
	_tab1_rect = Rect2()
	if visitor_id in ["visitor_chanming", "visitor_langhua"]:
		var th := 22.0 if _is_compact else 26.0
		var tw := 118.0 if _is_compact else 156.0
		_tab0_rect = Rect2(px + pad, body_y, tw, th)
		_tab1_rect = Rect2(px + pad + tw + 6.0, body_y, tw, th)
		body_y += th + 6.0

	var body_h := (py + ph - pad - foot_h - (6.0 if _is_compact else 8.0)) - body_y
	_body_rect = Rect2(px + pad, body_y, pw - pad * 2.0, body_h)

	var cta_w := 148.0 if _is_compact else 196.0
	_cta_rect = Rect2(px + pw - pad - cta_w, py + ph - pad - foot_h, cta_w, foot_h)

	_item_rects.clear()
	if visitor_id == "visitor_rongsha":
		var gap := 8.0 if _is_compact else 12.0
		var cw := floorf((_body_rect.size.x - 16.0 - gap * 2.0) / 3.0)
		var ch := 102.0 if _is_compact else 172.0
		var keys := ["S", "M", "L"]
		for i in range(3):
			_item_rects.append({"rect": Rect2(_body_rect.position.x + 8.0 + float(i) * (cw + gap), _body_rect.position.y + 8.0, cw, ch), "key": keys[i]})
		var red_y := _body_rect.position.y + ch + (32.0 if _is_compact else 56.0)
		var red_h := _body_rect.end.y - red_y - 8.0
		if red_h >= 24.0:
			_item_rects.append({"rect": Rect2(_body_rect.position.x + 8.0, red_y, _body_rect.size.x - 16.0, red_h), "key": "REDEEM"})
	elif visitor_id in ["visitor_chanming", "visitor_langhua"]:
		if _sub_tab == 0:
			var list := _eligible_sell_slots()
			var cols := 5 if _is_compact else 6
			var rows := 2
			var gap := 6.0 if _is_compact else 8.0
			var cw := floorf((_body_rect.size.x - 16.0 - gap * float(cols - 1)) / float(cols))
			var ch := floorf((_body_rect.size.y - 16.0 - gap * float(rows - 1)) / float(rows))
			for i in range(mini(cols * rows, list.size())):
				_item_rects.append({"rect": Rect2(_body_rect.position.x + 8.0 + float(i % cols) * (cw + gap), _body_rect.position.y + 8.0 + float(i / cols) * (ch + gap), cw, ch), "data": list[i]})
		else:
			var cands := _commission_candidates()
			var cols := 4 if _is_compact else 5
			var gap := 6.0 if _is_compact else 8.0
			var top_h := 56.0 if _is_compact else 88.0
			var cw := floorf((_body_rect.size.x - 16.0 - gap * float(cols - 1)) / float(cols))
			var ch := _body_rect.size.y - top_h - 16.0
			for i in range(mini(cols, cands.size())):
				_item_rects.append({"rect": Rect2(_body_rect.position.x + 8.0 + float(i) * (cw + gap), _body_rect.position.y + top_h + 8.0, cw, ch), "data": cands[i]})
	elif visitor_id == "tailor_fangsha":
		var st_n := mini(6, tailor.stock.size()) if tailor != null else 0
		var cols := 3
		var rows := 2
		var gap := 6.0 if _is_compact else 10.0
		var cw := floorf((_body_rect.size.x - 16.0 - gap * float(cols - 1)) / float(cols))
		var ch := floorf((_body_rect.size.y - 16.0 - gap * float(rows - 1)) / float(rows))
		for i in range(st_n):
			_item_rects.append({"rect": Rect2(_body_rect.position.x + 8.0 + float(i % cols) * (cw + gap), _body_rect.position.y + 8.0 + float(i / cols) * (ch + gap), cw, ch), "idx": i})


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			close_modal(); accept_event(); return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		var mp := mb.position
		if _close_rect.has_point(mp) or not _panel_rect.has_point(mp):
			close_modal(); accept_event(); return
		if _tab0_rect.has_point(mp):
			_sub_tab = 0; queue_redraw(); accept_event(); return
		if _tab1_rect.has_point(mp):
			_sub_tab = 1; queue_redraw(); accept_event(); return
		for ent in _item_rects:
			if (ent["rect"] as Rect2).has_point(mp):
				if visitor_id == "visitor_rongsha":
					_selected_rug_key = String(ent["key"])
				elif visitor_id in ["visitor_chanming", "visitor_langhua"]:
					if _sub_tab == 0:
						var sl_i := int((ent["data"] as Dictionary)["slot"])
						if _selected_slots.has(sl_i): _selected_slots.erase(sl_i)
						else: _selected_slots.append(sl_i)
					else:
						_selected_comm_id = String((ent["data"] as Dictionary)["id"])
				elif visitor_id == "tailor_fangsha":
					_selected_stall_idx = int(ent["idx"])
				ValleyPocketUiTheme.play_sfx("hover", self)
				queue_redraw(); accept_event(); return
		if _cta_rect.has_point(mp):
			if visitor_id in ["visitor_chanming", "visitor_langhua"]:
				if _sub_tab == 0:
					sell_premium_requested.emit(visitor_id, _selected_slots.duplicate())
					_selected_slots.clear()
				else:
					if not _selected_comm_id.is_empty():
						commission_requested.emit(visitor_id, _selected_comm_id)
			elif visitor_id == "visitor_rongsha":
				if _selected_rug_key == "REDEEM":
					redeem_rug_tickets_requested.emit()
				else:
					buy_rug_requested.emit(_selected_rug_key)
			elif visitor_id == "visitor_xingyu":
				claim_star_diy_requested.emit()
			elif visitor_id == "visitor_ouming":
				turn_in_gull_parts_requested.emit()
			elif visitor_id == "tailor_fangsha":
				buy_stall_item_requested.emit(_selected_stall_idx)
			accept_event(); return


func _banner_meta() -> Dictionary:
	match visitor_id:
		"visitor_chanming": return {"bg": Color("#EBF3E6"), "bd": Color("#7EA88E"), "fg": Color("#395244"), "icon": "butterfly", "title": "蝉鸣 · 昆虫 1.5 倍收购与标本手作"}
		"visitor_langhua": return {"bg": Color("#E4F1F8"), "bd": Color("#78B4D8"), "fg": Color("#385A82"), "icon": "fish", "title": "浪花 · 鲜鱼 1.5 倍收购与标本委托"}
		"visitor_rongsha": return {"bg": Color("#F8EFE0"), "bd": Color("#D4A876"), "fg": Color("#7D513B"), "icon": "gift", "title": "绒砂 · 远方织毯行商"}
		"visitor_xingyu": return {"bg": Color("#E8E6F4"), "bd": Color("#9A92C4"), "fg": Color("#33446D"), "icon": "meteor", "title": "星语 · 夜空星象与星辰手作"}
		"visitor_ouming": return {"bg": Color("#E6F0F6"), "bd": Color("#78A8C8"), "fg": Color("#385E88"), "icon": "flag", "title": "鸥鸣 · 沙滩通讯器零件搜寻"}
		_: return {"bg": Color("#FBECE8"), "bd": Color("#D47E78"), "fg": Color("#7C3B54"), "icon": "scissors", "title": "纺纱 · 广场成衣小摊"}


func _draw() -> void:
	if not is_open:
		return
	_compute_layout()
	var f := ValleyPocketUiTheme.get_pixel_font()
	if f == null:
		return
	draw_rect(Rect2(Vector2.ZERO, size), M.COL_BACKDROP, true)
	M.draw_chassis(self, _panel_rect, true, M.COL_PANEL)

	var pad := 10.0 if _is_compact else 16.0
	var px := _panel_rect.position.x
	var py := _panel_rect.position.y
	var pw := _panel_rect.size.x
	M.draw_rainbow_emblem(self, Vector2(px + pad, py + pad + 4.0), 10.0)
	var npc_nm := db.get_npc_name(visitor_id) if db != null else visitor_id
	M.draw_text(self, f, Vector2(px + pad + 32.0, py + pad + (15.0 if _is_compact else 19.0)), "%s来访" % npc_nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 12 if _is_compact else 16, M.COL_INK_DEEP, true)
	if wallet != null:
		M.draw_text(self, f, Vector2(_close_rect.position.x - 140.0, py + pad + (15.0 if _is_compact else 19.0)), "%s 铃钱" % IsleWalletScript.format_number(wallet.pocket_bells), HORIZONTAL_ALIGNMENT_RIGHT, 130.0, 12, M.COL_ACCENT_TEXT)
	M.draw_icon_keycap(self, _close_rect, "close", "", "neutral")

	# Themed Visitor Banner
	var bm := _banner_meta()
	var banner_h := 22.0 if _is_compact else 28.0
	var banner_r := Rect2(px + pad, py + pad + (24.0 if _is_compact else 30.0) + 4.0, pw - pad * 2.0, banner_h)
	draw_rect(banner_r, bm["bg"] as Color, true)
	draw_rect(banner_r, bm["bd"] as Color, false, 1.0)
	draw_texture_rect(M.get_duotone_icon(String(bm["icon"]), 12), Rect2(banner_r.position.x + 6.0, banner_r.position.y + (banner_h - 12.0) * 0.5, 12.0, 12.0), false)
	M.draw_text(self, f, Vector2(banner_r.position.x + 22.0, banner_r.position.y + banner_h * 0.70), M.fit_text_px(String(bm["title"]), banner_r.size.x - 28.0, 12), HORIZONTAL_ALIGNMENT_LEFT, banner_r.size.x - 28.0, 12, bm["fg"] as Color)

	if visitor_id in ["visitor_chanming", "visitor_langhua"]:
		M.draw_icon_keycap(self, _tab0_rect, "coin", "高价收购", "mint" if _sub_tab == 0 else "neutral")
		M.draw_icon_keycap(self, _tab1_rect, "star", "标本委托", "mint" if _sub_tab == 1 else "neutral")

	M.draw_lcd_screen(self, _body_rect, false, true)

	var cta_icon := "check"
	var cta_lbl := "确认"
	var cta_tone := "coral"

	if visitor_id == "visitor_rongsha":
		var titles := {"S": ["小巧迎宾毯", "1,000 · +1券"], "M": ["温馨起居毯", "1,500 · +2券"], "L": ["华丽大厅毯", "2,000 · +3券"]}
		for ent in _item_rects:
			var r := ent["rect"] as Rect2
			var k := String(ent["key"])
			if k == "REDEEM":
				var can_red := visitors != null and visitors.rug_tickets >= 5
				var rf := M.draw_keycap(self, r, "mint" if (_selected_rug_key == "REDEEM" and can_red) else "neutral", false, false)
				M.draw_text(self, f, Vector2(rf.position.x + 8.0, rf.position.y + rf.size.y * 0.68), "集满 5 礼券兑换不可思议壁纸/地板（当前 %d 券）" % (visitors.rug_tickets if visitors != null else 0), HORIZONTAL_ALIGNMENT_CENTER, rf.size.x - 16.0, 12, M.COL_ON_INK if (_selected_rug_key == "REDEEM" and can_red) else M.COL_INK)
			else:
				var sel := _selected_rug_key == k
				var cf := M.draw_keycap(self, r, "mint" if sel else "neutral", false, false)
				M.draw_text(self, f, Vector2(cf.position.x + 4.0, cf.position.y + (24.0 if _is_compact else 44.0)), k, HORIZONTAL_ALIGNMENT_CENTER, cf.size.x - 8.0, 16, M.COL_ACCENT_TEXT)
				var info: Array = titles[k]
				M.draw_text(self, f, Vector2(cf.position.x + 4.0, cf.position.y + (50.0 if _is_compact else 82.0)), M.fit_text_px(String(info[0]), cf.size.x - 8.0, 12), HORIZONTAL_ALIGNMENT_CENTER, cf.size.x - 8.0, 12, M.COL_ON_INK if sel else M.COL_INK)
				M.draw_text(self, f, Vector2(cf.position.x + 4.0, cf.end.y - 10.0), String(info[1]), HORIZONTAL_ALIGNMENT_CENTER, cf.size.x - 8.0, 12, M.COL_SCREEN_DIM)
		# 5 Hardware Ticket Progress LEDs
		var tix_n := mini(5, visitors.rug_tickets) if visitors != null else 0
		var led_y := _body_rect.position.y + (124.0 if _is_compact else 206.0)
		for li in range(5):
			M.draw_led(self, Vector2(_body_rect.position.x + _body_rect.size.x * 0.5 - 48.0 + float(li) * 24.0, led_y), li < tix_n)
		cta_icon = "gift" if _selected_rug_key == "REDEEM" else "bag"
		cta_lbl = "五券兑换" if _selected_rug_key == "REDEEM" else "购买选中织毯"
	elif visitor_id in ["visitor_chanming", "visitor_langhua"]:
		if _sub_tab == 0:
			if _item_rects.is_empty():
				M.draw_text(self, f, Vector2(_body_rect.position.x + 12.0, _body_rect.position.y + 60.0), "口袋中暂无可高价收购的对应生物", HORIZONTAL_ALIGNMENT_CENTER, _body_rect.size.x - 24.0, 12, M.COL_SCREEN_DIM)
			var tot_p := 0
			for ent in _item_rects:
				var cr := ent["rect"] as Rect2
				var d := ent["data"] as Dictionary
				var sl_i := int(d["slot"])
				var sel := _selected_slots.has(sl_i)
				if sel: tot_p += int(d["price"])
				var cf := M.draw_keycap(self, cr, "mint" if sel else "neutral", false, false)
				var th: Texture2D = thumb_baker.get_thumb(String(d["id"])) if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
				if th != null:
					var tsz := 32.0 if _is_compact else 44.0
					draw_texture_rect(th, Rect2(roundf(cf.position.x + (cf.size.x - tsz) * 0.5), cf.position.y + 4.0, tsz, tsz), false)
				M.draw_text(self, f, Vector2(cf.position.x + 2.0, cf.end.y - 6.0), "%d" % int(d["price"]), HORIZONTAL_ALIGNMENT_CENTER, cf.size.x - 4.0, 12, M.COL_ACCENT_TEXT)
			cta_icon = "coin"
			cta_lbl = "卖出 +%s" % IsleWalletScript.format_number(tot_p) if tot_p > 0 else "高价卖出"
		else:
			M.draw_text(self, f, Vector2(_body_rect.position.x + 10.0, _body_rect.position.y + 26.0), "提交 3 只同名生物，次日信箱寄达精致 3D 底座标本", HORIZONTAL_ALIGNMENT_CENTER, _body_rect.size.x - 20.0, 12, M.COL_SCREEN_INK)
			for ent in _item_rects:
				var cr := ent["rect"] as Rect2
				var d := ent["data"] as Dictionary
				var cid := String(d["id"])
				var sel := _selected_comm_id == cid
				var cf := M.draw_keycap(self, cr, "mint" if sel else "neutral", false, false)
				var nm := db.get_item_name(cid) if db != null else cid
				M.draw_text(self, f, Vector2(cf.position.x + 4.0, cf.position.y + cf.size.y * 0.55), M.fit_text_px(nm, cf.size.x - 8.0, 12), HORIZONTAL_ALIGNMENT_CENTER, cf.size.x - 8.0, 12, M.COL_ON_INK if sel else M.COL_INK)
			cta_icon = "hammer"
			cta_lbl = "委托制作标本"
	elif visitor_id == "visitor_xingyu":
		var left_w := 168.0 if _is_compact else 260.0
		var scope_r := Rect2(_body_rect.position.x + 8.0, _body_rect.position.y + 8.0, left_w, _body_rect.size.y - 16.0)
		M.draw_lcd_screen(self, scope_r, true, true)
		var mon := int(clock.get_datetime().get("month", 6)) if clock != null else 6
		var zod := db.get_zodiac_for_month(mon) if db != null else {}
		var stars: Array = zod.get("stars", []) as Array
		var edges: Array = zod.get("edges", []) as Array
		for ed in edges:
			var ea := ed as Array
			if ea.size() >= 2 and int(ea[0]) < stars.size() and int(ea[1]) < stars.size():
				var p0 := stars[int(ea[0])] as Array
				var p1 := stars[int(ea[1])] as Array
				draw_line(Vector2(scope_r.position.x + float(p0[0]) * scope_r.size.x, scope_r.position.y + float(p0[1]) * scope_r.size.y), Vector2(scope_r.position.x + float(p1[0]) * scope_r.size.x, scope_r.position.y + float(p1[1]) * scope_r.size.y), Color("#6E7B90"), 1.5)
		for st in stars:
			var sa := st as Array
			draw_rect(Rect2(scope_r.position.x + float(sa[0]) * scope_r.size.x - 3.0, scope_r.position.y + float(sa[1]) * scope_r.size.y - 3.0, 6.0, 6.0), Color("#F8D466"), true)
		M.draw_text(self, f, Vector2(scope_r.position.x, scope_r.end.y - 10.0), "本月星座 · %s" % String(zod.get("name", "星辰")), HORIZONTAL_ALIGNMENT_CENTER, scope_r.size.x, 12, Color("#FFF1B5"))
		var rx := scope_r.end.x + 12.0
		var rw := _body_rect.end.x - rx - 8.0
		var n_std := pockets.count_item("star_fragment") if pockets != null else 0
		var n_lrg := pockets.count_item("large_star_fragment") if pockets != null else 0
		var n_zod := pockets.count_item("zodiac_star_fragment") if pockets != null else 0
		M.draw_text(self, f, Vector2(rx, _body_rect.position.y + 28.0), "晴夜空手向流星许愿，次日沙滩拾取星辰碎片", HORIZONTAL_ALIGNMENT_LEFT, rw, 12, M.COL_SCREEN_INK)
		M.draw_text(self, f, Vector2(rx, _body_rect.position.y + 56.0), "星星碎片：%d   大星星：%d   星座碎片：%d" % [n_std, n_lrg, n_zod], HORIZONTAL_ALIGNMENT_LEFT, rw, 12, M.COL_ACCENT_TEXT)
		cta_icon = "meteor"
		cta_lbl = "领受星辰配方"
	elif visitor_id == "visitor_ouming":
		var have_n := visitors.count_valid_gull_parts(pockets) if visitors != null else 0
		var s_sz := 66.0 if _is_compact else 96.0
		var s_gap := 8.0 if _is_compact else 14.0
		var tot_w := 5.0 * s_sz + 4.0 * s_gap
		var sx0 := _body_rect.position.x + floorf((_body_rect.size.x - tot_w) * 0.5)
		var sy0 := _body_rect.position.y + (24.0 if _is_compact else 52.0)
		for i in range(5):
			var sr := Rect2(sx0 + float(i) * (s_sz + s_gap), sy0, s_sz, s_sz)
			var lit := i < have_n
			var sf := M.draw_keycap(self, sr, "mint" if lit else "neutral", false, false)
			M.draw_led(self, Vector2(sf.end.x - 8.0, sf.position.y + 8.0), lit)
			if lit:
				var th_g: Texture2D = thumb_baker.get_thumb("communicator_part") if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
				if th_g != null:
					draw_texture_rect(th_g, Rect2(sf.position.x + 8.0, sf.position.y + 8.0, sf.size.x - 16.0, sf.size.y - 16.0), false)
			else:
				M.draw_text(self, f, Vector2(sf.position.x, sf.position.y + sf.size.y * 0.62), "?", HORIZONTAL_ALIGNMENT_CENTER, sf.size.x, 12, M.COL_VENT)
		M.draw_text(self, f, Vector2(_body_rect.position.x + 12.0, sy0 + s_sz + 24.0), "留意沙滩喷水小孔，用铲子挖出零件（已找齐 %d/5）" % have_n, HORIZONTAL_ALIGNMENT_CENTER, _body_rect.size.x - 24.0, 12, M.COL_SCREEN_DIM)
		cta_icon = "check"
		cta_lbl = "交付零件" if have_n >= 5 else "还差 %d 枚零件" % (5 - have_n)
		cta_tone = "coral" if have_n >= 5 else "neutral"
	elif visitor_id == "tailor_fangsha":
		for ent in _item_rects:
			var cr := ent["rect"] as Rect2
			var si := int(ent["idx"])
			var st := tailor.stock[si]
			var sel := si == _selected_stall_idx
			var cf := M.draw_keycap(self, cr, "mint" if sel else "neutral", false, false)
			M.draw_text(self, f, Vector2(cf.position.x + 4.0, cf.position.y + cf.size.y * 0.45), M.fit_text_px(String(st.get("name", "")), cf.size.x - 8.0, 12), HORIZONTAL_ALIGNMENT_CENTER, cf.size.x - 8.0, 12, M.COL_ON_INK if sel else M.COL_INK)
			var st_gid := String(st.get("id", ""))
			var st_dye := int(st.get("dye", 0))
			var st_owned := closet != null and bool(closet.call("owns", st_gid, st_dye))
			var st_eff_p := tailor.effective_price(int(st.get("price", 1200)), town_hall)
			M.draw_text(self, f, Vector2(cf.position.x + 4.0, cf.end.y - 8.0), "已拥有" if st_owned else "%d 铃钱" % st_eff_p, HORIZONTAL_ALIGNMENT_CENTER, cf.size.x - 8.0, 12, M.COL_SCREEN_DIM if st_owned else M.COL_ACCENT_TEXT)
		cta_icon = "bag"
		cta_lbl = "买下并收入衣柜"

	if not _status_msg.is_empty():
		var sw := _cta_rect.position.x - (px + pad) - 8.0
		M.draw_text(self, f, Vector2(px + pad, _cta_rect.position.y + _cta_rect.size.y * 0.68), M.fit_text_px(_status_msg, sw, 12), HORIZONTAL_ALIGNMENT_LEFT, sw, 12, M.COL_ACCENT_TEXT)
	M.draw_icon_keycap(self, _cta_rect, cta_icon, cta_lbl, cta_tone)
