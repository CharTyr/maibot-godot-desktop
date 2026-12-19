extends RefCounted
class_name ValleyMailboxService
## Mai Valley · Stage 8 Pillar 1: Morning Mailbox & Island Almanac Service
## Registered as gameplay module "mailbox" in world_session.
## Constitution:
##   - Almanac ("每日晨报") contains strictly real journal facts, offline catchup summaries
##     for yesterday (cur_day - 1), deterministic weather/phenomenon forecasts, and daily shop highlight.
##   - Offline resident parcels NEVER fabricate prose (body_text strictly empty, title strictly
##     sanitized from sender display name + trusted item title, existing_item_id forbidden).
##   - Online authenticated Resident Agents may deliver real written letters via `post_letter`,
##     with attached real ledger items held in exclusive `__mailbox__` escrow bound to `mail_id`
##     (never re-minted if missing).
##   - Latest almanac is permanently protected from pruning (zero eviction/recursion risk).

const WeatherModel = preload("res://scripts/valley_weather_model.gd")

const MAX_ENTRIES: int = 60
const MAX_LETTER_BODY_CHARS: int = 280
const VALID_KINDS: PackedStringArray = ["almanac", "parcel", "letter", "postcard"]
const MAILBOX_ESCROW_OWNER: String = "__mailbox__"

var entries: Array[Dictionary] = [] # oldest -> newest
var last_almanac_day: int = 0
var next_seq: int = 1


func _init() -> void:
	clear()


func clear() -> void:
	entries.clear()
	last_almanac_day = 0
	next_seq = 1


func reserve_mail_id(kind: String, day_serial: int) -> String:
	var mid := "mail_%s_d%d_%04d" % [kind, maxi(1, day_serial), next_seq]
	next_seq += 1
	return mid


func _newest_almanac_index() -> int:
	for i in range(entries.size() - 1, -1, -1):
		if String((entries[i] as Dictionary).get("kind", "")) == "almanac":
			return i
	return -1


func _prune_old_entries() -> void:
	while entries.size() > MAX_ENTRIES:
		var keep_alm_idx: int = _newest_almanac_index()
		var drop_idx: int = -1
		# 1. Prefer pruning oldest read & claimed entry (never evicting newest almanac)
		for i in range(entries.size()):
			if i == keep_alm_idx:
				continue
			var e: Dictionary = entries[i]
			var has_item: bool = not (e.get("attached_item_spec", {}) as Dictionary).is_empty()
			var done_claim: bool = bool(e.get("claimed", true)) or not has_item
			if bool(e.get("read", false)) and done_claim:
				drop_idx = i
				break
		# 2. Next prefer pruning older superseded almanacs (strictly excluding newest almanac)
		if drop_idx < 0:
			for i in range(entries.size()):
				if i == keep_alm_idx:
					continue
				if String((entries[i] as Dictionary).get("kind", "")) == "almanac":
					drop_idx = i
					break
		# 3. Next prefer pruning oldest entry without an unclaimed physical attachment
		if drop_idx < 0:
			for i in range(entries.size()):
				if i == keep_alm_idx:
					continue
				var e2: Dictionary = entries[i]
				var has_item2: bool = not (e2.get("attached_item_spec", {}) as Dictionary).is_empty()
				if (not has_item2) or bool(e2.get("claimed", false)):
					drop_idx = i
					break
		if drop_idx < 0:
			break
		entries.remove_at(drop_idx)


static func is_rain_weather(weather_id: String) -> bool:
	var w := weather_id.strip_edges().to_lower()
	return w == WeatherModel.WEATHER_RAIN or w == "rain" or ("rain" in w)


static func is_snow_weather(weather_id: String) -> bool:
	var w := weather_id.strip_edges().to_lower()
	return w == WeatherModel.WEATHER_SNOW or w == "snow" or ("snow" in w)


static func is_autumn_leaf_weather(weather_id: String) -> bool:
	var w := weather_id.strip_edges().to_lower()
	return w == WeatherModel.WEATHER_AUTUMN or w == "leaf_fall" or ("leaf" in w) or ("leaves" in w)


