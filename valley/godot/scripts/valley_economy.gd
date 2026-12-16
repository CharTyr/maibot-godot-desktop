extends RefCounted
## Mai Valley · 独立钱包与岛屿经济系统（风铃币，整数币值，面向 preload 使用）
## 玩家与每位居民各自拥有独立钱包，禁止负余额，支持转账与带上限的每日津贴/生活费。

const CURRENCY_NAME: String = "风铃币"
const DEFAULT_PLAYER_BALANCE: int = 600
const DEFAULT_RESIDENT_BALANCE: int = 240
const PLAYER_DAILY_ALLOWANCE: int = 120
const RESIDENT_DAILY_STIPEND: int = 60
const MAX_OFFLINE_ALLOWANCE_DAYS: int = 7
const MAX_TRANSACTION_HISTORY: int = 200

var wallets: Dictionary = {} # owner_id_lower -> int balance
var last_allowance_day: int = 0
var starter_player_balance: int = DEFAULT_PLAYER_BALANCE
var starter_resident_balance: int = DEFAULT_RESIDENT_BALANCE
var transactions: Array[Dictionary] = []


func _init() -> void:
	reset()


func reset() -> void:
	wallets = {
		"player": starter_player_balance,
		"clover": starter_resident_balance,
	}
	last_allowance_day = 0
	transactions.clear()


static func _norm_owner(owner_id: String) -> String:
	return owner_id.strip_edges().to_lower()


func ensure_wallet(owner_id: String, initial_balance: int = -1) -> int:
	var key := _norm_owner(owner_id)
	if key.is_empty():
		return 0
	if not wallets.has(key):
		var start_bal := initial_balance
		if start_bal < 0:
			start_bal = starter_player_balance if key == "player" else starter_resident_balance
		wallets[key] = maxi(0, start_bal)
	return int(wallets[key])


func rename_resident(old_id: String, new_id: String) -> Dictionary:
	var old_l := _norm_owner(old_id)
	var new_l := _norm_owner(new_id)
	if old_l.is_empty() or new_l.is_empty():
		return {"ok": false, "reason": "invalid_owner"}
	if old_l == "player" or new_l == "player":
		return {"ok": false, "reason": "cannot_rename_player"}
	if old_l == new_l:
		return {"ok": true, "old_id": old_l, "new_id": new_l, "balance": get_balance(new_l), "reason": ""}
	if not wallets.has(old_l):
		return {"ok": false, "reason": "wallet_not_found"}
	if wallets.has(new_l):
		return {"ok": false, "reason": "target_wallet_exists"}
	var bal := int(wallets[old_l])
	wallets[new_l] = bal
	wallets.erase(old_l)
	for tx in transactions:
		if String(tx.get("owner_id", "")) == old_l:
			tx["owner_id"] = new_l
		if String(tx.get("from_id", "")) == old_l:
			tx["from_id"] = new_l
		if String(tx.get("to_id", "")) == old_l:
			tx["to_id"] = new_l
	_record_tx({
		"type": "rename",
		"from_id": old_l,
		"to_id": new_l,
		"balance": bal,
		"timestamp_unix": int(Time.get_unix_time_from_system()),
	})
	return {"ok": true, "old_id": old_l, "new_id": new_l, "balance": bal, "reason": ""}


func has_wallet(owner_id: String) -> bool:
	return wallets.has(_norm_owner(owner_id))


func set_balance(owner_id: String, amount: int, reason: String = "adjust") -> void:
	var key := _norm_owner(owner_id)
	if key.is_empty():
		return
	var clean_bal: int = maxi(0, amount)
	wallets[key] = clean_bal
	_record_tx({
		"type": "set",
		"owner_id": key,
		"balance": clean_bal,
		"reason": reason,
		"timestamp_unix": int(Time.get_unix_time_from_system()),
	})


func get_balance(owner_id: String) -> int:
	var key := _norm_owner(owner_id)
	if key.is_empty():
		return 0
	return int(wallets.get(key, 0))


func _record_tx(entry: Dictionary) -> void:
	transactions.append(entry)
	while transactions.size() > MAX_TRANSACTION_HISTORY:
		transactions.pop_front()


func credit(owner_id: String, amount: int, reason: String = "") -> Dictionary:
	var key := _norm_owner(owner_id)
	if key.is_empty():
		return {"ok": false, "reason": "invalid_owner"}
	if amount <= 0:
		return {"ok": false, "reason": "invalid_amount", "balance": get_balance(key)}
	var cur := int(wallets.get(key, 0))
	var next_bal := cur + amount
	wallets[key] = next_bal
	_record_tx({
		"type": "credit",
		"owner_id": key,
		"amount": amount,
		"balance": next_bal,
		"reason": reason,
		"timestamp_unix": int(Time.get_unix_time_from_system()),
	})
	return {
		"ok": true,
		"owner_id": key,
		"amount": amount,
		"balance": next_bal,
		"reason": reason,
	}


func debit(owner_id: String, amount: int, reason: String = "") -> Dictionary:
	var key := _norm_owner(owner_id)
	if key.is_empty():
		return {"ok": false, "reason": "invalid_owner"}
	if amount <= 0:
		return {"ok": false, "reason": "invalid_amount", "balance": get_balance(key)}
	var cur := int(wallets.get(key, 0))
	if cur < amount:
		return {
			"ok": false,
			"reason": "insufficient_funds",
			"owner_id": key,
			"balance": cur,
			"required": amount,
		}
	var next_bal := cur - amount
	wallets[key] = next_bal
	_record_tx({
		"type": "debit",
		"owner_id": key,
		"amount": amount,
		"balance": next_bal,
		"reason": reason,
		"timestamp_unix": int(Time.get_unix_time_from_system()),
	})
	return {
		"ok": true,
		"owner_id": key,
		"amount": amount,
		"balance": next_bal,
		"reason": reason,
	}