static func build_phenomenon_forecast_zh(phenomenon_id: String, weather_id: String = "") -> String:
	match phenomenon_id.strip_edges().to_lower():
		"meteor_shower":
			return "今晚夜空晴朗，预计有流星雨掠过"
		"rainbow":
			return "雨后放晴时，池塘上空有望浮现彩虹"
		"fireflies":
			return "入夜后池塘芦苇边会有萤火虫轻舞"
		"first_snow":
			return "今天迎来入冬后的第一场初雪"
	if is_rain_weather(weather_id):
		return "今日有雨，露天花圃会自然淋雨"
	if is_snow_weather(weather_id):
		return "今天飘着细雪，适合围炉喝口热茶"
	if is_autumn_leaf_weather(weather_id):
		return "今日秋风拂叶，适合在岛上慢走"
	return "今日风和日丽，适合在岛上慢逛"


static func _sanitize_offline_item_label(raw_title: String, kind: String) -> String:
	var s := raw_title.strip_edges()
	for bad_ch in ["\n", "\r", "\t", "。", "！", "？", "，", "；", "：", "「", "」", "\"", "'", "!", "?"]:
		s = s.replace(bad_ch, "")
	s = s.strip_edges()
	if s.length() > 10:
		s = s.substr(0, 10)
	if not s.is_empty():
		return s
	match kind.strip_edges().to_lower():
		"fruit": return "鲜果"
		"fish": return "鲜鱼"
		"tea", "drink": return "热茶"
		"flower", "herb": return "花草"
		_: return "小礼"


func compose_morning_almanac(params: Dictionary) -> Dictionary:
	var day_s: int = maxi(1, int(params.get("day_serial", 1)))
	var date_lbl: String = String(params.get("date_label", "第%d日" % day_s)).strip_edges()
	var island_nm: String = String(params.get("island_name", "MaiValley")).strip_edges()
	if island_nm.is_empty():
		island_nm = "MaiValley"
	var season_s: String = String(params.get("season", "spring")).strip_edges().to_lower()
	var weather_id: String = String(params.get("weather_id", WeatherModel.WEATHER_CLEAR)).strip_edges().to_lower()
	var weather_lbl: String = String(params.get("weather_label", WeatherModel.WEATHER_LABELS.get(weather_id, "晴朗"))).strip_edges()
	if weather_lbl.is_empty():
		weather_lbl = String(WeatherModel.WEATHER_LABELS.get(weather_id, "晴朗"))
	var phenom_id: String = String(params.get("tonight_phenomenon", "")).strip_edges().to_lower()
	var phenom_zh: String = String(params.get("tonight_forecast_zh", "")).strip_edges()
	if phenom_zh.is_empty():
		phenom_zh = build_phenomenon_forecast_zh(phenom_id, weather_id)

	var tomorrow_lbl: String = String(params.get("tomorrow_weather_label", "")).strip_edges()
	var tomorrow_rained: bool = bool(params.get("tomorrow_rained", false))
	var tomorrow_phenom: String = String(params.get("tomorrow_phenomenon_label", "")).strip_edges()
	var tomorrow_hint_zh: String = ""
	if not tomorrow_lbl.is_empty():
		tomorrow_hint_zh = "明日预计%s" % tomorrow_lbl
		if tomorrow_rained:
			tomorrow_hint_zh += "，露天花圃将自动淋雨"
		elif not tomorrow_phenom.is_empty():
			tomorrow_hint_zh += "，可能有%s" % tomorrow_phenom

	var highlights: Array[String] = []
	var raw_hl: Variant = params.get("yesterday_highlights", [])
	if raw_hl is Array:
		for h_v in (raw_hl as Array):
			var hs: String = String(h_v).strip_edges()
			if not hs.is_empty() and not highlights.has(hs):
				highlights.append(hs)
			if highlights.size() >= 3:
				break
	if highlights.is_empty():
		if day_s <= 1:
			highlights.append("小岛迎来了崭新的第一天")
		else:
			highlights.append("昨天岛上风平浪静，一切安好")

	var featured_shop: Dictionary = {}
	var raw_shop: Variant = params.get("featured_shop", {})
	if raw_shop is Dictionary and not (raw_shop as Dictionary).is_empty():
		featured_shop = (raw_shop as Dictionary).duplicate(true)

	var icon_for_w: String = "rain" if is_rain_weather(weather_id) else ("snow" if is_snow_weather(weather_id) else ("maple" if is_autumn_leaf_weather(weather_id) else "sun"))

	# Idempotent per civil day: update existing almanac for day_s without duplicating
	for i in range(entries.size() - 1, -1, -1):
		var ex: Dictionary = entries[i]
		if String(ex.get("kind", "")) == "almanac" and int(ex.get("day_serial", 0)) == day_s:
			ex["date_label"] = date_lbl
			ex["island_name"] = island_nm
			ex["season"] = season_s
			ex["weather_id"] = weather_id
			ex["weather_label"] = weather_lbl
			ex["icon_id"] = icon_for_w
			ex["tonight_phenomenon"] = phenom_id
			ex["tonight_forecast_zh"] = phenom_zh
			ex["tomorrow_weather_label"] = tomorrow_lbl
			ex["tomorrow_rained"] = tomorrow_rained
			ex["tomorrow_hint_zh"] = tomorrow_hint_zh
			ex["yesterday_highlights"] = highlights.duplicate()
			ex["featured_shop"] = featured_shop.duplicate(true)
			entries[i] = ex
			last_almanac_day = maxi(last_almanac_day, day_s)
			return {"ok": true, "created": false, "entry": ex.duplicate(true)}

	var entry: Dictionary = {
		"mail_id": reserve_mail_id("almanac", day_s),
		"kind": "almanac",
		"day_serial": day_s,
		"timestamp_unix": int(params.get("timestamp_unix", int(Time.get_unix_time_from_system()))),
		"sender_id": "island",
		"sender_name": island_nm,
		"icon_id": icon_for_w,
		"title_zh": "%s晨报 · %s" % [island_nm, date_lbl],
		"body_text": "",
		"date_label": date_lbl,
		"island_name": island_nm,
		"season": season_s,
		"weather_id": weather_id,
		"weather_label": weather_lbl,
		"tonight_phenomenon": phenom_id,
		"tonight_forecast_zh": phenom_zh,
		"tomorrow_weather_label": tomorrow_lbl,
		"tomorrow_rained": tomorrow_rained,
		"tomorrow_hint_zh": tomorrow_hint_zh,
		"yesterday_highlights": highlights,
		"featured_shop": featured_shop,
		"attached_item_spec": {},
		"read": false,
		"claimed": true,
	}
	entries.append(entry)
	last_almanac_day = maxi(last_almanac_day, day_s)
	_prune_old_entries()
	return {"ok": true, "created": true, "entry": entry.duplicate(true)}