func transfer_coins(from_id: String, to_id: String, amount: int, reason: String = "transfer") -> Dictionary:
	var fkey := _norm_owner(from_id)
	var tkey := _norm_owner(to_id)
	if fkey.is_empty() or tkey.is_empty():
		return {"ok": false, "reason": "invalid_owner"}
	if fkey == tkey:
		return {"ok": false, "reason": "same_wallet"}
	if amount <= 0:
		return {"ok": false, "reason": "invalid_amount"}
	var cur_from := int(wallets.get(fkey, 0))
	if cur_from < amount:
		return {
			"ok": false,
			"reason": "insufficient_funds",
			"from_id": fkey,
			"balance": cur_from,
			"required": amount,
		}
	var next_from := cur_from - amount
	var next_to := int(wallets.get(tkey, 0)) + amount
	wallets[fkey] = next_from
	wallets[tkey] = next_to
	_record_tx({
		"type": "transfer",
		"from_id": fkey,
		"to_id": tkey,
		"amount": amount,
		"from_balance": next_from,
		"to_balance": next_to,
		"reason": reason,
		"timestamp_unix": int(Time.get_unix_time_from_system()),
	})
	return {
		"ok": true,
		"from_id": fkey,
		"to_id": tkey,
		"amount": amount,
		"from_balance": next_from,
		"to_balance": next_to,
		"reason": reason,
	}


func grant_daily_allowance(day_serial: int, resident_ids: Array = [], offline_days: int = 1) -> Dictionary:
	if day_serial <= 0:
		return {"ok": false, "granted": false, "reason": "invalid_day_serial", "days_paid": 0, "payouts": {}}
	if day_serial <= last_allowance_day:
		return {"ok": true, "granted": false, "reason": "already_granted", "days_paid": 0, "payouts": {}}

	var days_paid := clampi(offline_days, 1, MAX_OFFLINE_ALLOWANCE_DAYS)
	if last_allowance_day > 0:
		var elapsed := maxi(1, day_serial - last_allowance_day)
		days_paid = mini(days_paid, mini(elapsed, MAX_OFFLINE_ALLOWANCE_DAYS))

	var payouts: Dictionary = {}
	var player_amt := PLAYER_DAILY_ALLOWANCE * days_paid
	var p_res := credit("player", player_amt, "daily_allowance_d%d" % day_serial)
	if bool(p_res.get("ok", false)):
		payouts["player"] = player_amt

	var recipients: Dictionary = {}
	if not resident_ids.is_empty():
		for rid_v in resident_ids:
			var rkey := _norm_owner(String(rid_v))
			if not rkey.is_empty() and rkey != "player":
				recipients[rkey] = true
	else:
		for wkey in wallets.keys():
			var wk := String(wkey)
			if wk != "player":
				recipients[wk] = true

	var res_amt := RESIDENT_DAILY_STIPEND * days_paid
	var sorted_r: Array = recipients.keys()
	sorted_r.sort()
	for rk_v in sorted_r:
		var rk := String(rk_v)
		ensure_wallet(rk)
		var r_res := credit(rk, res_amt, "resident_stipend_d%d" % day_serial)
		if bool(r_res.get("ok", false)):
			payouts[rk] = res_amt

	last_allowance_day = day_serial
	return {
		"ok": true,
		"granted": true,
		"day_serial": day_serial,
		"days_paid": days_paid,
		"payouts": payouts,
		"reason": "",
	}


func export_state() -> Dictionary:
	var out_wallets: Dictionary = {}
	for k in wallets.keys():
		out_wallets[String(k)] = maxi(0, int(wallets[k]))
	var out_tx: Array = []
	for t in transactions:
		out_tx.append(t.duplicate(true))
	return {
		"currency": CURRENCY_NAME,
		"wallets": out_wallets,
		"last_allowance_day": last_allowance_day,
		"last_allowance_day_serial": last_allowance_day,
		"transactions": out_tx,
	}


func import_state(raw: Dictionary) -> void:
	reset()
	if raw.is_empty():
		return
	var raw_w: Variant = raw.get("wallets", null)
	if raw_w is Dictionary:
		wallets.clear()
		for k in (raw_w as Dictionary).keys():
			var key := _norm_owner(String(k))
			if not key.is_empty():
				wallets[key] = maxi(0, int((raw_w as Dictionary)[k]))
		if not wallets.has("player"):
			wallets["player"] = starter_player_balance
		if not wallets.has("clover"):
			wallets["clover"] = starter_resident_balance
	var raw_day := int(raw.get("last_allowance_day", 0))
	var raw_day_serial := int(raw.get("last_allowance_day_serial", 0))
	last_allowance_day = maxi(0, maxi(raw_day, raw_day_serial))
	transactions.clear()
	var raw_tx: Variant = raw.get("transactions", null)
	if raw_tx is Array:
		for tv in (raw_tx as Array):
			if tv is Dictionary:
				transactions.append((tv as Dictionary).duplicate(true))
		while transactions.size() > MAX_TRANSACTION_HISTORY:
			transactions.pop_front()