func deliver_offline_parcel(
	sender_id: String,
	sender_name: String,
	icon_id: String,
	attached_item_spec: Dictionary,
	day_serial: int = 1,
	dedup_key: String = ""
) -> Dictionary:
	# HARD CONSTITUTION: Offline residents NEVER generate prose text in mailbox,
	# and offline parcels NEVER reference existing_item_id ledger custody.
	var clean_sender := sender_id.strip_edges()
	if clean_sender.is_empty():
		return {"ok": false, "reason": "missing_sender"}
	if attached_item_spec.is_empty():
		return {"ok": false, "reason": "missing_item_spec"}
	var clean_dedup := dedup_key.strip_edges()
	if not clean_dedup.is_empty():
		for ex in entries:
			if String(ex.get("dedup_key", "")) == clean_dedup:
				return {"ok": true, "created": false, "entry": ex.duplicate(true)}

	var safe_spec: Dictionary = attached_item_spec.duplicate(true)
	safe_spec.erase("existing_item_id")
	var item_title := _sanitize_offline_item_label(String(safe_spec.get("title", "")), String(safe_spec.get("kind", "item")))
	safe_spec["title"] = item_title
	var s_name := sender_name.strip_edges().left(12)
	if s_name.is_empty():
		s_name = clean_sender.left(12)
	var entry: Dictionary = {
		"mail_id": reserve_mail_id("parcel", day_serial),
		"kind": "parcel",
		"day_serial": maxi(1, day_serial),
		"timestamp_unix": int(Time.get_unix_time_from_system()),
		"sender_id": clean_sender,
		"sender_name": s_name,
		"icon_id": icon_id.strip_edges() if not icon_id.strip_edges().is_empty() else "heart",
		"title_zh": "%s 留下的 %s" % [s_name, item_title],
		"body_text": "",
		"attached_item_spec": safe_spec,
		"dedup_key": clean_dedup,
		"read": false,
		"claimed": false,
	}
	entries.append(entry)
	_prune_old_entries()
	return {"ok": true, "created": true, "entry": entry.duplicate(true)}


func deliver_agent_letter(
	sender_id: String,
	sender_name: String,
	title_zh: String,
	body_text: String,
	attached_item_spec: Dictionary = {},
	day_serial: int = 1,
	reserved_mail_id: String = ""
) -> Dictionary:
	var clean_sender := sender_id.strip_edges()
	var clean_body := body_text.strip_edges()
	if clean_sender.is_empty():
		return {"ok": false, "reason": "missing_sender"}
	if clean_body.is_empty() and attached_item_spec.is_empty():
		return {"ok": false, "reason": "empty_letter"}
	if clean_body.length() > MAX_LETTER_BODY_CHARS:
		clean_body = clean_body.substr(0, MAX_LETTER_BODY_CHARS)
	var s_name := sender_name.strip_edges() if not sender_name.strip_edges().is_empty() else clean_sender
	var clean_title := title_zh.strip_edges()
	if clean_title.is_empty():
		clean_title = "%s 的来信" % s_name
	var has_attach := not attached_item_spec.is_empty()
	var mid := reserved_mail_id.strip_edges()
	if mid.is_empty():
		mid = reserve_mail_id("letter", day_serial)
	var entry: Dictionary = {
		"mail_id": mid,
		"kind": "letter",
		"day_serial": maxi(1, day_serial),
		"timestamp_unix": int(Time.get_unix_time_from_system()),
		"sender_id": clean_sender,
		"sender_name": s_name,
		"icon_id": "chat",
		"title_zh": clean_title.left(28),
		"body_text": clean_body,
		"attached_item_spec": attached_item_spec.duplicate(true) if has_attach else {},
		"read": false,
		"claimed": not has_attach,
	}
	entries.append(entry)
	_prune_old_entries()
	return {"ok": true, "entry": entry.duplicate(true)}


func deliver_visit_postcard(
	host_meta: Dictionary,
	day_serial: int = 1,
	souvenir_spec: Dictionary = {}
) -> Dictionary:
	var visit_id := String(host_meta.get("visit_id", "")).strip_edges()
	if not visit_id.is_empty():
		for ex in entries:
			if String(ex.get("visit_id", "")) == visit_id:
				return {"ok": true, "created": false, "entry": ex.duplicate(true)}
	var host_title := String(host_meta.get("home_title", host_meta.get("island_name", "远方小岛"))).strip_edges()
	if host_title.is_empty():
		host_title = "远方小岛"
	var author_s := String(host_meta.get("author_id", host_title)).strip_edges()
	var hemi_s := String(host_meta.get("hemisphere", "north")).strip_edges().to_lower()
	var hemi_zh := "南半球" if hemi_s == "south" else "北半球"
	var w_lbl := String(host_meta.get("weather_label", "")).strip_edges()
	var fact_line := "拜访了%s的「%s」" % [hemi_zh, host_title]
	if not w_lbl.is_empty():
		fact_line += "（当时天气：%s）" % w_lbl
	var safe_souv: Dictionary = souvenir_spec.duplicate(true)
	safe_souv.erase("existing_item_id")
	var has_attach := not safe_souv.is_empty()
	var entry: Dictionary = {
		"mail_id": reserve_mail_id("postcard", day_serial),
		"kind": "postcard",
		"day_serial": maxi(1, day_serial),
		"timestamp_unix": int(Time.get_unix_time_from_system()),
		"sender_id": author_s if not author_s.is_empty() else "visitor",
		"sender_name": host_title,
		"icon_id": "map",
		"title_zh": "串门明信片 · %s" % host_title.left(14),
		"body_text": fact_line,
		"attached_item_spec": safe_souv if has_attach else {},
		"visit_id": visit_id,
		"read": false,
		"claimed": not has_attach,
	}
	entries.append(entry)
	_prune_old_entries()
	return {"ok": true, "created": true, "entry": entry.duplicate(true)}


func get_latest_almanac() -> Dictionary:
	var idx: int = _newest_almanac_index()
	if idx >= 0:
		return (entries[idx] as Dictionary).duplicate(true)
	return {}


func list_entries(limit: int = 0, include_almanac: bool = true) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in range(entries.size() - 1, -1, -1):
		var e: Dictionary = entries[i]
		if not include_almanac and String(e.get("kind", "")) == "almanac":
			continue
		out.append(e.duplicate(true))
		if limit > 0 and out.size() >= limit:
			break
	return out


func get_entry(mail_id: String) -> Dictionary:
	var clean_id := mail_id.strip_edges()
	for e in entries:
		if String(e.get("mail_id", "")) == clean_id:
			return e.duplicate(true)
	return {}


func get_unread_count() -> int:
	var cnt: int = 0
	for e in entries:
		var has_attach: bool = not (e.get("attached_item_spec", {}) as Dictionary).is_empty()
		var unclaimed: bool = has_attach and not bool(e.get("claimed", false))
		if (not bool(e.get("read", false))) or unclaimed:
			cnt += 1
	return cnt


func has_unread_or_unclaimed() -> bool:
	return get_unread_count() > 0


func mark_entry_read(mail_id: String) -> bool:
	var clean_id := mail_id.strip_edges()
	for i in range(entries.size()):
		var e: Dictionary = entries[i]
		if String(e.get("mail_id", "")) == clean_id:
			e["read"] = true
			entries[i] = e
			return true
	return false


func mark_almanac_read() -> int:
	var changed: int = 0
	for i in range(entries.size()):
		var e: Dictionary = entries[i]
		if String(e.get("kind", "")) == "almanac" and not bool(e.get("read", false)):
			e["read"] = true
			entries[i] = e
			changed += 1
	return changed


func mark_all_read() -> int:
	var changed: int = 0
	for i in range(entries.size()):
		var e: Dictionary = entries[i]
		if not bool(e.get("read", false)):
			e["read"] = true
			entries[i] = e
			changed += 1
	return changed


func claim_attachment(mail_id: String, item_ledger, holder_id: String = "player") -> Dictionary:
	var clean_id := mail_id.strip_edges()
	if item_ledger == null:
		return {"ok": false, "reason": "missing_ledger", "reason_zh": "背包暂时不可用"}
	for i in range(entries.size()):
		var e: Dictionary = entries[i]
		if String(e.get("mail_id", "")) != clean_id:
			continue
		var attach: Dictionary = e.get("attached_item_spec", {}) as Dictionary if e.get("attached_item_spec", null) is Dictionary else {}
		if attach.is_empty():
			return {"ok": false, "reason": "no_attachment", "reason_zh": "这封信没有附带物品"}
		if bool(e.get("claimed", false)):
			return {"ok": false, "reason": "already_claimed", "reason_zh": "已经收进背包啦"}
		var target_holder := holder_id.strip_edges() if not holder_id.strip_edges().is_empty() else "player"
		var free_slot: int = int(item_ledger.find_free_backpack_slot(target_holder))
		if free_slot < 0:
			return {"ok": false, "reason": "backpack_full", "reason_zh": "口袋满啦，先腾出一个格子再拆包"}
		var item_spec: Dictionary = attach.duplicate(true)
		var existing_id := String(item_spec.get("existing_item_id", "")).strip_edges()
		var created_item: Dictionary = {}
		if not existing_id.is_empty():
			# P0-1 STRICT ESCROW GUARD: existing_item_id MUST exist in exclusive mailbox escrow bound to this mail_id; NEVER re-mint!
			var ex_it: Dictionary = item_ledger.get_item(existing_id)
			if ex_it.is_empty():
				return {"ok": false, "reason": "attachment_missing", "reason_zh": "这件随信附物已不在信箱中"}
			var ex_loc: Dictionary = ex_it.get("location", {}) as Dictionary if ex_it.get("location", null) is Dictionary else {}
			var is_exact_escrow: bool = (
				String(ex_loc.get("kind", "")) == "storage"
				and String(ex_loc.get("owner_id", "")) == MAILBOX_ESCROW_OWNER
				and String(ex_loc.get("mail_id", "")) == clean_id
			)
			# Backward-compatible migration for legacy 8a90421 saves that stored agent attachments under storage/player
			var is_legacy_escrow: bool = (
				String(ex_loc.get("kind", "")) == "storage"
				and String(ex_loc.get("owner_id", "")) == target_holder
				and String(ex_loc.get("mail_id", "")).is_empty()
				and not String(e.get("sender_id", "")).strip_edges().is_empty()
				and String(ex_it.get("owner_id", "")).strip_edges().to_lower() == String(e.get("sender_id", "")).strip_edges().to_lower()
			)
			if not is_exact_escrow and not is_legacy_escrow:
				return {"ok": false, "reason": "attachment_escrow_mismatch", "reason_zh": "随信附物托管校验未通过"}
			var mv_r: Dictionary = item_ledger.move_item_location(
				existing_id,
				{"kind": "backpack", "holder_id": target_holder, "slot_idx": free_slot},
				""
			)
			if not bool(mv_r.get("ok", false)):
				return {"ok": false, "reason": String(mv_r.get("reason", "move_failed")), "reason_zh": "暂时无法收进背包"}
			if item_ledger.has_method("set_item_owner"):
				item_ledger.call("set_item_owner", existing_id, target_holder, "private")
			created_item = item_ledger.get_item(existing_id)
		else:
			item_spec.erase("existing_item_id")
			item_spec["owner_id"] = target_holder
			item_spec["owner_scope"] = String(item_spec.get("owner_scope", "private"))
			item_spec["location"] = {"kind": "backpack", "holder_id": target_holder, "slot_idx": free_slot}
			if not item_spec.has("kind") or String(item_spec.get("kind", "")).is_empty():
				item_spec["kind"] = "item"
			if not item_spec.has("block_id") or String(item_spec.get("block_id", "")).is_empty():
				item_spec["block_id"] = "prop_book_stack"
			var cr_r: Dictionary = item_ledger.create_item(item_spec)
			if not bool(cr_r.get("ok", false)):
				return {"ok": false, "reason": String(cr_r.get("reason", "create_failed")), "reason_zh": "暂时无法收进背包"}
			created_item = cr_r.get("item", {}) as Dictionary
		e["claimed"] = true
		e["read"] = true
		entries[i] = e
		return {
			"ok": true,
			"mail_id": clean_id,
			"item": created_item,
			"item_id": String(created_item.get("item_id", "")),
			"slot_idx": free_slot,
		}
	return {"ok": false, "reason": "mail_not_found", "reason_zh": "找不到这封邮件"}


func export_state() -> Dictionary:
	var out_entries: Array[Dictionary] = []
	for e in entries:
		out_entries.append(e.duplicate(true))
	return {
		"schema": "mai_valley_mailbox_v1",
		"last_almanac_day": last_almanac_day,
		"next_seq": next_seq,
		"entries": out_entries,
	}


func import_state(raw: Dictionary) -> void:
	clear()
	if raw.is_empty():
		return
	last_almanac_day = maxi(0, int(raw.get("last_almanac_day", 0)))
	next_seq = maxi(1, int(raw.get("next_seq", 1)))
	var raw_e: Variant = raw.get("entries", [])
	if raw_e is Array:
		for ev in (raw_e as Array):
			if not (ev is Dictionary):
				continue
			var ed: Dictionary = (ev as Dictionary).duplicate(true)
			var k: String = String(ed.get("kind", "")).strip_edges().to_lower()
			if not (k in VALID_KINDS):
				continue
			if k == "parcel":
				ed["body_text"] = "" # enforce offline zero-prose invariant on load
				var att_p: Dictionary = ed.get("attached_item_spec", {}) as Dictionary if ed.get("attached_item_spec", null) is Dictionary else {}
				att_p.erase("existing_item_id")
				var clean_item_t := _sanitize_offline_item_label(String(att_p.get("title", "")), String(att_p.get("kind", "item")))
				att_p["title"] = clean_item_t
				ed["attached_item_spec"] = att_p
				var clean_sn := String(ed.get("sender_name", ed.get("sender_id", "伙伴"))).strip_edges().left(12)
				ed["title_zh"] = "%s 留下的 %s" % [clean_sn, clean_item_t]
			entries.append(ed)
	_prune_old_entries()
